@tool
class_name WelcomeWindow
extends WindowControl


func _apply_touch_layout() -> void :
	var background: Control = $ShakeContainer / Panel / MarginContainer / ColorRect
	background.custom_minimum_size = Vector2(300.0, 180.0)
	_touch_open_size = Vector2(520.0, 510.0)
