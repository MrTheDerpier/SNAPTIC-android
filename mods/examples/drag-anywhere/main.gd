extends Mod
## The game can already do this, but only allows it after a certain place in the level.


func _player_ready(player: Player) -> void :
	player.can_mouse_drag = true
