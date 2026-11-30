extends RefCounted

static func add_floor(parent: Node) -> void:
	var floor_body := StaticBody3D.new()
	var floor_shape := BoxShape3D.new()
	floor_shape.size = Vector3(100, 1, 100)
	var collision := CollisionShape3D.new()
	collision.shape = floor_shape
	floor_body.add_child(collision)
	parent.add_child(floor_body)
	floor_body.position.y = -0.5
