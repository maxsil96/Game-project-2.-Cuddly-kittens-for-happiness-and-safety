extends RefCounted
## Opt-in, owner-local timing capture. No gameplay state, signals or save fields.
## Inclusive timings include nested scopes; exclusive timings subtract children.
const SAMPLE_LIMIT := 36000
const SPIKE_LIMIT := 10
var _names: Array[String] = []
var _starts: Array[int] = []
var _children: Array[int] = []
var _scopes: Dictionary = {}
var _samples: Array[int] = []
var _spikes: Array[Dictionary] = []
var _step_count := 0
var _step_total := 0
var _step_max := 0
var _frame_count := 0
var _frame_max := 0
# At most four aggregate buckets (two destinations, first/repeat in capture).
# The next two frame-start gaps may include work unrelated to navigation.
const NAVIGATION_GAPS := 2
var _navigation_visits: Dictionary = {}
var _navigation_frames: Dictionary = {}
var _navigation_bucket := ""
var _navigation_remaining := 0
# Fixed buckets, bounded samples. Frame gaps include pacing and engine work,
# not GPU timings. Exclude the two entry gaps from steady-state measurements.
const GRAPHICS_BUCKETS := ["electrical.cached", "electrical.native", "electrical.direct", "electrical.batched", "electrical.mesh", "electrical.mixed", "electrical.gauge", "electrical.arrows", "electrical.shapes", "service.cached", "service.native", "service.batched", "service.regional"]
const CANVAS_SAMPLE_INTERVAL := 15
var _graphics_bucket := ""
var _graphics: Dictionary = {}
var _graphics_samples: Dictionary = {}

# Elapsed intervals only. The electrical.solve scope also includes command solves.
var _solver_execution := {"steps": 0, "reused": 0, "fallback": 0,
	"reference": 0, "fallback_reasons": {}}

func record_solver_execution(kind: String, reason: String = "") -> void:
	_solver_execution.steps += 1
	_solver_execution[kind] += 1
	if kind == "fallback":
		var reasons: Dictionary = _solver_execution.fallback_reasons
		reasons[reason] = int(reasons.get(reason, 0)) + 1
func begin_scope(id: String) -> void:
	_names.append(id)
	_children.append(0)
	_starts.append(Time.get_ticks_usec())

func end_scope() -> int:
	var now := Time.get_ticks_usec()
	assert(not _names.is_empty(), "Unbalanced profiling scope")
	var id: String = _names.pop_back()
	var start: int = _starts.pop_back()
	var child: int = _children.pop_back()
	var duration := maxi(0, now - start)
	if not _children.is_empty():
		_children[_children.size() - 1] += duration
	if not _scopes.has(id):
		_scopes[id] = {"calls": 0, "inclusive_us": 0, "exclusive_us": 0, "max_us": 0}
	var row: Dictionary = _scopes[id]
	row.calls += 1
	row.inclusive_us += duration
	row.exclusive_us += maxi(0, duration - child)
	row.max_us = maxi(row.max_us, duration)
	return duration

func record_step(duration: int, station_second: int) -> void:
	_step_count += 1
	_step_total += duration
	_step_max = maxi(_step_max, duration)
	if _samples.size() < SAMPLE_LIMIT:
		_samples.append(duration)
	if _spikes.size() < SPIKE_LIMIT or duration > int(_spikes.back().us):
		_spikes.append({"station_second": station_second, "us": duration})
		_spikes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.us) > int(b.us))
		if _spikes.size() > SPIKE_LIMIT:
			_spikes.pop_back()

func _graphics_row(bucket: String) -> Dictionary:
	if not _graphics.has(bucket):
		_graphics[bucket] = {"gap_count": 0, "max_gap_us": 0,
			"composition_count": 0, "geometry_updates": 0, "text_updates": 0,
			"geometry_commands": {}, "text_commands": 0, "layout": {},
			"canvas_samples": 0, "canvas_draw_calls_total": 0, "canvas_draw_calls_max": 0,
			"canvas_objects_total": 0, "canvas_primitives_total": 0}
		_graphics_samples[bucket] = []
	return _graphics[bucket]

func record_navigation(destination: String, geometry_mode: String = "cached") -> void:
	if destination not in ["electrical", "service"]:
		cancel_navigation_window()
		return
	var visits := int(_navigation_visits.get(destination, 0))
	_navigation_visits[destination] = visits + 1
	_navigation_bucket = destination + (".first" if visits == 0 else ".repeat")
	_navigation_remaining = NAVIGATION_GAPS
	_graphics_bucket = destination + "." + geometry_mode
	if _graphics_bucket not in GRAPHICS_BUCKETS:
		_graphics_bucket = ""
	else:
		_graphics_row(_graphics_bucket)
	if not _navigation_frames.has(_navigation_bucket):
		_navigation_frames[_navigation_bucket] = {"visits": 0, "gaps": 0, "max_gap_us": 0}
	_navigation_frames[_navigation_bucket].visits += 1

func cancel_navigation_window() -> void:
	_navigation_remaining = 0
	_navigation_bucket = ""
	_graphics_bucket = ""

# True requests a sparse sample of the main viewport's last-frame counters.
func record_frame_gap(duration: int) -> bool:
	_frame_count += 1
	_frame_max = maxi(_frame_max, duration)
	if _navigation_remaining > 0:
		var row: Dictionary = _navigation_frames[_navigation_bucket]
		row.gaps += 1
		row.max_gap_us = maxi(row.max_gap_us, duration)
		_navigation_remaining -= 1
		return false
	if _graphics_bucket.is_empty():
		return false
	var graphics: Dictionary = _graphics_row(_graphics_bucket)
	graphics.gap_count += 1
	graphics.max_gap_us = maxi(graphics.max_gap_us, duration)
	var samples: Array = _graphics_samples[_graphics_bucket]
	if samples.size() < SAMPLE_LIMIT:
		samples.append(duration)
	return int(graphics.gap_count) % CANVAS_SAMPLE_INTERVAL == 0

func record_canvas_sample(draw_calls: int, objects: int, primitives: int) -> void:
	if _graphics_bucket.is_empty() or draw_calls <= 0 or objects < 0 or primitives < 0:
		return
	var row: Dictionary = _graphics_row(_graphics_bucket)
	row.canvas_samples += 1
	row.canvas_draw_calls_total += draw_calls
	row.canvas_draw_calls_max = maxi(row.canvas_draw_calls_max, draw_calls)
	row.canvas_objects_total += objects
	row.canvas_primitives_total += primitives

# A transient replay used the original native commands rather than an
# outdated gauge plan. Do not count it as a triangle submission.
func record_gauge_guard_fallback(bucket: String = "electrical.gauge", reason: String = "other", resize_pending: bool = false, rebuild_pending: bool = false, empty_source: bool = false) -> void:
	if bucket not in ["electrical.gauge", "electrical.arrows", "electrical.shapes"]:
		return
	var row := _graphics_row(bucket)
	row["gauge_guard_replay_fallbacks"] = int(row.get("gauge_guard_replay_fallbacks", 0)) + 1
	var reasons: Dictionary = row.get("gauge_guard_reasons", {})
	var key := reason if reason in ["no_plan", "unsupported_to_supported", "supported_to_unsupported", "scale_changed"] else "other"
	reasons[key] = int(reasons.get(key, 0)) + 1
	row["gauge_guard_reasons"] = reasons
	row["gauge_guard_resize_pending"] = int(row.get("gauge_guard_resize_pending", 0)) + int(resize_pending)
	row["gauge_guard_rebuild_pending"] = int(row.get("gauge_guard_rebuild_pending", 0)) + int(rebuild_pending)
	row["gauge_guard_empty_source"] = int(row.get("gauge_guard_empty_source", 0)) + int(empty_source)

func record_section_changes(changes: Dictionary) -> void:
	var row := _graphics_row("electrical.shapes")
	var totals: Dictionary = row.get("section_change_kinds", {})
	for id in changes:
		var counts: Dictionary = totals.get(id, {})
		var kind: String = changes[id]
		counts[kind] = int(counts.get(kind, 0)) + 1
		totals[id] = counts
	row["section_change_kinds"] = totals

func record_geometry_change(kind: String, gauges: Array, accepted: int) -> void:
	var row := _graphics_row("electrical.shapes")
	var counts: Dictionary = row.get("geometry_change_kinds", {})
	counts[kind] = int(counts.get(kind, 0)) + 1
	row["geometry_change_kinds"] = counts
	var changed: Dictionary = row.get("changed_gauges", {})
	for id in gauges:
		changed[id] = int(changed.get(id, 0)) + 1
	row["changed_gauges"] = changed
	if kind == "fill_only" and accepted == 3:
		row["fill_only_all_spans_accepted"] = int(row.get("fill_only_all_spans_accepted", 0)) + 1

func record_preparation_work(work: Dictionary) -> void:
	var row := _graphics_row("electrical.shapes")
	var totals: Dictionary = row.get("preparation_work", {})
	for key in ["generated_groups", "reused_groups", "generated_vertices", "reused_vertices", "generated_indices", "reused_indices"]:
		totals[key] = int(totals.get(key, 0)) + int(work.get(key, 0))
	row["preparation_work"] = totals

func record_sections(collected: Array[String], reused: Array[String]) -> void:
	var row := _graphics_row("electrical.shapes")
	row["section_assembly_passes"] = int(row.get("section_assembly_passes", 0)) + 1
	row["sections_collected"] = int(row.get("sections_collected", 0)) + collected.size()
	row["sections_reused"] = int(row.get("sections_reused", 0)) + reused.size()
	var counts: Dictionary = row.get("section_counts", {})
	for id in collected + reused:
		var entry: Dictionary = counts.get(id, {"collected": 0, "reused": 0})
		var key := "collected" if id in collected else "reused"
		entry[key] += 1
		counts[id] = entry
	row["section_counts"] = counts

# Bounded combinations of the eight fixed reasons; distinguish requests
# that actually reach a full or partial collection boundary.
func record_invalidation_pass(reasons: Array[String], partial: bool) -> void:
	if reasons.is_empty():
		return
	var row := _graphics_row("electrical.shapes")
	var ordered := reasons.duplicate()
	ordered.sort()
	var key := ("partial:" if partial else "full:") + ",".join(ordered)
	var counts: Dictionary = row.get("invalidation_passes", {})
	counts[key] = int(counts.get(key, 0)) + 1
	row["invalidation_passes"] = counts

func record_region_work(key: String, count: int = 1, bucket: String = "electrical.shapes") -> void:
	if bucket not in ["electrical.shapes", "service.regional"]:
		return
	var row := _graphics_row(bucket)
	var totals: Dictionary = row.get("region_work", {})
	totals[key] = int(totals.get(key, 0)) + count
	row["region_work"] = totals

func record_invalidation_request(bucket: String, reason: String) -> void:
	if bucket != "electrical.shapes":
		return
	var row := _graphics_row(bucket)
	var counts: Dictionary = row.get("invalidation_requests", {})
	var key := reason if reason in ["header", "footer", "telemetry", "selection", "resize", "transform", "guard"] else "full"
	counts[key] = int(counts.get(key, 0)) + 1
	row["invalidation_requests"] = counts

func record_partial_text(bucket: String, header: bool, footer: bool, changed: bool, text_count: int) -> void:
	if bucket != "electrical.shapes":
		return
	var row := _graphics_row(bucket)
	row["partial_text_passes"] = int(row.get("partial_text_passes", 0)) + 1
	row["partial_header_passes"] = int(row.get("partial_header_passes", 0)) + int(header)
	row["partial_footer_passes"] = int(row.get("partial_footer_passes", 0)) + int(footer)
	row.text_updates += int(changed)
	row.text_commands = text_count

# Actual script submission requests; not GPU upload timings. Each ordinary
# native draw-list replay can recreate the engine-owned polygon buffers.
func record_mesh_resources(work: Dictionary) -> void:
	var row := _graphics_row("electrical.shapes")
	var totals: Dictionary = row.get("mesh_resource_work", {})
	for key in ["created_groups", "reused_groups", "created_vertices", "reused_vertices", "created_indices", "reused_indices", "mesh_draws", "array_fallbacks"]:
		totals[key] = int(totals.get(key, 0)) + int(work.get(key, 0))
	totals["live_resources"] = int(work.get("live_resources", 0))
	totals["peak_resources"] = maxi(int(totals.get("peak_resources", 0)), int(work.get("peak_resources", 0)))
	var reasons: Dictionary = totals.get("fallback_reasons", {})
	for reason in work.get("fallback_reasons", {}):
		reasons[reason] = int(reasons.get(reason, 0)) + int(work.fallback_reasons[reason])
	totals["fallback_reasons"] = reasons
	row["mesh_resource_work"] = totals

func record_triangle_submission(groups: int, vertices: int, indices: int, bucket: String = "electrical.mesh", mesh_groups: int = 0) -> void:
	if bucket not in ["electrical.mesh", "electrical.mixed", "electrical.gauge", "electrical.arrows", "electrical.shapes"]:
		return
	var row := _graphics_row(bucket)
	var mesh_count := clampi(mesh_groups, 0, groups)
	var array_count := groups - mesh_count
	row["prepared_replays"] = int(row.get("prepared_replays", 0)) + 1
	row["prepared_submission_requests"] = int(row.get("prepared_submission_requests", 0)) + groups
	row["mesh_submission_requests"] = int(row.get("mesh_submission_requests", 0)) + mesh_count
	row["triangle_replays"] = int(row.get("triangle_replays", 0)) + int(array_count > 0 or groups == 0)
	row["triangle_submission_requests"] = int(row.get("triangle_submission_requests", 0)) + array_count
	row["submitted_vertices"] = int(row.get("submitted_vertices", 0)) + vertices
	row["submitted_indices"] = int(row.get("submitted_indices", 0)) + indices

# Command counts describe the latest composition, not GPU primitives. Text
# counts are overlay entries (not glyphs); electrical header is drawn separately.
func record_composition(bucket: String, geometry: Array, text_count: int, geometry_changed: bool, text_changed: bool, layout: Dictionary) -> void:
	if bucket not in GRAPHICS_BUCKETS:
		return
	var row: Dictionary = _graphics_row(bucket)
	row.composition_count += 1
	row.geometry_updates += int(geometry_changed)
	row.text_updates += int(text_changed)
	var counts: Dictionary = {}
	for command in geometry:
		var kind: String = command[0]
		counts[kind] = int(counts.get(kind, 0)) + 1
	row.geometry_commands = counts
	row.text_commands = text_count
	row.layout = layout.duplicate(true)

func _graphics_report() -> Dictionary:
	var result := _graphics.duplicate(true)
	for bucket in result:
		var row: Dictionary = result[bucket]
		var sorted: Array[int] = []
		sorted.assign(_graphics_samples[bucket])
		sorted.sort()
		row.sample_count = sorted.size()
		row.samples_truncated = int(row.gap_count) > SAMPLE_LIMIT
		row.p50_us = _percentile(sorted, 0.5)
		row.p95_us = _percentile(sorted, 0.95)
		row.p99_us = _percentile(sorted, 0.99)
		if int(row.canvas_samples) > 0:
			row.canvas_draw_calls_mean = float(row.canvas_draw_calls_total) / int(row.canvas_samples)
			row.canvas_objects_mean = float(row.canvas_objects_total) / int(row.canvas_samples)
			row.canvas_primitives_mean = float(row.canvas_primitives_total) / int(row.canvas_samples)
			# Legacy schema-1 names were misleading: same topology count, not vertices.
			row.canvas_vertices_mean = row.canvas_primitives_mean
		row.canvas_vertices_total = row.canvas_primitives_total
	return result

static func _percentile(samples: Array[int], fraction: float) -> int:
	if samples.is_empty():
		return 0
	return samples[clampi(ceili(samples.size() * fraction) - 1, 0, samples.size() - 1)]

func report() -> Dictionary:
	assert(_names.is_empty(), "Capture must end at a coherent boundary")
	var sorted: Array[int] = _samples.duplicate()
	sorted.sort()
	var rows: Array[Dictionary] = []
	var exclusive_total := 0
	for id in _scopes:
		exclusive_total += int(_scopes[id].exclusive_us)
	for id in _scopes:
		var row: Dictionary = _scopes[id].duplicate()
		row["scope"] = id
		row["mean_us"] = float(row.inclusive_us) / maxi(1, int(row.calls))
		row["exclusive_percent"] = 100.0 * float(row.exclusive_us) / maxi(1, exclusive_total)
		rows.append(row)
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.exclusive_us) > int(b.exclusive_us))
	var result := {"scopes": rows, "exclusive_total_us": exclusive_total,
		"steps": {"count": _step_count, "total_us": _step_total,
			"mean_us": float(_step_total) / maxi(1, _step_count), "median_us": _percentile(sorted, 0.5),
			"p95_us": _percentile(sorted, 0.95), "p99_us": _percentile(sorted, 0.99),
			"max_us": _step_max, "sample_count": sorted.size(), "samples_truncated": _step_count > SAMPLE_LIMIT,
			"worst": _spikes.duplicate(true)},
		"frames": {"count": _frame_count, "max_gap_us": _frame_max,
			"navigation": _navigation_frames.duplicate(true), "graphics": _graphics_report()},
		"solver_execution": _solver_execution.duplicate(true)}
	return result
