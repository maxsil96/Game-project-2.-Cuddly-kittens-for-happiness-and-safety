extends RefCounted
## Developer-only frame sampling for restored idle isolation and logistics
## workload sequences. Only explicitly timed samples attach model scopes.
const Profiler = preload("res://simulation/debug/simulation_profiler.gd")
const WARMUP_US := 1500000
const SAMPLE_US := 5000000
const BENCH_WARMUP_US := 2000000
const BENCH_SAMPLE_US := 10000000
const CASES := [
	{"id": "warehouse_normal", "page": "logistics_warehouse", "bucket": "warehouse.native", "frozen": false, "omit": "none"},
	{"id": "warehouse_frozen", "page": "logistics_warehouse", "bucket": "warehouse.native", "frozen": true, "omit": "none"},
	{"id": "service_normal", "page": "logistics_service", "bucket": "service.regional", "frozen": false, "omit": "none"},
	{"id": "service_frozen", "page": "logistics_service", "bucket": "service.regional", "frozen": true, "omit": "none"},
	{"id": "electrical_normal", "page": "electrical", "bucket": "electrical.shapes", "frozen": false, "omit": "none"},
	{"id": "electrical_frozen", "page": "electrical", "bucket": "electrical.shapes", "frozen": true, "omit": "none"},
	{"id": "comms_normal", "page": "communications", "bucket": "comms.native", "frozen": false, "omit": "none"},
	{"id": "comms_frozen", "page": "communications", "bucket": "comms.native", "frozen": true, "omit": "none"},
	{"id": "reclamation_normal", "page": "logistics_reclamation", "bucket": "reclamation.native", "frozen": false, "omit": "none"},
	{"id": "reclamation_frozen", "page": "logistics_reclamation", "bucket": "reclamation.native", "frozen": true, "omit": "none"},
	{"id": "reclamation_frozen_repeat", "page": "logistics_reclamation", "bucket": "reclamation.native", "frozen": true, "omit": "none"},
	{"id": "warehouse_native_lettering", "page": "logistics_warehouse", "bucket": "warehouse.native", "frozen": true, "omit": "native_lettering"},
	{"id": "warehouse_native_rails", "page": "logistics_warehouse", "bucket": "warehouse.native", "frozen": true, "omit": "native_rails"},
	{"id": "warehouse_frozen_repeat", "page": "logistics_warehouse", "bucket": "warehouse.native", "frozen": true, "omit": "none"},
]
var logistics_benchmark := false
var logistics_isolation := false
var logistics_timing := false
var comms_isolation := false
var _cases: Array = []
var index := 0
var rows: Array[Dictionary] = []
var error := ""
var _capture: Profiler
var _warmup_until := 0
var _sample_start := -1
var _last_frame := 0
var _sample_second := 0
var _frames := 0
var _rail_backend := ""
var _lettering_backend := ""
var _mimic_backend := ""
var _register_backend := ""

func _init(benchmark: bool = false, focused: bool = false, timing: bool = false, comms: bool = false) -> void:
	comms_isolation = comms and not benchmark and not timing and not focused
	logistics_timing = timing
	logistics_benchmark = benchmark or timing
	logistics_isolation = focused and not logistics_benchmark
	_cases = comms_cases() if comms_isolation else (timing_cases() if timing else (logistics_cases() if benchmark else (focused_cases() if logistics_isolation else CASES)))

# Only the COMMS overview. Reverse the full order for drift control;
# the all-instrument omission is deliberately not a sum of the old cases.
static func comms_cases() -> Array:
	var result := []
	var modes := ["none","without_instrumentation","without_antenna_art","without_net_art","without_structure","without_fixed_legends","without_routes","without_observed_overlays","without_body","shell_only"]
	for repeat in [1,2]:
		var ordered := modes.duplicate()
		if repeat == 2:
			ordered.reverse()
		for omit in ordered:
			result.append({"id":"comms_%s_p%d" % ["full" if omit == "none" else omit,repeat],"page":"communications","bucket":"comms.native","frozen":true,"omit":omit,"rate":1,"repeat":repeat})
	return result

# Identical fixtures in adjacent pairs; alternate OFF/ON order to reduce
# systematic instrumentation and host-order bias. No timing in warmup.
static func timing_cases() -> Array:
	var result := []
	var pair := 0
	for spec in logistics_cases():
		if spec.page not in ["logistics_reclamation", "logistics_service"]:
			continue
		var order := [false, true] if pair % 2 == 0 else [true, false]
		for instrumented in order:
			var row: Dictionary = spec.duplicate()
			row["instrumented"] = instrumented
			row["id"] = str(row.id) + ("_timed" if instrumented else "_plain")
			result.append(row)
		pair += 1
	return result

func sampling_profiler() -> Profiler:
	if logistics_timing and _sample_start >= 0 and current().get("instrumented", false):
		return _capture
	return null

# Both complete passes use identical fresh station snapshots. Reverse the
# entire page/mode order to make time-dependent host drift visible.
static func focused_cases() -> Array:
	var result := []
	var forward := []
	for spec in [["logistics", "logistics.native"], ["logistics_reclamation", "reclamation.native"], ["logistics_warehouse", "warehouse.native"], ["logistics_service", "service.regional"]]:
		for frozen in [false, true]:
			forward.append({"page": spec[0], "bucket": spec[1], "frozen": frozen, "omit": "none", "rate": 1})
	var reverse := forward.duplicate()
	reverse.reverse()
	for repeat in [1, 2]:
		var ordered: Array = forward if repeat == 1 else reverse
		for spec in ordered:
			var row: Dictionary = spec.duplicate()
			row["repeat"] = repeat
			row["id"] = "%s_%s_p%d" % [row.page, "frozen" if row.frozen else "normal", repeat]
			result.append(row)
	return result

static func logistics_cases() -> Array:
	var result := []
	var pages := [["logistics", "logistics.native", "material_fulfillment"],
		["logistics_reclamation", "reclamation.native", "reclamation"],
		["logistics_warehouse", "warehouse.native", "warehouse_loop"],
		["logistics_service", "service.regional", "mixed"]]
	for rate in [1, 5]:
		for spec in pages:
			for active in [false, true]:
				var preset: String = spec[2] if active else "graphics_isolation"
				result.append({"id": "%s_%s_%dx" % [spec[0], "active" if active else "nominal", rate],
					"page": spec[0], "bucket": spec[1], "frozen": false, "omit": "none",
					"preset": preset, "rate": rate, "active": active})
	return result

func warmup_us() -> int:
	return BENCH_WARMUP_US if logistics_benchmark or logistics_isolation else WARMUP_US

func sample_us() -> int:
	return BENCH_SAMPLE_US if logistics_benchmark or logistics_isolation else SAMPLE_US

func case_count() -> int:
	return _cases.size()

func current() -> Dictionary:
	return _cases[index] if index < _cases.size() else {}

func begin(now: int, rail_backend: String = "", lettering_backend: String = "", mimic_backend: String = "", register_backend: String = "") -> void:
	_rail_backend = rail_backend
	_lettering_backend = lettering_backend
	_mimic_backend = mimic_backend
	_register_backend = register_backend
	_capture = Profiler.new()
	_warmup_until = now + warmup_us()
	_sample_start = -1
	_frames = 0

# True means the case has ended. The first two captured gaps are excluded
# from steady percentiles by the existing navigation capture convention.
func tick(now: int, station_second: int, viewport: Viewport = null) -> bool:
	if current().is_empty() or now < _warmup_until:
		return false
	if _sample_start < 0:
		_sample_start = now
		_last_frame = now
		_sample_second = station_second
		var bucket: PackedStringArray = current().bucket.split(".")
		_capture.record_navigation(bucket[0], bucket[1])
		return false
	var gap := now - _last_frame
	if gap <= 0:
		return false
	_last_frame = now
	_frames += 1
	if _capture.record_frame_gap(gap) and is_instance_valid(viewport) and DisplayServer.get_name() != "headless":
		_capture.record_canvas_sample(
			viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
			viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS, Viewport.RENDER_INFO_OBJECTS_IN_FRAME),
			viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME))
	var duration := now - _sample_start
	if duration < sample_us():
		return false
	var row := current().duplicate()
	var report := _capture.report()
	row["graphics"] = report.frames.graphics.get(row.bucket, {})
	if row.get("instrumented", false):
		row["profile"] = report
	row["wall_us"] = duration
	row["frames"] = _frames
	row["mean_fps"] = float(_frames) * 1000000.0 / float(duration)
	row["advanced_seconds"] = station_second - _sample_second
	row["sample_start_second"] = _sample_second
	row["sample_end_second"] = station_second
	if not _rail_backend.is_empty():
		row["rail_backend"] = _rail_backend
	if not _lettering_backend.is_empty():
		row["lettering_backend"] = _lettering_backend
	if not _mimic_backend.is_empty():
		row["mimic_backend"] = _mimic_backend
	if not _register_backend.is_empty():
		row["register_backend"] = _register_backend
	if row.frozen and row.advanced_seconds != 0:
		error = "FROZEN CASE ADVANCED: " + str(row.id)
	elif not row.frozen and row.advanced_seconds <= 0:
		error = "NORMAL CASE DID NOT ADVANCE: " + str(row.id)
	if row.graphics.get("gap_count", 0) <= 0:
		error = "INSUFFICIENT FRAME SAMPLES: " + str(row.id)
	rows.append(row)
	index += 1
	return true

func complete() -> bool:
	return index == _cases.size() and error.is_empty()
