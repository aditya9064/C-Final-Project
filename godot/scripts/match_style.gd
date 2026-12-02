extends RefCounted

const PAPER := Color("#eeeedd")
const MUTED := Color("#afbbb8")
const ACCENT := Color("#e5c464")
const INK := Color("#101718ed")

static func panel(background: Color, edge := Color.TRANSPARENT, padding := 12) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = background
	box.border_color = edge
	box.border_width_left = 3 if edge.a > 0 else 0
	box.set_content_margin_all(padding)
	return box

static func label(text: String, size: int, color: Color = PAPER) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", size)
	return l

static func button(text: String, primary := false) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size.y = 38
	b.add_theme_font_size_override("font_size", 15)
	b.add_theme_stylebox_override("normal", panel(ACCENT if primary else Color("#283334"), Color.TRANSPARENT, 9))
	b.add_theme_stylebox_override("hover", panel(Color("#ffe192") if primary else Color("#425150"), ACCENT, 9))
	b.add_theme_stylebox_override("pressed", panel(Color("#c3ad74"), Color.TRANSPARENT, 9))
	if primary:
		for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			b.add_theme_color_override(state, Color("#192022"))
	return b
