extends RefCounted
## Shared semantic lettering for native CanvasItems. Call within _draw;
## coordinates are baseline anchors. Callers with custom draw transforms
## must pass their current base_transform, which is restored before return.
const P = preload("res://ui/palettes.gd")
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
const COMPACT_ATLAS_LIMIT := 8
const COMPACT_GHOST_ALPHA := 0.15
const COMPACT_HALO_EDGE_ALPHA := 0.16
const COMPACT_HALO_CORNER_ALPHA := 0.07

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

# Fixed physical digit cell and integer advances at suitable canvas scales.
# A digit core is emitted as one texture region, not independently
# rasterized thin rectangles. Optional LED halo has its own padded region.
static func compact_pixel_advance(ch: String, pixels: int, scale_x: float) -> int:
	return maxi(1,floori(_segment_width(ch,pixels)*scale_x+0.0001))

static func compact_digit_metrics(pixels: int, scale: Vector2) -> Vector3i:
	var pitch := maxi(4,compact_pixel_advance("0",pixels,scale.x))
	var width := pitch-1
	var height := maxi(5,roundi(maxf(7.0,float(pixels-1))*scale.y))
	return Vector3i(width,height,clampi(roundi(minf(scale.x,scale.y)),1,mini(width-2,floori(float(height-1)/3.0))))

static func compact_digit_bar(index: int, metrics: Vector3i) -> Rect2i:
	var w := metrics.x
	var h := metrics.y
	var t := metrics.z
	var mid := floori(float(h-t)*0.5)
	# Vertical bars meet the horizontal joins, including the top and bottom.
	# In particular, 1 has the same full height and stroke weight as 0.
	match index:
		0: return Rect2i(0,0,w,t)
		1: return Rect2i(w-t,0,t,mid+t)
		2: return Rect2i(w-t,mid,t,h-mid)
		3: return Rect2i(0,h-t,w,t)
		4: return Rect2i(0,mid,t,h-mid)
		5: return Rect2i(0,0,t,mid+t)
		_: return Rect2i(0,mid,w,t)

static func compact_atlas_region(digit: int, metrics: Vector3i, ghosts: bool) -> Rect2i:
	return Rect2i(1+digit*(metrics.x+2),1+(metrics.y+2 if ghosts else 0),metrics.x,metrics.y)

static func compact_halo_region(digit: int, metrics: Vector3i) -> Rect2i:
	return Rect2i(digit*(metrics.x+2),2*(metrics.y+2),metrics.x+2,metrics.y+2)

# CPU-authored alpha masks: unchanged lit core, core with unlit segments,
# and a one-physical-pixel halo derived only from lit pixels.
static func compact_digit_bitmap(metrics: Vector3i) -> Image:
	var bitmap := Image.create_empty(10*(metrics.x+2),3*(metrics.y+2),false,Image.FORMAT_RGBA8)
	bitmap.fill(Color(1,1,1,0))
	for digit in range(10):
		var mask: int = DIGIT_MASKS[digit]
		for ghost_row in [false,true]:
			var cell := compact_atlas_region(digit,metrics,ghost_row)
			if ghost_row:
				for index in range(7):
					var bar := compact_digit_bar(index,metrics)
					bar.position += cell.position
					bitmap.fill_rect(bar,Color(1,1,1,COMPACT_GHOST_ALPHA))
			for index in range(7):
				if mask & (1 << index):
					var bar := compact_digit_bar(index,metrics)
					bar.position += cell.position
					bitmap.fill_rect(bar,Color.WHITE)
		var core := compact_atlas_region(digit,metrics,false)
		var halo := compact_halo_region(digit,metrics)
		for y in range(-1,metrics.y+1):
			for x in range(-1,metrics.x+1):
				var p := Vector2i(x,y)
				if Rect2i(Vector2i.ZERO,core.size).has_point(p) and bitmap.get_pixelv(core.position+p).a > 0.0:
					continue
				var alpha := 0.0
				for dy in range(-1,2):
					for dx in range(-1,2):
						var q := p+Vector2i(dx,dy)
						if (dx == 0 and dy == 0) or not Rect2i(Vector2i.ZERO,core.size).has_point(q):
							continue
						if bitmap.get_pixelv(core.position+q).a > 0.0:
							alpha = maxf(alpha,COMPACT_HALO_EDGE_ALPHA if dx == 0 or dy == 0 else COMPACT_HALO_CORNER_ALPHA)
				if alpha > 0.0:
					bitmap.set_pixelv(halo.position+p+Vector2i.ONE,Color(1,1,1,alpha))
	return bitmap

# CanvasItem-local, bounded immutable texture resources, independent of
# palette/value. No global mutable cache or per-frame texture generation.
static func _compact_atlas(target: CanvasItem, metrics: Vector3i) -> ImageTexture:
	var atlases: Dictionary = target.get_meta("_instrument_digit_atlases",{})
	if not atlases.has(metrics):
		if atlases.size() >= COMPACT_ATLAS_LIMIT:
			atlases.erase(atlases.keys()[0])
		atlases[metrics] = ImageTexture.create_from_image(compact_digit_bitmap(metrics))
		target.set_meta("_instrument_digit_atlases",atlases)
	return atlases[metrics]

static func compact_led_core(palette_id: String, role: String) -> Color:
	var ink := P.color(palette_id,role)
	if role in ["text","text_bright"]:
		return P.color(palette_id,"text_bright").lerp(P.color(palette_id,"accent"),0.30)
	if role == "accent":
		return ink.lerp(P.color(palette_id,"text_bright"),0.25)
	if role in ["warning","alert_warning","alert_caution"]:
		return ink.lerp(P.color(palette_id,"text_bright"),0.18)
	return ink

static func compact_led_halo(palette_id: String, role: String) -> Color:
	if role in ["text","text_bright","accent"]:
		return P.color(palette_id,"accent")
	if role in ["warning","alert_warning","alert_caution"]:
		return P.color(palette_id,role)
	return Color.TRANSPARENT

# A sequence of the existing snapped atlas regions, in the same alpha
# compositing order as the native path. UVs are normalized from the exact
# source rectangles. The nearest-filtered, pixel-snapped guard makes
# samples stay within the region; no new atlas or altered mask.
static func compact_texture_geometry(regions: Array, atlas_size: Vector2) -> Dictionary:
	var points := PackedVector2Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for region in regions:
		var dest: Rect2 = region[1]
		var src: Rect2 = region[2]
		var ink: Color = region[3]
		var first := points.size()
		points.append_array(PackedVector2Array([dest.position,Vector2(dest.position.x,dest.end.y),dest.end,Vector2(dest.end.x,dest.position.y)]))
		uvs.append_array(PackedVector2Array([src.position/atlas_size,Vector2(src.position.x,src.end.y)/atlas_size,src.end/atlas_size,Vector2(src.end.x,src.position.y)/atlas_size]))
		colors.append_array(PackedColorArray([ink,ink,ink,ink]))
		indices.append_array(PackedInt32Array([first,first+1,first+2,first,first+2,first+3]))
	return {"points":points,"uvs":uvs,"colors":colors,"indices":indices}

static func _flush_compact_regions(target: CanvasItem, regions: Array) -> void:
	var first := 0
	while first < regions.size():
		var atlas: ImageTexture = regions[first][0]
		var end := first+1
		while end < regions.size() and regions[end][0] == atlas:
			end += 1
		if end-first == 1:
			var region: Array = regions[first]
			target.draw_texture_rect_region(atlas,region[1],region[2],region[3])
		else:
			var mesh := compact_texture_geometry(regions.slice(first,end),atlas.get_size())
			RenderingServer.canvas_item_add_triangle_array(target.get_canvas_item(),mesh.indices,mesh.points,mesh.colors,mesh.uvs,PackedInt32Array(),PackedFloat32Array(),atlas.get_rid())
		first = end
	regions.clear()

static func _compact_glyph(target: CanvasItem, at: Vector2, ch: String, pixels: int, ink: Color, screen: Transform2D, ghosts: bool, halo_ink: Color, batch: bool = false, pending: Array = []) -> void:
	var scale := Vector2(screen.x.x,screen.y.y)
	var metrics := compact_digit_metrics(pixels,scale)
	var pixel_origin := (screen * at).round() - Vector2(0,metrics.y)
	var origin := (pixel_origin-screen.origin)/scale
	if _numeric_char(ch):
		var region := compact_atlas_region(int(ch),metrics,ghosts)
		var atlas := _compact_atlas(target,metrics)
		if halo_ink.a > 0.0 and not Draw.diagnostic_omits(target,"without_led_halos"):
			var halo := compact_halo_region(int(ch),metrics)
			var halo_dest := Rect2(origin-Vector2.ONE/scale,Vector2(halo.size)/scale)
			if batch:
				pending.append([atlas,halo_dest,Rect2(halo),halo_ink])
			else:
				target.draw_texture_rect_region(atlas,halo_dest,Rect2(halo),halo_ink)
		if Draw.diagnostic_omits(target,"without_segmented_cores"):
			return
		var core_dest := Rect2(origin,Vector2(metrics.x,metrics.y)/scale)
		if batch:
			pending.append([atlas,core_dest,Rect2(region),ink])
		else:
			target.draw_texture_rect_region(atlas,core_dest,Rect2(region),ink)
	elif Draw.diagnostic_omits(target,"without_segmented_cores"):
		return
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
	if Draw.diagnostic_omits(target,"without_segmented_cores"):
		return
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
	if Draw.diagnostic_omits(target,"without_conventional_text"):
		return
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

# Dedicated installed display: exactly one numerical field per row.
# Printed legends stay outside a single recessed window; a stable prefix
# reservation prevents mode changes from shifting the display horizontally.
static func layout_recessed_display(lines: Array, pixels: int, extent: Vector2, max_width: float, prefix_reserve: String = "") -> Dictionary:
	if lines.is_empty() or extent.x <= 0.0 or extent.y < 12.0:
		return {}
	var font := P.technical_font()
	var prefix_width := font.get_string_size(prefix_reserve,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels).x
	var suffix_width := 0.0
	var numeric_lines: Array = []
	var captions: Array = []
	for fields in lines:
		var number: Array = []
		var prefix := ""
		var suffix := ""
		for field in fields:
			if field[1] == "number":
				if not number.is_empty():
					return {}
				number = field
			elif field[1] == "text":
				if number.is_empty():
					prefix += str(field[0])
				else:
					suffix += str(field[0])
			else:
				return {}
		if number.is_empty():
			return {}
		prefix = prefix.strip_edges()
		suffix = suffix.strip_edges()
		prefix_width = maxf(prefix_width,font.get_string_size(prefix,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels).x)
		suffix_width = maxf(suffix_width,font.get_string_size(suffix,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels).x)
		numeric_lines.append([number])
		captions.append([prefix,suffix])
	var left := ceilf(prefix_width)+2.0 if prefix_width > 0.0 else 0.0
	var right := ceilf(suffix_width)+2.0 if suffix_width > 0.0 else 0.0
	var width := minf(max_width,extent.x-left-right)
	if width < 18.0:
		return {}
	var window := Rect2(left,0,width,extent.y)
	var inner := window.grow(-2.0)
	var layouts := layout_field_lines(numeric_lines,pixels,inner.size.x)
	var pitch := minf(ceilf(font.get_height(pixels)),inner.size.y/float(lines.size()))
	# Center the actual fitted digit height, not the technical font's
	# ascent/descent. A half-unit upward optical bias leaves the lower
	# inset and the compact LED halo distinct from the housing lip.
	var digit_pixels := 0
	for layout in layouts:
		for run in layout.runs:
			digit_pixels = maxi(digit_pixels,int(run.pixels))
	var digit_height := maxf(7.0,float(digit_pixels-1))
	var first_center := inner.get_center().y-float(lines.size()-1)*pitch*0.5
	var baseline := floorf(first_center+digit_height*0.5-0.5)
	# Center the widest numerical reading as a block; keep paired rows
	# right-aligned within that block even when their lengths differ.
	var widest := 0.0
	for layout in layouts:
		widest = maxf(widest,float(layout.width)*float(layout.fit))
	var anchor_x := inner.get_center().x + (widest*0.5 if layouts.size()>1 else 0.0)
	return {"window":window,"inner":inner,"layouts":layouts,"captions":captions,"pixels":pixels,"pitch":pitch,"baseline":baseline,"digit_height":digit_height,"anchor_x":anchor_x}

static func draw_recessed_display(target: CanvasItem, display: Dictionary, palette_id: String, offset: Vector2 = Vector2.ZERO, prepared_skin: bool = false, prepared_digits: bool = false) -> void:
	if display.is_empty():
		return
	var window: Rect2 = display.window
	window.position += offset
	var layouts: Array = display.layouts
	Draw.draw_display_housing(target,window,palette_id,prepared_skin)
	var y: float = display.baseline + offset.y
	for index in range(layouts.size()):
		var pair: Array = display.captions[index]
		if not str(pair[0]).is_empty():
			draw_label(target,Vector2(offset.x,y),pair[0],palette_id,display.pixels,"muted")
		if not str(pair[1]).is_empty():
			draw_label(target,Vector2(window.end.x+2.0,y),pair[1],palette_id,display.pixels,"muted")
		var at := Vector2(float(display.anchor_x)+offset.x,y)
		draw_prepared_readout(target,at,layouts[index],palette_id,HORIZONTAL_ALIGNMENT_RIGHT if layouts.size()>1 else HORIZONTAL_ALIGNMENT_CENTER,Transform2D.IDENTITY,true,prepared_digits)
		y += float(display.pitch)

# conventional is an explicit field-level legibility exception.
static func draw_readout(target: CanvasItem, at: Vector2, value: String, palette_id: String, pixels: int = 11, role: String = "text", width: float = 100.0, alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_RIGHT, conventional: bool = false, base_transform: Transform2D = Transform2D.IDENTITY) -> void:
	if width <= 0.0:
		return
	draw_prepared_readout(target, at, layout_readout(value, pixels, role, width, conventional), palette_id, alignment, base_transform)

# Optional caller-owned current layout. Replace when formatted value, font
# size, role, available width or fallback choice changes. No shared cache.
# Retaining layout avoids repeated shaping/measurement, not draw submission.
static func draw_prepared_readout(target: CanvasItem, at: Vector2, layout: Dictionary, palette_id: String, alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_RIGHT, base_transform: Transform2D = Transform2D.IDENTITY, ghost_segments: bool = false, prepared_digits: bool = false) -> void:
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
	var texture_runs := prepared_digits and ghost_segments and snap_compact and target.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST and Draw.compact_geometry_supported(target)
	var pending: Array = []
	var x := 0.0
	var compact_run := false
	var next_pixel_x := 0.0
	var font := P.technical_font()
	var last_role := ""
	var ink := Color.TRANSPARENT
	var led_ink := Color.TRANSPARENT
	var halo_ink := Color.TRANSPARENT
	for run in layout.runs:
		# Punctuation, native fallback glyphs, conventional text and markers
		# are order barriers. Do not collect across transforms or atlases.
		var batch_digit: bool = texture_runs and run.segment and not run.get("marker",false) and int(run.pixels) < 14 and compact_pixel_advance("0",run.pixels,screen.x.x) >= 4 and _numeric_char(run.text)
		if not batch_digit and not pending.is_empty():
			_flush_compact_regions(target,pending)
		var next_role: String = run.role
		if next_role != last_role:
			ink = P.color(palette_id, next_role)
			led_ink = compact_led_core(palette_id,next_role)
			halo_ink = compact_led_halo(palette_id,next_role)
			last_role = next_role
		if run.get("marker", false):
			compact_run = false
			if not Draw.diagnostic_omits(target,"without_skins"):
				target.draw_rect(Rect2(x+4.0,-6,4,5),ink)
		elif run.segment:
			if snap_compact and int(run.pixels) < 14 and compact_pixel_advance("0",run.pixels,screen.x.x) >= 4:
				if not compact_run:
					next_pixel_x = roundf((screen*Vector2(x,0)).x)
				_compact_glyph(target,Vector2((next_pixel_x-screen.origin.x)/screen.x.x,0),run.text,run.pixels,led_ink,screen,ghost_segments,halo_ink,batch_digit,pending)
				next_pixel_x += compact_pixel_advance(run.text,run.pixels,screen.x.x)
				compact_run = true
			else:
				compact_run = false
				_glyph(target, Vector2(x, 0), run.text, run.pixels, ink)
		else:
			compact_run = false
			if not Draw.diagnostic_omits(target,"without_conventional_text"):
				target.draw_string(font, Vector2(x, 0), run.text, HORIZONTAL_ALIGNMENT_LEFT, -1, run.pixels, ink)
		x += float(run.advance)
	if not pending.is_empty():
		_flush_compact_regions(target,pending)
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
