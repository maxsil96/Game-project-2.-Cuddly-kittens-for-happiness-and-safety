extends RefCounted
## Color values copied from the DFCD-MFD reference; no runtime dependency.
const IDS = ["phosphor", "amber", "spacecraft_blue", "avionics_white"]
const NAMES = ["PHOSPHOR GREEN", "TERMINAL AMBER", "SPACECRAFT BLUE", "AVIONICS WHITE"]
const COLORS = {
	"phosphor": {"background":"#0a1110", "panel":"#101b18", "panel_alt":"#14231e", "border":"#315a49", "border_bright":"#63977a", "text":"#a9d6b7", "text_bright":"#d7f4df", "muted":"#658574", "accent":"#7ed69a", "warning":"#d5a34e", "active_bg":"#244b38"},
	"amber": {"background":"#120e09", "panel":"#20170d", "panel_alt":"#2a1d10", "border":"#70502a", "border_bright":"#bd8740", "text":"#e2b878", "text_bright":"#ffe0a3", "muted":"#a27a49", "accent":"#ffbd58", "warning":"#ef7951", "active_bg":"#573719"},
	"spacecraft_blue": {"background":"#071421", "panel":"#0d2030", "panel_alt":"#112b40", "border":"#28516b", "border_bright":"#4b8db8", "text":"#91bbd2", "text_bright":"#d6f0ff", "muted":"#547c93", "accent":"#62bce8", "warning":"#d7a45b", "active_bg":"#173b55"},
	"avionics_white": {"background":"#e8edf0", "panel":"#f4f6f7", "panel_alt":"#dce4e8", "border":"#a5b3bb", "border_bright":"#637b88", "text":"#45545d", "text_bright":"#1c2b33", "muted":"#71818a", "accent":"#187c91", "warning":"#b66a25", "active_bg":"#d2e3e8"}
}

static func color(id: String, role: String) -> Color:
	return Color.html(COLORS[id][role])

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
	result.default_font_size = 16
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
