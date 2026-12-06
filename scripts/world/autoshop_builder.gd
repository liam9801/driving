class_name AutoShopBuilder
extends RefCounted
## Five drive-in workshops at real Port Melbourne addresses. Each has an open
## two-bay workshop, a showroom, hoists, tyre racks, signage and a glowing
## forecourt trigger that opens the customisation studio.

static var SIDES: PackedFloat32Array = PackedFloat32Array([-1.0, 1.0])
static var TRIPLE: PackedFloat32Array = PackedFloat32Array([-1.0, 0.0, 1.0])
const FLOOR := Color(0.55, 0.55, 0.54)
const WALL := Color(0.8, 0.8, 0.78)
const ACCENT_TRIM := Color(0.2, 0.21, 0.23)


func build(world: WorldBuilder) -> void:
	for shop in world.shops:
		_build(world, shop)


func _build(world: WorldBuilder, shop: Dictionary) -> void:
	var pos: Vector2 = shop["pos"]
	var entrance: Vector2 = shop["entrance"]
	var to_street := entrance - pos
	if to_street.length_squared() < 0.01:
		to_street = Vector2(0, 1)
	to_street = to_street.normalized()
	var yaw_face := atan2(to_street.x, to_street.y)
	var basis := Basis(Vector3.UP, yaw_face)
	var fwd := Vector3(to_street.x, 0, to_street.y)
	var right := Vector3(fwd.z, 0, -fwd.x)
	var accent: Color = shop["accent"]
	var kit := world.kit_at(pos)
	var origin := Vector3(pos.x, 0.0, pos.y)

	# Forecourt: wide concrete apron between the building and the street.
	var apron := origin + fwd * 13.0
	kit.add_box("concrete", Vector3(apron.x, 0.04, apron.z), Vector3(30, 0.08, 16), FLOOR)
	for i in 6:
		var stripe := apron + fwd * 6.0 + right * (float(i) - 2.5) * 4.0
		kit.add_box("marking", Vector3(stripe.x, 0.09, stripe.z),
			Vector3(0.16, 0.02, 5.0), Color(0.92, 0.92, 0.88))

	# Workshop shell: back wall, two side walls, roof; the front is open.
	var hall := origin - fwd * 1.0
	var wall_h := 7.0
	var hall_w := 30.0
	var hall_d := 22.0
	# Floor slab and interior floor paint.
	kit.add_box("concrete", Vector3(hall.x, 0.05, hall.z), Vector3(hall_w, 0.1, hall_d), FLOOR.darkened(0.06))
	# Back wall
	var back := hall - fwd * (hall_d * 0.5)
	kit.add_box_basis("render", Vector3(back.x, wall_h * 0.5, back.z),
		Vector3(hall_w, wall_h, 0.5), WALL, Basis(Vector3.UP, yaw_face))
	# Side walls
	for s in SIDES:
		var side := hall + right * (s * hall_w * 0.5)
		kit.add_box_basis("render", Vector3(side.x, wall_h * 0.5, side.z),
			Vector3(0.5, wall_h, hall_d), WALL.darkened(0.05), Basis(Vector3.UP, yaw_face))
	# Roof
	kit.add_box_basis("roof", Vector3(hall.x, wall_h + 0.25, hall.z),
		Vector3(hall_w + 1.2, 0.5, hall_d + 1.2), Color(0.44, 0.46, 0.48), Basis(Vector3.UP, yaw_face))
	# Front fascia with the shop's name and accent band.
	var front := hall + fwd * (hall_d * 0.5)
	kit.add_box_basis("render", Vector3(front.x, wall_h - 0.6, front.z),
		Vector3(hall_w + 0.6, 1.6, 0.6), WALL, Basis(Vector3.UP, yaw_face))
	kit.add_box_basis("emissive", Vector3(front.x, wall_h - 1.5, front.z) + fwd * 0.35,
		Vector3(hall_w + 0.4, 0.34, 0.1), accent, Basis(Vector3.UP, yaw_face))
	# Structural columns either side of the two open bays.
	for x in TRIPLE:
		var col := front + right * (x * 9.5)
		kit.add_box_basis("darkmetal", Vector3(col.x, wall_h * 0.5, col.z), Vector3(0.55, wall_h, 0.55),
			ACCENT_TRIM, Basis(Vector3.UP, yaw_face))

	# Two in-ground hoists, a wheel rack, oil drums and a tool bench.
	for bay in 2:
		var hoist := hall - fwd * 2.0 + right * (float(bay) * 10.0 - 5.0)
		for p in SIDES:
			kit.add_box_basis("darkmetal", Vector3(hoist.x, 0.9, hoist.z) + right * (p * 1.5),
				Vector3(0.32, 1.8, 0.32), Color(0.28, 0.3, 0.34), Basis(Vector3.UP, yaw_face))
			kit.add_box_basis("metal", Vector3(hoist.x, 1.75, hoist.z) + right * (p * 0.75),
				Vector3(1.5, 0.16, 0.22), Color(0.62, 0.64, 0.66), Basis(Vector3.UP, yaw_face))
		kit.add_box_basis("marking_yellow", Vector3(hoist.x, 0.1, hoist.z), Vector3(3.0, 0.02, 5.6),
			Color(0.95, 0.8, 0.2), Basis(Vector3.UP, yaw_face))
		# Work light over the bay
		kit.add_box_basis("emissive", Vector3(hoist.x, wall_h - 0.8, hoist.z), Vector3(2.6, 0.14, 0.7),
			Color(1.0, 0.96, 0.86), Basis(Vector3.UP, yaw_face))

	var rack := hall - fwd * 7.0 + right * 12.0
	for i in 3:
		kit.add_box_basis("metal", Vector3(rack.x, 0.6 + float(i) * 0.9, rack.z), Vector3(3.2, 0.12, 0.8),
			Color(0.6, 0.62, 0.64), Basis(Vector3.UP, yaw_face))
	for i in 5:
		var tyre := Vector3(rack.x - 1.2 + float(i) * 0.6, 0.95, rack.z)
		kit.add_cylinder("darkmetal", tyre, 0.34, 0.34, 0.24, Color(0.12, 0.12, 0.13), 10)
	var bench := hall - fwd * 8.0 - right * 12.5
	kit.add_box_basis("timber", Vector3(bench.x, 0.9, bench.z), Vector3(3.0, 0.16, 1.0),
		Color(0.5, 0.4, 0.32), Basis(Vector3.UP, yaw_face))
	kit.add_box_basis("darkmetal", Vector3(bench.x, 1.35, bench.z) - right * 0.9, Vector3(0.5, 0.7, 0.6),
		Color(0.3, 0.32, 0.36), Basis(Vector3.UP, yaw_face))
	for i in 3:
		kit.add_cylinder("rust", Vector3(bench.x + 1.0 + float(i) * 0.35, 0.0, bench.z + 0.8),
			0.28, 0.28, 0.9, Color(0.55, 0.32, 0.16), 8)

	# Showroom glazing on the street end.
	var show := origin + fwd * 4.5 + right * 11.5
	kit.add_box_basis("glass", Vector3(show.x, 2.6, show.z), Vector3(7.0, 4.4, 0.25),
		Color(0.4, 0.55, 0.66, 0.6), Basis(Vector3.UP, yaw_face))
	kit.add_box_basis("trim", Vector3(show.x, 4.9, show.z), Vector3(7.4, 0.5, 0.4),
		accent, Basis(Vector3.UP, yaw_face))

	# Interior light pools so the bay reads as a real workshop at night.
	for bay2 in 2:
		var lp := hall - fwd * 1.0 + right * (float(bay2) * 10.0 - 5.0) + Vector3(0, 5.4, 0)
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.95, 0.86)
		light.light_energy = 2.2
		light.omni_range = 16.0
		light.omni_attenuation = 1.2
		light.shadow_enabled = false
		light.position = lp
		world.add_child(light)

	# Signboard with the shop's name, readable from the street.
	var sign_pos := front + fwd * 0.5 + Vector3(0, wall_h + 0.9, 0)
	kit.add_box_basis("darkmetal", sign_pos, Vector3(14.0, 2.2, 0.35), ACCENT_TRIM,
		Basis(Vector3.UP, yaw_face))
	var label := Label3D.new()
	label.text = str(shop["name"])
	label.font_size = 96
	label.pixel_size = 0.0075
	label.outline_size = 12
	label.modulate = Color(1, 1, 1)
	label.outline_modulate = Color(0.05, 0.05, 0.06)
	label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	label.position = sign_pos + fwd * 0.22
	label.rotation.y = yaw_face
	label.no_depth_test = false
	world.add_child(label)
	var sub := Label3D.new()
	sub.text = str(shop["specialty"])
	sub.font_size = 48
	sub.pixel_size = 0.006
	sub.modulate = accent.lightened(0.35)
	sub.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	sub.position = sign_pos + fwd * 0.23 - Vector3(0, 0.75, 0)
	sub.rotation.y = yaw_face
	world.add_child(sub)

	# Colliders: back and sides only, so you can drive into the bays.
	world.add_collider(Vector3(back.x, wall_h * 0.5, back.z), Vector3(hall_w, wall_h, 0.5),
		Basis(Vector3.UP, yaw_face))
	for s in SIDES:
		var side2 := hall + right * (s * hall_w * 0.5)
		world.add_collider(Vector3(side2.x, wall_h * 0.5, side2.z), Vector3(0.5, wall_h, hall_d),
			Basis(Vector3.UP, yaw_face))

	# A parked demo car in the showroom, plus a wall of wheels.
	_wheel_wall(kit, hall - fwd * 9.0 + right * 13.4, basis)

	# Trigger: you drive onto the apron and the studio opens.
	var trigger := Area3D.new()
	trigger.name = "ShopTrigger_%s" % shop["id"]
	trigger.collision_layer = 0
	trigger.collision_mask = 2
	trigger.monitoring = true
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(26.0, 5.0, 14.0)
	shape.shape = box
	trigger.add_child(shape)
	trigger.position = apron + Vector3(0, 2.0, 0)
	trigger.rotation.y = yaw_face
	world.add_child(trigger)
	shop["trigger"] = trigger
	# Where the car gets parked for the orbit view, and where it comes back out.
	shop["bay_transform"] = Transform3D(Basis(Vector3.UP, yaw_face + PI),
		hall - fwd * 2.0 + Vector3(0, 0.05, 0))
	shop["exit_transform"] = Transform3D(Basis(Vector3.UP, yaw_face + PI),
		apron + fwd * 5.0 + Vector3(0, 0.05, 0))


func _wheel_wall(kit: MeshKit, at: Vector3, basis: Basis) -> void:
	kit.xform = Transform3D(basis, at)
	for i in 4:
		for j in 2:
			var p := Vector3(-1.4 + float(i) * 0.95, 1.2 + float(j) * 1.0, 0)
			kit.add_cylinder("darkmetal", p, 0.34, 0.34, 0.22, Color(0.14, 0.14, 0.15), 10)
	kit.xform = Transform3D.IDENTITY
