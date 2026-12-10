class_name DetailBuilder
extends RefCounted
## The hundreds of small things that turn a survey into a used suburb:
## cars parked at the kerb, cafe tables and umbrellas outside the Bay Street
## shops, benches, bike racks, meters, bollards and planters along the
## footpaths, manhole covers in the asphalt, and the poles and overhead wires
## that carry route 109 down Bay Street.
##
## Everything is merged into the world's chunked mesh batches, so the extra
## life costs triangles rather than draw calls.

const CORE_MAX_X := 2400.0
const CORE_MAX_Z := 2150.0
const PARKED_MAX := 520
const CAR_STEP := 8.4
const WIRE_Y := 5.55
const MESSENGER_Y := 6.3
const POLE_H := 7.2
const PATH_Y := 0.175
const ROAD_Y := 0.055

const DRESSED_STREETS: Array[String] = [
	"Bay Street", "Beach Street", "Station Street", "Princes Street",
	"Graham Street", "Bridge Street", "Liardet Street", "Rouse Street",
	"Esplanade West", "Esplanade East", "Nott Street", "Dow Street",
]

var parked_cars: int = 0
var cafe_tables: int = 0
var tram_poles: int = 0
var props: int = 0


func build(world: WorldBuilder) -> void:
	await _parked_cars(world)
	await _tram_wires(world)
	await _cafe_strip(world)
	await _street_props(world)
	await _kerb_details(world)
	_manholes(world)
	print("[DetailBuilder] %d parked cars, %d cafe tables, %d tram poles, %d street props" % [
		parked_cars, cafe_tables, tram_poles, props])


# ---------------------------------------------------------------- street route

## Chain the split OSM ways of one street into a single ordered centreline.
static func street_route(name: String) -> PackedVector2Array:
	var ways := PortMelbourneData.ways_named(name)
	var pool: Array[PackedVector2Array] = []
	for w in ways:
		var pts: PackedVector2Array = (w as Dictionary)["pts"]
		if pts.size() >= 2:
			pool.append(pts)
	if pool.is_empty():
		return PackedVector2Array()
	var seed_index := 0
	var seed_reverse := false
	var west := 1e20
	for i in pool.size():
		var a := pool[i][0]
		var b := pool[i][pool[i].size() - 1]
		if a.x < west:
			west = a.x
			seed_index = i
			seed_reverse = false
		if b.x < west:
			west = b.x
			seed_index = i
			seed_reverse = true
	var out := PackedVector2Array()
	var first := pool[seed_index]
	if seed_reverse:
		first = _reverse(first)
	for p in first:
		out.append(p)
	var used: Array[int] = [seed_index]
	var end := out[out.size() - 1]
	for _link in pool.size():
		var next_index := -1
		var flip := false
		var best := 55.0
		for i in pool.size():
			if used.has(i):
				continue
			var cand := pool[i]
			var da := cand[0].distance_to(end)
			if da < best:
				best = da
				next_index = i
				flip = false
			var db := cand[cand.size() - 1].distance_to(end)
			if db < best:
				best = db
				next_index = i
				flip = true
		if next_index < 0:
			break
		var seg := pool[next_index]
		if flip:
			seg = _reverse(seg)
		for j in range(1, seg.size()):
			out.append(seg[j])
		used.append(next_index)
		end = out[out.size() - 1]
	return out


static func _reverse(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(pts.size() - 1, -1, -1):
		out.append(pts[i])
	return out


static func _wide_enough(pts: PackedVector2Array, width: float, min_width: float) -> bool:
	return pts.size() >= 2 and width >= min_width


# ----------------------------------------------------------------- parked cars

func _parked_cars(world: WorldBuilder) -> void:
	var shop_points: Array[Vector2] = []
	for s in world.shops:
		shop_points.append(s["pos"] as Vector2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77031
	var drivable: Array[String] = ["residential", "unclassified", "tertiary",
		"secondary", "primary", "living_street"]
	for way in PortMelbourneData.streets():
		if parked_cars >= PARKED_MAX:
			break
		if not drivable.has(str(way["kind"])):
			continue
		if str(way["name"]).is_empty():
			continue
		var pts: PackedVector2Array = way["pts"]
		var width := clampf(float(way["width"]), 4.0, 22.0)
		if not _wide_enough(pts, width, 8.5):
			continue
		if rng.randf() > 0.55:
			continue
		var mid := pts[pts.size() / 2]
		if mid.x > CORE_MAX_X or mid.y > CORE_MAX_Z:
			continue
		var side := 1.0 if rng.randf() < 0.5 else -1.0
		var lateral := (width * 0.5 - 0.55) * side
		var carry := rng.randf_range(0.0, CAR_STEP)
		for i in range(pts.size() - 1):
			if parked_cars >= PARKED_MAX:
				break
			var a := pts[i]
			var b := pts[i + 1]
			var seg := a.distance_to(b)
			if seg < 0.2 or seg > 260.0:
				continue
			var dir := (b - a) / seg
			var left := Vector2(dir.y, -dir.x)
			var along := carry
			while along < seg:
				if parked_cars >= PARKED_MAX:
					break
				var p := a + dir * along + left * lateral
				along += CAR_STEP
				if rng.randf() > 0.8:
					continue
				if world.near_junction(p, 10.0):
					continue
				var blocked := false
				for sp in shop_points:
					if p.distance_squared_to(sp) < 15.0 * 15.0:
						blocked = true
						break
				if blocked:
					continue
				var facing := dir * side
				var yaw := atan2(facing.x, facing.y)
				var colour: Color = TrafficVehicle.PALETTE[rng.randi_range(0,
					TrafficVehicle.PALETTE.size() - 1)]
				var kit := world.kit_at(p)
				var previous := kit.xform
				kit.xform = Transform3D(Basis(Vector3.UP, yaw), Vector3(p.x, ROAD_Y, p.y))
				_parked_car(kit, colour, rng.randf() < 0.3)
				kit.xform = previous
				world.add_collider(Vector3(p.x, 0.7, p.y), Vector3(1.9, 1.35, 4.45),
					Basis(Vector3.UP, yaw))
				parked_cars += 1
			carry = along - seg
		if parked_cars % 120 < 3:
			await world.budget()


## One parked car in about 350 triangles: body, cabin, glass, bumpers, lights,
## four wheels. Forward is local +Z, so the yaw is the street's own direction.
func _parked_car(kit: MeshKit, colour: Color, suv: bool) -> void:
	var lift := 0.1 if suv else 0.0
	var length := 4.6 if suv else 4.3
	var tall := 0.12 if suv else 0.0
	var paint := colour
	var tyre := Color(0.08, 0.08, 0.085)
	var chrome := Color(0.78, 0.8, 0.82)
	kit.add_box("paint", Vector3(0, 0.58 + lift, 0), Vector3(1.76, 0.52 + tall, length), paint)
	kit.add_box("paint", Vector3(0, 0.86 + lift, length * 0.32), Vector3(1.66, 0.2, length * 0.3),
		paint.lightened(0.03))
	kit.add_box("paint", Vector3(0, 0.9 + lift, -length * 0.4), Vector3(1.66, 0.24, length * 0.18),
		paint)
	kit.add_box("glass", Vector3(0, 1.02 + lift, -length * 0.04), Vector3(1.56, 0.44, length * 0.46),
		Color(0.17, 0.22, 0.26))
	kit.add_box("paint", Vector3(0, 1.26 + lift, -length * 0.05), Vector3(1.48, 0.1,
		length * 0.42), paint.darkened(0.04))
	# Rubber bumpers and side mouldings read as an everyday parked car.
	kit.add_box("rubber", Vector3(0, 0.44 + lift, length * 0.5),
		Vector3(1.8, 0.22, 0.12), Color(0.17, 0.18, 0.19))
	kit.add_box("rubber", Vector3(0, 0.46 + lift, -length * 0.5),
		Vector3(1.8, 0.22, 0.12), Color(0.17, 0.18, 0.19))
	for side in [-1.0, 1.0]:
		kit.add_box("rubber", Vector3(float(side) * 0.88, 0.42 + lift, 0.0),
			Vector3(0.04, 0.1, length * 0.62), Color(0.19, 0.2, 0.21))
		# Lamps: clear lenses at the front, red at the back.
		kit.add_box("light", Vector3(float(side) * 0.58, 0.72 + lift, length * 0.49),
			Vector3(0.4, 0.16, 0.06), Color(1.0, 0.97, 0.9))
		kit.add_box("tail", Vector3(float(side) * 0.62, 0.74 + lift, -length * 0.49),
			Vector3(0.34, 0.18, 0.06), Color(0.95, 0.1, 0.08))
		# Wheels.
		for z in [length * 0.31, -length * 0.31]:
			kit.add_cylinder("rubber", Vector3(float(side) * 0.72, 0.31 + lift, z),
				0.31, 0.31, 0.22, tyre, 8, Vector3.RIGHT * float(side))
			kit.add_cylinder("chrome", Vector3(float(side) * 0.9, 0.31 + lift, z),
				0.17, 0.17, 0.05, chrome, 6, Vector3.RIGHT * float(side))
	# Plates and mirrors.
	kit.add_box("trim", Vector3(0, 0.56 + lift, length * 0.51), Vector3(0.42, 0.12, 0.03),
		Color(0.92, 0.92, 0.88))
	for side in [-1.0, 1.0]:
		kit.add_box("paint", Vector3(float(side) * 0.9, 0.98 + lift, length * 0.12),
			Vector3(0.16, 0.1, 0.08), paint.darkened(0.08))


# ------------------------------------------------------------- tram overhead

func _tram_wires(world: WorldBuilder) -> void:
	var route := street_route("Bay Street")
	if route.size() < 2:
		return
	var half_width := 7.0
	for way in PortMelbourneData.ways_named("Bay Street"):
		half_width = maxf(half_width, clampf(float((way as Dictionary)["width"]), 4.0, 26.0) * 0.5)
	var lateral := half_width + 1.7
	# The contact wire runs the whole street, following the curve.
	for i in range(route.size() - 1):
		var a := route[i]
		var b := route[i + 1]
		_beam(world, Vector3(a.x, WIRE_Y, a.y), Vector3(b.x, WIRE_Y, b.y))
	# Messenger wire and droppers above the contact wire.
	for i in range(route.size() - 1):
		var a := route[i]
		var b := route[i + 1]
		_beam(world, Vector3(a.x, MESSENGER_Y, a.y), Vector3(b.x, MESSENGER_Y, b.y))
		if i % 2 == 0:
			_beam(world, Vector3(a.x, WIRE_Y, a.y), Vector3(a.x, MESSENGER_Y, a.y))
	# Poles alternate sides, each with a cantilever arm out over the track.
	var carry := 0.0
	var side := 1.0
	for i in range(route.size() - 1):
		var a := route[i]
		var b := route[i + 1]
		var seg := a.distance_to(b)
		if seg < 0.2:
			continue
		var dir := (b - a) / seg
		var left := Vector2(dir.y, -dir.x)
		var along := carry
		while along < seg:
			var p := a + dir * along + left * (lateral * side)
			var kit := world.kit_at(p)
			var base := Vector3(p.x, 0.0, p.y)
			kit.add_cylinder("darkmetal", base, 0.17, 0.12, POLE_H, Color(0.2, 0.21, 0.23), 8)
			kit.add_box("darkmetal", base + Vector3(0, 0.1, 0), Vector3(0.42, 0.2, 0.42),
				Color(0.55, 0.55, 0.53))
			var arm_from := base + Vector3(0, POLE_H - 0.15, 0)
			var track := Vector3(a.x + dir.x * along, WIRE_Y, a.y + dir.y * along)
			kit.add_beam("darkmetal", arm_from, track, 0.07, Color(0.24, 0.25, 0.27))
			kit.add_beam("darkmetal", arm_from + Vector3(0, -0.3, 0), track + Vector3(0, 0.55, 0),
				0.045, Color(0.26, 0.27, 0.29))
			tram_poles += 1
			along += 36.0
			side = -side
		carry = along - seg
		if i % 5 == 0:
			await world.budget()


func _beam(world: WorldBuilder, a: Vector3, b: Vector3) -> void:
	if a.distance_to(b) < 0.2 or a.distance_to(b) > 90.0:
		return
	world.kit_at(Vector2(a.x, a.z)).add_beam("darkmetal", a, b, 0.035,
		Color(0.17, 0.18, 0.19))


# ------------------------------------------------------------------ cafe strip

func _cafe_strip(world: WorldBuilder) -> void:
	var route := street_route("Bay Street")
	if route.size() < 2:
		return
	var width := 12.0
	for way in PortMelbourneData.ways_named("Bay Street"):
		width = maxf(width, clampf(float((way as Dictionary)["width"]), 6.0, 26.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 4477
	var carry := 0.0
	for i in range(route.size() - 1):
		var a := route[i]
		var b := route[i + 1]
		var seg := a.distance_to(b)
		if seg < 0.2:
			continue
		var dir := (b - a) / seg
		var left := Vector2(dir.y, -dir.x)
		var along := carry
		while along < seg:
			if rng.randf() < 0.62:
				for side in [-1.0, 1.0]:
					if rng.randf() > 0.55:
						continue
					var p: Vector2 = a + dir * along + left * ((width * 0.5 + 2.7) * float(side))
					if world.near_junction(p, 8.0):
						continue
					_cafe_set(world, p, atan2(dir.x, dir.y), rng)
			along += 15.0
		carry = along - seg
		if i % 4 == 0:
			await world.budget()


func _cafe_set(world: WorldBuilder, p: Vector2, yaw: float, rng: RandomNumberGenerator) -> void:
	var kit := world.kit_at(p)
	var base := Vector3(p.x, PATH_Y, p.y)
	var basis := Basis(Vector3.UP, yaw)
	# Table: round top on a cast base.
	kit.add_cylinder("metal", base + Vector3(0, 0.02, 0), 0.34, 0.3, 0.05,
		Color(0.3, 0.32, 0.34), 10)
	kit.add_cylinder("metal", base + Vector3(0, 0.06, 0), 0.05, 0.05, 0.68,
		Color(0.25, 0.26, 0.28), 6, Vector3.UP, false)
	kit.add_cylinder("timber", base + Vector3(0, 0.73, 0), 0.38, 0.38, 0.05,
		Color(0.55, 0.44, 0.33), 12)
	# Two chairs.
	for side in [-1.0, 1.0]:
		var c := base + basis * Vector3(float(side) * 0.72, 0, 0.0)
		kit.add_box("metal", c + Vector3(0, 0.44, 0), Vector3(0.42, 0.05, 0.42),
			Color(0.34, 0.35, 0.37))
		for leg in [-1.0, 1.0]:
			kit.add_beam("metal", c + Vector3(float(leg) * 0.17, 0.0, -0.17),
				c + Vector3(float(leg) * 0.17, 0.44, -0.17), 0.03, Color(0.3, 0.31, 0.33))
			kit.add_beam("metal", c + Vector3(float(leg) * 0.17, 0.0, 0.17),
				c + Vector3(float(leg) * 0.17, 0.44, 0.17), 0.03, Color(0.3, 0.31, 0.33))
		kit.add_box("metal", c + Vector3(0, 0.72, -0.2), Vector3(0.42, 0.5, 0.05),
			Color(0.34, 0.35, 0.37))
	# Shade umbrella in a shop colour.
	var cloth := Color(0.88, 0.85, 0.76) if rng.randf() < 0.6 else Color(0.7, 0.2, 0.18)
	kit.add_cylinder("metal", base + Vector3(0, 0.0, 0), 0.03, 0.03, 2.3,
		Color(0.5, 0.51, 0.53), 5, Vector3.UP, false)
	kit.add_cylinder("fabric", base + Vector3(0, 2.05, 0), 1.15, 0.06, 0.32, cloth, 8)
	# Menu board at the kerb.
	if rng.randf() < 0.5:
		var board := base + basis * Vector3(0.9, 0, 0.5)
		kit.add_box_basis("timber", board + Vector3(0, 0.52, 0), Vector3(0.5, 0.86, 0.04),
			Color(0.24, 0.2, 0.16), basis * Basis(Vector3.RIGHT, 0.18))
		kit.add_box_basis("sign", board + Vector3(0, 0.54, 0.03), Vector3(0.4, 0.6, 0.02),
			Color(0.94, 0.93, 0.88), basis * Basis(Vector3.RIGHT, 0.18))
	cafe_tables += 1


# --------------------------------------------------------------- street props

func _street_props(world: WorldBuilder) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261
	for name in DRESSED_STREETS:
		var ways := PortMelbourneData.ways_named(name)
		for way in ways:
			var pts: PackedVector2Array = (way as Dictionary)["pts"]
			var width := clampf(float((way as Dictionary)["width"]), 4.0, 22.0)
			var mid := pts[pts.size() / 2]
			if pts.size() < 2 or mid.x > CORE_MAX_X or mid.y > CORE_MAX_Z:
				continue
			var carry := rng.randf_range(0.0, 24.0)
			for i in range(pts.size() - 1):
				var a := pts[i]
				var b := pts[i + 1]
				var seg := a.distance_to(b)
				if seg < 0.2 or seg > 260.0:
					continue
				var dir := (b - a) / seg
				var left := Vector2(dir.y, -dir.x)
				var side := 1.0 if rng.randf() < 0.5 else -1.0
				var along := carry
				while along < seg:
					var p: Vector2 = a + dir * along + left * ((width * 0.5 + 1.9) * float(side))
					along += 26.0
					if world.near_junction(p, 9.0):
						continue
					if rng.randf() > 0.55:
						continue
					_prop(world, p, dir, side, rng, name)
				carry = along - seg
			if rng.randf() < 0.3:
				await world.budget()


func _prop(world: WorldBuilder, p: Vector2, dir: Vector2, side: float, rng: RandomNumberGenerator,
		street: String) -> void:
	var kit := world.kit_at(p)
	var base := Vector3(p.x, PATH_Y, p.y)
	var yaw := atan2(dir.x, dir.y)
	var kind := rng.randi_range(0, 5)
	match kind:
		0:
			# Bench facing the street.
			var basis := Basis(Vector3.UP, yaw + PI * 0.5)
			kit.add_box_basis("timber", base + Vector3(0, 0.46, 0), Vector3(1.9, 0.07, 0.46),
				Color(0.46, 0.35, 0.25), basis)
			kit.add_box_basis("timber", base + Vector3(0, 0.74, -0.2), Vector3(1.9, 0.4, 0.06),
				Color(0.46, 0.35, 0.25), basis)
			for sx in [-0.75, 0.75]:
				kit.add_box_basis("darkmetal", base + basis * Vector3(float(sx), 0.23, 0),
					Vector3(0.07, 0.46, 0.4), Color(0.2, 0.21, 0.22), basis)
		1:
			# Bike rack: a steel hoop.
			for sx in [-0.35, 0.35]:
				kit.add_cylinder("metal", base + Vector3(float(sx), 0.0, 0), 0.035, 0.035,
					0.9, Color(0.55, 0.57, 0.6), 6, Vector3.UP, false)
			kit.add_beam("metal", base + Vector3(-0.35, 0.9, 0), base + Vector3(0.35, 0.9, 0),
				0.035, Color(0.55, 0.57, 0.6))
		2:
			# Wheelie bin and a recycling crate.
			kit.add_box_basis("darkmetal", base + Vector3(0, 0.5, 0), Vector3(0.55, 1.0, 0.6),
				Color(0.18, 0.36, 0.26), Basis(Vector3.UP, yaw))
			kit.add_box("darkmetal", base + Vector3(0, 1.02, 0), Vector3(0.58, 0.06, 0.63),
				Color(0.2, 0.5, 0.3))
		3:
			# Parking meter, only where there are bays.
			if street == "Bay Street":
				kit.add_cylinder("metal", base, 0.05, 0.04, 1.25, Color(0.4, 0.42, 0.44), 6)
				kit.add_box_basis("darkmetal", base + Vector3(0, 1.38, 0), Vector3(0.26, 0.42, 0.18),
					Color(0.22, 0.24, 0.26), Basis(Vector3.UP, yaw))
				kit.add_box_basis("sign", base + Vector3(0, 1.5, 0.09), Vector3(0.18, 0.16, 0.03),
					Color(0.9, 0.9, 0.84), Basis(Vector3.UP, yaw))
		4:
			# Planter box with a small tree.
			kit.add_box("concrete", base + Vector3(0, 0.26, 0), Vector3(0.9, 0.52, 0.9),
				Color(0.6, 0.59, 0.55))
			kit.add_sphere("foliage", base + Vector3(0, 1.1, 0), 0.62, Color(0.28, 0.42, 0.25), 3, 6)
		5:
			# A pair of kerbside bollards.
			for sx in [-0.5, 0.5]:
				kit.add_cylinder("darkmetal", base + Vector3(float(sx), 0, 0), 0.09, 0.07, 0.95,
					Color(0.24, 0.25, 0.27), 6)
				kit.add_box("marking", base + Vector3(float(sx), 1.0, 0), Vector3(0.2, 0.12, 0.2),
					Color(0.92, 0.9, 0.8))
	props += 1


# ---------------------------------------------------------------- kerb detail

## Tactile paving at the crossing approaches and a grated stormwater pit at the
## gutter, the two pieces of kerb you see at every corner in Melbourne.
func _kerb_details(world: WorldBuilder) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 90210
	var done := 0
	for j in world.graph.junctions:
		if done >= 150:
			break
		var pos: Vector3 = j["pos"]
		if pos.x > CORE_MAX_X or pos.z > CORE_MAX_Z:
			continue
		var axes: Array = j.get("axes", [])
		if axes.is_empty():
			continue
		done += 1
		var radius := float(j.get("radius", 6.5))
		for axis in axes:
			var d: Vector3 = axis
			d.y = 0.0
			if d.length_squared() < 0.01:
				continue
			d = d.normalized()
			var side := Vector3(-d.z, 0.0, d.x)
			var centre := pos + d * (radius + 2.6)
			for s in [-1.0, 1.0]:
				var across := centre + side * (float(s) * (radius + 2.2))
				_tactile_pad(world, Vector2(across.x, across.z), atan2(side.x, side.z))
				var drain := across - d * 1.6
				_kerb_drain(world, Vector2(drain.x, drain.z), rng)
		if done % 10 == 0:
			await world.budget()


func _tactile_pad(world: WorldBuilder, p: Vector2, yaw: float) -> void:
	var kit := world.kit_at(p)
	var base := Vector3(p.x, PATH_Y + 0.014, p.y)
	var basis := Basis(Vector3.UP, yaw)
	kit.add_box_basis("sign", base, Vector3(1.3, 0.028, 0.74), Color(0.93, 0.74, 0.18), basis)
	# Raised bars, not a flat yellow patch: the pad has to catch the sun.
	for i in 6:
		var q := base + basis * Vector3(float(i) * 0.19 - 0.475, 0.016, 0.0)
		kit.add_box_basis("sign", q, Vector3(0.1, 0.02, 0.6), Color(0.97, 0.83, 0.32), basis)
	props += 1


func _kerb_drain(world: WorldBuilder, p: Vector2, rng: RandomNumberGenerator) -> void:
	if rng.randf() < 0.35:
		return
	var kit := world.kit_at(p)
	var base := Vector3(p.x, ROAD_Y + 0.012, p.y)
	kit.add_box("darkmetal", base, Vector3(0.64, 0.03, 0.42), Color(0.14, 0.15, 0.16))
	for i in 5:
		kit.add_box("metal", base + Vector3(-0.24 + float(i) * 0.12, 0.02, 0.0),
			Vector3(0.035, 0.03, 0.36), Color(0.3, 0.31, 0.33))
	props += 1


# -------------------------------------------------------------------- manholes

func _manholes(world: WorldBuilder) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5150
	for way in PortMelbourneData.streets():
		var pts: PackedVector2Array = way["pts"]
		if pts.size() < 2 or not bool(way.get("drivable", true)):
			continue
		var mid := pts[pts.size() / 2]
		if mid.x > CORE_MAX_X or mid.y > CORE_MAX_Z:
			continue
		var carry := rng.randf_range(0.0, 70.0)
		for i in range(pts.size() - 1):
			var a := pts[i]
			var b := pts[i + 1]
			var seg := a.distance_to(b)
			if seg < 0.2:
				continue
			var dir := (b - a) / seg
			var left := Vector2(dir.y, -dir.x)
			var along := carry
			while along < seg:
				if rng.randf() < 0.55:
					var p := a + dir * along + left * rng.randf_range(-1.4, 1.4)
					world.kit_at(p).add_disc("darkmetal", Vector3(p.x, 0.062, p.y), 0.36,
						Color(0.24, 0.24, 0.26), 8)
				along += 72.0
			carry = along - seg
