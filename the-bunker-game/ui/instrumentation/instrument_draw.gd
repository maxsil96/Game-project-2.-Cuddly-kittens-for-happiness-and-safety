extends RefCounted
## Palette-aware native CanvasItem drawing primitives. No input or simulation ownership.
const P = preload("res://ui/palettes.gd")

# Full-size workshop cap: reference specimens 44 px (momentary), 56 px (lamp).
# The caller owns hit geometry, state and redraw scheduling.
static func draw_button(target: CanvasItem, rect: Rect2, caption: String, palette_id: String, font: Font, fs: int, mode: int, lamp: bool = false, indicator_on: bool = false, focused: bool = false, base_transform: Transform2D = Transform2D.IDENTITY) -> void:
	var extent := rect.size
	if extent.x < 16.0 or extent.y < 16.0:
		return
	target.draw_set_transform_matrix(base_transform * Transform2D(0.0, rect.position))
	var depressed := mode == BaseButton.DRAW_PRESSED or mode == BaseButton.DRAW_HOVER_PRESSED
	var unavailable := mode == BaseButton.DRAW_DISABLED
	var bg := P.color(palette_id, "background")
	var rim := P.color(palette_id, "border")
	var light := P.color(palette_id, "border_bright")
	var dark := bg.darkened(0.55)
	var face := P.color(palette_id, "panel_alt")
	if mode == BaseButton.DRAW_HOVER or mode == BaseButton.DRAW_HOVER_PRESSED:
		face = P.color(palette_id, "active_bg")
	if unavailable:
		face = bg.lerp(face, 0.4)
		light = rim
	var outer := Rect2(Vector2(0.5, 0.5), extent - Vector2.ONE)
	# Owner-selected refined button geometry (former B).
	var recess := outer.grow(-3.0)
	var cap := recess.grow(-3.0)
	var bevel := 2.0
	if depressed:
		cap.position.y += 1.0
		cap.size.y -= 1.0
	face = face.lerp(bg, 0.12 if depressed else 0.04)
	target.draw_rect(outer, bg)
	target.draw_rect(outer, rim, false, 1.0)
	target.draw_rect(recess, dark)
	target.draw_rect(recess, rim, false, 1.0)
	target.draw_rect(cap, face)
	var hi := dark if depressed else light
	var lo := light if depressed else dark
	target.draw_line(cap.position, Vector2(cap.end.x, cap.position.y), hi, bevel)
	target.draw_line(cap.position, Vector2(cap.position.x, cap.end.y), hi, bevel)
	target.draw_line(Vector2(cap.position.x, cap.end.y), cap.end, lo, bevel)
	target.draw_line(Vector2(cap.end.x, cap.position.y), cap.end, lo, bevel)
	var inner := cap.grow(-2.0)
	target.draw_rect(inner, face.lerp(rim, 0.35), false, 1.0)
	var ink := P.color(palette_id, "muted" if unavailable else "text_bright")
	var label_area := cap
	if lamp:
		# Dedicated top lamp gutter; text is centered in the remaining area.
		var lamp_width := 38.0
		var lamp_rect := Rect2(Vector2(cap.get_center().x - lamp_width * 0.5, cap.position.y + 4.0), Vector2(lamp_width, 4.0))
		var lamp_color := P.color(palette_id, "accent") if indicator_on else face.lerp(rim, 0.23)
		target.draw_rect(lamp_rect.grow(2.0), dark)
		target.draw_rect(lamp_rect.grow(1.0), rim, false, 1.0)
		target.draw_rect(lamp_rect, lamp_color)
		if indicator_on:
			target.draw_line(lamp_rect.position + Vector2(1, 0), Vector2(lamp_rect.end.x - 1, lamp_rect.position.y), lamp_color.lightened(0.35))
		label_area.position.y += 13.0
		label_area.size.y -= 15.0
	var baseline := label_area.position.y + (label_area.size.y - font.get_height(fs)) * 0.5 + font.get_ascent(fs)
	target.draw_string(font, Vector2(0, baseline), caption, HORIZONTAL_ALIGNMENT_CENTER, extent.x, fs, ink)
	if focused:
		target.draw_rect(outer.grow(-2.0), P.color(palette_id, "accent"), false, 1.0)
	target.draw_set_transform_matrix(base_transform)

# Compact shell command cap; separate from 44/56 px full-size geometry.
# Optional side shoulders are reserved for the maintenance-specific motif.
# The lamp is an explicit observed state, never inferred from pointer feedback.
static func draw_compact_button(target: CanvasItem, rect: Rect2, caption: String, palette_id: String, font: Font, fs: int, mode: int, second_line: String = "", lamp: bool = false, indicator_on: bool = false, shoulders: float = 0.0) -> void:
	if rect.size.x < 32 or rect.size.y < 28:
		return
	var unavailable := mode == BaseButton.DRAW_DISABLED
	var down := mode == BaseButton.DRAW_PRESSED or mode == BaseButton.DRAW_HOVER_PRESSED
	var hot := mode == BaseButton.DRAW_HOVER or mode == BaseButton.DRAW_HOVER_PRESSED
	var bg := P.color(palette_id, "background")
	var edge := P.color(palette_id, "border")
	var light := edge if unavailable else P.color(palette_id, "border_bright")
	var dark := bg.darkened(0.35)
	var face := P.color(palette_id, "active_bg" if hot else "panel_alt")
	if unavailable:
		face = bg.lerp(face, 0.4)
	elif down:
		face = face.lerp(bg, 0.18)
	target.draw_rect(rect, bg)
	target.draw_rect(rect, edge, false)
	var cap := rect.grow(-3.0)
	cap.position.x += shoulders
	cap.size.x -= 2.0 * shoulders
	if down:
		cap.position.y += 1.0
		cap.size.y -= 1.0
	target.draw_rect(cap, face)
	var hi := dark if down else light
	var lo := light if down else dark
	target.draw_line(cap.position, Vector2(cap.end.x, cap.position.y), hi)
	target.draw_line(cap.position, Vector2(cap.position.x, cap.end.y), hi)
	target.draw_line(Vector2(cap.position.x, cap.end.y), cap.end, lo)
	target.draw_line(Vector2(cap.end.x, cap.position.y), cap.end, lo)
	var label_area := cap.grow(-2.0)
	if lamp:
		var lens := Rect2(Vector2(cap.get_center().x - 14.0, cap.position.y + 2.0), Vector2(28, 3))
		target.draw_rect(lens.grow(1.0), dark)
		target.draw_rect(lens, P.color(palette_id, "accent") if indicator_on and not unavailable else face.lerp(edge, 0.3))
		label_area.position.y += 6.0
		label_area.size.y -= 6.0
	var ink := P.color(palette_id, "muted" if unavailable else "text_bright")
	var baseline := label_area.get_center().y - font.get_height(fs) * 0.5 + font.get_ascent(fs)
	if second_line.is_empty():
		target.draw_string(font, Vector2(label_area.position.x, baseline), caption, HORIZONTAL_ALIGNMENT_CENTER, label_area.size.x, fs, ink)
	else:
		var pitch := float(fs + 1)
		target.draw_string(font, Vector2(label_area.position.x, baseline - pitch * 0.5), caption, HORIZONTAL_ALIGNMENT_CENTER, label_area.size.x, fs, ink)
		target.draw_string(font, Vector2(label_area.position.x, baseline + pitch * 0.5), second_line, HORIZONTAL_ALIGNMENT_CENTER, label_area.size.x, fs, ink)

static func draw_centered_label(target: CanvasItem, rect: Rect2, legend: String, ink: Color, fs: int = 14) -> void:
	var font := P.technical_font()
	var baseline := rect.position.y + (rect.size.y - font.get_height(fs)) * 0.5 + font.get_ascent(fs)
	target.draw_string(font, Vector2(rect.position.x, baseline), legend, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, fs, ink)

static func draw_annunciator(target: CanvasItem, rect: Rect2, legend: String, palette_id: String, role: String, fs: int = 14) -> void:
	var bg := P.color(palette_id, "background")
	target.draw_rect(rect, P.color(palette_id, "border"), false, 1.0)
	var socket := rect.grow(-3.0)
	target.draw_rect(socket, bg.darkened(0.4))
	var lens_rect := socket.grow(-2.0)
	var on := role != ""
	var face := P.color(palette_id, role) if on else P.color(palette_id, "panel_alt")
	var ink := P.color(palette_id, "muted")
	if on:
		ink = Color("#101810") if face.get_luminance() > 0.35 else Color("#fff9eb")
	target.draw_rect(lens_rect, face)
	target.draw_line(lens_rect.position + Vector2(2, 2), Vector2(lens_rect.end.x - 2, lens_rect.position.y + 2), face.lightened(0.35) if on else P.color(palette_id, "border").lerp(face, 0.65), 2.0)
	draw_centered_label(target, lens_rect, legend, ink, fs)

# value is normalized 0..1; unknown telemetry leaves all segments unlit.
static func draw_capacity(target: CanvasItem, track: Rect2, fraction: float, palette_id: String, known: bool = true, count: int = 20) -> void:
	if count <= 0 or track.size.x <= 0.0 or track.size.y <= 0.0:
		return
	var pitch := track.size.x / float(count)
	var filled := roundi(clampf(fraction, 0.0, 1.0) * count) if known else 0
	var on := P.color(palette_id, "accent")
	var off := P.color(palette_id, "panel_alt")
	var edge := P.color(palette_id, "border")
	for j in range(count):
		var segment := Rect2(track.position + Vector2(j * pitch, 0), Vector2(maxf(0.0, pitch - 2.0), track.size.y))
		target.draw_rect(segment, on if j < filled else off)
		target.draw_rect(segment, edge, false, 1.0)

# Signed fraction -1..1, centered zero. Unknown telemetry leaves track empty.
static func draw_bipolar(target: CanvasItem, track: Rect2, fraction: float, palette_id: String, known: bool = true) -> void:
	target.draw_rect(track, P.color(palette_id, "panel_alt"))
	target.draw_rect(track, P.color(palette_id, "border"), false, 1.0)
	var mid := track.get_center().x
	if known:
		var delta := clampf(fraction, -1.0, 1.0) * track.size.x * 0.5
		target.draw_rect(Rect2(minf(mid, mid + delta), track.position.y + 2, absf(delta), maxf(0.0, track.size.y - 4.0)), P.color(palette_id, "accent"))
	target.draw_line(Vector2(mid, track.position.y - 4), Vector2(mid, track.end.y + 4), P.color(palette_id, "text_bright"))
