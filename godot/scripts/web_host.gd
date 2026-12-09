extends Node

const Roster := preload("res://scripts/team_roster.gd")

const MAX_MESSAGE_BYTES := 1024

@export var listen_port := 28770
var listener := TCPServer.new()
var rooms := {}
var pending: Array = []
var next_peer := 2
var crypto := Crypto.new()
var invite_origin := ""
const MAX_ROOMS := 12
const Room := preload("res://scripts/web_room.gd")

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--web-port="):
			listen_port = int(arg.trim_prefix("--web-port="))
		elif arg.begins_with("--public-url="):
			invite_origin = arg.trim_prefix("--public-url=").trim_suffix("/")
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

	for code in rooms.keys():
		var room: Room = rooms[code]
		room.tick(delta)
		if room.members.is_empty():
			rooms.erase(code)
			room.queue_free()

func _admit(socket: WebSocketPeer, hello) -> void:
	if not hello is Dictionary or hello.get("type") not in ["create", "join"] or not _valid_team(hello.get("team")) or not hello.get("tag") is String or not Roster.valid_tag(hello.tag):
		socket.close(1008, "Refresh the game, then create or join a lobby.")
		return
	var room: Room
	if hello.type == "create":
		if rooms.size() >= MAX_ROOMS:
			socket.close(1013, "The server is hosting its maximum number of lobbies.")
			return
		room = Room.new()
		room.code = _new_code()
		room.invite_origin = invite_origin
		rooms[room.code] = room
		add_child(room)
	else:
		var code = hello.get("code", "")
		if not code is String or not rooms.has(code):
			socket.close(1008, "Lobby not found. Check the six-character code.")
			return
		room = rooms[code]
	room.admit(socket, next_peer, int(hello.team), hello.tag)
	next_peer += 1

func _new_code() -> String:
	while true:
		var code := ""
		for byte in crypto.generate_random_bytes(Roster.CODE_LENGTH):
			code += Roster.CODE_ALPHABET[byte % Roster.CODE_ALPHABET.length()]
		if not rooms.has(code):
			return code
	return ""

func _valid_team(value) -> bool:
	return (value is float or value is int) and (value == 0 or value == 1 or value == 2)
