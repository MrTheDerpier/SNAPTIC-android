extends RefCounted
## What the rubber and rocket lines do with the player. tick() has to run before the player moves.

const Stroke = preload("stroke.gd")
const ALONE: Array[StringName] = [&"Respawning", &"Cooked", &"BeingDragged", &"Dialogue", &"Locked", &"Noclip"]
const LEAST_BOUNCE: float = 16.0
const MOST_BOUNCE: float = 46.0
const LEAST_MARBLE_BOUNCE: float = 13.0
const COOLDOWN: float = 0.12

var bounce: float = 1.0
var rocket: float = 30.0

## Speed one tick ago. After landing it is gone, and a bounce needs it.
var _before: Vector3 = Vector3.ZERO
var _cooldown: float = 0.0
var _rocket_quiet: float = 0.0
var _wall_hit: Array = []


func watch(player: Player) -> void:
	_before = Vector3.ZERO
	_cooldown = 0.0
	_wall_hit.clear()
	if not player.characterbody.touched_wall.is_connected(_on_touched_wall):
		player.characterbody.touched_wall.connect(_on_touched_wall)


func _on_touched_wall(collider: Variant, normal: Vector3, speed: float) -> void:
	_wall_hit = [_line_of(collider), normal, speed]


func tick(player: Player, delta: float) -> void:
	_cooldown = maxf(_cooldown - delta, 0.0)
	_rocket_quiet = maxf(_rocket_quiet - delta, 0.0)
	var state: State = player.movement_state_machine.current_state
	if state and not state.name in ALONE:
		match player.player_mode:
			Player.PlayerModes.CHARACTERBODY:
				_on_foot(player, state, delta)
			Player.PlayerModes.MARBLE:
				_as_marble(player, delta)
	_wall_hit.clear()
	_before = player.velocity


## Other mods can remove what the player stands on, and something freed only fits in a Variant.
func _line_of(body: Variant) -> Stroke:
	if not is_instance_valid(body) or not body.has_meta(&"doodle"):
		return null
	var line: Variant = body.get_meta(&"doodle")
	return line as Stroke if is_instance_valid(line) else null


func _on_foot(player: Player, state: State, delta: float) -> void:
	var body: PlayerCharacterBody3D = player.characterbody
	if not _wall_hit.is_empty() and is_instance_valid(_wall_hit[0]) and _wall_hit[0].pen == Stroke.Pen.RUBBER and _wall_hit[2] > 4.0 and _cooldown <= 0.0:
		var normal: Vector3 = _wall_hit[1]
		var off: Vector3 = _before.slide(normal) + normal * clampf(float(_wall_hit[2]) * bounce, 9.0, MOST_BOUNCE)
		off.y = maxf(off.y, 9.0 * bounce)
		_launch(player, state, off, _wall_hit[0], body.global_position + Vector3.UP - normal * 0.5)
		return
	if not body.is_on_floor():
		return
	var line: Stroke = _line_of(body.floor_collider)
	if not line:
		return
	var up: Vector3 = body.get_floor_normal()
	if line.pen == Stroke.Pen.RUBBER and _cooldown <= 0.0:
		var speed: float = clampf(-_before.dot(up) * bounce, LEAST_BOUNCE * bounce, MOST_BOUNCE)
		if GameInput.is_action_pressed(&"jump"):
			speed = minf(speed * 1.2, MOST_BOUNCE)
		_launch(player, state, _before.slide(up) + up * speed, line, body.global_position)
	elif line.pen == Stroke.Pen.ROCKET:
		var along: Vector3 = line.direction_at(body.global_position)
		if along.is_zero_approx():
			return
		player.velocity = _push(player.velocity, along, delta)
		_hiss(body.global_position)


func _launch(player: Player, state: State, velocity: Vector3, line: Stroke, at: Vector3) -> void:
	_cooldown = COOLDOWN
	player.velocity = velocity
	# The long time keeps the game from cutting the jump short because nobody holds the button.
	state.transition_to("Aerial", {&"min_gravity_duration": 99.0})
	player.has_do_marble = true
	player.has_ground_pound = true
	player.bounce_vfx.emit_vfx({&"direction": velocity, &"global_position": at})
	line.flash()
	AudioManager.play_sound_effect_at_location_3d(SFX.Name.JUMP, at, 0.0, 1.35)


## Speeds up along the line, and pulls whatever goes sideways back onto it.
func _push(velocity: Vector3, along: Vector3, delta: float) -> Vector3:
	var speed: float = velocity.dot(along)
	var rest: Vector3 = velocity - along * speed
	return along * move_toward(speed, maxf(rocket, speed), 170.0 * delta) + rest * exp(-6.0 * delta)


func _as_marble(player: Player, delta: float) -> void:
	var marble: PlayerRigidBody3D = player.marble
	if marble.freeze or not marble.is_touching():
		return
	for body: Node3D in marble.get_colliding_bodies():
		var line: Stroke = _line_of(body)
		if not line:
			continue
		var normal: Vector3 = marble.get_last_contact_normal()
		if line.pen == Stroke.Pen.RUBBER and _cooldown <= 0.0:
			var least: float = LEAST_MARBLE_BOUNCE * bounce
			var away: float = maxf(-_before.dot(normal) * minf(bounce, 1.15), least)
			player.velocity = player.velocity.slide(normal) + normal * minf(away, MOST_BOUNCE)
			_cooldown = COOLDOWN
			player.bounce_vfx.emit_vfx({&"direction": normal, &"global_position": marble.global_position})
			line.flash()
			AudioManager.play_sound_effect_at_location_3d(SFX.Name.JUMP, marble.global_position, 0.0, 1.35)
			return
		if line.pen == Stroke.Pen.ROCKET:
			var along: Vector3 = line.direction_at(marble.global_position)
			if along.is_zero_approx():
				continue
			# A little towards the line, so that it doesn't rattle off in a loop.
			player.velocity = _push(player.velocity, along, delta) - normal * 14.0 * delta
			_hiss(marble.global_position)
			return


func _hiss(at: Vector3) -> void:
	if _rocket_quiet <= 0.0:
		AudioManager.play_sound_effect_at_location_3d(SFX.Name.ZIP_ASCEND, at, -4.0, 1.5)
		Global.camera_add_trauma(0.25, 2.0)
	_rocket_quiet = 0.5
