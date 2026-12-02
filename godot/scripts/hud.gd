extends CanvasLayer

# Adapted from the HUD in Koushik's PR #20; only replicated state is displayed.
const TEAL := Color("0faaa6")
const ORANGE := Color("ff8b29")
const PANEL_BG := Color(0.07, 0.08, 0.09, 0.72)
const PHASE_NAMES := ["LOBBY / WAITING", "IN GAME", "MATCH OVER"]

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
var hit_sound := AudioStreamPlayer.new()
var hit_time := 0.0
var previous_damage_dealt := 0
var damage_time := 0.0
var previous_health := -1
var previous_shield := -1
var previous_player_id := 0
var _team_id := 0


func _ready() -> void:
	hit_sound.stream = preload("res://assets/audio/hit.wav")
	hit_sound.volume_db = -12
	add_child(hit_sound)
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
	hide()

func _process(delta: float) -> void:
	damage_time = maxf(0.0, damage_time - delta)
	damage_indicator.visible = damage_time > 0.0
	hit_time = maxf(0.0, hit_time - delta)
	hit_indicator.visible = hit_time > 0.0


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


func update_state(state: Dictionary, controls_active: bool) -> void:
	var player_id: int = state.local_player_id
	visible = state.active and (controls_active or (state.get("team_mode", false) and state.phase == 2)) and player_id >= 1 and player_id <= state.players.size()
	if not visible:
		previous_player_id = 0
		damage_time = 0.0
		damage_indicator.visible = false
		hit_time = 0.0
		hit_indicator.visible = false
		return
	var player: Dictionary = state.players[player_id - 1]
	if player.id != player_id:
		hide()
		return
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
	elif state.get("team_mode", false) and state.phase == 1 and player.health <= 0:
		result_label.visible = true
		result_label.text = "RESPAWN IN %d" % ceili(player.respawn_remaining)
	crosshair.visible = state.phase == 1 and player.health > 0
