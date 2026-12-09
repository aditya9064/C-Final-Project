extends SceneTree

# Gate for the HUD features ported from Koushik's PR #20 onto this client's
# hud.gd: local match clock, ELIMINATED overlay, hitmarker and kill feed.
# Mirrors the fps_check/hud_check discipline from the rendering branch.

var errors: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	if not condition:
		errors.append(message)
		push_error(message)


func _run() -> void:
	var scene: Node = load("res://scenes/team_game.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame
	var hud: CanvasLayer = scene.hud
	var session: Node = scene.session
	_check(hud != null and session != null, "team_game must build a HUD and a session")
	if hud == null or session == null:
		return _finish()

	# --- widgets exist -------------------------------------------------
	_check(hud.timer_label != null, "HUD must carry the ported match clock label")
	_check(hud.elim_box != null and hud.elim_title != null and hud.elim_sub != null,
		"HUD must carry the ported ELIMINATED overlay")
	_check(hud.hitmarker != null and hud.hitmarker.get_child_count() == 4,
		"HUD must carry the ported 4-tick hitmarker")
	_check(hud.feed_box != null, "HUD must carry the ported kill feed container")
	_check(not hud.elim_box.visible, "ELIMINATED overlay must start hidden")

	# --- start a solo 3v3 ----------------------------------------------
	scene._start_solo()
	for frame in range(10):
		await physics_frame
	var state: Dictionary = session.get_state()
	_check(state.phase == 1, "Solo 3v3 must reach the IN GAME phase, got phase %d" % state.phase)
	_check(state.players.size() == 6, "Team mode must expose 6 slots, got %d" % state.players.size())
	_check(hud.visible, "HUD must be visible once the solo match is live")
	_check(hud.tracked_phase == 1, "HUD must track the live phase for its clock")

	# --- clock advances -------------------------------------------------
	var clock_before: float = hud.match_elapsed
	for frame in range(30):
		await process_frame
	_check(hud.match_elapsed > clock_before,
		"Match clock must advance while in game (%f -> %f)" % [clock_before, hud.match_elapsed])
	_check(hud.timer_label.text.contains(":"),
		"Clock label must be formatted m:ss, got '%s'" % hud.timer_label.text)

	# --- hitmarker flashes on a landed shot -----------------------------
	session.damage_player(1, 4, 10)
	for frame in range(4):
		await physics_frame
	await process_frame
	_check(hud.hit_flash > 0.0 or hud.hitmarker.modulate.a > 0.0,
		"Landing damage must flash the hitmarker")

	# --- kill feed records an elimination -------------------------------
	var rows_before: int = hud.feed_rows.size()
	session.damage_player(1, 4, 500)
	for frame in range(6):
		await physics_frame
	await process_frame
	_check(hud.feed_rows.size() > rows_before,
		"Eliminating a slot must push a kill-feed row (%d -> %d)" % [rows_before, hud.feed_rows.size()])
	if hud.feed_rows.size() > rows_before:
		var row_text: String = hud.feed_rows[hud.feed_rows.size() - 1].text
		_check(row_text.contains("ORANGE") and row_text.contains("ELIMINATED"),
			"Feed row must name the eliminated ORANGE slot, got '%s'" % row_text)
		# SlotController is { Empty, Human, Bot } -- slot 4 is a bot in solo,
		# so it must be tagged, while the local human must never be.
		_check(row_text.contains("(BOT)"),
			"A bot slot must be tagged (BOT), got '%s'" % row_text)
		_check(not hud._slot_name(0, state).contains("(BOT)"),
			"The local human slot must NOT be tagged (BOT), got '%s'" % hud._slot_name(0, state))

	# --- duel mode must not call slot 1 "TEAL 2" -------------------------
	var duel := {"team_mode": false, "players": [{"controller": 1}, {"controller": 1}]}
	_check(hud._slot_name(0, duel) == "TEAL" and hud._slot_name(1, duel) == "ORANGE",
		"Duel slots must read TEAL / ORANGE, got '%s' / '%s'" % [hud._slot_name(0, duel), hud._slot_name(1, duel)])
	_check(hud._slot_color(1, duel) == hud.ORANGE,
		"The duel opponent must be coloured ORANGE, not TEAL")

	# --- ELIMINATED overlay on local death ------------------------------
	# Slot 4 is already down from the feed check, and a dead slot deals no
	# damage, so the lethal hit on the local player comes from slot 5.
	session.damage_player(5, 1, 500)
	for frame in range(6):
		await physics_frame
	await process_frame
	var local: Dictionary = session.get_state().players[0]
	_check(local.health <= 0, "Local slot must be down after lethal damage")
	_check(hud.elim_box.visible, "ELIMINATED overlay must show while the local player is down")
	_check(hud.elim_sub.text.contains("RESPAWN IN"),
		"Overlay must show the respawn countdown, got '%s'" % hud.elim_sub.text)
	_check(not hud.crosshair.visible, "Crosshair must hide while eliminated")
	_check(not hud.damage_indicator.visible,
		"TAKING DAMAGE must not overlap the centred ELIMINATED overlay")

	# Capture the eliminated layout when run WINDOWED; headless has no texture
	# (the crash guarded in respawn_check.gd / play_check.gd).
	if not DisplayServer.get_name() == "headless":
		await process_frame
		await process_frame
		var texture := root.get_texture()
		if texture != null:
			var image := texture.get_image()
			if image != null:
				image.save_png("res://../hud_port_eliminated.png")
				print("HUD_PORT_CHECK saved hud_port_eliminated.png")

	_finish()


func _finish() -> void:
	if errors.is_empty():
		print("FIRETEAM_HUD_PORT_CHECK PASS")
	else:
		print("FIRETEAM_HUD_PORT_CHECK FAIL (%d)" % errors.size())
		for message in errors:
			print("  - " + message)
	quit(1 if errors.size() > 0 else 0)
