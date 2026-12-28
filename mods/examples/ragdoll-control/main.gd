extends Mod
## One button that turns Anon into a ragdoll until it is tapped again. This script has the button, the options and
## what is allowed when. What a ragdoll does with all those settings is in limp.gd.

const Limp = preload("limp.gd")

const PHYSICS: Array[String] = ["speed", "bounce", "stiffness", "gravity", "jump", "launch", "spin", "grip", "drag", 
	"stretch", "twitch", "balloon", "head", "limbs", "weight"]
## What is different from "Normal", which has all the defaults.
const PRESETS: Dictionary[String, Dictionary] = {
	"Normal": {}, 
	"Rubber": {"bounce": 1.0, "stiffness": 0.55, "stretch": 0.3, "jump": 11.0}, 
	"Jelly": {"bounce": 0.6, "stiffness": 0.0, "stretch": 1.0, "grip": 0.5}, 
	"Wooden": {"bounce": 0.25, "stiffness": 1.0, "grip": 0.5, "weight": 2.0, "spin": 16.0}, 
	"Moon": {"gravity": 0.15, "bounce": 0.7, "jump": 5.0}, 
	"Balloon": {"balloon": 1.0, "speed": 7.0, "stiffness": 0.1}, 
	"Soap": {"grip": 0.0, "speed": 16.0, "bounce": 0.3, "launch": 14.0}, 
	"Big head": {"head": 3.0, "limbs": 0.6, "spin": 18.0}, 
	"Fish": {"twitch": 1.0, "speed": 6.0, "stiffness": 0.5, "grip": 0.4}, 
	"Chaos": {"speed": 20.0, "bounce": 1.1, "stiffness": 0.1, "jump": 16.0, "launch": 22.0, "spin": 26.0, "stretch": 0.7, 
		"twitch": 0.7, "head": 1.8, "limbs": 1.4}, 
}
const OWN: String = "My own"
const HIT_SOUNDS: Dictionary[String, String] = {"Bonk": "bonk", "Rubber duck": "duck", "Boing": "boing", "Bones": "bones"}
const FOREVER: float = INF
## In these the button does nothing, because the game needs the player for something else.
const BUSY: Dictionary[StringName, String] = {
	&"Cooked": "", &"Respawning": "", &"Locked": "Not in the middle of a conversation", &"Dialogue": "Not in the middle of a conversation", 
	&"Noclip": "Not while flying", &"MarbleTubing": "Not inside of a tube"}
## The same speed as the game's own black and white picture for a hard hit.
const HARD_HIT: float = 30.0
const SLOW_HIT: float = 13.0
const SLOW_SPEED: float = 0.25
const SLOW_MSEC: int = 550

var _button: StringName
var _was_pressed: bool = false
var _settings: Dictionary = {}
var _is_filling: bool = false

## Whether the button is on.
var _is_wanted: bool = false
## Whether Anon was a ragdoll in the last step, because of the button.
var _was_limp: bool = false
var _is_fresh: bool = false
var _limp_time: float = 0.0
## How often something else put Anon back on their feet in a short time.
var _forced: int = 0
var _limp: Limp
var _carried: Vector3
var _last_velocity: Vector3
var _has_last_velocity: bool = false
var _was_jumping: bool = false

var _hit_msec: int = 0
var _hard_msec: int = 0
var _slow_until: int = 0
var _slow_from: float = 1.0
var _slow_now: float = 1.0
var _hint_wait: float = -1.0
var _speaker: AudioStreamPlayer
var _sounds: Dictionary[String, AudioStream] = {}


#region Called by the game

func _mod_enabled() -> void:
	_button = add_button("ragdoll", texture("button.png"), func() -> void: _was_pressed = true, KEY_0)
	_place_button()
	for key: String in HIT_SOUNDS:
		_sounds[key] = sound(HIT_SOUNDS[key] + ".wav")
	_speaker = AudioStreamPlayer.new()
	var mixer: = AudioStreamPolyphonic.new()
	mixer.polyphony = 6
	_speaker.stream = mixer
	_speaker.bus = AudioManager.SFX_BUS
	add_child(_speaker)
	_read_settings()


func _mod_disabled() -> void:
	_start_over()


func _title_opened(_level: Node) -> void:
	_start_over()


func _level_started(_level: Node) -> void:
	_start_over()


func _player_ready(player: Player) -> void:
	_read_settings()
	_limp = Limp.make(player)
	if not _limp:
		push_error("This ragdoll isn't the one that this mod knows")
		return
	_limp.on_hit = _on_hit
	_hint_wait = 2.0 if int(load_value("hints", 0)) < 2 else -1.0


## The old player is gone, or about to be.
func _start_over() -> void:
	if _limp:
		_limp.end()
	_limp = null
	_set_wanted(false)
	_end_slow()
	_was_pressed = false
	_has_last_velocity = false
	_forced = 0
	_hint_wait = -1.0


## Versions of the port before 1.16 can't do this, and have it in the top left.
func _place_button() -> void:
	if has_method(&"put_button_right"):
		call(&"put_button_right", _button, option("thumb"))


func _option_changed(key: String, value: Variant) -> void:
	if _is_filling:
		return
	if key == "thumb":
		_place_button()
	if key == "preset" and PRESETS.has(value):
		_fill_in(PRESETS[value])
	elif key in PHYSICS:
		_name_preset()
	_read_settings()
	if _limp and _limp.is_on:
		_limp.tune(_settings)

#endregion


#region Options

func _read_settings() -> void:
	for key: String in PHYSICS:
		_settings[key] = float(option(key))


func _get_default(key: String) -> float:
	for from: Dictionary in info["options"]:
		if from["key"] == key:
			return from["default"]
	return 0.0


## A preset only moves the sliders, so everything it does can be seen and changed.
func _fill_in(preset: Dictionary) -> void:
	_is_filling = true
	for key: String in PHYSICS:
		set_option(key, preset.get(key, _get_default(key)))
	_is_filling = false
	_show_options()


## After moving a slider: is this still one of the presets?
func _name_preset() -> void:
	var found: String = OWN
	for preset: String in PRESETS:
		var fits: Callable = func(key: String) -> bool: return is_equal_approx(option(key), PRESETS[preset].get(key, _get_default(key)))
		if PHYSICS.all(fits):
			found = preset
			break
	if option("preset") != found:
		_is_filling = true
		set_option("preset", found)
		_is_filling = false
		_show_options()


## The menu doesn't notice by itself when a mod changes an option.
func _show_options() -> void:
	for row: Node in get_tree().root.find_children("*", "ModOptionRow", true, false):
		if row is ModOptionRow and row.mod_id == info["id"] and row.is_node_ready():
			row.refresh()

#endregion


#region Limp or not

func _get_player() -> Player:
	var player: Player = Global.get_player()
	if not is_instance_valid(player) or not player.is_node_ready() or not player.is_inside_tree():
		return null
	if not player.movement_state_machine or not player.movement_state_machine.current_state or not player.get_current_body():
		return null
	return player


func _set_wanted(on: bool) -> void:
	_is_wanted = on
	_was_limp = false
	_limp_time = 0.0
	light_button(_button, on)


func _physics_process(delta: float) -> void:
	var player: Player = _get_player()
	if not player or not _limp or not _limp.is_there():
		_was_pressed = false
		return
	if _was_pressed:
		_was_pressed = false
		_on_tapped(player)
	_watch_for_hits(player)
	if _is_wanted:
		_stay_limp(player, delta)

	var state: State = player.movement_state_machine.current_state
	var is_dragged: bool = state is PlayerBeingDraggedState
	var is_ragdoll: bool = (state is PlayerRagdollState or is_dragged) and player.player_mode == Player.PlayerModes.RAGDOLL
	if is_ragdoll and (_is_wanted or option("game")):
		if not _limp.is_on:
			_limp.begin(_settings)
		var jumps: bool = GameInput.is_action_pressed(&"jump")
		_limp.step(delta, _get_move(), jumps and not _was_jumping, GameInput.is_action_pressed(&"do_marble"), not is_dragged)
		_was_jumping = jumps
		if option("camera"):
			_limp.lift_camera(delta)
	else:
		_was_jumping = true
		# On the way into a ragdoll, the player still is the old one until the end of the step.
		if is_ragdoll or not (state is PlayerRagdollState or is_dragged):
			_limp.end()


func _get_move() -> Vector3:
	return Global.apply_camera_basis_3d(GameInput.get_move_vector()).limit_length(1.0)


func _on_tapped(player: Player) -> void:
	var state: State = player.movement_state_machine.current_state
	if _is_wanted:
		_set_wanted(false)
		_stand_up(player)
		return
	if BUSY.has(state.name) or (is_instance_valid(CutscenePlayer.instance) and CutscenePlayer.instance.is_covering_screen()):
		if BUSY.get(state.name, ""):
			toast(BUSY[state.name])
		return
	if player.player_mode == Player.PlayerModes.MARBLE and not player.can_stand_up() and not _limp.lie_down(player.marble.global_position):
		toast("There is no room to go limp here")
		return
	_go_limp(player, Vector3.INF)


## [param carried] is a velocity to keep, for when the game already took that away.
func _go_limp(player: Player, carried: Vector3) -> void:
	_set_wanted(true)
	_is_fresh = true
	_forced = 0
	_carried = carried
	if player.movement_state_machine.current_state is PlayerRagdollState or player.movement_state_machine.current_state is PlayerBeingDraggedState:
		_is_fresh = false
	if int(load_value("lessons", 0)) < 2:
		save_value("lessons", int(load_value("lessons", 0)) + 1)
		toast("Stick crawls, jump hops, ball spins")


## Every step while the button is on.
func _stay_limp(player: Player, delta: float) -> void:
	var state: State = player.movement_state_machine.current_state
	if state is PlayerRagdollState or state is PlayerBeingDraggedState:
		_was_limp = true
		_limp_time += delta
		if _limp_time > 2.0:
			_forced = 0
		var ragdoll: = state as PlayerRagdollState
		if ragdoll:
			# The game counts to this before it lets Anon stand up. Its own hits keep changing it.
			ragdoll.duration = FOREVER
		var seconds: float = option("getup")
		if seconds > 0.0 and ragdoll and _limp_time > seconds and (player.is_on_floor() or _limp_time > seconds + 6.0):
			_set_wanted(false)
			_stand_up(player)
		return
	if state.name == &"Respawning" or state.name == &"Cooked":
		if not option("stay"):
			_set_wanted(false)
		_was_limp = false
		return
	if BUSY.has(state.name):
		# A conversation or a flight. Anon falls over again afterwards.
		_was_limp = false
		return
	if _was_limp:
		_was_limp = false
		_forced += 1
		if _forced > 2:
			# Some place really wants Anon on their feet.
			_set_wanted(false)
			return
	_limp_time = 0.0
	if _is_fresh:
		_is_fresh = false
		_throw(player)
	if not player.ragdoll(FOREVER, false):
		_set_wanted(false)


## Somebody who stands still would keep standing there as a ragdoll, so everybody gets a little push.
func _throw(player: Player) -> void:
	var up: Vector3 = player.get_control_up()
	var velocity: Vector3 = player.velocity if not _carried.is_finite() else _carried
	var ahead: Vector3 = _get_move().slide(up)
	if ahead.length() < 0.1:
		ahead = velocity.slide(up)
	if ahead.length() < 1.0:
		ahead = -player.characterbody.global_basis.z.slide(up)
	ahead = ahead.normalized() if ahead.length() > 0.01 else Vector3.FORWARD
	var power: float = _settings["launch"]
	var push: Vector3 = (ahead * 0.75 + up * 0.65) * power
	if _carried.is_finite():
		push = _carried - player.velocity
	_limp.throw(push, up.cross(ahead) * (3.2 + power * 0.22))


func _stand_up(player: Player) -> void:
	var state: State = player.movement_state_machine.current_state
	var noclip: = state as PlayerNoclipState
	if noclip and noclip._prev_state_name == "Ragdoll":
		noclip._prev_state_name = "Aerial"
	if not (state is PlayerRagdollState or state is PlayerBeingDraggedState):
		return
	if player.player_mode != Player.PlayerModes.RAGDOLL:
		state.transition_to("Aerial")
		return
	if not player.is_stand_up_clear(player.resolve_stand_up_origin(player.get_ragdoll_stand_up_origin())):
		# Under something low. The marble fits everywhere, and knows when there is room again.
		state.transition_to("MarbleAerial")
	elif player.is_on_floor():
		state.transition_to("Landing")
	else:
		state.transition_to("Aerial")


## Falling over by itself, after running or falling into something.
func _watch_for_hits(player: Player) -> void:
	var limit: float = option("trip")
	var body: PlayerCharacterBody3D = player.characterbody
	if limit <= 0.0 or _is_wanted or player.player_mode != Player.PlayerModes.CHARACTERBODY \
			or BUSY.has(player.movement_state_machine.current_state.name):
		_has_last_velocity = false
		return
	var before: Vector3 = _last_velocity
	var had: bool = _has_last_velocity
	_last_velocity = body.velocity
	_has_last_velocity = true
	if not had:
		return
	for i: int in body.get_slide_collision_count():
		var normal: Vector3 = body.get_slide_collision(i).get_normal()
		var speed: float = -before.dot(normal)
		if speed >= limit:
			_go_limp(player, before.slide(normal) + normal * minf(speed * float(_settings["bounce"]), 25.0))
			_on_hit(speed, body.global_position)
			return

#endregion


#region Hits

func _on_hit(speed: float, at: Vector3) -> void:
	var now: int = Time.get_ticks_msec()
	if speed > 2.0 and now - _hit_msec > 90:
		_hit_msec = now
		_play_hit(speed, at)
	if speed > SLOW_HIT and option("slowmo"):
		_start_slow(now)
	if speed > HARD_HIT and now - _hard_msec > 1500:
		_hard_msec = now
		var player: Player = _get_player()
		if player and player.impact_trail_vfx:
			player.impact_trail_vfx.emit_vfx()
		if option("sound") != "None":
			Global.trigger_impact(at)
		if Settings.haptics_enabled:
			Input.vibrate_handheld(30)


func _play_hit(speed: float, at: Vector3) -> void:
	var kind: String = option("sound")
	if kind == "Normal":
		AudioManager.play_sound_effect_at_location_3d(SFX.Name.D_HIT_LIGHT, at)
		return
	var stream: AudioStream = _sounds.get(kind)
	if not stream:
		return
	if not _speaker.playing:
		_speaker.play()
	var playback: = _speaker.get_stream_playback() as AudioStreamPlaybackPolyphonic
	if playback:
		var loudness: float = clampf(remap(speed, 2.0, 20.0, 0.25, 1.0), 0.25, 1.0)
		playback.play_stream(stream, 0.0, linear_to_db(loudness), randf_range(0.9, 1.1) * clampf(remap(speed, 2.0, 30.0, 1.15, 0.8), 0.8, 1.15))


func _start_slow(now: int) -> void:
	# Not again and again while bouncing.
	if now < _slow_until + 1500 or Engine.time_scale < 0.5:
		return
	_slow_until = now + SLOW_MSEC
	_slow_from = Engine.time_scale
	_slow_now = _slow_from * SLOW_SPEED
	Engine.time_scale = _slow_now


func _end_slow() -> void:
	# If it isn't what it was set to, somebody else changed it, and then it is theirs.
	if _slow_now != _slow_from and is_equal_approx(Engine.time_scale, _slow_now):
		Engine.time_scale = _slow_from
	_slow_now = _slow_from


func _process(delta: float) -> void:
	if _slow_now != _slow_from and Time.get_ticks_msec() > _slow_until:
		_end_slow()
	if _hint_wait > 0.0 and TouchControls.is_gameplay_on():
		var player: Player = _get_player()
		if not player or BUSY.has(player.movement_state_machine.current_state.name):
			return
		_hint_wait -= delta
		if _hint_wait <= 0.0:
			save_value("hints", int(load_value("hints", 0)) + 1)
			if not _is_wanted:
				toast("Tap the ragdoll button to go limp")

#endregion
