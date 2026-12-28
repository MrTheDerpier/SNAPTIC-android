extends Control
## Draws one error message. main.gd takes a picture of it for the windows in the world.

const SIZE: Vector2 = Vector2(480, 320)
## Where the OK button is on the picture. Landing here launches Anon.
const OK_RECT: Rect2 = Rect2(262, 222, 190, 72)

const TEXT_FONT: String = "res://ui/_shared/fonts/arimo/Arimo-VariableFont_wght.ttf"
const BLUE_FONT: String = "res://ui/_shared/fonts/pixelify_sans/PixelifySans-VariableFont_wght.ttf"
const CLOSE_PICTURE: String = "res://features/windows/window_ui/panels/top_bar/X/X.png"

var style: String = "Snaptic"
var title: String = ""
var message: String = ""
## 0 is an error, 1 a warning, 2 a question.
var symbol: int = 0


func _draw() -> void :
	match style:
		"Blue screen":
			_draw_blue()
		"Classic":
			_draw_classic()
		_:
			_draw_snaptic()


func _draw_snaptic() -> void :
	var font: Font = load(TEXT_FONT)
	draw_rect(Rect2(Vector2.ZERO, SIZE), Color("c3c1f1"))
	draw_rect(Rect2(3, 3, SIZE.x - 6, 6), Color("dedcfb"))
	draw_rect(Rect2(3, 3, 6, SIZE.y - 6), Color("dedcfb"))
	draw_rect(Rect2(14, 62, SIZE.x - 28, SIZE.y - 76), Color.WHITE)
	draw_rect(Rect2(14, 62, SIZE.x - 28, SIZE.y - 76), Color("202030"), false, 3.0)
	_draw_text(font, Vector2(20, 45), title, 330, 34, Color("26243f"), 1)
	var close: Texture2D = load(CLOSE_PICTURE)
	if close:
		draw_texture_rect(close, Rect2(SIZE.x - 116, 8, 100, 42), false)
	_draw_symbol(Vector2(72, 134), 40.0)
	_draw_text(font, Vector2(130, 118), message, 322, 37, Color("26243f"), 3)
	draw_rect(OK_RECT, Color("8f8bea"))
	draw_rect(Rect2(OK_RECT.position, Vector2(OK_RECT.size.x, OK_RECT.size.y * 0.45)), Color("b3b0f8"))
	draw_rect(OK_RECT, Color("202030"), false, 4.0)
	_draw_ok(font, Color("17152c"))


func _draw_classic() -> void :
	var font: Font = load(TEXT_FONT)
	var grey: = Color("c6c6c6")
	draw_rect(Rect2(Vector2.ZERO, SIZE), Color("4a4a4a"))
	draw_rect(Rect2(3, 3, SIZE.x - 9, SIZE.y - 9), Color.WHITE)
	draw_rect(Rect2(8, 8, SIZE.x - 14, SIZE.y - 14), grey)
	draw_rect(Rect2(12, 12, SIZE.x - 24, 48), Color("15157e"))
	_draw_text(font, Vector2(22, 48), title, 370, 34, Color.WHITE, 1)
	var cross: = Rect2(SIZE.x - 58, 17, 40, 38)
	_draw_raised(cross, grey)
	draw_line(cross.position + Vector2(11, 10), cross.end - Vector2(11, 10), Color.BLACK, 5.0)
	draw_line(Vector2(cross.end.x - 11, cross.position.y + 10), Vector2(cross.position.x + 11, cross.end.y - 10), Color.BLACK, 5.0)
	_draw_symbol(Vector2(72, 134), 40.0)
	_draw_text(font, Vector2(130, 118), message, 322, 37, Color.BLACK, 3)
	_draw_raised(OK_RECT, grey)
	_draw_ok(font, Color.BLACK)


func _draw_blue() -> void :
	var font: Font = load(BLUE_FONT)
	draw_rect(Rect2(Vector2.ZERO, SIZE), Color("1238c8"))
	draw_rect(Rect2(0, 0, SIZE.x, SIZE.y), Color("6f8cff"), false, 10.0)
	draw_rect(Rect2(20, 20, SIZE.x - 40, 44), Color.WHITE)
	_draw_text(font, Vector2(30, 54), title, SIZE.x - 60, 34, Color("1238c8"), 1)
	_draw_text(font, Vector2(26, 112), message, SIZE.x - 52, 38, Color.WHITE, 3)
	_draw_text(font, Vector2(28, 280), ":(", 200, 72, Color.WHITE, 1)
	draw_rect(OK_RECT, Color.WHITE, false, 5.0)
	_draw_ok(font, Color.WHITE)


func _draw_ok(font: Font, color: Color) -> void :
	draw_string(font, OK_RECT.position + Vector2(0, 53), "OK", HORIZONTAL_ALIGNMENT_CENTER, OK_RECT.size.x, 48, color)


func _draw_text(font: Font, at: Vector2, text: String, width: float, font_size: int, color: Color, lines: int) -> void :
	if lines == 1:
		draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, width, font_size, color)
		return
	# Long messages of the user get smaller letters.
	while font_size > 16 and font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, width, font_size).y > lines * 37 * 1.2:
		font_size -= 3
		lines = lines if font_size > 24 else lines + 1
	draw_multiline_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, width, font_size, lines, color)


func _draw_raised(rect: Rect2, color: Color) -> void :
	draw_rect(rect, Color("4a4a4a"))
	draw_rect(Rect2(rect.position, rect.size - Vector2(4, 4)), Color.WHITE)
	draw_rect(Rect2(rect.position + Vector2(4, 4), rect.size - Vector2(8, 8)), color)


func _draw_symbol(at: Vector2, radius: float) -> void :
	match symbol:
		0:
			draw_circle(at, radius, Color("7c1010"))
			draw_circle(at, radius - 4.0, Color("ea3838"))
			var arm: float = radius * 0.42
			draw_line(at - Vector2(arm, arm), at + Vector2(arm, arm), Color.WHITE, 12.0)
			draw_line(at + Vector2(-arm, arm), at + Vector2(arm, -arm), Color.WHITE, 12.0)
		1:
			draw_colored_polygon(PackedVector2Array([at + Vector2(0, -radius - 4), at + Vector2(radius + 6, radius), at + Vector2(-radius - 6, radius)]), Color("3a2c00"))
			draw_colored_polygon(PackedVector2Array([at + Vector2(0, -radius + 6), at + Vector2(radius - 3, radius - 5), at + Vector2(-radius + 3, radius - 5)]), Color("ffd22e"))
			draw_rect(Rect2(at.x - 5, at.y - 15, 10, 28), Color("3a2c00"))
			draw_rect(Rect2(at.x - 5, at.y + 19, 10, 10), Color("3a2c00"))
		_:
			draw_circle(at, radius, Color("10307c"))
			draw_circle(at, radius - 4.0, Color("3f7bf2"))
			var font: Font = load(TEXT_FONT)
			draw_string(font, at + Vector2(-radius, 21), "?", HORIZONTAL_ALIGNMENT_CENTER, radius * 2.0, 60, Color.WHITE)
