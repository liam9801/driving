class_name MeshKit
extends RefCounted
## Vertex-coloured, material-batched geometry builder.
##
## The whole suburb is generated into a handful of merged ArrayMeshes (one per
## material family) so an iPad can draw thousands of buildings in a few dozen
## draw calls. Surfaces are built with outward-facing normals and two-sided
## materials, which also makes the generated shells robust against winding
## mistakes in complex roof/prism geometry.

var uv_scale: float = 0.25
## Applied to every vertex/normal emitted while set, so a whole house can be
## authored in local space and stamped at its real position and orientation.
var xform: Transform3D = Transform3D.IDENTITY

## Per-face brightness jitter, which breaks up the flat, single-colour walls
## that merged vertex-coloured geometry otherwise produces.
var shade_jitter: float = 0.0
## Darkens geometry near the ground, standing in for the contact shadow and
## grime that real buildings have at their base.
var ground_shade: float = 0.0
var shade_height: float = 2.2

var _surfaces: Dictionary = {}
var _tri_counts: Dictionary = {}
var _mat_keys: Array[String] = []
static var _texture_cache: Dictionary = {}
static var _normal_cache: Dictionary = {}


func _surface(key: String) -> SurfaceTool:
	var st: SurfaceTool = _surfaces.get(key)
	if st == null:
		st = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_surfaces[key] = st
		_tri_counts[key] = 0
		_mat_keys.append(key)
	return st


func _emit(key: String, verts: Array[Vector3], normal: Vector3, color: Color) -> void:
	var st := _surface(key)
	var n := (xform.basis * normal)
	if n.length_squared() > 1e-9:
		n = n.normalized()
	else:
		n = Vector3.UP
	var face := Color(color)
	if shade_jitter > 0.0 and verts.size() >= 3:
		var centroid: Vector3 = (verts[0] + verts[1] + verts[2]) / 3.0
		var cell := Vector3i(floori(centroid.x * 1.7), floori(centroid.y * 1.7),
			floori(centroid.z * 1.7))
		var roll: float = float(hash(cell) % 1000) / 1000.0 - 0.5
		var f: float = 1.0 + roll * 2.0 * shade_jitter
		face = Color(face.r * f, face.g * f, face.b * f, face.a)
	for v in verts:
		var tv := xform * v
		st.set_normal(n)
		st.set_color(_shade(face, tv))
		st.set_uv(Vector2(tv.x, tv.z) * uv_scale)
		st.add_vertex(tv)
	_tri_counts[key] = int(_tri_counts.get(key, 0)) + 1


func _shade(c: Color, p: Vector3) -> Color:
	if ground_shade <= 0.0:
		return c
	var t: float = clampf(p.y / maxf(shade_height, 0.01), 0.0, 1.0)
	var f: float = lerpf(1.0 - ground_shade, 1.0, t)
	return Color(c.r * f, c.g * f, c.b * f, c.a)


func triangle_count() -> int:
	var total: int = 0
	for k in _tri_counts.keys():
		total += int(_tri_counts[k])
	return total


func is_empty() -> bool:
	return triangle_count() == 0


## Triangle with an explicit normal, winding corrected so the face points away
## from an interior reference point.
func add_tri_out(key: String, a: Vector3, b: Vector3, c: Vector3, color: Color,
		interior: Vector3) -> void:
	_add_tri_safe(key, a, b, c, color, interior)


func add_quad_out(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		color: Color, interior: Vector3) -> void:
	_add_tri_safe(key, a, b, c, color, interior)
	_add_tri_safe(key, a, c, d, color, interior)


func _add_tri_safe(key: String, a: Vector3, b: Vector3, c: Vector3, color: Color,
		interior: Vector3) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-9:
		return
	n = n.normalized()
	var face_center := (a + b + c) / 3.0
	if n.dot(face_center - interior) < 0.0:
		var tmp := b
		b = c
		c = tmp
		n = -n
	_emit(key, [a, b, c] as Array[Vector3], n, color)


func add_tri_up(key: String, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-9:
		return
	n = n.normalized()
	if n.y < 0.0:
		var tmp := b
		b = c
		c = tmp
		n = -n
	_emit(key, [a, b, c] as Array[Vector3], n, color)


func add_box(key: String, center: Vector3, size: Vector3, color: Color) -> void:
	add_box_basis(key, center, size, color, Basis.IDENTITY)


func add_box_basis(key: String, center: Vector3, size: Vector3, color: Color,
		basis: Basis) -> void:
	var h := size * 0.5
	var hx := basis.x * h.x
	var hy := basis.y * h.y
	var hz := basis.z * h.z
	var p000 := center - hx - hy - hz
	var p100 := center + hx - hy - hz
	var p110 := center + hx + hy - hz
	var p010 := center - hx + hy - hz
	var p001 := center - hx - hy + hz
	var p101 := center + hx - hy + hz
	var p111 := center + hx + hy + hz
	var p011 := center - hx + hy + hz
	# bottom (-Y), top (+Y)
	add_quad_out(key, p000, p100, p110, p010, color, center)
	add_quad_out(key, p001, p101, p111, p011, color, center)
	# -Z, +Z
	add_quad_out(key, p000, p100, p101, p001, color, center)
	add_quad_out(key, p010, p110, p111, p011, color, center)
	# -X, +X
	add_quad_out(key, p000, p010, p011, p001, color, center)
	add_quad_out(key, p100, p110, p111, p101, color, center)


## Axis-aligned box from a min/max pair.
func add_box_minmax(key: String, lo: Vector3, hi: Vector3, color: Color) -> void:
	add_box(key, (lo + hi) * 0.5, hi - lo, color)


## Cylinder / truncated cone standing on `base` and growing along `axis`.
func add_cylinder(key: String, base: Vector3, radius_bottom: float, radius_top: float,
		height: float, color: Color, sides: int = 10, axis: Vector3 = Vector3.UP,
		caps: bool = true) -> void:
	axis = axis.normalized()
	var up := axis
	var ref := Vector3.RIGHT if absf(up.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var u := ref.cross(up).normalized()
	var v := up.cross(u)
	var sides_i: int = maxi(3, sides)
	var top := base + up * height
	var interior := base + up * (height * 0.5)
	for i in sides_i:
		var a0 := TAU * float(i) / float(sides_i)
		var a1 := TAU * float(i + 1) / float(sides_i)
		var d0 := u * cos(a0) + v * sin(a0)
		var d1 := u * cos(a1) + v * sin(a1)
		var b0 := base + d0 * radius_bottom
		var b1 := base + d1 * radius_bottom
		var t0 := top + d0 * radius_top
		var t1 := top + d1 * radius_top
		var n := (d0 + d1).normalized()
		var slope := (radius_bottom - radius_top) / maxf(height, 0.001)
		var nn := (n + up * slope).normalized()
		var st := _surface(key)
		# side quad (two triangles share the normal)
		_emit_raw(st, b0, b1, t1, nn, color)
		_emit_raw(st, b0, t1, t0, nn, color)
		if caps:
			add_tri_out(key, base, b1, b0, color, base - up)
			add_tri_out(key, top, t0, t1, color, top + up)


func add_sphere(key: String, center: Vector3, radius: float, color: Color,
		rings: int = 5, segs: int = 8) -> void:
	var rings_i: int = maxi(2, rings)
	var segs_i: int = maxi(3, segs)
	for r in rings_i:
		var phi0 := PI * float(r) / float(rings_i)
		var phi1 := PI * float(r + 1) / float(rings_i)
		for s in segs_i:
			var th0 := TAU * float(s) / float(segs_i)
			var th1 := TAU * float(s + 1) / float(segs_i)
			var p00 := center + Vector3(sin(phi0) * cos(th0), cos(phi0), sin(phi0) * sin(th0)) * radius
			var p01 := center + Vector3(sin(phi0) * cos(th1), cos(phi0), sin(phi0) * sin(th1)) * radius
			var p10 := center + Vector3(sin(phi1) * cos(th0), cos(phi1), sin(phi1) * sin(th0)) * radius
			var p11 := center + Vector3(sin(phi1) * cos(th1), cos(phi1), sin(phi1) * sin(th1)) * radius
			_emit_oriented_smooth(key, p00, p01, p11, center, color)
			_emit_oriented_smooth(key, p00, p11, p10, center, color)


func _emit_oriented_smooth(key: String, a: Vector3, b: Vector3, c: Vector3,
		center: Vector3, color: Color) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-9:
		return
	var fc := (a + b + c) / 3.0
	if n.dot(fc - center) < 0.0:
		var tmp := b
		b = c
		c = tmp
		n = -n
	_emit(key, [a, b, c] as Array[Vector3], n.normalized(), color)


func _emit_raw(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3,
		color: Color) -> void:
	var tn := (xform.basis * n)
	if tn.length_squared() > 1e-9:
		tn = tn.normalized()
	else:
		tn = Vector3.UP
	for v in [a, b, c] as Array[Vector3]:
		var tv := xform * v
		st.set_normal(tn)
		st.set_color(_shade(color, tv))
		st.set_uv(Vector2(tv.x, tv.z) * uv_scale)
		st.add_vertex(tv)


## Horizontal disc facing +Y.
func add_disc(key: String, center: Vector3, radius: float, color: Color,
		sides: int = 20) -> void:
	var sides_i: int = maxi(3, sides)
	for i in sides_i:
		var a0 := TAU * float(i) / float(sides_i)
		var a1 := TAU * float(i + 1) / float(sides_i)
		var p0 := center + Vector3(cos(a0), 0.0, sin(a0)) * radius
		var p1 := center + Vector3(cos(a1), 0.0, sin(a1)) * radius
		add_tri_up(key, center, p0, p1, color)


## Disc lying in the plane spanned by `basis.x`/`basis.y`, facing `basis.z`
## (sign faces, clock dials, lamp lenses).
func add_disc_oriented(key: String, center: Vector3, radius: float, color: Color,
		sides: int = 20, basis: Basis = Basis.IDENTITY) -> void:
	var sides_i: int = maxi(3, sides)
	var st := _surface(key)
	var normal := basis.z.normalized()
	for i in sides_i:
		var a0 := TAU * float(i) / float(sides_i)
		var a1 := TAU * float(i + 1) / float(sides_i)
		var p0 := center + (basis.x * cos(a0) + basis.y * sin(a0)) * radius
		var p1 := center + (basis.x * cos(a1) + basis.y * sin(a1)) * radius
		_emit_oriented_smooth(key, center, p0, p1, center - normal, color)


func add_disc_y(key: String, center: Vector3, radius: float, color: Color,
		sides: int = 20, basis: Basis = Basis.IDENTITY) -> void:
	add_disc_oriented(key, center, radius, color, sides, basis)


## Horizontal annulus, used for roundabout paint and wheel faces.
func add_ring(key: String, center: Vector3, r_in: float, r_out: float, color: Color,
		sides: int = 24) -> void:
	var sides_i: int = maxi(3, sides)
	for i in sides_i:
		var a0 := TAU * float(i) / float(sides_i)
		var a1 := TAU * float(i + 1) / float(sides_i)
		var o0 := center + Vector3(cos(a0), 0.0, sin(a0)) * r_out
		var o1 := center + Vector3(cos(a1), 0.0, sin(a1)) * r_out
		var i0 := center + Vector3(cos(a0), 0.0, sin(a0)) * r_in
		var i1 := center + Vector3(cos(a1), 0.0, sin(a1)) * r_in
		add_tri_up(key, i0, o0, o1, color)
		add_tri_up(key, i0, o1, i1, color)


## Hipped roof. `center.y` is the eave height; ridge runs along the long axis.
func add_roof_hip(key: String, center: Vector3, size: Vector2, ridge_y: float,
		color: Color, overhang: float = 0.45) -> void:
	var hx: float = size.x * 0.5 + overhang
	var hz: float = size.y * 0.5 + overhang
	var ey := center.y
	var cx := center.x
	var cz := center.z
	var interior := Vector3(cx, ey, cz)
	var a := Vector3(cx - hx, ey, cz - hz)
	var b := Vector3(cx + hx, ey, cz - hz)
	var c := Vector3(cx + hx, ey, cz + hz)
	var d := Vector3(cx - hx, ey, cz + hz)
	if absf(hx - hz) < 0.05:
		var apex := Vector3(cx, ridge_y, cz)
		add_tri_out(key, a, b, apex, color, interior)
		add_tri_out(key, b, c, apex, color, interior)
		add_tri_out(key, c, d, apex, color, interior)
		add_tri_out(key, d, a, apex, color, interior)
		return
	var ridge_half: float = absf(hx - hz)
	var r0: Vector3
	var r1: Vector3
	if hx > hz:
		r0 = Vector3(cx - ridge_half, ridge_y, cz)
		r1 = Vector3(cx + ridge_half, ridge_y, cz)
		add_quad_out(key, a, b, r1, r0, color, interior)  # north slope
		add_quad_out(key, c, d, r0, r1, color, interior)  # south slope
		add_tri_out(key, b, c, r1, color, interior)       # east hip
		add_tri_out(key, d, a, r0, color, interior)       # west hip
	else:
		r0 = Vector3(cx, ridge_y, cz - ridge_half)
		r1 = Vector3(cx, ridge_y, cz + ridge_half)
		add_quad_out(key, b, c, r1, r0, color, interior)
		add_quad_out(key, d, a, r0, r1, color, interior)
		add_tri_out(key, a, b, r0, color, interior)
		add_tri_out(key, c, d, r1, color, interior)


## Gabled roof with two slopes, ridge along X (axis == 0) or Z (axis == 1).
func add_roof_gable(key: String, center: Vector3, size: Vector2, ridge_y: float,
		color: Color, overhang: float = 0.4, axis: int = 0) -> void:
	var hx: float = size.x * 0.5 + overhang
	var hz: float = size.y * 0.5 + overhang
	var ey := center.y
	var cx := center.x
	var cz := center.z
	var interior := Vector3(cx, ey, cz)
	if axis == 0:
		var a := Vector3(cx - hx, ey, cz - hz)
		var b := Vector3(cx + hx, ey, cz - hz)
		var c := Vector3(cx + hx, ey, cz + hz)
		var d := Vector3(cx - hx, ey, cz + hz)
		var r0 := Vector3(cx - hx, ridge_y, cz)
		var r1 := Vector3(cx + hx, ridge_y, cz)
		add_quad_out(key, a, b, r1, r0, color, interior)
		add_quad_out(key, c, d, r0, r1, color, interior)
		add_tri_out(key, b, c, r1, color, interior)
		add_tri_out(key, d, a, r0, color, interior)
	else:
		var a := Vector3(cx - hx, ey, cz - hz)
		var b := Vector3(cx + hx, ey, cz - hz)
		var c := Vector3(cx + hx, ey, cz + hz)
		var d := Vector3(cx - hx, ey, cz + hz)
		var r0 := Vector3(cx, ridge_y, cz - hz)
		var r1 := Vector3(cx, ridge_y, cz + hz)
		add_quad_out(key, b, c, r1, r0, color, interior)
		add_quad_out(key, d, a, r0, r1, color, interior)
		add_tri_out(key, a, b, r0, color, interior)
		add_tri_out(key, c, d, r1, color, interior)


func add_flat_roof(key: String, center: Vector3, size: Vector2, color: Color,
		overhang: float = 0.25, parapet: float = 0.0) -> void:
	var hx: float = size.x * 0.5 + overhang
	var hz: float = size.y * 0.5 + overhang
	var y := center.y
	add_quad_out(key, Vector3(center.x - hx, y, center.z - hz),
		Vector3(center.x + hx, y, center.z - hz),
		Vector3(center.x + hx, y, center.z + hz),
		Vector3(center.x - hx, y, center.z + hz), color, center - Vector3(0, 1, 0))
	if parapet > 0.0:
		var t := 0.22
		add_box(key, Vector3(center.x, y + parapet * 0.5, center.z - hz), Vector3(hx * 2.0, parapet, t), color)
		add_box(key, Vector3(center.x, y + parapet * 0.5, center.z + hz), Vector3(hx * 2.0, parapet, t), color)
		add_box(key, Vector3(center.x - hx, y + parapet * 0.5, center.z), Vector3(t, parapet, hz * 2.0), color)
		add_box(key, Vector3(center.x + hx, y + parapet * 0.5, center.z), Vector3(t, parapet, hz * 2.0), color)


## Flat polygon (XZ) at height y, triangulated robustly.
func add_polygon(key: String, pts: PackedVector2Array, y: float, color: Color) -> void:
	if pts.size() < 3:
		return
	var tris := Geometry2D.triangulate_polygon(pts)
	if tris.is_empty():
		# Fallback fan for degenerate/self-intersecting footprints.
		for i in range(1, pts.size() - 1):
			add_tri_up(key, Vector3(pts[0].x, y, pts[0].y),
				Vector3(pts[i].x, y, pts[i].y), Vector3(pts[i + 1].x, y, pts[i + 1].y), color)
		return
	for i in range(0, tris.size() - 2, 3):
		var p0 := pts[tris[i]]
		var p1 := pts[tris[i + 1]]
		var p2 := pts[tris[i + 2]]
		add_tri_up(key, Vector3(p0.x, y, p0.y), Vector3(p1.x, y, p1.y),
			Vector3(p2.x, y, p2.y), color)


## Extrudes a 2D footprint (XZ) between two heights, with walls and a roof cap.
func add_extruded_polygon(key: String, pts: PackedVector2Array, base_y: float,
		top_y: float, wall_color: Color, roof_key: String, roof_color: Color) -> void:
	if pts.size() < 3:
		return
	var centroid := Vector2.ZERO
	for p in pts:
		centroid += p
	centroid /= float(pts.size())
	var interior := Vector3(centroid.x, (base_y + top_y) * 0.5, centroid.y)
	for i in pts.size():
		var p0 := pts[i]
		var p1 := pts[(i + 1) % pts.size()]
		var a := Vector3(p0.x, base_y, p0.y)
		var b := Vector3(p1.x, base_y, p1.y)
		var c := Vector3(p1.x, top_y, p1.y)
		var d := Vector3(p0.x, top_y, p0.y)
		add_quad_out(key, a, b, c, d, wall_color, interior)
	add_polygon(roof_key, pts, top_y, roof_color)


## Flat ribbon following a 3D polyline (roads, footpaths, paint, tyre marks).
func add_ribbon(key: String, pts: PackedVector3Array, half_width: float, color: Color,
		uv_length_scale: float = -1.0) -> void:
	if pts.size() < 2:
		return
	for i in range(pts.size() - 1):
		var a := pts[i]
		var b := pts[i + 1]
		var dir := b - a
		dir.y = 0.0
		if dir.length_squared() < 1e-8:
			continue
		dir = dir.normalized()
		var side := Vector3(-dir.z, 0.0, dir.x) * half_width
		var p0 := a - side
		var p1 := b - side
		var p2 := b + side
		var p3 := a + side
		add_tri_up(key, p0, p1, p2, color)
		add_tri_up(key, p0, p2, p3, color)


## Wall segment between two ground points (fences, low walls, rails).
func add_wall(key: String, a: Vector3, b: Vector3, thickness: float, height: float,
		color: Color) -> void:
	var dir := b - a
	dir.y = 0.0
	if dir.length_squared() < 1e-8:
		return
	var length := dir.length()
	var center := (a + b) * 0.5 + Vector3(0, height * 0.5, 0)
	var yaw := atan2(dir.x, dir.z)
	var basis := Basis(Vector3.UP, yaw + PI * 0.5)
	add_box_basis(key, center, Vector3(length, height, thickness), color, basis)


## Beam between any two 3D points (posts, poles, cables, veranda rails).
func add_beam(key: String, a: Vector3, b: Vector3, thickness: float, color: Color,
		thickness_b: float = -1.0) -> void:
	var dir := b - a
	var length := dir.length()
	if length < 0.0001:
		return
	var y_axis := dir / length
	var ref := Vector3.RIGHT if absf(y_axis.dot(Vector3.RIGHT)) < 0.95 else Vector3.FORWARD
	var x_axis := ref.cross(y_axis).normalized()
	var z_axis := x_axis.cross(y_axis)
	var basis := Basis(x_axis, y_axis, z_axis)
	var t2: float = thickness if thickness_b < 0.0 else thickness_b
	add_box_basis(key, (a + b) * 0.5, Vector3(thickness, length, t2), color, basis)


func commit(parent: Node3D, materials: Dictionary, cast_shadows: bool = true,
		name_prefix: String = "Batch") -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for key in _mat_keys:
		var st: SurfaceTool = _surfaces[key]
		var mesh := st.commit()
		if mesh == null or mesh.get_surface_count() == 0:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "%s_%s" % [name_prefix, key]
		mi.mesh = mesh
		var mat: Material = materials.get(key)
		if mat != null:
			mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		parent.add_child(mi)
		out.append(mi)
	_surfaces.clear()
	_tri_counts.clear()
	_mat_keys.clear()
	return out


## Shared material set used by the world, houses, furniture and shops.
##
## Geometry carries its real colour per vertex, so the textures here are
## near-white surface detail (brick courses, weatherboards, asphalt grain,
## grass mottle) multiplied into that colour instead of replacing it.
static func build_materials() -> Dictionary:
	var mats: Dictionary = {}
	mats["brick"] = _textured(Color.WHITE, 0.92, false, "brick", 1.0)
	mats["wall"] = _textured(Color.WHITE, 0.9, false, "stucco", 1.8)
	mats["render"] = _textured(Color.WHITE, 0.9, false, "stucco", 1.6)
	mats["roof"] = _textured(Color.WHITE, 0.86, false, "roofmetal", 0.9)
	mats["roof_tile"] = _textured(Color.WHITE, 0.9, false, "rooftile", 0.8)
	mats["trim"] = _mat(Color(0.98, 0.97, 0.95), 0.62, false, false)
	mats["timber"] = _textured(Color.WHITE, 0.9, false, "wood", 1.2)
	mats["glass"] = _mat(Color(1.0, 1.0, 1.0, 0.9), 0.06, true, true)
	# Curtains and interior lights behind some windows: a warm glow that reads
	# as a lived-in building at dusk instead of a grid of black rectangles.
	mats["glass_lit"] = _mat_emit(Color(0.80, 0.72, 0.55), Color(1.0, 0.84, 0.58), 0.5)
	mats["metal"] = _textured(Color.WHITE, 0.42, true, "brushed", 1.0)
	mats["darkmetal"] = _mat(Color(0.55, 0.57, 0.60), 0.5, false, true)
	mats["concrete"] = _textured(Color.WHITE, 0.9, false, "concrete", 1.6)
	mats["path"] = _textured(Color(0.72, 0.71, 0.68), 0.92, false, "concrete", 1.4)
	mats["road"] = _mat(Color(0.30, 0.31, 0.33), 0.9, false, false)
	mats["marking"] = _mat(Color(0.95, 0.95, 0.92), 0.75, false, false)
	mats["marking_yellow"] = _mat(Color(0.92, 0.75, 0.2), 0.75, false, false)
	mats["grass"] = _textured(Color.WHITE, 0.95, false, "grass", 0.45)
	mats["sand"] = _textured(Color(0.86, 0.81, 0.68), 0.95, false, "sand", 0.8)
	mats["foliage"] = _textured(Color.WHITE, 0.92, false, "foliage", 0.9)
	mats["bark"] = _textured(Color.WHITE, 0.95, false, "bark", 0.9)
	mats["sign"] = _mat(Color(0.95, 0.95, 0.95), 0.5, false, false)
	mats["emissive"] = _mat_emit(Color(1.0, 0.92, 0.72), Color(1.0, 0.86, 0.62), 3.0)
	mats["emissive_red"] = _mat_emit(Color(0.6, 0.05, 0.05), Color(1.0, 0.1, 0.08), 2.4)
	mats["emissive_green"] = _mat_emit(Color(0.05, 0.4, 0.15), Color(0.15, 1.0, 0.35), 2.2)
	mats["water"] = _mat(Color(0.13, 0.31, 0.4, 0.86), 0.06, true, false)
	mats["rust"] = _textured(Color.WHITE, 0.9, false, "rust", 1.0)
	mats["fabric"] = _textured(Color.WHITE, 0.95, false, "fabric", 1.5)
	# Kerbside cars: clean paint, matte rubber, polished chrome, lenses that are
	# almost dark in daylight because a parked car has its lights off.
	var paint := _mat(Color.WHITE, 0.34, false, true)
	paint.metallic = 0.4
	paint.rim_enabled = true
	paint.rim = 0.12
	paint.rim_tint = 0.5
	mats["paint"] = paint
	mats["rubber"] = _mat(Color(0.09, 0.09, 0.095), 0.86, false, false)
	mats["chrome"] = _mat(Color(0.92, 0.93, 0.95), 0.14, true, true)
	mats["light"] = _mat_emit(Color(0.88, 0.88, 0.84), Color(1.0, 0.95, 0.82), 0.3)
	mats["tail"] = _mat_emit(Color(0.46, 0.05, 0.05), Color(1.0, 0.12, 0.08), 0.25)
	return mats


static func _mat(albedo: Color, roughness: float, transparent: bool,
		metallic: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.roughness = roughness
	m.vertex_color_use_as_albedo = true
	# The palettes in the builders are authored as display (sRGB) colours.
	m.vertex_color_is_srgb = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if metallic:
		m.metallic = 0.55
	if transparent:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
	return m


static func _textured(albedo: Color, roughness: float, metallic: bool, kind: String,
		scale: float) -> StandardMaterial3D:
	var m := _mat(albedo, roughness, false, metallic)
	m.albedo_texture = _surface_texture(kind)
	m.albedo_texture_force_srgb = true
	# World-space triplanar projection: merged building shells have no usable
	# UVs of their own, and this keeps the grain consistent across every chunk.
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(scale, scale, scale)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	# Relief from the same pattern: brick courses, roof ribs and render grain
	# catch the low sun instead of reading as a printed flat colour.
	m.normal_enabled = true
	m.normal_texture = _normal_texture(kind)
	m.normal_scale = _normal_scale(kind)
	return m


## Normal map derived from the brightness pattern of the detail map, so every
## surface gets the bump of its own texture without a second authored asset.
static func _normal_texture(kind: String) -> ImageTexture:
	if _normal_cache.has(kind):
		return _normal_cache[kind] as ImageTexture
	var src := _surface_texture(kind).get_image()
	if src == null:
		return null
	if src.is_compressed():
		src.decompress()
	var w := src.get_width()
	var h := src.get_height()
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var strength := 2.1
	for y in h:
		for x in w:
			var l := _luma_at(src, x - 1, y, w, h)
			var r := _luma_at(src, x + 1, y, w, h)
			var u := _luma_at(src, x, y - 1, w, h)
			var d := _luma_at(src, x, y + 1, w, h)
			var n := Vector3((l - r) * strength, (u - d) * strength, 1.0).normalized()
			img.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_normal_cache[kind] = tex
	return tex


static func _luma_at(img: Image, x: int, y: int, w: int, h: int) -> float:
	var px := img.get_pixel(posmod(x, w), posmod(y, h))
	return px.r * 0.299 + px.g * 0.587 + px.b * 0.114


static func _normal_scale(kind: String) -> float:
	match kind:
		"brick", "rooftile":
			return 1.0
		"roofmetal", "concrete", "wood", "bark":
			return 0.85
		"grass", "foliage", "sand":
			return 0.5
		_:
			return 0.65


static func _surface_texture(kind: String) -> ImageTexture:
	if _texture_cache.has(kind):
		return _texture_cache[kind] as ImageTexture
	var tex := _make_texture(kind)
	_texture_cache[kind] = tex
	return tex


## Small, tileable, near-white detail maps generated once at start-up. Average
## brightness stays close to 1 so the vertex colours remain the real colour.
static func _make_texture(kind: String) -> ImageTexture:
	var size := 128
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(kind)
	for y in size:
		for x in size:
			var v := 0.95
			if kind == "brick":
				var row := int(float(y) / 16.0)
				var offset := 0 if row % 2 == 0 else 16
				var mx := (x + offset) % 32
				if y % 16 < 2 or mx < 2:
					v = 1.02
				else:
					var cell := Vector2i(int(float(x) / 32.0), row)
					v = 0.82 + float(hash(cell) % 1000) / 1000.0 * 0.20
				v += (rng.randf() - 0.5) * 0.05
			elif kind == "stucco":
				v = 0.94 + rng.randf() * 0.07
				if rng.randf() < 0.02:
					v *= 0.9
			elif kind == "roofmetal":
				v = 0.84 if x % 16 < 2 else 0.97 + rng.randf() * 0.05
			elif kind == "rooftile":
				var row2 := int(float(y) / 14.0)
				v = 0.82 if y % 14 < 2 else 0.9 + float(hash(Vector2i(int(float(x) / 18.0), row2)) % 100) / 100.0 * 0.14
			elif kind == "concrete":
				v = 0.91 + rng.randf() * 0.1
				if x % 64 < 1 or y % 64 < 1:
					v *= 0.9
			elif kind == "grass":
				var patch := float(hash(Vector2i(int(float(x) / 16.0), int(float(y) / 16.0))) % 100) / 100.0
				v = 0.78 + patch * 0.20 + rng.randf() * 0.1
			elif kind == "foliage":
				v = 0.72 + rng.randf() * 0.36
			elif kind == "bark":
				v = 0.86 + sin(float(x) * 0.7 + sin(float(y) * 0.12) * 2.0) * 0.07 + rng.randf() * 0.05
			elif kind == "wood":
				v = 0.88 + sin(float(y) * 0.55 + sin(float(x) * 0.13) * 3.0) * 0.06 + rng.randf() * 0.04
			elif kind == "brushed":
				v = 0.93 + sin(float(y) * 1.7) * 0.02 + rng.randf() * 0.05
			elif kind == "fabric":
				var weave := (int(float(x) / 4.0) + int(float(y) / 4.0)) % 2
				v = (0.99 if weave == 0 else 0.95) + rng.randf() * 0.02
			elif kind == "sand":
				v = 0.9 + rng.randf() * 0.12
			elif kind == "rust":
				v = 0.8 + rng.randf() * 0.3
			v = clampf(v, 0.5, 1.15)
			img.set_pixel(x, y, Color(v, v, v))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _mat_emit(albedo: Color, emission: Color, energy: float) -> StandardMaterial3D:
	var m := _mat(albedo, 0.4, false, false)
	m.emission_enabled = true
	m.emission = emission
	m.emission_energy_multiplier = energy
	m.vertex_color_use_as_albedo = true
	return m
