extends SceneTree

var errors: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(condition: bool, message: String) -> void:
	if not condition:
		errors.append(message)
		push_error(message)

func _check_crouch_clearance(session: Node3D, body_name: String) -> void:
	session.set_input(0, 0, 0, 0, false, false, false, true)
	for frame in range(4):
		await physics_frame
	var player: Dictionary = session.get_state().players[0]
	var body := session.get_node(body_name) as CharacterBody3D
	var collision := body.find_children("*", "CollisionShape3D", false, false)[0] as CollisionShape3D
	_check(player.crouching and is_equal_approx(collision.shape.height, 1.1),
		"Crouching must shrink the authoritative collision capsule")
	var feet: Vector3 = player.position
	var world := body.get_world_3d().direct_space_state
	var high := PhysicsRayQueryParameters3D.create(feet + Vector3(-2, 1.6, 0), feet + Vector3(2, 1.6, 0), 2)
	var low := PhysicsRayQueryParameters3D.create(feet + Vector3(-2, 0.8, 0), feet + Vector3(2, 0.8, 0), 2)
	_check(world.intersect_ray(high).is_empty() and world.intersect_ray(low).get("collider") == body,
		"Crouched hitbox must be hittable low and missed above its head")
	var ceiling := StaticBody3D.new()
	ceiling.collision_layer = 1
	var ceiling_shape := BoxShape3D.new()
	ceiling_shape.size = Vector3(1, 0.2, 1)
	var ceiling_collision := CollisionShape3D.new()
	ceiling_collision.shape = ceiling_shape
	ceiling.add_child(ceiling_collision)
	root.add_child(ceiling)
	ceiling.global_position = feet + Vector3.UP * 1.35
	await physics_frame
	await physics_frame
	session.set_input(0, 0, 0, 0, false, false, false, false)
	for frame in range(4):
		await physics_frame
	_check(session.get_state().players[0].crouching and is_equal_approx(collision.shape.height, 1.1),
		"Overhead cover must prevent standing")
	ceiling.queue_free()
	await physics_frame
	for frame in range(4):
		await physics_frame
	_check(not session.get_state().players[0].crouching and is_equal_approx(collision.shape.height, 1.8),
		"Player must stand after overhead cover is removed")

func _check_jump_collision(session: Node3D) -> void:
	var feet: Vector3 = session.get_state().players[0].position
	var ceiling := StaticBody3D.new()
	ceiling.collision_layer = 1
	var ceiling_shape := BoxShape3D.new()
	ceiling_shape.size = Vector3(1.5, 0.2, 1.5)
	var collision := CollisionShape3D.new()
	collision.shape = ceiling_shape
	ceiling.add_child(collision)
	root.add_child(ceiling)
	ceiling.global_position = feet + Vector3.UP * 2.15
	await physics_frame
	await physics_frame
	session.set_input(0, 0, 0, 0, false, false, false, false, true)
	var peak := feet.y
	for frame in range(80):
		await physics_frame
		peak = maxf(peak, session.get_state().players[0].position.y)
	_check(peak > feet.y + 0.1 and peak < feet.y + 0.35,
		"Jump must stop at an overhead obstacle: ground=%f peak=%f" % [feet.y, peak])
	_check(absf(session.get_state().players[0].position.y - feet.y) < 0.08,
		"Player must land after hitting a ceiling")
	ceiling.queue_free()

func _run() -> void:
	var game = load("res://scenes/team_game.tscn").instantiate()
	root.add_child(game)
	var first := FireteamTeamSession.new()
	var second := FireteamTeamSession.new()
	root.add_child(first)
	root.add_child(second)
	game.session.session_error.connect(func(message: String): errors.append(message))
	first.session_error.connect(func(message: String): errors.append(message))
	second.session_error.connect(func(message: String): errors.append(message))
	_check(game.session.host_game(0), "Team host did not start")
	_check(first.join_game("127.0.0.1", game.session.get_state().port), "First teammate could not connect")
	for frame in range(300):
		if first.get_state().connected:
			break
		await physics_frame
	_check(first.get_state().connected, "First teammate did not reach lobby")
	_check(first.get_state().phase == 0, "Match must wait for host start")
	game.start_button.pressed.emit()
	_check(game.session.get_state().phase == 1, "Host start button must start team match")
	for frame in range(300):
		if first.get_state().phase == 1:
			break
		await physics_frame
	_check(first.get_state().phase == 1, "First teammate did not receive team match")
	await physics_frame
	await physics_frame
	_check(game.player_visuals.soldiers.size() == 20, "Twenty soldier visuals must load")
	_check(not game.session.get_node("TeamPlayer1").visible, "Local model must be hidden")
	_check(game.session.get_node("TeamPlayer11").visible, "Opponent must be visible")
	_check(game.hud.phase_label.text.contains("0 - 0"), "HUD must show team score")
	var feedback: Dictionary = game.session.get_state().duplicate(true)
	game.hud.update_state(feedback, true)
	feedback.players[0].shield = 0
	feedback.players[0].last_attacker = 11
	feedback.players[0].yaw = 0
	feedback.players[10].position = feedback.players[0].position + Vector3.RIGHT * 4
	game.hud.update_state(feedback, true)
	_check(game.hud.shield_sound.playing and game.hud.damage_indicator.text == "RIGHT", "Shield break and right-side damage must reach the local HUD")
	feedback.players[0].health = 0
	feedback.players[0].tag = "SCOUT"
	feedback.players[10].tag = "VIPER"
	feedback.players[10].controller = 1
	game.hud.update_state(feedback, true)
	_check(game.hud.feed.text.contains("VIPER  eliminated  SCOUT"), "Kill feed must name the credited attacker and victim")
	for seconds in [3.9, 2.8, 1.7, 0.1]:
		feedback.players[0].respawn_remaining = seconds
		game.hud.update_state(feedback, true)
		_check(game.hud.respawn_popup.visible and game.hud.respawn_countdown.text == "Respawn in %d" % ceili(seconds),
			"Death popup must count down using the local player's timer")
	feedback.players[0].health = 100
	feedback.players[0].respawn_remaining = 0.0
	game.hud.update_state(feedback, true)
	_check(game.hud.respawn_popup.visible and game.hud.respawn_title.text == "RESPAWNED" and game.hud.respawn_countdown.text == "0",
		"Respawn must show zero even when the last dead snapshot had time remaining")
	game.hud.update_state(feedback, true)
	game.hud._process(0.7)
	_check(not game.hud.respawn_popup.visible, "Respawn confirmation must clear automatically")
	feedback.players[10].health = 0
	game.hud.update_state(feedback, true)
	_check(not game.hud.respawn_popup.visible, "Another player's death must not open the local popup")
	feedback.players[0].health = 0
	game.hud.update_state(feedback, true)
	var completed: Dictionary = game.session.get_state().duplicate(true)
	completed.phase = 2
	completed.scores[0] = 75
	completed.winner_id = 1
	game.hud.update_state(completed, false)
	_check(not game.hud.respawn_popup.visible, "Match end must dismiss the respawn popup")
	_check(game.hud.visible and game.hud.result_label.text == "TEAL WINS",
		"Team result must remain visible while the menu is open")
	var shot_direction: Vector3 = game.session.get_state().players[11].position - game.session.get_state().players[1].position
	var shot_yaw := atan2(shot_direction.x, -shot_direction.z)
	var shot_pitch := atan2(shot_direction.y, Vector2(shot_direction.x, shot_direction.z).length())
	_check(first.set_input(0, 0, shot_yaw, shot_pitch, true, false, true), "Teammate input failed")
	var remote_shot := false
	var remote_grenade := false
	for frame in range(60):
		var host_state: Dictionary = game.session.get_state()
		remote_shot = host_state.players[1].ammo == 29 and host_state.players[1].shots_fired == 1
		remote_grenade = first.get_state().grenades[1].active
		if remote_shot and remote_grenade:
			break
		await physics_frame
	_check(remote_shot, "Teammate shot must be accepted by the host")
	_check(remote_grenade, "Teammate grenade must replicate")
	_check(first.set_input(0, 0, shot_yaw, shot_pitch, false, false, false, true), "Teammate crouch input failed")
	for frame in range(60):
		if first.get_state().players[1].crouching:
			break
		await physics_frame
	_check(first.get_state().players[1].crouching and game.session.get_state().players[1].crouching,
		"Teammate crouch must be authoritative and replicated")
	_check(game.session.damage_player(2, 11, 25), "Could not apply teammate damage")
	for frame in range(60):
		if first.get_state().players[1].damage_dealt == 25:
			break
		await physics_frame
	_check(first.get_state().players[1].damage_dealt == 25 and first.get_state().players[0].damage_dealt == 0,
		"Confirmed damage must replicate only to the attacking teammate")
	var initial: Vector3 = game.session.get_state().players[11].position
	var greatest_distance := 0.0
	for frame in range(100):
		await physics_frame
		greatest_distance = maxf(greatest_distance, game.session.get_state().players[11].position.distance_to(initial))
	_check(greatest_distance > 0.1, "Opponent bot must move even while engaging")
	_check(game.session.damage_player(11, 3, 30), "Could not damage allied bot")
	_check(game.session.get_state().players[2].shield < 100, "Fixture must damage the bot first")
	_check(second.join_game("127.0.0.1", game.session.get_state().port), "Late teammate could not connect")
	for frame in range(300):
		if second.get_state().connected:
			break
		await physics_frame
	_check(second.get_state().local_player_id == 3, "Late teammate must replace allied bot")
	_check(second.get_state().players[2].shield == 100, "Late join must restore shield")
	_check(game.session.damage_player(1, 11, 200), "Could not eliminate opponent")
	for frame in range(120):
		if first.get_state().scores[0] == 1:
			break
		await physics_frame
	_check(first.get_state().scores[0] == 1, "Elimination score must replicate")
	_check(first.get_state().players[10].health == 0, "Elimination must replicate")
	_check(first.get_state().players[10].respawn_remaining > 0, "Respawn timer must replicate")
	game.grenade_pending = true
	for frame in range(60):
		if game.session.get_state().grenades[0].active:
			break
		await physics_frame
	_check(game.session.get_state().grenades[0].active, "Host grenade must spawn")
	second.stop_game()
	for frame in range(300):
		if game.session.get_state().players[2].controller == 2:
			break
		await physics_frame
	_check(game.session.get_state().players[2].controller == 2, "Disconnected teammate must become a bot")
	var respawned := false
	for frame in range(720):
		var player: Dictionary = game.session.get_state().players[10]
		if player.health == 100 and player.shield == 100:
			respawned = true
			break
		await physics_frame
	_check(respawned, "Eliminated player must respawn with health and shield")
	game.session.stop_game()
	first.stop_game()
	var probe := FireteamTeamSession.new()
	root.add_child(probe)
	var combat = load("res://scripts/combat.gd").new()
	root.add_child(combat)
	combat.setup(probe)
	_check(probe.host_game(0) and probe.start_match(), "Could not start combat probe")
	await physics_frame
	await physics_frame
	combat._on_shot_fired(1, PI / 2.0, 0.0, 25, 300.0)
	_check(probe.get_state().players[10].shield == 100, "Central freight must block the spawn-to-spawn shot")
	var enemy: Vector3 = probe.get_state().players[10].position
	combat._explode(enemy + Vector3.UP, 1)
	_check(probe.get_state().players[10].shield == 0 and probe.get_state().players[10].health == 100, "Grenade blast must remove the opponent shield")
	_check(probe.get_state().players[1].health == 100 and probe.get_state().players[1].shield == 100,
		"Team grenade must not damage allies")
	await _check_crouch_clearance(probe, "TeamPlayer1")
	await _check_jump_collision(probe)
	probe.stop_game()
	combat.queue_free()
	probe.queue_free()
	var duel := FireteamSession.new()
	root.add_child(duel)
	_check(duel.host_solo(), "Could not start duel crouch probe")
	await physics_frame
	await _check_crouch_clearance(duel, "HostPlayer")
	duel.stop_game()
	duel.queue_free()
	if errors.is_empty():
		print("FIRETEAM_TEAM_GAME_SMOKE PASS")
		quit(0)
	else:
		quit(1)
