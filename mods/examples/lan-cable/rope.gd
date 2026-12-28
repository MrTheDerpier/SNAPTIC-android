extends RefCounted
## Where the cable goes: from what it is plugged in to, around corners, to the player. No looks, no controls.

## Walls and floors, and loose objects.
const MASK: int = 5
const MOST_BENDS: int = 8

## Of the whole cable, along all bends.
var length: float = 0.0
## Corners it lies around, starting at the plug.
var bends: Array[Vector3] = []
var taut: bool = false
## Set if it is plugged in to something loose.
var body: RigidBody3D

var _holder: Node3D
var _is_held: bool = false
var _at: Vector3
var _normal: Vector3
var _last_anchor: Vector3
var _last_grip: Vector3
var _space: World3D
var _exclude: Array[RID] = []


static func cast(world: World3D, from: Vector3, to: Vector3, exclude: Array[RID]) -> Dictionary:
	if not world or not world.direct_space_state or from.is_equal_approx(to):
		return {}
	return world.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, MASK, exclude))


## [param holder] is null for a router in the sky.
func plug_in(world: World3D, exclude: Array[RID], holder: Node3D, at: Vector3, normal: Vector3) -> void:
	_space = world
	_exclude = exclude
	_holder = holder
	_is_held = holder != null
	_at = holder.to_local(at) if holder else at
	_normal = (holder.global_basis.inverse() * normal) if holder else normal
	body = holder as RigidBody3D
	if body and body.freeze:
		body = null
	_last_anchor = at


## Whatever it was plugged in to can be gone.
func is_there() -> bool:
	return not _is_held or (is_instance_valid(_holder) and _holder.is_inside_tree())


func get_anchor() -> Vector3:
	return _holder.to_global(_at) if _is_held and is_there() else _at


func get_normal() -> Vector3:
	var normal: Vector3 = _holder.global_basis * _normal if _is_held and is_there() else _normal
	return normal.normalized() if not normal.is_zero_approx() else Vector3.UP


## The last fixed point before the player.
func get_near() -> Vector3:
	return get_anchor() if bends.is_empty() else bends[-1]


## Of the part that lies around corners and doesn't swing.
func get_used() -> float:
	var used: float = 0.0
	var from: Vector3 = get_anchor()
	for bend: Vector3 in bends:
		used += from.distance_to(bend)
		from = bend
	return used


func start(grip: Vector3) -> void:
	length = grip.distance_to(get_anchor())
	_last_grip = grip


## Lays the cable around corners that came in the way, and takes it off again.
func follow(grip: Vector3) -> void:
	var anchor: Vector3 = get_anchor()
	var is_moving: bool = anchor.distance_squared_to(_last_anchor) > 0.0001
	_last_anchor = anchor
	if is_moving or body:
		bends.clear()
		_last_grip = grip
		return
	if not bends.is_empty():
		var before: Vector3 = anchor if bends.size() == 1 else bends[-2]
		if _is_clear(grip, before) and _is_clear(grip, before.lerp(bends[-1], 0.6)):
			bends.pop_back()
	var near: Vector3 = get_near()
	if bends.size() < MOST_BENDS and grip.distance_to(near) > 0.8:
		var hit: Dictionary = cast(_space, grip, near.move_toward(grip, 0.25), _exclude)
		if not hit.is_empty():
			# Nothing was in the way a moment ago, so the old line is in the open, right next to the corner.
			var corner: Vector3 = Geometry3D.get_closest_point_to_segment(hit["position"], _last_grip, near)
			if corner.distance_to(near) > 0.4 and corner.distance_to(grip) > 0.4:
				bends.append(corner)
	_last_grip = grip


func _is_clear(from: Vector3, to: Vector3) -> bool:
	return cast(_space, from, to.move_toward(from, 0.25), _exclude).is_empty()


## The velocity somebody has who can't get further away than the cable is long. [param pull] is how fast it
## is being reeled in.
func hold(grip: Vector3, velocity: Vector3, pull: float) -> Vector3:
	var link: Vector3 = get_near() - grip
	var distance: float = link.length()
	var too_far: float = distance - maxf(length - get_used(), 0.0)
	taut = too_far > -0.05
	if not taut or distance < 0.05:
		return velocity
	var direction: Vector3 = link / distance
	var wanted: float = minf(maxf(too_far, 0.0) * 8.0, 16.0) + pull
	var now: float = velocity.dot(direction)
	return velocity + direction * maxf(wanted - now, 0.0)
