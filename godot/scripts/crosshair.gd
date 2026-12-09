extends Control
## Crosshair for the play scene, drawn with lines instead of images.
##
## - Four lines around the centre with a gap, plus a dot in the exact centre
##   (where the bullet goes).
## - The gap ("spread") gets bigger while you move and each time you fire,
##   then shrinks back, so you can see when your aim is settled.
## - When a shot hits, a red X (hit marker) flashes around the centre.
## Every piece has a dark outline so it shows against bright sky and walls.
##
## play.gd sets `moving`, calls kick() on every shot and hit() on every hit.

const LINE_LENGTH := 9.0
const LINE_WIDTH := 2.0
const OUTLINE := 1.5            # dark border around each line
const MIN_GAP := 5.0            # gap when standing still
const MOVE_GAP := 5.0           # extra gap while walking
const KICK_PER_SHOT := 4.0      # extra gap added by each shot
const MAX_KICK := 12.0
const KICK_RECOVERY := 30.0     # pixels per second the kick shrinks back
const HIT_TIME := 0.2           # how long the hit marker shows

const COLOR := Color(1, 1, 1)
const OUTLINE_COLOR := Color(0, 0, 0, 0.7)
const HIT_COLOR := Color(1, 0.2, 0.15)

var moving := false
var kick := 0.0
var gap := MIN_GAP              # the gap actually drawn (eases toward the target)
var hit_left := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


# Called by play.gd each time the gun fires.
func kick_shot() -> void:
	kick = minf(kick + KICK_PER_SHOT, MAX_KICK)


# Called by play.gd each time a shot hits a bot.
func hit() -> void:
	hit_left = HIT_TIME


func _process(delta: float) -> void:
	kick = maxf(kick - KICK_RECOVERY * delta, 0.0)
	if hit_left > 0.0:
		hit_left -= delta
	var target := MIN_GAP + kick
	if moving:
		target += MOVE_GAP
	# Ease toward the target so the lines slide instead of jumping.
	gap = lerpf(gap, target, minf(delta * 15.0, 1.0))
	queue_redraw()


# Draws one line twice: a wider dark one underneath, then the coloured one.
func _outlined_line(from: Vector2, to: Vector2, color: Color) -> void:
	var dir := (to - from).normalized()
	draw_line(from - dir * OUTLINE, to + dir * OUTLINE, OUTLINE_COLOR, LINE_WIDTH + OUTLINE * 2.0)
	draw_line(from, to, color, LINE_WIDTH)


func _draw() -> void:
	var c := size * 0.5     # centre of the screen
	var color := HIT_COLOR if hit_left > 0.0 else COLOR

	# The four lines: left, right, up, down.
	for dir in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		_outlined_line(c + dir * gap, c + dir * (gap + LINE_LENGTH), color)

	# Centre dot.
	draw_rect(Rect2(c - Vector2(2.5, 2.5), Vector2(5, 5)), OUTLINE_COLOR)
	draw_rect(Rect2(c - Vector2(1.5, 1.5), Vector2(3, 3)), color)

	# Hit marker: four short diagonal lines, like an X around the centre.
	if hit_left > 0.0:
		for dir in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var d: Vector2 = dir.normalized()
			_outlined_line(c + d * 10.0, c + d * 18.0, HIT_COLOR)
