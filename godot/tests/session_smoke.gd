extends SceneTree

var errors: Array[String] = []
var fire_count := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(condition: bool, message: String) -> void:
	if not condition:
		errors.append(message)
		push_error(message)

func _wait_for(predicate: Callable, label: String) -> void:
	for _frame in range(240):
		if predicate.call():
			return
		await physics_frame
	_check(false, "Timed out: " + label)

func _shoot(session: FireteamSession, yaw: float, pitch: float = 0.0) -> void:
	var player_id: int = session.get_state().local_player_id
	var previous: int = session.get_state().players[player_id - 1].shots_fired
	session.set_input(0, 0, yaw, pitch, true)
	await _wait_for(func(): return session.get_state().players[player_id - 1].shots_fired > previous, "shot")

func _cooldown() -> void:
	for _frame in range(20):
		await physics_frame

func _run() -> void:
	load("res://tests/test_floor.gd").add_floor(root)
	var host := FireteamSession.new()
	var client := FireteamSession.new()
	root.add_child(host)
	root.add_child(client)
	host.session_error.connect(func(message: String): errors.append(message))
	client.session_error.connect(func(message: String): errors.append(message))
	host.fire_requested.connect(func(_id: int): fire_count += 1)
	var combat = load("res://scripts/combat.gd").new()
	root.add_child(combat)
	combat.setup(host)

	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1, 4, 8)
	shape.shape = box
	wall.add_child(shape)
	root.add_child(wall)
	wall.position = Vector3(-16, 2, 0)
	await physics_frame
	_check(host.host_game(0), "Host failed to bind")
	_check(client.join_game("127.0.0.1", host.get_state().port), "Client failed to join")
	await _wait_for(func(): return client.get_state().phase == 1, "two-player match")
	_check(host.get_state().local_player_id == 1, "Host ID must be 1")
	_check(client.get_state().local_player_id == 2, "Client ID must be 2")

	await _shoot(host, PI / 2)
	_check(host.get_state().players[1].health == 100, "Cover must block shots")
	_check(host.get_state().players[0].ammo == 29, "Blocked shots must consume ammunition")
	await _cooldown()
	await _shoot(host, 0)
	_check(host.get_state().players[1].health == 100, "Shots aimed away must miss")
	wall.collision_layer = 0
	await _cooldown()
	await _shoot(host, PI / 2, 0.5)
	_check(host.get_state().players[1].health == 100, "Shots aimed above a player must miss")
	await _cooldown()
	await _shoot(host, PI / 2)
	await _wait_for(func(): return client.get_state().players[1].shield == 75, "host hit replicated to client")
	await _shoot(client, -PI / 2)
	await _wait_for(func(): return host.get_state().players[0].shield == 75, "client hit resolved by host")
	for _shot in range(7):
		await _cooldown()
		await _shoot(host, PI / 2)
	await _wait_for(func(): return client.get_state().phase == 2, "shooting produces a match result")
	_check(client.get_state().winner_id == 1, "Combat winner must be the host")
	_check(host.restart_match(), "Combat rematch failed")
	await _wait_for(func(): return client.get_state().phase == 1, "combat rematch")
	_check(client.get_state().players[0].ammo == 30, "Rematch must reset ammunition")
	host.set_input(0, 0, PI / 2, 0, false, false, true)
	client.set_input(0, 0, -PI / 2, 0, false, false, true)
	await _wait_for(func(): return client.get_state().grenades[0].active and client.get_state().grenades[1].active,
		"host and client grenades replicated")
	await _wait_for(func(): return not client.get_state().grenades[0].active and not client.get_state().grenades[1].active,
		"grenade fuses")
	_check(host.get_state().players[0].health == 100 and host.get_state().players[1].health == 100,
		"Distant grenades must not damage either player")
	wall.collision_layer = 1
	await physics_frame

	for _frame in range(90):
		host.set_input(0, 1, PI / 2, 0.2, false)
		client.set_input(0, 1, 0, -0.1, false)
		await physics_frame
	host.set_input(0, 0, PI / 2, 0.2, true)
	client.set_input(0, 0, 0, -0.1, false)
	await _wait_for(func(): return fire_count > 0, "C++ fire integration signal")
	_check(host.get_state().players[0].position.x < -16.7, "Host passed through Godot collision")
	_check(host.get_state().players[0].position.x > -18, "Host movement did not run")
	_check(host.get_state().players[1].position.z < -1, "Client input did not move authoritative player")
	await _wait_for(func():
		return client.get_state().players[1].position.distance_to(host.get_state().players[1].position) < 0.01,
		"replicated positions")

	_check(host.damage_player(2, 200), "Host combat API failed")
	await _wait_for(func(): return client.get_state().phase == 2, "replicated match end")
	_check(client.get_state().winner_id == 1, "Wrong replicated winner")
	_check(host.restart_match(), "Rematch failed")
	await _wait_for(func(): return client.get_state().phase == 1, "replicated rematch")
	_check(client.get_state().players[1].health == 100, "Rematch did not restore health")
	client.stop_game()
	await _wait_for(func(): return host.get_state().phase == 0, "disconnect returns host to lobby")
	_check(host.get_state().players[1].id == 0, "Disconnected slot was not cleared")
	_check(client.join_game("127.0.0.1", host.get_state().port), "Reconnect failed")
	await _wait_for(func(): return client.get_state().phase == 1, "reconnected match")
	_check(client.get_state().players[1].health == 100, "Reconnect did not reset health")
	_check(client.get_state().players[1].position.distance_to(Vector3(18, 0, 0)) < 0.01, "Reconnect did not reset spawn")
	client.stop_game()
	host.stop_game()
	_check(host.host_solo(), "Solo match failed to start")
	_check(host.get_state().solo and host.get_state().phase == 1, "Solo match must start with a bot")
	for _frame in range(60):
		await physics_frame
	_check(host.get_state().players[1].shots_fired == 0, "Bot must not fire through cover")
	_check(host.get_state().players[1].position.distance_to(Vector3(18, 0, 0)) > 0.1,
		"Bot must patrol when the player is hidden")
	combat._explode(Vector3(-15, 1, 0))
	_check(host.get_state().players[0].health == 100, "Cover must block grenade blasts")
	host.set_input(0, 0, PI / 2, 0, false, false, true)
	await _wait_for(func(): return host.get_state().grenades[0].active, "solo grenade")
	combat.grenades[0].freeze = true
	combat.grenades[0].global_position = Vector3(-18, 1, 3)
	await _wait_for(func(): return not host.get_state().grenades[0].active, "solo grenade explosion")
	_check(host.get_state().players[0].shield < 100, "Grenade fuse must apply nearby blast damage")
	wall.collision_layer = 0
	var shield_after_blast: int = host.get_state().players[0].shield
	await _wait_for(func(): return host.get_state().players[0].shield < shield_after_blast, "bot hits visible player")
	host.stop_game()
	host.free()
	client.free()
	wall.free()
	combat.free()
	if errors.is_empty():
		print("FIRETEAM_GODOT_SMOKE PASS: extension, movement, cover, host/client shots, damage, winner, rematch, disconnect, reconnect")
		quit(0)
	else:
		quit(1)
