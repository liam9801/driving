class_name CarModelBuilder
extends Node3D
## Procedural, multi-part car models for the five Port Melbourne autoshop cars.
##
## LOCAL SPACE: -Z is the nose, +X is the right-hand side, +Y is up, origin is
## the centre of the wheelbase at ground level (y = 0 is the contact patch).
## Wheel nodes are ordered FL, FR, RL, RR.
##
## Everything is generated from primitives + lofted cross-sections, so the whole
## car set ships with zero texture or mesh assets and every panel is paintable.

const FORWARD := Vector3(0.0, 0.0, -1.0)

var spec: Dictionary = {}
var tuning: TuningConfig

var _paint_mat: ShaderMaterial
var _mats: Dictionary = {}
var _body_root: Node3D
var _wheel_nodes: Array[Node3D] = []
var _spin_nodes: Array[Node3D] = []
var _steer_angle: float = 0.0
var _camber: float = 0.0
var _spin: float = 0.0
var _indicator: int = 0
var _brake: float = 0.0
var _reverse: bool = false
var _headlights: bool = false
var _blink_time: float = 0.0
var _blink_on: bool = false
var _wheel_signature: String = ""
var _tri_total: int = 0
var _cabin_z0: float = -1.0
var _cabin_z1: float = 1.2
var _belt_y: float = 1.0
var _roof_y: float = 1.44
var _cabin_table_cache: Array = []


func _ready() -> void:
	set_process(true)


func _process(delta: float) -> void:
	_blink_time += delta
	var want_on := fmod(_blink_time, 0.72) < 0.38
	if want_on != _blink_on:
		_blink_on = want_on
		_apply_indicator()


# --------------------------------------------------------------------- public

func build(p_spec: Dictionary, p_tuning: TuningConfig) -> void:
	spec = p_spec
	tuning = p_tuning
	if tuning == null:
		tuning = TuningConfig.new()
		tuning.car_id = str(spec.get("id", "hatch_euro"))
	if spec.is_empty():
		spec = CarSpecs.get_spec(tuning.car_id)

	_clear()
	_make_materials()
	_body_root = Node3D.new()
	_body_root.name = "Body"
	add_child(_body_root)

	_build_body()
	_build_cabin()
	_build_front()
	_build_rear()
	_build_sides()
	_build_aero()
	_build_interior()
	_build_wheels()
	_build_plates()
	_apply_ride_height()
	_apply_lights()
	_wheel_signature = _wheel_sig()
	force_update_transform()
	for w in _wheel_nodes:
		w.force_update_transform()


func get_wheel_nodes() -> Array[Node3D]:
	return _wheel_nodes


func set_steer(angle_rad: float) -> void:
	_steer_angle = angle_rad
	for i in 2:
		if i < _wheel_nodes.size():
			_wheel_nodes[i].rotation = Vector3(0.0, _steer_angle, _camber)


func set_wheel_spin(angle_rad: float) -> void:
	_spin = angle_rad
	for s in _spin_nodes:
		if is_instance_valid(s):
			s.rotation.x = _spin


func update_lights(brake: float, reverse: bool, headlights: bool, indicator: int) -> void:
	_brake = clampf(brake, 0.0, 1.0)
	_reverse = reverse
	_headlights = headlights
	_indicator = indicator
	_apply_lights()


func get_driver_eye() -> Vector3:
	# Right-hand drive: the driver sits on the right in Australia.
	var z: float = lerpf(_cabin_z0, _cabin_z1, 0.30)
	var y: float = lerpf(_belt_y, _roof_y, 0.46)
	if tuning != null:
		y -= tuning.ride_offset_m()
	return Vector3(0.36, y, z)


func get_hood_point() -> Vector3:
	var hood: float = float(spec.get("hood_height", 1.0))
	var length: float = float(spec.get("length", 4.3))
	var drop: float = tuning.ride_offset_m() if tuning != null else 0.0
	return Vector3(0.0, hood + 0.10 - drop, -length * 0.5 + 0.55)


func get_chase_anchor() -> Vector3:
	var roof: float = float(spec.get("roof_height", 1.44))
	var length: float = float(spec.get("length", 4.3))
	var drop: float = tuning.ride_offset_m() if tuning != null else 0.0
	return Vector3(0.0, roof * 0.72 - drop, length * 0.12)


func paint_material() -> ShaderMaterial:
	return _paint_mat


func set_tuning_live(p_tuning: TuningConfig) -> void:
	tuning = p_tuning
	_apply_paint_uniforms()
	_apply_ride_height()
	if _mats.has("caliper"):
		_mats["caliper"].albedo_color = tuning.caliper_color
	if _wheel_sig() != _wheel_signature:
		_wheel_signature = _wheel_sig()
		_rebuild_wheels()
		set_steer(_steer_angle)
		set_wheel_spin(_spin)


func triangle_count() -> int:
	return _tri_total


# -------------------------------------------------------------------- helpers

func _clear() -> void:
	for child in get_children():
		remove_child(child)
		child.free()
	_wheel_nodes.clear()
	_spin_nodes.clear()
	_mats.clear()
	_paint_mat = null
	_tri_total = 0


func _mat(albedo: Color, roughness: float, metallic: float = 0.0,
		transparent: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.roughness = roughness
	m.metallic = metallic
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if transparent:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		m.cull_mode = BaseMaterial3D.CULL_BACK
	return m


func _emissive(albedo: Color, emission: Color, energy: float) -> StandardMaterial3D:
	var m := _mat(albedo, 0.35, 0.0)
	m.emission_enabled = true
	m.emission = emission
	m.emission_energy_multiplier = energy
	return m


func _make_materials() -> void:
	_paint_mat = _make_paint_material()
	_mats = {
		"paint": _paint_mat,
		"carbon": _mat(Color(0.052, 0.055, 0.06), 0.34, 0.35),
		# Tinted glass you can see the seats through, with a hard sky reflection.
		"glass": _mat(Color(0.035, 0.05, 0.062, 0.56), 0.03, 0.45, true),
		"trim": _mat(Color(0.04, 0.042, 0.046), 0.78, 0.0),
		"chrome": _mat(Color(0.86, 0.88, 0.9), 0.07, 1.0),
		# Rubber is matte and slightly warm, not black plastic.
		"tyre": _mat(Color(0.045, 0.044, 0.046), 0.95, 0.0),
		"rim": _mat(Color(0.52, 0.53, 0.55), 0.16, 0.95),
		"caliper": _mat(tuning.caliper_color, 0.36, 0.3),
		"disc": _mat(Color(0.32, 0.33, 0.35), 0.42, 0.9),
		"interior": _mat(Color(0.075, 0.075, 0.085), 0.9, 0.0),
		"plate": _mat(Color(0.93, 0.93, 0.9), 0.55, 0.0),
		"under": _mat(Color(0.022, 0.022, 0.026), 0.95, 0.0),
		"head": _emissive(Color(0.86, 0.91, 0.97), Color(0.82, 0.9, 1.0), 0.7),
		"tail": _emissive(Color(0.32, 0.03, 0.03), Color(1.0, 0.07, 0.05), 0.9),
		"reverse": _emissive(Color(0.8, 0.8, 0.8), Color(1.0, 1.0, 1.0), 0.0),
		"amber_l": _emissive(Color(0.5, 0.28, 0.03), Color(1.0, 0.55, 0.05), 0.0),
		"amber_r": _emissive(Color(0.5, 0.28, 0.03), Color(1.0, 0.55, 0.05), 0.0),
	}
	_apply_paint_uniforms()


func _make_paint_material() -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	var shader: Shader = load("res://shaders/car_paint.gdshader")
	if shader != null:
		sm.shader = shader
	return sm


func _apply_ride_height() -> void:
	if _body_root != null and tuning != null:
		_body_root.position.y = -tuning.ride_offset_m()


func _apply_paint_uniforms() -> void:
	if _paint_mat == null or tuning == null:
		return
	var rough := 0.14
	var metal := 0.5
	var flake := 0.5
	match tuning.paint_type:
		TuningConfig.PAINT_GLOSS:
			rough = 0.1
			metal = 0.18
			flake = 0.12
		TuningConfig.PAINT_METALLIC:
			rough = 0.16
			metal = 0.62
			flake = 0.8
		TuningConfig.PAINT_PEARL:
			rough = 0.13
			metal = 0.55
			flake = 0.9
		TuningConfig.PAINT_SATIN:
			rough = 0.36
			metal = 0.3
			flake = 0.12
		TuningConfig.PAINT_MATTE:
			rough = 0.72
			metal = 0.05
			flake = 0.0
	var pearl: Color = tuning.paint_color.lightened(0.42)
	pearl = Color(pearl.r * 0.92, pearl.g * 0.9, minf(1.0, pearl.b * 1.12))
	_paint_mat.set_shader_parameter("paint_color", tuning.paint_color)
	_paint_mat.set_shader_parameter("pearl_tint", pearl)
	_paint_mat.set_shader_parameter("roof_color", tuning.roof_color)
	_paint_mat.set_shader_parameter("metallic", metal)
	_paint_mat.set_shader_parameter("flake_strength", flake)
	_paint_mat.set_shader_parameter("flake_scale", 640.0)
	_paint_mat.set_shader_parameter("roughness_base", rough)
	_paint_mat.set_shader_parameter("clearcoat", 1.0 - rough * 0.8)
	_paint_mat.set_shader_parameter("two_tone", 1.0 if tuning.roof_two_tone else 0.0)
	var roof: float = float(spec.get("roof_height", 1.44))
	_paint_mat.set_shader_parameter("two_tone_split", roof - 0.24)
	_paint_mat.set_shader_parameter("dirt", 0.35)


func _ring(hw: float, y0: float, y1: float, tumble: float, sill: float,
		crown: float, n: int = 16) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var cy := (y0 + y1) * 0.5
	var hh := maxf((y1 - y0) * 0.5, 0.001)
	for i in n:
		var t := TAU * (float(i) + 0.5) / float(n)
		var c := cos(t)
		var s := sin(t)
		var x := signf(c) * pow(absf(c), 0.42) * hw
		var ny := signf(s) * pow(absf(s), 0.55)
		var up := (ny + 1.0) * 0.5
		x *= 1.0 - sill * pow(1.0 - up, 2.4)
		x *= 1.0 - tumble * pow(up, 1.5)
		var yv := cy + ny * hh
		yv += crown * (1.0 - absf(x) / maxf(hw, 0.001)) * up
		pts.append(Vector2(clampf(x, -hw, hw), yv))
	return pts


func _section(z: float, hw: float, y0: float, y1: float, tumble: float = 0.0,
		sill: float = 0.05, crown: float = 0.0, n: int = 16) -> Dictionary:
	var ring := _ring(hw, y0, y1, tumble, sill, crown, n)
	var cy := 0.0
	for p in ring:
		cy += p.y
	cy /= float(ring.size())
	return {"z": z, "ring": ring, "cy": cy, "hw": hw, "y0": y0, "y1": y1}


func _loft(kit: MeshKit, key: String, sections: Array, color: Color,
		cap_start: bool = true, cap_end: bool = true) -> void:
	if sections.size() < 2:
		return
	for i in range(sections.size() - 1):
		var s0: Dictionary = sections[i]
		var s1: Dictionary = sections[i + 1]
		var r0: PackedVector2Array = s0["ring"]
		var r1: PackedVector2Array = s1["ring"]
		var z0: float = s0["z"]
		var z1: float = s1["z"]
		var n: int = mini(r0.size(), r1.size())
		var mid := Vector3(0.0, (float(s0["cy"]) + float(s1["cy"])) * 0.5, (z0 + z1) * 0.5)
		for k in n:
			var k2 := (k + 1) % n
			var a := Vector3(r0[k].x, r0[k].y, z0)
			var b := Vector3(r0[k2].x, r0[k2].y, z0)
			var c := Vector3(r1[k2].x, r1[k2].y, z1)
			var d := Vector3(r1[k].x, r1[k].y, z1)
			kit.add_quad_out(key, a, b, c, d, color, mid)
	if cap_start:
		_cap(kit, key, sections[0], color, -1.0)
	if cap_end:
		_cap(kit, key, sections[sections.size() - 1], color, 1.0)


func _cap(kit: MeshKit, key: String, sec: Dictionary, color: Color,
		face_sign: float) -> void:
	var ring: PackedVector2Array = sec["ring"]
	var z: float = sec["z"]
	var c := Vector2.ZERO
	for p in ring:
		c += p
	c /= float(ring.size())
	var center := Vector3(c.x, c.y, z)
	var interior := center - Vector3(0.0, 0.0, face_sign * 0.6)
	for i in ring.size():
		var a := Vector3(ring[i].x, ring[i].y, z)
		var b := Vector3(ring[(i + 1) % ring.size()].x, ring[(i + 1) % ring.size()].y, z)
		kit.add_tri_out(key, center, a, b, color, interior)


func _dims() -> Dictionary:
	return {
		"L": float(spec.get("length", 4.3)),
		"W": float(spec.get("width", 1.8)),
		"HW": float(spec.get("width", 1.8)) * 0.5,
		"H": float(spec.get("height", 1.45)),
		"WB": float(spec.get("wheelbase", 2.6)),
		"belt": float(spec.get("hood_height", 1.0)),
		"roof": float(spec.get("roof_height", 1.44)),
		"floor": maxf(0.14, float(spec.get("wheel_radius", 0.34)) * 0.62),
		"r": float(spec.get("wheel_radius", 0.34)),
	}


func _style() -> String:
	return str(spec.get("style", "hatch"))


# ----------------------------------------------------------------- body shell

func _build_body() -> void:
	var d := _dims()
	var L: float = d["L"]
	var hw: float = d["HW"]
	var belt: float = d["belt"]
	var floor_y: float = d["floor"]
	var zN := -L * 0.5
	var sections: Array = []

	match _style():
		"hatch":
			sections = [
				_section(zN, hw * 0.58, floor_y + 0.28, belt * 0.80, 0.02, 0.1),
				_section(zN + 0.07, hw * 0.75, floor_y + 0.17, belt * 0.88, 0.04, 0.1),
				_section(zN + 0.20, hw * 0.88, floor_y + 0.09, belt * 0.95, 0.05, 0.08),
				_section(zN + 0.36, hw * 0.95, floor_y + 0.04, belt * 1.00, 0.06, 0.06),
				_section(zN + 0.62, hw * 0.985, floor_y + 0.01, belt * 1.015, 0.07, 0.05),
				_section(zN + 1.02, hw, floor_y, belt * 1.03, 0.08, 0.04),
				_section(zN + 1.45, hw, floor_y, belt * 1.04, 0.09, 0.04),
				_section(zN + 2.10, hw, floor_y, belt * 1.045, 0.09, 0.04),
				_section(zN + 2.62, hw * 0.998, floor_y + 0.005, belt * 1.045, 0.09, 0.04),
				_section(zN + 3.15, hw * 0.99, floor_y + 0.01, belt * 1.04, 0.08, 0.05),
				_section(zN + 3.66, hw * 0.975, floor_y + 0.02, belt * 1.03, 0.07, 0.06),
				_section(zN + 3.98, hw * 0.94, floor_y + 0.05, belt * 1.00, 0.05, 0.08),
				_section(L * 0.5, hw * 0.82, floor_y + 0.12, belt * 0.92, 0.03, 0.1),
			]
		"coupe":
			sections = [
				_section(zN, hw * 0.54, floor_y + 0.24, belt * 0.68, 0.02, 0.12),
				_section(zN + 0.06, hw * 0.72, floor_y + 0.14, belt * 0.79, 0.04, 0.1),
				_section(zN + 0.18, hw * 0.88, floor_y + 0.07, belt * 0.88, 0.05, 0.08),
				_section(zN + 0.34, hw * 0.955, floor_y + 0.02, belt * 0.95, 0.06, 0.05),
				_section(zN + 0.62, hw * 0.99, floor_y, belt * 0.985, 0.08, 0.04),
				_section(zN + 1.05, hw, floor_y - 0.005, belt * 1.0, 0.09, 0.035),
				_section(zN + 1.55, hw, floor_y - 0.005, belt * 1.01, 0.1, 0.035),
				_section(zN + 2.15, hw, floor_y, belt * 1.02, 0.1, 0.04),
				_section(zN + 2.70, hw * 0.995, floor_y + 0.005, belt * 1.03, 0.09, 0.05),
				_section(zN + 3.20, hw * 0.98, floor_y + 0.015, belt * 1.035, 0.08, 0.06),
				_section(zN + 3.62, hw * 0.955, floor_y + 0.04, belt * 1.02, 0.06, 0.08),
				_section(zN + 3.95, hw * 0.91, floor_y + 0.07, belt * 0.99, 0.04, 0.1),
				_section(L * 0.5, hw * 0.78, floor_y + 0.16, belt * 0.9, 0.02, 0.12),
			]
		"sedan":
			sections = [
				_section(zN, hw * 0.56, floor_y + 0.26, belt * 0.75, 0.02, 0.1),
				_section(zN + 0.08, hw * 0.74, floor_y + 0.15, belt * 0.86, 0.04, 0.09),
				_section(zN + 0.22, hw * 0.88, floor_y + 0.07, belt * 0.93, 0.05, 0.07),
				_section(zN + 0.40, hw * 0.95, floor_y + 0.03, belt * 0.99, 0.06, 0.05),
				_section(zN + 0.68, hw * 0.99, floor_y, belt * 1.02, 0.08, 0.04),
				_section(zN + 1.15, hw, floor_y - 0.005, belt * 1.03, 0.09, 0.035),
				_section(zN + 1.65, hw, floor_y - 0.005, belt * 1.04, 0.09, 0.035),
				_section(zN + 2.20, hw, floor_y, belt * 1.045, 0.09, 0.04),
				_section(zN + 2.75, hw * 0.998, floor_y + 0.005, belt * 1.045, 0.09, 0.04),
				_section(zN + 3.25, hw * 0.99, floor_y + 0.015, belt * 1.04, 0.08, 0.05),
				_section(zN + 3.75, hw * 0.975, floor_y + 0.025, belt * 1.03, 0.07, 0.06),
				_section(zN + 4.20, hw * 0.95, floor_y + 0.05, belt * 1.00, 0.05, 0.08),
				_section(zN + 4.55, hw * 0.90, floor_y + 0.09, belt * 0.92, 0.03, 0.1),
				_section(L * 0.5, hw * 0.82, floor_y + 0.16, belt * 0.84, 0.02, 0.12),
			]
		"ute":
			sections = [
				_section(zN, hw * 0.6, floor_y + 0.32, belt * 0.83, 0.02, 0.1),
				_section(zN + 0.08, hw * 0.78, floor_y + 0.2, belt * 0.92, 0.04, 0.08),
				_section(zN + 0.22, hw * 0.92, floor_y + 0.11, belt * 0.98, 0.05, 0.06),
				_section(zN + 0.38, hw * 0.98, floor_y + 0.06, belt * 1.01, 0.06, 0.05),
				_section(zN + 0.66, hw, floor_y + 0.02, belt * 1.03, 0.07, 0.04),
				_section(zN + 1.15, hw, floor_y, belt * 1.04, 0.08, 0.035),
				_section(zN + 1.70, hw, floor_y, belt * 1.05, 0.08, 0.035),
				_section(zN + 2.30, hw, floor_y + 0.01, belt * 1.055, 0.08, 0.035),
				_section(zN + 3.35, hw, floor_y + 0.01, belt * 1.055, 0.08, 0.035),
				_section(zN + 3.95, hw * 0.995, floor_y + 0.03, belt * 1.05, 0.07, 0.04),
			]
		"suv":
			sections = [
				_section(zN, hw * 0.62, floor_y + 0.32, belt * 0.83, 0.02, 0.1),
				_section(zN + 0.08, hw * 0.8, floor_y + 0.2, belt * 0.92, 0.04, 0.08),
				_section(zN + 0.22, hw * 0.94, floor_y + 0.1, belt * 0.99, 0.05, 0.06),
				_section(zN + 0.42, hw * 0.99, floor_y + 0.04, belt * 1.02, 0.06, 0.05),
				_section(zN + 0.74, hw, floor_y + 0.01, belt * 1.04, 0.08, 0.04),
				_section(zN + 1.20, hw, floor_y, belt * 1.05, 0.09, 0.04),
				_section(zN + 1.80, hw, floor_y, belt * 1.06, 0.09, 0.04),
				_section(zN + 2.45, hw, floor_y, belt * 1.065, 0.09, 0.04),
				_section(zN + 3.10, hw * 0.998, floor_y + 0.01, belt * 1.065, 0.09, 0.04),
				_section(zN + 3.65, hw * 0.99, floor_y + 0.02, belt * 1.06, 0.08, 0.05),
				_section(zN + 4.10, hw * 0.97, floor_y + 0.04, belt * 1.05, 0.07, 0.06),
				_section(zN + 4.45, hw * 0.93, floor_y + 0.08, belt * 1.02, 0.05, 0.08),
				_section(L * 0.5, hw * 0.84, floor_y + 0.18, belt * 0.95, 0.03, 0.1),
			]

	var kit := MeshKit.new()
	kit.uv_scale = 0.5
	_loft(kit, "paint", sections, Color.WHITE, true, true)

	# Rocker/underbody shadow line so the car does not look like a floating box.
	var under_y: float = floor_y
	kit.add_box("under", Vector3(0.0, under_y - 0.05, 0.0),
		Vector3(hw * 1.30, 0.08, L * 0.74), Color.WHITE)

	_tri_total += kit.triangle_count()
	kit.commit(_body_root, _mats, true, "Shell")


func _cabin_table() -> Array:
	match _style():
		"hatch":
			return [
				[-1.15, 0.80, 0.02], [-0.95, 0.84, 0.30], [-0.55, 0.87, 0.90],
				[-0.05, 0.87, 0.99], [0.55, 0.865, 1.00], [0.95, 0.84, 0.98],
				[1.30, 0.79, 0.88], [1.62, 0.70, 0.62], [1.80, 0.58, 0.28],
			]
		"coupe":
			return [
				[-1.20, 0.78, 0.02], [-1.00, 0.83, 0.28], [-0.55, 0.86, 0.88],
				[-0.05, 0.86, 0.99], [0.55, 0.855, 1.00], [1.00, 0.82, 0.96],
				[1.40, 0.76, 0.82], [1.75, 0.66, 0.52], [1.95, 0.52, 0.20],
			]
		"sedan":
			return [
				[-1.25, 0.79, 0.02], [-1.02, 0.83, 0.32], [-0.60, 0.86, 0.90],
				[-0.10, 0.865, 0.99], [0.55, 0.86, 1.00], [0.95, 0.845, 0.99],
				[1.20, 0.80, 0.92], [1.42, 0.72, 0.60], [1.55, 0.62, 0.20],
			]
		"ute":
			return [
				[-1.30, 0.79, 0.02], [-1.05, 0.84, 0.30], [-0.60, 0.87, 0.88],
				[-0.10, 0.87, 0.99], [0.55, 0.865, 1.00], [1.00, 0.85, 0.99],
				[1.28, 0.80, 0.90], [1.38, 0.70, 0.42],
			]
		"suv":
			return [
				[-1.30, 0.80, 0.02], [-1.05, 0.845, 0.30], [-0.60, 0.875, 0.90],
				[-0.10, 0.88, 0.99], [0.55, 0.875, 1.00], [1.00, 0.865, 1.00],
				[1.30, 0.845, 0.98], [1.45, 0.80, 0.76],
			]
	return []


func _cabin_top_at(z: float) -> float:
	var tbl := _cabin_table_cache
	if tbl.size() < 2:
		return _roof_y
	for i in range(tbl.size() - 1):
		var z0: float = float(tbl[i][0])
		var z1: float = float(tbl[i + 1][0])
		if z >= z0 and z <= z1:
			var t: float = clampf((z - z0) / maxf(z1 - z0, 0.001), 0.0, 1.0)
			var t0: float = lerpf(_belt_y, _roof_y, float(tbl[i][2]))
			var t1: float = lerpf(_belt_y, _roof_y, float(tbl[i + 1][2]))
			return lerpf(t0, t1, t)
	if z < float(tbl[0][0]):
		return _belt_y
	return _roof_y


func _build_cabin() -> void:
	var d := _dims()
	var hw: float = d["HW"]
	_belt_y = float(d["belt"])
	_roof_y = float(d["roof"])
	var table := _cabin_table()
	_cabin_table_cache = table
	var sections: Array = []
	for row in table:
		var z: float = float(row[0])
		var wf: float = float(row[1])
		var tf: float = float(row[2])
		var top: float = lerpf(_belt_y, _roof_y, tf)
		sections.append(_section(z, hw * wf, _belt_y - 0.03, top, 0.13, 0.0, 0.018))
	if sections.size() < 2:
		return
	_cabin_z0 = float(table[0][0])
	_cabin_z1 = float(table[table.size() - 1][0])

	var kit := MeshKit.new()
	kit.uv_scale = 0.5
	_loft(kit, "glass", sections, Color.WHITE, false, false)

	# Painted roof cap over the roof run.
	var roof_secs: Array = []
	for row in table:
		var tf: float = float(row[2])
		if tf < 0.86:
			continue
		var z: float = float(row[0])
		var top: float = lerpf(_belt_y, _roof_y, tf)
		roof_secs.append(_section(z, hw * float(row[1]) * 1.012, top - 0.06,
			top + 0.014, 0.05, 0.0, 0.0, 12))
	if roof_secs.size() >= 2:
		_loft(kit, "paint", roof_secs, Color.WHITE, true, true)

	# A / B / C pillars: slim painted strips at the edge of the glass.
	var span: float = absf(_cabin_z1 - _cabin_z0)
	var pillar_z: Array[float] = [
		_cabin_z0 + span * 0.10,
		_cabin_z0 + span * 0.56,
		_cabin_z0 + span * 0.80,
	]
	for i in 3:
		var zpos: float = pillar_z[i]
		var top_y: float = _cabin_top_at(zpos) + 0.005
		for side in [-1.0, 1.0]:
			var px: float = side * hw * 0.80
			var base_z: float = zpos + (0.12 if i == 0 else (-0.14 if i == 2 else 0.0))
			kit.add_beam("paint", Vector3(px, _belt_y - 0.02, base_z),
				Vector3(px - side * hw * 0.05, top_y, zpos), 0.085, Color.WHITE, 0.05)

	# Beltline trim.
	var bl_z: float = (_cabin_z0 + _cabin_z1) * 0.5
	var bl_len: float = absf(_cabin_z1 - _cabin_z0) * 0.80
	for side in [-1.0, 1.0]:
		kit.add_box("chrome", Vector3(side * hw * 0.86, _belt_y - 0.005, bl_z),
			Vector3(0.03, 0.022, bl_len), Color.WHITE)

	_tri_total += kit.triangle_count()
	kit.commit(_body_root, _mats, true, "Cabin")


# ------------------------------------------------------------------- front end

func _build_front() -> void:
	var d := _dims()
	var hw: float = d["HW"]
	var belt: float = d["belt"]
	var floor_y: float = d["floor"]
	var zN: float = -float(d["L"]) * 0.5

	var kit := MeshKit.new()
	kit.uv_scale = 0.5

	# Grille aperture with slats.
	var grille_h: float = (belt - floor_y) * 0.30
	var grille_y: float = floor_y + (belt - floor_y) * 0.46
	kit.add_box("trim", Vector3(0.0, grille_y, zN + 0.055),
		Vector3(hw * 1.18, grille_h, 0.09), Color.WHITE)
	for i in 5:
		kit.add_box("trim", Vector3(0.0, grille_y - grille_h * 0.5 + grille_h * (float(i) + 0.5) / 5.0,
			zN + 0.01), Vector3(hw * 1.16, 0.012, 0.03), Color.WHITE)
	kit.add_box("chrome", Vector3(0.0, grille_y + grille_h * 0.5, zN + 0.03),
		Vector3(hw * 1.2, 0.02, 0.04), Color.WHITE)

	# Lower intake + fog lamp pods + body-colour bumper bar.
	kit.add_box("trim", Vector3(0.0, floor_y + 0.07, zN + 0.06),
		Vector3(hw * 1.5, 0.14, 0.07), Color.WHITE)
	kit.add_box("paint", Vector3(0.0, grille_y - grille_h * 0.92, zN + 0.075),
		Vector3(hw * 1.55, 0.11, 0.09), Color.WHITE)

	# Headlight clusters: angular housings with an emissive lens and an LED blade.
	for side in [-1.0, 1.0]:
		var x: float = side * hw * 0.66
		var y: float = belt * 0.92 - 0.02
		var basis := Basis(Vector3.UP, side * -0.06)
		kit.add_box_basis("trim", Vector3(x, y, zN + 0.10),
			Vector3(hw * 0.52, 0.13, 0.16), Color.WHITE, basis)
		kit.add_box_basis("head", Vector3(x, y, zN + 0.025),
			Vector3(hw * 0.46, 0.10, 0.05), Color.WHITE, basis)
		# LED signature blade.
		kit.add_box("head", Vector3(x + side * hw * 0.02, y + 0.065, zN + 0.015),
			Vector3(hw * 0.34, 0.016, 0.03), Color.WHITE)
		# Indicator repeaters at the outer edge.
		kit.add_box("amber_l" if side < 0.0 else "amber_r",
			Vector3(x - side * hw * 0.22, y - 0.045, zN + 0.02),
			Vector3(hw * 0.10, 0.055, 0.03), Color.WHITE)

	# Bonnet shut line and wipers.
	kit.add_box("trim", Vector3(0.0, belt * 1.035, zN + 0.62),
		Vector3(hw * 1.86, 0.012, 0.02), Color.WHITE)
	var ws_z: float = float(spec.get("cabin_start", -0.4)) - 0.06
	for side in [-1.0, 1.0]:
		kit.add_beam("trim", Vector3(side * hw * 0.30, belt + 0.01, ws_z + 0.02),
			Vector3(side * hw * 0.58, belt + 0.02, ws_z + 0.16), 0.016, Color.WHITE,
			0.012)

	# Front plate.
	kit.add_box("plate", Vector3(0.0, floor_y + 0.20, zN + 0.005),
		Vector3(0.42, 0.11, 0.015), Color.WHITE)

	_tri_total += kit.triangle_count()
	kit.commit(_body_root, _mats, true, "Front")


func _build_rear() -> void:
	var d := _dims()
	var hw: float = d["HW"]
	var belt: float = d["belt"]
	var floor_y: float = d["floor"]
	var zT: float = float(d["L"]) * 0.5
	var is_ute := _style() == "ute"

	var kit := MeshKit.new()
	kit.uv_scale = 0.5

	# Tail lamp clusters on the rear corners.
	for side in [-1.0, 1.0]:
		var x: float = side * hw * 0.66
		var y: float = belt * 0.92
		kit.add_box("trim", Vector3(x, y, zT - 0.10), Vector3(hw * 0.5, 0.15, 0.06), Color.WHITE)
		kit.add_box("tail", Vector3(x, y, zT - 0.045), Vector3(hw * 0.46, 0.12, 0.045), Color.WHITE)
		kit.add_box("tail", Vector3(x, y + 0.075, zT - 0.06),
			Vector3(hw * 0.30, 0.02, 0.035), Color.WHITE)

	# High-level brake light.
	kit.add_box("tail", Vector3(0.0, belt + 0.03, zT - 0.22),
		Vector3(hw * 0.6, 0.018, 0.03), Color.WHITE)

	# Rear valance / diffuser.
	kit.add_box("trim", Vector3(0.0, floor_y + 0.04, zT - 0.16),
		Vector3(hw * 1.7, 0.12, 0.18), Color.WHITE)
	for i in 4:
		kit.add_box("carbon", Vector3((float(i) - 1.5) * hw * 0.34,
			floor_y + 0.02, zT - 0.06), Vector3(0.02, 0.14, 0.16), Color.WHITE)

	# Number plate recess and plate.
	kit.add_box("trim", Vector3(0.0, floor_y + 0.22, zT - 0.12),
		Vector3(0.48, 0.14, 0.03), Color.WHITE)
	kit.add_box("plate", Vector3(0.0, floor_y + 0.22, zT - 0.145),
		Vector3(0.44, 0.115, 0.012), Color.WHITE)

	# Reverse lamp.
	kit.add_box("reverse", Vector3(hw * 0.34, floor_y + 0.22, zT - 0.14),
		Vector3(0.10, 0.05, 0.02), Color.WHITE)

	# Boot/tailgate shut line, so the rear panel reads as a separate pressing.
	if _style() != "ute":
		kit.add_box("trim", Vector3(0.0, belt + 0.005, zT - 0.52),
			Vector3(hw * 1.66, 0.012, 0.016), Color.WHITE)

	# Exhaust tips.
	_add_exhausts(kit, zT, floor_y)

	if _style() == "coupe":
		# Ducktail lip built into the boot.
		kit.add_box("paint", Vector3(0.0, belt * 0.99, zT - 0.28),
			Vector3(hw * 1.8, 0.05, 0.22), Color.WHITE)
	elif is_ute:
		kit.add_box("chrome", Vector3(0.0, belt + 0.06, zT - 0.10),
			Vector3(hw * 1.5, 0.05, 0.06), Color.WHITE)
	else:
		kit.add_box("paint", Vector3(0.0, belt * 1.02, zT - 0.16),
			Vector3(hw * 1.82, 0.04, 0.12), Color.WHITE)

	if is_ute:
		_build_tray(kit)

	_tri_total += kit.triangle_count()
	kit.commit(_body_root, _mats, true, "Rear")


func _add_exhausts(kit: MeshKit, zT: float, floor_y: float) -> void:
	var hw: float = _dims()["HW"]
	var pipe_r: float = 0.037
	var y: float = floor_y + 0.03
	match tuning.exhaust:
		0:
			kit.add_cylinder("chrome", Vector3(hw * 0.42, y, zT - 0.02), pipe_r, pipe_r,
				0.12, Color.WHITE, 10, Vector3(0.0, 0.0, -1.0))
		1:
			for side in [-1.0, 1.0]:
				kit.add_cylinder("chrome", Vector3(side * hw * 0.52, y, zT - 0.02), pipe_r,
					pipe_r, 0.12, Color.WHITE, 10, Vector3(0.0, 0.0, -1.0))
		2:
			for i in 4:
				var side: float = -1.0 if i < 2 else 1.0
				var off: float = 0.06 + 0.10 * float(i % 2)
				kit.add_cylinder("chrome",
					Vector3(side * (hw * 0.44 + off), y, zT - 0.02), pipe_r * 0.82,
					pipe_r * 0.82, 0.12, Color.WHITE, 10, Vector3(0.0, 0.0, -1.0))
		3:
			kit.add_cylinder("chrome", Vector3(-hw * 0.99, floor_y + 0.10, 0.2), pipe_r,
				pipe_r, 0.1, Color.WHITE, 10, Vector3(-1.0, 0.0, 0.0))


func _build_tray(kit: MeshKit) -> void:
	var hw: float = _dims()["HW"]
	var floor_y: float = _dims()["floor"]
	var bed_y: float = float(spec.get("sill_height", 0.55)) + 0.42
	var z0: float = 1.30
	var z1: float = float(_dims()["L"]) * 0.5 - 0.10
	kit.add_box("trim", Vector3(0.0, bed_y, (z0 + z1) * 0.5),
		Vector3(hw * 1.72, 0.05, z1 - z0), Color.WHITE)
	for side in [-1.0, 1.0]:
		kit.add_box("paint", Vector3(side * hw * 0.88, bed_y + 0.20, (z0 + z1) * 0.5),
			Vector3(0.07, 0.40, z1 - z0), Color.WHITE)
	kit.add_box("paint", Vector3(0.0, bed_y + 0.20, z0 + 0.03),
		Vector3(hw * 1.80, 0.42, 0.07), Color.WHITE)
	kit.add_box("paint", Vector3(0.0, bed_y + 0.19, z1 - 0.02),
		Vector3(hw * 1.78, 0.40, 0.06), Color.WHITE)
	# Sports bar.
	kit.add_beam("chrome", Vector3(-hw * 0.72, bed_y + 0.40, z0 + 0.12),
		Vector3(-hw * 0.72, bed_y + 0.78, z0 + 0.30), 0.05, Color.WHITE)
	kit.add_beam("chrome", Vector3(hw * 0.72, bed_y + 0.40, z0 + 0.12),
		Vector3(hw * 0.72, bed_y + 0.78, z0 + 0.30), 0.05, Color.WHITE)
	kit.add_beam("chrome", Vector3(-hw * 0.72, bed_y + 0.80, z0 + 0.31),
		Vector3(hw * 0.72, bed_y + 0.80, z0 + 0.31), 0.055, Color.WHITE)


# ------------------------------------------------------------------- side view

func _build_sides() -> void:
	var d := _dims()
	var hw: float = d["HW"]
	var belt: float = d["belt"]
	var floor_y: float = d["floor"]
	var rb: float = d["r"]
	var wb: float = d["WB"]
	var zT: float = float(d["L"]) * 0.5
	var front_z: float = -wb * 0.5
	var rear_z: float = wb * 0.5
	var zN: float = -float(d["L"]) * 0.5
	var arch: float = float(spec.get("wheel_arch", 0.45))

	var kit := MeshKit.new()
	kit.uv_scale = 0.5

	# Wheel arch trims: continuous bands hugging each arch line, with a black
	# shadow ring inside them so the tyre sits in an opening instead of being
	# sliced off by a flat flank.
	for wheel_z in [front_z, rear_z]:
		for side in [-1.0, 1.0]:
			_arch_band(kit, "trim", side * (hw + 0.004), rb, wheel_z,
				arch * 0.88, arch * 1.03, -0.12, PI + 0.12, Color.WHITE)
			_arch_band(kit, "under", side * (hw + 0.0055), rb, wheel_z,
				arch * 0.76, arch * 0.885, -0.08, PI + 0.08, Color.WHITE)

	# Door shut lines.
	var cabin_start: float = float(spec.get("cabin_start", -0.4))
	var z_door_a: float = cabin_start + 0.10
	var z_door_b: float = cabin_start + 0.95
	for side in [-1.0, 1.0]:
		var x: float = side * (hw + 0.004)
		kit.add_box("trim", Vector3(x, floor_y + (belt - floor_y) * 0.48, z_door_a),
			Vector3(0.012, belt - floor_y - 0.02, 0.016), Color.WHITE)
		kit.add_box("trim", Vector3(x, floor_y + (belt - floor_y) * 0.48, z_door_b),
			Vector3(0.012, belt - floor_y - 0.02, 0.016), Color.WHITE)
		# Door handle.
		kit.add_box("chrome", Vector3(x, belt - 0.17, z_door_b - 0.18),
			Vector3(0.028, 0.045, 0.16), Color.WHITE)
		# Side indicator behind the front arch.
		kit.add_box("amber_l" if side < 0.0 else "amber_r",
			Vector3(x, belt * 0.78, front_z + arch * 0.75 + 0.30),
			Vector3(0.02, 0.05, 0.13), Color.WHITE)
		# Fuel flap.
		kit.add_box("trim", Vector3(side * (hw * 0.93), belt * 0.70, rear_z - arch - 0.16),
			Vector3(0.014, 0.13, 0.12), Color.WHITE)
		# Badge on the front guard.
		kit.add_box("chrome", Vector3(side * (hw * 0.93), belt * 0.80, front_z - arch * 0.85),
			Vector3(0.016, 0.045, 0.11), Color.WHITE)

	# Mirrors.
	var mirror_z: float = float(spec.get("cabin_start", -0.4)) + 0.06
	for side in [-1.0, 1.0]:
		kit.add_beam("trim", Vector3(side * hw * 0.82, belt + 0.04, mirror_z),
			Vector3(side * (hw + 0.13), belt + 0.05, mirror_z - 0.02), 0.035, Color.WHITE)
		kit.add_box("paint", Vector3(side * (hw + 0.18), belt + 0.06, mirror_z - 0.02),
			Vector3(0.12, 0.09, 0.19), Color.WHITE)
		kit.add_box("glass", Vector3(side * (hw + 0.185), belt + 0.06, mirror_z - 0.12),
			Vector3(0.10, 0.075, 0.012), Color.WHITE)

	# Flank shoulder crease: a 10 mm proud line that catches the low sun.
	for side in [-1.0, 1.0]:
		kit.add_box("paint", Vector3(side * (hw + 0.006), belt - 0.14, 0.0),
			Vector3(0.014, 0.045, absf(zT - zN) * 0.62), Color.WHITE)

	# Rocker panels.
	for side in [-1.0, 1.0]:
		kit.add_box("trim", Vector3(side * hw * 0.985, floor_y + 0.03,
			(front_z + rear_z) * 0.5), Vector3(0.05, 0.10, wb + 0.5), Color.WHITE)

	# Roof rails for the SUV, shark fin for everyone else.
	if _style() == "suv":
		for side in [-1.0, 1.0]:
			kit.add_box("trim", Vector3(side * hw * 0.62, float(d["roof"]) + 0.035, 0.35),
				Vector3(0.05, 0.05, absf(float(spec.get("cabin_end", 1.2))
				- float(spec.get("cabin_start", -0.6))) * 0.82), Color.WHITE)
	else:
		var fin_z: float = _cabin_z1 - 0.16
		var fin_y: float = _cabin_top_at(fin_z)
		kit.add_beam("trim", Vector3(0.0, fin_y - 0.005, fin_z),
			Vector3(0.0, fin_y + 0.075, fin_z - 0.16), 0.055, Color.WHITE, 0.10)

	_tri_total += kit.triangle_count()
	kit.commit(_body_root, _mats, true, "Sides")


func _arch_band(kit: MeshKit, key: String, x: float, y_c: float, z_c: float,
		r_in: float, r_out: float, a0: float, a1: float, color: Color) -> void:
	var steps := 14
	var interior := Vector3(0.0, y_c, z_c)
	for i in steps:
		var t0: float = lerpf(a0, a1, float(i) / float(steps))
		var t1: float = lerpf(a0, a1, float(i + 1) / float(steps))
		var p0 := Vector3(x, y_c + sin(t0) * r_in, z_c + cos(t0) * r_in)
		var p1 := Vector3(x, y_c + sin(t1) * r_in, z_c + cos(t1) * r_in)
		var q0 := Vector3(x, y_c + sin(t0) * r_out, z_c + cos(t0) * r_out)
		var q1 := Vector3(x, y_c + sin(t1) * r_out, z_c + cos(t1) * r_out)
		kit.add_quad_out(key, p0, p1, q1, q0, color, interior)


# ------------------------------------------------------------------ aero parts

func _build_aero() -> void:
	var d := _dims()
	var hw: float = d["HW"]
	var floor_y: float = d["floor"]
	var zN: float = -float(d["L"]) * 0.5
	var zT: float = float(d["L"]) * 0.5
	var wb: float = d["WB"]
	var belt: float = d["belt"]

	var kit := MeshKit.new()
	kit.uv_scale = 0.5

	# Front splitter.
	match tuning.front_splitter:
		1:
			kit.add_box("trim", Vector3(0.0, floor_y - 0.015, zN + 0.10),
				Vector3(hw * 1.82, 0.035, 0.30), Color.WHITE)
		2:
			kit.add_box("carbon", Vector3(0.0, floor_y - 0.02, zN + 0.05),
				Vector3(hw * 1.95, 0.05, 0.42), Color.WHITE)
			for side in [-1.0, 1.0]:
				kit.add_box("carbon", Vector3(side * hw * 0.98, floor_y + 0.03, zN + 0.16),
					Vector3(0.03, 0.10, 0.26), Color.WHITE)
		_:
			pass

	# Side skirts.
	match tuning.side_skirts:
		1:
			for side in [-1.0, 1.0]:
				kit.add_box("trim", Vector3(side * hw * 0.99, floor_y - 0.01,
					(-wb * 0.5 + wb * 0.5) * 0.5), Vector3(0.06, 0.06, wb + 0.30), Color.WHITE)
		2:
			for side in [-1.0, 1.0]:
				kit.add_box("carbon", Vector3(side * hw * 1.0, floor_y - 0.02,
					0.0), Vector3(0.05, 0.09, wb + 0.34), Color.WHITE)
		_:
			pass

	# Hood styles.
	var hood_z0: float = zN + 0.55
	var hood_z1: float = float(spec.get("cabin_start", -0.4)) - 0.02
	if tuning.hood_style == 1:
		var bulge := MeshKit.new()
		var bulge_secs: Array = []
		for i in 4:
			var t := float(i) / 3.0
			var z: float = lerpf(hood_z0, hood_z1, t)
			var w: float = (0.34 + 0.06 * sin(t * PI)) * hw
			bulge_secs.append(_section(z, w, belt - 0.01, belt + 0.045 + 0.03 * sin(t * PI),
				0.35, 0.0, 0.005, 10))
		_loft(bulge, "paint", bulge_secs, Color.WHITE, true, true)
		_tri_total += bulge.triangle_count()
		bulge.commit(_body_root, _mats, true, "Hood")
	elif tuning.hood_style == 2:
		kit.add_box("carbon", Vector3(0.0, belt + 0.005, (hood_z0 + hood_z1) * 0.5),
			Vector3(hw * 1.12, 0.02, absf(hood_z1 - hood_z0) * 0.9), Color.WHITE)
		for i in 5:
			kit.add_box("carbon", Vector3(0.0, belt + 0.03,
				lerpf(hood_z0 + 0.1, hood_z1 - 0.1, float(i) / 4.0)),
				Vector3(hw * 1.0, 0.03, 0.035), Color.WHITE)

	# Rear wings.
	match tuning.rear_wing:
		1:
			kit.add_box("paint", Vector3(0.0, belt + 0.012, zT - 0.20),
				Vector3(hw * 1.78, 0.03, 0.24), Color.WHITE)
		2:
			kit.add_box("carbon", Vector3(0.0, belt + 0.16, zT - 0.30),
				Vector3(hw * 1.72, 0.035, 0.30), Color.WHITE)
			for side in [-1.0, 1.0]:
				kit.add_box("carbon", Vector3(side * hw * 0.62, belt + 0.08, zT - 0.30),
					Vector3(0.035, 0.17, 0.34), Color.WHITE)
		3:
			for side in [-1.0, 1.0]:
				kit.add_beam("carbon", Vector3(side * hw * 0.56, belt - 0.02, zT - 0.44),
					Vector3(side * hw * 0.56, belt + 0.30, zT - 0.34), 0.035, Color.WHITE)
			kit.add_box("carbon", Vector3(0.0, belt + 0.32, zT - 0.26),
				Vector3(hw * 1.86, 0.03, 0.42), Color.WHITE)
			for side in [-1.0, 1.0]:
				kit.add_box("carbon", Vector3(side * hw * 0.94, belt + 0.30, zT - 0.26),
					Vector3(0.035, 0.16, 0.48), Color.WHITE)
		_:
			pass

	# Widebody arches.
	if tuning.widebody:
		for wheel_z in [-wb * 0.5, wb * 0.5]:
			for side in [-1.0, 1.0]:
				var wx: float = side * (hw + 0.03)
				var wr: float = float(spec.get("wheel_arch", 0.45))
				_arch_band(kit, "paint", wx, float(d["r"]), wheel_z,
					wr * 1.03, wr * 1.26, -0.10, PI + 0.10, Color.WHITE)
				kit.add_box("paint", Vector3(side * (hw + 0.015), float(d["r"]) - 0.10,
					wheel_z), Vector3(0.06, 0.16, wr * 1.8), Color.WHITE)

	_tri_total += kit.triangle_count()
	kit.commit(_body_root, _mats, true, "Aero")


# ------------------------------------------------------------------- interior

func _build_interior() -> void:
	var d := _dims()
	var hw: float = d["HW"]
	var belt: float = d["belt"]
	var cab0: float = float(spec.get("cabin_start", -0.4))
	var cab1: float = float(spec.get("cabin_end", 1.1))
	var kit := MeshKit.new()
	kit.uv_scale = 0.5

	# Dash and centre console.
	kit.add_box("interior", Vector3(0.0, belt - 0.13, cab0 + 0.16),
		Vector3(hw * 1.5, 0.20, 0.26), Color.WHITE)
	kit.add_box("interior", Vector3(0.0, belt - 0.30, cab0 + 0.55),
		Vector3(0.26, 0.22, 0.85), Color.WHITE)
	# Instrument binnacle + screen.
	kit.add_box("trim", Vector3(0.36, belt - 0.06, cab0 + 0.16),
		Vector3(0.34, 0.11, 0.12), Color.WHITE)

	# Steering wheel (RHD): a torus made from small boxes.
	var wheel_center := Vector3(0.36, belt - 0.10, cab0 + 0.36)
	for i in 20:
		var a := TAU * float(i) / 20.0
		var p := wheel_center + Vector3(cos(a) * 0.17, sin(a) * 0.17, 0.0)
		kit.add_box_basis("interior", p, Vector3(0.045, 0.045, 0.035), Color.WHITE,
			Basis(Vector3(0.0, 0.0, 1.0), a))
	kit.add_box("interior", wheel_center, Vector3(0.14, 0.03, 0.02), Color.WHITE)

	# Seats.
	for z in [cab0 + 0.62, cab0 + 1.30]:
		if z > cab1:
			continue
		for side in [-1.0, 1.0]:
			var x: float = side * hw * 0.36
			kit.add_box("interior", Vector3(x, belt - 0.42, z),
				Vector3(0.44, 0.16, 0.50), Color.WHITE)
			kit.add_box("interior", Vector3(x, belt - 0.20, z + 0.22),
				Vector3(0.42, 0.48, 0.14), Color.WHITE)
	kit.add_box("interior", Vector3(0.0, belt - 0.22, cab0 + 0.95),
		Vector3(0.22, 0.30, 0.28), Color.WHITE)

	_tri_total += kit.triangle_count()
	kit.commit(_body_root, _mats, true, "Interior")


# ---------------------------------------------------------------------- wheels

func _wheel_sig() -> String:
	return "%d|%.1f|%.0f|%.2f|%s" % [tuning.wheel_style, tuning.rim_diameter_in,
		tuning.tire_width_mm, tuning.camber_deg, str(tuning.widebody)]


func _build_wheels() -> void:
	_wheel_nodes.clear()
	_spin_nodes.clear()
	var d := _dims()
	var wb: float = d["WB"]
	var r: float = d["r"]
	var track_f: float = float(spec.get("track_front", 1.55))
	var track_r: float = float(spec.get("track_rear", 1.52))
	var push: float = 0.035 if tuning.widebody else 0.0
	var positions: Array[Vector3] = [
		Vector3(-track_f * 0.5 - push, r, -wb * 0.5),
		Vector3(track_f * 0.5 + push, r, -wb * 0.5),
		Vector3(-track_r * 0.5 - push, r, wb * 0.5),
		Vector3(track_r * 0.5 + push, r, wb * 0.5),
	]
	var names := ["WheelFL", "WheelFR", "WheelRL", "WheelRR"]
	_camber = deg_to_rad(tuning.camber_deg)
	for i in 4:
		var wnode := Node3D.new()
		wnode.name = names[i]
		wnode.position = positions[i]
		wnode.rotation = Vector3(0.0, 0.0, _camber)
		add_child(wnode)
		var spin := Node3D.new()
		spin.name = "Spin"
		wnode.add_child(spin)
		_wheel_nodes.append(wnode)
		_spin_nodes.append(spin)
		_build_wheel_geometry(spin, i)
	set_steer(_steer_angle)
	set_wheel_spin(_spin)


func _rebuild_wheels() -> void:
	_camber = deg_to_rad(tuning.camber_deg)
	for i in _wheel_nodes.size():
		var wnode: Node3D = _wheel_nodes[i]
		wnode.rotation = Vector3(0.0, 0.0, _camber)
		var spin: Node3D = _spin_nodes[i]
		for child in spin.get_children():
			spin.remove_child(child)
			child.free()
		_build_wheel_geometry(spin, i)


func _build_wheel_geometry(parent: Node3D, index: int) -> void:
	var r: float = float(spec.get("wheel_radius", 0.34))
	var rim_r: float = clampf(tuning.rim_diameter_in * 0.0254 * 0.5, r * 0.45, r - 0.028)
	var tw: float = clampf(tuning.tire_width_mm / 1000.0, 0.17, 0.34)
	var half := tw * 0.5
	var kit := MeshKit.new()
	kit.uv_scale = 0.5

	# Tyre: revolved cross-section around the X axis.
	var profile: Array[Vector2] = [
		Vector2(-half * 0.99, rim_r + 0.006),
		Vector2(-half * 0.99, r * 0.80),
		Vector2(-half * 1.05, r * 0.93),
		Vector2(-half * 0.86, r * 0.995),
		Vector2(half * 0.86, r * 0.995),
		Vector2(half * 1.05, r * 0.93),
		Vector2(half * 0.99, r * 0.80),
		Vector2(half * 0.99, rim_r + 0.006),
	]
	var segs := 24
	var centre := Vector3.ZERO
	for s in segs:
		var a0 := TAU * float(s) / float(segs)
		var a1 := TAU * float(s + 1) / float(segs)
		for p in range(profile.size() - 1):
			var q0 := profile[p]
			var q1 := profile[p + 1]
			var p00 := Vector3(q0.x, q0.y * cos(a0), q0.y * sin(a0))
			var p01 := Vector3(q0.x, q0.y * cos(a1), q0.y * sin(a1))
			var p10 := Vector3(q1.x, q1.y * cos(a0), q1.y * sin(a0))
			var p11 := Vector3(q1.x, q1.y * cos(a1), q1.y * sin(a1))
			kit.add_tri_out("tyre", p00, p01, p11, Color.WHITE, centre)
			kit.add_tri_out("tyre", p00, p11, p10, Color.WHITE, centre)

	# Tread blocks.
	for i in 20:
		var a := TAU * float(i) / 20.0
		var pos := Vector3(0.0, cos(a) * (r + 0.004), sin(a) * (r + 0.004))
		var tang := Vector3(0.0, -sin(a), cos(a))
		var basis := Basis(tang, Vector3(0.0, cos(a), sin(a)), Vector3(1.0, 0.0, 0.0))
		kit.add_box_basis("tyre", pos, Vector3(tw * 0.52, 0.012, r * 0.11), Color.WHITE, basis)

	# Rim barrel + lip.
	kit.add_cylinder("rim", Vector3(-half * 0.8, 0.0, 0.0), rim_r * 0.96, rim_r * 0.96,
		half * 1.6, Color.WHITE, 20, Vector3(1.0, 0.0, 0.0), false)
	var lip_w: float = 0.045
	if tuning.wheel_style == 3:
		lip_w = 0.10
	_ring_x(kit, "rim", half * 0.86, rim_r * 0.90, rim_r, lip_w * 0.10, Color.WHITE, segs)
	_ring_x(kit, "rim", half * 0.86 - lip_w, rim_r * 0.90, rim_r, 0.10, Color.WHITE, segs)

	# Spoke styles.
	var spoke_count := 5
	var spoke_width := 0.045
	var spoke_depth := 0.035
	var dish_x: float = half * 0.70
	match tuning.wheel_style:
		0:
			spoke_count = 5
			spoke_width = 0.05
		1:
			spoke_count = 10
			spoke_width = 0.024
		2:
			spoke_count = 10
			spoke_width = 0.032
			dish_x = half * 0.64
		3:
			spoke_count = 5
			spoke_width = 0.058
			spoke_depth = 0.05
			dish_x = half * 0.34
		4:
			spoke_count = 12
			spoke_width = 0.020
		5:
			spoke_count = 6
			spoke_width = 0.075
			spoke_depth = 0.06

	for i in spoke_count:
		var a := TAU * float(i) / float(spoke_count)
		if tuning.wheel_style == 2:
			# Twin spokes: pair each "spoke" with a close partner.
			for k in 2:
				var aa := a + (float(k) - 0.5) * 0.10
				_add_spoke(kit, aa, rim_r, dish_x, spoke_width * 0.55, spoke_depth)
		elif tuning.wheel_style == 4:
			for k in 2:
				var aa := a + (float(k) - 0.5) * 0.075
				_add_spoke(kit, aa, rim_r, dish_x, spoke_width, spoke_depth)
		else:
			_add_spoke(kit, a, rim_r, dish_x, spoke_width, spoke_depth)

	# Hub, centre cap, lug nuts.
	kit.add_cylinder("rim", Vector3(dish_x - 0.01, 0.0, 0.0), rim_r * 0.30, rim_r * 0.28,
		0.05, Color.WHITE, 14, Vector3(1.0, 0.0, 0.0))
	for i in 5:
		var a := TAU * float(i) / 5.0 + 0.2
		var pos := Vector3(dish_x + 0.03, cos(a) * rim_r * 0.20, sin(a) * rim_r * 0.20)
		kit.add_cylinder("chrome", pos, 0.012, 0.012, 0.03, Color.WHITE, 6,
			Vector3(1.0, 0.0, 0.0))

	# Brake disc and painted caliper.
	_ring_x(kit, "disc", -half * 0.10, rim_r * 0.30, rim_r * 0.82, 0.012, Color.WHITE, 18)
	var cal_angle := deg_to_rad(-125.0) if index % 2 == 0 else deg_to_rad(-55.0)
	var cal_pos := Vector3(-half * 0.16,
		cos(cal_angle) * rim_r * 0.62, sin(cal_angle) * rim_r * 0.62)
	var tang := Vector3(0.0, -sin(cal_angle), cos(cal_angle))
	var rad := Vector3(0.0, cos(cal_angle), sin(cal_angle))
	kit.add_box_basis("caliper", cal_pos,
		Vector3(0.055, rim_r * 0.34, rim_r * 0.30), Color.WHITE,
		Basis(tang, rad, Vector3(1.0, 0.0, 0.0)))

	# Beadlock ring for the off-road wheel.
	if tuning.wheel_style == 5:
		for i in 16:
			var a := TAU * float(i) / 16.0
			var pos := Vector3(half * 0.80, cos(a) * rim_r * 0.97, sin(a) * rim_r * 0.97)
			kit.add_box("chrome", pos, Vector3(0.03, 0.03, 0.03), Color.WHITE)

	_tri_total += kit.triangle_count()
	kit.commit(parent, _mats, true, "Wheel")


func _add_spoke(kit: MeshKit, angle: float, rim_r: float, x: float, width: float,
		depth: float) -> void:
	var inner := rim_r * 0.26
	var outer := rim_r * 0.94
	var mid_r := (inner + outer) * 0.5
	var pos := Vector3(x, cos(angle) * mid_r, sin(angle) * mid_r)
	var rad := Vector3(0.0, cos(angle), sin(angle))
	var tang := Vector3(0.0, -sin(angle), cos(angle))
	var basis := Basis(Vector3(1.0, 0.0, 0.0), rad, tang)
	kit.add_box_basis("rim", pos, Vector3(depth, outer - inner, width), Color.WHITE, basis)


func _ring_x(kit: MeshKit, key: String, x: float, r_in: float, r_out: float,
		thickness: float, color: Color, sides: int = 20) -> void:
	var x0 := x - thickness * 0.5
	var x1 := x + thickness * 0.5
	for i in sides:
		var a0 := TAU * float(i) / float(sides)
		var a1 := TAU * float(i + 1) / float(sides)
		var c0 := Vector3(0.0, cos(a0), sin(a0))
		var c1 := Vector3(0.0, cos(a1), sin(a1))
		# outer rim wall
		var o0 := Vector3(x0, c0.y * r_out, c0.z * r_out)
		var o1 := Vector3(x0, c1.y * r_out, c1.z * r_out)
		var o2 := Vector3(x1, c1.y * r_out, c1.z * r_out)
		var o3 := Vector3(x1, c0.y * r_out, c0.z * r_out)
		kit.add_quad_out(key, o0, o1, o2, o3, color,
			Vector3(0.0, 0.0, 0.0))
		# faces
		var i0 := Vector3(x1, c0.y * r_in, c0.z * r_in)
		var i1 := Vector3(x1, c1.y * r_in, c1.z * r_in)
		kit.add_tri_out(key, Vector3(x1, 0.0, 0.0), i0, i1, color,
			Vector3(x1 - 1.0, 0.0, 0.0))
		var j0 := Vector3(x0, c0.y * r_in, c0.z * r_in)
		var j1 := Vector3(x0, c1.y * r_in, c1.z * r_in)
		kit.add_tri_out(key, Vector3(x0, 0.0, 0.0), j1, j0, color,
			Vector3(x0 + 1.0, 0.0, 0.0))


# ---------------------------------------------------------------------- plates

func _build_plates() -> void:
	var text: String = tuning.plate_text.strip_edges()
	if text.is_empty():
		return
	var d := _dims()
	var zT: float = float(d["L"]) * 0.5
	var floor_y: float = d["floor"]
	var label := Label3D.new()
	label.name = "PlateRear"
	label.text = text
	label.font_size = 48
	label.pixel_size = 0.0022
	label.modulate = Color(0.05, 0.06, 0.09)
	label.outline_size = 0
	label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	label.double_sided = false
	label.no_depth_test = false
	label.position = Vector3(0.0, floor_y + 0.22, zT - 0.152)
	label.rotation = Vector3.ZERO
	_body_root.add_child(label)


# ---------------------------------------------------------------------- lights

func _apply_lights() -> void:
	var tail: StandardMaterial3D = _mats.get("tail")
	if tail != null:
		tail.emission_energy_multiplier = 0.9 + _brake * 3.4
	var head: StandardMaterial3D = _mats.get("head")
	if head != null:
		head.emission_energy_multiplier = 2.8 if _headlights else 0.7
	var rev: StandardMaterial3D = _mats.get("reverse")
	if rev != null:
		rev.emission_energy_multiplier = 2.6 if _reverse else 0.0
	_apply_indicator()


func _apply_indicator() -> void:
	var on: bool = _indicator != 0 and _blink_on
	var left: StandardMaterial3D = _mats.get("amber_l")
	var right: StandardMaterial3D = _mats.get("amber_r")
	if left != null:
		left.emission_energy_multiplier = 2.6 if (on and _indicator < 0) else 0.0
	if right != null:
		right.emission_energy_multiplier = 2.6 if (on and _indicator > 0) else 0.0
