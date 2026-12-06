class_name FurnitureBuilder
extends RefCounted
## Street furniture: poles and lanterns, plane trees and coastal palms, speed
## and street-name signs, tram shelter, bus stops, bins, hydrants, bike racks and
## the little kerbside details that make a street read as Port Melbourne.

static var SIDES: PackedFloat32Array = PackedFloat32Array([-1.0, 1.0])
static var TRIPLE: PackedFloat32Array = PackedFloat32Array([-1.0, 0.0, 1.0])
var _labels_made: int = 0

const POLE := Color(0.22, 0.23, 0.25)
const LAMP := Color(1.0, 0.95, 0.82)
const SIGN_FACE := Color(0.96, 0.96, 0.94)
const SIGN_RED := Color(0.75, 0.14, 0.12)


const SIGNED_STREETS := [
	"Bay Street", "Beach Street", "Williamstown Road", "Todd Road", "Plummer Street",
	"Ingles Street", "Salmon Street", "Rouse Street", "Bridge Street", "Graham Street",
	"Station Street", "Princes Street", "Liardet Street", "Nott Street", "Dow Street",
	"Crockford Street", "Pickles Street", "Esplanade East", "Esplanade West",
	"Beacon Vista", "Ross Street", "City Road", "Cook Street", "Lorimer Street",
]


func build(world: WorldBuilder) -> void:
	var names := PortMelbourneData.street_names()
	var done := 0
	for name in names:
		var ways := PortMelbourneData.ways_named(name)
		if ways.is_empty():
			continue
		var style: String = str((ways[0] as Dictionary).get("style", "residential"))
		var speed: int = int((ways[0] as Dictionary).get("speed", 40))
		for w in ways:
			await _dress_street(world, w as Dictionary, name, style)
			done += 1
			if done % 24 == 0:
				await world.budget()
		if SIGNED_STREETS.has(name) and _labels_made < 42:
			_sign_street(world, ways, name, speed)
	await _street_name_blades(world)
	await _special_places(world)
	print("[FurnitureBuilder] dressed %d street ways" % done)


func _dress_street(world: WorldBuilder, way: Dictionary, name: String, style: String) -> void:
	var pts: PackedVector2Array = way["pts"]
	if pts.size() < 2:
		return
	# Outside the original 3207 survey (South Melbourne, Albert Park) the
	# streets are dressed sparsely: poles only, no avenue trees, so driving out
	# to MSAC stays cheap on the iPad.
	var sparse: bool = pts[pts.size() / 2].x > 2150.0
	var width: float = clampf(float(way["width"]), 4.0, 22.0)
	var cumulative := 0.0
	var next_light := 18.0
	var next_tree := 8.0
	var side := 1.0
	var tree_side := -1.0
	for i in range(pts.size() - 1):
		var a := pts[i]
		var b := pts[i + 1]
		var seg := a.distance_to(b)
		if seg < 0.01:
			continue
		var dir := (b - a) / seg
		var left := Vector2(dir.y, -dir.x)
		var t := 0.0
		while t < seg:
			var p := a + dir * t
			var along := cumulative + t
			if along >= next_light:
				next_light = along + (78.0 if sparse else 38.0)
				side = -side
				var lp := p + left * (width * 0.5 + 1.0) * side
				_streetlight(world, lp, Vector2(dir.x, dir.y), side, style)
			if along >= next_tree and style != "industrial" and not sparse:
				next_tree = along + (26.0 if style == "waterfront" else 30.0)
				tree_side = -tree_side
				var tp := p + left * (width * 0.5 + 1.9) * tree_side
				_tree(world, tp, style, (i * 7 + int(along)) % 5)
			if int(along) % 137 == 0:
				var bp := p + left * (width * 0.5 + 1.2)
				_bin(world, bp)
			if int(along) % 211 == 0 and style in ["shopping_strip", "village"]:
				var hp := p + left * (width * 0.5 + 1.4)
				_hydrant(world, hp)
			t += 6.0
		cumulative += seg


func _streetlight(world: WorldBuilder, p: Vector2, dir: Vector2, side: float, style: String) -> void:
	var kit := world.kit_at(p)
	var yaw := atan2(dir.x, dir.y)
	var base := Vector3(p.x, 0.0, p.y)
	var reach := 1.9
	var arm_dir := Vector3(dir.y, 0, -dir.x) * -side
	var h := 8.6 if style != "industrial" else 9.4
	kit.add_box("concrete", base + Vector3(0, 0.08, 0), Vector3(0.44, 0.16, 0.44), Color(0.6, 0.59, 0.56))
	kit.add_cylinder("darkmetal", base, 0.13, 0.09, h, POLE, 8)
	var top := base + Vector3(0, h, 0)
	var arm_end := top + arm_dir * reach + Vector3(0, 0.35, 0)
	kit.add_beam("darkmetal", top, arm_end, 0.11, POLE)
	# Lantern head
	var head := arm_end + Vector3(0, -0.08, 0)
	kit.add_box_basis("darkmetal", head, Vector3(0.7, 0.16, 0.34), POLE,
		Basis(Vector3.UP, yaw))
	kit.add_box_basis("emissive", head + Vector3(0, -0.11, 0), Vector3(0.6, 0.07, 0.26),
		LAMP, Basis(Vector3.UP, yaw))


func _tree(world: WorldBuilder, p: Vector2, style: String, variant: int) -> void:
	var kit := world.kit_at(p)
	var base := Vector3(p.x, 0.0, p.y)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(p) + variant
	if style == "waterfront" and variant % 2 == 0:
		# Coastal palm
		var h := rng.randf_range(5.4, 7.4)
		var lean := Vector3(rng.randf_range(-0.7, 0.7), 0, rng.randf_range(-0.7, 0.7))
		var top := base + Vector3(0, h, 0) + lean
		kit.add_cylinder("bark", base, 0.22, 0.15, h, Color(0.45, 0.4, 0.33), 7)
		for f in 7:
			var ang := TAU * float(f) / 7.0 + rng.randf()
			var tip := top + Vector3(cos(ang) * 2.3, -0.9 + rng.randf_range(-0.3, 0.5), sin(ang) * 2.3)
			kit.add_beam("foliage", top, tip, 0.1, Color(0.26, 0.44, 0.24), 0.5)
		return
	# Plane tree / gum
	var trunk_h := rng.randf_range(2.6, 3.8)
	var trunk_r := rng.randf_range(0.16, 0.26)
	kit.add_cylinder("bark", base, trunk_r * 1.25, trunk_r * 0.75, trunk_h,
		Color(0.35, 0.29, 0.24), 7)
	var canopy_c := base + Vector3(0, trunk_h + 1.5, 0)
	var green := Color(0.27, 0.42, 0.24).lerp(Color(0.34, 0.47, 0.26), rng.randf())
	if variant == 3:
		green = Color(0.31, 0.42, 0.3)
	kit.add_sphere("foliage", canopy_c, rng.randf_range(1.7, 2.5), green, 4, 7)
	kit.add_sphere("foliage", canopy_c + Vector3(rng.randf_range(-0.9, 0.9), 0.8,
		rng.randf_range(-0.9, 0.9)), rng.randf_range(1.1, 1.7), green.lightened(0.05), 3, 6)
	kit.add_sphere("foliage", canopy_c + Vector3(rng.randf_range(-0.8, 0.8), -0.5,
		rng.randf_range(-0.8, 0.8)), rng.randf_range(1.0, 1.5), green.darkened(0.06), 3, 6)


func _bin(world: WorldBuilder, p: Vector2) -> void:
	var kit := world.kit_at(p)
	var base := Vector3(p.x, 0.0, p.y)
	kit.add_cylinder("darkmetal", base, 0.26, 0.3, 0.95, Color(0.24, 0.28, 0.26), 8)
	kit.add_cylinder("metal", base + Vector3(0, 0.95, 0), 0.32, 0.3, 0.08, Color(0.4, 0.42, 0.44), 8)


func _hydrant(world: WorldBuilder, p: Vector2) -> void:
	var kit := world.kit_at(p)
	var base := Vector3(p.x, 0.02, p.y)
	kit.add_cylinder("emissive_red", base, 0.11, 0.1, 0.6, Color(0.7, 0.14, 0.1), 6)
	kit.add_sphere("emissive_red", base + Vector3(0, 0.62, 0), 0.12, Color(0.7, 0.14, 0.1), 3, 6)


func _sign_street(world: WorldBuilder, ways: Array, name: String, speed: int) -> void:
	# A speed-limit and name combo at each end of the street.
	for end_index in [0, ways.size() - 1]:
		var way: Dictionary = ways[end_index]
		var pts: PackedVector2Array = way["pts"]
		if pts.size() < 2:
			continue
		var idx := 0 if end_index == 0 else pts.size() - 1
		var p := pts[idx]
		var dir := (pts[mini(1, pts.size() - 1)] - pts[0])
		if idx > 0:
			dir = pts[idx] - pts[idx - 1]
		if dir.length_squared() < 0.01:
			continue
		dir = dir.normalized()
		var left := Vector2(dir.y, -dir.x)
		var sp := p + left * (float(way["width"]) * 0.5 + 1.1)
		_speed_sign(world, sp, speed, atan2(dir.x, dir.y))
		_name_blade(world, sp + left * 0.6, name, atan2(dir.x, dir.y))


func _speed_sign(world: WorldBuilder, p: Vector2, speed: int, yaw: float) -> void:
	var kit := world.kit_at(p)
	var base := Vector3(p.x, 0.0, p.y)
	kit.add_cylinder("darkmetal", base, 0.055, 0.05, 2.4, POLE, 6)
	var face := base + Vector3(0, 2.5, 0)
	var basis := Basis(Vector3.UP, yaw)
	kit.add_disc_oriented("sign", face + basis.z * 0.03, 0.36, SIGN_RED, 20, basis)
	kit.add_disc_oriented("sign", face + basis.z * 0.055, 0.29, SIGN_FACE, 20, basis)
	_labels_made += 1
	var label := Label3D.new()
	label.text = str(speed)
	label.font_size = 96
	label.pixel_size = 0.0032
	label.modulate = Color(0.08, 0.08, 0.09)
	label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	label.no_depth_test = false
	label.position = face + basis.z * 0.07 + Vector3(0, 0.02, 0)
	label.rotation.y = yaw
	world.add_child(label)


func _name_blade(world: WorldBuilder, p: Vector2, name: String, yaw: float) -> void:
	if _labels_made >= 42:
		return
	_labels_made += 1
	var short := PortMelbourneData.short_name(name)
	var kit := world.kit_at(p)
	var base := Vector3(p.x, 0.0, p.y)
	kit.add_cylinder("darkmetal", base, 0.045, 0.04, 2.9, POLE, 6)
	var face := base + Vector3(0, 2.95, 0)
	var basis := Basis(Vector3.UP, yaw + PI * 0.5)
	kit.add_box_basis("sign", face, Vector3(1.25, 0.3, 0.04), SIGN_FACE, basis)
	var label := Label3D.new()
	label.text = short
	label.font_size = 64
	label.pixel_size = 0.0034
	label.modulate = Color(0.12, 0.16, 0.22)
	label.position = face + basis.z * 0.04
	label.rotation.y = yaw + PI * 0.5
	world.add_child(label)


func _street_name_blades(world: WorldBuilder) -> void:
	var placed := 0
	for j in world.graph.junctions:
		if placed >= 30:
			break
		var name: String = str(j["name"])
		if name.is_empty():
			continue
		var pos: Vector3 = j["pos"]
		var axes: Array = j.get("axes", [])
		if axes.is_empty():
			continue
		var d: Vector3 = axes[0]
		d.y = 0.0
		if d.length_squared() < 0.01:
			continue
		d = d.normalized()
		var perp := Vector3(-d.z, 0.0, d.x)
		var p: Vector3 = pos + perp * 8.2 + d * 3.0
		var kit := world.kit_at(Vector2(p.x, p.z))
		kit.add_cylinder("darkmetal", p, 0.05, 0.045, 3.0, POLE, 6)
		var first := name.split(" & ")[0]
		var second := name.split(" & ")[1] if name.contains(" & ") else ""
		_blade_label(world, p + Vector3(0, 3.05, 0), first, atan2(d.x, d.z))
		if not second.is_empty():
			_blade_label(world, p + Vector3(0, 2.72, 0), second, atan2(d.x, d.z) + PI * 0.5)
		placed += 1


func _blade_label(world: WorldBuilder, at: Vector3, text: String, yaw: float) -> void:
	var kit := world.kit_at(Vector2(at.x, at.z))
	var basis := Basis(Vector3.UP, yaw)
	kit.add_box_basis("sign", at, Vector3(1.35, 0.26, 0.035), SIGN_FACE, basis)
	var label := Label3D.new()
	label.text = PortMelbourneData.short_name(text)
	label.font_size = 56
	label.pixel_size = 0.0033
	label.modulate = Color(0.1, 0.14, 0.2)
	label.position = at + basis.z * 0.03
	label.rotation.y = yaw
	world.add_child(label)


func _special_places(world: WorldBuilder) -> void:
	# Bay Street tram shelter outside the shops, plus a couple of bus stops.
	var bay := PortMelbourneData.ways_named("Bay Street")
	if not bay.is_empty():
		var pts: PackedVector2Array = (bay[bay.size() / 2] as Dictionary)["pts"]
		if pts.size() > 2:
			var p := pts[pts.size() / 2]
			_tram_shelter(world, p + Vector2(7.0, 0.0), 0.0)
	# Beach-side showers and picnic tables along the Esplanade.
	for lm in PortMelbourneData.landmarks():
		var nm: String = lm["name"]
		if nm == "Port Melbourne Beach" or nm == "Sandridge Beach":
			var pos: Vector2 = lm["pos"]
			_beach_shower(world, pos + Vector2(-40, -12))
			_beach_shower(world, pos + Vector2(60, -8))
			for i in 3:
				_picnic(world, pos + Vector2(-30 + float(i) * 28, -20))


func _tram_shelter(world: WorldBuilder, p: Vector2, yaw: float) -> void:
	var kit := world.kit_at(p)
	var basis := Basis(Vector3.UP, yaw)
	var base := Vector3(p.x, 0.0, p.y)
	kit.add_box_basis("concrete", base + Vector3(0, 0.06, 0), Vector3(4.4, 0.12, 2.2), Color(0.66, 0.65, 0.62), basis)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			kit.add_box_basis("darkmetal", base + Vector3(sx * 2.0, 1.25, sz * 0.95), Vector3(0.1, 2.5, 0.1), POLE, basis)
	kit.add_box_basis("metal", base + Vector3(0, 2.55, 0), Vector3(4.6, 0.12, 2.4), Color(0.55, 0.57, 0.6), basis)
	kit.add_box_basis("glass", base + Vector3(0, 1.3, 0.95), Vector3(4.0, 2.2, 0.06), Color(0.44, 0.56, 0.64, 0.55), basis)
	kit.add_box_basis("timber", base + Vector3(0, 0.48, 0.55), Vector3(3.0, 0.1, 0.5), Color(0.6, 0.48, 0.36), basis)
	kit.add_box_basis("sign", base + Vector3(0, 2.2, -1.0), Vector3(1.6, 0.4, 0.05), Color(0.95, 0.93, 0.86), basis)


func _beach_shower(world: WorldBuilder, p: Vector2) -> void:
	var kit := world.kit_at(p)
	var base := Vector3(p.x, 0.0, p.y)
	kit.add_box("concrete", base + Vector3(0, 0.05, 0), Vector3(2.4, 0.1, 2.4), Color(0.78, 0.74, 0.62))
	kit.add_cylinder("metal", base, 0.06, 0.05, 2.3, Color(0.62, 0.64, 0.66), 6)
	kit.add_box("metal", base + Vector3(0.18, 2.25, 0), Vector3(0.42, 0.08, 0.42), Color(0.6, 0.62, 0.64))


func _picnic(world: WorldBuilder, p: Vector2) -> void:
	var kit := world.kit_at(p)
	var base := Vector3(p.x, 0.0, p.y)
	kit.add_box("timber", base + Vector3(0, 0.74, 0), Vector3(1.8, 0.08, 0.8), Color(0.6, 0.48, 0.35))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			kit.add_box("timber", base + Vector3(sx * 0.75, 0.36, sz * 0.3), Vector3(0.09, 0.72, 0.09), Color(0.5, 0.4, 0.3))
	kit.add_box("timber", base + Vector3(0, 0.42, 0.7), Vector3(1.8, 0.07, 0.3), Color(0.6, 0.48, 0.35))
