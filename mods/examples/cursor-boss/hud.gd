extends Control
## The window at the top with the health of the cursor and the hearts of the player, and big words below it.

const Art = preload("art.gd")
const DESIGN_HEIGHT: float = 1080.0
const WIDE: float = 560.0
const BLUE: = Color(0.07, 0.07, 0.95)

var _health: int = 0
var _max_health: int = 1
## The part of the last block that is gone.
var _damage: float = 0.0
var _lives: int = 0
var _max_lives: int = 0
var _text: String = ""
var _text_left: float = 0.0
var _text_age: float = 0.0
var _shown: float = 0.0
var _is_open: bool = false
var _shake: float = 0.0
var _flash: float = 0.0
var _sting: float = 0.0
## From 0 to 1 a window grows over the screen, and from 1 to 2 it fades away.
var _cover: float = -1.0
var _on_covered: Callable
var _cover_text: String = ""
var _font: Font
var _heart: Texture2D
var _empty_heart: Texture2D
var _icon: Texture2D


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_font = load("res://ui/_shared/fonts/arimo/static/Arimo-Bold.ttf") as Font
	if not _font:
		_font = ThemeDB.fallback_font
	_heart = Art.picture(Art.HEART)
	_empty_heart = Art.picture(Art.EMPTY_HEART)
	_icon = Art.picture(Art.ARROW)
	hide()


func open(health: int, lives: int) -> void:
	_max_health = maxi(health, 1)
	_max_lives = lives
	_is_open = true
	set_values(health, lives)


## Hides the screen like a window that gets maximized, calls [param then] when nothing can be seen, and
## opens up again.
func cover(text: String, then: Callable) -> void:
	_cover = 0.0
	_cover_text = text
	_on_covered = then
	show()


func is_covering() -> bool:
	return _cover >= 0.0


func close() -> void:
	_is_open = false


func reset() -> void:
	_is_open = false
	_shown = 0.0
	_text_left = 0.0
	_cover = -1.0
	_on_covered = Callable()
	hide()


func set_values(health: int, lives: int, damage: float = 0.0) -> void:
	if lives < _lives:
		_shake = 1.0
	if health < _health:
		_flash = 1.0
	elif damage > _damage:
		_sting = 1.0
	_health = health
	_damage = damage
	_lives = lives
	queue_redraw()


func say(text: String, seconds: float) -> void:
	_text = text
	_text_left = seconds
	_text_age = 0.0
	queue_redraw()


func _process(delta: float) -> void:
	var before: Array = [_shown, _shake, _flash, _sting]
	_shown = move_toward(_shown, 1.0 if _is_open else 0.0, delta * 4.0)
	_shake = move_toward(_shake, 0.0, delta * 2.2)
	_flash = move_toward(_flash, 0.0, delta * 2.5)
	_sting = move_toward(_sting, 0.0, delta * 6.0)
	var is_talking: bool = _text_left > 0.0
	_text_left = maxf(_text_left - delta, 0.0)
	_text_age += delta
	if _cover >= 0.0:
		var before_cover: float = _cover
		# A long frame of loading shouldn't eat the whole animation.
		_cover += minf(delta, 0.05) * (3.6 if _cover < 1.0 else 2.4)
		if before_cover < 1.0 and _cover >= 1.0:
			_cover = 1.0
			var then: Callable = _on_covered
			_on_covered = Callable()
			if then.is_valid():
				then.call()
		elif _cover >= 2.0:
			_cover = -1.0
		queue_redraw()
	visible = _shown > 0.0 or is_talking or _cover >= 0.0
	# Only draws while something moves.
	if before != [_shown, _shake, _flash, _sting] or (is_talking and (_text_age < 0.4 or _text_left < 0.35)):
		queue_redraw()


func _draw() -> void:
	var unit: float = minf(size.x, size.y) / DESIGN_HEIGHT
	var slide: float = 1.0 - pow(1.0 - _shown, 3.0)
	var left: float = size.x * 0.5 - WIDE * 0.5 * unit + sin(_shake * 40.0) * _shake * 14.0 * unit
	var top: float = lerpf(-190.0, 22.0, slide) * unit
	draw_set_transform(Vector2(left, top).round(), 0.0, Vector2.ONE * unit)
	if _shown > 0.0:
		_draw_window()
	if _text_left > 0.0 and _text:
		_draw_text(unit)
	if _cover >= 0.0:
		_draw_cover(unit)


func _draw_cover(unit: float) -> void:
	draw_set_transform(Vector2.ZERO)
	var grown: float = 1.0 - pow(1.0 - clampf(_cover, 0.0, 1.0), 3.0)
	var alpha: float = clampf(2.0 - _cover, 0.0, 1.0)
	var window: Vector2 = size * lerpf(0.05, 1.0, grown)
	var from: Vector2 = (size - window) * 0.5
	draw_rect(Rect2(from, window), Color(0.8, 0.82, 1.0, alpha))
	draw_rect(Rect2(from, Vector2(window.x, 60.0 * unit)), Color(BLUE, alpha))
	draw_rect(Rect2(from, window), Color(0.04, 0.04, 0.5, alpha), false, 6.0 * unit)
	if grown > 0.6:
		draw_string(_font, Vector2(0.0, size.y * 0.5), _cover_text, HORIZONTAL_ALIGNMENT_CENTER, size.x, int(56.0 * unit), Color(0.05, 0.05, 0.6, alpha))

func _draw_window() -> void:
	var tall: float = 142.0 if _max_lives > 0 else 96.0
	draw_rect(Rect2(8.0, 8.0, WIDE, tall), Color(0.0, 0.0, 0.2, 0.25))
	draw_rect(Rect2(0.0, 0.0, WIDE, tall), Color(0.88, 0.9, 1.0, 0.92))
	draw_rect(Rect2(0.0, 0.0, WIDE, 44.0), BLUE.lerp(Color(1.0, 0.2, 0.35), _shake))
	draw_rect(Rect2(0.0, 0.0, WIDE, 20.0), Color(1.0, 1.0, 1.0, 0.14))
	draw_rect(Rect2(0.0, 0.0, WIDE, tall), Color(0.04, 0.04, 0.5), false, 4.0)
	draw_texture_rect(_icon, Rect2(14.0, 6.0, 23.0, 32.0), false)
	draw_string(_font, Vector2(48.0, 32.0), "mouse_cursor.exe", HORIZONTAL_ALIGNMENT_LEFT, WIDE - 60.0, 28, Color.WHITE)

	var bar: = Rect2(14.0, 54.0, WIDE - 28.0, 30.0)
	draw_rect(bar, Color(0.1, 0.1, 0.3))
	var gap: float = 5.0
	var wide: float = (bar.size.x - gap) / _max_health - gap
	for i: int in _max_health:
		var block: = Rect2(bar.position.x + gap + i * (wide + gap), bar.position.y + gap, wide, bar.size.y - gap * 2.0)
		var color: = Color(0.25, 0.85, 0.45)
		if _health <= _max_health * 0.34:
			color = Color(1.0, 0.3, 0.35)
		elif _health <= _max_health * 0.67:
			color = Color(1.0, 0.75, 0.2)
		if i < _health:
			if i == _health - 1 and _damage > 0.0:
				draw_rect(block, color.darkened(0.7).lerp(Color.WHITE, _sting * 0.6))
				block.size.x *= 1.0 - _damage
			draw_rect(block, color)
			draw_rect(Rect2(block.position, Vector2(block.size.x, 6.0)), Color(1.0, 1.0, 1.0, 0.35))
		elif i == _health and _flash > 0.0:
			draw_rect(block, Color(1.0, 1.0, 1.0, _flash))

	if _max_lives > 0:
		var side: float = 42.0
		var first: float = (WIDE - _max_lives * (side + 10.0) + 10.0) * 0.5
		for i: int in _max_lives:
			var jump: float = -10.0 * _shake if i == _lives else 0.0
			draw_texture_rect(_heart if i < _lives else _empty_heart, Rect2(first + i * (side + 10.0), 92.0 + jump, side, side), false)


func _draw_text(unit: float) -> void:
	var age: float = clampf(_text_age / 0.25, 0.0, 1.0)
	var pop: float = 1.0 + 0.35 * (1.0 - age) * cos(age * 9.0)
	var alpha: float = clampf(_text_left / 0.3, 0.0, 1.0)
	var lines: PackedStringArray = _text.split("\n")
	draw_set_transform(Vector2(size.x * 0.5, (230.0 if _shown > 0.0 else 120.0) * unit), 0.0, Vector2.ONE * unit * pop)
	for i: int in lines.size():
		var font_size: int = 54 if i == 0 else 40
		var at: = Vector2(-800.0, i * 56.0)
		draw_string_outline(_font, at, lines[i], HORIZONTAL_ALIGNMENT_CENTER, 1600.0, font_size, 18, Color(0.05, 0.05, 0.55, alpha))
		draw_string(_font, at, lines[i], HORIZONTAL_ALIGNMENT_CENTER, 1600.0, font_size, Color(1.0, 1.0, 1.0, alpha) if i == 0 else Color(1.0, 0.86, 0.3, alpha))
