extends Control
## The names and speech bubbles over the fake players, and the chat. It sits between the world and the
## desktop of the game, so windows, menus and videos cover it. The world itself is drawn with very few
## pixels, and nobody could read a name in there.

const Bot = preload("bot.gd")
const Crowd = preload("crowd.gd")

const DESIGN_HEIGHT: float = 1080.0
const CHAT_LINES: int = 6
const CHAT_SECONDS: float = 9.0
const MAX_NAMES: int = 10
const MAX_BUBBLES: int = 4
## During a fight there is more to see than names.
const FIGHT_NAMES: int = 6
const FIGHT_BUBBLES: int = 2
const NAME_REACH: float = 30.0
const BUBBLE_REACH: float = 28.0

## A heart in pixels: x, y and width of every row.
const HEART: Array[Vector3i] = [Vector3i(1, 0, 2), Vector3i(4, 0, 2), Vector3i(0, 1, 7), Vector3i(0, 2, 7), Vector3i(1, 3, 5), Vector3i(2, 4, 3), Vector3i(3, 5, 1)]

class Line:
	var speaker: String
	var color: Color
	var text: String
	var age: float = 0.0

var show_names: bool = true
var show_bubbles: bool = true
var show_chat: bool = true

var _crowd: Crowd
var _lines: Array[Line] = []
var _font: Font
var _bold: Font
var _bubble: StyleBoxFlat
var _was_empty: bool = true


func _init() -> void:
	name = "FakePlayersHud"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_font = load("res://ui/_shared/fonts/arimo/static/Arimo-SemiBold.ttf") as Font
	_bold = load("res://ui/_shared/fonts/arimo/static/Arimo-Bold.ttf") as Font
	if not _font:
		_font = ThemeDB.fallback_font
	if not _bold:
		_bold = ThemeDB.fallback_font
	_bubble = StyleBoxFlat.new()
	_bubble.anti_aliasing = true


func follow(crowd: Crowd) -> void:
	_crowd = crowd
	_lines.clear()
	if crowd:
		crowd.chatted.connect(add_line)


func add_line(speaker: String, color: Color, text: String) -> void:
	var line: = Line.new()
	line.speaker = speaker
	line.color = color
	line.text = text
	_lines.append(line)
	if _lines.size() > CHAT_LINES:
		_lines.pop_front()


func _process(delta: float) -> void:
	for line: Line in _lines:
		line.age += delta
	while not _lines.is_empty() and _lines[0].age > CHAT_SECONDS:
		_lines.pop_front()
	var is_empty: bool = not is_instance_valid(_crowd) or not _crowd.is_open or not _crowd.is_player_free()
	if not is_empty or not _was_empty:
		queue_redraw()
	_was_empty = is_empty


func _draw() -> void:
	if not is_instance_valid(_crowd) or not _crowd.is_open or not _crowd.is_player_free() or size.y < 1.0:
		return
	var unit: float = size.y / DESIGN_HEIGHT
	if show_chat:
		_draw_chat(unit)
	if show_names or show_bubbles:
		_draw_players(unit)


func _draw_players(unit: float) -> void:
	var camera: Camera3D = _crowd.get_viewport().get_camera_3d()
	if not camera:
		return
	# From the small picture of the world to this one.
	var here: Transform2D = get_global_transform_with_canvas().affine_inverse()
	var zero: Vector2 = here * Cursor.position_from(camera.get_viewport(), Vector2.ZERO)
	var one: Vector2 = here * Cursor.position_from(camera.get_viewport(), Vector2.ONE * 100.0)
	var grow: Vector2 = (one - zero) / 100.0
	var seen: Array[Bot] = _crowd.bots.filter(func(bot: Bot) -> bool:
		return bot.is_here() and not bot.is_hidden and bot.is_seen and bot.veil > 0.8 and bot.distance < NAME_REACH and bot.state != Bot.Mode.ARRIVING)
	seen.sort_custom(func(a: Bot, b: Bot) -> bool: return a.distance > b.distance)
	var is_fight: bool = _crowd.fight.is_on
	var most_bubbles: int = FIGHT_BUBBLES if is_fight else MAX_BUBBLES
	var first_name: int = maxi(seen.size() - MAX_NAMES, 0)
	var taken: Array[Rect2] = []
	var bubbles: Array[Array] = []
	# The nearest first: whoever stands behind somebody with a name has to do without.
	for i: int in range(seen.size() - 1, first_name - 1, -1):
		var bot: Bot = seen[i]
		var head: Vector3 = bot.puppet.get_head()
		if camera.is_position_behind(head):
			continue
		var near: float = clampf(inverse_lerp(NAME_REACH, 5.0, bot.distance), 0.0, 1.0)
		var at: Vector2 = camera.unproject_position(head + Vector3.UP * 0.42) * grow + zero
		if not Rect2(Vector2.ZERO, size).has_point(at):
			continue
		var font_size: int = int(lerpf(17.0, 27.0, near) * unit)
		if is_fight and _crowd.fight.hearts > 0 and i >= seen.size() - FIGHT_NAMES:
			_draw_hearts(at, bot.hearts, _crowd.fight.hearts, lerpf(1.6, 2.6, near) * unit)
			at.y -= 24.0 * unit
		if show_names and (not is_fight or taken.size() < FIGHT_NAMES):
			var tag: String = bot.get_tag()
			var wide: float = _bold.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
			var box: = Rect2(at.x - wide * 0.5, at.y - font_size, wide, font_size * 1.2)
			if not taken.any(func(other: Rect2) -> bool: return other.intersects(box)):
				taken.append(box)
				var fade: float = clampf((NAME_REACH - bot.distance) / 6.0, 0.0, 1.0)
				_write(_bold, at, tag, font_size, bot.color.lerp(Color.WHITE, 0.35), fade, unit)
			at.y -= font_size * 1.25
		if show_bubbles and bot.bubble_left > 0.0 and bot.distance < BUBBLE_REACH and bubbles.size() < most_bubbles:
			var letters: int = int(lerpf(21.0, 28.0, near) * unit)
			var place: Rect2 = _place_bubble(at, bot.bubble, letters, unit)
			# On top of the ones that are there already.
			for other: Array in bubbles:
				if (other[0] as Rect2).intersects(place):
					place.position.y = other[0].position.y - place.size.y - 5.0 * unit
			bubbles.append([place, at, bot, letters])
	bubbles.reverse()
	for entry: Array in bubbles:
		_draw_bubble(entry[0], entry[1], entry[2], entry[3], unit)


## In a row, with the middle of its bottom at [param at].
func _draw_hearts(at: Vector2, left: int, most: int, pixel: float) -> void:
	pixel = maxf(roundf(pixel), 1.0)
	var from: = Vector2(at.x - (most * 8.0 - 1.0) * 0.5 * pixel, at.y - 6.0 * pixel).round()
	draw_rect(Rect2(from - Vector2.ONE * pixel * 2.0, Vector2(most * 8.0 + 3.0, 10.0) * pixel), Color(0.04, 0.03, 0.12, 0.55))
	for i: int in most:
		var color: Color = Color("ff4a68") if i < left else Color(0.45, 0.43, 0.58)
		for row: Vector3i in HEART:
			draw_rect(Rect2(from + Vector2(i * 8 + row.x, row.y) * pixel, Vector2(row.z, 1) * pixel), color)


func _write(font: Font, at: Vector2, text: String, font_size: int, color: Color, fade: float, unit: float) -> void:
	var wide: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var from: = Vector2(at.x - wide * 0.5, at.y).round()
	draw_string_outline(font, from, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, maxi(int(6.0 * unit), 2), Color(0.04, 0.03, 0.12, 0.8 * fade))
	draw_string(font, from, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(color, fade))


func _place_bubble(at: Vector2, text: String, font_size: int, unit: float) -> Rect2:
	var words: Vector2 = _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var room: = Vector2(16.0, 9.0) * unit
	var box: = Rect2(at + Vector2(-words.x * 0.5 - room.x, -words.y - room.y * 2.0 - 12.0 * unit), words + room * 2.0)
	# Stays on the screen.
	box.position.x = clampf(box.position.x, 8.0 * unit, size.x - box.size.x - 8.0 * unit)
	box.position.y = maxf(box.position.y, 8.0 * unit)
	return box


func _draw_bubble(box: Rect2, at: Vector2, bot: Bot, font_size: int, unit: float) -> void:
	var fade: float = clampf(bot.bubble_left * 5.0, 0.0, 1.0)
	var room: = Vector2(16.0, 9.0) * unit
	var tail: float = 12.0 * unit
	_bubble.bg_color = Color(0.97, 0.97, 1.0, 0.94 * fade)
	_bubble.border_color = Color(bot.color.darkened(0.25), fade)
	_bubble.set_border_width_all(maxi(int(3.0 * unit), 1))
	_bubble.set_corner_radius_all(int(14.0 * unit))
	var foot: float = clampf(at.x, box.position.x + 26.0 * unit, box.end.x - 26.0 * unit)
	var points: = PackedVector2Array([Vector2(foot - 10.0 * unit, box.end.y - 3.0 * unit), Vector2(foot + 10.0 * unit, box.end.y - 3.0 * unit), 
		Vector2(foot, box.end.y + tail * 0.9)])
	draw_colored_polygon(points, _bubble.border_color)
	draw_style_box(_bubble, box)
	draw_string(_font, box.position + room + Vector2(0.0, _font.get_ascent(font_size)), bot.bubble, HORIZONTAL_ALIGNMENT_LEFT, -1, 
		font_size, Color(0.1, 0.09, 0.2, fade))


## Between the stick and the action buttons.
func _draw_chat(unit: float) -> void:
	if _lines.is_empty():
		return
	var font_size: int = int(25.0 * unit)
	var left: float = 480.0 * unit * maxf(Settings.touch_button_scale, 0.6)
	var most: float = size.x - left - 640.0 * unit * Settings.touch_button_scale
	var y: float = size.y - 34.0 * unit
	for i: int in range(_lines.size() - 1, -1, -1):
		var line: Line = _lines[i]
		var fade: float = clampf((CHAT_SECONDS - line.age) * 1.2, 0.0, 1.0) * clampf(line.age * 8.0 + 0.3, 0.0, 1.0)
		var speaker: String = "%s: " % line.speaker if line.speaker else ""
		var name_width: float = _bold.get_string_size(speaker, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x if speaker else 0.0
		var wide: float = minf(name_width + _font.get_string_size(line.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x, most)
		draw_rect(Rect2(left - 10.0 * unit, y - 27.0 * unit, wide + 20.0 * unit, 35.0 * unit), Color(0.05, 0.04, 0.14, 0.42 * fade))
		if speaker:
			draw_string(_bold, Vector2(left, y), speaker, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(line.color.lerp(Color.WHITE, 0.2), fade))
		var paint: Color = Color.WHITE if speaker else Color("ffe27a")
		draw_string(_font, Vector2(left + name_width, y), line.text, HORIZONTAL_ALIGNMENT_LEFT, maxf(most - name_width, 10.0), font_size, Color(paint, fade), TextServer.JUSTIFICATION_NONE)
		y -= 35.0 * unit
