extends Node3D

const SOLDIERS := [
	"res://assets/models/characters/teal_soldier.glb",
	"res://assets/models/characters/orange_soldier.glb",
]
const VIEWMODEL := "res://assets/models/weapons/fennec_animated_viewmodel.glb"
const WEAPONS := [
	"res://assets/models/weapons/fireteam_teal_weapon.glb",
	"res://assets/models/weapons/fireteam_orange_weapon.glb",
]
const MOTION_HOLD_SECONDS := 0.2
const VISUAL_SMOOTHING_SECONDS := 0.04
const STANCE_SMOOTHING_SECONDS := 0.1
const MAX_VISUAL_OFFSET := 0.15
const TELEPORT_DISTANCE := 2.0
const SHOT_VISUAL_RANGE := 300.0
const VIEWMODEL_HIP := Vector3(0.23, -0.22, -0.38)
const VIEWMODEL_ADS := Vector3(-0.058, 0.006, -0.38)

var soldiers: Array[Node3D] = []
var soldier_animations: Array[AnimationPlayer] = []
var last_positions: Array[Vector3] = []
var has_position: Array[bool] = []
var motion_remaining: Array[float] = []
var visual_targets: Array[Vector3] = []
var visual_yaws: Array[float] = []
var visual_initialized: Array[bool] = []
var last_shots: Array[int] = []
var has_shot_count: Array[bool] = []
var last_reloading: Array[bool] = []
var combat_remaining: Array[float] = []
var soldier_scales: Array[Vector3] = []
var visual_scale_targets: Array[Vector3] = []
var viewmodel: Node3D
var animation_player: AnimationPlayer
var view_camera: Camera3D
var viewmodel_skeleton: Skeleton3D
var muzzle_bone := -1


func setup(session: Node3D, camera: Camera3D) -> bool:
	view_camera = camera
	var team_mode: bool = session.get_state().get("team_mode", false)
	for index in range(6 if team_mode else 2):
		var body_name := "TeamPlayer%d" % (index + 1) if team_mode else ("HostPlayer" if index == 0 else "ClientPlayer")
		var body := session.get_node(body_name) as Node3D
		# The C++ capsule remains the collision shape; only its debug mesh is hidden.
		for child in body.get_children():
			if child is MeshInstance3D:
				child.hide()

		var model_index := (0 if index < 3 else 1) if team_mode else index
		var soldier := _make_soldier(SOLDIERS[model_index], WEAPONS[model_index])
		if soldier == null:
			return false
		body.add_child(soldier)
		# Keep presentation independent of the authoritative collision body.
		soldier.top_level = true
		soldiers.append(soldier)
		last_positions.append(Vector3.ZERO)
		has_position.append(false)
		motion_remaining.append(0.0)
		visual_targets.append(Vector3.ZERO)
		visual_yaws.append(0.0)
		visual_initialized.append(false)
		last_shots.append(0)
		has_shot_count.append(false)
		last_reloading.append(false)
		combat_remaining.append(0.0)
		soldier_scales.append(soldier.scale)
		visual_scale_targets.append(soldier.scale)
		var player := soldier.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
		soldier_animations.append(player)
		player.play("idle")

	viewmodel = _make_viewmodel()
	if viewmodel == null:
		return false
	camera.add_child(viewmodel)
	viewmodel.hide()
	return true


func update_view(state: Dictionary, delta: float = 0.0) -> void:
	_update_soldiers(state, delta)
	var player_id: int = state.local_player_id
	var should_show: bool = (
		state.active
		and player_id >= 1 and player_id <= state.players.size()
		and state.players[player_id - 1].id == player_id
		and state.players[player_id - 1].health > 0
	)
	if should_show != viewmodel.visible:
		viewmodel.visible = should_show
		if should_show:
			animation_player.play("draw_first")
		else:
			animation_player.stop()


func _update_soldiers(state: Dictionary, delta: float) -> void:
	for index in range(soldier_animations.size()):
		var player: Dictionary = state.players[index]
		if state.active and player.id == index + 1:
			if has_shot_count[index] and player.shots_fired > last_shots[index]:
				_show_shot(index, player, player.id == state.local_player_id)
				soldier_animations[index].play("fire", 0.1)
				combat_remaining[index] = 1.5
			elif player.reloading and not last_reloading[index]:
				soldier_animations[index].play("reload", 0.1)
				combat_remaining[index] = 1.5
			last_shots[index] = player.shots_fired
			last_reloading[index] = player.reloading
			has_shot_count[index] = true
		else:
			has_shot_count[index] = false
			last_reloading[index] = false
		if not state.active or state.phase != 1 or player.id != index + 1 or player.health <= 0:
			has_position[index] = false
			motion_remaining[index] = 0.0
			visual_initialized[index] = false
			combat_remaining[index] = 0.0
		else:
			visual_scale_targets[index] = soldier_scales[index] * Vector3(1.0, 1.1 / 1.8 if player.crouching else 1.0, 1.0)
			combat_remaining[index] = maxf(0.0, combat_remaining[index] - delta)
			var position: Vector3 = player.position
			var body := soldiers[index].get_parent() as Node3D
			var target := (body.get_parent() as Node3D).to_global(position)
			var yaw: float = -player.yaw + (body.get_parent() as Node3D).global_rotation.y
			if not visual_initialized[index] or visual_targets[index].distance_to(target) > TELEPORT_DISTANCE:
				soldiers[index].global_position = target
				soldiers[index].global_rotation.y = yaw
				soldiers[index].scale = visual_scale_targets[index]
				visual_initialized[index] = true
				has_position[index] = false
				motion_remaining[index] = 0.0
			visual_targets[index] = target
			visual_yaws[index] = yaw
			if not has_position[index]:
				last_positions[index] = position
				has_position[index] = true
			else:
				var displacement := position - last_positions[index]
				displacement.y = 0.0
				if displacement.length_squared() >= 0.000001:
					last_positions[index] = position
					motion_remaining[index] = MOTION_HOLD_SECONDS
				else:
					motion_remaining[index] = maxf(0.0, motion_remaining[index] - delta)
		var clip := "aim_idle" if combat_remaining[index] > 0.0 else ("jog" if motion_remaining[index] > 0.0 else "idle")
		var playing_action := soldier_animations[index].is_playing() and soldier_animations[index].current_animation in ["fire", "reload"]
		if not playing_action and soldier_animations[index].current_animation != clip:
			soldier_animations[index].play(clip, 0.12)


func _process(delta: float) -> void:
	_render_soldiers(delta)


func _render_soldiers(delta: float) -> void:
	var weight := 1.0 - exp(-maxf(delta, 0.0) / VISUAL_SMOOTHING_SECONDS)
	for index in range(soldiers.size()):
		if not visual_initialized[index]:
			continue
		var soldier := soldiers[index]
		var target := visual_targets[index]
		var position := soldier.global_position.lerp(target, weight)
		if position.distance_to(target) > MAX_VISUAL_OFFSET:
			position = target + (position - target).normalized() * MAX_VISUAL_OFFSET
		soldier.global_position = position
		soldier.global_rotation.y = lerp_angle(soldier.global_rotation.y, visual_yaws[index], weight)
		var stance_weight := 1.0 - exp(-maxf(delta, 0.0) / STANCE_SMOOTHING_SECONDS)
		soldier.scale = soldier.scale.lerp(visual_scale_targets[index], stance_weight)

func _show_shot(index: int, player: Dictionary, local: bool) -> void:
	var body := soldiers[index].get_parent() as CollisionObject3D
	var origin: Vector3 = (body.get_parent() as Node3D).to_global(player.position) + Vector3.UP * (0.92 if player.crouching else 1.63)
	var yaw: float = player.yaw
	var pitch: float = player.pitch
	var direction := Vector3(sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * SHOT_VISUAL_RANGE, 3)
	query.exclude = [body.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var endpoint: Vector3 = hit.get("position", origin + direction * SHOT_VISUAL_RANGE)
	var start := viewmodel_skeleton.to_global(viewmodel_skeleton.get_bone_global_pose(muzzle_bone).origin) \
		if local else origin + direction * 0.35 - Vector3.UP * 0.12
	var beam := endpoint - start
	if beam.length() < 0.01:
		return
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(1.0, 0.85, 0.25)
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.006
	mesh.bottom_radius = 0.006
	mesh.height = beam.length()
	mesh.material = material
	var tracer := MeshInstance3D.new()
	tracer.name = "ShotTracer"
	tracer.mesh = mesh
	add_child(tracer)
	tracer.global_position = (start + endpoint) * 0.5
	tracer.global_basis = Basis(Quaternion(Vector3.UP, beam.normalized()))
	get_tree().create_timer(0.16).timeout.connect(tracer.queue_free)

func set_aiming(aiming: bool, delta: float) -> void:
	var target := VIEWMODEL_ADS if aiming else VIEWMODEL_HIP
	viewmodel.position = viewmodel.position.lerp(target, 1.0 - exp(-maxf(delta, 0.0) * 12.0))


func play_fire() -> void:
	if viewmodel.visible:
		animation_player.stop()
		animation_player.play("fire")


func play_reload() -> void:
	if viewmodel.visible:
		animation_player.play("reload")


func _make_soldier(path: String, weapon_path: String) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = "SoldierVisual"
	var model := _instantiate(path)
	if model == null:
		pivot.free()
		return null
	pivot.add_child(model)
	var players := model.find_children("*", "AnimationPlayer", true, false)
	if players.size() != 1:
		push_error("Soldier model must contain one AnimationPlayer: " + path)
		pivot.free()
		return null
	var player := players[0] as AnimationPlayer
	for clip in ["idle", "jog", "aim_idle", "fire", "reload"]:
		if not player.has_animation(clip):
			push_error("Soldier model is missing animation '%s': %s" % [clip, path])
			pivot.free()
			return null
	# The rig is Y-up and faces +Z, while the player camera faces -Z.
	model.rotation.y = PI
	var bounds := _bounds(model, Transform3D.IDENTITY)
	if bounds.size.y <= 0.0:
		push_error("Soldier model has invalid bounds: " + path)
		pivot.free()
		return null
	var factor := 1.8 / bounds.size.y
	pivot.scale = Vector3.ONE * factor
	model.position = Vector3(
		-bounds.get_center().x,
		-bounds.position.y,
		-bounds.get_center().z
	)
	var skeletons := model.find_children("*", "Skeleton3D", true, false)
	if skeletons.size() != 1 or (skeletons[0] as Skeleton3D).find_bone("hand_r") < 0:
		push_error("Soldier model is missing the right hand bone: " + path)
		pivot.free()
		return null
	var weapon := _instantiate(weapon_path)
	if weapon == null:
		pivot.free()
		return null
	var attachment := BoneAttachment3D.new()
	attachment.name = "RifleAttachment"
	attachment.bone_name = "hand_r"
	skeletons[0].add_child(attachment)
	attachment.add_child(weapon)
	weapon.basis = Basis(Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, -1))
	return pivot


func _make_viewmodel() -> Node3D:
	var pivot := Node3D.new()
	pivot.name = "FirstPersonViewmodel"
	var model := _instantiate(VIEWMODEL)
	if model == null:
		pivot.free()
		return null
	pivot.add_child(model)
	var players := model.find_children("*", "AnimationPlayer", true, false)
	if players.size() != 1:
		push_error("Animated viewmodel must contain one AnimationPlayer")
		pivot.free()
		return null
	animation_player = players[0] as AnimationPlayer
	for clip in ["draw_first", "fire", "reload"]:
		if not animation_player.has_animation(clip):
			push_error("Animated viewmodel is missing animation: " + clip)
			pivot.free()
			animation_player = null
			return null
	var skeletons := model.find_children("*", "Skeleton3D", true, false)
	if skeletons.size() != 1:
		push_error("Animated viewmodel must contain one Skeleton3D")
		pivot.free()
		return null
	viewmodel_skeleton = skeletons[0] as Skeleton3D
	muzzle_bone = viewmodel_skeleton.find_bone("tag_barrel_attach_03")
	if muzzle_bone < 0:
		push_error("Animated viewmodel is missing its barrel attachment")
		pivot.free()
		viewmodel_skeleton = null
		return null
	pivot.rotation.y = PI
	pivot.scale = Vector3.ONE * 0.025
	pivot.position = VIEWMODEL_HIP
	return pivot


func _instantiate(path: String) -> Node3D:
	var scene := load(path) as PackedScene
	if scene == null:
		push_error("Could not load player model: " + path)
		return null
	var instance := scene.instantiate()
	if not instance is Node3D:
		push_error("Player model is not a 3D scene: " + path)
		instance.free()
		return null
	return instance


func _bounds(node: Node, parent_transform: Transform3D) -> AABB:
	var transform := parent_transform
	if node is Node3D:
		transform = parent_transform * node.transform
	var combined := AABB()
	var has_bounds := false
	if node is MeshInstance3D and node.mesh != null:
		for surface in range(node.mesh.get_surface_count()):
			var vertices: PackedVector3Array = node.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			for vertex in vertices:
				var point := transform * vertex
				if not has_bounds:
					combined = AABB(point, Vector3.ZERO)
					has_bounds = true
				else:
					combined = combined.expand(point)
	for child in node.get_children():
		var child_bounds := _bounds(child, transform)
		if child_bounds.size != Vector3.ZERO:
			combined = combined.merge(child_bounds) if has_bounds else child_bounds
			has_bounds = true
	return combined
