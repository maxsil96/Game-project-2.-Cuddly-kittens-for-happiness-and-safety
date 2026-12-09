extends Control
## Standalone graphical diagnostic scene. Uses the real application and its
## installed station composition; never loads/saves a gameplay session.
const AppScene = preload("res://main.tscn")
const State = preload("res://simulation/station_state.gd")
const Report = preload("res://simulation/debug/profile_report.gd")
const PAGES := ["home", "data", "electrical", "communications", "logistics", "logistics_service"]
const WARMUP_US := 2000000
const SAMPLE_US := 10000000
const PROTOCOL := "shared-graphics-v1"
const PANEL_PROTOCOL := "comms-body-grouping-v3"
const PANEL_MODES := ["displays","bays","registers","body"]
@export var panel_comparison := false
var _panel_at_start: Dictionary = {}
var test_mode := false
var app
var baseline: Dictionary = {}
var rows: Array[Dictionary] = []
var environment: Dictionary = {}
var index := 0
var publications := 0
var _running := false
var _start_us := 0
var _warmup_until := 0
var _sample_start := -1
var _last_us := 0
var _first_second := 0
var _first_publications := 0
var _frozen_start: Dictionary = {}
var _gaps: Array[int] = []
var _draw_sum := 0
var _draw_max := 0
var _object_sum := 0
var _primitive_sum := 0
var _canvas_samples := 0
var _cases: Array[Dictionary] = []

# Reverse both page and mode order on the second pass to reduce systematic
# warmup/order bias. Every case starts with the same branch-local snapshot.
static func case_plan() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for repeat in range(2):
		for step in range(PAGES.size()):
			var page: String = PAGES[step if repeat == 0 else PAGES.size() - 1 - step]
			for mode in range(2):
				result.append({"page": page, "frozen": mode == 1 if repeat == 0 else mode == 0, "repeat": repeat + 1})
	return result

static func panel_case_plan() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for repeat in range(2):
		for step in range(PANEL_MODES.size()):
			var mode: String = PANEL_MODES[step if repeat == 0 else PANEL_MODES.size()-1-step]
			for phase in range(2):
				result.append({"page":"communications","frozen":phase == 1 if repeat == 0 else phase == 0,"repeat":repeat+1,"panel":mode})
	return result

func _ready() -> void:
	set_process(false)
	app = AppScene.instantiate()
	add_child(app)
	app.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	app.set_process_input(false)
	app.station_session.set_config_paused(true)
	app.station_session.readings_changed.connect(_published)
	app.station_session.set_time_rate(1)
	baseline = app.station_session.state.export_state()
	_cases = panel_case_plan() if panel_comparison else case_plan()
	if test_mode:
		app.station_session.set_physics_process(false)
		return
	if DisplayServer.get_name() == "headless":
		_show_result("Graphical benchmark requires a real display.")
		return
	# Do not save preference overrides; retain user's resolution, palette
	# and normal FPS overlay. Uncap both builds by the same mechanism.
	app.preferences.vsync_enabled = false
	app._graphics_uncapped = true
	app._apply_rendering_preferences()
	# The real application may apply window geometry deferred at startup.
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().create_timer(1.0).timeout
	if not is_inside_tree():
		return
	environment = Report.metadata()
	environment.merge(app._profile_environment(), true)
	environment["protocol"] = PANEL_PROTOCOL if panel_comparison else PROTOCOL
	environment["fixture"] = {"scenario": "fresh production station, baked orbital catalogue",
		"initial_scenario_second": app.station_session.state.scenario_seconds(),
		"catalogue": baseline.catalogue.duplicate(true), "warmup_us": WARMUP_US,
		"sample_us": SAMPLE_US, "case_count": _cases.size()}
	environment["fps_overlay"] = app.preferences.show_fps
	environment["embedded"] = Engine.is_embedded_in_editor()
	environment["vsync_actual"] = int(DisplayServer.window_get_vsync_mode())
	if Engine.max_fps != 0 or int(environment.vsync_actual) != int(DisplayServer.VSYNC_DISABLED):
		_show_result("Uncapped / VSync OFF could not be established. Run as a standalone window.")
		return
	_start_us = Time.get_ticks_usec()
	_running = true
	_start_case()
	set_process(_running)

func _published() -> void:
	publications += 1

# Normal and frozen tests differ only in whether station advancement and
# its consequent publications occur. The real instrument remains rendered.
func prepare_case(spec: Dictionary) -> String:
	app.station_session.set_config_paused(true)
	var candidate := State.new()
	var problem := candidate.restore_candidate(baseline)
	if not problem.is_empty():
		return problem
	if candidate.export_state() != baseline:
		return "fixture restore mismatch"
	app.station_session.state = candidate
	app._reset_loaded_workspaces()
	app.page = spec.page
	app._notice = "GRAPHICS COMPARE %02d/%02d // ESC CANCEL" % [index + 1, _cases.size()]
	app._render()
	app.station_session.set_config_paused(spec.frozen)
	app._update_status()
	if app._rendered_page != spec.page:
		return "incorrect instrument"
	if spec.has("panel"):
		return app._communications.configure_panel_comparison(spec.panel,test_mode)
	return ""

func _start_case() -> void:
	var problem := prepare_case(_cases[index])
	if not problem.is_empty():
		_finish(problem)
		return
	_warmup_until = Time.get_ticks_usec() + WARMUP_US
	_sample_start = -1
	_gaps.clear()
	_draw_sum = 0
	_draw_max = 0
	_object_sum = 0
	_primitive_sum = 0
	_canvas_samples = 0
	_frozen_start = {}
	_panel_at_start = {}

func _input(event: InputEvent) -> void:
	# Block all gameplay input, including while preparing and after results.
	get_viewport().set_input_as_handled()
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if _running:
			_finish("cancelled")
		else:
			get_tree().quit()

func _process(_delta: float) -> void:
	if not _running:
		return
	if str(get_window().size) != environment.window_size or str(app.get_viewport_rect().size) != environment.resolution:
		_finish("window geometry changed")
		return
	if not Engine.is_embedded_in_editor() and not get_window().has_focus():
		_finish("window focus lost")
		return
	var now := Time.get_ticks_usec()
	if now < _warmup_until:
		return
	if _sample_start < 0:
		_first_second = app.station_session.state.elapsed_seconds()
		_first_publications = publications
		if _cases[index].frozen:
			_frozen_start = app.station_session.state.export_state()
		if panel_comparison:
			if not _panel_owners_match(_cases[index].panel):
				_finish("panel candidate fell back before sampling")
				return
			_panel_at_start = app._communications.panel_comparison_metrics()
		_sample_start = Time.get_ticks_usec()
		_last_us = _sample_start
		return
	var gap := now - _last_us
	if gap <= 0:
		return
	_last_us = now
	_gaps.append(gap)
	if _gaps.size() % 15 == 0:
		var viewport := get_viewport()
		var draws := viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
		var objects := viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS, Viewport.RENDER_INFO_OBJECTS_IN_FRAME)
		var primitives := viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
		if draws > 0 and objects >= 0 and primitives >= 0:
			_draw_sum += draws
			_draw_max = maxi(_draw_max, draws)
			_object_sum += objects
			_primitive_sum += primitives
			_canvas_samples += 1
	var duration := now - _sample_start
	if duration < SAMPLE_US:
		return
	var row := _cases[index].duplicate()
	row["wall_us"] = duration
	row["frames"] = _gaps.size()
	row["mean_fps"] = float(_gaps.size()) * 1000000.0 / float(duration)
	row["advanced_seconds"] = app.station_session.state.elapsed_seconds() - _first_second
	row["publications"] = publications - _first_publications
	_gaps.sort()
	row["p50_us"] = _percentile(_gaps, 0.5)
	row["p95_us"] = _percentile(_gaps, 0.95)
	row["p99_us"] = _percentile(_gaps, 0.99)
	row["max_gap_us"] = _gaps[-1]
	row["canvas_samples"] = _canvas_samples
	if _canvas_samples > 0:
		row["canvas_draw_calls_mean"] = float(_draw_sum) / _canvas_samples
		row["canvas_draw_calls_max"] = _draw_max
		row["canvas_objects_mean"] = float(_object_sum) / _canvas_samples
		row["canvas_primitives_mean"] = float(_primitive_sum) / _canvas_samples
	if panel_comparison:
		if not _panel_owners_match(_cases[index].panel):
			_finish("panel candidate fell back during sampling")
			return
		var current: Dictionary = app._communications.panel_comparison_metrics()
		row["panel_paint_entry_and_warmup"] = _panel_at_start.duplicate()
		var sampled: Dictionary = {}
		for key in current:
			sampled[key] = int(current[key])-int(_panel_at_start.get(key,0))
		row["panel_paint_sample"] = sampled
		row["panel_cap_count"] = app._communications._panel_cap_ids.size()
		row["panel_face_count"] = app._communications._faceplates.size()
		row["panel_cap_grouped"] = is_instance_valid(app._communications._panel_cap_bank)
		row["panel_face_grouped"] = is_instance_valid(app._communications._panel_face_bank)
		row["panel_header_grouped"] = app._communications._panel_header_active
		row["panel_supply_grouped"] = is_instance_valid(app._communications._panel_supply_bank) and app._communications._panel_supply_bank.active
		row["panel_header_windows"] = app._communications._panel_header_plan.get("windows",[]).size()
		row["panel_supply_windows"] = app._communications._panel_supply_bank.current.size() if row.panel_supply_grouped else 0
		row["panel_bays_grouped"] = app._communications._panel_body_active
		row["panel_bay_count"] = app._communications._panel_body_plan.size() if row.panel_bays_grouped else 0
		row["panel_registers_grouped"] = app._communications._panel_register_grouped
	rows.append(row)
	if row.frozen:
		if row.advanced_seconds != 0 or row.publications != 0 or app.station_session.state.export_state() != _frozen_start:
			_finish("frozen case changed authoritative state or published")
			return
	elif row.advanced_seconds <= 0 or row.publications <= 0:
		_finish("normal case did not advance and publish")
		return
	index += 1
	if index == _cases.size():
		_finish("")
	else:
		_start_case()

func _panel_owners_match(mode: String) -> bool:
	var comms = app._communications
	return is_instance_valid(comms._panel_cap_bank) and is_instance_valid(comms._panel_face_bank) and comms._panel_header_active and is_instance_valid(comms._panel_supply_bank) and comms._panel_supply_bank.active and comms._panel_body_active == (mode in ["bays","body"]) and comms._panel_register_grouped == (mode in ["registers","body"])

static func _percentile(sorted: Array[int], fraction: float) -> int:
	if sorted.is_empty():
		return 0
	return sorted[clampi(ceili(float(sorted.size()) * fraction) - 1, 0, sorted.size() - 1)]

func _finish(reason: String) -> void:
	_running = false
	set_process(false)
	app.station_session.set_config_paused(true)
	var result := environment.duplicate(true)
	result.merge({"mode": "shared_graphics_compare", "case": "comms_panel_grouping" if panel_comparison else "shared_instruments",
		"instrumented": false, "interrupted": not reason.is_empty(), "error": reason,
		"wall_us": Time.get_ticks_usec() - _start_us, "comparisons": rows.duplicate(true)}, true)
	var written := Report.write(result)
	var status := "COMPLETE" if reason.is_empty() else "INTERRUPTED: " + reason
	if written.ok:
		status += "\n" + str(written.path)
	else:
		status += "\nEXPORT FAILED: " + str(written.error)
	_show_result(status)

func _show_result(status: String) -> void:
	app.hide()
	app.station_session.set_config_paused(true)
	var backing := ColorRect.new()
	backing.color = Color("#15110b")
	add_child(backing)
	backing.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var message := Label.new()
	message.text = "MERIDIAN // SHARED GRAPHICS COMPARISON\n\n" + status + "\n\nESC TO EXIT"
	message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.add_theme_color_override("font_color", Color("#e2b878"))
	backing.add_child(message)
	message.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
