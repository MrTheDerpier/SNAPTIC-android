extends Mod
## A grappling hook made of an ethernet cable. This script has the controls and what the cable does to the
## player. Its way around corners is in rope.gd, finding sockets in aim.gd, its looks in cable.gd and arm.gd.

const Rope = preload("rope.gd")
const Aim = preload("aim.gd")
const Cable = preload("cable.gd")
const Arm = preload("arm.gd")

enum Link { NONE, THROWN, PLUGGED }

const BUSY_STATES: Array[StringName] = [&"Cooked", &"Respawning", &"Locked", &"BeingDragged", &"Noclip", &"Dialogue", &"MarbleTubing"]
const THROW_SPEED: float = 110.0
const REEL_SPEED: float = 17.0
const SHORTEN_SPEED: float = 9.0
const SHORTEST: float = 2.0
const LEASH: float = 3.5
const PUMP: float = 14.0
const PUMP_MAX_SPEED: float = 27.0
const MAX_SPEED: float = 55.0
## A button or finger that is down for longer than this wants to reel in.
const HOLD_MSEC: int = 260
const NOTES: Array[int] = [0, 2, 4, 7, 9, 12, 14, 16, 19, 21, 24]
const RAYS_PER_FRAME: int = 5
const PARTY: int = 5

var _button: StringName
var _button_pressed: bool = false
var _button_msec: int = 0
## The button went down while plugged in, so a short press pulls it out.
var _button_can_release: bool = false
## A finger that rests on the screen to reel in, or -1.
var _reel_finger: int = -1

var _level: Node
var _link: Link = Link.NONE
var _rope: Rope
var _cable: Cable
var _old_cable: Cable
var _arm: Arm
var _exclude: Array[RID] = []
var _target: Aim.Target
var _thrown: float = 0.0
var _goal_length: float = 0.0
var _shorten_speed: float = SHORTEN_SPEED
## While the cable shortens itself after plugging in, touching the floor doesn't stop it.
var _take_off: float = 0.0
var _is_reeling: bool = false
var _reeled: float = 0.0
## Leaving the floor takes a moment, and the cable shouldn't pay out meanwhile.
var _lifting: float = 0.0
var _air_time: float = 0.0
var _last_grip: Vector3
var _used_wifi: bool = false
var _combo: int = 0
var _is_flung: bool = false
var _flung_from: Vector3
var _ghosts: float = 0.0
var _has_dialled: bool = false

## Nothing slows Anon down on the cable, or after letting go of it.
var _glide: MovementModifier = MovementModifier.new({&"friction_scale": 0.0, &"acceleration_scale": 0.5})
var _gliding: Array[MovementConfig] = []

var _shader: Shader
var _marker: Sprite3D
var _search: Aim.Search
var _marker_at: Vector3
## Until the hint, or less than nothing if everybody knows by now.
var _hint_wait: float = -1.0
var _layer: CanvasLayer
var _status: Label
var _status_wait: float = 0.0
var _speaker: AudioStreamPlayer
var _sounds: Dictionary[StringName, AudioStream] = {}



#region Called by the game

func _mod_enabled() -> void:
	_button = add_button("cable", texture("cable.png"), _on_button, KEY_7)
	_shader = resource("cable.gdshader") as Shader
	for key: StringName in [&"throw", &"plug", &"unplug", &"tick", &"lost", &"dial"]:
		_sounds[key] = sound("%s.wav" % key)
	_speaker = AudioStreamPlayer.new()
	var mixer: = AudioStreamPolyphonic.new()
	mixer.polyphony = 10
	_speaker.stream = mixer
	_speaker.bus = AudioManager.SFX_BUS
	add_child(_speaker)

	_layer = CanvasLayer.new()
	_layer.layer = 40
	add_child(_layer)
	_status = Label.new()
	_status.theme = Mods.MENU_THEME
	_status.add_theme_stylebox_override(&"normal", Mods.MENU_THEME.get_stylebox(&"normal", &"Button"))
	_status.add_theme_color_override(&"font_color", Mods.MENU_THEME.get_color(&"font_color", &"Button"))
	_status.add_theme_font_override(&"font", Mods.MENU_THEME.get_font(&"font", &"Button"))
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status.hide()
	_layer.add_child(_status)


func _mod_disabled() -> void:
	_start_over(null)


func _title_opened(_title: Node) -> void:
	_start_over(null)


func _level_started(level: Node) -> void:
	_start_over(level)


func _player_ready(player: Player) -> void:
	_exclude = player.get_own_body_rids()
	var skeleton: Skeleton3D = player.get_node_or_null(^"anon_rig/Anon/Skeleton3D") as Skeleton3D
	if skeleton:
		_arm = Arm.new()
		skeleton.add_child(_arm)
	_warm_up()
	_hint_wait = 1.5 if int(load_value("seen", 0)) < 4 else -1.0


## Shows every material once, too small to notice, so the first throw doesn't make the game stutter.
func _warm_up() -> void:
	var holder: CameraHolder = Global.get_camera_holder()
	if not is_instance_valid(holder) or not is_instance_valid(_level) or not _shader:
		return
	var sample: = Cable.new()
	sample.setup(_shader, option("color"))
	_level.add_child(sample)
	sample.show_tiny(holder.global_position - holder.global_basis.z * 3.0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED and _status:
		_status.hide()


## The last level is gone, with everything that was in it.
func _start_over(level: Node) -> void:
	_set_gliding(null, false)
	for old: Variant in [_cable, _old_cable, _marker, _arm]:
		if is_instance_valid(old) and not old.is_queued_for_deletion():
			old.queue_free()
	_cable = null
	_old_cable = null
	_marker = null
	_arm = null
	_rope = null
	_target = null
	_link = Link.NONE
	_level = level
	_exclude.clear()
	_used_wifi = false
	_has_dialled = false
	_is_flung = false
	_combo = 0
	_ghosts = 0.0
	_reel_finger = -1
	_hint_wait = -1.0
	_search = null
	_button_pressed = false
	light_button(_button, false)
	if _status:
		_status.hide()

#endregion


#region Fingers

## Mods get input before the game's own touch controls, so the finger still has its role here.
func _input(event: InputEvent) -> void:
	var touch: = event as InputEventScreenTouch
	if not touch or touch.pressed or touch.canceled or not option("tap"):
		return
	if touch.index == _reel_finger:
		return
	if _is_resting(touch.index) and TouchControls._was_tap(TouchControls._fingers[touch.index]):
		_tap(touch.position)


## Whether this finger is on the world, and hasn't turned the camera.
func _is_resting(index: int) -> bool:
	if not TouchControls._fingers.has(index) or not TouchControls._overlay:
		return false
	if Cursor.get_mode() != Cursor.Mode.CAMERA or not TouchControls.is_gameplay_on():
		return false
	var finger: Object = TouchControls._fingers[index]
	return finger.get(&"role") == TouchControls.Role.LOOK and finger.get(&"travelled") < TouchControls._overlay.unit * 24.0


func _tap(at: Vector2) -> void:
	var player: Player = _get_player()
	var holder: CameraHolder = Global.get_camera_holder()
	if not player or not is_instance_valid(holder) or not holder.camera:
		return
	var camera: Camera3D = holder.camera
	var point: Vector2 = Cursor.point_in(camera.get_viewport(), at)
	var grip: Vector3 = _get_grip(player)
	var target: Aim.Target = Aim.at_screen(player.get_world_3d(), camera, point, grip, _get_reach(), _exclude)
	var can_use_wifi: bool = option("wifi") == "Always" or (option("wifi") == "Once per jump" and not _used_wifi)
	if target and target.is_too_far and can_use_wifi and grip.direction_to(target.at).y > 0.3:
		# Better than nothing, high above the ground.
		_throw_at_sky(player, grip.direction_to(target.at))
		return
	if target:
		_throw(player, target)
		return
	# Through the finger, as far away as a router would be.
	var sky: Vector3 = camera.project_ray_origin(point) + camera.project_ray_normal(point) * (Aim.SKY_DISTANCE + camera.global_position.distance_to(grip))
	_throw_at_sky(player, grip.direction_to(sky))


func _on_button() -> void:
	_button_pressed = true


func _use_button(player: Player) -> void:
	_button_msec = Time.get_ticks_msec()
	_button_can_release = _link != Link.NONE
	if _button_can_release:
		return
	var grip: Vector3 = _get_grip(player)
	var ahead: Vector3 = _get_ahead()
	var search: = Aim.Search.new()
	search.step(player.get_world_3d(), grip, ahead, _get_reach(), _exclude, 1000)
	if search.best:
		_throw(player, search.best)
	else:
		_throw_at_sky(player, ahead.rotated(ahead.cross(Vector3.UP).normalized(), deg_to_rad(52.0)))


func _update_holding(player: Player) -> bool:
	var now: int = Time.get_ticks_msec()
	if _button_pressed:
		_button_pressed = false
		_use_button(player)
	var is_down: bool = Input.is_action_pressed(_button)
	if _button_can_release and not is_down:
		_button_can_release = false
		if now - _button_msec < HOLD_MSEC and _link == Link.PLUGGED:
			_let_go(player, false)
			return false
	if _link != Link.PLUGGED:
		_reel_finger = -1
		return false
	if is_down and now - _button_msec >= HOLD_MSEC:
		return true
	if _reel_finger >= 0:
		if TouchControls._fingers.has(_reel_finger):
			return true
		_reel_finger = -1
	if option("tap"):
		for index: int in TouchControls._fingers:
			if _is_resting(index) and now - TouchControls._fingers[index].start_msec >= HOLD_MSEC:
				_reel_finger = index
				return true
	return false

#endregion


#region Plugging in and out

func _throw(player: Player, target: Aim.Target) -> void:
	if not is_instance_valid(_level) or not _shader:
		return
	_drop_cable(player)
	var grip: Vector3 = _get_grip(player)
	if target.is_too_far:
		target.at = grip + grip.direction_to(target.at) * _get_reach()
		target.holder = null
	_target = target
	_rope = Rope.new()
	_rope.plug_in(player.get_world_3d(), _exclude, target.holder, target.at, target.normal)
	_rope.start(grip)
	_link = Link.THROWN
	_thrown = 0.0
	_cable = Cable.new()
	_cable.setup(_shader, option("color"))
	_level.add_child(_cable)
	_cable.wave = 0.8
	_play(&"throw")
	light_button(_button, true)


func _throw_at_sky(player: Player, direction: Vector3) -> void:
	var wifi: String = option("wifi")
	if wifi == "Never":
		toast("Nothing to plug in to")
		_play(&"lost")
		return
	if direction.y < 0.15:
		toast("Routers only live in the sky")
		return
	if wifi == "Once per jump" and _used_wifi:
		toast("Out of Wi-Fi until you land")
		_play(&"lost")
		return
	_used_wifi = true
	_throw(player, Aim.in_sky(player.get_world_3d(), _get_grip(player), direction, _get_reach(), _exclude))


func _plug_in(player: Player) -> void:
	if _target.is_too_far:
		toast("The cable is too short: %d m, and that is %d m away" % [roundi(_get_reach()), roundi(_target.distance)])
		_play(&"lost")
		_drop_cable(player)
		return
	var grip: Vector3 = _get_grip(player)
	var anchor: Vector3 = _rope.get_anchor()
	var is_grounded: bool = player.is_on_floor()
	_link = Link.PLUGGED
	_rope.start(grip)
	_last_grip = grip
	_is_flung = false
	_reeled = 0.0
	_take_off = 0.0
	_shorten_speed = SHORTEN_SPEED
	_goal_length = _rope.length
	_cable.connect_at(anchor, _rope.get_normal(), _target.is_solid)
	if _target.is_solid and not _rope.body:
		_used_wifi = false
	_combo += 1
	var note: int = NOTES[mini(_combo - 1, NOTES.size() - 1)]
	_play(&"plug", pow(2.0, note / 12.0))
	if not _has_dialled:
		_has_dialled = true
		_play(&"dial", 1.0, 0.45)
	if Settings.haptics_enabled:
		Input.vibrate_handheld(18)
	if player.bounce_vfx:
		player.bounce_vfx.emit_vfx({&"direction": _rope.get_normal(), &"global_position": anchor + _rope.get_normal() * 0.2})
	if _combo == PARTY:
		toast("LAN party! %d sockets without touching the floor" % _combo)

	if _rope.body:
		_goal_length = minf(_rope.length, LEASH)
		_rope.body.sleeping = false
		if int(load_value("leashes", 0)) < 3:
			save_value("leashes", int(load_value("leashes", 0)) + 1)
			toast("It follows you now. The plug button lets it go")
		return
	var rise: float = anchor.y - grip.y
	if rise < 1.5:
		return
	if option("lift"):
		_goal_length = clampf(anchor.y - _find_floor(player, grip, anchor) - 2.2, minf(maxf(2.5, _rope.length * 0.45), _rope.length), _rope.length)
		# A long cable would drag Anon over the floor before it is short enough.
		_shorten_speed = clampf((_rope.length - _goal_length) / 0.75, SHORTEN_SPEED, 20.0)
		_take_off = 1.2
	if is_grounded:
		if not option("lift") or rise < 2.5:
			return
		_lift_off(player, 7.0)
	# A little head start.
	player.velocity += (anchor - grip).slide(Vector3.UP).limit_length(1.0) * 5.0 * float(option("swing"))


## The highest floor on the way, or something far below.
func _find_floor(player: Player, grip: Vector3, anchor: Vector3) -> float:
	var highest: float = grip.y - 40.0
	for part: float in [0.0, 0.45, 0.8]:
		var from: Vector3 = grip.lerp(anchor, part)
		var hit: Dictionary = Rope.cast(player.get_world_3d(), from, from + Vector3.DOWN * 50.0, _exclude)
		if not hit.is_empty():
			highest = maxf(highest, hit["position"].y)
	return highest


func _lift_off(player: Player, speed: float) -> void:
	_lifting = 0.4
	# It can't be the jump that a player still has after running off an edge.
	_air_time = 0.3
	player.velocity = Vector3(player.velocity.x, maxf(player.velocity.y, speed), player.velocity.z)
	var state: State = player.movement_state_machine.current_state
	if player.player_mode == Player.PlayerModes.CHARACTERBODY and state and not state is PlayerAerialState:
		state.transition_to("Aerial", {&"min_gravity_duration": 99.0})


## [param is_jump] is a jump off the cable, which gives a push.
func _let_go(player: Player, is_jump: bool) -> void:
	var is_leash: bool = _rope != null and _rope.body != null
	_drop_cable(player)
	_play(&"unplug", 1.0 if is_jump else 0.85)
	if is_leash or player.is_on_floor():
		return
	if is_jump:
		var power: float = option("fling")
		var velocity: Vector3 = player.velocity * (1.0 + 0.12 * power) + Vector3.UP * 5.5 * power
		player.velocity = velocity.limit_length(MAX_SPEED)
		InputBuffers.use_buffered_jump()
		if player.bounce_vfx and velocity.length() > 1.0:
			player.bounce_vfx.emit_vfx({&"direction": velocity, &"global_position": _get_grip(player)})
	_is_flung = true
	_flung_from = _get_grip(player)
	if player.velocity.length() > 17.0 and player.player_mode == Player.PlayerModes.CHARACTERBODY and player.rig_afterimage_vfx:
		player.rig_afterimage_vfx.ramp_index = 1
		player.rig_afterimage_vfx.emit_vfx()
		_ghosts = 0.45


func _lose(player: Player, why: String) -> void:
	_drop_cable(player)
	_play(&"lost")
	if why:
		toast(why)


## Without any sound or push.
func _drop_cable(player: Player) -> void:
	if is_instance_valid(_cable):
		if is_instance_valid(_old_cable):
			_old_cable.queue_free()
		_old_cable = _cable
		_cable.pull_out(_get_hand(player))
	_cable = null
	_rope = null
	_target = null
	_link = Link.NONE
	_is_reeling = false
	_reel_finger = -1
	_lifting = 0.0
	light_button(_button, false)

#endregion


#region Every step

func _physics_process(delta: float) -> void:
	var player: Player = _get_player()
	if not player:
		_button_pressed = false
		return
	var state: State = player.movement_state_machine.current_state
	if state.name in BUSY_STATES or not player.velocity_component.entity:
		_button_pressed = false
		_is_flung = false
		_combo = 0
		if _link != Link.NONE:
			_drop_cable(player)
		_set_gliding(player, false)
		return
	_is_reeling = _update_holding(player)
	_lifting = maxf(_lifting - delta, 0.0)
	_take_off = maxf(_take_off - delta, 0.0)
	var on_floor: bool = player.is_on_floor() and _lifting <= 0.0
	_air_time = 0.0 if on_floor else _air_time + delta
	if on_floor:
		_touch_floor(player)
	_ghosts = _fade_ghosts(player, state, delta)

	match _link:
		Link.THROWN:
			_thrown += THROW_SPEED * delta
			if not _rope.is_there():
				_drop_cable(player)
			elif _thrown >= _get_grip(player).distance_to(_rope.get_anchor()):
				_plug_in(player)
		Link.PLUGGED:
			_hang(player, on_floor, delta)
	var is_hanging: bool = _link == Link.PLUGGED and not _rope.body
	var in_air: bool = not on_floor and not state.name.begins_with("Wall")
	_set_gliding(player, in_air and (is_hanging or _is_flung))


func _hang(player: Player, on_floor: bool, delta: float) -> void:
	var grip: Vector3 = _get_grip(player)
	if not _rope.is_there():
		_lose(player, "Connection lost: the socket is gone")
		return
	# Through a portal, or back to a checkpoint. Changing into a marble only moves it a little.
	if grip.distance_to(_last_grip) > 3.0 + player.velocity.length() * delta * 3.0:
		_drop_cable(player)
		return
	_last_grip = grip
	if _rope.body:
		_pull_body(player, grip, delta)
		return
	var state: State = player.movement_state_machine.current_state
	if Input.is_action_just_pressed(&"jump") and _air_time > 0.25 and not state.name.begins_with("Wall") and Cursor.get_mode() != Cursor.Mode.MENU:
		_let_go(player, true)
		return

	_rope.follow(grip)
	var total: float = _rope.get_used() + grip.distance_to(_rope.get_near())
	if total > _get_reach() * 1.25 + 2.0:
		_lose(player, "Connection lost: that was more than %d m" % roundi(_get_reach()))
		return
	var pull: float = 0.0
	if _is_reeling:
		pull = REEL_SPEED * float(option("reel"))
		_goal_length = 0.0
		if on_floor and _rope.get_near().y > grip.y + 1.5:
			_lift_off(player, 5.0)
			on_floor = false
	elif on_floor and _take_off > 0.0 and _rope.length > _goal_length + 0.5:
		pull = _shorten_speed
		_lift_off(player, 6.0)
	elif on_floor:
		# Walking around takes as much cable as it needs, and takes it back.
		_rope.length = total
		_goal_length = total
		_rope.taut = false
		return
	elif _rope.length > _goal_length and _goal_length > 0.0:
		pull = _shorten_speed
	elif _goal_length <= 0.0:
		_goal_length = _rope.length
	if pull > 0.0:
		var shortest: float = _rope.get_used() + SHORTEST
		var before: float = _rope.length
		# Not much shorter than it really is, or it would jerk once something gives way.
		_rope.length = maxf(maxf(before - pull * delta, total - 2.0), maxf(shortest, _goal_length))
		_rope.length = minf(_rope.length, before)
		pull = minf(pull, (before - _rope.length) / delta) if _rope.length > shortest else 0.0
		_tick_reel(before - _rope.length)

	var aerial: = state as PlayerAerialState
	if aerial:
		# Otherwise falling is twice as fast as rising, and no swing would be round.
		aerial.min_gravity_duration = 99.0
	var velocity: Vector3 = _rope.hold(grip, player.velocity, pull)
	if _rope.taut:
		velocity = _pump(velocity, grip.direction_to(_rope.get_near()), delta)
	_set_velocity(player, velocity.limit_length(MAX_SPEED))


## A ragdoll is mostly held by its chest, so the rest of it dangles.
func _set_velocity(player: Player, velocity: Vector3) -> void:
	var torso: RagdollTorso = player.ragdoll_torso
	if player.player_mode != Player.PlayerModes.RAGDOLL or not torso or torso.mass <= 0.0:
		player.velocity = velocity
		return
	var change: Vector3 = velocity - player.velocity
	player.velocity += change * 0.5
	torso.linear_velocity += change * 0.5 * minf(torso.get_total_mass() / torso.mass, 6.0)


## The stick speeds up a swing, along the circle that the cable allows.
func _pump(velocity: Vector3, link: Vector3, delta: float) -> Vector3:
	var push: Vector3 = Global.apply_camera_basis_3d(GameInput.get_move_vector()).slide(link)
	if push.length() > 0.05:
		var power: float = option("swing")
		var direction: Vector3 = push.normalized()
		var room: float = maxf(PUMP_MAX_SPEED * maxf(power, 0.5) - velocity.dot(direction), 0.0)
		velocity += direction * minf(PUMP * power * minf(push.length(), 1.0) * delta, room)
	return velocity * (1.0 - 0.12 * delta)


## Something loose comes along like a dog.
func _pull_body(player: Player, grip: Vector3, delta: float) -> void:
	var body: RigidBody3D = _rope.body
	_rope.follow(grip)
	var link: Vector3 = grip - _rope.get_anchor()
	var distance: float = link.length()
	if distance > _get_reach() * 1.25 + 2.0:
		_lose(player, "Connection lost: it was too slow")
		return
	var rate: float = REEL_SPEED * float(option("reel")) if _is_reeling else SHORTEN_SPEED
	var shortest: float = SHORTEST if _is_reeling else LEASH
	var before: float = _rope.length
	_rope.length = maxf(minf(before, maxf(before - rate * delta, distance - 2.0)), minf(shortest, before))
	if _is_reeling:
		_tick_reel(before - _rope.length)
	var too_far: float = distance - _rope.length
	_rope.taut = too_far > 0.0
	if too_far <= 0.0 or distance < 0.1:
		return
	var direction: Vector3 = link / distance
	var wanted: float = minf(too_far * 6.0, 22.0) + maxf(player.velocity.dot(direction), 0.0)
	var now: float = body.linear_velocity.dot(direction)
	body.sleeping = false
	if now < wanted:
		body.linear_velocity += direction * (wanted - now) * 0.4


func _tick_reel(meters: float) -> void:
	_reeled += meters
	if _reeled > 0.7:
		_reeled = 0.0
		if _is_reeling:
			_play(&"tick", randf_range(0.95, 1.1), 0.7)


func _touch_floor(player: Player) -> void:
	if _link == Link.NONE:
		_used_wifi = false
	var sockets: int = _combo
	_combo = 0 if _link == Link.NONE else mini(_combo, 1)
	if sockets > int(load_value("combo", 2)):
		save_value("combo", sockets)
		toast("New record: %d sockets without touching the floor" % sockets)
	if not _is_flung:
		return
	_is_flung = false
	var flown: float = (_get_grip(player) - _flung_from).slide(Vector3.UP).length()
	var best: float = load_value("fling", 15.0)
	if flown > best + 0.5:
		save_value("fling", flown)
		toast("New record: flew %d m without a connection" % roundi(flown))


## The marble and a landing leave as they are, so this only stops what _let_go() started.
func _fade_ghosts(player: Player, state: State, delta: float) -> float:
	if _ghosts <= 0.0:
		return 0.0
	var left: float = _ghosts - delta
	if state is PlayerLongJumpingState or state is PlayerBhoppingState:
		return 0.0
	if left <= 0.0 and player.rig_afterimage_vfx:
		player.rig_afterimage_vfx.stop_vfx()
	return maxf(left, 0.0)


func _set_gliding(player: Player, on: bool) -> void:
	if on == not _gliding.is_empty():
		return
	for config: MovementConfig in _gliding:
		config.movement_modifiers.erase(_glide)
	_gliding.clear()
	if not on or not player:
		return
	var configs: Array[MovementConfig] = player.velocity_component.movement_configs
	for index: int in [PlayerVelocityComponent.Configs.AERIAL_MOVEMENT, PlayerVelocityComponent.Configs.BHOP_MOVEMENT]:
		if index < configs.size() and configs[index]:
			configs[index].movement_modifiers.append(_glide)
			_gliding.append(configs[index])

#endregion


#region Every frame

func _process(delta: float) -> void:
	var player: Player = _get_player()
	if not player:
		if _status:
			_status.hide()
		return
	var hand: Vector3 = _get_grip(player)
	if is_instance_valid(_arm):
		_arm.is_reaching = _link != Link.NONE and player.player_mode == Player.PlayerModes.CHARACTERBODY
		if _rope:
			_arm.target = _rope.get_near()
	hand = _get_hand(player)
	if is_instance_valid(_old_cable):
		_old_cable.keep_hand(hand)
	if is_instance_valid(_cable) and _rope and _rope.is_there():
		var anchor: Vector3 = _rope.get_anchor()
		if _link == Link.THROWN:
			var way: float = maxf(hand.distance_to(anchor), 0.1)
			# Between two physics steps it already flies on.
			var part: float = clampf((_thrown + THROW_SPEED * Engine.get_physics_interpolation_fraction() * get_physics_process_delta_time()) / way, 0.02, 1.0)
			_cable.lay(hand.lerp(anchor, part), hand.direction_to(anchor) * -1.0, [], hand, 0.0)
		else:
			var slack: float = _rope.length - _rope.get_used() - hand.distance_to(_rope.get_near())
			_cable.move_base(anchor, _rope.get_normal())
			_cable.lay(anchor + _rope.get_normal() * 0.05, _rope.get_normal(), _rope.bends, hand, 0.0 if _rope.taut else maxf(slack, 0.12))
	_update_marker(player, delta)
	_update_status(player, delta)
	if _hint_wait > 0.0 and TouchControls.is_gameplay_on() and not player.movement_state_machine.current_state.name in BUSY_STATES:
		# Not earlier, because the main level starts with a long intro.
		_hint_wait -= delta
		if _hint_wait <= 0.0:
			save_value("seen", int(load_value("seen", 0)) + 1)
			toast("Tap a wall to plug in, jump to let go" if option("tap") else "Tap the plug button, jump to let go")


func _update_marker(player: Player, delta: float) -> void:
	if _link != Link.NONE or not option("marker") or not is_instance_valid(_level) or Cursor.get_mode() != Cursor.Mode.CAMERA:
		if is_instance_valid(_marker):
			_marker.hide()
		_search = null
		return
	if not is_instance_valid(_marker):
		_marker = Sprite3D.new()
		_marker.texture = texture("target.png")
		_marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_marker.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		_marker.no_depth_test = true
		_marker.fixed_size = true
		_marker.pixel_size = 0.004
		_marker.hide()
		_level.add_child(_marker)
	if not _search:
		_search = Aim.Search.new()
	if _search.step(player.get_world_3d(), _get_grip(player), _get_ahead(), _get_reach(), _exclude, RAYS_PER_FRAME):
		if _search.best:
			_marker_at = _search.best.at + _search.best.normal * 0.15
			if not _marker.visible:
				_marker.global_position = _marker_at
		_marker.visible = _search.best != null
		_search = null
	if _marker.visible:
		_marker.global_position = _marker.global_position.lerp(_marker_at, 1.0 - exp(-18.0 * delta))
		_marker.modulate.a = 0.75 + 0.2 * sin(Time.get_ticks_msec() * 0.006)


func _update_status(player: Player, delta: float) -> void:
	var is_shown: bool = option("status") and _link == Link.PLUGGED and Cursor.get_mode() != Cursor.Mode.MENU
	_status.visible = is_shown
	if not is_shown:
		_status_wait = 0.0
		return
	_status_wait -= delta
	if _status_wait > 0.0:
		return
	_status_wait = 0.1
	var text: String = "%s   %d Mbit/s   %d m" % ["LAN" if _target and _target.is_solid else "Wi-Fi", roundi(player.velocity.length() * 4.0), roundi(_rope.length)]
	if _combo > 1:
		text += "   x%d" % _combo
	var screen: Vector2 = get_viewport().get_visible_rect().size
	_status.text = text
	_status.scale = Vector2.ONE * MobilePlatform.ui_scale_for(minf(screen.x, screen.y))
	_status.reset_size()
	_status.position = Vector2((screen.x - _status.size.x * _status.scale.x) * 0.5, screen.y * 0.97 - _status.size.y * _status.scale.y).round()

#endregion


#region Small things

## Null if there is nobody to play with.
func _get_player() -> Player:
	var player: Player = Global.get_player()
	if not is_instance_valid(_level) or not is_instance_valid(player) or not player.is_node_ready() or not player.is_inside_tree():
		return null
	if not player.movement_state_machine or not player.movement_state_machine.current_state or not player.get_current_body():
		return null
	return player


## Where the cable pulls.
func _get_grip(player: Player) -> Vector3:
	match player.player_mode:
		Player.PlayerModes.MARBLE:
			return player.marble.global_position
		Player.PlayerModes.RAGDOLL:
			return player.ragdoll_torso.global_position
	return player.characterbody.global_position + Vector3.UP * 1.3


## Where it seems to pull.
func _get_hand(player: Player) -> Vector3:
	if player.player_mode == Player.PlayerModes.CHARACTERBODY and is_instance_valid(_arm):
		return _arm.get_hand()
	return _get_grip(player)


## Where the stick points, or else the camera.
func _get_ahead() -> Vector3:
	var move: Vector2 = GameInput.get_move_vector()
	var ahead: Vector3 = Vector3.ZERO
	if move.length() > 0.4:
		ahead = Global.apply_camera_basis_3d(move).slide(Vector3.UP)
	if ahead.length() < 0.05:
		var holder: CameraHolder = Global.get_camera_holder()
		if is_instance_valid(holder):
			ahead = (-holder.global_basis.z).slide(Vector3.UP)
	return ahead.normalized() if ahead.length() > 0.05 else Vector3.FORWARD


func _get_reach() -> float:
	return option("range")


func _play(key: StringName, pitch: float = 1.0, loudness: float = 1.0) -> void:
	var volume: float = float(option("volume")) * loudness
	var stream: AudioStream = _sounds.get(key)
	if volume <= 0.0 or not stream or not _speaker:
		return
	if not _speaker.playing:
		_speaker.play()
	var playback: = _speaker.get_stream_playback() as AudioStreamPlaybackPolyphonic
	if playback:
		playback.play_stream(stream, 0.0, linear_to_db(volume), pitch)

#endregion
