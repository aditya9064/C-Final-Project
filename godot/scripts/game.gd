extends Node3D

const Roster := preload("res://scripts/team_roster.gd")

@export var team_mode := false

var session
var camera: Camera3D
var player_visuals: Node3D
var hud: CanvasLayer
const MatchMenu := preload("res://scripts/match_menu.gd")
var menu: MatchMenu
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
var switch_pending := false
var jump_pending := false
var aiming := false
var sprinting := false
var recoil := 0.0
var movement_amount := 0.0
var stride_phase := 0.0
var last_feet := Vector3.ZERO
var last_eye_height := 1.63
var footstep: AudioStreamPlayer
var step_index := 0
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
var was_in_game := false
const LaptopGraphics := preload("res://scripts/laptop_graphics.gd")
var last_presentation_ms := -1000
var web_mode := false

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	# Keep Koushik's inspection and QA camera modes unchanged.
	if "--inspect" in args or "--view" in args or "--bench" in args:
		set_physics_process(false)
		set_process_input(false)
		return
	web_mode = OS.has_feature("web") or "--web-client" in args
	if LaptopGraphics.enabled:
		Engine.max_physics_steps_per_frame = 4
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
	_frame_menu_camera()
	player_visuals = load("res://scripts/player_visuals.gd").new()
	add_child(player_visuals)
	if not await player_visuals.setup(session, camera):
		push_error("Could not initialize player visuals")
		set_physics_process(false)
		set_process_input(false)
		return
	if web_mode:
		session.local_shot.connect(func(pose: Dictionary):
			player_visuals.predicted_fire(pose.id - 1, pose)
			recoil = minf(recoil + (0.015 if aiming else 0.027), 0.085)
		)
	# The arena's free-fly camera must not consume game input.
	$Arena.set_process(false)
	$Arena.set_process_input(false)
	$Arena.set_process_unhandled_input(false)
	_set_mouse_capture(false)
	footstep = AudioStreamPlayer.new()
	footstep.stream = preload("res://assets/audio/step.wav")
	footstep.volume_db = -13
	add_child(footstep)
	_build_menu()
	hud = load("res://scenes/hud.tscn").instantiate()
	add_child(hud)
	if web_mode:
		session.notify_ready()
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

func _frame_menu_camera() -> void:
	camera.position = Vector3(-37, 13, 20) if team_mode else Vector3(-16, 9, 14)
	camera.look_at(Vector3(-1, 3.5, -6) if team_mode else Vector3(1, 2, -1))

func _build_menu() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	menu = MatchMenu.new()
	layer.add_child(menu)
	menu.setup(team_mode, web_mode)
	status = menu.status
	address = menu.address
	port = menu.port
	solo_button = menu.solo_button
	host_button = menu.host_button
	join_button = menu.join_button
	start_button = menu.start_button
	rematch_button = menu.rematch_button
	solo_button.pressed.connect(_start_solo)
	host_button.pressed.connect(_start_host)
	join_button.pressed.connect(_start_join)
	start_button.pressed.connect(func(): session.start_match())
	rematch_button.pressed.connect(func(): session.restart_match())
	if web_mode:
		menu.copy_invite.pressed.connect(func(): DisplayServer.clipboard_set(session.invite_link()))
	menu.resume.pressed.connect(_capture)
	menu.leave.pressed.connect(func():
		session.stop_game()
		controls_active = false
		_set_mouse_capture(false)
		menu.show()
	)
	menu.mode.pressed.connect(func():
		session.stop_game()
		get_tree().change_scene_to_file("res://scenes/game.tscn" if team_mode else "res://scenes/team_game.tscn")
	)

func _profile_ready() -> bool:
	if not team_mode or menu.save_profile():
		return true
	_on_error("Use letters, numbers, dashes or underscores for your tag.")
	return false

func _start_host() -> void:
	if not _profile_ready():
		return
	var hosted: bool
	if web_mode:
		hosted = session.create_lobby(address.text, int(port.value), menu.selected_team, menu.tag.text)
	elif team_mode:
		hosted = session.host_game(int(port.value), menu.selected_team, menu.tag.text)
	else:
		hosted = session.host_game(int(port.value))
	if hosted:
		last_error = ""
		yaw = PI / 2
		pitch = 0
		menu.show()

func _start_solo() -> void:
	var started: bool
	if team_mode:
		if not _profile_ready():
			return
		started = session.host_game(0, menu.selected_team, menu.tag.text)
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
	if not _profile_ready():
		return
	var joined: bool
	if web_mode:
		joined = session.join_game(address.text, int(port.value), menu.selected_team, menu.tag.text, menu.room_code.text)
	elif team_mode:
		joined = session.join_game(address.text, int(port.value), menu.selected_team, menu.tag.text)
	else:
		joined = session.join_game(address.text, int(port.value))
	if joined:
		last_error = ""
		yaw = PI / 2 if team_mode else -PI / 2
		pitch = 0
		menu.show()

func _capture() -> void:
	controls_active = true
	_set_mouse_capture(true)
	menu.hide()

func _set_mouse_capture(capture: bool) -> void:
	if OS.has_feature("web"):
		session.set_mouse_capture(capture)
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if capture else Input.MOUSE_MODE_VISIBLE

func _on_error(message: String) -> void:
	last_error = message
	controls_active = false
	aiming = false
	status.text = message
	menu.show()
	_set_mouse_capture(false)

func _input(event: InputEvent) -> void:
	if hud == null or session == null:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		controls_active = false
		aiming = false
		trigger_held = false
		fire_pending = false
		reload_pending = false
		grenade_pending = false
		switch_pending = false
		jump_pending = false
		_set_mouse_capture(false)
		menu.show()
	elif event is InputEventMouseMotion and controls_active:
		var sensitivity := 0.0013 if aiming else 0.002
		var motion: Vector2 = event.screen_relative if event.screen_relative != Vector2.ZERO else event.relative
		yaw = wrapf(yaw + motion.x * sensitivity, -PI, PI)
		pitch = clampf(pitch - motion.y * sensitivity, -1.5, 1.5)
		camera.rotation = Vector3(clampf(pitch + recoil,-1.5,1.5), -yaw, 0)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		aiming = event.pressed and controls_active and session.get_state().phase == 1
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F:
		fire_pending = controls_active and session.get_state().phase == 1
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
		if controls_active and session.get_state().phase == 1:
			reload_pending = true
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_G:
		if controls_active and session.get_state().phase == 1:
			grenade_pending = true
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_K:
		# K swaps between the rifle and the knife.
		if controls_active and session.get_state().phase == 1:
			switch_pending = true
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		if controls_active and session.get_state().phase == 1:
			jump_pending = true
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if not event.pressed:
			trigger_held = false
		elif controls_active:
			trigger_held = true
			fire_pending = true
		elif session.get_state().phase == 1 and not menu.get_global_rect().has_point(event.position):
			_capture()

func _process(delta: float) -> void:
	if hud == null or camera == null or player_visuals == null:
		return
	if LaptopGraphics.enabled and controls_active:
		$Arena.sample_laptop_frame()
		session.state.frame_p95_ms = $Arena.laptop_frame_p95
	var target_fov := 49.0 if aiming else (85.0 if sprinting else 77.0)
	camera.fov = lerpf(camera.fov, target_fov, 1.0 - exp(-delta * 16.0))
	recoil = move_toward(recoil, 0.0, delta * (0.12 if trigger_held else 0.22))
	if camera_body != null:
		camera.rotation = Vector3(clampf(pitch + recoil,-1.5,1.5),-yaw,0)
	player_visuals.set_aiming(aiming, delta, sprinting, stride_phase, movement_amount)
	hud.set_reticle(aiming, sprinting, movement_amount, recoil)
	if camera_body == null:
		return
	var feet := camera_body.position
	if camera_snap:
		last_eye_height = camera_eye_height
	last_eye_height = move_toward(last_eye_height,camera_eye_height,delta * 9.0)
	var eye := Vector3.UP * last_eye_height
	var target := feet + eye
	if camera_snap or camera_tick_start.distance_squared_to(feet) > 4.0 or camera.position.distance_squared_to(target) > 4.0:
		camera.position = target
		camera_snap = false
		last_feet = feet
		recoil = 0.0
		stride_phase = 0.0
	elif web_mode and session.prediction.body == camera_body:
		camera.position = session.prediction.render_position(Engine.get_physics_interpolation_fraction(), delta) + eye
	elif camera_host:
		camera.position = camera_tick_start.lerp(feet, Engine.get_physics_interpolation_fraction()) + eye
	else:
		# LAN/browser snapshots can arrive several ticks apart. Bound the visual
		# correction and leave the host's collision body in charge of movement.
		camera.position = target + ((camera.position - target) * exp(-delta * 32.0)).limit_length(0.12)

	var travel := Vector2(feet.x-last_feet.x,feet.z-last_feet.z).length()
	if camera_sample_valid and travel < 0.6 and absf(feet.y-last_feet.y) < 0.012 and controls_active:
		stride_phase += travel * (3.2 if sprinting else 3.7)
		var step := floori(stride_phase / PI)
		if step != step_index and travel > 0.001:
			footstep.pitch_scale = 0.96 if step % 2 else 1.04
			footstep.volume_db = -10 if sprinting else (-20 if camera_eye_height < 1.0 else -15)
			footstep.play()
		step_index = step
	last_feet = feet

func _physics_process(delta: float) -> void:
	if hud == null or session == null:
		return
	var state: Dictionary = session.get_state()
	var local_id: int = state.local_player_id
	if not controls_active or state.phase != 1 or local_id < 1 or local_id > state.players.size() or state.players[local_id - 1].health <= 0:
		aiming = false
		trigger_held = false
		fire_pending = false
	var in_game: bool = state.active and state.phase == 1 and state.local_player_id > 0
	if in_game and not was_in_game:
		if team_mode:
			yaw = PI / 2 if local_id <= Roster.SIDE else -PI / 2
		_capture()
	elif was_in_game and state.phase == 2:
		controls_active = false
		aiming = false
		_set_mouse_capture(false)
		menu.show()
	was_in_game = in_game
	var now := Time.get_ticks_msec()
	if not LaptopGraphics.enabled or now - last_presentation_ms >= 32:
		var visual_delta := minf((now - last_presentation_ms) * 0.001, 0.25) if LaptopGraphics.enabled else delta
		last_presentation_ms = now
		player_visuals.update_view(state, visual_delta)
		_update_weapon_animation(state)
		hud.update_state(state, controls_active)
	host_button.disabled = state.active
	solo_button.disabled = state.active
	join_button.disabled = state.active
	var admin: bool = (state.connected and state.local_player_id == state.admin_seat) if web_mode else state.host
	if web_mode:
		menu.update_room(state)
	rematch_button.disabled = not admin or state.phase != 2
	if team_mode:
		start_button.disabled = not admin or state.phase != 0
	menu.set_match(state.active, state.phase, admin)
	status.visible = not last_error.is_empty() or (state.active and state.phase != 1)
	if state.active and state.phase == 2:
		status.text = ["Draw", "Teal wins", "Orange wins"][state.winner_id] if state.winner_id in [0,1,2] else "Match complete"
	if not state.active:
		if was_active:
			controls_active = false
			aiming = false
			fire_pending = false
			reload_pending = false
			grenade_pending = false
			switch_pending = false
			jump_pending = false
			menu.show()
			_set_mouse_capture(false)
		camera_body = null
		sprinting = false
		movement_amount = 0.0
		camera_sample_valid = false
		if was_active:
			_frame_menu_camera()
		was_active = false
		status.text = last_error if not last_error.is_empty() else (
			"Not connected. Select Join to enter the match." if web_mode
			else "Not connected. Host or join a LAN match.")
		return
	was_active = true
	if not team_mode and state.phase == 0:
		status.text = "Waiting for an opponent…" if state.host else "Connecting to host…"
	if team_mode and state.phase == 0:
		if not state.host and not state.connected:
			status.text = "Connecting to host..."
		else:
			var humans := 0
			for player in state.players:
				if player.controller == 1:
					humans += 1
			status.text = ("%d of %d players joined. " % [humans, Roster.TOTAL]) + (
				"Start when everyone is ready." if admin else "Waiting for the admin to start.")
		camera_body = null
		return
	var move := Vector2.ZERO
	if controls_active and state.phase == 1:
		move.x = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
		move.y = float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S))
		move = move.limit_length()
		var turn := float(Input.is_physical_key_pressed(KEY_RIGHT)) - float(Input.is_physical_key_pressed(KEY_LEFT))
		var tilt := float(Input.is_physical_key_pressed(KEY_UP)) - float(Input.is_physical_key_pressed(KEY_DOWN))
		var look_speed := 1.0 if aiming else 1.9
		yaw = wrapf(yaw + turn * look_speed * delta, -PI, PI)
		pitch = clampf(pitch + tilt * look_speed * delta, -1.5, 1.5)
	if (state.host or state.connected) and state.phase == 1:
		var crouch: bool = controls_active and state.phase == 1 and (
			Input.is_key_pressed(KEY_CTRL) or Input.is_physical_key_pressed(KEY_CTRL)
			or Input.is_physical_key_pressed(KEY_C))
		var alive: bool = local_id > 0 and state.players[local_id-1].health > 0
		var firing := fire_pending or trigger_held or (controls_active and alive and Input.is_physical_key_pressed(KEY_F))
		sprinting = controls_active and alive and move.y > 0.5 and Input.is_physical_key_pressed(KEY_SHIFT) and not (aiming or crouch or firing or reload_pending or state.players[local_id-1].reloading)
		if aiming:
			move *= 0.62
		movement_amount = move.length() if alive else 0.0
		var aim_pitch := clampf(pitch + recoil,-1.5,1.5)
		if team_mode or web_mode:
			# Only team matches have the knife, so only they take the switch button.
			session.set_input(move.x, move.y, yaw, aim_pitch, firing, reload_pending, grenade_pending, crouch, jump_pending, sprinting, switch_pending)
		else:
			session.set_input(move.x, move.y, yaw, aim_pitch, firing, reload_pending, grenade_pending, crouch, jump_pending, sprinting)
		if firing and player_visuals.knife_viewmodel.visible:
			player_visuals.knife_viewmodel.swing()
	fire_pending = false
	reload_pending = false
	grenade_pending = false
	switch_pending = false
	jump_pending = false
	if state.local_player_id != 0:
		var player: Dictionary = state.players[state.local_player_id - 1]
		var body := player_visuals.bodies[local_id - 1] as Node3D
		var live: bool = state.phase == 1 and player.health > 0
		camera_snap = camera_snap or camera_body != body or live != camera_sample_valid
		camera_body = body
		camera_sample_valid = live
		camera_tick_start = body.position
		camera_host = state.host
		camera_eye_height = 0.92 if player.crouching else 1.63
		camera.rotation = Vector3(clampf(pitch + recoil,-1.5,1.5), -yaw, 0)
func _update_weapon_animation(state: Dictionary) -> void:
	var id: int = state.local_player_id
	if not state.active or id < 1 or id > state.players.size() or state.players[id - 1].id != id:
		visual_player_id = 0
		visual_phase = 0
		return
	var player: Dictionary = state.players[id - 1]
	if visual_player_id == id and visual_phase == 1 and state.phase == 1:
		if not web_mode and player.shots_fired != visual_shots:
			player_visuals.play_fire()
			recoil = minf(recoil + (0.015 if aiming else 0.027), 0.085)
		elif player.reloading and not visual_reloading:
			player_visuals.play_reload()
	visual_player_id = id
	visual_phase = state.phase
	visual_shots = player.shots_fired
	visual_reloading = player.reloading

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and menu != null:
		controls_active = false
		aiming = false
		trigger_held = false
		fire_pending = false
		reload_pending = false
		grenade_pending = false
		switch_pending = false
		jump_pending = false
		menu.show()
		_set_mouse_capture(false)
