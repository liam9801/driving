class_name StreetGraph
extends RefCounted
## Drivable Port Melbourne network built from the OSM street geometry.
##
## Nodes are welded at 0.5 m so shared OSM nodes join up; dangling ends are
## bridged to the nearest node so GPS routing works across split ways. Lane
## paths are offset to the left of travel (Australia drives on the left) and are
## what the ambient traffic follows.

const WELD := 0.5

var nodes: PackedVector3Array = PackedVector3Array()
var edges: Array[Dictionary] = []
var lanes: Array[Dictionary] = []
var junctions: Array[Dictionary] = []
var astar: AStar3D = AStar3D.new()
var _node_ids: Dictionary = {}
## Street name per welded node pair, so routing can say "turn onto Liardet St".
var _edge_name: Dictionary = {}
var _degrees: PackedInt32Array = PackedInt32Array()
var _incident: Array[Array] = []
var bounds: Rect2 = Rect2()


func build(streets: Array[Dictionary]) -> void:
	var t0 := Time.get_ticks_msec()
	nodes.clear()
	edges.clear()
	lanes.clear()
	junctions.clear()
	_node_ids.clear()
	astar.clear()
	var min_p := Vector2(1e20, 1e20)
	var max_p := Vector2(-1e20, -1e20)

	var drive_kinds := {
		"residential": true, "unclassified": true, "tertiary": true,
		"tertiary_link": true, "secondary": true, "secondary_link": true,
		"primary": true, "primary_link": true, "living_street": true,
		"service": true, "pedestrian": true, "motorway": true, "trunk": true,
	}
	for s in streets:
		if not bool(s.get("drivable", true)):
			continue
		var kind: String = s["kind"]
		if not drive_kinds.has(kind):
			continue
		var name: String = s["name"]
		if name.is_empty() and kind != "service":
			continue
		var pts: PackedVector2Array = s["pts"]
		var width: float = clampf(float(s["width"]), 4.0, 24.0)
		var oneway: bool = bool(s.get("oneway", false))
		var ids: Array[int] = []
		for p in pts:
			ids.append(_node_for(p))
			min_p = Vector2(minf(min_p.x, p.x), minf(min_p.y, p.y))
			max_p = Vector2(maxf(max_p.x, p.x), maxf(max_p.y, p.y))
		for i in range(ids.size() - 1):
			var a := ids[i]
			var b := ids[i + 1]
			if a == b:
				continue
			var da := nodes[a].distance_to(nodes[b])
			if da < 0.4:
				continue
			edges.append({"a": a, "b": b, "name": name, "kind": kind,
				"width": width, "oneway": oneway})
			_edge_name[_pair_key(a, b)] = name
			astar.connect_points(a, b, false)
			if not oneway:
				astar.connect_points(b, a, false)
			_degrees[a] += 1
			_degrees[b] += 1
			_incident[a].append({"other": b, "name": name, "kind": kind, "width": width})
			_incident[b].append({"other": a, "name": name, "kind": kind, "width": width})
		# Lanes: named, non-motorway roads get two directions unless one-way.
		if name.is_empty():
			continue
		if kind == "motorway" or kind == "trunk":
			continue
		var lane_off: float = clampf(width * 0.25, 1.5, 4.0)
		if oneway:
			lanes.append(_offset_lane(pts, -lane_off, width * 0.5, name, kind, true))
		else:
			lanes.append(_offset_lane(pts, lane_off, width * 0.5, name, kind, false))
			lanes.append(_offset_lane(_reversed(pts), -lane_off, width * 0.5, name, kind, false))

	_connect_dangling()
	_find_junctions()
	bounds = Rect2(min_p, max_p - min_p)
	print("[StreetGraph] %d nodes, %d edges, %d lanes, %d junctions in %d ms" % [
		nodes.size(), edges.size(), lanes.size(), junctions.size(),
		Time.get_ticks_msec() - t0])


func _node_for(p: Vector2) -> int:
	var key := "%d,%d" % [int(round(p.x / WELD)), int(round(p.y / WELD))]
	var existing: Variant = _node_ids.get(key)
	if existing != null:
		return int(existing)
	var id := nodes.size()
	nodes.append(Vector3(p.x, 0.0, p.y))
	_node_ids[key] = id
	_degrees.append(0)
	_incident.append([])
	astar.add_point(id, Vector3(p.x, 0.0, p.y))
	return id


static func _reversed(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(pts.size() - 1, -1, -1):
		out.append(pts[i])
	return out


static func _offset_lane(pts: PackedVector2Array, lateral: float, half_width: float,
		name: String, kind: String, oneway: bool) -> Dictionary:
	var out := PackedVector3Array()
	for i in pts.size():
		var prev := pts[maxi(0, i - 1)]
		var next := pts[mini(pts.size() - 1, i + 1)]
		var dir := next - prev
		if dir.length_squared() < 0.0001:
			dir = Vector2(0.0, 1.0)
		dir = dir.normalized()
		var left := Vector2(dir.y, -dir.x)
		var p := pts[i] + left * lateral
		out.append(Vector3(p.x, 0.0, p.y))
	return {"points": out, "width": half_width, "name": name, "kind": kind,
		"oneway": oneway}


## Join split ways: every node with a single connection is bridged to the
## nearest node within 30 m (OSM often splits streets at suburb boundaries).
func _connect_dangling() -> void:
	var max_links := 4000
	var linked := 0
	for id in nodes.size():
		if _degrees[id] != 1:
			continue
		var a := nodes[id]
		var best := -1
		var best_d := 30.0
		for other in nodes.size():
			if other == id:
				continue
			if _degrees[other] == 0:
				continue
			var d := a.distance_to(nodes[other])
			if d < best_d and d > 0.6:
				best_d = d
				best = other
		if best >= 0:
			astar.connect_points(id, best, true)
			_degrees[id] += 1
			_degrees[best] += 1
			linked += 1
			if linked >= max_links:
				break


func _find_junctions() -> void:
	var seen: Dictionary = {}
	for id in nodes.size():
		if _degrees[id] < 3:
			continue
		var names: Array[String] = []
		var axes: Array[Vector3] = []
		var widest := 0.0
		for inc in _incident[id]:
			var n: String = inc["name"]
			if not n.is_empty() and not names.has(n):
				names.append(n)
			widest = maxf(widest, float(inc["width"]))
			var dir: Vector3 = nodes[int(inc["other"])] - nodes[id]
			if dir.length() > 0.5:
				dir = dir.normalized()
				var keep := true
				for a in axes:
					if absf(a.dot(dir)) > 0.94:
						keep = false
						break
				if keep:
					axes.append(dir)
		if names.size() < 2:
			continue
		var key := "%d,%d" % [int(nodes[id].x / 6.0), int(nodes[id].z / 6.0)]
		if seen.has(key):
			continue
		seen[key] = true
		names.sort()
		var label := "%s & %s" % [names[0], names[1]]
		junctions.append({
			"pos": nodes[id],
			"radius": clampf(widest * 0.9, 5.0, 18.0),
			"axes": axes.slice(0, 2),
			"name": label,
			"node": id,
		})


func nearest_node(p: Vector3) -> int:
	var best := -1
	var best_d := 1e20
	for i in nodes.size():
		var d := nodes[i].distance_squared_to(p)
		if d < best_d:
			best_d = d
			best = i
	return best


func nearest_node_fast(p: Vector3, search_radius: float = 60.0) -> int:
	var best := -1
	var best_d := search_radius * search_radius
	for i in nodes.size():
		var d := nodes[i].distance_squared_to(p)
		if d < best_d:
			best_d = d
			best = i
	if best >= 0:
		return best
	return nearest_node(p)


static func _pair_key(a: int, b: int) -> String:
	return "%d_%d" % [mini(a, b), maxi(a, b)]


## Route plus the street name of every segment, for turn-by-turn guidance.
func route_legs(from: Vector3, to: Vector3) -> Dictionary:
	var pts := PackedVector3Array()
	var names := PackedStringArray()
	if nodes.is_empty():
		return {"points": pts, "names": names}
	var a := nearest_node_fast(from, 120.0)
	var b := nearest_node_fast(to, 120.0)
	if a < 0 or b < 0:
		return {"points": pts, "names": names}
	if a == b:
		pts.append(nodes[a])
		pts.append(nodes[b])
		names.append("")
		return {"points": pts, "names": names}
	var path := astar.get_id_path(a, b)
	if path.is_empty():
		pts.append(from)
		pts.append(to)
		names.append("")
		return {"points": pts, "names": names}
	for id in path:
		pts.append(astar.get_point_position(int(id)))
	for i in range(path.size() - 1):
		names.append(str(_edge_name.get(_pair_key(int(path[i]), int(path[i + 1])), "")))
	if pts.size() > 1:
		pts[0] = Vector3(from.x, 0.0, from.z)
		pts[pts.size() - 1] = Vector3(to.x, 0.0, to.z)
	return {"points": pts, "names": names}


func route(from: Vector3, to: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array()
	if nodes.is_empty():
		return out
	var a := nearest_node_fast(from, 120.0)
	var b := nearest_node_fast(to, 120.0)
	if a < 0 or b < 0:
		return out
	if a == b:
		out.append(nodes[a])
		out.append(nodes[b])
		return out
	var path := astar.get_id_path(a, b)
	if path.is_empty():
		# Fall back to a straight line so the map still shows the destination.
		out.append(from)
		out.append(to)
		return out
	for id in path:
		out.append(astar.get_point_position(int(id)))
	if out.size() > 1:
		out[0] = Vector3(from.x, 0.0, from.z)
		out[out.size() - 1] = Vector3(to.x, 0.0, to.z)
	return out


func route_distance(path: PackedVector3Array) -> float:
	var d := 0.0
	for i in range(path.size() - 1):
		d += path[i].distance_to(path[i + 1])
	return d


func random_lane(rng: RandomNumberGenerator, near: Vector3 = Vector3.ZERO,
		max_distance: float = -1.0) -> Dictionary:
	if lanes.is_empty():
		return {}
	for _attempt in 24:
		var lane: Dictionary = lanes[rng.randi_range(0, lanes.size() - 1)]
		var pts: PackedVector3Array = lane["points"]
		if pts.is_empty():
			continue
		if max_distance > 0.0:
			var mid: Vector3 = pts[pts.size() / 2]
			if mid.distance_to(near) > max_distance:
				continue
		return lane
	return lanes[rng.randi_range(0, lanes.size() - 1)]


func random_point_on_lane(rng: RandomNumberGenerator) -> Vector3:
	var lane := random_lane(rng)
	if lane.is_empty():
		return Vector3.ZERO
	var pts: PackedVector3Array = lane["points"]
	return pts[rng.randi_range(0, pts.size() - 1)]


func junction_named(name: String) -> Dictionary:
	for j in junctions:
		if str(j["name"]).to_lower() == name.to_lower():
			return j
	return {}
