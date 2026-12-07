extends "res://scripts/build_arena.gd"

# Metres in map space. The squad map uses these same footprints.
const BOUNDS := Vector2(104, 68)
const HALL := Rect2(-27, -26, 34, 16)
const OFFICE := Rect2(14, -11, 13, 7)
const PLATFORM := Rect2(-23, 8, 20, 5)
const SIGNAL := Rect2(-3.1, -2.3, 6.2, 4.6)
const WAGONS := [Vector2(-17, 23), Vector2(17, 23), Vector2(1, 30)]
const FREIGHT := [
	[-31.0, -6.3, 6.1, 2.45, "freight_blue"], [30.0, 10.4, 6.1, 2.45, "oxide"],
	[-8.5, -5.4, 6.1, 2.45, "slate"], [18.0, 10.8, 6.1, 2.45, "ochre"],
	[34.5, -25.5, 9.2, 2.45, "slate"], [-37.0, 26.8, 6.1, 2.45, "oxide"]
]
const SHOP_LAMP := preload("res://assets/models/terminal/hanging_industrial_lamp.glb")
const WELDING_CART := preload("res://assets/models/terminal/portable_welding_cart.glb")
const ROAD_BARRIER := preload("res://assets/models/terminal/concrete_road_barrier_02.glb")
const DRUM := preload("res://assets/models/terminal/barrel_03.glb")
const GENERATOR := preload("res://assets/models/terminal/portable_generator.glb")
const TROLLEY := preload("res://assets/models/terminal/hand_truck.glb")

func _ready() -> void:
	_build_materials()
	_pbr("dock", "concrete", Color("aba697"), 0.35)
	_pbr("slab", "hangar_concrete_floor", Color("c1c4be"), 0.19)
	_pbr("soot", "factory_brick", Color("797669"), 0.57)
	_pbr("tread", "metal", Color("564e3f"), 0.75)
	var masonry := ShaderMaterial.new()
	masonry.shader = preload("res://scripts/terminal_brick_laptop.gdshader") if LaptopGraphics.enabled else preload("res://scripts/terminal_brick.gdshader")
	masonry.set_shader_parameter("masonry", preload("res://textures/factory_brick/color.jpg"))
	masonry.set_shader_parameter("mortar_normal", preload("res://textures/factory_brick/normal.jpg"))
	masonry.set_shader_parameter("roughness_map", preload("res://textures/factory_brick/rough.jpg"))
	masonry.set_shader_parameter("grime", preload("res://textures/worn_asphalt/rough.jpg"))
	_mat["brick"] = masonry
	_pbr("sheet", "factory_wall", Color("d1d2cb"), 0.42, 0.18)
	_pbr("rust", "rusty_corrugated_iron", Color("b5aaa1"), 0.36, 0.25)
	_pbr("freight_blue", "factory_wall", Color("749ca8"), 0.48, 0.23)
	_pbr("oxide", "rusty_corrugated_iron", Color("ddd3bc"), 0.46, 0.22)
	_pbr("ochre", "metal", Color("a78951"), 0.55, 0.22)
	_pbr("slate", "metal", Color("657480"), 0.55, 0.20)
	_pbr("crane", "metal", Color("c28849"), 0.4, 0.24)
	_pbr("iron", "metal", Color("4b504d"), 0.48, 0.4)
	_pbr("ballast", "gravel_stones", Color("a4a5a4"), 0.54)
	var glass := ShaderMaterial.new()
	glass.shader = preload("res://scripts/terminal_glass.gdshader")
	glass.set_shader_parameter("workshop", preload("res://textures/workshop/interior.jpg"))
	glass.set_shader_parameter("dirt", preload("res://textures/worn_asphalt/rough.jpg"))
	_mat["glass"] = glass
	for material in _mat.values():
		if material is StandardMaterial3D and material.albedo_texture:
			material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_flat("lamp", Color("ffe5b0"), 0.42, 0, 2)
	_flat("mark", Color("a28d58"), 0.93)
	var road := ShaderMaterial.new()
	road.shader = preload("res://scripts/terminal_asphalt_laptop.gdshader") if LaptopGraphics.enabled else preload("res://scripts/terminal_asphalt.gdshader")
	road.set_shader_parameter("grain", preload("res://textures/worn_asphalt/color.jpg"))
	road.set_shader_parameter("surface_normal", preload("res://textures/worn_asphalt/normal.jpg"))
	road.set_shader_parameter("roughness_map", preload("res://textures/worn_asphalt/rough.jpg"))
	_mat["road"] = road
	if LaptopGraphics.enabled:
		for key in _mat:
			var source = _mat[key]
			if key != "soot" and source is StandardMaterial3D and source.uv1_world_triplanar and source.albedo_texture:
				var finish := ShaderMaterial.new()
				finish.shader = preload("res://scripts/yard_laptop_surface.gdshader")
				finish.set_shader_parameter("photograph", source.albedo_texture)
				finish.set_shader_parameter("tint", source.albedo_color)
				finish.set_shader_parameter("tiles", source.uv1_scale.x)
				_mat[key] = finish
	_box(Vector3(430, 0.16, 400), Vector3(0, -0.26, 0), "ballast", 0, false)
	_box(Vector3(BOUNDS.x + 2, 0.4, BOUNDS.y + 2), Vector3(0, -0.2, 0), "road")
	_enclosure()
	_engine_hall()
	_signal_box()
	_dispatch_office()
	_loading_dock()
	_rail_siding()
	_water_tower(Vector3(25, 0, -28))
	for i in FREIGHT.size():
		var box: Array = FREIGHT[i]
		_container(Vector3(box[0], 0, box[1]), box[2], box[3], box[4], str(240510 + i * 9))
	_gantry()
	_quayside()
	_forklift(Vector3(-26.8, 0, 12.7))
	_yard_dressing()
	_terminal_edges()
	if OS.has_feature("web"):
		_batch_yard_geometry()
	else:
		_batch_static_boxes()
	_sun = DirectionalLight3D.new()
	add_child(_sun)
	_sun.look_at_from_position(Vector3(47, 25, 39), Vector3.ZERO, Vector3.UP)
	_sun.light_color = Color("ffdfb2")
	_sun.light_energy = 1.26
	_sun.shadow_enabled = true
	_sun.shadow_bias = 0.034
	_sun.shadow_normal_bias = 0.85
	var we := get_node("WorldEnvironment") as WorldEnvironment
	we.environment = we.environment.duplicate()
	var env := we.environment
	var panorama := PanoramaSkyMaterial.new()
	panorama.panorama = preload("res://assets/hdri/terminal_yard.hdr")
	panorama.energy_multiplier = 0.72
	env.sky = Sky.new()
	env.sky.sky_material = panorama
	env.sky_rotation = Vector3(deg_to_rad(7), deg_to_rad(76), 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("a4b2c0")
	env.ambient_light_energy = 0.69
	env.ambient_light_sky_contribution = 0.30
	env.adjustment_saturation = 0.82
	env.adjustment_contrast = 1.10
	env.fog_enabled = true
	env.fog_density = 0.0032
	env.fog_sky_affect = 0.05
	env.fog_light_color = Color("aab2b4")
	_setup_camera()
	_apply_preset()
	if LaptopGraphics.enabled:
		get_viewport().mesh_lod_threshold = 9
		print("GRAPHICS_PRESET: laptop / textured Strike Yard")
	# Two shadow ranges retain near detail and ground the far side of the expanded map.
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
		env.ssao_enabled = true
		env.ssao_radius = 0.85
		env.ssao_intensity = 1.5
		env.ssao_detail = 0.4
	if _sun.shadow_enabled and not OS.has_feature("web"):
		_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		_sun.directional_shadow_split_1 = 0.38
		_sun.directional_shadow_max_distance = 76
	set_physics_process(false)

# Bake fixed fittings, walls and rail equipment into one draw per material and zone.
# Collision bodies stay in their original locations.
func _batch_yard_geometry() -> void:
	var groups := {}
	var local := global_transform.affine_inverse()
	_static_boxes.clear()
	for item in find_children("*", "MeshInstance3D", true, false):
		var visual := item as MeshInstance3D
		var mesh := visual.mesh
		if mesh == null or visual.get_child_count() > 0:
			continue
		if not LaptopGraphics.enabled and (not mesh is PrimitiveMesh or mesh.get_surface_count() != 1):
			continue
		var pose := local * visual.global_transform
		var zone := Vector2i(floori(pose.origin.x / 36.0), floori(pose.origin.z / 36.0))
		if LaptopGraphics.enabled:
			zone = Vector2i(floori(pose.origin.x / 64.0), floori(pose.origin.z / 64.0))
		var transparent := false
		for i in mesh.get_surface_count():
			var mat := visual.get_active_material(i)
			if mat is BaseMaterial3D and mat.transparency not in [BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR]:
				transparent = true
		if transparent:
			continue
		for i in mesh.get_surface_count():
			var key := [visual.get_active_material(i), zone, visual.cast_shadow]
			if not groups.has(key):
				var surface := SurfaceTool.new()
				surface.begin(Mesh.PRIMITIVE_TRIANGLES)
				groups[key] = surface
			groups[key].append_from(mesh, i, pose)
		visual.free()
	for key in groups:
		var visual := MeshInstance3D.new()
		visual.mesh = groups[key].commit()
		visual.material_override = key[0]
		visual.cast_shadow = key[2]
		add_child(visual)

func _enclosure() -> void:
	for side in [-1, 1]:
		var z: float = side * BOUNDS.y * 0.5
		var x: float = side * BOUNDS.x * 0.5
		_box(Vector3(BOUNDS.x, 3.0, 0.48), Vector3(0, 1.5, z), "brick")
		_box(Vector3(0.52, 4.2, BOUNDS.y), Vector3(x, 2.1, 0), "brick")
		_box(Vector3(BOUNDS.x, 0.16, 0.65), Vector3(0, 3.06, z), "dock", 0, false)
		for pier in range(-50, 52, 6):
			_box(Vector3(0.62, 3.22, 0.7), Vector3(pier, 1.61, z), "brick", 0, false)
		for bay in [-19.0, 17.0]:
			_box(Vector3(6, 7.8, 22), Vector3(x + side * 2.9, 3.9, bay), "sheet", 0, false)
			for k in 5:
				var pos := Vector3(x - side * 0.29, 5.65, bay - 8 + 4 * k)
				_window(pos, -side * PI / 2, 3.35, 1.8)
		_box(Vector3(0.38, 4.3, 9), Vector3(x - side * 0.33, 2.15, 0), "rust")
		for dx in [-33, -15, 6, 35]:
			var tree := "CommonTree_2" if dx < 0 else "CommonTree_4"
			_nature(tree, Vector3(dx + side * 3, 0, z + side * (6 + absi(dx) % 7)), dx, 9.0 + absi(dx) % 5, false)

func _window(center: Vector3, yaw: float, width: float, height: float) -> void:
	_box(Vector3(width + 0.22, height + 0.24, 0.18), center, "iron", yaw, false)
	var front := center + _rotg(Vector3(0, 0, 0.11), yaw)
	_box(Vector3(width, height, 0.055), front, "glass", yaw, false)
	var panes := maxi(2, roundi(width / 0.75))
	for i in range(1, panes):
		var offset := Vector3(width * (float(i) / panes - 0.5), 0, 0.047)
		_box(Vector3(0.055, height, 0.045), front + _rotg(offset, yaw), "iron", yaw, false)
	_box(Vector3(width, 0.065, 0.065), front + _rotg(Vector3(0, 0, 0.045), yaw), "iron", yaw, false)
	_box(Vector3(width + 0.4, 0.14, 0.4), center + Vector3.DOWN * (height * 0.5 + 0.16), "dock", yaw, false)

func _engine_hall() -> void:
	var x0 := HALL.position.x
	var x1 := HALL.end.x
	var mid := HALL.get_center()
	var front := HALL.end.y
	var rear := HALL.position.y
	var span := HALL.size.y
	_box(Vector3(HALL.size.x, 0.035, span), Vector3(mid.x, 0.009, mid.y), "slab", 0, false)
	_box(Vector3(HALL.size.x, 7.5, 0.5), Vector3(mid.x, 3.75, rear), "brick")
	# Four clerestory bays. The second and fourth bays have full-width doorways.
	for i in 4:
		var x := x0 + 4.25 + 8.5 * i
		var door := i % 2 == 1
		if door:
			for end in [-1, 1]:
				_box(Vector3(1.15, 3.95, 0.5), Vector3(x + end * 3.675, 1.975, front), "brick")
		else:
			_box(Vector3(8.5, 3.95, 0.5), Vector3(x, 1.975, front), "brick")
			_window(Vector3(x, 2.0, front + 0.28), 0, 5.7, 1.6)
		_box(Vector3(8.5, 3.55, 0.5), Vector3(x, 5.725, front), "brick")
		_window(Vector3(x, 5.7, front + 0.28), 0, 6.2, 1.65)
		_window(Vector3(x, 4.9, rear + 0.29), 0, 6.1, 2.4)
		var left := x - 4.25
		var right := x + 4.25
		# Shallow pitched roof up to a glazed north-light face.
		var roof := _box(Vector3(8.78, 0.24, span + 0.85), Vector3(x, 8.6, mid.y), "rust", 0, false)
		roof.rotation.z = atan2(2.2, 8.5)
		_box(Vector3(0.18, 2.3, span), Vector3(right, 8.6, mid.y), "glass", 0, false)
		for z in range(-26, -9, 2):
			_box(Vector3(0.23, 2.28, 0.09), Vector3(right, 8.6, z), "iron", 0, false)
		for z in [front, rear]:
			_beam(Vector3(left, 7.5, z), Vector3(right, 9.7, z), 0.18, "iron")
			_box(Vector3(0.6, 7.65, 0.79), Vector3(left, 3.825, z), "brick", 0, false)
			# The gable end of the sawtooth is solid masonry.
			_flat_poly([Vector3(left, 7.49, z), Vector3(right, 7.49, z), Vector3(right, 9.68, z)], "soot")
		_beam(Vector3(right, 6.75, rear), Vector3(right, 6.75, front), 0.23, "iron")
		for k in 4:
			var z := rear + k * 4
			_beam(Vector3(right, 6.8, z), Vector3(right, 8.5, z + 2), 0.1, "iron")
			_beam(Vector3(right, 8.5, z + 2), Vector3(right, 6.8, z + 4), 0.1, "iron")
		_prop(SHOP_LAMP, Vector3(x, 6.76, mid.y), 0)
		var bulb := OmniLight3D.new()
		bulb.position = Vector3(x, 5.23, mid.y)
		bulb.light_color = Color("ffd5a1")
		bulb.light_energy = 0.95
		bulb.omni_range = 7.5
		bulb.distance_fade_enabled = LaptopGraphics.enabled
		bulb.distance_fade_begin = 14.0
		bulb.distance_fade_length = 4.0
		add_child(bulb)
	for x in [x0, x1]:
		for offset in [-5.6, 5.6]:
			_box(Vector3(0.5, 7.45, 4.8), Vector3(x, 3.725, mid.y + offset), "brick")
		_box(Vector3(0.5, 2.45, 6.4), Vector3(x, 6.225, mid.y), "brick")
		var side := -1.0 if x == x0 else 1.0
		_box(Vector3(0.16, 1.16, 6.2), Vector3(x + side * 0.34, 6.12, mid.y), "iron", 0, false)
		_sign("ENGINE HALL", Vector3(x + side * 0.45, 6.12, mid.y), side * PI / 2, 0.60)
	for x in [-23.0, -9.0, 2.0]:
		_box(Vector3(3.9, 0.85, 1.55), Vector3(x, 0.425, -23.7), "sheet")
		_prop(GENERATOR, Vector3(x + 0.8, 0.85, -23.7), 0.1)
		_prop(DRUM, Vector3(x - 2.7, 0, -23.5), x)
	_prop(TROLLEY, Vector3(-23.0, 0, -11.2), PI)
	_prop(WELDING_CART, Vector3(-18.5, 0.03, -22.1), -0.56)
	_prop(WELDING_CART, Vector3(-1.6, 0.03, -12.4), 2.25)
	_workshop_details()

func _signal_box() -> void:
	var size := SIGNAL.size
	var center := SIGNAL.get_center()
	_box(Vector3(size.x, 3.6, size.y), Vector3(center.x, 1.8, center.y), "brick")
	_box(Vector3(6.7, 0.3, 5.1), Vector3(0, 3.55, 0), "dock", 0, false)
	_box(Vector3(6.2, 2.6, 4.6), Vector3(0, 4.95, 0), "sheet", 0, false)
	for side in [-1, 1]:
		_window(Vector3(side * 3.14, 5.15, 0), side * PI / 2, 3.75, 1.5)
		_window(Vector3(0, 5.15, side * 2.34), 0 if side == 1 else PI, 5.4, 1.5)
		var roof := _box(Vector3(7.2, 0.19, 2.96), Vector3(0, 6.62, side * 1.38), "rust", 0, false)
		roof.rotation.x = side * 0.28
		_box(Vector3(0.18, 1.1, 2.15), Vector3(side * 3.14, 2, 0), "iron", 0, false)
		_sign("BOX  04", Vector3(side * 3.25, 2.0, 0), side * PI / 2, 0.42)

func _dispatch_office() -> void:
	var mid := OFFICE.get_center()
	_box(Vector3(OFFICE.size.x, 4.6, OFFICE.size.y), Vector3(mid.x, 2.3, mid.y), "brick")
	_box(Vector3(13.6, 0.35, 7.65), Vector3(mid.x, 4.65, mid.y), "dock", 0, false)
	for x in [16.5, 21.0]:
		_window(Vector3(x, 2.35, OFFICE.end.y + 0.25), 0, 2.8, 1.8)
	_box(Vector3(1.6, 2.65, 0.15), Vector3(25.05, 1.33, OFFICE.end.y + 0.25), "sheet", 0, false)
	_box(Vector3(3.1, 0.17, 1.9), Vector3(25.05, 3, OFFICE.end.y + 0.84), "iron", 0, false)
	_sign("DISPATCH", Vector3(mid.x, 3.96, OFFICE.end.y + 0.22), 0, 0.49)
	for x in [17.0, 23.0]:
		_box(Vector3(2.0, 1, 1.5), Vector3(x, 5.28, mid.y), "slate", 0, false)

func _loading_dock() -> void:
	var mid := PLATFORM.get_center()
	var top := 1.30
	_box(Vector3(PLATFORM.size.x, top, PLATFORM.size.y), Vector3(mid.x, top / 2, mid.y), "slab")
	for side in [-1, 1]:
		var length := 5.2
		var x: float = mid.x + side * (PLATFORM.size.x + length) * 0.5
		var slope: float = -side * atan2(top, length)
		var ramp := _box(Vector3(Vector2(length, top).length(), 0.2, PLATFORM.size.y), Vector3(x, top / 2 - 0.10, mid.y), "slab")
		ramp.rotation.z = slope
	for x in [-21, -13, -5]:
		_box(Vector3(0.22, 4.3, 0.22), Vector3(x, 3.45, 12.4), "iron")
		_beam(Vector3(x, 4.2, 12.4), Vector3(x, 5.4, 9.5), 0.12, "iron")
	_box(Vector3(20.5, 0.18, 5.8), Vector3(mid.x, 5.62, mid.y), "rust", 0, false)
	_box(Vector3(20.5, 0.33, 0.16), Vector3(mid.x, 5.55, 7.64), "iron", 0, false)
	_prop(GENERATOR, Vector3(-9.2, top, 11.7), 0.4)
	_prop(DRUM, Vector3(-17.1, top, 11.3), -0.3)
	_prop(DRUM, Vector3(-17.8, top, 11.7), 1.3)

func _container(base: Vector3, length: float, width: float, paint: String, serial: String, solid := true) -> void:
	var h := 2.65
	_box(Vector3(length, h, width), base + Vector3.UP * h * 0.5, paint, 0, solid)
	for edge in [-1, 1]:
		var z: float = edge * width * 0.5
		for y in [0.1, h - 0.1]:
			_box(Vector3(length + 0.06, 0.14, 0.07), base + Vector3(0, y, z), paint, 0, false)
		var ribs := ceili(length / 0.36)
		for j in ribs:
			var x := -length * 0.5 + (j + 0.5) * length / ribs
			_box(Vector3(0.075, h - 0.27, 0.055), base + Vector3(x, h * 0.5, z), paint, 0, false)
		var end: float = edge * length * 0.5
		# Door frame, hinges, vertical locking bars and latch handles.
		for y in [0.12, 2.5]:
			_box(Vector3(0.09, 0.12, width), base + Vector3(end, y, 0), paint, 0, false)
		for k in [-1, 1]:
			for y in [0.42, 1.27, 2.18]:
				_box(Vector3(0.1, 0.07, 0.32), base + Vector3(end + 0.052 * edge, y, k * width * 0.42), "steel", 0, false)
			_box(Vector3(0.09, 0.06, 0.41), base + Vector3(end + 0.06 * edge, 0.88, k * width * 0.19), "steel", 0, false)
		for k in [-1, 1]:
			_box(Vector3(0.09, h - 0.16, 0.065), base + Vector3(end + 0.05 * edge, h * 0.5, k * width * 0.24), "steel", 0, false)
		if not serial.is_empty():
			_sign("NORTHLINE", base + Vector3(-edge * length * 0.14, 1.88, z + edge * 0.05), 0 if edge > 0 else PI, 0.31)
			_sign("NCLU  " + serial + "\n22G1", base + Vector3(end + 0.062 * edge, 1.83, 0), edge * PI / 2, 0.17)
	for x in [-1, 1]:
		for z in [-1, 1]:
			_box(Vector3(0.14, h, 0.14), base + Vector3(x * length * 0.5, h * 0.5, z * width * 0.5), paint, 0, false)

func _gantry() -> void:
	var center := Vector3(8.4, 0, 0)
	for x in [-4.8, 4.8]:
		for z in [-5.9, 5.9]:
			_box(Vector3(0.46, 7.15, 0.48), center + Vector3(x, 3.575, z), "crane")
			_box(Vector3(0.72, 0.88, 0.74), center + Vector3(x, 0.44, z), "iron")
		for y in [6.4, 7.1]:
			_box(Vector3(0.3, 0.25, 12.8), center + Vector3(x, y, 0), "crane", 0, false)
		for i in 8:
			var z := -6.0 + i * 1.5
			_beam(center + Vector3(x, 6.42 if i % 2 == 0 else 7.1, z), center + Vector3(x, 7.1 if i % 2 == 0 else 6.42, z + 1.5), 0.14, "crane")
	for z in [-5.9, 0.0, 5.9]:
		_box(Vector3(10.2, 0.55, 0.47), center + Vector3(0, 7.16, z), "crane", 0, false)
	_box(Vector3(2.75, 1.15, 1.35), center + Vector3(-3.7, 6.43, 0), "iron", 0, false)
	_box(Vector3(2.42, 0.58, 1.39), center + Vector3(-3.7, 6.58, 0), "glass", 0, false)
	for x in [-2.3, 2.3]:
		_cyl(0.034, 3.1, center + Vector3(x, 5.49, 0), "iron", false, 8)
	_box(Vector3(5.3, 0.25, 1.1), center + Vector3(0, 3.9, 0), "crane", 0, false)
	for side in [-1, 1]:
		_box(Vector3(0.12, 0.95, 3.4), center + Vector3(side * 4.9, 6.73, 3), "iron", 0, false)
		_sign("GANTRY   04", center + Vector3(side * 4.98, 6.75, 3), side * PI / 2, 0.33)
		for x in [-15, 15]:
			_box(Vector3(0.18, 6, 0.18), Vector3(x, 3, side * 15.8), "iron", 0, false)
			_box(Vector3(1.3, 0.15, 0.45), Vector3(x, 6.03, side * 15.8), "lamp", 0, false)

func _quayside() -> void:
	# Tank farm and service pipes beyond the playable walls.
	for side in [-1, 1]:
		for k in 3:
			var x: float = side * (57.0 + k * 5.5)
			var z: float = -side * (8.0 + k * 1.5)
			var h: float = 8.0 + k * 1.45
			_cyl(2.2, h, Vector3(x, h / 2, z), "slate", false, 24)
			for y in [1.0, h * 0.5, h - 0.3, h + 0.1]:
				_cyl(2.25, 0.13, Vector3(x, y, z), "steel", false, 24)
			_cyl(0.22, h + 1.1, Vector3(x + 1.95, (h + 1.1) * 0.5, z + 0.9), "oxide", false, 10)
		# The boom and cables form a readable silhouette from inside the yard.
		var base := Vector3(side * 51.0, 0, side * 42.0)
		for dx in [-1.5, 1.5]:
			for dz in [-1.5, 1.5]:
				_beam(base + Vector3(dx, 0, dz), base + Vector3(dx * 0.4, 15, dz * 0.4), 0.42, "iron")
		for level in 5:
			var y := level * 3.0
			_beam(base + Vector3(-1.1, y, 0), base + Vector3(1.1, y + 3, 0), 0.14, "crane")
			_beam(base + Vector3(1.1, y, 0), base + Vector3(-1.1, y + 3, 0), 0.14, "crane")
		var pivot := base + Vector3(0, 14.0, 0)
		var tip := pivot + Vector3(-side * 17.0, 4.3, -side * 2.0)
		_beam(pivot, tip, 0.38, "crane")
		_beam(pivot + Vector3.UP * 3, tip, 0.17, "iron")
		_beam(pivot + Vector3.UP * 3, pivot + Vector3(side * 4, 0, 0), 0.18, "iron")
		_box(Vector3(3.4, 1.7, 2.4), pivot + Vector3(side * 1.7, 0, 0), "ochre", 0, false)
		_box(Vector3(1.15, 0.75, 2.48), pivot + Vector3(side * 0.85, 0.22, 0), "glass", 0, false)
		_cyl(0.055, 5.2, tip - Vector3.UP * 2.6, "iron", false, 8)

func _forklift(p: Vector3) -> void:
	_box(Vector3(2.2, 1.25, 1.25), p + Vector3(0, 0.64, 0), "crane")
	_box(Vector3(0.92, 0.72, 1.27), p + Vector3(-0.66, 1.32, 0), "ochre", 0, false)
	_box(Vector3(0.52, 0.22, 0.77), p + Vector3(0.16, 1.42, 0), "iron", 0, false)
	for x in [-0.81, 0.81]:
		for z in [-0.67, 0.67]:
			var tire := _cyl(0.37, 0.19, p + Vector3(x, 0.37, z), "iron", false, 16)
			tire.rotation.x = PI / 2
			var hub := _cyl(0.2, 0.20, p + Vector3(x, 0.37, z), "steel", false, 12)
			hub.rotation.x = PI / 2
	for x in [-0.75, 0.65]:
		for z in [-0.55, 0.55]:
			_box(Vector3(0.09, 1.22, 0.09), p + Vector3(x, 1.82, z), "iron", 0, false)
	_box(Vector3(1.7, 0.13, 1.48), p + Vector3(0, 2.48, 0), "ochre", 0, false)
	for z in [-0.43, 0.43]:
		_box(Vector3(0.16, 2.65, 0.15), p + Vector3(1.18, 1.33, z), "iron")
		_box(Vector3(1.06, 0.13, 0.15), p + Vector3(1.72, 0.13, z), "iron")

func _sign(text: String, at: Vector3, yaw: float, height: float) -> void:
	var label := Label3D.new()
	label.text = text
	label.font_size = 64
	label.pixel_size = height / 64.0
	label.outline_size = 0
	label.modulate = Color("e2e2cc")
	label.position = at
	label.rotation.y = yaw
	add_child(label)

func _prop(scene: PackedScene, at: Vector3, yaw: float) -> void:
	var prop := scene.instantiate() as Node3D
	LaptopGraphics.apply_model(prop, scene.resource_path)
	prop.position = at
	prop.rotation.y = yaw
	add_child(prop)
	if scene == DRUM:
		_collider_cyl(0.31, 0.92, at + Vector3.UP * 0.46)
	elif scene == ROAD_BARRIER:
		_collider_box(Vector3(1.55, 1.10, 0.45), at + Vector3.UP * 0.55, yaw)
	elif scene == GENERATOR:
		_collider_box(Vector3(0.82, 0.58, 0.55), at + Vector3.UP * 0.29, yaw)
	elif scene == WELDING_CART:
		_collider_box(Vector3(0.79, 1.5, 0.62), at + Vector3.UP * 0.75, yaw)
	elif scene == TROLLEY:
		_collider_box(Vector3(0.58, 1.34, 0.32), at + Vector3.UP * 0.67, yaw)

func _rail_siding() -> void:
	for z in [23.0, 30.0]:
		_box(Vector3(104, 0.03, 3.2), Vector3(0, 0.009, z), "ballast", 0, false)
		for j in range(-75, 76):
			_box(Vector3(0.24, 0.08, 2.35), Vector3(j * 0.68, 0.043, z), "wood", 0, false)
		for edge in [-0.73, 0.73]:
			_box(Vector3(104, 0.13, 0.08), Vector3(0, 0.13, z + edge), "iron", 0, false)
			_box(Vector3(104, 0.04, 0.11), Vector3(0, 0.208, z + edge), "slate", 0, false)
	for i in WAGONS.size():
		var p: Vector2 = WAGONS[i]
		_railcar(Vector3(p.x, 0, p.y), i == 1)
	for x in [-32, 30]:
		_box(Vector3(0.14, 4.9, 0.14), Vector3(x, 2.45, 20.8), "iron")
		_box(Vector3(0.48, 1.35, 0.43), Vector3(x, 4.7, 20.8), "iron", 0, false)
		_box(Vector3(0.14, 0.22, 0.22), Vector3(x - 0.26, 5, 20.8), "orange", 0, false)
		_box(Vector3(0.14, 0.22, 0.22), Vector3(x + 0.26, 5, 20.8), "orange", 0, false)

func _railcar(p: Vector3, tanker: bool) -> void:
	var length := 13.8
	_box(Vector3(length, 0.48, 2.65), p + Vector3.UP * 1.12, "iron")
	for x in [-4.6, 4.6]:
		_box(Vector3(2.4, 0.66, 1.75), p + Vector3(x, 0.69, 0), "iron")
		for dx in [-0.75, 0.75]:
			for side in [-1, 1]:
				var wheel := _cyl(0.43, 0.18, p + Vector3(x + dx, 0.64, side * 0.78), "iron", false, 12)
				wheel.rotation.x = PI / 2
				_box(Vector3(0.47, 0.33, 0.17), p + Vector3(x + dx, 0.7, side * 0.96), "slate", 0, false)
	if tanker:
		var tank := _cyl(1.42, 10.55, p + Vector3.UP * 2.83, "slate", true, 32)
		tank.rotation.z = PI / 2
		for side in [-1, 1]:
			var cap := _sphere(1.42, p + Vector3(side * 5.25, 2.83, 0), "slate")
			cap.scale.x = 0.62
			_box(Vector3(11.2, 0.12, 0.33), p + Vector3(0, 1.68, side * 1.39), "iron", 0, false)
		_cyl(0.49, 0.34, p + Vector3.UP * 4.29, "iron", false)
		_box(Vector3(3.8, 0.13, 0.82), p + Vector3.UP * 4.37, "iron", 0, false)
		for x in [-4.75, -1.6, 1.6, 4.75]:
			var hoop := _cyl(1.44, 0.09, p + Vector3(x, 2.83, 0), "iron", false, 32)
			hoop.rotation.z = PI / 2
	else:
		_box(Vector3(12.9, 2.8, 2.9), p + Vector3.UP * 2.76, "rust")
		_box(Vector3(13.4, 0.22, 3.13), p + Vector3.UP * 4.22, "iron", 0, false)
		for side in [-1, 1]:
			var z: float = side * 1.49
			_box(Vector3(3.12, 2.58, 0.12), p + Vector3(0, 2.7, z), "sheet", 0, false)
			for x in [-6.3, -4.8, -3.3, -1.63, 1.63, 3.3, 4.8, 6.3]:
				_box(Vector3(0.1, 2.78, 0.11), p + Vector3(x, 2.76, z + side * 0.05), "iron", 0, false)
			_sign("N R    6124", p + Vector3(4.2 * side, 2.15, z + side * 0.12), 0 if side > 0 else PI, 0.28)
	for x in [-6.76, 6.76]:
		_box(Vector3(0.68, 0.25, 0.36), p + Vector3(x, 1.01, 0), "iron", 0, false)
		for z in [-0.32, 0.32]:
			_box(Vector3(0.08, 2.84, 0.07), p + Vector3(x, 2.73, z), "iron", 0, false)
		for h in range(8):
			_box(Vector3(0.09, 0.055, 0.69), p + Vector3(x, 1.54 + h * 0.32, 0), "iron", 0, false)

func _water_tower(base: Vector3) -> void:
	# Riveted gravity tank with an open trestle that players can walk under.
	var h := 10.2
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			var foot := base + Vector3(sx * 3.25, 0, sz * 3.25)
			var joint := base + Vector3(sx * 2.08, h, sz * 2.08)
			_box(Vector3(1.08, 0.75, 1.08), foot + Vector3.UP * 0.375, "dock")
			var leg := _box(Vector3(0.36, foot.distance_to(joint), 0.36), (joint + foot) / 2, "iron")
			leg.quaternion = Quaternion(Vector3.UP, (joint - foot).normalized())
			_beam(foot + Vector3.UP, base + Vector3(-sx * 2.65, 5.4, sz * 2.65), 0.13, "iron")
			_beam(base + Vector3(-sx * 2.65, 5.4, sz * 2.65), joint, 0.13, "iron")
			_beam(foot + Vector3.UP, base + Vector3(sx * 2.65, 5.4, -sz * 2.65), 0.13, "iron")
	_cyl(3.9, 0.36, base + Vector3.UP * h, "iron", false, 40)
	_cyl(3.65, 4.9, base + Vector3.UP * 12.72, "sheet", false, 48)
	for y in [10.38, 11.78, 13.29, 15.12]:
		_cyl(3.68, 0.085, base + Vector3.UP * y, "iron", false, 48)
	var roof := _cyl(3.98, 1.55, base + Vector3.UP * 15.92, "rust", false, 48) as MeshInstance3D
	(roof.mesh as CylinderMesh).top_radius = 0.26
	_cyl(0.28, 0.46, base + Vector3.UP * 16.84, "iron", false, 16)
	_cyl(0.21, h, base + Vector3.UP * h / 2, "oxide", false)
	for x in [-0.32, 0.32]:
		_box(Vector3(0.08, 13.3, 0.08), base + Vector3(x, 8.55, 3.86), "iron", 0, false)
	for k in 33:
		_box(Vector3(0.7, 0.06, 0.08), base + Vector3(0, 2.2 + k * 0.39, 3.86), "iron", 0, false)

func _yard_dressing() -> void:
	for side in [-1, 1]:
		for x in range(-47, 48, 6):
			_box(Vector3(2.4, 0.01, 0.10), Vector3(x, 0.012, side * 3.7), "mark", 0, false)
		for x in [-38.0, -26.5, 13.0, 32.0]:
			var z: float = side * (7.2 if x < 0 else 12.8)
			_prop(ROAD_BARRIER, Vector3(x, 0, z), 0.10 * side)
		for x in [-45, 35]:
			_prop(DRUM, Vector3(x, 0, side * 9), 0.3 * side)
			_prop(DRUM, Vector3(x + 0.65, 0, side * 9.4), 1.15 * side)
		for x in [-41.0, 38.0]:
			_box(Vector3(1.5, 0.018, 0.6), Vector3(x, 0.011, side * 2.65), "iron", 0, false)
			for k in 11:
				_box(Vector3(0.05, 0.012, 0.52), Vector3(x - 0.63 + k * 0.128, 0.024, side * 2.65), "slate", 0, false)
	for x in [-36, -4, 33]:
		var base := Vector3(x, 0, -31.6)
		_cyl(0.15, 9.4, base + Vector3.UP * 4.7, "wood", true, 10)
		_box(Vector3(0.21, 0.2, 2.6), base + Vector3.UP * 8.7, "iron", 0, false)
		for z in [-0.95, 0.95]:
			_cyl(0.12, 0.32, base + Vector3(0, 8.95, z), "dock", false, 8)
	for segment in [Vector2(-36, -4), Vector2(-4, 33)]:
		for z in [-32.55, -30.65]:
			for k in 6:
				var a := k / 6.0
				var b := (k + 1) / 6.0
				_beam(Vector3(lerpf(segment.x, segment.y, a), 9.1 - 4 * a * (1 - a), z), Vector3(lerpf(segment.x, segment.y, b), 9.1 - 4 * b * (1 - b), z), 0.036, "iron")
	# Two tapering stacks read above the perimeter from both approaches.
	for i in 2:
		var at := Vector3(-24 + i * 9, 0, -40 - i * 3)
		var height := 17.0 + i * 5
		var stack := _cyl(1.32, height, at + Vector3.UP * height / 2, "brick", false, 32) as MeshInstance3D
		(stack.mesh as CylinderMesh).top_radius = 0.87
		_cyl(0.99, 0.32, at + Vector3.UP * height, "iron", false, 32)
	_box(Vector3(33, 7.2, 8), Vector3(-14, 3.6, -39), "sheet", 0, false)

func _workshop_details() -> void:
	# A service trench with a flush steel cover leaves the hall clear for movement.
	for x in range(-25, 6, 2):
		_box(Vector3(1.94, 0.035, 1.38), Vector3(x, 0.038, -19.9), "tread", 0, false)
		for edge in [-1, 1]:
			_box(Vector3(1.92, 0.014, 0.045), Vector3(x, 0.058, -19.9 + edge * 0.62), "mark", 0, false)
	# The exhaust manifold ties each work bay into the flue behind the hall.
	for y in [2.95, 3.45]:
		var main := _cyl(0.14, 31.2, Vector3(-10, y, -25.38), "oxide", false, 12)
		main.rotation.z = PI / 2
	for x in [-23, -15, -7, 1]:
		_cyl(0.12, 4.1, Vector3(x, 2.1, -25.23), "iron", false, 12)
		_box(Vector3(0.55, 0.67, 0.22), Vector3(x, 1.55, -25.1), "slate", 0, false)
	# Weathered plinth, rainwater downpipes and ductwork on the street facade.
	for x in [-22.75, -5.75]:
		_box(Vector3(8.45, 0.49, 0.23), Vector3(x, 0.245, -9.69), "soot", 0, false)
		_box(Vector3(2.6, 0.66, 0.18), Vector3(x, 3.6, -9.65), "sheet", 0, false)
		for k in 12:
			_box(Vector3(0.11, 0.57, 0.09), Vector3(x - 1.18 + k * 0.215, 3.6, -9.52), "iron", 0, false)
	for x in [-26.7, -10.05, 6.8]:
		_cyl(0.105, 7.1, Vector3(x, 3.58, -9.48), "iron", false, 12)
		for y in [0.65, 2.4, 5.1]:
			_cyl(0.13, 0.10, Vector3(x, y, -9.48), "oxide", false, 10)
	_box(Vector3(11.8, 1.02, 0.24), Vector3(-11.8, 7.43, -9.65), "soot", 0, false)
	_sign("NORTHLINE   /   ENGINE WORKS", Vector3(-11.8, 7.46, -9.5), 0, 0.60)
	_prop(ROAD_BARRIER, Vector3(-24.8, 0, -8.7), -0.05)
	_prop(WELDING_CART, Vector3(-23.3, 0, -8.75), 0.45)

func _terminal_edges() -> void:
	# Keep a continuous shoreline silhouette beyond the train shed and rail sidings.
	var terrain := SurfaceTool.new()
	terrain.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4192
	var perimeter := PackedVector3Array()
	for i in 64:
		var angle := TAU * i / 64.0
		var radius := rng.randf_range(125, 156)
		perimeter.append(Vector3(cos(angle) * radius, rng.randf_range(2.0, 5.5) + 2.8 * sin(angle * 3), sin(angle) * radius))
	for i in perimeter.size():
		var a := perimeter[i]
		var b := perimeter[(i + 1) % perimeter.size()]
		var near_a := Vector3(a.x * 0.68, -1, a.z * 0.68)
		var near_b := Vector3(b.x * 0.68, -1, b.z * 0.68)
		for point in [near_a, a, b, near_a, b, near_b]:
			terrain.add_vertex(point)
	terrain.generate_normals()
	var ridge := MeshInstance3D.new()
	ridge.mesh = terrain.commit()
	var hills := StandardMaterial3D.new()
	hills.albedo_color = Color("515e56")
	hills.roughness = 1
	hills.cull_mode = BaseMaterial3D.CULL_DISABLED
	ridge.material_override = hills
	ridge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ridge)
	for i in 12:
		var x := -52 + i * 9.0
		var z := -42.0 - (i % 4) * 3
		_nature("CommonTree_3" if i % 2 else "CommonTree_5", Vector3(x, 0, z), x, 10 + i % 4, false)
	# Pallets and cable reels around the platforms leave all three lane centers clear.
	for spot in [Vector3(-29, 0, -7), Vector3(-19, 0, 13.9), Vector3(9, 0, 12), Vector3(28.5, 0, -5)]:
		for i in 3:
			_box(Vector3(1.42, 0.09, 0.16), spot + Vector3(0, 0.11, -0.46 + i * 0.46), "wood", 0, false)
		for i in 6:
			_box(Vector3(0.20, 0.10, 1.12), spot + Vector3(-0.59 + i * 0.235, 0.195, 0), "wood", 0, false)
		var spool := _cyl(0.44, 0.64, spot + Vector3.UP * 0.63, "tread", false, 16)
		spool.rotation.x = PI / 2
		for side in [-1, 1]:
			var rim := _cyl(0.57, 0.075, spot + Vector3(0, 0.77, side * 0.35), "wood", false, 16)
			rim.rotation.x = PI / 2
		_collider_box(Vector3(1.2, 1.28, 0.76), spot + Vector3.UP * 0.64)
	# Small vegetation collects where asphalt meets a wall or a siding.
	for p in [Vector3(-26,0,-9.3), Vector3(-22,0,-9.55), Vector3(5,0,-9.5), Vector3(13.6,0,-5), Vector3(27.7,0,-10), Vector3(28.6,0,-27), Vector3(-32,0,24.5), Vector3(-17,0,13.6), Vector3(12,0,31.7)]:
		for i in 3:
			_nature("Grass_Wispy_Tall", p + Vector3(0.32 * i, 0, 0.07 * (i % 2)), float(i) * 1.4, 0.55 + i * 0.1, false)
