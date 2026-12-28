extends Node
## Autoload. Installs mods from zip files, remembers which ones are on, and runs them.
## What a mod can do is in mod.gd, the menu is mods_menu.gd.

signal changed()

## Goes up when mods made for an older version would stop working.
const API: int = 1
const FOLDER: String = "user://mods"
const DATA_FOLDER: String = "user://mod_data"
const CONFIG_PATH: String = "user://mods.cfg"
const INCOMING_PATH: String = "user://incoming_mod.zip"
## Exists while mods run in the foreground. If it is still there at the start, the game crashed.
const RUNNING_PATH: String = "user://mods_running"
const MAX_BYTES: int = 512 << 20
const MAX_ICON: int = 256
const MAX_ERRORS: int = 20
const OPTION_TYPES: Array[String] = ["toggle", "slider", "choice", "text"]
const MENU_THEME: Theme = preload("res://ui/_shared/themes/menu_screen_theme.tres")
const TOAST_SECONDS: float = 2.5


class Entry:
	var id: String
	var folder: String
	var info: Dictionary
	var icon: Texture2D
	var enabled: bool = false
	var options: Dictionary = {}
	var node: Mod
	## Why it isn't running although it is on.
	var problem: String = ""
	var failed: bool = false
	var errors: PackedStringArray = []


## A zip that was looked at, but isn't installed yet.
class Package:
	var error: String = ""
	var info: Dictionary
	var icon: Texture2D
	var prefix: String = ""


## Finds out which mod an error came from. Errors can arrive from any thread.
class ErrorCatcher extends Logger:
	var starting: String = ""
	var found: Array[Array] = []
	var lock: Mutex = Mutex.new()

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String, 
			_editor_notify: bool, error_type: int, backtraces: Array[ScriptBacktrace]) -> void :
		if error_type == ERROR_TYPE_WARNING:
			return
		var where: String = "%s:%d" % [file, line] if file.begins_with(FOLDER) else ""
		for trace: ScriptBacktrace in backtraces:
			for i: int in trace.get_frame_count():
				if where.is_empty() and trace.get_frame_file(i).begins_with(FOLDER):
					where = "%s:%d" % [trace.get_frame_file(i), trace.get_frame_line(i)]
		if where.is_empty() and (starting.is_empty() or OS.get_thread_caller_id() != OS.get_main_thread_id()):
			return
		lock.lock()
		if found.size() < 100:
			found.append([where, starting, code if rationale.is_empty() else rationale])
		lock.unlock()


var entries: Dictionary[String, Entry] = {}
## The game crashed with mods on, so this time they didn't start.
var held_back: bool = false
## The mod that was just starting when that happened, if any.
var crashed: String = ""

var _order: Array[Entry] = []
var _buttons: Dictionary[StringName, Dictionary] = {}
var _catcher: ErrorCatcher
var _toast: Label
var _toast_tween: Tween



func _ready() -> void :
	process_mode = PROCESS_MODE_ALWAYS
	_load_config()
	_catcher = ErrorCatcher.new()
	OS.add_logger(_catcher)
	LevelLoader.scene_loaded.connect(_on_level_loaded)
	held_back = FileAccess.file_exists(RUNNING_PATH)
	if held_back:
		crashed = FileAccess.get_file_as_string(RUNNING_PATH)
	_sync()
	if OS.is_debug_build() and OS.has_environment("SNAPTIC_MOD_TEST"):
		add_child(load("res://mobile/mods/mod_test.gd").new())


func _exit_tree() -> void :
	_mark_running(false)
	OS.remove_logger(_catcher)


func _notification(what: int) -> void :
	match what:
		NOTIFICATION_APPLICATION_PAUSED:
			_mark_running(false)
		NOTIFICATION_APPLICATION_RESUMED:
			_mark_running(true)


func _process(_delta: float) -> void :
	if _catcher.found.is_empty():
		return
	_catcher.lock.lock()
	var found: Array[Array] = _catcher.found.duplicate()
	_catcher.found.clear()
	_catcher.lock.unlock()
	for error: Array in found:
		_add_error(error[0], error[1], error[2])
	changed.emit()


func _input(event: InputEvent) -> void :
	if _buttons.is_empty() or get_tree().paused or not is_in_level() or GameInput.is_typing():
		return
	for action: StringName in _buttons.keys():
		if event.is_action_pressed(action):
			var pressed: Callable = _buttons[action][&"pressed"]
			if pressed.is_valid():
				pressed.call()



#region What the menu uses

## All installed mods by name.
func list() -> Array[Entry]:
	var out: Array[Entry] = entries.values()
	out.sort_custom(func(a: Entry, b: Entry) -> bool: return a.info["name"].naturalnocasecmp_to(b.info["name"]) < 0)
	return out


func set_enabled(id: String, on: bool) -> void :
	var entry: Entry = entries.get(id)
	if not entry or entry.enabled == on:
		return
	entry.enabled = on
	entry.failed = false
	entry.errors.clear()
	if on:
		for needed: String in entry.info["requires"]:
			set_enabled(needed, true)
	_save_config()
	_sync()


## After a crash: try again.
func start_anyway() -> void :
	held_back = false
	_sync()


func uninstall(id: String) -> void :
	var entry: Entry = entries.get(id)
	if not entry:
		return
	entry.enabled = false
	_sync()
	entries.erase(id)
	_save_config()
	_delete(entry.folder)
	DirAccess.remove_absolute(data_file(id))
	changed.emit()


## Copies a picked file, which can be a content:// address from Android, and looks inside.
func inspect(source: String) -> Package:
	var package: = Package.new()
	var from: FileAccess = FileAccess.open(source, FileAccess.READ)
	var to: FileAccess = FileAccess.open(INCOMING_PATH, FileAccess.WRITE)
	if not from or not to:
		package.error = "The file could not be opened."
		return package
	var total: int = 0
	while true:
		var bytes: PackedByteArray = from.get_buffer(1 << 20)
		total += bytes.size()
		if bytes.is_empty() or total > MAX_BYTES:
			break
		to.store_buffer(bytes)
	to.close()
	if total > MAX_BYTES:
		package.error = "The file is too big."
		return package

	var zip: = ZIPReader.new()
	if zip.open(INCOMING_PATH) != OK:
		package.error = "This is not a zip file, or it is damaged."
		return package
	# People also zip the folder around the files.
	var manifest: String = ""
	for path: String in zip.get_files():
		if path.get_file() == "mod.json" and path.count("/") <= 1 and not path.begins_with("__MACOSX"):
			if manifest.is_empty() or path.length() < manifest.length():
				manifest = path
	if manifest.is_empty():
		package.error = "This is not a SNAPTIC mod. There is no mod.json in it."
		return package
	package.prefix = manifest.trim_suffix("mod.json")
	package.info = {}
	package.error = read_manifest(zip.read_file(manifest).get_string_from_utf8(), package.info)
	if package.error.is_empty() and not zip.file_exists(package.prefix + package.info["main"]):
		package.error = "Its script %s is missing." % package.info["main"]
	if package.error.is_empty() and zip.file_exists(package.prefix + package.info["icon"]):
		package.icon = _make_icon(zip.read_file(package.prefix + package.info["icon"]))
	zip.close()
	return package


## Installs what inspect() looked at last. Returns what went wrong, or nothing.
func install(package: Package) -> String:
	var id: String = package.info["id"]
	# Every version gets a new folder, so nothing of the old one can still be in use.
	var folder: String = "%s/%s.%d" % [FOLDER, id, Time.get_ticks_usec()]
	while DirAccess.dir_exists_absolute(folder):
		folder += "0"
	var error: String = _extract(package.prefix, folder)
	DirAccess.remove_absolute(INCOMING_PATH)
	if not error.is_empty():
		_delete(folder)
		return error

	var old: Entry = entries.get(id)
	var entry: = _read_entry(id, folder)
	if not entry:
		_delete(folder)
		return "It could not be read after unpacking."
	entry.enabled = true
	if old:
		entry.enabled = old.enabled
		entry.options = old.options
		old.enabled = false
		_sync()
	entries[id] = entry
	_save_config()
	if old:
		_delete(old.folder)
	if entry.enabled:
		for needed: String in entry.info["requires"]:
			set_enabled(needed, true)
	_sync()
	return ""


## Fills [param info] with everything a mod.json can have. Returns what is wrong with it, or nothing.
static func read_manifest(text: String, info: Dictionary) -> String:
	var data: Variant = JSON.parse_string(text)
	if not data is Dictionary:
		return "Its mod.json is not valid JSON."
	if not data.get("api") is float or data["api"] < 1:
		return "Its mod.json doesn't say which \"api\" it is made for."
	if data["api"] > API:
		return "It needs a newer version of the game."
	for key: String in ["id", "name", "version"]:
		if not data.get(key) is String or data[key].strip_edges().is_empty():
			return "Its mod.json has no \"%s\"." % key
	if not RegEx.create_from_string("^[a-z0-9][a-z0-9_-]{1,39}$").search(data["id"]):
		return "The \"id\" in its mod.json can only have a-z, 0-9, - and _."
	info["api"] = int(data["api"])
	for key: String in ["id", "name", "version", "author", "description", "website"]:
		info[key] = str(data.get(key, "")).strip_edges()
	if not info["website"].begins_with("https://"):
		info["website"] = ""
	info["main"] = str(data.get("main", "main.gd"))
	info["icon"] = str(data.get("icon", "icon.png"))
	info["requires"] = []
	if data.get("requires") is Array:
		for id: Variant in data["requires"]:
			info["requires"].append(str(id))
	info["options"] = []
	if data.get("options") is Array:
		for option: Variant in data["options"]:
			var error: String = _read_option(option, info["options"])
			if not error.is_empty():
				return error
	return ""


static func _read_option(from: Variant, options: Array) -> String:
	if not from is Dictionary or not from.get("key") is String or from["key"].is_empty():
		return "One of its options has no \"key\"."
	var key: String = from["key"]
	var option: Dictionary = {"key": key, "type": str(from.get("type", "")), 
		"label": str(from.get("label", key.capitalize())), "help": str(from.get("help", ""))}
	for other: Dictionary in options:
		if other["key"] == key:
			return "It has two options called \"%s\"." % key
	var default: Variant = from.get("default")
	var fits: bool = false
	match option["type"]:
		"toggle":
			fits = default is bool
		"text":
			fits = default is String
		"slider":
			for limit: String in ["min", "max", "step"]:
				var value: Variant = from.get(limit, 0.0 if limit == "min" else 1.0 if limit == "max" else 0.01)
				if not value is float:
					return "The \"%s\" of its option \"%s\" is not a number." % [limit, key]
				option[limit] = value
			fits = default is float and option["step"] > 0.0 and default >= option["min"] and default <= option["max"]
		"choice":
			option["choices"] = []
			if from.get("choices") is Array:
				for choice: Variant in from["choices"]:
					option["choices"].append(str(choice))
			fits = default in option["choices"]
		_:
			return "The \"type\" of its option \"%s\" has to be one of: %s." % [key, ", ".join(OPTION_TYPES)]
	if not fits:
		return "The \"default\" of its option \"%s\" doesn't fit." % key
	option["default"] = default
	options.append(option)
	return ""

#endregion


#region What mods use, through mod.gd

func get_mod(id: String) -> Mod:
	var entry: Entry = entries.get(id)
	return entry.node if entry and is_instance_valid(entry.node) else null


func get_option(id: String, key: String) -> Variant:
	var entry: Entry = entries.get(id)
	var option: Dictionary = _find_option(entry, key)
	if option.is_empty():
		push_error("%s has no option \"%s\"" % [id, key])
		return null
	var value: Variant = entry.options.get(key)
	return value if _option_fits(option, value) else option["default"]


func set_option(id: String, key: String, value: Variant) -> void :
	var entry: Entry = entries.get(id)
	var option: Dictionary = _find_option(entry, key)
	if value is int:
		value = float(value)
	if option.is_empty() or not _option_fits(option, value):
		push_error("%s can't set the option \"%s\" to %s" % [id, key, value])
		return
	if get_option(id, key) == value:
		return
	entry.options[key] = value
	_queue_save()
	if is_instance_valid(entry.node):
		entry.node._option_changed(key, value)


func data_file(id: String) -> String:
	return DATA_FOLDER.path_join(id + ".cfg")


func add_button(action: StringName, icon: Texture2D, pressed: Callable, key: Key) -> void :
	remove_button(action)
	_buttons[action] = {&"pressed": pressed, &"lit": false, &"shown": true}
	InputMap.add_action(action)
	if key != KEY_NONE:
		var event: = InputEventKey.new()
		event.physical_keycode = key
		InputMap.action_add_event(action, event)
	TouchControls.add_mod_button(action, icon)


func remove_button(action: StringName) -> void :
	if _buttons.erase(action):
		TouchControls.remove_mod_button(action)
		InputMap.erase_action(action)


func put_button_right(action: StringName, on_right: bool) -> void :
	if _buttons.has(action):
		TouchControls.put_mod_button_right(action, on_right)


func set_button(action: StringName, what: StringName, value: bool) -> void :
	if _buttons.has(action):
		_buttons[action][what] = value


func is_button(action: StringName, what: StringName) -> bool:
	return _buttons.has(action) and _buttons[action][what]


func is_in_level() -> bool:
	return not LevelLoader.is_loading and LevelLoader.current_level != LevelLoader.LevelName.MENU_SCREEN_BACKGROUND


func toast(text: String) -> void :
	if not _toast:
		var layer: = CanvasLayer.new()
		layer.layer = 95
		add_child(layer)
		_toast = Label.new()
		_toast.theme = MENU_THEME
		_toast.add_theme_stylebox_override(&"normal", MENU_THEME.get_stylebox(&"normal", &"Button"))
		_toast.add_theme_color_override(&"font_color", MENU_THEME.get_color(&"font_color", &"Button"))
		_toast.add_theme_font_override(&"font", MENU_THEME.get_font(&"font", &"Button"))
		_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(_toast)
	var screen: Vector2 = get_viewport().get_visible_rect().size
	_toast.text = text
	_toast.scale = Vector2.ONE * MobilePlatform.ui_scale_for(minf(screen.x, screen.y))
	_toast.reset_size()
	_toast.position = Vector2((screen.x - _toast.size.x * _toast.scale.x) * 0.5, screen.y * 0.04).round()
	_toast.modulate.a = 1.0
	_toast.show()
	if _toast_tween:
		_toast_tween.kill()
	_toast_tween = create_tween().set_ignore_time_scale()
	_toast_tween.tween_interval(TOAST_SECONDS)
	_toast_tween.tween_property(_toast, ^"modulate:a", 0.0, 0.4)
	_toast_tween.tween_callback(_toast.hide)

#endregion


#region Running

## Starts and stops mods until exactly those run that are on and have everything they need.
func _sync() -> void :
	var wanted: Array[Entry] = []
	var seen: Dictionary = {}
	for id: String in entries:
		if not entries[id].failed:
			entries[id].problem = ""
	if entries.values().all(func(entry: Entry) -> bool: return not entry.enabled):
		held_back = false
	if not held_back:
		for id: String in entries:
			_visit(id, wanted, seen)
	for i: int in range(_order.size() - 1, -1, -1):
		if not _order[i] in wanted:
			_stop(_order[i])
	for entry: Entry in wanted:
		if not entry in _order:
			_start(entry)
	_mark_running(true)
	changed.emit()


## Puts a mod behind the ones it needs. Two that need each other never start.
func _visit(id: String, wanted: Array[Entry], seen: Dictionary) -> bool:
	if seen.has(id):
		return seen[id]
	seen[id] = false
	var entry: Entry = entries.get(id)
	if not entry or not entry.enabled or entry.failed:
		return false
	for needed: String in entry.info["requires"]:
		if not _visit(needed, wanted, seen):
			var other: Entry = entries.get(needed)
			entry.problem = "Needs %s, which isn't %s." % [other.info["name"] if other else "\"%s\"" % needed, "running" if other else "installed"]
			return false
	wanted.append(entry)
	seen[id] = true
	return true


func _start(entry: Entry) -> void :
	_catcher.starting = entry.id
	for needed: String in entry.info["requires"]:
		if not get_mod(needed):
			_fail(entry, "Needs %s, which didn't start." % entries[needed].info["name"])
			return
	var script: = ResourceLoader.load(entry.folder.path_join(entry.info["main"])) as GDScript
	if not script or not script.can_instantiate():
		_fail(entry, "Its script has mistakes in it.")
		return
	var made: Variant = script.new()
	if not made is Mod:
		if made is Node:
			made.free()
		_fail(entry, "Its script doesn't extend Mod.")
		return
	var node: Mod = made
	node.name = entry.id
	node.info = entry.info
	node.folder = entry.folder
	if node.process_mode == PROCESS_MODE_INHERIT:
		node.process_mode = PROCESS_MODE_PAUSABLE
	entry.node = node
	_order.append(entry)
	_mark_running(true)
	add_child(node)
	node._mod_enabled()
	if LevelLoader.current_status and is_instance_valid(LevelLoader.current_status.scene):
		_tell_level(node, LevelLoader.current_status.scene)
	_catcher.starting = ""
	_mark_running(true)


func _stop(entry: Entry) -> void :
	_order.erase(entry)
	if is_instance_valid(entry.node):
		entry.node._mod_disabled()
		entry.node._undo()
		remove_child(entry.node)
		entry.node.queue_free()
	entry.node = null


func _fail(entry: Entry, problem: String) -> void :
	entry.problem = problem
	entry.failed = true
	_catcher.starting = ""


func _on_level_loaded(level: Node) -> void :
	for entry: Entry in _order.duplicate():
		if is_instance_valid(entry.node):
			_tell_level(entry.node, level)


func _tell_level(node: Mod, level: Node) -> void :
	if LevelLoader.current_level == LevelLoader.LevelName.MENU_SCREEN_BACKGROUND:
		node._title_opened(level)
		return
	node._level_started(level)
	var player: Player = Global.get_player()
	if not is_instance_valid(player):
		return
	if not player.is_node_ready():
		await player.ready
	if is_instance_valid(node) and is_instance_valid(player):
		node._player_ready(player)


func _mark_running(running: bool) -> void :
	if running and not _order.is_empty():
		var mark: FileAccess = FileAccess.open(RUNNING_PATH, FileAccess.WRITE)
		if mark:
			mark.store_string(_catcher.starting)
	elif not held_back and FileAccess.file_exists(RUNNING_PATH):
		DirAccess.remove_absolute(RUNNING_PATH)


func _add_error(where: String, starting: String, text: String) -> void :
	for entry: Entry in entries.values():
		if (where.begins_with(entry.folder + "/") or (where.is_empty() and entry.id == starting)) and entry.errors.size() < MAX_ERRORS:
			var line: String = where.trim_prefix(entry.folder + "/") + ": " + text if where else text
			if not line in entry.errors:
				entry.errors.append(line)

#endregion


#region Files

func _load_config() -> void :
	var config: = ConfigFile.new()
	config.load(CONFIG_PATH)
	var folders: Dictionary = config.get_value("mods", "folders", {})
	var enabled: Array = config.get_value("mods", "enabled", [])
	for id: String in folders:
		var entry: Entry = _read_entry(id, FOLDER.path_join(folders[id]))
		if entry:
			entry.enabled = id in enabled
			entry.options = config.get_value("options", id, {})
			entries[id] = entry
	# Left over if the game was closed in the middle of installing.
	for folder: String in DirAccess.get_directories_at(FOLDER) if DirAccess.dir_exists_absolute(FOLDER) else PackedStringArray():
		if not folder in folders.values():
			_delete(FOLDER.path_join(folder))


var _save_queued: bool = false

## Sliders change many times a second.
func _queue_save() -> void :
	if _save_queued:
		return
	_save_queued = true
	await get_tree().create_timer(0.5, true, false, true).timeout
	_save_config()


func _save_config() -> void :
	_save_queued = false
	var config: = ConfigFile.new()
	var folders: Dictionary = {}
	var enabled: Array = []
	for entry: Entry in entries.values():
		folders[entry.id] = entry.folder.get_file()
		if entry.enabled:
			enabled.append(entry.id)
		if not entry.options.is_empty():
			config.set_value("options", entry.id, entry.options)
	config.set_value("mods", "folders", folders)
	config.set_value("mods", "enabled", enabled)
	var error: Error = config.save(CONFIG_PATH)
	if error != OK:
		push_warning("Couldn't write %s: %s" % [CONFIG_PATH, error_string(error)])


func _read_entry(id: String, folder: String) -> Entry:
	var entry: = Entry.new()
	entry.id = id
	entry.folder = folder
	var error: String = read_manifest(FileAccess.get_file_as_string(folder.path_join("mod.json")), entry.info)
	if not error.is_empty() or entry.info["id"] != id:
		push_warning("Skipping %s: %s" % [folder, error])
		return null
	var icon: String = folder.path_join(entry.info["icon"])
	if FileAccess.file_exists(icon):
		entry.icon = _make_icon(FileAccess.get_file_as_bytes(icon))
	return entry


func _extract(prefix: String, folder: String) -> String:
	var zip: = ZIPReader.new()
	if zip.open(INCOMING_PATH) != OK:
		return "The zip file could not be opened again."
	var total: int = 0
	for path: String in zip.get_files():
		if not path.begins_with(prefix) or path.ends_with("/"):
			continue
		var inner: String = path.trim_prefix(prefix)
		if inner.is_absolute_path() or inner.contains("\\") or inner.contains(":") or ".." in inner.split("/"):
			return "It has a file with a forbidden name: " + inner
		var bytes: PackedByteArray = zip.read_file(path)
		total += bytes.size()
		if total > MAX_BYTES:
			return "It is too big."
		var target: String = folder.path_join(inner)
		DirAccess.make_dir_recursive_absolute(target.get_base_dir())
		var out: FileAccess = FileAccess.open(target, FileAccess.WRITE)
		if not out or not out.store_buffer(bytes):
			return "There may not be enough free storage."
	return ""


static func _make_icon(bytes: PackedByteArray) -> Texture2D:
	var image: = Image.new()
	var error: Error = ERR_FILE_UNRECOGNIZED
	if bytes.size() > 12:
		if bytes[0] == 0x89:
			error = image.load_png_from_buffer(bytes)
		elif bytes[0] == 0xFF:
			error = image.load_jpg_from_buffer(bytes)
		elif bytes.slice(8, 12).get_string_from_ascii() == "WEBP":
			error = image.load_webp_from_buffer(bytes)
	if error != OK or image.is_empty():
		return null
	var longest: int = maxi(image.get_width(), image.get_height())
	if longest > MAX_ICON:
		image.resize(maxi(image.get_width() * MAX_ICON / longest, 1), maxi(image.get_height() * MAX_ICON / longest, 1), Image.INTERPOLATE_LANCZOS)
	return ImageTexture.create_from_image(image)


static func _delete(folder: String) -> void :
	if not folder.begins_with(FOLDER + "/") or not DirAccess.dir_exists_absolute(folder):
		return
	var dir: = DirAccess.open(folder)
	dir.include_hidden = true
	for sub: String in dir.get_directories():
		_delete(folder.path_join(sub))
	for file: String in dir.get_files():
		dir.remove(file)
	DirAccess.remove_absolute(folder)


static func _find_option(entry: Entry, key: String) -> Dictionary:
	if entry:
		for option: Dictionary in entry.info["options"]:
			if option["key"] == key:
				return option
	return {}


static func _option_fits(option: Dictionary, value: Variant) -> bool:
	match option["type"]:
		"slider":
			return value is float and value >= option["min"] and value <= option["max"]
		"choice":
			return value in option["choices"]
	return typeof(value) == typeof(option["default"])

#endregion
