extends MarginContainer
## The inside of the window. Only shows things and reports touches, main.gd does the painting.

signal tab_chosen(tab: int)
signal color_picked(color: Color)
signal glow_picked(glow: float)
signal rainbow_toggled(on: bool)
signal surprise_pressed()
signal reset_pressed()

enum Tab{BOTH, BODY, HEAD}

const Pad = preload("pad.gd")
const GlowBar = preload("glow_bar.gd")
const BallButton = preload("ball_button.gd")

const GAME_BUTTON: PackedScene = preload("res://levels/menu_screen_background/prefabs/click_button/click_button.tscn")
## The same as in the game's own windows.
const BACKGROUND: Color = Color(0.22901133, 0.22791705, 0.36398047)
const GAP: int = 5
const PRESETS: Array[Color] = [
	Color("ffffff"), Color("ff3b3b"), Color("ff8a2b"), Color("ffd23b"), Color("a8f03c"), Color("35d46a"), 
	Color("4cf0d8"), Color("3cb4ff"), Color("4a5cff"), Color("a45cff"), Color("ff6ec7"), Color("3a3a46"), 
]

## Set these before it is added.
var ball: Texture2D
var tab: int = Tab.BOTH

var _tabs: Array[BallButton] = []
var _presets: Array[BallButton] = []
var _pad: Pad
var _glow: GlowBar
var _rainbow: Button


func _ready() -> void :
	mouse_filter = MOUSE_FILTER_IGNORE
	for side: String in ["left", "top", "right", "bottom"]:
		add_theme_constant_override("margin_" + side, GAP)
	var rows: = VBoxContainer.new()
	rows.mouse_filter = MOUSE_FILTER_IGNORE
	rows.add_theme_constant_override(&"separation", GAP)
	add_child(rows)

	var tabs: HBoxContainer = _add_row(rows)
	var group: = ButtonGroup.new()
	for title: String in ["Both", "Body", "Head"]:
		var button: BallButton = _make_ball_button(Vector2(74.0 if title != "Both" else 88.0, 42.0))
		button.title = title
		button.toggle_mode = true
		button.button_group = group
		button.set_pressed_no_signal(_tabs.size() == tab)
		button.pressed.connect(_choose_tab.bind(_tabs.size()))
		_tabs.append(button)
		tabs.add_child(button)

	var picker: HBoxContainer = _add_row(rows)
	picker.size_flags_vertical = SIZE_EXPAND_FILL
	_pad = Pad.new()
	_pad.custom_minimum_size = Vector2(180.0, 92.0)
	_pad.size_flags_horizontal = SIZE_EXPAND_FILL
	_pad.picked.connect(color_picked.emit)
	picker.add_child(_pad)
	_glow = GlowBar.new()
	_glow.custom_minimum_size = Vector2(48.0, 92.0)
	_glow.picked.connect(glow_picked.emit)
	picker.add_child(_glow)

	var grid: = GridContainer.new()
	grid.columns = 6
	grid.mouse_filter = MOUSE_FILTER_IGNORE
	grid.add_theme_constant_override(&"h_separation", 2)
	grid.add_theme_constant_override(&"v_separation", 2)
	rows.add_child(grid)
	for color: Color in PRESETS:
		var button: BallButton = _make_ball_button(Vector2(38.0, 40.0))
		button.flat = true
		button.colors = [color]
		button.pressed.connect(_choose_preset.bind(color))
		_presets.append(button)
		grid.add_child(button)

	var actions: HBoxContainer = _add_row(rows)
	_rainbow = _add_button(actions, "Rainbow")
	_rainbow.toggle_mode = true
	_rainbow.toggled.connect(rainbow_toggled.emit)
	_add_button(actions, "Surprise").pressed.connect(surprise_pressed.emit)
	_add_button(actions, "Reset").pressed.connect(reset_pressed.emit)


func _draw() -> void :
	draw_rect(Rect2(Vector2.ZERO, size), BACKGROUND)


## [param body] and [param head] are what Anon looks like right now, the rest is about the chosen tab.
func show_paint(body: Color, head: Color, color: Color, glow: float, rainbow: bool) -> void :
	if not is_node_ready():
		return
	_tabs[Tab.BOTH].colors = [body, head]
	_tabs[Tab.BODY].colors = [body]
	_tabs[Tab.HEAD].colors = [head]
	_pad.show_color(color, rainbow)
	_glow.show_glow(glow, head if tab == Tab.HEAD else body)
	_rainbow.set_pressed_no_signal(rainbow)
	for i: int in _presets.size():
		_presets[i].marked = not rainbow and PRESETS[i].is_equal_approx(color)


func _choose_tab(chosen: int) -> void :
	tab = chosen
	tab_chosen.emit(chosen)


func _choose_preset(color: Color) -> void :
	AudioManager.play_sound_effect(SFX.Name.MARBLE_POP)
	color_picked.emit(color)


func _add_row(rows: Container) -> HBoxContainer:
	var row: = HBoxContainer.new()
	row.mouse_filter = MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", GAP)
	rows.add_child(row)
	return row


func _add_button(row: Container, text: String) -> Button:
	var button: Button = GAME_BUTTON.instantiate()
	button.text = text
	button.focus_mode = FOCUS_NONE
	button.custom_minimum_size = Vector2(0.0, 42.0)
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	button.add_theme_font_size_override(&"font_size", 14)
	for state: StringName in [&"font_pressed_color", &"font_hover_pressed_color"]:
		button.add_theme_color_override(state, BACKGROUND)
	row.add_child(button)
	return button


## The game's button with a small Anon-like ball in it.
func _make_ball_button(least: Vector2) -> BallButton:
	var button: Button = GAME_BUTTON.instantiate()
	button.text = ""
	button.set_script(BallButton)
	button.focus_mode = FOCUS_NONE
	button.custom_minimum_size = least
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	button.set(&"ball", ball)
	return button as BallButton
