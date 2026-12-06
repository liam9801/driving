class_name AddressMapUI
extends Control
## Full-screen interactive location & address map: search every street, house
## number, pier, reserve and auto shop in Port Melbourne, tap a result or the map
## to set a GPS waypoint, and see the driving route drawn along real streets.

signal closed

var canvas: MapCanvas
var _search: LineEdit
var _results: VBoxContainer
var _detail: Label
var _selected: Dictionary = {}
var _filter: String = "all"
var _vehicle: VehicleController
var _graph: StreetGraph


func setup(graph: StreetGraph, vehicle: VehicleController) -> void:
	_graph = graph
	_vehicle = vehicle
	_build()


func _build() -> void:
	anchors_preset = Control.PRESET_FULL_RECT
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.045, 0.86)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 48)
	margin.add_theme_constant_override("margin_right", 48)
	margin.add_theme_constant_override("margin_top", 36)
	margin.add_theme_constant_override("margin_bottom", 36)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	margin.add_child(root)

	# Header
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 16)
	root.add_child(header)
	var titles := VBoxContainer.new()
	var t1 := UITheme.make_label("PORT MELBOURNE · LOCATION & ADDRESS MAP", 26)
	titles.add_child(t1)
	var t2 := UITheme.make_label(
		"Every real street and house number in 3207 — search, tap, drive there.", 15, UITheme.MUTED)
	titles.add_child(t2)
	header.add_child(titles)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var close_btn := UITheme.make_button("Close  ✕", 17)
	close_btn.pressed.connect(close)
	header.add_child(close_btn)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 16)
	root.add_child(body)

	# Left search panel
	var left := PanelContainer.new()
	left.add_theme_stylebox_override("panel", UITheme.panel_style())
	left.custom_minimum_size = Vector2(430, 0)
	body.add_child(left)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 10)
	left.add_child(lv)

	_search = LineEdit.new()
	_search.placeholder_text = "Search 226 Bay St, Station Pier, tyres…"
	_search.clear_button_enabled = true
	_search.add_theme_font_size_override("font_size", 18)
	_search.add_theme_stylebox_override("normal", UITheme.button_style(Color(0.06, 0.08, 0.1), 10))
	_search.add_theme_stylebox_override("focus", UITheme.button_style(Color(0.08, 0.11, 0.14), 10,
		UITheme.ACCENT_COOL))
	_search.text_changed.connect(_on_search_changed)
	lv.add_child(_search)

	var filters := HBoxContainer.new()
	filters.add_theme_constant_override("separation", 6)
	lv.add_child(filters)
	for pair in [["All", "all"], ["Houses", "address"], ["Streets", "street"],
			["Shops", "shop"], ["Places", "landmark"]]:
		var b := UITheme.make_toggle(str(pair[0]), str(pair[1]) == "all", 14)
		b.pressed.connect(_set_filter.bind(str(pair[1])))
		filters.add_child(b)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lv.add_child(scroll)
	_results = VBoxContainer.new()
	_results.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_results.add_theme_constant_override("separation", 4)
	scroll.add_child(_results)

	lv.add_child(UITheme.separator())
	_detail = UITheme.make_label("Tap a result, or tap the map to drop a waypoint.", 15, UITheme.MUTED)
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lv.add_child(_detail)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	lv.add_child(actions)
	var wp := UITheme.make_button("Set waypoint", 16, true)
	wp.pressed.connect(_set_waypoint_from_selection)
	actions.add_child(wp)
	var drive := UITheme.make_button("Drive here", 16)
	drive.pressed.connect(_drive_to_selection)
	actions.add_child(drive)
	var clear := UITheme.make_button("Clear GPS", 16)
	clear.pressed.connect(func() -> void:
		GameState.clear_waypoint()
		canvas.has_waypoint = false
		canvas.queue_redraw())
	actions.add_child(clear)

	# Map
	var map_panel := PanelContainer.new()
	map_panel.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.03, 0.05, 0.07, 0.98)))
	map_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(map_panel)
	canvas = MapCanvas.new()
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas.custom_minimum_size = Vector2(600, 420)
	canvas.zoom = 0.5
	map_panel.add_child(canvas)
	canvas.tapped.connect(_on_map_tapped)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 22)
	root.add_child(footer)
	for item in [["● Auto shop", UITheme.ACCENT], ["● Waypoint", UITheme.ACCENT_COOL],
			["Drag to pan · pinch or scroll to zoom", UITheme.MUTED]]:
		var l := UITheme.make_label(str(item[0]), 14, item[1] as Color)
		footer.add_child(l)
	var fspacer := Control.new()
	fspacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(fspacer)
	var time_btn := UITheme.make_button("Cycle time of day", 14)
	time_btn.pressed.connect(_cycle_time)
	footer.add_child(time_btn)


func toggle() -> void:
	if visible:
		close()
	else:
		_open()


func _open() -> void:
	visible = true
	GameInput.input_locked = true
	GameInput.reset_touch()
	if _vehicle != null:
		canvas.player_pos = Vector2(_vehicle.global_position.x, _vehicle.global_position.z)
		canvas.player_yaw = _vehicle.global_rotation.y
		canvas.focus_on(canvas.player_pos, maxf(canvas.zoom, 0.6))
	if GameState.has_waypoint:
		canvas.waypoint = Vector2(GameState.waypoint.x, GameState.waypoint.z)
		canvas.has_waypoint = true
		_refresh_route()
	_search.text = ""
	_populate(_default_entries())
	_search.grab_focus()
	canvas.queue_redraw()


func close() -> void:
	visible = false
	GameInput.input_locked = false
	_search.release_focus()
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("toggle_map"):
		close()
		get_viewport().set_input_as_handled()


var _time_index: int = 0


func _cycle_time() -> void:
	var host: Node = get_parent().get_parent()
	if host == null or not host.has_method("set_day_phase"):
		return
	var phases := ["afternoon", "golden", "night", "day"]
	_time_index = (_time_index + 1) % phases.size()
	host.set_day_phase(phases[_time_index])


func _default_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	# The two places players ask for by name: 139 Cruikshank St and MSAC.
	for hit in PortMelbourneData.search("139 Cruikshank", 8):
		if str(hit.get("house", "")) == "139" and str(hit.get("street", "")) == "Cruikshank Street":
			var cruik: Dictionary = hit.duplicate()
			cruik["label"] = "139 Cruikshank St, Port Melbourne"
			out.append(cruik)
			break
	var msac := _find_landmark("Melbourne Sports and Aquatic Centre")
	if not msac.is_empty():
		var m: Dictionary = msac.duplicate()
		m["label"] = "MSAC — Aughtie Dr, Albert Park"
		m["kind"] = "landmark"
		out.append(m)
	for shop in PortMelbourneData.auto_shops():
		var d: Dictionary = shop.duplicate()
		d["label"] = "%s — %s" % [shop["name"], shop["address"]]
		d["kind"] = "shop"
		out.append(d)
	for name in ["Station Pier", "Princes Pier", "Port Melbourne Beach", "JL Murphy Reserve",
			"North Port Oval", "Beacon Cove", "Port Melbourne Town Hall", "Garden City Reserve"]:
		var lm := _find_landmark(name)
		if not lm.is_empty():
			var e: Dictionary = lm.duplicate()
			e["label"] = "%s — %s" % [lm["name"], _kind_label(str(lm["kind"]))]
			e["kind"] = "landmark"
			out.append(e)
	return out


func _find_landmark(name: String) -> Dictionary:
	for lm in PortMelbourneData.landmarks():
		if str(lm["name"]) == name:
			return lm
	for lm in PortMelbourneData.landmarks():
		if str(lm["name"]).to_lower().contains(name.to_lower()):
			return lm
	return {}


func _kind_label(kind: String) -> String:
	match kind:
		"pier", "breakwater":
			return "Pier"
		"park", "pitch":
			return "Reserve"
		"beach":
			return "Beach"
		"marina":
			return "Marina"
		"historic":
			return "Heritage"
		_:
			return kind.capitalize()


func _set_filter(kind: String) -> void:
	_filter = kind
	_on_search_changed(_search.text)


func _on_search_changed(text: String) -> void:
	var entries: Array[Dictionary] = []
	if text.strip_edges().length() >= 1:
		entries = PortMelbourneData.search(text, 60)
		if text.to_lower().contains("msac"):
			var msac := _find_landmark("Melbourne Sports and Aquatic Centre")
			if not msac.is_empty():
				var m: Dictionary = msac.duplicate()
				m["label"] = "MSAC — Aughtie Dr, Albert Park"
				m["kind"] = "landmark"
				entries.push_front(m)
	else:
		entries = _default_entries()
	_populate(entries)


func _populate(entries: Array[Dictionary]) -> void:
	for child in _results.get_children():
		child.queue_free()
	var shown := 0
	for e in entries:
		var kind := str(e.get("kind", "address"))
		if _filter != "all" and kind != _filter:
			continue
		if shown >= 70:
			break
		var label := str(e.get("label", ""))
		if label.is_empty():
			continue
		var btn := UITheme.make_button(label, 15)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.add_theme_color_override("font_color", _kind_colour(kind))
		btn.pressed.connect(_select_entry.bind(e))
		_results.add_child(btn)
		shown += 1
	if shown == 0:
		var none := UITheme.make_label("No matches. Try “Bay St”, “226”, or “pier”.", 15, UITheme.MUTED)
		none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_results.add_child(none)


func _kind_colour(kind: String) -> Color:
	match kind:
		"shop":
			return UITheme.ACCENT
		"landmark":
			return UITheme.ACCENT_COOL
		"street":
			return Color(0.8, 0.86, 0.92)
		_:
			return UITheme.TEXT


func _select_entry(entry: Dictionary) -> void:
	_selected = entry
	canvas.selected = entry
	var pos: Vector2 = entry.get("pos", Vector2.ZERO)
	canvas.focus_on(pos, maxf(canvas.zoom, 1.1))
	var kind := _kind_label(str(entry.get("kind", "address")))
	_detail.text = "%s\n%s · %d m from you" % [
		str(entry.get("label", "")), kind,
		int(pos.distance_to(canvas.player_pos))]


func _on_map_tapped(world_pos: Vector2) -> void:
	# Snap to the nearest searchable place within 40 m, else use the tap.
	var best: Dictionary = {}
	var best_d := 40.0 * 40.0
	for entry in PortMelbourneData.addresses():
		var pos: Vector2 = entry["pos"]
		var d := pos.distance_squared_to(world_pos)
		if d < best_d:
			best_d = d
			best = entry
	for shop in PortMelbourneData.auto_shops():
		var d2: float = (shop["pos"] as Vector2).distance_squared_to(world_pos)
		if d2 < best_d:
			best_d = d2
			best = shop
			var copy: Dictionary = shop.duplicate()
			copy["label"] = "%s — %s" % [shop["name"], shop["address"]]
			copy["kind"] = "shop"
			best = copy
	if not best.is_empty():
		_select_entry(best)
	else:
		_selected = {"label": "Dropped pin", "pos": world_pos, "kind": "pin"}
		canvas.selected = _selected
		_detail.text = "Dropped pin at %d, %d" % [int(world_pos.x), int(world_pos.y)]


func _set_waypoint_from_selection() -> void:
	if _selected.is_empty():
		_detail.text = "Pick a result or tap the map first."
		return
	var pos: Vector2 = _selected.get("pos", Vector2.ZERO)
	var label := str(_selected.get("label", "Waypoint"))
	GameState.set_waypoint(Vector3(pos.x, 0.0, pos.y), label)
	canvas.waypoint = pos
	canvas.has_waypoint = true
	_refresh_route()
	canvas.queue_redraw()


func _drive_to_selection() -> void:
	if _selected.is_empty() or _vehicle == null:
		return
	var pos: Vector2 = _selected.get("pos", Vector2.ZERO)
	_set_waypoint_from_selection()
	var snapped := PortMelbourneData.nearest_street_point(pos)
	_vehicle.respawn(Vector3(snapped.x, 0.5, snapped.y), _vehicle.global_rotation.y)
	close()


func _refresh_route() -> void:
	if _graph == null or _vehicle == null or not GameState.has_waypoint:
		return
	var from := _vehicle.global_position
	var to := GameState.waypoint
	canvas.route = _graph.route(from, to)
	canvas.queue_redraw()
