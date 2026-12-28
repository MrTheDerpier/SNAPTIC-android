extends RefCounted
## A ragdoll that any fake player can borrow. It is built after the description of the player's own one
## in the game's files, without ever making a player. There are only a few, because they are expensive.

const PLAYER_SCENE: String = "res://actors/player/player.tscn"
const PLACE: String = "anon_rig/Anon/Skeleton3D/RagdollBoneSimulator"
## Walls, floors and loose things. Its limbs also bump into each other, like the player's do. For that they
## have to be on a layer, so they get one that nothing else in the game looks at.
const LAYER: int = 1 << 29
const MASK: int = 5 | LAYER
const TOP_SPEED: float = 45.0

var simulator: PhysicalBoneSimulator3D
var torso: PhysicalBone3D
var bones: Array[PhysicalBone3D] = []
## Where they were in the game's files. Joints are made for whatever place the bones are in at that moment.
var _places: Array[Transform3D] = []
var _place: Transform3D = Transform3D.IDENTITY
## Whose it is right now.
var user: Object


## [param scene] is the one of the player. Reading it takes a while, so it is only done once.
static func build(scene: PackedScene) -> RefCounted:
	if not scene:
		return null
	var made: RefCounted = new()
	var state: SceneState = scene.get_state()
	made.simulator = PhysicalBoneSimulator3D.new()
	var found: Dictionary[String, Node] = {PLACE: made.simulator}
	for i: int in state.get_node_count():
		# In the finished app they don't start with "./", but in the project they do.
		var path: String = str(state.get_node_path(i)).trim_prefix("./")
		if path == PLACE:
			# It is turned around, and the places of the bones only make sense together with that.
			for p: int in state.get_node_property_count(i):
				if state.get_node_property_name(i, p) == &"transform":
					made._place = state.get_node_property_value(i, p)
		if not path.begins_with(PLACE + "/"):
			continue
		var type: StringName = state.get_node_type(i)
		var parent: Node = found.get(path.get_base_dir())
		if not parent or not type in [&"PhysicalBone3D", &"CollisionShape3D"]:
			continue
		var node: Node = ClassDB.instantiate(type)
		for p: int in state.get_node_property_count(i):
			var property: StringName = state.get_node_property_name(i, p)
			if property != &"script" and not str(property).begins_with("metadata/"):
				node.set(property, state.get_node_property_value(i, p))
		node.name = path.get_file()
		parent.add_child(node)
		found[path] = node
		var bone: = node as PhysicalBone3D
		if bone:
			bone.collision_layer = LAYER
			bone.collision_mask = MASK
			bone.input_ray_pickable = false
			bone.can_sleep = true
			bone.body_offset = Transform3D.IDENTITY
			made.bones.append(bone)
			made._places.append(bone.transform)
			if bone.name == &"Torso":
				made.torso = bone
	# Then the head finds it as soon as it is there itself, and gets a joint that holds it upright.
	if made.torso:
		made.simulator.move_child(made.torso, 0)
	if not made.torso:
		made.simulator.free()
		return null
	return made


func start(skeleton: Skeleton3D, velocity: Vector3, spin: float) -> void:
	for i: int in bones.size():
		bones[i].transform = _places[i]
	simulator.transform = _place
	skeleton.add_child(simulator)
	simulator.influence = 1.0
	for bone: PhysicalBone3D in bones:
		bone.set_disable_scale(true)
	simulator.physical_bones_start_simulation()
	var axis: = Vector3(randf_range(-1.0, 1.0), randf_range(-0.4, 0.4), randf_range(-1.0, 1.0)) * spin
	var middle: Vector3 = torso.global_position
	for bone: PhysicalBone3D in bones:
		bone.linear_velocity = (velocity + axis.cross(bone.global_position - middle)).limit_length(TOP_SPEED)
		PhysicsServer3D.body_set_enable_continuous_collision_detection(bone.get_rid(), true)


func stop() -> void:
	user = null
	if not is_instance_valid(simulator):
		return
	simulator.physical_bones_stop_simulation()
	if simulator.get_parent():
		simulator.get_parent().remove_child(simulator)


func push(velocity: Vector3) -> void:
	for bone: PhysicalBone3D in bones:
		bone.linear_velocity = (bone.linear_velocity + velocity).limit_length(TOP_SPEED)


## Keeps it hanging from a finger.
func pull_to(place: Vector3, delta: float) -> void:
	var wanted: Vector3 = ((place - torso.global_position) * 12.0).limit_length(40.0)
	torso.linear_velocity = torso.linear_velocity.lerp(wanted, 1.0 - exp(-25.0 * delta))


func get_speed() -> float:
	return torso.linear_velocity.length()


## One that somebody is still using goes away together with them.
func dispose() -> void:
	user = null
	if is_instance_valid(simulator) and not simulator.get_parent():
		simulator.free()
