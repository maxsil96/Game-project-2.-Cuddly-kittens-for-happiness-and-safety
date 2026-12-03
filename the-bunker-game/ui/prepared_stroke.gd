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

# The default remains the stroke-only MESH comparator. MIXED additionally
# accepts native filled circles inside the same consecutive run.
static func prepare(source: Array, include_circles: bool = false) -> Dictionary:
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
		if not _eligible_for_mode(source[i], include_circles):
			if source[i][0] == "line":
				unsupported_lines += 1
			elif include_circles and source[i][0] == "circle":
				unsupported_circles += 1
			output.append(source[i])
			i += 1
			continue
		var end := i
		var run_circles := 0
		while end < source.size() and _eligible_for_mode(source[end], include_circles):
			if include_circles and source[end][0] == "circle":
				run_circles += 1
			end += 1
		var length := end - i
		var run_lines := length - run_circles
		eligible_lines += run_lines
		eligible_circles += run_circles
		run_sizes[length] = int(run_sizes.get(length, 0)) + 1
		if length < MIN_RUN:
			output.append(source[i])
			singletons += run_lines
			singleton_circles += run_circles
		else:
			var points := PackedVector2Array()
			var colors := PackedColorArray()
			var indices := PackedInt32Array()
			points.resize(run_lines * 36 + run_circles * CIRCLE_VERTICES)
			colors.resize(points.size())
			indices.resize(run_lines * 54 + run_circles * CIRCLE_INDICES)
			if run_circles == 0:
				for index in range(i, end):
					_write_line(points, colors, indices, source[index], index - i)
				line_groups += 1
			else:
				if ring.is_empty():
					ring = _circle_ring()
				var vertex_offset := 0
				var index_offset := 0
				for index in range(i, end):
					if source[index][0] == "circle":
						_write_circle(points, colors, indices, source[index], vertex_offset, index_offset, ring)
						vertex_offset += CIRCLE_VERTICES
						index_offset += CIRCLE_INDICES
					else:
						_write_line(points, colors, indices, source[index], 0, vertex_offset, index_offset)
						vertex_offset += 36
						index_offset += 54
				if run_lines > 0:
					mixed_groups += 1
				else:
					circle_groups += 1
			output.append(["triangles", indices, points, colors])
			grouped_lines += run_lines
			grouped_circles += run_circles
			groups += 1
			vertices += points.size()
			index_count += indices.size()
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
		"vertices": vertices, "indices": index_count, "triangles": grouped_lines * 18 + grouped_circles * CIRCLE_SEGMENTS,
		"hairline_runs": thin.stats.hairline_runs, "hairline_source_entries": hairlines,
		"fallback_entries": source.size() - grouped_lines - grouped_circles - hairlines}
	if include_circles:
		stats["eligible_circles"] = eligible_circles
		stats["grouped_circles"] = grouped_circles
		stats["singleton_circles"] = singleton_circles
		stats["unsupported_circles"] = unsupported_circles
		stats["line_groups"] = line_groups
		stats["circle_groups"] = circle_groups
		stats["mixed_groups"] = mixed_groups
	return {"commands": thin.commands, "stats": stats}
