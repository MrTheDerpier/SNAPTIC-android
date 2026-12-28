class_name FogCuller
extends Node
## Mobile only. The whole level is one scene, several kilometres across, and everything in view of
## the camera is drawn however far away it is. Past a certain depth the fog paints one solid colour
## over all of it. This stops drawing the solid objects back there, and removes surfaces whose
## material throws every pixel away. Neither changes the picture.

const FOG_SHADER: String = "res://shaders/post_processing/fog_post_processing.gdshader"
const GLASS_SHADER: String = "res://shaders/spatial/glass.gdshader"
const CELL: float = 60.0
const MARGIN: float = 2.0
## Give CSG shapes time to build their meshes first.
const START_DELAY: int = 30
const BUDGET_USEC: int = 2500
const CHECKS_PER_FRAME: int = 25
## How far the camera can move before the groups are sorted again.
const SORT_DISTANCE: float = 8.0
## CSG shapes from this many triangles on get simpler versions for the distance.
const REFINE_TRIANGLES: int = 150
## Made ahead of time by bake_shapes.gd. Reading a mesh back makes the game wait for the GPU.
const PREPARED_PATH: String = "res://mobile/prepared_shapes.res"

class _Item:
	var node: GeometryInstance3D
	var at: Transform3D
	var group: _Group

class _Group:
	var bounds: AABB
	var items: Array[_Item] = []
	## Covered by the fog, rather than only fading out by itself.
	var needs_fog: bool = false
	## Glass has faded to nothing from here on.
	var fade: float = 0.0
	var hidden: bool = false
	## Set for a single object that moves, whose bounds are read again every frame.
	var mover: GeometryInstance3D
	var animated: bool = false
	var mover_at: Transform3D = Transform3D(Basis(), Vector3.INF)
	## Whether it is hidden depends on where the camera looks.
	var close_call: bool = false

## A CSG shape on its way to a mesh with shared vertices and simpler versions for the distance.
class _Refinement:
	var node: GeometryInstance3D
	var original: ArrayMesh
	var surfaces: Array[Array] = []
	var materials: Array[Material] = []
	var result: ImporterMesh

	## Runs on a worker thread.
	func build() -> void :
		result = ImporterMesh.new()
		for i: int in surfaces.size():
			var tool: = SurfaceTool.new()
			tool.create_from_arrays(surfaces[i])
			tool.index()
			result.add_surface(Mesh.PRIMITIVE_TRIANGLES, tool.commit_to_arrays(), [], {}, materials[i])
		result.generate_lods(25.0, 60.0, [])

## The viewport whose camera decides what is behind the fog.
var view: SubViewport
var stripped_count: int = 0
## How often the engine took over a finished shape and it had to be put back.
var replaced_count: int = 0
## How many shapes came out of the prepared file, and how many had to be made on the spot.
static var prepared_count: int = 0
static var unprepared_count: int = 0

var _level: Node
var _pending: Array[Node] = []
var _delay: int = 0
var _fogs: Array[MeshInstance3D] = []
var _groups: Dictionary[Vector4i, _Group] = {}
var _items: Dictionary[int, _Item] = {}
var _order: Array[int] = []
var _cursor: int = 0
## Replacement meshes, by original mesh and materials. The keys keep the materials alive.
var _lean: Dictionary[Array, RID] = {}
var _stripped: Array[GeometryInstance3D] = []
var _reach: Dictionary[Material, float] = {}
var _flake: ArrayMesh
var _movers: Array[_Group] = []
var _close_calls: Array[_Group] = []
var _sorted_from: Vector3 = Vector3.INF
var _sorted_limit: float = 0.0
var _sorted_widest: float = 0.0
var _refine_queue: Array[_Refinement] = []
var _refining: _Refinement
var _refine_task: int = -1
var _refined: Array[ArrayMesh] = []
var _prepared: PreparedShapes
var _ready_made: ReadyShapes
var _uses_prepared: Dictionary[Node, bool] = {}
var _pattern: RegEx = RegEx.create_from_string(
	"\\bALPHA\\b|\\bblend_(add|sub|mul|premul_alpha)\\b|hint_(screen|depth|normal_roughness)_texture|depth_test_disabled|stencil_mode|\\bDEPTH\\b")
var _comments: RegEx = RegEx.create_from_string("//[^\\n]*|(?s)/\\*.*?\\*/")


func _exit_tree() -> void :
	_clear()


func _ready() -> void :
	process_mode = PROCESS_MODE_ALWAYS
	if ResourceLoader.exists(PREPARED_PATH):
		ResourceLoader.load_threaded_request(PREPARED_PATH)
	if ResourceLoader.exists(ReadyShapes.PATH):
		ResourceLoader.load_threaded_request(ReadyShapes.PATH)
	# As late as possible, so that the camera has its final position for this frame.
	RenderingServer.frame_pre_draw.connect(_cull)


func watch(level: Node) -> void :
	if not _ready_made and ResourceLoader.exists(ReadyShapes.PATH):
		_ready_made = ResourceLoader.load_threaded_get(ReadyShapes.PATH) as ReadyShapes
	if _ready_made:
		_ready_made.apply(level)
	_clear()
	_level = level
	_pending = level.find_children("*", "GeometryInstance3D", true, false)
	_delay = START_DELAY
	prepared_count = 0
	unprepared_count = 0
	if not _prepared and ResourceLoader.exists(PREPARED_PATH):
		_prepared = ResourceLoader.load_threaded_get(PREPARED_PATH) as PreparedShapes
	level.tree_exiting.connect(_clear, CONNECT_ONE_SHOT)


## The level is going away.
func _clear() -> void :
	if is_instance_valid(_level) and _level.tree_exiting.is_connected(_clear):
		_level.tree_exiting.disconnect(_clear)
	_level = null
	_cursor = 0
	if _refining:
		WorkerThreadPool.wait_for_task_completion(_refine_task)
		_refining = null
	_refine_queue.clear()
	for group: _Group in _groups.values():
		_set_hidden(group, false)
	_pending.clear()
	_fogs.clear()
	_groups.clear()
	_movers.clear()
	_close_calls.clear()
	_items.clear()
	_order.clear()
	for node: Variant in _stripped:
		if is_instance_valid(node):
			RenderingServer.instance_set_base(node.get_instance(), RID())
	_stripped.clear()
	for mesh: RID in _lean.values():
		RenderingServer.free_rid(mesh)
	_lean.clear()
	_refined.clear()
	_uses_prepared.clear()
	_reach.clear()
	_flake = null
	stripped_count = 0


func _process(_delta: float) -> void :
	if _delay > 0:
		_delay -= 1
		_check_ready_shapes()
		return
	var until: int = Time.get_ticks_usec() + BUDGET_USEC
	while not _pending.is_empty() and Time.get_ticks_usec() < until:
		var node: Variant = _pending.pop_back()
		if is_instance_valid(node) and node.is_inside_tree():
			_consider(node)
	_refine_next()
	_follow_moved()


## Scripts still settle in the first frames of a level.
func _check_ready_shapes() -> void :
	for node: Variant in _pending:
		if is_instance_valid(node) and node.has_meta(ReadyShapes.META) and ReadyShapes.check(node):
			replaced_count += 1


func is_done() -> bool:
	return _delay == 0 and _pending.is_empty() and _refine_queue.is_empty() and not _refining


func _consider(node: GeometryInstance3D) -> void :
	var mesh: Mesh
	if node is CSGShape3D:
		if not node.is_root_shape():
			return
		if node.has_meta(ReadyShapes.META):
			mesh = node.get_meta(ReadyShapes.META).mesh
		var built: Array = node.get_meshes()
		if built.size() > 1 and not mesh:
			mesh = built[1]
	elif node is MeshInstance3D:
		mesh = node.mesh
		var cover: = node.material_override as ShaderMaterial
		if cover and cover.shader and cover.shader.resource_path == FOG_SHADER:
			_fogs.append(node)
			return
	elif node is GPUParticles3D and not node.one_shot:
		_lighten(node)
		mesh = node.draw_pass_1
	if not mesh or mesh.get_surface_count() == 0 or _belongs_to_player(node):
		return
	var needs_fog: bool = false
	var fade: float = 0.0
	var materials: Array[Material] = _strip(node, mesh)
	if node is CSGShape3D and not _uses_prepared.has(node) and not node.has_meta(ReadyShapes.META):
		_queue_refinement(node, mesh)
	for material: Material in materials:
		var reach: float = _reach_of(material)
		if reach < 0.0:
			return
		needs_fog = needs_fog or reach == 0.0
		fade = maxf(fade, reach)
	if node.material_overlay:
		return

	var box: AABB = node.get_meta(ReadyShapes.META).box if node.has_meta(ReadyShapes.META) else node.get_aabb()
	var bounds: AABB = node.global_transform * box
	if node is GPUParticles3D:
		bounds = bounds.grow(node.extra_cull_margin)
	var key: = Vector4i(Vector4((bounds.get_center() / CELL).floor().x, (bounds.get_center() / CELL).floor().y, 
		(bounds.get_center() / CELL).floor().z, roundf(fade) + (0.0 if needs_fog else 100000.0)))
	if bounds.get_longest_axis_size() > CELL:
		# Big objects would keep their neighbours visible.
		key = Vector4i(node.get_instance_id() & 0x7fffffff, 1 << 30, 0, 0)
	var animated: bool = _is_animated(node)
	if animated:
		key = Vector4i(node.get_instance_id() & 0x7fffffff, 1 << 30, 1, 0)
	var item: = _Item.new()
	item.node = node
	item.at = node.global_transform
	item.group = _groups.get(key)
	if item.group:
		item.group.bounds = item.group.bounds.merge(bounds)
	else:
		item.group = _Group.new()
		item.group.bounds = bounds
		item.group.needs_fog = needs_fog
		_groups[key] = item.group
	if animated:
		_make_mover(item, true)
	item.group.fade = maxf(item.group.fade, fade)
	_sorted_from = Vector3.INF
	item.group.items.append(item)
	if item.group.hidden:
		RenderingServer.instance_set_layer_mask(node.get_instance(), 0)
	_items[node.get_instance_id()] = item
	_order.append(node.get_instance_id())
	node.tree_exiting.connect(_release.bind(node.get_instance_id()), CONNECT_ONE_SHOT)


func _belongs_to_player(node: Node) -> bool:
	while node and node != _level:
		if node is CharacterBody3D or node is Player:
			return true
		node = node.get_parent()
	return false


func _is_animated(node: Node) -> bool:
	while node and node != _level:
		if node is Skeleton3D:
			return true
		node = node.get_parent()
	return false


func _make_mover(item: _Item, animated: bool) -> void :
	item.group.mover = item.node
	item.group.animated = animated
	_movers.append(item.group)


## CSG shapes store three separate vertices for every triangle and have no simpler versions for
## the distance, unlike imported models.
func _queue_refinement(node: CSGShape3D, mesh: ArrayMesh) -> void :
	var vertices: int = 0
	for i: int in mesh.get_surface_count():
		if node.material_override or not _is_discarded(mesh.surface_get_material(i)):
			vertices += mesh.surface_get_array_len(i)
	if vertices < REFINE_TRIANGLES * 3:
		return
	var refinement: = _Refinement.new()
	refinement.node = node
	refinement.original = mesh
	_refine_queue.append(refinement)


func _refine_next() -> void :
	if _refining:
		if not WorkerThreadPool.is_task_completed(_refine_task):
			return
		WorkerThreadPool.wait_for_task_completion(_refine_task)
		_use_refined(_refining)
		_refining = null
	while not _refining and not _refine_queue.is_empty():
		var next: _Refinement = _refine_queue.pop_back()
		if not _is_current(next):
			continue
		for i: int in next.original.get_surface_count():
			var material: Material = next.original.surface_get_material(i)
			if not next.node.material_override and _is_discarded(material):
				continue
			next.surfaces.append(next.original.surface_get_arrays(i))
			next.materials.append(material)
		_refining = next
		_refine_task = WorkerThreadPool.add_task(next.build, false, "Simplify level geometry")


## False once the shape is gone or has built itself a different mesh.
func _is_current(refinement: _Refinement) -> bool:
	if not is_instance_valid(refinement.node) or not refinement.node.is_inside_tree():
		return false
	var built: Array = refinement.node.get_meshes()
	return built.size() > 1 and built[1] == refinement.original


func _use_refined(refinement: _Refinement) -> void :
	if not _is_current(refinement):
		return
	var mesh: ArrayMesh = refinement.result.get_mesh()
	if not mesh or mesh.get_surface_count() != refinement.surfaces.size():
		return
	_refined.append(mesh)
	unprepared_count += 1
	RenderingServer.instance_set_base(refinement.node.get_instance(), mesh.get_rid())
	# Twice as careful as usual: glass shows its highlights, so changes stand out sooner.
	RenderingServer.instance_geometry_set_lod_bias(refinement.node.get_instance(), 2.0)
	if not _stripped.has(refinement.node):
		_stripped.append(refinement.node)


## 0 for solid materials: those are drawn before the fog, so the fog covers them. For glass, the
## distance at which it has faded away. Negative for anything that can be seen through the fog.
func _reach_of(material: Material) -> float:
	if not material:
		return 0.0
	if _reach.has(material):
		return _reach[material]
	var solid: bool = material.next_pass == null
	var fade: float = 0.0
	if material is BaseMaterial3D:
		solid = solid and material.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED\
		and material.blend_mode == BaseMaterial3D.BLEND_MODE_MIX and not material.no_depth_test\
		and material.stencil_mode == BaseMaterial3D.STENCIL_MODE_DISABLED
	elif material is ShaderMaterial and material.shader:
		if solid and material.shader.resource_path == GLASS_SHADER:
			var end: Variant = material.get_shader_parameter(&"fade_distance_end")
			fade = 113.0 if end == null else end as float
		else:
			solid = solid and _pattern.search(_comments.sub(material.shader.code, "", true)) == null
	else:
		solid = false
	_reach[material] = fade if solid else -1.0
	return _reach[material]


## The snow uses four-sided spheres, where half of the triangles have no area. Same shape without.
func _lighten(particles: GPUParticles3D) -> void :
	var ball: = particles.draw_pass_1 as SphereMesh
	if not ball or ball.radial_segments != 4 or ball.rings != 1 or not ball.material is BaseMaterial3D\
	or ball.material.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED or ball.material.albedo_texture:
		return
	if not _flake:
		var r: float = ball.radius
		var h: float = ball.height / 2.0
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(0, h, 0), Vector3(0, - h, 0), 
			Vector3(0, 0, r), Vector3(r, 0, 0), Vector3(0, 0, - r), Vector3( - r, 0, 0)])
		var index: = PackedInt32Array()
		for i: int in 4:
			var a: int = 2 + i
			var b: int = 2 + (i + 1) % 4
			index.append_array([0, b, a, 1, a, b])
		arrays[Mesh.ARRAY_INDEX] = index
		_flake = ArrayMesh.new()
		_flake.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		_flake.surface_set_material(0, ball.material)
	particles.draw_pass_1 = _flake


## Many meshes have surfaces whose material discards every pixel. They still cost a draw each, so
## swap in a copy without them. Returns the materials that are really drawn.
func _strip(node: GeometryInstance3D, mesh: Mesh) -> Array[Material]:
	if node.has_meta(ReadyShapes.META):
		prepared_count += 1
		stripped_count += node.get_meta(ReadyShapes.META).total - mesh.get_surface_count()
		if node.material_override:
			return [node.material_override]
		return ReadyShapes.materials_of(node)
	if node is CSGShape3D and _use_prepared_shape(node, mesh):
		if node.material_override:
			return [node.material_override]
		return _kept_materials(node, mesh)
	if node.material_override:
		return [node.material_override]
	var materials: Array[Material] = []
	var kept: Array[Material] = []
	for i: int in mesh.get_surface_count():
		materials.append(node.get_active_material(i) if node is MeshInstance3D else mesh.surface_get_material(i))
		if not _is_discarded(materials[i]):
			kept.append(materials[i])
	if kept.size() == materials.size() or not mesh is ArrayMesh or mesh.get_blend_shape_count() > 0:
		return materials
	if _use_prepared_model(node, mesh, materials):
		return kept

	# Copies of an object keep sharing one mesh, which lets the renderer draw them together.
	var key: Array = [mesh] + materials
	if not _lean.has(key):
		unprepared_count += 1
		_lean[key] = RenderingServer.mesh_create()
		for i: int in materials.size():
			if _is_discarded(materials[i]):
				continue
			# Copied as is, which keeps the simplified versions used at a distance.
			RenderingServer.mesh_add_surface(_lean[key], RenderingServer.mesh_get_surface(mesh.get_rid(), i))
			var at: int = RenderingServer.mesh_get_surface_count(_lean[key]) - 1
			RenderingServer.mesh_surface_set_material(_lean[key], at, materials[i].get_rid() if materials[i] else RID())
	stripped_count += materials.size() - kept.size()
	# If a CSG shape ever changes, it puts its own new mesh back by itself.
	var instance: RID = node.get_instance()
	RenderingServer.instance_set_base(instance, _lean[key])
	for i: int in kept.size():
		# Part of the new mesh now; the old overrides would land on the wrong surface.
		RenderingServer.instance_set_surface_override_material(instance, i, RID())
	_stripped.append(node)
	return kept


func _kept_materials(node: GeometryInstance3D, mesh: Mesh) -> Array[Material]:
	var kept: Array[Material] = []
	for i: int in mesh.get_surface_count():
		var material: Material = node.get_active_material(i) if node is MeshInstance3D else mesh.surface_get_material(i)
		if node.material_override or not _is_discarded(material):
			kept.append(material)
	return kept


func _use_prepared_shape(node: CSGShape3D, mesh: ArrayMesh) -> bool:
	if not _prepared:
		return false
	var shape: ArrayMesh = _prepared.find(PreparedShapes.shape_key(_level, node), mesh)
	var materials: Array[Material] = _kept_materials(node, mesh)
	if not shape or shape.get_surface_count() != materials.size():
		return false
	for i: int in materials.size():
		shape.surface_set_material(i, materials[i])
	var instance: RID = node.get_instance()
	RenderingServer.instance_set_base(instance, shape.get_rid())
	RenderingServer.instance_geometry_set_lod_bias(instance, 2.0)
	_stripped.append(node)
	_uses_prepared[node] = true
	prepared_count += 1
	stripped_count += mesh.get_surface_count() - materials.size()
	return true


func _use_prepared_model(node: GeometryInstance3D, mesh: ArrayMesh, materials: Array[Material]) -> bool:
	if not _prepared or not node is MeshInstance3D or mesh.resource_path.is_empty():
		return false
	var kept: Array[int] = []
	for i: int in materials.size():
		if not _is_discarded(materials[i]):
			kept.append(i)
	var model: ArrayMesh = _prepared.find(PreparedShapes.model_key(mesh, kept), mesh)
	if not model or model.get_surface_count() != kept.size():
		return false
	var instance: RID = node.get_instance()
	RenderingServer.instance_set_base(instance, model.get_rid())
	for i: int in kept.size():
		# On the object, as the same model can appear with different materials.
		var material: Material = materials[kept[i]]
		RenderingServer.instance_set_surface_override_material(instance, i, material.get_rid() if material else RID())
	_stripped.append(node)
	prepared_count += 1
	stripped_count += materials.size() - kept.size()
	return true


func _is_discarded(material: Material) -> bool:
	var shaded: = material as ShaderMaterial
	return shaded and shaded.shader and shaded.shader.code.contains("if (force_discard)")\
	and shaded.get_shader_parameter(&"force_discard") != false


## Anything that turns out to move gets its own bounds, read again every frame from then on.
func _follow_moved() -> void :
	for i: int in mini(CHECKS_PER_FRAME, _order.size()):
		_cursor = (_cursor + 1) % _order.size()
		var id: int = _order[_cursor]
		var item: _Item = _items.get(id)
		if item and item.node.has_meta(ReadyShapes.META) and ReadyShapes.check(item.node):
			replaced_count += 1
		if item and not item.group.mover and not item.node.global_transform.is_equal_approx(item.at):
			var group: = _Group.new()
			group.needs_fog = item.group.needs_fog
			group.fade = item.group.fade
			item.group.items.erase(item)
			item.group = group
			group.items.append(item)
			RenderingServer.instance_set_layer_mask(item.node.get_instance(), item.node.layers)
			_groups[Vector4i(id & 0x7fffffff, 1 << 30, 1, 0)] = group
			_sorted_from = Vector3.INF
			_make_mover(item, false)


func _release(id: int) -> void :
	var item: _Item = _items.get(id)
	if not item:
		return
	_items.erase(id)
	item.group.items.erase(item)
	if item.group.mover:
		_movers.erase(item.group)
		_groups.erase(_groups.find_key(item.group))
		_close_calls.erase(item.group)
	if is_instance_valid(item.node):
		RenderingServer.instance_set_layer_mask(item.node.get_instance(), item.node.layers)


func _cull() -> void :
	if _groups.is_empty() or not is_instance_valid(view):
		return
	var camera: Camera3D = view.get_camera_3d()
	if not camera:
		return
	var at: Transform3D = camera.get_camera_transform()
	var limit: float = _fog_end(at.origin) + MARGIN
	for group: _Group in _movers:
		var now: Transform3D = group.mover.global_transform
		if now == group.mover_at:
			continue
		group.mover_at = now
		var box: AABB = group.mover.get_meta(ReadyShapes.META).box if group.mover.has_meta(ReadyShapes.META) else group.mover.get_aabb()
		if group.animated:
			# Bones can stretch a model well past its resting size.
			box = box.grow(box.get_longest_axis_size())
		group.bounds = now * box
		if not group.close_call:
			group.close_call = true
			_close_calls.append(group)

	var size: Vector2 = view.size
	var up: float = tan(deg_to_rad(camera.fov) / 2.0)
	var widest: float = sqrt(1.0 + up * up * (1.0 + pow(size.x / maxf(size.y, 1.0), 2.0)))
	if limit != _sorted_limit or widest > _sorted_widest or at.origin.distance_squared_to(_sorted_from) > SORT_DISTANCE * SORT_DISTANCE:
		_sort_groups(at.origin, limit, widest * 1.1)

	var forward: Vector3 = - at.basis.z.normalized()
	var reach: Vector3 = forward.abs() * 0.5
	for group: _Group in _close_calls:
		var bounds: AABB = group.bounds
		var nearest: float = (bounds.position + bounds.size * 0.5 - at.origin).dot(forward) - bounds.size.dot(reach)
		var from: float = maxf(limit if group.needs_fog else 0.0, group.fade + MARGIN)
		if (nearest > from) != group.hidden:
			_set_hidden(group, not group.hidden)


## Most groups are either so near that no camera angle hides them, or so far that none shows them.
## Only the ones in between depend on where the camera looks, and need checking on every frame.
## [param widest] is how much further away a point in the corner of the screen is than its depth.
func _sort_groups(from: Vector3, limit: float, widest: float) -> void :
	_sorted_from = from
	_sorted_limit = limit
	_sorted_widest = widest
	_close_calls.clear()
	for group: _Group in _groups.values():
		var bounds: AABB = group.bounds
		var end: float = maxf(limit if group.needs_fog else 0.0, group.fade + MARGIN)
		var offset: Vector3 = (bounds.position + bounds.size * 0.5 - from).abs()
		var half: Vector3 = bounds.size * 0.5
		var farthest: float = (offset + half).length() + SORT_DISTANCE
		var nearest: float = (offset - half).max(Vector3.ZERO).length() - SORT_DISTANCE
		group.close_call = farthest >= end and nearest <= end * widest
		if group.close_call:
			_close_calls.append(group)
		elif group.hidden != (nearest > end):
			_set_hidden(group, not group.hidden)


## Depth from which the fog hides everything, as seen from [param from].
func _fog_end(from: Vector3) -> float:
	var end: float = INF
	for fog: MeshInstance3D in _fogs:
		if not is_instance_valid(fog) or not fog.is_visible_in_tree():
			continue
		var material: = fog.material_override as ShaderMaterial
		if not material:
			continue
		var fog_range: Variant = material.get_shader_parameter(&"range")
		if fog.global_position.distance_to(from) > (16384.0 if fog_range == null else fog_range as float) - 1.0:
			continue
		var depth: Variant = material.get_shader_parameter(&"depth_end")
		end = minf(end, 100.0 if depth == null else depth as float)
	return end


func get_sorted_from() -> Vector3:
	return _sorted_from


## True when nothing can show [param node]: not turning the camera, and not moving it a little.
func is_out_of_sight(node: GeometryInstance3D) -> bool:
	if not node.is_visible_in_tree():
		return true
	var item: _Item = _items.get(node.get_instance_id())
	if not item or not _sorted_from.is_finite():
		return false
	var end: float = maxf(_sorted_limit if item.group.needs_fog else 0.0, item.group.fade + MARGIN)
	var bounds: AABB = item.group.bounds
	var offset: Vector3 = (bounds.position + bounds.size * 0.5 - _sorted_from).abs()
	return (offset - bounds.size * 0.5).max(Vector3.ZERO).length() > end * _sorted_widest + SORT_DISTANCE * 3.0


func _set_hidden(group: _Group, hidden: bool) -> void :
	group.hidden = hidden
	for item: _Item in group.items:
		if is_instance_valid(item.node):
			RenderingServer.instance_set_layer_mask(item.node.get_instance(), 0 if hidden else item.node.layers)
