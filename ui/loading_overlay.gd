class_name LoadingOverlay
extends Control
## Boot screen: shows what the suburb generator is doing while it streams the
## 4,838 real buildings into chunked meshes.

var _bar: ProgressBar
var _label: Label
var _title: Label
var _fade: Tween


func _ready() -> void:
	anchors_preset = Control.PRESET_FULL_RECT
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color(0.035, 0.05, 0.068, 1.0)
	bg.anchors_preset = Control.PRESET_FULL_RECT
	add_child(bg)

	var center := VBoxContainer.new()
	center.anchors_preset = Control.PRESET_CENTER
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.custom_minimum_size = Vector2(620, 0)
	center.position = Vector2(0, 0)
	center.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	center.add_theme_constant_override("separation", 14)
	add_child(center)

	_title = UITheme.make_label("PORT MELBOURNE 3207", 44, UITheme.TEXT)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(_title)
	var sub := UITheme.make_label("Bay Street · Station Pier · Beacon Cove", 17, UITheme.MUTED)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(sub)

	_bar = ProgressBar.new()
	_bar.min_value = 0.0
	_bar.max_value = 1.0
	_bar.value = 0.0
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(620, 10)
	var bg_style := StyleBoxFlat.new()
	bg_style.bg_color = Color(1, 1, 1, 0.08)
	bg_style.set_corner_radius_all(6)
	var fill := StyleBoxFlat.new()
	fill.bg_color = UITheme.ACCENT
	fill.set_corner_radius_all(6)
	_bar.add_theme_stylebox_override("background", bg_style)
	_bar.add_theme_stylebox_override("fill", fill)
	center.add_child(_bar)

	_label = UITheme.make_label("Reading survey data…", 16, UITheme.MUTED)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(_label)
	modulate.a = 1.0


func set_progress(fraction: float, label: String) -> void:
	if _bar == null:
		return
	_bar.value = clampf(fraction, 0.0, 1.0)
	_label.text = label


func finish() -> void:
	if _fade != null and _fade.is_valid():
		_fade.kill()
	_fade = create_tween()
	_fade.tween_property(self, "modulate:a", 0.0, 0.55)
	_fade.tween_callback(func() -> void:
		visible = false
		queue_free())
