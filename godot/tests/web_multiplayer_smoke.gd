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


func _run() -> void:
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
	for index in range(20):
		var client = load("res://scripts/web_team_session.gd").new()
		root.add_child(client)
		client.session_error.connect(func(message): _check(false, "Client error: " + message))
		_check(client.join_game("127.0.0.1", port, 1 if index < 10 else 2, "TEST-%d" % index), "Could not open WebSocket")
		clients.append(client)
		for frame in range(360):
			if client.get_state().local_player_id == index + 1:
				break
			await physics_frame
		_check(client.get_state().local_player_id == index + 1, "Wrong browser player slot")
	_check(not clients[0].get_state().host and not clients[1].get_state().host,
		"The dedicated server owns the match")
	var extra = load("res://scripts/web_team_session.gd").new()
	root.add_child(extra)
	var full := {"message": ""}
	extra.session_error.connect(func(message): full.message = message)
	_check(extra.join_game("127.0.0.1", port), "Could not attempt to join the full match")
	for frame in range(240):
		if not full.message.is_empty():
			break
		await physics_frame
	_check(not full.message.is_empty() and not extra.active, "Twenty-first browser was not rejected")
	extra.queue_free()
	for frame in range(360):
		if clients.all(func(client): return client.get_state().phase == 1):
			break
		await physics_frame
	_check(clients.all(func(client): return client.get_state().phase == 1), "Match start did not reach all clients")
	var combat = load("res://scripts/combat.gd").new()
	root.add_child(combat)
	combat.setup(clients[0])
	var teammate_combat = load("res://scripts/combat.gd").new()
	root.add_child(teammate_combat)
	teammate_combat.setup(clients[1])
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
	var stopped: Vector3 = host.game.session.get_state().players[1].position
	for frame in range(45):
		await physics_frame
	var after_timeout: Vector3 = host.game.session.get_state().players[1].position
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
	_check(late.join_game("127.0.0.1", port), "Late player could not connect")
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
	late.queue_free()
	for client in clients:
		client.queue_free()
	host.queue_free()
	combat.queue_free()
	teammate_combat.queue_free()
	if errors.is_empty():
		print("FIRETEAM_WEB_MULTIPLAYER PASS")
	quit(0 if errors.is_empty() else 1)
