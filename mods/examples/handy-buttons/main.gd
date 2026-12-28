extends Mod

var _slow: StringName
var _checkpoint: StringName
var _mosh: StringName
var _is_slow: bool = false
var _start: Vector3


func _mod_enabled() -> void :
	_slow = add_button("slow", texture("slow.png"), _toggle_slow, KEY_1)
	_checkpoint = add_button("checkpoint", texture("checkpoint.png"), _go_back, KEY_2)
	_mosh = add_button("mosh", texture("mosh.png"), _datamosh, KEY_3)
	_show_buttons()


func _title_opened(_level: Node) -> void :
	_set_slow(false)


func _player_ready(player: Player) -> void :
	_start = player.characterbody.global_position
	_set_slow(false)
	player.health.damageable = not option("god")
	player.health.killable = not option("god")


func _option_changed(_key: String, _value: Variant) -> void :
	_show_buttons()


func _show_buttons() -> void :
	show_button(_slow, option("slow"))
	show_button(_checkpoint, option("checkpoint"))
	show_button(_mosh, option("mosh"))


func _toggle_slow() -> void :
	if option("slow"):
		_set_slow(not _is_slow)


func _set_slow(slow: bool) -> void :
	_is_slow = slow
	change(Engine, ^"time_scale", option("speed") if slow else 1.0)
	light_button(_slow, slow)


## After Respawn in the pause menu, the game hides Anon, waits a moment and then kills them. That can't happen with "Can't die" on,
## and Anon would stay invisible forever.
func _physics_process(_delta: float) -> void :
	var player: Player = Global.get_player()
	if not is_instance_valid(player) or not player.is_node_ready() or player.health.killable:
		return
	var state: State = player.movement_state_machine.current_state
	if state and state.name == &"Cooked" and state.get(&"_t") > state.get(&"duration"):
		_respawn(player)


## Dies for real, whatever the options say. The game does the rest.
func _respawn(player: Player) -> void :
	var health: Health = player.health
	var damageable: bool = health.damageable
	var killable: bool = health.killable
	health.damageable = true
	health.killable = true
	health.kill()
	health.damageable = damageable
	health.killable = killable


func _go_back() -> void :
	var player: Player = Global.get_player()
	if not option("checkpoint") or not is_instance_valid(player) or not player.is_node_ready():
		return
	var state: State = player.movement_state_machine.current_state
	if state is PlayerRespawningState:
		# Already on the way there.
		return
	if state and state.name == &"Cooked":
		_respawn(player)
		return
	var saver: CheckpointSaver = player.checkpoint_saver
	var target: Vector3 = _start
	if saver.last_touched_checkpoint:
		target = saver.get_respawn_position(player.get_current_body().global_position)
	target += Vector3.UP * player.get_ground_offset()
	player.velocity_component.teleport_entity(Transform3D(Basis.IDENTITY, target), Vector3.ZERO)
	player.cut_camera_here()
	toast("Back to the last checkpoint")


func _datamosh() -> void :
	if not option("mosh"):
		return
	if Settings.datamosh_enabled and TheoraMoshEffect.instance:
		TheoraMoshEffect.instance.mosh(0.4)
	else:
		toast("Datamoshing is off in the options")
