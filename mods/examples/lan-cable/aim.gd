extends RefCounted
## Looks for places to plug in.

const Rope = preload("rope.gd")
const PITCHES: Array[float] = [38.0, 28.0, 48.0, 60.0, 16.0, 78.0, 6.0]
const YAWS: Array[float] = [0.0, 16.0, -16.0, 36.0, -36.0]
const SKY_DISTANCE: float = 20.0


class Target:
	## False if it can only be a router.
	var is_solid: bool = false
	var is_too_far: bool = false
	var holder: Node3D
	var at: Vector3
	var normal: Vector3 = Vector3.DOWN
	var distance: float = 0.0

	## Null if the ray didn't hit anything.
	static func read(hit: Dictionary, grip: Vector3) -> Target:
		if hit.is_empty():
			return null
		var holder: Node3D = hit["collider"] as Node3D
		if not is_instance_valid(holder):
			return null
		var target: = Target.new()
		target.is_solid = true
		target.holder = holder
		target.at = hit["position"]
		target.normal = hit["normal"]
		target.distance = grip.distance_to(target.at)
		return target


## Looks for what the plug button would use: preferably something high up ahead. Can be spread over several
## frames, because every direction costs a ray.
class Search:
	var best: Target
	var _best_score: float = -INF
	var _next: int = 0

	## Tries [param count] more directions. Returns whether that were all.
	func step(world: World3D, grip: Vector3, ahead: Vector3, reach: float, exclude: Array[RID], count: int) -> bool:
		var side: Vector3 = ahead.cross(Vector3.UP).normalized()
		var end: int = mini(_next + count, PITCHES.size() * YAWS.size())
		while _next < end:
			var pitch: float = PITCHES[_next / YAWS.size()]
			var yaw: float = YAWS[_next % YAWS.size()]
			_next += 1
			var direction: Vector3 = ahead.rotated(side, deg_to_rad(pitch)).rotated(Vector3.UP, deg_to_rad(yaw))
			var target: Target = Target.read(Rope.cast(world, grip, grip + direction * reach, exclude), grip)
			if not target:
				continue
			var height: float = target.at.y - grip.y
			if height < 1.8 or target.distance < 3.0 or target.holder is RigidBody3D:
				continue
			var score: float = minf(height, 14.0) - absf(target.distance - 17.0) * 0.3 - absf(yaw) * 0.12 - absf(pitch - 36.0) * 0.14
			if score > _best_score:
				_best_score = score
				best = target
		return _next >= PITCHES.size() * YAWS.size()


## What is under a finger. Null if that is only sky.
static func at_screen(world: World3D, camera: Camera3D, point: Vector2, grip: Vector3, reach: float, exclude: Array[RID]) -> Target:
	var from: Vector3 = camera.project_ray_origin(point)
	var direction: Vector3 = camera.project_ray_normal(point)
	var hit: Dictionary = Rope.cast(world, from, from + direction * 400.0, exclude)
	var target: Target = Target.read(hit, grip)
	if not target:
		return null
	# The plug starts at Anon, not at the camera, and can meet something on the way.
	var link: Vector3 = target.at - grip
	var blocking: Target = Target.read(Rope.cast(world, grip, target.at + link.normalized() * 0.3, exclude), grip)
	if blocking and blocking.at.distance_to(target.at) > 0.5:
		target = blocking
	target.is_too_far = target.distance > reach
	return target


## A place for a router. It never goes through a ceiling.
static func in_sky(world: World3D, grip: Vector3, direction: Vector3, reach: float, exclude: Array[RID]) -> Target:
	var target: = Target.new()
	var distance: float = minf(SKY_DISTANCE, reach * 0.8)
	var hit: Dictionary = Rope.cast(world, grip, grip + direction * (distance + 1.0), exclude)
	if not hit.is_empty():
		distance = maxf(grip.distance_to(hit["position"]) - 1.0, 1.0)
	target.at = grip + direction * distance
	target.distance = distance
	return target
