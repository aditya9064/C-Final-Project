extends CanvasLayer

const Roster := preload("res://scripts/team_roster.gd")

# Adapted from the HUD in Koushik's PR #20; only replicated state is displayed.
const MatchStyle := preload("res://scripts/match_style.gd")
const SquadMap := preload("res://scripts/squad_map.gd")
const TEAL := Color("#64d6d0")
const ORANGE := Color("ff8b29")
const PANEL_BG := Color(0.07, 0.08, 0.09, 0.72)
# The health bar fades from the team colour to amber and then red as health drops.
const HEALTH_WARNING := Color("#ffc23d")
const HEALTH_DANGER := Color("#ff4b3e")
# The pale "damage taken" trail waits a moment, then slides down to the real health.
const TRAIL_COLOR := Color(1.0, 0.86, 0.78, 0.9)
const TRAIL_HOLD_SECONDS := 0.4
const TRAIL_DRAIN_PER_SECOND := 0.6
# Below this much health the bar pulses to warn the player.
const LOW_HEALTH := 0.3
const PULSE_SPEED := 6.0
const PHASE_NAMES := ["LOBBY / WAITING", "IN GAME", "MATCH OVER"]

var health_bar: ProgressBar
var health_label: Label
var health_fill: StyleBoxFlat
var team_accent := TEAL
var health_trail: ProgressBar
var trail_hold := 0.0
var shield_trail: ProgressBar
var shield_hold := 0.0
var trail_player_id := 0
var low_health := false
var pulse_clock := 0.0
var shield_bar: ProgressBar
var shield_label: Label
var team_label: Label
var phase_label: Label
var result_label: Label
var respawn_popup := PanelContainer.new()
var respawn_title: Label
var respawn_countdown: Label
var respawn_notice_time := 0.0
var crosshair: Control
var ammo_label: Label
var weapon_label: Label
var damage_indicator: Label
var hit_indicator: Label
var shield_sound := AudioStreamPlayer.new()
var damage_bearing := 0.0
var has_bearing := false
var feed_lines := PackedStringArray()
var hit_sound := AudioStreamPlayer.new()
var map := SquadMap.new()
var feed: Label
var feed_time := 0.0
var last_life: Array = []
var hit_cross: Control
var health_tint: ColorRect
var identity_label: Label
var network_stats: Label
var capture_hint: Label
var browser_document: JavaScriptObject
var browser_graphics := ""
var roster_panel := PanelContainer.new()
var roster_rows: Array[Label] = []
var score_mode: Label
var reticle_arms: Array[Control] = []
var hit_time := 0.0
var previous_damage_dealt := 0
var damage_time := 0.0
var previous_health := -1
var previous_shield := -1
var previous_player_id := 0
var _team_id := 0


func _ready() -> void:
	if OS.has_feature("web"):
		browser_document = JavaScriptBridge.get_interface("document")
		var adapter := RenderingServer.get_video_adapter_name().to_lower()
		var graphics := "WebGL 2"
		if "swiftshader" in adapter or "llvmpipe" in adapter or "software" in adapter or "basic render" in adapter:
			graphics = "Software rendering"
		elif "intel" in adapter:
			graphics = "Intel graphics"
		var laptop := preload("res://scripts/laptop_graphics.gd").enabled
		browser_graphics = "%s  ·  %s" % ["Laptop" if laptop else "Full detail", graphics]
	add_child(shield_sound)
	shield_sound.stream = preload("res://assets/audio/shield_break.wav")
	shield_sound.volume_db = -11
	hit_sound.stream = preload("res://assets/audio/hit.wav")
	hit_sound.volume_db = -12
	add_child(hit_sound)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	health_tint = ColorRect.new()
	root.add_child(health_tint)
	health_tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	health_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vignette := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = "shader_type canvas_item; void fragment(){float d=length((UV-vec2(0.5))*1.4); COLOR=vec4(0.63,0.055,0.025,smoothstep(0.30,0.96,d)*COLOR.a);}"
	vignette.shader = shader
	health_tint.material = vignette
	_build_crosshair(root)
	_build_matchbar(root)
	_build_health(root)
	_build_ammo(root)
	root.add_child(map)
	map.position = Vector2(24,22)
	map.size = Vector2(154,112)
	map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	feed = _label("",14,MatchStyle.PAPER)
	root.add_child(feed)
	feed.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	feed.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	feed.offset_left = -265
	feed.offset_right = -24
	feed.offset_top = 25
	damage_indicator = _label("TAKING FIRE",13,Color("#ffc3aa"))
	root.add_child(damage_indicator)
	damage_indicator.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	damage_indicator.offset_left = -40
	damage_indicator.offset_top = 52
	damage_indicator.hide()
	hit_indicator = _label("",15,MatchStyle.ACCENT)
	root.add_child(hit_indicator)
	hit_indicator.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	hit_indicator.offset_left = 22
	hit_indicator.offset_top = -29
	hit_indicator.hide()
	_build_respawn_popup(root)
	hide()

func _process(delta: float) -> void:
	damage_time = maxf(0.0, damage_time - delta)
	damage_indicator.visible = damage_time > 0.0
	hit_time = maxf(0.0, hit_time - delta)
	hit_indicator.visible = hit_time > 0.0
	hit_cross.visible = hit_time > 0.70 and crosshair.visible
	_update_trail(delta)
	_update_pulse(delta)
	health_tint.modulate.a = minf(0.60, damage_time)
	feed_time = maxf(0.0,feed_time-delta)
	feed.visible = feed_time > 0.0
	if respawn_notice_time > 0.0:
		respawn_notice_time = maxf(0.0, respawn_notice_time - delta)
		if respawn_notice_time == 0.0:
			respawn_popup.hide()


func _panel() -> StyleBoxFlat:
	return MatchStyle.panel(Color("#142023dc"),Color("#a8b2a2"),10)

func _label(text: String, size: int, color: Color) -> Label:
	var l := MatchStyle.label(text,size,color)
	l.add_theme_constant_override("shadow_offset_x",1)
	l.add_theme_constant_override("shadow_offset_y",1)
	l.add_theme_color_override("font_shadow_color",Color("#12191dbb"))
	return l

func _build_respawn_popup(root: Control) -> void:
	root.add_child(respawn_popup)
	respawn_popup.custom_minimum_size = Vector2(242, 82)
	respawn_popup.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	respawn_popup.position.y -= 84
	respawn_popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	respawn_popup.add_theme_stylebox_override("panel", MatchStyle.panel(MatchStyle.INK, MatchStyle.ACCENT, 12))
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 0)
	respawn_popup.add_child(column)
	respawn_title = _label("YOU DIED", 15, MatchStyle.PAPER)
	respawn_countdown = _label("", 28, MatchStyle.ACCENT)
	for line in [respawn_title, respawn_countdown]:
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(line)
	respawn_popup.hide()

func _update_respawn_popup(state: Dictionary, player: Dictionary) -> void:
	if not state.get("team_mode", false) or state.phase != 1:
		respawn_popup.hide()
		respawn_notice_time = 0.0
	elif player.health <= 0:
		respawn_title.text = "YOU DIED"
		respawn_countdown.text = "Respawn in %d" % ceili(player.respawn_remaining)
		respawn_notice_time = 0.0
		respawn_popup.show()
	elif respawn_popup.visible and previous_player_id == player.id and previous_health == 0:
		# The host restores health on the tick the countdown reaches zero.
		respawn_title.text = "RESPAWNED"
		respawn_countdown.text = "0"
		respawn_notice_time = 0.6
		respawn_popup.show()
	elif previous_player_id != player.id:
		respawn_popup.hide()
		respawn_notice_time = 0.0

func _build_crosshair(root: Control) -> void:
	crosshair = Control.new()
	root.add_child(crosshair)
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in 4:
		var line := ColorRect.new()
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.color = Color("#f2f3dc")
		crosshair.add_child(line)
		reticle_arms.append(line)
	hit_cross = Control.new()
	crosshair.add_child(hit_cross)
	hit_cross.rotation = PI*0.25
	for i in 4:
		var mark := Line2D.new()
		var ray := Vector2.RIGHT.rotated(i*PI/2)
		mark.points = PackedVector2Array([ray*5,ray*12])
		mark.width = 2
		mark.default_color = MatchStyle.ACCENT
		hit_cross.add_child(mark)
	hit_cross.hide()
	set_reticle(false,false,0,0)

func set_reticle(ads: bool, sprint: bool, motion: float, kick: float) -> void:
	var gap := 4.0 + motion*3.0 + kick*120.0
	for i in reticle_arms.size():
		var arm := reticle_arms[i]
		arm.visible = not ads and not sprint
		var dir := Vector2.RIGHT.rotated(i*PI/2)
		arm.size = Vector2(7,2) if i%2==0 else Vector2(2,7)
		arm.position = (dir*(gap+3.5)-arm.size*0.5).round()

func _build_matchbar(root: Control) -> void:
	var panel := PanelContainer.new()
	root.add_child(panel)
	panel.add_theme_stylebox_override("panel",_panel())
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.offset_top = 18
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation",0)
	panel.add_child(col)
	score_mode = _label("TEAM DEATHMATCH  /  75",11,MatchStyle.ACCENT)
	col.add_child(score_mode)
	score_mode.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	phase_label = _label("",20,MatchStyle.PAPER)
	col.add_child(phase_label)
	phase_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	identity_label = _label("", 12, MatchStyle.PAPER)
	identity_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(identity_label)
	roster_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	roster_panel.add_theme_stylebox_override("panel", _panel())
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 32)
	roster_panel.add_child(columns)
	for side in 2:
		var column := VBoxContainer.new()
		column.custom_minimum_size.x = 158
		columns.add_child(column)
		column.add_child(_label(Roster.NAMES[side], 16, TEAL if side == 0 else ORANGE))
		for slot in Roster.SIDE:
			var row := _label("", 13, MatchStyle.PAPER)
			column.add_child(row)
			roster_rows.append(row)
	roster_panel.hide()
	network_stats = _label("", 12, MatchStyle.PAPER)
	network_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	network_stats.hide()
	col.add_child(network_stats)
	capture_hint = _label("Click for mouse look · Arrows aim · F fires", 13, MatchStyle.ACCENT)
	capture_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(capture_hint)
	result_label = _label("",15,MatchStyle.ACCENT)
	col.add_child(result_label)
	col.add_child(roster_panel)

func _build_health(root: Control) -> void:
	var panel := PanelContainer.new()
	root.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	panel.offset_left = 24
	panel.offset_top = -105
	panel.offset_bottom = -20
	panel.add_theme_stylebox_override("panel",_panel())
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation",2)
	panel.add_child(col)
	team_label = _label("",12,TEAL)
	col.add_child(team_label)
	for title in ["HP","SH"]:
		var row := HBoxContainer.new()
		col.add_child(row)
		var caption := _label(title,12,MatchStyle.MUTED)
		caption.custom_minimum_size.x = 25
		row.add_child(caption)
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(98,7)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.add_theme_stylebox_override("background",MatchStyle.panel(Color("#445457"),Color.TRANSPARENT,0))
		bar.add_theme_stylebox_override("fill",MatchStyle.panel(MatchStyle.PAPER if title=="HP" else TEAL,Color.TRANSPARENT,0))
		row.add_child(bar)
		var value := _label("",14,MatchStyle.PAPER)
		row.add_child(value)
		if title=="HP":
			health_bar=bar
			health_label=value
		else:
			shield_bar=bar
			shield_label=value
	health_trail = _make_trail(health_bar)
	shield_trail = _make_trail(shield_bar)


# A second bar drawn behind the real one. It takes over the background, so
# the space between the real health and the trail shows the trail colour.
func _make_trail(bar: ProgressBar) -> ProgressBar:
	var trail := ProgressBar.new()
	trail.show_percentage = false
	trail.show_behind_parent = true
	trail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	trail.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	trail.add_theme_stylebox_override("background", bar.get_theme_stylebox("background"))
	trail.add_theme_stylebox_override("fill", MatchStyle.panel(TRAIL_COLOR, Color.TRANSPARENT, 0))
	bar.add_theme_stylebox_override("background", StyleBoxEmpty.new())
	bar.add_child(trail)
	return trail


func _update_pulse(delta: float) -> void:
	if not low_health:
		pulse_clock = 0.0
		health_bar.modulate = Color.WHITE
		health_label.modulate = Color.WHITE
		return
	pulse_clock += delta
	# Goes smoothly between 0 and 1 a few times a second.
	var beat := 0.5 + 0.5 * sin(pulse_clock * PULSE_SPEED)
	var glow := Color(1.0 + 0.6 * beat, 1.0, 1.0, 0.65 + 0.35 * beat)
	health_bar.modulate = glow
	health_label.modulate = glow


func _update_trail(delta: float) -> void:
	trail_hold = _drain(health_bar, health_trail, trail_hold, delta)
	shield_hold = _drain(shield_bar, shield_trail, shield_hold, delta)


# Moves one trail toward its bar and returns how much hold time is left.
func _drain(bar: ProgressBar, trail: ProgressBar, hold: float, delta: float) -> float:
	if trail.value <= bar.value:
		# Healing, recharging or respawning: the trail just follows the bar up.
		trail.value = bar.value
		return 0.0
	if hold > 0.0:
		return hold - delta
	var step := trail.max_value * TRAIL_DRAIN_PER_SECOND * delta
	trail.value = maxf(trail.value - step, bar.value)
	return 0.0

func _build_ammo(root: Control) -> void:
	var panel := PanelContainer.new()
	root.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.offset_right = -24
	panel.offset_left = -177
	panel.offset_top = -93
	panel.offset_bottom = -20
	panel.add_theme_stylebox_override("panel",_panel())
	var col := VBoxContainer.new()
	panel.add_child(col)
	weapon_label = _label("CARBINE   /   AUTO",11,MatchStyle.ACCENT)
	col.add_child(weapon_label)
	ammo_label = _label("",24,MatchStyle.PAPER)
	col.add_child(ammo_label)


# Colour for the health bar. fraction is health / max health (0 to 1).
# Above 60% it stays the team colour, down to 30% it turns amber,
# and below that it turns red.
static func health_color(fraction: float, accent: Color) -> Color:
	if fraction >= 0.6:
		return accent
	if fraction >= 0.3:
		return accent.lerp(HEALTH_WARNING, (0.6 - fraction) / 0.3)
	return HEALTH_WARNING.lerp(HEALTH_DANGER, (0.3 - maxf(fraction, 0.0)) / 0.3)


func update_state(state: Dictionary, controls_active: bool) -> void:
	var player_id: int = state.local_player_id
	visible = state.active and (controls_active or (state.get("team_mode", false) and state.phase == 2)) and player_id >= 1 and player_id <= state.players.size()
	if not visible:
		respawn_popup.hide()
		respawn_notice_time = 0.0
		last_life.clear()
		feed_lines.clear()
		feed_time = 0.0
		previous_player_id = 0
		damage_time = 0.0
		damage_indicator.visible = false
		hit_time = 0.0
		hit_indicator.visible = false
		return
	var player: Dictionary = state.players[player_id - 1]
	if player.id != player_id:
		previous_player_id = 0
		respawn_notice_time = 0.0
		respawn_popup.hide()
		hide()
		return
	_update_respawn_popup(state, player)
	if previous_player_id == player_id and player.damage_dealt > previous_damage_dealt:
		hit_sound.play()
		hit_indicator.text = str(player.damage_dealt - previous_damage_dealt)
		hit_time = 1.0
		hit_indicator.visible = true
	elif previous_player_id != player_id or player.damage_dealt < previous_damage_dealt:
		hit_time = 0.0
		hit_indicator.visible = false
	previous_damage_dealt = player.damage_dealt
	if previous_player_id == player_id and (previous_health > player.health or previous_shield > player.shield):
		var attacker: int = player.get("last_attacker", 0)
		has_bearing = attacker > 0 and attacker <= state.players.size()
		if has_bearing:
			var incoming: Vector3 = state.players[attacker - 1].position - player.position
			damage_bearing = atan2(incoming.x, -incoming.z)
		if previous_shield > 0 and player.shield == 0:
			shield_sound.play()
		damage_time = 1.0
		damage_indicator.visible = true
	elif previous_player_id != player_id or player.health > previous_health or player.shield > previous_shield:
		damage_time = 0.0
		damage_indicator.visible = false
	if has_bearing and damage_time > 0:
		var angle := wrapf(damage_bearing - float(player.yaw), -PI, PI)
		var side := roundi(angle / (PI * 0.5))
		damage_indicator.text = ["FRONT", "RIGHT", "BEHIND", "LEFT"][posmod(side, 4)]
		damage_indicator.offset_left = -35 + 80 * sin(angle)
		damage_indicator.offset_top = -10 - 68 * cos(angle)
	else:
		damage_indicator.text = "TAKING FIRE"
		damage_indicator.offset_left = -40
		damage_indicator.offset_top = 52
	previous_player_id = player_id
	previous_health = player.health
	previous_shield = player.shield
	var team_id := 1 if player_id <= (Roster.SIDE if state.get("team_mode", false) else 1) else 2
	if _team_id != team_id:
		_team_id = team_id
		var accent := TEAL if team_id == 1 else ORANGE
		team_label.text = "TEAL" if team_id == 1 else "ORANGE"
		team_label.add_theme_color_override("font_color", accent)
		var fill := StyleBoxFlat.new()
		fill.bg_color = accent
		fill.set_corner_radius_all(3)
		health_bar.add_theme_stylebox_override("fill", fill)
		health_fill = fill
		team_accent = accent
	health_fill.bg_color = health_color(float(player.health) / maxf(float(player.max_health), 1.0), team_accent)
	health_bar.max_value = player.max_health
	health_trail.max_value = player.max_health
	if player.health < health_bar.value and trail_player_id == player_id:
		# Just took damage: keep the old health showing for a moment.
		trail_hold = TRAIL_HOLD_SECONDS
	elif trail_player_id != player_id:
		health_trail.value = player.health
	health_bar.value = player.health
	var health_fraction := float(player.health) / maxf(float(player.max_health), 1.0)
	low_health = player.health > 0 and health_fraction < LOW_HEALTH
	health_label.text = str(player.health)
	shield_bar.max_value = player.max_shield
	shield_trail.max_value = player.max_shield
	if player.shield < shield_bar.value and trail_player_id == player_id:
		shield_hold = TRAIL_HOLD_SECONDS
	elif trail_player_id != player_id:
		shield_trail.value = player.shield
	shield_bar.value = player.shield
	trail_player_id = player_id
	shield_label.text = str(player.shield)
	ammo_label.text = "RELOADING" if player.reloading else "%d / %d" % [player.ammo, player.max_ammo]
	# The knife has no ammo, so show its name instead of the rifle's count.
	if player.get("knife_out", false):
		weapon_label.text = "MELEE   /   K TO SWAP"
		ammo_label.text = "KNIFE"
	else:
		weapon_label.text = "CARBINE   /   AUTO"
	map.show_squad(state)
	score_mode.text = "TEAM DEATHMATCH   /   FIRST TO 75" if state.get("team_mode",false) else "COURTYARD   /   DUEL"
	phase_label.text = PHASE_NAMES[state.phase]
	capture_hint.visible = browser_document != null and controls_active and state.phase == 1 and browser_document.pointerLockElement == null
	identity_label.visible = state.get("team_mode", false)
	roster_panel.visible = identity_label.visible and Input.is_physical_key_pressed(KEY_TAB)
	network_stats.visible = roster_panel.visible and state.get("predict_local", false)
	if network_stats.visible:
		var ack := float(state.get("input_ack_ms", -1))
		var timing := "%d ms" % roundi(ack) if ack >= 0 else "waiting"
		var pacing := ""
		if state.get("frame_p95_ms", 0) > 0:
			pacing = "    ·    95%% of frames ≤ %d ms" % state.frame_p95_ms
		network_stats.text = "%d FPS%s    ·    Input acknowledgment %s\n%s" % [Engine.get_frames_per_second(), pacing, timing, browser_graphics]
	if state.get("team_mode", false):
		var humans := 0
		for i in state.players.size():
			var entry: Dictionary = state.players[i]
			humans += int(entry.controller == 1)
			if roster_panel.visible:
				var role := "YOU" if i == player_id - 1 else ("PLAYER" if entry.controller == 1 else "BOT")
				roster_rows[i].text = "%s   ·   %s" % [Roster.display(entry, i), role]
		identity_label.text = "%s  /  %s     ·     %d HUMAN  /  %d BOT" % [Roster.NAMES[team_id - 1], Roster.display(player, player_id - 1), humans, Roster.TOTAL - humans]
		phase_label.text = "TEAL   %d - %d   ORANGE" % [state.scores[0],state.scores[1]]
		var life := []
		for i in state.players.size():
			life.append(state.players[i].health > 0)
			var attacker: int = state.players[i].get("last_attacker", 0)
			if last_life.size() == state.players.size() and last_life[i] and not life[i] and attacker in range(1, state.players.size() + 1):
				var victim := Roster.display(state.players[i], i)
				var line := "%s  eliminated  %s" % [Roster.display(state.players[attacker - 1], attacker - 1), victim]
				if feed_time <= 0:
					feed_lines.clear()
				feed_lines.append(line)
				if feed_lines.size() > 3:
					feed_lines.remove_at(0)
				feed.text = "\n".join(feed_lines)
				feed_time = 2.4
		last_life = life
	result_label.text = ""
	result_label.visible = state.phase == 2 and state.winner_id in [1, 2]
	if result_label.visible:
		result_label.text = "TEAL WINS" if state.winner_id == 1 else "ORANGE WINS"
	elif state.phase == 2 and state.winner_id == 0:
		result_label.visible = true
		result_label.text = "DRAW"
	crosshair.visible = state.phase == 1 and player.health > 0
