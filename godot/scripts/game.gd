extends Node3D

@export var team_mode := false

var session
var camera: Camera3D
var player_visuals: Node3D
var hud: CanvasLayer
var menu: VBoxContainer
var status: Label
var address: LineEdit
var port: SpinBox
var host_button: Button
var join_button: Button
var solo_button: Button
var rematch_button: Button
var start_button: Button
var yaw := 0.0
var pitch := 0.0
var trigger_held := false
var fire_pending := false
var reload_pending := false
var grenade_pending := false
var jump_pending := false
var aiming := false
# Input runs before the session's physics step. Presentation reads the resulting
# body each render frame so moving and aiming do not jump at the physics rate.
var camera_body: Node3D
var camera_tick_start := Vector3.ZERO
var camera_eye_height := 1.63
var camera_host := false
var camera_snap := true
var camera_sample_valid := false
var visual_player_id := 0
var visual_phase := 0
var visual_shots := 0
var visual_reloading := false
var last_error := ""
var controls_active := false
var was_active := false
var was_team_in_game := false
var web_mode := false

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	# Keep Koushik's inspection and QA camera modes unchanged.
	if "--inspect" in args or "--view" in args or "--bench" in args:
		set_physics_process(false)
		set_process_input(false)
		return
	web_mode = OS.has_feature("web") or "--web-client" in args
	if web_mode:
		team_mode = true
		session = load("res://scripts/web_team_session.gd").new()
	else:
		session = ClassDB.instantiate("FireteamTeamSession" if team_mode else "FireteamSession")
		if session == null:
			push_error("The native gameplay extension is not available")
			return
	add_child(session)
	session.session_error.connect(_on_error)
	var combat = load("res://scripts/combat.gd").new()
	add_child(combat)
	combat.setup(session)
	camera = Camera3D.new()
	camera.near = 0.05
	camera.fov = 75
	add_child(camera)
	camera.current = true
	camera.position = Vector3(-18, 1.63, 0)
	player_visuals = load("res://scripts/player_visuals.gd").new()
	add_child(player_visuals)
	if not player_visuals.setup(session, camera):
		push_error("Could not initialize player visuals")
		set_physics_process(false)
		set_process_input(false)
		return
	# The arena's free-fly camera must not consume game input.
	$Arena.set_process(false)
	$Arena.set_process_input(false)
	$Arena.set_process_unhandled_input(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_menu()
	hud = load("res://scenes/hud.tscn").instantiate()
	add_child(hud)
	var port_index := args.find("--port")
	if port_index != -1 and port_index + 1 < args.size():
		port.value = int(args[port_index + 1])
	if "--host" in args:
		_start_host()
	elif "--join" in args:
		var index := args.find("--join")
		if index + 1 < args.size():
			address.text = args[index + 1]
			_start_join()

func _build_menu() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	menu = VBoxContainer.new()
	menu.position = Vector2(20, 20)
	menu.custom_minimum_size = Vector2(420, 0)
	layer.add_child(menu)
	var title := Label.new()
	title.text = "Fireteam: 3v3 LAN" if team_mode else "Fireteam: C++ LAN prototype"
	if web_mode:
		title.text = "Fireteam: 3v3 online"
	menu.add_child(title)
	address = LineEdit.new()
	address.text = "127.0.0.1"
	address.placeholder_text = "Host LAN address"
	menu.add_child(address)
	port = SpinBox.new()
	port.min_value = 1
	port.max_value = 65535
	port.value = 28770 if web_mode else 27770
	menu.add_child(port)
	address.visible = not web_mode
	port.visible = not web_mode
	host_button = Button.new()
	host_button.text = "Host"
	host_button.pressed.connect(_start_host)
	menu.add_child(host_button)
	host_button.visible = not web_mode
	solo_button = Button.new()
	solo_button.text = "Solo 3v3" if team_mode else "Solo vs bot"
	solo_button.pressed.connect(_start_solo)
	menu.add_child(solo_button)
	solo_button.visible = not web_mode
	join_button = Button.new()
	join_button.text = "Join"
	join_button.pressed.connect(_start_join)
	menu.add_child(join_button)
	if team_mode:
		start_button = Button.new()
		start_button.text = "Start match (host)"
		start_button.pressed.connect(func(): session.start_match())
		menu.add_child(start_button)
	rematch_button = Button.new()
	rematch_button.text = "Rematch (host)"
	rematch_button.pressed.connect(func(): session.restart_match())
	menu.add_child(rematch_button)
	var leave := Button.new()
	leave.text = "Disconnect"
	leave.pressed.connect(func():
		session.stop_game()
		controls_active = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		menu.show()
	)
	menu.add_child(leave)
	var mode := Button.new()
	mode.text = "Switch to duel" if team_mode else "Switch to 3v3"
	mode.pressed.connect(func():
		session.stop_game()
		get_tree().change_scene_to_file("res://scenes/game.tscn" if team_mode else "res://scenes/team_game.tscn")
	)
	menu.add_child(mode)
	mode.visible = not web_mode
	var instructions := Label.new()
	instructions.text = "WASD: move | Mouse: look | Esc: menu\nHold left click: fire | Hold right click: aim | R: reload | G: grenade\nSpace: jump | Hold C or Ctrl: crouch\nThe host resolves shots, cover, and damage."
	if web_mode:
		instructions.text += "\nAfter the match starts, click outside this menu to play."
	menu.add_child(instructions)
	status = Label.new()
	status.position = Vector2(20, 440)
	layer.add_child(status)

func _start_host() -> void:
	if session.host_game(int(port.value)):
		last_error = ""
		yaw = PI / 2
		pitch = 0
		if not team_mode:
			_capture()

func _start_solo() -> void:
	var started: bool
	if team_mode:
		started = session.host_game(0)
		if started:
			started = session.start_match()
			if not started:
				session.stop_game()
	else:
		started = session.host_solo()
	if started:
		last_error = ""
		yaw = PI / 2
		pitch = 0
		_capture()

func _start_join() -> void:
	if session.join_game(address.text, int(port.value)):
		last_error = ""
		yaw = PI / 2 if team_mode else -PI / 2
		pitch = 0
		if not team_mode:
			_capture()

func _capture() -> void:
	controls_active = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	menu.hide()

func _on_error(message: String) -> void:
	last_error = message
	controls_active = false
	aiming = false
	status.text = message
	menu.show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _input(event: InputEvent) -> void:
	if session == null:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		controls_active = false
		aiming = false
		trigger_held = false
		fire_pending = false
		reload_pending = false
		grenade_pending = false
		jump_pending = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		menu.show()
	elif event is InputEventMouseMotion and controls_active:
		var sensitivity := 0.0013 if aiming else 0.002
		var motion: Vector2 = event.screen_relative if event.screen_relative != Vector2.ZERO else event.relative
		yaw = wrapf(yaw + motion.x * sensitivity, -PI, PI)
		pitch = clampf(pitch - motion.y * sensitivity, -1.5, 1.5)
		camera.rotation = Vector3(pitch, -yaw, 0)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		aiming = event.pressed and controls_active and session.get_state().phase == 1
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
		if controls_active and session.get_state().phase == 1:
			reload_pending = true
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_G:
		if controls_active and session.get_state().phase == 1:
			grenade_pending = true
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		if controls_active and session.get_state().phase == 1:
			jump_pending = true
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if not event.pressed:
			trigger_held = false
		elif controls_active:
			trigger_held = true
			fire_pending = true
		elif session.get_state().active and not menu.get_global_rect().has_point(event.position):
			_capture()

func _process(delta: float) -> void:
	if camera == null or player_visuals == null:
		return
	camera.fov = lerpf(camera.fov, 45.0 if aiming else 75.0, 1.0 - exp(-delta * 16.0))
	player_visuals.set_aiming(aiming, delta)
	if camera_body == null:
		return
	var feet := camera_body.position
	var eye := Vector3.UP * camera_eye_height
	var target := feet + eye
	if camera_snap or camera_tick_start.distance_squared_to(feet) > 4.0 or camera.position.distance_squared_to(target) > 4.0:
		camera.position = target
		camera_snap = false
	elif camera_host:
		camera.position = camera_tick_start.lerp(feet, Engine.get_physics_interpolation_fraction()) + eye
	else:
		# LAN/browser snapshots can arrive several ticks apart. Bound the visual
		# correction and leave the host's collision body in charge of movement.
		camera.position = target + ((camera.position - target) * exp(-delta * 32.0)).limit_length(0.12)

func _physics_process(delta: float) -> void:
	if session == null:
		return
	var state: Dictionary = session.get_state()
	var local_id: int = state.local_player_id
	if not controls_active or state.phase != 1 or local_id < 1 or local_id > state.players.size() or state.players[local_id - 1].health <= 0:
		aiming = false
		trigger_held = false
		fire_pending = false
	if team_mode:
		var in_game: bool = state.active and state.phase == 1 and state.local_player_id > 0
		if in_game and not was_team_in_game and not web_mode:
			_capture()
		elif was_team_in_game and state.phase == 2:
			controls_active = false
			aiming = false
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			menu.show()
		was_team_in_game = in_game
	player_visuals.update_view(state, delta)
	_update_weapon_animation(state)
	hud.update_state(state, controls_active)
	host_button.disabled = state.active
	solo_button.disabled = state.active
	join_button.disabled = state.active
	rematch_button.disabled = not state.host or state.phase != 2
	if team_mode:
		start_button.disabled = not state.host or state.phase != 0
	status.visible = not state.active or not last_error.is_empty() or (team_mode and state.phase == 0)
	if not state.active:
		if was_active:
			controls_active = false
			aiming = false
			fire_pending = false
			reload_pending = false
			grenade_pending = false
			jump_pending = false
			menu.show()
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		camera_body = null
		camera_sample_valid = false
		was_active = false
		status.text = last_error if not last_error.is_empty() else (
			"Not connected. Select Join to enter the match." if web_mode
			else "Not connected. Host or join a LAN match.")
		return
	was_active = true
	if team_mode and state.phase == 0:
		if not state.host and not state.connected:
			status.text = "Connecting to host..."
		else:
			var humans := 0
			for player in state.players:
				if player.controller == 1:
					humans += 1
			status.text = "Lobby: %d / 3 players. Host can start with bots." % humans
	var move := Vector2.ZERO
	if controls_active and state.phase == 1:
		move.x = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
		move.y = float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S))
		move = move.limit_length()
	if state.host or state.connected:
		var crouch: bool = controls_active and state.phase == 1 and (
			Input.is_key_pressed(KEY_CTRL) or Input.is_physical_key_pressed(KEY_CTRL)
			or Input.is_physical_key_pressed(KEY_C))
		session.set_input(move.x, move.y, yaw, pitch, fire_pending or trigger_held, reload_pending, grenade_pending, crouch, jump_pending)
	fire_pending = false
	reload_pending = false
	grenade_pending = false
	jump_pending = false
	if state.local_player_id != 0:
		var player: Dictionary = state.players[state.local_player_id - 1]
		var body := player_visuals.soldiers[local_id - 1].get_parent() as Node3D
		var live: bool = state.phase == 1 and player.health > 0
		camera_snap = camera_snap or camera_body != body or live != camera_sample_valid
		camera_body = body
		camera_sample_valid = live
		camera_tick_start = body.position
		camera_host = state.host
		camera_eye_height = 0.92 if player.crouching else 1.63
		camera.rotation = Vector3(pitch, -yaw, 0)
		if not team_mode or state.phase != 0:
			status.text = "Player %d | HP %d | %s | Winner %d" % [
				state.local_player_id, player.health,
				["Lobby / waiting", "In game", "Match over"][state.phase], state.winner_id
			]
		if not last_error.is_empty():
			status.text += "\n" + last_error

func _update_weapon_animation(state: Dictionary) -> void:
	var id: int = state.local_player_id
	if not state.active or id < 1 or id > state.players.size() or state.players[id - 1].id != id:
		visual_player_id = 0
		visual_phase = 0
		return
	var player: Dictionary = state.players[id - 1]
	if visual_player_id == id and visual_phase == 1 and state.phase == 1:
		if player.shots_fired != visual_shots:
			player_visuals.play_fire()
		elif player.reloading and not visual_reloading:
			player_visuals.play_reload()
	visual_player_id = id
	visual_phase = state.phase
	visual_shots = player.shots_fired
	visual_reloading = player.reloading

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and session != null:
		controls_active = false
		aiming = false
		trigger_held = false
		fire_pending = false
		reload_pending = false
		grenade_pending = false
		jump_pending = false
		menu.show()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
