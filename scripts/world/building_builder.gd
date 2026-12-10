class_name BuildingBuilder
extends RefCounted
## Turns the 4,838 real Port Melbourne footprints into buildings with the
## suburb's own character: brick and weatherboard terraces with iron-lace
## verandas, rendered semis, Bay Street shopfronts with awnings, Beacon Cove
## apartment balconies, and Ingles/Plummer Street warehouses with roller doors.
##
## Everything is authored in a per-building local frame (x across the frontage,
## z along it) and stamped at the real footprint position and orientation.

static var SIDES: PackedFloat32Array = PackedFloat32Array([-1.0, 1.0])
static var TRIPLE: PackedFloat32Array = PackedFloat32Array([-1.0, 0.0, 1.0])
const PALETTE_BRICK: Array[Color] = [
	Color(0.62, 0.31, 0.22), Color(0.55, 0.26, 0.19), Color(0.68, 0.38, 0.27),
	Color(0.48, 0.22, 0.18), Color(0.72, 0.45, 0.34), Color(0.36, 0.35, 0.37),
]
const PALETTE_RENDER: Array[Color] = [
	Color(0.93, 0.91, 0.86), Color(0.88, 0.87, 0.83), Color(0.82, 0.84, 0.82),
	Color(0.95, 0.93, 0.88), Color(0.78, 0.82, 0.8), Color(0.9, 0.86, 0.78),
]
const PALETTE_BOARD: Array[Color] = [
	Color(0.88, 0.88, 0.85), Color(0.76, 0.8, 0.78), Color(0.66, 0.72, 0.74),
	Color(0.84, 0.8, 0.7), Color(0.72, 0.68, 0.6),
]
const PALETTE_ROOF: Array[Color] = [
	Color(0.52, 0.27, 0.21), Color(0.44, 0.2, 0.16), Color(0.34, 0.35, 0.36),
	Color(0.28, 0.3, 0.32), Color(0.55, 0.47, 0.42), Color(0.4, 0.42, 0.44),
]
const PALETTE_INDUSTRIAL: Array[Color] = [
	Color(0.66, 0.67, 0.68), Color(0.55, 0.57, 0.59), Color(0.74, 0.72, 0.66),
	Color(0.6, 0.55, 0.5), Color(0.5, 0.53, 0.56),
]
const AWNING_COLORS: Array[Color] = [
	Color(0.72, 0.16, 0.15), Color(0.12, 0.32, 0.52), Color(0.16, 0.42, 0.28),
	Color(0.85, 0.62, 0.15), Color(0.3, 0.3, 0.32),
]
const GLASS: Color = Color(0.34, 0.45, 0.52)
const GLASS_LIT: Color = Color(0.78, 0.68, 0.45)
const FRAME: Color = Color(0.96, 0.96, 0.94)
const TRIM_DARK: Color = Color(0.2, 0.2, 0.22)


func build(world: WorldBuilder) -> void:
	var buildings := PortMelbourneData.buildings()
	var shops := world.shops
	var shop_positions: Array[Vector2] = []
	for s in shops:
		shop_positions.append(s["pos"] as Vector2)
	var count := 0
	for i in buildings.size():
		var b: Dictionary = buildings[i]
		var c: Vector2 = b["centroid"]
		var skip := false
		for sp in shop_positions:
			if c.distance_squared_to(sp) < 30.0 * 30.0:
				skip = true
				break
		if skip:
			continue
		_build_one(world, b, i)
		count += 1
		if count % 55 == 0:
			await world.budget()
	print("[BuildingBuilder] %d buildings" % count)


func _build_one(world: WorldBuilder, b: Dictionary, seed_index: int) -> void:
	var poly: PackedVector2Array = b["poly"]
	if poly.size() < 3:
		return
	var centroid: Vector2 = b["centroid"]
	var obb := _obb(poly, centroid)
	if obb["size"].x < 1.4 or obb["size"].y < 1.4:
		return
	var kit := world.kit_at(centroid)
	var yaw: float = obb["yaw"]
	var basis := Basis(Vector3.UP, -yaw)
	kit.xform = Transform3D(basis, Vector3(centroid.x, 0.0, centroid.y))
	# Facade life: a hint of grime at the base and a few percent variation per
	# face, so a brick wall is not one flat slab of colour.
	kit.ground_shade = 0.22
	kit.shade_height = 2.4
	kit.shade_jitter = 0.05

	var size: Vector2 = obb["size"]
	var height: float = clampf(float(b["height"]), 2.4, 48.0)
	var style: String = b["style"]
	# Everything east of the original 3207 survey (South Melbourne, Albert Park)
	# is built at a lighter level of detail: the shell, roof and a readable
	# facade still read at speed, without tripling the iPad's triangle budget.
	var detail: bool = centroid.x < 2150.0 and centroid.y < 2100.0
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(seed_index) + str(b.get("house", "")) + str(b.get("street", "")))

	var local_poly := PackedVector2Array()
	var inv_basis := basis.inverse()
	for p in poly:
		var rel := Vector3(p.x - centroid.x, 0.0, p.y - centroid.y)
		var rotated: Vector3 = inv_basis * rel
		local_poly.append(Vector2(rotated.x, rotated.z))

	var street_dir_local := _facade_direction(centroid, basis)
	var fac := _facade(local_poly, size, street_dir_local)

	var wall_col := _wall_color(style, rng)
	var roof_col := PALETTE_ROOF[rng.randi_range(0, PALETTE_ROOF.size() - 1)]
	var wall_height := height

	match style:
		"warehouse", "outbuilding":
			wall_height = height
			wall_col = PALETTE_INDUSTRIAL[rng.randi_range(0, PALETTE_INDUSTRIAL.size() - 1)]
			roof_col = Color(0.42, 0.44, 0.46)
		"civic":
			wall_col = PALETTE_RENDER[rng.randi_range(0, PALETTE_RENDER.size() - 1)]
		"apartment":
			wall_col = PALETTE_RENDER[rng.randi_range(0, PALETTE_RENDER.size() - 1)]
		"shop", "tower":
			wall_col = PALETTE_BRICK[rng.randi_range(0, PALETTE_BRICK.size() - 1)] \
				if rng.randf() < 0.55 else PALETTE_RENDER[rng.randi_range(0, PALETTE_RENDER.size() - 1)]
		_:
			pass

	var roof_rise := 0.0
	if style in ["house", "terrace", "semidetached", "civic"]:
		roof_rise = clampf(minf(size.x, size.y) * 0.28, 0.9, 2.3)
		wall_height = maxf(2.4, height - roof_rise)

	# Main shell.
	kit.add_extruded_polygon("brick", local_poly, 0.0, wall_height, wall_col, "roof", roof_col)

	# Cornice band, which most of Port Melbourne's older stock has.
	if detail and style in ["house", "terrace", "semidetached", "shop", "civic"]:
		kit.add_box("trim", Vector3(0, wall_height - 0.18, 0), Vector3(size.x + 0.28, 0.34, size.y + 0.28),
			wall_col.lightened(0.16))

	match style:
		"warehouse", "outbuilding":
			_warehouse(kit, b, size, wall_height, wall_col, roof_col, rng, fac, detail)
		"apartment", "tower":
			_apartment(kit, size, wall_height, wall_col, roof_col, rng, fac, style, detail)
		"shop":
			_shop(kit, size, wall_height, wall_col, roof_col, rng, fac, detail)
			_house_roof(kit, size, wall_height, roof_rise, roof_col)
		"civic":
			_civic(kit, size, wall_height, roof_col, rng, fac, detail)
			if roof_rise > 0.0:
				kit.add_roof_hip("roof", Vector3(0, wall_height, 0), size, wall_height + roof_rise, roof_col, 0.6)
		_:
			_house_roof(kit, size, wall_height, roof_rise, roof_col)
			if detail:
				_residential(kit, b, size, wall_height, wall_col, rng, fac, style)
			else:
				_simple_front(kit, size, wall_height, wall_col, fac, style, rng)

	if detail and style not in ["warehouse", "outbuilding"]:
		_facade_relief(kit, size, wall_height, wall_col, fac, style)
	if detail:
		_roof_details(kit, size, wall_height, roof_rise, style, roof_col, rng)

	# Collider (one box per building) and the front fence's collider.
	var world_center := Vector3(centroid.x, height * 0.5, centroid.y)
	world.add_collider(world_center, Vector3(size.x, height, size.y), basis)
	kit.xform = Transform3D.IDENTITY
	kit.ground_shade = 0.0
	kit.shade_jitter = 0.0


## Cheap facade for the outer districts: windows and a door, no veranda, fence,
## chimney or driveway clutter.
func _simple_front(kit: MeshKit, size: Vector2, wall_height: float, wall_col: Color,
		fac: Dictionary, style: String, rng: RandomNumberGenerator) -> void:
	var normal := _facade_normal(fac)
	var right := _facade_right(fac)
	var frontage: float = size.y if int(fac["axis"]) == 0 else size.x
	var floors: int = clampi(int(round(wall_height / 3.0)), 1, 3)
	var storey_h: float = wall_height / float(floors)
	for f in floors:
		var y: float = float(f) * storey_h + storey_h * 0.55
		if y > wall_height - 0.5:
			continue
		var cols: int = 2 if frontage > 5.0 else 1
		for c in cols:
			var t: float = 0.0 if cols == 1 else (float(c) / float(cols - 1)) * 2.0 - 1.0
			var o := _facade_point(size, fac, t * frontage * 0.3, y)
			_window(kit, o, right, Vector3.UP, normal, 1.1, 1.55, 1, 1, wall_col, GLASS, rng)
	if style == "shop":
		var sf := _facade_point(size, fac, 0.0, 1.4)
		_panel(kit, sf + normal * 0.03, right, Vector3.UP, frontage * 0.7, 2.3, normal, GLASS, "glass")
		var aw := _facade_point(size, fac, 0.0, 3.0) + normal * 1.0
		kit.add_box_basis("fabric", aw, Vector3(2.0 if int(fac["axis"]) == 0 else frontage * 0.8,
			0.12, frontage * 0.8 if int(fac["axis"]) == 0 else 2.0),
			Color(0.7, 0.3, 0.22), Basis(right, Vector3.UP, normal))
	else:
		var dp := _facade_point(size, fac, -frontage * 0.28, 1.05)
		_door(kit, dp, right, normal, 0.95, 2.1)


## Gutter, fascia, downpipes and party-wall pilasters: the small relief details
## that stop a frontage reading as a flat coloured rectangle. Roughly 70 extra
## triangles per building, only in the walk-up-and-look district.
func _facade_relief(kit: MeshKit, size: Vector2, wall_height: float, wall_col: Color,
		fac: Dictionary, style: String) -> void:
	var normal := _facade_normal(fac)
	var right := _facade_right(fac)
	var frontage: float = size.y if int(fac["axis"]) == 0 else size.x
	if frontage < 2.6:
		return
	var base := _facade_point(size, fac, 0.0, 0.0)
	var metal := Color(0.30, 0.31, 0.33)
	var a := base + right * (-frontage * 0.5) + normal * 0.04
	var b := base + right * (frontage * 0.5) + normal * 0.04
	# Fascia board under the eave and the gutter sitting on it.
	kit.add_beam("trim", Vector3(a.x, wall_height - 0.12, a.z), Vector3(b.x, wall_height - 0.12, b.z),
		0.20, wall_col.lightened(0.12), 0.07)
	kit.add_beam("metal", Vector3(a.x, wall_height + 0.02, a.z) + normal * 0.10,
		Vector3(b.x, wall_height + 0.02, b.z) + normal * 0.10, 0.13, metal, 0.11)
	# Downpipes at each end of the frontage.
	for side in SIDES:
		var p := base + right * (side * frontage * 0.46) + normal * 0.11
		kit.add_cylinder("metal", Vector3(p.x, 0.0, p.z), 0.055, 0.055,
			maxf(wall_height - 0.25, 2.0), metal.darkened(0.1), 5, Vector3.UP, false)
	# Terraces read as separate houses because of the party-wall strips.
	if style in ["terrace", "semidetached"]:
		for side in SIDES:
			var c := base + right * (side * frontage * 0.47) + normal * 0.05
			kit.add_box_basis("brick", Vector3(c.x, wall_height * 0.5, c.z),
				Vector3(0.16, wall_height, 0.16), wall_col.lightened(0.05),
				Basis(right, Vector3.UP, normal))
	# A string course between floors on two-storey shopfronts and houses.
	if wall_height > 5.6 and style in ["house", "terrace", "shop", "semidetached"]:
		var y := 3.05
		kit.add_beam("trim", Vector3(a.x, y, a.z), Vector3(b.x, y, b.z), 0.10,
			wall_col.lightened(0.14), 0.07)


func _house_roof(kit: MeshKit, size: Vector2, wall_height: float, rise: float,
		roof_col: Color) -> void:
	if rise <= 0.01:
		kit.add_flat_roof("roof", Vector3(0, wall_height, 0), size, roof_col, 0.35, 0.3)
		return
	if absf(size.x - size.y) < 1.2:
		kit.add_roof_hip("roof", Vector3(0, wall_height, 0), size, wall_height + rise, roof_col, 0.45)
	elif absf(size.x - size.y) > 6.0:
		kit.add_roof_gable("roof", Vector3(0, wall_height, 0), size, wall_height + rise,
			roof_col, 0.45, 0 if size.y > size.x else 1)
	else:
		kit.add_roof_hip("roof", Vector3(0, wall_height, 0), size, wall_height + rise, roof_col, 0.45)


# ------------------------------------------------------------------ roof life

## Ridge capping, solar arrays, whirlybirds and TV aerials: what a real roof
## carries above the wall line. Only in the walk-up district, so the outer
## suburbs keep their cheap shells.
func _roof_details(kit: MeshKit, size: Vector2, wall_height: float, rise: float,
		style: String, roof_col: Color, rng: RandomNumberGenerator) -> void:
	if style in ["house", "terrace", "semidetached", "civic"] and rise > 0.05:
		_ridge_cap(kit, size, wall_height, rise, roof_col)
		return
	if style in ["warehouse", "outbuilding"]:
		return
	var deck := wall_height + 0.06
	if style == "shop":
		deck = wall_height + 0.75
	if rng.randf() < 0.42:
		_solar_array(kit, size, deck, rng)
	if rng.randf() < 0.45:
		_whirlybird(kit, size, deck, rng)
	if rng.randf() < 0.4:
		_aerial(kit, size, deck, rng)


func _ridge_cap(kit: MeshKit, size: Vector2, wall_height: float, rise: float,
		roof_col: Color) -> void:
	var hx: float = size.x * 0.5 + 0.45
	var hz: float = size.y * 0.5 + 0.45
	var y := wall_height + rise + 0.03
	var col := roof_col.darkened(0.22)
	var half := absf(hx - hz)
	if half < 0.1:
		kit.add_box("roof_tile", Vector3(0, y, 0), Vector3(0.44, 0.14, 0.44), col)
		return
	if hx > hz:
		kit.add_beam("roof_tile", Vector3(-half, y, 0), Vector3(half, y, 0), 0.26, col, 0.2)
	else:
		kit.add_beam("roof_tile", Vector3(0, y, -half), Vector3(0, y, half), 0.26, col, 0.2)


## Three by two tilted modules on a frame, facing north like a real install.
func _solar_array(kit: MeshKit, size: Vector2, deck: float, rng: RandomNumberGenerator) -> void:
	var origin := Vector3(rng.randf_range(-size.x * 0.22, size.x * 0.22), deck,
		rng.randf_range(-size.y * 0.22, size.y * 0.22))
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(-18.0))
	var panel := Color(0.1, 0.16, 0.25)
	for row in 2:
		for col in 3:
			var p := origin + Vector3(float(col) * 1.22 - 1.22, 0.0, float(row) * 0.98)
			kit.add_box_basis("darkmetal", p + Vector3(0, 0.2, 0), Vector3(1.16, 0.045, 0.9),
				panel, tilt)
			kit.add_box_basis("metal", p + Vector3(0, 0.09, 0), Vector3(1.2, 0.035, 0.94),
				Color(0.72, 0.74, 0.76), tilt)
	kit.add_beam("metal", origin + Vector3(-0.4, 0.0, -0.45),
		origin + Vector3(-0.4, 0.16, -0.45), 0.04, Color(0.55, 0.57, 0.59))
	kit.add_beam("metal", origin + Vector3(0.4, 0.0, -0.45),
		origin + Vector3(0.4, 0.16, -0.45), 0.04, Color(0.55, 0.57, 0.59))


func _whirlybird(kit: MeshKit, size: Vector2, deck: float, rng: RandomNumberGenerator) -> void:
	var p := Vector3(rng.randf_range(-size.x * 0.3, size.x * 0.3), deck,
		rng.randf_range(-size.y * 0.3, size.y * 0.3))
	var metal := Color(0.66, 0.68, 0.7)
	kit.add_cylinder("metal", p, 0.05, 0.05, 0.32, metal, 5, Vector3.UP, false)
	kit.add_cylinder("metal", p + Vector3(0, 0.32, 0), 0.2, 0.11, 0.24, metal, 6)
	kit.add_sphere("metal", p + Vector3(0, 0.58, 0), 0.13, metal, 2, 6)


func _aerial(kit: MeshKit, size: Vector2, deck: float, rng: RandomNumberGenerator) -> void:
	var p := Vector3(rng.randf_range(-size.x * 0.28, size.x * 0.28), deck,
		rng.randf_range(-size.y * 0.28, size.y * 0.28))
	var metal := Color(0.42, 0.44, 0.46)
	kit.add_cylinder("metal", p, 0.04, 0.03, 2.4, metal, 4, Vector3.UP, false)
	for i in 4:
		var y := 1.15 + float(i) * 0.24
		var half := 0.34 + float(i) * 0.1
		kit.add_beam("metal", p + Vector3(-half, y, 0), p + Vector3(half, y, 0), 0.018, metal)
	kit.add_beam("metal", p + Vector3(0, 1.0, -0.5), p + Vector3(0, 1.0, 0.5), 0.018, metal)


# ---------------------------------------------------------------- residential

func _residential(kit: MeshKit, b: Dictionary, size: Vector2, wall_height: float,
		wall_col: Color, rng: RandomNumberGenerator, fac: Dictionary, style: String) -> void:
	var is_terrace := style == "terrace" or style == "semidetached"
	var floors := maxi(1, int(round(wall_height / 3.0)))
	var frontage: float = size.y if int(fac["axis"]) == 0 else size.x
	var storey_h := wall_height / float(floors)

	# Chimney: brick stack with a terracotta pot, on the party wall for terraces.
	if rng.randf() < 0.9:
		var ch := Vector3(rng.randf_range(-size.x * 0.3, size.x * 0.3), wall_height + 0.4,
			size.y * 0.32)
		kit.add_box("brick", ch, Vector3(0.7, 1.9, 0.9), wall_col.darkened(0.12))
		kit.add_box("brick", ch + Vector3(0, 1.05, 0), Vector3(0.86, 0.16, 1.06), wall_col.darkened(0.2))
		for pot in 2:
			kit.add_cylinder("roof_tile", ch + Vector3(-0.18 + float(pot) * 0.36, 1.1, 0),
				0.09, 0.08, 0.34, Color(0.55, 0.28, 0.2), 4, Vector3.UP, false)

	# Front veranda for anything older than the 1970s.
	var veranda := rng.randf() < 0.82
	if veranda:
		_veranda(kit, size, storey_h, fac, frontage, rng, style)

	# Ground-floor windows and the front door.
	var cols_front := clampi(int(frontage / 2.7), 1, 4)
	for f in floors:
		var y := float(f) * storey_h + storey_h * 0.55
		if y > wall_height + 0.6:
			continue
		var span := frontage * 0.78
		for ci in cols_front:
			var t: float = 0.0 if cols_front == 1 else (float(ci) / float(cols_front - 1)) * 2.0 - 1.0
			if f == 0 and ci == 0 and not veranda:
				continue
			var along: float = t * span * 0.5
			var origin := _facade_point(size, fac, along, y)
			_window(kit, origin, _facade_right(fac), Vector3.UP, _facade_normal(fac),
				1.15, 1.7, 2, 2, wall_col, GLASS, rng)
	# Door
	if not veranda or rng.randf() < 0.55:
		var door_along := -frontage * 0.3
		var dp := _facade_point(size, fac, door_along, 1.05)
		_door(kit, dp, _facade_right(fac), _facade_normal(fac), 0.95, 2.1)
	else:
		var dp2 := _facade_point(size, fac, -frontage * 0.3, 1.05)
		_door(kit, dp2 + _facade_normal(fac) * 2.4, _facade_right(fac), _facade_normal(fac), 0.95, 2.1)
	# Electricity meter box and its conduit, on the street wall by the door.
	var meter := _facade_point(size, fac, frontage * 0.4, 1.35)
	kit.add_box_basis("metal", meter + _facade_normal(fac) * 0.07, Vector3(0.34, 0.46, 0.1),
		Color(0.72, 0.73, 0.7), Basis(_facade_right(fac), Vector3.UP, _facade_normal(fac)))
	kit.add_box_basis("metal", meter + _facade_normal(fac) * 0.05 + Vector3(0, 0.75, 0),
		Vector3(0.07, 1.5, 0.06), Color(0.62, 0.63, 0.6),
		Basis(_facade_right(fac), Vector3.UP, _facade_normal(fac)))

	# Side windows for detached houses (never for terrace rows on the boundary).
	if style == "house":
		for f in floors:
			var y2 := float(f) * storey_h + storey_h * 0.55
			if y2 > wall_height:
				continue
			for side in SIDES:
				var o := Vector3(side * (size.x * 0.5 + 0.01), y2, rng.randf_range(-size.y * 0.2, size.y * 0.2))
				_window(kit, o, Vector3(0, 0, 1) * -side, Vector3.UP, Vector3(side, 0, 0),
					1.0, 1.5, 2, 1, wall_col, GLASS, rng)

	# Front fence and garden on the street side.
	_frontage_works(kit, size, fac, frontage, rng, b)
	# Driveway down one side.
	var dw_along := frontage * 0.28
	var dw := _facade_point(size, fac, dw_along, -0.6)
	var outside := dw + _facade_normal(fac) * 2.2
	kit.add_box("concrete", Vector3(outside.x, 0.02, outside.z),
		Vector3(5.5 if int(fac["axis"]) == 0 else 2.6, 0.06, 2.6 if int(fac["axis"]) == 0 else 5.5),
		Color(0.62, 0.6, 0.57))


func _veranda(kit: MeshKit, size: Vector2, storey_h: float, fac: Dictionary,
		frontage: float, rng: RandomNumberGenerator, style: String) -> void:
	var depth := 2.5 if style != "terrace" else 2.2
	var normal := _facade_normal(fac)
	var right := _facade_right(fac)
	var base := _facade_point(size, fac, 0.0, 0.0) + normal * 0.05
	var floor_y := 0.2
	var post_h := minf(storey_h - 0.35, 2.75)
	# Deck slab
	var c := base + normal * (depth * 0.5)
	kit.add_box("timber", Vector3(c.x, floor_y * 0.5, c.z),
		Vector3(depth if int(fac["axis"]) == 0 else frontage * 0.94, 0.22,
			frontage * 0.94 if int(fac["axis"]) == 0 else depth),
		Color(0.55, 0.45, 0.36))
	# Lean-to roof
	var roof_c := base + normal * (depth * 0.52) + Vector3(0, post_h + 0.12, 0)
	var roof_basis := Basis(right, normal, Vector3.UP)
	var tilt := Basis(right, deg_to_rad(-9.0)) * roof_basis
	kit.add_box_basis("roof", roof_c, Vector3(depth + 0.5 if int(fac["axis"]) == 0 else frontage,
		0.12, frontage if int(fac["axis"]) == 0 else depth + 0.5),
		Color(0.44, 0.45, 0.47), tilt)
	# Posts, balustrade, lace
	var n_posts := maxi(2, int(frontage / 2.4))
	for i in n_posts + 1:
		var t: float = 0.0 if n_posts == 0 else float(i) / float(n_posts)
		var along: float = lerpf(-frontage * 0.44, frontage * 0.44, t)
		var p := base + right * along + normal * (depth - 0.1)
		kit.add_cylinder("trim", Vector3(p.x, 0.0, p.z), 0.075, 0.06, post_h,
			Color(0.95, 0.94, 0.9), 5, Vector3.UP, false)
	# Top rail and lace panel
	var rail_a := base + right * (-frontage * 0.46) + normal * (depth - 0.08)
	var rail_b := base + right * (frontage * 0.46) + normal * (depth - 0.08)
	kit.add_beam("trim", Vector3(rail_a.x, 0.92, rail_a.z), Vector3(rail_b.x, 0.92, rail_b.z),
		0.07, Color(0.95, 0.94, 0.9))
	kit.add_beam("trim", Vector3(rail_a.x, 0.95, rail_a.z), Vector3(rail_b.x, 0.95, rail_b.z),
		0.16, Color(0.9, 0.9, 0.86), 0.05)
	# Balustrade infill as a single lace panel (cheap, reads at any distance).
	var lace_a := base + right * (-frontage * 0.45) + normal * (depth - 0.08) + Vector3(0, 0.6, 0)
	_panel(kit, lace_a, right, Vector3.UP, frontage * 0.9, 0.55, normal,
		Color(0.93, 0.93, 0.9), "trim")


func _frontage_works(kit: MeshKit, size: Vector2, fac: Dictionary, frontage: float,
		rng: RandomNumberGenerator, b: Dictionary) -> void:
	var normal := _facade_normal(fac)
	var right := _facade_right(fac)
	var base := _facade_point(size, fac, 0.0, 0.0)
	var fence_d := 0.0
	var gp := _nearest_street_local(base)
	fence_d = clampf(gp.length(), 2.4, 7.0) - 1.4
	if fence_d < 1.6:
		return
	var fence_c := base + normal * fence_d
	var gate_gap := 0.9
	var gap_along := -frontage * 0.3
	var colour := Color(0.9, 0.9, 0.87) if rng.randf() < 0.6 else Color(0.32, 0.34, 0.36)
	var height := 1.05 if rng.randf() < 0.7 else 0.75
	# Two fence runs with a gate gap.
	for seg in 2:
		var from_a: float = -frontage * 0.48 if seg == 0 else gap_along + gate_gap
		var to_a: float = gap_along - gate_gap if seg == 0 else frontage * 0.48
		if to_a - from_a < 0.4:
			continue
		var a := fence_c + right * from_a
		var bb := fence_c + right * to_a
		kit.add_wall("timber", Vector3(a.x, 0.0, a.z), Vector3(bb.x, 0.0, bb.z), 0.12, height, colour)
		kit.add_beam("trim", Vector3(a.x, height, a.z), Vector3(bb.x, height, bb.z), 0.09, colour.lightened(0.1))
		var mid := (a + bb) * 0.5
		var run := right * (to_a - from_a)
		_panel(kit, Vector3(mid.x, height * 0.5, mid.z), run.normalized(), Vector3.UP,
			(to_a - from_a), height, normal, colour, "trim")
	# Letterbox and a shrub or two.
	var lb := fence_c + right * (gap_along - gate_gap - 0.6)
	kit.add_box("metal", Vector3(lb.x, 0.55, lb.z), Vector3(0.28, 1.1, 0.28), Color(0.7, 0.72, 0.74))
	var garden := base + normal * (fence_d * 0.55)
	var off := right * rng.randf_range(-frontage * 0.38, frontage * 0.38)
	var shrub := garden + off
	kit.add_sphere("foliage", Vector3(shrub.x, 0.45, shrub.z), rng.randf_range(0.4, 0.66),
		Color(0.28, 0.42, 0.24), 3, 5)


func _nearest_street_local(p: Vector3) -> Vector3:
	var nearest := PortMelbourneData.nearest_street_point(Vector2(p.x, p.z))
	return Vector3(nearest.x, 0, nearest.y) - p


# ------------------------------------------------------------------------ shops

func _shop(kit: MeshKit, size: Vector2, wall_height: float, wall_col: Color,
		roof_col: Color, rng: RandomNumberGenerator, fac: Dictionary, detail: bool = true) -> void:
	var normal := _facade_normal(fac)
	var right := _facade_right(fac)
	var frontage: float = size.y if int(fac["axis"]) == 0 else size.x
	var base := _facade_point(size, fac, 0.0, 0.0)
	# Ground-floor shopfront glass.
	var sf := _facade_point(size, fac, 0.0, 1.45)
	_panel(kit, sf + normal * 0.03, right, Vector3.UP, frontage * 0.86, 2.35, normal, GLASS.lightened(0.06), "glass")
	# Mullions + door.
	for i in 4:
		var along: float = lerpf(-frontage * 0.42, frontage * 0.42, float(i) / 3.0)
		var p := sf + right * along + normal * 0.06
		kit.add_box_basis("trim", Vector3(p.x, p.y, p.z), Vector3(0.07, 2.35, 0.07),
			Color(0.24, 0.24, 0.26), Basis(right, Vector3.UP, normal))
	# A step and a mat at the door, so the shopfront is entered, not painted on.
	kit.add_box("concrete", base + normal * 0.32 + Vector3(0, 0.05, 0),
		Vector3(1.8 if int(fac["axis"]) == 0 else 0.6, 0.1, 0.6 if int(fac["axis"]) == 0 else 1.8),
		Color(0.66, 0.64, 0.6))
	kit.add_box("darkmetal", base + normal * 0.36 + Vector3(0, 0.11, 0),
		Vector3(1.3 if int(fac["axis"]) == 0 else 0.5, 0.02, 0.5 if int(fac["axis"]) == 0 else 1.3),
		Color(0.18, 0.2, 0.21))
	# Awning over the footpath.
	var aw_col := AWNING_COLORS[rng.randi_range(0, AWNING_COLORS.size() - 1)]
	var aw_y := 3.05
	var aw_depth := 2.1
	var aw_c := base + normal * (aw_depth * 0.55) + Vector3(0, aw_y, 0)
	var aw_basis := Basis(right, Vector3.UP, normal)
	kit.add_box_basis("fabric", aw_c, Vector3(aw_depth + 0.2 if int(fac["axis"]) == 0 else frontage * 0.98,
			0.1, frontage * 0.98 if int(fac["axis"]) == 0 else aw_depth + 0.2), aw_col, aw_basis)
	# Awning fascia with a suggestion of lettering.
	var fascia_c := aw_c + normal * (aw_depth * 0.5) - Vector3(0, 0.16, 0)
	kit.add_box_basis("trim", fascia_c, Vector3(0.06 if int(fac["axis"]) == 0 else frontage * 0.98,
			0.34, frontage * 0.98 if int(fac["axis"]) == 0 else 0.06), aw_col.darkened(0.25), aw_basis)
	for i in (5 if detail else 0):
		var along2: float = lerpf(-frontage * 0.3, frontage * 0.3, float(i) / 4.0)
		var lp := fascia_c + right * along2 + normal * 0.04
		kit.add_box_basis("sign", Vector3(lp.x, lp.y, lp.z), Vector3(0.06 if int(fac["axis"]) == 0 else 0.5,
			0.14, 0.5 if int(fac["axis"]) == 0 else 0.06), Color(0.96, 0.95, 0.9), aw_basis)
	# Tie rods from the awning edge back to the wall, and downlights under it.
	for s in SIDES:
		var outer := aw_c + right * (frontage * 0.42 * s) + normal * (aw_depth * 0.45)
		var wall_pt := base + right * (frontage * 0.42 * s) + Vector3(0, aw_y + 0.3, 0) + normal * 0.05
		kit.add_beam("metal", outer, wall_pt, 0.03, Color(0.3, 0.31, 0.33))
	for i in (3 if detail else 0):
		var dl := aw_c + right * lerpf(-frontage * 0.32, frontage * 0.32, float(i) / 2.0) - Vector3(0, 0.07, 0) + normal * 0.1
		kit.add_disc_oriented("emissive", dl, 0.11, Color(1.0, 0.9, 0.7), 8, Basis(right, normal, -Vector3.UP))
	# Upper floors.
	var floors := int(maxf(1.0, wall_height / 3.3))
	for f in range(1, floors):
		var y := float(f) * 3.3 + 1.7
		if y > wall_height - 0.4:
			continue
		for ci in (3 if detail else 2):
			var t: float = float(ci) - 1.0
			var along3: float = t * frontage * 0.32
			var o := _facade_point(size, fac, along3, y)
			_window(kit, o, right, Vector3.UP, normal, 1.2, 1.75, 2, 2, wall_col, GLASS, rng)
	# Parapet.
	kit.add_box("brick", Vector3(0, wall_height + 0.35, 0), Vector3(size.x + 0.3, 0.7, size.y + 0.3),
		wall_col.lightened(0.1))


func _apartment(kit: MeshKit, size: Vector2, wall_height: float, wall_col: Color,
		roof_col: Color, rng: RandomNumberGenerator, fac: Dictionary, style: String,
		detail: bool = true) -> void:
	var normal := _facade_normal(fac)
	var right := _facade_right(fac)
	var frontage: float = size.y if int(fac["axis"]) == 0 else size.x
	var floors := clampi(int(wall_height / 3.1), 2, 18)
	var floor_h := wall_height / float(floors)
	var bays := clampi(int(frontage / 4.4), 1, 5 if detail else 2)
	for f in floors:
		var y := float(f) * floor_h
		for b in bays:
			var t: float = (float(b) + 0.5) / float(bays)
			var along: float = lerpf(-frontage * 0.44, frontage * 0.44, t)
			var o := _facade_point(size, fac, along, y + floor_h * 0.55)
			var lit := rng.randf() < 0.22
			_window(kit, o, right, Vector3.UP, normal, 1.35, 1.55, 2, 1, wall_col,
				GLASS_LIT if lit else GLASS, rng)
		# Concrete balcony slab + glass balustrade every floor on the front.
		if f < floors - 1 and frontage > 6.0:
			var slab_c := _facade_point(size, fac, 0.0, y + 0.12) + normal * 0.95
			kit.add_box("concrete", Vector3(slab_c.x, slab_c.y, slab_c.z),
				Vector3(1.9 if int(fac["axis"]) == 0 else frontage * 0.9, 0.14,
					frontage * 0.9 if int(fac["axis"]) == 0 else 1.9), Color(0.86, 0.86, 0.84))
			var rail_c := slab_c + Vector3(0, 0.55, 0) + normal * 0.85
			kit.add_box("glass", Vector3(rail_c.x, rail_c.y, rail_c.z),
				Vector3(0.06 if int(fac["axis"]) == 0 else frontage * 0.9, 1.0,
					frontage * 0.9 if int(fac["axis"]) == 0 else 0.06), Color(0.5, 0.62, 0.7, 0.5))
	# Flat roof + parapet + rooftop plant.
	kit.add_flat_roof("roof", Vector3(0, wall_height, 0), size, roof_col, 0.3, 0.9)
	for i in 3:
		var p := Vector3(rng.randf_range(-size.x * 0.3, size.x * 0.3), wall_height + 1.2,
			rng.randf_range(-size.y * 0.3, size.y * 0.3))
		kit.add_box("metal", p, Vector3(1.6, 0.9, 1.4), Color(0.68, 0.7, 0.72))
	# Entry canopy at street level.
	var entrance := _facade_point(size, fac, 0.0, 2.6) + normal * 1.1
	kit.add_box("glass", Vector3(entrance.x, entrance.y, entrance.z),
		Vector3(2.6 if int(fac["axis"]) == 0 else 4.0, 0.16, 4.0 if int(fac["axis"]) == 0 else 2.6),
		Color(0.42, 0.52, 0.6, 0.7))


func _warehouse(kit: MeshKit, b: Dictionary, size: Vector2, height: float,
		wall_col: Color, roof_col: Color, rng: RandomNumberGenerator, fac: Dictionary,
		detail: bool = true) -> void:
	var normal := _facade_normal(fac)
	var right := _facade_right(fac)
	var frontage: float = size.y if int(fac["axis"]) == 0 else size.x
	# Skillion / sawtooth roof.
	var rise := clampf(minf(size.x, size.y) * 0.12, 0.5, 2.4)
	kit.add_roof_gable("roof", Vector3(0, height, 0), size, height + rise, roof_col, 0.35,
		0 if size.y > size.x else 1)
	# Roller doors facing the street.
	var doors := clampi(int(frontage / 7.0), 1, 4 if detail else 2)
	for d in doors:
		var t: float = (float(d) + 0.5) / float(doors)
		var along: float = lerpf(-frontage * 0.42, frontage * 0.42, t)
		var o := _facade_point(size, fac, along, 2.2)
		_panel(kit, o + normal * 0.04, right, Vector3.UP, 3.4, 4.4, normal,
			Color(0.72, 0.74, 0.76), "metal")
		for slat in (7 if detail else 0):
			kit.add_box_basis("darkmetal", Vector3(o.x, 0.5 + float(slat) * 0.6, o.z) + normal * 0.07,
				Vector3(3.4 if int(fac["axis"]) == 0 else 0.05, 0.06, 0.05 if int(fac["axis"]) == 0 else 3.4),
				Color(0.4, 0.42, 0.44), Basis(right, Vector3.UP, normal))
	# Loading dock kerb and roof vents.
	kit.add_box("concrete", Vector3(0, 0.12, 0), Vector3(size.x + 1.2, 0.24, size.y + 1.2),
		Color(0.6, 0.59, 0.56))
	for v in rng.randi_range(1, 3):
		kit.add_box("metal", Vector3(rng.randf_range(-size.x * 0.3, size.x * 0.3), height + rise + 0.3,
			rng.randf_range(-size.y * 0.3, size.y * 0.3)), Vector3(1.2, 0.6, 1.2),
			Color(0.55, 0.57, 0.6))


func _civic(kit: MeshKit, size: Vector2, wall_height: float, roof_col: Color,
		rng: RandomNumberGenerator, fac: Dictionary, detail: bool = true) -> void:
	var normal := _facade_normal(fac)
	var right := _facade_right(fac)
	var frontage: float = size.y if int(fac["axis"]) == 0 else size.x
	# Portico with columns and steps.
	var base := _facade_point(size, fac, 0.0, 0.0)
	for i in 4:
		var along: float = lerpf(-frontage * 0.3, frontage * 0.3, float(i) / 3.0)
		var p := base + right * along + normal * 1.1
		kit.add_cylinder("trim", Vector3(p.x, 0.2, p.z), 0.24, 0.2, minf(wall_height - 0.8, 4.6),
			Color(0.95, 0.94, 0.9), 10)
	var porch := base + normal * 1.6 + Vector3(0, minf(wall_height - 0.6, 4.4), 0)
	kit.add_box("trim", Vector3(porch.x, porch.y, porch.z),
		Vector3(2.9 if int(fac["axis"]) == 0 else frontage * 0.8, 0.5,
			frontage * 0.8 if int(fac["axis"]) == 0 else 2.9), Color(0.94, 0.93, 0.89))
	for s in 3:
		kit.add_box("concrete", Vector3(base.x + normal.x * (float(s) * 0.5 + 0.3),
			0.08 + float(s) * 0.14, base.z + normal.z * (float(s) * 0.5 + 0.3)),
			Vector3(3.6 if int(fac["axis"]) == 0 else frontage * 0.7, 0.16,
				frontage * 0.7 if int(fac["axis"]) == 0 else 3.6), Color(0.75, 0.74, 0.7))
	# Tall windows.
	for ci in (5 if detail else 3):
		var along2: float = lerpf(-frontage * 0.36, frontage * 0.36, float(ci) / 4.0)
		var o := _facade_point(size, fac, along2, wall_height * 0.55)
		_window(kit, o, right, Vector3.UP, normal, 1.4, 2.6, 2, 3,
			Color(0.9, 0.88, 0.84), GLASS, rng)


# ---------------------------------------------------------------- small pieces

func _window(kit: MeshKit, origin: Vector3, right: Vector3, up: Vector3, normal: Vector3,
		w: float, h: float, cols: int, rows: int, frame_col: Color, glass_col: Color,
		rng: RandomNumberGenerator) -> void:
	# Frame panel, glass panel just proud of it, plus mullions: 6-10 triangles.
	_panel(kit, origin, right, up, w, h, normal, frame_col.darkened(0.18), "trim")
	var lit := glass_col == GLASS_LIT
	_panel(kit, origin + normal * 0.035, right, up, w * 0.86, h * 0.86, normal,
		glass_col, "glass_lit" if lit else "glass")
	if cols > 1:
		for i in range(1, cols):
			var t: float = float(i) / float(cols) - 0.5
			var mp := origin + right * (t * w * 0.86) + normal * 0.05
			_panel(kit, mp, right, up, 0.05, h * 0.86, normal, frame_col.darkened(0.1), "trim")
	if rows > 1:
		for i in range(1, rows):
			var t: float = float(i) / float(rows) - 0.5
			var mp2 := origin + up * (t * h * 0.86) + normal * 0.05
			_panel(kit, mp2, right, up, w * 0.86, 0.05, normal, frame_col.darkened(0.1), "trim")
	# Sill and a projecting lintel: two thin strips give the opening a cast
	# shadow and stop a wall reading as wallpaper with holes in it.
	var sill := origin - up * (h * 0.5) + normal * 0.04
	_panel(kit, sill, right, up, w + 0.12, 0.09, normal, frame_col, "trim")
	var lintel := origin + up * (h * 0.5 + 0.07) + normal * 0.05
	_panel(kit, lintel, right, up, w + 0.2, 0.12, normal, frame_col.lightened(0.03), "trim")


func _door(kit: MeshKit, origin: Vector3, right: Vector3, normal: Vector3, w: float, h: float) -> void:
	_panel(kit, origin, right, Vector3.UP, w + 0.16, h + 0.12, normal, Color(0.95, 0.94, 0.9), "trim")
	_panel(kit, origin + normal * 0.03, right, Vector3.UP, w, h, normal, Color(0.24, 0.3, 0.34), "timber")
	# Handle and fanlight
	var hp := origin + right * (w * 0.36) + Vector3(0, -0.1, 0) + normal * 0.07
	kit.add_box("metal", hp, Vector3(0.09, 0.09, 0.09), Color(0.8, 0.78, 0.6))
	_panel(kit, origin + Vector3(0, h * 0.5 - 0.18, 0) + normal * 0.04, right, Vector3.UP,
		w * 0.8, 0.28, normal, Color(0.55, 0.66, 0.72), "glass")
	# Step
	kit.add_box("concrete", Vector3(origin.x, 0.06, origin.z) + normal * 0.25,
		Vector3(w + 0.5, 0.12, 0.5), Color(0.68, 0.66, 0.62))


func _panel(kit: MeshKit, origin: Vector3, right: Vector3, up: Vector3, w: float, h: float,
		normal: Vector3, colour: Color, key: String) -> void:
	var a := origin - right * (w * 0.5) - up * (h * 0.5)
	var b := origin + right * (w * 0.5) - up * (h * 0.5)
	var c := origin + right * (w * 0.5) + up * (h * 0.5)
	var d := origin - right * (w * 0.5) + up * (h * 0.5)
	kit.add_quad_out(key, a, b, c, d, colour, origin - normal * 0.4)


# ------------------------------------------------------------------- geometry

func _obb(poly: PackedVector2Array, centroid: Vector2) -> Dictionary:
	var longest := 0.0
	var angle := 0.0
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var d := b - a
		var len := d.length()
		if len > longest:
			longest = len
			angle = atan2(d.y, d.x)
	var basis := Basis(Vector3.UP, -angle)
	var inverse := basis.inverse()
	var min_v := Vector2(1e9, 1e9)
	var max_v := Vector2(-1e9, -1e9)
	for p in poly:
		var rel := Vector3(p.x - centroid.x, 0.0, p.y - centroid.y)
		var rotated: Vector3 = inverse * rel
		var lp := Vector2(rotated.x, rotated.z)
		min_v.x = minf(min_v.x, lp.x)
		min_v.y = minf(min_v.y, lp.y)
		max_v.x = maxf(max_v.x, lp.x)
		max_v.y = maxf(max_v.y, lp.y)
	return {"yaw": angle, "size": max_v - min_v}


func _facade_direction(centroid: Vector2, basis: Basis) -> Vector3:
	var nearest := PortMelbourneData.nearest_street_point(centroid)
	var dir := nearest - centroid
	if dir.length_squared() < 0.0001:
		return Vector3(1, 0, 0)
	var local: Vector3 = basis.inverse() * Vector3(dir.x, 0.0, dir.y)
	local.y = 0.0
	if local.length_squared() < 0.0001:
		return Vector3(1, 0, 0)
	return local.normalized()


func _facade(local_poly: PackedVector2Array, size: Vector2, dir: Vector3) -> Dictionary:
	# Pick the local axis the street lies on, and the outward sign.
	if absf(dir.x) >= absf(dir.z):
		var sign_x: float = 1.0 if dir.x >= 0.0 else -1.0
		return {"axis": 0, "sign": sign_x, "half": size.x * 0.5}
	var sign_z: float = 1.0 if dir.z >= 0.0 else -1.0
	return {"axis": 1, "sign": sign_z, "half": size.y * 0.5}


func _facade_normal(fac: Dictionary) -> Vector3:
	return Vector3(float(fac["sign"]), 0, 0) if int(fac["axis"]) == 0 \
		else Vector3(0, 0, float(fac["sign"]))


func _facade_right(fac: Dictionary) -> Vector3:
	return Vector3(0, 0, -float(fac["sign"])) if int(fac["axis"]) == 0 \
		else Vector3(float(fac["sign"]), 0, 0)


func _facade_point(size: Vector2, fac: Dictionary, along: float, y: float) -> Vector3:
	var n := _facade_normal(fac)
	var r := _facade_right(fac)
	var half: float = float(fac["half"])
	return n * (half + 0.02) + r * along + Vector3(0, y, 0)


func _wall_color(style: String, rng: RandomNumberGenerator) -> Color:
	if style in ["terrace", "semidetached", "shop"]:
		return PALETTE_BRICK[rng.randi_range(0, PALETTE_BRICK.size() - 1)] if rng.randf() < 0.7 \
			else PALETTE_RENDER[rng.randi_range(0, PALETTE_RENDER.size() - 1)]
	if style == "house":
		var roll := rng.randf()
		if roll < 0.42:
			return PALETTE_BOARD[rng.randi_range(0, PALETTE_BOARD.size() - 1)]
		if roll < 0.72:
			return PALETTE_BRICK[rng.randi_range(0, PALETTE_BRICK.size() - 1)]
		return PALETTE_RENDER[rng.randi_range(0, PALETTE_RENDER.size() - 1)]
	return PALETTE_RENDER[rng.randi_range(0, PALETTE_RENDER.size() - 1)]
