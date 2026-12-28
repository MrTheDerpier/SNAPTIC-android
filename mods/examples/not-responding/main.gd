extends Mod
## While it is on, an error message appears under Anon wherever the floor is missing.
## Works for walking, the marble and the ragdoll, since it only looks at where the feet are.

const Art = preload("window_art.gd")
const ErrorWindow = preload("error_window.gd")

const TILT_NAMES: Array[String] = ["flat", "uphill", "downhill"]
const TILT_ANGLES: Array[float] = [0.0, 0.3, -0.3]
const MARBLE_RADIUS: float = 0.205
const RAGDOLL_FEET: float = 0.2
## What Anon is thrown up with when the first window pops up from the floor, and how high it then is.
const POP_SPEED: float = 11.0
const POP_HEIGHT: float = 1.3
const LAUNCH_SPEED: float = 21.0
const SMASH_SPEED: float = 17.0
const NOTES: Array[int] = [0, 2, 4, 7, 9, 12, 14, 16, 19, 21]
const BUSY_STATES: Array[StringName] = [&"Cooked", &"Respawning", &"Locked", &"BeingDragged", &"Noclip", &"Dialogue", 
	&"MarbleTubing", &"MarbleMagnetized"]
const MILESTONES: Dictionary[int, String] = {
	50: "50 errors. This is fine.", 
	404: "Error 404: error not found.", 
	1000: "1000 errors. Have you tried turning it off and on again?", 
	5000: "5000 errors. Anon is now officially a bug.", 
	10000: "10000 errors. There is no help desk up here.", 
}
## Title, message, and 0 for an error, 1 for a warning, 2 for a question.
const ERRORS: Array[Array] = [
	["Anon.exe", "Anon has stopped responding.", 0], 
	["Floor", "The floor could not be found.", 0], 
	["Warning", "You are standing on this message.", 1], 
	["Gravity", "Gravity will be back in 5 minutes.", 1], 
	["Error", "Something went right. Please undo it.", 0], 
	["legs.dll", "legs.dll is missing. Keep running.", 0], 
	["Sky", "The sky is full. Delete some clouds?", 2], 
	["Update", "Updating Anon: 99%. Don't look down.", 1], 
	["Marble", "Please do not eat the marble.", 1], 
	["Close", "Are you sure you are sure?", 2], 
	["Low memory", "Anon forgot why they came here.", 0], 
	["Tip", "Press OK with your whole body.", 2], 
]

var _button: StringName
var _tilt_button: StringName
var _close_button: StringName
var _tilt_icon: ImageTexture
var _tilt_images: Array[Image] = []

var _level: Node
var _windows: Array[ErrorWindow] = []
var _on: bool = false
var _pressed: bool = false
var _tilt: int = 0
var _popping: bool = false
var _pop_floor: float = 0.0
var _last_feet: Vector3 = Vector3.INF
var _was_on_floor: bool = true
var _fall_speed: float = 0.0
## In the middle of a ground pound, which goes through every window on the way.
var _pounding: bool = false
var _saved_from_pound: bool = false
var _note: int = 0
var _made: int = 0
var _in_level: int = 0

var _shader: Shader
var _plain: ShaderMaterial
var _materials: Array[ShaderMaterial] = []
var _own_material: ShaderMaterial
var _mesh: ArrayMesh
var _shape: BoxShape3D
var _half: Vector2
var _studio: SubViewport
var _bake_in: float = 0.0
var _bake_number: int = 0

var _speaker: AudioStreamPlayer
var _ding: AudioStream
var _pop: AudioStream



func _mod_enabled() -> void :
	_tilt_images = [_image("tilt_flat.png"), _image("tilt_up.png"), _image("tilt_down.png")]
	if _tilt_images[0]:
		_tilt_icon = ImageTexture.create_from_image(_tilt_images[0])
	_button = add_button("error", texture("error.png"), func() -> void : _pressed = true, KEY_4)
	_tilt_button = add_button("tilt", _tilt_icon, _next_tilt, KEY_5)
	_close_button = add_button("close", texture("close.png"), _close_all, KEY_6)
	_show_buttons()

	_made = load_value("made", 0)
	_shader = resource("window.gdshader") as Shader
	_plain = _make_material(_plain_picture())
	_resize()
	_bake()

	_ding = sound("ding.wav")
	_pop = sound("pop.wav")
	_speaker = AudioStreamPlayer.new()
	var mixer: = AudioStreamPolyphonic.new()
	mixer.polyphony = 12
	_speaker.stream = mixer
	_speaker.bus = AudioManager.SFX_BUS
	add_child(_speaker)


func _mod_disabled() -> void :
	_save_count()


func _notification(what: int) -> void :
	if what == NOTIFICATION_APPLICATION_PAUSED and _in_level > 0:
		_save_count()


func _title_opened(_scene: Node) -> void :
	_forget_level(null)
	_save_count()


func _level_started(level: Node) -> void :
	_forget_level(level)


func _player_ready(_player: Player) -> void :
	_warm_up()
	if _made < 5:
		toast("Hold the ! button to walk on errors" if option("hold") else "Tap the ! button to walk on errors")


func _option_changed(key: String, _value: Variant) -> void :
	match key:
		"style", "message":
			# The text changes with every letter that is typed.
			_bake_in = 0.4
		"size":
			_resize()
		"tilt_button", "close_button":
			_show_buttons()


func _process(delta: float) -> void :
	if _bake_in > 0.0:
		_bake_in -= delta
		if _bake_in <= 0.0:
			_bake()


func _physics_process(delta: float) -> void :
	var pressed: bool = _pressed
	_pressed = false
	var player: Player = Global.get_player()
	if not is_instance_valid(_level) or not is_instance_valid(player) or not player.is_node_ready():
		return
	var state: State = player.movement_state_machine.current_state
	if not state or not player.get_current_body():
		return
	_update_switch(pressed)
	if state.name in BUSY_STATES:
		_popping = false
		_was_on_floor = true
		return

	var feet: Vector3 = _get_feet(player)
	var velocity: Vector3 = player.velocity
	var on_floor: bool = player.is_on_floor()
	var marble: bool = player.player_mode == Player.PlayerModes.MARBLE
	_pounding = marble and (_pounding or (not on_floor and not player.has_ground_pound and not _saved_from_pound))
	if on_floor and not _was_on_floor and _land(player, feet):
		_was_on_floor = false
		return
	if on_floor:
		_pounding = false
		_saved_from_pound = false
	_was_on_floor = on_floor
	_fall_speed = 0.0 if on_floor else maxf(-velocity.y, 0.0)

	if pressed and _on:
		if on_floor:
			_pop_up(player, feet)
		else:
			_pounding = false
			_saved_from_pound = true
			_add_window(feet, velocity, delta)
	elif _popping:
		# Goes on after switching it off again, so two quick taps make a single window.
		if feet.y >= _pop_floor + POP_HEIGHT or velocity.y <= 0.0:
			_popping = false
			if feet.y > _pop_floor + 0.3:
				_add_window(feet, velocity, delta)
	elif _on and _needs_window(player, feet, velocity, on_floor):
		_add_window(feet, velocity, delta)



#region Deciding

func _update_switch(pressed: bool) -> void :
	var on: bool = _on
	if option("hold"):
		# A tap can be shorter than a physics step.
		on = pressed or Input.is_action_pressed(_button)
	elif pressed:
		on = not _on
	if on != _on:
		_on = on
		_note = 0
		_last_feet = Vector3.INF
		light_button(_button, _on)
		if not _on and not option("hold"):
			_play(_pop, 0.7)


func _needs_window(player: Player, feet: Vector3, velocity: Vector3, on_floor: bool) -> bool:
	var flat: = Vector3(velocity.x, 0.0, velocity.z)
	if not on_floor:
		if velocity.y > -2.5 or _pounding:
			return false
		if player.movement_state_machine.current_state.name.begins_with("Wall"):
			return false
		# A low jump comes down on the same trail, a high one starts a new floor.
		return _count_under(feet + flat * 0.05, 2.0) == 0
	if flat.length() < 0.5 or _count_under(feet, 0.4) == 0:
		return false
	var ahead: Vector3 = _uphill(flat.normalized())
	if _count_under(feet + ahead * (flat.length() * 0.045 + 0.35), 0.5) == 0:
		return true
	# Overlapping ones make it look like a proper trail.
	var spacing: float = maxf(1.1 * option("size"), flat.length() * 0.085)
	return feet.distance_to(_last_feet) > spacing and _count_under(feet + ahead * _half.y * 0.8, 0.5) < 2


func _count_under(point: Vector3, above: float) -> int:
	var count: int = 0
	for window: ErrorWindow in _windows:
		if is_instance_valid(window) and window.is_under(point, above):
			count += 1
	return count


func _get_feet(player: Player) -> Vector3:
	match player.player_mode:
		Player.PlayerModes.MARBLE:
			return player.marble.global_position + Vector3.DOWN * MARBLE_RADIUS
		Player.PlayerModes.RAGDOLL:
			return player.ragdoll_torso.global_position + Vector3.DOWN * RAGDOLL_FEET
	return player.characterbody.global_position


func _uphill(direction: Vector3) -> Vector3:
	return direction.rotated(direction.cross(Vector3.UP).normalized(), TILT_ANGLES[_tilt])

#endregion


#region Doing

## Anon came down on something. Returns whether that sent them somewhere else.
func _land(player: Player, feet: Vector3) -> bool:
	var window: ErrorWindow = null
	for other: ErrorWindow in _windows:
		if is_instance_valid(other) and other.is_under(feet, 0.35, 0.3, 0.1):
			# With several on top of each other, the newest that has its button here.
			if not window or other.is_on_ok(feet):
				window = other
	if not window:
		return false
	if _pounding and _fall_speed >= SMASH_SPEED:
		for other: ErrorWindow in _windows.duplicate():
			if is_instance_valid(other) and other.is_under(feet, 0.6, 1.0, 0.1):
				_windows.erase(other)
				# At once, or the marble hits it again.
				other.drop_out()
				other.crash(0.0, Callable())
		_play(_pop, 0.6)
		Global.camera_add_trauma(0.35, 2.0)
		player.velocity = Vector3(player.velocity.x, -_fall_speed, player.velocity.z)
		return true
	if option("launch") > 0.0 and _fall_speed > 2.0 and window.is_on_ok(feet):
		_windows.erase(window)
		window.close()
		_play(_pop, 1.25)
		AudioManager.play_sound_effect_at_location_3d(SFX.Name.JUMP, feet)
		_throw_up(player, LAUNCH_SPEED * option("launch"))
		return true
	window.press()
	return false


func _pop_up(player: Player, feet: Vector3) -> void :
	_popping = true
	_pop_floor = feet.y
	_throw_up(player, POP_SPEED)


func _throw_up(player: Player, speed: float) -> void :
	player.velocity = Vector3(player.velocity.x, speed, player.velocity.z)
	if player.player_mode == Player.PlayerModes.CHARACTERBODY:
		# Without the time, letting go of jump would cut this short.
		player.movement_state_machine.current_state.transition_to("Aerial", {&"min_gravity_duration": 99.0})
	if player.bounce_vfx:
		player.bounce_vfx.emit_vfx({&"direction": Vector3.UP * speed, &"global_position": _get_feet(player)})


func _add_window(feet: Vector3, velocity: Vector3, delta: float) -> void :
	var camera: CameraHolder = Global.get_camera_holder()
	if not is_instance_valid(camera) or not _mesh or not _shape:
		return
	# The text can be read from where the camera is.
	var back: Vector3 = camera.global_basis.z.slide(Vector3.UP)
	back = back.normalized() if back.length() > 0.05 else camera.global_basis.y.slide(Vector3.UP).normalized() * -1.0
	var flat: = Vector3(velocity.x, 0.0, velocity.z)
	var forward: Vector3 = flat.normalized() if flat.length() > 1.0 else -back
	var turn: Basis = Basis(Vector3.UP.cross(back), Vector3.UP, back)
	var tilted: Basis = Basis(forward.cross(Vector3.UP).normalized(), TILT_ANGLES[_tilt]) * turn

	# As far ahead as possible at high speed, but always with the feet still on it.
	var side: Vector3 = turn.inverse() * forward
	var reach: float = minf(_half.x / maxf(absf(side.x), 0.001), _half.y / maxf(absf(side.z), 0.001))
	var ahead: float = clampf(flat.length() * 0.14, 0.0, reach - 0.55)
	# Not two at exactly the same height, which would flicker.
	var lower: float = 0.045 + 0.03 * fposmod(_in_level * 0.618, 1.0)
	var origin: Vector3 = feet + _uphill(forward) * ahead - tilted.y * lower + Vector3.UP * minf(velocity.y * delta, 0.0)

	var window: = ErrorWindow.new()
	window.setup(_mesh, _pick_material(), _shape, _half)
	window.transform = Transform3D(tilted, origin)
	_level.add_child(window)
	window.pop_in()
	_windows.append(window)
	_last_feet = feet
	_in_level += 1
	_made += 1
	_play(_ding, pow(2.0, _next_note() / 12.0))
	if MILESTONES.has(_made):
		toast(MILESTONES[_made])
		_save_count()
	while _windows.size() > int(option("limit")):
		var oldest: ErrorWindow = _windows.pop_front()
		if is_instance_valid(oldest):
			oldest.close()


func _close_all() -> void :
	if not option("close_button"):
		return
	if _on and not option("hold"):
		# Or the next one would be there before Anon falls.
		_on = false
		_popping = false
		light_button(_button, false)
	var open: Array[ErrorWindow] = []
	for window: ErrorWindow in _windows:
		if is_instance_valid(window):
			open.append(window)
	_windows.clear()
	if open.is_empty():
		toast("No errors. Suspicious.")
		return
	var step: float = minf(0.05, 1.2 / open.size())
	for i: int in open.size():
		# Not every one of eighty needs its own sound.
		var every: int = ceili(open.size() / 16.0)
		var started: Callable = _play.bind(_ding, pow(2.0, (7.0 - 19.0 * i / open.size()) / 12.0)) if i % every == 0 else Callable()
		open[i].crash(step * i, started)
	toast("Closed %d error%s. %d so far." % [open.size(), "" if open.size() == 1 else "s", _made])
	_save_count()


func _next_tilt() -> void :
	if not option("tilt_button"):
		return
	_tilt = (_tilt + 1) % TILT_NAMES.size()
	if _tilt_icon and _tilt_images[_tilt]:
		_tilt_icon.update(_tilt_images[_tilt])
	light_button(_tilt_button, _tilt != 0)
	toast("Errors go " + TILT_NAMES[_tilt])

#endregion


#region Pictures and sounds

func _resize() -> void :
	_half = Art.SIZE * 0.5 * ErrorWindow.SCALE * float(option("size"))
	_mesh = ErrorWindow.make_mesh(_half)
	_shape = BoxShape3D.new()
	_shape.size = Vector3(_half.x * 2.0, ErrorWindow.SOLID_THICKNESS, _half.y * 2.0)


## Takes a picture of every message, one per frame. Windows made before that are plain.
func _bake() -> void :
	_bake_number += 1
	var number: int = _bake_number
	if DisplayServer.get_name() == "headless":
		return
	if not _studio:
		_studio = SubViewport.new()
		_studio.size = Vector2i(Art.SIZE)
		_studio.disable_3d = true
		_studio.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(_studio)
	var art: = Art.new()
	art.size = Art.SIZE
	art.style = option("style")
	_studio.add_child(art)
	var made: Array[ShaderMaterial] = []
	var own: ShaderMaterial = null
	var messages: Array[Array] = ERRORS.duplicate()
	var own_text: String = str(option("message")).strip_edges()
	if own_text:
		messages.push_front(["Anon.exe", own_text.left(120), 1])
	for message: Array in messages:
		art.title = message[0]
		art.message = message[1]
		art.symbol = message[2]
		art.queue_redraw()
		_studio.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		if number != _bake_number or not is_inside_tree():
			break
		var image: Image = _studio.get_texture().get_image()
		if not image or image.is_empty():
			continue
		image.generate_mipmaps()
		var material: ShaderMaterial = _make_material(ImageTexture.create_from_image(image))
		if own_text and not own:
			own = material
		else:
			made.append(material)
	art.queue_free()
	if number == _bake_number and not made.is_empty():
		_materials = made
		_own_material = own


func _pick_material() -> ShaderMaterial:
	if _own_material and _in_level % 3 == 0:
		return _own_material
	if _materials.is_empty():
		return _plain
	# Starts with the one about Anon, and never shows the same one twice in a row.
	return _materials[_in_level * 5 % _materials.size()]


func _make_material(picture: Texture2D) -> ShaderMaterial:
	var material: = ShaderMaterial.new()
	material.shader = _shader
	material.set_shader_parameter(&"art", picture)
	return material


func _plain_picture() -> Texture2D:
	var image: Image = Image.create_empty(48, 32, false, Image.FORMAT_RGBA8)
	image.fill(Color("c3c1f1"))
	image.fill_rect(Rect2i(2, 6, 44, 24), Color.WHITE)
	image.fill_rect(Rect2i(26, 22, 19, 7), Color("8f8bea"))
	return ImageTexture.create_from_image(image)


## Shows a speck in front of the camera, so the phone prepares the shader now and not at the first error.
func _warm_up() -> void :
	var camera: CameraHolder = Global.get_camera_holder()
	if not is_instance_valid(camera) or not is_instance_valid(camera.camera) or not _mesh:
		return
	var speck: = MeshInstance3D.new()
	speck.mesh = _mesh
	speck.material_override = _plain
	speck.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	speck.position = Vector3(0.0, 0.0, -2.0)
	speck.scale = Vector3.ONE * 0.001
	camera.camera.add_child(speck)
	await get_tree().create_timer(0.5).timeout
	if is_instance_valid(speck):
		speck.queue_free()


func _image(path: String) -> Image:
	var image: Image = Image.load_from_file(file(path))
	if image:
		image.convert(Image.FORMAT_RGBA8)
	return image


## Up the scale and back down again.
func _next_note() -> int:
	var turn: int = (NOTES.size() - 1) * 2
	var at: int = _note % turn
	_note += 1
	return NOTES[at if at < NOTES.size() else turn - at]


func _play(stream: AudioStream, pitch: float) -> void :
	var volume: float = option("volume")
	if volume <= 0.0 or not stream or not _speaker or not _speaker.is_inside_tree():
		return
	if not _speaker.playing:
		_speaker.play()
	var playback: = _speaker.get_stream_playback() as AudioStreamPlaybackPolyphonic
	if playback:
		playback.play_stream(stream, 0.0, linear_to_db(volume), pitch)

#endregion


func _show_buttons() -> void :
	show_button(_tilt_button, option("tilt_button"))
	show_button(_close_button, option("close_button"))


func _forget_level(level: Node) -> void :
	_level = level
	_windows.clear()
	_on = false
	_pressed = false
	_popping = false
	_was_on_floor = true
	_fall_speed = 0.0
	_pounding = false
	_saved_from_pound = false
	_in_level = 0
	light_button(_button, false)


func _save_count() -> void :
	if load_value("made", 0) != _made:
		save_value("made", _made)
