extends StaticBody3D
## One solid error message in the world. Its top side is at y = 0, with the title bar towards -z.

const Art = preload("window_art.gd")
## Meters per pixel of the picture, at size 1.
const SCALE: float = 0.0082
const THICKNESS: float = 0.1
const SOLID_THICKNESS: float = 0.3
const CORNER: float = 0.12

var half: Vector2
var look: MeshInstance3D
var _solid: CollisionShape3D
var _tween: Tween


func setup(mesh: Mesh, material: Material, shape: Shape3D, p_half: Vector2) -> void :
	half = p_half
	collision_layer = 1
	collision_mask = 0
	# Or a finger that wants to grab Anon would grab this.
	input_ray_pickable = false
	_solid = CollisionShape3D.new()
	_solid.shape = shape
	_solid.position.y = -SOLID_THICKNESS * 0.5
	add_child(_solid)
	look = MeshInstance3D.new()
	look.mesh = mesh
	look.material_override = material
	look.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(look)


func pop_in() -> void :
	look.scale = Vector3(0.35, 1.0, 0.35)
	_restart_tween()
	_tween.tween_property(look, ^"scale", Vector3.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Whether [param point] is right above it, at most [param above] higher.
func is_under(point: Vector3, above: float, below: float = 0.3, margin: float = 0.0) -> bool:
	var local: Vector3 = global_transform.affine_inverse() * point
	return absf(local.x) <= half.x + margin and absf(local.z) <= half.y + margin and local.y <= above and local.y >= -below


func is_on_ok(point: Vector3) -> bool:
	var local: Vector3 = global_transform.affine_inverse() * point
	var pixel: = Vector2(local.x / half.x + 1.0, local.z / half.y + 1.0) * 0.5 * Art.SIZE
	return Art.OK_RECT.grow(18.0).has_point(pixel)


func press() -> void :
	_restart_tween()
	look.scale = Vector3.ONE
	look.position.y = -0.16
	_tween.tween_property(look, ^"position:y", 0.0, 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


func drop_out() -> void :
	_solid.disabled = true


## Shrinks away, the way windows do.
func close() -> void :
	drop_out()
	_restart_tween()
	_tween.tween_property(look, ^"scale", Vector3(0.01, 1.0, 0.01), 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	_tween.tween_callback(queue_free)


## Goes white, stops being solid and falls out of the sky.
func crash(delay: float, started: Callable) -> void :
	var material: = look.material_override.duplicate() as ShaderMaterial
	if material:
		material.set_shader_parameter(&"veil", 0.0)
		look.material_override = material
	_restart_tween()
	look.scale = Vector3.ONE
	if material:
		_tween.tween_property(material, ^"shader_parameter/veil", 1.0, 0.15)
	_tween.tween_interval(delay + 0.1)
	_tween.tween_callback(drop_out)
	if started.is_valid():
		_tween.tween_callback(started)
	var spin: = Vector3(randf_range(-1.6, 1.6), randf_range(-0.8, 0.8), randf_range(-1.6, 1.6))
	_tween.tween_property(look, ^"position", Vector3(0.0, -22.0, 0.0), 1.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_tween.parallel().tween_property(look, ^"rotation", spin, 1.1)
	_tween.tween_callback(queue_free)


func _restart_tween() -> void :
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.set_process_mode(Tween.TWEEN_PROCESS_IDLE)


## A flat plate with round corners, so the picture needs no see-through parts.
static func make_mesh(p_half: Vector2) -> ArrayMesh:
	var outline: PackedVector2Array = []
	for corner: int in 4:
		var side: Vector2 = [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)][corner]
		for step: int in 5:
			var angle: float = (corner + step / 4.0) * PI * 0.5
			outline.append((p_half - Vector2.ONE * CORNER) * side + Vector2.from_angle(angle) * CORNER)
	var tool: = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count: int = outline.size()
	for i: int in count:
		var a: Vector2 = outline[i]
		var b: Vector2 = outline[(i + 1) % count]
		_add_triangle(tool, p_half, [a, b, Vector2.ZERO], [0.0, 0.0, 0.0], 1.0)
		_add_triangle(tool, p_half, [b, a, Vector2.ZERO], [-THICKNESS, -THICKNESS, -THICKNESS], 0.7)
		_add_triangle(tool, p_half, [b, a, a], [0.0, 0.0, -THICKNESS], 0.55)
		_add_triangle(tool, p_half, [b, a, b], [0.0, -THICKNESS, -THICKNESS], 0.55)
	return tool.commit()


static func _add_triangle(tool: SurfaceTool, p_half: Vector2, points: Array[Vector2], heights: Array[float], shade: float) -> void :
	for i: int in 3:
		tool.set_color(Color(shade, shade, shade))
		tool.set_uv((points[i] / p_half * 0.985 + Vector2.ONE) * 0.5)
		tool.set_normal(Vector3.UP)
		tool.add_vertex(Vector3(points[i].x, heights[i], points[i].y))
