extends Control
## Standalone graphical diagnostic scene. Uses the real application and its
## installed station composition; never loads/saves a gameplay session.
const AppScene = preload("res://main.tscn")
const State = preload("res://simulation/station_state.gd")
const Session = preload("res://simulation/station_session.gd")
const Report = preload("res://simulation/debug/profile_report.gd")
const NetworkProfiler = preload("res://simulation/debug/simulation_profiler.gd")
var _network_capture: NetworkProfiler
const PAGES := ["home", "data", "electrical", "communications", "logistics", "logistics_service"]
const WARMUP_US := 2000000
const SAMPLE_US := 10000000
const PROTOCOL := "shared-graphics-v1"
const TIMING_PROTOCOL := "comms-viewport-cpu-v1"
const TRACE_PROTOCOL := "comms-etw-frozen-v1"
const TRACE_SAMPLE_US := 30000000
const SHARED_PROTOCOL := "shared-shell-compare-v1"
const COMMS_PRODUCTION_PROTOCOL := "comms-production-screen-v1"
const REPRESENTATION_PROTOCOL := "comms-representation-v1"
const REPRESENTATION_ORDER := ["A","F","G","S","S","G","F","A"]
const BACKING_PROTOCOL := "comms-opaque-prefix-v1"
const ACTIVE_BACKING_PROTOCOL := "comms-active-prefix-v1"
const NAVIGATION_BACKING_PROTOCOL := "comms-prefix-navigation-v1"
const PRODUCTION_BACKING_PROTOCOL := "comms-retained-production-v1"
const BACKING_ORDER := ["A","O","C","R","R","C","O","A"]
const REPRESENTATION_PARK_BIT := 1 << 19
const QUICK_PAGES := ["home", "communications", "logistics_service"]
const COMMS_PAGES := ["home", "communications", "equipment", "sat_ctrl_01", "sat_ctrl_02", "hf_link", "vhf_link", "sat_data_01", "sat_data_02", "catalogue", "network", "remote_node"]
const DATA_PAGES := ["data_dashboard", "data_browser", "data_reader"]
const DATA_BAKE_PAGES := ["data_dashboard", "data_browser", "data_reader", "data_reader_expanded"]
const DATA_BAKE_PROTOCOL := "data-cartridge-compare-v1"
const DATA_COMPACT_PROTOCOL := "data-compact-compare-v1"
const SAT_COMPACT_PROTOCOL := "sat-compact-compare-v1"
const SatCompactProfile = preload("res://ui/instrumentation/sat_compact_profile.gd")
const SatStaticProfile = preload("res://ui/instrumentation/sat_static_profile.gd")
const SatStaticReplay = preload("res://ui/instrumentation/sat_static_replay.gd")
const SAT_STATIC_PROTOCOL := "sat-static-compare-v1"
const SAT_DETAIL_PROTOCOL := "sat-detail-compare-v1"
const COMMS_STATIC_PROTOCOL := "comms-static-compare-v1"
const COMMS_ANNUNCIATOR_PROTOCOL := "comms-annunciator-compare-v1"
const COMMS_COMBINED_PROTOCOL := "comms-combined-compare-v1"
const CommsAnnunciatorProfile = preload("res://ui/instrumentation/comms_annunciator_profile.gd")
const CommsAnnunciatorReplay = preload("res://tests/comms_annunciator_benchmark_replay.gd")
const COMMS_NATIVE_CAP_ROLES := ["SAT-01/off","SAT-01/anti","SAT-01/deice","SAT-01/target","SAT-01/assign","SAT-01/track","SAT-01/connect","SAT-01/upload","SAT-01/power",
	"SAT-02/off","SAT-02/anti","SAT-02/deice","SAT-02/target","SAT-02/assign","SAT-02/track","SAT-02/connect","SAT-02/upload","SAT-02/power",
	"HF-01/channel","HF-01/assign","HF-01/connect","HF-01/query","HF-01/power",
	"VHF-01/channel","VHF-01/assign","VHF-01/connect","VHF-01/query","VHF-01/power","NET-01/power","NET-02/power"]
const CompactPixels = preload("res://tests/bake_diagnostic_run.gd")
const CompactCapture = preload("res://tests/shell_bake_generate.gd")
const CompactGeometry = preload("res://ui/instrumentation/data_compact_profile.gd")
const CommsStaticProfile = preload("res://ui/instrumentation/comms_static_profile.gd")
const SatDetailProfile = preload("res://ui/instrumentation/sat_detail_profile.gd")
const SatDetailReplay = preload("res://ui/instrumentation/sat_detail_replay.gd")
# Real commissioned mixed-band route used for reconstruction and traffic.
const NETWORK_NODES := ["DAT-01","RLY-26","RLY-27","RLY-28","RLY-05"]
const NETWORK_EDGES := ["GROUND:VHF:DAT-01:RLY-26","GROUND:HF:RLY-26:RLY-27","GROUND:VHF:RLY-27:RLY-28","GROUND:VHF:RLY-05:RLY-28"]
const DATA_RECORD_COUNT := 35
const DATA_DOCUMENT_ID := "narrative.sentryguns.entry.v1"
const DATA_MESSAGE_ID := "narrative.entertainment.01.v1"
# Only the standalone diagnostic scenes set this. Ordinary graphics
# comparison and gameplay never enable render timestamps.
@export_enum("Ordinary", "CPU timing comparison", "ETW frozen capture") var diagnostic_mode: int = 0
@export var data_bake_compare := false
@export var data_compact_compare := false
@export var sat_compact_compare := false
@export var sat_static_compare := false
@export var sat_detail_compare := false
@export var comms_static_compare := false
@export var comms_annunciator_compare := false
@export var comms_combined_compare := false
var test_mode := false
var app
var baseline: Dictionary = {}
var rows: Array[Dictionary] = []
var environment: Dictionary = {}
var index := 0
var publications := 0
var _running := false
var _result_visible := false
var _result_escape_armed := false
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
var _timing_viewport := RID()
var _cpu_times: Array[int] = []
var _cpu_invalid := 0
var _cpu_duplicates := 0
var _last_drawn_frame := -1
var _sample_start_unix := 0.0
var _shared_tier := ""
var _production_screen := false
var _production_start: Dictionary = {}
var _representation_compare := false
var _backing_compare := false
var _active_backing_compare := false
var _production_backing_compare := false
var _bank_policy_compare := false
var _bank_policy_baked := true
var _electrical_backing_compare := false
var _portability_backing_compare := false
var _production_backing
var _active_backing
var _backing
var _representation_active := false
var _representation_cancelled := false
var _representation_replay: Node2D
var _representation_flat: Node2D
var _representation_groups: Node2D
var _representation_texture: ImageTexture
var _representation_split := false
var _representation_source_mask := 0
var _representation_root_mask := 0
var _comms_manifest: Dictionary = {}
var _shell_geometry: Dictionary = {}
var _data_bake_start: Dictionary = {}
var _sat_bake_start: Dictionary = {}
var _sat_acquire_us := 0
var _sat_static_acquire_us := 0
var _sat_static_replay: SatStaticReplay
var _sat_detail_replay: SatDetailReplay
var _sat_detail_view: WeakRef
var _sat_detail_acquire_us := 0
var _comms_static_start: Dictionary = {}
var _comms_static_acquire_us := 0
var _comms_static_view: WeakRef
var _comms_annunciator_replay: CommsAnnunciatorReplay
var _comms_annunciator_acquire_us := 0
var _entry_start_us := 0
var _entry_prepare_us := 0
var _entry_first_process_us := -1
var _network_fixture: Dictionary = {}
var _network_start: Dictionary = {}
var _network_pan_steps := 0
var _network_pan_min := INF
var _network_pan_max := -INF
var _network_traffic_frames := 0
var _network_max_glyphs := 0
const SOFTWARE_SOURCE := "sample.bank.rcb.v1"
var _software_active_frames := 0
var _software_cycles := 0
var _software_start: Dictionary = {}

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

# The ordinary historical workload remains unchanged when no tier is requested.
static func shared_case_plan(tier: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if tier == "software":
		for row in [["idle",1,1],["stage",1,1],["stage",5,1],["idle",1,2]]:
			result.append({"page":"data_software","workload":row[0],"frozen":false,"rate":row[1],"repeat":row[2]})
		return result
	if tier in ["network","networkquick","networkprofile"]:
		if tier == "networkprofile":
			var full := network_case_plan()
			return [full[0],full[2],full[3]]
		return network_case_plan(tier == "networkquick")
	if tier not in ["quick", "standard", "full", "data", "comms"]:
		return result
	var pages: Array = COMMS_PAGES if tier == "comms" else (DATA_PAGES if tier == "data" else (QUICK_PAGES if tier == "quick" else PAGES))
	var modes := [{"frozen": false, "rate": 1}, {"frozen": true, "rate": 1}]
	if tier == "comms":
		modes = [{"frozen": false, "rate": 1}]
	if tier in ["full", "data"]:
		modes.append({"frozen": false, "rate": 5})
	for repetition in range(1 if tier in ["quick", "comms"] else 2):
		for step in range(pages.size()):
			var page: String = pages[step if repetition == 0 else pages.size() - 1 - step]
			for offset in range(modes.size()):
				var mode: Dictionary = modes[offset if repetition == 0 else modes.size() - 1 - offset]
				var spec := {"page": page, "frozen": mode.frozen, "rate": mode.rate, "repeat": repetition + 1}
				if tier == "comms":
					spec["sample_us"] = 5000000 if page == "home" else 4000000
				result.append(spec)
	return result

# Full-presentation baselines, then individual omissions against their
# matching full-presentation case. No combinatorial omission matrix.
static func network_case_plan(quick: bool = false) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for row in [
		["idle",false,1,""],["idle",true,1,""],
		["reconstructed",false,1,""],["reconstructed",false,5,""],["reconstructed",true,1,""],
		["orbital",false,1,""],["build",false,1,""],
		["traffic",false,1,""],["traffic",false,5,""],
		["pan",false,1,""],["pan",true,1,""],["activity",false,1,""],
		["reconstructed",true,1,"fascia"],["reconstructed",true,1,"annunciators"],
		["reconstructed",true,1,"ground_marks"],["reconstructed",true,1,"routes"],
		["reconstructed",true,1,"registers"],["reconstructed",true,1,"minimap"],
		["reconstructed",true,1,"terrain"],["orbital",false,1,"orbitals"],
		["traffic",false,1,"traffic"],["reconstructed",true,1,""]]:
		result.append({"page":"network","workload":row[0],"frozen":row[1],"rate":row[2],"omit":row[3],"repeat":2 if result.size()==21 else 1})
	if quick:
		var subset: Array[Dictionary] = []
		for i in [0,2,3,4,10,21]:
			subset.append(result[i])
		return subset
	return result

# Same-revision paired workload: reverse the entire sequence on pass two.
# Each treatment follows the exact same fixture, with the shell fixed baked.
static func data_bake_case_plan(compact: bool = false) -> Array[Dictionary]:
	var forward: Array[Dictionary] = []
	for page in DATA_BAKE_PAGES:
		for frozen in [false, true]:
			for baked in [false, true]:
				var row := {"page":page, "frozen":frozen, "rate":1, "data_baked":true if compact else baked, "repeat":1}
				if compact:
					row["compact_baked"] = baked
				forward.append(row)
	var result := forward.duplicate(true)
	for i in range(forward.size() - 1, -1, -1):
		var row := forward[i].duplicate()
		row["repeat"] = 2
		result.append(row)
	return result

# Short same-revision screen: one ordinary and one long-range context,
# each native/baked and normal/frozen, in fully reversed second order.
static func sat_compact_case_plan() -> Array[Dictionary]:
	var forward: Array[Dictionary] = []
	for page in ["sat_ctrl_01","sat_ctrl_02"]:
		for frozen in [false,true]:
			for baked in [false,true]:
				forward.append({"page":page,"long_range":page == "sat_ctrl_02","frozen":frozen,
					"rate":1,"sat_compact_baked":baked,"repeat":1,"sample_us":4000000})
	var result := forward.duplicate(true)
	for i in range(forward.size()-1,-1,-1):
		var row := forward[i].duplicate()
		row.repeat = 2
		result.append(row)
	return result

# Same exact workload and reversed order as compact comparison, but
# hold the accepted compact bank baked throughout; vary only static.
static func sat_static_case_plan() -> Array[Dictionary]:
	var result := sat_compact_case_plan()
	for row in result:
		row["sat_static_baked"] = row.sat_compact_baked
		row["sat_compact_baked"] = true
	return result

# Final incremental SAT candidate. Baseline is the ordinary native
# detail painter (null hooks), with both accepted SAT banks fixed.
static func sat_detail_case_plan() -> Array[Dictionary]:
	var result := sat_static_case_plan()
	for row in result:
		row["sat_detail_baked"] = row.sat_static_baked
		row["sat_static_baked"] = true
	return result

# COMMS main: same accepted standard/LR fixture, all ten roles, paired
# live/frozen native/imported treatments. Reverse the entire first pass.
static func comms_static_case_plan() -> Array[Dictionary]:
	var forward: Array[Dictionary] = []
	for long_range in [false,true]:
		for frozen in [false,true]:
			for baked in [false,true]:
				forward.append({"page":"communications","long_range":long_range,"frozen":frozen,
					"rate":1,"comms_static_baked":baked,"repeat":1,"sample_us":4000000})
	var result := forward.duplicate(true)
	for i in range(forward.size()-1,-1,-1):
		var row := forward[i].duplicate()
		row.repeat = 2
		result.append(row)
	return result

static func comms_annunciator_case_plan() -> Array[Dictionary]:
	var result := comms_static_case_plan()
	for row in result:
		row["comms_annunciator_baked"] = row.comms_static_baked
		row["comms_static_baked"] = true
	return result

static func comms_combined_case_plan() -> Array[Dictionary]:
	var result := comms_static_case_plan()
	for row in result:
		row["comms_annunciator_baked"] = row.comms_static_baked
	return result

func _warmup_duration_us() -> int:
	return 1000000 if _shared_tier in ["quick", "standard", "data", "comms", "network", "networkquick", "networkprofile","software"] else WARMUP_US

# Raw transform observations, not a claim of raster equivalence. Retain
# physical projection inputs for the generator feasibility experiment.
func _capture_shell_geometry() -> Dictionary:
	var geometry := {"viewport_final_transform": str(get_viewport().get_final_transform()),
		"viewport_screen_transform": str(get_viewport().get_screen_transform()), "buttons": []}
	for button in app.shell.buttons:
		geometry.buttons.append({"size": [button.size.x, button.size.y], "vertical": button.vertical,
			"canvas_transform": str(button.get_global_transform_with_canvas()),
			"screen_transform": str(button.get_screen_transform()),
			"skin": button.baked_skin_status() if button.has_method("baked_skin_status") else "procedural"})
	geometry["compact"] = []
	for control in [app.shell.alert_bar,app.shell.maintenance_toggle]:
		geometry.compact.append({"size":[control.size.x,control.size.y],"canvas_transform":str(control.get_global_transform_with_canvas()),
			"skin":control.baked_skin_status() if control.has_method("baked_skin_status") else "procedural"})
	return geometry

# Reverse all four combinations, not just the timing switch.
static func timing_case_plan() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for repeat in range(2):
		for step in range(4):
			var slot := step if repeat == 0 else 3-step
			result.append({"page":"communications","frozen":slot % 2 == 1,"viewport_timing":slot >= 2,"repeat":repeat+1})
	return result

static func trace_case_plan() -> Array[Dictionary]:
	return [{"page":"communications","frozen":true,"viewport_timing":false,"repeat":1}]

func _sample_duration_us() -> int:
	if _shared_tier == "software":
		return 8000000
	if _shared_tier == "networkprofile":
		return 10000000
	if _shared_tier == "comms":
		return 4000000
	if data_bake_compare or _shared_tier == "quick":
		return 3000000
	if _shared_tier in ["standard", "data", "network", "networkquick", "networkprofile"]:
		return 5000000
	return TRACE_SAMPLE_US if diagnostic_mode == 2 else SAMPLE_US

func _ready() -> void:
	set_process(false)
	if comms_combined_compare:
		comms_annunciator_compare = true
	if comms_annunciator_compare:
		comms_static_compare = true
	if data_compact_compare:
		data_bake_compare = true
	if sat_detail_compare:
		sat_static_compare = true # share fixed SAT banks and fixture
	if sat_static_compare:
		sat_compact_compare = true # share SAT fixture and coverage machinery
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shared-tier="):
			_shared_tier = arg.get_slice("=", 1)
			if _shared_tier not in ["quick", "standard", "full", "data", "comms", "network", "networkquick", "networkprofile","software"] or diagnostic_mode != 0:
				push_error("Invalid shared-shell benchmark tier or incompatible diagnostic scene")
				get_tree().quit(2)
				return
	if data_bake_compare:
		if diagnostic_mode != 0 or not _shared_tier.is_empty():
			push_error("DATA bake comparison is a separate standalone workload")
			get_tree().quit(2)
			return
		_shared_tier = "data"
	if sat_compact_compare:
		if diagnostic_mode != 0 or data_bake_compare or not _shared_tier.is_empty():
			push_error("SAT compact comparison is a separate standalone workload")
			get_tree().quit(2)
			return
		_shared_tier = "comms"
	if comms_static_compare:
		if diagnostic_mode != 0 or data_bake_compare or sat_compact_compare or not _shared_tier.is_empty():
			push_error("COMMS static comparison is a separate standalone workload")
			get_tree().quit(2)
			return
		_shared_tier = "comms"
	_representation_compare = OS.get_cmdline_user_args().has("--representation-compare")
	_backing_compare = OS.get_cmdline_user_args().has("--backing-compare")
	_active_backing_compare = OS.get_cmdline_user_args().has("--active-backing-compare")
	_production_backing_compare = OS.get_cmdline_user_args().has("--production-backing-compare")
	_bank_policy_compare = OS.get_cmdline_user_args().has("--retained-bank-policy-compare")
	if _bank_policy_compare and not _production_backing_compare:
		push_error("Bank policy comparison requires --production-backing-compare")
		get_tree().quit(2)
		return
	_electrical_backing_compare = OS.get_cmdline_user_args().has("--electrical-backing-compare")
	_portability_backing_compare = OS.get_cmdline_user_args().has("--retained-portability-compare")
	if int(_backing_compare)+int(_representation_compare)+int(_active_backing_compare)+int(_production_backing_compare)+int(_electrical_backing_compare)+int(_portability_backing_compare) > 1:
		push_error("Choose one research comparison")
		get_tree().quit(2)
		return
	_production_screen = _representation_compare or _backing_compare or _active_backing_compare or _production_backing_compare or _electrical_backing_compare or _portability_backing_compare or OS.get_cmdline_user_args().has("--production-screening")
	if _production_screen and (_shared_tier != "comms" or comms_static_compare or sat_compact_compare or data_bake_compare):
		push_error("Production screening requires the ordinary COMMS tier")
		get_tree().quit(2)
		return
	# COMMS and NETWORK use the commissioned playable network.
	# Preserve all historical legacy fixtures and their empty archives.
	if _shared_tier in ["comms","network","networkquick","networkprofile"]:
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://simulation/communications/authored_network.json"))
		if not parsed is Dictionary or parsed.get("schema_version") != 2:
			push_error("COMMS benchmark authored network resource missing or invalid")
			get_tree().quit(2)
			return
		_comms_manifest = parsed
	app = AppScene.instantiate()
	app.station_session = Session.new(null, false, _comms_manifest)
	add_child(app)
	app.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	app.set_process_input(false)
	# Preserve historical shared-shell and diagnostic native DATA fixtures.
	# Dedicated DATA comparisons explicitly select their treatment per case.
	app._data_baking_pilot = false
	app._data_compact_pilot = false
	app._comms_baking_pilot = not test_mode and not comms_static_compare and _shared_tier == "comms" and (_production_screen or OS.get_cmdline_user_args().has("--comms-production"))
	# Preserve explicitly controlled SAT captures; production COMMS screening
	# opts in via a user argument instead of silently changing old treatments.
	app._sat_baking_pilot = not test_mode and not sat_compact_compare and not comms_static_compare and _shared_tier == "comms" and (_production_screen or OS.get_cmdline_user_args().has("--sat-production"))
	app.station_session.set_config_paused(true)
	app.station_session.readings_changed.connect(_published)
	app.station_session.set_time_rate(1)
	baseline = app.station_session.state.export_state()
	_cases = timing_case_plan() if diagnostic_mode == 1 else (trace_case_plan() if diagnostic_mode == 2 else (shared_case_plan(_shared_tier) if not _shared_tier.is_empty() else case_plan()))
	if data_bake_compare:
		_cases = data_bake_case_plan(data_compact_compare)
	if sat_compact_compare:
		_cases = sat_detail_case_plan() if sat_detail_compare else (sat_static_case_plan() if sat_static_compare else sat_compact_case_plan())
	if comms_static_compare:
		_cases = comms_combined_case_plan() if comms_combined_compare else (comms_annunciator_case_plan() if comms_annunciator_compare else comms_static_case_plan())
	if test_mode:
		app.station_session.set_physics_process(false)
		return
	if DisplayServer.get_name() == "headless":
		_show_result("Graphical benchmark requires a real display.")
		return
	# Do not save preference overrides; retain user's resolution, palette
	# and normal FPS overlay. Uncap both builds by the same mechanism.
	app.preferences.vsync_enabled = false
	if _shared_tier in ["network","networkquick","networkprofile","software"]:
		get_viewport().gui_disable_input = true
	if data_bake_compare or sat_compact_compare or comms_static_compare or _production_screen:
		app.preferences.show_fps = false
		app._baked_rendering_requested = true
		app.shell.set_baked_pilot_enabled(true)
		app.shell.set_fps_overlay_enabled(false)
		get_viewport().gui_disable_input = true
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
	environment["protocol"] = TIMING_PROTOCOL if diagnostic_mode == 1 else (TRACE_PROTOCOL if diagnostic_mode == 2 else PROTOCOL)
	if not _shared_tier.is_empty():
		environment["protocol"] = SHARED_PROTOCOL
		environment["shared_tier"] = _shared_tier
		environment["process_id"] = OS.get_process_id()
	if _production_screen:
		environment["protocol"] = COMMS_PRODUCTION_PROTOCOL
		environment["shell_policy"] = "production 12/12; COMMS 20/20; SAT eligible production coverage"
	if diagnostic_mode != 0:
		environment["process_id"] = OS.get_process_id()
		environment["timing_note"] = "Viewport CPU elapsed (may include driver waits); delayed completed-frame observations, not exclusive CPU work. GPU timing deliberately not queried: ANGLE unsupported. No CPU/GPU subtraction."
	environment["fixture"] = {"scenario": "fresh production station, baked orbital catalogue",
		"initial_scenario_second": app.station_session.state.scenario_seconds(),
		"catalogue": baseline.catalogue.duplicate(true), "warmup_us": _warmup_duration_us(),
		"sample_us": _sample_duration_us(), "case_count": _cases.size()}
	if _shared_tier == "comms":
		environment.fixture["scenario"] = "fresh authored COMMS / home reference and idle 1x / known offline RLY-01"
		environment.fixture["home_sample_us"] = 5000000
		environment.fixture["authored_scenario"] = baseline.authored_scenario.duplicate(true)
	if _shared_tier in ["network","networkquick","networkprofile"]:
		environment.fixture["scenario"] = "commissioned NETWORK; actual mixed-band reconstruction and retained pan" if _shared_tier == "networkquick" else "commissioned NETWORK; actual mixed-band reconstruction, held draft, active control chain and graphical omissions"
		environment.fixture["authored_scenario"] = baseline.authored_scenario.duplicate(true)
		environment.fixture["network_nodes"] = NETWORK_NODES.duplicate()
		environment.fixture["network_edges"] = NETWORK_EDGES.duplicate()
		environment["entry_note"] = "Synchronous page render/setup, next process callback; neither measures first present. Fixture preparation excluded."
		environment["omission_note"] = "One visual category omitted; no simulation change. Differences are not additive. Traffic is finite; observed active frames recorded."
	if _shared_tier == "software":
		environment.fixture["scenario"] = "18 retained software samples and two sealed decoder records; actual outgoing staging commands"
		environment.fixture["software_source"] = SOFTWARE_SOURCE
		environment.fixture["software_packages"] = 18
	if _shared_tier == "data":
		environment.fixture["scenario"] = "DATA samples + narrative preview + seven detached generated reports"
		environment.fixture["archive_records"] = DATA_RECORD_COUNT
		environment.fixture["archive_generated"] = 8
		environment.fixture["archive_authored"] = 27
	if data_bake_compare:
		environment["protocol"] = DATA_COMPACT_PROTOCOL if data_compact_compare else DATA_BAKE_PROTOCOL
		if data_compact_compare:
			environment["cartridge_policy"] = "baked 6/6 in visible contexts, 0/0 expanded, both treatments"
			environment["compact_policy"] = "compare native versus baked 6 or 7 visible eligible controls"
		environment["shell_policy"] = "baked 12/12 required throughout both treatments"
		environment["entry_note"] = "Synchronous instrument render/setup and time to next process callback; neither is GPU time or cold-start latency."
	if sat_compact_compare:
		environment["protocol"] = SAT_COMPACT_PROTOCOL
		environment.fixture["scenario"] = "fresh authored SAT-01 STANDARD and SAT-02 LONG RANGE; idle, normal/frozen"
		environment.fixture.erase("home_sample_us")
		environment["shell_policy"] = "baked 12/12 required in both treatments"
		environment["compact_policy"] = "compare native vs verified imported cap prefix; all other SAT drawing native"
		environment["entry_note"] = "Synchronous instrument render/setup includes profile acquisition; next process is not first-present time. Acquisition includes source identity validation."
	if sat_static_compare:
		environment["protocol"] = SAT_STATIC_PROTOCOL
		environment["compact_policy"] = "verified compact bank fixed baked in both treatments"
		environment["static_policy"] = "native vs verified imported face/console/sky grid, seven regions; all remaining foreground native"
	if sat_detail_compare:
		environment["protocol"] = SAT_DETAIL_PROTOCOL
		environment["static_policy"] = "verified seven-region static bank fixed baked in both treatments"
		environment["detail_policy"] = "native null hooks vs imported numerical/role recesses, condition lenses and heater prefixes; actual readings/engine states, no appearance overrides"
	if comms_static_compare:
		environment["protocol"] = COMMS_STATIC_PROTOCOL
		environment.fixture["scenario"] = "fresh authored COMMS main, SAT-01 selected, STANDARD and LONG RANGE; idle live/frozen"
		environment.fixture.erase("home_sample_us")
		environment["shell_policy"] = "baked 12/12 required in both treatments"
		environment["static_policy"] = "native vs verified imported ten-role COMMS static bank; all live foreground native"
		environment["entry_note"] = "Synchronous instrument render/setup includes profile acquisition; next process is not first-present time."
	if comms_annunciator_compare:
		environment["protocol"] = COMMS_ANNUNCIATOR_PROTOCOL
		environment["static_policy"] = "verified ten-role static bank fixed baked in both treatments"
		environment["annunciator_policy"] = "native matrix vs verified 21-state imported cell atlas; native captions and markers; real readings publications"
		environment["annunciator_sources"] = CommsAnnunciatorProfile.source_hashes()
	if comms_combined_compare:
		environment["protocol"] = COMMS_COMBINED_PROTOCOL
		environment["static_policy"] = "native ten-role construction versus verified static replay, switched together with central matrix"
		environment["annunciator_policy"] = "native matrix versus verified 21-state imported cell atlas; native captions and markers; real readings publications"
		environment["compact_policy"] = "native grouped caps fixed in both treatments"
		environment["combined_note"] = "Same revision direct native A/C versus combined baked A/C; shell fixed. Existing matrix raster preflight holds static baked; individual full fidelity already established. Not production acceptance."
	environment["fps_overlay"] = app.preferences.show_fps
	environment["embedded"] = Engine.is_embedded_in_editor()
	environment["vsync_actual"] = int(DisplayServer.window_get_vsync_mode())
	if Engine.max_fps != 0 or int(environment.vsync_actual) != int(DisplayServer.VSYNC_DISABLED):
		_show_result("Uncapped / VSync OFF could not be established. Run as a standalone window.")
		return
	_start_us = Time.get_ticks_usec()
	if _production_backing_compare or _electrical_backing_compare or _portability_backing_compare:
		await _run_production_backing_compare()
		return
	if _active_backing_compare:
		await _run_active_backing_compare()
		return
	if _backing_compare:
		await _run_backing_compare()
		return
	if _representation_compare:
		await _run_representation_compare()
		return
	if comms_annunciator_compare:
		if not await _comms_annunciator_raster_preflight():
			_finish("COMMS annunciator benchmark adapter preflight rejected")
			return
		_start_us = Time.get_ticks_usec()
	_running = true
	_start_case()
	set_process(_running)

# Research-only representation test. Keep the actual production UI alive;
# park its render subtree only, rather than hiding/reparenting its controls.
func _representation_problem() -> String:
	if _representation_cancelled:
		return "cancelled"
	if not get_window().has_focus():
		return "window focus lost"
	if str(get_window().size) != environment.window_size or str(app.get_viewport_rect().size) != environment.resolution:
		return "window geometry changed"
	if Engine.max_fps != 0 or DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED:
		return "timing settings changed"
	return ""

func _representation_counters() -> Dictionary:
	var viewport := get_viewport()
	return {
		"draws":viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
		"objects":viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS,Viewport.RENDER_INFO_OBJECTS_IN_FRAME),
		"primitives":viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS,Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)}

func _representation_expected(mode: String, counts: Dictionary) -> bool:
	match mode:
		"F":
			return counts.draws == 1 and counts.objects == 1 and counts.primitives == 2
		"G", "S":
			return counts.draws == (1 if mode == "G" else 320) and counts.objects == 1920 and counts.primitives == 3840
	return counts.draws > 1 and counts == environment.get("reference_counts",{})

func _representation_select(mode: String) -> void:
	app.visibility_layer = _representation_source_mask if mode == "A" else REPRESENTATION_PARK_BIT
	_representation_replay.visible = mode != "A"
	_representation_flat.visible = mode == "F"
	_representation_groups.visible = mode in ["G","S"]
	_representation_split = mode == "S"
	for i in range(_representation_groups.get_child_count()):
		var group := _representation_groups.get_child(i) as Node2D
		group.self_modulate = Color(0.5,1,1,1) if _representation_split and i % 2 == 1 else Color.WHITE
		group.queue_redraw()

func _representation_draw_flat() -> void:
	_representation_flat.draw_texture(_representation_texture,Vector2.ZERO)

func _representation_draw_group(group: Node2D, group_index: int, extent: Vector2i) -> void:
	var gx := group_index % 20
	var gy := floori(float(group_index)/20.0)
	var tint := Color(2,1,1,1) if _representation_split and group_index % 2 == 1 else Color.WHITE
	for y in range(gy*2,gy*2+2):
		for x in range(gx*3,gx*3+3):
			var first := Vector2(floori(float(x*extent.x)/60.0),floori(float(y*extent.y)/32.0))
			var last := Vector2(floori(float((x+1)*extent.x)/60.0),floori(float((y+1)*extent.y)/32.0))
			var cell := Rect2(first,last-first)
			group.draw_texture_rect_region(_representation_texture,cell,cell,tint)

func _representation_install(image: Image) -> void:
	_representation_texture = ImageTexture.create_from_image(image)
	_representation_source_mask = app.visibility_layer
	_representation_root_mask = get_viewport().canvas_cull_mask
	get_viewport().canvas_cull_mask = _representation_root_mask & ~REPRESENTATION_PARK_BIT
	_representation_replay = Node2D.new()
	_representation_replay.name = "RepresentationReplay"
	_representation_replay.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_representation_replay)
	_representation_replay.transform = (get_viewport().get_final_transform()*get_global_transform_with_canvas()).affine_inverse()
	_representation_flat = Node2D.new()
	_representation_replay.add_child(_representation_flat)
	_representation_flat.draw.connect(_representation_draw_flat)
	_representation_groups = Node2D.new()
	_representation_replay.add_child(_representation_groups)
	for i in range(320):
		var group := Node2D.new()
		_representation_groups.add_child(group)
		group.draw.connect(_representation_draw_group.bind(group,i,image.get_size()))
	_representation_select("A")

func _representation_release() -> void:
	if is_instance_valid(_representation_replay):
		app.visibility_layer = _representation_source_mask
		get_viewport().canvas_cull_mask = _representation_root_mask
		_representation_replay.hide()
		_representation_replay.queue_free()
		_representation_replay = null
	_representation_texture = null
	_representation_active = false

func _representation_pixel_delta(reference: Image, actual: Image) -> int:
	if actual == null or actual.get_size() != reference.get_size():
		return 256
	return CompactPixels.byte_delta(reference.get_data(),actual.get_data(),true)

# Sampling uses the existing report shape, process-frame intervals and canvas
# counters. Readbacks and state comparisons occur only outside timed blocks.
func _representation_sample(mode: String, repeat: int, frozen: bool) -> String:
	var until := Time.get_ticks_usec()+1000000
	while Time.get_ticks_usec() < until:
		await get_tree().process_frame
		var issue := _representation_problem()
		if not issue.is_empty():
			return issue
	var before := _production_coverage("communications")
	if not bool(before.valid):
		environment["failed_coverage"] = before
		return "Production coverage missing before representation sample"
	var state_before: Dictionary = app.station_session.state.export_state() if frozen else {}
	var seconds_before: int = app.station_session.state.elapsed_seconds()
	var publications_before := publications
	var gaps: Array[int] = []
	var draw_sum := 0
	var object_sum := 0
	var primitive_sum := 0
	var max_draws := 0
	var samples := 0
	var drawn_before := Engine.get_frames_drawn()
	var start_unix := Time.get_unix_time_from_system()
	var start := Time.get_ticks_usec()
	var last := start
	while last-start < 5000000:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		var issue := _representation_problem()
		if not issue.is_empty():
			return issue
		gaps.append(now-last)
		last = now
		if gaps.size() % 15 == 0:
			var counts := _representation_counters()
			if mode != "live" and not _representation_expected(mode,counts):
				environment["failed_counters"] = {"mode":mode,"counts":counts}
				return "Representation counters disagree with intended treatment"
			draw_sum += int(counts.draws)
			object_sum += int(counts.objects)
			primitive_sum += int(counts.primitives)
			max_draws = maxi(max_draws,int(counts.draws))
			samples += 1
	var end_unix := Time.get_unix_time_from_system()
	var drawn := Engine.get_frames_drawn()-drawn_before
	var after := _production_coverage("communications")
	var advanced: int = app.station_session.state.elapsed_seconds()-seconds_before
	var published := publications-publications_before
	if not bool(after.valid) or samples == 0 or drawn <= 0 or not _comms_case_matches("communications"):
		environment["failed_coverage"] = after
		return "Representation sample coverage/counters/context mismatch"
	if frozen and (advanced != 0 or published != 0 or app.station_session.state.export_state() != state_before):
		return "Frozen representation changed station state"
	if not frozen and (advanced <= 0 or published <= 0):
		return "Live context did not advance and publish"
	gaps.sort()
	rows.append({"page":"communications","representation":mode,"repeat":repeat,"frozen":frozen,"rate":1,"sample_us":5000000,
		"wall_us":last-start,"frames":gaps.size(),"drawn_frames":drawn,"mean_fps":float(gaps.size())*1000000.0/float(last-start),
		"p50_us":_percentile(gaps,0.5),"p95_us":_percentile(gaps,0.95),"p99_us":_percentile(gaps,0.99),"max_gap_us":gaps[-1],
		"advanced_seconds":advanced,"publications":published,"canvas_samples":samples,
		"canvas_draw_calls_mean":float(draw_sum)/samples,"canvas_draw_calls_max":max_draws,"canvas_objects_mean":float(object_sum)/samples,"canvas_primitives_mean":float(primitive_sum)/samples,
		"sample_start_unix_seconds":start_unix,"sample_end_unix_seconds":end_unix,"production_start":before,"production_end":after,
		"source_parked":mode in ["F","G","S"],"comms_context":_comms_context()})
	return ""

func _run_representation_compare() -> void:
	_representation_active = true
	environment["protocol"] = REPRESENTATION_PROTOCOL
	environment["fixture"]["scenario"] = "COMMS production live reference then same frozen picture A F G S S G F A"
	environment.fixture["case_count"] = 9
	environment.fixture["sample_us"] = 5000000
	environment.fixture.erase("home_sample_us")
	environment["representation_preflight"] = []
	environment["timing_note"] = "Live context then A F G S S G F A; each 1 s settle / 5 s sample. Exact pixel preflight and endpoint checks are untimed. JSON and Windows bundle identify treatments; generic shared report heading is historical."
	if get_window().size != Vector2i(1366,768) or app.preferences.palette != "amber" or RenderingServer.get_current_rendering_driver_name() != "opengl3_angle" or get_window().mode not in [Window.MODE_FULLSCREEN,Window.MODE_EXCLUSIVE_FULLSCREEN] or OS.has_feature("editor") and Engine.is_embedded_in_editor():
		_finish("Representation test requires standalone laptop ANGLE, native fullscreen 1366x768 and amber")
		return
	var spec := {"page":"communications","rate":1,"repeat":1,"frozen":false}
	var issue := prepare_case(spec)
	if issue.is_empty():
		app._communications.select_device("SAT-01")
		issue = await _representation_sample("live",1,false)
	if not issue.is_empty():
		_finish(issue)
		return
	spec.frozen = true
	index = 1
	issue = prepare_case(spec)
	if not issue.is_empty():
		_finish(issue)
		return
	app._communications.select_device("SAT-01")
	# The normal config pause stops COMP ACT, while idle COMMS has no traffic.
	# Two separated captures and the final A control additionally prove stability.
	var reference := await _compact_frame(8)
	await get_tree().create_timer(0.5).timeout
	var second := await _compact_frame(4)
	if reference == null or reference.detect_alpha() != Image.ALPHA_NONE or _representation_pixel_delta(reference,second) != 0:
		_finish("Frozen production reference not opaque or pixel-stable")
		return
	if (int(app.visibility_layer) & REPRESENTATION_PARK_BIT) != 0:
		_finish("Reserved representation visibility bit already in use")
		return
	var original_counts := _representation_counters()
	environment["reference_counts"] = original_counts
	environment["reference_size"] = str(reference.get_size())
	_representation_install(reference)
	for i in range(REPRESENTATION_ORDER.size()):
		var mode: String = REPRESENTATION_ORDER[i]
		_representation_select(mode)
		var frame := await _compact_frame(5)
		var delta := _representation_pixel_delta(reference,frame)
		var counts := _representation_counters()
		environment.representation_preflight.append({"mode":mode,"max_channel_delta":delta,"counts":counts})
		issue = _representation_problem()
		if not issue.is_empty() or delta != 0 or not _representation_expected(mode,counts) or (mode == "A" and counts != original_counts):
			_finish(issue if not issue.is_empty() else "Representation pixel/counter preflight rejected: "+mode)
			return
		issue = await _representation_sample(mode,1 if i < 4 else 2,true)
		if not issue.is_empty():
			_finish(issue)
			return
		frame = await _compact_frame(2)
		delta = _representation_pixel_delta(reference,frame)
		rows[-1]["max_channel_delta_start"] = int(environment.representation_preflight[-1].max_channel_delta)
		rows[-1]["max_channel_delta_end"] = delta
		if delta != 0 or not _representation_problem().is_empty():
			_finish("Representation changed pixels or window after sample: "+mode)
			return
	_finish("")

# G3: compare one actual ordered prefix, not another synthetic screenshot.
# Loading only for this mode preserves historical fixture injection.
func _backing_problem() -> String:
	var problem := _representation_problem()
	if problem.is_empty() and _backing != null:
		problem = _backing.error
	return problem

func _backing_read_root() -> Image:
	var image := get_viewport().get_texture().get_image()
	if image == null or image.is_empty() or image.get_size() != get_window().size:
		return null
	image.convert(Image.FORMAT_RGBA8)
	return image

func _backing_read_child() -> Image:
	var image: Image = _backing.child.get_texture().get_image()
	if image == null or image.is_empty() or image.get_size() != get_window().size:
		return null
	image.convert(Image.FORMAT_RGBA8)
	return image

func _backing_delta(reference: Image, actual: Image) -> int:
	if reference == null:
		return 256
	return _representation_pixel_delta(reference,actual)

func _backing_pixel_failure(reference: Image, actual: Image) -> Dictionary:
	if reference == null or actual == null or reference.get_size() != actual.get_size():
		return {"reason":"missing or differently sized image"}
	var a := reference.get_data()
	var b := actual.get_data()
	var first := -1
	var pixels := 0
	var worst := 0
	var over_tolerance := 0
	for i in range(0,a.size(),4):
		var delta := 0
		for c in range(4):
			delta = maxi(delta,absi(int(a[i+c])-int(b[i+c])))
		if delta > 0:
			if first < 0:
				first = i/4
			pixels += 1
			worst = maxi(worst,delta)
			if delta > 1:
				over_tolerance += 1
	return {"different_pixels":pixels,"over_tolerance":over_tolerance,"max_delta":worst,
		"first_xy":[first % reference.get_width(),floori(float(first)/reference.get_width())] if first >= 0 else []}

func _backing_counts_valid(mode: String, counts: Dictionary) -> bool:
	var original: Dictionary = environment.backing_reference
	var current: Dictionary = counts.root
	var extra: Dictionary = counts.child
	for key in ["draws","objects","primitives"]:
		if int(counts.whole[key]) != int(current[key])+int(extra[key])+int(original.whole[key])-int(original.root[key]):
			return false
	if mode == "A":
		return not counts.updated and current == original.root
	if mode == "O":
		return not counts.updated and int(current.draws) < int(original.root.draws) and int(current.objects) < int(original.root.objects)
	var omitted: Dictionary = environment.get("backing_omitted_root",{})
	if omitted.is_empty():
		return false
	# Exactly one quad replaces the omitted prefix; it may add one batch.
	if int(current.objects) != int(omitted.objects)+1 or int(current.primitives) != int(omitted.primitives)+2 or int(current.draws) > int(omitted.draws)+1:
		return false
	if counts.updated:
		if int(extra.draws) <= 0 or int(extra.objects) <= 0:
			return false
		var known: Dictionary = environment.get("backing_child_counts",{})
		if not known.is_empty() and extra != known:
			return false
	return true

func _backing_sample(mode: String, repeat: int) -> String:
	var until := Time.get_ticks_usec()+1000000
	while Time.get_ticks_usec() < until:
		await get_tree().process_frame
		var problem := _backing_problem()
		if not problem.is_empty():
			return problem
	var coverage := _production_coverage("communications")
	if not bool(coverage.valid):
		environment["failed_coverage"] = coverage
		return "Production coverage missing before prefix sample"
	var before: Dictionary = app.station_session.state.export_state()
	var seconds_before: int = app.station_session.state.elapsed_seconds()
	var publications_before := publications
	var completed_before: int = _backing.completed
	var submitted_before: int = _backing.submitted
	var generation_before: int = _backing.wanted
	var drawn_before := Engine.get_frames_drawn()
	var gaps: Array[int] = []
	var samples := 0
	var root_sums := {"draws":0,"objects":0,"primitives":0}
	var child_sums := {"draws":0,"objects":0,"primitives":0}
	var whole_sums := {"draws":0,"objects":0,"primitives":0}
	var max_draws := 0
	var start_unix := Time.get_unix_time_from_system()
	var start := Time.get_ticks_usec()
	var last := start
	while last-start < 5000000:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		var problem := _backing_problem()
		if not problem.is_empty():
			return problem
		gaps.append(now-last)
		last = now
		if gaps.size() % 15 == 0:
			var counts: Dictionary = _backing.counters_for_frame(mode == "R")
			if not _backing_counts_valid(mode,counts):
				environment["failed_counters"] = {"mode":mode,"counts":counts}
				return "Prefix counter accounting rejected during sample"
			for key in root_sums:
				root_sums[key] += int(counts.root[key])
				child_sums[key] += int(counts.child[key])
				whole_sums[key] += int(counts.whole[key])
			max_draws = maxi(max_draws,int(counts.root.draws))
			samples += 1
	var end_unix := Time.get_unix_time_from_system()
	var drawn := Engine.get_frames_drawn()-drawn_before
	var updates: int = _backing.completed-completed_before
	var requests: int = _backing.submitted-submitted_before
	var after := _production_coverage("communications")
	var advanced: int = app.station_session.state.elapsed_seconds()-seconds_before
	var published := publications-publications_before
	if not bool(after.valid) or samples == 0 or drawn <= 0 or not _comms_case_matches("communications"):
		return "Prefix coverage/counters/context mismatch"
	if advanced != 0 or published != 0 or app.station_session.state.export_state() != before:
		return "Frozen prefix sample changed authoritative state"
	if requests != updates or updates != (drawn if mode == "R" else 0) or (mode != "R" and _backing.wanted != generation_before):
		environment["failed_update_counts"] = {"mode":mode,"requests":requests,"updates":updates,"drawn":drawn,"generation_start":generation_before,"generation_end":_backing.wanted}
		return "Prefix hit/refresh invariant rejected"
	for key in root_sums:
		root_sums[key] = float(root_sums[key])/samples
		child_sums[key] = float(child_sums[key])/samples
		whole_sums[key] = float(whole_sums[key])/samples
	gaps.sort()
	rows.append({"page":"communications","backing_mode":mode,"repeat":repeat,"frozen":true,"rate":1,"sample_us":5000000,
		"wall_us":last-start,"frames":gaps.size(),"drawn_frames":drawn,"mean_fps":float(gaps.size())*1000000.0/float(last-start),"mean_gap_us":float(last-start)/gaps.size(),
		"p50_us":_percentile(gaps,0.5),"p95_us":_percentile(gaps,0.95),"p99_us":_percentile(gaps,0.99),"max_gap_us":gaps[-1],
		"advanced_seconds":advanced,"publications":published,"canvas_samples":samples,
		"canvas_draw_calls_mean":root_sums.draws,"canvas_draw_calls_max":max_draws,"canvas_objects_mean":root_sums.objects,"canvas_primitives_mean":root_sums.primitives,
		"root_mean":root_sums,"child_mean":child_sums,"whole_mean":whole_sums,
		"refresh_requests":requests,"refresh_submissions":updates,"generation_start":generation_before,"generation_end":_backing.wanted,"fallbacks":_backing.fallbacks,
		"sample_start_unix_seconds":start_unix,"sample_end_unix_seconds":end_unix,"production_start":coverage,"production_end":after,"comms_context":_comms_context()})
	return ""

func _run_backing_compare() -> void:
	_representation_active = true
	environment["protocol"] = BACKING_PROTOCOL
	environment.fixture["scenario"] = "Frozen production COMMS opaque prefix A O C R R C O A; same-frame selection check"
	environment.fixture["case_count"] = 8
	environment.fixture["sample_us"] = 5000000
	environment.fixture.erase("home_sample_us")
	environment["timing_note"] = "A native; O omitted (not pixel-equivalent); C warm hit; R UPDATE_ONCE every frame. Reversed passes, each 1 s settle / 5 s sample. Readbacks outside timing. Whole-frame totals exclude stale child counters. Post-draw submissions are not GPU completion."
	environment["backing_preflight"] = []
	if get_window().size != Vector2i(1366,768) or app.preferences.palette != "amber" or RenderingServer.get_current_rendering_driver_name() != "opengl3_angle" or get_window().mode not in [Window.MODE_FULLSCREEN,Window.MODE_EXCLUSIVE_FULLSCREEN]:
		_finish("Prefix test requires standalone laptop ANGLE, native fullscreen 1366x768 and amber")
		return
	var spec := {"page":"communications","rate":1,"repeat":1,"frozen":true}
	var issue := prepare_case(spec)
	if not issue.is_empty():
		_finish(issue)
		return
	app._communications.select_device("SAT-01")
	var reference := await _compact_frame(8)
	await get_tree().create_timer(0.5).timeout
	var second := await _compact_frame(4)
	if reference == null or reference.detect_alpha() != Image.ALPHA_NONE or _backing_delta(reference,second) != 0 or not bool(_production_coverage("communications").valid):
		_finish("Frozen production prefix reference not opaque, stable or fully baked")
		return
	var adapter: Script = load("res://tests/comms_backing_pilot.gd")
	if adapter == null:
		_finish("Prefix diagnostic adapter missing")
		return
	_backing = adapter.new()
	environment["backing_reference"] = {"root":_backing.counters(get_viewport()),"whole":_backing.whole_counters(),"size":str(reference.get_size())}
	environment["backing_memory"] = {"before":_backing.memory(),"note":"Engine-reported memory, not driver residency; may be unavailable in Compatibility"}
	var allocate_start := Time.get_ticks_usec()
	issue = _backing.install(self,app)
	environment["backing_install_us"] = Time.get_ticks_usec()-allocate_start
	if not issue.is_empty():
		_finish(issue)
		return
	environment["backing_source"] = {"roots":_backing.prefix_paths.duplicate(),"items":_backing.source_count,"projection":str(_backing.projection),
		"child_size":str(_backing.child.size),"child_final":str(_backing.child.get_final_transform()),"shared_world":_backing.child.find_world_2d() == get_viewport().find_world_2d()}
	environment.backing_memory["after_install"] = _backing.memory()
	for i in range(BACKING_ORDER.size()):
		var mode: String = BACKING_ORDER[i]
		var before: int = _backing.completed
		var started := Time.get_ticks_usec()
		_backing.select(mode)
		await RenderingServer.frame_post_draw
		var first_submission_us := Time.get_ticks_usec()-started
		var updates: int = _backing.completed-before
		var first_counts: Dictionary = _backing.counters_for_frame(updates > 0)
		var first := _backing_read_root()
		var delta := _backing_delta(reference,first)
		var receipt := {"mode":mode,"first_delta":delta,"first_submission_us":first_submission_us,"updates":updates,"first_counts":first_counts}
		environment.backing_preflight.append(receipt)
		issue = _backing_problem()
		if mode == "O" and not environment.has("backing_omitted_root"):
			environment["backing_omitted_root"] = first_counts.root
		if mode in ["C","R"] and not environment.has("backing_child_counts"):
			environment["backing_child_counts"] = first_counts.child
			environment.backing_memory["after_first_capture"] = _backing.memory()
			var child_image := _backing_read_child()
			if child_image == null or child_image.detect_alpha() != Image.ALPHA_NONE:
				_finish("Child prefix texture missing or nonopaque")
				return
		var pixels_valid := (delta == 0 if mode == "A" else (delta > 1 and delta < 256 if mode == "O" else delta <= 1))
		if not issue.is_empty() or not pixels_valid or updates != (1 if mode in ["C","R"] else 0) or not _backing_counts_valid(mode,first_counts):
			if not pixels_valid:
				environment["failed_pixels"] = _backing_pixel_failure(reference,first)
			_finish(issue if not issue.is_empty() else "Prefix first-frame parity or counters rejected: "+mode)
			return
		issue = await _backing_sample(mode,1 if i < 4 else 2)
		if not issue.is_empty():
			_finish(issue)
			return
		var settled := await _compact_frame(2)
		delta = _backing_delta(reference,settled)
		rows[-1]["max_channel_delta_start"] = receipt.first_delta
		rows[-1]["max_channel_delta_end"] = delta
		if (mode == "A" and delta != 0) or (mode == "O" and (delta <= 1 or delta >= 256)) or (mode in ["C","R"] and delta > 1) or not _backing_problem().is_empty():
			environment["failed_pixels"] = _backing_pixel_failure(reference,settled)
			_finish("Prefix settled pixel or window check rejected: "+mode)
			return
	# A single unchanged refresh, including the following process interval.
	_backing.select("C")
	var warm := await _compact_frame(3)
	if _backing_delta(reference,warm) > 1 or not _backing_problem().is_empty():
		_finish("Prefix could not reacquire for isolated refresh")
		return
	await get_tree().process_frame
	var refresh_before: int = _backing.completed
	var refresh_start := Time.get_ticks_usec()
	_backing.invalidate()
	await get_tree().process_frame
	var first_gap := Time.get_ticks_usec()-refresh_start
	var refresh_counts: Dictionary = _backing.counters_for_frame(true)
	var following_start := Time.get_ticks_usec()
	await get_tree().process_frame
	var next_gap := Time.get_ticks_usec()-following_start
	var refresh_after: int = _backing.completed-refresh_before
	var refresh_image := await _compact_frame(1)
	var refresh_delta := _backing_delta(reference,refresh_image)
	environment["isolated_refresh"] = {"first_gap_us":first_gap,"following_gap_us":next_gap,"submissions":refresh_after,"counts":refresh_counts,"max_delta":refresh_delta}
	if refresh_after != 1 or refresh_delta > 1 or not _backing_counts_valid("C",refresh_counts):
		_finish("Isolated unchanged refresh rejected")
		return
	# G3 freshness proof, separate from timed blocks. Native first/settled
	# selection images are the reference, not a guessed new cache image.
	_backing.select("A")
	await _compact_frame(2)
	var view: Control = app._communications
	view.select_device("HF-01")
	await RenderingServer.frame_post_draw
	var native_first := _backing_read_root()
	var native_hf := await _compact_frame(4)
	view.select_device("SAT-01")
	var native_sat := await _compact_frame(4)
	if _backing_delta(reference,native_sat) != 0 or _backing_delta(reference,native_hf) <= 1 or not _backing_problem().is_empty():
		_finish("Native selection reference not reproducible")
		return
	_backing.select("C")
	await _compact_frame(4)
	var sat_prefix := _backing_read_child()
	var selection_before: int = _backing.completed
	view.select_device("HF-01")
	await RenderingServer.frame_post_draw
	var selected_first := _backing_read_root()
	var first_updates: int = _backing.completed-selection_before
	var selected_settled := await _compact_frame(4)
	var hf_prefix := _backing_read_child()
	var selection_delta := _backing_delta(native_first,selected_first)
	var selection_settled_delta := _backing_delta(native_hf,selected_settled)
	var prefix_delta := _backing_delta(sat_prefix,hf_prefix)
	environment["selection_check"] = {"target":view.selected_id,"first_delta":selection_delta,"settled_delta":selection_settled_delta,
		"prefix_changed":prefix_delta > 1 and prefix_delta < 256,"prefix_delta":prefix_delta,"first_submissions":first_updates,"total_submissions":_backing.completed-selection_before}
	if view.selected_id != "HF-01" or selection_delta > 1 or selection_settled_delta > 1 or prefix_delta >= 256 or (prefix_delta > 1 and first_updates != 1) or not _backing_problem().is_empty():
		environment["failed_pixels"] = _backing_pixel_failure(native_first,selected_first) if selection_delta > 1 else _backing_pixel_failure(native_hf,selected_settled)
		_finish("Prefix selection freshness rejected")
		return
	_backing.select("A")
	view.select_device("SAT-01")
	await _compact_frame(4)
	_backing.release()
	var restored := await _compact_frame(4)
	var restore_delta := _backing_delta(reference,restored)
	var restore_counts := _representation_counters()
	environment.backing_memory["after_release"] = _backing.memory()
	environment["backing_restore"] = {"max_delta":restore_delta,"root":restore_counts,"whole":_backing.whole_counters(),"fallbacks":_backing.fallbacks,
		"mask_restored":get_viewport().canvas_cull_mask == _backing.original_root_mask,"child_released":_backing.child == null,"replay_released":_backing.replay == null}
	_backing = null
	if restore_delta != 0 or restore_counts != environment.backing_reference.root or environment.backing_restore.whole != environment.backing_reference.whole or not bool(environment.backing_restore.mask_restored) or not bool(_production_coverage("communications").valid):
		_finish("Native prefix teardown did not restore original frame")
		return
	_finish("")

func _run_active_backing_compare() -> void:
	_representation_active = true
	var navigation_only := OS.get_cmdline_user_args().has("--backing-navigation-only")
	environment["protocol"] = NAVIGATION_BACKING_PROTOCOL if navigation_only else ACTIVE_BACKING_PROTOCOL
	environment.fixture["scenario"] = "Controlled real publication pacing: A/C/C/A idle, dual radio 1x and 5x; reversed workload order on repeat"
	environment.fixture["case_count"] = 0 if navigation_only else 12
	environment.fixture["sample_us"] = 0 if navigation_only else 5000000
	environment.fixture["warmup_us"] = 500000
	environment.fixture.erase("home_sample_us")
	environment["timing_note"] = "Actual station advance and query commands timed at fixed one-second simulated increments, wall-paced 1x/5x; automatic physics disabled for exact matching. No screenshots in timed blocks. Separate navigation and pointer parity checks."
	if get_window().size != Vector2i(1366,768) or app.preferences.palette != "amber" or RenderingServer.get_current_rendering_driver_name() != "opengl3_angle" or get_window().mode not in [Window.MODE_FULLSCREEN,Window.MODE_EXCLUSIVE_FULLSCREEN]:
		_finish("Active prefix test requires standalone laptop ANGLE, native fullscreen 1366x768 and amber")
		return
	var adapter: Script = load("res://tests/comms_backing_active.gd")
	if adapter == null:
		_finish("Active prefix diagnostic missing")
		return
	_active_backing = adapter.new(self)
	var outcome: Variant = await _active_backing.run(navigation_only)
	var problem: String = str(outcome) if outcome is String else "Active diagnostic aborted without a result"
	environment["active_stage"] = _active_backing.stage
	if problem.is_empty() and (_active_backing.navigation.size() != 4 or (not navigation_only and (rows.size() != 12 or _active_backing.receipts.size() != 1))):
		problem = "Incomplete active diagnostic at "+_active_backing.stage
	environment["active_navigation"] = _active_backing.navigation
	environment["active_parity"] = _active_backing.receipts
	_finish(problem)

func _run_production_backing_compare() -> void:
	_representation_active = true
	var resize_only: bool = _portability_backing_compare and OS.get_cmdline_user_args().has("--retained-portability-resize-only")
	environment["protocol"] = "retained-portability-v1" if _portability_backing_compare else ("electrical-retained-production-v1" if _electrical_backing_compare else PRODUCTION_BACKING_PROTOCOL)
	environment.fixture["scenario"] = "Actual opt-in COMMS backing; matched initial states; ordinary physics at 1x/5x; A/C/C/A"
	environment.fixture["case_count"] = 8 if _electrical_backing_compare or _portability_backing_compare else 12
	environment.fixture["sample_us"] = 5000000
	environment.fixture["warmup_us"] = 0
	environment.fixture.erase("home_sample_us")
	environment["timing_note"] = "Five-second free-running station physics blocks; real radio commands on observed seconds; actual exposure recorded, not forced equal end states. Readbacks only in separate parity/lifecycle checks."
	if _portability_backing_compare:
		var policy = preload("res://ui/instrumentation/comms_retained_backing.gd")
		var target: String = policy.portability_target(RenderingServer.get_current_rendering_driver_name(),get_window().size,OS.get_name(),OS.has_feature("arm64"))
		environment["portability_target"] = target
		environment["portability_arm64"] = OS.has_feature("arm64")
		environment["shell_policy"] = "production 12/12; COMMS native 0/20; native caps"
		environment.fixture["scenario"] = "P5 actual COMMS traffic1 / Electrical fault5, free-running A/C/C/A and physical window transition"
		environment["timing_note"] = "Matched active workloads, ordinary physics, no timed readbacks; exact frozen comparisons and real OS window geometry transition outside timing."
		if resize_only:
			environment["protocol"] = "retained-portability-resize-v1"
			environment.fixture["case_count"] = 0
			environment.fixture["sample_us"] = 0
			environment.fixture["scenario"] = "P5 native-only control and retained physical resize; no timed samples"
			environment["timing_note"] = "Supplemental untimed exact native endpoint control; preserve original timing reports."
		if target.is_empty() or app.preferences.palette != "amber" or not policy.target_supported(get_window(),true):
			_finish("P5 requires standalone native fullscreen desktop Windows OpenGL 2560x1440 or Linux ARM64 GLES 1024x600, amber")
			return
	elif get_window().size != Vector2i(1366,768) or app.preferences.palette != "amber" or RenderingServer.get_current_rendering_driver_name() != "opengl3_angle" or get_window().mode not in [Window.MODE_FULLSCREEN,Window.MODE_EXCLUSIVE_FULLSCREEN]:
		_finish("Production backing comparison requires standalone laptop ANGLE, native fullscreen 1366x768 and amber")
		return
	if _bank_policy_compare:
		environment["protocol"] = "comms-retained-bank-policy-v1"
		environment["shell_policy"] = "production 12/12 fixed; COMMS 20/20 vs no controller 0/20; native caps"
		environment.fixture["scenario"] = "COMMS traffic1; direct/retained x COMMS baked/native; A/B/C/D/D/C/B/A"
		environment.fixture["case_count"] = 8
		environment["bank_policy_treatments"] = {"A":"direct baked","B":"direct native","C":"retained baked","D":"retained native"}
		environment["timing_note"] = "Eight five-second live blocks; original fixture and identical starting states; separate actual selection/command and entry/reentry checks. Both COMMS banks switch together before construction; shared shell remains baked."
	if _electrical_backing_compare:
		environment.fixture["scenario"] = "Actual Electrical B policy; healthy 1x and exposed BT-01 fault 5x; A/C/C/A"
		environment["timing_note"] = "Free-running physics, actual flow/fault exposure and natural regenerations; separate untimed pixel checks."
	var adapter: Script = load("res://tests/retained_portability.gd" if _portability_backing_compare else ("res://tests/electrical_backing_production.gd" if _electrical_backing_compare else "res://tests/comms_backing_production.gd"))
	if adapter == null or not adapter.can_instantiate():
		_finish("Production backing diagnostic missing or cannot compile")
		return
	_production_backing = adapter.new(self)
	if _production_backing == null:
		_finish("Production backing diagnostic could not instantiate")
		return
	print("P5 diagnostic started: actual production policy" if _portability_backing_compare else ("P4B diagnostic started: actual production policy" if _electrical_backing_compare else "P3 diagnostic started: actual production policy"))
	var outcome: Variant
	if resize_only:
		outcome = await _production_backing.run_resize_only()
	elif _bank_policy_compare:
		outcome = await _production_backing.run_bank_policy()
	else:
		outcome = await _production_backing.run()
	var problem: String = str(outcome) if outcome is String else "Production diagnostic aborted without a result"
	environment["production_stage"] = _production_backing.stage
	environment["production_parity"] = _production_backing.receipts
	environment["production_navigation"] = _production_backing.navigation
	var expected_rows := 0 if resize_only else (8 if _bank_policy_compare or _electrical_backing_compare or _portability_backing_compare else 12)
	var expected_receipts := 2 if resize_only else (4 if _bank_policy_compare else (6 if _portability_backing_compare else 3))
	var expected_navigation := 0 if resize_only else (8 if _bank_policy_compare else 4)
	if problem.is_empty() and (rows.size() != expected_rows or _production_backing.receipts.size() != expected_receipts or _production_backing.navigation.size() != expected_navigation or _production_backing.stage != "complete"):
		problem = "Incomplete production diagnostic at "+_production_backing.stage
	_finish(problem)

func _compact_frame(frames: int) -> Image:
	for i in range(frames):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image == null or image.is_empty() or image.get_size() != get_window().size or not get_window().has_focus() or str(get_window().size) != environment.window_size or str(app.get_viewport_rect().size) != environment.resolution:
		return null
	image.convert(Image.FORMAT_RGBA8)
	return image

func _comms_annunciator_raster_preflight() -> bool:
	environment["annunciator_preflight"] = []
	for coupled in [false,true]:
		var spec := {"page":"communications","long_range":coupled,"frozen":true,"rate":1,"comms_static_baked":true,"comms_annunciator_baked":false}
		var problem := prepare_case(spec)
		if not problem.is_empty():
			environment["annunciator_preflight_error"] = problem
			return false
		var native := await _compact_frame(4)
		var native_status := _comms_static_coverage(spec)
		if native == null or not bool(native_status.valid):
			environment["annunciator_preflight_error"] = "Native reference or fixed bank coverage rejected"
			return false
		var view: Control = app._communications
		var profile := CommsAnnunciatorProfile.load_profile(RenderingServer.get_current_rendering_driver_name(),get_window().size,get_viewport_rect().size,app.preferences.palette)
		if profile == null:
			environment["annunciator_preflight_error"] = "Matrix profile unavailable"
			return false
		var geometry := CommsAnnunciatorProfile.geometry(view)
		if geometry.is_empty():
			return false
		var crop: Rect2i = geometry.crop
		var crops: Array[Rect2i] = [crop]
		_comms_annunciator_replay = CommsAnnunciatorReplay.new()
		view.add_child(_comms_annunciator_replay)
		if not _comms_annunciator_replay.install(view,profile,app.station_session):
			return false
		spec.comms_annunciator_baked = true
		var first := await _compact_frame(1)
		var first_status := _comms_static_coverage(spec)
		var settled := await _compact_frame(4)
		var settled_status := _comms_static_coverage(spec)
		var first_max := CompactPixels.crop_delta(native,first,crop,true)
		var settled_max := CompactPixels.crop_delta(native,settled,crop,true)
		var outside := first != null and settled != null and CompactCapture.outside_bank_matches(first,native,crops) and CompactCapture.outside_bank_matches(settled,native,crops)
		var passed: bool = outside and first_max <= 1 and settled_max <= 1 and bool(first_status.valid) and bool(settled_status.valid)
		environment.annunciator_preflight.append({"long_range":coupled,"passed":passed,"outside_exact":outside,"first_max_delta":first_max,"settled_max_delta":settled_max,"native":native_status,"first":first_status,"settled":settled_status})
		_release_comms_static()
		if not passed:
			return false
	return true

func _published() -> void:
	publications += 1

# Normal and frozen tests differ only in whether station advancement and
# its consequent publications occur. The real instrument remains rendered.
# Optional developer-only nested fixture breakdown; ordinary benchmarks
# leave it unset and retain their original fixture/measurement sequence.
func prepare_case(spec: Dictionary, timing: Callable = Callable()) -> String:
	var phase := Time.get_ticks_usec() if timing.is_valid() else 0
	app.station_session.set_config_paused(true)
	_release_sat_detail()
	_release_sat_static()
	_release_comms_static()
	if timing.is_valid():
		timing.call("release_previous",phase)
		phase = Time.get_ticks_usec()
	var candidate := State.new(null, true, _comms_manifest)
	if timing.is_valid():
		timing.call("construct_station",phase)
		phase = Time.get_ticks_usec()
	var problem := candidate.restore_candidate(baseline)
	if not problem.is_empty():
		return problem
	if timing.is_valid():
		timing.call("restore_station",phase)
		phase = Time.get_ticks_usec()
	if candidate.export_state() != baseline:
		return "fixture restore mismatch"
	if timing.is_valid():
		timing.call("validate_station",phase)
		phase = Time.get_ticks_usec()
	app.station_session.state = candidate
	if _shared_tier in ["network","networkquick","networkprofile"]:
		var network_problem := _prepare_network_state(candidate,spec)
		if not network_problem.is_empty():
			return network_problem
	if not _shared_tier.is_empty():
		if not app.station_session.set_time_rate(int(spec.rate)):
			return "unsupported shared workload rate"
	app._reset_loaded_workspaces()
	if timing.is_valid():
		timing.call("reset_workspaces",phase)
		phase = Time.get_ticks_usec()
	var destination: String = spec.page
	if _shared_tier == "software":
		if candidate.archive.load_software_samples(candidate.scenario_seconds()) != 20:
			return "SOFTWARE fixture provisioning mismatch"
	if _shared_tier == "comms":
		if candidate.vhf_link == null or not candidate.network.known_remote_node("RLY-01"):
			return "COMMS fixture requires authored radios and known RLY-01"
		match spec.page:
			"sat_ctrl_01", "sat_ctrl_02", "sat_data_01", "sat_data_02":
				app._communications_selection = "SAT-02" if spec.page.ends_with("02") else "SAT-01"
				destination = "satellite" if spec.page.begins_with("sat_ctrl") else "satellite_data"
			"catalogue":
				app._catalogue_selection = "LEO-017"
			"remote_node":
				app._remote_target = "RLY-01"
			"home", "communications", "equipment", "hf_link", "vhf_link", "network":
				pass
			_:
				return "invalid COMMS workload"
	if _shared_tier == "data":
		var workload: String = "data_reader" if spec.page == "data_reader_expanded" and data_bake_compare else spec.page
		var data_problem := _prepare_data_case(candidate, workload)
		if not data_problem.is_empty():
			return data_problem
		destination = "data_record" if workload == "data_reader" else "data"
		if data_bake_compare:
			app._data_position["expanded"] = spec.page == "data_reader_expanded"
			app._data_baking_pilot = bool(spec.data_baked)
			app._data_compact_pilot = data_compact_compare and bool(spec.get("compact_baked", false))
	app.page = destination
	app._notice = "GRAPHICS COMPARE %02d/%02d // ESC CANCEL" % [index + 1, _cases.size()]
	if data_bake_compare or sat_compact_compare or comms_static_compare or _shared_tier in ["network","networkquick","networkprofile"]:
		_entry_start_us = Time.get_ticks_usec()
	if timing.is_valid():
		timing.call("configure_context",phase)
		phase = Time.get_ticks_usec()
	app._render()
	if _shared_tier == "software":
		var body = app._archive_page._software
		body._remembered[0] = SOFTWARE_SOURCE
		body._select_group(0)
		if body.selection() != SOFTWARE_SOURCE or body.bank.slots.size() != 10 or body._items.size() != 18:
			return "SOFTWARE full-page fixture mismatch"
		_software_cycles = 0
		_software_active_frames = 0
	if _shared_tier in ["network","networkquick","networkprofile"]:
		var network_problem := _prepare_network_view(spec)
		if not network_problem.is_empty():
			return network_problem
	if timing.is_valid():
		timing.call("render_workspace",phase)
		phase = Time.get_ticks_usec()
	if sat_compact_compare:
		if bool(spec.long_range):
			var outcome: Dictionary = app.station_session.satellite_command("mode",app._satellite.terminal_id,"LONG RANGE")
			if not bool(outcome.get("accepted",false)):
				return "SAT compact long range setup rejected: " + str(outcome)
			app._refresh_overview()
		if bool(app._satellite._long_range) != bool(spec.long_range):
			return "SAT compact mode setup mismatch"
		_sat_acquire_us = 0
		if bool(spec.sat_compact_baked):
			var started := Time.get_ticks_usec()
			var profile := SatCompactProfile.load_profile(RenderingServer.get_current_rendering_driver_name(),get_window().size,get_viewport_rect().size,app.preferences.palette)
			if profile == null:
				return "SAT compact verified imported profile unavailable for current driver/window/palette"
			app._satellite.set_compact_bake_profile(profile)
			_sat_acquire_us = Time.get_ticks_usec()-started
		if sat_static_compare:
			_sat_static_acquire_us = 0
			if bool(spec.sat_static_baked):
				var static_started := Time.get_ticks_usec()
				var static_profile := SatStaticProfile.load_profile(RenderingServer.get_current_rendering_driver_name(),get_window().size,get_viewport_rect().size,app.preferences.palette)
				if static_profile == null:
					return "SAT static verified imported profile unavailable for current driver/window/palette"
				var groups := SatStaticProfile.active_groups(app._satellite)
				if groups != SatStaticProfile.GROUPS:
					return "SAT static expected all three owners"
				_sat_static_replay = SatStaticReplay.new()
				app._satellite.add_child(_sat_static_replay)
				if not _sat_static_replay.install(app._satellite,static_profile,groups):
					return "SAT static adapter installation failed"
				_sat_static_acquire_us = Time.get_ticks_usec()-static_started
		if sat_detail_compare:
			_sat_detail_acquire_us = 0
			if bool(spec.sat_detail_baked):
				var detail_started := Time.get_ticks_usec()
				var detail_profile := SatDetailProfile.load_profile(RenderingServer.get_current_rendering_driver_name(),get_window().size,get_viewport_rect().size,app.preferences.palette)
				if detail_profile == null:
					return "SAT detail verified imported profile unavailable for current driver/window/palette"
				var detail_view: Control = app._satellite
				_sat_detail_view = weakref(detail_view)
				_sat_detail_replay = SatDetailReplay.new()
				_sat_detail_replay.profile = detail_profile
				_sat_detail_replay.bind_view(detail_view)
				_sat_detail_replay.stage = "replay"
				detail_view._detail_bank = _sat_detail_replay
				for i in range(3):
					var button: Button = detail_view._heat_buttons[i]
					button.set("detail_painter",_sat_detail_replay.paint_heater.bind(button,SatDetailProfile.HEATERS[i]))
					button.queue_redraw()
				detail_view._face_live.queue_redraw()
				detail_view._console_live.queue_redraw()
				_sat_detail_acquire_us = Time.get_ticks_usec()-detail_started
	if comms_static_compare:
		_comms_static_acquire_us = 0
		var view: Control = app._communications
		if not is_instance_valid(view) or not bool(view.authored_radios) or view._equipment_canvases.size() != 6:
			return "COMMS static authored overview missing"
		view.select_device("SAT-01")
		if bool(spec.long_range):
			var outcome: Dictionary = app.station_session.satellite_command("mode","SAT-01","LONG RANGE")
			if not bool(outcome.get("accepted",false)):
				return "COMMS static long range setup rejected: " + str(outcome)
			app._refresh_overview()
		if bool(view._coupled()) != bool(spec.long_range) or view.selected_id != "SAT-01":
			return "COMMS static context setup mismatch"
		_comms_static_view = weakref(view)
		if bool(spec.comms_static_baked):
			var started := Time.get_ticks_usec()
			var profile := CommsStaticProfile.load_profile(RenderingServer.get_current_rendering_driver_name(),get_window().size,get_viewport_rect().size,app.preferences.palette)
			if profile == null:
				return "COMMS static verified imported profile unavailable for current driver/window/palette"
			view.set_static_bake_profile(profile,CommsStaticProfile.GROUPS)
			_comms_static_acquire_us = Time.get_ticks_usec()-started
		if comms_annunciator_compare:
			_comms_annunciator_acquire_us = 0
			if bool(spec.comms_annunciator_baked):
				var annunciator_started := Time.get_ticks_usec()
				var matrix_profile := CommsAnnunciatorProfile.load_profile(RenderingServer.get_current_rendering_driver_name(),get_window().size,get_viewport_rect().size,app.preferences.palette)
				if matrix_profile == null:
					return "COMMS verified matrix profile unavailable"
				_comms_annunciator_replay = CommsAnnunciatorReplay.new()
				view.add_child(_comms_annunciator_replay)
				if not _comms_annunciator_replay.install(view,matrix_profile,app.station_session):
					return "COMMS matrix benchmark replay install rejected"
				_comms_annunciator_acquire_us = Time.get_ticks_usec()-annunciator_started
	if data_bake_compare or sat_compact_compare or comms_static_compare or _shared_tier in ["network","networkquick","networkprofile"]:
		_entry_prepare_us = Time.get_ticks_usec() - _entry_start_us
		_entry_first_process_us = -1
	app.station_session.set_config_paused(spec.frozen)
	app._update_status()
	if app._rendered_page != destination:
		return "incorrect instrument"
	if _shared_tier == "comms" and not _comms_case_matches(spec.page):
		return "incorrect COMMS context"
	if _shared_tier == "data" and not _data_case_matches(spec.page):
		return "incorrect DATA context"
	if timing.is_valid():
		timing.call("finalize_context",phase)
	return ""

# Build the detached real station once per required fixture and restore its
# exact authoritative snapshot thereafter. No synthetic reachable states.
func _prepare_network_state(candidate: State, spec: Dictionary) -> String:
	var workload: String = spec.workload
	if workload in ["idle","orbital"]:
		return ""
	var fixture: String = "linked" if workload == "build" else ("traffic" if workload in ["traffic","activity"] else "reconstructed")
	if not _network_fixture.has("linked"):
		var session = app.station_session
		if candidate.vhf_link.readings().channel != NETWORK_NODES[0] and not session.terrestrial_command("VHF-01","channel",NETWORK_NODES[0]).accepted:
			return "NETWORK fixture repository access rejected"
		if not session.terrestrial_command("VHF-01","rack","NET-01").accepted or not session.terrestrial_command("VHF-01","connect").accepted:
			return "NETWORK fixture radio setup rejected"
		candidate.advance(3.0)
		if not candidate.vhf_link.is_linked():
			return "NETWORK fixture VHF not linked"
		_network_fixture["linked"] = candidate.export_state()
		var preview := candidate.preview_network_chain("VHF-01",NETWORK_NODES,NETWORK_EDGES)
		var submission: Dictionary = session.network_chain_submit(preview)
		if not submission.accepted:
			return "NETWORK fixture chain rejected: " + str(submission.message)
		_network_fixture["traffic"] = candidate.export_state()
		candidate.advance(120.0)
		for edge in NETWORK_EDGES:
			if candidate.external_world.configured_edge_state(edge) != "ENABLED":
				return "NETWORK reconstruction did not establish " + edge
		if candidate.network.remote_node_reading(NETWORK_NODES[-1]).node.status != "REACHABLE":
			return "NETWORK reconstruction endpoint not verified"
		_network_fixture["reconstructed"] = candidate.export_state()
	var expected: Dictionary = _network_fixture[fixture]
	# Station restore is deliberately fresh-object only. Never restore over
	# the advanced fixture builder or a previous restored station.
	var restored := State.new(null,true,_comms_manifest)
	var problem := restored.restore_candidate(expected)
	if not problem.is_empty():
		return problem
	if restored.export_state() != expected:
		return "NETWORK fixture restore mismatch"
	app.station_session.state = restored
	return ""

func _prepare_network_view(spec: Dictionary) -> String:
	var view = app._network
	if not is_instance_valid(view):
		return "NETWORK page missing"
	view.select_item("node","MERIDIAN",false)
	view._show_activity(false)
	var workload: String = spec.workload
	if workload == "orbital":
		view.select_item("node","LEO-017",false)
		if view.selected_id != "LEO-017" or view._map._coverage_key.is_empty():
			return "NETWORK orbital coverage missing"
	elif workload == "build":
		view.select_item("node","DAT-01",false)
		view.selection_action("build_node")
		view._select_map_item("node","RLY-26")
		view._select_map_item("node","RLY-27")
		if not view.has_preview() or view._selection.path.nodes != ["DAT-01","RLY-26","RLY-27"]:
			return "NETWORK multi-hop draft missing"
	elif workload == "activity":
		view._show_activity(true)
		if not view._operation_cards.has("VHF-01"):
			return "NETWORK activity chain missing"
	var map = view._map
	match str(spec.omit):
		"fascia":
			view.diagnostic_omit_fascia = true
			view.queue_redraw()
		"annunciators":
			view._annunciators.hide()
		"ground_marks":
			map._ground_layer.hide()
		"routes":
			map._ground_lines_layer.hide()
			map.diagnostic_omit_routes = true
			map.queue_redraw()
		"registers":
			view._inspection_screen.hide()
			view._right_bottom.hide()
		"minimap":
			var mini = view._pan_overview
			mini.diagnostic_omit_paint = true
			mini._view_fill.hide()
			mini._marks.hide()
			mini._view_outline.hide()
			mini.queue_redraw()
		"terrain":
			map.diagnostic_omit_terrain = true
			map._terrain_layer.hide()
		"orbitals":
			map._orbital_layer.hide()
			map._coverage_layer.hide()
		"traffic":
			map._traffic_layer.hide()
		"":
			pass
		_:
			return "Unknown NETWORK isolation category"
	return ""

func _network_context() -> Dictionary:
	var view = app._network
	var map = view._map
	var configured := 0
	for edge in view._snapshot.edges.values():
		if edge.configured:
			configured += 1
	var glyphs := 0
	for glyph in map._traffic_glyphs:
		if glyph.visible:
			glyphs += 1
	return {"target":view.selected_id,"configured_edges":configured,"known_edges":view._snapshot.edges.size(),
		"visible_edges":map._visible_edges.size(),"draft_hops":map.preview_edges.size(),"activity":view._activity_view.visible,
		"active_chain":not view._active_chain("VHF-01").is_empty(),"traffic_glyphs":glyphs,
		"coverage":not map._coverage_key.is_empty(),"pan":map.pan,"map_size":str(map.size),
		"omissions":{"fascia":view.diagnostic_omit_fascia,"annunciators":not view._annunciators.visible,
			"ground_marks":not map._ground_layer.visible,"routes":map.diagnostic_omit_routes and not map._ground_lines_layer.visible,
			"registers":not view._inspection_screen.visible and not view._right_bottom.visible,
			"minimap":view._pan_overview.diagnostic_omit_paint and not view._pan_overview._view_fill.visible and not view._pan_overview._marks.visible and not view._pan_overview._view_outline.visible,"terrain":map.diagnostic_omit_terrain and not map._terrain_layer.visible,
			"orbitals":not map._orbital_layer.visible and not map._coverage_layer.visible,"traffic":not map._traffic_layer.visible}}

func _network_context_matches(spec: Dictionary, context: Dictionary) -> bool:
	for role in context.omissions:
		if bool(context.omissions[role]) != (role == spec.omit):
			return false
	if spec.workload == "build":
		return context.target == NETWORK_NODES[2] and context.draft_hops == 2
	if spec.workload == "orbital":
		return context.target == "LEO-017" and context.coverage
	if spec.workload == "activity":
		return context.activity
	if spec.workload in ["reconstructed","pan"]:
		return context.configured_edges >= NETWORK_EDGES.size()
	return context.target == "MERIDIAN"

# Verify the actual rendered page and terminal/record identity, not only the requested case.
func _comms_context() -> Dictionary:
	var page: String = app._rendered_page
	var target := ""
	match page:
		"satellite":
			if is_instance_valid(app._satellite):
				target = app._satellite.terminal_id
		"satellite_data":
			if is_instance_valid(app._satellite_data):
				target = app._satellite_data.terminal_id
		"hf_link", "vhf_link":
			if is_instance_valid(app._hf_link):
				target = app._hf_link.radio_id
		"catalogue":
			if is_instance_valid(app._catalogue):
				target = app._catalogue.selected_id
		"network":
			if is_instance_valid(app._network):
				target = app._network.selected_id
		"remote_node":
			if is_instance_valid(app._remote_node):
				target = app._remote_node.target
	return {"page": page, "target": target}

func _comms_case_matches(workload: String) -> bool:
	var expected_page := workload
	var expected_target := ""
	match workload:
		"sat_ctrl_01", "sat_ctrl_02", "sat_data_01", "sat_data_02":
			expected_page = "satellite" if workload.begins_with("sat_ctrl") else "satellite_data"
			expected_target = "SAT-02" if workload.ends_with("02") else "SAT-01"
		"hf_link":
			expected_target = "HF-01"
		"vhf_link":
			expected_target = "VHF-01"
		"catalogue":
			expected_target = "LEO-017"
		"network":
			expected_target = "MERIDIAN"
		"remote_node":
			expected_target = "RLY-01"
	return _comms_context() == {"page": expected_page, "target": expected_target}

# Match real archive content and selections, not synthetic widget trees.
# Both revisions already own these developer definitions and archive APIs.
func _prepare_data_case(candidate: State, workload: String) -> String:
	if workload not in DATA_PAGES:
		return "invalid DATA workload"
	var now := candidate.scenario_seconds()
	if candidate.archive.load_samples(now) != 6 or candidate.archive.load_narrative_preview(now) != 22:
		return "DATA fixture provisioning mismatch"
	for i in range(7):
		if not candidate.archive.receive_generated("benchmark.data.report.%02d" % i,
				{"title": "Illustrative status observation %02d" % i, "category": "ENVIRONMENTAL",
				"size": 64, "fields": {"Status": "BENCHMARK FIXTURE", "Index": i}},
				"BENCHMARK FIXTURE", now, now, -1, -1, true):
			return "DATA generated fixture rejected"
	if workload == "data_browser":
		app._data_position = {"category": "CORRESPONDENCE", "pane": "library", "library_id": DATA_MESSAGE_ID}
	elif workload == "data_reader":
		app._data_position = {"category": "DOCUMENTS", "pane": "library", "library_id": DATA_DOCUMENT_ID}
		app._data_view_id = DATA_DOCUMENT_ID
		if not app.station_session.open_archive_record(DATA_DOCUMENT_ID):
			return "DATA reader fixture rejected"
	return ""

func _data_context() -> Dictionary:
	var view = app._archive_page
	if not is_instance_valid(view):
		return {}
	return {"archive_records": view._records.size(), "generated": view._generated.size(),
		"category": view.category, "library_id": view.library_id, "viewer_id": view.viewer_id}

func _data_case_matches(workload: String) -> bool:
	var context := _data_context()
	if context.get("archive_records", 0) != DATA_RECORD_COUNT or context.get("generated", 0) != 8:
		return false
	if data_bake_compare:
		var expanded: bool = app._archive_page.reader_expanded
		if expanded != (workload == "data_reader_expanded"):
			return false
		if workload == "data_reader_expanded":
			workload = "data_reader"
	match workload:
		"data_dashboard":
			return context.category.is_empty() and context.viewer_id.is_empty() and context.library_id.is_empty()
		"data_browser":
			return context.category == "CORRESPONDENCE" and context.library_id == DATA_MESSAGE_ID and context.viewer_id.is_empty()
		"data_reader":
			return context.category == "DOCUMENTS" and context.library_id == DATA_DOCUMENT_ID and context.viewer_id == DATA_DOCUMENT_ID
	return false

func _data_bake_coverage(spec: Dictionary) -> Dictionary:
	var shell_status: Dictionary = app._baked_rendering_status()
	var data_status: Dictionary = app._archive_page.cartridge_bake_status()
	var total: int = 0 if spec.page == "data_reader_expanded" else 6
	var expected: int = total if spec.data_baked else 0
	var valid: bool = shell_status.get("baked", -1) == 12 and shell_status.get("total", -1) == 12 and data_status.get("total", -1) == total and data_status.get("baked", -1) == expected and bool(data_status.get("requested", false)) == bool(spec.data_baked)
	var result := {"valid":valid, "shell":shell_status, "data":data_status}
	if data_compact_compare:
		var compact_status: Dictionary = app._archive_page.compact_bake_status()
		var compact_total := 6 if spec.page in ["data_dashboard", "data_browser"] else 7
		var compact_requested: bool = bool(spec.get("compact_baked", false))
		result["compact"] = compact_status
		result["valid"] = valid and compact_status.total == compact_total and compact_status.baked == (compact_total if compact_requested else 0) and compact_status.requested == compact_requested
	return result

func _sat_compact_coverage(spec: Dictionary) -> Dictionary:
	var shell_status: Dictionary = app._baked_rendering_status()
	var view_status: Dictionary = app._satellite.compact_bake_status()
	var expected := 12 if bool(spec.long_range) else 11
	var valid: bool = _comms_case_matches(spec.page) and bool(app._satellite._long_range) == bool(spec.long_range) and not app._satellite._preview_active() and int(shell_status.baked) == 12 and int(shell_status.total) == 12 and int(view_status.total) == expected and int(view_status.baked) == (expected if bool(spec.sat_compact_baked) else 0)
	var result := {"valid":valid,"shell":shell_status,"sat_compact":view_status}
	if sat_static_compare:
		var groups := SatStaticProfile.active_groups(app._satellite)
		var static_status := {"baked":0,"total":7,"counts":{"procedural":7}}
		var native_connected := true
		if is_instance_valid(_sat_static_replay):
			static_status = _sat_static_replay.coverage()
		else:
			for group in SatStaticProfile.GROUPS:
				var owner := SatStaticProfile.group_owner(app._satellite,group)
				if not is_instance_valid(owner) or not owner.draw.is_connected(SatStaticProfile.native_painter(app._satellite,group)):
					native_connected = false
		var requested: bool = bool(spec.sat_static_baked)
		result["sat_static"] = static_status
		result["valid"] = valid and groups == SatStaticProfile.GROUPS and int(static_status.total) == 7 and int(static_status.baked) == (7 if requested else 0) and (is_instance_valid(_sat_static_replay) if requested else (not is_instance_valid(_sat_static_replay) and native_connected))
	if sat_detail_compare:
		var detail_view: Control = app._satellite
		var roles := SatDetailProfile.active_roles(detail_view)
		var detail_expected := 16 if bool(spec.long_range) else 13
		var detail_requested: bool = bool(spec.sat_detail_baked)
		var detail_status := {"baked":0,"total":roles.size(),"counts":{"procedural":roles.size()}}
		var binding_valid: bool = detail_view._detail_bank == null and _sat_detail_replay == null
		if detail_requested and _sat_detail_replay != null:
			detail_status = _sat_detail_replay.coverage(roles)
			binding_valid = detail_view._detail_bank == _sat_detail_replay and _sat_detail_replay.stage == "replay" and _sat_detail_replay.condition_mask == -1 and _sat_detail_replay.numeric_variant == -1
		for i in range(3):
			var button: Button = detail_view._heat_buttons[i]
			var painter: Callable = button.get("detail_painter")
			binding_valid = binding_valid and (painter == _sat_detail_replay.paint_heater.bind(button,SatDetailProfile.HEATERS[i]) if detail_requested and _sat_detail_replay != null else not painter.is_valid())
		result["sat_detail"] = detail_status
		result["valid"] = bool(result.valid) and binding_valid and int(detail_status.total) == detail_expected and int(detail_status.baked) == (detail_expected if detail_requested else 0)
	return result

# Diagnostic-only switch set before prepare_case or actual page entry.
# Do not call P: that would also change the fixed shared-shell bank.
func set_bank_policy_treatment(baked: bool) -> void:
	if not _bank_policy_compare:
		return
	_bank_policy_baked = baked
	app._comms_baking_pilot = baked

# Observe the ordinary production controller, never a bank-local test adapter.
func _production_coverage(page: String) -> Dictionary:
	var shell: Dictionary = app._baked_rendering_status()
	var valid: bool = bool(shell.requested) and int(shell.baked) == 12 and int(shell.total) == 12
	var result := {"valid":valid,"shell":shell}
	if page == "communications":
		var view: Control = app._communications
		if _bank_policy_compare:
			result["controller_present"] = is_instance_valid(app._comms_bake)
			result["pilot_requested"] = app._comms_baking_pilot
			if not _bank_policy_baked and is_instance_valid(view):
				var static_status: Dictionary = view.static_bake_status()
				var static_native: bool = int(static_status.baked) == 0 and view._static_bake_profile == null and view._static_bake_layers.is_empty() and view._static_bake_groups.is_empty()
				var matrix: Dictionary = _comms_annunciator_coverage(view,false)
				# The normal production replay is not the host's bank-local
				# adapter. Independently exclude a production replay child.
				var replay_present := false
				for child in view.get_children():
					if child.get_script() == preload("res://ui/instrumentation/comms_annunciator_replay.gd"):
						replay_present = true
				matrix["valid"] = bool(matrix.valid) and not replay_present
				var caps := _comms_native_cap_coverage(view,28 if bool(view._coupled()) else 30)
				result["comms"] = {"requested":false,"baked":0,"total":20,"static":static_status,"matrix":matrix,"acquisition":{"attempts":0,"last":{}}}
				result["compact"] = caps
				result["valid"] = valid and not bool(result.controller_present) and not bool(result.pilot_requested) and static_native and bool(matrix.valid) and bool(caps.valid)
				return result
		if not is_instance_valid(view) or not is_instance_valid(app._comms_bake):
			result["valid"] = false
			result["reason"] = "Production COMMS controller missing"
			return result
		var comms: Dictionary = app._comms_bake.coverage()
		var caps := _comms_native_cap_coverage(view,28 if bool(view._coupled()) else 30)
		result["comms"] = comms
		result["compact"] = caps
		# Both P5 targets have verified shell profiles but no committed
		# COMMS static/matrix profiles. Require actual native fallback in
		# both treatments; do not generate or disable banks for the test.
		var expected_comms := 0 if _portability_backing_compare else 20
		result["valid"] = valid and bool(comms.requested) and int(comms.baked) == expected_comms and int(comms.total) == 20 and bool(caps.valid)
		if _bank_policy_compare:
			result["valid"] = bool(result.valid) and _bank_policy_baked and bool(result.pilot_requested) and bool(result.controller_present) and int(comms.static.baked) == 10 and int(comms.matrix.baked) == 10 and bool(comms.matrix.valid)
	elif page.begins_with("sat_ctrl_"):
		if not is_instance_valid(app._satellite):
			result["valid"] = false
			return result
		var sat: Dictionary = app._satellite.sat_bake_status()
		result["sat"] = sat
		result["valid"] = valid and int(sat.total) > 0 and int(sat.baked) == int(sat.total)
	return result

func _comms_static_coverage(spec: Dictionary) -> Dictionary:
	var shell_status: Dictionary = app._baked_rendering_status()
	var view: Control = app._communications
	var requested: bool = bool(spec.comms_static_baked)
	if not is_instance_valid(view):
		return {"valid":false,"shell":shell_status,"reason":"overview missing"}
	var status: Dictionary = view.static_bake_status()
	var expected: int = CommsStaticProfile.ROLES.size() if requested else 0
	var binding_valid: bool = view._static_bake_profile != null and view._static_bake_groups == CommsStaticProfile.GROUPS and view._static_bake_layers.size() == CommsStaticProfile.GROUPS.size() if requested else view._static_bake_profile == null and view._static_bake_layers.is_empty() and view._static_bake_groups.is_empty()
	var context_valid: bool = _comms_case_matches(spec.page) and bool(view.authored_radios) and bool(view._coupled()) == bool(spec.long_range) and view.selected_id == "SAT-01" and view._assignment.is_empty()
	var valid: bool = context_valid and binding_valid and int(shell_status.baked) == 12 and int(shell_status.total) == 12 and int(status.baked) == expected and int(status.total) == expected
	var result := {"valid":valid,"shell":shell_status,"comms_static":status,"requested":requested,"eligible_roles":CommsStaticProfile.ROLES.size(),"binding_valid":binding_valid,"context_valid":context_valid}
	if comms_annunciator_compare:
		var cap_status := _comms_native_cap_coverage(view,28 if bool(spec.long_range) else 30)
		var matrix_status := _comms_annunciator_coverage(view,bool(spec.comms_annunciator_baked))
		result["compact"] = cap_status
		result["annunciator"] = matrix_status
		result["valid"] = valid and bool(cap_status.valid) and bool(matrix_status.valid)
	return result

func _comms_annunciator_coverage(view: Control,requested: bool) -> Dictionary:
	var owner: Control = view.get("_annunciator_canvas")
	if not is_instance_valid(owner):
		return {"valid":false,"reason":"matrix owner missing"}
	if requested:
		if not is_instance_valid(_comms_annunciator_replay):
			return {"valid":false,"reason":"matrix adapter missing"}
		var status := _comms_annunciator_replay.coverage()
		status["valid"] = bool(status.valid) and int(status.baked) == 10 and int(status.total) == 10
		status["requested"] = true
		return status
	return {"valid":owner.is_visible_in_tree() and not is_instance_valid(_comms_annunciator_replay),"requested":false,"baked":0,"total":10,"states":view._annunciator_key.duplicate()}

func _comms_native_cap_coverage(view: Control,expected: int) -> Dictionary:
	var bank: Control = view.get("_cap_bank")
	if not is_instance_valid(bank) or not bool(bank.get("grouped")):
		return {"valid":false,"reason":"native grouped bank unavailable"}
	var installed: Array = bank.get("caps")
	var controls: Dictionary = view.get("_controls")
	var native_roles := []
	var valid: bool = bank.is_visible_in_tree() and installed.size() == COMMS_NATIVE_CAP_ROLES.size()
	for role in COMMS_NATIVE_CAP_ROLES:
		var cap: Variant = controls.get(role)
		var visible: bool = not (expected == 28 and role in ["SAT-02/assign","SAT-02/upload"])
		if not is_instance_valid(cap) or cap not in installed or not cap.external_paint or cap.is_visible_in_tree() != visible:
			valid = false
		elif visible:
			native_roles.append(role)
	return {"valid":valid and native_roles.size() == expected,"requested":false,"baked":0,"total":expected,"native_roles":native_roles,"expected":expected}

func _release_comms_static() -> void:
	if is_instance_valid(_comms_annunciator_replay):
		_comms_annunciator_replay.release()
		_comms_annunciator_replay.queue_free()
		_comms_annunciator_replay = null
	if _comms_static_view != null:
		var view: Variant = _comms_static_view.get_ref()
		if is_instance_valid(view):
			view.set_static_bake_profile(null)
	_comms_static_view = null

func _release_sat_detail() -> void:
	if _sat_detail_view != null:
		var detail_view: Variant = _sat_detail_view.get_ref()
		if is_instance_valid(detail_view):
			for button in detail_view._heat_buttons:
				button.detail_painter = Callable()
				button.queue_redraw()
			detail_view._detail_bank = null
			detail_view._face_live.queue_redraw()
			detail_view._console_live.queue_redraw()
	_sat_detail_view = null
	_sat_detail_replay = null

func _release_sat_static() -> void:
	if is_instance_valid(_sat_static_replay):
		_sat_static_replay.release()
		_sat_static_replay.queue_free()
		_sat_static_replay = null

func _software_context() -> Dictionary:
	var body = app._archive_page._software
	var ram: Dictionary = app.station_session.state.archive.upload_ram(app.station_session.state.scenario_seconds())
	return {"selection":body.selection(),"slots":body.bank.slots.size(),"packages":body._items.size(),
		"ram_id":ram.get("id",""),"busy":ram.get("busy",false),"staged":ram.get("staged",false),
		"elapsed":ram.get("elapsed",0)}

func _software_step() -> bool:
	var ram: Dictionary = app.station_session.state.archive.upload_ram(app.station_session.state.scenario_seconds())
	if not ram.is_empty() and not ram.busy:
		if not app.station_session.software_upload_command("clear",SOFTWARE_SOURCE).accepted:
			return false
		ram = {}
	if ram.is_empty():
		if not app.station_session.software_upload_command("stage",SOFTWARE_SOURCE).accepted:
			return false
		_software_cycles += 1
	return true

func _start_case() -> void:
	if diagnostic_mode != 0:
		_set_viewport_timing(false)
	var problem := prepare_case(_cases[index])
	if not problem.is_empty():
		_finish(problem)
		return
	if diagnostic_mode != 0:
		_cpu_times.clear()
		_cpu_invalid = 0
		_cpu_duplicates = 0
		_last_drawn_frame = -1
		_set_viewport_timing(bool(_cases[index].get("viewport_timing",false)))
	_warmup_until = Time.get_ticks_usec() + _warmup_duration_us()
	_sample_start = -1
	_gaps.clear()
	_draw_sum = 0
	_draw_max = 0
	_object_sum = 0
	_primitive_sum = 0
	_canvas_samples = 0
	_frozen_start = {}

func _set_viewport_timing(enabled: bool) -> void:
	if _timing_viewport.is_valid():
		RenderingServer.viewport_set_measure_render_time(_timing_viewport,false)
		_timing_viewport = RID()
	if enabled and DisplayServer.get_name() != "headless":
		_timing_viewport = get_viewport().get_viewport_rid()
		RenderingServer.viewport_set_measure_render_time(_timing_viewport,true)

func _exit_tree() -> void:
	_set_viewport_timing(false)
	if _production_backing != null:
		_production_backing.release()
	if _active_backing != null:
		_active_backing.release()

func _sample_viewport_cpu() -> void:
	if not _timing_viewport.is_valid():
		return
	var drawn := Engine.get_frames_drawn()
	if drawn == _last_drawn_frame:
		_cpu_duplicates += 1
		return
	_last_drawn_frame = drawn
	var elapsed_ms := RenderingServer.viewport_get_measured_render_time_cpu(_timing_viewport)
	if not is_finite(elapsed_ms) or elapsed_ms <= 0.0:
		_cpu_invalid += 1
		return
	_cpu_times.append(maxi(1,roundi(elapsed_ms*1000.0)))

# CPU timing may be unavailable even on a real display. Never represent
# an absent observation as zero-duration work, or infer GPU time from it.
static func cpu_timing_summary(samples: Array[int], invalid: int, duplicates: int) -> Dictionary:
	var result := {"valid_samples":samples.size(),"invalid_samples":invalid,"duplicate_drawn_frame_skips":duplicates,"available":not samples.is_empty()}
	if not samples.is_empty():
		var sorted := samples.duplicate()
		sorted.sort()
		var total := 0
		for value in sorted:
			total += value
		result.merge({"mean_us":float(total)/sorted.size(),"p50_us":_percentile(sorted,0.5),"p95_us":_percentile(sorted,0.95),"p99_us":_percentile(sorted,0.99),"max_us":sorted[-1]})
	return result

func _input(event: InputEvent) -> void:
	# Block all gameplay input, including while preparing and after results.
	get_viewport().set_input_as_handled()
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE):
		if _representation_active:
			_representation_cancelled = true
		elif _running:
			_finish("cancelled")
		elif not _result_visible or _result_escape_armed:
			get_tree().quit()

func _process(_delta: float) -> void:
	if not _running:
		# Result-screen fallback: a viewport or child may consume the key
		# event. Poll only after sampling has ended; never alter measurements.
		if _result_visible:
			var escape_down := Input.is_physical_key_pressed(KEY_ESCAPE) or Input.is_key_pressed(KEY_ESCAPE)
			if not escape_down:
				_result_escape_armed = true
			elif _result_escape_armed:
				get_tree().quit()
		return
	if str(get_window().size) != environment.window_size or str(app.get_viewport_rect().size) != environment.resolution:
		_finish("window geometry changed")
		return
	if not Engine.is_embedded_in_editor() and not get_window().has_focus():
		_finish("window focus lost")
		return
	var now := Time.get_ticks_usec()
	if (data_bake_compare or sat_compact_compare or comms_static_compare or _shared_tier in ["network","networkquick","networkprofile"]) and _entry_first_process_us < 0:
		_entry_first_process_us = now - _entry_start_us
	if _shared_tier in ["network","networkquick","networkprofile"]:
		var spec: Dictionary = _cases[index]
		if spec.workload == "pan":
			var map = app._network._map
			var fraction := pingpong(float(now-(_warmup_until-_warmup_duration_us()))/2000000.0,1.0)
			map.set_pan(map.pan_limit()*fraction)
			if _sample_start >= 0:
				_network_pan_steps += 1
				_network_pan_min = minf(_network_pan_min,map.pan)
				_network_pan_max = maxf(_network_pan_max,map.pan)
		if _sample_start >= 0 and spec.workload in ["traffic","activity"]:
			var glyphs := 0
			for glyph in app._network._map._traffic_glyphs:
				if glyph.visible:
					glyphs += 1
			if glyphs > 0:
				_network_traffic_frames += 1
				_network_max_glyphs = maxi(_network_max_glyphs,glyphs)
	if now < _warmup_until:
		return
	if _sample_start < 0:
		if _shared_tier == "software":
			if _cases[index].workload == "stage" and not _software_step():
				_finish("SOFTWARE stage command rejected")
				return
			_software_start = _software_context()
		if _shared_tier in ["network","networkquick","networkprofile"]:
			_network_start = _network_context()
			if not _network_context_matches(_cases[index],_network_start):
				environment["failed_network_context"] = _network_start
				_finish("NETWORK case context mismatch at start")
				return
			_network_pan_steps = 0
			_network_pan_min = INF
			_network_pan_max = -INF
			_network_traffic_frames = 0
			_network_max_glyphs = 0
		if comms_static_compare:
			_comms_static_start = _comms_static_coverage(_cases[index])
			if not bool(_comms_static_start.valid):
				environment["failed_coverage"] = _comms_static_start
				_finish("COMMS static activation mismatch at sample start")
				return
		if sat_compact_compare:
			_sat_bake_start = _sat_compact_coverage(_cases[index])
			if not bool(_sat_bake_start.valid):
				environment["failed_coverage"] = _sat_bake_start
				_finish("SAT bake activation mismatch at sample start")
				return
		if data_bake_compare:
			_data_bake_start = _data_bake_coverage(_cases[index])
			if not bool(_data_bake_start.valid):
				environment["failed_coverage"] = _data_bake_start
				_finish("DATA bake activation mismatch at sample start")
				return
		if _production_screen:
			_production_start = _production_coverage(_cases[index].page)
			if not bool(_production_start.valid):
				environment["failed_coverage"] = _production_start
				_finish("Production bake coverage mismatch at sample start")
				return
		_first_second = app.station_session.state.elapsed_seconds()
		_first_publications = publications
		if _cases[index].frozen:
			_frozen_start = app.station_session.state.export_state()
		if not _shared_tier.is_empty():
			_shell_geometry = _capture_shell_geometry()
		if diagnostic_mode != 0 or not _shared_tier.is_empty():
			_sample_start_unix = Time.get_unix_time_from_system()
			_last_drawn_frame = Engine.get_frames_drawn()
		if _shared_tier == "networkprofile":
			_begin_network_capture()
		_sample_start = Time.get_ticks_usec()
		_last_us = _sample_start
		return
	if _shared_tier == "software" and _cases[index].workload == "stage":
		if not _software_step():
			_finish("SOFTWARE cycle command rejected")
			return
		if app._archive_page._software.bank.moving >= 0:
			_software_active_frames += 1
	var gap := now - _last_us
	if gap <= 0:
		return
	_last_us = now
	_gaps.append(gap)
	if diagnostic_mode == 1 and _timing_viewport.is_valid():
		_sample_viewport_cpu()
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
	if duration < int(_cases[index].get("sample_us", _sample_duration_us())):
		return
	var row := _cases[index].duplicate()
	if _network_capture != null:
		row["profile"] = _end_network_capture()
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
	if _shared_tier in ["network","networkquick","networkprofile"]:
		var context := _network_context()
		row["network_start"] = _network_start
		row["network_end"] = context
		row["entry_prepare_us"] = _entry_prepare_us
		row["entry_first_process_us"] = _entry_first_process_us
		row["pan_steps"] = _network_pan_steps
		row["pan_span"] = _network_pan_max-_network_pan_min if _network_pan_steps>0 else 0.0
		row["traffic_frames"] = _network_traffic_frames
		row["max_traffic_glyphs"] = _network_max_glyphs
		if not _network_context_matches(row,context) or (row.workload=="pan" and row.pan_span<=0):
			environment["failed_network_context"] = context
			_finish("NETWORK case context mismatch at end")
			return
	if _shared_tier == "software":
		row["software_start"] = _software_start
		row["software_end"] = _software_context()
		row["active_frames"] = _software_active_frames
		row["cycles"] = _software_cycles
		if row.software_end.selection != SOFTWARE_SOURCE or row.software_end.slots != 10 or row.software_end.packages != 18 or (row.workload == "stage" and (row.cycles < 1 or row.active_frames < row.frames * 0.9)) or (row.workload == "idle" and not String(row.software_end.ram_id).is_empty()):
			_finish("SOFTWARE workload mismatch")
			return
	if _shared_tier == "comms":
		if not _comms_case_matches(row.page):
			_finish("COMMS case context changed")
			return
		row["comms_context"] = _comms_context()
	if _shared_tier == "data":
		if not _data_case_matches(row.page):
			_finish("DATA case context changed")
			return
		row["data_context"] = _data_context()
	if sat_compact_compare:
		row["coverage_start"] = _sat_bake_start
		var end_sat_coverage := _sat_compact_coverage(row)
		row["coverage_end"] = end_sat_coverage
		row["entry_prepare_us"] = _entry_prepare_us
		row["entry_first_process_us"] = _entry_first_process_us
		row["sat_profile_acquire_us"] = _sat_acquire_us
		if sat_static_compare:
			row["sat_static_acquire_us"] = _sat_static_acquire_us
		if sat_detail_compare:
			row["sat_detail_acquire_us"] = _sat_detail_acquire_us
		if not bool(end_sat_coverage.valid):
			environment["failed_coverage"] = end_sat_coverage
			_finish("SAT bake activation mismatch at sample end")
			return
	if comms_static_compare:
		row["coverage_start"] = _comms_static_start
		var end_comms_coverage := _comms_static_coverage(row)
		row["coverage_end"] = end_comms_coverage
		row["entry_prepare_us"] = _entry_prepare_us
		row["entry_first_process_us"] = _entry_first_process_us
		row["comms_static_acquire_us"] = _comms_static_acquire_us
		if comms_annunciator_compare:
			row["comms_annunciator_acquire_us"] = _comms_annunciator_acquire_us
		if not bool(end_comms_coverage.valid):
			environment["failed_coverage"] = end_comms_coverage
			_finish("COMMS static activation mismatch at sample end")
			return
	if data_bake_compare:
		row["coverage_start"] = _data_bake_start
		var end_coverage := _data_bake_coverage(row)
		row["coverage_end"] = end_coverage
		row["entry_prepare_us"] = _entry_prepare_us
		row["entry_first_process_us"] = _entry_first_process_us
		var acquisition: Dictionary = app._archive_page.cartridge_acquisition_status()
		row["cartridge_acquisition"] = acquisition
		if data_compact_compare:
			var compact_acquisition: Dictionary = app._archive_page.compact_acquisition_status()
			row["compact_acquisition"] = compact_acquisition
			var compact_requested: bool = bool(row.compact_baked)
			var compact_slots := 6 if row.page in ["data_dashboard", "data_browser"] else 7
			if int(compact_acquisition.attempts) != (1 if compact_requested else 0) or int(compact_acquisition.retained_slots) != (compact_slots if compact_requested else 0):
				environment["failed_compact_acquisition"] = compact_acquisition
				_finish("DATA compact acquisition/lifetime mismatch")
				return
		var visible_baked: bool = bool(row.data_baked) and row.page != "data_reader_expanded"
		if int(acquisition.attempts) != (1 if visible_baked else 0) or int(acquisition.retained_slots) != (6 if visible_baked else 0):
			environment["failed_acquisition"] = acquisition
			_finish("DATA bake acquisition/lifetime mismatch")
			return
		if not bool(end_coverage.valid):
			environment["failed_coverage"] = end_coverage
			_finish("DATA bake activation mismatch at sample end")
			return
	if _production_screen:
		row["production_start"] = _production_start
		row["production_end"] = _production_coverage(row.page)
		if not bool(row.production_end.valid):
			environment["failed_coverage"] = row.production_end
			_finish("Production bake coverage mismatch at sample end")
			return
	if not _shared_tier.is_empty():
		row["shell_geometry"] = _shell_geometry
		row["shell_geometry_end"] = _capture_shell_geometry()
		if app.station_session.time_rate() != int(row.rate):
			_finish("shared case time rate changed")
			return
	if diagnostic_mode != 0 or not _shared_tier.is_empty():
		row["sample_start_unix_seconds"] = _sample_start_unix
		row["sample_end_unix_seconds"] = Time.get_unix_time_from_system()
		if bool(row.get("viewport_timing",false)):
			row["viewport_cpu"] = cpu_timing_summary(_cpu_times,_cpu_invalid,_cpu_duplicates)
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

static func _percentile(sorted: Array[int], fraction: float) -> int:
	if sorted.is_empty():
		return 0
	return sorted[clampi(ceili(float(sorted.size()) * fraction) - 1, 0, sorted.size() - 1)]

func _begin_network_capture() -> void:
	_network_capture = NetworkProfiler.new()
	app.station_session.state.set_profiler(_network_capture)

func _end_network_capture() -> Dictionary:
	if _network_capture == null:
		return {}
	app.station_session.state.set_profiler(null)
	var result := _network_capture.report()
	_network_capture = null
	return result

func _finish(reason: String) -> void:
	if _production_backing != null:
		_production_backing.release()
		_production_backing = null
	if _active_backing != null:
		_active_backing.release()
		_active_backing = null
	if _backing != null:
		_backing.release()
		_backing = null
	if _backing_compare or _representation_compare or _active_backing_compare:
		_representation_release()
	if _network_capture != null:
		_end_network_capture()
	_running = false
	set_process(false)
	_set_viewport_timing(false)
	app.station_session.set_config_paused(true)
	var result := environment.duplicate(true)
	result.merge({"mode": "shared_graphics_compare", "case": "comms_viewport_timing" if diagnostic_mode == 1 else ("comms_etw_trace" if diagnostic_mode == 2 else "shared_instruments"),
		"instrumented": diagnostic_mode == 1 or _shared_tier == "networkprofile", "interrupted": not reason.is_empty(), "error": reason,
		"wall_us": Time.get_ticks_usec() - _start_us, "comparisons": rows.duplicate(true)}, true)
	_release_sat_detail()
	_release_sat_static()
	_release_comms_static()
	var directory := Report.directory().path_join("comms_combined_bake_compare") if comms_combined_compare else Report.directory().path_join("comms_annunciator_bake_compare") if comms_annunciator_compare else Report.directory().path_join("comms_static_bake_compare") if comms_static_compare else Report.directory().path_join("sat_detail_bake_compare") if sat_detail_compare else (Report.directory().path_join("sat_static_bake_compare") if sat_static_compare else (Report.directory().path_join("sat_compact_bake_compare") if sat_compact_compare else (Report.directory().path_join("data_compact_bake_compare" if data_compact_compare else "data_bake_compare") if data_bake_compare else "")))
	var written := Report.write(result,directory)
	var status := "COMPLETE" if reason.is_empty() else "INTERRUPTED: " + reason
	if written.ok:
		status += "\n" + str(written.path)
	else:
		status += "\nEXPORT FAILED: " + str(written.error)
	_show_result(status)

func _show_result(status: String) -> void:
	app.hide()
	app.station_session.set_config_paused(true)
	# The DATA comparison disables viewport GUI input for the capture.
	# Restore input after the final report is written. Keep the fixture's
	# application input disabled, and wait for a fresh Escape after cancel.
	if data_bake_compare or sat_compact_compare or comms_static_compare or _production_screen:
		get_viewport().gui_disable_input = false
	_result_visible = true
	_result_escape_armed = not (Input.is_physical_key_pressed(KEY_ESCAPE) or Input.is_key_pressed(KEY_ESCAPE))
	set_process_input(true)
	set_process(true)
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
