class_name Minimap
extends MapCanvas
## Corner minimap: follows the car, north-up, with the GPS route and shop
## markers. Tapping it opens the full address map.

var _frame: Panel


func _ready() -> void:
	super()
	interactable = false
	show_labels = false
	zoom = 0.55
	follow_player = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(240, 240)
	_frame = Panel.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.06, 0.08, 0.55)
	style.set_corner_radius_all(18)
	style.border_color = Color(1, 1, 1, 0.16)
	style.set_border_width_all(2)
	style.shadow_color = Color(0, 0, 0, 0.4)
	style.shadow_size = 8
	_frame.add_theme_stylebox_override("panel", style)
	_frame.show_behind_parent = true
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_frame)


func _draw() -> void:
	var rounded := StyleBoxFlat.new()
	rounded.bg_color = Color(0.04, 0.06, 0.08, 0.92)
	rounded.set_corner_radius_all(18)
	draw_style_box(rounded, Rect2(Vector2.ZERO, size))
	super()
	var border := StyleBoxFlat.new()
	border.draw_center = false
	border.border_color = Color(1, 1, 1, 0.18)
	border.set_border_width_all(2)
	border.set_corner_radius_all(18)
	draw_style_box(border, Rect2(Vector2.ZERO, size))
	# North indicator
	var compass := Vector2(size.x - 22, 20)
	draw_circle(compass, 11.0, Color(0.05, 0.08, 0.1, 0.85))
	draw_line(compass + Vector2(0, 6), compass + Vector2(0, -7), Color(0.98, 0.72, 0.24), 3.0)
	draw_string(UITheme.font(), compass + Vector2(-5, -9), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 11,
		Color(0.98, 0.72, 0.24))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			tapped.emit(player_pos)
			accept_event()
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if not st.pressed:
			tapped.emit(player_pos)
			accept_event()
