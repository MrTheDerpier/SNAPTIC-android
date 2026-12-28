class_name Mod
extends Node
## Base class of every mod. The main script of a mod extends this, and the game runs it as a node for as
## long as the mod is on, so _process, _physics_process and _input work like anywhere else.
##
## Mods are only switched on and off in the title screen, never in the middle of a level.

## Everything from mod.json.
var info: Dictionary = {}
## Where the mod's own files are. Use file() to get a path inside of it.
var folder: String = ""

var _changes: Array[Array] = []
var _replaced: Array[Array] = []
var _buttons: Array[StringName] = []
var _saved: ConfigFile



#region For mods to override

## The mod was switched on, or the game started with it on.
func _mod_enabled() -> void :
	pass


## The mod is about to be switched off. Undo what the helpers below don't undo by themselves.
func _mod_disabled() -> void :
	pass


## The title screen is there. [param level] is the scene behind it.
func _title_opened(_level: Node) -> void :
	pass


## A level was loaded. Also called when the same level is loaded again.
func _level_started(_level: Node) -> void :
	pass


## The player of a new level is ready to be used. Every level has its own.
func _player_ready(_player: Player) -> void :
	pass


## The user changed one of the options from mod.json.
func _option_changed(_key: String, _value: Variant) -> void :
	pass

#endregion


#region Helpers

## What the user chose for an option from mod.json. A bool, float or String.
func option(key: String) -> Variant:
	return Mods.get_option(info.get("id", ""), key)


func set_option(key: String, value: Variant) -> void :
	Mods.set_option(info.get("id", ""), key, value)


## Path of a file in the mod.
func file(path: String) -> String:
	return folder.path_join(path)


## Loads a png, jpg, webp or svg.
func texture(path: String) -> Texture2D:
	var image: Image = Image.load_from_file(file(path))
	return ImageTexture.create_from_image(image) if image else null


## Loads an ogg, mp3 or wav.
func sound(path: String) -> AudioStream:
	match path.get_extension().to_lower():
		"ogg":
			return AudioStreamOggVorbis.load_from_file(file(path))
		"mp3":
			return AudioStreamMP3.load_from_file(file(path))
		"wav":
			return AudioStreamWAV.load_from_file(file(path))
	push_error("Not an ogg, mp3 or wav: " + file(path))
	return null


## Loads a glb or gltf. The result isn't in the game yet, so add it somewhere.
func model(path: String) -> Node3D:
	var document: = GLTFDocument.new()
	var state: = GLTFState.new()
	var error: Error = document.append_from_file(file(path), state)
	if error != OK:
		push_error("Could not load %s: %s" % [file(path), error_string(error)])
		return null
	return document.generate_scene(state) as Node3D


## Loads a scene, script or resource made of text (tscn, gd, tres, gdshader).
func resource(path: String) -> Resource:
	return ResourceLoader.load(file(path))


## Sets a property now and puts the old value back when the mod is switched off. For things that outlive
## a level, like Engine and resources. The path can go deeper, as in "position:y".
func change(object: Object, property: NodePath, value: Variant) -> void :
	var known: bool = false
	for old: Array in _changes:
		known = known or (old[0] == object.get_instance_id() and old[1] == property)
	if not known:
		_changes.append([object.get_instance_id(), property, object.get_indexed(property), object as RefCounted])
	object.set_indexed(property, value)


## Everything that loads [param path] (a res:// file of the game) from now on gets [param with] instead.
## Call it in _mod_enabled. What is already loaded keeps the original.
func replace_resource(path: String, with: Resource) -> void :
	var original: Resource = ResourceLoader.load(path)
	if not original or not with:
		push_error("Could not replace " + path)
		return
	_replaced.append([path, original, with])
	with.take_over_path(path)


## Adds a button to the touch controls, and returns the name of its input action. [param icon] should be
## white on transparent. [param key] does the same on a keyboard.
func add_button(button: String, icon: Texture2D, pressed: Callable = Callable(), key: Key = KEY_NONE) -> StringName:
	var action: StringName = StringName("mod_%s_%s" % [info.get("id", ""), button])
	_buttons.append(action)
	Mods.add_button(action, icon, pressed, key)
	return action


## Puts a button next to the marble button instead of in the top left, for things that are needed in the middle of
## the action. Three fit there, for all mods together. Any more stay in the top left. Since version 1.16.
func put_button_right(action: StringName, on_right: bool = true) -> void :
	Mods.put_button_right(action, on_right)


## Makes a button look pressed, to show that something is on.
func light_button(action: StringName, lit: bool) -> void :
	Mods.set_button(action, &"lit", lit)


func show_button(action: StringName, shown: bool) -> void :
	Mods.set_button(action, &"shown", shown)


## Shows a short message at the top of the screen.
func toast(text: String) -> void :
	Mods.toast(text)


## Remembers something until the mod is uninstalled. For any type except objects.
func save_value(key: String, value: Variant) -> void :
	_open_saved()
	_saved.set_value("saved", key, value)
	DirAccess.make_dir_recursive_absolute(Mods.DATA_FOLDER)
	_saved.save(Mods.data_file(info.get("id", "")))


func load_value(key: String, default: Variant = null) -> Variant:
	_open_saved()
	return _saved.get_value("saved", key, default)


## Whether another mod is on. List it under "requires" if this one can't do without.
func is_mod_on(id: String) -> bool:
	return Mods.get_mod(id) != null

#endregion


func _open_saved() -> void :
	if not _saved:
		_saved = ConfigFile.new()
		_saved.load(Mods.data_file(info.get("id", "")))


func _undo() -> void :
	for action: StringName in _buttons:
		Mods.remove_button(action)
	_changes.reverse()
	for old: Array in _changes:
		var object: Object = instance_from_id(old[0])
		if is_instance_valid(object):
			object.set_indexed(old[1], old[2])
	_replaced.reverse()
	for entry: Array in _replaced:
		(entry[1] as Resource).take_over_path(entry[0])
	_buttons.clear()
	_changes.clear()
	_replaced.clear()
