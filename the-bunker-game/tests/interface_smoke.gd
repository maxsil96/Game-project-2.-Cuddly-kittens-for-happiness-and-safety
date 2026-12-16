extends SceneTree
const ReclamationInstrument = preload("res://ui/reclamation_page.gd")
const TimingFixture = preload("res://tests/orbital_timing_fixture.gd")
const Keys = preload("res://ui/mfd_keys.gd")
const Preferences = preload("res://ui/preferences.gd")
const Palettes = preload("res://ui/palettes.gd")
const Scene = preload("res://main.tscn")
const Shell = preload("res://ui/mfd_shell.gd")
const ConfigurationPage = preload("res://ui/configuration_page.gd")
const Alerts = preload("res://simulation/station_alerts.gd")
const CommsConditions = preload("res://simulation/communications/communications_conditions.gd")
const CompactCap = preload("res://ui/instrumentation/compact_instrument_button.gd")
const TactileKey = preload("res://ui/instrumentation/instrument_softkey.gd")
const ShellProfile = preload("res://ui/instrumentation/shell_baked_profile.gd")
const DataBakeProfile = preload("res://ui/instrumentation/data_baked_profile.gd")
const DataBakeDiagnostic = preload("res://tests/data_bake_diagnostic.gd")
const DataCompactProbe = preload("res://tests/data_compact_bake_probe.gd")
const DataCompactProfile = preload("res://ui/instrumentation/data_compact_profile.gd")
const DataCompactVerify = preload("res://tests/data_compact_bake_verify.gd")
const DataBakeAcceptance = preload("res://tests/data_bake_acceptance.gd")
# Compile the graphical SAT diagnostic in CI without executing GPU capture.
const SatCompactBakeDiagnostic = preload("res://tests/sat_compact_bake_diagnostic.gd")
const SatStaticBakeDiagnostic = preload("res://tests/sat_static_bake_diagnostic.gd")
const SatStaticProfile = preload("res://ui/instrumentation/sat_static_profile.gd")
const SatDetailBakeDiagnostic = preload("res://tests/sat_detail_bake_diagnostic.gd")
const CommsStaticBakeDiagnostic = preload("res://tests/comms_static_bake_diagnostic.gd")
const SatDetailProfile = preload("res://ui/instrumentation/sat_detail_profile.gd")
const InstrumentDraw = preload("res://ui/instrumentation/instrument_draw.gd")
const State = preload("res://simulation/station_state.gd")
const Session = preload("res://simulation/station_session.gd")
const SaveStore = preload("res://persistence/save_store.gd")
const Diagram = preload("res://ui/station_link_diagram.gd")
const NetworkPage = preload("res://ui/network_page.gd")
const UploadConfirmation = preload("res://ui/instrumentation/upload_confirmation.gd")
const Profiler = preload("res://simulation/debug/simulation_profiler.gd")
const ProfileWorkloads = preload("res://simulation/debug/profile_workloads.gd")
const SharedGraphicsCompare = preload("res://tests/shared_graphics_compare.gd")
const RetainedBacking = preload("res://ui/instrumentation/retained_backing.gd")
const ProductionBackingFixture = preload("res://tests/comms_backing_production.gd")
const GraphicsIsolation = preload("res://simulation/debug/graphics_isolation.gd")
const ProfileReport = preload("res://simulation/debug/profile_report.gd")
const Overview = preload("res://ui/station_overview.gd")
const ElectricalOverview = preload("res://ui/electrical_overview.gd")
const PreparedStroke = preload("res://ui/prepared_stroke.gd")
const GaugeBatch = preload("res://ui/gauge_batch.gd")
const StrokeBatch = preload("res://ui/stroke_batch.gd")
const MaintenanceObservations = preload("res://simulation/electrical/maintenance_observations.gd")
const LogisticsPage = preload("res://ui/logistics_page.gd")
const DataAlignmentPage = preload("res://ui/data_page.gd")
const SatelliteAlignmentPage = preload("res://ui/satellite_page.gd")
const HFAlignmentPage = preload("res://ui/hf_link_page.gd")
const ServiceCenterPage = preload("res://ui/service_center_page.gd")
const WarehousePage = preload("res://ui/warehouse_page.gd")
const WarehouseRails = preload("res://ui/warehouse_rail_topology.gd")
const WarehouseVisual = preload("res://ui/warehouse_visual_routes.gd")
const Logistics = preload("res://simulation/logistics/logistics_system.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

# Source-level regression: native hover popup paths must not be reintroduced
# by dynamic refreshes or custom Control implementations. ItemList's
# automatic fallback is checked against actual diagnostic rows below.
func _check_no_hover_tooltip_sources() -> void:
	var directory := DirAccess.open("res://ui")
	check(directory != null, "Tooltip policy can inspect production UI sources")
	if directory == null:
		return
	var paths := PackedStringArray(["res://main.tscn"])
	for filename in directory.get_files():
		if filename.ends_with(".gd") or filename.ends_with(".tscn"):
			paths.append("res://ui/" + filename)
	for path in paths:
		var source := FileAccess.get_file_as_string(path)
		check(not source.is_empty(), "Tooltip policy reads " + path)
		for forbidden in ["tooltip_text", "_get_tooltip(", "_make_custom_tooltip(", "set_item_tooltip(", "set_tooltip("]:
			check(not source.contains(forbidden), "No floating tooltip source: " + path + " / " + forbidden)

func _run() -> void:
	await _test_retained_backing_lifecycle()
	await _test_electrical_retained_backing()
	await _test_electrical_backing_workload_setup()
	var production_plan := ProductionBackingFixture.plan()
	check(production_plan.size() == 12, "Production backing fixture covers twelve free-running treatments")
	for i in range(production_plan.size()/2):
		var first: Dictionary = production_plan[i]
		var last: Dictionary = production_plan[production_plan.size()-1-i]
		check(first.mode == last.mode and first.rate == last.rate and first.workload == last.workload and first.repeat == 1 and last.repeat == 2, "Production backing plan reverses matched treatments")
	# Retained reports use their measured fixture and whole/root/child counters,
	# not the historical shared-shell duration/draw/primitive template.
	var bank_summary := ProfileReport.summary({"mode":"shared_graphics_compare","protocol":"comms-retained-bank-policy-v1",
		"fixture":{"case_count":8,"warmup_us":0,"sample_us":5000000},
		"comparisons":[{"page":"communications","workload":"traffic1","treatment":"D","backing_mode":"C","repeat":1,"frozen":false,"mean_fps":42.0,
			"p50_us":20000,"p95_us":30000,"p99_us":60000,"max_gap_us":100000,"advanced_seconds":5,"publications":9,"canvas_samples":1,
			"root_draws_mean":276.0,"child_draws_mean":0.0,"whole_draws_mean":276.0}]})
	check(bank_summary.contains("8 planned cases; 0.0 s warmup / 5.0 s sample") and bank_summary.contains("communications/traffic1/D") and bank_summary.contains("276.0 / 0.0 / 276.0") and not bank_summary.contains("10 s measurement"), "Retained TXT reports actual fixture, treatment and sampled draws")
	check(SatCompactBakeDiagnostic.CONTEXTS.size() == 6, "SAT compact generation and verification diagnostic compiles with six real contexts")
	check(SatStaticBakeDiagnostic.CONTEXTS.size() == 6 and SatStaticProfile.ROLES.size() == 7 and SatStaticProfile.GROUPS.size() == 3, "SAT static generation and verification compile; seven regions and three independent native owners")
	var detail_regions := 0
	for role in SatDetailProfile.ROLES:
		detail_regions += SatDetailProfile.states(role).size()
	check(SatDetailBakeDiagnostic.CONTEXTS.size() == 6 and SatDetailProfile.ROLES.size() == 16 and detail_regions == 36, "SAT detail diagnostic compiles with sixteen roles and thirty-six finite skins")
	var study := preload("res://workshops/comms_study.gd").OverviewStudy.new()
	study.size = Vector2(960, 450)
	root.add_child(study)
	for palette in Palettes.IDS:
		study.set_palette(palette)
		for variant in range(5):
			study.set_variant(variant)
			for fixture in range(4):
				study.set_fixture(fixture)
				check(study.geometry_issues().is_empty(), "COMMS workshop non-overlapping caps / %s / %d / %d: %s" % [palette, variant, fixture, str(study.geometry_issues())])
				await process_frame
	study.free()
	var sat_study := preload("res://workshops/sat_ctrl_study.gd").ControlStudy.new()
	sat_study.size = Vector2(960,450)
	root.add_child(sat_study)
	for palette in Palettes.IDS:
		sat_study.set_palette(palette)
		for fixture in range(sat_study.FIXTURES.size()):
			sat_study.set_fixture(fixture)
			for terminal in range(2):
				sat_study.set_terminal(terminal)
				for symbol in range(4):
					sat_study.set_symbol(symbol)
					await process_frame
					check(sat_study.sky.symbol == symbol,"SAT CTRL pointing glyph variant applied")
				await process_frame
				check(sat_study.sky.size.y > 320 and sat_study.PLOT.position.y == sat_study.PATH.position.y and sat_study.PATH.position.x == sat_study.CONTACTS.position.x,"SAT CTRL expanded sky and compact right-side path")
				check(sat_study.contact_rows.size() == (2 if fixture == 3 else 5),"SAT CTRL flat register shows compatible contact rows")
				var selected_row: Button = sat_study.contact_rows[0]
				check(selected_row.get_theme_stylebox("disabled").bg_color == Palettes.color(palette,"active_bg") and selected_row.get_theme_stylebox("disabled").border_color == Palettes.color(palette,"accent"),"Configured contact remains highlighted even when inhibited")
				check(sat_study.geometry_issues().is_empty(),"SAT CTRL workshop geometry / %s / %d / %d: %s" % [palette,fixture,terminal,str(sat_study.geometry_issues())])
				if fixture == 0:
					sat_study._choose_contact("LEO-004")
					check(sat_study.candidate == "LEO-004" and sat_study.target == "LEO-017","SAT CTRL synthetic preview retains configured contact")
					check(sat_study.contact_rows[0].get_theme_stylebox("normal").bg_color == Palettes.color(palette,"active_bg") and sat_study.contact_rows[1].get_theme_stylebox("normal").border_color == Palettes.color(palette,"accent") and sat_study.contact_rows[1].get_theme_stylebox("normal").bg_color != Palettes.color(palette,"active_bg"),"Configured fill and pending outline remain distinct")
					sat_study._cancel()
					sat_study._open_rack()
					await process_frame
					check(sat_study.rack_preview and sat_study.geometry_issues().is_empty(),"SAT CTRL synthetic rack preview clears other caps")
					sat_study._cancel()
	sat_study.free()
	check(DataBakeProfile.state_id(false, false) == "normal" and DataBakeProfile.state_id(true, false) == "highlighted" and DataBakeProfile.state_id(false, true) == "pressed" and DataBakeProfile.state_id(true, true) == "highlighted_pressed", "DATA independent cartridge skin states")
	check(not DataBakeProfile.regions_valid({}, Vector2i(128, 128), Vector2i(1024, 600)), "DATA rejects incomplete atlas inventory")
	check(not DataBakeDiagnostic.same_geometry({}, {}), "DATA rejects missing layout inventory")
	check(DataCompactProbe.ROLES.size() == 8 and DataCompactProbe.MODES.size() == 5, "DATA compact feasibility bank stays bounded")
	check(DataCompactProfile.roles_for_reader(false).size() == 6 and DataCompactProfile.roles_for_reader(true).size() == 7 and not DataCompactProfile.regions_valid({}, Vector2i(128, 128), Vector2i(1024, 600)), "DATA compact context and incomplete profile validation")
	check(DataBakeDiagnostic.compact_prefix_invariant(Vector2(94, 23), "amber", "ARCHIVE", 11, true) and DataBakeDiagnostic.compact_prefix_invariant(Vector2(52, 23), "amber", "OPEN", 11, false), "DATA compact cap prefix independent of native lamp/focus")
	var bake_pool = preload("res://ui/presentation_resources.gd").new()
	var missing_timing := {}
	check(bake_pool.acquire_data_cartridge_profile("unsupported_test_driver", Vector2i(1, 1), "amber", missing_timing) == null and not bake_pool._data_cartridge_hashes_checked and not missing_timing.has("hash_us"), "Missing DATA profile avoids source hashing")
	var source_identity: Dictionary = bake_pool._data_cartridge_source_hashes()
	check(not source_identity.is_empty() and source_identity == DataBakeProfile.source_hashes() and is_same(source_identity, bake_pool._data_cartridge_source_hashes()), "DATA application pool retains source identity, not an atlas")
	var identity = preload("res://ui/instrumentation/data_bake_identity.gd")
	var compact_identity := DataCompactProfile.source_hashes()
	var sealed := {"schema":identity.SCHEMA,"cartridges":source_identity,"compact":compact_identity}
	var roundtrip = JSON.parse_string(JSON.stringify(sealed))
	check(identity.unpack(DataBakeProfile.SOURCES,"cartridges",roundtrip) == source_identity and identity.unpack(DataCompactProfile.SOURCES,"compact",roundtrip) == compact_identity, "DATA exported identity roundtrip retains exact source hashes")
	check(identity.unpack(DataBakeProfile.SOURCES,"cartridges",{}).is_empty() and identity.unpack(DataCompactProfile.SOURCES,"compact",{"schema":1,"compact":source_identity}).is_empty(), "DATA rejects absent and wrong-bank export identity")
	var damaged: Dictionary = sealed.duplicate(true)
	damaged.cartridges[DataBakeProfile.SOURCES[0]] = "invalid"
	check(identity.unpack(DataBakeProfile.SOURCES,"cartridges",damaged).is_empty(), "DATA rejects malformed export digest")
	# Development may intentionally invalidate offline profiles while iterating
	# on native artwork. Verify rejection, not mandatory regeneration.
	for palette in Palettes.IDS:
		for bank in [DataBakeProfile, DataCompactProfile]:
			var path: String = bank.profile_path("opengl3_angle", Vector2i(1366,768), palette)
			if not ResourceLoader.exists(path):
				continue
			var descriptor := ResourceLoader.load(path) as Resource
			check(descriptor != null, "DATA committed profile descriptor readable: "+path)
			if descriptor == null:
				continue
			var same_identity: bool = descriptor.get_meta("sources", {}) == bank.source_hashes()
			var candidate: Resource = bank.load_profile("opengl3_angle", Vector2i(1366,768), palette)
			check((candidate != null) == same_identity, "DATA accepts current and rejects stale profile: "+path)
	_check_no_hover_tooltip_sources()
	await preload("res://tests/instrumentation_checks.gd").run(self, check)
	var native = [KEY_F15, KEY_F16, KEY_F17, KEY_F18, KEY_F19, KEY_F20, KEY_F21, KEY_F24, KEY_F23, KEY_F22]
	var regular = [KEY_F1, KEY_F2, KEY_F3, KEY_F4, KEY_F5, KEY_F6, KEY_F7, KEY_F8, KEY_F9, KEY_F10]
	for slot in range(10):
		check(Keys.slot_for(native[slot], false) == slot, "Native mapping")
		check(Keys.slot_for(native[slot], true) == slot, "Native mapping in compatibility mode")
		check(Keys.slot_for(regular[slot], true) == slot, "Regular mapping")
		check(Keys.slot_for(regular[slot], false) == -1, "Regular alias disabled")
		check(Keys.caption_for(slot, true) == Keys.COMPAT_NAMES[slot], "Alias caption follows enabled preference")
		check(Keys.caption_for(slot, false) == Keys.NATIVE_NAMES[slot], "Native caption follows disabled preference")
	check(Keys.slot_for(KEY_A, true) == -1, "Unrelated key")
	var path := "user://interface_test_%d.cfg" % OS.get_process_id()
	var prefs = Preferences.new(path)
	check(prefs.resolution() == Vector2i(1024,600), "Default size")
	check(prefs.vsync_enabled and prefs.fps_limit == 60 and not prefs.show_fps, "Default rendering preferences")
	for i in range(3):
		prefs.cycle_resolution()
	check(prefs.resolution_index == 0, "Resolution cycles")
	for i in range(4):
		prefs.cycle_palette()
	check(prefs.palette == "amber", "Palette cycles")
	prefs.palette = "avionics_white"
	prefs.resolution_index = 2
	prefs.keyboard_compatibility = false
	prefs.vsync_enabled = false
	prefs.fps_limit = 90
	prefs.show_fps = true
	check(prefs.save_settings() == OK, "Save settings")
	var loaded = Preferences.new(path)
	check(loaded.load_settings() == OK, "Load settings")
	check(loaded.palette == prefs.palette and loaded.resolution_index == 2 and not loaded.keyboard_compatibility, "Round trip")
	check(not loaded.vsync_enabled and loaded.fps_limit == 90 and loaded.show_fps, "Rendering preference round trip")
	var legacy := ConfigFile.new()
	legacy.set_value("interface", "palette", "amber")
	check(legacy.save(path) == OK and loaded.load_settings() == OK, "Legacy preferences load")
	check(loaded.vsync_enabled and loaded.fps_limit == 60 and not loaded.show_fps, "Missing rendering keys use defaults")
	var broken := ConfigFile.new()
	broken.set_value("interface", "palette", "unknown")
	broken.set_value("interface", "resolution_index", 99)
	broken.set_value("interface", "keyboard_compatibility", "invalid")
	broken.set_value("interface", "vsync_enabled", "invalid")
	broken.set_value("interface", "fps_limit", 45)
	broken.set_value("interface", "show_fps", 1)
	check(broken.save(path) == OK, "Write malformed values")
	check(loaded.load_settings() == OK, "Load malformed values")
	check(loaded.palette == "amber" and loaded.resolution_index == 0 and loaded.keyboard_compatibility, "Invalid values fallback")
	check(loaded.vsync_enabled and loaded.fps_limit == 60 and not loaded.show_fps, "Invalid rendering values fallback")
	for id in Palettes.IDS:
		check(Palettes.make_theme(id) != null, "Palette theme")
	await _test_compact_shell_layout()
	await _test_execution_indicator()
	await _test_footer_time_toggle()
	await _test_footer_station_clock()
	await _test_configuration_layout()
	await _test_baked_debug_switch()
	_test_prepared_strokes()
	_test_mixed_geometry()
	_test_gauge_batch()
	_test_prepared_shapes()
	await _test_rendering_preferences()
	await _test_profiler_interface()
	await _test_instrument_entry_resources()
	await _test_alignment_profile_navigation()
	await _test_save_load_interface()
	await _test_main_layout()
	await _test_data_archive_interface()
	await _test_software_bank()
	await _test_software_transfer()
	await _test_data_narrative_preview()
	await _test_data_presentation_retention()
	await _test_generated_facility_grouping()
	await _test_archive_media_playback()
	await _test_data_scroll_retention()
	await _test_data_archive_layout()
	await _test_alert_instruments()
	await _test_subsystem_navigation()
	await _test_logistics_navigation()
	await _test_reclamation_maintenance()
	await _test_reclamation_telemetry_maintenance()
	await _test_logistics_layout()
	await _test_logistics_retention()
	_test_logistics_header_observation()
	await _test_logistics_preview()
	await _test_logistics_live_traffic()
	await _test_logistics_stock_transfer()
	await _test_logistics_material_routes()
	await _test_service_center()
	await _test_warehouse()
	await _test_logistics_debug()
	await _test_shared_graphics_comparison()
	await _test_graphics_isolation()
	await _test_graphics_isolation_uncapped_completion()
	await _test_logistics_benchmark()
	await _test_logistics_focused_isolation()
	await _test_logistics_timing()
	await _test_shared_softkey_holds()
	await _test_auxiliary_apply_hold()
	await _test_alert_inspection_hold()
	await _test_satellite_command_holds()
	await _test_comms_command_holds()
	await _test_electrical_pointer_access()
	await _test_electrical_maintenance()
	await _test_weld_tie_debug()
	await _test_weld_pv_debug()
	await _test_switchgear_debug_scenarios()
	await _test_expanded_contact_commands()
	await _test_weather_debug()
	await _test_maintenance_resize()
	await _test_comms_live_indications()
	await _test_comms_ordered_regions()
	await _test_network_pan_layout()
	await _test_network_graphical_chain()
	await _test_authored_build_defaults()
	await _test_remote_node_interface()
	await _test_weather_upload_interface()
	await _test_network_fault_activity()
	await _test_comms_operator_interaction()
	await _test_satellite_instrument_navigation()
	await _test_hf_instrument()
	await _test_secondary_presentation_retention()
	await _test_authored_playable_map()
	await _test_production_orbital_instruments()
	await _test_long_range_instruments()
	await _test_long_range_overview()
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	# This legacy cross-instrument suite asserts stable electrical flow;
	# normal commissioned production has independent station coverage.
	app.station_session.state = State.new(TimingFixture.new(), false)
	root.add_child(app)
	await process_frame
	app.preferences.path = path
	app.preferences.palette = "amber"
	app.preferences.resolution_index = 0
	app.preferences.keyboard_compatibility = true
	app._render()


	check(app.shell.buttons.size() == 10, "Ten softkeys")
	for slot in range(10):
		check(app.shell.buttons[slot].vertical == (slot >= 7), "Softkey orientation")
		check(app.shell.buttons[slot].key_hint == Keys.caption_for(slot, true), "Softkey hint")
		check(app.shell.buttons[slot].tooltip_text.is_empty(), "Shared softkey has no floating tooltip")
	check(not app.shell.buttons[3].disabled and not app.shell.buttons[6].disabled and not app.shell.buttons[1].disabled and not app.shell.buttons[0].disabled, "All subsystem destinations enabled")
	check(app.shell.buttons[0].command == "MAIN" and app.shell.buttons[1].command == "ELECTRICAL" and app.shell.buttons[2].command == "COMMS" and app.shell.buttons[3].command == "TECHNICAL" and app.shell.buttons[4].command == "LOGISTICS" and app.shell.buttons[5].command == "DATA" and app.shell.buttons[6].command == "TACTICAL", "Fixed bottom subsystem captions")
	check(app.shell.buttons[7].command == "CONFIG" and app.shell.buttons[8].command == "NETWORK" and app.shell.buttons[9].command == "BACK" and app.shell.buttons[9].disabled, "Fixed side navigation captions")
	check(app.shell.buttons[0].key_hint == "F1" and app.shell.buttons[7].key_hint == "F8" and app.shell.buttons[8].key_hint == "F9" and app.shell.buttons[9].key_hint == "F10", "Keyboard aliases are displayed when enabled")
	app.station_session.set_physics_process(false)
	check(is_equal_approx(app.station_session.state.electrical.readings().demand_kw, 122.0), "New game heater and docked charging demand")
	for unit in app.station_session.state.communications.readings():
		check(unit.operation_state == "READY", "New game equipment starts ready")
	# Explicit cold fixture for the existing startup/navigation regressions.
	app.station_session.electrical_command("aux_mode", "AUX-01", "ISOLATED")
	for unit in app.station_session.state.communications.readings():
		app.station_session.state.set_communications_power(unit.id, false)
		app.station_session.state.set_communications_power(unit.id, true)
	for id in ["SAT-01", "SAT-02"]:
		app.station_session.satellite_command("heater", id, "OFF")
	check(is_instance_valid(app._overview), "Station overview present")
	check(app._overview._readings[1].text == "FAULT DETECTED", "Communications fault visible")
	check(app._overview._readings[0].text == "DEGRADED / SERVED", "Isolated buffer reduces resilience despite served demand")
	check(app._overview._summary.text == "00 NOM / 01 DEG / 01 FAULT / 04 UNKNOWN", "Status counts")
	check(app._overview._diagram.link_status == app.station_session.state.external_comms_status, "Diagram reflects link")
	check(Diagram.EXTERIOR.get_size() == Diagram.ART_SIZE, "Station art dimensions")
	check(app._overview._diagram._overlay.start_point.is_equal_approx(Diagram.ART_RECT.position + Diagram.ART_RECT.size * (Diagram.ART_COMMS_ANCHOR / Diagram.ART_SIZE)), "Overlay anchor follows asset contract")
	check(app._overview._diagram._overlay.link_status == State.Status.FAULT, "Overlay fault state")
	check(app._overview.is_processing(), "Fault animation active")
	check(is_equal_approx(app._overview._readings[1].self_modulate.a, 1.0) and is_equal_approx(app._overview._diagram._overlay.fault_intensity, 1.0) and is_equal_approx(app._overview._diagram._overlay.label_intensity, 1.0), "All indicators start bright")
	var fault_overlay = app._overview._diagram._overlay
	app._overview._process(0.31)
	check(fault_overlay.fault_intensity > 0.24 and fault_overlay.fault_intensity < 1.0, "Route decays first")
	check(is_equal_approx(fault_overlay.label_intensity, 1.0) and is_equal_approx(app._overview._readings[1].self_modulate.a, 1.0), "Other indicators still bright")
	app._overview._process(0.15)
	check(is_equal_approx(fault_overlay.fault_intensity, 0.24) and fault_overlay.label_intensity > 0.24 and fault_overlay.label_intensity < 1.0, "LINK LOST decays 150 ms later")
	check(is_equal_approx(fault_overlay.link_label_color(Color.WHITE).a, fault_overlay.label_intensity), "Label uses independent phase")
	check(is_equal_approx(app._overview._readings[1].self_modulate.a, 1.0), "Register still bright")
	app._overview._process(0.15)
	var decay_alpha: float = app._overview._readings[1].self_modulate.a
	check(decay_alpha > 0.24 and decay_alpha < 1.0, "Register decays last")
	check(is_equal_approx(fault_overlay.fault_intensity, 0.24) and is_equal_approx(fault_overlay.label_intensity, 0.24), "Residual glow retained")
	var prior_phase: float = app._overview._fault_phase
	app._refresh_overview()
	check(is_equal_approx(app._overview._fault_phase, prior_phase) and is_equal_approx(app._overview._readings[1].self_modulate.a, decay_alpha) and is_equal_approx(fault_overlay.fault_intensity, 0.24) and is_equal_approx(fault_overlay.label_intensity, 0.24), "Refresh preserves staggered phases")
	app._overview._process(0.19)
	check(is_equal_approx(fault_overlay.fault_intensity, 1.0) and fault_overlay.label_intensity > 0.24 and fault_overlay.label_intensity < 1.0 and is_equal_approx(app._overview._readings[1].self_modulate.a, 0.24), "Staggered reillumination")
	app._overview._process(0.17)
	var rise_alpha: float = app._overview._readings[1].self_modulate.a
	check(rise_alpha > 0.24 and rise_alpha < 1.0 and is_equal_approx(fault_overlay.fault_intensity, 1.0) and is_equal_approx(fault_overlay.label_intensity, 1.0), "Register reilluminates last")
	app._overview._process(0.08)
	check(is_equal_approx(app._overview._readings[1].self_modulate.a, 1.0) and is_equal_approx(fault_overlay.fault_intensity, 1.0) and is_equal_approx(fault_overlay.label_intensity, 1.0), "Next cycle returns bright")
	app._overview._process(0.75)
	app.station_session.state.external_comms_status = State.Status.NOMINAL
	app._refresh_overview()
	check(app._overview._readings[1].text == "NOMINAL" and app._overview._diagram.link_status == State.Status.NOMINAL, "Updated reading and diagram agree")
	check(app._overview._diagram._overlay.link_status == State.Status.NOMINAL, "Overlay nominal state")
	check(app._overview._diagram._overlay.outage_text.is_empty(), "Nominal link has no outage timer")
	check(app._overview._diagram._overlay.link_label_color(Color.WHITE) == Color.WHITE, "Nominal link label steady")
	check(not app._overview.is_processing() and is_equal_approx(app._overview._readings[1].self_modulate.a, 1.0) and is_equal_approx(app._overview._diagram._overlay.fault_intensity, 1.0) and is_equal_approx(app._overview._diagram._overlay.label_intensity, 1.0), "Nominal restores steady display")
	app.station_session.state.external_comms_status = State.Status.NO_TELEMETRY
	app._refresh_overview()
	check(app._overview._diagram._overlay.link_status == State.Status.NO_TELEMETRY, "Overlay unknown state")
	check(app._overview._diagram._overlay.outage_text.is_empty(), "Unknown link has no asserted outage duration")
	check(app._overview._diagram._overlay.link_label_color(Color.WHITE) == Color.WHITE, "Unknown link label steady")
	check(not app._overview.is_processing(), "Unknown does not blink")
	app.station_session.state.external_comms_status = State.Status.FAULT
	app._refresh_overview()
	for id in Palettes.IDS:
		app.preferences.palette = id
		app._render()
		check(app.shell.buttons[6].palette_id == id and app._overview._diagram.palette_id == id and app._overview._diagram._overlay.palette_id == id, "Palette propagated")
	app.preferences.palette = "amber"
	app._render()
	var previous_clock: String = app._overview._clock.text
	app.station_session.advance(1.0)
	check(app._overview._clock.text != previous_clock, "Clock updates without rebuilding page")
	_tap_button_signals(app.shell.buttons[7])
	check(app.page == "settings" and app.shell.buttons[7].subsystem_active, "Pointer CONFIG side-key dispatch and active key state")
	var before_settings: int = app.station_session.state.elapsed_seconds()
	var stored_before_settings: float = app.station_session.state.electrical.readings().banks[0].stored_kwh
	app.station_session.advance(60.0)
	check(app.station_session.is_config_paused() and app.station_session.state.elapsed_seconds() == before_settings, "CONFIG freezes station time")
	check(app.station_session.state.electrical.readings().banks[0].stored_kwh == stored_before_settings, "CONFIG freezes energy accounting")
	check(_press_config_button(app, "QUIT GAME"), "Direct quit button exists")
	check(app._quit_confirmation and app.station_session.is_config_paused() and app.shell.buttons[9].command == "BACK", "Quit confirmation is paused")
	app._dispatch(9)
	check(app.page == "settings" and not app._quit_confirmation and app.station_session.is_config_paused(), "BACK cancels quit in place")
	check(_press_config_button(app, "5×"), "Direct 5x button exists")
	check(app.station_session.time_rate() == 5 and app.shell.time_status.text.contains("PAUSED"), "Select 5x while paused")
	app.station_session.advance_realtime(1.0)
	check(app.station_session.state.elapsed_seconds() == before_settings, "5x does not bypass CONFIG pause")
	app._select_time_rate(1)
	check(_press_config_button(app, "SPACECRAFT BLUE"), "Direct palette control")
	check(app.preferences.palette == "spacecraft_blue", "Cycle palette through dispatch")
	check(_press_config_button(app, "1366 × 768"), "Direct resolution control")
	check(app.preferences.resolution_index == 1, "Cycle resolution through dispatch")
	check(_press_config_button(app, "DISABLED"), "Direct keyboard alias control")
	check(not app.preferences.keyboard_compatibility, "Toggle keyboard through dispatch")
	check(app.shell.buttons[0].key_hint == "F15" and app.shell.buttons[7].key_hint == "F24" and app.shell.buttons[8].key_hint == "F23" and app.shell.buttons[9].key_hint == "F22", "Disabled aliases display native key hints without changing the slots")
	var disabled_network_alias := InputEventKey.new()
	disabled_network_alias.keycode = KEY_F9
	disabled_network_alias.pressed = true
	app._input(disabled_network_alias)
	check(app.page == "settings", "Disabled F9 alias does not navigate")
	var settings_palette: String = app.preferences.palette
	var settings_resolution: int = app.preferences.resolution_index
	var active_tile: Vector2 = app.shell.buttons[0].get_global_rect().get_center()
	_right_button(false, active_tile)
	check(app.page == "settings", "Right release alone does nothing")
	_right_button(true, active_tile)
	check(app.page == "home", "Right press invokes BACK with keyboard compatibility disabled")
	_right_button(false, active_tile)
	check(app.page == "home" and app.preferences.palette == settings_palette and app.preferences.resolution_index == settings_resolution, "Right release and overlapping active tile do not execute commands")
	check(not app.station_session.is_config_paused(), "BACK resumes simulation")
	# Preserve the elapsed fixture used by the remaining subsystem tests.
	app.station_session.advance(60.0)
	check(app.station_session.state.elapsed_seconds() == before_settings + 60 and app.station_session.state.electrical.readings().banks[0].stored_kwh > stored_before_settings, "Energy and time progress after leaving CONFIG")
	_right_click(active_tile)
	check(app.page == "home" and app.shell.buttons[9].disabled, "Right-click on MAIN is inactive")
	var config_key := InputEventKey.new()
	config_key.keycode = KEY_F24
	config_key.pressed = true
	app._input(config_key)
	check(app.page == "settings", "Native F24 always opens CONFIG")
	var back_key := InputEventKey.new()
	back_key.keycode = KEY_F22
	back_key.pressed = true
	app._input(back_key)
	check(app.page == "home", "Native F22 always invokes BACK")
	var network_key := InputEventKey.new()
	network_key.keycode = KEY_F23
	network_key.pressed = true
	app._input(network_key)
	check(app.page == "network", "Native F23 always opens NETWORK directly")
	var network_back := InputEventKey.new()
	network_back.keycode = KEY_F22
	network_back.pressed = true
	app._input(network_back)
	check(app.page == "communications", "BACK from NETWORK uses its fixed COMMS parent")
	_tap_button_signals(app.shell.buttons[7])
	check(app.page == "settings", "Pointer can open CONFIG from MAIN")
	app._dispatch(9)
	check(app.page == "home", "F10 BACK leaves CONFIG")
	check(is_instance_valid(app._overview), "Overview recreated")
	check(app._overview._readings[1].text == "FAULT DETECTED", "Fault retained after navigation")
	# Communications startup progresses independently of the visible page.
	var comm_key := InputEventKey.new()
	comm_key.keycode = KEY_F17
	comm_key.pressed = true
	app._input(comm_key)
	check(app.page == "communications" and app._communications.selected_id == "NET-01", "Native COMMS navigation")
	check(app._communications._controls["NET-01/power"].text == "START" and not app._communications._controls["NET-01/power"].disabled, "Direct startup command availability")
	_comms_button(app._communications._controls["NET-01/power"])
	check(app._communications._status.text.contains("INITIALIZING") and app._communications._result.text.contains("ACCEPTED"), "Startup command and status")
	app._dispatch(9)
	app.station_session.advance(9.0)
	app._dispatch(2)
	check(app._communications._status.text.contains("READY") and app._communications._controls["register/equip"].text == "EQUIP", "Startup advances off-page")
	_comms_button(app._communications._controls["register/equip"])
	check(app.page == "equipment" and not app._communications._equipment_buttons[4].disabled and app._communications._equipment_buttons[4].text == "POST", "Full POST retains a direct local operation")
	_right_click()
	check(app.page == "communications" and app._communications.selected_id == "NET-01", "Equipment inspection BACK retains selection")
	await process_frame
	var comms = app._communications
	for i in range(3):
		var left: Button = comms._rows[comms.ANTENNAS[i]]
		var right: Button = comms._rows[comms.ANTENNAS[i+1]]
		check(left.position.x+left.size.x < right.position.x, "Antenna status panels have separate bays")
	for id in comms.ANTENNAS:
		var row: Button = comms._rows[id]
		check(is_equal_approx(row.size.x, comms.ANTENNA_STATUS_WIDTH), "Consistent antenna status width")
		var bay: Rect2 = comms._antenna_bay_rect(id)
		var antenna_art: Rect2 = comms._fitted_art(id)
		check(bay.encloses(Rect2(row.position,row.size)) and bay.encloses(antenna_art) and antenna_art.size == Vector2.ONE * (comms.SATELLITE_ART_SIZE if id.begins_with("SAT") else comms.ANTENNA_ART_SIZE), "Framed antenna uses expanded artwork well and identification strip " + id)
		check(row.alignment == HORIZONTAL_ALIGNMENT_LEFT and is_equal_approx(row.position.x, bay.position.x + 1.0), "Antenna status strip is integrated into frame " + id)
		if id.begins_with("SAT"):
			var heat: Label = comms._heat_labels[id]
			var heat_rect := Rect2(heat.position,heat.size)
			var plate: Dictionary = comms._faceplates[id].plan(row.position)
			var context: Rect2 = plate.layout.context
			var state_well: Rect2 = plate.layout.status_face
			check(Rect2(row.position,row.size).encloses(heat_rect) and is_equal_approx(heat_rect.position.x,state_well.position.x) and heat_rect.position.y > state_well.end.y and not heat_rect.intersects(context) and not heat_rect.intersects(antenna_art), "Heater display under readiness clears header context and artwork")
			check(heat.z_index > comms._face_bank.z_index and heat.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Heater display above faceplate paint remains noninteractive")
		var status_at: Vector2 = comms._status_point(id)
		var status_width: float = comms.get_theme_default_font().get_string_size(">> MOV", HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		check(status_at.x + maxf(status_width,32.0) <= bay.position.x + 154.0, "Antenna drive and POST legend clears command-bank divider " + id)
		for key in comms._controls:
			if not String(key).begins_with(id+"/"):
				continue
			var control: Button = comms._controls[key]
			var bounds := Rect2(control.position, control.size)
			check(bay.encloses(bounds), "Antenna control inside equipment bay " + key)
			if not String(key).ends_with("/port"):
				check(not bounds.intersects(antenna_art), "Antenna command clears artwork " + key)
			else:
				check(bounds.get_center().is_equal_approx(comms._routing_port(id)) and is_equal_approx(bounds.get_center().x, comms._anchor(id,"data_port").x) and is_equal_approx(bounds.end.y, bay.end.y - 1.0), "Antenna socket aligns with cabinet anchor and lower frame " + id)
		var power_control: Button = comms._controls[id+"/power"]
		check(is_equal_approx(power_control.position.y,230.0), "Common antenna power-control height " + id)
	check(comms._vhf_supply.text.contains("DEL") and comms._vhf_supply.text.contains("REQ"), "VHF local supply shows reported delivery and demand")
	for id in comms.RACKS:
		var row: Button = comms._rows[id]
		var power: Button = comms._controls[id+"/power"]
		check(is_equal_approx(row.position.x, power.position.x) and is_equal_approx(row.size.x, power.size.x), "Rack controls form an aligned stack")
		var bay: Rect2 = comms._rack_bay_rect(id)
		var art: Rect2 = comms._fitted_art(id)
		var body: PackedVector2Array = comms._region(id, "selection_region")
		var silhouette := Rect2(body[0], Vector2.ZERO)
		for point in body:
			silhouette = silhouette.expand(point)
		var well: Rect2 = comms._rack_art_well(id)
		check(well.encloses(silhouette) and silhouette.get_center().is_equal_approx(well.get_center()) and art.size == Vector2.ONE * comms.RACK_ART_SIZE, "Rack silhouette centered in artwork compartment " + id)
		check(row.position.x > silhouette.end.x and power.position.x > silhouette.end.x, "Rack right-side control stack clears physical artwork")
		var supply: Label = comms._rack_supply[id]
		var port: Button = comms._controls[id+"/port"]
		var port_rect := Rect2(port.position,port.size)
		check(bay.encloses(Rect2(row.position,row.size)) and bay.encloses(Rect2(power.position,power.size)) and bay.encloses(silhouette) and well.encloses(port_rect), "Framed processor contains visible artwork and controls " + id)
		check(port_rect.get_center().is_equal_approx(comms._routing_port(id)) and not port_rect.intersects(silhouette) and is_equal_approx(port_rect.get_center().x, comms._anchor(id,"data_port").x), "Dedicated socket clears cabinet silhouette and aligns with its metadata port " + id)
		check(bay.encloses(Rect2(supply.position,supply.size)) and supply.text.contains("DEL") and supply.text.contains("REQ"), "Processor exposes reported supply in its readout column " + id)
		check(not Rect2(port.position,port.size).intersects(Rect2(row.position,row.size)) and not Rect2(port.position,port.size).intersects(Rect2(power.position,power.size)), "Processor port remains independently actionable " + id)
		var band: Rect2 = comms._rack_indicator_rect(id)
		var status_at: Vector2 = comms._status_point(id)
		var io_at: Vector2 = comms._rack_io_point(id)
		check(not band.intersects(Rect2(supply.position,supply.size)) and not band.intersects(Rect2(power.position,power.size)) and band.has_point(status_at) and band.has_point(io_at), "Processor POST, stale record and I/O indications occupy separate lower band " + id)
		check(not port_rect.intersects(Rect2(supply.position,supply.size)) and not port_rect.intersects(band), "Processor socket clears power and transient readouts " + id)
	var first_rack_bay: Rect2 = comms._rack_bay_rect("NET-01")
	var second_rack_bay: Rect2 = comms._rack_bay_rect("NET-02")
	check(first_rack_bay.end.x < second_rack_bay.position.x and second_rack_bay.end.x < 370.0, "Compact processor bays free lower register width")
	var blank: Vector2 = comms._canvas.get_global_transform_with_canvas() * Vector2(475, 80)
	_comms_click(blank)
	check(comms.selected_id.is_empty() and comms._detail_title.text == "NO EQUIPMENT SELECTED" and not comms._hf_detail.visible and not comms._sat_detail.visible, "Blank workspace clears selection and contextual telemetry")
	check(comms._status.text == "SYSTEM SUMMARY" and comms._rack_detail.text.contains("SAT MODE: STANDARD") and comms._rack_detail.text.contains("ROUTES:") and comms._rack_detail.text.contains("HEAT:"), "Unselected equipment register exposes operational summary without implying diagnostic health")
	var summary_face = comms._reading_faces[comms._rack_detail]
	check(summary_face.visible and summary_face._lines[1][1][1] == "text" and summary_face._lines[1][3][1] == "text","Unselected summary retains conventional route count lettering")
	check(comms._register_caption_fields("CONFIG: SAT-LR, HF-01") == [["CONFIG: ","text","muted"],["SAT-LR, HF-01","text","text"]],"Configuration IDs remain conventional and separate from printed key")
	var detail_frame: Rect2 = comms.DETAIL_FRAME
	var annunciator_frame: Rect2 = comms.ANNUNCIATOR_FRAME
	var activity_frame: Rect2 = comms.ACTIVITY_FRAME
	check(second_rack_bay.end.x < detail_frame.position.x and detail_frame.end.x < annunciator_frame.position.x and annunciator_frame.end.x < activity_frame.position.x, "Lower row reserves independent central annunciator space")
	for key in ["register/inspect","register/detail","register/equip","choice/row0","choice/row1","choice/prev","choice/next"]:
		var control: Button = comms._controls[key]
		check(detail_frame.encloses(Rect2(control.position,control.size)), "Detail and preview controls remain inside selected equipment frame " + key)
	for i in range(comms.ACTIVITY_ROWS):
		var heading: Label = comms._exchange_rows[i]
		var phase: Label = comms._exchange_phases[i]
		check(activity_frame.encloses(Rect2(heading.position,heading.size)) and activity_frame.encloses(Rect2(phase.position,phase.size)), "Activity rows stay inside independent activity frame")
	var result_rect := Rect2(comms._result.position, comms._result.size)
	check(comms.FEEDBACK_FRAME.encloses(result_rect) and comms.FEEDBACK_FRAME.position.x == detail_frame.position.x and comms.FEEDBACK_FRAME.end.x == activity_frame.end.x, "Command feedback spans all three lower registers")
	check(comms.ANNUNCIATOR_COLUMNS == 2 and comms.ANNUNCIATOR_ROWS == 5 and CommsConditions.CATEGORIES.size() == 5, "Matrix reserves five defined and five spare positions, two across and five down")
	var matrix_footer: Rect2 = comms._annunciator_legend_rect()
	check(annunciator_frame.encloses(matrix_footer) and Palettes.technical_font().get_height(9) <= matrix_footer.size.y,"Annunciator legend retains full-height clearance")
	for i in range(10):
		var cell: Rect2 = comms._annunciator_cell(i)
		check(cell.end.y+2.0 <= matrix_footer.position.y,"Annunciator cells leave clear footer gutter")
		check(annunciator_frame.encloses(cell), "Annunciator matrix cell stays inside center frame")
		check(is_equal_approx(cell.position.x, comms._annunciator_cell(0 if i < 5 else 5).position.x) and is_equal_approx(cell.position.y, comms._annunciator_cell(i % 5).position.y), "Annunciators align in two vertical columns and five horizontal rows")
		for j in range(i):
			check(not cell.intersects(comms._annunciator_cell(j)), "Annunciator cells do not overlap")
		var lens_geometry := InstrumentDraw.compact_annunciator_layout(cell)
		var legend: String = comms.ANNUNCIATOR_CAPTIONS[i] if i < CommsConditions.CATEGORIES.size() else "RSVD %02d" % (i+1)
		check(cell.encloses(lens_geometry.lens) and not lens_geometry.label.intersects(lens_geometry.marker) and lens_geometry.label.get_center().is_equal_approx(cell.get_center()) and Palettes.technical_font().get_string_size(legend, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x <= lens_geometry.label.size.x, "Compact lens caption is centered on the cell and clears the state marker")
	app._refresh_overview()
	check(comms.selected_id.is_empty() and not comms._controls["register/equip"].visible and not app.shell.buttons[8].disabled, "Deselect survives refresh; NETWORK remains available")
	app._communications.select_device("NET-01")
	check(comms.selected_id == "NET-01", "Native NEXT from deselection selects first unit")
	for id in ["SAT-01", "SAT-02"]:
		comms = app._communications
		await process_frame
		var dish: Vector2 = comms._canvas.get_global_transform_with_canvas() * comms._anchor(id, "rf_origin")
		_comms_click(dish, true)
		check(app.page == "satellite" and app._satellite.terminal_id == id, "Dish double-click opens matching SAT CTRL")
		app._dispatch(9)
		check(app.page == "communications" and app._communications.selected_id == id, "SAT CTRL BACK preserves double-click selection")
	_comms_button(app._communications._rows["SAT-02"])
	check(app.page == "satellite" and app._satellite.terminal_id == "SAT-02", "Dish status button opens matching SAT CTRL")
	_right_click()
	check(app._communications.selected_id == "SAT-02" and app._communications._controls["SAT-02/power"].text == "START", "Return retains selected equipment")
	_comms_button(app._communications._controls["SAT-02/assign"])
	check(app.shell.buttons[9].command == "BACK", "Direct assignment preview")
	_right_click()
	check(app.page == "communications" and app.shell.buttons[9].command == "BACK" and app.station_session.state.satellites.data_session("SAT-02").rack.is_empty(), "Assignment cancel does not alter configuration")

	check(app._communications._controls["SAT-02/off"].disabled and app._communications._controls["SAT-02/anti"].text == "ANTI-ICE" and app._communications._controls["SAT-02/deice"].text == "DE-ICE", "Direct satellite preparation controls")
	_comms_button(app._communications._controls["SAT-02/deice"])
	check(app.station_session.state.satellites.readings(app.station_session.state.scenario_seconds()).units["SAT-02"].heater_mode == "DE-ICE", "Native heater command uses session while electronics off")
	_comms_button(app._communications._controls["SAT-02/off"])
	check(app.station_session.state.satellites.readings(app.station_session.state.scenario_seconds()).units["SAT-02"].heater_mode == "OFF", "Restore cold fixture heater mode")
	app._communications.select_device("SAT-01")
	check(app._communications.selected_id == "SAT-01", "Direct selection")
	for id in Palettes.IDS:
		app.preferences.palette = id
		app._render()
		check(app._communications.palette_id == id and app._communications.selected_id == "SAT-01", "Communications palette and selection")
	app.preferences.palette = "spacecraft_blue"
	app._render()
	app._dispatch(9)
	# HF service setup, real query progress and persistent report through navigation.
	app._dispatch(2)
	app._communications.select_device("HF-01")
	_comms_button(app._communications._controls["HF-01/power"])
	app.station_session.advance(9.0)
	check(app._communications._controls["register/inspect"].text == "HF LINK", "HF instrument navigation available")
	check(app._communications._rows["HF-01"].text.contains("UNCONFIGURED") and app._communications._hf_detail.visible, "HF register and detail show unconfigured link")
	check(app._communications._hf_signal.text.contains("NO TELEMETRY"), "No fabricated receiver observations")
	_comms_button(app._communications._controls["register/inspect"])
	check(app.page == "hf_link" and app._hf_link._connect_button.disabled and app._hf_link._query_button.disabled, "Unconfigured link cannot connect or query")
	check(app._hf_link._snapshot.channel == "A", "HF starts on known preset")
	_comms_button(app._hf_link._rack_button)
	_comms_button(app._hf_link._choice_rows[0])
	_comms_button(app._hf_link._apply)
	check(app._hf_link._connect_button.text == "CONNECT" and not app._hf_link._connect_button.disabled, "Configured ready local equipment permits acquisition")
	_comms_button(app._hf_link._connect_button)
	check(app._hf_link._headline.text.contains("ACQUIRING") and app._hf_link._channel_button.disabled, "Acquisition and protected configuration visible")
	_right_click()
	check(app.page == "communications", "Right-click backs out of HF link")
	check(app._communications._rows["HF-01"].text.contains("ACQUIRING") and app._communications._hf_activity.text.contains("ACQUIRE"), "COMMS reports active acquisition")
	app.station_session.advance(3.0)
	check(app._communications._rows["HF-01"].text.contains("READY") and app._communications._rows["HF-01"].text.contains("LINKED"), "COMMS updates local and link states independently")
	check(app._communications._hf_signal.text.contains("16.0 dB") and app._communications._hf_config.text.contains("NET-01"), "Selected HF detail reports observed signal and assigned processor")
	app._communications.select_device("NET-01")
	check(not app._communications._hf_detail.visible and app._communications._rows["HF-01"].text.contains("LINKED"), "HF status remains in register when another unit is selected")
	app._communications.select_device("HF-01")
	_comms_button(app._communications._controls["register/inspect"])
	check(app._hf_link._headline.text.contains("LINKED") and app._hf_link._query_button.text == "QUERY" and not app._hf_link._query_button.disabled, "Acquisition completes off-page")
	_comms_button(app._hf_link._query_button)
	app.station_session.advance(10.0)
	check(app._hf_link._transfer.text.contains("ACKNOWLEDGED") and app._hf_link._report.text.contains("NO ROUTE"), "Received status report visible")
	for id in Palettes.IDS:
		app.preferences.palette = id
		app._render()
		check(app._hf_link.palette_id == id and app._hf_link._report.text.contains("NO ROUTE"), "HF page palette and persistent report")
	app.preferences.palette = "spacecraft_blue"
	app._render()
	app._dispatch(9)
	check(app._communications._hf_activity.text.contains("ACKNOWLEDGED") and app._communications._hf_record.text.contains("REPORT"), "COMMS shows completed transfer and report age")
	app._dispatch(9)
	check(app._overview._diagram._overlay.relay_verified and app._overview._readings[1].text == "FAULT DETECTED", "MAIN diagram distinguishes relay from normal service")
	app._dispatch(2)
	_comms_button(app._communications._controls["register/inspect"])
	_comms_button(app._hf_link._connect_button)
	check(app._hf_link._headline.text.contains("IDLE") and app._hf_link._report.text.contains("NO ROUTE"), "Disconnect retains report")
	app._dispatch(9)
	check(app._communications._rows["HF-01"].text.contains("IDLE") and app._communications._hf_activity.text.contains("OPERATOR DISCONNECT"), "COMMS reports disconnect")
	_right_click()
	check(app.page == "home", "Right-click backs out of COMMS")
	# Satellite predictions and independent heating are available before startup.
	app._dispatch(2)
	app._communications.select_device("SAT-01")
	check(app._communications._sat_detail.visible and app._communications._controls["register/inspect"].text == "SAT CTRL", "Selected satellite detail and command")
	_comms_button(app._communications._controls["register/inspect"])
	check(app.page == "satellite" and app._satellite.terminal_id == "SAT-01", "Satellite control opens selected terminal")
	check(app._satellite._ice.text.contains("NO TELEMETRY") and app._satellite._passes.text.contains("ORB-02"), "Prediction available without live antenna telemetry")
	check(app._satellite._rack_box.text.contains("UNASSIGNED") and app._satellite._orb_box.text.contains("ORB --"), "Unconfigured connection diagram")
	app._satellite._rack_box.pressed.emit()
	_comms_button(app._satellite._target_rows[0])
	_comms_button(app._satellite._apply)
	check(app._satellite._rack_box.text.contains("NET-01"), "Rack register assigns first processor")
	# Re-selecting the already-assigned rack is a no-op; APPLY correctly stays disabled.
	# Keep this test focused on target preview after the first successful assignment.
	app._satellite._orb_box.pressed.emit()
	check(app._satellite._target_preview and app._satellite._unit.target.is_empty(), "Target field opens nonmutating register")
	_comms_button(app._satellite._smart_rows[app._satellite._smart_ids.find("ORB-01")])
	check(app._satellite._unit.target.is_empty(), "Target selection remains pending")
	_comms_button(app._satellite._smart_rows[app._satellite._smart_ids.find("ORB-01")])
	check(app._satellite._orb_box.text.contains("ORB-01") and app._satellite._rack_box.text.contains("NET-01"), "Pointer target and rack use dispatch")
	_comms_button(app._satellite._track_button)
	_comms_button(app._satellite._heat_buttons[2])
	check(app._satellite._unit.heater_mode == "DE-ICE" and app._satellite._heater.text.contains("3.00 / 3.00") and app._satellite._unit.target == "ORB-01" and app._satellite._unit.track_requested and app._satellite._contact_identity.text == "ORB-01" and app._satellite._target.text == "CONTROL: AUTO TRACK", "Heater and tracking configuration applied and published in separate live readouts")
	_right_click()
	check(app.page == "communications" and app._communications.selected_id == "SAT-01", "Right-click returns to selected satellite")
	check(app._communications._sat_heat.text.contains("3.00/3.00"), "Overview reports heater load")
	_comms_button(app._communications._controls["SAT-01/power"])
	app.station_session.advance(13.0)
	check(app._communications._sat_status.text.contains("ICE LOCK"), "Real interlock after satellite POST")
	_comms_button(app._communications._controls["register/inspect"])
	check(app._satellite._ice_bar.visible and app._satellite._headline.text.contains("ICE LOCK"), "Live ice telemetry and motion state")
	for id in Palettes.IDS:
		app.preferences.palette = id
		app._render()
		check(app._satellite.palette_id == id and app._satellite.terminal_id == "SAT-01", "Satellite instrument palette and identity")
	app.preferences.palette = "spacecraft_blue"
	app._render()
	app._satellite._terminal_box.pressed.emit()
	check(app.page == "satellite_data" and app._satellite_data.terminal_id == "SAT-01", "Satellite box opens data instrument")
	check(app._satellite_data._path.text.contains("NET-01") and app._satellite_data._session_button.disabled, "Assign rack but wait for carrier")
	# The cold fixture spent earlier UI tests with heaters off. Allow
	# actual thawing and slewing, leaving enough contact time for data tests.
	var until_pass: int = 259200 + 310 - app.station_session.state.scenario_seconds()
	app.station_session.advance(float(until_pass))
	check(app._satellite_data._session_button.text == "CONNECT" and not app._satellite_data._session_button.disabled, "Carrier lock permits data registration")
	_comms_button(app._satellite_data._session_button)
	check(app._satellite_data._headline.text.contains("REGISTERING"), "Timed registration displayed")
	app.station_session.advance(3.0)
	check(not app._satellite_data._send_button.disabled and app._satellite_data._send_button.text.contains("SEND"), "Verified session exposes upload without retired download")
	_comms_button(app._satellite_data._send_button)
	_right_click()
	check(app.page == "satellite", "Right-click returns to tracking")
	check(app._satellite._rack_box.disabled and app._satellite._orb_box.disabled and app._satellite._orb_box.text.contains("LINKED"), "Active session diagram and configuration lock")
	app.station_session.advance(30.0)
	app._satellite._terminal_box.pressed.emit()
	check(app._satellite_data._upload.text.contains("ACCEPTED") and app._satellite_data._transfer.text.contains("ACKNOWLEDGED"), "Upload acknowledged off-page")
	_comms_button(app._satellite_data._send_button)
	app.station_session.advance(6.0)
	check(app._satellite_data._upload.text.contains("ACCEPTED"), "Remote upload acknowledgment visible")
	for id in Palettes.IDS:
		app.preferences.palette = id
		app._render()
		check(app._satellite_data.palette_id == id and app._satellite_data._upload.text.contains("ACCEPTED"), "Data page palette and report preserved")
	app.preferences.palette = "spacecraft_blue"
	app._render()
	_comms_button(app._satellite_data._session_button)
	app._dispatch(9)
	_comms_button(app._satellite._heat_buttons[0])
	_comms_button(app._satellite._track_button)
	app._dispatch(9)
	app._dispatch(9)
	# Network map selects compatible edges without mutating configuration.
	app._dispatch(2)
	check(app.shell.buttons[8].command == "NETWORK", "Network available from COMMS")
	app._dispatch(8)
	check(app.page == "network" and app._network.selected_id == "MERIDIAN", "Network map opened")
	var map = app._network._map
	check(NetworkPage.NetworkMap.TERRAIN.get_size() == Vector2(3840, 563), "Imported panorama has exact authored dimensions")
	check(NetworkPage.NetworkMap.STATION != Diagram.EXTERIOR, "NETWORK uses independent rear-facing station illustration")
	check(map._station_rect().size.is_equal_approx(Vector2(100, 75) * (2.0 / 3.0)), "NETWORK station reduced by one third")
	check((map._station_rect().position + map._station_rect().size * NetworkPage.NetworkMap.STATION_FOOT).is_equal_approx(map.ground_point("MERIDIAN")), "Smaller station retains exact ground anchor")
	var overview = app._network._pan_overview
	check(overview.get_parent() != map.get_parent() and app._network._control_strip.get_parent() == map.get_parent(), "Pan controls in right panel; dedicated strip remains beneath topology")
	var network_page = app._network
	await process_frame
	await process_frame
	var face_rect: Rect2 = Rect2(network_page.global_position+network_page._face_rect.position,network_page._face_rect.size)
	check(face_rect.position.is_equal_approx(app.shell.global_position) and is_equal_approx(face_rect.size.x,app.shell.size.x) and is_equal_approx(face_rect.end.y,app.shell.fascia.global_position.y), "NETWORK plate meets screen edges and actual shared shell fascia")
	check(network_page._topology.get_global_rect().position.x < app.shell.content.get_global_rect().position.x and network_page._receipt_scroll.get_global_rect().end.x <= app.shell.buttons[7].global_position.x-4.0, "Expanded map uses spare workspace while controls clear physical side rail")
	check(network_page._controls.get_global_rect().end.y <= app.shell.fascia.global_position.y-4.0 and not app.shell.content.clip_contents, "Expanded controls clear the shared footer without changing its bounds")
	check(network_page._annunciators.get_parent() == network_page._workspace_frame and not network_page._topology.is_ancestor_of(network_page._annunciators) and network_page._topology.is_ancestor_of(network_page._controls) and network_page._annunciators.mouse_filter == Control.MOUSE_FILTER_IGNORE,"Physical lamps outside the recessed screen; software commands inside")
	check(network_page._receipt_scroll.is_ancestor_of(network_page._result) and not network_page._result.visible,"No idle command text; feedback in independent lower right register")
	check(network_page._fixed_buttons["BUILD"].get_index() == network_page._controls.get_child_count()-1 and network_page._fixed_buttons["CONNECT"].get_index() == network_page._controls.get_child_count()-2, "BUILD and CONNECT occupy permanent adjacent positions")
	check(network_page._fixed_buttons["BUILD"].visible and network_page._fixed_buttons["BUILD"].disabled and network_page._fixed_buttons["CONNECT"].visible and network_page._fixed_buttons["CONNECT"].disabled, "Offline command positions remain visible and disabled")
	network_page.show_result({"accepted":false,"message":"TEST / REJECTED"})
	check(network_page._result.visible and network_page._result.text == "TEST / REJECTED","Meaningful rejection visible in right panel")
	network_page.show_result({"accepted":true,"message":""})
	# Test exact overview geometry and pointer-to-pan transform without
	# depending on container layout settling during headless navigation.
	var probe := NetworkPage.PanoramaOverview.new()
	var geometry_map := NetworkPage.NetworkMap.new()
	geometry_map.snapshot = map.snapshot
	geometry_map.size = Vector2(960, 563)
	probe.map = geometry_map
	probe.size = Vector2(240, 56)
	var bounds := probe._bounds()
	var view := probe.viewport_box()
	check(is_equal_approx(view.size.x, bounds.size.x / 4.0) and is_equal_approx(view.position.x, bounds.position.x + bounds.size.x * 1114.0 / 3840.0), "Reference overview box shows exact viewport")
	# Taller panel at the same width: both axes scale by 1.5, while
	# visible terrain shrinks horizontally from 960 to 640 units.
	geometry_map.size = Vector2(960, 844.5)
	check(is_equal_approx(geometry_map.view_scale(), 1.5) and geometry_map.visible_extent().is_equal_approx(Vector2(640, 563)), "Height-based uniform enlargement fills taller map without stretching")
	check((geometry_map.visible_extent() * geometry_map.view_scale()).is_equal_approx(geometry_map.size), "Artwork fills available map screen")
	view = probe.viewport_box()
	check(is_equal_approx(view.size.x, bounds.size.x * 640.0 / 3840.0) and is_equal_approx(view.position.x, bounds.position.x + bounds.size.x * 1114.0 / 3840.0), "Overview follows actual narrower terrain crop")
	probe._grab_offset = view.size.x * 0.5
	probe._pan_to(bounds.end.x)
	check(is_equal_approx(geometry_map.pan, 3200.0), "Overview clicks clamp at dynamic right limit")
	probe._pan_to(bounds.position.x)
	check(is_zero_approx(geometry_map.pan), "Overview clicks clamp at left limit")
	probe._grab_offset = view.size.x * 0.25
	probe._pan_to(bounds.position.x + bounds.size.x * 0.5 + probe._grab_offset)
	check(is_equal_approx(geometry_map.pan, 1920.0), "Overview drag preserves grabbed offset")
	var right_clip := geometry_map._clip_segment(Vector2(600, 200), Vector2(900, 200))
	check(right_clip.size() == 2 and right_clip[1].is_equal_approx(Vector2(640, 200)), "Connections clipped at enlarged map's actual right boundary")
	var orbit_resize: Vector2 = geometry_map._point("ORB-01")
	geometry_map.set_pan(5000.0)
	check(geometry_map._point("ORB-01") == orbit_resize and is_equal_approx(geometry_map.pan + geometry_map.visible_extent().x, 3840.0), "Orbital marks stay fixed during enlarged pan; full terrain reachable")
	geometry_map.size = Vector2(960, 563)
	geometry_map._viewport_resized()
	check(is_equal_approx(geometry_map.pan, 2880.0), "Resize reclamps previously valid pan to new extent")
	# Use an actual tree-owned control for GUI acceptance. The hit
	# regions and scale are deterministic, independent of render timing.
	root.add_child(geometry_map)
	geometry_map.size = Vector2(960, 844.5)
	geometry_map.set_pan(1114.0)
	geometry_map._scale_factor = geometry_map.view_scale()
	geometry_map._origin = Vector2.ZERO
	geometry_map._clear_hits()
	var empty_clicks: Array = []
	geometry_map.background_clicked.connect(func(): empty_clicks.append(true))
	var pan_press := InputEventMouseButton.new()
	pan_press.button_index = MOUSE_BUTTON_LEFT
	pan_press.pressed = true
	pan_press.position = Vector2(300, 330)
	geometry_map._gui_input(pan_press)
	check(geometry_map._dragging, "Blank map starts pointer pan")
	var pan_motion := InputEventMouseMotion.new()
	pan_motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	pan_motion.position = Vector2(450, 390)
	geometry_map._gui_input(pan_motion)
	check(is_equal_approx(geometry_map.pan, 1014.0), "Map drag follows horizontal motion at uniform scale")
	check(is_equal_approx(probe.viewport_box().position.x, bounds.position.x + bounds.size.x * 1014.0 / 3840.0), "Main map drag synchronizes overview geometry")
	# Move beyond the remaining pan distance at the current uniform scale.
	# The wider V09 panorama increases the default pan offset.
	pan_motion.position.x += (geometry_map.pan + 100.0) * geometry_map.view_scale()
	geometry_map._gui_input(pan_motion)
	check(is_zero_approx(geometry_map.pan), "Background drag clamps at left extent")
	pan_motion.position.x -= 100.0 * geometry_map.view_scale()
	geometry_map._gui_input(pan_motion)
	check(is_equal_approx(geometry_map.pan, 100.0), "Reverse drag responds immediately after clamp")
	pan_press.pressed = false
	geometry_map._gui_input(pan_press)
	check(not geometry_map._dragging and empty_clicks.is_empty(), "Release ends map drag without deselecting")
	geometry_map._clear_hits() # Synthetic empty-hit fixture, not a production refresh.
	pan_press.pressed = true
	geometry_map._gui_input(pan_press)
	pan_press.pressed = false
	geometry_map._gui_input(pan_press)
	check(empty_clicks.size() == 1, "Blank click emits deselection on release")
	geometry_map.preview_nodes = ["RLY-01"]
	pan_press.pressed = true
	geometry_map._gui_input(pan_press)
	pan_press.pressed = false
	geometry_map._gui_input(pan_press)
	check(empty_clicks.size() == 1, "Blank click preserves BUILD preview")
	geometry_map.preview_nodes.clear()
	geometry_map._hit_nodes["MERIDIAN"] = Rect2(190, 210, 40, 40)
	var picked: Array = []
	geometry_map.selected.connect(func(kind: String, id: String): picked.append([kind, id]))
	pan_press.pressed = true
	geometry_map._gui_input(pan_press)
	check(not geometry_map._dragging and picked == [["node", "MERIDIAN"]], "Node selection retains priority over dragging")
	geometry_map._clear_hits()
	geometry_map._hit_edges["T01"] = [Vector2(190, 220), Vector2(210, 220)]
	geometry_map._record_label("edge", "T01", Rect2(190, 210, 20, 20))
	geometry_map._gui_input(pan_press)
	check(geometry_map._dragging and picked.size() == 1, "Connection lines and labels permit immediate background pan")
	geometry_map.cancel_drag()
	geometry_map._hit_glyphs["MERIDIAN"] = Rect2(190, 210, 20, 20)
	geometry_map._gui_input(pan_press)
	check(picked.back() == ["node", "MERIDIAN"] and not geometry_map._dragging, "Node glyph overrides connection indicator")
	var build_hits: Array = []
	geometry_map.open_requested.connect(func(id: String): build_hits.append(id))
	geometry_map._hit_glyphs.clear()
	geometry_map._hit_glyphs["RLY-01"] = Rect2(190, 210, 20, 20)
	pan_press.double_click = true
	geometry_map._gui_input(pan_press)
	check(build_hits == ["RLY-01"], "Double-click dispatches node OPEN shortcut")
	pan_press.double_click = false
	geometry_map._hit_glyphs.clear()
	geometry_map._hit_glyphs["MERIDIAN"] = Rect2(190, 210, 20, 20)
	pan_motion.position = pan_press.position
	geometry_map._gui_input(pan_motion)
	check(geometry_map._hovering("node", "MERIDIAN") and not geometry_map._dragging, "Hover uses same hit priority without starting a drag")
	geometry_map._clear_hover()
	check(geometry_map._hover.is_empty(), "Hover clear has no selection effect")
	geometry_map._clear_hits()
	geometry_map._gui_input(pan_press)
	check(geometry_map.cancel_drag() and not geometry_map._dragging, "Cancel stops presentation drag")
	probe.free()
	geometry_map.free()
	map.set_pan(NetworkPage.NetworkMap.DEFAULT_PAN)
	check(is_equal_approx(map.pan, 1114.0) and map.ground_point("MERIDIAN") == Vector2(230, 318), "Default terrain anchor")
	var orbit_before: Vector2 = map._point("ORB-01")
	var original_network: Dictionary = app.station_session.state.network.export_state()
	var pan_notifications: Array = []
	var selection_notifications: Array = []
	app._network.pan_changed.connect(func(value: float): pan_notifications.append(value))
	app._network.selection_changed.connect(func(): selection_notifications.append(true))
	var orbital_key: Array = map._orbital_key
	var original_commands: Dictionary = app._network_commands.duplicate(true)
	var pan_capture := Profiler.new()
	app.station_session.state.set_profiler(pan_capture)
	map.set_pan(0.0)
	app.station_session.state.set_profiler(null)
	check(pan_notifications == [0.0] and selection_notifications.is_empty() and app._network_pan == 0.0, "Pure pan remembers workspace without selection notification")
	check(app._network_commands == original_commands and is_same(map._orbital_key, orbital_key), "Pure pan retains command and orbital state")
	check(map._orbital_layer.get_parent() == map and map._border_layer.get_index() < map._traffic_layer.get_index(), "Fixed orbital marks and frame remain below retained traffic")
	var pan_scopes: Array = []
	for row in pan_capture.report().scopes:
		pan_scopes.append(row.scope)
	check("ui.network_pan" in pan_scopes and "network.full_readings" not in pan_scopes, "Pan capture does not query simulation readings")
	check(map.ground_point("MERIDIAN") == Vector2(1344, 318) and map._point("ORB-01") == orbit_before, "Ground anchor stays authored and orbital layer fixed")
	app._network._open_choices([{"kind": "node", "id": "RLY-01"}, {"kind": "node", "id": "RLY-02"}])
	var prior_notifications := selection_notifications.size()
	map.set_pan(80.0)
	check(app._network._choices.is_empty() and selection_notifications.size() == prior_notifications + 1 and app._network_pan == 80.0, "Pan still cancels geometric ambiguity and republishes commands once")
	map.set_pan(0.0)
	map.set_pan(5000.0)
	check(is_equal_approx(map.pan, map.pan_limit()) and is_equal_approx(map.pan + map.visible_extent().x, 3840.0) and map._point("ORB-01") == orbit_before, "Dynamic pan clamps; ground moves, orbit does not")
	var clipped: Array = map._clip_segment(Vector2(-20, 200), Vector2(200, 200))
	check(clipped.size() == 2 and clipped[0].is_equal_approx(Vector2(0, 200)) and clipped[1].is_equal_approx(Vector2(200, 200)), "Clip offscreen mixed-layer connections")
	# Contact classification uses predictions, not acquired RF or evidence.
	var visible_test := NetworkPage.NetworkMap.new()
	visible_test.predictions = {"ORB-01": {"visible": false, "seconds_to_start": 120}, "ORB-02": {"visible": false, "seconds_to_start": 121}}
	check(visible_test._local_contact("ORB-01") == "APPROACH" and visible_test._local_contact("ORB-02") == "REMOTE", "Contact lead boundary")
	visible_test._recent["ORB-02"] = true
	check(visible_test._local_contact("ORB-02") == "DEPARTED", "Contact linger")
	visible_test.predictions["ORB-01"].visible = true
	check(visible_test._local_contact("ORB-01") == "VISIBLE", "Current prediction overrides lead")
	# Minimal known directory: both HEOs persist even when neither
	# has a local contact, while an unrelated remote LEO stays filtered.
	visible_test.snapshot = {"nodes": {
		"HEO-001": {"definition": {"kind": "ORBITAL", "orbit_class": "HEO"}},
		"HEO-002": {"definition": {"kind": "ORBITAL", "orbit_class": "HEO", "forward": true}},
		"LEO-020": {"definition": {"kind": "ORBITAL", "orbit_class": "LEO"}}},
		"edges": {}, "uplinks": [], "bridges": {}, "chains": []}
	visible_test._update_visibility()
	check(visible_test._shown.has("HEO-001") and visible_test._shown.has("HEO-002") and not visible_test._shown.has("LEO-020"), "Both known HEOs remain shown outside local contact")
	check(visible_test._local_contact("HEO-002") == "REMOTE", "HEO display does not grant local visibility")
	# Persistent HEO glyphs must not automatically expose idle dashed
	# links. All exceptions preserve existing presentation/model semantics.
	visible_test.snapshot.nodes["RLY-01"] = {"definition": {"kind": "RELAY"}}
	visible_test.snapshot.edges["X01"] = {"a": "HEO-002", "b": "RLY-01", "configured": false,
		"predicted": true, "connection": {"operation": {}}}
	visible_test.snapshot.edges["X02"] = {"a": "HEO-002", "b": "LEO-020", "configured": false,
		"predicted": false, "connection": {"operation": {}}}
	visible_test._update_visibility()
	check(not visible_test._edge_visible("X01", {}), "Remote HEO hides unused candidate edge even when both endpoints displayed")
	visible_test.show_all_satellites = true
	visible_test._update_visibility()
	check(not visible_test._edge_visible("X02", {}), "ALL SAT exposes glyphs without restoring unused remote HEO lines")
	visible_test.show_all_satellites = false
	visible_test.predictions["HEO-002"] = {"visible": false, "seconds_to_start": 120}
	visible_test._update_visibility()
	check(not visible_test._edge_visible("X01", {}), "Approaching HEO glyph does not expose unrelated idle lines")
	visible_test.predictions["HEO-002"].visible = true
	visible_test._update_visibility()
	check(not visible_test._edge_visible("X01", {}), "Visible HEO glyph does not expose unrelated idle lines")
	visible_test.predictions["HEO-002"] = {"visible": false, "seconds_to_start": 121}
	visible_test.selection_kind = "node"
	visible_test.selection_id = "HEO-002"
	visible_test._update_visibility()
	check(visible_test._edge_visible("X01", {}) and not visible_test._edge_visible("X02", {}), "Selected forwarding node shows only presently predicted compatible links")
	check(not visible_test._shown.has("LEO-020"), "Inspection does not reveal unavailable neighbors")
	visible_test.snapshot.edges["X02"].predicted = true
	visible_test._update_visibility()
	check(visible_test._edge_visible("X02", {}) and visible_test._shown.has("LEO-020"), "Inspection reveals a currently predicted remote neighbor")
	visible_test.snapshot.edges["X02"].predicted = false
	visible_test._update_visibility()
	check(not visible_test._edge_visible("X02", {}) and not visible_test._shown.has("LEO-020"), "Expired inspection candidate disappears without accumulating pins")
	visible_test.snapshot.nodes["WX-01"] = {"definition": {"kind": "WEATHER", "forward": false}}
	visible_test.snapshot.edges["X03"] = {"a": "WX-01", "b": "HEO-002", "configured": false, "predicted": true, "connection": {"operation": {}}}
	visible_test.selection_id = "WX-01"
	visible_test._update_visibility()
	check(not visible_test._edge_visible("X03", {}), "Non-forwarding node inspection has no speculative onward links")
	visible_test.selection_kind = "edge"
	visible_test.selection_id = "X02"
	visible_test._update_visibility()
	check(visible_test._edge_visible("X02", {}) and visible_test._shown.has("LEO-020"), "Explicit inspection preserves even unavailable selected edge")
	visible_test.selection_kind = "node"
	visible_test.selection_id = "MERIDIAN"
	visible_test._update_visibility()
	check(not visible_test._shown.has("LEO-020"), "Leaving explicit inspection removes unrelated glyph")
	check(visible_test._edge_visible("X01", {"X01": true}), "Verified indirect route retains edge without local HEO contact")
	visible_test.snapshot.edges["X01"].configured = true
	visible_test._update_visibility()
	check(visible_test._edge_visible("X01", {}), "Retained configured edge remains visible")
	visible_test.snapshot.edges["X01"].configured = false
	visible_test.snapshot.edges["X01"].connection.operation = {"phase": "IN_FLIGHT"}
	visible_test._update_visibility()
	check(visible_test._edge_visible("X01", {}), "Pending control edge remains visible")
	visible_test.snapshot.edges["X01"].connection.operation = {}
	visible_test.preview_nodes = ["HEO-002"]
	visible_test.eligible_edges = ["X01", "X02"]
	visible_test._update_visibility()
	check(visible_test._edge_visible("X01", {}) and not visible_test._edge_visible("X02", {}) and not visible_test._shown.has("LEO-020"), "Only predicted compatible next hops shown during BUILD")
	visible_test.snapshot.edges["X02"].predicted = true
	visible_test._update_visibility()
	check(visible_test._edge_visible("X02", {}) and visible_test._shown.has("LEO-020"), "Available remote candidate revealed without local visibility")
	visible_test.preview_nodes.append("RLY-01")
	visible_test.preview_edges = ["X01"]
	visible_test.eligible_edges.clear()
	visible_test._update_visibility()
	check(visible_test._edge_visible("X01", {}) and not visible_test._edge_visible("X02", {}) and not visible_test._shown.has("LEO-020"), "New endpoint drops old candidates without accumulated pins")
	visible_test.preview_nodes.clear()
	visible_test.preview_edges.clear()
	visible_test._update_visibility()
	check(not visible_test._edge_visible("X01", {}), "Ending construction restores idle filter")
	visible_test.free()
	check(app.station_session.state.network.export_state() == original_network, "Pan changes no simulation state")
	map.set_pan(NetworkPage.NetworkMap.DEFAULT_PAN)
	var first_edge: String = app._network._ids("edge")[0]
	app._network.select_item("edge", first_edge)
	check(app._network.selection_kind == "edge" and app._network.selected_id == first_edge, "MFD link selection follows current directory order")
	check(not app.station_session.state.network.readings().edges[first_edge].configured and app.station_session.state.network.export_state() == original_network, "Selecting an edge does not establish it")
	app._network.select_item("node","ORB-01")
	check(not app._network._connection_rows.has("S01"), "Default inspection hides unconfigured speculative connection")
	app._network._all_links_button.set_pressed_no_signal(true)
	app._network._all_links_button.toggled.emit(true)
	_comms_button(app._network._connection_rows["S01"])
	check(app._network.selected_id == "S01" and not app._network.command_slots().has(3), "Node register edge selection requires explicit local access")
	check(not app.station_session.state.network.readings().edges["S01"].configured, "No automatic satellite establishment")
	map.set_pan(1160.0)
	app._network._map.selected.emit("node","RLY-01")
	check(is_equal_approx(map.pan, 1160.0), "Map selection does not recenter a visible node near its edge")
	app._network.select_item("node","WX-01")
	check(app._network._title.text.contains("WX-01") and app._network._record.text.contains("NO STATUS REPORT"), "No invented remote telemetry")
	var selected_pan: float = app._network._map.pan
	check(selected_pan > NetworkPage.NetworkMap.DEFAULT_PAN, "Inspecting offscreen ground node focuses terrain")
	for id in Palettes.IDS:
		app.preferences.palette = id
		app._render()
		check(app._network.palette_id == id and app._network.selected_id == "WX-01" and app._network._map.pan == selected_pan, "Map palette, selection and pan preserved")
	app.preferences.palette = "spacecraft_blue"
	app._render()
	_right_click()
	check(app.page == "communications", "Network right-click back")
	app._dispatch(9)
	# Exercise the electrical instrument through actual navigation and model changes.
	_tap_button_signals(app.shell.buttons[1])
	check(app.page == "electrical" and is_instance_valid(app._electrical_overview), "Electrical pointer navigation")
	check(app.shell.buttons[9].command == "BACK" and app.shell.buttons[1].subsystem_active and app.shell.buttons[8].command == "NETWORK", "Fixed subsystem navigation and retained side rail")
	app._electrical_overview.command_requested.emit("inspect_power_management", "")
	check(app.page == "power_management" and app._power_management.selected_source == "geothermal", "Management navigation")
	check(is_instance_valid(app._balance_header) and ElectricalOverview.balance_metrics(app._balance_snapshot)[1].label == "DEL / DEMAND", "Shared station demand header on management")
	check(app._balance_axes.size() == 3 and app._balance_states.size() == 3, "All diagnostic annunciators include named states")
	# Header width is assigned by the deferred container layout.
	await process_frame
	await process_frame
	var balance_motion := InputEventMouseMotion.new()
	balance_motion.position = ElectricalOverview.diagnostic_rect(app._balance_header.size.x).get_center() * ElectricalOverview.header_scale(app._balance_header.size.x)
	app._balance_header.gui_input.emit(balance_motion)
	check(app._balance_hot and app._balance_header.tooltip_text.is_empty() and app._balance_header.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND, "Shared electrical header retains hover without legacy popup")
	app._clear_balance_hover()
	check(ElectricalOverview.DIAGNOSTIC_RECT.size.x < 324.0 and ElectricalOverview.DIAGNOSTIC_RECT.size.x > 88.0 and ElectricalOverview.POWER_START > ElectricalOverview.DIAGNOSTIC_RECT.end.x, "Compact diagnostic block retains room for named states")
	check(ElectricalOverview.HEADER_SIZE.y < 52.0 and app._balance_header.custom_minimum_size.y == ElectricalOverview.HEADER_SIZE.y, "Compact shared strip reduces subsystem minimum height")
	for width in [800.0, 960.0, 1366.0, 2560.0]:
		var diag_rect: Rect2 = ElectricalOverview.diagnostic_rect(width)
		var power_left: float = ElectricalOverview.POWER_START + ElectricalOverview.header_right_shift(width)
		check(is_equal_approx(power_left - diag_rect.end.x, ElectricalOverview.DIAGNOSTIC_GAP), "Annunciator stays adjacent to right-aligned power register")
	var ux_model = app.station_session.state.electrical
	var source_drag_before: Dictionary = ux_model.readings()
	app._power_management._drag_source = "diesel"
	app._power_management._drop_source = "geothermal"
	app._power_management._sync_drop_preview()
	check(source_drag_before == ux_model.readings(), "Source order preview nonmutating")
	_right_click()
	check(app.page == "power_management" and app._power_management._drag_source.is_empty(), "Source drag cancellation")
	app._power_management._drop_order("diesel", "geothermal")
	check(ux_model.readings().source_order[0] == "diesel", "Pointer source drop")
	app._power_management._drop_order("diesel", "BAT-B")
	app._power_management.select_source("geothermal")
	check(app._power_management._setting_help.text.begins_with("GT-01:"), "Selected generator help")
	app._power_management._field_rows[1].select.pressed.emit()
	check(app._power_management._setting_help.text.begins_with("GT-02:"), "MFD selection changes generator help")
	app._power_management._field_rows[0].select.pressed.emit()
	app._power_management._drag_start(0)
	app._power_management._field_rows[0].slider.value = 55.0
	app._power_management._drag_end(true, 0)
	check(app.station_session.state.electrical.readings().generators[0].output_limit_kw == 55.0, "Direct slider supports larger adjustments")
	app._power_management._drag_start(0)
	app._power_management._field_rows[0].slider.value = 60.0
	app._power_management._drag_end(true, 0)

	app._power_management._source_rows["BAT-A"].select.pressed.emit()
	check(app._power_management.selected_source == "BAT-A", "Pointer selects primary battery")
	check(app._power_management._policy_meter.visible and is_equal_approx(app._power_management._policy_meter.fraction, ux_model.readings().banks[0].soc), "Policy meter shows actual SOC")
	var help_before: Dictionary = app.station_session.state.electrical.readings()
	var help_prefixes := ["Protects", "Charging stops", "Maximum combined", "Maximum AC", "Allows spare geothermal", "Allows spare diesel"]
	for i in range(help_prefixes.size()):
		app._power_management._field_rows[i].select.pressed.emit()
		check(app._power_management._setting_help.text.begins_with(help_prefixes[i]), "Context help for battery setting " + str(i))
	check(help_before == app.station_session.state.electrical.readings(), "Reading help does not change model")
	app._power_management._field_rows[4].select.pressed.emit()
	check(app._power_management._setting_help.text.begins_with("Allows spare geothermal"), "MFD selection changes battery help")
	app._power_management._source_rows["BAT-B"].select.pressed.emit()
	check(app._power_management._setting_help.text.begins_with("Protects"), "Backup battery help")
	app._power_management._source_rows["diesel"].select.pressed.emit()
	check(app._power_management._setting_help.text.begins_with("DG-01:"), "Diesel limit help")
	app._power_management._source_rows["BAT-A"].select.pressed.emit()
	app._power_management._field_rows[0].plus.pressed.emit()
	check(app.station_session.state.electrical.readings().banks[0].reserve_pct == 1.0, "Pointer reserve adjustment")
	# Slider previews do not modify the simulation before commit.
	var reserve_row: Dictionary = app._power_management._field_rows[0]
	app._power_management._drag_start(0)
	reserve_row.slider.value = 17.0
	check(app.station_session.state.electrical.readings().banks[0].reserve_pct == 1.0, "Slider preview preserves committed reserve")
	check(is_equal_approx(app._power_management._policy_meter.reserve, 0.17), "Reserve meter previews slider")
	app._refresh_overview()
	check(is_equal_approx(app._power_management._policy_meter.reserve, 0.17), "Mixed slider and toggle rows refresh during drag")
	app._power_management._drag_end(true, 0)
	check(app.station_session.state.electrical.readings().banks[0].reserve_pct == 17.0, "Slider commit")
	app.station_session.electrical_command("reserve_pct", "BAT-A", 0.0)
	var target_row: Dictionary = app._power_management._field_rows[1]
	app._power_management._drag_start(1)
	target_row.slider.value = 80.0
	app._refresh_overview()
	check(is_equal_approx(app._power_management._policy_meter.target, 0.8) and app.station_session.state.electrical.readings().banks[0].target_pct == 100.0, "Target preview survives refresh without commit")
	var native_cancel := InputEventKey.new()
	native_cancel.keycode = KEY_F22
	native_cancel.pressed = true
	app._input(native_cancel)
	check(app.page == "power_management" and is_equal_approx(app._power_management._policy_meter.target, 1.0) and target_row.slider.value == 100.0, "Native BACK cancels slider preview in place")
	app._power_management._drag_end(true, 1)
	check(app.station_session.state.electrical.readings().banks[0].target_pct == 100.0, "Late slider release cannot commit cancelled preview")
	_tap_button_signals(app._power_management._source_up)
	check(app.station_session.state.electrical.readings().source_order[0] == "BAT-A", "MFD reorder")
	var before_held_order: Dictionary = app.station_session.state.electrical.readings()
	app._power_management._source_down.button_down.emit()
	app._power_management.select_source("geothermal")
	app._power_management._source_down.pressed.emit()
	check(app.station_session.state.electrical.readings() == before_held_order, "Held move cannot act on newly selected source")
	app._power_management.select_source("BAT-A")
	app._power_management._source_down.button_down.emit()
	check(app._power_management.cancel_preview(), "Cancel held source move")
	app._power_management._source_down.pressed.emit()
	check(app.station_session.state.electrical.readings() == before_held_order, "Cancelled source move cannot commit")
	app._power_management._source_down.button_down.emit()
	app._power_management._source_down.pressed.emit()
	check(app.station_session.state.electrical.readings().source_order[0] == "geothermal", "Direct move down restores dispatch order")
	app._power_management._source_up.button_down.emit()
	app._power_management._source_up.pressed.emit()
	check(app.station_session.state.electrical.readings().source_order[0] == "BAT-A" and app._power_management._source_up.disabled, "Direct move up honors order boundary")
	app._power_management._drop_order("BAT-A", "geothermal")
	check(app.station_session.state.electrical.readings().source_order[0] == "geothermal", "Pointer reorder restores default")
	app._power_management._field_rows[5].toggle.pressed.emit()
	check(app.station_session.state.electrical.readings().banks[0].diesel_charge, "Pointer charge policy")
	app._power_management._field_rows[5].toggle.pressed.emit()
	check(not app.station_session.state.electrical.readings().banks[0].diesel_charge, "MFD charge toggle")
	app._dispatch(9)
	check(app.page == "electrical", "Management back")
	check(app.shell.buttons[7].command == "CONFIG" and app.shell.buttons[8].command == "NETWORK" and app.shell.buttons[9].command == "BACK", "All three side positions retain fixed global navigation")
	var diag_before: Dictionary = app.station_session.state.electrical.readings()
	await process_frame # Let the root schematic receive its fitted hit geometry.
	_click_balance(app)
	check(app.page == "diagnostics" and app._diagnostics_page._report == app.station_session.state.electrical_report(), "Pointer annunciator opens model diagnostics")
	check(ElectricalOverview.balance_metrics(app._balance_snapshot)[1].value == "%.1f / %.1f kW" % [diag_before.served_kw, diag_before.demand_kw], "Diagnostic header reports actual station demand")
	check(app._balance_states == [app.station_session.state.electrical_report().service.state, app.station_session.state.electrical_report().condition.state, app.station_session.state.electrical_report().resilience.state], "Header uses actual diagnostic states")
	check(app._diagnostics_page._axes.service.value.text.contains("SERVED"), "Service axis shown")
	check(app._diagnostics_page._axes.resilience.value.text.contains("REDUCED"), "Resilience axis shown independently")
	var finding_page = app._diagnostics_page
	for i in range(finding_page.finding_count()):
		if finding_page.selected_finding_target() == "AUX-01":
			break
		finding_page.cycle_finding(1)
	check(finding_page.selected_finding_target() == "AUX-01", "Current buffer finding has exact installed target")
	if finding_page.selected_finding_target() == "AUX-01":
		finding_page.inspect_finding()
		check(app.page == "auxiliary" and not app._auxiliary_page._local_view, "Native finding inspection opens buffer")
		_right_click()
		check(app.page == "electrical" and diag_before == ux_model.readings(), "Finding inspection BACK follows electrical parent")
		await process_frame
		_click_balance(app)
		check(app._diagnostics_page.selected_finding_target() == "AUX-01", "Reopened diagnostics retains finding selection")
	if app._diagnostics_page.can_page(1):
		app._diagnostics_page.change_page(1)
		check(app._diagnostics_page._page == 1, "MFD older events")
		app._diagnostics_page._newer.pressed.emit()
		check(app._diagnostics_page._page == 0, "Pointer newer events")
	check(diag_before == app.station_session.state.electrical.readings(), "Diagnostics navigation nonmutating")
	# Detached event fixtures exercise paging under append and bounded eviction.
	var history_fixture: Array[Dictionary] = []
	for sequence in range(1, 129):
		history_fixture.append({"sequence": sequence, "scenario_seconds": 0, "severity": 0,
			"target": "GT-01", "channel": "CONTACT", "previous": "OPEN", "value": "CLOSED"})
	app._diagnostics_page.refresh(app.station_session.state.electrical_report(), history_fixture.duplicate(true))
	app._diagnostics_page.change_page(1)
	var anchor_sequence: int = app._diagnostics_page._event_at(0).sequence
	history_fixture.pop_front()
	history_fixture.append({"sequence": 129, "scenario_seconds": 1, "severity": 0,
		"target": "GT-01", "channel": "CONTACT", "previous": "CLOSED", "value": "OPEN"})
	app._diagnostics_page.refresh(app.station_session.state.electrical_report(), history_fixture.duplicate(true))
	check(app._diagnostics_page._event_at(0).sequence == anchor_sequence, "Historical window anchored during live append and eviction")
	var saved_history: Dictionary = app._diagnostics_page.position()
	app._diagnostics_page.restore_position({"anchor": 1, "selection": 1, "offset": 127})
	check(app._diagnostics_page._event_at(5).sequence == 2 and app._diagnostics_page.selected_target().is_empty(), "Evicted event falls back to oldest retained window")
	app._diagnostics_page.restore_position(saved_history)
	check(app._diagnostics_page._event_at(0).sequence == anchor_sequence, "Saved history window restored")
	while app._diagnostics_page.can_page(-1):
		app._diagnostics_page.change_page(-1)
	app._diagnostics_page.refresh(app.station_session.state.electrical_report(), app.station_session.state.electrical_diagnostics.history())
	# Produce a real recorded transition with an existing equipment destination.
	app.station_session.electrical_command("local_aux_route", "AUX-DG", "OFF")
	app.station_session.electrical_command("local_aux_route", "AUX-DG", "AUTO-B")
	var diag_page = app._diagnostics_page
	var link_row := -1
	for i in range(diag_page._row_targets.size()):
		if diag_page._row_targets[i] == "AUX-DG":
			link_row = i
			break
	check(link_row >= 0, "Auxiliary route event provides direct link")
	if link_row >= 0:
		var link_before: Dictionary = ux_model.readings()
		diag_page._rows[link_row].pressed.emit()
		check(app.page == "auxiliary" and app._auxiliary_page._local_view and app._auxiliary_page._local_id == "AUX-DG", "Event opens exact local reserve")
		_right_click()
		check(app.page == "electrical" and link_before == ux_model.readings(), "Event inspection BACK follows electrical parent")
		await process_frame
		_click_balance(app)
		check(app._diagnostics_page.selected_target() == "AUX-DG", "Reopened diagnostics retains event selection")
		app._diagnostics_page.inspect_selected()
		check(app.page == "auxiliary", "Pointer inspect opens selected event")
		app._dispatch(9)
		await process_frame
		_click_balance(app)
	app._dispatch(9)
	await process_frame
	var header_hit := InputEventMouseButton.new()
	header_hit.button_index = MOUSE_BUTTON_LEFT
	header_hit.position = ElectricalOverview.diagnostic_rect(app._electrical_overview.size.x).get_center() * ElectricalOverview.header_scale(app._electrical_overview.size.x)
	header_hit.pressed = true
	app._electrical_overview._gui_input(header_hit)
	header_hit.pressed = false
	app._electrical_overview._gui_input(header_hit)
	check(app.page == "diagnostics", "Pointer opens diagnostics")
	await process_frame
	_click_balance(app)
	if link_row >= 0:
		app._diagnostics_page._rows[link_row].pressed.emit()
	check(app.page == "auxiliary" and app._auxiliary_page._aux.mode == "ISOLATED", "Pointer diagnostic link opens the auxiliary instrument")
	app._auxiliary_page._buffer_tab.pressed.emit()
	app._auxiliary_page._modes["MANUAL"].pressed.emit()
	check(app.station_session.state.electrical.readings().auxiliary.mode == "MANUAL", "Pointer manual mode")
	app._auxiliary_page._ports["A"].pressed.emit()
	check(not app.station_session.state.electrical.readings().auxiliary.outputs.A, "MFD A port isolation")
	app._auxiliary_page._ports["A"].pressed.emit()
	check(app.station_session.state.electrical.readings().auxiliary.outputs.A, "Pointer restores A port")
	app._auxiliary_page._feeds["B"].pressed.emit()
	check(app.station_session.state.electrical.readings().auxiliary.charge_feed == "B", "MFD charge feed")
	app._auxiliary_page._feeds["A"].pressed.emit()
	app._auxiliary_page._more.pressed.emit()
	check(app.station_session.state.electrical.readings().auxiliary.auto_seconds == 31, "MFD timeout adjustment")
	app._auxiliary_page._less.pressed.emit()
	check(app.station_session.state.electrical.readings().auxiliary.auto_seconds == 30, "Pointer timeout adjustment")
	app._auxiliary_page._modes["ISOLATED"].pressed.emit()
	check(app._auxiliary_page._aux.mode == "ISOLATED" and app._auxiliary_page._ports["A"].disabled, "Isolation inhibits ports")
	app._auxiliary_page._local_tab.pressed.emit()
	app._auxiliary_page._local_rows["AUX-CTRL"].pressed.emit()
	check(app._auxiliary_page._local_view and app._auxiliary_page._local_id == "AUX-CTRL", "Pointer local reserve tab selects protected control reserve")
	check(app._auxiliary_page._local_record().route == "PROTECTED" and app._auxiliary_page._source_buttons["A+B"].visible, "Protected route default and accessible")
	check(app._auxiliary_page._local_reading.text.contains("NET") and app._auxiliary_page._local_reading.text.contains("CHARGE:"), "Local reserve net and charging diagnostics")
	var graph_before: Dictionary = ux_model.readings()
	check(app._auxiliary_page._route_graph.local.id == "AUX-CTRL" and app._auxiliary_page._route_graph._configured("A", "PROTECTED") and app._auxiliary_page._route_graph._configured("B", "PROTECTED"), "Protected graph has two configured paths")
	var route_graph = app._auxiliary_page._route_graph
	var route_key: Array = route_graph._visual_key
	var graph_snapshot: Dictionary = route_graph.snapshot.duplicate(true)
	graph_snapshot.fuel_l -= 0.1
	route_graph.update_readings(route_graph.local, graph_snapshot, route_graph.pending)
	check(is_same(route_key, route_graph._visual_key), "Unrelated resource changes retain auxiliary route diagram")
	graph_snapshot = graph_snapshot.duplicate(true)
	graph_snapshot.buses.A.energized = not graph_snapshot.buses.A.energized
	route_graph.update_readings(route_graph.local, graph_snapshot, route_graph.pending)
	check(route_key != route_graph._visual_key, "Auxiliary bus state invalidates route diagram")
	app._auxiliary_page._route_graph.source_selected.emit("PV")
	check(app._auxiliary_page._pending_route == "PV" and graph_before == ux_model.readings(), "Graph source preview does not route")
	app._auxiliary_page._route_graph.source_selected.emit("A")
	check(app._auxiliary_page._pending_route == "AUTO-A" and graph_before == ux_model.readings(), "Single-bus selection from protected mode")
	app._auxiliary_page._policy_buttons["REC"].pressed.emit()
	check(app._auxiliary_page._pending_route == "REC-A" and graph_before == ux_model.readings(), "Independent charging policy preview")
	app._auxiliary_page._cancel_button.pressed.emit()
	check(app._auxiliary_page._pending_route.is_empty(), "Cancel route preview")
	app._auxiliary_page._source_buttons["PV"].pressed.emit()
	check(app.shell.buttons[9].command == "BACK", "Fixed BACK caption remains visible during route preview")
	_right_click()
	check(app.page == "auxiliary" and app._auxiliary_page._pending_route.is_empty() and graph_before == ux_model.readings(), "Right-click cancels route without leaving page")
	app._auxiliary_page._source_buttons["PV"].pressed.emit()
	app._dispatch(9)
	check(app.page == "auxiliary" and app.shell.buttons[9].command == "BACK" and graph_before == ux_model.readings(), "F10 cancels route preview in place while retaining fixed BACK caption")
	app._auxiliary_page._source_buttons["OFF"].pressed.emit()
	_tap_button_signals(app._auxiliary_page._apply_button)
	app._auxiliary_page._source_buttons["A+B"].pressed.emit()
	check(app._auxiliary_page._pending_route == "PROTECTED", "MFD previews protected dual input")
	_tap_button_signals(app._auxiliary_page._apply_button)
	check(app._auxiliary_page._local_record().route == "PROTECTED", "MFD restores protected input")
	app._auxiliary_page._local_rows["AUX-DG"].pressed.emit()
	check(app._auxiliary_page._local_id == "AUX-DG", "MFD local reserve selection")
	check(not app._auxiliary_page._source_buttons["A+B"].visible, "Protected route only available for controls")
	var route_before: Dictionary = app.station_session.state.electrical.readings()
	app._auxiliary_page._source_buttons["A"].pressed.emit()
	app._auxiliary_page._policy_buttons["REC"].pressed.emit()
	check(route_before == app.station_session.state.electrical.readings(), "Route preview nonmutating")
	_tap_button_signals(app._auxiliary_page._apply_button)
	check(app._auxiliary_page._local_record().route == "REC-A", "MFD confirms route")
	app._auxiliary_page._source_buttons["PV"].pressed.emit()
	_tap_button_signals(app._auxiliary_page._apply_button)
	check(app.station_session.state.electrical.readings().solar_target == "AUX-DG", "Pointer selects exclusive PV route")
	app._auxiliary_page._source_buttons["B"].pressed.emit()
	app._auxiliary_page._policy_buttons["AUTO"].pressed.emit()
	_tap_button_signals(app._auxiliary_page._apply_button)
	app.station_session.electrical_command("solar_a", "PV-CTRL")
	app._auxiliary_page._local_rows["AUX-GEO"].pressed.emit()
	check(app._auxiliary_page._local_id == "AUX-GEO", "Pointer reserve selection")
	app._auxiliary_page._buffer_tab.pressed.emit()
	check(not app._auxiliary_page._local_view, "Pointer returns to station buffer tab")
	app._dispatch(9)
	check(app.page == "electrical", "Auxiliary back")
	await process_frame
	check(app._electrical_overview._hit_regions().any(func(region: Dictionary) -> bool: return region.action == "inspect_selected" and region.target == "AUX-01"), "Auxiliary schematic direct inspection target")
	# Exercise live routes, restore normal supply before isolating AUX.
	var aux_model = app.station_session.state.electrical
	aux_model.set_auxiliary_setting("aux_mode", "MANUAL")
	aux_model.set_geothermal_factor(0.0)
	aux_model.set_connected("BAT-A", false)
	app._refresh_overview()
	var aux_route := _route(app._electrical_overview._effects.geometry.routes, "AUX-01/A/AC")
	check(not aux_route.is_empty() and aux_route.from.y < aux_route.to.y, "Live AUX output flows toward A")
	check(not _has_route(app._electrical_overview._effects.geometry.routes, "BT-01"), "AUX does not invent tie motion")
	aux_model.set_geothermal_factor(1.0)
	aux_model.set_connected("BAT-A", true)
	aux_model.set_auxiliary_setting("aux_mode", "ISOLATED")
	app._refresh_overview()
	check(not _has_route(app._electrical_overview._effects.geometry.routes, "AUX-01/A/AC"), "Isolated AUX has no flow")
	var model = app.station_session.state.electrical
	# Stable fully charged fixture for unchanged-flow animation assertions.
	preload("res://tests/logistics_owner_checks.gd").fully_charge_for_fixture(app.station_session.state.logistics, app.station_session.state.scenario_seconds())
	app.station_session.state.refresh_communications_power()
	app._refresh_overview()
	var snapshot: Dictionary = app._electrical_overview._readings
	var residual_initial: float = model.consumer_reading("RESIDUAL").requested_kw
	check(snapshot == model.readings(), "Instrument starts from complete model snapshot")
	check(snapshot.consumers.size() == 25 and is_equal_approx(snapshot.demand_kw, 100.0), "Installed communications and logistics base loads conserve nominal demand")
	check(model.consumer_reading("HF-01").description == "HF TRANSCEIVER" and model.consumer_reading("HTG-01").description == "SAT-01 HEATER", "Installed consumer descriptions")
	check(preload("res://ui/electrical_distribution.gd").consumer_power(0.08) == "80 W" and preload("res://ui/electrical_distribution.gd").consumer_power(2.0) == "2.00 kW", "Scale-aware consumer units")
	var instrument = app._electrical_overview
	check(instrument._interaction_canvas.get_parent() == instrument and instrument._interaction_canvas.mouse_filter == Control.MOUSE_FILTER_IGNORE and instrument._interaction_canvas.draw.is_connected(instrument._draw_interactions), "POWER interaction overlay is independent and non-interactive")
	check(instrument._draw_regions.size() == 4, "Production schematic uses four native geometry surfaces")
	for region in instrument._draw_regions:
		check(region.target.get_parent() == instrument and region.target.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Regional schematic geometry cannot consume input")
	check(instrument._text_canvas.get_parent() == instrument and instrument._text_canvas.mouse_filter == Control.MOUSE_FILTER_IGNORE and instrument._text_canvas.draw.is_connected(instrument._draw_direct_text), "Cached schematic text is drawn in the main viewport")
	instrument._rebuild_static_cache()
	check(not instrument._geometry_commands.is_empty() and not instrument._text_commands.is_empty(), "Static cache records shapes and text separately")
	var geometry_commands: Array = instrument._geometry_commands
	var text_commands: Array = instrument._text_commands
	var numeric_only: Dictionary = snapshot.duplicate(true)
	numeric_only.ac_generation_kw += 0.2
	instrument.refresh(numeric_only)
	instrument._rebuild_static_cache()
	check(is_same(geometry_commands, instrument._geometry_commands) and is_same(text_commands, instrument._text_commands) and instrument._header_key[0] == instrument.balance_metrics(numeric_only), "Header-only reading changes retain geometry and body lettering")
	instrument.refresh(snapshot)
	instrument._rebuild_static_cache()
	var tiny: Dictionary = snapshot.duplicate(true)
	tiny.buses.A.local_charge_kw = 0.0
	instrument.refresh(tiny)
	instrument._rebuild_static_cache()
	var zero_key: Array = instrument._static_key
	var zero_shapes: Array = instrument._geometry_commands
	var small_flow: Dictionary = tiny.duplicate(true)
	small_flow.buses.A.local_charge_kw = 0.003
	instrument.refresh(small_flow)
	instrument._rebuild_static_cache()
	check(zero_key != instrument._static_key and zero_shapes != instrument._geometry_commands, "Sub-display-precision local auxiliary flow invalidates geometry")
	instrument.refresh(snapshot)
	instrument._rebuild_static_cache()
	var condition: Dictionary = snapshot.duplicate(true)
	condition.generators[0].health = 1.0
	condition.geothermal_factor = 1.0
	var healthy_key: Array = instrument._static_signature(condition)
	condition.generators[0].health = 0.9
	check(healthy_key != instrument._static_signature(condition), "Generator condition glyph participates in static signature")
	var operation: Dictionary = snapshot.duplicate(true)
	operation.generators[0].running = false
	operation.generators[0].startup_remaining = 0
	operation.generators[0].startup_result = ""
	var stopped_key: Array = instrument._static_signature(operation)
	operation.generators[0].startup_result = "ABORTED / TEST"
	check(stopped_key != instrument._static_signature(operation), "Generator aborted-start glyph invalidates static presentation")
	var cached_regions: Array = instrument._hit_regions()
	check(is_same(cached_regions, instrument._hit_regions()), "POWER mouse hit regions reuse cached layout")
	var hover_motion := InputEventMouseMotion.new()
	hover_motion.position = ElectricalOverview.diagnostic_rect(instrument.size.x).get_center() * ElectricalOverview.header_scale(instrument.size.x)
	instrument._gui_input(hover_motion)
	check(instrument._hover_target == "diagnostics" and not instrument._hover_hint().is_empty() and instrument.tooltip_text.is_empty() and instrument.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND, "Electrical hover retains contextual hint and cursor without popup")
	instrument._clear_hover()
	check(instrument._hover_target.is_empty() and instrument.tooltip_text.is_empty() and instrument.mouse_default_cursor_shape == Control.CURSOR_ARROW, "Electrical hover clears without popup")
	var unrelated_regions: Dictionary = snapshot.duplicate(true)
	unrelated_regions.fuel_l -= 0.1
	instrument.refresh(unrelated_regions)
	check(is_same(cached_regions, instrument._hit_regions()), "POWER unrelated telemetry retains hit regions")
	var contact_regions: Dictionary = snapshot.duplicate(true)
	contact_regions.tie.closed = not contact_regions.tie.closed
	instrument.refresh(contact_regions)
	check(not is_same(cached_regions, instrument._hit_regions()), "POWER contact change invalidates hit regions")
	instrument.refresh(snapshot)
	instrument.select_equipment("GT-01")
	var ready_regions: Array = instrument._hit_regions()
	var changed_operation: Dictionary = snapshot.duplicate(true)
	changed_operation.generators[0].running = false
	changed_operation.generators[0].startup_remaining = 2
	instrument.refresh(changed_operation)
	var startup_regions: Array = instrument._hit_regions()
	check(not is_same(ready_regions, startup_regions) and startup_regions.any(func(region: Dictionary) -> bool: return region.key == "ctx:operate" and region.hint == "ABORT START" and region.action == "stop"), "Selected generator startup changes exact context binding")
	instrument.refresh(snapshot)
	instrument.select_equipment("")
	instrument._rebuild_static_cache()
	# Independent detail painters consume the same detached reading.
	for category in ["storage", "solar", "switchgear"]:
		var diagram = preload("res://ui/electrical_control_page.gd").EquipmentDiagram.new("amber", category)
		root.add_child(diagram)
		diagram.size = Vector2(480, 340)
		diagram.refresh(snapshot, "")
		var detail_key: Array = diagram._key
		var detail_reading: Dictionary = snapshot.duplicate(true)
		match category:
			"storage": detail_reading.banks[0].usable_kwh += 0.1
			"solar": detail_reading.panels[0].available_kw += 0.00000001
			"switchgear": detail_reading.buses.A.local_charge_kw += 0.1
		diagram.refresh(detail_reading, "")
		check(is_same(detail_key, diagram._key), "Unshown or sub-display readings retain " + category + " diagram")
		var changed_detail: Dictionary = detail_reading.duplicate(true)
		match category:
			"storage": changed_detail.banks[0].connected = not changed_detail.banks[0].connected
			"solar": changed_detail.panels[0].connected = not changed_detail.panels[0].connected
			"switchgear": changed_detail.tie.closed = not changed_detail.tie.closed
		diagram.refresh(changed_detail, "")
		check(detail_key != diagram._key, "Contact change invalidates " + category + " diagram")
		root.remove_child(diagram)
		diagram.queue_free()
	var meter = preload("res://ui/power_management.gd").EnergyMeter.new("amber")
	root.add_child(meter)
	meter.size = Vector2(180, 20)
	meter.update_values(0.5, 0.1, 0.9)
	var meter_key: Array = meter._visual_key
	meter.update_values(0.50000001, 0.1, 0.9)
	check(is_same(meter_key, meter._visual_key) and meter.fraction == 0.50000001, "Gauge ignores subpixel redraw while retaining exact value")
	meter.update_values(0.5, 0.2, 0.9)
	check(meter_key != meter._visual_key, "Gauge policy marker change invalidates drawing")
	root.remove_child(meter)
	meter.update_values(0.6, 0.2, 0.9)
	check(meter.fraction == 0.6 and meter._visual_key.is_empty(), "Detached meter accepts latest readings without accessing screen transform")
	meter.queue_free()
	var initial_routes: Array = instrument._effects.geometry.routes
	check(instrument._effects.is_processing() and not initial_routes.is_empty(), "Active instrument animates")
	check(_has_route(initial_routes, "GT-01") and _has_route(initial_routes, "BAT-A/AC"), "Generating and charging paths animate")
	check(not _has_route(initial_routes, "GT-03") and not _has_route(initial_routes, "DG-01") and not _has_route(initial_routes, "BT-01"), "Standby and open tie do not animate")
	var charging_route := _route(initial_routes, "BAT-A/AC")
	check(charging_route.from.y < charging_route.to.y, "Battery charge motion downward")
	var phase_before: float = instrument._effects.phase
	instrument._effects._process(0.2)
	check(instrument._effects.phase > phase_before and snapshot == model.readings(), "Visual phase cannot change model")
	var batches = instrument._effects._particles
	check(batches.tail_count > 0 and batches.dot_count > 0 and batches.tail_count <= batches._tail_buffer.size() / 8 and batches.dot_count <= batches._dot_buffer.size() / 8, "Particle batches have bounded live instances")
	check(instrument._effects._halos.visible and batches.visible, "Normal rendering enables both retained layers")
	var first_route: Dictionary = batches._routes[0]
	var reference_offset: float = fposmod(instrument._effects.phase * 52.0 + first_route.offset, 42.0)
	if reference_offset <= first_route.length:
		var expected_dot: Vector2 = first_route.start + first_route.direction * reference_offset
		check(Vector2(batches._dot_buffer[3], batches._dot_buffer[7]).is_equal_approx(expected_dot), "Batched dot uses original phase and direction")
	var allocated_particles: int = batches._tail_buffer.size()
	model.set_geothermal_factor(0.0)
	app._refresh_overview()
	check(batches._tail_buffer.size() >= allocated_particles, "Route changes retain or grow particle buffers rather than shrink")
	var before_changed_geometry: Array = instrument._geometry_commands
	instrument._rebuild_static_cache()
	check(before_changed_geometry != instrument._geometry_commands, "Changed generator and battery states invalidate cached geometry")
	var discharging_route := _route(instrument._effects.geometry.routes, "BAT-A/AC")
	check(not discharging_route.is_empty() and discharging_route.from.y > discharging_route.to.y, "Battery discharge motion reverses")
	check(_has_route(instrument._effects.geometry.routes, "BAT-A/DC") and instrument._readings.banks[0].storage_power_kw < 0.0, "Solar input animates during battery discharge")
	model.set_geothermal_factor(1.0)
	app._refresh_overview()
	# Solar routing is independent of AC isolation; animate only selected output.
	model.set_battery_energy("BAT-B", 99.0)
	model.set_solar_target("BAT-B")
	app._refresh_overview()
	var solar_route := _route(instrument._effects.geometry.routes, "BAT-B/DC")
	check(not solar_route.is_empty() and solar_route.from.x < solar_route.to.x, "Solar motion toward isolated backup")
	check(not _has_route(instrument._effects.geometry.routes, "BAT-A/DC"), "Unselected solar path static")
	model.set_solar_target("BAT-A")
	model.set_battery_energy("BAT-B", 100.0)
	# Protected dual-input charging really uses B even with no feeder load.
	model.set_tie_closed(true)
	app._refresh_overview()
	check(_has_route(instrument._effects.geometry.routes, "BT-01"), "Protected control charging uses closed tie")
	# Select a single local charging input to establish a genuinely idle tie.
	model.set_local_aux_route("AUX-CTRL", "AUTO-A")
	app._refresh_overview()
	check(not _has_route(instrument._effects.geometry.routes, "BT-01"), "Closed idle tie has no motion")
	check(model.register_consumer("TEST-B", "FDR-02", 10.0), "Synthetic remote interface test consumer")
	app._refresh_overview()
	var forward_tie := _route(instrument._effects.geometry.routes, "BT-01")
	check(not forward_tie.is_empty() and forward_tie.from.x < forward_tie.to.x, "Tie particles follow A to B")
	model.set_consumer_request("TEST-B", 0.0)
	model.set_tie_closed(false)
	model.set_local_aux_route("AUX-CTRL", "PROTECTED")
	app._refresh_overview()
	var energy: float = snapshot.banks[0].stored_kwh
	# An energy-only change below display precision must not invalidate the
	# static drawing or replace the motion geometry. Full telemetry still updates.
	var static_before: Array = instrument._static_key.duplicate(true)
	var motion_before: Array = instrument._motion_key.duplicate(true)
	var geometry_before: Dictionary = instrument._effects.geometry
	var phase_at_tick: float = instrument._effects.phase
	app.station_session.advance(1.0)
	check(app._electrical_overview._readings.banks[0].stored_kwh > energy, "Instrument refreshes during simulation")
	check(instrument._motion_key == motion_before and is_same(instrument._effects.geometry, geometry_before), "Unchanged flow reuses animation geometry")
	check(instrument._effects.phase == phase_at_tick, "Telemetry tick does not reset animation phase")
	var below_display: Dictionary = instrument._readings.duplicate(true)
	below_display.banks[0].stored_kwh = 87.001
	below_display.banks[0].soc = 0.87001
	var equivalent: Dictionary = below_display.duplicate(true)
	equivalent.banks[0].stored_kwh = 87.002
	equivalent.banks[0].soc = 0.87002
	check(instrument._static_signature(below_display) == instrument._static_signature(equivalent), "Subpixel storage changes do not invalidate schematic")
	equivalent.banks[0].stored_kwh = 87.1
	equivalent.banks[0].soc = 0.871
	check(instrument._static_signature(below_display) != instrument._static_signature(equivalent), "Visible charge changes invalidate schematic")
	equivalent = below_display.duplicate(true)
	equivalent.tie.closed = not equivalent.tie.closed
	check(instrument._static_signature(below_display) != instrument._static_signature(equivalent), "Switch change invalidates schematic")
	check(instrument._static_signature(instrument._readings) == instrument._static_key, "Static key tracks displayed data")
	# The revised overview caches the actual visible local reserve and fuel
	# readings; a fractional deficit must not round away at high feeder loads.
	equivalent = instrument._readings.duplicate(true)
	equivalent.buses.A.generation_headroom_kw += 1.0
	check(instrument._static_signature(equivalent) != instrument._static_key, "Local reserve changes invalidate static display")
	equivalent = instrument._readings.duplicate(true)
	equivalent.fuel_l -= 1.0
	check(instrument._static_signature(equivalent) != instrument._static_key, "Fuel beside diesel refreshes")
	check(instrument._feeder_value({"served_kw": 149.9, "demand_kw": 150.0}) == "149.9/150.0", "Feeder display retains fractional deficit")
	check(not static_before.is_empty(), "Static cache initialized")
	model.set_geothermal_factor(0.0)
	model.set_connected("BAT-A", false)
	model.set_generator_running_for_scenario("DG-01", true)
	model.set_connected("DG-01", true)
	model.set_tie_closed(true)
	model.set_consumer_request("RESIDUAL", 190.0)
	model.set_solar_target("BAT-B")
	model.set_connected("FDR-02", false)
	model.set_feeder_bus("FDR-02", "A")
	model.set_connected("FDR-02", true)
	app.station_session.advance(1.0)
	snapshot = app._electrical_overview._readings
	check(snapshot == model.readings(), "Changed telemetry reflected")
	check(snapshot.tie.closed and snapshot.tie.power_kw < 0.0, "Live reversed tie flow")
	var reverse_tie := _route(instrument._effects.geometry.routes, "BT-01")
	check(not reverse_tie.is_empty() and reverse_tie.from.x > reverse_tie.to.x, "Tie particles follow B to A")
	check(not _has_route(instrument._effects.geometry.routes, "BAT-A/AC"), "Isolated battery path has no motion")
	model.set_tie_closed(false)
	app._refresh_overview()
	check(not _has_route(instrument._effects.geometry.routes, "BT-01"), "Opening tie immediately removes motion")
	model.set_tie_closed(true)
	app._refresh_overview()
	model.set_generator_running_for_scenario("DG-01", false)
	model.set_solar_factor(0.0)
	app._refresh_overview()
	check(instrument._effects.geometry.routes.is_empty() and not instrument._effects.is_processing(), "Fully inactive network stops animation")
	model.set_generator_running_for_scenario("DG-01", true)
	model.set_solar_factor(0.2)
	app._refresh_overview()
	check(snapshot.feeders[1].bus == "A" and snapshot.solar_target == "BAT-B", "Live feeder and charging route")
	check(snapshot.unserved_kw > 0.0 and snapshot.generators[0].status == "FAULT", "Live fault and deficit")
	for id in Palettes.IDS:
		app.preferences.palette = id
		app._render()
		check(app._electrical_overview.palette_id == id, "Electrical palette propagated")
		check(app._electrical_overview._readings == model.readings(), "Palette change preserves network")
		await process_frame
		app._electrical_overview.queue_redraw()
		await process_frame
	_right_click(Vector2(300, 200))
	check(app.page == "home" and app._overview._readings[0].text == "FAULT DETECTED", "Right-click from electrical overview reflects actual deficit")
	# Native input remains active when regular aliases are disabled.
	var key := InputEventKey.new()
	key.keycode = KEY_F16
	key.pressed = true
	app._input(key)
	check(app.page == "electrical", "Native electrical softkey")
	# Restore a known condition for operator command tests.
	model.set_geothermal_factor(1.0)
	model.set_consumer_request("RESIDUAL", residual_initial)
	model.set_connected("BAT-A", true)
	model.set_connected("DG-01", false)
	model.set_generator_running_for_scenario("DG-01", false)
	model.set_tie_closed(false)
	app._refresh_overview()
	var schematic = app._electrical_overview
	await process_frame
	var before_select: Dictionary = model.readings()
	var scale: float = minf(schematic.size.x / schematic.CANVAS.x, schematic.size.y / schematic.CANVAS.y)
	var local_point: Vector2 = (schematic.size - schematic.CANVAS * scale) * 0.5 + Vector2(304, 109) * scale
	var hit: Dictionary = schematic._target_at(local_point)
	check(hit.get("target") == "GT-03" and hit.get("action") == "select_equipment", "Scaled machine hit test")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = local_point
	schematic._gui_input(click)
	check(app.page == "electrical" and before_select == model.readings(), "Press alone does not operate")
	click.pressed = false
	schematic._gui_input(click)
	check(app.page == "electrical" and schematic.selected_id == "GT-03" and before_select == model.readings(), "Body selects without operating")
	check(schematic._context_actions().size() == 2, "Only meaningful contextual commands")
	_click_schematic(schematic, Vector2(20, 410))
	check(schematic.selected_id.is_empty() and before_select == model.readings(), "Blank click clears selection without operation")
	_click_schematic(schematic, Vector2(304, 109))
	_click_schematic(schematic, Vector2(710, 400))
	check(app.page == "electrical_control" and app._electrical_controls.selected_id == "GT-03", "Context inspect selects generator detail")
	check(ElectricalOverview.balance_metrics(app._balance_snapshot)[0].label == "AC OUT / AVAIL" and app._balance_heading() == "GEOTHERMAL", "Equipment header uses shared balance format")
	_right_click()
	check(app.page == "electrical" and app._electrical_overview.selected_id == "GT-03" and before_select == model.readings(), "Context inspection preserves selection")
	schematic = app._electrical_overview
	await process_frame
	_click_schematic(schematic, Vector2(710, 372))
	check(model.readings().generators[2].status == "STARTING" and not model.readings().generators[2].connected, "Explicit context startup")
	app.station_session.advance(30.0)
	check(model.readings().generators[2].running and not model.readings().generators[2].connected, "Startup completes without closing feeder")
	check(schematic._command_result.contains("ACCEPTED"), "Schematic command result visible")
	_click_schematic(schematic, Vector2(304, 156))
	check(model.readings().generators[2].connected and schematic._readings == model.readings(), "Separate feeder click closes and refreshes")
	_click_schematic(schematic, Vector2(710, 372))
	check(not model.readings().generators[2].running and model.readings().generators[2].connected, "Stop leaves feeder closed")
	_click_schematic(schematic, Vector2(304, 156))
	check(not model.readings().generators[2].connected, "Feeder opens independently")
	_click_schematic(schematic, Vector2(480, 166))
	check(model.readings().tie.closed, "Direct tie close")
	_click_schematic(schematic, Vector2(480, 166))
	check(not model.readings().tie.closed, "Direct tie open")
	_click_schematic(schematic, Vector2(800, 109))
	_click_schematic(schematic, Vector2(710, 372))
	check(model.readings().generators[3].status == "STARTING", "Direct diesel start request")
	app.station_session.advance(5.0)
	check(model.readings().generators[3].running and not model.readings().generators[3].connected, "Diesel startup completes")
	_click_schematic(schematic, Vector2(800, 156))
	check(model.readings().generators[3].connected, "Direct diesel feeder close")
	_click_schematic(schematic, Vector2(800, 156))
	_click_schematic(schematic, Vector2(710, 372))
	check(not model.readings().generators[3].connected and not model.readings().generators[3].running, "Direct diesel shutdown")
	var before_battery_inspect: Dictionary = model.readings()
	_click_schematic(schematic, Vector2(885, 274))
	check(app.page == "electrical_control" and app._electrical_controls.selected_id == "BAT-B" and before_battery_inspect == model.readings(), "Battery body inspects directly without switching")
	_right_click()
	schematic = app._electrical_overview
	await process_frame
	check(schematic.selected_id.is_empty(), "Direct inspection leaves no redundant context")
	_click_schematic(schematic, Vector2(885, 204))
	check(model.readings().banks[1].connected, "Direct battery connection")
	_click_schematic(schematic, Vector2(885, 204))
	check(not model.readings().banks[1].connected, "Direct battery isolation")
	var before_panel_inspect: Dictionary = model.readings()
	_click_schematic(schematic, Vector2(398, 360))
	check(app.page == "electrical_control" and app._electrical_controls.selected_id == model.readings().panels[0].id and before_panel_inspect == model.readings(), "Panel body inspects directly")
	_right_click()
	schematic = app._electrical_overview
	await process_frame
	_click_schematic(schematic, Vector2(398, 337))
	check(not model.readings().panels[0].connected, "Direct panel isolation")
	_click_schematic(schematic, Vector2(398, 337))
	model.set_solar_target("BAT-A")
	app._refresh_overview()
	_click_schematic(schematic, Vector2(666.5, 274))
	check(model.readings().solar_target == "BAT-B", "Direct solar route to backup")
	_click_schematic(schematic, Vector2(666.5, 274))
	check(model.readings().solar_target.is_empty(), "Selected solar route opens")
	_click_schematic(schematic, Vector2(293.5, 274))
	check(model.readings().solar_target == "BAT-A", "Direct solar route to primary")
	_click_schematic(schematic, Vector2(160, 190))
	check(not model.readings().feeders[0].connected, "Direct load feeder isolation")
	_click_schematic(schematic, Vector2(160, 190))
	check(model.readings().feeders[0].connected, "Direct feeder reconnect")
	var before_inspect: Dictionary = model.readings()
	_click_schematic(schematic, Vector2(160, 226))
	check(app.page == "distribution" and app._distribution.feeder_id == "FDR-01", "Feeder body inspects directly")
	await process_frame
	_click_balance(app)
	check(app.page == "diagnostics", "Shared annunciator opens diagnostics from feeder")
	_right_click()
	check(app.page == "electrical", "Diagnostics BACK follows electrical parent")
	check(before_inspect == model.readings(), "Feeder inspection does not switch")
	app._dispatch_schematic_command("inspect_selected", "FDR-01")
	_right_click(Vector2(300, 200))
	check(app.page == "distribution" and app._distribution.feeder_id.is_empty(), "Direct feeder BACK goes to selector")
	app._dispatch(9)
	check(app.page == "electrical" and app._electrical_overview.selected_id.is_empty() and before_inspect == model.readings(), "Selector BACK returns to electrical without mutation")
	schematic = app._electrical_overview
	await process_frame
	# All 16 assignments: each feeder has distinct, reachable contact/body targets.
	for mask in range(16):
		var index := 0
		for feeder in model.readings().feeders:
			model.set_connected(feeder.id, false)
			model.set_feeder_bus(feeder.id, "B" if (mask & (1 << index)) != 0 else "A")
			model.set_connected(feeder.id, true)
			index += 1
		app._refresh_overview()
		var seen: Array = []
		for item in schematic._load_layout():
			var target: String = item.record.id
			var factor: float = minf(schematic.size.x / schematic.CANVAS.x, schematic.size.y / schematic.CANVAS.y)
			var origin: Vector2 = (schematic.size - schematic.CANVAS * factor) * 0.5
			var contact: Dictionary = schematic._target_at(origin + Vector2(item.x, 190) * factor)
			var body: Dictionary = schematic._target_at(origin + Vector2(item.x, 226) * factor)
			check(contact.get("target") == target and body.get("target") == target and body.get("action") == "inspect_selected", "Distinct feeder controls in assignment " + str(mask))
			seen.append(target)
		check(seen.size() == 4, "All four feeder controls visible")
	for feeder in model.readings().feeders:
		model.set_connected(feeder.id, false)
		model.set_feeder_bus(feeder.id, "A" if feeder.id in ["FDR-01", "FDR-03"] else "B")
		model.set_connected(feeder.id, true)
	app._refresh_overview()
	scale = minf(schematic.size.x / schematic.CANVAS.x, schematic.size.y / schematic.CANVAS.y)
	local_point = (schematic.size - schematic.CANVAS * scale) * 0.5 + Vector2(304, 109) * scale
	# A press on the generator followed by a release on the feeder is canceled.
	var drag_before: Dictionary = model.readings()
	click.pressed = true
	click.position = local_point
	schematic._gui_input(click)
	click.pressed = false
	click.position = (schematic.size - schematic.CANVAS * scale) * 0.5 + Vector2(304, 156) * scale
	schematic._gui_input(click)
	check(drag_before == model.readings(), "Cross-control drag does not execute")
	model.set_geothermal_factor(0.0)
	app._refresh_overview()
	var unavailable: Dictionary = model.readings()
	_click_schematic(schematic, Vector2(304, 109))
	_click_schematic(schematic, Vector2(710, 372))
	check(not schematic._command_accepted and schematic._command_result.contains("REJECTED") and unavailable == model.readings(), "Schematic reports rejected start without mutation")
	model.set_geothermal_factor(1.0)
	app._refresh_overview()
	# Direct equipment controls remain the detail navigation and operation path.
	app._electrical_overview.command_requested.emit("inspect_selected", "GT-01")
	check(app.page == "electrical_control" and app._electrical_controls.selected_id == "GT-01", "GEO opens detailed controls")
	app._electrical_controls.select_device("GT-03")
	check(app._electrical_controls.selected_id == "GT-03", "Previous wraps selection")
	_tap_button_signals(app._electrical_controls._operation_buttons[2])
	check(model.readings().generators[2].status == "STARTING", "Detailed timed startup")
	app.station_session.advance(30.0)
	check(model.readings().generators[2].running and not model.readings().generators[2].connected, "Detailed start independent of feeder")
	check(app._electrical_controls._result.text.contains("ACCEPTED"), "Detailed command result visible")
	_tap_button_signals(app._electrical_controls._operation_buttons[3])
	check(model.readings().generators[2].connected, "Detailed feeder close")
	check(app._electrical_controls._snapshot == model.readings(), "Detailed command refreshes immediately")
	app._electrical_controls.select_device("GT-01")
	check(app._electrical_controls.selected_id == "GT-01", "Next wraps selection")
	var before_row: Dictionary = model.readings()
	app._electrical_controls._rows["GT-02"].pressed.emit()
	check(app._electrical_controls.selected_id == "GT-02" and before_row == model.readings(), "Register selection uses same selection path without operating")
	app.page = "auxiliary"
	app._render()
	check(app.page == "auxiliary" and app._auxiliary_page._local_id == "AUX-CTRL", "Auxiliary instrument fixture is opened without a contextual F9 binding")
	await process_frame
	_click_balance(app)
	check(app.page == "diagnostics", "Shared annunciator opens diagnostics from auxiliary shortcut")
	await process_frame
	var current_diag = app._diagnostics_page
	_click_balance(app)
	check(app._diagnostics_page == current_diag, "Clicking annunciator on diagnostics preserves current instrument")
	# Diagnostic and related equipment shortcuts all follow the same parents.
	app._inspect_diagnostic_target("BAT-A")
	check(app.page == "electrical_control" and app._electrical_controls.selected_id == "BAT-A", "Diagnostic link opens storage")
	_right_click()
	check(app.page == "electrical", "Diagnostic-linked storage BACK follows parent")
	app._electrical_overview.command_requested.emit("inspect_selected", "GT-01")
	app._electrical_controls.select_device("GT-02")
	app._dispatch(9)
	check(app.page == "electrical", "Related equipment BACK follows parent")
	app._electrical_overview.command_requested.emit("inspect_selected", "GT-01")
	app._electrical_controls.select_device("GT-02")
	app._electrical_controls._related_policy.pressed.emit()
	check(app.page == "power_management" and app._power_management.selected_source == "geothermal" and app._power_management._fields[app._power_management.selected_field].id == "GT-02", "Generator power policy shortcut")
	await process_frame
	_click_balance(app)
	check(app.page == "diagnostics", "Shared annunciator opens diagnostics from management")
	app._dispatch(9)
	check(app.page == "electrical", "Diagnostics from management BACK follows parent")
	app._electrical_overview.command_requested.emit("inspect_selected", "GT-01")
	app._electrical_controls.select_device("GT-02")
	app._electrical_controls._related_policy.pressed.emit()
	app._dispatch(9)
	check(app.page == "electrical" and before_row == model.readings(), "Related management BACK is nonmutating")
	app._electrical_overview.command_requested.emit("inspect_selected", "GT-01")
	await process_frame
	_click_balance(app)
	check(app.page == "diagnostics", "Shared annunciator opens diagnostics from control")
	_right_click()
	check(app.page == "electrical" and before_row == model.readings(), "Diagnostics BACK is independent of origin")
	app._electrical_overview.command_requested.emit("inspect_selected", "BT-01")
	check(app._electrical_controls.selected_id == "BT-01", "Switchgear menu selects tie")
	var bus_before: Dictionary = model.readings()
	app._electrical_controls.select_device("BUS-A")
	check(app._electrical_controls.selected_id == "BUS-A" and not app._electrical_controls.command_slots().has(3), "Bus inspection is read-only")
	check(app._electrical_controls._detail.text.contains("GT-01/CL") and app._electrical_controls._detail.text.contains("AC SPARE LOCAL/REACH"), "Bus composition and capacity visible")
	app._electrical_controls.select_device("BUS-B")
	check(app._electrical_controls.selected_id == "BUS-B" and bus_before == model.readings(), "Second bus inspection is nonmutating")
	app._dispatch(9)
	await process_frame
	_click_schematic(app._electrical_overview, Vector2(421, 141))
	check(app.page == "electrical_control" and app._electrical_controls.selected_id == "BUS-A" and bus_before == model.readings(), "Pointer opens bus instrument without operating contact")
	app._electrical_controls.select_device("BT-01")
	check(app._electrical_controls.selected_id == "BT-01", "Native returns to tie from bus")
	app._electrical_controls._diagram.operation_requested.emit("close", "BT-01")
	check(model.readings().tie.closed, "Close tie")
	app._dispatch(9)
	app._electrical_overview.command_requested.emit("inspect_distribution", "")

	check(app.page == "distribution" and app._distribution.feeder_id.is_empty(), "Native distribution key")
	await process_frame
	var selector = app._distribution
	check(is_instance_valid(selector._geometry_viewport) and selector._geometry_texture.mouse_filter == Control.MOUSE_FILTER_IGNORE and selector._geometry_viewport.gui_disable_input, "Distribution geometry cache cannot intercept input")
	check(selector._text_canvas.draw.is_connected(selector._draw_text_layer) and selector._activity_canvas.draw.is_connected(selector._draw_activity), "Distribution text and animation have independent direct layers")
	var selector_geometry: Array = selector._geometry_commands
	var selector_text: Array = selector._text_commands
	selector._process(0.2)
	selector._hover = "feeder:FDR-01"
	selector._invalidate_interaction()
	check(is_same(selector_geometry, selector._geometry_commands) and is_same(selector_text, selector._text_commands), "Distribution animation and hover retain static geometry and lettering")
	selector.hide()
	check(not selector.is_processing(), "Hidden distribution stops animating")
	selector.show()
	check(selector.is_processing(), "Visible live distribution resumes")
	selector._clear_pointer()
	_drag_distribution(app._distribution, Vector2(27, 137), Vector2(200, 281), false)
	check(model.readings().feeders[0].priority == 3, "Selector drag changes feeder priority atomically")
	_drag_distribution(app._distribution, Vector2(27, 281), Vector2(200, 137), false)
	check(model.readings().feeders[0].priority == 1, "Restore feeder order")
	_click_schematic(app._distribution, Vector2(200, 137))

	check(app._distribution.feeder_id == "FDR-01" and not app._distribution.command_slots().has(6), "Direct feeder selection / live transfer unavailable")
	await process_frame
	var before_tabs: Dictionary = model.readings()
	_click_schematic(app._distribution, Vector2(673, 42))
	check(app._distribution.feeder_id == "FDR-02" and model.readings() == before_tabs, "Direct feeder tab is navigation only")
	await process_frame
	_click_schematic(app._distribution, Vector2(563, 42))
	check(app._distribution.feeder_id == "FDR-01" and model.readings() == before_tabs, "Direct feeder tab returns to first feeder")
	check(app._distribution.is_processing(), "Live feeder activity enabled")
	check(not app._distribution._activity_commands.is_empty() and not app._distribution._geometry_commands.is_empty(), "Feeder detail publishes separate geometry and live activity")
	check(is_same(app._balance_snapshot, app._distribution._snapshot), "Feeder detail and shared header reuse electrical reading")
	var stable_geometry: Array = app._distribution._geometry_commands
	var stable_text: Array = app._distribution._text_commands
	var stable_order: Array = app._distribution._fixed_order
	var unrelated: Dictionary = before_tabs.duplicate(true)
	unrelated.fuel_l -= 0.1
	app._distribution.refresh(unrelated)
	check(is_same(stable_geometry, app._distribution._geometry_commands) and is_same(stable_text, app._distribution._text_commands) and is_same(stable_order, app._distribution._fixed_order), "Unrelated resource readings skip distribution row and drawing reconstruction")
	app._refresh_overview()
	check(is_same(app._balance_snapshot, app._distribution._snapshot), "Electrical publication shares detached reading")
	var phase_before_distribution: float = app._distribution._phase
	app._distribution._process(0.2)
	check(app._distribution._phase > phase_before_distribution and model.readings() == before_tabs, "Distribution animation is presentation only")
	var rejected: Dictionary = app.station_session.electrical_command("bus_b", "FDR-01")
	check(not rejected.accepted and model.readings().feeders[0].bus == "A", "Model rejects live feeder transfer")
	await process_frame
	var live_before: Dictionary = model.readings()
	_click_schematic(app._distribution, Vector2(229, 118))
	check(live_before == model.readings(), "Pointer cannot transfer a connected feeder")
	_click_schematic(app._distribution, Vector2(158, 159))
	check(not model.readings().feeders[0].connected and app._distribution.command_slots().has(6), "Pointer contact isolates feeder")
	check(not app._distribution.is_processing() and app._distribution._activity_commands.is_empty(), "Isolated feeder has no delivered-power animation")
	check(stable_geometry != app._distribution._geometry_commands, "Feeder isolation invalidates cached geometry")
	_click_schematic(app._distribution, Vector2(229, 118))
	check(model.readings().feeders[0].bus == "B" and not model.readings().feeders[0].connected, "Pointer transfer leaves feeder isolated")
	_click_schematic(app._distribution, Vector2(158, 159))
	check(model.readings().feeders[0].connected, "Feeder reconnects")
	check(model.register_consumer("TEST-C", "FDR-01", 5.0, 0.0, 2, 5.0), "Synthetic consumer for priority controls")
	app._refresh_overview()
	check(app._distribution.selected_id == "RESIDUAL", "Selected consumer retained")
	app._distribution.pointer_command.emit("move_consumer", app._distribution.selected_id, 1)
	check(model.consumer_reading("RESIDUAL").priority == 2 and model.consumer_reading("TEST-C").priority == 1, "Consumer move down")
	app._distribution.pointer_command.emit("move_consumer", app._distribution.selected_id, -1)
	check(model.consumer_reading("RESIDUAL").priority == 1, "Consumer move up")
	app._distribution.select_consumer("TEST-C")
	check(app._distribution.selected_id == "TEST-C", "Next consumer")
	app._distribution.set_assigning(true)
	check(app._distribution.assigning and not app._distribution.command_slots().has(0), "Assignment mode excludes current feeder")
	var before_cancel: Dictionary = model.readings()
	check(app.shell.buttons[9].command == "BACK", "Fixed BACK caption displayed during assignment")
	_right_button(true, Vector2(300, 200))
	check(app.page == "distribution" and not app._distribution.assigning and app._distribution.feeder_id == "FDR-01" and app._distribution.selected_id == "TEST-C", "Right press cancels assignment and preserves selection")
	_right_button(false, Vector2(300, 200))
	check(app.page == "distribution" and app._distribution.feeder_id == "FDR-01" and before_cancel == model.readings(), "Right release does not back out further or mutate assignment")
	app._distribution.set_assigning(true)
	app._distribution.navigation_requested.emit("FDR-04")
	check(app._distribution.feeder_id == "FDR-04" and app._distribution.selected_id == "TEST-C" and model.consumer_reading("TEST-C").feeder_id == "FDR-04", "Assign follows selected consumer")
	for id in Palettes.IDS:
		app.preferences.palette = id
		app._render()
		await process_frame
		check(app._distribution.palette_id == id and app._distribution._snapshot == model.readings(), "Distribution palette and telemetry")
	app._dispatch(9)
	# Preserve empty-feeder/pagination coverage with an explicit fixture.
	for id in ["IBAY-01", "RBAY-01", "MAT-01", "HND-01", "HND-02", "RCV-01", "DSP-01", "DCK-01", "DCK-02"] + State.Reclamation.IDS:
		check(model.consumer_reading(id).feeder_id == "FDR-03", "Logistics consumer default feeder")
		check(model.assign_consumer(id, "FDR-04"), "Prepare empty FDR-03 fixture")
	app._refresh_overview()
	app._distribution.navigation_requested.emit("FDR-03")
	check(app._distribution.feeder_id == "FDR-03" and app._distribution.selected_id.is_empty() and not app._distribution.command_slots().has(4), "Empty feeder has no consumer commands")
	for i in range(8):
		check(model.register_consumer("TEST-P%02d" % i, "FDR-03", 0.0, 0.0, i + 1), "Synthetic pagination test consumer")
	app._refresh_overview()
	check(app._distribution.selected_id == "TEST-P00" and not app._distribution.command_slots().has(0), "First selection after registration")
	await process_frame
	var before_pages: Dictionary = model.readings()
	_wheel_distribution(app._distribution, Vector2(500, 150), MOUSE_BUTTON_WHEEL_DOWN)
	check(app._distribution._first_row() == 6 and app._distribution.selected_id == "TEST-P06", "Wheel advances one consumer page")
	_wheel_distribution(app._distribution, Vector2(500, 150), MOUSE_BUTTON_WHEEL_DOWN)
	check(app._distribution.selected_id == "TEST-P06", "Wheel stops at last page")
	_wheel_distribution(app._distribution, Vector2(100, 150), MOUSE_BUTTON_WHEEL_UP)
	check(app._distribution._first_row() == 6, "Wheel outside register does not page")
	_click_schematic(app._distribution, Vector2(780, 388))
	check(app._distribution.selected_id == "TEST-P00", "Pointer previous page")
	_click_schematic(app._distribution, Vector2(890, 388))
	check(app._distribution.selected_id == "TEST-P06", "Pointer next page")
	_wheel_distribution(app._distribution, Vector2(500, 150), MOUSE_BUTTON_WHEEL_UP)
	check(app._distribution.selected_id == "TEST-P00" and before_pages == model.readings(), "Wheel back preserves all simulation state")
	_drag_distribution(app._distribution, Vector2(334, 126), Vector2(500, 212), false)
	check(app._distribution.selected_id == "TEST-P00" and model.consumer_reading("TEST-P00").priority == 3, "Pointer drop commits final priority")
	_drag_distribution(app._distribution, Vector2(334, 212), Vector2(500, 126), false)
	check(model.consumer_reading("TEST-P00").priority == 1, "Restore consumer order")
	var before_drag_cancel: Dictionary = model.readings()
	_drag_distribution(app._distribution, Vector2(334, 126), Vector2(500, 212), true)
	check(before_drag_cancel == model.readings() and app.page == "distribution", "Right-click cancels drag without navigation")
	app._distribution._drag_id = "TEST-P00"
	app._distribution._drag_kind = "consumer"
	app._distribution._drag_active = true
	app._input(native_cancel)
	check(app.page == "distribution" and app._distribution._drag_id.is_empty() and before_drag_cancel == model.readings(), "F24 cancels active feeder drag in place")
	app._distribution._drag_id = "TEST-P00"
	app._distribution._drag_kind = "consumer"
	app._distribution._drag_active = true
	_tap_button_signals(app.shell.buttons[9])
	check(app.page == "distribution" and app._distribution._drag_id.is_empty() and before_drag_cancel == model.readings(), "On-screen BACK cancels active feeder drag in place")
	for i in range(7):
		app._distribution.select_consumer("TEST-P%02d" % (i + 1))
	check(app._distribution.selected_id == "TEST-P07" and app._distribution._first_row() == 6 and not app._distribution.command_slots().has(1), "Direct selection reaches second page and stops at boundary")
	app._distribution.pointer_command.emit("move_consumer", app._distribution.selected_id, -1)
	check(app._distribution.selected_id == "TEST-P07" and model.consumer_reading("TEST-P07").priority == 7, "Priority move preserves selection across page")
	_drag_distribution(app._distribution, Vector2(334, 126), Vector2(893, 42), false)
	check(app._distribution.feeder_id == "FDR-04" and app._distribution.selected_id == "TEST-P07" and model.consumer_reading("TEST-P07").feeder_id == "FDR-04", "Drag to feeder tab assigns and follows consumer")
	await process_frame
	# Return to the prior feeder, retaining its still-valid selection.
	_click_schematic(app._distribution, Vector2(783, 42))
	check(app._distribution.feeder_id == "FDR-03", "Tab returns to previous feeder")
	app._dispatch(9)
	app._dispatch(9)
	app._electrical_overview.command_requested.emit("inspect_selected", "DG-01")
	_tap_button_signals(app._electrical_controls._operation_buttons[2])
	_tap_button_signals(app._electrical_controls._operation_buttons[3])
	app.station_session.advance(5.0)
	check(model.readings().generators[3].running and model.readings().generators[3].connected, "Diesel control")
	app._dispatch(9)
	app._electrical_overview.command_requested.emit("inspect_selected", "BAT-A")
	app._electrical_controls.select_device("BAT-B")
	app._electrical_controls._diagram.operation_requested.emit("close", "BAT-B")
	check(model.readings().banks[1].connected, "Release backup battery")
	app._dispatch(9)
	app._electrical_overview.command_requested.emit("inspect_selected", "PV-01")
	app._electrical_controls._diagram.operation_requested.emit("open", "PV-01")
	check(not model.readings().panels[0].connected, "Panel isolation")
	app._electrical_controls.select_device("PV-CTRL")
	check(app._electrical_controls.selected_id == "PV-CTRL", "Controller selection")
	app._electrical_controls._diagram.operation_requested.emit("solar_a", "PV-CTRL")
	check(model.readings().solar_target == "BAT-A", "Solar route A")
	app._electrical_controls._diagram.operation_requested.emit("solar_b", "PV-CTRL")
	check(model.readings().solar_target == "BAT-B", "Solar route B")
	app._electrical_controls._diagram.operation_requested.emit("solar_off", "PV-CTRL")
	check(model.readings().solar_target.is_empty(), "Solar route off")
	var result: Dictionary = app.station_session.electrical_command("feeder_priority", "FDR-03", 1)
	check(result.accepted and model.readings().feeders[2].priority == 1, "Validated feeder priority command")
	result = app.station_session.electrical_command("assign_consumer", "TEST-B", "FDR-04")
	check(result.accepted and model.consumer_reading("TEST-B").feeder_id == "FDR-04", "Validated consumer assignment")
	result = app.station_session.electrical_command("consumer_priority", "TEST-B", 2)
	check(result.accepted and model.consumer_reading("TEST-B").priority == 2, "Validated consumer priority")
	check(not app.station_session.electrical_command("consumer_priority", "TEST-B", "2").accepted, "Reject invalid command argument")
	var forbidden: Dictionary = app.station_session.electrical_command("set_fuel_l", "DG-01")
	check(not forbidden.accepted, "Scenario setters not exposed to operator")
	model.set_geothermal_factor(0.0)
	app._refresh_overview()
	app._dispatch(9)
	app._electrical_overview.command_requested.emit("inspect_selected", "GT-01")
	app._electrical_controls.select_device("GT-02")
	app._electrical_controls.select_device("GT-03")
	_tap_button_signals(app._electrical_controls._operation_buttons[2])
	# GT-03 was running; stop then attempt a restart under plant failure.
	_tap_button_signals(app._electrical_controls._operation_buttons[2])
	check(app._electrical_controls._result.text.contains("REJECTED"), "Unavailable start reports rejection")
	app._dispatch(9)
	app._dispatch(9)
	app.preferences.keyboard_compatibility = true
	app._render()
	app._dispatch(7)
	_right_click()
	check(app.page == "home", "Right-click BACK also works with keyboard compatibility enabled")
	await create_timer(0.2).timeout
	app.queue_free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("Interface smoke: %d failure(s)" % failures)
	quit(0 if failures == 0 else 1)

func _test_electrical_maintenance() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	var toggle = app.shell.maintenance_toggle
	check(not toggle.available and not toggle.engaged, "Maintenance unavailable on MAIN")
	app._dispatch(1)
	await process_frame
	await process_frame
	var overview = app._electrical_overview
	var model = app.station_session.state.electrical
	var before: Dictionary = model.export_state()
	check(toggle.available and not toggle.engaged and not is_instance_valid(overview._maintenance), "Electrical maintenance is initially off and lazy")
	var toggle_point: Vector2 = toggle.get_global_rect().get_center()
	_comms_click(toggle_point)
	await process_frame
	check(app._maintenance_mode and toggle.engaged and toggle.lamp_on() and overview.maintenance_active(), "Real footer click engages maintenance and lamp")
	if not overview.maintenance_active():
		app.queue_free()
		await process_frame
		return
	var overlay = overview._maintenance
	var keys: Array[String] = []
	for zone in overlay._zones:
		if not zone.get("navigation_only", false):
			keys.append(zone.target)
	check(keys.size() == 27 and keys.count("PV-CTRL") == 3 and not keys.has("GT-01"), "Maintenance includes 27 representations with shared PV controller and deferred generator bodies")
	var snapshot: Dictionary = model.readings()
	var expected: Array[String] = ["BT-01", "PV-CTRL", "AUX-01"]
	for generator in snapshot.generators:
		expected.append(String(generator.id) + "/OUTPUT-CONTACT")
	for group in ["feeders", "banks", "panels"]:
		var role: String = {"feeders": "ISOLATOR", "banks": "AC-ISOLATOR", "panels": "DC-ISOLATOR"}[group]
		for record in snapshot[group]:
			expected.append(record.id)
			expected.append(String(record.id) + "/" + role)
	check(expected.size() == 25, "Fixture has 25 distinct maintenance identities")
	for target in expected:
		check(keys.count(target) == (3 if target == "PV-CTRL" else 1), "Installed maintenance target representation count " + target)
		var description := MaintenanceObservations.describe(snapshot, target)
		check(MaintenanceObservations.supports_target(snapshot, target) and description.get("id") == target and not description.get("rows", []).is_empty(), "Installed target resolves to operational readings " + target)
		check(description.get("condition") == "NOT ASSESSED" and description.get("inspection") == "NOT IMPLEMENTED" and description.get("servicing") == "NOT IMPLEMENTED", "Installed target does not invent physical evidence " + target)
	for target in ["", "/", "/BAT-A", "BAT-A/", "BAT-A//AC-ISOLATOR", "BAT-A/AC-ISOLATOR/", "GT-01/OUTPUT-CONTACT/EXTRA", " BAT-A", "BAT-A ", "bat-a", "BAT-X", "FDR-99", "PV-99/DC-ISOLATOR", "GT-99/OUTPUT-CONTACT", "GT-01", "DG-01", "GT-01/ISOLATOR", "BAT-A/DC-ISOLATOR", "FDR-01/OUTPUT-CONTACT", "PV-CTRL/DC-ISOLATOR", "BT-01/ISOLATOR", "AUX-01/OUTPUT-CONTACT"]:
		check(not MaintenanceObservations.supports_target(snapshot, target) and MaintenanceObservations.describe(snapshot, target).is_empty(), "Unsupported or malformed maintenance target rejected: " + target)
	check(not MaintenanceObservations.supports_target({}, "BT-01") and MaintenanceObservations.describe({}, "BAT-A").is_empty(), "Missing snapshot cannot establish a maintenance target")
	var removed: Dictionary = snapshot.duplicate(true)
	removed.banks.clear()
	check(not MaintenanceObservations.supports_target(removed, "BAT-A") and MaintenanceObservations.describe(removed, "BAT-A/AC-ISOLATOR").is_empty(), "Removed equipment cannot retain an aggregate or contact identity")
	for zone in overlay._zones:
		if zone.get("navigation_only", false):
			continue
		var zone_rect: Rect2 = zone.rect
		_click_schematic(overview, zone_rect.get_center())
		check(overlay.selected_key == zone.key and overlay.selected_target == zone.target and overlay._details.get("id") == zone.target and overlay._popup.visible, "Each installed maintenance representation opens correct popup: " + String(zone.key))
		var details: Dictionary = overlay._details
		var popup_rect: Rect2 = overlay._popup_rect()
		check(details.has("external_panels") and details.header_rows == details.rows and is_equal_approx(popup_rect.size.x, 400.0) and Rect2(Vector2.ZERO, overlay.size).encloses(popup_rect), "All electrical identities share the fitted structured popup: " + String(zone.key))
		if zone.target in State.Electrical.CONTACT_TARGETS:
			check(details.get("inspection") == "NO REPORT RECEIVED" and details.rows.has(["POSITION FEEDBACK", "MATCH"]) and overlay.action_available("INSPECT", zone.target) and not overlay.action_available("REPAIR", zone.target), "Installed contact has actual service capability and no invented diagnosis: " + String(zone.key))
		else:
			check(details.integrated.is_empty() and details.faults.is_empty() and details.fault_empty_text == "NO PHYSICAL ASSESSMENT AVAILABLE" and details.external_panels[0][0] == "NOT IMPLEMENTED" and details.external_panels[1][0] == "NOT IMPLEMENTED", "Read-only popup preserves unknown assessment without fabricated service: " + String(zone.key))
			for i in range(2):
				var point: Vector2 = overlay._service_button_rect(i).get_center()
				check(not overlay.action_available(["INSPECT", "REPAIR"][i], zone.target) and overlay._binding_at(point).get("kind") == "popup", "Unmodeled request is disabled and opaque: " + String(zone.key))
		overlay.close_popup()
	check(model.export_state() == before and model.readings() == snapshot, "Observation resolution and all maintenance selections leave installed state unchanged")
	var tie_point: Vector2 = overlay.get_global_rect().position + overlay._origin() + Vector2(480, 157) * overlay._factor()
	_comms_click(tie_point)
	check(overlay.selected_target == "BT-01" and overlay._details.get("inspection") == "NO REPORT RECEIVED" and overlay.action_available("INSPECT", "BT-01") and not overlay.action_available("REPAIR", "BT-01") and model.export_state() == before, "Tie maintenance click opens actual detached service details without operation")
	if overlay.selected_target == "BT-01":
		var popup_rect: Rect2 = overlay._popup_rect()
		check(popup_rect.position.y >= 38.0 and Rect2(Vector2.ZERO, overlay.size).encloses(popup_rect), "Maintenance popup stays inside workspace below header")
		check(overlay._details.rows.has(["POSITION", "OPEN"]), "Initial tie position is observed")
		_comms_click(overlay.get_global_rect().position + popup_rect.get_center())
		check(model.export_state() == before and overlay.selected_target == "BT-01", "Popup clicks cannot fall through to equipment commands")
		# Find actual visible and obscured zones using the fitted geometry so
		# this also exercises popup placement at the current aspect ratio.
		var exposed: Dictionary = {}
		var obscured: Dictionary = {}
		var popup_origin: Vector2 = overlay.get_global_rect().position
		for zone in overlay._zones:
			if zone.get("navigation_only", false) or zone.target == "BT-01" or not String(zone.get("destination", "")).is_empty():
				continue
			var zone_rect: Rect2 = zone.rect
			var center: Vector2 = overlay._origin() + zone_rect.get_center() * overlay._factor()
			if popup_rect.has_point(center):
				if overlay._binding_at(center).get("kind") == "popup":
					obscured = {"point": popup_origin + center, "target": zone.target}
			elif exposed.is_empty():
				exposed = {"point": popup_origin + center, "target": zone.target}
		check(not exposed.is_empty() and not obscured.is_empty(), "Maintenance fixture includes visible and obscured equipment")
		if not exposed.is_empty() and not obscured.is_empty():
			_comms_click(obscured.point)
			check(overlay.selected_target == "BT-01" and model.export_state() == before, "Opaque details window blocks obscured equipment")
			_left_button(obscured.point, true)
			_left_button(exposed.point, false)
			check(overlay.selected_target == "BT-01" and model.export_state() == before, "A held popup press cannot become a component selection")
			_comms_click(exposed.point)
			check(overlay.selected_target == exposed.target and overlay._details.get("id") == exposed.target and overlay._popup.visible and model.export_state() == before, "Exposed component directly replaces the open popup without operation")
			_comms_click(popup_origin + Vector2(4, 4))
			check(overlay.selected_target.is_empty() and not overlay._popup.visible and model.export_state() == before, "Empty workspace dismisses the current popup safely")
			_comms_click(tie_point)
			check(overlay.selected_target == "BT-01", "Tie popup can be reopened after direct selection and dismissal")
		app.station_session.electrical_command("close", "BT-01")
		check(overlay._details.rows.has(["POSITION", "CLOSED"]), "Open popup refreshes on station publication")
		app.station_session.electrical_command("open", "BT-01")
		_right_click(tie_point)
		check(overlay.selected_target.is_empty() and app._maintenance_mode, "Right-click closes popup before exiting mode")
	_click_schematic(overview, Vector2(80, 155))
	check(overlay.selected_target == "GT-01/OUTPUT-CONTACT", "Generator contact is separate from machinery")
	if not overlay.selected_target.is_empty():
		app._dispatch(9)
	_click_schematic(overview, Vector2(75, 235))
	check(overlay.selected_target == "BAT-A", "Inverter/charger graphic belongs to battery assembly, not contact")
	if not overlay.selected_target.is_empty():
		app._dispatch(9)
	_click_schematic(overview, Vector2(160, 185))
	check(overlay.selected_target == "FDR-01/ISOLATOR", "Feeder contact selected by stable identity")
	if overlay.selected_target == "FDR-01/ISOLATOR":
		var old_rect: Rect2 = overlay._zone_by_key("FDR-01/contact").rect
		app.station_session.electrical_command("open", "FDR-01")
		app.station_session.electrical_command("bus_b", "FDR-01")
		check(overlay.selected_target == "FDR-01/ISOLATOR" and overlay._details.rows.has(["BUS", "B"]) and overlay._zone_by_key("FDR-01/contact").rect != old_rect, "Feeder reassignment relocates zone without changing target")
		app.station_session.electrical_command("bus_a", "FDR-01")
		app.station_session.electrical_command("close", "FDR-01")
		app._dispatch(9)
	# Held maintenance selection cannot become an operation after mode exit.
	_left_button(tie_point, true)
	app._dispatch(9)
	var before_release: Dictionary = model.export_state()
	_left_button(tie_point, false)
	check(app.page == "electrical" and not app._maintenance_mode and not toggle.engaged and model.export_state() == before_release, "Overview BACK exits mode and invalidates held click")
	_comms_click(tie_point)
	check(model.readings().tie.closed, "Normal direct tie operation restored")
	app.station_session.electrical_command("open", "BT-01")
	# Entering mode while a normal contact is held must also cancel it.
	_left_button(tie_point, true)
	app._set_maintenance_mode(true)
	before_release = model.export_state()
	_left_button(tie_point, false)
	check(overlay.selected_target.is_empty() and model.export_state() == before_release, "Mode entry cancels held normal operation")
	app._dispatch(5)
	await process_frame
	check(app.page == "data" and not toggle.available and not toggle.engaged, "Unsupported instrument suspends maintenance")
	_comms_click(toggle_point)
	check(not app._maintenance_mode, "Disabled maintenance toggle cannot activate")
	app._dispatch(1)
	await process_frame
	check(app.page == "electrical" and not app._maintenance_mode and toggle.available, "Returning from unsupported instrument starts normal operation in initial slice")
	app._dispatch(9)
	check(app.page == "home", "Inactive overview BACK follows normal hierarchy")
	app.queue_free()
	await process_frame

func _test_weld_tie_debug() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	var session = app.station_session
	var model = session.state.electrical
	check(not session.debug_weld_tie(), "Fault injection rejects outside paused developer boundary")
	app._dispatch(7)
	check(_press_config_button(app, "DEBUG") and _press_config_button(app, "ELECTRICAL") and _press_config_button(app, "CLOSE + WELD BT-01"), "Paused DEBUG exposes explicit tie weld setup")
	await process_frame
	check(app.page == "electrical" and not session.is_config_paused() and model.readings().tie.closed and not model.tie_position_mismatch(), "Debug setup returns to electrical with latent welded contact")
	if app.page == "electrical":
		var overview = app._electrical_overview
		var initial_signature: Array = overview._static_signature(model.readings())
		_click_schematic(overview, Vector2(480, 157))
		check(model.readings().tie.closed and model.tie_position_mismatch(), "Normal direct OPEN discovers failed position")
		check(initial_signature != overview._static_signature(model.readings()), "Mismatch invalidates schematic visual signature")
		var effect = overview._contact_fault_effects.get("BT-01")
		check(is_instance_valid(effect) and effect.is_processing(), "Observed mismatch enables retained fault animation")
		if is_instance_valid(effect):
			var saved: Dictionary = session.state.export_state()
			var geometry: Array = overview._geometry_commands
			effect.phase = 0.0
			effect._update_pose()
			check(effect._closed_blade.visible and not effect._open_blade.visible and is_equal_approx(effect._message.self_modulate.a, 1.0), "Initial mismatch pose shows bright closed glyph")
			effect._process(0.25)
			check(effect._applied_pose == 1 and effect._closed_blade.visible and is_equal_approx(effect._message.self_modulate.a, 1.0), "Sub-phase advance retains the closed pose")
			effect._process(0.25)
			check(effect._applied_pose == 0 and not effect._closed_blade.visible and effect._open_blade.visible and is_equal_approx(effect._message.self_modulate.a, 0.45) and session.state.export_state() == saved and is_same(geometry, overview._geometry_commands), "Mismatch alternates retained glyphs without changing model or rebuilding schematic")
			effect._process(0.5)
			check(effect._applied_pose == 1 and effect._closed_blade.visible and not effect._open_blade.visible and is_equal_approx(effect._message.self_modulate.a, 1.0), "Full blink period restores the initial pose")
			overview.hide()
			check(not effect.is_processing(), "Hidden schematic suspends mismatch effect")
			overview.show()
			check(effect.is_processing(), "Visible unresolved mismatch resumes effect")
		check(overview._command_result.contains("POSITION MISMATCH") and not overview._command_accepted, "Operator feedback distinguishes failed movement from accepted command")
		_click_schematic(overview, Vector2(480, 157))
		check(model.readings().tie.closed and model.readings().tie.commanded_closed and not model.tie_position_mismatch() and model.acquire_service_finding("BT-01", session.state.scenario_seconds()) == "CONTACT WELDED CLOSED", "Overview withdraws outstanding OPEN without repairing weld")
		_click_schematic(overview, Vector2(480, 157))
		check(model.tie_position_mismatch(), "Overview can reissue OPEN after withdrawal")
		var held := InputEventMouseButton.new()
		held.button_index = MOUSE_BUTTON_LEFT
		var factor: float = minf(overview.size.x / 960.0, overview.size.y / 450.0)
		held.position = (overview.size - Vector2(960, 450) * factor) * 0.5 + Vector2(480, 157) * factor
		held.pressed = true
		overview._gui_input(held)
		session.electrical_command("close", "BT-01")
		session.electrical_command("open", "BT-01")
		held.pressed = false
		overview._gui_input(held)
		check(model.tie_position_mismatch(), "Restored tie command binding does not revive held overview press")
		_click_schematic(overview, Vector2(613, 436))
		await process_frame
		check(app.page == "electrical_control" and app._electrical_controls.command_slots().get(3, {}).get("action") == "close", "Switchgear contextual control offers CLOSE for outstanding OPEN")
		if app.page == "electrical_control":
			var controls = app._electrical_controls
			_click_equipment_diagram(controls._diagram, Vector2(240, 119))
			check(model.readings().tie.commanded_closed and not model.tie_position_mismatch(), "Switchgear diagram withdraws OPEN")
			check(controls.command_slots().get(3, {}).get("action") == "open", "Contextual binding follows command position")
			_click_equipment_diagram(controls._diagram, Vector2(240, 119))
			check(model.tie_position_mismatch(), "Switchgear diagram reissues OPEN")
			app._dispatch(9)
			await process_frame
		overview = app._electrical_overview
		check(is_instance_valid(overview._contact_fault_effects.get("BT-01")) and overview._contact_fault_effects.get("BT-01").is_processing(), "Faulted overview reentry reconstructs retained mismatch layer")
		app._set_maintenance_mode(true)
		_click_schematic(overview, Vector2(480, 157))
		var details: Dictionary = overview._maintenance._details
		check(details.get("rows", []).has(["POSITION FEEDBACK", "MISMATCH"]) and details.get("condition") == "NOT ASSESSED", "Maintenance details reveal symptom but not latent weld")
		check(details.get("faults", []) == [{"name": "POSITION MISMATCH", "status": "REQUIRES INSPECTION", "cost": "UNKNOWN", "role": "fault"}] and details.get("integrated", {}).is_empty(), "H1 marks observable mismatch red without latent cost or tooling")
		# Follow the real persistent alert's inspection route, not a direct
		# model call masquerading as a player command.
		var state: State = session.state
		var alert_key := "electrical/BT-01/CONTACT_FAULT"
		var before: Dictionary = state.export_state()
		app._open_alerts_from_bar(alert_key)
		await process_frame
		check(app.page == "electrical" and app._maintenance_mode and app._electrical_overview._maintenance.selected_target == "BT-01" and state.export_state() == before, "Tie alert navigates to actionable maintenance details without operation")
		overview = app._electrical_overview
		var overlay = overview._maintenance
		if overlay.selected_target == "BT-01":
			# Exercise the exact bounded stripe cache independently of whether
			# headless rendering emits the popup's draw callback.
			var popup_rect: Rect2 = overlay._popup_rect()
			check(is_equal_approx(popup_rect.size.x, 400.0) and overlay._service_panel_rect(0, popup_rect).size == overlay._service_panel_rect(1, popup_rect).size, "H1 shared 400px popup has equal external elements")
			var header_rect := Rect2(popup_rect.position, Vector2(popup_rect.size.x, 26))
			overlay._refresh_cap_geometry(header_rect)
			var left_bands: Array = overlay._left_cap_bands
			var right_bands: Array = overlay._right_cap_bands
			check(not left_bands.is_empty() and not right_bands.is_empty(), "Popup retains clipped cap geometry")
			overlay._refresh_cap_geometry(header_rect)
			check(is_same(left_bands, overlay._left_cap_bands) and is_same(right_bands, overlay._right_cap_bands), "Identical header geometry reuses both stripe arrays")
			var shifted := Rect2(header_rect.position + Vector2(10, 5), header_rect.size)
			overlay._refresh_cap_geometry(shifted)
			check(not is_same(left_bands, overlay._left_cap_bands) and not is_same(right_bands, overlay._right_cap_bands) and overlay._cap_geometry_rect == shifted, "Moved header replaces both stripe arrays")
			overlay._refresh_cap_geometry(header_rect)
			check(left_bands == overlay._left_cap_bands and right_bands == overlay._right_cap_bands, "Restored header reproduces identical clipped polygons")
			var origin: Vector2 = overlay.get_global_rect().position
			var inspect_point: Vector2 = origin + overlay._service_button_rect(0).get_center()
			var repair_point: Vector2 = origin + overlay._service_button_rect(1).get_center()
			check(Rect2(Vector2.ZERO, overlay.size).encloses(overlay._popup_rect()) and overlay._popup_rect().encloses(overlay._service_button_rect(1)), "Live service window and action buttons fit the workspace")
			var motion := InputEventMouseMotion.new()
			motion.position = overlay._close_rect().get_center()
			overlay._gui_input(motion)
			check(overlay._popup_hover == "close", "Close control has hover feedback")
			motion.position = overlay._service_button_rect(0).get_center()
			overlay._gui_input(motion)
			check(overlay._popup_hover == "INSPECT", "Enabled inspection request has hover feedback")
			motion.position = overlay._service_button_rect(1).get_center()
			overlay._gui_input(motion)
			check(overlay._popup_hover.is_empty(), "Disabled repair request does not highlight")
			_comms_click(repair_point)
			check(state.export_state() == before, "Disabled undiagnosed repair cannot issue command")
			_left_button(inspect_point, true)
			state.electrical.assign_consumer(Logistics.INSPECTION_BAY, "FDR-02")
			state.electrical.set_connected("FDR-02", false)
			state.refresh_communications_power()
			app._refresh_overview()
			check(not overlay.action_available("INSPECT", "BT-01") and overlay._popup_hover.is_empty(), "Offline inspection bay disables request and clears hover")
			state.electrical.assign_consumer(Logistics.INSPECTION_BAY, Logistics.DEFAULT_FEEDER)
			state.refresh_communications_power()
			app._refresh_overview()
			before = state.export_state()
			_left_button(inspect_point, false)
			check(state.export_state() == before, "Held inspection request cannot reactivate after availability changes")
			_comms_click(inspect_point)
			check(overlay._details.service_rows[0][1].contains("ARRIVES IN 30s") and not overlay.action_available("INSPECT", "BT-01") and overlay._service_feedback.get("accepted", false), "Actual popup request assigns inspection, retains selection and shows feedback")
			check(overlay._details.external_panels[0][3] == "ARRIVES IN 30s" and overlay._details.external_panels[1][2] == "NO ACTIVE WORK" and overlay._popup_rect() == popup_rect, "H1 inspection timer independent of repair element and stable geometry")
			session.set_time_rate(5)
			session.advance_realtime(5.8)
			check(overlay._details.service_rows[0][1].contains("ARRIVES IN 1s"), "Outbound countdown ends at arrival")
			session.advance_realtime(0.2)
			check(overlay._details.service_rows[0][1].contains("WORK ENDS IN 10s"), "Work phase countdown excludes return")
			session.advance_realtime(2.0)
			check(overlay._details.inspection == "CONTACT WELDED CLOSED" and overlay._details.condition == "WELD REPORTED" and overlay._details.service_rows[0][1] == "NO ACTIVE WORK REPORTED" and overlay.action_available("REPAIR", "BT-01"), "Fivefold advancement acquires diagnosis and releases target at work boundary")
			session.set_time_rate(1)
			check(overlay.action_available("REPAIR", "BT-01"), "Repair is available before inspection return")
			motion.position = overlay._service_button_rect(1).get_center()
			overlay._gui_input(motion)
			check(overlay._popup_hover == "REPAIR", "Newly enabled repair request highlights")
			overlay._clear_pointer()
			check(overlay._popup_hover.is_empty(), "Pointer exit clears button highlight")
			# Supply the real handling and transfer path. Requesting repair
			# first creates an order; a ready sortie is assigned after staging.
			check(model.set_generator_running_for_scenario("GT-03", true) and model.set_connected("GT-03", true) and model.set_feeder_priority("FDR-03", 1), "Material repair fixture supply")
			state.refresh_communications_power()
			app._refresh_overview()
			_comms_click(repair_point)
			check(overlay._details.service_rows[0][1].contains("REPAIR") and overlay._service_feedback.get("accepted", false) and state.material_order.is_repair_order(), "Actual popup authorizes material fulfillment")
			var cancel_id: int = overlay.action_job_id("CANCEL")
			check(cancel_id > 0 and overlay.action_available("CANCEL", "BT-01") and overlay._details.faults[0].cost == "05 ELECTRICAL", "H1 exact repair authorization and derived cost")
			var authorized_state := state.export_state()
			check(not session.equipment_service_command("CANCEL", "BT-01", cancel_id + 1).accepted and state.export_state() == authorized_state, "Stale cancellation identity is rejected without mutation")
			var cancel_copy := Session.new(TimingFixture.new())
			var cancel_problem := cancel_copy.state.restore_candidate(authorized_state)
			check(cancel_problem.is_empty(), "Cancellation preview restores: " + cancel_problem)
			if cancel_problem.is_empty():
				check(cancel_copy.equipment_service_command("CANCEL", "BT-01", cancel_id).accepted, "Exact eligible authorization uses normal cancellation boundary")
				check(not cancel_copy.equipment_service_command("CANCEL", "BT-01", cancel_id).accepted, "Canceled authorization cannot be canceled twice")
			cancel_copy.free()
			for second in range(120):
				if state.material_status_for("BT-01") == State.MaterialOrder.CARRIED:
					break
				session.advance(1.0)
			check(state.material_status_for("BT-01") == State.MaterialOrder.CARRIED, "Material fulfillment dispatches actual repair")
			var dispatched_state: Dictionary = state.export_state()
			app._dispatch(4)
			_tap_button_signals(app._logistics_page.facility_buttons["logistics_service"])
			await process_frame
			check(app.page == "logistics_service" and state.export_state() == dispatched_state, "Service navigation during active repair preserves station state")
			app._dispatch(1)
			await process_frame
			overview = app._electrical_overview
			check(is_instance_valid(overview._contact_fault_effects.get("BT-01")) and overview._contact_fault_effects.get("BT-01").is_processing(), "Repair in flight retains fault animation after reentry")
			app._set_maintenance_mode(true)
			_click_schematic(overview, Vector2(480, 157))
			overlay = overview._maintenance
			origin = overlay.get_global_rect().position
			check(overlay._details.service_rows[0][1].contains("REPAIR") and not overlay.action_available("REPAIR", "BT-01"), "Reopened maintenance reads current repair rather than stale eligibility")
			session.advance(40.0)
			check(overlay._details.condition == "VERIFY AFTER REPAIR" and overlay._details.service_rows[2][1].begins_with("SUCCESS") and not overlay.action_available("REPAIR", "BT-01") and not model.readings().tie.closed and not model.tie_position_mismatch(), "Repair follows previous OPEN but receipt is not physical health verification")
			check(overlay._details.faults.size() == 1 and overlay._details.faults[0].status == "VERIFICATION REQUIRED" and overlay._details.faults[0].role == "unknown", "Post-repair verification is neutral rather than an active fault")
			app._dispatch(9)
			app._dispatch(9)
			check(is_instance_valid(overview._contact_fault_effects.get("BT-01")) and not overview._contact_fault_effects.get("BT-01").visible and not overview._contact_fault_effects.get("BT-01").is_processing(), "Repair stops and hides animation without a further command")
			_click_schematic(overview, Vector2(480, 157))
			check(model.readings().tie.closed and not model.tie_position_mismatch(), "Normal direct CLOSE succeeds after repair")
			session.advance(30.0)
			app._set_maintenance_mode(true)
			_click_schematic(overview, Vector2(480, 157))
			_comms_click(origin + overlay._service_button_rect(0).get_center())
			session.advance(40.0)
			check(overlay._details.inspection == "NO WELD DETECTED" and overlay._details.condition == "NO WELD REPORTED", "Subsequent acquired inspection verifies repaired mechanism")
	app.queue_free()
	await process_frame

func _test_weld_pv_debug() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	var session = app.station_session
	var model = session.state.electrical
	var target := "PV-01/DC-ISOLATOR"
	var alert_key := "electrical/" + target + "/CONTACT_FAULT"
	check(not session.debug_weld_contact(target), "PV fault injection requires paused developer boundary")
	app._dispatch(7)
	check(_press_config_button(app, "DEBUG") and _press_config_button(app, "ELECTRICAL") and _press_config_button(app, "CLOSE + WELD PV-01"), "Paused debug exposes PV contact weld")
	await process_frame
	var launched: bool = app.page == "electrical" and not session.is_config_paused() and model.contact_fault_occurrence(target) > 0 and not model.contact_position_mismatch(target)
	check(launched, "PV debug returns to live electrical instrument without visible fault")
	if not launched:
		app.queue_free()
		await process_frame
		return
	check(not session.state.alerts.readings().any(func(item: Dictionary) -> bool: return item.key == alert_key), "Latent PV weld alone does not raise an alert")
	if app.page == "electrical":
		var overview = app._electrical_overview
		var point := Vector2(398, 337)
		var initial: Array = overview._static_signature(model.readings())
		_click_schematic(overview, point)
		check(model.contact_position_mismatch(target) and model.readings().panels[0].connected and overview._command_result.contains("POSITION MISMATCH") and initial != overview._static_signature(model.readings()), "PV OPEN retains actual closed contact and reports observed mismatch")
		var effect = overview._contact_fault_effects.get("PV-01")
		check(is_instance_valid(effect) and effect.is_processing() and not is_instance_valid(overview._contact_fault_effects.get("BT-01")), "PV mismatch creates only its own retained effect")
		if is_instance_valid(effect):
			check(effect.blade_origin == Vector2(398, 332) and effect.closed_end == Vector2(0, 10) and effect.open_end == Vector2(7, 10) and effect.caption_center == Vector2(398, 413), "PV effect aligns to vertical DC contact and caption")
			var saved: Dictionary = session.state.export_state()
			var geometry: Array = overview._geometry_commands
			effect.phase = 0.0
			effect._update_pose()
			check(effect._closed_blade.visible and not effect._open_blade.visible and is_equal_approx(effect._message.self_modulate.a, 1.0), "PV mismatch begins with bright closed glyph")
			effect._process(0.25)
			check(effect._closed_blade.visible and effect._applied_pose == 1, "PV sub-phase keeps closed pose")
			effect._process(0.25)
			check(effect._open_blade.visible and not effect._closed_blade.visible and is_equal_approx(effect._message.self_modulate.a, 0.45), "PV alternates open glyph with stepped caption")
			effect._process(0.5)
			check(effect._closed_blade.visible and session.state.export_state() == saved and is_same(geometry, overview._geometry_commands), "PV blink period changes neither physical model nor static geometry")
			overview.hide()
			check(not effect.is_processing(), "Hidden PV mismatch effect suspends processing")
			overview.show()
			check(effect.is_processing(), "Visible PV mismatch effect resumes processing")
		check(session.state.electrical_diagnostics.history().any(func(event: Dictionary) -> bool: return event.target == target and event.channel == "POSITION FEEDBACK" and event.value == "POSITION MISMATCH"), "PV position symptom records exact contact identity in history")
		var held := InputEventMouseButton.new()
		held.button_index = MOUSE_BUTTON_LEFT
		var factor: float = minf(overview.size.x / 960.0, overview.size.y / 450.0)
		held.position = (overview.size - Vector2(960, 450) * factor) * 0.5 + point * factor
		held.pressed = true
		overview._gui_input(held)
		session.electrical_command("close", "PV-01")
		session.electrical_command("open", "PV-01")
		held.pressed = false
		overview._gui_input(held)
		check(model.contact_position_mismatch(target), "Restored PV binding cannot revive held overview press")
		_click_schematic(overview, point)
		check(not model.contact_position_mismatch(target) and model.contact_fault_occurrence(target) > 0, "PV overview reverses retained command without clearing weld")
		check(is_instance_valid(effect) and not effect.visible and not effect.is_processing(), "PV withdrawal hides and suspends the effect")
		overview.command_requested.emit("inspect_selected", "PV-01")
		await process_frame
		check(app.page == "electrical_control" and app._electrical_controls.selected_id == "PV-01", "PV detail opens")
		if app.page == "electrical_control":
			var controls = app._electrical_controls
			_click_equipment_diagram(controls._diagram, Vector2(80, 140))
			check(model.contact_position_mismatch(target) and controls.command_slots()[3].action == "close", "Solar detail failed OPEN exposes reverse command")
			var diagram = controls._diagram
			held.position = diagram._origin() + Vector2(80, 140) * diagram._scale()
			held.pressed = true
			diagram._gui_input(held)
			session.electrical_command("close", "PV-01")
			session.electrical_command("open", "PV-01")
			held.pressed = false
			diagram._gui_input(held)
			check(model.contact_position_mismatch(target), "Restored PV binding cannot revive held solar detail press")
			_click_equipment_diagram(controls._diagram, Vector2(80, 140))
			check(not model.contact_position_mismatch(target), "Solar detail withdraws failed OPEN")
			_click_equipment_diagram(controls._diagram, Vector2(80, 140))
		var before: Dictionary = session.state.export_state()
		app._open_diagnostics()
		app._inspect_diagnostic_target(target)
		await process_frame
		check(app.page == "electrical" and app._maintenance_mode and app._electrical_overview._maintenance.selected_target == target and session.state.export_state() == before, "PV diagnostic target opens the exact service zone without mutation")
		app._open_alerts_from_bar(alert_key)
		await process_frame
		check(app.page == "electrical" and app._maintenance_mode and app._electrical_overview._maintenance.selected_target == target and session.state.export_state() == before, "PV contact alert opens its maintenance popup without mutation")
		if app.page == "electrical" and app._maintenance_mode:
			overview = app._electrical_overview
			check(is_instance_valid(overview._contact_fault_effects.get("PV-01")) and overview._contact_fault_effects.get("PV-01").is_processing(), "Reentered schematic retains PV mismatch effect beneath maintenance")
			var overlay = app._electrical_overview._maintenance
			if overlay.selected_target == target:
				check(overlay._details.rows.has(["POSITION FEEDBACK", "MISMATCH"]) and overlay.action_available("INSPECT", target) and not overlay.action_available("REPAIR", target) and overlay._details.faults[0].name == "POSITION MISMATCH", "PV maintenance exposes inference but not latent diagnosis")
				var origin: Vector2 = overlay.get_global_rect().position
				_comms_click(origin + overlay._service_button_rect(0).get_center())
				session.advance(40.0)
				check(overlay._details.condition == "WELD REPORTED" and overlay.action_available("REPAIR", target) and overlay._details.faults[0].cost == "05 ELECTRICAL", "Received PV diagnosis enables actual replacement procedure")
				check(model.set_generator_running_for_scenario("GT-03", true) and model.set_connected("GT-03", true) and model.set_feeder_priority("FDR-03", 1), "Supply PV repair material fixture")
				session.state.refresh_communications_power()
				_comms_click(origin + overlay._service_button_rect(1).get_center())
				for i in range(240):
					if session.state.material_status_for(target) == State.MaterialOrder.CARRIED:
						break
					session.advance(1.0)
				check(session.state.material_status_for(target) == State.MaterialOrder.CARRIED, "PV popup authorizes real material dispatch")
				if session.state.material_status_for(target) == State.MaterialOrder.CARRIED:
					session.advance(40.0)
					check(overlay._details.condition == "VERIFY AFTER REPAIR" and not model.readings().panels[0].connected and not model.contact_position_mismatch(target), "PV repair restores outstanding OPEN and neutral verification state")
					check(is_instance_valid(overview._contact_fault_effects.get("PV-01")) and not overview._contact_fault_effects.get("PV-01").visible and not overview._contact_fault_effects.get("PV-01").is_processing(), "PV repair hides and suspends the effect")
					check(not session.state.alerts.readings().any(func(item: Dictionary) -> bool: return item.key == alert_key), "Received PV repair clears contact caution")
	app.queue_free()
	await process_frame

func _test_maintenance_resize() -> void:
	# A standalone overview allows deterministic logical sizes independent of
	# the runner window. No model publication occurs between the two layouts.
	var model = State.new(TimingFixture.new()).electrical
	var probe := ElectricalOverview.new("amber")
	probe.size = Vector2(960, 450)
	root.add_child(probe)
	await process_frame
	probe.refresh(model.readings())
	probe.set_maintenance_mode(true)
	await process_frame
	var overlay = probe._maintenance
	var destinations: Array = []
	probe.command_requested.connect(func(action: String, target: String) -> void: destinations.append([action, target]))
	var old_rect: Rect2 = ElectricalOverview.diagnostic_rect(probe.size.x)
	var old_point := old_rect.get_center() * ElectricalOverview.header_scale(probe.size.x)
	check(overlay._binding_at(old_point).get("key") == "diagnostics", "Maintenance diagnostic binding matches initial header")
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = old_point
	event.pressed = true
	probe._gui_input(event)
	var region_signature: Array = probe._region_key.duplicate(true)
	probe.size = Vector2(1360, 450)
	await process_frame
	var new_rect: Rect2 = ElectricalOverview.diagnostic_rect(probe.size.x)
	var new_point := new_rect.get_center() * ElectricalOverview.header_scale(probe.size.x)
	check(probe._region_key == region_signature and new_rect != old_rect, "Resize changes header geometry without a model update")
	check(overlay._zone_by_key("diagnostics").get("rect") == new_rect and overlay._binding_at(new_point).get("key") == "diagnostics", "Maintenance diagnostic region immediately follows resized header")
	check(overlay._binding_at(old_point).get("key") != "diagnostics", "Old maintenance diagnostic position no longer binds navigation")
	event.position = new_point
	event.pressed = false
	probe._gui_input(event)
	check(destinations.is_empty(), "Resize invalidates a held maintenance navigation click")
	event.pressed = true
	probe._gui_input(event)
	event.pressed = false
	probe._gui_input(event)
	check(destinations == [["inspect_diagnostics", "POWER"]], "New diagnostic header position activates the correct navigation")
	probe.queue_free()
	await process_frame

# Real CONFIG button launch; use fresh stations for each independent preset.
func _test_switchgear_debug_scenarios() -> void:
	for random_subset in [false, true]:
		var app = Scene.instantiate()
		app.station_session = Session.new(TimingFixture.new())
		root.add_child(app)
		app.station_session.set_physics_process(false)
		await process_frame
		var session = app.station_session
		var state: State = session.state
		var model = state.electrical
		var before: Dictionary = state.export_state()
		var now: int = state.scenario_seconds()
		check(session.debug_weld_switchgear(random_subset).is_empty() and state.export_state() == before, "Bulk fault admission rejects unpaused mutation")
		app._dispatch(7)
		check(_press_config_button(app, "DEBUG") and _press_config_button(app, "ELECTRICAL"), "Navigate to paused switchgear debug category")
		check(state.export_state() == before, "Debug menu navigation does not inject faults")
		var caption := "WELD + OPEN RANDOM" if random_subset else "WELD + OPEN ALL"
		check(_press_config_button(app, caption), "Launch real switchgear debug scenario: " + caption)
		await process_frame
		check(app.page == "electrical" and not session.is_config_paused() and state.scenario_seconds() == now, "Bulk scenario returns to Electrical without elapsed simulation")
		var count := 0
		var alerts: Array = state.alerts.readings().filter(func(item: Dictionary) -> bool: return String(item.key).ends_with("/CONTACT_FAULT"))
		for target in State.Electrical.CONTACT_TARGETS:
			var faulted: bool = model.contact_fault_occurrence(target) > 0
			count += int(faulted)
			check(model.contact_position_mismatch(target) == faulted, "Batch exposes only selected physical contacts / " + target)
			check(model.service_evidence(target).last.is_empty() and not state.equipment_service_reading(target).actions.REPAIR.available, "Batch fabricates neither diagnosis nor repair authorization / " + target)
			if faulted:
				check(model.contact_fault_occurrence(target) == 1 and alerts.any(func(item: Dictionary) -> bool: return item.destination.equipment == target), "Batch produces one independent fault/caution / " + target)
			else:
				check(model.export_state().contacts[target] == before.electrical.contacts[target], "Unselected contact state preserved / " + target)
		check((count >= 1 and count <= 13) if random_subset else count == 14, "Batch selects requested contact density")
		check(alerts.size() == count and app._electrical_overview._contact_fault_effects.size() == count, "Exact mismatch count reaches alerts and retained effects")
		var saved: Dictionary = state.export_state()
		var restored := State.new(TimingFixture.new())
		check(restored.restore_candidate(saved).is_empty() and restored.export_state() == saved, "Batch scenario restores exact physical and observed state")
		if not random_subset:
			session.set_config_paused(true)
			check(session.debug_weld_switchgear(false).is_empty() and session.debug_weld_switchgear(true).is_empty() and state.export_state() == saved, "Already faulted catalogue does not renew occurrences")
		app.queue_free()
		await process_frame

# Exercise every command independently of the bulk debug scenarios.
func _test_expanded_contact_commands() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	var session = app.station_session
	var model = session.state.electrical
	app._dispatch(1)
	await process_frame
	var overview = app._electrical_overview
	for target in State.Electrical.CONTACT_TARGETS:
		var parent: String = target.get_slice("/", 0)
		check(model.weld_contact_for_scenario(target, true), "Contact fixture admitted: " + target)
		session.electrical_command("close", parent)
		var region: Dictionary = {}
		for candidate in overview._hit_regions():
			if candidate.target == parent and candidate.action == "open":
				region = candidate
				break
		check(not region.is_empty(), "Overview offers OPEN: " + target)
		if region.is_empty():
			continue
		var point: Vector2 = region.rect.get_center()
		_click_schematic(overview, point)
		check(model.contact_position_mismatch(target), "Overview OPEN observes welded contact: " + target)
		var held := InputEventMouseButton.new()
		held.button_index = MOUSE_BUTTON_LEFT
		var factor: float = minf(overview.size.x / 960.0, overview.size.y / 450.0)
		held.position = (overview.size - Vector2(960, 450) * factor) * 0.5 + point * factor
		held.pressed = true
		overview._gui_input(held)
		session.electrical_command("close", parent)
		session.electrical_command("open", parent)
		held.pressed = false
		overview._gui_input(held)
		check(model.contact_position_mismatch(target), "Restored overview binding does not revive held press: " + target)
		_click_schematic(overview, point)
		check(not model.contact_position_mismatch(target) and model.contact_fault_occurrence(target) > 0, "Overview CLOSE withdraws command without repair: " + target)
	# Full density: all effects are independently retained and only active
	# mismatches process. A frame-step does not change model or static lists.
	for target in State.Electrical.CONTACT_TARGETS:
		session.electrical_command("open", target.get_slice("/", 0))
	await process_frame
	check(overview._contact_fault_effects.size() == 14, "All fourteen contact effects retained by equipment identity")
	var contact_alerts: Array = session.state.alerts.readings().filter(func(item: Dictionary) -> bool: return String(item.key).ends_with("/CONTACT_FAULT"))
	check(contact_alerts.size() == 14 and contact_alerts.all(func(item: Dictionary) -> bool: return item.destination.equipment in State.Electrical.CONTACT_TARGETS), "All fourteen simultaneous contact cautions retain canonical destinations")
	var saved: Dictionary = session.state.export_state()
	var geometry: Array = overview._geometry_commands
	var motion: Array = overview._motion_key
	for target in State.Electrical.CONTACT_TARGETS:
		var parent: String = target.get_slice("/", 0)
		var effect = overview._contact_fault_effects.get(parent)
		check(is_instance_valid(effect) and effect.is_processing(), "Simultaneous mismatch active: " + parent)
		if not is_instance_valid(effect):
			continue
		effect.phase = 0.0
		effect._update_pose()
		effect._process(0.5)
		check(effect._open_blade.visible and not effect._closed_blade.visible, "Independent retained open pose: " + parent)
	check(session.state.export_state() == saved and is_same(geometry, overview._geometry_commands) and overview._motion_key == motion, "Full mismatch density animation preserves physical model and retained static and flow data")
	overview.hide()
	for effect in overview._contact_fault_effects.values():
		check(not effect.is_processing(), "Hidden contact effect suspends")
	overview.show()
	session.electrical_command("close", "PV-02")
	check(not overview._contact_fault_effects["PV-02"].is_processing() and overview._contact_fault_effects["PV-03"].is_processing(), "One resolved mismatch leaves adjacent effect active")
	check(not session.state.alerts.readings().any(func(item: Dictionary) -> bool: return item.key == "electrical/PV-02/DC-ISOLATOR/CONTACT_FAULT") and session.state.alerts.readings().any(func(item: Dictionary) -> bool: return item.key == "electrical/PV-03/DC-ISOLATOR/CONTACT_FAULT"), "Resolving one mismatch clears only its caution")
	for target in State.Electrical.CONTACT_TARGETS:
		session.electrical_command("close", target.get_slice("/", 0))
	for effect in overview._contact_fault_effects.values():
		check(not effect.visible and not effect.is_processing(), "Resolved contact effect is dormant")
	# All fourteen are now routable from real diagnostics and alerts.
	for target in State.Electrical.CONTACT_TARGETS:
		var parent: String = target.get_slice("/", 0)
		session.electrical_command("open", parent)
		var before_route: Dictionary = session.state.export_state()
		app._open_diagnostics()
		app._inspect_diagnostic_target(target)
		await process_frame
		check(app.page == "electrical" and app._maintenance_mode and app._electrical_overview._maintenance.selected_target == target and session.state.export_state() == before_route, "Exact diagnostic maintenance route is nonmutating: " + target)
		if app.page == "electrical" and app._maintenance_mode:
			var overlay = app._electrical_overview._maintenance
			check(overlay._details.rows.has(["POSITION FEEDBACK", "MISMATCH"]) and overlay.action_available("INSPECT", target) and not overlay.action_available("REPAIR", target) and not overlay._details.faults.is_empty() and overlay._details.faults[0].name == "POSITION MISMATCH", "H1 exposes symptom without latent diagnosis: " + target)
		app._open_alerts_from_bar("electrical/" + target + "/CONTACT_FAULT")
		await process_frame
		check(app.page == "electrical" and app._maintenance_mode and app._electrical_overview._maintenance.selected_target == target and session.state.export_state() == before_route, "Exact contact alert route is nonmutating: " + target)
		session.electrical_command("close", parent)
	app._set_maintenance_mode(false)
	app._open_diagnostics()
	var rejected_route: Dictionary = session.state.export_state()
	app._inspect_diagnostic_target("GT-01/ISOLATOR")
	check(app.page == "diagnostics" and session.state.export_state() == rejected_route and not app._valid_alert_destination({"system": "electrical", "instrument": "maintenance", "equipment": "GT-01/ISOLATOR"}), "Malformed component role cannot route to a different machine")
	# Exercise generator native operation button through the real controller.
	app._open_electrical_target("GT-01")
	await process_frame
	var controls = app._electrical_controls
	var generator := "GT-01/OUTPUT-CONTACT"
	controls._operation_buttons[3].button_down.emit()
	controls._operation_buttons[3].pressed.emit()
	check(model.contact_position_mismatch(generator) and controls.command_slots()[3].action == "close", "Generator detail reverses retained command")
	check(controls._status.text.contains("POS MISMATCH") and controls._detail.text.contains("CMD OP"), "Generator detail distinguishes actual and commanded position")
	controls._operation_buttons[3].button_down.emit()
	session.electrical_command("close", "GT-01")
	session.electrical_command("open", "GT-01")
	controls._operation_buttons[3].pressed.emit()
	check(model.contact_position_mismatch(generator), "Generator detail rejects revived held operation")
	controls._operation_buttons[3].button_down.emit()
	controls._operation_buttons[3].pressed.emit()
	check(not model.contact_position_mismatch(generator), "Generator detail CLOSE withdraws mismatch")
	# Storage diagram uses requested position for hits but actual for the blade.
	app._open_electrical_target("BAT-A")
	await process_frame
	var storage = app._electrical_controls._diagram
	var bank := "BAT-A/AC-ISOLATOR"
	_click_equipment_diagram(storage, Vector2(122, 77))
	check(model.contact_position_mismatch(bank) and model.readings().banks[0].connected, "Storage OPEN preserves actual AC path")
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.position = storage._origin() + Vector2(122, 77) * storage._scale()
	press.pressed = true
	storage._gui_input(press)
	session.electrical_command("close", "BAT-A")
	session.electrical_command("open", "BAT-A")
	press.pressed = false
	storage._gui_input(press)
	check(model.contact_position_mismatch(bank), "Storage rejects revived held operation")
	_click_equipment_diagram(storage, Vector2(122, 77))
	check(not model.contact_position_mismatch(bank), "Storage CLOSE withdraws mismatch")
	# Distribution transfer remains unavailable while physically closed.
	app._open_distribution("FDR-01")
	await process_frame
	var dist = app._distribution
	var feeder := "FDR-01/ISOLATOR"
	_click_schematic(dist, Vector2(158, 159))
	check(model.contact_position_mismatch(feeder) and dist.command_slots()[5].action == "close" and not dist.command_slots().has(6), "Feeder OPEN preserves actual isolation interlock and offers CLOSE")
	var before_bus: String = dist._feeder().bus
	var transfer: Dictionary = session.electrical_command("bus_b" if before_bus == "A" else "bus_a", "FDR-01")
	check(not transfer.accepted and dist._feeder().bus == before_bus, "Welded feeder rejects transfer at physical owner")
	var factor: float = minf(dist.size.x / 960.0, dist.size.y / 450.0)
	press.position = dist.canvas_origin(factor) + Vector2(158, 159) * factor
	press.pressed = true
	dist._gui_input(press)
	session.electrical_command("close", "FDR-01")
	session.electrical_command("open", "FDR-01")
	press.pressed = false
	dist._gui_input(press)
	check(model.contact_position_mismatch(feeder), "Distribution rejects revived held contact")
	_click_schematic(dist, Vector2(158, 159))
	check(not model.contact_position_mismatch(feeder) and model.readings().feeders[0].connected and not dist.command_slots().has(6), "Feeder CLOSE withdraws command without enabling transfer")
	# A repaired neighbor may transfer while another welded feeder is
	# still mismatched. Its retained effect must follow the actual new slot.
	app._dispatch(1)
	await process_frame
	overview = app._electrical_overview
	session.electrical_command("open", "FDR-03")
	var shifted = overview._contact_fault_effects.get("FDR-03")
	check(is_instance_valid(shifted), "Feeder mismatch has retained effect on reentry")
	if is_instance_valid(shifted):
		var prior: Vector2 = shifted.blade_origin
		var prior_phase: float = shifted.phase
		check(model.complete_contact_replacement(feeder, model.contact_fault_occurrence(feeder)), "Fixture restores neighbor contact")
		session.electrical_command("open", "FDR-01")
		var moved: Dictionary = session.electrical_command("bus_b" if before_bus == "A" else "bus_a", "FDR-01")
		check(moved.accepted and shifted == overview._contact_fault_effects.get("FDR-03") and shifted.blade_origin.x != prior.x and shifted._open_blade.position == shifted.blade_origin and shifted._message.position == shifted.caption_center and shifted.phase == prior_phase and shifted.is_processing(), "Feeder slot transfer relocates active effect without resetting phase")
	app.queue_free()
	await process_frame

func _test_electrical_pointer_access() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	app._dispatch(1)
	await process_frame
	var before: Dictionary = app.station_session.state.electrical.readings()
	for unit in [{"id": "GT-01", "x": 80}, {"id": "GT-02", "x": 192}, {"id": "GT-03", "x": 304}, {"id": "DG-01", "x": 800}]:
		var point := Vector2(unit.x, 109)
		_click_schematic(app._electrical_overview, point)
		check(app.page == "electrical" and app._electrical_overview.selected_id == unit.id, "Single click selects generator")
		_click_schematic(app._electrical_overview, point, true)
		check(app.page == "electrical_control" and app._electrical_controls.selected_id == unit.id and app.station_session.state.electrical.readings() == before, "Double-click inspects exact generator without operation")
		app._dispatch(9)
		await process_frame
	_click_schematic(app._electrical_overview, Vector2(800, 57))
	check(app.page == "electrical_control" and app._electrical_controls.selected_id == "DG-01", "Centered diesel management entry")
	app._dispatch(9)
	await process_frame
	_click_schematic(app._electrical_overview, Vector2(192, 57))
	check(app.page == "electrical_control" and app._control_section == "geo", "Direct geothermal group entry in SYS")
	var controls = app._electrical_controls
	controls.select_device("GT-03")
	controls._operation_buttons[2].button_down.emit()
	controls.select_device("GT-01")
	controls._operation_buttons[2].pressed.emit()
	check(app.station_session.state.electrical.readings() == before, "Held operation cannot act on newly selected generator")
	controls.select_device("GT-03")
	controls._operation_buttons[2].button_down.emit()
	controls._operation_buttons[2].pressed.emit()
	check(app.station_session.state.electrical.readings().generators[2].startup_remaining > 0, "Direct generator start in SYS")
	controls._operation_buttons[2].button_down.emit()
	controls._operation_buttons[2].pressed.emit()
	check(app.station_session.state.electrical.readings().generators[2].startup_remaining == 0, "Direct generator abort in SYS")
	app._dispatch(9)
	await process_frame
	_click_schematic(app._electrical_overview, Vector2(613, 436))
	check(app.page == "electrical_control" and app._electrical_controls.selected_id == "BT-01" and not app.station_session.state.electrical.readings().tie.closed, "Switchgear footer inspects tie without switching")
	await process_frame
	_click_equipment_diagram(app._electrical_controls._diagram, Vector2(240, 119))
	check(app.station_session.state.electrical.readings().tie.closed, "Direct detail contact in SYS")
	app._dispatch(9)
	await process_frame
	_click_schematic(app._electrical_overview, Vector2(346, 436))
	check(app.page == "power_management", "Direct power management entry in SYS")
	app._dispatch(9)
	await process_frame
	_click_schematic(app._electrical_overview, Vector2(479, 436))
	check(app.page == "distribution" and app._distribution.feeder_id.is_empty(), "Direct distribution selector entry in SYS")
	await process_frame
	_click_schematic(app._distribution, Vector2(200, 137))
	check(app.page == "distribution" and app._distribution.feeder_id == "FDR-01", "Direct feeder row entry")
	await process_frame
	var consumer: String = app._distribution.selected_id
	var before_assignment: Dictionary = app.station_session.state.electrical.readings()
	_click_schematic(app._distribution, Vector2(640, 83))
	check(app._distribution.assigning and app.station_session.state.electrical.readings() == before_assignment, "Direct assignment preview is nonmutating")
	_click_schematic(app._distribution, Vector2(874, 33))
	check(not app._distribution.assigning and app.station_session.state.electrical.readings() == before_assignment, "Pointer CANCEL preserves allocation")
	_click_schematic(app._distribution, Vector2(640, 83))
	_right_click()
	check(not app._distribution.assigning and app._distribution.selected_id == consumer, "Cancel assignment preview")
	var dist = app._distribution
	var contact_event := InputEventMouseButton.new()
	contact_event.button_index = MOUSE_BUTTON_LEFT
	var dist_scale: float = minf(dist.size.x / 960.0, dist.size.y / 450.0)
	contact_event.position = dist.canvas_origin(dist_scale) + Vector2(158, 159) * dist_scale
	contact_event.pressed = true
	dist._gui_input(contact_event)
	var initially_connected: bool = app.station_session.state.electrical.readings().feeders[0].connected
	app.station_session.electrical_command("open" if initially_connected else "close", "FDR-01")
	var changed_contact: Dictionary = app.station_session.state.electrical.readings()
	contact_event.pressed = false
	dist._gui_input(contact_event)
	check(app.station_session.state.electrical.readings() == changed_contact, "Held contact cannot reverse a changed state")
	app.station_session.electrical_command("close" if initially_connected else "open", "FDR-01")
	app._dispatch(1)
	await process_frame
	_click_schematic(app._electrical_overview, Vector2(480, 306))
	check(app.page == "electrical_control" and app._electrical_controls.selected_id == "PV-CTRL", "Direct PV controller entry")
	await process_frame
	_click_equipment_diagram(app._electrical_controls._diagram, Vector2(400, 305))
	check(app.station_session.state.electrical.readings().solar_target == "BAT-B", "Direct solar routing in SYS")
	_click_equipment_diagram(app._electrical_controls._diagram, Vector2(80, 76))
	check(app._electrical_controls.selected_id == "PV-01", "Panel graphic selects equipment")
	var panel_before: bool = app.station_session.state.electrical.readings().panels[0].connected
	_click_equipment_diagram(app._electrical_controls._diagram, Vector2(80, 136))
	check(app.station_session.state.electrical.readings().panels[0].connected != panel_before, "Panel graphic contact operates independently")
	app._dispatch(9)
	await process_frame
	_click_schematic(app._electrical_overview, Vector2(885, 274))
	await process_frame
	var storage = app._electrical_controls._diagram
	var bank_before: bool = app.station_session.state.electrical.readings().banks[0].connected
	_click_equipment_diagram(storage, Vector2(122, 159))
	check(app._electrical_controls.selected_id == "BAT-A" and app.station_session.state.electrical.readings().banks[0].connected == bank_before, "Battery graphic inspection is nonmutating")
	_click_equipment_diagram(storage, Vector2(122, 77))
	check(app.station_session.state.electrical.readings().banks[0].connected != bank_before, "Battery AC contact operates independently")
	var after_contact: Dictionary = app.station_session.state.electrical.readings()
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.position = storage._origin() + Vector2(122, 77) * storage._scale()
	press.pressed = true
	storage._gui_input(press)
	press.position = storage._origin() + Vector2(357, 77) * storage._scale()
	press.pressed = false
	storage._gui_input(press)
	check(app.station_session.state.electrical.readings() == after_contact, "Cross-bank drag cannot operate another contact")
	check(app.shell.buttons[1].subsystem_active, "Electrical pointer operations preserve SYS")
	app.station_session.state.electrical.set_geothermal_factor(0.0)
	app._refresh_overview()
	await process_frame
	_click_balance(app)
	var diagnostics = app._diagnostics_page
	check(diagnostics._finding_list.item_count == diagnostics.finding_count() and diagnostics.finding_count() > 1, "Current findings have direct rows in SYS")
	for i in range(diagnostics._finding_list.item_count):
		check(not diagnostics._finding_list.is_item_tooltip_enabled(i), "Electrical finding disables native item tooltip fallback")
	if diagnostics.finding_count() > 1:
		diagnostics._finding_list.item_selected.emit(1)
		check(diagnostics.position().finding == diagnostics._finding_list.get_item_metadata(1), "Finding row selects stable identity")
	app.queue_free()
	await process_frame

func _test_subsystem_navigation() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	check(app.page == "home", "New session defaults to MAIN subsystem mode")
	var captions := ["MAIN", "ELECTRICAL", "COMMS", "TECHNICAL", "LOGISTICS", "DATA", "TACTICAL"]
	for i in range(7):
		check(app.shell.buttons[i].command == captions[i], "Fixed subsystem caption")
	check(app.shell.buttons[0].subsystem_active and not app.shell.buttons[3].disabled and not app.shell.buttons[6].disabled and not app.shell.buttons[4].disabled and not app.shell.buttons[5].disabled, "All seven fixed subsystem destinations are available")
	check([app.shell.buttons[7].command, app.shell.buttons[8].command, app.shell.buttons[9].command] == ["CONFIG", "NETWORK", "BACK"] and app.shell.buttons[9].disabled, "Side navigation is fixed and root BACK is inert")
	_tap_button_signals(app.shell.buttons[3])
	check(app.page == "technical" and app.shell.buttons[3].subsystem_active and app.shell.content.get_child_count() == 0, "TECHNICAL opens an intentionally blank workspace")
	_tap_button_signals(app.shell.buttons[6])
	check(app.page == "tactical" and app.shell.buttons[6].subsystem_active and app.shell.content.get_child_count() == 0, "TACTICAL opens an intentionally blank workspace")
	app._dispatch(9)
	check(app.page == "home", "BACK from placeholder follows fixed parent to MAIN")
	var before: Dictionary = app.station_session.state.electrical.readings()
	_tap_button_signals(app.shell.buttons[1])
	check(app.page == "electrical" and app.shell.buttons[1].subsystem_active, "Pointer subsystem entry")
	app._electrical_overview.command_requested.emit("inspect_selected", "BAT-A")


	check(app.page == "electrical_control" and app._control_section == "storage", "Direct storage instrument access")
	# The detailed diagram already has independent held-contact tests.
	app._electrical_controls.select_device("BAT-A")
	app._electrical_controls.select_device("BAT-B")
	check(app.station_session.state.electrical.readings() == before, "Selection does not operate a different bank")

	var native_comms := InputEventKey.new()
	native_comms.keycode = KEY_F17
	native_comms.pressed = true
	app.preferences.keyboard_compatibility = false
	app._input(native_comms)
	check(app.page == "communications", "COMMS first entry with native key and aliases disabled")
	app._communications.select_device("SAT-02")
	_comms_button(app._communications._controls["SAT-02/assign"])

	check(app._communications._assignment == "SAT-02", "Pointer assignment preview in subsystem mode")
	var rack: String = app.station_session.state.satellites.data_session("SAT-02").rack
	app._dispatch(1)
	check(app.page == "electrical_control" and app._electrical_controls.selected_id == "BAT-B", "Resume selected storage instrument")
	app._dispatch(2)
	check(app._communications.selected_id == "SAT-02" and app._communications._assignment.is_empty(), "Subsystem switch discards COMMS preview but retains selection")
	check(app.station_session.state.satellites.data_session("SAT-02").rack == rack, "Abandoned preview never assigns rack")
	_comms_button(app._communications._controls["register/inspect"])

	check(app.page == "satellite", "Pointer command opens satellite control")
	app._satellite._terminal_box.pressed.emit()
	check(app.page == "satellite_data", "Direct satellite pointer shortcut bypasses global CONFIG binding")
	app._dispatch(1)
	app._dispatch(2)
	check(app.page == "satellite_data" and app._satellite_data.terminal_id == "SAT-02", "Resume satellite data terminal")
	app._dispatch(2)
	check(app.page == "communications", "Active COMMS shortcut resets nested instrument")
	app._dispatch(1)
	check(app.page == "electrical_control" and app._electrical_controls.selected_id == "BAT-B", "Electrical workspace remains independent")
	# Fixed bottom keys cannot release into a different instrument after navigation.
	app.shell.buttons[0].button_down.emit()
	app._dispatch(2)
	app.shell.buttons[0].button_up.emit()
	app.shell.buttons[0].pressed.emit()
	check(app.page == "communications", "Navigation cancels the held global shortcut")
	app._dispatch(1)
	check(app.page == "electrical_control" and app.shell.buttons[1].subsystem_active, "Resume independent storage workspace")

	app._dispatch(1)
	check(app.page == "electrical", "Active subsystem returns to overview")
	app._dispatch(2)
	app._dispatch(1)
	check(app.page == "electrical", "Overview reset replaces remembered detail")
	app._dispatch(1)
	check(app.page == "electrical", "Repeated overview key is a no-op")
	app._electrical_overview.command_requested.emit("inspect_power_management", "")

	check(app.page == "power_management", "Management available without changing modes")
	app._power_management.select_source("BAT-A")
	app._power_management.select_field(1)
	var old_management = app._power_management
	old_management._drag_start(1)
	old_management._field_rows[1].slider.value = 80.0
	app._dispatch(2)
	old_management._drag_end(true, 1)
	check(app.station_session.state.electrical.readings() == before, "Leaving during slider drag rejects late release")
	app._dispatch(1)
	check(app.page == "power_management" and app._power_management.selected_source == "BAT-A" and app._power_management.selected_field == 1, "Resume management source and field")
	check(is_equal_approx(app._power_management._policy_meter.target, 1.0), "Resume committed value, not slider preview")
	app._dispatch(1)
	app.page = "auxiliary"
	app._render()
	check(app.page == "auxiliary", "Auxiliary instrument fixture is initialized independently of retired contextual keys")
	app._auxiliary_page.inspect_local("AUX-CTRL")
	app._auxiliary_page._source_buttons["PV"].pressed.emit()
	check(app._auxiliary_page._pending_route == "PV", "Auxiliary route preview")
	app._dispatch(2)
	app._dispatch(1)
	check(app.page == "auxiliary" and app._auxiliary_page._local_view and app._auxiliary_page._local_id == "AUX-CTRL" and app._auxiliary_page._pending_route.is_empty(), "Resume auxiliary tab without route preview")
	app._dispatch(1)
	app._electrical_overview.command_requested.emit("inspect_distribution", "")
	app._distribution.navigation_requested.emit("FDR-01")

	check(app.page == "distribution" and app._distribution.feeder_id == "FDR-01", "Feeder selector accessible through pointer commands")
	app._distribution.set_assigning(true)
	check(app._distribution.assigning, "Consumer assignment preview")
	var consumer: String = app._distribution.selected_id
	app._dispatch(2)
	app._dispatch(1)
	check(app.page == "distribution" and app._distribution.feeder_id == "FDR-01" and app._distribution.selected_id == consumer and not app._distribution.assigning, "Resume feeder detail without pending assignment")
	app._dispatch(1)
	app._dispatch(9)
	check(app.page == "home", "Hierarchical BACK in subsystem mode")
	check(app.station_session.state.electrical.readings() == before, "Navigation and selection changes issue no electrical command")
	app._dispatch(7)
	check(app.page == "settings" and app.shell.buttons[7].command == "CONFIG" and app.shell.buttons[7].subsystem_active, "CONFIG global entry and active side-key state")
	var alias := InputEventKey.new()
	alias.keycode = KEY_F1
	alias.pressed = true
	app._input(alias)
	check(app.page == "settings", "Disabled regular alias does not switch subsystem")
	app.preferences.keyboard_compatibility = true
	app._input(alias)
	check(app.page == "home", "MAIN globally accessible with enabled regular alias")
	var config_alias := InputEventKey.new()
	config_alias.keycode = KEY_F8
	config_alias.pressed = true
	app._input(config_alias)
	check(app.page == "settings", "Enabled F8 alias opens CONFIG")
	var network_alias := InputEventKey.new()
	network_alias.keycode = KEY_F9
	network_alias.pressed = true
	app._input(network_alias)
	check(app.page == "network", "Enabled F9 alias opens NETWORK directly")
	var native_back := InputEventKey.new()
	native_back.keycode = KEY_F22
	native_back.pressed = true
	app._input(native_back)
	check(app.page == "communications", "Native F22 returns through NETWORK's fixed parent")
	check(not app.station_session.is_config_paused(), "Global subsystem navigation resumes time")
	app._dispatch(7)
	check(_press_config_button(app, "5×"), "Select 5x in subsystem mode")
	check(_press_config_button(app, "EXIT CONFIG / MAIN"), "Direct exit CONFIG button exists")
	check(app.page == "home" and app.shell.time_status.text == "TIME 5×", "Direct exit CONFIG resumes selected speed")
	var speed_before: int = app.station_session.state.elapsed_seconds()
	app.station_session.advance_realtime(1.0)
	check(app.station_session.state.elapsed_seconds() == speed_before + 5, "5x advances five whole steps per real second")
	app.shell.alert_bar.open_requested.emit("communications.antenna/SAT-01/ICE")
	check(app.page == "satellite" and app._satellite.terminal_id == "SAT-01", "Alert destination overrides saved COMMS overview in subsystem mode")
	app._dispatch(1)
	app._dispatch(2)
	check(app.page == "satellite" and app._satellite.terminal_id == "SAT-01", "Alert destination becomes remembered COMMS workspace")
	app._dispatch(9)
	check(app.page == "communications", "BACK from alert inspection follows fixed parent in subsystem mode")
	app.queue_free()
	await process_frame

# Compare submitted native primitives against the single authored reference.
# This verifies ordered barriers and exact endpoint/colour/width inventory,
# not physical-pixel corner rasterization or font fidelity on target hardware.
func _reclamation_expanded_plan(plan: Array) -> Array:
	var result: Array = []
	for command in plan:
		if command[0] == "multiline":
			var points: PackedVector2Array = command[1]
			for i in range(0, points.size(), 2):
				result.append(["line", points[i], points[i + 1], command[2], command[3]])
		elif command[0] == "caption":
			result.append(["caption", command[1]])
		else:
			result.append(command)
	return result

func _check_reclamation_lamp_plan(plant: ReclamationInstrument) -> void:
	var groups: Array = []
	# Exercise active, inactive and unavailable text using the same native source.
	for i in range(6):
		groups.append(plant._lamp_commands(plant._plant_lamp_rect(i), plant.PLANT_LAMPS[i], i == 0, "alert_warning", i != 5))
	for i in range(4):
		for row in range(3):
			groups.append(plant._lamp_commands(plant._line_lamp_rect(i, row), plant.LINE_LAMPS[row], row == 1 and i == 0, "alert_warning", i != 3))
	var native := plant._lamp_plan(groups, false)
	var grouped := plant._lamp_plan(groups, true)
	var expanded := _reclamation_expanded_plan(grouped)
	var reference := _reclamation_expanded_plan(native)
	check(expanded.size() == reference.size() and native.size() == 72, "Reclamation lens bank preserves 18 complete native lamps")
	for command in reference:
		check(reference.count(command) == expanded.count(command), "Reclamation lens grouping preserves exact face, edge and text inventory")
	# Explicit independent small labels guarantee a real batching opportunity,
	# even on a font for which the authored bank must conservatively fall back.
	var first := plant._lamp_commands(Rect2(0, 0, 140, 30), "A", false, "alert_warning")
	var second := plant._lamp_commands(Rect2(160, 0, 140, 30), "B", false, "alert_warning")
	var separate := plant._lamp_plan([first, second], true)
	check(separate.size() < 8 and _reclamation_expanded_plan(separate).size() == 8, "Disjoint native lens edges batch with unchanged segment count")
	check(plant._lamp_plan([first, first], true) == plant._lamp_plan([first, first], false), "Overlapping lens coverage retains original painter order")

func _check_reclamation_mimic_plan(plant: ReclamationInstrument) -> void:
	var source: Array = []
	for command in plant._mimic_source_commands:
		if command[0] == "annunciators":
			source.append_array(plant._annunciator_commands(false))
		else:
			source.append(command)
	var native := _reclamation_expanded_plan(source)
	var grouped := _reclamation_expanded_plan(plant._mimic_plan)
	check(native.size() == grouped.size(), "Reclamation native grouping preserves primitive and caption count")
	for command in native:
		check(native.count(command) == grouped.count(command), "Reclamation native grouping preserves exact authored primitive")
	var native_frames := _reclamation_expanded_plan(plant._annunciator_commands(false))
	var grouped_frames := _reclamation_expanded_plan(plant._mimic_bevel_plan)
	check(native_frames.size() == grouped_frames.size() and plant._mimic_bevel_plan.size() < native_frames.size(), "Reclamation disjoint bevel batch reduces submitted commands")
	check(grouped_frames.slice(0, 10) == native_frames.slice(0, 10), "Reclamation parent mounting plate order unchanged")
	var native_barriers: Array = []
	var grouped_barriers: Array = []
	# Outside the disjoint child bevel bank, preserve every noncaption
	# primitive's original sequence; that bank has its own coverage proof.
	for command in native:
		if command[0] != "caption" and command not in native_frames:
			native_barriers.append(command)
	for command in grouped:
		if command[0] != "caption" and command not in grouped_frames:
			grouped_barriers.append(command)
	check(native_barriers == grouped_barriers, "Reclamation geometry retains authored noncaption barriers")
	# Grouped lettering is optional on fonts with larger bounds.
	var count: int = plant._mimic_caption_count
	if count > 0:
		for command in plant._mimic_plan.slice(-count):
			var found := false
			for original in plant._mimic_source_commands:
				if original[0] == "caption" and original[1] == command[1] and original[2].has_area() and original[2].encloses(plant._caption_bounds(original[1])):
					found = true
					break
			check(found, "Reclamation moved caption has authored safe area and fitting font bounds")

func _test_reclamation_register_retention(plant: ReclamationInstrument) -> void:
	var initial: Dictionary = plant._readings.duplicate(true)
	var counts: Array[int] = []
	for index in range(plant._register_layers.size()):
		counts.append(0)
		plant._register_layers[index].draw.connect(func(): counts[index] += 1)
	await process_frame
	await process_frame
	check(plant._register_layers.size() == 11 and plant._registers.get_child_count() == 11, "Reclamation keeps bounded ordered native register sections")
	var before := counts.duplicate()
	var previous_profiler := plant.presentation_profiler
	var register_capture := Profiler.new()
	plant.presentation_profiler = func(): return register_capture
	var unrelated := initial.duplicate(true)
	unrelated["test_irrelevant_metadata"] = 1
	plant.refresh(unrelated)
	await process_frame
	await process_frame
	check(counts == before, "Unrelated observation retains all reclamation register sections")
	var retained: Dictionary = register_capture.report().frames.graphics.get("reclamation.native", {}).get("region_work", {})
	check(retained.get("register_sections_changed", -1) == 0 and retained.get("register_sections_retained", 0) == 11, "Reclamation retention counters survive profiler export")
	var changed := unrelated.duplicate(true)
	changed.drone_returns = {"reporting": true, "rows": [{"drone": "RD-01", "category": "MECHANICAL", "units": 5, "phase": "IN TRANSIT", "remaining": 30}]}
	plant.refresh(changed)
	await process_frame
	await process_frame
	for i in range(counts.size()):
		check(counts[i] == before[i] + int(i == 2), "Scrap return observation updates only custody register")
	before = counts.duplicate()
	changed = changed.duplicate(true)
	changed.drone_returns.rows[0].remaining = 29
	plant.refresh(changed)
	await process_frame
	await process_frame
	for i in range(counts.size()):
		check(counts[i] == before[i] + int(i == 2), "Scrap countdown retains gauges and grouped annunciator bank")
	before = counts.duplicate()
	changed = changed.duplicate(true)
	changed.drone_returns = {"reporting": false}
	plant.refresh(changed)
	await process_frame
	await process_frame
	check(counts[2] == before[2] + 1 and plant._register_keys[2][2] == [false, []], "Unavailable scrap observation clears retained displayed custody")
	before = counts.duplicate()
	plant._select_equipment("RCL-01")
	await process_frame
	await process_frame
	for i in range(counts.size()):
		check(counts[i] == before[i] + int(i in [0, 10]), "Selection changes only outline and feedback sections")
	plant._select_equipment("RCL-01")
	plant.presentation_profiler = previous_profiler
	plant.refresh(initial)
	await process_frame
	await process_frame

func _test_logistics_navigation() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	var before: Dictionary = app.station_session.state.export_state()
	_press_native(KEY_F18)
	check(app.page == "technical" and app.shell.content.get_child_count() == 0, "TECHNICAL key opens blank placeholder")
	_press_native(KEY_F22)
	check(app.page == "home", "BACK leaves TECHNICAL placeholder")
	_press_native(KEY_F19)
	check(app.page == "logistics" and app.shell.buttons[4].subsystem_active, "LOGISTICS subsystem entry")
	for destination in ["logistics_reclamation", "logistics_warehouse", "logistics_service"]:
		await process_frame
		var overview = app._logistics_page
		check(overview.facility_buttons.size() == 3, "Three facility navigation targets")
		for button in overview.facility_buttons.values():
			check(app.shell.content.get_global_rect().encloses(button.get_global_rect()), "Logistics target within workspace")
		var target: Button = overview.facility_buttons[destination]
		target.pressed.emit()
		check(app.page == "logistics", "Facility command requires a captured press")
		_tap_button_signals(target)
		check(app.page == destination and app.shell.buttons[4].subsystem_active, "Direct facility navigation")
		# The old overview is still queued for deletion here. Test its stale
		# signal before any process_frame can release it.
		overview.facility_requested.emit("logistics_warehouse")
		check(app.page == destination, "Stale overview cannot navigate")
		if destination == "logistics_reclamation":
			var plant = app._logistics_page
			check(plant is ReclamationInstrument and plant._targets.size() == 7, "Reclamation live process mimic represents all seven assemblies")
			check(plant._readings == app.station_session.state.reclamation_readings() and not plant.is_processing(), "Reclamation uses detached observations and idle animation stops")
			check(plant.mimic_backend() == "native_grouped" and plant._mimic.get_parent() == plant and plant._mimic.get_child_count() == 0, "Reclamation uses native schematic without an offscreen viewport")
			_check_reclamation_mimic_plan(plant)
			_check_reclamation_lamp_plan(plant)
			await _test_reclamation_register_retention(plant)
			await process_frame
			check(plant._chrome.position == Vector2.ZERO and is_equal_approx(plant._chrome.scale.x, ElectricalOverview.header_scale(plant.size.x))
				and plant._offset.y + 38.0 * plant._scale >= 38.0 * plant._chrome.scale.x - 0.01
				and is_equal_approx(plant._offset.y + 440.0 * plant._scale, plant.size.y), "Reclamation header anchored like Electrical and body clears header")
			check(plant._operation_detail({"reporting": true, "admission": {"reason": "MFG. DELAY", "remaining": 84}}) == "MFG. DELAY / 01:24", "Reclamation admission countdown formatting")
			var lamp_reading := {"equipment": {"EXP-01": {"reporting": true, "status": "STANDBY"}}, "transfer": {"reporting": true, "phase": "WAIT RECEIPT"}, "finished": {"reporting": true, "total": 15, "reserved": 5}}
			var lamps: Dictionary = plant._plant_annunciators(lamp_reading)
			check(lamps.flags[2] and lamps.flags[3] and lamps.known[2] and lamps.known[3], "Carrier blockage and fully committed staging light annunciators")
			lamp_reading.transfer.phase = "RECEIPT PAUSED"
			check(plant._plant_annunciators(lamp_reading).flags[2], "Interrupted receiving lights export blocked")
			lamp_reading.transfer.phase = "IN TRANSIT"
			lamp_reading.finished.reserved = 4
			lamps = plant._plant_annunciators(lamp_reading)
			check(not lamps.flags[2] and not lamps.flags[3], "Moving carrier and available staging clear annunciators")
			lamp_reading.equipment["IMP-01"] = {"status": "ACTIVE", "reporting": true, "diagnosed_fault": true, "strategic_feed_available": false}
			lamp_reading.equipment["RCL-01"] = {"status": "RESTORING", "reporting": true, "diagnosed_fault": true}
			lamps = plant._plant_annunciators(lamp_reading)
			check(lamps.flags[0] and lamps.flags[1] and lamps.flags[5] and lamps.known[0] and lamps.known[1] and lamps.known[5], "Maintenance captions do not mask diagnosed plant faults or inhibited feed")
			var line_lamps: Dictionary = plant._line_annunciators({"status": "SHUTDOWN", "enabled": false, "diagnosed_fault": true, "restoring_tooling": true})
			check(line_lamps.flags == [true, true, true] and line_lamps.known == [true, true, true], "Line shutdown fault and restoration lamps can coexist")
			line_lamps = plant._line_annunciators({"status": "UNAVAILABLE", "enabled": false})
			check(line_lamps.flags == [true, false, false] and line_lamps.known == [true, false, false], "Line outage preserves shutdown intent and marks live fault/restoration unknown")
			line_lamps = plant._line_annunciators({"status": "OFF", "enabled": false})
			check(line_lamps.known == [true, false, false], "Isolated line does not assert live fault or restoration clearance")
			for button in plant._targets.values():
				check(app.shell.content.get_global_rect().grow(1.0).encloses(button.get_global_rect()), "Reclamation equipment target stays inside workspace")
			_tap_button_signals(plant._targets["RCL-01"])
			check(plant.selected_id == "RCL-01" and not plant._enable_button.disabled, "Reclamation direct selection exposes validated equipment command")
			check(plant._plant_lamp_rect(5).end.y == plant._line_lamp_rect(3, 2).end.y
				and plant._enable_button.position.y + plant._enable_button.size.y <= plant._plant_lamp_rect(0).position.y
				and plant._enable_button.position.x < plant._line_lamp_rect(0, 0).position.x, "Reclamation annunciators share bottom edge and plant command is above its matrix")
			check(ReclamationInstrument.RETURN_LABEL.position.y > ReclamationInstrument.HOPPER.end.y and not ReclamationInstrument.RETURN_LABEL.intersects(ReclamationInstrument.EQUIPMENT_PANEL), "Reclamation return and equipment registers fit below preparation equipment")
			var overflow_route := ReclamationInstrument._overflow_route()
			check(overflow_route.size() == 3 and overflow_route[0].y == ReclamationInstrument.RETURN_LABEL.position.y
				and overflow_route[0].x > ReclamationInstrument.HOPPER.end.x and overflow_route[0].x < ReclamationInstrument.RECLAIM.position.x
				and overflow_route[0].x == overflow_route[1].x and overflow_route[2] == Vector2(ReclamationInstrument.DEPOT_TERMINAL.position.x, plant._strategic_start().y), "Overflow route runs between assemblies to opposite depot port")
			var prior_readings: Dictionary = plant._readings
			var motion_fixture := {"drone_returns": {"reporting": true, "rows": [], "recent_diverted": 3}}
			plant.refresh(motion_fixture, 1)
			check(plant._flow_routes == [overflow_route], "Confirmed diversion alone activates native overflow particles")
			plant.refresh({"drone_returns": {"reporting": true, "rows": []}}, 1)
			check(plant._flow_routes.is_empty(), "Idle returns do not activate overflow motion")
			plant.refresh(prior_readings, 0)
			check(ReclamationInstrument.DEPOT_TERMINAL.position.x == ReclamationInstrument.RECLAIM.position.x and ReclamationInstrument.RAW_CONTENTS.end.y < ReclamationInstrument.HOPPER.position.y, "Raw register and depot aligned above respective assemblies")
			check(ReclamationInstrument.EQUIPMENT_PANEL.end.x == ReclamationInstrument.RECLAIM.end.x and ReclamationInstrument.EQUIPMENT_PANEL.encloses(ReclamationInstrument.EQUIPMENT_CONTROL), "Equipment control panel aligns with reclaimator right edge")
			check(ReclamationInstrument.drone_return_rows({"reporting": true, "rows": [{"drone": "RD-01", "category": "ELECTRICAL", "units": 5, "phase": "IN TRANSIT", "remaining": 24}, {"drone": "RD-02", "category": "MECHANICAL", "units": 5, "phase": "AWAIT PICKUP", "remaining": 41}]}) == [["RD-01", "05 ELEC", "IN TRANSIT", "00:24"], ["RD-02", "05 MECH", "AWAIT PICKUP", "00:41"]], "Reclamation drone register distinguishes committed pickup and carried cargo")
			check(ReclamationInstrument.drone_return_rows({"reporting": false}).is_empty(), "Reclamation drone register suppresses unavailable rows")
			var full_returns: Array = []
			for i in range(6):
				full_returns.append({"drone": "RD-%02d" % (i + 1), "category": "MECHANICAL" if i == 5 else "ELECTRICAL", "units": 5, "phase": "AWAIT PICKUP" if i == 5 else "IN TRANSIT", "remaining": 24 + i})
			var compact_returns: Array = ReclamationInstrument.compact_drone_return_rows(ReclamationInstrument.drone_return_rows({"reporting": true, "rows": full_returns}))
			check(compact_returns.size() == 6 and compact_returns[0] == "RD-01 05E R 00:24" and compact_returns[5] == "RD-06 05M P 00:29", "Full repair fleet register retains every route identity, quantity, phase and ETA")
			check(plant._hopper_polygon(0).is_empty() and plant._hopper_hatch_at(0).is_empty()
				and not plant._hopper_hatch.is_empty(), "Reclamation empty hopper has no fill, fixed hatch prepared")
			var hatch_before: PackedVector2Array = plant._hopper_hatch.duplicate()
			for units in [1, 25, 50, 100, 150, 200]:
				var level: float = plant._hopper_level(units)
				var polygon: PackedVector2Array = plant._hopper_polygon(units)
				var hatch: PackedVector2Array = plant._hopper_hatch_at(units)
				check(polygon.size() >= 4 and is_equal_approx(polygon[0].y, level)
					and level >= ReclamationInstrument.HATCH_TOP and level < ReclamationInstrument.HATCH_BOTTOM, "Reclamation proportional hopper level")
				var inside := hatch.size() % 2 == 0
				for point in hatch:
					var span: Vector2 = plant._hopper_span(point.y)
					inside = inside and point.y >= level - 0.002 and point.y <= ReclamationInstrument.HATCH_BOTTOM + 0.002
					inside = inside and point.x >= span.x - 0.002 and point.x <= span.y + 0.002
				check(inside and (units < 200 or hatch == hatch_before), "Reclamation hatch remains clipped to vessel and observed level")
			check(plant._hopper_hatch == hatch_before, "Reclamation hatch lattice stays fixed across fill levels")
			for i in range(6):
				var lamp: Rect2 = plant._plant_lamp_rect(i)
				check(ReclamationInstrument.PLANT_PLATE.encloses(lamp)
					and lamp.encloses(plant._lamp_face_rect(lamp)), "Reclamation plant window recessed inside plate")
			for i in range(4):
				for row in range(3):
					var lamp: Rect2 = plant._line_lamp_rect(i, row)
					check(ReclamationInstrument.LINE_PLATE.encloses(lamp)
						and lamp.encloses(plant._lamp_face_rect(lamp)), "Reclamation line window recessed inside plate")
			var axis: float = ReclamationInstrument.HOPPER.get_center().y
			check(ReclamationInstrument.RECLAIM.get_center().y == axis
				and ReclamationInstrument.EXPORT.get_center().y == axis
				and (ReclamationInstrument.BUFFERS[0].get_center().y + ReclamationInstrument.BUFFERS[3].get_center().y) * 0.5 == axis
				and (ReclamationInstrument.LINE_RECTS[0].get_center().y + ReclamationInstrument.LINE_RECTS[3].get_center().y) * 0.5 == axis, "Reclamation device chain shares a common vertical center")
			var intake: PackedVector2Array = plant._intake_route()
			check(intake[0] == Vector2(ReclamationInstrument.HOPPER.end.x, axis)
				and intake[-1] == Vector2(ReclamationInstrument.RECLAIM.position.x, axis), "Reclamation intake trace matches centered devices")
			for index in range(4):
				var prep: PackedVector2Array = plant._reclaim_route(index)
				var output: PackedVector2Array = plant._output_route(index)
				check(prep[0] == Vector2(ReclamationInstrument.RECLAIM.end.x, axis)
					and prep[-1] == Vector2(ReclamationInstrument.BUFFERS[index].position.x, ReclamationInstrument.BUFFERS[index].get_center().y), "Reclamation preparation trace matches shifted equipment")
				check(output[0] == Vector2(ReclamationInstrument.LINE_RECTS[index].end.x, ReclamationInstrument.LINE_RECTS[index].get_center().y)
					and output[-1] == Vector2(ReclamationInstrument.EXPORT.position.x, axis), "Reclamation output trace matches shifted equipment")
				check(plant._line_label_rect(index).end.y <= plant._line_lamp_rect(index, 0).position.y
					and plant._line_label_rect(index).position.y <= ReclamationInstrument.ANNUNCIATOR_RULE_Y
					and plant._line_label_rect(index).end.y >= ReclamationInstrument.ANNUNCIATOR_RULE_Y, "Reclamation equipment label inset in annunciator divider")
			for category in range(4):
				for line in range(4):
					var route: PackedVector2Array = plant._prepared_route(category, line)
					if (category >> 1) == (line >> 1):
						check(not route.is_empty() and route[0].x == ReclamationInstrument.BUFFERS[category].end.x
							and route[-1] == plant._prepared_inlet(line), "Reclamation paired feed route matches inlet")
					else:
						check(route.is_empty(), "Reclamation no incompatible pair route")
				var strategic: PackedVector2Array = plant._strategic_route(category)
				check(strategic[-1] == plant._strategic_inlet(category) and strategic[-1] != plant._prepared_inlet(category), "Reclamation distinct strategic inlet")
				check(strategic.size() == 4 and strategic[0].y == strategic[1].y and strategic[0] == plant._strategic_start()
					and strategic[1].x == strategic[2].x and strategic[2].y > strategic[1].y, "Strategic feed runs straight then down")
			check(ReclamationInstrument.EXPORT_STATUS.end.y < ReclamationInstrument.EXPORT.position.y
				and ReclamationInstrument.WAREHOUSE_LINK.position.y > ReclamationInstrument.EXPORT.end.y
				and app.shell.content.get_global_rect().grow(1.0).encloses(plant._warehouse_button.get_global_rect()), "Export status and navigation fit around export assembly")
			check(plant._export_status_rows({}) == ["NO TELEMETRY", "--", "", ""], "Export register distinguishes unknown readings")
			var observed := {"production_available": true, "equipment": {"EXP-01": {"reporting": true, "status": "ACTIVE", "work": {"category": "MECHANICAL", "units": 5, "remaining": 3}}}, "transfer": {"reporting": true, "phase": "IDLE"}}
			check(plant._export_status_rows(observed) == ["LOADING", "MECHANICAL", "05 COMMITTED", "LOAD 00:03"], "Export register shows actual loading batch")
			observed.transfer = {"reporting": true, "phase": "IN TRANSIT", "category": "ELECTRICAL", "units": 3, "remaining": 6}
			check(plant._export_status_rows(observed) == ["IN TRANSIT", "ELECTRICAL", "03 CARGO", "ARRIVAL 00:06"], "Export register prioritizes actual carrier cargo")
			observed.transfer.phase = "WAIT RECEIPT"
			check(plant._export_status_rows(observed) == ["AWAIT RECEIPT", "ELECTRICAL", "03 CARGO", "AT RECEIVER"], "Export awaiting receipt does not invent arrival timer")
			observed.transfer.phase = "RECEIPT PAUSED"
			check(plant._export_status_rows(observed) == ["RECEIPT PAUSED", "ELECTRICAL", "03 CARGO", "AT RECEIVER"], "Export register shows interrupted receipt")
		app._dispatch(0)
		app._dispatch(4)
		check(app.page == destination, "Remember logistics facility workspace")
		app._dispatch(9)
		check(app.page == "logistics", "Facility BACK returns to overview")
		if is_instance_valid(overview):
			overview.facility_requested.emit("logistics_warehouse")
			check(app.page == "logistics", "Stale overview cannot navigate a replacement overview")
	_tap_button_signals(app._logistics_page.facility_buttons["logistics_reclamation"])
	var source = app._logistics_page
	var warehouse_link: Button = source._warehouse_button
	warehouse_link.pressed.emit()
	check(app.page == "logistics_reclamation", "Warehouse shortcut requires captured press")
	source.facility_requested.emit("logistics_service")
	check(app.page == "logistics_reclamation", "Reclamation cannot navigate unrelated facilities")
	warehouse_link.button_down.emit()
	source.hide()
	source.show()
	warehouse_link.button_up.emit()
	warehouse_link.pressed.emit()
	check(app.page == "logistics_reclamation", "Hidden reclamation cancels held shortcut")
	_tap_button_signals(warehouse_link)
	check(app.page == "logistics_warehouse", "Reclamation warehouse shortcut opens live warehouse")
	var warehouse = app._logistics_page
	var upstream: Button = warehouse.hit_buttons["link:logistics_reclamation"]
	var downstream: Button = warehouse.hit_buttons["link:logistics_service"]
	upstream.pressed.emit()
	check(app.page == "logistics_warehouse", "Warehouse upstream shortcut requires captured press")
	warehouse.set_maintenance_mode(true)
	warehouse.facility_requested.emit("logistics_service")
	check(app.page == "logistics_warehouse", "Maintenance mode blocks warehouse navigation commands")
	warehouse.set_maintenance_mode(false)
	_tap_button_signals(upstream)
	check(app.page == "logistics_reclamation", "Warehouse receiving shortcut opens reclamation")
	warehouse.facility_requested.emit("logistics_service")
	check(app.page == "logistics_reclamation", "Stale warehouse source cannot navigate")
	_tap_button_signals(app._logistics_page._warehouse_button)
	warehouse = app._logistics_page
	downstream = warehouse.hit_buttons["link:logistics_service"]
	_tap_button_signals(downstream)
	check(app.page == "logistics_service", "Warehouse dispatch shortcut opens service center")
	app._dispatch(9)
	check(app.page == "logistics", "Warehouse shortcut preserves fixed BACK parent")
	if is_instance_valid(source):
		source.facility_requested.emit("logistics_warehouse")
		check(app.page == "logistics", "Stale reclamation shortcut cannot navigate")
	var held_overview = app._logistics_page
	var held: Button = held_overview.facility_buttons["logistics_service"]
	held.button_down.emit()
	held_overview.hide()
	held_overview.show()
	held.button_up.emit()
	held.pressed.emit()
	check(app.page == "logistics", "Hidden facility command cancels held press")
	_tap_button_signals(held)
	app._dispatch(4)
	check(app.page == "logistics", "Active logistics shortcut returns to overview")
	app._dispatch(9)
	check(app.page == "home", "Logistics overview BACK returns to MAIN")
	check(app.station_session.state.export_state() == before, "Preliminary logistics navigation does not mutate simulation")
	app.queue_free()
	await process_frame

func _test_reclamation_maintenance() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	var session: Session = app.station_session
	var state: State = session.state
	app._dispatch(4)
	_tap_button_signals(app._logistics_page.facility_buttons["logistics_reclamation"])
	var plant: ReclamationInstrument = app._logistics_page
	await process_frame
	var target := "RCL-01"
	check(state.reclamation.fail_for_scenario(target, true) and state.reclamation.fail_for_scenario(target), "Reclamation maintenance combined fault fixture")
	state.refresh_communications_power()
	app._refresh_overview()
	app._set_maintenance_mode(true)
	check(plant.maintenance_active() and plant._maintenance._zones.size() == 7 and plant._enable_button.disabled, "Reclamation maintenance exposes seven equipment zones and inhibits operation")
	var overlay = plant._maintenance
	var before := state.export_state()
	plant._targets[target].command_pressed.emit()
	plant.facility_requested.emit("logistics_warehouse")
	check(app.page == ReclamationInstrument.SERVICE and plant.selected_id.is_empty() and state.export_state() == before, "Maintenance rejects normal equipment and shortcut operations")
	var rect: Rect2 = plant._equipment_rect(target)
	var center: Vector2 = plant._offset + rect.get_center() * plant._scale
	check(overlay._zone_at(center).get("target") == target, "Reclamation overlay uses actual bottom-anchored schematic transform")
	check(plant.open_maintenance_target(target), "Reclamation shared popup opens selected assembly")
	check(overlay.action_available("INSPECT", target) and not overlay.action_available("REPAIR", target), "Reclamation popup gates repair on physical diagnosis")
	overlay.service_requested.emit("INSPECT", target)
	check(overlay._service_feedback.get("accepted", false), "Reclamation popup dispatches real inspection")
	session.advance(40.0)
	check(overlay.action_available("REPAIR", target) and overlay._details.inspection == "PRIMARY + TOOLING FAULT", "Reclamation popup receives diagnosed combined fault")
	check(overlay._details.faults.size() == 2 and overlay._details.integrated.owner == target and Rect2(Vector2.ZERO, overlay.size).encloses(overlay._popup_rect()), "H1 combined faults have separate rows and integrated footer fits")
	overlay.service_requested.emit("REPAIR", target)
	check(overlay._service_feedback.get("accepted", false), "Reclamation popup dispatches authorized repair")
	session.advance(40.0)
	check(not overlay.action_available("REPAIR", target) and overlay._details.rows[2][1] == "LOCAL TOOLING", "Reclamation popup observes restoration of local coverage")
	app._dispatch(9)
	check(app.page == ReclamationInstrument.SERVICE and plant.maintenance_active() and overlay.selected_target.is_empty(), "Reclamation BACK closes popup first")
	app._set_maintenance_mode(false)
	check(not plant.maintenance_active(), "Reclamation exits maintenance in place")
	_tap_button_signals(plant._targets[target])
	check(plant.selected_id == target and not plant._enable_button.disabled, "Reclamation normal selection restored")
	app.queue_free()
	await process_frame

# Use the actual isolated debug preset, not fabricated popup data. Keep
# selection open across confirmation, dispatch, receipt and restoration.
func _test_reclamation_telemetry_maintenance() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	var session: Session = app.station_session
	session.set_config_paused(true)
	var started := session.start_logistics_debug("reclamation_telemetry")
	check(started, "RCL telemetry maintenance debug preset starts")
	if not started:
		app.queue_free()
		await process_frame
		return
	session.set_config_paused(false)
	var state: State = session.state
	app._dispatch(4)
	_tap_button_signals(app._logistics_page.facility_buttons["logistics_reclamation"])
	var plant: ReclamationInstrument = app._logistics_page
	await process_frame
	var target := "RCL-01"
	app._set_maintenance_mode(true)
	var overlay = plant._maintenance
	var reading := state.equipment_service_reading(target)
	check(not reading.has("local_coverage") and not reading.local_inspection.reporting, "Telemetry outage omits unavailable coverage rather than revealing physical tooling")
	var before := state.export_state()
	check(plant.open_maintenance_target(target), "RCL telemetry outage popup opens")
	var details: Dictionary = overlay._details
	check(details.get("id") == target and details.get("rows", []).size() == 3 and details.get("rows", [])[2][1] == "UNCONFIRMED" and details.get("inspection_rows", [])[2][1] == "—", "Popup represents unknown coverage and due time without inferred external dependency")
	check(not overlay.action_available("REPAIR", target) and state.export_state() == before, "Selecting unavailable telemetry is read-only and cannot authorize repair")
	check(details.get("integrated", {}).get("owner") == target and details.integrated.diagnostics[0] == "UNCONFIRMED" and details.integrated.repair[0] == "UNCONFIRMED" and details.faults[0].role == "fault" and details.faults[0].status == "REQUIRES INSPECTION", "H1 unknown local tooling retains installed footer and red telemetry symptom")
	var original_rect: Rect2 = overlay._popup_rect()
	var original_inspect: Rect2 = overlay._service_button_rect(0)
	var original_repair: Rect2 = overlay._service_button_rect(1)
	session.advance(5.0)
	check(overlay.selected_target == target and overlay._details.get("id") == target and not overlay.action_available("REPAIR", target), "Open telemetry popup survives automatic assignment without premature repair")
	check(overlay._popup_rect() == original_rect and overlay._service_button_rect(0) == original_inspect and overlay._service_button_rect(1) == original_repair, "H1 investigation leaves geometry and controls stationary")
	var confirmed_snapshot := state.export_state()
	app._open_alerts_from_bar("station/RCL_TELEMETRY")
	await process_frame
	check(app.page == ReclamationInstrument.SERVICE and app._maintenance_mode and app._logistics_page._maintenance.selected_target == target and state.export_state() == confirmed_snapshot, "H1 RCL alert routes to maintenance without operation")
	plant = app._logistics_page
	overlay = plant._maintenance
	session.advance(40.0)
	check(overlay.selected_target == target and overlay._details.get("inspection") == "TELEMETRY FAULT" and overlay.action_available("REPAIR", target), "Open telemetry popup receives real diagnosis and authorizes repair")
	check(overlay._details.faults[0].name == "TELEMETRY MODULE" and overlay._details.faults[0].cost == "NONE", "H1 telemetry diagnosis reports actual material-free procedure")
	if overlay.action_available("REPAIR", target):
		overlay.service_requested.emit("REPAIR", target)
		check(overlay._service_feedback.get("accepted", false), "Telemetry popup dispatches authorized repair")
		session.advance(40.0)
		details = overlay._details
		check(details.get("id") == target and details.get("rows", []).size() == 3 and details.get("rows", [])[2][1] == "LOCAL TOOLING" and not overlay.action_available("REPAIR", target), "Open popup observes restored reporting and local coverage")
	app.queue_free()
	await process_frame

func _test_logistics_layout() -> void:
	var bounds := Rect2(Vector2.ZERO, LogisticsPage.CANVAS)
	var header := Rect2(0, 0, LogisticsPage.CANVAS.x, LogisticsPage.OVERVIEW_HEADER_HEIGHT)
	var body := Rect2(0, LogisticsPage.OVERVIEW_HEADER_HEIGHT, LogisticsPage.CANVAS.x, LogisticsPage.CANVAS.y - LogisticsPage.OVERVIEW_HEADER_HEIGHT)
	check(LogisticsPage.OVERVIEW_HEADER_HEIGHT == ElectricalOverview.HEADER_SIZE.y and LogisticsPage.OVERVIEW_HEADER_HEIGHT == ServiceCenterPage.HEADER_HEIGHT, "Logistics overview uses common instrument header height")
	for rect in LogisticsPage.SUMMARY_RECTS:
		check(header.encloses(rect), "Supervision readout fits independent header")
	check(body.encloses(LogisticsPage.DEPOT_RECT) and body.encloses(LogisticsPage.ACTIVITY_RECT) and bounds.encloses(body), "Station activity and depot fit below anchored header")
	for facility in LogisticsPage.FACILITY_RECTS:
		check(not facility.intersects(LogisticsPage.ACTIVITY_RECT), "Station activity does not overlap facility target")
	for column in LogisticsPage.ACTIVITY_COLUMNS:
		check(LogisticsPage.ACTIVITY_RECT.encloses(column), "Activity column fits station register")
	check(is_equal_approx(LogisticsPage.CANVAS.y - LogisticsPage.ACTIVITY_RECT.end.y, 6.0), "Activity register uses reclaimed footer space with bottom margin")
	check(LogisticsPage.FACILITY_RECTS[0].position.x == ServiceCenterPage.BAY_RECTS[0].position.x and LogisticsPage.FACILITY_RECTS[2].end.x == ServiceCenterPage.BAY_RECTS[1].end.x, "Facility panels share service-center outer margins")
	check(LogisticsPage.ACTIVITY_RECT.position.x == LogisticsPage.FACILITY_RECTS[0].position.x and LogisticsPage.ACTIVITY_RECT.end.x == LogisticsPage.FACILITY_RECTS[2].end.x, "Activity register aligns with outer facility panels")
	for index in range(LogisticsPage.FACILITY_RECTS.size()):
		var facility: Rect2 = LogisticsPage.FACILITY_RECTS[index]
		var texture: Texture2D = LogisticsPage.ART[index]
		var art := LogisticsPage.facility_art_rect(facility, texture.get_size())
		check(texture.get_width() > 0 and texture.get_height() > 0 and is_equal_approx(art.size.aspect(), texture.get_size().aspect()), "Facility texture is imported and aspect fitted")
		var available := Rect2(facility.position + Vector2(10, LogisticsPage.FACILITY_HEADER_HEIGHT + 5), facility.size - Vector2(20, LogisticsPage.FACILITY_HEADER_HEIGHT + 33))
		check(available.grow(0.01).encloses(art) and art.end.y <= facility.end.y - 24.0 and art.size.x > 0.0 and art.size.y > 0.0, "Imported artwork clears footer and fits available rectangle")
		for source_size in [Vector2(320, 624), Vector2(1024, 160), Vector2(256, 256)]:
			var alternative := LogisticsPage.facility_art_rect(facility, source_size)
			check(available.grow(0.01).encloses(alternative) and is_equal_approx(alternative.size.aspect(), source_size.aspect()), "Alternative SVG aspect ratio remains drop-in compatible")
		check(body.encloses(facility), "Facility target clears anchored header")
	# Ordinary supply flows only through reclamation, warehouse and service.
	var routes := LogisticsPage.ROUTE_POINTS
	var facilities := LogisticsPage.FACILITY_RECTS
	var depot := LogisticsPage.DEPOT_RECT
	check(routes.size() == 13 and LogisticsPage.ROUTE_KINDS == [3, 0, 0, 2, 2, 2, 0, 2, 2, 2, 2, 3, 3], "Overview has thirteen directed routes and distinct carrier kinds")
	check(depot.get_center().x == LogisticsPage.CANVAS.x * 0.5 and routes[LogisticsPage.STRATEGIC_FEED_ROUTE][0].x == depot.position.x and routes[LogisticsPage.STRATEGIC_FEED_ROUTE][-1].y == facilities[0].position.y, "Centered depot feeds reclamation from left port")
	check(routes[LogisticsPage.SCRAP_DIVERSION_ROUTE][-1].x == depot.position.x and routes[LogisticsPage.USABLE_DIVERSION_ROUTE][-1].x == depot.end.x, "Separate scrap and usable stock diversion enter depot ports")
	check(routes[LogisticsPage.DEPOT_OUT_ROUTE][0].y == facilities[2].position.y and routes[LogisticsPage.DEPOT_OUT_ROUTE][-1].x == depot.end.x, "Emergency depot route bypasses warehouse")
	for pair in [[LogisticsPage.RACK_OUT_ROUTE, LogisticsPage.RACK_RETURN_ROUTE], [LogisticsPage.DEPOT_OUT_ROUTE, LogisticsPage.DEPOT_RETURN_ROUTE]]:
		var forward: Array = routes[pair[0]].duplicate()
		forward.reverse()
		check(forward == routes[pair[1]] and pair[1] in LogisticsPage.SHARED_REVERSE_ROUTES, "Emergency guideway has reciprocal paths but one visible track")
	check(routes[LogisticsPage.MAT_RETURN_ROUTE][0].x == facilities[2].position.x and routes[LogisticsPage.MAT_RETURN_ROUTE][-1].x == facilities[1].end.x and routes[LogisticsPage.MAT_RETURN_ROUTE][0].y != routes[LogisticsPage.MAT_SUPPLY_ROUTE][0].y, "Ordinary mixed returns have separate physical carrier lane")
	check(routes[LogisticsPage.SCRAP_ROUTE][0].y == LogisticsPage.ACTIVITY_RECT.position.y and routes[LogisticsPage.SCRAP_ROUTE][-1].y == facilities[0].end.y, "Scrap originates at lower station boundary, not Service Center")
	check(routes[1][0].x == facilities[0].end.x and routes[1][1].x == facilities[1].position.x and routes[2][0].x == facilities[1].end.x and routes[2][1].x == facilities[2].position.x, "Interfacility rails retain facility attachment")
	check(routes[3][1].y == facilities[0].end.y and routes[LogisticsPage.SERVICE_OUT_ROUTE][0].y == facilities[2].end.y and routes[LogisticsPage.SERVICE_RETURN_ROUTE][1].y == facilities[2].end.y, "Returns and service guideways retain facility attachment")
	check(routes[LogisticsPage.SERVICE_OUT_ROUTE][-1].y == LogisticsPage.ACTIVITY_RECT.position.y and routes[LogisticsPage.SERVICE_RETURN_ROUTE][0].y == LogisticsPage.ACTIVITY_RECT.position.y, "Extended service guideways meet relocated station boundary")
	for route in routes:
		for point in [route[0], route[-1]]:
			check(not (point.x > facilities[1].position.x and point.x < facilities[1].end.x and point.y in [facilities[1].position.y, facilities[1].end.y]), "No direct depot or station-facing warehouse route")
	# Straight and bent full-length tracks share a centerline with activity glyphs.
	for points in [PackedVector2Array([Vector2(0, 0), Vector2(50, 0)]), PackedVector2Array([Vector2(0, 0), Vector2(50, 0), Vector2(50, 40)]), PackedVector2Array([Vector2(0, 50), Vector2(0, 0)])]:
		var left := LogisticsPage.offset_rail(points, -2.0)
		var right := LogisticsPage.offset_rail(points, 2.0)
		for i in range(points.size()):
			check(((left[i] + right[i]) * 0.5).is_equal_approx(points[i]), "Cargo rail is symmetric about centerline")
		var path := LogisticsPage.TransportPath.new(points)
		var glyph := Node2D.new()
		path.place(glyph, 0.0)
		check(glyph.position.is_equal_approx(points[0]), "Transfer path begins at source")
		path.place(glyph, path.length)
		check(glyph.position.is_equal_approx(points[points.size() - 1]), "Transfer path ends at destination")
		glyph.free()
	var straight := PackedVector2Array([Vector2.ZERO, Vector2(60, 0)])
	var ties := LogisticsPage.route_marks(straight, 3.0, 13.0, 0.0)
	var hatches := LogisticsPage.route_marks(straight, 3.5, 11.0, 3.0)
	check(ties.size() >= 2 and ties.size() % 2 == 0 and hatches.size() >= 2 and hatches.size() % 2 == 0, "Both route styles have paired markings")
	if ties.size() >= 2 and hatches.size() >= 2:
		check(is_equal_approx(ties[0].x, ties[1].x) and not is_equal_approx(hatches[0].x, hatches[1].x), "Rail ties perpendicular and guideway hatches diagonal")
	var shell := Shell.new()
	root.add_child(shell)
	for viewport_size in [Vector2(1024, 600), Vector2(1366.0 * 600.0 / 768.0, 600), Vector2(2560.0 * 600.0 / 1440.0, 600)]:
		shell.size = viewport_size
		for palette in Palettes.IDS:
			shell.apply_palette(palette)
			var overview := LogisticsPage.new(palette)
			overview.size_flags_vertical = Control.SIZE_EXPAND_FILL
			shell.content.add_child(overview)
			await process_frame
			await process_frame
			var workspace: Rect2 = shell.content.get_global_rect()
			for button in overview.facility_buttons.values():
				check(workspace.encloses(button.get_global_rect()) and button.size.x > 100.0 and button.size.y > 60.0, "Logistics facility target fits: " + palette)
			var factor := LogisticsPage.overview_chrome_scale(overview.size.x)
			check(is_equal_approx(factor, ElectricalOverview.header_scale(overview.size.x)), "Overview header width scaling matches ELECTRICAL")
			var upper := LogisticsPage.OVERVIEW_HEADER_HEIGHT * factor
			var lower := overview.size.y
			check(overview._offset.y + LogisticsPage.OVERVIEW_HEADER_HEIGHT * overview._scale >= upper - 0.01 and overview._offset.y + LogisticsPage.CANVAS.y * overview._scale <= lower + 0.01, "Fitted overview body respects header and workspace bottom")
			for index in range(LogisticsPage.ORDER.size()):
				var rect: Rect2 = LogisticsPage.FACILITY_RECTS[index]
				var button: Button = overview.facility_buttons[LogisticsPage.ORDER[index]]
				check(button.position.is_equal_approx(overview._offset + rect.position * overview._scale) and button.size.is_equal_approx(rect.size * overview._scale), "Facility hit regions follow body transform")
			check(overview._live_register.position.is_equal_approx(overview._offset) and overview._live_register.scale.is_equal_approx(Vector2.ONE * overview._scale), "Service register shares body transform")
			check(overview.find_children("*", "Button", true, false).size() == 3, "Only three facility navigation controls")
			check(overview._paths.size() == LogisticsPage.ROUTE_POINTS.size() and overview._activity_layer == null and overview._glyphs.is_empty() and overview._endpoint_glows.is_empty() and overview._route_highlights.is_empty(), "Static overview allocates no preview effects")
			check(not overview.is_processing(), "No recurring work for static logistics schematic")
			shell.content.remove_child(overview)
			overview.queue_free()
	shell.queue_free()
	await process_frame

func _test_secondary_presentation_retention() -> void:
	var sky := SatelliteAlignmentPage.SkyPlot.new()
	sky.size = Vector2(320, 320)
	root.add_child(sky)
	sky.show_terrain = true
	await process_frame
	await process_frame
	var sky_counts := {"grid": 0, "markers": 0}
	sky._grid_layer.draw.connect(func(): sky_counts.grid += 1)
	sky.draw.connect(func(): sky_counts.markers += 1)
	var grid_key: Array = sky._grid_key
	var contacts: Array[Dictionary] = []
	sky.refresh({"azimuth_deg": 30.0, "elevation_deg": 40.0}, contacts)
	await process_frame
	await process_frame
	check(sky_counts == {"grid": 0, "markers": 1} and is_same(grid_key, sky._grid_key), "Sky observation retains independent reference grid")
	sky.show_terrain = false
	await process_frame
	await process_frame
	check(sky_counts.grid == 1 and grid_key != sky._grid_key, "Terrain policy updates retained sky grid")
	sky.size = Vector2(340, 320)
	await process_frame
	await process_frame
	check(sky._grid_key[0] == sky.size and sky._grid_layer.show_behind_parent, "Sky reference layer matches actual layout and painter order")
	sky.free()
	var path := HFAlignmentPage.LinkPath.new()
	path.size = Vector2(900, 52)
	root.add_child(path)
	var meters := HFAlignmentPage.ReceiverMeters.new()
	meters.size = Vector2(320, 100)
	root.add_child(meters)
	var reading := {"rack": "NET-01", "rack_ready": true, "rack_free": true, "hf_ready": true, "active": false, "relay_id": "RLY-01", "state": "IDLE", "measurement": {"carrier": false, "noise_dbm": -95.0}}
	path.refresh(reading)
	meters.refresh(reading.measurement)
	await process_frame
	await process_frame
	var counts := {"path": 0, "meters": 0}
	path.draw.connect(func(): counts.path += 1)
	meters.draw.connect(func(): counts.meters += 1)
	var path_key: Array = path._visual_key
	var unrelated: Dictionary = reading.duplicate(true)
	unrelated["sent_bytes"] = 48
	path.refresh(unrelated)
	path.set_rack_access(true, 1)
	meters.refresh(unrelated.measurement)
	await process_frame
	await process_frame
	check(counts == {"path": 0, "meters": 0} and is_same(path_key, path._visual_key), "HF unchanged visible readings retain path and meters")
	unrelated.measurement.carrier = true
	unrelated.measurement.signal_dbm = -80.0
	unrelated.measurement.snr_db = 15.0
	path.refresh(unrelated)
	meters.refresh(unrelated.measurement)
	await process_frame
	await process_frame
	check(counts == {"path": 1, "meters": 1}, "HF carrier change updates path and observed meters")
	path.free()
	meters.free()
	await process_frame

func _test_logistics_retention() -> void:
	var view := LogisticsPage.new("amber")
	view.size = Vector2(960, 440)
	root.add_child(view)
	await process_frame
	await process_frame
	var resources = view.logistics_resources
	var old_path = view._paths[0]
	var old_style := view.facility_buttons["logistics_warehouse"].get_theme_stylebox("hover") as StyleBoxFlat
	var old_id: int = view.facility_buttons["logistics_warehouse"].get_instance_id()
	check(resources.logistics_geometry.is_read_only() and view._tracks.is_read_only(), "Logistics retained geometry containers are read-only")
	check(view._header_layer.get_index() < view._body_layer.get_index() and view._body_layer.get_index() < view.facility_buttons["logistics_warehouse"].get_index() and view.facility_buttons["logistics_warehouse"].get_index() < view._live_register.get_index(), "Logistics preserves chrome/body/control/register painter order")
	for index in range(view._paths.size()):
		var path = view._paths[index]
		var track: Dictionary = view._tracks[index]
		var guideway: bool = LogisticsPage.ROUTE_KINDS[index] != 0
		var half_width := LogisticsPage.GUIDEWAY_HALF_WIDTH if guideway else LogisticsPage.RAIL_HALF_WIDTH
		check(track.is_read_only() and track.left == LogisticsPage.offset_rail(path.points, -half_width) and track.right == LogisticsPage.offset_rail(path.points, half_width), "Retained rail geometry matches original route " + str(index))
		check(track.marks == LogisticsPage.route_marks(path.points, half_width - 0.5 if guideway else half_width, 11.0 if guideway else 13.0, 3.0 if guideway else 0.0), "Retained marks match original route " + str(index))
		check(track.dashes == LogisticsPage.route_dashes(path.points, 6.0, 4.0) and track.ports.size() == 4, "Prepared route dashes and terminal ports match centerline")
		var edited: PackedVector2Array = track.left.duplicate()
		edited.append(Vector2(9999, 9999))
		check(edited.size() == track.left.size() + 1, "Packed geometry edits preserve shared rail source")
	for index in range(LogisticsPage.ART.size()):
		check(view._art_rects[index] == LogisticsPage.facility_art_rect(LogisticsPage.FACILITY_RECTS[index], LogisticsPage.ART[index].get_size()), "Retained art fit matches authored geometry")
	var counts := {"header": 0, "body": 0}
	view._header_layer.draw.connect(func(): counts.header += 1)
	view._body_layer.draw.connect(func(): counts.body += 1)
	var old_offset: Vector2 = view._offset
	view._layout()
	await process_frame
	await process_frame
	check(counts == {"header": 0, "body": 0}, "Equivalent Logistics layout retains every structural layer")
	view.size = Vector2(960, 380)
	check(view._offset != old_offset and view._body_layer.position == view._offset and view._body_layer.scale == Vector2.ONE * view._scale and view._live_register.position == view._offset, "Actual height change synchronizes body and overlay transforms")
	await process_frame
	await process_frame
	check(counts == {"header": 0, "body": 0}, "Height-only layout retains logical schematic and chrome")
	view.size = Vector2(1100, 380)
	await process_frame
	await process_frame
	check(counts == {"header": 1, "body": 0}, "Wider chrome redraws only header")
	for key in counts:
		counts[key] = 0
	view.set_preview_activity(true)
	await process_frame
	await process_frame
	check(counts == {"header": 1, "body": 0}, "Preview changes only header, not static infrastructure")
	view.set_preview_activity(false)
	await process_frame
	await process_frame
	for key in counts:
		counts[key] = 0
	var state := State.new()
	var observation := state.logistics_traffic_readings()
	view.refresh_traffic(observation)
	await process_frame
	await process_frame
	check(counts == {"header": 1, "body": 0}, "First live publication updates only the overview header")
	for key in counts:
		counts[key] = 0
	observation["next_return"] = 17
	view.refresh_traffic(observation)
	await process_frame
	await process_frame
	check(counts == {"header": 0, "body": 0}, "Unrelated countdown publication retains static body and header")
	observation.power.unserved_kw += 1.0
	view.refresh_traffic(observation)
	await process_frame
	await process_frame
	check(counts == {"header": 1, "body": 0} and view._header_readings()[3], "Power warning updates only header")
	view.refresh_traffic(state.logistics_traffic_readings())
	view.hide()
	view.size = Vector2.ZERO
	view.size = Vector2(960, 440)
	view.show()
	await process_frame
	await process_frame
	check(view._body_layer.position == view._offset and view._body_layer.scale == Vector2.ONE * view._scale, "Hidden/zero layout recovers coherent Logistics body")
	view.free()
	var next := LogisticsPage.new("amber")
	next.logistics_resources = resources
	next.size = Vector2(960, 440)
	root.add_child(next)
	await process_frame
	check(next._paths[0] == old_path and is_same(next._tracks, resources.logistics_geometry.tracks) and next.facility_buttons["logistics_warehouse"].get_instance_id() != old_id and next.facility_buttons["logistics_warehouse"].get_theme_stylebox("hover") == old_style, "Logistics reentry reuses immutable geometry and styles but not controls")
	check(next._activity_layer == null and next._live_layer == null, "Reentry never retains prior effect nodes")
	var alternate := LogisticsPage.new("spacecraft_blue")
	alternate.logistics_resources = resources
	alternate.size = Vector2(960, 440)
	root.add_child(alternate)
	await process_frame
	var alternate_style := alternate.facility_buttons["logistics_warehouse"].get_theme_stylebox("hover") as StyleBoxFlat
	check(alternate._paths[0] == old_path and alternate_style != old_style and alternate_style.border_color == Palettes.color("spacecraft_blue", "accent"), "Palette change retains geometry but uses correct immutable style")
	next.free()
	alternate.free()
	await process_frame

func _test_logistics_preview() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	var before: Dictionary = app.station_session.state.export_state()
	app._dispatch(7)
	app._open_debug_view()
	check(not app._logistics_activity_preview and not _press_config_button(app, "PREVIEW ON"), "Retired preview has no interactive launcher")
	app._configuration_setting("logistics_activity_preview", true)
	check(app._logistics_activity_preview, "Preview enabled in controller only")
	app._dispatch(4)
	var overview = app._logistics_page
	check(overview.preview_activity and overview.is_processing() and overview._activity_layer.visible, "All logistics paths animate only in preview")
	check(overview._glyphs.size() == LogisticsPage.ROUTE_POINTS.size() and overview._endpoint_glows.size() == overview._glyphs.size() and overview._route_highlights.size() == overview._glyphs.size(), "Preview pool is bounded to one of each effect per route")
	var glyph = overview._glyphs[0]
	var glow = overview._endpoint_glows[0]
	var highlight = overview._route_highlights[0]
	var path = overview._paths[0]
	for index in range(overview._paths.size()):
		var route = overview._paths[index]
		var edges = overview._route_highlights[index]
		var half_width: float = LogisticsPage.RAIL_HALF_WIDTH if LogisticsPage.ROUTE_KINDS[index] == 0 else LogisticsPage.GUIDEWAY_HALF_WIDTH
		var edge_offset: float = half_width + LogisticsPage.HIGHLIGHT_OFFSET
		check(edges.left == LogisticsPage.offset_rail(route.points, -edge_offset) and edges.right == LogisticsPage.offset_rail(route.points, edge_offset), "Activity highlight follows full outer route edges")
	var short_path = overview._paths[LogisticsPage.STOCK_ROUTE]
	var short_distance: float = short_path.length - 2.0 * LogisticsPage.GLYPH_MARGIN
	var long_distance: float = path.length - 2.0 * LogisticsPage.GLYPH_MARGIN
	check(path.preview_travel_seconds > short_path.preview_travel_seconds and long_distance / path.preview_travel_seconds > short_distance / short_path.preview_travel_seconds, "Longer routes take longer but move faster")
	overview._preview_seconds = LogisticsPage.PREVIEW_DISPATCH_SECONDS * 0.5
	overview._place_preview_glyphs()
	check(glyph.visible and glyph.modulate.a > 0.0 and glyph.modulate.a < 1.0 and glow.visible and glow.position.is_equal_approx(path.points[0]), "Dispatch fades in carrier at source glow")
	check(highlight.visible and is_equal_approx(highlight.modulate.a, LogisticsPage.HIGHLIGHT_OPACITY * 0.5), "Dispatch ramps route highlight")
	check(not overview._glyphs[1].visible and not overview._route_highlights[1].visible, "Routes start staggered")
	overview._preview_seconds = LogisticsPage.PREVIEW_DISPATCH_SECONDS + path.preview_travel_seconds * 0.25
	overview._place_preview_glyphs()
	var position_before: Vector2 = glyph.position
	overview._process(path.preview_travel_seconds * 0.25)
	check(glyph.visible and not glow.visible and not glyph.position.is_equal_approx(position_before) and overview._glyphs[0] == glyph, "Travel moves retained glyph without endpoint glow")
	check(highlight.visible and is_equal_approx(highlight.modulate.a, LogisticsPage.HIGHLIGHT_OPACITY), "Transit holds route highlight steady")
	var acceptance_start: float = LogisticsPage.PREVIEW_DISPATCH_SECONDS + path.preview_travel_seconds
	overview._preview_seconds = acceptance_start + LogisticsPage.PREVIEW_ACCEPT_SECONDS * 0.25
	overview._place_preview_glyphs()
	check(glyph.visible and glyph.modulate.a < 1.0 and glow.visible and glow.position.is_equal_approx(path.points[path.points.size() - 1]), "Delivery fades carrier into destination glow")
	check(highlight.visible and is_equal_approx(highlight.modulate.a, LogisticsPage.HIGHLIGHT_OPACITY * 0.75), "Acceptance fades route highlight")
	var idle_start: float = acceptance_start + LogisticsPage.PREVIEW_ACCEPT_SECONDS
	overview._preview_seconds = idle_start + LogisticsPage.preview_idle_seconds(0) * 0.5
	overview._place_preview_glyphs()
	check(not glyph.visible and not glow.visible and not highlight.visible, "Completed transfer leaves an unlit idle interval")
	overview._preview_seconds = idle_start + LogisticsPage.preview_idle_seconds(0) + LogisticsPage.PREVIEW_DISPATCH_SECONDS * 0.5
	overview._place_preview_glyphs()
	check(glyph.visible and glow.visible and glow.position.is_equal_approx(path.points[0]) and overview._endpoint_glows[0] == glow and overview._route_highlights[0] == highlight and highlight.visible, "Next dispatch reuses carrier, endpoint glow and route highlight")
	overview.hide()
	check(not overview.is_processing() and not overview._activity_layer.visible, "Hidden logistics preview suspends effects")
	overview.show()
	check(overview.is_processing(), "Visible preview resumes")
	overview.set_preview_activity(false)
	check(not overview.is_processing() and not overview._activity_layer.visible, "In-place preview disable stops effects")
	overview.set_preview_activity(true)
	check(overview.is_processing() and overview._glyphs[0] == glyph and overview._endpoint_glows[0] == glow and overview._route_highlights[0] == highlight, "In-place preview enable reuses bounded pool")
	_tap_button_signals(overview.facility_buttons["logistics_warehouse"])
	check(not app._logistics_page.is_processing() and not app._logistics_page.preview_activity, "Facility detail does not animate overview effects")
	app._dispatch(9)
	check(app._logistics_page.is_processing(), "Return to preview overview")
	app._dispatch(7)
	app._open_debug_view()
	check(not _press_config_button(app, "PREVIEW OFF"), "Retired preview has no interactive toggle")
	app._configuration_setting("logistics_activity_preview", false)
	app._dispatch(4)
	check(not app._logistics_page.is_processing() and app._logistics_page._activity_layer == null, "Disabled preview has no recurring work or allocated effect layer")
	check(app.station_session.state.export_state() == before, "Preview and navigation do not mutate station state")
	app.queue_free()
	await process_frame

func _test_logistics_header_observation() -> void:
	var state := State.new()
	var power: Dictionary = state.logistics_traffic_readings().power
	var expected := Vector3.ZERO
	var ids := {}
	for allocation in [state.logistics_allocation(), state.warehouse_allocation(), state.reclamation_allocation()]:
		for id in allocation:
			check(not ids.has(id), "Logistics header counts installed consumer once")
			ids[id] = true
			var entry := state.electrical.consumer_reading(id)
			expected += Vector3(entry.delivered_kw, entry.requested_kw, maxf(0.0, entry.requested_kw - entry.delivered_kw))
	check(Vector3(power.delivered_kw, power.requested_kw, power.unserved_kw).is_equal_approx(expected), "Logistics power equals current solved consumer totals")
	state.electrical.assign_consumer(Logistics.REPAIR_BAY, "FDR-02")
	state.electrical.set_connected("FDR-02", false)
	state.refresh_communications_power()
	var shed := state.logistics_traffic_readings()
	check(not shed.bays[Logistics.REPAIR_BAY].available and shed.power.unserved_kw > 0.0 and shed.power.requested_kw > shed.power.delivered_kw, "Logistics power reports shed demand independently of bay telemetry")
	var fixture := {"stock_transfer": {"reporting": true, "phase": "IN TRANSIT"},
		"supply_transfer": {"reporting": true, "phase": "RECEIVING"},
		"return_transfer": {"reporting": true, "phase": "WAIT RECEIPT"},
		"bays": {Logistics.REPAIR_BAY: {"available": true}},
		"travel": [{"route": "OUT"}], "flows": {"FEED": true, "SCRAP_DIVERSION": true}}
	check(LogisticsPage.active_transfer_caption(fixture) == "03", "Header counts physical travel and receiving but not waiting or abstract flows")
	fixture.return_transfer = {"reporting": false}
	check(LogisticsPage.active_transfer_caption(fixture) == "03 / PARTIAL", "Header identifies partial transfer visibility")
	check(LogisticsPage.active_transfer_caption({}) == "—", "Header distinguishes unavailable data from zero transfers")
	var view := LogisticsPage.new()
	view.refresh_traffic(shed)
	check(view._header_readings()[3], "Header indicates actual aggregate unmet demand")
	view.preview_activity = true
	check(view._header_readings() == ["—", "—", "—", false], "Demo suppresses all live header telemetry")
	view.free()

func _test_logistics_live_traffic() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	var session: Session = app.station_session
	var state: State = session.state
	# Isolate explicit retrieval traffic from the separately tested routine rota.
	state.logistics = Logistics.new()
	state.refresh_communications_power()
	app._dispatch(4)
	var overview: LogisticsPage = app._logistics_page
	check(overview._live_register.values.slice(0, 3) == ["00 / 00", "00 / 00", "—"] and overview._live_layer == null and not overview.is_processing(), "Live overview idle readings without allocated traffic or recurring work")
	check(overview._live_register.values[3] == "06 / 06", "Overview reports docked fleet independently of away counts")
	var initial_register := state.logistics_traffic_readings()
	var initial_recovery: Dictionary = initial_register.recovery
	var initial_distribution: Dictionary = initial_register.distribution
	check(overview._live_register.recovery[0] == LogisticsPage._capacity_caption(initial_recovery, "raw", "raw_capacity") and overview._live_register.distribution[3] == ("%02d U" % int(initial_distribution.demand) if initial_distribution.has("demand") else "—"), "Overview uses focused recovery and distribution observations")
	check(state.logistics.strand_drone_for_scenario("ID-01") and state.logistics.strand_drone_for_scenario("ID-02"), "Live overview two retrieval targets")
	state.refresh_communications_power()
	check(session.logistics_command("retrieve", "ID-01").accepted, "Live overview first retrieval dispatched")
	check(overview._live_layer != null and overview._live_glyphs.size() == Logistics.SLOT_COUNT and overview._live_highlights.size() == LogisticsPage.LIVE_DRONE_ROUTES.size(), "Live overview bounded pool allocated on demand")
	var first = overview._live_glyphs[0]
	check(first.is_visible_in_tree() and not first.recovery and overview._live_highlights[0].visible and not overview._live_highlights[1].visible, "Live outbound single drone and outgoing guideway")
	check(overview._live_register.values.slice(0, 3) == ["02 / 01", "01 / 01", "01:10"] and not overview.is_processing(), "Live register uses observed away and timed return counts")
	var start_position: Vector2 = first.position
	var transitions := [0, 0]
	first.visibility_changed.connect(func() -> void: transitions[0] += 1)
	overview._live_highlights[0].visibility_changed.connect(func() -> void: transitions[1] += 1)
	check(session.set_time_rate(1), "Live overview accepts normal time rate")
	session.advance_realtime(5.0)
	check(overview._live_register.values[2] == "01:05" and first.position.y > start_position.y, "Live travel follows normal real-time advancement")
	check(session.set_time_rate(5), "Live overview accepts accelerated time rate")
	session.advance_realtime(2.0)
	check(overview._live_register.values[2] == "00:55" and first.position.y > start_position.y and overview._live_glyphs[0] == first, "Live travel follows fivefold real-time advancement and retains glyph identity")
	var expected_midpoint: Vector2 = overview._paths[LogisticsPage.SERVICE_OUT_ROUTE].points[0].lerp(overview._paths[LogisticsPage.SERVICE_OUT_ROUTE].points[1], 0.5)
	check(first.position.is_equal_approx(expected_midpoint), "Live travel reaches exact simulated midpoint at either rate")
	check(transitions == [0, 0], "Continuous travel causes no redundant glyph or route visibility changes")
	var midpoint: Vector2 = first.position
	var before := state.export_state()
	overview._process(100.0)
	check(first.position == midpoint and state.export_state() == before, "Live traffic never advances from wall-clock animation")
	app._dispatch(7)
	check(app.page == "settings" and session.is_config_paused(), "Live overview CONFIG pauses the session")
	session.advance_realtime(30.0)
	check(state.export_state() == before, "CONFIG prevents accelerated service travel advancement")
	app._dispatch(4)
	overview = app._logistics_page
	first = overview._live_glyphs[0]
	check(not session.is_config_paused() and first.position.is_equal_approx(midpoint) and overview._live_register.values[2] == "00:55", "Live overview resumes actual unchanged travel after CONFIG")
	check(session.set_time_rate(1), "Restore normal time rate for subsequent mission checks")
	_tap_button_signals(overview.facility_buttons["logistics_warehouse"])
	app._dispatch(9)
	overview = app._logistics_page
	first = overview._live_glyphs[0]
	check(first.position.is_equal_approx(midpoint), "Live overview re-entry reconstructs actual travel position")
	check(session.logistics_command("retrieve", "ID-02").accepted, "Live overview second staggered retrieval")
	var second = overview._live_glyphs[1]
	check(second.is_visible_in_tree() and first.is_visible_in_tree() and overview._live_register.values.slice(0, 3) == ["02 / 02", "02 / 02", "00:55"], "Live overview concurrent retrieval assignments")
	session.advance(15.0)
	check(not first.visible and second.visible and overview._live_highlights[0].visible, "Live overview first work phase off map while second travels")
	session.advance(10.0)
	check(first.visible and first.recovery and second.visible and not second.recovery and overview._live_highlights[0].visible and overview._live_highlights[1].visible, "Live outbound and paired return can coexist")
	overview.set_preview_activity(true)
	check(not overview._live_layer.visible and overview._activity_layer.visible and overview._live_register.values == ["— / —", "— / —", "—", "— / —"], "Demo isolates live effects and readings")
	check(overview._live_register.recovery == ["—", "—", "—", "—"] and overview._live_register.distribution == ["—", "—", "—", "—"] and overview._live_register.facilities == ["NO TELEMETRY", "NO TELEMETRY", "NO TELEMETRY"], "Demo hides all facility and material observations")
	overview.set_preview_activity(false)
	check(overview._live_layer.visible and not overview._activity_layer.visible and overview._live_glyphs[0] == first and not overview.is_processing(), "Leaving preview restores retained observed effects")
	overview.hide()
	check(not overview._live_layer.visible and not overview.is_processing(), "Hidden live overview suspends effects")
	var hidden_position: Vector2 = first.position
	session.advance(5.0)
	check(first.position == hidden_position and not overview._live_layer.visible, "Hidden overview performs no travel work while simulation advances")
	overview.show()
	check(overview._live_layer.visible and first.recovery and first.position.y < hidden_position.y and not second.visible, "Visible overview immediately reconstructs current observed return and work phase")
	session.advance(10.0)
	check(first.visible and second.visible and first.recovery and second.recovery and first.position.y < second.position.y, "Live returning pairs follow their separate simulated progress")
	state.electrical.assign_consumer(Logistics.REPAIR_BAY, "FDR-02")
	state.electrical.set_connected("FDR-02", false)
	state.refresh_communications_power()
	app._refresh_overview()
	check(not overview._live_layer.visible and overview._live_register.values.slice(0, 3) == ["02 / —", "00 / —", "—"], "Repair reporting outage suppresses travel and retrieval return estimates")
	session.advance(5.0)
	state.electrical.assign_consumer(Logistics.REPAIR_BAY, "FDR-03")
	state.refresh_communications_power()
	app._refresh_overview()
	check(overview._live_layer.visible and overview._live_glyphs[0] == first and overview._live_register.values.slice(0, 3) == ["02 / 02", "02 / 02", "00:10"], "Live reporting recovery resumes actual elapsed return positions")
	session.advance(10.0)
	check(not first.visible and second.visible and overview._live_register.values.slice(0, 3) == ["01 / 01", "01 / 01", "00:15"], "Live first arrival retires only its own glyph")
	session.advance(15.0)
	check(not overview._live_layer.visible and overview._live_register.values.slice(0, 3) == ["00 / 00", "00 / 00", "—"] and overview._live_glyphs[0] == first and not overview.is_processing(), "Live arrivals leave idle retained pool without ongoing work")
	app.queue_free()
	await process_frame

# One real transfer observation on the existing STOCK route. Exercise the
# retained view independently of the already tested physical cargo owner.
func _test_logistics_stock_transfer() -> void:
	var view := LogisticsPage.new()
	root.add_child(view)
	view.size = Vector2(960, 440)
	await process_frame
	var state := State.new()
	var observation := state.logistics_traffic_readings()
	view.refresh_traffic(observation)
	check(view._overview_stock_layer == null and not view.is_processing(), "Stock rail idle allocates no live carrier")
	observation.stock_transfer = {"reporting": true, "phase": "IN TRANSIT", "progress": 0.0, "units": 12}
	view.refresh_traffic(observation)
	check(view._live_register.distribution[0] == "TRANSIT / 12 U", "Distribution reports actual carrier units and phase")
	check(view._overview_stock_layer != null, "Observed stock transfer creates retained glyph")
	if view._overview_stock_layer != null:
		var glyph := view._overview_stock_glyph
		var path := view._paths[LogisticsPage.STOCK_ROUTE]
		var source := glyph.position
		check(view._overview_stock_layer.visible and view._overview_stock_highlight.visible and view._overview_stock_glow.visible, "Stock release shows source and live rail")
		observation.stock_transfer.progress = 0.5
		view.refresh_traffic(observation)
		var middle: Vector2 = glyph.position
		check(middle.is_equal_approx(path.points[0].lerp(path.points[-1], 0.5)) and middle.x > source.x and not view._overview_stock_glow.visible, "Stock carrier uses reported midpoint")
		view._process(20.0)
		check(glyph.position == middle and not view.is_processing(), "Live stock carrier has no independent clock")
		observation.stock_transfer.phase = "WAIT RECEIPT"
		observation.stock_transfer.progress = 1.0
		view.refresh_traffic(observation)
		var arrival: Vector2 = glyph.position
		check(arrival.x > middle.x and not view._overview_stock_highlight.visible and glyph.modulate.a < 1.0, "Stock carrier waits at receiver without active route highlight")
		observation.stock_transfer.phase = "RECEIVING"
		view.refresh_traffic(observation)
		check(glyph.position == arrival and view._overview_stock_glow.visible and view._overview_stock_highlight.visible, "Stock carrier holds during receiving")
		observation.stock_transfer.phase = "RECEIPT PAUSED"
		view.refresh_traffic(observation)
		check(glyph.position == arrival and not view._overview_stock_glow.visible and not view._overview_stock_highlight.visible, "Interrupted receipt retains stationary cargo")
		view.set_preview_activity(true)
		check(not view._overview_stock_layer.visible and view._activity_layer.visible, "Demo suppresses actual stock carrier")
		view.set_preview_activity(false)
		check(view._overview_stock_layer.visible and view._overview_stock_glyph == glyph, "Leaving demo restores actual stock carrier")
		view.hide()
		check(not view._overview_stock_layer.visible, "Hidden overview suppresses stock effects")
		view.show()
		check(view._overview_stock_layer.visible and glyph.position == arrival, "Stock view reconstructs observed waiting position")
		observation.stock_transfer = {"reporting": false}
		view.refresh_traffic(observation)
		check(not view._overview_stock_layer.visible and view._live_register.distribution[0] == "—", "Unknown stock transfer hides actual cargo and register quantity")
		observation.stock_transfer = {"reporting": true, "phase": "IDLE"}
		view.refresh_traffic(observation)
		check(not view._overview_stock_layer.visible and not view.is_processing(), "Receipt completion retires stock glyph")
	view.queue_free()
	await process_frame

# Isolate transport observation/rendering contracts from independently
# tested mission and material owners. Two carrier lanes can coexist.
func _test_logistics_material_routes() -> void:
	var mission := {"kind": Logistics.REPAIR, "remaining": Logistics.SCRAP_MISSION_SECONDS, "scrap_return": true}
	check(Logistics.mission_traffic_leg(mission).route == "OUT" and Logistics.mission_traffic_leg(mission).progress == 0.0, "Scrap-capable repair starts at actual departure rather than legacy 70 second offset")
	mission.remaining = Logistics.SCRAP_RETURN_SECONDS
	check(Logistics.mission_traffic_leg(mission).route == "SCRAP" and Logistics.mission_traffic_leg(mission).progress == 0.0, "Scrap travel begins at physical pickup boundary")
	mission.remaining = 40
	check(Logistics.mission_traffic_leg(mission).is_empty(), "Hopper work is not airborne travel")
	mission.remaining = 30
	check(Logistics.mission_traffic_leg(mission).route == "RETURN", "Final return follows actual unloading")
	mission = {"kind": Logistics.REPAIR, "delivery": true, "emergency": true, "supply_source": Logistics.SOURCE_DEPOT, "remaining": Logistics.DEPOT_MISSION_SECONDS}
	check(Logistics.mission_traffic_leg(mission).route == "DEPOT_OUT", "Depot mission uses depot departure path")
	mission.remaining -= Logistics.DISPATCH_SECONDS
	check(Logistics.mission_traffic_leg(mission).is_empty(), "Depot extraction is stationary")
	mission.remaining = Logistics.DEPOT_MISSION_SECONDS - Logistics.DEPOT_PICKUP_AT
	check(Logistics.mission_traffic_leg(mission).route == "DEPOT_RETURN", "Depot source-facing delivery leg starts at actual extraction boundary")
	mission.remaining = Logistics.DEPOT_RETURN_SECONDS
	check(Logistics.mission_traffic_leg(mission).requires_failed_return, "Unresolved emergency post-handoff travel requires actual failure evidence")
	var view := LogisticsPage.new("amber")
	root.add_child(view)
	view.size = Vector2(960, 440)
	await process_frame
	var reading := {"supply_transfer": {"reporting": true, "phase": "IN TRANSIT", "progress": 0.25},
		"return_transfer": {"reporting": true, "phase": "IN TRANSIT", "progress": 0.75},
		"flows": {"SCRAP_DIVERSION": true}, "flow_stamp": 2,
		"travel": [{"slot": 0, "route": "SCRAP", "progress": 0.5, "recovery": false, "cargo": true}]}
	view.refresh_traffic(reading)
	var supply: Dictionary = view._extra_effects[LogisticsPage.MAT_SUPPLY_ROUTE]
	var returning: Dictionary = view._extra_effects[LogisticsPage.MAT_RETURN_ROUTE]
	var diversion: Dictionary = view._extra_effects[LogisticsPage.SCRAP_DIVERSION_ROUTE]
	check(supply.root.visible and returning.root.visible and diversion.root.visible and diversion.glyph.kind == 3, "Simultaneous ordinary carriers and symbolic diversion use independent effects")
	check(view._live_glyphs[0].visible and view._live_glyphs[0].cargo and view._live_highlights[2].visible, "Reported scrap cargo uses direct station-to-reclamation route")
	var before: Vector2 = returning.glyph.position
	reading.return_transfer.progress = 1.0
	reading.return_transfer.phase = "WAIT RECEIPT"
	reading.supply_transfer = {"reporting": false}
	reading.flows = {}
	reading.travel = []
	view.refresh_traffic(reading)
	check(not supply.root.visible and returning.root.visible and returning.glyph.position.x < before.x and not returning.highlight.visible and not diversion.root.visible and not view._live_layer.visible, "Unknown supply and expired diversion retire independently; return holds at receiving boundary")
	view.set_preview_activity(true)
	check(not view._extra_effect_layer.visible, "Preview hides all observed material effects")
	view.set_preview_activity(false)
	check(view._extra_effect_layer.visible and returning.root.visible and view._extra_effects.size() == 3 and not view.is_processing(), "Leaving preview retains bounded observed carrier pool without independent clock")
	view.free()
	await process_frame

# Inspect actual retained draw commands; no dependency on GPU readback.
func _service_art_tints(panel: ServiceCenterPage, bay_index: int, slot_index: int) -> Array[Color]:
	var tints: Array[Color] = []
	var slot := ServiceCenterPage.slot_rect(bay_index, slot_index)
	for command in panel._geometry_commands:
		if command[0] == "texture" and command[1] == ServiceCenterPage.DRONE_ART[bay_index] and slot.encloses(command[2]):
			tints.append(command[4])
	return tints

func _service_has_caption(panel: ServiceCenterPage, value: String) -> bool:
	for command in panel._text_commands:
		if command[0] == "text" and command[2] == value:
			return true
	return false

# Compare exact ordered streams and the active transform for every primitive.
# Regional batching may split a run but must never move across a transform.
func _service_transformed_stream(commands: Array, inherited: Array) -> Array:
	var result: Array = []
	var transform := inherited
	for command in commands:
		if command[0] == "transform":
			transform = [command[1], command[2]]
		else:
			result.append([transform, command])
	return result

func _check_service_regions(view: ServiceCenterPage, reference: ServiceCenterPage, label: String) -> void:
	reference._next_geometry = []
	reference._next_text = []
	reference._region_offsets.clear()
	reference._collecting = true
	reference._draw_content()
	reference._collecting = false
	var geometry: Array = []
	var lettering: Array = []
	var transformed_geometry: Array = []
	var transformed_text: Array = []
	for region in view._draw_regions:
		geometry.append_array(region.source)
		lettering.append_array(region.text)
		transformed_geometry.append_array(_service_transformed_stream(region.source, region.transform))
		transformed_text.append_array(_service_transformed_stream(region.text, region.transform))
		var cold := StrokeBatch.prepare(region.source, false)
		check(region.plan.commands == cold.commands and region.plan.stats == cold.stats, "Service regional cold plan " + label)
	check(geometry == reference._next_geometry and lettering == reference._next_text, "Service regional exact source and overlay " + label)
	check(transformed_geometry == _service_transformed_stream(reference._next_geometry, [Vector2.ZERO, Vector2.ONE]) and transformed_text == _service_transformed_stream(reference._next_text, [Vector2.ZERO, Vector2.ONE]), "Service regional inherited transform parity " + label)

func _test_service_regions(readings: Dictionary, palette: String, extent: Vector2) -> void:
	var view := ServiceCenterPage.new(palette)
	var reference := ServiceCenterPage.new(palette)
	for candidate in [view, reference]:
		candidate.size = extent
		root.add_child(candidate)
		candidate.refresh(readings)
	await process_frame
	await process_frame
	check(view._draw_regions.size() == 5 and view._regions_coherent(), "Service initial regional coherence")
	_check_service_regions(view, reference, "initial")
	check(view._fragment_cache.size() == 19, "Service owns bounded authored fragment cache")
	var capture := Profiler.new()
	view.presentation_profiler = func(): return capture
	view._rebuild_render_cache()
	check(view._fragment_composed == 0 and view._fragment_reused == 19, "Equivalent Service composition reuses every authored fragment")
	var layout: Dictionary = capture.report().frames.graphics["service.regional"].layout
	var entries := 0
	for region in view._draw_regions:
		entries += region.plan.commands.size()
	check(layout.geometry_replay_entries == entries and layout.stroke_batch.emitted_entries == entries, "Capture lazily aggregates all existing Service plans")
	view.presentation_profiler = Callable()
	var before: Array = []
	for region in view._draw_regions:
		before.append([region.draws, region.text_draws])
	view._resize_render_cache()
	await process_frame
	await process_frame
	for id in range(view._draw_regions.size()):
		check([view._draw_regions[id].draws, view._draw_regions[id].text_draws] == before[id], "Service equivalent layout retains both draw lists")
	# Exact gauge fraction changes without any structural state transition.
	var changed := readings.duplicate(true)
	var row: Dictionary = changed.bays[Logistics.INSPECTION_BAY].slots[0]
	check(row.has("endurance"), "Service gauge-only fixture has endurance")
	if row.has("endurance"):
		row.endurance = maxf(0.0, float(row.endurance) - 1.0)
	for candidate in [view, reference]:
		candidate.refresh(changed)
	await process_frame
	await process_frame
	_check_service_regions(view, reference, "gauge only")
	check(view._fragment_composed == 1 and view._fragment_reused == 18, "Single exact card gauge change composes only affected fragment")
	for id in range(view._draw_regions.size()):
		check(view._draw_regions[id].draws == before[id][0] and view._draw_regions[id].text_draws == int(before[id][1]) + (1 if id == 1 else 0), "Service gauge-only overlay locality")
	for candidate in [view, reference]:
		candidate._select_slot(Logistics.INSPECTION_BAY, 0)
	await process_frame
	await process_frame
	_check_service_regions(view, reference, "selection")
	changed = changed.duplicate(true)
	changed.bays[Logistics.INSPECTION_BAY] = {"available": false}
	for candidate in [view, reference]:
		candidate.refresh(changed)
	await process_frame
	await process_frame
	_check_service_regions(view, reference, "bay outage")
	for candidate in [view, reference]:
		candidate.size = Vector2(800, 375)
	await process_frame
	await process_frame
	check(view._regions_coherent(), "Service real resize coherent")
	_check_service_regions(view, reference, "resize")
	view.hide()
	view.show()
	await process_frame
	await process_frame
	check(view._regions_coherent(), "Service visibility recovery")
	root.remove_child(view)
	root.add_child(view)
	await process_frame
	await process_frame
	check(view._regions_coherent(), "Service reentry recovery")
	_check_service_regions(view, reference, "reattach")
	for candidate in [view, reference]:
		root.remove_child(candidate)
		candidate.queue_free()

func _test_service_center() -> void:
	check(ServiceCenterPage.diagnostic_status({"available": false, "delivered_kw": 0.0, "requested_kw": 4.0}) == "LOW PWR", "Service annunciator reports measured supply deficit")
	check(ServiceCenterPage.diagnostic_status({"available": true, "condition": Logistics.MINIMUM, "delivered_kw": 4.0, "requested_kw": 4.0}) == "MINIMUM", "Service annunciator distinguishes minimum bay operation")
	check(ServiceCenterPage.diagnostic_status({"available": true, "operational": false, "delivered_kw": 4.0, "requested_kw": 4.0}, true) == "FAULT", "Service annunciator reports actual MAT fault")
	check(ServiceCenterPage.diagnostic_status({"available": false, "delivered_kw": 4.0, "requested_kw": 4.0}) == "NO DATA", "Service annunciator does not diagnose hidden bay fault")
	var card := ServiceCenterPage.drone_card_reading({"state": "BAY_REPAIR", "charge_remaining": 72, "repair_remaining": 8}, Logistics.REPAIR_BAY)
	check(card == {"activity": "REPAIRING", "destination": "CHG 01:12", "timer": "FIX 00:08"}, "Drone card distinguishes concurrent charge and repair")
	card = ServiceCenterPage.drone_card_reading({"state": "BAY_REPAIR", "charge_remaining": 72}, Logistics.REPAIR_BAY)
	check(card == {"activity": "AWAIT REPAIR", "destination": "CHG 01:12", "timer": ""}, "Drone card does not invent a waiting repair timer")
	card = ServiceCenterPage.drone_card_reading({"state": "ROUTINE", "remaining": 384}, Logistics.INSPECTION_BAY)
	check(card == {"activity": "PATROL", "destination": "RETURN IN", "timer": "06:24"}, "Drone card labels routine return timer")
	card = ServiceCenterPage.drone_card_reading({"state": "DISPATCH", "phase": "TO DEPOT", "target": "HND-01", "phase_remaining": 23}, Logistics.REPAIR_BAY)
	check(card == {"activity": "EN ROUTE", "destination": "DEPOT", "timer": "00:23"}, "Drone card shows actual emergency waypoint instead of final target")
	card = ServiceCenterPage.drone_card_reading({"state": "RETURNING", "phase": "HOPPER WORK", "target": "BT-01", "phase_remaining": 6}, Logistics.REPAIR_BAY)
	check(card == {"activity": "UNLOADING", "destination": "HOPPER", "timer": "00:06"}, "Drone card shows scrap handoff waypoint")
	card = ServiceCenterPage.drone_card_reading({"state": "RETURNING", "phase": "ROUTE PENDING", "target": "HND-01", "remaining": 30}, Logistics.REPAIR_BAY)
	check(card == {"activity": "UNCONFIRMED", "destination": "HND-01", "timer": ""}, "Drone card does not invent an unconfirmed route timer")
	card = ServiceCenterPage.drone_card_reading({"state": "RETURN CARGO"}, Logistics.REPAIR_BAY)
	check(card == {"activity": "AWAIT UNLOAD", "destination": "MAT-01", "timer": ""}, "Held cargo has no guessed unloading time")
	var route := {"kind": Logistics.REPAIR, "target": "BT-01", "scrap_return": true, "remaining": 110}
	check(Logistics.mission_phase_reading(route) == {"phase": "DISPATCH", "phase_remaining": 30}, "Service itinerary uses actual outbound boundary")
	route.remaining = 80
	check(Logistics.mission_phase_reading(route) == {"phase": "REPAIR", "phase_remaining": 10}, "Service itinerary uses actual work boundary")
	route.remaining = 70
	check(Logistics.mission_phase_reading(route) == {"phase": "TO HOPPER", "phase_remaining": 30}, "Service itinerary distinguishes hopper transit")
	route.remaining = 40
	check(Logistics.mission_phase_reading(route) == {"phase": "HOPPER WORK", "phase_remaining": 10}, "Service itinerary distinguishes hopper handoff")
	route.remaining = 30
	check(Logistics.mission_phase_reading(route) == {"phase": "RETURNING", "phase_remaining": 30}, "Service itinerary final return")
	var emergency := {"kind": Logistics.REPAIR, "target": "HND-01", "emergency": true, "delivery": true, "supply_source": Logistics.SOURCE_DEPOT, "remaining": Logistics.DEPOT_MISSION_SECONDS - 30}
	check(Logistics.mission_phase_reading(emergency) == {"phase": "EXTRACTION", "phase_remaining": 120}, "Service itinerary uses depot extraction duration")
	emergency.remaining = Logistics.DEPOT_RETURN_SECONDS
	check(Logistics.mission_phase_reading(emergency) == {"phase": "ROUTE PENDING"}, "Unconfirmed delivery route has no invented timer")
	emergency["delivery_route"] = Logistics.DELIVERY_ROUTE_SCRAP
	emergency.remaining = Logistics.SERVICE_SECONDS + Logistics.SCRAP_RETURN_SECONDS
	check(Logistics.mission_phase_reading(emergency) == {"phase": "SCRAP PICKUP", "phase_remaining": 10}, "Service itinerary uses selected combined pickup boundary")
	var subpage := ServiceCenterPage.new("amber", "logistics_schedule")
	subpage.size = Vector2(960, 440)
	root.add_child(subpage)
	await process_frame
	await process_frame
	var redraws: Array[int] = [0]
	subpage.draw.connect(func() -> void: redraws[0] += 1)
	subpage.size = Vector2(800, 375)
	await process_frame
	await process_frame
	check(redraws[0] > 0 and subpage._draw_regions.is_empty(), "Direct Service subpage redraws at the resized fitted layout")
	root.remove_child(subpage)
	subpage.queue_free()
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	app._dispatch(4)
	_tap_button_signals(app._logistics_page.facility_buttons["logistics_service"])
	await process_frame
	var service: ServiceCenterPage = app._logistics_page
	var state: State = app.station_session.state
	var initial := state.export_state()
	check(service is ServiceCenterPage and not service.is_processing(), "Service center live retained instrument")
	for button in service.hit_buttons.values():
		check(button.tooltip_text.is_empty() and button.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND, "Service retains pointer feedback without legacy popup")
	check(service._readings.bays[Logistics.INSPECTION_BAY].slots.size() == 6 and service._readings.bays[Logistics.REPAIR_BAY].slots.size() == 6, "Service center initial live fleet")
	for destination in ServiceCenterPage.HEADER_KEYS:
		_tap_button_signals(service.hit_buttons[destination])
		check(app.page == destination and app.shell.buttons[4].subsystem_active, "Service center header navigation: " + destination)
		service.instrument_requested.emit("logistics_schedule")
		check(app.page == destination, "Stale service source cannot navigate")
		app._dispatch(9)
		service = app._logistics_page
	check(state.export_state() == initial, "Service center navigation does not mutate simulation")
	await process_frame
	await process_frame
	var point: Vector2 = service.get_global_rect().position + service._offset + ServiceCenterPage.MATERIAL_ART_RECT.get_center() * service._scale
	_left_button(point, true, true)
	_left_button(point, false)
	check(app.page == ServiceCenterPage.SERVICE and not ServiceCenterPage.SUBPAGES.has("logistics_material") and not service.hit_buttons.has("logistics_material"), "MAT-01 double click no longer navigates to retired child")
	check(service.selected_id.is_empty() and not service.hit_buttons.has(Logistics.MATERIAL_PICKUP) and not service.hit_buttons.has(Logistics.INSPECTION_BAY) and not service.hit_buttons.has(Logistics.REPAIR_BAY), "Normal operation has no assembly selection targets")
	check(not ServiceCenterPage.MATERIAL_ART_RECT.intersects(ServiceCenterPage.MATERIAL_WAREHOUSE_RECT) and ServiceCenterPage.MATERIAL_RECT.encloses(ServiceCenterPage.MATERIAL_WAREHOUSE_RECT), "MAT-01 warehouse link has its own nonoverlapping header hit")
	var warehouse_link: Button = service.hit_buttons["logistics_warehouse"]
	warehouse_link.pressed.emit()
	check(app.page == ServiceCenterPage.SERVICE, "MAT-01 warehouse shortcut requires captured press")
	service.facility_requested.emit("logistics_reclamation")
	check(app.page == ServiceCenterPage.SERVICE, "Service cannot navigate unrelated facilities")
	warehouse_link.button_down.emit()
	service.hide()
	service.show()
	warehouse_link.button_up.emit()
	warehouse_link.pressed.emit()
	check(app.page == ServiceCenterPage.SERVICE, "Hidden service cancels held warehouse shortcut")
	_tap_button_signals(warehouse_link)
	check(app.page == WarehousePage.SERVICE and state.export_state() == initial, "MAT-01 warehouse link opens live warehouse without changing simulation")
	if is_instance_valid(service):
		service.facility_requested.emit("logistics_warehouse")
	check(app.page == WarehousePage.SERVICE, "Stale service link cannot change workspace")
	_tap_button_signals(app._logistics_page.hit_buttons["link:logistics_service"])
	service = app._logistics_page
	await process_frame
	await process_frame
	check(app.page == ServiceCenterPage.SERVICE and service.size.x > 0.0 and service.size.y > 0.0 and not service._geometry_commands.is_empty() and state.export_state() == initial, "Reciprocal warehouse link returns to live service with initialized cache")
	service._rebuild_render_cache()
	check(_service_art_tints(service, 0, 0) == [service._color("text_bright")] and _service_art_tints(service, 0, 1) == [service._color("alert_caution")], "Service center docked ready and charging artwork retains task tint")
	check(_service_has_caption(service, "ASSIGNED 06/06  DOCKED 06"), "Service center header reports assigned and physical dock counts")
	_tap_button_signals(service.hit_buttons["IBAY-01:slot:0"])
	service._rebuild_render_cache()
	check(_service_has_caption(service, "BAY: DOCKED"), "Service center selected docked presence label")
	check(_service_has_caption(service, "SERVICE OPERATIONS") and not _service_has_caption(service, "UNIT / TASK INFORMATION"), "Service summary stays visible after unit selection")
	check(state.logistics.strand_drone_for_scenario("ID-01") and state.logistics.strand_drone_for_scenario("ID-02"), "Service center graphical recovery fixture")
	state.refresh_communications_power()
	app._refresh_overview()
	var slot: Button = service.hit_buttons["IBAY-01:slot:0"]
	var abandon: Button = service.hit_buttons["IBAY-01:abandon"]
	var retrieve: Button = service.hit_buttons["IBAY-01:retrieve"]
	_tap_button_signals(slot)
	check(service.selected_id == "ID-01" and not abandon.disabled and not retrieve.disabled, "Service center selected disabled unit exposes eligible controls")
	service._rebuild_render_cache()
	var unknown_bar := Rect2(ServiceCenterPage.slot_rect(0, 0).position + Vector2(59, 26), Vector2(ServiceCenterPage.GAUGE_SIZE))
	var unknown_fill := false
	var unknown_hatch := false
	for command in service._text_commands:
		if command[0] == "gauge" and command[1] == unknown_bar:
			unknown_fill = true
	for command in service._geometry_commands:
		if command[0] == "line" and command[1] == unknown_bar.position + Vector2(0, unknown_bar.size.y) and command[2] == unknown_bar.position + Vector2(unknown_bar.size.y, 0):
			unknown_hatch = true
	check(not service._selected_row().has("endurance"), "Service center disabled battery reading omits endurance")
	check(not unknown_fill, "Service center disabled battery emits no live gauge fill")
	check(unknown_hatch, "Service center disabled battery emits unavailable hatch geometry")
	check(_service_art_tints(service, 0, 0) == [service._color("muted")] and _service_has_caption(service, "BAY: AWAY") and _service_has_caption(service, "DISABLED"), "Service center disabled assigned drone silhouette is muted with independent status")
	check(_service_has_caption(service, "ASSIGNED 06/06  DOCKED 04"), "Service center stranding changes dock count but not assignment")
	var before := state.export_state()
	_tap_button_signals(abandon)
	check(service._confirm_id == "ID-01" and state.export_state() == before and not service.hit_buttons["IBAY-01:cancel"].disabled, "Service center abandonment confirmation is UI-only")
	service._rebuild_render_cache()
	check(_service_has_caption(service, "ABANDON ID-01? LOSS IRREVERSIBLE") and _service_has_caption(service, "SERVICE OPERATIONS"), "Bay-local irreversible confirmation retains service summary")
	app._dispatch(9)
	check(app.page == "logistics_service" and service._confirm_id.is_empty() and state.export_state() == before, "Service center BACK cancels confirmation")
	# Entering maintenance invalidates an ordinary held command.
	retrieve.button_down.emit()
	app._set_maintenance_mode(true)
	var service_overlay = service._maintenance
	check(service.maintenance_active() and service.selected_id.is_empty() and retrieve.disabled, "Service maintenance clears normal selection and commands")
	retrieve.button_up.emit()
	retrieve.pressed.emit()
	service.recovery_requested.emit("retrieve", "ID-01", false)
	service.facility_requested.emit("logistics_warehouse")
	check(app.page == ServiceCenterPage.SERVICE and state.export_state() == before, "Maintenance rejects held commands and Warehouse shortcut")
	var drone_center := service._offset + ServiceCenterPage.slot_rect(0, 0).get_center() * service._scale
	var bay_center := service._offset + (ServiceCenterPage.BAY_RECTS[0].position + Vector2(5, 5)) * service._scale
	var mat_center := service._offset + ServiceCenterPage.MATERIAL_ART_RECT.get_center() * service._scale
	var gauge_center := service._offset + (ServiceCenterPage.MATERIAL_RECT.position + Vector2(30, 60)) * service._scale
	check(service_overlay._zone_at(drone_center).get("target") == "ID-01" and service_overlay._zone_at(bay_center).get("target") == Logistics.INSPECTION_BAY, "Service nested drone card takes precedence over full bay")
	check(service_overlay._zone_at(mat_center).get("target") == Logistics.MATERIAL_PICKUP and service_overlay._zone_at(gauge_center).is_empty(), "MAT maintenance selects art only")
	check(service.open_maintenance_target("ID-01") and not service_overlay.action_available("INSPECT", "ID-01") and not service_overlay.action_available("REPAIR", "ID-01"), "Service drone uses read-only shared maintenance popup")
	check(service_overlay._details.faults.is_empty() and service_overlay._details.integrated.is_empty() and Rect2(Vector2.ZERO, service_overlay.size).encloses(service_overlay._popup_rect()), "Service maintenance does not invent diagnosis or tooling and popup fits")
	app._dispatch(9)
	check(service.maintenance_active() and service_overlay.selected_target.is_empty(), "Service BACK closes maintenance popup first")
	app._set_maintenance_mode(false)
	_tap_button_signals(slot)
	# Held command must not retarget a different selection on release.
	retrieve.button_down.emit()
	_tap_button_signals(service.hit_buttons["IBAY-01:slot:1"])
	retrieve.button_up.emit()
	retrieve.pressed.emit()
	check(service.selected_id == "ID-02" and state.export_state() == before, "Service center held command cannot change target")
	_tap_button_signals(retrieve)
	check(state.logistics.drone_docked_state("ID-02") == "RETRIEVING" and state.elapsed_seconds() == 0, "Service center validated retrieval")
	service._rebuild_render_cache()
	check(_service_art_tints(service, 1, 0) == [service._color("muted")] and _service_has_caption(service, "RECOVERING") and _service_has_caption(service, "ASSIGNED 06/06  DOCKED 05"), "Service center repair drone departure updates retained silhouette and header")
	_tap_button_signals(slot)
	_tap_button_signals(abandon)
	_tap_button_signals(abandon)
	check(state.logistics.drone_docked_state("ID-01").is_empty() and service._readings.bays[Logistics.INSPECTION_BAY].slots[0].state == "BUILDING", "Service center confirmed abandonment updates reserved slot")
	_tap_button_signals(slot)
	check(service.selected_id == "IBAY-01:slot:0", "Service center construction slot selected")
	service._rebuild_render_cache()
	check(_service_art_tints(service, 0, 0) == [service._color("muted")] and _service_has_caption(service, "BAY: EMPTY") and _service_has_caption(service, "BUILDING"), "Service center reserved slot displays construction rather than deployed identity")
	app._set_maintenance_mode(true)
	var reserved_center := service._offset + ServiceCenterPage.slot_rect(0, 0).get_center() * service._scale
	check(service._maintenance._zone_at(reserved_center).get("target") == Logistics.INSPECTION_BAY, "Reserved construction slot resolves to its bay")
	check(service.open_maintenance_target("ID-02"), "Away observed drone remains selectable")
	state.electrical.set_connected("FDR-03", false)
	state.refresh_communications_power()
	app._refresh_overview()
	check(service._maintenance.selected_target.is_empty() and service._maintenance._zone_at(reserved_center).get("target") == Logistics.INSPECTION_BAY, "Lost bay telemetry clears drone selection but retains assembly")
	app._set_maintenance_mode(false)
	check(service.selected_id.is_empty() and not service._readings.bays[Logistics.INSPECTION_BAY].has("slots") and abandon.disabled and retrieve.disabled, "Service center outage blanks state and revokes commands")
	check(not service._readings.operations.has("routine") and not service._readings.operations.has("active") and not service._readings.operations.has("queued"), "Unavailable reporting does not manufacture zero service counts")
	service._rebuild_render_cache()
	check(_service_art_tints(service, 0, 0).is_empty() and _service_art_tints(service, 1, 0).is_empty() and _service_has_caption(service, "ASSIGNED —/06  DOCKED —"), "Service center outage does not assert occupancy or show drone art")
	var after := state.export_state()
	service.recovery_requested.emit("abandon", "ID-02", true)
	check(state.export_state() == after, "Service center unavailable action cannot mutate")
	app._dispatch(9)
	service.instrument_requested.emit("logistics_diagnostics")
	check(app.page == "logistics", "Service center detached source rejected")
	app.queue_free()
	await process_frame

	# All palettes and target logical resolutions; no overlapping command hits.
	var shell := Shell.new()
	root.add_child(shell)
	for viewport_size in [Vector2(1024, 600), Vector2(1366.0 * 600.0 / 768.0, 600), Vector2(2560.0 * 600.0 / 1440.0, 600)]:
		shell.size = viewport_size
		for palette in Palettes.IDS:
			shell.apply_palette(palette)
			var panel := ServiceCenterPage.new(palette)
			panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
			shell.content.add_child(panel)
			var station := State.new(TimingFixture.new())
			# Charge-only cache regression: no routine dispatch transition.
			station.logistics = Logistics.new()
			station.refresh_communications_power()
			panel.refresh(station.logistics_readings())
			await process_frame
			await process_frame
			var workspace: Rect2 = shell.content.get_global_rect()
			for button in panel.hit_buttons.values():
				check(workspace.grow(0.1).encloses(button.get_global_rect()), "Service center target within workspace")
			check(panel.hit_buttons.size() == 23 and not panel.is_processing(), "Service center bounded native controls and no per-frame processing")
			panel._rebuild_render_cache()
			check(panel._draw_regions.size() == 5 and not panel._geometry_commands.is_empty() and not panel._text_commands.is_empty(), "Service center retains regional geometry separately from native overlays")
			for region in panel._draw_regions:
				check(region.geometry.mouse_filter == Control.MOUSE_FILTER_IGNORE and region.overlay.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Service center render layers do not intercept native hits")
			var geometry: Array = panel._geometry_commands
			var lettering: Array = panel._text_commands
			var bindings: Array = panel._hit_signature
			var timer_only := station.logistics_readings()
			timer_only.bays[Logistics.INSPECTION_BAY].slots[1].charge_remaining += 1
			panel.refresh(timer_only)
			panel._rebuild_render_cache()
			check(is_same(geometry, panel._geometry_commands) and lettering != panel._text_commands and is_same(bindings, panel._hit_signature), "Service center timer-only change retains geometry and command binding signature")
			check(ServiceCenterPage.gauge_parts(0.0) == Vector2.ZERO and ServiceCenterPage.gauge_parts(1.0) == Vector2(10, 0) and ServiceCenterPage.gauge_parts(0.65).is_equal_approx(Vector2(6, 0.5)), "Service center compact gauge preserves empty, full and partial segment semantics")
			var charging_overlay: Array = panel._text_commands
			var charge_before: int = station.logistics_readings().bays[Logistics.INSPECTION_BAY].slots[1].endurance
			station.advance(1.0)
			var charging_reading := station.logistics_readings()
			check(charging_reading.bays[Logistics.INSPECTION_BAY].slots[1].endurance > charge_before, "Service center cache test advances real charging")
			panel.refresh(charging_reading)
			panel._rebuild_render_cache()
			check(is_same(geometry, panel._geometry_commands) and charging_overlay != panel._text_commands and is_same(bindings, panel._hit_signature), "Service center charging changes live overlay without rebuilding geometry or hit bindings")
			var gauge_count := 0
			for command in panel._text_commands:
				if command[0] == "gauge":
					gauge_count += 1
			check(gauge_count == 12 and is_instance_valid(panel._gauge_fill_texture), "Service center uses one shared mask for twelve compact direct gauge fills")
			panel._select("ID-02")
			panel._rebuild_render_cache()
			check(geometry != panel._geometry_commands and bindings != panel._hit_signature, "Service center selection invalidates geometry and bindings")
			panel.hide()
			check(panel._geometry_resize_pending, "Service hidden geometry invalidated conservatively")
			panel.show()
			await process_frame
			await process_frame
			check(panel._regions_coherent(), "Service visible geometry restores coherent regions")
			check(panel.get_viewport().size_changed.is_connected(panel._viewport_size_changed), "Service center listens for viewport density changes")
			var slot_position: Vector2 = panel.hit_buttons["IBAY-01:slot:0"].position
			panel._viewport_size_changed()
			await process_frame
			await process_frame
			check(panel._regions_coherent() and panel.hit_buttons["IBAY-01:slot:0"].position == slot_position, "Service viewport refresh preserves logical hits")
			var diagnostic_rect: Rect2 = ServiceCenterPage.HEADER_RECTS[0]
			check(panel._hit_rects["logistics_diagnostics"] == diagnostic_rect, "Service center entire annunciator is the diagnostic navigation target")
			var header_factor := ServiceCenterPage.header_scale(panel.size.x)
			var actual_diagnostic := ServiceCenterPage.header_rect(0, panel.size.x)
			check(actual_diagnostic == ElectricalOverview.diagnostic_rect(panel.size.x) and is_equal_approx(header_factor, ElectricalOverview.header_scale(panel.size.x)), "Service center matches electrical annunciator geometry")
			check(is_equal_approx(ServiceCenterPage.HEADER_HEIGHT, ElectricalOverview.HEADER_SIZE.y), "Service center matches electrical header height")
			for header_index in range(ServiceCenterPage.HEADER_KEYS.size()):
				var header_hit: Button = panel.hit_buttons[ServiceCenterPage.HEADER_KEYS[header_index]]
				var expected_rect := ServiceCenterPage.header_rect(header_index, panel.size.x)
				check(header_hit.position.is_equal_approx(expected_rect.position * header_factor) and header_hit.size.is_equal_approx(expected_rect.size * header_factor), "Service center header hit follows width-anchored drawing")
			check(panel._offset.y + ServiceCenterPage.BAY_RECTS[0].position.y * panel._scale >= ServiceCenterPage.HEADER_HEIGHT * header_factor, "Service center height-fitted body clears anchored header")
			check(ServiceCenterPage.HEADER_KEYS.size() == 2 and not diagnostic_rect.intersects(ServiceCenterPage.HEADER_RECTS[1]), "Service center retains only diagnostic and schedule header keys")
			check(ServiceCenterPage.DIAGNOSTIC_NAMES.size() == 3 and ServiceCenterPage.diagnostic_status({}) == "NO DATA", "Service center diagnostics distinguish unavailable observations")
			check(_service_has_caption(panel, "DEL / DEMAND") and _service_has_caption(panel, "UNSERVED"), "Service header includes aggregate supplied and unserved power")
			check(not ServiceCenterPage.HEADER_RECTS[1].intersects(LogisticsPage.SUMMARY_RECTS[1]), "Service schedule leaves room for power fields")
			for cell_index in range(ServiceCenterPage.DIAGNOSTIC_NAMES.size()):
				var cell := ServiceCenterPage.diagnostic_cell_rect(cell_index)
				check(diagnostic_rect.grow(0.01).encloses(cell), "Service center diagnostic cell inside register")
				if cell_index > 0:
					check(is_equal_approx(ServiceCenterPage.diagnostic_cell_rect(cell_index - 1).end.x, cell.position.x), "Service center adjacent diagnostic cells")
			for index in range(2):
				for slot_index in range(6):
					var rect := ServiceCenterPage.slot_rect(index, slot_index)
					check(ServiceCenterPage.BAY_RECTS[index].encloses(rect), "Service center slot inside bay")
					for key in range(3):
						check(not rect.intersects(ServiceCenterPage.command_rect(index, key)), "Service center slot clears command footer")
			shell.content.remove_child(panel)
			panel.queue_free()
	shell.queue_free()
	await process_frame

# Validate the actual imported SVG's authored stroke coordinates and tile
# transforms against the same source used by the native rail reference.
# This is source geometry parity, not a pixel/AA acceptance assertion.
func _test_warehouse_rail_mask(graph: WarehouseRails) -> void:
	var paths := graph.drawing_paths()
	check(WarehousePage.rail_mask_matches(paths), "Warehouse rail atlas matches installed centerlines and extent")
	var changed := paths.duplicate()
	changed[0] = PackedVector2Array([paths[0][0], paths[0][1] + Vector2(1, 0)])
	check(not WarehousePage.rail_mask_matches(changed), "Warehouse changed topology requires native rail fallback")
	var parser := XMLParser.new()
	var source := FileAccess.get_file_as_string("res://assets/illustrations/warehouse_rail_masks.svg")
	if source.is_empty() or parser.open_buffer(source.to_utf8_buffer()) != OK:
		check(false, "Warehouse rail atlas source available for parity check")
		return
	var path_index := -1
	var part := -1
	var line_index := 0
	var total := 0
	var groups := 0
	var expected_lines: Array = []
	while parser.read() == OK:
		if parser.get_node_type() == XMLParser.NODE_ELEMENT and parser.get_node_name() == "g":
			var id := parser.get_named_attribute_value("id")
			var fields := id.trim_prefix("p").split("_")
			check(fields.size() == 2, "Warehouse rail atlas group identity")
			if fields.size() != 2:
				return
			path_index = int(fields[0])
			part = int(fields[1])
			check(path_index >= 0 and path_index < paths.size() and part in [0, 1]
				and groups == path_index * 2 + part, "Warehouse rail atlas preserves path and role order")
			if path_index < 0 or path_index >= paths.size() or part not in [0, 1]:
				return
			var dest: Rect2 = WarehousePage.RAIL_MASK_DESTS[path_index]
			var tile: Rect2 = WarehousePage.RAIL_MASK_SOURCES[path_index][part]
			var translation := tile.position / 4.0 - dest.position
			check(parser.get_named_attribute_value("transform") == "translate(%d %d)" % [int(translation.x), int(translation.y)]
				and tile.size == dest.size * 4.0, "Warehouse rail atlas tile projection exact")
			var geometry := WarehousePage.rail_geometry(paths[path_index])
			expected_lines = [geometry[0], geometry[1]] if part == 0 else []
			if part == 1:
				var marks: PackedVector2Array = geometry[2]
				for i in range(0, marks.size(), 2):
					expected_lines.append(PackedVector2Array([marks[i], marks[i + 1]]))
			line_index = 0
			groups += 1
		elif parser.get_node_type() == XMLParser.NODE_ELEMENT and parser.get_node_name() == "polyline":
			if line_index >= expected_lines.size():
				check(false, "Warehouse rail atlas has no extra strokes")
				return
			var actual := parser.get_named_attribute_value("points").split(" ", false)
			var expected: PackedVector2Array = expected_lines[line_index]
			check(actual.size() == expected.size(), "Warehouse rail atlas stroke vertex count")
			if actual.size() != expected.size():
				return
			for i in range(actual.size()):
				var coordinates := actual[i].split(",")
				check(coordinates.size() == 2, "Warehouse rail atlas point syntax")
				if coordinates.size() != 2:
					return
				var point := Vector2(float(coordinates[0]), float(coordinates[1]))
				# Mirroring swaps the normal of a line; tie endpoints may be
				# reversed with no coverage difference. Compare ordered source.
				check(point.distance_to(expected[i]) < 0.01, "Warehouse rail atlas stroke follows native geometry")
			line_index += 1
			total += 1
		elif parser.get_node_type() == XMLParser.NODE_ELEMENT_END and parser.get_node_name() == "g":
			check(line_index == expected_lines.size(), "Warehouse rail atlas has all source strokes")
	check(groups == paths.size() * 2 and total == 162, "Warehouse rail atlas complete ordered stroke inventory")

func _test_warehouse_fixed_caption_plan() -> void:
	var font := Palettes.technical_font()
	var source: Array = [
		[Vector2(12, 17), "WAREHOUSE", 20, "text_bright"],
		[Vector2(12, 32), "STORAGE / MATERIAL HANDLING", 11, "muted"],
		[Vector2(580, 13), "STOCK TELEMETRY", 10, "muted"],
		[Vector2(738, 13), "ACTIVE WORK", 10, "muted"],
		[Vector2(854, 13), "MAINTENANCE", 10, "muted"],
		[Vector2(20, 200), "TEST", 11, "accent"]]
	source.append_array(WarehousePage.fixed_readout_captions())
	var grouped := WarehousePage.grouped_caption_plan(source, font)
	check(grouped.size() == source.size() and grouped[0] == source[0], "Warehouse fixed caption group keeps entry count and initial title")
	for entry in source:
		check(grouped.count(entry) == source.count(entry), "Warehouse fixed caption plan preserves exact baseline, value, size and role")
	check(grouped[2] == source[5] and WarehousePage.fixed_readout_captions().size() == 9,
		"Warehouse disjoint captions group by font size, including fixed readout headings")
	var overlap: Array = [[Vector2(10, 20), "ONE", 11, "text"], [Vector2(10, 20), "TWO", 20, "muted"],
		[Vector2(10, 20), "THREE", 11, "text_bright"]]
	check(WarehousePage.grouped_caption_plan(overlap, font) == overlap,
		"Warehouse overlapping captions retain original text painter order")

func _test_warehouse_rail_topology() -> void:
	_test_warehouse_fixed_caption_plan()
	var graph := WarehouseRails.new()
	_test_warehouse_rail_mask(graph)
	var nodes := graph.node_ids()
	var sections := graph.section_ids()
	var model_graph := WarehousePage.Model.RailGraph.new()
	check(nodes == model_graph.node_ids() and sections == model_graph.section_ids(),
		"Warehouse drawing topology matches authoritative graph IDs")
	var partial_start := model_graph.section_anchor("L-RACK-W:L-RACK-E", 5000)
	var partial_end := model_graph.section_anchor("CROSS-R", 3000)
	var partial_record := model_graph.shortest(partial_start, partial_end)
	var drawn := graph.route_from_record(partial_record)
	check(drawn.points[0].is_equal_approx(graph.anchor_position(partial_start))
		and drawn.points[-1].is_equal_approx(graph.anchor_position(partial_end)),
		"Warehouse authoritative partial routes reconstruct exact geometry endpoints")
	for step in range(9):
		var p := float(step) / 8.0
		var point := WarehouseRails.pose_at(drawn, WarehouseVisual.route_progress(drawn, p, {"bias": 0.6}, 8.0))
		check(Vector2(point.position).distance_to(graph.anchor_position(model_graph.anchor_at(partial_record, step, 8))) < 0.05,
			"Warehouse visual bias preserves authoritative whole-second location")
	check(nodes.size() == 20 and sections.size() == 20 and graph.drawing_paths().size() == 6,
		"Warehouse rail graph partitions the two rails, crossovers and spurs without extra links")
	for start in nodes:
		for finish in nodes:
			var start_anchor := {"node": start}
			var finish_anchor := {"node": finish}
			var candidates := model_graph.candidates(start_anchor, finish_anchor)
			check(not candidates.is_empty() and candidates.size() <= 2,
				"Warehouse all named endpoints connected by bounded owner routes")
			for owner_record in candidates:
				var route := graph.route_from_record(owner_record)
				var points: PackedVector2Array = route.points
				check(points[0].is_equal_approx(graph.node_position(str(start)))
					and points[-1].is_equal_approx(graph.node_position(str(finish)))
					and route.sections.size() == owner_record.pieces.size()
					and route.weight == model_graph.route_weight(owner_record)
					and is_equal_approx(route.length, WarehouseRails.path_length(points)),
					"Warehouse projected owner route preserves anchors, sections and weights")
				var rebuilt := PackedVector2Array([points[0]])
				for piece in owner_record.pieces:
					var edge := model_graph.section(piece[0])
					var part := graph.section_points(piece[0], edge.start if piece[1] == 0 else edge.finish)
					for k in range(1, part.size()):
						rebuilt.append(part[k])
				var same_geometry := rebuilt.size() == points.size()
				if same_geometry:
					for k in range(points.size()):
						same_geometry = same_geometry and points[k].is_equal_approx(rebuilt[k])
				check(same_geometry, "Warehouse projection follows authored rail samples without shortcuts")
	# Both handlers can plan both transfer directions for every category.
	for i in range(2):
		for category in WarehousePage.Model.Inventory.CATEGORIES:
			for direction in [WarehousePage.Model.Inventory.INBOUND, WarehousePage.Model.Inventory.OUTBOUND]:
				var job := {"category": category, "direction": direction, "units": 20}
				var record := model_graph.task_plan(i, job, {"node": WarehouseRails.dock_node(i)})
				check(not record.is_empty(), "Warehouse owner finds a work route")
				if record.is_empty():
					continue
				var empty := graph.route_from_record(record.empty)
				var loaded := graph.route_from_record(record.loaded)
				check(empty.points[0].is_equal_approx(WarehousePage._dock_position(i))
					and empty.points[-1].is_equal_approx(loaded.points[0]),
					"Warehouse projected work phases meet at the owner pickup anchor")
				check(WarehouseRails.pose_at(loaded, 0.0).position.is_equal_approx(loaded.points[0])
					and WarehouseRails.pose_at(loaded, 1.0).position.is_equal_approx(loaded.points[-1]),
					"Warehouse route pose preserves exact phase endpoints")

func _test_warehouse_visual_routes() -> void:
	var graph := WarehouseRails.new()
	# Two passing vehicles on distinct parallel rails need no adjustment.
	var model_graph := WarehousePage.Model.RailGraph.new()
	var upper := graph.route_from_record(model_graph.shortest({"node": "U-RECEIVING"}, {"node": "U-DISPATCH"}))
	var lower := graph.route_from_record(model_graph.shortest({"node": "L-DISPATCH"}, {"node": "L-RECEIVING"}))
	var job := {"picked": true, "units": 10}
	var entry := {"status": "ACTIVE", "job": job, "remaining": 10, "duration": 10}
	var entries: Array = [entry, entry]
	var first: Dictionary = {"loaded": upper}
	var second: Dictionary = {"loaded": lower}
	check(WarehouseVisual.pair_clear(entries, [first, second], [{}, {}]),
		"Warehouse visual swept clearance accepts parallel passing")
	var opposing := graph.route_from_record(model_graph.shortest({"node": "U-DISPATCH"}, {"node": "U-RECEIVING"}))
	check(not WarehouseVisual.pair_clear(entries, [first, {"loaded": opposing}], [{}, {}]),
		"Warehouse visual swept clearance rejects opposing shared track")
	var options_a: Array[Dictionary] = [first]
	var options_b := WarehouseVisual.options(entry, second)
	var chosen := WarehouseVisual.choose(entries, options_a, options_b, [{}, {}])
	check(chosen.clear and chosen.plans[1] == second and chosen.attempts == 1,
		"Warehouse deterministic coordinator preserves clear owner route")
	check(chosen == WarehouseVisual.choose(entries, options_a, options_b, [{}, {}]),
		"Warehouse repeated visual search is deterministic")
	# Synthetic crossing isolates the speed adjustment algorithm from the
	# authored graph. Both straight paths have the same endpoints/timers
	# before and after the adjustment.
	var east := {"loaded": {"points": PackedVector2Array([Vector2(0, 200), Vector2(400, 200)]), "length": 400.0}}
	var south := {"loaded": {"points": PackedVector2Array([Vector2(200, 0), Vector2(200, 400)]), "length": 400.0}}
	check(not WarehouseVisual.pair_clear(entries, [east, south], [{}, {}]),
		"Warehouse simultaneous perpendicular passage conflicts without timing adjustment")
	var timed := WarehouseVisual.choose(entries, WarehouseVisual.options(entry, east),
		WarehouseVisual.options(entry, south), [{}, {}])
	check(timed.clear and timed.plans != [east, south]
		and timed.plans[0].loaded == east.loaded and timed.plans[1].loaded == south.loaded,
		"Warehouse deterministic speed adjustment resolves a crossing without changing routes")
	var blocked := {"status": "OFF"}
	var obstruction := {"position": Vector2(480, 173), "angle": 0.0}
	check(not WarehouseVisual.pair_clear([entry, blocked], [first, {}], [{}, obstruction]),
		"Warehouse swept route avoids a stationary last-known obstruction")
	var fail_options: Array[Dictionary] = [{}]
	var failed := WarehouseVisual.choose([entry, blocked], options_a, fail_options, [{}, obstruction])
	check(not failed.clear and failed.plans[0] == first,
		"Warehouse impossible visual plan returns explicit fallback without changing task")
	check(not WarehouseVisual.overlaps({"position": Vector2(480, 173), "angle": 0.0},
		{"position": Vector2(480, 194), "angle": 0.0})
		and WarehouseVisual.overlaps({"position": Vector2(480, 173), "angle": PI / 4.0},
		{"position": Vector2(480, 194), "angle": 0.0}),
		"Warehouse overlap checks full rotated footprint rather than center coincidence")
	for bias in WarehouseVisual.BIASES:
		var mapping := WarehouseVisual.curve(0.2, 0.3, bias)
		var previous := 0.3
		check(is_equal_approx(WarehouseVisual.map_progress(0.2, mapping), 0.3)
			and is_equal_approx(WarehouseVisual.map_progress(1.0, mapping), 1.0),
			"Warehouse speed remapping anchors existing position and phase endpoint")
		for i in range(21, 101):
			var at := WarehouseVisual.map_progress(float(i) / 100.0, mapping)
			check(at >= previous and at <= 1.0, "Warehouse monotone visual distance mapping")
			previous = at
	# A rack dwell is a stationary portion of the same observed custody leg.
	var dwell_entry := {"status": "ACTIVE", "job": job, "remaining": 3, "duration": 13, "transfer_dwell_seconds": 3}
	check(WarehouseVisual.pose(first, dwell_entry) == WarehouseVisual.pose(first, dwell_entry, 2.0)
		and WarehouseVisual.pose(first, dwell_entry) == WarehouseRails.pose_at(upper, 1.0),
		"Warehouse rack dwell holds position through interpolation")
	var approaching := dwell_entry.duplicate()
	approaching.remaining = 4
	check(WarehouseVisual.pose(first, approaching, 1.0) == WarehouseVisual.pose(first, dwell_entry),
		"Warehouse arrives at rack before stationary dwell")
	var rack_endpoint := WarehouseRails.pose_at(upper, 1.0)
	var crossing_end := {"loaded": {"points": PackedVector2Array([rack_endpoint.position + Vector2(0, -100), rack_endpoint.position + Vector2(0, 100)]), "length": 200.0}}
	var crossing_entry := {"status": "ACTIVE", "job": job, "remaining": 3, "duration": 3}
	check(not WarehouseVisual.pair_clear([dwell_entry, crossing_entry], [first, crossing_end], [{}, {}]),
		"Warehouse clearance planner includes stationary rack operation")
	var halfway := entry.duplicate()
	halfway.remaining = 5
	var adjusted := WarehouseVisual.adjusted(first, halfway, 0.6)
	check(WarehouseVisual.pose(adjusted, halfway) == WarehouseVisual.pose(first, halfway),
		"Warehouse future speed adjustment preserves currently displayed pose")

func _test_warehouse_motion() -> void:
	var model_graph := WarehousePage.Model.RailGraph.new()
	var graph := WarehouseRails.new()
	var partial_start := model_graph.section_anchor("CROSS-L", 5000)
	var partial := model_graph.shortest(partial_start, {"node": "DCK-02"})
	var drawn := graph.route_from_record(partial)
	check(drawn.points[0].is_equal_approx(graph.anchor_position(partial_start))
		and drawn.points[-1].is_equal_approx(graph.node_position("DCK-02")),
		"Warehouse interruption projects owner-authored partial rail record")
	var view := WarehousePage.new()
	root.add_child(view)
	view.size = Vector2(960, 440)
	var standby := {"enabled": true, "reporting": true, "status": "STANDBY", "parked": true}
	var active := {"enabled": true, "reporting": true, "status": "ACTIVE",
		"job": {"direction": "INBOUND", "category": "ELECTRICAL", "units": 20, "picked": true},
		"remaining": 1, "duration": 15}
	active["rail_work"] = model_graph.task_plan(0, active.job, {"node": "DCK-01"})
	var reading := {"reporting": true, "racks": [], "equipment": {
		"HND-01": active, "HND-02": standby, "DCK-01": standby, "DCK-02": standby}}
	view.refresh(reading, 0, 1)
	var before: Vector2 = view.last_observed_poses["HND-01"].position
	view._process(0.25)
	var middle: Vector2 = view.last_observed_poses["HND-01"].position
	check(view.is_processing() and not before.is_equal_approx(middle) and view._carriage_keys[0][1],
		"Warehouse active frame motion advances a retained glyph without changing cargo")
	view.hide()
	view._process(1.0)
	check(not view.is_processing() and view.last_observed_poses["HND-01"].position == middle,
		"Warehouse hidden motion is stopped")
	view.show()
	view._process(10.0)
	var arrived: Vector2 = view.last_observed_poses["HND-01"].position
	check(view._visual_extra == 1.0 and not view.is_processing() and view._carriage_keys[0][1],
		"Warehouse interpolation stops at one observed interval without inventing delivery")
	var returning := {"enabled": true, "reporting": true, "status": "ACTIVE", "parked": false,
		"travel": {"kind": "RETURN", "remaining": WarehousePage.RETURN_SECONDS,
			"duration": WarehousePage.RETURN_SECONDS}}
	returning["rail_travel"] = model_graph.shortest(active.rail_work.loaded.finish, {"node": "DCK-01"})
	reading.equipment["HND-01"] = returning
	view.refresh(reading, 1, 1)
	check(not view._returns[0].is_empty() and view.last_observed_poses["HND-01"].position.is_equal_approx(arrived)
		and not view._dock_engaged[0] and not view._carriage_keys[0][1],
		"Warehouse observed delivery begins authoritative empty return at destination")
	view._process(0.5)
	var on_return: Vector2 = view.last_observed_poses["HND-01"].position
	check(not on_return.is_equal_approx(arrived), "Warehouse operational return follows rails")
	var interrupted := model_graph.anchor_at(returning.rail_travel, 1, WarehousePage.RETURN_SECONDS)
	var departure := {"enabled": true, "reporting": true, "status": "ACTIVE",
		"job": {"direction": "OUTBOUND", "category": "STRUCTURAL", "units": 20, "picked": false},
		"remaining": 11, "duration": 11, "transfer_dwell_seconds": 3}
	departure["rail_work"] = model_graph.task_plan(0, departure.job, interrupted)
	reading.equipment["HND-01"] = departure
	view.refresh(reading, 2, 1)
	var interrupted_position := graph.anchor_position(interrupted)
	check(view._returns[0].is_empty() and view._task_plans[0].empty.points[0].is_equal_approx(interrupted_position)
		and view.last_observed_poses["HND-01"].position.is_equal_approx(interrupted_position),
		"Warehouse assignment interrupts return at owner-authorized partial anchor")
	var loaded := departure.duplicate(true)
	loaded.job.picked = true
	loaded.remaining = 1
	loaded.duration = 15
	loaded.transfer_dwell_seconds = 0
	reading.equipment["HND-01"] = loaded
	view.refresh(reading, 3, 0)
	var delivered_at := WarehouseRails.pose_at(view._task_plans[0].loaded, 1.0)
	var next := departure.duplicate(true)
	next.job.category = "ELECTRONIC"
	next["rail_work"] = model_graph.task_plan(0, next.job, loaded.rail_work.loaded.finish)
	reading.equipment["HND-01"] = next
	view.refresh(reading, 4, 0)
	check(view._task_plans[0].empty.points[0].is_equal_approx(delivered_at.position),
		"Warehouse consecutive job starts at observed delivery anchor")
	# No path may be fabricated for an incomplete observation.
	var missing := next.duplicate(true)
	missing.erase("rail_work")
	reading.equipment["HND-01"] = missing
	view.refresh(reading, 5, 1)
	check(not view._carriages[0].visible and view._motion_plans[0].is_empty()
		and not view.is_processing(), "Warehouse missing route does not invent a carriage path")
	missing["rail_anchor"] = next.rail_work.empty.start
	reading.equipment["HND-01"] = missing
	view.refresh(reading, 6, 1)
	check(view._carriages[0].visible and not view.is_processing()
		and view.last_observed_poses["HND-01"].position.is_equal_approx(graph.anchor_position(missing.rail_anchor)),
		"Warehouse incomplete route may show only its reported stationary anchor")
	loaded = next.duplicate(true)
	loaded.job.picked = true
	loaded.remaining = 1
	loaded.duration = 15
	loaded.transfer_dwell_seconds = 0
	reading.equipment["HND-01"] = loaded
	view.refresh(reading, 7, 0)
	returning = returning.duplicate(true)
	returning["rail_travel"] = model_graph.shortest(loaded.rail_work.loaded.finish, {"node": "DCK-01"})
	reading.equipment["HND-01"] = returning
	view.refresh(reading, 8, 0)
	check(not view._returns[0].is_empty() and not view._dock_engaged[0],
		"Warehouse dock remains retracted during operational parking")
	returning = returning.duplicate(true)
	returning.travel.remaining = 1
	reading.equipment["HND-01"] = returning
	view.refresh(reading, 13, 0)
	check(not view._returns[0].is_empty() and not view._dock_engaged[0], "Warehouse six-second return has not completed after five seconds")
	reading.equipment["HND-01"] = standby
	view.refresh(reading, 8 + WarehousePage.RETURN_SECONDS, 0)
	check(view._returns[0].is_empty() and view._dock_engaged[0]
		and view.last_observed_poses["HND-01"].position.is_equal_approx(WarehousePage._dock_position(0)),
		"Warehouse completed return engages dock only at visible park anchor")
	view.queue_free()

func _test_warehouse() -> void:
	_test_warehouse_rail_topology()
	_test_warehouse_visual_routes()
	_test_warehouse_motion()
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	var session: Session = app.station_session
	var original: State = session.state
	var initial := original.export_state()
	app._dispatch(4)
	_tap_button_signals(app._logistics_page.facility_buttons["logistics_warehouse"])
	await process_frame
	var view: WarehousePage = app._logistics_page
	check(view is WarehousePage and not view.is_processing() and not view.preview_activity,
		"Warehouse live native instrument has no frame clock")
	check(view._readings.racks.size() == 4 and view._stock_key[0][1].size() == 12
		and view._readings.racks[0].stored == 80, "Warehouse initial live occupancy")
	for texture in WarehousePage.CASSETTE_MASKS:
		check(texture.get_size() == Vector2(116, 72), "Warehouse cassette masks preserve 4x slot extent")
	var redraws := view._readout_invalidations
	var skipped := view._idle_publications_skipped
	var stamp := view._observed_second
	view.refresh(view._readings, stamp + 1, 0)
	check(view._readout_invalidations == redraws and view._idle_publications_skipped == skipped + 1
		and view.route_memory.stamp == stamp + 1 and not view.is_processing(),
		"Warehouse idle clock-only publication preserves retained drawing and observation stamp")
	view.refresh(view._readings, stamp, 0)
	var warehouse_capture := Profiler.new()
	warehouse_capture.record_navigation("warehouse", "native")
	warehouse_capture.record_frame_gap(1000)
	warehouse_capture.record_frame_gap(1000)
	warehouse_capture.record_frame_gap(2000)
	check(warehouse_capture.report().frames.graphics["warehouse.native"].gap_count == 1,
		"Warehouse has independent graphical capture bucket")
	check(WarehousePage.RACK_ART.get_size() == Vector2(760, 360), "Warehouse shared rack artwork has authored extent")
	check(WarehousePage.DOCK_ART.get_size() == Vector2(432, 264)
		and WarehousePage.DOCK_ENGAGED_ART.get_size() == WarehousePage.DOCK_ART.get_size()
		and WarehousePage.HANDLER_ART.get_size() == Vector2(160, 72), "Warehouse dock variants and vehicle artwork extents")
	var standby := {"reporting": true, "status": "STANDBY", "parked": true}
	check(WarehousePage.dock_engaged(standby, standby)
		and not WarehousePage.dock_engaged({}, standby)
		and not WarehousePage.dock_engaged(standby, {})
		and not WarehousePage.dock_engaged(standby, {"reporting": false, "status": "OFF"})
		and not WarehousePage.dock_engaged({"reporting": true, "status": "ACTIVE", "job": {"picked": false}}, standby),
		"Warehouse engaged artwork only follows known idle parking and powered dock")
	check(view._dock_engaged == [true, true], "Warehouse initial idle docks show engaged art")
	check(WarehousePage.inventory_quantity_text(view._readings.racks[0]) == "080 / 100"
		and WarehousePage.inventory_quantity_text({"available": false, "capacity": 100}) == WarehousePage.UNKNOWN + " / 100"
		and WarehousePage.inventory_quantity_text({"available": true, "stored": 0, "capacity": 100}) == "000 / 100",
		"Warehouse central inventory distinguishes exact stored stock and unavailable telemetry")
	check(WarehousePage.transfer_phase({}) == "NO DATA" and WarehousePage.transfer_phase({"reporting": true, "phase": "RETURN PREPARATION"}) == "PREPARING", "Warehouse transfer captions preserve unavailable and preparation distinctions")
	check(WarehousePage.staging_segments({"ELECTRICAL": 3, "MECHANICAL": 2}) == [[0, 0, 0], [0, 1, 0], [0, 2, 0], [0, 3, 2], [1, 0, 2]], "Mixed staging renders exact category composition without rounding occupied cells")
	check(view._readings.racks[0].inbound == 0 and view._readings.racks[0].outbound == 0 and view._readings.racks[0].emergency_reserved == 0, "Warehouse initial inventory separates commitments and emergency reservations")
	for i in range(2):
		var transfer: Rect2 = WarehousePage.TRANSFER_PANELS[i]
		check(not transfer.intersects(WarehousePage.STATIONS[i]) and transfer.end.y < WarehousePage.RAIL_Y[0] and not transfer.intersects(WarehousePage.DOCK_RECTS[i]), "Warehouse transfer registers clear physical assemblies and rails")
		var panel: Rect2 = WarehousePage.PANELS[i]
		check(not panel.intersects(WarehousePage.INVENTORY_PANEL)
			and WarehousePage.HANDLER_CONTROL.size == WarehousePage.DOCK_CONTROL.size
			and not WarehousePage.HANDLER_CONTROL.intersects(WarehousePage.DOCK_CONTROL)
			and panel.encloses(view._hits["command:" + WarehousePage.Model.Inventory.HANDLERS[i]])
			and panel.encloses(view._hits["command:" + WarehousePage.Model.DOCKS[i]]),
			"Warehouse compact handler controls remain inside independent panels")
	for i in range(2):
		var dock_art := WarehousePage.dock_art_rect(i)
		var bay := WarehousePage.dock_bay_rect(i)
		var parked: Dictionary = view.last_observed_poses[WarehousePage.Model.Inventory.HANDLERS[i]]
		var bounds := WarehousePage.carriage_bounds(parked.position, parked.angle)
		check(parked.position == dock_art.position + Vector2(54, 26),
			"Warehouse parking anchor aligns handler service pads with tool slide")
		check(WarehousePage.DOCK_RECTS[i].encloses(dock_art) and dock_art.encloses(bay)
			and bay.encloses(bounds) and is_equal_approx(absf(parked.angle), PI * 0.5),
			"Warehouse parked handler aligns with vertical bay and clears rear machinery")
		check(WarehousePage.carriage_bounds(Vector2.ZERO, 0.0) == WarehousePage.CAR_RECT
			and WarehousePage.CAR_RECT.encloses(WarehousePage.CAR_CARGO_RECT),
			"Warehouse vehicle hit bounds and cargo cradle share art coordinates")
		check(is_equal_approx(absf(view._carriages[i].rotation), PI * 0.5)
			and view._hits[WarehousePage.Model.Inventory.HANDLERS[i]].encloses(bounds),
			"Warehouse parked art and native hit geometry follow actual displayed pose")
		var spur := WarehousePage.dock_spur(i)
		var cross := WarehousePage.crossover(i)
		check(spur[0] == WarehousePage._dock_position(i) and spur[1] == dock_art.position + Vector2(54, 0)
			and spur[-1].y == WarehousePage.RAIL_Y[1]
			and cross[0].y == WarehousePage.RAIL_Y[1] and cross[-1].y == WarehousePage.RAIL_Y[0],
			"Warehouse both dock leads join lower rail and crossover joins upper")
		var source := Vector2(375, WarehousePage.RAIL_Y[i])
		var model_graph := WarehousePage.Model.RailGraph.new()
		var record := model_graph.shortest({"node": WarehouseRails.dock_node(i)}, {"node": WarehouseRails.rail_node(i, "RACK-W")})
		var path: PackedVector2Array = view._rail_topology.route_from_record(record).points
		check(path[0].is_equal_approx(spur[0]) and path[-1].is_equal_approx(source) and spur[-1] in path,
			"Warehouse positioning uses shared dock path")
		if i == 0:
			check(cross[0] in path and cross[-1] in path, "Warehouse upper carriage follows crossover")
		check(WarehouseRails.point_along(path, 0.0).is_equal_approx(path[0])
			and WarehouseRails.point_along(path, WarehouseRails.path_length(path)).is_equal_approx(source),
			"Warehouse route interpolation endpoints")
	for i in range(4):
		var art := WarehousePage.rack_art_rect(i)
		var label := WarehousePage.rack_label_rect(i)
		var rack: Rect2 = WarehousePage.RACKS[i]
		check(rack.encloses(art) and rack.encloses(label) and not art.intersects(label),
			"Warehouse rack and outer label strip remain in disjoint equipment regions")
		check(label.end.y <= art.position.y if i < 2 else label.position.y >= art.end.y,
			"Warehouse label strip is away from the rail-facing rack edge")
		var gauge := WarehousePage.rack_gauge_rect(i)
		check(label.encloses(gauge) and not art.intersects(gauge)
			and gauge.get_center().y == label.get_center().y,
			"Warehouse stock gauge fits centered label strip away from rails")
		check(rack.size == Vector2(190, 113) and art.size == Vector2(190, 90)
			and (rack.end.y == 161.0 if i < 2 else rack.position.y == 207.0),
			"Warehouse three-tier frames keep the existing rail-facing edges")
		check(view._hits[WarehousePage.Model.RACK_IDS[i]] == rack,
			"Warehouse rack hit bounds match the restored full-height frame")
		for slot in range(WarehousePage.RACK_SLOT_COUNT):
			var cell := WarehousePage.slot_rect(i, slot)
			var row := floori(float(slot) / float(WarehousePage.RACK_SLOT_COLUMNS))
			check(art.encloses(cell) and not cell.intersects(label) and cell.size == Vector2(29, 18),
				"Warehouse cargo overlay lies within rack scaffold and outside label")
			check(is_equal_approx(cell.end.y - art.position.y, 27.0 + row * 24.0),
				"Warehouse cassette feet seat on the authored shelf plane")
		var name_width := Palettes.technical_font().get_string_size(WarehousePage.Model.Inventory.CATEGORIES[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		check(label.position.x + 9.0 + name_width + 3.0 <= gauge.position.x,
			"Warehouse full category and gauge fit separated label columns")
		var full := WarehousePage.occupied_slots(100, 100, i)
		var less := WarehousePage.occupied_slots(40, 100, i)
		var middle := WarehousePage.occupied_slots(80, 100, i)
		check(full.size() == 15 and less.size() == 6 and middle.size() == 12
			and middle == WarehousePage.occupied_slots(80, 100, i), "Warehouse deterministic rack occupancy")
		var previous: Array = []
		for quantity in range(101):
			var cells := WarehousePage.occupied_slots(quantity, 100, i)
			check(cells.size() == roundi(15.0 * float(quantity) / 100.0),
				"Warehouse occupancy matches quantity at every stock level")
			for slot in previous:
				check(slot in cells, "Warehouse depletion is monotonic by slot")
			previous = cells
	check(is_equal_approx(WarehousePage.rack_stock_fraction({"available": true, "stored": 80, "capacity": 100}), 0.8)
		and WarehousePage.rack_stock_fraction({"available": true, "stored": 0, "capacity": 100}) == 0.0
		and WarehousePage.rack_stock_fraction({"available": true, "stored": 100, "capacity": 100}) == 1.0,
		"Warehouse stock gauge uses exact quantity ratio, not rounded graphic occupancy")
	check(WarehousePage.rack_stock_fraction({"available": false, "capacity": 100}) < 0.0
		and WarehousePage.rack_stock_fraction({"available": true, "capacity": 100}) < 0.0,
		"Warehouse gauge distinguishes unavailable and missing readings from zero")
	_tap_button_signals(view.hit_buttons["STG-01"])
	check(view.selected_id == "STG-01", "Warehouse selectable rack")
	var control: Button = view.hit_buttons["command:HND-01"]
	control.pressed.emit()
	check(original.export_state() == initial, "Warehouse rejects uncaptured control release")
	control.button_down.emit()
	view.hide()
	view.show()
	control.button_up.emit()
	control.pressed.emit()
	check(original.export_state() == initial, "Warehouse hidden control invalidates press")
	var parked_position := view._carriages[0].position
	_tap_button_signals(control)
	check(view._dock_engaged == [false, true], "Warehouse disabled handler retracts only its observed dock art")
	check(view._carriages[0].visible and view._carriages[0].position == parked_position
		and view._carriage_keys[0] == [true, false, "OFF"]
		and view.hit_buttons["HND-01"].visible,
		"Warehouse deliberately disabled parked handler retains red last-known glyph")
	check(original.electrical.consumer_reading("HND-01").requested_kw == 0.0
		and original.electrical.consumer_reading("DCK-01").requested_kw == 0.5,
		"Warehouse handler control leaves dock supply independent")
	_tap_button_signals(control)
	check(original.warehouse.export_state() == initial.warehouse, "Warehouse independent enable/disable returns owner to baseline")
	check(view._dock_engaged == [true, true], "Warehouse restored idle handler re-engages its dock art")
	# Parked handlers have a nested physical hit region as well as a stable
	# panel target. The outer dock remains independently selectable.
	app._set_maintenance_mode(true)
	var parked_overlay = view._maintenance
	var parked_snapshot := original.export_state()
	for index in range(2):
		var origin: Vector2 = parked_overlay.get_global_rect().position + parked_overlay._origin()
		var scale: float = parked_overlay._factor()
		var handler: String = WarehousePage.Model.Inventory.HANDLERS[index]
		var dock: String = WarehousePage.Model.DOCKS[index]
		_comms_click(origin + WarehousePage.dock_bay_rect(index).get_center() * scale)
		check(parked_overlay.selected_target == handler and parked_overlay.selected_key == "panel:" + handler, "Parked handler artwork selects canonical handler target")
		parked_overlay.close_popup()
		_comms_click(origin + (WarehousePage.dock_art_rect(index).position + Vector2(10, 26)) * scale)
		check(parked_overlay.selected_target == dock, "Exposed dock body selects dock rather than nested handler")
		parked_overlay.close_popup()
	check(original.export_state() == parked_snapshot, "Parked handler/dock selections do not mutate simulation")
	app._set_maintenance_mode(false)
	# Preserve the original live station through the existing test-session boundary.
	var before_test := original.export_state()
	app._dispatch(7)
	app._open_debug_view()
	check(_start_debug_scenario(app, "WAREHOUSE") and app.page == "logistics_warehouse",
		"Warehouse developer preset opens live instrument")
	view = app._logistics_page
	await process_frame
	check(session.logistics_debug_preset() == "warehouse" and session.state != original
		and app.shell.time_status.text.begins_with("TEST / "), "Warehouse test is isolated and marked")
	check(view._dock_engaged == [false, false], "Warehouse assigned work retracts both dock variants before departure")
	var h1 := view._carriages[0]
	var h2 := view._carriages[1]
	var start := h1.position
	var initial_plans := view._task_plans.duplicate(true)
	check(not initial_plans[0].is_empty() and not initial_plans[1].is_empty(),
		"Warehouse retains complete phase plans on observed assignment")
	for i in range(2):
		var reading: Dictionary = view._readings.equipment[WarehousePage.Model.Inventory.HANDLERS[i]]
		check(initial_plans[i].empty.sections == view._rail_topology.route_from_record(reading.rail_work.empty).sections
			and initial_plans[i].loaded.sections == view._rail_topology.route_from_record(reading.rail_work.loaded).sections,
			"Warehouse actual view uses owner-authorized section sequence")
	check(view._readings.equipment["HND-01"].job.direction == "INBOUND"
		and view._readings.equipment["HND-02"].job.direction == "OUTBOUND",
		"Warehouse test runs actual concurrent directions")
	session.advance(8.0)
	check(view._carriages[0] == h1 and view._carriages[1] == h2 and h1.position != start
		and not view._readings.equipment["HND-01"].job.picked
		and not view._readings.equipment["HND-02"].job.picked
		and view._readings.equipment["HND-01"].phase == "RCV LOAD"
		and view._readings.equipment["HND-02"].phase == "RACK LOAD", "Warehouse retained glyphs reach receiving and rack loading endpoints")
	var rack_pose := h2.position
	var receiving_pose := h1.position
	session.advance(1.0)
	check(h1.position == receiving_pose and not view._readings.equipment["HND-01"].job.picked,
		"Warehouse receiving loading holds handler stationary")
	session.advance(1.0)
	check(h1.position == receiving_pose and view._readings.equipment["HND-01"].job.picked
		and h2.position == rack_pose and not view._readings.equipment["HND-02"].job.picked,
		"Warehouse receiving pickup after two seconds; rack loading remains stationary")
	session.advance(1.0)
	check(view._readings.equipment["HND-02"].job.picked and h2.position == rack_pose,
		"Warehouse rack pickup completes after three seconds at the same endpoint")
	check(is_zero_approx(h1.rotation) and is_zero_approx(h2.rotation),
		"Warehouse loaded carriages align to their through rails")
	check(view._task_plans == initial_plans, "Warehouse unchanged observed job retains both phase routes across pickup")
	var pos := h1.position
	_tap_button_signals(view.hit_buttons["command:HND-01"])
	check(h1.visible and h1.position == pos and view._carriage_keys[0][1]
		and view._readings.equipment["HND-01"].shutdown_pending
		and view._readings.equipment["HND-01"].job.picked
		and session.state.electrical.consumer_reading("HND-01").requested_kw == 5.0,
		"Warehouse shutdown request retains active loaded pose, power and cargo")
	app._render()
	await process_frame
	view = app._logistics_page
	h1 = view._carriages[0]
	h2 = view._carriages[1]
	check(h1.visible and h1.position == pos and view._carriage_keys[0][1]
		and view._readings.equipment["HND-01"].shutdown_pending,
		"Warehouse shutdown intent and loaded position survive station-scoped page rebuild")
	_tap_button_signals(view.hit_buttons["command:HND-01"])
	check(h1.visible and h1.position == pos and view._carriage_keys[0][1]
		and not view._readings.equipment["HND-01"].shutdown_pending,
		"Warehouse cancellation restores ordinary operation at unchanged pose")
	var captured := session.state.export_state()
	view._process(99.0)
	check(h1.position == pos and session.state.export_state() == captured,
		"Warehouse presentation cannot advance physical work")
	check(session.state.electrical.set_connected("FDR-03", false), "Warehouse blackout fixture")
	session.state.refresh_communications_power()
	app._refresh_overview()
	check(not view._readings.reporting and not view._readings.racks[0].has("stored")
		and not h1.visible and not h2.visible and not view._stock_key[0][0]
		and view._dock_engaged == [false, false],
		"Warehouse outage hides unknown stock and carriage telemetry")
	check(session.state.electrical.set_connected("FDR-03", true), "Warehouse restore feeder")
	session.state.refresh_communications_power()
	app._refresh_overview()
	check(h1.visible and h2.visible and h1.position == pos, "Warehouse restored reporting reconstructs retained cargo position")
	for palette in Palettes.IDS:
		app.preferences.palette = palette
		app._render()
		await process_frame
		view = app._logistics_page
		check(view.palette_id == palette and view._readings == session.state.warehouse_readings(),
			"Warehouse palette and reentry retain observed state")
		for button in view.hit_buttons.values():
			if button.visible:
				check(view.get_global_rect().grow(1.0).encloses(button.get_global_rect()),
					"Warehouse hit control remains in workspace")
	# Finish the current healthy task before isolating at its dock.
	_tap_button_signals(view.hit_buttons["command:HND-01"])
	var finishing: Dictionary = session.state.warehouse_readings().equipment["HND-01"]
	session.advance(float(finishing.remaining))
	var parking: Dictionary = view._readings.equipment["HND-01"]
	check(parking.shutdown_pending and parking.travel.kind == "RETURN" and parking.travel.remaining == WarehousePage.RETURN_SECONDS
		and not view._dock_engaged[0], "Warehouse active shutdown transitions to observed return")
	session.advance(float(WarehousePage.RETURN_SECONDS - 1))
	check(view._readings.equipment["HND-01"].shutdown_pending and not view._dock_engaged[0],
		"Warehouse return cannot isolate or engage dock prematurely")
	session.advance(1.0)
	check(view._readings.equipment["HND-01"].status == "OFF" and view._readings.equipment["HND-01"].parked
		and view._carriage_keys[0] == [true, false, "OFF"]
		and view.last_observed_poses.get("HND-01", {}).get("position") == WarehousePage._dock_position(0),
		"Warehouse completed shutdown displays parked OFF handler")
	app._dispatch(7)
	app._open_debug_view()
	check(_press_config_button(app, "END TEST") and session.state == original
		and original.export_state() == before_test, "Warehouse end test restores exact original station")
	check(_start_debug_scenario(app, "WAREHOUSE LOOP") and app.page == "logistics_warehouse",
		"Warehouse continuous traversal preview opens from DEBUG")
	await process_frame
	view = app._logistics_page
	check(view.traversal_preview and session.logistics_debug_preset() == "warehouse_loop"
		and session.state != original and app.shell.time_status.text.begins_with("TEST / "),
		"Warehouse loop is explicitly labeled and isolated")
	var driver := session._warehouse_traversal_preview
	var saw_loaded := false
	var saw_return := false
	var saw_concurrent := false
	var saw_restart := false
	var loop_visible := true
	for i in range(220):
		view.refresh(view._readings, view._observed_second, 1)
		for frame in range(4):
			view._process(0.25)
			loop_visible = loop_visible and view._carriages[0].visible and view._carriages[1].visible
		session.advance(1.0)
		loop_visible = loop_visible and view._carriages[0].visible and view._carriages[1].visible
		var jobs := 0
		for handler in WarehousePage.Model.Inventory.HANDLERS:
			var observed: Dictionary = view._readings.equipment[handler]
			var job: Dictionary = observed.get("job", {})
			if not job.is_empty():
				jobs += 1
				saw_loaded = saw_loaded or job.get("picked", false)
		saw_concurrent = saw_concurrent or jobs == 2
		saw_return = saw_return or not view._returns[0].is_empty() or not view._returns[1].is_empty()
		saw_restart = saw_restart or (driver.completed_cycles >= 1 and jobs > 0)
		if driver.completed_cycles >= 2:
			break
	check(saw_loaded and saw_concurrent and saw_return and saw_restart and driver.completed_cycles >= 2,
		"Warehouse loop exercises concurrent real tasks, parking and repeated cycles")
	check(loop_visible, "Warehouse loop represents both reporting handlers at publications and interpolated frames")
	var warehouse_snapshot := session.state.warehouse.export_state()
	check(warehouse_snapshot.inventory.stored == {"ELECTRICAL": 80, "ELECTRONIC": 80, "MECHANICAL": 80, "STRUCTURAL": 80}
		and warehouse_snapshot.inventory.handlers.is_empty() and warehouse_snapshot.timers.is_empty(),
		"Warehouse paired traversal cycles conserve balanced stock through real accepted handoffs")
	app._dispatch(7)
	app._open_debug_view()
	check(_start_debug_scenario(app, "WAREHOUSE LOOP") and session._warehouse_traversal_preview != driver
		and session._warehouse_traversal_preview.completed_cycles == 0,
		"Warehouse loop restart resets workload rather than modifying suspended station")
	app._dispatch(7)
	app._open_debug_view()
	check(_press_config_button(app, "END TEST") and session._warehouse_traversal_preview == null
		and session.state == original and original.export_state() == before_test,
		"Warehouse loop off restores exact original station and retires driver")
	check(_start_debug_scenario(app, "WAREHOUSE RECOVERY") and app.page == "logistics_warehouse",
		"Warehouse recovery opens isolated debug station")
	await process_frame
	view = app._logistics_page
	var recovery: Dictionary = view._readings.equipment["HND-01"]
	var recovery_dock: Dictionary = view._readings.equipment["DCK-01"]
	check(recovery.travel.kind == "RETRIEVE" and recovery.dock_tracking and not recovery.reporting
		and recovery_dock.maintenance.phase == "RETRIEVE" and not view._dock_engaged[0],
		"Warehouse independent observed retrieval does not invent cargo or dock engagement")
	check(view._carriage_status(0, recovery) == "FAULT" and view._carriage_keys[0][2] == "FAULT",
		"Warehouse live dock-tracked fault overrides retrieval activity tint")
	# Use an isolated view with a single tracked handler to exercise loss of
	# observation; then deliberately coincide two tracked poses to test the
	# compact marker independently of ordinary route planning.
	var tracking_view := WarehousePage.new()
	root.add_child(tracking_view)
	tracking_view.size = Vector2(960, 440)
	var tracked: Dictionary = view._readings.duplicate(true)
	tracked.equipment["HND-02"] = {"enabled": true, "reporting": false, "status": "UNAVAILABLE"}
	tracking_view.refresh(tracked, 0, 1)
	check(tracking_view._carriage_keys[0] == [true, false, "FAULT"], "Warehouse fault glyph is live without cargo telemetry")
	check(tracking_view._handler_fault_labels[0].visible and tracking_view.is_processing()
		and is_equal_approx(WarehousePage.fault_pulse_alpha(0.0), 1.0)
		and is_equal_approx(WarehousePage.fault_pulse_alpha(WarehousePage.FAULT_PULSE_SECONDS * 0.5), WarehousePage.FAULT_PULSE_MIN),
		"Warehouse retained fault text pulses between readable limits")
	var last_pose: Dictionary = tracking_view.last_observed_poses["HND-01"].duplicate()
	var lost := tracked.duplicate(true)
	lost.equipment["HND-01"] = {"enabled": true, "reporting": false, "status": "UNAVAILABLE"}
	lost.equipment["DCK-01"] = {"enabled": false, "reporting": false, "status": "OFF"}
	tracking_view.refresh(lost, 1, 1)
	tracking_view._process(0.9)
	check(tracking_view._carriage_keys[0] == [true, false, "LAST POSITION"]
		and tracking_view.last_observed_poses["HND-01"] == last_pose
		and not tracking_view._handler_fault_labels[0].visible
		and not tracking_view.is_processing(), "Warehouse stale fault glyph remains frozen and grey without invented data")
	var rebuilt := WarehousePage.new()
	rebuilt.last_observed_poses = tracking_view.last_observed_poses
	rebuilt.route_memory = tracking_view.route_memory
	root.add_child(rebuilt)
	rebuilt.size = Vector2(960, 440)
	rebuilt.refresh(lost, 2, 1)
	check(rebuilt._carriage_keys[0] == [true, false, "LAST POSITION"]
		and rebuilt.last_observed_poses["HND-01"] == last_pose, "Warehouse stale fault evidence survives workspace rebuild")
	rebuilt.refresh(tracked, 3, 1)
	check(rebuilt._carriage_keys[0] == [true, false, "FAULT"], "Warehouse restored dock tracking returns live red fault glyph")
	var coincident := tracked.duplicate(true)
	coincident.equipment["HND-01"].status = "BLOCKED"
	coincident.equipment["HND-02"] = coincident.equipment["HND-01"].duplicate(true)
	var overlap_view := WarehousePage.new()
	root.add_child(overlap_view)
	overlap_view.size = Vector2(960, 440)
	overlap_view.refresh(coincident, 0, 1)
	check(overlap_view._position_limited == [false, true]
		and overlap_view._carriages[0].visible and overlap_view._carriages[1].visible
		and overlap_view._handler_fault_labels[0].visible and overlap_view._handler_fault_labels[1].visible
		and overlap_view.last_observed_poses["HND-01"] == overlap_view.last_observed_poses["HND-02"]
		and not overlap_view._hits["HND-01"].intersects(overlap_view._hits["HND-02"])
		and overlap_view.hit_buttons["HND-02"].visible,
		"Warehouse coincident fault poses retain both identities, true anchors, pulse labels and separate hits")
	var compact_lost := coincident.duplicate(true)
	compact_lost.equipment["HND-02"] = {"enabled": true, "reporting": false, "status": "UNAVAILABLE"}
	overlap_view.refresh(compact_lost, 1, 1)
	check(overlap_view._carriage_keys[1] == [true, false, "LAST POSITION"]
		and overlap_view.last_observed_poses["HND-02"] == overlap_view.last_observed_poses["HND-01"]
		and not overlap_view._handler_fault_labels[1].visible,
		"Warehouse compact marker retains real last position, not offset callout location")
	compact_lost.equipment["HND-02"] = {"enabled": true, "reporting": true, "status": "STANDBY", "parked": true}
	overlap_view.refresh(compact_lost, 2, 1)
	check(overlap_view._position_limited == [false, false]
		and overlap_view._carriages[1].visible and overlap_view._marker_offsets[1] == Vector2.ZERO,
		"Warehouse separated observations immediately restore full carriage artwork")
	overlap_view.queue_free()
	tracking_view.queue_free()
	rebuilt.queue_free()
	var dock_before: Dictionary = session.state.warehouse.export_state()
	_tap_button_signals(view.hit_buttons["command:DCK-01"])
	session.advance(2.0)
	check(session.state.warehouse.export_state().parking["HND-01"] == dock_before.parking["HND-01"]
		and not view._readings.equipment["HND-01"].get("dock_tracking", false),
		"Warehouse actual dock isolation freezes retrieval and removes live tracking")
	_tap_button_signals(view.hit_buttons["command:DCK-01"])
	check(view._carriage_status(0, view._readings.equipment["HND-01"]) == "FAULT",
		"Warehouse actual restored dock supply resumes fault indication")
	session.advance(float(WarehousePage.Model.RETRIEVAL_SECONDS))
	check(view._readings.equipment["HND-01"].parked and view._dock_engaged[0]
		and view._readings.equipment["DCK-01"].maintenance.phase == "INSPECT",
		"Warehouse retrieval arrival enables dock inspection")
	session.advance(float(WarehousePage.Model.LOCAL_INSPECTION_SECONDS + WarehousePage.Model.LOCAL_REPAIR_SECONDS))
	check(view._readings.equipment["HND-01"].travel.kind == "REDEPLOY" and not view._dock_engaged[0],
		"Warehouse repaired handler begins authoritative redeployment")
	check(view._carriage_status(0, view._readings.equipment["HND-01"]) == "ACTIVE"
		and not view.route_memory["HND-01"].fault_tracked, "Warehouse restored primary telemetry retires stale fault evidence")
	app._dispatch(7)
	app._open_debug_view()
	check(_press_config_button(app, "END TEST") and session.state == original and original.export_state() == before_test,
		"Warehouse recovery debug restores original station exactly")
	check(_start_debug_scenario(app, "ESCALATION") and app.page == "logistics_warehouse",
		"Warehouse double-fault escalation preview opens")
	await process_frame
	view = app._logistics_page
	check(WarehousePage.dock_fault_caption(view._readings.equipment["DCK-01"]) == "[SERVICE FAULT]"
		and WarehousePage.dock_fault_caption(view._readings.equipment["DCK-02"]).is_empty(),
		"Warehouse powered failed dock reports explicit service fault")
	check(view._dock_fault_labels[0].visible and not view._dock_fault_labels[1].visible and view.is_processing(),
		"Warehouse confirmed stationary dock fault activates retained label pulse")
	var pulse_start: float = view._dock_fault_labels[0].self_modulate.a
	view._process(WarehousePage.FAULT_PULSE_SECONDS * 0.5)
	check(not is_equal_approx(view._dock_fault_labels[0].self_modulate.a, pulse_start)
		and view._dock_fault_labels[0].self_modulate.a >= WarehousePage.FAULT_PULSE_MIN - 0.001
		and view._dock_layers[0].self_modulate.a == 1.0,
		"Warehouse pulse changes only label opacity, never the dock artwork")
	if view._handler_fault_labels[0].visible:
		check(is_equal_approx(view._handler_fault_labels[0].self_modulate.a, view._dock_fault_labels[0].self_modulate.a),
			"Warehouse handler and dock fault pulses share one phase")
	_tap_button_signals(view.hit_buttons["command:DCK-01"])
	check(WarehousePage.dock_fault_caption(view._readings.equipment["DCK-01"]).is_empty()
		and not view._dock_fault_labels[0].visible,
		"Warehouse isolated dock does not claim live service fault")
	_tap_button_signals(view.hit_buttons["command:DCK-01"])
	check(WarehousePage.dock_fault_caption(view._readings.equipment["DCK-01"]) == "[SERVICE FAULT]",
		"Warehouse restored dock telemetry confirms service fault again")
	app._set_maintenance_mode(true)
	check(view.maintenance_active() and view._maintenance._zones.size() == 10
		and not view.can_command("disable", "DCK-01"), "Warehouse maintenance mode offers ten stable targets without operation fallthrough")
	check(view.open_maintenance_target("DCK-01"), "Warehouse maintenance opens failed dock")
	var dock_overlay = view._maintenance
	check(dock_overlay.action_available("INSPECT", "DCK-01") and not dock_overlay.action_available("REPAIR", "DCK-01"),
		"Warehouse dock popup exposes actual diagnosis-gated servicing")
	dock_overlay.service_requested.emit("INSPECT", "DCK-01")
	check(dock_overlay._service_feedback.get("accepted", false), "Warehouse shared popup dispatches real inspection")
	session.advance(40.0)
	check(dock_overlay.action_available("REPAIR", "DCK-01"), "Warehouse shared popup updates after physical inspection receipt")
	dock_overlay.service_requested.emit("REPAIR", "DCK-01")
	check(dock_overlay._service_feedback.get("accepted", false), "Warehouse shared popup dispatches real repair")
	session.advance(40.0)
	check(view._readings.equipment["DCK-01"].maintenance.phase == "RETRIEVE"
		and WarehousePage.dock_fault_caption(view._readings.equipment["DCK-01"]).is_empty()
		and not dock_overlay.action_available("REPAIR", "DCK-01"),
		"Warehouse actual dock repair restores local retrieval and excludes duplicate dispatch")
	app._set_maintenance_mode(false)
	check(not view.maintenance_active() and view.can_command("disable", "DCK-01"),
		"Warehouse normal controls restored on maintenance exit")
	app._dispatch(7)
	app._open_debug_view()
	check(_press_config_button(app, "END TEST") and session.state == original and original.export_state() == before_test,
		"Warehouse escalation preview restores exact original station")
	check(_start_debug_scenario(app, "REROUTE") and app.page == "logistics_warehouse",
		"Warehouse reroute fixture opens from DEBUG")
	await process_frame
	view = app._logistics_page
	check(not view._obstruction_key.is_empty()
		and view._readings.equipment["HND-02"].get("rail_blocked", false) == false
		and view._readings.equipment["HND-02"].job.direction == "INBOUND",
		"Warehouse confirmed obstruction and alternate active route")
	check({"node": "L-SW-L"} in view._obstruction_key
		and "CROSS-R" in view._task_plans[1].empty.sections
		and "CROSS-L" not in view._task_plans[1].empty.sections,
		"Warehouse actual display marks fouled switch and uses right crossover")
	var reroute_visible := true
	for second in range(60):
		view.refresh(view._readings, view._observed_second, 1)
		for frame in range(4):
			view._process(0.25)
			reroute_visible = reroute_visible and view._carriages[0].visible and view._carriages[1].visible
		session.advance(1.0)
		reroute_visible = reroute_visible and view._carriages[0].visible and view._carriages[1].visible
	check(reroute_visible and session.state.warehouse.export_state().inventory.stored["ELECTRICAL"] == 100,
		"Warehouse reroute stays visible throughout movement and delivers batch")
	app._dispatch(7)
	app._open_debug_view()
	check(_start_debug_scenario(app, "CUT-OFF") and app.page == "logistics_warehouse",
		"Warehouse cut-off fixture opens from DEBUG")
	await process_frame
	view = app._logistics_page
	check(not view._obstruction_key.is_empty()
		and view._readings.equipment["HND-01"].get("rail_blocked", false)
		and view._readings.equipment["HND-01"].requested_kw == 1.0,
		"Warehouse cut-off displays confirmed rail obstruction and blocked standby")
	var parked_anchor: Dictionary = view._readings.equipment["HND-01"].rail_anchor.duplicate()
	session.advance(3.0)
	check(view._readings.equipment["HND-01"].rail_anchor == parked_anchor,
		"Warehouse rail blockage freezes healthy carriage position")
	_tap_button_signals(view.hit_buttons["command:DCK-02"])
	check(view._obstruction_key.is_empty() and view._readings.equipment["HND-01"].rail_blocked,
		"Warehouse dock telemetry loss hides location, not actual rail constraint")
	_tap_button_signals(view.hit_buttons["command:DCK-02"])
	check(not view._obstruction_key.is_empty(),
		"Warehouse restored dock telemetry reacquires obstruction")
	app._dispatch(7)
	app._open_debug_view()
	check(_press_config_button(app, "END TEST") and session.state == original and original.export_state() == before_test,
		"Warehouse rail fixtures restore original station exactly")
	app._dispatch(7)
	app._open_debug_view()
	check(_start_debug_scenario(app, "DUAL RECOVERY") and app.page == "logistics_warehouse",
		"Warehouse dual recovery opens isolated fixture")
	await process_frame
	view = app._logistics_page
	check(view._readings.equipment["HND-02"].get("rail_blocked", false)
		and view._readings.equipment["DCK-02"].maintenance.phase == "RAIL BLOCKED"
		and view._readings.equipment["DCK-02"].requested_kw == 0.5,
		"Warehouse blocked recovery is visible from independently supplied dock")
	check(not view._carriages[0].visible and view._carriages[1].visible
		and not view.last_observed_poses.has("HND-01"),
		"Warehouse initial isolated dock cannot invent an unobserved failed handler position")
	_tap_button_signals(view.hit_buttons["command:DCK-01"])
	session.advance(1.0)
	check(view._readings.equipment["HND-01"].travel.remaining == WarehousePage.Model.RETRIEVAL_SECONDS - 1
		and view._readings.equipment["HND-02"].travel.remaining == WarehousePage.Model.RETRIEVAL_SECONDS,
		"Warehouse clearing retrieval advances without premature second recovery")
	var dual_visible := view._carriages[0].visible and view._carriages[1].visible
	for second in range(180):
		view.refresh(view._readings, view._observed_second, 1)
		for frame in range(4):
			view._process(0.25)
			dual_visible = dual_visible and view._carriages[0].visible and view._carriages[1].visible
		session.advance(1.0)
		dual_visible = dual_visible and view._carriages[0].visible and view._carriages[1].visible
	check(dual_visible, "Warehouse both tracked handlers stay represented throughout dual recovery")
	check(not session.state.warehouse.export_state().faults["HND-01"] and not session.state.warehouse.export_state().faults["HND-02"]
		and view._obstruction_key.is_empty(),
		"Warehouse both recovery faults and obstruction annotations clear")
	app._dispatch(7)
	app._open_debug_view()
	check(_press_config_button(app, "END TEST") and session.state == original and original.export_state() == before_test,
		"Warehouse dual recovery restores original station exactly")
	# Both material presets must pass the real DEBUG action gate, not
	# merely a direct StationSession fixture call.
	var handler_started: bool = _start_debug_scenario(app, "HANDLER PARTS") and app.page == WarehousePage.SERVICE and session.logistics_debug_preset() == "handler_material_recovery" and session.state != original
	check(handler_started, "HANDLER PARTS button opens isolated live warehouse")
	if handler_started:
		await process_frame
		var handler_fixture: Dictionary = session.state.warehouse.export_state()
		check(handler_fixture.replacement_required and handler_fixture.faults["HND-01"] and handler_fixture.faults["DSP-01"] and handler_fixture.faults["STG-03"] and handler_fixture.enabled["DSP-01"] and handler_fixture.accessible["MECHANICAL"], "HANDLER PARTS launches repairable physical faults without availability overrides")
		check(app.shell.time_status.text.begins_with("TEST / ") and not session.is_config_paused(), "HANDLER PARTS resumes with global test marker")
		session.advance(float(WarehousePage.Model.LOCAL_INSPECTION_SECONDS))
		view = app._logistics_page
		app._set_maintenance_mode(true)
		var handler_overlay = view._maintenance
		var handler_point: Vector2 = handler_overlay.get_global_rect().position + handler_overlay._origin() + WarehousePage.dock_bay_rect(0).get_center() * handler_overlay._factor()
		_comms_click(handler_point)
		check(handler_overlay.selected_target == "HND-01" and handler_overlay.action_available("EMERGENCY", "HND-01"), "Parked failed handler can be selected and emergency delivery authorized")
		app._set_maintenance_mode(false)
		app._dispatch(7)
		app._open_debug_view()
		check(_press_config_button(app, "END TEST") and session.state == original and original.export_state() == before_test, "HANDLER PARTS restores suspended station")
	var depot_started: bool = _start_debug_scenario(app, "DEPOT PARTS") and app.page == WarehousePage.SERVICE and session.logistics_debug_preset() == "handler_depot_recovery" and session.state != original
	check(depot_started, "DEPOT PARTS button opens isolated depot fallback fixture")
	if depot_started:
		var depot_fixture: Dictionary = session.state.warehouse.export_state()
		check(session.state.warehouse.reclamation_capacity_inputs().stored["MECHANICAL"] == 0 and depot_fixture.faults["RCV-01"] and depot_fixture.faults["DSP-01"] and depot_fixture.faults["STG-03"] and depot_fixture.enabled["RCV-01"] and depot_fixture.enabled["DSP-01"] and depot_fixture.accessible["MECHANICAL"], "Depot fixture starts with empty rack and repairable receiving, dispatch and rack faults")
		check(session.state.logistics_material_reading().get("operational", false), "Depot fixture does not permanently disable MAT-01")
		app._dispatch(7)
		app._open_debug_view()
		check(_press_config_button(app, "END TEST") and session.state == original and original.export_state() == before_test, "DEPOT PARTS restores suspended station")
	var material_started: bool = _start_debug_scenario(app, "MAT. TRANSFER") and app.page == ServiceCenterPage.SERVICE and session.logistics_debug_preset() == "material_fulfillment" and session.state != original
	check(material_started, "MAT. TRANSFER button opens isolated live material instrument")
	if material_started:
		await process_frame
		check(session.state.material_order.has_order() and not session.state.material_order.is_repair_order() and not session.is_config_paused(), "MAT. TRANSFER launches actual controlled fulfillment")
		var mat: ServiceCenterPage = app._logistics_page
		var reading: Dictionary = session.state.logistics_material_reading()
		var lanes: Dictionary = reading.get("lanes", {})
		check(lanes.get("inbound", {}).get("planned", 0) > 0 and lanes.get("inbound", {}).get("units", -1) == 0 and lanes.get("return", {}).get("phase") == "IDLE", "MAT. TRANSFER displays planned but not yet loaded inbound material and idle return")
		mat._rebuild_render_cache()
		check(_service_has_caption(mat, "INBOUND") and _service_has_caption(mat, "RETURN") and _service_has_caption(mat, "WAREHOUSE"), "Main instrument renders both material lanes and warehouse link")
		check(ServiceCenterPage.MATERIAL_ART.get_width() == ServiceCenterPage.MATERIAL_ART.get_height() and ServiceCenterPage.MATERIAL_RECT.encloses(ServiceCenterPage.MATERIAL_ART_RECT), "MAT-01 square art fits between lane readouts")
		app._dispatch(7)
		app._open_debug_view()
		check(_press_config_button(app, "END TEST") and session.state == original and original.export_state() == before_test, "MAT. TRANSFER restores suspended station")
	app.queue_free()
	await process_frame

func _test_profile_revision_metadata() -> void:
	var root_path := ProjectSettings.globalize_path("user://profile-revision-fixture-%d" % Time.get_ticks_usec())
	var git_dir := root_path.path_join(".git")
	var ref_name := "refs/heads/fixture"
	var sha := "0123456789abcdef0123456789abcdef01234567"
	var loose_sha := "abcdef0123456789abcdef0123456789abcdef01"
	DirAccess.make_dir_recursive_absolute(git_dir.path_join("refs/heads"))
	var head := FileAccess.open(git_dir.path_join("HEAD"), FileAccess.WRITE)
	head.store_string("ref: " + ref_name + "\n")
	head.close()
	var packed := FileAccess.open(git_dir.path_join("packed-refs"), FileAccess.WRITE)
	packed.store_string("# pack-refs\n" + sha + " " + ref_name + "\n")
	packed.close()
	check(ProfileReport._revision_at(root_path) == sha, "Profiler resolves packed Git ref")
	var loose := FileAccess.open(git_dir.path_join(ref_name), FileAccess.WRITE)
	loose.store_string(loose_sha + "\n")
	loose.close()
	check(ProfileReport._revision_at(root_path) == loose_sha, "Profiler prefers loose Git ref over packed ref")
	var worktree := root_path.path_join("checkout")
	var worktree_git := git_dir.path_join("worktrees/fixture")
	DirAccess.make_dir_recursive_absolute(worktree)
	DirAccess.make_dir_recursive_absolute(worktree_git)
	var pointer := FileAccess.open(worktree.path_join(".git"), FileAccess.WRITE)
	pointer.store_string("gitdir: ../.git/worktrees/fixture\n")
	pointer.close()
	var common := FileAccess.open(worktree_git.path_join("commondir"), FileAccess.WRITE)
	common.store_string("../..\n")
	common.close()
	var work_head := FileAccess.open(worktree_git.path_join("HEAD"), FileAccess.WRITE)
	work_head.store_string("ref: " + ref_name + "\n")
	work_head.close()
	check(ProfileReport._revision_at(worktree) == loose_sha, "Profiler resolves linked worktree common ref")
	work_head = FileAccess.open(worktree_git.path_join("HEAD"), FileAccess.WRITE)
	work_head.store_string(sha + "\n")
	work_head.close()
	check(ProfileReport._revision_at(worktree) == sha, "Profiler resolves detached worktree HEAD")
	for path in [worktree.path_join(".git"), worktree_git.path_join("HEAD"), worktree_git.path_join("commondir"),
		git_dir.path_join(ref_name), git_dir.path_join("packed-refs"), git_dir.path_join("HEAD"),
		worktree, worktree_git, git_dir.path_join("worktrees"), git_dir.path_join("refs/heads"), git_dir.path_join("refs"), git_dir, root_path]:
		DirAccess.remove_absolute(path)

func _test_graphics_isolation() -> void:
	_test_profile_revision_metadata()
	# Synthetic monotone frame timestamps test case progression and reporting
	# without imposing hardware timing expectations or waiting in headless CI.
	var capture := GraphicsIsolation.new()
	for i in range(GraphicsIsolation.CASES.size()):
		var current := capture.current()
		capture.begin(0)
		check(not capture.tick(GraphicsIsolation.WARMUP_US - 1, 0), "Graphical isolation excludes warmup")
		check(not capture.tick(GraphicsIsolation.WARMUP_US, 0), "Graphical isolation starts sample")
		for frame in range(1, 11):
			var second := 0 if current.frozen else floori(float(frame) / 2.0)
			var complete := capture.tick(GraphicsIsolation.WARMUP_US + frame * 500000, second)
			check(complete == (frame == 10), "Graphical isolation case duration")
	check(capture.complete() and capture.rows.size() == GraphicsIsolation.CASES.size()
		and capture.rows[0].mean_fps == 2.0 and capture.rows[1].advanced_seconds == 0
		and capture.rows[0].graphics.gap_count == 8,
		"Graphical isolation captures each case and excludes navigation gaps from steady percentiles")
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	app.station_session.set_time_rate(5)
	var original: State = app.station_session.state
	var initial := original.export_state()
	var cap := Engine.max_fps
	var uncapped: bool = app._graphics_uncapped
	var saved_limit: int = app.preferences.fps_limit
	app._dispatch(7)
	app._open_debug_view()
	check(app._start_graphics_isolation(true), "Graphical isolation opens detached test")
	if app._graphics_isolation == null:
		app.queue_free()
		return
	check(Engine.max_fps == 0 and app._graphics_uncapped and app.preferences.fps_limit == saved_limit
		and app._graphics_isolation_environment.max_fps == 0 and app._graphics_isolation_environment.original_max_fps == cap,
		"Graphical isolation temporarily uncaps without changing saved preferences and reports effective cap")
	check(app.page == WarehousePage.SERVICE and app.station_session.state != original
		and app.station_session.time_rate() == 1 and not app.station_session.is_config_paused()
		and app._logistics_page.isolation_omit == "none" and app._logistics_page.rail_backend() == "mask_atlas"
		and app._logistics_page.lettering_backend() == "grouped_fixed", "Graphical isolation starts full normal warehouse")
	app.station_session.advance(2.0)
	app._graphics_isolation.index = 1
	app._begin_graphics_isolation_case()
	check(app.station_session.is_config_paused() and app._logistics_page.isolation_omit == "none"
		and app.station_session.state.export_state() == app._graphics_isolation_baseline,
		"Graphical isolation reconstructs exact fixture and freezes the full instrument")
	# Retain the full normal/frozen Reclamation pair and frozen repeat,
	# not investigation-only omissions or alternate production renderers.
	var reclamation_case := -1
	for i in range(GraphicsIsolation.CASES.size()):
		if GraphicsIsolation.CASES[i].id == "reclamation_normal":
			reclamation_case = i
			break
	check(GraphicsIsolation.CASES.size() == 14 and reclamation_case >= 0, "Graphical isolation retains 14 production/reference cases")
	if reclamation_case >= 0:
		for offset in range(3):
			app._graphics_isolation.index = reclamation_case + offset
			app._begin_graphics_isolation_case()
			var plant: ReclamationInstrument = app._logistics_page
			check(plant._mimic.visible and plant._registers.visible and plant._chrome.visible and plant._controls.visible
				and plant.mimic_backend() == "native_grouped" and plant.register_backend() == "native_grouped_lamps"
				and app.station_session.is_config_paused() == (offset != 0)
				and app.station_session.state.export_state() == app._graphics_isolation_baseline,
				"Reclamation isolation uses full accepted renderer and exact fixture")
	app._graphics_isolation.index = GraphicsIsolation.CASES.size() - 3
	app._begin_graphics_isolation_case()
	check(app._logistics_page.lettering_backend() == "native" and app._logistics_page.rail_backend() == "mask_atlas"
		and app.station_session.is_config_paused(), "Graphical isolation lettering reference isolates text only")
	var reference_index := GraphicsIsolation.CASES.size() - 2
	app._graphics_isolation.index = reference_index
	app._begin_graphics_isolation_case()
	check(app._logistics_page.rail_backend() == "native" and app.station_session.is_config_paused(), "Graphical isolation retains native rail reference")
	var frozen: Dictionary = app.station_session.state.export_state()
	app.station_session.advance(5.0)
	check(app.station_session.state.export_state() == frozen, "Graphical isolation frozen case cannot advance")
	app._dispatch(0)
	check(app.page == WarehousePage.SERVICE, "Graphical isolation blocks subsystem changes")
	app._dispatch(9)
	check(app._graphics_isolation == null and app.page == "settings" and app._profiler_open
		and app.station_session.state == original and original.export_state() == initial
		and app.station_session.time_rate() == 5 and Engine.max_fps == cap and app._graphics_uncapped == uncapped and app.preferences.fps_limit == saved_limit
		and app.station_session.is_config_paused() and app.station_session.logistics_debug_preset().is_empty(),
		"Graphical isolation cancellation restores original paused station and settings")
	check(app._profile_result.interrupted and app._profile_result.original_station_restored and app._profile_result.original_max_fps_restored
		and ProfileReport.summary(app._profile_result).contains("GRAPHICAL ISOLATION"),
		"Graphical isolation interruption remains exportable and labelled")
	app.queue_free()
	await process_frame

func _test_graphics_isolation_uncapped_completion() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	var original: State = app.station_session.state
	var initial := original.export_state()
	app._dispatch(7)
	app._open_debug_view()
	app._graphics_uncapped = true
	Engine.max_fps = 0
	var saved_limit: int = app.preferences.fps_limit
	check(app._start_graphics_isolation(true), "Already uncapped isolation opens")
	if app._graphics_isolation != null:
		app._graphics_isolation.index = GraphicsIsolation.CASES.size() - 1
		app._begin_graphics_isolation_case()
		check(Engine.max_fps == 0 and app._graphics_isolation_environment.max_fps == 0, "Isolation remains uncapped across cases")
		app._finish_graphics_isolation("")
		check(app.station_session.state == original and original.export_state() == initial and app._profile_result.case == "logistics_presentation" and not app._profile_result.interrupted, "Isolation completion restores original station")
		check(Engine.max_fps == 0 and app._graphics_uncapped and app.preferences.fps_limit == saved_limit and app._profile_result.original_max_fps_restored, "Isolation completion preserves preexisting uncapped override")
	app.queue_free()
	await process_frame

func _test_logistics_benchmark() -> void:
	var runner := GraphicsIsolation.new(true)
	check(runner.case_count() == 16 and runner.warmup_us() == 2000000 and runner.sample_us() == 10000000, "Logistics bench covers nominal and active workloads at both rates")
	var unique := {}
	for i in range(runner.case_count()):
		var spec := runner.current()
		unique[spec.id] = true
		runner.begin(0)
		check(not runner.tick(runner.warmup_us(), 0), "Bench starts sample after warmup")
		for frame in range(1, 21):
			check(runner.tick(runner.warmup_us() + frame * 500000, floori(float(frame * int(spec.rate)) / 2.0)) == (frame == 20), "Bench sample duration")
	check(runner.complete() and unique.size() == 16 and runner.rows[-1].advanced_seconds == 50, "Bench records unique cases and measured simulation advancement")
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	var original: State = app.station_session.state
	var initial := original.export_state()
	var cap := Engine.max_fps
	app._dispatch(7)
	app._open_debug_view()
	check(app._start_graphics_isolation(true, true), "Logistics bench opens detached station")
	if app._graphics_isolation != null:
		check(Engine.max_fps == cap and app.page == "logistics" and app.station_session.time_rate() == 1, "Bench retains host cap and starts nominal overview")
		# Exercise each active fixture and its 5x counterpart without a wall
		# clock wait; failure must stop rather than silently sample idle.
		for index in [1, 3, 5, 7, 9, 11, 13, 15]:
			if app._graphics_isolation == null:
				break
			app._graphics_isolation.index = index
			app._begin_graphics_isolation_case()
			check(app._graphics_isolation != null, "Bench active fixture accepted: " + str(index))
			if app._graphics_isolation == null:
				break
			var spec: Dictionary = app._graphics_isolation.current()
			check(app.page == spec.page and app.station_session.logistics_debug_preset() == spec.preset and app.station_session.time_rate() == spec.rate, "Bench selects exact active preset and rate")
			if spec.preset in ["mixed", "material_fulfillment"]:
				check(app._logistics_bench_start_observation.travel.size() >= 2, "Bench dispatches real observed retrieval missions")
		if app._graphics_isolation != null:
			app._dispatch(9)
		check(app._profile_result.mode == "logistics_benchmark" and app._profile_result.interrupted and app._profile_result.original_station_restored and app.station_session.state == original and original.export_state() == initial and Engine.max_fps == cap, "Bench cancellation restores exact original station and cap")
		check(ProfileReport.summary(app._profile_result).contains("LOGISTICS BENCHMARK"), "Bench export has distinct report heading")
	app.queue_free()
	await process_frame

func _test_logistics_focused_isolation() -> void:
	var runner := GraphicsIsolation.new(false, true)
	var plan := GraphicsIsolation.focused_cases()
	check(plan.size() == 16 and runner.case_count() == 16 and runner.warmup_us() == 2000000 and runner.sample_us() == 10000000, "Focused isolation uses sixteen ten-second cases")
	var pairs := {}
	for i in range(8):
		var first: Dictionary = plan[i]
		var second: Dictionary = plan[15 - i]
		var key := str(first.page) + ":" + str(first.frozen)
		pairs[key] = true
		check(first.repeat == 1 and second.repeat == 2 and first.page == second.page and first.frozen == second.frozen and first.omit == "none" and second.omit == "none", "Focused isolation reverses identical production page/mode pairs")
	check(pairs.size() == 8, "Focused isolation covers four pages normal and frozen")
	for i in range(runner.case_count()):
		var spec := runner.current()
		runner.begin(0)
		check(not runner.tick(runner.warmup_us(), 0), "Focused isolation starts after warmup")
		for frame in range(1, 21):
			check(runner.tick(runner.warmup_us() + frame * 500000, 0 if spec.frozen else floori(float(frame) / 2.0)) == (frame == 20), "Focused isolation sample duration")
	check(runner.complete(), "Focused isolation validates advancement and freeze")
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	var original: State = app.station_session.state
	var initial := original.export_state()
	var cap := Engine.max_fps
	app._dispatch(7)
	app._open_debug_view()
	check(app._start_graphics_isolation(true, false, true), "Focused isolation opens detached fixture")
	if app._graphics_isolation != null:
		check(Engine.max_fps == 0 and app.page == "logistics" and not app.station_session.is_config_paused(), "Focused isolation uncaps normal overview")
		app._graphics_isolation.index = 1
		app._begin_graphics_isolation_case()
		check(app.station_session.is_config_paused() and app.station_session.state.export_state() == app._graphics_isolation_baseline, "Focused isolation freezes exact restored snapshot")
		app.station_session.advance(5.0)
		check(app.station_session.state.export_state() == app._graphics_isolation_baseline, "Focused frozen fixture never advances")
		app._dispatch(9)
		check(app._profile_result.mode == "logistics_isolation" and app._profile_result.interrupted and app._profile_result.original_station_restored and app.station_session.state == original and original.export_state() == initial and Engine.max_fps == cap, "Focused cancellation restores exact original station and cap")
		check(ProfileReport.summary(app._profile_result).contains("LOGISTICS ISOLATION"), "Focused isolation distinct report")
	app.queue_free()
	await process_frame

func _test_logistics_timing() -> void:
	var runner := GraphicsIsolation.new(true, false, true)
	check(runner.case_count() == 16, "Timing covers eight workload pairs")
	var plan := GraphicsIsolation.timing_cases()
	for i in range(0, plan.size(), 2):
		var a: Dictionary = plan[i]
		var b: Dictionary = plan[i + 1]
		check(a.page == b.page and a.preset == b.preset and a.rate == b.rate and a.instrumented != b.instrumented, "Timing pairs share actual fixture and rate")
	for i in range(runner.case_count()):
		var spec := runner.current()
		runner.begin(0)
		check(runner.sampling_profiler() == null, "Timing warmup is uninstrumented")
		runner.tick(runner.warmup_us(), 0)
		var capture := runner.sampling_profiler()
		check((capture != null) == spec.instrumented, "Only timed sample exposes capture")
		if capture != null:
			capture.begin_scope("fixture.scope")
			capture.end_scope()
		for frame in range(1, 21):
			runner.tick(runner.warmup_us() + frame * 500000, floori(float(frame * int(spec.rate)) / 2.0))
		check(runner.rows[-1].has("profile") == spec.instrumented, "Only instrumented case exports scopes")
	check(runner.complete(), "Timing sequence completes")
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	var original: State = app.station_session.state
	var initial := original.export_state()
	var cap := Engine.max_fps
	app._dispatch(7)
	app._open_debug_view()
	check(app._start_graphics_isolation(true, true, false, true), "Timing opens detached station")
	if app._graphics_isolation != null:
		app._graphics_isolation.index = 1
		app._begin_graphics_isolation_case()
		var capture_start := Time.get_ticks_usec() + GraphicsIsolation.BENCH_WARMUP_US
		app._graphics_isolation.tick(capture_start, app.station_session.state.elapsed_seconds())
		app._sync_graphics_timing_capture()
		check(app.station_session.state.profiler != null and app._active_presentation_profiler() == app.station_session.state.profiler, "Timed sample attaches same owner and presentation capture")
		app.station_session.advance(1.0)
		var measured: Dictionary = app.station_session.state.profiler.report()
		check(measured.steps.count > 0 and not measured.scopes.is_empty(), "Timing records actual advancement scopes")
		var detached: State = app.station_session.state
		app._dispatch(9)
		check(detached.profiler == null and original.profiler == null and app.station_session.state == original and original.export_state() == initial and Engine.max_fps == cap and app._profile_result.mode == "logistics_timing", "Timing cancellation detaches and restores original station")
	app.queue_free()
	await process_frame

# Headless tests exercise real CanvasItem ownership and transactional logic.
# No fabricated GPU acknowledgement or claim of headless raster parity.
func _test_retained_backing_lifecycle() -> void:
	var shell := Control.new()
	root.add_child(shell)
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var ground := ColorRect.new()
	shell.add_child(ground)
	ground.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ground.color = Color.BLACK
	var earlier := ColorRect.new()
	earlier.hide()
	shell.add_child(earlier)
	var body := Control.new()
	shell.add_child(body)
	var region := Node2D.new()
	body.add_child(region)
	var foreground := Button.new()
	shell.add_child(foreground)
	var helper := RetainedBacking.new()
	shell.add_child(helper)
	var other := RetainedBacking.new()
	shell.add_child(other)
	await process_frame
	await process_frame
	var roots: Array[CanvasItem] = [ground,body]
	var ready := func() -> bool: return true
	var mask := root.canvas_cull_mask
	var original_bits := region.visibility_layer
	var original_shell_bits := shell.visibility_layer
	var initial_children := root.get_child_count()
	# Reject collisions anywhere in the participating canvas before mutation.
	foreground.visibility_layer = RetainedBacking.BACKING
	var issue := helper.attach(root,shell,roots,ready)
	check(not issue.is_empty() and not helper.status().attached and root.canvas_cull_mask == mask and region.visibility_layer == original_bits and root.get_child_count() == initial_children, "Retained backing rejects foreign reserved-bit collision before mutation")
	foreground.visibility_layer = 1
	# Full-frame replay cannot itself inherit a partial clip.
	shell.clip_contents = true
	issue = helper.attach(root,shell,roots,ready)
	check(not issue.is_empty() and root.canvas_cull_mask == mask and root.get_child_count() == initial_children, "Retained backing still rejects a clipped replay ancestor")
	shell.clip_contents = false
	earlier.show()
	issue = helper.attach(root,shell,roots,ready)
	check(not issue.is_empty() and root.canvas_cull_mask == mask and root.get_child_count() == initial_children, "Retained backing rejects preceding visible paint before allocation")
	earlier.hide()
	# Third readiness read is after mask commit; force transactional rollback.
	var calls := [0]
	var interrupted := func() -> bool:
		calls[0] += 1
		return calls[0] < 3
	issue = helper.attach(root,shell,roots,interrupted)
	check(not issue.is_empty() and calls[0] == 3 and not helper.status().attached and root.canvas_cull_mask == mask and region.visibility_layer == original_bits and shell.visibility_layer == original_shell_bits and not root.has_meta(RetainedBacking.OWNER_META), "Retained backing interrupted mask commit rolls back synchronously: "+issue)
	await process_frame
	await process_frame
	check(root.get_child_count() == initial_children, "Retained backing failed allocation leaves no viewport")
	issue = helper.attach(root,shell,roots,ready)
	check(issue.is_empty(), "Retained backing attaches valid opaque prefix: "+issue)
	if issue.is_empty():
		var lease: int = helper.status().lease
		check(region.get_viewport() == root and helper._child.find_world_2d() == root.find_world_2d() and region.is_visible_in_tree() and foreground.get_viewport() == root, "Retained backing preserves original source and input ownership")
		check((root.canvas_cull_mask & RetainedBacking.RESERVED) == RetainedBacking.BACKING and region.visibility_layer == RetainedBacking.BACKING, "Retained backing starts native, never unconfirmed replay")
		check(not other.attach(root,shell,roots,ready).is_empty(), "Retained backing prevents competing owner")
		var generation: int = helper.status().generation
		helper.invalidate("first")
		helper.invalidate("second")
		check(helper.status().generation == generation+2 and helper.status().resident == -1 and not helper.status().replaying, "Retained backing coalesces generation changes without claiming a resident capture")
		# A formerly hidden earlier sibling must force correct native output.
		earlier.show()
		helper._pre_draw(lease)
		check(not helper.status().attached and region.visibility_layer == original_bits and root.canvas_cull_mask == mask, "Retained backing rejects newly visible earlier paint and restores source")
		earlier.hide()
		helper.release()
		await process_frame
		await process_frame
		issue = helper.attach(root,shell,roots,ready)
		check(issue.is_empty(), "Retained backing reattaches after fallback: "+issue)
		if issue.is_empty():
			var current: int = helper.status().lease
			helper._post_draw(lease)
			helper._pre_draw(lease)
			check(helper.status().attached and helper.status().lease == current and helper.status().resident == -1, "Retained backing ignores callbacks from retired lease")
			# Model pending submission bookkeeping, not a rendered capture.
			helper._pending = helper.status().generation
			helper.release("interrupted pending capture")
			helper._post_draw(current)
			check(helper.status().pending == -1 and helper.status().resident == -1 and not helper.status().attached and root.canvas_cull_mask == mask, "Retained backing cancels pending capture on release")
		await process_frame
		await process_frame
		issue = helper.attach(root,shell,roots,ready)
		check(issue.is_empty(), "Retained backing attaches for projection conflict: "+issue)
		if issue.is_empty():
			var current: int = helper.status().lease
			shell.position += Vector2(1,0)
			helper._pre_draw(current)
			check(not helper.status().attached and region.visibility_layer == original_bits and root.canvas_cull_mask == mask, "Retained backing falls back on shell movement without window resize")
			shell.position -= Vector2(1,0)
		await process_frame
		await process_frame
		issue = helper.attach(root,shell,roots,ready)
		check(issue.is_empty(), "Retained backing attaches for mask conflict: "+issue)
		if issue.is_empty():
			var current: int = helper.status().lease
			# A non-owned bit changed by another participant survives rollback.
			root.canvas_cull_mask ^= 1 << 8
			var unrelated := root.canvas_cull_mask & ~RetainedBacking.RESERVED
			region.visibility_layer |= 1 << 7
			helper._pre_draw(current)
			check(not helper.status().attached and region.visibility_layer == (original_bits | (1 << 7)) and (root.canvas_cull_mask & ~RetainedBacking.RESERVED) == unrelated and (root.canvas_cull_mask & RetainedBacking.RESERVED) == (mask & RetainedBacking.RESERVED), "Retained backing preserves unrelated mask bits on conflict")
			region.visibility_layer = original_bits
			root.canvas_cull_mask = mask
	helper.release()
	helper.release()
	await process_frame
	await process_frame
	check(root.get_child_count() == initial_children and region.visibility_layer == original_bits and not root.has_meta(RetainedBacking.OWNER_META), "Retained backing idempotent release leaves no owner or orphan target")
	shell.free()
	await process_frame

# Real Electrical composition, explicit commit hooks and retained motion.
# This checks source ownership, not headless GPU capture or pixel parity.
func _test_electrical_retained_backing() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	app._dispatch(1)
	app.station_session.set_config_paused(true)
	await process_frame
	await process_frame
	var view: Control = app._electrical_overview
	var shell: Control = app.shell
	var mask := root.canvas_cull_mask
	var original_bake: bool = app._baked_rendering_requested
	check(view.backing_capture_ready() and view.clip_contents and view.backing_geometry_roots().size() == 4, "Electrical backing exposes four coherent original geometry roots")
	app._set_debug_retained_backing(true)
	var policy = app._retained_backing
	var helper = policy._helper
	check(policy._view == view and policy.status().instrument == "electrical" and policy.status().requested and not policy.status().attached, "Electrical opt-in selects same application helper, stays native headlessly")
	var roots: Array[CanvasItem] = [shell._background,shell.fascia]
	roots.append_array(view.backing_geometry_roots())
	var issue: String = helper.attach(root,shell,roots,func() -> bool: return true)
	check(issue.is_empty(), "Shared backing classifies clipped Electrical prefix: "+issue)
	if issue.is_empty():
		var lease: int = helper.status().lease
		check(helper._clipped_ancestors.has(view) and view.visibility_layer == (1|RetainedBacking.BACKING) and view.clip_contents and view._effects.visibility_layer == 1 and view._text_canvas.visibility_layer == 1 and view._interaction_canvas.visibility_layer == 1, "Original clip remains active; text and effects are native")
		for target in view.backing_geometry_roots():
			check(target.visibility_layer == RetainedBacking.BACKING and target.get_viewport() == root, "Electrical geometry retains original canvas ownership")
		var before: int = helper.status().generation
		view.show_result({"accepted":true,"message":"RETAINED BACKING TEST"})
		await process_frame
		await process_frame
		check(helper.status().attached and helper.status().generation == before, "Electrical text-only footer does not invalidate backing")
		var geometry: Array = view._geometry_commands
		var state: Dictionary = app.station_session.state.export_state()
		var phase: float = view._effects.phase
		view._effects._process(0.25)
		check(view._effects.phase != phase and is_same(geometry,view._geometry_commands) and helper.status().generation == before and app.station_session.state.export_state() == state, "Electrical continuous flow motion leaves backing and simulation unchanged")
		app.station_session.set_config_paused(false)
		var outcome: Dictionary = app.station_session.electrical_command("close","BT-01")
		app.station_session.set_config_paused(true)
		await process_frame
		await process_frame
		check(outcome.accepted and app.station_session.state.electrical.readings().tie.closed and helper.status().attached and helper.status().generation > before, "Real Electrical contact command invalidates included geometry")
		check(app.station_session.debug_weld_tie(), "Electrical backing latent weld uses existing developer admission")
		app.station_session.set_config_paused(false)
		_click_schematic(view,Vector2(480,157))
		app.station_session.set_config_paused(true)
		await process_frame
		await process_frame
		var effect = view._contact_fault_effects.get("BT-01")
		check(app.station_session.state.electrical.tie_position_mismatch() and is_instance_valid(effect), "Electrical backing keeps actual failed switch operation and fault overlay")
		if is_instance_valid(effect):
			var inspected: Dictionary = helper._inspect(true)
			check(inspected.error.is_empty() and inspected.sources == helper._sources and effect.visibility_layer == 1, "Late fault overlay stays outside original clipped prefix")
			var prior: int = helper.status().generation
			var saved: Dictionary = app.station_session.state.export_state()
			effect.phase = 0.0
			effect._update_pose()
			effect._process(0.5)
			check(effect._applied_pose == 0 and helper.status().generation == prior and app.station_session.state.export_state() == saved, "Fault blink does not invalidate geometry or alter authoritative state")
		# Property-only clipping change: must not depend on a draw callback.
		view.clip_contents = false
		helper._pre_draw(lease)
		check(not helper.status().attached and view.visibility_layer == 1 and root.canvas_cull_mask == mask, "Electrical clip mutation falls back to native")
		view.clip_contents = true
	await process_frame
	await process_frame
	issue = helper.attach(root,shell,roots,func() -> bool: return true)
	check(issue.is_empty(), "Electrical reattach after clip restoration: "+issue)
	if issue.is_empty():
		app._dispatch(0)
		check(app.page == "home", "Electrical departure reaches MAIN")
		check(not helper.status().attached and root.canvas_cull_mask == mask and not root.has_meta(RetainedBacking.OWNER_META), "Electrical departure restores the only window owner")
		# Explicit destination, independent of physical slot mappings.
		app._switch_subsystem("communications")
		check(policy._view == app._communications and policy._helper == helper and policy.status().instrument == "communications", "Electrical to COMMS uses the same helper instance")
	app._set_debug_retained_backing(false)
	check(not policy.status().requested and policy._view == null and app._baked_rendering_requested == original_bake, "Electrical transfer leaves P independent")
	app.queue_free()
	await process_frame
	await process_frame

# Exercise the exact laptop workload setup (including developer admission)
# with a fresh commissioned station and the actual Electrical command route.
func _test_electrical_backing_workload_setup() -> void:
	var fixture: Script = load("res://tests/electrical_backing_production.gd")
	if fixture == null or not fixture.can_instantiate():
		check(false, "P4B workload setup fixture compiles")
		return
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://simulation/communications/authored_network.json"))
	var app = Scene.instantiate()
	app.station_session = Session.new(null, false, manifest)
	app.station_session.set_physics_process(false)
	root.add_child(app)
	await process_frame
	app.station_session.set_config_paused(true)
	var initial: Dictionary = app.station_session.state.export_state()
	var starts: Dictionary = {}
	for workload in ["healthy1","latent","fault5","fault5"]:
		var candidate := State.new(null, true, manifest)
		var restore_error := candidate.restore_candidate(initial)
		check(restore_error.is_empty() and candidate.export_state() == initial, "P4B fresh commissioned workload restores exactly")
		if not restore_error.is_empty():
			break
		app.station_session.state = candidate
		app._switch_subsystem("home")
		app._switch_subsystem("electrical")
		app.station_session.set_config_paused(true)
		var issue: String = fixture.prepare_workload(app,workload)
		check(issue.is_empty() and app.station_session.is_config_paused(), "P4B actual "+workload+" setup: "+issue)
		await process_frame
		await process_frame
		var view: Control = app._electrical_overview
		var effect = view._contact_fault_effects.get("BT-01")
		check(candidate.electrical.tie_position_mismatch() == (workload == "fault5") and (is_instance_valid(effect) and effect.visible) == (workload == "fault5"), "P4B real model and visible fault exposure "+workload)
		check(view._effects._particles.dot_count > 0, "P4B actual flow particles present "+workload)
		var state: Dictionary = candidate.export_state()
		if starts.has(workload):
			check(starts[workload] == state, "P4B repeated fault setup matches authoritative state")
		starts[workload] = state
	app.queue_free()
	await process_frame
	await process_frame

func _test_shared_graphics_comparison() -> void:
	var portability_policy = preload("res://ui/instrumentation/comms_retained_backing.gd")
	var portability = preload("res://tests/retained_portability.gd")
	var portability_plan: Array = portability.plan()
	check(portability_plan.size() == 8,"P5 eight matched active blocks")
	for i in range(4):
		check(portability_plan[i].page == portability_plan[7-i].page and portability_plan[i].mode == portability_plan[7-i].mode and portability_plan[i].rate == portability_plan[7-i].rate and portability_plan[i].repeat == 1 and portability_plan[7-i].repeat == 2,"P5 reversed workloads")
	var fullscreen_mode := Window.MODE_FULLSCREEN
	check(portability_policy.target_geometry_supported("opengl3_angle",Vector2i(1366,768),fullscreen_mode,"Windows",false),"P5 accepted laptop policy unchanged")
	check(not portability_policy.target_geometry_supported("opengl3",Vector2i(2560,1440),fullscreen_mode,"Windows",false) and portability_policy.target_geometry_supported("opengl3",Vector2i(2560,1440),fullscreen_mode,"Windows",false,true),"P5 desktop is diagnostic-only")
	check(not portability_policy.target_geometry_supported("opengl3_es",Vector2i(1024,600),fullscreen_mode,"Linux",true) and portability_policy.target_geometry_supported("opengl3_es",Vector2i(1024,600),fullscreen_mode,"Linux",true,true),"P5 cyberdeck is diagnostic-only")
	check(not portability_policy.target_geometry_supported("opengl3_es",Vector2i(1024,600),fullscreen_mode,"Linux",false,true) and not portability_policy.target_geometry_supported("opengl3_es",Vector2i(1024,600),Window.MODE_WINDOWED,"Linux",true,true) and not portability_policy.target_geometry_supported("opengl3",Vector2i(1920,1080),fullscreen_mode,"Windows",false,true),"P5 wrong architecture, mode or extent stays native")
	var electrical_fixture: Script = load("res://tests/electrical_backing_production.gd")
	check(electrical_fixture != null and electrical_fixture.can_instantiate(), "P4B Electrical fixture compiles")
	if electrical_fixture != null and electrical_fixture.can_instantiate():
		var electrical_plan: Array = electrical_fixture.plan()
		check(electrical_plan.size() == 8, "P4B eight timed blocks")
		for i in range(4):
			check(electrical_plan[i].mode == electrical_plan[7-i].mode and electrical_plan[i].workload == electrical_plan[7-i].workload, "P4B reversed native/retained workloads")
	var quick := SharedGraphicsCompare.shared_case_plan("quick")
	var standard := SharedGraphicsCompare.shared_case_plan("standard")
	var full := SharedGraphicsCompare.shared_case_plan("full")
	var data := SharedGraphicsCompare.shared_case_plan("data")
	var comms := SharedGraphicsCompare.shared_case_plan("comms")
	check(comms.size() == 12 and comms[0].page == "home" and comms[0].sample_us == 5000000, "COMMS screening starts with five-second HOME reference followed by eleven instruments")
	for spec in comms:
		check(not spec.frozen and spec.rate == 1 and spec.sample_us == (5000000 if spec.page == "home" else 4000000), "COMMS screening uses live 1x and requested duration")
	var comms_static_plan := SharedGraphicsCompare.comms_static_case_plan()
	check(comms_static_plan.size() == 16, "COMMS static comparison covers sixteen matched cases")
	for i in range(8):
		var forward: Dictionary = comms_static_plan[i].duplicate()
		var reverse: Dictionary = comms_static_plan[15-i].duplicate()
		check(forward.repeat == 1 and reverse.repeat == 2, "COMMS static repeats reversed")
		forward.erase("repeat")
		reverse.erase("repeat")
		check(forward == reverse and forward.page == "communications" and forward.rate == 1 and forward.sample_us == 4000000, "COMMS static comparison reverses exact four-second treatments")
		check(forward.long_range == (i >= 4) and forward.frozen == (i % 4 >= 2) and forward.comms_static_baked == (i % 2 == 1), "COMMS static treatment matrix independent")
	var sat_detail_plan := SharedGraphicsCompare.sat_detail_case_plan()
	var sat_static_plan := SharedGraphicsCompare.sat_static_case_plan()
	check(sat_detail_plan.size() == 16, "SAT detail comparison retains sixteen matched workload cases")
	for i in range(sat_detail_plan.size()):
		var expected_detail: Dictionary = sat_static_plan[i].duplicate()
		expected_detail["sat_detail_baked"] = expected_detail.sat_static_baked
		expected_detail["sat_static_baked"] = true
		check(sat_detail_plan[i] == expected_detail, "SAT detail comparison varies only detail, compact and static fixed baked")
	var sat_bake_plan := SharedGraphicsCompare.sat_compact_case_plan()
	check(sat_static_plan.size() == 16, "SAT static comparison retains sixteen matched workload cases")
	for i in range(sat_static_plan.size()):
		var expected_static: Dictionary = sat_bake_plan[i].duplicate()
		expected_static["sat_static_baked"] = expected_static.sat_compact_baked
		expected_static["sat_compact_baked"] = true
		check(sat_static_plan[i] == expected_static, "SAT static comparison varies only static treatment, compact fixed baked")
	check(sat_bake_plan.size() == 16, "SAT compact comparison covers two contexts, normal/frozen, two treatments and reversed repeats")
	for i in range(8):
		var forward: Dictionary = sat_bake_plan[i].duplicate()
		var reverse: Dictionary = sat_bake_plan[15-i].duplicate()
		forward.erase("repeat")
		reverse.erase("repeat")
		check(forward == reverse and forward.sample_us == 4000000, "SAT compact comparison reverses exact four-second treatments")
	var bake_plan := SharedGraphicsCompare.data_bake_case_plan()
	check(bake_plan.size() == 32, "DATA baking comparison has 32 matched cases")
	for i in range(bake_plan.size() >> 1):
		var first_bake: Dictionary = bake_plan[i]
		var second_bake: Dictionary = bake_plan[bake_plan.size() - 1 - i]
		check(first_bake.page == second_bake.page and first_bake.rate == second_bake.rate and first_bake.frozen == second_bake.frozen and first_bake.data_baked == second_bake.data_baked and first_bake.repeat == 1 and second_bake.repeat == 2, "DATA bake workload reverses order")
	check(bake_plan[12].page == "data_reader_expanded" and not bake_plan[12].data_baked and bake_plan[13].data_baked, "DATA bake negative control matches paired treatments")
	var compact_plan := SharedGraphicsCompare.data_bake_case_plan(true)
	check(compact_plan.size() == 32, "DATA compact comparison has 32 matched cases")
	for i in range(compact_plan.size() >> 1):
		var first_compact: Dictionary = compact_plan[i]
		var second_compact: Dictionary = compact_plan[compact_plan.size() - 1 - i]
		check(first_compact.data_baked and second_compact.data_baked and first_compact.compact_baked == second_compact.compact_baked and first_compact.page == second_compact.page and first_compact.frozen == second_compact.frozen, "DATA compact comparison holds cartridges fixed and reverses the plan")
	check(not compact_plan[0].compact_baked and compact_plan[1].compact_baked, "DATA compact treatment is independent")
	check(quick.size() == 6 and standard.size() == 24 and full.size() == 36 and data.size() == 18 and SharedGraphicsCompare.shared_case_plan("unknown").is_empty(), "Tiered instrument workload case counts")
	for plan in [standard, full, data]:
		for i in range(plan.size() >> 1):
			var a: Dictionary = plan[i]
			var b: Dictionary = plan[plan.size() - 1 - i]
			check(a.page == b.page and a.rate == b.rate and a.frozen == b.frozen and a.repeat == 1 and b.repeat == 2, "Shell workload reverses all cases")
	check(full[2].rate == 5 and not full[2].frozen, "Full steady workload includes accelerated station")
	var timing_cases := SharedGraphicsCompare.timing_case_plan()
	check(timing_cases.size() == 8,"Viewport timing comparison covers eight matched cases")
	for i in range(4):
		var first: Dictionary = timing_cases[i]
		var last: Dictionary = timing_cases[7-i]
		check(first.page == "communications" and first.frozen == last.frozen and first.viewport_timing == last.viewport_timing,"Viewport timing comparison reverses all four combinations")
		check(first.frozen == (i % 2 == 1) and first.viewport_timing == (i >= 2),"Viewport timing comparison separates timing and simulation")
	var trace_cases := SharedGraphicsCompare.trace_case_plan()
	check(trace_cases.size() == 1 and trace_cases[0].frozen and not trace_cases[0].viewport_timing,"ETW capture uses full frozen COMMS without viewport timing")
	var timing_samples: Array[int] = [3000,1000,2000,4000]
	var timing_stats := SharedGraphicsCompare.cpu_timing_summary(timing_samples,2,1)
	check(timing_stats.available and timing_stats.valid_samples == 4 and timing_stats.invalid_samples == 2 and timing_stats.duplicate_drawn_frame_skips == 1 and timing_stats.mean_us == 2500.0 and timing_stats.p50_us == 2000 and timing_stats.p95_us == 4000,"Viewport CPU report summarizes observed samples")
	var empty_timing: Array[int] = []
	var absent_timing := SharedGraphicsCompare.cpu_timing_summary(empty_timing,4,0)
	check(not absent_timing.available and not absent_timing.has("mean_us") and absent_timing.invalid_samples == 4,"Unavailable CPU timestamps are never reported as zero cost")
	var cases := SharedGraphicsCompare.case_plan()
	check(cases.size() == 24 and cases[0].page == "home" and not cases[0].frozen
		and cases[-1].page == "home" and not cases[-1].frozen, "Shared graphics benchmark reverses page and mode order")
	var counts: Dictionary = {}
	for spec in cases:
		var key := str(spec.page) + ":" + str(spec.frozen)
		counts[key] = int(counts.get(key, 0)) + 1
	check(counts.size() == 12, "Shared graphics benchmark covers every instrument/mode pair")
	for key in counts:
		check(counts[key] == 2, "Shared graphics benchmark repeats every pair")
	var runner := SharedGraphicsCompare.new()
	runner.test_mode = true
	root.add_child(runner)
	await process_frame
	for i in range(12):
		var spec: Dictionary = cases[i]
		runner.index = i
		var problem := runner.prepare_case(spec)
		check(problem.is_empty(), "Shared graphics benchmark prepares " + str(spec.page) + ": " + problem)
		if not problem.is_empty():
			break
		check(runner.app.station_session.state.export_state() == runner.baseline,
			"Shared graphics benchmark restores exact branch-local baseline")
		var before := runner.publications
		runner.app.station_session.advance(1.0)
		check(runner.app.station_session.state.elapsed_seconds() == (0 if spec.frozen else 1)
			and runner.publications - before == (0 if spec.frozen else 1),
			"Shared graphics benchmark freezes both simulation and publication only in frozen mode")
		await process_frame
	runner._shared_tier = "full"
	var accelerated := runner.prepare_case(full[2])
	check(accelerated.is_empty() and runner.app.station_session.time_rate() == 5, "Shell benchmark applies 5x rate")
	if accelerated.is_empty():
		runner.app.station_session.advance_realtime(1.0)
		check(runner.app.station_session.state.elapsed_seconds() == 5, "Shell benchmark exercises real accelerated advance")
	var frozen := runner.prepare_case(full[1])
	check(frozen.is_empty() and runner.app.station_session.time_rate() == 1 and runner.app.station_session.is_config_paused(), "Shell benchmark resets rate and freezes")
	await process_frame
	check(runner._capture_shell_geometry().buttons.size() == 10, "Shell geometry records ten physical controls")
	runner._shared_tier = "data"
	for i in [0, 3, 6, 8]:
		var spec: Dictionary = data[i]
		var problem := runner.prepare_case(spec)
		check(problem.is_empty() and runner._data_case_matches(spec.page), "DATA comparison prepares matched real archive context: " + problem)
		check(runner.app.station_session.time_rate() == spec.rate and runner.app.station_session.is_config_paused() == spec.frozen, "DATA comparison applies matched rate and freeze")
		await process_frame
	runner.queue_free()
	await process_frame
	# The prefix helper audits the entire Window. When this smoke suite runs
	# inside an already-open application, that unrelated sibling is not part
	# of the isolated benchmark fixture and must not paint before its prefix.
	# Park it only for this one-window ownership audit; the helper's strict
	# production scan remains unchanged.
	var unrelated_app := root.get_node_or_null("BunkerInterface") as CanvasItem
	var unrelated_app_was_visible := is_instance_valid(unrelated_app) and unrelated_app.visible
	if unrelated_app_was_visible:
		unrelated_app.hide()
	# Start a separate authored fixture through the same setup as the actual
	# graphical benchmark, rather than relabeling the legacy session.
	var comms_runner := SharedGraphicsCompare.new()
	comms_runner.test_mode = true
	comms_runner._shared_tier = "comms"
	root.add_child(comms_runner)
	# This runner is constructed by new(), not from its full-rect scene.
	# Establish the actual benchmark root layout before opacity validation.
	comms_runner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	check(not comms_runner._comms_manifest.is_empty() and comms_runner.app.station_session.state.vhf_link != null, "COMMS screening initializes the commissioned playable scenario")
	for spec in comms:
		var problem := comms_runner.prepare_case(spec)
		check(problem.is_empty() and comms_runner._comms_case_matches(spec.page), "COMMS screening prepares actual instrument: " + str(spec.page) + ": " + problem)
		if not problem.is_empty():
			break
		check(comms_runner.app.station_session.state.export_state() == comms_runner.baseline, "COMMS screening restores exact authored fixture")
		await process_frame
		var before := comms_runner.publications
		comms_runner.app.station_session.advance(1.0)
		check(comms_runner.app.station_session.state.elapsed_seconds() == 1 and comms_runner.publications - before == 1, "COMMS normal screening advances and publishes")
		var frozen_spec: Dictionary = spec.duplicate()
		frozen_spec.frozen = true # preserve independent restore/pause regression without a timed frozen screen
		var frozen_problem := comms_runner.prepare_case(frozen_spec)
		check(frozen_problem.is_empty() and comms_runner._comms_case_matches(frozen_spec.page), "COMMS frozen context prepares: " + frozen_problem)
		if not frozen_problem.is_empty():
			break
		before = comms_runner.publications
		comms_runner.app.station_session.advance(1.0)
		check(comms_runner.app.station_session.state.export_state() == comms_runner.baseline and comms_runner.publications == before, "COMMS frozen screening preserves authored state and publications")
		await process_frame
	# Real fixture ownership/mask smoke; headless cannot certify pixels or GPU time.
	var prefix_spec := {"page":"communications","rate":1,"repeat":1,"frozen":true}
	var prefix_problem := comms_runner.prepare_case(prefix_spec)
	check(prefix_problem.is_empty(), "Opaque-prefix fixture prepares: " + prefix_problem)
	if prefix_problem.is_empty():
		comms_runner.app._communications.select_device("SAT-01")
		await process_frame
		await process_frame
		var pilot := preload("res://tests/comms_backing_pilot.gd").new()
		var view: Control = comms_runner.app._communications
		var body: Control = view._body_canvas
		var original_body_mask: int = body.visibility_layer
		var original_root_mask: int = root.canvas_cull_mask
		var installed := pilot.install(comms_runner,comms_runner.app)
		check(installed.is_empty(), "Opaque-prefix adapter classifies original hierarchy: " + installed)
		if installed.is_empty():
			check(body.get_viewport() == root and pilot.child.find_world_2d() == root.find_world_2d(), "Opaque-prefix shares world without reparenting source")
			pilot.select("O")
			pilot._pre_draw()
			check((root.canvas_cull_mask & pilot.BACKING) == 0 and body.is_visible_in_tree(), "Opaque-prefix omission preserves node visibility")
			pilot.select("A")
			pilot._pre_draw()
			check((root.canvas_cull_mask & pilot.BACKING) != 0, "Opaque-prefix native control restores source rendering")
			var later := Node2D.new()
			view._traffic_canvas.add_child(later)
			check(pilot._revalidate_structure().is_empty(), "Opaque-prefix tolerates new later foreground")
			later.free()
			var unclassified := Node2D.new()
			body.add_child(unclassified)
			check(not pilot._revalidate_structure().is_empty(), "Opaque-prefix rejects unclassified source membership")
			unclassified.free()
		pilot.release()
		check(body.visibility_layer == original_body_mask and root.canvas_cull_mask == original_root_mask and pilot.child == null and pilot.replay == null, "Opaque-prefix teardown restores original ownership and masks")
	# Classify the actual COMMS native hierarchy with the production helper.
	if prefix_problem.is_empty():
		var backing := RetainedBacking.new()
		comms_runner.add_child(backing)
		var shell: Control = comms_runner.app.shell
		var view: Control = comms_runner.app._communications
		var roots: Array[CanvasItem] = [shell._background,shell.fascia,view._body_canvas]
		var original_mask := root.canvas_cull_mask
		var issue := backing.attach(root,shell,roots,func() -> bool: return true)
		check(issue.is_empty(), "Production retained backing classifies real COMMS prefix: "+issue)
		if issue.is_empty():
			check(backing.status().source_items > 3 and view._body_canvas.get_viewport() == root, "Production backing retains real COMMS owner")
			backing.release()
			check(view._body_canvas.visibility_layer == 1 and root.canvas_cull_mask == original_mask, "Production backing restores real COMMS masks")
		backing.free()
		await process_frame
		await process_frame
	# Actual application policy/wiring. Headless never enables ordinary GPU
	# backing; explicitly exercise the already-tested helper's ownership
	# transaction through the real production signals, without faking a draw.
	if prefix_problem.is_empty():
		var fixture_app: Control = comms_runner.app
		var view: Control = fixture_app._communications
		var shell: Control = fixture_app.shell
		var original_mask := root.canvas_cull_mask
		var original_bake: bool = fixture_app._baked_rendering_requested
		check(not fixture_app.retained_backing_status().requested, "Production backing defaults off")
		fixture_app._set_debug_retained_backing(true)
		var policy = fixture_app._retained_backing
		check(fixture_app.retained_backing_status().requested and not fixture_app.retained_backing_status().attached and policy._view == view and fixture_app._baked_rendering_requested == original_bake, "Production opt-in binds COMMS but stays native on headless; P independent")
		var roots: Array[CanvasItem] = [shell._background,shell.fascia,view._body_canvas]
		var issue: String = policy._helper.attach(root,shell,roots,func() -> bool: return true)
		check(issue.is_empty(), "Production policy helper can classify current COMMS source: "+issue)
		if issue.is_empty():
			var before: int = policy._helper.status().generation
			view.select_device("HF-01")
			var changed: int = policy._helper.status().generation
			check(changed > before and view.selected_id == "HF-01" and not policy._helper.status().replaying, "Actual selection commits invalidate included body before draw")
			view._invalidate_diagram_if_changed()
			check(policy._helper.status().generation == changed, "Unchanged COMMS keys do not invalidate backing")
			view.set_static_bake_profile(null)
			check(not policy._helper.status().attached and root.canvas_cull_mask == original_mask and view._body_canvas.visibility_layer == 1, "Static skin replacement synchronously restores native source")
		await process_frame
		await process_frame
		issue = policy._helper.attach(root,shell,roots,func() -> bool: return true)
		check(issue.is_empty(), "Production policy reattaches after skin change: "+issue)
		if issue.is_empty():
			fixture_app._set_debug_baked_rendering(not original_bake)
			check(not policy._helper.status().attached and fixture_app.retained_backing_status().requested and root.canvas_cull_mask == original_mask, "Offline bank switch releases backing without changing its requested policy")
			fixture_app._set_debug_baked_rendering(original_bake)
		await process_frame
		await process_frame
		issue = policy._helper.attach(root,shell,roots,func() -> bool: return true)
		check(issue.is_empty(), "Production policy reattaches before navigation: "+issue)
		fixture_app._switch_subsystem("home")
		check(not policy._helper.status().attached and policy._view == null and root.canvas_cull_mask == original_mask and not root.has_meta(RetainedBacking.OWNER_META), "Production navigation releases backing before old owner destruction")
		fixture_app._switch_subsystem("communications")
		check(policy._view == fixture_app._communications and fixture_app.retained_backing_status().requested and not policy._helper.status().attached, "Production re-entry binds fresh view and respects unsupported-target fallback")
		fixture_app._set_debug_retained_backing(false)
		check(not fixture_app.retained_backing_status().requested and policy._view == null and fixture_app._baked_rendering_requested == original_bake, "Independent disable releases policy, preserves offline bank request")
		await process_frame
		await process_frame
	# Real G4 radio setup and repeated authoritative-state comparison without
	# requiring GPU rendering. This also compiles the active diagnostic.
	var active := preload("res://tests/comms_backing_active.gd").new(comms_runner)
	var matched_state: Dictionary = {}
	for attempt in range(2):
		var active_problem := comms_runner.prepare_case(prefix_spec)
		check(active_problem.is_empty(), "Active prefix fixture prepares")
		if not active_problem.is_empty():
			break
		comms_runner.app.station_session.set_config_paused(false)
		active_problem = active.setup_radios()
		check(active_problem.is_empty(), "Active prefix real dual radio setup: " + active_problem)
		if not active_problem.is_empty():
			break
		active._command_count = 0
		active_problem = active._query_ready()
		check(active_problem.is_empty() and active._command_count == 2, "Active prefix accepts two real radio queries: " + active_problem)
		comms_runner.app.station_session.advance(1.0)
		var pulse_view: Control = comms_runner.app._communications
		check(pulse_view._traffic_pulses.has("HF-01") and pulse_view._traffic_pulses.has("VHF-01"), "Active prefix publishes both real radio pulse streams")
		for tick in range(4):
			active_problem = active._query_ready()
			check(active_problem.is_empty(), "Active prefix repeated query sequence")
			comms_runner.app.station_session.advance(1.0)
		var active_state: Dictionary = comms_runner.app.station_session.state.export_state()
		if attempt == 0:
			matched_state = active_state
		else:
			check(active_state == matched_state, "Active prefix deterministic real radio state")
		comms_runner.app.station_session.set_config_paused(true)
	active.release()
	comms_runner.queue_free()
	await process_frame
	var network_runner := SharedGraphicsCompare.new()
	network_runner.test_mode = true
	network_runner._shared_tier = "network"
	root.add_child(network_runner)
	await process_frame
	var network_plan := SharedGraphicsCompare.network_case_plan()
	check(network_plan.size()==22,"NETWORK baseline and isolation case count")
	for at in [0,2,6,7,9,11,12,15,16,19,20]:
		var spec: Dictionary = network_plan[at]
		var problem := network_runner.prepare_case(spec)
		check(problem.is_empty(),"NETWORK benchmark prepares "+str(spec.workload)+"/"+str(spec.omit)+": "+problem)
		if not problem.is_empty():
			break
		await process_frame
		await process_frame
		check(network_runner._network_context_matches(spec,network_runner._network_context()),"NETWORK benchmark actual workload/omission "+str(spec.workload)+"/"+str(spec.omit))
		check(network_runner.app.station_session.is_config_paused()==spec.frozen,"NETWORK benchmark freeze matches")
	network_runner.queue_free()
	await process_frame
	var quick_runner := SharedGraphicsCompare.new()
	quick_runner.test_mode = true
	quick_runner._shared_tier = "networkquick"
	root.add_child(quick_runner)
	await process_frame
	var quick_plan := SharedGraphicsCompare.shared_case_plan("networkquick")
	var expected_quick: Array[Dictionary] = []
	for at in [0,2,3,4,10,21]:
		expected_quick.append(network_plan[at])
	check(quick_plan==expected_quick and quick_runner._cases==expected_quick,"NETWORK Quick exact six-case subset including drift repeat")
	check(quick_runner._warmup_duration_us()==1000000 and quick_runner._sample_duration_us()==5000000,"NETWORK Quick preserves full sample timing")
	for spec in quick_plan:
		var problem := quick_runner.prepare_case(spec)
		check(problem.is_empty(),"NETWORK Quick prepares "+str(spec.workload)+": "+problem)
		if not problem.is_empty():
			break
		await process_frame
		await process_frame
		check(quick_runner._network_context_matches(spec,quick_runner._network_context()),"NETWORK Quick actual workload "+str(spec.workload))
		check(quick_runner.app.station_session.is_config_paused()==spec.frozen and quick_runner.app.station_session.time_rate()==spec.rate,"NETWORK Quick preserves freeze and rate")
	var profile_plan := SharedGraphicsCompare.shared_case_plan("networkprofile")
	check(profile_plan.size()==3 and profile_plan==quick_plan.slice(0,3),"NETWORK profile selects only three live workloads")
	quick_runner._shared_tier = "networkprofile"
	check(quick_runner._warmup_duration_us()==1000000 and quick_runner._sample_duration_us()==10000000,"NETWORK profile samples ten seconds")
	var profile_problem := quick_runner.prepare_case(profile_plan[1])
	check(profile_problem.is_empty(),"NETWORK profiler reconstructed fixture: "+profile_problem)
	if profile_problem.is_empty():
		quick_runner._begin_network_capture()
		var before: int = quick_runner.app.station_session.state.elapsed_seconds()
		var pubs := quick_runner.publications
		quick_runner.app.station_session.advance(1.0)
		var captured := quick_runner._end_network_capture()
		var names: Array = []
		for scope in captured.scopes:
			names.append(scope.scope)
		check(captured.steps.count==quick_runner.app.station_session.state.elapsed_seconds()-before and quick_runner.publications==pubs+1,"NETWORK profile measures actual station step and publication")
		for scope_name in ["station.step","session.readings_publication","network.full_readings","network.readings_nodes","network.readings_edges","ui.network_selection_refresh","ui.network_map_refresh","ui.network_register_refresh"]:
			check(scope_name in names,"NETWORK profiler records "+scope_name)
		check(quick_runner.app.station_session.state.profiler==null and quick_runner._network_capture==null,"NETWORK profile detaches after sample")
	quick_runner.queue_free()
	await process_frame
	if is_instance_valid(unrelated_app) and unrelated_app_was_visible:
		unrelated_app.show()

func _test_logistics_debug() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	var original: State = app.station_session.state
	var initial := original.export_state()
	app._dispatch(7)
	app._open_debug_view()
	check(_start_debug_scenario(app, "MIXED FLEET") and app.page == "logistics_service", "Developer mixed preset opens service center")
	check(app.station_session.logistics_debug_preset() == "mixed" and not app.station_session.is_config_paused() and app.shell.time_status.text.begins_with("TEST / "), "Developer test resumes with global marker")
	check(app._debug_workspace.scenario == "test_logistics_mixed" and app._debug_workspace.category == "", "Launched scenario selection retained while leaving CONFIG")
	var service: ServiceCenterPage = app._logistics_page
	_tap_button_signals(service.hit_buttons["IBAY-01:slot:0"])
	check(not service.hit_buttons["IBAY-01:retrieve"].disabled and not service.hit_buttons["IBAY-01:abandon"].disabled, "Developer test exposes real recovery actions")
	_tap_button_signals(service.hit_buttons["IBAY-01:retrieve"])
	check(app.station_session.state.logistics.drone_docked_state("ID-01") == "RETRIEVING", "Developer test uses real session command")
	app._dispatch(7)
	app._open_debug_view()
	check(_start_debug_scenario(app, "FLEET LOSS") and app.page == "logistics_service", "Developer switches preset")
	service = app._logistics_page
	check(not service._readings.bays[Logistics.REPAIR_BAY].available and not service._readings.material.operational, "Developer fleet loss exposes observed faults only")
	check(service.hit_buttons["RBAY-01:slot:0"].disabled and not service.hit_buttons["RBAY-01:build"].visible, "Developer unavailable slot cannot expose build")
	app.station_session.advance(300.0)
	var vacant: Button = service.hit_buttons["RBAY-01:slot:0"]
	var build: Button = service.hit_buttons["RBAY-01:build"]
	_tap_button_signals(vacant)
	check(service.selected_id == "RBAY-01:slot:0" and build.visible and not build.disabled, "Developer observed vacant slot exposes build")
	var cancel: Button = service.hit_buttons["RBAY-01:cancel"]
	check(not cancel.visible and cancel.disabled, "Developer vacant slot exposes BUILD without CANCEL")
	var before: Dictionary = app.station_session.state.export_state()
	build.button_down.emit()
	_tap_button_signals(service.hit_buttons["RBAY-01:slot:1"])
	_tap_button_signals(service.hit_buttons["RBAY-01:abandon"])
	check(cancel.visible and not cancel.disabled and not build.visible and build.disabled, "Developer abandonment confirmation exposes CANCEL without BUILD")
	build.button_up.emit()
	build.pressed.emit()
	check(app.station_session.state.export_state() == before, "Developer held BUILD cannot activate after selection and confirmation change")
	_tap_button_signals(cancel)
	_tap_button_signals(vacant)
	_tap_button_signals(build)
	check(service._readings.bays[Logistics.REPAIR_BAY].slots[0].state == "BUILDING" and not build.visible and build.disabled, "Developer build reserves slot through real command")
	app._dispatch(7)
	var save_button: Button
	for child in app.shell.content.find_children("*", "Button", true, false):
		if child.text == "SAVE / LOAD":
			save_button = child as Button
	check(is_instance_valid(save_button) and save_button.disabled, "Developer active test visibly disables gameplay save/load")
	app._configuration_action("session")
	check(not app._session_view_open, "Developer active test rejects direct save/load navigation")
	app._open_debug_view()
	check(_press_config_button(app, "COMMS / WEATHER"), "Active isolated test can open a different category")
	var weather_disabled := 0
	var end_enabled := false
	for child in app.shell.content.find_children("*", "Button", true, false):
		if child.text in ["TRIGGER WEATHER", "CANCEL WEATHER"] and child.disabled:
			weather_disabled += 1
		elif child.text == "END TEST":
			end_enabled = not child.disabled
	check(weather_disabled == 2 and end_enabled, "Weather unavailable in isolated test but END TEST remains enabled")
	check(_press_config_button(app, "END TEST") and app.page == "settings" and app._debug_view_open and app._debug_workspace.category == "weather", "Developer ends test from a different category without leaving it")
	check(app.station_session.state == original and original.export_state() == initial and not app.shell.time_status.text.begins_with("TEST / "), "Developer end restores original and removes marker")
	app._dispatch(9)
	check(app._debug_view_open and app._debug_workspace.category == "", "Restored test category returns to hub")
	app._dispatch(9)
	var save_enabled := false
	for child in app.shell.content.find_children("*", "Button", true, false):
		if child.text == "SAVE / LOAD":
			save_enabled = not child.disabled
	check(save_enabled, "Developer end restores gameplay save/load entry")
	app.queue_free()
	await process_frame

func _test_shared_softkey_holds() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	app.station_session.set_physics_process(false)
	app._open_electrical_controls("geo", "GT-01")
	await process_frame
	await process_frame
	var model = app.station_session.state.electrical
	var before: Dictionary = model.readings()
	var open_button: Button = app._electrical_controls._operation_buttons[3]
	var point := open_button.get_global_rect().get_center()
	_left_button(point, true)
	check(open_button.button_pressed, "Viewport captures the direct OPEN press")
	app._electrical_controls.select_device("GT-02")
	_left_button(point, false)
	check(model.readings() == before, "UI-001 release cannot open the replacement generator")
	app.station_session.electrical_command("close", "GT-02")
	_left_button(point, true)
	app._electrical_controls.select_device("GT-01")
	app._electrical_controls.select_device("GT-02")
	_left_button(point, false)
	check(model.readings() == before, "UI-001 returning to the first binding does not restore the canceled press")
	app.station_session.electrical_command("close", "GT-02")
	var notifications := [0]
	app.station_session.readings_changed.connect(func() -> void: notifications[0] += 1)
	_left_button(point, true)
	check(app.station_session.electrical_command("stop", "GT-02").accepted and app._electrical_controls._operation_buttons[2].text == "START", "Change an independent command while OPEN is held")
	app.station_session.advance(1.0)
	var notified: int = notifications[0]
	_left_button(point, false)
	check(not model.readings().generators[1].connected and model.readings().generators[0].connected and notifications[0] == notified + 1, "An unchanged OPEN issues exactly one command after refresh")
	app.page = "power_management"
	app._render()
	await process_frame
	await process_frame
	var session = app.station_session
	check(session.hf_command("channel", "B").accepted, "Select the unreceivable HF channel")
	check(session.hf_command("rack", "NET-01").accepted, "Configure a ready HF processor")
	check(session.hf_command("connect").accepted, "Start timed HF acquisition")
	session.advance(11.0)
	app.page = "hf_link"
	app._render()
	await process_frame
	await process_frame
	var connect_button: Button = app._hf_link._connect_button
	point = connect_button.get_global_rect().get_center()
	check(connect_button.text == "DROP SESSION" and not connect_button.disabled and session.state.hf_link.readings().state == "ACQUIRING", "HF acquisition exposes DROP SESSION before timeout")
	_left_button(point, true)
	check(connect_button.button_pressed, "Viewport captures the direct HF DROP SESSION press")
	session.advance(1.0)
	check(connect_button.text == "CONNECT" and session.state.hf_link.readings().state == "FAILED", "Elapsed timeout replaces DROP with CONNECT")
	_left_button(point, false)
	check(session.state.hf_link.readings().state == "FAILED", "UI-001 expired DROP cannot restart HF on release")
	if session.state.hf_link.readings().state == "ACQUIRING":
		session.hf_command("disconnect")
	_comms_click(point)
	check(session.state.hf_link.readings().state == "ACQUIRING", "A fresh CONNECT click still starts HF")
	app.queue_free()
	await process_frame

func _test_auxiliary_apply_hold() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	app.station_session.set_physics_process(false)
	app.page = "auxiliary"
	app._render()

	var auxiliary = app._auxiliary_page
	auxiliary.inspect_local("AUX-DG")
	await process_frame
	await process_frame
	_comms_click(auxiliary._source_buttons["PV"].get_global_rect().get_center())
	await process_frame
	var point: Vector2 = auxiliary._apply_button.get_global_rect().get_center()
	var before: Dictionary = app.station_session.state.electrical.readings()
	check(auxiliary._pending_route == "PV", "AUX-DG has a pending PV route")
	_left_button(point, true)
	auxiliary._source_buttons["AUX-01"].pressed.emit()
	await process_frame
	check(auxiliary._pending_route == "AUX-01" and auxiliary._apply_button.get_global_rect().has_point(point), "Direct route selection changes the candidate under held APPLY ROUTE")
	_left_button(point, false)
	check(app.station_session.state.electrical.readings() == before, "UI-002 releasing held APPLY cannot commit a replacement route")
	_comms_click(auxiliary._apply_button.get_global_rect().get_center())
	check(auxiliary._local_record().route == "AUX-01" and auxiliary._pending_route.is_empty(), "Fresh APPLY commits the displayed candidate")
	app.queue_free()
	await process_frame

func _test_alert_inspection_hold() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	var session = app.station_session
	session.set_physics_process(false)
	check(session.state.environment.set_conditions(4.0, 0.0), "Set warm fixture weather")
	check(session.satellite_command("heater", "SAT-01", "DE-ICE").accepted, "Thaw the initially interlocked antenna")
	session.advance(114.0)
	app._open_alert_register()
	await process_frame
	await process_frame
	var register = app._alert_register
	var point: Vector2 = register._inspect.get_global_rect().get_center()
	check(register.selected_key() == "communications.antenna/SAT-01/ICE", "The antenna condition is selected before thaw")
	_left_button(point, true)
	session.advance(1.0)
	check(register.selected_key() == "station/EXTERNAL_COMMS" and not register._inspect.disabled, "Thaw clears the selected alert while another inspection remains available")
	_left_button(point, false)
	check(app.page == "alerts", "ALERT-002 release cannot inspect a replacement alert")
	_comms_click(point)
	check(app.page == "communications", "A fresh INSPECT follows the selected alert destination")
	app.queue_free()
	await process_frame

func _test_satellite_command_holds() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	var session = app.station_session
	session.set_physics_process(false)
	var satellites = session.state.satellites
	var data = satellites.data_session("SAT-01")
	check(session.satellite_command("target", "SAT-01", "ORB-01").accepted, "Configure the first orbital target")
	app._communications_selection = "SAT-01"
	app.page = "satellite"
	app._render()

	await process_frame
	await process_frame
	var antenna = app._satellite
	check(antenna._face.size == Vector2(960,450) and antenna._sky.instrument_face and antenna._sky.size == Vector2(334,327), "Live SAT CTRL adopts accepted instrument geometry and pointing face")
	check(antenna._holder.get_global_rect().grow(0.5).encloses(antenna._face.get_global_rect()), "Live SAT CTRL fits allocated workspace")
	check(antenna.RecessPaint == preload("res://ui/instrumentation/recessed_screen.gd"),"SAT CTRL uses the shared accepted COMMS recess profile")
	for display in [antenna.SKY_DISPLAY,antenna.CONTACT_DISPLAY,antenna.CONFIGURED_DISPLAY]:
		var strip: Rect2 = antenna.RecessPaint.strip_rect(display,2.0,true)
		check(display.encloses(strip) and is_equal_approx(strip.position.y,display.position.y+1.0),"SAT CTRL deep screen left wall reaches upper lip")
	check(antenna.SKY_DISPLAY.grow(-2).encloses(Rect2(antenna._sky.position,antenna._sky.size)) and not antenna.RecessPaint.strip_rect(antenna.SKY_DISPLAY,2.0,true).intersects(Rect2(antenna._sky.position,antenna._sky.size)),"SAT CTRL sky renderer clears recess wall without changing plot geometry")
	check(antenna._register_style("display","display",true,true).bg_color == Palettes.color(antenna.palette_id,"background"),"Idle contact rows blend into the shared screen face")
	check(antenna.FEEDBACK_FRAME.encloses(Rect2(antenna._result.position,antenna._result.size)) and antenna.FEEDBACK_FRAME.encloses(Rect2(antenna._path_summary.position,antenna._path_summary.size)), "SAT CTRL command and session readouts share recessed footer")
	check(not Rect2(antenna._result.position,antenna._result.size).intersects(Rect2(antenna._path_summary.position,antenna._path_summary.size)), "SAT CTRL footer readouts remain separate")
	check(antenna.CONSOLE.encloses(antenna.MODE_FRAME) and antenna.CONSOLE.encloses(antenna.POINTING_FRAME) and antenna.CONSOLE.encloses(antenna.RECEIVER_FRAME) and not antenna.MODE_FRAME.intersects(antenna.POINTING_FRAME) and not antenna.POINTING_FRAME.intersects(antenna.RECEIVER_FRAME), "SAT CTRL expanded instruments remain disjoint")
	check(is_equal_approx(antenna._rack_box.position.y-antenna.PATH.position.y,antenna.PATH.end.y-antenna._rack_box.get_rect().end.y), "SAT CTRL path has balanced vertical margins")
	check(antenna._face.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR and antenna._target.get_theme_font_size("font_size") == 11 and antenna._receiver.get_theme_font_size("font_size") == 11, "SAT CTRL small operational text uses readable size and scaled text filtering")
	for path_node in [antenna._rack_box,antenna._terminal_box,antenna._orb_box]:
		check(antenna.PATH.encloses(Rect2(path_node.position,path_node.size)), "SAT CTRL live path fits right-side header")
	for row in antenna._smart_rows:
		check(antenna.CONTACT_DISPLAY.grow(-3).encloses(Rect2(row.position,row.size)), "SAT CTRL live register rows fit recessed display")
	var track_button: Button = antenna._track_button
	var point := track_button.get_global_rect().get_center()
	_left_button(point, true)
	check(track_button.button_pressed, "Viewport captures SAT CTRL TRACK")
	check(session.satellite_command("target", "SAT-01", "ORB-02").accepted, "Replace the target while TRACK is held")
	check(antenna._unit.target == "ORB-02" and track_button.text == "TRACK", "ORB-02 keeps TRACK available with its original caption")
	_left_button(point, false)
	check(not antenna._unit.track_requested, "UI-001 held SAT CTRL TRACK cannot start tracking the replacement orbit")
	if antenna._unit.track_requested:
		session.satellite_command("hold", "SAT-01")

	point = antenna._track_button.get_global_rect().get_center()
	_left_button(point, true)
	check(antenna._track_button.button_pressed, "Viewport captures the direct TRACK button")
	check(session.satellite_command("target", "SAT-01", "ORB-01").accepted, "Change target during held TRACK")
	check(session.satellite_command("target", "SAT-01", "ORB-02").accepted, "Restore target during held TRACK")
	check(antenna._unit.target == "ORB-02", "Native target changes return to the original orbit before release")
	_left_button(point, false)
	check(not antenna._unit.track_requested, "UI-001 target round trip cancels direct TRACK")
	if antenna._unit.track_requested:
		session.satellite_command("hold", "SAT-01")
	check(session.satellite_command("target", "SAT-01", "ORB-01").accepted, "Select first orbital target")
	point = track_button.get_global_rect().get_center()
	_left_button(point, true)
	check(session.satellite_data_command("rack", "SAT-01", "NET-02").accepted, "Change processor through its model command while TRACK is held")
	check(data.rack == "NET-02", "Processor assignment leaves the orbital target in place")
	session.advance(1.0)
	_left_button(point, false)
	check(antenna._unit.track_requested and antenna._unit.target == "ORB-01", "TRACK survives an unrelated processor assignment and telemetry refresh")
	if not antenna._unit.track_requested:
		session.satellite_command("track", "SAT-01")
	check(session.satellite_command("heater", "SAT-01", "DE-ICE").accepted, "Prepare carrier acquisition")
	session.advance(185.0)
	check(data.can_connect() and not antenna._session_button.disabled and antenna._session_button.text == "CONNECT", "SAT CTRL exposes the actual session eligibility")
	# Same command stays bound to the exact target and processor.
	var ctrl_connect: Button = antenna._session_button
	ctrl_connect.button_down.emit()
	check(session.satellite_data_command("rack", "SAT-01", "NET-01").accepted, "Replace processor while CONNECT is held")
	ctrl_connect.pressed.emit()
	check(not data.active(), "Held CTRL CONNECT rejects a changed processor")
	check(session.satellite_data_command("rack", "SAT-01", "NET-02").accepted, "Restore processor without leaving SAT CTRL")
	_comms_button(ctrl_connect)
	check(data.active() and antenna._session_button.text == "DROP" and app.page == "satellite", "Direct SAT CTRL CONNECT starts timed registration in place")
	_comms_button(ctrl_connect)
	check(not data.active() and antenna._session_button.text == "CONNECT", "Direct SAT CTRL DROP releases the same session")
	antenna._terminal_box.pressed.emit()
	await process_frame
	await process_frame
	check(app.page == "satellite_data" and data.can_connect(), "SAT DATA has carrier lock and a ready processor")
	var connect_tile: Button = app._satellite_data._session_button
	point = connect_tile.get_global_rect().get_center()
	_left_button(point, true)
	check(connect_tile.button_pressed, "Viewport captures SAT DATA CONNECT")
	check(session.satellite_data_command("rack", "SAT-01", "NET-01").accepted, "Replace the rack during held CONNECT")
	check(data.rack == "NET-01" and connect_tile.text == "CONNECT", "Native NET-01 preserves CONNECT eligibility")
	_left_button(point, false)
	check(not data.active(), "UI-001 held SAT DATA CONNECT cannot register on a replacement processor")
	if data.active():
		session.satellite_data_command("disconnect", "SAT-01")

	var connect_button: Button = app._satellite_data._session_button
	point = connect_button.get_global_rect().get_center()
	_left_button(point, true)
	check(connect_button.button_pressed, "Viewport captures the direct CONNECT button")
	check(session.satellite_data_command("rack", "SAT-01", "NET-02").accepted, "Replace with the alternate rack while CONNECT is held")
	check(data.rack == "NET-02" and not connect_button.disabled, "Native NET-02 keeps direct CONNECT enabled")
	_left_button(point, false)
	check(not data.active(), "UI-001 direct SAT DATA CONNECT rejects a replacement processor")
	if data.active():
		session.satellite_data_command("disconnect", "SAT-01")
	_left_button(point, true)
	check(session.satellite_command("heater", "SAT-01", "ANTI-ICE").accepted, "Change a heater setting without changing the connection path")
	session.advance(1.0)
	_left_button(point, false)
	check(data.readings().state == "REGISTERING" and data.rack == "NET-02", "Direct CONNECT survives unrelated heater and telemetry changes")
	session.advance(3.0)
	check(data.readings().state == "LINKED" and app._satellite_data._rate.text.ends_with("KiB/s"), "COMMS-001 SAT DATA displays capacity as soon as registration completes")
	app.queue_free()
	await process_frame

func _test_comms_command_holds() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	var session = app.station_session
	session.set_physics_process(false)
	check(session.satellite_command("target", "SAT-01", "ORB-01").accepted, "Configure COMMS tracking target")
	app._communications_selection = "SAT-01"
	app.page = "communications"
	app._render()

	await process_frame
	await process_frame
	var comms = app._communications

	var tile: Button = comms._controls["SAT-01/track"]
	var point := tile.get_global_rect().get_center()
	_left_button(point, true)
	check(tile.button_pressed and tile.text == "TRACK", "Viewport captures COMMS TRACK on its contextual bank")
	check(session.satellite_command("target", "SAT-01", "ORB-02").accepted, "Change target during held COMMS TRACK")
	check(comms._sat_snapshot["SAT-01"].target == "ORB-02" and tile.text == "TRACK", "Native COMMS target cycling preserves the TRACK caption")
	_left_button(point, false)
	check(not comms._sat_snapshot["SAT-01"].track_requested, "UI-001 COMMS TRACK cannot operate a replacement orbit")
	if comms._sat_snapshot["SAT-01"].track_requested:
		session.satellite_command("hold", "SAT-01")
	check(session.satellite_command("target", "SAT-01", "ORB-01").accepted, "Restore first target")
	_left_button(point, true)
	check(session.satellite_data_command("rack", "SAT-01", "NET-01").accepted, "Assign a rack while COMMS TRACK is held")
	session.advance(1.0)
	_left_button(point, false)
	check(comms._sat_snapshot["SAT-01"].track_requested, "COMMS TRACK survives an unrelated rack assignment and readings refresh")
	if not comms._sat_snapshot["SAT-01"].track_requested:
		session.satellite_command("track", "SAT-01")
	check(session.satellite_command("heater", "SAT-01", "DE-ICE").accepted, "De-ice for the COMMS connection fixture")
	session.advance(185.0)
	var data = session.state.satellites.data_session("SAT-01")
	var connect_button: Button = comms._controls["SAT-01/connect"]
	point = connect_button.get_global_rect().get_center()
	_left_button(point, true)
	check(connect_button.button_pressed and data.can_connect(), "Viewport captures direct COMMS satellite CONNECT")
	check(session.satellite_data_command("rack", "SAT-01", "NET-02").accepted and data.can_connect(), "Replace the COMMS connection processor without changing the instrument")
	_left_button(point, false)
	check(not data.active(), "UI-001 COMMS satellite CONNECT cannot register on the replacement processor")
	if data.active():
		session.satellite_data_command("disconnect", "SAT-01")
	_comms_click(point)
	check(data.readings().state == "REGISTERING" and data.rack == "NET-02", "A fresh COMMS CONNECT uses the displayed processor")

	var hf = session.state.hf_link
	check(session.state.hf_link.readings().channel == "A" and session.hf_command("rack", "NET-01").accepted, "Configure HF on a free processor")
	comms.select_device("HF-01")
	tile = comms._controls["HF-01/connect"]
	point = tile.get_global_rect().get_center()
	_left_button(point, true)
	check(tile.button_pressed and tile.text == "CONNECT", "Viewport captures COMMS HF CONNECT")
	check(session.hf_command("channel", "B").accepted, "Replace HF channel while CONNECT is held")
	check(hf.readings().channel == "B" and tile.text == "CONNECT", "Native HF channel change preserves CONNECT eligibility")
	_left_button(point, false)
	check(not hf.active(), "UI-001 COMMS HF CONNECT cannot use a replacement channel")
	if hf.active():
		session.hf_command("disconnect")
	_left_button(point, true)
	check(session.satellite_command("heater", "SAT-01", "ANTI-ICE").accepted, "Change unrelated satellite configuration during HF hold")
	session.advance(1.0)
	_left_button(point, false)
	check(hf.active() and hf.readings().channel == "B", "COMMS HF CONNECT survives unrelated satellite and telemetry changes")
	app.queue_free()
	await process_frame

func _route(routes: Array, id: String) -> Dictionary:
	for route in routes:
		if route.id == id:
			return route
	return {}

func _has_route(routes: Array, id: String) -> bool:
	return not _route(routes, id).is_empty()

func _drag_distribution(instrument: Control, from: Vector2, to: Vector2, cancel: bool) -> void:
	var scale := minf(instrument.size.x / 960.0, instrument.size.y / 450.0)
	var origin: Vector2 = instrument.canvas_origin(scale)
	check(is_zero_approx(origin.x), "Distribution register remains left anchored")
	var before: Dictionary = instrument._snapshot.duplicate(true)
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_LEFT
	button.position = origin + from * scale
	button.pressed = true
	instrument._gui_input(button)
	var motion := InputEventMouseMotion.new()
	motion.position = origin + to * scale
	instrument._gui_input(motion)
	check(before == instrument._snapshot, "Drag preview does not change allocation")
	if cancel:
		_right_click()
	button.position = motion.position
	button.pressed = false
	instrument._gui_input(button)

func _wheel_distribution(instrument: Control, point: Vector2, button: int) -> void:
	var scale := minf(instrument.size.x / 960.0, instrument.size.y / 450.0)
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.position = instrument.canvas_origin(scale) + point * scale
	event.pressed = true
	instrument._gui_input(event)

func _click_equipment_diagram(diagram: Control, point: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = diagram._origin() + point * diagram._scale()
	event.pressed = true
	diagram._gui_input(event)
	event.pressed = false
	diagram._gui_input(event)

func _click_schematic(schematic: Control, point: Vector2, double_click: bool = false) -> void:
	var scale := minf(schematic.size.x / 960.0, schematic.size.y / 450.0)
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	var origin := (schematic.size - Vector2(960, 450) * scale) * 0.5
	if schematic.has_method("canvas_origin"):
		origin = schematic.canvas_origin(scale)
	event.position = origin + point * scale
	event.pressed = true
	event.double_click = double_click
	schematic._gui_input(event)
	event.pressed = false
	event.double_click = false
	schematic._gui_input(event)

func _click_balance(app: Control) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	# Detail instruments expose the shared annunciator as a separate header.
	# The root Electrical overview owns the same hit region on its schematic.
	if is_instance_valid(app._balance_header):
		var header: Control = app._balance_header
		event.position = ElectricalOverview.diagnostic_rect(header.size.x).get_center() * ElectricalOverview.header_scale(header.size.x)
		header.gui_input.emit(event)
		event.pressed = false
		header.gui_input.emit(event)
		return
	if is_instance_valid(app._electrical_overview):
		var schematic: Control = app._electrical_overview
		event.position = ElectricalOverview.diagnostic_rect(schematic.size.x).get_center() * ElectricalOverview.header_scale(schematic.size.x)
		schematic._gui_input(event)
		event.pressed = false
		schematic._gui_input(event)

# Exercise the actual shared container geometry independently of the headless
# window size. The two logical aspect ratios cover all three target displays.
func _press_config_button(app: Control, caption: String) -> bool:
	for child in app.shell.content.find_children("*", "Button", true, false):
		var button := child as Button
		if button != null and button.text == caption:
			_tap_button_signals(button)
			return true
	return false

# Navigate real selector controls, then launch through the single native command.
func _start_debug_scenario(app: Control, caption: String) -> bool:
	if app._debug_workspace.category != "logistics":
		if not str(app._debug_workspace.category).is_empty():
			if not _press_config_button(app, "BACK / DEBUG"):
				return false
		if not _press_config_button(app, "LOGISTICS"):
			return false
	for facility in ConfigurationPage.DEBUG_FACILITIES:
		var definition: Array = ConfigurationPage.DEBUG_FACILITIES[facility]
		for spec in definition[1]:
			if spec[1] == caption:
				if not _press_config_button(app, definition[0]) or not _press_config_button(app, caption):
					return false
				if app._debug_workspace.scenario != spec[0]:
					return false
				return _press_config_button(app, "START TEST" if app.station_session.logistics_debug_preset().is_empty() else "RESTART TEST")
	return false

func _test_execution_indicator() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	app.station_session.set_physics_process(false)
	var session = app.station_session
	var indicator = app.shell.execution_indicator
	var phase: int = indicator.phase
	var publications := [0]
	session.readings_changed.connect(func() -> void: publications[0] += 1)
	check(not app._execution_timer.is_stopped() and is_equal_approx(app._execution_timer.wait_time, 0.35), "COMP ACT uses bounded timer")
	app._sample_execution()
	check(indicator.phase == phase and publications[0] == 0, "No execution means no phase or publication")
	session.set_time_rate(1)
	session.advance_realtime(0.35)
	var published: int = publications[0]
	app._sample_execution()
	phase = (phase + 1) % 128
	check(indicator.phase == phase and publications[0] == published, "Accepted fractional advancement drives one bit without publishing readings")
	app._sample_execution()
	check(indicator.phase == phase, "Repeated sample without advancement is inert")
	session.set_time_rate(5)
	session.advance_realtime(0.35)
	app._sample_execution()
	phase = (phase + 1) % 128
	check(indicator.phase == phase, "5x still advances at most one bit per sample")
	app._dispatch(7)
	check(session.is_config_paused() and app._execution_timer.is_stopped() and indicator.phase == phase, "CONFIG stops execution motion immediately")
	session.advance_realtime(1.0)
	app._sample_execution()
	check(indicator.phase == phase, "Paused session cannot animate")
	app._dispatch(0)
	check(not session.is_config_paused() and not app._execution_timer.is_stopped() and app.shell.execution_indicator == indicator, "Leaving CONFIG retains the same widget and phase")
	app._sample_execution()
	check(indicator.phase == phase, "Resume has no catch-up")
	session.advance_realtime(0.35)
	app._sample_execution()
	phase = (phase + 1) % 128
	check(indicator.phase == phase, "Actual resumed execution advances")
	session.set_config_paused(true)
	check(app._execution_timer.is_stopped(), "External frozen benchmark pause stops timer")
	session.set_config_paused(false)
	app.hide()
	check(app._execution_timer.is_stopped(), "Hidden shell stops sampling")
	session.advance_realtime(0.35)
	app.show()
	app._sample_execution()
	check(indicator.phase == phase and not app._execution_timer.is_stopped(), "Visible shell resumes without replaying hidden advancement")
	app.queue_free()
	await process_frame

func _test_footer_time_toggle() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	app.station_session.set_physics_process(false)
	await process_frame
	await process_frame
	var session = app.station_session
	var workspace: Control = app.shell.content.get_child(0)
	var time_button: Button = app.shell.time_status
	_comms_click(time_button.get_global_rect().get_center())
	check(session.time_rate() == 5 and time_button.text == "TIME 5×" and app.shell.content.get_child(0) == workspace, "Live time toggle changes rate without rebuilding instrument")
	_comms_click(time_button.get_global_rect().get_center())
	check(session.time_rate() == 1 and time_button.text == "TIME 1×", "Live toggle returns to 1x")
	app._dispatch(7)
	await process_frame
	await process_frame
	_comms_click(time_button.get_global_rect().get_center())
	check(session.time_rate() == 5 and session.is_config_paused() and time_button.text == "PAUSED / 5×", "Footer toggle in CONFIG selects rate without resuming")
	app._dispatch(0)
	check(session.time_rate() == 5 and not session.is_config_paused(), "Resume uses selected rate")
	app._dispatch(7)
	check(_press_config_button(app, "1×") and session.time_rate() == 1 and time_button.text == "PAUSED / 1×", "CONFIG and footer share one rate setting")
	app.queue_free()
	await process_frame

func _station_clock_caption(stamp: Dictionary, date_visible: bool) -> String:
	var caption := "%02d:%02d:%02d" % [stamp.hour, stamp.minute, stamp.second]
	if date_visible:
		caption += "  %04d-%02d-%02d" % [stamp.year, stamp.month, stamp.day]
	return caption

func _test_footer_station_clock() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	app.station_session.set_physics_process(false)
	await process_frame
	await process_frame
	var session = app.station_session
	var clock = app.shell.station_clock
	var stamp: Dictionary = session.state.station_datetime()
	check(clock.visible and clock.text == _station_clock_caption(stamp, false) and app._overview._clock.text.contains(clock.text), "Footer clock uses MAIN station time")
	var publications := [0]
	session.readings_changed.connect(func() -> void: publications[0] += 1)
	var before_rate: int = session.time_rate()
	_comms_click(clock.get_global_rect().get_center())
	await process_frame
	check(clock.show_date and clock.text == _station_clock_caption(stamp, true) and session.time_rate() == before_rate and publications[0] == 0, "Clock click toggles date only")
	session.advance(1.0)
	check(clock.text == _station_clock_caption(session.state.station_datetime(), true), "Clock follows accepted station seconds")
	app._dispatch(2)
	check(app.shell.station_clock == clock and clock.show_date, "Clock and display mode persist across navigation")
	app._select_time_rate(5)
	session.advance_realtime(1.0)
	check(clock.text == _station_clock_caption(session.state.station_datetime(), true), "Clock follows accelerated station time")
	app._dispatch(7)
	await process_frame
	await process_frame
	var paused_caption: String = clock.text
	session.advance_realtime(1.0)
	check(clock.text == paused_caption and session.is_config_paused(), "Clock freezes in CONFIG")
	_comms_click(clock.get_global_rect().get_center())
	check(not clock.show_date and clock.text == _station_clock_caption(session.state.station_datetime(), false) and session.is_config_paused(), "Clock format can change while paused without resuming")
	app._dispatch(0)
	check(not session.is_config_paused() and session.time_rate() == 5, "Clock interaction preserves selected speed")
	app.queue_free()
	await process_frame

func _test_baked_debug_switch() -> void:
	# The baked skin remains independent of the revised live foreground.
	var profile_files := DirAccess.get_files_at(ShellProfile.DIRECTORY)
	var current_hashes := ShellProfile.source_hashes()
	var profile_count := 0
	for filename in profile_files:
		if not filename.ends_with(".tres"):
			continue
		profile_count += 1
		var text := FileAccess.get_file_as_string(ShellProfile.DIRECTORY.path_join(filename))
		for path in ShellProfile.SOURCES:
			check(text.contains('"%s": "%s"' % [path, current_hashes[path]]), "Installed shell profile retains current source fingerprint: " + filename + " / " + path)
	check(profile_count >= 36, "All native shell profiles remain present")
	for extent in [Vector2(139, 38), Vector2(145, 38)]:
		for caption in ["UNREAD 1", "UNREAD 22", "UNREAD 999"]:
			var normal := TactileKey.context_detail_layout(extent, Palettes.technical_font(), caption, false)
			var pressed := TactileKey.context_detail_layout(extent, Palettes.technical_font(), caption, true)
			var text_rect: Rect2 = normal.text_area
			var lamp: Rect2 = normal.lamp
			check(lamp.position.x >= 32 and lamp.end.x < text_rect.position.x and text_rect.end.x <= extent.x - 7 and text_rect.size.x >= ceilf(Palettes.technical_font().get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x), "Unread lamp and complete count fit right foreground lane")
			check(pressed.baseline == normal.baseline + 1 and pressed.lamp.position.y == lamp.position.y + 1 and pressed.text_area.position.y == text_rect.position.y + 1, "Unread caption and lamp follow tactile depression")
	var main_script = preload("res://ui/main.gd")
	check(main_script.default_baked_rendering(PackedStringArray(),true), "Graphical startup requests baking without CLI flags")
	check(main_script.default_baked_rendering(PackedStringArray(["--shell-baked"]),true), "Legacy baked flag remains compatible")
	check(not main_script.default_baked_rendering(PackedStringArray(["--shell-procedural"]),true), "Explicit procedural startup override")
	check(not main_script.default_baked_rendering(PackedStringArray(["--shell-baked","--shell-procedural"]),true), "Procedural override takes precedence")
	check(not main_script.default_baked_rendering(PackedStringArray(),false) and not main_script.default_baked_rendering(PackedStringArray(["--shell-baked"]),false), "Headless startup stays procedural")
	check(main_script.default_data_baking(PackedStringArray(), true) and main_script.default_data_baking(PackedStringArray(["--data-baked", "--data-compact-baked"]), true), "DATA graphical default and legacy opt-ins")
	check(not main_script.default_data_baking(PackedStringArray(["--data-baked","--data-procedural"]), true) and not main_script.default_data_baking(PackedStringArray(), false), "DATA procedural override and headless fallback")
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	var state: State = app.station_session.state
	var initial := state.export_state()
	var content: Node = app.shell.content.get_child(0)
	var original_page: String = app.page
	var original_pause: bool = app.station_session.is_config_paused()
	check(not app._baked_rendering_requested and not app.shell._baked_pilot, "Headless app startup uses native rendering")
	var key := InputEventKey.new()
	key.keycode = KEY_P
	key.pressed = true
	app._input(key)
	check(app._baked_rendering_requested and app.shell._baked_pilot, "P requests baked skins without navigation")
	key.echo = true
	app._input(key)
	check(app._baked_rendering_requested, "P echo does not toggle")
	key.echo = false
	key.pressed = false
	app._input(key)
	check(app._baked_rendering_requested, "P release does not toggle")
	key.pressed = true
	key.shift_pressed = true
	app._input(key)
	check(app._baked_rendering_requested, "Modified P does not toggle")
	key.shift_pressed = false
	app._input(key)
	check(not app._baked_rendering_requested and not app.shell._baked_pilot, "Second P restores procedural skins")
	check(app.page == original_page and app.shell.content.get_child(0) == content and app.station_session.state == state
		and state.export_state() == initial and app.station_session.is_config_paused() == original_pause,
		"Renderer switch retains current instrument, simulation state and pause")
	app._dispatch(7)
	app._open_debug_view()
	var debug_page: Node = app.shell.content.get_child(0)
	app._configuration_setting("baked_rendering",true)
	check(app._baked_rendering_requested and app.shell._baked_pilot and app.shell.content.get_child(0) == debug_page, "Debug menu shares renderer switch without rebuilding")
	for i in range(4):
		await process_frame
	var status: Dictionary = app._baked_rendering_status()
	check(status.requested and status.total == 12 and status.baked == 0, "Headless missing profile reports fallback rather than baked coverage")
	check(app.shell.status.text.begins_with("BAKED 0/12"), "Renderer switch reports actual coverage in footer")
	app._configuration_setting("baked_rendering",false)
	check(not app._baked_rendering_requested and not app.shell._baked_pilot, "Debug menu restores procedural")
	app.queue_free()
	await process_frame

func _test_configuration_layout() -> void:
	var shell := Shell.new()
	root.add_child(shell)
	shell.time_status.text = "PAUSED / 5×"
	shell.time_status.show()
	shell.status.text = "PREFERENCES SAVED"
	shell.station_clock.set_datetime({"year": 2042, "month": 6, "day": 21, "hour": 12, "minute": 34, "second": 56})
	var captions: Array[String] = ["MAIN", "ELECTRICAL", "COMMS", "TECHNICAL", "LOGISTICS", "DATA", "TACTICAL", "CONFIG", "NETWORK", "BACK"]
	for viewport_size in [Vector2(1024, 600), Vector2(1366.0 * 600.0 / 768.0, 600), Vector2(2560.0 * 600.0 / 1440.0, 600)]:
		shell.size = viewport_size
		for palette in Palettes.IDS:
			shell.apply_palette(palette)
			shell.configure_slots(captions, true, 6)

			shell.set_fps_overlay_enabled(true)
			var config := ConfigurationPage.new(palette, 0, true, 5, false, {}, false, 120, true)
			shell.content.add_child(config)
			await process_frame
			await process_frame
			var workspace: Rect2 = shell.content.get_global_rect()
			for child in config.find_children("*", "Button", true, false):
				var button := child as Button
				check(workspace.encloses(button.get_global_rect()), "CONFIG choice fits workspace: " + button.text)
			check(shell.time_status.get_global_rect().end.y <= shell.buttons[0].get_global_rect().position.y, "Time indicator clears bottom softkeys")
			check(shell.time_status.get_global_rect().end.x <= shell.fps_status.get_global_rect().position.x, "Time and FPS indicators do not overlap")
			check(shell.fps_status.get_global_rect().end.x <= shell.status.get_global_rect().position.x, "FPS indicator does not overlap status")
			var status_recess: Rect2 = shell.fascia.get_global_transform() * shell.status_display_rect()
			check(status_recess.encloses(shell.footer_indicators.get_global_rect()) and status_recess.encloses(shell.status.get_global_rect()), "TIME/FPS and right notice fit B2.1 recess")
			check(absf(shell.footer_indicators.get_global_rect().get_center().x - viewport_size.x * 0.5) <= 1.0, "TIME and FPS are centered independently of notices")
			var execution_rect: Rect2 = shell.execution_indicator.get_global_rect()
			check(shell.footer_row.get_global_rect().encloses(execution_rect) and execution_rect.end.x <= shell.footer_indicators.get_global_rect().position.x, "COMP ACT fits the left footer without displacing centered indicators")
			check(is_equal_approx(execution_rect.size.y, 16.0) and execution_rect.end.y <= shell.buttons[0].get_global_rect().position.y, "Execution housing retains approved height and clears softkeys")
			check(absf(execution_rect.position.x - shell.buttons[0].get_global_rect().position.x) <= 1.0 and absf(execution_rect.size.x - shell.buttons[0].size.x) <= 1.0, "COMP ACT matches MAIN slot width")
			var footer_buttons := shell.footer_row.find_children("*", "Button", true, false)
			check(footer_buttons.size() == 2 and footer_buttons.has(shell.time_status) and footer_buttons.has(shell.station_clock), "Only time and clock format controls are interactive in footer")
			for date_visible in [false, true]:
				if shell.station_clock.show_date != date_visible:
					shell.station_clock.toggle_format()
				await process_frame
				await process_frame
				var clock_rect: Rect2 = shell.station_clock.get_global_rect()
				check(shell.station_clock.visible and status_recess.encloses(clock_rect) and absf(clock_rect.position.x - status_recess.position.x - 4.0) <= 1.0 and clock_rect.end.x <= shell.footer_indicators.get_global_rect().position.x - 4.0, "Station clock format fits inside left recess")
				check(absf(shell.footer_indicators.get_global_rect().get_center().x - viewport_size.x * 0.5) <= 1.0, "Clock format does not move centered controls")

			shell.set_fps_overlay_enabled(false)
			await process_frame
			await process_frame
			check(not shell.fps_status.visible and absf(shell.time_status.get_global_rect().get_center().x - viewport_size.x * 0.5) <= 1.0, "TIME alone is centered when the FPS overlay is off")
			check(shell.fps_status.get_global_rect().end.y <= shell.buttons[0].get_global_rect().position.y, "FPS indicator clears softkeys")
			shell.content.remove_child(config)
			config.queue_free()
			var debug_views: Array = [{"category": ""}]
			for category in ConfigurationPage.DEBUG_CATEGORIES:
				if category == "logistics":
					for facility in ConfigurationPage.DEBUG_FACILITIES:
						debug_views.append({"category": category, "facility": facility, "scenario": ConfigurationPage.DEBUG_FACILITIES[facility][1][0][0]})
				else:
					debug_views.append({"category": category})
			for view in debug_views:
				var debug := ConfigurationPage.new(palette, 0, true, 5, false, {}, false, 120, true, true, false, "handler_material_recovery", true, {}, {"trigger": false, "cancel": false}, view)
				shell.content.add_child(debug)
				await process_frame
				await process_frame
				for child in debug.find_children("*", "Button", true, false):
					check(shell.content.get_global_rect().encloses((child as Button).get_global_rect()), "DEBUG button fits workspace: " + (child as Button).text)
				for child in debug.find_children("*", "Label", true, false):
					check(shell.content.get_global_rect().encloses((child as Label).get_global_rect()), "DEBUG label fits workspace: " + (child as Label).text)
				shell.content.remove_child(debug)
				debug.queue_free()
			var slots: Array[Dictionary] = [
				{"slot": 1, "status": "AVAILABLE", "saved_at": 1796036400, "playable_seconds": 128937},
				{"slot": 2, "status": "INVALID", "error": "UNSUPPORTED SAVE VERSION"},
				{"slot": 3, "status": "EMPTY"},
				{"slot": 4, "status": "AVAILABLE", "saved_at": 1796036400, "playable_seconds": 34},
				{"slot": 5, "status": "EMPTY"}]
			for confirming in ["", "overwrite", "load"]:
				var register := ConfigurationPage.new(palette, 0, true, 5, false, {"slots": slots,
					"selected": 1, "confirming": confirming, "feedback": "LOAD FAILED / INCONSISTENT SUPPLY OR LOCAL READINESS", "failed": true})
				shell.content.add_child(register)
				await process_frame
				await process_frame
				workspace = shell.content.get_global_rect()
				for child in register.find_children("*", "Button", true, false):
					var button := child as Button
					check(workspace.encloses(button.get_global_rect()), "Session register button fits workspace: " + button.text)
				for child in register.find_children("*", "Label", true, false):
					var label := child as Label
					check(workspace.encloses(label.get_global_rect()), "Session register label fits workspace")
				shell.content.remove_child(register)
				register.queue_free()
	shell.queue_free()
	await process_frame

func _test_prepared_shapes() -> void:
	var ink := Color(0.7, 0.3, 0.2, 1.0)
	var background := Color(0.1, 0.1, 0.1, 1.0)
	var line: Array = ["line", Vector2(0, 0), Vector2(5, 0), ink, 1.2]
	var circle: Array = ["circle", Vector2(5, 0), 1.7, Color.WHITE]
	var arrow: Array = ["polygon", PackedVector2Array([Vector2(7, 0), Vector2(3, 3), Vector2(3, -3)]), ink]
	var reversed: Array = ["polygon", PackedVector2Array([Vector2(3, -3), Vector2(3, 3), Vector2(7, 0)]), ink]
	var rect: Array = ["rect", Rect2(4, -2, 8, 4), background, true, -1.0]
	var outline: Array = ["rect", Rect2(4, -2, 8, 4), ink, false, -1.0]
	var source: Array = [line, arrow, circle, rect, outline, reversed, line]
	var original := source.duplicate(true)
	var base := PreparedStroke.prepare(source, true)
	var arrows := PreparedStroke.prepare(source, true, "arrows", {3: true})
	var shapes := PreparedStroke.prepare(source, true, "shapes", {3: true})
	check(source == original and base.commands == PreparedStroke.prepare(source, true, "none", {3: true}).commands, "SHAPES leaves original source and GAUGE comparator unchanged")
	check(arrows.stats.grouped_arrows == 2 and arrows.stats.grouped_backgrounds == 0 and arrows.commands.size() == 4 and arrows.commands[1] == rect, "ARROWS isolates polygon preparation and retains native background")
	check(shapes.commands.size() == 3 and shapes.commands[1] == outline and shapes.stats.grouped_arrows == 2 and shapes.stats.grouped_backgrounds == 1 and shapes.stats.grouped_lines == 2 and shapes.stats.grouped_circles == 1 and shapes.stats.shape_groups == 2 and shapes.stats.triangle_groups == 2, "SHAPES extends ordered runs without crossing outline")
	check(shapes.stats.vertices == 148 and shapes.stats.indices == 312 and shapes.stats.triangles == 104 and shapes.stats.fallback_entries == 1, "SHAPES accounts for variable primitive sizes")
	if shapes.commands.size() == 3 and shapes.commands[0][0] == "triangles" and shapes.commands[2][0] == "triangles":
		var points: PackedVector2Array = shapes.commands[0][2]
		var colors: PackedColorArray = shapes.commands[0][3]
		var indices: PackedInt32Array = shapes.commands[0][1]
		var expected_arrow := Geometry2D.triangulate_polygon(arrow[1])
		check(points.size() == 109 and indices.size() == 255 and points.slice(36, 39) == arrow[1], "Arrow retains native points at variable offset")
		for i in range(3):
			check(indices[54 + i] == 36 + expected_arrow[i] and colors[36 + i] == ink, "Arrow native index order and RGBA")
		check(points.slice(105, 109) == PackedVector2Array([Vector2(4, -2), Vector2(4, 2), Vector2(12, 2), Vector2(12, -2)]) and indices.slice(249, 255) == PackedInt32Array([105, 106, 107, 108, 105, 107]), "Background exact native quad corners and diagonal")
		for i in range(105, 109):
			check(colors[i] == background, "Background retains opaque source color")
		var reverse_indices: PackedInt32Array = shapes.commands[2][1]
		var reverse_points: PackedVector2Array = shapes.commands[2][2]
		check(reverse_points.slice(0, 3) == reversed[1] and reverse_indices.slice(0, 3) == Geometry2D.triangulate_polygon(reversed[1]), "Reversed arrow winding follows native triangulator")
		var line_plan := PreparedStroke.prepare([line, line], true)
		check(reverse_points.slice(3, 39) == line_plan.commands[0][2].slice(0, 36), "Stroke after arrow uses correct offset")
		for i in range(54):
			check(reverse_indices[3 + i] == line_plan.commands[0][1][i] + 3, "Stroke indices after arrow are offset")
	var first_reuse := PreparedStroke.prepare(source, true, "shapes", {3: true}, [])
	var second_reuse := PreparedStroke.prepare(source, true, "shapes", {3: true}, first_reuse.runs)
	check(first_reuse.commands == shapes.commands and first_reuse.stats == shapes.stats and first_reuse.reuse.generated_groups == 2 and second_reuse.commands == shapes.commands and second_reuse.stats == shapes.stats and second_reuse.reuse.reused_groups == 2 and second_reuse.reuse.reused_vertices == shapes.stats.vertices and second_reuse.reuse.reused_indices == shapes.stats.indices, "PREP exact unchanged run reuse and unchanged normal stats")
	var edited := source.duplicate(true)
	edited[0][3] = Color.WHITE
	var edited_plan := PreparedStroke.prepare(edited, true, "shapes", {3: true}, second_reuse.runs)
	var edited_reference := PreparedStroke.prepare(edited, true, "shapes", {3: true})
	check(edited_plan.commands == edited_reference.commands and edited_plan.stats == edited_reference.stats and edited_plan.reuse.generated_groups == 1 and edited_plan.reuse.reused_groups == 1 and source == original, "PREP changed run misses, unaffected run retained")
	var changed_auth := PreparedStroke.prepare(source, true, "shapes", {}, edited_plan.runs)
	var auth_reference := PreparedStroke.prepare(source, true, "shapes")
	check(changed_auth.commands == auth_reference.commands and changed_auth.stats == auth_reference.stats, "PREP changing authorization preserves exact plan")
	var joined := source.duplicate(true)
	joined.remove_at(4)
	var joined_plan := PreparedStroke.prepare(joined, true, "shapes", {3: true}, first_reuse.runs)
	var joined_reference := PreparedStroke.prepare(joined, true, "shapes", {3: true})
	check(joined_plan.commands == joined_reference.commands and joined_plan.stats == joined_reference.stats, "PREP run merge preserves exact plan")
	var bad_arrow: Array = ["polygon", PackedVector2Array([Vector2.ZERO, Vector2.ONE, Vector2(2, 2)]), ink]
	var faded_arrow: Array = ["polygon", arrow[1], Color(ink, 0.4)]
	var bad_rect: Array = ["rect", Rect2(4, -2, -8, 4), background, true, -1.0]
	check(PreparedStroke.arrow_indices(bad_arrow).is_empty() and PreparedStroke.arrow_indices(faded_arrow).is_empty() and not PreparedStroke.eligible_background(bad_rect), "Degenerate/translucent/negative shapes are unsupported")
	var invalid := PreparedStroke.prepare([line, bad_arrow, faded_arrow, rect], true, "shapes", {3: true})
	check(invalid.stats.unsupported_arrows == 2 and invalid.stats.grouped_backgrounds == 0 and invalid.commands == [line, bad_arrow, faded_arrow, rect], "Unsupported and isolated shapes retain native order")
	check(PreparedStroke.prepare([line, rect, rect], true, "shapes", {1: true}).commands == [line, rect, rect], "Never break consecutive native fill run")
	check(PreparedStroke.prepare([line, rect], true, "shapes").commands == [line, rect] and PreparedStroke.prepare([line, rect], true, "shapes", {1: true, 99: true}).commands == [line, rect], "Missing or malformed background authorization fails closed")
	check(PreparedStroke.prepare([arrow], true, "arrows").commands == [arrow], "Singleton arrow stays native")
	# Explicit protected spans in both successful and rejected projection.
	var a: Array = ["rect", Rect2(0, 10, 4, 11), ink, false, -1.0]
	var b: Array = ["rect", Rect2(6, 10, 4, 11), ink, false, -1.0]
	var fa: Array = ["rect", Rect2(0, 10, 4, 11), ink, true, -1.0]
	var fb: Array = ["rect", Rect2(6, 10, 2, 11), ink, true, -1.0]
	var gauge_source: Array = [line, rect, a, fa, b, fb, line, rect]
	var span := {"id": "test", "start": 2, "end": 6, "count": 2, "origin": Vector2(0, 10), "pitch": 6.0, "width": 4.0, "height": 11.0}
	var accepted := GaugeBatch.prepare(gauge_source, [span], Vector2.ONE, [1, 7])
	var rejected := GaugeBatch.prepare(gauge_source, [span], Vector2.ZERO, [1, 7])
	check(accepted.authorized_backgrounds == {1: true, 6: true} and rejected.authorized_backgrounds == {1: true, 7: true}, "Background provenance remaps only copied non-gauge indices")
	for scale: Vector2 in [Vector2.ONE, Vector2.ZERO]:
		var gauge := GaugeBatch.prepare(gauge_source, [span], scale, [1, 7])
		var prepared := PreparedStroke.prepare(gauge.commands, true, "shapes", gauge.authorized_backgrounds)
		check(prepared.stats.grouped_backgrounds == 2 and prepared.commands.has(fa) and prepared.commands.has(fb), "Both accepted and fallback gauge fills remain native")
		check(GaugeBatch.prepare(gauge_source, [span], scale, [1, 3, 7]).authorized_backgrounds.is_empty(), "Authorization inside any gauge span fails closed")
	var malformed := span.duplicate()
	malformed["end"] = 99
	check(GaugeBatch.prepare(gauge_source, [malformed], Vector2.ONE, [1, 7]).authorized_backgrounds.is_empty(), "Malformed span map cannot authorize rectangles")

func _test_gauge_batch() -> void:
	var ink := Color(0.7, 0.3, 0.2, 1.0)
	var frame := Color(0.2, 0.2, 0.2, 1.0)
	var before: Array = ["line", Vector2.ZERO, Vector2.ONE, ink, 1.2]
	var after: Array = ["circle", Vector2(9, 4), 1.7, ink]
	var outline_a: Array = ["rect", Rect2(0, 0, 4, 11), frame, false, -1.0]
	var outline_b: Array = ["rect", Rect2(6, 0, 4, 11), frame, false, -1.0]
	var outline_c: Array = ["rect", Rect2(12, 0, 4, 11), frame, false, -1.0]
	var fill_a: Array = ["rect", Rect2(0, 0, 4, 11), ink, true, -1.0]
	var fill_b: Array = ["rect", Rect2(6, 0, 1.5, 11), ink, true, -1.0]
	var source: Array = [before, outline_a, fill_a, outline_b, fill_b, outline_c, after]
	var original := source.duplicate(true)
	var span := {"id": "test", "start": 1, "end": 6, "count": 3, "origin": Vector2.ZERO, "pitch": 6.0, "width": 4.0, "height": 11.0}
	var plan := GaugeBatch.prepare(source, [span], Vector2.ONE)
	check(source == original and plan.commands.size() == 5 and plan.stats.batched_gauges == 1 and plan.stats.batched_segments == 3 and plan.stats.batched_fills == 2 and plan.stats.outline_batches == 1 and plan.stats.emitted_entries == 5, "GAUGE retains source and batches only explicitly authored outlines")
	if plan.commands.size() == 5:
		var multiline: Array = plan.commands[1]
		check(plan.commands[0] == before and plan.commands[2] == fill_a and plan.commands[3] == fill_b and plan.commands[4] == after and multiline[0] == "multiline", "Gauge fill order and outside-span barriers unchanged")
		if multiline[0] == "multiline":
			var expected := StrokeBatch.prepare([outline_a, outline_b, outline_c], true, false)
			check(multiline == expected.commands[0] and multiline[1].size() == 24 and multiline[2] == frame and multiline[3] == -1.0 and not multiline[4], "Gauge outline batch uses exact hairline endpoints and style")
	check(plan.stats.spans[0].reason == "batched" and is_equal_approx(float(plan.stats.spans[0].gap_pixels), 2.0), "Gauge plan exports actual projected gap")
	for scale: Vector2 in [Vector2.ZERO, Vector2(0.5, 1.0), Vector2(0.75, 1.0)]:
		var fallback := GaugeBatch.prepare(source, [span], scale)
		check(fallback.commands == original and fallback.stats.fallback_gauges == 1 and fallback.stats.batched_gauges == 0, "Unproven or insufficient gauge separation preserves original order")
	var battery: Array = []
	for i in range(10):
		var pos := Vector2(47.0 + i * 5.7, 266.0)
		battery.append(["rect", Rect2(pos, Vector2(4.5, 17)), frame, false, -1.0])
		battery.append(["rect", Rect2(pos, Vector2(4.5, 17)), ink, true, -1.0])
	var bank_span := {"id": "BAT-A", "start": 0, "end": 20, "count": 10, "origin": Vector2(47, 266), "pitch": 5.7, "width": 4.5, "height": 17.0}
	var low := GaugeBatch.prepare(battery, [bank_span], Vector2.ONE)
	var high := GaugeBatch.prepare(battery, [bank_span], Vector2(1.34, 1.34))
	check(low.commands == battery and low.stats.spans[0].reason == "insufficient_pixel_gap" and high.stats.batched_gauges == 1 and high.commands.size() == 11, "Fractional battery gap uses scale-dependent fallback and native fills")
	var empty := GaugeBatch.prepare([outline_a, outline_b, outline_c], [{"id": "empty", "start": 0, "end": 3, "count": 3, "origin": Vector2.ZERO, "pitch": 6.0, "width": 4.0, "height": 11.0}], Vector2.ONE)
	check(empty.commands.size() == 1 and empty.stats.batched_fills == 0, "Empty gauge keeps only outline")
	var malformed := span.duplicate()
	malformed["end"] = 99
	check(GaugeBatch.prepare(source, [malformed], Vector2.ONE).commands == source and GaugeBatch.prepare(source, [span, span], Vector2.ONE).commands == source, "Invalid or overlapping gauge span map preserves full source")
	var wrong_fill := source.duplicate(true)
	wrong_fill[4][1] = Rect2(6, 0, 5, 11)
	var wrong := GaugeBatch.prepare(wrong_fill, [span], Vector2.ONE)
	check(wrong.commands == wrong_fill and wrong.stats.spans[0].reason == "invalid_cells", "Gauge rejects overflowing fill")
	var translucent := source.duplicate(true)
	translucent[4][2] = Color(ink, 0.5)
	check(GaugeBatch.prepare(translucent, [span], Vector2.ONE).commands == translucent, "Gauge rejects translucent fill")
	var rotated := Transform2D(0.2, Vector2.ZERO)
	var scaled := Transform2D(Vector2(1.3, 0), Vector2(0, 1.2), Vector2(32, 16))
	check(GaugeBatch.projected_scale(scaled, true).is_equal_approx(Vector2(1.3, 1.2)) and GaugeBatch.projected_scale(scaled, false) == Vector2.ZERO and GaugeBatch.projected_scale(rotated, true) == Vector2.ZERO and GaugeBatch.projected_scale(Transform2D(Vector2(-1, 0), Vector2(0, 1), Vector2.ZERO), true) == Vector2.ZERO, "Guard accepts only supported positive axis-aligned projection")

func _test_mixed_geometry() -> void:
	var ink := Color(0.7, 0.3, 0.2, 1.0)
	var contact := Color(0.2, 0.6, 0.9, 1.0)
	var line_a: Array = ["line", Vector2(0, 0), Vector2(5, 0), ink, 1.2]
	var line_b: Array = ["line", Vector2(5, 0), Vector2(12, 4), Color.WHITE, 3.0]
	var circle_a: Array = ["circle", Vector2(5, 0), 1.7, contact]
	var circle_b: Array = ["circle", Vector2(12, 4), 2.4, ink]
	var source: Array = [line_a, circle_a, circle_b, line_b]
	var original := source.duplicate(true)
	var plan := PreparedStroke.prepare(source, true)
	check(source == original and plan.commands.size() == 1 and plan.stats.mixed_groups == 1 and plan.stats.line_groups == 0 and plan.stats.circle_groups == 0, "MIXED preserves source and combines interleaved contact sequence")
	check(plan.stats.eligible_lines == 2 and plan.stats.grouped_lines == 2 and plan.stats.eligible_circles == 2 and plan.stats.grouped_circles == 2 and plan.stats.fallback_entries == 0 and plan.stats.run_sizes == {4: 1}, "MIXED accounts for both primitive types")
	check(plan.stats.vertices == 204 and plan.stats.indices == 492 and plan.stats.triangles == 164 and plan.stats.triangle_groups == 1, "MIXED retains native 18-triangle strokes and 64-triangle circles")
	if plan.commands.size() != 1 or plan.commands[0][0] != "triangles":
		return
	var points: PackedVector2Array = plan.commands[0][2]
	var colors: PackedColorArray = plan.commands[0][3]
	var indices: PackedInt32Array = plan.commands[0][1]
	check(points.size() == 204 and colors.size() == 204 and indices.size() == 492, "Mixed buffers use exact variable sizes")
	if points.size() != 204 or colors.size() != 204 or indices.size() != 492:
		return
	var strokes := PreparedStroke.prepare([line_a, line_b])
	check(strokes.commands.size() == 1 and points.slice(0, 36) == strokes.commands[0][2].slice(0, 36) and points.slice(168, 204) == strokes.commands[0][2].slice(36, 72) and colors.slice(0, 36) == strokes.commands[0][3].slice(0, 36) and colors.slice(168, 204) == strokes.commands[0][3].slice(36, 72), "Mixed line offsets preserve existing MESH geometry and feather colors")
	check(indices.slice(0, 54) == strokes.commands[0][1].slice(0, 54), "First mixed stroke preserves original indices")
	for i in range(54):
		check(indices[438 + i] == strokes.commands[0][1][54 + i] + 132, "Stroke after two circles uses correct vertex offset")
	for circle_index in range(2):
		var base := 36 + circle_index * 66
		var index_base := 54 + circle_index * 192
		var command: Array = source[circle_index + 1]
		var center: Vector2 = command[1]
		var radius := float(command[2])
		var color: Color = command[3]
		check(points[base + 65] == center and points[base].distance_to(center + Vector2(radius, 0)) < 0.0001 and points[base + 16].distance_to(center + Vector2(0, radius)) < 0.0001 and points[base + 32].distance_to(center - Vector2(radius, 0)) < 0.0001 and points[base + 48].distance_to(center - Vector2(0, radius)) < 0.0001 and points[base + 64].distance_to(points[base]) < 0.0001, "Native circle center, cardinal points and seam")
		for i in range(66):
			check(points[base + i].is_finite() and colors[base + i] == color, "Circle vertices finite and retain source RGBA")
		for i in range(64):
			var at := index_base + i * 3
			check(indices[at] == base + 65 and indices[at + 1] == base + i and indices[at + 2] == base + i + 1, "Exact native circle fan index order")
			var angle := float(i) * TAU / 64.0
			check(points[base + i].distance_to(center + Vector2(cos(angle), sin(angle)) * radius) < 0.0001, "Native circle perimeter sample")
	for index in indices:
		check(index >= 0 and index < points.size(), "Mixed triangle index in bounds")
	var fill: Array = ["rect", Rect2(1, 2, 8, 8), Color.WHITE, true, -1.0]
	var transform: Array = ["transform", Vector2(2, 3), Vector2.ONE]
	var outline_a: Array = ["rect", Rect2(0, 0, 3, 4), Color.WHITE, false, -1.0]
	var outline_b: Array = ["rect", Rect2(4, 0, 3, 4), Color.WHITE, false, -1.0]
	var translucent: Array = ["circle", Vector2.ONE, 1.0, Color(contact, 0.5)]
	var invalid: Array = ["circle", Vector2.ZERO, 0.0, ink]
	check(not PreparedStroke.eligible_circle(translucent) and not PreparedStroke.eligible_circle(invalid) and not PreparedStroke.eligible_circle(["circle", Vector2.ZERO, -1.0, ink]) and not PreparedStroke.eligible_circle(["circle", Vector2(INF, 0), 1.0, ink]) and not PreparedStroke.eligible_circle(["circle", Vector2.ZERO, INF, ink]) and not PreparedStroke.eligible_circle(["circle", Vector2.ZERO, 1.0, ink, true]) and not PreparedStroke.eligible_circle([]), "Unsupported circles retain native fallback")
	var barriers: Array = [circle_a, circle_b, fill, line_a, translucent, circle_a, transform, line_a, line_b, outline_a, outline_b, invalid]
	var grouped := PreparedStroke.prepare(barriers, true)
	check(grouped.stats.circle_groups == 1 and grouped.stats.line_groups == 1 and grouped.stats.mixed_groups == 0 and grouped.stats.eligible_lines == 3 and grouped.stats.grouped_lines == 2 and grouped.stats.singleton_lines == 1 and grouped.stats.eligible_circles == 3 and grouped.stats.grouped_circles == 2 and grouped.stats.singleton_circles == 1 and grouped.stats.unsupported_circles == 2 and grouped.stats.hairline_runs == 1 and grouped.stats.fallback_entries == 6 and grouped.stats.triangle_groups == 2, "Mixed planner counts singleton, unsupported and retained hairline fallback")
	var emitted: Array = grouped.commands
	check(emitted.size() == 9, "Mixed planner does not cross native barriers")
	if emitted.size() == 9:
		check(emitted[0][0] == "triangles" and emitted[1] == fill and emitted[2] == line_a and emitted[3] == translucent and emitted[4] == circle_a and emitted[5] == transform and emitted[6][0] == "triangles" and emitted[7][0] == "multiline" and emitted[8] == invalid, "Mixed run order and native barriers preserved")
	var mesh_only := PreparedStroke.prepare(source)
	check(mesh_only.commands == source and mesh_only.stats.singleton_lines == 2 and not mesh_only.stats.has("grouped_circles"), "MESH comparator still leaves circles and isolated strokes native")
	check(PreparedStroke.prepare([line_a, line_b], true).commands == strokes.commands and PreparedStroke.prepare([], true).commands.is_empty(), "Mixed line-only geometry equals MESH and empty plan is safe")

func _test_prepared_strokes() -> void:
	# Pinned Godot width compensation uses width-dependent remap endpoints.
	for pair in [[1.2, 0.6], [2.0, 1.0], [2.5, 1.25], [2.500001, 1.2500005], [2.50002, 1.250015], [3.0, 1.675], [3.75, 2.5], [5.0, 4.375], [5.000001, 4.37500175], [6.0, 5.375]]:
		check(absf(PreparedStroke.core_width(pair[0]) - float(pair[1])) < 0.00002, "Pinned AA core width: " + str(pair[0]))
	var ink := Color(0.7, 0.2, 0.4, 1.0)
	var clear := Color(ink, 0.0)
	var horizontal: Array = ["line", Vector2.ZERO, Vector2(10, 0), ink, 1.2]
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	points.resize(36)
	colors.resize(36)
	indices.resize(54)
	PreparedStroke._write_line(points, colors, indices, horizontal, 0)
	check(points.size() == 36 and colors.size() == 36 and indices.size() == 54, "Independent stroke has nine quads and eighteen triangles")
	if points.size() != 36 or colors.size() != 36 or indices.size() != 54:
		return
	var expected := PackedVector2Array([
		Vector2(0, 0.3), Vector2(0, -0.3), Vector2(10, -0.3), Vector2(10, 0.3),
		Vector2(0, 0.3), Vector2(0, 1.05), Vector2(10, 1.05), Vector2(10, 0.3),
		Vector2(0, -0.3), Vector2(0, -1.05), Vector2(10, -1.05), Vector2(10, -0.3),
		Vector2(0, 0.3), Vector2(-0.75, 0.3), Vector2(-0.75, -0.3), Vector2(0, -0.3),
		Vector2(10, 0.3), Vector2(10.75, 0.3), Vector2(10.75, -0.3), Vector2(10, -0.3),
		Vector2(0, 0.3), Vector2(-0.75, 0.3), Vector2(-0.75, 1.05), Vector2(0, 1.05),
		Vector2(0, -0.3), Vector2(-0.75, -0.3), Vector2(-0.75, -1.05), Vector2(0, -1.05),
		Vector2(10, 0.3), Vector2(10.75, 0.3), Vector2(10.75, 1.05), Vector2(10, 1.05),
		Vector2(10, -0.3), Vector2(10.75, -0.3), Vector2(10.75, -1.05), Vector2(10, -1.05)])
	for i in range(36):
		check(points[i].is_equal_approx(expected[i]), "Native stroke vertex %d" % i)
	for quad in range(9):
		var base := quad * 4
		var ix := quad * 6
		check(indices.slice(ix, ix + 6) == PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]), "Native stroke triangle order")
		var expected_colors := PackedColorArray([ink, ink, ink, ink]) if quad == 0 else (PackedColorArray([ink, clear, clear, ink]) if quad < 5 else PackedColorArray([ink, clear, clear, clear]))
		check(colors.slice(base, base + 4) == expected_colors, "Native stroke feather preserves RGB and alpha")
	for endpoint_pair in [[Vector2(3, 5), Vector2(3, -7)], [Vector2(10, 0), Vector2.ZERO], [Vector2(2, 3), Vector2(6, 8)], [Vector2.ZERO, Vector2(0.001, 0.002)]]:
		var line: Array = ["line", endpoint_pair[0], endpoint_pair[1], ink, 3.0]
		var p := PackedVector2Array()
		var c := PackedColorArray()
		var ix := PackedInt32Array()
		p.resize(36)
		c.resize(36)
		ix.resize(54)
		PreparedStroke._write_line(p, c, ix, line, 0)
		check(PreparedStroke.eligible(line) and p.size() == 36 and c.size() == 36 and ix.size() == 54, "Vertical/reversed/diagonal/short stroke tessellates")
		if p.size() == 36:
			var start: Vector2 = endpoint_pair[0]
			var finish: Vector2 = endpoint_pair[1]
			var normal := (start - finish).orthogonal().normalized()
			check(p[0].is_equal_approx(start + normal * 0.8375) and p[2].is_equal_approx(finish - normal * 0.8375), "Oriented core geometry")
			for point in p:
				check(point.is_finite(), "Prepared coordinates remain finite")
	var diagonal: Array = ["line", Vector2(2, 3), Vector2(6, 8), Color.RED, 3.0]
	var fill: Array = ["rect", Rect2(1, 2, 8, 8), Color.WHITE, true, -1.0]
	var outline_a: Array = ["rect", Rect2(2, 3, 5, 5), Color.WHITE, false, -1.0]
	var outline_b: Array = ["rect", Rect2(8, 3, 5, 5), Color.WHITE, false, -1.0]
	var translucent: Array = ["line", Vector2.ZERO, Vector2.ONE, Color(ink, 0.5), 1.2]
	var degenerate: Array = ["line", Vector2.ONE, Vector2.ONE, ink, 1.2]
	var transform: Array = ["transform", Vector2(2, 3), Vector2.ONE]
	check(not PreparedStroke.eligible(translucent) and not PreparedStroke.eligible(degenerate) and not PreparedStroke.eligible(["line", Vector2.ZERO, Vector2.ONE, ink, -1.0]) and not PreparedStroke.eligible(["line", Vector2(INF, 0), Vector2.ONE, ink, 1.2]) and not PreparedStroke.eligible([]), "Unsupported strokes remain native")
	var source: Array = [horizontal, diagonal, fill, diagonal, translucent, horizontal, degenerate, horizontal, diagonal, outline_a, outline_b, transform, horizontal]
	var original := source.duplicate(true)
	var plan := PreparedStroke.prepare(source)
	var emitted: Array = plan.commands
	check(source == original and plan.stats.source_entries == 13 and plan.stats.eligible_lines == 7 and plan.stats.grouped_lines == 4 and plan.stats.singleton_lines == 3 and plan.stats.unsupported_lines == 2, "Prepared grouping retains source and eligibility accounting")
	check(plan.stats.triangle_groups == 2 and plan.stats.vertices == 144 and plan.stats.indices == 216 and plan.stats.triangles == 72 and plan.stats.hairline_runs == 1 and plan.stats.hairline_source_entries == 2 and plan.stats.fallback_entries == 7, "Prepared triangle and retained hairline counts")
	check(emitted.size() == 10 and plan.stats.emitted_entries == 10, "Prepared commands preserve barriers and reduce entries")
	if emitted.size() == 10:
		check(emitted[0][0] == "triangles" and emitted[1] == fill and emitted[2] == diagonal and emitted[3] == translucent and emitted[4] == horizontal and emitted[5] == degenerate and emitted[6][0] == "triangles" and emitted[7][0] == "multiline" and emitted[8] == transform and emitted[9] == horizontal, "No cross-barrier grouping or wide multiline fallback")
		check(emitted[0][1].size() == 108 and emitted[0][2].size() == 72 and emitted[0][3].size() == 72 and emitted[0][3][0] == ink and emitted[0][3][36] == Color.RED, "Consecutive different color/width strokes share ordered triangles")
		for index in emitted[0][1]:
			check(index >= 0 and index < 72, "Prepared index in bounds")
	check(PreparedStroke.prepare([]).commands.is_empty(), "Empty composition prepares safely")

# Subsystem shortcuts restore remembered workspaces. Only press the facility
# button if the logistics overview actually opened; otherwise SERVICE may
# already be active. Fail explicitly rather than abort the test on a missing key.
func _enter_rendering_service(app: Control) -> void:
	app._dispatch(4)
	if app.page == "logistics" and is_instance_valid(app._logistics_page):
		var button = app._logistics_page.facility_buttons.get("logistics_service")
		if is_instance_valid(button):
			_tap_button_signals(button)
	check(app.page == ServiceCenterPage.SERVICE and app._logistics_page is ServiceCenterPage, "Rendering fixture reaches Service Center through restored workspace or facility button")

func _test_rendering_preferences() -> void:
	var previous_limit := Engine.max_fps
	var physics_ticks := Engine.physics_ticks_per_second
	var engine_time_scale := Engine.time_scale
	var path := "user://rendering_test_%d.cfg" % OS.get_process_id()
	var fixture := Preferences.new(path)
	fixture.fps_limit = 60
	check(fixture.save_settings() == OK, "Write isolated rendering preferences")
	var app = Scene.instantiate()
	app.preferences = Preferences.new(path)
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	# Godot enables scripted physics callbacks on tree entry. Disable the
	# attached session before yielding, so render frames cannot advance time.
	app.station_session.set_physics_process(false)
	await process_frame
	check(not app.station_session.is_physics_processing(), "Rendering fixture keeps simulation physics disabled after tree entry")
	check(Engine.max_fps == 60 and not app.shell.fps_status.visible, "Startup applies cap and hides overlay")
	app._dispatch(7)
	var snapshot: Dictionary = app.station_session.state.export_state()
	check(_press_config_button(app, "DEBUG") and app._debug_view_open, "DEBUG opens from CONFIG")
	check(app.station_session.is_config_paused() and app.station_session.state.export_state() == snapshot, "DEBUG leaves paused station unchanged")
	for category in ConfigurationPage.DEBUG_CATEGORIES:
		check(_press_config_button(app, ConfigurationPage.DEBUG_CATEGORIES[category][0]) and app._debug_workspace.category == category, "DEBUG category opens: " + category)
		check(app.station_session.state.export_state() == snapshot and app.station_session.is_config_paused(), "Category navigation preserves paused station")
		var end_found := false
		for child in app.shell.content.find_children("*", "Button", true, false):
			if child.text == "END TEST":
				end_found = child.disabled
		check(end_found, "Inactive END TEST visible and disabled in every category")
		app._dispatch(9)
		check(app._debug_view_open and app._debug_workspace.category == "", "Category right rail returns to hub")
	check(_press_config_button(app, "LOGISTICS"), "Open logistics selector")
	for facility in ConfigurationPage.DEBUG_FACILITIES:
		var definition: Array = ConfigurationPage.DEBUG_FACILITIES[facility]
		check(_press_config_button(app, definition[0]), "Select logistics facility")
		for spec in definition[1]:
			check(_press_config_button(app, spec[1]) and app._debug_workspace.scenario == spec[0], "Select isolated scenario without launching")
			check(app.station_session.state.export_state() == snapshot and app.station_session.logistics_debug_preset().is_empty(), "Scenario selection alone never replaces station")
	var selected: String = app._debug_workspace.scenario
	app._configuration_setting("debug_scenario", "unknown")
	check(app._debug_workspace.scenario == selected, "Reject unknown scenario selection")
	app._dispatch(9)
	for retired in ["DIRECT", "CACHED", "NATIVE", "BATCHED", "MESH", "MIXED", "GAUGE", "ARROWS", "SHAPES", "INV: REGION", "SCALE BENCH", "OMIT: NONE", "LOGISTICS BENCH", "LOGISTICS ISOL.", "LOGISTICS TIMING", "GFX ISOL.", "PREVIEW ON", "PREVIEW OFF"]:
		check(not _press_config_button(app, retired), "Retired experimental control absent: " + retired)
	app._dispatch(9)
	check(app.page == "settings" and not app._debug_view_open, "DEBUG right rail returns to CONFIG")
	app._dispatch(1)
	await process_frame
	await process_frame
	var region_power = app._electrical_overview
	check(region_power._draw_regions.size() == 4 and region_power._regions_coherent() and region_power._effects.is_processing(), "Production Electrical uses native regional prepared geometry with live effects")
	check(region_power._aggregate_region_diagnostics().batch.triangle_groups > 0 and region_power._sections.size() == 11 and app._profile_environment().regional_geometry, "Production Electrical uses accepted PREP/REGION path")
	var environment: Dictionary = app._profile_environment()
	check(environment.production_renderers == {"electrical": "native_prepared_shapes_regions", "service": "native_batched_regions", "distribution": "cached", "comms": "native_grouped_instruments_ordered_equipment", "network": "native_retained_backdrop_map", "remote_node": "native_retained_backdrop_context_map", "logistics": "native_retained_logical_infrastructure", "reclamation": "native_grouped_mimic_grouped_lamps"} and not environment.power_static_cache, "Profiler explicitly reports production paths")
	app._open_distribution("")
	check(app._distribution._cache_static and is_instance_valid(app._distribution._geometry_viewport), "Production selection preserves Distribution cache")
	_enter_rendering_service(app)
	await process_frame
	await process_frame
	if app.page == ServiceCenterPage.SERVICE and app._logistics_page is ServiceCenterPage:
		var regional_service: ServiceCenterPage = app._logistics_page
		check(regional_service._draw_regions.size() == 5 and regional_service._regions_coherent() and app._effective_geometry_mode("service") == "regional", "Production Service Center native region attribution and coherent display")
		check(regional_service.hit_buttons.has("IBAY-01:slot:0"), "Production Service Center retains input")
	app._dispatch(7)
	check(not app.station_session.is_physics_processing() and app.station_session.state.export_state() == snapshot, "Production navigation preserves frozen station state")
	check(_press_config_button(app, "DEBUG") and _press_config_button(app, "RENDERING") and _press_config_button(app, "CAP: ON") and Engine.max_fps == 0 and app.preferences.fps_limit == 60, "DEBUG uncapped override leaves stored cap intact")
	check(_press_config_button(app, "CAP: OFF") and Engine.max_fps == 60 and _press_config_button(app, "BACK / DEBUG") and _press_config_button(app, "BACK TO CONFIG"), "DEBUG restores saved cap")
	check(_press_config_button(app, "VSYNC: ON") and not app.preferences.vsync_enabled, "VSync push button toggles off")
	check(_press_config_button(app, "VSYNC: OFF") and app.preferences.vsync_enabled, "VSync push button toggles on")
	for limit in [60, 90, 120, 30]:
		check(_press_config_button(app, "FPS LIMIT: %d" % limit), "FPS limit push button cycles")
		var expected: int = Preferences.FPS_LIMITS[(Preferences.FPS_LIMITS.find(limit) + 1) % Preferences.FPS_LIMITS.size()]
		check(app.preferences.fps_limit == expected and Engine.max_fps == expected, "FPS cap applied immediately")
	app._configuration_setting("fps_limit", 45)
	check(Engine.max_fps == 60 and app.preferences.fps_limit == 60, "Unsupported FPS rejected")
	check(_press_config_button(app, "FPS OVERLAY: OFF") and app.shell.fps_status.visible, "Overlay push button enables reading")
	check(app.shell.fps_status.text.ends_with(" FPS") and not app.shell._fps_timer.is_stopped(), "Measured FPS display and refresh timer active")
	check(app.shell.fps_status.mouse_filter == Control.MOUSE_FILTER_IGNORE, "FPS overlay cannot consume pointer input")
	check(app.station_session.is_config_paused() and app.station_session.state.export_state() == snapshot, "Rendering settings leave paused simulation untouched")
	check(Engine.physics_ticks_per_second == physics_ticks and Engine.time_scale == engine_time_scale, "Rendering settings do not alter engine simulation timing")
	app._dispatch(0)
	check(app.shell.fps_status.visible, "Overlay persists outside CONFIG")
	app._dispatch(7)
	check(_press_config_button(app, "FPS OVERLAY: ON") and not app.shell.fps_status.visible and app.shell._fps_timer.is_stopped(), "Disabling overlay stops refresh")
	check(_press_config_button(app, "FPS OVERLAY: OFF"), "Enable persisted overlay")
	check(_press_config_button(app, "VSYNC: ON") and _press_config_button(app, "FPS LIMIT: 60"), "Set non-default rendering preferences")
	app.queue_free()
	await process_frame
	check(Engine.max_fps == previous_limit, "Removed controller restores global FPS cap")
	var restarted = Scene.instantiate()
	restarted.preferences = Preferences.new(path)
	restarted.station_session = Session.new(TimingFixture.new())
	root.add_child(restarted)
	restarted.station_session.set_physics_process(false)
	await process_frame
	check(Engine.max_fps == 90 and restarted.shell.fps_status.visible and not restarted.preferences.vsync_enabled, "Restart applies saved rendering preferences")
	check(restarted._profile_environment().regional_geometry and not restarted._debug_view_open, "Restart retains production renderer without diagnostic state")
	restarted.queue_free()
	await process_frame
	check(Engine.max_fps == previous_limit, "Rendering test restores original engine limit")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _test_save_load_interface() -> void:
	var directory := "user://interface_saves_test_%d" % OS.get_process_id()
	var store := SaveStore.new(directory)
	for slot in range(1, SaveStore.SLOT_COUNT + 1):
		if FileAccess.file_exists(store.slot_path(slot)):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(store.slot_path(slot)))
	var app = Scene.instantiate()
	app._save_store = store
	app.station_session = Session.new()
	app.station_session.set_physics_process(false)
	root.add_child(app)
	await process_frame
	app._dispatch(7)
	check(_press_config_button(app, "SAVE / LOAD"), "Open save slot instrument in SYS")
	check(app._session_view_open and app.station_session.is_config_paused(), "Save register remains paused")
	var snapshot: Dictionary = app.station_session.state.export_state()
	check(_press_config_button(app, "SLOT 02") and _press_config_button(app, "SAVE"), "Save selected empty slot through pointer")
	check(store.slot_register(State.SAVE_SCENARIO_ID)[1].status == "AVAILABLE", "Slot register reports saved file")
	check(app._session_feedback.contains("SAVED"), "Save success feedback")
	check(_press_config_button(app, "SAVE") and app._session_confirmation == "overwrite", "Occupied slot prompts overwrite")
	app._dispatch(9)
	check(app._session_view_open and app._session_confirmation.is_empty(), "BACK cancels overwrite in place")
	var damaged := FileAccess.open(store.slot_path(3), FileAccess.WRITE)
	if damaged != null:
		damaged.store_32(0)
		damaged.close()
	_press_config_button(app, "SLOT 03")
	check(_press_config_button(app, "SAVE") and app._session_confirmation == "overwrite", "Damaged occupied file still requires overwrite consent")
	_press_config_button(app, "CONFIRM OVERWRITE")
	check(store.slot_register(State.SAVE_SCENARIO_ID)[2].status == "AVAILABLE", "Explicit overwrite replaces damaged file")
	check(store.write_slot(4, SaveStore.envelope("wrong-scenario", 0, snapshot)).ok, "Incompatible file fixture")
	_press_config_button(app, "SLOT 04")
	check(_press_config_button(app, "REFRESH"), "Refresh register after external copy")
	check(app._save_slot == 4, "Refresh retains selected slot")
	check(app._session_slots[3].status == "INVALID", "Incompatible save shown in register")
	_press_config_button(app, "LOAD")
	check(app._session_confirmation.is_empty(), "Incompatible slot cannot request load")
	app._dispatch(9)
	check(not app._session_view_open and app.page == "settings", "BACK from slots returns to CONFIG")
	_press_config_button(app, "5×")
	_press_config_button(app, "EXIT CONFIG / MAIN")
	app.station_session.advance(2.0)
	app._dispatch(1)
	app._electrical_overview.command_requested.emit("inspect_selected", "BAT-A")

	app._dispatch(7)
	_press_config_button(app, "SAVE / LOAD")
	_press_config_button(app, "SLOT 02")
	var before: Dictionary = app.station_session.state.export_state()
	_press_config_button(app, "LOAD")
	check(app._session_confirmation == "load", "Load requires confirmation")
	_press_config_button(app, "CANCEL")
	check(app.station_session.state.export_state() == before, "Cancelled load leaves state intact")
	_press_config_button(app, "LOAD")
	var stale_button: Button
	for child in app.shell.content.find_children("*", "Button", true, false):
		if child.text == "CONFIRM LOAD":
			stale_button = child
	check(stale_button != null, "Held load confirmation button exists")
	if stale_button != null:
		stale_button.button_down.emit()
	app._dispatch(0)
	if stale_button != null:
		stale_button.button_up.emit()
		stale_button.pressed.emit()
	check(app.station_session.state.export_state() == before and not app._session_view_open, "Abandoned held load confirmation cannot activate")
	app._dispatch(7)
	_press_config_button(app, "SAVE / LOAD")
	_press_config_button(app, "SLOT 02")
	_press_config_button(app, "LOAD")
	var wrong: Dictionary = snapshot.duplicate(true)
	wrong.clock.elapsed = 1.0
	check(store.write_slot(2, SaveStore.envelope(State.SAVE_SCENARIO_ID, 0, wrong), true).ok, "External slot replacement during confirmation")
	_press_config_button(app, "CONFIRM LOAD")
	check(app.station_session.state.export_state() == before and app._session_feedback.contains("SLOT CHANGED"), "Changed slot invalidates old confirmation")
	_press_config_button(app, "LOAD")
	_press_config_button(app, "CONFIRM LOAD")
	check(app.station_session.state.export_state() == before and app._session_failed, "Rejected load preserves live state and reports failure")
	check(store.write_slot(2, SaveStore.envelope(State.SAVE_SCENARIO_ID, 0, snapshot), true).ok, "Restore valid fixture")
	_press_config_button(app, "LOAD")
	_press_config_button(app, "CONFIRM LOAD")
	check(app.station_session.state.export_state() == snapshot and app.station_session.is_config_paused() and app.station_session.time_rate() == 5, "Load restores station without changing pause or speed")
	check(app._session_feedback.contains("LOADED") and not app._workspaces.has("electrical"), "Successful load clears old workspaces")
	_press_config_button(app, "BACK TO CONFIG")
	app._dispatch(1)
	check(app.page == "electrical", "Loaded session resumes subsystem overview")
	app.queue_free()
	await process_frame
	for slot in range(1, SaveStore.SLOT_COUNT + 1):
		if FileAccess.file_exists(store.slot_path(slot)):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(store.slot_path(slot)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(directory))

func _test_compact_shell_layout() -> void:
	var shell := Shell.new()
	root.add_child(shell)
	shell.status.text = "GT-01 / START / ACCEPTED"
	var captions: Array[String] = ["MAIN", "ELECTRICAL", "COMMS", "TECHNICAL", "LOGISTICS", "DATA", "TACTICAL", "CONFIG", "NETWORK", "BACK"]
	for viewport_size in [Vector2(1024, 600), Vector2(1366.0 * 600.0 / 768.0, 600), Vector2(2560.0 * 600.0 / 1440.0, 600)]:
		shell.size = viewport_size
		for palette in Palettes.IDS:
			shell.apply_palette(palette)
			shell.configure_slots(captions, false)
			await process_frame
			await process_frame
			var workspace: Rect2 = shell.content.get_global_rect()
			var strip: Rect2 = shell.alert_strip.get_global_rect()
			var first: Rect2 = shell.buttons[0].get_global_rect()
			var last: Rect2 = shell.buttons[6].get_global_rect()
			check(workspace.position.is_equal_approx(Vector2(16, 16)) and workspace.end.is_equal_approx(viewport_size - Vector2(38, 116)), "Workspace boundary unchanged")
			check(is_equal_approx(strip.size.y, 38.0) and strip.position.y >= workspace.end.y and strip.end.y <= shell.footer_row.get_global_rect().position.y, "Reserved alert strip clear of workspace and footer")
			check(shell.alert_strip.mouse_filter == Control.MOUSE_FILTER_IGNORE and shell.fascia.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Alert strip wrapper and fascia do not intercept child input")
			var plate: Rect2 = shell.fascia.get_global_rect()
			var recess: Rect2 = shell.fascia.get_global_transform() * shell.status_display_rect()
			var activity: Rect2 = shell.execution_indicator.get_global_rect()
			check(is_equal_approx(plate.size.y, 108.0) and is_equal_approx(plate.end.y, viewport_size.y) and plate.position.y > workspace.end.y, "B2.1 retains reserved 108 px envelope")
			check(absf((strip.position.y - plate.position.y) - (recess.position.y - strip.end.y)) <= 0.1 and strip.position.y >= plate.position.y and strip.end.y <= recess.position.y, "Alert assembly vertically centered above status recess")
			check(absf(recess.position.x - activity.end.x - 5.0) <= 0.1 and absf(recess.end.x - (viewport_size.x - 8.0)) <= 0.1, "Status recess follows actual COMP ACT width and right margin")
			check(recess.size.y >= 18.0 and absf(recess.get_center().y - shell.footer_row.get_global_rect().get_center().y) <= 0.1 and recess.end.y <= first.position.y, "Status recess centered on real row without squeezing keys")
			check(absf(shell.status.get_global_rect().end.x - (recess.end.x - 4.0)) <= 1.0, "Right notice has independent four-pixel inset")
			var toggle_rect: Rect2 = shell.maintenance_toggle.get_global_rect()
			var alert_rect: Rect2 = shell.alert_bar.get_global_rect()
			check(is_equal_approx(toggle_rect.size.x, 112.0) and toggle_rect.end.is_equal_approx(strip.end), "Fixed maintenance toggle remains at strip right edge")
			check(alert_rect.end.x < toggle_rect.position.x and not shell.maintenance_toggle.available and is_equal_approx(alert_rect.position.y, toggle_rect.position.y) and is_equal_approx(alert_rect.size.y, toggle_rect.size.y), "Alert register and maintenance control align and have separate input regions")
			check(not bool(shell.maintenance_toggle.call("lamp_on")), "Unavailable maintenance is dark")
			# Check the actual B2.1 cap's nominal label allocation at the
			# native logical size (not a screenshot/pixel-fidelity assertion).
			var maintenance_font: Font = shell.maintenance_toggle.get_theme_default_font()
			var label_width: float = toggle_rect.size.x - 2.0 - 6.0 - 12.0 - 4.0
			check(maintenance_font.get_string_size("MAINTENANCE", HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x <= label_width and maintenance_font.get_string_size("MODE", HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x <= label_width, "Compact maintenance captions fit between striped shoulders")
			check(toggle_rect.size.y >= 38.0 and label_width >= 28.0, "Compact maintenance cap retains lamp and caption allocation")
			check(not shell._maintenance_frame.visible, "Maintenance frame hidden in normal mode")
			shell.set_maintenance_state(true, true)
			var inner_frame := workspace.grow(Shell.MAINTENANCE_FRAME_INNER)
			var outer_frame := workspace.grow(Shell.MAINTENANCE_FRAME_OUTER)
			check(shell._maintenance_frame.visible and shell._maintenance_frame.mouse_filter == Control.MOUSE_FILTER_IGNORE and bool(shell.maintenance_toggle.call("lamp_on")), "Active frame and lamp reflect maintenance engagement")
			check(inner_frame.encloses(workspace) and outer_frame.encloses(inner_frame), "Both maintenance frame strokes clear workspace lettering")
			var tag: Rect2 = shell._maintenance_tag_rect()
			var local_workspace: Rect2 = shell.content.get_rect()
			check(is_equal_approx(tag.position.y, local_workspace.position.y - Shell.MAINTENANCE_FRAME_OUTER) and tag.end.y > local_workspace.position.y, "Mode tag docks into both upper frame strokes")
			var diagnostic_x: float = ElectricalOverview.diagnostic_rect(local_workspace.size.x).position.x * ElectricalOverview.header_scale(local_workspace.size.x)
			check(tag.end.x <= local_workspace.position.x + diagnostic_x, "Mode tag clear of electrical diagnostics header")
			check(outer_frame.end.y < strip.position.y and outer_frame.end.x < shell.buttons[7].get_global_rect().position.x, "Maintenance frame clears alert strip and side rail")
			shell.set_maintenance_state(false, false)
			check(not shell._maintenance_frame.visible and not bool(shell.maintenance_toggle.call("lamp_on")), "Disabling maintenance hides frame and lamp")
			check(first.size.y >= 32.0 and first.size.y <= 45.0, "Compact softkey height")
			# HBox distributes whole logical pixels at fractional expanded widths.
			var horizontal_error := absf(last.end.x - (viewport_size.x - 8.0))
			var horizontal_tolerance := 0.001 if is_equal_approx(viewport_size.x, 1024.0) else 1.0
			check(is_equal_approx(first.end.y, viewport_size.y - 5.0) and horizontal_error <= horizontal_tolerance, "Bottom edge and horizontal alignment unchanged (error %.3f px)" % horizontal_error)
			check(shell.footer_row.get_global_rect().end.y <= first.position.y and shell.status.get_global_rect().end.y <= first.position.y, "Footer and command feedback clear of softkeys")
			for slot in range(7):
				var rect: Rect2 = shell.buttons[slot].get_global_rect()
				check(is_equal_approx(rect.size.y, first.size.y) and absf(rect.size.x - first.size.x) <= 1.0, "Equal compact slots")
				if slot > 0:
					check(is_equal_approx(rect.position.x - shell.buttons[slot - 1].get_global_rect().end.x, 5.0), "Unchanged bottom slot gap")
			for index in range(3):
				var rail: Rect2 = shell.buttons[index + 7].get_global_rect()
				check(rail.size.is_equal_approx(Vector2(23, 69)) and is_equal_approx(rail.end.x, viewport_size.x - 2.0), "Right rail geometry unchanged")
				check(is_equal_approx(rail.position.y, viewport_size.y * 0.5 - 133.5 + index * 99.0), "Right rail pitch unchanged")
			# Actual child geometry, not only the requested plate envelope.
			var network := NetworkPage.new(palette,"node","MERIDIAN")
			network.size_flags_vertical = Control.SIZE_EXPAND_FILL
			shell.content.add_child(network)
			var state := State.new()
			network.refresh(state.network.readings(),state.satellites.contacts.timing_predictions(state.scenario_seconds()))
			await process_frame
			await process_frame
			await process_frame
			_check_network_shell_fit(shell,network,viewport_size,"INSPECT")
			network._show_activity(true)
			network.show_result({"accepted":false,"message":"LONG CONTROL RESULT / "+ "RECEIPT ".repeat(80)})
			network._fixed_buttons["MANAGE"].show()
			network._fixed_buttons["CANCEL"].show()
			network._context_controls.show()
			await process_frame
			await process_frame
			await process_frame
			_check_network_shell_fit(shell,network,viewport_size,"ACTIVITY + CONTEXT")
			shell.content.remove_child(network)
			network.free()
	shell.queue_free()
	await process_frame

# Standalone overview in the real shared shell at each expanded aspect ratio.
func _check_network_shell_fit(shell: Shell, network: NetworkPage, viewport_size: Vector2, mode: String) -> void:
	var prefix := "NETWORK %s %s / " % [str(viewport_size),mode]
	var plate: Rect2 = network.get_global_transform() * network._face_rect
	var footer: Rect2 = shell.fascia.get_global_rect()
	var live: Rect2 = network._workspace_frame.get_global_rect()
	var normal: Rect2 = shell.content.get_global_rect()
	var rail: Rect2 = shell.buttons[7].get_global_rect()
	check(plate.position.is_equal_approx(shell.global_position) and absf(plate.size.x-viewport_size.x)<0.1 and absf(plate.end.y-footer.position.y)<0.1,prefix+"plate meets actual shell")
	check(absf(live.end.y-normal.end.y)<0.1 and live.end.x<=rail.position.x-4.9,prefix+"live workspace retains actual shell reserve")
	for surface in [network._map_header,network._map,network._annunciators,network._controls,network._fixed_buttons["CONNECT"],network._fixed_buttons["BUILD"],network._right_top,network._inspection_screen,network._inspector_scroll,network._right_bottom,network._receipt_scroll]:
		check(live.grow(0.1).encloses(surface.get_global_rect()),prefix+"actual "+str(surface.name)+" fits unclipped workspace")
	var screen: Rect2 = network._topology.get_global_rect()
	var lamps: Rect2 = network._annunciators.get_global_rect()
	var commands: Rect2 = network._control_strip.get_global_rect()
	check(absf(lamps.end.y-live.end.y)<0.1 and absf(network._right_bottom.get_global_rect().end.y-live.end.y)<0.1,prefix+"physical lamps and receipt bank pinned at bottom")
	check(absf(commands.end.y-screen.end.y)<0.1 and screen.grow(0.1).encloses(commands),prefix+"software command bank inside screen")
	check(absf(lamps.position.y-screen.end.y-NetworkPage.SCREEN_LAMP_GAP)<0.1 and not screen.grow(4.0).intersects(lamps) and absf(lamps.position.x-screen.position.x)<0.1 and absf(lamps.size.x-screen.size.x)<0.1,prefix+"fascia separates aligned physical lamps from screen recess")
	check(absf(lamps.size.y-NetworkPage.ANNUNCIATOR_HEIGHT)<0.1 and network._annunciators.get_parent()==network._workspace_frame,prefix+"physical bank retains independent native surface")
	check(network._map.get_global_rect().end.y<=network._control_strip.get_global_rect().position.y+0.1 and network._inspector_scroll.get_global_rect().end.y<=network._right_bottom.get_global_rect().position.y,prefix+"map and scrolling register cannot displace fixed banks")
	check(network._map.size.y>300 and network._fixed_buttons["BUILD"].size.y>=20,prefix+"dominant map and usable command height retained")
	if network._identity.visible:
		check(network._inspection_screen.get_global_rect().grow(0.1).encloses(network._identity.get_global_rect()) and network._identity.get_global_rect().end.y<=network._inspector_scroll.get_global_rect().position.y,prefix+"pinned identity clear of scrolling content")
		check(network._title.text=="MERIDIAN" and network._fields_heading.text=="// LOCAL UPLINKS",prefix+"Meridian displays local uplink register")
		check(network._identity.size.y<=34.0 and network._field_register.columns==2,prefix+"Compact two-line identity and paired register")
	else:
		check(network._activity_header.visible and network._inspection_screen.get_global_rect().grow(0.1).encloses(network._activity_header.get_global_rect()) and network._activity_header.get_global_rect().end.y<=network._inspector_scroll.get_global_rect().position.y,prefix+"activity navigation pinned above scrolling records")
	check(shell.content.get_global_rect().position.is_equal_approx(Vector2(16,16)) and shell.content.get_global_rect().end.is_equal_approx(viewport_size-Vector2(38,116)),prefix+"shared shell unchanged")

func _test_main_layout() -> void:
	var shell := Shell.new()
	root.add_child(shell)
	var state := State.new(TimingFixture.new())
	for viewport_size in [Vector2(1024, 600), Vector2(1366.0 * 600.0 / 768.0, 600), Vector2(2560.0 * 600.0 / 1440.0, 600)]:
		shell.size = viewport_size
		for palette in Palettes.IDS:
			shell.apply_palette(palette)
			var overview := Overview.new(palette)
			overview.size_flags_vertical = Control.SIZE_EXPAND_FILL
			shell.content.add_child(overview)
			overview.refresh(state)
			await process_frame
			await process_frame
			var workspace: Rect2 = overview._workspace.get_global_rect()
			var register: Rect2 = overview._register.get_parent().get_global_rect()
			var graphic: Rect2 = overview._diagram.get_global_rect()
			var content: Rect2 = shell.content.get_global_rect()
			check(overview.get_child_count() == 3, "MAIN has header, rule and workspace only")
			check(not overview._clock.text.contains("\n") and overview._clock.text.contains("STATION TIME"), "Station date and time on one row")
			check(absf(register.size.x / (workspace.size.x - 10.0) - 1.0 / 3.0) <= 0.025, "Register uses approximately one third of MAIN workspace")
			check(absf(workspace.end.y - content.end.y) <= 1.0 and workspace.position.y < content.position.y + 60.0, "Expanded MAIN workspace fills reclaimed vertical space")
			check(graphic.end.x <= register.position.x and graphic.end.y <= content.end.y + 1.0, "Graphic clear of register and MFD")
			check(overview._diagram._scale_factor >= 1.3, "Shared station drawing scaled up at target aspect ratios")
			check(overview._summary.get_minimum_size().x <= overview._summary.size.x + 1.0, "Status counts fit compact register")
			for reading in overview._readings:
				check(reading.get_global_rect().end.x <= register.end.x + 1.0, "Full state reading fits compact register")
			check(overview._diagram._overlay.outage_text == "03 D 00 H 00 M", "Initial outage duration in drawing")
			overview._diagram.set_fault_details(3 * 86400 + 2 * 3600 + 60, true)
			check(overview._diagram._overlay.outage_text == "03 D 02 H 01 M" and overview._diagram._overlay.relay_verified, "Outage detail formatting and relay status")
			shell.content.remove_child(overview)
			overview.queue_free()
	shell.queue_free()
	await process_frame

# Feed the real viewport input path rather than invoking the dispatcher directly.
func _comms_click(position: Vector2, double_click: bool = false) -> void:
	_left_button(position, true, double_click)
	_left_button(position, false)

func _left_button(position: Vector2, pressed: bool, double_click: bool = false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.double_click = double_click
	event.position = position
	event.global_position = position
	root.push_input(event, true)

func _press_native(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	root.push_input(event, true)
	event.pressed = false
	root.push_input(event, true)

# Synchronous activation in the existing controller tests. Held-input tests
# use actual viewport events and also exercise the native GUI signal order.
func _tap_button_signals(button: Button) -> void:
	button.button_down.emit()
	button.button_up.emit()
	button.pressed.emit()

func _right_button(pressed: bool, position: Vector2 = Vector2(50, 550)) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = pressed
	event.position = position
	event.global_position = position
	root.push_input(event, true)

func _right_click(position: Vector2 = Vector2(50, 550)) -> void:
	_right_button(true, position)
	_right_button(false, position)

func _test_alert_instruments() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame

	app.station_session.set_physics_process(false)
	app.preferences.keyboard_compatibility = false
	app._render()
	var state = app.station_session.state
	var bar = app.shell.alert_bar
	check(bar._items.any(func(item: Dictionary) -> bool: return item.key == "station/EXTERNAL_COMMS"), "Real initial outage visible")
	check(not bar._items.any(func(item: Dictionary) -> bool: return item.key == "communications.antenna/SAT-02/ICE"), "Initially clear SAT-02 has no ice alert")
	bar.open_requested.emit("communications.antenna/SAT-01/ICE")
	check(app.page == "satellite" and app._satellite.terminal_id == "SAT-01", "Real observed ice links to correct antenna")
	app._dispatch(9)
	check(app.page == "communications" and app._communications.selected_id == "SAT-01", "Real antenna inspection BACK follows COMMS parent")
	app._dispatch(9)
	check(app.page == "home", "Real alert visit returns to MAIN")
	# Isolate synthetic presentation fixtures from the installed production
	# sources; production transitions are covered in station smoke.
	state._alert_sources.clear()
	state.alerts = Alerts.new()
	app._refresh_overview()
	check(bar._items.is_empty(), "Empty synthetic fixture")
	check(app.shell.buttons[5].command == "DATA" and app.shell.buttons[4].command == "LOGISTICS" and not app.shell.buttons[3].disabled and not app.shell.buttons[6].disabled, "MAIN fixed subsystem shortcuts include live TECHNICAL and TACTICAL placeholders")
	var empty_link: Rect2 = bar._hits[-1].rect
	await process_frame
	await process_frame
	var empty_display: Rect2 = bar.display_rect()
	check(is_equal_approx(empty_link.position.x - empty_display.end.x, 3.0), "Empty alert recess clears actual register hit")
	_comms_click(bar.get_global_transform() * empty_link.get_center())
	check(app.page == "alerts", "Alert footer register entry remains available with no active conditions")
	app._dispatch(9)
	var conditions: Array = []
	for i in range(12):
		conditions.append({"id": "TEST-%02d" % i, "severity": Alerts.Severity.WARNING if i == 0 else Alerts.Severity.CAUTION,
			"caption": "TEST-%02d RESERVE CONDITION" % i, "description": "Synthetic test condition",
			"destination": {"system": "electrical", "instrument": "storage", "equipment": "BAT-A"} if i == 0 else {}})
	check(state.alerts.replace_source_conditions("synthetic", conditions, state.scenario_seconds()), "Fixture conditions")
	app._refresh_overview()
	await process_frame
	check(bar._items.size() == 12 and bar.hidden_count > 0, "Global bar overflow")
	check(bar._hits[0].key == "synthetic/TEST-00", "Highest severity displayed first")
	var overflow_link: Rect2 = bar._hits.back().rect
	var overflow_display: Rect2 = bar.display_rect()
	check(is_equal_approx(overflow_link.position.x - overflow_display.end.x, 3.0), "Overflow recess follows actual reflowed register")
	var register_point: Vector2 = bar.get_global_transform() * overflow_link.get_center()
	var first_hit: Rect2 = bar._hits[0].rect
	var first_point: Vector2 = bar.get_global_transform() * first_hit.get_center()
	_left_button(register_point, true)
	_left_button(first_point, false)
	check(app.page == "home", "Held register release over individual alert cannot activate either")
	_comms_click(register_point)
	check(app.page == "alerts" and app._alert_register.selected_key() == "synthetic/TEST-00", "Persistent footer opens register")
	app._alert_register.change_page(1)
	check(app._alert_register.selected_key() == "synthetic/TEST-06", "Native page navigation")
	app._alert_register.move(-1)
	check(app._alert_register.selected_key() == "synthetic/TEST-05", "Native sequential selection")
	app._alert_register.select_key("synthetic/TEST-00")
	var power_before: Dictionary = state.electrical.readings()
	_tap_button_signals(app._alert_register._inspect)
	check(app.page == "electrical_control" and app._electrical_controls.selected_id == "BAT-A", "Alert inspection targets exact installed battery")
	_right_click()
	check(app.page == "electrical", "Alert inspection BACK follows electrical parent")
	app._dispatch(9)
	check(app.page == "home" and state.electrical.readings() == power_before, "Parent navigation does not issue equipment command")
	app._dispatch(1)
	app._dispatch(1) # The active subsystem shortcut returns a remembered child to its overview.
	check(app.page == "electrical", "ELECTRICAL shortcut returns to its overview")
	await process_frame
	_click_balance(app)
	var position: Dictionary = app._diagnostics_page.position()
	bar.open_requested.emit("")
	check(app.page == "alerts", "Persistent bar opens over diagnostics")
	app._dispatch(9)
	check(app.page == "home", "ALERTS BACK always returns to MAIN")
	app._dispatch(1)
	app._dispatch(1) # Resolve any remembered child before testing the overview annunciator.
	check(app.page == "electrical", "ELECTRICAL shortcut restores its overview after ALERTS")
	await process_frame
	_click_balance(app)
	check(app._diagnostics_page.position() == position, "Explicit diagnostics revisit preserves reading position")
	app._dispatch(9)
	var hit: Rect2 = bar._hits[0].rect
	_comms_click(bar.get_global_transform() * hit.get_center())
	check(app.page == "electrical_control" and app._electrical_controls.selected_id == "BAT-A", "Pointer alert shortcut through relocated hit region")
	app._dispatch(9)
	check(app.page == "electrical", "Pointer shortcut BACK follows parent")
	bar.open_requested.emit("")
	check(app.page == "alerts" and app._alert_register.selected_key() == "synthetic/TEST-00", "Explicit alert register revisit retains selection")
	conditions[0].observation = Alerts.Observation.STALE
	check(state.alerts.replace_source_conditions("synthetic", conditions, state.scenario_seconds()), "Stale test condition")
	app._refresh_overview()
	check(app._alert_register._detail.text.contains("STALE / LAST CONFIRMED") and bar.caption(bar._items[0]).contains("[STALE]"), "Stale quality visible in both instruments")
	conditions[0].observation = Alerts.Observation.CONFIRMED
	conditions[1].destination = {"system": "electrical", "instrument": "storage", "equipment": "BAT-UNKNOWN"}
	check(state.alerts.replace_source_conditions("synthetic", conditions, state.scenario_seconds()), "Unknown destination is valid data, not an installed target")
	app._refresh_overview()
	check(app._alert_register.selected_key() == "synthetic/TEST-00", "Selection retained through observation updates")
	conditions.remove_at(0)
	check(state.alerts.replace_source_conditions("synthetic", conditions, state.scenario_seconds()), "Clear selected condition")
	app._refresh_overview()
	check(app._alert_register.selected_key() == "synthetic/TEST-01" and app._alert_register._inspect.disabled, "Cleared selection falls back, unavailable destination inactive")
	check(state.alerts.replace_source_conditions("synthetic", [], state.scenario_seconds()), "Clear all")
	app._refresh_overview()
	check(bar._items.is_empty() and app._alert_register.selected_key().is_empty(), "Empty collection shown")
	app._dispatch(9)
	check(app.page == "home", "Alert register BACK always follows MAIN parent")
	for palette in Palettes.IDS:
		app.preferences.palette = palette
		app._render()
		check(bar.palette_id == palette, "Persistent alert palette")
	app.queue_free()
	await process_frame

func _test_comms_ordered_regions() -> void:
	var path := "user://comms_regions_%d.cfg" % OS.get_process_id()
	var app = Scene.instantiate()
	app.preferences = Preferences.new(path)
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	var baseline: Dictionary = app.station_session.state.export_state()
	app._dispatch(2)
	await process_frame
	await process_frame
	var comms = app._communications
	check(comms._sequence == null and comms._progress == null and comms._check_rows.is_empty(), "COMMS does not construct hidden POST widgets")
	var old_path: Dictionary = comms._logical_path("HF-01", "NET-01")
	var old_hatches: Array = comms._hatches("SAT-01", 3)
	var old_region: PackedVector2Array = comms._region("SAT-01", "selection_region")
	var changed_region: PackedVector2Array = comms._region("SAT-01", "selection_region")
	changed_region.append(Vector2(9999, 9999))
	check(comms._region("SAT-01", "selection_region") == old_region and old_path.is_read_only() and old_hatches.is_read_only(), "Shared COMMS source geometry protects ordered polygon edits and read-only containers")
	var old_button: Button = comms._controls["HF-01/power"]
	var old_button_id := old_button.get_instance_id()
	var old_style: StyleBox = old_button.get_theme_stylebox("hover")
	var old_keys: Dictionary = comms._body_keys
	var old_pulses: Dictionary = comms._traffic_pulses
	var old_page_id: int = comms.get_instance_id()
	var old_port_style: StyleBox = comms._controls["HF-01/port"].get_theme_stylebox("disabled")
	check(comms._controls["SAT-01/power"].get_theme_stylebox("hover") == old_style, "Equivalent compact inherited styles are shared within page")
	check(comms._canvas.get_child(0) == comms._body_canvas and comms._canvas.get_child(1) == comms._traffic_canvas and comms._header_canvas.get_parent() == comms._holder, "COMMS retains body before traffic with independent header chrome")
	check(comms._body_canvas.get_children() == [comms._routes_canvas, comms._pair_canvas, comms._equipment_root, comms._register_canvas], "COMMS preserves route/pair/equipment/register painter order")
	var counts: Dictionary = {}
	for id in comms._body_keys:
		counts[id] = 0
		var target: Control
		match id:
			"routes": target = comms._routes_canvas
			"pair": target = comms._pair_canvas
			"register": target = comms._register_canvas
			_: target = comms._equipment_canvases[id]
		check(target.mouse_filter == Control.MOUSE_FILTER_IGNORE and target.size == comms.CANVAS, "COMMS body region inherits coordinates without input interception " + id)
		target.draw.connect(func(): counts[id] += 1)
	for index in range(comms._devices.size()):
		check(comms._equipment_root.get_child(index) == comms._equipment_canvases[comms._devices[index].id], "COMMS preserves authored device order")
	# Reset after initial pending draw notifications; actual draw callbacks,
	# not merely signature changes, establish locality.
	await process_frame
	await process_frame
	for id in counts:
		counts[id] = 0
	app._refresh_overview()
	await process_frame
	await process_frame
	for id in counts:
		check(counts[id] == 0, "Unchanged COMMS publication does not redraw " + id)
	var original: Dictionary = comms._sat_snapshot
	comms._sat_snapshot = original.duplicate(true)
	var old_band: int = comms._ice_band(original["SAT-01"].ice)
	comms._sat_snapshot["SAT-01"].ice = 0.1 if old_band == 0 else 0.0
	comms._invalidate_diagram_if_changed()
	await process_frame
	await process_frame
	for id in counts:
		check(counts[id] == (1 if id == "SAT-01" else 0), "Local ice change draws only affected region " + id)
		counts[id] = 0
	comms._sat_snapshot = original
	comms._invalidate_diagram_if_changed()
	await process_frame
	await process_frame
	for id in counts:
		counts[id] = 0
	comms._deselect()
	await process_frame
	await process_frame
	for id in counts:
		counts[id] = 0
	comms.select_device("HF-01")
	await process_frame
	await process_frame
	for id in counts:
		check(counts[id] == (1 if id == "HF-01" else 0), "Selection redraws only selected region " + id)
	# Stale telemetry changes are the live refresh's only body dependency.
	var traffic: Dictionary = app.station_session.state.communications_traffic()
	var stale: Array[Dictionary] = [{"observation": Alerts.Observation.STALE, "source": "communications.electronics", "equipment_id": "HF-01", "id": "HF-01/POST"}]
	var no_alerts: Array[Dictionary] = []
	for id in counts:
		counts[id] = 0
	comms.refresh_live(traffic, stale)
	await process_frame
	await process_frame
	for id in counts:
		check(counts[id] == (1 if id == "HF-01" else 0), "New stale observation redraws affected equipment only " + id)
		counts[id] = 0
	comms.refresh_live(traffic, stale)
	await process_frame
	await process_frame
	for id in counts:
		check(counts[id] == 0, "Unchanged live observation retains regions " + id)
	comms.refresh_live(traffic, no_alerts)
	await process_frame
	await process_frame
	for id in counts:
		check(counts[id] == (1 if id == "HF-01" else 0), "Cleared stale observation restores affected equipment only " + id)
	check(app.station_session.state.export_state() == baseline, "COMMS local rendering and selection preserve station state")
	app.page = "home"
	app._render()
	check(not comms.is_inside_tree(), "COMMS regional body detaches on departure")
	app.page = "communications"
	app._render()
	await process_frame
	await process_frame
	var next = app._communications
	check(next.get_instance_id() != old_page_id and next._body_keys.size() == 9 and next._equipment_canvases.size() == 6, "COMMS reentry creates coherent independent regions")
	check(next.shared_resources == app._presentation_resources and next._controls["HF-01/power"].get_instance_id() != old_button_id and next._controls["HF-01/power"].get_theme_stylebox("hover") == old_style and next._controls["HF-01/port"].get_theme_stylebox("disabled") == old_port_style, "COMMS reentry shares immutable styles but not controls")
	check(is_same(next._logical_path("HF-01", "NET-01"), old_path) and is_same(next._hatches("SAT-01", 3), old_hatches) and next._region("SAT-01", "selection_region") == old_region, "COMMS reentry reuses fixed logical geometry")
	check(not is_same(next._body_keys, old_keys) and not is_same(next._traffic_pulses, old_pulses), "COMMS mutable presentation remains local")
	app.page = "equipment"
	app._render()
	await process_frame
	check(is_instance_valid(app._communications._sequence) and is_instance_valid(app._communications._progress) and app._communications._check_rows.size() == 5 and not app._communications._sequence.text.is_empty(), "EQUIP retains and updates full POST register")
	app.queue_free()
	await process_frame
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _test_comms_live_indications() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)

	app._dispatch(2)
	# VBoxContainer sorts its new workspace after navigation.
	await process_frame
	await process_frame
	var comms = app._communications
	check(comms._holder.size.x > 0.0 and comms._holder.size.y > 0.0, "COMMS workspace layout settles before chrome assertions")
	var state: State = app.station_session.state
	var before := state.export_state()
	var capture := Profiler.new()
	state.set_profiler(capture)
	check(comms.draw_profiler_source.is_valid() and is_same(comms.draw_profiler_source.call(), capture), "COMMS draw timing obtains current capture")
	app._refresh_overview()
	state.set_profiler(null)
	check(comms.draw_profiler_source.call() == null, "COMMS deferred draws cannot retain an ended capture")
	var scope_ids: Array = []
	for row in capture.report().scopes:
		scope_ids.append(row.scope)
	for scope in ["ui.comms_page", "ui.comms_readings", "ui.comms_refresh"]:
		check(scope in scope_ids, "Live capture exposes " + scope)
	check(comms._predictions == state.satellites.contacts.timing_predictions(state.scenario_seconds()), "COMMS overview receives timing-only constellation")
	check(state.export_state() == before, "COMMS refresh profiling preserves station state")
	var full_supply := state.electrical.readings()
	for unit in state.communications.readings():
		var expected: Dictionary = {}
		for consumer in full_supply.consumers:
			if consumer.id == unit.id:
				expected = consumer
				break
		check(not expected.is_empty() and comms._consumers.get(unit.id, {}) == expected, "Narrow COMMS supply record parity " + unit.id)
	check(comms._consumers.size() == state.communications.readings().size(), "COMMS receives only equipment supply records")
	var retained_styles := {}
	for key in ["HF-01/port", "SAT-01/port", "SAT-02/port", "NET-01/port", "NET-02/port"]:
		var button: Button = comms._controls[key]
		var slot := "normal" if key.begins_with("NET") else "disabled"
		var style := button.get_theme_stylebox(slot) as StyleBoxFlat
		retained_styles[key] = style
		check(style.content_margin_left == 3.0 and style.content_margin_right == 3.0 and style.content_margin_top == 2.0 and style.content_margin_bottom == 2.0, "Compact resource margins " + key)
	var header_key: Array = comms._header_key
	var original_summary: String = comms._summary.text
	var port_button: Button = comms._controls["HF-01/port"]
	var port_binding: Dictionary = port_button.get_meta("command")
	port_button.button_down.emit()
	app._refresh_overview()
	check(is_same(header_key, comms._header_key) and comms._summary.text == original_summary, "Unchanged COMMS refresh retains header and final supply caption")
	check(is_same(port_binding, port_button.get_meta("command")) and port_button.has_meta("held_command"), "Unchanged COMMS refresh preserves held command")
	port_button.remove_meta("held_command")
	for key in retained_styles:
		var button: Button = comms._controls[key]
		var slot := "normal" if key.begins_with("NET") else "disabled"
		check(is_same(retained_styles[key], button.get_theme_stylebox(slot)), "Unchanged compact resource identity " + key)
	# Exercise genuine style transitions using detached presentation inputs.
	var saved_sat: Dictionary = comms._sat_snapshot
	comms._sat_snapshot = saved_sat.duplicate(true)
	var old_mode: String = saved_sat["SAT-01"].heater_mode
	var next_mode := "OFF" if old_mode != "OFF" else "ANTI-ICE"
	var heater: CompactCap = comms._controls["SAT-01/off" if next_mode == "OFF" else "SAT-01/anti"]
	var previous_style := heater.get_theme_stylebox("disabled")
	check(not heater.indicator_on and heater.lamp, "Unselected heater cap is unlit")
	comms._sat_snapshot["SAT-01"].heater_mode = next_mode
	comms._update_buttons()
	check(heater.indicator_on and heater.disabled and is_same(previous_style, heater.get_theme_stylebox("disabled")), "Observed heater mode updates independent lamp and eligibility without replacing style")
	comms._sat_snapshot = saved_sat
	comms._update_buttons()
	check(not heater.indicator_on and is_same(previous_style, heater.get_theme_stylebox("disabled")), "Returned heater state extinguishes lamp and retains resource")
	for key in comms._controls:
		var control: Button = comms._controls[key]
		var specialized: bool = String(key).ends_with("/port") or String(key).begins_with("choice/")
		check((control is CompactCap) != specialized, "Only command caps receive compact tactile rendering " + key)
		if control is CompactCap:
			check(control.palette_id == comms.palette_id and not control.has_signal("command_pressed") and control.pressed.is_connected(comms._pointer_command.bind(control)), "Compact cap preserves single COMMS command dispatcher " + key)
	# Headless is deliberately ineligible for grouped physical hairlines.
	check(comms._cap_bank.caps.size() == 26 and comms._cap_bank.mouse_filter == Control.MOUSE_FILTER_IGNORE,"All authored caps belong to one input-transparent bank")
	check(InstrumentDraw.compact_bank_disjoint(comms._cap_bank.plans(true)+comms._face_bank.plans(true)),"Cap and faceplate authored footprints remain disjoint")
	check(not comms._cap_bank.grouped and not comms._face_bank.grouped,"Headless projection retains local native painters")
	for key in comms._controls:
		var cap = comms._controls[key]
		if cap is CompactCap:
			check(cap.prepared_individual and not cap.external_paint and cap.get_parent() == comms._canvas,"Local fallback preserves native cap owner "+key)
	check(comms._face_bank.faces.size() == 6 and comms._face_bank.mouse_filter == Control.MOUSE_FILTER_IGNORE,"Faceplate bank tracks six native row owners")
	check(comms._header_skin.get_parent() == comms._header_canvas and comms._header_skin.show_behind_parent and not comms._header_skin_active,"Header construction has native fallback")
	check(comms._supply_bank.faces.size() == 3 and not comms._supply_bank.active,"Supply housing bank tracks three non-header readouts with local fallback")
	var digit_surfaces: Array = [comms._header_canvas]
	digit_surfaces.append_array(comms._reading_faces.values())
	for surface in digit_surfaces:
		check(is_same(surface.get_meta("_instrument_digit_pool"),app._presentation_resources) and surface.get_meta("_instrument_atlas_punctuation",false),"COMMS shares app-owned immutable masks and compatible punctuation")
	# Explicit ownership transfer must not alter command bindings or native hit
	# parents, and unsupported projection must restore local painting.
	var held_cap: CompactCap = comms._controls["SAT-01/power"]
	var held_binding: Dictionary = held_cap.get_meta("command")
	held_cap.button_down.emit()
	comms._cap_bank.set_grouped(true)
	comms._face_bank.set_grouped(true)
	check(held_cap.external_paint and held_cap.get_meta("held_command") == held_binding,"Paint transfer preserves held command")
	comms._refresh_instrument_banks()
	check(not held_cap.external_paint and held_cap.get_meta("held_command") == held_binding and not comms._face_bank.grouped,"Unsupported projection restores paint without invalidating command")
	held_cap.remove_meta("held_command")
	for id in comms.ANTENNAS + comms.RACKS:
		var row: Button = comms._rows[id]
		var face = comms._faceplates[id]
		check(face.get_parent() == row and face.mouse_filter == Control.MOUSE_FILTER_IGNORE and row.self_modulate.a == 0.0 and face.size == row.size and not face.external_paint,"Equipment face preserves native button hit surface "+id)
		check(face._key[1].begins_with(id) and row.text.contains(face._key[2]) and row.text.contains(face._key[3]),"Equipment face retains identity, state and context "+id)
	var previous_predictions: Array = comms._predictions
	comms._predictions = [{"id": "ORB-01", "visible": false, "seconds_to_start": 123, "seconds_remaining": 0}]
	comms._invalidate_header_if_changed()
	check(comms._header_key[3] == "ORB-01 02:03" and comms._header_key[4] == "--", "Changed contact header preserves countdown rendering")
	var header_fields: Array = comms._header_fields(3,comms._header_key[3],"text_bright")
	check(header_fields == [["ORB-01 ","text","muted"],["02:03","text","text_bright"]], "Inline contact fallback uses conventional lettering")
	for index in [0,1,2,5]:
		var inline_fields: Array = comms._header_fields(index,comms._header_key[index],"text_bright")
		for field in inline_fields:
			check(field[1] == "text","Unrecessed header uses conventional numerals")
	var contact_display: Dictionary = comms._header_display(3,"ORB-01 02:03","text_bright",103.0)
	check(contact_display.display.layouts[0].runs[0].segment,"Dedicated countdown retains segmented digits")
	var contact_long: Dictionary = comms._header_display(3,"HEO-001 290:21","text_bright",103.0)
	var contact_unknown: Dictionary = comms._header_display(3,"--","muted",103.0)
	check(not contact_display.display.is_empty() and contact_display.display.window == contact_long.display.window and contact_long.display.window == contact_unknown.display.window and contact_display.offset_x == contact_unknown.offset_x,"Contact window stays fixed across identifier, countdown and unavailable changes")
	check(contact_long.identity_layout.runs[0].text == "HEO-001" and not contact_long.identity_layout.runs[0].segment and not contact_unknown.display.layouts[0].runs[0].segment,"Contact identifier and unknowns remain conventional")
	check(contact_long.identity_layout.runs[0].pixels <= 11 and float(contact_long.identity_layout.width)*float(contact_long.identity_layout.fit) <= float(contact_long.offset_x)-3.0,"Larger orbital legend fits reserved printed area")
	check(comms._header_value_role(7,"0.00 kW",false) == "text_bright" and comms._header_value_role(7,"0.25 kW",true) == "warning" and comms._header_value_role(7,"--",false) == "muted","Unserved distinguishes known zero, shortfall and unavailable")
	check(comms._header_value_role(6,"7.00 / 7.00 kW",false) == "accent" and comms._header_value_role(6,"6.00 / 7.00 kW",true) == "warning","Power pair retains supply semantics")
	var power_display: Dictionary = comms._header_display(6,"7.00 / 7.00 kW","accent",115.0)
	var power_warning: Dictionary = comms._header_display(6,"6.00 / 7.00 kW","warning",115.0)
	var power_unknown: Dictionary = comms._header_display(6,"--","muted",115.0)
	check(not power_display.display.is_empty() and power_display.display.window == power_warning.display.window and power_warning.display.window == power_unknown.display.window and power_display.display.captions[0][1] == "kW","Power window keeps both terms together and printed unit outside")
	check(power_warning.display.layouts[0].runs[0].role == "warning" and not power_unknown.display.layouts[0].runs[0].segment,"Power window preserves warning and unavailable semantics")
	check(is_same(power_unknown,comms._header_display(6,"--","muted",115.0)),"Unchanged header display retains prepared layout")
	var heat_face = comms._reading_faces[comms._heat_labels["SAT-01"]]
	var heat_layouts: Array = heat_face.layouts
	for label in [comms._vhf_supply,comms._rack_supply["NET-01"],comms._rack_supply["NET-02"]]:
		var face = comms._reading_faces[label]
		check(face.layouts.size() == 2 and face.layouts[0].fit == face.layouts[1].fit and face.layouts[0].runs[0].pixels == face.layouts[1].runs[0].pixels,"Stacked equipment supply values share common size and fit")
		check(not face.display.is_empty() and Rect2(Vector2.ZERO,face.size).encloses(face.display.window) and face.display.layouts.size() == 2,"Stacked equipment supply has a shared recessed display")
	check(not heat_face.display.is_empty() and heat_face.display.layouts.size() == 1 and heat_face.size.y >= 14.0 and Rect2(Vector2.ZERO,heat_face.size).encloses(heat_face.display.window) and not heat_face.external_housing,"Header heater supply retains a local inline recessed display with vertical clearance")
	app._refresh_overview()
	check(is_same(heat_layouts,heat_face.layouts) and heat_face.mouse_filter == Control.MOUSE_FILTER_IGNORE,"Unchanged electronic reading retains prepared layout without intercepting input")
	comms._predictions = previous_predictions
	comms._invalidate_header_if_changed()
	check(comms._header_key == header_key and state.export_state() == before, "Presentation fixture restores header without changing station")
	if comms.palette_id == "amber":
		check(comms._ice_hatch_color().is_equal_approx(Color.html("#69b9ec")), "Amber icing uses blue hatch ink")
	check(comms._ice_band(null) == 0 and comms._ice_band(0.049) == 0 and comms._ice_band(0.05) == 1 and comms._ice_band(1.0) == 5, "Observed icing hatch starts at five percent")
	check(not comms._hatches("SAT-01",1).is_empty() and comms._hatches("SAT-01",5).size() > comms._hatches("SAT-01",1).size(), "Clipped hatch density increases")
	check(comms._pulse_count(0) == 0 and comms._pulse_count(1) == 1 and comms._pulse_count(1000000) == 3, "Bounded pulse count")
	check(comms._traffic_canvas.get_parent() == comms._canvas and comms._traffic_canvas.mouse_filter == Control.MOUSE_FILTER_IGNORE and comms._traffic_canvas.size == comms.CANVAS, "Traffic layer inherits diagram transform without intercepting input")
	check(comms._traffic_canvas.draw.is_connected(comms._draw_traffic) and comms._routes_canvas.draw.is_connected(comms._draw_body_region.bind("routes", comms._routes_canvas)), "Static and traffic drawings have separate CanvasItems")
	check(comms._header_canvas.draw.is_connected(comms._draw_header) and comms._header_canvas.mouse_filter == Control.MOUSE_FILTER_IGNORE, "COMMS countdown header has its own noninteractive canvas")
	check(comms._header_canvas.position == Vector2.ZERO and is_equal_approx(comms._header_canvas.scale.x, ElectricalOverview.header_scale(comms._holder.size.x)), "COMMS header matches Electrical width-limited top-left transform")
	check(is_equal_approx(comms._header_canvas.size.x * comms._header_canvas.scale.x, comms._holder.size.x) and not comms._summary.visible, "COMMS chrome spans workspace with no duplicate supply caption")
	check(comms._canvas.position.y + comms.HEADER_HEIGHT * comms._canvas.scale.y >= comms.HEADER_HEIGHT * comms._header_canvas.scale.y - 0.01, "COMMS body starts below independent chrome")
	var supply_header: Array = comms._header_key
	check(supply_header[6] == original_summary.trim_prefix("SUPPLY ") and supply_header[7] == "0.00 kW" and not supply_header[8], "COMMS header uses shared installed electronics and heater supply totals")
	# Pure assessment uses only detached published readings and evidence.
	var condition_devices: Array[Dictionary] = [{"id":"NET-01"}, {"id":"NET-02"}]
	var condition_supply := {"NET-01":{"delivered_kw":1.0,"requested_kw":2.0}, "NET-02":{"delivered_kw":0.0,"requested_kw":0.0}}
	var condition_sat := {"SAT-01":{"heater_kw":0.0,"heater_requested_kw":1.0,"ice_interlock":true,"motion":"ICE LOCK"}, "SAT-02":{"heater_kw":0.0,"heater_requested_kw":0.0,"ice_interlock":null,"motion":"HOLD"}}
	var condition_alerts: Array[Dictionary] = [
		{"id":"SAT-02/POST/drive","source":"communications.electronics","equipment_id":"SAT-02","observation":Alerts.Observation.STALE,"caption":"DRIVE POST FAIL"},
		{"id":"SAT-02/ICE","source":"communications.antenna","equipment_id":"SAT-02","observation":Alerts.Observation.STALE,"caption":"ICE INTERLOCK"}]
	var assessed := CommsConditions.assess(condition_devices, condition_supply, condition_sat, condition_alerts)
	check(assessed.electronics_supply.state == CommsConditions.State.CONFIRMED and assessed.electronics_supply.affected.size() == 1 and assessed.heater_supply.state == CommsConditions.State.CONFIRMED, "Electronics and heater shortfalls are independent; deliberate zero demand is not abnormal")
	check(assessed.post_failure.state == CommsConditions.State.STALE and assessed.drive_fault.state == CommsConditions.State.STALE and assessed.ice_lock.state == CommsConditions.State.CONFIRMED and assessed.ice_lock.affected.size() == 2, "Confirmed evidence takes precedence while stale evidence on other equipment remains inspectable")
	condition_supply["NET-01"].delivered_kw = 2.0
	condition_sat["SAT-01"].heater_kw = 1.0
	condition_sat["SAT-01"].ice_interlock = false
	condition_sat["SAT-01"].motion = "HOLD"
	assessed = CommsConditions.assess(condition_devices, condition_supply, condition_sat, condition_alerts)
	check(assessed.electronics_supply.state == CommsConditions.State.INACTIVE and assessed.heater_supply.state == CommsConditions.State.INACTIVE and assessed.ice_lock.state == CommsConditions.State.STALE, "Restored supply and released interlock clear confirmed conditions; stale evidence survives")
	condition_sat["SAT-02"].motion = "DRIVE FAULT"
	assessed = CommsConditions.assess(condition_devices, condition_supply, condition_sat, condition_alerts)
	check(assessed.drive_fault.state == CommsConditions.State.CONFIRMED and assessed.post_failure.state == CommsConditions.State.STALE, "Observed drive failure does not refresh stale POST evidence")
	condition_sat["SAT-02"].motion = "HOLD"
	var empty_evidence: Array[Dictionary] = []
	assessed = CommsConditions.assess(condition_devices, condition_supply, condition_sat, empty_evidence)
	for category in CommsConditions.CATEGORIES:
		check(assessed[category].state == CommsConditions.State.INACTIVE, "Normal idle or unknown observation does not fabricate fault " + category)
	var annunciator_key: Array = comms._annunciator_key
	app._refresh_overview()
	check(is_same(annunciator_key, comms._annunciator_key) and comms._annunciator_canvas.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Unchanged conditions retain annunciator draw list and do not intercept input")
	var body_keys: Dictionary = comms._body_keys.duplicate()
	comms.refresh_network({"pending": app.station_session.state.network.pending_exchange_readings()})
	for id in body_keys:
		check(is_same(body_keys[id], comms._body_keys[id]), "Exchange register refresh retains body region " + id)
	check(app.station_session.state.network.pending_exchange_readings() == app.station_session.state.network.readings().pending, "Narrow exchange projection matches full network reading")
	check(comms._post_fraction({"operation_state":"INITIALIZING","sequence_elapsed":3,"sequence_total":8}) == 0.375 and comms._post_fraction({"operation_state":"INITIALIZING","sequence_elapsed":0,"sequence_total":8}) == 0.0,"POST uses actual published completion")
	check(comms._post_fraction({"operation_state":"INITIALIZING","sequence_elapsed":3,"sequence_total":0}) < 0.0 and comms._post_fraction({"operation_state":"READY","sequence_elapsed":8,"sequence_total":8}) < 0.0,"POST has no progress when total is unknown or sequence inactive")
	check(comms._activity_entry("TEST","TX",0,100).fraction == 0.0 and comms._activity_entry("TEST","RX",99,100).fraction == 0.99 and comms._activity_entry("TEST","WAIT ACK",100,100,false).fraction < 0.0,"Activity preserves exact byte fraction and suppresses acknowledgment bar")
	# Presentation-only fixture: phase-local fractions, unknown totals, waiting,
	# overflow and selection independence without introducing model traffic.
	var activity_fixture := {"pending": [
		{"uplink":"HF-01", "target":"RLY-01", "kind":"VERIFY", "phase":"TX", "bytes":20, "total":40},
		{"uplink":"SAT-01", "target":"WX-01", "kind":"STATUS", "phase":"WAIT", "bytes":0, "total":0},
		{"uplink":"SAT-02", "target":"RLY-02", "kind":"VERIFY", "phase":"RX", "bytes":0, "total":0},
		{"uplink":"SAT-01", "target":"RLY-03", "kind":"VERIFY", "phase":"TX", "bytes":0, "total":40}]}
	comms.refresh_network(activity_fixture)
	check(comms._activity_progress == [0.5, -1.0, -1.0] and comms._exchange_label.text == "ACTIVITY / 04 (+1)", "Activity register reports only known byte progress and explicit overflow")
	check(comms._exchange_phases[0].text == "TX 20/40B" and comms._exchange_phases[1].text == "WAIT", "Activity register distinguishes transfer and waiting phases")
	var heading_face = comms._reading_faces[comms._exchange_rows[0]]
	check(heading_face._lines[0] == [["HF-01","text","text_bright"],[" / ","text","muted"],["RLY-01 VERIFY","text","text"]],"Activity origin and target retain conventional distinct lettering")
	var waiting_face = comms._reading_faces[comms._exchange_phases[1]]
	check(waiting_face._lines[0] == [["WAIT","text","muted"]],"Waiting phase remains explicit without fabricated progress")
	var phase_face = comms._reading_faces[comms._exchange_phases[0]]
	check(phase_face.visible and phase_face._lines[0][1] == ["20/40","text","text"],"Activity byte quantities use conventional lettering")
	var count_face = comms._reading_faces[comms._exchange_label]
	for layout in count_face.layouts + phase_face.layouts:
		for run in layout.runs:
			check(not run.segment,"Inline activity count and byte quantity use no segment glyphs")
	var activity_key: Array = comms._activity_progress
	var activity_selection: String = comms.selected_id
	comms.select_device("HF-01")
	check(is_same(activity_key, comms._activity_progress) and comms._exchange_rows[0].text.contains("RLY-01"), "Equipment selection retains independent activity register")
	comms.refresh_network(activity_fixture)
	check(is_same(activity_key, comms._activity_progress), "Unchanged activity retains progress draw list")
	comms.select_device(activity_selection)
	comms.refresh_network({"pending": app.station_session.state.network.pending_exchange_readings()})
	check(comms._active_exchanges == 0 and comms._exchange_rows[0].text == "NO ACTIVE EXCHANGES" and comms._activity_progress == [-1.0,-1.0,-1.0], "Idle activity clears prior progress and displays explicit empty state")
	check(not phase_face.visible and comms._exchange_phases[0].self_modulate == Color.WHITE, "Idle activity clears styled byte field without leaving stale glyphs")
	check(not heading_face.visible and not waiting_face.visible and comms._exchange_rows[0].self_modulate == Color.WHITE,"Idle activity restores native empty-state caption and clears styled rows")
	check(state.export_state() == before, "Activity presentation fixture does not change station state")
	check(comms._path_glyphs.size() == 18 and comms._rf_wave_canvas.get_parent() == comms._traffic_canvas, "COMMS retained effects use bounded pools")
	# Detached presentation fixture: ice density must invalidate the body,
	# while changes within the same hatch band must not.
	var original_sat: Dictionary = comms._sat_snapshot
	comms._sat_snapshot = original_sat.duplicate(true)
	comms._sat_snapshot["SAT-01"].ice = 0.0
	comms._invalidate_diagram_if_changed()
	var dry_key: Array = comms._body_keys["SAT-01"]
	var other_keys: Dictionary = comms._body_keys.duplicate()
	comms._sat_snapshot["SAT-01"].ice = 0.1
	comms._invalidate_diagram_if_changed()
	check(dry_key != comms._body_keys["SAT-01"], "Ice onset invalidates only local equipment")
	for id in other_keys:
		if id != "SAT-01":
			check(is_same(other_keys[id], comms._body_keys[id]), "Ice onset preserves region " + id)
	var ice_key: Array = comms._body_keys["SAT-01"]
	comms._sat_snapshot["SAT-01"].ice = 0.11
	comms._invalidate_diagram_if_changed()
	check(is_same(ice_key, comms._body_keys["SAT-01"]), "Same ice band retains equipment region")
	comms._sat_snapshot = original_sat
	comms._invalidate_diagram_if_changed()
	var previous_hf: Dictionary = comms._hf_snapshot
	comms._hf_snapshot = previous_hf.duplicate(true)
	comms._hf_snapshot.rack = ""
	comms._invalidate_diagram_if_changed()
	var unassigned_key: Array = comms._body_keys["routes"]
	var equipment_key: Array = comms._body_keys["HF-01"]
	comms._hf_snapshot.rack = "NET-01"
	comms._invalidate_diagram_if_changed()
	check(unassigned_key != comms._body_keys["routes"] and is_same(equipment_key, comms._body_keys["HF-01"]), "Rack assignment invalidates routes, not HF equipment")
	comms._hf_snapshot = previous_hf
	comms._sync_rows()
	var row: Button = comms._rows["HF-01"]
	var row_caption := row.text
	var row_style := row.get_theme_stylebox("normal")
	comms._sync_rows()
	check(row.text == row_caption and is_same(row_style, row.get_theme_stylebox("normal")), "Unchanged COMMS register preserves caption and style")
	var path: Dictionary = comms._logical_path("HF-01","NET-01")
	check(comms._path_position(path,0.0).is_equal_approx(comms._routing_port("HF-01")) and comms._path_position(path,1.0).is_equal_approx(comms._routing_port("NET-01")), "Traffic route is antenna to rack; TX reverses it")
	# All six fixed paths retain orthogonal forward/reverse arrow tangents,
	# including immediately around bends.
	for terminal in comms.UPLINKS:
		for rack in comms.RACKS:
			var route: Dictionary = comms._logical_path(terminal,rack)
			for step in range(101):
				var fraction := float(step)/100.0
				var direction: Vector2 = comms._path_direction(route,fraction,false)
				check((is_zero_approx(direction.x) or is_zero_approx(direction.y)) and is_equal_approx(direction.length(),1.0) and direction == -comms._path_direction(route,fraction,true),"Route arrows remain orthogonal and reverse correctly")
	var routing_sat_before: Dictionary = comms._sat_snapshot
	var routing_hf_before: Dictionary = comms._hf_snapshot
	comms._sat_snapshot = routing_sat_before.duplicate(true)
	comms._hf_snapshot = routing_hf_before.duplicate(true)
	comms._sat_snapshot["SAT-01"].data.rack = "NET-01"
	comms._sat_snapshot["SAT-01"].data.active = true
	comms._sat_snapshot["SAT-02"].data.rack = "NET-01"
	comms._sat_snapshot["SAT-02"].data.active = false
	comms._hf_snapshot.rack = "NET-02"
	comms._hf_snapshot.active = true
	var entries: Array[Dictionary] = comms._committed_route_entries()
	check(entries == [{"source":"SAT-02","rack":"NET-01","reserved":false},{"source":"SAT-01","rack":"NET-01","reserved":true},{"source":"HF-01","rack":"NET-02","reserved":true}],"Simultaneous configured and reserved paths keep distinct sources and reservation paint priority")
	comms._sat_snapshot = routing_sat_before
	comms._hf_snapshot = routing_hf_before
	var local: Dictionary = comms._mechanical_status("SAT-01",{"ice_interlock":true,"motion":"TRACK","azimuth_deg":1.0})
	check(local == {"caption":"ICE LK","role":"warning"},"Ice interlock remains distinct from tracking")
	for id in ["SAT-01","SAT-02"]:
		var at: Vector2 = comms._status_point(id)
		var area: Rect2 = comms._local_status_area(id,at+Vector2(0,16))
		check(area.end.x < float(comms.ANTENNAS.find(id))*comms.COLUMN_WIDTH+158.0 and area.size.x >= 36.0,"Mechanical marker clears antenna control divider")
	check(app.station_session.state.hf_link.readings().channel == "A", "Native traffic fixture starts on channel A")
	# The preset is already configured. Reapplying it would be disabled
	# and leave a selection preview open, blocking assignment.
	comms._controls["HF-01/assign"].button_down.emit()
	comms._controls["HF-01/assign"].pressed.emit()
	comms._rows["NET-01"].button_down.emit()
	comms._rows["NET-01"].pressed.emit()
	comms._controls["HF-01/connect"].button_down.emit()
	comms._controls["HF-01/connect"].pressed.emit()
	app.station_session.advance(3.0)
	check(app.station_session.state.hf_link.is_linked(), "Direct SYS controls establish HF session")
	comms._controls["HF-01/query"].button_down.emit()
	comms._controls["HF-01/query"].pressed.emit()
	app.station_session.advance(1.0)
	check(comms._traffic_pulses.has("HF-01") and comms._traffic_pulses.get("HF-01",{}).get("tx",0)>0, "New measured native TX interval starts pulses")
	comms._process(0.2)
	var age: float = comms._traffic_age
	app._refresh_overview()
	check(is_equal_approx(comms._traffic_age,age), "Repeated refresh does not replay pulse")
	app._dispatch(1)
	app._dispatch(2)
	comms = app._communications
	check(comms._traffic_pulses.is_empty() and not comms.is_processing(), "Resumed COMMS does not replay prior traffic")
	app.station_session.advance(1.0)
	check(comms._traffic_pulses.is_empty(), "Native waiting interval has no data pulse")
	for i in range(8):
		app.station_session.advance(1.0)
		if comms._traffic_pulses.get("HF-01",{}).get("rx",0)>0:
			break
	check(comms._traffic_pulses.get("HF-01",{}).get("rx",0)>0, "Measured RX starts reverse pulses")
	comms._process(1.0)
	check(comms._traffic_pulses.is_empty() and not comms.is_processing(), "Effects expire and stop processing")
	check(not comms._rf_wave_canvas.visible and not comms._path_glyphs.any(func(glyph: Node2D) -> bool: return glyph.visible), "Expired COMMS traffic hides retained glyphs")
	app._refresh_overview()
	check(comms._traffic_pulses.is_empty(), "Expired interval cannot restart")
	comms._controls["HF-01/connect"].button_down.emit()
	comms._controls["HF-01/connect"].pressed.emit()
	check(not app.station_session.state.hf_link.active() and comms._traffic_pulses.is_empty(), "Disconnect removes traffic effects")
	app.free()


func _comms_button(button: Button) -> void:
	button.button_down.emit()
	button.pressed.emit()

# Keep asynchronous draw/layout checks isolated from the synchronous
# navigation fixture, whose viewport has not yet been container-sorted.
func _test_network_pan_layout() -> void:
	var state := State.new()
	var snapshot := state.network.readings()
	var now := state.scenario_seconds()
	var contacts := state.satellites.contacts
	var before := state.export_state()
	var map := NetworkPage.NetworkMap.new()
	map.restore_initial_pan(3060.0)
	map.clip_contents = true
	root.add_child(map)
	map.size = Vector2(640, 563)
	map.refresh(snapshot, contacts.timing_predictions(now), "node", "MERIDIAN", contacts.timing_predictions(now - 60))
	await process_frame
	await process_frame
	await process_frame
	check(not map._initial_pan_pending and is_equal_approx(map.pan, 3060.0), "Restoration retains pan beyond provisional reference limit")
	# Use an actual production catalogue entry displayed by this map,
	# rather than a legacy timing-fixture protocol identifier.
	var orbital_id := ""
	for id in snapshot.nodes:
		if snapshot.nodes[id].definition.kind == "ORBITAL" and map._shown.has(id):
			orbital_id = id
			break
	check(not orbital_id.is_empty(), "Production map exposes a known orbital for pan regression")
	if orbital_id.is_empty():
		map.free()
		return
	# Independent backdrop retains the exact crop and frame through
	# route/selection changes; map marks remain above the parent.
	check(map._backdrop_layer.get_parent() == map and map._backdrop_layer.show_behind_parent and map._ground_layer.get_index() > map._backdrop_layer.get_index() and map._border_layer.get_index() < map._traffic_layer.get_index(), "NETWORK preserves backdrop/connection/mark/frame/traffic order")
	var composition_counts := {"backdrop": 0, "routes": 0, "frame": 0}
	map._backdrop_layer.draw.connect(func(): composition_counts.backdrop += 1)
	map.draw.connect(func(): composition_counts.routes += 1)
	map._border_layer.draw.connect(func(): composition_counts.frame += 1)
	var backdrop_key: Array = map._backdrop_key
	var frame_key: Array = map._frame_key
	map.refresh(snapshot, contacts.timing_predictions(now), "node", orbital_id, contacts.timing_predictions(now - 60))
	await process_frame
	await process_frame
	check(is_same(backdrop_key, map._backdrop_key) and is_same(frame_key, map._frame_key), "Selection preserves backdrop and frame keys")
	check(composition_counts == {"backdrop": 0, "routes": 1, "frame": 0}, "Selection redraws connections without resubmitting terrain or frame")
	map.refresh(snapshot, contacts.timing_predictions(now), "node", "MERIDIAN", contacts.timing_predictions(now - 60))
	await process_frame
	await process_frame
	for id in composition_counts:
		composition_counts[id] = 0
	var orbit_before := map._point(orbital_id)
	var draw_counts := {"map": 0, "orbitals": 0}
	map.draw.connect(func(): draw_counts.map += 1)
	map._orbital_layer.draw.connect(func(): draw_counts.orbitals += 1)
	map.set_pan(120.0)
	await process_frame
	await process_frame
	# Headless display may omit CanvasItem draws; when it draws, pure
	# horizontal motion must not regenerate the fixed orbital graphics.
	if draw_counts.map > 0:
		check(draw_counts.orbitals == 0, "Pan redraw retains fixed orbital CanvasItem")
	check(map._point(orbital_id) == orbit_before and is_equal_approx(map.pan, 120.0), "Stable viewport preserves orbital position during deferred pan")
	check(composition_counts == {"backdrop": 1, "routes": 1, "frame": 0} and is_same(frame_key, map._frame_key) and backdrop_key != map._backdrop_key, "Actual pan refreshes exact crop and connections, not frame")
	# The main map and regional preview share the original pan geometry.
	var miniature := NetworkPage.PanoramaOverview.new()
	miniature.map = map
	miniature.size = Vector2(240, 56)
	root.add_child(miniature)
	# Lifetime-bound callbacks also allow freeing the preview before the map.
	map.pan_changed.connect(miniature.sync_viewport.unbind(1))
	map.resized.connect(miniature.sync_viewport)
	map.set_pan(1114.0)
	# Geometry is immediately usable before a deferred paint, including
	# after pan. Exact glyph beats a coincident label/route as before.
	var station_hit: Rect2 = map._hit_glyphs["MERIDIAN"]
	check(station_hit == map._station_rect() and {"kind": "node", "id": "MERIDIAN"} in map.hit_candidates(station_hit.get_center()), "Pan immediately publishes exact station hit")
	var immediate_key: Array = map._node_hit_key
	await process_frame
	await process_frame
	check(is_same(immediate_key, map._node_hit_key) and map._hit_glyphs["MERIDIAN"] == station_hit, "Draw does not regenerate or replace node hit geometry")
	var hover_counts := {"ground": 0, "orbital": 0}
	map._ground_layer.draw.connect(func(): hover_counts.ground += 1)
	map._orbital_layer.draw.connect(func(): hover_counts.orbital += 1)
	for id in composition_counts:
		composition_counts[id] = 0
	var motion := InputEventMouseMotion.new()
	motion.position = map._origin + station_hit.get_center() * map._scale_factor
	map._gui_input(motion)
	check(map._hovering("node", "MERIDIAN"), "Immediate ground glyph hover uses current layout")
	await process_frame
	await process_frame
	check(hover_counts == {"ground": 1, "orbital": 0} and composition_counts == {"backdrop": 0, "routes": 0, "frame": 0}, "Ground hover redraws only ground marks")
	map._clear_hover()
	await process_frame
	await process_frame
	for id in hover_counts:
		hover_counts[id] = 0
	# Actual visible orbital hit, not a synthetic edge selection.
	var orbital_hit: Rect2 = map._hit_glyphs[orbital_id]
	motion.position = map._origin + orbital_hit.get_center() * map._scale_factor
	map._gui_input(motion)
	check(map._hovering("node", orbital_id), "Orbital hover uses same node hit priority")
	await process_frame
	await process_frame
	check(hover_counts == {"ground": 0, "orbital": 1} and composition_counts == {"backdrop": 0, "routes": 0, "frame": 0}, "Orbital hover redraws only orbital marks")
	map._clear_hover()
	await process_frame
	await process_frame
	var ground_key: Array = map._ground_key
	var view_size: Vector2 = miniature._view_size
	var layer_counts := {"ground": 0, "miniature": 0, "marks": 0, "fill": 0, "outline": 0}
	map._ground_layer.draw.connect(func(): layer_counts.ground += 1)
	miniature.draw.connect(func(): layer_counts.miniature += 1)
	miniature._marks.draw.connect(func(): layer_counts.marks += 1)
	miniature._view_fill.draw.connect(func(): layer_counts.fill += 1)
	miniature._view_outline.draw.connect(func(): layer_counts.outline += 1)
	map.set_pan(1124.0)
	check(map._hit_glyphs["MERIDIAN"] == Rect2(station_hit.position - Vector2(10, 0), station_hit.size), "Pan moves station hit immediately before draw")
	check(is_same(ground_key, map._ground_key) and map._ground_layer.position.is_equal_approx(Vector2(-1124, 0)), "Pan within visible ground set retains panorama geometry")
	check(miniature._view_fill.position.is_equal_approx(miniature.viewport_box().position) and miniature._view_outline.position.is_equal_approx(miniature.viewport_box().position) and miniature._view_size == view_size, "Miniature moves both viewport layers without rebuilding rectangle")
	await process_frame
	await process_frame
	check(layer_counts == {"ground": 0, "miniature": 0, "marks": 0, "fill": 0, "outline": 0}, "Stable crop retains ground and miniature drawing commands")
	# Crossing the original visibility boundary must remove ground glyphs.
	map.set_pan(0.0)
	check(not map._hit_glyphs.has("MERIDIAN"), "Off-crop node is immediately removed from hit directory")
	check(map._ground_key != ground_key and map._ground_layer.position == Vector2.ZERO, "Crossing crop boundary invalidates ground marks")
	map.set_pan(1114.0)
	var changed := snapshot.duplicate(true)
	changed.nodes["RLY-01"].status = "NO REPLY"
	map.refresh(changed, contacts.timing_predictions(now), "node", "MERIDIAN", contacts.timing_predictions(now - 60))
	check(map._ground_key != ground_key, "Visible ground status change invalidates retained marks")
	var same_hits: Array = map._node_hit_key
	map.refresh(snapshot, contacts.timing_predictions(now), "node", "MERIDIAN", contacts.timing_predictions(now - 60))
	check(map._ground_key == ground_key, "Restored ground readings recover original display signature")
	check(is_same(same_hits, map._node_hit_key), "Status-only publication retains hit geometry")
	var prior_backdrop: Array = map._backdrop_key
	var prior_frame: Array = map._frame_key
	map.size = Vector2(960, 563)
	check(map._backdrop_key != prior_backdrop and map._frame_key != prior_frame, "Actual map resize changes backdrop and frame dependencies")
	check(map._scale_factor == map.view_scale() and map._hit_glyphs["MERIDIAN"] == map._station_rect(), "Resize publishes matching hit transform immediately")
	check(miniature._view_size != view_size and miniature._view_size.is_equal_approx(miniature.viewport_box().size), "Resize changes retained miniature viewport width")
	miniature.free()
	map.show_all_satellites = true
	map.refresh(snapshot, contacts.timing_predictions(now), "node", orbital_id, contacts.timing_predictions(now - 60))
	var full_hits := map._hit_glyphs.size()
	map.context_only = true
	map.refresh(snapshot, contacts.timing_predictions(now), "node", orbital_id, contacts.timing_predictions(now - 60))
	check(map._hit_glyphs.has(orbital_id) and map._hit_glyphs.size() <= full_hits, "Remote context filters hit geometry together with visible marks")
	for hit_id in map._hit_glyphs:
		check(map._shown.has(hit_id), "Context hit belongs to visible node " + hit_id)
	map.set_pan(5000.0)
	check(is_equal_approx(map.pan, 2880.0), "Settled viewport retains actual resize and pan limits")
	map.free()
	var superseded := NetworkPage.NetworkMap.new()
	superseded.restore_initial_pan(3060.0)
	root.add_child(superseded)
	superseded.size = Vector2(640, 563)
	superseded.set_pan(80.0)
	await process_frame
	await process_frame
	check(is_equal_approx(superseded.pan, 80.0) and not superseded._initial_pan_pending, "Explicit pan supersedes initial restoration")
	superseded.free()
	# Exercise the exact destruction race: the next-frame callback has
	# already been connected, but the instrument is closed before emission.
	var closed := NetworkPage.NetworkMap.new()
	closed.restore_initial_pan(3060.0)
	root.add_child(closed)
	closed._schedule_initial_pan()
	check(process_frame.is_connected(closed._finish_initial_pan), "Restoration has a lifetime-bound frame callback")
	closed.free()
	await process_frame
	await process_frame
	check(state.export_state() == before, "Isolated deferred drawing and early closure do not mutate simulation")

func _test_network_graphical_chain() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	var session = app.station_session
	session.set_physics_process(false)
	var state = session.state
	state.external_world.set_edge_enabled("T01", true)
	check(session.state.hf_link.readings().channel == "A" and session.hf_command("rack", "NET-01").accepted and session.hf_command("connect").accepted, "Graphical chain fixture HF")
	session.advance(3.0)

	app._dispatch(2)
	app._dispatch(8)
	await process_frame
	check(app.page == "network", "SYS opens NETWORK for graphical construction")
	if app.page != "network":
		app.free()
		return
	var page = app._network
	var before: Dictionary = state.network.export_state()
	var visual_key: Array = page._map._visual_key
	page.refresh(state.network.readings(), page._predictions, page._earlier_predictions)
	check(is_same(visual_key, page._map._visual_key), "Identical network map state retains visual key")
	_check_network_edge_inventory(page._map)
	var map_snapshot: Dictionary = state.network.readings()
	var contacts: Array[Dictionary] = [{"id": "ORB-01", "visible": true}]
	page._map.refresh(map_snapshot, contacts, "node", "MERIDIAN")
	var visible_key: Array = page._map._visual_key
	contacts = [{"id": "ORB-01", "visible": false, "seconds_to_start": 100}]
	page._map.refresh(map_snapshot, contacts, "node", "MERIDIAN")
	check(visible_key != page._map._visual_key, "Orbital contact transition invalidates map")
	var configured: Dictionary = map_snapshot.duplicate(true)
	configured.edges["T01"].configured = false
	page._map.refresh(configured, contacts, "node", "RLY-01")
	var potential_key: Array = page._map._visual_key
	var changed_connection: Dictionary = configured.duplicate(true)
	changed_connection.edges["T01"].configured = true
	page._map.refresh(changed_connection, contacts, "node", "RLY-01")
	check(potential_key != page._map._visual_key, "Configured connection invalidates network map")
	var evidence_key: Array = page._map._visual_key
	var verified: Dictionary = changed_connection.duplicate(true)
	verified.nodes["RLY-02"].status = "REACHABLE"
	verified.nodes["RLY-02"].path = {"edges": ["T01"], "uplink": "HF-01"}
	page._map.refresh(verified, contacts, "node", "RLY-01")
	check(evidence_key != page._map._visual_key, "Verified-route evidence invalidates network map")
	_check_network_edge_inventory(page._map)
	page._map.refresh(map_snapshot, page._predictions, page.selection_kind, page.selected_id, page._earlier_predictions)
	check(page._link_rows.has("N/RLY-01") and not page._link_rows.has("U/HF-01"), "Overview lists active nodes instead of uplinks")
	check(not page._link_rows.has("N/ORB-01") and not page._link_rows.has("N/ORB-02"), "Unlinked orbital catalogue entries are not active nodes")
	check(page._active_nodes_toggle.visible and page._link_register.visible and page._active_nodes_toggle.text.begins_with("[-]"),"Active nodes register starts expanded")
	var held_node: Button = page._link_rows["N/RLY-01"]
	held_node.button_down.emit()
	page._active_nodes_toggle.pressed.emit()
	check(not page._link_register.visible and page._active_nodes_toggle.text.begins_with("[+]"),"Active nodes header collapses only the list")
	page._refresh_link_register()
	check(not page._link_register.visible and page._link_rows.has("N/RLY-01"),"Telemetry retains collapsed register state and node identities")
	# Detached presentation-only observation: collapsed counts remain live,
	# but newly active node rows are materialized only on expansion.
	var original_snapshot: Dictionary = page._snapshot
	page._snapshot = original_snapshot.duplicate(true)
	page._snapshot.nodes["ORB-01"].status = "REACHABLE"
	page._refresh_link_register()
	check(not page._link_rows.has("N/ORB-01") and page._active_nodes_count==page._active_nodes().size(),"Collapsed register defers row construction while retaining current count")
	page._active_nodes_toggle.pressed.emit()
	check(page._link_register.visible and page._active_nodes_toggle.text.begins_with("[-]") and page._link_rows.has("N/ORB-01"),"Expansion materializes current observations")
	held_node.pressed.emit()
	check(page.selected_id=="MERIDIAN","Collapse cancels held row release even after expansion")
	page._snapshot = original_snapshot
	page._refresh_link_register()
	check(not page._link_rows.has("N/ORB-01"),"Expanded register removes expired identities")
	page._show_activity(true)
	page.select_item("node","RLY-01",false)
	check(page._title.text=="MERIDIAN" and page._map.selection_id=="RLY-01" and page.command_slots().get(3,{}).get("caption")=="BUILD","Hidden inspector defers presentation but retains current map and command authority")
	page._show_activity(false)
	check(page._title.text=="RLY-01" and page._link_rows.has("U/HF-01"),"INSPECT catches up on explicit tab return without another publication")
	page.select_item("node","MERIDIAN",false)
	check(page._inspector_scroll.vertical_scroll_mode==ScrollContainer.SCROLL_MODE_RESERVE and page._receipt_scroll.vertical_scroll_mode==ScrollContainer.SCROLL_MODE_RESERVE,"Both right registers reserve a stable scrollbar lane")
	_comms_button(page._link_rows["N/RLY-01"])
	check(page.selected_id == "RLY-01" and page._link_rows.has("U/HF-01") and not page._link_rows.has("N/RLY-01"), "Node inspection exposes only contextual access")
	check(not page.has_preview() and page.command_slots().get(3, {}).get("caption") == "BUILD", "Accessible node offers BUILD without starting preview")
	check(page._title.text=="RLY-01" and page._identity_status.text==page._snapshot.nodes["RLY-01"].status and page._fields_heading.text=="// ROUTE / ACCESS","Node identity and route fields use detached readings")
	check(page._service_summary.visible and page._observation_summary.visible and not page._record.visible,"Compact node capability and collapsed observation summary")
	check(page._field_register.columns==2,"Route readouts use paired metric cells")
	check(page._map._edge_visible("T01", {}) and not page._map._edge_visible("T03", {}), "Selected relay previews only its own predicted connections before BUILD")
	check(state.network.export_state() == before, "Inspection contact overlay makes no network changes")
	_comms_button(page._command_buttons[3])
	check(page.has_preview() and page._map.eligible_nodes.has("RLY-02"), "Explicit node BUILD exposes compatible next destination")
	check(not page._link_register.visible and page._title.visible and page._identity_kind.text == "BUILD" and page._preview_label.visible, "BUILD uses contextual preview rather than cumulative inspection registers")
	var held_access: Dictionary = page._selection.duplicate(true)
	check(not page.command_slots().has(0) and not page.command_slots().has(1),"Draft suppresses unrelated physical inspection cycling")
	page.cycle_selection(1)
	page.select_item("uplink","HF-01")
	check(page._selection==held_access and page.selected_id=="RLY-01" and page.selection_kind=="node","Unrelated inspection cannot displace held draft")
	page._open_choices([{"kind":"node","id":"WX-01"},{"kind":"node","id":"RLY-03"}])
	page._choose_target(1)
	check(page._choices.is_empty() and page._selection==held_access and page.command_slots().get(7,{}).get("action")=="clear" and page._fixed_buttons["BUILD"].button_pressed,"Ineligible choice restores the ordinary draft commands")
	page._open_choices([{"kind": "edge", "id": "T01"}, {"kind": "edge", "id": "T03"}])
	check(page._choice.visible and page._choice.get_child_count() == 3 and page.command_slots().get(7, {}).get("action") == "clear_choice", "Geometric ambiguity exposes direct rows and cancel")
	check(page._choice.get_index()==0 and page._inspector_scroll.scroll_vertical==0,"Explicit ambiguity presents its choices above the scrolling technical register")
	_right_click()
	check(page.has_preview() and page._choices.is_empty(), "Cancel choice preserves construction preview")
	# Presentation-only parallel-edge fixture: higher rate selected directly;
	# explicitly replace the last unsubmitted hop using the ordinary row.
	page._snapshot.edges["T01_ALT"] = page._snapshot.edges["T01"].duplicate(true)
	page._snapshot.edges["T01_ALT"].rate = int(page._snapshot.edges["T01"].rate) * 2
	page._map.selected.emit("node", "RLY-02")
	check(page._choices.is_empty() and page._selection.path.edges == ["T01_ALT"], "Destination selects highest-capacity edge without chooser")
	check(page._connection_rows.has("T01") and page._replacement_for("T01"), "Alternative last hop remains available in register")
	if page._connection_rows.has("T01"):
		_comms_button(page._connection_rows["T01"])
	check(page._selection.path.edges == ["T01"], "Explicit replacement keeps exact path and destination")
	page._snapshot.edges.erase("T01_ALT")

	_comms_button(page._command_buttons[2])
	page._map.selected.emit("node", "RLY-02")
	check(not page._connection_rows.has("T03"), "Onward destinations are map-only; override register contains only the latest hop alternatives")
	page._map.selected.emit("node","WX-01")
	check(page.has_preview() and page._selection.get("path", {}).get("edges", []) == ["T01", "T03"], "Graphical multi-hop selection")
	if not page.has_preview():
		app.free()
		return
	check(not page.command_slots().has(5) and not page.command_slots().has(6), "Unknown final edge has no disable/remove command")
	check(page._field_rows[0][1].text=="CAPACITY" and page._field_rows[0][2].text.contains("B/s"), "Preview register uses model capacity")
	check(page._draft_rows.size()==4 and page._draft_rows[1][0]=="RLY-01" and not page._draft_rows[1][3] and page._draft_rows[-1][0]=="WX-01" and page._draft_rows[-1][3],"Draft diagram distinguishes pinned access and proposed destination")
	check(page._map.preview_edges == ["T01","T03"],"Map retains ordered preview without connection captions")
	check(page._preview_label.text.contains("ENDPOINT REACHED") and page._connection_rows.is_empty() and page._map.eligible_edges.is_empty(), "Nonforwarding weather endpoint shows summary without speculative links")
	check(not page._map._edge_visible("S01", {}), "Weather endpoint does not expose unrelated satellite link")
	page._map.selected.emit("node", "RLY-03")
	check(page._selection.path.edges == ["T01", "T03"] and page.selected_id=="WX-01", "Nonforwarding endpoint rejects onward extension and retains actual tail")
	_comms_button(page._command_buttons[2])
	check(page._selection.path.edges == ["T01"] and page._map.eligible_edges.has("T03"), "UNDO removes last hop and restores extension choices")
	page._map.selected.emit("node", "WX-01")
	check(state.network.export_state() == before, "Construction and undo are nonmutating")
	var held = page._command_buttons[4]
	held.button_down.emit()
	_comms_button(page._command_buttons[2])
	held.pressed.emit()
	check(state.network.export_state() == before, "Changed held CONNECT cannot submit shorter path")
	page._map.selected.emit("node", "WX-01")
	var submit_pan: float = page._map.pan
	_comms_button(page._command_buttons[4])
	check(not page.has_preview() and not page._active_chain("HF-01").is_empty(), "Direct SYS CONNECT starts timed chain")
	check(page.selection_kind == "node" and page.selected_id == "WX-01" and page._map.pan == submit_pan and page._inspection_view.visible, "Accepted command retains endpoint, pan and inspection")
	check(page._route_receipt.text.contains("WX-01") and page._fixed_buttons["BUILD"].disabled, "Actual active chain remains in the lower receipt; no new BUILD access")
	if page._active_chain("HF-01").is_empty():
		app.free()
		return
	check(page._map.chain_marks().get("T01", []) == ["1/2 TX"] and page._map.chain_marks().get("T03", []) == ["2/2 NEXT"], "Map marks current and future hops separately from verified routes")
	page.select_item("uplink", "HF-01")
	check(not page.has_preview() and page.command_slots().get(3, {}).get("action") == "cancel_chain", "Active chain inspection takes precedence over new preview")
	for i in range(70):
		if page._active_chain("HF-01").is_empty():
			break
		session.advance(1.0)
	var readings: Dictionary = state.network.readings()
	check(readings.edges["T01"].configured and readings.edges["T03"].configured, "Timed graphical chain establishes both terrestrial hops")
	page._map.selected.emit("node", "WX-01")
	check(page._connection_rows.has("T03") and page._connection_rows.size() == 1, "Weather endpoint inspection only lists retained connection")
	page._nodes_button.pressed.emit()
	check(page._link_rows.has("N/WX-01") and not page._link_rows.has("U/HF-01"), "NODES returns to active node overview without changing network")
	page._map.selected.emit("node", "RLY-02")
	_comms_button(page._command_buttons[3])
	check(page.has_preview() and page._selection.get("prefix_count", -1) == 1 and not page.command_slots().has(2), "Remote node build pins confirmed access prefix; UNDO cannot remove it")
	_right_click()
	page._map.selected.emit("node", "RLY-01")
	_comms_button(page._connection_rows["T01"])
	check(page.command_slots().get(3, {}).get("action") == "manage_edge", "Node connection register exposes explicit management")
	_comms_button(page._command_buttons[3])
	check(page.command_slots().has(5) and page.command_slots().has(6), "Confirmed final edge exposes deliberate disable/remove")
	var managed: Dictionary = page._selection.duplicate(true)
	page._map.selected.emit("node", "WX-01")
	check(page._selection == managed and not page.command_slots().has(2), "MANAGE pins exact final edge and does not permit accidental extension or undo")
	_right_click()
	check(app.page == "network" and not page.has_preview(), "BACK cancels new preview in SYS without removing confirmed edges")
	app.free()


# Exercise the exact commissioned dual-band native access and parallel
# terrestrial pair, with real acquisition but no submitted construction.
func _test_authored_build_defaults() -> void:
	var app = Scene.instantiate()
	root.add_child(app)
	await process_frame
	var session = app.station_session
	session.set_physics_process(false)
	var state = session.state
	var target := "DAT-01"
	var destination := "RLY-26"
	var hf_edge := "GROUND:HF:DAT-01:RLY-26"
	var vhf_edge := "GROUND:VHF:DAT-01:RLY-26"
	for id in ["HF-01","VHF-01"]:
		var radio = state.terrestrial_radio(id)
		if radio.readings().channel != target:
			check(session.terrestrial_command(id,"channel",target).accepted,"Dual-band target")
		check(session.terrestrial_command(id,"rack","NET-01" if id == "HF-01" else "NET-02").accepted,"Dual-band independent rack")
		check(session.terrestrial_command(id,"connect").accepted,"Dual-band acquire")
	session.advance(3.0)
	check(state.hf_link.is_linked() and state.vhf_link.is_linked(),"Both authored paths linked")
	app.page = "network"
	app._render()
	await process_frame
	var page = app._network
	var before: Dictionary = state.export_state()
	page.select_item("node",target)
	_comms_button(page._command_buttons[3])
	check(page.has_preview() and page._selection.get("binding",{}).get("uplink","") == "VHF-01" and page._choices.is_empty(),"BUILD defaults to VHF access over HF")
	if not page.has_preview():
		app.free()
		return
	check(page._access_rows.size() == 2,"Both confirmed prefixes have direct access rows")
	for row in page._access_rows.values():
		if row.get_meta("access").binding.uplink == "HF-01":
			_comms_button(row)
			break
	check(page._selection.binding.uplink == "HF-01","Explicit access row overrides default")
	for row in page._access_rows.values():
		if row.get_meta("access").binding.uplink == "VHF-01":
			_comms_button(row)
			break
	check(page._selection.binding.uplink == "VHF-01","Explicit access returns to VHF")
	check(page._connection_rows.is_empty() and page._fixed_buttons["BUILD"].button_pressed, "Pinned access has no latest-hop overrides; BUILD remains latched")
	page._map.selected.emit("node",destination)
	check(page._selection.path.edges == [vhf_edge] and page._choices.is_empty(),"Authored destination defaults to VHF")
	check(page._draft_rows[-1][1]=="VHF" and page._map.preview_edges == [vhf_edge],"Draft diagram preserves explicit VHF identity and independent proposal index")
	check(not page._map._construction_dim(destination) and page._map._construction_dim("LOG-02"),"Construction dims unrelated known installations without removing them")
	var pinned: Dictionary = page._selection.duplicate(true)
	page.refresh(state.network.readings(),page._predictions,page._earlier_predictions)
	check(page._selection == pinned,"Refresh never reranks the held path")
	var map = page._map
	map.set_pan(1114.0)
	var points: Array = map._ground_edge_points(page._snapshot.edges[hf_edge],false)
	var mid: Vector2 = (points[0]+points[1])*0.5
	check({"kind":"hop","id":hf_edge} in map.build_track_hits(mid),"Parallel HF track is an immediate BUILD hit")
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = map._origin + mid * map._scale_factor
	event.pressed = true
	map._gui_input(event)
	event.pressed = false
	map._gui_input(event)
	check(page._selection.path.edges == [hf_edge],"Short click replaces unsubmitted VHF hop with HF")
	check(page._draft_rows[-1][1]=="HF" and page._map.preview_edges == [hf_edge],"Explicit track override retains proposal index and changes band only")
	check(page._connection_rows.has(vhf_edge) and page._connection_rows.size()==1,"Only latest-hop VHF override remains accessible")
	check(page._connection_rows[vhf_edge].text.contains("USE VHF /") and page._connection_rows[vhf_edge].text.contains("B/s"),"Latest-hop override is a compact band and capacity row")
	if page._connection_rows.has(vhf_edge):
		_comms_button(page._connection_rows[vhf_edge])
	check(page._selection.path.edges == [vhf_edge],"Direct row replaces HF with VHF")
	_comms_button(page._command_buttons[7])
	check(not page.has_preview() and map.build_track_hits(mid).is_empty(),"Cancel clears BUILD-only track targets")
	check(state.export_state() == before,"Access selection, track override and cancel are presentation-only")
	# The lamps depend on detached readings, not selection or guesses.
	var lamp_key: Array = page._annunciator_key
	check(["HF-01",true,1,false] in lamp_key and ["VHF-01",true,1,false] in lamp_key and ["BUILD",false,1,false] in lamp_key,"Linked radios illuminate independently; no preview operation lamp")
	page._refresh_network_annunciators()
	check(is_same(lamp_key,page._annunciator_key),"Identical lamp state retains draw list")
	var live: Dictionary = page._snapshot
	page._snapshot = live.duplicate(true)
	page._snapshot.uplinks = [{"id":"SAT-LR","linked":true},{"id":"HF-01","linked":false},{"id":"VHF-01","linked":true}]
	page._snapshot.chains = [{"status":"ACTIVE"}]
	page._snapshot.pending = [{"kind":"DOWNLOAD"}]
	page._refresh_network_annunciators()
	check(page._annunciator_key[0] == ["SAT-LR",true,2,false] and ["BUILD",true,1,false] in page._annunciator_key and ["DL",true,1,false] in page._annunciator_key,"Paired link spans both satellite positions; actual operation and download lamps")
	var slot_count := 0
	for lamp in page._annunciator_key:
		slot_count += int(lamp[2])
	check(slot_count == 8,"Paired mode retains fixed strip allocation")
	page._lamp_traffic_interval = -2
	page.refresh_traffic({"interval_end":100,"routes":[{"direction":"rx","bytes":12,"uplink":"VHF-01","nodes":[target],"edges":[]}]})
	check(not page._lamp_rx,"Historical traffic does not light lamp on entry")
	page.refresh_traffic({"interval_end":101,"routes":[{"direction":"rx","bytes":12,"uplink":"VHF-01","nodes":[target],"edges":[]}]})
	check(["RX",true,1,false] in page._annunciator_key and ["TX",false,1,false] in page._annunciator_key,"Fresh positive routed bytes illuminate only corresponding direction")
	page.refresh_traffic({"interval_end":102,"routes":[]})
	check(not page._lamp_rx and not page._lamp_tx,"Next idle interval clears traffic")
	page._snapshot = live
	page._refresh_network_annunciators()
	check(state.export_state() == before,"Annunciator fixtures do not modify simulation")
	# Actual successful relay construction must leave the fixed controls and
	# selected forwarding endpoint ready for immediate onward construction.
	page.select_item("node",target,false)
	var build_button: Button = page._fixed_buttons["BUILD"]
	var connect_button: Button = page._fixed_buttons["CONNECT"]
	var retained_pan: float = map.pan
	_comms_button(build_button)
	page._map.selected.emit("node",destination)
	check(page._selection.path.edges == [vhf_edge] and not connect_button.disabled,"Permanent CONNECT is bound to the exact selected VHF hop")
	_comms_button(connect_button)
	check(page.selected_id == destination and map.pan == retained_pan and page._inspection_view.visible,"Successful submission keeps the destination and current view")
	check(build_button.disabled and connect_button.disabled and page._route_receipt.text.contains("ACTIVE"),"Pending chain inhibits repeated construction and reports actual progress")
	for step in range(100):
		if page._active_chain("VHF-01").is_empty():
			break
		session.advance(1.0)
	# Configuration ACK and subsequent end-to-end status evidence are
	# separate model observations. BUILD uses the confirmed control prefix,
	# not the asynchronous node status report.
	check(page._snapshot.edges[vhf_edge].configured and page._route_receipt.text.contains("COMPLETE"),"Actual chain ACK confirms the chosen edge and lower receipt")
	check(not page._access_to(destination).is_empty() and not build_button.disabled,"Confirmed control access restores BUILD on the new forwarding endpoint")
	if not build_button.disabled:
		_comms_button(build_button)
		check(page._selection.path.nodes == [target,destination] and page._selection.get("prefix_count",-1) == 1 and page._map.eligible_nodes.has("RLY-27"),"Next BUILD reuses the newly verified prefix without reselecting a relay")
		_right_click()
	check(page._fixed_buttons["BUILD"] == build_button and page._fixed_buttons["CONNECT"] == connect_button and map.pan == retained_pan,"Repeated construction retains native button identities and map pan")
	app.free()
	await process_frame

func _network_history_text(page: NetworkPage) -> String:
	var lines := PackedStringArray()
	for card in page._history_records:
		if card.panel.visible:
			lines.append("%s / %s / %s" % [card.title.text,card.identity.text,card.status.text])
	return "\n".join(lines)

func _test_network_fault_activity() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	var session = app.station_session
	session.set_physics_process(false)
	var state = session.state
	check(not state.external_world.edge_available("T01", state.scenario_seconds()), "Scenario retains initial T01 physical fault")
	check(session.state.hf_link.readings().channel == "A" and session.hf_command("rack", "NET-01").accepted and session.hf_command("connect").accepted, "Fault activity fixture HF")
	session.advance(3.0)

	app._dispatch(2)
	app._dispatch(8)
	await process_frame
	if app.page != "network":
		check(false, "Fault fixture opens NETWORK")
		app.free()
		return
	var page = app._network
	page.select_item("node", "RLY-01")
	_comms_button(page._command_buttons[3])
	check(page.has_preview() and page._map.eligible_edges.has("T01"), "Known compatible T01 remains selectable despite hidden fault")
	if not page.has_preview() or not page._map.eligible_edges.has("T01"):
		app.free()
		return
	page._map.selected.emit("node","RLY-02")
	check(page.command_slots().has(4) and page._preview_label.text.contains("CONNECT / READY TO SUBMIT"), "Hidden failure does not preflight-reject valid connection selection")
	if not page.command_slots().has(4):
		app.free()
		return
	_comms_button(page._command_buttons[4])
	check(page._inspection_view.visible and page.selected_id == "RLY-02" and not page._active_chain("HF-01").is_empty(), "Accepted CONNECT retains destination and inspection")
	page._activity_toggle.pressed.emit()
	check(page._activity_view.visible and page._activity_header.visible and not page._identity.visible, "ACTIVITY tab opens live register with pinned software tabs")
	check(page._operation_cards.has("HF-01") and page._operation_cards["HF-01"].status.text.contains("ACTIVE"),"Active chain is presented independently of its transport")
	_comms_button(page._operation_rows["HF-01"])
	check(page._inspection_view.visible and page.selection_kind=="uplink" and page.selected_id=="HF-01" and page.command_slots().get(3,{}).get("action")=="cancel_chain","INSPECT UPLINK opens the actual uplink inspector and retains cancellation")
	page._activity_toggle.pressed.emit()
	var receipt: String = page._receipt_scope.text
	check(receipt.contains("ACCEPTED") and receipt.contains("RLY-02"),"Local command receipt captures original destination and acceptance")
	# Same-second admission across uplinks is ordered by the actual
	# monotonic chain ID, not the alphabetically sorted uplink inventory.
	var saved_snapshot: Dictionary = page._snapshot
	page._snapshot = saved_snapshot.duplicate(true)
	var older: Dictionary = page._snapshot.chains[0].duplicate(true)
	var newer: Dictionary = older.duplicate(true)
	older.status = "CANCELED"
	newer.status = "COMPLETE"
	newer.id = int(older.id)+1
	newer.binding.uplink = "VHF-01"
	page._snapshot.chains = [older,newer]
	page.selection_kind = "node"
	page.selected_id = "RLY-02"
	page._refresh_route_receipt()
	check(page._route_receipt.text.contains("VHF-01") and page._route_receipt.text.contains("COMPLETE"),"Same-second receipt selects latest actual chain identity")
	older.status = "ACTIVE"
	page._refresh_route_receipt()
	check(page._route_receipt.text.contains("HF-01") and page._route_receipt.text.contains("ACTIVE"),"Active receipt takes precedence over newer terminal chain")
	page._snapshot = saved_snapshot
	page.selection_kind = "uplink"
	page.selected_id = "HF-01"
	page._refresh_route_receipt()
	# Presentation-only projection proves progress belongs to TX/RX, not
	# waiting or queued work. Do not mutate the actual model.
	var live_snapshot: Dictionary = page._snapshot
	page._snapshot = live_snapshot.duplicate(true)
	page._snapshot.pending = [{"uplink":"HF-01","sequence":501,"target":"RLY-02","kind":"STATUS","phase":"TX","bytes":12,"total":24}]
	page._snapshot.queued_queries = ["WX-01"]
	page._refresh_exchanges()
	var exchange: Dictionary = page._exchange_rows["X/HF-01/501"]
	check(exchange.meter.visible and is_equal_approx(exchange.meter.value,50.0) and page._exchange_rows["Q/WX-01"].status.text=="QUEUED" and not page._exchange_rows["Q/WX-01"].meter.visible,"Actual phase bytes and queued state use separate records")
	page._snapshot.pending[0].phase = "WAIT REPLY"
	page._snapshot.pending[0].reply_wait_seconds = 2.0
	page._refresh_exchanges()
	check(page._exchange_rows["X/HF-01/501"].panel==exchange.panel and not exchange.meter.visible and exchange.status.text.contains("WAIT REPLY"),"Same exchange card retained; waiting is not byte progress")
	page._snapshot = live_snapshot
	page._refresh_activity()
	for i in range(60):
		if page._active_chain("HF-01").is_empty():
			break
		session.advance(1.0)
	check(page._operation_rows.has("HF-01"), "Latest operation retained in activity register")
	if page._operation_rows.has("HF-01"):
		check(page._operation_cards["HF-01"].status.text.contains("UNCERTAIN") and page._operation_cards["HF-01"].status.text.contains("ACK NOT CONFIRMED"), "No ACK appears as uncertain operation, not confirmed configuration")
	check(not state.network.readings().edges["T01"].configured, "Failed physical path has no confirmed logical connection")
	page._history_button.pressed.emit()
	check(page._history_view.visible and not page._live_view.visible and _network_history_text(page).contains("NO ACK") and _network_history_text(page).contains("UNCERTAIN"), "History distinguishes submitted chain, no ACK and terminal uncertainty")
	var journal: Array = state.network.readings().events
	check(journal.size() == 3 and journal[0].outcome == "ACCEPTED", "Automatic verification does not flood operator journal")
	# Presentation-only fixture verifies stable paging during a new event.
	var rows: Array = []
	for i in range(13):
		var entry: Dictionary = journal[0].duplicate(true)
		entry.id = i + 1
		entry.reference = i + 1
		rows.append(entry)
	page._snapshot.events = rows
	page._refresh_history()
	check(page._history_range.text == "EVENTS 1-6 / 13" and page._history_records[0].event_id==13 and page._history_records[5].event_id==8, "Newest six journal records displayed in order")
	page._history_older.pressed.emit()
	var anchor: int = page._history_anchor
	var prior_text := _network_history_text(page)
	var incoming: Dictionary = rows[-1].duplicate(true)
	incoming.id = 14
	incoming.reference = 14
	rows.append(incoming)
	page._refresh_history()
	check(page._history_anchor == anchor and _network_history_text(page) == prior_text, "Older journal page remains stable as events arrive")
	page._snapshot.events = journal
	page._history_anchor = 0
	page._live_button.pressed.emit()
	check(page._live_view.visible and not page._history_view.visible and state.network.readings().events == journal, "Return to live activity without changing journal")
	page._map.selected.emit("node", "RLY-01")
	check(page._inspection_view.visible and page._connection_rows["T01"].text.contains("UNCERTAIN"), "Node-local connection register retains observed unresolved operation")
	check(page._receipt_scope.text==receipt and page._route_receipt.text=="NO SELECTED CHAIN","Latest command receipt retains original scope without duplicating unrelated selected node")
	page._nodes_button.pressed.emit()
	check(page._link_rows.has("N/RLY-02") and page._link_rows["N/RLY-02"].text.contains("OP UNCERTAIN"), "Active overview identifies unresolved edge operation without asserting node failure")
	app.free()


func _test_comms_operator_interaction() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)

	app._dispatch(2)
	var comms = app._communications
	await process_frame
	var state = app.station_session.state
	var hf = state.hf_link
	var sat = state.satellites.data_session("SAT-01")
	var now: int = state.scenario_seconds()
	_comms_button(comms._controls["SAT-01/port"])
	check(comms._assignment == "SAT-01" and sat.rack.is_empty(), "Source port opens nonmutating routing preview")
	_comms_button(comms._controls["NET-01/port"])
	check(sat.rack == "NET-01" and comms._assignment.is_empty(), "Destination port commits one configured route")
	_comms_button(comms._controls["SAT-01/assign"])
	check(comms._controls["NET-01/port"].disabled and comms._controls["register/inspect"].text == "UNASSIGN", "Current destination cannot be assigned again; explicit clear available")
	_comms_button(comms._controls["register/detail"])
	check(sat.rack == "NET-01" and comms._assignment.is_empty(), "Pointer cancel preserves route")
	_comms_button(comms._controls["SAT-01/port"])
	comms._controls["NET-02/port"].button_down.emit()
	_right_click()
	comms._controls["NET-02/port"].pressed.emit()
	check(sat.rack == "NET-01", "Cancelled held destination cannot commit")
	_comms_button(comms._controls["SAT-01/port"])
	_comms_button(comms._controls["register/inspect"])
	check(sat.rack.is_empty() and state.scenario_seconds() == now and comms._assignment.is_empty(), "Explicit pointer unassignment clears route without advancing time")
	_comms_button(comms._controls["SAT-01/target"])
	check(comms._controls["SAT-01/target"].text == "ORB --", "Opening target choices does not mutate configuration")
	check(comms._choice_source == "SAT-01" and comms._controls["register/inspect"].disabled, "Selection register opens with no pending change")
	_comms_button(comms._controls["choice/row1"])
	check(comms._choice_candidate == "ORB-02" and state.satellites.readings(now).units["SAT-01"].target.is_empty(), "Selecting a candidate does not configure the dish")
	_right_click()
	check(comms._choice_source.is_empty() and state.satellites.readings(now).units["SAT-01"].target.is_empty(), "Right-click cancels target preview in place")
	_comms_button(comms._controls["SAT-01/target"])
	_comms_button(comms._controls["choice/row1"])
	_comms_button(comms._controls["register/inspect"])
	check(comms._controls["SAT-01/target"].text == "ORB-02" and state.satellites.readings(now).units["SAT-01"].target == "ORB-02", "Target field displays committed orbital identity")
	_comms_button(comms._controls["SAT-01/track"])
	check(comms._controls["SAT-01/target"].disabled and comms._rows["SAT-01"].text.contains("AUTO"), "Tracking intent visible and target protected")
	_comms_button(comms._controls["SAT-01/track"])
	check(not comms._controls["SAT-01/target"].disabled, "HOLD enables target selection")
	check(hf.readings().channel == "A" and comms._controls["HF-01/channel"].text == "CH A", "Overview shows initial HF preset")
	_comms_button(comms._controls["HF-01/channel"])
	_comms_button(comms._controls["choice/row1"])
	_comms_button(comms._controls["register/inspect"])
	_comms_button(comms._controls["HF-01/channel"])
	_comms_button(comms._controls["choice/row0"])
	_comms_button(comms._controls["register/inspect"])
	check(hf.readings().channel == "A" and comms._controls["HF-01/channel"].text == "CH A", "HF field displays configured channel")
	_comms_button(comms._controls["HF-01/channel"])
	_comms_button(comms._controls["choice/row1"])
	comms._controls["register/inspect"].button_down.emit()
	_comms_button(comms._controls["choice/row0"])
	comms._controls["register/inspect"].pressed.emit()
	check(hf.readings().channel == "A", "Stale APPLY cannot commit after changing candidate")
	_comms_button(comms._controls["choice/row1"])
	app._dispatch(1)
	app._dispatch(2)
	comms = app._communications
	check(comms._choice_source.is_empty() and hf.readings().channel == "A", "Subsystem navigation discards uncommitted channel preview")
	_comms_button(comms._controls["HF-01/port"])
	_comms_button(comms._controls["NET-01/port"])
	_comms_button(comms._controls["HF-01/connect"])
	app.station_session.advance(3.0)
	check(hf.active() and comms._controls["HF-01/port"].disabled and comms._controls["HF-01/assign"].disabled, "Active reservation locks routing changes")
	_comms_button(comms._controls["HF-01/connect"])
	comms.select_device("NET-01")
	check(comms._rack_detail.text.contains("OWNER: NONE") and comms._rack_detail.text.contains("HF-01"), "Rack register distinguishes configured terminals from active owner")
	for terminal in comms.UPLINKS:
		for rack in comms.RACKS:
			var path: Dictionary = comms._logical_path(terminal,rack)
			var points: PackedVector2Array = path.points
			var bay: Rect2 = comms._antenna_bay_rect(terminal)
			check(points[0] == comms._routing_port(terminal) and points[1].x == points[0].x and points[1].y >= bay.end.y + 8.0, "Route exits compact antenna bay directly below its port")
			var lane: float = comms.ROUTE_LANE_TOP + float(comms.ANTENNAS.find(terminal))*comms.ROUTE_LANE_PITCH
			var corridor: Rect2 = comms.ROUTE_CORRIDOR
			check(points[1].y == lane and points[2].y == lane and corridor.has_point(points[1]) and corridor.has_point(points[2]) and maxf(points[1].x,points[2].x) < comms.ROUTE_FIELD_RIGHT and points[-1] == comms._routing_port(rack), "Terminal-specific route lane remains inside corridor, clear of legend and register")
	comms.select_device("HF-01")
	await process_frame
	check(comms.DETAIL_FRAME.encloses(Rect2(comms._hf_detail.position,comms._hf_detail.size)) and comms._hf_detail.position.y+comms._hf_detail.size.y <= comms._controls["register/inspect"].position.y, "Equipment detail stays inside its frame, clear of central annunciators and inspection controls")
	_comms_button(comms._controls["register/inspect"])
	check(app.page == "hf_link", "Direct HF inspection from register")
	_right_click()
	comms = app._communications
	comms.select_device("NET-02")
	_comms_button(comms._controls["register/equip"])
	check(app.page == "equipment" and app._communications.selected_id == "NET-02", "Exact rack equipment inspection")
	app.queue_free()
	await process_frame

func _test_satellite_instrument_navigation() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)

	app._dispatch(2)
	for id in ["HF-01","VHF-01","NET-01","NET-02"]:
		_comms_button(app._communications._rows[id])
		check(app.page == ("hf_link" if id == "HF-01" else "equipment"), "Status button opens corresponding instrument")
		if id != "HF-01":
			check(app._communications.selected_id == id, "Equipment inspection preserves exact device")
		_right_click()
		check(app.page == "communications" and app._communications.selected_id == id, "Inspection BACK preserves selection")
	_comms_button(app._communications._rows["SAT-01"])
	var page = app._satellite
	await process_frame
	var state = app.station_session.state
	var now: int = state.scenario_seconds()
	var sky = page._sky
	var radius: float = sky._radius()
	var contact: Dictionary = sky.predictions[0]
	var point: Vector2 = sky._point(contact.azimuth_deg,contact.elevation_deg,sky.size*0.5,radius)
	var hit: String = sky._hit(point)
	var original_sky_rect: Rect2 = sky.get_global_rect()
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.position = point
	down.pressed = true
	sky._gui_input(down)
	var up := down.duplicate() as InputEventMouseButton
	up.pressed = false
	sky._gui_input(up)
	check(page._target_preview and state.satellites.readings(now).units["SAT-01"].target.is_empty(), "Sky marker opens preview without changing target")
	await process_frame
	check(sky.get_global_rect().is_equal_approx(original_sky_rect) and page._passes.visible, "Target register keeps sky geometry and contact timings stable")
	if hit == "AMBIGUOUS":
		check(page._candidate.is_empty(), "Overlapping sky markers require explicit choice")
	else:
		check(page._candidate == contact.id, "Sky marker click selects matching candidate")
	_comms_button(page._smart_rows[page._smart_ids.find("ORB-02")])
	check(page._candidate == "ORB-02", "Contact register can select alternative target")
	check(not page._selection_overlay.visible and page._normal_readings.modulate.a == 1.0, "Target preview retains right-hand tracking readings")
	if hit != "AMBIGUOUS":
		sky._gui_input(down)
		_comms_button(page._smart_rows[page._smart_ids.find("ORB-01")])
		sky._gui_input(up)
		check(page._target_preview and state.satellites.readings(now).units["SAT-01"].target.is_empty(), "Changing candidate invalidates a held sky click")
		_comms_button(page._smart_rows[page._smart_ids.find("ORB-02")])

	check(page._target_preview and page._candidate == "ORB-02" and app.shell.buttons[9].command == "BACK", "Side CANCEL accompanies target preview")
	_right_click()
	check(app.page == "satellite" and not page._target_preview, "Right-click cancels preview in place")

	if hit != "AMBIGUOUS":
		sky._gui_input(down)
		sky._gui_input(up)
		check(page._target_preview and page._candidate == contact.id, "First marker click previews")
		sky._gui_input(down)
		sky._gui_input(up)
		check(not page._target_preview and state.satellites.readings(now).units["SAT-01"].target == contact.id, "Second click confirms same predicted marker")
	else:
		page._orb_box.pressed.emit()
		_comms_button(page._smart_rows[page._smart_ids.find("ORB-01")])
		_comms_button(page._smart_rows[page._smart_ids.find("ORB-01")])
	check(state.satellites.readings(now).units["SAT-01"].target == "ORB-01", "Repeated register or marker click commits selected target")
	_comms_button(page._track_button)
	check(state.satellites.readings(now).units["SAT-01"].track_requested and not page._sky.selectable, "Direct tracking inhibits sky target selection")
	_comms_button(page._heat_buttons[2])
	check(state.satellites.readings(now).units["SAT-01"].heater_mode == "DE-ICE", "Direct heater operation in SYS")
	page._rack_box.pressed.emit()
	_comms_button(page._target_rows[1])
	check(page._rack_preview and state.satellites.data_session("SAT-01").rack.is_empty(), "SAT CTRL rack choice remains pending")
	_comms_button(page._apply)
	check(state.satellites.data_session("SAT-01").rack == "NET-02", "SAT CTRL processor apply")
	page._rack_box.pressed.emit()
	_comms_button(page._target_rows[2])
	_comms_button(page._apply)
	check(state.satellites.data_session("SAT-01").rack.is_empty(), "SAT CTRL explicit unassignment")
	page._nav_buttons["satellite_data"].pressed.emit()
	check(app.page == "satellite_data" and app._satellite_data.terminal_id == "SAT-01", "SAT CTRL to SAT DATA preserves terminal")
	var data_page = app._satellite_data
	data_page._path.pressed.emit()
	_comms_button(data_page._rack_rows[0])
	check(state.satellites.data_session("SAT-01").rack.is_empty(), "Rack preview does not mutate")
	_comms_button(data_page._apply)
	check(state.satellites.data_session("SAT-01").rack == "NET-01", "SAT DATA pointer applies processor")
	data_page._path.pressed.emit()
	_comms_button(data_page._rack_rows[2])
	_comms_button(data_page._apply)
	check(state.satellites.data_session("SAT-01").rack.is_empty(), "SAT DATA explicit clear")
	check(data_page._session_button.disabled and data_page._send_button.disabled, "Unconfigured terminal cannot connect or transfer")
	app._satellite_data._nav_buttons["SAT-02"].pressed.emit()
	check(app.page == "satellite_data" and app._satellite_data.terminal_id == "SAT-02", "Terminal switch stays on data instrument")
	app._satellite_data._nav_buttons["satellite"].pressed.emit()
	check(app.page == "satellite" and app._satellite.terminal_id == "SAT-02", "Data to control preserves terminal")
	page = app._satellite
	page._orb_box.pressed.emit()
	_comms_button(page._smart_rows[page._smart_ids.find("ORB-01")])
	check(not page._nav_buttons.has("communications") and not page._nav_buttons.has("satellite"),"SAT CTRL omits redundant COMMS and CTRL caps")
	app._dispatch(2)
	check(app.page == "communications" and app._communications.selected_id == "SAT-02" and state.satellites.readings(now).units["SAT-02"].target.is_empty(), "MFD COMMS jump preserves terminal and discards preview")
	check(state.scenario_seconds() == now, "Navigation and configuration do not advance time")
	app.queue_free()
	await process_frame

func _test_hf_instrument() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)

	app._dispatch(2)
	_comms_button(app._communications._rows["HF-01"])
	var page = app._hf_link
	await process_frame
	var state = app.station_session.state
	var hf = state.hf_link
	var now: int = state.scenario_seconds()
	check(page._meters.values == [null,null,null] and page._connect_button.disabled, "Initial tuned receiver has no fabricated measurement or processor")
	check(page._face.size == Vector2(960,450) and page._holder.get_global_rect().grow(0.5).encloses(page._face.get_global_rect()),"Shared radio instrument fits authored workspace")
	check(page._nav_buttons["HF-01"].disabled and page._nav_buttons["HF-01"].indicator_on and page._nav_buttons["VHF-01"].disabled and not page._nav_buttons["VHF-01"].indicator_on,"Legacy HF indicates current antenna and unavailable VHF without false selected lamp")
	check(not page._nav_buttons.has("catalogue") and not page._nav_buttons.has("satellite_data") and not page._nav_buttons.has("communications") and not page._nav_buttons.has("ctrl"),"Terrestrial header contains only antenna selectors")
	check(page._obs_summary.text.contains("OBS AGE -- / RX MARGIN --") and page._snapshot.network_rate == 0 and page._phase_index() == -1,"Unobserved receiver and unlinked capacity remain unknown")
	check(page.RECEIVER_FRAME.encloses(page.CONDITION_BANK) and not page.RECEIVER_SCREEN.intersects(page.CONDITION_BANK),"Condition lenses stay on receiver fascia")
	check(page._meters.thresholds == Vector2(3,6),"Receiver uses model-owned carrier and data thresholds")
	check(page.CONFIG_FRAME.encloses(page.CONFIG_SCREEN) and page.CONFIG_FRAME.encloses(page.ACQUISITION_SCREEN) and page.RECEIVER_SCREEN.grow(-4).encloses(Rect2(page._meters.position,page._meters.size)),"HF/VHF configuration and receiver screen geometry")
	check(not page.CONFIG_FRAME.intersects(page.RECEIVER_FRAME) and not page.RECEIVER_FRAME.intersects(page.EXCHANGE_FRAME),"Three radio fascia areas are disjoint")
	check(Rect2(page._normal.position,page._normal.size) == page.EXCHANGE_FRAME and Rect2(page._register.position,page._register.size) == page.EXCHANGE_FRAME,"Radio preview replaces only exchange/report area")
	check(page.RecessPaint == preload("res://ui/instrumentation/recessed_screen.gd"),"Radio shares accepted COMMS recess painter")
	check(page.REPORT_SCREEN.grow(-4).encloses(Rect2(page._normal.position+page._report_scroll.position,page._report_scroll.size)),"Report scrolling remains inside recessed screen")
	_comms_button(page._channel_button)
	_comms_button(page._choice_rows[1])
	check(hf.readings().channel == "A" and page._candidate == "B", "Channel browsing is nonmutating")
	_right_click()
	check(app.page == "hf_link" and page._choice_key.is_empty(), "HF right-click cancels preview")
	_comms_button(page._channel_button)
	_comms_button(page._choice_rows[1])
	_comms_button(page._apply)
	check(hf.readings().channel == "B", "Explicit retune from default channel A")
	_comms_button(page._channel_button)
	_comms_button(page._choice_rows[0])
	_comms_button(page._apply)
	var path = page._path
	var point: Vector2 = path._origin()+path.RACK_RECT.get_center()*path._scale_factor()
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.position = point
	press.pressed = true
	path._gui_input(press)
	var release := press.duplicate() as InputEventMouseButton
	release.pressed = false
	path._gui_input(release)
	check(page._choice_key == "rack" and page._register.visible, "Upper processor block opens same register")
	_comms_button(page._choice_rows[0])
	_comms_button(page._apply)
	check(hf.readings().channel == "A" and hf.assigned_rack() == "NET-01", "Pointer applies channel and processor")
	_comms_button(page._rack_button)
	_comms_button(page._choice_rows[2])
	page._apply.button_down.emit()
	_comms_button(page._choice_rows[1])
	page._apply.pressed.emit()
	check(hf.assigned_rack() == "NET-01", "Stale HF apply rejected")
	_comms_button(page._choice_rows[2])
	_comms_button(page._apply)
	check(hf.assigned_rack().is_empty() and state.scenario_seconds() == now, "HF explicit clear without time advance")
	_comms_button(page._rack_button)
	_comms_button(page._choice_rows[0])
	_comms_button(page._apply)
	_comms_button(page._connect_button)
	check(hf.active() and page._channel_button.disabled and page._rack_button.disabled and page._query_button.disabled and not path.rack_selectable, "Acquisition locks configuration and query")
	path._gui_input(press)
	path._gui_input(release)
	check(page._choice_key.is_empty(), "Upper processor block respects active lockout")
	app.station_session.advance(3.0)
	check(hf.is_linked() and page._meters.values[0] != null and page._meters.values[1] != null and page._meters.values[2] != null, "Receiver meters display observed scalars")
	check(page._snapshot.network_rate == hf.network_uplink().rate and page._snapshot.network_rate > 0 and page._acquisition.text.contains("CAPACITY %d B/s" % page._snapshot.network_rate),"Linked capacity equals model two-way network rate")
	check(page._obs_summary.text.contains("RX MARGIN") and page._condition_states() == [true,true,true,false,true],"Linked condition bank and observed margin")
	_comms_button(page._query_button)
	app.station_session.advance(1.0)
	check(page._traffic.text.contains("NATIVE TX") and not page._transfer_progress.visible, "Actual interval TX and unknown reply progress")
	check(page._phase_index() == 1,"WAIT REPLY phase lights without fabricated progress")
	app.station_session.advance(10.0)
	check(page._report.text.contains("NO ROUTE"), "Complete report received")
	check(page._phase_index() == 3 and page._report_source.text == "CURRENT TARGET","ACK phase and matching retained report source")
	_comms_button(page._connect_button)
	check(not hf.active() and page._report.text.contains("NO ROUTE"), "Disconnect retains report")
	await process_frame
	var readings: Array = page._meters.values.duplicate()
	var meter_rect: Rect2 = page._meters.get_global_rect()
	_comms_button(page._channel_button)
	_comms_button(page._choice_rows[1])
	await process_frame
	check(page._normal.modulate.a == 0.0 and page._register.visible and page._meters.get_global_rect().is_equal_approx(meter_rect), "Right-hand register preserves receiver geometry")
	check(page._meters.values == readings and page._signal.text.begins_with("CH A") and hf.readings().channel == "A", "Pending channel does not retune receiver")
	page.overview_requested.emit()
	check(app.page == "communications" and app._communications.selected_id == "HF-01" and hf.readings().channel == "A", "Direct overview navigation cancels pending channel")
	_comms_button(app._communications._rows["HF-01"])
	check(app._hf_link._choice_key.is_empty() and app._hf_link._report.text.contains("NO ROUTE"), "HF reentry retains record, not preview")
	app.queue_free()
	await process_frame

func _test_production_orbital_instruments() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(null, true)
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)

	app._dispatch(2)
	_comms_button(app._communications._rows["SAT-02"])
	await process_frame
	check(app.page == "satellite" and app._satellite._directory().size() == 20, "Live SAT CTRL opens the 20-entry directory")
	var page = app._satellite
	check(page._passes.text.split("\n").size() <= 3, "Live contact summary remains bounded")
	var candidates: Dictionary = page.bake_button_candidates()
	check(candidates.size() == 19, "SAT CTRL bake inventory covers nineteen tactile cap roles")
	var eligible: Dictionary = page.compact_bake_roles()
	check(eligible.size() == 11 and eligible.has("mode_current_std") and eligible.has("mode_switch_std") and not eligible.has("heat_off"), "SAT CTRL initial compact bank uses visible standard roles, excludes heater backing")
	page.set_compact_bake_profile(null)
	check(page.compact_bake_status().baked == 0, "SAT CTRL native remains the default before graphical verification")
	for role in candidates:
		var cap: Button = candidates[role]
		check(cap.get_script() == SatelliteAlignmentPage.Cap and cap.size.x >= 16 and cap.size.y >= 16, "SAT CTRL bake role retains actual native compact owner: " + role)
	check(candidates.contact_cancel.get_rect() == candidates.contact_catalogue.get_rect() and candidates.contact_catalogue.get_rect() == candidates.contact_leo_toggle.get_rect(), "SAT CTRL contact cap roles share mutually exclusive footprint")
	check(page._face_live.get_index() == 0 and page._console_live.get_index() == 0 and page._face_live.mouse_filter == Control.MOUSE_FILTER_IGNORE and page._console_live.mouse_filter == Control.MOUSE_FILTER_IGNORE, "SAT CTRL live layers precede controls and never receive pointer input")
	check(page._face_live.get_global_transform_with_canvas() == page._face.get_global_transform_with_canvas() and page._console_live.get_global_transform_with_canvas() == page._normal_readings.get_global_transform_with_canvas(), "SAT CTRL live layers preserve authored projection")
	var face_key: Array = page._face_live_key.duplicate(true)
	var console_key: Array = page._console_live_key.duplicate(true)
	page._update_controls()
	check(page._face_live_key == face_key and page._console_live_key == console_key, "SAT CTRL equivalent control refresh retains live paint signatures")
	var sample_rect := Rect2(584,199,176,20)
	var first_layout: Dictionary = page._number_layout(sample_rect,12.01,"deg",16)
	var next_layout: Dictionary = page._number_layout(sample_rect,12.04,"deg",16)
	check(is_same(first_layout,next_layout), "SAT CTRL formatted-equivalent values retain numerical layout")
	var changed_layout: Dictionary = page._number_layout(sample_rect,12.16,"deg",16)
	check(not is_same(first_layout,changed_layout) and first_layout.window == changed_layout.window, "SAT CTRL changed value replaces layout without changing aperture")
	var unknown_layout: Dictionary = page._number_layout(sample_rect,null,"deg",16)
	check(not is_same(changed_layout,unknown_layout) and unknown_layout.window == changed_layout.window, "SAT CTRL unavailable measurement retains aperture")
	check(page._number_layouts.size() <= 5, "SAT CTRL numerical layout inventory remains bounded by five apertures")
	check(page._smart_ids.size() == 5 and page._smart_ids[0] == "LEO-017" and page._smart_ids[1] == "LEO-010", "Smart register ranks nearest opening contacts")
	check(page._sky.show_terrain, "Live terrain horizon is visible")
	check(page._sky.predictions.size() == 22 and page._directory().size() == 20, "HEO display does not change ordinary selectable targets")
	check(page._sky.heo_trajectories.size() == 2 and not page._sky.heo_trajectories["HEO-001"].is_empty() and not page._sky.heo_trajectories["HEO-002"].is_empty(), "Both known HEOs display bounded pass traces")
	for contact in page._sky.predictions:
		check(page._sky._marker_caption(contact) == String(contact.id).right(3), "Orbital sky marker shows numeric designation only")
		if not contact.get("long_range", false):
			continue
		check(page._sky._show_contact(contact), "HEO remains visible outside smart register")
		var radius: float = page._sky._radius()
		var marker: Vector2 = page._sky._point(contact.azimuth_deg, contact.elevation_deg, page._sky.size * 0.5, radius)
		check(not page._sky._hit(marker).begins_with("HEO-"), "HEO markers cannot initiate ordinary dish selection")
	_comms_button(page._smart_rows[0])
	check(page._candidate == "LEO-017" and not page._selection_overlay.visible and page._normal_readings.modulate.a == 1.0, "Smart contact preview keeps tracking panel visible")
	var held_contact: Button = page._smart_rows[0]
	held_contact.button_down.emit()
	_comms_button(page._smart_rows[1])
	held_contact.pressed.emit()
	check(page._unit.target.is_empty() and page._candidate == "LEO-010", "Held contact confirmation cannot commit a replacement candidate")
	_comms_button(page._smart_cancel)
	check(not page._target_preview and page._unit.target.is_empty(), "Contact CANCEL discards preview")
	_comms_button(page._smart_rows[0])
	check(not page.command_slots().values().any(func(command: Dictionary) -> bool: return command.caption == "APPLY"), "Target preview has no APPLY action")
	_comms_button(page._smart_rows[0])
	check(page._unit.target == "LEO-017" and not page._sky.trajectory.is_empty(), "Repeated contact selection uses normal command boundary")
	page._nav_buttons["satellite_data"].pressed.emit()
	await process_frame
	check(app.page == "satellite_data" and app._satellite_data.terminal_id == "SAT-02", "SAT DATA preserves terminal")
	check(app._satellite_data._holder.get_global_rect().grow(0.5).encloses(app._satellite_data._face.get_global_rect()),"SAT DATA authored face fits workspace")
	check(not app._satellite_data._nav_buttons.has("communications") and not app._satellite_data._nav_buttons.has("satellite_data"),"SAT DATA omits redundant header caps")
	for i in range(4):
		var id: String = ["SAT-01","SAT-02","HF-01","VHF-01"][i]
		check(app._satellite_data._nav_buttons[id].get_rect() == Rect2(632+float(i)*80,9,76,28),"SAT DATA shares fixed antenna selector slots")
	app._satellite_data._nav_buttons["catalogue"].pressed.emit()
	await process_frame
	check(app.page == "catalogue" and app._catalogue._ids.size() == 22 and app._catalogue.selected_id == "LEO-017", "SAT DATA catalogue shortcut preserves configured target")
	app._catalogue.select_id("LEO-020")
	app._catalogue.assign("SAT-02")
	check(app.station_session.state.satellites.readings(app.station_session.state.scenario_seconds()).units["SAT-02"].target == "LEO-020", "Full catalogue assigns a distant target")
	check(app._catalogue.terminal_id == "SAT-02" and app._catalogue._nav_buttons["SAT-02"].disabled, "Catalogue inherits incoming terminal")
	app._catalogue._nav_buttons["satellite_data"].button_down.emit()
	_comms_button(app._catalogue._nav_buttons["SAT-01"])
	app._catalogue._nav_buttons["satellite_data"].pressed.emit()
	check(app.page == "catalogue" and app._catalogue.terminal_id == "SAT-01" and app._catalogue.selected_id == "LEO-020", "Terminal switch preserves orbital selection and invalidates held navigation")
	_comms_button(app._catalogue._nav_buttons["satellite_data"])
	await process_frame
	check(app.page == "satellite_data" and app._satellite_data.terminal_id == "SAT-01", "Catalogue opens selected SAT-01 DATA")
	app._satellite_data._nav_buttons["catalogue"].pressed.emit()
	await process_frame
	_comms_button(app._catalogue._nav_buttons["satellite"])
	await process_frame
	check(app.page == "satellite" and app._satellite.terminal_id == "SAT-01", "Catalogue opens selected SAT-01 CTRL")
	app._satellite._nav_buttons["catalogue"].pressed.emit()
	await process_frame
	_comms_button(app._catalogue._nav_buttons["SAT-02"])
	_comms_button(app._catalogue._nav_buttons["satellite_data"])
	await process_frame
	check(app.page == "satellite_data" and app._satellite_data.terminal_id == "SAT-02", "Catalogue opens selected SAT-02 DATA")
	app._satellite_data._nav_buttons["catalogue"].pressed.emit()
	await process_frame
	_comms_button(app._catalogue._nav_buttons["satellite"])
	await process_frame
	page = app._satellite
	check(page._smart_ids[0] == "LEO-020" and not page._sky.trajectory.is_empty(), "Configured target pinned with predicted trace")
	page._nav_buttons["catalogue"].pressed.emit()
	await process_frame
	check(app._catalogue.selected_id == "LEO-020", "SAT CTRL catalogue shortcut preserves configured target")
	var catalogue = app._catalogue
	check(catalogue._rows.size() == 12 and catalogue._page_count() == 2, "Catalogue fills twelve rows across two pages")
	check(catalogue._holder.get_global_rect().grow(0.5).encloses(catalogue._face.get_global_rect()),"Catalogue authored face fits workspace")
	check(catalogue._record_scroll.get_rect() == Rect2(428,76,514,180) and catalogue._forecast.get_rect() == Rect2(428,314,514,44),"Catalogue retains original timeline size and scrollable object record")
	check(catalogue._contact.position.y - 285.0 == 367.0 - catalogue._forecast.get_rect().end.y,"Catalogue prediction content is vertically centered in its recess")
	check(catalogue._contact.get_rect().end.y < catalogue._forecast.position.y and catalogue._forecast.get_rect().end.y < catalogue._assignments["SAT-01"].position.y,"Catalogue prediction and assignment controls have separate clearances")
	check(not catalogue._nav_buttons.has("communications") and not catalogue._nav_buttons.has("catalogue"),"Catalogue omits redundant header caps")
	for i in range(4):
		var id: String = ["SAT-01","SAT-02","HF-01","VHF-01"][i]
		check(catalogue._nav_buttons[id].get_rect() == Rect2(632+float(i)*80,9,76,28),"Catalogue shares fixed antenna selector slots")
	catalogue.select_id("HEO-001")
	check(catalogue._detail.text.contains("HEO") and catalogue._detail.text.contains("LEO-014") and catalogue.assignment_binding("SAT-01").is_empty() and catalogue._assignments["SAT-01"].text.contains("LONG RANGE"), "Known HEO record and crosslinks visible without ordinary dish assignment")
	check(catalogue._prev.disabled and not catalogue._next.disabled and catalogue._rows[11].text.contains("LEO-010"), "First catalogue page exposes twelve entries")
	_comms_button(catalogue._next)
	check(catalogue.selected_id == "LEO-011" and catalogue._rows[9].text.contains("LEO-020") and catalogue._rows[10].disabled and catalogue._next.disabled, "Next page exposes remaining ten entries without wrapping")
	_comms_button(catalogue._prev)
	check(catalogue.selected_id == "HEO-001" and catalogue._prev.disabled, "Previous page restores first entry")
	catalogue.select_id("LEO-010")
	check(catalogue._detail.text.contains("WX-01") and not catalogue._forecast.windows.is_empty(), "Known record and forecast accessible")
	catalogue.assign("SAT-01")
	check(app.station_session.state.satellites.readings(app.station_session.state.scenario_seconds()).units["SAT-01"].target == "LEO-010", "Catalogue assignment uses normal command")
	app.station_session.satellite_command("track", "SAT-01")
	catalogue.select_id("LEO-017")
	check(catalogue.assignment_binding("SAT-01").is_empty(), "Catalogue respects tracking lockout")
	_right_click()
	check(app.page == "communications", "Catalogue BACK returns to COMMS")
	_comms_button(app._communications._controls["catalogue/open"])
	check(app.page == "catalogue", "COMMS catalogue pointer access")
	app.queue_free()
	await process_frame

# Pointer workflow uses the same validated pair commands as contextual controls.
func _test_long_range_instruments() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(null, true)
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)

	app._dispatch(2)
	_comms_button(app._communications._rows["SAT-02"])
	await process_frame
	var page = app._satellite
	var state = app.station_session.state
	var model = state.satellites
	check(page._mode_status.text == "MODE: STANDARD" and not page._mode_button.disabled, "Standard mode selector available")
	app.station_session.satellite_command("target", "SAT-01", "LEO-010")
	app.station_session.satellite_command("track", "SAT-01")
	check(page._mode_button.disabled and page._mode_button.text == "HOLD SAT-01", "Mode control reports other dish inhibitor")
	app.station_session.satellite_command("hold", "SAT-01")
	_comms_button(page._mode_button)
	check(page._long_range and page._sky.long_range and page._directory().size() == 2, "Coupled mode restricts selectable targets to HEO")
	check(page._mode_status.text.contains("LONG RANGE") and page._role_button.visible and page._partner.text.contains("SAT-01"), "Pair mode and other dish status visible")
	check(page._smart_ids.size() == 2 and not page._smart_rows[2].visible, "HEO register reuses compact contact selection")
	check(page._leo_toggle.visible and page._sky.show_leo and page._sky.leo_ids.size() == 5, "Secondary LEO predictions visible by default in LONG RANGE")
	var leo: Dictionary = {}
	for contact in page._sky.predictions:
		if contact.id in page._sky.leo_ids:
			leo = contact
			break
	check(not leo.is_empty() and page._sky._show_contact(leo), "Ranked LEO appears on coupled sky plot")
	if not leo.is_empty():
		var marker: Vector2 = page._sky._point(leo.azimuth_deg, leo.elevation_deg, page._sky.size * 0.5, page._sky._radius())
		check(not page._sky._hit(marker).begins_with("LEO-"), "LEO overlay does not allow LEO selection")
	_comms_button(page._leo_toggle)
	check(not leo.is_empty() and not page._sky._show_contact(leo) and page._directory().size() == 2, "Hide LEO overlay without altering HEO directory")
	page._nav_buttons["SAT-01"].pressed.emit()
	await process_frame
	page = app._satellite
	check(not page._sky.show_leo, "LEO display preference retained across terminal inspection")
	page._nav_buttons["SAT-02"].pressed.emit()
	await process_frame
	page = app._satellite
	_comms_button(page._leo_toggle)
	check(page._sky.show_leo, "Restore secondary LEO display")
	_comms_button(page._smart_rows[page._smart_ids.find("HEO-001")])
	check(page._candidate == "HEO-001" and page._unit.target.is_empty(), "HEO preview does not configure either dish")
	_comms_button(page._smart_rows[page._smart_ids.find("HEO-001")])
	check(page._unit.target == "HEO-001" and model.readings(state.scenario_seconds()).units["SAT-01"].target == "HEO-001", "One shared target applied")
	check(not page._sky.trajectory.is_empty(), "Selected HEO pass traced")
	_comms_button(page._role_button)
	check(page._unit.role == "TX" and page._receiver.text == "TX ROLE / NO RX", "Role swap updates selected dish inspection and suppresses RX measurement on TX terminal")
	_comms_button(page._role_button)
	check(page._unit.role == "RX", "Role restored")
	page._rack_box.pressed.emit()
	_comms_button(page._target_rows[0])
	_comms_button(page._apply)
	check(page._unit.data.rack == "NET-01" and model.long_range_session().rack == "NET-01" and model.data_session("SAT-02").rack.is_empty(), "CTRL assigns shared rather than ordinary processor")
	page._nav_buttons["catalogue"].pressed.emit()
	await process_frame
	var catalogue = app._catalogue
	catalogue.select_id("LEO-020")
	check(catalogue.assignment_binding("SAT-02").is_empty(), "Cannot assign ordinary target to coupled dishes")
	catalogue.select_id("HEO-002")
	check(not catalogue.assignment_binding("SAT-02").is_empty() and not catalogue._assignments["SAT-01"].visible, "Catalogue offers one pair assignment")
	_comms_button(catalogue._assignments["SAT-02"])
	check(model.long_range_readings().target == "HEO-002", "Catalogue applies shared target")
	_comms_button(catalogue._nav_buttons["satellite"])
	await process_frame
	page = app._satellite
	_comms_button(page._smart_rows[page._smart_ids.find("HEO-001")])
	_comms_button(page._smart_rows[page._smart_ids.find("HEO-001")])
	_comms_button(page._track_button)
	check(page._mode_button.disabled and page._unit.track_requested, "Shared tracking inhibits mode switch")
	page._nav_buttons["satellite_data"].pressed.emit()
	await process_frame
	var data_page = app._satellite_data
	check(data_page._long_range and data_page._headline.text.contains("SAT-LR") and data_page._status.text.contains("TX SAT-01") and data_page._status.text.contains("RX SAT-02"), "Shared DATA lists both participating dishes")
	check(data_page._session_button.disabled, "No connect until pair is ready")
	state.environment.set_conditions(5.0, 0.0)
	app.station_session.satellite_command("heater", "SAT-01", "DE-ICE")
	app.station_session.advance(180.0)
	check(not data_page._session_button.disabled, "Actual paired acquisition enables CONNECT")
	_comms_button(data_page._session_button)
	check(data_page._status.text.contains("/5 s") and data_page._status.text.contains("/12 s"), "Long-range registration timings displayed")
	app.station_session.advance(5.0)
	check(data_page._unit.data.state == "LINKED" and data_page._rate.text.contains("B/s"), "Shared link reports directional byte rates")
	data_page._nav_buttons["SAT-01"].pressed.emit()
	await process_frame
	data_page = app._satellite_data
	check(data_page.terminal_id == "SAT-01" and data_page._unit.data.state == "LINKED" and data_page._path.text.contains("NET-01"), "Other DATA terminal inspects the same session")
	_comms_button(data_page._send_button)
	app.station_session.advance(1.0)
	check(data_page._traffic.text.contains("NATIVE TX ") and data_page._unit.data.bytes > 0, "DATA reads SAT-LR traffic")
	_comms_button(data_page._session_button)
	data_page._nav_buttons["satellite"].pressed.emit()
	await process_frame
	page = app._satellite
	_comms_button(page._track_button)
	_comms_button(page._mode_button)
	check(not page._long_range and page._directory().size() == 20 and page._unit.target == "LEO-010", "Return to independent mode restores dormant target")
	check(not model.data_session("SAT-01").active() and not model.data_session("SAT-02").active(), "No ordinary session auto-start")
	app.queue_free()
	await process_frame

func _test_long_range_overview() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(null, true)
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)

	var session = app.station_session
	var state = session.state
	var model = state.satellites
	session.satellite_data_command("rack", "SAT-01", "NET-02")
	session.satellite_command("mode", "SAT-01", "LONG RANGE")
	session.satellite_command("target", "SAT-01", "HEO-001")
	app._dispatch(2)
	await process_frame
	var comms = app._communications
	check(comms._coupled() and comms._rows["SAT-01"].text.contains("TX") and comms._rows["SAT-02"].text.contains("RX"), "COMMS identifies coupled roles")
	check(comms._traffic_ids() == ["HF-01", "SAT-LR"] and comms._traffic_ids().get_typed_builtin() == TYPE_STRING, "Coupled traffic identity list is a typed string array")
	check(comms._uplink_data("SAT-01").rack.is_empty() and comms._uplink_data("SAT-02").rack.is_empty(), "Dormant LEO routing suppressed")
	check(comms._controls["SAT-01/assign"].visible and not comms._controls["SAT-02/assign"].visible and comms._controls["SAT-02/connect"].text == "SAT DATA", "One paired command bank")
	for key in ["SAT-02/track", "SAT-02/connect"]:
		var paired_button: Button = comms._controls[key]
		var final_binding: Dictionary = paired_button.get_meta("command")
		paired_button.button_down.emit()
		app._refresh_overview()
		check(paired_button.has_meta("held_command") and is_same(paired_button.get_meta("command"), final_binding), "Unrelated refresh preserves paired navigation binding " + key)
		if paired_button.has_meta("held_command"):
			paired_button.remove_meta("held_command")
	_comms_button(comms._controls["SAT-02/port"])
	check(comms._assignment == "SAT-02" and comms._detail_title.text.contains("SAT-LR"), "Either physical port previews shared processor")
	_comms_button(comms._controls["NET-01/port"])
	check(model.long_range_session().rack == "NET-01" and model.data_session("SAT-01").rack == "NET-02", "Shared route commits without changing dormant assignment")
	_comms_button(comms._controls["SAT-01/assign"])
	session.satellite_command("tx", "SAT-01", "SAT-02")
	check(comms._assignment.is_empty() and comms._rows["SAT-01"].text.contains("RX") and comms._rows["SAT-02"].text.contains("TX"), "Role swap cancels held shared assignment")
	check(comms._uplink_data("SAT-01").rack == "NET-01" and comms._uplink_data("SAT-02").rack == "NET-01", "Both paths converge on one configured rack")
	state.environment.set_conditions(5.0, 0.0)
	session.satellite_command("heater", "SAT-01", "DE-ICE")
	_comms_button(comms._controls["SAT-01/track"])
	session.advance(180.0)
	check(not comms._controls["SAT-01/connect"].disabled, "Pair readiness enables COMMS connect")
	_comms_button(comms._controls["SAT-01/connect"])
	session.advance(5.0)
	check(model.long_range_session().state == "LINKED" and comms._rack_owner("NET-01") == "SAT-LR", "One shared reservation")
	# NETWORK uses the same validated logical link rather than two physical dishes.

	app._dispatch(8)
	await process_frame
	check(app.page == "network" and app._network._ids("uplink") == ["SAT-LR"], "NETWORK lists the configured shared uplink once")
	app._network.select_item("uplink", "SAT-LR")
	check(app._network._detail.text.contains("PAIRED SAT-01/02") and app._network._title.text=="SAT-LR" and app._network._route_summary.visible and app._network._route_summary.text=="PEER / HEO-001", "Shared link inspection separates logical uplink identity, actual peer and paired equipment")
	check(app._network.command_slots()[3].action == "start", "Start explicit shared uplink selection")
	var before_preview: Dictionary = state.network.export_state()
	app._network.select_item("uplink", "SAT-LR")
	check(not app._network.has_preview(), "Map uplink only inspects")
	_comms_button(app._network._command_buttons[3])
	check(app._network.has_preview() and app._network.command_slots()[4].action == "submit", "BUILD starts explicit direct bridge preview")
	check(state.network.export_state() == before_preview, "Map construction does not mutate network")
	_right_click()
	check(app.page == "network" and not app._network.has_preview(), "Right-click cancels preview in place")
	check(state.network.export_state() == before_preview, "Cancel leaves network unchanged")
	app._network.select_item("uplink", "SAT-LR")
	_comms_button(app._network._command_buttons[3])
	check(app._network._command_buttons[4].visible, "Direct CONNECT button available")
	check(app._network.command_slots()[4].action == "submit", "Explicit direct bridge activation offered")
	_comms_button(app._network._command_buttons[4])
	check(state.network.has_connection_intent("SAT-LR"), "Direct shared bridge activated through NETWORK")
	var bridge_keys: Array[String] = app._network._ids("bridge")
	app._network._map.selected.emit("node", "HEO-001")
	check(bridge_keys.size() == 1 and app._network._link_rows.has("B/" + bridge_keys[0]), "Retained local bridge has contextual node inspection row")
	if not bridge_keys.is_empty() and app._network._link_rows.has("B/" + bridge_keys[0]):
		_comms_button(app._network._link_rows["B/" + bridge_keys[0]])
		check(app._network.selection_kind == "bridge" and app._network.command_slots().get(4, {}).get("action") == "bridge_remove", "Bridge row exposes local-only management")
		var retained: Dictionary = app._network._snapshot.bridges[bridge_keys[0]]
		check(app._network._map.bridge_uses_current_uplink(retained, "SAT-LR"), "Bridge highlight matches exact current binding")
		var other_binding: Dictionary = retained.duplicate(true)
		other_binding.binding.rack = "NET-02"
		check(not app._network._map.bridge_uses_current_uplink(other_binding, "SAT-LR"), "Different retained binding does not highlight current uplink")
	app._network.select_item("node", "HEO-001")
	for command in app._network.command_slots().values():
		check(command.caption != "PREFER", "No obsolete uplink preference command")
	_right_click()
	await process_frame

	comms = app._communications
	comms.select_device("NET-01")
	check(comms._rack_detail.text.contains("CONFIG: SAT-LR") and not comms._rack_detail.text.contains("SAT-01"), "Processor lists shared configuration once")
	_comms_button(comms._controls["SAT-01/upload"])
	session.advance(1.0)
	var tx: Dictionary = comms._terminal_pulse("SAT-02")
	var rx: Dictionary = comms._terminal_pulse("SAT-01")
	check(comms._traffic_pulses.has("SAT-LR") and not comms._traffic_pulses.has("SAT-02") and tx.get("tx", 0) > 0 and tx.get("rx", 0) == 0 and rx.get("tx", 0) == 0, "One actual TX sample projected only onto assigned transmitting dish")
	# Presentation-only RX observation fixture: validate projection without
	# requiring an unrelated receive service in an interface test.
	var next_interval: int = state.communications_traffic().interval_end + 1
	var no_alerts: Array[Dictionary] = []
	comms.refresh_live({"interval_end": next_interval, "uplinks": {"SAT-LR": {"rack": "NET-01", "native_tx": 0, "native_rx": 19}}}, no_alerts)
	check(comms._terminal_pulse("SAT-01").get("rx", 0) == 19 and comms._terminal_pulse("SAT-02").get("rx", 0) == 0, "RX sample follows the swapped receiving role")
	_comms_button(comms._controls["SAT-01/connect"])
	check(comms._traffic_pulses.is_empty() and comms._rack_owner("NET-01").is_empty(), "DROP immediately removes traffic effects and releases rack")
	_comms_button(comms._controls["SAT-01/track"])
	session.satellite_command("mode", "SAT-01", "STANDARD")
	check(not comms._coupled() and comms._controls["SAT-02/assign"].visible and comms._uplink_data("SAT-01").rack == "NET-02", "STANDARD restores separate routing and controls")
	check(comms._traffic_ids() == ["SAT-01", "SAT-02", "HF-01"] and comms._traffic_ids().get_typed_builtin() == TYPE_STRING, "Standard traffic identity list is a typed string array")
	app.queue_free()
	await process_frame

func _test_profiler_interface() -> void:
	var path := "user://profiler_interface_%d.cfg" % OS.get_process_id()
	var app = Scene.instantiate()
	app.preferences = Preferences.new(path)
	app.station_session = Session.new(TimingFixture.new())
	app.station_session.set_physics_process(false)
	root.add_child(app)
	await process_frame
	app._dispatch(7)
	var baseline: Dictionary = app.station_session.state.export_state()
	check(_press_config_button(app, "DEBUG") and _press_config_button(app, "PERFORMANCE") and _press_config_button(app, "PROFILER") and app._profiler_open, "Profiler opens from DEBUG")
	if not app._profiler_open:
		app.queue_free()
		await process_frame
		return
	# Manual capture stays interactive; legacy controlled benchmark coverage
	# uses the retained controller contract rather than retired launch buttons.
	for caption in ["RUN", "CANCEL RUN", "NOMINAL", "60 S", "TIMINGS: ON"]:
		check(not _press_config_button(app, caption), "Retired controlled benchmark button absent: " + caption)
	for case_id in ProfileWorkloads.CASES:
		app._profiler_action("case", case_id)
		check(app._profile_case == case_id and app._profiler_page._case == case_id, "Select internal profiler workload: " + case_id)
	app._profiler_action("case", "unknown")
	check(app._profile_case == ProfileWorkloads.CASES[-1], "Reject unknown profiler workload")
	app._profiler_action("case", "nominal")
	check(app._profile_case == "nominal", "Return to nominal benchmark")
	check(app.station_session.state.export_state() == baseline, "Workload selection does not change live station")
	app._profiler_action("instrumented", false)
	check(not app._profile_instrumented, "Disable internal profiler timing")
	app._profiler_action("instrumented", true)
	check(app._profile_instrumented, "Re-enable internal profiler timing")
	app._profiler_action("seconds", 60)
	app._profiler_action("run", null)
	check(app._profile_benchmark.running, "Internal controlled benchmark begins")
	app._dispatch(0)
	check(app.page == "settings" and app.station_session.is_config_paused(), "Controlled benchmark guards navigation")
	check(_press_config_button(app, "BACK / DEBUG") and not app._profile_benchmark.running, "Retained back cancels internal controlled benchmark")
	check(app.station_session.state.export_state() == baseline, "Controlled benchmark does not change live station")
	check(_press_config_button(app, "ARM / RESUME MAIN") and app.page == "home" and not app.station_session.is_config_paused(), "Live capture resumes MAIN")
	app.station_session.advance(2.0)
	app._dispatch(7)
	check(app.station_session.is_config_paused() and app.station_session.state.profiler == null, "Returning to CONFIG detaches live capture")
	check(app._profile_result.get("completed_seconds", 0) == 2, "Live capture reports elapsed simulation seconds")
	check(_press_config_button(app, "DEBUG") and _press_config_button(app, "PERFORMANCE") and _press_config_button(app, "PROFILER"), "Reopen retained capture register")
	check(not app._profile_result.is_empty() and _press_config_button(app, "BACK / DEBUG") and app._debug_view_open, "Profiler back retains DEBUG hierarchy")
	app._dispatch(9)
	check(app._debug_view_open and app._debug_workspace.category == "", "Performance back returns to DEBUG hub")
	app._dispatch(9)
	check(not app._debug_view_open and app.page == "settings", "DEBUG hub back remains CONFIG")
	app.queue_free()
	await process_frame
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

# Cold unsectioned source authoring checks exact painter order and retained
# dependency validity, without constructing a second renderer.
func _cold_electrical_source(reference: Control) -> Dictionary:
	reference._next_geometry = []
	reference._next_text = []
	reference._next_gauge_spans = []
	reference._next_background_indices = []
	reference._draw_static(false)
	return {"geometry": reference._next_geometry, "text": reference._next_text, "spans": reference._next_gauge_spans, "backgrounds": reference._next_background_indices, "header": reference._current_header_key()}

func _check_section_parity(candidate: Control, reference: Control, label: String) -> void:
	candidate._rebuild_static_cache()
	_check_electrical_regions(candidate, reference, label)

func _test_section_collection(readings: Dictionary, palette: String, extent: Vector2) -> void:
	var candidate := ElectricalOverview.new(palette)
	var reference := ElectricalOverview.new(palette)
	var capture := Profiler.new()
	candidate.presentation_profiler = func(): return capture
	for view in [candidate, reference]:
		view.size = extent
		root.add_child(view)
	_check_section_parity(candidate, reference, "initial no telemetry")
	for view in [candidate, reference]:
		view.refresh(readings)
	_check_section_parity(candidate, reference, "initial snapshot")
	check(candidate._section_collected.size() == 11 and candidate._section_reused.is_empty(), "First section assembly collects every authored section")
	# Flush ready/resize notifications before measuring reuse.
	await process_frame
	await process_frame
	_check_section_parity(candidate, reference, "settled layout")
	for view in [candidate, reference]:
		view.select_equipment("GT-01")
		view.show_result({"message": "REJECTED: A long command outcome used to verify retained footer lettering and wrap", "accepted": false})
	_check_section_parity(candidate, reference, "selection and footer")
	check(candidate._section_collected == ["register", "context", "footer"] and candidate._section_reused.size() == 8, "Selection and outcome reuse network and links")
	var prior_source: Array = candidate._geometry_commands
	var prior_spans: Array = candidate._gauge_spans
	var prior_backgrounds: Array = candidate._background_indices
	var changed := readings.duplicate(true)
	changed.fuel_l = changed.fuel_capacity_l * 0.05
	for view in [candidate, reference]:
		view.refresh(changed)
	_check_section_parity(candidate, reference, "fuel count changes rebase later gauge spans and backgrounds")
	check(candidate._section_collected == ["fuel"] and candidate._section_reused.size() == 10, "Fuel update reuses later authored sections")
	var fuel_class := GaugeBatch.classify_source_change(prior_source, prior_spans, prior_backgrounds, candidate._geometry_commands, candidate._gauge_spans, candidate._background_indices)
	check(fuel_class.kind == "fill_only" and fuel_class.gauges == ["DG-01 FUEL"], "Source classifier recognizes fill count and color changes independent of projection")
	check(GaugeBatch.classify_source_change(prior_source, [], prior_backgrounds, candidate._geometry_commands, candidate._gauge_spans, candidate._background_indices).kind == "invalid_metadata", "Source classifier rejects missing provenance")
	prior_source = candidate._geometry_commands
	prior_spans = candidate._gauge_spans
	prior_backgrounds = candidate._background_indices
	changed = changed.duplicate(true)
	changed.banks[0].soc = 0.0
	changed.banks[0].storage_power_kw = 0.0
	changed.tie.closed = not changed.tie.closed
	changed.tie.power_kw = 0.0
	changed.feeders[0].priority += 100
	for view in [candidate, reference]:
		view.refresh(changed)
		view.select_equipment("BAT-A")
		view.show_result({"message": "ACCEPTED", "accepted": true})
	_check_section_parity(candidate, reference, "combined topology, empty battery, priority, selection and footer")
	var mixed_class := GaugeBatch.classify_source_change(prior_source, prior_spans, prior_backgrounds, candidate._geometry_commands, candidate._gauge_spans, candidate._background_indices)
	check(mixed_class.kind == "mixed" and "BAT-A" in mixed_class.gauges, "Source classifier recognizes gauge and nongauge geometry changes")
	changed = changed.duplicate(true)
	changed.tie.position_mismatch = true
	changed.tie.service_condition = "WELD REPORTED"
	changed.solar_target = "BAT-B"
	changed.banks[1].solar_charge_kw = 0.25
	for view in [candidate, reference]:
		view.refresh(changed)
		view.select_equipment("PV-CTRL")
	_check_section_parity(candidate, reference, "fault, solar target and context")
	for view in [candidate, reference]:
		view.hide()
		view.size = Vector2(800, 375)
		view.show()
	_check_section_parity(candidate, reference, "resize and visibility")
	check(candidate._draw_regions.size() == 4, "Retained authored sections feed bounded native regions")
	await _test_electrical_regions(readings, palette, extent)
	for view in [candidate, reference]:
		root.remove_child(view)
		view.queue_free()

# Compare unmodified ordered authoring against whole PREP; independently
# cold-prepare each region at both supported and fallback projections.
func _check_electrical_regions(view: Control, reference: Control, label: String) -> void:
	var expected := _cold_electrical_source(reference)
	var source: Array = []
	var spans: Array = []
	var backgrounds: Array = []
	for region in view._draw_regions:
		var offset := source.size()
		source.append_array(region.source)
		for original in region.spans:
			var span: Dictionary = original.duplicate()
			span.start += offset
			span.end += offset
			spans.append(span)
		for index: int in region.backgrounds:
			backgrounds.append(index + offset)
		var gauge := GaugeBatch.prepare(region.source, region.spans, region.scale, region.backgrounds)
		var cold := PreparedStroke.prepare(gauge.commands, true, "shapes", gauge.authorized_backgrounds)
		check(region.plan.commands == cold.commands and region.plan.stats == cold.stats, "Electrical region cold-plan parity: " + label)
	check(source == expected.geometry and spans == expected.spans and backgrounds == expected.backgrounds and view._text_commands == expected.text and view._header_key == expected.header, "Electrical regional exact ordered source/provenance and text parity: " + label)
	# Headless ZERO is not the supported graphical eligibility case.
	# Gauge reordering/remapped mask authorizations must remain identical.
	for projection in [Vector2.ZERO, Vector2(2, 2)]:
		var whole := GaugeBatch.prepare(expected.geometry, expected.spans, projection, expected.backgrounds if expected.spans.size() == 3 else [])
		var local_commands: Array = []
		var authorized: Dictionary = {}
		for region in view._draw_regions:
			var gauge := GaugeBatch.prepare(region.source, region.spans, projection, region.backgrounds)
			var offset := local_commands.size()
			for index in gauge.authorized_backgrounds:
				authorized[int(index) + offset] = true
			local_commands.append_array(gauge.commands)
		check(local_commands == whole.commands and authorized == whole.authorized_backgrounds, "Electrical regional gauge command/mask parity at " + str(projection) + ": " + label)

func _test_electrical_regions(readings: Dictionary, palette: String, extent: Vector2) -> void:
	var view := ElectricalOverview.new(palette)
	var reference := ElectricalOverview.new(palette)
	for candidate in [view, reference]:
		candidate.size = extent
		root.add_child(candidate)
	await process_frame
	await process_frame
	check(view._regions_coherent(), "Electrical regional no-telemetry display coherent")
	_check_electrical_regions(view, reference, "no telemetry")
	for candidate in [view, reference]:
		candidate.refresh(readings)
	await process_frame
	await process_frame
	check(view._draw_regions.size() == 4 and view._regions_coherent(), "Electrical regional entry coherent")
	_check_electrical_regions(view, reference, "initial")
	check(view._section_collected.is_empty() and view._section_reused.is_empty(), "Ordinary section collection skips diagnostic bookkeeping")
	# Start a capture after an unprofiled rebuild; diagnostics must describe
	# the existing plans even when no region needs new preparation.
	var capture := Profiler.new()
	view.presentation_profiler = func(): return capture
	view._rebuild_static_cache()
	var layout: Dictionary = capture.report().frames.graphics["electrical.shapes"].layout
	var entries := 0
	for region in view._draw_regions:
		entries += region.plan.commands.size()
	check(layout.geometry_replay_entries == entries and layout.prepared_shapes.emitted_entries == entries, "Capture lazily aggregates all existing Electrical plans")
	view.presentation_profiler = Callable()
	# Malformed maps, overlapping ranges and boundary-crossing spans cannot
	# authorize specialized gauge reordering or background conversion.
	check(ElectricalOverview.valid_region_provenance(10, [5], [{"start": 1, "end": 5}, {"start": 5, "end": 9}], [0, 9]), "Adjacent contained spans valid")
	check(not ElectricalOverview.valid_region_provenance(10, [5], [{"start": 1, "end": 6}], [0]), "Cross-region span rejected")
	check(not ElectricalOverview.valid_region_provenance(10, [5], [{"start": 1, "end": 4}, {"start": 3, "end": 5}], []), "Overlapping span map rejected")
	check(not ElectricalOverview.valid_region_provenance(10, [5], [{"start": 1, "end": 4}], [2]), "Background inside span rejected")
	check(not ElectricalOverview.valid_region_provenance(10, [5], [{"start": 1}], []), "Malformed span rejected")
	check(not ElectricalOverview.valid_region_provenance(10, [5], [], [10]), "Out-of-range background rejected")
	var original_spans: Array = view._next_gauge_spans
	view._next_gauge_spans = original_spans.duplicate(true)
	view._next_gauge_spans[0].end = int(view._section_offsets["auxiliary"]) + 1
	view._prepare_regions(null)
	var fallback_source: Array = []
	for region in view._draw_regions:
		fallback_source.append_array(region.source)
		var fallback := PreparedStroke.prepare(region.source, true, "shapes")
		check(region.spans.is_empty() and region.backgrounds.is_empty() and region.plan.commands == fallback.commands, "Invalid regional map preserves source without specialized gauge/background authorization")
	check(fallback_source == view._geometry_commands, "Invalid map retains complete ordered source")
	view._next_gauge_spans = original_spans
	view._prepare_regions(null)
	await process_frame
	await process_frame
	_check_electrical_regions(view, reference, "provenance recovery")
	var before: Array = []
	for region in view._draw_regions:
		before.append(region.draws)
	view._region_layout_request("transform")
	await process_frame
	await process_frame
	for id in range(view._draw_regions.size()):
		check(view._draw_regions[id].draws == before[id], "Electrical equivalent layout retains region draw list")
	var changed := readings.duplicate(true)
	changed.fuel_l = changed.fuel_capacity_l * 0.05
	for candidate in [view, reference]:
		candidate.refresh(changed)
	await process_frame
	await process_frame
	_check_electrical_regions(view, reference, "fuel")
	for id in range(view._draw_regions.size()):
		check(view._draw_regions[id].draws == int(before[id]) + (1 if id == 0 else 0), "Electrical fuel redraw confined to supply")
	before.clear()
	for region in view._draw_regions:
		before.append(region.draws)
	for candidate in [view, reference]:
		candidate.show_result({"message": "ACCEPTED", "accepted": true})
	await process_frame
	await process_frame
	_check_electrical_regions(view, reference, "footer")
	for id in range(view._draw_regions.size()):
		check(view._draw_regions[id].draws == before[id], "Electrical footer lettering does not redraw regions")
	changed = changed.duplicate(true)
	changed.tie.position_mismatch = true
	changed.tie.closed = not changed.tie.closed
	changed.banks[0].soc = 0.0
	for candidate in [view, reference]:
		candidate.refresh(changed)
		candidate.select_equipment("BAT-A")
	await process_frame
	await process_frame
	_check_electrical_regions(view, reference, "fault, bank and selection")
	for candidate in [view, reference]:
		candidate.size = Vector2(800, 375)
	await process_frame
	await process_frame
	check(view._regions_coherent(), "Electrical actual resize coherent")
	_check_electrical_regions(view, reference, "resize")
	for candidate in [view, reference]:
		candidate.hide()
		candidate.show()
	await process_frame
	await process_frame
	check(view._regions_coherent(), "Electrical visibility recovery")
	var prior_generation: int = view._draw_regions[0].generation
	view.position += Vector2(7, 3)
	await process_frame
	await process_frame
	check(view._regions_coherent() and int(view._draw_regions[0].generation) > prior_generation, "Electrical actual transform is not suppressed at ZERO projection")
	root.remove_child(view)
	root.add_child(view)
	await process_frame
	await process_frame
	check(view._regions_coherent(), "Electrical regional detach/reentry coherence")
	_check_electrical_regions(view, reference, "reattach")
	for candidate in [view, reference]:
		root.remove_child(candidate)
		candidate.queue_free()

# Exercise real page construction and capture attachment; synthetic gaps
# below test accounting, not hardware timings.
func _test_alignment_profile_navigation() -> void:
	var path := "user://alignment_profile_%d.cfg" % OS.get_process_id()
	var app = Scene.instantiate()
	app.preferences = Preferences.new(path)
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	var baseline: Dictionary = app.station_session.state.export_state()
	app._start_live_profile()
	for destination in ["communications", "network", "logistics"]:
		for visit in range(2):
			app.page = destination
			app._render()
			await process_frame
			await process_frame
			await process_frame
			app.page = "home"
			app._render()
			await process_frame
	app.page = "settings"
	app._render()
	var report: Dictionary = app._profile_result.profile
	var scopes: Array = report.scopes.map(func(row: Dictionary) -> String: return row.scope)
	for destination in ["comms", "network", "logistics"]:
		check(report.frames.navigation.get(destination + ".first", {}).get("visits", 0) == 1 and report.frames.navigation.get(destination + ".repeat", {}).get("visits", 0) == 1, "Alignment capture distinguishes entry visits: " + destination)
		check(report.frames.graphics.has(destination + ".native") and ("ui.navigation." + destination) in scopes, "Alignment capture separates graphics and navigation: " + destination)
	for scope in ["ui.comms_draw_body", "ui.network_draw_map", "ui.logistics_draw", "ui.logistics_readings", "ui.logistics_refresh"]:
		check(scope in scopes, "Alignment capture records " + scope)
	check(app.station_session.state.export_state() == baseline and app.station_session.state.profiler == null, "Alignment capture preserves station state and detaches")
	var synthetic := Profiler.new()
	for destination in ["comms", "network", "remote_node", "logistics"]:
		synthetic.record_navigation(destination, "native")
		synthetic.record_frame_gap(20)
		synthetic.record_frame_gap(30)
		synthetic.record_frame_gap(1000)
		synthetic.cancel_navigation_window()
		synthetic.record_frame_gap(2000)
	var frames: Dictionary = synthetic.report().frames
	for destination in ["comms", "network", "remote_node", "logistics"]:
		check(frames.navigation[destination + ".first"].max_gap_us == 30 and frames.graphics[destination + ".native"].gap_count == 1 and frames.graphics[destination + ".native"].max_gap_us == 1000, "Alignment frame attribution excludes entry and departure: " + destination)
	app.queue_free()
	await process_frame
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _test_instrument_entry_resources() -> void:
	var path := "user://entry_resources_%d.cfg" % OS.get_process_id()
	var app = Scene.instantiate()
	app.preferences = Preferences.new(path)
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	var baseline: Dictionary = app.station_session.state.export_state()
	var theme_before: Theme = app.shell.theme
	var font_before: Font = theme_before.default_font
	check(font_before == Palettes.technical_font(), "Shell and technical instruments use the same configured font")
	app._start_live_profile()
	app._dispatch(1)
	await process_frame
	await process_frame
	var power = app._electrical_overview
	power._rebuild_static_cache()
	var tail: Texture2D = power._effects._particles._tails.texture
	var dot: Texture2D = power._effects._particles._dots.texture
	var tail_batch: MultiMesh = power._effects._particles._tails.multimesh
	var dot_batch: MultiMesh = power._effects._particles._dots.multimesh
	check(app.shell.theme == theme_before and power.get_theme_default_font() == font_before, "Same-palette navigation retains shell theme and font")
	check(not power._geometry_commands.is_empty() and not power._size_request_pending, "Initial electrical entry composes latest valid geometry size")
	check(power._draw_regions.size() == 4 and power._regions_coherent(), "Production entry retains coherent regional native draw lists")
	var previous_surface: Control = power._static_surface
	app._dispatch(9)
	check(not power.is_inside_tree(), "Electrical page detaches on departure")
	app._dispatch(1)
	var next_power = app._electrical_overview
	check(next_power != power and next_power._static_surface != previous_surface and next_power._effects._particles._tails.multimesh != tail_batch and next_power._effects._particles._dots.multimesh != dot_batch, "Electrical reentry owns independent region and instance buffers")
	check(next_power._effects._particles._tails.texture == tail and next_power._effects._particles._dots.texture == dot, "Electrical reentry shares immutable textures")
	check(next_power._effects._particles._tails.multimesh.mesh == tail_batch.mesh and next_power._effects._particles._dots.multimesh.mesh == dot_batch.mesh, "Electrical reentry shares fixed quad meshes")
	power._rebuild_static_cache()
	await process_frame
	await process_frame
	check(next_power._regions_coherent() and not next_power._geometry_commands.is_empty(), "Rapid Electrical reentry displays fresh coherent geometry")
	app._dispatch(4)
	_tap_button_signals(app._logistics_page.facility_buttons["logistics_service"])
	await process_frame
	await process_frame
	var service: ServiceCenterPage = app._logistics_page
	check(service._draw_regions.size() == 5 and service._regions_coherent(), "Service entry has coherent native geometry and overlays")
	var mask: Texture2D = service._gauge_fill_texture
	var normal: StyleBox = service.hit_buttons["IBAY-01:slot:0"].get_theme_stylebox("normal")
	var hover: StyleBox = service.hit_buttons["IBAY-01:slot:0"].get_theme_stylebox("hover")
	check(service._font == font_before and service.hit_buttons["RBAY-01:slot:0"].get_theme_stylebox("hover") == hover and normal != hover, "Service shares font and identical immutable hit styles")
	var service_surface: Control = service._geometry_surface
	var held = service.hit_buttons["logistics_schedule"]
	held.button_down.emit()
	app._dispatch(9)
	held.pressed.emit()
	check(app.page == "logistics" and not service.is_inside_tree(), "Detached service held command cannot navigate")
	service._rebuild_render_cache()
	_tap_button_signals(app._logistics_page.facility_buttons["logistics_service"])
	var next_service: ServiceCenterPage = app._logistics_page
	check(next_service != service and next_service._geometry_surface != service_surface and next_service.hit_buttons["logistics_schedule"] != held and next_service.selected_id.is_empty() and next_service._confirm_id.is_empty(), "Service reentry creates fresh regions, commands and selection")
	check(next_service._gauge_fill_texture == mask and next_service.hit_buttons["IBAY-01:slot:0"].get_theme_stylebox("normal") == normal and next_service.hit_buttons["IBAY-01:slot:0"].get_theme_stylebox("hover") == hover, "Service reentry reuses immutable styles and neutral mask")
	await process_frame
	await process_frame
	check(next_service._regions_coherent() and app.shell.theme == theme_before, "Repeated service entry retains theme and displays coherent geometry")
	app._dispatch(7)
	var report: Dictionary = app._profile_result.profile
	var scopes: Array = report.scopes.map(func(row: Dictionary) -> String: return row.scope)
	for scope in ["ui.navigation.electrical", "ui.navigation.service", "ui.navigation.palette",
		"ui.electrical.initialize", "ui.service.initialize", "ui.electrical.initial_readings", "ui.service.initial_readings",
		"ui.electrical.geometry.first", "ui.service.geometry.first"]:
		check(scope in scopes, "Live capture records " + scope)
	var navigation: Dictionary = report.frames.navigation
	for destination in ["electrical", "service"]:
		check(navigation.get(destination + ".first", {}).get("visits", 0) == 1 and navigation.get(destination + ".repeat", {}).get("visits", 0) == 1, "Navigation capture distinguishes first and repeat " + destination)
	check(app.station_session.state.export_state() == baseline, "Entry resource reuse and capture do not change station state")
	var alternate := "spacecraft_blue" if app.preferences.palette != "spacecraft_blue" else "amber"
	app.shell.apply_palette(alternate)
	check(app.shell.theme != theme_before and app.shell.theme.default_font == font_before, "Actual palette change creates a new theme with shared font")
	# Verify alternate palette assets, cold authoring and actual regional lifecycle.
	var alternate_power := ElectricalOverview.new(alternate)
	alternate_power.shared_resources = app._presentation_resources
	alternate_power.size = Vector2(800, 375)
	root.add_child(alternate_power)
	var shape_readings: Dictionary = app.station_session.state.electrical.readings()
	alternate_power.refresh(shape_readings)
	await process_frame
	await process_frame
	check(alternate_power._regions_coherent() and alternate_power._background_indices.size() == 4 + shape_readings.feeders.size() and alternate_power._gauge_spans.size() == 3, "Production Electrical preserves source and explicit gauge/background provenance")
	check(alternate_power._effects._particles._tails.texture != tail and alternate_power._effects._particles._dots.texture != dot and alternate_power._effects._particles._tails.multimesh.mesh == tail_batch.mesh, "Alternate palette uses separate particle textures but shared mesh")
	for projection in [Vector2.ZERO, Vector2(2, 2)]:
		var shape_input := GaugeBatch.prepare(alternate_power._geometry_commands, alternate_power._gauge_spans, projection, alternate_power._background_indices)
		var original_gauge := PreparedStroke.prepare(shape_input.commands, true)
		var prepared_shapes := PreparedStroke.prepare(shape_input.commands, true, "shapes", shape_input.authorized_backgrounds)
		check(prepared_shapes.stats.grouped_backgrounds > 0 and prepared_shapes.commands.size() < original_gauge.commands.size(), "Actual SHAPES source reduces compatible commands at supported and fallback projection")
		check(shape_input.authorized_backgrounds.size() == alternate_power._background_indices.size(), "All authored backgrounds remain outside gauge spans")
		if projection != Vector2.ZERO:
			check(shape_input.stats.batched_gauges == 3 and shape_input.stats.batched_segments == 44, "Actual gauge spans valid at supported projection")
	var old_source: Array = alternate_power._geometry_commands
	var old_plan: Array = alternate_power._draw_regions.map(func(region: Dictionary) -> Array: return region.plan.commands)
	alternate_power.hide()
	alternate_power.size = Vector2.ZERO
	alternate_power._rebuild_static_cache()
	check(alternate_power._size_request_pending and alternate_power._geometry_commands == old_source and alternate_power._draw_regions.map(func(region: Dictionary) -> Array: return region.plan.commands) == old_plan, "Hidden production Electrical retains plan while deferring layout")
	alternate_power.size = Vector2(800, 375)
	alternate_power.show()
	await process_frame
	await process_frame
	check(alternate_power._regions_coherent(), "Production Electrical recovers actual layout")
	root.remove_child(alternate_power)
	alternate_power._rebuild_static_cache()
	alternate_power.queue_free()
	await _test_section_collection(shape_readings, alternate, Vector2(960, 450))
	var colored := ServiceCenterPage.new(alternate)
	colored.shared_resources = app._presentation_resources
	colored.size = Vector2(800, 375)
	root.add_child(colored)
	colored.refresh(app.station_session.state.logistics_readings())
	await process_frame
	await process_frame
	var alternate_outline: StyleBoxFlat = colored.hit_buttons["IBAY-01:slot:0"].get_theme_stylebox("hover")
	check(colored._regions_coherent() and colored._gauge_fill_texture == mask and alternate_outline != hover and alternate_outline.border_color == Palettes.color(alternate, "accent"), "Production Service uses shared mask and palette-specific immutable style")
	colored.hide()
	colored.size = Vector2.ZERO
	colored._rebuild_render_cache()
	check(colored._size_request_pending, "Hidden production Service defers invalid size")
	colored.size = Vector2(800, 375)
	colored.show()
	await process_frame
	await process_frame
	check(colored._regions_coherent(), "Production Service recovers actual layout")
	root.remove_child(colored)
	colored._rebuild_render_cache()
	colored.queue_free()
	await _test_service_regions(app.station_session.state.logistics_readings(), alternate, Vector2(960, 440))
	# Synthetic frame gaps validate bounded attribution, not host performance.
	var capture := Profiler.new()
	capture.record_navigation("electrical")
	capture.record_frame_gap(20)
	capture.record_frame_gap(30)
	capture.record_frame_gap(1000)
	capture.record_navigation("electrical")
	capture.record_frame_gap(40)
	capture.cancel_navigation_window()
	capture.record_frame_gap(2000)
	var gaps: Dictionary = capture.report().frames.navigation
	check(gaps["electrical.first"] == {"visits": 1, "gaps": 2, "max_gap_us": 30} and gaps["electrical.repeat"] == {"visits": 1, "gaps": 1, "max_gap_us": 40}, "Navigation gaps are bounded and cancel on departure")
	# Independent mode buckets, entry exclusion, counts and percentile calculation.
	var graphics_capture := Profiler.new()
	graphics_capture.record_navigation("electrical", "native")
	graphics_capture.record_frame_gap(5000)
	graphics_capture.record_frame_gap(6000)
	for value in range(1, 21):
		graphics_capture.record_frame_gap(value * 100)
	graphics_capture.record_canvas_sample(0, 0, 0)
	graphics_capture.record_canvas_sample(12, 24, 48)
	graphics_capture.record_composition("electrical.native", [["line"], ["rect"], ["line"]], 5, true, false, {"logical_size": "test"})
	graphics_capture.cancel_navigation_window()
	graphics_capture.record_frame_gap(100000)
	graphics_capture.record_navigation("service", "cached")
	graphics_capture.record_frame_gap(4000)
	graphics_capture.record_frame_gap(5000)
	graphics_capture.record_frame_gap(700)
	graphics_capture.record_navigation("electrical", "batched")
	graphics_capture.record_frame_gap(5000)
	graphics_capture.record_frame_gap(6000)
	graphics_capture.record_frame_gap(900)
	graphics_capture.record_composition("electrical.batched", [["line"], ["line"]], 1, true, false, {"stroke_batch": {"source_entries": 2, "emitted_entries": 1}})
	graphics_capture.record_navigation("service", "batched")
	graphics_capture.record_frame_gap(4000)
	graphics_capture.record_frame_gap(5000)
	graphics_capture.record_frame_gap(800)
	graphics_capture.record_navigation("electrical", "mesh")
	graphics_capture.record_frame_gap(5000)
	graphics_capture.record_frame_gap(6000)
	graphics_capture.record_frame_gap(750)
	graphics_capture.record_canvas_sample(20, 30, 40)
	graphics_capture.record_composition("electrical.mesh", [["line"], ["line"]], 1, true, false, {"prepared_stroke": {"triangle_groups": 1}})
	graphics_capture.record_triangle_submission(2, 144, 216)
	graphics_capture.record_triangle_submission(1, 72, 108)
	graphics_capture.record_navigation("electrical", "mixed")
	graphics_capture.record_frame_gap(5000)
	graphics_capture.record_frame_gap(6000)
	graphics_capture.record_frame_gap(650)
	graphics_capture.record_canvas_sample(15, 25, 45)
	graphics_capture.record_composition("electrical.mixed", [["line"], ["circle"]], 1, true, false, {"prepared_mixed": {"mixed_groups": 1}})
	graphics_capture.record_triangle_submission(1, 102, 246, "electrical.mixed")
	graphics_capture.record_navigation("electrical", "gauge")
	graphics_capture.record_frame_gap(5000)
	graphics_capture.record_frame_gap(6000)
	graphics_capture.record_frame_gap(600)
	graphics_capture.record_composition("electrical.gauge", [["rect"]], 1, true, false, {"gauge_batch": {"batched_gauges": 1}})
	graphics_capture.record_triangle_submission(1, 102, 246, "electrical.gauge")
	graphics_capture.record_gauge_guard_fallback("electrical.gauge", "unsupported_to_supported", true, false, true)
	check(ElectricalOverview.gauge_guard_reason(true, Vector2.ZERO, Vector2.ONE) == "no_plan" and ElectricalOverview.gauge_guard_reason(false, Vector2.ONE, Vector2.ZERO) == "supported_to_unsupported" and ElectricalOverview.gauge_guard_reason(false, Vector2.ONE, Vector2(2, 2)) == "scale_changed", "Guard mismatch classification preserves explicit transition categories")
	for factor: String in ["arrows", "shapes"]:
		var bucket := "electrical." + factor
		graphics_capture.record_navigation("electrical", factor)
		graphics_capture.record_frame_gap(5000)
		graphics_capture.record_frame_gap(6000)
		graphics_capture.record_frame_gap(550)
		graphics_capture.record_composition(bucket, [["polygon"]], 1, true, false, {"prepared_shapes": {"shape_factor": factor}})
		graphics_capture.record_triangle_submission(1, 39, 57, bucket)
		graphics_capture.record_gauge_guard_fallback(bucket)
	var collected_sections: Array[String] = ["fuel"]
	var reused_sections: Array[String] = ["banks", "links"]
	var combined_reasons: Array[String] = ["telemetry", "header", "footer"]
	graphics_capture.record_invalidation_pass(combined_reasons, false)
	graphics_capture.record_sections(collected_sections, reused_sections)
	graphics_capture.record_sections(reused_sections, collected_sections)
	graphics_capture.record_section_changes({"banks": "geometry", "register": "text_only"})
	graphics_capture.record_geometry_change("fill_only", ["BAT-A"], 3)
	graphics_capture.record_preparation_work({"generated_groups": 1, "reused_groups": 2, "generated_vertices": 36, "reused_vertices": 72})

	var graphics: Dictionary = graphics_capture.report().frames.graphics
	var section_row: Dictionary = graphics["electrical.shapes"]
	check(section_row.section_change_kinds == {"banks": {"geometry": 1}, "register": {"text_only": 1}} and section_row.geometry_change_kinds == {"fill_only": 1} and section_row.changed_gauges == {"BAT-A": 1} and section_row.fill_only_all_spans_accepted == 1 and section_row.preparation_work.generated_groups == 1 and section_row.preparation_work.reused_groups == 2, "PREP capture separates source changes, supported spans and CPU reuse")
	check(section_row.section_assembly_passes == 2 and section_row.sections_collected == 3 and section_row.sections_reused == 3 and section_row.section_counts.fuel == {"collected": 1, "reused": 1} and section_row.invalidation_passes == {"full:footer,header,telemetry": 1}, "Section profiler accounts for collected and retained fragments")
	for factor: String in ["arrows", "shapes"]:
		var shape_row: Dictionary = graphics["electrical." + factor]
		check(shape_row.p50_us == 550 and shape_row.layout.prepared_shapes.shape_factor == factor and shape_row.triangle_submission_requests == 1 and shape_row.gauge_guard_replay_fallbacks == 1 and not graphics.has("service." + factor), "Shape profiler separates factor and guard fallback")
	var gauge_row: Dictionary = graphics["electrical.gauge"]
	check(gauge_row.p50_us == 600 and gauge_row.layout.gauge_batch.batched_gauges == 1 and gauge_row.triangle_submission_requests == 1 and gauge_row.gauge_guard_replay_fallbacks == 1 and not graphics.has("service.gauge"), "GAUGE profiler separates prepared submissions and transient guard fallback")
	check(gauge_row.gauge_guard_reasons == {"unsupported_to_supported": 1} and gauge_row.gauge_guard_resize_pending == 1 and gauge_row.gauge_guard_rebuild_pending == 0 and gauge_row.gauge_guard_empty_source == 1, "Guard diagnostics count bounded reasons and pending flags")
	var mixed_row: Dictionary = graphics["electrical.mixed"]
	check(mixed_row.p50_us == 650 and mixed_row.layout.prepared_mixed.mixed_groups == 1 and mixed_row.triangle_replays == 1 and mixed_row.triangle_submission_requests == 1 and mixed_row.submitted_vertices == 102 and mixed_row.submitted_indices == 246 and mixed_row.canvas_primitives_total == 45 and not graphics.has("service.mixed"), "MIXED counters are separate from MESH and Service BATCHED")
	var mesh_row: Dictionary = graphics["electrical.mesh"]
	check(mesh_row.p50_us == 750 and mesh_row.layout.prepared_stroke.triangle_groups == 1 and mesh_row.triangle_replays == 2 and mesh_row.triangle_submission_requests == 3 and mesh_row.submitted_vertices == 216 and mesh_row.submitted_indices == 324, "MESH profiler attributes submissions and source composition separately")
	graphics_capture.record_triangle_submission(4, 120, 180, "electrical.shapes", 3)
	var res_row: Dictionary = graphics_capture.report().frames.graphics["electrical.shapes"]
	check(res_row.mesh_submission_requests == 3 and res_row.prepared_submission_requests == res_row.triangle_submission_requests + res_row.mesh_submission_requests, "RES counts all prepared submissions without mislabeling mesh calls")
	check(mesh_row.canvas_primitives_total == 40 and mesh_row.canvas_primitives_mean == 40.0 and mesh_row.canvas_vertices_total == 40 and mesh_row.canvas_vertices_mean == 40.0 and not graphics.has("service.mesh"), "Topology counter uses corrected name and legacy alias; Service is BATCHED")
	check(graphics["electrical.batched"].gap_count == 1 and graphics["electrical.batched"].p50_us == 900 and graphics["electrical.batched"].layout.stroke_batch.emitted_entries == 1 and graphics["service.batched"].p50_us == 800, "Batched profiler records separate mode buckets and preparation counts")
	var native_row: Dictionary = graphics["electrical.native"]
	check(native_row.gap_count == 20 and native_row.sample_count == 20 and native_row.p50_us == 1000 and native_row.p95_us == 1900 and native_row.max_gap_us == 2000, "Graphics percentiles exclude navigation and other pages")
	check(native_row.canvas_samples == 1 and native_row.canvas_draw_calls_mean == 12.0 and native_row.geometry_commands == {"line": 2, "rect": 1} and native_row.geometry_updates == 1 and native_row.text_updates == 0, "Graphics command and valid canvas counters are separate")
	check(graphics["service.cached"].gap_count == 1 and graphics["service.cached"].max_gap_us == 700, "Graphics modes and destinations attributed separately")
	app.queue_free()
	await process_frame
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _test_data_presentation_retention() -> void:
	var state := State.new()
	state.archive.load_samples(0)
	var records: Array[Dictionary] = state.archive.index_readings()
	var initial_revision: int = state.archive.revision
	var baseline: Dictionary = state.export_state()
	var archive_before := state.archive.export_state()
	var view := DataAlignmentPage.new("amber")
	root.add_child(view)
	view.refresh(records, initial_revision)
	var resources = view.shared_resources
	check(view.category.is_empty() and view._dashboard.visible and view._generated.size() == 1, "DATA default dashboard and generated-only register")
	view.set_category("DOCUMENTS")
	view.select_record("sample.document.v1")
	var collection: Array = view._library
	var style := view._rows[0].get_theme_stylebox("normal")
	var art: Texture2D = view._rows[0].get_meta("file_art").texture
	var pane_key: Array = view._pane_keys["library"]
	var row_display: Dictionary = view._generated_rows[0].get_meta("generated_display")
	var shelf_key: Array = view._shelf_summary_keys["DOCUMENTS"]
	var frame_style := view._contents_frame.get_theme_stylebox("panel")
	var hidden_dashboard_text := view._dashboard_total.text
	check(art == DataAlignmentPage.FILE_ART["DOCUMENTS"] and view._categories["DOCUMENTS"].get_meta("binder_display") == [1, 1, true] and view._categories["DOCUMENTS"].text.is_empty(), "DATA full-spine artwork and integrated live unread state")
	var updated: Array[Dictionary] = records.duplicate(true)
	for item in updated:
		if not item.authored:
			item.read = true
	view.refresh(updated, initial_revision + 1)
	check(is_same(collection, view._library) and view._rows[0].get_theme_stylebox("normal") == style and is_same(pane_key, view._pane_keys["library"]) and view._rows[0].get_meta("file_art").texture == art, "Unrelated generated publication retains selected library, pane binding and artwork")
	check(is_same(row_display, view._generated_rows[0].get_meta("generated_display")) and is_same(shelf_key, view._shelf_summary_keys["DOCUMENTS"]), "Routine read-state change retains unchanged generated drawing and shelf summary")
	check(view._dashboard_total.text == hidden_dashboard_text, "Hidden dashboard does not update")
	view._open.button_down.emit()
	view.set_category("SOFTWARE")
	view.set_category("DOCUMENTS")
	check(view._open._active_press == 0, "Binder changes invalidate held OPEN")
	view._header_sort.button_down.emit()
	view.set_category("SOFTWARE")
	check(view._header_sort._active_press == 0, "Held sort cannot cross binder context")
	view.set_category("DOCUMENTS")
	var many: Array[Dictionary] = records.duplicate(true)
	var template: Dictionary = records.filter(func(record: Dictionary) -> bool: return record.id == "sample.document.v1")[0]
	for i in range(24):
		var fixture := template.duplicate(true)
		fixture.id = "fixture.%02d" % i
		fixture.title = "Fixture %02d" % (23 - i)
		many.append(fixture)
	var generated: Dictionary = records.filter(func(record: Dictionary) -> bool: return not record.authored)[0].duplicate(true)
	generated.id = "fixture.durable"
	generated.routine = false
	generated.category = "DOCUMENTS"
	many.append(generated)
	view.refresh(many, initial_revision + 2)
	check(view._library.size() == 25 and view._generated.size() == 2 and view._rows.size() == DataAlignmentPage.LIBRARY_ROWS, "DATA bounded library and durable generated partition")
	var durable_row: Button = view._generated_rows[view._record_index("generated", "fixture.durable")]
	var routine_row: Button = view._generated_rows[view._record_index("generated", "sample.weather.live")]
	check(durable_row.text.contains(" *\n") and not routine_row.text.contains(" *\n"), "Durable generated unread marker excludes routine records")
	view.select_record("fixture.00")
	view.toggle_sort()
	check(view.library_id == "fixture.00" and view.library_page == 2 and not view._open.disabled, "Name sort retains exact selection on later page")
	view.change_page(-1)
	view.move_selection(1)
	check(view.library_page == 1 and view.library_id == view._library[DataAlignmentPage.LIBRARY_ROWS].id, "Direct selection begins at current browser page")
	view.set_category("SOFTWARE")
	check(view._rows[0].get_meta("file_art").texture == DataAlignmentPage.FILE_ART["SOFTWARE"] and not view._rows[1].visible and view._rows[1].get_meta("file_art").texture == null, "Reused file cells replace artwork and hide vacant cells")
	var old_row: int = view._rows[0].get_instance_id()
	view.free()
	var reader := DataAlignmentPage.new("amber", {}, "sample.weather.live")
	reader.shared_resources = resources
	root.add_child(reader)
	var payload: Dictionary = state.archive.record(reader.viewer_id)
	reader.refresh(records, initial_revision, payload)
	var content: Array = reader._viewer_content_key
	var reader_key: Array = reader._viewer_sync_key
	var original_text := reader._viewer_body.text
	reader.refresh(updated, initial_revision + 1, payload)
	check(is_same(content, reader._viewer_content_key) and is_same(reader_key, reader._viewer_sync_key) and reader._viewer_body.text == original_text, "DATA reader retains entire unchanged presentation for unrelated archive revision")
	reader._toggle_reader_expanded()
	var hidden_shelf_key: Array = reader._shelf_summary_keys["DOCUMENTS"]
	var new_records: Array[Dictionary] = updated.duplicate(true)
	var new_document: Dictionary = new_records.filter(func(record: Dictionary) -> bool: return record.id == "sample.document.v1")[0].duplicate(true)
	new_document.id = "fixture.extra.document"
	new_records.append(new_document)
	reader.refresh(new_records, initial_revision + 2, payload)
	check(is_same(hidden_shelf_key, reader._shelf_summary_keys["DOCUMENTS"]) and reader._categories["DOCUMENTS"]._binding.is_empty(), "Expanded shelf retains hidden display and invalidates commands")
	reader._toggle_reader_expanded()
	check(reader._shelf_counts["DOCUMENTS"][0].text == "02" and reader._categories["DOCUMENTS"].get_meta("binder_display")[0] == 2, "Collapsed shelf catches up to current authoritative counts")
	var changed: Dictionary = payload.duplicate(true)
	changed.fields["Alignment fixture"] = "Updated"
	reader.refresh(updated, initial_revision + 3, changed)
	check(reader._viewer_body.text.contains("Alignment fixture: Updated"), "DATA reader updates exact payload")
	reader.refresh([], initial_revision + 4)
	check(reader._viewer_content_key.is_empty() and reader._viewer_title.text == "RECORD NOT RETAINED", "DATA reader invalidates expired content")
	reader.free()
	# An adjacent reader action held across an index publication must not
	# open the newly adjacent identity. Exercise across a 12-cell boundary.
	var dense_reader := DataAlignmentPage.new("amber", {"category": "DOCUMENTS", "pane": "library"}, many.filter(func(record: Dictionary) -> bool: return record.authored and record.category == "DOCUMENTS")[11].id)
	root.add_child(dense_reader)
	var dense_payload: Dictionary = many.filter(func(record: Dictionary) -> bool: return record.id == dense_reader.viewer_id)[0].duplicate(true)
	dense_payload["fields"] = {}
	dense_payload["body"] = "Long document\n".repeat(100)
	dense_reader.refresh(many, 1, dense_payload)
	check(dense_reader.library_page == 0 and dense_reader._reader_adjacent(1) != "" and dense_reader._reader_position.text == "12 / 25", "Reader position uses full collection, including page boundary")
	dense_reader._reader_next.button_down.emit()
	var inserted := dense_payload.duplicate(true)
	inserted.id = "fixture.inserted"
	var changed_order: Array[Dictionary] = many.duplicate(true)
	var insert_at := -1
	for i in range(changed_order.size()):
		if changed_order[i].id == dense_reader.viewer_id:
			insert_at = i + 1
			break
	changed_order.insert(insert_at, inserted)
	dense_reader.refresh(changed_order, 2, dense_payload)
	check(dense_reader._reader_next._active_press == 0 and dense_reader._reader_adjacent(1) == inserted.id, "Changed adjacent identity cancels held reader NEXT")
	dense_reader.show_reader_record(inserted.id, inserted)
	check(dense_reader.library_id == inserted.id and dense_reader.library_page == 1 and dense_reader._reader_position.text == "13 / 26", "Sequential reading across browser page reveals exact destination")
	dense_reader.free()
	# Exercise a real valid generated correspondence with typed scalar
	# values that are not attachment metadata.
	check(state.archive.receive_generated("fixture.generated.mail", {"title": "Generated mail category", "category": "CORRESPONDENCE", "size": 1, "fields": {"sender": 42, "attachment": true, "attachment_id": 7}}, "TEST", 0, 0, -1, -1), "Generated correspondence-category fixture accepted")
	var generic := DataAlignmentPage.new("amber", {}, "fixture.generated.mail")
	root.add_child(generic)
	generic.refresh(state.archive.index_readings(), state.archive.revision, state.archive.record(generic.viewer_id))
	check(generic._viewer_mode.text == "TITLE:" and not generic._viewer_sender.visible and not generic._viewer_footer.visible and generic._viewer_attachment.disabled and generic._viewer_body.text.contains("attachment: true") and generic._viewer_body.text.contains("attachment_id: 7"), "Generated correspondence uses generic reader, not attachment semantics")
	generic.free()
	# This test deliberately added a valid record; restore the original
	# archive before checking the presentation-only invariant below.
	check(state.archive.restore_state(archive_before, 0), "Restore original archive after generated fixture")
	var next := DataAlignmentPage.new("amber")
	next.shared_resources = resources
	root.add_child(next)
	next.refresh(records, initial_revision)
	next.set_category("DOCUMENTS")
	next.select_record("sample.document.v1")
	check(next._rows[0].get_instance_id() != old_row and next._rows[0].get_theme_stylebox("normal") == style and next._rows[0].get_meta("file_art").texture == art, "DATA reentry shares artwork and styles, not controls")
	check(next._contents_frame.get_theme_stylebox("panel") == frame_style, "DATA reentry shares immutable layout frame style")
	next.free()
	check(state.export_state() == baseline, "DATA presentation never mutates archive owner")
	await process_frame

func _test_archive_media_playback() -> void:
	var Player = preload("res://ui/archive_media_player.gd")
	var first := "narrative.entertainment.media.01.v1"
	var second := "narrative.entertainment.media.02.v1"
	var third := "narrative.entertainment.media.03.v1"
	var unmapped := "narrative.entertainment.media.05.v1"
	var state := State.new()
	state.archive.load_narrative_preview(0)
	var original := state.archive.export_state()
	var directory := ProjectSettings.globalize_path("user://archive_media_smoke_%d" % OS.get_process_id())
	check(DirAccess.make_dir_recursive_absolute(directory) == OK, "Media smoke owns isolated temporary directory")
	var first_record: Dictionary = state.archive.record(first)
	var second_record: Dictionary = state.archive.record(second)
	var first_path: String = Player.resolve_path(first, first_record.title, directory)
	var second_path: String = Player.resolve_path(second, second_record.title, directory)
	check(first_path.get_file() == "Child Showcases.ogv" and second_path.get_file() == "Choo Choo Train - Casey Tatum.ogv", "Exact media ID/title bindings")
	check(Player.resolve_path(first, "../Child Showcases.ogv", directory).is_empty() and Player.resolve_path(unmapped, state.archive.record(unmapped).title, directory).is_empty(), "No path derivation or fallback from fictional titles")
	var view := DataAlignmentPage.new("amber", {}, first)
	view.media_directory_override = directory
	var permitted := [true]
	view.media_record_allowed = func(_id: String, _title: String) -> bool: return permitted[0]
	root.add_child(view)
	view.refresh(state.archive.index_readings(), state.archive.revision, first_record)
	var player = view._media_player
	check(is_instance_valid(player) and player._status == "PAYLOAD UNAVAILABLE" and not player._loaded() and player._clock.is_stopped(), "Missing local payload is safe and does not instantiate a decoder")
	_tap_button_signals(player._buttons.play)
	check(player._status == "PAYLOAD UNAVAILABLE" and not player._loaded(), "Missing payload retry remains safe")
	var fixture := FileAccess.get_file_as_bytes("res://tests/fixtures/archive_media_test.ogv")
	check(fixture.size() == 3402, "Original synthetic Theora fixture available")
	var file := FileAccess.open(first_path, FileAccess.WRITE)
	if file != null:
		file.store_buffer(fixture)
		file.close()
	var invalid := FileAccess.open(second_path, FileAccess.WRITE)
	if invalid != null:
		invalid.store_string("not a video")
		invalid.close()
	permitted[0] = false
	_tap_button_signals(player._buttons.play)
	check(not player._loaded() and player._status == "RECORD UNAVAILABLE", "Current owner check precedes local file opening")
	permitted[0] = true
	_tap_button_signals(player._buttons.play)
	check(player._loaded() and player._status == "PLAYING" and player._duration > 0.0, "Native Theora stream starts from mapped external file")
	if player._loaded():
		var decoder = player._video
		player._volume_control.value = 0.30
		check(is_equal_approx(decoder.volume, 0.30) and player._volume_label.text == "VOL 30%", "Styled volume retains native range-to-decoder binding")
		check(player._technical.text.contains("Video Track Record") and player._technical.text.contains("FRAME 32 × 32") and player._technical.text.contains("AVG RATE ") and not player._technical.text.contains("AVG RATE —"), "Media technical information derives from actual decoded frame and container length")
		_tap_button_signals(player._buttons.play)
		check(decoder.paused and player._clock.is_stopped(), "Media pause stops presentation clock")
		player._buttons.play.button_down.emit()
		view._toggle_reader_expanded()
		check(view._media_player == player and player._video == decoder and decoder.paused and player._buttons.play._active_press == 0, "Expansion retains native decoder and pause state but cancels held transport")
		view.refresh(state.archive.index_readings(), state.archive.revision + 1, first_record)
		check(view._media_player == player and player._video == decoder, "Unrelated publication retains decoder")
		_tap_button_signals(player._buttons.forward)
		check(player._elapsed > 0.0 and player._elapsed < player._duration, "Seek clamps inside native duration")
		_tap_button_signals(player._buttons.play)
		check(not decoder.paused and not player._clock.is_stopped(), "Resume continues playback")
		_tap_button_signals(player._buttons.stop)
		check(not player._loaded() and player._clock.is_stopped() and player._elapsed == 0.0, "Stop releases decoder and resets position")
		_tap_button_signals(player._buttons.play)
		check(player._loaded(), "Replay opens a fresh stream")
		player._buttons.play.button_down.emit()
		view.show_reader_record(second, second_record)
		check(view._media_player == player and not player._loaded() and player._buttons.play._active_press == 0, "Adjacent record releases decoder and invalidates held media command")
	else:
		view.show_reader_record(second, second_record)
	_tap_button_signals(player._buttons.play)
	check(player._status == "UNSUPPORTED PAYLOAD" and not player._loaded() and player._technical.text.contains("FRAME —") and player._technical.text.contains("AVG RATE —"), "Non-Ogg payload rejected without stale technical metadata")
	view.show_reader_record(third, state.archive.record(third))
	check(player._status == "PAYLOAD UNAVAILABLE" and not player._loaded(), "Mapped but absent third record has explicit state")
	view.show_reader_record(unmapped, state.archive.record(unmapped))
	check(player._status == "NO PAYLOAD MAPPING" and player._buttons.play.disabled, "Unmapped retained record is inspectable but not playable")
	view.show_reader_record(first, first_record)
	_tap_button_signals(player._buttons.play)
	view.show_reader_record("narrative.entertainment.01.v1", state.archive.record("narrative.entertainment.01.v1"))
	check(not is_instance_valid(view._media_player) and not player._loaded() and view._viewer_heading.visible and view._library_summary.visible, "Non-media reader releases media and restores ordinary headings")
	view.free()
	await process_frame
	check(state.archive.export_state() == original, "Media presentation does not mutate archive authority")
	DirAccess.remove_absolute(first_path)
	DirAccess.remove_absolute(second_path)
	DirAccess.remove_absolute(directory)

func _test_data_scroll_retention() -> void:
	var shell := Shell.new()
	root.add_child(shell)
	shell.size = Vector2(1024, 600)
	var state := State.new()
	state.archive.load_samples(0)
	var records: Array[Dictionary] = state.archive.index_readings()
	var template: Dictionary = records.filter(func(record: Dictionary) -> bool: return record.id == "sample.software.v1")[0]
	for i in range(11):
		var item := template.duplicate(true)
		item.id = "fixture.software.%02d" % i
		item.title = "Software %02d" % i
		records.append(item)
	var view := DataAlignmentPage.new("amber")
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	shell.content.add_child(view)
	view.refresh(records, 1)
	view.set_category("SOFTWARE")
	await process_frame
	await process_frame
	var scroll := view._browser_scroll
	var bar := scroll.get_v_scroll_bar()
	check(view._library_grid.columns == DataAlignmentPage.LIBRARY_COLUMNS and scroll.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_RESERVE, "Software browser retains the common four-column grid and scrollbar lane")
	scroll.scroll_vertical = int(bar.max_value - bar.page)
	var before := scroll.scroll_vertical
	var updated: Array[Dictionary] = records.duplicate(true)
	updated[-1].read = true
	view.refresh(updated, 2)
	await process_frame
	check(scroll.scroll_vertical == before, "Same-binder publication preserves scroll position (when overflow exists)")
	view.select_record("fixture.software.10")
	await process_frame
	var moved: Array[Dictionary] = updated.duplicate(true)
	var last: Dictionary = moved.pop_back()
	moved.push_front(last)
	view.refresh(moved, 3)
	await process_frame
	await process_frame
	check(view.library_id == last.id and scroll.scroll_vertical == 0, "Publication moving selected identity into first row reveals it")
	scroll.scroll_vertical = before
	view.toggle_sort()
	await process_frame
	check(view.library_id == last.id and scroll.get_global_rect().intersects(view._rows[view._record_index("library", last.id) % DataAlignmentPage.LIBRARY_ROWS].get_global_rect()), "Explicit sorting reveals retained selected file")
	view.set_category("DOCUMENTS")
	await process_frame
	check(scroll.scroll_vertical == 0, "Explicit binder change resets browser scroll")
	shell.free()
	await process_frame

func _data_fixed_geometry(view: DataAlignmentPage, shell: Shell) -> Array[Rect2]:
	var result: Array[Rect2] = [shell.content.get_global_rect(), shell.alert_strip.get_global_rect(),
		shell.buttons[5].get_global_rect(), view._archive_header.get_global_rect(),
		view._register_frame.get_global_rect(), view._shelf_frame.get_global_rect(),
		view._contents_frame.get_global_rect(), view._generated_open.get_global_rect()]
	for row in view._generated_rows:
		result.append(row.get_global_rect())
	return result

func _check_data_fixed_geometry(view: DataAlignmentPage, shell: Shell, expected: Array[Rect2], caption: String) -> void:
	var actual := _data_fixed_geometry(view, shell)
	for i in range(expected.size()):
		check(actual[i].is_equal_approx(expected[i]), "%s geometry %d: %s vs %s" % [caption, i, actual[i], expected[i]])

func _test_data_archive_layout() -> void:
	var shell := Shell.new()
	root.add_child(shell)
	var state := State.new()
	state.archive.load_samples(0)
	state.archive.load_narrative_preview(0)
	var records: Array[Dictionary] = state.archive.index_readings()
	for viewport_size in [Vector2(1024, 600), Vector2(1366.0 * 600.0 / 768.0, 600), Vector2(2560.0 * 600.0 / 1440.0, 600)]:
		shell.size = viewport_size
		for palette in Palettes.IDS:
			shell.apply_palette(palette)
			var view := DataAlignmentPage.new(palette)
			view.size_flags_vertical = Control.SIZE_EXPAND_FILL
			shell.content.add_child(view)
			view.refresh(records, state.archive.revision)
			view.set_category("DOCUMENTS")
			await process_frame
			await process_frame
			var workspace: Rect2 = shell.content.get_global_rect()
			var expected_workspace := Rect2(shell.global_position + Vector2(16, 16), shell.size - Vector2(54, 16 + Shell.WORKSPACE_BOTTOM))
			check(workspace.is_equal_approx(expected_workspace), "DATA workspace stays within fixed shell anchors: %s vs %s" % [workspace, expected_workspace])
			var fixed_geometry := _data_fixed_geometry(view, shell)
			var browser_footer: Rect2 = view._open.get_global_rect()
			var header: Rect2 = view._archive_header.get_global_rect()
			var register: Rect2 = view._register_frame.get_global_rect()
			var shelf: Rect2 = view._shelf_frame.get_global_rect()
			var contents: Rect2 = view._contents_frame.get_global_rect()
			check(header.position.is_equal_approx(workspace.position) and is_equal_approx(header.size.y, ElectricalOverview.HEADER_SIZE.y) and absf(header.end.x - workspace.end.x) <= 1.0, "DATA header shares ELECTRICAL origin, height and width: %s vs %s" % [header, workspace])
			check(register.position.x == workspace.position.x and is_equal_approx(register.position.y, shelf.position.y) and is_equal_approx(register.end.y, contents.end.y) and absf(contents.end.x - workspace.end.x) <= 1.0 and is_equal_approx(contents.end.y, workspace.end.y), "DATA register and library frames align within shared workspace: %s / %s / %s" % [register, contents, workspace])
			check(is_equal_approx(shelf.end.x, contents.end.x) and is_equal_approx(shelf.position.x, contents.position.x) and is_equal_approx(contents.position.y - shelf.end.y, DataAlignmentPage.SECTION_GAP) and register.end.x < shelf.position.x, "DATA aligned section borders and consistent gutters")
			for binder in view._categories.values():
				check(binder.size.is_equal_approx(DataAlignmentPage.BINDER_SIZE) and shelf.encloses(binder.get_global_rect()) and binder.text.is_empty(), "DATA full binder hit slot is the artwork bounds")
			check(view._categories.size() == 6 and view._shelf_space.size.x >= 2 * (DataAlignmentPage.BINDER_SIZE.x + DataAlignmentPage.BINDER_GAP) and view._shelf_counts.size() == 6, "DATA shelf retains six cartridges, two future positions and actual summary")
			var summary_grid: Control = view._shelf_counts["DOCUMENTS"][0].get_parent()
			var binder_rect: Rect2 = view._categories["DOCUMENTS"].get_global_rect()
			var summary_rect := summary_grid.get_global_rect()
			var summary_parent: Control = summary_grid.get_parent()
			check(absf(summary_rect.get_center().y - binder_rect.get_center().y) <= 1.0 and summary_parent.get_global_rect().end.x - summary_rect.end.x >= DataAlignmentPage.BINDER_SIZE.x, "DATA summary vertically centered with one cartridge of trailing clearance")
			check(workspace.grow(1.0).encloses(view._open.get_global_rect()) and view._open.get_global_rect().end.y <= shell.alert_strip.get_global_rect().position.y, "DATA compact footer clears persistent alert strip")
			if viewport_size == Vector2(1024, 600) and palette == "amber":
				# Exercise the real viewport hit path, not emitted GUI signals.
				var baseline: Dictionary = state.export_state()
				view.select_record("sample.document.v1")
				var space := view._contents_space.get_global_rect().get_center()
				_comms_click(space)
				check(view.category == "DOCUMENTS" and view.library_id.is_empty(), "Blank contents clears selected file first")
				_comms_click(space)
				check(view.category == "DOCUMENTS" and view.library_id.is_empty() and view._browser.visible, "Repeated blank contents clicks keep binder open")
				_comms_click(Vector2(header.position.x + 30.0, header.position.y + 10.0))
				check(view.category.is_empty() and view._dashboard.visible, "Blank header closes binder")
				view.set_category("DOCUMENTS")
				_comms_click(view._generated_rows[1].get_global_rect().get_center())
				check(view.category.is_empty() and view._dashboard.visible, "Empty generated register slot closes binder")
				view.set_category("DOCUMENTS")
				_comms_click(Vector2((register.end.x + shelf.position.x) * 0.5, shelf.get_center().y))
				check(view.category.is_empty() and view._dashboard.visible, "Blank inter-panel gutter closes binder")
				_comms_click(view._categories["SOFTWARE"].get_global_rect().get_center())
				check(view.category == "SOFTWARE", "Binder hit remains distinct from shelf background")
				view.select_record("sample.software.v1")
				view._open.button_down.emit()
				_comms_click(view._shelf_space.get_global_rect().get_center())
				check(view.category.is_empty() and view.library_id.is_empty() and view._dashboard.visible and view._open._active_press == 0, "Blank shelf closes binder and cancels held OPEN")
				check(state.export_state() == baseline, "Blank-space navigation is presentation only")
			if view.category != "SOFTWARE":
				view.set_category("SOFTWARE")
			await process_frame
			await process_frame
			_check_data_fixed_geometry(view, shell, fixed_geometry, "Software cassette browser")
			check(view._library_grid.columns == DataAlignmentPage.LIBRARY_COLUMNS and view._rows[0].get_meta("file_art").size.is_equal_approx(DataAlignmentPage.SOFTWARE_ICON_SIZE), "Software binder uses common grid with cassette artwork")
			var software_caption: Label = view._rows[0].get_meta("file_caption")
			check(view._rows[0].get_global_rect().encloses(software_caption.get_global_rect()) and view._open.get_global_rect().is_equal_approx(browser_footer), "Software caption stays inside full-cell hit target and footer remains fixed")
			var browser_bar := view._browser_scroll.get_v_scroll_bar()
			var track: StyleBoxFlat = browser_bar.get_theme_stylebox("scroll")
			var thumb: StyleBoxFlat = browser_bar.get_theme_stylebox("grabber")
			check(browser_bar.custom_minimum_size.x == DataAlignmentPage.SCROLLBAR_WIDTH and track.bg_color.is_equal_approx(Palettes.color(palette, "background")) and thumb.border_color.is_equal_approx(Palettes.color(palette, "accent")) and thumb.corner_radius_top_left == 0, "DATA scrollbar uses squared palette track and thumb")
			if view.category != "CORRESPONDENCE":
				view.set_category("CORRESPONDENCE")
			await process_frame
			await process_frame
			_check_data_fixed_geometry(view, shell, fixed_geometry, "Populated correspondence browser")
			check(view._library_grid.columns == DataAlignmentPage.LIBRARY_COLUMNS and view._rows[0].get_meta("file_art").size.is_equal_approx(DataAlignmentPage.FILE_ICON_SIZE), "Ordinary illustrations restore without changing the common grid")
			check(view._open.get_global_rect().is_equal_approx(browser_footer), "DATA browser action strip stays fixed when opening dense binder")
			view.select_record("narrative.entertainment.01.v1")
			await process_frame
			_check_data_fixed_geometry(view, shell, fixed_geometry, "Selected correspondence")
			var position := view.position()
			var view_resources = view.shared_resources
			shell.content.remove_child(view)
			view.free()
			var reader := DataAlignmentPage.new(palette, position, "narrative.entertainment.01.v1")
			reader.shared_resources = view_resources
			reader.size_flags_vertical = Control.SIZE_EXPAND_FILL
			shell.content.add_child(reader)
			reader.refresh(records, state.archive.revision, state.archive.record(reader.viewer_id))
			await process_frame
			await process_frame
			_check_data_fixed_geometry(reader, shell, fixed_geometry, "Correspondence reader")
			check(reader._viewer_scroll.get_v_scroll_bar().get_theme_stylebox("scroll") == track and reader._viewer_scroll.get_v_scroll_bar().get_theme_stylebox("grabber") == thumb, "Browser and reader share immutable palette scrollbar styles")
			check(contents.grow(1.0).encloses(reader._viewer_footer.get_global_rect()) and reader._viewer_scroll.size.y > 0, "DATA reader attachment and message remain inside fixed lower panel")
			var media_id := "narrative.entertainment.media.10.v1"
			reader.show_reader_record(media_id, state.archive.record(media_id))
			await process_frame
			await process_frame
			_check_data_fixed_geometry(reader, shell, fixed_geometry, "Dedicated media reader")
			var player = reader._media_player
			var rail: Rect2 = player._rail.get_global_rect()
			var aperture: Rect2 = player._aperture.get_global_rect()
			var bar: Rect2 = player._progress.get_global_rect()
			var nav: Rect2 = reader._reader_next.get_global_rect()
			check(not reader._viewer_heading.visible and not reader._library_summary.visible and not reader._viewer_body_panel.visible, "Media removes duplicate document headings")
			check(absf(rail.size.x - player.CONTROL_RAIL_WIDTH) <= 1.0 and rail.end.x <= aperture.position.x and aperture.size.x > rail.size.x * 2.0, "Fixed left media rail leaves majority width to aperture")
			check(contents.grow(1.0).encloses(rail) and contents.grow(1.0).encloses(aperture) and aperture.end.y <= bar.position.y and bar.end.y <= nav.position.y and contents.grow(1.0).encloses(nav), "Media rail, aperture, bottom progress and reader navigation fit collapsed contents")
			check(aperture.size.y >= 120.0 and bar.size.y <= 10.0 and bar.size.x > aperture.size.x * 0.75, "Large video aperture and thin playback strip")
			for command in player._buttons.values():
				check(rail.encloses(command.get_global_rect()), "Media transport command stays within left rail")
			check(rail.encloses(player._volume_control.get_global_rect()) and rail.encloses(player._info_scroll.get_global_rect()), "Volume and actual metadata stay within left rail")
			var slider: HSlider = player._volume_control
			var volume_track: StyleBoxFlat = slider.get_theme_stylebox("slider")
			var volume_thumb := slider.get_theme_icon("grabber")
			check(volume_track.bg_color.is_equal_approx(Palettes.color(palette, "background")) and volume_track.border_color.is_equal_approx(Palettes.color(palette, "border")) and volume_track.get_minimum_size().y == 5.0 and volume_track.corner_radius_top_left == 0, "Media volume uses recessed square palette track")
			check(volume_thumb.get_size() == Vector2(9, 13) and slider.get_theme_icon("grabber_highlight").get_size() == volume_thumb.get_size() and slider.get_theme_icon("grabber_disabled").get_size() == volume_thumb.get_size() and slider.get_theme_constant("center_grabber") == 0, "Volume thumb states share compact native hit geometry")
			check(slider.min_value == 0.0 and slider.max_value == 1.0 and is_equal_approx(slider.step, 0.05), "Volume styling preserves native range and quantization")
			var initial_slider_bounds := slider.get_global_rect()
			slider.value = 1.0
			await process_frame
			check(slider.get_global_rect().is_equal_approx(initial_slider_bounds) and player._volume_label.text == "VOL 100%", "Volume percentage width does not shift slider")
			if viewport_size == Vector2(1024, 600) and palette == "amber":
				_comms_click(Vector2(slider.get_global_rect().position.x + 5.0, slider.get_global_rect().get_center().y))
				check(slider.value <= 0.10 and player._volume_label.text == "VOL %02d%%" % roundi(slider.value * 100.0), "Styled native slider remains pointer-operable")
			check(view_resources.data_volume_skins[palette]["grabber"] == volume_thumb and view_resources.data_volume_skins.size() <= Palettes.IDS.size(), "Media skin retained in bounded application pool")
			reader._toggle_reader_expanded()
			await process_frame
			await process_frame
			check(reader._media_player == player and player._aperture.size.y > aperture.size.y and reader._register_frame.get_global_rect().is_equal_approx(register), "Expanded media gains video height without changing register")
			reader._toggle_reader_expanded()
			await process_frame
			await process_frame
			_check_data_fixed_geometry(reader, shell, fixed_geometry, "Collapsed media reader")
			shell.content.remove_child(reader)
			reader.free()
			var software := DataAlignmentPage.new(palette,{},"",true)
			software.size_flags_vertical = Control.SIZE_EXPAND_FILL
			shell.content.add_child(software)
			software.refresh(state.archive.software_readings(),state.archive.revision)
			await process_frame
			await process_frame
			var body := software._software
			check(body.bank.palette == palette and workspace.encloses(body.get_global_rect()) and body.get_global_rect().encloses(body.bank.get_global_rect()) and body.get_global_rect().encloses(body._record.get_global_rect()),"Software bank and native command fit the reserved workspace")
			check(body._items.size() == 1 and body.selection() == "sample.software.v1","Narrative descriptions do not create a cassette")
			check(software._archive_header.get_global_rect().encloses(body._ram_button.get_global_rect()) and not software._workspace_buttons["SOFTWARE"].get_global_rect().intersects(body._ram_button.get_global_rect()),"Recessed RAM shortcut stays in DATA header, clear of native selectors")
			shell.content.remove_child(software)
			software.free()
	shell.queue_free()
	await process_frame

func _test_data_narrative_preview() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	app.station_session.set_physics_process(false)
	root.add_child(app)
	await process_frame
	app._dispatch(7)
	app._open_debug_view()
	app._configuration_action("test_data_narrative")
	check(app.page == "data" and app._archive_page._records.size() == 22 and app._archive_page._generated.is_empty() and app.shell.buttons[5].detail == "UNREAD 22", "Explicit narrative preview opens DATA with authored content only")
	app._archive_page.set_category("CORRESPONDENCE")
	check(app._archive_page._library.size() == 10, "Entertainment correspondence populates ten browser entries")
	await process_frame
	await process_frame
	var browser_view = app._archive_page
	var file_cell: Button = browser_view._rows[0]
	var file_art: TextureRect = file_cell.get_meta("file_art")
	var file_caption: Label = file_cell.get_meta("file_caption")
	check(file_art.size.is_equal_approx(DataAlignmentPage.FILE_ICON_SIZE) and file_art.get_global_rect().end.x < file_caption.get_global_rect().position.x and file_cell.get_global_rect().encloses(file_caption.get_global_rect()) and file_caption.text.contains("Entertainment Channels update"), "File cell contains independent icon and title lanes")
	check(file_caption.get_parent() == file_cell and file_caption.mouse_filter == Control.MOUSE_FILTER_IGNORE and file_cell.get_parent().mouse_filter == Control.MOUSE_FILTER_IGNORE and file_cell.get_theme_stylebox("normal") is StyleBoxEmpty, "Native full-cell hit target, passive title and no unselected cap")
	for category in DataAlignmentPage.FILE_ART:
		var texture: Texture2D = DataAlignmentPage.FILE_ART[category]
		var expected_size := Vector2(264, 204) if category == "SOFTWARE" else Vector2(132, 132)
		check(texture.get_size() == expected_size, "Replaceable SVG icon retains high-resolution import")
	var second_cell: Button = browser_view._rows[1]
	var first_rect: Rect2 = file_cell.get_global_rect()
	var second_rect: Rect2 = second_cell.get_global_rect()
	check(absf(second_rect.position.x - first_rect.position.x - first_rect.size.x - DataAlignmentPage.FILE_COLUMN_GAP) <= 1.0, "File hit targets use compact fixed column pitch")
	check(file_caption.size.x < file_cell.size.x and file_caption.max_lines_visible == 3 and file_caption.autowrap_mode == TextServer.AUTOWRAP_WORD_SMART and file_caption.get_theme_font_size("font_size") == 11, "Larger file caption remains bounded to three lines")
	# Test actual visible lines, not merely the requested wrap configuration.
	for i in range(10):
		var mail_caption: Label = browser_view._rows[i].get_meta("file_caption")
		var state_label: Label = browser_view._rows[i].get_meta("file_state")
		check(mail_caption.get_visible_line_count() == mini(3, mail_caption.get_line_count()) and mail_caption.get_visible_line_count() > 0 and state_label.text == "NEW" and mail_caption.get_global_rect().end.y <= state_label.get_global_rect().position.y + 1, "Wrapped file title and independent NEW lane")
	_comms_click(first_rect.get_center())
	check(browser_view.library_id == file_cell.get_meta("record_id", ""), "Icon itself selects exact record")
	_comms_click(Vector2((first_rect.end.x + second_rect.position.x) * 0.5, first_rect.get_center().y))
	check(browser_view.category == "CORRESPONDENCE" and browser_view.library_id.is_empty(), "Gap between icons is empty-space deselection")
	_comms_click(Vector2((first_rect.end.x + second_rect.position.x) * 0.5, first_rect.get_center().y))
	check(browser_view.category == "CORRESPONDENCE" and browser_view._browser.visible, "Repeated file gap click never closes binder")
	check(file_cell.tooltip_text.is_empty() and browser_view._categories["CORRESPONDENCE"].tooltip_text.is_empty() and browser_view._metadata.tooltip_text.is_empty(), "DATA does not restore floating tooltips")
	var bounds: Rect2 = browser_view._contents_frame.get_global_rect()
	check(bounds.grow(1.0).encloses(browser_view._open.get_global_rect()) and bounds.grow(1.0).encloses(browser_view._browser_scroll.get_global_rect()) and browser_view._open.get_global_rect().end.y <= app.shell.content.get_global_rect().end.y + 1.0, "File viewport and fixed footer fit contents panel")
	app._archive_page.select_record("narrative.entertainment.01.v1")
	_tap_button_signals(app._archive_page._open)
	check(app.page == "data_record" and app._archive_page._viewer_title.text == "Entertainment Channels update (1)" and app._archive_page._viewer_mode.text == "SUBJECT:", "Mail reader presents the actual subject")
	check(app._archive_page._viewer_sender.text == "SENDER: " + app.station_session.state.archive.record("narrative.entertainment.01.v1").fields.sender and app._archive_page._viewer_sender.visible, "Mail reader presents the supplied sender")
	check(app._archive_page._viewer_attachment.text == "D7C04004808.VTR" and not app._archive_page._viewer_attachment.disabled and app._archive_page._viewer_footer.visible and not app._archive_page._viewer_body.text.contains("ATTACHMENT:") and not app._archive_page._viewer_body.text.contains("SENDER:") and not app._archive_page._viewer_body.text.contains("//METADATA"), "Mail reader separates attachment, sender and message without private metadata")
	check(app._archive_page._viewer_body.text.begins_with("I cant really vouch") and app._archive_page._viewer_body.text.contains("20 payloads"), "Mail reader retains the supplied message")
	check(app._archive_page._categories.size() == 6 and app._archive_page._rows.is_empty() and app._archive_page._reader_content.get_parent() == app._archive_page._library_summary.get_parent(), "Integrated reader retains shelf, replaces browser without hidden cells")
	await process_frame
	await process_frame
	check(app._archive_page._contents_frame.get_global_rect().is_equal_approx(bounds) and bounds.grow(1.0).encloses(app._archive_page._viewer_footer.get_global_rect()), "Reader replaces same lower panel, attachment stays inside frame")
	# Production expansion is local and preserves fixed station geometry.
	var reading_page = app._archive_page
	var register_rect: Rect2 = reading_page._register_frame.get_global_rect()
	var next_id: String = reading_page._reader_adjacent(1)
	check(reading_page._reader_prev.disabled and not reading_page._reader_next.disabled, "Reader first endpoint disables PREV")
	_tap_button_signals(reading_page._reader_expand)
	await process_frame
	await process_frame
	check(app._archive_page == reading_page and reading_page.reader_expanded and not reading_page._shelf_frame.visible and reading_page._contents_frame.get_global_rect().size.y > bounds.size.y and reading_page._register_frame.get_global_rect().is_equal_approx(register_rect), "Expansion changes only right-hand reader geometry")
	_tap_button_signals(reading_page._reader_next)
	check(app._archive_page == reading_page and reading_page.viewer_id == next_id and reading_page.reader_expanded and app.station_session.state.archive.record(next_id).read and reading_page._viewer_scroll.scroll_vertical == 0, "Reader NEXT opens exact adjacent record in same expanded reader")
	_tap_button_signals(reading_page._reader_prev)
	check(app._archive_page == reading_page and reading_page.viewer_id == "narrative.entertainment.01.v1" and reading_page._reader_prev.disabled, "Reader PREV returns to exact first record without wrap")
	_tap_button_signals(reading_page._reader_expand)
	await process_frame
	await process_frame
	check(not reading_page.reader_expanded and reading_page._shelf_frame.visible and reading_page._contents_frame.get_global_rect().is_equal_approx(bounds), "Collapse restores original reader aperture")
	var before_link: Dictionary = app.station_session.state.export_state()
	var media_id: String = app.station_session.state.archive.record("narrative.entertainment.01.v1").fields.attachment_id
	_comms_click(app._archive_page._viewer_attachment.get_global_rect().get_center())
	check(app.page == "data" and app._archive_page.category == "MEDIA" and app._archive_page.library_id == media_id and app._archive_page._library.size() == 10, "Attachment hyperlink selects exact media without opening it")
	check(app.station_session.state.export_state() == before_link and not app.station_session.state.archive.record(media_id).read, "Attachment selection is presentation only")
	# Missing target in a detached snapshot cannot be linked by filename.
	var position: Dictionary = app._archive_page.position()
	var missing := DataAlignmentPage.new("amber", position, "narrative.entertainment.01.v1")
	root.add_child(missing)
	var index: Array[Dictionary] = app.station_session.state.archive.index_readings()
	var reduced: Array[Dictionary] = []
	for entry in index:
		if entry.id != media_id:
			reduced.append(entry)
	var mail: Dictionary = app.station_session.state.archive.record(missing.viewer_id)
	missing.refresh(reduced, 1, mail)
	check(missing._viewer_attachment.disabled and missing._viewer_attachment_status.text == "NOT RETAINED LOCALLY" and missing._viewer_attachment._binding.is_empty(), "Missing attachment is informational, not actionable")
	missing.refresh(index, 2, mail)
	missing._viewer_attachment.button_down.emit()
	missing.refresh(reduced, 3, mail)
	check(missing._viewer_attachment._active_press == 0 and missing._viewer_attachment.disabled, "Attachment disappearance invalidates held command")
	missing.free()
	app._archive_page.set_category("CORRESPONDENCE")
	app._archive_page.select_record("narrative.entertainment.10.v1")
	_tap_button_signals(app._archive_page._open)
	_tap_button_signals(app._archive_page._viewer_attachment)
	check(app.page == "data" and app._archive_page.category == "MEDIA" and app._archive_page.library_id == "narrative.entertainment.media.10.v1", "Last attachment resolves exact media identity")
	_tap_button_signals(app._archive_page._open)
	var unmapped_player = app._archive_page._media_player
	check(app.page == "data_record" and is_instance_valid(unmapped_player) and unmapped_player.record_id == "narrative.entertainment.media.10.v1" and unmapped_player._status == "NO PAYLOAD MAPPING" and unmapped_player._buttons.play.disabled and not unmapped_player._loaded() and unmapped_player._clock.is_stopped(), "Unmapped media inspection retains exact identity without claiming playback or allocating a decoder")
	_tap_button_signals(app._archive_page._categories["SOFTWARE"])
	check(app.page == "data" and app._archive_page.category == "SOFTWARE", "Binder click in reader opens selected collection")
	app._archive_page.select_record("narrative.sentryguns.firmware.v1")
	_tap_button_signals(app._archive_page._open)
	check(app.page == "data_record" and app._archive_page._viewer_body.text.contains("DESIGNATION: TSI-FW/04") and not app._archive_page._viewer_body.text.contains("[ai]"), "Firmware preview opens read-only flavor text without AI marker")
	app.queue_free()
	await process_frame

func _test_software_bank() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	app.station_session.set_physics_process(false)
	root.add_child(app)
	await process_frame
	app._dispatch(7)
	app._open_debug_view()
	app._configuration_action("test_software")
	await process_frame
	await process_frame
	var body = app._archive_page._software
	var archive = app.station_session.state.archive
	check(app.page == "data_software" and body.bank.counts == [12,4,2] and body.bank.slots.size() == 10,"Explicit package samples open the populated bank")
	var before: Dictionary = app.station_session.state.export_state()
	var held: Button = body._record
	held.button_down.emit()
	_tap_button_signals(body._arrows[1])
	held.button_up.emit()
	held.pressed.emit()
	check(app.page == "data_software" and body.bank.slots.size() == 2 and not body._bays[2].visible and body._arrows[1].disabled,"A held read cannot follow a new page or target a vacant slot")
	_tap_button_signals(body._bays[1])
	var exact: String = body.selection()
	_tap_button_signals(body._tabs[2])
	check(body.bank.category == 2 and body._record.visible and not body._arrows[0].visible,"Single-page tool collection has no paging commands")
	app._dispatch(0)
	app._dispatch(5)
	body = app._archive_page._software
	check(body.bank.category == 2,"Tool selection survives a subsystem switch")
	_tap_button_signals(body._tabs[0])
	check(body.selection() == exact and body.bank.page == 1 and app.station_session.state.export_state() == before,"Browsing and returning to a category preserve exact selection without a read")
	_tap_button_signals(body._record)
	check(app.page == "data_record" and app._archive_page.viewer_id == exact and archive.record(exact).read and archive.unread_count() == 19,"VIEW RECORD uses the existing archive read transition")
	app._archive_page._workspace_buttons["SOFTWARE"].pressed.emit()
	check(app._archive_page.software_selection == exact and app._archive_page._software.bank.page == 1,"Returning from the reader restores the source cassette")
	_right_click()
	check(app.page == "data" and app._archive_page.library_id == exact,"Software BACK returns to the selected archive index")
	app._archive_page._workspace_buttons["SOFTWARE"].pressed.emit()
	body = app._archive_page._software
	_tap_button_signals(body._tabs[1])
	var firmware_slot: int = -1
	for i in body.bank.slots.size():
		if body._items[body.bank.slots[i]].id == "sample.bank.dsc.v1":
			firmware_slot = i
	check(firmware_slot >= 0,"DSC retained in station bank")
	if firmware_slot >= 0:
		_tap_button_signals(body._bays[firmware_slot])
		check(body._flash.visible and body._flash.disabled and body._targets[1].visible,"Firmware requires explicit target selection")
		_tap_button_signals(body._targets[1])
		check(not body._flash.disabled,"Powered idle SAT-02 is eligible")
		var before_flash: Dictionary = app.station_session.state.export_state()
		_tap_button_signals(body._flash)
		check(body.confirming() and app.shell.buttons[9].command == "BACK" and app.station_session.state.export_state() == before_flash,"FLASH opens exact confirmation without committing")
		_right_click()
		check(app.page == "data_software" and not body.confirming() and app.station_session.state.export_state() == before_flash,"Right-click cancels in place")
		_tap_button_signals(body._flash)
		body._flash.button_down.emit()
		_tap_button_signals(body._tabs[2])
		body._flash.button_up.emit()
		body._flash.pressed.emit()
		check(not body.confirming() and app.station_session.state.export_state() == before_flash,"Held confirmation cannot flash after category change")
		_tap_button_signals(body._tabs[1])
		_tap_button_signals(body._flash)
		_tap_button_signals(body._flash)
		var firmware_index: int = body.bank.slots[firmware_slot]
		check(body.bank.levels[firmware_index] == 0.5 and body.bank.states[firmware_index] == "1/2 INSTALLED","Commit lights half the DSC lens immediately")
		check(body._firmware_rows[1].operation_state == "INITIALIZING" and body._flash.disabled,"Live POST status and duplicate protection without archive revision")
		app.station_session.advance(13.0)
		check(body._firmware_rows[1].ready and body.bank.levels[firmware_index] == 0.5,"Owner publication updates readiness independently of the archive")
		app._dispatch(0)
		app._dispatch(5)
		body = app._archive_page._software
		check(body.selection() == "sample.bank.dsc.v1" and body.bank.levels[body.bank.slots[firmware_slot]] == 0.5 and not body.confirming(),"Firmware target context and actual lamp survive workspace switch")
	_tap_button_signals(body._tabs[2])
	var decoder_slot: int = -1
	for i in body.bank.slots.size():
		if body._items[body.bank.slots[i]].id == "sample.bank.dec.v1":
			decoder_slot = i
	check(decoder_slot >= 0,"Decoder cassette present")
	if decoder_slot >= 0:
		_tap_button_signals(body._bays[decoder_slot])
		check(body._flash.text == "INSTALL" and not body._flash.disabled,"Stored tool supports explicit installation")
		await process_frame
		await process_frame
		var bay_center: Vector2 = body._bays[decoder_slot].get_global_rect().get_center()
		_comms_click(bay_center)
		_comms_click(bay_center,true)
		check(not body._decoder_open and not body._decoder.installed,"Double-click never installs a stored tool")
		_tap_button_signals(body._flash)
		check(body._flash.text == "OPEN TOOL" and body.bank.levels[body.bank.slots[decoder_slot]] == 1.0,"Installed decoder lamp reflects owner")
		_comms_click(bay_center)
		_comms_click(bay_center,true)
		check(body._decoder_open,"Double-click launches an installed decoder")
		_right_click()
		_tap_button_signals(body._flash)
		check(body._decoder_open and body._flash.disabled and body._select_input.visible and body._select_key.visible and not body._targets[0].visible,"Tool requires explicit input and key through dedicated selectors")
		var before_selection: Dictionary = archive.export_state()
		_tap_button_signals(body._select_input)
		check(body._decoder_picker == "input" and not body._flash.visible and body._targets[0].visible and app.shell.buttons[9].command == "BACK","Input selector replaces tool workspace and binds CANCEL")
		_right_click()
		check(body._decoder_open and body._decoder_picker.is_empty() and body._input_id.is_empty() and archive.export_state() == before_selection,"Cancelling picker preserves previous selection and source")
		_tap_button_signals(body._select_input)
		_tap_button_signals(body._targets[0])
		check(body._decoder_picker.is_empty() and body._input_id == "sample.decoder.traverse.v1" and body._flash.disabled,"Choosing record returns to tool without implicit key")
		_tap_button_signals(body._select_key)
		_tap_button_signals(body._keys[1])
		check(body._decoder_picker.is_empty() and not body._flash.disabled,"Key selection returns to processing view")
		_tap_button_signals(body._flash)
		check(not body._decoder.inputs[0].decoded and body._feedback.contains("REJECTED"),"Wrong key leaves record sealed")
		_tap_button_signals(body._select_key)
		_right_click()
		check(body._key_id == "survey" and body._decoder_open,"Cancel preserves selected key")
		_tap_button_signals(body._select_key)
		_tap_button_signals(body._keys[0])
		_tap_button_signals(body._flash)
		check(body._decoder.inputs[0].decoded and body._flash.disabled,"Successful decode exposes actual output")
		app._dispatch(0)
		app._dispatch(5)
		body = app._archive_page._software
		check(body._decoder_open and body._decoder_picker.is_empty() and body._input_id == "sample.decoder.traverse.v1" and body._key_id == "winter","Utility restores valid committed presentation context after subsystem switch")
		_right_click()
		check(app.page == "data_software" and not body._decoder_open,"BACK returns from tool to software inspector")
		_tap_button_signals(body._remove)
		check(body.confirming() and body._flash.text == "CONFIRM REMOVE","Removal requires review")
		_right_click()
		check(body._decoder.installed and not body.confirming(),"Cancel preserves installed tool")
		_tap_button_signals(body._remove)
		_tap_button_signals(body._flash)
		check(not body._decoder.installed and body._decoder.inputs[0].decoded and body.bank.levels[body.bank.slots[decoder_slot]] == 0.0,"Removal extinguishes lamp without deleting result")
	app.queue_free()
	await process_frame

func _test_software_transfer() -> void:
	var app = Scene.instantiate()
	# Exercise the commissioned four-radio instrument, not the legacy
	# timing fixture whose CATALOGUE control belongs to the body.
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://simulation/communications/authored_network.json"))
	app.station_session = Session.new(null, false, manifest)
	app.station_session.set_physics_process(false)
	root.add_child(app)
	await process_frame
	app._dispatch(7)
	app._open_debug_view()
	app._configuration_action("test_software")
	await process_frame
	await process_frame
	var body = app._archive_page._software
	var archive = app.station_session.state.archive
	var before: Dictionary = archive.export_state()
	_tap_button_signals(body._arrows[1])
	_tap_button_signals(body._bays[1])
	var exact: String = body.selection()
	check(body._flash.text == "STAGE UPLOAD" and body._ram_button.disabled,"Empty RAM has explicit stage action")
	_tap_button_signals(body._flash)
	check(body.bank.externally_driven() and body.bank.moving >= 0 and body._flash.disabled and not body._ram.staged,"Stage starts actual lift without lighting staged lamp")
	body.bank._process(0.25)
	var before_publish: float = body.bank.elapsed
	body.bank.present_upload(body.bank.moving,1,6,10,1)
	check(is_equal_approx(body.bank.elapsed,before_publish),"Whole-second publication preserves continuous lift pose")
	var generations: Dictionary = body.bank._draw_revisions.duplicate()
	var header_key: Array = body._header_layout_key.duplicate()
	var presentation_changes := [0]
	body.changed.connect(func() -> void: presentation_changes[0] += 1)
	var update: Dictionary = body._ram.duplicate()
	update.elapsed = 1
	body.publish_upload(update,1)
	check(presentation_changes[0] == 0 and body._header_layout_key == header_key,"Elapsed-only publication does not rebuild inspector or header")
	for frame in 5:
		body.bank._process(0.02)
	check(body.bank._draw_revisions.static == generations.static and body.bank._draw_revisions.bays == generations.bays,"Motion-only frames retain rail and all bays")
	var source_index: int = body.bank.moving
	check(body._items[source_index].id == exact and body.bank.bay_index == 1,"Lift captures exact source slot")
	_tap_button_signals(body._tabs[2])
	check(body.bank.externally_driven() and body.bank.bay_index == -1 and body._ram_button.text.contains("COPYING"),"Changing category never animates another cassette")
	_tap_button_signals(body._ram_button)
	check(body.selection() == exact and body.bank.page == 1 and body.bank.bay_index == 1,"RAM shortcut jumps to exact source and page")
	# Live COMMS/NETWORK observe the same archive copy, including while
	# the DATA workspace is absent. Staging is not a network command.
	app._dispatch(2)
	check(app.page == "communications" and app._communications._upload_status[0] == "COPYING","COMMS reports actual copying, not staged")
	# The CATALOGUE cap is a separate native control, not unused header
	# space. Validate actual local geometry and the shared cell plan.
	await process_frame
	await process_frame
	var comms = app._communications
	var header_width: float = comms._header_canvas.size.x
	var header_cells: Array[Rect2] = comms._context_header_cells(maxf(0.0,header_width-comms.CANVAS.x))
	var catalogue_rect: Rect2 = comms._controls["catalogue/open"].get_rect()
	check(header_cells.size() == 5 and header_cells[3].size.x == 146.0 and header_cells[3].end.x == header_cells[4].position.x,"UPLOAD RAM occupies its own field between EXCHANGES and DEL / DEMAND")
	check(comms.authored_radios and comms._controls["catalogue/open"].get_parent() == comms._header_canvas,"Software transfer regression exercises the authored COMMS header")
	check(header_cells[4].end.x+5.0 <= catalogue_rect.position.x and not header_cells[3].intersects(catalogue_rect),"COMMS header register clears the actual CATALOGUE cap: cells %s / cap %s" % [str(header_cells),str(catalogue_rect)])
	for logical_width in [960.0,1067.0,1440.0]:
		var cells: Array[Rect2] = comms._context_header_cells(logical_width-comms.CANVAS.x)
		check(is_equal_approx(cells[4].end.x,logical_width-121.0) and cells[3].end.x == cells[4].position.x,"COMMS upload field and catalogue reserve remain disjoint at width %s" % logical_width)
	var copying: Array = app._communications._upload_status.duplicate()
	app.station_session.advance(1.0)
	check(app._communications._upload_status == copying,"Elapsed-only copy publication leaves COMMS status unchanged")
	app._dispatch(8)
	check(app.page == "network" and app._network._upload_ram_label.text.contains("COPYING"),"NETWORK shows copying from the same owner")
	app.station_session.advance(5.0)
	check(app._network._upload_status[0] == "STAGED" and app._network._upload_status[1] == copying[1],"NETWORK shows completed copy during cassette return")
	app._dispatch(2)
	check(app._communications._upload_status[0] == "STAGED" and app._communications._upload_status[1] == copying[1],"Reentered COMMS shows exact staged identity")
	app._dispatch(5)
	body = app._archive_page._software
	check(body._ram.staged and body._ram.busy and body.bank.levels[body.bank.slots[1]] == 1.0 and body.bank.externally_driven(),"Offscreen copy completes and return resumes at actual phase")
	app.station_session.advance(4.0)
	check(not body._ram.busy and body.bank.moving == -1 and body._flash.text == "CLEAR STAGE","Parked lift exposes clear")
	_tap_button_signals(body._tabs[1])
	check(body._ram_button.text.contains("STAGED"),"Named RAM visible across categories")
	_tap_button_signals(body._ram_button)
	check(body.selection() == exact and body.bank.page == 1,"Staged source jump restores exact page")
	var held: Button = body._flash
	held.button_down.emit()
	_tap_button_signals(body._arrows[0])
	held.button_up.emit()
	held.pressed.emit()
	check(body._ram.id == exact and body._flash.text == "VIEW STAGED","Held clear cannot follow a new page")
	_tap_button_signals(body._flash)
	_tap_button_signals(body._flash)
	check(body._ram.is_empty() and archive.export_state() == before and body.bank.levels[body.bank.slots[1]] == 0.0,"Clear removes only RAM; archive unchanged")
	app._dispatch(2)
	check(app._communications._upload_status[0] == "EMPTY","Cleared RAM returns COMMS to empty")
	app._dispatch(8)
	check(app._network._upload_ram_label.text == "UPLOAD RAM / EMPTY","Cleared RAM returns NETWORK to empty")
	app._dispatch(5)
	body = app._archive_page._software
	# Trusted receipt fixture is deliberately not a commissioned live route.
	var now: int = app.station_session.state.scenario_seconds()
	var receipt := {"id":"fixture.software.receipt.v1","source":"WX-01","size":32000,"issued_at":0,"received_at":now}
	check(archive.commit_remote_receipt(receipt,now),"Commit scoped incoming software fixture")
	app._refresh_archive()
	check(body.bank.moving >= 0 and not body.bank.reading and body._items[body.bank.moving].id == receipt.id,"New committed visible package animates from drive to bank")
	var received: Dictionary = archive.export_state()
	check(archive.commit_remote_receipt(receipt,now),"Duplicate receipt accepted idempotently")
	app._refresh_archive()
	body.bank._process(body.bank.DURATION+0.1)
	check(body.bank.moving == -1 and archive.export_state() == received and body._receipt_queue.is_empty(),"Arrival animation completes without changing possession or replaying duplicates")
	app.queue_free()
	await process_frame

func _test_data_archive_interface() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	app.station_session.set_physics_process(false)
	root.add_child(app)
	await process_frame
	_press_native(KEY_F20)
	check(app.page == "data" and app._archive_page._dashboard.visible and app._archive_page._generated_open.disabled, "Empty DATA opens dashboard")
	# Both freshly instantiated workspaces must finish deferred container
	# layout before comparing their actual header and button rectangles.
	await process_frame
	await process_frame
	var archive_header: Rect2 = app._archive_page._archive_header.get_global_rect()
	var archive_selector: Rect2 = app._archive_page._workspace_buttons["ARCHIVE"].get_global_rect()
	var software_selector: Rect2 = app._archive_page._workspace_buttons["SOFTWARE"].get_global_rect()
	app._archive_page._workspace_buttons["SOFTWARE"].pressed.emit()
	await process_frame
	await process_frame
	check(app.page == "data_software" and app._archive_page._software.bank.slots.is_empty() and app._archive_page.software_selection.is_empty() and not app._archive_page._software._record.visible, "Empty software bank has no invented packages or actionable record")
	var actual_header: Rect2 = app._archive_page._archive_header.get_global_rect()
	var actual_archive: Rect2 = app._archive_page._workspace_buttons["ARCHIVE"].get_global_rect()
	var actual_software: Rect2 = app._archive_page._workspace_buttons["SOFTWARE"].get_global_rect()
	check(archive_header.size.y == DataAlignmentPage.HEADER_HEIGHT and archive_selector.size.x > 0 and software_selector.size.x > 0, "Archive header geometry is settled before comparison")
	check(actual_header.is_equal_approx(archive_header) and actual_archive.is_equal_approx(archive_selector) and actual_software.is_equal_approx(software_selector), "Software uses exact archive header and selector placement: %s vs %s / %s vs %s / %s vs %s" % [actual_header, archive_header, actual_archive, archive_selector, actual_software, software_selector])
	_right_click()
	app._dispatch(7)
	app._open_debug_view()
	app._configuration_action("test_data")
	check(app.page == "data" and app._archive_page._records.size() == 6 and app.shell.buttons[5].detail == "UNREAD 5", "Explicit samples and unread indicator")
	var before: Dictionary = app.station_session.state.export_state()
	app._archive_page.set_category("CORRESPONDENCE")
	app._archive_page.select_record("sample.correspondence.v1")
	check(app._archive_page._library.size() == 1 and app._archive_page._generated.size() == 1 and app.station_session.state.export_state() == before, "Exclusive partition and read-free selection")
	app._archive_page._open.button_down.emit()
	app._archive_page.set_category("SOFTWARE")
	app._archive_page.select_record("sample.software.v1")
	app._archive_page._open.button_up.emit()
	app._archive_page._open.pressed.emit()
	check(app.page == "data" and app.station_session.state.export_state() == before, "Held OPEN cannot read replacement record")
	app._archive_page.set_category("CORRESPONDENCE")
	app._archive_page.select_record("sample.correspondence.v1")
	_tap_button_signals(app._archive_page._open)
	check(app.page == "data_record" and app._archive_page._viewer_body.text.contains("EXAMPLE CORRESPONDENCE") and app.shell.buttons[5].detail == "UNREAD 4", "Exact integrated reader")
	check(app._archive_page._categories.size() == 6 and app._archive_page._rows.is_empty() and app.station_session.state.network.export_state() == before.network, "Reader retains shelf, no hidden browser, and reads offline")
	app._archive_page._workspace_buttons["SOFTWARE"].pressed.emit()
	check(app.page == "data_software" and app._archive_page.software_selection == "sample.software.v1" and app._archive_page._workspace_buttons["SOFTWARE"].button_pressed and not app._archive_page._workspace_buttons["ARCHIVE"].button_pressed and app._archive_page.command_slots().is_empty(), "Software identifies the retained sample without exposing installation")
	app._dispatch(0)
	app._dispatch(5)
	check(app.page == "data_software" and app._archive_page.software_selection == "sample.software.v1", "Software workspace resumes exact package")
	app._archive_page._workspace_buttons["ARCHIVE"].pressed.emit()
	check(app.page == "data_record" and app._archive_page.viewer_id == "sample.correspondence.v1", "Archive resumes reader")
	_right_click()
	check(app.page == "data" and app._archive_page.category == "CORRESPONDENCE" and app._archive_page.library_id == "sample.correspondence.v1", "BACK restores binder and record")
	_right_click()
	check(app.page == "data" and app._archive_page.category.is_empty(), "BACK closes binder to dashboard")
	# Durable generated material still uses select then OPEN; routine
	# reports alone open directly from the native row command.
	var archive = app.station_session.state.archive
	check(archive.receive_generated("fixture.durable.report", {"title": "Durable report", "category": "DOCUMENTS", "size": 1, "fields": {"Status": "TEST"}}, "TEST", 0, 0, -1, -1), "Durable generated fixture accepted")
	app._refresh_archive()
	var durable_at: int = app._archive_page._record_index("generated", "fixture.durable.report")
	var durable_row: Button = app._archive_page._generated_rows[durable_at]
	var read_state: Dictionary = app.station_session.state.export_state()
	_tap_button_signals(durable_row)
	check(app.page == "data" and app.station_session.state.export_state() == read_state, "Durable generated selection does not read")
	var routine_at: int = app._archive_page._record_index("generated", "sample.weather.live")
	var row = app._archive_page._generated_rows[routine_at]
	_tap_button_signals(row)
	check(app.page == "data_record" and app._archive_page._viewer_body.text.contains("Temperature"), "Routine generated single-click opens exact report")
	var report_reader = app._archive_page
	var durable_direction: int = -1 if report_reader._reader_adjacent(-1) == "fixture.durable.report" else 1
	_tap_button_signals(report_reader._reader_prev if durable_direction == -1 else report_reader._reader_next)
	check(app._archive_page == report_reader and report_reader.viewer_id == "fixture.durable.report" and archive.record("fixture.durable.report").read, "Generated reader steps through exact adjacent durable report")
	_tap_button_signals(report_reader._generated_rows[report_reader._record_index("generated", "sample.weather.live")])
	check(app._archive_page == report_reader and report_reader.viewer_id == "sample.weather.live", "Routine pointer command opens in the existing reader")
	app._dispatch(0)
	app._dispatch(5)
	check(app.page == "data_record" and app._archive_page.viewer_id == "sample.weather.live", "Resume generated viewer")
	app._dispatch(5)
	check(app.page == "data" and app._archive_page.category.is_empty(), "Active DATA key returns to dashboard")
	app._archive_page.select_record("sample.weather.live")
	_tap_button_signals(app._archive_page._generated_open)
	app._archive_page._workspace_buttons["SOFTWARE"].pressed.emit()
	app.station_session.state.archive.advance_to(app.station_session.state.scenario_seconds() + 600)
	app._refresh_archive()
	app._archive_page._workspace_buttons["ARCHIVE"].pressed.emit()
	check(app.page == "data" and app._archive_page.generated_id.is_empty(), "Expired remembered reader returns to valid register")
	app.queue_free()
	await process_frame

# Compare actual shared drawing inputs/visibility against a full register,
# without changing selection, pan or authoritative state.
func _check_network_edge_inventory(map: NetworkPage.NetworkMap) -> void:
	var active: Dictionary = {}
	for node in map.snapshot.nodes.values():
		if node.status == "REACHABLE":
			for edge in node.path.get("edges", []):
				active[edge] = true
	var expected: Array = []
	for id in map.snapshot.edges:
		if map._edge_visible(id, active):
			expected.append(id)
	check(map._active_edges == active and map._visible_edges == expected and map._operation_marks == map.chain_marks(), "Shared NETWORK inventory matches original ordered edge predicate")

func _check_docked_map_projection(app: Control, state: State) -> void:
	var map: NetworkPage.NetworkMap = app._remote_map
	var narrow: Dictionary = map.snapshot
	var visual_key: Array = map._visual_signature()
	var shown: Dictionary = map._shown.duplicate()
	var marks: Dictionary = map.chain_marks()
	var now := state.scenario_seconds()
	var contacts := state.satellites.contacts
	var current := contacts.timing_predictions(now)
	var earlier := contacts.timing_predictions(now - 60)
	map.refresh(state.network.readings(), current, "node", map.selection_id, earlier)
	check(map._visual_signature() == visual_key and map._shown == shown and map.chain_marks() == marks, "Docked map drawing semantics match full NETWORK register")
	_check_network_edge_inventory(map)
	map.refresh(narrow, current, "node", map.selection_id, earlier)
	check(map._visual_signature() == visual_key and not map.snapshot.has("events"), "Docked map returns to narrow projection")

func _test_remote_node_interface() -> void:
	var app = Scene.instantiate()
	var session := Session.new(TimingFixture.new(false))
	app.station_session = session
	root.add_child(app)
	await process_frame
	session.set_physics_process(false)
	var state := session.state

	app._dispatch(2)
	app._dispatch(8)
	if app.page != "network":
		check(false, "Remote fixture opens NETWORK")
		app.free()
		return
	app._network.select_item("node", "WX-01")
	var original_pan: float = app._network._map.pan
	app._network._map.background_clicked.emit()
	check(app._network.selected_id == "MERIDIAN" and is_equal_approx(app._network._map.pan, original_pan), "Background deselection returns to node overview without recentering")
	app._network.select_item("node", "WX-01")
	var before := state.export_state()
	var capture := Profiler.new()
	state.set_profiler(capture)
	app._refresh_overview()
	check(app._network._predictions == state.satellites.contacts.timing_predictions(state.scenario_seconds()), "NETWORK uses timing-only constellation")
	check(app._network._earlier_predictions == state.satellites.contacts.timing_predictions(state.scenario_seconds() - 60), "NETWORK preserves recent LOS timing")
	check(app._network.command_slots().get(6, {}).get("action") == "open_node" and app._network._command_buttons[6].visible, "Offline endpoint offers pointer OPEN")
	_comms_button(app._network._command_buttons[6])
	check(app.page == "remote_node" and app._remote_node.target == "WX-01" and app._remote_node._connection.text.contains("OFFLINE"), "OPEN reaches local offline terminal")
	if app.page != "remote_node":
		app.free()
		return
	check(state.export_state() == before and not app._remote_node._service_buttons["REPOSITORY"].visible, "Uncontacted offline node creates no request or undiscovered service")
	_comms_button(app._remote_node._service_buttons["SERVICES"])
	check(app._remote_node.service=="SERVICES" and app._remote_node._installed_empty.visible and not app._remote_node._installed_button.visible and app._remote_node.command_slots().is_empty(),"Uncontacted offline SERVICES is a local empty inventory, not remote discovery")
	check(state.export_state()==before,"Offline SERVICES navigation cannot mutate station or request traffic")
	_comms_button(app._remote_node._service_buttons["OVERVIEW"])
	app._refresh_overview()
	var expected_contacts := {}
	for contact in state.satellites.contacts.timing_predictions(state.scenario_seconds()):
		expected_contacts[contact.id] = contact
	check(app._remote_map.predictions == expected_contacts, "Docked map uses timing-only constellation")
	state.set_profiler(null)
	var scope_ids: Array = []
	for row in capture.report().scopes:
		scope_ids.append(row.scope)
	for scope in ["ui.network_page", "ui.remote_map", "ui.remote_terminal", "ui.network_predictions", "network.full_readings", "network.map_readings", "network.remote_readings"]:
		check(scope in scope_ids, "Live capture exposes " + scope)
	var remote_capture := Profiler.new()
	state.set_profiler(remote_capture)
	app._refresh_overview()
	state.set_profiler(null)
	var remote_scopes: Array = []
	for row in remote_capture.report().scopes:
		remote_scopes.append(row.scope)
	check("network.map_readings" in remote_scopes and "network.full_readings" not in remote_scopes, "Docked map never requests full NETWORK register")
	_check_docked_map_projection(app, state)
	check(state.export_state() == before, "Instrument profiling does not change station state")
	await process_frame
	await process_frame
	check(is_instance_valid(app._remote_map) and app._remote_map.selection_id == "WX-01" and app._remote_map.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Remote workspace keeps an actual read-only node map")
	check(app._remote_map.get_global_rect().end.x <= app._remote_node.get_global_rect().position.x and app._remote_map.visible_extent().x < 960.0, "Left map remains visible alongside docked terminal")
	check(app._remote_node._identity._kind == "WEATHER" and app._remote_node._overview_records.text=="0", "Known class insignia and truthful empty cache")
	check(app._remote_node._org_mark._kind == "PMO" and app._remote_node._organization.text.begins_with("DRAFT ID"), "Provisional organization mark is explicitly noncanonical")
	check(app._remote_node._tx.text == "TX 0 B" and app._remote_node._rx.text == "RX 0 B", "Offline terminal does not fabricate byte activity")
	check(not app._remote_node._capacity_limit.visible and app._remote_node._capacity_limit.text.is_empty(),"Offline terminal does not fabricate a limiting segment")
	check(app._remote_node._capacity_summary.text == "CAP --" and app._remote_node._medium_states == [0,0,0],"Offline capacity and medium indicators unknown")
	check(app._remote_node._service_buttons["OVERVIEW"].icon != null, "Service register displays palette-native icons")
	_comms_button(app._remote_node._log_button)
	check(app._remote_node.expanded_log and not app._remote_node._workspace.visible and app._remote_node.command_slots().is_empty(), "Expanded log is read-only and hides service actions")
	_comms_button(app._remote_node._log_button)
	check(not app._remote_node.expanded_log and app._remote_node._workspace.visible and state.export_state() == before, "Log collapse restores service workspace without simulation mutation")
	_right_click()
	check(app.page == "network" and app._network.selected_id == "WX-01" and is_equal_approx(app._network._map.pan, original_pan), "BACK retains map selection and pan")
	app._network._map.open_requested.emit("WX-01")
	check(app.page == "remote_node" and state.export_state() == before, "Double-click opens offline terminal without constructing routes")
	_right_click()
	check(session.state.hf_link.readings().channel == "A" and session.hf_command("rack", "NET-01").accepted and session.hf_command("connect").accepted, "Remote instrument fixture HF")
	session.advance(15.0)
	# Exercise the production terrestrial topology using the real map
	# commands, not a fixture repair or a pre-established connection.
	app._network.select_item("node", "RLY-01")
	check(app._network._snapshot.nodes.has("RLY-04") and not app._network._snapshot.edges.has("T01"), "Map shows the new relay and no retired direct edge")
	check(app._network._map.ground_point("RLY-01").y < app._network._map.ground_point("RLY-04").y, "Channel A relay occupies the unobstructed upper site")
	_comms_button(app._network._command_buttons[3])
	check(app._network.has_preview() and app._network._map.eligible_nodes.has("RLY-04") and app._network._map.eligible_nodes.has("RLY-02"), "Channel A relay can build toward both adjacent relays")
	if not app._network.has_preview():
		app.free()
		return
	for relay in ["RLY-02", "WX-01"]:
		app._network._map.selected.emit("node", relay)
	check(app._network._selection.get("path", {}).get("edges", []) == ["T05", "T03"], "Graphical construction follows the new two-hop terrestrial route")
	if app._network._selection.get("path", {}).get("edges", []) != ["T05", "T03"]:
		app.free()
		return
	_comms_button(app._network._command_buttons[4])
	for step in range(100):
		session.advance(1.0)
		if state.network.readings().nodes["WX-01"].status == "REACHABLE":
			break
	check(state.network.readings().nodes["WX-01"].status == "REACHABLE", "New ground chain establishes verified weather station access")
	# Exercise the retained animation using a fresh deterministic sample on
	# the real map. Direction, pan transforms and expiry are presentation.
	var map = app._network._map
	var epoch: int = state.scenario_seconds()
	var sample := {"interval_end": epoch + 1, "routes": [{"uplink": "HF-01", "nodes": ["RLY-01"], "edges": [], "direction": "tx", "bytes": 48}]}
	map.focus_node("RLY-01")
	map.refresh_traffic(sample)
	check(map._traffic_segments.size() == 1 and map.is_processing() and map._traffic_segments[0].a == map._point("MERIDIAN") and map._traffic_segments[0].b == map._point("RLY-01"), "TX arrows follow outbound route")
	sample.interval_end += 1
	sample.routes[0].direction = "rx"
	map.refresh_traffic(sample)
	check(map._traffic_segments.size() == 1 and map._traffic_segments[0].a == map._point("RLY-01"), "RX arrows reverse direction")
	var pool_size: int = map._traffic_glyphs.size()
	var key: Array = map._visual_key.duplicate(true)
	var segment_key: Array = map._traffic_geometry_key
	var original_segments: Array = map._traffic_segments
	var original_snapshot: Dictionary = map.snapshot
	var selection_kind: String = map.selection_kind
	var selected_id: String = map.selection_id
	var current: Array[Dictionary] = state.satellites.contacts.timing_predictions(epoch)
	var earlier: Array[Dictionary] = state.satellites.contacts.timing_predictions(epoch - 60)
	map.refresh(original_snapshot, current, "node", "MERIDIAN", earlier)
	check(is_same(segment_key, map._traffic_geometry_key) and is_same(original_segments, map._traffic_segments), "Selection-only publication retains prepared traffic segments")
	map.refresh(original_snapshot, current, selection_kind, selected_id, earlier)
	check(is_same(original_segments, map._traffic_segments), "Restored selection retains traffic geometry")
	key = map._visual_key.duplicate(true)
	var unrelated: Dictionary = original_snapshot.duplicate(true)
	unrelated.nodes["WX-01"].definition["unused_test_caption"] = "Not map-visible"
	map.refresh(unrelated, current, selection_kind, selected_id, earlier)
	check(map._visual_key == key and is_same(original_segments, map._traffic_segments), "Nonvisual directory metadata does not invalidate map or traffic")
	# Changed linked state must remove pulses regardless of map selection.
	var disconnected: Dictionary = original_snapshot.duplicate(true)
	for link in disconnected.uplinks:
		if link.id == "HF-01":
			link.linked = false
	map.refresh(disconnected, current, selection_kind, selected_id, earlier)
	check(map._traffic_segments.is_empty(), "Invalidated uplink removes observed traffic immediately")
	map.refresh(original_snapshot, current, selection_kind, selected_id, earlier)
	check(map._traffic_segments.size() == 1, "Still-fresh sample recovers valid geometry")
	var repeat_segments: Array = map._traffic_segments
	map._process(0.1)
	sample.interval_end += 1
	map.refresh_traffic(sample)
	check(is_same(repeat_segments, map._traffic_segments) and is_zero_approx(map._traffic_age), "Equal fresh interval reuses geometry and restarts phase")
	key = map._visual_key.duplicate(true)
	pool_size = map._traffic_glyphs.size()
	map._process(0.1)
	check(map._traffic_glyphs.size() == pool_size and map._visual_key == key, "Animation reuses retained glyphs and leaves static topology unchanged")
	map._process(1.0)
	check(not map.is_processing() and map._traffic_segments.is_empty(), "Traffic animation expires and idles")
	var prior_pan: float = map.pan
	map.set_pan(map.pan_limit())
	sample.interval_end += 1
	map.refresh_traffic(sample)
	check(map._traffic_segments.is_empty() and map.is_processing(), "Off-crop fresh interval retains only bounded expiry processing")
	map._process(1.0)
	map.set_pan(prior_pan)
	check(map._traffic_routes.is_empty() and map._traffic_segments.is_empty() and not map.is_processing(), "Expired off-crop observation cannot replay after pan")
	# Reset only the synthetic sample gate before continuing real gameplay.
	map._traffic_interval = epoch

	app._network.select_item("node", "WX-01")
	_comms_button(app._network._command_buttons[6])
	if app.page != "remote_node":
		check(false, "Open verified remote node")
		app.free()
		return
	check(not app._remote_node._job("DISCOVER").is_empty(), "First reachable OPEN conditionally requests service register")
	_check_docked_map_projection(app, state)
	for step in range(35):
		session.advance(1.0)
		if app._remote_node._service_buttons["REPOSITORY"].visible:
			break
	check(app._remote_node._service_buttons["REPOSITORY"].visible, "Reported repository becomes visible only after response")
	if not app._remote_node._service_buttons["REPOSITORY"].visible:
		app.free()
		return
	_comms_button(app._remote_node._service_buttons["REPOSITORY"])
	check(app._remote_node.service == "REPOSITORY" and not app._remote_node._job("INDEX").is_empty(), "First service entry requests unloaded repository")
	for step in range(35):
		session.advance(1.0)
		if not app._remote_node.selected_content.is_empty():
			break
	var id: String = app._remote_node.selected_content
	check(not id.is_empty() and not state.archive.contains(id) and app._remote_node.caption(3) == "DOWNLOAD", "Directory lists acquired descriptor without local possession")
	if id.is_empty():
		app.free()
		return
	var cached := state.export_state()
	# A held acquisition cannot survive a change of service context.
	var held: Button = app._remote_node._buttons[3]
	held.button_down.emit()
	_comms_button(app._remote_node._service_buttons["OVERVIEW"])
	_comms_button(app._remote_node._service_buttons["REPOSITORY"])
	held.button_up.emit()
	held.pressed.emit()
	check(state.export_state() == cached, "Cached service navigation cancels a held acquisition without traffic")
	_right_click()
	app._network._map.open_requested.emit("WX-01")
	check(app.page == "remote_node" and app._remote_node.service == "REPOSITORY" and state.export_state() == cached, "Reopen loaded service restores context without downloading again")
	_comms_button(app._remote_node._buttons[3])
	for step in range(30):
		session.advance(1.0)
		var job: Dictionary = app._remote_node._job("DOWNLOAD", id)
		if job.get("received", 0) > 0:
			break
	check(app._remote_node._bar.visible and app._remote_node._bar.value > 0 and app._remote_node._progress_caption.text.begins_with("DOCUMENT PAYLOAD") and not state.archive.contains(id), "Actual partial reception drives explicitly scoped document progress")
	check(app._remote_node._entry_meta[id][0].text=="ACTIVE" and app._remote_node._repository_state.text.contains("B RECEIVED"),"Repository shows selected acquisition state in aligned register")
	_check_docked_map_projection(app, state)
	var activity: Dictionary = state.network.remote_node_reading("WX-01").traffic
	check(activity.rx > 0 and app._remote_node._rx.text == "RX %d B" % activity.rx, "RX annunciator reflects actual destination byte grants")
	var log_before := state.export_state()
	_comms_button(app._remote_node._log_button)
	check(app._remote_node.expanded_log and app._remote_node._journal_rows[0][2].visible and app._remote_node._journal_rows[0][2].text.contains("REF ") and state.export_state() == log_before, "Expanded exchange console exposes retained references without traffic")
	_comms_button(app._remote_node._log_button)
	check(app._remote_node.caption(4) == "CANCEL" and state.export_state() == log_before, "Collapsing journal restores actual transfer commands")
	# The same real active-transfer snapshot is laid out in each palette
	# without extra model advancement or relying on a host display.
	var fixture_snapshot := state.network.remote_node_reading("WX-01")
	var layout_shell := Shell.new()
	root.add_child(layout_shell)
	layout_shell.size = Vector2(1024, 600)
	for palette in Palettes.IDS:
		layout_shell.apply_palette(palette)
		var instrument := preload("res://ui/remote_node_page.gd").new(palette, "WX-01", {"service": "REPOSITORY", "content": id})
		var dock := HBoxContainer.new()
		dock.size_flags_vertical = Control.SIZE_EXPAND_FILL
		layout_shell.content.add_child(dock)
		var map_space := Control.new()
		map_space.custom_minimum_size.x = 206
		dock.add_child(map_space)
		instrument.size_flags_vertical = Control.SIZE_EXPAND_FILL
		instrument.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		dock.add_child(instrument)
		instrument.refresh(fixture_snapshot, {})
		await process_frame
		await process_frame
		var workspace: Rect2 = layout_shell.content.get_global_rect()
		check(workspace.encloses(instrument._bar.get_global_rect()) and workspace.encloses(instrument._log_scroll.get_global_rect()) and workspace.encloses(instrument._buttons[4].get_global_rect()), "Remote progress, console and cancel stay within base workspace: " + palette)
		check(workspace.encloses(instrument._route_metrics.get_global_rect()) and workspace.encloses(instrument._identity.get_global_rect()) and workspace.encloses(instrument._record_info.get_global_rect()), "Docked terminal readouts fit base resolution: " + palette)
		check(not instrument._capacity_limit.is_visible_in_tree() and instrument._capacity_summary.text.begins_with("CAP"),"Repository retains compact header without repeated path diagnosis: " + palette)
		check(instrument._workspace.get_global_rect().position.x == instrument._log_panel.get_global_rect().position.x and instrument._workspace.get_global_rect().end.x == instrument._log_panel.get_global_rect().end.x,"Detail and log share exact column edges: "+palette)
		check(instrument._sidebar_panel.find_children("*","ScrollContainer",true,false).is_empty() and instrument._sidebar_panel.get_global_rect().end.y<=instrument._upload_panel.get_global_rect().position.y,"Navigation-only register sits above independent upload panel: "+palette)
		check(is_equal_approx(instrument._upload_panel.get_global_rect().end.y,instrument._log_panel.get_global_rect().end.y),"Upload and exchange log share bottom border: "+palette)
		check(workspace.encloses(instrument._capacity_summary.get_global_rect()) and workspace.encloses(instrument._medium_lamps.get_global_rect()) and instrument._title.get_global_rect().end.x <= instrument._capacity_summary.get_global_rect().position.x and instrument._medium_lamps.get_global_rect().end.x <= instrument._connection.get_global_rect().position.x,"Capacity summary and lamps fit between identity and connection state: " + palette)
		# Detached mixed-path presentation fixture, not a new route or transfer.
		var mixed: Dictionary = fixture_snapshot.duplicate(true)
		for job in mixed.jobs.values():
			if job.state == "ACTIVE":
				job.path.capacity_detail = {"rate":128,"uplink_rate":2048,"segments":[{"kind":"NATIVE","id":"VHF-01","rate":2048},{"kind":"HF","id":"TEST","from":"RLY-01","to":"RLY-02","rate":128}],"limiting":[{"kind":"HF","id":"TEST","from":"RLY-01","to":"RLY-02","rate":128}]}
				job.path.rate = 128
				job.path.uplink = "VHF-01"
		instrument.refresh(mixed,{})
		check(instrument._capacity_limit.text.contains("HF RLY-01 > RLY-02") and instrument._capacity_limit.text.contains("6.25% OF VHF-01 (2048 B/s)") and instrument._capacity_summary.text=="CAP 128 B/s" and instrument._route_metrics.text.begins_with("ACTIVE"),"Active path limiting hop and capacity, not alternate verified route: " + palette)
		check(instrument._capacity_summary.text == "CAP 128 B/s" and instrument._medium_states == [0,2,1],"Mixed route highlights HF limiter and dim VHF: " + palette)
		var lamp_plans: Array = instrument._medium_lamp_plans()
		check(lamp_plans[1].inks.face == Palettes.color(palette,"accent") and lamp_plans[2].inks.face == Palettes.color(palette,"active_bg") and lamp_plans[0].inks.face == Palettes.color(palette,"panel_alt"),"Three distinct palette-native lens levels: " + palette)
		check(not lamp_plans[1].inks.on and not lamp_plans[2].inks.on,"Capacity lamps omit alarm markers: " + palette)
		var tied := {"capacity_detail":{"rate":512,"segments":[{"kind":"NATIVE","id":"SAT-LR"},{"kind":"X-LINK"},{"kind":"VHF"}],"limiting":[{"kind":"X-LINK"},{"kind":"VHF"}]}}
		instrument._sync_capacity_summary(tied)
		check(instrument._medium_states == [2,0,2],"Satellite crosslink and VHF tied limits both bright: " + palette)
		instrument._sync_capacity_summary({"capacity_detail":{"rate":2048,"segments":[{"kind":"NATIVE","id":"VHF-01"}],"limiting":[{"kind":"NATIVE","id":"VHF-01"}]}})
		check(instrument._medium_states == [0,0,2],"Direct VHF route highlights native medium: " + palette)
		instrument.refresh(fixture_snapshot,{})
		instrument.select_service("OVERVIEW")
		await process_frame
		await process_frame
		check(instrument._capacity_limit.is_visible_in_tree() and instrument._overview_route_heading.text=="ACTIVE TRANSMISSION PATH" and instrument._route.text.begins_with("MERIDIAN") and instrument._cache_summary.is_visible_in_tree(),"Overview owns route diagnosis and cache evidence: "+palette)
		for extent in [Vector2(1366,768),Vector2(2560,1440),Vector2(1024,600)]:
			layout_shell.size = extent
			await process_frame
			await process_frame
			var usable_bounds := Rect2(layout_shell.get_global_rect().position+Vector2(16,16),layout_shell.size-Vector2(54,16+Shell.WORKSPACE_BOTTOM))
			check(usable_bounds.encloses(instrument.get_global_rect()) and usable_bounds.encloses(instrument._upload_panel.get_global_rect()) and usable_bounds.encloses(instrument._log_panel.get_global_rect()) and usable_bounds.encloses(instrument._notice.get_global_rect()),"Revised terminal fits actual shell at %s / %s" % [extent,palette])
			check(is_equal_approx(instrument._upload_panel.get_global_rect().end.y,instrument._log_panel.get_global_rect().end.y),"Upload and exchange log retain bottom alignment at %s / %s" % [extent,palette])
		# Exercise the exact journal cells, not merely the enclosing scroll
		# rectangle. Five collapsed events must fit without overlapping the
		# scrollbar; a full expanded journal must retain the same gutter.
		var journal_fixture: Dictionary = fixture_snapshot.duplicate(true)
		var sample_event: Dictionary = journal_fixture.events[0].duplicate(true)
		journal_fixture.events = []
		for i in range(5):
			var event: Dictionary = sample_event.duplicate(true)
			event.time = 72*3600+18*60+i
			event.action = "DISCONNECT"
			event.outcome = "INSUFFICIENT WINDOW"
			event.uplink = "SAT-LR"
			journal_fixture.events.append(event)
		instrument.refresh(journal_fixture,{})
		await process_frame
		await process_frame
		var journal_view: Rect2 = instrument._log_scroll.get_global_rect()
		var journal_bar: VScrollBar = instrument._log_scroll.get_v_scroll_bar()
		var journal_right: float = minf(journal_view.end.x-4.0,journal_bar.get_global_rect().position.x-2.0) if journal_bar.visible else journal_view.end.x-4.0
		for cell in instrument._journal_heading.get_children():
			check(journal_view.encloses(cell.get_global_rect()) and cell.get_global_rect().end.x<=journal_right,"Compact journal heading fits clear of scrollbar: "+palette)
		for i in range(5):
			for cell in instrument._journal_rows[i][1]:
				check(journal_view.encloses(cell.get_global_rect()) and cell.get_global_rect().end.x<=journal_right,"All five compact journal rows fit clear of scrollbar: "+palette)
		instrument.toggle_log()
		journal_fixture = journal_fixture.duplicate(true)
		for i in range(19):
			journal_fixture.events.append(sample_event.duplicate(true))
		instrument.refresh(journal_fixture,{})
		await process_frame
		await process_frame
		journal_view = instrument._log_scroll.get_global_rect()
		journal_right = minf(journal_view.end.x-4.0,journal_bar.get_global_rect().position.x-2.0) if journal_bar.visible else journal_view.end.x-4.0
		check(journal_bar.visible,"Expanded full journal exercises scrollbar clearance: "+palette)
		for entry in instrument._journal_rows:
			for cell in entry[1]:
				check(cell.get_global_rect().position.x>=journal_view.position.x and cell.get_global_rect().end.x<=journal_right,"Expanded journal cells stay horizontally within viewport: "+palette)
			check(entry[2].get_global_rect().end.x<=journal_right,"Expanded reference detail stays clear of scrollbar: "+palette)
		instrument.toggle_log()
		instrument.refresh(fixture_snapshot,{})
		await process_frame
		await process_frame
		# Detached presentation fixture: a STATUS report may be absent,
		# current or stale independently of the connection and directory.
		var status_fixture: Dictionary = fixture_snapshot.duplicate(true)
		status_fixture.node.report = {}
		status_fixture.node.equipment_observation = {"quality": "UNKNOWN", "report": {}}
		instrument.refresh(status_fixture, {})
		instrument.select_service("STATUS")
		check(instrument._status_tiles.visible and instrument._status_values["SAT TERMINALS"].text == "--", "Unknown STATUS leaves equipment readings blank: " + palette)
		status_fixture = status_fixture.duplicate(true)
		status_fixture.node.report = {"received_at": state.scenario_seconds(), "text": "FIXTURE STATUS", "equipment": {"functioning_sat_terminals": 0, "forwarding": false}}
		status_fixture.node.equipment_observation = {"quality": "CURRENT", "report": status_fixture.node.report.duplicate(true)}
		instrument.refresh(status_fixture, {})
		check(instrument._status_values["SAT TERMINALS"].text == "0 / 1" and instrument._status_values["FORWARDING"].text == "DISABLED", "Status tiles display received equipment rather than installation defaults: " + palette)
		check(instrument._status_provenance.text.contains("RX T+") and not instrument._details.text.contains("FIXTURE STATUS") and not instrument._bar.visible,"Status provenance and tiles replace duplicated raw report; unrelated download bar hidden: "+palette)
		check(instrument._journal_rows.size()==24 and instrument._journal_heading.visible,"Bounded aligned journal row pool is retained: "+palette)
		status_fixture = status_fixture.duplicate(true)
		status_fixture.node.equipment_observation.quality = "STALE"
		instrument.refresh(status_fixture, {})
		check(instrument._details.text.begins_with("STALE") and instrument._status_values["SAT TERMINALS"].text == "0 / 1", "Stale STATUS retains its reported values and quality: " + palette)
		layout_shell.content.remove_child(dock)
		dock.free()
	layout_shell.free()
	check(session.hf_command("disconnect").accepted and app._remote_node._connection.text.contains("OFFLINE"), "Loss of route keeps terminal open and visibly offline")
	check(not app._remote_node._capacity_limit.visible and app._remote_node._capacity_limit.text.is_empty(),"Loss of path clears previous limiting hop")
	check(app._remote_node._capacity_summary.text == "CAP --" and app._remote_node._medium_states == [0,0,0],"Loss of path clears capacity header")
	_check_docked_map_projection(app, state)
	check(app._remote_node._entry_buttons.has(id) and app._remote_node.caption(3).is_empty() and app._remote_node.caption(4) == "CANCEL", "Offline directory and partial transfer retained")
	var offline := state.export_state()
	_comms_button(app._remote_node._service_buttons["OVERVIEW"])
	_comms_button(app._remote_node._service_buttons["REPOSITORY"])
	check(state.export_state() == offline, "Cached offline browsing generates no network exchanges")
	app._dispatch(0)
	app._dispatch(2)
	check(app.page == "remote_node" and app._remote_node.service == "REPOSITORY" and app._remote_node.selected_content == id and state.export_state() == offline, "Remember COMMS remote workspace across subsystem switches")
	check(session.hf_command("connect").accepted, "Remote fixture reconnect")
	for step in range(80):
		session.advance(1.0)
		if app._remote_node.caption(3) == "RESUME":
			break
	check(app._remote_node.caption(3) == "RESUME", "Reconnected terminal offers explicit resume")
	if app._remote_node.caption(3) != "RESUME":
		app.free()
		return
	_comms_button(app._remote_node._buttons[3])
	var resumed_job: Dictionary = app._remote_node._job("DOWNLOAD", id)
	var resumed_ok: bool = resumed_job.get("state") in ["ACTIVE", "QUEUED"]
	check(resumed_ok, "Pointer RESUME accepts the retained job: " + app._remote_node._notice.text)
	if not resumed_ok:
		app.free()
		return
	app._dispatch(0)
	check(app.page == "home" and not is_instance_valid(app._remote_node) and not session.is_config_paused(), "Remote instrument closes without pausing station")
	# The nominal HF bottleneck is 48 B/s, not the 80 B/s terrestrial
	# edge. Remaining content plus header takes ~171 seconds; TX,
	# round-trip propagation and a preceding VERIFY can exceed 180.
	# Bound the test with a modest scheduling margin, and exit as soon
	# as the actual receipt commits. Do not change simulated time/rate.
	for step in range(240):
		session.advance(1.0)
		if state.archive.contains(id):
			break
		var retained: Dictionary = state.network.remote_services.jobs.get(resumed_job.id, {})
		if retained.get("state") == "INTERRUPTED":
			break
	var completed: bool = state.archive.contains(id)
	if not completed:
		var evidence := state.network.remote_node_reading("WX-01")
		check(false, "Acquisition completes while remote instrument is closed: jobs=%s; events=%s; HF=%s" % [str(evidence.jobs), str(evidence.events), str(state.hf_link.readings())])
		app.free()
		return
	check(not state.network.remote_services.jobs.has(resumed_job.id), "Background receipt retires the exact resumed job")
	app._dispatch(2)
	check(app.page == "remote_node" and app._remote_node.caption(3) == "VIEW LOCAL", "Completed document exposes exact local viewer shortcut")
	if app.page != "remote_node" or app._remote_node.caption(3) != "VIEW LOCAL":
		app.free()
		return
	session.hf_command("disconnect")
	var network_before := state.network.export_state()
	_comms_button(app._remote_node._buttons[3])
	check(app.page == "data_record" and app._archive_page.viewer_id == id and state.archive.record(id).read and state.network.export_state() == network_before, "VIEW LOCAL opens exact offline DATA record without network traffic")
	_right_click()
	check(app.page == "data", "DATA reader BACK follows its own hierarchy")
	app.free()
	await process_frame


# Source raster parity is independent of headless GPU texture readback.
# Exact geometry and alpha are preserved within rasterizer rounding.
func _check_network_mask_atlas() -> void:
	var cls = NetworkPage.NetworkMap
	check(cls.GROUND_MASK_ATLAS.get_size()==cls.GROUND_MASK_SIZE,"NETWORK atlas keeps approved 3x import scale")
	var atlas := Image.new()
	var path := "res://assets/illustrations/network_"
	var ok := atlas.load_svg_from_string(FileAccess.get_file_as_string(path+"ground_masks.svg"),3.0)==OK
	check(ok and atlas.get_size()==Vector2i(cls.GROUND_MASK_SIZE),"NETWORK atlas source loads at actual mask resolution")
	if not ok:
		return
	atlas.convert(Image.FORMAT_RGBA8)
	var sources := []
	for kind in cls.GROUND_MASK_ORDER:
		var name: String = "sat_modifier" if kind=="SAT" else kind.to_lower()
		for backing in [false,true]:
			var source: Rect2 = cls.ground_mask_source(kind,backing)
			var region := Rect2i(source)
			var original := Image.new()
			var suffix: String = "_backing" if backing else ""
			var loaded := original.load_svg_from_string(FileAccess.get_file_as_string(path+name+suffix+".svg"),3.0)==OK
			check(loaded and original.get_size()==region.size and Rect2i(Vector2i.ZERO,atlas.get_size()).encloses(region),"NETWORK mask source bounds "+name+suffix)
			if not loaded or original.get_size()!=region.size:
				continue
			for earlier in sources:
				check(not region.grow(2).intersects(earlier.grow(2)),"NETWORK mask atlas maintains isolated padded tiles")
			sources.append(region)
			original.convert(Image.FORMAT_RGBA8)
			var before := original.get_data()
			var packed := atlas.get_region(region).get_data()
			var alpha_error := 0
			for at in range(3,before.size(),4):
				alpha_error = maxi(alpha_error,absi(int(before[at])-int(packed[at])))
			check(alpha_error<=2,"NETWORK source mask raster parity "+name+suffix+" / max alpha error "+str(alpha_error))
	var plans := [{"id":"A","bounds":Rect2(0,0,20,20)},{"id":"B","bounds":Rect2(40,0,20,20)},{"id":"C","bounds":Rect2(15,0,20,20)},{"id":"D","bounds":Rect2(70,0,20,20)}]
	var runs: Array = cls.disjoint_mark_runs(plans)
	check(runs.size()==2 and runs[0]==plans.slice(0,2) and runs[1]==plans.slice(2),"NETWORK grouping preserves contiguous painter order across overlap")
	var touching: Array = cls.disjoint_mark_runs([{"bounds":Rect2(0,0,20,20)},{"bounds":Rect2(20,0,20,20)}])
	check(touching.size()==2,"Touching paint envelopes are conservative grouping barriers")

# Reconstruct the original painter's ordered endpoints independently of
# the new chunk plan, including reverse and truncated final HF dashes.
func _check_network_line_chunks(key: Array,chunks: Array) -> void:
	var expected: Array = []
	for i in range(1,key.size()):
		var record: Array = key[i][0]
		var width: float = key[i][1]
		var a: Vector2 = record[0]
		var b: Vector2 = record[1]
		if record[2]=="HF":
			var length := a.distance_to(b)
			if length<0.1:
				continue
			var direction := (b-a)/length
			var offset := 0.0
			while offset<length:
				expected.append([record[2],record[3],width,a+direction*offset,a+direction*minf(length,offset+7.0)])
				offset+=14.0
		else:
			expected.append([record[2],record[3],width,a,b])
	var actual: Array = []
	for chunk in chunks:
		var whole_solid: bool = chunk.commands.size()==1 and chunk.commands[0][0]!="HF" and chunk.commands[0][3].size()==2
		check(float(chunk.hi)-float(chunk.lo)<=NetworkPage.NetworkMap.GROUND_LINE_CHUNK_SPAN+0.001 or whole_solid,"Retained stroke run has tight bounds or one unsplit solid")
		for command in chunk.commands:
			var points: Array = command[3]
			check(points.size()%2==0 and (command[0]=="HF" or points.size()==2),"Stroke run contains whole native segments")
			for at in range(0,points.size(),2):
				actual.append([command[0],command[1],command[2],points[at],points[at+1]])
	check(actual==expected,"Retained chunks preserve exact previous stroke order, tint, weight and dash endpoints")

func _test_authored_playable_map() -> void:
	_check_network_mask_atlas()
	var stroke_fixture: Array = ["amber",[[Vector2(7,22),Vector2(376,48),"HF","border"],1.2],[[Vector2(370,50),Vector2(4,70),"HF","muted"],1.0],[[Vector2(1,90),Vector2(360,80),"VHF","border"],1.2],[[Vector2(10,25),Vector2(12,26),"HF","muted"],1.0]]
	var chunk_fixture := NetworkPage.NetworkMap.line_chunk_plan(stroke_fixture)
	check(chunk_fixture.size()>3,"Long and reverse dashed records split at whole dash boundaries")
	_check_network_line_chunks(stroke_fixture,chunk_fixture)
	var app = Scene.instantiate()
	root.add_child(app)
	await process_frame
	app.station_session.set_physics_process(false)
	var state = app.station_session.state
	check(state.external_world.has_authored_manifest() and state.vhf_link != null, "Default application commissions authored scenario")
	app.page = "network"
	app._render()
	await process_frame
	await process_frame
	var map = app._network._map
	var snapshot: Dictionary = map.snapshot
	check(snapshot.get("authored_layout", false), "Authored map presentation selected")
	var icon_classes := ["RELAY", "GATEWAY", "WEATHER", "OBSERVATORY", "RESEARCH", "LOGISTICS", "CONTROL", "MILITARY", "REPOSITORY"]
	check(NetworkPage.NetworkMap.GROUND_ICONS.size() == icon_classes.size(), "Approved ground icon class inventory")
	for kind in icon_classes:
		var pair: Array = NetworkPage.NetworkMap.GROUND_ICONS.get(kind, [])
		check(pair.size() == 2, "Foreground and backing for " + kind)
		for texture in pair:
			check(texture is Texture2D and texture.get_size() == Vector2(120,120), "Imported ground icon dimensions " + kind)
		check(not NetworkPage.NetworkMap._has_sat_icon({"kind": kind, "dishes": 0}), "No satellite mark without installed dishes " + kind)
		check(NetworkPage.NetworkMap._has_sat_icon({"kind": kind, "dishes": 1}) == (kind != "RELAY"), "Installed SAT capability eligibility " + kind)
		var expected_rotation := NetworkPage.NetworkMap.FACILITY_SAT_ROTATION if kind in ["RESEARCH", "LOGISTICS"] else 0.0
		check(is_equal_approx(NetworkPage.NetworkMap._sat_icon_rotation(kind), expected_rotation), "SAT modifier rotation " + kind)
	check(NetworkPage.NetworkMap.SAT_ICON.get_size() == Vector2(192,192) and NetworkPage.NetworkMap.SAT_BACKING.get_size() == Vector2(192,192), "Imported satellite modifier dimensions")
	check(not NetworkPage.NetworkMap._has_sat_icon({"kind": "ORBITAL", "dishes": 1}), "No ground SAT capability mark on orbital contact")
	check(NetworkPage.NetworkMap.MERIDIAN_ICON.get_size() == Vector2(120,120) and NetworkPage.NetworkMap.MERIDIAN_BACKING.get_size() == Vector2(120,120), "Imported C4 Meridian artwork dimensions")
	check(map._station_rect().size == Vector2(44,44) and map._station_rect().get_center() == map.ground_point("MERIDIAN") and map._point("MERIDIAN") == map.ground_point("MERIDIAN"), "C4 Meridian centered on original anchor")
	check(map._hit_glyphs.get("MERIDIAN", Rect2()) == map._station_rect(), "C4 Meridian uses matching glyph hit rectangle")
	var meridian_label: Rect2 = map._backed_ground_label_rect(map.ground_point("MERIDIAN"), NetworkPage.NetworkMap.GROUND_LABEL_TOP, "MERIDIAN", 13)
	check(map._hit_labels.get("node/MERIDIAN", Rect2()) == meridian_label and meridian_label.position.y > map._station_rect().end.y, "C4 Meridian label hit rectangle matches centered backed identification")
	check({"kind": "node", "id": "MERIDIAN"} in map.hit_candidates(meridian_label.get_center()), "Meridian remains selectable by backed identification")
	var known: Dictionary = state.external_world.known_directory(state.known_orbits)
	check(snapshot.nodes.size() == known.nodes.size() and snapshot.edges.size() == known.edges.size(), "Map uses complete known directory")
	for id in snapshot.nodes:
		var definition: Dictionary = snapshot.nodes[id].definition
		if definition.kind != "ORBITAL":
			check(map.ground_anchor(id) == definition.ground_anchor, "Canonical V09 authored anchor " + id)
		elif definition.get("orbit_class", "") == "HEO":
			var center: Vector2 = map._point(id)
			check(is_equal_approx(center.y,26.0) and center.y+21.0<55.0, "HEO marker and caption fit centered upper band " + id)
	for id in snapshot.monitoring_posts:
		var post: Dictionary = snapshot.monitoring_posts[id]
		check(snapshot.nodes.has(post.parent) and not post.has("online") and not snapshot.nodes.has(id) and not map._hit_nodes.has(id), "Static known noninteractive post")
	check(snapshot.native_candidates == state.external_world.known_local_links(), "Known native compatibility is not a bound session")
	# Pure panning moves the retained full-panorama background lines,
	# including when the crop crosses installation/edge boundaries.
	check(not map._retained_ground_ids.is_empty(), "Authored idle ground linework retained")
	check(map._ground_lines_layer.show_behind_parent and map._ground_lines_layer.get_index() > map._backdrop_layer.get_index(), "Retained ground lines above terrain and below contextual routes")
	var line_key: Array = map._ground_lines_key
	var retained_count: int = map._retained_ground_ids.size()
	var draws := {"lines": 0, "ground": 0, "terrain": 0, "backdrop": 0, "routes": 0}
	map._ground_lines_layer.draw.connect(func(): draws.lines += 1)
	map._ground_layer.draw.connect(func(): draws.ground += 1)
	map._terrain_layer.draw.connect(func(): draws.terrain += 1)
	map._backdrop_layer.draw.connect(func(): draws.backdrop += 1)
	map.draw.connect(func(): draws.routes += 1)
	var ground_key: Array = map._ground_key
	var terrain_key: Array = map._terrain_key
	var backdrop_key: Array = map._backdrop_key
	var no_dynamic: bool = map._dynamic_edge_ids.is_empty() and not map._has_dynamic_uplinks
	var region_draws := {"count": 0}
	var region_keys: Array = [map._line_region_keys.duplicate(),map._post_region_keys.duplicate(),map._mark_region_keys.duplicate()]
	var line_count := 0
	var mark_count := 0
	var post_count := 0
	var populated_marks := 0
	for key in map._line_region_keys:
		line_count += maxi(0,key.size()-1)
	for key in map._mark_region_keys:
		mark_count += maxi(0,key.size()-1)
		if key.size() > 1:
			populated_marks += 1
	for key in map._post_region_keys:
		post_count += maxi(0,key.size()-1)
	check(line_count == retained_count + map._retained_native_lines.size(), "Each background link assigned exactly once")
	check(mark_count == 1 + known.nodes.size() - 22 and populated_marks > 1, "Known ground marks split into spatial CanvasItems")
	var grouped_count := 0
	for key in map._mark_region_keys:
		var plans: Array = []
		for record in key.slice(1):
			plans.append(map._authored_mark_plan(record))
		for run in NetworkPage.NetworkMap.disjoint_mark_runs(plans):
			grouped_count += run.size()
	check(grouped_count==mark_count,"Grouped painter preserves every commissioned ground mark exactly once")
	check(post_count == snapshot.monitoring_posts.size(), "Each known post assigned exactly once")
	var chunk_plans: Array = map._line_chunk_plans.duplicate()
	var chunk_layers: Array = []
	for i in range(map._line_region_keys.size()):
		_check_network_line_chunks(map._line_region_keys[i],map._line_chunk_plans[i])
		check(map._line_chunk_layers[i].size()==map._line_chunk_plans[i].size(),"One retained CanvasItem per ordered stroke run")
		for layer in map._line_chunk_layers[i]:
			chunk_layers.append(layer)
			check(layer.get_parent()==map._line_regions[i],"Stroke run inherits original region transform and order")
			layer.draw.connect(func(): region_draws.count += 1)
	for layer in map._line_regions + map._post_regions + map._mark_regions:
		layer.draw.connect(func(): region_draws.count += 1)
	var populated_line_regions := 0
	for key in map._line_region_keys:
		if key.size()>1:
			populated_line_regions += 1
	check(chunk_layers.size()>populated_line_regions,"Commissioned routes subdivide broad midpoint bounds")

	for x in [0.0, 480.0, 800.0, 1200.0, 1600.0, 2400.0, 3840.0, 1114.0]:
		map.set_pan(x)
		await process_frame
		check(is_same(line_key,map._ground_lines_key) and map._retained_ground_ids.size() == retained_count, "Pan does not rebuild known ground lines")
		check(is_equal_approx(map._ground_lines_layer.position.x, map._ground_layer.position.x), "Retained lines follow installation transform")
	check(draws.lines == 0, "Pure pan submits no retained ground line draw commands")
	check(region_draws.count == 0 and [map._line_region_keys,map._post_region_keys,map._mark_region_keys] == region_keys, "Pan preserves regional draw lists and content keys")
	check(map._line_chunk_plans==chunk_plans,"Pure pan preserves exact retained stroke runs without re-tessellation")
	check(draws.ground == 0 and draws.terrain == 0 and draws.backdrop == 0, "Pure pan retains terrain, captions and ground marks")
	check(is_same(ground_key,map._ground_key) and is_same(terrain_key,map._terrain_key) and is_same(backdrop_key,map._backdrop_key), "Authored pan keeps exact retained keys across crop boundaries")
	if no_dynamic:
		check(draws.routes == 0, "Idle authored pan does not redraw empty contextual layer")
	check(map._terrain_layer.position == map._ground_layer.position, "Terrain follows authored ground transform")
	var edge_id: String = map._retained_ground_ids.keys()[0]
	var edge: Dictionary = snapshot.edges[edge_id]
	var now: int = state.scenario_seconds()
	var current: Array[Dictionary] = state.satellites.contacts.timing_predictions(now)
	var earlier: Array[Dictionary] = state.satellites.contacts.timing_predictions(now - 60)
	map.refresh(snapshot, current, "node", edge.a, earlier)
	check(not map._retained_ground_ids.has(edge_id), "Selected installation moves contextual connection to live pass")
	map.refresh(snapshot, current, "node", "MERIDIAN", earlier)
	check(map._ground_lines_key == line_key and map._retained_ground_ids.has(edge_id), "Returning to overview recovers retained linework")

	# Use a detached deterministic reading for display lifetime/transform
	# tests. The projection itself is independently checked in leo smoke.
	check(map._coverage_key.is_empty(), "Unselected satellites draw no footprint")
	var coverage_snapshot := snapshot.duplicate(true)
	var leo := "LEO-001"
	var spans: Array[Dictionary] = [{"left": 960.0,"right": 1920.0,"direction": 1}]
	coverage_snapshot.leo_coverage = {leo: spans}
	map.show_all_satellites = true
	map.refresh(coverage_snapshot,current,"node","MERIDIAN",earlier)
	check(map._coverage_key.is_empty(), "ALL SAT does not enable coverage")
	map.refresh(coverage_snapshot,current,"node",leo,earlier)
	check(map._coverage_key.size() == 3 and map._coverage_key[1] == leo and map._coverage_key[2] == spans, "Selected known LEO footprint")
	check(NetworkPage.NetworkMap.coverage_bounds(spans[0])==Vector2(960,1920) and NetworkPage.NetworkMap.GROUND_TOP==127.5,"V09 coverage uses the canonical horizontal datum and new horizon")
	check(map.ground_anchor("MERIDIAN")==Vector2(1344,318),"V09 exact Meridian artwork anchor")
	check(map._coverage_layer.show_behind_parent and map._coverage_layer.get_index() > map._backdrop_layer.get_index() and map._coverage_layer.get_index() < map._ground_lines_layer.get_index(), "Coverage above terrain below connections and glyphs")
	await process_frame
	await process_frame
	var coverage_key: Array = map._coverage_key
	var coverage_draws := {"count": 0}
	map._coverage_layer.draw.connect(func(): coverage_draws.count += 1)
	map.set_pan(800.0)
	await process_frame
	await process_frame
	check(is_same(coverage_key,map._coverage_key) and coverage_draws.count == 0 and map._coverage_layer.position == map._ground_lines_layer.position, "Pan translates coverage without regenerating")
	map.size = map.size + Vector2(0,5)
	check(map._coverage_layer.scale == map._ground_lines_layer.scale, "Resize preserves coverage transform")
	var moved := coverage_snapshot.duplicate(true)
	moved.leo_coverage[leo][0].left += 10.0
	moved.leo_coverage[leo][0].right += 10.0
	map.refresh(moved,current,"node",leo,earlier)
	check(map._coverage_key != coverage_key and map._coverage_key[2][0].left == 970.0, "New scenario-time projection updates only coverage geometry")
	map.refresh(moved,current,"node","HEO-001",earlier)
	check(map._coverage_key.is_empty(), "HEO has no ordinary strip")
	map.refresh(moved,current,"node",edge.a,earlier)
	check(map._coverage_key.is_empty(), "Ground selection has no strip")
	var outside := moved.duplicate(true)
	outside.leo_coverage.clear()
	map.refresh(outside,current,"node",leo,earlier)
	check(map._coverage_key.is_empty(), "Selected LEO outside region has no strip")
	var withdrawn := moved.duplicate(true)
	withdrawn.nodes.erase(leo)
	# Exercise the selection boundary without dangling synthetic edges.
	for edge_key in withdrawn.edges.keys():
		if leo in [withdrawn.edges[edge_key].a,withdrawn.edges[edge_key].b]:
			withdrawn.edges.erase(edge_key)
	map.refresh(withdrawn,current,"node",leo,earlier)
	check(map._coverage_key.is_empty(), "Unknown/withdrawn LEO cannot draw stale footprint")
	map.show_all_satellites = false
	map.refresh(snapshot,current,"node","MERIDIAN",earlier)
	var expected_predictions: Dictionary = map.predictions.duplicate(true)
	var expected_recent: Dictionary = map._recent.duplicate(true)
	var with_missing: Array[Dictionary] = current.duplicate(true)
	with_missing.push_front({})
	var earlier_with_missing: Array[Dictionary] = earlier.duplicate(true)
	earlier_with_missing.push_front({})
	map.refresh(snapshot,with_missing,"node","MERIDIAN",earlier_with_missing)
	check(map.predictions==expected_predictions and map._recent==expected_recent,"Missing local pass rows do not create or remove map predictions")
	app._network.refresh(snapshot,with_missing,earlier_with_missing)
	app._network.select_item("node",leo,false)
	check(app._network.selected_id==leo,"Orbital inspector accepts missing prediction rows")
	app._network.refresh(snapshot,current,earlier)
	app._network.select_item("node","MERIDIAN",false)

	for id in state.external_world.directory().nodes:
		if not known.nodes.has(id):
			check(not snapshot.nodes.has(id), "No hidden ground/orbital truth")
	var radio: Dictionary = state.hf_link.readings()
	app.page = "hf_link"
	app._render()
	await process_frame
	if radio.channels.size() > 1:
		var before: String = radio.channel
		_comms_button(app._hf_link._channel_button)
		check(state.hf_link.readings().channel != before and app._hf_link._choice_key.is_empty() and not app._hf_link._register.visible, "Authored HF immediate channel cycling")
		check(state.hf_link.readings().channel in radio.channels, "HF cycles known targets only")
	var hf_channel: String = state.hf_link.readings().channel
	var nav_time: int = state.scenario_seconds()
	var hf_page = app._hf_link
	check(hf_page._nav_buttons["HF-01"].disabled and not hf_page._nav_buttons["VHF-01"].disabled,"Authored HF header selects current radio and enables VHF")
	_comms_button(hf_page._rack_button)
	_comms_button(hf_page._choice_rows[0])
	check(hf_page._register.visible,"Radio navigation fixture has uncommitted preview")
	_comms_button(hf_page._nav_buttons["SAT-01"])
	check(app.page == "satellite" and app._satellite.terminal_id == "SAT-01" and state.hf_link.assigned_rack().is_empty(),"HF to SAT-01 jump discards pending rack without applying it")
	var sat_page = app._satellite
	check(sat_page._nav_buttons.has("satellite_data") and sat_page._nav_buttons.has("catalogue"),"Satellite header retains satellite-only actions")
	for i in range(4):
		var id: String = ["SAT-01","SAT-02","HF-01","VHF-01"][i]
		var expected := Rect2(632+float(i)*80,9,76,28)
		check(sat_page._nav_buttons[id].get_rect() == expected,"SAT CTRL antenna selection uses shared rightmost slots")
	_comms_button(sat_page._nav_buttons["SAT-02"])
	check(app.page == "satellite" and app._satellite.terminal_id == "SAT-02","Direct dish switch preserves selected terminal")
	_comms_button(app._satellite._nav_buttons["HF-01"])
	check(app.page == "hf_link" and app._hf_link.radio_id == "HF-01" and app._hf_link._choice_key.is_empty() and state.hf_link.readings().channel == hf_channel,"Satellite to HF restores committed radio, not preview")
	_comms_button(app._hf_link._nav_buttons["VHF-01"])
	await process_frame
	var vhf_page = app._hf_link
	check(state.scenario_seconds() == nav_time,"Antenna header navigation does not advance simulation")
	for i in range(4):
		var id: String = ["SAT-01","SAT-02","HF-01","VHF-01"][i]
		check(vhf_page._nav_buttons[id].get_rect() == Rect2(632+float(i)*80,9,76,28),"Radio antenna selector matches SAT CTRL geometry")
	check(vhf_page._nav_buttons["VHF-01"].disabled and vhf_page._nav_buttons["VHF-01"].indicator_on and not vhf_page._nav_buttons["HF-01"].disabled,"VHF current-terminal indicator and direct HF access")
	check(vhf_page.radio_id == "VHF-01" and vhf_page._headline.text.begins_with("VHF-01"), "Shared instrument renders independent VHF owner")
	var vhf_before: String = state.vhf_link.readings().channel
	_comms_button(vhf_page._channel_button)
	check(state.vhf_link.readings().channel != vhf_before and state.hf_link.readings().channel == hf_channel and vhf_page._choice_key.is_empty(), "VHF cycles independently")
	_comms_button(vhf_page._rack_button)
	_comms_button(vhf_page._choice_rows[1])
	_comms_button(vhf_page._apply)
	check(state.vhf_link.assigned_rack() == "NET-02" and state.hf_link.assigned_rack().is_empty(), "VHF assigns only its own rack")
	_comms_button(vhf_page._connect_button)
	check(state.vhf_link.active() and vhf_page._channel_button.disabled and vhf_page._rack_button.disabled, "VHF acquisition locks channel and rack")
	app.station_session.advance(3.0)
	check(state.vhf_link.is_linked() and vhf_page._query_button.disabled == false, "VHF acquisition and query readiness")
	_comms_button(vhf_page._query_button)
	app.station_session.advance(10.0)
	check(not state.vhf_link.readings().last_report.is_empty() and vhf_page._report_header.text.contains(state.vhf_link.readings().channel), "VHF received report source")
	_comms_button(vhf_page._nav_buttons["HF-01"])
	check(app.page == "hf_link" and state.vhf_link.is_linked(),"Leaving VHF through antenna selector preserves active link")
	_comms_button(app._hf_link._nav_buttons["VHF-01"])
	vhf_page = app._hf_link
	check(vhf_page._snapshot.active and vhf_page._report_header.text.contains(state.vhf_link.readings().channel),"Returning to VHF preserves active link and retained report")
	_comms_button(vhf_page._connect_button)
	check(not state.vhf_link.active() and not state.vhf_link.readings().last_report.is_empty(), "VHF drop retains report")
	vhf_page.overview_requested.emit()
	check(app.page == "communications" and app._communications_selection == "VHF-01", "VHF overview return preserves identity")
	await process_frame
	var comms = app._communications
	var received: Dictionary = state.vhf_link.readings().last_report
	var receipt_clock := Time.get_time_string_from_unix_time(Time.get_unix_time_from_datetime_string(state.SCENARIO_EPOCH) + int(received.received_at))
	check(comms._exchange_rows[0].text.contains(receipt_clock) and comms._exchange_rows[1].text == "VHF-01 / "+received.source and comms._exchange_phases[1].text == "QUERY ACK" and comms._exchange_rows[2].text == "RX %d B" % received.bytes, "Overview recovers actual query receipt and station time after off-page completion and DROP")
	check(comms._active_exchanges == 0 and comms._activity_progress == [-1.0,-1.0,-1.0], "Receipt is not live traffic")
	var satellite_view: Dictionary = state.satellites.readings(state.scenario_seconds(),false)
	var original_predictions: Array = comms._predictions.duplicate(true)
	satellite_view.predictions.push_front({})
	comms.refresh(comms._devices,{"consumers":comms._consumers.values()},state.hf_link.readings(),state.scenario_seconds(),satellite_view,state.vhf_link.readings())
	check(comms._predictions==original_predictions,"COMMS omits unavailable finite pass rows without inventing countdowns")
	comms.select_device("SAT-01")
	check(comms._sat_pass.text.contains("NO TARGET") and not comms._sat_pass.text.contains("LOCK"), "Missing target takes precedence over lock and processor")
	comms.select_device("VHF-01")
	check(comms._hf_record.text.contains(received.source) and comms._hf_activity.text == "NET-02 / AVAILABLE", "Idle receiver separates prior report and current processor")
	check(comms.authored_radios and comms._uplink_ids() == ["SAT-01","SAT-02","HF-01","VHF-01"], "Authored COMMS four native antenna sockets")
	check(comms._path_glyphs.size() == 24 and comms._controls["catalogue/open"].visible, "Four bounded traffic pools and catalogue retained")
	for terminal in comms._uplink_ids():
		for rack in ["NET-01","NET-02"]:
			var points: PackedVector2Array = comms._logical_path(terminal,rack).points
			check(points[1].y == 284.0 + float(comms.ANTENNAS.find(terminal))*5.0 and points[2].y == points[1].y and comms.AUTHORED_ROUTE_CORRIDOR.grow(-2.0).has_point(points[1]) and comms.AUTHORED_ROUTE_CORRIDOR.grow(-2.0).has_point(points[2]), "Authored independent lane stays within recessed routing face")
	var network_cap: Button = comms._controls["activity/network"]
	var traffic_fascia: Rect2 = comms.AUTHORED_TRAFFIC_FASCIA
	var traffic_screen: Rect2 = comms.AUTHORED_TRAFFIC_SCREEN
	var network_bounds := Rect2(network_cap.position,network_cap.size)
	check(traffic_fascia.encloses(network_bounds) and traffic_fascia.encloses(traffic_screen) and not network_bounds.intersects(traffic_screen) and is_equal_approx(network_bounds.get_center().x,traffic_fascia.get_center().x),"Network action sits centered on shared traffic fascia")
	check(traffic_fascia.position.y == comms._detail_frame().position.y and traffic_fascia.position.y == comms._annunciator_frame().position.y,"Shared traffic fascia top aligns with neighboring assemblies")
	for screen in [comms.AUTHORED_DETAIL_SCREEN,traffic_screen,comms.AUTHORED_ROUTE_CORRIDOR,comms._antenna_display_rect("SAT-01"),comms._rack_display_rect("NET-01")]:
		var strip: Rect2 = comms.RecessPaint.strip_rect(screen,2.0,true)
		check(screen.encloses(strip) and is_equal_approx(strip.position.x,screen.position.x+1.0) and is_equal_approx(strip.end.x,screen.position.x+4.0) and is_equal_approx(strip.position.y,screen.position.y+1.0) and is_equal_approx(strip.end.y,screen.end.y-2.0),"Deep left recess wall reaches upper lip and preserves lower highlight")
	var shallow: Rect2 = comms.RecessPaint.strip_rect(comms.FEEDBACK_FRAME,1.0)
	check(comms.FEEDBACK_FRAME.encloses(shallow) and is_equal_approx(shallow.end.x,comms.FEEDBACK_FRAME.position.x+2.0) and is_equal_approx(shallow.position.y,comms.FEEDBACK_FRAME.position.y+1.0) and is_equal_approx(shallow.size.y,comms.FEEDBACK_FRAME.size.y-2.0),"Shallow left wall reaches upper lip and preserves compact screen interior")
	for palette in ["amber","phosphor","spacecraft_blue","avionics_white"]:
		var panel: Color = Palettes.color(palette,"panel")
		var previous_shade: Color = Palettes.color(palette,"panel_alt").lerp(Palettes.color(palette,"background"),0.55)
		var fascia_ink: Color = comms.RecessPaint.fascia_ink(palette)
		var strip_ink: Color = comms.RecessPaint.strip_ink(palette)
		check(fascia_ink.get_luminance() > panel.get_luminance() and strip_ink.get_luminance() < previous_shade.get_luminance(),"COMMS fascia is subtly brighter and recess wall darker in every palette")
		if palette == "amber":
			check(fascia_ink == panel.lerp(Palettes.color(palette,"panel_alt"),0.5) and fascia_ink.s > panel.lightened(0.035).s and is_equal_approx(fascia_ink.a,1.0) and fascia_ink.get_luminance() > strip_ink.get_luminance(),"Terminal Amber uses opaque warm fascia ink instead of neutral white lift")
		else:
			check(fascia_ink == panel.lightened(0.035),"Other palettes retain accepted fascia ink")
	# The activity cap retains the original hit rectangle and tactile
	# skin; its caption alone receives the same optical offset in all modes.
	for mode in [BaseButton.DRAW_NORMAL,BaseButton.DRAW_HOVER,BaseButton.DRAW_PRESSED,BaseButton.DRAW_HOVER_PRESSED,BaseButton.DRAW_DISABLED]:
		var original: Dictionary = InstrumentDraw.compact_button_plan(Rect2(Vector2.ZERO,network_cap.size),network_cap.text,comms.palette_id,Palettes.technical_font(),network_cap.get_theme_font_size("font_size"),mode,false,false,false)
		var optical: Dictionary = network_cap.caption_plan(mode)
		check(optical.layout == original.layout and optical.inks == original.inks and is_equal_approx(float(optical.baseline),float(original.baseline)+1.0),"Activity caption has local optical centering without changing tactile geometry or state")
	var split_x: float = comms.AUTHORED_TRAFFIC_DIVIDER_X
	for label in [comms._exchange_label]+comms._exchange_rows+comms._exchange_phases:
		var bounds := Rect2(label.position,label.size)
		check(traffic_screen.encloses(bounds) and bounds.end.x < split_x,"TX/RX content stays left of the single display divider")
	for label in [comms._download_label]+comms._download_rows+comms._download_phases:
		var bounds := Rect2(label.position,label.size)
		check(traffic_screen.encloses(bounds) and bounds.position.x > split_x,"Download content stays right of the single display divider")
	var detail_screen: Rect2 = comms.AUTHORED_DETAIL_SCREEN
	check(comms._detail_frame().encloses(detail_screen),"Selected equipment screen is mounted inside its fascia")
	for control in [comms._detail_title,comms._status,comms._power,comms._hint,comms._rack_detail,comms._hf_detail,comms._sat_detail]:
		check(detail_screen.encloses(Rect2(control.position,control.size)),"Selected equipment observations remain inside display")
	for key in ["inspect","detail","equip"]:
		var cap: Button = comms._controls["register/"+key]
		var bounds := Rect2(cap.position,cap.size)
		check(comms._detail_frame().encloses(bounds) and not detail_screen.intersects(bounds),"Selected equipment native action belongs to lower fascia")
	for terminal in comms.ANTENNAS:
		var face = comms._faceplates[terminal]
		var plate: Dictionary = face.plan(Vector2.ZERO)
		check(face.integrated_fascia and plate.source[-1][0] == "hairline" and plate.source[-2][0] == "fill" and plate.source[-2][1] == comms.RecessPaint.strip_rect(plate.layout.status_face,1.0),"Antenna identity uses integrated fascia, shaded left wall and single lower status lip")
	for terminal in ["SAT-01","SAT-02"]:
		var state_area: Rect2 = comms._sat_status_area(terminal,false)
		var drive_area: Rect2 = comms._sat_status_area(terminal,true)
		var silhouette: PackedVector2Array = comms._region(terminal,"selection_region")
		var art_top := INF
		for point in silhouette:
			art_top = minf(art_top,point.y)
		check(not state_area.intersects(drive_area) and state_area.end.y+4.0 < art_top and drive_area.end.y+4.0 < art_top and comms._antenna_bay_rect(terminal).encloses(state_area) and comms._antenna_bay_rect(terminal).encloses(drive_area),"Satellite status rail clears dish silhouette and adjacent controls")
		var bay: Rect2 = comms._antenna_bay_rect(terminal)
		var display: Rect2 = comms._antenna_display_rect(terminal)
		var port: Button = comms._controls[terminal+"/port"]
		var socket := Rect2(port.position,port.size)
		check(bay.encloses(display) and display.encloses(state_area) and display.encloses(drive_area),"Satellite fascia contains recessed artwork and local status rail")
		for point in silhouette:
			check(display.grow(-3.0).has_point(point),"Satellite selectable silhouette is inside recessed face")
		check(is_equal_approx(socket.get_center().x,bay.get_center().x) and socket.get_center() == comms._routing_port(terminal) and socket.size == Vector2(18,18) and port.text in ["+","o"],"Square satellite DATA socket occupies exact center of footer")
		for key in ["off","anti","deice","target","assign","track","connect","upload","power"]:
			var cap: Button = comms._controls[terminal+"/"+key]
			check(bay.encloses(Rect2(cap.position,cap.size)) and not display.intersects(Rect2(cap.position,cap.size)),"Satellite fascia controls clear recessed display")
		var command: Button = comms._controls[terminal+"/target"]
		check(is_equal_approx(command.position.x-display.end.x,bay.end.x-command.get_rect().end.x),"Satellite command stack is centered in right fascia")
	for terminal in ["HF-01","VHF-01"]:
		var bay: Rect2 = comms._antenna_bay_rect(terminal)
		var display: Rect2 = comms._antenna_display_rect(terminal)
		var port: Button = comms._controls[terminal+"/port"]
		var socket := Rect2(port.position,port.size)
		check(comms._antenna_fascia(terminal) and bay.encloses(display),"Terrestrial radio uses common antenna fascia")
		for point in comms._region(terminal,"selection_region"):
			check(display.grow(-2.0).has_point(point),"Radio silhouette clears shell recess lip")
		check(socket.get_center() == comms._routing_port(terminal) and is_equal_approx(socket.get_center().x,bay.get_center().x) and socket.size == Vector2(18,18) and port.text in ["+","o"],"Square radio DATA socket occupies exact center of footer")
		for key in ["channel","assign","connect","query","power"]:
			var cap: Button = comms._controls[terminal+"/"+key]
			var bounds := Rect2(cap.position,cap.size)
			check(bay.encloses(bounds) and not display.intersects(bounds) and is_equal_approx(bounds.position.x-display.end.x,bay.end.x-bounds.end.x),"Radio commands centered on fascia clear recessed display")
		var link: Rect2 = comms._local_condition_rect(terminal,2,3)
		var power: Button = comms._controls[terminal+"/power"]
		check(is_equal_approx(link.get_center().x,power.get_rect().get_center().x),"Radio LINK is centered directly below power command")
	var vhf_center: Vector2 = comms._fitted_art("VHF-01").get_center()
	var left_wave: Vector2 = comms._vhf_rf_wave_origin(true)
	var right_wave: Vector2 = comms._vhf_rf_wave_origin(false)
	check(is_equal_approx((left_wave.x+right_wave.x)*0.5,vhf_center.x) and is_equal_approx(left_wave.y,right_wave.y),"VHF wave origins mirror across antenna center")
	var drop: Button = comms._controls["VHF-01/connect"]
	check(is_equal_approx(left_wave.y,drop.position.y-6.0),"VHF wave center is slightly above CONNECT/DROP, alongside array elements")
	var vhf_status: Vector2 = comms._status_point("VHF-01")
	var vhf_status_area: Rect2 = comms._local_status_area("VHF-01",vhf_status)
	check(vhf_status_area.position.y > comms._vhf_rf_area(false).end.y and comms._antenna_display_rect("VHF-01").has_point(vhf_status+Vector2(0,29)),"VHF status and stale legend remain clear below higher RF indication")
	for left_side in [true,false]:
		var vhf_rf: Rect2 = comms._vhf_rf_area(left_side)
		var vhf_wave: Vector2 = comms._vhf_rf_wave_origin(left_side)
		var caption: Rect2 = comms._vhf_rf_caption_rect(left_side)
		check(comms._antenna_display_rect("VHF-01").grow(-2.0).encloses(vhf_rf) and vhf_rf.encloses(caption),"VHF lateral RF indication is contained by recessed face")
		for point in comms._region("VHF-01","selection_region"):
			check(point.x >= vhf_rf.end.x if left_side else point.x <= vhf_rf.position.x,"VHF traffic label and wave area clear entire selectable antenna silhouette")
		# Check both arcs, including the extremes of the animated radius.
		var axis := PI if left_side else 0.0
		var half_angle: float = comms.VHF_RF_HALF_ANGLE
		for radius in [comms.VHF_RF_MIN_RADIUS,14.0,comms.VHF_RF_MAX_RADIUS]:
			for angle in [axis-half_angle,axis,axis+half_angle]:
				var wave_point := vhf_wave+Vector2(cos(angle),sin(angle))*float(radius)
				check(vhf_rf.grow(-1.0).has_point(wave_point) and wave_point.y > caption.end.y,"Mirrored VHF RF wave stays clear of face and traffic caption")
	for rack in comms.RACKS:
		var bay: Rect2 = comms._rack_bay_rect(rack)
		var display: Rect2 = comms._rack_display_rect(rack)
		var port: Button = comms._controls[rack+"/port"]
		var socket := Rect2(port.position,port.size)
		var indicators: Rect2 = comms._rack_indicator_rect(rack)
		check(bay.encloses(display) and bay.encloses(indicators) and not display.intersects(indicators),"NET fascia separates cabinet mimic and transient status screen")
		var body: PackedVector2Array = comms._region(rack,"selection_region")
		var silhouette := Rect2(body[0],Vector2.ZERO)
		for point in body:
			silhouette = silhouette.expand(point)
			check(display.grow(-2.0).has_point(point),"NET silhouette clears shell recess lip")
		check(silhouette.get_center().is_equal_approx(display.get_center()),"NET visible silhouette centered on actual recessed display, not outer bay")
		check(is_equal_approx(socket.get_center().x,comms._anchor(rack,"data_port").x),"Centered NET cabinet retains metadata DATA alignment")
		check(bay.encloses(socket) and not socket.intersects(display) and socket.get_center() == comms._routing_port(rack) and socket.size == Vector2(42,18) and port.text.begins_with("DATA "),"NET top DATA socket meets route without obscuring cabinet")
		for control in [comms._rows[rack],comms._controls[rack+"/power"],comms._rack_supply[rack]]:
			var bounds := Rect2(control.position,control.size)
			check(bay.encloses(bounds) and not display.intersects(bounds) and not indicators.intersects(bounds),"NET native stack clears recessed screens")
	check(comms._pair_canvas.get_index() > comms._equipment_root.get_index(),"Paired mode notices paint above satellite fascia")
	check(comms._result.vertical_alignment == VERTICAL_ALIGNMENT_CENTER and comms._result.clip_text,"Authored command feedback uses centered clipped single-line text")
	check(comms._reading_faces[comms._heat_labels["SAT-01"]].quiet_housing and comms._reading_faces[comms._rack_supply["NET-01"]].quiet_housing,"Authored microreadouts retain shallow native housings")
	check(comms._exchange_rows[0].get_theme_font_size("font_size") == 9 and comms._download_rows[0].get_theme_font_size("font_size") == 9,"Narrow activity registers share compact text size")
	check(comms._controls["catalogue/open"].get_parent() == comms._header_canvas and comms._header_canvas.get_rect().size.x >= comms._controls["catalogue/open"].position.x+comms._controls["catalogue/open"].size.x,"Catalogue uses independent header transform")
	check(comms._detail_frame() == Rect2(372,305,174,131) and comms._annunciator_frame() == Rect2(550,305,156,131) and not comms._activity_frame().intersects(comms.DOWNLOAD_FRAME),"Accepted lower register geometry")
	for i in range(10):
		check(comms._annunciator_cell(i).size.y == 21 and comms._annunciator_frame().encloses(comms._annunciator_cell(i)),"Authored full-height matrix")
	for terminal in comms.ANTENNAS:
		var port: Button = comms._controls[terminal+"/port"]
		var bank_count: int = 4 if terminal.begins_with("SAT") else 3
		var socket_style: StyleBoxFlat = port.get_theme_stylebox("normal")
		var hover_style: StyleBoxFlat = port.get_theme_stylebox("hover")
		check(port.get_meta("command",{}).get("action","") == "assign" and socket_style.bg_color == comms._ink("panel_alt") and hover_style.bg_color == comms._ink("active_bg") and hover_style.border_color == comms._ink("accent"),"Antenna DATA is a native assignment action with distinct raised and hover states")
		var footer: Rect2 = comms._antenna_footer_rect(terminal)
		var socket := Rect2(port.position,port.size)
		var mark = port.get_node("SocketMark")
		var mark_bounds: Rect2 = mark.mark_bounds()
		check(footer.encloses(socket) and socket.get_center().is_equal_approx(footer.get_center()),"Antenna DATA socket shares geometric footer center")
		check(mark.mouse_filter == Control.MOUSE_FILTER_IGNORE and mark_bounds.get_center().is_equal_approx(port.size*0.5) and mark._key[0] == port.text and port.get_theme_color("font_color") == Color.TRANSPARENT,"Socket symbol is centered independently of native text metrics and does not intercept input")
		for i in range(bank_count):
			var lamp: Rect2 = comms._local_condition_rect(terminal,i,bank_count)
			check(footer.encloses(lamp) and is_equal_approx(lamp.get_center().y,footer.get_center().y) and not lamp.intersects(socket) and not lamp.intersects(comms._fitted_art(terminal)),"Local bank vertically centered in shared footer and clears artwork and socket")
	comms.refresh_network({"pending":[{"uplink":"VHF-01","target":"RLY-01","kind":"DOWNLOAD","phase":"RX","bytes":20,"total":40}]})
	check(comms._download_rows[0].text.contains("RLY-01") and comms._download_progress[0] == 0.5 and comms._active_exchanges == 1 and comms._exchange_rows[0].text.contains(receipt_clock),"Active download leaves the completed TX/RX receipt intact")
	comms.refresh_network({"pending":[]})
	check(comms._download_progress[0] < 0 and comms._download_rows[0].text == "NO ACTIVE JOB","Download clears when no pending transaction")
	var last_job := {"uplink":"HF-01","target":"WX-01","action":"DOWNLOAD","outcome":"RECEIVED","time":state.scenario_seconds()}
	comms.refresh_network({"pending":[],"last_download":last_job})
	check(comms._download_rows[1].text == "HF-01 / WX-01" and comms._download_phases[1].text == "DOWNLOAD RECEIVED" and comms._download_progress[0] < 0 and comms._active_exchanges == 0, "Completed download is separate from the query and has no progress")
	comms.refresh_network({"pending":[{"uplink":"VHF-01","target":"RLY-01","kind":"DOWNLOAD","phase":"RX","bytes":20,"total":40}],"last_download":last_job})
	check(comms._download_progress[0] == 0.5 and comms._download_rows[1].text.is_empty() and not comms._reading_faces[comms._download_rows[0]].visible, "Live download replaces all receipt ink")
	# A retained upload belongs to its original target even in a different mode.
	var prior_sat: Dictionary = comms._sat_snapshot["SAT-02"].data.last_upload
	comms._sat_snapshot["SAT-02"].data.last_upload = {"destination":"OLD-ORB","acknowledged_at":state.scenario_seconds(),"bytes":256}
	comms.refresh_network({"pending":[]})
	check(comms._exchange_rows[1].text == "SAT-02 / OLD-ORB" and comms._exchange_phases[1].text == "DIAG ACK" and comms._exchange_rows[2].text == "TX 256 B", "Newest acknowledged upload retains destination and payload")
	comms._sat_snapshot["SAT-02"].data.last_upload = prior_sat
	comms.refresh_network({"pending":[]})
	var hf_original: String = state.hf_link.readings().channel
	var vhf_original: String = state.vhf_link.readings().channel
	_comms_button(comms._controls["HF-01/channel"])
	check(state.hf_link.readings().channel != hf_original and state.vhf_link.readings().channel == vhf_original and comms._choice_source.is_empty(), "COMMS HF cycles without lower selection panel")
	_comms_button(comms._controls["VHF-01/channel"])
	comms.select_device("VHF-01")
	check(comms._selected_contact_summary().ends_with("NO OBS") and comms._hf_signal.text.contains("NO TELEMETRY") and comms._exchange_rows[1].text.ends_with(received.source), "Retune preserves receipt provenance and has no current measurement")
	check(state.vhf_link.readings().channel != vhf_original and comms._choice_source.is_empty(), "COMMS VHF cycles independently")
	# Assign via ordinary socket preview and rack port. Configure both radios
	# to the same rack first; actual exclusive reservation must block HF.
	_comms_button(comms._controls["HF-01/assign"])
	_comms_button(comms._controls["NET-02/port"])
	check(state.hf_link.assigned_rack() == "NET-02", "HF rack route assignment")
	_comms_button(comms._controls["VHF-01/connect"])
	comms.select_device("HF-01")
	check(comms._hf_activity.text == "NET-02 / USED BY VHF-01", "Inhibited receiver names the actual owner")
	check(state.vhf_link.active() and comms._rack_owner("NET-02") == "VHF-01" and comms._controls["HF-01/connect"].disabled, "VHF reserves rack and inhibits competing HF")
	_comms_button(comms._controls["HF-01/assign"])
	_comms_button(comms._controls["NET-01/port"])
	_comms_button(comms._controls["HF-01/connect"])
	app.station_session.advance(3.0)
	check(state.hf_link.is_linked() and state.vhf_link.is_linked() and comms._rack_owner("NET-01") == "HF-01" and comms._rack_owner("NET-02") == "VHF-01", "Two independent radios reserve both racks")
	check(comms._controls["HF-01/channel"].disabled and comms._controls["VHF-01/channel"].disabled, "Overview active configuration lock")
	var entries: Array = comms._committed_route_entries()
	check(entries.any(func(entry: Dictionary) -> bool: return entry.source == "VHF-01" and entry.rack == "NET-02" and entry.reserved), "VHF committed route drawn")
	_comms_button(comms._controls["HF-01/query"])
	_comms_button(comms._controls["VHF-01/query"])
	check(comms._exchange_rows[0].text.begins_with("HF-01") and comms._exchange_rows[1].text.begins_with("VHF-01") and not comms._exchange_rows[2].text.begins_with("RX "), "Live queries displace historical rows")
	check(comms._exchange_rows.any(func(row: Label) -> bool: return row.text.begins_with("VHF-01")), "VHF active query appears in activity register")
	app.station_session.advance(1.0)
	check(comms._traffic_pulses.has("VHF-01") and comms._traffic_pulses.has("HF-01"), "Both observed native traffic pulses")
	_comms_button(comms._rows["VHF-01"])
	check(app.page == "vhf_link" and app._hf_link.radio_id == "VHF-01" and app._hf_link._snapshot.active, "VHF faceplate opens dedicated active instrument")
	_right_click()
	check(app.page == "communications", "VHF back returns to COMMS")
	await process_frame
	comms = app._communications
	check(comms._pair_notice_rows().is_empty(), "Independent dishes have no paired notice")
	check(not comms._lr_mode_active() and comms._annunciator_key[comms.SAT_LR_ANNUNCIATOR] == CommsConditions.State.INACTIVE, "Standard mode leaves SAT-LR lamp unlit")
	var independent_signature: Array = comms._body_keys["SAT-01"].duplicate(true)
	var paired: Dictionary = app.station_session.satellite_command("mode", "SAT-01", "LONG RANGE")
	comms.select_device("SAT-01")
	check(comms._detail_title.text.contains("SAT-LR / TX") and comms._sat_observation.text.begins_with("TX ONLY") and comms._sat_pass.text.contains("NO TARGET"), "Shared session preserves TX identity without inventing receiver telemetry")
	check(paired.accepted and comms._coupled(), "Authored COMMS enters paired mode while VHF is linked")
	check(comms._lr_mode_active() and comms._annunciator_key[comms.SAT_LR_ANNUNCIATOR] == CommsConditions.State.CONFIRMED and not comms._uplink_data("SAT-01").active, "SAT-LR lamp reflects selected mode before a link exists")
	check(comms._body_keys["SAT-01"] != independent_signature, "Mode change invalidates retained dish artwork")
	for id in ["SAT-01","SAT-02"]:
		var area: Rect2 = comms._lr_mode_area(id)
		var port: Button = comms._controls[id+"/port"]
		var power: Button = comms._controls[id+"/power"]
		check(comms._antenna_bay_rect(id).encloses(area) and not area.intersects(Rect2(port.position,port.size)) and not area.intersects(Rect2(power.position,power.size)) and not area.intersects(comms.AUTHORED_ROUTE_CORRIDOR), "LR MODE legend clears socket, cap and routes")
	var notice_rows: Array[Rect2] = comms._pair_notice_rows()
	check(notice_rows.size() == 2, "Paired notices use two vacated bank slots")
	if notice_rows.size() == 2:
		for i in range(2):
			var key: String = ["assign","upload"][i]
			var cap: Button = comms._controls["SAT-02/"+key]
			check(not cap.visible and notice_rows[i] == Rect2(cap.position, cap.size), "Paired notice aligns to hidden cap")
			check(not notice_rows[i].intersects(comms.AUTHORED_ROUTE_CORRIDOR) and comms._antenna_bay_rect("SAT-02").encloses(notice_rows[i]), "Paired notice clears all routing lanes")
	_comms_button(comms._controls["SAT-01/assign"])
	_comms_button(comms._controls["NET-01/port"])
	check(comms._uplink_data("SAT-01").rack == "NET-01" and comms._uplink_data("SAT-02").rack == "NET-01" and comms._uplink_data("VHF-01").rack == "NET-02", "Paired routes coexist with independent VHF route")
	var standard: Dictionary = app.station_session.satellite_command("mode", "SAT-01", "STANDARD")
	check(standard.accepted and comms._pair_notice_rows().is_empty() and comms._controls["SAT-02/assign"].visible, "Standard mode restores independent bank")
	check(not comms._lr_mode_active() and comms._annunciator_key[comms.SAT_LR_ANNUNCIATOR] == CommsConditions.State.INACTIVE, "Leaving long range clears mode legends and lamp")

	# The default authored application must use its scenario identity for
	# all slot-register and confirmation operations, not the legacy ID.
	var directory := "user://authored_interface_saves_%d" % OS.get_process_id()
	var store := SaveStore.new(directory)
	for suffix in ["",".bak"]:
		var path: String = store.slot_path(1) + str(suffix)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	app._save_store = store
	app._dispatch(7)
	check(_press_config_button(app, "SAVE / LOAD"), "Authored CONFIG opens slot register")
	var before_file: Dictionary = app.station_session.state.export_state()
	check(_press_config_button(app, "SLOT 01") and _press_config_button(app, "SAVE"), "Save authored gameplay through CONFIG")
	check(app._session_slots[0].status == "AVAILABLE" and store.slot_register(app.station_session.save_scenario_id())[0].status == "AVAILABLE", "Authored slot register shows compatible save")
	_press_config_button(app, "LOAD")
	_press_config_button(app, "CONFIRM LOAD")
	check(app._session_feedback.contains("LOADED") and app.station_session.state.export_state() == before_file, "Authored CONFIG load restores both radios")
	for suffix in ["",".bak"]:
		var path: String = store.slot_path(1) + str(suffix)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(directory))

	app.queue_free()
	await process_frame


# Actual native route, immutable staged package and held popup confirmation.
func _test_weather_upload_interface() -> void:
	# Presentation-only projections of hypothetical paths. Endpoints do not
	# count toward the six-intermediate limit, and the input remains exact.
	var long_path: Array = ["RLY-01","RLY-02","LEO-010","RLY-04","RLY-05","RLY-06","RLY-07","RLY-08","WX-01"]
	var original_path := long_path.duplicate()
	check(UploadConfirmation.route_display_nodes(["WX-01"],"WX-01")==["MERIDIAN","WX-01"],"Direct upload route preserves both endpoints")
	check(UploadConfirmation.route_display_nodes(["RLY-01","RLY-02","RLY-03","RLY-04","RLY-05","RLY-06","WX-01"],"WX-01")==["MERIDIAN","RLY-01","RLY-02","RLY-03","RLY-04","RLY-05","RLY-06","WX-01"],"Six intermediate nodes remain visible without overflow")
	check(UploadConfirmation.route_display_nodes(["RLY-01","RLY-02","RLY-03","RLY-04","RLY-05","RLY-06","RLY-07","WX-01"],"WX-01")==["MERIDIAN","RLY-01","RLY-02","RLY-03","...","RLY-05","RLY-06","RLY-07","WX-01"],"Seven intermediates collapse to first three, omission marker and last three")
	check(UploadConfirmation.route_display_nodes(long_path,"WX-01")==["MERIDIAN","RLY-01","RLY-02","LEO-010","...","RLY-06","RLY-07","RLY-08","WX-01"] and long_path==original_path,"Long mixed route is bounded without modifying source nodes")
	var app = Scene.instantiate()
	var session := Session.new(TimingFixture.new(false),true)
	app.station_session = session
	root.add_child(app)
	# Godot enables callback processing on entry; freeze the attached owner.
	session.set_physics_process(false)
	await process_frame
	app._dispatch(2)
	app._dispatch(8)
	var page = app._network
	page.select_item("node","WX-01")
	check(page._fixed_buttons["UPLOAD"].visible and page._fixed_buttons["UPLOAD"].disabled and not page.FIXED_COMMANDS.has("TEST"),"Fixed UPLOAD replaces TEST and is dark when empty")
	check(session.software_upload_command("stage","software.wxr.v1").accepted,"UI fixture stages WXR")
	session.advance(10.0)
	check(page._fixed_buttons["UPLOAD"].disabled,"No verified route disables UPLOAD")
	check(session.hf_command("rack","NET-01").accepted and session.hf_command("connect").accepted,"UI upload native HF")
	session.advance(15.0)
	var route := session.state.preview_network_chain("HF-01",["RLY-01","RLY-02","WX-01"],["T05","T03"])
	check(session.network_chain_submit(route).accepted,"UI upload established path")
	for step in range(100):
		session.advance(1.0)
		if not session.weather_upload_preview("WX-01").is_empty():
			break
	page.select_item("node","RLY-01")
	check(page._fixed_buttons["UPLOAD"].disabled,"Incompatible selected class disables UPLOAD")
	page.select_item("node","WX-01")
	if page._fixed_buttons["UPLOAD"].disabled:
		check(false,"Verified weather endpoint enables UPLOAD")
		app.free()
		return
	var before := session.state.export_state()
	var dialog = page._upload_dialog
	_tap_button_signals(page._fixed_buttons["UPLOAD"])
	await process_frame
	await process_frame
	await process_frame
	var first_fit: Rect2 = dialog._panel.get_global_rect()
	check(dialog._body.get_global_rect().end.y <= dialog._confirm.get_global_rect().position.y and dialog._body.get_global_rect().end.y <= dialog._cancel.get_global_rect().position.y,"First upload register fits without scrolling or overlapping commands")
	check(dialog._panel.find_children("*","ScrollContainer",true,false).is_empty(),"Upload register has no scroll container")
	check(dialog.visible and dialog.preview.target=="WX-01" and dialog.preview.package=="software.wxr.v1" and dialog._states==[0,2,0],"Popup shows exact target/package and same HF limiter")
	check(dialog._payload.text=="4096 B" and dialog._rate.text.contains("B/s") and dialog._rtt.text.ends_with(" s") and dialog._estimate.text.ends_with(" s"),"Popup shows four actual transfer metric values")
	check(dialog._identity.text=="WXR 1.0" and dialog._recipient.text=="WX-01" and dialog._route_nodes==["MERIDIAN","RLY-01","RLY-02","WX-01"],"D4 manifest and diagram show exact staged identity and preferred verified route")
	check(dialog.preview==session.weather_upload_preview("WX-01"),"D4 display projection never changes held exact preview")
	check(dialog._route.size.y==34.0 and dialog._body.get_global_rect().encloses(dialog._route.get_global_rect()),"Route diagram fits one bounded visible line")
	check(dialog._panel.get_global_rect().encloses(dialog._route.get_global_rect()),"Route diagram stays inside fixed window")
	var viewport_center: Vector2 = dialog.get_viewport_rect().get_center()
	check((dialog._panel.get_global_transform_with_canvas()* (dialog._panel.size*0.5)).distance_to(viewport_center) < 2.0,"Upload popup centered on full game viewport, not map")
	var panel_rect: Rect2 = dialog._panel.get_global_rect()
	check(page._workspace_frame.get_global_rect().encloses(panel_rect) and dialog._panel.size.x <= 480.0 and dialog._panel.size.y >= 300.0, "Upload popup stays inside workspace with bounded display geometry")
	check(panel_rect.encloses(dialog._confirm.get_global_rect()) and panel_rect.encloses(dialog._cancel.get_global_rect()) and dialog._confirm.get_global_rect().size.y > 0, "Upload confirmation buttons are within the bounded popup")
	check(dialog._body.get_global_rect().encloses(dialog._identity.get_global_rect()) and dialog._identity.get_global_rect().size.y > 0, "Upload identity is laid out within the register")
	check(not session.is_physics_processing(), "Upload interface fixture clock is frozen after attachment")
	check(session.state.export_state()==before,"Preview makes no transport or archive change")
	_tap_button_signals(dialog._cancel)
	check(not dialog.visible and session.state.export_state()==before,"Cancel makes no transfer")
	_tap_button_signals(page._fixed_buttons["UPLOAD"])
	await process_frame
	await process_frame
	check(dialog._panel.get_global_rect().is_equal_approx(first_fit),"Reopened upload uses the same fitted panel as first opening")
	dialog._confirm.button_down.emit()
	check(session.software_upload_command("clear","software.wxr.v1").accepted,"Clear exact RAM during held confirmation")
	dialog._confirm.button_up.emit()
	dialog._confirm.pressed.emit()
	check(not dialog.visible and session.state.network.remote_services.jobs.is_empty(),"Changed RAM cancels held SEND without upload")
	check(session.software_upload_command("stage","software.wxr.v1").accepted,"Restage reusable package")
	session.advance(10.0)
	# Open equivalent terminal workflow rather than dispatch a second model path.
	app._open_remote_node("WX-01",page)
	await process_frame
	var remote = app._remote_node
	check(is_instance_valid(remote) and remote._upload_button.visible and not remote._upload_button.disabled,"Remote terminal offers exact eligible WXR action")
	await process_frame
	await process_frame
	var usable := Rect2(app.shell.get_global_rect().position+Vector2(16,16),app.shell.size-Vector2(54,16+Shell.WORKSPACE_BOTTOM))
	check(usable.encloses(remote.get_global_rect()),"Weather terminal stays inside actual shell workspace, not its potentially enlarged content container")
	check(usable.encloses(remote._log_panel.get_global_rect()) and usable.encloses(remote._notice.get_global_rect()),"Weather exchange log and terminal notice stay above alert border before upload")
	var before_remote := session.state.export_state()
	var remote_dialog = remote._upload_dialog
	_tap_button_signals(remote._upload_button)
	await process_frame
	await process_frame
	await process_frame
	check(remote_dialog._body.get_global_rect().end.y <= remote_dialog._confirm.get_global_rect().position.y,"Remote register fits without scrolling or overlapping commands")
	check(remote_dialog._panel.find_children("*","ScrollContainer",true,false).is_empty(),"Remote shares scrollbar-free register")
	check(remote_dialog.visible and remote_dialog.preview == session.weather_upload_preview("WX-01"),"Remote confirmation uses exact shared preview")
	var remote_workspace: Control = remote.get_parent()
	check(remote_workspace.get_global_rect().encloses(remote_dialog._panel.get_global_rect()) and remote_dialog._panel.get_global_rect().encloses(remote_dialog._confirm.get_global_rect()),"Remote popup fits full two-pane workspace with pinned SEND")
	check(remote_dialog.get_global_rect().encloses(app._remote_map.get_global_rect()),"Remote modal blocks the contextual map as well as terminal")
	var remote_center: Vector2 = remote_dialog._panel.get_global_transform_with_canvas()*(remote_dialog._panel.size*0.5)
	var expected_center: Vector2 = remote_dialog.get_viewport_rect().get_center()
	check(remote_center.distance_to(expected_center) < 2.0,"Remote confirmation shares full viewport centering: actual %s expected %s host %s panel %s" % [remote_center,expected_center,remote_dialog.get_global_rect(),remote_dialog._panel.get_global_rect()])
	app._dispatch(9)
	check(app.page == "remote_node" and not remote_dialog.visible and session.state.export_state() == before_remote,"Remote BACK cancels popup without changing station or page")
	_tap_button_signals(remote._upload_button)
	_tap_button_signals(remote_dialog._confirm)
	var accepted := false
	for job in session.state.network.remote_services.jobs.values():
		accepted = accepted or job.request.kind=="UPLOAD" and job.request.target=="WX-01"
	check(accepted and not remote_dialog.visible,"Remote SEND dispatches existing exact validated upload command")
	var upload_in_flight := session.state.export_state()
	_tap_button_signals(remote._service_buttons["SERVICES"])
	check(remote.service=="SERVICES" and remote._installed_empty.visible and not remote._installed_detail.visible and remote.command_slots().is_empty(),"Queued upload cannot manufacture installed software in local inventory")
	check(session.state.export_state()==upload_in_flight,"Opening SERVICES during upload has no transport side effect")
	_tap_button_signals(remote._service_buttons["OVERVIEW"])
	check(remote._upload_frame.visible and remote._upload_frame.text.begins_with("UPLOAD / ") and not remote._progress.text.contains("UPLOAD") and remote._upload_button.disabled,"Active or queued upload belongs to dedicated register and cannot be duplicated")
	for step in range(160):
		session.advance(1.0)
		if session.state.network.remote_services.observations.get("WX-01",{}).has("UPLOAD"):
			break
	check(remote._upload_label.text.contains("ACK CONFIRMED") and remote._upload_button.disabled,"Remote terminal displays received install ACK")
	var installed_at: int = session.state.external_world.weather_installation("WX-01").get("installed_at",-1)
	var initial_id := "weather.routine/WX-01/%d" % (installed_at+5)
	for step in range(100):
		if session.state.archive.contains(initial_id):
			break
		session.advance(1.0)
	check(installed_at>=0 and session.state.archive.contains(initial_id),"First five-second observation arrives via actual automatic routed receipt")
	await process_frame
	await process_frame
	check(remote._upload_label.text.contains("RX ") and remote._upload_label.text.contains("ACK CONFIRMED"),"Geometry fixture includes actual received installation ACK and timestamp")
	var readiness_fixture: Dictionary = session.state.network.remote_node_reading("WX-01")
	var original_readiness := readiness_fixture.duplicate(true)
	readiness_fixture.weather_upload = {"caption":"UNCONFIRMED / NO REPLY"}
	readiness_fixture.weather_upload_rejection = "REMOTE JOB QUEUE FULL"
	var readiness_ram := {"id":"software.wxr.v1","code":"WXR","rev":"1.0","staged":true}
	remote.refresh(readiness_fixture,{}, {},readiness_ram)
	check(remote._upload_label.text.contains("REMOTE JOB QUEUE FULL") and remote._upload_label.text.contains("NO REPLY") and remote._upload_button.disabled,"Upload rejection is distinct from previous outcome")
	readiness_fixture = readiness_fixture.duplicate(true)
	readiness_fixture.weather_upload_rejection = ""
	remote.refresh(readiness_fixture,{}, {},readiness_ram)
	check(remote._upload_label.text.contains("NO VERIFIED ROUTE / WINDOW"),"Empty viable route preview explains route/window rejection")
	remote.refresh(original_readiness,{}, {},session.state.archive.upload_ram(session.state.scenario_seconds()))
	var service_before := session.state.export_state()
	_tap_button_signals(remote._service_buttons["SERVICES"])
	await process_frame
	await process_frame
	var ack: Dictionary = session.state.network.remote_services.observations["WX-01"]["UPLOAD"]
	check(remote.service=="SERVICES" and remote._installed_detail.visible and remote._installed_button.visible and remote.selected_package=="software.wxr.v1","Real installation ACK populates selected WXR inventory")
	check(remote._installed_title.text=="WXR 1.0" and remote._installed_ack.text.ends_with(remote._stamp(ack.received_at)) and remote._installed_package_id.text==ack.data.package,"Inventory uses canonical package identity and exact ACK receipt timestamp")
	check(remote.command_slots().is_empty() and not remote._bar.visible and session.state.export_state()==service_before,"Read-only SERVICES exposes no request slots or unrelated transfer bar")
	check(usable.encloses(remote._installed_workspace.get_global_rect()) and usable.encloses(remote._upload_panel.get_global_rect()),"Installed software workspace and upload register fit shell")
	# Detached evidence fixture: a caption alone must never establish an
	# installed package, even when it resembles a confirmed receipt.
	var actual_snapshot: Dictionary = remote._snapshot.duplicate(true)
	var missing_ack := actual_snapshot.duplicate(true)
	missing_ack.observations.erase("UPLOAD")
	missing_ack.weather_upload = {"caption":"ACK CONFIRMED","received_at":ack.received_at}
	remote.refresh(missing_ack,remote._possessed,remote._upload_preview,{"id":"software.wxr.v1","code":"WXR","rev":"1.0","staged":true})
	check(remote._installed_empty.visible and not remote._installed_detail.visible and remote.selected_package.is_empty(),"Caption without canonical ACK cannot populate inventory")
	var offline_snapshot := actual_snapshot.duplicate(true)
	offline_snapshot.node.status = "KNOWN"
	offline_snapshot.node.path = {}
	offline_snapshot.jobs = {}
	offline_snapshot.status_progress = {}
	remote.refresh(offline_snapshot,remote._possessed,{},{"id":"software.wxr.v1","code":"WXR","rev":"1.0","staged":true})
	check(remote._installed_detail.visible and remote._connection.text.contains("OFFLINE") and remote.command_slots().is_empty(),"Received installed software remains visible offline")
	remote.initial_discovery()
	check(session.state.export_state()==service_before,"Offline inventory and explicit restored page issue no request")
	app._refresh_overview()
	_tap_button_signals(remote._service_buttons["OVERVIEW"])
	await process_frame
	await process_frame
	check(usable.encloses(remote.get_global_rect()) and usable.encloses(remote._log_panel.get_global_rect()) and usable.encloses(remote._notice.get_global_rect()),"Installed weather terminal, full log and notice fit actual shell workspace")
	check(remote._workspace.get_global_rect().end.y<=remote._log_panel.get_global_rect().position.y and remote._log_panel.get_global_rect().end.y<=remote._notice.get_global_rect().position.y,"Service workspace, exchange log and notice do not overlap")
	check(remote._sidebar_panel.find_children("*","ScrollContainer",true,false).is_empty() and remote._sidebar_panel.get_global_rect().end.y<=remote._upload_panel.get_global_rect().position.y,"Navigation is scroll-free and separate from upload")
	check(remote._workspace.get_global_rect().position.x==remote._log_panel.get_global_rect().position.x and remote._workspace.get_global_rect().end.x==remote._log_panel.get_global_rect().end.x,"Weather detail and log align on both edges")
	check(usable.encloses(remote._upload_panel.get_global_rect()) and remote._upload_panel.get_global_rect().encloses(remote._upload_button.get_global_rect()),"Installed upload register and fixed action remain in shell")
	_tap_button_signals(remote._log_button)
	await process_frame
	check(remote.expanded_log and usable.encloses(remote._log_panel.get_global_rect()) and usable.encloses(remote._notice.get_global_rect()) and remote._upload_button.disabled and remote._service_buttons["OVERVIEW"].disabled,"Expanded weather log stays bounded and read-only")
	check(is_equal_approx(remote._upload_panel.get_global_rect().end.y,remote._log_panel.get_global_rect().end.y),"Installed WX upload remains bottom-aligned beside expanded log")
	_tap_button_signals(remote._log_button)
	await process_frame
	await process_frame
	check(not remote.expanded_log and usable.encloses(remote._log_panel.get_global_rect()) and usable.encloses(remote._notice.get_global_rect()),"Collapsed weather log and notice remain visible")
	check(is_equal_approx(remote._upload_panel.get_global_rect().end.y,remote._log_panel.get_global_rect().end.y),"Installed WX upload remains bottom-aligned after log collapse")
	app._dispatch(9)
	check(app.page == "network" and app._network._snapshot.weather_uploads.get("WX-01",{}).get("caption") == "ACK CONFIRMED","NETWORK receives same local acknowledgment")
	app.free()

func _test_weather_debug() -> void:
	var app = Scene.instantiate()
	app.station_session = Session.new(TimingFixture.new())
	root.add_child(app)
	app.station_session.set_physics_process(false)
	await process_frame
	var session: Session = app.station_session
	var weather = session.state.external_world.regional_weather
	var start := session.state.scenario_seconds()
	var before := session.state.export_state()
	check(not session.debug_weather("trigger") and not session.debug_weather("cancel") and session.state.export_state()==before,"Weather debug commands reject outside paused boundary")
	app._dispatch(7)
	app._open_debug_view()
	check(session.is_config_paused() and session.debug_weather_actions()=={"trigger":true,"cancel":false},"Idle DEBUG enables trigger only")
	check(_press_config_button(app, "COMMS / WEATHER") and _press_config_button(app,"TRIGGER WEATHER"),"Weather trigger is an actual DEBUG button")
	await process_frame
	var plan: Dictionary = weather.exposure_reading().plan
	check(not plan.is_empty() and plan.start==start+120 and session.state.scenario_seconds()==start,"Trigger admits test traversal at paused clock")
	check(app.page=="settings" and app._debug_view_open and session.debug_weather_actions()=={"trigger":false,"cancel":true},"Active DEBUG enables cancel only")
	var active := session.state.export_state()
	check(not session.debug_weather("trigger") and session.state.export_state()==active,"Duplicate trigger cannot replace active plan")
	for child in app.shell.content.find_children("*","Button",true,false):
		if child.text=="TRIGGER WEATHER":
			check(child.disabled,"Trigger visibly disabled during event")
		elif child.text=="CANCEL WEATHER":
			check(not child.disabled,"Cancel visibly enabled during event")
	check(_press_config_button(app,"CANCEL WEATHER"),"Weather cancel is an actual DEBUG button")
	await process_frame
	check(weather.exposure_reading()=={"plan":{},"exposed":{},"next_due":-1} and session.debug_weather_actions()=={"trigger":true,"cancel":false},"Cancel removes future event and re-enables trigger")
	check(session.state.scenario_seconds()==start and not session.debug_weather("cancel"),"Cancel does not advance paused simulation or accept duplicate")
	var cancelled := session.state.export_state()
	var restored := State.new(TimingFixture.new())
	check(restored.restore_candidate(cancelled).is_empty() and restored.export_state()==cancelled,"Cancelled debug plan restores exact idle state")
	check(_press_config_button(app,"TRIGGER WEATHER") and weather.exposure_reading().plan.id=="weather.event/2","Repeat debug trigger receives new event identity")
	app.queue_free()
	await process_frame

# Detached actual-index-shaped reports, intentionally received out of issue
# order. Exercise only presentation, never fabricate a station receipt.
func _facility_fixture(source: String, id: String, caption: String, issue: int, received: int) -> Dictionary:
	return {"id":id,"title":source+" / "+caption,"category":"ENVIRONMENTAL",
		"source":source,"issued_at":issue,"received_at":received,"valid_until":issue+360,
		"expires_at":-1,"authored":false,"definition":"","size":512,
		"routine":true,"sample":false,"read":false}

func _facility_ids(view: DataAlignmentPage) -> Array[String]:
	var result: Array[String] = []
	for record in view._generated_projection:
		result.append(record.id)
	return result

func _test_generated_facility_grouping() -> void:
	var shell := Shell.new()
	root.add_child(shell)
	shell.size=Vector2(1024,600)
	var view := DataAlignmentPage.new("amber")
	shell.content.add_child(view)
	await process_frame
	var old_id := "weather.event-report/weather.event/1/WX-02/EARLY"
	var newest_id := "weather.event-report/weather.event/2/WX-02/LEADING"
	var other_id := "weather.event-report/weather.event/2/WX-03/EARLY"
	var records: Array[Dictionary] = [
		_facility_fixture("WX-02",old_id,"EARLY WEATHER",100,450),
		_facility_fixture("WX-02","routine.02","ROUTINE WEATHER",60,200),
		_facility_fixture("WX-03",other_id,"EARLY WEATHER",250,260),
		_facility_fixture("WX-02",newest_id,"LEADING WEATHER",300,310)]
	var original := records.duplicate(true)
	var opened: Array[String] = []
	view.open_requested.connect(func(id: String) -> void: opened.append(id))
	view.refresh(records,1)
	await process_frame
	check(view._generated.size()==4 and _facility_ids(view)==[newest_id,other_id],"Collapsed register displays one newest-issued report per facility even after a delayed older receipt")
	check(view._generated_summary.text=="02 FACILITIES / 04 REPORTS","Register counts facilities and all retained reports separately")
	var head: Dictionary = view._generated_rows[0].get_meta("generated_display",{})
	check(head.get("facility")=="WX-02" and head.get("detail")=="LEADING WEATHER / E2","Prominent source identity and received event identity on latest report")
	var arrow := view._generated_arrows[0]
	check(arrow.visible and not arrow.disabled and not view._generated_arrows[1].visible and view._generated_rows[0].get_global_rect().encloses(arrow.get_global_rect()),"Only facility with history has a bounded independent arrow")
	var initial_geometry := _data_fixed_geometry(view,shell)
	_comms_click(arrow.get_global_rect().get_center())
	await process_frame
	check(_facility_ids(view)==[newest_id,old_id,"routine.02",other_id] and opened.is_empty(),"Pointer arrow expands descending issue history without opening or reading")
	_check_data_fixed_geometry(view,shell,initial_geometry,"Facility expansion retains bounded archive geometry")
	_comms_click(view._generated_rows[1].get_global_rect().get_center())
	check(opened==[old_id],"Indented history report opens exact older identity on a single click")
	check(records==original,"Grouping and pointer navigation never mutate detached record contents")
	var position := view.position()
	check(position.expanded_facilities.has("WX-02"),"Facility expansion survives workspace reconstruction")
	var reader := DataAlignmentPage.new("amber",position,old_id)
	shell.content.remove_child(view)
	view.free()
	shell.content.add_child(reader)
	var payload := records[0].duplicate(true)
	payload["body"]=""
	payload["fields"]={"EVENT":"weather.event/1","EVENT TYPE":"STORM","MILESTONE":"EARLY","DIRECTION":"LOW TO HIGH",
		"LOCAL STATUS":"APPROACHING EVENT FORECAST","LOCAL ARRIVAL EARLIEST":110,"LOCAL ARRIVAL ESTIMATE":140,"LOCAL ARRIVAL LATEST":180,
		"MERIDIAN STATUS":"POSSIBLE APPROACHING EXPOSURE","MERIDIAN ARRIVAL EARLIEST":200,"MERIDIAN ARRIVAL ESTIMATE":250,
		"MERIDIAN ARRIVAL LATEST":320,"MERIDIAN CONFIDENCE":"LOW"}
	reader.refresh(records,1,payload)
	await process_frame
	check(reader.viewer_id==old_id and _facility_ids(reader)==[newest_id,old_id,"routine.02",other_id],"Reconstructed reader retains exact historical selection and expansion")
	check(reader._reader_adjacent(-1)==newest_id and reader._reader_adjacent(1)=="routine.02" and reader._reader_position.text=="02 / 04","Reader navigation follows grouped visible report order")
	check(reader._viewer_body.text.contains("EVENT E1 / STORM") and reader._viewer_body.text.contains("MERIDIAN FORECAST") and reader._viewer_body.text.contains("ESTIMATE  T+000:04:10"),"Weather reader formats received event and forecast timestamps")
	check(reader._viewer_meta.text.contains("VALID UNTIL T+000:07:40") and not reader._viewer_meta.text.contains("EXPIRES"),"Weather report validity is distinct from archive retention")
	var body_before := reader._viewer_body.text
	reader.publish_weather_clock(459)
	check(reader._reader_status.text=="REPORT VALID","Weather reader validity follows station clock")
	reader.publish_weather_clock(460)
	check(reader._reader_status.text=="REPORT STALE" and reader._viewer_body.text==body_before and reader.viewer_id==old_id,"Validity boundary updates status without replacing historical evidence")
	_comms_click(reader._generated_arrows[0].get_global_rect().get_center())
	check(_facility_ids(reader)==[newest_id,other_id] and reader.viewer_id==old_id,"Collapsing history does not silently substitute latest report in open reader")
	check(reader._reader_adjacent(-1)==newest_id and reader._reader_adjacent(1)=="routine.02","Collapsed open history retains exact adjacent facility records")
	check(not reader._expanded_facilities.has("WX-02"),"Reader adjacency alone never expands collapsed group")
	# Held arrow must not operate a different head or membership after
	# an archive publication, even if the source remains identical.
	reader._generated_arrows[0].button_down.emit()
	var revised: Array[Dictionary] = records.duplicate(true)
	var next_id := "weather.event-report/weather.event/2/WX-02/CLEARANCE"
	revised.append(_facility_fixture("WX-02",next_id,"CLEARANCE WEATHER",400,510))
	reader.refresh(revised,2,payload)
	reader._generated_arrows[0].button_up.emit()
	reader._generated_arrows[0].pressed.emit()
	check(_facility_ids(reader)==[next_id,other_id] and reader.viewer_id==old_id,"New receipt replaces heading but held arrow cannot expand a changed binding")
	_tap_button_signals(reader._generated_arrows[0])
	check(_facility_ids(reader)==[next_id,newest_id,old_id,"routine.02",other_id],"Newer issue enters head while all retained history stays reachable")
	var expanded: Array[Dictionary] = revised.duplicate(true)
	for i in range(8):
		var source := "WX-X%02d"%i
		expanded.append(_facility_fixture(source,"fixture.group.%d"%i,"ROUTINE WEATHER",20-i,20-i))
	reader.refresh(expanded,3,payload)
	check(not reader._generated_next.disabled and reader._generated_projection.size()==13,"Expanded report rows participate in existing bounded pagination")
	shell.queue_free()
	await process_frame
