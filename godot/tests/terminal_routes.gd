extends SceneTree

const Yard := preload("res://scripts/strike_yard.gd")
var failed := false

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	if not ok:
		failed = true
		push_error(label)

func _walk_to(session: Node, point: Vector2) -> bool:
	for tick in 320:
		var feet: Vector3 = session.get_state().players[0].position
		var difference := point - Vector2(feet.x, feet.z)
		if difference.length() <= 0.22:
			return true
		session.set_input(0, 1, atan2(difference.x, -difference.y), 0, false, false, false, false, false, true)
		await physics_frame
	return false

func _run() -> void:
	var arena := preload("res://scenes/arena.tscn").instantiate()
	arena.set_script(Yard)
	arena.set("show_qa_mannequins", false)
	root.add_child(arena)
	var session := FireteamTeamSession.new()
	root.add_child(session)
	_check(session.host_game(0) and session.start_match(), "Could not start the route probe")
	await physics_frame
	await physics_frame
	var state: Dictionary = session.get_state()
	var west: Vector3 = state.players[0].position
	var east: Vector3 = state.players[10].position
	_check(east.x - west.x > 80.0, "Teams must spawn in their own outer yards")
	var space := session.get_world_3d().direct_space_state
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.32
	capsule.height = 1.8
	var sweep := PhysicsShapeQueryParameters3D.new()
	sweep.shape = capsule
	sweep.collision_mask = 1
	for lane in [-18.0, 4.8, 17.0]:
		sweep.transform.origin = Vector3(-37, 0.97, lane)
		sweep.motion = Vector3(74, 0, 0)
		_check(space.cast_motion(sweep)[0] >= 0.999, "Player capsule cannot cross lane at z=%s" % lane)
	for x in [-35.8, 10.7]:
		sweep.transform.origin = Vector3(x, 0.97, -18)
		sweep.motion = Vector3(0, 0, 35)
		_check(space.cast_motion(sweep)[0] >= 0.999, "Blocked crossover at x=%s" % x)
	var sight := PhysicsRayQueryParameters3D.create(west + Vector3.UP * 1.63, east + Vector3.UP * 1.63, 1)
	_check(not space.intersect_ray(sight).is_empty(), "Spawn must be screened across the service road")
	for point in [Vector2(-40, 10.3), Vector2(-30, 10.3), Vector2(-18, 10.3)]:
		_check(await _walk_to(session, point), "Could not walk to loading dock at %s" % point)
	var top: Vector3 = session.get_state().players[0].position
	_check(absf(top.y - 1.30) < 0.12, "The west ramp must lift the player onto the dock")
	_check(await _walk_to(session, Vector2(3.2, 10.3)), "Could not walk off the east ramp")
	var ground: Vector3 = session.get_state().players[0].position
	_check(absf(ground.y) < 0.12, "The east ramp must return to street level")
	var navigator := preload("res://scripts/yard_navigation.gd").new(session)
	navigator.build()
	var probe := Vector3(-22, 0, -6)
	var destination := Vector3(-22, 0, -18)
	var wall := PhysicsRayQueryParameters3D.create(probe + Vector3.UP, destination + Vector3.UP, 1)
	_check(not space.intersect_ray(wall).is_empty(), "Doorway test must start behind a solid wall")
	for tick in 400:
		var step := navigator.next_step(1, probe, destination) - probe
		step.y = 0
		if step.length() < 0.02 or probe.distance_to(destination) < 0.35:
			break
		sweep.transform.origin = probe + Vector3.UP * 0.96
		sweep.motion = step.limit_length(0.12)
		if space.cast_motion(sweep)[0] < 0.999:
			break
		probe += sweep.motion
	_check(probe.distance_to(destination) < 0.35, "Bot capsule must navigate through an engine hall doorway")
	session.stop_game()
	if not failed:
		print("FIRETEAM_TERMINAL_ROUTES PASS")
	quit(1 if failed else 0)
