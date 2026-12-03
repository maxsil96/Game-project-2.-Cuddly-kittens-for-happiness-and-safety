extends RefCounted
## Shared palette-aware maintenance framing. No timers or animated redraws.
const Palettes = preload("res://ui/palettes.gd")

static func striped_cap(canvas: Control, rect: Rect2, palette: String, enabled: bool = true, framed: bool = false) -> void:
	var ink := Palettes.color(palette, "border_bright" if enabled else "border")
	canvas.draw_rect(rect, Palettes.color(palette, "background"))
	var stripes := rect.grow(-1.0) if framed else rect
	# Clip each diagonal to the end cap without a separate viewport.
	for y in range(-int(stripes.size.x), int(stripes.size.y), 5):
		var a := maxf(0.0, -float(y))
		var b := minf(stripes.size.x, stripes.size.y - float(y))
		if b > a:
			canvas.draw_line(stripes.position + Vector2(a, y + a), stripes.position + Vector2(b, y + b), ink, 2.0)
	if framed:
		canvas.draw_rect(rect, ink, false, 1.0)

static func recessed(canvas: Control, rect: Rect2, palette: String, enabled: bool, engaged: bool) -> void:
	var border := Palettes.color(palette, "border_bright" if enabled else "border")
	var fill := Palettes.color(palette, "panel_alt" if engaged else "panel")
	canvas.draw_rect(rect, fill)
	canvas.draw_rect(rect, border, false)
	if engaged:
		var shadow := Palettes.color(palette, "background")
		canvas.draw_line(rect.position + Vector2(1, 1), Vector2(rect.end.x - 1, rect.position.y + 1), shadow, 2.0)
		canvas.draw_line(rect.position + Vector2(1, 1), Vector2(rect.position.x + 1, rect.end.y - 1), shadow, 2.0)
