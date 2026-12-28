extends MarginContainer
## The inside of the window with the players: who is online, more of them, and things to do to all of them.

signal add_pressed(kind: int)
signal remove_pressed()
signal kick_pressed(index: int)
signal order_pressed(order: StringName)

const Words = preload("words.gd")

const GAME_BUTTON: PackedScene = preload("res://levels/menu_screen_background/prefabs/click_button/click_button.tscn")
## The same as in the game's own windows.
const BACKGROUND: Color = Color(0.22901133, 0.22791705, 0.36398047)
const GAP: int = 4
const TALL: float = 40.0
const ORDERS: Array[Array] = [[&"call", "Come here"], [&"party", "Party"], [&"jump", "Jump"], [&"scare", "Boo!"], [&"drop", "Fall over"]]

## What the add button adds.
var kind: int = 0

var _count: Label
var _add: Button
var _rows: VBoxContainer
var _shown: Array = []


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	for side: String in ["left", "top", "right", "bottom"]:
		add_theme_constant_override("margin_" + side, GAP)
	var all: = VBoxContainer.new()
	all.mouse_filter = MOUSE_FILTER_IGNORE
	all.add_theme_constant_override(&"separation", GAP)
	add_child(all)

	var top: HBoxContainer = _add_row(all)
	_count = Label.new()
	_count.size_flags_horizontal = SIZE_EXPAND_FILL
	_count.size_flags_vertical = SIZE_SHRINK_CENTER
	_count.add_theme_font_size_override(&"font_size", 14)
	_count.add_theme_color_override(&"font_color", Color.WHITE)
	top.add_child(_count)
	var remove: Button = _add_button(top, "Remove one", 104.0)
	remove.size_flags_horizontal = SIZE_SHRINK_END
	remove.pressed.connect(remove_pressed.emit)

	var adding: HBoxContainer = _add_row(all)
	_add_button(adding, "<", 44.0, false).pressed.connect(_turn.bind(-1))
	_add = _add_button(adding, "", 150.0)
	_add.pressed.connect(func() -> void: add_pressed.emit(kind))
	_add_button(adding, ">", 44.0, false).pressed.connect(_turn.bind(1))
	_turn(0)

	var orders: HBoxContainer = _add_row(all)
	for i: int in ORDERS.size():
		if i == 3:
			orders = _add_row(all)
		_add_button(orders, ORDERS[i][1], 60.0).pressed.connect(order_pressed.emit.bind(ORDERS[i][0]))

	var scroll: = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0.0, 84.0)
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	all.add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = SIZE_EXPAND_FILL
	_rows.add_theme_constant_override(&"separation", 2)
	scroll.add_child(_rows)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BACKGROUND)


## [param players] are [name, kind, color] of everybody.
func show_players(players: Array) -> void:
	if not is_node_ready() or players == _shown:
		return
	_shown = players
	_count.text = "%d online" % players.size()
	for row: Node in _rows.get_children():
		_rows.remove_child(row)
		row.queue_free()
	for i: int in players.size():
		var row: HBoxContainer = _add_row(_rows)
		var dot: = ColorRect.new()
		dot.color = players[i][2]
		dot.custom_minimum_size = Vector2(12.0, 12.0)
		dot.size_flags_vertical = SIZE_SHRINK_CENTER
		dot.mouse_filter = MOUSE_FILTER_PASS
		row.add_child(dot)
		var label: = Label.new()
		label.text = "%s\n%s" % [players[i][0], Words.KIND_NAMES[players[i][1]]]
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		label.clip_text = true
		label.add_theme_font_size_override(&"font_size", 12)
		label.add_theme_constant_override(&"line_spacing", -1)
		label.add_theme_color_override(&"font_color", Color.WHITE)
		row.add_child(label)
		var kick: Button = _add_button(row, "Kick", 62.0, false)
		kick.pressed.connect(kick_pressed.emit.bind(i))


func _turn(by: int) -> void:
	kind = posmod(kind + by, Words.KIND_NAMES.size())
	_add.text = "+ " + Words.KIND_NAMES[kind]


func _add_row(rows: Container) -> HBoxContainer:
	var row: = HBoxContainer.new()
	row.mouse_filter = MOUSE_FILTER_PASS
	row.add_theme_constant_override(&"separation", GAP)
	rows.add_child(row)
	return row


func _add_button(row: Container, text: String, wide: float, grows: bool = true) -> Button:
	var button: Button = GAME_BUTTON.instantiate()
	button.text = text
	button.focus_mode = FOCUS_NONE
	button.custom_minimum_size = Vector2(wide, TALL)
	if grows:
		button.size_flags_horizontal = SIZE_EXPAND_FILL
	button.add_theme_font_size_override(&"font_size", 14)
	row.add_child(button)
	return button
