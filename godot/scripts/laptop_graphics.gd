extends RefCounted

static var library: MeshLibrary
static var enabled := OS.has_feature("web") and bool(JavaScriptBridge.eval(
	"new URLSearchParams(location.search).get('graphics') === 'laptop'", true))

static func apply_model(model: Node, path: String) -> void:
	if not enabled:
		return
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		apply_part(part, path + "|" + str(model.get_path_to(part)))

static func apply_part(part: MeshInstance3D, key: String) -> void:
	if not enabled:
		return
	if library == null:
		library = load("res://assets/models/laptop_meshes.res")
	var id := library.find_item_by_name(key)
	if id < 0:
		return
	var material_list: Array[Material] = []
	for surface in part.mesh.get_surface_count():
		material_list.append(part.get_active_material(surface))
	part.mesh = library.get_item_mesh(id)
	for surface in material_list.size():
		part.set_surface_override_material(surface, material_list[surface])
