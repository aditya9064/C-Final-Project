extends Node3D

const Roster := preload("res://scripts/team_roster.gd")

signal local_shot(player: Dictionary)
signal session_error(message: String)
signal shot_fired(player_id: int, yaw: float, pitch: float, damage: int, shot_range: float)
signal grenade_thrown(player_id: int, yaw: float, pitch: float)

var received_poses: Array = []

var prediction := preload("res://scripts/first_person_prediction.gd").new()
var bridge
var sequence := 0
var socket := WebSocketPeer.new()
var hello := {}
var invite_origin := ""
var seat := 0
var active := false
var state: Dictionary


func _ready() -> void:
	var players := []
	var grenades := []
	for index in range(Roster.TOTAL):
		var body := CharacterBody3D.new()
		body.name = "TeamPlayer%d" % (index + 1)
		body.collision_layer = 0
		body.collision_mask = 0
		body.hide()
		add_child(body)
		players.append({
			"tag":"", "id": 0, "position": Vector3.ZERO, "yaw": 0.0, "pitch": 0.0,
			"health": 0, "max_health": 100, "shield": 0, "max_shield": 100,
			"ammo": 0, "max_ammo": 30, "reloading": false, "shots_fired": 0,
			"crouching": false, "damage_dealt": 0, "controller": 0, "respawn_remaining": 0.0,
			"knife_out": false,
		})
		grenades.append({"active": false, "position": Vector3.ZERO})
	state = {
		"predict_local":true, "team_mode": true, "local_player_id": 0, "port": 0, "host": false,
		"active": false, "connected": false, "solo": false, "phase": 0,
		"room_code":"", "admin_seat":0, "roster_version":0,
		"winner_id": 0, "scores": [0, 0], "players": players, "grenades": grenades,
	}

	if OS.has_feature("web") and JavaScriptBridge.eval("(()=>{try{return parent!==window && !!parent.fireteamBridge}catch{return false}})()", true):
		var browser_window := JavaScriptBridge.get_interface("window")
		bridge = browser_window.parent.fireteamBridge
		active = true
		state.active = true

func notify_ready() -> void:
	if bridge != null:
		bridge.ready()

func _exit_tree() -> void:
	prediction.detach()
	prediction.collider.free()


# Request pointer lock from the browser's trusted click. The same gesture can
# serve Join or Resume, and a click in the arena retries a denied request.
func set_mouse_capture(capture: bool) -> void:
	if capture:
		JavaScriptBridge.eval("""
			window.fireteamWantsMouse = true;
			if (!window.fireteamLockOnClick) {
				window.fireteamLockOnClick = () => {
					const canvas = document.getElementById('canvas');
					if (window.fireteamWantsMouse && canvas && !document.pointerLockElement) {
						canvas.focus();
						canvas.requestPointerLock()?.catch(() => {});
					}
				};
				document.addEventListener('click', window.fireteamLockOnClick);
			}
		""", true)
	else:
		JavaScriptBridge.eval("""
			window.fireteamWantsMouse = false;
			if (document.pointerLockElement) document.exitPointerLock();
		""", true)

func create_lobby(address: String, port: int, team: int, tag: String) -> bool:
	return _connect_lobby(address, port, {"type":"create", "team":team, "tag":tag})

func join_game(address: String, port: int, team: int, tag: String, code: String) -> bool:
	code = code.strip_edges().to_upper()
	if not Roster.valid_code(code):
		session_error.emit("Enter the six-character lobby code from your friend.")
		return false
	return _connect_lobby(address, port, {"type":"join", "team":team, "tag":tag, "code":code})

func start_match() -> bool:
	return _send({"type":"start"})

func restart_match() -> bool:
	return _send({"type":"rematch"})

func invite_link() -> String:
	var origin := invite_origin
	if origin.is_empty() and OS.has_feature("web"):
		origin = str(JavaScriptBridge.eval("location.origin"))
	return origin + "/?lobby=" + state.room_code if origin else str(state.room_code)

func _connect_lobby(address: String, port: int, request: Dictionary) -> bool:
	if active:
		return false
	var url := "ws://%s:%d" % [address, port]
	if OS.has_feature("web"):
		url = JavaScriptBridge.eval("(location.protocol === 'https:' ? 'wss://' : 'ws://') + location.host + '/game'")
	socket.inbound_buffer_size = 2 * 1024 * 1024
	socket.max_queued_packets = 512
	var error := socket.connect_to_url(url)
	if error != OK:
		session_error.emit("Could not connect to the game: %s" % error_string(error))
		return false
	hello = request
	seat = 0
	active = true
	state.active = true
	return true


func stop_game() -> void:
	received_poses.clear()
	active = false
	prediction.detach()
	sequence = 0
	if bridge != null:
		bridge.leave()
	socket.close()
	socket = WebSocketPeer.new()
	state.active = false
	state.connected = false
	state.local_player_id = 0
	state.phase = 0
	state.room_code = ""
	state.admin_seat = 0
	state.scores = [0, 0]
	state.winner_id = 0
	for i in Roster.TOTAL:
		state.players[i].id = 0
		state.players[i].health = 0
		state.players[i].controller = 0
		state.players[i].tag = ""
		state.grenades[i].active = false
	seat = 0
	hello.clear()
	invite_origin = ""
	_sync_bodies()


func set_input(x: float, z: float, yaw: float, pitch: float, fire: bool,
		reload: bool, grenade: bool, crouch: bool, jump: bool, sprint: bool = false,
		switch_weapon: bool = false) -> bool:
	var input := [x, z, yaw, pitch, fire, reload, grenade, crouch, jump, sprint, switch_weapon]
	sequence += 1
	if not _send({"type":"input", "seq":sequence, "input":input}):
		return false
	var predicted := input
	if seat > 0 and state.players[seat-1].knife_out:
		# A knife swing is not a gunshot, so do not predict a rifle shot for it.
		predicted = input.duplicate()
		predicted[4] = false
	if prediction.body != null and seat > 0 and prediction.apply(sequence, predicted, state.players[seat-1]):
		var pose: Dictionary = state.players[seat-1].duplicate()
		pose.position = prediction.body.position
		pose.yaw = yaw
		pose.pitch = pitch
		local_shot.emit(pose)
	return true


# Play remote poses slightly behind receipt so irregular network deliveries still
# produce movement on each render frame. The local player's prediction stays separate.
func render_window(now: int) -> Dictionary:
	if received_poses.is_empty():
		return {}
	var playhead := now - 120
	while received_poses.size() > 2 and int(received_poses[1].time) <= playhead:
		received_poses.pop_front()
	var first: Dictionary = received_poses.front()
	var second: Dictionary = received_poses[mini(1, received_poses.size() - 1)]
	var interval := maxi(1, int(second.time) - int(first.time))
	return {"first":first.players, "second":second.players, "blend":clampf(float(playhead - int(first.time)) / interval, 0, 1)}

func get_state() -> Dictionary:
	return state


func _send(message: Dictionary) -> bool:
	if bridge != null:
		return bool(bridge.send(JSON.stringify(message)))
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
	var incoming: Array = []
	if bridge != null:
		var batch: String = bridge.drain()
		if batch.is_empty():
			return
		incoming = JSON.parse_string(batch)
	else:
		socket.poll()
		if socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			var reason := socket.get_close_reason()
			stop_game()
			session_error.emit("Disconnected from the match." if reason.is_empty() else reason)
			return
		if socket.get_ready_state() == WebSocketPeer.STATE_OPEN and not hello.is_empty():
			_send(hello)
			hello = {}
		while socket.get_available_packet_count() > 0:
			var packet := socket.get_packet()
			if not socket.was_string_packet() or packet.size() > 65535:
				_fail("Invalid match update")
				return
			incoming.append(JSON.parse_string(packet.get_string_from_utf8()))
	var newest = null
	for msg in incoming:
		if not msg is Dictionary:
			_fail("Invalid match update")
			return
		match msg.get("type"):
			"seat":
				seat = int(msg.id)
				if bridge == null:
					_send({"type":"ready"})
				state.room_code = str(msg.code)
				invite_origin = str(msg.get("origin", ""))
			"notice":
				session_error.emit(str(msg.message))
			"roster":
				if msg.slots.size() != Roster.TOTAL:
					_fail("Invalid roster size")
					return
				state.admin_seat = int(msg.admin)
				state.roster_version += 1
				state.local_player_id = seat
				state.connected = seat > 0
				for i in Roster.TOTAL:
					state.players[i].controller = int(msg.slots[i][0])
					state.players[i].tag = str(msg.slots[i][1])
			"frame":
				newest = msg
	if newest != null and seat in range(1, Roster.TOTAL + 1):
		if newest.players.size() != Roster.TOTAL:
			_fail("Invalid player count")
			return
		if int(newest.phase) == 1:
			received_poses.append({"time":Time.get_ticks_msec(), "players":newest.players})
			if received_poses.size() > 12:
				received_poses.pop_front()
		else:
			received_poses.clear()
		for i in Roster.TOTAL:
			var v: Array = newest.players[i]
			var p: Dictionary = state.players[i]
			p.id = i + 1
			p.position = Vector3(v[0],v[1],v[2]) * 0.01
			p.yaw = v[3] * 0.001
			p.pitch = v[4] * 0.001
			p.health = int(v[5])
			p.shield = int(v[6])
			p.ammo = int(v[7])
			p.crouching = bool(int(v[8]) & 1)
			p.reloading = bool(int(v[8]) & 2)
			p.knife_out = bool(int(v[8]) & 4)
			p.shots_fired = int(v[9])
			p.damage_dealt = int(v[10])
			p.respawn_remaining = v[11] * 0.1
			p.last_attacker = int(v[12])
			p.vertical_speed = v[13] * 0.001
			p.grounded = bool(v[14])
			state.grenades[i].active = false
		for g in newest.grenades:
			state.grenades[int(g[0])] = {"active":true, "position":Vector3(g[1],g[2],g[3])*0.01}
		state.phase = int(newest.phase)
		state.scores = [int(newest.scores[0]), int(newest.scores[1])]
		state.winner_id = int(newest.winner)
		state.local_player_id = seat
		state.connected = true
		if prediction.body == null:
			prediction.attach(get_node("TeamPlayer%d" % seat))
		prediction.reconcile(state.players[seat-1], int(newest.ack[seat-1]))
		state.input_ack_ms = prediction.input_ack_ms
		_sync_bodies()

func _sync_bodies() -> void:
	for index in range(Roster.TOTAL):
		var body := get_node("TeamPlayer%d" % (index + 1)) as Node3D
		var player: Dictionary = state.players[index]
		if body != prediction.body:
			body.position = player.position
		body.rotation.y = -player.yaw
		body.visible = active and state.phase == 1 and player.id != 0 \
			and player.health > 0 and index + 1 != state.local_player_id


func _fail(message: String) -> void:
	stop_game()
	session_error.emit(message)
