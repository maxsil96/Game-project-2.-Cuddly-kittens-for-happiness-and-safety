extends RefCounted
## Developer-only frame sampling. Each case uses the same restored station,
## ordinary renderer and temporary uncapped FPS. No profiler attachment to model owners.
const Profiler = preload("res://simulation/debug/simulation_profiler.gd")
const WARMUP_US := 1500000
const SAMPLE_US := 5000000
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
	{"id": "reclamation_without_mimic", "page": "logistics_reclamation", "bucket": "reclamation.native", "frozen": true, "omit": "reclamation_mimic"},
	{"id": "reclamation_without_registers", "page": "logistics_reclamation", "bucket": "reclamation.native", "frozen": true, "omit": "reclamation_registers"},
	{"id": "reclamation_native_mimic", "page": "logistics_reclamation", "bucket": "reclamation.native", "frozen": true, "omit": "reclamation_native_mimic"},
	{"id": "reclamation_native_registers", "page": "logistics_reclamation", "bucket": "reclamation.native", "frozen": true, "omit": "reclamation_native_registers"},
	{"id": "reclamation_frozen_repeat", "page": "logistics_reclamation", "bucket": "reclamation.native", "frozen": true, "omit": "none"},
	{"id": "warehouse_native_lettering", "page": "logistics_warehouse", "bucket": "warehouse.native", "frozen": true, "omit": "native_lettering"},
	{"id": "warehouse_native_rails", "page": "logistics_warehouse", "bucket": "warehouse.native", "frozen": true, "omit": "native_rails"},
	{"id": "warehouse_frozen_repeat", "page": "logistics_warehouse", "bucket": "warehouse.native", "frozen": true, "omit": "none"},
]
# Temporary active-production comparison, separate from the idle protocol.
const STRESS_CASES := [
	{"id": "reclamation_stress_1x", "page": "logistics_reclamation", "bucket": "reclamation.native", "frozen": false, "omit": "none", "rate": 1},
	{"id": "reclamation_stress_5x", "page": "logistics_reclamation", "bucket": "reclamation.native", "frozen": false, "omit": "none", "rate": 5},
	{"id": "reclamation_stress_frozen", "page": "logistics_reclamation", "bucket": "reclamation.native", "frozen": true, "omit": "none", "rate": 1},
	{"id": "reclamation_stress_5x_no_motion", "page": "logistics_reclamation", "bucket": "reclamation.native", "frozen": false, "omit": "reclamation_motion", "rate": 5},
	{"id": "reclamation_stress_5x_repeat", "page": "logistics_reclamation", "bucket": "reclamation.native", "frozen": false, "omit": "none", "rate": 5},
]
var _cases: Array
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

func _init(stress: bool = false) -> void:
	_cases = STRESS_CASES if stress else CASES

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
	_warmup_until = now + WARMUP_US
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
	if duration < SAMPLE_US:
		return false
	var row := current().duplicate()
	var report := _capture.report()
	row["graphics"] = report.frames.graphics.get(row.bucket, {})
	row["wall_us"] = duration
	row["frames"] = _frames
	row["mean_fps"] = float(_frames) * 1000000.0 / float(duration)
	row["advanced_seconds"] = station_second - _sample_second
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
