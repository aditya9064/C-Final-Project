extends SceneTree
# Isolated pose capture: the soldier rig alone, lit, framed from the side,
# strafing RIGHT while aiming at the camera. Shows exactly what changed.
func _initialize() -> void: call_deferred("_run")
func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var tag: String = args[0] if args.size() > 0 else "after"
	var twist: float = float(args[1]) if args.size() > 1 else 0.0
	var scale: float = float(args[2]) if args.size() > 2 else 1.0
	var leg: float = float(args[3]) if args.size() > 3 else 0.0

	var world := Node3D.new()
	root.add_child(world)
	var light := DirectionalLight3D.new()
	world.add_child(light)
	light.rotation_degrees = Vector3(-45, 35, 0)
	light.light_energy = 1.4
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.16, 0.18, 0.21)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.5, 0.55, 0.6)
	e.ambient_light_energy = 0.9
	env.environment = e
	world.add_child(env)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(12, 12)
	ground.mesh = plane
	world.add_child(ground)

	var soldier: Node3D = load("res://assets/models/characters/teal_soldier.glb").instantiate()
	world.add_child(soldier)
	# Legs lead toward travel by `leg` radians; the body root carries it.
	soldier.rotation.y = leg
	var ap := soldier.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	var sk := soldier.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var modifier: Node = load("res://scripts/upper_body_aim.gd").new()
	sk.add_child(modifier)
	modifier.twist = twist
	for i in range(80):
		modifier.advance(0.05)
	ap.play("jog")
	ap.speed_scale = scale
	ap.seek(0.45, true)

	var cam := Camera3D.new()
	world.add_child(cam)
	cam.current = true
	cam.global_position = Vector3(0, 1.25, 3.6)
	cam.look_at(Vector3(0, 0.95, 0), Vector3.UP)
	for i in range(6):
		await process_frame
	var tex := root.get_texture()
	if tex != null:
		var img := tex.get_image()
		if img != null:
			img.save_png("res://../docs/qa/captures/pose_%s.png" % tag)
			print("CAPTURED pose_%s (twist=%.2f scale=%.2f leg=%.2f)" % [tag, twist, scale, leg])
	quit()
