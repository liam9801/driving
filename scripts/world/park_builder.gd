class_name ParkBuilder
extends RefCounted
## Every reserve, oval, garden, playground and patch of bushland in the survey,
## filled from its real OpenStreetMap outline instead of a guessed circle:
## grass inside the actual boundary, real oval/tennis/soccer markings fitted to
## the real pitch, goal posts, playground equipment, benches and trees.

const SURFACE_Y := 0.012
const MARK_Y := 0.03
const MAX_TREES := 1700

const GRASS_COLORS: Dictionary = {
	"park": Color(0.3, 0.47, 0.23),
	"garden": Color(0.34, 0.49, 0.27),
	"playground": Color(0.42, 0.45, 0.31),
	"pitch": Color(0.27, 0.45, 0.2),
	"grass": Color(0.33, 0.44, 0.24),
	"sports": Color(0.3, 0.43, 0.24),
	"track": Color(0.36, 0.35, 0.3),
	"golf": Color(0.29, 0.46, 0.21),
	"stadium": Color(0.3, 0.44, 0.22),
	"forest": Color(0.2, 0.33, 0.16),
	"scrub": Color(0.31, 0.38, 0.22),
	"wetland": Color(0.26, 0.36, 0.22),
	"cemetery": Color(0.3, 0.4, 0.26),
	"allotments": Color(0.36, 0.4, 0.22),
	"farmland": Color(0.34, 0.4, 0.22),
}

const MARK := Color(0.93, 0.93, 0.9)
const LINE_W := 0.14
const NO_TREES: Array[String] = ["pitch", "stadium", "track", "sports", "allotments",
	"farmland", "wetland", "playground"]

var parks: int = 0
var trees: int = 0

var _pitch_polys: Array[PackedVector2Array] = []
var _pitch_rects: Array[Rect2] = []
var _water_polys: Array[PackedVector2Array] = []
var _water_rects: Array[Rect2] = []
var _tree_xforms: Array[Transform3D] = []
var _tree_colors: Array[Color] = []


func build(world: WorldBuilder) -> void:
	_index_water()
	var all := PortMelbourneData.parks()
	var minb := PortMelbourneData.MAP_MIN - Vector2(260.0, 260.0)
	var maxb := PortMelbourneData.MAP_MAX + Vector2(260.0, 260.0)
	for entry in all:
		var park: Dictionary = entry
		var poly: PackedVector2Array = park["poly"]
		if poly.size() < 3:
			continue
		var c: Vector2 = park["centroid"]
		if c.x < minb.x or c.x > maxb.x or c.y < minb.y or c.y > maxb.y:
			continue
		var kind: String = park["kind"]
		if kind == "pitch" or kind == "stadium" or kind == "sports":
			_pitch_polys.append(poly)
			_pitch_rects.append(_bounds(poly))
		# A 2 km park does not fit in one 500 m chunk; put the big ones in the
		# chunk that is never distance-culled (the one with the ground slab).
		var anchor := c if float(park["area"]) < 200000.0 else Vector2.ZERO
		var kit := world.kit_at(anchor)
		var col: Color = GRASS_COLORS.get(kind, Color(0.31, 0.44, 0.24))
		kit.add_polygon("grass", poly, SURFACE_Y, col)
		parks += 1
		_markings(world, park, poly)
		if kind == "playground" or str(park["name"]).to_lower().contains("playground"):
			_playground(world, c)
		if kind not in ["track", "cemetery"]:
			_benches(world, poly, c)
		_scatter_trees(park, poly, c)

	_build_trees(world)
	print("[ParkBuilder] %d open spaces, %d park trees" % [parks, trees])


func _index_water() -> void:
	for wp in PortMelbourneData.water_polygons():
		var poly: PackedVector2Array = wp["poly"]
		if poly.size() < 4:
			continue
		var r := _bounds(poly)
		if r.size.x * r.size.y < 1500.0:
			continue
		_water_polys.append(poly)
		_water_rects.append(r)


func _bounds(poly: PackedVector2Array) -> Rect2:
	var lo := poly[0]
	var hi := poly[0]
	for p in poly:
		lo.x = minf(lo.x, p.x)
		lo.y = minf(lo.y, p.y)
		hi.x = maxf(hi.x, p.x)
		hi.y = maxf(hi.y, p.y)
	return Rect2(lo, hi - lo)


# ------------------------------------------------------------------- markings

func _markings(world: WorldBuilder, park: Dictionary, poly: PackedVector2Array) -> void:
	var kind: String = park["kind"]
	if kind == "track":
		var box := _bounds(poly)
		var c := box.get_center()
		var radii := box.size * 0.5 * 0.88
		_oval_band(world, c, radii, 7.0, Color(0.55, 0.3, 0.22))
		return
	if kind not in ["pitch", "stadium", "sports"]:
		return
	if park["area"] < 420.0:
		return
	var box := _bounds(poly)
	var c := box.get_center()
	var half := box.size * 0.5 * 0.86
	var sport := _sport_for(park)
	var kit := world.kit_at(c)
	var y := MARK_Y
	match sport:
		"oval":
			var radii := half * 0.92
			_oval(kit, c, radii, y, LINE_W, MARK)
			_circle(kit, c, minf(radii.x, radii.y) * 0.22, y, LINE_W, MARK)
			_goal_posts(kit, c + Vector2(radii.x * 0.97, 0.0), 1.0, 4, true)
			_goal_posts(kit, c - Vector2(radii.x * 0.97, 0.0), 1.0, 4, true)
		"tennis":
			_rect_lines(kit, c, half, y, LINE_W, MARK)
			_rect_lines(kit, c, half * Vector2(0.62, 0.78), y, LINE_W * 0.8, MARK)
			kit.add_wall("marking", Vector3(c.x, y, c.y - half.y), Vector3(c.x, y, c.y + half.y),
				0.08, 0.9, Color(0.24, 0.25, 0.27))
		"court":
			_rect_lines(kit, c, half, y, LINE_W, MARK)
			_circle(kit, c, minf(half.x, half.y) * 0.32, y, LINE_W, MARK)
			kit.add_wall("marking", Vector3(c.x, y, c.y - half.y), Vector3(c.x, y, c.y + half.y),
				0.08, 0.32, Color(0.85, 0.85, 0.82))
		"soccer":
			_rect_lines(kit, c, half, y, LINE_W, MARK)
			kit.add_wall("marking", Vector3(c.x, y, c.y - half.y), Vector3(c.x, y, c.y + half.y),
				LINE_W, 0.02, MARK)
			_circle(kit, c, minf(half.x, half.y) * 0.28, y, LINE_W, MARK)
			_goal_posts(kit, c + Vector2(half.x * 0.92, 0.0), 2.44, 2, false)
			_goal_posts(kit, c - Vector2(half.x * 0.92, 0.0), 2.44, 2, false)
		"bowls":
			_rect_lines(kit, c, half, y, LINE_W, MARK)
			kit.add_wall("marking", Vector3(c.x - half.x, y, c.y), Vector3(c.x + half.x, y, c.y),
				LINE_W, 0.02, MARK)
		_:
			_rect_lines(kit, c, half, y, LINE_W, MARK)


func _sport_for(park: Dictionary) -> String:
	var sp := str(park.get("sport", "")).to_lower()
	var name := str(park.get("name", "")).to_lower()
	if sp in ["australian_football", "cricket"] or "oval" in name or "cricket" in name:
		return "oval"
	if sp == "tennis" or "tennis" in name:
		return "tennis"
	if sp in ["soccer", "football"] or "soccer" in name:
		return "soccer"
	if sp in ["netball", "basketball"] or "court" in name:
		return "court"
	if sp == "bowls" or "bowl" in name:
		return "bowls"
	return ""


func _rect_lines(kit: MeshKit, c: Vector2, half: Vector2, y: float, w: float, col: Color) -> void:
	var a := c + Vector2(-half.x, -half.y)
	var b := c + Vector2(half.x, -half.y)
	var d := c + Vector2(half.x, half.y)
	var e := c + Vector2(-half.x, half.y)
	kit.add_wall("marking", Vector3(a.x, y, a.y), Vector3(b.x, y, b.y), w, 0.02, col)
	kit.add_wall("marking", Vector3(b.x, y, b.y), Vector3(d.x, y, d.y), w, 0.02, col)
	kit.add_wall("marking", Vector3(d.x, y, d.y), Vector3(e.x, y, e.y), w, 0.02, col)
	kit.add_wall("marking", Vector3(e.x, y, e.y), Vector3(a.x, y, a.y), w, 0.02, col)


func _oval(kit: MeshKit, c: Vector2, radii: Vector2, y: float, w: float, col: Color) -> void:
	var segments := 56
	var inner := radii - Vector2(w * 0.5, w * 0.5)
	var outer := radii + Vector2(w * 0.5, w * 0.5)
	for i in segments:
		var t0 := TAU * float(i) / float(segments)
		var t1 := TAU * float(i + 1) / float(segments)
		var i0 := c + Vector2(cos(t0) * inner.x, sin(t0) * inner.y)
		var i1 := c + Vector2(cos(t1) * inner.x, sin(t1) * inner.y)
		var o0 := c + Vector2(cos(t0) * outer.x, sin(t0) * outer.y)
		var o1 := c + Vector2(cos(t1) * outer.x, sin(t1) * outer.y)
		kit.add_quad_out("marking", Vector3(i0.x, y, i0.y), Vector3(i1.x, y, i1.y),
			Vector3(o1.x, y, o1.y), Vector3(o0.x, y, o0.y), col, Vector3(c.x, y - 1.0, c.y))


func _oval_band(world: WorldBuilder, c: Vector2, radii: Vector2, width: float, col: Color) -> void:
	var kit := world.kit_at(c)
	var segments := 48
	var inner := radii - Vector2(width, width)
	for i in segments:
		var t0 := TAU * float(i) / float(segments)
		var t1 := TAU * float(i + 1) / float(segments)
		var i0 := c + Vector2(cos(t0) * inner.x, sin(t0) * inner.y)
		var i1 := c + Vector2(cos(t1) * inner.x, sin(t1) * inner.y)
		var o0 := c + Vector2(cos(t0) * radii.x, sin(t0) * radii.y)
		var o1 := c + Vector2(cos(t1) * radii.x, sin(t1) * radii.y)
		kit.add_quad_out("path", Vector3(i0.x, MARK_Y, i0.y), Vector3(i1.x, MARK_Y, i1.y),
			Vector3(o1.x, MARK_Y, o1.y), Vector3(o0.x, MARK_Y, o0.y), col,
			Vector3(c.x, MARK_Y - 1.0, c.y))
	# White lane lines.
	for lane in 3:
		var r := radii - Vector2(width * (0.25 + 0.25 * float(lane)), width * (0.25 + 0.25 * float(lane)))
		_oval(kit, c, r, MARK_Y + 0.01, 0.06, Color(0.9, 0.9, 0.88))


func _circle(kit: MeshKit, c: Vector2, r: float, y: float, w: float, col: Color) -> void:
	_oval(kit, c, Vector2(r, r), y, w, col)


func _goal_posts(kit: MeshKit, at: Vector2, height: float, count: int, oval: bool) -> void:
	var spacing := 1.4 if oval else 3.66
	for i in count:
		var offset := (float(i) - float(count - 1) * 0.5) * spacing
		var tall := height if not oval else (2.6 if absf(offset) < 1.5 else 1.4)
		var p := Vector3(at.x, SURFACE_Y, at.y + offset)
		kit.add_cylinder("trim", p, 0.09, 0.08, tall, Color(0.95, 0.95, 0.93), 6)
		kit.add_box("trim", p + Vector3(0, tall, 0), Vector3(0.18, 0.18, 0.18),
			Color(0.95, 0.95, 0.93))
	if not oval:
		# Crossbar and a shallow net.
		kit.add_box("trim", Vector3(at.x, SURFACE_Y + height, at.y), Vector3(0.1, 0.1, spacing * 2.0),
			Color(0.95, 0.95, 0.93))
		kit.add_box("glass", Vector3(at.x + 0.7, SURFACE_Y + height * 0.5, at.y),
			Vector3(1.4, height, spacing * 2.0), Color(0.85, 0.88, 0.9, 0.25))


# ---------------------------------------------------------------- playgrounds

func _playground(world: WorldBuilder, c: Vector2) -> void:
	var kit := world.kit_at(c)
	kit.add_disc("sand", Vector3(c.x, SURFACE_Y + 0.01, c.y), 11.0, Color(0.62, 0.55, 0.4), 24)
	var base := Vector3(c.x + 4.0, SURFACE_Y, c.y + 2.0)
	# Swing frame.
	for side in [-2.4, 2.4]:
		kit.add_cylinder("metal", base + Vector3(0, 0, side), 0.08, 0.07, 2.5,
			Color(0.36, 0.48, 0.52), 6)
	kit.add_box("metal", base + Vector3(0, 2.5, 0), Vector3(0.12, 0.12, 5.0),
		Color(0.36, 0.48, 0.52))
	for i in 2:
		var sx := base.x
		var sz := base.z - 1.1 + float(i) * 2.2
		for chain in [-0.25, 0.25]:
			kit.add_beam("darkmetal", Vector3(sx, 2.45, sz + chain),
				Vector3(sx, 0.75, sz + chain), 0.03, Color(0.2, 0.2, 0.22))
		kit.add_box("trim", Vector3(sx, 0.7, sz), Vector3(0.5, 0.08, 0.5),
			Color(0.85, 0.22, 0.2))
	# Slide.
	var slide := Vector3(c.x - 4.5, SURFACE_Y, c.y + 2.5)
	kit.add_box("timber", slide + Vector3(0, 1.2, 0), Vector3(1.4, 2.4, 1.4),
		Color(0.5, 0.38, 0.25))
	kit.add_box("metal", slide + Vector3(0, 2.5, 0), Vector3(1.6, 0.12, 1.6),
		Color(0.3, 0.42, 0.48))
	kit.add_beam("metal", slide + Vector3(0.7, 2.3, 0), slide + Vector3(3.4, 0.3, 0),
		0.9, Color(0.85, 0.62, 0.2))
	# Spring riders.
	for i in 3:
		var rp := Vector3(c.x - 1.0 + float(i) * 2.4, SURFACE_Y, c.y - 5.0)
		kit.add_cylinder("metal", rp, 0.09, 0.07, 0.55, Color(0.5, 0.5, 0.52), 6)
		kit.add_box("trim", rp + Vector3(0, 0.7, 0), Vector3(0.7, 0.35, 0.4),
			Color(0.2, 0.55, 0.8))


func _benches(world: WorldBuilder, poly: PackedVector2Array, c: Vector2) -> void:
	if poly.size() < 3:
		return
	var placed := 0
	for i in range(0, poly.size(), maxi(1, poly.size() / 3)):
		var p := poly[i]
		var dir := (c - p)
		if dir.length() < 6.0:
			continue
		var q := p + dir.normalized() * 2.2
		if not Geometry2D.is_point_in_polygon(q, poly):
			q = p.lerp(c, 0.12)
		var yaw := atan2(dir.x, dir.y)
		_bench(world.kit_at(q), q, yaw)
		placed += 1
		if placed >= 2:
			return


func _bench(kit: MeshKit, p: Vector2, yaw: float) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var wood := Color(0.47, 0.33, 0.21)
	kit.add_box_basis("timber", Vector3(p.x, 0.48, p.y), Vector3(1.9, 0.09, 0.46), wood, basis)
	kit.add_box_basis("timber", Vector3(p.x, 0.86, p.y), Vector3(1.9, 0.4, 0.07), wood, basis)
	for side in [-0.75, 0.75]:
		var leg := Vector3(p.x, 0.24, p.y) + basis * Vector3(side, 0.0, 0.0)
		kit.add_box_basis("darkmetal", leg, Vector3(0.08, 0.48, 0.42),
			Color(0.22, 0.23, 0.25), basis)


# --------------------------------------------------------------------- trees

func _scatter_trees(park: Dictionary, poly: PackedVector2Array, c: Vector2) -> void:
	var kind: String = park["kind"]
	if kind in NO_TREES:
		return
	var area: float = park["area"]
	if area < 500.0:
		return
	var budget := clampi(int(area / 320.0), 1, 16)
	if kind == "forest":
		budget = clampi(int(area / 190.0), 2, 22)
	if _tree_xforms.size() >= MAX_TREES:
		return
	var box := _bounds(poly)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2i(int(c.x), int(c.y))) ^ int(area)
	var placed := 0
	var attempts := budget * 26
	for i in attempts:
		if placed >= budget:
			break
		var p := Vector2(rng.randf_range(box.position.x, box.end.x),
			rng.randf_range(box.position.y, box.end.y))
		if not Geometry2D.is_point_in_polygon(p, poly):
			continue
		if _edge_distance(p, poly) < 4.5:
			continue
		if _blocked(p):
			continue
		if _near_tree(p, 6.5):
			continue
		var scale := rng.randf_range(0.8, 1.35)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(
			Vector3(scale, scale * rng.randf_range(0.9, 1.2), scale))
		_tree_xforms.append(Transform3D(basis, Vector3(p.x, SURFACE_Y, p.y)))
		var tint := rng.randf_range(0.85, 1.12)
		_tree_colors.append(Color(tint * rng.randf_range(0.9, 1.05), tint, tint * 0.9))
		placed += 1
		trees += 1


func _edge_distance(p: Vector2, poly: PackedVector2Array) -> float:
	var best := 1e20
	for i in range(poly.size() - 1):
		var q := Geometry2D.get_closest_point_to_segment(p, poly[i], poly[i + 1])
		best = minf(best, p.distance_to(q))
	return best


func _blocked(p: Vector2) -> bool:
	for i in _pitch_rects.size():
		if _pitch_rects[i].grow(2.0).has_point(p) and Geometry2D.is_point_in_polygon(p, _pitch_polys[i]):
			return true
	for i in _water_rects.size():
		if _water_rects[i].has_point(p) and Geometry2D.is_point_in_polygon(p, _water_polys[i]):
			return true
	return false


func _near_tree(p: Vector2, spacing: float) -> bool:
	var s2 := spacing * spacing
	var start := maxi(0, _tree_xforms.size() - 220)
	for i in range(start, _tree_xforms.size()):
		var t := _tree_xforms[i].origin
		if Vector2(t.x - p.x, t.z - p.y).length_squared() < s2:
			return true
	return false


func _build_trees(world: WorldBuilder) -> void:
	if _tree_xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _tree_mesh()
	mm.instance_count = _tree_xforms.size()
	for i in _tree_xforms.size():
		mm.set_instance_transform(i, _tree_xforms[i])
		mm.set_instance_color(i, _tree_colors[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "ParkTrees"
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.94
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mmi.material_override = mat
	world.add_child(mmi)


## A ~90-triangle plane tree: trunk, three canopy lobes, each lobe 6x3 quads.
func _tree_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_cylinder(st, Vector3.ZERO, 0.17, 0.28, 3.0, Color(0.34, 0.26, 0.19), 6)
	_sphere(st, Vector3(0.0, 3.55, 0.0), 1.55, Color(0.24, 0.4, 0.21), 4, 6)
	_sphere(st, Vector3(0.95, 3.0, 0.4), 1.05, Color(0.28, 0.45, 0.24), 4, 6)
	_sphere(st, Vector3(-0.85, 3.1, -0.5), 1.0, Color(0.21, 0.36, 0.19), 4, 6)
	st.generate_normals()
	return st.commit()


func _cylinder(st: SurfaceTool, base: Vector3, r_bottom: float, r_top: float,
		height: float, color: Color, segments: int) -> void:
	var top := base + Vector3(0, height, 0)
	for i in segments:
		var a0 := TAU * float(i) / float(segments)
		var a1 := TAU * float(i + 1) / float(segments)
		var b0 := base + Vector3(cos(a0) * r_bottom, 0, sin(a0) * r_bottom)
		var b1 := base + Vector3(cos(a1) * r_bottom, 0, sin(a1) * r_bottom)
		var t0 := top + Vector3(cos(a0) * r_top, 0, sin(a0) * r_top)
		var t1 := top + Vector3(cos(a1) * r_top, 0, sin(a1) * r_top)
		for v in [b0, b1, t1, b0, t1, t0]:
			st.set_color(color)
			st.set_normal((v - base - Vector3(0, height * 0.5, 0)).normalized())
			st.add_vertex(v)


func _sphere(st: SurfaceTool, center: Vector3, radius: float, color: Color,
		rings: int, segs: int) -> void:
	for r in rings:
		var p0 := PI * float(r) / float(rings)
		var p1 := PI * float(r + 1) / float(rings)
		for s in segs:
			var t0 := TAU * float(s) / float(segs)
			var t1 := TAU * float(s + 1) / float(segs)
			var v00 := center + Vector3(sin(p0) * cos(t0), cos(p0), sin(p0) * sin(t0)) * radius
			var v01 := center + Vector3(sin(p0) * cos(t1), cos(p0), sin(p0) * sin(t1)) * radius
			var v10 := center + Vector3(sin(p1) * cos(t0), cos(p1), sin(p1) * sin(t0)) * radius
			var v11 := center + Vector3(sin(p1) * cos(t1), cos(p1), sin(p1) * sin(t1)) * radius
			for v in [v00, v01, v11, v00, v11, v10]:
				st.set_color(color)
				st.set_normal((v - center).normalized())
				st.add_vertex(v)
