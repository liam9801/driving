extends Node
## Autoload: one place where keyboard, gamepad and touch controls meet.
## Driving axes are polled; one-shot buttons are emitted as signals.

signal toggle_map
signal toggle_camera
signal toggle_lights
signal toggle_help
signal reset_car
signal interact
signal toggle_indicators(dir: int)

var steer: float = 0.0
var throttle: float = 0.0
var brake: float = 0.0
var handbrake: bool = false

var touch_steer: float = 0.0
var touch_throttle: float = 0.0
var touch_brake: float = 0.0
var touch_handbrake: bool = false
var touch_active: bool = false

var input_locked: bool = false

const DEADZONE := 0.12


func _ready() -> void:
	process_priority = -20
	_register_actions()


func _register_actions() -> void:
	_action("steer_left", [KEY_A, KEY_LEFT], [JOY_BUTTON_DPAD_LEFT])
	_action("steer_right", [KEY_D, KEY_RIGHT], [JOY_BUTTON_DPAD_RIGHT])
	_action("accelerate", [KEY_W, KEY_UP], [JOY_BUTTON_A])
	_action("brake", [KEY_S, KEY_DOWN], [JOY_BUTTON_X])
	_action("handbrake", [KEY_SPACE], [JOY_BUTTON_B])
	_action("toggle_camera", [KEY_C, KEY_V], [JOY_BUTTON_Y])
	_action("toggle_map", [KEY_M, KEY_TAB], [JOY_BUTTON_BACK])
	_action("toggle_lights", [KEY_L], [JOY_BUTTON_LEFT_SHOULDER])
	_action("toggle_help", [KEY_H, KEY_F1], [])
	_action("reset_car", [KEY_R], [JOY_BUTTON_RIGHT_STICK])
	_action("interact", [KEY_E, KEY_ENTER], [JOY_BUTTON_START])
	_action("indicator_left", [KEY_Q, KEY_COMMA], [JOY_BUTTON_DPAD_UP])
	_action("indicator_right", [KEY_PERIOD], [JOY_BUTTON_DPAD_DOWN])


func _action(name: String, keys: Array, buttons: Array) -> void:
	if not InputMap.has_action(name):
		InputMap.add_action(name, 0.2)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = int(k)
		if not _has_event(name, ev):
			InputMap.action_add_event(name, ev)
	for b in buttons:
		var jb := InputEventJoypadButton.new()
		jb.button_index = int(b)
		if not _has_event(name, jb):
			InputMap.action_add_event(name, jb)


func _has_event(action: String, event: InputEvent) -> bool:
	for e in InputMap.action_get_events(action):
		if e.is_match(event):
			return true
	return false


func _process(_delta: float) -> void:
	if input_locked:
		steer = 0.0
		throttle = 0.0
		brake = 0.0
		handbrake = false
		return

	var key_steer: float = Input.get_axis("steer_left", "steer_right")
	var pad_steer: float = Input.get_joy_axis(0, JOY_AXIS_LEFT_X)
	if absf(pad_steer) < DEADZONE:
		pad_steer = 0.0
	var analog_steer: float = key_steer if absf(key_steer) > 0.01 else pad_steer
	# Input axes report -1 for left; the vehicle's steer axis is +1 for left.
	steer = clampf(-analog_steer + touch_steer, -1.0, 1.0)

	var key_throttle: float = Input.get_action_strength("accelerate")
	var pad_throttle: float = Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT)
	pad_throttle = clampf((pad_throttle - 0.08) / 0.82, 0.0, 1.0)
	throttle = clampf(maxf(key_throttle, pad_throttle) + touch_throttle, 0.0, 1.0)

	var key_brake: float = Input.get_action_strength("brake")
	var pad_brake: float = Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT)
	pad_brake = clampf((pad_brake - 0.08) / 0.82, 0.0, 1.0)
	brake = clampf(maxf(key_brake, pad_brake) + touch_brake, 0.0, 1.0)

	handbrake = Input.is_action_pressed("handbrake") or touch_handbrake

	if Input.is_action_just_pressed("toggle_map"):
		toggle_map.emit()
	if Input.is_action_just_pressed("toggle_camera"):
		toggle_camera.emit()
	if Input.is_action_just_pressed("toggle_lights"):
		toggle_lights.emit()
	if Input.is_action_just_pressed("toggle_help"):
		toggle_help.emit()
	if Input.is_action_just_pressed("reset_car"):
		reset_car.emit()
	if Input.is_action_just_pressed("interact"):
		interact.emit()
	if Input.is_action_just_pressed("indicator_left"):
		toggle_indicators.emit(-1)
	if Input.is_action_just_pressed("indicator_right"):
		toggle_indicators.emit(1)


func reset_touch() -> void:
	touch_steer = 0.0
	touch_throttle = 0.0
	touch_brake = 0.0
	touch_handbrake = false
