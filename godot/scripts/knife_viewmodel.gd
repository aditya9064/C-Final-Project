extends Node3D
## First-person knife, built from simple boxes so it needs no model file.
## It sits in the lower right of the screen, like the rifle does.

const REST_POSITION := Vector3(0.24, -0.22, -0.42)
const REST_ROTATION := Vector3(deg_to_rad(-12.0), deg_to_rad(8.0), deg_to_rad(-20.0))
# These match Knife::kSwingCooldown and Player::kSwitchSeconds in the C++ code,
# so the animation plays when the server really lets the player attack.
const SWING_SECONDS := 0.6
const DRAW_SECONDS := 0.35
# How far the knife moves and turns at the middle of a swing.
const SWING_REACH := Vector3(-0.12, 0.04, -0.18)
const SWING_TURN := Vector3(deg_to_rad(-35.0), deg_to_rad(25.0), 0.0)

var blade: MeshInstance3D
var guard: MeshInstance3D
var handle: MeshInstance3D
var swing_left := 0.0
var draw_left := 0.0
var was_visible := false
var swing_sound := AudioStreamPlayer.new()


func _init() -> void:
	name = "KnifeViewmodel"
	var parts := build_parts(self, false)
	blade = parts[0]
	guard = parts[1]
	handle = parts[2]
	position = REST_POSITION
	rotation = REST_ROTATION
	swing_sound.stream = make_whoosh()
	swing_sound.volume_db = -10
	add_child(swing_sound)


# Starts a swing. Returns false if the knife is still busy.
func swing() -> bool:
	if not visible or swing_left > 0.0 or draw_left > 0.0:
		return false
	swing_left = SWING_SECONDS
	if swing_sound.is_inside_tree():
		swing_sound.play()
	return true


# Builds a short "whoosh": random noise, smoothed so it sounds soft,
# getting louder and then quieter again.
static func make_whoosh() -> AudioStreamWAV:
	var rate := 22050
	var count := int(rate * 0.22)
	var noise := RandomNumberGenerator.new()
	noise.seed = 7
	var data := PackedByteArray()
	data.resize(count * 2)
	var smooth := 0.0
	for i in range(count):
		smooth = smooth * 0.82 + noise.randf_range(-1.0, 1.0) * 0.18
		var loudness := sin(PI * float(i) / count)
		var sample := int(clampf(smooth * loudness * 2.5, -1.0, 1.0) * 32767.0)
		data.encode_s16(i * 2, sample)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = data
	return wav


func _process(delta: float) -> void:
	# Each time the knife comes out it needs the draw time before it can swing.
	if visible and not was_visible:
		draw_left = DRAW_SECONDS
	was_visible = visible
	if not visible:
		swing_left = 0.0
	draw_left = maxf(draw_left - delta, 0.0)
	swing_left = maxf(swing_left - delta, 0.0)
	# progress goes 0 -> 1 over the swing; sin() pushes the knife out and back.
	var progress := 1.0 - swing_left / SWING_SECONDS
	var push := sin(progress * PI) if swing_left > 0.0 else 0.0
	position = REST_POSITION + SWING_REACH * push
	rotation = REST_ROTATION + SWING_TURN * push


# True when the local player is alive and holding the knife.
# Older sessions (1v1) do not send knife_out, so they always get the rifle.
static func knife_showing(state: Dictionary, alive: bool) -> bool:
	if not alive:
		return false
	var player: Dictionary = state.players[state.local_player_id - 1]
	return player.get("knife_out", false)


# Adds the blade, guard and handle to parent. The blade points along -Z.
# The first-person knife turns shadows off; knives other players hold keep them.
static func build_parts(parent: Node3D, shadows: bool) -> Array[MeshInstance3D]:
	var parts: Array[MeshInstance3D] = []
	parts.append(_make_part(parent, Vector3(0.018, 0.006, 0.20), Vector3(0, 0, -0.13), Color(0.78, 0.8, 0.82), 0.9))
	parts.append(_make_part(parent, Vector3(0.06, 0.016, 0.016), Vector3(0, 0, -0.025), Color(0.2, 0.2, 0.22), 0.6))
	parts.append(_make_part(parent, Vector3(0.026, 0.026, 0.11), Vector3(0, 0, 0.04), Color(0.16, 0.11, 0.07), 0.0))
	if not shadows:
		for part in parts:
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return parts


# A knife for another player's hand. It goes on the same hand bone as their
# rifle. In that bone's space +Y points forward along the rifle and +Z is the
# rifle's "up", so the blade points to +Y with its sharp edge facing down.
static func make_held_knife() -> Node3D:
	var knife := Node3D.new()
	knife.name = "HeldKnife"
	build_parts(knife, true)
	knife.basis = Basis(Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(0, -1, 0))
	# Slightly bigger than real life so it can be seen from across the yard.
	knife.scale = Vector3.ONE * 1.4
	knife.position = Vector3(0, 0.05, 0)
	return knife


# Makes one box of the knife. size is the box size in metres and
# offset is where it sits along the knife.
static func _make_part(parent: Node3D, size: Vector3, offset: Vector3, color: Color, shine: float) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size
	var paint := StandardMaterial3D.new()
	paint.albedo_color = color
	paint.metallic = shine
	paint.roughness = 0.35 if shine > 0.5 else 0.8
	box.material = paint
	var part := MeshInstance3D.new()
	part.mesh = box
	part.position = offset
	parent.add_child(part)
	return part
