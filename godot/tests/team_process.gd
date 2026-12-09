extends SceneTree

var session: FireteamTeamSession
var is_host := false
var expected_id := 0
var frames := 0
var started := false
var scored := false
var score_frame := 0
var jump_sent := false
var jump_observed := false

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	load("res://tests/test_floor.gd").add_floor(root)
	var args := OS.get_cmdline_user_args()
	is_host = "--host" in args
	session = FireteamTeamSession.new()
	root.add_child(session)
	session.session_error.connect(func(message: String):
		push_error(message)
		quit(1)
	)
	if is_host:
		if not session.host_game(0):
			quit(1)
			return
		print("FIRETEAM_TEAM_HOST_READY ", session.get_state().port)
	else:
		expected_id = int(args[args.find("--id") + 1])
		var port := int(args[args.find("--port") + 1])
		if not session.join_game("127.0.0.1", port):
			quit(1)

func _physics_process(_delta: float) -> bool:
	if session == null:
		return false
	frames += 1
	if frames > 1800:
		push_error("Team process timed out: %s" % [session.get_state()])
		quit(1)
		return false
	var state := session.get_state()
	if is_host:
		if started and state.players[1].position.y > 0.1:
			jump_observed = true
		if not started and state.players[1].controller == 1:
			if not session.start_match() or not session.damage_player(11, 3, 30):
				quit(1)
				return false
			started = true
			print("FIRETEAM_TEAM_MATCH_READY")
		elif started and not scored and jump_observed and state.players[2].controller == 1 and state.players[1].position.z < -0.5 and state.players[1].crouching:
			if not session.damage_player(2, 11, 25) or not session.damage_player(1, 11, 200):
				quit(1)
				return false
			scored = true
			score_frame = frames
		elif scored and frames - score_frame > 120:
			session.stop_game()
			print("FIRETEAM_TEAM_HOST PASS")
			quit(0)
	elif state.connected and state.phase == 1:
		if state.local_player_id != expected_id:
			push_error("Incorrect team assignment")
			quit(1)
			return false
		if expected_id == 2 and state.players[1].position.y > 0.1:
			jump_observed = true
		session.set_input(0, 1, 0, 0, false, false, false, true, expected_id == 2 and not jump_sent)
		jump_sent = true
		if state.scores[0] == 1 and state.players[2].controller == 1:
			if not state.players[1].crouching or state.players[1].damage_dealt != 25:
				push_error("Crouch or attributed damage was not replicated")
				quit(1)
				return false
			if expected_id == 2 and not jump_observed:
				push_error("Client jump was not replicated")
				quit(1)
				return false
			if expected_id == 3 and state.players[2].shield != 100:
				push_error("Late-join shield was not preserved")
				quit(1)
				return false
			print("FIRETEAM_TEAM_CLIENT PASS ", expected_id)
			session.stop_game()
			quit(0)
	return false
