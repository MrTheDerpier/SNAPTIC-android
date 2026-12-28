extends Node3D
## A giant desktop, high above the level: out of sight, and out of reach of its fog, zones and death planes.
## Everything is made here in code, and is gone again after the fight.

const Art = preload("art.gd")

## The highest thing in the main level is at 1450 meters, and the camera sees 4000 meters far.
const PLACE: Vector3 = Vector3(0.0, 6000.0, 0.0)
const HALF: Vector2 = Vector2(34.0, 26.0)
## The desktop goes on behind the walls, so that the camera has a floor below it there too.
const BORDER: float = 14.0
const WALL_HEIGHT: float = 45.0
const SPAWN: Vector3 = Vector3(0.0, 0.1, 15.0)
const KEYS: Array[Vector3] = [Vector3(-27.0, 0.0, 0.0), Vector3(27.0, 0.0, 0.0)]
const KEY_SIZE: Vector3 = Vector3(4.0, 0.3, 10.0)
const KEY_JUMP: float = 23.0
const TABLES: Array[Vector3] = [Vector3(-18.0, 0.0, -13.0), Vector3(18.0, 0.0, -13.0), Vector3(-18.0, 0.0, 13.0), Vector3(18.0, 0.0, 13.0)]
const TABLE_SIZE: Vector3 = Vector3(9.0, 1.4, 6.5)
const WALLS_AND_FLOORS: int = 1
const WALL_JUMPABLE: int = 64

## Plays a sound: name, place, pitch.
var play: Callable

var _time: float = 0.0
var _wall_paint: ShaderMaterial
var _keys: Array[Node3D] = []
var _pressed: Array[float] = [0.0, 0.0]
var _floating: Array[Node3D] = []
var _clock: Label3D
var _shown_second: int = -1
var _font: Font


func build(floor_shader: Shader, sky_shader: Shader, wall_shader: Shader) -> void:
	top_level = true
	global_position = PLACE
	_font = load("res://ui/_shared/fonts/arimo/static/Arimo-Bold.ttf") as Font

	var ground: = ShaderMaterial.new()
	ground.shader = floor_shader
	ground.set_shader_parameter(&"half_size", HALF)
	ground.set_shader_parameter(&"logo", Art.picture(Art.ARROW))
	var whole: Vector2 = (HALF + Vector2.ONE * BORDER) * 2.0
	var plane: = PlaneMesh.new()
	plane.size = whole
	_add_mesh(plane, ground, Vector3.ZERO)
	_add_body(Vector3(HALF.x * 2.0 + 8.0, 4.0, HALF.y * 2.0 + 8.0), Vector3(0.0, -2.0, 0.0), WALLS_AND_FLOORS)
	# The side of the desktop, for whoever looks down from up high.
	_add_box(Vector3(whole.x + 1.6, 2.0, whole.y + 1.6), Vector3(0.0, -1.02, 0.0), Color(0.16, 0.17, 0.55))

	_wall_paint = ShaderMaterial.new()
	_wall_paint.shader = wall_shader
	for side: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		var away: float = HALF.x if side.x != 0.0 else HALF.y
		var wide: float = HALF.y * 2.0 if side.x != 0.0 else HALF.x * 2.0
		var along: = Vector3(absf(side.z), 0.0, absf(side.x))
		_add_body(side.abs() * 4.0 + along * (wide + 8.0) + Vector3.UP * WALL_HEIGHT, side * (away + 2.0) + Vector3.UP * WALL_HEIGHT * 0.5, WALLS_AND_FLOORS)
		var pane: = QuadMesh.new()
		pane.size = Vector2(wide, 16.0)
		var glass: MeshInstance3D = _add_mesh(pane, _wall_paint, side * (away - 0.02) + Vector3.UP * 8.0)
		glass.rotation.y = PI * 0.5 if side.x != 0.0 else 0.0
		_add_box(side.abs() * 0.8 + along * (wide + BORDER * 2.0 + 1.6) + Vector3.UP * 0.5, side * (away + BORDER + 0.4) + Vector3.UP * 0.25, Color(0.22, 0.24, 0.9))

	for at: Vector3 in TABLES:
		_add_table(at)
	for at: Vector3 in KEYS:
		_add_key(at)
	_add_taskbar()
	_add_window(Vector3(-52.0, 14.0, -24.0), 0.75, "homework.doc")
	_add_window(Vector3(52.0, 17.0, -22.0), -0.75, "you_lose.png")
	_add_window(Vector3(-56.0, 19.0, 18.0), 1.9, "untitled (3)")
	_add_window(Vector3(56.0, 13.0, 16.0), -1.9, "trash.exe")
	var icons: Array[PackedStringArray] = [Art.FOLDER, Art.PAGE, Art.HOURGLASS, Art.OPEN_HAND]
	for i: int in 8:
		var angle: float = TAU * (i + 0.5) / 8.0
		var icon: = MeshInstance3D.new()
		icon.mesh = Art.model(icons[i % icons.size()], 0.75, 1.8, Vector2(6.0, 6.0))
		icon.material_override = Art.material()
		_float(icon, Vector3(sin(angle) * 66.0, 10.0 + 9.0 * (i % 3), cos(angle) * 60.0))
		icon.rotation.y = angle + PI

	var dome: = SphereMesh.new()
	dome.radius = 420.0
	dome.height = 840.0
	dome.radial_segments = 32
	dome.rings = 16
	var sky: = ShaderMaterial.new()
	sky.shader = sky_shader
	sky.render_priority = -100
	_add_mesh(dome, sky, Vector3.ZERO)


func get_spawn() -> Vector3:
	return global_position + SPAWN


## Whether somebody is on the desktop, or in the air above it.
func has(at: Vector3) -> bool:
	var inside: Vector3 = at - global_position
	return absf(inside.x) < HALF.x + 3.0 and absf(inside.z) < HALF.y + 3.0 and inside.y > -8.0 and inside.y < 120.0


## Whether somebody is up here at all, and not in the level.
func is_near(at: Vector3) -> bool:
	return at.distance_to(global_position) < 3000.0


func show_time(seconds: float) -> void:
	if not _clock or int(seconds) == _shown_second:
		return
	_shown_second = int(seconds)
	_clock.text = "%d:%02d" % [_shown_second / 60, _shown_second % 60]


func _physics_process(delta: float) -> void:
	_time += delta
	for i: int in _floating.size():
		var node: Node3D = _floating[i]
		node.position.y += sin(_time * 0.8 + i * 1.7) * 0.5 * delta
	var player: Player = Global.get_player()
	if not is_instance_valid(player) or not player.is_node_ready() or not player.get_current_body():
		return
	var at: Vector3 = player.get_current_body().global_position
	_wall_paint.set_shader_parameter(&"player", at)
	for i: int in _keys.size():
		_pressed[i] = maxf(_pressed[i] - delta, 0.0)
		_keys[i].position.y = -0.22 * smoothstep(0.0, 0.35, _pressed[i])
		var from_key: Vector3 = at - global_position - KEYS[i]
		if _pressed[i] <= 0.0 and absf(from_key.x) < KEY_SIZE.x * 0.5 and absf(from_key.z) < KEY_SIZE.z * 0.5 and from_key.y < 0.9 and player.velocity.y < 1.0:
			_pressed[i] = 0.5
			var velocity: Vector3 = player.velocity
			player.velocity = Vector3(velocity.x, KEY_JUMP, velocity.z)
			if play.is_valid():
				play.call(&"press", at, 0.7)
				play.call(&"bop", at, 1.3)


#region Building blocks

func _add_table(at: Vector3) -> void:
	_add_body(TABLE_SIZE, at + Vector3.UP * TABLE_SIZE.y * 0.5, WALLS_AND_FLOORS | WALL_JUMPABLE)
	_add_box(TABLE_SIZE, at + Vector3.UP * TABLE_SIZE.y * 0.5, Color(0.24, 0.27, 0.92))
	# It is a window that lies on its back.
	var top: float = TABLE_SIZE.y + 0.02
	_add_flat(Vector2(TABLE_SIZE.x - 0.5, TABLE_SIZE.z - 0.5), at + Vector3(0.0, top, 0.0), Color(0.93, 0.94, 1.0))
	_add_flat(Vector2(TABLE_SIZE.x - 0.5, 1.1), at + Vector3(0.0, top + 0.02, -TABLE_SIZE.z * 0.5 + 0.8), Color(0.07, 0.07, 0.95))
	_add_flat(Vector2(0.7, 0.7), at + Vector3(TABLE_SIZE.x * 0.5 - 0.85, top + 0.04, -TABLE_SIZE.z * 0.5 + 0.8), Color(1.0, 0.3, 0.42))
	for i: int in 3:
		_add_flat(Vector2(TABLE_SIZE.x - (2.0 if i < 2 else 4.5), 0.35), at + Vector3(0.0 if i < 2 else -1.25, top + 0.02, -0.6 + i * 1.1), Color(0.66, 0.7, 1.0))


func _add_key(at: Vector3) -> void:
	var key: = Node3D.new()
	key.position = at
	add_child(key)
	_keys.append(key)
	for part: Array in [[KEY_SIZE, 0.15, Color(0.62, 0.64, 0.86)], [KEY_SIZE - Vector3(0.7, 0.0, 0.7), 0.22, Color(1.0, 1.0, 1.0)]]:
		var box: = BoxMesh.new()
		box.size = part[0]
		var node: = MeshInstance3D.new()
		node.mesh = box
		node.material_override = _paint(part[2])
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.position.y = part[1]
		key.add_child(node)
	var label: Label3D = _add_label("SPACE", 0.02, Color(0.1, 0.1, 0.7), key)
	label.position.y = 0.4
	label.rotation = Vector3(-PI * 0.5, PI * 0.5 if at.x > 0.0 else -PI * 0.5, 0.0)


func _add_taskbar() -> void:
	const TALL: float = 6.0
	var at: = Vector3(0.0, TALL * 0.5, -HALF.y - 2.4)
	_add_box(Vector3(HALF.x * 2.0 + 1.6, TALL, 3.0), at, Color(0.13, 0.15, 0.72))
	_add_box(Vector3(HALF.x * 2.0 + 1.6, 0.5, 3.1), at + Vector3.UP * TALL * 0.5, Color(0.5, 0.55, 1.0))
	_add_box(Vector3(13.0, 4.2, 0.6), at + Vector3(-HALF.x + 7.5, 0.0, 1.6), Color(0.3, 0.85, 0.5))
	var start: Label3D = _add_label("Start", 0.03, Color.WHITE, self)
	start.position = at + Vector3(-HALF.x + 9.0, 0.0, 1.95)
	var arrow: = MeshInstance3D.new()
	arrow.mesh = Art.model(Art.ARROW, 0.19, 0.3, Vector2(6.0, 8.5))
	arrow.material_override = Art.material()
	arrow.position = at + Vector3(-HALF.x + 3.5, 0.0, 2.1)
	add_child(arrow)
	_add_box(Vector3(9.0, 4.2, 0.3), at + Vector3(HALF.x - 5.5, 0.0, 1.5), Color(0.08, 0.09, 0.5))
	_clock = _add_label("0:00", 0.03, Color.WHITE, self)
	_clock.position = at + Vector3(HALF.x - 5.5, 0.0, 1.75)
	var names: Array[String] = ["mouse_cursor.exe", "anon.exe"]
	for i: int in names.size():
		_add_box(Vector3(17.0, 4.2, 0.3), at + Vector3(-10.0 + i * 18.5, 0.0, 1.5), Color(0.24, 0.28, 0.95))
		var label: Label3D = _add_label(names[i], 0.021, Color.WHITE, self)
		label.position = at + Vector3(-10.0 + i * 18.5, 0.0, 1.75)


func _add_window(at: Vector3, turn: float, title: String) -> void:
	var window: = Node3D.new()
	_float(window, at)
	window.rotation.y = turn
	for part: Array in [
			[Vector3(20.0, 13.0, 0.8), Vector3.ZERO, Color(0.07, 0.07, 0.7)],
			[Vector3(19.2, 12.2, 0.2), Vector3(0.0, 0.0, 0.4), Color(0.88, 0.9, 1.0)],
			[Vector3(19.2, 2.2, 0.2), Vector3(0.0, 5.0, 0.5), Color(0.07, 0.07, 0.95)],
			[Vector3(1.4, 1.4, 0.2), Vector3(8.4, 5.0, 0.6), Color(1.0, 0.3, 0.42)],
			[Vector3(14.0, 0.8, 0.2), Vector3(-1.5, 1.8, 0.5), Color(0.66, 0.7, 1.0)],
			[Vector3(16.0, 0.8, 0.2), Vector3(-0.5, -0.4, 0.5), Color(0.66, 0.7, 1.0)],
			[Vector3(9.0, 0.8, 0.2), Vector3(-4.0, -2.6, 0.5), Color(0.66, 0.7, 1.0)]]:
		var box: = BoxMesh.new()
		box.size = part[0]
		var node: = MeshInstance3D.new()
		node.mesh = box
		node.material_override = _paint(part[2])
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.position = part[1]
		window.add_child(node)
	var label: Label3D = _add_label(title, 0.021, Color.WHITE, window)
	label.position = Vector3(-1.5, 5.0, 0.65)


func _float(node: Node3D, at: Vector3) -> void:
	node.position = at
	add_child(node)
	_floating.append(node)


func _add_label(text: String, pixel: float, color: Color, parent: Node3D) -> Label3D:
	var label: = Label3D.new()
	label.text = text
	label.font = _font
	label.font_size = 96
	label.outline_size = 0
	label.pixel_size = pixel
	label.modulate = color
	label.double_sided = false
	parent.add_child(label)
	return label


func _add_flat(size: Vector2, at: Vector3, color: Color) -> void:
	var plane: = PlaneMesh.new()
	plane.size = size
	_add_mesh(plane, _paint(color), at)


func _add_box(size: Vector3, at: Vector3, color: Color) -> void:
	var box: = BoxMesh.new()
	box.size = size
	_add_mesh(box, _paint(color), at)


func _add_mesh(mesh: Mesh, paint: Material, at: Vector3) -> MeshInstance3D:
	var node: = MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = paint
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.position = at
	add_child(node)
	return node


func _add_body(size: Vector3, at: Vector3, layer: int) -> void:
	var body: = StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	var shape: = CollisionShape3D.new()
	var box: = BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = at
	add_child(body)


static func _paint(color: Color) -> StandardMaterial3D:
	var paint: = StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.albedo_color = color
	return paint

#endregion
