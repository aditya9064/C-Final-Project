extends PanelContainer

const MatchStyle := preload("res://scripts/match_style.gd")

var address := LineEdit.new()
var port := SpinBox.new()
var host_button := MatchStyle.button("Host a lobby")
var join_button := MatchStyle.button("Join host")
var solo_button := MatchStyle.button("DEPLOY    →", true)
var start_button := MatchStyle.button("START MATCH    →", true)
var resume := MatchStyle.button("RESUME    →", true)
var rematch_button := MatchStyle.button("PLAY AGAIN    →", true)
var leave := MatchStyle.button("Leave match")
var mode := MatchStyle.button("")
var lan := MatchStyle.button("Play over LAN")
var network := VBoxContainer.new()
var description: Label
var status: Label
var help := MatchStyle.label("", 12, MatchStyle.MUTED)
var web := false
var teams := false

func setup(team_mode: bool, web_mode: bool) -> void:
	teams = team_mode
	web = web_mode
	add_theme_stylebox_override("panel", MatchStyle.panel(MatchStyle.INK, MatchStyle.ACCENT, 20))
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	offset_left = 34
	offset_right = 354
	grow_vertical = Control.GROW_DIRECTION_BOTH
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	add_child(column)
	column.add_child(MatchStyle.label("F I R E T E A M    /    S K I R M I S H", 12, MatchStyle.ACCENT))
	column.add_child(MatchStyle.label("STRIKE YARD" if teams else "COURTYARD", 36))
	description = MatchStyle.label("Team deathmatch   /   3v3   /   First to 30" if teams else "Elimination   /   Duel", 13, MatchStyle.MUTED)
	column.add_child(description)
	for b in [solo_button, resume, start_button, rematch_button, lan]:
		column.add_child(b)
	column.add_child(network)
	address.text = "127.0.0.1"
	address.placeholder_text = "Host address"
	address.tooltip_text = "Host IP address"
	port.min_value = 1
	port.max_value = 65535
	port.value = 28770 if web else 27770
	port.tooltip_text = "Match port"
	var fields := HBoxContainer.new()
	network.add_child(fields)
	fields.add_child(address)
	address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fields.add_child(port)
	fields.visible = not web
	var row := HBoxContainer.new()
	network.add_child(row)
	for b in [host_button, join_button]:
		row.add_child(b)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host_button.visible = not web
	join_button.text = "JOIN MATCH    →" if web else "Join host"
	network.visible = web
	lan.pressed.connect(func(): network.visible = not network.visible)
	mode.text = "Switch to Courtyard duel" if teams else "Switch to Strike Yard 3v3"
	column.add_child(mode)
	column.add_child(leave)
	status = MatchStyle.label("", 13, MatchStyle.ACCENT)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(status)
	help.text = "WASD  Move     Shift  Sprint     Space  Jump\nLMB  Fire     RMB  Aim     R  Reload\nC / Ctrl  Crouch     G  Grenade     Esc  Menu"
	column.add_child(help)
	set_match(false, 0, false)

func set_match(active: bool, phase: int, host: bool) -> void:
	solo_button.visible = not active and not web
	lan.visible = not active and not web
	if active:
		network.hide()
	elif web:
		network.show()
	mode.visible = not active and not web
	resume.visible = active and phase == 1
	start_button.visible = teams and active and phase == 0 and host
	rematch_button.visible = active and phase == 2 and host
	leave.visible = active
