extends PanelContainer

const Roster := preload("res://scripts/team_roster.gd")

const MatchStyle := preload("res://scripts/match_style.gd")

var room_code := LineEdit.new()
var invite_panel := VBoxContainer.new()
var invite_code := LineEdit.new()
var copy_invite := MatchStyle.button("Copy invite")
var waiting_roster := HBoxContainer.new()
var team_lists: Array[Label] = []
var roster_version := -1
var identity := VBoxContainer.new()
var selected_team := 0
var team_choices: Array[Button] = []
var tag := LineEdit.new()
var address := LineEdit.new()
var port := SpinBox.new()
var host_button := MatchStyle.button("Host a lobby")
var join_button: Button
var solo_button := MatchStyle.button("DEPLOY    →", true)
var start_button := MatchStyle.button("Start match", true)
var resume := MatchStyle.button("RESUME    →", true)
var rematch_button := MatchStyle.button("Play again", true)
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
	description = MatchStyle.label("Team deathmatch   /   10v10   /   First to 75" if teams else "Elimination   /   Duel", 13, MatchStyle.MUTED)
	column.add_child(description)
	column.add_child(identity)
	identity.add_child(MatchStyle.label("CHOOSE TEAM", 12, MatchStyle.ACCENT))
	var team_row := HBoxContainer.new()
	identity.add_child(team_row)
	for name_text in ["Auto", "Teal", "Orange"]:
		var choice := MatchStyle.button(name_text)
		choice.alignment = HORIZONTAL_ALIGNMENT_CENTER
		choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		team_row.add_child(choice)
		team_choices.append(choice)
		choice.pressed.connect(_select_team.bind(team_choices.size() - 1))
	var tag_row := HBoxContainer.new()
	identity.add_child(tag_row)
	tag_row.add_child(MatchStyle.label("PLAYER TAG", 12, MatchStyle.MUTED))
	tag_row.add_child(tag)
	tag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tag.max_length = 10
	tag.placeholder_text = "Your tag"
	tag.tooltip_text = "Up to 10 letters, numbers, dashes or underscores"
	var config := ConfigFile.new()
	if config.load("user://team_profile.cfg") == OK:
		selected_team = clampi(int(config.get_value("player", "team", 0)), 0, 2)
		tag.text = str(config.get_value("player", "tag", ""))
	_select_team(selected_team)
	join_button = MatchStyle.button("Join lobby" if web else "Join host")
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
	if web:
		host_button.text = "Create lobby"
		network.add_child(host_button)
		room_code.placeholder_text = "Lobby code"
		room_code.max_length = Roster.CODE_LENGTH
		room_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		room_code.text_submitted.connect(func(_code): join_button.pressed.emit())
		if OS.has_feature("web"):
			room_code.text = str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('lobby') || ''")).to_upper()
	var row := HBoxContainer.new()
	network.add_child(row)
	row.add_child(room_code)
	room_code.visible = web
	if not web:
		row.add_child(host_button)
	row.add_child(join_button)
	join_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(invite_panel)
	invite_panel.add_child(MatchStyle.label("LOBBY CODE", 12, MatchStyle.ACCENT))
	var invite_row := HBoxContainer.new()
	invite_panel.add_child(invite_row)
	invite_code.editable = false
	invite_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	invite_row.add_child(invite_code)
	invite_row.add_child(copy_invite)
	invite_panel.add_child(waiting_roster)
	for i in 2:
		var list := MatchStyle.label("", 13, Color("#69d9d3") if i == 0 else Color("#ffad6a"))
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		waiting_roster.add_child(list)
		team_lists.append(list)
	network.visible = web
	lan.pressed.connect(func(): network.visible = not network.visible)
	mode.text = "Switch to Courtyard duel" if teams else "Switch to Strike Yard 10v10"
	column.add_child(mode)
	column.add_child(leave)
	status = MatchStyle.label("", 13, MatchStyle.ACCENT)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(status)
	help.text = "WASD  Move     Shift  Sprint     Space  Jump\nLMB / F  Fire     Arrows  Look     RMB  Aim     R  Reload\nC / Ctrl  Crouch     G  Grenade     Esc  Menu\nTab  Team roster"
	if teams:
		# Only team matches have the knife.
		help.text += "     K  Knife"
	column.add_child(help)
	var credits := LinkButton.new()
	credits.text = "Asset credits"
	credits.add_theme_font_size_override("font_size", 11)
	credits.add_theme_color_override("font_color", MatchStyle.MUTED)
	credits.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	column.add_child(credits)
	var credit_dialog := AcceptDialog.new()
	credit_dialog.title = "Asset credits"
	credit_dialog.dialog_text = "Environment assets: Poly Haven, ambientCG and Quaternius (CC0).\nCharacter rig and animation: Quaternius (CC0).\nFirst-person model: [MW: 2019] Fennec (Viper's GMod MW Base)\nby VuckyZ on Sketchfab, CC BY-NC-SA 4.0. Original model and animations."
	credits.add_child(credit_dialog)
	credits.pressed.connect(func(): credit_dialog.popup_centered())
	set_match(false, 0, false)

func set_match(active: bool, phase: int, host: bool) -> void:
	invite_panel.visible = web and active and not invite_code.text.is_empty()
	waiting_roster.visible = phase == 0
	help.visible = not (web and active and phase == 0)
	identity.visible = teams and not active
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

func save_profile() -> bool:
	tag.text = tag.text.strip_edges().to_upper()
	if not Roster.valid_tag(tag.text):
		return false
	var config := ConfigFile.new()
	config.set_value("player", "team", selected_team)
	config.set_value("player", "tag", tag.text)
	config.save("user://team_profile.cfg")
	return true

func _select_team(index: int) -> void:
	selected_team = index
	var colors := [MatchStyle.ACCENT, Color("#69d9d3"), Color("#ffad6a")]
	for i in team_choices.size():
		var color: Color = colors[i]
		var selected := i == index
		var fill := color.darkened(0.68) if selected else Color("#283334")
		team_choices[i].add_theme_stylebox_override("normal", MatchStyle.panel(fill, color if selected else Color.TRANSPARENT, 6))
		team_choices[i].add_theme_color_override("font_color", color if selected else MatchStyle.MUTED)

func update_room(state: Dictionary) -> void:
	if not state.connected:
		invite_code.text = ""
		roster_version = -1
		return
	if roster_version == state.roster_version:
		return
	roster_version = state.roster_version
	invite_code.text = state.room_code
	for team in 2:
		var names := PackedStringArray()
		for i in range(team * Roster.SIDE, (team + 1) * Roster.SIDE):
			if state.players[i].controller == 1:
				var suffix := "  ·  ADMIN" if i + 1 == state.admin_seat else ""
				names.append(Roster.display(state.players[i], i) + suffix)
		names.insert(0, "%s   %d / %d" % [Roster.NAMES[team], names.size(), Roster.SIDE])
		team_lists[team].text = "\n".join(names)
