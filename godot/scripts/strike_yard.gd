extends "res://scripts/build_arena.gd"

# Position on the floor, length along X, width along Z, finish. Also used by
# the tactical display so its cover matches the actual collision layout.
const FREIGHT := [
	[-11.0, -7.6, 7.0, 2.5, "freight_blue"], [10.5, 7.6, 7.0, 2.5, "oxide"],
	[-8.0, 5.9, 5.6, 2.4, "ochre"], [8.0, -6.5, 5.6, 2.4, "slate"],
	[0.0, 0.0, 6.8, 3.1, "oxide"], [2.0, 13.7, 6.6, 2.5, "slate"],
	[-1.0, -14.0, 7.0, 2.4, "ochre"]
]

func _ready() -> void:
	_build_materials()
	_pbr("dock", "concrete", Color("9ba8ab"), 0.28)
	_pbr("freight_blue", "metal", Color("315c67"), 0.7, 0.35)
	_pbr("oxide", "metal", Color("ad543a"), 0.7, 0.32)
	_pbr("ochre", "metal", Color("b69a54"), 0.7, 0.3)
	_pbr("slate", "metal", Color("586571"), 0.7, 0.32)
	_flat("crane", Color("c4813b"), 0.72, 0.2)
	_flat("iron", Color("28343a"), 0.72, 0.3)
	_flat("glass", Color("75a8ae"), 0.25, 0.15, 0.35)
	_flat("lamp", Color("ffdf9e"), 0.4, 0.0, 2.0)
	_box(Vector3(320, 0.2, 320), Vector3(0, -0.41, 0), "dock", 0, false)
	_box(Vector3(55, 0.36, 37), Vector3(0, -0.18, 0), "dock")
	for x in [-23.5, 23.5]:
		_warehouse(x, true)
	for z in [-16.6, 16.6]:
		_box(Vector3(47, 3.8, 0.42), Vector3(0, 1.9, z), "dock")
		_box(Vector3(47, 0.13, 0.65), Vector3(0, 3.84, z), "iron", 0, false)
		for x in range(-22, 23, 4):
			_box(Vector3(0.22, 4.1, 0.65), Vector3(x, 2.05, z), "iron", 0, false)
	for i in FREIGHT.size():
		var item: Array = FREIGHT[i]
		_container(Vector3(item[0], 0, item[1]), item[2], item[3], item[4], "%02d" % (20 + i))
	for side in [-1, 1]:
		# Perimeter silhouettes and raised freight beyond the collision boundary.
		for stack in 4:
			var x: float = -17.0 + stack * 10.0
			var z: float = side * (20.0 + (stack % 2) * 2.0)
			var paint := "freight_blue" if stack % 2 == 0 else "oxide"
			_container(Vector3(x, 0, z), 8.0, 2.55, paint, "", false)
			if stack % 2 == 0:
				_container(Vector3(x, 2.65, z), 8.0, 2.55, "slate", "", false)
		# Low cover breaks up the long outer lanes without sealing either exit.
		for mark in [-1, 1]:
			_barrier(Vector3(side * 9.0, 0, mark * 13.3), 2.7, 0.72, 1.16, 0, "")
		_supply_crate(Vector3(side * 5.1, 0, side * 2.35), "dark", 0.18, 0.96)
		_barrel_cluster(Vector3(side * 19.7, 0, side * 10.9))
		for z in [-11.0, 11.0]:
			for x in range(-21, 22, 3):
				_box(Vector3(1.5, 0.01, 0.09), Vector3(x, 0.009, z + side * 1.4), "paint", 0, false)
	_gantry()
	_quayside()
	_forklift(Vector3(-13.5, 0, 13.7))
	_sign("NORTH  /  RAIL", Vector3(0, 3.05, -16.32), 0, 0.42)
	_sign("PUMP HOUSE", Vector3(7, 3.05, 16.32), PI, 0.42)
	_sign("DISPATCH   01", Vector3(-11, 1.05, -6.28), 0, 0.28)
	_sign("RECEIVING   02", Vector3(10.5, 1.05, 6.28), PI, 0.28)
	for x in [-17, 17]:
		for z in [-8, 8]:
			_box(Vector3(2.4, 0.012, 0.38), Vector3(x, 0.009, z), "iron", 0, false)
			for k in 13:
				_box(Vector3(0.055, 0.014, 0.34), Vector3(x - 1.12 + k * 0.18, 0.016, z), "steel", 0, false)
	for x in [-13.3, 13.3]:
		for z in [-4.0, 4.0]:
			_box(Vector3(0.1, 0.012, 2.4), Vector3(x, 0.01, z), "ochre", 0, false)
			_box(Vector3(1.7, 0.012, 0.1), Vector3(x - signf(x) * 0.81, 0.01, z + signf(z) * 1.15), "ochre", 0, false)
	_warehouse(-27, false)
	_warehouse(27, false)
	_batch_static_boxes()
	_build_lighting()
	_sun.rotation_degrees = Vector3(-32, -42, 0)
	_sun.light_color = Color("ffd7a1")
	_sun.light_energy = 1.15
	var we := get_node("WorldEnvironment") as WorldEnvironment
	we.environment = we.environment.duplicate()
	we.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	we.environment.ambient_light_color = Color("afc2cf")
	we.environment.ambient_light_energy = 0.64
	we.environment.adjustment_saturation = 0.9
	we.environment.fog_enabled = true
	we.environment.fog_density = 0.003
	we.environment.fog_sky_affect = 0.04
	we.environment.fog_light_color = Color("a6baca")
	_setup_camera()
	_apply_preset()
	set_physics_process(false)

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
			_sign("FREIGHT   /   " + serial, base + Vector3(-edge * length * 0.14, 1.88, z + edge * 0.05), 0 if edge > 0 else PI, 0.31)
			_sign("SY  /  " + serial, base + Vector3(end + 0.062 * edge, 1.85, 0), edge * PI / 2, 0.29)
	for x in [-1, 1]:
		for z in [-1, 1]:
			_box(Vector3(0.14, h, 0.14), base + Vector3(x * length * 0.5, h * 0.5, z * width * 0.5), paint, 0, false)

func _warehouse(x: float, boundary: bool) -> void:
	var side := signf(x)
	var height := 5.2 if boundary else 8.0
	var width := 1.0 if boundary else 4.0
	_box(Vector3(width, height, 32), Vector3(x, height * 0.5, 0), "slate", 0, boundary)
	if not boundary:
		for z in range(-15, 16, 3):
			_box(Vector3(4.5, 0.24, 2.8), Vector3(x, height + 0.45, z), "iron", 0, false)
		return
	var face := x - side * 0.55
	for z in range(-14, 15, 4):
		_box(Vector3(0.15, 1.0, 3.35), Vector3(face, 4.33, z), "glass", 0, false)
		_box(Vector3(0.22, 5.4, 0.18), Vector3(face, 2.7, z + 1.8), "iron", 0, false)
	for i in range(14):
		_box(Vector3(0.12, 0.07, 6.0), Vector3(face, 0.18 + i * 0.21, 0), "iron", 0, false)
	_sign("DISPATCH" if x < 0 else "RECEIVING", Vector3(face - side * 0.15, 3.42, 0), -side * PI / 2, 0.32)

func _gantry() -> void:
	for x in [-4.8, 4.8]:
		for z in [-5.9, 5.9]:
			_box(Vector3(0.46, 7.15, 0.48), Vector3(x, 3.575, z), "crane")
			_box(Vector3(0.72, 0.88, 0.74), Vector3(x, 0.44, z), "iron")
		for y in [6.4, 7.1]:
			_box(Vector3(0.3, 0.25, 12.8), Vector3(x, y, 0), "crane", 0, false)
		for i in 8:
			var z := -6.0 + i * 1.5
			_beam(Vector3(x, 6.42 if i % 2 == 0 else 7.1, z), Vector3(x, 7.1 if i % 2 == 0 else 6.42, z + 1.5), 0.14, "crane")
	for z in [-5.9, 0.0, 5.9]:
		_box(Vector3(10.2, 0.55, 0.47), Vector3(0, 7.16, z), "crane", 0, false)
	_box(Vector3(2.75, 1.15, 1.35), Vector3(-3.7, 6.43, 0), "iron", 0, false)
	_box(Vector3(2.42, 0.58, 1.39), Vector3(-3.7, 6.58, 0), "glass", 0, false)
	for x in [-2.3, 2.3]:
		_cyl(0.034, 3.1, Vector3(x, 5.49, 0), "iron", false, 8)
	_box(Vector3(5.3, 0.25, 1.1), Vector3(0, 3.9, 0), "crane", 0, false)
	for side in [-1, 1]:
		_box(Vector3(0.12, 0.95, 3.4), Vector3(side * 4.9, 6.73, 3), "iron", 0, false)
		_sign("GANTRY   04", Vector3(side * 4.98, 6.75, 3), side * PI / 2, 0.33)
		for x in [-15, 15]:
			_box(Vector3(0.18, 6, 0.18), Vector3(x, 3, side * 15.8), "iron", 0, false)
			_box(Vector3(1.3, 0.15, 0.45), Vector3(x, 6.03, side * 15.8), "lamp", 0, false)

func _quayside() -> void:
	# Tank farm and service pipes beyond the playable walls.
	for side in [-1, 1]:
		for k in 3:
			var x: float = side * (28.0 + k * 5.5)
			var z: float = -side * (8.0 + k * 1.5)
			var h: float = 8.0 + k * 1.45
			_cyl(2.2, h, Vector3(x, h / 2, z), "slate", false, 24)
			for y in [1.0, h * 0.5, h - 0.3, h + 0.1]:
				_cyl(2.25, 0.13, Vector3(x, y, z), "steel", false, 24)
			_cyl(0.22, h + 1.1, Vector3(x + 1.95, (h + 1.1) * 0.5, z + 0.9), "oxide", false, 10)
		# The boom and cables form a readable silhouette from inside the yard.
		var base := Vector3(side * 28.0, 0, side * 27.0)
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
