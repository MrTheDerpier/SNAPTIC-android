extends Mod
## Turns what a finger draws into solid lines. The lines are in stroke.gd, what rubber and rocket lines do
## with the player is in riding.gd, and the strip with pens is toolbar.gd.

const Stroke = preload("stroke.gd")
const Toolbar = preload("toolbar.gd")
const Riding = preload("riding.gd")

enum Finger { PEN, LOOK, TOOL, NOTHING }

const PENS: Array[StringName] = [&"crayon", &"rubber", &"rocket", &"brick"]
const PEN_HINTS: Array[String] = [
	"Crayon: a solid line", 
	"Rubber: bounces you off", 
	"Rocket: shoots you along, a marble even through loops", 
	"Brick: falls when you let go", 
]
const PAPERS: Array[StringName] = [&"auto", &"upright", &"ahead"]
const PAPER_HINTS: Dictionary[StringName, String] = {
	&"auto": "Auto: draw upwards to go ahead, sideways for steps", 
	&"upright": "Upright: draw exactly what you see", 
	&"ahead": "Ahead: look down for a bridge, up for a ramp", 
}
const LIFETIMES: Dictionary[String, float] = {"10 seconds": 10.0, "30 seconds": 30.0, "2 minutes": 120.0, "Never": 0.0}
const TIME_SCALES: Dictionary[String, float] = {"Stop": 0.001, "Slow": 0.25, "Normal": 1.0}
## Pieces of all lines together. More would cost frames, so the oldest line goes first.
const MOST_PIECES: int = 420
const PIECES_PER_LINE: int = 200
const REFILL_SECONDS: float = 5.0
const STEP_LENGTH: float = 2.6
## How far from Anon the pen reaches.
const REACH: float = 34.0
const BODY_MASK: int = 1
## Anon only moves this far between two frames when respawning or teleporting.
const TELEPORT: float = 8.0
## Real seconds from touching the screen to standing on the line, about.
const SOLID_AFTER: float = 0.22
## In the units of the touch buttons.
const START_DISTANCE: float = 34.0

var _button: StringName
var _layer: CanvasLayer
var _toolbar: Toolbar
var _scribble: AudioStreamPlayer
var _line_shader: Shader
var _paper: MeshInstance3D
var _paper_material: ShaderMaterial
var _riding: Riding = Riding.new()

var _level: Node
var _is_on: bool = false
var _pen: int = Stroke.Pen.CRAYON
## The cursor is picked instead of a pen: fingers move the camera and draw nothing.
var _is_looking: bool = false
var _paper_kind: StringName = &"auto"
var _fingers: Dictionary[int, Finger] = {}
var _lines: Array[Stroke] = []
var _ink: float = 0.0

## The finger that draws.
var _pen_start: Vector2
var _pen_wanted: Vector2
var _pen_at: Vector2
var _line: Stroke
## Where the pen was in the world a frame ago.
var _pen_point: Vector3
var _is_ahead: bool = false
var _origin: Vector3
var _forward: Vector3
var _right: Vector3
var _slope: float = 0.0
## Where the paper was put, and where Anon was a frame ago.
var _paper_from: Vector3
var _feet_before: Vector3
var _since_scribble: float = 0.0
var _clock: int = 0

var _time_is_changed: bool = false
var _old_scale: float = 1.0
var _old_ticks: int = 60


#region Called by the game

func _mod_enabled() -> void:
	_line_shader = resource("crayon.gdshader") as Shader
	_button = add_button("draw", texture("pencil.png"), _toggle, KEY_5)
	_pen = clampi(int(load_value("pen", 0)), 0, PENS.size() - 1)
	_paper_kind = StringName(str(load_value("paper", "auto")))
	if not _paper_kind in PAPERS:
		_paper_kind = &"auto"

	_layer = CanvasLayer.new()
	_layer.layer = 89
	add_child(_layer)
	_toolbar = Toolbar.new()
	for tool: StringName in PENS + PAPERS + ([&"cursor", &"undo", &"clear"] as Array[StringName]):
		_toolbar.icons[tool] = texture("tool_%s.png" % tool)
	_toolbar.hide()
	_layer.add_child(_toolbar)

	_scribble = AudioStreamPlayer.new()
	_scribble.stream = sound("scratch.wav")
	_scribble.bus = &"Sound Effects"
	_scribble.volume_db = -9.0
	add_child(_scribble)
	_apply_options()


func _mod_disabled() -> void:
	_lift_pen(true)
	_restore_time()
	if is_instance_valid(_paper):
		_paper.queue_free()
	for line: Stroke in _lines:
		if is_instance_valid(line):
			line.queue_free()


func _title_opened(_title: Node) -> void:
	_start_over(null)
	_set_on(false)


func _level_started(level: Node) -> void:
	_start_over(level)


func _player_ready(player: Player) -> void:
	_riding.watch(player)


func _option_changed(_key: String, _value: Variant) -> void:
	_apply_options()


func _notification(what: int) -> void:
	# Fingers that lift while the game is paused or in the background are never reported.
	if what in [NOTIFICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		_forget_fingers()

#endregion


func _apply_options() -> void:
	_riding.bounce = option("bounce")
	_riding.rocket = option("rocket")
	_ink = option("ink")


## The lines of the last level are gone together with it.
func _start_over(level: Node) -> void:
	_forget_fingers()
	_restore_time()
	_level = level
	_lines.clear()
	_line = null
	_paper = null
	_ink = option("ink")


func _toggle() -> void:
	_set_on(not _is_on)


func _set_on(on: bool) -> void:
	if not on:
		_forget_fingers()
	_is_on = on
	_is_looking = false
	light_button(_button, on)
	if on and _toolbar:
		var seen: int = load_value("seen", 0)
		if seen < 4:
			save_value("seen", seen + 1)
		_toolbar.hint("Draw with one finger. The cursor moves the camera" if seen < 4 else PEN_HINTS[_pen])


#region Fingers

## Mods get input before the game's own touch controls. What is taken here never reaches them.
func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			if _is_on and _fingers.is_empty():
				_arrange_toolbar()
			var role: int = _role_for(touch.position) if _is_on else -1
			if role < 0:
				return
			_fingers[touch.index] = role as Finger
			_begin(touch, role as Finger)
		elif _fingers.has(touch.index):
			var role: Finger = _fingers[touch.index]
			_fingers.erase(touch.index)
			if role == Finger.PEN:
				_pen_wanted = touch.position
				_lift_pen(touch.canceled)
			elif role == Finger.TOOL:
				_toolbar.held = &""
		else:
			return
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if not _fingers.has(drag.index):
			return
		match _fingers[drag.index]:
			Finger.PEN:
				_pen_wanted = drag.position
			Finger.LOOK:
				var height: float = maxf(get_viewport().get_visible_rect().size.y, 1.0)
				LookInput.add_touch_look(drag.relative / height * TouchControls.LOOK_RADIANS_PER_HEIGHT)
		get_viewport().set_input_as_handled()


## What a new finger is for, or -1 if it is for the game.
func _role_for(at: Vector2) -> int:
	if not _can_draw():
		return -1
	if not _toolbar.tool_at(at).is_empty():
		return Finger.TOOL
	if _is_looking:
		# The game's own touch controls know best how to look, walk and zoom.
		return -1
	var overlay: TouchOverlay = TouchControls._overlay
	if overlay:
		if not overlay.button_at(at).is_empty():
			return -1
		if not TouchControls.stick_held and overlay.is_stick_available() and at.distance_to(overlay.stick_rest) < overlay.stick_radius * 1.3:
			return -1
	if TouchControls._is_window_at(at) or TouchControls._is_debug_button_at(at):
		return -1
	if Cursor.is_pointer_mode() and (TouchControls._is_ui_at(at) or TouchControls._is_pickable_at(at)):
		return -1
	for role: Finger in _fingers.values():
		if role == Finger.PEN or role == Finger.LOOK:
			return Finger.LOOK
	return Finger.PEN


func _can_draw() -> bool:
	return is_instance_valid(_level) and _level.is_inside_tree() and TouchControls.is_gameplay_on() and _camera() != null


## The one that shows the level right now. That isn't always the one that follows the player.
func _camera() -> Camera3D:
	var holder: CameraHolder = Global.get_camera_holder()
	return holder.camera.get_viewport().get_camera_3d() if holder and holder.camera and holder.camera.is_inside_tree() else null


func _begin(touch: InputEventScreenTouch, role: Finger) -> void:
	match role:
		Finger.TOOL:
			_use_tool(_toolbar.tool_at(touch.position))
		Finger.PEN:
			if _ink < 1.0 and not option("endless"):
				_fingers[touch.index] = Finger.NOTHING
				_toolbar.hint("Out of ink! It refills by itself.")
				return
			_pen_start = touch.position
			_pen_wanted = touch.position
			_pen_at = touch.position
			_clock = Time.get_ticks_usec()
			_line = null
			_slow_time()
		Finger.LOOK:
			# Two fingers at once: the first one didn't mean to draw.
			if _pen_finger() >= 0 and (not _line or _line.length < 1.5):
				_fingers[_pen_finger()] = Finger.NOTHING
				_lift_pen(true)


func _pen_finger() -> int:
	for index: int in _fingers:
		if _fingers[index] == Finger.PEN:
			return index
	return -1


func _forget_fingers() -> void:
	if _pen_finger() >= 0:
		_lift_pen(true)
	_fingers.clear()
	if is_instance_valid(_toolbar):
		_toolbar.held = &""


func _use_tool(tool: StringName) -> void:
	if tool == &"strip":
		return
	_toolbar.held = tool
	if Settings.haptics_enabled:
		Input.vibrate_handheld(12)
	AudioManager.play_sound_effect(SFX.Name.MENU_SELECT)
	match tool:
		&"cursor":
			_is_looking = not _is_looking
			_toolbar.hint("Cursor: move the camera with one finger" if _is_looking else PEN_HINTS[_pen])
		&"paper":
			_paper_kind = PAPERS[(PAPERS.find(_paper_kind) + 1) % PAPERS.size()]
			save_value("paper", String(_paper_kind))
			_toolbar.hint(PAPER_HINTS[_paper_kind])
		&"undo":
			for i: int in range(_lines.size() - 1, -1, -1):
				if is_instance_valid(_lines[i]) and not _lines[i].is_drying:
					_ink = minf(_ink + _lines[i].length, option("ink"))
					_lines[i].dry()
					break
		&"clear":
			for line: Stroke in _lines:
				if is_instance_valid(line) and not line.is_drying:
					line.dry()
			_ink = option("ink")
			_toolbar.hint("All rubbed out")
		_:
			_is_looking = false
			_pen = maxi(PENS.find(tool), 0)
			save_value("pen", _pen)
			_toolbar.hint(PEN_HINTS[_pen])

#endregion


#region Drawing

func _process(delta: float) -> void:
	var shown: bool = _is_on and _can_draw()
	if _toolbar.visible != shown:
		_toolbar.visible = shown
		if shown:
			_arrange_toolbar()
		else:
			_forget_fingers()
	if not is_instance_valid(_level):
		return
	var full: float = option("ink")
	if _pen_finger() >= 0:
		_draw_on()
	elif _ink < full:
		_ink = minf(_ink + full / REFILL_SECONDS * delta, full)
	if shown:
		_toolbar.selected = &"cursor" if _is_looking else PENS[_pen]
		_toolbar.paper = _paper_kind
		_toolbar.ink = _ink / full
		_toolbar.ink_color = Stroke.COLORS[_pen]
		_toolbar.endless = option("endless")
		_toolbar.can_undo = not _lines.is_empty()
		_toolbar.tick(minf(delta / maxf(Engine.time_scale, 0.001), 0.1))


func _physics_process(delta: float) -> void:
	for i: int in range(_lines.size() - 1, -1, -1):
		if not is_instance_valid(_lines[i]) or _lines[i].is_queued_for_deletion():
			_lines.remove_at(i)
	var player: Player = Global.get_player()
	if not is_instance_valid(player) or not player.is_node_ready():
		return
	if not _lines.is_empty():
		var inside: PackedVector3Array = []
		var radius: float = 0.42
		match player.player_mode:
			Player.PlayerModes.MARBLE:
				inside = [player.marble.global_position]
				radius = 0.15
			Player.PlayerModes.RAGDOLL:
				inside = [player.ragdoll_torso.global_position]
				radius = 0.25
			_:
				for height: float in [0.8, 1.25]:
					inside.append(player.characterbody.global_position + Vector3.UP * height)
		for line: Stroke in _lines:
			line.update_solid(inside, radius)
	_riding.tick(player, delta)


## Follows the finger. In real time, since the game may be in slow motion.
func _draw_on() -> void:
	var now: int = Time.get_ticks_usec()
	var seconds: float = clampf((now - _clock) / 1000000.0, 0.0, 0.1)
	_clock = now
	_since_scribble += seconds
	_pen_at = _pen_at.lerp(_pen_wanted, 1.0 - exp(-22.0 * seconds))
	if not _line:
		if _pen_start.distance_to(_pen_wanted) < START_DISTANCE * _unit():
			return
		if not _begin_line(_pen_wanted - _pen_start):
			return
	_move_pen()


## Decides how the paper lies, and starts a line on it.
func _begin_line(moved: Vector2) -> bool:
	var player: Player = Global.get_player()
	var camera: Camera3D = _camera()
	if not is_instance_valid(player) or not player.is_node_ready() or not camera or not is_instance_valid(_level):
		return false
	var look: Vector3 = -camera.global_basis.z
	_right = camera.global_basis.x.slide(Vector3.UP).normalized()
	_forward = Vector3.UP.cross(_right).normalized()
	_origin = _feet(player)
	_feet_before = _origin
	_is_ahead = _paper_kind == &"ahead" or (_paper_kind == &"auto" and moved.y < 0.0 and absf(moved.y) > absf(moved.x) * 1.3)
	if _is_ahead:
		# Paper that lies would be seen from the edge when looking straight ahead, so it rises then.
		var down: float = rad_to_deg(asin(clampf(-look.y, -1.0, 1.0)))
		_slope = clampf(24.0 - down, 0.0, 36.0)
		# A ramp would rise over the head of somebody who falls. A flat road catches them.
		_slope = deg_to_rad(_slope) if _slope >= 6.0 and player.is_on_floor() else 0.0
		_origin.y += 0.03 if player.is_on_floor() else -_fall_until_solid(player)
	else:
		var depth: float = (_origin - camera.global_position).dot(_forward)
		_origin += _forward * maxf(4.0 - depth, 0.0)
	_make_room()
	_line = Stroke.new()
	_line.width = option("width")
	_line.lifetime = LIFETIMES.get(option("dries"), 30.0)
	_line.side = Vector3.ZERO if _is_ahead else -_forward
	_level.add_child(_line)
	_pen_at = _pen_start
	var first: Array = _on_paper(_pen_start)
	_line.setup(_pen as Stroke.Pen, _line_shader, _on_floor(first[0], 0.9), first[1])
	_pen_point = first[0]
	_lines.append(_line)
	_show_paper()
	return true


## In the air, the line has to be low enough to be solid by the time the player gets there.
func _fall_until_solid(player: Player) -> float:
	var seconds: float = SOLID_AFTER * minf(Engine.time_scale, 1.0)
	return 0.3 + maxf(-player.velocity.y, 0.0) * seconds + 20.0 * seconds * seconds


func _feet(player: Player) -> Vector3:
	match player.player_mode:
		Player.PlayerModes.MARBLE:
			return player.marble.global_position + Vector3.DOWN * 0.2
		Player.PlayerModes.RAGDOLL:
			return player.ragdoll_torso.global_position + Vector3.DOWN * 0.2
	return player.characterbody.global_position


## The paper goes on forever, so whoever holds the pen still and runs draws a road.
func _follow_player() -> bool:
	var player: Player = Global.get_player()
	if not is_instance_valid(player) or not player.is_node_ready():
		return false
	var feet: Vector3 = _feet(player)
	if feet.distance_to(_feet_before) > TELEPORT:
		return false
	_feet_before = feet
	var moved: Vector3 = feet - _origin
	_origin += _right * moved.dot(_right)
	if _is_ahead:
		_origin += (_forward + Vector3.UP * tan(_slope)) * maxf(moved.dot(_forward), 0.0)
	else:
		_origin.y = feet.y
	if is_instance_valid(_paper):
		# In whole metres, so that the grid seems to stay where it is.
		var gone: Vector3 = _origin - _paper_from
		var ahead: float = roundf(gone.dot(_forward))
		_paper.global_position = _paper_from + _right * roundf(gone.dot(_right)) + _forward * ahead\
		+ Vector3.UP * (ahead * tan(_slope) if _is_ahead else roundf(gone.y))
	return true


func _drop_pen(why: String) -> void:
	_fingers[_pen_finger()] = Finger.NOTHING
	_lift_pen(false)
	_toolbar.hint(why)
	AudioManager.play_sound_effect(SFX.Name.MENU_BACK)


func _move_pen() -> void:
	if not _follow_player():
		# Anon died or teleported: this line ends here, instead of stretching all the way there.
		_line.finish()
		_line = null
		_fingers[_pen_finger()] = Finger.NOTHING
		_lift_pen(true)
		return
	var spot: Array = _on_paper(_pen_at)
	var point: Vector3 = spot[0]
	if not _is_ahead and point.y < _origin.y + 0.5:
		point = _above_ground(point)
	var longer: float = 0.0
	if _is_ahead and _slope > 0.0:
		# Where the paper starts to rise, the line needs a corner. Otherwise it would cut through Anon.
		var before: float = (_pen_point - _origin).dot(_forward)
		var after: float = (point - _origin).dot(_forward)
		if before < -0.05 and after > 0.05:
			var bend: Vector3 = _pen_point.lerp(point, before / (before - after))
			longer += _line.move_pen(Vector3(bend.x, _origin.y, bend.z), Vector3.UP)
	_pen_point = point
	longer += _line.move_pen(point, spot[1])
	if not option("endless"):
		_ink -= maxf(longer, 0.0)
	if is_instance_valid(_paper_material):
		_paper_material.set_shader_parameter(&"pen", point)
	if option("sounds") and longer > 0.04 and _since_scribble > 0.09:
		_since_scribble = 0.0
		_scribble.pitch_scale = randf_range(0.8, 1.25)
		_scribble.play()
	if _ink <= 0.0:
		_ink = 0.0
		_drop_pen("Out of ink! It refills by itself.")
	elif _line.piece_count() >= PIECES_PER_LINE:
		_drop_pen("That line is long enough")


func _lift_pen(cancelled: bool) -> void:
	var line: Stroke = _line
	_line = null
	_restore_time()
	if is_instance_valid(_paper):
		_paper.hide()
	if cancelled:
		if is_instance_valid(line):
			_ink = minf(_ink + line.length, option("ink"))
			line.dry()
		return
	if is_instance_valid(line):
		_line = line
		_line.move_pen(_end_point(), _on_paper(_pen_wanted)[1])
		_line = null
		line.finish()
	elif _can_draw():
		_add_step()
	if Settings.haptics_enabled:
		Input.vibrate_handheld(18)


func _end_point() -> Vector3:
	var point: Vector3 = _on_paper(_pen_wanted)[0]
	# A tail longer than what was seen would come as a surprise.
	return _on_floor(point if _is_ahead else _above_ground(point), 0.6)


## A tap makes one step, right where the finger was.
func _add_step() -> void:
	if not _begin_line(Vector2.RIGHT):
		return
	var line: Stroke = _line
	var spot: Array = _on_paper(_pen_start)
	var along: Vector3 = _right
	if _is_ahead:
		along = _right.cross(spot[1]).normalized() * -1.0
	var middle: Vector3 = spot[0]
	line.global_position = middle - along * STEP_LENGTH * 0.5
	line.move_pen(middle, spot[1])
	line.move_pen(middle + along * STEP_LENGTH * 0.5, spot[1])
	line.finish()
	_line = null
	if is_instance_valid(_paper):
		_paper.hide()
	if not option("endless"):
		_ink = maxf(_ink - STEP_LENGTH, 0.0)
	if option("sounds"):
		_scribble.pitch_scale = 0.8
		_scribble.play()


## Where a place on the screen is on the paper, and which way is up there.
func _on_paper(at: Vector2) -> Array:
	var camera: Camera3D = _camera()
	var view: Vector2 = Cursor.point_in(camera.get_viewport(), at)
	var from: Vector3 = camera.project_ray_origin(view)
	var ray: Vector3 = camera.project_ray_normal(view)
	if not _is_ahead:
		var hit: Variant = Plane(_forward, _origin).intersects_ray(from, ray)
		var point: Vector3 = hit if hit != null else from + ray * REACH
		return [_origin + (point - _origin).limit_length(REACH), Vector3.UP]

	# The paper rises in front of Anon and is flat behind.
	var up: Vector3 = Vector3.UP * cos(_slope) - _forward * sin(_slope)
	var there: Variant = Plane(up, _origin).intersects_ray(from, ray)
	if there == null or (there - _origin).dot(_forward) > REACH:
		var flat: Vector3 = ray.slide(Vector3.UP).normalized()
		var ahead: float = maxf(flat.dot(_forward), 0.2)
		var start: Vector3 = Vector3(from.x, _origin.y, from.z)
		var end: Vector3 = start + flat * (REACH - (start - _origin).dot(_forward)) / ahead
		var aside: float = clampf((end - _origin).dot(_right), -REACH, REACH)
		return [_origin + _right * aside + _forward * REACH + Vector3.UP * REACH * tan(_slope), up]
	if (there - _origin).dot(_forward) < 0.0:
		var level: Variant = Plane(Vector3.UP, _origin).intersects_ray(from, ray)
		if level != null:
			return [level, Vector3.UP]
	return [there, up]


## Keeps upright lines from going on below the ground, where nobody would see them.
func _above_ground(point: Vector3) -> Vector3:
	var top := Vector3(point.x, maxf(_origin.y, point.y) + 1.0, point.z)
	var hit: Dictionary = _ray(top, point)
	return hit["position"] + Vector3.DOWN * 0.08 if hit else point


## Lines that nearly start or end on a floor do it exactly, so there is no edge to trip over.
func _on_floor(point: Vector3, reach: float) -> Vector3:
	var hit: Dictionary = _ray(point + Vector3.UP * reach, point + Vector3.DOWN * reach)
	if not hit or hit["normal"].y < 0.7:
		return point
	return hit["position"] + (Vector3.UP * 0.03 if _is_ahead else Vector3.DOWN * 0.08)


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var world: World3D = _camera().get_world_3d()
	var skip: Array[RID] = []
	for line: Stroke in _lines:
		if is_instance_valid(line):
			skip.append_array(line.bodies())
	return world.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, BODY_MASK, skip))


## Lets the oldest lines go when there are too many.
func _make_room() -> void:
	var pieces: int = 0
	for i: int in range(_lines.size() - 1, -1, -1):
		var line: Stroke = _lines[i]
		if not is_instance_valid(line) or line.is_drying:
			continue
		pieces += line.piece_count()
		if pieces > MOST_PIECES - PIECES_PER_LINE and i < _lines.size() - 1:
			line.dry()


func _show_paper() -> void:
	if not is_instance_valid(_paper):
		_paper = MeshInstance3D.new()
		_paper.mesh = ArrayMesh.new()
		_paper.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_paper_material = ShaderMaterial.new()
		_paper_material.shader = resource("canvas.gdshader") as Shader
		_paper.material_override = _paper_material
		_level.add_child(_paper)
	var side: Vector3 = _right * REACH
	var rows: Array[Vector3] = [Vector3.DOWN * REACH, Vector3.UP * REACH]
	if _is_ahead:
		rows = [_forward * -REACH, Vector3.ZERO, (_forward + Vector3.UP * tan(_slope)) * REACH]
	var spots: PackedVector3Array = []
	var uvs: PackedVector2Array = []
	for i: int in rows.size() - 1:
		for corner: Array in [[i, -1], [i, 1], [i + 1, 1], [i, -1], [i + 1, 1], [i + 1, -1]]:
			spots.append(rows[corner[0]] + side * corner[1])
			uvs.append(Vector2(corner[1] * REACH, (corner[0] - (1 if _is_ahead else 0)) * REACH * (1.0 if _is_ahead else 2.0)))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = spots
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh: ArrayMesh = _paper.mesh
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_paper_from = _origin
	_paper.global_position = _origin
	_paper_material.set_shader_parameter(&"pen", _line.global_position)
	_paper_material.set_shader_parameter(&"color", Stroke.COLORS[_pen].lightened(0.5))
	_paper.show()

#endregion


#region Time and layout

func _slow_time() -> void:
	var slow: float = TIME_SCALES.get(option("time"), 0.25)
	if _time_is_changed or slow >= 1.0:
		return
	_time_is_changed = true
	_old_scale = Engine.time_scale
	_old_ticks = Engine.physics_ticks_per_second
	Engine.time_scale = minf(slow, _old_scale)
	if slow > 0.1:
		# Smaller steps, as many per second as before. Otherwise slow motion would stutter.
		Engine.physics_ticks_per_second = roundi(_old_ticks / slow)


func _restore_time() -> void:
	if not _time_is_changed:
		return
	_time_is_changed = false
	Engine.time_scale = _old_scale
	Engine.physics_ticks_per_second = _old_ticks


func _unit() -> float:
	var overlay: TouchOverlay = TouchControls._overlay
	if overlay:
		return overlay.unit * Settings.touch_button_scale
	return minf(_toolbar.size.x, _toolbar.size.y) / 1080.0


## Finds the space between the buttons on the left and those on the right.
func _arrange_toolbar() -> void:
	var unit: float = _unit()
	var whole := Rect2(Vector2.ZERO, _toolbar.size)
	var top: float = 24.0 * unit
	var left: float = whole.size.x * 0.03
	var right: float = whole.size.x * 0.97
	var below: float = top
	var overlay: TouchOverlay = TouchControls._overlay
	if overlay:
		for pad: TouchOverlay.Pad in overlay._pads:
			if not pad.wanted or pad.center.y > whole.size.y * 0.3:
				continue
			if pad.center.x < whole.size.x * 0.5:
				left = maxf(left, pad.center.x + pad.reach * 1.2)
			else:
				right = minf(right, pad.center.x - pad.reach * 1.2)
			below = maxf(below, pad.center.y + pad.reach * 1.2)
	_toolbar.arrange(unit, Rect2(left, top, right - left, whole.size.y), below)

#endregion
