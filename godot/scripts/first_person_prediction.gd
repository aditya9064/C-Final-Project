extends RefCounted

const STEP := 1.0 / 60.0
const MAX_HISTORY := 90
var body: CharacterBody3D
var collider := CollisionShape3D.new()
var capsule := CapsuleShape3D.new()
var headroom := PhysicsShapeQueryParameters3D.new()
var history: Array = []
var vertical_speed := 0.0
var grounded := true
var crouching := false
var input_ack_ms := -1.0
var last_fire := -1000
var predicted_ammo := 0
var was_alive := false
var reloading := false

func attach(actor: CharacterBody3D) -> void:
	body = actor
	capsule.radius = 0.30
	capsule.height = 1.8
	collider.shape = capsule
	collider.position.y = 0.90
	body.add_child(collider)
	body.collision_mask = 1
	var box := BoxShape3D.new()
	box.size = Vector3(0.6, 1.0, 0.6)
	headroom.shape = box
	headroom.collision_mask = 1

func detach() -> void:
	if is_instance_valid(body):
		body.collision_mask = 0
		body.remove_child(collider)
	body = null
	history.clear()
	input_ack_ms = -1.0
	was_alive = false
	last_fire = -1000

func reconcile(player: Dictionary, acknowledged: int) -> void:
	var alive: bool = player.health > 0
	if not alive or not was_alive or body.position.distance_squared_to(player.position) > 36:
		history.clear()
		last_fire = -1000
	while not history.is_empty() and history.front().seq <= acknowledged:
		var sample: Dictionary = history.pop_front()
		if sample.seq == acknowledged:
			var elapsed := float(Time.get_ticks_msec() - int(sample.sent_ms))
			input_ack_ms = elapsed if input_ack_ms < 0 else lerpf(input_ack_ms, elapsed, 0.2)
	body.position = player.position
	vertical_speed = player.vertical_speed
	grounded = player.grounded
	if crouching != player.crouching:
		set_stance(player.crouching)
	predicted_ammo = player.ammo
	reloading = player.reloading
	for sample in history:
		if sample.input[5] and predicted_ammo < player.max_ammo:
			reloading = true
		move(sample.input)
		if sample.shot:
			predicted_ammo -= 1
	was_alive = alive

func apply(seq: int, input: Array, player: Dictionary) -> bool:
	if not was_alive or history.size() >= MAX_HISTORY:
		return false
	var now := Time.get_ticks_msec()
	if input[5] and predicted_ammo < player.max_ammo:
		reloading = true
	var shot: bool = input[4] and not input[5] and not reloading and predicted_ammo > 0 and now - last_fire >= 120
	if shot:
		last_fire = now
		predicted_ammo -= 1
	history.append({"seq":seq, "input":input, "shot":shot, "sent_ms":now})
	move(input)
	return shot

func set_stance(low: bool) -> void:
	crouching = low
	capsule.height = 1.1 if low else 1.8
	collider.position.y = capsule.height * 0.5

func move(v: Array) -> void:
	if crouching != v[7]:
		headroom.transform = Transform3D(Basis.IDENTITY, body.global_position + Vector3.UP * 1.3)
		if v[7] or body.get_world_3d().direct_space_state.intersect_shape(headroom, 1).is_empty():
			set_stance(v[7])
	var pace := 3.0 if crouching else (7.25 if v[9] and v[1] > 0.5 and not v[4] and not v[5] else 5.0)
	var s := sin(v[2])
	var c := cos(v[2])
	var velocity := Vector3(c*v[0] + s*v[1], 0, s*v[0] - c*v[1]) * pace
	if v[8] and grounded:
		vertical_speed = 5.5
	vertical_speed -= 9.8 * STEP
	velocity.y = vertical_speed
	var desired_y := body.position.y + velocity.y * STEP
	var collision := body.move_and_collide(velocity * STEP)
	if collision:
		body.move_and_collide(collision.get_remainder().slide(collision.get_normal()))
	grounded = vertical_speed < 0 and body.position.y > desired_y + 0.00001
	if grounded or (vertical_speed > 0 and body.position.y < desired_y - 0.00001):
		vertical_speed = 0.0
