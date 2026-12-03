extends RefCounted
## Experimental, explicitly authored Electrical gauge spans only. No texture,
## source mutation or cross-component sorting. Each outline remains before
## its own fill; reorder only across cells with conservative disjoint support.
const StrokeBatch = preload("res://ui/stroke_batch.gd")
# Unsnapped single-sample hardware hairline: reserve a full pixel plus
# half a pixel of margin against adjacent cell fill coverage. This is a
# deliberately conservative experimental gate, not a proof of driver parity.
const MIN_GAP_PIXELS := 1.5

static func projected_scale(transform: Transform2D, supported: bool) -> Vector2:
	if not supported or not transform.is_finite() or transform.x.y != 0.0 or transform.y.x != 0.0 or transform.x.x <= 0.0 or transform.y.y <= 0.0:
		return Vector2.ZERO
	return Vector2(transform.x.x, transform.y.y)

static func _rect_command(command: Array, filled: bool) -> bool:
	if command.size() != 5 or command[0] != "rect" or not command[1] is Rect2 or not command[2] is Color or not command[3] is bool or command[3] != filled:
		return false
	if not (command[4] is float or command[4] is int) or float(command[4]) != -1.0:
		return false
	var rect: Rect2 = command[1]
	var color: Color = command[2]
	return rect.position.is_finite() and rect.size.is_finite() and rect.end.is_finite() and rect.size.x > 0.0 and rect.size.y > 0.0 and color.a == 1.0 and is_finite(color.r) and is_finite(color.g) and is_finite(color.b)

static func _span_plan(source: Array, span: Dictionary, scale: Vector2) -> Dictionary:
	var result := {"id": str(span.get("id", "")), "reason": "invalid_cells", "segments": int(span.get("count", 0)), "fills": 0, "source_entries": int(span.end) - int(span.start), "emitted_entries": int(span.end) - int(span.start), "outline_batches": 0, "gap_pixels": 0.0}
	var count: int = result.segments
	if count < 2 or count > 24 or not span.get("origin") is Vector2:
		return {"stats": result}
	var origin: Vector2 = span.origin
	var pitch := float(span.get("pitch", 0.0))
	var width := float(span.get("width", 0.0))
	var height := float(span.get("height", 0.0))
	if not origin.is_finite() or not is_finite(pitch) or not is_finite(width) or not is_finite(height) or width <= 0.0 or height <= 0.0 or pitch <= width:
		return {"stats": result}
	var outlines: Array = []
	var fills: Array = []
	var cursor: int = span.start
	var end: int = span.end
	var min_gap := INF
	var previous_end := 0.0
	for i in range(count):
		if cursor >= end or not _rect_command(source[cursor], false):
			return {"stats": result}
		var outline: Array = source[cursor]
		var rect: Rect2 = outline[1]
		var expected := Rect2(origin + Vector2(i * pitch, 0), Vector2(width, height))
		if not rect.is_equal_approx(expected) or (not outlines.is_empty() and outline[2] != outlines[0][2]):
			return {"stats": result}
		if i > 0:
			min_gap = minf(min_gap, rect.position.x - previous_end)
		previous_end = rect.end.x
		outlines.append(outline)
		cursor += 1
		if cursor < end and _rect_command(source[cursor], true):
			var fill: Array = source[cursor]
			var fill_rect: Rect2 = fill[1]
			if fill_rect.position != rect.position or fill_rect.size.y != rect.size.y or fill_rect.size.x > rect.size.x or fill_rect.end.x > rect.end.x or (not fills.is_empty() and fill[2] != fills[0][2]):
				return {"stats": result}
			fills.append(fill)
			cursor += 1
	if cursor != end:
		return {"stats": result}
	result.fills = fills.size()
	if not scale.is_finite() or scale.x <= 0.0 or scale.y <= 0.0:
		result.reason = "unsupported_projection"
		return {"stats": result}
	result.gap_pixels = min_gap * scale.x
	if result.gap_pixels <= MIN_GAP_PIXELS:
		result.reason = "insufficient_pixel_gap"
		return {"stats": result}
	var outline_plan := StrokeBatch.prepare(outlines, true, false)
	if outline_plan.commands.size() != 1 or outline_plan.stats.outline_runs != 1:
		return {"stats": result}
	var commands: Array = outline_plan.commands
	commands.append_array(fills)
	result.reason = "batched"
	result.emitted_entries = commands.size()
	result.outline_batches = 1
	return {"stats": result, "commands": commands}

# Remap only authorized indices outside every span, including fallback spans.
# Reject malformed/overlapping authorization rather than guessing identity.
static func _remap_backgrounds(source_size: int, authorized: Array, ranges: Array) -> Dictionary:
	var result: Dictionary = {}
	for key in authorized:
		if not key is int or key < 0 or key >= source_size:
			return {}
		var shifted: int = key
		for span in ranges:
			if key >= span.start and key < span.end:
				return {}
			if key >= span.end:
				shifted += int(span.emitted) - (int(span.end) - int(span.start))
		if result.has(shifted):
			return {}
		result[shifted] = true
	return result

static func prepare(source: Array, spans: Array, scale: Vector2, authorized: Array = []) -> Dictionary:
	var stats := {"source_entries": source.size(), "emitted_entries": source.size(), "batched_gauges": 0, "fallback_gauges": 0, "batched_segments": 0, "batched_fills": 0, "outline_batches": 0, "minimum_gap_pixels": MIN_GAP_PIXELS, "projected_scale": str(scale), "spans": []}
	# A malformed range invalidates the entire span map, so never lose or
	# duplicate source commands even if metadata is stale.
	var last := 0
	for span in spans:
		if not span is Dictionary or not span.get("start") is int or not span.get("end") is int or span.start < last or span.end <= span.start or span.end > source.size():
			stats["invalid_span_map"] = true
			return {"commands": source, "stats": stats, "authorized_backgrounds": {}}
		last = span.end
	var output: Array = []
	var ranges: Array = []
	var cursor := 0
	for span in spans:
		var start: int = span.start
		var end: int = span.end
		output.append_array(source.slice(cursor, start))
		var span_output_start := output.size()
		var plan := _span_plan(source, span, scale)
		stats.spans.append(plan.stats)
		if plan.has("commands"):
			output.append_array(plan.commands)
			stats.batched_gauges += 1
			stats.batched_segments += int(plan.stats.segments)
			stats.batched_fills += int(plan.stats.fills)
			stats.outline_batches += 1
		else:
			output.append_array(source.slice(start, end))
			stats.fallback_gauges += 1
		if not authorized.is_empty():
			ranges.append({"start": start, "end": end, "emitted": output.size() - span_output_start})
		cursor = end
	output.append_array(source.slice(cursor))
	stats.emitted_entries = output.size()
	return {"commands": output, "stats": stats, "authorized_backgrounds": _remap_backgrounds(source.size(), authorized, ranges)}


# Capture-only normalization. Validate the authored cells independently of
# the live projection, then retain every original non-fill command in order.
# This is a source comparison, not permission to move a fill across layers.
static func _source_parts(source: Array, spans: Array, authorized: Array) -> Dictionary:
	if spans.size() != 3:
		return {}
	var last := 0
	var skeleton: Array = []
	var fills: Dictionary = {}
	var ranges: Array = []
	var descriptors: Array = []
	for span in spans:
		if not span is Dictionary or not span.get("start") is int or not span.get("end") is int or span.start < last or span.end <= span.start or span.end > source.size():
			return {}
		var id: String = str(span.get("id", ""))
		if id not in ["DG-01 FUEL", "BAT-A", "BAT-B"] or fills.has(id):
			return {}
		# Use a synthetic generous positive scale for structural validation.
		# Live accepted/fallback counts are recorded by normal preparation.
		var validated := _span_plan(source, span, Vector2(100, 100))
		if not validated.has("commands"):
			return {}
		skeleton.append_array(source.slice(last, span.start))
		var normalized_start := skeleton.size()
		var cells: Array = []
		for i in range(span.start, span.end):
			var command: Array = source[i]
			if command[3]:
				cells.append(command)
			else:
				skeleton.append(command)
		fills[id] = cells
		var descriptor: Dictionary = span.duplicate()
		descriptor.start = normalized_start
		descriptor.end = skeleton.size()
		descriptors.append(descriptor)
		ranges.append({"start": span.start, "end": span.end, "emitted": skeleton.size() - normalized_start})
		last = span.end
	skeleton.append_array(source.slice(last))
	var background_map := _remap_backgrounds(source.size(), authorized, ranges)
	if background_map.size() != authorized.size():
		return {}
	return {"skeleton": skeleton, "spans": descriptors, "fills": fills, "backgrounds": background_map}

static func classify_source_change(old_source: Array, old_spans: Array, old_backgrounds: Array, source: Array, spans: Array, backgrounds: Array) -> Dictionary:
	var before := _source_parts(old_source, old_spans, old_backgrounds)
	var after := _source_parts(source, spans, backgrounds)
	if before.is_empty() or after.is_empty():
		return {"kind": "invalid_metadata", "gauges": []}
	var changed: Array[String] = []
	for id: String in ["DG-01 FUEL", "BAT-A", "BAT-B"]:
		if before.fills[id] != after.fills[id]:
			changed.append(id)
	var other: bool = before.skeleton != after.skeleton or before.spans != after.spans or before.backgrounds != after.backgrounds
	var kind := "other_only" if other else "unchanged"
	if not changed.is_empty():
		kind = "mixed" if other else "fill_only"
	return {"kind": kind, "gauges": changed}
