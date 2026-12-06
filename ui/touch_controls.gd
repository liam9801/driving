class_name TouchControls
extends Control
## iPad controls: two steering pads, a throttle/brake pedal pair, handbrake and
## camera/map buttons. Drawn as translucent discs so the road stays visible.

var vehicle: VehicleController
var _steer_left: Button
var _steer_right: Button
var _throttle: Button
var _brake: Button
var _handbrake: Button
var enabled: bool = true


func setup(p_vehicle: VehicleController) -> void:
	vehicle = p_vehicle
	_build()
	enabled = DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")
	visible = enabled


func _build() -> void:
	anchors_preset = Control.PRESET_FULL_RECT
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_steer_left = _pad("◀", Vector2(36, 900), Vector2(118, 118))
	_steer_right = _pad("▶", Vector2(170, 900), Vector2(118, 118))
	_throttle = _pad("▲", Vector2(1680, 872), Vector2(126, 126), UITheme.ACCENT)
	_brake = _pad("▼", Vector2(1536, 900), Vector2(118, 118), UITheme.DANGER)
	_handbrake = _pad("P", Vector2(1700, 730), Vector2(96, 96))

	# GameInput.touch_steer uses the car's convention: +1 locks left.
	_steer_left.button_down.connect(func() -> void: GameInput.touch_steer = 1.0)
	_steer_left.button_up.connect(func() -> void: GameInput.touch_steer = 0.0)
	_steer_right.button_down.connect(func() -> void: GameInput.touch_steer = -1.0)
	_steer_right.button_up.connect(func() -> void: GameInput.touch_steer = 0.0)
	_throttle.button_down.connect(func() -> void: GameInput.touch_throttle = 1.0)
	_throttle.button_up.connect(func() -> void: GameInput.touch_throttle = 0.0)
	_brake.button_down.connect(func() -> void: GameInput.touch_brake = 1.0)
	_brake.button_up.connect(func() -> void: GameInput.touch_brake = 0.0)
	_handbrake.button_down.connect(func() -> void: GameInput.touch_handbrake = true)
	_handbrake.button_up.connect(func() -> void: GameInput.touch_handbrake = false)

	var cam := _pad("◉", Vector2(1180, 40), Vector2(78, 78))
	cam.button_down.connect(func() -> void: GameInput.toggle_camera.emit())
	var map := _pad("▦", Vector2(1272, 40), Vector2(78, 78))
	map.button_down.connect(func() -> void: GameInput.toggle_map.emit())
	var lights := _pad("☀", Vector2(1364, 40), Vector2(78, 78))
	lights.button_down.connect(func() -> void: GameInput.toggle_lights.emit())


func _pad(text: String, pos: Vector2, size_px: Vector2, accent: Color = Color(1, 1, 1, 0.22)) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.position = pos
	b.size = size_px
	b.custom_minimum_size = size_px
	b.add_theme_font_size_override("font_size", int(size_px.x * 0.36))
	b.add_theme_color_override("font_color", Color(1, 1, 1, 0.92))
	b.add_theme_color_override("font_pressed_color", Color(0.1, 0.1, 0.1))
	var radius := int(size_px.x * 0.5)
	b.add_theme_stylebox_override("normal", _disc(accent.darkened(0.35), radius))
	b.add_theme_stylebox_override("hover", _disc(accent.darkened(0.28), radius))
	b.add_theme_stylebox_override("pressed", _disc(accent.lightened(0.25), radius))
	b.add_theme_stylebox_override("disabled", _disc(accent.darkened(0.5), radius))
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(b)
	return b


func _disc(colour: Color, radius: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = colour
	s.set_corner_radius_all(radius)
	s.border_color = Color(1, 1, 1, 0.3)
	s.set_border_width_all(2)
	s.shadow_color = Color(0, 0, 0, 0.35)
	s.shadow_size = 6
	return s


func _process(_delta: float) -> void:
	if not enabled:
		return
	# Hide while a full-screen panel is open.
	var locked := GameInput.input_locked
	if visible == locked:
		visible = not locked
