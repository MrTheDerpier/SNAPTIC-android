extends Button
## A button that shows its color on a ball, shaded like Anon.

const FONT_SIZE: int = 14
const PRESSED_TEXT: Color = Color(0.22901133, 0.22791705, 0.36398047)

var ball: Texture2D
var title: String = ""
var colors: Array = []:
	set(value):
		if colors != value:
			colors = value
			queue_redraw()
var marked: bool = false:
	set(value):
		if marked != value:
			marked = value
			queue_redraw()


func _ready() -> void :
	Cursor.bind(self, Cursors.POINTING_HAND)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR


func _draw() -> void :
	if not ball or colors.is_empty():
		return
	var side: float = minf(size.y - 12.0, 25.0) if title else minf(size.x, size.y) - 6.0
	var step: float = side * 0.55
	var font: Font = get_theme_font(&"font")
	var text_width: float = font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x if title else 0.0
	var width: float = side + step * (colors.size() - 1) + (4.0 + text_width if title else 0.0)
	var at: Vector2 = ((size - Vector2(width, side)) * 0.5).round()
	if marked:
		draw_circle(at + Vector2.ONE * side * 0.5, side * 0.5 + 3.0, Color.WHITE, true, -1.0, true)
	for i: int in colors.size():
		draw_texture_rect(ball, Rect2(at + Vector2(step * i, 0.0), Vector2.ONE * side), false, colors[i])
	if title:
		var baseline: float = (size.y + font.get_ascent(FONT_SIZE) - font.get_descent(FONT_SIZE)) * 0.5
		draw_string(font, Vector2(at.x + width - text_width, baseline), title, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, 
			PRESSED_TEXT if button_pressed else get_theme_color(&"font_color"))
