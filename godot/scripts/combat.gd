extends Node

const Roster := preload("res://scripts/team_roster.gd")

const EYE_HEIGHT := 1.63
const CROUCH_EYE_HEIGHT := 0.92
const CROUCH_HEIGHT := 1.1
const SHOT_MASK := 3
const GRENADE_FUSE := 3.0
const GRENADE_RADIUS := 5.0
const GRENADE_DAMAGE := 100
const GRENADE_RANGE := 15.0
const GRENADE_UP_SPEED := 7.0

# Share the geometry across simultaneous grenades; each blast still fades independently.
var grenade_mesh := SphereMesh.new()
var blast_sphere := SphereMesh.new()
var blast_ring := TorusMesh.new()
var session
var navigation
var team_bodies: Array[CharacterBody3D] = []
var body_seats := {}
var authoritative_session := false
var grenades: Array[RigidBody3D] = []
var grenade_times: Array[float] = []
var remote_grenades: Array[MeshInstance3D] = []
var remote_grenade_owners: Array[Vector2i] = []

func _eye_height(player: Dictionary) -> float:
	return CROUCH_EYE_HEIGHT if player.crouching else EYE_HEIGHT


func setup(host_session: Node3D) -> void:
	session = host_session
	grenade_mesh.radius = 0.12
	grenade_mesh.height = 0.24
	grenade_mesh.radial_segments = 12
	grenade_mesh.rings = 6
	var finish := StandardMaterial3D.new()
	finish.albedo_color = Color(0.25, 0.3, 0.16)
	grenade_mesh.material = finish
	blast_sphere.radius = 0.5
	blast_sphere.height = 1.0
	blast_sphere.radial_segments = 24
	blast_sphere.rings = 12
	blast_ring.inner_radius = 0.42
	blast_ring.outer_radius = 0.5
	blast_ring.rings = 32
	blast_ring.ring_segments = 8
	authoritative_session = session.has_method("set_grenade_state")
	for index in range(session.get_state().players.size()):
		grenades.append(null)
		grenade_times.append(0.0)
		remote_grenades.append(null)
		remote_grenade_owners.append(Vector2i.ZERO)
	if session.has_method("configure_arena"):
		for seat in range(1, Roster.TOTAL + 1):
			var actor := session.get_node("TeamPlayer%d" % seat) as CharacterBody3D
			team_bodies.append(actor)
			body_seats[actor] = seat
		navigation = preload("res://scripts/yard_navigation.gd").new(session)
		session.configure_arena(navigation.next_step, navigation.spawn_rating)
	session.shot_fired.connect(_on_shot_fired)
	session.grenade_thrown.connect(_on_grenade_thrown)

func _physics_process(delta: float) -> void:
	if session == null:
		return
	var state: Dictionary = session.get_state()
	if state.get("team_mode", false) and authoritative_session and state.host and state.phase == 1:
		if navigation != null:
			navigation.actors = state.players
			if not navigation.built and state.players.any(func(p): return p.controller == 2):
				navigation.build()
		# Sample each bot's opponents every four ticks. The simulation keeps the last result.
		var batch := Engine.get_physics_frames() % 4
		for bot in range(batch, state.players.size(), 4):
			var actor: Dictionary = state.players[bot]
			if actor.controller != 2 or actor.health <= 0:
				continue
			var first := Roster.SIDE if bot < Roster.SIDE else 0
			var eye: Vector3 = actor.position + Vector3.UP * _eye_height(actor)
			for target in range(first, first + Roster.SIDE):
				var other: Dictionary = state.players[target]
				var visible := false
				if other.health > 0 and actor.position.distance_squared_to(other.position) <= 42.0 * 42.0:
					var destination: Vector3 = other.position + Vector3.UP * _eye_height(other)
					var query := PhysicsRayQueryParameters3D.create(eye, destination, 1)
					visible = session.get_world_3d().direct_space_state.intersect_ray(query).is_empty()
				session.set_bot_visibility(bot + 1, target + 1, visible)
	if state.solo and state.phase == 1:
		var origin: Vector3 = state.players[1].position + Vector3.UP * _eye_height(state.players[1])
		var target: Vector3 = state.players[0].position + Vector3.UP * _eye_height(state.players[0])
		var query := PhysicsRayQueryParameters3D.create(origin, target, 1)
		var hit: Dictionary = session.get_world_3d().direct_space_state.intersect_ray(query)
		session.set_bot_target_visible(hit.is_empty())
	for index in range(grenades.size()):
		if grenades[index] != null:
			if not state.host or state.phase != 1 or not state.grenades[index].active:
				grenades[index].queue_free()
				grenades[index] = null
			else:
				grenade_times[index] -= delta
				var position := grenades[index].global_position
				if grenade_times[index] <= 0.0:
					grenades[index].queue_free()
					grenades[index] = null
					if not session.set_grenade_state(index + 1, false, Vector3.ZERO):
						return
					_explode(position, index + 1)
				elif not session.set_grenade_state(index + 1, true, position):
					return
		var show_remote: bool = (not authoritative_session or not state.host) \
			and state.active and state.phase == 1 and state.grenades[index].active
		if show_remote:
			if remote_grenades[index] == null:
				remote_grenades[index] = _grenade_mesh()
				add_child(remote_grenades[index])
			remote_grenades[index].global_position = state.grenades[index].position
			remote_grenade_owners[index] = Vector2i(state.players[index].id,
				state.players[index].get("controller", 0))
		elif remote_grenades[index] != null:
			var owner := Vector2i(state.players[index].id, state.players[index].get("controller", 0))
			if state.active and state.phase == 1 and owner == remote_grenade_owners[index]:
				_show_explosion(remote_grenades[index].global_position)
			remote_grenades[index].queue_free()
			remote_grenades[index] = null
			remote_grenade_owners[index] = Vector2i.ZERO

func _grenade_mesh() -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	visual.mesh = grenade_mesh
	return visual

func _on_grenade_thrown(player_id: int, yaw: float, _pitch: float) -> void:
	var state: Dictionary = session.get_state()
	var index := player_id - 1
	if not state.host or state.phase != 1:
		push_error("Grenade requires an available authoritative player slot")
		return
	if grenades[index] != null:
		return
	var body := RigidBody3D.new()
	body.collision_layer = 0
	body.collision_mask = 1
	var physics := PhysicsMaterial.new()
	physics.bounce = 0.5
	physics.friction = 0.5
	body.physics_material_override = physics
	var shape := SphereShape3D.new()
	shape.radius = 0.12
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	body.add_child(_grenade_mesh())
	add_child(body)
	var eye_height := _eye_height(state.players[index])
	body.global_position = state.players[index].position + Vector3.UP * eye_height
	var flight_time := (GRENADE_UP_SPEED + sqrt(GRENADE_UP_SPEED ** 2 + 2.0 * 9.8 * eye_height)) / 9.8
	body.linear_velocity = Vector3(sin(yaw) * GRENADE_RANGE / flight_time, GRENADE_UP_SPEED,
		-cos(yaw) * GRENADE_RANGE / flight_time)
	grenades[index] = body
	grenade_times[index] = GRENADE_FUSE
	if not session.set_grenade_state(player_id, true, body.global_position):
		body.queue_free()
		grenades[index] = null

func _explode(center: Vector3, player_id: int = 1) -> void:
	var state: Dictionary = session.get_state()
	if not authoritative_session or not state.host or state.phase != 1:
		return
	_show_explosion(center)
	var damage: Array = []
	damage.resize(state.players.size())
	damage.fill(0)
	for index in range(state.players.size()):
		if state.players[index].health <= 0:
			continue
		var feet: Vector3 = state.players[index].position
		var height := CROUCH_HEIGHT if state.players[index].crouching else 1.8
		var closest := Vector3(feet.x, clampf(center.y, feet.y, feet.y + height), feet.z)
		var distance := center.distance_to(closest)
		if distance > GRENADE_RADIUS:
			continue
		var world: PhysicsDirectSpaceState3D = session.get_world_3d().direct_space_state
		var to_feet := PhysicsRayQueryParameters3D.create(center, feet + Vector3.UP * 0.05, 1)
		var to_head := PhysicsRayQueryParameters3D.create(center, feet + Vector3.UP * height, 1)
		if not world.intersect_ray(to_feet).is_empty() and not world.intersect_ray(to_head).is_empty():
			continue
		damage[index] = maxi(1, roundi(GRENADE_DAMAGE * (1.0 - distance / GRENADE_RADIUS)))
	if damage.any(func(value): return value > 0):
		var applied: bool
		if state.get("team_mode", false):
			applied = session.damage_blast(player_id, damage)
		else:
			applied = session.damage_blast(damage[0], damage[1], player_id)
		if not applied:
			push_error("Could not apply authoritative blast damage")

func _show_explosion(center: Vector3) -> void:
	var effect := Node3D.new()
	effect.name = "GrenadeExplosion"
	add_child(effect)
	effect.global_position = center
	var boom := AudioStreamPlayer3D.new()
	boom.stream = preload("res://assets/audio/blast.wav")
	boom.unit_size = 8
	boom.max_distance = 70
	boom.volume_db = -6
	effect.add_child(boom)
	boom.play()
	var flash_material := StandardMaterial3D.new()
	flash_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flash_material.albedo_color = Color(1.0, 0.56, 0.12, 0.85)
	var flash := MeshInstance3D.new()
	flash.mesh = blast_sphere
	flash.material_override = flash_material
	flash.scale = Vector3.ONE * 0.4
	effect.add_child(flash)
	var ring_material := flash_material.duplicate() as StandardMaterial3D
	ring_material.albedo_color = Color(1.0, 0.8, 0.28, 0.8)
	var ring := MeshInstance3D.new()
	ring.mesh = blast_ring
	ring.material_override = ring_material
	ring.scale = Vector3.ONE * 0.5
	effect.add_child(ring)
	var tween := create_tween().set_parallel(true)
	tween.tween_property(flash, "scale", Vector3.ONE * 2.8, 0.45)
	tween.tween_property(flash_material, "albedo_color:a", 0.0, 0.45)
	tween.tween_property(ring, "scale", Vector3.ONE * 5.0, 0.65)
	tween.tween_property(ring_material, "albedo_color:a", 0.0, 0.65)
	tween.chain().tween_callback(effect.queue_free)


func _on_shot_fired(player_id: int, yaw: float, pitch: float, damage: int, shot_range: float) -> void:
	var shooter: CharacterBody3D
	var origin: Vector3
	if not team_bodies.is_empty():
		shooter = team_bodies[player_id - 1]
		origin = session.shot_origin(player_id)
	else:
		var state: Dictionary = session.get_state()
		if not state.host or state.phase != 1:
			return
		shooter = session.get_node("HostPlayer" if player_id == 1 else "ClientPlayer")
		origin = state.players[player_id - 1].position + Vector3.UP * _eye_height(state.players[player_id - 1])
	var direction := Vector3(sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * shot_range, SHOT_MASK)
	query.exclude = [shooter.get_rid()]
	var hit: Dictionary = session.get_world_3d().direct_space_state.intersect_ray(query)
	var collider = hit.get("collider")
	if collider == null:
		return
	if not team_bodies.is_empty():
		var target: int = body_seats.get(collider, 0)
		if target and not session.damage_player(player_id, target, damage):
			push_error("Could not apply authoritative shot damage")
	else:
		var target := 2 if player_id == 1 else 1
		if collider == session.get_node("ClientPlayer" if target == 2 else "HostPlayer"):
			if not session.damage_player(target, damage, player_id):
				push_error("Could not apply authoritative shot damage")
