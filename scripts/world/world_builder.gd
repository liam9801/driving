class_name WorldBuilder
extends Node3D
## Builds Port Melbourne from the baked OSM data.
##
## Everything is generated into chunked, material-batched meshes (500 m cells) so
## the iPad's frustum culling actually works across a 4 km suburb, and so the
## whole world costs a few hundred draw calls instead of tens of thousands.

signal progress_changed(fraction: float, label: String)

const CHUNK := 500.0
const ROAD_Y := 0.055
const PATH_Y := 0.175
const PAINT_Y := 0.075
const GROUND_Y := 0.0

var graph: StreetGraph
var materials: Dictionary = {}
var colliders: CollisionBuilder
var shops: Array[Dictionary] = []
var spawn_anchor: Transform3D = Transform3D.IDENTITY

var _chunks: Dictionary = {}
var _chunk_order: Array[Vector2i] = []
var _water_material: ShaderMaterial
var _paint_material: ShaderMaterial
var _junction_cells: Dictionary = {}
var _builders_done: int = 0
var _budget_ms: int = 0
var _coast: PackedVector2Array = PackedVector2Array()


func build() -> void:
	colliders = CollisionBuilder.new()
	materials = MeshKit.build_materials()
	materials["road"] = _make_asphalt()
	_paint_material = _make_paint()
	materials["marking"] = _paint_material
	materials["marking_yellow"] = _paint_material
	shops = PortMelbourneData.auto_shops()

	progress_changed.emit(0.02, "Reading Port Melbourne survey data")
	await _tick()

	_build_graph()
	# One big ground slab under the whole suburb: the beach, the streets and the
	# yards all sit on this, and it is the surface the car's wheels raycast to.
	colliders.add_ground(Vector3(0.0, ROAD_Y - 1.0, -200.0), Vector3(9000.0, 2.0, 9000.0))
	progress_changed.emit(0.08, "Laying out the shoreline")
	await _build_terrain()
	await _tick()

	progress_changed.emit(0.18, "Paving Bay Street and the back streets")
	await _build_roads()
	await _tick()

	progress_changed.emit(0.4, "Building houses, shops and warehouses")
	var bb := BuildingBuilder.new()
	await bb.build(self)
	await _tick()

	progress_changed.emit(0.72, "Hanging streetlights, planting street trees")
	var fb := FurnitureBuilder.new()
	await fb.build(self)
	await _tick()

	progress_changed.emit(0.84, "Finishing Station Pier and the reserves")
	var lb := LandmarkBuilder.new()
	await lb.build(self)
	await _tick()

	progress_changed.emit(0.92, "Placing auto shops")
	var ab := AutoShopBuilder.new()
	ab.build(self)
	await _tick()

	progress_changed.emit(0.96, "Sealing the suburb")
	commit_all()
	colliders.build(self)
	progress_changed.emit(1.0, "Ready")


# ------------------------------------------------------------------ utilities

func _tick() -> void:
	await get_tree().process_frame


## Yields to the renderer when this frame's generation budget is spent, so the
## loading bar keeps animating instead of freezing the app.
func budget() -> void:
	_budget_ms += 1
	if _budget_ms % 88 == 0:
		await get_tree().process_frame


func kit_at(pos: Vector2) -> MeshKit:
	var cell := Vector2i(int(floor(pos.x / CHUNK)), int(floor(pos.y / CHUNK)))
	var kit: MeshKit = _chunks.get(cell)
	if kit == null:
		kit = MeshKit.new()
		_chunks[cell] = kit
		_chunk_order.append(cell)
	elif kit.triangle_count() > 18000:
		_flush_chunk(cell, kit)
		kit = MeshKit.new()
		_chunks[cell] = kit
	return kit


## Commit a full chunk early so the generation pass never holds two copies of
## the whole suburb in memory at once (an iPad has to survive this too).
func _flush_chunk(cell: Vector2i, kit: MeshKit) -> void:
	var holder := _chunk_holder(cell)
	kit.commit(holder, materials, true, "B")


func _chunk_holder(cell: Vector2i) -> Node3D:
	var root := get_node_or_null("Batches") as Node3D
	if root == null:
		root = Node3D.new()
		root.name = "Batches"
		add_child(root)
	var holder_name := "Chunk_%d_%d" % [cell.x, cell.y]
	var holder := root.get_node_or_null(holder_name) as Node3D
	if holder == null:
		holder = Node3D.new()
		holder.name = holder_name
		root.add_child(holder)
	return holder


func commit_all() -> void:
	for cell in _chunk_order:
		var kit: MeshKit = _chunks[cell]
		if kit.is_empty():
			continue
		_flush_chunk(cell, kit)
	_chunks.clear()
	_chunk_order.clear()


func add_collider(center: Vector3, size: Vector3, basis: Basis = Basis.IDENTITY) -> void:
	colliders.add_box(center, size, basis)


# ---------------------------------------------------------------------- graph

func _build_graph() -> void:
	graph = StreetGraph.new()
	graph.build(PortMelbourneData.streets())
	for j in graph.junctions:
		var p: Vector3 = j["pos"]
		var key := "%d_%d" % [int(floor(p.x / 12.0)), int(floor(p.z / 12.0))]
		_junction_cells[key] = true
	_spawn_anchor()


func _spawn_anchor() -> void:
	# Start on Bay Street outside the first workshop, on the lane, facing the
	# direction with the longest clear run of road.
	var target := Vector2(1520.0, 1225.0)
	if not shops.is_empty():
		target = shops[0]["entrance"] as Vector2
	var best_p := Vector3.ZERO
	var best_dir := Vector3.FORWARD
	var best_d := 1e20
	var buildings := PortMelbourneData.buildings()
	for lane in graph.lanes:
		var pts: PackedVector3Array = lane["points"]
		if pts.size() < 3:
			continue
		for i in range(1, pts.size() - 1):
			var p := pts[i]
			var d := Vector2(p.x, p.z).distance_squared_to(target)
			if d >= best_d:
				continue
			var clear := true
			for b in buildings:
				if (b["centroid"] as Vector2).distance_to(Vector2(p.x, p.z)) < 9.0:
					clear = false
					break
			if not clear:
				continue
			best_d = d
			best_p = p
			best_dir = pts[i + 1] - pts[i - 1]
	if best_d > 1e19:
		best_p = Vector3(target.x, 0.0, target.y)
		best_dir = Vector3.FORWARD
	best_dir.y = 0.0
	if best_dir.length_squared() < 0.001:
		best_dir = Vector3.FORWARD
	best_dir = best_dir.normalized()
	var yaw: float = atan2(-best_dir.x, -best_dir.z)
	spawn_anchor = Transform3D(Basis(Vector3.UP, yaw), Vector3(best_p.x, ROAD_Y + 0.35, best_p.z))
	print("[Spawn] Bay Street at %s facing %.0f deg (target %s)" % [
		str(spawn_anchor.origin), rad_to_deg(yaw), str(target)])


func stats() -> Dictionary:
	var meshes := 0
	var tris := 0
	var stack: Array[Node] = [self]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh != null:
				meshes += 1
				tris += mi.mesh.get_faces().size() / 3
		for c in n.get_children():
			stack.append(c)
	return {"meshes": meshes, "triangles": tris}


func near_junction(p: Vector2, radius: float = 13.0) -> bool:
	var key := "%d_%d" % [int(floor(p.x / 12.0)), int(floor(p.y / 12.0))]
	if _junction_cells.has(key):
		return true
	var look := int(ceil(radius / 12.0))
	for dx in range(-look, look + 1):
		for dz in range(-look, look + 1):
			if _junction_cells.has("%d_%d" % [int(floor(p.x / 12.0)) + dx, int(floor(p.y / 12.0)) + dz]):
				return true
	return false


# -------------------------------------------------------------------- terrain

func _build_terrain() -> void:
	var raw := PortMelbourneData.coast_lines()
	if raw.is_empty():
		_flat_ground()
		return
	var coast := _clip_coast(raw[0])
	if coast.size() < 4:
		_flat_ground()
		return
	_coast = coast
	# Land: a strip between the real coastline and the northern map edge.
	var north := PortMelbourneData.MAP_MIN.y - 900.0
	var kit := kit_at(Vector2.ZERO)
	var grass := Color(0.34, 0.4, 0.28)
	var urban := Color(0.44, 0.43, 0.41)
	for i in range(coast.size() - 1):
		var a := coast[i]
		var b := coast[i + 1]
		var a2 := Vector3(a.x, GROUND_Y, a.y)
		var b2 := Vector3(b.x, GROUND_Y, b.y)
		var c2 := Vector3(b.x, GROUND_Y, north)
		var d2 := Vector3(a.x, GROUND_Y, north)
		# Far north is more industrial/asphalt, near the bay more grass.
		var t := clampf((a.y - (PortMelbourneData.MAP_MAX.y - 900.0)) / 1800.0, 0.0, 1.0)
		var col := grass.lerp(urban, t * 0.65 + 0.18)
		kit.add_quad_out("grass", a2, b2, c2, d2, col, Vector3((a.x + b.x) * 0.5, -40.0, (a.y + north) * 0.5))

	# Beach: a sand shelf on the seaward side of the survey line.
	var beach_pts := PackedVector3Array()
	for p in coast:
		beach_pts.append(Vector3(p.x, 0.035, p.y + 13.0))
	kit.add_ribbon("sand", beach_pts, 12.0, Color(1, 1, 1))

	# Water: dense near the shore so the shader's vertex colour can carry depth.
	_build_water(coast)


func _flat_ground() -> void:
	var kit := kit_at(Vector2.ZERO)
	kit.add_box("grass", Vector3(0, -2.0, 0), Vector3(6000, 4.0, 6000), Color(0.42, 0.44, 0.4))


func _clip_coast(coast: PackedVector2Array) -> PackedVector2Array:
	var min_x := PortMelbourneData.MAP_MIN.x - 500.0
	var max_x := PortMelbourneData.MAP_MAX.x + 500.0
	var min_z := PortMelbourneData.MAP_MIN.y - 300.0
	var max_z := PortMelbourneData.MAP_MAX.y + 900.0
	var out := PackedVector2Array()
	for p in coast:
		if p.x < min_x or p.x > max_x or p.y < min_z or p.y > max_z:
			continue
		out.append(p)
	if out.size() < 4:
		return PackedVector2Array()
	if out[0].x > out[out.size() - 1].x:
		var rev := PackedVector2Array()
		for i in range(out.size() - 1, -1, -1):
			rev.append(out[i])
		out = rev
	# Keep it a function of x (the bay shore is monotonic east-west here).
	var mono := PackedVector2Array()
	for p in out:
		if mono.is_empty() or p.x >= mono[mono.size() - 1].x + 1.0:
			mono.append(p)
	return mono


func _build_water(coast: PackedVector2Array) -> void:
	_water_material = ShaderMaterial.new()
	var shader: Shader = load("res://shaders/water.gdshader")
	if shader != null:
		_water_material.shader = shader
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var z_far := PortMelbourneData.MAP_MAX.y + 2600.0
	var z_edge := PortMelbourneData.MAP_MIN.y - 400.0
	var step := 42.0
	var x0 := PortMelbourneData.MAP_MIN.x - 900.0
	var x1 := PortMelbourneData.MAP_MAX.x + 900.0
	var cols := int((x1 - x0) / step)
	var rows := 22
	for ci in cols:
		var xa := x0 + float(ci) * step
		var xb := xa + step
		var za := _coast_z_at(coast, xa) - 18.0
		var zb := _coast_z_at(coast, xb) - 18.0
		for ri in rows:
			var f0 := float(ri) / float(rows)
			var f1 := float(ri + 1) / float(rows)
			var za0: float = lerpf(za, z_far, f0 * f0)
			var za1: float = lerpf(za, z_far, f1 * f1)
			var zb0: float = lerpf(zb, z_far, f0 * f0)
			var zb1: float = lerpf(zb, z_far, f1 * f1)
			_water_quad(st, Vector3(xa, -0.05, za0), Vector3(xb, -0.05, zb0),
				Vector3(xb, -0.05, zb1), Vector3(xa, -0.05, za1), f0, f1)
	# A thin skirt so the water never shows a gap against the beach.
	for i in range(coast.size() - 1):
		var a := coast[i]
		var b := coast[i + 1]
		_water_quad(st, Vector3(a.x, -0.05, a.y - 2.0), Vector3(b.x, -0.05, b.y - 2.0),
			Vector3(b.x, -0.05, b.y + 14.0), Vector3(a.x, -0.05, a.y + 14.0), 0.0, 0.02)
	var mesh := st.commit()
	if mesh == null:
		return
	var mi := MeshInstance3D.new()
	mi.name = "PortPhillipBay"
	mi.mesh = mesh
	mi.material_override = _water_material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _water_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		depth_a: float, depth_b: float) -> void:
	var n := Vector3.UP
	# Two triangles; vertex colour red = shore depth factor (0 at the sand).
	var verts := [a, b, c, a, c, d] as Array[Vector3]
	var depths := [depth_a, depth_b, depth_b, depth_a, depth_b, depth_a] as Array[float]
	for i in 6:
		st.set_normal(n)
		st.set_color(Color(clampf(depths[i] * 3.2, 0.0, 1.0), 0.0, 0.0, 1.0))
		st.set_uv(Vector2(verts[i].x, verts[i].z) * 0.05)
		st.add_vertex(verts[i])


func _coast_z_at(coast: PackedVector2Array, x: float) -> float:
	if coast.is_empty():
		return PortMelbourneData.MAP_MAX.y - 200.0
	if x <= coast[0].x:
		return coast[0].y
	for i in range(coast.size() - 1):
		if x <= coast[i + 1].x:
			var t: float = (x - coast[i].x) / maxf(0.001, coast[i + 1].x - coast[i].x)
			return lerpf(coast[i].y, coast[i + 1].y, t)
	return coast[coast.size() - 1].y


# ---------------------------------------------------------------------- roads

func _build_roads() -> void:
	var streets := PortMelbourneData.streets()
	var count := 0
	for s in streets:
		if not bool(s.get("drivable", true)):
			continue
		var kind: String = s["kind"]
		if kind in ["motorway", "trunk", "motorway_link", "trunk_link"]:
			continue
		var pts: PackedVector2Array = s["pts"]
		if pts.size() < 2:
			continue
		var width: float = clampf(float(s["width"]), 3.0, 22.0)
		var name: String = s["name"]
		var mid := pts[pts.size() / 2]
		var kit := kit_at(mid)
		var road := PackedVector3Array()
		for p in pts:
			road.append(Vector3(p.x, ROAD_Y, p.y))
		var tint := _road_tint(name, kind)
		kit.add_ribbon("road", road, width * 0.5, tint)

		if name.is_empty():
			count += 1
			continue

		# Kerb and footpath each side.
		var foot_w := 2.6 if bool(s.get("style", "") in ["shopping_strip", "waterfront", "village"]) else 2.1
		for side in [-1.0, 1.0]:
			var edge := _offset_line(pts, (width * 0.5 + 0.18) * side)
			var path := _offset_line(pts, (width * 0.5 + 1.3) * side)
			_add_kerb(kit, edge)
			var path3 := PackedVector3Array()
			for p in path:
				path3.append(Vector3(p.x, PATH_Y, p.y))
			kit.add_ribbon("path", path3, foot_w * 0.5, Color(1, 1, 1))

		# Lane markings.
		var two_way: bool = not bool(s.get("oneway", false))
		if width >= 6.0 and two_way:
			_add_centre_dashes(kit, pts)
		if width >= 8.0:
			for side in [-1.0, 1.0]:
				var line := _offset_line(pts, (width * 0.5 - 0.45) * side)
				var l3 := PackedVector3Array()
				for p in line:
					l3.append(Vector3(p.x, PAINT_Y, p.y))
				kit.add_ribbon("marking", l3, 0.06, Color(1, 1, 1, 1))

		# Bay Street's tram tracks (route 109 runs to Station Pier).
		if name == "Bay Street":
			for side in [-0.72, 0.72]:
				var rail := _offset_line(pts, side)
				var r3 := PackedVector3Array()
				for p in rail:
					r3.append(Vector3(p.x, PAINT_Y + 0.004, p.y))
				kit.add_ribbon("metal", r3, 0.045, Color(0.72, 0.73, 0.76))

		count += 1
		if count % 70 == 0:
			await budget()
	await _add_crossings()
	await _add_roundabouts()


func _road_tint(name: String, kind: String) -> Color:
	var base := Color(1, 1, 1)
	if kind == "service":
		return Color(1.08, 1.06, 1.02)
	if name == "Bay Street":
		return Color(0.98, 0.98, 1.0)
	if kind in ["primary", "secondary"]:
		return Color(1.02, 1.02, 1.02)
	return base


func _offset_line(pts: PackedVector2Array, lateral: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	if pts.size() < 2:
		return out
	for i in pts.size():
		var prev := pts[maxi(0, i - 1)]
		var next := pts[mini(pts.size() - 1, i + 1)]
		var dir := next - prev
		if dir.length_squared() < 0.0001:
			dir = Vector2(0, 1)
		dir = dir.normalized()
		var left := Vector2(dir.y, -dir.x)
		out.append(pts[i] + left * lateral)
	return out


func _add_kerb(kit: MeshKit, edge: PackedVector2Array) -> void:
	for i in range(edge.size() - 1):
		var a := Vector3(edge[i].x, 0.0, edge[i].y)
		var b := Vector3(edge[i + 1].x, 0.0, edge[i + 1].y)
		if a.distance_to(b) > 40.0:
			continue
		kit.add_wall("concrete", a, b, 0.34, PATH_Y, Color(0.72, 0.71, 0.68))


func _add_centre_dashes(kit: MeshKit, pts: PackedVector2Array) -> void:
	var carry := 0.0
	var spacing := 9.0
	var dash := 2.4
	for i in range(pts.size() - 1):
		var a := pts[i]
		var b := pts[i + 1]
		var seg := a.distance_to(b)
		if seg < 0.05:
			continue
		var dir := (b - a) / seg
		var left := Vector2(dir.y, -dir.x)
		var dist := carry
		while dist < seg:
			var p := a + dir * dist
			if not near_junction(p, 11.0):
				var q := p + dir * dash
				var p3 := Vector3(p.x, PAINT_Y, p.y)
				var q3 := Vector3(q.x, PAINT_Y, q.y)
				kit.add_wall("marking", p3, q3, 0.12, 0.012, Color(1, 1, 1))
			dist += spacing
		carry = dist - seg


func _add_crossings() -> void:
	var done: Dictionary = {}
	for j in graph.junctions:
		var pos: Vector3 = j["pos"]
		var key := "%d_%d" % [int(pos.x / 8.0), int(pos.z / 8.0)]
		if done.has(key):
			continue
		done[key] = true
		var axes: Array = j.get("axes", [])
		if axes.is_empty():
			continue
		var kit := kit_at(Vector2(pos.x, pos.z))
		var radius: float = float(j.get("radius", 7.0))
		for axis in axes:
			var d: Vector3 = axis
			d.y = 0.0
			if d.length_squared() < 0.01:
				continue
			d = d.normalized()
			var side := Vector3(-d.z, 0.0, d.x)
			var centre: Vector3 = pos + d * (radius + 2.6)
			for i in 5:
				var off := float(i - 2) * 0.85
				var a: Vector3 = centre + side * off - d * 0.9
				var b: Vector3 = centre + side * off + d * 0.9
				kit.add_wall("marking", Vector3(a.x, PAINT_Y, a.z), Vector3(b.x, PAINT_Y, b.z),
					0.42, 0.012, Color(0.97, 0.97, 0.95))
		await budget()


func _add_roundabouts() -> void:
	var candidates: Array[Dictionary] = []
	for j in graph.junctions:
		if int(j.get("radius", 0.0)) >= 8.5:
			candidates.append(j)
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("radius", 0.0)) > float(b.get("radius", 0.0)))
	var built := 0
	for j in candidates:
		if built >= 6:
			break
		var pos: Vector3 = j["pos"]
		var kit := kit_at(Vector2(pos.x, pos.z))
		var r: float = clampf(float(j.get("radius", 9.0)) * 0.62, 5.0, 9.0)
		kit.add_ring("marking", Vector3(pos.x, PAINT_Y + 0.002, pos.z), r, r + 0.28, Color(0.95, 0.95, 0.92), 28)
		kit.add_disc("concrete", Vector3(pos.x, PATH_Y * 0.5, pos.z), r - 0.1, Color(0.5, 0.5, 0.48), 24)
		kit.add_ring("grass", Vector3(pos.x, PATH_Y * 0.6, pos.z), r * 0.35, r - 0.5, Color(0.35, 0.45, 0.28), 20)
		built += 1
		await budget()


func _make_asphalt() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	var shader: Shader = load("res://shaders/asphalt.gdshader")
	if shader != null:
		m.shader = shader
	return m


func _make_paint() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	var shader: Shader = load("res://shaders/asphalt.gdshader")
	if shader != null:
		m.shader = shader
		m.set_shader_parameter("base_color", Color(0.9, 0.9, 0.88, 1.0))
		m.set_shader_parameter("grain_scale", 60.0)
		m.set_shader_parameter("roughness_base", 0.62)
		m.set_shader_parameter("tar_seams", 0.0)
		m.set_shader_parameter("wear", 0.25)
	return m


func set_wetness(value: float) -> void:
	if materials.has("road"):
		(materials["road"] as ShaderMaterial).set_shader_parameter("wetness", value)
