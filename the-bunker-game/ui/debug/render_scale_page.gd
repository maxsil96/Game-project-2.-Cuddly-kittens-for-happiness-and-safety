extends VBoxContainer
## Opt-in graphical benchmark. Owns fixture, timing and result; never the station.
signal back_requested
const Fixture = preload("res://ui/debug/render_scale_fixture.gd")
const Profiler = preload("res://simulation/debug/simulation_profiler.gd")
const Report = preload("res://simulation/debug/profile_report.gd")
const CommandButton = preload("res://ui/command_button.gd")
const Palettes = preload("res://ui/palettes.gd")
const SUITE := [[8, "PREP"], [8, "RES"], [16, "RES"], [16, "PREP"], [32, "PREP"], [32, "RES"]]
const LOCALITY := [[32, "PREP", "WHOLE"], [32, "PREP", "ROW"], [32, "RES", "ROW"], [32, "RES", "WHOLE"]]
const ENTRY_COMPARE := [[32, "PREP", "ROW", "FORCE"], [32, "PREP", "ROW", "EQUAL"], [32, "RES", "ROW", "EQUAL"], [32, "RES", "ROW", "FORCE"]]
const REPRESENTATIVE := [[8, "PREP", "ROW", "EQUAL"], [8, "RES", "ROW", "EQUAL"], [16, "RES", "ROW", "EQUAL"], [16, "PREP", "ROW", "EQUAL"]]
const REPRESENTATIVE_PHASES := ["entry", "idle", "activity", "mixed"]
const MIXED_REGIMES := ["text", "sparse", "text", "sparse", "text", "broad", "text", "sparse", "text", "sparse", "text", "broad"]
const MIXED_SPARSE := [1, 3, 7, 9]
const PHASES := ["entry", "idle", "text", "sparse", "broad", "neutral_1", "repeat_1", "neutral_2", "repeat_2"]
const SAMPLE_LIMIT := 20000
const SECOND := 1000000
const UPDATES := 6
var running := false
var result: Dictionary = {}
var palette: String
var environment_source: Callable
var station_snapshot: Callable
var _station_before: Dictionary = {}
var _workspace: Control
var _options: VBoxContainer
var _actions: HBoxContainer
var _status: Label
var _summary: TextEdit
var _cancel: Button
var _export: Button
var _back: Button
var _fixture: Fixture
var _warmup: Label
var _selected_count := 8
var _selected_backend := "PREP"
var _selected_partition := "WHOLE"
var _partition_button: Button
var _selected_policy := "FORCE"
var _policy_button: Button
var _count_button: Button
var _backend_button: Button
var _cases: Array = []
var _representative := false
var _case_index := 0
var _phase_index := -1
var _phase := ""
var _case: Dictionary = {}
var _capture: Profiler
var _suite_start := 0
var _phase_start := 0
var _frame_us := 0
var _samples: Array[int] = []
var _gap_count := 0
var _gap_max := 0
var _canvas_count := 0
var _canvas_draw_total := 0
var _canvas_draw_max := 0
var _canvas_objects_total := 0
var _canvas_primitives_total := 0
var _events: Array = []
var _pending_event: Dictionary = {}
var _applied := 0
var _next_due := 0
var _entry_ready_us := -1
var _entry_next_frame_us := -1
var _entry_construct_us := 0
var _window_size := Vector2i.ZERO
var _viewport_size := Vector2.ZERO
var _expected_extent := Vector2.ZERO
var _expected_projection := Vector2.ZERO
var _expected_cap := 0

func _init(colors: String, metadata: Callable, snapshot: Callable) -> void:
	palette = colors
	environment_source = metadata
	station_snapshot = snapshot

func _button(parent: Control, caption: String, callback: Callable) -> Button:
	var button := CommandButton.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size.y = 29
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.set_command_binding([caption])
	button.command_pressed.connect(callback)
	parent.add_child(button)
	return button

func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 4)
	_options = VBoxContainer.new()
	add_child(_options)
	var selectors := HBoxContainer.new()
	_options.add_child(selectors)
	_count_button = _button(selectors, "SCALE: 1X", _cycle_count)
	_backend_button = _button(selectors, "BACKEND: PREP", _cycle_backend)
	_partition_button = _button(selectors, "PARTITION: WHOLE", _cycle_partition)
	_policy_button = _button(selectors, "ENTRY: FORCE", _cycle_policy)
	_button(selectors, "PREVIEW", _preview)
	var runs := HBoxContainer.new()
	_options.add_child(runs)
	_button(runs, "RUN CASE", func() -> void: start([[_selected_count, _selected_backend, _selected_partition, _selected_policy]]))
	_button(runs, "RUN SUITE", func() -> void: start(SUITE))
	_button(runs, "RUN LOCALITY", func() -> void: start(LOCALITY))
	_button(runs, "RUN ENTRY", func() -> void: start(ENTRY_COMPARE))
	_button(runs, "RUN ACTIVE", func() -> void: start(REPRESENTATIVE, true))
	_button(runs, "PREVIEW ACT", func() -> void: _preview(true))
	_status = Label.new()
	_status.text = "DETACHED GRAPHICAL FIXTURE / LIVE STATION PAUSED"
	_status.add_theme_font_size_override("font_size", 12)
	_status.add_theme_color_override("font_color", Palettes.color(palette, "accent"))
	add_child(_status)
	_workspace = Control.new()
	_workspace.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_workspace.clip_contents = true
	add_child(_workspace)
	_summary = TextEdit.new()
	_summary.editable = false
	_summary.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_summary.add_theme_font_size_override("font_size", 12)
	_summary.text = "PREVIEW OR RUN THE SIX-CASE SUITE.\nNo station commands, simulated seconds or save changes."
	add_child(_summary)
	_workspace.hide()
	_actions = HBoxContainer.new()
	add_child(_actions)
	_cancel = _button(_actions, "CANCEL RUN", cancel)
	_export = _button(_actions, "EXPORT JSON / TXT", _export_result)
	_back = _button(_actions, "BACK / DEBUG", back)
	_cancel.disabled = true
	_export.disabled = true
	set_process(false)

func _cycle_count() -> void:
	_selected_count = 16 if _selected_count == 8 else (32 if _selected_count == 16 else 8)
	_count_button.text = "SCALE: %dX" % roundi(_selected_count / 8.0)
	_count_button.set_command_binding([_count_button.text])

func _cycle_backend() -> void:
	_selected_backend = "RES" if _selected_backend == "PREP" else "PREP"
	_backend_button.text = "BACKEND: " + _selected_backend
	_backend_button.set_command_binding([_backend_button.text])

func _cycle_partition() -> void:
	_selected_partition = "ROW" if _selected_partition == "WHOLE" else "WHOLE"
	_partition_button.text = "PARTITION: " + _selected_partition
	_partition_button.set_command_binding([_partition_button.text])

func _cycle_policy() -> void:
	_selected_policy = "EQUAL" if _selected_policy == "FORCE" else "FORCE"
	_policy_button.text = "ENTRY: " + _selected_policy
	_policy_button.set_command_binding([_policy_button.text])

func _destroy_fixture() -> void:
	if is_instance_valid(_fixture):
		_fixture.capture = null
		_workspace.remove_child(_fixture)
		_fixture.queue_free()
		_fixture = null

func _preview(active: bool = false) -> void:
	if running:
		return
	_destroy_fixture()
	_summary.hide()
	_workspace.show()
	_fixture = Fixture.new(_selected_count, _selected_backend, palette, _selected_partition, _selected_policy, active)
	_workspace.add_child(_fixture)
	_fixture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fixture.set_activity_running(active)
	_status.text = "PREVIEW / %d UNITS / %s / %s / %s%s" % [_selected_count, _selected_backend, _selected_partition, _selected_policy, " / ACTIVE" if active else ""]

func start(cases: Array, representative: bool = false) -> void:
	if running or cases.is_empty():
		return
	for entry in cases:
		if not entry is Array or entry.size() not in [2, 3, 4] or entry[0] not in [8, 16, 32] or entry[1] not in ["PREP", "RES"] or (entry.size() >= 3 and entry[2] not in ["WHOLE", "ROW"]) or (entry.size() == 4 and entry[3] not in ["FORCE", "EQUAL"]):
			return
	_destroy_fixture()
	_station_before = station_snapshot.call() if station_snapshot.is_valid() else {}
	_representative = representative
	_cases = cases.duplicate(true)
	for entry in _cases:
		if entry.size() == 2:
			entry.append("WHOLE")
		if entry.size() == 3:
			entry.append("FORCE")
	_case_index = 0
	_case = {}
	_phase_index = -1
	_phase = "warmup"
	_suite_start = Time.get_ticks_usec()
	_phase_start = _suite_start
	_frame_us = 0
	_window_size = get_window().size
	_viewport_size = get_viewport_rect().size
	_expected_cap = Engine.max_fps
	result = Report.metadata()
	if environment_source.is_valid():
		result.merge(environment_source.call(), true)
	result.merge({"mode": "presentation_scale", "case": "process_network", "fixture_version": Fixture.VERSION, "instrumented": true,
		"geometry_mode": "detached_fixture", "mesh_backend": "per_case", "case_order": _cases.duplicate(true), "workload": "representative" if _representative else "isolated", "cases": [], "status": "running", "interrupted": false}, true)
	# Live Electrical mode is not the selected fixture backend.
	for key in ["shape_factor", "narrow_invalidation", "section_invalidation", "prepared_reuse", "retained_mesh_resources", "regional_geometry", "render_omit", "service_geometry_mode"]:
		result.erase(key)
	running = true
	_options.hide()
	_summary.hide()
	_workspace.show()
	_cancel.disabled = false
	_export.disabled = true
	_back.disabled = true
	_status.text = "FONT WARMUP / LIVE STATION PAUSED"
	_warmup = Label.new()
	_warmup.text = "U-0123456789 ON STBY T P F C R L COND OK SYNTHETIC PROCESS NETWORK"
	_warmup.add_theme_font_override("font", Palettes.technical_font())
	_warmup.add_theme_font_size_override("font_size", 11)
	_workspace.add_child(_warmup)
	set_process(true)

func _start_case() -> void:
	_case = {"modules": int(_cases[_case_index][0]), "scale": int(_cases[_case_index][0]) / 8.0, "backend": str(_cases[_case_index][1]), "partition": str(_cases[_case_index][2]), "entry_policy": str(_cases[_case_index][3]), "phases": [], "status": "running"}
	_phase_index = 0
	_begin_phase("entry")

func _begin_phase(name: String) -> void:
	_phase = name
	_status.text = "%d/%d // %d UNITS / %s / %s / %s / %s" % [_case_index + 1, _cases.size(), _case.modules, _case.backend, _case.partition, _case.entry_policy, name.to_upper()]
	_capture = Profiler.new()
	_samples = []
	_gap_count = 0
	_gap_max = 0
	_canvas_count = 0
	_canvas_draw_total = 0
	_canvas_draw_max = 0
	_canvas_objects_total = 0
	_canvas_primitives_total = 0
	_events = []
	_pending_event = {}
	_applied = 0
	_entry_ready_us = -1
	_entry_next_frame_us = -1
	_entry_construct_us = 0
	_phase_start = Time.get_ticks_usec()
	_frame_us = _phase_start if name == "entry" or name.begins_with("repeat") else 0
	_next_due = _phase_start
	if name.begins_with("neutral"):
		_destroy_fixture()
	elif name == "entry" or name.begins_with("repeat"):
		_destroy_fixture()
		_capture.begin_scope("ui.scale.construct")
		var before := Time.get_ticks_usec()
		_fixture = Fixture.new(_case.modules, _case.backend, palette, _case.partition, _case.entry_policy, _representative)
		_fixture.capture = _capture
		_fixture.trace_enabled = true
		_fixture.trace_start_us = _phase_start
		_workspace.add_child(_fixture)
		_fixture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_entry_construct_us = Time.get_ticks_usec() - before
		_capture.end_scope()
	else:
		_fixture.metrics = {}
		_fixture.capture = _capture
		_fixture.trace_enabled = false
		_fixture.set_activity_running(name in ["activity", "mixed"])

func _sample_gap(now: int) -> void:
	if _frame_us > 0:
		var gap := now - _frame_us
		_gap_count += 1
		_gap_max = maxi(_gap_max, gap)
		if _samples.size() < SAMPLE_LIMIT:
			_samples.append(gap)
		if _gap_count % 15 == 0 and DisplayServer.get_name() != "headless":
			var viewport := get_viewport()
			var draws := viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
			var objects := viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS, Viewport.RENDER_INFO_OBJECTS_IN_FRAME)
			var primitives := viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
			if draws > 0 and objects >= 0 and primitives >= 0:
				_canvas_count += 1
				_canvas_draw_total += draws
				_canvas_draw_max = maxi(_canvas_draw_max, draws)
				_canvas_objects_total += objects
				_canvas_primitives_total += primitives
	_frame_us = now

static func percentile(sorted: Array[int], fraction: float) -> int:
	return sorted[clampi(ceili(sorted.size() * fraction) - 1, 0, sorted.size() - 1)] if not sorted.is_empty() else 0

func _phase_report(now: int) -> Dictionary:
	var sorted := _samples.duplicate()
	sorted.sort()
	var frames := {"count": _gap_count, "sample_count": sorted.size(), "truncated": _gap_count > SAMPLE_LIMIT,
		"p50_us": percentile(sorted, 0.5), "p95_us": percentile(sorted, 0.95), "p99_us": percentile(sorted, 0.99), "max_us": _gap_max, "canvas_samples": _canvas_count}
	if _canvas_count > 0:
		frames.merge({"canvas_draw_calls_mean": float(_canvas_draw_total) / _canvas_count, "canvas_draw_calls_max": _canvas_draw_max, "canvas_objects_mean": float(_canvas_objects_total) / _canvas_count, "canvas_primitives_mean": float(_canvas_primitives_total) / _canvas_count})
	var row := {"phase": _phase, "wall_us": now - _phase_start, "frames": frames, "events": _events.duplicate(true),
		"applied_updates": _applied, "completed_updates": _events.size(), "scope_report": _capture.report()}
	if not _pending_event.is_empty():
		row["pending_event"] = _pending_event.duplicate(true)
	if is_instance_valid(_fixture):
		row["work"] = _fixture.metrics.duplicate(true)
		row["layout"] = _fixture.layout_report()
	if _phase == "entry" or _phase.begins_with("repeat"):
		row.merge({"construct_us": _entry_construct_us, "first_draw_callback_us": _entry_ready_us, "first_observed_frame_us": _entry_next_frame_us})
		if is_instance_valid(_fixture):
			row["entry_trace"] = _fixture.entry_trace.duplicate(true)
			row["entry_trace_dropped"] = _fixture.trace_dropped
	return row

func _update_count() -> int:
	return MIXED_REGIMES.size() if _phase == "mixed" else UPDATES

# Distributed sparse events, one module per row in succession; same deterministic
# sequence for both backends. Broad events change all modules in one update.
func _event_spec(ordinal: int) -> Dictionary:
	if _phase != "mixed":
		return {"regime": _phase, "module": ordinal}
	var regime: String = MIXED_REGIMES[ordinal]
	var module := 0
	if regime == "sparse":
		var index := MIXED_SPARSE.find(ordinal)
		module = (index % Fixture.rows(_fixture.modules)) * Fixture.columns(_fixture.modules) + index % Fixture.columns(_fixture.modules)
	return {"regime": regime, "module": module}

func _finish_phase(now: int) -> void:
	if _phase in ["idle", "activity"] and _representative:
		if int(_fixture.metrics.get("geometry_draws", 0)) != 0 or int(_fixture.metrics.get("text_draws", 0)) != 0 or int(_fixture.metrics.get("preparations", 0)) != 0:
			_finish("unexpected_idle_work")
			return
	if _phase in ["activity", "mixed"] and int(_fixture.metrics.get("activity_frames", 0)) <= 0:
		_finish("missing_activity")
		return
	if _phase in ["text", "sparse", "broad", "mixed"]:
		var expected_geometry := 0
		for ordinal in range(_update_count()):
			var spec := _event_spec(ordinal)
			expected_geometry += _fixture.expected_regions(spec.regime, spec.module).size()
		if _applied != _update_count() or _events.size() != _update_count() or int(_fixture.metrics.get("geometry_draws", 0)) != expected_geometry or int(_fixture.metrics.get("text_draws", 0)) != _update_count():
			_finish("unexpected_phase_work")
			return
	_case.phases.append(_phase_report(now))
	_phase_index += 1
	var phases: Array = REPRESENTATIVE_PHASES if _representative else PHASES
	if _phase_index < phases.size():
		_begin_phase(phases[_phase_index])
		return
	_case.status = "complete"
	result.cases.append(_case)
	_case = {}
	_destroy_fixture()
	_case_index += 1
	if _case_index == _cases.size():
		_finish("complete")
	else:
		_start_case()

func _is_entry() -> bool:
	return _phase == "entry" or _phase.begins_with("repeat")

func _process(_delta: float) -> void:
	if not running:
		return
	var now := Time.get_ticks_usec()
	if get_window().size != _window_size or get_viewport_rect().size != _viewport_size or Engine.max_fps != _expected_cap:
		_finish("environment_changed")
		return
	if _phase == "warmup":
		if now - _phase_start >= 2 * SECOND:
			_workspace.remove_child(_warmup)
			_warmup.queue_free()
			_warmup = null
			_start_case()
		return
	_sample_gap(now)
	if _is_entry():
		if _entry_ready_us < 0 and _fixture.entry_coherent():
			_entry_ready_us = maxi(_fixture.geometry_done_us, _fixture.text_done_us) - _phase_start
			_entry_next_frame_us = now - _phase_start
			_fixture._trace("first_coherent_observed")
		if _entry_ready_us >= 0 and _fixture.entry_coherent() and now - _phase_start >= 2 * SECOND:
			_expected_extent = _fixture.size
			_expected_projection = _fixture.projection
			_finish_phase(now)
		elif now - _phase_start > 10 * SECOND:
			_finish("entry_timeout")
		return
	if _phase.begins_with("neutral"):
		if now - _phase_start >= SECOND:
			_finish_phase(now)
		return
	if not is_instance_valid(_fixture) or _fixture.size != _expected_extent or _fixture._projection() != _expected_projection:
		_finish("layout_changed")
		return
	if _phase in ["idle", "activity"]:
		if now - _phase_start >= 10 * SECOND:
			_finish_phase(now)
		return
	if not _pending_event.is_empty():
		var expected: Array = _pending_event.expected_regions
		var actual: Array[int] = []
		for id in range(_fixture.region_count()):
			var delta: int = _fixture.region_draws[id] - int(_pending_event.region_draws_before[id])
			if delta > 1 or (delta > 0 and id not in expected):
				_finish("unexpected_region_draw")
				return
			if delta == 1:
				actual.append(id)
		var geometry_ready: bool = actual == expected
		var text_ready: bool = _fixture.text_draws > int(_pending_event.text_before)
		if geometry_ready and text_ready and _fixture.entry_coherent():
			var done := _fixture.text_done_us
			if not expected.is_empty():
				done = maxi(done, _fixture.geometry_done_us)
			_pending_event["draw_callbacks_us"] = done - int(_pending_event.applied_us)
			_pending_event["observed_frame_us"] = now - int(_pending_event.applied_us)
			_pending_event["geometry_draws"] = _fixture.geometry_draws - int(_pending_event.geometry_before)
			_pending_event["actual_regions"] = actual
			_pending_event["text_draws"] = _fixture.text_draws - int(_pending_event.text_before)
			if int(_pending_event.geometry_draws) != expected.size() or int(_pending_event.text_draws) != 1:
				_finish("unexpected_draw_count")
				return
			_events.append(_pending_event)
			_pending_event = {}
		elif now - int(_pending_event.applied_us) > 10 * SECOND:
			_finish("update_timeout")
			return
		else:
			return
	if now < _next_due:
		return
	if _applied >= _update_count():
		_finish_phase(now)
		return
	var ideal := _phase_start + _applied * SECOND
	var spec := _event_spec(_applied)
	_pending_event = {"ordinal": _applied, "regime": spec.regime, "module": spec.module, "applied_us": now, "lateness_us": maxi(0, now - ideal),
		"expected_regions": _fixture.expected_regions(spec.regime, spec.module), "region_draws_before": _fixture.region_draws.duplicate(), "geometry_before": _fixture.geometry_draws, "text_before": _fixture.text_draws}
	_fixture.advance(spec.regime, spec.module)
	_applied += 1
	_next_due = now + SECOND

func _finish(status: String) -> void:
	if not running:
		return
	var now := Time.get_ticks_usec()
	if is_instance_valid(_warmup):
		_workspace.remove_child(_warmup)
		_warmup.queue_free()
		_warmup = null
	if not _case.is_empty():
		_case.phases.append(_phase_report(now))
		_case.status = status
		result.cases.append(_case)
		_case = {}
	_destroy_fixture()
	running = false
	set_process(false)
	var unchanged: bool = station_snapshot.is_valid() and station_snapshot.call() == _station_before
	result["station_unchanged"] = unchanged
	result["wall_us"] = now - _suite_start
	result["status"] = status if unchanged else "station_changed"
	result["correctness"] = "station export unchanged; fixture assertions in smoke tests" if unchanged else "station export changed"
	result["interrupted"] = result.status != "complete"
	_options.show()
	_workspace.hide()
	_summary.show()
	_summary.text = Report.summary(result)
	_status.text = "BENCHMARK / " + str(result.status).to_upper()
	_cancel.disabled = true
	_export.disabled = false
	_back.disabled = false

func cancel() -> void:
	_finish("cancelled")

func back() -> void:
	if running:
		cancel()
	else:
		back_requested.emit()

func _export_result() -> void:
	if running or result.is_empty():
		return
	var written := Report.write(result)
	_status.text = "EXPORTED / " + str(written.path).get_file() if written.ok else "EXPORT FAILED / " + str(written.error)

func _exit_tree() -> void:
	# Parent navigation/quit removes owned fixture; no capture survives page lifetime.
	running = false
	set_process(false)
