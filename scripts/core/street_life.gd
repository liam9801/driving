class_name StreetLife
extends Node3D
## The people and the birds.
##
## Pedestrians walk the real footpath lines of the streets around the car, with
## swinging legs, a walking bob and four clothing variants. Seagulls circle over
## the suburb, banking and flapping. Both are drawn as MultiMeshes: roughly 44
## people and 22 birds cost about fifteen draw calls and a few hundred transform
## writes a frame, which the iPad can carry while it draws the suburb.

const PED_TARGET := 60
const GULL_TARGET := 22
const PED_RADIUS := 150.0
const PED_LEASH := 190.0
const GULL_LEASH := 300.0
const WALK_Y := 0.175

const SHIRTS: Array[Color] = [
	Color(0.13, 0.23, 0.42), Color(0.74, 0.2, 0.16),
	Color(0.2, 0.36, 0.25), Color(0.88, 0.86, 0.8),
]
const PANTS: Array[Color] = [
	Color(0.16, 0.17, 0.2), Color(0.3, 0.32, 0.38),
	Color(0.42, 0.36, 0.28), Color(0.22, 0.24, 0.28),
]
const SKINS: Array[Color] = [
	Color(0.86, 0.69, 0.56), Color(0.7, 0.52, 0.4),
	Color(0.52, 0.38, 0.29), Color(0.93, 0.8, 0.68),
]
const HAIRS: Array[Color] = [
	Color(0.12, 0.1, 0.09), Color(0.36, 0.25, 0.16),
	Color(0.62, 0.54, 0.42), Color(0.2, 0.19, 0.18),
]

var _peds: Array[Dictionary] = []
var _gulls: Array[Dictionary] = []
## 4 clothing variants x (body, left leg, right leg) MultiMeshes.
var _ped_mm: Array[MultiMeshInstance3D] = []
## 0 body, 1 right wing, 2 left wing.
var _gull_mm: Array[MultiMeshInstance3D] = []
var _streets: Array[Dictionary] = []
var _grid: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _origin := Vector3.ZERO
var _time: float = 0.0
var _recycle_timer: float = 0.0
var _ped_mat: StandardMaterial3D
var _gull_mat: StandardMaterial3D


func setup(world: WorldBuilder) -> void:
	_rng.randomize()
	_origin = world.spawn_anchor.origin
	_build_street_cache()
	_ped_mat = _body_material(0.9, 0.0)
	_gull_mat = _body_material(0.72, 0.05)
	_build_ped_instances()
	_build_gull_instances()
	for i in PED_TARGET:
		var ped: Dictionary = {
			"v": i % 4, "slot": i / 4, "path": PackedVector3Array(),
			"dist": 0.0, "dir": 1.0, "speed": 1.3, "phase": _rng.randf() * TAU,
			"active": false,
		}
		_peds.append(ped)
		_spawn_ped(ped, _origin)
	for i in GULL_TARGET:
		var gull: Dictionary = {"c": Vector2.ZERO, "r": 30.0, "h": 24.0,
			"speed": 6.0, "angle": 0.0, "phase": _rng.randf() * TAU}
		_gulls.append(gull)
		_new_gull(gull, _origin)
	refresh(_origin, 0.016)
	print("[StreetLife] %d pedestrians, %d seagulls" % [pedestrian_count(), gull_count()])


func pedestrian_count() -> int:
	var n := 0
	for ped in _peds:
		if bool(ped.get("active", false)):
			n += 1
	return n


func gull_count() -> int:
	return _gulls.size()


func nearest_pedestrian_distance(pos: Vector3) -> float:
	var best := 1e20
	for ped in _peds:
		var path: PackedVector3Array = ped["path"]
		if path.size() < 2:
			continue
		var sample := _sample(path, float(ped["dist"]))
		var p: Vector3 = sample["pos"]
		best = minf(best, Vector2(p.x - pos.x, p.z - pos.z).length())
	return best


func refresh(pos: Vector3, delta: float) -> void:
	_time += delta
	_update_peds(delta)
	_update_gulls(delta)
	_recycle_timer -= delta
	if _recycle_timer <= 0.0:
		_recycle_timer = 1.4
		_recycle(pos)


# ------------------------------------------------------------------ instancing

func _body_material(roughness: float, metallic: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1, 1, 1)
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = roughness
	mat.metallic = metallic
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


func _make_mm(mesh: ArrayMesh, cap: int, mat: Material, shadows: bool) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = cap
	mm.visible_instance_count = cap
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(mmi)
	# Nothing sits at the origin until a real pedestrian claims the slot.
	for i in cap:
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), Vector3(0, -900, 0)))
	return mmi


func _to_mesh(kit: MeshKit, mat: Material, prefix: String) -> ArrayMesh:
	var holder := Node3D.new()
	var insts := kit.commit(holder, {"m": mat}, false, prefix)
	var mesh: ArrayMesh = null
	if not insts.is_empty():
		mesh = insts[0].mesh as ArrayMesh
	holder.free()
	return mesh


func _build_ped_instances() -> void:
	for v in 4:
		var body := _ped_body(v)
		var leg := _ped_leg(v)
		_ped_mm.append(_make_mm(body, 16, _ped_mat, true))
		_ped_mm.append(_make_mm(leg, 16, _ped_mat, true))
		_ped_mm.append(_make_mm(leg, 16, _ped_mat, true))


func _ped_body(variant: int) -> ArrayMesh:
	var kit := MeshKit.new()
	kit.uv_scale = 1.0
	var shirt: Color = SHIRTS[variant]
	var pants: Color = PANTS[variant]
	var skin: Color = SKINS[variant]
	var hair: Color = HAIRS[variant]
	# Hips, torso, shoulders.
	kit.add_box("m", Vector3(0, 0.88, 0), Vector3(0.34, 0.14, 0.21), pants)
	kit.add_box("m", Vector3(0, 1.12, 0), Vector3(0.37, 0.4, 0.22), shirt)
	kit.add_box("m", Vector3(0, 1.35, 0), Vector3(0.44, 0.11, 0.24), shirt.lightened(0.04))
	# Arms, hands and a small bag for one variant.
	for side in [-1.0, 1.0]:
		kit.add_box("m", Vector3(float(side) * 0.235, 1.12, 0.02), Vector3(0.1, 0.48, 0.13),
			shirt.darkened(0.06))
		kit.add_box("m", Vector3(float(side) * 0.235, 0.85, 0.05), Vector3(0.09, 0.14, 0.1), skin)
	if variant == 1:
		kit.add_box("m", Vector3(0.27, 0.92, -0.06), Vector3(0.16, 0.26, 0.3),
			Color(0.28, 0.22, 0.16))
	# Neck, head, hair.
	kit.add_box("m", Vector3(0, 1.45, 0), Vector3(0.1, 0.09, 0.1), skin)
	kit.add_sphere("m", Vector3(0, 1.57, 0.01), 0.11, skin, 4, 6)
	kit.add_sphere("m", Vector3(0, 1.61, -0.02), 0.105, hair, 3, 6)
	return _to_mesh(kit, _ped_mat, "PedBody")


func _ped_leg(variant: int) -> ArrayMesh:
	var kit := MeshKit.new()
	kit.uv_scale = 1.0
	var pants: Color = PANTS[variant]
	# Origin at the hip so a rotation about X swings the whole leg.
	kit.add_box("m", Vector3(0, -0.4, 0), Vector3(0.15, 0.8, 0.17), pants)
	kit.add_box("m", Vector3(0, -0.79, 0.045), Vector3(0.15, 0.09, 0.27),
		pants.darkened(0.45))
	return _to_mesh(kit, _ped_mat, "PedLeg")


func _build_gull_instances() -> void:
	var body := MeshKit.new()
	body.uv_scale = 1.0
	var white := Color(0.94, 0.94, 0.92)
	body.add_box("m", Vector3(0, 0, 0), Vector3(0.15, 0.13, 0.4), white)
	body.add_sphere("m", Vector3(0, 0.06, 0.21), 0.075, white, 3, 5)
	body.add_box("m", Vector3(0, 0.055, 0.3), Vector3(0.035, 0.03, 0.1), Color(0.95, 0.74, 0.2))
	body.add_box("m", Vector3(0, 0.01, -0.27), Vector3(0.2, 0.025, 0.16), white.darkened(0.12))
	body.add_box("m", Vector3(0, -0.03, 0.0), Vector3(0.12, 0.05, 0.2), white.darkened(0.28))
	var body_mesh := _to_mesh(body, _gull_mat, "GullBody")
	_gull_mm.append(_make_mm(body_mesh, GULL_TARGET, _gull_mat, false))
	_gull_mm.append(_make_mm(_gull_wing(1.0), GULL_TARGET, _gull_mat, false))
	_gull_mm.append(_make_mm(_gull_wing(-1.0), GULL_TARGET, _gull_mat, false))


func _gull_wing(direction: float) -> ArrayMesh:
	var kit := MeshKit.new()
	kit.uv_scale = 1.0
	var white := Color(0.95, 0.95, 0.93)
	var grey := Color(0.62, 0.66, 0.7)
	var tip := Vector3(0.62 * direction, 0.02, -0.04)
	kit.add_beam("m", Vector3.ZERO, tip, 0.045, white)
	kit.add_box_basis("m", Vector3(0.3 * direction, 0.01, -0.03), Vector3(0.52, 0.02, 0.2),
		white.darkened(0.04), Basis.IDENTITY)
	kit.add_box_basis("m", Vector3(0.55 * direction, 0.015, -0.05), Vector3(0.16, 0.02, 0.13), grey,
		Basis.IDENTITY)
	return _to_mesh(kit, _gull_mat, "GullWing")


# ------------------------------------------------------------------ pedestrians

func _update_peds(delta: float) -> void:
	for ped in _peds:
		if not bool(ped.get("active", false)):
			continue
		var path: PackedVector3Array = ped["path"]
		if path.size() < 2:
			continue
		var total := _length(path)
		var dist: float = float(ped["dist"]) + float(ped["dir"]) * float(ped["speed"]) * delta
		if dist <= 0.0 or dist >= total:
			ped["dir"] = -float(ped["dir"])
			dist = clampf(dist, 0.0, total)
		ped["dist"] = dist
		var sample := _sample(path, dist)
		var p: Vector3 = sample["pos"]
		var dir: Vector3 = sample["dir"]
		var yaw := atan2(dir.x, dir.z)
		var stride: float = dist * 4.3 + float(ped["phase"])
		var swing := sin(stride) * 0.42
		var bob := absf(sin(stride)) * 0.028
		var basis := Basis(Vector3.UP, yaw)
		_ped_mm[int(ped["v"]) * 3].multimesh.set_instance_transform(int(ped["slot"]),
			Transform3D(basis, p + Vector3(0, bob, 0)))
		var swing_basis := basis * Basis(Vector3.RIGHT, swing)
		var hip_l := p + basis * Vector3(0.1, 0.82 + bob, 0)
		var hip_r := p + basis * Vector3(-0.1, 0.82 + bob, 0)
		_ped_mm[int(ped["v"]) * 3 + 1].multimesh.set_instance_transform(int(ped["slot"]),
			Transform3D(swing_basis, hip_l))
		_ped_mm[int(ped["v"]) * 3 + 2].multimesh.set_instance_transform(int(ped["slot"]),
			Transform3D(basis * Basis(Vector3.RIGHT, -swing), hip_r))


func _spawn_ped(ped: Dictionary, near: Vector3) -> void:
	var way := _nearby_way(Vector2(near.x, near.z), PED_RADIUS)
	if way.is_empty():
		ped["active"] = false
		return
	var pts: PackedVector2Array = way["pts"]
	var width := clampf(float(way["width"]), 4.0, 22.0)
	var side := 1.0 if _rng.randf() < 0.5 else -1.0
	var line := _offset_line(pts, side * (width * 0.5 + 1.3))
	var path := PackedVector3Array()
	for p in line:
		path.append(Vector3(p.x, WALK_Y, p.y))
	if path.size() < 2:
		ped["active"] = false
		return
	ped["path"] = path
	ped["dist"] = _rng.randf_range(0.0, _length(path))
	ped["dir"] = 1.0 if _rng.randf() < 0.5 else -1.0
	ped["speed"] = _rng.randf_range(1.05, 1.6)
	ped["active"] = true


func _clear_ped_slot(ped: Dictionary) -> void:
	var v := int(ped["v"])
	var slot := int(ped["slot"])
	var hidden := Transform3D(Basis().scaled(Vector3.ZERO), Vector3(0, -900, 0))
	for k in 3:
		_ped_mm[v * 3 + k].multimesh.set_instance_transform(slot, hidden)


# ----------------------------------------------------------------------- gulls

func _update_gulls(delta: float) -> void:
	for i in _gulls.size():
		var g: Dictionary = _gulls[i]
		var radius := maxf(float(g["r"]), 4.0)
		var ang: float = float(g["angle"]) + float(g["speed"]) * delta / radius
		g["angle"] = ang
		var c: Vector2 = g["c"]
		var pos := Vector3(c.x + cos(ang) * radius,
			float(g["h"]) + sin(_time * 0.6 + float(g["phase"])) * 1.4,
			c.y + sin(ang) * radius)
		var tangent := Vector2(-sin(ang), cos(ang))
		var yaw := atan2(tangent.x, tangent.y)
		# Bank into the turn, the way a soaring gull holds its wings.
		var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.BACK, -0.24)
		var body_xf := Transform3D(basis, pos)
		_gull_mm[0].multimesh.set_instance_transform(i, body_xf)
		var flap := sin(_time * 8.5 + float(g["phase"])) * 0.42 + 0.12
		_gull_mm[1].multimesh.set_instance_transform(i,
			body_xf * Transform3D(Basis(Vector3.BACK, flap), Vector3(0, 0.04, 0)))
		_gull_mm[2].multimesh.set_instance_transform(i,
			body_xf * Transform3D(Basis(Vector3.BACK, -flap), Vector3(0, 0.04, 0)))


func _new_gull(g: Dictionary, near: Vector3) -> void:
	var angle := _rng.randf() * TAU
	var dist := _rng.randf_range(50.0, 180.0)
	g["c"] = Vector2(near.x + cos(angle) * dist, near.z + sin(angle) * dist)
	g["r"] = _rng.randf_range(18.0, 58.0)
	g["h"] = _rng.randf_range(13.0, 34.0)
	g["speed"] = _rng.randf_range(5.0, 8.5)
	g["angle"] = _rng.randf() * TAU
	g["phase"] = _rng.randf() * TAU


func _recycle(pos: Vector3) -> void:
	var flat := Vector2(pos.x, pos.z)
	for ped in _peds:
		var path: PackedVector3Array = ped["path"]
		var here := Vector2(1e9, 1e9)
		if path.size() >= 2:
			var sample := _sample(path, float(ped["dist"]))
			var p: Vector3 = sample["pos"]
			here = Vector2(p.x, p.z)
		if not bool(ped.get("active", false)) or here.distance_to(flat) > PED_LEASH:
			_clear_ped_slot(ped)
			_spawn_ped(ped, pos)
	for g in _gulls:
		var c: Vector2 = g["c"]
		if c.distance_to(flat) > GULL_LEASH:
			_new_gull(g, pos)


# -------------------------------------------------------------------- geometry

func _build_street_cache() -> void:
	var kinds: Array[String] = ["residential", "unclassified", "tertiary", "secondary",
		"primary", "living_street", "pedestrian"]
	for s in PortMelbourneData.streets():
		if not bool(s.get("drivable", true)):
			continue
		if not kinds.has(str(s["kind"])):
			continue
		if str(s["name"]).is_empty():
			continue
		var pts: PackedVector2Array = s["pts"]
		if pts.size() < 3:
			continue
		if float(s["width"]) < 5.0:
			continue
		var idx := _streets.size()
		_streets.append(s)
		for i in range(pts.size() - 1):
			var a := pts[i]
			var b := pts[i + 1]
			var steps := maxi(1, int(a.distance_to(b) / 120.0))
			for st in steps + 1:
				var q := a.lerp(b, float(st) / float(steps))
				var key := Vector2i(int(floor(q.x / 160.0)), int(floor(q.y / 160.0)))
				if not _grid.has(key):
					_grid[key] = [] as Array[int]
				var bucket: Array = _grid[key]
				if bucket.is_empty() or int(bucket[bucket.size() - 1]) != idx:
					bucket.append(idx)


func _nearby_way(p: Vector2, radius: float) -> Dictionary:
	if _streets.is_empty():
		return {}
	var base := Vector2i(int(floor(p.x / 160.0)), int(floor(p.y / 160.0)))
	var reach := int(ceil(radius / 160.0))
	var best: Dictionary = {}
	var best_d := radius * radius
	for dx in range(-reach, reach + 1):
		for dz in range(-reach, reach + 1):
			var key := Vector2i(base.x + dx, base.y + dz)
			if not _grid.has(key):
				continue
			for idx in _grid[key]:
				var way: Dictionary = _streets[int(idx)]
				var d := _dist_to_line(p, way["pts"] as PackedVector2Array)
				if d < best_d:
					best_d = d
					best = way
	return best


func _dist_to_line(p: Vector2, pts: PackedVector2Array) -> float:
	var best := 1e20
	for i in range(pts.size() - 1):
		var a := pts[i]
		var b := pts[i + 1]
		var ab := b - a
		var len_sq := ab.length_squared()
		if len_sq < 0.0001:
			continue
		var t := clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
		best = minf(best, p.distance_squared_to(a + ab * t))
	return best


func _offset_line(pts: PackedVector2Array, lateral: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in pts.size():
		var prev := pts[maxi(0, i - 1)]
		var next := pts[mini(pts.size() - 1, i + 1)]
		var dir := next - prev
		if dir.length_squared() < 0.0001:
			dir = Vector2(0, 1)
		dir = dir.normalized()
		out.append(pts[i] + Vector2(dir.y, -dir.x) * lateral)
	return out


func _length(pts: PackedVector3Array) -> float:
	var total := 0.0
	for i in range(pts.size() - 1):
		total += Vector2(pts[i].x, pts[i].z).distance_to(Vector2(pts[i + 1].x, pts[i + 1].z))
	return total


## Position and forward direction at a distance along a flat polyline.
func _sample(pts: PackedVector3Array, dist: float) -> Dictionary:
	var remaining := maxf(dist, 0.0)
	for i in range(pts.size() - 1):
		var a := pts[i]
		var b := pts[i + 1]
		var seg := Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))
		if seg < 0.0001:
			continue
		if remaining <= seg:
			var t := remaining / seg
			return {"pos": a.lerp(b, t), "dir": (b - a).normalized()}
		remaining -= seg
	var last := pts[pts.size() - 1]
	var back := pts[pts.size() - 2]
	return {"pos": last, "dir": (last - back).normalized()}
