class_name GameHUD
extends Control
## Driving HUD: live street name, time of day, GPS card, minimap, instrument
## cluster, toasts, a help card and the workshop proximity prompt.

var vehicle: VehicleController
var traffic: TrafficManager

var minimap: Minimap
var speedo: Speedometer
var _street_label: Label
var _time_label: Label
var _place_label: Label
var _camera_chip: Label
var _gps_card: PanelContainer
var _gps_label: Label
var nav_arrow: NavArrow
var nav_text: Label
var nav_distance: Label
var _toast: Label
var _toast_tween: Tween
var _help: PanelContainer
var _impact: ColorRect
var _shop_prompt: PanelContainer
var _tick: float = 0.0
var _driving_visible: bool = true


func setup(p_vehicle: VehicleController, p_traffic: TrafficManager) -> void:
	vehicle = p_vehicle
	traffic = p_traffic
	_build()


func _build() -> void:
	anchors_preset = Control.PRESET_FULL_RECT
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Location card (top left)
	var loc := PanelContainer.new()
	loc.add_theme_stylebox_override("panel", UITheme.panel_style())
	loc.position = Vector2(28, 24)
	loc.custom_minimum_size = Vector2(330, 0)
	add_child(loc)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 2)
	loc.add_child(lv)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	lv.add_child(top)
	var pin := UITheme.make_label("●", 14, UITheme.ACCENT)
	top.add_child(pin)
	_street_label = UITheme.make_label("Bay Street", 21)
	top.add_child(_street_label)
	_time_label = UITheme.make_label("Port Melbourne 3207 · Golden hour", 13, UITheme.MUTED)
	lv.add_child(_time_label)
	# What you are actually next to: name, address and building type.
	_place_label = UITheme.make_label("", 13, UITheme.ACCENT_COOL)
	_place_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_place_label.custom_minimum_size = Vector2(300, 0)
	lv.add_child(_place_label)

	# Camera chip
	_camera_chip = UITheme.make_label("CHASE", 12, UITheme.ACCENT_COOL)
	_camera_chip.position = Vector2(28, 108)
	add_child(_camera_chip)

	# GPS card (top centre)
	_gps_card = PanelContainer.new()
	_gps_card.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.05, 0.09, 0.12, 0.92)))
	_gps_card.position = Vector2(760, 24)
	_gps_card.custom_minimum_size = Vector2(400, 0)
	_gps_card.visible = false
	add_child(_gps_card)
	var gv := VBoxContainer.new()
	gv.add_theme_constant_override("separation", 2)
	_gps_card.add_child(gv)
	var grow := HBoxContainer.new()
	grow.add_theme_constant_override("separation", 10)
	gv.add_child(grow)
	nav_arrow = NavArrow.new()
	grow.add_child(nav_arrow)
	var gcol := VBoxContainer.new()
	gcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grow.add_child(gcol)
	_gps_label = UITheme.make_label("GPS", 14, UITheme.ACCENT_COOL)
	gcol.add_child(_gps_label)
	nav_text = UITheme.make_label("", 19)
	gcol.add_child(nav_text)
	nav_distance = UITheme.make_label("", 14, UITheme.MUTED)
	gcol.add_child(nav_distance)

	# Minimap (top right)
	minimap = Minimap.new()
	minimap.position = Vector2(1920 - 264, 24)
	minimap.size = Vector2(240, 240)
	minimap.pivot_offset = Vector2(120, 120)
	minimap.tapped.connect(func(_p: Vector2) -> void:
		var host := get_parent().get_parent()
		if host != null and host.has_method("_toggle_map"):
			host.call("_toggle_map"))
	add_child(minimap)

	# Speedometer (bottom right)
	speedo = Speedometer.new()
	speedo.position = Vector2(1920 - 300, 1080 - 300)
	speedo.size = Vector2(270, 270)
	add_child(speedo)

	# Toast
	_toast = UITheme.make_label("", 20, UITheme.TEXT)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.position = Vector2(560, 980)
	_toast.custom_minimum_size = Vector2(800, 0)
	_toast.modulate.a = 0.0
	add_child(_toast)

	# Auto shop prompt
	_shop_prompt = PanelContainer.new()
	_shop_prompt.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.1, 0.09, 0.05, 0.94)))
	_shop_prompt.position = Vector2(700, 820)
	_shop_prompt.custom_minimum_size = Vector2(520, 0)
	_shop_prompt.visible = false
	add_child(_shop_prompt)
	var pl := UITheme.make_label("Drive into the workshop to customise your car", 16, UITheme.ACCENT)
	pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shop_prompt.add_child(pl)

	# Impact vignette
	_impact = ColorRect.new()
	_impact.color = Color(0.8, 0.1, 0.08, 0.0)
	_impact.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_impact.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_impact)

	_build_help()


func _build_help() -> void:
	_help = PanelContainer.new()
	_help.add_theme_stylebox_override("panel", UITheme.panel_style())
	_help.position = Vector2(28, 150)
	_help.custom_minimum_size = Vector2(420, 0)
	_help.visible = false
	add_child(_help)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	_help.add_child(v)
	v.add_child(UITheme.make_label("CONTROLS", 17, UITheme.ACCENT))
	var lines := [
		"W / ↑  throttle        S / ↓  brake & reverse",
		"A D / ← →  steer        Space  handbrake",
		"C  camera (chase · bonnet · interior)",
		"M  address map           L  headlights",
		"Q / .  indicators        R  reset to road",
		"H  toggle this card      E  enter a workshop",
		"Touch: wheel buttons bottom-left, pedals bottom-right",
	]
	for line in lines:
		v.add_child(UITheme.make_label(str(line), 14, UITheme.MUTED))


func _process(delta: float) -> void:
	if vehicle == null:
		return
	_tick += delta
	if _tick > 0.35:
		_tick = 0.0
		var p := vehicle.global_position
		var nm := PortMelbourneData.street_name_at(Vector2(p.x, p.z))
		_street_label.text = nm
		var phase := "Golden hour"
		var host := get_parent().get_parent()
		if host != null and host.get("day") != null:
			var day: DayCycle = host.get("day")
			var h := day.hours
			phase = "Night" if (h >= 20.0 or h < 5.0) else ("Golden hour" if h >= 16.5 else
				("Dawn" if h < 8.0 else "Afternoon"))
			_time_label.text = "Port Melbourne 3207 · %s · %02d:%02d" % [
				phase, int(h), int(fmod(h, 1.0) * 60.0)]
		_update_gps(p)
		_update_shop_prompt(p)
	_camera_chip.text = vehicle.camera_mode_name().to_upper()
	speedo.set_values(vehicle.get_speed_kmh(), vehicle.gear, vehicle.rpm,
		_limit_for_position(), vehicle.gear_label() if vehicle.has_method("gear_label") else str(vehicle.gear))
	minimap.player_pos = Vector2(vehicle.global_position.x, vehicle.global_position.z)
	minimap.player_yaw = vehicle.global_rotation.y
	minimap.has_waypoint = GameState.has_waypoint
	if GameState.has_waypoint:
		minimap.waypoint = Vector2(GameState.waypoint.x, GameState.waypoint.z)
	minimap.queue_redraw()


func _limit_for_position() -> int:
	var p := vehicle.global_position
	var nm := PortMelbourneData.street_name_at(Vector2(p.x, p.z))
	for key in PortMelbourneData.STREET_SPEEDS.keys():
		if str(key) == nm:
			return int(PortMelbourneData.STREET_SPEEDS[key])
	return 50


func _update_gps(p: Vector3) -> void:
	if not GameState.has_waypoint:
		_gps_card.visible = false
		return
	_gps_card.visible = true
	var d := Vector2(GameState.waypoint.x, GameState.waypoint.z).distance_to(Vector2(p.x, p.z))
	_gps_label.text = "GPS  →  %s   ·   %d m" % [GameState.waypoint_label, int(d)]


## GTA-style turn instruction: the arrow, the words, and the distance to the
## corner (or to the destination once the route is straight).
func set_navigation(text: String, distance: float, turn: int, turn_pos: Vector2) -> void:
	if nav_text == null:
		return
	_gps_card.visible = _driving_visible
	nav_text.text = text
	nav_distance.text = "%d m" % int(maxf(0.0, distance))
	nav_arrow.turn = turn
	nav_arrow.queue_redraw()
	minimap.has_next_turn = turn_pos != Vector2.ZERO
	minimap.next_turn = turn_pos
	minimap.next_turn_dir = turn
	minimap.queue_redraw()


func set_route(path: PackedVector3Array) -> void:
	if minimap == null:
		return
	minimap.route = path
	minimap.queue_redraw()


func clear_navigation() -> void:
	if minimap != null:
		minimap.route = PackedVector3Array()
		minimap.has_next_turn = false
		minimap.queue_redraw()
	if nav_text != null:
		nav_text.text = ""
		nav_distance.text = ""
	if _gps_card != null:
		_gps_card.visible = false


func _update_shop_prompt(p: Vector3) -> void:
	if minimap == null:
		return
	var near := ""
	for shop in minimap.shops:
		var sp: Vector2 = shop["pos"]
		if sp.distance_to(Vector2(p.x, p.z)) < 45.0:
			near = str(shop["name"])
			break
	_shop_prompt.visible = not near.is_empty() and _driving_visible
	if not near.is_empty():
		var lbl := _shop_prompt.get_child(0) as Label
		if lbl != null:
			lbl.text = "%s — drive in to customise" % near


## "Sandridge Performance Centre · Shops · 226 Bay St" for the building you are
## beside, or the reserve you are standing in.
func set_place(text: String) -> void:
	if _place_label == null:
		return
	if _place_label.text == text:
		return
	_place_label.text = text
	_place_label.visible = not text.is_empty()


func on_speed(_kmh: float) -> void:
	pass


func show_toast(text: String) -> void:
	if _toast == null:
		return
	_toast.text = text
	_toast.modulate.a = 1.0
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(1.6)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.45)


func flash_impact(strength: float) -> void:
	if _impact == null:
		return
	_impact.color = Color(0.8, 0.12, 0.08, clampf(strength * 0.4, 0.0, 0.45))
	var t := create_tween()
	t.tween_property(_impact, "color:a", 0.0, 0.5)


func toggle_help() -> void:
	_help.visible = not _help.visible


func set_driving_ui_visible(on: bool) -> void:
	_driving_visible = on
	minimap.visible = on
	speedo.visible = on
	_camera_chip.visible = on
	if not on:
		_shop_prompt.visible = false
		_gps_card.visible = false
