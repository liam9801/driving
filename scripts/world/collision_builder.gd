class_name CollisionBuilder
extends RefCounted
## Collects simple boxes and emits one StaticBody3D holding every box shape.
## One body with hundreds of shapes is far cheaper on iPad than hundreds of
## bodies, and the vehicle raycasts hit the same world every frame.

var boxes: Array[Dictionary] = []


func add_box(center: Vector3, size: Vector3, basis: Basis = Basis.IDENTITY) -> void:
	if size.x < 0.02 or size.y < 0.02 or size.z < 0.02:
		return
	boxes.append({"c": center, "s": size, "b": basis})


func add_ground(center: Vector3, size: Vector3) -> void:
	boxes.append({"c": center, "s": size, "b": Basis.IDENTITY})


func build(parent: Node3D, body_name: String = "WorldCollision") -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = body_name
	body.collision_layer = 1
	body.collision_mask = 0
	for entry in boxes:
		var shape := BoxShape3D.new()
		shape.size = entry["s"]
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.transform = Transform3D(entry["b"], entry["c"])
		body.add_child(cs)
	parent.add_child(body)
	boxes.clear()
	return body
