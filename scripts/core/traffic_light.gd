class_name TrafficLight
extends RigidBody3D
## A Melbourne signal assembly: dark pole, black baffled head, backing board,
## pedestrian signal, push-button plate and a mast arm with a second head.
##
## It is a frozen RigidBody3D (layer 1 + 3) so the car physically collides with
## it. A fast hit from a body in group `player_vehicle` knocks it over: it
## unfreezes, topples with real mass, throws dust, and keeps its signal logic
## running from the battery box as a flashing-amber "damaged" signal.

const STATE_RED := 0
const STATE_AMBER := 1
const STATE_GREEN := 2
const STATE_FLASH_AMBER := 3

const LAYER_WORLD := 1
const LAYER_SIGNAL := 4

static var _mats: Dictionary = {}
static var _lens_mesh: CylinderMesh = null
static var _lens_cache: Dictionary = {}

var junction_id: int = 0
var axis: int = 0
var is_down: bool = false
var state: int = STATE_RED

var _red: Array[MeshInstance3D] = []
var _amber: Array[MeshInstance3D] = []
var _green: Array[MeshInstance3D] = []
var _ped: MeshInstance3D = null
var _flash_timer: float = 0.0
var _flash_on: bool = false
var _knocked: bool = false
var _dust: CPUParticles3D = null
var _flash_light: OmniLight3D = null
var _area: Area3D = null


static func _ensure_assets() -> void:
	if not _mats.is_empty():
		return
	var base := MeshKit.build_materials()
	_mats["pole"] = base["darkmetal"]
	_mats["metal"] = base["metal"]
	_mats["board"] = _flat(Color(0.09, 0.1, 0.11), 0.7)
	_mats["head"] = _flat(Color(0.05, 0.055, 0.06), 0.55)
	_mats["hood"] = _flat(Color(0.07, 0.075, 0.08), 0.6)
	_mats["sign"] = _flat(Color(0.92, 0.92, 0.9), 0.6)
	_mats["button"] = _flat(Color(0.35, 0.36, 0.38), 0.8)
	_lens_mesh = CylinderMesh.new()
	_lens_mesh.top_radius = 0.105
	_lens_mesh.bottom_radius = 0.105
	_lens_mesh.height = 0.05
	_lens_mesh.radial_segments = 12


static func _flat(colour: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.roughness = rough
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func _lens_mat(colour: Color, strength: float) -> StandardMaterial3D:
	# Cached: lens state flips every few seconds on 28 signals, so allocating a
	# material per flip would churn the heap for no reason.
	var key: String = "%s_%.2f" % [colour.to_html(false), strength]
	var cached: StandardMaterial3D = _lens_cache.get(key)
	if cached != null:
		return cached
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.emission_enabled = true
	m.emission = colour
	m.emission_energy_multiplier = strength
	m.roughness = 0.35
	_lens_cache[key] = m
	return m


func setup_assembly(p_junction: int, p_axis: int, mast_side: float = 1.0) -> void:
	junction_id = p_junction
	axis = p_axis
	_ensure_assets()

	name = "TrafficLight_%d_%d" % [junction_id, axis]
	mass = 48.0
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, 2.2, 0)
	# A 5 m steel pole is hard to spin: without an explicit inertia a thin box
	# shape gives a near-zero moment and the knockdown launches into orbit.
	inertia = Vector3(95.0, 12.0, 95.0)
	linear_damp = 0.25
	angular_damp = 0.35
	collision_layer = LAYER_WORLD | LAYER_SIGNAL
	collision_mask = LAYER_WORLD
	freeze = true
	freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	add_to_group("traffic_light")

	_build_geometry(mast_side)

	var shape := BoxShape3D.new()
	shape.size = Vector3(0.5, 5.2, 0.5)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = Vector3(0, 2.6, 0)
	add_child(cs)

	_build_trigger()
	_build_dust()
	_apply_lenses()


func _build_geometry(mast_side: float) -> void:
	var kit := MeshKit.new()
	kit.uv_scale = 1.0
	var pole_dark := Color(0.15, 0.16, 0.17)
	var concrete := Color(0.6, 0.6, 0.58)

	# Base plate, gusset and bolts.
	kit.add_box("metal", Vector3(0, 0.06, 0), Vector3(0.46, 0.12, 0.46), concrete)
	for i in 4:
		var a: float = TAU * float(i) / 4.0 + PI * 0.25
		kit.add_cylinder("metal", Vector3(cos(a) * 0.16, 0.12, sin(a) * 0.16),
			0.028, 0.028, 0.05, Color(0.55, 0.56, 0.58), 6, Vector3.UP)
	kit.add_cylinder("pole", Vector3(0, 0.12, 0), 0.12, 0.085, 4.55, pole_dark, 10,
		Vector3.UP)
	kit.add_cylinder("pole", Vector3(0, 0.12, 0), 0.15, 0.13, 0.18, pole_dark, 10,
		Vector3.UP)

	# Mast arm over the roadway plus a brace.
	var arm_dir: Vector3 = Vector3(mast_side, 0, 0)
	kit.add_beam("pole", Vector3(0, 4.34, 0), arm_dir * 4.6 + Vector3(0, 4.34, 0), 0.11,
		pole_dark)
	kit.add_beam("pole", Vector3(0, 3.5, 0), arm_dir * 1.9 + Vector3(0, 4.28, 0), 0.06,
		pole_dark)

	# Main head on the pole.
	_add_head(kit, Transform3D(Basis.IDENTITY, Vector3(0, 3.62, 0.0)))
	# Second head hanging off the mast arm, facing the same approach.
	_add_head(kit, Transform3D(Basis.IDENTITY, Vector3(mast_side * 4.0, 3.55, 0.0)))

	# Pedestrian signal and push button.
	kit.add_box("head", Vector3(0, 2.28, 0.14), Vector3(0.3, 0.42, 0.24), Color(0.06, 0.065, 0.07))
	kit.add_box("board", Vector3(0, 2.46, 0.26), Vector3(0.26, 0.12, 0.02),
		Color(0.15, 0.16, 0.17))
	kit.add_box("button", Vector3(0, 1.12, 0.13), Vector3(0.2, 0.3, 0.08),
		Color(0.3, 0.31, 0.33))
	kit.add_box("sign", Vector3(0, 1.13, 0.175), Vector3(0.14, 0.1, 0.012),
		Color(0.92, 0.92, 0.88))
	kit.add_box("pole", Vector3(0, 1.26, 0.12), Vector3(0.1, 0.05, 0.12), pole_dark)

	# Battery box at the base (keeps the signal alive when knocked over).
	kit.add_box("metal", Vector3(0.24, 0.42, -0.18), Vector3(0.26, 0.42, 0.3),
		Color(0.42, 0.44, 0.46))
	kit.add_box("board", Vector3(0.24, 0.42, -0.02), Vector3(0.18, 0.12, 0.02),
		Color(0.85, 0.6, 0.12))

	var insts := kit.commit(self, _mats, true, "SignalBody")
	for mi in insts:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

	# Working lenses: separate nodes so the state can be switched cheaply.
	var head_positions: Array[Vector3] = [
		Vector3(0, 3.62, 0.215), Vector3(mast_side * 4.0, 3.55, 0.215),
	]
	for hp in head_positions:
		for i in 3:
			var lens := MeshInstance3D.new()
			lens.mesh = _lens_mesh
			lens.rotation_degrees = Vector3(90, 0, 0)
			lens.position = hp + Vector3(0, 0.31 - float(i) * 0.31, 0)
			lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(lens)
			match i:
				0:
					_red.append(lens)
				1:
					_amber.append(lens)
				_:
					_green.append(lens)

	_ped = MeshInstance3D.new()
	_ped.mesh = _lens_mesh
	_ped.rotation_degrees = Vector3(90, 0, 0)
	_ped.scale = Vector3(0.7, 0.7, 0.7)
	_ped.position = Vector3(0, 2.34, 0.27)
	_ped.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ped)

	var label := Label3D.new()
	label.text = "PRESS"
	label.font_size = 40
	label.pixel_size = 0.0022
	label.modulate = Color(0.15, 0.15, 0.15)
	label.position = Vector3(0, 1.2, 0.185)
	label.no_depth_test = false
	add_child(label)


func _add_head(kit: MeshKit, xf: Transform3D) -> void:
	var origin := xf.origin
	# Backing board with a white reflective border, then the black head.
	kit.add_box("board", origin + Vector3(0, 0.0, 0.02), Vector3(0.92, 1.12, 0.05),
		Color(0.12, 0.13, 0.14))
	kit.add_box("sign", origin + Vector3(0, 0.0, 0.055), Vector3(0.98, 1.18, 0.02),
		Color(0.93, 0.93, 0.9))
	kit.add_box("head", origin + Vector3(0, 0.0, 0.09), Vector3(0.44, 1.02, 0.14),
		Color(0.06, 0.065, 0.07))
	for i in 3:
		var y: float = 0.31 - float(i) * 0.31
		# Lens hood above each lamp.
		kit.add_box("hood", origin + Vector3(0, y + 0.12, 0.2), Vector3(0.36, 0.06, 0.14),
			Color(0.08, 0.085, 0.09))
		kit.add_box("hood", origin + Vector3(0, y, 0.16), Vector3(0.3, 0.26, 0.03),
			Color(0.03, 0.03, 0.035))


func _build_trigger() -> void:
	_area = Area3D.new()
	_area.name = "KnockTrigger"
	_area.collision_layer = 0
	_area.collision_mask = LAYER_WORLD
	_area.monitoring = true
	_area.monitorable = false
	var s := SphereShape3D.new()
	s.radius = 1.35
	var cs := CollisionShape3D.new()
	cs.shape = s
	cs.position = Vector3(0, 0.75, 0)
	_area.add_child(cs)
	add_child(_area)
	_area.body_entered.connect(_on_body_entered)

	_flash_light = OmniLight3D.new()
	_flash_light.light_color = Color(1.0, 0.55, 0.2)
	_flash_light.light_energy = 0.0
	_flash_light.omni_range = 7.0
	_flash_light.shadow_enabled = false
	_flash_light.position = Vector3(0, 3.4, 0.4)
	add_child(_flash_light)


func _build_dust() -> void:
	_dust = CPUParticles3D.new()
	_dust.name = "ImpactDust"
	_dust.amount = 26
	_dust.lifetime = 1.1
	_dust.one_shot = true
	_dust.emitting = false
	_dust.explosiveness = 0.9
	_dust.direction = Vector3.UP
	_dust.spread = 75.0
	_dust.gravity = Vector3(0, -5.5, 0)
	_dust.initial_velocity_min = 1.0
	_dust.initial_velocity_max = 3.4
	_dust.scale_amount_min = 0.12
	_dust.scale_amount_max = 0.34
	_dust.color = Color(0.72, 0.7, 0.65, 0.55)
	_dust.position = Vector3(0, 0.3, 0)
	add_child(_dust)


func _on_body_entered(body: Node3D) -> void:
	if _knocked or is_down:
		return
	if not body.is_in_group("player_vehicle"):
		return
	var vel := Vector3.ZERO
	if body is RigidBody3D:
		vel = (body as RigidBody3D).linear_velocity
	elif body.has_method("get_forward"):
		vel = body.call("get_forward") as Vector3
	var speed := vel.length()
	if speed < 3.0:
		return
	knock_over(vel.normalized(), clampf(speed * 26.0, 260.0, 480.0))


func knock_over(impulse_dir: Vector3, strength: float) -> void:
	if _knocked:
		return
	_knocked = true
	is_down = true
	freeze = false
	sleeping = false
	var dir := impulse_dir
	dir.y = 0.0
	if dir.length_squared() < 0.001:
		dir = Vector3.RIGHT
	dir = dir.normalized()
	# Hit high on the pole so it folds over like a real knockdown. The offset
	# impulse already generates the toppling torque around the custom inertia;
	# keep it modest so the pole folds to the footpath instead of launching.
	apply_impulse(dir * strength * 0.18, Vector3(0, 3.7, 0))
	angular_damp = 0.85
	if _dust != null:
		_dust.restart()
	if _flash_light != null:
		_flash_light.light_energy = 2.4
	state = STATE_FLASH_AMBER
	_apply_lenses()


func set_state(s: int) -> void:
	state = s
	_apply_lenses()


func _apply_lenses() -> void:
	if is_down:
		# Damaged: dark red/green, flashing amber.
		for lens in _red:
			lens.material_override = _lens_mat(Color(0.3, 0.05, 0.04), 0.0)
		for lens in _green:
			lens.material_override = _lens_mat(Color(0.05, 0.2, 0.08), 0.0)
		_set_amber(_flash_on)
		if _ped != null:
			_ped.material_override = _lens_mat(Color(0.35, 0.05, 0.04), 0.0)
		return

	var red_on: bool = state == STATE_RED
	var amber_on: bool = state == STATE_AMBER
	var green_on: bool = state == STATE_GREEN
	for lens in _red:
		lens.material_override = _lens_mat(Color(1.0, 0.09, 0.06), 3.2 if red_on else 0.03)
	for lens in _green:
		lens.material_override = _lens_mat(Color(0.1, 1.0, 0.42), 2.8 if green_on else 0.03)
	_set_amber(amber_on or state == STATE_FLASH_AMBER)
	if _ped != null:
		_ped.material_override = _lens_mat(Color(1.0, 0.12, 0.08), 2.2 if red_on else 0.02)


func _set_amber(on: bool) -> void:
	for lens in _amber:
		lens.material_override = _lens_mat(Color(1.0, 0.58, 0.06), 3.0 if on else 0.03)


func _process(delta: float) -> void:
	if not is_down:
		if state == STATE_FLASH_AMBER:
			_tick_flash(delta)
		return
	# Knocked over: keep flashing amber on battery power.
	_tick_flash(delta)
	if _flash_light != null and _flash_light.light_energy > 0.0:
		_flash_light.light_energy = maxf(0.0, _flash_light.light_energy - delta * 1.6)


func _tick_flash(delta: float) -> void:
	_flash_timer += delta
	if _flash_timer >= 0.55:
		_flash_timer = 0.0
		_flash_on = not _flash_on
		_set_amber(_flash_on)
		if _ped != null and is_down:
			_ped.material_override = _lens_mat(Color(1.0, 0.5, 0.05), 1.6 if _flash_on else 0.0)
