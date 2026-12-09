extends SceneTree

var errors: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(condition: bool, message: String) -> void:
	if not condition:
		errors.append(message)
		push_error(message)

func _mesh_count(node: Node) -> int:
	var total := 1 if node is MeshInstance3D and node.mesh != null else 0
	for child in node.get_children():
		total += _mesh_count(child)
	return total

func _check_mesh_lighting(node: Node) -> void:
	if node is MeshInstance3D and node.mesh != null:
		for surface in range(node.mesh.get_surface_count()):
			var arrays: Array = node.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var normals = arrays[Mesh.ARRAY_NORMAL]
			var tangents = arrays[Mesh.ARRAY_TANGENT]
			_check(normals != null and normals.size() == vertices.size(), "Model is missing vertex normals")
			_check(tangents != null and tangents.size() == vertices.size() * 4, "Model is missing tangents")
	for child in node.get_children():
		_check_mesh_lighting(child)

func _check_clip_motion(player: AnimationPlayer, skeleton: Skeleton3D, clip: String) -> void:
	player.play(clip)
	player.seek(0, true)
	var initial: Array[Transform3D] = []
	for bone in range(skeleton.get_bone_count()):
		initial.append(skeleton.get_bone_pose(bone))
	player.seek(player.get_animation(clip).length * 0.4, true)
	var moved := false
	for bone in range(skeleton.get_bone_count()):
		if not skeleton.get_bone_pose(bone).is_equal_approx(initial[bone]):
			moved = true
			break
	_check(moved, clip + " must animate the viewmodel skeleton")

func _run() -> void:
	var game = load("res://scenes/game.tscn").instantiate()
	root.add_child(game)
	_check(game.get_node("Arena").find_children("TEMP_Character*", "", true, false).is_empty(),
		"Gameplay arena must not show non-interactive QA mannequins")
	var client := FireteamSession.new()
	root.add_child(client)
	game.session.session_error.connect(func(message: String): errors.append(message))
	client.session_error.connect(func(message: String): errors.append(message))
	_check(game.session.host_game(0), "Game host failed")
	_check(client.join_game("127.0.0.1", game.session.get_state().port), "Game client failed")
	for _frame in range(240):
		if client.get_state().phase == 1:
			break
		await physics_frame
	_check(client.get_state().phase == 1, "Game scene did not start a match")
	await physics_frame
	await physics_frame
	var visuals: Node = game.player_visuals
	_check(visuals.soldiers.size() == 2, "Both team soldier models must load")
	_check(visuals.viewmodel != null and visuals.animation_player != null, "Animated viewmodel must load")
	if visuals.soldiers.size() == 2 and visuals.viewmodel != null:
		for i in range(2):
			_check(_mesh_count(visuals.soldiers[i]) > 0, "Soldier model is empty")
			_check_mesh_lighting(visuals.soldiers[i])
			var soldier_skeletons: Array[Node] = visuals.soldiers[i].find_children("*", "Skeleton3D", true, false)
			_check(soldier_skeletons.size() == 1, "Soldier must have a skeleton")
			if soldier_skeletons.size() == 1:
				_check(visuals.soldiers[i].find_child("RifleAttachment", true, false) != null,
					"Soldiers must visibly carry rifles")
				for clip in ["idle", "jog"]:
					_check(visuals.soldier_animations[i].get_animation(clip).loop_mode != Animation.LOOP_NONE,
						clip + " must loop")
					_check_clip_motion(visuals.soldier_animations[i], soldier_skeletons[0] as Skeleton3D, clip)
				visuals.soldier_animations[i].play("idle")
			var bounds: AABB = visuals._bounds(visuals.soldiers[i], Transform3D.IDENTITY)
			_check(absf(bounds.position.y - visuals.soldiers[i].global_position.y) < 0.01 and absf(bounds.size.y - 1.8) < 0.01,
				"Soldier must be 1.8 m tall with feet at the player's position: %s" % bounds)
			var helmet := visuals.soldiers[i].find_child("helmet_helmet_0", true, false) as MeshInstance3D
			_check(helmet != null, "Soldier helmet is missing")
			if helmet != null:
				var helmet_bounds: AABB = helmet.get_aabb()
				var head_center: Vector3 = helmet.global_transform * helmet_bounds.get_center()
				var body_origin: Vector3 = visuals.bodies[i].global_position
				_check(head_center.y > body_origin.y + 1.4 and absf(head_center.x - body_origin.x) < 0.4,
					"Soldier head must be upright above the body")
		_check(_mesh_count(visuals.viewmodel) > 0, "Animated viewmodel is empty")
		_check_mesh_lighting(visuals.viewmodel)
		var skeletons: Array[Node] = visuals.viewmodel.find_children("*", "Skeleton3D", true, false)
		_check(skeletons.size() == 1, "Viewmodel must have a skeleton")
		if skeletons.size() == 1:
			for clip in ["draw_first", "fire", "reload"]:
				_check_clip_motion(visuals.animation_player, skeletons[0] as Skeleton3D, clip)
		_check(visuals.viewmodel.visible, "Host must see the first-person viewmodel")
		_check(not game.session.get_node("HostPlayer").visible,
			"Local soldier must be hidden in first person")
		_check(game.session.get_node("ClientPlayer").visible,
			"Remote soldier must be visible")
		_check(visuals.viewmodel.get_parent() == game.camera,
			"Viewmodel must follow the first-person camera")
		visuals.animation_player.stop()
		visuals.set_aiming(true, 1.0)
		var sight: int = visuals.viewmodel_skeleton.find_bone("tag_sight_on_0199")
		_check(sight >= 0, "Viewmodel must have a sight attachment")
		if sight >= 0:
			var sight_world: Vector3 = visuals.viewmodel_skeleton.to_global(
				visuals.viewmodel_skeleton.get_bone_global_pose(sight).origin)
			var sight_camera: Vector3 = game.camera.to_local(sight_world)
			_check(absf(sight_camera.x) < 0.03 and absf(sight_camera.y) < 0.03 and sight_camera.z < 0,
				"ADS sight must be near the camera's aim ray: %s" % sight_camera)
		for aim in [true, false]:
			visuals.set_aiming(aim, 1.0)
			var muzzle: Vector3 = visuals.viewmodel_skeleton.to_global(
				visuals.viewmodel_skeleton.get_bone_global_pose(visuals.muzzle_bone).origin)
			var children_before := visuals.get_child_count()
			visuals._show_shot(0, game.session.get_state().players[0], true)
			var tracer := visuals.get_child(-1) as MeshInstance3D
			_check(visuals.get_child_count() == children_before + 1 and tracer != null,
				"Local shot must create a tracer")
			if tracer != null and tracer.mesh is CylinderMesh:
				var half_beam: Vector3 = tracer.global_basis.y * (tracer.mesh.height / 2.0)
				_check(minf((tracer.global_position - half_beam).distance_to(muzzle),
					(tracer.global_position + half_beam).distance_to(muzzle)) < 0.001,
					"Tracer must originate at the animated muzzle")
		visuals.set_aiming(false, 1.0)
		_check(visuals.viewmodel.position.distance_to(visuals.VIEWMODEL_HIP) < 0.001,
			"Releasing aim must restore the hip-fire view")
		var dead_state: Dictionary = game.session.get_state().duplicate(true)
		dead_state.players[0].health = 0
		visuals.update_view(dead_state)
		_check(not visuals.viewmodel.visible, "Viewmodel must be hidden when the local player is dead")
		visuals.play_fire()
		_check(not visuals.animation_player.is_playing(), "Hidden viewmodel must not play fire")
		visuals.update_view(game.session.get_state())
		_check(visuals.viewmodel.visible and visuals.animation_player.current_animation == "draw_first",
			"Viewmodel must play its draw animation when shown")
		var movement_state: Dictionary = game.session.get_state().duplicate(true)
		visuals.update_view(movement_state, 0.016)
		var standing_scale: Vector3 = visuals.soldiers[1].scale
		movement_state.players[1].crouching = true
		visuals.update_view(movement_state, 0.016)
		visuals._render_soldiers(0.05)
		_check(visuals.soldiers[1].scale.y < standing_scale.y and
			visuals.soldiers[1].scale.y > visuals.visual_scale_targets[1].y,
			"Remote crouch must transition smoothly")
		visuals._render_soldiers(1.0)
		_check(visuals.soldiers[1].scale.distance_to(visuals.visual_scale_targets[1]) < 0.001,
			"Remote crouch must reach its target height")
		movement_state.players[1].crouching = false
		visuals.update_view(movement_state, 0.016)
		visuals._render_soldiers(1.0)
		_check(visuals.soldiers[1].scale.distance_to(standing_scale) < 0.001,
			"Standing must restore the remote model's size")
		var remote_body: Node3D = game.session.get_node("ClientPlayer")
		var original_body_position := remote_body.global_position
		var original_visual_position: Vector3 = visuals.soldiers[1].global_position
		movement_state.players[1].position.x += 0.1
		visuals.update_view(movement_state, 0.016)
		visuals._render_soldiers(1.0 / 120.0)
		var rendered_position: Vector3 = visuals.soldiers[1].global_position
		_check(rendered_position.x > original_visual_position.x and
			rendered_position.x < movement_state.players[1].position.x,
			"Remote visual must interpolate between authoritative positions")
		_check(remote_body.global_position == original_body_position,
			"Visual smoothing must not move the authoritative hitbox")
		_check(visuals.soldier_animations[1].current_animation == "jog",
			"Remote position changes must start the locomotion animation")
		visuals.update_view(movement_state, 0.1)
		_check(visuals.soldier_animations[1].current_animation == "jog",
			"Locomotion must persist briefly between snapshots")
		visuals.update_view(movement_state, 0.11)
		for render_frame in 15:
			visuals._render_soldiers(1.0 / 60.0)
		_check(visuals.soldier_animations[1].current_animation == "idle",
			"Stopping must return the soldier to idle")
		movement_state.players[1].position.x += 1.0
		visuals.update_view(movement_state, 0.016)
		visuals._render_soldiers(0.0)
		_check(visuals.soldiers[1].global_position.distance_to(movement_state.players[1].position) <= 0.151,
			"Visual smoothing must keep the remote model close to its authoritative hitbox")
		visuals.soldiers[1].global_rotation.y = PI - 0.1
		visuals.visual_yaws[1] = -PI + 0.1
		visuals._render_soldiers(0.04)
		_check(absf(wrapf(visuals.soldiers[1].global_rotation.y - PI, -PI, PI)) < 0.1,
			"Visual yaw interpolation must take the short path across the angle boundary")
		movement_state.players[1].position.x += 20.0
		visuals.update_view(movement_state, 0.016)
		_check(visuals.soldiers[1].global_position.distance_to(movement_state.players[1].position) < 0.001,
			"Teleports must snap the visual to the new position")
		_check(visuals.soldier_animations[1].current_animation == "idle",
			"Teleports must not trigger the jogging animation")
		movement_state.players[1].id = 0
		visuals.update_view(movement_state, 0.016)
		movement_state.players[1].id = 2
		movement_state.players[1].position.x += 20.0
		visuals.update_view(movement_state, 0.016)
		_check(visuals.soldier_animations[1].current_animation == "idle",
			"A newly connected player must not jog because of a spawn jump")
		movement_state.players[1].position.x += 0.1
		visuals.update_view(movement_state, 0.016)
		movement_state.players[1].health = 0
		visuals.update_view(movement_state, 0.016)
		_check(visuals.soldier_animations[1].current_animation == "death" and visuals.soldiers[1].visible,
			"An eliminated opponent must play the fall animation")
		var fall_length: float = visuals.soldier_animations[1].get_animation("death").length
		visuals.update_view(movement_state, fall_length + 0.05)
		_check(not visuals.soldiers[1].visible, "The fallen model must hide after the clip ends")
		movement_state.players[1].health = 100
		visuals.update_view(movement_state, 0.016)
		_check(visuals.soldiers[1].visible and visuals.soldier_animations[1].current_animation == "idle",
			"A respawn must restore the visible standing model")
	var client_camera := Camera3D.new()
	root.add_child(client_camera)
	var client_visuals = load("res://scripts/player_visuals.gd").new()
	root.add_child(client_visuals)
	_check(await client_visuals.setup(client, client_camera), "Client visuals failed to load")
	await physics_frame
	client_visuals.update_view(client.get_state())
	if client_visuals.viewmodel != null:
		_check(client_visuals.viewmodel.visible, "Client must see the first-person viewmodel")
		_check(client_visuals.viewmodel.get_parent() == client_camera,
			"Client viewmodel must follow its first-person camera")
	_check(client.get_node("HostPlayer").visible, "Client must see the remote host")
	_check(not client.get_node("ClientPlayer").visible, "Client must not see its own soldier")
	client.hide()
	var hud: CanvasLayer = game.hud
	hud.update_state(game.session.get_state(), false)
	_check(not hud.visible, "HUD must hide when controls are inactive")
	hud.update_state(game.session.get_state(), true)
	_check(hud.visible and hud.team_label.text == "TEAL", "Host HUD must show the teal team")
	var hit_state: Dictionary = game.session.get_state().duplicate(true)
	hit_state.players[1].damage_dealt = 25
	hud.update_state(hit_state, true)
	_check(not hud.hit_indicator.visible, "Another player's damage must not show as a local hit")
	hit_state.players[0].damage_dealt = 30
	hud.update_state(hit_state, true)
	_check(hud.hit_indicator.visible and hud.hit_indicator.text == "30", "HUD must show confirmed damage")
	hud.update_state(game.session.get_state(), true)
	_check(not hud.hit_indicator.visible, "Reset damage totals must clear hit feedback")
	var hurt_state: Dictionary = game.session.get_state().duplicate(true)
	hurt_state.players[0].shield -= 25
	hud.update_state(hurt_state, true)
	_check(hud.damage_indicator.visible, "Damage must be visible to the player")
	hud.update_state(game.session.get_state(), true)
	_check(not hud.damage_indicator.visible, "Restored health must clear damage feedback")
	_check(hud.health_bar.value == 100 and hud.health_label.text == "100",
		"HUD must show replicated local health")
	_check(hud.shield_bar.value == 100 and hud.shield_label.text == "100",
		"HUD must show replicated local shield")
	_check(hud.ammo_label.text == "30 / 30", "HUD must show the authoritative magazine")
	_check(hud.phase_label.text == "IN GAME" and hud.crosshair.visible,
		"HUD must show the match phase and crosshair")
	hud.update_state(client.get_state(), true)
	_check(hud.team_label.text == "ORANGE", "Client HUD must show the orange team")
	var hud_dead_state: Dictionary = client.get_state().duplicate(true)
	hud_dead_state.players[1].health = 0
	hud_dead_state.phase = 2
	hud_dead_state.winner_id = 1
	hud.update_state(hud_dead_state, true)
	_check(hud.health_bar.value == 0 and not hud.crosshair.visible,
		"HUD must show elimination and hide the crosshair")
	_check(hud.phase_label.text == "MATCH OVER" and hud.result_label.text == "TEAL WINS",
		"HUD must show the authoritative match winner")
	root.grab_focus()
	await process_frame
	await process_frame
	game.yaw = PI / 2
	game._capture()
	var press := InputEventKey.new()
	press.physical_keycode = KEY_W
	press.keycode = KEY_W
	press.pressed = true
	Input.parse_input_event(press)
	for _frame in range(40):
		await physics_frame
	var release := InputEventKey.new()
	release.physical_keycode = KEY_W
	release.keycode = KEY_W
	release.pressed = false
	Input.parse_input_event(release)
	var player: Dictionary = game.session.get_state().players[0]
	_check(player.position.x > -17.5, "WASD input did not move out of the arena spawn")
	_check(absf(game.camera.position.y - player.position.y - 1.63) < 0.01, "Wrong first-person eye height")
	_check(game.camera.position.distance_to(player.position + Vector3(0, 1.63, 0)) < 0.2, "Camera did not follow C++ player")
	var crouch := InputEventKey.new()
	crouch.keycode = KEY_CTRL
	crouch.pressed = true
	Input.parse_input_event(crouch)
	for _frame in range(8):
		await physics_frame
	player = game.session.get_state().players[0]
	_check(player.crouching and absf(game.camera.position.y - player.position.y - 0.92) < 0.01,
		"Ctrl must crouch and lower the first-person camera")
	crouch.pressed = false
	Input.parse_input_event(crouch)
	for _frame in range(8):
		await physics_frame
	_check(not game.session.get_state().players[0].crouching, "Releasing Ctrl must stand when clear")
	var crouch_c := InputEventKey.new()
	crouch_c.physical_keycode = KEY_C
	crouch_c.keycode = KEY_C
	crouch_c.pressed = true
	Input.parse_input_event(crouch_c)
	for _frame in range(8):
		await physics_frame
	_check(game.session.get_state().players[0].crouching, "Holding C must crouch")
	crouch_c.pressed = false
	Input.parse_input_event(crouch_c)
	for _frame in range(8):
		await physics_frame
	_check(not game.session.get_state().players[0].crouching, "Releasing C must stand when clear")
	var ground_y: float = game.session.get_state().players[0].position.y
	var jump := InputEventKey.new()
	jump.keycode = KEY_SPACE
	jump.physical_keycode = KEY_SPACE
	jump.pressed = true
	Input.parse_input_event(jump)
	await physics_frame
	jump.pressed = false
	Input.parse_input_event(jump)
	var peak := ground_y
	for _frame in range(100):
		await physics_frame
		peak = maxf(peak, game.session.get_state().players[0].position.y)
	_check(peak > ground_y + 0.8, "Space must jump above the ground: ground=%f peak=%f position=%s" %
		[ground_y, peak, game.session.get_state().players[0].position])
	_check(absf(game.session.get_state().players[0].position.y - ground_y) < 0.08,
		"Player must land after jumping")
	var mouse := InputEventMouseMotion.new()
	mouse.relative = Vector2(20, -20)
	game._input(mouse)
	_check(game.camera.rotation.x > 0, "Mouse look must update before the next physics tick")
	await physics_frame
	_check(game.pitch > 0, "Mouse input did not update pitch")
	_check(game.camera.rotation.x > 0, "Camera did not use first-person aim")
	_check(not game.menu.visible, "Menu should be hidden while playing")
	var aim := InputEventMouseButton.new()
	aim.button_index = MOUSE_BUTTON_RIGHT
	aim.pressed = true
	game._input(aim)
	for _frame in range(12):
		await physics_frame
	_check(game.aiming and game.camera.fov < 60.0, "Right mouse must zoom the camera")
	aim.pressed = false
	game._input(aim)
	for _frame in range(12):
		await physics_frame
	_check(not game.aiming and game.camera.fov > 68.0, "Releasing right mouse must restore the view")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	game._input(click)
	var local_tracer_seen := false
	for _frame in range(5):
		await physics_frame
		local_tracer_seen = local_tracer_seen or visuals.find_child("ShotTracer", false, false) != null
	_check(visuals.animation_player.current_animation == "fire", "Fire input must play the fire animation")
	_check(game.session.get_state().players[0].ammo == 29, "A shot must consume ammunition")
	_check(local_tracer_seen, "A confirmed local shot must show a visible tracer")
	var remote_state: Dictionary = game.session.get_state().duplicate(true)
	visuals.update_view(remote_state)
	var old_tracers: int = visuals.find_children("*", "MeshInstance3D", false, false).size()
	remote_state.players[1].shots_fired += 1
	visuals.update_view(remote_state)
	_check(visuals.find_children("*", "MeshInstance3D", false, false).size() > old_tracers,
		"A confirmed remote shot must show a visible tracer")
	_check(visuals.upper_animations[1].current_animation == "fire",
		"A confirmed remote shot must play the soldier firing animation")
	# A strafing bot can fire or reload at any point in a stride. Check the
	# actual ankle pose as well as the selected clips.
	var leg_player: AnimationPlayer = visuals.soldier_animations[1]
	var rig: Skeleton3D = visuals.soldiers[1].find_children("*", "Skeleton3D", true, false)[0]
	var ankle := rig.find_bone("foot_l")
	for action in ["fire", "reload"]:
		remote_state.players[1].position.x += 0.15
		remote_state.players[1].yaw = 0.0
		if action == "fire":
			remote_state.players[1].shots_fired += 1
		else:
			remote_state.players[1].reloading = true
		visuals.update_view(remote_state, 1.0 / 60.0)
		visuals._render_soldiers(1.0 / 60.0)
		_check(leg_player.current_animation == "jog" and visuals.upper_animations[1].current_animation == action,
			"A moving " + action + " must keep the legs jogging")
		_check(absf(visuals.stride_directions[1].target_angle + PI / 2) < 0.02,
			"A right strafe must turn the stride sideways")
		leg_player.advance(0.15)
		leg_player.seek(0, true)
		var start_foot := rig.get_bone_global_pose(ankle).origin
		leg_player.seek(0.23, true)
		visuals.upper_animations[1].advance(0.12)
		_check(rig.get_bone_global_pose(ankle).origin.distance_to(start_foot) > 0.15,
			"Boot must travel through the stride during " + action)
	for _frame in range(32):
		await physics_frame
	var held_ammo: int = game.session.get_state().players[0].ammo
	_check(held_ammo <= 26 and held_ammo >= 25, "Held trigger must repeat at the rifle cadence")
	click.pressed = false
	game._input(click)
	for _frame in range(20):
		await physics_frame
	_check(game.session.get_state().players[0].ammo == held_ammo, "Releasing the trigger must stop firing")
	var reload := InputEventKey.new()
	reload.keycode = KEY_R
	reload.pressed = true
	game._input(reload)
	for _frame in range(8):
		await physics_frame
	_check(visuals.animation_player.current_animation == "reload", "R must start the reload animation")
	_check(game.session.get_state().players[0].reloading, "Reload must be authoritative")
	var args := OS.get_cmdline_user_args()
	var capture_index := args.find("--capture")
	if capture_index != -1 and capture_index + 1 < args.size():
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		_check(image.save_png(args[capture_index + 1]) == OK, "Could not save visual test")
	client.stop_game()
	game.session.stop_game()
	await physics_frame
	await physics_frame
	_check(game.menu.visible and not game.controls_active, "Disconnect did not restore the menu")
	game._start_solo()
	_check(game.session.get_state().solo and game.session.get_state().phase == 1,
		"Solo button must start a bot match")
	var grenade := InputEventKey.new()
	grenade.keycode = KEY_G
	grenade.pressed = true
	game._input(grenade)
	for _frame in range(10):
		if game.session.get_state().grenades[0].active:
			break
		await physics_frame
	_check(game.session.get_state().grenades[0].active, "G must throw a grenade in solo mode")
	game.session.stop_game()
	client.free()
	client_visuals.free()
	client_camera.free()
	game.free()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# The mixer releases stopped WAV playbacks on its own thread after scene teardown.
	await create_timer(0.15, true, false, true).timeout
	if errors.is_empty():
		print("FIRETEAM_GAME_SMOKE PASS: real arena, keyboard, mouse, first-person camera, session UI")
		quit(0)
	else:
		quit(1)
