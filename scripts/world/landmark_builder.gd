class_name LandmarkBuilder
extends RefCounted
## Station Pier, Princes Pier, the foreshore, the ovals and the marina — the
## landmarks that tell you at a glance you are in Port Melbourne rather than in
## any other bayside suburb.

static var SIDES: PackedFloat32Array = PackedFloat32Array([-1.0, 1.0])
static var TRIPLE: PackedFloat32Array = PackedFloat32Array([-1.0, 0.0, 1.0])
const DECK := Color(0.5, 0.47, 0.42)
const PILE := Color(0.32, 0.3, 0.28)
const STEEL := Color(0.46, 0.48, 0.5)


func build(world: WorldBuilder) -> void:
	await _pier(world, "Princes Pier", 30.0, 250.0, true)
	await _pier(world, "Station Pier", 62.0, 300.0, false)
	await _marina(world)
	await _ovals(world)
	_town_hall_clock(world)
	_beach_detail(world)


func _landmark_pos(world: WorldBuilder, name: String) -> Vector2:
	for lm in PortMelbourneData.landmarks():
		var n: String = lm["name"]
		if n == name:
			return lm["pos"] as Vector2
	for lm in PortMelbourneData.landmarks():
		var n: String = lm["name"]
		if n.to_lower().contains(name.to_lower()):
			return lm["pos"] as Vector2
	for anchor in PortMelbourneData.LANDMARK_ANCHORS:
		if str(anchor["n"]) == name:
			return PortMelbourneData.to_world(float(anchor["lat"]), float(anchor["lon"]))
	return Vector2.ZERO


func _pier(world: WorldBuilder, name: String, width: float, length: float, heritage: bool) -> void:
	var p := _landmark_pos(world, name)
	if p == Vector2.ZERO:
		return
	var kit := world.kit_at(p)
	# The piers run out from the shore toward the bay (+Z is seaward here).
	var start := Vector3(p.x, 0.0, p.y - 40.0)
	var end := start + Vector3(0.0, 0.0, length)
	var mid := (start + end) * 0.5
	kit.add_box("timber", Vector3(mid.x, 0.85, mid.z), Vector3(width, 0.5, length), DECK)
	# Deck planks: dark joint lines so the timber reads at speed.
	var planks := int(length / 3.0)
	for i in planks:
		if i % 2 == 0:
			continue
		var z := start.z + float(i) * 3.0
		kit.add_box("darkmetal", Vector3(p.x, 1.11, z), Vector3(width, 0.02, 0.12), Color(0.34, 0.31, 0.28))
	# Piles and cross bracing.
	var rows := int(length / 9.0)
	var cols := maxi(2, int(width / 9.0))
	for r in rows:
		var z := start.z + float(r) * 9.0
		for c in cols + 1:
			var x := p.x - width * 0.5 + float(c) * (width / float(cols))
			kit.add_cylinder("bark", Vector3(x, -6.0, z), 0.42, 0.36, 7.2, PILE, 7)
	## Bollards along both edges.
	var n_b := int(length / 14.0)
	for i in n_b:
		var z := start.z + 6.0 + float(i) * 14.0
		for s in SIDES:
			var x := p.x + s * (width * 0.5 - 1.2)
			kit.add_cylinder("darkmetal", Vector3(x, 1.1, z), 0.28, 0.24, 0.55, Color(0.22, 0.22, 0.24), 8)
	# Railings.
	for s in SIDES:
		var x := p.x + s * (width * 0.5 - 0.4)
		kit.add_beam("metal", Vector3(x, 2.0, start.z), Vector3(x, 2.0, end.z), 0.07, STEEL)
		kit.add_beam("metal", Vector3(x, 1.5, start.z), Vector3(x, 1.5, end.z), 0.05, STEEL)
		var posts := int(length / 4.0)
		for i in posts:
			var z := start.z + float(i) * 4.0
			kit.add_box("metal", Vector3(x, 1.7, z), Vector3(0.07, 1.2, 0.07), STEEL)

	if heritage:
		# Princes Pier's gatehouse and the stumps of the old sheds.
		var g := start + Vector3(0.0, 0.0, 18.0)
		kit.add_box("brick", Vector3(g.x, 3.4, g.z), Vector3(18, 6.4, 12), Color(0.72, 0.62, 0.48))
		kit.add_box("trim", Vector3(g.x, 6.8, g.z), Vector3(19.4, 0.7, 13.4), Color(0.9, 0.87, 0.8))
		kit.add_roof_hip("roof", Vector3(g.x, 7.1, g.z), Vector2(19.4, 13.4), 9.0, Color(0.36, 0.37, 0.39), 0.5)
		for i in 3:
			var z2 := start.z + 70.0 + float(i) * 42.0
			for s in SIDES:
				kit.add_box("bark", Vector3(p.x + s * width * 0.3, 4.0, z2), Vector3(0.5, 6.0, 0.5), PILE)
	else:
		# Station Pier: cruise terminal, gangway and flag masts.
		var t := start + Vector3(0.0, 0.0, 90.0)
		kit.add_box("render", Vector3(t.x, 5.0, t.z), Vector3(width * 0.55, 10.0, 62.0), Color(0.9, 0.9, 0.87))
		kit.add_box("glass", Vector3(t.x, 5.2, t.z + 31.2), Vector3(width * 0.5, 7.0, 0.3), Color(0.4, 0.55, 0.65, 0.65))
		kit.add_box("metal", Vector3(t.x, 10.6, t.z), Vector3(width * 0.6, 1.2, 66.0), Color(0.72, 0.74, 0.76))
		for s in SIDES:
			var f := start + Vector3(s * width * 0.4, 0.0, 24.0)
			kit.add_cylinder("metal", Vector3(f.x, 1.0, f.z), 0.12, 0.08, 12.0, STEEL, 6)
			kit.add_box("emissive", Vector3(f.x, 13.0, f.z), Vector3(0.2, 0.2, 0.2), Color(1, 0.9, 0.7))


func _marina(world: WorldBuilder) -> void:
	var p := _landmark_pos(world, "Beacon Cove")
	if p == Vector2.ZERO:
		p = Vector2(560, 1320)
	var kit := world.kit_at(p)
	# Pontoon with fingers and a row of moored yachts.
	for i in 4:
		var z := p.y + 30.0 + float(i) * 16.0
		kit.add_box("timber", Vector3(p.x, 0.6, z), Vector3(46, 0.35, 2.2), Color(0.56, 0.52, 0.45))
		for j in 2:
			var bx := p.x - 16.0 + float(j) * 32.0 + float(i % 2) * 6.0
			_boat(kit, Vector3(bx, 0.0, z + 5.0), float(i + j) * 1.7)
	for i in 4:
		kit.add_cylinder("bark", Vector3(p.x - 23.0 + float(i) * 15.0, -2.0, p.y + 30.0), 0.28, 0.28, 5.0, PILE, 6)


func _boat(kit: MeshKit, at: Vector3, yaw: float) -> void:
	var previous := kit.xform
	kit.xform = Transform3D(Basis(Vector3.UP, yaw), at)
	# Hull as a tapered box plus a cabin and mast.
	kit.add_box("trim", Vector3(0, 0.55, 0), Vector3(2.2, 0.9, 6.4), Color(0.92, 0.92, 0.9))
	kit.add_box("trim", Vector3(0, 0.28, 3.0), Vector3(1.4, 0.55, 1.2), Color(0.9, 0.9, 0.88))
	kit.add_box("glass", Vector3(0, 1.15, 0.4), Vector3(1.6, 0.5, 2.0), Color(0.4, 0.5, 0.58, 0.6))
	kit.add_cylinder("metal", Vector3(0, 1.0, -1.2), 0.06, 0.05, 8.5, Color(0.8, 0.82, 0.84), 5)
	kit.add_box("fabric", Vector3(0, 1.9, -1.2), Vector3(0.06, 4.6, 2.4), Color(0.95, 0.95, 0.92))
	kit.add_box("darkmetal", Vector3(0, 0.4, 0.0), Vector3(2.3, 0.1, 0.4), Color(0.2, 0.2, 0.22))
	kit.xform = previous


func _ovals(world: WorldBuilder) -> void:
	for name in ["JL Murphy Reserve", "North Port Oval", "Garden City Reserve"]:
		var p := _landmark_pos(world, name)
		if p == Vector2.ZERO:
			continue
		var kit := world.kit_at(p)
		var r := 62.0 if name != "Garden City Reserve" else 40.0
		kit.add_disc("grass", Vector3(p.x, 0.05, p.y), r, Color(0.31, 0.5, 0.26), 28)
		kit.add_ring("marking", Vector3(p.x, 0.07, p.y), r - 1.4, r - 1.0, Color(0.92, 0.92, 0.9), 32)
		kit.add_ring("marking", Vector3(p.x, 0.07, p.y), 8.6, 9.0, Color(0.92, 0.92, 0.9), 24)
		for s in SIDES:
			var gp := Vector3(p.x, 0.0, p.y + s * (r - 4.0))
			for post in [-1.0, 1.0]:
				kit.add_cylinder("trim", gp + Vector3(post * 3.0, 0.0, 0), 0.1, 0.09, 4.2,
					Color(0.95, 0.95, 0.92), 6)
			kit.add_box("trim", Vector3(gp.x, 4.2, gp.z), Vector3(6.2, 0.14, 0.14), Color(0.95, 0.95, 0.92))
		if name == "North Port Oval":
			var stand := Vector3(p.x - r - 8.0, 0.0, p.y)
			kit.add_box("concrete", Vector3(stand.x, 2.2, stand.z), Vector3(16, 4.4, 40), Color(0.72, 0.71, 0.68))
			kit.add_box("roof", Vector3(stand.x, 5.1, stand.z), Vector3(18, 0.4, 42), Color(0.4, 0.42, 0.44))
			for i in 8:
				kit.add_box("trim", Vector3(stand.x - 6.0, 1.0 + float(i) * 0.5, stand.z - 17.0 + float(i) * 4.9),
					Vector3(2.4, 0.14, 3.2), Color(0.85, 0.86, 0.88))
		else:
			var pav := Vector3(p.x + r * 0.7, 0.0, p.y - r * 0.7)
			kit.add_box("brick", Vector3(pav.x, 2.0, pav.z), Vector3(14, 4.0, 9), Color(0.72, 0.5, 0.4))
			kit.add_roof_gable("roof", Vector3(pav.x, 4.0, pav.z), Vector2(14, 9), 5.6, Color(0.42, 0.44, 0.46), 0.4, 0)


func _town_hall_clock(world: WorldBuilder) -> void:
	var p := _landmark_pos(world, "Port Melbourne Town Hall")
	if p == Vector2.ZERO:
		return
	var kit := world.kit_at(p)
	# Clock tower above the 1880s civic building.
	kit.add_box("render", Vector3(p.x, 13.0, p.y), Vector3(6.4, 12.0, 6.4), Color(0.93, 0.9, 0.82))
	kit.add_box("trim", Vector3(p.x, 19.2, p.y), Vector3(7.2, 0.6, 7.2), Color(0.96, 0.94, 0.88))
	kit.add_roof_hip("roof", Vector3(p.x, 19.5, p.y), Vector2(7.2, 7.2), 24.5, Color(0.36, 0.38, 0.4), 0.3)
	for f in 4:
		var yaw := TAU * float(f) / 4.0
		var dir := Vector3(sin(yaw), 0, cos(yaw))
		var face := Vector3(p.x, 17.2, p.y) + dir * 3.25
		var basis := Basis(Vector3.UP, yaw)
		kit.add_disc_oriented("sign", face, 1.15, Color(0.97, 0.96, 0.92), 20, basis)
		kit.add_box_basis("darkmetal", face + dir * 0.05 + Vector3(0, 0.25, 0), Vector3(0.09, 0.6, 0.03),
			Color(0.1, 0.1, 0.12), basis)
		kit.add_box_basis("darkmetal", face + dir * 0.05, Vector3(0.55, 0.09, 0.03),
			Color(0.1, 0.1, 0.12), basis)
	kit.add_cylinder("metal", Vector3(p.x, 24.4, p.y), 0.08, 0.05, 3.0, Color(0.72, 0.7, 0.6), 6)


func _beach_detail(world: WorldBuilder) -> void:
	var p := _landmark_pos(world, "Port Melbourne Beach")
	if p == Vector2.ZERO:
		return
	var kit := world.kit_at(p)
	# Life saving club and flags.
	var club := Vector3(p.x - 30.0, 0.0, p.y - 26.0)
	kit.add_box("render", Vector3(club.x, 2.4, club.z), Vector3(13, 4.8, 9), Color(0.93, 0.92, 0.88))
	kit.add_box("roof", Vector3(club.x, 4.9, club.z), Vector3(14, 0.4, 10), Color(0.5, 0.52, 0.55))
	kit.add_box("glass", Vector3(club.x, 2.4, club.z + 4.55), Vector3(10, 2.6, 0.2), Color(0.42, 0.55, 0.63, 0.65))
	for i in 2:
		var fp := Vector3(p.x + 18.0 + float(i) * 12.0, 0.0, p.y - 6.0)
		kit.add_cylinder("trim", fp, 0.07, 0.06, 7.0, Color(0.95, 0.95, 0.92), 6)
		kit.add_box("marking_yellow" if i == 0 else "emissive_red",
			fp + Vector3(0.55, 6.4, 0), Vector3(1.1, 0.75, 0.04), Color(0.9, 0.8, 0.2))
	# Beach access ramp and showers.
	for i in 3:
		var ap := Vector3(p.x - 50.0 + float(i) * 40.0, 0.0, p.y + 6.0)
		kit.add_box("concrete", ap, Vector3(4.0, 0.12, 12.0), Color(0.78, 0.74, 0.62))
