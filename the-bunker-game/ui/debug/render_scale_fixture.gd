extends Control
## Detached, deterministic instrument-shaped presentation workload. Not station state.
const Palettes = preload("res://ui/palettes.gd")
const GaugeBatch = preload("res://ui/gauge_batch.gd")
const PreparedStroke = preload("res://ui/prepared_stroke.gd")
const MeshSurface = preload("res://ui/retained_mesh_surface.gd")
const CANVAS := Vector2(960, 450)
const VERSION := 4
const ACTIVITY_PER_MODULE := 2
const TRACE_LIMIT := 96
const MODULE_COMMANDS := 26
const MODULE_TEXT := 10
var modules: int
var backend: String
var partition: String
var entry_policy: String
var with_activity: bool
var activity_surface: MultiMeshInstance2D
var activity_mesh: MultiMesh
var activity_running := false
var _activity_start_us := 0
var _layout_key: Array = []
var regions: Array[Dictionary] = []
var region_draws: Array[int] = []
var trace_enabled := false
var entry_trace: Array = []
var trace_dropped := 0
var trace_start_us := 0
var text_display_tick := -1
var text_display_transform := Transform2D.IDENTITY
var _live_meshes := 0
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

func _init(count: int = 8, mode: String = "PREP", colors: String = "amber", grouping: String = "WHOLE", policy: String = "FORCE", include_activity: bool = false) -> void:
	modules = count
	backend = mode
	palette = colors
	partition = grouping
	entry_policy = policy
	with_activity = include_activity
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

# Ordered contiguous row ranges; the original source remains authoritative.
func _source_range(first_row: int, end_row: int) -> Dictionary:
	var source: Array = []
	var local_spans: Array = []
	var masks: Array = []
	var cols := columns(modules)
	var frame := Palettes.color(palette, "border_bright")
	for row in range(first_row, end_row):
		var p := origin(row * cols, modules)
		source.append(["line", Vector2(12, p.y), Vector2(948, p.y), frame, 1.2])
		for col in range(cols):
			var i := row * cols + col
			var entry: Dictionary = fragments[i].value
			var offset := source.size()
			source.append_array(entry.geometry)
			var span: Dictionary = entry.span.duplicate()
			span.start += offset
			span.end += offset
			local_spans.append(span)
			masks.append(offset + int(entry.background))
	return {"geometry": source, "spans": local_spans, "backgrounds": masks}

func region_count() -> int:
	return rows(modules) if partition == "ROW" else 1

func expected_regions(phase: String, ordinal: int) -> Array[int]:
	var out: Array[int] = []
	if phase == "sparse":
		out.append(floori(float(ordinal % modules) / columns(modules)) if partition == "ROW" else 0)
	elif phase == "broad":
		for i in range(region_count()):
			out.append(i)
	return out

func design_transform() -> Transform2D:
	var f := factor()
	return Transform2D(0.0, Vector2.ONE * f, 0.0, (size - CANVAS * f) * 0.5)

func _trace(kind: String, extra: Dictionary = {}) -> void:
	if not trace_enabled:
		return
	if entry_trace.size() >= TRACE_LIMIT:
		trace_dropped += 1
		return
	var row := {"event": kind, "us": Time.get_ticks_usec() - trace_start_us,
		"frame": Engine.get_process_frames(), "size": str(size), "design": str(design_transform()),
		"global_canvas": str(get_global_transform_with_canvas()) if is_inside_tree() else "",
		"projection": str(_projection()) if is_instance_valid(surface) and is_inside_tree() else "",
		"pending": _pending}
	row.merge(extra, true)
	entry_trace.append(row)

func entry_coherent() -> bool:
	if _pending or regions.size() != region_count() or lettering.is_empty() or text_display_tick != tick or text_display_transform != design_transform():
		return false
	for region in regions:
		var target: Control = region.target
		if region.plan.is_empty() or int(region.generation) != int(region.displayed_generation) or region.displayed_transform != design_transform() or region.projection != _projection(target):
			return false
	return true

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
	_trace("ready")
	for id in range(region_count()):
		var target: Control = MeshSurface.new() if backend == "RES" else Control.new()
		target.mouse_filter = Control.MOUSE_FILTER_IGNORE
		target.name = "GeometryRegion%d" % id
		regions.append({"target": target, "source": [], "spans": [], "backgrounds": [],
			"plan": {}, "gauge_stats": {}, "runs": [], "projection": Vector2.ZERO,
			"generation": 0, "displayed_generation": -1, "displayed_transform": Transform2D.IDENTITY,
			"live": 0})
		region_draws.append(0)
		add_child(target)
		target.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		target.draw.connect(_draw_region.bind(id))
	surface = regions[0].target
	if with_activity:
		_create_activity()
	set_process(false)
	text_surface = Control.new()
	text_surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(text_surface)
	text_surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	text_surface.draw.connect(_draw_lettering)
	resized.connect(_schedule_rebuild.bind("resize"))
	set_notify_transform(true)
	_schedule_rebuild("ready")

# Separate retained flow markers. These are fixture presentation only, not equipment
# state or simulated flow. The stationary control has the same visible instances.
func _create_activity() -> void:
	activity_surface = MultiMeshInstance2D.new()
	activity_surface.name = "ActivityMarkers"
	activity_surface.modulate = Palettes.color(palette, "accent")
	var quad := QuadMesh.new()
	quad.size = Vector2(3.0, 2.0)
	activity_mesh = MultiMesh.new()
	activity_mesh.transform_format = MultiMesh.TRANSFORM_2D
	activity_mesh.mesh = quad
	activity_mesh.instance_count = modules * ACTIVITY_PER_MODULE
	activity_surface.multimesh = activity_mesh
	add_child(activity_surface)
	_write_activity(0.0)

static func activity_position(index: int, count: int, elapsed: float) -> Vector2:
	var module := floori(float(index) / ACTIVITY_PER_MODULE)
	var offset := float(index % ACTIVITY_PER_MODULE) / ACTIVITY_PER_MODULE
	var phase := fposmod(elapsed * 0.65 + offset + float(module) * 0.137, 1.0)
	return origin(module, count) + Vector2(14.0 + phase * 52.0, 24.0)

func _write_activity(elapsed: float) -> void:
	for i in range(activity_mesh.instance_count):
		activity_mesh.set_instance_transform_2d(i, Transform2D(0.0, activity_position(i, modules, elapsed)))

func _layout_activity() -> void:
	if not is_instance_valid(activity_surface):
		return
	var design := design_transform()
	activity_surface.position = design.origin
	activity_surface.scale = Vector2.ONE * factor()

func set_activity_running(enabled: bool) -> void:
	if not with_activity or not is_instance_valid(activity_surface):
		return
	if enabled == activity_running:
		return
	activity_running = enabled
	if enabled:
		_activity_start_us = Time.get_ticks_usec()
	else:
		_write_activity(0.0)
	set_process(enabled)

func _process(_delta: float) -> void:
	if not activity_running or not is_visible_in_tree() or factor() <= 0.0:
		return
	_begin("activity")
	_write_activity(float(Time.get_ticks_usec() - _activity_start_us) / 1000000.0)
	_add("activity_frames")
	_add("activity_instances_written", activity_mesh.instance_count)
	_end()

func _notification(what: int) -> void:
	if not is_inside_tree() or not is_instance_valid(surface):
		return
	if what == NOTIFICATION_TRANSFORM_CHANGED:
		_schedule_rebuild("transform")
	elif entry_policy == "EQUAL" and what == NOTIFICATION_VISIBILITY_CHANGED:
		_layout_key.clear()
		if is_visible_in_tree():
			_schedule_rebuild("visible")
	elif entry_policy == "EQUAL" and what == NOTIFICATION_POST_ENTER_TREE:
		_layout_key.clear()
		_schedule_rebuild("attach")

func _exit_tree() -> void:
	_layout_key.clear()

# Exact effective inputs, not formatted trace strings. Include the complete
# transforms even when projection eligibility has the same ZERO sentinel.
func _effective_layout_key() -> Array:
	var key: Array = [size, design_transform(), get_viewport().get_final_transform(), get_global_transform_with_canvas(), text_surface.get_global_transform_with_canvas()]
	for region in regions:
		var target: Control = region.target
		key.append([target.size, target.get_global_transform_with_canvas(), _projection(target)])
	return key

func _schedule_rebuild(reason: String = "unknown") -> void:
	_trace("request", {"reason": reason})
	if _pending:
		return
	_pending = true
	call_deferred("_deferred_rebuild")

func _deferred_rebuild() -> void:
	_pending = false
	_trace("deferred")
	if not is_inside_tree() or size.x <= 0 or size.y <= 0:
		_layout_key.clear()
		return
	if entry_policy == "EQUAL":
		if not is_visible_in_tree():
			_layout_key.clear()
			return
		var key := _effective_layout_key()
		if not _layout_key.is_empty() and key == _layout_key and entry_coherent():
			_add("equivalent_layout_skips")
			_trace("equivalent_layout_skip")
			return
		_layout_key = key
	refresh(true)

func factor() -> float:
	return minf(size.x / CANVAS.x, size.y / CANVAS.y)

func _projection(target: Control = null) -> Vector2:
	var viewport := get_viewport()
	var window := viewport as Window
	if window == null or window != get_tree().root or DisplayServer.get_name() == "headless" or Engine.is_embedded_in_editor() or window.is_embedded() or window.content_scale_mode != Window.CONTENT_SCALE_MODE_CANVAS_ITEMS or viewport.msaa_2d != Viewport.MSAA_DISABLED or viewport.is_snap_2d_transforms_to_pixel_enabled() or viewport.is_snap_2d_vertices_to_pixel_enabled() or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		return Vector2.ZERO
	var f := factor()
	var design := Transform2D(0.0, Vector2.ONE * f, 0.0, (size - CANVAS * f) * 0.5)
	var item: Control = surface if target == null else target
	return GaugeBatch.projected_scale(viewport.get_final_transform() * item.get_global_transform_with_canvas() * design, f > 0.0)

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
	var dirty: Array[int] = []
	for i in range(modules):
		var entry: Dictionary = fragments[i]
		if entry.is_empty() or entry.state != states[i]:
			fragments[i] = {"state": states[i], "value": module_geometry(i, modules, states[i], palette)}
			changed += 1
			var id := floori(float(i) / columns(modules)) if partition == "ROW" else 0
			if id not in dirty:
				dirty.append(id)
	_add("compositions")
	_add("geometry_sections_collected", changed)
	_add("geometry_sections_reused", modules - changed)
	_add("text_sections_collected", modules)
	# Assemble only affected ranges. The WHOLE path has one range.
	for id in range(regions.size()):
		var region: Dictionary = regions[id]
		if id in dirty or region.source.is_empty():
			var source := _source_range(id if partition == "ROW" else 0, id + 1 if partition == "ROW" else rows(modules))
			region.source = source.geometry
			region.spans = source.spans
			region.backgrounds = source.backgrounds
	_assemble_text()
	_end()
	projection = _projection()
	var touched: Array[int] = []
	for id in range(regions.size()):
		var region: Dictionary = regions[id]
		var target: Control = region.target
		var next_projection := _projection(target)
		if id in dirty or layout_changed or next_projection != region.projection or region.plan.is_empty():
			_begin("prepare")
			if layout_changed or next_projection != region.projection:
				region.runs = []
			region.projection = next_projection
			_begin("gauge")
			var gauge := GaugeBatch.prepare(region.source, region.spans, next_projection, region.backgrounds)
			region.gauge_stats = gauge.stats
			_end()
			region.plan = PreparedStroke.prepare(gauge.commands, true, "shapes", gauge.authorized_backgrounds, region.runs)
			region.runs = region.plan.get("runs", [])
			region.generation = int(region.generation) + 1
			for key in region.plan.get("reuse", {}):
				_add("prepared_" + key, int(region.plan.reuse[key]))
			_add("preparations")
			_add("source_entries_prepared", region.source.size())
			_end()
			touched.append(id)
			_trace("prepared", {"region": id, "generation": region.generation, "source": region.source.size(), "plan_projection": str(region.projection), "layout_changed": layout_changed})
	# Retain the old public reference fields for existing WHOLE tests only.
	if partition == "WHOLE":
		geometry = regions[0].source
		spans = regions[0].spans
		backgrounds = regions[0].backgrounds
		plan = regions[0].plan
		gauge_stats = regions[0].gauge_stats
		previous_runs = regions[0].runs
	# All plans must exist before any region can draw the updated reading.
	for id in touched:
		var target: Control = regions[id].target
		_trace("queue_geometry", {"region": id})
		target.queue_redraw()
	if not touched.is_empty():
		for id in range(regions.size()):
			if id not in touched:
				_add("avoided_group_submissions", int(regions[id].plan.get("stats", {}).get("triangle_groups", 0)))
	_trace("queue_text", {"tick": tick})
	text_surface.queue_redraw()
	if layout_changed:
		_layout_activity()

func _draw_region(id: int) -> void:
	var f := factor()
	if f <= 0.0:
		_trace("empty_size_draw", {"region": id})
		return
	var region: Dictionary = regions[id]
	var target: Control = region.target
	_begin("replay")
	target.draw_set_transform((size - CANVAS * f) * 0.5, 0.0, Vector2.ONE * f)
	var actual_projection := _projection(target)
	var guard: bool = actual_projection != region.projection
	var commands: Array = region.source if guard else region.plan.get("commands", region.source)
	_trace("geometry_begin", {"region": id, "generation": region.generation, "guard": guard, "commands": commands.size(), "actual_projection": str(actual_projection), "plan_projection": str(region.projection)})
	if guard:
		_add("guard_fallbacks")
		_schedule_rebuild("guard")
	var resource := target as MeshSurface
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
					RenderingServer.canvas_item_add_triangle_array(target.get_canvas_item(), command[1], command[2], command[3])
					_add("array_submissions")
			"line":
				target.draw_line(command[1], command[2], command[3], command[4], true)
			"circle":
				target.draw_circle(command[1], command[2], command[3])
			"rect":
				target.draw_rect(command[1], command[2], command[3], command[4])
			"multiline":
				target.draw_multiline(command[1], command[2], command[3], command[4])
			"arc":
				target.draw_arc(command[1], command[2], command[3], command[4], command[5], command[6], command[7], command[8])
			"polyline":
				target.draw_polyline(command[1], command[2], command[3], command[4])
			"polygon":
				target.draw_colored_polygon(command[1], command[2])
	target.draw_set_transform(Vector2.ZERO)
	if resource != null:
		var work := resource.end_replay()
		for key in ["created_groups", "reused_groups", "created_vertices", "reused_vertices", "created_indices", "reused_indices", "mesh_draws", "array_fallbacks"]:
			var metric: String = "mesh_draws" if key == "mesh_draws" else "mesh_" + key
			_add(metric, int(work.get(key, 0)))
		_add("array_submissions", int(work.array_fallbacks))
		var untouched := _live_meshes - int(region.live)
		metrics["mesh_peak_resources"] = maxi(int(metrics.get("mesh_peak_resources", 0)), untouched + int(work.peak_resources))
		region.live = int(work.live_resources)
		_live_meshes = untouched + int(region.live)
		metrics["mesh_live_resources"] = _live_meshes
		for reason in work.fallback_reasons:
			_add("mesh_fallback_" + reason, int(work.fallback_reasons[reason]))
	_add("geometry_draws")
	geometry_draws += 1
	region_draws[id] += 1
	region.displayed_generation = -1 if guard or region.plan.is_empty() else region.generation
	region.displayed_transform = design_transform()
	geometry_done_us = Time.get_ticks_usec()
	_trace("geometry_end", {"region": id, "generation": region.displayed_generation})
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
	text_display_tick = tick
	text_display_transform = design_transform()
	text_done_us = Time.get_ticks_usec()
	_trace("text_end", {"tick": tick, "entries": lettering.size()})
	_add("text_draws")
	_end()

# Reporting/verification only: do not flatten untouched plans in timed updates.
func flattened_commands() -> Array:
	var result: Array = []
	for region in regions:
		result.append_array(region.plan.get("commands", []))
	return result

func _combined_stats(key: String) -> Dictionary:
	var result: Dictionary = {}
	for region in regions:
		var stats: Dictionary = region.gauge_stats if key == "gauge" else region.plan.get("stats", {})
		for field in stats:
			var value: Variant = stats[field]
			if field == "minimum_gap_pixels" or value is String or value is bool:
				result[field] = value
			elif value is int:
				result[field] = int(result.get(field, 0)) + int(value)
			elif value is Array:
				if not result.has(field):
					result[field] = []
				result[field].append_array(value)
			elif value is Dictionary:
				if not result.has(field):
					result[field] = {}
				for entry in value:
					result[field][entry] = int(result[field].get(entry, 0)) + int(value[entry])
	return result

func layout_report() -> Dictionary:
	var kinds: Dictionary = {}
	var chars := 0
	var count := 0
	var details: Array = []
	for id in range(regions.size()):
		var region: Dictionary = regions[id]
		count += region.source.size()
		for command in region.source:
			kinds[command[0]] = int(kinds.get(command[0], 0)) + 1
		details.append({"id": id, "source_entries": region.source.size(), "prepared_stats": region.plan.get("stats", {}), "gauge_stats": region.gauge_stats, "draws": region_draws[id], "generation": region.generation, "displayed_generation": region.displayed_generation, "projection": str(region.projection), "live_meshes": region.live})
	for entry in lettering:
		chars += str(entry[1]).length()
	return {"modules": modules, "partition": partition, "entry_policy": entry_policy, "activity_instances": modules * ACTIVITY_PER_MODULE if with_activity else 0, "activity_running": activity_running, "region_count": region_count(), "regions": details,
		"source_entries": count, "source_types": kinds, "text_entries": lettering.size(), "text_characters": chars, "text_sizes": [11, 12], "design_extent": str(CANVAS), "logical_extent": str(size), "projected_scale": str(projection), "gauge_stats": _combined_stats("gauge"), "prepared_stats": _combined_stats("prepared"), "live_meshes": _live_meshes}
