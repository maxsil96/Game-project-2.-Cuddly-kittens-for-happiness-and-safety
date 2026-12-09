extends RefCounted
## Shared semantic lettering for native CanvasItems. Call within _draw;
## coordinates are baseline anchors. Callers with custom draw transforms
## must pass their current base_transform, which is restored before return.
const P = preload("res://ui/palettes.gd")

# Seven-segment masks: top, upper right, lower right, bottom,
# lower left, upper left, middle. No font or texture dependency.
const DIGIT_MASKS := [63, 6, 91, 79, 102, 109, 125, 7, 127, 111]

static func _numeric_char(ch: String) -> bool:
	return ch.length() == 1 and ch.unicode_at(0) >= 48 and ch.unicode_at(0) <= 57

static func _segment_char(ch: String) -> bool:
	return _numeric_char(ch) or ch in [".", ":", "/", "+", "-"]

static func _segment_width(ch: String, pixels: int) -> float:
	if ch == "." or ch == ":":
		return maxf(2.0, roundf(pixels * 0.25))
	return maxf(5.0, roundf(pixels * 0.64))

# Compact glyphs are authored in integer screen-pixel geometry rather than
# independently rounded logical edges. Equal-sized digits therefore have
# equal bar dimensions even at different fractional canvas origins.
static func compact_digit_metrics(pixels: int, scale: Vector2) -> Vector3i:
	var pitch := maxi(4, roundi(_segment_width("0",pixels)*scale.x))
	var width := clampi(roundi((_segment_width("0",pixels)-1.0)*scale.x),3,pitch-1)
	var height := maxi(5,roundi(maxf(7.0,float(pixels-1))*scale.y))
	return Vector3i(width,height,clampi(roundi(minf(scale.x,scale.y)),1,mini(width-2,floori(float(height-1)/3.0))))

static func compact_digit_bar(index: int, metrics: Vector3i) -> Rect2i:
	var w := metrics.x
	var h := metrics.y
	var t := metrics.z
	var mid := floori(float(h-t)*0.5)
	match index:
		0: return Rect2i(0,0,w,t)
		1: return Rect2i(w-t,t,t,mid-t)
		2: return Rect2i(w-t,mid+t,t,h-mid-2*t)
		3: return Rect2i(0,h-t,w,t)
		4: return Rect2i(0,mid+t,t,h-mid-2*t)
		5: return Rect2i(0,t,t,mid-t)
		_: return Rect2i(0,mid,w,t)

static func _compact_glyph(target: CanvasItem, at: Vector2, ch: String, pixels: int, ink: Color, screen: Transform2D) -> void:
	var scale := Vector2(screen.x.x,screen.y.y)
	var metrics := compact_digit_metrics(pixels,scale)
	# Snap the origin once; all bars use the same integer relative geometry.
	var pixel_origin := (screen * at).round() - Vector2(0,metrics.y)
	var origin := (pixel_origin-screen.origin)/scale
	if _numeric_char(ch):
		var mask: int = DIGIT_MASKS[int(ch)]
		for index in range(7):
			if mask & (1 << index):
				var bar := compact_digit_bar(index,metrics)
				target.draw_rect(Rect2(origin+Vector2(bar.position)/scale,Vector2(bar.size)/scale),ink)
	elif ch == "." or ch == ":":
		var dot := Vector2.ONE*metrics.z
		if ch == ".":
			target.draw_rect(Rect2(origin+Vector2(0,metrics.y-metrics.z)/scale,dot/scale),ink)
		else:
			for y in [0.3,0.7]:
				target.draw_rect(Rect2(origin+Vector2(0,floorf(metrics.y*y))/scale,dot/scale),ink)
	elif ch == "/":
		target.draw_line(origin+Vector2(metrics.x-1,1)/scale,origin+Vector2(0,metrics.y-1)/scale,ink,1.0/minf(scale.x,scale.y))
	else:
		var bar := compact_digit_bar(6,metrics)
		target.draw_rect(Rect2(origin+Vector2(bar.position)/scale,Vector2(bar.size)/scale),ink)
		if ch == "+":
			target.draw_rect(Rect2(origin+Vector2(floorf(float(metrics.x-metrics.z)*0.5),maxf(0.0,float(bar.position.y-2)))/scale,Vector2(metrics.z,minf(5.0,float(metrics.y)))/scale),ink)

static func _glyph(target: CanvasItem, at: Vector2, ch: String, pixels: int, ink: Color) -> void:
	var pitch := _segment_width(ch, pixels)
	var h := maxf(7.0, float(pixels - 1))
	var w := pitch - 1.0
	var t := 1.0 if pixels < 14 else 2.0
	var p := at - Vector2(0, h)
	if _numeric_char(ch):
		var mid := floorf(h * 0.5)
		var upper := maxf(1.0, mid - t)
		var lower := maxf(1.0, h - mid - t)
		# Emit only the lit bars in the original painter order; no array per digit.
		var horizontal := maxf(1.0, w - 2 * t)
		var mask: int = DIGIT_MASKS[int(ch)]
		if mask & 1:
			target.draw_rect(Rect2(p + Vector2(t, 0), Vector2(horizontal, t)), ink)
		if mask & 2:
			target.draw_rect(Rect2(p + Vector2(w - t, t), Vector2(t, upper)), ink)
		if mask & 4:
			target.draw_rect(Rect2(p + Vector2(w - t, mid), Vector2(t, lower)), ink)
		if mask & 8:
			target.draw_rect(Rect2(p + Vector2(t, h - t), Vector2(horizontal, t)), ink)
		if mask & 16:
			target.draw_rect(Rect2(p + Vector2(0, mid), Vector2(t, lower)), ink)
		if mask & 32:
			target.draw_rect(Rect2(p + Vector2(0, t), Vector2(t, upper)), ink)
		if mask & 64:
			target.draw_rect(Rect2(p + Vector2(t, mid - floorf(t * 0.5)), Vector2(horizontal, t)), ink)
	elif ch == ".":
		target.draw_rect(Rect2(at - Vector2(0, t), Vector2(t, t)), ink)
	elif ch == ":":
		for y in [0.3, 0.7]:
			target.draw_rect(Rect2(p + Vector2(0, floorf(h * y)), Vector2(t, t)), ink)
	elif ch == "/":
		target.draw_line(p + Vector2(w - 1, 1), p + Vector2(0, h - 1), ink, 1.0)
	else:
		target.draw_rect(Rect2(p + Vector2(0, floorf(h * 0.5)), Vector2(w, t)), ink)
		if ch == "+":
			target.draw_rect(Rect2(p + Vector2(floorf(w * 0.5), floorf(h * 0.5) - 2), Vector2(t, 5)), ink)

# Call only on formatted numeric readouts, never on arbitrary labels or IDs.
static func _runs(value: String, pixels: int, role: String) -> Array:
	var result: Array = []
	var unit_start := value.find(" kW")
	var value_role := "text_bright" if role == "text" else role
	for index in range(value.length()):
		var ch := value.substr(index, 1)
		var suffix := unit_start >= 0 and index >= unit_start
		var is_glyph := _segment_char(ch) and not suffix
		var fs := pixels
		var ink_role := value_role
		if suffix:
			fs = maxi(9, pixels - 1)
			if role in ["text", "text_bright", "muted"]:
				ink_role = "muted"
		if not is_glyph and not _segment_char(ch) and ch != " " and (unit_start < 0 or index < unit_start):
			ink_role = "muted" if role in ["text", "text_bright"] else role
		# Coalesce ordinary text runs for normal font spacing.
		if not is_glyph and not result.is_empty():
			var last: Dictionary = result.back()
			if not last.segment and last.pixels == fs and last.role == ink_role:
				last.text += ch
				continue
		result.append({"text": ch, "pixels": fs, "role": ink_role, "segment": is_glyph})
	return result

static func _run_width(run: Dictionary) -> float:
	if run.segment:
		return _segment_width(run.text, run.pixels)
	return P.technical_font().get_string_size(run.text, HORIZONTAL_ALIGNMENT_LEFT, -1, run.pixels).x

static func draw_label(target: CanvasItem, at: Vector2, value: String, palette_id: String, pixels: int = 11, role: String = "text", alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var font := P.technical_font()
	var width := 0.0 if alignment == HORIZONTAL_ALIGNMENT_LEFT else font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	target.draw_string(font, at - Vector2(_offset(width, alignment), 0), value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, P.color(palette_id, role))

static func _offset(width: float, alignment: HorizontalAlignment) -> float:
	if alignment == HORIZONTAL_ALIGNMENT_RIGHT:
		return width
	if alignment == HORIZONTAL_ALIGNMENT_CENTER:
		return width * 0.5
	return 0.0

# Measured layout is exposed for fit checks and retained renderers.
static func layout_readout(value: String, pixels: int, role: String, width: float, conventional: bool = false) -> Dictionary:
	if conventional or "—" in value or value == "--" or value == "-- / NO DATA":
		var fs := pixels
		var text_width := P.technical_font().get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		while text_width > width and fs > 9:
			fs -= 1
			text_width = P.technical_font().get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		return {"runs": [{"text": value, "pixels": fs, "role": "muted" if not conventional else role, "segment": false, "advance": text_width}], "width": text_width, "fit": minf(1.0, maxf(0.0, width) / maxf(1.0, text_width))}
	var fs := pixels
	var runs := _runs(value, fs, role)
	var measured := 0.0
	while true:
		measured = 0.0
		for run in runs:
			var advance := _run_width(run)
			run["advance"] = advance
			measured += advance
		if measured <= width or fs <= 9:
			break
		fs -= 1
		runs = _runs(value, fs, role)
	return {"runs": runs, "width": measured, "fit": minf(1.0, maxf(0.0, width) / maxf(1.0, measured))}

# Explicit semantic fields: [text, "text"/"number"/"status", palette role].
# Identifiers and printed lettering must never be passed as numeric fields.
# Reuses the prepared readout replay path, including the status marker.
static func layout_fields(fields: Array, pixels: int, width: float) -> Dictionary:
	var fs := pixels
	var runs: Array = []
	var measured := 0.0
	while true:
		runs = []
		measured = 0.0
		for field in fields:
			var value: String = field[0]
			var kind: String = field[1]
			var role: String = field[2]
			if value.is_empty():
				continue
			if kind == "number":
				var numeric := layout_readout(value, fs, role, 100000.0)
				runs.append_array(numeric.runs)
				measured += float(numeric.width)
			else:
				var legend := "[" + value + "]" if kind == "status" else value
				var advance := P.technical_font().get_string_size(legend, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				runs.append({"text":legend, "pixels":fs, "role":role, "segment":false, "advance":advance})
				measured += advance
				if kind == "status":
					runs.append({"text":"", "pixels":fs, "role":role, "segment":false, "marker":true, "advance":8.0})
					measured += 8.0
		if measured <= width or fs <= 9:
			break
		fs -= 1
	return {"runs":runs, "width":measured, "fit":minf(1.0,maxf(0.0,width)/maxf(1.0,measured))}

# A paired readout must have one size and one fit, not independently
# resized DEL/REQ rows. Preserve a common numeric origin and glyph metrics.
static func layout_field_lines(lines: Array, pixels: int, width: float) -> Array:
	var fs := pixels
	var layouts: Array = []
	var widest := 0.0
	while true:
		layouts = []
		widest = 0.0
		for fields in lines:
			var layout := layout_fields(fields,fs,100000.0)
			layouts.append(layout)
			widest = maxf(widest,float(layout.width))
		if widest <= width or fs <= 9:
			break
		fs -= 1
	var fit := minf(1.0,maxf(0.0,width)/maxf(1.0,widest))
	for layout in layouts:
		layout.fit = fit
	return layouts

# conventional is an explicit field-level legibility exception.
static func draw_readout(target: CanvasItem, at: Vector2, value: String, palette_id: String, pixels: int = 11, role: String = "text", width: float = 100.0, alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_RIGHT, conventional: bool = false, base_transform: Transform2D = Transform2D.IDENTITY) -> void:
	if width <= 0.0:
		return
	draw_prepared_readout(target, at, layout_readout(value, pixels, role, width, conventional), palette_id, alignment, base_transform)

# Optional caller-owned current layout. Replace when formatted value, font
# size, role, available width or fallback choice changes. No shared cache.
# Retaining layout avoids repeated shaping/measurement, not draw submission.
static func draw_prepared_readout(target: CanvasItem, at: Vector2, layout: Dictionary, palette_id: String, alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_RIGHT, base_transform: Transform2D = Transform2D.IDENTITY) -> void:
	var fit: float = layout.fit
	if fit <= 0.0:
		return
	var origin := at - Vector2(_offset(float(layout.width) * fit, alignment), 0.0)
	var draw_transform := base_transform * Transform2D(0.0, Vector2(fit, 1.0), 0.0, origin)
	target.draw_set_transform_matrix(draw_transform)
	# Screen transform includes the viewport's presentation scaling. Only
	# use the pixel grid for positive, axis-aligned compact readouts.
	var screen := target.get_screen_transform() * draw_transform
	var snap_compact := absf(screen.x.y) < 0.00001 and absf(screen.y.x) < 0.00001 and screen.x.x >= 0.65 and screen.y.y >= 0.65
	var x := 0.0
	var font := P.technical_font()
	var last_role := ""
	var ink := Color.TRANSPARENT
	for run in layout.runs:
		var next_role: String = run.role
		if next_role != last_role:
			ink = P.color(palette_id, next_role)
			last_role = next_role
		if run.get("marker", false):
			target.draw_rect(Rect2(x+4.0,-6,4,5),ink)
		elif run.segment:
			if snap_compact and int(run.pixels) < 14:
				_compact_glyph(target, Vector2(x,0),run.text,run.pixels,ink,screen)
			else:
				_glyph(target, Vector2(x, 0), run.text, run.pixels, ink)
		else:
			target.draw_string(font, Vector2(x, 0), run.text, HORIZONTAL_ALIGNMENT_LEFT, -1, run.pixels, ink)
		x += float(run.advance)
	target.draw_set_transform_matrix(base_transform)

# Approved default is brackets and a trailing marker. Flags support workshop
# comparisons, not a second production style convention.
static func draw_status(target: CanvasItem, at: Vector2, value: String, palette_id: String, pixels: int = 10, role: String = "muted", width: float = 100.0, alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, brackets: bool = true, marker: bool = true, base_transform: Transform2D = Transform2D.IDENTITY) -> void:
	if width <= 0.0:
		return
	var legend := "[" + value + "]" if brackets else value
	var marker_width := 8.0 if marker else 0.0
	var fs := pixels
	var length := P.technical_font().get_string_size(legend, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	while length + marker_width > width and fs > 9:
		fs -= 1
		length = P.technical_font().get_string_size(legend, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var fit := minf(1.0, width / maxf(1.0, length + marker_width))
	var origin := at - Vector2(_offset((length + marker_width) * fit, alignment), 0)
	target.draw_set_transform_matrix(base_transform * Transform2D(0.0, Vector2(fit, 1.0), 0.0, origin))
	target.draw_string(P.technical_font(), Vector2.ZERO, legend, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, P.color(palette_id, role))
	if marker:
		target.draw_rect(Rect2(length + 4.0, -6, 4, 5), P.color(palette_id, role))
	target.draw_set_transform_matrix(base_transform)
