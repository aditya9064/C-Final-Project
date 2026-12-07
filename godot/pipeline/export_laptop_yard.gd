extends SceneTree
## Regenerate web/laptop-yard.json after editing the arena:
## godot --headless --path godot --script res://pipeline/export_laptop_yard.gd

class SourceArena extends "res://scripts/strike_yard.gd":
	func _batch_static_boxes() -> void:
		pass # Read original box transforms and materials before renderer batching.

var shapes := []

func _initialize() -> void:
	call_deferred("_export")

func _export() -> void:
	var arena := preload("res://scenes/strike_yard.tscn").instantiate()
	arena.set_script(SourceArena)
	root.add_child(arena)
	var colors := {}
	for key in arena._mat:
		var material: Material = arena._mat[key]
		var color := Color("677472")
		if material is StandardMaterial3D:
			color = material.albedo_color
		match key:
			"brick": color = Color("946650")
			"road": color = Color("52595b")
			"glass": color = Color("567785")
			"rust", "oxide": color = Color("9b5a3f")
			"ballast": color = Color("6d7169")
		colors[material] = color.to_html(false)
	for collider: CollisionShape3D in arena.find_children("*", "CollisionShape3D", true, false):
		var tint: String = "67745e"
		for child in collider.get_parent().get_children():
			if child is MeshInstance3D:
				tint = colors.get(child.material_override, tint)
				break
		var shape := collider.shape
		if shape is BoxShape3D:
			_add_shape(0, tint, collider.global_transform, shape.size)
		elif shape is CylinderShape3D:
			_add_shape(1, tint, collider.global_transform, Vector3(shape.radius * 2, shape.height, shape.radius * 2))
		else:
			push_error("Unsupported arena collider: " + shape.get_class())
			quit(1)
			return
	for item: MeshInstance3D in arena.find_children("*", "MeshInstance3D", true, false):
		if item.get_parent() is StaticBody3D or not colors.has(item.material_override):
			continue
		var mesh := item.mesh
		if mesh is BoxMesh or mesh is CylinderMesh:
			var size := mesh.get_aabb().size
			# Keep architecture and landmarks. Omit tiny hardware and repeated sleepers.
			if size[size.max_axis_index()] >= 2.5 and size.x * size.y * size.z > 0.16:
				_add_shape(int(mesh is CylinderMesh), colors[item.material_override], item.global_transform, size)
	var file := FileAccess.open("res://../web/laptop-yard.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(shapes))
	print("Saved %d laptop arena shapes" % shapes.size())
	quit()

func _add_shape(kind: int, tint: String, pose: Transform3D, size: Vector3) -> void:
	var entry := [kind, tint]
	var basis := pose.basis.scaled_local(size)
	for vector: Vector3 in [pose.origin, basis.x, basis.y, basis.z]:
		for n in 3:
			entry.append(roundi(vector[n] * 100))
	shapes.append(entry)
