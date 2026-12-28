extends SkeletonModifier3D
## Makes the head and the limbs look as big as their shapes are. The physical bones can't be scaled themselves.

var head: int = -1
var limbs: Array[int] = []
var head_size: float = 1.0
var limb_size: float = 1.0


func _ready() -> void:
	active = false


func _process_modification_with_delta(_delta: float) -> void:
	var skeleton: Skeleton3D = get_skeleton()
	if not skeleton:
		return
	if head >= 0:
		skeleton.set_bone_pose_scale(head, Vector3.ONE * head_size)
	for bone: int in limbs:
		if bone >= 0:
			skeleton.set_bone_pose_scale(bone, Vector3.ONE * limb_size)
