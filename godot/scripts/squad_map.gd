extends Control

const Yard := preload("res://scripts/strike_yard.gd")
const SCALE := 3.0
var players: Array = []
var local_id := 0

func show_squad(state: Dictionary) -> void:
	visible = state.get("team_mode", false) and state.phase == 1
	if not visible:
		return
	players = state.players
	local_id = state.local_player_id
	queue_redraw()

func _draw() -> void:
	var center := size * 0.5
	draw_rect(Rect2(Vector2.ZERO, size), Color("#111c20dc"))
	for x in range(-20, 21, 5):
		draw_line(center + Vector2(x * SCALE, -49), center + Vector2(x * SCALE, 49), Color("#52606475"))
	for z in range(-15, 16, 5):
		draw_line(center + Vector2(-70, z * SCALE), center + Vector2(70, z * SCALE), Color("#52606475"))
	draw_rect(Rect2(center - Vector2(70.5, 49.8), Vector2(141, 99.6)), Color("#879690"), false, 1)
	for item in Yard.FREIGHT:
		var dimensions := Vector2(item[2], item[3]) * SCALE
		var pos := center + Vector2(item[0], item[1]) * SCALE
		draw_rect(Rect2(pos - dimensions * 0.5, dimensions), Color("#89928b"))
	for i in mini(3, players.size()):
		var player: Dictionary = players[i]
		if not player.id or player.health <= 0:
			continue
		var dot := center + Vector2(player.position.x, player.position.z) * SCALE
		var forward := Vector2(sin(player.yaw), -cos(player.yaw))
		var side := forward.orthogonal()
		var color := Color("#ffe395") if player.id == local_id else Color("#64d6d0")
		draw_colored_polygon(PackedVector2Array([dot + forward * 5.5, dot - forward * 3.5 + side * 3.5, dot - forward * 3.5 - side * 3.5]), color)
