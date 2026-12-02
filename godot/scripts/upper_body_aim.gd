extends SkeletonModifier3D
class_name UpperBodyAim

## Counter-rotates the torso so a soldier's LEGS can point along the direction
## he is actually travelling while his CHEST, HEAD and WEAPON keep facing the
## direction he is aiming.
##
## Why this exists: the soldier rig ships twelve clips (aim, aim_idle, death,
## fire, idle, jog, jump, jump_land, jump_start, reload, run, walk) and NONE of
## them is a strafe or a backpedal. Without this split, a soldier moving
## sideways plays the forward jog clip and his feet skate across the ground.
## With it, the root yaw follows the movement direction and the spine twists
## back toward the aim, which is how a human actually strafes.
##
## Runs as a SkeletonModifier3D so it is applied AFTER the AnimationPlayer has
## written its bone poses, deterministically, without changing process modes.

## Spine chain the twist is distributed over, root-most first. Splitting it
## across three joints avoids the "broken waist" look of twisting one bone.
const SPINE_BONES := ["spine_01", "spine_02", "spine_03"]
## Share of the total twist taken by each bone above. Weighted toward the
## upper chest, like a real torso rotation.
const SPINE_WEIGHTS := [0.2, 0.35, 0.45]
## A human can twist the chest about 50 degrees from the hips. Past that the
## caller should be flipping the legs instead of twisting further.
const MAX_TWIST := deg_to_rad(50.0)
## Seconds for the applied twist to catch up; keeps direction changes smooth.
const SMOOTHING := 0.08

## Desired yaw of the upper body RELATIVE to the legs, in radians.
var twist := 0.0

var _applied := 0.0
var _bone_indices: Array[int] = []
var _resolved := false


func _resolve() -> void:
	_resolved = true
	_bone_indices.clear()
	var skeleton := get_skeleton()
	if skeleton == null:
		return
	for bone_name in SPINE_BONES:
		_bone_indices.append(skeleton.find_bone(bone_name))


## Eases the applied twist toward the requested one. Called by the owner each
## frame so smoothing stays tied to the frame delta rather than the modifier's.
func advance(delta: float) -> void:
	var weight := 1.0 - exp(-maxf(delta, 0.0) / SMOOTHING)
	_applied = lerp_angle(_applied, clampf(twist, -MAX_TWIST, MAX_TWIST), weight)


func _process_modification() -> void:
	if not _resolved:
		_resolve()
	var skeleton := get_skeleton()
	if skeleton == null or absf(_applied) < 0.0005:
		return
	for i in range(_bone_indices.size()):
		var bone: int = _bone_indices[i]
		if bone < 0:
			continue
		var share: float = _applied * SPINE_WEIGHTS[i]
		# Compose onto the pose the animation just wrote, so the clip's own
		# spine motion (breathing, recoil lean) is preserved rather than lost.
		var pose := skeleton.get_bone_pose_rotation(bone)
		skeleton.set_bone_pose_rotation(bone, pose * Quaternion(Vector3.UP, share))
