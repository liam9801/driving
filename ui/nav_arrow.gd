class_name NavArrow
extends Control
## The big turn arrow on the GPS card. Drawn rather than typed so it does not
## depend on an arrow glyph existing in the device font.

var turn: int = 0  # -1 left, 0 straight on, 1 right


func _ready() -> void:
	custom_minimum_size = Vector2(48, 48)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var c := size * 0.5
	var col: Color = UITheme.ACCENT_COOL
	var angle := 0.0
	if turn > 0:
		angle = PI * 0.5
	elif turn < 0:
		angle = -PI * 0.5
	draw_set_transform(c, angle, Vector2.ONE)
	draw_line(Vector2(0, 15), Vector2(0, -7), col, 6.0, true)
	draw_colored_polygon(PackedVector2Array([
		Vector2(0, -19), Vector2(11, -3), Vector2(-11, -3),
	]), col)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
