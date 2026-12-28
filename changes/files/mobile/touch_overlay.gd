class_name TouchOverlay
extends Control
## Draws the stick and buttons and knows where they are. All decisions live in TouchControls.

const DESIGN_HEIGHT: float = 1080.0
## Physical height a tablet is treated as, so buttons stay in thumb reach on big screens.
const MAX_REACH_INCHES: float = 3.4
## Pixel art in the style of the game's window buttons, made by snaptic_android_tools/make_buttons.py.
const BUTTON_FOLDER: String = "res://mobile/buttons/"
const STICK_BASE: Texture2D = preload("res://mobile/buttons/stick_base.png")
const UP: Texture2D = preload("res://mobile/buttons/up.png")
const UP_HELD: Texture2D = preload("res://mobile/buttons/up_pressed.png")
const DOWN: Texture2D = preload("res://mobile/buttons/down.png")
const DOWN_HELD: Texture2D = preload("res://mobile/buttons/down_pressed.png")
const KNOB: Texture2D = preload("res://mobile/buttons/knob.png")
const KNOB_HELD: Texture2D = preload("res://mobile/buttons/knob_pressed.png")
const HIT_SLOP: float = 1.18
## Where the buttons of mods can go on the right, clear of the game's own, also when "interact" shows up.
const MOD_SPOTS_RIGHT: Array[Vector2] = [Vector2(-600, -430), Vector2(-775, -335), Vector2(-645, -610)]
const FADE_SPEED: float = 8.0


class Pad:
	var action: StringName
	var button: Texture2D
	var button_pressed: Texture2D
	## Offset from its corner, and radius, in design units.
	var offset: Vector2
	var radius: float
	var corner: Vector2
	var center: Vector2
	var reach: float
	var shown: float = 0.0
	var wanted: bool = true
	## Drawn on top. Only the buttons of mods have one, the others have it in their picture.
	var icon: Texture2D
	var is_mod: bool = false

	func _init(p_action: StringName, p_icon: String, p_corner: Vector2, p_offset: Vector2, p_radius: float) -> void :
		action = p_action
		button = load(BUTTON_FOLDER + p_icon + ".png")
		button_pressed = load(BUTTON_FOLDER + p_icon + "_pressed.png")
		corner = p_corner
		offset = p_offset
		radius = p_radius


## Window pixels per design unit.
var unit: float = 1.0
var stick_rest: Vector2
var stick_radius: float
var stick_zone: Rect2

var _pads: Array[Pad] = []
var _safe: Rect2
var _shown: float = 0.0
var _stick_shown: float = 1.0
var _desktop_covering: bool = false
var _flying: bool = false
var _hint_font: Font
var _was_covering: bool = false
var _hint_left: float = 0.0
## Everything the last drawing depended on.
var _drawn: Array = []


func _ready() -> void :
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hint_font = ThemeDB.get_project_theme().default_font if ThemeDB.get_project_theme() else null
	if not _hint_font:
		_hint_font = ThemeDB.fallback_font
	_pads = [
		Pad.new(&"jump", "jump", Vector2(1, 1), Vector2(-190, -220), 124.0), 
		Pad.new(&"do_marble", "marble", Vector2(1, 1), Vector2(-450, -165), 108.0), 
		Pad.new(&"interact", "interact", Vector2(1, 1), Vector2(-420, -410), 92.0), 
		Pad.new(&"orient_camera", "camera", Vector2(1, 1), Vector2(-140, -470), 68.0), 
		Pad.new(&"pause", "pause", Vector2(1, 0), Vector2(-90, 90), 60.0), 
		Pad.new(&"pointer_toggle", "windows", Vector2(1, 0), Vector2(-235, 90), 60.0), 
		Pad.new(&"toggle_dev_mode", "dev", Vector2(1, 0), Vector2(-380, 90), 52.0), 
		Pad.new(&"dev_focus_terminal", "terminal", Vector2(1, 0), Vector2(-505, 90), 52.0), 
		Pad.new(&"dev_activate_noclip", "noclip", Vector2(1, 0), Vector2(-630, 90), 52.0), 
	]
	resized.connect(_layout)
	Settings.changed.connect(_layout)
	_layout()


## A row of small buttons in the top left corner. Those in [param right] go next to the marble button, as long
## as there is room.
func set_mod_buttons(icons: Dictionary[StringName, Texture2D], right: Array[StringName] = []) -> void :
	_pads = _pads.filter(func(pad: Pad) -> bool: return not pad.is_mod)
	var in_row: int = 0
	var on_right: int = 0
	for action: StringName in icons:
		var pad: Pad
		if action in right and on_right < MOD_SPOTS_RIGHT.size():
			pad = Pad.new(action, "knob", Vector2.ONE, MOD_SPOTS_RIGHT[on_right], 72.0)
			on_right += 1
		else:
			pad = Pad.new(action, "knob", Vector2.ZERO, Vector2(100 + 140 * in_row, 150), 56.0)
			in_row += 1
		pad.is_mod = true
		pad.icon = icons[action]
		_pads.append(pad)
	_layout()


func button_at(at: Vector2) -> StringName:
	var best: StringName = &""
	var best_ratio: float = HIT_SLOP
	for pad: Pad in _pads:
		if not pad.wanted:
			continue
		var ratio: float = at.distance_to(pad.center) / pad.reach
		if ratio < best_ratio:
			best_ratio = ratio
			best = pad.action
	return best


func is_stick_available() -> bool:
	return not _desktop_covering


func clamp_stick(center: Vector2) -> Vector2:
	var inner: Rect2 = _safe.grow(-stick_radius)
	return center.clamp(inner.position, inner.end)


func _layout() -> void :
	if size.x < 1.0 or size.y < 1.0:
		return
	var reach: float = minf(size.x, size.y)
	var dpi: int = DisplayServer.screen_get_dpi()
	if dpi > 0:
		reach = minf(reach, MAX_REACH_INCHES * dpi)
	unit = reach / DESIGN_HEIGHT
	_safe = _safe_rect()

	var scale_up: float = Settings.touch_button_scale
	for pad: Pad in _pads:
		var anchor: Vector2 = _safe.position + _safe.size * pad.corner
		pad.center = anchor + pad.offset * unit * scale_up
		pad.reach = pad.radius * unit * scale_up
	stick_radius = 164.0 * unit * scale_up
	stick_rest = Vector2(_safe.position.x, _safe.end.y) + Vector2(265.0, -265.0) * unit * scale_up
	stick_zone = Rect2(0.0, size.y * 0.25, size.x * 0.42, size.y * 0.75)
	queue_redraw()


## Display cutouts, converted to this canvas. Falls back to everything when unknown.
func _safe_rect() -> Rect2:
	var whole: = Rect2(Vector2.ZERO, size)
	var safe: = Rect2(DisplayServer.get_display_safe_area())
	safe.position -= Vector2(DisplayServer.window_get_position())
	var usable: Rect2 = whole.intersection(safe)
	if usable.size.x < size.x * 0.5 or usable.size.y < size.y * 0.5:
		return whole
	return usable


func _process(delta: float) -> void :
	var gameplay: bool = TouchControls.is_gameplay_on()
	_shown = move_toward(_shown, 1.0 if gameplay else 0.0, FADE_SPEED * delta)
	_desktop_covering = _is_desktop_covering()
	_flying = TouchControls.is_flying()
	_stick_shown = move_toward(_stick_shown, 0.0 if _desktop_covering else 1.0, FADE_SPEED * delta)
	for pad: Pad in _pads:
		pad.wanted = _is_wanted(pad.action)
		pad.shown = move_toward(pad.shown, 1.0 if pad.wanted else 0.0, FADE_SPEED * delta)

	var covering: bool = TouchControls.active and is_instance_valid(CutscenePlayer.instance)\
	and CutscenePlayer.instance.is_covering_screen()
	if covering and not _was_covering:
		_hint_left = 4.0
	_was_covering = covering
	_hint_left = maxf(_hint_left - delta, 0.0) if covering else 0.0

	# Drawing the buttons costs more than every other thing this node does.
	var look: Array = [_flying, _hint_left, _shown, _stick_shown, Settings.touch_opacity, TouchControls.stick_held, 
		TouchControls.stick_center, TouchControls.stick_knob]
	for pad: Pad in _pads:
		look.append(pad.shown)
		look.append(_is_pressed(pad.action))
	if look != _drawn:
		_drawn = look
		queue_redraw()


func _is_pressed(action: StringName) -> bool:
	match action:
		&"pointer_toggle":
			return Cursor.is_pointer_mode()
		&"dev_activate_noclip":
			return _flying
	return TouchControls.is_held(action) or Mods.is_button(action, &"lit")


func _sprite_of(pad: Pad, pressed: bool) -> Texture2D:
	if _flying and pad.action == &"jump":
		return UP_HELD if pressed else UP
	if _flying and pad.action == &"do_marble":
		return DOWN_HELD if pressed else DOWN
	return pad.button_pressed if pressed else pad.button


## A maximized window owns the screen, so only the way out of it stays on top.
func _is_desktop_covering() -> bool:
	if not Cursor.is_pointer_mode() or not is_instance_valid(WindowsScreen.instance):
		return false
	var window: WindowControl = WindowsScreen.instance.active_window
	return is_instance_valid(window) and window.is_visible_in_tree() and window.is_maximized()


func _is_wanted(action: StringName) -> bool:
	if _desktop_covering and not action in [&"pause", &"pointer_toggle"]:
		return false
	match action:
		&"interact":
			return is_instance_valid(PlayerInteractor.current_target)
		&"toggle_dev_mode", &"dev_focus_terminal":
			return Settings.developer_tools
		&"dev_activate_noclip":
			# There has to be a way back down after the tools are switched off.
			return Settings.developer_tools or _flying
	return not String(action).begins_with("mod_") or Mods.is_button(action, &"shown")


func _draw() -> void :
	if _hint_left > 0.0:
		var font_size: int = int(34.0 * unit)
		var hint_alpha: float = minf(_hint_left, 1.0) * 0.7
		draw_string(_hint_font, Vector2(0.0, _safe.end.y - 40.0 * unit), "Touch and hold to skip", 
			HORIZONTAL_ALIGNMENT_CENTER, size.x, font_size, Color(1.0, 1.0, 1.0, hint_alpha))
	if _shown <= 0.0:
		return
	# Pixel art gets muddy when it is too see-through, so the middle of the setting is more solid.
	var opacity: float = Settings.touch_opacity * (1.6 - 0.6 * Settings.touch_opacity) * _shown

	var held: bool = TouchControls.stick_held
	var center: Vector2 = TouchControls.stick_center if held else stick_rest
	var stick_alpha: float = opacity * _stick_shown * (1.0 if held else 0.8)
	_draw_sprite(STICK_BASE, center, stick_radius, stick_alpha)
	_draw_sprite(KNOB_HELD if held else KNOB, center + TouchControls.stick_knob * stick_radius, stick_radius * 0.44, stick_alpha)

	for pad: Pad in _pads:
		if pad.shown <= 0.0:
			continue
		_draw_sprite(_sprite_of(pad, _is_pressed(pad.action)), pad.center, 
			pad.reach * lerpf(0.7, 1.0, pad.shown), opacity * pad.shown)
		if pad.icon:
			_draw_sprite(pad.icon, pad.center, pad.reach * lerpf(0.7, 1.0, pad.shown) * 0.56, opacity * pad.shown)


## Lands on whole pixels, or the sprites' own pixels would come out uneven.
func _draw_sprite(sprite: Texture2D, center: Vector2, radius: float, alpha: float) -> void :
	if alpha <= 0.0:
		return
	var side: float = roundf(radius * 2.0)
	draw_texture_rect(sprite, Rect2((center - Vector2.ONE * side * 0.5).round(), Vector2.ONE * side), false, 
		Color(1.0, 1.0, 1.0, alpha))
