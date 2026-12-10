class_name WorldBuilder
extends Node3D
## Builds Port Melbourne from the baked OSM data.
##
## Everything is generated into chunked, material-batched meshes (500 m cells) so
## the iPad's frustum culling actually works across a 4 km suburb, and so the
## whole world costs a few hundred draw calls instead of tens of thousands.

signal progress_changed(fraction: float, label: String)

const CHUNK := 500.0
const ParkBuilderScript := preload("res://scripts/world/park_builder.gd")
const ROAD_Y := 0.055
const PATH_Y := 0.175
const PAINT_Y := 0.075
const GROUND_Y := 0.0
const WATER_Y := 0.03

var graph: StreetGraph
var materials: Dictionary = {}
var colliders: CollisionBuilder
var shops: Array[Dictionary] = []
var spawn_anchor: Transform3D = Transform3D.IDENTITY

var _chunks: Dictionary = {}
var _chunk_order: Array[Vector2i] = []
var _holders: Dictionary = {}
var _cull_timer: float = 0.0
var _water_material: ShaderMaterial
var _paint_material: ShaderMaterial
var _junction_cells: Dictionary = {}
var _builders_done: int = 0
var _budget_ms: int = 0
var _coast: PackedVector2Array = PackedVector2Array()
var park_count: int = 0
var park_trees: int = 0
var shore_walls: int = 0
var parked_cars: int = 0
var cafe_tables: int = 0
var tram_poles: int = 0
var detail_props: int = 0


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

	progress_changed.emit(0.34, "Filling the reserves and ovals")
	var pb = ParkBuilderScript.new()
	pb.build(self)
	park_count = pb.parks
	park_trees = pb.trees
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

	progress_changed.emit(0.88, "Parking cars, stringing tram wires, dressing the shops")
	var db := DetailBuilder.new()
	await db.build(self)
	parked_cars = db.parked_cars
	cafe_tables = db.cafe_tables
	tram_poles = db.tram_poles
	detail_props = db.props
	await _tick()

	progress_changed.emit(0.94, "Placing auto shops")
	var ab := AutoShopBuilder.new()
	ab.build(self)
	await _tick()

	progress_changed.emit(0.97, "Sealing the suburb")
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
		_holders[holder] = {
			"c": Vector3((float(cell.x) + 0.5) * CHUNK, 0.0, (float(cell.y) + 0.5) * CHUNK),
			"keep": cell == Vector2i.ZERO,
		}
	return holder


## The survey now reaches Albert Park, so drop whole 500 m districts once they
## are deep in the fog. Keeps the iPad's draw list to what can actually be seen.
func _process(delta: float) -> void:
	if _holders.is_empty():
		return
	_cull_timer -= delta
	if _cull_timer > 0.0:
		return
	_cull_timer = 0.5
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var eye := cam.global_position
	for holder in _holders.keys():
		var node := holder as Node3D
		if node == null or not is_instance_valid(node):
			_holders.erase(holder)
			continue
		var info: Dictionary = _holders[holder]
		if bool(info.get("keep", false)):
			continue
		var d := eye.distance_to(info["c"] as Vector3)
		if node.visible:
			if d > 1750.0:
				node.visible = false
		elif d < 1500.0:
			node.visible = true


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
	# Only the blocks around the workshop can collide with the spawn point, and
	# scanning all 14k footprints per lane was pure waste.
	var nearby: Array[Vector2] = []
	for b in PortMelbourneData.buildings():
		var bc: Vector2 = b["centroid"]
		if bc.distance_squared_to(target) < 140.0 * 140.0:
			nearby.append(bc)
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
			for bc in nearby:
				if bc.distance_to(Vector2(p.x, p.z)) < 9.0:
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
	# Base land slab: no holes anywhere on the map, whatever the shoreline does.
	_flat_ground()
	var raw := PortMelbourneData.coast_lines()
	if raw.is_empty():
		return
	var runs := _coast_runs(raw[0])
	if runs.is_empty():
		return
	_coast = runs[0]
	print("[Shore] %d coastline runs, main run %d points" % [runs.size(), runs[0].size()])
	var north := PortMelbourneData.MAP_MIN.y - 1400.0
	var kit := kit_at(Vector2.ZERO)
	var grass := Color(0.34, 0.4, 0.28)
	var urban := Color(0.44, 0.43, 0.41)
	# Land: a coloured strip between the real coastline and the northern edge.
	for run in runs:
		for i in range(run.size() - 1):
			var a := run[i]
			var b := run[i + 1]
			var a2 := Vector3(a.x, GROUND_Y + 0.002, a.y)
			var b2 := Vector3(b.x, GROUND_Y + 0.002, b.y)
			var c2 := Vector3(b.x, GROUND_Y + 0.002, north)
			var d2 := Vector3(a.x, GROUND_Y + 0.002, north)
			var t := clampf((a.y - (PortMelbourneData.MAP_MAX.y - 900.0)) / 1800.0, 0.0, 1.0)
			var col := grass.lerp(urban, t * 0.65 + 0.18)
			kit.add_quad_out("grass", a2, b2, c2, d2, col,
				Vector3((a.x + b.x) * 0.5, -40.0, (a.y + north) * 0.5))
		# Beach: a sand shelf on the seaward side of each surveyed run.
		var beach_pts := PackedVector3Array()
		for p in run:
			beach_pts.append(Vector3(p.x, 0.05, p.y + 11.0))
		if beach_pts.size() >= 2:
			kit.add_ribbon("sand", beach_pts, 11.0, Color(1, 1, 1))
	_build_water(runs)
	_build_inland_water()
	_shore_walls(runs)


## The bay and the lakes are water, not tarmac: an invisible wall along every
## surveyed shoreline keeps the car on land (the ground slab runs under the bay).
func _shore_walls(runs: Array[PackedVector2Array]) -> void:
	var count := 0
	count += _wall_chain(runs)
	for wp in PortMelbourneData.water_polygons():
		if str(wp.get("kind", "")) != "water":
			continue
		var poly: PackedVector2Array = wp["poly"]
		if poly.size() < 3:
			continue
		count += _wall_chain([poly] as Array[PackedVector2Array])
	shore_walls = count


func _wall_chain(chains: Array[PackedVector2Array]) -> int:
	var count := 0
	for run in chains:
		for i in range(run.size() - 1):
			var a: Vector2 = run[i]
			var b: Vector2 = run[i + 1]
			var d := a.distance_to(b)
			if d < 0.4 or d > 260.0:
				continue
			var mid := (a + b) * 0.5
			var basis := Basis(Vector3.UP, atan2(b.x - a.x, b.y - a.y))
			colliders.add_box(Vector3(mid.x, 1.3, mid.y), Vector3(0.7, 2.6, d + 0.8), basis)
			count += 1
	return count


func _flat_ground() -> void:
	var kit := kit_at(Vector2.ZERO)
	kit.add_box("grass", Vector3(0, -2.0, 0), Vector3(9000, 4.0, 9000), Color(0.42, 0.44, 0.4))


## Split the surveyed coastline into the separate shore runs that pass through
## the map, longest first, so land and water are built per real chain.
func _coast_runs(coast: PackedVector2Array) -> Array[PackedVector2Array]:
	var runs: Array[PackedVector2Array] = []
	var cur := PackedVector2Array()
	var min_x := PortMelbourneData.MAP_MIN.x - 40.0
	var max_x := PortMelbourneData.MAP_MAX.x + 40.0
	var min_z := PortMelbourneData.MAP_MIN.y - 40.0
	var max_z := PortMelbourneData.MAP_MAX.y + 40.0
	for p in coast:
		var inside := p.x >= min_x and p.x <= max_x and p.y >= min_z and p.y <= max_z
		if inside and not cur.is_empty() and cur[cur.size() - 1].distance_to(p) > 160.0:
			inside = false
		if inside:
			cur.append(p)
		else:
			if cur.size() >= 3:
				runs.append(cur)
			cur = PackedVector2Array()
	if cur.size() >= 3:
		runs.append(cur)
	runs.sort_custom(func(a: PackedVector2Array, b: PackedVector2Array) -> bool:
		return a.size() > b.size())
	return runs


func _build_water(runs: Array[PackedVector2Array]) -> void:
	_water_material = ShaderMaterial.new()
	var shader: Shader = load("res://shaders/water.gdshader")
	if shader != null:
		_water_material.shader = shader
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var z_far := PortMelbourneData.MAP_MAX.y + 5200.0
	var rows := 10
	for run in runs:
		for i in range(run.size() - 1):
			var a := run[i]
			var b := run[i + 1]
			for ri in rows:
				var f0 := float(ri) / float(rows)
				var f1 := float(ri + 1) / float(rows)
				var za0: float = lerpf(a.y, z_far, f0 * f0)
				var za1: float = lerpf(a.y, z_far, f1 * f1)
				var zb0: float = lerpf(b.y, z_far, f0 * f0)
				var zb1: float = lerpf(b.y, z_far, f1 * f1)
				_water_quad(st, Vector3(a.x, WATER_Y, za0), Vector3(b.x, WATER_Y, zb0),
					Vector3(b.x, WATER_Y, zb1), Vector3(a.x, WATER_Y, za1), f0, f1)
		# Thin skirt so the water never shows a gap against the sand.
		for i in range(run.size() - 1):
			var a2 := run[i]
			var b2 := run[i + 1]
			_water_quad(st, Vector3(a2.x, WATER_Y, a2.y - 2.0), Vector3(b2.x, WATER_Y, b2.y - 2.0),
				Vector3(b2.x, WATER_Y, b2.y + 12.0), Vector3(a2.x, WATER_Y, a2.y + 12.0), 0.0, 0.03)
	var mesh := st.commit()
	if mesh == null:
		return
	var mi := MeshInstance3D.new()
	mi.name = "PortPhillipBay"
	mi.mesh = mesh
	mi.material_override = _water_material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## Lakes, docks and creeks the coastline pass cannot describe (Albert Park Lake).
func _build_inland_water() -> void:
	if _water_material == null:
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any := false
	for wp in PortMelbourneData.water_polygons():
		if str(wp.get("kind", "")) != "water":
			continue
		var poly: PackedVector2Array = wp["poly"]
		if poly.size() < 3:
			continue
		var tris := Geometry2D.triangulate_polygon(poly)
		if tris.is_empty():
			continue
		for i in range(0, tris.size() - 2, 3):
			for idx in [tris[i], tris[i + 1], tris[i + 2]]:
				var q: Vector2 = poly[idx]
				st.set_normal(Vector3.UP)
				st.set_color(Color(1, 0, 0, 1))
				st.set_uv(q * 0.05)
				st.add_vertex(Vector3(q.x, WATER_Y + 0.02, q.y))
			any = true
	if not any:
		return
	var mesh := st.commit()
	if mesh == null:
		return
	var mi := MeshInstance3D.new()
	mi.name = "InlandWater"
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
		st.set_color(Color(clampf(depths[i] * 2.4, 0.0, 1.0), 0.0, 0.0, 1.0))
		st.set_uv(Vector2(verts[i].x, verts[i].z) * 0.05)
		st.add_vertex(verts[i])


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

		# A continuous yellow line at the gutter on the two shopping streets:
		# the kerb rule that tells you where you may not stop.
		if name == "Bay Street" or name == "Beach Street":
			for side in [-1.0, 1.0]:
				var kerb_line := _offset_line(pts, (width * 0.5 - 0.28) * float(side))
				var k3 := PackedVector3Array()
				for p in kerb_line:
					k3.append(Vector3(p.x, PAINT_Y + 0.002, p.y))
				kit.add_ribbon("marking_yellow", k3, 0.055, Color(0.94, 0.78, 0.22))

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
	# A single vertical face per segment, not a six-sided box: the kerb is only
	# ever seen from the road, and the survey now covers three times the streets.
	var col := Color(0.72, 0.71, 0.68)
	for i in range(edge.size() - 1):
		var a := Vector3(edge[i].x, 0.0, edge[i].y)
		var b := Vector3(edge[i + 1].x, 0.0, edge[i + 1].y)
		if a.distance_to(b) > 40.0:
			continue
		kit.add_quad_out("concrete", a, b, b + Vector3(0, PATH_Y, 0), a + Vector3(0, PATH_Y, 0),
			col, (a + b) * 0.5 - Vector3(0, 6.0, 0))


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
			# Stop line across the approach, just before the stripes.
			var stop_a: Vector3 = centre - d * 1.35 - side * (radius * 0.9)
			var stop_b: Vector3 = centre - d * 1.35 + side * (radius * 0.9)
			kit.add_wall("marking", Vector3(stop_a.x, PAINT_Y, stop_a.z),
				Vector3(stop_b.x, PAINT_Y, stop_b.z), 0.32, 0.012, Color(0.96, 0.96, 0.93))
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
