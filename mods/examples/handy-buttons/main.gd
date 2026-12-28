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


func _go_back() -> void :
	var player: Player = Global.get_player()
	if not option("checkpoint") or not is_instance_valid(player):
		return
	var saver: CheckpointSaver = player.checkpoint_saver
	var target: Vector3 = _start
	if saver.last_touched_checkpoint:
		target = saver.get_respawn_position(player.get_current_body().global_position)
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
