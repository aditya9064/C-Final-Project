extends SceneTree
## Checks the health bar: its colour, and later its smooth drain and pulse.

const Hud := preload("res://scripts/hud.gd")

var errors: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(condition: bool, message: String) -> void:
	if not condition:
		errors.append(message)
		push_error(message)

func _run() -> void:
	# Colour: team colour when healthy, amber when hurt, red when nearly dead.
	_check(Hud.health_color(1.0, Hud.TEAL) == Hud.TEAL, "Full health must use the team colour")
	_check(Hud.health_color(0.6, Hud.ORANGE) == Hud.ORANGE, "60% health must still use the team colour")
	_check(Hud.health_color(0.3, Hud.TEAL).is_equal_approx(Hud.HEALTH_WARNING), "30% health must be amber")
	_check(Hud.health_color(0.0, Hud.TEAL).is_equal_approx(Hud.HEALTH_DANGER), "0% health must be red")
	var hurt := Hud.health_color(0.45, Hud.TEAL)
	_check(hurt != Hud.TEAL and hurt != Hud.HEALTH_WARNING, "Health between 30% and 60% must blend")

	# Damage trail: the real bar drops at once, the trail waits and then drains.
	var hud: CanvasLayer = Hud.new()
	root.add_child(hud)
	var session := FireteamTeamSession.new()
	root.add_child(session)
	_check(session.host_game(0) and session.start_match(), "Could not start a match")
	await physics_frame
	var state: Dictionary = session.get_state()
	hud.update_state(state, true)
	_check(hud.health_trail.value == 100, "Trail must start at full health")
	var hurt_state: Dictionary = state.duplicate(true)
	hurt_state.players[0].health = 40
	hud.update_state(hurt_state, true)
	_check(hud.health_bar.value == 40, "Health bar must drop straight away")
	hud._update_trail(0.2)
	_check(hud.health_trail.value == 100, "Trail must hold the old health for a moment")
	hud._update_trail(0.3)
	hud._update_trail(0.5)
	_check(hud.health_trail.value < 100 and hud.health_trail.value >= 40, "Trail must drain toward the health")
	hud._update_trail(2.0)
	_check(hud.health_trail.value == 40, "Trail must end at the real health")
	hud.update_state(state, true)
	hud._update_trail(0.0)
	_check(hud.health_trail.value == 100, "Trail must follow healing straight up")

	# The shield bar gets the same trail.
	var shield_hit: Dictionary = state.duplicate(true)
	shield_hit.players[0].shield = 25
	hud.update_state(shield_hit, true)
	_check(hud.shield_bar.value == 25, "Shield bar must drop straight away")
	hud._update_trail(0.2)
	_check(hud.shield_trail.value == 100, "Shield trail must hold for a moment")
	hud._update_trail(3.0)
	hud._update_trail(3.0)
	_check(hud.shield_trail.value == 25, "Shield trail must end at the real shield")
	hud.update_state(state, true)
	hud._update_trail(0.0)
	_check(hud.shield_trail.value == 100, "Shield trail must follow a recharge straight up")

	# Low health pulse: only below 30%, and it stops once healed.
	hud._update_pulse(0.1)
	_check(hud.health_bar.modulate == Color.WHITE, "Healthy players must not see a pulse")
	var low_state: Dictionary = state.duplicate(true)
	low_state.players[0].health = 20
	hud.update_state(low_state, true)
	hud._update_pulse(0.1)
	var first: Color = hud.health_bar.modulate
	hud._update_pulse(0.25)
	_check(first != Color.WHITE and hud.health_bar.modulate != first, "Low health must pulse")
	var dead_state: Dictionary = state.duplicate(true)
	dead_state.players[0].health = 0
	hud.update_state(dead_state, true)
	hud._update_pulse(0.1)
	_check(hud.health_bar.modulate == Color.WHITE, "Dead players must not see a pulse")
	hud.update_state(state, true)
	hud._update_pulse(0.1)
	_check(hud.health_bar.modulate == Color.WHITE, "The pulse must stop after healing")
	session.stop_game()
	session.queue_free()
	hud.queue_free()

	if errors.is_empty():
		print("FIRETEAM_HEALTH_BAR_SMOKE PASS")
		quit(0)
	else:
		quit(1)
