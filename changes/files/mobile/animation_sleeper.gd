class_name AnimationSleeper
extends Node
## Mobile only. Every character, planet and floating icon in the level plays its idle animation all
## the time, up to kilometres away. Loops that nobody can see stand still here, and jump to where
## they would have been before they can be seen again.

## Nothing this close to the player stands still, seen or not: planets can be stood on.
const NEAR_DISTANCE: float = 60.0
## Moving this far since the last full pass (running, or a teleport) checks everything at once.
const FULL_PASS_DISTANCE: float = 6.0
const CHECKS_PER_FRAME: int = 2

class _Loop:
	var player: AnimationPlayer
	var root: Node3D
	var shapes: Array[GeometryInstance3D] = []
	## The animation that was stopped, and when.
	var asleep: StringName = &""
	var since: float = 0.0

var culler: FogCuller

var _loops: Array[_Loop] = []
var _clock: float = 0.0
var _cursor: int = 0
var _last_focus: Vector3 = Vector3.INF


func _ready() -> void :
	# After the player and camera have moved for this frame.
	process_priority = 900000
	LevelLoader.scene_loaded.connect(_watch)


func _watch(level: Node) -> void :
	_loops.clear()
	_last_focus = Vector3.INF
	for player: AnimationPlayer in level.find_children("*", "AnimationPlayer", true, false):
		var loop: = _Loop.new()
		loop.player = player
		loop.root = player.get_node_or_null(player.root_node) as Node3D
		if not loop.root or _belongs_to_player(player)\
		or player.callback_mode_process != AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE:
			continue
		loop.shapes.assign(loop.root.find_children("*", "GeometryInstance3D", true, false))
		if loop.root is GeometryInstance3D:
			loop.shapes.append(loop.root)
		_loops.append(loop)
		player.tree_exiting.connect(_loops.erase.bind(loop), CONNECT_ONE_SHOT)


func _belongs_to_player(node: Node) -> bool:
	while node:
		if node is Player:
			return true
		node = node.get_parent()
	return false


func _process(delta: float) -> void :
	_clock += delta
	if _loops.is_empty() or LevelLoader.is_loading or not is_instance_valid(culler) or not culler.is_done():
		return
	var player: Player = Global.get_player()
	if not is_instance_valid(player) or not player.is_node_ready():
		return
	var camera: Camera3D = culler.view.get_camera_3d()
	if not camera:
		return
	var focus: Vector3 = player.get_current_body().global_position
	# The culler has not seen this frame's camera yet. What it knows still holds after small moves.
	var jumped: bool = camera.global_position.distance_to(culler.get_sorted_from()) > FogCuller.SORT_DISTANCE * 2.0
	if jumped or focus.distance_to(_last_focus) > FULL_PASS_DISTANCE or not _last_focus.is_finite():
		_last_focus = focus
		for loop: _Loop in _loops:
			_update(loop, focus, jumped)
		return
	for loop: _Loop in _loops:
		# The game started something else on it.
		if loop.asleep and loop.player.current_animation != loop.asleep:
			_wake(loop)
	for i: int in mini(CHECKS_PER_FRAME, _loops.size()):
		_cursor = (_cursor + 1) % _loops.size()
		_update(_loops[_cursor], focus, false)


func _update(loop: _Loop, focus: Vector3, jumped: bool) -> void :
	var can_sleep: bool = not jumped and _is_loop(loop) and _is_unseen(loop, focus)
	if loop.asleep and not can_sleep:
		_wake(loop)
	elif can_sleep and not loop.asleep:
		loop.asleep = loop.player.current_animation
		loop.since = _clock
		loop.player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL


func _wake(loop: _Loop) -> void :
	loop.player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	if loop.player.current_animation == loop.asleep:
		loop.player.advance(_clock - loop.since)
	loop.asleep = &""


## Something is waiting for animations that end, and ones that call methods or play sounds do more
## than move things.
func _is_loop(loop: _Loop) -> bool:
	if loop.asleep:
		return loop.player.current_animation == loop.asleep
	if not loop.player.is_playing() or loop.player.get_queue().size() > 0:
		return false
	var animation: Animation = loop.player.get_animation(loop.player.current_animation)
	if animation.loop_mode == Animation.LOOP_NONE:
		return false
	for i: int in animation.get_track_count():
		if animation.track_get_type(i) in [Animation.TYPE_METHOD, Animation.TYPE_AUDIO, Animation.TYPE_ANIMATION]:
			return false
	return true


func _is_unseen(loop: _Loop, focus: Vector3) -> bool:
	if loop.root.global_position.distance_to(focus) < NEAR_DISTANCE:
		return false
	for shape: Variant in loop.shapes:
		if not is_instance_valid(shape):
			continue
		if not culler.is_out_of_sight(shape):
			return false
		var bounds: AABB = shape.global_transform * shape.get_aabb()
		if bounds.grow(NEAR_DISTANCE).has_point(focus):
			return false
	return true


func asleep_count() -> int:
	return _loops.filter(func(loop: _Loop) -> bool: return loop.asleep != &"").size()
