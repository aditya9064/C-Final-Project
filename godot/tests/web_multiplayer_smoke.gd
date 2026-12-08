extends SceneTree

var errors: Array[String] = []

class VisualSession extends Node3D:
	signal shot_fired(player_id: int, yaw: float, pitch: float, damage: int, shot_range: float)
	signal grenade_thrown(player_id: int, yaw: float, pitch: float)
	var state := {
		"team_mode": true, "host": true, "active": true, "phase": 1, "solo": false,
		"players": [], "grenades": [],
	}

	func _init() -> void:
		for index in range(20):
			state.players.append({"id": index + 1, "controller": 1 if index == 0 else 2})
			state.grenades.append({"active": false, "position": Vector3.ZERO})

	func get_state() -> Dictionary:
		return state


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	if not condition:
		errors.append(message)
		push_error(message)


func _check_prediction_correction() -> void:
	var body := CharacterBody3D.new()
	root.add_child(body)
	var prediction := preload("res://scripts/first_person_prediction.gd").new()
	prediction.attach(body)
	var player := {"health":100, "ammo":30, "max_ammo":30, "reloading":false,
		"position":Vector3.ZERO, "grounded":true, "vertical_speed":0.0, "crouching":false}
	prediction.reconcile(player, 0)
	var forward := [0.0, 1.0, 0.0, 0.0, false, false, false, false, false, false]
	for seq in range(1, 9):
		prediction.apply(seq, forward, player)
	var confirmed: Dictionary = prediction.history[2]
	player.position = confirmed.position + Vector3.RIGHT * 0.004
	player.grounded = confirmed.grounded
	player.vertical_speed = confirmed.vertical_speed
	var endpoint := body.position
	prediction.reconcile(player, 3)
	_check(body.position.is_equal_approx(endpoint) and prediction.history.size() == 5,
		"A rounded confirmation should preserve the already predicted path")
	var view_before := prediction.render_position(0.5, 0.0)
	player.position = prediction.history[0].position + Vector3.RIGHT * 0.18
	player.vertical_speed = prediction.history[0].vertical_speed
	prediction.reconcile(player, 4)
	_check(is_equal_approx(body.position.x, endpoint.x + 0.18) and prediction.history.size() == 4,
		"A genuine server correction must reposition the predicted collision body")
	_check(prediction.render_position(0.5, 0.0).is_equal_approx(view_before),
		"A small correction must keep the first-person camera continuous")
	_check(absf(prediction.render_position(1.0, 0.4).x - body.position.x) < 0.001,
		"The view must settle onto the authoritative path")
	player.position = Vector3(10, 5, 10)
	prediction.reconcile(player, 8)
	_check(prediction.render_position(0.0, 0.0).is_equal_approx(player.position),
		"A teleport must immediately reset the view")
	prediction.detach()
	prediction.collider.free()
	body.free()


func _run() -> void:
	_check_prediction_correction()
	var visual_session := VisualSession.new()
	root.add_child(visual_session)
	var visual_combat = load("res://scripts/combat.gd").new()
	root.add_child(visual_combat)
	visual_combat.setup(visual_session)
	visual_combat.set_physics_process(false)
	visual_session.state.grenades[0] = {"active": true, "position": Vector3(1, 2, 3)}
	visual_combat._physics_process(0.0)
	visual_session.state.players[0].controller = 2
	visual_session.state.grenades[0].active = false
	visual_combat._physics_process(0.0)
	_check(visual_combat.find_child("GrenadeExplosion", false, false) == null,
		"A departing player's cancelled grenade must not explode visually")
	visual_session.state.grenades[0].active = true
	visual_combat._physics_process(0.0)
	visual_session.state.grenades[0].active = false
	visual_combat._physics_process(0.0)
	_check(visual_combat.find_child("GrenadeExplosion", false, false) != null,
		"A completed remote grenade must show an explosion")
	await create_timer(0.8).timeout
	_check(visual_combat.find_child("GrenadeExplosion", false, false) == null,
		"Explosion effects must clean themselves up")
	visual_combat.queue_free()
	visual_session.queue_free()
	var host = load("res://scenes/web_host.tscn").instantiate()
	host.listen_port = 0
	root.add_child(host)
	var port: int = host.listener.get_local_port()
	var clients: Array = []
	var code := ""
	var denials: Array[String] = []
	for index in range(20):
		var client = load("res://scripts/web_team_session.gd").new()
		root.add_child(client)
		client.session_error.connect(func(message):
			if message == "Only the lobby admin can start a round.":
				denials.append(message)
			else:
				_check(false, "Client error: " + message)
		)
		if index == 0:
			_check(client.create_lobby("127.0.0.1", port, 1, "ADMIN"), "Could not create a room")
		else:
			_check(client.join_game("127.0.0.1", port, 1 if index < 10 else 2, "TEST-%d" % index, code), "Could not join by code")
		clients.append(client)
		for frame in range(360):
			if client.get_state().local_player_id == index + 1:
				break
			await physics_frame
		_check(client.get_state().local_player_id == index + 1, "Wrong browser player slot")
		if index == 0:
			code = client.get_state().room_code
			_check(not code.is_empty(), "Creator must receive an invite code")
			_check(client.get_state().players.filter(func(p): return p.controller == 0).size() == 19, "Waiting room must have 19 empty seats")
		_check(client.get_state().phase == 0, "Joining must never start a round")
	_check(not clients[0].get_state().host and not clients[1].get_state().host,
		"The dedicated server owns the match")
	var extra = load("res://scripts/web_team_session.gd").new()
	root.add_child(extra)
	var full := {"message": ""}
	extra.session_error.connect(func(message): full.message = message)
	_check(extra.join_game("127.0.0.1", port, 0, "EXTRA", code), "Could not attempt to join the full match")
	for frame in range(240):
		if not full.message.is_empty():
			break
		await physics_frame
	_check(not full.message.is_empty() and not extra.active, "Twenty-first browser was not rejected")
	extra.queue_free()
	_check(clients[1].start_match(), "Non-admin start request should reach the server")
	for frame in range(120):
		if not denials.is_empty():
			break
		await physics_frame
	_check(not denials.is_empty() and clients[0].state.phase == 0, "Server must reject a non-admin start")
	var other = load("res://scripts/web_team_session.gd").new()
	root.add_child(other)
	other.create_lobby("127.0.0.1", port, 2, "OTHER")
	for frame in range(120):
		if other.state.connected:
			break
		await physics_frame
	var other_code: String = other.state.room_code
	_check(other.state.connected and other_code != code and other.state.admin_seat == 11, "Separate room must have its own admin and code")
	_check(clients[0].start_match(), "Admin could not start the first room")
	for frame in range(360):
		if clients.all(func(client): return client.get_state().phase == 1):
			break
		await physics_frame
	_check(clients.all(func(client): return client.get_state().phase == 1), "Match start did not reach all clients")
	_check(other.state.phase == 0 and other.state.players[0].controller == 0, "Starting a room must leave other rooms waiting")
	other.start_match()
	for frame in range(120):
		if other.state.phase == 1:
			break
		await physics_frame
	_check(other.state.players.filter(func(p): return p.controller == 2).size() == 19, "A solo admin must get 19 bots at start")
	_check(host.rooms[code].session.get_world_3d() != host.rooms[other_code].session.get_world_3d(), "Rooms need separate physics worlds")
	other.stop_game()
	for frame in range(120):
		if not host.rooms.has(other_code):
			break
		await physics_frame
	_check(not host.rooms.has(other_code) and host.rooms.has(code), "Leaving the last seat must close only that room")
	other.queue_free()
	var combat = load("res://scripts/combat.gd").new()
	root.add_child(combat)
	combat.setup(clients[0])
	var teammate_combat = load("res://scripts/combat.gd").new()
	root.add_child(teammate_combat)
	teammate_combat.setup(clients[1])
	# Two unevenly spaced arrivals must yield intermediate render poses without
	# changing the confirmed position used for gameplay.
	var observer = clients[0]
	var received: Array = observer.received_poses
	observer.received_poses = [
		{"time":1000, "players":[[0,0,0]]},
		{"time":1080, "players":[[40,0,0]]},
		{"time":1160, "players":[[80,0,0]]}
	]
	var midpoint: Dictionary = observer.render_window(1160)
	_check(is_equal_approx(midpoint.blend, 0.5) and midpoint.first[0][0] == 0 and midpoint.second[0][0] == 40,
		"Remote render clock must interpolate between arrivals")
	var stalled: Dictionary = observer.render_window(1600)
	_check(stalled.blend == 1 and stalled.second[0][0] == 80, "Lost packets must hold the latest pose")
	observer.received_poses = received
	var delayed = clients[18]
	var confirmed: Dictionary = delayed.state.players[18].duplicate()
	var predicted_shots := []
	delayed.local_shot.connect(func(pose): predicted_shots.append(pose))
	# Withhold acknowledgments for six simulation steps (100 ms).
	delayed.set_physics_process(false)
	for tick in 6:
		delayed.set_input(0, 1, 0, 0, tick == 0, false, false, false, false)
		await physics_frame
	var predicted: Vector3 = delayed.prediction.body.position
	_check(predicted.z < confirmed.position.z - 0.35 and predicted_shots.size() == 1,
		"Local movement and firing must respond before a server acknowledgment")
	_check(delayed.state.players[18].position == confirmed.position and delayed.state.players[18].damage_dealt == confirmed.damage_dealt,
		"Prediction must leave confirmed positions and damage untouched")
	delayed.set_input(0, 0, 0, 0, false, false, false, false, false)
	delayed.set_physics_process(true)
	for tick in 12:
		await physics_frame
	_check(delayed.prediction.history.is_empty() and delayed.prediction.body.position.distance_to(delayed.state.players[18].position) < 0.02,
		"Predicted position must converge when all commands have been acknowledged")
	var updates := 0
	var last_state: Vector3 = clients[0].get_state().players[19].position
	clients[19].set_input(0, 1, 0, 0, false, false, false, false, false)
	for frame in range(24):
		await physics_frame
		clients[19].set_input(0, 1, 0, 0, false, false, false, false, false)
		if last_state != clients[0].get_state().players[19].position:
			updates += 1
			last_state = clients[0].get_state().players[19].position
	_check(updates >= 5, "Browser should receive frequent match updates, got %d" % updates)
	_check(clients[1].set_input(0, 0, 0, 0, true, false, true, false, false),
		"Could not request a shot and grenade")
	var observed_shot := false
	var observed_grenade := false
	for frame in range(120):
		var current: Dictionary = clients[0].get_state()
		observed_shot = observed_shot or current.players[1].shots_fired > 0
		observed_grenade = observed_grenade or current.grenades[1].active
		if observed_shot and observed_grenade:
			break
		await physics_frame
	_check(observed_shot and observed_grenade, "Combat input did not replicate to another browser")
	var observed_visual := false
	var observed_explosion := false
	var teammate_explosion := false
	for frame in range(300):
		await physics_frame
		observed_visual = observed_visual or combat.remote_grenades[1] != null
		observed_explosion = observed_explosion or combat.find_child("GrenadeExplosion", false, false) != null
		teammate_explosion = teammate_explosion or teammate_combat.find_child("GrenadeExplosion", false, false) != null
		if observed_explosion and teammate_explosion:
			break
	_check(observed_visual, "First browser player must see replicated grenades")
	_check(observed_explosion, "First browser player must see the grenade detonate")
	_check(teammate_explosion, "Browser teammate must see the grenade detonate")
	var initial: Vector3 = clients[1].get_state().players[1].position
	for frame in range(80):
		_check(clients[1].set_input(0, 1, 0, 0, false, false, false, false, false),
			"Could not send player input")
		await physics_frame
	var moved: Vector3 = clients[0].get_state().players[1].position
	_check(moved.distance_to(initial) > 0.1, "Browser input did not move the authoritative player")
	for frame in range(100):
		await physics_frame
	var stopped: Vector3 = host.rooms[code].session.get_state().players[1].position
	for frame in range(45):
		await physics_frame
	var after_timeout: Vector3 = host.rooms[code].session.get_state().players[1].position
	_check(after_timeout.distance_to(stopped) < 0.1, "Player kept moving after browser input stopped")
	clients[2].stop_game()
	for frame in range(240):
		if clients[0].get_state().players[2].controller == 2:
			break
		await physics_frame
	_check(clients[0].get_state().players[2].controller == 2, "Disconnected player did not become a bot")
	var late = load("res://scripts/web_team_session.gd").new()
	root.add_child(late)
	late.session_error.connect(func(message): _check(false, "Late client error: " + message))
	_check(late.join_game("127.0.0.1", port, 0, "LATE", code), "Late player could not connect")
	for frame in range(360):
		if late.get_state().local_player_id == 3 and late.get_state().phase == 1:
			break
		await physics_frame
	_check(late.get_state().local_player_id == 3 and late.get_state().phase == 1,
		"Late player did not replace the allied bot")
	clients[0].stop_game()
	for frame in range(240):
		if clients[1].get_state().players[0].controller == 2:
			break
		await physics_frame
	_check(clients[1].active and clients[1].get_state().players[0].controller == 2, "The match must continue after the first player leaves")
	_check(clients[1].state.admin_seat == clients[1].seat, "Admin must pass to the longest-standing member")
	late.queue_free()
	for client in clients:
		client.queue_free()
	host.queue_free()
	combat.queue_free()
	teammate_combat.queue_free()
	if errors.is_empty():
		print("FIRETEAM_WEB_MULTIPLAYER PASS")
	quit(0 if errors.is_empty() else 1)
