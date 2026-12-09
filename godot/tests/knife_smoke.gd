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

	# The HUD shows the knife instead of the ammo count, and goes back after a switch.
	var hud: CanvasLayer = load("res://scripts/hud.gd").new()
	root.add_child(hud)
	hud.update_state(session.get_state(), true)
	_check(hud.ammo_label.text == "KNIFE", "HUD must say KNIFE while the knife is out")
	session.set_input(0, 0, 0, 0, false, false, false, false, false, false, true)
	await _wait(1)
	session.set_input(0, 0, 0, 0, false, false, false)
	await _wait(2)
	hud.update_state(session.get_state(), true)
	_check(hud.ammo_label.text == "30 / 30", "HUD must show rifle ammo after switching back")
	_check(hud.weapon_label.text == "CARBINE   /   AUTO", "HUD must name the rifle after switching back")
	hud.queue_free()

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
	_check(knife.find_children("*", "MeshInstance3D", false, false).size() == 3, "Knife model must have a blade, guard and handle")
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

	# Swings wait for the draw time, move the knife, and then return it to rest.
	var blade_hand = Knife.new()
	blade_hand._process(0.0)
	_check(not blade_hand.swing(), "Knife must not swing during the draw time")
	blade_hand._process(0.4)
	_check(blade_hand.swing(), "Knife must swing after the draw time")
	_check(not blade_hand.swing(), "Knife must not swing again mid-swing")
	blade_hand._process(0.3)
	_check(blade_hand.position.distance_to(Knife.REST_POSITION) > 0.1, "Knife must move during a swing")
	blade_hand._process(0.4)
	_check(blade_hand.position.is_equal_approx(Knife.REST_POSITION), "Knife must return to rest")
	_check(blade_hand.swing(), "Knife must swing again after the cooldown")
	var held = Knife.make_held_knife()
	_check(held.find_children("*", "MeshInstance3D", false, false).size() == 3, "Held knife must have three parts")
	_check(held.basis.y.is_equal_approx(Vector3(-1.4, 0, 0)) and held.basis.z.is_equal_approx(Vector3(0, -1.4, 0)),
		"Held knife blade must point forward along the rifle")
	held.free()
	var whoosh: AudioStreamWAV = blade_hand.swing_sound.stream
	_check(whoosh != null and whoosh.get_length() > 0.1, "Knife must have a swing sound")
	blade_hand.free()

	# The controls list mentions the knife in team matches only.
	var MatchMenu = load("res://scripts/match_menu.gd")
	var team_menu = MatchMenu.new()
	root.add_child(team_menu)
	team_menu.setup(true, false)
	_check(team_menu.help.text.contains("K  Knife"), "Team controls must list the knife")
	var duel_menu = MatchMenu.new()
	root.add_child(duel_menu)
	duel_menu.setup(false, false)
	_check(not duel_menu.help.text.contains("K  Knife"), "Duel controls must not list the knife")
	team_menu.queue_free()
	duel_menu.queue_free()

	if errors.is_empty():
		print("FIRETEAM_KNIFE_SMOKE PASS")
		quit(0)
	else:
		quit(1)
