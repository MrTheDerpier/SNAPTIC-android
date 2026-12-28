class_name ReadyShapes
extends Resource
## Mobile only. The level is built out of hundreds of CSG shapes, which the engine carves out of their
## pieces again every time the level loads, with the game frozen for seconds. bake_shapes.gd does
## that ahead of time. The pieces are then left out by hiding them, and each shape gets its finished
## mesh and collision instead. All nodes stay where the game expects them.

const PATH: String = "res://mobile/ready_shapes.res"
## Holds the entry, on shapes that use one.
const META: StringName = &"ready_made"
## The mesh the engine built out of what is left of the shape. A new one means that it took over again.
const BUILT_META: StringName = &"ready_made_over"

## By path in the level: mesh, sources (for each surface, the node with its material), total (surfaces
## before stripping), box, lods, faces (collision, if any) and pieces (number of CSG children).
@export var entries: Dictionary[String, Dictionary] = {}
@export var level_path: String = ""


## The pieces that make up a shape, not counting it, or null when it can not be prepared: hiding
## the pieces would also hide something else inside of them.
static func pieces_of(shape: CSGShape3D) -> Variant:
	var pieces: Array[CSGShape3D] = []
	var open: Array[CSGShape3D] = [shape]
	while not open.is_empty():
		var parent: CSGShape3D = open.pop_back()
		for child: Node in parent.get_children():
			if child is CSGShape3D:
				open.append(child)
				pieces.append(child)
			elif parent != shape and child is Node3D:
				return null
	return pieces


## Has to run right after the level was added, before the engine gets to its queue of shapes to build.
func apply(level: Node) -> void :
	if level.scene_file_path != level_path:
		return
	var shapes: Array[CSGShape3D] = []
	for path: String in entries:
		var shape: = level.get_node_or_null(path) as CSGShape3D
		if not shape or not shape.is_root_shape() or shape.has_meta(META):
			continue
		var entry: Dictionary = entries[path]
		var body: RID = shape._get_root_collision_instance()
		if entry.has("faces") != body.is_valid():
			continue
		for child: Node in shape.get_children():
			if child is CSGShape3D:
				child.visible = false
		shape.set_meta(META, entry)
		if body.is_valid():
			# Its own collision is that of the shape without its pieces.
			PhysicsServer3D.body_set_shape_disabled(body, 0, true)
			PhysicsServer3D.body_add_shape(body, (entry.faces as ConcavePolygonShape3D).get_rid())
		shapes.append(shape)
	# These place the caps of glass tubes, which are part of the finished shape already. Moving a
	# piece makes the engine build the shape again.
	for mover: RemoteTransform3D in level.find_children("*", "RemoteTransform3D", true, false):
		var piece: = mover.get_node_or_null(mover.remote_path) as CSGShape3D
		if piece and not piece.is_root_shape() and _is_ready(piece):
			mover.remote_path = NodePath()
	_show.call_deferred(shapes)


## The engine has now built what is left of the shapes, and shows that.
func _show(shapes: Array[CSGShape3D]) -> void :
	for shape: Variant in shapes:
		if is_instance_valid(shape):
			show_on(shape)


static func _is_ready(piece: Node) -> bool:
	while piece is CSGShape3D:
		if piece.has_meta(META):
			return true
		piece = piece.get_parent()
	return false


## Puts the finished shape back if the engine has replaced it. Returns whether it had.
static func check(shape: CSGShape3D) -> bool:
	if shape.get_meta(BUILT_META, 0) == _built_id(shape):
		return false
	show_on(shape)
	return true


static func _built_id(shape: CSGShape3D) -> int:
	var built: Array = shape.get_meshes()
	return built[1].get_instance_id() if built.size() > 1 else 0


static func show_on(shape: CSGShape3D) -> void :
	var entry: Dictionary = shape.get_meta(META)
	var instance: RID = shape.get_instance()
	shape.set_meta(BUILT_META, _built_id(shape))
	RenderingServer.instance_set_base(instance, (entry.mesh as ArrayMesh).get_rid())
	if entry.lods:
		RenderingServer.instance_geometry_set_lod_bias(instance, 2.0)
	var materials: Array[Material] = materials_of(shape)
	for i: int in materials.size():
		RenderingServer.instance_set_surface_override_material(instance, i, materials[i].get_rid() if materials[i] else RID())


static func materials_of(shape: CSGShape3D) -> Array[Material]:
	var materials: Array[Material] = []
	for source: String in shape.get_meta(META).sources:
		materials.append(shape.get_node(source).material if source else null)
	return materials
