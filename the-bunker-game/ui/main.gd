extends Control
const ExecutionIndicator = preload("res://ui/instrumentation/execution_indicator.gd")
## Composes the session and owns navigation and command dispatch; no model logic.
const Shell = preload("res://ui/mfd_shell.gd")
const AlertRegister = preload("res://ui/alert_register.gd")
const Keys = preload("res://ui/mfd_keys.gd")
const Preferences = preload("res://ui/preferences.gd")
const ConfigurationPage = preload("res://ui/configuration_page.gd")
const ProfilerPage = preload("res://ui/simulation_profiler_page.gd")
const SimulationProfiler = preload("res://simulation/debug/simulation_profiler.gd")
const ProfileBenchmark = preload("res://simulation/debug/profile_benchmark.gd")
const ProfileWorkloads = preload("res://simulation/debug/profile_workloads.gd")
const ProfileReport = preload("res://simulation/debug/profile_report.gd")
const GraphicsIsolation = preload("res://simulation/debug/graphics_isolation.gd")
const Palettes = preload("res://ui/palettes.gd")
const Session = preload("res://simulation/station_session.gd")
const StationState = preload("res://simulation/station_state.gd")
const SaveStore = preload("res://persistence/save_store.gd")
const Overview = preload("res://ui/station_overview.gd")
const ElectricalOverview = preload("res://ui/electrical_overview.gd")
const DiagnosticsPage = preload("res://ui/electrical_diagnostics_page.gd")
const ElectricalControls = preload("res://ui/electrical_control_page.gd")
const Distribution = preload("res://ui/electrical_distribution.gd")
const PowerManagement = preload("res://ui/power_management.gd")
const AuxiliaryPage = preload("res://ui/auxiliary_page.gd")
const CommunicationsPage = preload("res://ui/communications_page.gd")
const CommunicationsOverview = preload("res://ui/communications_overview.gd")
const CommsBakeController = preload("res://ui/instrumentation/comms_bake_controller.gd")
const CommsRetainedBacking = preload("res://ui/instrumentation/comms_retained_backing.gd")
const HFLinkPage = preload("res://ui/hf_link_page.gd")
const SatellitePage = preload("res://ui/satellite_page.gd")
const SatelliteDataPage = preload("res://ui/satellite_data_page.gd")
const NetworkPage = preload("res://ui/network_page.gd")
const RemoteNodePage = preload("res://ui/remote_node_page.gd")
const CataloguePage = preload("res://ui/orbital_catalogue_page.gd")
const DataPage = preload("res://ui/data_page.gd")
const LogisticsPage = preload("res://ui/logistics_page.gd")
const ServiceCenterPage = preload("res://ui/service_center_page.gd")
const WarehousePage = preload("res://ui/warehouse_page.gd")
const ReclamationPage = preload("res://ui/reclamation_page.gd")
const PresentationResources = preload("res://ui/presentation_resources.gd")
# Fixed live capture attribution; ordinary navigation bypasses this map.
const PROFILE_DESTINATIONS := {"electrical": "electrical", "logistics_service": "service", "communications": "comms", "network": "network", "remote_node": "remote_node", "logistics": "logistics", "logistics_warehouse": "warehouse", "logistics_reclamation": "reclamation"}

var preferences = Preferences.new()
var shell: Shell
var station_session: Session
var _alert_register: AlertRegister
var _alert_selection := ""
var _overview: Overview
var _archive_page: DataPage
var _logistics_page: LogisticsPage
# Narrow presentation-only cache, scoped by station identity (including test sessions).
var _warehouse_pose_station: WeakRef
var _warehouse_last_poses: Dictionary = {}
var _warehouse_route_memory: Dictionary = {}
var _data_position: Dictionary = {}
var _data_view_id := ""
var _data_archive_view_id := ""
var _data_software_position: Dictionary = {}
var _balance_header: Control
var _balance_snapshot: Dictionary = {}
var _balance_axes: Array = []
var _balance_states: Array = []
var _balance_signature: Array = []
var _electrical_overview: ElectricalOverview
var _maintenance_mode := false
var _maintenance_instrument: Control
var _diagnostics_page: DiagnosticsPage
var _electrical_controls: ElectricalControls
var _distribution: Distribution
var _power_management: PowerManagement
var _auxiliary_page: AuxiliaryPage
var _aux_commands: Dictionary = {}
var _power_commands: Dictionary = {}
var _communications: CommunicationsPage
var _hf_link: HFLinkPage
var _satellite: SatellitePage
var _satellite_data: SatelliteDataPage
var _network: NetworkPage
var _remote_node: RemoteNodePage
var _remote_map: NetworkPage.NetworkMap
var _remote_map_focused := false
var _remote_target := ""
var _remote_positions: Dictionary = {}
var _catalogue: CataloguePage
var _catalogue_selection := ""
var _catalogue_terminal := "SAT-01"
var _network_kind := "node"
var _network_selection := "MERIDIAN"
var _network_pan := NetworkPage.NetworkMap.DEFAULT_PAN
var _network_commands: Dictionary = {}
var _satellite_data_commands: Dictionary = {}
var _satellite_commands: Dictionary = {}
var _satellite_show_leo := true
var _hf_commands: Dictionary = {}
var _communications_selection := ""
var _communications_commands: Dictionary = {}
var _distribution_target := ""
var _overview_selection := ""
var _balance_hot := false
var _balance_pressed := false
var _diagnostic_position: Dictionary = {}
var _aux_inspection := ""
var _policy_inspection := ""
var _feeder_selections: Dictionary = {}
var _distribution_commands: Dictionary = {}
var _control_section := "geo"
var _control_selection := ""
var _control_commands: Dictionary = {}
# Instrument ownership, not visit history. Feeder detail shares the
# distribution page script but has the selector as its immediate parent.
const PARENTS := {"logistics": "home", "logistics_warehouse": "logistics", "logistics_reclamation": "logistics", "logistics_service": "logistics", "logistics_diagnostics": "logistics_service", "logistics_schedule": "logistics_service", "data": "home", "data_record": "data", "data_software": "data", "alerts": "home", "settings": "home", "technical": "home", "tactical": "home", "electrical": "home",
	"communications": "home", "equipment": "communications", "diagnostics": "electrical", "auxiliary": "electrical",
	"power_management": "electrical", "electrical_control": "electrical",
	"distribution": "electrical", "hf_link": "communications", "vhf_link": "communications",
	"satellite": "communications", "satellite_data": "satellite", "network": "communications", "remote_node": "network", "catalogue": "communications"}
var page := "home"
var _notice := ""
var _resolution_notice := ""
var _resolution_generation := 0
# Seven fixed subsystem shortcuts; the side rail is global navigation, never page commands.
const SUBSYSTEM_PAGES := ["home", "electrical", "communications", "technical", "logistics", "data", "tactical"]
const SUBSYSTEM_CAPTIONS := ["MAIN", "ELECTRICAL", "COMMS", "TECHNICAL", "LOGISTICS", "DATA", "TACTICAL"]
var _side_actions: Array[String] = []
var _side_captions: Array[String] = ["", "", "", "", "", "", "", "", "", ""]
var _rendered_page := ""
var _workspaces: Dictionary = {}
var _resume_context: Dictionary = {}
var _quit_confirmation := false
var _debug_view_open := false
var _debug_workspace := {"category": "", "facility": "service", "scenario": "test_logistics_mixed"}
var _profiler_open := false
var _profiler_page: ProfilerPage
var _profile_benchmark := ProfileBenchmark.new()
var _profile_capture: SimulationProfiler
var _profile_case := "nominal"
var _profile_seconds := 600
var _profile_instrumented := true
var _profile_result: Dictionary = {}
var _profile_metadata: Dictionary = {}
var _profile_feedback := ""
var _profile_directory := ""
var _profile_start_us := 0
var _profile_start_second := 0
var _profile_frame_us := 0
# Developer-only presentation state, independent of preferences and station saves.
var _graphics_uncapped := false
# Application presentation policy, retained across navigation/session changes.
var _baked_rendering_requested := false
var _data_baking_pilot := false
var _data_compact_pilot := false
var _sat_baking_pilot := false
var _comms_baking_pilot := false
var _comms_bake: CommsBakeController
var _retained_backing: CommsRetainedBacking
var _retained_backing_requested := false
var _baked_switch_generation := 0
var _baked_rendering_notice := ""
var _graphics_isolation: GraphicsIsolation
var _graphics_isolation_baseline: Dictionary = {}
var _graphics_isolation_environment: Dictionary = {}
var _graphics_isolation_original: Dictionary = {}
var _graphics_isolation_start_us := 0
var _logistics_bench_start_observation: Dictionary = {}
var _presentation_resources := PresentationResources.new()
var _logistics_activity_preview := false
var _save_store := SaveStore.new()
var _session_view_open := false
var _save_slot := 1
var _session_confirmation := ""
var _session_slots: Array[Dictionary] = []
var _session_feedback := ""
var _session_failed := false

var _footer_clock_state_id := 0
var _footer_clock_second := -1
var _execution_timer: Timer
var _execution_state_id := 0
var _execution_elapsed := 0.0
var _previous_max_fps := 0
var _vsync_notice := ""

# The application owns the startup policy. Keep headless controls native;
# the explicit procedural override wins even if a legacy baked flag is present.
static func default_baked_rendering(args: PackedStringArray, graphical: bool) -> bool:
	return graphical and not args.has("--shell-procedural")

# DATA shares the graphical startup policy; unsupported/stale/missing
# profiles fall back independently. Explicit DATA override is session-only.
static func default_data_baking(args: PackedStringArray, graphical: bool) -> bool:
	return graphical and not args.has("--data-procedural")

static func default_sat_baking(args: PackedStringArray, graphical: bool) -> bool:
	return graphical and not args.has("--sat-procedural")

static func default_comms_baking(args: PackedStringArray, graphical: bool) -> bool:
	return graphical and not args.has("--comms-procedural")

func _ready() -> void:
	set_process(false)
	_previous_max_fps = Engine.max_fps
	# Explicit opt-in developer entry works in release exports too. A nested
	# fixture app must not recursively redirect into the diagnostic scene.
	if get_parent() == get_tree().root and OS.get_cmdline_user_args().has("--shell-bake-acceptance"):
		get_tree().change_scene_to_file.call_deferred("res://tests/shell_bake_acceptance.tscn")
		return
	if get_parent() == get_tree().root and OS.get_cmdline_user_args().has("--data-bake-acceptance"):
		get_tree().change_scene_to_file.call_deferred("res://tests/data_bake_acceptance.tscn")
		return
	if get_parent() == get_tree().root and OS.get_cmdline_user_args().has("--sat-bake-acceptance"):
		get_tree().change_scene_to_file.call_deferred("res://tests/sat_bake_acceptance.tscn")
		return
	if get_parent() == get_tree().root and OS.get_cmdline_user_args().has("--comms-bake-acceptance"):
		get_tree().change_scene_to_file.call_deferred("res://tests/comms_bake_acceptance.tscn")
		return
	var error: Error = preferences.load_settings()
	if error != OK and error != ERR_FILE_NOT_FOUND:
		_notice = "PREFERENCES UNREADABLE — DEFAULTS LOADED"
	if station_session == null:
		# The authored layout is the development-game default; injected test
		# sessions and an explicit legacy command-line switch retain the old fixture.
		var manifest := {}
		if not OS.get_cmdline_user_args().has("--legacy-network"):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://simulation/communications/authored_network.json"))
			if not parsed is Dictionary or parsed.get("schema_version") != 2:
				push_error("Authored network resource missing or invalid")
				get_tree().quit(1)
				return
			manifest = parsed
		station_session = Session.new(null, true, manifest)
	add_child(station_session)
	station_session.readings_changed.connect(_refresh_overview)
	_baked_rendering_requested = default_baked_rendering(OS.get_cmdline_user_args(), DisplayServer.get_name() != "headless")
	var data_graphical := DisplayServer.get_name() != "headless" and not Engine.is_embedded_in_editor() and RenderingServer.get_current_rendering_method() == "gl_compatibility"
	_data_baking_pilot = default_data_baking(OS.get_cmdline_user_args(), data_graphical)
	_data_compact_pilot = _data_baking_pilot
	_sat_baking_pilot = default_sat_baking(OS.get_cmdline_user_args(),data_graphical)
	_comms_baking_pilot = default_comms_baking(OS.get_cmdline_user_args(),data_graphical)
	shell = Shell.new()
	add_child(shell)
	# The shell retains its original standalone/legacy opt-in path so the
	# fingerprinted artwork sources and validated atlases stay unchanged.
	# Application startup is authoritative, before deferred profile selection.
	if shell._baked_pilot != _baked_rendering_requested:
		shell.set_baked_pilot_enabled(_baked_rendering_requested)
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shell.slot_pressed.connect(_dispatch)
	shell.time_rate_requested.connect(_select_time_rate)
	shell.alert_bar.open_requested.connect(_open_alerts_from_bar)
	shell.maintenance_mode_requested.connect(func() -> void: _set_maintenance_mode(not _maintenance_mode))
	if not Engine.is_embedded_in_editor() and DisplayServer.get_name() != "headless":
		get_window().min_size = Vector2i(640, 375)
	_execution_timer = Timer.new()
	_execution_timer.wait_time = ExecutionIndicator.STEP_SECONDS
	_execution_timer.ignore_time_scale = true
	_execution_timer.one_shot = true
	add_child(_execution_timer)
	_execution_timer.timeout.connect(_sample_execution)
	station_session.config_pause_changed.connect(_sync_execution_timer)
	visibility_changed.connect(_sync_execution_timer)
	_apply_rendering_preferences()
	if OS.get_cmdline_user_args().has("--retained-backing"):
		_set_debug_retained_backing(true)
	_render()
	_sync_execution_timer()
	_apply_resolution()

# Sample a single existing scalar clock, not the station's reading graph.
# A session swap, pause or hidden shell discards the sample baseline, never
# the visible phase. Each timer tick advances at most one bit at 1x or 5x.
func _sync_execution_timer(_paused: bool = false) -> void:
	if not is_instance_valid(_execution_timer):
		return
	_execution_state_id = station_session.state.get_instance_id()
	_execution_elapsed = station_session.state.execution_elapsed()
	if station_session.is_config_paused() or not is_visible_in_tree():
		_execution_timer.stop()
	elif _execution_timer.is_stopped():
		_execution_timer.start()

func _sample_execution() -> void:
	if station_session.is_config_paused() or not is_visible_in_tree():
		_sync_execution_timer()
		return
	var state_id: int = station_session.state.get_instance_id()
	var elapsed: float = station_session.state.execution_elapsed()
	if state_id == _execution_state_id and elapsed > _execution_elapsed:
		var indicator = shell.execution_indicator
		indicator.set_phase(indicator.phase + 1)
	_execution_state_id = state_id
	_execution_elapsed = elapsed
	# Restart from this observation, never replay missed ticks after a stall.
	if _execution_timer.is_stopped():
		_execution_timer.start()

func _exit_tree() -> void:
	if is_instance_valid(_retained_backing):
		_retained_backing.unbind_view()
	if _graphics_isolation != null and _graphics_isolation.logistics_timing and is_instance_valid(station_session):
		station_session.state.set_profiler(null)
	if _profile_capture != null and is_instance_valid(station_session):
		station_session.state.set_profiler(null)
		_profile_capture = null
	if _profile_benchmark.running:
		_profile_benchmark.cancel()
	# Engine.max_fps is process-global; release our setting if the controller is removed.
	Engine.max_fps = _previous_max_fps

func _input(event: InputEvent) -> void:
	if _graphics_isolation != null:
		# Do not let pointer, keyboard or touch commands mutate the fixture.
		get_viewport().set_input_as_handled()
		if event is InputEventKey and event.pressed and not event.echo:
			var code: Key = event.keycode if event.keycode != KEY_NONE else event.physical_keycode
			if code == KEY_ESCAPE or Keys.slot_for(code, preferences.keyboard_compatibility) == 9:
				_finish_graphics_isolation("CANCELLED")
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
			_finish_graphics_isolation("CANCELLED")
		return
	# Right-click is an alternate input for the fixed F10 / BACK function.
	# Consume both edges before GUI controls receive them; dispatch only on press.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		get_viewport().set_input_as_handled()
		if event.pressed and is_instance_valid(shell):
			var back := shell.buttons[9]
			if not back.disabled and back.command == "BACK":
				_dispatch(9)
		return
	if not event is InputEventKey:
		return
	if event.ctrl_pressed or event.alt_pressed or event.meta_pressed or event.shift_pressed:
		return
	var key: Key = event.keycode if event.keycode != KEY_NONE else event.physical_keycode
	if key == KEY_P:
		var focus := get_viewport().gui_get_focus_owner()
		if focus is LineEdit or focus is TextEdit:
			return
		get_viewport().set_input_as_handled()
		if event.pressed and not event.echo:
			_set_debug_baked_rendering(not _baked_rendering_requested)
		return
	if key == KEY_B:
		var focus := get_viewport().gui_get_focus_owner()
		if focus is LineEdit or focus is TextEdit:
			return
		get_viewport().set_input_as_handled()
		if event.pressed and not event.echo:
			_set_debug_retained_backing(not _retained_backing_requested)
		return
	var slot := Keys.slot_for(key, preferences.keyboard_compatibility)
	if slot < 0:
		return
	get_viewport().set_input_as_handled()
	if event.pressed and not event.echo:
		_dispatch(slot)

# Single application-level selector for migrated instruments. New baked
# renderers should receive this policy here and at construction, not own
# competing hotkeys or preferences. DATA banks use the same requested switch.
# Independent session-only backing switch. P remains the offline bank switch.
func _set_debug_retained_backing(enabled: bool) -> void:
	if not is_instance_valid(shell) or _graphics_isolation != null or _profile_benchmark.running or _profile_capture != null:
		return
	if enabled == _retained_backing_requested:
		return
	_retained_backing_requested = enabled
	if enabled and not is_instance_valid(_retained_backing):
		_retained_backing = CommsRetainedBacking.new()
		add_child(_retained_backing)
		_retained_backing.configure(self)
	if is_instance_valid(_retained_backing):
		_retained_backing.set_requested(enabled)
		if enabled and page == "communications" and _communications is CommunicationsOverview:
			_retained_backing.bind_view(_communications,shell,_comms_bake)
		elif enabled and page == "electrical" and is_instance_valid(_electrical_overview):
			_retained_backing.bind_view(_electrical_overview,shell,null,"electrical")
		elif not enabled:
			_retained_backing.unbind_view()
	print("DEBUG RETAINED BACKING: ",retained_backing_status())

func retained_backing_status() -> Dictionary:
	return _retained_backing.status() if is_instance_valid(_retained_backing) else {"requested":false,"attached":false,"replaying":false}

func _set_debug_baked_rendering(enabled: bool) -> void:
	if not is_instance_valid(shell) or _graphics_isolation != null or _profile_benchmark.running or _profile_capture != null:
		return
	if enabled == _baked_rendering_requested:
		return
	if is_instance_valid(_retained_backing):
		_retained_backing._structure_changing("offline bake switch")
	_baked_rendering_requested = enabled
	shell.set_baked_pilot_enabled(enabled)
	if is_instance_valid(_archive_page):
		_archive_page.set_cartridge_baking(enabled and _data_baking_pilot)
		_archive_page.set_compact_baking(enabled and _data_compact_pilot)
	if is_instance_valid(_satellite):
		_satellite.set_sat_baking(enabled and _sat_baking_pilot,_presentation_resources)
	if is_instance_valid(_comms_bake):
		_comms_bake.set_requested(enabled and _comms_baking_pilot)
	_baked_switch_generation += 1
	_update_baked_debug_menu()
	_report_baked_switch(_baked_switch_generation)

func _baked_rendering_status() -> Dictionary:
	var counts := {}
	# A duplicate retains the typed Button array's element restriction.
	var controls: Array[Control] = []
	for button in shell.buttons:
		controls.append(button)
	controls.append(shell.alert_bar)
	controls.append(shell.maintenance_toggle)
	for control in controls:
		var skin: String = control.baked_skin_status() if control.has_method("baked_skin_status") else "procedural"
		counts[skin] = int(counts.get(skin,0)) + 1
	return {"requested":_baked_rendering_requested,"baked":int(counts.get("baked",0)),"total":controls.size(),"counts":counts}

func _update_baked_debug_menu() -> void:
	if not is_instance_valid(shell) or page != "settings" or not _debug_view_open or _profiler_open:
		return
	var status := _baked_rendering_status()
	for child in shell.content.get_children():
		if child is ConfigurationPage:
			child.update_baked_rendering(status)

func _report_baked_switch(generation: int) -> void:
	# Deferred shell resource selection and coalesced CanvasItem redraws
	# settle before reporting effective coverage in the existing footer strip.
	for i in range(3):
		await get_tree().process_frame
	if generation != _baked_switch_generation or not is_inside_tree():
		return
	var status := _baked_rendering_status()
	_update_baked_debug_menu()
	print("DEBUG RENDERER: %s | %d/%d baked | %s" % ["BAKED" if status.requested else "PROCEDURAL",status.baked,status.total,str(status.counts)])
	if _data_baking_pilot and is_instance_valid(_archive_page):
		print("DEBUG DATA CARTRIDGES: ", _archive_page.cartridge_bake_status())
	if _data_compact_pilot and is_instance_valid(_archive_page):
		print("DEBUG DATA COMPACT: ", _archive_page.compact_bake_status())
	if is_instance_valid(_satellite):
		print("DEBUG SAT CTRL: ",_satellite.sat_bake_status())
	if is_instance_valid(_comms_bake):
		print("DEBUG COMMS MAIN: ",_comms_bake.coverage())
	_baked_rendering_notice = "BAKED %d/%d" % [status.baked,status.total] if status.requested else "PROCEDURAL"
	if status.requested and is_instance_valid(_comms_bake):
		var comms: Dictionary = _comms_bake.coverage()
		_baked_rendering_notice = "BAKED S%d/%d C%d/%d" % [status.baked,status.total,comms.baked,comms.total]
	if status.requested and is_instance_valid(_satellite):
		var sat: Dictionary = _satellite.sat_bake_status()
		_baked_rendering_notice = "BAKED S%d/%d T%d/%d" % [status.baked,status.total,sat.baked,sat.total]
	if status.requested and is_instance_valid(_archive_page):
		var cartridges: Dictionary = _archive_page.cartridge_bake_status()
		var compact: Dictionary = _archive_page.compact_bake_status()
		var data_total := int(cartridges.total) + int(compact.total)
		if data_total > 0:
			_baked_rendering_notice = "BAKED S%d/%d D%d/%d" % [status.baked,status.total,int(cartridges.baked)+int(compact.baked),data_total]
	_update_status()
	await get_tree().create_timer(3.0, true, false, true).timeout
	if generation != _baked_switch_generation or not is_inside_tree():
		return
	_baked_rendering_notice = ""
	_update_status()

func _subsystem_for(instrument: String) -> String:
	if instrument == "settings":
		return "settings"
	while PARENTS.has(instrument) and PARENTS[instrument] != "home":
		instrument = PARENTS[instrument]
	return instrument if instrument == "alerts" or (instrument in SUBSYSTEM_PAGES and not instrument.is_empty()) else "home"

func _configure_side_slots(captions: Array[String]) -> void:
	_side_captions = captions.duplicate()
	var displayed := _side_captions.duplicate()
	for slot in range(7):
		displayed[slot] = SUBSYSTEM_CAPTIONS[slot]
	displayed[7] = "CONFIG"
	displayed[8] = "NETWORK"
	displayed[9] = "BACK"
	_sync_softkey_bindings()
	var active_slot := 7 if page == "settings" else SUBSYSTEM_PAGES.find(_subsystem_for(page))
	shell.configure_slots(displayed, preferences.keyboard_compatibility, active_slot)
	# Keep the root key visibly identified as BACK but inert when no parent exists.
	shell.buttons[9].disabled = PARENTS.get(page, "").is_empty()
	_update_data_indicator()

# Bottom slots always navigate to their subsystem. Side slots always retain
# the same global command identity, regardless of instrument-local legacy hints.
func _sync_softkey_bindings() -> void:
	for slot in range(10):
		var binding: Array = []
		if slot < 7:
			var destination: String = SUBSYSTEM_PAGES[slot]
			if not destination.is_empty():
				binding = ["subsystem", destination]
		else:
			match slot:
				7: binding = ["navigation", "config"]
				8: binding = ["navigation", "network"]
				9: binding = ["navigation", "back", page]
		shell.buttons[slot].set_command_binding(binding)

# Local controls may share command descriptors with the right rail. Only
# side entries are retained by the shell controller.
func _side_commands(commands: Dictionary) -> Dictionary:
	var result := {}
	for slot in commands:
		if slot >= 7 and slot < 10:
			result[slot] = commands[slot]
	return result

func _command_context(slot: int, action: String) -> Variant:
	match action:
		"data_back":
			return _archive_page.position()
		"data_cancel":
			return _archive_page._software.confirmation_context()
		"control":
			return [_control_commands[slot], _electrical_controls.selected_id]
		"distribution_command":
			var command: Dictionary = _distribution_commands[slot]
			if command.action in ["assign", "destination"]:
				return [command, _distribution.selected_id]
			return command
		"power_command":
			return _power_commands[slot]
		"aux_command":
			return _aux_commands[slot]
		"communications_command":
			var command: Dictionary = _communications_commands[slot]
			if _communications is CommunicationsOverview:
				return [command, _communications.selected_id, (_communications as CommunicationsOverview).command_context()]
			return [command, _communications.selected_id]
		"hf_command":
			return [_hf_commands[slot], _hf_link.command_context()]
		"satellite_command":
			return [_satellite_commands[slot], _satellite.terminal_id]
		"satellite_data_command":
			return [_satellite_data_commands[slot], _satellite_data.terminal_id]
		"network_command":
			return [_network_commands[slot], _network.selection_kind, _network.selected_id]
	return null

func _remember_workspace() -> void:
	if _rendered_page.is_empty():
		return
	var position: Dictionary = {"page": _rendered_page}
	if is_instance_valid(_electrical_controls):
		position["section"] = _electrical_controls.section
		position["selection"] = _electrical_controls.selected_id
	if is_instance_valid(_distribution):
		position["feeder"] = _distribution.feeder_id
		position["selection"] = _distribution.selected_id
	if is_instance_valid(_auxiliary_page):
		position["local_view"] = _auxiliary_page._local_view
		position["local_id"] = _auxiliary_page._local_id
	if is_instance_valid(_power_management):
		position["source"] = _power_management.selected_source
		position["field"] = _power_management.selected_field
	if is_instance_valid(_communications):
		position["selection"] = _communications.selected_id
		if _communications is CommunicationsOverview:
			position["deselected"] = (_communications as CommunicationsOverview)._explicitly_deselected
	if is_instance_valid(_hf_link):
		position["selection"] = _hf_link.radio_id
	if is_instance_valid(_satellite):
		position["selection"] = _satellite.terminal_id
		_satellite_show_leo = _satellite.show_leo
	if is_instance_valid(_satellite_data):
		position["selection"] = _satellite_data.terminal_id
	if is_instance_valid(_catalogue):
		_catalogue_selection = _catalogue.selected_id
		position["selection"] = _catalogue_selection
		position["terminal"] = _catalogue.terminal_id
	if is_instance_valid(_network):
		position["kind"] = _network.selection_kind
		position["selection"] = _network.selected_id
		position["pan"] = _network._map.pan
	if is_instance_valid(_remote_node):
		_remote_positions[_remote_node.target] = _remote_node.position()
		position["target"] = _remote_node.target
	if is_instance_valid(_archive_page):
		if _archive_page.workspace == "SOFTWARE":
			_data_software_position = _archive_page.position()
		else:
			_data_position = _archive_page.position()
			_data_archive_view_id = _archive_page.viewer_id
		position["archive"] = _data_position.duplicate(true)
		position["record"] = _data_archive_view_id
		position["software"] = _data_software_position
	_workspaces[_subsystem_for(_rendered_page)] = position

func _switch_subsystem(destination: String) -> void:
	if _profile_benchmark.running:
		return
	if destination.is_empty() or (destination not in SUBSYSTEM_PAGES and destination != "settings"):
		return
	var current := _subsystem_for(page)
	if current == destination and page == destination:
		if destination == "data" and is_instance_valid(_archive_page):
			_archive_page.close_binder()
		return
	var position: Dictionary = {} if current == destination else _workspaces.get(destination, {})
	var instrument: String = position.get("page", destination)
	if _subsystem_for(instrument) != destination or (instrument != destination and not PARENTS.has(instrument)):
		instrument = destination
		position = {}
	match instrument:
		"data", "data_record", "data_software":
			_data_position = position.get("archive", _data_position)
			_data_software_position = position.get("software", _data_software_position)
			_data_view_id = position.get("record", "")
			if instrument == "data_record" and not station_session.state.archive.contains(_data_view_id):
				instrument = "data"
		"electrical_control":
			_control_section = position.get("section", "geo")
			_control_selection = position.get("selection", "")
			if _control_section not in ElectricalControls.TITLES:
				instrument = destination
		"distribution":
			_distribution_target = position.get("feeder", "")
			if not _distribution_target.is_empty() and not station_session.state.electrical.readings().feeders.any(func(unit: Dictionary) -> bool: return unit.id == _distribution_target):
				_distribution_target = ""
			_feeder_selections[_distribution_target] = position.get("selection", "")
		"communications", "equipment", "satellite", "satellite_data", "hf_link", "vhf_link":
			_communications_selection = position.get("selection", _communications_selection)
			if instrument in ["satellite", "satellite_data"] and _communications_selection not in ["SAT-01", "SAT-02"]:
				instrument = destination
				_communications_selection = ""
			if instrument == "vhf_link" and station_session.state.vhf_link == null:
				instrument = destination
		"catalogue":
			_catalogue_selection = position.get("selection", _catalogue_selection)
			_catalogue_terminal = position.get("terminal", _catalogue_terminal)
		"remote_node":
			_remote_target = position.get("target", "")
			if not station_session.state.network.known_remote_node(_remote_target):
				instrument = "network"
		"network":
			_network_kind = position.get("kind", "node")
			_network_selection = position.get("selection", "MERIDIAN")
			_network_pan = position.get("pan", NetworkPage.NetworkMap.DEFAULT_PAN)
	_resume_context = position if instrument == position.get("page", "") else {}
	page = instrument
	_render()
	if current == destination and destination == "data" and is_instance_valid(_archive_page):
		_archive_page.close_binder()
	_remember_workspace()

func _dispatch(slot: int) -> void:
	if _graphics_isolation != null:
		if slot == 9:
			_finish_graphics_isolation("CANCELLED")
		return
	if slot < 0 or slot >= 10:
		return
	if slot < 7:
		var destination: String = SUBSYSTEM_PAGES[slot]
		if not destination.is_empty():
			_switch_subsystem(destination)
			shell.flash(slot)
		return
	match slot:
		7:
			_switch_subsystem("settings")
		8:
			_open_network_map()
		9:
			_dispatch_back()
	shell.flash(slot)

func _open_network_map() -> void:
	if _profile_benchmark.running or page == "network":
		return
	# This is an explicit NETWORK destination, not a return-to-COMMS action.
	# Rendering remembers the prior workspace, then records NETWORK as the
	# current COMMS workspace without introducing a navigation history stack.
	page = "network"
	_render()
	_remember_workspace()

func _dispatch_back() -> void:
	if _cancel_active_drag() or _cancel_back_preview():
		return
	if _maintenance_mode and _maintenance_available():
		if bool(_maintenance_instrument.call("close_maintenance_popup")):
			return
		if page in SUBSYSTEM_PAGES or page == "settings":
			_set_maintenance_mode(false)
			return
	_navigate_parent()

func _cancel_back_preview() -> bool:
	# NETWORK construction and target-choice previews have their own
	# validated CANCEL command; keep them on the map for the first BACK.
	if page == "network" and _cancel_network_preview():
		return true
	# Configuration overlays own their own in-place cancellation.
	if page == "settings":
		if _profiler_open:
			_profiler_action("back", null)
			return true
		if _quit_confirmation:
			_cancel_quit()
			return true
		if _session_view_open:
			_cancel_session()
			return true
		if _debug_view_open:
			_close_debug_view()
			return true
	if page == "data_software" and is_instance_valid(_archive_page) and _archive_page._software.confirming():
		_archive_page._software.cancel_confirmation()
		return true
	if page == "distribution" and is_instance_valid(_distribution) and _distribution.assigning:
		_distribution.set_assigning(false)
		return true
	if page == "auxiliary" and is_instance_valid(_auxiliary_page) and not _auxiliary_page._pending_route.is_empty():
		_auxiliary_page._cancel_preview()
		return true
	if page in ["hf_link", "vhf_link"] and is_instance_valid(_hf_link) and _hf_link.cancel_preview():
		return true
	if page == "satellite" and is_instance_valid(_satellite) and _satellite.cancel_preview():
		return true
	if page == "satellite_data" and is_instance_valid(_satellite_data) and _satellite_data.cancel_preview():
		return true
	if page == "communications" and is_instance_valid(_communications) and _communications is CommunicationsOverview:
		var overview := _communications as CommunicationsOverview
		if not overview._assignment.is_empty():
			overview._cancel_assignment()
			return true
		if not overview._choice_source.is_empty():
			overview._cancel_choice()
			return true
	return false

func _save_and_render() -> void:
	var error: Error = preferences.save_settings()
	_notice = "PREFERENCES SAVED" if error == OK else "SAVE FAILED — SESSION ONLY (%s)" % error_string(error)
	_render()

func _render() -> void:
	var capture := _profile_capture
	if capture == null:
		_render_page()
		return
	var destination: String = PROFILE_DESTINATIONS.get(page, "")
	if destination.is_empty():
		capture.cancel_navigation_window()
		_render_page()
		return
	capture.record_navigation(destination, _effective_geometry_mode(destination))
	capture.begin_scope("ui.navigation." + destination)
	_render_page()
	capture.end_scope()

func _render_page() -> void:
	if is_instance_valid(_retained_backing):
		_retained_backing.unbind_view()
	# A compatible destination registers its instrument during construction.
	# Unsupported destinations exit effective mode; restoration is deferred.
	var retain_maintenance := _maintenance_mode
	if _maintenance_available():
		_maintenance_instrument.call("set_maintenance_mode", false)
	_maintenance_instrument = null
	_maintenance_mode = false
	shell.set_maintenance_state(false, false)
	if page == "settings" and _profile_capture != null:
		_finish_live_profile()
	if page != "settings":
		if _profile_benchmark.running:
			_profile_benchmark.cancel()
			_finish_benchmark_profile()
		_profiler_open = false
	_profiler_page = null
	station_session.set_config_paused(page == "settings")
	if page != "settings":
		_quit_confirmation = false
		_debug_view_open = false
		_debug_workspace["category"] = ""
		_clear_session_view()
	shell.invalidate_pointer_presses()
	_cancel_navigation_previews()
	_remember_workspace()
	var resume: Dictionary = _resume_context
	_resume_context = {}
	_rendered_page = page
	# Reading positions belong to their instruments, not a return stack.
	if is_instance_valid(_alert_register):
		_alert_selection = _alert_register.selected_key()
	if is_instance_valid(_diagnostics_page):
		_diagnostic_position = _diagnostics_page.position()
	if is_instance_valid(_electrical_overview):
		_overview_selection = _electrical_overview.selected_id
	if is_instance_valid(_distribution) and not _distribution.feeder_id.is_empty():
		_feeder_selections[_distribution.feeder_id] = _distribution.selected_id
	var navigation_capture: SimulationProfiler = _profile_capture if _profile_capture != null and PROFILE_DESTINATIONS.has(page) else null
	if navigation_capture != null:
		navigation_capture.begin_scope("ui.navigation.palette")
	shell.apply_palette(preferences.palette)
	if navigation_capture != null:
		navigation_capture.end_scope()
	shell.alert_bar.refresh(station_session.state.operator_alert_readings())
	_alert_register = null
	_archive_page = null
	_logistics_page = null
	_overview = null
	_balance_header = null
	_balance_hot = false
	_balance_pressed = false
	_balance_snapshot = {}
	_balance_axes.clear()
	_balance_states.clear()
	_balance_signature.clear()
	_electrical_overview = null
	_diagnostics_page = null
	_electrical_controls = null
	_distribution = null
	_power_management = null
	_auxiliary_page = null
	_aux_commands.clear()
	_power_commands.clear()
	if is_instance_valid(_comms_bake):
		_comms_bake.set_requested(false)
	_comms_bake = null
	_communications = null
	_hf_link = null
	_satellite = null
	_satellite_data = null
	_network = null
	_remote_node = null
	_remote_map = null
	_remote_map_focused = false
	_catalogue = null
	_network_commands.clear()
	_satellite_data_commands.clear()
	_satellite_commands.clear()
	_hf_commands.clear()
	_communications_commands.clear()
	_distribution_commands.clear()
	_control_commands.clear()
	for child in shell.content.get_children():
		shell.content.remove_child(child)
		child.queue_free()
	var electrical_detail: bool = page in ["diagnostics", "auxiliary", "power_management", "distribution", "electrical_control"]
	shell.content.add_theme_constant_override("separation", 4 if electrical_detail else 12)
	if electrical_detail:
		_build_balance_header()
	var captions: Array[String] = ["", "", "", "", "", "", "", "", "", ""]
	_side_actions = ["", "", "", "", "", "", "", "", "", ""]
	if page == ServiceCenterPage.SERVICE or page in ServiceCenterPage.SUBPAGES:
		if navigation_capture != null:
			navigation_capture.begin_scope("ui.service.initialize")
		var service := ServiceCenterPage.new(preferences.palette, page)
		_logistics_page = service
		service.presentation_profiler = _active_presentation_profiler
		service.shared_resources = _presentation_resources
		service.size_flags_vertical = Control.SIZE_EXPAND_FILL
		shell.content.add_child(service)
		if navigation_capture != null:
			navigation_capture.end_scope()
		service.instrument_requested.connect(_open_service_instrument.bind(service))
		service.facility_requested.connect(_open_logistics_facility.bind(service))
		service.recovery_requested.connect(_service_recovery_command.bind(service))
		if navigation_capture != null:
			navigation_capture.begin_scope("ui.service.initial_readings")
		_refresh_service_instrument(service)
		if navigation_capture != null:
			navigation_capture.end_scope()
		if page == ServiceCenterPage.SERVICE:
			_register_maintenance_instrument(service, retain_maintenance)
		_bind(captions, 7, "BACK", PARENTS[page])
	elif page == WarehousePage.SERVICE:
		var warehouse := WarehousePage.new(preferences.palette)
		if _graphics_isolation != null:
			warehouse.isolation_omit = _graphics_isolation.current().omit
		warehouse.presentation_profiler = _active_presentation_profiler
		if _warehouse_pose_station == null or _warehouse_pose_station.get_ref() != station_session.state:
			_warehouse_pose_station = weakref(station_session.state)
			_warehouse_last_poses = {}
			_warehouse_route_memory = {}
		warehouse.last_observed_poses = _warehouse_last_poses
		warehouse.route_memory = _warehouse_route_memory
		warehouse.traversal_preview = station_session.logistics_debug_preset() == "warehouse_loop"
		_logistics_page = warehouse
		warehouse.size_flags_vertical = Control.SIZE_EXPAND_FILL
		shell.content.add_child(warehouse)
		warehouse.equipment_command_requested.connect(_warehouse_command.bind(warehouse))
		warehouse.facility_requested.connect(_open_logistics_facility.bind(warehouse))
		warehouse.maintenance_service_provider = func(target: String) -> Dictionary:
			return station_session.state.equipment_service_reading(target)
		warehouse.maintenance_service_requested.connect(_dispatch_maintenance_service.bind(warehouse))
		warehouse.visibility_changed.connect(_refresh_warehouse)
		_refresh_warehouse()
		_register_maintenance_instrument(warehouse, retain_maintenance)
		_bind(captions, 7, "BACK", PARENTS[page])
	elif page == ReclamationPage.SERVICE:
		var plant := ReclamationPage.new(preferences.palette)
		plant.presentation_profiler = _active_presentation_profiler
		_logistics_page = plant
		plant.size_flags_vertical = Control.SIZE_EXPAND_FILL
		shell.content.add_child(plant)
		plant.equipment_command_requested.connect(_reclamation_command.bind(plant))
		plant.facility_requested.connect(_open_logistics_facility.bind(plant))
		plant.maintenance_service_provider = func(target: String) -> Dictionary:
			return station_session.state.equipment_service_reading(target)
		plant.maintenance_service_requested.connect(_dispatch_maintenance_service.bind(plant))
		plant.visibility_changed.connect(_refresh_reclamation)
		_refresh_reclamation()
		_register_maintenance_instrument(plant, retain_maintenance)
		_bind(captions, 7, "BACK", PARENTS[page])
	elif page == "logistics" or page in LogisticsPage.FACILITIES:
		_logistics_page = LogisticsPage.new(preferences.palette, page, _logistics_activity_preview)
		if page == "logistics":
			_logistics_page.logistics_resources = _presentation_resources
			_logistics_page.draw_profiler_source = Callable(station_session.state, "get").bind("profiler")
		_logistics_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
		shell.content.add_child(_logistics_page)
		_logistics_page.facility_requested.connect(_open_logistics_facility.bind(_logistics_page))
		if page == "logistics":
			_logistics_page.visibility_changed.connect(_refresh_logistics_traffic)
			_refresh_logistics_traffic()
		_bind(captions, 7, "BACK", PARENTS[page])
	elif page in ["data", "data_record", "data_software"]:
		_archive_page = DataPage.new(preferences.palette, _data_position, _data_view_id if page == "data_record" else "", page == "data_software", _data_software_position)
		_archive_page.shared_resources = _presentation_resources
		_archive_page.media_record_allowed = _archive_media_allowed.bind(_archive_page)
		_archive_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
		shell.content.add_child(_archive_page)
		if _data_baking_pilot:
			_archive_page.set_cartridge_baking(_baked_rendering_requested)
		if _data_compact_pilot:
			_archive_page.set_compact_baking(_baked_rendering_requested)
		_archive_page.open_requested.connect(_open_data_record.bind(_archive_page))
		_archive_page.workspace_requested.connect(_switch_data_workspace.bind(_archive_page))
		_archive_page.index_requested.connect(_open_data_index.bind(_archive_page))
		_archive_page.slots_changed.connect(_update_data_slots)
		if page == "data_software":
			_archive_page._software.flash_requested.connect(_flash_data_firmware.bind(_archive_page))
			_archive_page._software.decoder_requested.connect(_command_data_decoder.bind(_archive_page))
			_archive_page._software.upload_requested.connect(_command_data_upload.bind(_archive_page))
		_refresh_archive()
		_update_data_slots()
		_update_status()
		return
	elif page == "alerts":
		_alert_register = AlertRegister.new(preferences.palette, _valid_alert_destination)
		_alert_register.size_flags_vertical = Control.SIZE_EXPAND_FILL
		shell.content.add_child(_alert_register)
		_alert_register.selection_changed.connect(_update_alert_slots)
		_alert_register.inspect_requested.connect(_inspect_alert_destination)
		_alert_register.refresh(station_session.state.operator_alert_readings())
		_alert_register.select_key(_alert_selection)
		_update_alert_slots()
		_update_status()
		return
	elif page == "settings" and _profiler_open:
		_profiler_page = ProfilerPage.new(preferences.palette, _profile_case, _profile_seconds, _profile_instrumented)
		_profiler_page.action_requested.connect(_profiler_action)
		shell.content.add_child(_profiler_page)
		_update_profiler_page()
		_bind(captions, 7, "CANCEL", "close_profiler")
	elif page == "settings":
		var configuration := ConfigurationPage.new(preferences.palette, preferences.resolution_index,
			preferences.keyboard_compatibility, station_session.time_rate(), _quit_confirmation, _session_view_data(),
			preferences.vsync_enabled, preferences.fps_limit, preferences.show_fps,
			_debug_view_open, _logistics_activity_preview, station_session.logistics_debug_preset(), _graphics_uncapped, _baked_rendering_status(), station_session.debug_weather_actions(), _debug_workspace)
		configuration.setting_requested.connect(_configuration_setting)
		configuration.action_requested.connect(_configuration_action)
		shell.content.add_child(configuration)
		if _quit_confirmation:
			_bind(captions, 7, "CANCEL", "cancel_quit")
		elif _session_view_open:
			_bind(captions, 7, "CANCEL", "cancel_session")
		elif _debug_view_open:
			_bind(captions, 7, "CANCEL", "close_debug")
		else:
			_bind(captions, 7, "BACK", "home")
	elif page == "electrical":
		if navigation_capture != null:
			navigation_capture.begin_scope("ui.electrical.initialize")
		_electrical_overview = ElectricalOverview.new(preferences.palette)
		_electrical_overview.presentation_profiler = _active_presentation_profiler
		_electrical_overview.shared_resources = _presentation_resources
		_electrical_overview.size_flags_vertical = Control.SIZE_EXPAND_FILL
		shell.content.add_child(_electrical_overview)
		if navigation_capture != null:
			navigation_capture.end_scope()
		_electrical_overview.command_requested.connect(_dispatch_schematic_command)
		_electrical_overview.maintenance_service_provider = func(target: String) -> Dictionary:
			return station_session.state.equipment_service_reading(target)
		_electrical_overview.maintenance_service_requested.connect(_dispatch_maintenance_service.bind(_electrical_overview))
		_electrical_overview.select_equipment(_overview_selection)
		if navigation_capture != null:
			navigation_capture.begin_scope("ui.electrical.initial_readings")
		_refresh_overview()
		if navigation_capture != null:
			navigation_capture.end_scope()
		_register_maintenance_instrument(_electrical_overview, retain_maintenance)
		if _retained_backing_requested and is_instance_valid(_retained_backing):
			_retained_backing.bind_view(_electrical_overview,shell,null,"electrical")
		_bind(captions, 8, "AUX POWER", "auxiliary")
		_bind(captions, 9, "DIAG", "diagnostics")
		_bind(captions, 7, "BACK", "home")
	elif page == "diagnostics":
		_diagnostics_page = DiagnosticsPage.new(preferences.palette)
		_diagnostics_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
		shell.content.add_child(_diagnostics_page)
		_diagnostics_page.pages_changed.connect(_update_diagnostic_slots)
		_diagnostics_page.inspect_requested.connect(_inspect_diagnostic_target)
		_refresh_overview()
		if not _diagnostic_position.is_empty():
			_diagnostics_page.restore_position(_diagnostic_position)
			_diagnostic_position.clear()
		_update_diagnostic_slots()
		_update_status()
		return
	elif page in ["communications", "equipment"]:
		if page == "communications":
			var comms_overview := CommunicationsOverview.new(preferences.palette, _communications_selection)
			comms_overview.authored_radios = station_session.state.vhf_link != null
			comms_overview.shared_resources = _presentation_resources
			comms_overview.draw_profiler_source = Callable(station_session.state, "get").bind("profiler")
			comms_overview._explicitly_deselected = resume.get("deselected", false)
			comms_overview.command_requested.connect(_dispatch_comms_pointer.bind(comms_overview))
			_communications = comms_overview
		else:
			_communications = CommunicationsPage.new(preferences.palette, _communications_selection)
			_communications.equipment_command_requested.connect(_dispatch_equipment_pointer.bind(_communications))
		_communications.size_flags_vertical = Control.SIZE_EXPAND_FILL
		shell.content.add_child(_communications)
		_communications.selection_changed.connect(_update_communications_slots)
		_refresh_overview()
		if _communications is CommunicationsOverview and _comms_baking_pilot:
			_comms_bake = CommsBakeController.new()
			_communications.add_child(_comms_bake)
			_comms_bake.configure(_communications)
			_comms_bake.set_requested(_baked_rendering_requested)
		if _retained_backing_requested and is_instance_valid(_retained_backing) and _communications is CommunicationsOverview:
			_retained_backing.bind_view(_communications,shell,_comms_bake)
		_update_status()
		return
	elif page == "catalogue":
		_catalogue = CataloguePage.new(preferences.palette, _catalogue_selection, _catalogue_terminal)
		_catalogue.vhf_available = station_session.state.vhf_link != null
		_catalogue.size_flags_vertical = Control.SIZE_EXPAND_FILL
		shell.content.add_child(_catalogue)
		_catalogue.selection_changed.connect(_update_catalogue_slots)
		_catalogue.assignment_requested.connect(_catalogue_assign.bind(_catalogue))
		_catalogue.overview_requested.connect(_catalogue_overview.bind(_catalogue))
		_catalogue.control_requested.connect(_catalogue_control.bind(_catalogue))
		_catalogue.antenna_requested.connect(_navigate_antenna_control.bind(_catalogue))
		_catalogue.data_requested.connect(_catalogue_control.bind(_catalogue, "satellite_data"))
		_refresh_overview()
		_update_status()
		return
	elif page == "network":
		_network = NetworkPage.new(preferences.palette, _network_kind, _network_selection, _network_pan)
		_network.size_flags_vertical = Control.SIZE_EXPAND_FILL
		shell.content.add_child(_network)
		_network.selection_changed.connect(_update_network_slots)
		_network.pan_changed.connect(func(value: float): _network_pan = value)
		_network._map.draw_profiler_source = Callable(station_session.state, "get").bind("profiler")
		_network.preview_provider = station_session.state.preview_network_chain
		_network.readiness_provider = station_session.state.network_chain_rejection
		_network.access_provider = station_session.state.network_construction_access
		_network.upload_provider = station_session.weather_upload_preview
		_network.command_requested.connect(_dispatch_network_pointer.bind(_network))
		_network.open_requested.connect(_open_remote_node.bind(_network))
		# Establish the fixed side rail even when NETWORK is entered directly.
		_update_network_slots()
		_refresh_overview()
		_update_status()
		return
	elif page == "remote_node":
		var workspace := HBoxContainer.new()
		workspace.size_flags_vertical = Control.SIZE_EXPAND_FILL
		workspace.add_theme_constant_override("separation", 6)
		shell.content.add_child(workspace)
		var map_frame := PanelContainer.new()
		map_frame.custom_minimum_size.x = 206
		var map_style := Palettes.style(preferences.palette, "panel", "border")
		map_style.content_margin_left = 4
		map_style.content_margin_right = 4
		map_frame.add_theme_stylebox_override("panel", map_style)
		workspace.add_child(map_frame)
		var context := VBoxContainer.new()
		context.add_theme_constant_override("separation", 3)
		map_frame.add_child(context)
		var map_heading := Label.new()
		map_heading.text = "NETWORK / " + _remote_target
		map_heading.add_theme_font_size_override("font_size", 11)
		map_heading.add_theme_color_override("font_color", Palettes.color(preferences.palette, "accent"))
		map_heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		context.add_child(map_heading)
		_remote_map = NetworkPage.NetworkMap.new()
		_remote_map.palette_id = preferences.palette
		_remote_map.draw_profiler_source = Callable(station_session.state, "get").bind("profiler")
		_remote_map.context_only = true
		_remote_map.pan = _network_pan
		_remote_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_remote_map.clip_contents = true
		_remote_map.mouse_filter = Control.MOUSE_FILTER_IGNORE
		context.add_child(_remote_map)
		_remote_map.resized.connect(_focus_remote_map)
		var map_back := Button.new()
		map_back.text = "RETURN TO NETWORK"
		map_back.focus_mode = Control.FOCUS_NONE
		map_back.add_theme_font_size_override("font_size", 11)
		map_back.pressed.connect(_open_network_map)
		context.add_child(map_back)
		_remote_node = RemoteNodePage.new(preferences.palette, _remote_target, _remote_positions.get(_remote_target, {}))
		_remote_node.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_remote_node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		workspace.add_child(_remote_node)
		_remote_node.command_requested.connect(_remote_pointer_command.bind(_remote_node))
		_remote_node.view_local_requested.connect(_remote_view_local.bind(_remote_node))
		_remote_node.selection_changed.connect(_update_remote_slots)
		_remote_node.log_changed.connect(_refresh_remote_node)
		_refresh_remote_node()
		_refresh_remote_map()
		_update_status()
		return
	elif page in ["hf_link","vhf_link"]:
		var terminal := "VHF-01" if page == "vhf_link" else "HF-01"
		if station_session.state.terrestrial_radio(terminal) == null:
			page = "communications"
			_render()
			return
		_hf_link = HFLinkPage.new(preferences.palette,terminal)
		_hf_link.vhf_available = station_session.state.vhf_link != null
		_hf_link.size_flags_vertical = Control.SIZE_EXPAND_FILL
		shell.content.add_child(_hf_link)
		_hf_link.command_requested.connect(_hf_pointer_command.bind(_hf_link))
		_hf_link.overview_requested.connect(_hf_overview_requested.bind(_hf_link))
		_hf_link.antenna_requested.connect(_navigate_antenna_control.bind(_hf_link))
		_hf_link.slots_changed.connect(_update_hf_slots)
		_refresh_overview()
		_update_status()
		return
	elif page == "satellite":
		_satellite = SatellitePage.new(preferences.palette, _communications_selection)
		_satellite.vhf_available = station_session.state.vhf_link != null
		_satellite.show_leo = _satellite_show_leo
		_satellite.size_flags_vertical = Control.SIZE_EXPAND_FILL
		shell.content.add_child(_satellite)
		_satellite.navigation_requested.connect(_navigate_satellite_instrument.bind(_satellite))
		_satellite.command_requested.connect(_satellite_pointer_command.bind(_satellite))
		_satellite.slots_changed.connect(_update_satellite_slots)
		_refresh_overview()
		_satellite.set_sat_baking(_baked_rendering_requested and _sat_baking_pilot,_presentation_resources)
		_update_status()
		return
	elif page == "satellite_data":
		_satellite_data = SatelliteDataPage.new(preferences.palette, _communications_selection)
		_satellite_data.vhf_available = station_session.state.vhf_link != null
		_satellite_data.size_flags_vertical = Control.SIZE_EXPAND_FILL
		shell.content.add_child(_satellite_data)
		_satellite_data.navigation_requested.connect(_navigate_satellite_instrument.bind(_satellite_data))
		_satellite_data.command_requested.connect(_satellite_data_pointer_command.bind(_satellite_data))
		_satellite_data.slots_changed.connect(_update_satellite_data_slots)
		_refresh_overview()
		_update_status()
		return
	elif page == "auxiliary":
		_auxiliary_page = AuxiliaryPage.new(preferences.palette)
		_auxiliary_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
		shell.content.add_child(_auxiliary_page)
		_auxiliary_page.slots_changed.connect(_update_auxiliary_slots)
		_auxiliary_page.command_requested.connect(_auxiliary_command)
		_auxiliary_page.refresh(_balance_snapshot)
		if not _aux_inspection.is_empty():
			_auxiliary_page.inspect_local(_aux_inspection)
			_aux_inspection = ""
		elif resume.has("local_id"):
			_auxiliary_page._select_local(resume.local_id)
			_auxiliary_page._show_local(resume.get("local_view", false))
		_update_auxiliary_slots()
		_update_status()
		return
	elif page == "power_management":
		_power_management = PowerManagement.new(preferences.palette)
		_power_management.size_flags_vertical = Control.SIZE_EXPAND_FILL
		shell.content.add_child(_power_management)
		_power_management.slots_changed.connect(_update_power_slots)
		_power_management.command_requested.connect(_power_setting_command)
		_power_management.refresh(_balance_snapshot)
		if not _policy_inspection.is_empty():
			_power_management.inspect_equipment(_policy_inspection)
			_policy_inspection = ""
		elif resume.has("source"):
			_power_management.select_source(resume.source)
			_power_management.select_field(resume.get("field", 0))
		_update_power_slots()
		_update_status()
		return
	elif page == "distribution":
		_distribution = Distribution.new(preferences.palette, _distribution_target, true)
		_distribution.size_flags_vertical = Control.SIZE_EXPAND_FILL
		shell.content.add_child(_distribution)
		_distribution.slots_changed.connect(_update_distribution_slots)
		_distribution.navigation_requested.connect(_distribution_destination)
		_distribution.pointer_command.connect(_distribution_pointer_command)
		_distribution.refresh(_balance_snapshot)
		_distribution.select_consumer(_feeder_selections.get(_distribution_target, ""))
		_update_distribution_slots()
		_update_status()
		return
	elif page == "electrical_control":
		_electrical_controls = ElectricalControls.new(preferences.palette, _control_section, _control_selection)
		_electrical_controls.size_flags_vertical = Control.SIZE_EXPAND_FILL
		shell.content.add_child(_electrical_controls)
		_electrical_controls.selection_changed.connect(_update_control_slots)
		_electrical_controls.related_requested.connect(_open_related_equipment)
		_electrical_controls.command_requested.connect(_dispatch_control_command.bind(_electrical_controls))
		_electrical_controls.refresh(_balance_snapshot)
		_update_control_slots()
		_update_status()
		return
	elif page in ["technical", "tactical"]:
		# Reserved top-level workspaces. Their slot is live and navigable, but
		# no instrument or gameplay is assigned until the owner defines one.
		pass
	else:
		_overview = Overview.new(preferences.palette)
		_overview.size_flags_vertical = Control.SIZE_EXPAND_FILL
		shell.content.add_child(_overview)
		_refresh_overview()
		_bind(captions, 8, "CFG", "settings")
	_configure_side_slots(captions)
	_update_status()

func _build_balance_header() -> void:
	_balance_header = Control.new()
	_balance_header.custom_minimum_size.y = ElectricalOverview.HEADER_SIZE.y
	_balance_header.mouse_filter = Control.MOUSE_FILTER_STOP
	_balance_header.gui_input.connect(_balance_header_input)
	_balance_header.mouse_exited.connect(_clear_balance_hover)
	_balance_header.draw.connect(_draw_balance_header)
	_balance_header.resized.connect(_balance_header.queue_redraw)
	shell.content.add_child(_balance_header)
	_refresh_balance_header()

func _balance_heading() -> String:
	match page:
		"diagnostics":
			return "DIAGNOSTICS"
		"auxiliary":
			return "AUX POWER"
		"power_management":
			return "POWER MGT"
		"distribution":
			return "DISTRIBUTION"
		"electrical_control":
			return {"geo": "GEOTHERMAL", "diesel": "DIESEL", "solar": "SOLAR",
				"storage": "STORAGE", "switchgear": "SWITCHGEAR"}.get(_control_section, "ELECTRICAL")
	return "ELECTRICAL"

func _draw_balance_header() -> void:
	if not is_instance_valid(_balance_header) or _balance_snapshot.is_empty():
		return
	ElectricalOverview.draw_header(_balance_header, preferences.palette, _balance_heading(),
		_balance_snapshot, _balance_axes, _balance_states, _balance_hot)

func _clear_balance_hover() -> void:
	_balance_hot = false
	_balance_pressed = false
	if is_instance_valid(_balance_header):
		_balance_header.mouse_default_cursor_shape = Control.CURSOR_ARROW
		_balance_header.queue_redraw()

func _balance_header_input(event: InputEvent) -> void:
	if not is_instance_valid(_balance_header):
		return
	var scale := ElectricalOverview.header_scale(_balance_header.size.x)
	if scale <= 0.0:
		return
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		var point: Vector2 = event.position
		var hot := ElectricalOverview.diagnostic_rect(_balance_header.size.x).has_point(point / scale)
		if hot != _balance_hot:
			_balance_hot = hot
			_balance_header.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if hot else Control.CURSOR_ARROW
			_balance_header.queue_redraw()
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			_balance_header.accept_event()
			if event.pressed:
				_balance_pressed = hot
			else:
				var activate := _balance_pressed and hot
				_balance_pressed = false
				if activate:
					_open_diagnostics()

func _refresh_balance_header(snapshot: Dictionary = {}, assessment: Dictionary = {}) -> void:
	if not is_instance_valid(_balance_header):
		return
	_balance_snapshot = station_session.state.electrical.readings() if snapshot.is_empty() else snapshot
	var report := station_session.state.electrical_report(_balance_snapshot) if assessment.is_empty() else assessment
	_balance_axes = [report.service.severity, report.condition.severity, report.resilience.severity]
	_balance_states = [report.service.state, report.condition.state, report.resilience.state]
	var signature: Array = [ElectricalOverview.balance_metrics(_balance_snapshot),
		_balance_snapshot.ac_installed_kw, _balance_axes, _balance_states]
	if signature != _balance_signature:
		_balance_signature = signature
		_balance_header.queue_redraw()

func _comms_rack_conditions(terminal: String) -> Dictionary:
	var state = station_session.state
	var conditions := {}
	for rack in ["NET-01","NET-02"]:
		var owner := ""
		for id in ["HF-01","VHF-01"]:
			var radio = state.terrestrial_radio(id)
			if radio != null and radio.active() and radio.assigned_rack() == rack:
				owner = id
		for id in ["SAT-01","SAT-02"]:
			var session = state.satellites.data_session(id)
			if session.active() and session.rack == rack:
				owner = id
		var shared = state.satellites.long_range_session()
		if shared.active() and shared.rack == rack:
			owner = "SAT-LR"
		var local_owner := terminal
		if state.satellites.long_range_active() and terminal in ["SAT-01", "SAT-02"]:
			local_owner = "SAT-LR"
		conditions[rack] = "NOT READY" if not state.communications.is_ready(rack) else ("FREE" if owner.is_empty() else ("RESERVED HERE" if owner == local_owner else "USED BY "+owner))
	return conditions

func _refresh_service_instrument(service: ServiceCenterPage) -> void:
	match service.instrument:
		ServiceCenterPage.SERVICE:
			var capture := station_session.state.profiler
			if capture != null:
				capture.begin_scope("ui.service.readings")
			var readings := station_session.state.logistics_readings()
			if capture != null:
				capture.end_scope()
				capture.begin_scope("ui.service.refresh")
			service.refresh(readings)
			if capture != null:
				capture.end_scope()
	# Diagnostics and schedule are static placeholders; no model query needed.

func _refresh_reclamation() -> void:
	if page == ReclamationPage.SERVICE and is_instance_valid(_logistics_page) and _logistics_page is ReclamationPage and _logistics_page.is_visible_in_tree():
		var rate := station_session.time_rate() if station_session.is_physics_processing() and not station_session.is_config_paused() else 0
		var capture := station_session.state.profiler
		if capture != null:
			capture.begin_scope("ui.reclamation.readings")
		var readings := station_session.state.reclamation_readings()
		if capture != null:
			capture.end_scope()
			capture.begin_scope("ui.reclamation.refresh")
		(_logistics_page as ReclamationPage).refresh(readings, rate)
		if capture != null:
			capture.end_scope()

func _refresh_warehouse() -> void:
	if page == WarehousePage.SERVICE and is_instance_valid(_logistics_page) and _logistics_page is WarehousePage and _logistics_page.is_visible_in_tree():
		var capture := station_session.state.profiler
		if capture != null:
			capture.begin_scope("ui.warehouse.readings")
		var readings := station_session.state.warehouse_readings()
		if capture != null:
			capture.end_scope()
			capture.begin_scope("ui.warehouse.refresh")
		var rate := station_session.time_rate() if station_session.is_physics_processing() and not station_session.is_config_paused() else 0
		(_logistics_page as WarehousePage).refresh(readings, station_session.state.elapsed_seconds(), rate)
		if capture != null:
			capture.end_scope()

func _refresh_logistics_traffic() -> void:
	if page == "logistics" and is_instance_valid(_logistics_page) and _logistics_page.is_visible_in_tree():
		var capture := station_session.state.profiler
		if capture != null:
			capture.begin_scope("ui.logistics_page")
			capture.begin_scope("ui.logistics_readings")
		var reading: Dictionary = station_session.state.logistics_traffic_readings()
		if capture != null:
			capture.end_scope()
			capture.begin_scope("ui.logistics_refresh")
		_logistics_page.refresh_traffic(reading)
		if capture != null:
			capture.end_scope()
			capture.end_scope()

func _refresh_overview() -> void:
	_refresh_station_clock()
	if is_instance_valid(_logistics_page) and _logistics_page is ServiceCenterPage:
		_refresh_service_instrument(_logistics_page as ServiceCenterPage)
	elif page == WarehousePage.SERVICE:
		_refresh_warehouse()
	elif page == ReclamationPage.SERVICE:
		_refresh_reclamation()
	elif page == "logistics":
		_refresh_logistics_traffic()
	_refresh_archive()
	_update_data_indicator()
	var active_alerts := station_session.state.operator_alert_readings()
	shell.alert_bar.refresh(active_alerts)
	if is_instance_valid(_alert_register):
		_alert_register.refresh(active_alerts)
	var electrical_snapshot: Dictionary = {}
	var assessment: Dictionary = {}
	if is_instance_valid(_balance_header) or is_instance_valid(_electrical_overview):
		electrical_snapshot = station_session.state.electrical.readings()
		assessment = station_session.state.electrical_report(electrical_snapshot)
	_refresh_balance_header(electrical_snapshot, assessment)
	if is_instance_valid(_overview):
		_overview.refresh(station_session.state)
	if is_instance_valid(_electrical_overview):
		_electrical_overview.refresh(electrical_snapshot)
		_electrical_overview.refresh_diagnostics(assessment)
	if is_instance_valid(_diagnostics_page):
		_diagnostics_page.refresh(assessment, station_session.state.electrical_diagnostics.history())
	if is_instance_valid(_electrical_controls):
		_electrical_controls.refresh(electrical_snapshot)
		_update_control_slots()
	if is_instance_valid(_distribution):
		_distribution.refresh(electrical_snapshot)
	if is_instance_valid(_power_management):
		_power_management.refresh(electrical_snapshot)
	if is_instance_valid(_auxiliary_page):
		_auxiliary_page.refresh(electrical_snapshot)
	if is_instance_valid(_communications):
		var capture := station_session.state.profiler
		if capture != null:
			capture.begin_scope("ui.comms_page")
			capture.begin_scope("ui.comms_readings")
		var devices: Array[Dictionary] = station_session.state.communications.readings()
		# COMMS/EQUIP consume only their individual supply records. Do not
		# construct unrelated generators, storage or distribution readings.
		var consumers: Array[Dictionary] = []
		for unit in devices:
			consumers.append(station_session.state.electrical.consumer_reading(unit.id))
		var supply := {"consumers": consumers}
		var hf: Dictionary = station_session.state.hf_link.readings()
		var now := station_session.state.scenario_seconds()
		var satellite: Dictionary = station_session.state.satellites.readings(now, false)
		if capture != null:
			capture.end_scope()
			capture.begin_scope("ui.comms_refresh")
		var vhf: Dictionary = station_session.state.vhf_link.readings() if station_session.state.vhf_link != null else {}
		_communications.refresh(devices, supply, hf, now, satellite, vhf)
		if _communications is CommunicationsOverview:
			(_communications as CommunicationsOverview).publish_upload_ram(station_session.state.archive.upload_ram(now))
			(_communications as CommunicationsOverview).refresh_network(station_session.state.network.comms_exchange_readings())
			(_communications as CommunicationsOverview).refresh_live(station_session.state.communications_traffic(), active_alerts)
			if is_instance_valid(_comms_bake):
				_comms_bake.sync_context()
		_update_communications_slots()
		if capture != null:
			capture.end_scope()
			capture.end_scope()
	if is_instance_valid(_hf_link):
		var terminal := _hf_link.radio_id
		_hf_link.refresh(station_session.state.terrestrial_radio(terminal).readings(), station_session.state.scenario_seconds(),_comms_rack_conditions(terminal),station_session.state.communications_traffic())
		_update_hf_slots()
	if is_instance_valid(_satellite):
		_satellite.refresh(station_session.state.satellites.readings(station_session.state.scenario_seconds()),
			station_session.state.communications.equipment_reading(_satellite.terminal_id).operation_state,_comms_rack_conditions(_satellite.terminal_id),
			station_session.state.scenario_seconds(), station_session.state.satellites.contacts.pass_track)
		_update_satellite_slots()
	if is_instance_valid(_satellite_data):
		_satellite_data.refresh(station_session.state.satellites.readings(station_session.state.scenario_seconds()), station_session.state.scenario_seconds(),_comms_rack_conditions(_satellite_data.terminal_id),station_session.state.communications_traffic())
		_update_satellite_data_slots()
	if is_instance_valid(_catalogue):
		var now := station_session.state.scenario_seconds()
		_catalogue.refresh(station_session.state.satellites.readings(now), station_session.state.known_orbit_revision, now, station_session.state.satellites.contacts.catalogue_record)
		_update_catalogue_slots()
	if is_instance_valid(_remote_node):
		_refresh_remote_node()
		_refresh_remote_map()
	if is_instance_valid(_network):
		var capture := station_session.state.profiler
		if capture != null:
			capture.begin_scope("ui.network_page")
		var now := station_session.state.scenario_seconds()
		var contacts = station_session.state.satellites.contacts
		var reading := station_session.state.network.readings()
		if capture != null:
			capture.begin_scope("ui.network_predictions")
		var current: Array[Dictionary] = contacts.timing_predictions(now)
		var earlier: Array[Dictionary] = contacts.timing_predictions(now - 60)
		if capture != null:
			capture.end_scope()
		_network.publish_upload_ram(station_session.state.archive.upload_ram(now))
		_network.refresh(reading, current, earlier)
		_network.refresh_traffic(station_session.state.network.route_traffic(), station_session.state.communications_traffic())
		_update_network_slots()
		if capture != null:
			capture.end_scope()

# Cancel only uncommitted pointer drags; never issue equipment commands.
func _cancel_active_drag() -> bool:
	if is_instance_valid(_logistics_page) and _logistics_page is ServiceCenterPage and (_logistics_page as ServiceCenterPage).cancel_confirmation():
		return true
	if is_instance_valid(_distribution) and _distribution.cancel_drag():
		return true
	if is_instance_valid(_power_management) and _power_management.cancel_preview():
		return true
	if is_instance_valid(_network) and _network.cancel_drag():
		return true
	if is_instance_valid(_remote_node) and _remote_node.cancel_upload_preview():
		return true
	return false

# Leaving an instrument cancels its pending interactions before detaching it.
# Unlike BACK/CANCEL, an explicit navigation still completes on this activation.
func _cancel_navigation_previews() -> void:
	_cancel_active_drag()
	_cancel_network_preview()
	if is_instance_valid(_distribution) and _distribution.assigning:
		_distribution.set_assigning(false)
	if is_instance_valid(_auxiliary_page) and not _auxiliary_page._pending_route.is_empty():
		_auxiliary_page._cancel_preview()
	if is_instance_valid(_hf_link):
		_hf_link.cancel_preview()
	if is_instance_valid(_satellite):
		_satellite.cancel_preview()
	if is_instance_valid(_satellite_data):
		_satellite_data.cancel_preview()
	if is_instance_valid(_communications) and _communications is CommunicationsOverview:
		var overview := _communications as CommunicationsOverview
		if not overview._assignment.is_empty():
			overview._cancel_assignment()
		if not overview._choice_source.is_empty():
			overview._cancel_choice()

func _open_logistics_facility(destination: String, source: LogisticsPage) -> void:
	if not is_instance_valid(source) or source != _logistics_page or not source.is_visible_in_tree():
		return
	var from_overview := page == "logistics" and destination in LogisticsPage.FACILITIES
	var from_reclamation := page == ReclamationPage.SERVICE and source is ReclamationPage and not (source as ReclamationPage).maintenance_active() and destination == WarehousePage.SERVICE
	var from_warehouse := page == WarehousePage.SERVICE and source is WarehousePage and not (source as WarehousePage).maintenance_active() and destination in [ReclamationPage.SERVICE, ServiceCenterPage.SERVICE]
	var from_service := page == ServiceCenterPage.SERVICE and source is ServiceCenterPage and not (source as ServiceCenterPage).maintenance_active() and destination == WarehousePage.SERVICE
	if not from_overview and not from_reclamation and not from_warehouse and not from_service:
		return
	page = destination
	_render()

func _open_service_instrument(destination: String, source: ServiceCenterPage) -> void:
	if page != ServiceCenterPage.SERVICE or not is_instance_valid(source) or source != _logistics_page or not source.is_visible_in_tree() or not ServiceCenterPage.SUBPAGES.has(destination):
		return
	page = destination
	_render()

func _reclamation_command(action: String, target: String, value: String, source: ReclamationPage) -> void:
	if page != ReclamationPage.SERVICE or not is_instance_valid(source) or source != _logistics_page or not source.is_visible_in_tree() or source.maintenance_active():
		return
	if action in ["enable", "disable"] and source.selected_id != target:
		return
	source.command_feedback(station_session.reclamation_command(action, target, value))

func _warehouse_command(action: String, target: String, source: WarehousePage) -> void:
	if page != WarehousePage.SERVICE or not is_instance_valid(source) or source != _logistics_page or not source.can_command(action, target):
		return
	source.command_feedback(station_session.warehouse_command(action, target))

func _service_recovery_command(action: String, target: String, confirmed: bool, source: ServiceCenterPage) -> void:
	if page != ServiceCenterPage.SERVICE or not is_instance_valid(source) or source != _logistics_page or not source.is_visible_in_tree() or source.maintenance_active() or source.selected_id != target:
		return
	source.command_feedback(station_session.logistics_command(action, target, confirmed))

func _navigate_parent() -> void:
	if page == "data_software" and is_instance_valid(_archive_page) and _archive_page._software.close_tool():
		return
	if page == "data" and is_instance_valid(_archive_page) and _archive_page.close_binder():
		return
	if page == "distribution" and not _distribution_target.is_empty():
		_open_distribution("")
		return
	var parent: String = PARENTS.get(page, "")
	if parent.is_empty():
		return
	page = parent
	_render()

func _open_alerts_from_bar(key: String) -> void:
	if _profile_benchmark.running:
		return
	_open_alert_register(key)
	if not key.is_empty() and is_instance_valid(_alert_register) and _alert_register.selected_key() == key:
		_alert_register.inspect()

func _open_alert_register(key: String = "") -> void:
	if page != "alerts":
		page = "alerts"
		_render()
	if not key.is_empty():
		_alert_register.select_key(key)

func _refresh_archive() -> void:
	if not is_instance_valid(_archive_page):
		return
	var archive = station_session.state.archive
	if _archive_page.workspace == "SOFTWARE":
		if _archive_page.revision != archive.revision:
			_archive_page.refresh(archive.software_readings(), archive.revision)
		# Two local controller readings, only while this workspace exists.
		# No archive scan or redraw on unchanged equipment publications.
		_archive_page._software.publish_firmware(station_session.state.software_firmware_reading(_archive_page._software.FIRMWARE_PACKAGE))
		_archive_page._software.publish_decoder(station_session.state.decoder.readings(archive))
		_archive_page._software.publish_upload(archive.upload_ram(station_session.state.scenario_seconds()),station_session.time_rate())
		return
	if _archive_page.revision != archive.revision:
		var content: Dictionary = archive.record(_archive_page.viewer_id) if not _archive_page.viewer_id.is_empty() else {}
		_archive_page.refresh(archive.index_readings(), archive.revision, content)
	_archive_page.publish_weather_clock(station_session.state.scenario_seconds())

func _command_data_upload(action: String, id: String, source: DataPage) -> void:
	if page != "data_software" or source != _archive_page or id != source.software_selection:
		return
	var result := station_session.software_upload_command(action,id)
	source._software.set_firmware_feedback("" if result.accepted else String(result.message))
	_refresh_archive()

func _command_data_decoder(action: String, input: String, key: String, source: DataPage) -> void:
	if page != "data_software" or source != _archive_page or source.software_selection != source._software.DECODER_PACKAGE:
		return
	var result := station_session.software_decoder_command(action,input,key)
	source._software.set_firmware_feedback(String(result.message))
	_refresh_archive()

func _flash_data_firmware(package: String, target: String, source: DataPage) -> void:
	if page != "data_software" or source != _archive_page or package != source.software_selection:
		return
	var result := station_session.software_firmware_command(package,target)
	source._software.set_firmware_feedback("" if result.accepted else String(result.message))
	_refresh_archive()

func _archive_media_allowed(id: String, title: String, source: DataPage) -> bool:
	if page != "data_record" or source != _archive_page or source.viewer_id != id:
		return false
	var record: Dictionary = station_session.state.archive.record(id)
	return record.get("category", "") == "MEDIA" and record.get("title", "") == title

func _update_data_indicator() -> void:
	if not is_instance_valid(shell) or shell.buttons.size() < 7:
		return
	var count: int = station_session.state.archive.unread_count()
	shell.buttons[5].set_detail("UNREAD %d" % count if count > 0 else "")

func _update_data_slots() -> void:
	if page not in ["data", "data_record", "data_software"] or not is_instance_valid(_archive_page):
		return
	var confirming: bool = page == "data_software" and _archive_page._software.confirming()
	var action := "data_cancel" if confirming else "data_back"
	if _side_actions[7] == action:
		_sync_softkey_bindings()
		return
	if confirming:
		var captions: Array[String] = ["", "", "", "", "", "", "", "", "", ""]
		_side_actions = ["", "", "", "", "", "", "", "", "", ""]
		_bind(captions,7,"CANCEL",action)
		_configure_side_slots(captions)
	else:
		_set_back_slot(action)

func _set_back_slot(action: String) -> void:
	var captions: Array[String] = ["", "", "", "", "", "", "", "", "", ""]
	_side_actions = ["", "", "", "", "", "", "", "", "", ""]
	_bind(captions, 7, "BACK", action)
	_configure_side_slots(captions)

func _switch_data_workspace(workspace: String, source: DataPage) -> void:
	if source != _archive_page or page not in ["data", "data_record", "data_software"]:
		return
	if workspace == "SOFTWARE" and page != "data_software":
		page = "data_software"
	elif workspace == "ARCHIVE" and page == "data_software":
		_data_view_id = _data_archive_view_id
		page = "data_record" if station_session.state.archive.contains(_data_view_id) else "data"
	else:
		return
	_render()

func _open_data_index(source: DataPage) -> void:
	if source == _archive_page and page == "data_record":
		page = "data"
		_render()

func _open_data_record(id: String, source: DataPage) -> void:
	if page == "data_software" and source == _archive_page:
		if id == source.software_selection and not station_session.state.archive.software_manifest(id).is_empty():
			_open_local_record(id)
		return
	if page not in ["data", "data_record"] or source != _archive_page:
		return
	if page == "data_record":
		# Revalidate against the current owner revision even if a receipt has
		# not yet reached the ordinary visible publication cadence.
		_refresh_archive()
		if not source.can_open_reader_target(id):
			return
	if not station_session.open_archive_record(id):
		return
	_data_view_id = id
	if page == "data_record":
		# The same reader and expansion/layout survive adjacent navigation.
		# Marking an already read record need not publish a new revision.
		_refresh_archive()
		source.show_reader_record(id, station_session.state.archive.record(id))
		return
	page = "data_record"
	_render()

func _update_alert_slots() -> void:
	if page == "alerts" and is_instance_valid(_alert_register) and _side_actions[7] != "alert_back":
		_set_back_slot("alert_back")

# Resolve logical routes against actual installed equipment, not arbitrary
# page names or a guessed target. Extend here when a new instrument exists.
func _valid_alert_destination(destination: Dictionary) -> bool:
	var system: String = destination.get("system", "")
	var instrument: String = destination.get("instrument", "")
	var target: String = destination.get("equipment", "")
	if system == "station":
		return instrument == "overview" and target.is_empty()
	if system == "communications":
		if instrument == "overview" or instrument == "equipment":
			return target.is_empty() or not station_session.state.communications.equipment_reading(target).is_empty()
		if instrument == "hf_link":
			return target == "HF-01"
		if instrument == "vhf_link":
			return target == "VHF-01" and station_session.state.vhf_link != null
		return instrument in ["satellite", "satellite_data"] and target in ["SAT-01", "SAT-02"]
	if system == "logistics":
		return instrument == "maintenance" and target == "RCL-01"
	if system != "electrical":
		return false
	if instrument in ["overview", "diagnostics"]:
		return target.is_empty()
	if instrument == "maintenance":
		return not target.is_empty() and station_session.state.electrical.contact_target_for_parent(target.get_slice("/", 0)) == target
	var reading := station_session.state.electrical.readings()
	match instrument:
		"geo", "diesel":
			return reading.generators.any(func(unit: Dictionary) -> bool: return unit.id == target and unit.kind == ("geothermal" if instrument == "geo" else "diesel"))
		"storage":
			return reading.banks.any(func(unit: Dictionary) -> bool: return unit.id == target)
		"solar":
			return target == "PV-CTRL" or reading.panels.any(func(unit: Dictionary) -> bool: return unit.id == target)
		"switchgear":
			return target in ["BT-01", "BUS-A", "BUS-B"]
		"distribution":
			return reading.feeders.any(func(unit: Dictionary) -> bool: return unit.id == target)
		"auxiliary":
			return target == "AUX-01" or reading.local_auxiliary.any(func(unit: Dictionary) -> bool: return unit.id == target)
		"power_management":
			return target in reading.source_order or reading.generators.any(func(unit: Dictionary) -> bool: return unit.id == target)
	return false

func _inspect_alert_destination(destination: Dictionary) -> void:
	if page != "alerts" or not _valid_alert_destination(destination):
		return
	_alert_selection = _alert_register.selected_key()
	var system: String = destination.system
	var instrument: String = destination.instrument
	var target: String = destination.get("equipment", "")
	if system == "electrical":
		if instrument in ["overview", "diagnostics"]:
			page = "electrical" if instrument == "overview" else "diagnostics"
			_render()
		elif instrument == "power_management":
			_policy_inspection = target
			page = "power_management"
			_render()
		elif instrument == "maintenance":
			page = "electrical"
			_render()
			_set_maintenance_mode(true)
			_electrical_overview.open_maintenance_target(target)
		else:
			_open_electrical_target(target)
	elif system == "communications":
		_communications_selection = target
		page = "communications" if instrument == "overview" else instrument
		_render()
	elif system == "logistics":
		page = "logistics_reclamation"
		_render()
		_set_maintenance_mode(true)
		_logistics_page.open_maintenance_target(target)
	else:
		page = "home"
		_render()

func _open_diagnostics() -> void:
	if page == "diagnostics":
		return
	page = "diagnostics"
	_render()

func _inspect_diagnostic_target(target: String) -> void:
	if page != "diagnostics" or not DiagnosticsPage.inspectable(target):
		return
	if not target.is_empty() and station_session.state.electrical.contact_target_for_parent(target.get_slice("/", 0)) == target:
		page = "electrical"
		_render()
		_set_maintenance_mode(true)
		_electrical_overview.open_maintenance_target(target)
	elif not target.contains("/"):
		_open_electrical_target(target)

# Shared equipment routing, independent of the initiating register.
func _open_electrical_target(target: String) -> void:
	if target.begins_with("FDR-"):
		_open_distribution(target)
	elif target.begins_with("AUX-"):
		_aux_inspection = "" if target == "AUX-01" else target
		page = "auxiliary"
		_render()
	elif target in ["BT-01", "BUS-A", "BUS-B"]:
		_open_electrical_controls("switchgear", target)
	elif target.begins_with("GT-"):
		_open_electrical_controls("geo", target)
	elif target.begins_with("DG-"):
		_open_electrical_controls("diesel", target)
	elif target.begins_with("BAT-"):
		_open_electrical_controls("storage", target)
	else:
		_open_electrical_controls("solar", target)

func _update_diagnostic_slots() -> void:
	if is_instance_valid(_diagnostics_page) and _side_actions[7] != "electrical":
		_set_back_slot("electrical")

func _update_auxiliary_slots() -> void:
	if not is_instance_valid(_auxiliary_page):
		return
	var commands := _side_commands(_auxiliary_page.command_slots())
	if commands == _aux_commands and _side_actions[7] in ["electrical", "aux_command"]:
		return
	_aux_commands = commands
	var captions: Array[String] = ["", "", "", "", "", "", "", "", "", ""]
	_side_actions = ["", "", "", "", "", "", "", "", "", ""]
	for slot in commands:
		_bind(captions, slot, commands[slot].caption, "aux_command")
	if not commands.has(7):
		_bind(captions, 7, "BACK", "electrical")
	_configure_side_slots(captions)

func _auxiliary_command(action: String, target: String, value: Variant) -> void:
	if page != "auxiliary" or not is_instance_valid(_auxiliary_page):
		return
	var result := station_session.electrical_command(action, target, value)
	_auxiliary_page.show_result(result)

func _update_power_slots() -> void:
	if not is_instance_valid(_power_management):
		return
	var commands := _side_commands(_power_management.command_slots())
	if commands == _power_commands and _side_actions[7] == "electrical":
		return
	_power_commands = commands
	var captions: Array[String] = ["", "", "", "", "", "", "", "", "", ""]
	_side_actions = ["", "", "", "", "", "", "", "", "", ""]
	for slot in commands:
		_bind(captions, slot, commands[slot].caption, "power_command")
	_bind(captions, 7, "BACK", "electrical")
	_configure_side_slots(captions)

func _power_setting_command(action: String, target: String, value: Variant) -> void:
	if page != "power_management" or not is_instance_valid(_power_management):
		return
	var result := station_session.electrical_command(action, target, value)
	_power_management.show_result(result)

func _dispatch_power_management(slot: int) -> void:
	if is_instance_valid(_power_management) and _power_commands.has(slot):
		_power_management.execute_slot(slot)

func _open_distribution(target: String) -> void:
	_distribution_target = target
	page = "distribution"
	_render()

func _update_distribution_slots() -> void:
	if not is_instance_valid(_distribution):
		return
	var commands := _side_commands(_distribution.command_slots())
	if commands == _distribution_commands and _side_actions[7] == "distribution_command":
		_sync_softkey_bindings()
		return
	_distribution_commands = commands
	var captions: Array[String] = ["", "", "", "", "", "", "", "", "", ""]
	_side_actions = ["", "", "", "", "", "", "", "", "", ""]
	for slot in commands:
		_bind(captions, slot, commands[slot].caption, "distribution_command")
	_configure_side_slots(captions)

func _distribution_destination(target: String) -> void:
	if _distribution.assigning:
		var id: String = _distribution.selected_id
		var result := station_session.electrical_command("assign_consumer", id, target)
		if result.accepted:
			_open_distribution(target)
			_distribution.select_consumer(id)
		_distribution.show_result(result)
	else:
		_open_distribution(target)

func _distribution_pointer_command(action: String, target: String, value: Variant) -> void:
	if page != "distribution" or not is_instance_valid(_distribution):
		return
	var result := station_session.electrical_command(action, target, value)
	if result.accepted:
		if action == "assign_consumer":
			_open_distribution(String(value))
			_distribution.select_consumer(target)
		elif action == "reorder_consumer":
			_distribution.select_consumer(target)
	_distribution.show_result(result)

func _dispatch_distribution(slot: int) -> void:
	if not is_instance_valid(_distribution) or not _distribution_commands.has(slot):
		return
	var command: Dictionary = _distribution_commands[slot]
	match command.action:
		"inspect", "destination":
			_distribution_destination(command.target)
		"back":
			if _distribution.assigning:
				_distribution.set_assigning(false)
			else:
				_navigate_parent()
		"select":
			_distribution.select_consumer(command.target)
		"assign":
			_distribution.set_assigning(true)
		_:
			var result := station_session.electrical_command(command.action, command.target, command.value)
			_distribution.show_result(result)

func _open_electrical_controls(section: String, target: String) -> void:
	if section not in ElectricalControls.TITLES:
		return
	_control_section = section
	_control_selection = target
	page = "electrical_control"
	_render()

func _update_control_slots() -> void:
	if not is_instance_valid(_electrical_controls):
		return
	_control_selection = _electrical_controls.selected_id
	var commands := _side_commands(_electrical_controls.command_slots())
	# Do not reconfigure unchanged softkeys on every simulation tick.
	if commands == _control_commands and _side_actions[7] == "electrical":
		_sync_softkey_bindings()
		return
	_control_commands = commands
	var captions: Array[String] = ["", "", "", "", "", "", "", "", "", ""]
	_side_actions = ["", "", "", "", "", "", "", "", "", ""]
	for slot in commands:
		_bind(captions, slot, commands[slot].caption, "control")
	_bind(captions, 7, "BACK", "electrical")
	_configure_side_slots(captions)

func _maintenance_available() -> bool:
	return is_instance_valid(_maintenance_instrument) and _maintenance_instrument.is_visible_in_tree()

# Future compatible instruments opt in here; the shell does not enumerate
# their equipment types, zones or navigation destinations.
func _register_maintenance_instrument(instrument: Control, retain: bool) -> void:
	assert(instrument.has_method("set_maintenance_mode") and instrument.has_method("close_maintenance_popup"))
	_maintenance_instrument = instrument
	_maintenance_mode = retain
	instrument.call("set_maintenance_mode", retain)
	shell.set_maintenance_state(true, retain)

func _set_maintenance_mode(enabled: bool) -> void:
	var available := _maintenance_available()
	var next := available and enabled
	if _maintenance_mode != next:
		shell.invalidate_pointer_presses()
		_cancel_navigation_previews()
		_maintenance_mode = next
		if available:
			_maintenance_instrument.call("set_maintenance_mode", next)
	shell.set_maintenance_state(available, next)

func _dispatch_maintenance_service(kind: String, target: String, source: Control) -> void:
	if not _maintenance_mode or not _maintenance_available() or source != _maintenance_instrument:
		return
	var overlay = source.get("_maintenance")
	if not is_instance_valid(overlay) or not overlay.action_available(kind, target):
		return
	var result := station_session.equipment_service_command(kind, target, overlay.action_job_id(kind))
	# Synchronous publication may refresh the popup. Do not bind a result
	# to a different target or a retired instrument.
	if is_instance_valid(overlay) and source == _maintenance_instrument:
		overlay.show_service_result(target, result, kind)

func _dispatch_schematic_command(action: String, target: String) -> void:
	if page != "electrical" or not is_instance_valid(_electrical_overview):
		return
	if _maintenance_mode and not action in ["inspect_selected", "inspect_diagnostics", "inspect_distribution", "inspect_power_management"]:
		return
	if action == "inspect_selected":
		_open_electrical_target(target)
		return
	if action == "inspect_diagnostics":
		_open_diagnostics()
		return
	if action == "inspect_distribution":
		_open_distribution("")
		return
	if action == "inspect_power_management":
		page = "power_management"
		_render()
		return
	if action == "inspect_aux":
		page = "auxiliary"
		_render()
		return
	var result := station_session.electrical_command(action, target)
	_electrical_overview.show_result(result)

func _open_related_equipment(action: String, target: String) -> void:
	if page != "electrical_control" or not is_instance_valid(_electrical_controls):
		return
	if action == "related_aux":
		_aux_inspection = "AUX-GEO" if _control_section == "geo" else "AUX-DG"
		page = "auxiliary"
	elif action == "related_policy":
		_policy_inspection = target
		page = "power_management"
	else:
		return
	_render()

func _dispatch_electrical_control(slot: int) -> void:
	if not is_instance_valid(_electrical_controls) or not _control_commands.has(slot):
		return
	var command: Dictionary = _control_commands[slot]
	if command.action in ["prev", "next"]:
		_electrical_controls.cycle_selection(-1 if command.action == "prev" else 1)
		return
	if command.action in ["related_aux", "related_policy"]:
		_open_related_equipment(command.action, command.target)
		return
	_dispatch_control_command(command, _electrical_controls)

func _dispatch_control_command(command: Dictionary, source: ElectricalControls) -> void:
	if page != "electrical_control" or not is_instance_valid(_electrical_controls) or source != _electrical_controls:
		return
	if command not in _electrical_controls.command_slots().values() or not command.has("target"):
		return
	var result := station_session.electrical_command(command.action, command.target)
	_electrical_controls.show_result(result)

func _bind(captions: Array[String], slot: int, caption: String, action: String) -> void:
	if slot < 7 or slot >= 10:
		return
	captions[slot] = caption
	_side_actions[slot] = action

func _configuration_setting(kind: String, value: Variant) -> void:
	if _debug_view_open:
		if page == "settings" and not _profiler_open and kind in ["debug_category", "debug_facility", "debug_scenario"]:
			_select_debug_workspace(kind, value)
		elif page == "settings" and kind == "baked_rendering" and value is bool and not _profiler_open:
			_set_debug_baked_rendering(value)
		elif page == "settings" and kind == "graphics_uncapped" and value is bool:
			_graphics_uncapped = value
			Engine.max_fps = 0 if _graphics_uncapped else preferences.fps_limit
			_render()
		elif page == "settings" and kind == "logistics_activity_preview" and value is bool and value != _logistics_activity_preview:
			_logistics_activity_preview = value
			_render()
		return
	match kind:
		"palette":
			if value is String:
				_select_palette(value)
		"resolution":
			if value is int:
				_select_resolution(value)
		"keyboard":
			if value is bool:
				_select_keyboard(value)
		"time_rate":
			if value is int:
				_select_time_rate(value)
		"vsync", "fps_limit", "show_fps":
			_select_rendering_preference(kind, value)
		"save_slot":
			if value is int and page == "settings" and _session_view_open and _session_confirmation.is_empty() and value >= 1 and value <= SaveStore.SLOT_COUNT:
				_save_slot = value
				_session_feedback = ""
				_session_failed = false
				_render()

func _select_debug_workspace(kind: String, value: Variant) -> void:
	if not value is String:
		return
	match kind:
		"debug_category":
			if not ConfigurationPage.DEBUG_CATEGORIES.has(value) or _debug_workspace.category == value:
				return
			_debug_workspace.category = value
		"debug_facility":
			if _debug_workspace.category != "logistics" or not ConfigurationPage.DEBUG_FACILITIES.has(value) or _debug_workspace.facility == value:
				return
			_debug_workspace.facility = value
			_debug_workspace.scenario = ConfigurationPage.DEBUG_FACILITIES[value][1][0][0]
		"debug_scenario":
			if _debug_workspace.category != "logistics" or ConfigurationPage.debug_scenario(_debug_workspace.facility, value).is_empty() or _debug_workspace.scenario == value:
				return
			_debug_workspace.scenario = value
		_:
			return
	_render()

func _configuration_action(action: String) -> void:
	if _debug_view_open and action not in ["close_debug", "profiler", "graphics_isolation", "logistics_benchmark", "logistics_isolation", "logistics_timing", "test_data", "test_data_narrative", "test_software", "test_logistics_mixed", "test_logistics_fleet_loss", "test_warehouse", "test_warehouse_loop", "test_warehouse_recovery", "test_warehouse_escalation", "test_warehouse_reroute", "test_warehouse_cutoff", "test_warehouse_dual_recovery", "test_reclamation", "test_reclamation_recovery", "test_reclamation_telemetry", "test_material_fulfillment", "test_handler_material_recovery", "test_handler_depot_recovery", "end_logistics_test", "test_weld_tie", "test_weld_pv01", "test_weld_all", "test_weld_random", "trigger_weather", "cancel_weather"]:
		return
	match action:
		"debug":
			_open_debug_view()
		"close_debug":
			_close_debug_view()
		"profiler":
			if page == "settings" and _debug_view_open:
				_debug_workspace.category = "performance"
				_profiler_open = true
				_render()
		"graphics_isolation":
			_start_graphics_isolation()
		"logistics_benchmark":
			_start_graphics_isolation(false, true)
		"logistics_isolation":
			_start_graphics_isolation(false, false, true)
		"logistics_timing":
			_start_graphics_isolation(false, true, false, true)
		"test_data", "test_data_narrative", "test_software":
			if page == "settings" and _debug_view_open:
				if action == "test_data":
					station_session.load_archive_samples()
				elif action == "test_software":
					station_session.load_software_samples()
				else:
					station_session.load_archive_narrative_preview()
				_data_position = {}
				_data_archive_view_id = ""
				_data_software_position = {}
				page = "data_software" if action == "test_software" else "data"
				_render()
		"test_logistics_mixed", "test_logistics_fleet_loss":
			if page == "settings" and _debug_view_open and not _profiler_open:
				var preset := "mixed" if action == "test_logistics_mixed" else "fleet_loss"
				if station_session.start_logistics_debug(preset):
					_reset_loaded_workspaces()
					page = "logistics_service"
					_render()
		"test_warehouse", "test_warehouse_loop", "test_warehouse_recovery", "test_warehouse_escalation", "test_warehouse_reroute", "test_warehouse_cutoff", "test_warehouse_dual_recovery":
			if page == "settings" and _debug_view_open and not _profiler_open:
				var preset := action.trim_prefix("test_")
				if station_session.start_logistics_debug(preset):
					_reset_loaded_workspaces()
					page = WarehousePage.SERVICE
					_render()
		"test_handler_material_recovery", "test_handler_depot_recovery":
			if page == "settings" and _debug_view_open and not _profiler_open and station_session.start_logistics_debug(action.trim_prefix("test_")):
				_reset_loaded_workspaces()
				page = WarehousePage.SERVICE
				_render()
		"test_material_fulfillment":
			if page == "settings" and _debug_view_open and not _profiler_open and station_session.start_logistics_debug("material_fulfillment"):
				_reset_loaded_workspaces()
				page = ServiceCenterPage.SERVICE
				_render()
		"test_reclamation", "test_reclamation_recovery", "test_reclamation_telemetry":
			if page == "settings" and _debug_view_open and not _profiler_open:
				if station_session.start_logistics_debug(action.trim_prefix("test_")):
					_reset_loaded_workspaces()
					page = ReclamationPage.SERVICE
					_render()
		"end_logistics_test":
			if page == "settings" and _debug_view_open and not _profiler_open and station_session.end_logistics_debug():
				_reset_loaded_workspaces()
				_render()
		"trigger_weather", "cancel_weather":
			if page == "settings" and _debug_view_open and not _profiler_open and station_session.debug_weather("trigger" if action=="trigger_weather" else "cancel"):
				_render()
		"test_weld_tie", "test_weld_pv01":
			var contact_target := StationState.Electrical.TIE_SERVICE_TARGET if action == "test_weld_tie" else StationState.Electrical.PV01_CONTACT_TARGET
			if page == "settings" and _debug_view_open and not _profiler_open and station_session.debug_weld_contact(contact_target):
				page = "electrical"
				_render()
		"test_weld_all", "test_weld_random":
			if page == "settings" and _debug_view_open and not _profiler_open and not station_session.debug_weld_switchgear(action == "test_weld_random").is_empty():
				page = "electrical"
				_render()
		"exit":
			_exit_config()
		"quit":
			_request_quit()
		"cancel_quit":
			_cancel_quit()
		"confirm_quit":
			_confirm_quit()
		"session":
			_open_session_view()
		"close_session", "cancel_session_confirmation":
			_cancel_session()
		"save_slot":
			_request_session_operation("save")
		"load_slot":
			_request_session_operation("load")
		"confirm_session":
			_confirm_session()
		"open_save_folder":
			_open_save_folder()
		"refresh_slots":
			_refresh_save_slots()

func _open_debug_view() -> void:
	if page != "settings" or _quit_confirmation or _session_view_open or _debug_view_open:
		return
	_debug_workspace.category = ""
	_debug_view_open = true
	_render()

func _close_debug_view() -> void:
	_profiler_open = false
	if page != "settings" or not _debug_view_open:
		return
	if not str(_debug_workspace.category).is_empty():
		_debug_workspace.category = ""
	else:
		_debug_view_open = false
	_render()

# Developer captures are session-local and never serialized as station state.
# Instruments resolve the current capture at a deferred drawing boundary;
# they never retain a stopped capture or hold a scope across frames.
func _active_presentation_profiler() -> SimulationProfiler:
	if _graphics_isolation != null and _graphics_isolation.logistics_timing:
		return station_session.state.profiler
	return _profile_capture

func _effective_geometry_mode(destination: String) -> String:
	# Keep established capture bucket names for comparison with historical reports.
	match destination:
		"electrical": return "shapes"
		"service": return "regional"
		"comms", "network", "remote_node", "logistics", "warehouse", "reclamation": return "native"
	return "cached"

func _profile_environment() -> Dictionary:
	var graphical := DisplayServer.get_name() != "headless"
	var root_texture_size := "unavailable"
	var window := get_window()
	var viewport := get_viewport()
	if graphical and viewport.get_texture() != null:
		root_texture_size = str(viewport.get_texture().get_size())
	return {"time_rate": station_session.time_rate(), "vsync": preferences.vsync_enabled,
		"fps_limit": preferences.fps_limit, "max_fps": Engine.max_fps, "resolution": str(get_viewport_rect().size),
		"window_size": str(window.size), "root_texture_size": root_texture_size,
		"root_texture_size_note": "ViewportTexture.get_size() reported value; not physical framebuffer proof (Godot #110922)",
		# Fixed legacy fields retain comparability with archived report metadata.
		"render_omit": "none",
		"mesh_backend": "triangle_array",
		"shape_factor": "shapes", "narrow_invalidation": false, "section_invalidation": true, "prepared_reuse": true, "retained_mesh_resources": false, "regional_geometry": true,
		"resolution_audit": {"requested": str(preferences.resolution()), "window_mode": int(window.mode),
			"content_scale_size": str(window.content_scale_size), "content_scale_factor": window.content_scale_factor,
			"content_scale_mode": int(window.content_scale_mode), "content_scale_aspect": int(window.content_scale_aspect),
			"root_visible_rect": str(viewport.get_visible_rect()), "root_stretch": str(viewport.get_stretch_transform()),
			"root_final": str(viewport.get_final_transform()), "root_screen": str(viewport.get_screen_transform()),
			"screen_size": str(DisplayServer.screen_get_size(window.current_screen)) if graphical else "unavailable",
			"screen_scale": DisplayServer.screen_get_scale(window.current_screen) if graphical else 0.0,
			"screen_dpi": DisplayServer.screen_get_dpi(window.current_screen) if graphical else 0},
		"vsync_reported": str(DisplayServer.window_get_vsync_mode()) if graphical else "unavailable",
		"rendering_method": RenderingServer.get_current_rendering_method() if graphical else "headless",
		"rendering_driver": RenderingServer.get_current_rendering_driver_name() if graphical else "headless",
		"gpu": RenderingServer.get_video_adapter_name() if graphical else "unavailable",
		"gpu_api": RenderingServer.get_video_adapter_api_version() if graphical else "unavailable",
		"gpu_driver_info": Array(OS.get_video_adapter_driver_info()) if graphical else [],
		"palette": preferences.palette, "embedded": Engine.is_embedded_in_editor(),
		"production_renderers": {"electrical": "native_prepared_shapes_regions", "service": "native_batched_regions", "distribution": "cached",
			"comms": "native_grouped_instruments_ordered_equipment", "network": "native_retained_backdrop_map", "remote_node": "native_retained_backdrop_context_map", "logistics": "native_retained_logical_infrastructure", "reclamation": "native_grouped_mimic_grouped_lamps"},
		"power_static_cache": false, "geometry_mode": _effective_geometry_mode("electrical"),
		"service_geometry_mode": _effective_geometry_mode("service"), "logistics_activity_preview": _logistics_activity_preview}

func _start_live_profile() -> void:
	_profile_capture = SimulationProfiler.new()
	_profile_metadata = ProfileReport.metadata()
	_profile_metadata.merge(_profile_environment())
	_profile_metadata["logistics_debug_preset"] = station_session.logistics_debug_preset()
	_profile_start_second = station_session.state.elapsed_seconds()
	_profile_start_us = Time.get_ticks_usec()
	_profile_frame_us = 0
	station_session.state.set_profiler(_profile_capture)
	set_process(true)
	page = "home"
	_render()

func _finish_live_profile() -> void:
	var duration := Time.get_ticks_usec() - _profile_start_us
	station_session.state.set_profiler(null)
	var measurements := _profile_capture.report()
	_profile_result = _profile_metadata.duplicate()
	_profile_result.merge({"mode": "interactive", "case": "live_session", "instrumented": true,
		"start_playable_second": _profile_start_second,
		"completed_seconds": station_session.state.elapsed_seconds() - _profile_start_second,
		"wall_us": duration, "work_us": measurements.exclusive_total_us,
		"solver_mode": "conditional",
		"correctness": "not checked (live gameplay)",
		"interrupted": false, "profile": measurements})
	_profile_capture = null
	_profile_feedback = "LIVE CAPTURE STOPPED / EXPORT FROM PROFILER"
	set_process(false)

# Shared unattended runner. Isolation uncaps; the logistics workload
# benchmark preserves the effective host frame cap and VSync.
func _start_graphics_isolation(allow_headless_for_test: bool = false, logistics_benchmark: bool = false, focused: bool = false, timing: bool = false) -> bool:
	if page != "settings" or not _debug_view_open or _profiler_open or _graphics_isolation != null or _profile_capture != null or _profile_benchmark.running or not station_session.logistics_debug_preset().is_empty():
		return false
	if DisplayServer.get_name() == "headless" and not allow_headless_for_test:
		return false
	_graphics_isolation_original = {"rate": station_session.time_rate(), "notice": _notice,
		"workspaces": _workspaces.duplicate(true), "resume": _resume_context.duplicate(true),
		"preview": _logistics_activity_preview, "pose_station": _warehouse_pose_station,
		"poses": _warehouse_last_poses, "routes": _warehouse_route_memory,
		"max_fps": Engine.max_fps, "graphics_uncapped": _graphics_uncapped}
	if not station_session.start_logistics_debug("graphics_isolation"):
		_graphics_isolation_original.clear()
		return false
	_graphics_isolation_baseline = station_session.state.export_state()
	station_session.set_time_rate(1)
	# Temporary process-global override for isolation only.
	if not logistics_benchmark and not timing:
		_graphics_uncapped = true
		Engine.max_fps = 0
	_graphics_isolation_environment = ProfileReport.metadata()
	_graphics_isolation_environment.merge(_profile_environment())
	_graphics_isolation_environment["original_max_fps"] = _graphics_isolation_original.max_fps
	_graphics_isolation = GraphicsIsolation.new(logistics_benchmark, focused, timing)
	_graphics_isolation_environment["fixture"] = {"scenario": "fresh station / per-case debug preset" if _graphics_isolation.logistics_benchmark else "fresh idle station", "initial_second": station_session.state.elapsed_seconds(),
		"epoch_unix": _graphics_isolation_baseline.get("epoch_unix", 0), "warmup_us": _graphics_isolation.warmup_us(),
		"sample_us": _graphics_isolation.sample_us(), "case_count": _graphics_isolation.case_count()}
	_graphics_isolation_start_us = Time.get_ticks_usec()
	_reset_loaded_workspaces()
	_begin_graphics_isolation_case()
	return _graphics_isolation != null

# Workload fixtures are disposable and rebuilt through the existing
# scenario transaction. Actual retrievals use the owner, not preview glyphs.
func _prepare_logistics_bench_case(current: Dictionary) -> bool:
	var preset: String = current.preset
	if station_session.logistics_debug_preset() != "graphics_isolation" or preset != "graphics_isolation":
		if not station_session.start_logistics_debug(preset):
			return false
	if preset == "graphics_isolation":
		return station_session.restore_graphics_isolation_fixture(_graphics_isolation_baseline)
	if preset in ["mixed", "material_fulfillment"]:
		var state := station_session.state
		if not state.electrical.set_generator_running_for_scenario("GT-03", true) or not state.electrical.set_connected("GT-03", true) or not state.electrical.set_feeder_priority("FDR-03", 1):
			return false
		if preset == "material_fulfillment":
			if not state.logistics.strand_drone_for_scenario("ID-01") or not state.logistics.strand_drone_for_scenario("ID-02"):
				return false
		state.refresh_communications_power()
		for target in ["ID-01", "ID-02"]:
			if state.logistics.request_retrieval(target, state.scenario_seconds(), state.logistics_allocation()).is_empty():
				return false
			state.refresh_communications_power()
	return true

func _begin_graphics_isolation_case() -> void:
	station_session.set_config_paused(true)
	var current: Dictionary = _graphics_isolation.current()
	var benchmark := _graphics_isolation.logistics_benchmark
	var focused := _graphics_isolation.logistics_isolation
	var restored := _prepare_logistics_bench_case(current) if benchmark else station_session.restore_graphics_isolation_fixture(_graphics_isolation_baseline)
	if not restored:
		_finish_graphics_isolation("FIXTURE SETUP FAILED: " + str(current.id))
		return
	if benchmark or focused:
		_reset_loaded_workspaces()
	if benchmark:
		_logistics_bench_start_observation = station_session.state.logistics_traffic_readings()
	page = current.page
	station_session.set_time_rate(int(current.get("rate", 1)))
	_notice = "%s %02d/%02d // ESC / RIGHT CLICK CANCEL" % ["LOGISTICS TIMING" if _graphics_isolation.logistics_timing else ("LOGISTICS BENCH" if benchmark else ("LOGISTICS ISOLATION" if focused else "GRAPHICS TEST")), _graphics_isolation.index + 1, _graphics_isolation.case_count()]
	_render()
	station_session.set_config_paused(current.frozen)
	_update_status()
	var rail_backend := ""
	var lettering_backend := ""
	var mimic_backend := ""
	var register_backend := ""
	if _logistics_page is ReclamationPage:
		mimic_backend = (_logistics_page as ReclamationPage).mimic_backend()
		register_backend = (_logistics_page as ReclamationPage).register_backend()
	if _logistics_page is WarehousePage:
		rail_backend = (_logistics_page as WarehousePage).rail_backend()
		lettering_backend = (_logistics_page as WarehousePage).lettering_backend()
	_graphics_isolation.begin(Time.get_ticks_usec(), rail_backend, lettering_backend, mimic_backend, register_backend)
	set_process(true)

# Attach the case-local capture only after warmup. No scope crosses a
# frame; callbacks resolve the current capture at their actual boundary.
func _sync_graphics_timing_capture() -> void:
	if _graphics_isolation != null and _graphics_isolation.logistics_timing:
		var capture := _graphics_isolation.sampling_profiler()
		if station_session.state.profiler != capture:
			station_session.state.set_profiler(capture)

func _tick_graphics_isolation() -> void:
	if str(get_window().size) != _graphics_isolation_environment.window_size or str(get_viewport_rect().size) != _graphics_isolation_environment.resolution:
		_finish_graphics_isolation("WINDOW SIZE CHANGED")
		return
	if DisplayServer.get_name() != "headless" and not Engine.is_embedded_in_editor() and not get_window().has_focus():
		_finish_graphics_isolation("WINDOW FOCUS LOST")
		return
	if not _graphics_isolation.tick(Time.get_ticks_usec(), station_session.state.elapsed_seconds(), get_viewport()):
		_sync_graphics_timing_capture()
		return
	if _graphics_isolation.logistics_timing:
		station_session.state.set_profiler(null)
	if _graphics_isolation.logistics_benchmark and not _graphics_isolation.rows.is_empty():
		var row: Dictionary = _graphics_isolation.rows[-1]
		row["fixture_start_observation"] = _logistics_bench_start_observation
		row["fixture_end_observation"] = station_session.state.logistics_traffic_readings()
	if not _graphics_isolation.error.is_empty():
		_finish_graphics_isolation(_graphics_isolation.error)
	elif _graphics_isolation.complete():
		_finish_graphics_isolation("")
	else:
		_begin_graphics_isolation_case()

func _finish_graphics_isolation(reason: String) -> void:
	if _graphics_isolation == null:
		return
	var original := _graphics_isolation_original
	var result := _graphics_isolation_environment.duplicate(true)
	var benchmark := _graphics_isolation.logistics_benchmark
	var focused := _graphics_isolation.logistics_isolation
	var timing := _graphics_isolation.logistics_timing
	if timing:
		station_session.state.set_profiler(null)
	result.merge({"mode": "logistics_timing" if timing else ("logistics_benchmark" if benchmark else ("logistics_isolation" if focused else "graphical_isolation")), "case": "logistics_scope_pairs" if timing else ("logistics_nominal_active" if benchmark else ("logistics_idle_paired" if focused else "logistics_presentation")), "instrumented": timing,
		"interrupted": not reason.is_empty(), "error": reason,
		"wall_us": Time.get_ticks_usec() - _graphics_isolation_start_us,
		"isolation": _graphics_isolation.rows.duplicate(true)})
	_graphics_isolation = null
	_graphics_isolation_baseline = {}
	_graphics_isolation_environment = {}
	_graphics_isolation_original = {}
	_logistics_bench_start_observation = {}
	_graphics_uncapped = original.graphics_uncapped
	Engine.max_fps = original.max_fps
	result["original_max_fps_restored"] = Engine.max_fps == int(original.max_fps)
	station_session.set_config_paused(true)
	var restored := station_session.end_logistics_debug()
	station_session.set_time_rate(original.rate)
	_reset_loaded_workspaces()
	_workspaces = original.workspaces
	_resume_context = original.resume
	_logistics_activity_preview = original.preview
	_warehouse_pose_station = original.pose_station
	_warehouse_last_poses = original.poses
	_warehouse_route_memory = original.routes
	_notice = original.notice
	result["original_station_restored"] = restored
	if not restored:
		result["interrupted"] = true
		result["error"] = "ORIGINAL STATION RESTORE FAILED"
	_profile_result = result
	_profile_feedback = ("LOGISTICS TIMING " if timing else ("LOGISTICS BENCHMARK " if benchmark else ("LOGISTICS ISOLATION " if focused else "GRAPHICAL ISOLATION "))) + ("COMPLETE" if not result.interrupted else "INTERRUPTED")
	# Headless smoke checks lifecycle only, not host rendering evidence.
	if DisplayServer.get_name() != "headless":
		var written := ProfileReport.write(result)
		if written.ok:
			_profile_directory = str(written.directory)
			_profile_feedback += " / SAVED " + str(written.path).get_file()
		else:
			_profile_feedback += " / EXPORT FAILED " + str(written.error)
	page = "settings"
	_debug_view_open = true
	_debug_workspace.category = "performance"
	_profiler_open = true
	set_process(false)
	_render()

func _process(_delta: float) -> void:
	if _graphics_isolation != null:
		_tick_graphics_isolation()
		return
	if _profile_capture != null:
		var now := Time.get_ticks_usec()
		if _profile_frame_us > 0:
			if _profile_capture.record_frame_gap(now - _profile_frame_us) and DisplayServer.get_name() != "headless":
				var viewport := get_viewport()
				_profile_capture.record_canvas_sample(
					viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
					viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS, Viewport.RENDER_INFO_OBJECTS_IN_FRAME),
					viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME))
		_profile_frame_us = now
	elif _profile_benchmark.running:
		_profile_benchmark.tick()
		if not _profile_benchmark.running:
			_finish_benchmark_profile()
		_update_profiler_page()

func _finish_benchmark_profile() -> void:
	_profile_result = _profile_benchmark.result.duplicate(true)
	_profile_result.merge(_profile_metadata)
	_profile_feedback = "BENCHMARK FINISHED / EXPORT RESULTS"
	set_process(false)

func _update_profiler_page() -> void:
	if not is_instance_valid(_profiler_page):
		return
	var progress := 0.0
	if _profile_benchmark.running and _profile_benchmark.target > 0:
		# Two separately labelled phases, each with its own progress.
		var count := _profile_benchmark.verified if _profile_benchmark.phase == "verify" else _profile_benchmark.done
		progress = 100.0 * count / _profile_benchmark.target
	elif not _profile_result.is_empty():
		progress = 100.0
	_profiler_page.update_view(_profile_benchmark.running, _profile_benchmark.status(), progress, _profile_result, _profile_feedback)

func _profiler_action(action: String, value: Variant) -> void:
	if page != "settings" or not _profiler_open:
		return
	if _profile_benchmark.running:
		if action in ["cancel", "back"]:
			_profile_benchmark.cancel()
			_finish_benchmark_profile()
			_update_profiler_page()
		return
	match action:
		"back":
			_profiler_open = false
			_render()
		"case":
			if value is String and value in ProfileWorkloads.CASES:
				_profile_case = value
				_render()
		"seconds":
			if value is int and value in [60, 600, 3600, 36000]:
				_profile_seconds = value
				_render()
		"instrumented":
			if value is bool:
				_profile_instrumented = value
				_render()
		"capture":
			_start_live_profile()
		"run":
			_profile_metadata = _profile_environment()
			_profile_feedback = ""
			if _profile_benchmark.start(_profile_case, _profile_seconds, _profile_instrumented):
				set_process(true)
			else:
				_finish_benchmark_profile()
			_update_profiler_page()
		"export":
			if not _profile_result.is_empty():
				var written := ProfileReport.write(_profile_result)
				if written.ok:
					_profile_directory = str(written.directory)
					_profile_feedback = "SAVED / " + str(written.path).get_file()
				else:
					_profile_feedback = "EXPORT FAILED / " + str(written.error)
				_update_profiler_page()
		"folder":
			var folder := ProfileReport.directory() if _profile_directory.is_empty() else _profile_directory
			var error := DirAccess.make_dir_recursive_absolute(folder)
			if error == OK:
				error = OS.shell_open(folder)
			_profile_feedback = "FOLDER OPEN REQUESTED" if error == OK else "OPEN FOLDER FAILED / " + error_string(error)
			_update_profiler_page()

func _session_view_data() -> Dictionary:
	if not _session_view_open:
		return {}
	return {"selected": _save_slot, "slots": _session_slots,
		"confirming": _session_confirmation, "feedback": _session_feedback, "failed": _session_failed}

func _clear_session_view() -> void:
	_session_view_open = false
	_session_confirmation = ""
	_session_slots.clear()
	_session_feedback = ""
	_session_failed = false
	_save_slot = 1

func _open_session_view() -> void:
	if page != "settings" or _quit_confirmation or _session_view_open or _debug_view_open or not station_session.logistics_debug_preset().is_empty():
		return
	_session_view_open = true
	_session_slots = _save_store.slot_register(station_session.save_scenario_id())
	_render()

func _cancel_session() -> void:
	if page != "settings" or not _session_view_open:
		return
	if not _session_confirmation.is_empty():
		_session_confirmation = ""
		_session_slots = _save_store.slot_register(station_session.save_scenario_id())
	else:
		_clear_session_view()
	_render()

func _request_session_operation(operation: String) -> void:
	if page != "settings" or not _session_view_open or not _session_confirmation.is_empty():
		return
	# Refresh the selected slot before offering a destructive confirmation.
	_session_slots = _save_store.slot_register(station_session.save_scenario_id())
	var info: Dictionary = _session_slots[_save_slot - 1]
	_session_feedback = ""
	if operation == "save":
		if info.status == "EMPTY":
			_execute_session_operation("save", info.identity)
			return
		_session_confirmation = "overwrite"
	elif operation == "load":
		if info.status == "AVAILABLE":
			_session_confirmation = "load"
		else:
			_session_failed = true
			_session_feedback = "LOAD UNAVAILABLE / " + str(info.get("error", "EMPTY SLOT"))
	_render()

func _confirm_session() -> void:
	if page != "settings" or not _session_view_open or _session_confirmation.is_empty():
		return
	var current := _save_store.slot_register(station_session.save_scenario_id())
	var previous: Dictionary = _session_slots[_save_slot - 1]
	var operation := _session_confirmation
	_session_confirmation = ""
	if current[_save_slot - 1] != previous:
		_session_slots = current
		_session_failed = true
		_session_feedback = "SLOT CHANGED — REVIEW BEFORE CONFIRMING AGAIN"
		_render()
		return
	_execute_session_operation(operation, previous.identity)

func _execute_session_operation(operation: String, expected_identity: Dictionary) -> void:
	var result: Dictionary
	if operation == "load":
		result = station_session.load_game(_save_slot, _save_store, expected_identity)
		if result.ok:
			_reset_loaded_workspaces()
	else:
		result = station_session.save_game(_save_slot, operation == "overwrite", _save_store, expected_identity)
	_session_failed = not result.ok
	_session_feedback = ("SLOT %02d / %s" % [_save_slot, "LOADED" if operation == "load" else "SAVED"]) if result.ok else "%s FAILED / %s" % ["LOAD" if operation == "load" else "SAVE", result.error]
	if result.ok and result.get("recovered", false):
		_session_feedback += " / RECOVERY COPY"
	if result.ok and result.get("backup_retained", false):
		_session_feedback += " / BACKUP RETAINED"
	_session_slots = _save_store.slot_register(station_session.save_scenario_id())
	_render()

func _refresh_save_slots() -> void:
	if page != "settings" or not _session_view_open or not _session_confirmation.is_empty():
		return
	_session_slots = _save_store.slot_register(station_session.save_scenario_id())
	_session_feedback = "SLOT REGISTER REFRESHED"
	_session_failed = false
	_render()

func _open_save_folder() -> void:
	if page != "settings" or not _session_view_open or not _session_confirmation.is_empty():
		return
	var error := _save_store.ensure_directory()
	if error == OK:
		error = OS.shell_open(_save_store.absolute_directory())
	_session_failed = error != OK
	_session_feedback = "SAVE FOLDER OPEN REQUESTED" if error == OK else "OPEN FOLDER FAILED / " + error_string(error)
	_render()

# Loaded world state does not inherit equipment selections or previews from
# the old session. CONFIG and application preferences remain in effect.
func _reset_loaded_workspaces() -> void:
	_maintenance_mode = false
	_logistics_activity_preview = false
	_data_position.clear()
	_data_view_id = ""
	_data_archive_view_id = ""
	_data_software_position = {}
	_workspaces.clear()
	_resume_context.clear()
	_rendered_page = ""
	_alert_selection = ""
	_overview_selection = ""
	_diagnostic_position.clear()
	_aux_inspection = ""
	_policy_inspection = ""
	_feeder_selections.clear()
	_distribution_target = ""
	_control_section = "geo"
	_control_selection = ""
	_communications_selection = ""
	_catalogue_selection = ""
	_catalogue_terminal = "SAT-01"
	_satellite_show_leo = true
	_network_kind = "node"
	_network_selection = "MERIDIAN"
	_network_pan = NetworkPage.NetworkMap.DEFAULT_PAN
	_remote_target = ""
	_remote_positions.clear()

func _select_palette(id: String) -> void:
	if page != "settings" or _quit_confirmation or _session_view_open or _debug_view_open or id not in Palettes.IDS or preferences.palette == id:
		return
	preferences.palette = id
	_save_and_render()

func _select_resolution(index: int) -> void:
	if page != "settings" or _quit_confirmation or _session_view_open or _debug_view_open or index < 0 or index >= Preferences.RESOLUTIONS.size() or preferences.resolution_index == index:
		return
	preferences.resolution_index = index
	_save_and_render()
	_apply_resolution()

func _select_keyboard(enabled: bool) -> void:
	if page != "settings" or _quit_confirmation or _session_view_open or _debug_view_open or preferences.keyboard_compatibility == enabled:
		return
	preferences.keyboard_compatibility = enabled
	_save_and_render()

func _select_rendering_preference(kind: String, value: Variant) -> void:
	if page != "settings" or _quit_confirmation or _session_view_open or _debug_view_open:
		return
	match kind:
		"vsync":
			if not value is bool or value == preferences.vsync_enabled:
				return
			preferences.vsync_enabled = value
		"fps_limit":
			if not value is int or value not in Preferences.FPS_LIMITS or value == preferences.fps_limit:
				return
			preferences.fps_limit = value
		"show_fps":
			if not value is bool or value == preferences.show_fps:
				return
			preferences.show_fps = value
		_:
			return
	_apply_rendering_preferences()
	_save_and_render()

func _apply_rendering_preferences() -> void:
	Engine.max_fps = 0 if _graphics_uncapped else preferences.fps_limit
	shell.set_fps_overlay_enabled(preferences.show_fps)
	_vsync_notice = ""
	if DisplayServer.get_name() == "headless":
		return
	if Engine.is_embedded_in_editor():
		_vsync_notice = "EDITOR EMBEDDED — VSYNC SAVED FOR STANDALONE"
		return
	var requested := DisplayServer.VSYNC_ENABLED if preferences.vsync_enabled else DisplayServer.VSYNC_DISABLED
	if DisplayServer.window_get_vsync_mode() != requested:
		DisplayServer.window_set_vsync_mode(requested)
	if DisplayServer.window_get_vsync_mode() != requested:
		_vsync_notice = "VSYNC REQUEST NOT SUPPORTED"

func _time_rate_available() -> bool:
	if _graphics_isolation != null or _profile_benchmark.running:
		return false
	if page == "settings":
		return not _quit_confirmation and not _session_view_open and not _debug_view_open
	return not station_session.is_config_paused()

func _select_time_rate(rate: int) -> void:
	if not _time_rate_available() or rate == station_session.time_rate():
		return
	if not station_session.set_time_rate(rate):
		return
	if page == "settings":
		# Keep CONFIG's existing speed selectors synchronized; remain paused.
		_render()
	else:
		# No navigation/rebuild or simulation publication on a live rate change.
		_update_status()
		if page == WarehousePage.SERVICE:
			_refresh_warehouse()
		elif page == ReclamationPage.SERVICE:
			_refresh_reclamation()

func _exit_config() -> void:
	if page == "settings" and not _quit_confirmation and not _session_view_open and not _debug_view_open:
		_navigate_parent()

func _request_quit() -> void:
	if page == "settings" and not _quit_confirmation and not _session_view_open and not _debug_view_open:
		_quit_confirmation = true
		_render()

func _cancel_quit() -> void:
	if page == "settings" and _quit_confirmation:
		_quit_confirmation = false
		_render()

func _confirm_quit() -> void:
	if page == "settings" and _quit_confirmation:
		get_tree().quit()

# Read the same station timestamp as MAIN. Coalesce non-time publications
# and refresh on render/session replacement even while CONFIG is paused.
func _refresh_station_clock() -> void:
	var source := station_session.state
	var state_id := source.get_instance_id()
	var second := source.scenario_seconds()
	if state_id == _footer_clock_state_id and second == _footer_clock_second:
		return
	_footer_clock_state_id = state_id
	_footer_clock_second = second
	shell.station_clock.set_datetime(source.station_datetime())

func _update_status() -> void:
	_refresh_station_clock()
	var time_caption := "PAUSED / %d×" % station_session.time_rate() if station_session.is_config_paused() else "TIME %d×" % station_session.time_rate()
	if not station_session.logistics_debug_preset().is_empty():
		time_caption = "TEST / " + time_caption
	if _graphics_isolation != null:
		time_caption = "TEST / GRAPHICS"
	shell.configure_time_rate(time_caption, station_session.time_rate(), _time_rate_available())
	var notices := PackedStringArray()
	# Reuse the zero-minimum notice area without moving controls or changing artwork.
	if not _baked_rendering_notice.is_empty() and _graphics_isolation == null and not _profile_benchmark.running and _profile_capture == null:
		notices.append(_baked_rendering_notice)
	for notice in [_vsync_notice, _notice, _resolution_notice]:
		if not notice.is_empty():
			notices.append(notice)
	shell.status.text = " | ".join(notices)

func _apply_resolution() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_resolution_generation += 1
	var generation := _resolution_generation
	var requested: Vector2i = preferences.resolution()
	# The editor owns the embedded OS window; do not request any native
	# window geometry or mode changes, including on startup.
	if Engine.is_embedded_in_editor():
		_resolution_notice = "EDITOR EMBEDDED — RESOLUTION SAVED FOR STANDALONE"
		_update_status()
		return
	var window := get_window()
	var screen := window.current_screen
	var native_size := DisplayServer.screen_get_size(screen)
	# A native-size selection uses fullscreen so the cyberdeck edge labels align
	# to the bezel. Smaller selections are windowed; larger ones fit visibly.
	if requested == native_size:
		window.mode = Window.MODE_FULLSCREEN
		_resolution_notice = ""
	else:
		window.mode = Window.MODE_WINDOWED
		await get_tree().process_frame
		if generation != _resolution_generation:
			return
		var usable := DisplayServer.screen_get_usable_rect(screen)
		var available := Vector2i(maxi(1, usable.size.x - 24), maxi(1, usable.size.y - 60))
		var scale := minf(1.0, minf(float(available.x) / requested.x, float(available.y) / requested.y))
		var actual := Vector2i(Vector2(requested) * scale)
		window.size = actual
		window.position = usable.position + (usable.size - window.size) / 2
		_resolution_notice = "WINDOW SIZE LIMITED BY DISPLAY" if window.size != requested else ""
	_apply_rendering_preferences()
	_update_status()

func _update_communications_slots() -> void:
	if not is_instance_valid(_communications):
		return
	_communications_selection = _communications.selected_id
	var commands := _side_commands(_communications.command_slots())
	if commands == _communications_commands and (_side_actions[7] in ["home", "communications", "communications_command"]):
		_sync_softkey_bindings()
		return
	_communications_commands = commands
	var captions: Array[String] = ["", "", "", "", "", "", "", "", "", ""]
	_side_actions = ["", "", "", "", "", "", "", "", "", ""]
	for slot in commands:
		_bind(captions, slot, commands[slot].caption, "communications_command")
	if not commands.has(7):
		_bind(captions, 7, "BACK", "communications" if page == "equipment" else "home")
	_configure_side_slots(captions)

func _dispatch_communications(slot: int) -> void:
	if not is_instance_valid(_communications) or not _communications_commands.has(slot):
		return
	var command: Dictionary = _communications_commands[slot]
	if command.action == "network":
		page = "network"
		_render()
	elif _communications is CommunicationsOverview and command.action == "cancel":
		(_communications as CommunicationsOverview).execute_command(command)

func _dispatch_equipment_pointer(command: Dictionary, source: CommunicationsPage) -> void:
	if page != "equipment" or not is_instance_valid(source) or source != _communications or not source.is_visible_in_tree() or command not in source.command_slots().values():
		return
	if command.action in ["hf_link", "vhf_link", "satellite"]:
		_communications_selection = command.target
		page = command.action
		_render()
		return
	source.show_result(station_session.communications_command(command.action, command.target))

func _dispatch_comms_pointer(command: Dictionary, source: CommunicationsOverview) -> void:
	if page != "communications" or not is_instance_valid(_communications) or source != _communications:
		return
	var result: Dictionary
	match command.domain:
		"navigation":
			var target: String = command.target
			var action: String = command.action
			if action == "network":
				page = "network"
				_render()
				return
			if action == "catalogue":
				_open_catalogue(target)
				return
			if (action in ["satellite","satellite_data"] and target in ["SAT-01","SAT-02"]) or (action == "hf_link" and target == "HF-01") or (action == "vhf_link" and target == "VHF-01" and station_session.state.vhf_link != null) or (action == "equipment" and not station_session.state.communications.equipment_reading(target).is_empty()):
				_communications_selection = target
				page = action
				_render()
			return
		"equipment":
			result = station_session.communications_command(command.action, command.target)
		"hf":
			result = station_session.terrestrial_command(command.target, command.action, command.value)
		"satellite":
			result = station_session.satellite_command(command.action, command.target, command.value)
		"data":
			result = station_session.satellite_data_command(command.action, command.target, command.value)
		_:
			return
	_communications.show_result(result)

func _update_hf_slots() -> void:
	if not is_instance_valid(_hf_link):
		return
	var commands := _side_commands(_hf_link.command_slots())
	if commands == _hf_commands and _side_actions[7] == ("hf_command" if commands.has(7) else "communications"):
		_sync_softkey_bindings()
		return
	_hf_commands = commands
	var captions: Array[String] = ["", "", "", "", "", "", "", "", "", ""]
	_side_actions = ["", "", "", "", "", "", "", "", "", ""]
	for slot in commands:
		_bind(captions, slot, commands[slot].caption, "hf_command")
	if not commands.has(7):
		_bind(captions, 7, "BACK", "communications")
	_configure_side_slots(captions)

func _dispatch_hf(slot: int) -> void:
	if not is_instance_valid(_hf_link) or not _hf_commands.has(slot):
		return
	_hf_link.execute_command(_hf_commands[slot])

func _hf_pointer_command(command: Dictionary, source: HFLinkPage) -> void:
	if page not in ["hf_link","vhf_link"] or not is_instance_valid(_hf_link) or source != _hf_link or not source._choice_key.is_empty():
		return
	var result := station_session.terrestrial_command(source.radio_id,command.action, command.value)
	_hf_link.show_result(result)

func _hf_overview_requested(source: HFLinkPage) -> void:
	if page not in ["hf_link","vhf_link"] or not is_instance_valid(_hf_link) or source != _hf_link:
		return
	_communications_selection = source.radio_id
	page = "communications"
	_render()

func _update_satellite_slots() -> void:
	if not is_instance_valid(_satellite):
		return
	var commands := _side_commands(_satellite.command_slots())
	if commands == _satellite_commands and _side_actions[7] == ("satellite_command" if commands.has(7) else "communications"):
		return
	_satellite_commands = commands
	var captions: Array[String] = ["", "", "", "", "", "", "", "", "", ""]
	_side_actions = ["", "", "", "", "", "", "", "", "", ""]
	for slot in commands:
		_bind(captions, slot, commands[slot].caption, "satellite_command")
	if not commands.has(7):
		_bind(captions, 7, "BACK", "communications")
	_configure_side_slots(captions)

func _dispatch_satellite(slot: int) -> void:
	if not is_instance_valid(_satellite) or not _satellite_commands.has(slot):
		return
	var command: Dictionary = _satellite_commands[slot]
	if command.action in ["data", "catalogue"]:
		_navigate_satellite_instrument("satellite_data" if command.action == "data" else "catalogue",_satellite.terminal_id,_satellite)
		return
	_satellite.execute_command(command)

# Antenna control jumps change presentation context only. The render path
# cancels previews and invalidates held bindings before detaching the page.
func _navigate_antenna_control(id: String, source: Control) -> void:
	if not ((page == "satellite" and source == _satellite) or (page == "satellite_data" and source == _satellite_data) or (page == "catalogue" and source == _catalogue) or (page in ["hf_link","vhf_link"] and source == _hf_link)):
		return
	var destination := ""
	match id:
		"SAT-01", "SAT-02":
			destination = "satellite"
		"HF-01", "VHF-01":
			if station_session.state.terrestrial_radio(id) == null:
				return
			destination = "hf_link" if id == "HF-01" else "vhf_link"
		_:
			return
	if page == destination and _communications_selection == id:
		return
	_communications_selection = id
	page = destination
	_render()

func _navigate_satellite_instrument(instrument: String, id: String, source: Control) -> void:
	if not ((page == "satellite" and source == _satellite) or (page == "satellite_data" and source == _satellite_data)):
		return
	if (page == "satellite" and instrument == "satellite" and id in ["SAT-01","SAT-02"]) or (instrument == "hf_link" and id == "HF-01") or (instrument == "vhf_link" and id == "VHF-01"):
		_navigate_antenna_control(id,source)
		return
	if instrument not in ["communications","satellite","satellite_data","catalogue"] or id not in ["SAT-01","SAT-02"]:
		return
	if instrument == "catalogue":
		_open_catalogue(id)
		return
	if page == instrument and id == _communications_selection:
		return
	_communications_selection = id
	page = instrument
	_render()

func _satellite_pointer_command(command: Dictionary, source: SatellitePage) -> void:
	if page != "satellite" or not is_instance_valid(_satellite) or source != _satellite or source._preview_active():
		return
	var result: Dictionary
	if command.action in ["rack", "connect", "disconnect"]:
		result = station_session.satellite_data_command(command.action, _satellite.terminal_id, command.value)
	else:
		result = station_session.satellite_command(command.action, _satellite.terminal_id, command.value)
	_satellite.show_result(result)

func _update_satellite_data_slots() -> void:
	if not is_instance_valid(_satellite_data):
		return
	var commands := _side_commands(_satellite_data.command_slots())
	if commands == _satellite_data_commands and _side_actions[7] == ("satellite_data_command" if commands.has(7) else "satellite"):
		return
	_satellite_data_commands = commands
	var captions: Array[String] = ["", "", "", "", "", "", "", "", "", ""]
	_side_actions = ["", "", "", "", "", "", "", "", "", ""]
	for slot in commands:
		_bind(captions, slot, commands[slot].caption, "satellite_data_command")
	if not commands.has(7):
		_bind(captions, 7, "BACK", "satellite")
	_configure_side_slots(captions)

func _dispatch_satellite_data(slot: int) -> void:
	if not is_instance_valid(_satellite_data) or not _satellite_data_commands.has(slot):
		return
	_satellite_data.execute_command(_satellite_data_commands[slot])

func _satellite_data_pointer_command(command: Dictionary, source: SatelliteDataPage) -> void:
	if page != "satellite_data" or not is_instance_valid(_satellite_data) or source != _satellite_data or source._rack_preview:
		return
	var result := station_session.satellite_data_command(command.action, _satellite_data.terminal_id, command.value)
	_satellite_data.show_result(result)

func _update_network_slots() -> void:
	if not is_instance_valid(_network):
		return
	_network_kind = _network.selection_kind
	_network_selection = _network.selected_id
	_network_pan = _network._map.pan
	var commands := _network.command_slots()
	if commands == _network_commands and _side_actions[7] == ("network_command" if commands.has(7) else "communications"):
		_sync_softkey_bindings()
		return
	_network_commands = commands
	var captions: Array[String] = ["", "", "", "", "", "", "", "", "", ""]
	_side_actions = ["", "", "", "", "", "", "", "", "", ""]
	for slot in commands:
		_bind(captions,slot,commands[slot].caption,"network_command")
	if not commands.has(7):
		_bind(captions,7,"BACK","communications")
	_configure_side_slots(captions)

func _cancel_network_preview() -> bool:
	# During explicit navigation, page may already contain the destination;
	# the outgoing map is still alive until _render_page detaches it.
	if not is_instance_valid(_network):
		return false
	# Refresh the exact command descriptor before dispatch so the same
	# validation/identity rules apply as they do to a visible map command.
	_update_network_slots()
	if not _network_commands.has(7):
		return false
	var action: String = _network_commands[7].get("action", "")
	if action not in ["clear", "clear_choice", "cancel_upload"]:
		return false
	_dispatch_network(7)
	return true

func _dispatch_network_pointer(slot: int, source: NetworkPage) -> void:
	if page == "network" and source == _network and is_instance_valid(source):
		_dispatch_network(slot)

func _dispatch_network(slot: int) -> void:
	if not is_instance_valid(_network) or not _network_commands.has(slot):
		return
	var command: Dictionary = _network_commands[slot]
	match command.action:
		"open_node":
			_open_remote_node(command.target, _network)
		"prev", "next":
			_network.cycle_selection(-1 if command.action == "prev" else 1)
		"kind":
			_network.cycle_kind()
		"start", "build_node", "manage_edge", "add_hop", "undo", "clear", "clear_choice":
			_network.selection_action(command.action)
		"submit":
			var result := station_session.network_chain_submit(command.preview)
			if result.accepted:
				_network.selection_action("submitted")
			_network.show_result(result)
		"open_upload":
			_network.open_upload_preview(command.preview)
		"cancel_upload":
			_network.cancel_upload_preview()
		"confirm_upload":
			var preview: Dictionary = command.preview.duplicate(true)
			_network.cancel_upload_preview()
			_network.show_result(station_session.confirm_weather_upload(preview))
		"cancel_chain":
			_network.show_result(station_session.network_chain_cancel(command.target, command.id))
		"bridge_disable", "bridge_remove":
			_network.show_result(station_session.network_bridge_command(command.target, command.action == "bridge_remove"))
		_:
			var result := station_session.network_command(command.action,command.target,command.get("value",""))
			_network.show_result(result)

func _open_remote_node(id: String, source: NetworkPage) -> void:
	if page != "network" or source != _network or source.has_preview() or not station_session.state.network.known_remote_node(id):
		return
	_network_kind = source.selection_kind
	_network_selection = source.selected_id
	_network_pan = source._map.pan
	_remote_target = id
	page = "remote_node"
	_render()
	if is_instance_valid(_remote_node):
		_remote_node.initial_discovery()

# Context-only reuse of the real map: no construction register, commands,
# input capture or mutation of the parent map's remembered pan.
func _focus_remote_map() -> void:
	if not is_instance_valid(_remote_map) or _remote_map.snapshot.is_empty() or _remote_map.size.y <= 0.0:
		return
	if _remote_map.snapshot.nodes.has(_remote_target) and _remote_map.snapshot.nodes[_remote_target].definition.kind != "ORBITAL":
		var point := _remote_map.ground_point(_remote_target)
		_remote_map.set_pan(_remote_map.pan + point.x - _remote_map.visible_extent().x * 0.5)
	_remote_map_focused = true

func _refresh_remote_map() -> void:
	if not is_instance_valid(_remote_map):
		return
	var capture := station_session.state.profiler
	if capture != null:
		capture.begin_scope("ui.remote_map")
	var now := station_session.state.scenario_seconds()
	var contacts = station_session.state.satellites.contacts
	var reading := station_session.state.network.map_readings()
	if capture != null:
		capture.begin_scope("ui.network_predictions")
	var current: Array[Dictionary] = contacts.timing_predictions(now)
	var earlier: Array[Dictionary] = contacts.timing_predictions(now - 60)
	if capture != null:
		capture.end_scope()
	_remote_map.refresh(reading, current, "node", _remote_target, earlier)
	if not _remote_map_focused:
		_focus_remote_map()
	_remote_map.refresh_traffic(station_session.state.network.route_traffic(), station_session.state.communications_traffic())
	if capture != null:
		capture.end_scope()

func _refresh_remote_node() -> void:
	if not is_instance_valid(_remote_node):
		return
	var capture := station_session.state.profiler
	if capture != null:
		capture.begin_scope("ui.remote_terminal")
	var snapshot := station_session.state.network.remote_node_reading(_remote_node.target, _remote_node.expanded_log)
	if snapshot.is_empty():
		if capture != null:
			capture.end_scope()
		# Known-catalogue withdrawal invalidates this workspace.
		_remote_target = ""
		page = "network"
		_render()
		return
	var possessed := {}
	for entry in snapshot.observations.get("INDEX", {}).get("data", {}).get("entries", []):
		if station_session.state.archive.contains(entry.id):
			possessed[entry.id] = true
	var upload := station_session.weather_upload_preview(_remote_node.target) if snapshot.node.definition.kind == "WEATHER" else {}
	_remote_node.refresh(snapshot, possessed, upload, station_session.state.archive.upload_ram(station_session.state.scenario_seconds()))
	_update_remote_slots()
	if capture != null:
		capture.end_scope()

func _update_remote_slots() -> void:
	if page == "remote_node" and is_instance_valid(_remote_node) and _side_actions[7] != "remote_back":
		_set_back_slot("remote_back")

func _remote_pointer_command(command: Dictionary, source: RemoteNodePage) -> void:
	if page != "remote_node" or source != _remote_node or command.target != source.target:
		return
	var result: Dictionary
	if command.action == "query":
		result = station_session.network_command("query", command.target)
	elif command.action == "confirm_upload":
		result = station_session.confirm_weather_upload(command.preview)
	else:
		result = station_session.remote_command(command.action, command.target, command.content, command.job_id)
	if source == _remote_node:
		source.show_result(result)
		_refresh_remote_node()

func _remote_view_local(id: String, source: RemoteNodePage) -> void:
	if page != "remote_node" or source != _remote_node or not station_session.state.archive.contains(id):
		return
	_open_local_record(id)

func _open_local_record(id: String) -> void:
	# Explicit jump from a remote node or a cassette. DATA retains its fixed BACK parent.
	var record: Dictionary = station_session.state.archive.record(id)
	_data_position["category"] = record.category
	_data_position["pane"] = "library"
	_data_position["library_id"] = id
	_data_position["library_page"] = 0
	_data_position["scroll"] = 0
	_data_position["browser_scroll"] = 0
	_data_position["expanded"] = false
	_data_view_id = id
	if not station_session.open_archive_record(id):
		return
	page = "data_record"
	_render()

func _open_catalogue(terminal: String = "") -> void:
	if terminal in ["SAT-01", "SAT-02"]:
		_catalogue_terminal = terminal
		_communications_selection = terminal
		var unit: Dictionary = station_session.state.satellites.readings(station_session.state.scenario_seconds()).units[terminal]
		if not unit.target.is_empty():
			_catalogue_selection = unit.target
	page = "catalogue"
	_render()

func _update_catalogue_slots() -> void:
	if page != "catalogue" or not is_instance_valid(_catalogue):
		return
	_catalogue_selection = _catalogue.selected_id
	_catalogue_terminal = _catalogue.terminal_id
	if _side_actions[7] != "communications":
		_set_back_slot("communications")

func _catalogue_assign(terminal: String, target: String, source: CataloguePage) -> void:
	if page != "catalogue" or source != _catalogue or target != source.selected_id:
		return
	var result := station_session.satellite_command("target", terminal, target)
	source.show_result(result)

func _catalogue_overview(source: CataloguePage) -> void:
	if page == "catalogue" and source == _catalogue:
		page = "communications"
		_render()

func _catalogue_control(terminal: String, source: CataloguePage, instrument: String = "satellite") -> void:
	if page == "catalogue" and source == _catalogue and terminal in ["SAT-01", "SAT-02"] and instrument in ["satellite", "satellite_data"]:
		_communications_selection = terminal
		page = instrument
		_render()
