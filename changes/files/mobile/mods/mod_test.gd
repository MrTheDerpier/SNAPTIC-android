extends Node
## Tries out a mod without anybody playing. Only in debug builds, started by mods/mod.py test.
## Installs it, plays a level, presses all of its buttons, changes all options and switches it off again.

var _bad: int = 0


func _ready() -> void :
	_run()


func _say(text: String, bad: bool = false) -> void :
	_bad += int(bad)
	print("MOD_TEST ", "BAD " if bad else "", text)


func _run() -> void :
	get_tree().create_timer(float(OS.get_environment("SNAPTIC_MOD_TIMEOUT")), true, false, true).timeout.connect(func() -> void :
		_say("took too long", true)
		_end())
	await _level_there()
	var last: String = ""
	for path: String in OS.get_environment("SNAPTIC_MOD_TEST").split("\n", false):
		var package: Mods.Package = Mods.inspect(path)
		var error: String = package.error if package.error else Mods.install(package)
		if error:
			_say(path + ": " + error, true)
			_end()
			return
		last = package.info["id"]
	var entry: Mods.Entry = Mods.entries[last]
	_say("installed %s, icon %s" % [last, "found" if entry.icon else "missing"], not entry.icon)
	await _wait(0.5)
	if not entry.node:
		_say("didn't start: " + entry.problem, true)
		_say_errors(entry)
		_end()
		return
	_say("started")

	var level: String = OS.get_environment("SNAPTIC_MOD_LEVEL").to_upper()
	if level:
		LevelLoader.load_level(LevelLoader.LevelName[level])
		await _level_there()
		_say("level %s, player %s" % [level, "there" if Global.get_player() else "missing"])
		await _wait(2.0)
		for action: StringName in Mods._buttons.keys():
			for i: int in 2:
				_say("button " + action)
				Input.action_press(action)
				var event: = InputEventAction.new()
				event.action = action
				event.pressed = true
				Input.parse_input_event(event)
				await _wait(0.5)
				Input.action_release(action)
	for option: Dictionary in entry.info["options"]:
		var values: Array = {"toggle": [true, false], "slider": [option.get("min"), option.get("max")], 
			"choice": option.get("choices"), "text": ["", "test"]}[option["type"]]
		for value: Variant in values:
			_say("option %s = %s" % [option["key"], value])
			Mods.set_option(last, option["key"], value)
			await _wait(0.3)
	if level:
		LevelLoader.load_level(LevelLoader.LevelName.MENU_SCREEN_BACKGROUND)
		await _level_there()
	_say_errors(entry)
	Mods.set_enabled(last, false)
	await _wait(0.5)
	_say("switched off")
	_say_errors(entry)
	_end()


func _say_errors(entry: Mods.Entry) -> void :
	for error: String in entry.errors:
		_say(error, true)


func _end() -> void :
	_say("done, %d bad" % _bad)
	get_tree().quit(int(_bad > 0))


func _wait(seconds: float) -> void :
	await get_tree().create_timer(seconds, true, false, true).timeout


func _level_there() -> void :
	await _wait(0.1)
	while LevelLoader.is_loading or UILoader.is_loading:
		await _wait(0.1)
	await _wait(0.5)
