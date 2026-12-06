class_name TrafficManager
extends Node3D
## Runs Port Melbourne's ambient traffic and its signal network.
##
## ~28 lane-following cars circulate on the real street graph while 14 real
## intersections get signal assemblies. Everything is timer-driven: per-frame
## work is a handful of floats, with expensive scans (light budget, stray
## recycling) amortised over 0.4–2 s.

const MAX_SIGNALS := 14
const GREEN_TIME := 14.0
const AMBER_TIME := 4.0
const ALL_RED_TIME := 1.2

## Real Port Melbourne intersections, matched against graph junction names.
const PREFERRED_JUNCTIONS := [
	"bay graham", "bay beach", "bay rouse", "bay bridge", "beach station",
	"williamstown todd", "ingles plummer", "bay liardet", "bay nott", "bay dow",
	"crockford graham", "beach esplanade", "rouse esplanade", "bay station",
]

const KINDS: Array[String] = ["hatch", "sedan", "ute", "van", "suv"]
const KIND_WEIGHTS: Array[float] = [0.3, 0.25, 0.2, 0.1, 0.15]
const DRIVABLE: Array[String] = [
	"residential", "unclassified", "living_street", "tertiary", "secondary",
	"primary", "service", "trunk",
]

var graph: StreetGraph = null
var vehicles: Array[TrafficVehicle] = []
var signals: Array[TrafficLight] = []

var _junctions: Array[Dictionary] = []
var _axis_state: Array[int] = [TrafficLight.STATE_GREEN, TrafficLight.STATE_RED]
var _phase: int = 0
var _cycle_t: float = 0.0
var _last_applied: Array[int] = [-1, -1]
var _budget_timer: float = 0.0
var _stray_timer: float = 0.0
var _density: float = 1.0
var _rng := RandomNumberGenerator.new()
var _bounds := Rect2(Vector2(-2000, -2000), Vector2(4000, 4000))
var _lanes: Array[Dictionary] = []
var _spawn_attempts: int = 0


func setup(p_graph: StreetGraph, p_count: int = 28) -> void:
	graph = p_graph
	name = "Traffic"
	_rng.randomize()
	if graph == null:
		return
	_lanes = _collect_lanes()
	_bounds = _compute_bounds()
	_build_signals()
	_spawn_all(maxi(0, p_count))


# ------------------------------------------------------------------- signals

func _build_signals() -> void:
	_junctions = _pick_junctions()
	for i in _junctions.size():
		var j: Dictionary = _junctions[i]
		var axes: Array[Vector3] = []
		var raw_axes: Array = j.get("axes", [])
		for a in raw_axes:
			if a is Vector3:
				axes.append(a as Vector3)
		while axes.size() < 2:
			axes.append(Vector3(1, 0, 0) if axes.is_empty() else Vector3(0, 0, 1))
		var pos: Vector3 = j.get("pos", Vector3.ZERO)
		for axis in 2:
			var d: Vector3 = axes[axis]
			d.y = 0.0
			if d.length_squared() < 0.0001:
				d = Vector3(1, 0, 0) if axis == 0 else Vector3(0, 0, 1)
			d = d.normalized()
			var facing: Vector3 = d if axis == 0 else -d
			var perp := Vector3(-d.z, 0, d.x)
			var offset: Vector3 = -perp * 7.0 - facing * 5.0
			var yaw: float = atan2(-facing.x, -facing.z)
			var local_x := Vector3(cos(yaw), 0.0, -sin(yaw))
			var mast: float = 1.0 if local_x.dot(-offset) > 0.0 else -1.0
			var light := TrafficLight.new()
			add_child(light)
			light.setup_assembly(i, axis, mast)
			light.global_position = pos + offset
			light.rotation.y = yaw
			signals.append(light)
			j["axes"] = axes
			_junctions[i] = j
	# Apply the initial phase immediately: freshly spawned lights default to red
	# and would otherwise all sit dark-red until the first 14 s phase change.
	_apply_signal_states()


func _pick_junctions() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var pool: Array[Dictionary] = []
	var raw: Array = graph.junctions
	for entry in raw:
		if entry is Dictionary:
			pool.append(entry as Dictionary)
	if pool.is_empty():
		# Derive rough junctions from the densest nodes when the graph cannot
		# supply them; still gives signals at the busiest corners.
		var sampled: Array[Dictionary] = []
		for i in range(0, graph.nodes.size(), maxi(1, graph.nodes.size() / 40)):
			var p: Vector3 = graph.nodes[i]
			sampled.append({"pos": p, "radius": 7.0,
				"axes": [Vector3(1, 0, 0), Vector3(0, 0, 1)], "name": ""})
		pool = sampled

	var used: Array[int] = []
	for pref in PREFERRED_JUNCTIONS:
		var parts: PackedStringArray = str(pref).split(" ")
		if parts.size() < 2:
			continue
		for i in pool.size():
			if used.has(i):
				continue
			var nm: String = str(pool[i].get("name", "")).to_lower()
			if nm.is_empty():
				continue
			if nm.contains(parts[0]) and nm.contains(parts[1]):
				out.append(pool[i])
				used.append(i)
				break
		if out.size() >= MAX_SIGNALS:
			break

	if out.size() < MAX_SIGNALS:
		var rest: Array[Dictionary] = []
		for i in pool.size():
			if used.has(i):
				continue
			rest.append(pool[i])
		rest.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a.get("radius", 0.0)) > float(b.get("radius", 0.0)))
		for entry in rest:
			if out.size() >= MAX_SIGNALS:
				break
			out.append(entry)
	return out


func _advance_signals(delta: float) -> void:
	if signals.is_empty():
		return
	_cycle_t += delta
	var period: float = GREEN_TIME + AMBER_TIME + ALL_RED_TIME
	if _cycle_t >= period:
		_cycle_t -= period
		_phase = 1 - _phase
	var green_axis: int = _phase
	var other: int = 1 - _phase
	var s_green: int = TrafficLight.STATE_RED
	var s_other: int = TrafficLight.STATE_RED
	if _cycle_t < GREEN_TIME:
		s_green = TrafficLight.STATE_GREEN
	elif _cycle_t < GREEN_TIME + AMBER_TIME:
		s_green = TrafficLight.STATE_AMBER
	if s_green != _axis_state[green_axis] or TrafficLight.STATE_RED != _axis_state[other]:
		_axis_state[green_axis] = s_green
		_axis_state[other] = s_other
		_apply_signal_states()


func _apply_signal_states() -> void:
	if _last_applied[0] == _axis_state[0] and _last_applied[1] == _axis_state[1]:
		return
	_last_applied[0] = _axis_state[0]
	_last_applied[1] = _axis_state[1]
	for light in signals:
		if not is_instance_valid(light):
			continue
		light.set_state(_axis_state[clampi(light.axis, 0, 1)])


## Public query used by ambient cars. Returns 0 red, 1 amber, 2 green.
func signal_state_at(pos: Vector3, heading: Vector3) -> int:
	if _junctions.is_empty():
		return TrafficLight.STATE_GREEN
	var best: int = -1
	var best_d: float = 1e9
	for i in _junctions.size():
		var jp: Vector3 = _junctions[i].get("pos", Vector3.ZERO)
		var d: float = Vector2(jp.x - pos.x, jp.z - pos.z).length()
		if d < best_d:
			best_d = d
			best = i
	if best < 0 or best_d > 42.0:
		return TrafficLight.STATE_GREEN
	var axes: Array = _junctions[best].get("axes", [])
	if axes.size() < 2:
		return _axis_state[0]
	var a0: Vector3 = axes[0] as Vector3
	var a1: Vector3 = axes[1] as Vector3
	var h := Vector3(heading.x, 0, heading.z)
	if h.length_squared() < 0.0001:
		return TrafficLight.STATE_GREEN
	h = h.normalized()
	var axis_idx: int = 0 if absf(h.dot(a0)) >= absf(h.dot(a1)) else 1
	# A knocked-over head runs on its battery as flashing amber, so traffic
	# treats that axis as give-way instead of queueing at a dead red forever.
	for light in signals:
		if not is_instance_valid(light):
			continue
		if light.junction_id == best and light.axis == axis_idx and light.is_down:
			return TrafficLight.STATE_GREEN
	return _axis_state[axis_idx]


## Distance (metres) to a red/amber stop line ahead, or -1 when clear.
func red_light_distance(pos: Vector3, forward: Vector3) -> float:
	if _junctions.is_empty():
		return -1.0
	var f := Vector3(forward.x, 0, forward.z)
	if f.length_squared() < 0.0001:
		return -1.0
	f = f.normalized()
	var result: float = -1.0
	for j in _junctions:
		var jp: Vector3 = j.get("pos", Vector3.ZERO)
		var rel := Vector3(jp.x - pos.x, 0, jp.z - pos.z)
		var ahead: float = rel.dot(f)
		if ahead < 0.6 or ahead > 26.0:
			continue
		var lateral: float = absf(rel.dot(Vector3(f.z, 0, -f.x)))
		if lateral > 8.5:
			continue
		if signal_state_at(pos, f) == TrafficLight.STATE_GREEN:
			continue
		var stop_dist: float = ahead - 3.4
		if result < 0.0 or stop_dist < result:
			result = maxf(0.0, stop_dist)
	return result


# ------------------------------------------------------------------- traffic

func _collect_lanes() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if graph == null:
		return out
	for lane in graph.lanes:
		if not (lane is Dictionary):
			continue
		var d := lane as Dictionary
		var kind_s: String = str(d.get("kind", "residential"))
		if not DRIVABLE.has(kind_s):
			continue
		var pts: Variant = d.get("points", null)
		if not (pts is PackedVector3Array):
			continue
		var arr := pts as PackedVector3Array
		if arr.size() < 3:
			continue
		if arr[0].distance_to(arr[arr.size() - 1]) < 12.0 and arr.size() < 4:
			continue
		out.append(d)
	return out


func _compute_bounds() -> Rect2:
	var lo := Vector2(1e9, 1e9)
	var hi := Vector2(-1e9, -1e9)
	for p in graph.nodes:
		lo.x = minf(lo.x, p.x)
		lo.y = minf(lo.y, p.z)
		hi.x = maxf(hi.x, p.x)
		hi.y = maxf(hi.y, p.z)
	if lo.x > hi.x:
		return Rect2(Vector2(-2000, -2000), Vector2(4000, 4000))
	return Rect2(lo - Vector2(140, 140), (hi - lo) + Vector2(280, 280))


func _spawn_all(count: int) -> void:
	for i in count:
		var v := TrafficVehicle.new()
		var kind: String = _weighted_kind()
		var col: Color = TrafficVehicle.PALETTE[_rng.randi_range(0, TrafficVehicle.PALETTE.size() - 1)]
		v.configure(_rng.randi(), col, kind)
		v.manager = self
		add_child(v)
		vehicles.append(v)
		_place_vehicle(v)
	_apply_density()


func _weighted_kind() -> String:
	var r: float = _rng.randf()
	var acc: float = 0.0
	for i in KINDS.size():
		acc += KIND_WEIGHTS[i]
		if r <= acc:
			return KINDS[i]
	return KINDS[0]


func _place_vehicle(v: TrafficVehicle) -> void:
	if _lanes.is_empty():
		v.visible = false
		v.set_paused(true)
		return
	var player := _player_position()
	# Prefer lanes around the player, so the streets the player is actually on
	# read as busy instead of the 46 cars scattering across 7 km of survey.
	var pool: Array[Dictionary] = []
	for lane in _lanes:
		var lp: PackedVector3Array = lane.get("points", PackedVector3Array())
		if lp.size() < 3:
			continue
		var mid: Vector3 = lp[lp.size() / 2]
		var md: float = Vector2(mid.x - player.x, mid.z - player.z).length()
		if md > 35.0 and md < 380.0:
			pool.append(lane)
	if pool.is_empty():
		pool = _lanes
	for attempt in 40:
		var lane: Dictionary = pool[_rng.randi_range(0, pool.size() - 1)]
		var pts: PackedVector3Array = lane.get("points", PackedVector3Array())
		if pts.size() < 3:
			continue
		var start: int = _rng.randi_range(1, pts.size() - 2)
		var p: Vector3 = pts[start - 1]
		if p.distance_to(player) < 30.0:
			continue
		var too_close := false
		for other in vehicles:
			if other == v or not is_instance_valid(other):
				continue
			if other.global_position.distance_to(p) < 12.0:
				too_close = true
				break
		if too_close:
			continue
		v.visible = true
		v.set_paused(false)
		v.set_lane(lane, start)
		v.rotation.y = _rng.randf_range(-0.02, 0.02) + v.rotation.y
		return
	# Nothing clean found: park it on the first usable lane away from the player.
	for lane in _lanes:
		var pts: PackedVector3Array = lane.get("points", PackedVector3Array())
		if pts.size() >= 3 and pts[1].distance_to(player) > 40.0:
			v.visible = true
			v.set_paused(false)
			v.set_lane(lane, 1)
			return
	v.visible = false


func set_density(ratio: float) -> void:
	_density = clampf(ratio, 0.0, 1.0)
	_apply_density()


func _apply_density() -> void:
	var active: int = int(round(float(vehicles.size()) * _density))
	for i in vehicles.size():
		var v := vehicles[i]
		if not is_instance_valid(v):
			continue
		var on: bool = i < active
		v.visible = on
		if not on:
			v.set_paused(true)
		elif v.path.size() >= 2:
			v.set_paused(false)


# ------------------------------------------------------------------ lifecycle

func _process(delta: float) -> void:
	_advance_signals(delta)
	_budget_timer -= delta
	if _budget_timer <= 0.0:
		_budget_timer = 0.4
		_update_light_budget()
	_stray_timer -= delta
	if _stray_timer <= 0.0:
		_stray_timer = 1.6
		_recycle_strays()


func _update_light_budget() -> void:
	var anchor: Vector3 = _player_position()
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		anchor = cam.global_position
	var by_dist: Array[Dictionary] = []
	for v in vehicles:
		if not is_instance_valid(v) or not v.visible:
			continue
		by_dist.append({"v": v, "d": v.global_position.distance_squared_to(anchor)})
	by_dist.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["d"]) < float(b["d"]))
	for i in by_dist.size():
		var v: TrafficVehicle = by_dist[i]["v"] as TrafficVehicle
		v.set_light_budget(i < 6 and float(by_dist[i]["d"]) < 90.0 * 90.0)


func _recycle_strays() -> void:
	if _lanes.is_empty():
		return
	var player := _player_position()
	for v in vehicles:
		if not is_instance_valid(v) or not v.visible:
			continue
		var p := v.global_position
		var outside: bool = not _bounds.has_point(Vector2(p.x, p.z))
		if v.finished or outside or p.distance_to(player) > 1100.0:
			_place_vehicle(v)


func _player_position() -> Vector3:
	var players := get_tree().get_nodes_in_group("player_vehicle")
	if players.size() > 0 and players[0] is Node3D:
		return (players[0] as Node3D).global_position
	return Vector3.ZERO


## Live counts for the HUD / debug overlay.
func active_vehicle_count() -> int:
	var n: int = 0
	for v in vehicles:
		if is_instance_valid(v) and v.visible:
			n += 1
	return n
