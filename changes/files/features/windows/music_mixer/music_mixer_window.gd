@tool
class_name MusicMixerWindow
extends WindowControl


func _apply_touch_layout() -> void :
	var background: Control = $ShakeContainer / Panel / MarginContainer / ColorRect
	background.custom_minimum_size = Vector2(340.0, 180.0)
	_touch_open_size = Vector2(440.0, 360.0)
