class_name UITheme
extends RefCounted
## Shared look for every panel in the game: Port Melbourne's dusk palette
## (deep bay blue, sand, signal amber) with rounded, high-contrast panels that
## stay readable on an iPad in daylight.

const BG := Color(0.043, 0.062, 0.082, 0.94)
const PANEL := Color(0.075, 0.1, 0.13, 0.96)
const PANEL_SOFT := Color(0.11, 0.145, 0.18, 0.92)
const ACCENT := Color(0.98, 0.72, 0.24)
const ACCENT_COOL := Color(0.28, 0.82, 1.0)
const TEXT := Color(0.95, 0.965, 0.98)
const MUTED := Color(0.62, 0.69, 0.75)
const DANGER := Color(0.95, 0.35, 0.3)
const SUCCESS := Color(0.35, 0.86, 0.5)
const BORDER := Color(1, 1, 1, 0.12)

const RADIUS := 14


static func font() -> Font:
	return ThemeDB.fallback_font


static func panel_style(bg: Color = PANEL, border: Color = BORDER, radius: int = RADIUS) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(1)
	s.content_margin_left = 16
	s.content_margin_right = 16
	s.content_margin_top = 12
	s.content_margin_bottom = 12
	s.shadow_color = Color(0, 0, 0, 0.35)
	s.shadow_size = 10
	s.shadow_offset = Vector2(0, 6)
	return s


static func button_style(bg: Color, radius: int = 10, border: Color = Color(1, 1, 1, 0.1)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(1)
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 10
	s.content_margin_bottom = 10
	return s


static func make_label(text: String, size: int = 18, colour: Color = TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", colour)
	l.add_theme_font_override("font", font())
	return l


static func make_button(text: String, size: int = 17, accent: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_font_override("font", font())
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", Color(1, 1, 1))
	b.add_theme_color_override("font_pressed_color", Color(0.95, 0.95, 0.95))
	var bg := ACCENT.darkened(0.55) if accent else PANEL_SOFT
	b.add_theme_stylebox_override("normal", button_style(bg))
	b.add_theme_stylebox_override("hover", button_style(bg.lightened(0.12)))
	b.add_theme_stylebox_override("pressed", button_style(ACCENT.darkened(0.35) if accent else bg.darkened(0.2)))
	b.add_theme_stylebox_override("disabled", button_style(bg.darkened(0.35)))
	return b


static func make_toggle(text: String, on: bool, size: int = 15) -> Button:
	var b := make_button(text, size)
	style_toggle(b, on)
	return b


static func style_toggle(b: Button, on: bool) -> void:
	var bg := ACCENT.darkened(0.45) if on else PANEL_SOFT
	b.add_theme_stylebox_override("normal", button_style(bg, 10,
		ACCENT if on else Color(1, 1, 1, 0.1)))
	b.add_theme_color_override("font_color", Color(0.08, 0.08, 0.09) if on else TEXT)


static func make_panel(bg: Color = PANEL) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", panel_style(bg))
	return p


static func separator() -> ColorRect:
	var r := ColorRect.new()
	r.color = Color(1, 1, 1, 0.1)
	r.custom_minimum_size = Vector2(0, 1)
	return r
