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

	if errors.is_empty():
		print("FIRETEAM_HEALTH_BAR_SMOKE PASS")
		quit(0)
	else:
		quit(1)
