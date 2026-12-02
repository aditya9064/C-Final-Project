extends Node3D

signal session_error(message: String)
signal shot_fired(player_id: int, yaw: float, pitch: float, damage: int, shot_range: float)
signal grenade_thrown(player_id: int, yaw: float, pitch: float)

var socket := WebSocketPeer.new()
var active := false
var state: Dictionary


func _ready() -> void:
	var players := []
	var grenades := []
	for index in range(6):
		var body := CharacterBody3D.new()
		body.name = "TeamPlayer%d" % (index + 1)
		body.collision_layer = 0
		body.collision_mask = 0
		body.hide()
		add_child(body)
		players.append({
			"id": 0, "position": Vector3.ZERO, "yaw": 0.0, "pitch": 0.0,
			"health": 0, "max_health": 100, "shield": 0, "max_shield": 100,
			"ammo": 0, "max_ammo": 30, "reloading": false, "shots_fired": 0,
			"crouching": false, "damage_dealt": 0, "controller": 0, "respawn_remaining": 0.0,
		})
		grenades.append({"active": false, "position": Vector3.ZERO})
	state = {
		"team_mode": true, "local_player_id": 0, "port": 0, "host": false,
		"active": false, "connected": false, "solo": false, "phase": 0,
		"winner_id": 0, "scores": [0, 0], "players": players, "grenades": grenades,
	}


func join_game(address: String, port: int) -> bool:
	var url := "ws://%s:%d" % [address, port]
	if OS.has_feature("web"):
		url = JavaScriptBridge.eval("(location.protocol === 'https:' ? 'wss://' : 'ws://') + location.host + '/game'")
	socket.inbound_buffer_size = 2 * 1024 * 1024
	socket.max_queued_packets = 512
	var error := socket.connect_to_url(url)
	if error != OK:
		session_error.emit("Could not connect to the game: %s" % error_string(error))
		return false
	active = true
	state.active = true
	return true


func stop_game() -> void:
	active = false
	socket.close()
	socket = WebSocketPeer.new()
	state.active = false
	state.connected = false
	state.local_player_id = 0
	_sync_bodies()


func start_match() -> bool:
	return _send({"type": "start"})


func restart_match() -> bool:
	return _send({"type": "rematch"})


func set_input(x: float, z: float, yaw: float, pitch: float, fire: bool,
		reload: bool, grenade: bool, crouch: bool, jump: bool, sprint: bool = false) -> bool:
	return _send({"type": "input", "input": [x, z, yaw, pitch, fire, reload, grenade, crouch, jump, sprint]})


func get_state() -> Dictionary:
	return state


func _send(message: Dictionary) -> bool:
	if socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		session_error.emit("The connection to the match is not open.")
		return false
	var error := socket.send_text(JSON.stringify(message))
	if error != OK:
		session_error.emit("Could not send game input: %s" % error_string(error))
		return false
	return true


func _physics_process(_delta: float) -> void:
	if not active:
		return
	socket.poll()
	if socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
		var reason := socket.get_close_reason()
		stop_game()
		session_error.emit("Disconnected from the match." if reason.is_empty() else reason)
		return
	while socket.get_available_packet_count() > 0:
		var packet := socket.get_packet()
		if not socket.was_string_packet() or packet.size() > 65535:
			_fail("Received an invalid match update.")
			return
		var message = JSON.parse_string(packet.get_string_from_utf8())
		if not message is Dictionary or not message.get("type") is String:
			_fail("Received an invalid match update.")
			return
		if message.type == "error":
			_fail(str(message.get("message", "The server rejected the connection.")))
			return
		if message.type != "state" or not _read_state(message.get("state")):
			_fail("Received an invalid match state.")
			return
		_sync_bodies()


func _read_state(next) -> bool:
	if not next is Dictionary or not next.get("players") is Array \
			or not next.get("grenades") is Array \
			or next.players.size() != 6 or next.grenades.size() != 6:
		return false
	for key in ["local_player_id", "port", "phase", "winner_id"]:
		if not (next.get(key) is float or next.get(key) is int):
			return false
		next[key] = int(next[key])
	if not next.get("scores") is Array or next.scores.size() != 2:
		return false
	for index in range(2):
		if not (next.scores[index] is float or next.scores[index] is int):
			return false
		next.scores[index] = int(next.scores[index])
	for player in next.players:
		if not player is Dictionary:
			return false
		for key in ["id", "health", "max_health", "shield", "max_shield", "ammo",
				"max_ammo", "shots_fired", "damage_dealt", "controller"]:
			if not (player.get(key) is float or player.get(key) is int):
				return false
			player[key] = int(player[key])
	for entry in next.players + next.grenades:
		if not entry is Dictionary or not entry.get("position") is Array or entry.position.size() != 3:
			return false
		for coordinate in entry.position:
			if not (coordinate is float or coordinate is int) or not is_finite(float(coordinate)):
				return false
		entry.position = Vector3(entry.position[0], entry.position[1], entry.position[2])
	next.active = true
	next.connected = true
	state = next
	return true


func _sync_bodies() -> void:
	for index in range(6):
		var body := get_node("TeamPlayer%d" % (index + 1)) as Node3D
		var player: Dictionary = state.players[index]
		body.position = player.position
		body.rotation.y = -player.yaw
		body.visible = active and state.phase == 1 and player.id != 0 \
			and player.health > 0 and index + 1 != state.local_player_id


func _fail(message: String) -> void:
	stop_game()
	session_error.emit(message)
