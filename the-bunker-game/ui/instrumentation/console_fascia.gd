extends RefCounted
## Approved B2.1 procedural artwork and logical geometry.
## The host owns layout, interaction and retained CanvasItem invalidation.
## Draw only on a local mouse-transparent backing, not the live station model.
const P = preload("res://ui/palettes.gd")
const HEIGHT := 108.0
const ALERT_HEIGHT := 38.0
const STATUS_TOP := 44.0
const STATUS_HEIGHT := 18.0
const MARGIN := 8.0
const ACTIVITY_GAP := 5.0
const NOTICE_INSET := 4.0
const KEY_BOTTOM := 5.0

static func alert_top(fascia_top: float, status_top: float) -> float:
	return fascia_top + (status_top - fascia_top - ALERT_HEIGHT) * 0.5

# Activity right edge and status top are supplied in the backing's coordinates.
static func status_rect(activity_right: float, status_top: float, right_edge: float) -> Rect2:
	var x := activity_right + ACTIVITY_GAP
	return Rect2(x, status_top, maxf(0.0, right_edge - x), STATUS_HEIGHT)

static func draw_plate(target: CanvasItem, rect: Rect2, palette_id: String) -> void:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	var panel := P.color(palette_id, "panel")
	var face := P.color(palette_id, "panel_alt")
	target.draw_rect(rect, panel.lerp(face, 0.45))
	# Strong upper boundary; physical screen edge closes the assembly.
	# No side or bottom enclosing rule and no extra key-bank frame.
	var top := rect.position + Vector2(0, 0.5)
	target.draw_line(top, Vector2(rect.end.x, top.y), P.color(palette_id, "border_bright"))

# Single shallow inset and lower highlight; no additional perimeter stroke.
# The alert display uses a two-pixel lip and a restrained top shadow.
# The narrow middle status display uses a one-pixel lip without top shadow.
static func draw_recess(target: CanvasItem, rect: Rect2, palette_id: String, lip: float, top_shadow: bool = false) -> void:
	if rect.size.x <= lip * 2.0 or rect.size.y <= lip * 2.0:
		return
	var bg := P.color(palette_id, "background")
	target.draw_rect(rect, P.color(palette_id, "panel"))
	var inset := rect.grow(-lip)
	target.draw_rect(inset, bg)
	if top_shadow:
		target.draw_line(inset.position, Vector2(inset.end.x, inset.position.y), bg.darkened(0.35))
	target.draw_line(Vector2(inset.position.x, inset.end.y), inset.end, P.color(palette_id, "border_bright"))

# Shallow native status commands use identical artwork in both hosts.
static func style_status_command(button: Button, id: String, accelerated: bool = false) -> void:
	var roles := {"normal": ["panel", "border"], "hover": ["panel_alt", "border_bright"],
		"pressed": ["active_bg", "accent"], "hover_pressed": ["active_bg", "accent"],
		"disabled": ["background", "border"]}
	for mode in roles:
		var style := P.style(id, roles[mode][0], roles[mode][1])
		# A steady selected-rate treatment, not an alarm or held press.
		# Preserve native hover/press/disabled styles and identical metrics.
		if accelerated and mode in ["normal", "hover"]:
			style.bg_color = style.bg_color.lerp(P.color(id, "active_bg"), 0.65)
			style.border_color = P.color(id, "border_bright").lerp(P.color(id, "accent"), 0.35)
		style.content_margin_top = 0
		style.content_margin_bottom = 0
		style.content_margin_left = 5
		style.content_margin_right = 5
		button.add_theme_stylebox_override(mode, style)
