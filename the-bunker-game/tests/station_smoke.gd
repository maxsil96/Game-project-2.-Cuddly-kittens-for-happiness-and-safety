extends SceneTree
const TimingFixture = preload("res://tests/orbital_timing_fixture.gd")
const State = preload("res://simulation/station_state.gd")
const ElectricalDiagnostics = preload("res://simulation/electrical/electrical_diagnostics.gd")
const Profiler = preload("res://simulation/debug/simulation_profiler.gd")
const ProfileBenchmark = preload("res://simulation/debug/profile_benchmark.gd")
const ProfileWorkloads = preload("res://simulation/debug/profile_workloads.gd")
const ProfileReport = preload("res://simulation/debug/profile_report.gd")
const OrbitGeometry = preload("res://simulation/communications/orbital_geometry.gd")
const OrbitCatalogue = preload("res://simulation/communications/orbital_catalogue.gd")
const OrbitBaseline = preload("res://simulation/communications/orbital_baseline.gd")
const Session = preload("res://simulation/station_session.gd")
const Alerts = preload("res://simulation/station_alerts.gd")
const SaveStore = preload("res://persistence/save_store.gd")
const StationEnvironment = preload("res://simulation/station_environment.gd")
const Communications = preload("res://simulation/communications/communications_system.gd")
const LogisticsOwnerChecks = preload("res://tests/logistics_owner_checks.gd")
const ReclamationChecks = preload("res://tests/reclamation_checks.gd")
const InspectionChecks = preload("res://tests/inspection_rota_checks.gd")
const ServiceChecks = preload("res://tests/service_mission_checks.gd")
const EquipmentServiceChecks = preload("res://tests/equipment_servicing_checks.gd")
const RecoveryChecks = preload("res://tests/fleet_recovery_checks.gd")
const ServiceCenterChecks = preload("res://tests/service_center_checks.gd")
const Infrastructure = preload("res://simulation/communications/external_infrastructure.gd")
const HFLink = preload("res://simulation/communications/hf_link.gd")
const Satellites = preload("res://simulation/communications/satellite_system.gd")
const DataSession = preload("res://simulation/communications/satellite_data_session.gd")
const SatelliteContacts = preload("res://simulation/communications/satellite_contacts.gd")
const NetworkRouter = preload("res://simulation/communications/network_router.gd")
const RemoteServices = preload("res://simulation/communications/remote_service_records.gd")
const WeatherTrajectoryChecks = preload("res://tests/weather_trajectory_checks.gd")
const WeatherForecastChecks = preload("res://tests/weather_forecast_checks.gd")
const ConnectionRecords = preload("res://simulation/communications/network_connection_records.gd")
const RemoteConfiguration = preload("res://simulation/communications/network_remote_configuration.gd")
const LocalConfiguration = preload("res://simulation/communications/network_local_configuration.gd")
const ElectricalConfig = preload("res://simulation/electrical/electrical_config.gd")
const HF_RECEIVER_ALERT := "communications.electronics/HF-01/POST/receiver"
var failures := 0
var notifications := 0

# Exercise the original observation route independently of the narrow
# input projection and revision optimization, with the full assessment.
class FullReadingObservationStation extends State:
	func _observe_electrical() -> void:
		electrical_diagnostics.observe(electrical.readings(), scenario_seconds(), true)

	func _sample_electrical_history() -> void:
		electrical_diagnostics.observe_history(electrical.readings(), scenario_seconds(), true)

# Preserve the previous full-metadata / detached consumer query route as a
# reference. Reconciliation and elapsed interval order remain shared.
class FullReadingPowerStation extends State:
	func _power_requests(_include_metadata: bool = true) -> Array[Dictionary]:
		return super._power_requests(true)

	func _communications_allocation(_requests: Array[Dictionary]) -> Dictionary:
		var allocation := {}
		for request in _power_requests():
			allocation[request.id] = electrical.consumer_reading(request.id).delivered_kw
		return allocation

	func _refresh_satellite_local() -> void:
		for i in range(Satellites.IDS.size()):
			var id: String = Satellites.IDS[i]
			var heater := electrical.consumer_reading("HTG-0%d" % (i + 1))
			satellites.refresh_local(id, communications.is_satellite_rf_ready(id), communications.is_ready(id), heater.delivered_kw)
			var data = satellites.data_session(id)
			var rack: String = data.rack
			satellites.refresh_data_local(id, communications.is_ready(rack), _rack_free(rack, id))
		var shared_rack: String = satellites.long_range_session().rack
		satellites.refresh_long_range_local(communications.is_ready(shared_rack), _rack_free(shared_rack, Satellites.LONG_RANGE_ID))

class FailingSaveStore extends SaveStore:
	var fail_install := false
	var fail_preserve := false
	func _init(directory: String) -> void:
		super(directory)

	func _move_to_empty(source: String, destination: String) -> Error:
		if (fail_install and destination.ends_with(".sav")) or (fail_preserve and destination.ends_with(".bak")):
			return ERR_CANT_CREATE
		return super._move_to_empty(source, destination)

# Explicit cyclic terrestrial graph: many simple paths, but no production
# topology change. Short finite window, fast alternate, and ten-layer mesh.
class RoutingMeshFixture extends RefCounted:
	func initial_disabled_edges() -> Array[String]:
		return ["T01"]

	func augment_directory(directory: Dictionary) -> Dictionary:
		var result := TimingFixture.legacy_ground(directory)
		for index in range(10):
			for branch in ["A", "B"]:
				var id := "MESH-%02d-%s" % [index, branch]
				result.nodes[id] = {"kind": "RELAY", "position": Vector2.ZERO, "dishes": 0, "forward": true}
				if index == 0:
					_add_edge(result, "RLY-01", id, 96)
				else:
					for previous in ["A", "B"]:
						_add_edge(result, "MESH-%02d-%s" % [index - 1, previous], id, 96)
				if index == 9:
					_add_edge(result, id, "RLY-03", 96)
		for id in ["FAST", "BLOCKED"]:
			result.nodes[id] = {"kind": "RELAY", "position": Vector2.ZERO, "dishes": 0, "forward": true}
		_add_edge(result, "RLY-01", "FAST", 96)
		_add_edge(result, "FAST", "RLY-03", 96)
		_add_edge(result, "RLY-01", "RLY-03", 16)
		var short: Dictionary = result.edges["RLY-01-TO-RLY-03"]
		short.windows = [[0, 7]]
		short["period"] = 600
		_add_edge(result, "RLY-03", "WX-01", 96)
		_add_edge(result, "WX-01", "BLOCKED", 96)
		return result

	func _add_edge(directory: Dictionary, a: String, b: String, rate: int) -> void:
		directory.edges[a + "-TO-" + b] = {"a": a, "b": b, "rate": rate, "latency": 1, "windows": []}

# Fixed small fixture for bridge identity and terrestrial alternates.
# Orbital contacts are explicitly scripted/continuous in this fixture.
class ReconstructionFixture extends RefCounted:
	func initial_disabled_edges() -> Array[String]:
		return ["T01"]

	func augment_directory(directory: Dictionary) -> Dictionary:
		var result := TimingFixture.legacy_ground(directory)
		for id in ["ORB-A", "ORB-B"]:
			result.nodes[id] = {"kind": "ORBITAL", "position": Vector2.ZERO, "dishes": 0, "forward": true}
		for row in [["G13", "RLY-01", "RLY-03"], ["O1", "ORB-A", "RLY-03"],
				["O2", "RLY-03", "ORB-B"], ["O3", "ORB-B", "WX-01"],
				["O4", "ORB-A", "RLY-02"], ["O5", "RLY-02", "ORB-B"]]:
			result.edges[row[0]] = {"a": row[1], "b": row[2], "rate": 128, "latency": 1, "windows": []}
		return result

# Shared low-rate ground prefix to force byte contention between uplinks.
class ControlContentionFixture extends ReconstructionFixture:
	func augment_directory(directory: Dictionary) -> Dictionary:
		var result := super.augment_directory(directory)
		result.edges["T01"].rate = 16
		return result

# Counterexamples from the 3A.4 review, independent of production geometry.
class ForwardingReviewFixture extends RefCounted:
	var ordered: bool
	func _init(ordered_bridge: bool) -> void:
		ordered = ordered_bridge

	func _node(directory: Dictionary, id: String, orbital: bool = false) -> void:
		directory.nodes[id] = {"kind": "ORBITAL" if orbital else "RELAY",
			"position": Vector2.ZERO, "dishes": 0, "forward": true}

	func _edge(directory: Dictionary, a: String, b: String, remaining: int = -1) -> void:
		directory.edges[a + "-TO-" + b] = {"a": a, "b": b, "rate": 96, "latency": 1,
			"windows": [] if remaining < 0 else [[0, remaining]], "period": 600}

	func _arm(directory: Dictionary, name: String, length: int, remaining: int) -> void:
		var tail := "RLY-01"
		for index in range(1, length + 1):
			var next := "WX-01" if index == length else "%s-%d" % [name, index]
			if next != "WX-01":
				_node(directory, next)
			_edge(directory, tail, next, remaining if index == length else -1)
			tail = next

	func initial_disabled_edges() -> Array[String]:
		return ["T01"]

	func augment_directory(directory: Dictionary) -> Dictionary:
		var result := TimingFixture.legacy_ground(directory)
		if not ordered:
			for index in range(3):
				_arm(result, "SHORT-%d" % index, 2, 7)
			_arm(result, "MEDIUM", 3, 15)
			_arm(result, "LONG", 8, 19)
			return result
		for id in ["C", "B", "SHORT-1", "SHORT-2", "SHORT-3", "L1", "L2", "L3"]:
			_node(result, id)
		for id in ["SAT-A", "SAT-B"]:
			_node(result, id, true)
		_edge(result, "RLY-01", "C")
		for id in ["SHORT-1", "SHORT-2", "SHORT-3"]:
			_edge(result, "C", id)
			_edge(result, id, "B")
		for pair in [["RLY-01", "L1"], ["L1", "L2"], ["L2", "L3"], ["L3", "B"],
				["B", "SAT-A"], ["SAT-A", "C"], ["C", "SAT-B"], ["SAT-B", "WX-01"]]:
			_edge(result, pair[0], pair[1])
		return result

# Minimal continuous ground topology for application scheduler contention.
# No production route/catalogue or physical weather effects are changed.
class WeatherContentionFixture extends RefCounted:
	func augment_directory(directory: Dictionary) -> Dictionary:
		var nodes := {"RLY-01":directory.nodes["RLY-01"].duplicate(true),
			"WX-01":directory.nodes["WX-01"].duplicate(true),
			"WX-02":directory.nodes["WX-01"].duplicate(true)}
		nodes["WX-02"].position = Vector2(0.1,0.4)
		var edges := {"WX-A":{"a":"RLY-01","b":"WX-01","rate":96,"latency":1,"windows":[]},
			"WX-B":{"a":"RLY-01","b":"WX-02","rate":96,"latency":1,"windows":[]}}
		return {"nodes":nodes,"edges":edges}

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _run() -> void:
	LogisticsOwnerChecks.run(check)
	ReclamationChecks.run(check)
	ReclamationChecks.run_station(check)
	LogisticsOwnerChecks.run_station(check)
	InspectionChecks.run(check)
	ServiceChecks.run(check)
	EquipmentServiceChecks.run(check)
	RecoveryChecks.run(check)
	ServiceCenterChecks.run(check)
	var state := State.new(TimingFixture.new())
	check(state.station_datetime().day == 12 and state.station_datetime().hour == 8, "Scenario begins on 12 February at 08:00")
	check(state.scenario_seconds() == 259200 and state.elapsed_seconds() == 0, "One timeline starts at T+72h / playable zero")
	check(is_equal_approx(state.electrical.readings().demand_kw, 122.0), "Initial anti-icing and ten charging drones add 22 kW")
	for unit in state.communications.readings():
		check(unit.operation_state == "READY" and unit.run_requested and unit.tests_current and unit.powered_seconds == 0, "Initial prestarted equipment " + unit.id)
	var initial_sats: Dictionary = state.satellites.readings(state.scenario_seconds())
	check(is_equal_approx(initial_sats.units["SAT-01"].ice, 0.8) and is_zero_approx(initial_sats.units["SAT-02"].ice), "Initial SAT-01 iced, SAT-02 clear")
	check(initial_sats.units["SAT-01"].ice_interlock and not initial_sats.units["SAT-02"].ice_interlock, "Initial interlocks match observed icing")
	for sat in initial_sats.units.values():
		check(sat.heater_mode == "ANTI-ICE" and is_equal_approx(sat.heater_kw, 1.0) and not sat.data.active, "Initial heat active, no automatic external link")
	_test_local_data_archive()
	_test_narrative_preview()
	_test_starting_library()
	_test_software_firmware()
	_test_record_decoder()
	_test_upload_ram()
	_test_session_time_control()
	_test_simulation_profiler()
	_test_conditional_solver_trajectory()
	_test_save_transport_and_observations()
	_test_save_recovery()
	_test_comms_owner_persistence()
	_test_native_transfer_persistence()
	_test_router_persistence()
	_test_catalogue_persistence()
	_test_withdrawn_router_report_persistence()
	_test_station_persistence()
	_check_satellite_snapshot(state, TimingFixture.new())
	_test_alert_framework()
	_test_alert_boundaries()
	_test_production_alerts()
	_test_post_at_power_loss()
	_test_alert_collectors_read_only()
	_test_electrical_diagnostics()
	_test_electrical_observation_optimization()
	_test_auxiliary_ride_through()
	_test_atomic_communications_requests()
	_test_power_coordination_projection()
	_test_orbital_foundation()
	_test_orbital_remote_contacts()
	_test_live_orbital_constellation()
	_test_long_range_configuration()
	_test_long_range_rack_inheritance()
	_test_long_range_session()
	_test_long_range_router()
	_test_orbital_router_revision()
	_test_communications()
	_test_startup()
	_test_hf_link()
	_test_satellites()
	_test_satellite_data()
	_test_network_connection_records()
	_test_network_configuration_operations()
	_test_network_configuration_persistence()
	_test_network()
	_test_router_derived_cache()
	_test_bounded_forwarding()
	_test_forwarding_review_regressions()
	_test_reconstructed_forwarding()
	_test_connection_control_preview()
	_test_timed_connection_exchange()
	_test_control_contention()
	_test_control_station_restore()
	_test_connection_chain_execution()
	_test_connection_chain_interruption()
	_test_connection_chain_station()
	_test_reconstructed_orbital_window()
	_test_remote_dish()
	_test_parallel_routes()
	_test_route_evidence()
	_test_remote_service_transport()
	_test_remote_service_queue()
	_test_remote_archive_acquisition()
	_test_weather_upload()
	_test_weather_upload_recovery()
	_test_weather_routine_producer()
	_test_weather_multi_source_contention()
	WeatherTrajectoryChecks.run(check)
	WeatherForecastChecks.run(check)
	_test_shared_route_capacity()
	_test_route_scheduling()
	_test_routed_reply_timing()
	_test_network_report_freshness()
	check(state.external_comms_status == State.Status.FAULT, "Initial communications fault")
	check(state.power_status == State.Status.NOMINAL, "Initial power condition")
	check(state.habitat_status == State.Status.NO_TELEMETRY, "Unknown telemetry")
	check(state.comms_outage_seconds() == 259200, "Initial outage duration")
	state.advance(0.5)
	check(state.elapsed_seconds() == 0, "Fractional second")
	state.advance(0.5)
	check(state.elapsed_seconds() == 1 and state.scenario_seconds() == 259201, "Accumulated second advances both time references")
	state.advance(-20.0)
	check(state.elapsed_seconds() == 1, "Negative delta rejected")
	# Shift only this fixture's calendar epoch, not the simulation clock or
	# any subsystem timestamps. Exercise midnight with ordinary advancement
	# instead of running the entire station for 16 hours just to test a date.
	var original_epoch: int = state._epoch_unix
	state._epoch_unix = Time.get_unix_time_from_datetime_string("2026-02-12T23:59:00") - state.scenario_seconds()
	state.advance(59.0)
	var before_midnight := state.station_datetime()
	check(before_midnight.day == 12 and before_midnight.hour == 23 and before_midnight.minute == 59 and before_midnight.second == 59, "Calendar immediately before day rollover")
	state.advance(1.0)
	var midnight := state.station_datetime()
	check(midnight.day == 13 and midnight.hour == 0 and midnight.minute == 0 and midnight.second == 0, "Calendar day rollover")
	check(state.elapsed_seconds() == 61 and state.scenario_seconds() == 259261 and state.comms_outage_seconds() == 259261, "Outage ages with station time")
	state._epoch_unix = original_epoch
	var session := Session.new(TimingFixture.new())
	root.add_child(session)
	session.set_physics_process(false)
	session.readings_changed.connect(func() -> void: notifications += 1)
	session.advance(0.5)
	check(notifications == 0, "No notification before whole second")
	session.advance(0.5)
	check(notifications == 1, "One notification on second boundary")
	session.advance(2.0)
	check(notifications == 2 and session.state.elapsed_seconds() == 3, "Coalesced update for larger delta")
	var before_command := session.state.elapsed_seconds()
	var before_powered: int = session.state.communications.equipment_reading("HF-01").powered_seconds
	check(session.electrical_command("open", "FDR-01").accepted, "Isolate communications feeder")
	check(session.state.communications.equipment_reading("HF-01").power_state == "UNPOWERED", "Accepted electrical command refreshes consumer immediately")
	check(session.state.elapsed_seconds() == before_command and session.state.communications.equipment_reading("HF-01").powered_seconds == before_powered, "Command integrates no time")
	check(session.electrical_command("close", "FDR-01").accepted, "Restore communications feeder")
	check(session.state.communications.equipment_reading("HF-01").power_state == "POWERED", "Restored power is not link readiness")
	check(session.state.external_comms_status == State.Status.FAULT, "Electrical restoration cannot restore unmodeled external link")
	session.queue_free()
	await process_frame
	print("Station smoke: %d failure(s)" % failures)
	quit(0 if failures == 0 else 1)

func _test_session_time_control() -> void:
	var fast := Session.new(TimingFixture.new())
	var reference := State.new(TimingFixture.new())
	fast.advance_realtime(0.5)
	reference.advance(0.5)
	fast.set_config_paused(true)
	fast.advance_realtime(60.0)
	fast.advance(60.0)
	check(fast.state.elapsed_seconds() == 0, "Pause discards real elapsed time without consuming fractional progress")
	check(fast.set_time_rate(5) and not fast.set_time_rate(25) and fast.time_rate() == 5, "Only approved time multipliers accepted")
	fast.set_config_paused(false)
	fast.advance_realtime(0.1)
	reference.advance(0.5)
	check(fast.state.elapsed_seconds() == 1, "Resume preserves fraction across speed change")
	for i in range(10):
		fast.advance_realtime(1.0)
		for j in range(5):
			reference.advance(1.0)
	check(fast.state.elapsed_seconds() == reference.elapsed_seconds(), "5x reaches same station time as sequential stepping")
	check(fast.state.electrical.readings() == reference.electrical.readings(), "5x preserves electrical accounting")
	check(fast.state.communications.readings() == reference.communications.readings(), "5x preserves electronics progression")
	check(fast.state.satellites.readings(fast.state.scenario_seconds()) == reference.satellites.readings(reference.scenario_seconds()), "5x preserves satellite progression")
	check(fast.state.alerts.readings() == reference.alerts.readings(), "5x preserves alert evidence")
	fast.free()

func _test_save_transport_and_observations() -> void:
	var directory := "user://save_store_test_%d" % OS.get_process_id()
	var store := SaveStore.new(directory)
	var path := store.slot_path(1)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var environment := StationEnvironment.new()
	check(environment.set_conditions(-23.5, 0.75), "Save fixture weather")
	var alert := Alerts.new()
	var condition := {"id": "TEST", "severity": Alerts.Severity.WARNING, "caption": "TEST",
		"description": "Test observation", "destination": {"system": "electrical", "instrument": "geo", "equipment": "GT-01"}}
	check(alert.replace_source_conditions("test", [condition], 10), "Save fixture observed condition")
	condition["observation"] = Alerts.Observation.STALE
	check(alert.replace_source_conditions("test", [condition], 12), "Save fixture stale condition")
	check(alert.replace_source_conditions("empty", [], 12), "Empty source reconciliation clock")
	var snapshot := {"environment": environment.export_state(), "alerts": alert.export_state(),
		"payload_fixture": PackedByteArray([0, 1, 128, 255]), "integer_fixture": 9007199254740993}
	var data := SaveStore.envelope("transport-test", 12, snapshot)
	check(store.write_slot(1, data).ok, "Write versioned save transport")
	var loaded := store.read_slot(1)
	check(loaded.ok and loaded.get("data", {}) == data, "File round trip preserves integers, bytes and observations")
	var restored_environment := StationEnvironment.new()
	var restored_alerts := Alerts.new()
	if loaded.ok:
		check(restored_environment.restore_state(loaded.data.state.environment) and restored_environment.conditions() == environment.conditions(), "Environment restore retains inputs")
		check(restored_alerts.restore_state(loaded.data.state.alerts, 12) and restored_alerts.readings() == alert.readings(), "Restore stale alert evidence without sampling")
		check(not restored_alerts.replace_source_conditions("empty", [], 11), "Empty source reconciliation time survives restore")
		var invalid: Dictionary = loaded.data.state.alerts.duplicate(true)
		invalid.sources.test.TEST.raised_at = 99
		check(not restored_alerts.restore_state(invalid, 12) and restored_alerts.readings() == alert.readings(), "Invalid alert timestamp leaves owner unchanged")
		check(not restored_environment.restore_state({"temperature_c": -20.0, "freezing_precipitation": 2.0}) and restored_environment.conditions() == environment.conditions(), "Invalid environment restore is atomic")
	var replacement := data.duplicate(true)
	replacement.playable_seconds = 13
	check(not store.write_slot(1, replacement).ok and store.read_slot(1).get("data", {}) == data, "Overwrite requires explicit consent")
	var unsupported := replacement.duplicate(true)
	unsupported.format_version = 1
	check(not store.write_slot(1, unsupported, true).ok and store.read_slot(1).get("data", {}) == data, "Version 1 cannot replace current file")
	unsupported.format_version = SaveStore.FORMAT_VERSION - 1
	check(not store.write_slot(1, unsupported, true).ok and store.read_slot(1).get("data", {}) == data, "Reject previous version without replacing current save")
	unsupported.format_version = SaveStore.FORMAT_VERSION + 1
	check(not store.write_slot(1, unsupported, true).ok and store.read_slot(1).get("data", {}) == data, "Reject future version without replacing current save")
	var object_data := replacement.duplicate(true)
	object_data.state["invalid"] = environment
	check(not store.write_slot(1, object_data, true).ok, "Objects are rejected before serialization")
	check(not store.write_slot(0, data).ok and not store.read_slot(6).ok, "Invalid slots rejected")
	check(store.write_slot(1, replacement, true).ok and store.read_slot(1).get("data", {}) == replacement, "Explicit overwrite replaces verified file")
	var file := FileAccess.open(path, FileAccess.READ_WRITE)
	if file != null:
		file.seek(SaveStore.HEADER_BYTES)
		var original := file.get_8()
		file.seek(SaveStore.HEADER_BYTES)
		file.store_8(original ^ 1)
		file.close()
		check(not store.read_slot(1).ok, "Corrupt payload rejected")
	else:
		check(false, "Open save for corruption fixture")
	file = FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_32(SaveStore.MAGIC)
		file.close()
		check(not store.read_slot(1).ok, "Truncated file rejected")
	else:
		check(false, "Open save for truncation fixture")
	# Version 1 with a valid transport checksum is incompatible, not corrupt.
	var legacy_payload := var_to_bytes(unsupported)
	var legacy_hash := HashingContext.new()
	check(legacy_hash.start(HashingContext.HASH_SHA256) == OK and legacy_hash.update(legacy_payload) == OK, "Hash legacy envelope fixture")
	var legacy_digest := legacy_hash.finish()
	file = FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_32(SaveStore.MAGIC)
		file.store_32(legacy_payload.size())
		file.store_buffer(legacy_digest)
		file.store_buffer(legacy_payload)
		file.close()
		check(store.read_slot(1).get("error") == "UNSUPPORTED SAVE VERSION", "Reject readable version 1 without migration")
	else:
		check(false, "Open legacy envelope fixture")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(directory))

# Explicit cold fixture preserves independent startup and heater-off regression cases.
func _cold_fixture(station) -> void:
	# These fixtures explicitly test loss of normal supply without ride-through.
	station.electrical.set_auxiliary_setting("aux_mode", "ISOLATED")
	for unit in station.communications.readings():
		station.set_communications_power(unit.id, false)
		station.set_communications_power(unit.id, true)
	for id in ["SAT-01", "SAT-02"]:
		station.satellites.set_heater(id, "OFF")
	station.refresh_communications_power()

func _test_communications() -> void:
	var station := State.new(TimingFixture.new())
	_cold_fixture(station)
	var model = station.electrical
	var comms = station.communications
	check(comms.readings().size() == 6, "Six independently registered electronics units")
	check(is_equal_approx(model.readings().demand_kw, 120.0), "Initial base demand conserved plus 20 kW drone charging")
	check(is_equal_approx(model.consumer_reading("RESIDUAL").requested_kw, 72.0), "Only nominal real loads replace residual")
	check(is_equal_approx(comms.equipment_reading("NET-01").rated_kw, 2.0) and is_equal_approx(comms.equipment_reading("NET-02").rated_kw, 2.0), "Rack demand is 2 kW each")
	for unit in comms.readings():
		var consumer: Dictionary = model.consumer_reading(unit.id)
		check(not consumer.is_empty() and is_equal_approx(consumer.requested_kw, unit.rated_kw)
			and is_equal_approx(consumer.minimum_kw, unit.rated_kw) and unit.power_state == "POWERED", "Registered binary powered device " + unit.id)
	var detached: Dictionary = comms.equipment_reading("HF-01")
	detached.power_requested = false
	check(comms.equipment_reading("HF-01").power_requested, "Detached communications telemetry")
	check(not station.set_communications_power("INVALID", false), "Reject unknown equipment")
	check(station.set_communications_power("HF-01", false), "Model power intent off")
	check(comms.equipment_reading("HF-01").power_state == "OFF" and is_zero_approx(model.consumer_reading("HF-01").requested_kw), "Off is distinct from shed")
	check(is_equal_approx(model.readings().demand_kw, 119.88), "Dynamic demand is not residual replacement")
	check(station.set_communications_power("HF-01", true), "Model power intent on")
	check(model.assign_consumer("HF-01", "FDR-02"), "Reassign real consumer")
	station.advance(1.0)
	check(comms.equipment_reading("HF-01").power_state == "UNPOWERED" and comms.equipment_reading("HF-01").power_requested, "Unavailable bus retains intent")
	check(comms.equipment_reading("NET-01").powered_seconds == 1, "Other consumer advances independently")
	check(model.assign_consumer("HF-01", "FDR-01"), "Restore feed")
	station.advance(1.0)
	check(comms.equipment_reading("HF-01").powered_seconds == 1, "Powered interval counted after restoration")
	# Exhaust the source during the interval: the next forecast is unpowered,
	# but the actual last interval must still count as supplied.
	for unit in comms.readings():
		if unit.id != "HF-01":
			station.set_communications_power(unit.id, false)
	model.set_consumer_request("RESIDUAL", 0.0)
	# HF-only interval fixture: isolate unrelated installed logistics loads.
	model.set_connected("FDR-03", false)
	model.set_geothermal_factor(0.0)
	model.set_solar_factor(0.0)
	model.set_battery_energy("BAT-A", 0.12 / 3600.0 / 0.95)
	station.advance(1.0)
	var hf: Dictionary = comms.equipment_reading("HF-01")
	check(hf.last_interval_powered and is_equal_approx(hf.last_interval_kw, 0.12), "Dependent model uses integrated allocation")
	check(hf.power_state == "UNPOWERED" and hf.powered_seconds == 2, "Next forecast differs after battery exhaustion")
	check(is_equal_approx(model.readings().last_interval.served_kwh, 0.12 / 3600.0), "Electrical energy matches communications interval")
	station.advance(1.0)
	hf = comms.equipment_reading("HF-01")
	check(not hf.last_interval_powered and hf.powered_seconds == 2, "Unpowered interval does not advance supplied time")

func _test_startup() -> void:
	var session := Session.new(TimingFixture.new())
	_cold_fixture(session.state)
	root.add_child(session)
	session.set_physics_process(false)
	var comms = session.state.communications
	var initial: Dictionary = comms.equipment_reading("SAT-01")
	check(initial.operation_state == "NEED START" and initial.power_state == "POWERED", "Powered does not mean initialized")
	check(not session.communications_command("post", "SAT-01").accepted, "POST unavailable before startup")
	check(not session.communications_command("start", "UNKNOWN").accepted, "Unknown start rejected")
	check(not session.communications_command("set_component_health", "SAT-01").accepted, "Scenario inputs not operator commands")
	check(session.communications_command("start", "SAT-01").accepted, "Start accepts installed terminal")
	check(comms.equipment_reading("SAT-01").operation_state == "INITIALIZING" and comms.equipment_reading("SAT-01").sequence_elapsed == 0, "Start does not integrate time")
	check(not session.communications_command("start", "SAT-01").accepted, "Repeated start rejected")
	session.advance(1.0)
	check(comms.equipment_reading("SAT-01").tests[0].result == "RUNNING", "Timed local test in progress")
	session.advance(1.0)
	check(comms.equipment_reading("SAT-01").tests[0].result == "PASS", "Controller test completes after two seconds")
	check(session.electrical_command("open", "FDR-01").accepted, "Interrupt startup through electrical control")
	var interrupted: Dictionary = comms.equipment_reading("SAT-01")
	check(interrupted.operation_state == "UNPOWERED" and interrupted.tests[1].result == "INTERRUPTED" and not interrupted.tests_current, "Interrupted sequence retained as stale")
	session.advance(2.0)
	check(comms.equipment_reading("SAT-01").sequence_elapsed == 2, "No initialization without power")
	check(session.electrical_command("close", "FDR-01").accepted, "Restore feed")
	check(comms.equipment_reading("SAT-01").sequence_elapsed == 0 and comms.equipment_reading("SAT-01").operation_state == "INITIALIZING", "Automatic restart begins fresh sequence")
	session.advance(13.0)
	check(comms.equipment_reading("SAT-01").operation_state == "READY" and comms.equipment_reading("SAT-01").tests_current, "Local readiness after complete POST")
	check(session.state.external_comms_status == State.Status.FAULT, "Local POST cannot establish external service")
	check(comms.set_component_health("SAT-01", "drive", false), "Inject latent drive controller fault")
	check(not comms.equipment_reading("SAT-01").has("component_health"), "Latent health excluded from instrument")
	check(session.communications_command("post", "SAT-01").accepted, "Run diagnostic POST")
	session.advance(13.0)
	check(comms.equipment_reading("SAT-01").operation_state == "DEGRADED" and comms.equipment_reading("SAT-01").tests[4].result == "FAIL", "Noncritical drive fault permits degraded readiness")
	check(comms.set_component_health("SAT-01", "modem", false), "Inject modem fault")
	check(session.communications_command("post", "SAT-01").accepted, "Repeat diagnostic")
	session.advance(9.0)
	check(comms.equipment_reading("SAT-01").operation_state == "FAULT" and comms.equipment_reading("SAT-01").tests[4].result == "NOT RUN", "Critical failure aborts remaining tests")
	check(session.communications_command("restart_manual", "SAT-01").accepted, "Select manual restart")
	check(session.electrical_command("open", "FDR-01").accepted and session.electrical_command("close", "FDR-01").accepted, "Cycle electrical supply")
	check(comms.equipment_reading("SAT-01").operation_state == "NEED START" and not comms.equipment_reading("SAT-01").run_requested, "Manual restart waits for operator")
	check(session.communications_command("start", "SAT-01").accepted, "Manual startup accepted")
	check(session.communications_command("stop", "SAT-01").accepted, "Stop during initialization")
	check(comms.equipment_reading("SAT-01").operation_state == "OFF" and is_zero_approx(session.state.electrical.consumer_reading("SAT-01").requested_kw), "Shutdown withdraws demand")
	session.free()

func _test_hf_link() -> void:
	var session := Session.new(TimingFixture.new())
	_cold_fixture(session.state)
	root.add_child(session)
	session.set_physics_process(false)
	var link = session.state.hf_link
	var initial: Dictionary = link.readings()
	check(initial.channel == "A" and initial.rack.is_empty() and initial.measurement.is_empty(), "HF begins tuned to channel A but unassigned and unobserved")
	check(session.state.communications_traffic().interval_end == -1, "No initial traffic interval")
	check(not session.hf_command("connect").accepted and not session.hf_command("query").accepted, "Reject unconfigured acquisition and query")
	check(not session.hf_command("channel", "INVALID").accepted and not session.hf_command("rack", "SAT-01").accepted, "Reject invalid HF configuration")
	check(session.hf_command("channel", "B").accepted and session.hf_command("rack", "NET-01").accepted, "Configure explicit channel and processor")
	check(not session.hf_command("connect").accepted, "Local POST required")
	check(session.communications_command("start", "HF-01").accepted and session.communications_command("start", "NET-01").accepted, "Start radio and assigned rack")
	session.advance(9.0)
	check(link.readings().can_connect and link.readings().measurement.is_empty(), "Readiness at end of POST does not backdate reception")
	check(session.hf_command("connect").accepted, "Acquire wrong preset")
	session.advance(12.0)
	check(link.readings().state == "FAILED" and link.readings().reason == "NO CARRIER", "Wrong channel times out without carrier")
	check(session.hf_command("channel", "A").accepted, "Select known relay preset")
	check(link.set_path_conditions(0.0, 40.0, -108.0), "Set asymmetric propagation")
	check(session.hf_command("connect").accepted, "Acquire receive-only path")
	session.advance(12.0)
	check(link.readings().state == "FAILED" and link.readings().measurement.carrier and link.readings().reason == "NO REPLY", "Carrier alone does not establish two-way connection")
	check(link.set_path_conditions(0.0, 0.0, -108.0), "Restore path")
	check(session.hf_command("connect").accepted, "Begin valid handshake")
	session.advance(2.0)
	check(link.readings().state == "ACQUIRING", "Handshake requires elapsed intervals")
	session.advance(1.0)
	check(link.readings().state == "LINKED" and link.readings().last_verified_at == session.state.scenario_seconds(), "Two-way handshake verified")
	check(not session.hf_command("channel", "B").accepted and not session.hf_command("rack", "NET-02").accepted and not session.hf_command("rack", "").accepted, "Active link configuration protected")
	check(session.state.external_comms_status == State.Status.FAULT, "Local relay does not restore normal external service")
	check(session.hf_command("query").accepted and link.readings().last_report.is_empty(), "Status request not delivered on command")
	check(not session.hf_command("query").accepted, "Only one outstanding request")
	session.advance(1.0)
	check(link.readings().transfer == "WAIT REPLY" and link.readings().sent_bytes == link.readings().request_bytes, "Request bytes transmitted before reply")
	var traffic: Dictionary = session.state.communications_traffic()
	var tx: Dictionary = traffic.uplinks["HF-01"]
	check(traffic.interval_end == session.state.scenario_seconds() and tx.rack == "NET-01" and tx.native_tx == link.readings().request_bytes and tx.native_rx == 0 and tx.routed_tx == 0 and tx.routed_rx == 0, "HF final request chunk and native priority")
	session.state.refresh_communications_power()
	check(session.state.communications_traffic() == traffic, "Zero-time refresh retains traffic observation")
	traffic.uplinks["HF-01"].native_tx = -1
	check(session.state.communications_traffic().uplinks["HF-01"].native_tx > 0, "Traffic snapshot detached")
	session.advance(1.0)
	check(link.readings().last_report.is_empty(), "Remote generation is not local reception")
	var waiting: Dictionary = session.state.communications_traffic().uplinks["HF-01"]
	check(waiting.native_tx == 0 and waiting.native_rx == 0 and waiting.routed_tx == 0 and waiting.routed_rx == 0, "Waiting is not byte activity")
	var received := 0
	for i in range(10):
		session.advance(1.0)
		var sample: Dictionary = session.state.communications_traffic().uplinks["HF-01"]
		received += int(sample.native_rx)
		if sample.native_rx > 0:
			check(sample.routed_tx == 0 and sample.routed_rx == 0, "Native HF RX retains interval priority")
	var report: Dictionary = link.readings().last_report
	check(received == report.get("bytes", -1), "HF RX sample includes completed response")
	check(link.readings().transfer == "ACKNOWLEDGED" and report.get("source") == "RLY-01", "Actual reply received and acknowledged")
	check(report.get("request_id") == link.readings().request_id and report.get("bytes") == link.readings().received_bytes, "Acknowledgment ID and byte count match")
	check(report.get("text", "").contains("NO ROUTE") and int(report.get("received_at", 0)) > int(report.get("issued_at", 0)), "Remote report reflects endpoint and timestamps")
	var detached: Dictionary = link.readings()
	detached.last_report.text = "ALTERED"
	check(link.readings().last_report == report, "Detached HF snapshot")
	check(session.hf_command("query").accepted, "Second query")
	session.advance(3.0)
	check(link.readings().transfer == "RX RESPONSE" and link.readings().response_bytes > 0, "Second request reached remote endpoint")
	check(session.communications_command("stop", "NET-01").accepted, "Stop assigned processor")
	check(link.readings().state == "LOST" and link.readings().transfer == "INTERRUPTED" and link.readings().last_report == report, "Immediate interruption preserves previous report")
	check(link.readings().measurement.carrier, "Local radio can still observe carrier without rack")
	check(not session.hf_command("connect").accepted, "Stopped rack prevents link")
	var before_clear: int = session.state.scenario_seconds()
	check(session.hf_command("rack", "").accepted and link.readings().rack.is_empty() and link.readings().channel == "A" and link.readings().measurement.carrier and link.readings().last_report == report, "HF clear preserves channel, reception and records")
	check(not session.hf_command("rack", "").accepted and session.state.scenario_seconds() == before_clear, "Repeated clear rejected; configuration does not advance time")
	check(session.hf_command("rack", "NET-02").accepted and session.communications_command("start", "NET-02").accepted, "Explicit reassignment to redundant rack")
	session.advance(9.0)
	check(session.hf_command("connect").accepted, "Acquire with alternative rack")
	session.advance(3.0)
	link.set_relay_condition(true, true, true)
	check(session.hf_command("query").accepted, "Request changed remote status")
	session.advance(10.0)
	var updated: Dictionary = link.readings().last_report
	check(updated.get("text", "").contains("UPSTREAM: AVAILABLE") and int(updated.get("request_id", 0)) > int(report.get("request_id", 0)), "New reply reflects changed remote state")
	link.set_relay_condition(true, false, false)
	session.advance(1.0)
	check(link.readings().state == "LOST" and link.readings().measurement.carrier, "Remote receiver loss detected without losing beacon")
	check(session.communications_command("stop", "HF-01").accepted and link.readings().measurement.is_empty(), "Unpowered radio cannot report current signal")
	session.free()

func _test_satellites() -> void:
	var session := Session.new(TimingFixture.new())
	_cold_fixture(session.state)
	root.add_child(session)
	session.set_physics_process(false)
	var state = session.state
	var sats = state.satellites
	var electrical = state.electrical
	var start: int = state.scenario_seconds()
	var snapshot: Dictionary = sats.readings(start)
	check(snapshot.units["SAT-01"].ice == null, "Uninitialized antenna has no ice telemetry")
	check(snapshot.predictions[0].seconds_to_start == 15 and snapshot.predictions[1].seconds_to_start == 270, "Scenario-timed distinct upcoming passes")
	check(not sats.contacts.prediction("ORB-01", start + 14).visible and sats.contacts.prediction("ORB-01", start + 15).visible, "Earlier first AOS")
	check(sats.contacts.prediction("ORB-01", start + 15).end == start + 360, "First pass preserves LOS and overlap")
	check(sats.contacts.prediction("ORB-01", start + 360).start == start + 3300, "Pass end advances to next window")
	check(sats.contacts.prediction("ORB-01", start + 3500).start == start + 7215, "Successive contact intervals vary")
	check(not session.satellite_command("target", "HF-01", "ORB-01").accepted, "Reject wrong terminal")
	check(not session.satellite_command("target", "SAT-01", "UNKNOWN").accepted, "Reject unknown target")
	check(not session.satellite_command("track", "SAT-01").accepted, "Tracking needs assigned target")
	check(session.communications_command("start", "SAT-01").accepted and session.communications_command("start", "SAT-02").accepted, "Initialize independent dishes")
	check(session.satellite_command("target", "SAT-01", "ORB-01").accepted and session.satellite_command("track", "SAT-01").accepted, "Configure automatic tracking")
	check(not session.satellite_command("target", "SAT-01", "ORB-02").accepted, "Target protected while tracking")
	check(session.satellite_command("heater", "SAT-01", "DE-ICE").accepted, "Enable deicing")
	check(is_equal_approx(electrical.readings().demand_kw, 123.0), "Heating adds actual demand while drones charge")
	check(is_equal_approx(electrical.consumer_reading("HTG-01").delivered_kw, 3.0) and is_zero_approx(electrical.consumer_reading("HTG-02").requested_kw), "Independent heater allocation")
	session.advance(13.0)
	var first: Dictionary = sats.readings(state.scenario_seconds()).units["SAT-01"]
	check(first.ice_interlock and first.motion == "ICE LOCK" and is_zero_approx(first.azimuth_deg), "Frozen ready dish remains immobile")
	session.advance(55.0)
	first = sats.readings(state.scenario_seconds()).units["SAT-01"]
	check(first.ice < 0.55 and first.ice > 0.0 and first.ice_interlock and is_zero_approx(first.azimuth_deg), "RF ice threshold recovers before mechanical thaw")
	check(session.electrical_command("assign_consumer", "HTG-01", "FDR-02").accepted, "Isolate heater without stopping terminal")
	var before_ice: float = first.ice
	session.advance(10.0)
	first = sats.readings(state.scenario_seconds()).units["SAT-01"]
	check(first.ice > before_ice and is_zero_approx(first.heater_kw), "Requested but unserved heat cannot thaw")
	check(session.electrical_command("assign_consumer", "HTG-01", "FDR-01").accepted, "Restore heater supply")
	session.advance(100.0)
	first = sats.readings(state.scenario_seconds()).units["SAT-01"]
	check(first.ice <= 0.000001 and not first.ice_interlock, "Fully thawed releases interlock")
	check(session.satellite_command("heater", "SAT-01", "ANTI-ICE").accepted, "Maintain anti-icing")
	check(session.satellite_command("target", "SAT-02", "ORB-02").accepted and session.satellite_command("track", "SAT-02").accepted, "Configure independent second target")
	check(session.satellite_command("heater", "SAT-02", "DE-ICE").accepted, "Thaw second dish")
	# Earlier AOS means ORB-01 has moved farther by the time the first dish thaws.
	# Allow the actual bounded drive to catch up and complete the three-second lock.
	session.advance(25.0)
	first = sats.readings(state.scenario_seconds()).units["SAT-01"]
	check(first.prediction.visible and first.contact == "LOCKED" and first.motion == "TRACK", "Acquire moving contact after thaw and preposition")
	check(state.external_comms_status == State.Status.FAULT, "Carrier lock is not restored normal service")
	check(sats.contacts.set_beacon("ORB-01", false), "Scenario remote beacon loss")
	session.advance(1.0)
	check(sats.readings(state.scenario_seconds()).units["SAT-01"].contact == "SEARCH", "Predicted visibility does not guarantee carrier")
	check(sats.contacts.set_beacon("ORB-01", true), "Restore beacon")
	session.advance(3.0)
	check(sats.readings(state.scenario_seconds()).units["SAT-01"].contact == "LOCKED", "Reacquisition requires elapsed time")
	check(session.satellite_command("heater", "SAT-01", "OFF").accepted, "Remove anti-icing")
	session.advance(30.0)
	first = sats.readings(state.scenario_seconds()).units["SAT-01"]
	check(first.ice_interlock and first.motion == "ICE LOCK", "Accumulated ice blocks tracking again")
	var az: float = first.azimuth_deg
	session.advance(5.0)
	check(is_equal_approx(sats.readings(state.scenario_seconds()).units["SAT-01"].azimuth_deg, az), "Frozen orientation retained")
	check(session.communications_command("stop", "SAT-01").accepted, "Power down terminal")
	first = sats.readings(state.scenario_seconds()).units["SAT-01"]
	check(first.measurement.is_empty() and first.azimuth_deg == null, "Power loss removes current RF and position telemetry")
	check(session.satellite_command("heater", "SAT-01", "DE-ICE").accepted, "Heating is independent of terminal startup")
	check(not state.environment.set_conditions(-10.0, 2.0), "Validate shared scenario conditions")
	check(state.environment.set_conditions(5.0, 0.0), "Change shared weather")
	session.advance(20.0)
	check(is_equal_approx(electrical.consumer_reading("HTG-01").delivered_kw, 3.0), "Heater stays powered with terminal stopped")
	session.advance(160.0)
	var second: Dictionary = sats.readings(state.scenario_seconds()).units["SAT-02"]
	check(second.contact == "LOCKED" and second.target == "ORB-02" and not second.ice_interlock, "Independent second dish acquires its own pass")
	check(sats.readings(state.scenario_seconds()).units["SAT-01"].contact == "NO RX", "Other terminal remains stopped")
	var to_end: int = int(second.prediction.end) - state.scenario_seconds()
	session.advance(float(to_end))
	check(sats.readings(state.scenario_seconds()).units["SAT-02"].contact == "WAIT PASS", "Scheduled LOS removes carrier lock")
	session.free()

func _test_satellite_data() -> void:
	var session := Session.new(TimingFixture.new())
	root.add_child(session)
	session.set_physics_process(false)
	var state = session.state
	var sats = state.satellites
	var data = sats.data_session("SAT-01")
	check(not session.satellite_data_command("connect", "SAT-01").accepted, "Cannot register without carrier/rack")
	check(not session.satellite_data_command("rack", "HF-01", "NET-01").accepted, "Invalid satellite ID rejected")
	for id in ["SAT-01", "SAT-02", "NET-01", "NET-02", "HF-01"]:
		session.communications_command("start", id)
	for id in ["SAT-01", "SAT-02"]:
		session.satellite_command("heater", id, "DE-ICE")
		session.satellite_command("target", id, "ORB-01" if id == "SAT-01" else "ORB-02")
		session.satellite_command("track", id)
	session.satellite_data_command("rack", "SAT-01", "NET-01")
	session.satellite_data_command("rack", "SAT-02", "NET-01")
	session.hf_command("channel", "A")
	session.hf_command("rack", "NET-01")
	session.advance(185.0)
	check(data.can_connect(), "Carrier lock plus ready rack permits registration")
	sats.contacts.set_receiver("ORB-01", false)
	check(session.satellite_data_command("connect", "SAT-01").accepted, "Begin registration")
	check(not session.hf_command("connect").accepted, "Active satellite reserves HF processor")
	session.advance(8.0)
	check(data.state == "FAILED" and not data.active(), "Carrier without remote receiver fails registration")
	check(session.hf_command("connect").accepted, "Failed registration releases rack")
	check(not session.satellite_data_command("connect", "SAT-01").accepted, "HF reservation prevents satellite registration")
	session.hf_command("disconnect")
	sats.contacts.set_receiver("ORB-01", true)
	check(session.satellite_data_command("connect", "SAT-01").accepted, "Register after release")
	session.advance(2.0)
	check(data.state == "REGISTERING", "Registration takes elapsed time")
	check(data.readings().rate_bps == 0 and data.network_rate() == 0, "Unverified session has no capacity")
	session.advance(1.0)
	check(data.state == "LINKED" and data.readings().last_upload.is_empty(), "Verified two-way session, no automatic transfer")
	var downlink_rate: int = data.readings().rate_bps
	check(downlink_rate > data.network_rate() and data.network_rate() > 0, "COMMS-001 first LINKED interval publishes native downlink and routed capacity")
	check(data.interval_bytes() == {"tx": 0, "rx": 0}, "Registration publishes capacity without native byte movement")
	var before_removed := state.export_state()
	check(not session.satellite_data_command("download", "SAT-01").accepted and state.export_state() == before_removed, "Retired download command rejected without mutation")
	session.advance(62.0)
	_check_satellite_snapshot(state, TimingFixture.new())
	check(data.readings().rate_bps > data.network_rate(), "Downlink has more capacity than uplink in the fixture")
	check(session.satellite_data_command("upload", "SAT-01").accepted, "Upload actual station diagnostics")
	check(data.readings().rate_bps == data.network_rate() and data.network_rate() > 0, "COMMS-001 upload immediately presents verified uplink capacity")
	check(data.interval_bytes() == {"tx": 0, "rx": 0} and data.readings().bytes == 0, "Requesting upload does not move bytes")
	session.advance(1.0)
	var upload_sample: Dictionary = state.communications_traffic().uplinks["SAT-01"]
	check(upload_sample.native_tx > 0 and upload_sample.native_rx == 0 and upload_sample.routed_tx == 0 and upload_sample.routed_rx == 0, "Satellite upload observation")
	session.advance(7.0)
	var uploaded: Dictionary = sats.contacts.uploaded_record("ORB-01", "SAT-01")
	check(data.readings().transfer == "ACKNOWLEDGED" and not uploaded.is_empty(), "Remote stores upload and acknowledges")
	check(data.readings().rate_bps > data.network_rate(), "Acknowledged upload returns display to downlink capacity")
	check(uploaded.payload.get_string_from_utf8().contains("MERIDIAN STATION"), "Actual diagnostic payload")
	check(not uploaded.payload.get_string_from_utf8().contains("component_health"), "No hidden component health in transmitted diagnostic record")
	session.advance(20.0)
	var second = sats.data_session("SAT-02")
	check(not second.can_connect(), "Overlapping pass cannot use reserved rack")
	check(session.satellite_data_command("rack", "SAT-02", "NET-02").accepted, "Assign separate processor")
	check(session.satellite_data_command("connect", "SAT-02").accepted, "Independent simultaneous session")
	session.advance(3.0)
	check(second.state == "LINKED" and data.state == "LINKED", "Both satellites linked")
	check(not session.satellite_data_command("rack", "SAT-01", "").accepted and not session.satellite_data_command("rack", "SAT-02", "").accepted, "Active satellite assignment cannot be removed")
	check(session.communications_command("stop", "NET-02").accepted, "Stop second processor")
	check(second.state == "LOST" and data.state == "LINKED", "Independent failure")
	var before_clear: Dictionary = sats.readings(state.scenario_seconds()).units["SAT-02"]
	check(session.satellite_data_command("rack", "SAT-02", "").accepted and second.rack.is_empty() and not second.can_connect(), "Inactive satellite assignment can be removed")
	var after_clear: Dictionary = sats.readings(state.scenario_seconds()).units["SAT-02"]
	check(after_clear.target == before_clear.target and after_clear.track_requested == before_clear.track_requested and after_clear.heater_mode == before_clear.heater_mode and after_clear.measurement == before_clear.measurement and data.state == "LINKED", "Clear preserves dish operation and other active session")
	check(not session.satellite_data_command("rack", "SAT-02", "").accepted, "Repeated satellite clear rejected")
	var end: int = sats.readings(state.scenario_seconds()).units["SAT-01"].prediction.end
	session.advance(float(end - state.scenario_seconds() - 2))
	var late_payload := PackedByteArray()
	late_payload.resize(100000)
	check(data.request_upload(late_payload, state.scenario_seconds()), "Late upload request")
	session.advance(2.0)
	check(data.state == "LOST" and data.readings().transfer == "INTERRUPTED", "Contact end interrupts unfinished transfer")
	check(data.readings().rate_bps == 0 and data.network_rate() == 0, "Contact loss clears verified capacity")
	var loss: Dictionary = state.communications_traffic().uplinks["SAT-01"]
	check(loss.native_tx == 0 and loss.native_rx == 0 and loss.routed_tx == 0 and loss.routed_rx == 0, "LOS interval contains no bytes")
	check(data.readings().last_upload.get("sequence", -1) == uploaded.sequence, "Prior acknowledged upload retained")
	check(state.external_comms_status == State.Status.FAULT, "Auxiliary satellite session does not restore normal network")
	session.free()

func _test_auxiliary_ride_through() -> void:
	var station := State.new(TimingFixture.new())
	station.electrical.set_solar_factor(0.0)
	station.electrical.set_connected("BAT-A", false)
	station.electrical.set_geothermal_factor(0.0)
	station.refresh_communications_power()
	check(station.communications.equipment_reading("HF-01").operation_state == "READY", "AUX bridges without interrupting ready equipment")
	station.advance(30.0)
	check(station.electrical.readings().auxiliary.remaining_seconds == 0, "AUX timeout follows station timeline")
	check(station.communications.equipment_reading("HF-01").power_state == "UNPOWERED", "Dependent equipment loses power when AUX times out")
	check(station.communications.equipment_reading("HF-01").powered_seconds == 30, "All buffered intervals credited once")

func _expired_aux_fixture() -> Session:
	var session := Session.new(TimingFixture.new())
	var state = session.state
	# Keep the original fixed 100 kW / 99 kW boundary: no charging transitions
	# and logistics base demand served ahead of the legacy comms/heat vector.
	LogisticsOwnerChecks.fully_charge_for_fixture(state.logistics, state.scenario_seconds())
	state.electrical.set_feeder_priority("FDR-01", 2)
	state.electrical.set_feeder_priority("FDR-03", 1)
	state.refresh_communications_power()
	check(session.communications_command("stop", "NET-02").accepted, "Start fixture with one powered rack")
	for id in ["BAT-A", "BAT-B"]:
		check(state.electrical.set_connected(id, false), "Isolate main battery " + id)
	check(state.electrical.set_power_setting("GT-02", "output_limit_kw", 39.0), "Limit normal supply to 99 kW")
	state.refresh_communications_power()
	session.advance(30.0)
	return session

func _test_atomic_communications_requests() -> void:
	var session := _expired_aux_fixture()
	var state = session.state
	var before: Dictionary = state.electrical.readings()
	var clock: int = state.scenario_seconds()
	check(before.demand_kw == 100.0 and is_equal_approx(before.auxiliary.normal_deficit_kw, 1.0) and before.auxiliary.episode and before.auxiliary.remaining_seconds == 0, "100 kW demand exhausts AUTO during the 1 kW normal deficit")
	check(state.communications.set_power_intent("NET-01", false) and state.communications.set_power_intent("NET-02", true), "Stage an equal-demand rack swap at one boundary")
	state.refresh_communications_power()
	var after: Dictionary = state.electrical.readings()
	check(after.demand_kw == before.demand_kw and is_equal_approx(after.auxiliary.normal_deficit_kw, before.auxiliary.normal_deficit_kw), "The completed rack swap preserves the shortage")
	check(after.auxiliary.episode and after.auxiliary.remaining_seconds == 0 and is_equal_approx(after.served_kw, 99.0), "ELEC-001 no intermediate recovery rearms expired AUTO")
	check(state.electrical.consumer_reading("NET-01").requested_kw == 0.0 and state.electrical.consumer_reading("NET-02").requested_kw == 2.0, "Both rack requests are committed")
	check(state.scenario_seconds() == clock and after.auxiliary.stored_kwh == before.auxiliary.stored_kwh and after.last_interval == before.last_interval, "Batch refresh preserves time, storage and the elapsed-interval audit")

	var stop := {"id": "NET-01", "requested_kw": 0.0, "minimum_kw": 0.0}
	var start := {"id": "NET-02", "requested_kw": 2.0, "minimum_kw": 2.0}
	for batch in [[stop, start], [start, stop]]:
		var control := _expired_aux_fixture()
		check(control.state.electrical.set_consumer_requests(batch), "Apply a complete rack demand vector")
		check(control.state.electrical.readings() == after, "Both batch orders match the station allocation and AUX state")
		control.free()

	var updates := [0]
	session.readings_changed.connect(func() -> void: updates[0] += 1)
	check(session.communications_command("stop", "NET-02").accepted, "Remove the remaining rack through an operator command")
	var recovered: Dictionary = state.electrical.readings()
	check(not recovered.auxiliary.episode and is_zero_approx(recovered.auxiliary.normal_deficit_kw) and updates[0] == 1, "A separately published normal recovery ends the episode immediately")
	check(session.communications_command("start", "NET-01").accepted, "Start a rack after recovery")
	var rearmed: Dictionary = state.electrical.readings()
	check(rearmed.auxiliary.remaining_seconds == 30 and is_equal_approx(rearmed.served_kw, 100.0) and updates[0] == 2, "A new deficit after recovery legitimately rearms AUTO")
	check(state.scenario_seconds() == clock and rearmed.auxiliary.stored_kwh == after.auxiliary.stored_kwh, "Individual operator commands publish without elapsed time or storage use")
	session.free()

func _test_electrical_diagnostics() -> void:
	var state := State.new(TimingFixture.new())
	var model = state.electrical
	var report := state.electrical_report()
	check(report.service.state == "SERVED" and report.condition.state == "HEALTHY" and report.resilience.state == "REDUCED", "Initial charging demand exceeds online generation but remains served")
	check(state.electrical_diagnostics.history().is_empty(), "No invented prehistory")
	check(report.isolated_kwh.B > 0.0 and report.usable_kwh.B == 0.0, "Isolated reserve separate")
	model.set_power_setting("GT-01", "output_limit_kw", 20.0)
	state.refresh_communications_power()
	report = state.electrical_report()
	check(report.condition.state == "HEALTHY" and report.service.state == "SERVED" and report.resilience.state == "REDUCED", "Policy cap not physical fault")
	model.set_equipment_health("GT-02", 0.5)
	state.refresh_communications_power()
	report = state.electrical_report()
	check(report.condition.state == "DEGRADED" and report.service.state == "SERVED", "Served despite degradation")
	var history := state.electrical_diagnostics.history()
	check(history.any(func(e: Dictionary) -> bool: return e.target == "GT-02" and e.channel == "CONDITION" and e.value == "DEGRADED"), "Degradation observed")
	check(history.all(func(e: Dictionary) -> bool: return e.scenario_seconds == state.scenario_seconds()), "Current boundary timestamps")
	state.refresh_communications_power()
	check(history == state.electrical_diagnostics.history(), "No duplicate events on stable refresh")
	model.set_local_aux_route("AUX-CTRL", "OFF")
	model.set_local_aux_energy("AUX-CTRL", 0.00001)
	state.advance(1.0)
	check(state.electrical_report().resilience.state == "CRITICAL", "Protected control reserve critical")
	history = state.electrical_diagnostics.history()
	check(history.any(func(e: Dictionary) -> bool: return e.target == "AUX-CTRL" and e.channel == "SUPPLY" and e.value == "INSUFFICIENT"), "Control loss observed")
	var last: int = history[-1].sequence
	history.clear()
	check(not state.electrical_diagnostics.history().is_empty(), "Detached history")
	for i in range(150):
		model.set_tie_closed(i % 2 == 0)
		state.refresh_communications_power()
	history = state.electrical_diagnostics.history()
	check(history.size() == 128 and history[-1].sequence > last and history[0].sequence < history[-1].sequence, "Bounded ordered history")

# Synthetic conditions test the framework without coupling it to equipment.
func _alert_condition(id: String, severity: int) -> Dictionary:
	return {"id": id, "severity": severity, "caption": id + " CONDITION",
		"description": "Synthetic observed condition", "equipment_id": "TEST-01",
		"destination": {"system": "test", "instrument": "register", "equipment": "TEST-01"}}

func _alert_keys(manager: Alerts) -> Array[String]:
	var keys: Array[String] = []
	for record in manager.readings():
		keys.append(record.key)
	return keys

func _test_alert_framework() -> void:
	var manager := Alerts.new()
	var warning := _alert_condition("W", Alerts.Severity.WARNING)
	var caution := _alert_condition("SAME", Alerts.Severity.CAUTION)
	var advisory := _alert_condition("SAME", Alerts.Severity.ADVISORY)
	check(manager.readings().is_empty(), "No invented active alerts")
	check(manager.replace_source_conditions("beta", [advisory, warning], 10), "First source accepted")
	check(manager.replace_source_conditions("alpha", [caution], 10), "Independent same-ID source accepted")
	check(_alert_keys(manager) == ["beta/W", "alpha/SAME", "beta/SAME"], "Severity ordering and source-scoped IDs")
	# Neither the producer's dictionary nor a readout may alias manager state.
	caution.destination.equipment = "MUTATED"
	var detached := manager.readings()
	detached[1].destination.equipment = "ALSO MUTATED"
	check(manager.readings()[1].destination.equipment == "TEST-01", "Detached alert input and output")
	caution = _alert_condition("SAME", Alerts.Severity.CAUTION)
	caution.description = "Updated observation"
	check(manager.replace_source_conditions("alpha", [caution], 11), "Stable condition update")
	var current: Dictionary = manager.readings()[1]
	check(current.raised_at == 10 and current.severity_changed_at == 10 and current.last_confirmed_at == 11 and current.description == "Updated observation", "Stable identity and lifecycle timestamps")
	caution.severity = Alerts.Severity.WARNING
	check(manager.replace_source_conditions("alpha", [caution], 11), "Same-time escalation")
	check(_alert_keys(manager) == ["alpha/SAME", "beta/W", "beta/SAME"], "Deterministic equal-severity tie break")
	check(manager.readings()[0].raised_at == 10 and manager.readings()[0].severity_changed_at == 11, "Escalation preserves first detection")
	caution.observation = Alerts.Observation.STALE
	caution.caption = "UNOBSERVED CHANGE"
	caution.severity = Alerts.Severity.ADVISORY
	check(manager.replace_source_conditions("alpha", [caution], 12), "Explicit stale observation retained")
	current = manager.readings()[0]
	check(current.observation == Alerts.Observation.STALE and current.severity == Alerts.Severity.WARNING and current.caption == "SAME CONDITION" and current.last_confirmed_at == 11, "Stale retains last confirmed details and severity")
	var before := manager.readings()
	check(not manager.replace_source_conditions("alpha", [caution, caution], 13), "Duplicate IDs rejected atomically")
	check(not manager.replace_source_conditions("alpha", [_alert_condition("X", 99)], 13), "Unknown severity rejected")
	check(not manager.replace_source_conditions("alpha", [{"id": "X"}], 13), "Malformed record rejected")
	check(not manager.replace_source_conditions("alpha", [], 11), "Older submission rejected")
	var unknown := _alert_condition("X", Alerts.Severity.CAUTION)
	unknown.observation = Alerts.Observation.STALE
	check(not manager.replace_source_conditions("alpha", [unknown], 13), "Unknown stale condition rejected")
	check(manager.readings() == before, "Invalid batches preserve previous conditions")
	caution = _alert_condition("SAME", Alerts.Severity.CAUTION)
	check(manager.replace_source_conditions("alpha", [caution], 13), "Confirmed de-escalation")
	current = manager.readings()[1]
	check(current.observation == Alerts.Observation.CONFIRMED and current.raised_at == 10 and current.severity_changed_at == 13 and current.last_confirmed_at == 13, "Re-observation restores confirmed state")
	check(manager.replace_source_conditions("alpha", [], 14), "Explicit empty submission clears its source")
	check(_alert_keys(manager) == ["beta/W", "beta/SAME"], "Other source unaffected and does not expire")
	check(manager.replace_source_conditions("alpha", [caution], 15), "Resolved condition can recur")
	check(manager.readings()[1].raised_at == 15, "Recurrence starts a new lifecycle")
	check(manager.replace_source_conditions("beta", [warning], 16), "Omitted condition clears only its own record")
	check(_alert_keys(manager) == ["beta/W", "alpha/SAME"], "Complete collection reconciliation")
	check(manager.replace_source_conditions("alpha", [], 16) and manager.replace_source_conditions("beta", [], 16) and manager.readings().is_empty(), "All conditions resolved")

func _test_alert_boundaries() -> void:
	var session := Session.new(TimingFixture.new())
	var state = session.state
	var fixture := {"calls": 0, "conditions": [_alert_condition("TEST", Alerts.Severity.CAUTION)]}
	var collector := func() -> Array:
		fixture.calls += 1
		return fixture.conditions
	check(_find_alert(state, "synthetic/TEST").is_empty(), "No synthetic source before registration")
	check(state.register_alert_source("synthetic", collector), "Explicit source registration")
	check(not state.register_alert_source("synthetic", collector), "Duplicate source registration rejected")
	check(fixture.calls == 1 and _find_alert(state, "synthetic/TEST").raised_at == state.scenario_seconds(), "Initial sample at station time")
	session.advance(0.5)
	check(fixture.calls == 1, "No sampling on fractional update")
	session.advance(2.5)
	check(fixture.calls == 4 and _find_alert(state, "synthetic/TEST").last_confirmed_at == state.scenario_seconds(), "Sample each completed interval")
	var clock: int = state.scenario_seconds()
	fixture.conditions = [_alert_condition("TEST", Alerts.Severity.WARNING)]
	var observed := {"severity": 0}
	session.readings_changed.connect(func() -> void:
		observed.severity = _find_alert(state, "synthetic/TEST").get("severity", 0))
	check(session.electrical_command("open", "FDR-01").accepted, "Accepted command for boundary test")
	check(fixture.calls == 5 and state.scenario_seconds() == clock and observed.severity == Alerts.Severity.WARNING, "Alerts reconciled before command notification, without time integration")
	check(not session.electrical_command("invalid", "FDR-01").accepted and fixture.calls == 5, "Rejected command does not resample")
	fixture.conditions = []
	session.advance(1.0)
	check(fixture.calls == 6 and _find_alert(state, "synthetic/TEST").is_empty() and observed.severity == 0, "Resolved condition clears before tick notification")
	var independent := State.new(TimingFixture.new())
	check(_find_alert(independent, "synthetic/TEST").is_empty(), "No alert state shared between station instances")
	session.free()

func _find_alert(state: State, key: String) -> Dictionary:
	for record in state.alerts.readings():
		if record.key == key:
			return record
	return {}

func _test_production_alerts() -> void:
	var state := State.new(TimingFixture.new())
	var model = state.electrical
	var outage := _find_alert(state, "station/EXTERNAL_COMMS")
	check(outage.get("severity") == Alerts.Severity.ADVISORY and outage.get("raised_at") == state.scenario_seconds(), "Known external outage reported at first observation")
	check(_find_alert(state, "communications.antenna/SAT-01/ICE").get("severity") == Alerts.Severity.CAUTION and _find_alert(state, "communications.antenna/SAT-02/ICE").is_empty(), "Initial observed icing only on SAT-01")
	check(_find_alert(state, "electrical/POWER/SUPPLY").is_empty(), "Served normal demand no warning")
	# Deliberate feeder isolation is not a connected-load supply deficit.
	model.set_connected("FDR-01", false)
	state.refresh_communications_power()
	check(_find_alert(state, "electrical/POWER/SUPPLY").is_empty(), "Intentional isolated load alone does not raise supply warning")
	model.set_connected("FDR-01", true)
	state.refresh_communications_power()
	var deficit_state := State.new(TimingFixture.new())
	deficit_state.electrical.set_solar_factor(0.0)
	deficit_state.electrical.set_connected("BAT-A", false)
	deficit_state.electrical.set_geothermal_factor(0.0)
	deficit_state.refresh_communications_power()
	var supply := _find_alert(deficit_state, "electrical/POWER/SUPPLY")
	check(supply.get("severity") == Alerts.Severity.WARNING, "Normal supply deficit warns during auxiliary ride-through")
	deficit_state.advance(30.0)
	check(_find_alert(deficit_state, "electrical/POWER/SUPPLY").get("caption") == "POWER DEFICIT" and _find_alert(deficit_state, "electrical/POWER/SUPPLY").get("raised_at") == supply.get("raised_at"), "Auxiliary timeout retains aggregate warning identity")
	deficit_state.electrical.set_geothermal_factor(1.0)
	deficit_state.refresh_communications_power()
	check(_find_alert(deficit_state, "electrical/POWER/SUPPLY").is_empty(), "Restored normal supply clears warning")
	model.set_equipment_health("GT-02", 0.0)
	state.refresh_communications_power()
	check(_find_alert(state, "electrical/GT-02/CONDITION").get("severity") == Alerts.Severity.CAUTION, "Generator fault reported from assessment")
	model.set_equipment_health("GT-02", 1.0)
	state.refresh_communications_power()
	check(_find_alert(state, "electrical/GT-02/CONDITION").is_empty(), "Generator recovery clears")
	model.set_power_setting("BAT-A", "reserve_pct", 40.0)
	var bank: Dictionary = model.readings().banks[0]
	model.set_battery_energy(bank.id, bank.reserve_kwh + bank.capacity_kwh * 0.24)
	state.refresh_communications_power()
	var key: String = "electrical/" + bank.id + "/RESERVE"
	check(_find_alert(state, key).get("severity") == Alerts.Severity.CAUTION, "Low usable reserve, not raw SOC")
	model.set_battery_energy(bank.id, bank.reserve_kwh + bank.capacity_kwh * 0.27)
	state.refresh_communications_power()
	check(not _find_alert(state, key).is_empty(), "Reserve caution hysteresis")
	model.set_battery_energy(bank.id, bank.reserve_kwh + bank.capacity_kwh * 0.31)
	state.refresh_communications_power()
	check(_find_alert(state, key).is_empty(), "Reserve recovers beyond clear threshold")
	var ctrl: Dictionary = {}
	for local in model.readings().local_auxiliary:
		if local.id == "AUX-CTRL":
			ctrl = local
	model.set_local_aux_route("AUX-CTRL", "OFF")
	model.set_local_aux_energy("AUX-CTRL", ctrl.capacity_kwh * 0.20)
	state.refresh_communications_power()
	var control_key := "electrical/AUX-CTRL/RESERVE"
	var initial := _find_alert(state, control_key)
	check(initial.get("severity") == Alerts.Severity.CAUTION, "Low protected reserve")
	model.set_local_aux_energy("AUX-CTRL", ctrl.capacity_kwh * 0.08)
	state.refresh_communications_power()
	check(_find_alert(state, control_key).get("severity") == Alerts.Severity.WARNING and _find_alert(state, control_key).get("raised_at") == initial.get("raised_at"), "Control reserve escalates same identity")
	model.set_local_aux_energy("AUX-CTRL", ctrl.capacity_kwh * 0.20)
	state.refresh_communications_power()
	check(_find_alert(state, control_key).get("severity") == Alerts.Severity.CAUTION, "Control reserve de-escalates")
	model.set_local_aux_energy("AUX-CTRL", ctrl.capacity_kwh)
	state.refresh_communications_power()
	check(_find_alert(state, control_key).is_empty(), "Control reserve recovery clears")
	state.external_comms_status = State.Status.NO_TELEMETRY
	state.refresh_communications_power()
	check(_find_alert(state, "station/EXTERNAL_COMMS").get("observation") == Alerts.Observation.STALE, "External outage stale, not restored")
	state.external_comms_status = State.Status.NOMINAL
	state.refresh_communications_power()
	check(_find_alert(state, "station/EXTERNAL_COMMS").is_empty(), "Confirmed normal service clears")
	# Power loss suppresses telemetry, not previously observed ice.
	state.set_communications_power("SAT-01", false)
	check(_find_alert(state, "communications.antenna/SAT-01/ICE").get("observation") == Alerts.Observation.STALE, "Ice retained stale when terminal off")
	var session := Session.new(TimingFixture.new())
	var comms = session.state.communications
	var post_key := "communications.electronics/SAT-01/POST/drive"
	comms.set_component_health("SAT-01", "drive", false)
	session.state.refresh_communications_power()
	check(_find_alert(session.state, post_key).is_empty(), "Latent component health does not raise alert")
	check(session.communications_command("post", "SAT-01").accepted, "Start observed POST")
	session.advance(13.0)
	check(_find_alert(session.state, post_key).get("severity") == Alerts.Severity.CAUTION, "Confirmed drive POST fault")
	comms.set_component_health("SAT-01", "drive", true)
	comms.set_component_health("SAT-01", "modem", false)
	session.communications_command("post", "SAT-01")
	session.advance(9.0)
	check(_find_alert(session.state, post_key).get("observation") == Alerts.Observation.STALE, "Earlier failed drive check not rerun after modem abort")
	check(not _find_alert(session.state, "communications.electronics/SAT-01/POST/modem").is_empty(), "Confirmed critical POST fault")
	comms.set_component_health("SAT-01", "modem", true)
	session.communications_command("post", "SAT-01")
	session.advance(13.0)
	check(_find_alert(session.state, post_key).is_empty() and _find_alert(session.state, "communications.electronics/SAT-01/POST/modem").is_empty(), "Successful rerun clears observed faults")
	session.satellite_command("heater", "SAT-01", "DE-ICE")
	session.advance(240.0)
	check(_find_alert(session.state, "communications.antenna/SAT-01/ICE").is_empty(), "Observed thaw clears ice interlock")
	session.free()

func _set_hf_battery_runtime(state: State, seconds: float) -> void:
	var request: float = state.electrical.consumer_reading("HF-01").requested_kw
	var energy := request * seconds / 3600.0 / ElectricalConfig.BATTERY_EFFICIENCY
	check(state.electrical.set_battery_energy("BAT-A", energy), "Set HF-only battery runtime")

func _hf_post_power_fixture(seconds: float) -> Session:
	var session := Session.new(TimingFixture.new())
	var state = session.state
	for unit in state.communications.readings():
		if unit.id != "HF-01":
			session.communications_command("stop", unit.id)
	for id in ["SAT-01", "SAT-02"]:
		state.satellites.set_heater(id, "OFF")
	state.electrical.set_consumer_request("RESIDUAL", 0.0)
	state.electrical.set_connected("FDR-03", false)
	state.electrical.set_solar_factor(0.0)
	state.electrical.set_auxiliary_setting("aux_mode", "ISOLATED")
	state.electrical.set_local_aux_route("AUX-CTRL", "OFF")
	for id in ["GT-01", "GT-02"]:
		state.electrical.set_generator_running_for_scenario(id, false)
	_set_hf_battery_runtime(state, seconds)
	state.refresh_communications_power()
	state.communications.set_component_health("HF-01", "receiver", false)
	check(session.communications_command("post", "HF-01").accepted, "Start POST on HF-only battery supply")
	return session

func _test_post_at_power_loss() -> void:
	var session := _hf_post_power_fixture(9.0)
	var state = session.state
	session.advance(8.0)
	check(_find_alert(state, HF_RECEIVER_ALERT).is_empty(), "POST alert waits for the receiver result")
	var published: Array[int] = []
	session.readings_changed.connect(func() -> void:
		published.append(_find_alert(state, HF_RECEIVER_ALERT).get("observation", -1)))
	session.advance(1.0)
	var hf: Dictionary = state.communications.equipment_reading("HF-01")
	var alert := _find_alert(state, HF_RECEIVER_ALERT)
	check(hf.last_interval_powered and hf.power_state == "UNPOWERED" and hf.tests[-1].result == "FAIL", "Receiver test completed on the final powered second")
	check(published == [Alerts.Observation.STALE] and alert.get("last_confirmed_at") == state.scenario_seconds() and alert.get("raised_at") == state.scenario_seconds(), "ALERT-001 publishes only the stale view of the new boundary failure")
	session.advance(1.0)
	check(_find_alert(state, HF_RECEIVER_ALERT) == alert, "Unpowered follow-up preserves failure and observation time")
	session.free()

	session = _hf_post_power_fixture(10.0)
	state = session.state
	session.advance(9.0)
	check(_find_alert(state, HF_RECEIVER_ALERT).get("observation") == Alerts.Observation.CONFIRMED, "One extra powered second leaves the failure current")
	state.communications.set_component_health("HF-01", "receiver", true)
	_set_hf_battery_runtime(state, 9.0)
	check(session.communications_command("post", "HF-01").accepted, "Start healthy receiver retest")
	check(_find_alert(state, HF_RECEIVER_ALERT).get("observation") == Alerts.Observation.STALE, "Retest preserves the unresolved prior failure")
	session.advance(9.0)
	hf = state.communications.equipment_reading("HF-01")
	check(hf.last_interval_powered and hf.power_state == "UNPOWERED" and hf.tests[-1].result == "PASS", "Receiver retest passed on the final powered second")
	check(_find_alert(state, HF_RECEIVER_ALERT).is_empty(), "ALERT-001 completed pass clears the previous failure despite power loss")
	session.free()

func _test_alert_collectors_read_only() -> void:
	for read_between_samples in [false, true]:
		var state := State.new(TimingFixture.new())
		var observer = state.electrical_diagnostics
		state.electrical.set_battery_energy("BAT-A", 24.0)
		observer.observe(state.electrical.readings(), state.scenario_seconds())
		if read_between_samples:
			var conditions: Array[Dictionary] = observer.alert_conditions()
			for condition in conditions:
				if condition.id == "BAT-A/RESERVE":
					condition.destination.clear()
			check(observer.alert_conditions().any(func(condition: Dictionary) -> bool: return condition.id == "BAT-A/RESERVE" and not condition.destination.is_empty()), "Electrical alert collection is detached")
		state.electrical.set_battery_energy("BAT-A", 27.0)
		observer.observe(state.electrical.readings(), state.scenario_seconds() + 1)
		check(observer.alert_conditions().any(func(condition: Dictionary) -> bool: return condition.id == "BAT-A/RESERVE"), "ALERT-003 sampled reserve hysteresis is independent of intervening reads")

	var station := State.new(TimingFixture.new())
	station.external_comms_status = State.Status.NOMINAL
	var pending := station._station_alert_conditions()
	check(pending.size() == 1, "A collector call leaves the last observed outage in place until sampling")
	station.external_comms_status = State.Status.NO_TELEMETRY
	station.refresh_communications_power()
	check(_find_alert(station, "station/EXTERNAL_COMMS").get("observation") == Alerts.Observation.STALE, "ALERT-003 reading during an unsampled change cannot clear the outage")

# Slice 2A value-contract regressions. These records are detached; live
# authorization, world conditions and save schemas are unchanged in this pass.
func _test_network_connection_records() -> void:
	var world := Infrastructure.new(OrbitCatalogue.new(true))
	var known := Infrastructure.directory_for(OrbitCatalogue.new())
	check(ConnectionRecords.edge_kind(known, "T04") == "GROUND", "Stable ground edge identity")
	check(ConnectionRecords.edge_kind(known, "X01") == "ORBITAL" and ConnectionRecords.edge_kind(known, "S01W") == "ORBITAL", "Classify orbital hops")
	check(ConnectionRecords.edge_kind(known, "MISSING").is_empty(), "Reject unknown edge")
	var actual := ConnectionRecords.remote_record(world.directory(), "T04", "ABSENT")
	var intent := ConnectionRecords.local_record(known, "T04", "ENABLED")
	check(actual == {"edge": "T04", "state": "ABSENT"}, "Actual logical configuration separate from physical fault")
	check(intent == {"edge": "T04", "desired": "ENABLED", "observed": "UNKNOWN", "observed_at": -1, "observed_sequence": -1}, "Intent does not establish remote state")
	check(world.set_edge_enabled("T04", false) and not world.edge_available("T04", 259200), "Injected physical T04 failure remains independent")
	check(world.set_edge_enabled("T04", true) and world.edge_available("T04", 259200) and actual.state == "ABSENT", "Physical repair does not create logical configuration")
	var removal := ConnectionRecords.local_record(known, "T04", "REMOVE", "ENABLED", 259200, 1)
	check(removal.desired == "REMOVE" and removal.observed == "ENABLED", "Unconfirmed removal retains earlier observation")
	check(ConnectionRecords.local_record(known, "T04", "ENABLED", "UNKNOWN", 0).is_empty(), "Unknown observation has no received time")
	check(ConnectionRecords.local_record(known, "T04", "ENABLED", "ENABLED", -1).is_empty(), "Observed configuration requires received time")
	check(ConnectionRecords.remote_record(known, "T04", "UNKNOWN").is_empty(), "Unknown is not actual remote state")
	check(ConnectionRecords.remote_record(known, "MISSING", "ENABLED").is_empty(), "Remote identity must be compatible")

	var hf := ConnectionRecords.binding(known, "HF-01", "RLY-01", "NET-01", "A")
	var heo := ConnectionRecords.binding(known, "SAT-LR", "HEO-001", "NET-02", "", "SAT-01")
	var leo := ConnectionRecords.binding(known, "SAT-01", "LEO-001", "NET-02")
	check(not hf.is_empty() and not heo.is_empty() and not leo.is_empty(), "Native binding identity")
	check(ConnectionRecords.binding(known, "SAT-01", "HEO-001", "NET-02").is_empty(), "Standard terminal rejects HEO binding")
	check(ConnectionRecords.binding(known, "SAT-LR", "LEO-001", "NET-02", "", "SAT-01").is_empty(), "Coupled terminal rejects LEO binding")
	check(ConnectionRecords.binding(known, "HF-01", "RLY-01", "NET-01", "B").is_empty(), "HF incompatible channel")
	check(ConnectionRecords.binding(known, "SAT-LR", "HEO-001", "", "", "SAT-01").is_empty(), "Empty rack invalid")
	check(ConnectionRecords.bridge_identity(known, hf, ["RLY-01", "RLY-04"], ["T04"]).is_empty(), "Ground-only HF is not an orbital bridge")
	var direct := ConnectionRecords.bridge_identity(known, leo, ["LEO-001"], [])
	check(not direct.is_empty() and direct.orbital_hops.is_empty(), "Direct orbital access has stable bridge identity")
	var path := ["HEO-001", "LEO-001", "WX-01"]
	var hops := ["X01", "S01W"]
	var bridge := ConnectionRecords.bridge_record(known, heo, path, hops, "ACTIVE_INTENT")
	check(not bridge.is_empty() and bridge.orbital_hops == [["X01", "HEO-001", "LEO-001"], ["S01W", "LEO-001", "WX-01"]], "Ordered directed orbital hops")
	if bridge.is_empty():
		return
	var dormant := ConnectionRecords.bridge_record(known, heo, path, hops, "DORMANT")
	check(not dormant.is_empty() and dormant.key == bridge.key and dormant.activation != bridge.activation, "Activation separate from stable identity")
	var swapped := ConnectionRecords.binding(known, "SAT-LR", "HEO-001", "NET-02", "", "SAT-02")
	var changed_rack := ConnectionRecords.binding(known, "SAT-LR", "HEO-001", "NET-01", "", "SAT-01")
	check(not swapped.is_empty() and ConnectionRecords.bridge_identity(known, swapped, path, hops).get("key", "") != bridge.key and not ConnectionRecords.bridge_identity(known, swapped, path, hops).is_empty(), "Role change creates distinct binding")
	check(not changed_rack.is_empty() and ConnectionRecords.bridge_identity(known, changed_rack, path, hops).get("key", "") != bridge.key and not ConnectionRecords.bridge_identity(known, changed_rack, path, hops).is_empty(), "Rack change creates distinct binding")
	check(ConnectionRecords.bridge_identity(known, heo, path, ["S01W", "X01"]).is_empty(), "Reject disconnected hop order")
	check(ConnectionRecords.bridge_identity(known, heo, ["HEO-001", "LEO-001", "HEO-001"], ["X01", "X01"]).is_empty(), "Reject cycles")
	check(ConnectionRecords.bridge_identity(known, heo, ["HEO-001", "LEO-001", "WX-01", "RLY-02"], ["X01", "S01W", "T03"]).is_empty(), "Reject forwarding through service-only endpoint")
	check(ConnectionRecords.bridge_identity(known, hf, path, hops).is_empty(), "Reject path starting at different uplink target")
	# Ground forwarding changes do not create a new orbital bridge identity.
	var from_hf := ConnectionRecords.bridge_identity(known, hf,
		["RLY-01", "RLY-02", "RLY-03", "LEO-001"], ["T05", "T02", "S01R"])
	check(not from_hf.is_empty() and from_hf.orbital_hops == [["S01R", "RLY-03", "LEO-001"]], "Ground prefix omitted from orbital identity")
	var alternate := known.duplicate(true)
	alternate.edges["TEST-GROUND"] = {"a": "RLY-01", "b": "RLY-03"}
	var alternate_bridge := ConnectionRecords.bridge_identity(alternate, hf,
		["RLY-01", "RLY-03", "LEO-001"], ["TEST-GROUND", "S01R"])
	check(not alternate_bridge.is_empty() and not from_hf.is_empty() and alternate_bridge.key == from_hf.key, "Alternate ground path preserves orbital bridge identity")
	# Directory withdrawal is local knowledge only.
	var ids := OrbitCatalogue.new().ids()
	ids.erase("orbital-001")
	var revised := Infrastructure.directory_for(OrbitCatalogue.new(false, ids))
	check(ConnectionRecords.bridge_identity(revised, heo, path, hops).is_empty(), "Withdrawn known node cannot construct bridge")
	check(not ConnectionRecords.remote_record(world.directory(), "X01", "ENABLED").is_empty(), "Actual compatibility survives local withdrawal")
	heo.rack = "CHANGED"
	check(bridge.binding.rack == "NET-02", "Record detaches caller-owned binding")

# Detached delivery/acknowledgment boundary tests. Calls to receive_delivered
# and receive_ack explicitly represent completed transport deliveries; they
# do not pretend to exercise RF, time stepping or byte budgets.
func _test_network_configuration_operations() -> void:
	var world := Infrastructure.new(OrbitCatalogue.new(true))
	var known := Infrastructure.directory_for(OrbitCatalogue.new())
	var remote := RemoteConfiguration.new(world.directory())
	var local := LocalConfiguration.new(known)
	var now := 259200
	check(world.set_edge_enabled("T04", false), "Inject physical fault separately from configuration")
	check(remote.state("T04") == "ABSENT" and local.edge_reading("T04").configuration.is_empty(), "Initially reconstructed network is empty")
	check(remote.state("NOT-KNOWN").is_empty(), "Unknown actual identity rejected")
	var request := local.request_change("T04", "ENABLED")
	if request.is_empty():
		check(false, "Queue compatible operation")
		return
	check(remote.state("T04") == "ABSENT" and not local.configured_for_use("T04"), "Queue changes intent only")
	check(local.request_change("T04", "REMOVE").is_empty(), "Conflicting operation serialized")
	var sent := local.dispatch("T04", now)
	check(sent == request and local.dispatch("T04", now).is_empty(), "Single dispatch per in-flight attempt")
	var ack := remote.receive_delivered(sent, now + 2)
	if ack.is_empty():
		check(false, "Receive modeled remote delivery")
		return
	check(remote.state("T04") == "ENABLED" and not local.configured_for_use("T04"), "Remote commit not local confirmation")
	check(not world.edge_available("T04", now), "Detached logical commit does not alter physical world")
	check(local.interrupt("T04", int(request.sequence), 1), "Lost acknowledgment marks uncertain")
	check(local.edge_reading("T04").operation.phase == "UNCERTAIN" and local.edge_reading("T04").configuration.observed == "UNKNOWN", "Lost acknowledgment not inferred failure or success")
	check(local.request_change("T04", "DISABLED").is_empty(), "Uncertain operation blocks conflicting mutation")
	check(local.dispatch("T04", now + 5) == request, "Retry preserves operation identity")
	check(local.edge_reading("T04").operation.attempt == 2 and not local.interrupt("T04", int(request.sequence), 1), "Stale timeout cannot interrupt new attempt")
	var duplicate := remote.receive_delivered(request, now + 6)
	check(duplicate == ack and remote.export_records().size() == 1, "Duplicate returns original commit without new remote mutation")
	var wrong := ack.duplicate(true)
	wrong.state = "DISABLED"
	check(not local.receive_ack(wrong, now + 7), "Wrong result not accepted")
	wrong = ack.duplicate(true)
	wrong.committed_at = now + 100
	check(not local.receive_ack(wrong, now + 7), "Future acknowledgment rejected")
	check(local.receive_ack(duplicate, now + 7) and local.configured_for_use("T04"), "Received matching ACK enables local configured use")
	check(not local.receive_ack(ack, now + 8), "Duplicate ACK cannot create a new observation")
	check(local.request_change("T04", "ENABLED").is_empty(), "Confirmed same-state request is no-op")
	var disable := local.request_change("T04", "DISABLED")
	check(not disable.is_empty() and not local.configured_for_use("T04") and remote.state("T04") == "ENABLED", "Disable immediately bars local use, not remote truth")
	var disabled := remote.receive_delivered(local.dispatch("T04", now + 9), now + 10)
	check(not disabled.is_empty() and local.receive_ack(disabled, now + 11), "Disable confirmed by delivery and ACK")
	check(remote.state("T04") == "DISABLED" and local.edge_reading("T04").configuration.observed == "DISABLED", "Retained disabled configuration")
	check(remote.receive_delivered(request, now + 12).is_empty() and remote.state("T04") == "DISABLED", "Delayed older operation cannot undo disable")
	var remove := local.request_change("T04", "REMOVE")
	var removed := remote.receive_delivered(local.dispatch("T04", now + 13), now + 14)
	check(not removed.is_empty() and local.interrupt("T04", int(remove.get("sequence", -1)), 1), "Removal ACK lost after remote effect")
	check(remote.state("T04") == "ABSENT" and local.edge_reading("T04").configuration.desired == "REMOVE", "Retain uncertain deletion intent")
	check(local.dispatch("T04", now + 15) == remove and local.receive_ack(remote.receive_delivered(remove, now + 16), now + 17), "Retry deletion reconciles without duplicating mutation")
	check(local.edge_reading("T04").configuration.is_empty() and remote.export_records().size() == 1, "Confirmed removal leaves bounded remote tombstone")
	check(remote.receive_delivered(disable, now + 18).is_empty(), "Tombstone rejects obsolete replay")
	var changed := remove.duplicate(true)
	changed.desired = "ENABLED"
	check(remote.receive_delivered(changed, now + 18).is_empty(), "Sequence reuse with different action rejected")
	check(not local.receive_ack(removed, now + 18), "Stale removal ACK ignored")
	var reused := remove.duplicate(true)
	reused.edge = "T02"
	check(remote.receive_delivered(reused, now + 18).is_empty(), "Reject retained sequence reused on another edge")

	# Explicitly configured shared orbital edges are not separate remote
	# copies for each local bridge. No hidden relay or satellite gets exposed.
	for edge in ["X01", "S01W", "S01R"]:
		var operation := local.request_change(edge, "ENABLED")
		check(not operation.is_empty(), "Queue orbital hop " + edge)
		var result := remote.receive_delivered(local.dispatch(edge, now + 20), now + 21)
		check(local.receive_ack(result, now + 22), "Confirm orbital hop " + edge)
	var first := ConnectionRecords.binding(known, "SAT-LR", "HEO-001", "NET-01", "", "SAT-01")
	var second := ConnectionRecords.binding(known, "SAT-01", "LEO-001", "NET-02")
	var nodes := ["HEO-001", "LEO-001", "WX-01"]
	var edges := ["X01", "S01W"]
	var untouched := local.export_records()
	check(local.activate_bridge(first, nodes, edges, {}).is_empty() and local.export_records() == untouched, "Missing current binding rejects activation atomically")
	var hf := ConnectionRecords.binding(known, "HF-01", "RLY-01", "NET-01", "A")
	check(local.configured_for_use("S01R") and local.activate_bridge(hf, ["RLY-01", "RLY-02", "RLY-03", "LEO-001"], ["T05", "T02", "S01R"], {"HF-01": hf}).is_empty(), "Confirmed orbital hop cannot bypass unconfirmed ground prefix")
	var a := local.activate_bridge(first, nodes, edges, {"SAT-LR": first})
	check(not a.is_empty(), "Activate explicitly confirmed bridge")
	# Equipment change is an explicit event before a new binding is selected.
	local.invalidate_uplink("SAT-LR")
	var b := local.activate_bridge(second, ["LEO-001", "WX-01"], ["S01W"], {"SAT-01": second})
	if a.is_empty() or b.is_empty():
		check(false, "Retain distinct bridge bindings")
		return
	check(a != b and local.bridge_reading(a).activation == "DORMANT", "Old binding remains dormant after equipment invalidation")
	check(local.disable_bridge(a) and local.bridge_reading(b).activation == "ACTIVE_INTENT", "Disable one bridge without disabling other shared edge use")
	check(local.configured_for_use("S01W") and remote.state("S01W") == "ENABLED", "Bridge disable does not mutate shared remote edge")
	check(local.activate_bridge(first, nodes, edges, {"SAT-LR": first}) == a, "Explicit activation reuses identity")
	var changed_binding := ConnectionRecords.binding(known, "SAT-LR", "HEO-001", "NET-02", "", "SAT-02")
	var changed_key := local.activate_bridge(changed_binding, nodes, edges, {"SAT-LR": changed_binding})
	check(not changed_key.is_empty() and changed_key != a and local.bridge_reading(a).activation == "DORMANT", "Different binding on same uplink invalidates earlier activation")
	check(local.activate_bridge(first, nodes, edges, {"SAT-LR": first}) == a and local.bridge_reading(changed_key).activation == "DORMANT", "Explicit return does not reactivate other bindings")
	check(local.remove_bridge(changed_key) and local.bridge_reading(changed_key).is_empty() and not local.remove_bridge(changed_key), "Remove dormant bridge locally")
	check(local.configured_for_use("S01W") and local.bridge_reading(b).activation == "ACTIVE_INTENT", "Bridge removal leaves shared configuration intact")
	var direct := local.activate_bridge(second, ["LEO-001"], [], {"SAT-01": second})
	check(not direct.is_empty() and local.remove_bridge(direct) and local.bridge_reading(direct).is_empty(), "Direct satellite bridge is removable without a remote edge")
	var orbital_remove := local.request_change("S01W", "REMOVE")
	check(not orbital_remove.is_empty() and not local.configured_for_use("S01W"), "Global edge removal bars shared use")
	check(local.bridge_reading(a).activation == "DISABLED" and local.bridge_reading(b).activation == "DISABLED", "Global edge removal disables all dependent bridges")
	check(local.activate_bridge(first, nodes, edges, {"SAT-LR": first}).is_empty(), "Cannot activate with unresolved hop")
	check(local.remove_bridge(b) and local.edge_reading("S01W").operation.request == orbital_remove, "Removing bridge retains unresolved remote operation")
	var in_flight := local.dispatch("S01W", now + 23)
	var remote_ack := remote.receive_delivered(in_flight, now + 24)
	var ids := OrbitCatalogue.new().ids()
	ids.erase("orbital-001")
	var revised := Infrastructure.directory_for(OrbitCatalogue.new(false, ids))
	local.replace_known_directory(revised)
	check(local.edge_reading("S01W").is_empty() and local.bridge_reading(a).is_empty(), "Catalogue withdrawal quarantines identities")
	check(local.dispatch("S01W", now + 25).is_empty() and not local.receive_ack(remote_ack, now + 25), "No dispatch or observation for withdrawn edge")
	check(remote.state("S01W") == "ABSENT", "Withdrawal does not undo remote removal")
	local.replace_known_directory(known)
	check(local.edge_reading("S01W").operation.phase == "UNCERTAIN" and local.bridge_reading(a).activation == "DISABLED", "Rediscovery preserves unresolved intent without reactivation")
	check(local.dispatch("S01W", now + 26) == orbital_remove and local.receive_ack(remote.receive_delivered(orbital_remove, now + 27), now + 28), "Reconcile exact operation after rediscovery")
	var snapshot := remote.export_records()
	snapshot["X01"].state = "ABSENT"
	check(remote.state("X01") == "ENABLED", "Remote export detached")
	var reading := local.bridge_reading(a)
	reading.activation = "ACTIVE_INTENT"
	check(local.bridge_reading(a).activation == "DISABLED", "Local reading detached")

# Exercise complete owner/save-file integration at the delivery boundary.
# This intentionally injects delivered requests/ACKs; actual RF and chain
# timing are covered by the future transport implementation, not this test.
func _test_network_configuration_persistence() -> void:
	var live := Session.new()
	var state := live.state
	var now := state.scenario_seconds()
	var local := state.network.configuration
	var world := state.external_world
	check(world.configured_edge_state("T04") == "ABSENT" and local.export_records().records.is_empty(), "Reconstruction owner starts empty")
	check(live.satellite_command("mode", "SAT-01", "LONG RANGE").accepted, "Persistence fixture shared mode")
	check(live.satellite_command("target", "SAT-01", "HEO-001").accepted, "Persistence fixture target")
	check(live.satellite_data_command("rack", "SAT-01", "NET-01").accepted, "Persistence fixture rack")
	check(live.satellite_command("track", "SAT-01").accepted, "Persistence fixture tracking")
	var bindings := state.network_bindings()
	check(bindings.has("SAT-LR"), "Shared equipment binding from owner")
	for edge in ["X01", "S01W"]:
		var request := local.request_change(edge, "ENABLED")
		check(not request.is_empty(), "Persistence fixture queue " + edge)
		var ack := world.receive_connection_request(local.dispatch(edge, now), now)
		check(local.receive_ack(ack, now), "Persistence fixture confirm " + edge)
	var key := state.activate_network_bridge("SAT-LR", ["HEO-001", "LEO-001", "WX-01"], ["X01", "S01W"])
	if key.is_empty():
		check(false, "Persistence fixture active bridge")
		live.free()
		return
	var before_activation := local.export_records()
	check(state.activate_network_bridge("SAT-01", ["LEO-001"], []).is_empty() and local.export_records() == before_activation, "Coupled mode rejects ordinary bridge without mutation")
	check(state.activate_network_bridge("SAT-LR", ["HEO-002"], []).is_empty() and local.export_records() == before_activation, "Reject stale target without mutation")
	var pending := local.request_change("T02", "ENABLED")
	var remote_ack := world.receive_connection_request(local.dispatch("T02", now), now)
	check(not remote_ack.is_empty() and local.interrupt("T02", int(pending.get("sequence", -1)), 1), "Remote commits before lost ACK")
	check(not local.configured_for_use("T02") and world.configured_edge_state("T02") == "ENABLED", "Different actual and known state before save")
	check(not state.network.readings().edges["T02"].configured, "Unreceived ACK cannot enable forwarding")
	check(not local.request_change("T04", "ENABLED").is_empty(), "Independent queued operation")
	var independent := local.request_change("T03", "ENABLED")
	check(not independent.is_empty() and not local.dispatch("T03", now).is_empty() and local.interrupt("T03", independent.sequence, 1), "Independent interrupted operation without delivery")
	var snapshot: Dictionary = bytes_to_var(var_to_bytes(state.export_state()))
	var copy := State.new()
	var problem := copy.restore_candidate(snapshot)
	check(problem.is_empty() and copy.export_state() == snapshot, "Restore nonempty configuration owners exactly: " + problem)
	if not problem.is_empty():
		live.free()
		return
	check(copy.network.configuration.edge_reading("T02").operation.phase == "UNCERTAIN" and not copy.network.configuration.configured_for_use("T02"), "Restore no fabricated ACK")
	check(copy.network.configuration.edge_reading("T04").operation.phase == "QUEUED" and copy.network.configuration.edge_reading("T03").operation.phase == "UNCERTAIN", "Independent operation phases restored")
	check(copy.network.configuration.bridge_reading(key).activation == "ACTIVE_INTENT", "Restore active intent despite unavailable RF")
	var invalid := snapshot.duplicate(true)
	invalid.network.connection_configuration.pending["T03"].phase = "IN_FLIGHT"
	check(State.new().restore_candidate(invalid) == "INVALID NETWORK STATE", "Reject in-flight operation without transport")
	invalid = snapshot.duplicate(true)
	invalid.external_world.connection_configuration["T02"].committed_at = now + 1
	check(not State.new().restore_candidate(invalid).is_empty(), "Reject future remote mutation")
	invalid = snapshot.duplicate(true)
	invalid.external_world.connection_configuration["T02"].sequence = pending.sequence + 1
	check(not State.new().restore_candidate(invalid).is_empty(), "Reject cross-owner mutation sequence")
	invalid = snapshot.duplicate(true)
	invalid.external_world.connection_configuration.erase("X01")
	check(not State.new().restore_candidate(invalid).is_empty(), "Reject confirmed local edge without remote commit")
	invalid = snapshot.duplicate(true)
	invalid.network.connection_configuration.pending["T02"].first_sent_at = now + 1
	check(not State.new().restore_candidate(invalid).is_empty(), "Reject invalid pending timing")
	invalid = snapshot.duplicate(true)
	invalid.network.connection_configuration.bridges[key].binding.rack = "NET-02"
	check(not State.new().restore_candidate(invalid).is_empty(), "Reject inconsistent bridge identity")
	invalid = snapshot.duplicate(true)
	var wrong_bridge: Dictionary = invalid.network.connection_configuration.bridges[key]
	wrong_bridge.binding.rack = "NET-02"
	var wrong_key := ConnectionRecords.bridge_key(wrong_bridge.binding, wrong_bridge.orbital_hops)
	wrong_bridge.key = wrong_key
	invalid.network.connection_configuration.bridges.erase(key)
	invalid.network.connection_configuration.bridges[wrong_key] = wrong_bridge
	# The identity is canonical and the alternate rack exists, but active
	# intent must match restored equipment. Dormant intent may retain it.
	check(wrong_key != key, "Alternate binding fixture has distinct identity")
	check(State.new().restore_candidate(invalid) == "INVALID NETWORK STATE", "Reject canonical bridge with wrong live binding")
	wrong_bridge.activation = "DORMANT"
	check(State.new().restore_candidate(invalid).is_empty(), "Accept canonical dormant bridge with different binding")
	invalid = snapshot.duplicate(true)
	var seq: int = invalid.external_world.connection_configuration["X01"].sequence
	invalid.external_world.connection_configuration["X01"].sequence = invalid.external_world.connection_configuration["S01W"].sequence
	invalid.external_world.connection_configuration["S01W"].sequence = seq
	check(not State.new().restore_candidate(invalid).is_empty(), "Reject swapped acknowledged sequences")
	invalid = snapshot.duplicate(true)
	invalid.network.connection_configuration.pending["T02"].attempt = 0
	check(not State.new().restore_candidate(invalid).is_empty(), "Reject missing attempt identity")
	invalid = snapshot.duplicate(true)
	invalid.network.connection_configuration.known_history.nodes.append("UNKNOWN-OBJECT")
	check(not State.new().restore_candidate(invalid).is_empty(), "Reject unsupported historical identity")
	# Same operation is reconciled identically after restoration.
	for candidate in [state, copy]:
		var retry: Dictionary = candidate.network.configuration.dispatch("T02", now)
		check(retry == pending, "Retry exact saved identity")
		var ack: Dictionary = candidate.external_world.receive_connection_request(retry, now)
		check(ack == remote_ack and candidate.network.configuration.receive_ack(ack, now), "Reconcile original remote commit")
	check(state.export_state() == copy.export_state(), "Continuation after uncertain remote commit is identical")
	# Native session is inactive in this fixture. A deliberate disconnect still
	# cancels retained intent, without manufacturing an RF session or traffic.
	check(not state.satellites.long_range_session().active(), "Inactive native session fixture")
	check(live.satellite_data_command("disconnect", "SAT-01").accepted and local.bridge_reading(key).activation == "DORMANT", "Stop retained activation while native session inactive")
	check(not live.satellite_data_command("disconnect", "SAT-01").accepted, "Repeated inactive disconnect is no-op")
	check(state.activate_network_bridge("SAT-LR", ["HEO-001", "LEO-001", "WX-01"], ["X01", "S01W"]) == key, "Explicit activation after stop")
	# Equipment transitions invalidate intent but do not erase remote state.
	check(live.satellite_command("hold", "SAT-01").accepted, "Hold tracked equipment")
	check(local.bridge_reading(key).activation == "DORMANT", "Hold invalidates automatic activation")
	check(live.satellite_command("track", "SAT-01").accepted and local.bridge_reading(key).activation == "DORMANT", "Tracking again cannot silently reactivate")
	check(state.activate_network_bridge("SAT-LR", ["HEO-001", "LEO-001", "WX-01"], ["X01", "S01W"]) == key, "Explicit reactivation")
	var remove := local.request_change("S01W", "REMOVE")
	var delivered := world.receive_connection_request(local.dispatch("S01W", now), now)
	check(not delivered.is_empty() and not remove.is_empty(), "Removal delivered before withdrawal")
	var ids := state.known_orbits.ids()
	ids.erase("orbital-001")
	check(state.revise_known_orbits(ids), "Withdraw known orbit during operation")
	check(local.edge_reading("S01W").is_empty() and local.bridge_reading(key).is_empty(), "Unknown identities not displayed")
	snapshot = bytes_to_var(var_to_bytes(state.export_state()))
	var directory := "user://network_configuration_test_%d" % OS.get_process_id()
	var store := SaveStore.new(directory)
	live.set_config_paused(true)
	var saved := live.save_game(1, true, store)
	check(saved.ok, "Save quarantined configuration through real file boundary")
	if saved.ok:
		var loaded := live.load_game(1, store)
		check(loaded.ok and live.state.export_state() == snapshot, "Load quarantined configuration exactly")
		if loaded.ok:
			var restored := live.state
			check(restored.external_world.configured_edge_state("S01W") == "ABSENT" and restored.network.configuration.edge_reading("S01W").is_empty(), "Remote tombstone retained without exposing withdrawn node")
			check(restored.revise_known_orbits(OrbitCatalogue.new().ids()), "Rediscover withdrawn identity")
			var config := restored.network.configuration
			check(config.edge_reading("S01W").operation.phase == "UNCERTAIN" and config.bridge_reading(key).activation == "DISABLED", "Rediscovery preserves unresolved removal without activation")
			var retry := config.dispatch("S01W", now)
			check(retry == remove and config.receive_ack(restored.external_world.receive_connection_request(retry, now), now), "Reconcile quarantined removal after load")
			check(config.edge_reading("S01W").configuration.is_empty(), "Confirmed removal clears local record")
	for suffix in ["", ".bak", ".tmp"]:
		var path: String = store.slot_path(1) + String(suffix)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(directory))
	live.free()

func _test_network() -> void:
	var session := Session.new(TimingFixture.new())
	root.add_child(session)
	session.set_physics_process(false)
	var state = session.state
	var net = state.network
	check(net.readings().nodes["WX-01"].status == "KNOWN", "Directory without remote observation")
	check(not session.network_command("query", "WX-01").accepted, "No unverified service")
	session.hf_command("channel", "A")
	session.hf_command("rack", "NET-01")
	session.hf_command("connect")
	session.advance(3.0)
	var routed_tx := 0
	var routed_rx := 0
	for i in range(12):
		session.advance(1.0)
		var sample: Dictionary = state.communications_traffic().uplinks["HF-01"]
		routed_tx += int(sample.routed_tx)
		routed_rx += int(sample.routed_rx)
	check(routed_tx > 0 and routed_rx > 0, "Automatic routed TX and RX observed including completed reply")
	check(net.readings().nodes["RLY-01"].status == "REACHABLE", "Direct HF verified automatically")
	state.external_world.set_edge_enabled("T01", true)
	check(net.readings().nodes["RLY-02"].candidate.is_empty(), "Actual edge does not establish route")
	var ground_preview: Dictionary = state.preview_network_chain("HF-01", ["RLY-01", "RLY-02", "WX-01"], ["T01", "T03"])
	check(session.network_chain_submit(ground_preview).accepted, "Explicit terrestrial chain submission")
	session.advance(55.0)
	var wx: Dictionary = net.readings().nodes["WX-01"]
	check(wx.status == "REACHABLE" and wx.path.edges.size() == 2 and wx.path.rate <= 80, "Multi-hop route and bottleneck")
	# Hidden failure is not visible until an actual verification fails.
	state.external_world.set_edge_enabled("T03", false)
	check(net.readings().nodes["WX-01"].status == "REACHABLE", "Hidden edge change not instantly exposed")
	session.advance(70.0)
	check(net.readings().nodes["WX-01"].status != "REACHABLE", "Failed verification expires route")
	state.external_world.set_edge_enabled("T03", true)
	check(session.network_chain_submit(state.preview_network_chain("HF-01", ["RLY-01", "RLY-02"], ["T01"], "REMOVE")).accepted, "Explicit removal submission")
	check(net.readings().nodes["WX-01"].candidate.is_empty(), "Pending removal bars route")
	session.hf_command("disconnect")
	session.satellite_command("heater", "SAT-01", "DE-ICE")
	session.satellite_command("target", "SAT-01", "ORB-01")
	session.satellite_command("track", "SAT-01")
	session.satellite_data_command("rack", "SAT-01", "NET-01")
	session.advance(float(259200 + 325 - state.scenario_seconds()))
	check(state.satellites.data_session("SAT-01").can_connect(), "Thawed satellite acquired")
	session.satellite_data_command("connect", "SAT-01")
	session.advance(3.0)
	check(session.network_chain_submit(state.preview_network_chain("SAT-01", ["ORB-01", "WX-01"], ["S01"])).accepted, "Explicit satellite chain submission")
	session.advance(12.0)
	check(net.readings().nodes["WX-01"].status == "REACHABLE", "Overlapping remote window permits satellite route")
	check(session.network_command("query", "WX-01").accepted, "Request actual routed status")
	# The reconstructed bridge now also verifies its direct satellite
	# endpoint. QUERY can wait behind an already-dispatched VERIFY.
	# Require actual receipt before LOS, not the old fixed eight-second
	# estimate which assumed a different background workload.
	var report: Dictionary = {}
	var los := 259200 + 355
	while state.scenario_seconds() < los - 1:
		session.advance(1.0)
		report = net.readings().nodes["WX-01"].report
		if not report.is_empty():
			break
	check(report.get("source", "") == "WX-01" and int(report.get("received_at", los)) < los, "Routed reply received from destination before LOS")
	session.advance(float(los - state.scenario_seconds()))
	check(net.readings().nodes["WX-01"].status in ["NO ROUTE", "INTERRUPTED"] and state.satellites.data_session("SAT-01").state == "LINKED", "Remote LOS invalidates route while local session remains linked")
	check(net.readings().nodes["WX-01"].report == report, "Retain historical report after loss")
	session.free()

# Isolated routing fixture with a verified uplink to test remote-only conditions.
func _test_remote_dish() -> void:
	var world = preload("res://simulation/communications/external_infrastructure.gd").new(null, TimingFixture.new())
	var router = preload("res://simulation/communications/network_router.gd").new(world, null, TimingFixture.new())
	var links: Array[Dictionary] = [{"id":"SAT-01","target":"ORB-01","linked":true,"configured":true,"state":"LINKED","rate":32768,"busy":false,"remaining":100}]
	router.refresh_local(259200 + 215, links)
	var bindings := _fixture_bindings(router, links)
	_seed_network_edges(router, world, ["S01"], 259200 + 215)
	_fixture_bridge(router, bindings, "SAT-01", ["ORB-01", "WX-01"], ["S01"])
	check(router.readings().nodes["WX-01"].candidate.is_empty(), "Local contact without remote visibility cannot route")
	world.set_dishes("WX-01", 0)
	router.refresh_local(259200 + 230, links)
	check(not router.readings().nodes["WX-01"].candidate.is_empty(), "Directory prediction does not expose failed remote dishes")
	router.request_verify("WX-01")
	for i in range(1, 20):
		router.advance_interval(259200 + 230 + i, links)
	check(router.readings().nodes["WX-01"].status == "NO REPLY", "Zero remote dishes cause timed failed verification")
	world.set_dishes("WX-01", 1)
	for i in range(250, 310):
		router.advance_interval(259200 + i, links)
	check(router.readings().nodes["WX-01"].status == "REACHABLE", "Restored remote dishes allow automatic retry")
	var copy: Dictionary = router.readings()
	copy.nodes["WX-01"].definition.dishes = 99
	check(router.readings().nodes["WX-01"].definition.dishes == 1, "Detached directory readings")

# Lightweight link fixtures are deliberately independent of real antenna
# mechanics; integration of actual sessions is covered by _test_network.
func _test_router(world):
	return preload("res://simulation/communications/network_router.gd").new(world, null, TimingFixture.new())

func _test_world():
	return preload("res://simulation/communications/external_infrastructure.gd").new(null, TimingFixture.new())

func _fixture_link(id: String, target: String, rate: int, remaining: int = -1) -> Dictionary:
	return {"id": id, "target": target, "linked": true, "configured": true,
		"state": "LINKED", "rate": rate, "busy": false, "remaining": remaining}

# Derived routing data must never leak mutable paths or become stale at
# zero-time command boundaries, contact changes, or owner restoration.
func _seed_network_edges(router, world, ids: Array, now: int) -> void:
	for id in ids:
		if router.configuration.configured_for_use(id):
			continue
		var request: Dictionary = router.configuration.request_change(id, "ENABLED")
		check(not request.is_empty(), "Fixture queues connection " + id)
		var ack: Dictionary = world.receive_connection_request(router.configuration.dispatch(id, now), now)
		check(router.configuration.receive_ack(ack, now), "Fixture receives connection ACK " + id)

func _fixture_bindings(router, links: Array[Dictionary]) -> Dictionary:
	var descriptors: Array[Dictionary] = []
	for link in links:
		var descriptor := {"uplink": link.id, "target": link.target,
			"rack": "NET-01" if link.id in ["HF-01", "SAT-02"] else "NET-02"}
		if link.id == "HF-01":
			descriptor["channel"] = "A"
		elif link.id == "SAT-LR":
			descriptor["transmitter"] = "SAT-01"
		descriptors.append(descriptor)
	var bindings: Dictionary = router.connection_bindings(descriptors)
	router.reconcile_connection_bindings(bindings)
	return bindings

func _fixture_bridge(router, bindings: Dictionary, uplink: String, nodes: Array, edges: Array) -> String:
	var key: String = router.activate_connection_bridge(uplink, nodes, edges, bindings)
	check(not key.is_empty(), "Fixture activates explicit bridge " + uplink)
	return key

func _test_router_derived_cache() -> void:
	var world := Infrastructure.new(null, TimingFixture.new())
	var router := NetworkRouter.new(world, null, TimingFixture.new())
	var links: Array[Dictionary] = [_fixture_link("SAT-01", "ORB-01", 32768, 200)]
	var start := 259200 + 230
	router.refresh_local(start, links)
	var bindings := _fixture_bindings(router, links)
	_seed_network_edges(router, world, ["S01"], start)
	var bridge := _fixture_bridge(router, bindings, "SAT-01", ["ORB-01", "WX-01"], ["S01"])
	var before := router.export_state()
	var first := router.readings()
	var route: Dictionary = first.nodes["WX-01"].candidate
	check(route.get("edges", []) == ["S01"] and first.edges["S01"].remaining == 125, "Indexed path and exact AOS prediction")
	check(router.readings() == first and router.export_state() == before, "Repeated cached readings preserve owner state")
	if route.is_empty():
		return
	route.nodes.clear()
	route.edges.clear()
	check(router.readings().nodes["WX-01"].candidate.get("edges", []) == ["S01"], "Cached candidate detached from published reading")
	check(router.change_local_bridge(bridge, false), "Disable explicit bridge")
	check(world.configured_edge_state("S01") == "ENABLED", "Local bridge disable preserves remote connection")
	check(router.readings().nodes["WX-01"].candidate.is_empty(), "Same-second disable clears cached route")
	check(router.restore_state(before, start, links, bindings), "Restore previously configured state into warmed owner")
	check(router.readings().nodes["WX-01"].candidate.get("edges", []) == ["S01"], "Restore clears stale route cache")
	links[0].rate = 4096
	router.refresh_local(start, links)
	check(router.readings().nodes["WX-01"].candidate.get("rate", 0) == 4096, "Same-second rate change refreshes candidate capacity")
	links[0].linked = false
	router.refresh_local(start, links)
	check(router.readings().nodes["WX-01"].candidate.is_empty(), "Same-second native unlink invalidates route")
	links[0].linked = true
	router.refresh_local(start + 124, links)
	check(router.readings().edges["S01"].remaining == 1 and not router.readings().nodes["WX-01"].candidate.is_empty(), "Last eligible second still predicted")
	router.refresh_local(start + 125, links)
	check(router.readings().edges["S01"].remaining == 0 and router.readings().nodes["WX-01"].candidate.is_empty(), "LOS expires cached prediction and path")
	router.refresh_local(259200 + 3370, links)
	check(router.readings().edges["S01"].remaining == 190 and not router.readings().nodes["WX-01"].candidate.is_empty(), "Later AOS recomputes cached geometry")

func _test_bounded_forwarding() -> void:
	var world := Infrastructure.new(null, RoutingMeshFixture.new())
	var router := NetworkRouter.new(world, null, RoutingMeshFixture.new())
	var links: Array[Dictionary] = [_fixture_link("HF-01", "RLY-01", 96)]
	var now := 259200
	router.refresh_local(now, links)
	var bindings := _fixture_bindings(router, links)
	var directory := world.directory()
	var ids: Array = directory.edges.keys().filter(func(edge): return edge not in ["T01", "T02", "T03"])
	_seed_network_edges(router, world, ids, now)
	router.refresh_local(now, links)
	var paths := router._paths("RLY-03")
	var maximum := NetworkRouter.VERIFY_LABELS + NetworkRouter.STATUS_LABELS + NetworkRouter.WINDOW_LABELS + 2
	check(paths.size() >= 2 and paths.size() <= maximum, "Cyclic mesh retains bounded alternatives per uplink")
	for id in directory.nodes:
		var alternatives := router._paths(id)
		check(alternatives.size() <= maximum, "Candidate bound at " + id)
		for path in alternatives:
			var seen := {}
			for node in path.nodes:
				check(not seen.has(node), "Route is simple in cyclic mesh")
				seen[node] = true
			check(path.nodes[-1] == id and path.nodes.size() == path.edges.size() + 1, "Candidate identity and destination")
	check(router._paths("BLOCKED").is_empty(), "A nonforwarding endpoint cannot be an intermediate")
	var fast: Dictionary = router._best("RLY-03", "STATUS")
	var short: Dictionary = router._best("RLY-03", "VERIFY")
	check(fast.get("nodes", []) == ["RLY-01", "FAST", "RLY-03"] and fast.get("rate", 0) == 96, "Larger exchange favors higher bottleneck capacity")
	check(short.get("edges", []) == ["RLY-01-TO-RLY-03"], "Small exchange favors short route")
	var before := router.readings()
	world.set_edge_enabled("RLY-01-TO-FAST", false)
	check(router.readings() == before, "Hidden physical failure cannot change candidate ranking")
	world.set_edge_enabled("RLY-01-TO-FAST", true)
	# Rebuild with the same input but a too-short contact; the continuous
	# alternative must still be selectable without inventing a new edge.
	now += 2
	router.refresh_local(now, links)
	var fit: Dictionary = router._best("RLY-03", "VERIFY", false, false, true)
	check(fit.get("nodes", []) == ["RLY-01", "FAST", "RLY-03"], "Continuous alternate fits when shortest contact cannot")
	var repeated := router.readings()
	var restored := NetworkRouter.new(world, null, RoutingMeshFixture.new())
	check(restored.restore_state(router.export_state(), now, links, bindings) and restored.readings() == repeated, "Independent bounded search deterministic after restore")
	# A legitimate previously attempted route outside the selected candidates
	# remains usable on received evidence, not merely because it was retained.
	var long_path := {"uplink": "HF-01", "nodes": ["RLY-01"], "edges": [], "rate": 96, "latency": 12}
	for index in range(10):
		var next := "MESH-%02d-B" % index
		long_path.edges.append(long_path.nodes[-1] + "-TO-" + next)
		long_path.nodes.append(next)
	long_path.edges.append(long_path.nodes[-1] + "-TO-RLY-03")
	long_path.nodes.append("RLY-03")
	check(not long_path in router._paths("RLY-03"), "Long route is outside selected alternatives")
	router._begin("RLY-03", long_path, "VERIFY")
	for step in range(1, 28):
		router.advance_interval(now + step, links)
	var retained: Dictionary = router._best("RLY-03", "STATUS", true)
	check(retained.get("edges", []) == long_path.edges, "Verified route outside candidate set remains available")
	check(router.readings().nodes["RLY-03"].status == "REACHABLE", "Received alternate evidence produces reachability")
	check(not router.configuration.request_change("RLY-01-TO-MESH-00-B", "REMOVE").is_empty(), "Remove retained route prefix")
	router.refresh_local(now + 27, links)
	check(router._best("RLY-03", "STATUS", true).is_empty(), "Invalidated retained path cannot remain verified")

func _test_forwarding_review_regressions() -> void:
	var now := 259200
	var links: Array[Dictionary] = [_fixture_link("HF-01", "RLY-01", 96)]
	var fixture := ForwardingReviewFixture.new(false)
	var world := Infrastructure.new(null, fixture)
	var router := NetworkRouter.new(world, null, fixture)
	router.refresh_local(now, links)
	_fixture_bindings(router, links)
	var directory := world.directory()
	var ids: Array = directory.edges.keys().filter(func(edge): return edge not in ["T01", "T02", "T03"])
	_seed_network_edges(router, world, ids, now)
	router.refresh_local(now, links)
	var preview: Dictionary = router._best("WX-01", "VERIFY")
	check(preview.get("nodes", []).size() == 3, "Short insufficient window still appears in preview")
	var fit: Dictionary = router._best("WX-01", "VERIFY", false, false, true)
	var medium := ["RLY-01", "MEDIUM-1", "MEDIUM-2", "WX-01"]
	check(fit.get("nodes", []) == medium, "Feasibility search recovers omitted intermediate route")
	check(router._best("WX-01", "STATUS", false, false, true).get("nodes", []) == medium, "Feasibility search covers larger status exchange")
	router.refresh_local(now + 5, links)
	check(router._best("WX-01", "VERIFY", false, false, true).is_empty(), "Reject completion exactly at LOS")
	router.refresh_local(now + 600, links)
	check(router._best("WX-01", "VERIFY", false, false, true).get("nodes", []) == medium, "Recover feasible route after contact returns")
	# The ordered witness must survive restoration without storing a
	# second bridge identity or consulting hidden remote state.
	fixture = ForwardingReviewFixture.new(true)
	world = Infrastructure.new(null, fixture)
	router = NetworkRouter.new(world, null, fixture)
	router.refresh_local(now, links)
	var bindings := router.connection_bindings([{"uplink": "HF-01", "target": "RLY-01", "rack": "NET-01", "channel": "A"}])
	var local := router.configuration
	directory = world.directory()
	for edge in directory.edges:
		if edge in ["T01", "T02", "T03", "SAT-B-TO-WX-01"]:
			continue
		check(not local.request_change(edge, "ENABLED").is_empty(), "Queue selected witness fixture " + edge)
		check(local.receive_ack(world.receive_connection_request(local.dispatch(edge, now), now), now), "Confirm selected witness fixture " + edge)
	var nodes := ["RLY-01", "L1", "L2", "L3", "B", "SAT-A", "C", "SAT-B"]
	var edges := ["RLY-01-TO-L1", "L1-TO-L2", "L2-TO-L3", "L3-TO-B", "B-TO-SAT-A", "SAT-A-TO-C", "C-TO-SAT-B"]
	var key := router.activate_connection_bridge("HF-01", nodes, edges, bindings)
	check(not key.is_empty(), "Explicit valid longer bridge activated")
	var routes := router.reconstructed_candidates(bindings)
	check(_contains_reconstructed_route(routes, "SAT-B", "HF-01", edges), "Recover selected bridge when shorter histories consume later node")
	check(_contains_reconstructed_route(routes, "B", "HF-01", edges.slice(0, 4)), "Recovered witness retains its valid ground prefix")
	check(_contains_reconstructed_route(routes, "C", "HF-01", edges.slice(0, 6)), "Recovered witness retains ordered orbital prefix")
	check(not routes.has("WX-01"), "Recovery cannot invent a later orbital hop")
	var before := router.export_state()
	var restored := NetworkRouter.new(world, null, fixture)
	check(restored.restore_state(before, now, links, bindings) and restored.reconstructed_candidates(bindings) == routes, "Selected witness reconstructed deterministically after restore")
	check(router.export_state() == before, "Witness recovery changes no authoritative state")
	check(not local.request_change("L1-TO-L2", "REMOVE").is_empty(), "Remove only viable ground prefix")
	check(not router.reconstructed_candidates(bindings).has("SAT-B"), "Cannot recover selected sequence through removed connection")
	check(local.has_active_intent("HF-01"), "Ground interruption preserves orbital selection")

func _contains_reconstructed_route(routes: Dictionary, target: String, uplink: String, edges: Array) -> bool:
	for path in routes.get(target, []):
		if path.uplink == uplink and path.edges == edges:
			return true
	return false

# Inject complete delivery/ACK boundaries; no artificial RF timing or
# observation is manufactured by the reconstructed planner itself.
func _test_connection_control_preview() -> void:
	var world := Infrastructure.new(null, ReconstructionFixture.new())
	var router := NetworkRouter.new(world, null, ReconstructionFixture.new())
	var now := 259200
	var links: Array[Dictionary] = [_fixture_link("HF-01", "RLY-01", 96),
		_fixture_link("SAT-01", "ORB-A", 32768, 500)]
	router.refresh_local(now, links)
	var bindings := router.connection_bindings([
		{"uplink": "HF-01", "target": "RLY-01", "rack": "NET-01", "channel": "A"},
		{"uplink": "SAT-01", "target": "ORB-A", "rack": "NET-02"}])
	var binding: Dictionary = bindings["HF-01"]
	var nodes := ["RLY-01", "RLY-02", "RLY-03"]
	var edges := ["T01", "T02"]
	var before := router.export_state()
	var actual_before := world.export_state()
	var preview := router.connection_chain_preview("HF-01", nodes, edges, "ENABLED", bindings)
	check(not preview.is_empty() and preview.steps.size() == 2, "Preview explicitly selected unconfirmed chain")
	if preview.is_empty():
		return
	check(preview.steps[0].state == "REQUIRED" and preview.steps[0].prefix_confirmed and not preview.steps[1].prefix_confirmed, "Preview distinguishes candidate and unconfirmed prefix")
	check(preview.path.rate == 80 and preview.path.latency == 3, "Preview derives bottleneck and latency")
	preview.path.nodes.clear()
	preview.binding.rack = "NET-02"
	check(router.export_state() == before and world.export_state() == actual_before and nodes.size() == 3 and binding.rack == "NET-01", "Preview is detached and nonmutating")
	check(router.connection_chain_preview("HF-01", nodes, ["T02", "T01"], "ENABLED", bindings).is_empty(), "Reject incompatible ordered edges")
	check(router.connection_chain_preview("HF-01", ["RLY-01", "RLY-02", "RLY-01"], ["T01", "T01"], "ENABLED", bindings).is_empty(), "Reject cyclic chain")
	check(router.connection_chain_preview("HF-01", ["RLY-01", "UNKNOWN"], ["T01"], "ENABLED", bindings).is_empty(), "Reject unknown identity")
	check(router.connection_control_path(binding, nodes, edges, bindings).is_empty(), "Unconfirmed prefix bars second mutation")
	var first_nodes := nodes.slice(0, 2)
	var first_edges := edges.slice(0, 1)
	check(not router.connection_control_path(binding, first_nodes, first_edges, bindings).is_empty(), "First unconfigured candidate eligible for control")
	check(not router.connection_control_deliverable(binding, first_nodes, first_edges, bindings), "Hidden physical failure prevents delivery not preview")
	world.set_edge_enabled("T01", true)
	var local := router.configuration
	var request := local.request_change("T01", "ENABLED")
	check(not request.is_empty() and router.connection_control_deliverable(binding, first_nodes, first_edges, bindings), "Pending candidate does not block its own control traffic")
	var ack := world.receive_connection_request(local.dispatch("T01", now), now)
	check(not ack.is_empty() and router.connection_control_path(binding, nodes, edges, bindings).is_empty(), "Unreceived ACK cannot advance chain prefix")
	check(local.receive_ack(ack, now), "Fixture receives first ACK")
	check(router.connection_control_deliverable(binding, nodes, edges, bindings), "Confirmed prefix and unconfigured final hop eligible")
	var changed := bindings.duplicate(true)
	changed["HF-01"].rack = "NET-02"
	check(router.connection_control_path(binding, nodes, edges, changed).is_empty(), "Pinned selection rejects different live binding")
	request = local.request_change("T01", "REMOVE")
	check(not request.is_empty() and router.connection_control_path(binding, nodes, edges, bindings).is_empty(), "Pending removal blocks onward control prefix")
	ack = world.receive_connection_request(local.dispatch("T01", now), now)
	check(world.configured_edge_state("T01") == "ABSENT" and router.connection_control_deliverable(binding, first_nodes, first_edges, bindings), "Removal ACK can return across logically absent candidate")
	check(local.receive_ack(ack, now), "Fixture receives removal ACK")
	# Explicit satellite construction can use its confirmed ordered prefix
	# without enabling ordinary forwarding or silently activating a bridge.
	var sat_binding: Dictionary = bindings["SAT-01"]
	check(not router.connection_chain_preview("SAT-01", ["ORB-A"], [], "ENABLED", bindings).is_empty(), "Direct satellite activation preview")
	check(not router.connection_control_path(sat_binding, ["ORB-A", "RLY-03"], ["O1"], bindings).is_empty(), "Explicit orbital candidate before bridge activation")
	request = local.request_change("O1", "ENABLED")
	check(not request.is_empty() and local.receive_ack(world.receive_connection_request(local.dispatch("O1", now), now), now), "Confirm explicit orbital prefix fixture")
	var sat_nodes := ["ORB-A", "RLY-03", "ORB-B"]
	var sat_edges := ["O1", "O2"]
	check(router.connection_control_deliverable(sat_binding, sat_nodes, sat_edges, bindings), "Control can extend confirmed selected orbital prefix before activation")
	check(not router.reconstructed_candidates(bindings).has("ORB-B"), "Control exception cannot enable ordinary forwarding")
	links[1].remaining = 0
	router.refresh_local(now, links)
	check(router.connection_control_path(sat_binding, sat_nodes, sat_edges, bindings).is_empty(), "No control traffic at local LOS")
	# Actual disabled prefix stays hidden from local validation.
	request = local.request_change("T01", "ENABLED")
	check(not request.is_empty() and local.receive_ack(world.receive_connection_request(local.dispatch("T01", now), now), now), "Restore ground fixture")
	var remote_only := world.receive_connection_request({"edge": "T01", "sequence": 100, "desired": "DISABLED"}, now)
	check(not remote_only.is_empty() and not router.connection_control_path(binding, nodes, edges, bindings).is_empty() and not router.connection_control_deliverable(binding, nodes, edges, bindings), "Actual logical failure gates only control delivery")

func _test_timed_connection_exchange() -> void:
	var fixture := ReconstructionFixture.new()
	var world := Infrastructure.new(null, fixture)
	var router := NetworkRouter.new(world, null, fixture)
	var links: Array[Dictionary] = [_fixture_link("HF-01", "RLY-01", 16)]
	var bindings := router.connection_bindings([{"uplink": "HF-01", "target": "RLY-01", "rack": "NET-01", "channel": "A"}])
	var nodes := ["RLY-01", "RLY-02"]
	var edges := ["T01"]
	var now := 259200
	world.set_edge_enabled("T01", true)
	router.refresh_local(now, links)
	var local := router.configuration
	var initial := router.export_state()
	links[0].busy = true
	router.refresh_local(now, links)
	check(not router.begin_connection_exchange("HF-01", nodes, edges, "ENABLED", bindings) and local.export_records().records.is_empty(), "Native busy rejects without creating intent")
	links[0].busy = false
	router.refresh_local(now, links)
	check(router.export_state() == initial, "Rejected submission leaves authoritative state unchanged")
	check(router.begin_connection_exchange("HF-01", nodes, edges, "ENABLED", bindings), "Submit timed candidate")
	check(world.configured_edge_state("T01") == "ABSENT" and router.interval_bytes().is_empty(), "Submission cannot spend bytes or commit remote mutation")
	var request: Dictionary = local.edge_reading("T01").operation.request
	check(not router.begin_connection_exchange("HF-01", nodes, edges, "REMOVE", bindings), "One control exchange per uplink")
	# Native occupancy after submission pauses byte transfer without
	# discarding the active attempt or consuming the shared edge budget.
	links[0].busy = true
	now += 1
	router.advance_interval(now, links)
	check(router.interval_bytes().is_empty() and router.connection_exchange_readings()[0].bytes == 0, "Busy native transfer pauses active control TX")
	links[0].busy = false
	router.refresh_local(now, links)
	var saw_commit := false
	var phases := {}
	var tx := 0
	var rx := 0
	for step in range(24):
		var snapshot := router.export_state()
		if not snapshot["_control"].has("HF-01"):
			break
		var tr: Dictionary = snapshot["_control"]["HF-01"]
		phases[tr.phase] = true
		var clone := NetworkRouter.new(world, null, fixture)
		check(clone.restore_state(snapshot, now, links, bindings) and clone.export_state() == snapshot, "Restore exact timed control phase " + tr.phase)
		var invalid := snapshot.duplicate(true)
		invalid["_control"]["HF-01"].attempt += 1
		check(not clone.restore_state(invalid, now, links, bindings), "Reject stale transport attempt")
		invalid = snapshot.duplicate(true)
		invalid["_control"]["HF-01"].bytes = 99999
		check(not clone.restore_state(invalid, now, links, bindings), "Reject impossible control byte offset")
		if tr.phase == "TX" and tr.bytes == 0:
			invalid = snapshot.duplicate(true)
			invalid["_control"]["HF-01"].request_lost = true
			check(not clone.restore_state(invalid, now, links, bindings), "Reject request loss before any transmitted bytes")
		if tr.phase == "WAIT REPLY" and not tr.ack.is_empty():
			invalid = snapshot.duplicate(true)
			invalid["_control"]["HF-01"].reply_wait_ticks = 1
			check(not clone.restore_state(invalid, now, links, bindings), "Reject timeout counter for intact unreceived ACK")
		if not tr.ack.is_empty():
			saw_commit = true
			check(world.configured_edge_state("T01") == "ENABLED" and not local.configured_for_use("T01"), "Remote commit precedes local ACK")
			invalid = snapshot.duplicate(true)
			invalid["_control"]["HF-01"].ack.committed_at += 1
			check(not clone.restore_state(invalid, now, links, bindings), "Reject forged in-transit ACK")
		now += 1
		router.advance_interval(now, links)
		var traffic: Dictionary = router.interval_bytes().get("HF-01", {})
		tx += int(traffic.get("tx", 0))
		rx += int(traffic.get("rx", 0))
		check(int(traffic.get("tx", 0)) + int(traffic.get("rx", 0)) <= 16, "Control uses uplink byte budget")
		check(int(router.readings().edge_bytes_last_interval.get("T01", 0)) <= 80, "Control uses shared edge budget")
	check(saw_commit and phases.has("TX") and phases.has("TRANSIT") and phases.has("WAIT REPLY") and phases.has("RX"), "Timed exchange exercises all phases")
	check(local.configured_for_use("T01"), "Only fully received ACK enables local forwarding")
	var committed: Dictionary = world.export_connection_configuration()["T01"]
	check(tx == NetworkRouter._control_request_size(request) and rx == NetworkRouter._control_ack_size(committed), "Exact request and ACK traffic")
	# Let legacy probe finish before submitting the deliberate removal.
	for step in range(30):
		if router.export_state()["_pending"].is_empty():
			break
		now += 1
		router.advance_interval(now, links)
	check(router.begin_connection_exchange("HF-01", nodes, edges, "REMOVE", bindings), "Submit removal through candidate")
	var remove: Dictionary = local.edge_reading("T01").operation.request
	check(not local.configured_for_use("T01"), "Removal bars ordinary forwarding immediately")
	for step in range(24):
		now += 1
		router.advance_interval(now, links)
		if world.configured_edge_state("T01") == "ABSENT":
			break
	check(world.configured_edge_state("T01") == "ABSENT" and not local.edge_reading("T01").operation.is_empty(), "Removal delivered before acknowledgment")
	router.invalidate_connection_uplink("HF-01")
	check(router.connection_exchange_readings().is_empty() and local.edge_reading("T01").operation.phase == "UNCERTAIN", "Deliberate stop interrupts even same binding")
	for step in range(30):
		if router.export_state()["_pending"].is_empty():
			break
		now += 1
		router.advance_interval(now, links)
	check(router.begin_connection_exchange("HF-01", nodes, edges, "REMOVE", bindings), "Explicit retry after lost acknowledgment")
	check(local.edge_reading("T01").operation.request == remove and local.edge_reading("T01").operation.attempt == 2, "Retry pins original operation and new attempt")
	for step in range(24):
		now += 1
		router.advance_interval(now, links)
		if router.connection_exchange_readings().is_empty():
			break
	check(local.edge_reading("T01").operation.is_empty() and local.edge_reading("T01").configuration.is_empty(), "Removal ACK traverses absent final edge")
	check(world.export_connection_configuration()["T01"].sequence == remove.sequence, "Retry does not duplicate remote mutation")
	# Hidden physical failure is accepted locally, but cannot create a commit.
	for step in range(30):
		if router.export_state()["_pending"].is_empty():
			break
		now += 1
		router.advance_interval(now, links)
	world.set_edge_enabled("T01", false)
	check(router.begin_connection_exchange("HF-01", nodes, edges, "ENABLED", bindings), "Hidden failure cannot reject command")
	for step in range(40):
		now += 1
		router.advance_interval(now, links)
		if router.connection_exchange_readings().is_empty():
			break
	check(local.edge_reading("T01").operation.phase == "UNCERTAIN" and world.configured_edge_state("T01") == "ABSENT", "No reply leaves uncertain intent without remote mutation")

func _test_control_contention() -> void:
	var fixture := ControlContentionFixture.new()
	var world := Infrastructure.new(null, fixture)
	var router := NetworkRouter.new(world, null, fixture)
	var now := 259200
	var links: Array[Dictionary] = [_fixture_link("HF-01", "RLY-01", 96),
		_fixture_link("SAT-01", "ORB-A", 32768, 500)]
	var bindings := router.connection_bindings([
		{"uplink": "HF-01", "target": "RLY-01", "rack": "NET-01", "channel": "A"},
		{"uplink": "SAT-01", "target": "ORB-A", "rack": "NET-02"}])
	router.refresh_local(now, links)
	world.set_edge_enabled("T01", true)
	var local := router.configuration
	for edge in ["T01", "O4"]:
		check(not local.request_change(edge, "ENABLED").is_empty(), "Seed confirmed contention prefix")
		check(local.receive_ack(world.receive_connection_request(local.dispatch(edge, now), now), now), "Receive contention prefix ACK")
	check(router.begin_connection_exchange("HF-01", ["RLY-01", "RLY-02", "RLY-03"], ["T01", "T02"], "ENABLED", bindings), "HF control over shared edge")
	check(router.begin_connection_exchange("SAT-01", ["ORB-A", "RLY-02", "RLY-01", "RLY-03"], ["O4", "T01", "G13"], "ENABLED", bindings), "Satellite control over shared reverse edge")
	for step in range(40):
		now += 1
		router.advance_interval(now, links)
		check(int(router.readings().edge_bytes_last_interval.get("T01", 0)) <= 16, "Shared control TX/RX never overspends common edge")
		if router.connection_exchange_readings().is_empty():
			break
	check(local.configured_for_use("T02") and local.configured_for_use("G13"), "Both contending controls eventually complete")
	# Fresh fixture for prefix invalidation at zero simulated time.
	world = Infrastructure.new(null, fixture)
	router = NetworkRouter.new(world, null, fixture)
	router.refresh_local(now, links)
	world.set_edge_enabled("T01", true)
	local = router.configuration
	check(not local.request_change("T01", "ENABLED").is_empty(), "Queue prefix fixture")
	check(local.receive_ack(world.receive_connection_request(local.dispatch("T01", now), now), now), "Confirm prefix fixture")
	check(router.begin_connection_exchange("HF-01", ["RLY-01", "RLY-02", "RLY-03"], ["T01", "T02"], "ENABLED", bindings), "Begin dependent control")
	check(not local.request_change("T01", "REMOVE").is_empty(), "Remove prerequisite")
	router.refresh_local(now, links)
	check(router.connection_exchange_readings().is_empty() and local.edge_reading("T02").operation.phase == "UNCERTAIN", "Pending prefix removal interrupts exact dependent attempt")

func _test_control_station_restore() -> void:
	var session := Session.new()
	var state := session.state
	check(state.external_world.set_edge_enabled("T04", true), "Station timed control fixture healthy edge")
	check(session.state.hf_link.readings().channel == "A" and session.hf_command("rack", "NET-01").accepted and session.hf_command("connect").accepted, "Station timed control fixture HF")
	session.advance(3.0)
	for step in range(20):
		if state.network.export_state()["_pending"].is_empty():
			break
		session.advance(1.0)
	if not state.begin_network_exchange("HF-01", ["RLY-01", "RLY-04"], ["T04"], "ENABLED"):
		check(false, "Station submits timed control using equipment owners")
		session.free()
		return
	# Save at the remote commit boundary, before any received ACK.
	session.advance(3.0)
	var snapshot: Dictionary = bytes_to_var(var_to_bytes(state.export_state()))
	var copy := State.new()
	var problem := copy.restore_candidate(snapshot)
	check(problem.is_empty() and copy.export_state() == snapshot, "Whole station restores in-flight control: " + problem)
	check(state.external_world.configured_edge_state("T04") == "ENABLED" and not state.network.configuration.configured_for_use("T04"), "Whole station save separates commit and ACK")
	if problem.is_empty():
		for step in range(12):
			session.advance(1.0)
			copy.advance(1.0)
			check(copy.export_state() == state.export_state(), "Restored station continues exact control traffic and clocks")
		check(copy.network.configuration.configured_for_use("T04"), "Restored station receives ACK")
	session.free()

func _test_connection_chain_execution() -> void:
	var fixture := ReconstructionFixture.new()
	var world := Infrastructure.new(null, fixture)
	var router := NetworkRouter.new(world, null, fixture)
	var now := 259200
	var links: Array[Dictionary] = [_fixture_link("HF-01", "RLY-01", 16)]
	var bindings := router.connection_bindings([{"uplink": "HF-01", "target": "RLY-01", "rack": "NET-01", "channel": "A"}])
	var nodes := ["RLY-01", "RLY-02", "RLY-03"]
	var edges := ["T01", "T02"]
	world.set_edge_enabled("T01", true)
	world.set_edge_enabled("T02", false)
	router.refresh_local(now, links)
	var local := router.configuration
	var id := router.begin_connection_chain("HF-01", nodes, edges, "ENABLED", bindings)
	check(id > 0 and not local.edge_reading("T01").operation.is_empty() and local.edge_reading("T02").operation.is_empty(), "Submit only first chain mutation")
	if id <= 0:
		return
	check(not router.cancel_connection_chain("HF-01", id + 1), "Stale cancel cannot stop active selection")
	check(not router.begin_connection_exchange("HF-01", nodes, edges, "ENABLED", bindings), "Chain reserves its uplink")
	check(router.connection_chain_rejection("HF-01", nodes, edges, "ENABLED", bindings) == "CONTROL OPERATION ACTIVE", "Explain occupied control uplink")
	var saw_second := false
	for step in range(80):
		var snapshot := router.export_state()
		var chain: Dictionary = snapshot["_chains"]["HF-01"]
		var clone := NetworkRouter.new(world, null, fixture)
		check(clone.restore_state(snapshot, now, links, bindings) and clone.export_state() == snapshot, "Round trip chain and exact transport progress")
		if chain.status != "ACTIVE":
			break
		if chain.next_index == 1:
			saw_second = true
			check(local.configured_for_use("T01") and not local.configured_for_use("T02"), "First ACK is retained before second confirmation")
			var invalid := snapshot.duplicate(true)
			invalid["_chains"]["HF-01"].next_index = 0
			check(not clone.restore_state(invalid, now, links, bindings), "Reject inconsistent chain/control cursor")
			invalid = snapshot.duplicate(true)
			invalid["_chains"].erase("HF-01")
			check(not clone.restore_state(invalid, now, links, bindings), "Reject detached chain-owned transport")
			invalid = snapshot.duplicate(true)
			invalid["_control"]["HF-01"].chain_id = id + 1
			check(not clone.restore_state(invalid, now, links, bindings), "Reject wrong transport chain identity")
			invalid = snapshot.duplicate(true)
			invalid["_control"].erase("HF-01")
			check(not clone.restore_state(invalid, now, links, bindings), "Reject orphaned in-flight chain operation")
			invalid.connection_configuration.pending["T02"].phase = "UNCERTAIN"
			check(not clone.restore_state(invalid, now, links, bindings), "Reject automatic resumption of interrupted chain")
			check(clone.export_state() == snapshot, "Invalid restores preserve original chain and control")
		now += 1
		router.advance_interval(now, links)
	check(saw_second and router.connection_chain_readings()[0].status == "UNCERTAIN", "Stop on first unconfirmed hop")
	var events: Array = router.readings().events
	check(events.size() == 4 and events[0].outcome == "ACCEPTED" and events[1].edge == "T01" and events[1].outcome == "ACKNOWLEDGED" and events[2].edge == "T02" and events[2].outcome == "NO ACK" and events[3].outcome == "UNCERTAIN", "Journal records partial success and observed timeout, not hidden fault cause")
	check(local.configured_for_use("T01") and world.configured_edge_state("T02") == "ABSENT" and local.edge_reading("T02").operation.phase == "UNCERTAIN", "Retain partial success after hidden fault")
	var retry: Dictionary = local.edge_reading("T02").operation.request
	world.set_edge_enabled("T02", true)
	# An explicit new chain retries the original unresolved identity.
	for step in range(30):
		if router.export_state()["_pending"].is_empty():
			break
		now += 1
		router.advance_interval(now, links)
	var next_id := router.begin_connection_chain("HF-01", nodes, edges, "ENABLED", bindings)
	check(next_id > id and local.edge_reading("T02").operation.request == retry and router.connection_chain_readings()[0].next_index == 1, "Retry skips confirmed first hop, retains operation identity")
	for step in range(40):
		now += 1
		router.advance_interval(now, links)
		if router.connection_chain_readings()[0].status != "ACTIVE":
			break
	check(router.connection_chain_readings()[0].status == "COMPLETE" and local.configured_for_use("T02"), "Complete explicitly resubmitted chain")
	check(router.readings().events[0].reference == id and router.readings().events[-1].reference == next_id, "New chain does not overwrite prior operation journal")
	# Remove targets only the final selected edge, never the prefix.
	for step in range(30):
		if router.export_state()["_pending"].is_empty():
			break
		now += 1
		router.advance_interval(now, links)
	var remove_id := router.begin_connection_chain("HF-01", nodes, edges, "REMOVE", bindings)
	check(remove_id > next_id and local.configured_for_use("T01") and not local.configured_for_use("T02"), "Remove final hop only")
	for step in range(40):
		now += 1
		router.advance_interval(now, links)
		if world.configured_edge_state("T02") == "ABSENT":
			break
	check(router.cancel_connection_chain("HF-01", remove_id) and router.connection_chain_readings()[0].status == "CANCELED", "Cancel exact active selection after remote commit")
	check(local.configured_for_use("T01") and local.edge_reading("T02").operation.phase == "UNCERTAIN" and world.configured_edge_state("T02") == "ABSENT", "Cancel does not roll back remote effect or confirmed prefix")
	# Independent satellite chain: no activation until the full sequence
	# has been confirmed; later selected edges are not queued early.
	world = Infrastructure.new(null, fixture)
	router = NetworkRouter.new(world, null, fixture)
	links = [_fixture_link("SAT-01", "ORB-A", 32768, 500)]
	bindings = router.connection_bindings([{"uplink": "SAT-01", "target": "ORB-A", "rack": "NET-02"}])
	router.refresh_local(now, links)
	local = router.configuration
	var sat_nodes := ["ORB-A", "RLY-03", "ORB-B", "WX-01"]
	var sat_edges := ["O1", "O2", "O3"]
	id = router.begin_connection_chain("SAT-01", sat_nodes, sat_edges, "ENABLED", bindings)
	check(id > 0, "Submit explicit orbital chain")
	for step in range(70):
		if router.connection_chain_readings()[0].status != "ACTIVE":
			break
		check(not local.has_active_intent("SAT-01"), "No partial orbital bridge activation")
		now += 1
		router.advance_interval(now, links)
	check(router.connection_chain_readings()[0].status == "COMPLETE" and local.has_active_intent("SAT-01"), "Activate selected bridge after final ACK")
	check(_contains_reconstructed_route(router.reconstructed_candidates(bindings), "WX-01", "SAT-01", sat_edges), "Completed chain is eligible for reconstructed forwarding")
	# A fresh explicitly selected direct bridge needs no remote mutation.
	for step in range(30):
		if router.export_state()["_pending"].is_empty():
			break
		now += 1
		router.advance_interval(now, links)
	var remote_before := world.export_connection_configuration()
	var direct_id := router.begin_connection_chain("SAT-01", ["ORB-A"], [], "ENABLED", bindings)
	check(direct_id > id and router.connection_chain_readings()[0].status == "COMPLETE" and world.export_connection_configuration() == remote_before, "Direct activation consumes no remote mutation")

func _test_connection_chain_interruption() -> void:
	var fixture := ReconstructionFixture.new()
	var world := Infrastructure.new(null, fixture)
	var router := NetworkRouter.new(world, null, fixture)
	var now := 259200
	var links: Array[Dictionary] = [_fixture_link("SAT-01", "ORB-A", 32768, 500)]
	var bindings := router.connection_bindings([{"uplink": "SAT-01", "target": "ORB-A", "rack": "NET-01"}])
	var nodes := ["ORB-A", "RLY-03", "ORB-B", "WX-01"]
	var edges := ["O1", "O2", "O3"]
	router.refresh_local(now, links)
	var local := router.configuration
	world.set_edge_enabled("O2", false)
	var id := router.begin_connection_chain("SAT-01", nodes, edges, "ENABLED", bindings)
	check(id > 0, "Submit three-hop failure fixture")
	if id <= 0:
		return
	for step in range(60):
		now += 1
		router.advance_interval(now, links)
		check(local.edge_reading("O3").operation.is_empty() and world.configured_edge_state("O3") == "ABSENT", "Third hop cannot begin after failed second")
		if router.connection_chain_readings()[0].status != "ACTIVE":
			break
	check(router.connection_chain_readings()[0].status == "UNCERTAIN" and router.connection_chain_readings()[0].next_index == 1, "Failed middle hop terminates ordered chain")
	check(local.configured_for_use("O1") and not local.has_active_intent("SAT-01"), "Retain first configuration without activating incomplete bridge")
	world.set_edge_enabled("O2", true)
	for step in range(30):
		if router.export_state()["_pending"].is_empty():
			break
		now += 1
		router.advance_interval(now, links)
	var retry_id := router.begin_connection_chain("SAT-01", nodes, edges, "ENABLED", bindings)
	check(retry_id > id, "Explicit resubmission begins unresolved middle hop")
	if retry_id <= 0:
		return
	var changed := bindings.duplicate(true)
	changed["SAT-01"].rack = "NET-02"
	router.reconcile_connection_bindings(changed)
	router.reconcile_connection_bindings(bindings)
	check(router.connection_chain_readings()[0].status == "UNCERTAIN" and router.connection_exchange_readings().is_empty(), "Rebind interrupts exact active chain")
	for step in range(20):
		now += 1
		router.advance_interval(now, links)
	check(local.edge_reading("O2").operation.phase == "UNCERTAIN" and local.edge_reading("O3").operation.is_empty() and not local.has_active_intent("SAT-01"), "Returning to old binding cannot resume chain")

func _test_connection_chain_station() -> void:
	var live := Session.new()
	var state := live.state
	state.external_world.set_edge_enabled("T04", true)
	check(live.state.hf_link.readings().channel == "A" and live.hf_command("rack", "NET-01").accepted and live.hf_command("connect").accepted, "Chain station fixture HF")
	live.advance(3.0)
	for step in range(30):
		if state.network.export_state()["_pending"].is_empty():
			break
		live.advance(1.0)
	var preview := state.preview_network_chain("HF-01", ["RLY-01", "RLY-02", "RLY-03"], ["T05", "T02"])
	if preview.is_empty():
		check(false, "Station creates chain preview")
		live.free()
		return
	var invalid := preview.duplicate(true)
	invalid.binding.rack = "NET-02"
	var before := state.export_state()
	var rejected := live.network_chain_submit(invalid)
	check(not rejected.accepted and rejected.message.contains("EQUIPMENT BINDING CHANGED") and state.export_state() == before, "Reject stale held equipment binding atomically with local reason")
	check(state.network_chain_rejection(preview).is_empty() and state.export_state() == before, "Readiness check is nonmutating")
	var result := live.network_chain_submit(preview)
	check(result.accepted, "Session submits validated preview")
	if not result.accepted:
		live.free()
		return
	live.advance(1.0)
	var snapshot: Dictionary = bytes_to_var(var_to_bytes(state.export_state()))
	var copy := State.new()
	var problem := copy.restore_candidate(snapshot)
	check(problem.is_empty() and copy.export_state() == snapshot, "Whole station restores mid-chain: " + problem)
	if problem.is_empty():
		for step in range(30):
			live.advance(1.0)
			copy.advance(1.0)
			check(copy.export_state() == state.export_state(), "Chain continuation preserves station state and traffic")
		check(copy.network.configuration.configured_for_use("T05") and copy.network.configuration.configured_for_use("T02") and copy.network.connection_chain_readings()[0].status == "COMPLETE", "Restored chain completes both hops")
	live.free()

func _test_reconstructed_forwarding() -> void:
	var world := Infrastructure.new(null, ReconstructionFixture.new())
	var router := NetworkRouter.new(world, null, ReconstructionFixture.new())
	var local := router.configuration
	var now := 259200
	var links: Array[Dictionary] = [_fixture_link("HF-01", "RLY-01", 96),
		_fixture_link("SAT-01", "ORB-A", 32768, 500), _fixture_link("SAT-02", "ORB-B", 32768, 500)]
	# Only two processor racks; SAT-02 is configured but initially inactive.
	links[2].linked = false
	var bindings := router.connection_bindings([
		{"uplink": "HF-01", "target": "RLY-01", "rack": "NET-01", "channel": "A"},
		{"uplink": "SAT-01", "target": "ORB-A", "rack": "NET-02"},
		{"uplink": "SAT-02", "target": "ORB-B", "rack": "NET-01"}])
	router.refresh_local(now, links)
	router.reconcile_connection_bindings(bindings)
	check(router.reconstructed_candidates(bindings).keys() == ["RLY-01"], "Empty reconstruction has only HF access without confirmed edges or active bridges")
	world.set_edge_enabled("T01", true)
	var request := local.request_change("T01", "ENABLED")
	var ack := world.receive_connection_request(local.dispatch("T01", now), now)
	check(not request.is_empty() and not ack.is_empty() and not router.reconstructed_candidates(bindings).has("RLY-02"), "Remote commit without ACK is not locally usable")
	check(local.receive_ack(ack, now), "Confirm terrestrial edge")
	for edge in ["T02", "G13", "O1", "O2", "O3", "O4", "O5"]:
		check(not local.request_change(edge, "ENABLED").is_empty(), "Queue reconstructed edge " + edge)
		check(local.receive_ack(world.receive_connection_request(local.dispatch(edge, now), now), now), "Confirm reconstructed edge " + edge)
	var routes := router.reconstructed_candidates(bindings)
	check(_contains_reconstructed_route(routes, "RLY-03", "HF-01", ["T01", "T02"]) and _contains_reconstructed_route(routes, "RLY-03", "HF-01", ["G13"]), "Confirmed ground alternatives without orbital activation")
	check(not routes.has("ORB-A") and not routes.has("ORB-B"), "Confirmed orbital edges alone do not permit forwarding")
	var first := router.activate_connection_bridge("SAT-01", ["ORB-A", "RLY-03", "ORB-B"], ["O1", "O2"], bindings)
	var second := router.activate_connection_bridge("SAT-01", ["ORB-A", "RLY-02", "ORB-B", "WX-01"], ["O4", "O5", "O3"], bindings)
	check(not first.is_empty() and not second.is_empty() and first != second, "Two explicitly selected ordered bridges")
	routes = router.reconstructed_candidates(bindings)
	check(_contains_reconstructed_route(routes, "ORB-B", "SAT-01", ["O1", "O2"]) and _contains_reconstructed_route(routes, "WX-01", "SAT-01", ["O4", "O5", "O3"]), "Both selected bridges produce candidates")
	var splice := {"uplink": "SAT-01", "nodes": ["ORB-A", "RLY-03", "ORB-B", "WX-01"], "edges": ["O1", "O2", "O3"], "rate": 128, "latency": 4}
	check(not _contains_reconstructed_route(routes, "WX-01", "SAT-01", splice.edges) and not router.reconstructed_path_valid(splice, bindings), "Never splice separate selected orbital sequences")
	var prefix := {"uplink": "SAT-01", "nodes": ["ORB-A", "RLY-03", "RLY-02", "RLY-01"], "edges": ["O1", "T02", "T01"], "rate": 80, "latency": 4}
	check(_contains_reconstructed_route(routes, "RLY-01", "SAT-01", prefix.edges) and router.reconstructed_path_valid(prefix, bindings), "Selected orbital prefix can forward over confirmed ground network")
	check(router._known_path_valid(prefix) and not router._known_path_valid(splice), "Cached structural validation respects ordered orbital prefixes")
	for target in routes:
		for path in routes[target]:
			check(router.reconstructed_path_valid(path, bindings), "All emitted candidates pass transport eligibility")
	var before := router.export_state()
	var repeat := router.reconstructed_candidates(bindings)
	world.set_edge_enabled("O1", false)
	check(router.reconstructed_candidates(bindings) == repeat and router.reconstructed_path_valid(prefix, bindings) and not router.reconstructed_path_deliverable(prefix, bindings), "Hidden physical failure changes delivery only")
	world.set_edge_enabled("O1", true)
	check(router.reconstructed_path_deliverable(prefix, bindings) and router.export_state() == before, "Planner and actual delivery check do not manufacture observations")
	var stale_bindings := bindings.duplicate(true)
	stale_bindings["SAT-01"].rack = "NET-01"
	check(not router.reconstructed_path_valid(prefix, stale_bindings) and not _contains_reconstructed_route(router.reconstructed_candidates(stale_bindings), "ORB-B", "SAT-01", ["O1", "O2"]), "Exact current equipment binding required")
	links[1].linked = false
	router.refresh_local(now, links)
	check(not router.reconstructed_path_valid(prefix, bindings) and not router._known_path_valid(prefix) and local.has_active_intent("SAT-01"), "Transient loss suspends forwarding without erasing activation or reusing stale eligibility")
	links[1].linked = true
	router.refresh_local(now, links)
	check(router.reconstructed_path_valid(prefix, bindings) and router._known_path_valid(prefix), "Same returned native link can reuse retained activation")
	check(local.disable_bridge(first) and not router.reconstructed_path_valid(prefix, bindings) and not router._known_path_valid(prefix), "Same-second bridge disable bars its prefix despite cached structural proof")
	check(_contains_reconstructed_route(router.reconstructed_candidates(bindings), "WX-01", "SAT-01", ["O4", "O5", "O3"]), "Other active bridge survives local disable")
	links[0].linked = false
	links[2].linked = true
	router.refresh_local(now, links)
	var direct := router.activate_connection_bridge("SAT-02", ["ORB-B", "RLY-02"], ["O5"], bindings)
	check(not direct.is_empty() and _contains_reconstructed_route(router.reconstructed_candidates(bindings), "RLY-01", "SAT-02", ["O5", "T01"]), "Another selected bridge reuses existing ground configuration")
	check(not local.request_change("T01", "REMOVE").is_empty() and not _contains_reconstructed_route(router.reconstructed_candidates(bindings), "RLY-01", "SAT-02", ["O5", "T01"]), "Pending removal immediately bars ground use")
	check(_contains_reconstructed_route(router.reconstructed_candidates(bindings), "RLY-01", "SAT-02", ["O5", "T02", "G13"]), "Confirmed alternate ground path survives removal")
	router.invalidate_connection_uplink("SAT-02")
	check(not _contains_reconstructed_route(router.reconstructed_candidates(bindings), "RLY-01", "SAT-02", ["O5", "T02", "G13"]), "Deliberate invalidation cannot reactivate via unchanged descriptor")
	# Explicit fault injection at the remote owner only. A silent remote
	# configuration discrepancy must not be imported into candidate ranking.
	var selected: Dictionary = {}
	for path in router.reconstructed_candidates(bindings).get("WX-01", []):
		if path.uplink == "SAT-01" and path.edges == ["O4", "O5", "O3"]:
			selected = path
	check(not selected.is_empty() and router.reconstructed_path_deliverable(selected, bindings), "Selected configured path can deliver")
	var unchanged := router.reconstructed_candidates(bindings)
	var remote_only := world.receive_connection_request({"edge": "O3", "sequence": 100, "desired": "DISABLED"}, now)
	check(not remote_only.is_empty() and world.configured_edge_state("O3") == "DISABLED", "Inject actual configuration discrepancy")
	check(router.reconstructed_candidates(bindings) == unchanged and router.reconstructed_path_valid(selected, bindings) and not router.reconstructed_path_deliverable(selected, bindings), "Actual configuration gates delivery without revealing remote truth")

# Use real HEO crosslink and remote contact windows rather than scripted
# fixture geometry for the reconstructed eligibility boundary.
func _test_reconstructed_orbital_window() -> void:
	var known := OrbitCatalogue.new()
	var world := Infrastructure.new(OrbitCatalogue.new(true))
	var router := NetworkRouter.new(world, known)
	var now := 259200 + 727
	var link := _fixture_link("SAT-LR", "HEO-001", 1024, 1000)
	link["latency"] = 2
	var links: Array[Dictionary] = [link]
	router.refresh_local(now, links)
	var bindings := router.connection_bindings([{"uplink": "SAT-LR", "target": "HEO-001", "rack": "NET-01", "transmitter": "SAT-01"}])
	var local := router.configuration
	for edge in ["X01", "S01W"]:
		check(not local.request_change(edge, "ENABLED").is_empty(), "Queue actual geometry fixture " + edge)
		check(local.receive_ack(world.receive_connection_request(local.dispatch(edge, now), now), now), "Confirm actual geometry fixture " + edge)
	var key := router.activate_connection_bridge("SAT-LR", ["HEO-001", "LEO-001", "WX-01"], ["X01", "S01W"], bindings)
	check(not key.is_empty(), "Activate actual HEO bridge")
	var route: Dictionary = {}
	for path in router.reconstructed_candidates(bindings).get("WX-01", []):
		if path.edges == ["X01", "S01W"]:
			route = path
	check(not route.is_empty() and router.reconstructed_path_deliverable(route, bindings), "Reconstructed real HEO path physically eligible")
	if route.is_empty():
		return
	var directory := world.directory()
	var remaining := 1000
	for edge in route.edges:
		var contact := Infrastructure.remaining_for(directory.edges[edge], known, now)
		if contact >= 0:
			remaining = mini(remaining, contact)
	check(remaining > 0 and remaining < 1000, "Remote LOS occurs inside fixture native link")
	if remaining <= 0 or remaining >= 1000:
		return
	router.refresh_local(now + remaining - 1, links)
	check(router.reconstructed_path_valid(route, bindings), "Reconstructed path valid until last contact second")
	router.refresh_local(now + remaining, links)
	check(not router.reconstructed_path_valid(route, bindings) and not router.reconstructed_candidates(bindings).has("WX-01") and local.has_active_intent("SAT-LR"), "Remote LOS suspends forwarding, preserves activation")
	# Catalogue revision invalidates activation; restoring membership at an
	# eligible time cannot by itself reactivate the old selected bridge.
	var ids := known.ids()
	ids.erase("orbital-001")
	router.replace_known_catalogue(OrbitCatalogue.new(false, ids), now + remaining)
	check(not local.has_active_intent("SAT-LR") and local.bridge_reading(key).is_empty(), "Withdrawn bridge is quarantined")
	router.replace_known_catalogue(known, now + remaining)
	check(local.bridge_reading(key).activation == "DORMANT" and not router.reconstructed_candidates(bindings).has("WX-01"), "Rediscovery does not activate bridge")

func _test_parallel_routes() -> void:
	var world = _test_world()
	var router = _test_router(world)
	var links: Array[Dictionary] = [_fixture_link("HF-01","RLY-01",48),
		_fixture_link("SAT-01","ORB-01",32768,100)]
	var start := 259200 + 230
	router.refresh_local(start, links)
	var bindings := _fixture_bindings(router, links)
	_seed_network_edges(router, world, ["S01"], start)
	_fixture_bridge(router, bindings, "SAT-01", ["ORB-01", "WX-01"], ["S01"])
	check(router.request_verify("WX-01"), "Manual satellite verification accepted")
	router.advance_interval(start + 1, links)
	check(router.readings().pending.size() == 2, "Independent uplinks schedule concurrent probes")
	links[1].busy = true
	for i in range(2, 9):
		router.advance_interval(start + i, links)
	var snapshot: Dictionary = router.readings()
	check(snapshot.nodes["RLY-01"].status == "REACHABLE", "HF verifies while native SAT transfer occupies other rack")
	var paused := false
	for transaction in snapshot.pending:
		if transaction.uplink == "SAT-01" and transaction.target == "WX-01":
			paused = transaction.bytes == 0 and transaction.phase == "TX"
	check(paused, "Busy uplink cannot spend routed bytes")
	links[1].busy = false
	for i in range(9, 19):
		router.advance_interval(start + i, links)
	check(router.readings().nodes["WX-01"].status == "REACHABLE", "Paused satellite exchange resumes independently")
	check(router.request_status("WX-01"), "Status query over verified satellite route")
	check(router.request_status("RLY-01"), "Independent HF status query also accepted")
	check(not router.request_status("RLY-01"), "Duplicate status query rejected")
	for i in range(19, 39):
		router.advance_interval(start + i, links)
	check(router.readings().nodes["WX-01"].report.get("source","") == "WX-01", "Satellite query delivered")
	check(router.readings().nodes["RLY-01"].report.get("source","") == "RLY-01", "HF query delivered independently")

func _test_route_evidence() -> void:
	var world = _test_world()
	var router = _test_router(world)
	var links: Array[Dictionary] = [_fixture_link("HF-01","RLY-01",48),
		_fixture_link("SAT-01","ORB-01",32768,100)]
	links[1].busy = true
	world.set_edge_enabled("T01", true)
	var start := 259200 + 230
	router.refresh_local(start, links)
	var bindings := _fixture_bindings(router, links)
	_seed_network_edges(router, world, ["T01", "T03", "S01"], start)
	_fixture_bridge(router, bindings, "SAT-01", ["ORB-01", "WX-01"], ["S01"])
	# Start the HF route first, with the satellite application occupying its link.
	check(router.request_verify("WX-01"), "Initial HF path request")
	for i in range(1, 12):
		router.advance_interval(start + i, links)
	var node: Dictionary = router.readings().nodes["WX-01"]
	check(node.status == "REACHABLE" and node.path.get("uplink","") == "HF-01", "HF route has independent verification")
	world.set_dishes("WX-01", 0)
	links[1].busy = false
	router.refresh_local(start + 11, links)
	var alternative: Dictionary = {}
	for path in router._paths("WX-01"):
		if path.uplink == "SAT-01":
			alternative = path
			break
	check(not alternative.is_empty(), "Explicit satellite alternative eligible while HF works")
	if alternative.is_empty():
		return
	router._begin("WX-01", alternative, "VERIFY")
	router.advance_interval(start + 12, links)
	check(router.request_status("WX-01"), "Working route permits query during alternative verification")
	var failed := false
	for i in range(13, 35):
		router.advance_interval(start + i, links)
		# Inspect only the attempted-path record, not hidden world truth.
		for evidence in router._records["WX-01"].evidence.values():
			if evidence.path.uplink == "SAT-01" and evidence.outcome == "NO REPLY":
				failed = true
		if failed:
			break
	check(failed, "Selected satellite alternative receives no reply")
	node = router.readings().nodes["WX-01"]
	check(node.status == "REACHABLE" and node.path.get("uplink","") == "HF-01" and node.can_query, "Failed alternative does not erase working HF evidence")
	check(node.report.get("source","") == "WX-01", "Status query completed while selected path was failing")
	var request: Dictionary = router.configuration.request_change("T01", "DISABLED")
	check(not request.is_empty(), "Disable configured prefix")
	router.refresh_local(router.readings().now, links)
	check(router.readings().nodes["WX-01"].status != "REACHABLE", "Disable invalidates affected evidence immediately")
	check(router.configuration.receive_ack(world.receive_connection_request(router.configuration.dispatch("T01", router.readings().now), router.readings().now), router.readings().now), "Fixture confirms disable")
	_seed_network_edges(router, world, ["T01"], router.readings().now)
	router.refresh_local(router.readings().now, links)
	check(router.readings().nodes["WX-01"].status != "REACHABLE", "Reconnection cannot resurrect old verification")

func _test_shared_route_capacity() -> void:
	var world = _test_world()
	var router = _test_router(world)
	var links: Array[Dictionary] = [_fixture_link("SAT-01","ORB-02",32768,130),
		_fixture_link("SAT-02","ORB-02",32768,130)]
	world.set_edge_enabled("T01", true)
	var start := 259200 + 315
	router.refresh_local(start, links)
	var bindings := _fixture_bindings(router, links)
	_seed_network_edges(router, world, ["S02", "T02", "T01", "T03"], start)
	for uplink in ["SAT-01", "SAT-02"]:
		_fixture_bridge(router, bindings, uplink, ["ORB-02", "RLY-03"], ["S02"])
	# Isolated capacity fixture starts equal-latency exchanges together to
	# force simultaneous RX. Operator verification is exercised separately.
	var a: Dictionary = {}
	var b: Dictionary = {}
	for path in router._paths("RLY-01"):
		if path.uplink == "SAT-01":
			a = path
			break
	for path in router._paths("WX-01"):
		if path.uplink == "SAT-02":
			b = path
			break
	check(a.get("uplink","") == "SAT-01" and b.get("uplink","") == "SAT-02", "Independent routes share remote terrestrial edge")
	check("T02" in a.get("edges",[]) and "T02" in b.get("edges",[]), "Common bottleneck in both paths")
	if a.is_empty() or b.is_empty():
		return
	router._begin("RLY-01",a,"STATUS")
	router._begin("WX-01",b,"STATUS")
	var saturated := false
	for i in range(1, 21):
		router.advance_interval(start + i,links)
		var snapshot: Dictionary = router.readings()
		var used: Dictionary = snapshot.edge_bytes_last_interval
		var visual: Dictionary = router.route_traffic()
		var projected := {}
		var uplink_projected := {}
		check(visual.interval_end == start + i, "Route animation sample follows authoritative interval")
		for sample in visual.routes:
			check(sample.bytes > 0 and sample.direction in ["tx", "rx"] and sample.nodes.size() == sample.edges.size() + 1, "Positive local grant has ordered path and direction")
			for edge in sample.edges:
				projected[edge] = projected.get(edge, 0) + sample.bytes
			if not uplink_projected.has(sample.uplink):
				uplink_projected[sample.uplink] = {"tx": 0, "rx": 0}
			uplink_projected[sample.uplink][sample.direction] += sample.bytes
		check(uplink_projected == router.interval_bytes(), "Map traffic exactly matches actual routed uplink bytes")
		for edge in used:
			check(int(used[edge]) <= int(snapshot.edges[edge].rate), "Shared edge aggregate byte budget " + edge)
			check(int(projected.get(edge, 0)) == int(used[edge]), "Map traffic matches shared edge grant")
		visual.routes.clear()
		check(router.route_traffic().routes.size() >= uplink_projected.size(), "Animation reading is detached")
		saturated = saturated or int(used["T02"]) == 128
	check(saturated, "Concurrent replies exercise the common 128 B/s limit")
	check(router.readings().nodes["RLY-01"].report.get("source","") == "RLY-01", "First shared-path reply completes")
	check(router.readings().nodes["WX-01"].report.get("source","") == "WX-01", "Second shared-path reply completes")

func _test_route_scheduling() -> void:
	var world = _test_world()
	var router = _test_router(world)
	var links: Array[Dictionary] = [_fixture_link("SAT-01","ORB-01",8192,100),
		_fixture_link("SAT-02","ORB-01",32768,100)]
	var start := 259200 + 230
	router.refresh_local(start,links)
	var bindings := _fixture_bindings(router, links)
	for uplink in ["SAT-01", "SAT-02"]:
		_fixture_bridge(router, bindings, uplink, ["ORB-01"], [])
	check(router.readings().nodes["ORB-01"].candidate.get("uplink","") == "SAT-02", "Capacity tie-break preserves full satellite bandwidth")
	_seed_network_edges(router, world, ["S01"], start)
	for uplink in ["SAT-01", "SAT-02"]:
		_fixture_bridge(router, bindings, uplink, ["ORB-01", "WX-01"], ["S01"])
	router.refresh_local(259200 + 353,links)
	check(not router.readings().nodes["WX-01"].candidate.is_empty(), "Short predicted window is still a known opportunity")
	check(not router.request_verify("WX-01"), "Do not begin verification too close to remote LOS")
	router.advance_interval(259200 + 354,links)
	for transaction in router.readings().pending:
		check(transaction.target != "WX-01", "Automatic probe respects remaining contact window")

	# A busy local channel must age evidence without fabricating NO REPLY.
	router = _test_router(world)
	links = [_fixture_link("HF-01","RLY-01",48)]
	router.refresh_local(start,links)
	_fixture_bindings(router, links)
	for i in range(1, 8):
		router.advance_interval(start+i,links)
	check(router.readings().nodes["RLY-01"].status == "REACHABLE", "Initial direct route verified")
	links[0].busy = true
	for i in range(8, 65):
		router.advance_interval(start+i,links)
	check(router.readings().nodes["RLY-01"].status == "STALE", "Local scheduling delay ages evidence without failed reply")

func _test_routed_reply_timing() -> void:
	# TX at +1, four transit intervals at +2..5, twelve eligible
	# receive intervals at +6..17. Hidden failure timing cannot shorten this.
	for failure_second in [1, 3, 5]:
		var world = _test_world()
		var router = _test_router(world)
		var links: Array[Dictionary] = [_fixture_link("HF-01","RLY-01",48)]
		world.set_edge_enabled("T01", true)
		var start := 259200
		router.refresh_local(start,links)
		_fixture_bindings(router, links)
		_seed_network_edges(router, world, ["T01"], start)
		router.refresh_local(start, links)
		var path: Dictionary = router._best("RLY-02","VERIFY")
		router._begin("RLY-02",path,"VERIFY")
		for i in range(1, 17):
			if i == failure_second:
				world.set_edge_enabled("T01",false)
			router.advance_interval(start+i,links)
			var snapshot: Dictionary = router.readings()
			var activity: Dictionary = router.interval_bytes().get("HF-01", {})
			check(activity.get("rx",0) == 0, "Failed remote hop never invents local RX")
			if i == 1:
				check(activity.get("tx",0) == snapshot.pending[0].total, "Failed remote hop still records actual local TX")
			check(snapshot.nodes["RLY-02"].status != "NO REPLY", "No premature timeout at interval %d (failure %d)" % [i,failure_second])
			if i == 1:
				check(snapshot.pending[0].phase == "TRANSIT" and snapshot.pending[0].bytes == snapshot.pending[0].total, "Local request completes even if remote hop fails")
			if i == 5:
				check(snapshot.pending[0].phase == "WAIT REPLY" and snapshot.pending[0].reply_wait_seconds == 0, "Transit and reply clocks independent")
			check(not snapshot.pending[0].has("request_lost") and not snapshot.pending[0].has("reply_lost"), "Latent loss is private")
		router.advance_interval(start+17,links)
		check(router.readings().nodes["RLY-02"].status == "NO REPLY", "Full response timeout after modeled transit")

func _test_network_report_freshness() -> void:
	var world = _test_world()
	var router = _test_router(world)
	var links: Array[Dictionary] = [_fixture_link("HF-01","RLY-01",48)]
	var start := 259200
	router.refresh_local(start,links)
	_fixture_bindings(router, links)
	check(router.readings().nodes["RLY-01"].equipment_observation.quality == "UNKNOWN", "No report at startup")
	for i in range(1, 8):
		router.advance_interval(start+i,links)
	check(router.request_status("RLY-01"), "Query verified status service")
	for i in range(8, 18):
		router.advance_interval(start+i,links)
	var node: Dictionary = router.readings().nodes["RLY-01"]
	check(node.equipment_observation.quality == "CURRENT", "Received report has independent freshness")
	check(node.report.get("equipment",{}).get("functioning_sat_terminals",-1) == 0, "Structured equipment observation received")
	if node.report.is_empty():
		return
	var report: Dictionary = node.report.duplicate(true)
	links[0].linked = false
	router.refresh_local(start+18,links)
	node = router.readings().nodes["RLY-01"]
	check(node.status != "REACHABLE" and node.equipment_observation.quality == "CURRENT", "Route loss does not invalidate report")
	links[0].linked = true
	for i in range(19, 340):
		router.advance_interval(start+i,links)
	node = router.readings().nodes["RLY-01"]
	check(node.status == "REACHABLE" and node.equipment_observation.quality == "STALE", "Fresh connectivity does not refresh old equipment report")
	check(node.report == report and node.services.STATUS.configuration == "ON DEMAND", "Status report preserved; no invented subscription")
	node.equipment_observation.report.equipment.functioning_sat_terminals = 99
	check(router.readings().nodes["RLY-01"].report == report, "Observation snapshot detached")

# Offline candidate parity and discrete half-open contact semantics. The live
# station still runs the original two-target fixture until integration.
# Compare the timing-only presentation API against the original full geometry
# path, including past queries, exact boundaries and catalogue withdrawal.
func _check_timing_prediction(contacts: SatelliteContacts, id: String, now: int) -> void:
	var full := contacts.prediction(id, now)
	var narrow := contacts.timing_prediction(id, now)
	for key in ["azimuth_deg", "azimuth_valid", "elevation_deg", "range_km"]:
		full.erase(key)
	check(narrow == full, "Timing-only contact parity " + id + "/" + str(now))

func _test_timing_predictions() -> void:
	var known := OrbitCatalogue.new()
	var contacts := SatelliteContacts.new(null, known)
	for id in known.ids():
		var protocol := known.protocol_id(id)
		var windows: Array = OrbitBaseline.RECORDS[id].windows
		for now in [0, -60, 259200, OrbitGeometry.CYCLE_SECONDS - 1, OrbitGeometry.CYCLE_SECONDS, 10000 * OrbitGeometry.CYCLE_SECONDS]:
			_check_timing_prediction(contacts, protocol, int(now))
		if not windows.is_empty():
			var aos: int = int(windows[0][0]) - OrbitBaseline.SCENARIO_PHASE_OFFSET
			var los: int = int(windows[0][1]) - OrbitBaseline.SCENARIO_PHASE_OFFSET
			for now in [aos - 1, aos, los - 1, los, los + 59, los + 60]:
				_check_timing_prediction(contacts, protocol, int(now))
	var full := contacts.predictions(259200)
	var timing := contacts.timing_predictions(259200)
	check(full.size() == timing.size(), "Timing projection preserves catalogue membership")
	for index in range(timing.size()):
		check(full[index].id == timing[index].id, "Timing projection preserves catalogue order")
	contacts.replace_known_catalogue(OrbitCatalogue.new(false, OrbitBaseline.PUBLISHED_IDS))
	check(contacts.timing_prediction("HEO-001", 259200).is_empty() and contacts.timing_predictions(259200).size() == 20, "Timing projection respects catalogue withdrawal")
	var fixture := SatelliteContacts.new(null, null, TimingFixture.new())
	for id in fixture.targets():
		for now in [0, 15, 359, 360, 419, 420, 7200]:
			_check_timing_prediction(fixture, id, int(now))
	var state := State.new()
	var before := state.export_state()
	var full_reading := state.satellites.readings(259200)
	var overview := state.satellites.readings(259200, false)
	check(overview.units == full_reading.units and overview.long_range == full_reading.long_range, "Overview retains exact equipment readings")
	check(overview.predictions == state.satellites.contacts.timing_predictions(259200), "Overview uses timing-only constellation")
	check(state.export_state() == before, "Timing-only reads do not change authoritative state")

# Independent linear oracle for the original contact selection algorithm.
func _linear_contact_reference(windows: Array, now: int, offset: int) -> Dictionary:
	var result := {"visible": false, "has_contact": not windows.is_empty(), "continuous": false,
		"start": null, "end": null, "seconds_to_start": null, "seconds_remaining": 0}
	if windows.is_empty():
		return result
	var cycle := OrbitGeometry.CYCLE_SECONDS
	if windows.size() == 1 and windows[0] == [0, cycle]:
		result.visible = true
		result.continuous = true
		result.seconds_to_start = 0
		result.seconds_remaining = null
		return result
	var phase := OrbitGeometry.cycle_phase(now, offset)
	for shift in [-cycle, 0, cycle]:
		for item in windows:
			var start: int = int(item[0]) + int(shift)
			var end: int = int(item[1]) + int(shift)
			if end <= phase:
				continue
			result.visible = start <= phase
			result.start = now + start - phase
			result.end = now + end - phase
			result.seconds_to_start = maxi(0, start - phase)
			result.seconds_remaining = end - phase if result.visible else 0
			return result
	return result

func _test_indexed_contact_windows() -> void:
	var cycle := OrbitGeometry.CYCLE_SECONDS
	var sets: Array = [[], [[0, cycle]], [[100, 200]], [[20, 50], [cycle - 10, cycle + 15]]]
	for id in OrbitBaseline.RECORDS:
		sets.append(OrbitBaseline.RECORDS[id].windows)
	for site in OrbitBaseline.REMOTE_SITES.values():
		for windows in site.windows.values():
			sets.append(windows)
	for edge in OrbitBaseline.CROSSLINKS.values():
		sets.append(edge.windows)
	for windows in sets:
		check(OrbitCatalogue.valid_windows(windows), "Indexed search fixture uses canonical windows")
		var times: Array = [-cycle - 1, -60, -1, 0, 1, cycle - 1, cycle, cycle + 1, 10000 * cycle]
		for window in windows:
			for boundary in window:
				for delta in [-1, 0, 1]:
					times.append(int(boundary) + delta)
		for phase_time in times:
			for offset in [0, OrbitBaseline.SCENARIO_PHASE_OFFSET]:
				var now: int = int(phase_time) - int(offset)
				check(OrbitCatalogue.contact_at(windows, now, offset) == _linear_contact_reference(windows, now, offset), "Indexed window parity at " + str(now))
	var known := OrbitCatalogue.new()
	var subset := OrbitCatalogue.new(false, ["orbital-017"])
	for id in known.ids():
		var serial := int(id.get_slice("-", 1))
		var alias := "LEO-%03d" % serial if serial <= 20 else "HEO-%03d" % (serial - 20)
		check(known.protocol_id(id) == alias and known.object_id(alias) == id, "Indexed protocol identity " + id)
	check(subset.protocol_id("orbital-021").is_empty() and subset.object_id("HEO-001").is_empty() and subset.object_id("LEO-017") == "orbital-017", "Index respects exact catalogue membership")
	check(known.object_id("LEO-999").is_empty() and known.protocol_id("unknown").is_empty(), "Index rejects unknown identities")

func _test_orbital_foundation() -> void:
	_test_timing_predictions()
	_test_indexed_contact_windows()
	var known := OrbitCatalogue.new()
	var world := OrbitCatalogue.new(true)
	check(known.ids().size() == 22 and world.ids().size() == 22, "Independent initial orbital catalogues")
	var leo_only := OrbitCatalogue.new(false, OrbitBaseline.PUBLISHED_IDS)
	check(leo_only.definition("orbital-021").is_empty() and leo_only.prediction("orbital-021", 259200).is_empty(), "LEO-only independently provisioned directory cannot expose HEO")
	check(known.definition("orbital-021").designation == "HEO-001", "Development known directory includes HEO")
	check(world.definition("orbital-021").designation == "HEO-001", "Actual HEO definition exists")
	var detached := known.definition("orbital-017")
	detached.phase = 0.0
	check(known.definition("orbital-017").phase != 0.0 and world.definition("orbital-017").phase == known.definition("orbital-017").phase, "Detached initial definitions")
	var start := 259200
	var first := known.prediction("orbital-017", start)
	check(not first.visible and first.seconds_to_start == 45 and first.start == start + 45 and first.end == start + 494, "Prototype opening AOS/LOS")
	check(absf(float(first.current_pointing.azimuth_deg) - 207.2606932243) < 0.000001 and absf(float(first.current_pointing.elevation_deg) - 18.2987534963) < 0.000001 and absf(float(first.current_pointing.range_km) - 1833.50903009) < 0.00001, "LEO pointing agrees with Python reference")
	check(absf(float(first.marker.azimuth_deg) - 213.7346579022) < 0.000001 and first.marker.visible, "Next AOS marker is not current pointing")
	check(known.prediction("orbital-017", start + 45).visible and not known.prediction("orbital-017", start + 494).visible, "AOS inclusive; LOS exclusive")
	check(known.prediction("orbital-010", start).seconds_to_start == 96, "Second opening contact")
	var heo := world.prediction("orbital-021", start)
	check(heo.visible and absf(float(heo.current_pointing.elevation_deg) - 60.3769762622) < 0.000001 and absf(float(heo.current_pointing.range_km) - 40263.167251814) < 0.00001, "HEO reference pointing")
	check(world.definition("orbital-022").phase - world.definition("orbital-021").phase == 180.0 and world.definition("orbital-022").rev == world.definition("orbital-021").rev, "Fixed HEO phase separation")
	var cycle := OrbitGeometry.CYCLE_SECONDS
	var seam: Array = [[cycle - 10, cycle + 20]]
	check(OrbitCatalogue.valid_windows(seam), "Accept wrapped contact")
	var across := OrbitCatalogue.contact_at(seam, 5)
	check(across.visible and across.start == -10 and across.end == 20 and across.seconds_remaining == 15, "Contact from previous cycle crosses seam")
	check(not OrbitCatalogue.contact_at(seam, 20).visible and OrbitCatalogue.contact_at(seam, 20).start == cycle - 10, "Wrapped LOS and next AOS")
	check(OrbitCatalogue.contact_at([], 0).start == null and not OrbitCatalogue.contact_at([], 0).has_contact, "No contact does not invent AOS")
	var continuous := OrbitCatalogue.contact_at([[0, cycle]], 123)
	check(continuous.continuous and continuous.visible and continuous.end == null and continuous.seconds_remaining == null, "Continuous contact does not invent LOS")
	check(not OrbitCatalogue.valid_windows([[0, 20], [10, 30]]) and not OrbitCatalogue.valid_windows([[0, 20], [cycle-10, cycle+10]]), "Reject overlap including seam")
	check(is_equal_approx(OrbitGeometry.terrain_horizon(0.0), OrbitGeometry.terrain_horizon(360.0)) and OrbitGeometry.terrain_horizon(180.0) > 25.9, "Circular terrain and southern ridge")
	var circular := {"rev": 57, "inclination": 0.0, "eccentricity": 0.0, "raan": 0.0, "periapsis": 0.0, "phase": 0.0}
	var equator := {"latitude": 0.0, "longitude": 0.0, "height_km": 0.0, "floor_deg": 10.0}
	var overhead := OrbitGeometry.pointing(circular, 0, equator)
	check(overhead.visible and not overhead.azimuth_valid and is_equal_approx(float(overhead.elevation_deg), 90.0) and absf(float(overhead.range_km) - (OrbitGeometry.semi_major_axis(57) - OrbitGeometry.EARTH_RADIUS_KM)) < 0.000001, "Equatorial zenith and independent range")
	circular.eccentricity = 0.99
	check(not OrbitGeometry.valid_elements(circular) and OrbitGeometry.position_at(circular, 0).is_empty(), "Reject Earth-intersecting orbit")
	var window_count := 0
	for id in world.ids():
		var record: Dictionary = OrbitBaseline.RECORDS[id]
		var windows: Array = record.windows
		window_count += windows.size()
		for interval in windows:
			var aos: int = int(interval[0]) - OrbitBaseline.SCENARIO_PHASE_OFFSET
			var los: int = int(interval[1]) - OrbitBaseline.SCENARIO_PHASE_OFFSET
			# Python-baked boundaries agree with independently evaluated GDScript geometry.
			var before_aos := OrbitGeometry.pointing(record, aos - 1, OrbitGeometry.MERIDIAN, OrbitBaseline.SCENARIO_PHASE_OFFSET)
			var at_aos := OrbitGeometry.pointing(record, aos, OrbitGeometry.MERIDIAN, OrbitBaseline.SCENARIO_PHASE_OFFSET)
			var before_los := OrbitGeometry.pointing(record, los - 1, OrbitGeometry.MERIDIAN, OrbitBaseline.SCENARIO_PHASE_OFFSET)
			var at_los := OrbitGeometry.pointing(record, los, OrbitGeometry.MERIDIAN, OrbitBaseline.SCENARIO_PHASE_OFFSET)
			check(not before_aos.visible and at_aos.visible and before_los.visible and not at_los.visible, "Baked boundary parity " + id + "/" + str(aos))
		for t in [0, 12345, cycle - 1]:
			var now: int = int(t)
			var a := world.prediction(id, now)
			var b := world.prediction(id, now + 10000 * cycle)
			check(a.current_pointing == b.current_pointing and a.visible == b.visible and a.seconds_to_start == b.seconds_to_start and a.seconds_remaining == b.seconds_remaining, "Geometry repeats at long time " + id)
	check(window_count == 834, "All retained local intervals installed")

func _test_orbital_remote_contacts() -> void:
	var known := OrbitCatalogue.new()
	var world := OrbitCatalogue.new(true)
	var start := 259200
	var cycle := OrbitGeometry.CYCLE_SECONDS
	check(known.remote_sites() == ["RLY-03", "WX-01"], "Two provisional remote observers")
	check(known.remote_ids("WX-01").size() == 15 and known.remote_ids("RLY-03").size() == 15, "Thirty candidate compatible edges")
	check(known.remote_contact("orbital-014", "WX-01", start).is_empty() and known.remote_contact("orbital-021", "WX-01", start).is_empty() and world.remote_contact("orbital-021", "WX-01", start).is_empty(), "No incompatible or HEO ground edge")
	check(known.remote_contact("orbital-010", "INVALID", start).is_empty() and known.remote_observer("INVALID").is_empty(), "Reject unknown remote observer")
	var detached := known.remote_observer("WX-01")
	detached.latitude = 0.0
	check(known.remote_observer("WX-01").latitude == -70.8 and world.remote_observer("WX-01").latitude == -70.8, "Detached observer definitions")
	var wx := known.remote_contact("orbital-010", "WX-01", start + 249)
	check(not wx.visible and wx.start == start + 250 and wx.end == start + 722, "Remote WX AOS independent of local contact")
	check(known.prediction("orbital-010", start + 249).visible and not known.simultaneous_contact("orbital-010", "WX-01", start + 249).visible, "Local visibility alone insufficient")
	var overlap := known.simultaneous_contact("orbital-010", "WX-01", start + 250)
	check(overlap.visible and overlap.seconds_remaining == 330, "WX route ends at earlier local LOS")
	check(not known.simultaneous_contact("orbital-010", "WX-01", start + 580).visible and known.remote_contact("orbital-010", "WX-01", start + 580).visible, "Remote visibility can outlast local LOS")
	var relay := known.simultaneous_contact("orbital-016", "RLY-03", start + 376)
	check(relay.visible and relay.seconds_remaining == 276, "Relay route ends at earlier remote LOS")
	check(not known.simultaneous_contact("orbital-016", "RLY-03", start + 652).visible and known.prediction("orbital-016", start + 652).visible, "Remote LOS ends route without ending local contact")
	var remote_count := 0
	for site in known.remote_sites():
		var observer := known.remote_observer(site)
		for id in known.remote_ids(site):
			var record: Dictionary = OrbitBaseline.RECORDS[id]
			var windows: Array = OrbitBaseline.REMOTE_SITES[site].windows[id]
			remote_count += windows.size()
			for interval in windows:
				var aos: int = int(interval[0]) - OrbitBaseline.SCENARIO_PHASE_OFFSET
				var los: int = int(interval[1]) - OrbitBaseline.SCENARIO_PHASE_OFFSET
				var before_aos := OrbitGeometry.pointing(record, aos - 1, observer, OrbitBaseline.SCENARIO_PHASE_OFFSET)
				var at_aos := OrbitGeometry.pointing(record, aos, observer, OrbitBaseline.SCENARIO_PHASE_OFFSET)
				var before_los := OrbitGeometry.pointing(record, los - 1, observer, OrbitBaseline.SCENARIO_PHASE_OFFSET)
				var at_los := OrbitGeometry.pointing(record, los, observer, OrbitBaseline.SCENARIO_PHASE_OFFSET)
				check(not before_aos.visible and at_aos.visible and before_los.visible and not at_los.visible, "Remote baked boundary parity " + site + "/" + id + "/" + str(aos))
				var reading := known.remote_contact(id, site, aos)
				var repeated := known.remote_contact(id, site, aos + 10000 * cycle)
				check(reading.visible and repeated.visible and reading.seconds_remaining == repeated.seconds_remaining and repeated.start - reading.start == 10000 * cycle, "Remote repeat parity " + site + "/" + id)
	check(remote_count == 1309, "All retained compatible remote intervals installed")
	check(known.crosslink_ids() == ["X01", "X02", "X03", "X04"], "Sparse compatible orbital crosslinks")
	check(OrbitCatalogue.new(false, OrbitBaseline.PUBLISHED_IDS).crosslink_ids().is_empty(), "No hidden crosslinks when HEO is unknown")
	var crosslink_count := 0
	for id in known.crosslink_ids():
		var windows: Array = OrbitBaseline.CROSSLINKS[id].windows
		crosslink_count += windows.size()
		for interval in windows:
			var aos: int = int(interval[0]) - OrbitBaseline.SCENARIO_PHASE_OFFSET
			var los: int = int(interval[1]) - OrbitBaseline.SCENARIO_PHASE_OFFSET
			check(not world.crosslink_visible(id, aos - 1) and world.crosslink_visible(id, aos) and world.crosslink_visible(id, los - 1) and not world.crosslink_visible(id, los), "Crosslink Earth obstruction boundary " + id + "/" + str(aos))
			var reading := known.crosslink_contact(id, aos)
			var repeated := known.crosslink_contact(id, aos + 10000 * cycle)
			check(reading.visible and repeated.visible and reading.seconds_remaining == repeated.seconds_remaining, "Crosslink repeats at long time " + id)
	check(crosslink_count == 230, "All four crosslink interval sets installed")

func _test_live_orbital_constellation() -> void:
	var session := Session.new()
	var state := session.state
	var start := state.scenario_seconds()
	var snapshot := state.satellites.readings(start)
	check(snapshot.predictions.size() == 22 and state.actual_orbits.ids().size() == 22, "Production composes expanded constellation")
	check(snapshot.predictions[0].id == "LEO-001" and state.satellites.contacts.prediction("LEO-017", start).seconds_to_start == 45, "Production uses refined opening")
	var directory := state.network.readings()
	check(directory.nodes.size() == 27 and directory.edges.size() == 38 and directory.nodes.has("HEO-001") and directory.nodes.has("HEO-002") and not directory.nodes.has("ORB-01"), "Known topology includes HEO and four crosslinks without legacy targets")
	check(directory.nodes.has("RLY-04") and not directory.edges.has("T01") and directory.edges["T04"].a == "RLY-01" and directory.edges["T04"].b == "RLY-04" and directory.edges["T05"].a == "RLY-01" and directory.edges["T05"].b == "RLY-02", "Production topology routes around escarpment without retired direct link")
	for edge in ["T02", "T03", "T04", "T05"]:
		check(state.external_world.edge_available(edge, start) and not directory.edges[edge].configured, "Healthy initial physical ground link still requires explicit logical establishment: " + edge)
	check(state.external_world.relay_upstream(), "Production RLY-01 has physically available upstream relay")
	check(not session.satellite_command("target", "SAT-02", "HEO-001").accepted and not session.satellite_command("target", "SAT-02", "ORB-01").accepted, "Reject ordinary single-dish HEO and legacy target commands")
	var crosslink_now: int = int(OrbitBaseline.CROSSLINKS["X01"].windows[0][0]) - OrbitBaseline.SCENARIO_PHASE_OFFSET
	check(state.external_world.edge_available("X01", crosslink_now), "Actual compatible crosslink is usable during geometry window")
	state.external_world.set_edge_enabled("X01", false)
	state.network.refresh_local(crosslink_now, [])
	check(state.network.readings().edges["X01"].predicted and not state.external_world.edge_available("X01", crosslink_now), "Crosslink fault remains distinct from known prediction")
	state.external_world.set_edge_enabled("X01", true)
	state.network.refresh_local(start, state.network_uplinks(start))
	check(session.satellite_command("target", "SAT-02", "LEO-010").accepted, "Configure production satellite")
	check(session.satellite_command("track", "SAT-02").accepted and session.satellite_data_command("rack", "SAT-02", "NET-01").accepted, "Configure production tracking and rack")
	check(state.external_world.set_edge_enabled("S10W", false), "Actual world edge can fail independently")
	state.network.refresh_local(start + 250, [])
	check(state.network.readings().edges["S10W"].predicted and not state.external_world.edge_available("S10W", start + 250), "Known geometry never exposes actual outage")
	state.external_world.set_edge_enabled("S10W", true)
	state.network.refresh_local(start, state.network_uplinks(start))
	session.advance(180.0)
	var unit: Dictionary = state.satellites.readings(state.scenario_seconds()).units["SAT-02"]
	check(unit.contact == "LOCKED" and unit.prediction.visible, "Production LEO acquisition with bounded drive")
	check(session.satellite_data_command("connect", "SAT-02").accepted, "Production registration begins")
	session.advance(4.0)
	check(state.satellites.data_session("SAT-02").state == "LINKED", "Production registration completes")
	_seed_network_edges(state.network, state.external_world, ["S10W"], state.scenario_seconds())
	_fixture_bridge(state.network, state.network_bindings(), "SAT-02", ["LEO-010", "WX-01"], ["S10W"])
	session.advance(76.0)
	check(state.network.readings().edges["S10W"].predicted and state.network.readings().nodes["WX-01"].candidate.get("uplink", "") == "SAT-02", "Production route opportunity")
	state.external_world.set_beacon("LEO-010", false)
	session.advance(1.0)
	check(state.satellites.data_session("SAT-02").state == "LOST" and state.satellites.readings(state.scenario_seconds()).units["SAT-02"].prediction.visible, "Actual beacon loss interrupts session without revising forecast")
	state.external_world.set_beacon("LEO-010", true)
	session.advance(9.0)
	check(state.satellites.data_session("SAT-02").state == "LINKED", "Retained bridge automatically reacquires same target")
	var ids := state.known_orbits.ids()
	var original_ids := ids.duplicate()
	ids.erase("orbital-010")
	var time := state.scenario_seconds()
	var traffic := state.network.interval_bytes()
	check(not state.revise_known_orbits(["orbital-999"]) and state.known_orbits.ids() == original_ids and state.known_orbit_revision == 0, "Reject unsupported membership atomically")
	check(state.revise_known_orbits(ids) and state.known_orbit_revision == 1, "Withdraw one known LEO through owner transaction")
	var withdrawn := state.satellites.readings(time)
	check(withdrawn.predictions.size() == 21 and withdrawn.units["SAT-02"].target.is_empty() and not withdrawn.units["SAT-02"].track_requested and state.satellites.data_session("SAT-02").state == "LOST", "Withdraw target, lock and native session together")
	check(not state.network.readings().edges.has("S10W") and not state.network.readings().edges.has("X03") and not state.network.readings().nodes.has("LEO-010") and state.actual_orbits.ids().size() == 22 and state.external_world.beacon_available("LEO-010"), "Known withdrawal does not alter world or leak retired node")
	check(state.scenario_seconds() == time and state.network.interval_bytes() == traffic, "Revision advances no time or bytes")
	check(state.revise_known_orbits(original_ids) and state.known_orbit_revision == 2, "Restore published LEO membership")
	var restored := state.network.readings()
	check(restored.edges.has("S10W") and restored.edges.has("X03") and not restored.edges["X03"].configured and restored.edges["S10W"].configured and restored.nodes["WX-01"].candidate.is_empty() and restored.nodes["LEO-010"].route_observations.is_empty(), "Reintroduction retains configuration but not activation or evidence")
	check(not state.satellites.reserves_rack("NET-01") and state.satellites.data_session("SAT-02").rack == "NET-01", "Withdrawal releases reservation without erasing rack configuration")
	session.free()

# Paired controls are owned by the simulation, independently of the UI.
func _test_long_range_configuration() -> void:
	var session := Session.new()
	var state := session.state
	var model := state.satellites
	var start := state.scenario_seconds()
	check(model.long_range_readings().mode == "STANDARD", "Ordinary satellite mode at startup")
	check(not session.satellite_command("mode", "HF-01", "LONG RANGE").accepted and not session.satellite_command("mode", "SAT-01", "INVALID").accepted, "Reject invalid mode commands")
	check(not session.satellite_command("tx", "SAT-01", "SAT-02").accepted, "No shared role configuration in standard mode")
	check(session.satellite_command("target", "SAT-01", "LEO-017").accepted and session.satellite_command("target", "SAT-02", "LEO-010").accepted, "Configure independent LEO targets")
	check(session.satellite_data_command("rack", "SAT-01", "NET-01").accepted and session.satellite_data_command("rack", "SAT-02", "NET-02").accepted, "Configure independent LEO racks")
	check(session.satellite_command("track", "SAT-02").accepted, "Track LEO before mode transition")
	check(not session.satellite_command("mode", "SAT-01", "LONG RANGE").accepted, "Mode transition requires both dishes held")
	session.advance(180.0)
	check(session.satellite_data_command("connect", "SAT-02").accepted, "Begin LEO registration")
	check(session.satellite_command("hold", "SAT-02").accepted, "Hold tracking while session active")
	check(not session.satellite_command("mode", "SAT-01", "LONG RANGE").accepted, "Mode transition requires DROP even when both held")
	check(session.satellite_data_command("disconnect", "SAT-02").accepted, "Drop LEO session")
	var now := state.scenario_seconds()
	var traffic := state.communications_traffic()
	var demand: float = state.electrical.readings().demand_kw
	check(session.satellite_command("mode", "SAT-02", "LONG RANGE").accepted, "Either dish requests pair mode")
	var snap := model.readings(now)
	check(snap.long_range.mode == "LONG RANGE" and snap.units["SAT-01"].role == "TX" and snap.units["SAT-02"].role == "RX", "Shared mode and initial TX/RX roles")
	check(snap.units["SAT-01"].target.is_empty() and snap.units["SAT-02"].target.is_empty() and not snap.units["SAT-01"].track_requested and not snap.units["SAT-02"].track_requested, "Mode entry does not select or track a target")
	check(not session.satellite_command("target", "SAT-01", "LEO-017").accepted and not session.satellite_command("target", "SAT-02", "HEO-999").accepted, "Reject LEO or unknown target in long-range mode")
	check(session.satellite_command("target", "SAT-02", "HEO-001").accepted, "Configure one shared HEO target")
	check(session.satellite_command("tx", "SAT-01", "SAT-02").accepted and not session.satellite_command("tx", "SAT-01", "HF-01").accepted, "Swap roles atomically")
	check(session.satellite_data_command("rack", "SAT-02", "NET-01").accepted, "Configure one shared rack")
	snap = model.readings(now)
	check(snap.long_range.data.rack == "NET-01" and snap.long_range.data.rack_ready and not model.reserves_rack("NET-01"), "Inactive shared rack is configured but not reserved")
	check(model.data_session("SAT-01").rack == "NET-01" and model.data_session("SAT-02").rack == "NET-02" and model.long_range_session() != model.data_session("SAT-01"), "Ordinary rack configurations remain independent")
	check(snap.units["SAT-01"].target == "HEO-001" and snap.units["SAT-02"].target == "HEO-001" and snap.units["SAT-01"].role == "RX" and snap.units["SAT-02"].role == "TX", "Shared target and swapped roles reflected on both dishes")
	check(not session.satellite_data_command("connect", "SAT-01").accepted and not session.satellite_data_command("connect", "SAT-02").accepted, "Coupled mode cannot connect before both dishes acquire readiness")
	check(state.scenario_seconds() == now and state.communications_traffic() == traffic and is_equal_approx(float(state.electrical.readings().demand_kw), demand), "Configuration commands neither advance time/traffic nor invent additional power demand")
	check(session.satellite_command("track", "SAT-01").accepted, "TRACK from either dish commands the pair")
	check(not session.satellite_command("target", "SAT-02", "HEO-002").accepted and not session.satellite_command("mode", "SAT-02", "STANDARD").accepted, "Shared tracking inhibits target or mode changes")
	var before := model.readings(now)
	session.advance(2.0)
	var after := model.readings(state.scenario_seconds())
	check(after.units["SAT-01"].track_requested and after.units["SAT-02"].track_requested, "Both dishes receive shared tracking intent")
	check(after.units["SAT-01"].ice_interlock and after.units["SAT-01"].azimuth_deg == before.units["SAT-01"].azimuth_deg and after.units["SAT-01"].elevation_deg == before.units["SAT-01"].elevation_deg, "Iced dish remains mechanically inhibited")
	check(after.units["SAT-02"].azimuth_deg != before.units["SAT-02"].azimuth_deg or after.units["SAT-02"].elevation_deg != before.units["SAT-02"].elevation_deg, "Healthy dish moves independently under shared intent")
	check(after.units["SAT-02"].measurement.is_empty() and not after.long_range.data.can_connect, "TX has no fictitious receiver reading; iced RX inhibits registration")
	var coupled_links := model.network_uplinks(state.scenario_seconds())
	check(coupled_links.size() == 1 and coupled_links[0].id == "SAT-LR" and coupled_links[0].configured and not coupled_links[0].linked and coupled_links[0].rate == 0, "Only configured shared uplink exists during coupled operation")
	check(session.satellite_command("hold", "SAT-02").accepted and session.satellite_command("mode", "SAT-01", "STANDARD").accepted, "Shared HOLD and explicit exit")
	snap = model.readings(state.scenario_seconds())
	check(snap.units["SAT-01"].target == "LEO-017" and snap.units["SAT-02"].target == "LEO-010" and not snap.units["SAT-01"].track_requested and not snap.units["SAT-02"].track_requested, "Exit restores LEO configuration without automatic tracking")
	check(snap.units["SAT-01"].data.rack == "NET-01" and snap.units["SAT-02"].data.rack == "NET-02" and not snap.units["SAT-02"].data.active, "Exit restores rack configuration without reconnecting")
	check(session.satellite_command("mode", "SAT-02", "LONG RANGE").accepted and model.long_range_readings().target == "HEO-001", "Retain shared HEO configuration for explicit reentry")
	check(session.satellite_command("track", "SAT-02").accepted, "Resume shared tracking explicitly")
	var ids := state.known_orbits.ids()
	ids.erase("orbital-021")
	ids.erase("orbital-017")
	var revision_time := state.scenario_seconds()
	check(state.revise_known_orbits(ids), "Withdraw shared target and dormant LEO target")
	snap = model.readings(revision_time)
	check(snap.long_range.target.is_empty() and not snap.long_range.track_requested and snap.units["SAT-01"].target.is_empty() and snap.units["SAT-02"].target.is_empty(), "Shared target withdrawal holds both dishes")
	check(session.satellite_command("mode", "SAT-01", "STANDARD").accepted, "Return to ordinary mode after withdrawal")
	snap = model.readings(revision_time)
	check(snap.units["SAT-01"].target.is_empty() and snap.units["SAT-02"].target == "LEO-010", "Withdrawn dormant LEO target is not restored")
	check(state.scenario_seconds() == revision_time and revision_time == start + 182, "Mode and membership transitions advance no time")
	session.free()

# Exercise actual paired HEO acquisition through the station command boundary.
func _test_long_range_session() -> void:
	var session := Session.new()
	var state := session.state
	var model := state.satellites
	var data = model.long_range_session()
	check(model.long_range_loss_db(40000.0) == 0.0 and absf(model.long_range_loss_db(20000.0) + 6.020599913) < 0.000001, "Range-dependent HEO reference loss")
	check(session.satellite_command("mode", "SAT-01", "LONG RANGE").accepted, "Enter long range")
	check(session.satellite_command("target", "SAT-01", "HEO-001").accepted, "Select visible HEO")
	check(session.satellite_data_command("rack", "SAT-02", "NET-01").accepted, "Shared rack configuration")
	check(session.satellite_command("track", "SAT-02").accepted, "Shared tracking")
	check(not session.satellite_data_command("connect", "SAT-02").accepted, "Iced TX and unacquired RX inhibit connect")
	state.environment.set_conditions(5.0, 0.0)
	session.satellite_command("heater", "SAT-01", "DE-ICE")
	session.advance(180.0)
	var snapshot := model.readings(state.scenario_seconds())
	check(snapshot.units["SAT-01"].contact == "TX READY" and snapshot.units["SAT-01"].measurement.is_empty(), "TX local readiness, no remote measurement")
	check(snapshot.units["SAT-02"].contact == "LOCKED" and snapshot.units["SAT-02"].measurement.carrier and snapshot.long_range.data.can_connect, "Actual HEO downlink and local TX ready")
	check(session.hf_command("channel", "B").accepted and session.hf_command("rack", "NET-01").accepted and session.hf_command("connect").accepted, "HF reserves configured shared rack first")
	check(not session.satellite_data_command("connect", "SAT-01").accepted and not data.rack_free, "HF contention inhibits shared acquisition")
	check(session.hf_command("disconnect").accepted, "Release HF rack")
	check(session.satellite_data_command("connect", "SAT-02").accepted and model.reserves_rack("NET-01"), "Shared registration reserves one rack")
	check(not session.satellite_data_command("connect", "SAT-01").accepted and not session.satellite_command("tx", "SAT-01", "SAT-02").accepted, "No second session or active role swap")
	check(not session.hf_command("connect").accepted, "Shared reservation blocks HF")
	session.advance(4.0)
	check(data.state == "REGISTERING", "Long-range registration is not instantaneous")
	_check_satellite_snapshot(state)
	session.advance(1.0)
	check(data.state == "LINKED" and data.network_rate() >= 128 and data.network_rate() <= 1024, "Shared two-way registration and bounded long-range capacity")
	var links := model.network_uplinks(state.scenario_seconds())
	check(links.size() == 1 and links[0].id == "SAT-LR" and links[0].linked and links[0].rate == data.network_rate() and links[0].latency == 2, "Verified session exposes one logical routed uplink")
	_seed_network_edges(state.network, state.external_world, ["X01"], state.scenario_seconds())
	_fixture_bridge(state.network, state.network_bindings(), "SAT-LR", ["HEO-001", "LEO-001"], ["X01"])
	check(session.network_command("verify", "LEO-001").accepted, "Live HEO crosslink verification accepted")
	check(session.satellite_data_command("upload", "SAT-01").accepted, "Request shared native upload")
	var total: int = data.readings().total
	var bytes := 0
	for i in range(120):
		if not data.transferring():
			break
		session.advance(1.0)
		var traffic: Dictionary = state.communications_traffic().uplinks
		bytes += int(traffic["SAT-LR"].native_tx)
		if data.readings().transfer == "WAIT ACK":
			_check_satellite_snapshot(state)
		check(traffic["SAT-01"].native_tx == 0 and traffic["SAT-02"].native_tx == 0 and traffic["SAT-LR"].routed_tx == 0 and traffic["SAT-LR"].routed_rx == 0, "Native priority includes final interval; shared traffic counted exactly once")
	check(bytes == total and data.readings().transfer == "ACKNOWLEDGED", "Shared actual upload bytes and acknowledgment")
	var delivered := state.external_world.uploaded_record("HEO-001", "SAT-LR")
	check(delivered.get("payload", PackedByteArray()).size() == total, "Remote receives one shared upload")
	var routed_tx := 0
	var routed_rx := 0
	for step in range(35):
		session.advance(1.0)
		var sample: Dictionary = state.communications_traffic().uplinks["SAT-LR"]
		routed_tx += int(sample.routed_tx)
		routed_rx += int(sample.routed_rx)
		if state.network.readings().nodes["LEO-001"].status == "REACHABLE":
			break
	var route: Dictionary = state.network.readings().nodes["LEO-001"]
	check(route.status == "REACHABLE" and route.path.uplink == "SAT-LR" and route.path.edges == ["X01"] and routed_tx > 0 and routed_rx > 0, "Live station verifies HEO crosslink after native transfer")
	var retained_key := state.activate_network_bridge("SAT-LR", ["HEO-001"], [])
	check(not retained_key.is_empty(), "Retained direct HEO bridge before loss")
	state.external_world.set_receiver("HEO-001", false)
	session.advance(1.0)
	check(data.state == "LOST" and not model.reserves_rack("NET-01") and model.readings(state.scenario_seconds()).units["SAT-02"].measurement.carrier, "Remote receiver failure loses session but not beacon")
	check(state.network.readings().nodes["LEO-001"].status != "REACHABLE" and state.network.readings().pending.is_empty(), "Shared session loss retires routed evidence and interrupts pending traffic")
	check(state.network.configuration.bridge_reading(retained_key).get("activation") == "ACTIVE_INTENT", "Involuntary session loss retains activation")
	check(session.satellite_data_command("disconnect", "SAT-01").accepted and state.network.configuration.bridge_reading(retained_key).get("activation") == "DORMANT", "Explicit stop cancels retained intent during actual lost session")
	state.external_world.set_receiver("HEO-001", true)
	session.advance(2.0)
	check(data.state == "LOST" and not model.reserves_rack("NET-01"), "Deliberate stop prevents automatic registration despite restored receiver")
	check(session.satellite_data_command("connect", "SAT-01").accepted, "Explicit reacquisition")
	session.advance(5.0)
	check(data.state == "LINKED", "Re-established shared connection")
	check(state.set_communications_power("SAT-01", false), "Stop participating TX")
	check(data.state == "LOST" and not data.can_connect() and not model.reserves_rack("NET-01"), "Either dish power loss interrupts shared session immediately")
	check(not session.satellite_command("mode", "SAT-02", "STANDARD").accepted, "Exit still requires HOLD")
	check(session.satellite_command("hold", "SAT-01").accepted and session.satellite_command("mode", "SAT-02", "STANDARD").accepted, "Return to independent mode")
	check(not model.data_session("SAT-01").active() and not model.data_session("SAT-02").active() and data.readings().last_upload.bytes == total, "Ordinary sessions remain idle; shared records retained")
	_check_satellite_snapshot(state)
	session.free()

# Direct router fixture exercises a verified path and in-flight request without
# relying on native acquisition timing. Only membership is changed, not truth.
func _test_orbital_router_revision() -> void:
	var world := preload("res://simulation/communications/external_infrastructure.gd").new(OrbitCatalogue.new(true))
	var known := OrbitCatalogue.new()
	var router := preload("res://simulation/communications/network_router.gd").new(world, known)
	var now := 259200 + 250
	var links: Array[Dictionary] = [_fixture_link("SAT-02", "LEO-010", 32768, 330)]
	router.refresh_local(now, links)
	var bindings := _fixture_bindings(router, links)
	_seed_network_edges(router, world, ["S10W"], now)
	_fixture_bridge(router, bindings, "SAT-02", ["LEO-010", "WX-01"], ["S10W"])
	check(router.request_verify("WX-01"), "Queue production remote verification")
	for offset in range(1, 13):
		router.advance_interval(now + offset, links)
	var verified := router.readings()
	check(verified.nodes["WX-01"].status == "REACHABLE" and not verified.nodes["WX-01"].route_observations.is_empty(), "Production remote path verified before revision")
	check(router.request_status("WX-01"), "Request remote status before withdrawal")
	var subset := known.ids()
	subset.erase("orbital-010")
	var candidate := OrbitCatalogue.new(false, subset)
	router.replace_known_catalogue(candidate, now + 12)
	router.refresh_local(now + 12, [])
	router.reconcile_queued_after_revision()
	var after := router.readings()
	check(after.pending.is_empty() and after.queued_queries.is_empty() and after.nodes["WX-01"].route_observations.is_empty(), "Revision interrupts pending exchange and retires dependent path evidence")
	check(not after.nodes.has("LEO-010") and not after.edges.has("S10W") and world.edge_available("S10W", now + 12), "Known graph withdrawal leaves actual geometry unchanged")
	router.replace_known_catalogue(known, now + 12)
	router.refresh_local(now + 12, links)
	check(router.readings().edges["S10W"].configured and router.readings().nodes["WX-01"].status != "REACHABLE", "Restoration requires fresh activation and verification")
	check(router.readings().nodes["WX-01"].candidate.is_empty(), "Restored directory has no stale candidate")
	_fixture_bridge(router, bindings, "SAT-02", ["LEO-010", "WX-01"], ["S10W"])
	check(not router.readings().nodes["WX-01"].candidate.is_empty(), "Same-second reactivation rebuilds adjacency")

# Actual production crosslink and remote ground geometry at the first WX window.
# Supply an explicitly verified local-link fixture to isolate router timing.
func _test_long_range_router() -> void:
	var world := preload("res://simulation/communications/external_infrastructure.gd").new(OrbitCatalogue.new(true))
	var known := OrbitCatalogue.new()
	var router := preload("res://simulation/communications/network_router.gd").new(world, known)
	var now := 259200 + 727
	var link := _fixture_link("SAT-LR", "HEO-001", 1024, 1000)
	link["latency"] = 2
	var links: Array[Dictionary] = [link]
	router.refresh_local(now, links)
	check(world.edge_available("X01", now) and world.edge_available("S01W", now), "Opening HEO/LEO/WX overlap uses actual production windows")
	var bindings := _fixture_bindings(router, links)
	_seed_network_edges(router, world, ["X01", "S01W"], now)
	var bridge := _fixture_bridge(router, bindings, "SAT-LR", ["HEO-001", "LEO-001", "WX-01"], ["X01", "S01W"])
	var candidate: Dictionary = router.readings().nodes["WX-01"].candidate
	check(candidate.get("uplink", "") == "SAT-LR" and candidate.get("nodes", []) == ["HEO-001", "LEO-001", "WX-01"] and candidate.get("edges", []) == ["X01", "S01W"], "HEO bridge uses exact configured path")
	check(candidate.get("rate", 0) == 512 and candidate.get("latency", 0) == 4, "Crosslink bottleneck and additive hop delay")
	check(router.request_verify("WX-01"), "Queue HEO bridge verification")
	for step in range(12):
		now += 1
		router.advance_interval(now, links)
	var verified: Dictionary = router.readings().nodes["WX-01"]
	check(verified.status == "REACHABLE", "Real crosslink and ground hop verified")
	link.busy = true
	router.refresh_local(now, links)
	check(router.request_status("WX-01"), "Verified query can wait for native exchange")
	for step in range(3):
		now += 1
		router.advance_interval(now, links)
		check(router.interval_bytes().is_empty(), "Native busy state inhibits routed bytes")
	link.busy = false
	var tx := 0
	var rx := 0
	for step in range(35):
		now += 1
		router.advance_interval(now, links)
		var sample: Dictionary = router.interval_bytes().get("SAT-LR", {})
		tx += int(sample.get("tx", 0))
		rx += int(sample.get("rx", 0))
		check(int(router.readings().edge_bytes_last_interval.get("X01", 0)) <= 512, "Crosslink capacity bounded")
		if not router.readings().nodes["WX-01"].report.is_empty():
			break
	var received: Dictionary = router.readings().nodes["WX-01"]
	check(received.report.get("source", "") == "WX-01" and tx > 0 and rx > 0, "Actual remote report and directional SAT-LR bytes")
	check(router.change_local_bridge(bridge, false), "Disable shared bridge")
	check(world.configured_edge_state("X01") == "ENABLED", "Local bridge disable does not mutate remote edge")
	check(router.readings().nodes["WX-01"].status != "REACHABLE" and router.readings().nodes["WX-01"].candidate.is_empty(), "Bridge disable invalidates route but retains report")
	check(not router.readings().nodes["WX-01"].report.is_empty(), "Received evidence persists independently")
	_fixture_bridge(router, bindings, "SAT-LR", ["HEO-001", "LEO-001", "WX-01"], ["X01", "S01W"])
	world.set_edge_enabled("X01", false)
	check(router.readings().edges["X01"].predicted and not world.edge_available("X01", now), "Hidden crosslink failure is not exposed as forecast")
	check(router.request_verify("WX-01"), "Fresh verification required after reactivation")
	for step in range(45):
		now += 1
		router.advance_interval(now, links)
		if router.readings().nodes["WX-01"].status == "NO REPLY":
			break
	check(router.readings().nodes["WX-01"].status == "NO REPLY", "Actual failure discovered only by exchange")
	world.set_edge_enabled("X01", true)
	router.refresh_local(now, [])
	check(router.readings().pending.is_empty() and router.readings().nodes["WX-01"].candidate.is_empty(), "Local uplink withdrawal interrupts transactions")

func _test_long_range_rack_inheritance() -> void:
	var session := Session.new()
	var state := session.state
	var model := state.satellites
	check(session.satellite_data_command("rack", "SAT-01", "NET-01").accepted and session.satellite_data_command("rack", "SAT-02", "NET-01").accepted, "Both ordinary dishes configured on the same processor")
	var now := state.scenario_seconds()
	var traffic := state.communications_traffic()
	check(session.satellite_command("mode", "SAT-02", "LONG RANGE").accepted and model.long_range_session().rack == "NET-01", "Mode entry inherits common processor")
	check(not model.reserves_rack("NET-01") and not model.long_range_session().active(), "Inheritance does not connect or reserve")
	session.satellite_data_command("rack", "SAT-01", "NET-02")
	session.satellite_command("mode", "SAT-01", "STANDARD")
	check(model.data_session("SAT-01").rack == "NET-01" and model.data_session("SAT-02").rack == "NET-01", "Ordinary assignments preserved")
	session.satellite_command("mode", "SAT-01", "LONG RANGE")
	check(model.long_range_session().rack == "NET-01", "Matching ordinary racks override remembered shared rack on entry")
	session.satellite_command("mode", "SAT-01", "STANDARD")
	session.satellite_data_command("rack", "SAT-02", "NET-02")
	session.satellite_command("mode", "SAT-02", "LONG RANGE")
	check(model.long_range_session().rack == "NET-01", "Different ordinary assignments retain previous shared configuration")
	check(state.scenario_seconds() == now and state.communications_traffic() == traffic, "Rack inheritance does not advance time or traffic")
	session.free()

func _test_comms_owner_persistence() -> void:
	var electronics := Communications.new()
	var supply := {}
	for request in electronics.requests():
		supply[request.id] = request.requested_kw
	electronics.refresh_supply(supply)
	check(electronics.set_component_health("HF-01", "receiver", false), "Persistence fixture latent HF fault")
	check(electronics.request_post("HF-01"), "Persistence fixture HF POST")
	for i in range(7):
		electronics.advance_interval(supply)
	check(electronics.equipment_reading("HF-01").operation_state == "INITIALIZING", "Save midway through POST")
	var restored := Communications.new()
	var snapshot: Dictionary = bytes_to_var(var_to_bytes(electronics.export_state()))
	check(restored.restore_state(snapshot, 7) and restored.readings() == electronics.readings() and restored.alert_conditions() == electronics.alert_conditions(), "Restore latent health and partial POST")
	var invalid := snapshot.duplicate(true)
	invalid.units["HF-01"].test_index = 99
	check(not restored.restore_state(invalid, 7) and restored.export_state() == snapshot, "Reject invalid POST position atomically")
	for i in range(2):
		electronics.advance_interval(supply)
		restored.advance_interval(supply)
	check(restored.export_state() == electronics.export_state() and restored.equipment_reading("HF-01").operation_state == "FAULT", "Resumed POST detects latent fault at same interval")
	check(not restored.alert_conditions().is_empty(), "Retained POST evidence")
	supply["HF-01"] = 0.0
	electronics.refresh_supply(supply)
	restored.refresh_supply(supply)
	snapshot = bytes_to_var(var_to_bytes(electronics.export_state()))
	check(restored.restore_state(snapshot, 9) and restored.alert_conditions() == electronics.alert_conditions(), "Restore stale POST evidence after loss of power")
	check(restored.alert_conditions()[0].observation == Alerts.Observation.STALE, "Restoration does not invent a fresh observation")
	supply["HF-01"] = 0.12
	electronics.refresh_supply(supply)
	restored.refresh_supply(supply)
	snapshot = bytes_to_var(var_to_bytes(electronics.export_state()))
	check(restored.restore_state(snapshot, 9) and restored.export_state() == electronics.export_state(), "Restore restarted POST with retained failure")
	electronics.advance_interval(supply)
	restored.advance_interval(supply)
	supply["HF-01"] = 0.0
	electronics.refresh_supply(supply)
	restored.refresh_supply(supply)
	snapshot = bytes_to_var(var_to_bytes(electronics.export_state()))
	check(restored.restore_state(snapshot, 10) and restored.export_state() == electronics.export_state(), "Restore interrupted partial check and stale prior failure")
	invalid = snapshot.duplicate(true)
	invalid.units["HF-01"].results.controller = "NOT RUN"
	check(not restored.restore_state(invalid, 10) and restored.export_state() == snapshot, "Reject missing interrupted check")
	var world := Infrastructure.new(null, TimingFixture.new())
	var world_copy := Infrastructure.new(null, TimingFixture.new())
	var hf := HFLink.new(world)
	var hf_copy := HFLink.new(world_copy)
	world.set_relay_condition(true, true, true)
	check(hf.readings().channel == "A" and hf.configure_rack("NET-01"), "HF persistence fixture configuration")
	hf.refresh_local(true, true)
	check(hf.request_connect(), "HF persistence fixture connects")
	for i in range(3):
		world.advance_interval()
		hf.advance_interval(i + 1)
	check(hf.is_linked() and hf.request_status(), "HF persistence fixture requests report")
	world.advance_interval()
	hf.advance_interval(4)
	world.advance_interval()
	hf.advance_interval(5)
	check(hf.readings().transfer == "WAIT REPLY", "Save with pending remote HF reply")
	world.accept_upload("ORB-01", "SAT-01", 2, PackedByteArray([0, 128, 255]), 5)
	var remote: Dictionary = bytes_to_var(var_to_bytes(world.export_state()))
	check(world_copy.restore_state(remote, 5, 5) and world_copy.export_state() == remote, "Remote conditions, uptime and accepted payload restored")
	check(world_copy.uploaded_record("ORB-01", "SAT-01").get("payload") == PackedByteArray([0, 128, 255]), "Remote received binary payload retained independently of local session")
	var bad_world := remote.duplicate(true)
	bad_world.nodes["RLY-01"].dishes = 99
	check(not world_copy.restore_state(bad_world, 5, 5) and world_copy.export_state() == remote, "Invalid remote equipment rejected atomically")
	var link: Dictionary = bytes_to_var(var_to_bytes(hf.export_state()))
	check(hf_copy.restore_state(link, 5) and hf_copy.export_state() == link, "HF pending response and counters restored exactly")
	var bad_link := link.duplicate(true)
	bad_link["_wait_seconds"] = 99
	check(not hf_copy.restore_state(bad_link, 5) and hf_copy.export_state() == link, "Invalid HF exchange phase rejected atomically")
	for now in range(6, 15):
		world.advance_interval()
		world_copy.advance_interval()
		hf.advance_interval(now)
		hf_copy.advance_interval(now)
		check(hf_copy.export_state() == hf.export_state(), "Resumed HF report progression at %d" % now)
		check(world_copy.export_state() == world.export_state(), "Restored relay progression at %d" % now)
		if hf.readings().transfer == "RX RESPONSE":
			check(hf_copy.restore_state(bytes_to_var(var_to_bytes(hf.export_state())), now), "Restore HF during receive")
	check(hf_copy.readings().transfer == "ACKNOWLEDGED" and hf_copy.readings().last_report == hf.readings().last_report, "HF acknowledgment preserved")

# Copy the actual world before restoring its local antenna/session owners.
# Exercise both the complete station and the satellite owner using real
# production and deterministic timing fixtures without advancing the live model.
func _check_satellite_snapshot(state: State, fixture: RefCounted = null) -> void:
	var complete: Dictionary = bytes_to_var(var_to_bytes(state.export_state()))
	var station_copy := State.new(fixture)
	var problem := station_copy.restore_candidate(complete)
	check(problem.is_empty(), "Full satellite-operation station restore: " + problem)
	check(station_copy.export_state() == complete, "Whole station satellite-operation round trip")
	var now := state.scenario_seconds()
	var world := Infrastructure.new(state.actual_orbits, fixture)
	check(world.restore_state(bytes_to_var(var_to_bytes(state.external_world.export_state())), now, state.elapsed_seconds()), "Restore remote world for satellite snapshot")
	var restored := Satellites.new(world, state.known_orbits, fixture)
	var snapshot: Dictionary = bytes_to_var(var_to_bytes(state.satellites.export_state()))
	check(restored.restore_state(snapshot, now), "Restore coherent antenna and native session snapshot")
	check(restored.export_state() == snapshot and restored.readings(now) == state.satellites.readings(now), "Satellite state and observations round trip exactly")
	var before := restored.export_state()
	var invalid := snapshot.duplicate(true)
	invalid.units["SAT-01"].ice = 2.0
	check(not restored.restore_state(invalid, now) and restored.export_state() == before, "Reject invalid mechanical state atomically")
	invalid = snapshot.duplicate(true)
	invalid.long_range_session["_bytes"] = invalid.long_range_session["_total"] + 1
	check(not restored.restore_state(invalid, now) and restored.export_state() == before, "Reject invalid shared transfer offset atomically")
	if snapshot.long_range_session["_transfer"] == "WAIT ACK" and snapshot.long_range_session["_direction"] == "UPLOAD":
		var original_remote := world.export_state()
		var without_receipt := original_remote.duplicate(true)
		without_receipt.uploads.erase(snapshot.long_range_target + "/SAT-LR")
		check(world.restore_state(without_receipt, now, state.elapsed_seconds()), "Fixture removes remote receipt")
		check(not restored.restore_state(snapshot, now) and restored.export_state() == before, "Reject WAIT ACK without remote delivery")
		check(world.restore_state(original_remote, now, state.elapsed_seconds()), "Restore remote receipt")

func _test_native_transfer_persistence() -> void:
	for shared in [false, true]:
		var known := OrbitCatalogue.new()
		var world := Infrastructure.new(OrbitCatalogue.new(true))
		var world_copy := Infrastructure.new(OrbitCatalogue.new(true))
		var contacts := SatelliteContacts.new(world, known)
		var contacts_copy := SatelliteContacts.new(world_copy, known)
		var target := "HEO-001" if shared else "LEO-017"
		var endpoint := "SAT-LR" if shared else "SAT-01"
		var original := DataSession.new(shared)
		var restored := DataSession.new(shared)
		var required := DataSession.LONG_REGISTER_SECONDS if shared else DataSession.REGISTER_SECONDS
		var quality := DataSession.LONG_MIN_SNR if shared else DataSession.MIN_SNR
		check(original.configure_rack("NET-01"), "Native persistence fixture configures rack")
		original.refresh_local(target, true, true, true, true)
		check(original.connect_session(), "Native persistence fixture begins registration")
		var now := 100
		for i in range(required):
			now += 1
			original.advance_observed_interval(now, endpoint, {"visible": true}, contacts, true, quality, quality)
		check(original.state == "LINKED", "Native fixture verified")
		var payload := PackedByteArray()
		payload.resize(300 if shared else 20000)
		payload.fill(71)
		payload[0] = 128
		payload[-1] = 255
		check(original.request_upload(payload, now), "Native upload starts")
		now += 1
		original.advance_observed_interval(now, endpoint, {"visible": true}, contacts, true, quality, quality)
		check(original.readings().bytes > 0 and original.readings().bytes < payload.size(), "Native snapshot is mid-transfer")
		check(world_copy.restore_state(bytes_to_var(var_to_bytes(world.export_state())), now, now), "Native fixture world restore")
		var snapshot: Dictionary = bytes_to_var(var_to_bytes(original.export_state()))
		check(restored.restore_state(snapshot, now) and restored.export_state() == snapshot, "Native partial transfer round trip")
		var wrong_mode := DataSession.new(not shared)
		check(not wrong_mode.restore_state(snapshot, now), "Reject a native session snapshot of the other mode")
		var saw_delivery := false
		var received_at := -1
		for i in range(8):
			now += 1
			original.advance_observed_interval(now, endpoint, {"visible": true}, contacts, true, quality, quality)
			restored.advance_observed_interval(now, endpoint, {"visible": true}, contacts_copy, true, quality, quality)
			check(restored.export_state() == original.export_state() and world_copy.export_state() == world.export_state(), "Native transfer continuation matches original")
			if original.readings().transfer == "WAIT ACK" and not saw_delivery:
				saw_delivery = true
				var received := world.uploaded_record(target, endpoint)
				received_at = received.get("received_at", -1)
				check(received.get("payload") == payload and original.readings().last_upload.is_empty(), "Remote receipt precedes local acknowledgment")
				check(world_copy.restore_state(bytes_to_var(var_to_bytes(world.export_state())), now, now), "Restore remote receipt before ACK")
				check(restored.restore_state(bytes_to_var(var_to_bytes(original.export_state())), now), "Restore session awaiting ACK")
		check(saw_delivery and received_at >= 0 and restored.readings().transfer == "ACKNOWLEDGED", "Both native modes continue through acknowledgment")
		check(world_copy.uploaded_record(target, endpoint).get("received_at") == received_at, "Restore never redelivers accepted upload")
		check(restored.readings().last_upload.bytes == payload.size(), "Acknowledgment preserves actual payload length")

func _test_router_persistence() -> void:
	var world := Infrastructure.new(null, TimingFixture.new())
	var world_copy := Infrastructure.new(null, TimingFixture.new())
	var router := NetworkRouter.new(world, null, TimingFixture.new())
	var restored := NetworkRouter.new(world_copy, null, TimingFixture.new())
	var links: Array[Dictionary] = [_fixture_link("HF-01", "RLY-01", 16)]
	var now := 259200
	world.set_edge_enabled("T01", true)
	world_copy.set_edge_enabled("T01", true)
	router.refresh_local(now, links)
	var bindings := _fixture_bindings(router, links)
	_seed_network_edges(router, world, ["T01"], now)
	_seed_network_edges(restored, world_copy, ["T01"], now)
	router.refresh_local(now, links)
	check(router.request_verify("RLY-02"), "Persistence fixture queues verification")
	now += 1
	router.advance_interval(now, links)
	var phases := {}
	for i in range(25):
		var snapshot: Dictionary = bytes_to_var(var_to_bytes(router.export_state()))
		check(restored.restore_state(snapshot, now, links, bindings), "Router owner round trip at %d" % now)
		check(restored.export_state() == snapshot and restored.readings() == router.readings(), "Router restores observation and scheduler state")
		for transaction in snapshot["_pending"].values():
			phases[transaction.phase] = true
		var invalid := snapshot.duplicate(true)
		if not invalid["_events"].is_empty():
			invalid["_events"][0].time = now + 1
			check(not restored.restore_state(invalid, now, links, bindings) and restored.export_state() == snapshot, "Reject future journal event atomically")
			invalid = snapshot.duplicate(true)
		invalid["_rotation"] = 99
		check(not restored.restore_state(invalid, now, links, bindings) and restored.export_state() == snapshot, "Reject invalid rotation atomically")
		if not snapshot["_pending"].is_empty():
			invalid = snapshot.duplicate(true)
			var key: String = invalid["_pending"].keys()[0]
			invalid["_pending"][key].bytes = invalid["_pending"][key].total + 1
			check(not restored.restore_state(invalid, now, links, bindings) and restored.export_state() == snapshot, "Reject invalid transaction offset atomically")
			var tr: Dictionary = snapshot["_pending"][key]
			invalid = snapshot.duplicate(true)
			var corrupt: Dictionary = invalid["_pending"][key]
			match tr.phase:
				"TX":
					corrupt.bytes = 0
					corrupt.request_lost = true
				"TRANSIT":
					# A reply cannot be lost before outbound delivery.
					corrupt.transit_ticks = 0
					corrupt.turn_tick = -1
					corrupt.reply_lost = true
					corrupt.report = {}
				"WAIT REPLY":
					corrupt.reply_wait_ticks = 1
					corrupt.request_lost = false
					corrupt.reply_lost = false
				"RX":
					corrupt.bytes = 0
			check(not restored.restore_state(invalid, now, links, bindings) and restored.export_state() == snapshot, "Reject impossible routed phase progress atomically")
		now += 1
		router.advance_interval(now, links)
		restored.advance_interval(now, links)
		check(restored.export_state() == router.export_state(), "Router continuation preserves ordered scheduling")
		if router.readings().nodes["RLY-02"].can_query:
			check(router.request_status("RLY-02") == restored.request_status("RLY-02"), "Same queued status acceptance")
	check(phases.has("TX") and phases.has("TRANSIT") and phases.has("WAIT REPLY") and phases.has("RX"), "Exercise all pending phases")
	# Hide a remote fault during an active request; continue after a saved
	# timeout counter without producing an early failure or new report.
	world.set_edge_enabled("T01", false)
	world_copy.set_edge_enabled("T01", false)
	var saw_wait := false
	var failed_at := -1
	var retry_at := -1
	var saw_retry := false
	for i in range(90):
		now += 1
		router.advance_interval(now, links)
		restored.advance_interval(now, links)
		check(restored.export_state() == router.export_state(), "Hidden remote failure continuation")
		var snapshot: Dictionary = bytes_to_var(var_to_bytes(router.export_state()))
		for transaction in snapshot["_pending"].values():
			if transaction.target == "RLY-02" and transaction.reply_wait_ticks > 0:
				saw_wait = true
		for evidence in snapshot["_records"]["RLY-02"].evidence.values():
			if evidence.outcome == "NO REPLY" and failed_at < 0:
				failed_at = evidence.outcome_at
				retry_at = evidence.retry_at
			if failed_at >= 0 and evidence.attempt_at > failed_at:
				check(evidence.attempt_at >= retry_at, "Retry cannot occur before cooldown")
				saw_retry = true
		check(restored.restore_state(snapshot, now, links, bindings), "Restore route failure and retry evidence")
		if saw_wait and failed_at >= 0 and saw_retry:
			break
	check(saw_wait and failed_at >= 0 and saw_retry, "Fixture reaches partial timeout, NO REPLY and subsequent retry")
	# Exercise journal retention independently of transport scheduling.
	for i in range(NetworkRouter.EVENT_LIMIT + 10):
		router._event("VERIFY", "VERIFY", "QUEUED", "", "RLY-01")
	var bounded: Array = router.readings().events
	check(bounded.size() == NetworkRouter.EVENT_LIMIT and bounded[-1].id - bounded[0].id == NetworkRouter.EVENT_LIMIT - 1, "Bounded monotonic operator journal")
	var retained := router.export_state()
	check(restored.restore_state(retained, now, links, bindings) and restored.export_state() == retained, "Retained journal restores exactly")
	var invalid_journal := retained.duplicate(true)
	invalid_journal["_events"][-1].id += 1
	check(not restored.restore_state(invalid_journal, now, links, bindings) and restored.export_state() == retained, "Reject nonmonotonic event identity atomically")
	invalid_journal = retained.duplicate(true)
	invalid_journal["_events"][-1].target = "UNREVEALED-NODE"
	check(not restored.restore_state(invalid_journal, now, links, bindings) and restored.export_state() == retained, "Reject event for an unknown node")
	bounded[-1].outcome = "CORRUPTED DISPLAY COPY"
	check(router.export_state() == retained, "Presentation receives a detached event journal")

func _test_catalogue_persistence() -> void:
	var original := State.new()
	var ids := original.known_orbits.ids()
	ids.erase("orbital-010")
	check(original.revise_known_orbits(ids), "Persistence fixture withdraws known orbit")
	var candidate := State.new()
	var saved := original.export_catalogue_state()
	check(candidate.restore_catalogue_state(saved) and candidate.export_catalogue_state() == saved, "Restore known membership and revision independently of actual catalogue")
	check(candidate.actual_orbits.ids() == original.actual_orbits.ids() and not candidate.satellites.contacts.targets().has("LEO-010"), "Actual catalogue remains intact while known target withdrawn")
	var bad := saved.duplicate(true)
	bad.actual_ids.clear()
	var pristine := State.new()
	var baseline := pristine.export_catalogue_state()
	check(not pristine.restore_catalogue_state(bad) and pristine.export_catalogue_state() == baseline, "Reject incompatible actual catalogue")

func _test_withdrawn_router_report_persistence() -> void:
	var world := Infrastructure.new(OrbitCatalogue.new(true))
	var known := OrbitCatalogue.new()
	var router := NetworkRouter.new(world, known)
	var links: Array[Dictionary] = [_fixture_link("SAT-02", "LEO-010", 32768, 330)]
	var now := 259450
	router.refresh_local(now, links)
	var bindings := _fixture_bindings(router, links)
	_fixture_bridge(router, bindings, "SAT-02", ["LEO-010"], [])
	check(router.request_verify("LEO-010"), "Verify direct known satellite")
	for i in range(8):
		now += 1
		router.advance_interval(now, links)
	check(router.request_status("LEO-010"), "Query known satellite report")
	for i in range(8):
		now += 1
		router.advance_interval(now, links)
	var received: Dictionary = router.readings().nodes["LEO-010"].report
	check(not received.is_empty(), "Receive report before catalogue withdrawal")
	var subset := known.ids()
	subset.erase("orbital-010")
	var revised := OrbitCatalogue.new(false, subset)
	router.replace_known_catalogue(revised, now)
	var no_links: Array[Dictionary] = []
	router.refresh_local(now, no_links)
	router.reconcile_queued_after_revision()
	var snapshot: Dictionary = bytes_to_var(var_to_bytes(router.export_state()))
	var restored := NetworkRouter.new(world, revised)
	check(restored.restore_state(snapshot, now, no_links) and restored.export_state() == snapshot, "Restore historical record of withdrawn known satellite")
	check(not restored.readings().nodes.has("LEO-010"), "Historical report does not disclose withdrawn node")
	restored.replace_known_catalogue(known, now)
	restored.refresh_local(now, links)
	var node: Dictionary = restored.readings().nodes["LEO-010"]
	check(node.report == received and node.route_observations.is_empty() and node.status != "REACHABLE", "Reintroduced node retains report but requires fresh verification")

func _test_station_persistence() -> void:
	var directory := "user://station_save_test_%d" % OS.get_process_id()
	var store := SaveStore.new(directory)
	for slot in [1, 2, 3]:
		if FileAccess.file_exists(store.slot_path(slot)):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(store.slot_path(slot)))
	var live := Session.new()
	var baseline := live.state.export_state()
	check(not live.save_game(1, false, store).ok and not live.load_game(1, store).ok, "Save/load require CONFIG pause")
	live.set_config_paused(true)
	check(live.save_game(1, false, store).ok, "Save complete initial station")
	var old_state := live.state
	check(live.load_game(1, store).ok and live.state != old_state and live.state.export_state() == baseline, "Initial station file swaps complete state")
	live.set_config_paused(false)
	check(live.state.hf_link.readings().channel == "A" and live.hf_command("rack", "NET-01").accepted and live.hf_command("connect").accepted, "Station save fixture HF connection")
	live.advance(3.0)
	check(live.hf_command("query").accepted, "Station save fixture native query")
	live.advance(2.375)
	check(live.state.hf_link.readings().transfer == "WAIT REPLY", "Save with pending reply and fractional clock")
	check(live.state.communications.set_component_health("SAT-01", "drive", false), "Latent fault remains undetected")
	check(live.communications_command("post", "SAT-02").accepted, "Save during another equipment POST")
	var ids := live.state.known_orbits.ids()
	ids.erase("orbital-010")
	check(live.state.revise_known_orbits(ids), "Save after known catalogue withdrawal")
	live.set_config_paused(true)
	check(live.set_time_rate(5), "Select 5x before loading")
	var snapshot := live.state.export_state()
	check(live.save_game(2, false, store).ok, "Save complete active station")
	check(not live.save_game(2, false, store).ok, "Station save requires explicit overwrite")
	var signals_seen: Array[int] = []
	live.readings_changed.connect(func() -> void: signals_seen.append(live.state.elapsed_seconds()))
	var original := live.state
	var invalid := snapshot.duplicate(true)
	invalid.communications.units["HF-01"].delivered_kw = 0.0
	check(store.write_slot(3, SaveStore.envelope(State.SAVE_SCENARIO_ID, live.state.elapsed_seconds(), invalid)).ok, "Structurally valid incompatible file fixture")
	check(not live.load_game(3, store).ok and live.state == original and live.state.export_state() == snapshot and signals_seen.is_empty(), "Invalid owner load leaves live station and notifications intact")
	invalid = snapshot.duplicate(true)
	invalid.electrical.consumers["HTG-01"].requested_kw = 0.0
	check(store.write_slot(3, SaveStore.envelope(State.SAVE_SCENARIO_ID, live.state.elapsed_seconds(), invalid), true).ok, "Inconsistent demand file fixture")
	check(not live.load_game(3, store).ok and live.state == original and signals_seen.is_empty(), "Cross-owner mismatch cannot replace live station")
	check(store.write_slot(3, SaveStore.envelope(State.SAVE_SCENARIO_ID, live.state.elapsed_seconds() + 1, snapshot), true).ok, "Wrong metadata fixture")
	check(not live.load_game(3, store).ok and live.state == original and signals_seen.is_empty(), "Mismatched metadata cannot replace live station")
	check(store.write_slot(3, SaveStore.envelope("wrong-scenario", live.state.elapsed_seconds(), snapshot), true).ok, "Incompatible scenario file fixture")
	check(not live.load_game(3, store).ok and live.state == original and signals_seen.is_empty(), "Wrong scenario cannot replace live station")
	invalid = snapshot.duplicate(true)
	invalid.traffic.interval_end -= 1
	check(store.write_slot(3, SaveStore.envelope(State.SAVE_SCENARIO_ID, live.state.elapsed_seconds(), invalid), true).ok, "Invalid last traffic sample fixture")
	check(not live.load_game(3, store).ok and live.state == original and signals_seen.is_empty(), "Invalid historical traffic cannot replace live station")
	check(live.load_game(2, store).ok, "Complete active station restoration")
	check(live.state != original and live.state.export_state() == snapshot and signals_seen == [5], "One coherent publication after successful load")
	check(live.is_config_paused() and live.time_rate() == 5, "Load preserves CONFIG pause and selected speed")
	live.advance_realtime(1.0)
	check(live.state.export_state() == snapshot, "Paused load cannot advance time")
	live.set_config_paused(false)
	# Compare fraction crossing, pending reply, POST and router evolution.
	for delta in [0.5, 0.125, 1.0, 3.0, 9.0, 15.0]:
		original.advance(delta)
		live.advance(delta)
		check(live.state.export_state() == original.export_state(), "Complete restored continuation matches at +%s" % str(delta))
	check(live.state.hf_link.readings().transfer == "ACKNOWLEDGED", "Restored pending HF exchange completes")
	check(live.state.communications.equipment_reading("SAT-02").operation_state == "READY", "Restored POST completes")
	live.set_config_paused(true)
	var replacement := live.state.export_state()
	check(live.save_game(2, true, store).ok, "Overwrite complete session file")
	check(live.load_game(2, store).ok and live.state.export_state() == replacement, "Overwritten session restores latest state")
	live.free()
	for slot in [1, 2, 3]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(store.slot_path(slot)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(directory))

func _test_save_recovery() -> void:
	var directory := "user://save_recovery_test_%d" % OS.get_process_id()
	var store := FailingSaveStore.new(directory)
	var path := store.slot_path(1)
	var backup := path + ".bak"
	for file_path in [path, backup]:
		if FileAccess.file_exists(file_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(file_path))
	var original := SaveStore.envelope("recovery-test", 1, {"value": 1})
	var replacement := SaveStore.envelope("recovery-test", 2, {"value": 2})
	check(store.write_slot(1, original).ok, "Recovery fixture writes initial slot")
	var identity: Dictionary = store.slot_register("recovery-test")[0].identity
	store.fail_preserve = true
	check(not store.write_slot(1, replacement, true, identity).ok, "Inject failure preserving old file")
	check(store.read_slot(1).get("data", {}) == original and FileAccess.file_exists(path), "Preservation failure leaves primary intact")
	store.fail_preserve = false
	store.fail_install = true
	check(not store.write_slot(1, replacement, true, identity).ok, "Inject failure installing replacement after preservation")
	check(not FileAccess.file_exists(path) and FileAccess.file_exists(backup), "Previous file survives failed installation")
	var reopened := SaveStore.new(directory)
	var info: Dictionary = reopened.slot_register("recovery-test")[0]
	check(info.status == "AVAILABLE" and info.get("recovered", false), "Fresh store explicitly offers recovery copy")
	var recovered := reopened.read_slot(1, info.identity)
	check(recovered.ok and recovered.get("data", {}) == original and recovered.get("recovered", false), "Recover exact previous file after restart")
	check(not reopened.write_slot(1, replacement).ok, "Recovery-only slot still requires overwrite consent")
	check(not reopened.write_slot(1, replacement, true, identity).ok, "Old confirmation invalid after file moved to backup")
	# Simulate a damaged primary left alongside a valid recovery copy.
	var damaged := FileAccess.open(path, FileAccess.WRITE)
	if damaged != null:
		damaged.store_32(0)
		damaged.close()
	else:
		check(false, "Create damaged primary fixture")
	info = reopened.slot_register("recovery-test")[0]
	check(info.get("recovered", false), "Damaged primary does not conceal recovery")
	check(not store.write_slot(1, replacement, true, info.identity).ok and reopened.read_slot(1).get("data", {}) == original, "Second failed replacement keeps valid backup")
	info = reopened.slot_register("recovery-test")[0]
	store.fail_install = false
	check(store.write_slot(1, replacement, true, info.identity).ok, "Retry succeeds using recovered slot")
	check(reopened.read_slot(1).get("data", {}) == replacement and not FileAccess.file_exists(backup), "Verified replacement clears recovery backup")
	# Simulate interruption after installing a good primary but before
	# removing the previous file. The primary is authoritative in this case.
	check(reopened.write_slot(2, original).ok, "Leftover backup fixture")
	check(DirAccess.rename_absolute(ProjectSettings.globalize_path(reopened.slot_path(2)), ProjectSettings.globalize_path(backup)) == OK, "Simulate retained backup")
	check(reopened.read_slot(1).get("data", {}) == replacement and not reopened.read_slot(1).get("recovered", true), "Verified primary takes precedence over leftover backup")
	check(reopened.write_slot(1, replacement, true).ok and not FileAccess.file_exists(backup), "Next successful overwrite cleans up leftover backup")
	# Both valid and invalid files participate in content identity checks.
	identity = reopened.slot_register("recovery-test")[0].identity
	check(reopened.write_slot(1, original, true).ok, "External valid slot change")
	check(not reopened.read_slot(1, identity).ok and not reopened.write_slot(1, replacement, true, identity).ok, "Read and write reject stale identity at file boundary")
	damaged = FileAccess.open(path, FileAccess.WRITE)
	if damaged != null:
		damaged.store_32(0)
		damaged.close()
	identity = reopened.slot_register("recovery-test")[0].identity
	damaged = FileAccess.open(path, FileAccess.WRITE)
	if damaged != null:
		damaged.store_32(1)
		damaged.close()
	check(reopened.slot_register("recovery-test")[0].identity != identity, "Same-size corrupt file change has distinct identity")
	check(not reopened.write_slot(1, replacement, true, identity).ok, "Changed corrupt file cannot be overwritten by stale confirmation")
	for file_path in [path, backup]:
		if FileAccess.file_exists(file_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(file_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(directory))

# Identical initial production workloads; only the internal path validation
# implementation differs. Compare authoritative state and visible projections
# after successive intervals, including naturally changing contact windows.
# The full NETWORK register is the oracle for every field consumed by the
# shared map. Exercise the narrow read first, including its cold path cache.
func _check_network_map_projection(state: State, label: String) -> void:
	var before := state.export_state()
	var map := state.network.map_readings()
	var full := state.network.readings()
	check(map.size() == 8 and not map.has("events") and not map.has("pending"), "Drawing projection excludes registers " + label)
	check(map.nodes.keys() == full.nodes.keys() and map.edges.keys() == full.edges.keys(), "Map preserves directory identity and order " + label)
	for id in full.nodes:
		var row: Dictionary = full.nodes[id]
		check(map.nodes.get(id, {}) == {"definition": row.definition, "status": row.status, "path": row.path}, "Map node parity " + label + "/" + id)
	for id in full.edges:
		var row: Dictionary = full.edges[id]
		var expected := {}
		for key in ["a", "b", "configured", "connection", "predicted", "orbital_id", "crosslink"]:
			if row.has(key):
				expected[key] = row[key]
		check(map.edges.get(id, {}) == expected, "Map edge parity " + label + "/" + id)
	for key in ["uplinks", "control_pending", "chains", "bindings", "bridges", "now"]:
		check(map[key] == full[key], "Map shared field parity " + label + "/" + key)
	# Editing any returned snapshot must not modify the model or later reads.
	if map.nodes.has("WX-01"):
		map.nodes["WX-01"].definition["kind"] = "ALTERED"
		map.nodes["WX-01"].path.clear()
	if not map.edges.is_empty():
		var edge: Dictionary = map.edges.values()[0]
		edge.connection.clear()
	map.uplinks.clear()
	check(state.network.readings() == full and state.export_state() == before, "Map projection is detached and nonmutating " + label)

func _test_network_path_structure_reuse() -> void:
	for case_id in ["active", "remote", "network"]:
		var fixture := ProfileWorkloads.baseline(case_id)
		check(fixture.ok, "Path structure comparison fixture " + case_id)
		if not fixture.ok:
			continue
		var optimized := State.new()
		var reference := State.new()
		var optimized_problem := optimized.restore_candidate(fixture.snapshot)
		var reference_problem := reference.restore_candidate(fixture.snapshot)
		check(optimized_problem.is_empty() and reference_problem.is_empty(), "Path structure comparison restore " + case_id)
		if not optimized_problem.is_empty() or not reference_problem.is_empty():
			continue
		reference.network.force_full_path_validation_for_test = true
		var count := 240 if case_id == "network" else 90
		var populated := false
		for step in range(count):
			optimized.advance(1.0)
			reference.advance(1.0)
			populated = populated or not optimized.network._path_structure_cache.is_empty()
			if optimized.export_state() != reference.export_state():
				check(false, "Path validation full-state divergence " + case_id + "/" + str(step))
				break
			if step % 30 == 0 or step == count - 1:
				_check_network_map_projection(optimized, case_id + "/" + str(step))
				check(optimized.network.readings() == reference.network.readings(), "Path validation reading parity " + case_id + "/" + str(step))
				check(optimized.network.remote_node_reading("WX-01") == reference.network.remote_node_reading("WX-01"), "Path validation terminal parity " + case_id + "/" + str(step))
		check(populated and optimized.network._path_structure_cache.size() <= NetworkRouter.PATH_STRUCTURE_LIMIT, "Bounded structural proof cache exercised " + case_id)
		check(reference.network._path_structure_cache.is_empty(), "Original validation reference does not populate proof cache")
		var saved := optimized.export_state()
		var restored := State.new()
		check(restored.restore_candidate(saved).is_empty() and restored.export_state() == saved and restored.network._path_structure_cache.is_empty(), "Structural proof cache excluded from persistence " + case_id)

func _test_simulation_profiler() -> void:
	_test_network_path_structure_reuse()
	_check_network_map_projection(State.new(), "nominal")
	var profiled := State.new(TimingFixture.new())
	var reference := State.new(TimingFixture.new())
	reference.electrical.force_full_solve_for_test = true
	var capture := Profiler.new()
	profiled.set_profiler(capture)
	profiled.advance(0.375)
	reference.advance(0.375)
	for i in range(4):
		profiled.advance(1.0)
		reference.advance(1.0)
	var snapshot := profiled.export_state()
	check(profiled.network.readings() == reference.network.readings() and profiled.network.remote_node_reading("WX-01") == reference.network.remote_node_reading("WX-01"), "Timing attachment preserves detached network projections")
	var report := capture.report()
	check(snapshot == reference.export_state(), "Profiler preserves complete state")
	check(report.steps.count == 4 and report.steps.sample_count == 4, "Profiler counts completed steps only")
	var by_id := {}
	var exclusive_sum := 0
	for row in report.scopes:
		by_id[row.scope] = row
		exclusive_sum += int(row.exclusive_us)
		check(row.inclusive_us >= row.exclusive_us and row.calls > 0, "Profiler nested scope accounting")
	check(by_id.has("electrical.reuse_check") and by_id.has("station.step") and by_id.has("electrical.diagnostics"), "Profiler exposes model and validity-check cost")
	check(report.solver_execution.steps == 4 and report.solver_execution.reused + report.solver_execution.fallback == 4, "Profiler accounts for every elapsed solver decision")
	check(exclusive_sum == report.exclusive_total_us, "Profiler exclusive totals reconcile")
	for scope in ["network.path_reconstruct", "network.invalidate_local", "network.schedule_remote", "network.schedule_auto", "network.full_readings", "network.remote_readings"]:
		check(by_id.has(scope), "Profiler exposes " + scope)
	check(profiled.export_state() == snapshot, "Report generation is read-only")
	profiled.set_profiler(null)
	profiled.advance(1.0)
	reference.advance(1.0)
	check(profiled.export_state() == reference.export_state() and capture.report().steps.count == 4, "Detached capture stops without affecting advancement")

	var runner := ProfileBenchmark.new()
	for case_id in ["nominal", "active", "remote", "network", "distress"]:
		if not runner.start(case_id, 4, true):
			check(false, "Profiler fixture setup " + case_id + ": " + str(runner.result))
			continue
		for i in range(20):
			if runner.running:
				runner.tick()
		check(not runner.running and runner.result.get("completed_seconds", 0) == 4 and runner.result.get("verified_seconds", 0) == 4, "Controlled profiler completes measure and reference")
		check(str(runner.result.get("correctness", "")).begins_with("full-state and electrical forecast match"), "Controlled profiler equivalence: " + case_id)
		var execution: Dictionary = runner.result.get("profile", {}).get("solver_execution", {})
		check(execution.get("steps", 0) == 4 and execution.get("reused", 0) + execution.get("fallback", 0) == 4, "Controlled runner reports elapsed solver outcomes")
		check(ProfileReport.summary(runner.result).contains("Elapsed solver intervals"), "Solver outcomes appear in text report")
		if case_id in ["remote", "network"]:
			var scope_ids: Array = []
			for row in runner.result.get("profile", {}).get("scopes", []):
				scope_ids.append(row.scope)
			check("network.invalidate_local" in scope_ids and "network.schedule_auto" in scope_ids, "Routed benchmark exposes reconciliation and verification scheduler: " + case_id)
			if case_id == "remote":
				check("network.exchange_advance" in scope_ids, "Remote benchmark advances an actual exchange")
		if runner.running:
			runner.cancel()
	if runner.start("nominal", 60, false):
		runner.cancel()
		check(not runner.running and runner.result.interrupted and runner.result.completed_seconds == 0 and runner.result.profile.is_empty(), "Controlled profiler cancels at boundary without false verification")
	else:
		check(false, "Uninstrumented profiler fixture setup")
	var directory := "user://profiler_test_%d" % OS.get_process_id()
	var written := ProfileReport.write(runner.result, directory)
	check(bool(written.ok), "Profiler report export")
	if written.ok:
		var path: String = written.path
		var loaded: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		check(loaded is Dictionary and loaded.get("case") == runner.result.get("case"), "Profiler JSON round-trip")
		var txt := path.get_basename() + ".txt"
		check(FileAccess.get_file_as_string(txt).contains("SIMULATION PROFILE"), "Profiler TXT export")
		DirAccess.remove_absolute(path)
		DirAccess.remove_absolute(txt)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(directory))

func _check_electrical_observation_reference(optimized: State, reference: State, context: String) -> void:
	check(optimized.export_state() == reference.export_state(), "Electrical observation full state: " + context)
	check(optimized.electrical.readings() == reference.electrical.readings(), "Electrical forecast equivalence: " + context)
	var full := optimized.electrical.readings()
	var narrow := optimized.electrical.observation_readings()
	check(ElectricalDiagnostics.summarize(narrow) == ElectricalDiagnostics.summarize(full), "Narrow observation fields reproduce detailed report: " + context)

func _test_electrical_observation_optimization() -> void:
	var optimized := State.new()
	var reference := FullReadingObservationStation.new()
	reference.electrical.force_full_solve_for_test = true
	var capture := Profiler.new()
	optimized.set_profiler(capture)
	_check_electrical_observation_reference(optimized, reference, "initial")
	var sample := optimized.electrical.observation_readings()
	var before := optimized.electrical.observation_readings()
	sample.generators[0].health = 0.0
	sample.banks[0].usable_kwh = 0.0
	sample.auxiliary.outputs.A = false
	sample.auxiliary.output_kw.A = -999.0
	sample.buses.A.energized = not sample.buses.A.energized
	check(optimized.electrical.observation_readings() == before, "Observation projection remains detached")

	for station in [optimized, reference]:
		station.advance(0.375)
		station.advance(0.625)
		station.advance(2.0)
	_check_electrical_observation_reference(optimized, reference, "fractional and bulk nominal")
	check(not capture.report().scopes.any(func(row: Dictionary) -> bool: return row.scope == "electrical.history"), "Already observed forecast skips duplicate pre-advance history")

	# Scenario edits deliberately bypass the station command boundary. History
	# must observe the old-time condition before progression, while alerts and
	# their reserve hysteresis change only at the coherent end boundary.
	for station in [optimized, reference]:
		station.electrical.set_geothermal_factor(0.25)
		station.electrical.set_equipment_health("GT-02", 0.5)
		station.electrical.set_equipment_health("PV-01", 0.0)
		station.electrical.set_battery_energy("BAT-A", 24.9)
		station.electrical.set_local_aux_route("AUX-CTRL", "OFF")
		station.electrical.set_local_aux_energy("AUX-CTRL", 0.00001)
		station.advance(0.25)
	_check_electrical_observation_reference(optimized, reference, "unsampled fractional edits")
	var prior_time := optimized.scenario_seconds()
	for station in [optimized, reference]:
		station.advance(0.75)
	_check_electrical_observation_reference(optimized, reference, "direct edits observed at pre-advance boundary")
	check(optimized.electrical_diagnostics.history().any(func(event: Dictionary) -> bool:
		return event.target == "GT-02" and event.channel == "CONDITION" and event.value == "DEGRADED" and event.scenario_seconds == prior_time), "Direct input history retains old-time timestamp")
	var history_samples: int = 0
	for row in capture.report().scopes:
		if row.scope == "electrical.history":
			history_samples = row.calls
	check(history_samples == 1, "Changed forecast takes one pre-advance history sample")

	for station in [optimized, reference]:
		station.electrical.set_local_aux_route("AUX-CTRL", "PROTECTED")
		station.electrical.set_local_aux_energy("AUX-CTRL", 0.3)
		station.electrical.set_battery_energy("BAT-A", 27.0)
		station.electrical.set_connected("FDR-01", false)
		station.refresh_communications_power()
	_check_electrical_observation_reference(optimized, reference, "command-boundary isolation and recovery")
	for station in [optimized, reference]:
		station.electrical.set_connected("FDR-01", true)
		station.electrical.set_tie_closed(false)
		station.electrical.set_fuel_l(0.05)
		station.electrical.set_generator_running("DG-01", true)
		station.refresh_communications_power()
		station.advance(7.0)
	_check_electrical_observation_reference(optimized, reference, "diesel startup, isolated buses and fuel depletion")
	for station in [optimized, reference]:
		station.electrical.set_auxiliary_setting("aux_mode", "MANUAL")
		station.electrical.set_auxiliary_energy(0.001)
		station.electrical.set_power_setting("BAT-A", "discharge_limit_kw", 0.0)
		station.refresh_communications_power()
		station.advance(3.0)
	_check_electrical_observation_reference(optimized, reference, "buffer depletion and export inhibition")
	for station in [optimized, reference]:
		station.electrical.set_geothermal_factor(1.0)
		station.electrical.set_equipment_health("GT-02", 1.0)
		station.electrical.set_equipment_health("PV-01", 1.0)
		station.electrical.set_power_setting("BAT-A", "discharge_limit_kw", 100.0)
		station.electrical.set_battery_energy("BAT-A", 31.0)
		station.electrical.set_tie_closed(true)
		station.electrical.set_auxiliary_setting("aux_mode", "AUTO")
		station.refresh_communications_power()
		station.advance(2.375)
	_check_electrical_observation_reference(optimized, reference, "hysteresis recovery and fractional continuation")
	optimized.set_profiler(null)
	var snapshot := optimized.export_state()
	var restored := State.new()
	var restored_reference := FullReadingObservationStation.new()
	restored_reference.electrical.force_full_solve_for_test = true
	var problem := restored.restore_candidate(snapshot)
	var reference_problem := restored_reference.restore_candidate(snapshot)
	check(problem.is_empty() and reference_problem.is_empty(), "Restore optimized observer: " + problem + " / " + reference_problem)
	if problem.is_empty() and reference_problem.is_empty():
		restored.advance(8.625)
		restored_reference.advance(8.625)
		_check_electrical_observation_reference(restored, restored_reference, "restored continuation")

func _check_power_coordination_reference(optimized: State, reference: State, context: String) -> void:
	check(optimized.export_state() == reference.export_state(), "Power coordination full state: " + context)
	check(optimized.electrical.readings() == reference.electrical.readings(), "Power coordination full electrical readings: " + context)
	var full := optimized._power_requests()
	var narrow := optimized._power_requests(false)
	check(full.size() == narrow.size(), "Demand membership: " + context)
	if full.size() != narrow.size():
		return
	for i in range(full.size()):
		var expected := {"id": full[i].id, "requested_kw": full[i].requested_kw, "minimum_kw": full[i].minimum_kw}
		check(narrow[i] == expected, "Narrow request values: " + context)
		var id: String = narrow[i].id
		check(optimized.electrical.consumer_delivered_kw(id) == optimized.electrical.consumer_reading(id).delivered_kw, "Scalar delivered power: " + id + " / " + context)
	check(optimized._communications_allocation(narrow) == reference._communications_allocation(reference._power_requests()), "Allocation equality: " + context)

func _test_power_coordination_projection() -> void:
	var optimized := Session.new()
	var reference := Session.new()
	reference.state = FullReadingPowerStation.new()
	reference.state.electrical.force_full_solve_for_test = true
	var states: Array[State] = [optimized.state, reference.state]
	_check_power_coordination_reference(states[0], states[1], "initial installed loads")
	var demand := states[0]._power_requests(false)
	demand[0].requested_kw = 999.0
	demand[0].minimum_kw = 999.0
	demand.clear()
	_check_power_coordination_reference(states[0], states[1], "detached request data")

	for session in [optimized, reference]:
		check(session.satellite_command("heater", "SAT-02", "DE-ICE").accepted, "Set independent heater demand")
		check(session.satellite_command("target", "SAT-02", "LEO-010").accepted, "Choose satellite")
		check(session.satellite_command("track", "SAT-02").accepted, "Begin tracking")
		check(session.satellite_data_command("rack", "SAT-02", "NET-01").accepted, "Assign satellite rack")
		check(session.state.hf_link.readings().channel == "A" and session.hf_command("rack", "NET-01").accepted, "Assign shared HF rack")
		session.advance(180.0)
		check(session.satellite_data_command("connect", "SAT-02").accepted, "Begin satellite registration")
		session.advance(4.0)
		check(session.state.satellites.data_session("SAT-02").state == "LINKED", "Registration uses elapsed allocation")
		check(not session.hf_command("connect").accepted, "Active satellite reservation blocks HF")
	_check_power_coordination_reference(states[0], states[1], "active satellite and contended rack")

	for session in [optimized, reference]:
		# Direct owner input must be seen at the next elapsed boundary, not
		# hidden by a stale demand or delivered-power cache.
		# Bus B may be supplied by the closed tie or other available sources.
		# Explicitly isolate the destination feeder to guarantee an outage.
		check(session.state.electrical.set_connected("FDR-02", false), "Isolate destination feeder")
		check(session.state.electrical.assign_consumer("NET-01", "FDR-02"), "Transfer rack to isolated feeder")
		check(session.state.electrical.consumer_reading("NET-01").delivered_kw == 0.0, "Fixture guarantees zero delivered rack power")
		session.advance(0.375)
		session.advance(0.625)
		check(session.state.communications.equipment_reading("NET-01").power_state == "UNPOWERED", "Rack observes supply interruption")
		check(session.state.satellites.data_session("SAT-02").state == "LOST", "Rack supply interruption releases link")
		check(session.state.electrical.assign_consumer("NET-01", "FDR-01"), "Restore rack feed")
		check(session.state.electrical.set_connected("FDR-02", true), "Restore destination feeder configuration")
		session.advance(10.0)
		check(session.state.communications.is_ready("NET-01"), "Rack POST completes after restored feed")
		check(session.hf_command("connect").accepted, "HF can reserve released rack")
		session.advance(3.0)
		check(session.state.hf_link.is_linked(), "HF handshake after rack recovery")
		check(session.satellite_command("heater", "SAT-02", "OFF").accepted, "Remove heater demand")
	_check_power_coordination_reference(states[0], states[1], "power loss, POST, released rack and heater switch")

	# Validate snapshot reconstruction through both access paths.
	var snapshot := optimized.state.export_state()
	var restored := State.new()
	var restored_reference := FullReadingPowerStation.new()
	restored_reference.electrical.force_full_solve_for_test = true
	var error := restored.restore_candidate(snapshot)
	var reference_error := restored_reference.restore_candidate(snapshot)
	check(error.is_empty() and reference_error.is_empty(), "Power coordination restore: " + error + " / " + reference_error)
	if error.is_empty() and reference_error.is_empty():
		restored.advance(4.375)
		restored_reference.advance(4.375)
		_check_power_coordination_reference(restored, restored_reference, "restored fractional continuation")
	optimized.free()
	reference.free()

func _test_conditional_solver_trajectory() -> void:
	var optimized := State.new()
	var reference := State.new()
	reference.electrical.force_full_solve_for_test = true
	var capture := Profiler.new()
	optimized.set_profiler(capture)
	# Exercise nominal charging beyond the first target boundary, then
	# distress, restoration and variable time partitions on both paths.
	for station in [optimized, reference]:
		station.electrical.set_battery_energy("BAT-A", 99.9)
		station.refresh_communications_power()
	for i in range(12):
		optimized.advance(10.0)
		reference.advance(10.0)
		_check_electrical_observation_reference(optimized, reference, "conditional nominal checkpoint %d" % i)
	for station in [optimized, reference]:
		station.electrical.set_geothermal_factor(0.0)
		station.electrical.set_battery_energy("BAT-A", 0.1)
		station.refresh_communications_power()
	for i in range(8):
		optimized.advance(5.0)
		reference.advance(5.0)
		_check_electrical_observation_reference(optimized, reference, "conditional distress checkpoint %d" % i)
	for station in [optimized, reference]:
		station.electrical.set_geothermal_factor(1.0)
		station.electrical.set_battery_energy("BAT-A", 26.0)
		station.refresh_communications_power()
		station.advance(0.375)
	_check_electrical_observation_reference(optimized, reference, "conditional fractional recovery")
	for station in [optimized, reference]:
		station.advance(90.625)
	_check_electrical_observation_reference(optimized, reference, "conditional recovered")
	var counts: Dictionary = capture.report().solver_execution
	check(counts.steps == 251 and counts.reused > 0 and counts.fallback > 0 and counts.reused + counts.fallback == counts.steps, "Conditional trajectory exercises both paths: " + str(counts))
	var restored := State.new()
	var restored_reference := State.new()
	restored_reference.electrical.force_full_solve_for_test = true
	var snapshot := optimized.export_state()
	var problem := restored.restore_candidate(snapshot)
	var reference_problem := restored_reference.restore_candidate(snapshot)
	check(problem.is_empty() and reference_problem.is_empty(), "Conditional restore after mixed trajectory: " + problem + " / " + reference_problem)
	if problem.is_empty() and reference_problem.is_empty():
		restored.advance(30.375)
		restored_reference.advance(30.375)
		_check_electrical_observation_reference(restored, restored_reference, "conditional restored continuation")

func _test_narrative_preview() -> void:
	var session := Session.new(TimingFixture.new())
	var state := session.state
	var id := "narrative.entertainment.01.v1"
	var firmware_id := "narrative.sentryguns.firmware.v1"
	var document_id := "narrative.sentryguns.entry.v1"
	check(state.archive.authored_metadata(id).is_empty() and session.load_archive_narrative_preview() == 0, "Narrative preview requires explicit paused developer command")
	session.set_config_paused(true)
	var network_before := state.network.export_state()
	check(session.load_archive_narrative_preview() == 22 and session.load_archive_narrative_preview() == 0, "Narrative preview loads twenty-two unique authored records")
	check(state.archive.unread_count() == 22 and state.archive.readings().size() == 22, "All narrative records are durable unread material")
	var counts := {"CORRESPONDENCE": 0, "DOCUMENTS": 0, "SOFTWARE": 0, "MEDIA": 0}
	for entry in state.archive.index_readings():
		counts[entry.category] += 1
		check(entry.authored and entry.sample and not entry.has("metadata") and not entry.has("body"), "Narrative preview index contains compact player-facing metadata only")
		var record := state.archive.record(entry.id)
		check(not record.body.contains("//METADATA") and not record.body.contains("[ai]") and not record.body.contains("[mail]") and not record.has("metadata"), "Narrative authoring metadata excluded from player record")
	check(counts == {"CORRESPONDENCE": 10, "DOCUMENTS": 1, "SOFTWARE": 1, "MEDIA": 10}, "Narrative category partition")
	var attachment_ids := {}
	for i in range(1, 11):
		var mail := state.archive.record("narrative.entertainment.%02d.v1" % i)
		var media_id: String = mail.fields.attachment_id
		var media := state.archive.record(media_id)
		check(not attachment_ids.has(media_id) and media.category == "MEDIA" and media.title == mail.fields.attachment and media.size == 0 and media.body.is_empty() and media.fields.is_empty() and media.sample and not media.read, "Exact independent empty media preview for correspondence %d" % i)
		check(state.archive.authored_metadata(media_id).link == "entertainment%d" % i, "Media preview preserves opaque authoring linker")
		attachment_ids[media_id] = true
	var meta := state.archive.authored_metadata(id)
	check(meta.tags == ["mail"] and meta.link == "entertainment1" and not meta.ai and meta.attachment == "D7C04004808.VTR", "Mail authoring metadata preserves link and attachment")
	check(state.archive.authored_metadata("narrative.entertainment.02.v1").attachment == "D7C04004812.VTR" and state.archive.record(id).fields.attachment == meta.attachment and state.archive.record(id).fields.sender.begins_with("NET:7C04.91B2") and not state.archive.record(id).body.contains("ATTACHMENT:"), "Corrected first attachment and public structured mail fields")
	check(state.archive.authored_metadata(document_id).tags == ["entry", "ai"] and state.archive.authored_metadata(firmware_id).tags == ["firmware", "ai"] and state.archive.authored_metadata(firmware_id).link == "sentryguns", "AI tags and distinct linked firmware/document identities preserved")
	meta.tags.clear()
	check(state.archive.authored_metadata(id).tags == ["mail"], "Authoring metadata is detached")
	check(session.open_archive_record(id) and session.load_archive_narrative_preview() == 0 and state.archive.record(id).read and state.archive.unread_count() == 21, "Repeated preview preserves read state")
	var saved := state.export_state()
	var restored := State.new(TimingFixture.new())
	check(restored.restore_candidate(saved).is_empty() and restored.export_state() == saved and restored.archive.authored_metadata(id) == state.archive.authored_metadata(id), "Narrative metadata resolves after save restore")
	check(state.network.export_state() == network_before, "Narrative preview does not manufacture remote observations or receipts")
	var now := state.scenario_seconds()
	var receipt := {"id": firmware_id, "source": "NARRATIVE PREVIEW", "size": state.archive.record(firmware_id).size, "issued_at": now, "received_at": now}
	check(not state.archive.commit_remote_receipt(receipt, now), "Unplaced narrative cannot be acquired through canonical remote receipt")
	var fresh := State.new(TimingFixture.new())
	check(not fresh.archive.receive_generated(id, {"title": "Invalid", "category": "DOCUMENTS", "size": 1, "fields": {"test": 1}}, "TEST", now, now, -1, -1), "Generated records cannot claim reserved narrative identity")
	session.free()

func _test_starting_library() -> void:
	var session := Session.new(TimingFixture.new(), true)
	var state := session.state
	var now := state.scenario_seconds()
	var network_before := state.network.export_state()
	var counts := {"DOCUMENTS": 0, "CORRESPONDENCE": 0, "MEDIA": 0, "SOFTWARE": 0}
	var starting_ids: Array[String] = []
	for entry in state.archive.index_readings():
		counts[entry.category] += 1
		starting_ids.append(entry.id)
		check(entry.authored and not entry.sample and not entry.routine and entry.source == "INITIAL LIBRARY" and entry.issued_at == now and entry.received_at == now and entry.expires_at == -1 and not entry.has("metadata"), "Starting library uses durable local initial possession")
		check(entry.read == (entry.category in ["DOCUMENTS", "SOFTWARE"]), "Starting manuals read, entertainment unread")
	check(counts == {"DOCUMENTS": 6, "CORRESPONDENCE": 2, "MEDIA": 2, "SOFTWARE": 1} and state.archive.unread_count() == 4, "Starting library has six manuals, two messages and two media")
	for subsystem in ["main", "electrical", "comms", "logistics", "data", "config"]:
		var id := "manual.%s.v1" % subsystem
		check(starting_ids.has(id) and state.archive.record(id).body == "CONTENTS PENDING AUTHORING.", "Manual title-only placeholder " + subsystem)
	for i in [1, 2]:
		var mail := state.archive.record("narrative.entertainment.%02d.v1" % i)
		var media := state.archive.record(mail.fields.attachment_id)
		check(media.title == mail.fields.attachment and media.category == "MEDIA" and state.archive.authored_metadata(media.id).link == "entertainment%d" % i, "Starting entertainment attachment retains exact original identity")
	check(not state.archive.contains("narrative.entertainment.03.v1") and not state.archive.contains("narrative.sentryguns.firmware.v1"), "Later narrative remains unprovisioned")
	check(state.archive.provision_starting_library(now) == 0 and state.network.export_state() == network_before, "Starting provision is idempotent and creates no transport evidence")
	var receipt := {"id": "narrative.entertainment.01.v1", "source": "INITIAL LIBRARY", "size": state.archive.record("narrative.entertainment.01.v1").size, "issued_at": now, "received_at": now}
	check(not state.archive.commit_remote_receipt(receipt, now), "Initial possession is not a remote receipt")
	check(session.open_archive_record("narrative.entertainment.01.v1") and state.archive.unread_count() == 3, "Starting message read transition")
	var snapshot := state.export_state()
	var restored := State.new(TimingFixture.new())
	check(restored.restore_candidate(snapshot).is_empty() and restored.export_state() == snapshot and restored.archive.unread_count() == 3, "Starting possession/read state survives detached restore")
	var empty := State.new(TimingFixture.new())
	check(restored.restore_candidate(empty.export_state()).is_empty() and restored.archive.index_readings().is_empty(), "Restore never reseeds an older empty archive")
	var fresh := State.new(TimingFixture.new())
	check(not fresh.archive.receive_generated("manual.main.v1", {"title": "Invalid", "category": "DOCUMENTS", "size": 1, "fields": {"test": 1}}, "TEST", now, now, -1, -1), "Manual identity cannot be claimed by generated records")
	session.set_config_paused(true)
	check(session.load_archive_narrative_preview() == 18 and session.load_archive_narrative_preview() == 0 and state.archive.record("narrative.entertainment.01.v1").read and not state.archive.record("narrative.entertainment.01.v1").sample, "Debug preview adds remaining narrative only and preserves initial possession")
	check(state.archive.index_readings().size() == 29 and state.archive.unread_count() == 21 and state.network.export_state() == network_before, "Preview and starting library coexist without duplicate records")
	check(state.archive.software_readings().size() == 1 and state.archive.software_manifest("software.wxr.v1").code == "WXR" and state.archive.upload_ram(now).is_empty(),"Only canonical WXR starts possessed; no RAM copy or narrative capability")
	session.set_config_paused(false)
	check(session.load_software_samples() == 0,"Software preview requires paused configuration")
	session.set_config_paused(true)
	check(session.load_software_samples() == 20 and session.load_software_samples() == 0,"Software samples are explicit and idempotent")
	var packages := state.archive.software_readings()
	var bank_snapshot := state.export_state()
	check(packages.size() == 19 and state.network.export_state() == network_before,"Software samples grant no network evidence")
	check(restored.restore_candidate(bank_snapshot).is_empty() and restored.archive.software_readings() == packages and restored.export_state() == bank_snapshot,"Versioned local packages survive detached restore")
	packages[0].code = "CHANGED"
	check(state.archive.software_readings()[0].code != "CHANGED","Package index is detached from the owner")
	var imitation := {"title":"Copy","category":"SOFTWARE","size":1,"fields":{"group":0}}
	check(not fresh.archive.receive_generated("sample.bank.rcb.v1",imitation,"TEST",now,now,-1,-1) and fresh.archive.receive_generated("other",imitation,"TEST",now,now,-1,-1) and fresh.archive.software_readings().is_empty(),"A generated SOFTWARE record cannot impersonate a manifest")
	session.free()

func _test_software_firmware() -> void:
	var session := Session.new(TimingFixture.new())
	var state := session.state
	var package := Communications.DRIVE_FIRMWARE_PACKAGE
	var initial := state.export_state()
	check(not session.software_firmware_command(package, "SAT-02").accepted and state.export_state() == initial, "Firmware requires exact local possession")
	session.set_config_paused(true)
	check(session.load_software_samples() == 20, "Provision explicit firmware fixture")
	check(not session.software_firmware_command(package, "SAT-02").accepted, "No firmware operation while CONFIG paused")
	session.set_config_paused(false)
	var before := state.export_state()
	check(not session.software_firmware_command("sample.bank.hfc.v1", "SAT-02").accepted and not session.software_firmware_command(package, "HF-01").accepted and state.export_state() == before, "Reject unsupported package and incompatible hardware atomically")
	check(session.satellite_command("target", "SAT-02", "ORB-01").accepted and session.satellite_command("track", "SAT-02").accepted, "Configure tracking before firmware attempt")
	check(not session.software_firmware_command(package, "SAT-02").accepted, "Tracking blocks firmware")
	check(session.satellite_command("hold", "SAT-02").accepted, "Hold dish for service")
	check(session.software_firmware_command(package, "SAT-02").accepted, "Commit compatible retained firmware and start actual POST")
	var rows := state.software_firmware_reading(package)
	check(rows.size() == 2 and not rows[0].installed and rows[1].installed and not rows[1].ready and rows[1].operation_state == "INITIALIZING", "Independent drive revision and real restart readiness")
	check(not session.software_firmware_command(package, "SAT-02").accepted and state.archive.contains(package) and not state.archive.record(package).read, "Duplicate flash rejected; original cassette untouched")
	var pending := state.export_state()
	var restored := State.new(TimingFixture.new())
	check(restored.restore_candidate(pending).is_empty() and restored.export_state() == pending, "Restore exact installed firmware during POST")
	var forged := pending.duplicate(true)
	forged.communications.units["HF-01"].drive_firmware_package = package
	check(not State.new(TimingFixture.new()).restore_candidate(forged).is_empty(), "Reject incompatible saved firmware")
	forged = pending.duplicate(true)
	forged.archive = initial.archive
	check(not State.new(TimingFixture.new()).restore_candidate(forged).is_empty(), "Reject installed image without its retained source")
	session.advance(13.0)
	restored.advance(13.0)
	check(state.export_state() == restored.export_state() and state.communications.is_ready("SAT-02"), "Restored restart completes identically on station clock")
	check(session.communications_command("stop", "SAT-02").accepted, "Power down installed controller")
	rows = state.software_firmware_reading(package)
	check(rows[1].installed and not rows[1].ready and rows[1].power_state == "OFF", "Installed firmware remains distinct from operational power")
	check(not session.software_firmware_command(package, "SAT-02").accepted, "Unpowered duplicate flash rejected")
	session.free()

func _test_record_decoder() -> void:
	var session := Session.new(TimingFixture.new())
	var state := session.state
	var input := "sample.decoder.traverse.v1"
	var initial := state.export_state()
	check(not session.software_decoder_command("install").accepted and state.export_state() == initial, "Decoder requires retained package")
	session.set_config_paused(true)
	check(session.load_software_samples() == 20, "Explicit decoder package and sealed inputs")
	check(not session.software_decoder_command("install").accepted, "No utility operation while paused")
	session.set_config_paused(false)
	var original := state.archive.record(input)
	check(not session.software_decoder_command("decode",input,"winter").accepted, "Uninstalled tool cannot process")
	check(session.software_decoder_command("install").accepted and not session.software_decoder_command("install").accepted, "Explicit installation is idempotent")
	var before := state.export_state()
	check(not session.software_decoder_command("decode",input,"survey").accepted and state.export_state() == before, "Wrong key produces no decoded evidence")
	check(not session.software_decoder_command("decode","missing","winter").accepted, "Missing input rejected")
	check(session.software_decoder_command("decode",input,"winter").accepted, "Decode matching sample")
	var reading := state.decoder.readings(state.archive)
	check(reading.inputs[0].decoded and String(reading.inputs[0].result).contains("Fifth relay") and state.archive.record(input) == original, "Actual decoded content with unchanged source")
	check(not session.software_decoder_command("decode",input,"winter").accepted, "Repeat processing does not overwrite outcome")
	check(session.software_decoder_command("remove").accepted and not state.decoder.readings(state.archive).installed, "Removal leaves decoded result and archive package")
	var snapshot := state.export_state()
	var restored := State.new(TimingFixture.new())
	check(restored.restore_candidate(snapshot).is_empty() and restored.export_state() == snapshot and restored.decoder.readings(restored.archive).inputs[0].decoded, "Detached restore preserves outcome after removal")
	var forged := snapshot.duplicate(true)
	forged.decoder.decoded[input] = "survey"
	check(not State.new(TimingFixture.new()).restore_candidate(forged).is_empty(), "Invalid result association rejected")
	forged = snapshot.duplicate(true)
	forged.archive.records.erase(input)
	check(not State.new(TimingFixture.new()).restore_candidate(forged).is_empty(), "Missing decoded source rejected")
	session.free()

func _test_upload_ram() -> void:
	var session := Session.new(TimingFixture.new())
	var state := session.state
	var id := "sample.bank.rcb.v1"
	var initial := state.export_state()
	check(not session.software_upload_command("stage",id).accepted and state.export_state() == initial, "Upload requires retained compatible source")
	session.set_config_paused(true)
	check(session.load_software_samples() == 20, "Explicit upload source fixtures")
	check(not session.software_upload_command("stage",id).accepted, "Paused session rejects upload")
	session.set_config_paused(false)
	var before := state.export_state()
	check(not session.software_upload_command("stage","sample.bank.dec.v1").accepted and state.export_state() == before, "Non-upload package rejected")
	check(session.software_upload_command("stage",id).accepted, "Exact upload source commits local copy cycle")
	var started := state.archive.upload_ram(state.scenario_seconds())
	check(started.id == id and started.busy and not started.staged and started.elapsed == 0, "No RAM copy before read completes")
	check(not session.software_upload_command("stage","sample.bank.wxt.v1").accepted and not session.software_upload_command("clear",id).accepted, "Busy drive prevents replacement or clearing")
	session.advance(5.0)
	var pending := state.export_state()
	var restored := State.new(TimingFixture.new())
	check(restored.restore_candidate(pending).is_empty() and restored.export_state() == pending, "Pending copy survives detached restore")
	check(not restored.archive.upload_ram(restored.scenario_seconds()).staged, "Copy still pending at five seconds")
	session.set_config_paused(true)
	session.advance(10.0)
	check(state.export_state() == pending, "Paused cycle does not advance")
	session.set_config_paused(false)
	session.advance(1.0)
	restored.advance(1.0)
	var copied := state.archive.upload_ram(state.scenario_seconds())
	check(copied.staged and copied.busy and state.export_state() == restored.export_state(), "RAM ready at six seconds while lift returns")
	check(not session.software_upload_command("clear",id).accepted, "Returning cassette prevents clear")
	session.advance(4.0)
	restored.advance(4.0)
	var ready := state.archive.upload_ram(state.scenario_seconds())
	check(ready.staged and not ready.busy and ready.elapsed == 10 and state.export_state() == restored.export_state(), "Offscreen cycle completes at ten seconds")
	var complete := state.export_state()
	check(complete.archive.records == before.archive.records, "Original archive possession and read state untouched")
	var reloaded := State.new(TimingFixture.new())
	check(reloaded.restore_candidate(complete).is_empty() and reloaded.archive.upload_ram(reloaded.scenario_seconds()) == ready, "Staged RAM persists on load")
	var forged := complete.duplicate(true)
	forged.archive.upload_job.id = "sample.bank.dec.v1"
	check(not State.new(TimingFixture.new()).restore_candidate(forged).is_empty(), "Reject incompatible RAM source")
	forged = complete.duplicate(true)
	forged.archive.records.erase(id)
	check(not State.new(TimingFixture.new()).restore_candidate(forged).is_empty(), "Reject missing RAM source")
	forged = complete.duplicate(true)
	forged.archive.upload_job.started_at = state.scenario_seconds()+1
	check(not State.new(TimingFixture.new()).restore_candidate(forged).is_empty(), "Reject future copy time")
	var prior_revision := state.archive.revision
	var prior_unread := state.archive.unread_count()
	forged.archive.records.erase("sample.bank.wxt.v1")
	check(not state.archive.restore_state(forged.archive,state.scenario_seconds()) and state.archive.export_state() == complete.archive and state.archive.revision == prior_revision and state.archive.unread_count() == prior_unread, "Rejected RAM restore preserves records, job, revision and unread cache")
	check(not session.software_upload_command("clear","sample.bank.wxt.v1").accepted and session.software_upload_command("clear",id).accepted, "Clear validates exact staged identity")
	check(state.archive.upload_ram(state.scenario_seconds()).is_empty() and state.export_state().archive.records == before.archive.records, "Clear only removes RAM")
	session.free()
	# Exercise the trusted archive receipt boundary using a repository scope
	# not present in the normal scenario; do not manufacture a live route.
	var archive := preload("res://simulation/data/data_archive.gd").new()
	var authored := preload("res://simulation/data/authored_documents.gd")
	var receipt := {"id": authored.SOFTWARE_TEST_ID, "source": "WX-01", "size": 32000, "issued_at": 0, "received_at": 100}
	check(authored.repository_entries("WX-01").size() == 1 and authored.repository_entries("WX-01","software-receipt-test").size() == 1, "Fixture is isolated from commissioned repository")
	check(archive.commit_remote_receipt(receipt,100) and archive.software_readings().size() == 1 and not archive.software_readings()[0].sample, "Committed explicit software receipt enters bank")
	var receipt_state := archive.export_state()
	check(archive.commit_remote_receipt(receipt,100) and archive.export_state() == receipt_state, "Duplicate receipt cannot create another cassette")

func _test_local_data_archive() -> void:
	var session := Session.new(TimingFixture.new())
	var state := session.state
	check(state.archive.readings().is_empty() and session.load_archive_samples() == 0, "Empty controlled archive; sample provisioning requires paused developer command")
	session.set_config_paused(true)
	check(session.load_archive_samples() == 6 and session.load_archive_samples() == 0, "Load five authored categories and one routine sample without duplicates")
	check(state.archive.unread_count() == 5, "Routine sample does not count as unread documentation")
	var compact: Array[Dictionary] = state.archive.index_readings()
	var complete: Array[Dictionary] = state.archive.readings()
	check(compact.size() == complete.size(), "DATA metadata projection includes every retained record")
	for i in range(compact.size()):
		var expected: Dictionary = complete[i].duplicate(true)
		expected.erase("body")
		expected.erase("fields")
		expected["authored"] = not expected.definition.is_empty()
		check(compact[i] == expected, "DATA metadata projection matches full record and order")
	compact[0].title = "modified detached index"
	check(state.archive.index_readings()[0].title == complete[0].title, "DATA index metadata is detached")
	var before := state.export_state()
	var records := state.archive.readings()
	records[0].title = "modified detached copy"
	check(state.export_state() == before, "Archive readings are detached")
	check(session.open_archive_record("sample.correspondence.v1") and state.archive.unread_count() == 4, "Explicit read updates unread count")
	check(session.open_archive_record("sample.correspondence.v1") and not session.open_archive_record("missing") and state.archive.unread_count() == 4, "Repeat read and missing identity")
	var saved := state.export_state()
	var restored := State.new(TimingFixture.new())
	check(restored.restore_candidate(saved).is_empty() and restored.export_state() == saved and restored.archive.unread_count() == 4, "Archive persistence and rebuilt unread count")
	var invalid := saved.duplicate(true)
	invalid.archive.records["sample.correspondence.v1"].definition = "unknown"
	check(not State.new(TimingFixture.new()).restore_candidate(invalid).is_empty(), "Reject unavailable authored definition")
	var now := state.scenario_seconds()
	var generated := {"title": "Short expiry fixture", "category": "ENVIRONMENTAL", "size": 20, "fields": {"sample": 1}}
	check(state.archive.receive_generated("fixture.a", generated, "TEST", now, now, now + 1, now + 2), "Accept distinct generated observation")
	generated.fields.sample = 2
	check(state.archive.receive_generated("fixture.b", generated, "TEST", now, now, now + 1, now + 3), "Accept second generated observation")
	check(state.archive.record("fixture.a").fields.sample == 1 and not state.archive.receive_generated("fixture.a", generated, "TEST", now, now, now + 1, now + 2), "Immutable generated values and duplicate identity rejection")
	var partitioned := State.new(TimingFixture.new())
	check(partitioned.restore_candidate(state.export_state()).is_empty(), "Restore distinct pending expiry deadlines")
	state.advance(1.0)
	check(state.archive.contains("fixture.a") and state.archive.contains("fixture.b"), "Retain before expiry")
	state.advance(1.0)
	check(not state.archive.contains("fixture.a") and state.archive.contains("fixture.b"), "Expire at exact station boundary with no instrument")
	state.advance(1.0)
	partitioned.advance(3.0)
	check(partitioned.export_state() == state.export_state() and state.archive.readings().size() == 6, "Partitioned/restored advance has identical archive outcomes")
	var later := now + 600
	state.archive.advance_to(later - 1)
	check(state.archive.contains("sample.weather.live"), "Routine sample retained before expiry")
	state.archive.advance_to(later)
	check(not state.archive.contains("sample.weather.live") and state.archive.readings().size() == 5 and state.archive.unread_count() == 4, "Routine expiry does not remove durable documents or alter unread count")
	# A durable generated report remains generated, even in a category also
	# used for authored material. Projection must not conflate retention and origin.
	var durable := {"title": "Generated technical report", "category": "DOCUMENTS", "size": 20, "fields": {"sample": 7}}
	check(state.archive.receive_generated("fixture.durable", durable, "TEST", later, later, -1, -1), "Accept durable generated report")
	var projected: Array[Dictionary] = state.archive.index_readings()
	check(projected[0].id == "fixture.durable" and not projected[0].authored and not projected[0].routine and not projected[0].has("fields"), "Durable generated report is classified independently of retention and has no payload in index")
	check(state.archive.record("fixture.durable").fields.sample == 7 and state.archive.unread_count() == 5, "Full generated payload remains available on exact record query")
	session.free()

# Remote services must use the existing router, not UI timers or hidden
# remote descriptors. Exercise completion, limited windows and restore.
func _test_remote_service_transport() -> void:
	var world := Infrastructure.new(null, TimingFixture.new())
	var router := NetworkRouter.new(world, null, TimingFixture.new())
	var now := 259200
	var links: Array[Dictionary] = [_fixture_link("HF-01", "RLY-01", 80)]
	router.refresh_local(now, links)
	var bindings := _fixture_bindings(router, links)
	var before := router.export_state()
	check(router.request_remote("DISCOVER", "WX-01").id == 0 and router.export_state() == before, "Offline discovery creates no queued request")
	check(router.request_remote("DOWNLOAD", "WX-01", RemoteServices.DOCUMENT_ID).id == 0 and router.export_state() == before, "Unreceived descriptor cannot admit download")
	world.set_edge_enabled("T01", true)
	_seed_network_edges(router, world, ["T01", "T03"], now)
	router.refresh_local(now, links)
	check(router.request_verify("WX-01"), "Remote service fixture requests verification")
	for step in range(25):
		now += 1
		router.advance_interval(now, links)
		if router.readings().nodes["WX-01"].status == "REACHABLE":
			break
	var discovery: int = router.request_remote("DISCOVER", "WX-01").id
	check(discovery > 0 and not router.remote_readings().observations.has("WX-01"), "Discovery admission does not publish remote capability")
	if discovery <= 0:
		return
	for step in range(35):
		now += 1
		router.advance_interval(now, links)
		if not router.remote_services.jobs.has(discovery):
			break
	var knowledge: Dictionary = router.remote_readings().observations.get("WX-01", {})
	check(knowledge.get("DISCOVER", {}).get("data", {}).get("services", []) == ["STATUS", "REPOSITORY"], "Service discovery arrives through transport")
	var index: int = router.request_remote("INDEX", "WX-01").id
	check(index > 0 and not knowledge.has("INDEX"), "Repository is a separate acquisition")
	if index <= 0:
		return
	for step in range(35):
		now += 1
		router.advance_interval(now, links)
		if not router.remote_services.jobs.has(index):
			break
	var descriptor := router.remote_services.descriptor("WX-01", RemoteServices.DOCUMENT_ID)
	check(descriptor == RemoteServices.DOCUMENT and not descriptor.has("body"), "Received immutable descriptor contains no document body")
	if descriptor.is_empty():
		return
	var cached: Dictionary = router.remote_readings().observations
	# Predicted window is deliberately too short for the full file but long
	# enough to exchange framing and make useful progress.
	links[0].remaining = 30
	router.refresh_local(now, links)
	var download: int = router.request_remote("DOWNLOAD", "WX-01", RemoteServices.DOCUMENT_ID).id
	check(download > 0, "Short contact admits resumable content")
	if download <= 0:
		return
	var restored_once := false
	var paused_once := false
	for step in range(30):
		now += 1
		links[0].remaining -= 1
		router.advance_interval(now, links)
		var job: Dictionary = router.remote_services.jobs.get(download, {})
		if job.get("state") == "ACTIVE" and job.received > 0 and not restored_once:
			var snapshot: Dictionary = bytes_to_var(var_to_bytes(router.export_state()))
			check(router.remote_readings().jobs[download] == router.remote_node_reading("WX-01").jobs[download], "Aggregate and terminal transport projections agree")
			check(router.export_state() == snapshot, "Transport projections leave saved job unchanged")
			var copy := NetworkRouter.new(world, null, TimingFixture.new())
			check(copy.restore_state(snapshot, now, links, bindings) and copy.export_state() == snapshot, "In-flight content and received cache restore exactly")
			var invalid := snapshot.duplicate(true)
			invalid.remote_services.jobs[download].received += 1
			check(not copy.restore_state(invalid, now, links, bindings), "Reject progress inconsistent with transport frame")
			var transaction: Dictionary = snapshot._pending["HF-01"]
			invalid = snapshot.duplicate(true)
			var premature_rx: int = int(transaction.report.issued_at) + int(transaction.path.latency)
			invalid.remote_services.jobs[download].last_rx_at = premature_rx
			# Keep the old internal evidence ordering consistent, so this
			# specifically exercises the new causal arrival boundary.
			var evidence: Dictionary = invalid._records["WX-01"].evidence[copy._key(transaction.path)]
			evidence.verified_at = premature_rx
			evidence.outcome_at = premature_rx
			check(not copy.restore_state(invalid, now, links, bindings), "Reject inbound progress predating modeled reply arrival")
			# A busy verified path can retain queued metadata, but revision
			# reconciliation must stop it when the last route disappears.
			var queued: int = copy.request_remote("DISCOVER", "WX-01").id
			check(queued > 0 and copy.remote_services.jobs.get(queued, {}).get("state") == "QUEUED", "Busy established path retains metadata request")
			var queued_snapshot := copy.export_state()
			copy.reconcile_queued_after_revision()
			check(copy.export_state() == queued_snapshot, "Directory reconciliation keeps still-viable busy request without starting an exchange")
			var unavailable: Array[Dictionary] = links.duplicate(true)
			unavailable[0].remaining = 0
			copy.refresh_local(now, unavailable)
			copy.reconcile_queued_after_revision()
			check(not copy.remote_services.jobs.has(queued) and copy.remote_services.jobs[download].state == "INTERRUPTED" and copy.remote_services.jobs[download].received == job.received, "Directory reconciliation stops metadata without discarding partial content")
			restored_once = true
		if job.get("state") == "ACTIVE" and job.received > 0 and not paused_once and links[0].remaining > 3:
			var prior: int = job.received
			now += 1
			links[0].remaining -= 1
			links[0].busy = true
			router.advance_interval(now, links)
			check(router.remote_services.jobs[download].received == prior, "Native busy interval grants no remote content bytes")
			links[0].busy = false
			paused_once = true
		if links[0].remaining == 0:
			break
		var bytes: Dictionary = router.interval_bytes()
		var traffic: Dictionary = bytes.get("HF-01", {})
		check(int(traffic.get("tx", 0)) + int(traffic.get("rx", 0)) <= 80, "Remote exchange obeys physical uplink grant")
	check(restored_once and paused_once, "Exercise partial receive, restore and native contention")
	var partial: Dictionary = router.remote_services.jobs.get(download, {})
	check(partial.get("state") == "INTERRUPTED" and partial.get("received", 0) > 0 and partial.get("received", 0) < descriptor.size, "LOS retains only partial content progress")
	if partial.get("state") != "INTERRUPTED":
		return
	var offset: int = partial.received
	check(router.remote_readings().observations == cached and not router.resume_remote(download), "Offline metadata survives and resume requires a viable route")
	# Use a different established uplink at the next fixture contact window.
	# The original path remains unavailable; no automatic satellite selection.
	now = 259200 + 3370
	links[0].linked = false
	links.append(_fixture_link("SAT-01", "ORB-01", 128, 180))
	router.refresh_local(now, links)
	bindings = _fixture_bindings(router, links)
	_seed_network_edges(router, world, ["S01"], now)
	_fixture_bridge(router, bindings, "SAT-01", ["ORB-01", "WX-01"], ["S01"])
	check(router.request_verify("WX-01"), "Verify new established satellite route")
	for step in range(35):
		now += 1
		links[1].remaining -= 1
		router.advance_interval(now, links)
		if router.readings().nodes["WX-01"].status == "REACHABLE":
			break
	check(router.remote_services.jobs[download].state == "INTERRUPTED" and router.remote_services.jobs[download].received == offset, "Reconnection alone cannot resume transfer")
	check(router.resume_remote(download), "Explicit resume selects eligible established route")
	var alternate_used := false
	for step in range(140):
		now += 1
		links[1].remaining -= 1
		router.advance_interval(now, links)
		var resumed: Dictionary = router.remote_readings().jobs[download]
		if resumed.state == "ACTIVE":
			alternate_used = alternate_used or resumed.get("path", {}).get("uplink", "") == "SAT-01"
		if resumed.state == "RECEIVED":
			break
		if links[1].remaining <= 0:
			break
	check(alternate_used, "Resume uses new explicit route without changing content identity")
	var complete: Dictionary = router.remote_services.jobs[download]
	check(complete.state == "RECEIVED" and complete.received == descriptor.size and complete.receipt.id == descriptor.id, "Completed transfer retains compact receipt for archive integration")
	check(complete.request.offset == offset and router.request_remote("DOWNLOAD", "WX-01", descriptor.id).id == 0, "Resume preserves identity and prevents duplicate outstanding receipt")
	var final_snapshot: Dictionary = bytes_to_var(var_to_bytes(router.export_state()))
	var final_copy := NetworkRouter.new(world, null, TimingFixture.new())
	check(final_copy.restore_state(final_snapshot, now, links, bindings) and final_copy.export_state() == final_snapshot, "Completed receipt and retained observations survive restore")
	# Presentation snapshots are detached, including nested metadata.
	var detached := router.remote_readings()
	detached.observations.clear()
	check(router.remote_readings().observations == cached, "Remote readings cannot mutate authoritative cache")

func _test_remote_service_queue() -> void:
	var owner := RemoteServices.new()
	for i in range(RemoteServices.JOB_LIMIT):
		var target := "NODE-%d" % i
		var request := owner.prepare("DISCOVER", target)
		check(owner.enqueue(request, 100) == i + 1, "Bounded remote queue accepts unique local intent")
	check(owner.prepare("DISCOVER", "NODE-0").is_empty(), "Duplicate request rejected")
	check(owner.prepare("DISCOVER", "OVERFLOW").is_empty(), "Bounded remote queue rejects overflow")
	check(owner.queued_ids() == range(1, RemoteServices.JOB_LIMIT + 1), "Stable queue order")
	owner.finish(1, "CANCELED", {}, 100)
	check(not owner.prepare("DISCOVER", "OVERFLOW").is_empty(), "Explicit cancellation frees queue slot")

# Real station composition: acquisition is independent of page lifetime.
# Reuse ordinary HF setup and explicit route construction; only the
# damaged fixture edge is restored directly by the test.
func _test_remote_archive_acquisition() -> void:
	var session := Session.new(TimingFixture.new(false))
	var state := session.state
	var document_id: String = RemoteServices.DOCUMENT_ID
	var before := state.export_state()
	check(not session.remote_command("download", "WX-01", document_id).accepted and state.export_state() == before, "Unseen remote revision cannot enter DATA")
	check(state.archive.readings().is_empty(), "No authored content in unseeded transport fixture")
	check(session.state.hf_link.readings().channel == "A" and session.hf_command("rack", "NET-01").accepted and session.hf_command("connect").accepted, "Remote archive fixture HF")
	session.advance(15.0)
	check(state.external_world.edge_available("T04", state.scenario_seconds()) and state.external_world.edge_available("T05", state.scenario_seconds()), "New terrain-aware ground path initially healthy")
	var preview := state.preview_network_chain("HF-01", ["RLY-01", "RLY-02", "WX-01"], ["T05", "T03"])
	check(session.network_chain_submit(preview).accepted, "Remote archive fixture explicit ground chain")
	for step in range(100):
		session.advance(1.0)
		if state.network.readings().nodes["WX-01"].status == "REACHABLE":
			break
	check(state.network.readings().nodes["WX-01"].path.get("edges", []) == ["T05", "T03"], "WX-01 acquired through the new ground route")
	check(state.network.readings().nodes["RLY-04"].candidate.is_empty(), "Occluded relay has no direct HF route without explicit T04 establishment")
	var discovery := session.remote_command("discover", "WX-01")
	check(discovery.accepted, "Session admits remote discovery")
	if not discovery.accepted:
		session.free()
		return
	for step in range(35):
		session.advance(1.0)
		if not state.network.remote_services.jobs.has(discovery.job_id):
			break
	var index := session.remote_command("index", "WX-01")
	check(index.accepted, "Session admits previously reported repository")
	if not index.accepted:
		session.free()
		return
	for step in range(35):
		session.advance(1.0)
		if not state.network.remote_services.jobs.has(index.job_id):
			break
	check(state.network.remote_services.descriptor("WX-01", document_id) == RemoteServices.DOCUMENT and state.archive.readings().is_empty(), "Received descriptors are not locally possessed content")
	var canceled := session.remote_command("download", "WX-01", document_id)
	check(canceled.accepted and session.remote_command("cancel", "WX-01", document_id, canceled.job_id).accepted, "Exact cancellation retires unfinished request")
	check(not state.network.remote_services.jobs.has(canceled.job_id) and not state.archive.contains(document_id), "Cancellation never grants local content")
	var after_cancel: Dictionary = state.network.comms_exchange_readings()
	check(not after_cancel.has("last_download") and after_cancel.get("last_exchange",{}).get("action") == "INDEX", "Canceled download preserves the last completed routed exchange")
	var download := session.remote_command("download", "WX-01", document_id)
	check(download.accepted, "Session admits exact acquired content descriptor")
	if not download.accepted:
		session.free()
		return
	var job_id: int = download.job_id
	var snapshot := state.export_state()
	check(not session.remote_command("cancel", "RLY-01", document_id, job_id).accepted and not session.remote_command("cancel", "WX-01", "other", job_id).accepted and not session.remote_command("download", "WX-01", document_id).accepted and state.export_state() == snapshot, "Reject stale held identities and duplicate active acquisition")
	for step in range(40):
		session.advance(1.0)
		var job: Dictionary = state.network.remote_services.jobs.get(job_id, {})
		if job.get("received", 0) > 0:
			break
	var partial: Dictionary = state.network.remote_services.jobs.get(job_id, {})
	check(partial.get("state") == "ACTIVE" and partial.get("received", 0) > 0 and not state.archive.contains(document_id), "Partial reception cannot create DATA record")
	if partial.get("state") != "ACTIVE" or partial.get("received", 0) <= 0:
		session.free()
		return
	var offset: int = partial.received
	check(session.hf_command("disconnect").accepted, "Interrupt transfer by explicit local disconnect")
	check(state.network.remote_services.jobs[job_id].state == "INTERRUPTED" and state.network.remote_services.jobs[job_id].received == offset and not state.archive.contains(document_id), "Disconnected transfer preserves progress without committing content")
	var interrupted_snapshot := state.export_state()
	check(not session.remote_command("resume", "WX-01", document_id, job_id).accepted and state.export_state() == interrupted_snapshot, "Offline resume is rejected without new intent")
	var offline_copy := State.new(TimingFixture.new(false))
	var offline_error := offline_copy.restore_candidate(interrupted_snapshot)
	check(offline_error.is_empty() and offline_copy.export_state() == interrupted_snapshot, "Station restores interrupted content and acquired metadata: " + offline_error)
	check(session.hf_command("connect").accepted, "Reconnect retained ground configuration")
	for step in range(80):
		session.advance(1.0)
		if state.network.readings().nodes["WX-01"].status == "REACHABLE":
			break
	check(state.network.remote_services.jobs[job_id].state == "INTERRUPTED" and state.network.remote_services.jobs[job_id].received == offset, "Reconnection cannot silently resume document")
	var resumed := session.remote_command("resume", "WX-01", document_id, job_id)
	check(resumed.accepted, "Explicit session resume")
	if not resumed.accepted:
		session.free()
		return
	session.advance(12.0)
	var pending_snapshot: Dictionary = bytes_to_var(var_to_bytes(state.export_state()))
	var copy := State.new(TimingFixture.new(false))
	var problem := copy.restore_candidate(pending_snapshot)
	check(problem.is_empty() and copy.export_state() == pending_snapshot, "Restore in-flight station content acquisition: " + problem)
	var continued := problem.is_empty()
	for step in range(240):
		session.advance(1.0)
		if continued:
			copy.advance(1.0)
		if state.archive.contains(document_id):
			break
	check(state.archive.contains(document_id) and not state.network.remote_services.jobs.has(job_id), "Complete content commits to DATA and retires job at the same station boundary")
	if continued:
		check(copy.export_state() == state.export_state(), "Restored acquisition continues to identical committed state")
	if not state.archive.contains(document_id):
		session.free()
		return
	var record := state.archive.record(document_id)
	var finished: Dictionary = state.network.comms_exchange_readings().get("last_download", {})
	check(finished.get("time") == record.received_at and finished.get("target") == record.source and finished.get("outcome") == "RECEIVED", "COMMS reports the actual completed download after job retirement")
	finished["target"] = "CHANGED"
	check(state.network.comms_exchange_readings().last_download.target == record.source, "Completion readings are detached")
	check(record.id == document_id and record.source == "WX-01" and record.size == RemoteServices.DOCUMENT.size and record.issued_at == RemoteServices.DOCUMENT.issued_at and record.received_at == state.scenario_seconds() and not record.sample and not record.read and not record.body.is_empty(), "Canonical authored receipt has exact provenance and body")
	check(state.archive.unread_count() == 1, "New durable document is unread")
	var canonical_index: Array[Dictionary] = state.archive.index_readings()
	check(canonical_index.size() == 1 and canonical_index[0].id == document_id and canonical_index[0].authored and not canonical_index[0].has("body"), "Canonical acquired record is represented by authored metadata only in index")
	check(session.hf_command("disconnect").accepted and session.open_archive_record(document_id) and state.archive.unread_count() == 0, "Committed record is readable offline")
	var read_snapshot := state.export_state()
	var repeated_receipt := {"id": document_id, "source": "WX-01", "size": RemoteServices.DOCUMENT.size,
		"issued_at": RemoteServices.DOCUMENT.issued_at, "received_at": state.scenario_seconds()}
	check(state.archive.commit_remote_receipt(repeated_receipt, state.scenario_seconds()) and state.export_state() == read_snapshot, "Duplicate completed receipt is idempotent and preserves original metadata")
	var wrong_receipt := repeated_receipt.duplicate(true)
	wrong_receipt.size += 1
	check(not state.archive.commit_remote_receipt(wrong_receipt, state.scenario_seconds()) and state.export_state() == read_snapshot, "Receipt must match immutable revision size")
	check(not session.remote_command("download", "WX-01", document_id).accepted and state.export_state() == read_snapshot, "Already possessed revision cannot be downloaded again or reset read state")
	var read_copy := State.new(TimingFixture.new(false))
	check(read_copy.restore_candidate(read_snapshot).is_empty() and read_copy.export_state() == read_snapshot and read_copy.archive.record(document_id).read, "Committed canonical record and read status survive station save")
	var invalid := read_snapshot.duplicate(true)
	invalid.archive.records[document_id].source = "RLY-01"
	check(not State.new(TimingFixture.new(false)).restore_candidate(invalid).is_empty(), "Reject altered canonical provenance")
	invalid = read_snapshot.duplicate(true)
	invalid.network.remote_services.observations["WX-01"].erase("INDEX")
	check(not State.new(TimingFixture.new(false)).restore_candidate(invalid).is_empty(), "Reject possessed remote revision without acquired descriptor")
	session.set_config_paused(true)
	check(session.load_archive_samples() == 6 and state.archive.record(document_id).read and state.archive.readings().size() == 7, "Developer samples do not overwrite or duplicate canonical content")
	session.free()


# Actual established legacy timing route, independent of authored-map
# placement. The same application transport is used by commissioned play.
func _test_weather_upload() -> void:
	var session := Session.new(TimingFixture.new(false), true)
	var state := session.state
	var package := "software.wxr.v1"
	check(state.archive.contains(package) and state.archive.upload_ram(state.scenario_seconds()).is_empty() and not state.external_world.has_weather_installations(),"WXR starts as local possession only")
	check(not session.remote_command("upload","WX-01",package).accepted,"Unstaged upload rejected")
	check(session.software_upload_command("stage",package).accepted,"Stage canonical WXR")
	check(not session.remote_command("upload","WX-01",package).accepted,"Incomplete copy rejected")
	session.advance(10.0)
	check(not session.remote_command("upload","WX-01",package).accepted,"Staged package still requires established route")
	check(not session.remote_command("upload","RLY-01",package).accepted,"Non-weather target rejected")
	check(session.hf_command("rack","NET-01").accepted and session.hf_command("connect").accepted,"WXR fixture native HF")
	session.advance(15.0)
	var preview := state.preview_network_chain("HF-01",["RLY-01","RLY-02","WX-01"],["T05","T03"])
	check(session.network_chain_submit(preview).accepted,"WXR fixture explicit route")
	for step in range(100):
		session.advance(1.0)
		if state.network.readings().nodes["WX-01"].status == "REACHABLE":
			break
	var admitted := session.remote_command("upload","WX-01",package)
	check(admitted.accepted,"WXR upload uses real route admission: "+admitted.message)
	if not admitted.accepted:
		session.free()
		return
	session.advance(3.0)
	check(state.external_world.weather_installation("WX-01").is_empty(),"Partial transmitted bytes cannot install WXR")
	var saved := state.export_state()
	var restored := State.new(TimingFixture.new(false))
	check(restored.restore_candidate(saved).is_empty() and restored.export_state() == saved,"WXR pending transport restores exactly")
	check(session.software_upload_command("clear",package).accepted,"Accepted attempt retains immutable identity independent of RAM")
	for step in range(160):
		session.advance(1.0)
		if not state.network.remote_services.jobs.has(admitted.job_id):
			break
	var installed := state.external_world.weather_installation("WX-01")
	var ack: Dictionary = state.network.remote_services.observations.get("WX-01",{}).get("UPLOAD",{})
	check(installed.get("package") == package and ack.get("data",{}).get("package") == package,"Complete delivery installs remotely and actual reply acknowledges")
	check(state.archive.contains(package) and state.archive.upload_ram(state.scenario_seconds()).is_empty(),"Upload preserves original and does not invent staged RAM")
	saved = state.export_state()
	# Restore candidates are single-use fresh owners, never live stations.
	var completed_candidate := State.new(TimingFixture.new(false))
	var restore_error := completed_candidate.restore_candidate(saved)
	check(restore_error.is_empty() and completed_candidate.export_state() == saved,"Installed service and received ACK persist: " + restore_error)
	var invalid := saved.duplicate(true)
	invalid.external_world.weather_installations.clear()
	var invalid_candidate := State.new(TimingFixture.new(false))
	check(invalid_candidate.restore_candidate(invalid) == "INVALID NETWORK STATE","Saved acknowledgment without actual installation rejected by cross-owner validation")
	check(session.software_upload_command("stage",package).accepted,"Reusable original can be staged again")
	session.advance(10.0)
	check(not session.remote_command("upload","WX-01",package).accepted and state.external_world.weather_installation("WX-01") == installed,"Acknowledged exact revision rejects redundant install")
	session.free()


# Real station route, real local disconnect and hidden remote path fault.
# Neither the installation record nor the transport ledger is injected.
func _test_weather_upload_recovery() -> void:
	var session := Session.new(TimingFixture.new(false), true)
	var state := session.state
	var package := "software.wxr.v1"
	var target := "WX-01"
	check(session.software_upload_command("stage",package).accepted,"Recovery stages canonical WXR")
	session.advance(10.0)
	check(session.hf_command("rack","NET-01").accepted and session.hf_command("connect").accepted,"Recovery establishes native HF")
	session.advance(15.0)
	var chain := state.preview_network_chain("HF-01",["RLY-01","RLY-02",target],["T05","T03"])
	check(session.network_chain_submit(chain).accepted,"Recovery explicitly builds weather route")
	for step in range(100):
		session.advance(1.0)
		if not session.weather_upload_preview(target).is_empty():
			break
	var first := session.remote_command("upload",target,package)
	check(first.accepted,"Recovery admits first upload")
	if not first.accepted:
		session.free()
		return
	var partial: Dictionary = {}
	for step in range(20):
		session.advance(1.0)
		partial = state.network.remote_node_reading(target).jobs.get(first.job_id,{})
		if partial.get("phase") == "TX" and partial.get("bytes",0) > 0:
			break
	check(partial.get("phase") == "TX" and partial.get("bytes",0) > 0 and partial.bytes < partial.total,"Actual partial outbound frame precedes interruption")
	check(session.hf_command("disconnect").accepted,"Interrupt WXR by real HF disconnect")
	check(not state.network.remote_services.jobs.has(first.job_id) and state.external_world.weather_installation(target).is_empty(),"Interrupted outbound attempt retires without installation")
	check(state.network.remote_services.observations.get(target,{}).get("UPLOAD",{}).is_empty(),"Interrupted outbound attempt supplies no ACK")
	check(session.weather_upload_preview(target).is_empty() and not session.remote_command("upload",target,package).accepted,"Offline retry rejected")
	check(state.archive.contains(package) and state.archive.upload_ram(state.scenario_seconds()).get("staged",false),"Interrupted attempt preserves reusable package and RAM")
	check(session.hf_command("connect").accepted,"Recovery reconnects native HF")
	for step in range(100):
		session.advance(1.0)
		if not session.weather_upload_preview(target).is_empty():
			break
	check(state.network.remote_services.jobs.is_empty(),"Reconnection does not silently retry upload")
	var second := session.remote_command("upload",target,package)
	check(second.accepted and second.job_id != first.job_id,"Explicit retry admits a new immutable attempt")
	if not second.accepted:
		session.free()
		return
	# Legacy fixture has whole-second transport intervals, allowing the actual
	# remote commit boundary to be observed before any return ACK is received.
	var installed: Dictionary = {}
	for step in range(160):
		session.advance(1.0)
		installed = state.external_world.weather_installation(target)
		if not installed.is_empty():
			break
	check(installed.get("package") == package and state.network.remote_services.jobs.has(second.job_id) and not state.network.remote_services.observations.get(target,{}).has("UPLOAD"),"Complete outbound delivery commits before ACK")
	if installed.is_empty() or not state.network.remote_services.jobs.has(second.job_id):
		session.free()
		return
	var committed_snapshot: Dictionary = bytes_to_var(var_to_bytes(state.export_state()))
	var committed_copy := State.new(TimingFixture.new(false))
	var committed_error := committed_copy.restore_candidate(committed_snapshot)
	check(committed_error.is_empty() and committed_copy.export_state() == committed_snapshot,"In-flight post-commit/pre-ACK restore: "+committed_error)
	var malformed := committed_snapshot.duplicate(true)
	malformed.external_world.weather_installations.clear()
	var malformed_candidate := State.new(TimingFixture.new(false))
	check(malformed_candidate.restore_candidate(malformed) == "INVALID NETWORK STATE","Reject in-flight ACK without corresponding remote commit")
	# Only the remote physical path is changed. The operator does not learn
	# about that change until the real return-frame timeout.
	check(state.external_world.set_edge_enabled("T03",false),"Fail actual remote edge after committed delivery")
	for step in range(40):
		session.advance(1.0)
		if not state.network.remote_services.jobs.has(second.job_id):
			break
	var lost: Dictionary = state.network.remote_node_reading(target).get("weather_upload",{})
	check(not state.network.remote_services.jobs.has(second.job_id) and lost.get("caption") == "UNCONFIRMED / NO REPLY","Lost ACK retires attempt with observed timeout, not confirmed installation")
	check(state.external_world.weather_installation(target) == installed and not state.network.remote_services.observations.get(target,{}).has("UPLOAD"),"Lost ACK neither rolls back installation nor fabricates local evidence")
	check(state.network.readings().weather_uploads.get(target,{}) == lost,"NETWORK and unified terminal agree on uncertainty")
	check(state.network._weather_upload_readings(target)=={target:lost} and state.network._weather_upload_readings("RLY-01").is_empty(),"Focused upload status excludes unrelated targets")
	check(state.network.remote_node_reading(target).get("weather_upload_rejection","")=="","Lost ACK does not itself block explicit retry")
	var lost_snapshot: Dictionary = bytes_to_var(var_to_bytes(state.export_state()))
	var lost_copy := State.new(TimingFixture.new(false))
	var lost_error := lost_copy.restore_candidate(lost_snapshot)
	check(lost_error.is_empty() and lost_copy.export_state() == lost_snapshot,"Unacknowledged installation survives save/restore: "+lost_error)
	check(state.external_world.set_edge_enabled("T03",true),"Restore actual remote edge")
	for step in range(180):
		session.advance(1.0)
		if not session.weather_upload_preview(target).is_empty():
			break
	var implicit_upload := false
	for job in state.network.remote_services.jobs.values():
		implicit_upload = implicit_upload or job.request.kind=="UPLOAD"
	check(not implicit_upload and not state.network.remote_services.observations.get(target,{}).has("UPLOAD"),"Reverification alone grants no installation ACK or implicit upload; initial routine traffic may resume")
	var retry := session.confirm_weather_upload(session.weather_upload_preview(target))
	check(retry.accepted and retry.job_id != second.job_id,"Explicit retry after lost ACK uses normal validated admission")
	if retry.accepted:
		for step in range(160):
			session.advance(1.0)
			if not state.network.remote_services.jobs.has(retry.job_id):
				break
	var ack: Dictionary = state.network.remote_services.observations.get(target,{}).get("UPLOAD",{})
	check(ack.get("data",{}).get("package") == package and state.external_world.weather_installation(target) == installed,"Retry receives ACK without reinstalling or changing original timestamp")
	check(state.network.remote_node_reading(target).get("weather_upload",{}).get("caption") == "ACK CONFIRMED" and session.weather_upload_preview(target).is_empty(),"Received ACK disables redundant upload")
	check(state.network.remote_node_reading(target).weather_upload_rejection=="INSTALLATION ALREADY ACKNOWLEDGED","Focused preflight reports actual received ACK rejection")
	check(state.network.remote_node_reading("RLY-01").weather_upload_rejection=="INCOMPATIBLE NODE CLASS","Focused preflight distinguishes incompatible node class")
	session.free()


# Actual install through the ordinary station command followed by offline
# authoritative advancement and real routed automatic receipt.
func _test_weather_routine_producer() -> void:
	var session := Session.new(TimingFixture.new(false),true)
	var state := session.state
	var target := "WX-01"
	var package := "software.wxr.v1"
	var report_model = preload("res://simulation/data/weather_routine_report.gd")
	check(not state.external_world.has_weather_reports(),"No routine observations before WXR installation")
	check(session.software_upload_command("stage",package).accepted,"Routine fixture stages WXR")
	session.advance(10.0)
	check(session.hf_command("rack","NET-01").accepted and session.hf_command("connect").accepted,"Routine fixture establishes HF")
	session.advance(15.0)
	var chain := state.preview_network_chain("HF-01",["RLY-01","RLY-02",target],["T05","T03"])
	check(session.network_chain_submit(chain).accepted,"Routine fixture explicitly builds route")
	for step in range(100):
		session.advance(1.0)
		if not session.weather_upload_preview(target).is_empty():
			break
	var upload := session.confirm_weather_upload(session.weather_upload_preview(target))
	check(upload.accepted,"Routine fixture actual upload accepted")
	if not upload.accepted:
		session.free()
		return
	for step in range(160):
		session.advance(1.0)
		if not state.external_world.weather_installation(target).is_empty():
			break
	var installation := state.external_world.weather_installation(target)
	check(not installation.is_empty() and not state.external_world.has_weather_reports(),"Installation starts cadence without immediate fabricated observation")
	if installation.is_empty():
		session.free()
		return
	check(session.hf_command("disconnect").accepted,"Routine production independent of local connectivity")
	var first_due: int = installation.installed_at + report_model.INITIAL_DELAY
	var before_due := state.export_state()
	var pending_copy := State.new(TimingFixture.new(false))
	var pending_error := pending_copy.restore_candidate(before_due)
	check(pending_error.is_empty(),"Initial report deadline reconstructs before issue: "+pending_error)
	session.advance(float(first_due-state.scenario_seconds()-1))
	check(not state.external_world.has_weather_reports(),"No premature report before exact scheduled boundary")
	session.advance(1.0)
	var first: Dictionary = state.external_world.weather_outbox().get(target,{})
	check(first == report_model.observation(target,first_due),"First observation issued exactly five seconds after actual installation")
	if pending_error.is_empty():
		pending_copy.advance(5.0)
		check(pending_copy.export_state()==state.export_state(),"Restore before initial deadline reproduces first observation exactly")
	check(not state.archive.contains(first.get("id","")),"Producer cannot inject DATA receipt")
	var before := state.export_state()
	var detached := state.external_world.weather_outbox()
	detached.clear()
	check(state.export_state() == before,"Outbox read is detached and pure")
	var restored := State.new(TimingFixture.new(false))
	var error := restored.restore_candidate(before)
	check(error.is_empty() and restored.export_state() == before,"Pending routine observation restores exactly: "+error)
	var malformed := before.duplicate(true)
	if malformed.external_world.weather_reports.has(target):
		malformed.external_world.weather_reports[target].fields["TEMPERATURE C"] = 999.0
		check(State.new(TimingFixture.new(false)).restore_candidate(malformed) == "INVALID EXTERNAL WORLD","Reject forged deterministic observation")
	var second_due: int = installation.installed_at + report_model.INTERVAL
	var until_second: int = second_due-first_due
	session.advance(float(until_second))
	if error.is_empty():
		for step in range(until_second):
			restored.advance(1.0)
		check(restored.export_state() == state.export_state(),"Bulk and partitioned restored cadence agree")
	var second: Dictionary = state.external_world.weather_outbox().get(target,{})
	check(state.external_world.weather_outbox().size() == 1 and second == report_model.observation(target,second_due),"New observation supersedes offline routine without backlog")
	check(not state.external_world.retire_weather_report(target,first) and state.external_world.weather_outbox().get(target,{}) == second,"Old delivery cannot retire newer outbox entry")
	check(state.external_world.set_receiver(target,false),"Disable actual reporting prerequisite")
	session.advance(float(report_model.INTERVAL))
	check(state.external_world.weather_outbox().get(target,{}) == second,"Inoperative station retains last report without inventing fresh evidence")
	check(state.external_world.set_receiver(target,true),"Restore actual reporting prerequisite")
	session.advance(float(report_model.INTERVAL-1))
	check(state.external_world.weather_outbox().get(target,{}) == second,"Recovery alone does not fabricate fresh report")
	session.advance(1.0)
	var fourth: Dictionary = state.external_world.weather_outbox().get(target,{})
	check(fourth == report_model.observation(target,second_due+2*report_model.INTERVAL),"Operational recovery resumes at next original cadence boundary")
	if fourth.is_empty():
		session.free()
		return
	var unread := state.archive.unread_count()
	check(session.hf_command("connect").accepted,"Routine transport reconnects retained HF route")
	var partial: Dictionary = {}
	for step in range(120):
		session.advance(1.0)
		for job in state.network.remote_node_reading(target).jobs.values():
			if job.request.kind == "WEATHER" and job.get("phase") == "RX" and job.received > 0 and job.received < job.request.size:
				partial = job
				break
		if not partial.is_empty():
			break
	check(not partial.is_empty() and partial.get("request",{}).get("content") == fourth.id and not state.archive.contains(fourth.id),"Real partial inbound frame cannot enter DATA")
	if partial.is_empty():
		session.free()
		return
	check(state.external_world.weather_attempt_matches(target,fourth.id),"Exact remote observation is pinned during delivery")
	var flight := state.export_state()
	var flight_copy := State.new(TimingFixture.new(false))
	var flight_error := flight_copy.restore_candidate(flight)
	check(flight_error.is_empty() and flight_copy.export_state() == flight,"Partial weather frame and immutable pin restore exactly: "+flight_error)
	var bad_pin := flight.duplicate(true)
	bad_pin.external_world.weather_attempt.clear()
	check(State.new(TimingFixture.new(false)).restore_candidate(bad_pin) == "INVALID NETWORK STATE","Reject active report without remote pin")
	check(session.hf_command("disconnect").accepted,"Interrupt actual inbound weather delivery")
	check(not state.external_world.weather_attempt_active() and state.external_world.weather_outbox().get(target,{}) == fourth and not state.archive.contains(fourth.id),"Interrupted receipt releases pin, preserves report and never creates DATA")
	if flight_error.is_empty():
		for step in range(40):
			flight_copy.advance(1.0)
			if flight_copy.archive.contains(fourth.id):
				break
		check(flight_copy.archive.contains(fourth.id) and not flight_copy.external_world.has_weather_reports(),"Restored inbound transfer completes exact receipt")
	check(session.hf_command("connect").accepted,"Reconnect for automatic report retry")
	for step in range(120):
		session.advance(1.0)
		if state.archive.contains(fourth.id):
			break
	var local := state.archive.record(fourth.id)
	check(not local.is_empty() and local.get("fields") == fourth.fields and local.get("issued_at") == fourth.issued_at and local.get("received_at",-1) > fourth.issued_at,"Automatic retry delivers exact original observation with independent receipt time")
	check(not state.external_world.has_weather_reports() and not state.external_world.weather_attempt_active() and not state.network.remote_services.has_completed_receipts(),"Successful receipt atomically retires matching remote outbox and job")
	check(state.archive.unread_count() == unread and local.get("routine",false) and local.get("category") == "ENVIRONMENTAL" and not state.archive.contains(first.id),"Routine receipt belongs to generated ENVIRONMENTAL register without durable unread growth")
	if local.is_empty():
		session.free()
		return
	check(session.open_archive_record(fourth.id),"Delivered report can be read through existing archive")
	var read_snapshot := state.archive.export_state()
	var duplicate := fourth.duplicate(true)
	duplicate["received_at"] = state.scenario_seconds()
	check(state.archive.commit_weather_receipt(duplicate,state.scenario_seconds()) and state.archive.export_state() == read_snapshot,"Duplicate receipt cannot reset read status")
	var older := second.duplicate(true)
	older["received_at"] = state.scenario_seconds()
	check(state.archive.commit_weather_receipt(older,state.scenario_seconds()) and state.archive.export_state() == read_snapshot,"Delayed older receipt cannot replace newer observation")
	var fifth: Dictionary = report_model.observation(target,fourth.issued_at+report_model.INTERVAL)
	for step in range(240):
		session.advance(1.0)
		if state.archive.contains(fifth.id):
			break
	check(state.archive.contains(fifth.id) and not state.archive.contains(fourth.id) and state.archive.weather_records().size() == 1,"Connected automatic delivery replaces older routine with latest received observation")
	check(state.archive.unread_count() == unread,"Repeated routine delivery leaves durable unread count unchanged")
	check(session.hf_command("disconnect").accepted,"Retain local weather observation offline")
	check(state.external_world.set_receiver(target,false),"Suspend new observation production")
	var expiry := int(fifth.valid_until)
	if state.scenario_seconds() <= expiry:
		session.advance(float(expiry-state.scenario_seconds()+1))
	var stale := state.archive.record(fifth.id)
	check(not stale.is_empty() and stale.valid_until < state.scenario_seconds() and stale.expires_at == -1,"Stale latest routine remains readable but is no longer valid")
	var complete := state.export_state()
	var complete_copy := State.new(TimingFixture.new(false))
	var complete_error := complete_copy.restore_candidate(complete)
	check(complete_error.is_empty() and complete_copy.export_state() == complete,"Retained stale routine restores exactly: "+complete_error)
	_test_event_weather_delivery(session,target)
	session.free()


# Isolate the actual shared transport scheduler with two reporting sites.
# Only installation/configuration completion boundaries are seeded; every
# verification, manual exchange and weather transfer uses real byte timing.
func _test_weather_multi_source_contention() -> void:
	var model = preload("res://simulation/data/weather_routine_report.gd")
	var archive = preload("res://simulation/data/data_archive.gd").new()
	var fixture := WeatherContentionFixture.new()
	var world := Infrastructure.new(null,fixture)
	var router := NetworkRouter.new(world,null,fixture)
	var start := 259200
	var now := start
	var links: Array[Dictionary] = [_fixture_link("HF-01","RLY-01",96)]
	router.refresh_local(now,links)
	_fixture_bindings(router,links)
	_seed_network_edges(router,world,["WX-A","WX-B"],now)
	for source in ["WX-02","WX-01"]:
		var request := {"kind":"UPLOAD","target":source,"content":"software.wxr.v1","size":4096,"offset":0}
		check(world.remote_service_reply(request,start).get("accepted",false),"Seed actual installed weather owner for "+source)
	# Exercise the ledger admission guard independently of physical routes.
	var crowded := RemoteServices.new()
	for i in range(RemoteServices.JOB_LIMIT-1):
		check(crowded.enqueue(crowded.prepare("DISCOVER","OP-%d"%i),now)>0,"Fill operator queue fixture")
	var due := start + 180
	check(crowded.enqueue_weather(model.observation("WX-01",due),due)==0,"Background job cannot consume final operator slot")
	check(crowded.enqueue(crowded.prepare("DISCOVER","LAST-OP"),due)>0,"Final slot remains available to operator")

	# Deliberately miss the initial opportunity at both sources to retain
	# the simultaneous periodic-contention workload. No recovery backfill.
	for source in ["WX-02","WX-01"]:
		check(world.set_receiver(source,false),"Suspend source for initial opportunity")
	for step in range(model.INITIAL_DELAY):
		now += 1
		world.advance_weather_reports(now)
		router.advance_interval(now,links)
	check(not world.has_weather_reports(),"Unavailable installation misses initial five-second opportunity")
	for source in ["WX-02","WX-01"]:
		check(world.set_receiver(source,true),"Recover source before periodic deadline")
	# Warm real path evidence before the first periodic report.
	var ready := false
	for step in range(179-model.INITIAL_DELAY):
		now += 1
		world.advance_weather_reports(now)
		router.advance_interval(now,links)
		if now >= due-10 and router.readings().nodes["WX-01"].status=="REACHABLE" and router.readings().nodes["WX-02"].status=="REACHABLE":
			ready = true
			break
	check(ready,"Both weather paths verified before deadline: "+str(router.readings().nodes)+" / "+str(router.pending_exchange_readings()))
	if not ready:
		return
	links[0].busy = true
	router.refresh_local(now,links)
	var manual := router.request_remote("DISCOVER","WX-02")
	check(manual.id>0 and router.remote_services.jobs.get(manual.id,{}).get("state")=="QUEUED","Operator application intent waits for busy native processor")
	if manual.id<=0:
		return
	while now < due:
		now += 1
		world.advance_weather_reports(now)
		if now == due:
			links[0].busy = false
		router.advance_interval(now,links)
	check(world.weather_outbox().size()==2,"Both sources issue at the same deadline")
	# Let any already-running VERIFY drain after unblocking the processor.
	# Observe the actual next application dispatch rather than requiring it
	# at the precise second of report issue.
	var manual_started := false
	for step in range(20):
		check(not world.weather_attempt_active(),"Background weather cannot precede waiting operator job")
		if router.remote_services.jobs.get(manual.id,{}).get("state")=="ACTIVE":
			manual_started = true
			break
		now += 1
		world.advance_weather_reports(now)
		router.advance_interval(now,links)
	check(manual_started,"Manual queued job claims next available slot before simultaneous weather work")
	if not manual_started:
		return

	# Wait for the first background dispatch. Equal issue timestamps must
	# choose stable source identity, independent of reverse installation order.
	var first_job: Dictionary = {}
	for step in range(70):
		now += 1
		world.advance_weather_reports(now)
		router.advance_interval(now,links)
		for job in router.remote_services.jobs.values():
			if job.request.kind=="WEATHER":
				first_job = job.duplicate(true)
				break
		if not first_job.is_empty():
			break
	var first: Dictionary = model.observation("WX-01",due)
	check(first_job.get("request",{}).get("content")==first.id and world.weather_attempt_matches("WX-01",first.id),"Equal issue order is stable; manual completes before background dispatch")
	if first_job.is_empty():
		return

	# Hold the actual local processor busy across the next observation
	# boundary. The old exchange stays immutable while both outboxes update.
	links[0].busy = true
	var next_due := due+180
	while now < next_due:
		now += 1
		world.advance_weather_reports(now)
		router.advance_interval(now,links)
		check(router.remote_services.completed_receipts().is_empty(),"Busy processor cannot manufacture a receipt")
	var newer: Dictionary = model.observation("WX-01",next_due)
	var other: Dictionary = model.observation("WX-02",next_due)
	check(world.weather_outbox().get("WX-01",{})==newer and world.weather_outbox().get("WX-02",{})==other and world.weather_attempt_matches("WX-01",first.id),"New observations supersede only the two outboxes, not the old pinned transfer")
	links[0].busy = false
	var received: Array[String] = []
	for step in range(160):
		now += 1
		world.advance_weather_reports(now)
		router.advance_interval(now,links)
		var traffic := router.interval_bytes()
		var native: Dictionary = traffic.get("HF-01",{})
		check(int(native.get("tx",0))+int(native.get("rx",0))<=96,"Weather/manual exchanges share native byte grant")
		var edge_bytes: Dictionary = router.readings().edge_bytes_last_interval
		check(int(edge_bytes.get("WX-A",0))<=96 and int(edge_bytes.get("WX-B",0))<=96,"Weather exchanges respect physical edge grants")
		var active_count := 0
		for job in router.remote_services.jobs.values():
			if job.request.kind=="WEATHER":
				active_count += 1
		check(active_count<=1,"Only one automatic report occupies the shared job ledger")
		var receipts := router.remote_services.completed_receipts()
		for id in receipts:
			var receipt: Dictionary = receipts[id]
			check(archive.commit_weather_receipt(receipt,now),"Actual complete automatic receipt enters archive")
			check(world.finish_weather_attempt(receipt.source,receipt.id,true),"Retire exact pinned observation")
			check(router.remote_services.retire_receipt(id,receipt),"Retire exact completed shared job")
			received.append(receipt.id)
			if received.size()==1:
				check(receipt.id==first.id and receipt.fields==first.fields and world.weather_outbox().get("WX-01",{})==newer,"Old in-flight receipt arrives unchanged without erasing its replacement")
		if received.size()>=3:
			break
	check(received==[first.id,newer.id,other.id],"Both sources receive bounded deterministic service without duplicate or superseded backlog")
	var retained: Dictionary = archive.weather_records()
	check(retained.size()==2 and retained.get("WX-01",{}).get("id")==newer.id and retained.get("WX-02",{}).get("id")==other.id,"DATA independently retains latest received observation per source")
	check(archive.unread_count()==0 and not world.has_weather_reports() and not world.weather_attempt_active(),"Multi-source completion retires remote work without unread inflation")

# Continue the real native-route routine fixture, using its installed
# WXR and retained configuration. All event payloads are issued by the
# station clock, and all archive records use actual shared transport.
func _test_event_weather_delivery(session: Session,target: String) -> void:
	var model = preload("res://simulation/environment/weather_forecast.gd")
	var state := session.state
	var world := state.external_world
	check(world.set_receiver(target,true),"Event delivery source recovers")
	var now := state.scenario_seconds()
	var plan := {"id":world.regional_weather.next_event_id(),"type":"STORM","start":now+38,
		"direction":1,"width":200000,"speed":10000,"intensity":500,"hold":{}}
	# The actual legacy source at x=.82 has its early opportunity now.
	check(state.admit_weather_event(plan),"Admit event on installed real route fixture")
	var early: Dictionary = model.observe(plan,now,target,820000,300000,"EARLY",now,true)
	check(not early.is_empty() and world.weather_event_outbox().get(target,[]).size()==1,"Actual early event issue while disconnected")
	session.advance(160.0)
	var reports: Array = world.weather_event_outbox().get(target,[])
	check(reports.size()==3 and reports[0].stage=="LEADING" and reports[-1].stage=="CLEARANCE" and world.regional_weather.exposure_reading().plan.is_empty(),"Offline event register retains only latest three after retirement")
	if reports.size()!=3:
		return
	var unread := state.archive.unread_count()
	check(not state.archive.contains(reports[0].id) and session.hf_command("connect").accepted,"Event delivery uses retained verified native path")
	var partial: Dictionary = {}
	for step in range(120):
		session.advance(1.0)
		for job in state.network.remote_node_reading(target).jobs.values():
			if job.request.kind=="WEATHER" and job.request.size==model.BYTES and job.get("phase")=="RX" and job.received>0 and job.received<job.request.size:
				partial=job
				break
		if not partial.is_empty():
			break
	check(not partial.is_empty() and partial.get("request",{}).get("content")=="" and not state.archive.contains(reports[0].id),"Actual 512-byte event frame is partial and not yet a DATA record")
	if partial.is_empty():
		return
	check(world.weather_attempt_payload()==reports[0],"Remote frame carries exact issued event payload")
	var flight := state.export_state()
	var clone := State.new(TimingFixture.new(false))
	var error := clone.restore_candidate(flight)
	check(error.is_empty() and clone.export_state()==flight,"Partial event transport restores exact pin and reply after actual event retirement: "+error)
	var malformed := flight.duplicate(true)
	malformed.external_world.weather_attempt.fields["LOCAL STATUS"]="FORGED"
	check(State.new(TimingFixture.new(false)).restore_candidate(malformed)=="INVALID EXTERNAL WORLD","Reject forged event pin")
	check(session.hf_command("disconnect").accepted,"Interrupt actual event RX")
	check(not world.weather_attempt_active() and world.weather_delivery_candidates().get(target,{})==reports[0] and not state.archive.contains(reports[0].id),"Interrupted event receipt releases pin without losing report or creating DATA")
	if error.is_empty():
		for step in range(50):
			clone.advance(1.0)
			if clone.archive.contains(reports[0].id):
				break
		check(clone.archive.contains(reports[0].id),"Restored exact event frame completes real local receipt")
	check(session.hf_command("connect").accepted,"Reconnect for automatic event retry")
	for step in range(180):
		session.advance(1.0)
		if state.archive.weather_event_payloads().size()==3:
			break
	var local := state.archive.weather_event_payloads()
	check(local==reports,"All three event payloads received in issue order without mutation")
	if local.size()!=3:
		return
	check(not world.has_weather_delivery() and not world.weather_attempt_active() and world.weather_event_outbox().get(target,[])==reports,"Delivered evidence remains private source knowledge but is not pending retransmission")
	check(state.archive.unread_count()==unread and not state.archive.contains(early.id),"Bounded event history excludes superseded early observation and durable unread")
	var first: Dictionary = reports[0]
	check(session.open_archive_record(first.id),"Delivered event opens in existing DATA structured reader")
	var read := state.archive.export_state()
	var duplicate := first.duplicate(true)
	duplicate["received_at"]=state.scenario_seconds()
	check(state.archive.commit_weather_receipt(duplicate,state.scenario_seconds()) and state.archive.export_state()==read,"Duplicate event receipt preserves read state")
	var delayed := early.duplicate(true)
	delayed["received_at"]=state.scenario_seconds()
	check(state.archive.commit_weather_receipt(delayed,state.scenario_seconds()) and state.archive.export_state()==read,"Older delayed event does not evict newer bounded history")
	var delivered := state.export_state()
	var delivered_copy := State.new(TimingFixture.new(false))
	var delivered_error := delivered_copy.restore_candidate(delivered)
	check(delivered_error.is_empty() and delivered_copy.export_state()==delivered,"Delivered event flags and local history restore together: "+delivered_error)
	var forged := delivered.duplicate(true)
	forged.external_world.weather_event_reports[target][0].delivered=false
	check(State.new(TimingFixture.new(false)).restore_candidate(forged)=="INCONSISTENT REMOTE ARCHIVE RECEIPT","Reject locally received event marked pending remotely")
	# A later legitimate routine resumes automatic reporting without
	# deleting local event history, even after its validity expires.
	var horizon: int = reports[-1].valid_until
	if state.scenario_seconds()<=horizon:
		session.advance(float(horizon-state.scenario_seconds()+1))
	for step in range(240):
		session.advance(1.0)
		if world.weather_event_outbox().is_empty() and not world.has_weather_delivery():
			break
	check(world.weather_event_outbox().is_empty() and state.archive.weather_event_payloads()==reports,"Subsequent routine purges obsolete remote event entries but preserves local stale history")
	check(state.archive.unread_count()==unread,"Routine recovery and event history leave durable unread unchanged")
