class_name ModsMenu
extends Control
## The mods page of the title screen: a list on the left, everything about the selected mod on the right.

signal closed()

const CLICK_BUTTON: GDScript = preload("res://levels/menu_screen_background/prefabs/click_button/click_button.gd")
const NO_ICON: Texture2D = preload("res://levels/menu_screen_background/menu_ui/icons/icon.svg")
const MAX_SIZE: Vector2 = Vector2(900.0, 620.0)
const LIST_WIDTH: float = 264.0
## Dark enough to read on white buttons and on the lilac panels.
const GOOD: Color = Color(0.08, 0.45, 0.25)
const BAD: Color = Color(0.62, 0.04, 0.2)
const OFF: Color = Color(0.36, 0.36, 0.5)
const FADED: Color = Color(1.0, 1.0, 1.0, 0.85)
const EMPTY_TEXT: String = "Mods add things to the game or change how it plays. They are zip files. Get one, press Install and pick it."
const TRUST_TEXT: String = "Mods are programs. Only install mods from people you trust."
const HELD_BACK_TEXT: String = "The game closed unexpectedly last time, so your mods didn't start. If it keeps happening, disable the one you added last."
const CRASHED_TEXT: String = "The game crashed while starting %s, so your mods are waiting. Disable that one, then start the others."

static var instance: ModsMenu

var fade_tween: Tween

var _selected: String = ""
var _frame: VBoxContainer
var _notice: HBoxContainer
var _list: VBoxContainer
var _details: VBoxContainer
var _actions: HBoxContainer
var _prompt: Control
var _picked: Array = []
var _refresh_queued: bool = false



func _enter_tree() -> void :
	instance = self


func _ready() -> void :
	theme = Mods.MENU_THEME
	mouse_filter = MOUSE_FILTER_IGNORE
	hide()
	_build()
	resized.connect(_fit)
	Mods.changed.connect(_queue_refresh)
	_refresh()


func open(duration: float = 0.2) -> void :
	_refresh()
	_fit()
	fade_tween = Helpers.fade_control(self, fade_tween, true, duration, MOUSE_FILTER_IGNORE)


func close(duration: float = 0.2) -> void :
	fade_tween = Helpers.fade_control(self, fade_tween, false, duration)


## Also Android's back gesture.
func go_back() -> void :
	if _prompt:
		_close_prompt()
		_next_picked()
	else:
		closed.emit()



#region Layout

func _build() -> void :
	var center: = CenterContainer.new()
	center.mouse_filter = MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(center)
	_frame = VBoxContainer.new()
	_frame.add_theme_constant_override(&"separation", 8)
	center.add_child(_frame)

	_notice = HBoxContainer.new()
	var crashed: Mods.Entry = Mods.entries.get(Mods.crashed)
	_notice.add_theme_constant_override(&"separation", 12)
	var warning: = _make_label(CRASHED_TEXT % crashed.info["name"] if crashed else HELD_BACK_TEXT, 16)
	_notice.add_child(warning)
	_notice.add_child(_make_button("Start them", Mods.start_anyway))
	_frame.add_child(_notice)

	var columns: = HBoxContainer.new()
	columns.size_flags_vertical = SIZE_EXPAND_FILL
	columns.add_theme_constant_override(&"separation", 8)
	_frame.add_child(columns)

	var left: = _make_panel(columns)
	left.custom_minimum_size.x = LIST_WIDTH
	_list = _make_scroll(left)
	_list.add_theme_constant_override(&"separation", 4)

	var right: = _make_panel(columns)
	right.size_flags_horizontal = SIZE_EXPAND_FILL
	var rows: = VBoxContainer.new()
	right.add_child(rows)
	_details = _make_scroll(rows)
	_details.add_theme_constant_override(&"separation", 8)
	_actions = HBoxContainer.new()
	_actions.add_theme_constant_override(&"separation", 8)
	rows.add_child(_actions)

	var bottom: = HBoxContainer.new()
	bottom.size_flags_horizontal = SIZE_SHRINK_CENTER
	bottom.add_theme_constant_override(&"separation", 16)
	bottom.add_child(_make_button("Back", go_back))
	bottom.add_child(_make_button("Install Mod", _on_install_pressed))
	_frame.add_child(bottom)


func _fit() -> void :
	_frame.custom_minimum_size = (size - Vector2(8.0, 8.0)).min(MAX_SIZE).max(Vector2(300.0, 200.0))


func _make_panel(parent: Node) -> PanelContainer:
	var panel: = PanelContainer.new()
	var style: StyleBox = theme.get_stylebox(&"panel", &"TabContainer").duplicate()
	style.set_content_margin_all(12.0)
	panel.add_theme_stylebox_override(&"panel", style)
	parent.add_child(panel)
	return panel


func _make_scroll(parent: Node) -> VBoxContainer:
	var scroll: = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	parent.add_child(scroll)
	var rows: = VBoxContainer.new()
	rows.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(rows)
	return rows


func _make_button(text: String, pressed: Callable) -> Button:
	var button: Button = CLICK_BUTTON.new()
	button.text = text
	button.pressed.connect(pressed)
	if MobilePlatform.is_mobile():
		TouchUi.grow(button, Vector2(120.0, 48.0))
	button.pressed.connect(AudioManager.play_sound_effect.bind(SFX.Name.MENU_SELECT))
	button.mouse_entered.connect(AudioManager.play_sound_effect.bind(SFX.Name.MENU_HOVER))
	return button


func _make_label(text: String, font_size: int = 18, color: Color = Color.WHITE) -> Label:
	var label: = Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	label.add_theme_font_size_override(&"font_size", font_size)
	label.add_theme_color_override(&"font_color", color)
	return label


func _make_icon(icon: Texture2D, side: float) -> TextureRect:
	var rect: = TextureRect.new()
	rect.texture = icon if icon else NO_ICON
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.custom_minimum_size = Vector2(side, side)
	rect.size_flags_vertical = SIZE_SHRINK_CENTER
	rect.mouse_filter = MOUSE_FILTER_IGNORE
	return rect


static func _clear(parent: Node) -> void :
	for child: Node in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

#endregion


#region Content

func _queue_refresh() -> void :
	if not _refresh_queued:
		_refresh_queued = true
		_refresh.call_deferred()


func _refresh() -> void :
	_refresh_queued = false
	_notice.visible = Mods.held_back
	var all: Array[Mods.Entry] = Mods.list()
	if not Mods.entries.has(_selected):
		_selected = all[0].id if not all.is_empty() else ""
	_clear(_list)
	for entry: Mods.Entry in all:
		_list.add_child(_make_row(entry))
	if all.is_empty():
		_list.add_child(_make_label("No mods yet", 18, FADED))
	_show_details(Mods.entries.get(_selected))


func _status(entry: Mods.Entry) -> String:
	if not entry.enabled:
		return "Off"
	if entry.problem or (not entry.node and not Mods.held_back):
		return "Can't start"
	if not entry.node:
		return "Waiting"
	return "On, with errors" if entry.errors else "On"


func _status_color(entry: Mods.Entry) -> Color:
	return {"On": GOOD, "Off": OFF, "Waiting": OFF}.get(_status(entry), BAD)


func _make_row(entry: Mods.Entry) -> Button:
	var row: Button = _make_button("", _select.bind(entry.id))
	row.custom_minimum_size = Vector2(0.0, 60.0)
	if entry.id == _selected:
		for style: StringName in [&"normal", &"hover", &"focus"]:
			row.add_theme_stylebox_override(style, theme.get_stylebox(&"hover", &"Button"))
	var inside: = HBoxContainer.new()
	inside.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, 8)
	inside.mouse_filter = MOUSE_FILTER_IGNORE
	inside.add_theme_constant_override(&"separation", 10)
	row.add_child(inside)
	var icon: = _make_icon(entry.icon, 44.0)
	inside.add_child(icon)
	var texts: = VBoxContainer.new()
	texts.mouse_filter = MOUSE_FILTER_IGNORE
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	texts.size_flags_horizontal = SIZE_EXPAND_FILL
	texts.add_theme_constant_override(&"separation", -2)
	inside.add_child(texts)
	var title: = _make_label(entry.info["name"], 18, Color.WHITE if entry.id == _selected else theme.get_color(&"font_color", &"Button"))
	title.add_theme_font_override(&"font", theme.get_font(&"font", &"Button"))
	var state: = _make_label(_status(entry), 14, _status_color(entry))
	for label: Label in [title, state]:
		label.autowrap_mode = TextServer.AUTOWRAP_OFF
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.clip_text = true
		texts.add_child(label)
	if not entry.enabled:
		icon.modulate.a = 0.5
	return row


func _select(id: String) -> void :
	_selected = id
	_queue_refresh()


func _show_details(entry: Mods.Entry) -> void :
	var scroll: ScrollContainer = _details.get_parent()
	var was: int = scroll.scroll_vertical if entry and _details.get_meta(&"mod", "") == entry.id else 0
	_details.set_meta(&"mod", entry.id if entry else "")
	_clear(_details)
	_clear(_actions)
	_actions.visible = entry != null
	if not entry:
		_details.add_child(_make_label(EMPTY_TEXT))
		_details.add_child(_make_label(TRUST_TEXT, 16, FADED))
		return

	_details.add_child(_make_header(entry.info, entry.icon))
	if entry.problem:
		_details.add_child(_make_label(entry.problem, 16, BAD))
	if entry.info["description"]:
		_details.add_child(_make_label(entry.info["description"]))
	if entry.info["requires"]:
		var names: PackedStringArray = []
		for id: String in entry.info["requires"]:
			names.append(Mods.entries[id].info["name"] if Mods.entries.has(id) else id)
		_details.add_child(_make_label("Needs: " + ", ".join(names), 16, FADED))
	for option: Dictionary in entry.info["options"]:
		_details.add_child(ModOptionRow.make(entry.id, option))
		if option["help"]:
			_details.add_child(_make_label(option["help"], 14, FADED))
	if entry.errors:
		_details.add_child(_make_label("Errors, for whoever made it:\n" + "\n".join(entry.errors), 14, BAD))

	_actions.add_child(_make_button("Disable" if entry.enabled else "Enable", Mods.set_enabled.bind(entry.id, not entry.enabled)))
	_actions.add_child(_make_button("Uninstall", _on_uninstall_pressed.bind(entry)))
	if entry.info["website"]:
		_actions.add_child(_make_button("Website", OS.shell_open.bind(entry.info["website"])))
	if entry.errors:
		_actions.add_child(_make_button("Copy Errors", DisplayServer.clipboard_set.bind("%s %s\n%s" % [entry.id, entry.info["version"], "\n".join(entry.errors)])))
	if was:
		scroll.set_deferred(&"scroll_vertical", was)


func _make_header(info: Dictionary, icon: Texture2D) -> HBoxContainer:
	var header: = HBoxContainer.new()
	header.add_theme_constant_override(&"separation", 12)
	header.add_child(_make_icon(icon, 72.0))
	var texts: = VBoxContainer.new()
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	texts.size_flags_horizontal = SIZE_EXPAND_FILL
	texts.add_theme_constant_override(&"separation", 0)
	header.add_child(texts)
	var title: = _make_label(info["name"], 24)
	title.add_theme_font_override(&"font", theme.get_font(&"font", &"Button"))
	texts.add_child(title)
	texts.add_child(_make_label("Version %s%s" % [info["version"], " by " + info["author"] if info["author"] else ""], 16, FADED))
	return header

#endregion


#region Installing and removing

func _on_install_pressed() -> void :
	if not DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		_ask("Can't pick files here", "This system has no file picker that the game can use.")
		return
	# File managers on Android don't agree on what type a zip is, so there it shows all files.
	var filters: PackedStringArray = [] if MobilePlatform.is_mobile() else ["*.zip;Mods"]
	DisplayServer.file_dialog_show("Install Mod", "", "", false, DisplayServer.FILE_DIALOG_MODE_OPEN_FILES, filters, _on_files_picked)


func _on_files_picked(ok: bool, paths: PackedStringArray, _filter: int) -> void :
	if ok:
		_picked = Array(paths)
		_next_picked()


func _next_picked() -> void :
	if _picked.is_empty() or _prompt:
		return
	offer(_picked.pop_front())


## Shows what is in a file and asks whether to install it.
func offer(path: String) -> void :
	var package: Mods.Package = Mods.inspect(path)
	if package.error:
		_ask("Can't install this", package.error)
		return
	var old: Mods.Entry = Mods.entries.get(package.info["id"])
	var text: String = package.info["description"]
	if old:
		text = "You have version %s of this. Your options stay the way they are." % old.info["version"]
	_ask("", text, "Update" if old else "Install", _install.bind(package), _make_header(package.info, package.icon), TRUST_TEXT)


func _install(package: Mods.Package) -> void :
	var error: String = Mods.install(package)
	if error:
		_ask("Couldn't install it", error)
		return
	_selected = package.info["id"]
	_queue_refresh()


func _on_uninstall_pressed(entry: Mods.Entry) -> void :
	_ask("Uninstall %s?" % entry.info["name"], "Its options and everything it saved are deleted too.", "Uninstall", Mods.uninstall.bind(entry.id))


## A window over the page. Without [param yes] there is only a button to close it.
func _ask(title: String, text: String, yes: String = "", on_yes: Callable = Callable(), header: Control = null, small_print: String = "") -> void :
	_close_prompt()
	_prompt = ColorRect.new()
	_prompt.color = Color(0.0, 0.0, 0.0, 0.6)
	# The title screen has a margin, and this has to cover that too.
	_prompt.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, -40)
	add_child(_prompt)
	var center: = CenterContainer.new()
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_prompt.add_child(center)
	var panel: = _make_panel(center)
	panel.custom_minimum_size.x = minf(520.0, size.x - 24.0)
	var rows: = VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", 10)
	panel.add_child(rows)
	if header:
		rows.add_child(header)
	if title:
		rows.add_child(_make_label(title, 24))
	if text:
		var label: = _make_label(text)
		label.max_lines_visible = 6
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		rows.add_child(label)
	if small_print:
		rows.add_child(_make_label(small_print, 16, FADED))
	var buttons: = HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override(&"separation", 16)
	rows.add_child(buttons)
	buttons.add_child(_make_button("Cancel" if yes else "OK", go_back))
	if yes:
		buttons.add_child(_make_button(yes, func() -> void :
			_close_prompt()
			on_yes.call()
			_next_picked()))


func _close_prompt() -> void :
	if _prompt:
		remove_child(_prompt)
		_prompt.queue_free()
		_prompt = null

#endregion
