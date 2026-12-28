extends Node
## Autoload. Turns raw multi-touch into everything the game already understands:
## an analog stick, action buttons, camera drags, and a virtual pointer for windows and menus.
##
## Each finger gets one role when it lands and keeps it until it lifts, so running, turning the
## camera and jumping all work at once.

signal active_changed(is_active: bool)

enum Role{
	NONE, 
	STICK, 
	LOOK, 
	BUTTON, 
	POINTER, 
	SCROLL, 
	CUTSCENE, 
}

const STICK_DEADZONE: float = 0.12
const TAP_MAX_MSEC: int = 250
const DOUBLE_TAP_MSEC: int = 380
## Camera turn for a swipe as long as the screen is high, at sensitivity 1.0.
const LOOK_RADIANS_PER_HEIGHT: float = 3.5
## Design units, of which the screen is 1080 high.
const FINGER_SLOP: float = 120.0
const FLYING_BLOCKED_STATES: Array[StringName] = [&"Respawning", &"Cooked", &"BeingDragged", &"Dialogue", &"Locked"]
const PINCH_STEP: float = 0.07
const SCROLL_FRICTION: float = 5.0
const JOY_WAKE: float = 0.6
const WORLD_VIEWPORT: NodePath = ^"SubViewport"

## True while the player is using fingers. A gamepad, mouse or keyboard switches it off and hides
## the overlay; touching the screen brings it back.
var active: bool = OS.has_feature("mobile"):
	set(value):
		if active == value:
			return
		active = value
		if not active:
			release_everything()
		active_changed.emit(active)

## Stick deflection, already through its dead zone. x right, y towards the camera.
var move_vector: Vector2 = Vector2.ZERO

var stick_center: Vector2 = Vector2.ZERO
var stick_knob: Vector2 = Vector2.ZERO
var stick_held: bool = false


class Finger:
	var role: Role = Role.NONE
	var start: Vector2
	var position: Vector2
	var start_msec: int
	var travelled: float = 0.0
	## Actions this finger is holding. Sliding from one button onto the next holds both.
	var actions: Array[StringName] = []


var _fingers: Dictionary[int, Finger] = {}
var _held: Dictionary[StringName, int] = {}
var _overlay: TouchOverlay
var _mod_icons: Dictionary[StringName, Texture2D] = {}
var _mod_right: Array[StringName] = []
var _last_tap_msec: int = -DOUBLE_TAP_MSEC
var _last_tap_at: Vector2 = Vector2.INF
var _pinch_distance: float = -1.0
var _scroll_target: Control
var _scroll_velocity: float = 0.0
var _scroll_remainder: float = 0.0
var _gameplay_was_on: bool = false
var _keyboard_shift: float = 0.0


func _ready() -> void :
	process_mode = PROCESS_MODE_ALWAYS
	if not MobilePlatform.is_mobile():
		set_process(false)
		set_process_input(false)
		return
	var layer: = CanvasLayer.new()
	layer.layer = 90
	add_child(layer)
	_overlay = TouchOverlay.new()
	layer.add_child(_overlay)


func _notification(what: int) -> void :
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			_on_back()
		NOTIFICATION_APPLICATION_PAUSED:
			release_everything()
			_pause_for_background()
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			release_everything()



func is_held(action: StringName) -> bool:
	return _held.get(action, 0) > 0


## Whether the player currently has a character to steer, so stick and buttons make sense.
func is_gameplay_on() -> bool:
	if not active or Cursor.get_mode() == Cursor.Mode.MENU or LevelLoader.is_loading:
		return false
	if is_instance_valid(CutscenePlayer.instance) and CutscenePlayer.instance.is_covering_screen():
		return false
	return is_instance_valid(Global.get_player()) and not get_tree().paused


func add_mod_button(action: StringName, icon: Texture2D) -> void :
	_mod_icons[action] = icon
	if _overlay:
		_overlay.set_mod_buttons(_mod_icons, _mod_right)


func put_mod_button_right(action: StringName, on_right: bool) -> void :
	_mod_right.erase(action)
	if on_right:
		_mod_right.append(action)
	if _overlay:
		_overlay.set_mod_buttons(_mod_icons, _mod_right)


func remove_mod_button(action: StringName) -> void :
	_mod_icons.erase(action)
	_mod_right.erase(action)
	_held.erase(action)
	if _overlay:
		_overlay.set_mod_buttons(_mod_icons, _mod_right)


func release_everything() -> void :
	for index: int in _fingers.keys():
		_lift(index, true)
	for action: StringName in _held.keys():
		if _held[action] > 0:
			_held[action] = 0
			_send_action(action, false)
	_drop_stick()
	_pinch_distance = -1.0
	_scroll_velocity = 0.0



func _input(event: InputEvent) -> void :
	if event is InputEventScreenTouch:
		_on_touch(event as InputEventScreenTouch)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		_on_drag(event as InputEventScreenDrag)
		get_viewport().set_input_as_handled()
	elif active and event.device != InputEvent.DEVICE_ID_EMULATION and _is_other_device(event):
		active = false


func _process(delta: float) -> void :
	var gameplay: bool = is_gameplay_on()
	if gameplay != _gameplay_was_on:
		_gameplay_was_on = gameplay
		if not gameplay:
			_release_gameplay()
	_coast_scroll(delta)
	_follow_keyboard(delta)


func _is_other_device(event: InputEvent) -> bool:
	if event is InputEventJoypadButton:
		return event.is_pressed()
	if event is InputEventJoypadMotion:
		return absf((event as InputEventJoypadMotion).axis_value) > JOY_WAKE
	if event is InputEventMouseButton:
		return event.is_pressed()
	if event is InputEventMouseMotion:
		return (event as InputEventMouseMotion).relative.length() > 2.0
	if event is InputEventKey and event.is_pressed():
		# The on-screen keyboard and the volume keys send key events too.
		if GameInput.is_typing() or DisplayServer.virtual_keyboard_get_height() > 0:
			return false
		for action: StringName in GameInput.GAMEPLAY_ACTIONS:
			if event.is_action(action):
				return true
	return false



func _on_touch(event: InputEventScreenTouch) -> void :
	if not event.pressed:
		if _fingers.has(event.index):
			_fingers[event.index].position = event.position
		_lift(event.index, event.canceled)
		return
	active = true
	if _fingers.has(event.index):
		_lift(event.index, true)
	var finger: = Finger.new()
	finger.start = event.position
	finger.position = event.position
	finger.start_msec = Time.get_ticks_msec()
	_fingers[event.index] = finger
	_assign_role(finger)


func _on_drag(event: InputEventScreenDrag) -> void :
	var finger: Finger = _fingers.get(event.index)
	if not finger:
		return
	finger.position = event.position
	finger.travelled += event.relative.length()
	match finger.role:
		Role.STICK:
			_steer(finger.position)
		Role.LOOK:
			_look(event.relative)
		Role.BUTTON:
			_slide_buttons(finger)
		Role.POINTER:
			if _try_start_scroll(finger):
				return
			Cursor.touch_move(finger.position, event.relative, event.velocity)
		Role.SCROLL:
			_scroll_by(event.relative.y)
			_scroll_velocity = event.velocity.y


func _assign_role(finger: Finger) -> void :
	var at: Vector2 = finger.position
	_scroll_velocity = 0.0

	if is_instance_valid(CutscenePlayer.instance) and CutscenePlayer.instance.is_covering_screen():
		finger.role = Role.CUTSCENE
		_hold(finger, &"ui_accept")
		return

	if Cursor.get_mode() == Cursor.Mode.MENU or LevelLoader.is_loading or not is_gameplay_on():
		_begin_pointer(finger)
		return

	var action: StringName = _overlay.button_at(at)
	if not action.is_empty():
		finger.role = Role.BUTTON
		_press_button(finger, action)
		return

	if not stick_held and _overlay.is_stick_available() and at.distance_to(_overlay.stick_rest) < _overlay.stick_radius:
		_begin_stick(finger)
		return

	if _is_debug_button_at(at):
		_begin_pointer(finger)
		return

	if _is_window_at(at):
		if not Cursor.is_pointer_mode():
			Cursor.enter_pointer_mode()
		_begin_pointer(finger)
		return
	_stop_typing()

	if Cursor.is_pointer_mode() and (_is_ui_at(at) or _is_pickable_at(at)):
		_begin_pointer(finger)
		return

	if not stick_held and _overlay.is_stick_available() and _overlay.stick_zone.has_point(at):
		_begin_stick(finger)
		return
	finger.role = Role.LOOK
	_pinch_distance = -1.0
	_scroll_remainder = 0.0


func _lift(index: int, cancelled: bool) -> void :
	var finger: Finger = _fingers.get(index)
	if not finger:
		return
	_fingers.erase(index)
	match finger.role:
		Role.STICK:
			_drop_stick()
		Role.POINTER:
			if cancelled:
				Cursor.touch_cancel()
			else:
				Cursor.touch_release()
		Role.LOOK:
			_pinch_distance = -1.0
			if not cancelled and Cursor.get_mode() == Cursor.Mode.FREE_POINTER and _was_tap(finger):
				# Same as clicking empty space with a mouse: put the desktop away.
				Cursor.enter_camera_mode()
	for action: StringName in finger.actions:
		_let_go(action)
	finger.actions.clear()


func _release_gameplay() -> void :
	for index: int in _fingers.keys():
		if _fingers[index].role in [Role.STICK, Role.LOOK, Role.BUTTON]:
			_lift(index, true)
	_drop_stick()


func _was_tap(finger: Finger) -> bool:
	return Time.get_ticks_msec() - finger.start_msec <= TAP_MAX_MSEC and finger.travelled < _overlay.unit * 24.0



func _begin_stick(finger: Finger) -> void :
	finger.role = Role.STICK
	stick_held = true
	# Appear under the thumb, but stay fully on screen.
	stick_center = _overlay.clamp_stick(finger.position)
	_steer(finger.position)


func _steer(at: Vector2) -> void :
	var radius: float = _overlay.stick_radius
	var offset: Vector2 = at - stick_center
	if offset.length() > radius * 1.35:
		# Trail behind a thumb that wandered off, so reversing direction stays instant.
		stick_center = _overlay.clamp_stick(at - offset.normalized() * radius * 1.35)
		offset = at - stick_center
	var deflection: Vector2 = (offset / radius).limit_length(1.0)
	stick_knob = deflection
	var strength: float = deflection.length()
	if strength <= STICK_DEADZONE:
		move_vector = Vector2.ZERO
	else:
		move_vector = deflection.normalized() * ((strength - STICK_DEADZONE) / (1.0 - STICK_DEADZONE))


func _drop_stick() -> void :
	stick_held = false
	stick_knob = Vector2.ZERO
	move_vector = Vector2.ZERO



func _look(relative: Vector2) -> void :
	var height: float = maxf(_overlay.size.y, 1.0)
	var lookers: Array[Finger] = []
	for finger: Finger in _fingers.values():
		if finger.role == Role.LOOK:
			lookers.append(finger)

	if lookers.size() >= 2:
		var distance: float = lookers[0].position.distance_to(lookers[1].position) / height
		if _pinch_distance < 0.0:
			_pinch_distance = distance
		while absf(distance - _pinch_distance) >= PINCH_STEP:
			var grow: bool = distance > _pinch_distance
			_pinch_distance += PINCH_STEP if grow else -PINCH_STEP
			_tick_action(&"zoom_in" if grow else &"zoom_out")
		return

	if is_instance_valid(MouseDragComponent.active):
		# One finger holds an object: the other pushes it away or pulls it closer.
		_scroll_remainder += relative.y / height
		while absf(_scroll_remainder) >= PINCH_STEP:
			var closer: bool = _scroll_remainder > 0.0
			_scroll_remainder -= PINCH_STEP if closer else -PINCH_STEP
			_tick_action(&"zoom_out" if closer else &"zoom_in")
		return

	LookInput.add_touch_look(relative / height * LOOK_RADIANS_PER_HEIGHT)



func is_flying() -> bool:
	var player: Player = Global.get_player()
	return is_instance_valid(player) and player.is_node_ready()\
	and player.movement_state_machine.current_state is PlayerNoclipState


## The game's own noclip, but it can't cut a respawn or a drag short, and always ends in the air
## instead of in whatever the player was doing before, like clinging to a wall that is far away now.
func _toggle_flying() -> void :
	var player: Player = Global.get_player()
	if not is_instance_valid(player) or not player.is_node_ready():
		return
	var state: PlayerState = player.movement_state_machine.current_state
	if not state or state.name in FLYING_BLOCKED_STATES:
		return
	if DebugMenu.toggle_noclip():
		var noclip: PlayerNoclipState = player.movement_state_machine.current_state
		match player.player_mode:
			Player.PlayerModes.MARBLE:
				noclip._prev_state_name = "MarbleAerial"
			Player.PlayerModes.RAGDOLL:
				noclip._prev_state_name = "Ragdoll"
			_:
				noclip._prev_state_name = "Aerial"


func _press_button(finger: Finger, action: StringName) -> void :
	if action in finger.actions:
		return
	if Settings.haptics_enabled:
		Input.vibrate_handheld(12)
	if action == &"pointer_toggle":
		Cursor.toggle_pointer_mode()
		return
	if action == &"dev_activate_noclip":
		_toggle_flying()
		return
	if action == &"dev_focus_terminal":
		var menu: = get_tree().get_first_node_in_group(&"debug_menu") as DebugMenu
		if menu and not menu.dev_mode:
			menu.dev_mode = true
	_hold(finger, action)


## Marble plus jump is a long jump. One thumb can do it by rolling from one button to the other.
func _slide_buttons(finger: Finger) -> void :
	# Flying up and down at once would go nowhere.
	if finger.actions.is_empty() or is_flying():
		return
	var action: StringName = _overlay.button_at(finger.position)
	if action in [&"jump", &"do_marble"] and finger.actions[0] in [&"jump", &"do_marble"]:
		_press_button(finger, action)


func _hold(finger: Finger, action: StringName) -> void :
	finger.actions.append(action)
	_held[action] = _held.get(action, 0) + 1
	if _held[action] == 1:
		_send_action(action, true)


func _let_go(action: StringName) -> void :
	if _held.get(action, 0) <= 0:
		return
	_held[action] -= 1
	if _held[action] == 0:
		_send_action(action, false)


func _send_action(action: StringName, pressed: bool) -> void :
	var event: = InputEventAction.new()
	event.action = action
	event.pressed = pressed
	event.strength = 1.0 if pressed else 0.0
	Input.parse_input_event(event)


func _tick_action(action: StringName) -> void :
	_send_action(action, true)
	_send_action(action, false)



func _begin_pointer(finger: Finger) -> void :
	for other: Finger in _fingers.values():
		if other != finger and other.role in [Role.POINTER, Role.SCROLL]:
			finger.role = Role.NONE
			return
	finger.role = Role.POINTER
	var now: int = Time.get_ticks_msec()
	var near: bool = finger.position.distance_to(_last_tap_at) < _overlay.unit * 60.0
	var double_tap: bool = near and now - _last_tap_msec <= DOUBLE_TAP_MSEC
	_last_tap_msec = -DOUBLE_TAP_MSEC if double_tap else now
	_last_tap_at = finger.position
	Cursor.touch_press(finger.position, double_tap)


func _is_window_at(at: Vector2) -> bool:
	var ui: = Global.get_ui_world() as SubViewport
	if not ui:
		return false
	var point: Vector2 = Cursor.point_in(ui, at)
	if is_instance_valid(WindowsScreen.instance) and WindowsScreen.instance.is_visible_in_tree()\
	and WindowsScreen.instance.has_window_at(point):
		return true
	var terminal: DevTerminalWindow = DebugMenu.get_terminal_window()
	return terminal != null and terminal.is_visible_in_tree() and terminal.get_global_rect().has_point(point)


func _is_debug_button_at(at: Vector2) -> bool:
	var menu: = get_tree().get_first_node_in_group(&"debug_menu") as DebugMenu
	if not menu or not menu.dev_mode:
		return false
	var button: = menu.get_node_or_null(^"VisibilityButton") as Control
	return button != null and button.get_global_rect().has_point(at)


func _is_ui_at(at: Vector2) -> bool:
	var ui: Node = Global.get_ui_world()
	var container: = ui.get_parent() as UIViewportContainer if ui else null
	if not container:
		return false
	return container._has_point(container.get_global_transform().affine_inverse() * at)


func _is_pickable_at(at: Vector2) -> bool:
	var container: WorldViewportContainer = Global.get_world_viewport_container()
	if not container:
		return false
	var world: = container.get_node_or_null(WORLD_VIEWPORT) as SubViewport
	var camera: Camera3D = world.get_camera_3d() if world else null
	var picker: = world.get_node_or_null(^"PointerPicker") as PointerPicker if world else null
	if not camera or not picker:
		return false
	var space: PhysicsDirectSpaceState3D = camera.get_world_3d().direct_space_state
	return not picker.pick(space, camera, Cursor.point_in(world, at)).is_empty()


## How far a fingertip may miss something small, in the pixels of a view as high as the screen.
func finger_slop_in(view: Viewport) -> float:
	if not active or not _overlay or _overlay.size.y < 1.0:
		return 0.0
	return FINGER_SLOP * _overlay.unit * view.get_visible_rect().size.y / _overlay.size.y


func _stop_typing() -> void :
	var focus_owner: Control = Cursor.get_focus_owner()
	if focus_owner is LineEdit or focus_owner is TextEdit:
		focus_owner.release_focus()
		DisplayServer.virtual_keyboard_hide()



## Dragging a list should scroll it, not press whatever button the thumb landed on.
func _try_start_scroll(finger: Finger) -> bool:
	var moved: Vector2 = finger.position - finger.start
	if absf(moved.y) < _overlay.unit * 26.0 or absf(moved.y) < absf(moved.x) * 1.2:
		return false
	if ResizeableControl.is_dragging() or is_instance_valid(MouseDragComponent.active):
		return false
	var target: Control = _scrollable_under_pointer()
	if not target:
		return false
	Cursor.touch_cancel()
	finger.role = Role.SCROLL
	_scroll_target = target
	_scroll_remainder = 0.0
	_scroll_by(moved.y)
	return true


func _scrollable_under_pointer() -> Control:
	var control: Control = null
	var viewport: Viewport = get_viewport()
	while viewport:
		var hovered: Control = viewport.gui_get_hovered_control()
		if not hovered:
			break
		control = hovered
		viewport = null
		if hovered is SubViewportContainer:
			for child: Node in hovered.get_children():
				if child is SubViewport:
					viewport = child
	var node: Node = control
	while node is Control:
		if node is Range or node is ResizeHandle or node is LineEdit:
			return null
		if _scroll_bar_of(node as Control):
			return node as Control
		node = node.get_parent()
	return null


func _scroll_bar_of(control: Control) -> VScrollBar:
	var bar: VScrollBar = null
	if control is ScrollContainer:
		bar = (control as ScrollContainer).get_v_scroll_bar()
	elif control is RichTextLabel and (control as RichTextLabel).scroll_active:
		bar = (control as RichTextLabel).get_v_scroll_bar()
	elif control is TextEdit:
		bar = (control as TextEdit).get_v_scroll_bar()
	elif control is ItemList:
		bar = (control as ItemList).get_v_scroll_bar()
	return bar if bar and bar.max_value - bar.min_value > bar.page else null


func _scroll_by(window_pixels: float) -> void :
	if not is_instance_valid(_scroll_target) or not _scroll_target.is_inside_tree():
		return
	var bar: VScrollBar = _scroll_bar_of(_scroll_target)
	if not bar:
		return
	var viewport: Viewport = _scroll_target.get_viewport()
	var local: float = Cursor.point_in(viewport, Vector2(0.0, window_pixels)).y - Cursor.point_in(viewport, Vector2.ZERO).y
	if _scroll_target is TextEdit:
		# TextEdit scrolls in lines.
		local /= maxf((_scroll_target as TextEdit).get_line_height(), 1.0)
	_scroll_remainder -= local
	if absf(_scroll_remainder) < bar.step:
		return
	var step: float = _scroll_remainder
	if bar.step > 0.0:
		step = snappedf(_scroll_remainder, bar.step)
	bar.value += step
	_scroll_remainder -= step


func _coast_scroll(delta: float) -> void :
	if absf(_scroll_velocity) < 20.0:
		return
	for finger: Finger in _fingers.values():
		if finger.role == Role.SCROLL:
			return
	_scroll_by(_scroll_velocity * delta)
	_scroll_velocity *= exp(-SCROLL_FRICTION * delta)



## Slides the whole game up while the on-screen keyboard would cover the field being typed in.
func _follow_keyboard(delta: float) -> void :
	var wanted: float = 0.0
	var game: Node = Global.get_game()
	var frame: = game.get_node_or_null(^"AspectRatioContainer") as Control if game else null
	if not frame:
		return
	var keyboard: float = float(DisplayServer.virtual_keyboard_get_height())
	var field: Control = Cursor.get_focus_owner() if keyboard > 0.0 else null
	if field is LineEdit or field is TextEdit:
		var rect: Rect2 = field.get_global_rect()
		var viewport: Viewport = field.get_viewport()
		var top: float = Cursor.position_from(viewport, rect.position).y + _keyboard_shift
		var bottom: float = Cursor.position_from(viewport, rect.end).y + _keyboard_shift
		var margin: float = _overlay.unit * 40.0
		var room: float = _overlay.size.y - keyboard - margin
		wanted = clampf(bottom - room, 0.0, maxf(top - margin, 0.0))
	if is_equal_approx(wanted, _keyboard_shift):
		return
	_keyboard_shift = Helpers.damp(_keyboard_shift, wanted, 14.0, delta)
	if absf(_keyboard_shift - wanted) < 0.5:
		_keyboard_shift = wanted
	frame.offset_top = -_keyboard_shift
	frame.offset_bottom = -_keyboard_shift



func _on_back() -> void :
	if is_instance_valid(CutscenePlayer.instance) and CutscenePlayer.instance.is_covering_screen():
		return
	if GameInput.is_typing():
		_stop_typing()
		return
	if is_instance_valid(SettingsMenu.instance) and SettingsMenu.instance.visible:
		SettingsMenu.instance.closed.emit()
		return
	if is_instance_valid(ModsMenu.instance) and ModsMenu.instance.visible:
		ModsMenu.instance.go_back()
		return
	_tick_action(&"pause")


func _pause_for_background() -> void :
	var menu: PauseMenu = PauseMenu.instance
	if is_instance_valid(menu) and menu.can_pause() and is_gameplay_on():
		menu.pause()
