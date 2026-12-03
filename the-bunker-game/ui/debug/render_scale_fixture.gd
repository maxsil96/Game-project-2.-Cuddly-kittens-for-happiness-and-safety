extends Control
## Detached, deterministic instrument-shaped presentation workload. Not station state.
const Palettes = preload("res://ui/palettes.gd")
const GaugeBatch = preload("res://ui/gauge_batch.gd")
const PreparedStroke = preload("res://ui/prepared_stroke.gd")
const MeshSurface = preload("res://ui/retained_mesh_surface.gd")
const CANVAS := Vector2(960, 450)
const VERSION := 1
const MODULE_COMMANDS := 26
const MODULE_TEXT := 10
var modules: int
var backend: String
var palette: String
var states: Array[bool] = []
var tick := 0
var geometry: Array = []
var lettering: Array = []
var spans: Array = []
var backgrounds: Array = []
var plan: Dictionary = {}
var gauge_stats: Dictionary = {}
var previous_runs: Array = []
var fragments: Array = []
var projection := Vector2.ZERO
var surface: Control
var text_surface: Control
var capture = null
var metrics: Dictionary = {}
var geometry_draws := 0
var text_draws := 0
var geometry_done_us := 0
var text_done_us := 0
var _pending := false
var _font := Palettes.technical_font()

func _init(count: int = 8, mode: String = "PREP", colors: String = "amber") -> void:
	modules = count
	backend = mode
	palette = colors
	for i in range(count):
		states.append(false)
		fragments.append({})

static func columns(count: int) -> int:
	return 8 if count == 32 else 4

static func rows(count: int) -> int:
	return floori(float(count) / columns(count))

static func origin(index: int, count: int) -> Vector2:
	var cols := columns(count)
	var row_count := rows(count)
	return Vector2((index % cols + 0.5) * 960.0 / cols - 52.0, (floori(float(index) / cols) + 0.5) * 416.0 / row_count - 48.0 + 20.0)

static func module_geometry(index: int, count: int, active: bool, colors: String) -> Dictionary:
	var p := origin(index, count)
	var ink := Palettes.color(colors, "accent" if active else "muted")
	var frame := Palettes.color(colors, "border_bright")
	var bg := Palettes.color(colors, "panel")
	var g: Array = [
		["line", p + Vector2(12, 0), p + Vector2(12, 8), ink, 1.2],
		["line", p + Vector2(12, 16), p + Vector2(12, 24), ink, 1.2],
		["circle", p + Vector2(12, 8), 1.7, ink],
		["circle", p + Vector2(12, 16), 1.7, ink],
		["line", p + Vector2(12, 8), p + Vector2(12 if active else 18, 16), ink, 1.2],
		["line", p + Vector2(12, 24), p + Vector2(68, 24), ink, 1.2],
		["rect", Rect2(p + Vector2(32, 13), Vector2(22, 18)), bg, true, -1.0],
		["line", p + Vector2(35, 18), p + Vector2(50, 26), ink, 1.2],
		["polygon", PackedVector2Array([p + Vector2(70, 24), p + Vector2(64, 21), p + Vector2(64, 27)]), ink],
		["rect", Rect2(p + Vector2(32, 13), Vector2(22, 18)), frame, false, 1.0],
		["line", p + Vector2(70, 24), p + Vector2(88, 24), ink, 1.2],
		["line", p + Vector2(88, 24), p + Vector2(88, 2), ink, 1.2],
		["arc", p + Vector2(88, 8), 5.0, 0.0, PI, 12, frame, 1.0, true],
		["polyline", PackedVector2Array([p + Vector2(73, 2), p + Vector2(78, 6), p + Vector2(82, 2)]), frame, 1.0, true],
		["rect", Rect2(p + Vector2(1, 1), Vector2(102, 94)), frame, false, -1.0]]
	var start := g.size()
	var gauge_origin := p + Vector2(5, 33)
	for cell in range(6):
		var pos := gauge_origin + Vector2(cell * 12.0, 0)
		g.append(["rect", Rect2(pos, Vector2(10.5, 6)), frame, false, -1.0])
		if cell < 5:
			var width := 10.5 if cell < 4 else (8.0 if active else 3.0)
			g.append(["rect", Rect2(pos, Vector2(width, 6)), ink, true, -1.0])
	return {"geometry": g, "background": 6, "span": {"id": "U-%02d" % (index + 1), "start": start, "end": g.size(), "origin": gauge_origin, "count": 6, "pitch": 12.0, "width": 10.5, "height": 6.0}}

static func module_text(index: int, count: int, active: bool, sample: int, colors: String) -> Array:
	var p := origin(index, count)
	var ink := Palettes.color(colors, "text_bright")
	var muted := Palettes.color(colors, "muted")
	var values: Array[String] = ["U-%02d" % (index + 1), "ON" if active else "STBY", "T%04d" % (320 + index + sample), "P%04d" % (250 + sample), "F%04d" % (110 + index + sample), "C%04d" % (900 - sample), "R%04d" % (120 + sample), "L%04d" % (500 + index + sample), "COND", "OK"]
	var out: Array = []
	for i in range(values.size()):
		out.append([p + Vector2(4 + (i % 2) * 50, 49 + floori(float(i) / 2.0) * 10.5), values[i], 11, ink if i % 2 == 0 else muted])
	return out

# Stable ordered source and provenance; no cloning of already prepared arrays.
func _assemble_geometry() -> void:
	geometry = []
	spans = []
	backgrounds = []
	var cols := columns(modules)
	var frame := Palettes.color(palette, "border_bright")
	for row in range(rows(modules)):
		var p := origin(row * cols, modules)
		geometry.append(["line", Vector2(12, p.y), Vector2(948, p.y), frame, 1.2])
		for col in range(cols):
			var i := row * cols + col
			var entry: Dictionary = fragments[i].value
			var offset := geometry.size()
			geometry.append_array(entry.geometry)
			var span: Dictionary = entry.span.duplicate()
			span.start += offset
			span.end += offset
			spans.append(span)
			backgrounds.append(offset + int(entry.background))

func _assemble_text() -> void:
	lettering = [[Vector2(12, 14), "SYNTHETIC PROCESS NETWORK // %d UNITS" % modules, 12, Palettes.color(palette, "text_bright")],
		[Vector2(12, 447), "DETACHED PRESENTATION FIXTURE / NO STATION CONNECTION", 11, Palettes.color(palette, "muted")]]
	for i in range(modules):
		lettering.append_array(module_text(i, modules, states[i], tick, palette))

# Pure deterministic state advance; one event never changes more than its named regime.
func advance(phase: String, ordinal: int) -> void:
	tick += 1
	if phase == "sparse":
		var i := ordinal % modules
		states[i] = not states[i]
	elif phase == "broad":
		for i in range(modules):
			states[i] = not states[i]
	refresh(false)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	surface = MeshSurface.new() if backend == "RES" else Control.new()
	text_surface = Control.new()
	for layer in [surface, text_surface]:
		layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(layer)
		layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	surface.draw.connect(_draw_geometry)
	text_surface.draw.connect(_draw_lettering)
	resized.connect(_schedule_rebuild)
	set_notify_transform(true)
	_schedule_rebuild()

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and is_inside_tree() and is_instance_valid(surface):
		_schedule_rebuild()

func _schedule_rebuild() -> void:
	if _pending:
		return
	_pending = true
	call_deferred("_deferred_rebuild")

func _deferred_rebuild() -> void:
	_pending = false
	if is_inside_tree() and size.x > 0 and size.y > 0:
		refresh(true)

func factor() -> float:
	return minf(size.x / CANVAS.x, size.y / CANVAS.y)

func _projection() -> Vector2:
	var viewport := get_viewport()
	var window := viewport as Window
	if window == null or window != get_tree().root or DisplayServer.get_name() == "headless" or Engine.is_embedded_in_editor() or window.is_embedded() or window.content_scale_mode != Window.CONTENT_SCALE_MODE_CANVAS_ITEMS or viewport.msaa_2d != Viewport.MSAA_DISABLED or viewport.is_snap_2d_transforms_to_pixel_enabled() or viewport.is_snap_2d_vertices_to_pixel_enabled() or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		return Vector2.ZERO
	var f := factor()
	var design := Transform2D(0.0, Vector2.ONE * f, 0.0, (size - CANVAS * f) * 0.5)
	return GaugeBatch.projected_scale(viewport.get_final_transform() * surface.get_global_transform_with_canvas() * design, f > 0.0)

func _begin(id: String) -> void:
	if capture != null:
		capture.begin_scope("ui.scale." + id)

func _end() -> void:
	if capture != null:
		capture.end_scope()

func _add(key: String, value: int = 1) -> void:
	metrics[key] = int(metrics.get(key, 0)) + value

func refresh(layout_changed: bool = false) -> void:
	_begin("author")
	var changed := 0
	for i in range(modules):
		var entry: Dictionary = fragments[i]
		if entry.is_empty() or entry.state != states[i]:
			fragments[i] = {"state": states[i], "value": module_geometry(i, modules, states[i], palette)}
			changed += 1
	_add("compositions")
	_add("geometry_sections_collected", changed)
	_add("geometry_sections_reused", modules - changed)
	_add("text_sections_collected", modules)
	if changed > 0:
		_assemble_geometry()
	_assemble_text()
	_end()
	var next_projection := _projection()
	if changed > 0 or layout_changed or next_projection != projection or plan.is_empty():
		_begin("prepare")
		if layout_changed or next_projection != projection:
			previous_runs = []
		projection = next_projection
		_begin("gauge")
		var gauge := GaugeBatch.prepare(geometry, spans, projection, backgrounds)
		gauge_stats = gauge.stats
		_end()
		plan = PreparedStroke.prepare(gauge.commands, true, "shapes", gauge.authorized_backgrounds, previous_runs)
		previous_runs = plan.get("runs", [])
		for key in plan.get("reuse", {}):
			_add("prepared_" + key, int(plan.reuse[key]))
		_add("preparations")
		_end()
		surface.queue_redraw()
	text_surface.queue_redraw()

func _draw_geometry() -> void:
	var f := factor()
	if f <= 0.0:
		return
	_begin("replay")
	surface.draw_set_transform((size - CANVAS * f) * 0.5, 0.0, Vector2.ONE * f)
	var guard := _projection() != projection
	var commands: Array = geometry if guard else plan.get("commands", geometry)
	if guard:
		_add("guard_fallbacks")
		_schedule_rebuild()
	var resource := surface as MeshSurface
	if resource != null:
		resource.begin_replay()
	for command in commands:
		match command[0]:
			"triangles":
				_add("prepared_submissions")
				_add("submitted_vertices", command[2].size())
				_add("submitted_indices", command[1].size())
				if resource != null:
					resource.submit_triangle(command, capture, "ui.scale.resources")
				else:
					RenderingServer.canvas_item_add_triangle_array(surface.get_canvas_item(), command[1], command[2], command[3])
					_add("array_submissions")
			"line":
				surface.draw_line(command[1], command[2], command[3], command[4], true)
			"circle":
				surface.draw_circle(command[1], command[2], command[3])
			"rect":
				surface.draw_rect(command[1], command[2], command[3], command[4])
			"multiline":
				surface.draw_multiline(command[1], command[2], command[3], command[4])
			"arc":
				surface.draw_arc(command[1], command[2], command[3], command[4], command[5], command[6], command[7], command[8])
			"polyline":
				surface.draw_polyline(command[1], command[2], command[3], command[4])
			"polygon":
				surface.draw_colored_polygon(command[1], command[2])
	surface.draw_set_transform(Vector2.ZERO)
	if resource != null:
		var work := resource.end_replay()
		for key in ["created_groups", "reused_groups", "created_vertices", "reused_vertices", "created_indices", "reused_indices", "mesh_draws", "array_fallbacks"]:
			var metric: String = "mesh_draws" if key == "mesh_draws" else "mesh_" + key
			_add(metric, int(work.get(key, 0)))
		_add("array_submissions", int(work.array_fallbacks))
		metrics["mesh_live_resources"] = work.live_resources
		metrics["mesh_peak_resources"] = maxi(int(metrics.get("mesh_peak_resources", 0)), int(work.peak_resources))
		for reason in work.fallback_reasons:
			_add("mesh_fallback_" + reason, int(work.fallback_reasons[reason]))
	_add("geometry_draws")
	geometry_draws += 1
	geometry_done_us = Time.get_ticks_usec()
	_end()

func _draw_lettering() -> void:
	var f := factor()
	if f <= 0.0:
		return
	_begin("text")
	text_surface.draw_set_transform((size - CANVAS * f) * 0.5, 0.0, Vector2.ONE * f)
	for entry in lettering:
		text_surface.draw_string(_font, entry[0], entry[1], HORIZONTAL_ALIGNMENT_LEFT, -1, entry[2], entry[3])
	text_surface.draw_set_transform(Vector2.ZERO)
	text_draws += 1
	text_done_us = Time.get_ticks_usec()
	_add("text_draws")
	_end()

func layout_report() -> Dictionary:
	var kinds: Dictionary = {}
	var chars := 0
	for command in geometry:
		kinds[command[0]] = int(kinds.get(command[0], 0)) + 1
	for entry in lettering:
		chars += str(entry[1]).length()
	return {"modules": modules, "source_entries": geometry.size(), "source_types": kinds, "text_entries": lettering.size(), "text_characters": chars, "text_sizes": [11, 12], "design_extent": str(CANVAS), "logical_extent": str(size), "projected_scale": str(projection), "gauge_stats": gauge_stats.duplicate(true), "prepared_stats": plan.get("stats", {}).duplicate(true)}
