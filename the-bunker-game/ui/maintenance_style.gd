extends RefCounted
## Shared palette-aware maintenance framing. No timers or animated redraws.
const Palettes = preload("res://ui/palettes.gd")

enum CapEdge { NONE, LEFT, RIGHT }

# Pure geometry construction. Owners may retain the result for an unchanged
# rectangle; no palette-specific state or unbounded shared cache.
static func striped_cap_polygons(rect: Rect2) -> Array[PackedVector2Array]:
	var polygons: Array[PackedVector2Array] = []
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return polygons
	# Filled diagonal bands with vertical ends, not stroked segments with
	# perpendicular end caps. Clip the bands to the cap's actual rectangle.
	var bounds := PackedVector2Array([
		rect.position, Vector2(rect.end.x, rect.position.y),
		rect.end, Vector2(rect.position.x, rect.end.y)])
	const PITCH := 5
	const BAND := 2.8
	for y in range(-ceili(rect.size.x + BAND), ceili(rect.size.y), PITCH):
		var start := rect.position + Vector2(0, y)
		var slope := Vector2(rect.size.x, rect.size.x)
		var band := PackedVector2Array([
			start, start + slope, start + slope + Vector2(0, BAND),
			start + Vector2(0, BAND)])
		for clipped in Geometry2D.intersect_polygons(band, bounds):
			if clipped.size() >= 3:
				polygons.append(clipped)
	return polygons

static func striped_cap(canvas: Control, rect: Rect2, palette: String, enabled: bool = true, inner_edge: int = CapEdge.NONE, polygons: Array[PackedVector2Array] = []) -> void:
	var ink := Palettes.color(palette, "border_bright" if enabled else "border")
	canvas.draw_rect(rect, Palettes.color(palette, "background"))
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	var bands := striped_cap_polygons(rect) if polygons.is_empty() else polygons
	for band in bands:
		canvas.draw_colored_polygon(band, ink)
	# The main button supplies the other three edges; only the edge
	# adjacent to the caption needs its own divider.
	if inner_edge != CapEdge.NONE:
		var x := rect.position.x if inner_edge == CapEdge.LEFT else rect.end.x
		canvas.draw_line(Vector2(x, rect.position.y), Vector2(x, rect.end.y), ink, 1.0)

static func recessed(canvas: Control, rect: Rect2, palette: String, enabled: bool, engaged: bool, hovered: bool = false) -> void:
	var hot := enabled and hovered
	var border := Palettes.color(palette, "text_bright" if hot else ("border_bright" if enabled else "border"))
	var fill := Palettes.color(palette, "active_bg" if hot and not engaged else ("panel_alt" if engaged else "panel"))
	canvas.draw_rect(rect, fill)
	canvas.draw_rect(rect, border, false)
	if engaged:
		var shadow := Palettes.color(palette, "background")
		canvas.draw_line(rect.position + Vector2(1, 1), Vector2(rect.end.x - 1, rect.position.y + 1), shadow, 2.0)
		canvas.draw_line(rect.position + Vector2(1, 1), Vector2(rect.position.x + 1, rect.end.y - 1), shadow, 2.0)

# Maintenance action keys: complete outer frame and an inner U-shaped
# frame with its lower long edge open. The same geometry remains readable
# when disabled; do not imply that an unimplemented command is available.
static func action_button(canvas: Control, rect: Rect2, palette: String, enabled: bool, engaged: bool = false, hovered: bool = false) -> void:
	recessed(canvas, rect, palette, enabled, engaged, hovered)
	if rect.size.x <= 8.0 or rect.size.y <= 8.0:
		return
	var inner := rect.grow(-3.0)
	var ink := Palettes.color(palette, "text_bright" if enabled and hovered else ("border_bright" if enabled else "border"))
	var outline := PackedVector2Array([
		Vector2(inner.position.x, inner.end.y), inner.position,
		Vector2(inner.end.x, inner.position.y), inner.end])
	canvas.draw_polyline(outline, ink, 1.0)
