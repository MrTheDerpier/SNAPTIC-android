class_name ZoneSleeper
extends Node
## Mobile only. The level has hundreds of trigger zones, and the physics engine tests every one of
## them on every step even when nothing is near. Zones far from the player are taken out of the
## physics space until the player gets close again.

const WAKE_DISTANCE: float = 35.0
const SLEEP_DISTANCE: float = 50.0
## Moving further than this since the last full pass (running, or a teleport) checks every zone at
## once. Otherwise a slice per step is enough to keep up with zones that move themselves.
const FULL_PASS_DISTANCE: float = 8.0
const SLICES: int = 30
## New zones first get to report what already overlaps them.
const SETTLE_STEPS: int = 90

var _zones: Array[Area3D] = []
var _radius: Dictionary[Area3D, float] = {}
var _asleep: Dictionary[Area3D, bool] = {}
## Bodies the game never lets sleep. A single one keeps the whole physics pipeline running.
var _restless: Array[RigidBody3D] = []
var _cursor: int = 0
var _settle: int = SETTLE_STEPS
var _last_focus: Vector3 = Vector3.INF


func _ready() -> void :
	# After everything that moves the player, and before the engine runs the step. A zone the
	# player just teleported into is therefore awake in time for that same step.
	process_physics_priority = 900000
	get_tree().node_added.connect(_on_node_added)
	for node: Node in get_tree().root.find_children("*", "CollisionObject3D", true, false):
		_on_node_added(node)


func _on_node_added(node: Node) -> void :
	var body: = node as RigidBody3D
	if body and not body.can_sleep and not body.owner is Player and not _restless.has(body):
		_restless.append(body)
		body.tree_exiting.connect(_restless.erase.bind(body), CONNECT_ONE_SHOT)
	var zone: = node as Area3D
	if zone and _is_zone(zone) and not _radius.has(zone):
		_zones.append(zone)
		_radius[zone] = -1.0
		_settle = SETTLE_STEPS
		zone.tree_exiting.connect(_forget.bind(zone), CONNECT_ONE_SHOT)


func _is_zone(area: Area3D) -> bool:
	return area is HitboxArea3D or area is HurtboxArea3D or area is PlayerDetectorArea3D or area is MagnetArea3D


## Entering the tree again puts a zone back into the physics space by itself.
func _forget(zone: Area3D) -> void :
	if _asleep.has(zone):
		_set_running(zone, true)
	_zones.erase(zone)
	_radius.erase(zone)
	_asleep.erase(zone)


func _physics_process(_delta: float) -> void :
	var focus: Vector3 = _get_focus()
	if not focus.is_finite():
		_settle = SETTLE_STEPS
		return
	_settle = maxi(_settle - 1, 0)
	for body: RigidBody3D in _restless:
		_update_restless(body, focus)
	if focus.distance_squared_to(_last_focus) > FULL_PASS_DISTANCE * FULL_PASS_DISTANCE or not _last_focus.is_finite():
		_last_focus = focus
		for zone: Area3D in _zones:
			_update_zone(zone, focus)
		return
	for i: int in ceili(_zones.size() / float(SLICES)):
		_cursor = (_cursor + 1) % _zones.size()
		_update_zone(_zones[_cursor], focus)


func _update_restless(body: RigidBody3D, focus: Vector3) -> void :
	var distance: float = body.global_position.distance_to(focus)
	if body.can_sleep:
		if distance < WAKE_DISTANCE:
			body.can_sleep = false
			body.sleeping = false
	elif distance > SLEEP_DISTANCE and _settle == 0 and body.linear_velocity.length() < 0.05:
		body.can_sleep = true
		body.sleeping = true


func _get_focus() -> Vector3:
	if LevelLoader.is_loading:
		return Vector3.INF
	var player: Player = Global.get_player()
	if not is_instance_valid(player) or not player.is_node_ready():
		return Vector3.INF
	return player.get_current_body().global_position


func _update_zone(zone: Area3D, focus: Vector3) -> void :
	var radius: float = _radius[zone]
	if radius < 0.0:
		radius = _measure(zone)
		_radius[zone] = radius
	var distance: float = zone.global_position.distance_to(focus) - radius
	if _asleep.has(zone):
		if distance < WAKE_DISTANCE:
			_asleep.erase(zone)
			PhysicsServer3D.area_set_space(zone.get_rid(), zone.get_world_3d().space)
			_set_running(zone, true)
	elif distance > SLEEP_DISTANCE and _settle == 0 and _is_idle(zone):
		_asleep[zone] = true
		PhysicsServer3D.area_set_space(zone.get_rid(), RID())
		_set_running(zone, false)


func _set_running(zone: Area3D, on: bool) -> void :
	if zone is HitboxArea3D:
		zone.set_physics_process(on and zone.enabled and zone.continuous)
	elif zone is MagnetArea3D:
		zone.set_physics_process(on)


## A zone that is touching something it acts on stays awake: putting it to sleep would report an exit
## now and a second entry later. Zones only act on hurtboxes, and magnets only on magnets that can
## move. Any other zones they touch are ignored by the game, but not by the physics engine: hundreds
## of zones that overlap each other are most of its work.
func _is_idle(zone: Area3D) -> bool:
	if not zone.monitoring or zone.has_overlapping_bodies():
		return false
	if zone is HurtboxArea3D or zone is MagnetArea3D and zone.velocity_component:
		return not zone.has_overlapping_areas()
	for other: Area3D in zone.get_overlapping_areas():
		if other is HurtboxArea3D or other is MagnetArea3D and other.velocity_component:
			return false
	return true


## Radius around the zone's origin that contains all of its shapes; INF never sleeps.
func _measure(zone: Area3D) -> float:
	if zone.owner is Player:
		return INF
	var radius: float = 0.0
	for owner_id: int in zone.get_shape_owners():
		var node: = zone.shape_owner_get_owner(owner_id) as CollisionShape3D
		if not node or not node.shape or node.shape is WorldBoundaryShape3D:
			return INF
		var bounds: AABB = node.global_transform * node.shape.get_debug_mesh().get_aabb()
		for i: int in 8:
			radius = maxf(radius, zone.global_position.distance_to(bounds.get_endpoint(i)))
	return radius
