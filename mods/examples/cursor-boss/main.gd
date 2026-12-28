extends Mod
## Starts and ends the fights, takes the player to the arena and back, and keeps the scores. The cursor
## itself is in boss.gd, and the arena in arena.gd.

const Boss = preload("boss.gd")
const Arena = preload("arena.gd")
const Hud = preload("hud.gd")
const Pet = preload("pet.gd")

const PACE: Dictionary[String, float] = {"Slow": 0.75, "Normal": 1.0, "Gamer": 1.35}
const SURPRISE_AFTER: float = 50.0
const SOUNDS: Array[StringName] = [&"alert", &"press", &"click", &"woosh", &"stuck", &"bop", &"hurt", &"tick", &"thud", &"laugh", &"win"]

var _button: StringName
var _level: Node
var _boss: Boss
var _arena: Arena
## Where the player was before the fight: the place of the feet, and which way the camera looked.
var _home: Vector3
var _home_view: Basis
## Seconds until going back, or less than zero.
var _return_in: float = -1.0
var _pet: Pet
var _hud: Hud
var _speaker: AudioStreamPlayer
var _music: AudioStreamPlayer
## The level's own music, while it has to be quiet.
var _paused_music: AudioStreamPlayer
var _sounds: Dictionary[StringName, AudioStream] = {}
var _skill: String = "Normal"
var _alone: float = 0.0
var _had_surprise: bool = false
var _hint_due: bool = false


#region Called by the game

func _mod_enabled() -> void:
	_button = add_button("fight", texture("button.png"), _on_button, KEY_8)
	for key: StringName in SOUNDS:
		_sounds[key] = sound("sounds/%s.wav" % key)
	_speaker = AudioStreamPlayer.new()
	var mixer: = AudioStreamPolyphonic.new()
	mixer.polyphony = 12
	_speaker.stream = mixer
	_speaker.bus = AudioManager.SFX_BUS
	add_child(_speaker)

	_music = AudioStreamPlayer.new()
	var song: AudioStreamWAV = sound("sounds/music.wav") as AudioStreamWAV
	if song:
		song.loop_mode = AudioStreamWAV.LOOP_FORWARD
		song.loop_begin = 0
		song.loop_end = int(song.get_length() * song.mix_rate)
	_music.stream = song
	_music.bus = AudioManager.MUSIC_BUS
	_music.volume_db = -7.0
	add_child(_music)

	var layer: = CanvasLayer.new()
	layer.layer = 40
	add_child(layer)
	_hud = Hud.new()
	_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_hud)


func _mod_disabled() -> void:
	# Nobody should fall out of the sky.
	if is_instance_valid(_boss) and _boss.is_fighting():
		_boss.send_away()
	_leave_arena()
	_start_over(null)


func _title_opened(_title: Node) -> void:
	_start_over(null)


func _level_started(level: Node) -> void:
	_start_over(level)


func _player_ready(_player: Player) -> void:
	_get_pet()
	_hint_due = load_value("seen", 0) < 3


func _notification(what: int) -> void:
	# The pause menu is drawn below the layer of the bar.
	if _hud and (what == NOTIFICATION_PAUSED or what == NOTIFICATION_UNPAUSED):
		(_hud.get_parent() as CanvasLayer).visible = what == NOTIFICATION_UNPAUSED


func _process(delta: float) -> void:
	# The main level starts with a long intro, and nobody would see it behind that.
	if _hint_due and _is_player_free():
		_hint_due = false
		save_value("seen", load_value("seen", 0) + 1)
		toast("Tap the arrow button to fight the cursor")
	if is_instance_valid(_arena):
		_watch_arena(delta)
		return
	if not option("surprise") or _had_surprise or not is_instance_valid(_level) or is_instance_valid(_boss):
		return
	if not _is_player_free():
		return
	_alone += delta
	if _alone > SURPRISE_AFTER and not _hud.is_covering():
		_begin()

#endregion


#region The fight

## For other mods: the cursor while there is a fight, or null. It has hurt(), can_be_hurt() and get_body_line().
func get_boss() -> Node3D:
	return _boss if is_instance_valid(_boss) and _boss.is_fighting() else null


func _on_button() -> void:
	if _hud.is_covering():
		return
	if is_instance_valid(_boss) and _boss.is_fighting():
		_boss.send_away()
		_end_fight()
		_hud.say("The cursor left\nTap the arrow for a rematch", 2.5)
		_return_in = 0.5
	elif is_instance_valid(_arena):
		# After a fight, for those who don't want to wait.
		_return_in = 0.0
	elif is_instance_valid(_boss):
		return
	elif _is_player_free():
		_begin()
	else:
		toast("Not now")


func _begin() -> void:
	_had_surprise = true
	if option("place") == "Arena":
		_play(&"press", Vector3.ZERO, 0.8)
		_hud.cover("Opening arena.exe...", _enter_arena)
	else:
		_summon()


func _is_player_free() -> bool:
	var player: Player = Global.get_player()
	if not is_instance_valid(player) or not player.is_node_ready() or not player.visible or not player.get_current_body():
		return false
	var state: State = player.movement_state_machine.current_state
	if not state or state.name in Boss.WAIT_STATES:
		return false
	return not (is_instance_valid(CutscenePlayer.instance) and CutscenePlayer.instance.is_covering_screen())


func _summon() -> void:
	var player: Player = Global.get_player()
	if not is_instance_valid(_level) or not is_instance_valid(player):
		return
	_skill = option("skill")
	_boss = Boss.new()
	_boss.max_health = roundi(option("health"))
	_boss.health = _boss.max_health
	var hearts: String = option("lives")
	_boss.lives = -1 if hearts == "Endless" else hearts.to_int()
	_boss.pace = PACE.get(_skill, 1.0)
	_boss.play = _play
	_boss.said.connect(_hud.say)
	_boss.changed.connect(_on_changed)
	_boss.bopped.connect(_on_bopped)
	_boss.beaten.connect(_on_beaten)
	_boss.won.connect(_on_won)
	_boss.lost.connect(_on_lost)
	if is_instance_valid(_arena):
		_boss.wave_reach = 20.0
	_level.add_child(_boss)
	_boss.setup(player, resource("wave.gdshader") as Shader, resource("marker.gdshader") as Shader, resource("select.gdshader") as Shader)
	_hud.open(_boss.health, _boss.lives)
	light_button(_button, true)
	if is_instance_valid(_pet):
		_pet.hide()
	if option("music"):
		_start_music()


func _on_changed() -> void:
	if is_instance_valid(_boss):
		_hud.set_values(_boss.health, _boss.lives, _boss.damage)


func _on_bopped(at: Vector3) -> void:
	# Freezes the picture for a moment, or only makes a sound if the user switched that off.
	Global.trigger_impact(at)


func _on_beaten() -> void:
	_stop_music()


func _on_won() -> void:
	if not is_instance_valid(_boss):
		return
	var seconds: float = _boss.seconds
	var hits: int = _boss.hits
	var wins: int = load_value("wins", 0)
	save_value("wins", wins + 1)
	# More health takes longer, so it gets its own record.
	var key: String = "best_%s_%d" % [_skill.to_lower(), _boss.max_health]
	var best: float = load_value(key, 0.0)
	var note: String = "Best: %s" % _clock(best)
	if best <= 0.0 or seconds < best:
		save_value(key, seconds)
		note = "New best time!"
	if wins == 0:
		note = "The cursor is your pet now" if option("pet") else "First win!"
	if hits == 0:
		note = "Not a scratch!  " + note
	_play(&"win", Vector3.ZERO, 1.0)
	_end_fight()
	_return_in = 4.5
	_hud.say("mouse_cursor.exe was uninstalled in %s\n%s" % [_clock(seconds), note], 5.0)
	if Settings.datamosh_enabled and TheoraMoshEffect.instance:
		TheoraMoshEffect.instance.mosh(0.3)
	var place: Vector3 = _boss.global_position
	_get_pet()
	if is_instance_valid(_pet):
		_pet.global_position = place


func _on_lost() -> void:
	_end_fight()
	_return_in = 3.2
	_hud.say("You were moved to the Recycle Bin\nTap the arrow for a rematch", 4.0)


func _end_fight() -> void:
	_hud.close()
	_stop_music()
	light_button(_button, false)
	_alone = 0.0
	if is_instance_valid(_pet):
		_pet.show()


## The last level is gone, with everything that was in it.
func _start_over(level: Node) -> void:
	if is_instance_valid(_boss) and not _boss.is_queued_for_deletion():
		_boss.queue_free()
	if is_instance_valid(_pet) and not _pet.is_queued_for_deletion():
		_pet.queue_free()
	if is_instance_valid(_arena) and not _arena.is_queued_for_deletion():
		_arena.queue_free()
	_boss = null
	_pet = null
	_arena = null
	_return_in = -1.0
	_level = level
	_alone = 0.0
	_had_surprise = false
	_hint_due = false
	_stop_music()
	light_button(_button, false)
	if _hud:
		_hud.reset()


func _get_pet() -> void:
	if not option("pet") or load_value("wins", 0) < 1 or is_instance_valid(_pet) or not is_instance_valid(_level):
		return
	_pet = Pet.new()
	_level.add_child(_pet)

#endregion


#region The arena

func _enter_arena() -> void:
	# Things can happen while the screen gets covered.
	if not is_instance_valid(_level) or not _is_player_free():
		return
	var player: Player = Global.get_player()
	_home = player.get_current_body().global_position - Vector3.UP * player.get_ground_offset()
	_home_view = CameraRotationController.camera_target_basis
	_return_in = -1.0
	_arena = Arena.new()
	_arena.play = _play
	_level.add_child(_arena)
	_arena.build(resource("floor.gdshader") as Shader, resource("sky.gdshader") as Shader, resource("wall.gdshader") as Shader)
	_put_player(player, _arena.get_spawn(), Basis(Vector3.RIGHT, -0.12))
	_summon()


func _watch_arena(delta: float) -> void:
	if is_instance_valid(_boss) and _boss.is_fighting():
		_arena.show_time(_boss.seconds)
		# Dying brings Anon to a checkpoint of the level, but the fight is here.
		var player: Player = Global.get_player()
		if _is_player_free() and not _arena.has(player.get_current_body().global_position) and not _hud.is_covering():
			_put_player(player, _arena.get_spawn(), CameraRotationController.camera_target_basis)
		return
	if _return_in < 0.0:
		return
	_return_in -= delta
	if _return_in <= 0.0 and not _hud.is_covering():
		_return_in = 0.0
		_hud.cover("Closing arena.exe...", _leave_arena)


func _leave_arena() -> void:
	_return_in = -1.0
	if not is_instance_valid(_arena):
		return
	var player: Player = Global.get_player()
	if is_instance_valid(player) and player.is_node_ready() and player.get_current_body() and _arena.is_near(player.get_current_body().global_position):
		_put_player(player, _home, _home_view)
	if is_instance_valid(_boss):
		_boss.queue_free()
	_boss = null
	_arena.queue_free()
	_arena = null


func _put_player(player: Player, feet: Vector3, view: Basis) -> void:
	player.velocity_component.teleport_entity(Transform3D(Basis.IDENTITY, feet + Vector3.UP * (player.get_ground_offset() + 0.02)), Vector3.ZERO)
	CameraRotationController.camera_target_basis = view
	player.cut_camera_here()

#endregion


#region Sound

func _play(key: StringName, _at: Vector3, pitch: float) -> void:
	var stream: AudioStream = _sounds.get(key)
	if not stream or not _speaker or not _speaker.is_inside_tree():
		return
	if not _speaker.playing:
		_speaker.play()
	var mixer: AudioStreamPlaybackPolyphonic = _speaker.get_stream_playback() as AudioStreamPlaybackPolyphonic
	if mixer:
		mixer.play_stream(stream, 0.0, -4.0, pitch)


func _start_music() -> void:
	_stop_music()
	if not _music.stream:
		return
	var other: LayeredMusicStreamPlayer = AudioManager.get_current_music_player()
	if other and not other.stream_paused:
		other.stream_paused = true
		_paused_music = other
	_music.play()


func _stop_music() -> void:
	if _music:
		_music.stop()
	if is_instance_valid(_paused_music):
		_paused_music.stream_paused = false
	_paused_music = null

#endregion


static func _clock(seconds: float) -> String:
	return "%d:%04.1f" % [int(seconds / 60.0), fmod(seconds, 60.0)]
