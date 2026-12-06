class_name MapCanvas
extends Control
## Shared map view: draws the baked suburb texture plus live overlays (route,
## waypoint, auto shops, the player arrow) and handles pan, wheel and pinch zoom.

signal tapped(world_pos: Vector2)
signal selection_changed(entry: Dictionary)

const MIN_ZOOM := 0.1
const MAX_ZOOM := 3.0

var center: Vector2 = Vector2(0.0, 300.0)
var zoom: float = 0.42
var show_labels: bool = true
var show_player: bool = true
var interactable: bool = true
var player_pos: Vector2 = Vector2.ZERO
var player_yaw: float = 0.0
var route: PackedVector3Array = PackedVector3Array()
var waypoint: Vector2 = Vector2.ZERO
var has_waypoint: bool = false
var shops: Array[Dictionary] = []
var selected: Dictionary = {}
## Next turn fed by the GPS, drawn as a chevron on the minimap.
var has_next_turn: bool = false
var next_turn: Vector2 = Vector2.ZERO
var next_turn_dir: int = 0
var follow_player: bool = false

var _texture: ImageTexture
var _dragging := false
var _drag_start := Vector2.ZERO
var _center_start := Vector2.ZERO
var _pinch_distance := 0.0
var _touches: Dictionary = {}


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP if interactable else Control.MOUSE_FILTER_IGNORE
	_texture = MapBake.texture()
	shops = PortMelbourneData.auto_shops()
	set_process(false)


func _process(_delta: float) -> void:
	if follow_player:
		center = player_pos
		queue_redraw()


func set_follow_player(on: bool) -> void:
	follow_player = on
	set_process(on)


func world_to_screen(p: Vector2) -> Vector2:
	return (p - center) * zoom + size * 0.5


func screen_to_world(p: Vector2) -> Vector2:
	return (p - size * 0.5) / zoom + center


func focus_on(p: Vector2, new_zoom: float = -1.0) -> void:
	center = p
	if new_zoom > 0.0:
		zoom = clampf(new_zoom, MIN_ZOOM, MAX_ZOOM)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.07, 0.09))
	if _texture == null:
		_texture = MapBake.texture()
	var map_rect := MapBake.map_rect()
	var top_left := world_to_screen(map_rect.position)
	var bottom_right := world_to_screen(map_rect.position + map_rect.size)
	draw_texture_rect(_texture, Rect2(top_left, bottom_right - top_left), false)

	# Route
	if route.size() > 1:
		var pts := PackedVector2Array()
		for p in route:
			pts.append(world_to_screen(Vector2(p.x, p.z)))
		draw_polyline(pts, Color(0.2, 0.85, 1.0, 0.85), clampf(zoom * 7.0, 2.0, 7.0), true)
		draw_polyline(pts, Color(1, 1, 1, 0.35), clampf(zoom * 2.0, 1.0, 2.0), true)

	# Auto shops
	for shop in shops:
		var p: Vector2 = world_to_screen(shop["pos"] as Vector2)
		var accent: Color = shop["accent"]
		draw_circle(p, clampf(zoom * 22.0, 5.0, 12.0), Color(0, 0, 0, 0.45))
		draw_circle(p, clampf(zoom * 16.0, 4.0, 9.0), accent)
		draw_arc(p, clampf(zoom * 16.0, 4.0, 9.0), 0, TAU, 16, Color(1, 1, 1, 0.8), 1.0, true)
		if show_labels and zoom > 0.5:
			_draw_label(p + Vector2(12, 5), str(shop["name"]), accent.lightened(0.3), 13)

	# Waypoint
	if has_waypoint:
		var wp := world_to_screen(waypoint)
		draw_circle(wp, 9.0, Color(0.1, 0.5, 0.7, 0.5))
		draw_circle(wp, 5.0, Color(0.35, 0.95, 1.0))
		draw_arc(wp, 14.0, 0, TAU, 24, Color(0.35, 0.95, 1.0, 0.6), 2.0, true)

	# Next turn chevron
	if has_next_turn:
		var tp := world_to_screen(next_turn)
		draw_circle(tp, 9.0, Color(0.03, 0.09, 0.13, 0.85))
		var angle := 0.0
		if next_turn_dir > 0:
			angle = PI * 0.5
		elif next_turn_dir < 0:
			angle = -PI * 0.5
		draw_set_transform(tp, angle, Vector2.ONE)
		draw_line(Vector2(0, 5), Vector2(0, -4), Color(0.45, 0.95, 1.0), 2.5, true)
		draw_colored_polygon(PackedVector2Array([
			Vector2(0, -8), Vector2(4.5, -1), Vector2(-4.5, -1),
		]), Color(0.45, 0.95, 1.0))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Selected entry
	if not selected.is_empty() and selected.has("pos"):
		var sp := world_to_screen(selected["pos"] as Vector2)
		draw_arc(sp, 11.0, 0, TAU, 20, UITheme.ACCENT, 2.5, true)

	# Player arrow
	if show_player:
		var pp := world_to_screen(player_pos)
		var dir := Vector2(-sin(player_yaw), -cos(player_yaw))
		var side := Vector2(dir.y, -dir.x)
		var tri := PackedVector2Array([
			pp + dir * 13.0,
			pp - dir * 8.0 + side * 8.0,
			pp - dir * 3.0,
			pp - dir * 8.0 - side * 8.0,
		])
		draw_colored_polygon(tri, Color(0.98, 0.72, 0.24))
		draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[3], tri[0]]),
			Color(0.1, 0.1, 0.12), 1.5, true)

	if show_labels and zoom > 1.05:
		_street_labels()


func _street_labels() -> void:
	var drawn := 0
	for entry in PortMelbourneData.addresses():
		if str(entry["kind"]) != "street":
			continue
		var p: Vector2 = world_to_screen(entry["pos"] as Vector2)
		if p.x < 0 or p.y < 0 or p.x > size.x or p.y > size.y:
			continue
		_draw_label(p, str(entry["short"]), Color(0.75, 0.82, 0.88), 12)
		drawn += 1
		if drawn > 80:
			break


func _draw_label(at: Vector2, text: String, colour: Color, size_px: int) -> void:
	var font := UITheme.font()
	draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, 4,
		Color(0.02, 0.03, 0.04, 0.9))
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, colour)


# ------------------------------------------------------------------ interaction

func _gui_input(event: InputEvent) -> void:
	if not interactable:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at(mb.position, 1.18)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at(mb.position, 1.0 / 1.18)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_dragging = true
				_drag_start = mb.position
				_center_start = center
			else:
				_dragging = false
				if mb.position.distance_to(_drag_start) < 8.0:
					tapped.emit(screen_to_world(mb.position))
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		center = _center_start - (mm.position - _drag_start) / zoom
		queue_redraw()
		accept_event()
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_touches[st.index] = st.position
			if _touches.size() == 1:
				_drag_start = st.position
				_center_start = center
			elif _touches.size() == 2:
				_pinch_distance = _pinch_span()
		else:
			_touches.erase(st.index)
			if _touches.is_empty() and st.position.distance_to(_drag_start) < 14.0:
				tapped.emit(screen_to_world(st.position))
			_pinch_distance = 0.0
		accept_event()
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		_touches[sd.index] = sd.position
		if _touches.size() == 1:
			center = _center_start - (sd.position - _drag_start) / zoom
			queue_redraw()
		elif _touches.size() == 2:
			var span := _pinch_span()
			if _pinch_distance > 1.0 and span > 1.0:
				var mid := _pinch_mid()
				_zoom_at(mid, span / _pinch_distance)
			_pinch_distance = span
		accept_event()


func _pinch_span() -> float:
	var points: Array = _touches.values()
	if points.size() < 2:
		return 0.0
	return (points[0] as Vector2).distance_to(points[1] as Vector2)


func _pinch_mid() -> Vector2:
	var points: Array = _touches.values()
	if points.size() < 2:
		return size * 0.5
	return ((points[0] as Vector2) + (points[1] as Vector2)) * 0.5


func _zoom_at(screen_point: Vector2, factor: float) -> void:
	var before := screen_to_world(screen_point)
	zoom = clampf(zoom * factor, MIN_ZOOM, MAX_ZOOM)
	var after := screen_to_world(screen_point)
	center += before - after
	queue_redraw()
