extends SceneTree

# Measures each locomotion clip's IMPLIED ground speed from the skeleton.
# During stance a planted foot travels backward relative to the pelvis at
# exactly the speed the character should translate forward. If the character
# translates at a different speed, the foot visibly slides.
#
# get_bone_global_pose() does not refresh without a rendered frame, and the
# clips animate ROTATIONS (bone origins are fixed rest offsets), so the chain
# pelvis -> thigh -> calf -> foot is composed by hand from get_bone_pose().

func _compose(sk: Skeleton3D, bone: int, stop_at: int) -> Transform3D:
	var t := Transform3D.IDENTITY
	var b := bone
	while b != -1 and b != stop_at:
		t = sk.get_bone_pose(b) * t
		b = sk.get_bone_parent(b)
	return t


func _initialize() -> void:
	var scene: Node = load("res://assets/models/characters/teal_soldier.glb").instantiate()
	root.add_child(scene)
	var ap := scene.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	var sk := scene.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var pelvis := sk.find_bone("pelvis")
	var fl := sk.find_bone("foot_l")
	var fr := sk.find_bone("foot_r")
	print("AUTHORITATIVE SPEED: 5.00 m/s standing, 3.00 m/s crouched")
	for clip in ["walk", "jog", "run"]:
		var anim := ap.get_animation(clip)
		var samples := 160
		var dt := anim.length / float(samples)
		ap.play(clip)
		var rates: Array[float] = []
		var prev_l := Vector3.ZERO
		var prev_r := Vector3.ZERO
		for i in range(samples + 1):
			ap.seek(anim.length * float(i) / float(samples), true)
			var pl := _compose(sk, fl, pelvis).origin
			var pr := _compose(sk, fr, pelvis).origin
			if i > 0:
				# the planted foot is the lower of the two
				var was_l := prev_l.y < prev_r.y
				var is_l := pl.y < pr.y
				if was_l == is_l:
					var travel: Vector3 = (pl - prev_l) if is_l else (pr - prev_r)
					travel.y = 0.0
					rates.append(travel.length() / dt)
			prev_l = pl
			prev_r = pr
		rates.sort()
		var median: float = rates[int(rates.size() * 0.5)] if rates.size() > 0 else 0.0
		var scale: float = (5.0 / median) if median > 0.01 else -1.0
		print("  %-5s len=%.3fs  implied ground speed = %.2f m/s   speed_scale for 5.0 m/s = %.2f   foot slip at 1x = %.2f m/s"
			% [clip, anim.length, median, scale, absf(5.0 - median)])
	quit()
