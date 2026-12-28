extends Control
## The strip with pens at the top of the screen. It only draws and knows what is where: main.gd decides.

const FRAME: Texture2D = preload("res://features/windows/window_ui/panels/window_border_outer.png")
const KNOB: Texture2D = preload("res://mobile/buttons/knob.png")
const KNOB_HELD: Texture2D = preload("res://mobile/buttons/knob_pressed.png")
const TOOLS: Array[StringName] = [&"cursor", &"crayon", &"rubber", &"rocket", &"brick", &"paper", &"undo", &"clear"]
## Tools with some space before them.
const GROUPS: Array[StringName] = [&"crayon", &"paper", &"undo"]
const DARK: Color = Color("2b285c")
## In the units of the touch buttons, of which the screen is 1080 high.
const SLOT: float = 108.0
const GAP: float = 10.0
const GROUP_GAP: float = 30.0
const PADDING: float = 16.0
const INK_HEIGHT: float = 20.0
const HINT_SECONDS: float = 3.5

var icons: Dictionary[StringName, Texture2D] = {}
var selected: StringName = &"crayon"
var paper: StringName = &"auto"
var held: StringName = &""
var ink: float = 1.0
var ink_color: Color = Color.WHITE
var endless: bool = false
var can_undo: bool = false

var _unit: float = 1.0
var _panel: Rect2
var _slots: Dictionary[StringName, Rect2] = {}
var _hint: String = ""
var _hint_left: float = 0.0
var _font: Font
var _drawn: Array = []
var _style: StyleBoxTexture


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	texture_filter = TEXTURE_FILTER_NEAREST
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_font = Mods.MENU_THEME.get_font(&"font", &"Button")
	if not _font:
		_font = ThemeDB.fallback_font
	_style = StyleBoxTexture.new()
	_style.texture = FRAME
	_style.set_texture_margin_all(12.0)


## [param room] is where the strip may go, left and right of it are other buttons.
func arrange(unit: float, room: Rect2, below: float) -> void:
	var wide: float = SLOT * TOOLS.size() + GAP * (TOOLS.size() - 1) + (GROUP_GAP - GAP) * GROUPS.size() + PADDING * 2.0
	var high: float = SLOT + INK_HEIGHT + GAP + PADDING * 2.0
	var top: float = room.position.y
	if room.size.x < wide * unit * 0.8:
		# No room between the buttons, so go under them.
		top = below
		room = Rect2(size.x * 0.03, top, size.x * 0.94, room.size.y)
	_unit = minf(unit, room.size.x / wide)
	var panel := Vector2(wide, high) * _unit
	var left: float = clampf((size.x - panel.x) * 0.5, room.position.x, maxf(room.end.x - panel.x, room.position.x))
	_panel = Rect2(Vector2(left, top).round(), panel.round())
	_slots.clear()
	var x: float = PADDING
	for tool: StringName in TOOLS:
		if tool in GROUPS:
			x += GROUP_GAP - GAP
		_slots[tool] = Rect2(_panel.position + Vector2(x, PADDING) * _unit, Vector2.ONE * SLOT * _unit)
		x += SLOT + GAP
	queue_redraw()


## The tool under a finger, "strip" between them, or nothing next to it.
func tool_at(at: Vector2) -> StringName:
	if not visible or not _panel.grow(8.0 * _unit).has_point(at):
		return &""
	for tool: StringName in _slots:
		if _slots[tool].grow_individual(GAP * 0.5 * _unit, 20.0 * _unit, GAP * 0.5 * _unit, 40.0 * _unit).has_point(at):
			return tool
	return &"strip"


func slot_center(tool: StringName) -> Vector2:
	return _slots[tool].get_center() if _slots.has(tool) else Vector2.ZERO


func hint(text: String) -> void:
	_hint = text
	_hint_left = HINT_SECONDS


func tick(seconds: float) -> void:
	_hint_left = maxf(_hint_left - seconds, 0.0)
	var look: Array = [selected, paper, held, roundi(ink * 200.0), endless, can_undo, _hint, ceilf(minf(_hint_left, 0.5) * 16.0), Settings.touch_opacity]
	if look != _drawn:
		_drawn = look
		queue_redraw()


func _draw() -> void:
	if _slots.is_empty():
		return
	var solid: float = clampf(Settings.touch_opacity * (1.6 - 0.6 * Settings.touch_opacity) + 0.1, 0.0, 1.0)
	var pixel: float = maxf(roundf(3.0 * _unit), 1.0)
	draw_set_transform(_panel.position, 0.0, Vector2.ONE * pixel)
	_style.modulate_color = Color(1.0, 1.0, 1.0, solid)
	draw_style_box(_style, Rect2(Vector2.ZERO, (_panel.size / pixel).round()))
	draw_set_transform(Vector2.ZERO)

	for tool: StringName in _slots:
		var slot: Rect2 = _slots[tool]
		var pressed: bool = tool == selected or tool == held
		if tool == selected:
			draw_circle(slot.get_center(), slot.size.x * 0.56, Color(1.0, 1.0, 1.0, maxf(solid, 0.9)))
		var faded: bool = tool in [&"undo", &"clear"] and not can_undo
		var alpha: float = 1.0 if tool == selected else solid * (0.45 if faded else 1.0)
		draw_texture_rect(KNOB_HELD if pressed else KNOB, Rect2(slot.position.round(), slot.size.round()), false, Color(1.0, 1.0, 1.0, alpha))
		var icon: Texture2D = icons.get(paper if tool == &"paper" else tool)
		if icon:
			var side: float = maxf(roundf(slot.size.x * 0.62 / icon.get_width()), 1.0) * icon.get_width()
			draw_texture_rect(icon, Rect2((slot.get_center() - Vector2.ONE * side * 0.5).round(), Vector2.ONE * side), false, Color(1.0, 1.0, 1.0, alpha))

	var bar := Rect2(_panel.position + Vector2(PADDING * 1.5, PADDING + SLOT + GAP) * _unit, Vector2(_panel.size.x - PADDING * 3.0 * _unit, INK_HEIGHT * _unit))
	draw_rect(bar, Color(DARK, solid))
	var inner: Rect2 = bar.grow(-maxf(roundf(4.0 * _unit), 1.0))
	var full: float = 1.0 if endless else clampf(ink, 0.0, 1.0)
	draw_rect(Rect2(inner.position, Vector2(inner.size.x * full, inner.size.y)), Color(ink_color, solid))

	if _hint_left > 0.0:
		var alpha: float = clampf(_hint_left * 2.0, 0.0, 1.0)
		var font_size: int = maxi(int(38.0 * _unit), 11)
		var text: Vector2 = _font.get_string_size(_hint, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var place := Vector2(clampf(_panel.get_center().x - text.x * 0.5, 8.0, maxf(size.x - text.x - 8.0, 8.0)), _panel.end.y + 18.0 * _unit + _font.get_ascent(font_size)).round()
		var back := Rect2(place - Vector2(20.0 * _unit, _font.get_ascent(font_size) + 6.0 * _unit), text + Vector2(40.0, 12.0) * _unit)
		draw_rect(back, Color(DARK, alpha * 0.85))
		draw_string(_font, place, _hint, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(1.0, 1.0, 1.0, alpha))
