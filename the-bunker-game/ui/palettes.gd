extends RefCounted
## Station display palettes and shared technical type; no external runtime dependency.
const IDS = ["phosphor", "amber", "spacecraft_blue", "avionics_white"]
const NAMES = ["PHOSPHOR GREEN", "TERMINAL AMBER", "SPACECRAFT BLUE", "AVIONICS WHITE"]
const COLORS = {
	"phosphor": {"alert_warning":"#ff7770", "alert_caution":"#e4b254", "alert_advisory":"#a1c3d8", "background":"#080e0c", "panel":"#0c1511", "panel_alt":"#14231e", "border":"#315a49", "border_bright":"#63977a", "text":"#a9d6b7", "text_bright":"#d7f4df", "muted":"#89a595", "accent":"#7ed69a", "warning":"#d5a34e", "active_bg":"#244b38"},
	"amber": {"alert_warning":"#ff7770", "alert_caution":"#ffb850", "alert_advisory":"#a1c3d8", "background":"#0e0b08", "panel":"#15110b", "panel_alt":"#2a1d10", "border":"#70502a", "border_bright":"#bd8740", "text":"#e2b878", "text_bright":"#ffe0a3", "muted":"#b18d5c", "accent":"#ffbd58", "warning":"#ef7951", "active_bg":"#573719"},
	"spacecraft_blue": {"alert_warning":"#ff7770", "alert_caution":"#ffb850", "alert_advisory":"#c6d7e2", "background":"#080f17", "panel":"#0b1722", "panel_alt":"#112b40", "border":"#28516b", "border_bright":"#4b8db8", "text":"#91bbd2", "text_bright":"#d6f0ff", "muted":"#819eaf", "accent":"#62bce8", "warning":"#d7a45b", "active_bg":"#173b55"},
	"avionics_white": {"alert_warning":"#b32329", "alert_caution":"#93470b", "alert_advisory":"#375e7a", "background":"#e8edf0", "panel":"#f4f6f7", "panel_alt":"#dce4e8", "border":"#a5b3bb", "border_bright":"#637b88", "text":"#45545d", "text_bright":"#1c2b33", "muted":"#526670", "accent":"#187c91", "warning":"#93470b", "active_bg":"#d2e3e8"}
}

static func color(id: String, role: String) -> Color:
	return Color.html(COLORS[id][role])

# Read-only after initialization: consumers share the font and its glyph caches.
static var _technical_font: SystemFont

static func technical_font() -> SystemFont:
	if _technical_font == null:
		_technical_font = SystemFont.new()
		_technical_font.font_names = PackedStringArray(["Cascadia Mono", "Consolas", "DejaVu Sans Mono", "Liberation Mono", "Courier New", "monospace"])
	return _technical_font

static func style(id: String, fill: String, border: String) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color(id, fill)
	box.border_color = color(id, border)
	box.set_border_width_all(1)
	box.content_margin_left = 8
	box.content_margin_right = 8
	box.content_margin_top = 4
	box.content_margin_bottom = 4
	return box

static func make_theme(id: String) -> Theme:
	var result := Theme.new()
	result.default_font = technical_font()
	result.default_font_size = 15
	result.set_color("font_color", "Label", color(id, "text"))
	result.set_color("font_color", "Button", color(id, "text_bright"))
	result.set_color("font_hover_color", "Button", color(id, "text_bright"))
	result.set_color("font_pressed_color", "Button", color(id, "text_bright"))
	result.set_color("font_disabled_color", "Button", color(id, "muted"))
	result.set_stylebox("normal", "Button", style(id, "panel", "border"))
	result.set_stylebox("hover", "Button", style(id, "panel_alt", "border_bright"))
	result.set_stylebox("pressed", "Button", style(id, "active_bg", "accent"))
	result.set_stylebox("disabled", "Button", style(id, "background", "border"))
	result.set_stylebox("panel", "PanelContainer", style(id, "panel", "border"))
	return result
