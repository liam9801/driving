class_name VehicleController
extends RigidBody3D
## Four-wheel raycast vehicle with spring/damper suspension, slip-angle tyres,
## a friction ellipse, automatic gearbox and visible wheels.
##
## Everything the body does (dive under brakes, squat on power, roll in a
## corner, step the tail out under handbrake) comes from forces applied at the
## four contact patches. Nothing is teleported.

signal speed_changed(kmh: float, gear: int, rpm: float)
signal gear_shifted(gear: int)
signal impact(strength: float)

const MODEL_SCRIPT_PATH := "res://scripts/cars/car_model_builder.gd"
const GRAVITY := 9.8
const REST_LENGTH := 0.26
const STATIC_SAG := 0.07
const WHEEL_COUNT := 4

var spec_id: String = "hatch_euro"
var spec: Dictionary = {}
var tuning: TuningConfig

var speed_kmh: float = 0.0
var gear: int = 1
var rpm: float = 900.0
var steer_input: float = 0.0
var throttle_input: float = 0.0
var brake_input: float = 0.0
var handbrake: bool = false
var headlights_on: bool = false
var indicator: int = 0
var wheel_contact: int = 0
var is_drifting: bool = false
var use_internal_input: bool = true

var camera_rig: VehicleCameraRig

var _model: Node3D
var _model_has_lights: bool = false
var _skid: SkidMarks
var _smoke: GPUParticles3D
var _headlight_l: SpotLight3D
var _headlight_r: SpotLight3D
var _fallback_brake_mat: StandardMaterial3D
var _fallback_reverse_mat: StandardMaterial3D

var _wheel_local: Array[Vector3] = []
var _wheel_radius: float = 0.34
var _spring_k: float = 50000.0
var _damper_k: float = 3500.0
var _brake_max: float = 16000.0
var _drag_area: float = 0.8
var _mu: float = 1.16
var _compression: PackedFloat32Array = PackedFloat32Array()
var _wheel_grounded: Array[bool] = []
var _wheel_skid: PackedFloat32Array = PackedFloat32Array()
var _spin_angle: float = 0.0
var _steer_visual: float = 0.0

var _gear_ratios: Array[float] = []
var _final_drive: float = 3.5
var _redline: float = 6800.0
var _idle: float = 800.0
var _shift_cooldown: float = 0.0
var _reverse_timer: float = 0.0
var _blink_timer: float = 0.0
var _blink_on: bool = false
var _impact_cooldown: float = 0.0
var _brake_glow: float = 0.0
var _initialised: bool = false


func _ready() -> void:
	_configure_body()

	if spec.is_empty():
		_setup_spec()
	if tuning == null:
		tuning = TuningConfig.new()
		tuning.car_id = spec_id

	_compression.resize(WHEEL_COUNT)
	_wheel_grounded.resize(WHEEL_COUNT)
	_wheel_skid.resize(WHEEL_COUNT)
	for i in WHEEL_COUNT:
		_compression[i] = 0.0
		_wheel_grounded[i] = false
		_wheel_skid[i] = 0.0

	_refresh_params()
	_build_collision()
	_create_model()
	_create_camera()
	_create_effects()
	_initialised = true


# ------------------------------------------------------------------ public API

func setup(id: String, start_transform: Transform3D) -> void:
	spec_id = id
	_setup_spec()
	_configure_body()
	if tuning == null:
		tuning = TuningConfig.new()
	tuning.car_id = id
	transform = start_transform
	if is_inside_tree():
		_refresh_params()
		_build_collision()
		_rebuild_model()
		_snap_above_ground()


func apply_tuning(t: TuningConfig) -> void:
	if t == null:
		return
	tuning = t
	tuning.car_id = spec_id
	_refresh_params()
	if is_inside_tree():
		_rebuild_model()


func set_controls(steer: float, throttle: float, brake: float, is_handbrake: bool = false) -> void:
	use_internal_input = false
	steer_input = clampf(steer, -1.0, 1.0)
	throttle_input = clampf(throttle, 0.0, 1.0)
	brake_input = clampf(brake, 0.0, 1.0)
	handbrake = is_handbrake


func respawn(pos: Vector3, yaw: float) -> void:
	var h: float = origin_height()
	var t := Transform3D(Basis(Vector3.UP, yaw), Vector3(pos.x, pos.y + h + 0.06, pos.z))
	global_transform = t
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	gear = 1
	rpm = _idle
	throttle_input = 0.0
	brake_input = 0.0
	steer_input = 0.0
	handbrake = false
	spin_reset()
	_steer_visual = 0.0
	if _skid != null:
		_skid.clear_marks()


func freeze_car(frozen: bool) -> void:
	freeze = frozen
	if frozen:
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
		throttle_input = 0.0
		brake_input = 0.0
		steer_input = 0.0
		speed_kmh = 0.0


func get_speed_kmh() -> float:
	return absf(speed_kmh)


func get_forward() -> Vector3:
	var f := -global_transform.basis.z
	if f.length_squared() < 0.0001:
		return Vector3.FORWARD
	return f.normalized()


func cycle_camera() -> int:
	if camera_rig == null:
		return 0
	return camera_rig.cycle()


func camera_mode_name() -> String:
	if camera_rig == null:
		return "Chase"
	return camera_rig.mode_name()


func toggle_headlights() -> void:
	headlights_on = not headlights_on
	if _headlight_l != null:
		_headlight_l.visible = headlights_on
	if _headlight_r != null:
		_headlight_r.visible = headlights_on


func set_indicator(dir: int) -> void:
	indicator = clampi(dir, -1, 1)
	_blink_timer = 0.0


func is_reversing() -> bool:
	return gear < 0


func origin_height() -> float:
	return _wheel_radius + (REST_LENGTH - STATIC_SAG)


func engine_power_kw() -> float:
	return float(spec.get("power_kw", 200.0)) * tuning.power_multiplier()


func gear_label() -> String:
	if gear < 0:
		return "R"
	if gear == 0:
		return "N"
	return str(gear)


func spin_reset() -> void:
	_spin_angle = 0.0
	for i in WHEEL_COUNT:
		_wheel_skid[i] = 0.0


# --------------------------------------------------------------- setup helpers

func _configure_body() -> void:
	# Idempotent, and safe to call before the node enters the tree so callers can
	# query layers/groups immediately after setup().
	add_to_group("player_vehicle")
	collision_layer = 2
	collision_mask = 1
	contact_monitor = true
	max_contacts_reported = 4
	continuous_cd = true
	can_sleep = false
	# REPLACE (not the default COMBINE) so the project-wide 0.1 damping does not
	# silently become 7 kN of drag at highway speed.
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 0.3
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, -0.12, 0.0)


func _setup_spec() -> void:
	spec = CarSpecs.get_spec(spec_id)
	mass = float(spec.get("mass_kg", 1500.0))
	var ratios: Array[float] = []
	for g in spec.get("gears", [3.5, 2.0, 1.4, 1.0]):
		ratios.append(float(g))
	_gear_ratios = ratios
	_final_drive = float(spec.get("final_drive", 3.5))
	_redline = float(spec.get("redline", 6800.0))
	_idle = float(spec.get("idle", 800.0))
	_compute_wheel_mounts()


func _compute_wheel_mounts() -> void:
	var wb: float = float(spec.get("wheelbase", 2.6))
	var tf: float = float(spec.get("track_front", 1.55))
	var tr: float = float(spec.get("track_rear", 1.52))
	if tuning != null and tuning.widebody:
		tf += 0.05
		tr += 0.05
	var fz := -wb * 0.5
	var rz := wb * 0.5
	_wheel_local = [
		Vector3(-tf * 0.5, 0.0, fz),
		Vector3(tf * 0.5, 0.0, fz),
		Vector3(-tr * 0.5, 0.0, rz),
		Vector3(tr * 0.5, 0.0, rz),
	]


func _refresh_params() -> void:
	if spec.is_empty():
		_setup_spec()
	if tuning == null:
		tuning = TuningConfig.new()
	_wheel_radius = clampf(tuning.wheel_radius_m(), 0.28, 0.46)
	_compute_wheel_mounts()

	var grav := float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	_spring_k = (mass * grav * 0.25) / STATIC_SAG * tuning.spring_multiplier()
	_damper_k = 2.0 * sqrt(_spring_k * mass * 0.25) * 0.42 * tuning.damping_multiplier()
	_brake_max = mass * 11.0

	var top_ms: float = maxf(float(spec.get("top_speed_kmh", 220.0)) / 3.6, 20.0)
	var power_w: float = float(spec.get("power_kw", 200.0)) * 1000.0 * tuning.power_multiplier()
	# Sized so the factory top speed is reachable in top gear (driveline losses
	# and rolling resistance included).
	_drag_area = clampf(1.75 * power_w / (1.2 * pow(top_ms, 3.0)), 0.3, 2.6)
	_mu = 1.16
	# Coilover drop lowers the centre of mass; the visible ride height is applied
	# by the car model, so the two never double up.
	center_of_mass = Vector3(0.0, -0.12 - tuning.ride_offset_m() * 0.6, 0.0)

	if _headlight_l != null:
		_headlight_l.position = Vector3(
			-float(spec.get("width", 1.8)) * 0.32,
			origin_height() + float(spec.get("hood_height", 1.0)) * 0.38,
			-float(spec.get("length", 4.3)) * 0.47)
	if _headlight_r != null:
		_headlight_r.position = Vector3(
			float(spec.get("width", 1.8)) * 0.32,
			origin_height() + float(spec.get("hood_height", 1.0)) * 0.38,
			-float(spec.get("length", 4.3)) * 0.47)


func _build_collision() -> void:
	var shape: CollisionShape3D = get_node_or_null("BodyShape") as CollisionShape3D
	if shape == null:
		shape = CollisionShape3D.new()
		shape.name = "BodyShape"
		add_child(shape)
	var box := BoxShape3D.new()
	var w: float = float(spec.get("width", 1.8)) * 0.88
	var h: float = float(spec.get("height", 1.45)) * 0.5
	var l: float = float(spec.get("length", 4.3)) * 0.9
	box.size = Vector3(w, h, l)
	shape.shape = box
	shape.position = Vector3(0.0, 0.02, 0.0)


func _create_camera() -> void:
	if camera_rig != null:
		return
	camera_rig = VehicleCameraRig.new()
	camera_rig.name = "CameraRig"
	camera_rig.target = self
	add_child(camera_rig)


func _create_model() -> void:
	if _model != null:
		return
	var script: Script = load(MODEL_SCRIPT_PATH) as Script
	if script != null and script.can_instantiate():
		var node: Variant = script.new()
		if node is Node3D:
			_model = node as Node3D
			_model.name = "CarModel"
			add_child(_model)
			if _model.has_method("build"):
				_model.call("build", spec, tuning)
			_model_has_lights = _model.has_method("update_lights")
	if _model == null:
		_create_fallback_body()
	_align_model_to_ground()


func _rebuild_model() -> void:
	if _model != null:
		_model.queue_free()
		_model = null
	_model_has_lights = false
	_create_model()


func _align_model_to_ground() -> void:
	if _model == null:
		return
	var bounds := _model_bounds()
	if bounds.size == Vector3.ZERO:
		return
	# A model authored from the road surface (min y ~ 0) is dropped so its
	# contact patches line up with the physics origin. One authored around the
	# chassis centre is already correct.
	if bounds.position.y > -0.06:
		_model.position.y = -origin_height()


func _model_bounds() -> AABB:
	var result := AABB()
	var first := true
	for child in _model.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null:
			continue
		var t := _relative_transform(mi, _model)
		var box := t * mi.get_aabb()
		if first:
			result = box
			first = false
		else:
			result = result.merge(box)
	return result


func _relative_transform(node: Node3D, root: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != root:
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


func _create_fallback_body() -> void:
	# Only used if the detailed car model script is unavailable.
	var body := MeshInstance3D.new()
	body.name = "FallbackBody"
	var box := BoxMesh.new()
	box.size = Vector3(float(spec.get("width", 1.8)), float(spec.get("height", 1.45)) * 0.42,
		float(spec.get("length", 4.3)))
	body.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tuning.paint_color
	mat.metallic = 0.5
	mat.roughness = 0.25
	body.material_override = mat
	body.position = Vector3(0.0, 0.05, 0.0)
	var holder := Node3D.new()
	holder.name = "CarModel"
	add_child(holder)
	holder.add_child(body)
	_model = holder


func _snap_above_ground() -> void:
	var space := get_world_3d()
	if space == null:
		return
	var from := global_position + Vector3.UP * 3.0
	var q := PhysicsRayQueryParameters3D.create(from, from - Vector3.UP * 12.0, 1, [get_rid()])
	var hit := space.direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		var hp: Vector3 = hit["position"]
		global_position = hp + Vector3.UP * (origin_height() + 0.05)


# ------------------------------------------------------------------- effects

func _create_effects() -> void:
	_skid = SkidMarks.new()
	_skid.name = "SkidMarks"
	add_child(_skid)

	_smoke = GPUParticles3D.new()
	_smoke.name = "TyreSmoke"
	_smoke.amount = 28
	_smoke.lifetime = 1.5
	_smoke.emitting = false
	_smoke.local_coords = false
	_smoke.visibility_aabb = AABB(Vector3(-8, -2, -8), Vector3(16, 8, 16))
	_smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var process := ParticleProcessMaterial.new()
	process.direction = Vector3(0.0, 1.0, 0.0)
	process.spread = 28.0
	process.initial_velocity_min = 0.7
	process.initial_velocity_max = 2.6
	process.gravity = Vector3(0.0, 1.1, 0.0)
	process.scale_min = 0.6
	process.scale_max = 1.9
	process.color = Color(0.88, 0.88, 0.9, 0.34)
	process.damping_min = 0.4
	process.damping_max = 1.1
	_smoke.process_material = process

	var quad := QuadMesh.new()
	quad.size = Vector2(1.1, 1.1)
	var smoke_mat := StandardMaterial3D.new()
	smoke_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smoke_mat.vertex_color_use_as_albedo = true
	smoke_mat.albedo_color = Color(0.9, 0.9, 0.92, 0.3)
	smoke_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	smoke_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	smoke_mat.disable_receive_shadows = true
	quad.material = smoke_mat
	_smoke.draw_pass_1 = quad
	_smoke.position = Vector3(0.0, 0.28, float(spec.get("wheelbase", 2.6)) * 0.5)
	add_child(_smoke)

	_create_headlights()


func _create_headlights() -> void:
	var width: float = float(spec.get("width", 1.8))
	var hood: float = float(spec.get("hood_height", 1.0))
	var length: float = float(spec.get("length", 4.3))
	var pos := Vector3(width * 0.32, origin_height() + hood * 0.38, -length * 0.47)

	_headlight_l = SpotLight3D.new()
	_headlight_l.name = "HeadlightL"
	_headlight_l.position = Vector3(-pos.x, pos.y, pos.z)
	_headlight_l.spot_range = 46.0
	_headlight_l.spot_angle = 36.0
	_headlight_l.spot_attenuation = 0.9
	_headlight_l.light_energy = 5.0
	_headlight_l.light_color = Color(1.0, 0.95, 0.86)
	_headlight_l.shadow_enabled = false
	_headlight_l.visible = headlights_on
	add_child(_headlight_l)

	_headlight_r = SpotLight3D.new()
	_headlight_r.name = "HeadlightR"
	_headlight_r.position = pos
	_headlight_r.spot_range = 46.0
	_headlight_r.spot_angle = 36.0
	_headlight_r.spot_attenuation = 0.9
	_headlight_r.light_energy = 5.0
	_headlight_r.light_color = Color(1.0, 0.95, 0.86)
	_headlight_r.shadow_enabled = false
	_headlight_r.visible = headlights_on
	add_child(_headlight_r)

	# Fallback lamp meshes so brake/reverse lights read even without the model's
	# own light meshes.
	var rear_z: float = length * 0.475
	_fallback_brake_mat = StandardMaterial3D.new()
	_fallback_brake_mat.albedo_color = Color(0.35, 0.03, 0.03)
	_fallback_brake_mat.emission_enabled = true
	_fallback_brake_mat.emission = Color(1.0, 0.1, 0.06)
	_fallback_brake_mat.emission_energy_multiplier = 0.15
	_fallback_reverse_mat = StandardMaterial3D.new()
	_fallback_reverse_mat.albedo_color = Color(0.75, 0.75, 0.72)
	_fallback_reverse_mat.emission_enabled = true
	_fallback_reverse_mat.emission = Color(1.0, 1.0, 0.95)
	_fallback_reverse_mat.emission_energy_multiplier = 0.2
	for side in [-1.0, 1.0]:
		var lamp := MeshInstance3D.new()
		lamp.name = "BrakeLamp%s" % ("L" if side < 0.0 else "R")
		var box := BoxMesh.new()
		box.size = Vector3(0.3, 0.09, 0.04)
		lamp.mesh = box
		lamp.material_override = _fallback_brake_mat
		lamp.position = Vector3(side * width * 0.33, origin_height() + float(spec.get("sill_height", 0.4)) * 0.85, rear_z)
		lamp.visible = _model == null
		add_child(lamp)
		lamp.add_to_group("fallback_lamp")


# --------------------------------------------------------------------- inputs

func _gather_input(delta: float) -> void:
	if not use_internal_input:
		return
	var steer_target := 0.0
	var thr := 0.0
	var brk := 0.0
	var hb := false

	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		steer_target += 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		steer_target -= 1.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		thr = 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		brk = 1.0
	if Input.is_physical_key_pressed(KEY_SPACE):
		hb = true

	var joy_steer := Input.get_joy_axis(0, JOY_AXIS_LEFT_X)
	if absf(joy_steer) > 0.16:
		steer_target = joy_steer
	thr = maxf(thr, Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT))
	brk = maxf(brk, Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT))
	if Input.is_joy_button_pressed(0, JOY_BUTTON_A):
		hb = true

	# Bridge to the shared input singleton used by the touch HUD. Reading it
	# through get() keeps this script independent of that file's internals.
	var gi := get_node_or_null("/root/GameInput")
	if gi != null:
		var gi_steer: Variant = gi.get("steer")
		if gi_steer != null:
			steer_target = clampf(steer_target + float(gi_steer), -1.0, 1.0)
		var gi_thr: Variant = gi.get("throttle")
		if gi_thr != null:
			thr = maxf(thr, float(gi_thr))
		var gi_brk: Variant = gi.get("brake")
		if gi_brk != null:
			brk = maxf(brk, float(gi_brk))
		var gi_hb: Variant = gi.get("handbrake")
		if gi_hb != null:
			hb = hb or bool(gi_hb)

	steer_target = clampf(steer_target, -1.0, 1.0)
	var steer_rate: float = 8.0 if absf(steer_target) < 0.01 else 4.6
	steer_input = move_toward(steer_input, steer_target, delta * steer_rate)
	throttle_input = move_toward(throttle_input, clampf(thr, 0.0, 1.0), delta * 7.0)
	brake_input = move_toward(brake_input, clampf(brk, 0.0, 1.0), delta * 9.0)
	handbrake = hb


# -------------------------------------------------------------------- physics

func _physics_process(delta: float) -> void:
	if camera_rig != null:
		camera_rig.tick(delta)

	_impact_cooldown = maxf(0.0, _impact_cooldown - delta)
	_blink_timer += delta
	if _blink_timer > 0.42:
		_blink_timer = 0.0
		_blink_on = not _blink_on

	if freeze:
		speed_kmh = 0.0
		_throttle_lights(delta)
		return

	_gather_input(delta)
	_update_gearbox(delta)
	_update_wheels(delta)
	_update_drive_and_drag()
	_throttle_lights(delta)

	var flat_fwd := get_forward()
	flat_fwd.y = 0.0
	if flat_fwd.length_squared() > 0.0001:
		flat_fwd = flat_fwd.normalized()
		speed_kmh = linear_velocity.dot(flat_fwd) * 3.6
	speed_changed.emit(speed_kmh, gear, rpm)


func _steer_angle() -> float:
	var speed_ratio: float = clampf(absf(speed_kmh) / 175.0, 0.0, 1.0)
	var max_steer: float = lerpf(0.55, 0.15, speed_ratio)
	# Less lock once the rear is already sliding, like a real counter-steer.
	if is_drifting:
		max_steer *= 1.18
	return steer_input * max_steer


func _update_wheels(delta: float) -> void:
	var space := get_world_3d()
	if space == null:
		return
	var flat_fwd := get_forward()
	flat_fwd.y = 0.0
	if flat_fwd.length_squared() < 0.0001:
		flat_fwd = Vector3.FORWARD
	flat_fwd = flat_fwd.normalized()
	var side := global_transform.basis.x
	side.y = 0.0
	if side.length_squared() < 0.0001:
		side = Vector3.RIGHT
	side = side.normalized()

	var engine_force := _engine_force_total()
	var driven := CarSpecs.drivetrain_mask(str(spec.get("drive", "RWD")))
	var steer := _steer_angle()
	var track: float = float(spec.get("track_rear", 1.5))

	wheel_contact = 0
	is_drifting = false
	var rear_lat_max: float = 0.0
	var rear_skid_max: float = 0.0

	var query := PhysicsRayQueryParameters3D.new()
	query.collision_mask = 1
	query.exclude = [get_rid()]
	query.hit_from_inside = false

	for i in WHEEL_COUNT:
		var mount: Vector3 = to_global(_wheel_local[i])
		query.from = mount
		query.to = mount - Vector3.UP * (REST_LENGTH + _wheel_radius + 0.45)
		var hit := space.direct_space_state.intersect_ray(query)
		if hit.is_empty():
			_wheel_grounded[i] = false
			_compression[i] = 0.0
			continue

		var hit_pos: Vector3 = hit["position"]
		var normal: Vector3 = hit["normal"]
		var dist: float = mount.distance_to(hit_pos)
		var susp_len: float = dist - _wheel_radius
		var comp: float = clampf(REST_LENGTH - susp_len, 0.0, REST_LENGTH + 0.08)
		var comp_vel: float = (comp - _compression[i]) / maxf(delta, 0.0001)
		_compression[i] = comp
		_wheel_grounded[i] = true
		wheel_contact += 1

		var spring_force: float = _spring_k * comp + _damper_k * comp_vel
		spring_force = clampf(spring_force, 0.0, mass * GRAVITY * 5.0)
		var rel: Vector3 = hit_pos - global_position
		apply_force(normal * spring_force, rel)

		var point_vel: Vector3 = linear_velocity + angular_velocity.cross(rel)
		var is_front: bool = i < 2
		var steer_here: float = 0.0
		if is_front:
			var inner: bool = (i == 0 and steer > 0.0) or (i == 1 and steer < 0.0)
			steer_here = steer * (1.0 if inner else 0.86)
		var wfwd := flat_fwd.rotated(Vector3.UP, steer_here)
		var wside := side.rotated(Vector3.UP, steer_here)

		var fwd_speed: float = point_vel.dot(wfwd)
		var lat_speed: float = point_vel.dot(wside)

		var aero_load: float = _downforce_share(is_front)
		var load: float = spring_force + aero_load
		var mu: float = _mu * tuning.grip_scale()
		if not is_front:
			mu *= 1.0 - tuning.drift_bias() * 0.05
		if brake_input > 0.2 and is_front:
			mu *= 1.02
		var max_force: float = maxf(mu * maxf(load, 0.0), 1.0)

		var slip_angle: float = atan2(lat_speed, maxf(absf(fwd_speed), 1.6))
		var peak_angle: float = 0.135
		if tuning.tire_compound == TuningConfig.COMPOUND_DRIFT:
			peak_angle = 0.19
		elif tuning.tire_compound == TuningConfig.COMPOUND_SEMI:
			peak_angle = 0.115
		var lat_norm: float = clampf(slip_angle / peak_angle, -1.0, 1.0)
		var excess: float = maxf(0.0, absf(slip_angle) - peak_angle)
		var slide: float = clampf(1.0 - excess * 1.4, 0.40, 1.0)
		var lat_force: float = -lat_norm * max_force * slide

		var long_force := 0.0
		var driven_here: bool = driven[0] if is_front else driven[1]
		if driven_here and gear != 0:
			if str(spec.get("drive", "RWD")) == "AWD":
				long_force += engine_force * (0.4 if is_front else 0.6) * 0.5
			else:
				long_force += engine_force * 0.5

		var brake_share: float = 0.62 if is_front else 0.38
		var speed_factor: float = clampf(absf(fwd_speed) / 1.2, 0.0, 1.0)
		if brake_input > 0.01 and speed_factor > 0.0:
			var dir: float = 1.0 if fwd_speed > 0.0 else -1.0
			long_force -= dir * brake_input * _brake_max * brake_share * 0.5 * speed_factor
		if handbrake and not is_front:
			var hdir: float = 1.0 if fwd_speed > 0.0 else -1.0
			long_force -= hdir * _brake_max * 0.26 * speed_factor
			lat_force *= 0.55
		long_force -= fwd_speed * 2.2

		var tyre := Vector2(long_force, lat_force)
		if tyre.length() > max_force:
			tyre = tyre.normalized() * max_force
		apply_force(wfwd * tyre.x + wside * tyre.y, rel)

		# Slip telemetry for marks, smoke and the drift flag.
		var slip_ratio: float = clampf(absf(lat_speed) / maxf(absf(fwd_speed) + 3.0, 3.0), 0.0, 2.0)
		var wheel_skid: float = clampf(slip_ratio * 2.2 + absf(slip_angle) * 3.2, 0.0, 1.0)
		if handbrake and not is_front:
			wheel_skid = maxf(wheel_skid, 0.55)
		if absf(fwd_speed) > 1.2 and (wheel_skid > 0.55 or (handbrake and not is_front and absf(fwd_speed) > 2.0)):
			_wheel_skid[i] = minf(1.0, wheel_skid)
			if _skid != null:
				var mark_pos: Vector3 = hit_pos + wside * (track * 0.5 - absf(_wheel_local[i].x))
				_skid.add_mark(mark_pos, normal, tuning.tire_width_mm * 0.00042 + 0.10,
					0.16 + wheel_skid * 0.5, wfwd)
		else:
			_wheel_skid[i] = maxf(0.0, _wheel_skid[i] - 3.0 * delta)

		if not is_front:
			rear_lat_max = maxf(rear_lat_max, absf(lat_speed))
			rear_skid_max = maxf(rear_skid_max, _wheel_skid[i])

		# Spin the visible wheel by ground speed, not by the drivetrain, so a
		# locked wheel under handbrake visibly stops.
		_spin_angle += (fwd_speed / _wheel_radius) * delta

	is_drifting = rear_lat_max > 3.0 and absf(speed_kmh) > 8.0

	if _smoke != null:
		_smoke.emitting = rear_skid_max > 0.35
	if _model != null:
		if _model.has_method("set_steer"):
			_steer_visual = lerpf(_steer_visual, steer, 1.0 - exp(-delta * 18.0))
			_model.call("set_steer", _steer_visual)
		if _model.has_method("set_wheel_spin"):
			_model.call("set_wheel_spin", _spin_angle)

	# Mild yaw damping keeps the car predictable without killing drift angle.
	var yaw_rate := angular_velocity.y
	if not is_drifting:
		apply_torque(Vector3.UP * (-yaw_rate * mass * 0.55))
	else:
		apply_torque(Vector3.UP * (-yaw_rate * mass * 0.16))


func _downforce_share(is_front: bool) -> float:
	var v: float = absf(speed_kmh) / 3.6
	var cla: float = float(tuning.rear_wing) * 0.55 + float(tuning.front_splitter) * 0.22
	if tuning.widebody:
		cla += 0.3
	var total: float = 0.5 * 1.2 * cla * v * v
	return total * (0.4 if is_front else 0.6) * 0.5


func _update_drive_and_drag() -> void:
	var v := linear_velocity
	if v.length_squared() > 0.01:
		var drag_force: float = 0.5 * 1.2 * _drag_area * v.length_squared()
		drag_force /= maxf(tuning.top_speed_scale(), 0.55)
		apply_central_force(-v.normalized() * drag_force)
	# Slight extra rolling resistance at very low speed so the car settles.
	if absf(speed_kmh) < 3.0 and throttle_input < 0.05:
		apply_central_force(-linear_velocity * mass * 0.35)


func _engine_force_total() -> float:
	if gear == 0:
		return 0.0
	var torque := _engine_torque()
	var ratio: float = -3.2 if gear < 0 else _gear_ratios[clampi(gear - 1, 0, _gear_ratios.size() - 1)]
	var force: float = torque * ratio * _final_drive * tuning.final_drive * 0.9 / _wheel_radius
	# Reverse is deliberately soft.
	if gear < 0:
		force *= 0.55
	return force


func _engine_torque() -> float:
	# Blend a torque-limited low end with a power-limited top end, which is how a
	# real turbo engine behaves: it keeps pulling to the limiter instead of dying.
	var peak_torque: float = float(spec.get("torque_nm", 400.0)) * tuning.torque_multiplier()
	var peak_power_w: float = float(spec.get("power_kw", 200.0)) * 1000.0 * tuning.power_multiplier()
	var omega: float = maxf(rpm * TAU / 60.0, 60.0)
	var power_torque: float = peak_power_w / omega
	var torque: float = minf(peak_torque, power_torque * 1.03)
	var norm: float = clampf((rpm - _idle) / maxf(_redline - _idle, 1.0), 0.0, 1.0)
	torque *= lerpf(0.62, 1.0, smoothstep(0.0, 0.26, norm))
	torque *= lerpf(1.0, 0.9, smoothstep(0.9, 1.0, norm))
	var throttle: float = throttle_input
	if gear < 0:
		throttle = brake_input
	return torque * throttle


func _gear_ratio() -> float:
	if gear < 0:
		return -3.2
	return _gear_ratios[clampi(gear - 1, 0, _gear_ratios.size() - 1)]


func _update_gearbox(delta: float) -> void:
	_shift_cooldown = maxf(0.0, _shift_cooldown - delta)

	var fwd_speed: float = absf(speed_kmh) / 3.6
	var wheel_rpm: float = (fwd_speed / maxf(_wheel_radius, 0.1)) * 60.0 / TAU
	var target_rpm: float = wheel_rpm * absf(_gear_ratio()) * _final_drive * tuning.final_drive
	target_rpm = maxf(target_rpm, _idle + throttle_input * 750.0 + (1200.0 if gear < 0 else 0.0))
	var smooth: float = clampf(delta * 9.0, 0.0, 1.0)
	rpm = lerpf(rpm, clampf(target_rpm, _idle, _redline), smooth)

	if _shift_cooldown > 0.0:
		return

	# Reverse engagement: hold the brake at a standstill.
	if gear > 0 and brake_input > 0.5 and absf(speed_kmh) < 1.2 and throttle_input < 0.05:
		_reverse_timer += delta
		if _reverse_timer > 0.35:
			_set_gear(-1)
			_reverse_timer = 0.0
	else:
		_reverse_timer = 0.0

	if gear < 0:
		if throttle_input > 0.12 and speed_kmh > -2.0:
			_set_gear(1)
		return

	if absf(speed_kmh) < 0.4 and throttle_input < 0.05:
		return
	if rpm >= _redline * 0.93 and gear < _gear_ratios.size():
		_set_gear(gear + 1)
	elif rpm <= _redline * 0.40 and gear > 1:
		_set_gear(gear - 1)
	elif throttle_input > 0.75 and rpm < _redline * 0.45 and gear > 1:
		_set_gear(gear - 1)


func _set_gear(new_gear: int) -> void:
	if new_gear == gear:
		return
	gear = new_gear
	_shift_cooldown = 0.38 if gear > 0 else 0.5
	rpm = clampf(rpm * (0.72 if gear > 1 else 1.0), _idle, _redline)
	gear_shifted.emit(gear)


func _throttle_lights(delta: float) -> void:
	var target_glow: float = 0.0
	if brake_input > 0.04 or handbrake:
		target_glow = 1.0
	_brake_glow = move_toward(_brake_glow, target_glow, delta * 7.0)

	if _headlight_l != null:
		_headlight_l.visible = headlights_on
	if _headlight_r != null:
		_headlight_r.visible = headlights_on

	if _fallback_brake_mat != null:
		_fallback_brake_mat.emission_energy_multiplier = 0.15 + _brake_glow * 3.4
	if _fallback_reverse_mat != null:
		_fallback_reverse_mat.emission_energy_multiplier = 0.2 if gear < 0 else 0.0

	var blink: int = 0
	if indicator != 0:
		blink = indicator if _blink_on else 0
	if _model != null and _model_has_lights:
		_model.call("update_lights", _brake_glow, gear < 0, headlights_on, blink)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if _impact_cooldown > 0.0:
		return
	var count := state.get_contact_count()
	for i in count:
		var impulse := state.get_contact_impulse(i)
		var mag := impulse.length()
		if mag > mass * 1.8:
			_impact_cooldown = 0.25
			var strength: float = clampf(mag / (mass * 7.0), 0.08, 1.4)
			impact.emit(strength)
			if camera_rig != null:
				camera_rig.add_shake(strength)
			break
