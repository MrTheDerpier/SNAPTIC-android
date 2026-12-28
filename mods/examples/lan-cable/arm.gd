extends SkeletonModifier3D
## Lets Anon hold on to the cable. The animations go on underneath, and are back when this fades out.

const LENGTH: float = 0.64
const FADE_SPEED: float = 9.0

## Where to reach for.
var target: Vector3
var is_reaching: bool = false

var _bicep: int = -1
var _forearm: int = -1


func _ready() -> void:
	influence = 0.0
	active = false
	var skeleton: Skeleton3D = get_skeleton()
	if skeleton:
		_bicep = skeleton.find_bone("Bicep.L")
		_forearm = skeleton.find_bone("Forearm.L")


func _process(delta: float) -> void:
	influence = move_toward(influence, 1.0 if is_reaching else 0.0, FADE_SPEED * delta)
	active = influence > 0.0 and _bicep >= 0 and _forearm >= 0


## Where the hand is when the arm is stretched. The same as in the picture, but known earlier.
func get_hand() -> Vector3:
	var skeleton: Skeleton3D = get_skeleton()
	if not skeleton or _bicep < 0:
		return target
	var shoulder: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(_bicep).origin
	return shoulder + shoulder.direction_to(target) * LENGTH


func _process_modification_with_delta(_delta: float) -> void:
	var skeleton: Skeleton3D = get_skeleton()
	if not skeleton or _bicep < 0 or _forearm < 0:
		return
	var goal: Vector3 = skeleton.global_transform.affine_inverse() * target
	for bone: int in [_bicep, _forearm]:
		var pose: Transform3D = skeleton.get_bone_global_pose(bone)
		var along: Vector3 = pose.basis.y.normalized()
		var wanted: Vector3 = pose.origin.direction_to(goal)
		if wanted.is_zero_approx() or along.dot(wanted) < -0.999:
			continue
		pose.basis = Basis(Quaternion(along, wanted)) * pose.basis
		skeleton.set_bone_global_pose(bone, pose)
