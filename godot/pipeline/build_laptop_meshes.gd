extends SceneTree
## Offline: godot --headless --path godot --script res://pipeline/build_laptop_meshes.gd
## Store geometry only. The client binds the original textures and skeletons.

const ROOT := "res://assets/models/"
var library := MeshLibrary.new()
var before := 0
var after := 0

func _initialize() -> void:
	for folder in ["characters", "weapons", "terminal", "nature", "distance"]:
		for file in DirAccess.get_files_at(ROOT + folder):
			if not file.get_extension() in ["glb", "gltf", "res"] or "team_hat" in file:
				continue
			var path: String = ROOT + folder + "/" + file
			if folder == "distance":
				_bake(path, load(path), 0.035 if "weapon" in file else 0.075)
				continue
			var scene: Node = load(path).instantiate()
			for part: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
				var ratio := 0.15 if "viewmodel" in file else 0.12
				if folder == "terminal":
					ratio = 0.04
				_bake(path + "|" + str(scene.get_path_to(part)), part.mesh, ratio)
			scene.free()
	var result := ResourceSaver.save(library, ROOT + "laptop_meshes.res", ResourceSaver.FLAG_COMPRESS)
	print("Laptop meshes: ", library.get_item_list().size(), " parts; triangles ", before, " -> ", after)
	quit(0 if result == OK else 1)

func _bake(key: String, mesh: ArrayMesh, ratio: float) -> void:
	var output := ArrayMesh.new()
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var original: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if original.is_empty():
			return
		# Regenerate geometric LODs once, offline. Reuse original skin weights,
		# normals and UV seams for every retained vertex.
		var reducer := ImporterMesh.new()
		var simplified := arrays.duplicate()
		simplified[Mesh.ARRAY_BONES] = null
		simplified[Mesh.ARRAY_WEIGHTS] = null
		reducer.add_surface(Mesh.PRIMITIVE_TRIANGLES, simplified)
		reducer.generate_lods(60, 25, [])
		var indices := original
		for level in reducer.get_surface_lod_count(0):
			var candidate := reducer.get_surface_lod_indices(0, level)
			if candidate.size() < indices.size() and candidate.size() >= maxi(24, roundi(original.size() * ratio * 0.65)):
				indices = candidate
		# Some importers split vertices during LOD generation. Never index a
		# differently ordered array when rebinding the original attributes.
		if reducer.get_surface_arrays(0)[Mesh.ARRAY_VERTEX] != arrays[Mesh.ARRAY_VERTEX]:
			indices = original
		arrays[Mesh.ARRAY_INDEX] = indices
		var compact := SurfaceTool.new()
		compact.create_from_arrays(arrays)
		compact.deindex()
		compact.index()
		compact.commit(output)
		before += original.size() / 3
		after += indices.size() / 3
	output.custom_aabb = mesh.get_aabb()
	var id := library.get_last_unused_item_id()
	library.create_item(id)
	library.set_item_name(id, key)
	library.set_item_mesh(id, output)
