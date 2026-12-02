extends Node

const MAX_PLAYERS := 3
const MAX_MESSAGE_BYTES := 1024
const MAX_PACKETS_PER_FRAME := 16
const SNAPSHOT_INTERVAL := 1.0 / 30.0
const INPUT_TIMEOUT_MSEC := 1000

@export var listen_port := 28770

var listener := TCPServer.new()
var game: Node3D
var peers: Array = []
var pending: Array = []
var snapshot_elapsed := 0.0


func _ready() -> void:
	game = load("res://scenes/team_game.tscn").instantiate()
	add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	if not game.session.host_game(0):
		push_error("Web host could not start the native match")
		get_tree().quit(1)
		return
	var error := listener.listen(listen_port, "127.0.0.1")
	if error != OK:
		push_error("Web host could not listen on 127.0.0.1:%d: %s" % [listen_port, error_string(error)])
		get_tree().quit(1)
		return
	print("FIRETEAM_WEB_HOST_READY ", listener.get_local_port())


func _physics_process(delta: float) -> void:
	while listener.is_connection_available():
		var stream := listener.take_connection()
		if pending.size() >= MAX_PLAYERS:
			stream.disconnect_from_host()
			continue
		var socket := WebSocketPeer.new()
		socket.inbound_buffer_size = 4096
		socket.max_queued_packets = 32
		var error := socket.accept_stream(stream)
		if error != OK:
			push_warning("Rejected WebSocket connection: %s" % error_string(error))
			continue
		pending.append({"socket": socket, "age": 0.0})

	for entry in pending.duplicate():
		entry.age += delta
		entry.socket.poll()
		var ready: int = entry.socket.get_ready_state()
		if ready == WebSocketPeer.STATE_OPEN:
			pending.erase(entry)
			_accept_peer(entry.socket)
		elif ready == WebSocketPeer.STATE_CLOSED or entry.age > 5.0:
			entry.socket.close()
			pending.erase(entry)

	for peer in peers.duplicate():
		if not peers.has(peer):
			continue
		peer.socket.poll()
		if peer.socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			_remove_peer(peer)
			continue
		var processed := 0
		while peer.socket.get_available_packet_count() > 0 and processed < MAX_PACKETS_PER_FRAME:
			processed += 1
			var packet: PackedByteArray = peer.socket.get_packet()
			if not peer.socket.was_string_packet() or packet.size() > MAX_MESSAGE_BYTES:
				peer.socket.close(1008, "Invalid message")
				break
			if not _handle_message(peer, packet.get_string_from_utf8()):
				peer.socket.close(1008, "Invalid message")
				break
		if not peer.stale and Time.get_ticks_msec() - peer.last_input > INPUT_TIMEOUT_MSEC:
			var state: Dictionary = peer.session.get_state()
			var id: int = state.local_player_id
			if state.phase == 1 and id >= 1 and id <= state.players.size():
				var player: Dictionary = state.players[id - 1]
				if not peer.session.set_input(0, 0, player.yaw, player.pitch,
						false, false, false, player.crouching, false):
					push_error("Could not stop timed-out browser input")
			peer.stale = true

	snapshot_elapsed += delta
	if snapshot_elapsed >= SNAPSHOT_INTERVAL:
		snapshot_elapsed = fmod(snapshot_elapsed, SNAPSHOT_INTERVAL)
		for peer in peers:
			if peer.socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
				var state: Dictionary = peer.session.get_state()
				state.host = peer.owner
				var result: Error = peer.socket.send_text(JSON.stringify({"type": "state", "state": _wire_state(state)}))
				if result != OK:
					push_warning("Could not send browser snapshot: %s" % error_string(result))
					peer.socket.close(1011, "Snapshot send failed")


func _accept_peer(socket: WebSocketPeer) -> void:
	if peers.size() >= MAX_PLAYERS:
		socket.send_text(JSON.stringify({"type": "error", "message": "The match is full."}))
		socket.close(1000, "The match is full")
		return
	var owner := peers.is_empty()
	var player_session = game.session
	if not owner:
		player_session = FireteamTeamSession.new()
		add_child(player_session)
		if not player_session.join_game("127.0.0.1", game.session.get_state().port):
			player_session.queue_free()
			socket.close(1011, "Could not join the match")
			return
	peers.append({
		"socket": socket, "session": player_session, "owner": owner,
		"last_input": Time.get_ticks_msec(), "stale": true,
	})


func _remove_peer(peer: Dictionary) -> void:
	peers.erase(peer)
	if not peer.owner:
		peer.session.stop_game()
		peer.session.queue_free()
		return
	for remaining in peers:
		remaining.socket.close(1001, "The host left")
		remaining.session.stop_game()
		remaining.session.queue_free()
	peers.clear()
	game.session.stop_game()
	if not game.session.host_game(0):
		push_error("Web host could not reset the native match")
		get_tree().quit(1)


func _handle_message(peer: Dictionary, text: String) -> bool:
	var parsed = JSON.parse_string(text)
	if not parsed is Dictionary or not parsed.get("type") is String:
		return false
	match parsed.type:
		"start":
			return peer.owner and game.session.get_state().phase == 0 and game.session.start_match()
		"rematch":
			return peer.owner and game.session.get_state().phase == 2 and game.session.restart_match()
		"input":
			var input = parsed.get("input")
			if not _valid_input(input):
				return false
			peer.last_input = Time.get_ticks_msec()
			peer.stale = false
			var state: Dictionary = peer.session.get_state()
			if state.phase != 1 or (not peer.owner and not state.connected):
				return true
			return peer.session.set_input(input[0], input[1], input[2], input[3],
				input[4], input[5], input[6], input[7], input[8], input[9] if input.size() == 10 else false)
	return false


func _valid_input(input) -> bool:
	if not input is Array or input.size() not in [9, 10]:
		return false
	for i in range(4):
		if not (input[i] is int or input[i] is float) or not is_finite(float(input[i])):
			return false
	for i in range(4, input.size()):
		if not input[i] is bool:
			return false
	return absf(input[0]) <= 1.0 and absf(input[1]) <= 1.0 \
		and input[0] * input[0] + input[1] * input[1] <= 1.0001 \
		and absf(input[2]) <= PI and absf(input[3]) <= PI / 2.0


func _wire_state(state: Dictionary) -> Dictionary:
	var result := state.duplicate(true)
	for player in result.players:
		var position: Vector3 = player.position
		player.position = [position.x, position.y, position.z]
	for grenade in result.grenades:
		var position: Vector3 = grenade.position
		grenade.position = [position.x, position.y, position.z]
	return result
