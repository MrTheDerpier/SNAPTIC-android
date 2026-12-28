extends Mod
## Fills a level with fake players. This part makes the crowd for every level, and has everything that
## outlives one: the button, the window, the names and chat on the screen, and the sounds.

const Crowd = preload("crowd.gd")
const Bot = preload("bot.gd")
const Hud = preload("hud.gd")
const PlayersPanel = preload("panel.gd")

const WINDOW: PackedScene = preload("res://features/windows/_shared/window_control.tscn")
const CONTENT: NodePath = ^"ShakeContainer/Panel/MarginContainer"
const SOUNDS: Array[StringName] = [&"join", &"leave", &"pop", &"bonk", &"boing"]
const TALKS: Dictionary[String, float] = {"Quiet": 0.0, "Now and then": 0.45, "Chatty": 1.0, "Never stops": 2.6}
## Longer than a tap, and still for that long: then a finger picks somebody up.
const GRAB_MSEC: int = 220
## How much of the boss they take, compared to normal.
const HELP: Dictionary[String, float] = {"A little": 0.5, "Normal": 1.0, "A lot": 2.0}
const TAP_MSEC: int = 250
const STILL: float = 26.0
const QUIET_BEFORE: float = 1.0

var _button: StringName
var _level: Node
var _crowd: Crowd
var _hud: Hud
var _speaker: AudioStreamPlayer
var _sounds: Dictionary[StringName, AudioStream] = {}
var _quiet: float = 0.0
var _hint_due: bool = false
var _window: WindowControl
var _panel: PlayersPanel
var _is_list_old: bool = false
## The finger that is on a fake player.
var _finger: int = -1
var _finger_since: int = 0
var _finger_moved: float = 0.0
var _finger_at: Vector2
var _touched: Bot


#region Called by the game

func _mod_enabled() -> void:
	_button = add_button("players", texture("button.png"), _toggle_window, KEY_9)
	for key: StringName in SOUNDS:
		_sounds[key] = sound("%s.wav" % key)
	_speaker = AudioStreamPlayer.new()
	var mixer: = AudioStreamPolyphonic.new()
	mixer.polyphony = 8
	_speaker.stream = mixer
	_speaker.bus = AudioManager.SFX_BUS
	add_child(_speaker)


func _mod_disabled() -> void:
	_drop_crowd()
	if is_instance_valid(_window):
		_window.queue_free()
	_window = null
	if is_instance_valid(_hud):
		_hud.queue_free()
	_hud = null


func _title_opened(_title: Node) -> void:
	_drop_crowd()
	if is_instance_valid(_window):
		_window.queue_free()
	_forget_window()
	if is_instance_valid(_hud):
		_hud.queue_free()
	_hud = null


func _level_started(level: Node) -> void:
	_drop_crowd()
	_level = level


func _player_ready(_player: Player) -> void:
	_drop_crowd()
	if not is_instance_valid(_level) or not _level.is_inside_tree():
		return
	_crowd = Crowd.new()
	_crowd.wanted = roundi(option("count"))
	_crowd.mix = option("mix")
	_crowd.max_ragdolls = roundi(option("ragdoll_limit"))
	_crowd.is_colorful = is_mod_on("anon-colors")
	_crowd.can_be_pushed = option("push")
	_crowd.is_bouncy = option("bounce")
	_crowd.chattiness = TALKS.get(option("talk"), 1.0)
	if option("boss_help"):
		_crowd.fight.finder = _find_boss
		_crowd.fight.hearts = (option("boss_hearts") as String).to_int()
		_crowd.fight.strength = HELP.get(option("boss_strength"), 1.0)
	_crowd.changed.connect(func() -> void: _is_list_old = true)
	_crowd.wants_sound.connect(_play)
	_level.add_child(_crowd)
	_quiet = 0.0
	_hint_due = load_value("seen", 0) < 3
	_place_hud()
	_is_list_old = true


func _process(delta: float) -> void:
	if not is_instance_valid(_crowd):
		return
	if not _crowd.is_open:
		_quiet = _quiet + delta if _is_quiet() else 0.0
		if _quiet > QUIET_BEFORE:
			_crowd.open()
			if _hint_due:
				_hint_due = false
				save_value("seen", load_value("seen", 0) + 1)
				toast("Hold a finger on somebody to pick them up")
	_watch_finger()
	if _is_list_old and is_instance_valid(_panel):
		_is_list_old = false
		_refresh_panel()

#endregion


func _drop_crowd() -> void:
	_let_go()
	if is_instance_valid(_crowd):
		_crowd.queue_free()
	_crowd = null
	if is_instance_valid(_hud):
		_hud.follow(null)


## The giant cursor of the mod Cursor Boss, while there is a fight. Older versions of it can't be helped.
func _find_boss() -> Node3D:
	var other: Mod = Mods.get_mod("cursor-boss")
	return other.call(&"get_boss") as Node3D if other and other.has_method(&"get_boss") else null


func _is_quiet() -> bool:
	if LevelLoader.is_loading or UILoader.is_loading or Cursor.get_mode() == Cursor.Mode.MENU:
		return false
	if is_instance_valid(CutscenePlayer.instance) and CutscenePlayer.instance.is_covering_screen():
		return false
	return is_instance_valid(Global.get_player()) and _crowd.tape_end > 0 and _crowd.is_player_free()


## Above the world, and below the windows and menus.
func _place_hud() -> void:
	if not is_instance_valid(_hud):
		var view: Control = Global.get_game_view()
		if not view:
			return
		_hud = Hud.new()
		view.add_child(_hud)
		var cover: Node = view.get_node_or_null(^"UIViewportContainer")
		if cover:
			view.move_child(_hud, cover.get_index())
	_hud.show_names = option("names")
	_hud.show_bubbles = option("talk") != "Quiet"
	_hud.show_chat = option("chat")
	_hud.follow(_crowd)


func _play(key: StringName, volume: float, pitch: float) -> void:
	var stream: AudioStream = _sounds.get(key)
	if not stream or not option("sounds"):
		return
	if not _speaker.playing:
		_speaker.play()
	var playback: = _speaker.get_stream_playback() as AudioStreamPlaybackPolyphonic
	if playback:
		playback.play_stream(stream, 0.0, volume, pitch)


#region Fingers

func _input(event: InputEvent) -> void:
	if not is_instance_valid(_crowd) or not _crowd.is_open:
		return
	var touch: = event as InputEventScreenTouch
	if touch:
		if touch.pressed:
			if _finger == -1:
				_put_down(touch)
		elif touch.index == _finger:
			_lift(touch)
		return
	var drag: = event as InputEventScreenDrag
	if drag and drag.index == _finger:
		_finger_at = drag.position
		_finger_moved += drag.relative.length()
		if _crowd.get_held():
			_crowd.move_finger(_to_world(drag.position))
			# The camera would turn as well.
			get_viewport().set_input_as_handled()


func _put_down(touch: InputEventScreenTouch) -> void:
	if not option("grab") or not TouchControls.is_gameplay_on():
		return
	var view: SubViewport = _crowd.get_viewport() as SubViewport
	if not view:
		return
	var slop: float = TouchControls.finger_slop_in(view) * 0.4
	var bot: Bot = _crowd.find_at(_to_world(touch.position), slop)
	if not bot:
		return
	_finger = touch.index
	_finger_since = Time.get_ticks_msec()
	_finger_moved = 0.0
	_finger_at = touch.position
	_touched = bot


func _lift(touch: InputEventScreenTouch) -> void:
	var held: Bot = _crowd.get_held()
	# The touch controls have to see this too, or they think that the finger is still there.
	if not held and not touch.canceled and is_instance_valid(_touched) and _is_on_world()\
	and Time.get_ticks_msec() - _finger_since <= TAP_MSEC and _finger_moved < _still():
		_crowd.poke(_touched)
	_let_go()


func _let_go() -> void:
	_finger = -1
	_touched = null
	if is_instance_valid(_crowd):
		_crowd.let_go()


func _watch_finger() -> void:
	if _finger == -1:
		return
	if not TouchControls._fingers.has(_finger):
		_let_go()
		return
	if _crowd.get_held():
		if not _crowd.is_player_free():
			_let_go()
		return
	if not is_instance_valid(_touched) or _finger_moved > _still():
		_touched = null
		return
	if Time.get_ticks_msec() - _finger_since > GRAB_MSEC and _is_on_world():
		if Settings.haptics_enabled:
			Input.vibrate_handheld(25)
		_crowd.grab(_touched, _to_world(_finger_at))


## Not on the stick, a button or a window: the game itself uses this finger for the camera.
func _is_on_world() -> bool:
	var finger: Variant = TouchControls._fingers.get(_finger)
	return finger != null and finger.role == TouchControls.Role.LOOK


func _still() -> float:
	return STILL * (TouchControls._overlay.unit if TouchControls._overlay else 1.0)


func _to_world(at: Vector2) -> Vector2:
	return Cursor.point_in(_crowd.get_viewport(), at)

#endregion


#region The window

func _toggle_window() -> void:
	if not is_instance_valid(_window):
		_open_window()
	elif _window.is_minimized():
		_window.un_minimize()
	else:
		_window._on_close_button_pressed()


func _open_window() -> void:
	if not is_instance_valid(_crowd) or not is_instance_valid(WindowsScreen.instance) or not WindowsScreen.instance.is_inside_tree():
		return
	var window: WindowControl = WINDOW.instantiate()
	window.title_text = "Players"
	window.icon = texture("window.png")
	window.free_on_close = true
	window.center_on_ready = false
	window.scale = Vector2.ZERO
	var content: Node = window.get_node_or_null(CONTENT)
	if not content:
		window.free()
		return
	_panel = PlayersPanel.new()
	content.add_child(_panel)
	content.move_child(_panel, 0)
	_panel.add_pressed.connect(_on_add)
	_panel.remove_pressed.connect(_on_remove)
	_panel.kick_pressed.connect(_on_kick)
	_panel.order_pressed.connect(_on_order)
	WindowsScreen.instance.add_child(window)
	_window = window
	window.close_button_pressed.connect(_forget_window)
	window.tree_exiting.connect(_on_window_gone.bind(window))
	window.state_changed.connect(_on_window_state_changed)
	WindowsScreen.instance.raise(window)
	light_button(_button, true)
	_refresh_panel()
	# Containers need a frame to find out how big everything is.
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_instance_valid(window) or not window.is_inside_tree() or window != _window:
		return
	if not MobilePlatform.is_mobile():
		window.shake_container.custom_minimum_size = (window.shake_container.get_node(^"Panel") as Control).get_combined_minimum_size()
		window.custom_minimum_size = window.shake_container.custom_minimum_size
	var usable: Vector2 = window._usable_area()
	var area: Vector2 = window.get_parent_area_size()
	# On the right of Anon, where the finger that opened it is not in the way.
	var least: Vector2 = window.custom_minimum_size
	var target: = Rect2(Vector2(area.x * 0.5 + 40.0, area.y * 0.15), Vector2(least.x, minf(least.y + 60.0, usable.y)).max(least))
	target = window._place_for_touch(target)
	window.position = target.get_center()
	window.size = target.size
	window._run_new_size_tween(target)


func _on_window_state_changed(state: WindowControl.WindowState) -> void:
	light_button(_button, state != WindowControl.WindowState.MINIMIZED)


func _on_window_gone(window: WindowControl) -> void:
	if window == _window:
		_forget_window()


func _forget_window() -> void:
	_window = null
	_panel = null
	light_button(_button, false)


func _refresh_panel() -> void:
	if not is_instance_valid(_panel) or not is_instance_valid(_crowd):
		return
	var players: Array = []
	for bot: Bot in _crowd.get_online():
		players.append([bot.title, bot.kind, bot.color])
	_panel.show_players(players)


func _on_add(kind: int) -> void:
	if not is_instance_valid(_crowd):
		return
	var bot: Bot = _crowd.add_bot(kind)
	if not bot:
		toast("The server is full")
		return
	_crowd.wanted = maxi(_crowd.wanted, _crowd.get_online().size())


func _on_remove() -> void:
	if not is_instance_valid(_crowd):
		return
	var online: Array[Bot] = _crowd.get_online()
	if online.is_empty():
		return
	_crowd.wanted = online.size() - 1
	_crowd.remove_bot(online[-1])


func _on_kick(index: int) -> void:
	if not is_instance_valid(_crowd):
		return
	var online: Array[Bot] = _crowd.get_online()
	if index < online.size():
		_crowd.kick_bot(online[index])


func _on_order(what: StringName) -> void:
	if not is_instance_valid(_crowd) or not _crowd.is_open:
		return
	match what:
		&"drop":
			_crowd.drop_everybody()
		&"jump":
			_crowd.jump_everybody()
		_:
			_crowd.give_order(what)
			_play(&"pop", -3.0, 1.0)

#endregion
