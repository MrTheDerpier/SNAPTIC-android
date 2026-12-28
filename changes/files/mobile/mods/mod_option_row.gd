class_name ModOptionRow
extends SettingHbox
## A row like the ones in the settings, for an option of a mod.

const SCENES: Dictionary[String, PackedScene] = {
	"toggle": preload("res://game/settings_menu/hboxes/toggle_setting_hbox.tscn"), 
	"slider": preload("res://game/settings_menu/hboxes/slider_setting_hbox.tscn"), 
	"choice": preload("res://game/settings_menu/hboxes/option_setting_hbox.tscn"), 
	"text": preload("res://game/settings_menu/hboxes/setting_hbox.tscn"), 
}

var mod_id: String
var option: Dictionary
var _value_label: Label


static func make(id: String, from: Dictionary) -> ModOptionRow:
	var row: Node = SCENES[from["type"]].instantiate()
	row.set_script(ModOptionRow)
	row.mod_id = id
	row.option = from
	row.setting_name = from["key"]
	row.setting_label_text = from["label"]
	return row


func _ready() -> void :
	label.custom_minimum_size.x = 170.0
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override(&"font_size", 18)
	match option["type"]:
		"toggle":
			control = $CheckBox
		"slider":
			var slider: HSlider = $Slider
			slider.min_value = option["min"]
			slider.max_value = option["max"]
			slider.step = option["step"]
			control = slider
			_value_label = Label.new()
			_value_label.custom_minimum_size.x = 48.0
			_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			_value_label.add_theme_font_size_override(&"font_size", 18)
			add_child(_value_label)
			move_child(_value_label, slider.get_index() + 1)
		"choice":
			var button: OptionButton = $OptionButton
			button.clear()
			for choice: String in option["choices"]:
				button.add_item(choice)
			control = button
		"text":
			var field: = LineEdit.new()
			field.size_flags_horizontal = SIZE_EXPAND_FILL
			field.text_changed.connect(set_setting)
			add_child(field)
			move_child(field, 1)
			control = field
	_default = _to_control(option["default"])
	if not control is LineEdit:
		_connect_control()
	if MobilePlatform.is_mobile():
		_apply_touch_style()
	_apply()


func set_setting(value: Variant) -> void :
	super (value)
	_show_value()


func refresh() -> void :
	super ()
	var field: = control as LineEdit
	if field and field.text != _get_setting():
		field.text = _get_setting()
	_show_value()


func _show_value() -> void :
	if _value_label:
		var value: float = _get_setting()
		_value_label.text = str(roundi(value)) if is_equal_approx(value, roundf(value)) else String.num(value, 2)


## Drop-down menus count their items, mods get the text.
func _to_control(value: Variant) -> Variant:
	return option["choices"].find(value) if option["type"] == "choice" else value


func _get_setting() -> Variant:
	return _to_control(Mods.get_option(mod_id, option["key"]))


func _set_setting(value: Variant) -> void :
	if option["type"] == "choice":
		value = option["choices"][value]
	elif option["type"] == "slider":
		value = clampf(value, option["min"], option["max"])
	Mods.set_option(mod_id, option["key"], value)


func _revert_to_default() -> void :
	Mods.set_option(mod_id, option["key"], option["default"])
