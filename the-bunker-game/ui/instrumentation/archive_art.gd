extends RefCounted
## Shared approved ARCHIVE artwork. No record model, layout or input ownership.
const P = preload("res://ui/palettes.gd")

static func plate(canvas: CanvasItem, rect: Rect2, palette: String) -> void:
	var ink := P.color(palette, "border")
	canvas.draw_rect(rect, P.color(palette, "panel").lerp(P.color(palette, "panel_alt"), 0.45))
	canvas.draw_line(rect.position, Vector2(rect.end.x, rect.position.y), ink)
	canvas.draw_line(Vector2(rect.position.x, rect.end.y - 1), rect.end - Vector2(0, 1), ink)

static func screen(canvas: CanvasItem, rect: Rect2, palette: String) -> void:
	if rect.size.x <= 12 or rect.size.y <= 12:
		return
	var background := P.color(palette, "background")
	var plate_color := P.color(palette, "panel").lerp(P.color(palette, "panel_alt"), 0.45)
	var edge := plate_color.lerp(P.color(palette, "border_bright"), 0.50)
	var shadow := plate_color.lerp(P.color(palette, "text_bright") if palette == "avionics_white" else background, 0.42)
	var inner := rect.grow(-6)
	canvas.draw_rect(rect, P.color(palette, "border"))
	canvas.draw_rect(rect.grow(-1), plate_color)
	canvas.draw_rect(rect.grow(-2), P.color(palette, "panel_alt"))
	canvas.draw_rect(rect.grow(-4), shadow)
	canvas.draw_rect(Rect2(rect.position + Vector2(5, rect.size.y - 5), Vector2(rect.size.x - 10, 1)), edge)
	canvas.draw_rect(inner, background)
	canvas.draw_rect(Rect2(inner.position, Vector2(inner.size.x, 2)), shadow.lerp(background, 0.45))

# Cartridge A, authored in a 46 x 90 logical slot. The caller owns native
# hit geometry and the actual category/count/selection inputs.
static func cartridge(canvas: CanvasItem, rect: Rect2, palette: String, title: String, code: String, count: int, unread: int, selected: bool, hover: bool, pressed: bool) -> void:
	cartridge_skin(canvas, rect, palette, selected or hover, pressed)
	cartridge_foreground(canvas, rect, palette, title, code, count, unread, selected)

# Ordered native skin prefix; the selection stripe and lettering remain live.
static func cartridge_skin(canvas: CanvasItem, rect: Rect2, palette: String, highlighted: bool, pressed: bool) -> void:
	var scale_factor := rect.size / Vector2(46, 90)
	var face := P.color(palette, "active_bg" if highlighted else "panel_alt")
	if pressed:
		face = P.color(palette, "panel")
	var border := P.color(palette, "border")
	var bright_border := P.color(palette, "border_bright")
	var background := P.color(palette, "background")
	canvas.draw_set_transform(rect.position, 0.0, scale_factor)
	var outline := PackedVector2Array([Vector2(1,1), Vector2(40,1), Vector2(45,6), Vector2(45,89), Vector2(1,89)])
	canvas.draw_colored_polygon(outline, face)
	canvas.draw_polyline(PackedVector2Array([Vector2(1,89), Vector2(1,1), Vector2(40,1), Vector2(45,6), Vector2(45,89), Vector2(1,89)]), bright_border if highlighted else border)
	canvas.draw_rect(Rect2(3, 3, 2, 84), bright_border)
	canvas.draw_rect(Rect2(8, 8, 31, 57), background)
	canvas.draw_rect(Rect2(8, 8, 31, 57), border, false)
	canvas.draw_line(Vector2(9,64), Vector2(38,64), bright_border)
	canvas.draw_rect(Rect2(8, 69, 31, 11), background)
	canvas.draw_line(Vector2(9,84), Vector2(37,84), border)
	canvas.draw_line(Vector2(9,86), Vector2(37,86), border)
	canvas.draw_set_transform(Vector2.ZERO)

static func cartridge_foreground(canvas: CanvasItem, rect: Rect2, palette: String, title: String, code: String, count: int, unread: int, selected: bool) -> void:
	var scale_factor := rect.size / Vector2(46, 90)
	var mark := "%02d%s" % [count, "*" if unread > 0 else ""]
	var accent := P.color(palette, "accent")
	canvas.draw_set_transform(rect.position, 0.0, scale_factor)
	if selected:
		canvas.draw_rect(Rect2(1, 2, 3, 85), accent)
	var font := P.technical_font()
	var ink := P.color(palette, "text_bright")
	canvas.draw_set_transform(rect.position + Vector2(33, 63) * scale_factor, -PI * 0.5, scale_factor)
	canvas.draw_string(font, Vector2.ZERO, title, HORIZONTAL_ALIGNMENT_CENTER, 54, 10, ink)
	canvas.draw_set_transform(rect.position + Vector2(19, 63) * scale_factor, -PI * 0.5, scale_factor)
	canvas.draw_string(font, Vector2.ZERO, code, HORIZONTAL_ALIGNMENT_CENTER, 54, 10, ink)
	canvas.draw_set_transform(rect.position, 0.0, scale_factor)
	canvas.draw_string(font, Vector2(8, 78), mark, HORIZONTAL_ALIGNMENT_CENTER, 31, 10, accent)
	canvas.draw_set_transform(Vector2.ZERO)
