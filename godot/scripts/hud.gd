extends CanvasLayer

# Adapted from the HUD in Koushik's PR #20; only replicated state is displayed.
const TEAL := Color("0faaa6")
const ORANGE := Color("ff8b29")
const PANEL_BG := Color(0.07, 0.08, 0.09, 0.72)
const PHASE_NAMES := ["LOBBY / WAITING", "IN GAME", "MATCH OVER"]
# Ported from Koushik's PR #20 HUD: slots 0-2 are TEAL, 3-5 are ORANGE
# (fireteam::TeamLobby::kTeamSize == 3).
const TEAM_SIZE := 3
const FEED_LIFETIME := 6.0
const FEED_MAX_ROWS := 5
const HITMARKER_FADE := 0.18

var health_bar: ProgressBar
var health_label: Label
var shield_bar: ProgressBar
var shield_label: Label
var team_label: Label
var phase_label: Label
var result_label: Label
var crosshair: Control
var ammo_label: Label
var damage_indicator: Label
var hit_indicator: Label
var hit_time := 0.0
var previous_damage_dealt := 0
var damage_time := 0.0
var previous_health := -1
var previous_shield := -1
var previous_player_id := 0
var _team_id := 0
# --- ported HUD features (PR #20): match clock, ELIMINATED overlay,
# --- hitmarker and a real kill feed driven by replicated health.
var timer_label: Label
var elim_box: VBoxContainer
var elim_title: Label
var elim_sub: Label
var hitmarker: Control
var hit_flash := 0.0
var feed_box: VBoxContainer
var feed_rows: Array[Label] = []
var feed_ages: Array[float] = []
var match_elapsed := 0.0
var tracked_phase := -1
var tracked_alive: Array[bool] = []


func _ready() -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_build_crosshair(root)
	_build_matchbar(root)
	_build_health(root)
	_build_ammo(root)
	damage_indicator = _label("TAKING DAMAGE", 22, Color(1.0, 0.3, 0.25))
	damage_indicator.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	damage_indicator.position = Vector2(-85, 35)
	damage_indicator.visible = false
	root.add_child(damage_indicator)
	hit_indicator = _label("", 24, Color(1.0, 0.9, 0.3))
	hit_indicator.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	hit_indicator.position = Vector2(30, -40)
	hit_indicator.visible = false
	root.add_child(hit_indicator)
	_build_eliminated(root)
	_build_hitmarker(root)
	_build_feed(root)
	hide()

func _process(delta: float) -> void:
	damage_time = maxf(0.0, damage_time - delta)
	damage_indicator.visible = damage_time > 0.0
	hit_time = maxf(0.0, hit_time - delta)
	hit_indicator.visible = hit_time > 0.0
	# The match clock is measured locally: the C++ team snapshot carries no
	# clock (scores race to 30), so this is ELAPSED time, not authoritative
	# time remaining. Host and client can therefore drift by their join delta.
	if tracked_phase == 1:
		match_elapsed += delta
	if timer_label:
		timer_label.text = _format_time(match_elapsed)
	hit_flash = maxf(0.0, hit_flash - delta)
	if hitmarker:
		hitmarker.modulate.a = clampf(hit_flash / HITMARKER_FADE, 0.0, 1.0)
	for i in range(feed_rows.size() - 1, -1, -1):
		feed_ages[i] += delta
		if feed_ages[i] >= FEED_LIFETIME:
			feed_rows[i].queue_free()
			feed_rows.remove_at(i)
			feed_ages.remove_at(i)
		else:
			var remaining := FEED_LIFETIME - feed_ages[i]
			feed_rows[i].modulate.a = clampf(remaining / 1.5, 0.0, 1.0)


func _format_time(seconds: float) -> String:
	var whole := int(maxf(0.0, seconds))
	return "%d:%02d" % [whole / 60, whole % 60]


func _slot_name(index: int, state: Dictionary) -> String:
	# index is 0-based. In 3v3 the teams split at TEAM_SIZE; in the duel scene
	# there are only two slots, so slot 1 is ORANGE even though 1 < TEAM_SIZE.
	var label: String
	if state.get("team_mode", false):
		var team := "TEAL" if index < TEAM_SIZE else "ORANGE"
		label = "%s %d" % [team, (index % TEAM_SIZE) + 1]
	else:
		label = "TEAL" if index == 0 else "ORANGE"
	# fireteam::SlotController is { Empty = 0, Human = 1, Bot = 2 }, so only 2
	# is a bot -- testing != 0 would tag every human player as a bot.
	var players: Array = state.get("players", [])
	if index < players.size() and int(players[index].get("controller", 0)) == 2:
		label += " (BOT)"
	return label


func _slot_color(index: int, state: Dictionary) -> Color:
	if state.get("team_mode", false):
		return TEAL if index < TEAM_SIZE else ORANGE
	return TEAL if index == 0 else ORANGE


func push_feed(text: String, color: Color) -> void:
	var row := _label(text, 14, color)
	row.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	feed_box.add_child(row)
	feed_rows.append(row)
	feed_ages.append(0.0)
	while feed_rows.size() > FEED_MAX_ROWS:
		feed_rows[0].queue_free()
		feed_rows.remove_at(0)
		feed_ages.remove_at(0)


func _track_eliminations(state: Dictionary) -> void:
	# A real kill feed: the team snapshot has no kill events, so eliminations
	# are derived from each slot's replicated health crossing to <= 0. That
	# names the victim, never the killer -- the snapshot does not carry one.
	var players: Array = state.get("players", [])
	if tracked_alive.size() != players.size():
		tracked_alive.clear()
		for i in range(players.size()):
			tracked_alive.append(int(players[i].get("health", 0)) > 0)
		return
	var phase := int(state.get("phase", 0))
	for i in range(players.size()):
		var alive := int(players[i].get("health", 0)) > 0
		if tracked_alive[i] and not alive and phase == 1:
			push_feed(_slot_name(i, state) + "  ELIMINATED", _slot_color(i, state))
		tracked_alive[i] = alive


func _panel() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_BG
	style.set_corner_radius_all(6)
	style.set_content_margin_all(10)
	return style


func _label(text: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	return label


func _build_crosshair(root: Control) -> void:
	crosshair = Control.new()
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(crosshair)
	for direction in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		var arm := ColorRect.new()
		arm.color = Color(1, 1, 1, 0.9)
		arm.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if direction.x != 0:
			arm.size = Vector2(9, 2)
			arm.position = Vector2(5 if direction.x > 0 else -14, -1)
		else:
			arm.size = Vector2(2, 9)
			arm.position = Vector2(-1, 5 if direction.y > 0 else -14)
		crosshair.add_child(arm)


func _build_matchbar(root: Control) -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel())
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.position.y = 14
	root.add_child(panel)
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(column)
	phase_label = _label("LOBBY / WAITING", 16, Color.WHITE)
	phase_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(phase_label)
	timer_label = _label("0:00", 26, Color.WHITE)
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(timer_label)
	result_label = _label("", 16, Color.WHITE)
	result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(result_label)


func _build_health(root: Control) -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel())
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	panel.position = Vector2(22, -22)
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(panel)
	var column := VBoxContainer.new()
	panel.add_child(column)
	team_label = _label("", 14, TEAL)
	column.add_child(team_label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	column.add_child(row)
	health_bar = ProgressBar.new()
	health_bar.show_percentage = false
	health_bar.custom_minimum_size = Vector2(190, 18)
	row.add_child(health_bar)
	health_label = _label("", 20, Color.WHITE)
	row.add_child(health_label)
	var shield_row := HBoxContainer.new()
	shield_row.add_theme_constant_override("separation", 10)
	column.add_child(shield_row)
	shield_bar = ProgressBar.new()
	shield_bar.show_percentage = false
	shield_bar.custom_minimum_size = Vector2(190, 18)
	shield_row.add_child(shield_bar)
	shield_label = _label("", 20, Color("69bbff"))
	shield_row.add_child(shield_label)

func _build_ammo(root: Control) -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel())
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	panel.position = Vector2(-22, -22)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(panel)
	ammo_label = _label("", 20, Color.WHITE)
	panel.add_child(ammo_label)


func _build_eliminated(root: Control) -> void:
	elim_box = VBoxContainer.new()
	elim_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	elim_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	elim_box.grow_vertical = Control.GROW_DIRECTION_BOTH
	elim_box.alignment = BoxContainer.ALIGNMENT_CENTER
	elim_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	elim_box.visible = false
	root.add_child(elim_box)
	elim_title = _label("ELIMINATED", 40, Color(0.95, 0.25, 0.25))
	elim_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	elim_box.add_child(elim_title)
	elim_sub = _label("", 20, Color.WHITE)
	elim_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	elim_box.add_child(elim_sub)


func _build_hitmarker(root: Control) -> void:
	hitmarker = Control.new()
	hitmarker.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	hitmarker.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hitmarker.grow_vertical = Control.GROW_DIRECTION_BOTH
	hitmarker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hitmarker.modulate = Color(1, 1, 1, 0)
	root.add_child(hitmarker)
	for d in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var tick := ColorRect.new()
		tick.color = Color(1, 0.95, 0.9)
		tick.size = Vector2(8, 2)
		tick.rotation = deg_to_rad(45.0 if d.x * d.y > 0.0 else -45.0)
		tick.position = d * 11.0
		tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hitmarker.add_child(tick)


func _build_feed(root: Control) -> void:
	var anchor := VBoxContainer.new()
	anchor.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	anchor.position = Vector2(-16, 16)
	anchor.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	anchor.alignment = BoxContainer.ALIGNMENT_BEGIN
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(anchor)
	feed_box = VBoxContainer.new()
	feed_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor.add_child(feed_box)


func update_state(state: Dictionary, controls_active: bool) -> void:
	# Phase edges drive the local match clock; eliminations drive the feed.
	var live_phase := int(state.get("phase", 0))
	if live_phase != tracked_phase:
		if live_phase == 1 and tracked_phase != 1:
			match_elapsed = 0.0
			feed_ages.clear()
			for row in feed_rows:
				row.queue_free()
			feed_rows.clear()
		tracked_phase = live_phase
	_track_eliminations(state)
	var player_id: int = state.local_player_id
	visible = state.active and (controls_active or (state.get("team_mode", false) and state.phase == 2)) and player_id >= 1 and player_id <= state.players.size()
	if not visible:
		previous_player_id = 0
		damage_time = 0.0
		damage_indicator.visible = false
		hit_time = 0.0
		hit_indicator.visible = false
		elim_box.visible = false
		hit_flash = 0.0
		return
	var player: Dictionary = state.players[player_id - 1]
	if player.id != player_id:
		hide()
		return
	if previous_player_id == player_id and player.damage_dealt > previous_damage_dealt:
		hit_indicator.text = str(player.damage_dealt - previous_damage_dealt)
		hit_time = 1.0
		hit_indicator.visible = true
		hit_flash = HITMARKER_FADE
	elif previous_player_id != player_id or player.damage_dealt < previous_damage_dealt:
		hit_time = 0.0
		hit_indicator.visible = false
	previous_damage_dealt = player.damage_dealt
	if previous_player_id == player_id and (previous_health > player.health or previous_shield > player.shield):
		damage_time = 1.0
		damage_indicator.visible = true
	elif previous_player_id != player_id or player.health > previous_health or player.shield > previous_shield:
		damage_time = 0.0
		damage_indicator.visible = false
	previous_player_id = player_id
	previous_health = player.health
	previous_shield = player.shield
	var team_id := 1 if state.get("team_mode", false) or player_id == 1 else 2
	if _team_id != team_id:
		_team_id = team_id
		var accent := TEAL if team_id == 1 else ORANGE
		team_label.text = "TEAL" if team_id == 1 else "ORANGE"
		team_label.add_theme_color_override("font_color", accent)
		var fill := StyleBoxFlat.new()
		fill.bg_color = accent
		fill.set_corner_radius_all(3)
		health_bar.add_theme_stylebox_override("fill", fill)
	health_bar.max_value = player.max_health
	health_bar.value = player.health
	health_label.text = str(player.health)
	shield_bar.max_value = player.max_shield
	shield_bar.value = player.shield
	shield_label.text = str(player.shield)
	ammo_label.text = "RELOADING" if player.reloading else "%d / %d" % [player.ammo, player.max_ammo]
	phase_label.text = PHASE_NAMES[state.phase]
	if state.get("team_mode", false):
		phase_label.text = "%s   %d - %d" % [phase_label.text, state.scores[0], state.scores[1]]
	result_label.text = ""
	result_label.visible = state.phase == 2 and state.winner_id in [1, 2]
	if result_label.visible:
		result_label.text = "TEAL WINS" if state.winner_id == 1 else "ORANGE WINS"
	elif state.phase == 2 and state.winner_id == 0:
		result_label.visible = true
		result_label.text = "DRAW"
	var eliminated: bool = state.phase == 1 and player.health <= 0
	elim_box.visible = eliminated
	if eliminated:
		# His TAKING DAMAGE label sits at centre (-85, +35) for 1s after the
		# killing blow, which collides with this overlay. The overlay wins.
		damage_time = 0.0
		damage_indicator.visible = false
	if eliminated:
		elim_title.text = "ELIMINATED"
		if state.get("team_mode", false):
			elim_sub.text = "RESPAWN IN %d" % ceili(player.respawn_remaining)
		else:
			elim_sub.text = "WAITING FOR THE NEXT ROUND"
	crosshair.visible = state.phase == 1 and player.health > 0
