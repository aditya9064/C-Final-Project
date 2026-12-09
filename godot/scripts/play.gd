extends Node3D
## Play scene: Koushik's arena + a first-person player + the C++ combat code.
##
## LOCAL PROTOTYPE (not the final game). Godot does the drawing, the camera,
## walking with physics and the keyboard/mouse. Every combat decision -- who a
## shot hits, damage, cover blocking, the bots' patrol / sight / shooting --
## goes through the FireteamCombat node, which is fireteam_core (C++) loaded as
## a GDExtension (see godot/cpp/).
##
## Run:  <godot> --path godot res://scenes/play.tscn -- --preset performance
##
## Controls: WASD move, mouse look, left click fire, C crouch (hold),
##           R reload (or restart once you're dead),
##           Esc free the mouse (click to capture it again).

# Same scale as build_arena.gd and fireteam_core's Combat.hpp.
const STAND_EYE := 1.63
const CROUCH_EYE := 0.92
const BODY_HEIGHT := 1.80
const CROUCH_HEIGHT := 1.10
const FLOOR_TOP := 0.13          # top of the arena slab in build_arena.gd

const WALK_SPEED := 5.0
const CROUCH_SPEED := 2.0
const GRAVITY := 20.0
const MOUSE_SENSITIVITY := 0.0025
const PLAYER_HEALTH := 400       # more than 100 so you can watch the bots work
const BOT_SIGHT := 20.0          # metres (normal bots see 40 m)
const TEAL_SPAWN := Vector3(-18, 0.5, 0)

# Character models from the characters PR (#19).
const BOT_MODEL := "res://assets/models/characters/female_tailored.glb"   # orange team
const BOT_GUN := "res://assets/models/weapons/smg_orange.glb"
const PLAYER_GUN := "res://assets/models/weapons/smg_teal.glb"           # teal team
# How the gun sits in the character's right hand (worked out in the characters PR).
const GUN_IN_HAND := Vector3(-0.89, -94.88, -78.76)
const MUZZLE := Vector3(0.37, 0.012, 0.0)   # tip of the barrel in the gun model

const TRACER_RADIUS := 0.018     # bullets are thin cylinders, about 3.5 cm wide
const BULLET_LENGTH := 1.3       # each bullet is a short 1.3 m streak...
const BULLET_SPEED := 150.0      # ...flying at 150 m/s (just for looks;
                                 # the hit itself is instant, in C++)
const PLAYER_BULLET_COLOR := Color(1.0, 0.5, 0.0)   # orange
const HIT_MARKER_TIME := 0.25
const HURT_FLASH_TIME := 0.15

# Bot routes. Each reset, every bot gets a new random route through the
# whole arena (see _make_route). The arena is split into a grid of spots;
# a route hops between nearby open spots with nothing solid in between.
const BOT_COUNT := 2
const ROUTE_GRID := 2.5          # metres between grid spots
const ROUTE_HOPS := 30           # spots per route (it walks there and back)
const BOT_CLEARANCE := 0.5       # how far a bot keeps from walls and cover

var combat: Object = null        # the C++ FireteamCombat node
var arena                        # Koushik's arena (build_arena.gd); untyped so we can call its helpers
var player: CharacterBody3D
var player_shape: CapsuleShape3D
var player_collision: CollisionShape3D
var head: Node3D
var camera: Camera3D
var crouching := false

var bot_bodies: Array = []       # one mannequin per bot
var bot_labels: Array = []       # health / state text above each bot
var bot_anims: Array = []        # each bot's AnimationPlayer (or null)
var gun_model: Node3D            # the teal SMG held in front of the camera
var open_spots: Array = []       # grid spots (Vector2) a bot can stand on
var bots_pending := false        # spawn bots on the next physics frame
var shot_queued := false         # a click arrived while the gun wasn't ready

var last_player_health := 0
var hit_marker := 0.0
var hurt_flash := 0.0
var last_shot_text := ""

# TEMP DEBUG: why a click didn't fire. Remove once the bug is found.
var click_event_down := false    # left button seen through _input()
var time_since_fired := 0.0      # seconds since the rifle last fired
var debug_text := ""
var debug_timer := 0.0           # how long debug_text stays on screen

# HUD
var hud_status: Label
var hud_shot: Label
var hud_center: Label
var hud_help: Label
var hud_debug: Label
var hud_ammo: Label
var crosshair: Control           # crosshair.gd
var flash_rect: ColorRect


func _ready() -> void:
	arena = $Arena
	# Turn off the arena's free-fly inspection camera (its WASD / mouse code)
	# without editing build_arena.gd.
	arena.set_process(false)
	arena.set_process_unhandled_input(false)
	# Remove the arena's 5 scale-reference mannequins (the blocky figures).
	# They're all named "TEMP_Character" in build_arena.gd, but Godot renames
	# duplicates (to "@Node3D@1234" etc.), so only the first keeps the name.
	# The others are always added right after it, so remove the first one and
	# every plain Node3D straight after it (the arena's lights come next).
	var removing := false
	for child in arena.get_children():
		if str(child.name) == "TEMP_Character":
			removing = true
		elif child.get_class() != "Node3D":
			removing = false
		if removing:
			child.queue_free()

	if not ClassDB.class_exists("FireteamCombat"):
		push_error("FireteamCombat not found: build the C++ extension first (godot/cpp).")
		_build_hud()
		hud_center.text = "C++ extension not loaded.\nBuild godot/cpp first."
		return
	combat = ClassDB.instantiate("FireteamCombat")
	add_child(combat)

	_load_cover()
	_build_player()
	_build_hud()
	_reset()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# ---------- Setup ----------

# Gives the C++ combat code every solid box in the arena. The boxes come from
# the arena's own collision shapes (the same ones Koushik's cover tests use).
# CoverBox can't rotate, so shapes turned more than ~12 degrees off the axes
# (the curved sandbag arcs, the octagon's diagonal walls) are skipped.
func _load_cover() -> void:
	var added := 0
	var skipped := 0
	for body in _find_static_bodies(arena):
		for child in body.get_children():
			var cs := child as CollisionShape3D
			if cs == null or cs.shape == null:
				continue
			var xf: Transform3D = cs.global_transform
			var half := Vector3.ZERO
			var box_shape := cs.shape as BoxShape3D
			var cyl_shape := cs.shape as CylinderShape3D
			if box_shape != null:
				half = box_shape.size * 0.5
			elif cyl_shape != null:
				half = Vector3(cyl_shape.radius, cyl_shape.height * 0.5, cyl_shape.radius)
			else:
				continue
			# How far is this shape turned from the x/z axes?
			var angle := absf(atan2(xf.basis.x.z, xf.basis.x.x))
			var off := fmod(angle, PI / 2.0)
			off = minf(off, PI / 2.0 - off)
			if box_shape != null and off > deg_to_rad(12.0):
				skipped += 1
				continue
			var box := _world_box(xf, half)
			if box[1].y < 0.3:
				continue  # floor slab / safety floor, not cover
			var center: Vector3 = (box[0] + box[1]) * 0.5
			if absf(center.x) > 22.5 or absf(center.z) > 18.5:
				continue  # outside the arena walls (trees etc.)
			combat.add_cover(box[0], box[1])
			added += 1
	print("PLAY: gave %d cover boxes to C++ combat (skipped %d rotated)" % [added, skipped])


func _find_static_bodies(node: Node) -> Array:
	var found: Array = []
	for child in node.get_children():
		if child is StaticBody3D:
			found.append(child)
		found.append_array(_find_static_bodies(child))
	return found


# The smallest axis-aligned box around a (possibly slightly turned) shape.
func _world_box(xf: Transform3D, half: Vector3) -> Array:
	var lo := Vector3(INF, INF, INF)
	var hi := Vector3(-INF, -INF, -INF)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var p: Vector3 = xf * Vector3(half.x * sx, half.y * sy, half.z * sz)
				lo = lo.min(p)
				hi = hi.max(p)
	return [lo, hi]


func _build_player() -> void:
	player = CharacterBody3D.new()
	player_collision = CollisionShape3D.new()
	player_shape = CapsuleShape3D.new()
	player_shape.radius = 0.3
	player_shape.height = BODY_HEIGHT
	player_collision.shape = player_shape
	player_collision.position.y = BODY_HEIGHT * 0.5
	player.add_child(player_collision)

	head = Node3D.new()
	head.position.y = STAND_EYE - FLOOR_TOP
	player.add_child(head)
	camera = Camera3D.new()
	camera.fov = 75
	camera.near = 0.05
	head.add_child(camera)
	add_child(player)
	camera.make_current()

	# First person, so you don't see your own body, just your gun in the
	# bottom right. The gun model's barrel points along +x; turning it 90
	# degrees makes it point where the camera looks (-z).
	gun_model = (load(PLAYER_GUN) as PackedScene).instantiate() as Node3D
	gun_model.position = Vector3(0.2, -0.2, -0.3)
	gun_model.rotation_degrees = Vector3(0, 90, 0)
	camera.add_child(gun_model)


# Makes one orange operator holding an orange SMG (same setup as the
# characters PR's preview scene). The model is already about 1.86 m tall.
func _make_bot_body() -> Node3D:
	var body := (load(BOT_MODEL) as PackedScene).instantiate() as Node3D
	add_child(body)
	var skeleton := _find_node(body, "Skeleton3D") as Skeleton3D
	if skeleton != null:
		var hand := BoneAttachment3D.new()
		hand.bone_name = "hand_r"
		skeleton.add_child(hand)
		var gun := (load(BOT_GUN) as PackedScene).instantiate() as Node3D
		gun.rotation_degrees = GUN_IN_HAND
		hand.add_child(gun)
	return body


# Finds the first node of a given class inside `node` (searches children too).
func _find_node(node: Node, cls: String) -> Node:
	if node.get_class() == cls:
		return node
	for child in node.get_children():
		var found := _find_node(child, cls)
		if found != null:
			return found
	return null


# Plays an animation on bot i, unless it's already the one playing.
func _play_bot_anim(i: int, anim_name: String) -> void:
	var anims: AnimationPlayer = bot_anims[i]
	if anims == null or not anims.has_animation(anim_name):
		return
	if anims.assigned_animation != anim_name:
		anims.play(anim_name)


func _reset() -> void:
	combat.clear_entities()
	combat.spawn_player(Vector2(TEAL_SPAWN.x, TEAL_SPAWN.z), PLAYER_HEALTH)
	player.global_position = TEAL_SPAWN
	player.rotation.y = -PI / 2.0     # face +x, toward the orange side
	head.rotation.x = 0.0
	player.velocity = Vector3.ZERO

	for body in bot_bodies:
		body.queue_free()
	for label in bot_labels:
		label.queue_free()
	bot_bodies.clear()
	bot_labels.clear()
	bot_anims.clear()
	# Routes are checked with Godot's physics, which is only safe to use
	# during a physics frame, so the bots get added in _physics_process.
	bots_pending = true
	last_player_health = combat.get_player_health()
	last_shot_text = ""
	shot_queued = false


func _spawn_bots() -> void:
	if open_spots.is_empty():
		_find_open_spots()
	for n in BOT_COUNT:
		var route := _make_route()
		if route.size() < 2:
			push_warning("PLAY: couldn't make a bot route")
			continue
		combat.add_bot(route[0], route, BOT_SIGHT)
		var body := _make_bot_body()
		bot_bodies.append(body)
		bot_anims.append(_find_node(body, "AnimationPlayer"))
		var label := Label3D.new()
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.font_size = 48
		label.pixel_size = 0.005
		label.outline_size = 12
		label.no_depth_test = false
		add_child(label)
		bot_labels.append(label)
		print("PLAY: bot %d route has %d stops" % [n, route.size()])
	print("PLAY: reset -- player %d HP, %d bots" % [last_player_health, combat.get_bot_count()])


# ---------- Bot routes ----------

# A sphere-shaped query, used to ask the physics engine "is anything solid
# here?". It ignores the player's own body.
func _make_query(radius: float) -> PhysicsShapeQueryParameters3D:
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.exclude = [player.get_rid()]
	return query


# Makes the list of grid spots inside the arena with nothing solid around
# them (at knee and chest height). Done once; the arena never changes.
func _find_open_spots() -> void:
	var space := player.get_world_3d().direct_space_state
	var query := _make_query(BOT_CLEARANCE)
	var x := -20.0
	while x <= 20.0:
		var z := -16.0
		while z <= 16.0:
			var free := true
			for height in [FLOOR_TOP + 0.65, FLOOR_TOP + 1.4]:
				query.transform = Transform3D(Basis(), Vector3(x, height, z))
				if not space.intersect_shape(query, 1).is_empty():
					free = false
			# Keep away from the player's spawn so bots don't camp it.
			if free and Vector2(x, z).distance_to(Vector2(TEAL_SPAWN.x, TEAL_SPAWN.z)) > 6.0:
				open_spots.append(Vector2(x, z))
			z += ROUTE_GRID
		x += ROUTE_GRID
	print("PLAY: %d open spots for bot routes" % open_spots.size())


# True if a bot can walk in a straight line from a to b without touching
# anything solid (slides a sphere along the line at waist height).
func _path_clear(a: Vector2, b: Vector2) -> bool:
	var space := player.get_world_3d().direct_space_state
	var query := _make_query(BOT_CLEARANCE * 0.8)
	query.transform = Transform3D(Basis(), Vector3(a.x, FLOOR_TOP + 0.9, a.y))
	query.motion = Vector3(b.x - a.x, 0, b.y - a.y)
	var result := space.cast_motion(query)
	return result[0] >= 1.0       # 1.0 = got all the way without hitting


# A random route: start on the orange side, then keep hopping to a nearby
# open spot it can walk straight to, preferring spots it hasn't been to.
# Then the route comes back the same way, so the loop is always walkable.
func _make_route() -> PackedVector2Array:
	var starts: Array = []
	for spot in open_spots:
		if spot.x > 6.0:
			starts.append(spot)
	if starts.is_empty():
		return PackedVector2Array()
	var route: Array = [starts.pick_random()]
	for hop in ROUTE_HOPS:
		var here: Vector2 = route[route.size() - 1]
		var fresh: Array = []      # nearby spots not on the route yet
		var visited: Array = []    # nearby spots already on the route
		for spot in open_spots:
			var d := here.distance_to(spot)
			if d < 2.0 or d > 7.0 or not _path_clear(here, spot):
				continue
			if spot in route:
				visited.append(spot)
			else:
				fresh.append(spot)
		if not fresh.is_empty():
			route.append(fresh.pick_random())
		elif not visited.is_empty():
			route.append(visited.pick_random())
		else:
			break                  # boxed in; stop here
	# Walk back the same way (without repeating the two ends).
	var back := route.duplicate()
	back.reverse()
	route.append_array(back.slice(1, back.size() - 1))
	return PackedVector2Array(route)


# ---------- Input ----------

# TEMP DEBUG: _input() sees the click before anything else can eat it,
# so we can tell "the click never arrived" apart from "it arrived but
# the gun didn't fire".
func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		click_event_down = event.pressed
		if event.pressed and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			shot_queued = true

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		player.rotate_y(-event.relative.x * MOUSE_SENSITIVITY)
		head.rotation.x = clampf(head.rotation.x - event.relative.y * MOUSE_SENSITIVITY,
				deg_to_rad(-85), deg_to_rad(85))
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif event.keycode == KEY_R and combat != null:
			# Same key as the real game's reload. Once you're dead it restarts.
			if combat.is_player_alive():
				combat.player_reload()
			else:
				_reset()
	elif event is InputEventMouseButton and event.pressed:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# ---------- Every physics frame ----------

func _physics_process(delta: float) -> void:
	if combat == null:
		return
	if bots_pending:
		bots_pending = false
		_spawn_bots()
	var alive: bool = combat.is_player_alive()

	# --- Movement (Godot physics, stand-in for Koushik's Player) ---
	_update_crouch()
	var input := Vector2.ZERO
	if alive:
		if Input.is_key_pressed(KEY_W): input.y -= 1
		if Input.is_key_pressed(KEY_S): input.y += 1
		if Input.is_key_pressed(KEY_A): input.x -= 1
		if Input.is_key_pressed(KEY_D): input.x += 1
	var dir := (player.transform.basis * Vector3(input.x, 0, input.y)).normalized()
	var speed := CROUCH_SPEED if crouching else WALK_SPEED
	player.velocity.x = dir.x * speed
	player.velocity.z = dir.z * speed
	if not player.is_on_floor():
		player.velocity.y -= GRAVITY * delta
	player.move_and_slide()

	combat.set_player_position(Vector2(player.global_position.x, player.global_position.z))

	# --- Shooting (C++ hit detection) ---
	var mouse_captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	var button_held := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	time_since_fired += delta
	var fired := false
	# A quick click while the gun was still cooling down is remembered
	# (shot_queued) and fired as soon as the gun is ready, instead of lost.
	if combat.is_player_reloading():
		shot_queued = false
	if alive and mouse_captured and (button_held or shot_queued):
		var eye := camera.global_position
		var aim := -camera.global_transform.basis.z
		var result: Dictionary = combat.player_fire(eye, aim)
		if result["fired"]:
			fired = true
			shot_queued = false
			time_since_fired = 0.0
			_on_player_shot(result)
	_debug_click(alive, mouse_captured, button_held, fired)

	# --- Bots move, look and shoot (C++) ---
	combat.step(delta)

	# The bots' shots happen inside C++, so notice them by our health dropping.
	var health: int = combat.get_player_health()
	if health < last_player_health:
		hurt_flash = HURT_FLASH_TIME
		var shooter := _closest_engaging_bot()
		if shooter != -1:
			var anims: AnimationPlayer = bot_anims[shooter]
			if anims != null and anims.has_animation("fire"):
				anims.play("fire")       # back to aiming when it finishes
			var p: Vector2 = combat.get_bot_position(shooter)
			_spawn_tracer(Vector3(p.x, STAND_EYE, p.y),
					player.global_position + Vector3(0, 1.2, 0), Color(1, 0.15, 0.1))
		print("PLAY: bot hit you -> %d HP" % health)
		if health <= 0:
			print("PLAY: you died")
	last_player_health = health

	_update_bots()


# TEMP DEBUG: if you're clicking and the gun hasn't fired for longer than
# a normal cooldown (0.25 s), show which check stopped it.
func _debug_click(alive: bool, captured: bool, held: bool, fired: bool) -> void:
	if not (held or click_event_down) or fired or time_since_fired < 0.4:
		return
	var reason := ""
	if not held:
		reason = "button not seen as held (event says down)"
	elif not click_event_down:
		reason = "event says button is up but Input says held"
	elif not captured:
		reason = "mouse not captured"
	elif not alive:
		reason = "C++ says you are dead (HP %d)" % combat.get_player_health()
	elif combat.is_player_reloading() or combat.get_player_ammo() <= 0:
		return   # reloading is normal, not a bug
	else:
		reason = "rifle cooldown not finishing"
	var text := "NOT FIRING: %s  (%.1f s since last shot, HP %d)" % [
			reason, time_since_fired, combat.get_player_health()]
	if text != debug_text or debug_timer < 1.5:
		print("PLAY DEBUG: " + text)
	debug_text = text
	debug_timer = 2.0


func _update_crouch() -> void:
	var want: bool = Input.is_key_pressed(KEY_C) and combat.is_player_alive()
	if want == crouching:
		return
	crouching = want
	var h := CROUCH_HEIGHT if crouching else BODY_HEIGHT
	player_shape.height = h
	player_collision.position.y = h * 0.5
	head.position.y = (CROUCH_EYE if crouching else STAND_EYE) - FLOOR_TOP


func _on_player_shot(result: Dictionary) -> void:
	var kind: String = result["result"]
	var color := PLAYER_BULLET_COLOR
	var gun: Vector3 = gun_model.global_transform * MUZZLE   # start at the barrel tip
	_spawn_tracer(gun, result["end"], color)
	crosshair.kick_shot()
	if kind == "hit":
		crosshair.hit()
		var bot: int = result["bot"]
		hit_marker = HIT_MARKER_TIME
		last_shot_text = "HIT  -%d" % result["damage"]
		print("PLAY: HIT bot %d -> %d HP" % [bot, combat.get_bot_health(bot)])
	elif kind == "blocked":
		last_shot_text = "BLOCKED by cover"
	else:
		last_shot_text = "MISS"


func _closest_engaging_bot() -> int:
	var best := -1
	var best_dist := INF
	var me := Vector2(player.global_position.x, player.global_position.z)
	for i in combat.get_bot_count():
		if combat.is_bot_engaging(i):
			var d: float = me.distance_to(combat.get_bot_position(i))
			if d < best_dist:
				best = i
				best_dist = d
	return best


# Moves each mannequin to where C++ says its bot is.
func _update_bots() -> void:
	var me := Vector2(player.global_position.x, player.global_position.z)
	for i in combat.get_bot_count():
		var body: Node3D = bot_bodies[i]
		var label: Label3D = bot_labels[i]
		var p: Vector2 = combat.get_bot_position(i)
		var old := Vector2(body.global_position.x, body.global_position.z)
		var hp: int = combat.get_bot_health(i)
		body.global_position = Vector3(p.x, FLOOR_TOP, p.y)

		# Face you when engaging, else face where it's walking.
		var face := Vector2.ZERO
		if combat.is_bot_engaging(i):
			face = me - p
		elif p.distance_to(old) > 0.001:
			face = p - old
		if face.length() > 0.001:
			body.rotation.y = atan2(face.x, face.y)   # the model faces +z

		if hp <= 0:
			_play_bot_anim(i, "death")      # plays once, then stays down
			label.text = "DOWN"
			label.modulate = Color(0.6, 0.6, 0.6)
		elif combat.is_bot_engaging(i):
			# Aim, unless the shooting animation is still playing.
			var anims: AnimationPlayer = bot_anims[i]
			if anims == null or anims.current_animation != "fire":
				_play_bot_anim(i, "aim_idle")
			label.text = "BOT  %d HP  ENGAGE" % hp
			label.modulate = Color(1, 0.3, 0.25)
		else:
			_play_bot_anim(i, "walk")
			label.text = "BOT  %d HP  patrol" % hp
			label.modulate = Color(0.5, 0.75, 1)
		label.global_position = Vector3(p.x, FLOOR_TOP + BODY_HEIGHT + 0.45, p.y)


# ---------- Effects and HUD ----------

# Draws a bullet: a short thin cylinder that flies from `from` to `to`.
func _spawn_tracer(from: Vector3, to: Vector3, color: Color) -> void:
	var length := from.distance_to(to)
	if length < 0.01:
		return
	var streak := minf(BULLET_LENGTH, length)
	var mesh := CylinderMesh.new()
	mesh.top_radius = TRACER_RADIUS
	mesh.bottom_radius = TRACER_RADIUS
	mesh.height = streak
	mesh.radial_segments = 6
	mesh.rings = 1
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	var bullet := MeshInstance3D.new()
	bullet.mesh = mesh
	bullet.material_override = mat
	bullet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bullet)
	# A CylinderMesh stands upright (along y), so turn its y axis to point
	# along the shot. Its position is its centre, so it starts half a streak
	# in front of the gun and stops half a streak before the target.
	var dir := (to - from) / length
	if absf(dir.y) < 0.999:
		bullet.global_basis = Basis(Quaternion(Vector3.UP, dir))
	bullet.global_position = from + dir * (streak * 0.5)
	var end := to - dir * (streak * 0.5)
	var travel_time := maxf(length / BULLET_SPEED, 0.03)
	var tween := bullet.create_tween()
	tween.tween_property(bullet, "global_position", end, travel_time)
	tween.tween_callback(bullet.queue_free)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	flash_rect = ColorRect.new()
	flash_rect.color = Color(1, 0, 0, 0.0)
	flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(flash_rect)

	hud_status = _make_label(layer, 26, Vector2(16, 10))
	hud_shot = _make_label(layer, 24, Vector2(16, 48))
	hud_debug = _make_label(layer, 22, Vector2(16, 84))   # TEMP DEBUG
	hud_debug.modulate = Color(1, 0.5, 1)
	# Bottom-left help line.
	hud_help = _make_label(layer, 18, Vector2.ZERO)
	_pin(hud_help, Vector2(0, 1), Vector2(0, 1), Vector2(16, -40), Vector2(900, -10))
	hud_help.text = "WASD move   mouse look   click fire   C crouch   R reload / restart   Esc free mouse"

	# Ammo, bottom-right corner.
	hud_ammo = _make_label(layer, 34, Vector2.ZERO)
	_pin(hud_ammo, Vector2(1, 1), Vector2(1, 1), Vector2(-320, -64), Vector2(-20, -16))
	hud_ammo.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	# Big message across the middle of the screen.
	hud_center = _make_label(layer, 40, Vector2.ZERO)
	_pin(hud_center, Vector2(0, 0.5), Vector2(1, 0.5), Vector2(0, -170), Vector2(0, -110))
	hud_center.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# Crosshair (its own script, crosshair.gd): spreads when you move or
	# fire, and flashes a red hit marker when a shot hits.
	crosshair = load("res://scripts/crosshair.gd").new()
	layer.add_child(crosshair)


# Places a Control using anchors (0..1 of the screen) plus pixel offsets.
func _pin(c: Control, anchor_tl: Vector2, anchor_br: Vector2, off_tl: Vector2, off_br: Vector2) -> void:
	c.anchor_left = anchor_tl.x
	c.anchor_top = anchor_tl.y
	c.anchor_right = anchor_br.x
	c.anchor_bottom = anchor_br.y
	c.offset_left = off_tl.x
	c.offset_top = off_tl.y
	c.offset_right = off_br.x
	c.offset_bottom = off_br.y


func _make_label(layer: CanvasLayer, size: int, pos: Vector2) -> Label:
	var label := Label.new()
	label.position = pos
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 8)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(label)
	return label


func _process(delta: float) -> void:
	if combat == null:
		return
	if hit_marker > 0.0: hit_marker -= delta
	if hurt_flash > 0.0: hurt_flash -= delta
	if debug_timer > 0.0: debug_timer -= delta
	hud_debug.text = debug_text if debug_timer > 0.0 else ""

	var walking := Vector2(player.velocity.x, player.velocity.z).length() > 0.5
	crosshair.moving = walking and player.is_on_floor()
	flash_rect.color = Color(1, 0, 0, 0.28 if hurt_flash > 0.0 else 0.0)

	var alive_bots := 0
	for i in combat.get_bot_count():
		if combat.get_bot_health(i) > 0:
			alive_bots += 1
	hud_status.text = "You: %d HP%s      Bots left: %d / %d" % [
			combat.get_player_health(), "  (CROUCHING)" if crouching else "",
			alive_bots, combat.get_bot_count()]
	hud_shot.text = ("Last shot: " + last_shot_text) if last_shot_text != "" else ""

	var ammo: int = combat.get_player_ammo()
	if combat.is_player_reloading():
		hud_ammo.text = "RELOADING..."
		hud_ammo.modulate = Color(1, 0.75, 0.2)
	else:
		hud_ammo.text = "AMMO  %d / %d" % [ammo, combat.get_magazine_size()]
		# Turn red when the magazine is almost empty.
		hud_ammo.modulate = Color(1, 0.3, 0.25) if ammo <= 5 else Color.WHITE
	hud_shot.modulate = Color(1, 0.9, 0.2) if hit_marker > 0.0 else Color.WHITE

	if not combat.is_player_alive():
		hud_center.text = "You died - press R"
		hud_center.modulate = Color(1, 0.25, 0.2)
	elif alive_bots == 0:
		hud_center.text = "All bots down - press R"
		hud_center.modulate = Color(1, 0.9, 0.2)
	else:
		hud_center.text = ""
