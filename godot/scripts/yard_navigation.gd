extends RefCounted

# Build a walkable graph from the same static collision shapes as the match.
# Each edge is swept at capsule width so thin walls between grid points count.
var graph := AStar3D.new()
var built := false
var paths := {}
var session: Node3D
var actors := []
var clearance := PhysicsShapeQueryParameters3D.new()

func _init(owner: Node3D) -> void:
	session = owner
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.34
	capsule.height = 1.68
	clearance.shape = capsule
	clearance.collision_mask = 1

func _set_probe(feet: Vector3, motion := Vector3.ZERO) -> void:
	clearance.transform = Transform3D(Basis.IDENTITY, feet + Vector3.UP * 0.96)
	clearance.motion = motion

func build() -> void:
	built = true
	var space := session.get_world_3d().direct_space_state
	for z in range(-32, 33, 2):
		for x in range(-50, 51, 2):
			var tip := Vector3(x, 2.2, z)
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(tip, tip - Vector3.UP * 2.8, 1))
			if hit.is_empty() or hit.position.y > 1.45 or hit.normal.y < 0.80:
				continue
			var feet: Vector3 = hit.position
			_set_probe(feet)
			if not space.intersect_shape(clearance, 1).is_empty():
				continue
			var id := (z + 32) * 64 + x + 50
			graph.add_point(id, feet)
			for offset in [-2, -128, -130, -126]:
				var adjacent: int = id + offset
				if adjacent < 0 or not graph.has_point(adjacent):
					continue
				var previous := graph.get_point_position(adjacent)
				var travel := previous - feet
				if absf(travel.y) > 0.55 or travel.length_squared() > 8.4:
					continue
				_set_probe(feet, travel)
				if space.cast_motion(clearance)[0] >= 0.999:
					graph.connect_points(id, adjacent)

func next_step(slot: int, feet: Vector3, goal: Vector3) -> Vector3:
	if graph.get_point_count() == 0:
		return goal
	var route: Dictionary = paths.get(slot, {})
	var replan: bool = route.is_empty() or route.goal != goal
	if not replan:
		var cached: PackedVector3Array = route.points
		replan = feet.distance_to(route.last) > 3.4 or (route.index < cached.size() and feet.distance_to(cached[route.index]) > 3.4)
	if replan:
		var start := graph.get_closest_point(feet)
		var end := graph.get_closest_point(goal)
		var points := graph.get_point_path(start, end, true)
		route = {"goal":goal, "last":feet, "points":points, "index":0}
		paths[slot] = route
	var points: PackedVector3Array = route.points
	while route.index < points.size() and Vector2(feet.x - points[route.index].x, feet.z - points[route.index].z).length() < 0.58:
		route.index += 1
	route.last = feet
	if route.index < points.size():
		return points[route.index]
	return goal if feet.distance_to(goal) < 3.0 else feet

func spawn_rating(slot: int, point: Vector3) -> float:
	var space := session.get_world_3d().direct_space_state
	_set_probe(point)
	if not space.intersect_shape(clearance, 1).is_empty():
		return -INF
	var score := 0.0
	for i in actors.size():
		if (slot < 10) == (i < 10) or actors[i].health <= 0:
			continue
		var eye := point + Vector3.UP * 1.6
		var other: Vector3 = actors[i].position + Vector3.UP * 1.4
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, other, 1)).is_empty():
			score -= 125.0
	return score
