extends Node

const Roster := preload("res://scripts/team_roster.gd")

const MAX_MESSAGE_BYTES := 1024
const MAX_PACKETS_PER_FRAME := 16
const SNAPSHOT_INTERVAL := 1.0 / 20.0

@export var listen_port := 28770
var listener := TCPServer.new()
var game: Node3D
var peers: Array = []
var pending: Array = []
var snapshot_elapsed := 0.0
var next_peer := 2
var intermission := 0.0
var roster_dirty := true

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--web-port="):
			listen_port = int(arg.trim_prefix("--web-port="))
	game = load("res://scenes/team_game.tscn").instantiate()
	game.dedicated = true
	add_child(game)
	if listener.listen(listen_port, "127.0.0.1") != OK:
		push_error("Cannot bind the web match port %d" % listen_port)
		get_tree().quit(1)
		return
	print("FIRETEAM_WEB_HOST_READY ", listener.get_local_port())

func _physics_process(delta: float) -> void:
	while listener.is_connection_available():
		var stream := listener.take_connection()
		if pending.size() >= Roster.TOTAL:
			stream.disconnect_from_host()
			continue
		var socket := WebSocketPeer.new()
		socket.inbound_buffer_size = 4096
		socket.outbound_buffer_size = 65536
		socket.max_queued_packets = 32
		if socket.accept_stream(stream) == OK:
			pending.append({"socket":socket, "age":0.0})

	for entry in pending.duplicate():
		var socket: WebSocketPeer = entry.socket
		entry.age += delta
		socket.poll()
		if socket.get_ready_state() == WebSocketPeer.STATE_OPEN and socket.get_available_packet_count() > 0:
			var packet := socket.get_packet()
			pending.erase(entry)
			var hello = JSON.parse_string(packet.get_string_from_utf8()) if socket.was_string_packet() and packet.size() <= MAX_MESSAGE_BYTES else null
			_admit(socket, hello)
		elif socket.get_ready_state() == WebSocketPeer.STATE_CLOSED or entry.age > 8.0:
			socket.close()
			pending.erase(entry)

	for peer in peers.duplicate():
		var socket: WebSocketPeer = peer.socket
		socket.poll()
		if socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			game.session.leave_guest(peer.id)
			peers.erase(peer)
			roster_dirty = true
			continue
		for i in mini(MAX_PACKETS_PER_FRAME, socket.get_available_packet_count()):
			var packet := socket.get_packet()
			var msg = JSON.parse_string(packet.get_string_from_utf8()) if socket.was_string_packet() and packet.size() <= MAX_MESSAGE_BYTES else null
			if not msg is Dictionary or msg.get("type") != "input" or not _valid_input(msg.get("input")):
				socket.close(1008, "Invalid input")
				break
			if intermission <= 0:
				var v: Array = msg.input
				game.session.guest_input(peer.id, v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8], v[9] if v.size() == 10 else false)

	if peers.is_empty():
		if game.session.get_state().active:
			game.session.stop_game()
		intermission = 0
		return
	snapshot_elapsed += delta
	if snapshot_elapsed < SNAPSHOT_INTERVAL:
		return
	var elapsed := snapshot_elapsed
	snapshot_elapsed = fmod(snapshot_elapsed, SNAPSHOT_INTERVAL)
	var state: Dictionary = game.session.get_state()
	if state.phase == 2:
		intermission += elapsed
		if intermission >= 8:
			game.session.restart_match()
			intermission = 0
			state = game.session.get_state()
	var roster_packet := ""
	if roster_dirty:
		var entries := []
		for p in state.players:
			entries.append([p.controller, p.tag])
		roster_packet = JSON.stringify({"type":"roster", "slots":entries})
		roster_dirty = false
	var packet := _frame(state)
	for peer in peers:
		var socket: WebSocketPeer = peer.socket
		if socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
			continue
		if roster_packet and socket.send_text(roster_packet) != OK:
			socket.close(1011, "Connection too slow")
		elif socket.get_current_outbound_buffered_amount() < 24576:
			socket.send_text(packet)

func _admit(socket: WebSocketPeer, hello) -> void:
	if not hello is Dictionary or hello.get("type") != "join" or not _valid_team(hello.get("team")) or not hello.get("tag") is String or not Roster.valid_tag(hello.tag):
		socket.close(1008, "Invalid team or tag")
		return
	if peers.size() >= Roster.TOTAL:
		socket.close(1008, "All 20 seats are occupied")
		return
	var fresh := peers.is_empty()
	if fresh and not game.session.host_game(0, 0, "", true):
		socket.close(1011, "Match unavailable")
		return
	var seat: int = game.session.admit_guest(next_peer, int(hello.team), hello.tag)
	if seat == 0:
		socket.close(1008, "Team unavailable. Try Auto or the other team.")
		return
	if fresh:
		game.session.start_match()
	peers.append({"socket":socket, "id":next_peer})
	next_peer += 1
	socket.send_text(JSON.stringify({"type":"seat", "id":seat}))
	roster_dirty = true
	snapshot_elapsed = SNAPSHOT_INTERVAL

func _frame(state: Dictionary) -> String:
	var players := []
	var grenades := []
	for p in state.players:
		var v: Vector3 = p.position
		players.append([roundi(v.x*100), roundi(v.y*100), roundi(v.z*100), roundi(p.yaw*1000),
			roundi(p.pitch*1000), p.health, p.shield, p.ammo, int(p.crouching) + 2*int(p.reloading),
			p.shots_fired, p.damage_dealt, ceili(p.respawn_remaining*10)])
	for i in state.grenades.size():
		var g: Dictionary = state.grenades[i]
		if g.active:
			grenades.append([i, roundi(g.position.x*100), roundi(g.position.y*100), roundi(g.position.z*100)])
	return JSON.stringify({"type":"frame", "phase":state.phase, "scores":state.scores,
		"winner":state.winner_id, "players":players, "grenades":grenades})

func _valid_team(value) -> bool:
	return (value is float or value is int) and (value == 0 or value == 1 or value == 2)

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
