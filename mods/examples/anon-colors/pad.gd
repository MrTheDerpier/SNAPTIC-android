extends Control
## Every hue from left to right, from white through the full color to black from top to bottom. One finger
## does it all, and may slide past the edge.

signal picked(color: Color)

const RING: float = 9.0
## The color is also shown above the finger, which hides what is under it.
const LOUPE: float = 17.0
const LOUPE_LIFT: float = 48.0

static var _hues: GradientTexture2D
static var _tones: GradientTexture2D

var _spot: Vector2 = Vector2(0.0, 0.0)
var _color: Color = Color.WHITE
var _dimmed: bool = false
var _held: bool = false


func _ready() -> void :
	mouse_default_cursor_shape = CURSOR_CROSS
	if _hues:
		return
	var hues: = Gradient.new()
	hues.offsets = PackedFloat32Array([0.0, 1.0 / 6.0, 2.0 / 6.0, 0.5, 4.0 / 6.0, 5.0 / 6.0, 1.0])
	hues.colors = PackedColorArray([Color.RED, Color.YELLOW, Color.GREEN, Color.CYAN, Color.BLUE, Color.MAGENTA, Color.RED])
	_hues = _make_texture(hues, Vector2(1.0, 0.0), 256, 4)
	var tones: = Gradient.new()
	tones.offsets = PackedFloat32Array([0.0, 0.5, 0.501, 1.0])
	tones.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0), Color(0, 0, 0, 0), Color.BLACK])
	_tones = _make_texture(tones, Vector2(0.0, 1.0), 4, 256)


## Doesn't move the ring for a color it just picked itself, because white and black have no hue.
func show_color(color: Color, dimmed: bool) -> void :
	if color == _color and dimmed == _dimmed:
		return
	if color != _color and not _held:
		_spot = Vector2(color.h if color.s > 0.0 else _spot.x, clampf(0.5 * color.s + 0.5 * (1.0 - color.v), 0.0, 1.0))
	_color = color
	_dimmed = dimmed
	queue_redraw()


static func color_of(spot: Vector2) -> Color:
	return Color.from_hsv(minf(spot.x, 0.9999), minf(spot.y * 2.0, 1.0), minf(2.0 - spot.y * 2.0, 1.0))


func _gui_input(event: InputEvent) -> void :
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_held = event.pressed
		z_index = int(_held)
		if _held:
			_pick(event.position)
		queue_redraw()
		accept_event()
	elif event is InputEventMouseMotion and _held:
		_pick(event.position)
		accept_event()


func _notification(what: int) -> void :
	if what == NOTIFICATION_VISIBILITY_CHANGED and _held:
		_held = false
		z_index = 0


func _pick(at: Vector2) -> void :
	# After a cancelled touch the pointer jumps far away.
	if at.x < -4000.0:
		return
	_spot = (at / size.max(Vector2.ONE)).clamp(Vector2.ZERO, Vector2.ONE)
	_color = color_of(_spot)
	_dimmed = false
	queue_redraw()
	picked.emit(_color)


func _draw() -> void :
	var whole: = Rect2(Vector2.ZERO, size)
	draw_texture_rect(_hues, whole, false)
	draw_texture_rect(_tones, whole, false)
	draw_rect(whole, Color(0.0, 0.0, 0.0, 0.45), false, 1.0)
	if _dimmed:
		return
	var at: Vector2 = (_spot * size).clamp(Vector2.ONE * RING, (size - Vector2.ONE * RING).max(Vector2.ONE * RING))
	_draw_dot(at, RING)
	if _held:
		_draw_dot(at - Vector2(0.0, LOUPE_LIFT), LOUPE)


func _draw_dot(at: Vector2, radius: float) -> void :
	draw_circle(at, radius + 1.0, Color(0.0, 0.0, 0.0, 0.6), true, -1.0, true)
	draw_circle(at, radius, Color.WHITE, true, -1.0, true)
	draw_circle(at, radius - 2.5, _color, true, -1.0, true)


static func _make_texture(gradient: Gradient, to: Vector2, width: int, height: int) -> GradientTexture2D:
	var made: = GradientTexture2D.new()
	made.gradient = gradient
	made.fill_from = Vector2.ZERO
	made.fill_to = to
	made.width = width
	made.height = height
	return made
