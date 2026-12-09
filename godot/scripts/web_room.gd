extends SubViewport

const Roster := preload("res://scripts/team_roster.gd")
const SNAPSHOT_INTERVAL := 1.0 / 20.0

var code := ""
var invite_origin := ""
var session
# Members remain in admission order. The first connected member is the admin.
var members: Array = []
var phase := 0
var roster_dirty := true
var elapsed := 0.0

func _ready() -> void:
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	world_3d = World3D.new()
	session = ClassDB.instantiate("FireteamTeamSession")
	add_child(session)
	session.host_game(0, 0, "", true)
	session.set_physics_process(false)

func admit(socket: WebSocketPeer, peer_id: int, team: int, tag: String) -> void:
	if members.size() == Roster.TOTAL:
		socket.close(1008, "All 20 seats are occupied")
		return
	if phase == 2:
		socket.close(1008, "Round finished. Join after the admin starts the next round.")
		return
	var seat: int = session.admit_guest(peer_id, team, tag, true)
	if seat == 0:
		socket.close(1008, "Team full. Try Auto or the other team.")
		return
	members.append({"id":peer_id, "seat":seat, "socket":socket, "submitted":0, "applied":0, "loaded":false})
	socket.send_text(JSON.stringify({"type":"seat", "id":seat, "code":code, "origin":invite_origin}))
	roster_dirty = true

func tick(delta: float) -> void:
	for member in members.duplicate():
		# The session has stepped once since the inputs submitted by the previous tick.
		member.applied = member.submitted
		var socket: WebSocketPeer = member.socket
		socket.poll()
		if socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			session.leave_guest(member.id)
			members.erase(member)
			roster_dirty = true
			continue
		for i in mini(16, socket.get_available_packet_count()):
			var packet := socket.get_packet()
			var msg = JSON.parse_string(packet.get_string_from_utf8()) if socket.was_string_packet() and packet.size() <= 1024 else null
			if not msg is Dictionary:
				socket.close(1008, "Invalid message")
				break
			match msg.get("type"):
				"ready":
					if not member.loaded:
						member.loaded = true
						session.finish_guest_loading(member.seat)
						roster_dirty = true
				"start", "rematch":
					if member.id != members[0].id:
						socket.send_text(JSON.stringify({"type":"notice", "message":"Only the lobby admin can start a round."}))
					elif msg.type == "start" and phase == 0:
						_start_round()
					elif msg.type == "rematch" and phase == 2 and session.restart_match():
						phase = 1
						roster_dirty = true
				"input":
					if not _valid_input(msg.get("input")):
						socket.close(1008, "Invalid input")
						break
					if phase == 1:
						var v: Array = msg.input
						var sequence = msg.get("seq", 0)
						if not (sequence is float or sequence is int) or sequence < 0 or sequence > 2147483647 or int(sequence) != sequence:
							socket.close(1008, "Invalid input sequence")
							break
						member.submitted = int(sequence)
						session.guest_input(member.id, v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8],
							v[9] if v.size() >= 10 else false, v[10] if v.size() >= 11 else false)
				_:
					socket.close(1008, "Unknown message")
					break
	if members.is_empty():
		return
	elapsed += delta
	if not roster_dirty and (phase != 1 or elapsed < SNAPSHOT_INTERVAL):
		return
	elapsed = fmod(elapsed, SNAPSHOT_INTERVAL)
	var state: Dictionary = session.get_state()
	if state.phase != phase:
		phase = state.phase
		roster_dirty = true
	var roster := ""
	if roster_dirty:
		var slots := []
		for player in state.players:
			slots.append([player.controller, player.tag])
		var ready := []
		for member in members:
			if member.loaded:
				ready.append(member.seat)
		roster = JSON.stringify({"type":"roster", "ready":ready, "admin":members[0].seat, "slots":slots})
		roster_dirty = false
	var frame := _frame(state) if phase != 0 else ""
	for member in members:
		var socket: WebSocketPeer = member.socket
		if socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
			continue
		if roster and socket.send_text(roster) != OK:
			socket.close(1011, "Connection too slow")
		elif frame and (phase == 2 or socket.get_current_outbound_buffered_amount() < 24576):
			socket.send_text(frame)

func _start_round() -> void:
	var arena := preload("res://scenes/strike_yard.tscn").instantiate()
	add_child(arena)
	arena.set_process(false)
	arena.set_process_input(false)
	arena.set_process_unhandled_input(false)
	var combat := preload("res://scripts/combat.gd").new()
	add_child(combat)
	combat.setup(session)
	session.set_physics_process(true)
	if session.start_match():
		phase = 1
		roster_dirty = true

func _frame(state: Dictionary) -> String:
	var players := []
	var grenades := []
	for p in state.players:
		var v: Vector3 = p.position
		players.append([roundi(v.x*100), roundi(v.y*100), roundi(v.z*100), roundi(p.yaw*1000),
			roundi(p.pitch*1000), p.health, p.shield, p.ammo, int(p.crouching) + 2*int(p.reloading) + 4*int(p.knife_out),
			p.shots_fired, p.damage_dealt, ceili(p.respawn_remaining*10), p.last_attacker, roundi(p.vertical_speed*1000), p.grounded])
	for i in state.grenades.size():
		var g: Dictionary = state.grenades[i]
		if g.active:
			grenades.append([i, roundi(g.position.x*100), roundi(g.position.y*100), roundi(g.position.z*100)])
	var ack := []
	ack.resize(Roster.TOTAL)
	ack.fill(0)
	for member in members:
		ack[member.seat-1] = member.applied
	return JSON.stringify({"type":"frame", "ack":ack, "phase":state.phase, "scores":state.scores,
		"winner":state.winner_id, "players":players, "grenades":grenades})

func _valid_input(input) -> bool:
	if not input is Array or input.size() not in [9, 10, 11]:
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
