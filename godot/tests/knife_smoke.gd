extends SceneTree
## Checks the knife end to end through the real C++ extension:
## switching, the draw time, and knife damage/reach reaching Godot.

var errors: Array[String] = []
var attacks: Array = []

func _initialize() -> void:
	call_deferred("_run")

func _check(condition: bool, message: String) -> void:
	if not condition:
		errors.append(message)
		push_error(message)

func _on_shot_fired(player_id: int, _yaw: float, _pitch: float, damage: int, shot_range: float) -> void:
	attacks.append({"player": player_id, "damage": damage, "range": shot_range})

func _wait(frames: int) -> void:
	for frame in range(frames):
		await physics_frame

func _run() -> void:
	var session := FireteamTeamSession.new()
	root.add_child(session)
	session.shot_fired.connect(_on_shot_fired)
	_check(session.host_game(0) and session.start_match(), "Could not start a match")
	await _wait(2)
	_check(not session.get_state().players[0].knife_out, "Players must start with the rifle")

	# Press the switch button for one frame.
	session.set_input(0, 0, 0, 0, false, false, false, false, false, false, true)
	await _wait(1)
	session.set_input(0, 0, 0, 0, false, false, false, false, false, false, false)
	await _wait(2)
	_check(session.get_state().players[0].knife_out, "Switch must bring out the knife")

	# Wait out the 0.35 s draw time, then attack.
	await _wait(30)
	attacks.clear()
	session.set_input(0, 0, 0, 0, true, false, false)
	await _wait(2)
	session.set_input(0, 0, 0, 0, false, false, false)
	await _wait(2)
	_check(attacks.size() == 1, "One knife attack expected, got %d" % attacks.size())
	if attacks.size() == 1:
		_check(attacks[0].damage == 55 and is_equal_approx(attacks[0].range, 2.5),
			"Knife attack must use knife damage and reach")
	_check(session.get_state().players[0].ammo == 30, "Knife attacks must not use rifle ammo")

	session.stop_game()
	session.queue_free()

	# Browser players: the room server must accept the switch as an 11th value,
	# keep accepting the older 9- and 10-value inputs, and reject anything else.
	var room = load("res://scripts/web_room.gd").new()
	var still := [0.0, 0.0, 0.0, 0.0, false, false, false, false, false]
	_check(room._valid_input(still), "9-value browser input must still work")
	_check(room._valid_input(still + [false]), "10-value browser input must still work")
	_check(room._valid_input(still + [false, true]), "Browser input with the switch must be accepted")
	_check(not room._valid_input(still + [false, true, true]), "12-value browser input must be rejected")
	_check(not room._valid_input(still + [false, 1]), "The switch value must be true/false")
	room.free()

	# The first-person knife model builds from its three parts.
	var knife = load("res://scripts/knife_viewmodel.gd").new()
	_check(knife.get_child_count() == 3, "Knife model must have a blade, guard and handle")
	_check(knife.blade.mesh is BoxMesh, "Knife blade must have a mesh")
	knife.free()

	# The knife only shows for a living player who has it out.
	var Knife = load("res://scripts/knife_viewmodel.gd")
	var holding := {"local_player_id": 1, "players": [{"knife_out": true}]}
	var rifle := {"local_player_id": 1, "players": [{"knife_out": false}]}
	var one_v_one := {"local_player_id": 1, "players": [{}]}
	_check(Knife.knife_showing(holding, true), "Knife must show when it is out")
	_check(not Knife.knife_showing(holding, false), "Knife must hide when the player is dead")
	_check(not Knife.knife_showing(rifle, true), "Rifle players must not see the knife")
	_check(not Knife.knife_showing(one_v_one, true), "1v1 players must keep the rifle")

	if errors.is_empty():
		print("FIRETEAM_KNIFE_SMOKE PASS")
		quit(0)
	else:
		quit(1)
