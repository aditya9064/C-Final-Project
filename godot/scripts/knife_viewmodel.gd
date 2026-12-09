extends Node3D
## First-person knife, built from simple boxes so it needs no model file.
## It sits in the lower right of the screen, like the rifle does.

const REST_POSITION := Vector3(0.24, -0.22, -0.42)
const REST_ROTATION := Vector3(deg_to_rad(-12.0), deg_to_rad(8.0), deg_to_rad(-20.0))

var blade: MeshInstance3D
var guard: MeshInstance3D
var handle: MeshInstance3D


func _init() -> void:
	name = "KnifeViewmodel"
	blade = _make_part(Vector3(0.018, 0.006, 0.20), Vector3(0, 0, -0.13), Color(0.78, 0.8, 0.82), 0.9)
	guard = _make_part(Vector3(0.06, 0.016, 0.016), Vector3(0, 0, -0.025), Color(0.2, 0.2, 0.22), 0.6)
	handle = _make_part(Vector3(0.026, 0.026, 0.11), Vector3(0, 0, 0.04), Color(0.16, 0.11, 0.07), 0.0)
	position = REST_POSITION
	rotation = REST_ROTATION


# True when the local player is alive and holding the knife.
# Older sessions (1v1) do not send knife_out, so they always get the rifle.
static func knife_showing(state: Dictionary, alive: bool) -> bool:
	if not alive:
		return false
	var player: Dictionary = state.players[state.local_player_id - 1]
	return player.get("knife_out", false)


# Makes one box of the knife. size is the box size in metres and
# offset is where it sits along the knife.
func _make_part(size: Vector3, offset: Vector3, color: Color, shine: float) -> MeshInstance3D:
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
	# The knife is drawn on top of the camera, so it should not cast shadows on the world.
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part)
	return part
