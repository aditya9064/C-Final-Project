extends SceneTree

# Gate for directional locomotion: legs follow travel, torso keeps the aim,
# playback matches real ground speed, and the death clip actually plays.
# Drives player_visuals.gd directly with synthesised team snapshots so the
# eight movement directions can be exercised deterministically.

var errors: Array[String] = []


func _check(condition: bool, message: String) -> void:
	if not condition:
		errors.append(message)
		push_error(message)


func _initialize() -> void:
	call_deferred("_run")


func _state(position: Vector3, yaw: float, health: int = 100) -> Dictionary:
	var players := []
	for i in range(6):
		players.append({
			"id": i + 1, "position": position if i == 1 else Vector3(0, 0, 40.0 + i),
			"yaw": yaw if i == 1 else 0.0, "pitch": 0.0,
			"health": health if i == 1 else 100, "max_health": 100,
			"ammo": 30, "max_ammo": 30, "reloading": false, "shots_fired": 0,
			"shield": 0, "max_shield": 50, "crouching": false,
			"damage_dealt": 0, "controller": 2, "respawn_remaining": 0.0,
		})
	return {"team_mode": true, "local_player_id": 1, "active": true, "phase": 1,
		"host": true, "connected": true, "solo": false, "winner_id": 0,
		"scores": [0, 0], "players": players, "grenades": []}


func _run() -> void:
	var scene: Node = load("res://scenes/team_game.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame
	# The scene drives player_visuals from the LIVE session every physics
	# frame; leaving that on would overwrite the synthetic snapshots below
	# (and silently reset motion state between assertions).
	scene.set_physics_process(false)
	var visuals = scene.player_visuals
	_check(visuals != null, "team_game must build player visuals")
	if visuals == null:
		return _finish()
	_check(visuals.upper_body.size() == 6, "every soldier needs an UpperBodyAim modifier")

	# --- eight directions: legs must point along travel ------------------
	# Soldier keeps aiming down +X (yaw = PI/2) while walking each way.
	var aim_yaw := PI / 2
	var step := 0.06
	var dt := 0.016
	var directions := {
		"forward": Vector3(1, 0, 0), "back": Vector3(-1, 0, 0),
		"left": Vector3(0, 0, -1), "right": Vector3(0, 0, 1),
		"fwd-left": Vector3(1, 0, -1).normalized(), "fwd-right": Vector3(1, 0, 1).normalized(),
		"back-left": Vector3(-1, 0, -1).normalized(), "back-right": Vector3(-1, 0, 1).normalized(),
	}
	for label in directions:
		var dir: Vector3 = directions[label]
		var position := Vector3(0, 0, 0)
		# settle, so the smoothed velocity reflects this direction
		for frame in range(40):
			position += dir * step
			visuals.update_view(_state(position, aim_yaw), dt)
			await process_frame
		var animation: AnimationPlayer = visuals.soldier_animations[1]
		var clip: String = animation.current_animation
		_check(clip in ["walk", "jog", "run"],
			"%s: must play a locomotion clip, got '%s'" % [label, clip])
		# The legs point along travel, or along its reverse when backpedalling
		# (which is paired with a negative speed_scale).
		var leg_yaw: float = visuals.visual_yaws[1]
		var travel_yaw := atan2(-dir.x, -dir.z)
		var reversed: bool = animation.speed_scale < 0.0
		var expected: float = wrapf(travel_yaw + (PI if reversed else 0.0), -PI, PI)
		# The legs lead the aim by at most what the spine can twist back, so
		# compare the DIRECTION of the lead, not the full angle.
		var visual_aim_yaw: float = visuals.aim_yaws[1]
		var wanted := wrapf(expected - visual_aim_yaw, -PI, PI)
		var got := wrapf(leg_yaw - visual_aim_yaw, -PI, PI)
		_check(signf(got) == signf(wanted) or absf(wanted) < 0.05,
			"%s: legs must lead toward travel (got %.2f wanted %.2f)" % [label, got, wanted])
		_check(absf(got) <= absf(wanted) + 0.05 and absf(got) <= float(visuals.upper_body[1].MAX_TWIST) + 0.05,
			"%s: leg lead must stay within the spine limit (got %.2f)" % [label, got])
		# The torso twist must bring the upper body back toward the aim and
		# must stay inside what a spine can do.
		var twist: float = visuals.upper_body[1].twist
		var visual_aim: float = visuals.aim_yaws[1]
		_check(absf(wrapf(leg_yaw + twist - visual_aim, -PI, PI)) < 0.35,
			"%s: legs + twist must resolve to the aim yaw (leg=%.2f twist=%.2f aim=%.2f)"
			% [label, leg_yaw, twist, visual_aim])
		_check(absf(twist) <= PI * 0.5 + 0.01,
			"%s: twist must stay within a quarter turn, got %.2f" % [label, twist])
		# Playback must track ground speed, which is what stops foot sliding.
		var speed := step / dt
		if not visuals.CLIP_GROUND_SPEED.has(clip):
			continue
		var natural: float = visuals.CLIP_GROUND_SPEED[clip]
		var ideal := clampf(speed / natural, visuals.MIN_SPEED_SCALE, visuals.MAX_SPEED_SCALE)
		_check(absf(absf(animation.speed_scale) - ideal) <= 0.08,
			"%s: speed_scale must track ground speed (got %.2f want %.2f)"
			% [label, absf(animation.speed_scale), ideal])

	# --- backpedal must reverse the cycle --------------------------------
	var position := Vector3.ZERO
	for frame in range(40):
		position += Vector3(-1, 0, 0) * step
		visuals.update_view(_state(position, aim_yaw), dt)
		await process_frame
	_check(visuals.soldier_animations[1].speed_scale < 0.0,
		"Backpedalling must play the locomotion cycle in reverse")

	# --- stopping -------------------------------------------------------
	for frame in range(30):
		visuals.update_view(_state(position, aim_yaw), 0.05)
		await process_frame
	_check(visuals.soldier_animations[1].current_animation == "idle",
		"Stopping must return to idle, got '%s'" % visuals.soldier_animations[1].current_animation)
	_check(is_equal_approx(visuals.soldier_animations[1].speed_scale, 1.0),
		"Idle must play at normal rate")
	_check(is_zero_approx(visuals.upper_body[1].twist),
		"A stationary soldier must not twist his torso")

	# --- death ----------------------------------------------------------
	visuals.update_view(_state(position, aim_yaw, 0), dt)
	await process_frame
	_check(visuals.soldier_animations[1].current_animation == "death",
		"Lethal damage must play the death clip, got '%s'" % visuals.soldier_animations[1].current_animation)
	_check(visuals.dying[1], "The soldier must be marked dying")
	# ...and must not pop back to idle while dead
	for frame in range(20):
		visuals.update_view(_state(position, aim_yaw, 0), 0.05)
		await process_frame
	_check(visuals.soldier_animations[1].current_animation == "death",
		"A dead soldier must hold the death pose, got '%s'" % visuals.soldier_animations[1].current_animation)

	# --- respawn clears it ----------------------------------------------
	visuals.update_view(_state(position, aim_yaw, 100), dt)
	await process_frame
	_check(not visuals.dying[1], "Respawning must clear the dying flag")

	_finish()


func _finish() -> void:
	if errors.is_empty():
		print("FIRETEAM_LOCOMOTION_CHECK PASS")
	else:
		print("FIRETEAM_LOCOMOTION_CHECK FAIL (%d)" % errors.size())
		for message in errors:
			print("  - " + message)
	quit(1 if errors.size() > 0 else 0)
