extends Mod
## Walking and jumping take their gravity from movement configs, the marble is a rigid body with its own.

var _modifier: MovementModifier = MovementModifier.new()
var _configs: Array[MovementConfig] = []
var _marble_scale: float = 1.0


func _mod_disabled() -> void :
	# The configs are resources and stay loaded, so the modifier has to go.
	for config: MovementConfig in _configs:
		config.movement_modifiers.erase(_modifier)


func _player_ready(player: Player) -> void :
	for config: MovementConfig in player.velocity_component.movement_configs:
		if not _modifier in config.movement_modifiers:
			config.movement_modifiers.append(_modifier)
			_configs.append(config)
	_marble_scale = player.marble._rest_gravity_scale
	_apply()


func _option_changed(_key: String, _value: Variant) -> void :
	_apply()


func _apply() -> void :
	_modifier.gravity_scale = option("gravity")
	var player: Player = Global.get_player()
	if is_instance_valid(player) and player.is_node_ready():
		player.marble._rest_gravity_scale = _marble_scale * (option("gravity") if option("marble") else 1.0)
