extends Node
## Owns session lifetime and advances simulation independently of the UI.
signal readings_changed
signal config_pause_changed(paused: bool)
const StationState = preload("res://simulation/station_state.gd")
const SaveStore = preload("res://persistence/save_store.gd")
const WeatherPackage = preload("res://simulation/data/weather_reporting_package.gd")
const Logistics = preload("res://simulation/logistics/logistics_system.gd")
const Warehouse = preload("res://simulation/logistics/warehouse_system.gd")
const Reclamation = preload("res://simulation/logistics/reclamation_system.gd")
const WarehouseTraversalPreview = preload("res://simulation/debug/warehouse_traversal_preview.gd")

var state: StationState
# Immutable session composition, not the editor draft or mutable live owners.
var _save_manifest: Dictionary = {}
var _config_paused := false
var _time_rate := 1
# The live station is suspended, not copied or serialized, during a debug test.
var _logistics_debug_original: StationState
var _logistics_debug_preset := ""
var _warehouse_traversal_preview: WarehouseTraversalPreview

func _init(scenario_fixture: RefCounted = null, starting_library: bool = false, authored_manifest: Dictionary = {}) -> void:
	_save_manifest = authored_manifest.duplicate(true)
	state = StationState.new(scenario_fixture, true, _save_manifest)
	# Explicit new-game composition; raw states, controlled tests and restore
	# candidates remain unseeded. Loading replaces the archive exactly.
	if starting_library:
		state.archive.provision_starting_library(state.scenario_seconds())
		# Fresh commissioned gameplay only. Raw station/test composition
		# remains scripted; restore adopts the saved generation anchor.
		if not _save_manifest.is_empty():
			state.external_world.regional_weather.enable_generation(state.scenario_seconds())

func _physics_process(delta: float) -> void:
	advance_realtime(delta)

func set_config_paused(paused: bool) -> void:
	if _config_paused == paused:
		return
	_config_paused = paused
	config_pause_changed.emit(paused)

func is_config_paused() -> bool:
	return _config_paused

func set_time_rate(rate: int) -> bool:
	if rate not in [1, 5]:
		return false
	_time_rate = rate
	return true

func time_rate() -> int:
	return _time_rate

# Godot's fixed physics callback supplies real elapsed time. At 1x/5x,
# its normal fractional delta leaves the model's one-second steps intact.
func advance_realtime(delta: float) -> void:
	advance(delta * float(_time_rate))

# Explicit simulated-time input used by headless tests and future session tools.
# CONFIG pauses both paths; elapsed fractions remain in the station state.
func advance(delta: float) -> void:
	if _config_paused:
		return
	var previous := state.elapsed_seconds()
	state.advance(delta)
	if state.elapsed_seconds() != previous:
		if _warehouse_traversal_preview != null:
			if _warehouse_traversal_preview.tick(state.warehouse, state.elapsed_seconds()):
				state.refresh_communications_power()
		_publish_readings()

# Time the synchronous signal recipients (including actual instruments when attached).
func _publish_readings() -> void:
	var capture := state.profiler
	if capture != null:
		capture.begin_scope("session.readings_publication")
	readings_changed.emit()
	if capture != null:
		capture.end_scope()

# Read state is authoritative local metadata, not a network request.
func open_archive_record(id: String) -> bool:
	if not state.archive.contains(id):
		return false
	if state.archive.mark_read(id):
		_publish_readings()
	return true

# The UI supplies the exact retained package and target, never a slot index.
func software_firmware_command(package: String, target: String) -> Dictionary:
	if _config_paused:
		return {"accepted": false, "message": "STATION PAUSED"}
	var reason := state.software_firmware_blocker(package, target)
	if not reason.is_empty():
		return {"accepted": false, "message": reason}
	if not state.flash_software_firmware(package, target):
		return {"accepted": false, "message": "FIRMWARE COMMAND REJECTED"}
	_publish_readings()
	return {"accepted": true, "message": "IMAGE COMMITTED / CONTROLLER POST STARTED"}

# The installed local operator utility executes synchronously on validated
# immutable sample inputs. No modeled power consumer or extra clock.
func software_decoder_command(action: String, id: String = "", key: String = "") -> Dictionary:
	if _config_paused:
		return {"accepted": false, "message": "STATION PAUSED"}
	var result := state.decoder.command(action,id,key,state.archive)
	if result.accepted:
		_publish_readings()
	return result

# The exact archive source is the command identity. Neither command
# changes transport, possession, unread state, or installed capabilities.
func software_upload_command(action: String, id: String) -> Dictionary:
	if _config_paused:
		return {"accepted": false, "message": "STATION PAUSED"}
	var accepted := false
	var now := state.scenario_seconds()
	match action:
		"stage":
			accepted = state.archive.stage_upload(id,now)
		"clear":
			accepted = state.archive.clear_upload(id,now)
	if accepted:
		_publish_readings()
	return {"accepted": accepted, "message": ("COPY CYCLE COMMITTED" if action == "stage" else "UPLOAD RAM CLEARED") if accepted else "UPLOAD RAM COMMAND REJECTED"}

# Explicit paused developer fault injection. Mutates the current test/live
# station deliberately; it never creates received physical evidence.
func debug_weather_actions() -> Dictionary:
	var allowed := _config_paused and state.profiler==null and _logistics_debug_preset.is_empty()
	var active := state.external_world.regional_weather.has_plan()
	return {"trigger":allowed and not active,"cancel":allowed and active}

func debug_weather(action: String) -> bool:
	if action not in ["trigger","cancel"] or not debug_weather_actions().get(action,false):
		return false
	var world := state.external_world
	var now := state.scenario_seconds()
	var accepted := world.trigger_weather_for_debug(now) if action=="trigger" else world.cancel_weather_for_debug(now)
	if accepted:
		_publish_readings()
	return accepted

func debug_weld_tie() -> bool:
	return debug_weld_contact(StationState.Electrical.TIE_SERVICE_TARGET)

func debug_weld_contact(target: String) -> bool:
	if not _config_paused or state.profiler != null or target not in StationState.Electrical.DEBUG_CONTACT_TARGETS:
		return false
	if not state.electrical.weld_contact_for_scenario(target, true):
		return false
	state.refresh_communications_power()
	_publish_readings()
	return true

# Developer density scenarios. The local random generator is intentionally
# separate from scenario generation; only the resulting physical state is saved.
# All selects every installed contact (including latent existing welds).
# Random selects a nonempty proper subset of the full catalogue, without
# replacement, among contacts which have no active weld.
func debug_weld_switchgear(random_subset: bool) -> Array[String]:
	var changed: Array[String] = []
	if not _config_paused or state.profiler != null:
		return changed
	var electrical := state.electrical
	var targets: Array[String] = []
	for target in StationState.Electrical.CONTACT_TARGETS:
		if not random_subset or electrical.contact_fault_occurrence(target) == 0:
			targets.append(target)
	if targets.is_empty():
		return changed
	if random_subset:
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		var count := rng.randi_range(1, mini(targets.size(), StationState.Electrical.CONTACT_TARGETS.size() - 1))
		# Partial Fisher-Yates: no duplicates, uniform subset for each count.
		for i in range(count):
			var pick := rng.randi_range(i, targets.size() - 1)
			var prior: String = targets[i]
			targets[i] = targets[pick]
			targets[pick] = prior
		targets.resize(count)
	for target in targets:
		if electrical.contact_fault_occurrence(target) == 0:
			if not electrical.weld_contact_for_scenario(target, true):
				continue
		elif electrical.contact_position_mismatch(target):
			continue
		# Expose the symptom by issuing OPEN, not by manufacturing evidence.
		if target == StationState.Electrical.TIE_SERVICE_TARGET:
			electrical.set_tie_closed(false)
		else:
			electrical.set_connected(target.get_slice("/", 0), false)
		changed.append(target)
	if not changed.is_empty():
		state.refresh_communications_power()
		_publish_readings()
	return changed

# Explicit paused developer command; no fictional receipt in normal play.
func load_archive_narrative_preview() -> int:
	if not _config_paused:
		return 0
	var added := state.archive.load_narrative_preview(state.scenario_seconds())
	if added > 0:
		_publish_readings()
	return added

func load_software_samples() -> int:
	if not _config_paused:
		return 0
	var added := state.archive.load_software_samples(state.scenario_seconds())
	if added > 0:
		_publish_readings()
	return added

func load_archive_samples() -> int:
	if not _config_paused:
		return 0
	var added := state.archive.load_samples(state.scenario_seconds())
	if added > 0:
		_publish_readings()
	return added

# Explicit paused developer transaction. Build a fresh production-composed
# station, use existing scenario inputs, then swap only after successful setup.
# No routine/external targets are invented for this fixture.
func logistics_debug_preset() -> String:
	return _logistics_debug_preset

func start_logistics_debug(preset: String) -> bool:
	if not _config_paused or preset not in ["mixed", "fleet_loss", "graphics_isolation", "warehouse", "warehouse_loop", "warehouse_recovery", "warehouse_escalation", "warehouse_reroute", "warehouse_cutoff", "warehouse_dual_recovery", "reclamation", "reclamation_recovery", "material_fulfillment", "handler_material_recovery", "handler_depot_recovery", "reclamation_telemetry"] or state.profiler != null:
		return false
	# Warehouse-only fixtures retain their controlled legacy supply workload.
	var candidate := StationState.new(null, not preset.begins_with("warehouse"))
	var preview: WarehouseTraversalPreview
	if preset == "graphics_isolation":
		pass # Fresh, nominal idle station, shared snapshot across graphical cases.
	elif preset == "reclamation_telemetry":
		if not candidate.electrical.set_generator_running_for_scenario("GT-03", true) or not candidate.electrical.set_connected("GT-03", true) or not candidate.electrical.set_feeder_priority("FDR-03", 1) or not candidate.reclamation.fail_telemetry_for_scenario():
			return false
	elif preset in ["handler_material_recovery", "handler_depot_recovery"]:
		if not candidate.electrical.set_generator_running_for_scenario("GT-03", true) or not candidate.electrical.set_connected("GT-03", true) or not candidate.electrical.set_feeder_priority("FDR-03", 1):
			return false
		# Use real repairable physical faults, not permanent scenario
		# availability overrides. The operator can restore every gate.
		var rack: String = Warehouse.RACK_IDS[Warehouse.Inventory.CATEGORIES.find(Warehouse.REPLACEMENT_CATEGORY)]
		if not candidate.warehouse.fail_replacement_for_scenario() or not candidate.warehouse.fail_external_equipment_for_scenario(Warehouse.DISPATCH) or not candidate.warehouse.fail_external_equipment_for_scenario(rack):
			return false
		if preset == "handler_depot_recovery":
			# Block replenishment until the operator repairs the receiver.
			# Leave reclamation and MAT-01 operational; the extreme
			# forced-outage independence case belongs in owner tests.
			if not candidate.warehouse.set_stored_for_scenario(Warehouse.REPLACEMENT_CATEGORY, 0) or not candidate.warehouse.fail_external_equipment_for_scenario(Warehouse.RECEIVING):
				return false
	elif preset == "material_fulfillment":
		# Representative workload only, not a BT-01 diagnosis or repair cost.
		if not candidate.electrical.set_generator_running_for_scenario("GT-03", true) or not candidate.electrical.set_connected("GT-03", true) or not candidate.electrical.set_feeder_priority("FDR-03", 1):
			return false
		if not candidate.request_repair_material_for_scenario("ELECTRICAL", 5):
			return false
	elif preset in ["reclamation", "reclamation_recovery"]:
		# Explicit isolated terminal lots use the same timed station coordinator
		# for acceptance/diversion; never inject hopper stock directly.
		for category in ["ELECTRICAL", "MECHANICAL"]:
			if not candidate.stage_reclamation_return_for_scenario(category, 8):
				return false
			candidate.refresh_communications_power()
			candidate.advance(5.0)
			if not candidate._reclamation_return.is_empty():
				return false
		if preset == "reclamation_recovery":
			if not candidate.reclamation.fail_for_scenario(Reclamation.RCL) or not candidate.reclamation.fail_for_scenario(Reclamation.RCL, true):
				return false
	elif preset == "warehouse_loop":
		preview = WarehouseTraversalPreview.new()
		if not preview.start(candidate.warehouse):
			return false
		# Issue the first ordinary receipt before the first publication.
		preview.tick(candidate.warehouse, candidate.elapsed_seconds())
	elif preset == "warehouse_reroute":
		# Two real assignments: HND-01 fails on the left bridge while
		# HND-02 is approaching the now inaccessible lower receiving leg.
		# Isolate both until the receipt and outbound demand coexist.
		candidate.warehouse.set_enabled("HND-01", false)
		candidate.warehouse.set_enabled("HND-02", false)
		if not candidate.warehouse.begin_receipt("ELECTRICAL", 20):
			return false
		candidate.advance(float(Warehouse.handoff_seconds(20)))
		if not candidate.warehouse.request_outbound("MECHANICAL", 20):
			return false
		candidate.warehouse.set_enabled("HND-01", true)
		candidate.warehouse.set_enabled("HND-02", true)
		candidate.refresh_communications_power()
		candidate.advance(4.0)
		if not candidate.warehouse.set_dock_fault_for_scenario("DCK-01", true) or not candidate.warehouse.fail_drive_for_scenario("HND-01"):
			return false
	elif preset == "warehouse_dual_recovery":
		# HND-02 loads at receiving before HND-01 reaches the left
		# bridge. Both drives fail; the left dock can clear the bridge
		# but is intentionally isolated until the operator enables it.
		candidate.warehouse.set_enabled("HND-01", false)
		if not candidate.warehouse.begin_receipt("ELECTRICAL", 20):
			return false
		candidate.advance(float(Warehouse.handoff_seconds(20) + Warehouse.POSITION_SECONDS))
		if not candidate.warehouse.request_outbound("MECHANICAL", 20):
			return false
		candidate.warehouse.set_enabled("HND-01", true)
		candidate.refresh_communications_power()
		candidate.advance(4.0)
		if not candidate.warehouse.set_enabled("DCK-01", false) or not candidate.warehouse.fail_drive_for_scenario("HND-01") or not candidate.warehouse.fail_drive_for_scenario("HND-02"):
			return false
	elif preset == "warehouse_cutoff":
		# HND-02 carries a real inbound batch across the left bridge.
		# HND-01 has just departed its dock when that connection fails.
		candidate.warehouse.set_enabled("HND-01", false)
		if not candidate.warehouse.begin_receipt("ELECTRICAL", 20):
			return false
		candidate.advance(float(Warehouse.handoff_seconds(20) + Warehouse.POSITION_SECONDS + Warehouse.RECEIVING_LOAD_SECONDS + 7))
		if not candidate.warehouse.request_outbound("MECHANICAL", 20):
			return false
		candidate.warehouse.set_enabled("HND-01", true)
		candidate.refresh_communications_power()
		candidate.advance(1.0)
		if not candidate.warehouse.set_dock_fault_for_scenario("DCK-02", true) or not candidate.warehouse.fail_drive_for_scenario("HND-02"):
			return false
	elif preset in ["warehouse_recovery", "warehouse_escalation"]:
		# A real loaded job fails on the rails; the independent dock owns
		# the recovery and normal station time advances every phase.
		if not candidate.warehouse.request_outbound("MECHANICAL", 40):
			return false
		candidate.refresh_communications_power()
		candidate.advance(float(Warehouse.POSITION_SECONDS + Warehouse.RACK_LOAD_SECONDS + 4))
		if not candidate.warehouse.fail_drive_for_scenario("HND-01"):
			return false
		if preset == "warehouse_escalation" and not candidate.warehouse.set_dock_fault_for_scenario("DCK-01", true):
			return false
	elif preset == "warehouse":
		# Real bounded receipt and demand on an isolated fresh station.
		# Advance the receipt through its ordinary time/power path so both
		# handler directions can be seen as soon as the instrument opens.
		if not candidate.warehouse.begin_receipt("ELECTRICAL", 20):
			return false
		candidate.advance(float(Warehouse.handoff_seconds(20)))
		if not candidate.warehouse.request_outbound("MECHANICAL", 40) or not candidate.warehouse.begin_receipt("ELECTRONIC", 20):
			return false
	else:
		var owner := candidate.logistics
		# Conditional array literals are untyped in GDScript; both lists contain string IDs.
		var stranded: Array = ["ID-01", "ID-02", "ID-03", "RD-01"] if preset == "mixed" else ["ID-01", "RD-01", "RD-02", "RD-03", "RD-04", "RD-05", "RD-06"]
		for id in stranded:
			if not owner.strand_drone_for_scenario(id):
				return false
		if preset == "mixed":
			if not owner.damage_docked_drone_for_scenario("ID-04"):
				return false
		else:
			# One permanent loss leaves a known vacancy after telemetry returns.
			if not owner.lose_disabled_drone_for_scenario("RD-01"):
				return false
			if not owner.damage_bay_for_scenario(Logistics.REPAIR_BAY):
				return false
			owner.set_material_pickup_operational_for_scenario(false)
	candidate.refresh_communications_power()
	if _logistics_debug_original == null:
		_logistics_debug_original = state
	state = candidate
	_logistics_debug_preset = preset
	_warehouse_traversal_preview = preview
	_publish_readings()
	return true

# Swap only a fully restored detached fixture, never the suspended station.
func restore_graphics_isolation_fixture(snapshot: Dictionary) -> bool:
	if not _config_paused or _logistics_debug_preset != "graphics_isolation" or _logistics_debug_original == null or state.profiler != null:
		return false
	var candidate := StationState.new()
	if not candidate.restore_candidate(snapshot).is_empty() or candidate.export_state() != snapshot:
		return false
	state = candidate
	_publish_readings()
	return true

func end_logistics_debug() -> bool:
	if not _config_paused or _logistics_debug_original == null or state.profiler != null:
		return false
	state = _logistics_debug_original
	_logistics_debug_original = null
	_logistics_debug_preset = ""
	_warehouse_traversal_preview = null
	_publish_readings()
	return true

func save_scenario_id() -> String:
	return (_logistics_debug_original if _logistics_debug_original != null else state).save_scenario_id()

# Session file operations are allowed only at the paused application boundary.
# The same session node and its signal connections survive a successful load.
func save_game(slot: int, overwrite: bool = false, store: SaveStore = null, expected_identity: Variant = null) -> Dictionary:
	if not _config_paused:
		return {"ok": false, "error": "PAUSE IN CONFIG BEFORE SAVING"}
	if _logistics_debug_original != null or state.actual_orbits == null:
		return {"ok": false, "error": "TEST SCENARIO CANNOT BE SAVED"}
	var snapshot := state.export_state()
	if not SaveStore.valid_data(snapshot):
		return {"ok": false, "error": "INVALID STATION SAVE DATA"}
	# Do not create a file we already know cannot be restored.
	var candidate := StationState.new(null, true, _save_manifest)
	var problem := candidate.restore_candidate(snapshot)
	if not problem.is_empty():
		return {"ok": false, "error": problem}
	var destination := store if store != null else SaveStore.new()
	return destination.write_slot(slot, SaveStore.envelope(save_scenario_id(), state.elapsed_seconds(), snapshot), overwrite, expected_identity)

func load_game(slot: int, store: SaveStore = null, expected_identity: Variant = null) -> Dictionary:
	if not _config_paused:
		return {"ok": false, "error": "PAUSE IN CONFIG BEFORE LOADING"}
	if _logistics_debug_original != null or state.actual_orbits == null:
		return {"ok": false, "error": "TEST SCENARIO CANNOT LOAD GAMEPLAY FILES"}
	var source := store if store != null else SaveStore.new()
	var result := source.read_slot(slot, expected_identity)
	if not result.ok:
		return result
	var data: Dictionary = result.data
	if data.scenario_id != save_scenario_id():
		return {"ok": false, "error": "INCOMPATIBLE SCENARIO"}
	var candidate := StationState.new(null, true, _save_manifest)
	var problem := candidate.restore_candidate(data.state)
	if not problem.is_empty():
		return {"ok": false, "error": problem}
	if candidate.elapsed_seconds() != data.playable_seconds:
		return {"ok": false, "error": "INCONSISTENT SAVE METADATA"}
	state = candidate
	# CONFIG stays paused; the current session speed and preferences are
	# application choices, not authoritative simulation data.
	_publish_readings()
	return {"ok": true, "recovered": result.recovered}

# Operator-facing boundary: only installed-equipment operations are exposed.
# Scenario/health/resource setters are deliberately not reachable here.
func electrical_command(action: String, target: String, value: Variant = null) -> Dictionary:
	var model = state.electrical
	var accepted := false
	var reason := "INVALID COMMAND OR TARGET"
	match action:
		"start", "stop":
			accepted = model.set_generator_running(target, action == "start")
			reason = "GENERATOR UNAVAILABLE / STARTUP SUPPLY OR INTERLOCK"
		"open", "close":
			if target == "BT-01":
				accepted = model.set_tie_closed(action == "close")
			else:
				accepted = model.set_connected(target, action == "close")
			reason = "CONTACT UNAVAILABLE OR UNKNOWN"
		"bus_a", "bus_b":
			accepted = model.set_feeder_bus(target, "A" if action == "bus_a" else "B")
			reason = "FEEDER MUST BE ISOLATED / VALID TARGET REQUIRED"
		"reorder_feeder", "reorder_consumer":
			if value is String:
				accepted = model.reorder_priority(target, value, action == "reorder_feeder")
			reason = "INVALID PRIORITY DROP"
		"move_feeder", "move_consumer":
			if value is int:
				accepted = model.move_priority(target, value, action == "move_feeder")
			reason = "INVALID PRIORITY MOVE OR ORDER BOUNDARY"
		"local_aux_route":
			if value is String:
				accepted = model.set_local_aux_route(target, value)
			reason = "INVALID AUXILIARY CHARGING ROUTE"
		"aux_mode", "aux_output_a", "aux_output_b", "aux_charge_feed", "aux_auto_seconds":
			if target == "AUX-01":
				accepted = model.set_auxiliary_setting(action, value)
			reason = "INVALID AUXILIARY CONFIGURATION"
		"reorder_source":
			if value is String:
				accepted = model.reorder_source(target, value)
			reason = "INVALID SOURCE DROP"
		"move_source":
			if value is int:
				accepted = model.move_source(target, value)
			reason = "INVALID SOURCE OR ORDER BOUNDARY"
		"output_limit_kw", "charge_limit_kw", "discharge_limit_kw", "reserve_pct", "target_pct", "geo_charge", "diesel_charge":
			accepted = model.set_power_setting(target, action, value)
			reason = "INVALID EQUIPMENT OR POLICY LIMIT"
		"feeder_priority":
			if value is int:
				accepted = model.set_feeder_priority(target, value)
			reason = "INVALID FEEDER OR PRIORITY"
		"consumer_priority":
			if value is int:
				accepted = model.set_consumer_priority(target, value)
			reason = "INVALID CONSUMER OR PRIORITY"
		"assign_consumer":
			if value is String:
				accepted = model.assign_consumer(target, value)
			reason = "INVALID CONSUMER OR FEEDER"
		"solar_a", "solar_b", "solar_off":
			if target == "PV-CTRL":
				var destination := "BAT-A" if action == "solar_a" else ("BAT-B" if action == "solar_b" else "")
				accepted = model.set_solar_target(destination)
			reason = "INVALID CHARGE CONTROLLER OR DESTINATION"
	if accepted:
		state.refresh_communications_power()
		_publish_readings()
	var message := "%s / %s / %s" % [target, action.to_upper(), "ACCEPTED" if accepted else "REJECTED: " + reason]
	var contact_target := model.contact_target_for_parent(target)
	if accepted and action in ["open", "close"] and model.contact_position_mismatch(contact_target):
		return {"accepted": true, "message": "%s / %s / POSITION MISMATCH" % [target, action.to_upper()], "position_mismatch": true}
	return {"accepted": accepted, "message": message}

# Targeted equipment servicing is separate from fleet recovery commands.
# Revalidate the observed authorization against current solved allocation.
# A rejected request never publishes or changes owner state.
func equipment_service_command(kind: String, target: String, expected_job_id: int = 0) -> Dictionary:
	if _config_paused:
		return {"accepted": false, "message": "REJECTED: CONFIG PAUSED"}
	if kind == "CANCEL":
		var availability := state.repair_cancellation_availability(target)
		if expected_job_id <= 0 or availability.get("job_id", 0) != expected_job_id or not availability.get("available", false) or not state.cancel_repair_job(expected_job_id):
			return {"accepted": false, "message": "CANCEL / JOB NO LONGER ELIGIBLE"}
		state.refresh_communications_power()
		_publish_readings()
		return {"accepted": true, "message": "CANCEL / AUTHORIZATION WITHDRAWN"}
	if kind == "EMERGENCY" and target != Warehouse.REPLACEMENT_TARGET:
		return {"accepted": false, "message": "EMERGENCY / LOGISTICS RECOVERY ONLY"}
	if target == Warehouse.REPLACEMENT_TARGET and (kind == "EMERGENCY" or (kind == Logistics.REPAIR and not state.warehouse.replacement_requirement().is_empty())):
		var emergency_requested := kind == "EMERGENCY"
		var label := "EMERGENCY" if emergency_requested else "HND-01 / REPAIR"
		var available := state.handler_material_availability(emergency_requested)
		if not available.available:
			return {"accepted": false, "message": label + " / " + String(available.reason)}
		var emergency := state.request_handler_material(emergency_requested)
		if emergency.is_empty():
			return {"accepted": false, "message": label + (" / DISPATCH UNAVAILABLE" if emergency_requested else " / AUTHORIZATION UNAVAILABLE")}
		state.refresh_communications_power()
		_publish_readings()
		if emergency_requested:
			return {"accepted": true, "message": "EMERGENCY " + String(emergency.supply_source) + " / " + String(emergency.drone), "order": emergency.order, "drone": emergency.drone, "supply_source": emergency.supply_source, "job_id": emergency.job_id}
		return {"accepted": true, "message": "HND-01 / MATERIAL ORDER AUTHORIZED", "job_id": emergency.job_id}
	if kind == Logistics.REPAIR and target in StationState.Electrical.CONTACT_TARGETS:
		var planned := state.contact_repair_order_availability(target)
		if not planned.available or not state.request_contact_repair_order(target):
			return {"accepted": false, "message": "%s / REPAIR / REJECTED: %s" % [target, planned.reason]}
		state.refresh_communications_power()
		_publish_readings()
		return {"accepted": true, "message": target + " / MATERIAL ORDER AUTHORIZED", "job_id": state.repair_jobs.job_for(target).get("id", 0)}
	var allocation := state.logistics_allocation()
	var now := state.scenario_seconds()
	var authorization := state.equipment_service_authorization
	var availability := state.logistics.service_availability(kind, target, now, allocation, authorization)
	if not availability.available:
		return {"accepted": false, "message": "%s / %s / REJECTED: %s" % [target, kind, availability.reason]}
	var assigned := state.logistics.request_service(kind, target, now, allocation, authorization)
	if assigned.is_empty():
		return {"accepted": false, "message": "%s / %s / REJECTED: DISPATCH UNAVAILABLE" % [target, kind]}
	state.refresh_communications_power()
	_publish_readings()
	return {"accepted": true, "message": "%s / %s / ASSIGNED %s" % [target, kind, assigned.drone], "order": assigned.order, "drone": assigned.drone}

# Service commands require an observed eligible disabled unit or vacant slot.
# Reject stale targets or unavailable supply without mutation/publication.
# Abandonment additionally requires confirmation.
func logistics_command(action: String, target: String, confirmed: bool = false) -> Dictionary:
	var accepted := false
	if not _config_paused:
		var allocation := state.logistics_allocation()
		if action == "build":
			accepted = state.logistics.request_build(target, allocation)
		elif action in state.logistics.recovery_actions(target, allocation):
			match action:
				"retrieve":
					accepted = not state.logistics.request_retrieval(target, state.scenario_seconds(), allocation).is_empty()
				"abandon":
					accepted = state.logistics.abandon_drone(target, confirmed, allocation)
	if accepted:
		state.refresh_communications_power()
		_publish_readings()
	return {"accepted": accepted, "message": "%s / %s / %s" % [target, action.to_upper(), "ACCEPTED" if accepted else "REJECTED"]}

# Local enable intent is independent from electrical feeder configuration.
# No material injection, fault setters or unimplemented maintenance commands.
func warehouse_command(action: String, target: String) -> Dictionary:
	var accepted := false
	if not _config_paused and action in ["enable", "disable"] and (target in Warehouse.Inventory.HANDLERS or target in Warehouse.DOCKS):
		accepted = state.warehouse.set_enabled(target, action == "enable")
	if accepted:
		state.refresh_communications_power()
		_publish_readings()
	return {"accepted": accepted, "message": "%s / %s / %s" % [target, action.to_upper(), "ACCEPTED" if accepted else "REJECTED"]}

# Reclamation commands express operator intent only; no scenario injection.
func reclamation_command(action: String, target: String, value: String = "") -> Dictionary:
	var accepted := false
	if not _config_paused:
		if action in ["enable", "disable"] and target in Reclamation.IDS:
			accepted = state.reclamation.set_enabled(target, action == "enable")
		elif action == "policy" and target in ["PRC", "FAB"]:
			var pair := 0 if target == "PRC" else 1
			var allocation := state.reclamation_allocation()
			# Policy configuration requires a reporting controller in the pair.
			for i in range(pair * 2, pair * 2 + 2):
				var id: String = Reclamation.LINES[i]
				var demand := state.reclamation.requested_kw(id)
				if demand > 0.0 and float(allocation[id]) + Reclamation.EPS >= demand:
					accepted = state.reclamation.set_policy(pair, value)
					break
	if accepted:
		state.refresh_communications_power()
		_publish_readings()
	return {"accepted": accepted, "message": "%s / %s / %s" % [target, action.to_upper(), "ACCEPTED" if accepted else "REJECTED"]}

# Installed communications controls. Scenario component health is not exposed.
func communications_command(action: String, target: String) -> Dictionary:
	var model = state.communications
	var accepted := false
	match action:
		"start":
			accepted = model.request_start(target)
		"stop":
			accepted = model.request_stop(target)
		"post":
			accepted = model.request_post(target)
		"restart_auto", "restart_manual":
			accepted = model.set_auto_restart(target, action == "restart_auto")
	if accepted:
		state.refresh_communications_power()
		_publish_readings()
	var message := "%s / %s / %s" % [target, action.to_upper(), "ACCEPTED" if accepted else "REJECTED: INVALID STATE OR COMMAND"]
	return {"accepted": accepted, "message": message}

# Installed HF controls. Remote/path scenario setters are not exposed.
func hf_command(action: String, value: String = "") -> Dictionary:
	return terrestrial_command("HF-01", action, value)

func terrestrial_command(id: String, action: String, value: String = "") -> Dictionary:
	var model = state.terrestrial_radio(id)
	if model == null:
		return {"accepted": false, "message": "TERRESTRIAL RADIO UNAVAILABLE"}
	var accepted := false
	match action:
		"channel":
			accepted = model.configure_channel(value)
		"rack":
			accepted = model.configure_rack(value)
		"connect":
			accepted = model.request_connect()
		"disconnect":
			accepted = model.request_disconnect() or state.network.has_connection_intent(id)
		"query":
			accepted = model.request_status()
	if accepted:
		if action == "disconnect":
			state.network.invalidate_connection_uplink(id)
		state.refresh_communications_power()
		_publish_readings()
	return {"accepted": accepted, "message": "%s / %s / %s" % [id, action.to_upper(),
		"ACCEPTED" if accepted else "REJECTED: INVALID STATE OR CONFIGURATION"]}

# Dish and independently supplied heater controls; scenario setters are private to model callers.
func satellite_command(action: String, target: String, value: String = "") -> Dictionary:
	var accepted := false
	match action:
		"target":
			accepted = state.satellites.select_target(target, value)
		"track", "hold":
			accepted = state.satellites.set_tracking(target, action == "track")
		"heater":
			accepted = state.satellites.set_heater(target, value)
		"mode":
			accepted = state.satellites.set_mode(target, value)
		"tx":
			accepted = state.satellites.set_long_range_tx(target, value)
	if accepted:
		state.refresh_communications_power()
		_publish_readings()
	return {"accepted": accepted, "message": "%s / %s / %s" % [target, action.to_upper(),
		"ACCEPTED" if accepted else "REJECTED: INVALID STATE OR CONFIGURATION"]}

# Satellite data commands use observed local readiness and reserved rack state.
func satellite_data_command(action: String, target: String, value: String = "") -> Dictionary:
	var model = state.satellites.operator_data_session(target)
	var accepted := false
	if model != null:
		match action:
			"rack":
				accepted = model.configure_rack(value)
			"connect":
				accepted = model.connect_session()
			"disconnect":
				accepted = model.disconnect_session() or state.network.has_connection_intent("SAT-LR" if state.satellites.long_range_active() else target)
			"upload":
				# Actual observed local equipment register, not latent scenario truth.
				var record := {"station": StationState.STATION_NAME, "issued_at": state.scenario_seconds(),
					"equipment": state.communications.readings()}
				accepted = model.request_upload(JSON.stringify(record).to_utf8_buffer(), state.scenario_seconds())
	if accepted:
		if action == "disconnect":
			state.network.invalidate_connection_uplink("SAT-LR" if state.satellites.long_range_active() else target)
		state.refresh_communications_power()
		_publish_readings()
	return {"accepted": accepted, "message": "%s / %s / %s" % [target, action.to_upper(),
		"ACCEPTED" if accepted else "REJECTED: INVALID STATE OR CONFIGURATION"]}

func network_command(action: String, target: String, _value: String = "") -> Dictionary:
	var accepted := false
	match action:
		"verify":
			accepted = state.network.request_verify(target)
		"query":
			accepted = state.network.request_status(target)
	if accepted:
		state.refresh_communications_power()
		_publish_readings()
	var reason: String = "" if accepted else state.network.service_rejection(action, target)
	return {"accepted": accepted, "message": "%s / %s / %s" % [target, action.to_upper(),
		"ACCEPTED" if accepted else "REJECTED: " + (reason if not reason.is_empty() else "STATE CHANGED")]}

# Presentation only. The session owns staged identity and actual admission.
func weather_upload_preview(target: String) -> Dictionary:
	if _config_paused:
		return {}
	var ram := state.archive.upload_ram(state.scenario_seconds())
	if ram.get("id","") != WeatherPackage.ID or not ram.get("staged",false):
		return {}
	return state.network.weather_upload_preview(target)

func confirm_weather_upload(preview: Dictionary) -> Dictionary:
	var target: String = preview.get("target","")
	if preview.is_empty() or preview != weather_upload_preview(target):
		return {"accepted":false,"message":target+" / UPLOAD REJECTED: PACKAGE OR ROUTE CHANGED"}
	return remote_command("upload",target,preview.package)

# Exact operator intent from the remote instrument. Requests may
# acquire only reported services/descriptors. Held resume/cancel actions
# must still identify the same retained node, revision and job.
func remote_command(action: String, target: String, content: String = "", job_id: int = 0) -> Dictionary:
	var accepted := false
	var id := 0
	var reason := "INVALID REMOTE COMMAND"
	match action:
		"upload":
			var ram := state.archive.upload_ram(state.scenario_seconds())
			reason = "NO MATCHING STAGED PACKAGE"
			if _config_paused:
				reason = "STATION PAUSED"
			elif job_id == 0 and content == WeatherPackage.ID and ram.get("id","") == content and ram.get("staged",false):
				var request := state.network.request_remote("UPLOAD", target, content)
				id = request.id
				reason = request.reason
				accepted = id > 0
		"discover", "index", "download":
			if job_id == 0:
				if action == "download" and state.archive.contains(content):
					reason = "REVISION ALREADY POSSESSED"
				else:
					var request := state.network.request_remote(action.to_upper(), target, content)
					id = request.id
					reason = request.reason
					accepted = id > 0
		"resume", "cancel":
			var job: Dictionary = state.network.remote_services.jobs.get(job_id, {})
			reason = "NO MATCHING RETAINED JOB"
			if not job.is_empty() and job.request.target == target and job.request.content == content:
				if action == "resume" and not state.archive.contains(content):
					accepted = state.network.resume_remote(job_id)
					reason = "NO VIABLE RESUME ROUTE OR JOB STATE CHANGED"
				elif action == "cancel":
					accepted = state.network.cancel_remote(job_id)
					reason = "JOB CANNOT BE CANCELED"
				id = job_id if accepted else 0
	if accepted:
		state.refresh_communications_power()
		_publish_readings()
	return {"accepted": accepted, "job_id": id, "message": "%s / %s / %s" % [target, action.to_upper(), "ACCEPTED" if accepted else "REJECTED: " + reason]}

# Validated NETWORK command boundary used by the graphical instrument.
func network_chain_submit(preview: Dictionary) -> Dictionary:
	var id := state.submit_network_chain(preview)
	if id > 0:
		state.refresh_communications_power()
		_publish_readings()
	var binding: Dictionary = preview.get("binding", {}) if preview.get("binding") is Dictionary else {}
	var path: Dictionary = preview.get("path", {}) if preview.get("path") is Dictionary else {}
	var nodes: Array = path.get("nodes", []) if path.get("nodes") is Array else []
	var target: String = str(nodes[-1]) if not nodes.is_empty() else "UNKNOWN"
	var action: String = str(preview.get("desired", "COMMAND"))
	if action == "ENABLED":
		action = "CONNECT"
	elif action == "DISABLED":
		action = "DISCONNECT"
	var reason: String = "" if id > 0 else state.network_chain_rejection(preview)
	return {"accepted": id > 0, "chain_id": id, "message": "%s > %s / %s / %s" % [binding.get("uplink", "?"), target, action,
		"ACCEPTED / CHECK ACTIVITY" if id > 0 else "REJECTED: " + (reason if not reason.is_empty() else "STATE CHANGED DURING SUBMISSION")]}

func network_chain_cancel(uplink: String, id: int) -> Dictionary:
	var accepted: bool = state.network.cancel_connection_chain(uplink, id)
	if accepted:
		state.refresh_communications_power()
		_publish_readings()
	return {"accepted": accepted, "message": "%s / CANCEL OP / %s" % [uplink, "ACCEPTED" if accepted else "REJECTED: NO MATCHING ACTIVE CHAIN"]}

func network_bridge_command(key: String, remove: bool) -> Dictionary:
	var accepted := state.network.change_local_bridge(key, remove)
	if accepted:
		state.refresh_communications_power()
		_publish_readings()
	return {"accepted": accepted, "message": "NETWORK / LOCAL BRIDGE %s / %s" % ["REMOVE" if remove else "DISCONNECT", "ACCEPTED" if accepted else "REJECTED"]}
