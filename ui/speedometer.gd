class_name Speedometer
extends Control
## Analog + digital cluster: 0–260 km/h sweep, redline arc, gear and RPM.

var kmh: float = 0.0
var gear: int = 1
var rpm: float = 900.0
var redline: float = 6800.0
var speed_limit: int = 50
var gear_text: String = "1"

const START := deg_to_rad(135.0)
const SWEEP := deg_to_rad(270.0)
const MAX_SPEED := 260.0


func _ready() -> void:
	custom_minimum_size = Vector2(260, 260)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_values(p_kmh: float, p_gear: int, p_rpm: float, p_limit: int = 50,
		p_gear_text: String = "") -> void:
	kmh = p_kmh
	gear = p_gear
	rpm = p_rpm
	speed_limit = p_limit
	gear_text = p_gear_text if not p_gear_text.is_empty() else str(gear)
	queue_redraw()


func _draw() -> void:
	var centre := size * 0.5
	var radius: float = minf(size.x, size.y) * 0.5 - 8.0
	# Dial background
	draw_circle(centre, radius, Color(0.04, 0.06, 0.08, 0.8))
	draw_arc(centre, radius, 0, TAU, 64, Color(1, 1, 1, 0.12), 2.0, true)
	# Speed arc
	var speed_frac: float = clampf(absf(kmh) / MAX_SPEED, 0.0, 1.0)
	draw_arc(centre, radius - 14.0, START, START + SWEEP, 64, Color(1, 1, 1, 0.08), 10.0, true)
	var money := UITheme.ACCENT.lerp(UITheme.DANGER, clampf((absf(kmh) - 110.0) / 100.0, 0.0, 1.0))
	draw_arc(centre, radius - 14.0, START, START + SWEEP * speed_frac, 64, money, 10.0, true)
	# Tick marks + labels
	for i in 14:
		var frac: float = float(i) / 13.0
		var ang: float = START + SWEEP * frac
		var dir := Vector2(cos(ang), sin(ang))
		var outer: Vector2 = centre + dir * (radius - 26.0)
		var inner: Vector2 = centre + dir * (radius - (36.0 if i % 2 == 0 else 32.0))
		draw_line(inner, outer, Color(1, 1, 1, 0.45 if i % 2 == 0 else 0.22), 2.0)
		if i % 2 == 0:
			var label_pos: Vector2 = centre + dir * (radius - 52.0)
			var speed_label := str(int(frac * MAX_SPEED))
			var f := UITheme.font()
			draw_string(f, label_pos + Vector2(-9, 5), speed_label, HORIZONTAL_ALIGNMENT_LEFT, -1,
				11, Color(1, 1, 1, 0.55))
	# Redline arc for RPM
	var rpm_frac: float = clampf(rpm / redline, 0.0, 1.0)
	draw_arc(centre, radius - 6.0, START, START + SWEEP * rpm_frac, 48,
		Color(0.35, 0.85, 1.0, 0.85) if rpm < redline * 0.92 else UITheme.DANGER, 3.0, true)
	# Needle
	var needle_ang: float = START + SWEEP * speed_frac
	var needle_dir := Vector2(cos(needle_ang), sin(needle_ang))
	draw_line(centre, centre + needle_dir * (radius - 40.0), money, 3.0, true)
	draw_circle(centre, 6.0, money)
	# Digital speed
	var font := UITheme.font()
	var speed_text := str(int(round(absf(kmh))))
	draw_string(font, centre + Vector2(-28, 44), speed_text, HORIZONTAL_ALIGNMENT_LEFT, 60, 44,
		UITheme.TEXT)
	draw_string(font, centre + Vector2(-26, 62), "km/h", HORIZONTAL_ALIGNMENT_LEFT, -1, 12,
		UITheme.MUTED)
	# Gear badge
	draw_circle(centre + Vector2(0, -40), 17.0, Color(0.08, 0.11, 0.14, 0.95))
	draw_arc(centre + Vector2(0, -40), 17.0, 0, TAU, 24, Color(1, 1, 1, 0.2), 1.5, true)
	draw_string(font, centre + Vector2(-7, -33), gear_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20,
		UITheme.ACCENT)
	# Speed limit sign
	var sign_pos := centre + Vector2(radius - 44.0, radius - 40.0)
	draw_circle(sign_pos, 15.0, Color(0.95, 0.95, 0.92))
	draw_arc(sign_pos, 15.0, 0, TAU, 24, Color(0.78, 0.12, 0.1), 3.0, true)
	draw_string(font, sign_pos + Vector2(-8, 5), str(speed_limit), HORIZONTAL_ALIGNMENT_LEFT, -1,
		14, Color(0.1, 0.1, 0.12))
