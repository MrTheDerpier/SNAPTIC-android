extends Node3D
## What you see of one cable: the cord, the plug, and the socket or router that it goes in to.
## It stays around for a moment after it was pulled out, to wind itself up.

const COLORS: Dictionary[String, Color] = {
	"Blue": Color(0.16, 0.55, 1.0), 
	"Yellow": Color(1.0, 0.78, 0.12), 
	"Pink": Color(1.0, 0.35, 0.72), 
	"Green": Color(0.25, 0.85, 0.4), 
	"Grey": Color(0.72, 0.74, 0.8), 
	"RGB": Color(1.0, 1.0, 1.0), 
}
const RINGS: int = 28
const SIDES: int = 6
const PLUG_LENGTH: float = 0.62
const WIND_UP_SECONDS: float = 0.22
const INK: = Color(0.07, 0.06, 0.16)
const PAPER: = Color(0.9, 0.93, 1.0)
const METAL: = Color(1.0, 0.76, 0.22)

static var _tube: ArrayMesh
static var _plug_mesh: ArrayMesh
static var _socket_mesh: ArrayMesh
static var _router_mesh: ArrayMesh
static var _light_mesh: BoxMesh
static var _paint: StandardMaterial3D

## Swings when the cable is pulled tight or thrown, and calms down by itself.
var wave: float = 0.0
var is_router: bool = false

var _shader: Shader
var _color_name: String
var _parts: Array[MeshInstance3D] = []
var _plug: MeshInstance3D
var _base: Node3D
var _lights: Array[MeshInstance3D] = []
var _light_materials: Array[StandardMaterial3D] = []
var _blink: float = 0.0
var _winding: float = -1.0
var _wind_from: Vector3
var _hand: Vector3
var _hover: float = 0.0


func setup(shader: Shader, color_name: String) -> void:
	_shader = shader
	_color_name = color_name
	top_level = true
	_build_meshes()
	_plug = _add_mesh(self, _plug_mesh)


## For a few frames only.
func show_tiny(at: Vector3) -> void:
	connect_at(Vector3.ZERO, Vector3.BACK, false)
	set_process(false)
	_draw_part(0, Vector3.ZERO, Vector3.FORWARD, 0.0, 0.0, 0.0)
	for part: MeshInstance3D in _parts:
		(part.material_override as ShaderMaterial).set_shader_parameter(&"to_point", at + Vector3.UP * 0.01)
		(part.material_override as ShaderMaterial).set_shader_parameter(&"from_point", at)
		(part.material_override as ShaderMaterial).set_shader_parameter(&"radius", 0.001)
		part.custom_aabb = AABB(at - Vector3.ONE * 0.1, Vector3.ONE * 0.2)
	for mesh: Node3D in [_plug, _base]:
		mesh.scale = Vector3.ONE * 0.002
		mesh.position = at
	get_tree().create_timer(0.4).timeout.connect(queue_free)


#region Every frame

## Draws the cord from the plug along [param bends] to the hand. [param slack] is how much longer than that
## it is.
func lay(plug: Vector3, normal: Vector3, bends: Array[Vector3], hand: Vector3, slack: float) -> void:
	_hand = hand
	var next: Vector3 = hand if bends.is_empty() else bends[0]
	# Straight into the socket at first, then it bends towards the player.
	var out: Vector3 = (normal * 0.55 + plug.direction_to(next)).normalized()
	if out.is_zero_approx():
		out = normal
	_place_plug(plug, out)
	var from: Vector3 = plug + out * PLUG_LENGTH
	var points: Array[Vector3] = [from]
	points.append_array(bends)
	points.append(hand)
	var offset: float = 0.0
	for i: int in points.size() - 1:
		var is_last: bool = i == points.size() - 2
		var length: float = points[i].distance_to(points[i + 1])
		var sag: float = clampf(sqrt(maxf(slack, 0.0) * length * 0.375), 0.0, 4.0) if is_last else 0.0
		_draw_part(i, points[i], points[i + 1], sag, wave if is_last else 0.0, offset)
		offset += length
	for i: int in range(points.size() - 1, _parts.size()):
		_parts[i].visible = false


func _process(delta: float) -> void:
	wave = move_toward(wave * exp(-7.0 * delta), 0.0, 0.02 * delta)
	_blink -= delta
	if _blink <= 0.0 and not _lights.is_empty():
		_blink = randf_range(0.04, 0.16)
		for light: MeshInstance3D in _lights:
			light.visible = randf() < 0.65
	if is_router and _base and _winding < 0.0:
		_hover += delta
		_base.position.y = _plug.position.y + 0.1 + sin(_hover * 3.0) * 0.06
	if _winding >= 0.0:
		_wind_up(delta)


func pull_out(hand: Vector3) -> void:
	if _winding >= 0.0:
		return
	_winding = 0.0
	_hand = hand
	_wind_from = _plug.position
	wave = 0.5
	if _base:
		var tween: Tween = create_tween()
		tween.tween_property(_base, ^"scale", Vector3.ONE * 0.01, WIND_UP_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)


## Where the hand is while it winds up.
func keep_hand(hand: Vector3) -> void:
	_hand = hand


func _wind_up(delta: float) -> void:
	_winding += delta / WIND_UP_SECONDS
	if _winding >= 1.0:
		queue_free()
		set_process(false)
		hide()
		return
	var at: Vector3 = _wind_from.lerp(_hand, _winding * _winding)
	var out: Vector3 = at.direction_to(_hand)
	_place_plug(at, out if not out.is_zero_approx() else Vector3.UP)
	_draw_part(0, at + out * minf(PLUG_LENGTH, at.distance_to(_hand)), _hand, 0.0, wave, 0.0)
	for i: int in range(1, _parts.size()):
		_parts[i].visible = false

#endregion


#region Parts

## The plug is in: [param solid] says whether to put a socket on a wall or a router in the sky there.
func connect_at(at: Vector3, normal: Vector3, solid: bool) -> void:
	is_router = not solid
	_base = Node3D.new()
	add_child(_base)
	_add_mesh(_base, _socket_mesh if solid else _router_mesh)
	for i: int in 2 if solid else 4:
		var light: MeshInstance3D = _add_mesh(_base, _light_mesh)
		var material: = StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = Color(0.35, 1.0, 0.45) if i % 2 == 0 else Color(1.0, 0.62, 0.15)
		light.material_override = material
		light.position = Vector3(-0.27 + 0.54 * i, 0.32, 0.11) if solid else Vector3(-0.36 + 0.24 * i, 0.2, 0.52)
		_lights.append(light)
	move_base(at, normal)
	if not solid:
		var camera: Camera3D = get_viewport().get_camera_3d()
		if camera:
			_base.rotation.y = camera.global_rotation.y
	_base.scale = Vector3.ONE * 0.05
	var tween: Tween = create_tween()
	tween.tween_property(_base, ^"scale", Vector3.ONE, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	wave = 0.35


func move_base(at: Vector3, normal: Vector3) -> void:
	if not _base:
		return
	_base.position = at
	if not is_router and not normal.is_zero_approx():
		var up: Vector3 = Vector3.UP if absf(normal.y) < 0.95 else Vector3.BACK
		_base.basis = Basis.looking_at(-normal, up).scaled_local(_base.basis.get_scale())


func _place_plug(at: Vector3, out: Vector3) -> void:
	_plug.position = at
	var up: Vector3 = Vector3.UP if absf(out.y) < 0.95 else Vector3.BACK
	_plug.basis = Basis.looking_at(-out, up)


func _draw_part(index: int, from: Vector3, to: Vector3, sag: float, swing: float, offset: float) -> void:
	while index >= _parts.size():
		var made: MeshInstance3D = _add_mesh(self, _tube)
		var paint: = ShaderMaterial.new()
		paint.shader = _shader
		var color: Color = COLORS.get(_color_name, COLORS["Blue"])
		paint.set_shader_parameter(&"color", color)
		paint.set_shader_parameter(&"rgb", 1.0 if _color_name == "RGB" else 0.0)
		made.material_override = paint
		_parts.append(made)
	var part: MeshInstance3D = _parts[index]
	var material: ShaderMaterial = part.material_override as ShaderMaterial
	if not material:
		return
	part.visible = true
	material.set_shader_parameter(&"from_point", from)
	material.set_shader_parameter(&"to_point", to)
	material.set_shader_parameter(&"sag", sag)
	material.set_shader_parameter(&"wave", swing)
	material.set_shader_parameter(&"offset", offset)
	# The engine only knows the mesh, not what the shader makes of it.
	part.custom_aabb = AABB(from, Vector3.ZERO).expand(to).expand(from.lerp(to, 0.5) + Vector3.DOWN * sag).grow(0.3 + swing)


static func _add_mesh(parent: Node3D, mesh: Mesh) -> MeshInstance3D:
	var node: = MeshInstance3D.new()
	node.mesh = mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	return node

#endregion


#region Meshes, made once

static func _build_meshes() -> void:
	if _tube:
		return
	_tube = _make_tube()
	_paint = StandardMaterial3D.new()
	_paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_paint.vertex_color_use_as_albedo = true
	_light_mesh = BoxMesh.new()
	_light_mesh.size = Vector3(0.1, 0.07, 0.04)

	# Everything looks along +z, away from the wall.
	var plug: = SurfaceTool.new()
	plug.begin(Mesh.PRIMITIVE_TRIANGLES)
	_box(plug, Vector3(0, 0, 0.17), Vector3(0.3, 0.22, 0.34), PAPER)
	for i: int in 4:
		_box(plug, Vector3(-0.105 + 0.07 * i, 0.115, 0.1), Vector3(0.035, 0.02, 0.2), METAL)
	_box(plug, Vector3(0, -0.14, 0.2), Vector3(0.1, 0.05, 0.3), PAPER.darkened(0.2))
	_box(plug, Vector3(0, 0, 0.43), Vector3(0.18, 0.16, 0.2), INK.lightened(0.15))
	_box(plug, Vector3(0, 0, 0.57), Vector3(0.12, 0.12, 0.12), INK.lightened(0.05))
	_plug_mesh = _finish(plug)

	var socket: = SurfaceTool.new()
	socket.begin(Mesh.PRIMITIVE_TRIANGLES)
	_box(socket, Vector3(0, 0, 0.02), Vector3(1.0, 1.0, 0.08), Color(0.52, 0.5, 0.86))
	_box(socket, Vector3(0, 0, 0.06), Vector3(0.88, 0.88, 0.08), PAPER)
	_box(socket, Vector3(0, -0.02, 0.09), Vector3(0.46, 0.38, 0.05), INK)
	_box(socket, Vector3(0, -0.34, 0.1), Vector3(0.4, 0.06, 0.02), Color(0.52, 0.5, 0.86))
	_socket_mesh = _finish(socket)

	var router: = SurfaceTool.new()
	router.begin(Mesh.PRIMITIVE_TRIANGLES)
	_box(router, Vector3(0, 0.2, 0), Vector3(1.5, 0.34, 1.0), INK.lightened(0.18))
	_box(router, Vector3(0, 0.38, 0), Vector3(1.36, 0.04, 0.86), Color(0.52, 0.5, 0.86))
	_box(router, Vector3(0, 0.2, 0.5), Vector3(1.2, 0.16, 0.02), INK)
	for side: float in [-1.0, 1.0]:
		_box(router, Vector3(0.6 * side, 0.85, -0.4), Vector3(0.09, 1.0, 0.09), INK.lightened(0.1))
		_box(router, Vector3(0.6 * side, 1.37, -0.4), Vector3(0.13, 0.12, 0.13), Color(1.0, 0.35, 0.45))
	_router_mesh = _finish(router)


static func _finish(tool: SurfaceTool) -> ArrayMesh:
	tool.set_material(_paint)
	return tool.commit()


## Light from above is painted on, so it looks the same everywhere.
static func _box(tool: SurfaceTool, center: Vector3, size: Vector3, color: Color) -> void:
	for axis: int in 3:
		for direction: float in [-1.0, 1.0]:
			var normal: = Vector3.ZERO
			normal[axis] = direction
			var u: = Vector3.ZERO
			u[(axis + 1) % 3] = 1.0
			var v: Vector3 = normal.cross(u)
			var shade: float = 0.8 + 0.2 * normal.y + 0.1 * normal.z - 0.06 * absf(normal.x)
			tool.set_color(Color(color.r * shade, color.g * shade, color.b * shade))
			for corner: Vector2 in [Vector2(-1, -1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1), Vector2(-1, 1), Vector2(1, 1)]:
				tool.add_vertex(center + (normal + u * corner.x + v * corner.y) * size * 0.5)


static func _make_tube() -> ArrayMesh:
	var points: = PackedVector3Array()
	var indices: = PackedInt32Array()
	for ring: int in RINGS + 1:
		for side: int in SIDES:
			var angle: float = TAU * side / SIDES
			points.append(Vector3(cos(angle), sin(angle), float(ring) / RINGS))
	for ring: int in RINGS:
		for side: int in SIDES:
			var a: int = ring * SIDES + side
			var b: int = ring * SIDES + (side + 1) % SIDES
			indices.append_array([a, a + SIDES, b, b, a + SIDES, b + SIDES])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh: = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

#endregion
