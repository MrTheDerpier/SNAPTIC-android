extends Control
## Slide up for more light.

signal picked(glow: float)

const FONT_SIZE: int = 12
const EMPTY: Color = Color(0.13, 0.13, 0.22)

var _glow: float = 0.0
var _color: Color = Color.WHITE
var _held: bool = false


func _ready() -> void :
	mouse_default_cursor_shape = CURSOR_VSIZE


func show_glow(glow: float, color: Color) -> void :
	if glow == _glow and color == _color:
		return
	_glow = glow
	_color = color
	queue_redraw()


func _gui_input(event: InputEvent) -> void :
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_held = event.pressed
		if _held:
			_pick(event.position)
		accept_event()
	elif event is InputEventMouseMotion and _held:
		_pick(event.position)
		accept_event()


func _notification(what: int) -> void :
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_held = false


func _pick(at: Vector2) -> void :
	if at.x < -4000.0:
		return
	# A little room at both ends makes off and full easy to hit.
	_glow = clampf(remap(at.y, size.y - 12.0, 12.0, 0.0, 1.0), 0.0, 1.0)
	queue_redraw()
	picked.emit(_glow)


func _draw() -> void :
	var whole: = Rect2(Vector2.ZERO, size)
	draw_rect(whole, EMPTY)
	var top: float = lerpf(size.y - 3.0, 3.0, _glow)
	draw_rect(Rect2(0.0, top, size.x, size.y - top), _color.lerp(Color.WHITE, _glow * 0.35))
	draw_rect(whole, Color(0.0, 0.0, 0.0, 0.45), false, 1.0)
	draw_rect(Rect2(0.0, top - 3.0, size.x, 6.0), Color(0.0, 0.0, 0.0, 0.6))
	draw_rect(Rect2(1.0, top - 2.0, size.x - 2.0, 4.0), Color.WHITE)
	var font: Font = get_theme_default_font()
	var at: = Vector2(0.0, size.y * 0.5 + 4.0)
	draw_string_outline(font, at, "Glow", HORIZONTAL_ALIGNMENT_CENTER, size.x, FONT_SIZE, 5, Color(0.0, 0.0, 0.0, 0.75))
	draw_string(font, at, "Glow", HORIZONTAL_ALIGNMENT_CENTER, size.x, FONT_SIZE, Color.WHITE)
