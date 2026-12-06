class_name AutoShopUI
extends Control
## The customisation studio. Drive into any of the five Port Melbourne workshops
## and this opens over a live 3D orbit view of the car: pick a body, paint it,
## fit wheels, drop it on its coilovers, bolt on aero and tune the engine.

const TABS: Array[String] = ["Car", "Paint", "Wheels", "Suspension", "Aero", "Power"]

var vehicle: VehicleController
var host: Node
var shop: Dictionary = {}

var _tuning: TuningConfig
var _tab: int = 1
var _cam: Camera3D
var _orbit_yaw: float = PI * 0.72
var _orbit_pitch: float = 0.22
var _orbit_dist: float = 8.2
var _dragging := false
var _drag_last := Vector2.ZERO
var _content: VBoxContainer
var _title: Label
var _subtitle: Label
var _stats: Label
var _summary: Label
var _tab_buttons: Array[Button] = []
var _apply_timer: Timer


func setup(p_vehicle: VehicleController, p_host: Node) -> void:
	vehicle = p_vehicle
	host = p_host
	_build()


func _build() -> void:
	anchors_preset = Control.PRESET_FULL_RECT
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	_apply_timer = Timer.new()
	_apply_timer.one_shot = true
	_apply_timer.wait_time = 0.12
	_apply_timer.timeout.connect(_apply_now)
	add_child(_apply_timer)

	var shade := ColorRect.new()
	shade.color = Color(0.015, 0.02, 0.03, 0.55)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)

	# Left control dock
	var dock := PanelContainer.new()
	dock.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.045, 0.06, 0.08, 0.97)))
	dock.position = Vector2(24, 24)
	dock.size = Vector2(600, 1032)
	add_child(dock)
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override("separation", 10)
	dock.add_child(dv)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	dv.add_child(head)
	var titles := VBoxContainer.new()
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(titles)
	_title = UITheme.make_label("Sandridge Performance Centre", 22)
	titles.add_child(_title)
	_subtitle = UITheme.make_label("226 Bay St, Port Melbourne", 13, UITheme.MUTED)
	titles.add_child(_subtitle)
	var leave := UITheme.make_button("Leave  ✕", 16)
	leave.pressed.connect(close)
	head.add_child(leave)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	dv.add_child(tabs)
	for i in TABS.size():
		var b := UITheme.make_toggle(TABS[i], i == _tab, 13)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_set_tab.bind(i))
		tabs.add_child(b)
		_tab_buttons.append(b)

	dv.add_child(UITheme.separator())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dv.add_child(scroll)
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 8)
	scroll.add_child(_content)

	# Stats card bottom-right
	var stats_panel := PanelContainer.new()
	stats_panel.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.04, 0.06, 0.08, 0.94)))
	stats_panel.position = Vector2(1240, 700)
	stats_panel.size = Vector2(656, 356)
	add_child(stats_panel)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 6)
	stats_panel.add_child(sv)
	sv.add_child(UITheme.make_label("LIVE SPECIFICATION", 15, UITheme.ACCENT))
	_stats = UITheme.make_label("", 17)
	_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sv.add_child(_stats)
	sv.add_child(UITheme.separator())
	_summary = UITheme.make_label("", 13, UITheme.MUTED)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sv.add_child(_summary)

	var hint := UITheme.make_label("Drag to orbit  ·  scroll or pinch to zoom", 13, UITheme.MUTED)
	hint.position = Vector2(1250, 660)
	add_child(hint)


func open(p_shop: Dictionary) -> void:
	shop = p_shop
	visible = true
	GameInput.input_locked = true
	GameInput.reset_touch()
	_tuning = GameState.tuning
	_tuning.car_id = GameState.spec_id
	_title.text = str(shop.get("name", "Auto Shop"))
	_subtitle.text = "%s · %s" % [str(shop.get("address", "Port Melbourne")),
		str(shop.get("specialty", "Customisation"))]
	_ensure_camera()
	_tab = 1
	_refresh_tabs()
	_rebuild_content()
	_refresh_stats()
	_update_camera(1.0)


func close() -> void:
	visible = false
	if _cam != null:
		_cam.current = false
	if vehicle != null and vehicle.camera_rig != null and vehicle.camera_rig.cam != null:
		vehicle.camera_rig.cam.current = true
	GameInput.input_locked = false
	GameState.save_game()
	if host != null and host.has_method("close_shop"):
		host.call("close_shop")


func _ensure_camera() -> void:
	if _cam != null:
		return
	_cam = Camera3D.new()
	_cam.name = "WorkshopCamera"
	_cam.fov = 52.0
	_cam.near = 0.12
	_cam.far = 400.0
	if host != null:
		host.add_child(_cam)
	_cam.current = true


func _process(delta: float) -> void:
	if not visible or vehicle == null:
		return
	_update_camera(delta)
	if _dragging:
		pass


func _update_camera(delta: float) -> void:
	if _cam == null:
		return
	var centre := vehicle.global_position + Vector3(0, 0.95, 0)
	var dir := Vector3(sin(_orbit_yaw) * cos(_orbit_pitch), sin(_orbit_pitch),
		cos(_orbit_yaw) * cos(_orbit_pitch))
	var target := centre + dir * _orbit_dist
	_cam.global_position = _cam.global_position.lerp(target, clampf(delta * 8.0, 0.0, 1.0))
	if _cam.global_position.distance_to(centre) < 0.2:
		_cam.global_position = target
	_cam.look_at(centre, Vector3.UP)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
			_drag_last = mb.position
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_orbit_dist = clampf(_orbit_dist * 0.92, 3.6, 16.0)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_orbit_dist = clampf(_orbit_dist * 1.08, 3.6, 16.0)
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		var d := mm.position - _drag_last
		_drag_last = mm.position
		_orbit_yaw -= d.x * 0.012
		_orbit_pitch = clampf(_orbit_pitch + d.y * 0.008, -0.15, 1.0)
		accept_event()
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		_dragging = st.pressed
		_drag_last = st.position
		accept_event()
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		_orbit_yaw -= sd.relative.x * 0.012
		_orbit_pitch = clampf(_orbit_pitch + sd.relative.y * 0.008, -0.15, 1.0)
		accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


func _set_tab(index: int) -> void:
	_tab = index
	_refresh_tabs()
	_rebuild_content()


func _refresh_tabs() -> void:
	for i in _tab_buttons.size():
		UITheme.style_toggle(_tab_buttons[i], i == _tab)


func _rebuild_content() -> void:
	for child in _content.get_children():
		child.queue_free()
	match _tab:
		0:
			_build_car_tab()
		1:
			_build_paint_tab()
		2:
			_build_wheels_tab()
		3:
			_build_suspension_tab()
		4:
			_build_aero_tab()
		5:
			_build_power_tab()
	_refresh_stats()


# ------------------------------------------------------------------- tab: car

func _build_car_tab() -> void:
	_content.add_child(_section("Choose a body"))
	for id in CarSpecs.ORDER:
		var spec := CarSpecs.get_spec(id)
		var selected: bool = _tuning.car_id == id
		var b := UITheme.make_toggle("%s\n%s" % [str(spec["name"]), str(spec["inspiration"])],
			selected, 13)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0, 62)
		b.pressed.connect(_on_car_selected.bind(id))
		_content.add_child(b)


func _on_car_selected(id: String) -> void:
	_tuning.car_id = id
	GameState.set_spec(id)
	if vehicle != null:
		vehicle.spec_id = id
		var xf := vehicle.global_transform
		vehicle.setup(id, xf)
		vehicle.tuning = _tuning
		vehicle.freeze_car(true)
	_refresh_stats()
	_rebuild_content()


# ----------------------------------------------------------------- tab: paint

func _build_paint_tab() -> void:
	_content.add_child(_section("Finish"))
	_chips(TuningConfig.PAINT_TYPES, _tuning.paint_type, func(i: int) -> void:
		_tuning.paint_type = i
		_apply())

	_content.add_child(_section("Preset colours"))
	var grid := HFlowContainer.new()
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	_content.add_child(grid)
	for swatch in TuningConfig.SWATCHES:
		var c: Color = swatch["c"]
		var b := Button.new()
		b.custom_minimum_size = Vector2(52, 40)
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = str(swatch["n"])
		b.add_theme_stylebox_override("normal", _swatch_style(c, c == _tuning.paint_color))
		b.add_theme_stylebox_override("hover", _swatch_style(c.lightened(0.1), true))
		b.add_theme_stylebox_override("pressed", _swatch_style(c.darkened(0.1), true))
		b.pressed.connect(func() -> void:
			_tuning.paint_color = c
			_apply()
			_rebuild_content())
		grid.add_child(b)

	_content.add_child(_section("Custom colour"))
	var picker := ColorPickerButton.new()
	picker.color = _tuning.paint_color
	picker.custom_minimum_size = Vector2(0, 44)
	picker.edit_alpha = false
	picker.color_changed.connect(func(c: Color) -> void:
		_tuning.paint_color = c
		_apply())
	_content.add_child(picker)

	_content.add_child(_section("Two-tone roof"))
	var tt := UITheme.make_toggle("Two-tone roof", _tuning.roof_two_tone, 14)
	tt.pressed.connect(func() -> void:
		_tuning.roof_two_tone = not _tuning.roof_two_tone
		_apply()
		_rebuild_content())
	_content.add_child(tt)
	if _tuning.roof_two_tone:
		var roof_row := HFlowContainer.new()
		roof_row.add_theme_constant_override("h_separation", 6)
		_content.add_child(roof_row)
		for c2 in [Color(0.04, 0.04, 0.05), Color(0.9, 0.9, 0.88), Color(0.1, 0.12, 0.16),
				Color(0.55, 0.55, 0.57), Color(0.72, 0.1, 0.08)]:
			var rb := Button.new()
			rb.custom_minimum_size = Vector2(46, 34)
			rb.focus_mode = Control.FOCUS_NONE
			rb.add_theme_stylebox_override("normal", _swatch_style(c2, c2 == _tuning.roof_color))
			rb.add_theme_stylebox_override("hover", _swatch_style(c2.lightened(0.1), true))
			rb.pressed.connect(func() -> void:
				_tuning.roof_color = c2
				_apply()
				_rebuild_content())
			roof_row.add_child(rb)


func _swatch_style(c: Color, selected: bool) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(8)
	s.border_color = UITheme.ACCENT if selected else Color(1, 1, 1, 0.18)
	s.set_border_width_all(3 if selected else 1)
	return s


# ---------------------------------------------------------------- tab: wheels

func _build_wheels_tab() -> void:
	_content.add_child(_section("Spoke style"))
	_chips(TuningConfig.WHEELS, _tuning.wheel_style, func(i: int) -> void:
		_tuning.wheel_style = i
		_apply())
	_content.add_child(_section("Wheel and tyre"))
	_slider("Rim diameter", 16.0, 22.0, 0.5, _tuning.rim_diameter_in, "″", func(v: float) -> void:
		_tuning.rim_diameter_in = v
		_apply_debounced())
	_slider("Tyre width", 185.0, 335.0, 5.0, _tuning.tire_width_mm, " mm", func(v: float) -> void:
		_tuning.tire_width_mm = v
		_apply_debounced())
	_slider("Camber", -5.0, 0.0, 0.1, _tuning.camber_deg, "°", func(v: float) -> void:
		_tuning.camber_deg = v
		_apply_debounced())
	_content.add_child(_section("Brake calipers"))
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 6)
	_content.add_child(row)
	for c in [Color(0.82, 0.1, 0.08), Color(0.95, 0.75, 0.1), Color(0.1, 0.3, 0.75),
			Color(0.09, 0.09, 0.1), Color(0.85, 0.85, 0.86)]:
		var b := Button.new()
		b.custom_minimum_size = Vector2(48, 36)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_stylebox_override("normal", _swatch_style(c, c == _tuning.caliper_color))
		b.add_theme_stylebox_override("hover", _swatch_style(c.lightened(0.1), true))
		b.pressed.connect(func() -> void:
			_tuning.caliper_color = c
			_apply()
			_rebuild_content())
		row.add_child(b)


# ------------------------------------------------------------ tab: suspension

func _build_suspension_tab() -> void:
	_content.add_child(_section("Coilovers"))
	_slider("Ride height drop", 0.0, 120.0, 1.0, _tuning.ride_height * 1000.0, " mm",
		func(v: float) -> void:
			_tuning.ride_height = v / 1000.0
			_apply_debounced())
	_slider("Spring rate", 0.6, 2.0, 0.01, _tuning.spring_rate, "×", func(v: float) -> void:
		_tuning.spring_rate = v
		_apply_debounced())
	_slider("Damper stiffness", 0.5, 1.8, 0.01, _tuning.damping, "×", func(v: float) -> void:
		_tuning.damping = v
		_apply_debounced())
	var note := UITheme.make_label(
		"Lower and stiffer cuts body roll through the Beach Street roundabouts but " \
		+ "punishes you over the tram tracks on Bay Street.", 13, UITheme.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_content.add_child(note)


# ----------------------------------------------------------------- tab: aero

func _build_aero_tab() -> void:
	_content.add_child(_section("Front splitter"))
	_chips(TuningConfig.SPLITTERS, _tuning.front_splitter, func(i: int) -> void:
		_tuning.front_splitter = i
		_apply())
	_content.add_child(_section("Side skirts"))
	_chips(TuningConfig.SKIRTS, _tuning.side_skirts, func(i: int) -> void:
		_tuning.side_skirts = i
		_apply())
	_content.add_child(_section("Rear wing"))
	_chips(TuningConfig.WINGS, _tuning.rear_wing, func(i: int) -> void:
		_tuning.rear_wing = i
		_apply())
	_content.add_child(_section("Bonnet"))
	_chips(TuningConfig.HOODS, _tuning.hood_style, func(i: int) -> void:
		_tuning.hood_style = i
		_apply())
	_content.add_child(_section("Body kit"))
	var wb := UITheme.make_toggle("Widebody fenders", _tuning.widebody, 14)
	wb.pressed.connect(func() -> void:
		_tuning.widebody = not _tuning.widebody
		_apply()
		_rebuild_content())
	_content.add_child(wb)
	_content.add_child(_section("Exhaust"))
	_chips(TuningConfig.EXHAUSTS, _tuning.exhaust, func(i: int) -> void:
		_tuning.exhaust = i
		_apply())


# ---------------------------------------------------------------- tab: power

func _build_power_tab() -> void:
	_content.add_child(_section("Engine"))
	_chips(TuningConfig.STAGES, _tuning.engine_stage, func(i: int) -> void:
		_tuning.engine_stage = i
		_apply())
	_slider("Turbo boost", 0.0, 24.0, 0.5, _tuning.boost_psi, " psi", func(v: float) -> void:
		_tuning.boost_psi = v
		_apply_debounced())
	_slider("Final drive", 3.0, 4.5, 0.01, _tuning.final_drive, ":1", func(v: float) -> void:
		_tuning.final_drive = v
		_apply_debounced())
	_content.add_child(_section("Tyre compound"))
	_chips(TuningConfig.COMPOUNDS, _tuning.tire_compound, func(i: int) -> void:
		_tuning.tire_compound = i
		_apply())
	var note := UITheme.make_label(
		"Drift compound lights the rears up on demand; semi-slicks are worth two " \
		+ "seconds around the Bay Street block.", 13, UITheme.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_content.add_child(note)


# ------------------------------------------------------------------- helpers

func _section(text: String) -> Label:
	var l := UITheme.make_label(text.to_upper(), 12, UITheme.ACCENT_COOL)
	l.add_theme_constant_override("line_spacing", 4)
	var holder := l
	return holder


func _chips(options: Array, current: int, on_pick: Callable) -> void:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 5)
	flow.add_theme_constant_override("v_separation", 5)
	_content.add_child(flow)
	for i in options.size():
		var text := str(options[i])
		var b := UITheme.make_toggle(text, i == current, 13)
		b.pressed.connect(func() -> void:
			on_pick.call(i)
			_rebuild_content())
		flow.add_child(b)


func _slider(label: String, min_v: float, max_v: float, step: float, value: float,
		suffix: String, on_change: Callable) -> void:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	_content.add_child(row)
	var top := HBoxContainer.new()
	row.add_child(top)
	var name_label := UITheme.make_label(label, 14)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(name_label)
	var value_label := UITheme.make_label(_format_value(value, suffix), 14, UITheme.ACCENT)
	top.add_child(value_label)
	var slider := HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step
	slider.value = value
	slider.custom_minimum_size = Vector2(0, 26)
	slider.value_changed.connect(func(v: float) -> void:
		value_label.text = _format_value(v, suffix)
		on_change.call(v))
	row.add_child(slider)


func _format_value(v: float, suffix: String) -> String:
	var text := "%.0f" % v if absf(v) >= 10.0 or is_equal_approx(v, roundf(v)) else "%.1f" % v
	return text + suffix


func _apply() -> void:
	if _apply_timer != null:
		_apply_timer.stop()
	_apply_now()


func _apply_debounced() -> void:
	if _apply_timer != null:
		_apply_timer.start()


func _apply_now() -> void:
	if vehicle != null:
		vehicle.tuning = _tuning
		vehicle.apply_tuning(_tuning)
	_refresh_stats()
	GameState.save_game()


func _refresh_stats() -> void:
	if _stats == null:
		return
	var spec := CarSpecs.get_spec(_tuning.car_id)
	var power: float = float(spec["power_kw"]) * _tuning.power_multiplier()
	var torque: float = float(spec["torque_nm"]) * _tuning.torque_multiplier()
	var mass: float = float(spec["mass_kg"])
	var top: float = float(spec["top_speed_kmh"]) * _tuning.top_speed_scale()
	var grip: float = _tuning.grip_scale()
	var zero: float = clampf(0.7 * (mass / maxf(power, 40.0)) / maxf(grip, 0.7), 2.2, 16.0)
	_stats.text = "%s\n%.0f kW  ·  %.0f Nm  ·  %.0f kg\n0–100 km/h est. %.1f s  ·  %.0f km/h top\nGrip ×%.2f  ·  grip limit %.2f g" % [
		str(spec["name"]), power, torque, mass, zero, top, grip, grip * 0.98]
	var lines := _tuning.summary_lines()
	_summary.text = "\n".join(lines)
