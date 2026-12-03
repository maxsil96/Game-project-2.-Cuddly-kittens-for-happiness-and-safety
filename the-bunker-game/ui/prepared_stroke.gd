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
# canvas_item_get_compensated_antialiasing_width. Quad index order follows
# drivers/gles3/rasterizer_canvas_gles3.cpp's Compatibility primitive path.
extends RefCounted

const StrokeBatch = preload("res://ui/stroke_batch.gd")
const FEATHER := 1.25
const ENGINE_EPS := 0.00001
const MIN_RUN := 2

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
static func _quad(points: PackedVector2Array, colors: PackedColorArray, indices: PackedInt32Array, quad_index: int, a: Vector2, b: Vector2, c: Vector2, d: Vector2, ca: Color, cb: Color, cc: Color, cd: Color) -> void:
	var base := quad_index * 4
	var index := quad_index * 6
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
static func _write_line(points: PackedVector2Array, colors: PackedColorArray, indices: PackedInt32Array, command: Array, line_index: int) -> void:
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
	_quad(points, colors, indices, line_index * 9 + 0, bl, br, er, el, ink, ink, ink, ink)
	_quad(points, colors, indices, line_index * 9 + 1, bl, bl + side, el + side, el, ink, clear, clear, ink)
	_quad(points, colors, indices, line_index * 9 + 2, br, br - side, er - side, er, ink, clear, clear, ink)
	_quad(points, colors, indices, line_index * 9 + 3, bl, bl + cap, br + cap, br, ink, clear, clear, ink)
	_quad(points, colors, indices, line_index * 9 + 4, el, el - cap, er - cap, er, ink, clear, clear, ink)
	_quad(points, colors, indices, line_index * 9 + 5, bl, bl + cap, bl + side + cap, bl + side, ink, clear, clear, clear)
	_quad(points, colors, indices, line_index * 9 + 6, br, br + cap, br - side + cap, br - side, ink, clear, clear, clear)
	_quad(points, colors, indices, line_index * 9 + 7, el, el - cap, el + side - cap, el + side, ink, clear, clear, clear)
	_quad(points, colors, indices, line_index * 9 + 8, er, er - cap, er - side - cap, er - side, ink, clear, clear, clear)

static func prepare(source: Array) -> Dictionary:
	var output: Array = []
	var i := 0
	var eligible_lines := 0
	var grouped_lines := 0
	var singletons := 0
	var unsupported_lines := 0
	var groups := 0
	var vertices := 0
	var index_count := 0
	var run_sizes: Dictionary = {}
	while i < source.size():
		if not eligible(source[i]):
			if source[i][0] == "line":
				unsupported_lines += 1
			output.append(source[i])
			i += 1
			continue
		var end := i + 1
		while end < source.size() and eligible(source[end]):
			end += 1
		var length := end - i
		eligible_lines += length
		run_sizes[length] = int(run_sizes.get(length, 0)) + 1
		if length < MIN_RUN:
			output.append(source[i])
			singletons += 1
		else:
			var points := PackedVector2Array()
			var colors := PackedColorArray()
			var indices := PackedInt32Array()
			points.resize(length * 36)
			colors.resize(length * 36)
			indices.resize(length * 54)
			for index in range(i, end):
				_write_line(points, colors, indices, source[index], index - i)
			output.append(["triangles", indices, points, colors])
			grouped_lines += length
			groups += 1
			vertices += points.size()
			index_count += indices.size()
		i = end
	# Keep the measured hairline optimization; never apply wide multiline
	# grouping to the remaining independent-line fallbacks.
	var thin := StrokeBatch.prepare(output, true, false)
	var hairlines: int = thin.stats.grouped_source_entries
	return {"commands": thin.commands, "stats": {"backend": "triangle_array",
		"source_entries": source.size(), "emitted_entries": thin.commands.size(),
		"eligible_lines": eligible_lines, "grouped_lines": grouped_lines,
		"singleton_lines": singletons, "unsupported_lines": unsupported_lines,
		"triangle_groups": groups, "run_sizes": run_sizes,
		"vertices": vertices, "indices": index_count, "triangles": grouped_lines * 18,
		"hairline_runs": thin.stats.hairline_runs, "hairline_source_entries": hairlines,
		"fallback_entries": source.size() - grouped_lines - hairlines}}
