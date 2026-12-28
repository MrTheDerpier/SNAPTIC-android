@tool
extends EditorPlugin

var _cache: DMCache
var _importer: DMImportPlugin
## Counted in _process: Godot cancels anything that awaits when it reloads a script.
var _check_in: int = 10 if OS.has_environment("PORT_CHECK") else -1


func _enter_tree() -> void :
	_cache = DMCache.new()
	Engine.set_meta("DMCache", _cache)
	add_child(_cache)
	_importer = DMImportPlugin.new()
	add_import_plugin(_importer)


func _process(_delta: float) -> void :
	var files: = EditorInterface.get_resource_filesystem()
	if _check_in < 0 or files.is_scanning() or files.get_filesystem() == null:
		return
	_check_in -= 1
	if _check_in < 0:
		_check_project()


func _exit_tree() -> void :
	remove_import_plugin(_importer)
	_importer = null
	Engine.remove_meta("DMCache")
	_cache.queue_free()


## Build-time validation: compiles every script and loads every scene without running the game.
func _check_project() -> void :
	var bad: int = 0
	var seen: int = 0
	var stack: Array[String] = ["res://"]
	while not stack.is_empty():
		var dir: String = stack.pop_back()
		for sub: String in DirAccess.get_directories_at(dir):
			if not sub.begins_with(".") and not dir.path_join(sub) in ["res://build", "res://script_templates"]:
				stack.append(dir.path_join(sub))
		if dir.begins_with("res://addons") and not dir.contains("dialogue_manager") and not dir.contains("godot_retro"):
			continue
		for file: String in DirAccess.get_files_at(dir):
			var path: String = dir.path_join(file)
			if not file.get_extension() in ["gd", "tscn", "scn", "tres", "gdshader", "glsl", "dialogue", "svg"]:
				continue
			if file == "mirraxis_old.tscn":
				continue
			seen += 1
			var resource: Resource = ResourceLoader.load(path)
			if resource == null:
				bad += 1
				print("PORT_CHECK FAILED ", path)
			elif resource is GDScript and not (resource as GDScript).can_instantiate() and not (resource as GDScript).is_abstract():
				if (resource as GDScript).is_tool():
					bad += 1
					print("PORT_CHECK NOT COMPILED ", path)
	print("PORT_CHECK done: ", seen, " files, ", bad, " bad")
	get_tree().quit(0 if bad == 0 else 1)
