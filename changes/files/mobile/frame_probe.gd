class_name FrameProbe
extends Node
## Calls back at the very start or very end of each process and physics step, for the meter.

var on_process: Callable
var on_physics: Callable


static func make(priority: int, process_call: Callable, physics_call: Callable) -> FrameProbe:
	var probe: = FrameProbe.new()
	probe.process_mode = Node.PROCESS_MODE_ALWAYS
	probe.process_priority = priority
	probe.process_physics_priority = priority
	probe.on_process = process_call
	probe.on_physics = physics_call
	return probe


func _process(_delta: float) -> void :
	on_process.call()


func _physics_process(_delta: float) -> void :
	on_physics.call()
