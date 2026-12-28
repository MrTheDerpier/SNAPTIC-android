extends RefCounted
## The physics of the player's own ragdoll. begin() changes its bones and joints to the settings, end() puts
## everything back the way the game made it, and step() does what a setting alone can't do.
## Only nodes of this player are changed. Shapes are shared with other scenes, so those get private copies.

const Grow = preload("grow.gd")

const LIMBS: Array[StringName] = [&"BicepL", &"BicepR", &"ThighL", &"ThighR"]
const BONE_VALUES: Array[StringName] = [&"mass", &"bounce", &"friction", &"gravity_scale", &"linear_damp", &"angular_damp"]
const JOINT_VALUES: Array[String] = [
	"linear_limit_upper", "linear_limit_lower", "linear_spring_enabled", "linear_spring_stiffness", "linear_spring_damping", 
	"angular_limit_upper", "angular_limit_lower", "angular_spring_enabled", "angular_spring_stiffness", "angular_spring_damping"]
const TOP_SPEED: float = 55.0
const TOP_BOUNCE: float = 32.0
const TOP_TURN: float = 32.0
## How much faster than the rest of the body a part can be.
const TOP_FLAIL: float = 30.0
## From the hips to the feet, or to the top of the head.
const HALF_LENGTH: float = 1.0
const GROW_SECONDS: float = 0.35
## A balloon stays this close to whatever is below it.
const BALLOON_HEIGHT: float = 14.0
## Without gravity it would be a long way back from here.
const FLOAT_HEIGHT: float = 20.0
## The camera would follow a ragdoll down to the floor, where nobody can see how it lies.
const CAMERA_LIFT: float = 1.7
const LOOK_DOWN: float = 21.0
## Slower than this isn't a bounce, but lying around.
const MIN_BOUNCE: float = 1.6

var is_on: bool = false
## Since the last time that something other than the body itself was under it.
var air_time: float = 0.0
## Called with the speed and the place of every hit.
var on_hit: Callable

var _player: Player
var _torso: RagdollTorso
var _head: PhysicalBone3D
var _bones: Array[PhysicalBone3D] = []
var _state: PlayerRagdollState
var _shaker: Node3D
var _grow: Grow
var _set: Dictionary = {}

var _stock_bones: Dictionary[PhysicalBone3D, Dictionary] = {}
## Of every shape: its node, the game's shape, where that was, and the private copy.
var _stock_shapes: Array[Array] = []
var _stock_push: float = 0.0
var _rest: Dictionary[PhysicalBone3D, Transform3D] = {}
var _cut: Array[Callable] = []

var _grown: float = 0.0
var _speeds: Array[Vector3] = []
var _hit_speed: float = 0.0
var _hit_normal: Vector3
var _hit_at: Vector3
var _bounce_wait: float = 0.0
var _hop_wait: float = 0.0
var _twitch_wait: float = 0.0
var _clearance: float = 0.0
var _clearance_wait: int = 0
var _own_rids: Array[RID] = []
var _good_place: Vector3
var _has_good_place: bool = false
var _throw: Vector3
var _throw_turn: Vector3
var _throw_ticks: int = 0
## For a place with a low ceiling: where to start lying down.
var _lying: Variant = null
var _lift: float = 0.0
var _lift_wait: int = 0


## Null if this player isn't built like the game's own.
static func make(player: Player) -> RefCounted:
	var made: RefCounted = new()
	return made if made._setup(player) else null


func _setup(player: Player) -> bool:
	_player = player
	_torso = player.ragdoll_torso
	_state = player.movement_state_machine.get_node_or_null(^"Ragdoll") as PlayerRagdollState
	var skeleton: Skeleton3D = player.get_node_or_null(^"anon_rig/Anon/Skeleton3D") as Skeleton3D
	if not _torso or not _state or not skeleton or not player.ragdoll_bone_simulator:
		return false
	_shaker = player.head_shaker
	_stock_push = _state.torso_acceleration
	_own_rids = player.get_own_body_rids()
	var torso_rest: Transform3D = skeleton.get_bone_global_rest(maxi(_torso.get_bone_id(), 0))
	for node: Node in player.ragdoll_bone_simulator.get_children():
		var bone: = node as PhysicalBone3D
		if not bone:
			continue
		_bones.append(bone)
		if bone.name == &"Head":
			_head = bone
		var stock: Dictionary = {}
		for key: StringName in BONE_VALUES:
			stock[key] = bone.get(key)
		for axis: String in ["x", "y", "z"]:
			for key: String in JOINT_VALUES:
				var path: StringName = StringName("joint_constraints/%s/%s" % [axis, key])
				stock[path] = bone.get(path)
		_stock_bones[bone] = stock
		_rest[bone] = torso_rest.affine_inverse() * skeleton.get_bone_global_rest(maxi(bone.get_bone_id(), 0))
		for child: Node in bone.get_children():
			var shape: = child as CollisionShape3D
			if shape and shape.shape:
				_stock_shapes.append([shape, shape.shape, shape.position, null, bone])
	if not _head:
		return false
	_grow = Grow.new()
	_grow.head = skeleton.find_bone("Head_2")
	for bone: String in ["Bicep.L", "Bicep.R", "Thigh.L", "Thigh.R"]:
		_grow.limbs.append(skeleton.find_bone(bone))
	skeleton.add_child(_grow)
	return true


func is_there() -> bool:
	return is_instance_valid(_player) and is_instance_valid(_torso) and _torso.is_inside_tree()


#region On and off

func begin(settings: Dictionary) -> void:
	if is_on or not is_there():
		return
	is_on = true
	_grown = 0.0
	_hit_speed = 0.0
	_bounce_wait = 0.0
	_hop_wait = 0.25
	_twitch_wait = 0.3
	_clearance_wait = 0
	air_time = 0.0
	_speeds.clear()
	_has_good_place = false
	_state.torso_acceleration = 0.0
	# The game's own answer to a hit is an extra push, which would add up with the bouncing.
	for connection: Dictionary in _torso.collided.get_connections():
		var callable: Callable = connection["callable"]
		if callable.get_object() is PlayerState:
			_torso.collided.disconnect(callable)
			_cut.append(callable)
	_torso.collided.connect(_on_collided)
	tune(settings)


func end() -> void:
	if not is_on:
		return
	is_on = false
	_throw_ticks = 0
	_lying = null
	if not is_there():
		return
	_state.torso_acceleration = _stock_push
	if _torso.collided.is_connected(_on_collided):
		_torso.collided.disconnect(_on_collided)
	for callable: Callable in _cut:
		if callable.is_valid() and not _torso.collided.is_connected(callable):
			_torso.collided.connect(callable)
	_cut.clear()
	for bone: PhysicalBone3D in _bones:
		for key: StringName in _stock_bones[bone]:
			if bone.get(key) != _stock_bones[bone][key]:
				bone.set(key, _stock_bones[bone][key])
	for entry: Array in _stock_shapes:
		entry[0].shape = entry[1]
		entry[0].position = entry[2]
		entry[3] = null
	_grow.active = false
	if is_instance_valid(_shaker):
		_shaker.scale = Vector3.ONE


func tune(settings: Dictionary) -> void:
	_set = settings
	if not is_on or not is_there():
		return
	for bone: PhysicalBone3D in _bones:
		var stock: Dictionary = _stock_bones[bone]
		bone.mass = stock[&"mass"] * _set["weight"]
		# The rest of the bouncing is in _bounce(), because joints swallow most of this.
		bone.bounce = minf(_set["bounce"], 1.0) * 0.5
		bone.friction = _set["grip"]
		bone.gravity_scale = stock[&"gravity_scale"] * _set["gravity"]
		bone.linear_damp = _set["drag"]
		bone.angular_damp = 0.25 + _set["drag"]
		if bone != _torso:
			_tune_joint(bone)
	if _set["head"] != 1.0 or _set["limbs"] != 1.0 or _set["balloon"] > 0.0:
		for entry: Array in _stock_shapes:
			if entry[4] != _torso and not entry[3]:
				entry[3] = entry[1].duplicate()
				entry[0].shape = entry[3]
		_grow.active = true
	_resize()


func _tune_joint(bone: PhysicalBone3D) -> void:
	var stiffness: float = _set["stiffness"]
	var stretch: float = _set["stretch"]
	var weight: float = _set["weight"]
	var is_neck: bool = bone == _head
	# From dangling freely, over about the game's own strength at a third, to a board.
	var spring: float = 2.0 * pow(1000.0, stiffness) if stiffness > 0.0 else 0.0
	var limit: float = 0.0
	if stiffness < 1.0:
		limit = lerpf(105.0, 50.0, minf(stiffness * 2.0, 1.0)) if stiffness < 0.5 else lerpf(50.0, 6.0, stiffness * 2.0 - 1.0)
	var damping: float = 0.6 + 2.0 * lerpf(0.12, 0.7, stiffness) * sqrt(spring * 1.2)
	if is_neck:
		limit = minf(limit * 0.6, 50.0)
	for axis: String in ["x", "y", "z"]:
		var twist: float = 0.4 if axis == "z" else 1.0
		_set_joint(bone, axis, "angular_limit_upper", limit * twist)
		_set_joint(bone, axis, "angular_limit_lower", -limit * twist)
		_set_joint(bone, axis, "angular_spring_enabled", true)
		_set_joint(bone, axis, "angular_spring_stiffness", spring * weight)
		_set_joint(bone, axis, "angular_spring_damping", damping * weight)
		if stretch > 0.0:
			var pull: float = lerpf(1500.0, 260.0, sqrt(stretch)) * weight
			_set_joint(bone, axis, "linear_limit_upper", 0.25 + 1.1 * stretch)
			_set_joint(bone, axis, "linear_limit_lower", -0.25 - 1.1 * stretch)
			_set_joint(bone, axis, "linear_spring_enabled", true)
			_set_joint(bone, axis, "linear_spring_stiffness", pull)
			_set_joint(bone, axis, "linear_spring_damping", 0.35 * sqrt(pull * 5.0 * weight))
		else:
			for key: String in ["linear_limit_upper", "linear_limit_lower", "linear_spring_enabled", "linear_spring_stiffness", "linear_spring_damping"]:
				if is_neck and key.begins_with("linear_limit"):
					# The game's neck gets meters long when it spins this fast.
					var neck: float = 0.12 if stiffness < 1.0 else 0.0
					_set_joint(bone, axis, key, neck if key.ends_with("upper") else -neck)
					continue
				var value: Variant = _stock_bones[bone][StringName("joint_constraints/%s/%s" % [axis, key])]
				_set_joint(bone, axis, key, value * weight if key.begins_with("linear_spring_") and value is float else value)


func _set_joint(bone: PhysicalBone3D, axis: String, key: String, value: Variant) -> void:
	bone.set(StringName("joint_constraints/%s/%s" % [axis, key]), value)


## Grows from the normal size, so that long legs don't start inside of the floor.
func _resize() -> void:
	if not _grow.active:
		return
	var head: float = lerpf(1.0, _set["head"] * (1.0 + 0.6 * _set["balloon"]), _grown)
	var limbs: float = lerpf(1.0, _set["limbs"], _grown)
	_grow.head_size = head
	_grow.limb_size = limbs
	if is_instance_valid(_shaker):
		_shaker.scale = Vector3.ONE * head
	for entry: Array in _stock_shapes:
		if not entry[3]:
			continue
		var by: float = head if entry[4] == _head else limbs
		entry[0].position = entry[2] * by
		if entry[1] is SphereShape3D:
			entry[3].radius = entry[1].radius * by
		elif entry[1] is CapsuleShape3D:
			# A capsule can't be shorter than it is wide, so the order matters.
			entry[3].height = maxf(entry[1].height * by, entry[3].radius * 2.0)
			entry[3].radius = entry[1].radius * by
			entry[3].height = entry[1].height * by

#endregion


#region Every step

## Anon goes limp right now: falls over, and flies in [param direction].
func throw(velocity: Vector3, turn: Vector3) -> void:
	_throw = velocity
	_throw_turn = turn
	_throw_ticks = 20


## The marble fits into places where nobody can stand. This looks for a direction with enough room to lie
## down, and tells whether there was one.
func lie_down(at: Vector3) -> bool:
	if not is_there():
		return false
	var space: PhysicsDirectSpaceState3D = _torso.get_world_3d().direct_space_state
	for i: int in 8:
		var ahead: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, PI * i / 8.0)
		var room: Array[float] = []
		for direction: Vector3 in [ahead, -ahead]:
			var query: = PhysicsRayQueryParameters3D.create(at, at + direction * HALF_LENGTH * 2.0, _player.characterbody.collision_mask, _own_rids)
			var hit: Dictionary = space.intersect_ray(query)
			room.append(HALF_LENGTH * 2.0 if hit.is_empty() else at.distance_to(hit["position"]))
		if room[0] + room[1] < HALF_LENGTH * 2.0:
			continue
		var middle: Vector3 = at + ahead * (maxf(HALF_LENGTH - room[1], 0.0) - maxf(HALF_LENGTH - room[0], 0.0))
		# Head first, on the back.
		_lying = Transform3D(Basis(Vector3.UP.cross(ahead), ahead, Vector3.UP).orthonormalized(), middle)
		return true
	return false


func _lay(place: Transform3D) -> void:
	for bone: PhysicalBone3D in _bones:
		bone.global_transform = place * _rest[bone].orthonormalized()
		bone.linear_velocity = Vector3.ZERO
		bone.angular_velocity = Vector3.ZERO
	_speeds.clear()
	_hit_speed = 0.0


## [param move] is where the stick points in the world. [param is_free] is false while a finger holds Anon.
func step(delta: float, move: Vector3, hops: bool, spins: bool, is_free: bool) -> void:
	if not is_on or not is_there() or not _torso.is_simulating_physics():
		return
	if _lying != null:
		_lay(_lying)
		_lying = null
		_throw_ticks = 0
		return
	if not _is_sane():
		_rescue()
		return
	if _grow.active and _grown < 1.0:
		_grown = minf(_grown + delta / GROW_SECONDS, 1.0)
		_resize()

	var up: Vector3 = _get_up()
	var center: Vector3 = Vector3.ZERO
	var velocity: Vector3 = Vector3.ZERO
	for bone: PhysicalBone3D in _bones:
		center += bone.global_position / _bones.size()
		velocity += bone.linear_velocity / _bones.size()
	_good_place = _torso.global_position
	_has_good_place = true
	air_time = 0.0 if _torso.is_on_floor() else air_time + delta
	_bounce_wait = maxf(_bounce_wait - delta, 0.0)
	_hop_wait = maxf(_hop_wait - delta, 0.0)

	# For the whole body, for the chest on top of that, and around the middle.
	var push: Vector3 = Vector3.ZERO
	var pull: Vector3 = Vector3.ZERO
	var turn: Vector3 = Vector3.ZERO
	var lift: Vector3 = Vector3.ZERO
	if _throw_ticks > 0:
		# The simulation only starts with the next step, so one tick may be too early.
		_throw_ticks = 0
		push += _throw
		turn += _throw_turn
	var bounce: Vector3 = _bounce(velocity)
	push += bounce
	if is_free:
		var steer: Vector3 = _steer(velocity, move, delta)
		push += steer * 0.55
		# The chest is one of six parts, so it needs six times as much to drag the rest along.
		pull += steer * 0.45 * _bones.size()
		if steer.length() > 0.001 and air_time < 0.2:
			turn += _turn_towards(up.cross(steer.normalized()), float(_set["speed"]) * 0.7, 20.0 * delta)
		if hops and _set["jump"] > 0.0 and air_time < 0.18 and _hop_wait <= 0.0:
			push += _hop(velocity, move, up)
			turn += (up.cross(move) + _random() * 0.4) * float(_set["jump"]) * 0.4
		if spins and _set["spin"] > 0.0:
			turn += _turn_towards(_get_spin_axis(move, up), _set["spin"], (20.0 + 5.0 * _set["spin"]) * delta)
	if _set["balloon"] > 0.0 or _set["gravity"] < 0.05:
		_look_down(up)
	if _set["balloon"] > 0.0:
		lift = _float(velocity, up, delta) * _bones.size()
	elif _set["gravity"] < 0.05 and _clearance > FLOAT_HEIGHT and is_free:
		push += up * (-1.5 - velocity.dot(up)) * minf(delta * 1.5, 1.0)

	for bone: PhysicalBone3D in _bones:
		var speed: Vector3 = bone.linear_velocity + push + turn.cross(bone.global_position - center)
		var spin: Vector3 = bone.angular_velocity + turn
		if bone == _torso:
			speed += pull
		elif bone == _head:
			speed += lift
		bone.linear_velocity = _clamp_speed(speed, velocity + push)
		bone.angular_velocity = spin.limit_length(TOP_TURN)
	if _set["twitch"] > 0.0 and is_free:
		_twitch(delta, up)

	_speeds.push_front(velocity + push)
	if _speeds.size() > 4:
		_speeds.pop_back()


func _clamp_speed(speed: Vector3, body: Vector3) -> Vector3:
	body = body.limit_length(TOP_SPEED)
	return (body + (speed - body).limit_length(TOP_FLAIL)).limit_length(TOP_SPEED + 10.0)


func _get_up() -> Vector3:
	return _torso.get_up_dir()


func _random() -> Vector3:
	return Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0))


func _steer(velocity: Vector3, move: Vector3, delta: float) -> Vector3:
	var top: float = _set["speed"]
	if move.length() < 0.05 or top <= 0.0:
		return Vector3.ZERO
	var direction: Vector3 = move.normalized()
	var room: float = maxf(top * minf(move.length(), 1.0) - velocity.dot(direction), 0.0)
	# On the floor it has to win from the friction first.
	var power: float = 6.0 + 2.0 * top
	if air_time < 0.15:
		power += 18.0 * float(_set["grip"]) * maxf(_set["gravity"], 0.3)
	return direction * minf(power * delta, room)


## How much faster to turn, to get to [param speed] around [param axis].
func _turn_towards(axis: Vector3, speed: float, most: float) -> Vector3:
	return axis * clampf(speed - _torso.angular_velocity.dot(axis), 0.0, most)


func _get_spin_axis(move: Vector3, up: Vector3) -> Vector3:
	if move.length() > 0.2:
		return up.cross(move).normalized()
	var holder: CameraHolder = Global.get_camera_holder()
	return -holder.global_basis.x.normalized() if is_instance_valid(holder) else Vector3.RIGHT


func _hop(velocity: Vector3, move: Vector3, up: Vector3) -> Vector3:
	_hop_wait = 0.3
	_bounce_wait = 0.12
	_speeds.clear()
	var power: float = _set["jump"]
	AudioManager.play_sound_effect_at_location_3d(SFX.Name.JUMP, _torso.global_position)
	return up * (power - minf(velocity.dot(up), 0.0)) + move * power * 0.35


## The joints swallow most of a bounce, so what is missing is added to the whole body.
func _bounce(velocity: Vector3) -> Vector3:
	var speed: float = _hit_speed
	var normal: Vector3 = _hit_normal
	_hit_speed = 0.0
	if speed <= 0.0:
		return Vector3.ZERO
	if _bounce_wait > 0.0:
		return Vector3.ZERO
	# Not the speed of the part that hit something: a fast hand shouldn't launch anybody.
	var before: float = 0.0
	for old: Vector3 in _speeds:
		before = maxf(before, -old.dot(normal))
	if before < MIN_BOUNCE:
		return Vector3.ZERO
	_bounce_wait = 0.1
	_speeds.clear()
	if on_hit.is_valid():
		on_hit.call(before, _hit_at)
	var wanted: float = minf(before * float(_set["bounce"]), TOP_BOUNCE)
	return normal * maxf(wanted - velocity.dot(normal), 0.0)


func _on_collided(impact_velocity: Vector3, normal: Vector3, position: Vector3) -> void:
	var speed: float = impact_velocity.length()
	if speed > _hit_speed and normal.is_finite() and is_finite(speed):
		_hit_speed = speed
		_hit_normal = normal
		_hit_at = position


## The camera drifts towards the hips by itself, a part of the way in every step. Adding the same part of
## the height makes it stay that much higher, and it sinks back on its own when this stops.
func lift_camera(delta: float) -> void:
	var holder: CameraHolder = Global.get_camera_holder()
	if not is_there() or not is_instance_valid(holder) or not holder.is_node_ready():
		return
	var arm: CameraPositionControllerSpringArm = holder.default_cpc_spring_arm
	if not arm or not arm.shape_cast or holder.manager.position_controller != arm:
		return
	var up: Vector3 = _get_up()
	_lift_wait -= 1
	if _lift_wait <= 0:
		_lift_wait = 6
		var from: Vector3 = _torso.global_position
		var query: = PhysicsRayQueryParameters3D.create(from, from + up * (CAMERA_LIFT + 0.4), 129, _own_rids)
		var hit: Dictionary = _torso.get_world_3d().direct_space_state.intersect_ray(query)
		_lift = CAMERA_LIFT if hit.is_empty() else maxf(from.distance_to(hit["position"]) - 0.4, 0.0)
	arm.shape_cast.global_position += up * _lift * (1.0 - exp(-arm.position_damping_pull_y * delta))


func _look_down(up: Vector3) -> void:
	_clearance_wait -= 1
	if _clearance_wait > 0:
		return
	_clearance_wait = 8
	var from: Vector3 = _head.global_position
	var query: = PhysicsRayQueryParameters3D.create(from, from - up * LOOK_DOWN, 5, _own_rids)
	var hit: Dictionary = _torso.get_world_3d().direct_space_state.intersect_ray(query)
	_clearance = LOOK_DOWN if hit.is_empty() else from.distance_to(hit["position"])


## The head carries everybody up, and gives up when the floor is too far away.
func _float(velocity: Vector3, up: Vector3, delta: float) -> Vector3:
	var power: float = _set["balloon"]
	var weight: float = 9.8 * _head.gravity_scale
	# At full power it rises at this speed, but only near the floor.
	var wanted: float = 3.5 * clampf((BALLOON_HEIGHT * power - _clearance) / 4.0, -1.0, 1.0)
	var extra: float = clampf((wanted - velocity.dot(up)) * 4.0, -weight * 0.6, 20.0)
	return up * power * (weight + extra) * delta


func _twitch(delta: float, up: Vector3) -> void:
	_twitch_wait -= delta
	if _twitch_wait > 0.0:
		return
	var power: float = _set["twitch"]
	_twitch_wait = randf_range(0.5, 1.5) * lerpf(0.45, 0.09, power)
	var bone: PhysicalBone3D = _bones.pick_random()
	var kick: Vector3 = _random().normalized() * lerpf(5.0, 22.0, power)
	bone.angular_velocity = (bone.angular_velocity + kick).limit_length(TOP_TURN)
	if air_time < 0.15:
		var flop: Vector3 = up * randf_range(0.5, 1.0) * 3.5 * power + _random().slide(up) * 1.5 * power
		for other: PhysicalBone3D in _bones:
			other.linear_velocity += flop


## Whether the physics engine still knows where everything is.
func _is_sane() -> bool:
	var middle: Vector3 = _torso.global_position
	for bone: PhysicalBone3D in _bones:
		if not bone.global_transform.is_finite() or not bone.linear_velocity.is_finite() or not bone.angular_velocity.is_finite():
			return false
		if bone.global_position.distance_to(middle) > 7.0:
			return false
	return true


func _rescue() -> void:
	var place: Vector3 = _good_place if _has_good_place else _player.head_follower.global_position
	if not place.is_finite():
		return
	_lay(Transform3D(Basis.IDENTITY, place))

#endregion
