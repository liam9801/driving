class_name Tram
extends Node3D
## Route 109 down Bay Street: a W-class tram that runs the real street from the
## city end to Station Pier, stops at the shelter, waits with its doors lit and
## heads back. All the geometry is one merged mesh, so the whole tram is a
## handful of draw calls and a single transform to move.

const SPEED := 6.4
const DWELL_STOP := 5.0
const DWELL_END := 7.0
const RAIL_TOP := 0.07

var route: PackedVector3Array = PackedVector3Array()
var route_length: float = 0.0
var distance_travelled: float = 0.0

var _progress: float = 0.0
var _direction: float = 1.0
var _dwell: float = 0.0
var _flip_after_dwell: bool = false
var _stops: PackedFloat32Array = PackedFloat32Array()
var _door_mat: StandardMaterial3D
var _time: float = 0.0


func setup(_world: WorldBuilder) -> void:
	var flat := DetailBuilder.street_route("Bay Street")
	if flat.size() >= 3:
		for p in flat:
			route.append(Vector3(p.x, RAIL_TOP, p.y))
		route_length = _length(route)
		_progress = route_length * 0.32
		_place(_progress)
		_stops = PackedFloat32Array([0.6, route_length * 0.5, maxf(route_length - 0.6, 1.0)])
	_build_model()
	print("[Tram] route 109 %.0f m of Bay Street" % route_length)


func progress() -> float:
	return _progress


func is_dwelling() -> bool:
	return _dwell > 0.0


func advance(delta: float) -> void:
	if route.size() < 3:
		return
	_time += delta
	if _dwell > 0.0:
		_dwell = maxf(0.0, _dwell - delta)
		_set_doors(_dwell > 0.0)
		if _dwell <= 0.0 and _flip_after_dwell:
			_flip_after_dwell = false
			_direction = -_direction
		return
	_set_doors(false)
	var step := SPEED * delta
	var destination := _progress + step * _direction
	var stop := _next_stop(_progress, _direction)
	if stop >= 0.0:
		var passed: bool = (destination >= stop) if _direction > 0.0 else (destination <= stop)
		if passed:
			_progress = stop
			_dwell = DWELL_STOP
			_flip_after_dwell = stop < 1.0 or stop > route_length - 1.0
			_place(_progress)
			return
	_progress = clampf(destination, 0.5, maxf(0.6, route_length - 0.5))
	distance_travelled += step
	_place(_progress)


## The first stop ahead in the direction of travel, or -1 when the tram is
## between the last stop and the end of the wire.
func _next_stop(from: float, dir: float) -> float:
	var best := -1.0
	for s in _stops:
		if dir > 0.0 and s > from + 0.4:
			if best < 0.0 or s < best:
				best = s
		elif dir < 0.0 and s < from - 0.4:
			if best < 0.0 or s > best:
				best = s
	return best


func _place(dist: float) -> void:
	if route.size() < 2:
		return
	var remaining := clampf(dist, 0.0, route_length)
	for i in range(route.size() - 1):
		var a := route[i]
		var b := route[i + 1]
		var flat_a := Vector2(a.x, a.z)
		var seg := flat_a.distance_to(Vector2(b.x, b.z))
		if remaining <= seg and seg > 0.001:
			var t := remaining / seg
			var p := a.lerp(b, t)
			var facing := (b - a) * _direction
			facing.y = 0.0
			global_position = Vector3(p.x, RAIL_TOP, p.z)
			if facing.length_squared() > 0.001:
				rotation.y = atan2(facing.x, facing.z)
			return
		remaining -= seg
	var last := route[route.size() - 1]
	global_position = Vector3(last.x, RAIL_TOP, last.z)


func _set_doors(open: bool) -> void:
	if _door_mat == null:
		return
	_door_mat.emission_energy_multiplier = 2.2 if open else 0.25


func _length(pts: PackedVector3Array) -> float:
	var total := 0.0
	for i in range(pts.size() - 1):
		total += Vector2(pts[i].x, pts[i].z).distance_to(Vector2(pts[i + 1].x, pts[i + 1].z))
	return total


# ---------------------------------------------------------------------- model

func _build_model() -> void:
	var kit := MeshKit.new()
	kit.uv_scale = 0.5
	var green := Color(0.15, 0.4, 0.26)
	var cream := Color(0.92, 0.89, 0.76)
	var dark := Color(0.15, 0.16, 0.17)
	var roof_col := Color(0.58, 0.6, 0.61)
	var steel := Color(0.5, 0.52, 0.54)

	# Skirt, lower body, cream band, glazed upper band, cant rail and roof.
	kit.add_box("body", Vector3(0, 0.52, 0), Vector3(2.42, 0.55, 13.2), green.darkened(0.22))
	kit.add_box("body", Vector3(0, 1.04, 0), Vector3(2.62, 0.56, 13.9), green)
	kit.add_box("body", Vector3(0, 1.56, 0), Vector3(2.64, 0.5, 13.9), cream)
	kit.add_box("glass", Vector3(0, 2.1, 0), Vector3(2.6, 0.8, 13.5), Color(0.22, 0.28, 0.31))
	kit.add_box("body", Vector3(0, 2.56, 0), Vector3(2.62, 0.16, 13.9), cream)
	kit.add_box("body", Vector3(0, 2.79, 0), Vector3(2.4, 0.34, 13.55), roof_col)
	# Window pillars every bay.
	for i in 9:
		var z := -6.5 + float(i) * 1.63
		for side in [-1.0, 1.0]:
			kit.add_box("body", Vector3(float(side) * 1.303, 2.1, z), Vector3(0.05, 0.8, 0.13),
				cream.darkened(0.06))
	# Doors: two double sets per side, glazed and warm inside.
	for z in [-3.4, 3.4]:
		for side in [-1.0, 1.0]:
			kit.add_box("body", Vector3(float(side) * 1.315, 1.15, z), Vector3(0.04, 2.05, 1.4),
				cream.darkened(0.05))
			kit.add_box("door", Vector3(float(side) * 1.335, 2.05, z), Vector3(0.03, 0.78, 1.14),
				Color(0.2, 0.25, 0.28))
	# Ends: windscreen, headlight, bumper, route blind.
	for end in [-1.0, 1.0]:
		var z: float = float(end) * 6.97
		kit.add_box("glass", Vector3(0, 2.05, z), Vector3(2.24, 0.92, 0.06), Color(0.2, 0.26, 0.3))
		kit.add_box("body", Vector3(0, 0.62, z), Vector3(2.2, 0.34, 0.1), dark)
		for sx in [-0.78, 0.78]:
			kit.add_box("light", Vector3(float(sx), 0.82, float(end) * 7.01),
				Vector3(0.34, 0.2, 0.05), Color(1.0, 0.95, 0.85))
		kit.add_box("dest", Vector3(0, 2.66, z), Vector3(1.5, 0.3, 0.04), Color(1.0, 0.85, 0.32))
	# Pantograph up to the contact wire at 5.55 m.
	kit.add_beam("body", Vector3(0, 2.95, -2.4), Vector3(0, 5.35, -0.1), 0.07, steel)
	kit.add_beam("body", Vector3(-0.72, 5.32, 0.0), Vector3(0.72, 5.32, 0.0), 0.06, steel)
	kit.add_beam("body", Vector3(0, 5.35, -0.1), Vector3(0, 5.5, 0.0), 0.05, steel)
	# Bogies.
	for z in [-4.5, 4.5]:
		for side in [-1.0, 1.0]:
			kit.add_cylinder("body", Vector3(float(side) * 0.72, 0.4, z), 0.36, 0.36, 0.16,
				dark, 10, Vector3.RIGHT * float(side))

	var body_mat := StandardMaterial3D.new()
	body_mat.vertex_color_use_as_albedo = true
	body_mat.vertex_color_is_srgb = true
	body_mat.metallic = 0.2
	body_mat.roughness = 0.42
	body_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var glass_mat := StandardMaterial3D.new()
	glass_mat.vertex_color_use_as_albedo = true
	glass_mat.vertex_color_is_srgb = true
	glass_mat.albedo_color = Color(0.3, 0.35, 0.38, 0.62)
	glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_mat.metallic = 0.35
	glass_mat.roughness = 0.06
	glass_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	_door_mat = StandardMaterial3D.new()
	_door_mat.vertex_color_use_as_albedo = true
	_door_mat.vertex_color_is_srgb = true
	_door_mat.albedo_color = Color(0.5, 0.44, 0.34, 0.8)
	_door_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_door_mat.emission_enabled = true
	_door_mat.emission = Color(1.0, 0.82, 0.55)
	_door_mat.emission_energy_multiplier = 0.25
	_door_mat.roughness = 0.1

	var light_mat := StandardMaterial3D.new()
	light_mat.albedo_color = Color(1, 1, 1)
	light_mat.emission_enabled = true
	light_mat.emission = Color(1.0, 0.94, 0.8)
	light_mat.emission_energy_multiplier = 1.6

	var dest_mat := StandardMaterial3D.new()
	dest_mat.albedo_color = Color(0.2, 0.16, 0.06)
	dest_mat.emission_enabled = true
	dest_mat.emission = Color(1.0, 0.78, 0.22)
	dest_mat.emission_energy_multiplier = 1.4

	var mats: Dictionary = {
		"body": body_mat, "glass": glass_mat, "door": _door_mat,
		"light": light_mat, "dest": dest_mat,
	}
	kit.commit(self, mats, true, "TramMesh")

	# Route blind text, front and back, on the real destination.
	for end in [-1.0, 1.0]:
		var label := Label3D.new()
		label.text = "109  PORT MELBOURNE"
		label.font_size = 40
		label.pixel_size = 0.0042
		label.modulate = Color(0.16, 0.1, 0.02)
		label.outline_size = 0
		label.no_depth_test = false
		label.position = Vector3(0, 2.66, float(end) * 7.03)
		if end < 0.0:
			label.rotation.y = PI
		add_child(label)
