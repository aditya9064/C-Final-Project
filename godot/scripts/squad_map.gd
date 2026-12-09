extends Control

const Roster := preload("res://scripts/team_roster.gd")

const Yard := preload("res://scripts/strike_yard.gd")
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
	var map_scale := minf((size.x - 12.0) / Yard.BOUNDS.x, (size.y - 12.0) / Yard.BOUNDS.y)
	var extent := Yard.BOUNDS * map_scale
	var bounds := Rect2(center - extent * 0.5, extent)
	for x in range(-50, 51, 10):
		var dx := x * map_scale
		draw_line(Vector2(center.x + dx, bounds.position.y), Vector2(center.x + dx, bounds.end.y), Color("#52606475"))
	for z in range(-30, 31, 10):
		var dz := z * map_scale
		draw_line(Vector2(bounds.position.x, center.y + dz), Vector2(bounds.end.x, center.y + dz), Color("#52606475"))
	draw_rect(bounds, Color("#879690"), false, 1)
	for footprint: Rect2 in [Yard.OFFICE, Yard.SIGNAL, Yard.PLATFORM, Yard.HALL]:
		var area := Rect2(center + footprint.position * map_scale, footprint.size * map_scale)
		draw_rect(area, Color("#475956") if footprint == Yard.HALL else Color("#77817b"))
		if footprint == Yard.HALL:
			draw_line(area.position, Vector2(area.end.x, area.position.y), Color("#bbc2b9"), 1)
	for item in Yard.FREIGHT:
		var dimensions := Vector2(item[2], item[3]) * map_scale
		var pos := center + Vector2(item[0], item[1]) * map_scale
		draw_rect(Rect2(pos - dimensions * 0.5, dimensions), Color("#89928b"))
	for wagon: Vector2 in Yard.WAGONS:
		draw_rect(Rect2(center + (wagon - Vector2(6.7, 1.5)) * map_scale, Vector2(13.4, 3) * map_scale), Color("#ac9370"))
	var first := 0 if local_id <= Roster.SIDE else Roster.SIDE
	for i in range(first, mini(first + Roster.SIDE, players.size())):
		var player: Dictionary = players[i]
		if not player.id or player.health <= 0:
			continue
		var dot := center + Vector2(player.position.x, player.position.z) * map_scale
		var forward := Vector2(sin(player.yaw), -cos(player.yaw))
		var side := forward.orthogonal()
		var color := Color("#ffe395") if player.id == local_id else (Color("#64d6d0") if first == 0 else Color("#ffac6a"))
		draw_colored_polygon(PackedVector2Array([dot + forward * 5.5, dot - forward * 3.5 + side * 3.5, dot - forward * 3.5 - side * 3.5]), color)
