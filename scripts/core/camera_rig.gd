class_name VehicleCameraRig
extends Node3D
## Chase / bonnet / cockpit cameras for the player car.
##
## The rig is a child of the car, so the hood and interior views inherit the
## chassis pitch and roll for free. The chase view computes a world-space
## spring position instead, orbits with a right-screen drag and recentres.

const MODE_CHASE := 0
const MODE_HOOD := 1
const MODE_INTERIOR := 2
const MODE_NAMES: Array[String] = ["Chase", "Hood", "Interior"]

var target: VehicleController
var cam: Camera3D
var mode: int = MODE_CHASE

var orbit_yaw: float = 0.0
var orbit_pitch: float = 0.0

var _shake: float = 0.0
var _recenter_timer: float = 0.0
var _fov: float = 68.0
var _cam_pos: Vector3 = Vector3.ZERO
var _initialised: bool = false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	if cam == null:
		cam = Camera3D.new()
		cam.name = "PlayerCamera"
		cam.fov = 68.0
		cam.near = 0.06
		cam.far = 2600.0
		add_child(cam)
	cam.current = true
	_cam_pos = global_position


func tick(delta: float) -> void:
	if target == null or cam == null:
		return
	if not _initialised:
		_cam_pos = global_position
		_initialised = true

	var speed_ratio: float = clampf(absf(target.speed_kmh) / 220.0, 0.0, 1.0)

	match mode:
		MODE_CHASE:
			_tick_chase(delta, speed_ratio)
		MODE_HOOD:
			_tick_hood(delta)
		_:
			_tick_interior(delta)

	_apply_shake(delta)

	var target_fov: float = 68.0
	if mode == MODE_CHASE:
		target_fov = 66.0 + speed_ratio * 12.0
	elif mode == MODE_HOOD:
		target_fov = 70.0 + speed_ratio * 8.0
	else:
		target_fov = 74.0
	_fov = lerpf(_fov, target_fov, 1.0 - exp(-delta * 3.5))
	cam.fov = _fov


func _tick_chase(delta: float, speed_ratio: float) -> void:
	transform = Transform3D.IDENTITY
	var flat_fwd: Vector3 = target.get_forward()
	flat_fwd.y = 0.0
	if flat_fwd.length_squared() < 0.0001:
		flat_fwd = Vector3.FORWARD
	flat_fwd = flat_fwd.normalized()
	var behind: Vector3 = -flat_fwd.rotated(Vector3.UP, orbit_yaw)

	var distance: float = 6.1 + speed_ratio * 2.4
	var height: float = 2.05 + speed_ratio * 0.35 + sin(orbit_pitch) * distance * 0.65
	var pivot: Vector3 = target.global_position + Vector3.UP * 1.05
	var desired: Vector3 = pivot + behind * distance + Vector3.UP * height

	# Keep the camera out of buildings: pull in along the pivot->camera line.
	var space := get_world_3d()
	if space != null:
		var q := PhysicsRayQueryParameters3D.create(pivot, desired, 1, [target.get_rid()])
		var hit := space.direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			var hp: Vector3 = hit["position"]
			var away: Vector3 = (pivot - hp).normalized()
			desired = hp + away * 0.45

	var blend: float = 1.0 - exp(-delta * 9.0)
	_cam_pos = _cam_pos.lerp(desired, blend)
	global_position = _cam_pos

	var look_at_point: Vector3 = target.global_position + Vector3.UP * 1.1 + flat_fwd * 2.2
	var dir: Vector3 = look_at_point - global_position
	if dir.length_squared() > 0.01:
		look_at(look_at_point, Vector3.UP)

	cam.position = Vector3.ZERO
	cam.rotation = Vector3.ZERO

	# Auto recentre the orbit after two seconds of no dragging.
	_recenter_timer += delta
	if _recenter_timer > 2.0:
		orbit_yaw = lerpf(orbit_yaw, 0.0, 1.0 - exp(-delta * 2.2))
		orbit_pitch = lerpf(orbit_pitch, 0.0, 1.0 - exp(-delta * 2.2))


func _tick_hood(delta: float) -> void:
	transform = Transform3D.IDENTITY
	var spec: Dictionary = target.spec
	var length: float = float(spec.get("length", 4.3))
	var hood_h: float = float(spec.get("hood_height", 1.0))
	var bonnet: Vector3 = Vector3(0.0, target.origin_height() + hood_h * 0.42, -length * 0.27)
	cam.position = cam.position.lerp(bonnet, 1.0 - exp(-delta * 16.0))
	cam.rotation = Vector3(-0.035, 0.0, 0.0)
	_cam_pos = global_position


func _tick_interior(delta: float) -> void:
	transform = Transform3D.IDENTITY
	var spec: Dictionary = target.spec
	var body_h: float = float(spec.get("height", 1.45))
	var length: float = float(spec.get("length", 4.3))
	# Right-hand drive: driver sits on +X in Godot space.
	var eye: Vector3 = Vector3(0.36, target.origin_height() + body_h * 0.5, -length * 0.02)

	# Subtle head bob from acceleration and body pitch.
	var bob := Vector3.ZERO
	if target.speed_kmh > 3.0:
		var t := Time.get_ticks_msec() / 1000.0
		bob.y = sin(t * 9.0) * 0.004 * clampf(absf(target.speed_kmh) / 90.0, 0.0, 1.0)
		bob.x = sin(t * 4.3) * 0.003

	cam.position = cam.position.lerp(eye + bob, 1.0 - exp(-delta * 18.0))
	cam.rotation = Vector3(-0.02, 0.0, 0.0)
	_cam_pos = global_position


func _apply_shake(delta: float) -> void:
	if _shake <= 0.001:
		_shake = 0.0
		return
	_shake = maxf(0.0, _shake - delta * 2.2)
	var amp: float = _shake * 0.09
	if mode == MODE_CHASE:
		cam.position = Vector3(
			_rng.randf_range(-amp, amp),
			_rng.randf_range(-amp, amp),
			0.0)
		cam.rotation = Vector3(
			_rng.randf_range(-amp, amp) * 0.35,
			_rng.randf_range(-amp, amp) * 0.35, 0.0)
	else:
		cam.rotation = Vector3(
			cam.rotation.x + _rng.randf_range(-amp, amp) * 0.6,
			cam.rotation.y + _rng.randf_range(-amp, amp) * 0.6,
			_rng.randf_range(-amp, amp) * 0.4)


func add_shake(amount: float) -> void:
	_shake = clampf(_shake + amount, 0.0, 1.4)


func orbit(delta_yaw: float, delta_pitch: float) -> void:
	orbit_yaw = wrapf(orbit_yaw + delta_yaw, -PI, PI)
	orbit_pitch = clampf(orbit_pitch + delta_pitch, -0.35, 0.85)
	_recenter_timer = 0.0


func set_mode(m: int) -> void:
	mode = clampi(m, 0, MODE_NAMES.size() - 1)
	orbit_yaw = 0.0
	orbit_pitch = 0.0
	_recenter_timer = 0.0
	cam.position = Vector3.ZERO
	cam.rotation = Vector3.ZERO
	if mode == MODE_CHASE:
		_cam_pos = global_position


func cycle() -> int:
	set_mode((mode + 1) % MODE_NAMES.size())
	return mode


func mode_name() -> String:
	return MODE_NAMES[clampi(mode, 0, MODE_NAMES.size() - 1)]
