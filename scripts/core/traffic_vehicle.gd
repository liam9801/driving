class_name TrafficVehicle
extends Node3D
## Ambient Port Melbourne traffic.
##
## Kinematic lane follower with smooth steering, vehicle-following, signal
## obedience and working lamps. Geometry is generated once per car into a few
## merged meshes (vertex colours + emissive lens materials) so 28 cars cost a
## handful of draw calls each. Model forward axis is local +Z.

const GROUP := "traffic"

const KIND_HATCH := "hatch"
const KIND_SEDAN := "sedan"
const KIND_UTE := "ute"
const KIND_VAN := "van"
const KIND_SUV := "suv"

# Melbourne-plausible paint: white, silver, grey, black, red, blue, plus the
# odd tradie white ute and delivery van.
const PALETTE: Array[Color] = [
	Color(0.91, 0.91, 0.9), Color(0.82, 0.83, 0.84), Color(0.55, 0.57, 0.59),
	Color(0.32, 0.34, 0.36), Color(0.11, 0.11, 0.12), Color(0.52, 0.08, 0.09),
	Color(0.08, 0.17, 0.4), Color(0.72, 0.72, 0.69), Color(0.18, 0.26, 0.2),
]

var kind: String = KIND_HATCH
var colour: Color = Color(0.85, 0.85, 0.85)
var speed_mps: float = 0.0
var target_speed: float = 11.0
var base_speed: float = 11.0
var lane_name: String = ""
var lane_kind: String = "residential"
var path: PackedVector3Array = PackedVector3Array()
var path_index: int = 1
var manager: Node = null
var paused: bool = false
var finished: bool = false
var wheel_radius: float = 0.33
var length: float = 4.3
var width: float = 1.8
var wheelbase: float = 2.6

var _sill: float = 0.34
var _shoulder: float = 0.86
var _roof: float = 1.42
var _cabin_start: float = -1.4
var _cabin_end: float = 1.1
var _steer: float = 0.0
var _wheel_spin: float = 0.0
var _braking: bool = false
var _blink_timer: float = 0.0
var _blink_on: bool = false
var _blinking: bool = false
var _scan_timer: float = 0.0
var _others: Array[Node3D] = []
var _player: Node3D = null
var _spot_l: SpotLight3D = null
var _spot_r: SpotLight3D = null
var _light_budget: bool = false
var _steer_pivots: Array[Node3D] = []
var _spin_nodes: Array[MeshInstance3D] = []
var _tail_mat: StandardMaterial3D = null
var _ind_mat: StandardMaterial3D = null
var _head_mat: StandardMaterial3D = null
var _body_node: MeshInstance3D = null


func configure(mesh_seed: int, car_colour: Color, car_kind: String) -> void:
	kind = car_kind
	colour = car_colour
	add_to_group(GROUP)
	_apply_dimensions()
	var rng := RandomNumberGenerator.new()
	rng.seed = mesh_seed
	var wb_jitter: float = rng.randf_range(-0.04, 0.04)
	wheelbase += wb_jitter
	_build()


# ------------------------------------------------------------------ dimensions

func _apply_dimensions() -> void:
	match kind:
		KIND_SEDAN:
			length = 4.78; width = 1.82; wheelbase = 2.82
			_sill = 0.32; _shoulder = 0.84; _roof = 1.42
			_cabin_start = -1.25; _cabin_end = 1.18
			wheel_radius = 0.33
		KIND_UTE:
			length = 5.2; width = 1.86; wheelbase = 3.1
			_sill = 0.5; _shoulder = 1.02; _roof = 1.76
			_cabin_start = -0.45; _cabin_end = 0.95
			wheel_radius = 0.39
		KIND_VAN:
			length = 5.0; width = 1.9; wheelbase = 3.0
			_sill = 0.45; _shoulder = 1.16; _roof = 2.02
			_cabin_start = 0.5; _cabin_end = 2.1
			wheel_radius = 0.35
		KIND_SUV:
			length = 4.72; width = 1.88; wheelbase = 2.76
			_sill = 0.42; _shoulder = 0.95; _roof = 1.66
			_cabin_start = -1.55; _cabin_end = 1.1
			wheel_radius = 0.37
		_:
			length = 4.2; width = 1.78; wheelbase = 2.56
			_sill = 0.34; _shoulder = 0.86; _roof = 1.44
			_cabin_start = -1.35; _cabin_end = 1.05
			wheel_radius = 0.32


func _base_speed_for_lane(k: String) -> float:
	match k:
		"motorway", "trunk":
			return 21.0
		"primary":
			return 16.5
		"secondary":
			return 15.0
		"tertiary":
			return 13.5
		"service":
			return 8.0
		"living_street":
			return 7.0
		_:
			return 11.5


# ---------------------------------------------------------------------- build

func _build() -> void:
	var kit := MeshKit.new()
	kit.uv_scale = 1.0
	var interior := Vector3(0.0, (_sill + _roof) * 0.5, 0.0)
	_build_lower_body(kit, interior)
	_build_greenhouse(kit, interior)
	_build_details(kit, interior)

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(1, 1, 1)
	body_mat.vertex_color_use_as_albedo = true
	body_mat.vertex_color_is_srgb = true
	body_mat.metallic = 0.45
	body_mat.roughness = 0.3
	# Edge highlight: cars in traffic need some shape at 20-40 m, where a flat
	# shaded box otherwise reads as a grey brick.
	body_mat.rim_enabled = true
	body_mat.rim = 0.18
	body_mat.rim_tint = 0.55
	body_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var trim_mat := StandardMaterial3D.new()
	trim_mat.albedo_color = Color(0.075, 0.08, 0.085)
	trim_mat.roughness = 0.72
	trim_mat.metallic = 0.15
	trim_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.08, 0.115, 0.14, 0.66)
	glass_mat.roughness = 0.04
	glass_mat.metallic = 0.55
	glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	_head_mat = StandardMaterial3D.new()
	_head_mat.albedo_color = Color(1.0, 0.96, 0.86)
	_head_mat.emission_enabled = true
	_head_mat.emission = Color(1.0, 0.93, 0.76)
	_head_mat.emission_energy_multiplier = 2.4
	_head_mat.roughness = 0.2

	_tail_mat = StandardMaterial3D.new()
	_tail_mat.albedo_color = Color(0.5, 0.03, 0.03)
	_tail_mat.emission_enabled = true
	_tail_mat.emission = Color(1.0, 0.08, 0.05)
	_tail_mat.emission_energy_multiplier = 0.5
	_tail_mat.roughness = 0.3

	_ind_mat = StandardMaterial3D.new()
	_ind_mat.albedo_color = Color(0.55, 0.25, 0.02)
	_ind_mat.emission_enabled = true
	_ind_mat.emission = Color(1.0, 0.45, 0.05)
	_ind_mat.emission_energy_multiplier = 1.8

	var mats: Dictionary = {
		"body": body_mat, "glass": glass_mat, "head": _head_mat,
		"tail": _tail_mat, "ind": _ind_mat, "trim": trim_mat,
	}
	var insts := kit.commit(self, mats, true, "TrafficMesh")
	for mi in insts:
		if mi.name.ends_with("body"):
			_body_node = mi

	_build_wheels()
	_build_spotlights()


func _rings_for_body() -> Array[PackedVector3Array]:
	var rings: Array[PackedVector3Array] = []
	var hl: float = length * 0.5
	var hw: float = width * 0.5
	var front_low: float = _shoulder - 0.14
	rings.append(_ring(-hl, hw * 0.92, _sill + 0.04, _shoulder - 0.02))
	rings.append(_ring(-hl * 0.72, hw * 0.99, _sill, _shoulder))
	rings.append(_ring(_cabin_start - 0.05, hw, _sill - 0.02, _shoulder))
	rings.append(_ring(_cabin_end + 0.08, hw, _sill - 0.02, _shoulder))
	rings.append(_ring(hl * 0.62, hw * 0.98, _sill + 0.02, front_low))
	rings.append(_ring(hl * 0.94, hw * 0.9, _sill + 0.1, front_low - 0.06))
	rings.append(_ring(hl, hw * 0.74, _sill + 0.16, front_low - 0.14))
	return rings


func _build_lower_body(kit: MeshKit, interior: Vector3) -> void:
	var rings := _rings_for_body()
	_loft(kit, "body", rings, colour, interior)

	if kind == KIND_UTE:
		# Open tub behind the crew cab: floor, sides, tailgate.
		var hl: float = length * 0.5
		var bed_front: float = _cabin_start - 0.08
		var bed_back: float = -hl + 0.06
		var bed_y: float = _shoulder - 0.24
		var bed_hw: float = width * 0.5
		kit.add_box("body", Vector3(0, bed_y, (bed_front + bed_back) * 0.5),
			Vector3(bed_hw * 2.0, 0.08, bed_front - bed_back), colour.darkened(0.45))
		for side in [1.0, -1.0]:
			kit.add_box("body", Vector3(float(side) * bed_hw, bed_y + 0.26,
				(bed_front + bed_back) * 0.5),
				Vector3(0.08, 0.52, bed_front - bed_back), colour)
		kit.add_box("body", Vector3(0, bed_y + 0.26, bed_back),
			Vector3(bed_hw * 2.0, 0.52, 0.08), colour)
		# Sports bar behind the cab.
		kit.add_beam("body", Vector3(-bed_hw * 0.9, _shoulder + 0.02, bed_front),
			Vector3(bed_hw * 0.9, _shoulder + 0.02, bed_front), 0.07,
			Color(0.16, 0.17, 0.18))

	if kind == KIND_VAN:
		# Solid cargo box: roof panel and blank rear doors.
		var hl: float = length * 0.5
		kit.add_box("body", Vector3(0, _roof + 0.03, -0.35),
			Vector3(width * 0.86, 0.08, length * 0.72), colour)
		kit.add_box("body", Vector3(0, (_shoulder + _roof) * 0.5, -hl + 0.04),
			Vector3(width * 0.84, _roof - _shoulder, 0.06), colour.darkened(0.1))


func _build_greenhouse(kit: MeshKit, interior: Vector3) -> void:
	var hw: float = width * 0.5
	var z0: float = _cabin_start
	var z1: float = _cabin_end
	if kind == KIND_VAN:
		# Only the cab is glazed on a panel van.
		z0 = _cabin_start
		z1 = _cabin_end
	var rings: Array[PackedVector3Array] = []
	rings.append(_ring(z0, hw * 0.8, _shoulder - 0.06, _shoulder + 0.03, 0.55))
	rings.append(_ring(z0 + 0.42, hw * 0.78, _shoulder - 0.01, _roof - 0.03, 0.62))
	rings.append(_ring(z1 - 0.34, hw * 0.79, _shoulder - 0.01, _roof + 0.005, 0.62))
	rings.append(_ring(z1, hw * 0.72, _shoulder - 0.07, _roof - 0.12, 0.55))
	_loft(kit, "glass", rings, Color(1, 1, 1), Vector3(0, _roof * 0.75, (z0 + z1) * 0.5))

	# Painted roof panel and pillars so the glass reads as a greenhouse.
	var roof_center := Vector3(0, _roof + 0.03, (z0 + z1) * 0.5 + 0.05)
	kit.add_box("body", roof_center, Vector3(hw * 1.52, 0.07, absf(z1 - z0) * 0.66), colour)
	for side in [1.0, -1.0]:
		kit.add_beam("body", Vector3(float(side) * hw * 0.76, _shoulder - 0.03, z0 + 0.06),
			Vector3(float(side) * hw * 0.72, _roof - 0.02, z0 + 0.5), 0.06, colour.darkened(0.1))
		kit.add_beam("body", Vector3(float(side) * hw * 0.76, _shoulder - 0.03, z1 - 0.05),
			Vector3(float(side) * hw * 0.72, _roof - 0.02, z1 - 0.45), 0.06, colour.darkened(0.1))

	# Driver silhouette, visible through the tinted glass.
	kit.add_sphere("trim", Vector3(-width * 0.17, _shoulder + 0.33, z0 + 0.62), 0.13,
		Color(0.13, 0.12, 0.11), 4, 6)
	kit.add_box("trim", Vector3(-width * 0.17, _shoulder + 0.16, z0 + 0.66),
		Vector3(0.34, 0.34, 0.2), Color(0.16, 0.18, 0.2))
	kit.add_sphere("trim", Vector3(width * 0.19, _shoulder + 0.32, z0 + 0.6), 0.125,
		Color(0.2, 0.17, 0.14), 4, 6)


func _build_details(kit: MeshKit, interior: Vector3) -> void:
	var hl: float = length * 0.5
	var hw: float = width * 0.5
	var dark := Color(0.1, 0.11, 0.12)
	var chrome := Color(0.62, 0.64, 0.66)

	# Bumpers, grille, plate. Bumpers and arch trim are unpainted plastic, so
	# they get their own matte material instead of inheriting the glossy paint.
	kit.add_box("trim", Vector3(0, _sill + 0.16, hl + 0.02),
		Vector3(width * 0.94, 0.24, 0.1), dark)
	kit.add_box("trim", Vector3(0, _sill + 0.2, -hl - 0.02),
		Vector3(width * 0.94, 0.24, 0.1), dark)
	kit.add_box("trim", Vector3(0, _sill + 0.42, hl + 0.055),
		Vector3(width * 0.52, 0.18, 0.06), dark)
	kit.add_box("body", Vector3(0, _sill + 0.3, hl + 0.07),
		Vector3(0.42, 0.12, 0.03), Color(0.9, 0.9, 0.86))
	kit.add_box("body", Vector3(0, _sill + 0.36, -hl - 0.06),
		Vector3(0.42, 0.12, 0.03), Color(0.9, 0.9, 0.86))

	# Mirrors.
	for side in [1.0, -1.0]:
		kit.add_box("body", Vector3(float(side) * (hw + 0.06), _shoulder + 0.12,
			_cabin_start + 0.22), Vector3(0.16, 0.1, 0.09), colour.darkened(0.15))

	# Headlights, tail lights, indicators.
	var front_y: float = _shoulder - 0.16
	for side in [1.0, -1.0]:
		kit.add_box("head", Vector3(float(side) * hw * 0.62, front_y, hl - 0.02),
			Vector3(0.34, 0.13, 0.09), Color(1, 1, 1))
		kit.add_box("tail", Vector3(float(side) * hw * 0.66, front_y, -hl + 0.02),
			Vector3(0.3, 0.15, 0.08), Color(1, 1, 1))
		kit.add_box("ind", Vector3(float(side) * hw * 0.86, front_y, hl - 0.03),
			Vector3(0.12, 0.11, 0.07), Color(1, 1, 1))
		kit.add_box("ind", Vector3(float(side) * hw * 0.86, front_y, -hl + 0.03),
			Vector3(0.12, 0.13, 0.07), Color(1, 1, 1))

	# Exhaust, door handles, wheel-arch trim.
	kit.add_cylinder("trim", Vector3(hw * 0.5, _sill + 0.05, -hl - 0.06), 0.045, 0.045,
		0.16, chrome, 6, Vector3.BACK)
	for side in [1.0, -1.0]:
		for z in [_cabin_start + 0.5, _cabin_end - 0.4]:
			kit.add_box("body", Vector3(float(side) * (hw + 0.015), _shoulder - 0.24, z),
				Vector3(0.04, 0.05, 0.2), chrome)
		for z in [-wheelbase * 0.5, wheelbase * 0.5]:
			kit.add_box("trim", Vector3(float(side) * (hw + 0.01), _sill + 0.28, z),
				Vector3(0.05, 0.1, wheel_radius * 2.3), dark)


func _ring(z: float, hw: float, y_bottom: float, y_top: float,
		chamfer: float = 0.72) -> PackedVector3Array:
	var pts := PackedVector3Array()
	var h: float = maxf(0.05, y_top - y_bottom)
	pts.append(Vector3(hw * chamfer, y_bottom, z))
	pts.append(Vector3(hw, y_bottom + h * 0.22, z))
	pts.append(Vector3(hw, y_top - h * 0.18, z))
	pts.append(Vector3(hw * 0.9, y_top, z))
	pts.append(Vector3(-hw * 0.9, y_top, z))
	pts.append(Vector3(-hw, y_top - h * 0.18, z))
	pts.append(Vector3(-hw, y_bottom + h * 0.22, z))
	pts.append(Vector3(-hw * chamfer, y_bottom, z))
	return pts


func _loft(kit: MeshKit, key: String, rings: Array[PackedVector3Array], color: Color,
		interior: Vector3) -> void:
	if rings.size() < 2:
		return
	for r in range(rings.size() - 1):
		var a: PackedVector3Array = rings[r]
		var b: PackedVector3Array = rings[r + 1]
		var n: int = a.size()
		for i in n:
			var j: int = (i + 1) % n
			kit.add_quad_out(key, a[i], a[j], b[j], b[i], color, interior)
	var first: PackedVector3Array = rings[0]
	for i in range(1, first.size() - 1):
		kit.add_tri_out(key, first[0], first[i], first[i + 1], color, interior)
	var last: PackedVector3Array = rings[rings.size() - 1]
	for i in range(1, last.size() - 1):
		kit.add_tri_out(key, last[0], last[i], last[i + 1], color, interior)


func _build_wheels() -> void:
	var wheel_mesh := _build_wheel_mesh()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.7
	mat.metallic = 0.25
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	for i in 4:
		var front: bool = i < 2
		var side: float = 1.0 if (i % 2 == 0) else -1.0
		var z: float = wheelbase * 0.5 if front else -wheelbase * 0.5
		var pivot := Node3D.new()
		pivot.name = "WheelPivot%d" % i
		pivot.position = Vector3(side * (width * 0.5 - 0.06), wheel_radius, z)
		add_child(pivot)
		var mi := MeshInstance3D.new()
		mi.name = "Wheel%d" % i
		mi.mesh = wheel_mesh
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		pivot.add_child(mi)
		_spin_nodes.append(mi)
		if front:
			_steer_pivots.append(pivot)


func _build_wheel_mesh() -> ArrayMesh:
	var kit := MeshKit.new()
	kit.uv_scale = 1.0
	var tyre := Color(0.07, 0.07, 0.075)
	var rim := Color(0.66, 0.68, 0.7)
	var hub := Color(0.32, 0.33, 0.35)
	kit.add_cylinder("wheel", Vector3(-0.11, 0, 0), wheel_radius, wheel_radius, 0.22, tyre,
		12, Vector3.RIGHT)
	kit.add_cylinder("wheel", Vector3(0.1, 0, 0), wheel_radius * 0.66,
		wheel_radius * 0.66, 0.045, rim, 12, Vector3.RIGHT)
	kit.add_cylinder("wheel", Vector3(0.13, 0, 0), wheel_radius * 0.2,
		wheel_radius * 0.2, 0.03, hub, 8, Vector3.RIGHT)
	for s in 5:
		var a: float = TAU * float(s) / 5.0
		var inner := Vector3(0.12, cos(a) * wheel_radius * 0.16, sin(a) * wheel_radius * 0.16)
		var outer := Vector3(0.12, cos(a) * wheel_radius * 0.6, sin(a) * wheel_radius * 0.6)
		kit.add_beam("wheel", inner, outer, 0.045, rim)
	var holder := Node3D.new()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.6
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var insts := kit.commit(holder, {"wheel": mat}, false, "WheelMesh")
	var mesh: ArrayMesh = null
	if insts.size() > 0:
		mesh = insts[0].mesh as ArrayMesh
	holder.free()
	return mesh


func _build_spotlights() -> void:
	_spot_l = SpotLight3D.new()
	_spot_r = SpotLight3D.new()
	for s in [_spot_l, _spot_r]:
		s.light_energy = 2.2
		s.light_color = Color(1.0, 0.94, 0.82)
		s.spot_range = 26.0
		s.spot_angle = 32.0
		s.spot_angle_attenuation = 0.9
		s.shadow_enabled = false
		s.visible = false
		add_child(s)
	_spot_l.position = Vector3(-width * 0.3, _shoulder - 0.16, length * 0.5 + 0.1)
	_spot_r.position = Vector3(width * 0.3, _shoulder - 0.16, length * 0.5 + 0.1)
	for s in [_spot_l, _spot_r]:
		# SpotLight3D shines down its local -Z; the car model faces +Z.
		s.rotation_degrees = Vector3(-6, 180, 0)


## The manager only enables real spot lights for the few cars nearest the
## camera; everything else keeps its emissive lens geometry.
func set_light_budget(allowed: bool) -> void:
	if allowed == _light_budget:
		return
	_light_budget = allowed
	if _spot_l != null:
		_spot_l.visible = allowed
	if _spot_r != null:
		_spot_r.visible = allowed


func set_paused(p: bool) -> void:
	paused = p
	speed_mps = 0.0


func set_lane(lane: Dictionary, start_index: int = 1) -> void:
	var pts: PackedVector3Array = lane.get("points", PackedVector3Array())
	path = pts
	lane_name = str(lane.get("name", ""))
	lane_kind = str(lane.get("kind", "residential"))
	base_speed = _base_speed_for_lane(lane_kind) * randf_range(0.88, 1.08)
	target_speed = base_speed
	path_index = clampi(start_index, 1, maxi(1, path.size() - 1))
	finished = path.size() < 2
	if path.size() >= 2:
		global_position = path[path_index - 1] + Vector3(0, 0.02, 0)
		var dir: Vector3 = path[path_index] - path[path_index - 1]
		if dir.length_squared() > 0.001:
			rotation.y = atan2(dir.x, dir.z)
	speed_mps = base_speed * 0.7


# ------------------------------------------------------------------- movement

func _physics_process(delta: float) -> void:
	if paused or finished or path.size() < 2:
		return
	_update_scan(delta)
	var gap: float = _gap_ahead()
	var red_dist: float = _signal_stop_distance()

	var wanted: float = base_speed
	# Slow for the corner we are approaching.
	if path_index + 1 < path.size():
		var d0: Vector3 = path[path_index] - path[path_index - 1]
		var d1: Vector3 = path[path_index + 1] - path[path_index]
		if d0.length_squared() > 0.01 and d1.length_squared() > 0.01:
			var ang: float = absf(d0.normalized().angle_to(d1.normalized()))
			wanted *= clampf(1.0 - ang * 0.55, 0.42, 1.0)

	# Braking curves rather than linear creep: sqrt(2*a*d) is the fastest speed
	# from which the car can still pull up at 7 m/s² (following) / 6 m/s² (light).
	if gap < 24.0:
		wanted = minf(wanted, sqrt(2.0 * 7.0 * maxf(0.0, gap - 1.2)))
	if red_dist >= 0.0:
		wanted = minf(wanted, sqrt(2.0 * 6.0 * maxf(0.0, red_dist - 0.8)))
		if red_dist < 2.0:
			wanted = 0.0

	var accel: float = 3.2 if wanted > speed_mps else 8.5
	speed_mps = move_toward(speed_mps, wanted, accel * delta)
	if speed_mps < 0.05:
		speed_mps = 0.0

	_braking = wanted < speed_mps - 0.4 or speed_mps < 0.4
	if _tail_mat != null:
		_tail_mat.emission_energy_multiplier = 4.5 if _braking else 0.5

	_advance(speed_mps * delta)
	_update_visuals(delta)


func _advance(distance: float) -> void:
	var remaining: float = distance
	var guard: int = 0
	while remaining > 0.0001 and guard < 12:
		guard += 1
		if path_index >= path.size():
			finished = true
			return
		var here := Vector3(global_position.x, 0, global_position.z)
		var target := Vector3(path[path_index].x, 0, path[path_index].z)
		var to := target - here
		var dist := to.length()
		if dist <= remaining:
			global_position = Vector3(target.x, path[path_index].y + 0.02, target.z)
			remaining -= dist
			path_index += 1
			if path_index >= path.size():
				finished = true
				return
		else:
			var dir := to / dist
			global_position += Vector3(dir.x, 0, dir.z) * remaining
			global_position.y = path[path_index - 1].y + 0.02
			remaining = 0.0


func _update_visuals(delta: float) -> void:
	# Steering from a look-ahead point on the path.
	var ahead: Vector3 = _point_ahead(7.0)
	var local: Vector3 = ahead - global_position
	var desired_yaw: float = atan2(local.x, local.z)
	var diff: float = wrapf(desired_yaw - rotation.y, -PI, PI)
	var max_yaw_rate: float = 2.2 * delta * clampf(speed_mps / 8.0, 0.25, 1.6)
	_steer = clampf(diff, -0.55, 0.55)
	rotation.y += clampf(diff * 3.2 * delta, -max_yaw_rate, max_yaw_rate)

	for p in _steer_pivots:
		p.rotation.y = lerp_angle(p.rotation.y, _steer * 0.65, clampf(delta * 9.0, 0.0, 1.0))

	_wheel_spin += (speed_mps / maxf(wheel_radius, 0.1)) * delta
	for mi in _spin_nodes:
		mi.rotation.x = -_wheel_spin

	# Indicators when turning hard or edging out of a junction.
	_blinking = absf(_steer) > 0.18 and speed_mps < 9.0
	if _ind_mat != null:
		if _blinking:
			_blink_timer += delta
			if _blink_timer >= 0.42:
				_blink_timer = 0.0
				_blink_on = not _blink_on
			_ind_mat.emission_energy_multiplier = 3.2 if _blink_on else 0.15
		else:
			_blink_timer = 0.0
			_blink_on = false
			_ind_mat.emission_energy_multiplier = 0.15


## Walks forward from the car's current position along the remaining path.
## Starting at `path_index - 1` would point at ground already driven over and
## make the car spin on the spot.
func _point_ahead(dist: float) -> Vector3:
	var acc: float = 0.0
	var i: int = path_index
	var cursor: Vector3 = global_position
	while i < path.size() and acc < dist:
		var p: Vector3 = path[i]
		var seg: float = Vector2(p.x - cursor.x, p.z - cursor.z).length()
		if seg >= dist - acc:
			var t: float = (dist - acc) / maxf(seg, 0.001)
			return cursor.lerp(p, clampf(t, 0.0, 1.0))
		acc += seg
		cursor = p
		i += 1
	return path[path.size() - 1]


func _update_scan(delta: float) -> void:
	_scan_timer -= delta
	if _scan_timer > 0.0:
		return
	_scan_timer = 0.22
	_scan_world()


func _scan_world() -> void:
	_others.clear()
	for n in get_tree().get_nodes_in_group(GROUP):
		if n == self:
			continue
		if n is Node3D:
			_others.append(n as Node3D)
	var players := get_tree().get_nodes_in_group("player_vehicle")
	_player = null
	if players.size() > 0 and players[0] is Node3D:
		_player = players[0] as Node3D


func _gap_ahead() -> float:
	var forward := Vector3(sin(rotation.y), 0, cos(rotation.y))
	var best: float = 999.0
	for n in _others:
		if not is_instance_valid(n):
			continue
		var rel: Vector3 = n.global_position - global_position
		rel.y = 0
		var ahead: float = rel.dot(forward)
		if ahead <= 0.0 or ahead > 22.0:
			continue
		var lateral: float = absf(rel.dot(Vector3(forward.z, 0, -forward.x)))
		if lateral > 2.4:
			continue
		best = minf(best, ahead - 2.4)
	if _player != null and is_instance_valid(_player):
		var rel: Vector3 = _player.global_position - global_position
		rel.y = 0
		var ahead: float = rel.dot(forward)
		var lateral: float = absf(rel.dot(Vector3(forward.z, 0, -forward.x)))
		if ahead > 0.0 and ahead < 18.0 and lateral < 2.8:
			best = minf(best, ahead - 2.6)
	return best


func _signal_stop_distance() -> float:
	if manager == null or not is_instance_valid(manager):
		return -1.0
	if not manager.has_method("red_light_distance"):
		return -1.0
	var forward := Vector3(sin(rotation.y), 0, cos(rotation.y))
	var d: Variant = manager.call("red_light_distance", global_position, forward)
	return float(d) if d is float or d is int else -1.0


func is_stopped_at_light() -> bool:
	return speed_mps < 0.2 and _signal_stop_distance() >= 0.0
