extends RefCounted
## Experimental, order-preserving stroke preparation for the native layers.
## Source entries are read-only; unsupported geometry is replayed unchanged.
## In Godot 4.7.2 positive-width multiline expands into individual lines.
## Negative-width multiline instead emits one PRIMITIVE_LINES polygon.
## Negative-width rectangle outlines become disconnected edges with the same
## endpoints as the original line strip; corner raster parity requires testing.

static func _style(command: Array, electrical: bool, wide_lines: bool) -> Array:
	if command[0] == "line":
		if electrical and not wide_lines:
			return []
		var color: Color = command[3]
		var width: float = float(command[4]) if electrical else -1.0
		if color.a == 1.0 and width != 0.0 and command[1] != command[2] and (not electrical or width > 0.0):
			return ["line", color, width, electrical]
	elif command[0] == "rect" and not bool(command[3]) and float(command[4]) < 0.0:
		var rect: Rect2 = command[1]
		var color: Color = command[2]
		if rect.size.x > 0.0 and rect.size.y > 0.0 and color.a == 1.0:
			return ["outline", color, float(command[4]), false]
	return []

static func _append_points(points: PackedVector2Array, command: Array) -> void:
	if command[0] == "line":
		points.append(command[1])
		points.append(command[2])
	else:
		var rect: Rect2 = command[1]
		var a := rect.position
		var b := Vector2(rect.end.x, rect.position.y)
		var c := rect.end
		var d := Vector2(rect.position.x, rect.end.y)
		points.append_array(PackedVector2Array([a, b, b, c, c, d, d, a]))

static func prepare(source: Array, electrical: bool, wide_lines: bool = true) -> Dictionary:
	var output: Array = []
	var i := 0
	var hairline_runs := 0
	var wide_runs := 0
	var outline_runs := 0
	var grouped := 0
	var grouped_segments := 0
	while i < source.size():
		var style := _style(source[i], electrical, wide_lines)
		if style.is_empty():
			output.append(source[i])
			i += 1
			continue
		var end := i + 1
		while end < source.size() and _style(source[end], electrical, wide_lines) == style:
			end += 1
		if end - i < 2:
			output.append(source[i])
		else:
			var points := PackedVector2Array()
			for index in range(i, end):
				_append_points(points, source[index])
			output.append(["multiline", points, style[1], style[2], style[3]])
			grouped += end - i
			grouped_segments += points.size() >> 1
			if float(style[2]) < 0.0:
				hairline_runs += 1
				if style[0] == "outline":
					outline_runs += 1
			else:
				wide_runs += 1
		i = end
	return {"commands": output, "stats": {"source_entries": source.size(),
		"emitted_entries": output.size(), "grouped_source_entries": grouped,
		"fallback_entries": source.size() - grouped, "hairline_runs": hairline_runs,
		"outline_runs": outline_runs, "wide_runs": wide_runs, "grouped_segments": grouped_segments}}
