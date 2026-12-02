extends SkeletonModifier3D

var target_angle := 0.0
var angle := 0.0
var pelvis := -1
var spine := -1

func _ready() -> void:
	pelvis = get_skeleton().find_bone("pelvis")
	spine = get_skeleton().find_bone("spine_01")

func reset() -> void:
	angle = 0.0
	target_angle = 0.0

func _process_modification_with_delta(delta: float) -> void:
	angle = lerp_angle(angle, target_angle, 1.0 - exp(-16.0 * delta))
	if absf(angle) < 0.001 or pelvis < 0 or spine < 0:
		return
	var rig := get_skeleton()
	var hips := rig.get_bone_global_pose(pelvis)
	var torso := rig.get_bone_global_pose(spine)
	hips.basis = hips.basis.rotated(Vector3.UP, angle)
	rig.set_bone_global_pose(pelvis, hips)
	# The boots follow travel direction while the chest and rifle keep their aim.
	rig.set_bone_global_pose(spine, torso)
