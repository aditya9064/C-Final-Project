extends Node3D

const LaptopGraphics := preload("res://scripts/laptop_graphics.gd")
const Roster := preload("res://scripts/team_roster.gd")

const StrideDirection := preload("res://scripts/stride_direction.gd")
const SOLDIERS := [
	"res://assets/models/characters/teal_soldier.glb",
	"res://assets/models/characters/orange_soldier.glb",
]
const VIEWMODEL := "res://assets/models/weapons/fennec_animated_viewmodel.glb"
const RIFLE_SOUND := preload("res://assets/audio/rifle.wav")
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
var bodies: Array[CollisionObject3D] = []
var death_time: Array[float] = []
var step_distance: Array[float] = []
var world_steps: Array[AudioStreamPlayer3D] = []
var reload_audio := AudioStreamPlayer.new()
var soldier_animations: Array[AnimationPlayer] = []
var upper_animations: Array[AnimationPlayer] = []
var stride_directions: Array[StrideDirection] = []
var leg_libraries := {}
var upper_libraries := {}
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
var knife_viewmodel: Node3D
var soldier_rifles: Array[Node3D] = []
var soldier_knives: Array[Node3D] = []
const KnifeViewmodel := preload("res://scripts/knife_viewmodel.gd")
var animation_player: AnimationPlayer
var pose_clocks: Array[float] = []
var near_meshes: Array[Array] = []
var distant_meshes: Array[Array] = []
var using_distance: Array[bool] = []
var network_poses: Node3D
var view_camera: Camera3D
var viewmodel_skeleton: Skeleton3D
var muzzle_bone := -1
var local_shot := AudioStreamPlayer.new()
var remote_shots: Array[AudioStreamPlayer3D] = []
var tracer_material := StandardMaterial3D.new()
var flash_mesh := QuadMesh.new()
var tracer_mesh := CylinderMesh.new()
var impact_mesh := SphereMesh.new()


func setup(session: Node3D, camera: Camera3D) -> bool:
	view_camera = camera
	if session.has_method("render_window"):
		network_poses = session
	var flash_material := ShaderMaterial.new()
	flash_material.shader = preload("res://scripts/muzzle_flash.gdshader")
	flash_mesh.material = flash_material
	tracer_mesh.top_radius = 0.006
	tracer_mesh.bottom_radius = 0.006
	tracer_mesh.radial_segments = 5
	tracer_mesh.rings = 0
	tracer_mesh.height = 1.0
	tracer_mesh.material = tracer_material
	impact_mesh.radius = 0.05
	impact_mesh.height = 0.1
	impact_mesh.radial_segments = 6
	impact_mesh.rings = 2
	impact_mesh.material = tracer_material
	tracer_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tracer_material.albedo_color = Color(1.0, 0.82, 0.38)
	local_shot.stream = RIFLE_SOUND
	local_shot.volume_db = -8
	add_child(local_shot)
	reload_audio.stream = preload("res://assets/audio/reload.wav")
	reload_audio.volume_db = -11
	add_child(reload_audio)
	var team_mode: bool = session.get_state().get("team_mode", false)
	for index in range(session.get_state().players.size()):
		if OS.has_feature("web"):
			await get_tree().process_frame
		var body_name := "TeamPlayer%d" % (index + 1) if team_mode else ("HostPlayer" if index == 0 else "ClientPlayer")
		var body := session.get_node(body_name) as CollisionObject3D
		# The C++ capsule remains the collision shape; only its debug mesh is hidden.
		for child in body.get_children():
			if child is MeshInstance3D:
				child.hide()

		var model_index := (0 if index < Roster.SIDE else 1) if team_mode else index
		var soldier := _make_soldier(SOLDIERS[model_index], WEAPONS[model_index])
		if soldier == null:
			return false
		add_child(soldier)
		if OS.has_feature("web"):
			# Stop evaluating both animation layers when this rig is outside the view.
			var on_screen := VisibleOnScreenEnabler3D.new()
			on_screen.aabb = AABB(Vector3(-1.4, -0.25, -1.4), Vector3(2.8, 2.8, 2.8))
			soldier.add_child(on_screen)
		soldier.hide()
		bodies.append(body)
		death_time.append(0.0)
		step_distance.append(0.0)
		var steps := AudioStreamPlayer3D.new()
		steps.stream = preload("res://assets/audio/step.wav")
		steps.unit_size = 4
		steps.max_distance = 19
		steps.volume_db = -12
		body.add_child(steps)
		world_steps.append(steps)
		var audio := AudioStreamPlayer3D.new()
		audio.stream = RIFLE_SOUND
		audio.unit_size = 5
		audio.max_distance = 55
		audio.volume_db = -10
		body.add_child(audio)
		audio.position.y = 1.4
		remote_shots.append(audio)
		# Keep presentation independent of the authoritative collision body.
		if team_mode and index < Roster.SIDE:
			var ally := Label3D.new()
			ally.text = "◆"
			ally.font_size = 36
			ally.pixel_size = 0.004
			ally.outline_size = 3
			ally.modulate = Color("#6ee5df")
			ally.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			body.add_child(ally)
			ally.position.y = 2.08
		soldier.top_level = true
		soldiers.append(soldier)
		# Give every soldier a hidden knife in the same hand as their rifle.
		var hand := soldier.find_child("RifleAttachment", true, false) as Node3D
		var held_knife := KnifeViewmodel.make_held_knife()
		held_knife.hide()
		hand.add_child(held_knife)
		soldier_rifles.append(hand.get_child(0) as Node3D)
		soldier_knives.append(held_knife)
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
		var skeleton := soldier.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
		var upper := _split_animation_layers(player, skeleton, SOLDIERS[model_index])
		soldier_animations.append(player)
		upper_animations.append(upper)
		var stride := StrideDirection.new()
		skeleton.add_child(stride)
		stride_directions.append(stride)
		if LaptopGraphics.enabled:
			player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
			upper.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
			skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
			pose_clocks.append(float(index % 5) / 75.0)
		player.play("idle")
		upper.play("idle")

	viewmodel = _make_viewmodel()
	if viewmodel == null:
		return false
	camera.add_child(viewmodel)
	viewmodel.hide()
	# The knife lives next to the rifle and stays hidden until K is pressed.
	knife_viewmodel = KnifeViewmodel.new()
	camera.add_child(knife_viewmodel)
	knife_viewmodel.hide()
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
	# Only one weapon is in the player's hands at a time.
	var knife_out: bool = KnifeViewmodel.knife_showing(state, should_show)
	knife_viewmodel.visible = knife_out
	should_show = should_show and not knife_out
	if should_show != viewmodel.visible:
		viewmodel.visible = should_show
		if should_show:
			animation_player.play("draw_first")
		else:
			reload_audio.stop()
			animation_player.stop()


func _update_soldiers(state: Dictionary, delta: float) -> void:
	for index in range(soldier_animations.size()):
		var player: Dictionary = state.players[index]
		var legs := soldier_animations[index]
		var upper := upper_animations[index]
		var stride := stride_directions[index]
		var alive: bool = state.active and state.phase == 1 and player.id == index + 1 and player.health > 0
		if not alive:
			var fallen: bool = state.active and state.phase != 0 and player.id == index+1 and player.health <= 0 and player.id != state.local_player_id
			if fallen and visual_initialized[index]:
				legs.speed_scale = 1.0
				legs.play("death",0.08)
				upper.play("death",0.08)
				death_time[index] = legs.get_animation("death").length
			death_time[index] = maxf(0.0,death_time[index]-delta) if fallen else 0.0
			soldiers[index].visible = death_time[index] > 0.0
			step_distance[index] = 0.0
			has_shot_count[index] = false
			last_reloading[index] = false
			visual_initialized[index] = false
			combat_remaining[index] = 0.0
			motion_remaining[index] = 0.0
			stride.reset()
			if death_time[index] <= 0.0 and legs.current_animation != "idle":
				legs.play("idle")
			if death_time[index] <= 0.0 and upper.current_animation != "idle":
				upper.play("idle")
			continue

		death_time[index] = 0.0
		soldiers[index].visible = player.id != state.local_player_id
		# Show whichever weapon this player is holding right now.
		var holding_knife: bool = player.get("knife_out", false)
		soldier_knives[index].visible = holding_knife
		soldier_rifles[index].visible = not holding_knife
		var space := bodies[index].get_parent() as Node3D
		var target: Vector3 = space.to_global(player.position)
		var yaw: float = -player.yaw + space.global_rotation.y
		visual_scale_targets[index] = soldier_scales[index] * Vector3(1.0, 1.1 / 1.8 if player.crouching else 1.0, 1.0)
		if not visual_initialized[index] or visual_targets[index].distance_to(target) > (8.0 if network_poses != null else TELEPORT_DISTANCE):
			soldiers[index].global_position = target
			soldiers[index].global_rotation.y = yaw
			soldiers[index].scale = visual_scale_targets[index]
			visual_initialized[index] = true
			motion_remaining[index] = 0.0
			stride.reset()
			legs.play("idle")
		visual_targets[index] = target
		visual_yaws[index] = yaw

		combat_remaining[index] = maxf(0.0, combat_remaining[index] - delta)
		if has_shot_count[index] and player.shots_fired > last_shots[index]:
			if player.id != state.local_player_id or not state.get("predict_local", false):
				_show_shot(index, player, player.id == state.local_player_id)
			upper.stop()
			upper.play("fire", 0.045)
			combat_remaining[index] = 1.5
		elif player.reloading and not last_reloading[index]:
			upper.play("reload", 0.08)
			combat_remaining[index] = 1.5
		elif upper.current_animation not in ["fire", "reload"]:
			var posture := "aim_idle" if combat_remaining[index] > 0 or motion_remaining[index] > 0 else "idle"
			if upper.current_animation != posture:
				upper.play(posture, 0.12)
		last_shots[index] = player.shots_fired
		last_reloading[index] = player.reloading
		has_shot_count[index] = true


func _process(delta: float) -> void:
	_render_soldiers(delta)


func _render_soldiers(delta: float) -> void:
	var weight := 1.0 - exp(-maxf(delta, 0.0) / VISUAL_SMOOTHING_SECONDS)
	var window: Dictionary = network_poses.render_window(Time.get_ticks_msec()) if network_poses != null else {}
	for index in range(soldiers.size()):
		var soldier := soldiers[index]
		if LaptopGraphics.enabled and soldier.visible:
			_advance_laptop_pose(index, delta)
		if not visual_initialized[index]:
			continue
		var target := visual_targets[index]
		if not distant_meshes.is_empty() and soldier.visible:
			var squared_distance := view_camera.global_position.distance_squared_to(target)
			var use_distance := squared_distance > (6.0 * 6.0 if using_distance[index] else 8.0 * 8.0)
			if using_distance[index] != use_distance:
				using_distance[index] = use_distance
				for mesh in near_meshes[index]:
					mesh.visible = not use_distance
				for mesh in distant_meshes[index]:
					mesh.visible = use_distance
		var facing := visual_yaws[index]
		var position := soldier.global_position.lerp(target, weight)
		if not window.is_empty() and soldier.visible:
			var a: Array = window.first[index]
			var b: Array = window.second[index]
			var from := Vector3(a[0], a[1], a[2]) * 0.01
			var to := Vector3(b[0], b[1], b[2]) * 0.01
			var parent_space := bodies[index].get_parent() as Node3D
			var latest := parent_space.to_local(target)
			if a[5] > 0 and b[5] > 0 and from.distance_to(to) < 8.0 and to.distance_to(latest) < 8.0:
				target = parent_space.to_global(from.lerp(to, window.blend))
				facing = parent_space.global_rotation.y - lerp_angle(a[3] * 0.001, b[3] * 0.001, window.blend)
			position = soldier.global_position.move_toward(target, 11.0 * delta)
		elif position.distance_to(target) > MAX_VISUAL_OFFSET:
			position = target + (position - target).normalized() * MAX_VISUAL_OFFSET
		var travel := position - soldier.global_position
		if soldier.visible and delta > 0:
			_update_stride(index, travel, delta)
		soldier.global_position = position
		soldier.global_rotation.y = lerp_angle(soldier.global_rotation.y, facing, weight)
		var stance_weight := 1.0 - exp(-maxf(delta, 0.0) / STANCE_SMOOTHING_SECONDS)
		soldier.scale = soldier.scale.lerp(visual_scale_targets[index], stance_weight)

# Move each actor every frame. Sample its original bone animations less often
# at a distance, including death clips after network interpolation has stopped.
func _advance_laptop_pose(index: int, delta: float) -> void:
	var center := soldiers[index].global_position + Vector3.UP
	pose_clocks[index] = minf(pose_clocks[index] + delta, 0.2)
	var distance := view_camera.global_position.distance_squared_to(center)
	if distance > 64 and not view_camera.is_position_in_frustum(center):
		return
	var interval := 0.0 if distance < 64 else (1.0 / 24.0 if distance < 400 else 1.0 / 12.0)
	if pose_clocks[index] < interval:
		return
	var elapsed := pose_clocks[index]
	pose_clocks[index] = 0
	soldier_animations[index].advance(elapsed)
	upper_animations[index].advance(elapsed)
	stride_directions[index].get_skeleton().advance(elapsed)

func _update_stride(index: int, travel: Vector3, delta: float) -> void:
	var legs := soldier_animations[index]
	var stride := stride_directions[index]
	var distance := Vector2(travel.x, travel.z).length()
	var speed := distance / delta
	if speed < 0.16 or absf(travel.y) > distance + 0.025:
		motion_remaining[index] = 0
		legs.speed_scale = 1
		stride.target_angle = 0
		if legs.current_animation != "idle":
			legs.play("idle", 0.08)
		return
	motion_remaining[index] = MOTION_HOLD_SECONDS
	var angle := wrapf(atan2(-travel.x, -travel.z) - visual_yaws[index], -PI, PI)
	var reverse := absf(angle) > deg_to_rad(105.0)
	stride.target_angle = wrapf(angle + PI, -PI, PI) if reverse else angle
	var clip := "walk" if speed < (2.5 if legs.current_animation == "walk" else 1.7) else "jog"
	var rate := speed / (0.95 if clip == "walk" else 5.0)
	legs.speed_scale = minf(rate, 3.0) * (-1.0 if reverse else 1.0)
	if legs.current_animation != clip:
		legs.play(clip, 0.10, 1.0, reverse)
	step_distance[index] += distance
	if step_distance[index] >= 1.55:
		step_distance[index] = fmod(step_distance[index], 1.55)
		world_steps[index].play()

func predicted_fire(index: int, player: Dictionary) -> void:
	play_fire()
	_show_shot(index, player, true)

func _show_shot(index: int, player: Dictionary, local: bool) -> void:
	if local:
		local_shot.play()
	else:
		remote_shots[index].play()
	var body := bodies[index]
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
	var axis := beam.normalized()
	var streak_length := minf(2.0, beam.length())
	var tracer := MeshInstance3D.new()
	tracer.name = "ShotTracer"
	tracer.mesh = tracer_mesh
	tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(tracer)
	var half_streak := axis * streak_length * 0.5
	tracer.global_position = start + half_streak
	tracer.global_basis = Basis(Quaternion(Vector3.UP, axis)).scaled_local(Vector3(1, streak_length, 1))
	var flash := MeshInstance3D.new()
	flash.mesh = flash_mesh
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tracer.add_child(flash)
	flash.top_level = true
	flash.global_position = start + axis * 0.04
	flash.global_basis = view_camera.global_basis.rotated(view_camera.global_basis.z, float(player.shots_fired) * 1.7)
	flash.scale = Vector3.ONE * (0.16 if local else 0.31)
	var blink := flash.create_tween()
	blink.tween_property(flash,"scale",Vector3.ZERO,0.04)
	var flight := tracer.create_tween()
	flight.tween_property(tracer, "global_position", endpoint - half_streak, clampf(beam.length() / 500.0, 0.035, 0.08))
	flight.tween_callback(tracer.queue_free)
	if hit.has("position") and hit.get("collider") is StaticBody3D:
		var spark := MeshInstance3D.new()
		spark.mesh = impact_mesh
		spark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tracer.add_child(spark)
		spark.top_level = true
		spark.global_position = endpoint + hit.normal * 0.025

func set_aiming(aiming: bool, delta: float, sprinting := false, phase := 0.0, motion := 0.0) -> void:
	var target := VIEWMODEL_ADS if aiming else VIEWMODEL_HIP
	var lean := 0.0
	if not aiming:
		var amount := motion * (1.6 if sprinting else 1.0)
		target += Vector3(sin(phase)*0.010, absf(cos(phase))*0.011, 0.0)*amount
		if sprinting:
			target += Vector3(-0.045,-0.045,0.035)
			lean = 0.18
	var weight := 1.0 - exp(-maxf(delta,0.0)*16.0)
	viewmodel.position = viewmodel.position.lerp(target,weight)
	viewmodel.rotation.z = lerpf(viewmodel.rotation.z,lean,weight)


func play_fire() -> void:
	if viewmodel.visible:
		animation_player.stop()
		animation_player.play("fire")


func play_reload() -> void:
	if viewmodel.visible:
		reload_audio.play()
		animation_player.play("reload", 0.05, animation_player.get_animation("reload").length / 2.0)


# Two disjoint sets of bone tracks allow a shot or reload to play without
# restarting the stride. The imported animation resources stay shared and intact.
func _split_animation_layers(legs: AnimationPlayer, skeleton: Skeleton3D, path: String) -> AnimationPlayer:
	if not leg_libraries.has(path):
		var lower := AnimationLibrary.new()
		var upper := AnimationLibrary.new()
		var torso_bones := [skeleton.find_bone("spine_01")]
		var next := 0
		while next < torso_bones.size():
			torso_bones.append_array(skeleton.get_bone_children(torso_bones[next]))
			next += 1
		for clip in ["idle", "walk", "jog", "aim_idle", "fire", "reload", "death"]:
			var source := legs.get_animation(clip)
			for library in [lower, upper]:
				if (library == lower and clip not in ["idle", "walk", "jog", "death"]) or (library == upper and clip in ["walk", "jog"]):
					continue
				var part := source.duplicate() as Animation
				for i in range(part.get_track_count() - 1, -1, -1):
					var track := part.track_get_path(i)
					var bone := skeleton.find_bone(track.get_concatenated_subnames())
					var is_upper := torso_bones.has(bone)
					if is_upper != (library == upper):
						part.remove_track(i)
				library.add_animation(clip, part)
		leg_libraries[path] = lower
		upper_libraries[path] = upper
	legs.remove_animation_library("")
	legs.add_animation_library("", leg_libraries[path])
	var upper_player := AnimationPlayer.new()
	legs.get_parent().add_child(upper_player)
	upper_player.root_node = legs.root_node
	upper_player.add_animation_library("", upper_libraries[path])
	return upper_player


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
	for clip in ["idle", "walk", "jog", "aim_idle", "fire", "reload", "death"]:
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
	if OS.has_feature("web"):
		var near := []
		var far := []
		for part in [[model, path], [weapon, weapon_path]]:
			var meshes: Array = part[0].find_children("*", "MeshInstance3D", true, false)
			var reference := meshes[0] as MeshInstance3D
			var proxy := MeshInstance3D.new()
			var filename: String = part[1].get_file().get_basename()
			proxy.mesh = load("res://assets/models/distance/%s.res" % filename)
			LaptopGraphics.apply_part(proxy, "res://assets/models/distance/%s.res" % filename)
			proxy.skin = reference.skin
			proxy.skeleton = reference.skeleton
			proxy.transform = reference.transform
			proxy.hide()
			reference.get_parent().add_child(proxy)
			near.append_array(meshes)
			far.append(proxy)
		near_meshes.append(near)
		distant_meshes.append(far)
		using_distance.append(false)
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


var packed_scenes := {}

func _instantiate(path: String) -> Node3D:
	if not packed_scenes.has(path):
		packed_scenes[path] = load(path)
	var scene := packed_scenes[path] as PackedScene
	if scene == null:
		push_error("Could not load player model: " + path)
		return null
	var instance := scene.instantiate()
	if not instance is Node3D:
		push_error("Player model is not a 3D scene: " + path)
		instance.free()
		return null
	LaptopGraphics.apply_model(instance, path)
	return instance


func _bounds(node: Node, parent_transform: Transform3D) -> AABB:
	var transform := parent_transform
	if node is Node3D:
		transform = parent_transform * node.transform
	var combined := AABB()
	var has_bounds := false
	if node is MeshInstance3D and node.mesh != null:
		combined = transform * node.mesh.get_aabb()
		has_bounds = true
	for child in node.get_children():
		var child_bounds := _bounds(child, transform)
		if child_bounds.size != Vector3.ZERO:
			combined = combined.merge(child_bounds) if has_bounds else child_bounds
			has_bounds = true
	return combined
