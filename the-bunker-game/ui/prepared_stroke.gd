# Copyright (c) 2014-present Godot Engine contributors (see AUTHORS.md).
# Copyright (c) 2007-2014 Juan Linietsky, Ariel Manzur.
# 
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
# 
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
# 
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.
# Stroke coverage adapted from Godot 4.7.2-stable:
# servers/rendering/renderer_canvas_cull.cpp, canvas_item_add_line and
# canvas_item_get_compensated_antialiasing_width; filled circle fan from
# canvas_item_add_ellipse (non-AA, equal axes). Quad index order follows
# drivers/gles3/rasterizer_canvas_gles3.cpp's Compatibility primitive path.
# Filled rectangle corners/indices follow drivers/gles3/shaders/canvas.glsl;
# arrow indices use the engine's own Geometry2D.triangulate_polygon.
extends RefCounted

const StrokeBatch = preload("res://ui/stroke_batch.gd")
const FEATHER := 1.25
const ENGINE_EPS := 0.00001
const MIN_RUN := 2
const CIRCLE_SEGMENTS := 64
const CIRCLE_VERTICES := CIRCLE_SEGMENTS + 2
const CIRCLE_INDICES := CIRCLE_SEGMENTS * 3

static func core_width(width: float) -> float:
	if width <= 2.0 * FEATHER + ENGINE_EPS:
		return width * 0.5
	if width <= 4.0 * FEATHER + ENGINE_EPS:
		return lerpf(width * 0.5, width - FEATHER * 0.5, inverse_lerp(2.0 * FEATHER, 4.0 * FEATHER, width))
	return width - FEATHER * 0.5

# Conservative finite bounds are only an eligibility guard for this instrument.
# Ordinary authored coordinates/widths are far below this limit.
static func eligible(command: Array) -> bool:
	if command.size() != 5 or command[0] != "line":
		return false
	if not command[1] is Vector2 or not command[2] is Vector2 or not command[3] is Color:
		return false
	if not (command[4] is float or command[4] is int):
		return false
	var a: Vector2 = command[1]
	var b: Vector2 = command[2]
	var color: Color = command[3]
	var width := float(command[4])
	return a.is_finite() and b.is_finite() and maxf(absf(a.x), absf(a.y)) <= 1000000.0 and maxf(absf(b.x), absf(b.y)) <= 1000000.0 and is_finite(width) and width >= ENGINE_EPS and width <= 1000000.0 and a.distance_squared_to(b) > ENGINE_EPS * ENGINE_EPS and color.a == 1.0 and is_finite(color.r) and is_finite(color.g) and is_finite(color.b)

# Four independent vertices per quad; preserve native triangle diagonal and
# per-line quad order. No general triangulation or cross-stroke vertex merging.
static func _quad(points: PackedVector2Array, colors: PackedColorArray, indices: PackedInt32Array, base: int, index: int, a: Vector2, b: Vector2, c: Vector2, d: Vector2, ca: Color, cb: Color, cc: Color, cd: Color) -> void:
	points[base] = a
	points[base + 1] = b
	points[base + 2] = c
	points[base + 3] = d
	colors[base] = ca
	colors[base + 1] = cb
	colors[base + 2] = cc
	colors[base + 3] = cd
	indices[index] = base
	indices[index + 1] = base + 1
	indices[index + 2] = base + 2
	indices[index + 3] = base
	indices[index + 4] = base + 2
	indices[index + 5] = base + 3

# Buffers are sized once per compatible run, rather than allocating arrays
# for each individual quad. The line's position in the run sets its offsets.
static func _write_line(points: PackedVector2Array, colors: PackedColorArray, indices: PackedInt32Array, command: Array, line_index: int, vertex_offset: int = 0, index_offset: int = 0) -> void:
	var base := vertex_offset + line_index * 36
	var index := index_offset + line_index * 54
	var a: Vector2 = command[1]
	var b: Vector2 = command[2]
	var ink: Color = command[3]
	var clear := Color(ink, 0.0)
	var diff := a - b
	var n := diff.orthogonal().normalized()
	var w := core_width(float(command[4]))
	var t := n * w * 0.5
	var bl := a + t
	var br := a - t
	var el := b + t
	var er := b - t
	var f := FEATHER * w if w < 1.0 else FEATHER
	var side := n * f
	var cap := diff.normalized() * f
	_quad(points, colors, indices, base + 0, index + 0, bl, br, er, el, ink, ink, ink, ink)
	_quad(points, colors, indices, base + 4, index + 6, bl, bl + side, el + side, el, ink, clear, clear, ink)
	_quad(points, colors, indices, base + 8, index + 12, br, br - side, er - side, er, ink, clear, clear, ink)
	_quad(points, colors, indices, base + 12, index + 18, bl, bl + cap, br + cap, br, ink, clear, clear, ink)
	_quad(points, colors, indices, base + 16, index + 24, el, el - cap, er - cap, er, ink, clear, clear, ink)
	_quad(points, colors, indices, base + 20, index + 30, bl, bl + cap, bl + side + cap, bl + side, ink, clear, clear, clear)
	_quad(points, colors, indices, base + 24, index + 36, br, br + cap, br - side + cap, br - side, ink, clear, clear, clear)
	_quad(points, colors, indices, base + 28, index + 42, el, el - cap, el + side - cap, el + side, ink, clear, clear, clear)
	_quad(points, colors, indices, base + 32, index + 48, er, er - cap, er - side - cap, er - side, ink, clear, clear, clear)

# Electrical's collected circle command represents the existing filled,
# non-antialiased draw_circle(center, radius, color) only. Any future extended
# form (including explicit AA/outline flags) is not eligible.
static func eligible_circle(command: Array) -> bool:
	if command.size() != 4 or command[0] != "circle":
		return false
	if not command[1] is Vector2 or not command[3] is Color:
		return false
	if not (command[2] is float or command[2] is int):
		return false
	var center: Vector2 = command[1]
	var radius := float(command[2])
	var ink: Color = command[3]
	return center.is_finite() and maxf(absf(center.x), absf(center.y)) <= 1000000.0 and is_finite(radius) and radius >= ENGINE_EPS and radius <= 1000000.0 and ink.a == 1.0 and is_finite(ink.r) and is_finite(ink.g) and is_finite(ink.b)

# Build the unit ring once per mixed plan, not once per circle. Match the
# native float angle step/samples and keep the final seam sample (i=64).
# No static resources or mutable global cache.
static func _circle_ring() -> PackedVector2Array:
	var ring := PackedVector2Array()
	ring.resize(CIRCLE_SEGMENTS + 1)
	var angle32 := PackedFloat32Array([TAU / float(CIRCLE_SEGMENTS)])
	var step := float(angle32[0])
	for i in range(CIRCLE_SEGMENTS + 1):
		angle32[0] = float(i) * step
		var angle := float(angle32[0])
		ring[i] = Vector2(cos(angle), sin(angle))
	return ring

static func _write_circle(points: PackedVector2Array, colors: PackedColorArray, indices: PackedInt32Array, command: Array, base: int, index: int, ring: PackedVector2Array) -> void:
	var center: Vector2 = command[1]
	var radius := float(command[2])
	var ink: Color = command[3]
	var center_index := base + CIRCLE_SEGMENTS + 1
	for i in range(CIRCLE_SEGMENTS + 1):
		points[base + i] = center + ring[i] * radius
		colors[base + i] = ink
	points[center_index] = center
	colors[center_index] = ink
	for i in range(CIRCLE_SEGMENTS):
		var at := index + i * 3
		indices[at] = center_index
		indices[at + 1] = base + i
		indices[at + 2] = base + i + 1

static func _eligible_for_mode(command: Array, include_circles: bool) -> bool:
	return eligible(command) or (include_circles and eligible_circle(command))

# New experimental factors accept only native opaque three-point polygons
# and explicitly authorized background rectangles. No general triangulator.
static func _opaque(color: Color) -> bool:
	return color.a == 1.0 and is_finite(color.r) and is_finite(color.g) and is_finite(color.b)

static func _bounded(point: Vector2) -> bool:
	return point.is_finite() and maxf(absf(point.x), absf(point.y)) <= 1000000.0

static func arrow_indices(command: Array) -> PackedInt32Array:
	if command.size() != 3 or command[0] != "polygon" or not command[1] is PackedVector2Array or not command[2] is Color:
		return PackedInt32Array()
	var points: PackedVector2Array = command[1]
	if points.size() != 3 or not _opaque(command[2]):
		return PackedInt32Array()
	for point in points:
		if not _bounded(point):
			return PackedInt32Array()
	if absf((points[1] - points[0]).cross(points[2] - points[0])) <= ENGINE_EPS:
		return PackedInt32Array()
	var indices := Geometry2D.triangulate_polygon(points)
	if indices.size() != 3 or indices[0] < 0 or indices[0] > 2 or indices[1] < 0 or indices[1] > 2 or indices[2] < 0 or indices[2] > 2 or indices[0] == indices[1] or indices[0] == indices[2] or indices[1] == indices[2]:
		return PackedInt32Array()
	return indices

static func _filled_rect(command: Array) -> bool:
	return command.size() == 5 and command[0] == "rect" and command[3] is bool and command[3]

static func eligible_background(command: Array) -> bool:
	if not _filled_rect(command) or not command[1] is Rect2 or not command[2] is Color or not (command[4] is int or command[4] is float):
		return false
	var rect: Rect2 = command[1]
	return float(command[4]) == -1.0 and _opaque(command[2]) and _bounded(rect.position) and _bounded(rect.end) and rect.size.is_finite() and rect.size.x >= ENGINE_EPS and rect.size.y >= ENGINE_EPS

static func _write_arrow(points: PackedVector2Array, colors: PackedColorArray, indices: PackedInt32Array, command: Array, native_indices: PackedInt32Array, base: int, index: int) -> void:
	for i in range(3):
		points[base + i] = command[1][i]
		colors[base + i] = command[2]
		indices[index + i] = base + native_indices[i]

static func _write_background(points: PackedVector2Array, colors: PackedColorArray, indices: PackedInt32Array, command: Array, base: int, index: int) -> void:
	var rect: Rect2 = command[1]
	var ink: Color = command[2]
	# Native rectangle shader emits TL, BL, BR / TR, TL, BR.
	points[base] = rect.position
	points[base + 1] = Vector2(rect.position.x, rect.end.y)
	points[base + 2] = rect.end
	points[base + 3] = Vector2(rect.end.x, rect.position.y)
	for i in range(4):
		colors[base + i] = ink
	indices[index] = base
	indices[index + 1] = base + 1
	indices[index + 2] = base + 2
	indices[index + 3] = base + 3
	indices[index + 4] = base
	indices[index + 5] = base + 2

# Classify once in the new factor only. Rectangles cannot form their own
# groups, break an existing fill run, or join without a core/arrow neighbor.
static func _shape_candidates(source: Array, factor: String, authorized: Dictionary) -> Dictionary:
	var arrows: Dictionary = {}
	var backgrounds: Dictionary = {}
	for i in range(source.size()):
		var command: Array = source[i]
		var native_indices := arrow_indices(command)
		if not native_indices.is_empty():
			arrows[i] = native_indices
	if factor == "shapes":
		var valid_map := true
		for key in authorized:
			if not key is int or key < 0 or key >= source.size() or authorized[key] != true or not eligible_background(source[key]):
				valid_map = false
				break
		if valid_map:
			for key in authorized:
				var i: int = key
				if (i > 0 and _filled_rect(source[i - 1])) or (i + 1 < source.size() and _filled_rect(source[i + 1])):
					continue
				if (i > 0 and (_eligible_for_mode(source[i - 1], true) or arrows.has(i - 1))) or (i + 1 < source.size() and (_eligible_for_mode(source[i + 1], true) or arrows.has(i + 1))):
					backgrounds[i] = true
	return {"arrows": arrows, "backgrounds": backgrounds}

# The default remains the stroke-only MESH comparator. MIXED additionally
# accepts native filled circles inside the same consecutive run.
static func prepare(source: Array, include_circles: bool = false, shape_factor: String = "none", authorized_backgrounds: Dictionary = {}, previous_runs: Variant = null) -> Dictionary:
	# Only the explicit SHAPES comparator retains one generation. All other
	# callers retain the original output contract and preparation path.
	var reuse_enabled: bool = previous_runs is Array and include_circles and shape_factor == "shapes"
	var next_runs: Array = []
	var reuse_stats := {"generated_groups": 0, "reused_groups": 0, "generated_vertices": 0, "reused_vertices": 0, "generated_indices": 0, "reused_indices": 0}
	var shapes_enabled := include_circles and shape_factor in ["arrows", "shapes"]
	var candidates := _shape_candidates(source, shape_factor, authorized_backgrounds) if shapes_enabled else {"arrows": {}, "backgrounds": {}}
	var arrows: Dictionary = candidates.arrows
	var backgrounds: Dictionary = candidates.backgrounds
	var eligible_arrows := 0
	var grouped_arrows := 0
	var singleton_arrows := 0
	var unsupported_arrows := 0
	var eligible_rects := 0
	var grouped_rects := 0
	var singleton_rects := 0
	var shape_groups := 0
	var output: Array = []
	var i := 0
	var eligible_lines := 0
	var grouped_lines := 0
	var singletons := 0
	var unsupported_lines := 0
	var eligible_circles := 0
	var grouped_circles := 0
	var singleton_circles := 0
	var unsupported_circles := 0
	var line_groups := 0
	var circle_groups := 0
	var mixed_groups := 0
	var groups := 0
	var vertices := 0
	var index_count := 0
	var run_sizes: Dictionary = {}
	var ring := PackedVector2Array()
	while i < source.size():
		if not _eligible_for_mode(source[i], include_circles) and not arrows.has(i) and not backgrounds.has(i):
			if source[i][0] == "line":
				unsupported_lines += 1
			elif include_circles and source[i][0] == "circle":
				unsupported_circles += 1
			elif shapes_enabled and source[i][0] == "polygon":
				unsupported_arrows += 1
			output.append(source[i])
			i += 1
			continue
		var end := i
		var run_circles := 0
		var run_arrows := 0
		var run_rects := 0
		while end < source.size() and (_eligible_for_mode(source[end], include_circles) or arrows.has(end) or backgrounds.has(end)):
			if include_circles and source[end][0] == "circle":
				run_circles += 1
			elif arrows.has(end):
				run_arrows += 1
			elif backgrounds.has(end):
				run_rects += 1
			end += 1
		var length := end - i
		var run_lines := length - run_circles - run_arrows - run_rects
		eligible_lines += run_lines
		eligible_circles += run_circles
		eligible_arrows += run_arrows
		eligible_rects += run_rects
		run_sizes[length] = int(run_sizes.get(length, 0)) + 1
		if length < MIN_RUN:
			output.append(source[i])
			singletons += run_lines
			singleton_circles += run_circles
			singleton_arrows += run_arrows
			singleton_rects += run_rects
		else:
			var cached: Array = []
			var run_source: Array = []
			var classification: Array = []
			if reuse_enabled:
				run_source = source.slice(i, end)
				for index in range(i, end):
					classification.append(["arrow", arrows[index]] if arrows.has(index) else (["background"] if backgrounds.has(index) else [source[index][0]]))
				if groups < previous_runs.size():
					var entry: Dictionary = previous_runs[groups]
					if entry.source == run_source and entry.classification == classification:
						cached = entry.command
			var reused := not cached.is_empty()
			var triangle_command: Array
			if reused:
				triangle_command = cached
			else:
				var points := PackedVector2Array()
				var colors := PackedColorArray()
				var indices := PackedInt32Array()
				points.resize(run_lines * 36 + run_circles * CIRCLE_VERTICES + run_arrows * 3 + run_rects * 4)
				colors.resize(points.size())
				indices.resize(run_lines * 54 + run_circles * CIRCLE_INDICES + run_arrows * 3 + run_rects * 6)
				if run_circles == 0 and run_arrows == 0 and run_rects == 0:
					for index in range(i, end):
						_write_line(points, colors, indices, source[index], index - i)
				else:
					if run_circles > 0 and ring.is_empty():
						ring = _circle_ring()
					var vertex_offset := 0
					var index_offset := 0
					for index in range(i, end):
						if source[index][0] == "circle":
							_write_circle(points, colors, indices, source[index], vertex_offset, index_offset, ring)
							vertex_offset += CIRCLE_VERTICES
							index_offset += CIRCLE_INDICES
						elif arrows.has(index):
							_write_arrow(points, colors, indices, source[index], arrows[index], vertex_offset, index_offset)
							vertex_offset += 3
							index_offset += 3
						elif backgrounds.has(index):
							_write_background(points, colors, indices, source[index], vertex_offset, index_offset)
							vertex_offset += 4
							index_offset += 6
						else:
							_write_line(points, colors, indices, source[index], 0, vertex_offset, index_offset)
							vertex_offset += 36
							index_offset += 54
				triangle_command = ["triangles", indices, points, colors]
			if run_circles == 0 and run_arrows == 0 and run_rects == 0:
				line_groups += 1
			elif run_arrows > 0 or run_rects > 0:
				shape_groups += 1
			elif run_lines > 0:
				mixed_groups += 1
			else:
				circle_groups += 1
			output.append(triangle_command)
			var vertex_count: int = triangle_command[2].size()
			var index_size: int = triangle_command[1].size()
			if reuse_enabled:
				# Retain a detached source key, including packed polygon points.
				# Prepared commands are immutable presentation data.
				if reused:
					next_runs.append(previous_runs[groups])
				else:
					next_runs.append({"source": run_source.duplicate(true), "classification": classification.duplicate(true), "command": triangle_command})
				var prefix := "reused_" if reused else "generated_"
				reuse_stats[prefix + "groups"] += 1
				reuse_stats[prefix + "vertices"] += vertex_count
				reuse_stats[prefix + "indices"] += index_size
			grouped_lines += run_lines
			grouped_circles += run_circles
			grouped_arrows += run_arrows
			grouped_rects += run_rects
			groups += 1
			vertices += vertex_count
			index_count += index_size
		i = end
	# Keep the measured hairline optimization; never apply wide multiline
	# grouping to the remaining independent-line fallbacks.
	var thin := StrokeBatch.prepare(output, true, false)
	var hairlines: int = thin.stats.grouped_source_entries
	var stats := {"backend": "triangle_array",
		"source_entries": source.size(), "emitted_entries": thin.commands.size(),
		"eligible_lines": eligible_lines, "grouped_lines": grouped_lines,
		"singleton_lines": singletons, "unsupported_lines": unsupported_lines,
		"triangle_groups": groups, "run_sizes": run_sizes,
		"vertices": vertices, "indices": index_count, "triangles": grouped_lines * 18 + grouped_circles * CIRCLE_SEGMENTS + grouped_arrows + grouped_rects * 2,
		"hairline_runs": thin.stats.hairline_runs, "hairline_source_entries": hairlines,
		"fallback_entries": source.size() - grouped_lines - grouped_circles - grouped_arrows - grouped_rects - hairlines}
	if include_circles:
		stats["eligible_circles"] = eligible_circles
		stats["grouped_circles"] = grouped_circles
		stats["singleton_circles"] = singleton_circles
		stats["unsupported_circles"] = unsupported_circles
		stats["line_groups"] = line_groups
		stats["circle_groups"] = circle_groups
		stats["mixed_groups"] = mixed_groups
	if shapes_enabled:
		stats["shape_factor"] = shape_factor
		stats["eligible_arrows"] = eligible_arrows
		stats["grouped_arrows"] = grouped_arrows
		stats["singleton_arrows"] = singleton_arrows
		stats["unsupported_arrows"] = unsupported_arrows
		stats["authorized_backgrounds"] = authorized_backgrounds.size() if shape_factor == "shapes" else 0
		stats["eligible_backgrounds"] = eligible_rects
		stats["grouped_backgrounds"] = grouped_rects
		stats["singleton_backgrounds"] = singleton_rects
		stats["fallback_backgrounds"] = int(stats.authorized_backgrounds) - grouped_rects
		stats["shape_groups"] = shape_groups
	var result := {"commands": thin.commands, "stats": stats}
	if reuse_enabled:
		result["runs"] = next_runs
		result["reuse"] = reuse_stats
	return result
