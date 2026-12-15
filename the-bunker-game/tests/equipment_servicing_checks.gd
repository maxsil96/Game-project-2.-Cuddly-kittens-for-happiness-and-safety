extends RefCounted
## First production target: actual station power, time, work, evidence and restore.
const State = preload("res://simulation/station_state.gd")
const Session = preload("res://simulation/station_session.gd")
const Logistics = preload("res://simulation/logistics/logistics_system.gd")
const Electrical = preload("res://simulation/electrical/electrical_system.gd")
const Fixture = preload("res://tests/orbital_timing_fixture.gd")

static func _bay_outage(state: State, bay: String, offline: bool) -> void:
	if offline:
		assert(state.electrical.set_connected("FDR-02", false))
	assert(state.electrical.assign_consumer(bay, "FDR-02" if offline else Logistics.DEFAULT_FEEDER))
	state.refresh_communications_power()

static func _tie_alert(state: State) -> Dictionary:
	for item in state.alerts.readings():
		if item.key == "electrical/BT-01/CONTACT_FAULT":
			return item
	return {}

static func run(check: Callable) -> void:
	var session := Session.new(Fixture.new())
	var state := session.state
	var start := state.scenario_seconds()
	var reading := state.equipment_service_reading("BT-01")
	check.call(start == State.SCENARIO_START_SECONDS and reading.inspection.last.is_empty() and state.routine_service_targets().size() == 20 and reading.inspection.due_at == start + ceili(120.0 / 20.0) and reading.inspection.overdue_seconds == 0, "Equipment service begins with anchored due time and no fictional history")
	check.call(reading.actions.INSPECT.available and not reading.actions.REPAIR.available and state.equipment_service_reading("BAT-A").is_empty(), "Installed tie has supported service operations; unsupported battery does not")
	var publications := [0]
	session.readings_changed.connect(func() -> void: publications[0] += 1)
	session.set_config_paused(true)
	check.call(session.debug_weld_tie(), "Equipment service debug weld fixture")
	check.call(_tie_alert(state).is_empty(), "Hidden physical weld never raises an alert")
	session.set_config_paused(false)
	var before := state.export_state()
	var count: int = publications[0]
	check.call(not session.equipment_service_command(Logistics.REPAIR, "BT-01").accepted and state.export_state() == before and publications[0] == count, "Latent weld cannot authorize repair")
	check.call(session.electrical_command("open", "BT-01").get("position_mismatch", false), "Equipment service actual OPEN symptom")
	check.call(_tie_alert(state).get("caption") == "BT-01 POSITION MISMATCH" and _tie_alert(state).get("raised_at") == start and not _tie_alert(state).get("description", "").contains("reports a welded contact"), "Position alert exposes symptom only at command boundary")
	check.call(not session.equipment_service_command(Logistics.REPAIR, "BT-01").accepted, "Position symptom alone does not establish physical diagnosis")
	count = publications[0]
	var request := session.equipment_service_command(Logistics.INSPECT, "BT-01")
	check.call(request.accepted and publications[0] == count + 1 and state.scenario_seconds() == start, "Inspection dispatch publishes once without advancing")
	if not request.accepted:
		session.free()
		return
	before = state.export_state()
	count = publications[0]
	check.call(not session.equipment_service_command(Logistics.INSPECT, "BT-01").accepted and state.export_state() == before and publications[0] == count, "Duplicate inspection rejected atomically")
	_bay_outage(state, Logistics.INSPECTION_BAY, true)
	session.advance(39.0)
	check.call(state.electrical.service_evidence("BT-01").last.is_empty() and state.equipment_service_reading("BT-01").missions.is_empty(), "Inspection outage conceals live mission; no early diagnosis")
	check.call(state.equipment_service_reading("BT-01").actions.REPAIR.reason == "TARGET STATUS UNCONFIRMED", "Cross-bay availability does not disclose an offline assignment")
	var saved := state.export_state()
	var copy := State.new(Fixture.new())
	var problem := copy.restore_candidate(saved)
	check.call(problem.is_empty() and copy.export_state() == saved, "Restore production inspection before acquisition: " + problem)
	session.advance(1.0)
	if problem.is_empty():
		copy.advance(1.0)
		check.call(copy.export_state() == state.export_state(), "Restored inspection completes same work once")
	check.call(state.electrical.service_evidence("BT-01").last.is_empty() and state.export_state().logistics.rota.pending.size() == 1, "Acquired weld evidence not received through unavailable bay")
	check.call(state.equipment_service_reading("BT-01").actions.REPAIR == {"available": false, "reason": "TARGET STATUS UNCONFIRMED"}, "Hidden work completion leaves cross-bay authorization unchanged")
	saved = state.export_state()
	copy = State.new(Fixture.new())
	problem = copy.restore_candidate(saved)
	check.call(problem.is_empty() and copy.export_state() == saved, "Restore pending inspection evidence: " + problem)
	var missing := saved.duplicate(true)
	missing.logistics.pending_services.clear()
	check.call(State.new(Fixture.new()).restore_candidate(missing) == "INCONSISTENT EQUIPMENT SERVICE EVIDENCE", "Reject returning inspector with missing pending outcome")
	_bay_outage(state, Logistics.INSPECTION_BAY, false)
	session.advance(1.0)
	reading = state.equipment_service_reading("BT-01")
	check.call(reading.inspection.last == {"acquired_at": start + 40, "finding": Electrical.TIE_WELD_FINDING, "occurrence": 1} and reading.outcomes.INSPECT.completed_at == start + 40, "Receipt preserves original inspection work time")
	check.call(_tie_alert(state).get("raised_at") == start and _tie_alert(state).get("description", "").contains("reports a welded contact"), "Received diagnosis enriches the existing alert instead of raising a duplicate")
	if problem.is_empty():
		_bay_outage(copy, Logistics.INSPECTION_BAY, false)
		copy.advance(1.0)
		check.call(copy.export_state() == state.export_state(), "Pending inspection receipt restores deterministically")
	check.call(state.logistics.drone_docked_state(request.drone) == "RETURNING" and state.equipment_service_reading("BT-01").actions.REPAIR.available, "Received diagnosis enables repair during inspector return")
	var diagnosed := state.export_state()
	check.call(not state.equipment_service_reading("BT-01").actions.has("EMERGENCY") and not session.equipment_service_command("EMERGENCY", "BT-01").accepted and state.export_state() == diagnosed, "Electrical emergency extraction prohibited even with actionable diagnosis")
	# Power the real material path; no repair drone is reserved during fulfillment.
	check.call(state.electrical.set_generator_running_for_scenario("GT-03", true) and state.electrical.set_connected("GT-03", true) and state.electrical.set_feeder_priority("FDR-03", 1), "Supply material fulfillment")
	state.refresh_communications_power()
	request = session.equipment_service_command(Logistics.REPAIR, "BT-01")
	check.call(request.accepted and not request.has("drone") and state.material_order.is_repair_order() and state.material_status_for("BT-01") != State.MaterialOrder.CARRIED, "Received weld authorizes material order without drone")
	if not request.accepted:
		session.free()
		return
	var duplicate_order := state.export_state()
	check.call(not session.equipment_service_command(Logistics.REPAIR, "BT-01").accepted and state.export_state() == duplicate_order, "Duplicate material repair order rejected atomically")
	for second in range(120):
		if state.material_status_for("BT-01") == State.MaterialOrder.CARRIED:
			break
		session.advance(1.0)
	check.call(state.material_status_for("BT-01") == State.MaterialOrder.CARRIED, "Fully staged material dispatches eligible repair drone")
	if state.material_status_for("BT-01") != State.MaterialOrder.CARRIED:
		session.free()
		return
	var repair_started_at := state.scenario_seconds()
	# Restore the original generation configuration before testing the tie
	# topology and elapsed-interval energy with a real B-side load.
	check.call(state.electrical.set_connected("GT-03", false) and state.electrical.set_generator_running_for_scenario("GT-03", false), "Restore original generating configuration")
	state.refresh_communications_power()
	check.call(session.electrical_command("assign_consumer", "RESIDUAL", "FDR-04").accepted and session.electrical_command("aux_mode", "AUX-01", "STANDBY").accepted, "Set up meaningful tie transfer for repair")
	check.call(state.electrical.readings().tie.power_kw > 1.0 and state.electrical.consumer_delivered_kw("RESIDUAL") > 1.0, "Welded tie actually supplies bus B")
	var overlap := state.export_state()
	var cargo: Dictionary = overlap.material_assignments["BT-01"]
	var overlap_copy := State.new(Fixture.new())
	var overlap_problem := overlap_copy.restore_candidate(overlap)
	check.call(overlap_problem.is_empty() and overlap_copy.export_state() == overlap and overlap.logistics.missions[cargo.drone].order == cargo.service_order, "Restore repair and exact assigned material custody: " + overlap_problem)
	var invalid_overlap := overlap.duplicate(true)
	invalid_overlap.material_assignments["BT-01"].service_order += 1
	check.call(State.new(Fixture.new()).restore_candidate(invalid_overlap) == "INCONSISTENT REPAIR MATERIAL MISSION", "Restore rejects wrong material mission identity")
	invalid_overlap = overlap.duplicate(true)
	invalid_overlap.material_assignments.erase("BT-01")
	check.call(State.new(Fixture.new()).restore_candidate(invalid_overlap) == "INCONSISTENT REPAIR JOB AUTHORIZATION", "Restore rejects active repair without supplies")
	_check_repair_partitions(check, overlap)
	_check_recovered_contact(check, overlap)
	_bay_outage(state, Logistics.REPAIR_BAY, true)
	session.advance(39.0)
	check.call(state.electrical.acquire_service_finding("BT-01", state.scenario_seconds()) == Electrical.TIE_WELD_FINDING, "Repair has not physically completed early")
	saved = state.export_state()
	copy = State.new(Fixture.new())
	problem = copy.restore_candidate(saved)
	check.call(problem.is_empty(), "Restore production repair before completion: " + problem)
	var served_before: float = state.electrical.readings().served_kw
	check.call(state.electrical.consumer_delivered_kw("RESIDUAL") > 1.0, "Bus B load remains served in the final pre-repair forecast")
	session.advance(1.0)
	var repaired_forecast: Dictionary = state.electrical.readings()
	check.call(is_zero_approx(state.electrical.consumer_delivered_kw("RESIDUAL")) and is_equal_approx(repaired_forecast.last_interval.served_kwh * 3600.0, served_before), "Repair isolates B only for the next interval; elapsed energy uses prior allocation")
	check.call(state.electrical.acquire_service_finding("BT-01", state.scenario_seconds()) == Electrical.TIE_CLEAR_FINDING and not state.electrical.readings().tie.closed and not state.electrical.tie_position_mismatch() and is_zero_approx(state.electrical.readings().tie.power_kw), "Physical repair follows outstanding OPEN at work boundary and reconciles topology")
	check.call(not state.electrical.service_evidence("BT-01").outcomes.has("REPAIR") and state.equipment_service_reading("BT-01").missions.is_empty(), "Repair outcome and live mission remain unreported during bay outage")
	check.call(state.material_status_for("BT-01") == State.MaterialOrder.CONSUMED and state.material_for_target("BT-01").return_claim().is_empty(), "Successful physical work consumes supplies before outcome receipt")
	check.call(state.export_state().recovered_contacts["BT-01"].phase == State.RECOVERED_DRONE and not state.logistics_material_reading().has("recovered"), "Recovered cargo exists physically before outcome receipt but is not revealed")
	check.call(state.reclamation_drone_return_reading() == {"reporting": false}, "Reclamation return observation hides unreported cargo during bay outage")
	var material_reading := state.logistics_material_reading()
	if material_reading.has("lanes"):
		check.call(material_reading.order.is_empty() and material_reading.lanes.inbound.phase == "IDLE" and material_reading.lanes["return"].phase == "IDLE", "Assigned repair never substitutes for empty physical material lanes")
		check.call(material_reading.assignments.any(func(record: Dictionary) -> bool: return record.get("target") == "BT-01" and record.get("phase") == "REPAIR DISPATCHED"), "Independent material assignment does not reveal unreceived repair result")
	check.call(not _tie_alert(state).is_empty() and state.electrical.tie_service_condition() == "WELD REPORTED", "Unreported repair does not clear historical unresolved diagnosis")
	if problem.is_empty():
		copy.advance(1.0)
		check.call(copy.export_state() == state.export_state(), "Restored repair completes once at same boundary")
	saved = state.export_state()
	copy = State.new(Fixture.new())
	problem = copy.restore_candidate(saved)
	check.call(problem.is_empty(), "Restore physically repaired tie with pending outcome: " + problem)
	missing = saved.duplicate(true)
	missing.logistics.pending_services.clear()
	check.call(State.new(Fixture.new()).restore_candidate(missing) == "INCONSISTENT EQUIPMENT SERVICE EVIDENCE", "Reject returning repair drone with lost pending outcome")
	_bay_outage(state, Logistics.REPAIR_BAY, false)
	session.advance(1.0)
	reading = state.equipment_service_reading("BT-01")
	check.call(reading.outcomes.REPAIR.success and reading.outcomes.REPAIR.completed_at == repair_started_at + Logistics.DISPATCH_SECONDS + Logistics.SERVICE_SECONDS and state.material_for_target("BT-01") == null and not reading.actions.REPAIR.available, "Received repair outcome preserves work time and blocks obsolete repair authorization")
	if problem.is_empty():
		_bay_outage(copy, Logistics.REPAIR_BAY, false)
		copy.advance(1.0)
		check.call(copy.export_state() == state.export_state(), "Pending repair outcome restores without repeating work")
	check.call(_tie_alert(state).is_empty() and not state.electrical.tie_position_mismatch(), "Repair receipt resolves remaining historical caution without operator retry")
	missing = state.export_state()
	missing.electrical.contact_evidence["BT-01"].outcomes.erase("REPAIR")
	check.call(State.new(Fixture.new()).restore_candidate(missing) == "INCONSISTENT EQUIPMENT SERVICE EVIDENCE", "Reject returning repair drone with lost received outcome")
	check.call(session.electrical_command("close", "BT-01").accepted and state.electrical.readings().tie.closed, "Repaired contact responds to next CLOSE")
	var invalid := state.export_state()
	invalid.electrical.contact_evidence["BT-01"].last = {}
	check.call(State.new(Fixture.new()).restore_candidate(invalid) == "INCONSISTENT EQUIPMENT SERVICE EVIDENCE", "Reject owner/roster receipt disagreement")
	session.free()

	_check_failed_material_repair(check)
	_check_parallel_contacts(check)
	_check_expanded_contacts(check)
	_check_emergency_repair(check)

	# Routine coverage does not require opening the contact or a manual request.
	var routine := State.new(Fixture.new())
	check.call(routine.electrical.weld_tie_for_scenario(true), "Routine latent fault fixture")
	routine.refresh_communications_power()
	routine.advance(300.0)
	var report: Dictionary = routine.electrical.service_evidence("BT-01").last
	check.call(report.get("finding") == Electrical.TIE_WELD_FINDING and report.get("acquired_at", 0) > start and not routine.electrical.tie_position_mismatch(), "Routine inspection discovers otherwise latent weld")
	check.call(_tie_alert(routine).get("caption") == "BT-01 WELD REPORTED" and _tie_alert(routine).get("raised_at") > start, "Routine received finding alone raises the first observed contact caution")
	_bay_outage(routine, Logistics.INSPECTION_BAY, true)
	check.call(_tie_alert(routine).get("caption") == "BT-01 WELD REPORTED" and routine.equipment_service_reading("BT-01").inspection.last == report, "Inspection reporting outage retains unresolved received diagnosis and history")

	# A simultaneous clear inspection is acquired after repair work; its
	# timestamp is not sufficient grounds to discard valid verification.
	var owner := Electrical.new()
	check.call(owner.weld_tie_for_scenario(true), "Same-boundary weld fixture")
	check.call(owner.receive_service_inspection({"target": "BT-01", "acquired_at": start + 40, "finding": Electrical.TIE_WELD_FINDING, "occurrence": 1}), "Receive original weld diagnosis")
	check.call(owner.complete_service_repair("BT-01", start + 110), "Same-boundary physical repair")
	check.call(owner.receive_service_inspection({"target": "BT-01", "acquired_at": start + 110, "finding": owner.acquire_service_finding("BT-01", start + 110), "occurrence": 0}), "Acquire and receive clear finding after physical work")
	check.call(owner.receive_service_outcome({"order": 1, "kind": Logistics.REPAIR, "target": "BT-01", "drone": "RD-01", "completed_at": start + 110, "success": true}) and owner.tie_service_condition() == "NO WELD REPORTED", "Equal-time post-repair finding remains valid verification")

# Start every partition from the same real, overlapping production mission
# snapshot. Compare physical state, receipts, history and next allocation.
static func _check_parallel_contacts(check: Callable) -> void:
	var session := Session.new(Fixture.new())
	var state := session.state
	var tie := Electrical.TIE_SERVICE_TARGET
	var pv := Electrical.PV01_CONTACT_TARGET
	check.call(state.electrical.weld_tie_for_scenario(true) and state.electrical.weld_contact_for_scenario(pv), "Parallel contact fixture creates independent welds")
	check.call(state.electrical.set_generator_running_for_scenario("GT-03", true) and state.electrical.set_connected("GT-03", true) and state.electrical.set_feeder_priority("FDR-03", 1), "Parallel contact fixture supplies ordinary logistics")
	state.refresh_communications_power()
	check.call(not session.equipment_service_command(Logistics.REPAIR, pv).accepted, "Latent PV weld cannot authorize repair")
	var first := session.equipment_service_command(Logistics.INSPECT, tie)
	var second := session.equipment_service_command(Logistics.INSPECT, pv)
	check.call(first.accepted and second.accepted, "Both contact targets support independent targeted inspections")
	if not first.accepted or not second.accepted:
		session.free()
		return
	state.advance(40.0)
	check.call(state.equipment_service_reading(pv).inspection.last.get("finding") == Electrical.TIE_WELD_FINDING and state.equipment_service_reading(pv).actions.REPAIR.available, "Received PV diagnosis enables ordinary repair")
	check.call(not session.equipment_service_command("EMERGENCY", pv).accepted, "Electrical contact cannot request protected logistics supply")
	check.call(state.electrical.set_tie_closed(false) and state.electrical.set_connected("PV-01", false), "Both welded contacts accept outstanding OPEN")
	check.call(state.warehouse.set_accessible_for_scenario(Electrical.TIE_REPAIR_CATEGORY, false), "Queue both contacts behind unavailable electrical rack")
	state.refresh_communications_power()
	first = session.equipment_service_command(Logistics.REPAIR, tie)
	second = session.equipment_service_command(Logistics.REPAIR, pv)
	check.call(first.accepted and second.accepted and not state.material_order.has_order(), "Both contact replacements independently authorized without early stock reservation")
	if not first.accepted or not second.accepted:
		session.free()
		return
	check.call(state.warehouse.set_accessible_for_scenario(Electrical.TIE_REPAIR_CATEGORY, true), "Restore shared electrical stock access")
	state.refresh_communications_power()
	var shipment := state.export_state().material_order.order as Dictionary
	check.call(shipment.get("manifest", []).size() == 2 and shipment.get("units") == 2 * Electrical.TIE_REPAIR_UNITS, "Same-category contact jobs share one physical shipment")
	var overlap := {}
	for i in range(240):
		if state.material_status_for(tie) == State.MaterialOrder.CARRIED and state.material_status_for(pv) == State.MaterialOrder.CARRIED:
			overlap = state.export_state()
			break
		state.advance(1.0)
	check.call(not overlap.is_empty(), "Both contact replacements hold independent material allocations concurrently")
	if overlap.is_empty():
		session.free()
		return
	var a: Dictionary = overlap.material_assignments[tie]
	var b: Dictionary = overlap.material_assignments[pv]
	check.call(a.drone != b.drone and a.service_order != b.service_order and a.serial != b.serial and a.shipment_serial == b.shipment_serial, "Parallel contact cargo and missions retain distinct identities")
	var copy := State.new(Fixture.new())
	var problem := copy.restore_candidate(overlap)
	check.call(problem.is_empty() and copy.export_state() == overlap, "Restore concurrent contact work: " + problem)
	var both_scrap := {}
	for i in range(100):
		var saved := state.export_state()
		if saved.recovered_contacts.get(tie, {}).get("phase") == State.RECOVERED_DRONE and saved.recovered_contacts.get(pv, {}).get("phase") == State.RECOVERED_DRONE:
			both_scrap = saved
			break
		state.advance(1.0)
		if problem.is_empty():
			copy.advance(1.0)
	check.call(not both_scrap.is_empty(), "Concurrent successful replacements retain independent removed components")
	if problem.is_empty():
		check.call(copy.export_state() == state.export_state(), "Concurrent contact work is deterministic after restore")
	check.call(state.electrical.contact_fault_occurrence(tie) == 0 and state.electrical.contact_fault_occurrence(pv) == 0 and not state.electrical.readings().panels[0].connected and not state.electrical.readings().tie.closed, "Each repair follows its own outstanding OPEN")
	if not both_scrap.is_empty():
		check.call(state.reclamation_drone_return_reading().get("rows", []).size() == 2, "Two actual reported scrap cargos")
		var bad := both_scrap.duplicate(true)
		bad.recovered_contacts[pv] = bad.recovered_contacts[tie].duplicate()
		check.call(not State.new(Fixture.new()).restore_candidate(bad).is_empty(), "Duplicate cross-target scrap identity rejected")
		bad = both_scrap.duplicate(true)
		bad.recovered_contacts.erase(pv)
		check.call(not State.new(Fixture.new()).restore_candidate(bad).is_empty(), "Missing PV removed-component custody rejected")
		var scrap_copy := State.new(Fixture.new())
		var scrap_problem := scrap_copy.restore_candidate(both_scrap)
		check.call(scrap_problem.is_empty() and scrap_copy.export_state() == both_scrap, "Restore two simultaneous recovered lots: " + scrap_problem)
		state.advance(70.0)
		if scrap_problem.is_empty():
			scrap_copy.advance(70.0)
			check.call(scrap_copy.export_state() == state.export_state(), "Independent scrap unloading is deterministic after restore")
		var final := state.export_state()
		for target in [tie, pv]:
			var record: Dictionary = final.recovered_contacts.get(target, {})
			check.call(record.get("phase") == State.RECOVERED_ACCEPTED and int(record.get("accepted", 0)) + int(record.get("diverted", 0)) == Electrical.TIE_RECOVERED_UNITS, "Exactly one damaged lot deposited / " + target)
	session.free()

# Exercise all newly installed target identities with real routine
# evidence, ordinary queue capacity and physical fulfillment. No forged
# diagnosis, direct cargo mutation, or expanded fleet is needed.
static func _check_expanded_contacts(check: Callable) -> void:
	var session := Session.new(Fixture.new())
	var state := session.state
	check.call(state.electrical.set_generator_running_for_scenario("GT-03", true) and state.electrical.set_connected("GT-03", true) and state.electrical.set_feeder_priority("FDR-03", 1), "Expanded service fixture supplies material handling")
	var targets: Array = Electrical.CONTACT_TARGETS.slice(2)
	for target in targets:
		check.call(state.electrical.weld_contact_for_scenario(target, true), "Independent installed contact weld / " + target)
	state.refresh_communications_power()
	for target in targets:
		check.call(not session.equipment_service_command(Logistics.REPAIR, target).accepted and state.equipment_service_reading(target).actions.INSPECT.available, "Latent contact has inspection but no repair authorization / " + target)
		check.call(not state.alerts.readings().any(func(item: Dictionary) -> bool: return item.key == "electrical/" + target + "/CONTACT_FAULT"), "Latent contact never raises caution / " + target)
		var parent: String = target.get_slice("/", 0)
		check.call(session.electrical_command("open", parent).get("position_mismatch", false), "Observed failed OPEN / " + target)
		check.call(state.alerts.readings().any(func(item: Dictionary) -> bool: return item.key == "electrical/" + target + "/CONTACT_FAULT" and item.destination.equipment == target and not item.description.contains("reports a welded contact")), "Independent caution reports symptom only / " + target)
		check.call(state.electrical_diagnostics.history().any(func(item: Dictionary) -> bool: return item.target == target and item.channel == "POSITION FEEDBACK" and item.value == "POSITION MISMATCH"), "Exact contact feedback history / " + target)
		session.electrical_command("close", parent)
		check.call(not state.alerts.readings().any(func(item: Dictionary) -> bool: return item.key == "electrical/" + target + "/CONTACT_FAULT"), "Withdrawing unconfirmed symptom clears caution / " + target)
	# Initial drones have staggered endurance/charging, so the first
	# complete sweep is not guaranteed at the nominal six-drone period.
	var diagnosed := false
	for second in range(300):
		diagnosed = targets.all(func(target: String) -> bool: return state.electrical.service_evidence(target).last.get("finding") == Electrical.TIE_WELD_FINDING)
		if diagnosed:
			break
		state.advance(1.0)
	check.call(diagnosed, "Initial charging and routine sweep yield all expanded contact findings")
	if not diagnosed:
		session.free()
		return
	check.call(state.warehouse.set_accessible_for_scenario(Electrical.TIE_REPAIR_CATEGORY, false), "Hold ordinary rack while authorizing all expanded contacts")
	state.refresh_communications_power()
	var queued := 0
	for target in targets:
		var reading := state.equipment_service_reading(target)
		check.call(reading.inspection.last.get("finding") == Electrical.TIE_WELD_FINDING and reading.inspection.last.get("occurrence") == 1, "Routine received occurrence / " + target)
		check.call(state.alerts.readings().any(func(item: Dictionary) -> bool: return item.key == "electrical/" + target + "/CONTACT_FAULT" and item.destination.equipment == target and item.description.contains("reports a welded contact")), "Received diagnosis independently raises caution / " + target)
		check.call(not session.equipment_service_command("EMERGENCY", target).accepted, "No protected supply for electrical contact / " + target)
		if session.equipment_service_command(Logistics.REPAIR, target).accepted:
			queued += 1
	check.call(queued == targets.size() and state.repair_jobs.waiting_jobs().size() == targets.size() and not state.material_order.has_order(), "All twelve new targets queue independently without reserving stock")
	if queued != targets.size():
		session.free()
		return
	var waiting := state.export_state()
	var copy := State.new(Fixture.new())
	var problem := copy.restore_candidate(waiting)
	check.call(problem.is_empty() and copy.export_state() == waiting, "Restore full expanded authorization queue: " + problem)
	check.call(state.warehouse.set_accessible_for_scenario(Electrical.TIE_REPAIR_CATEGORY, true), "Restore ordinary rack")
	state.refresh_communications_power()
	var first_shipment: Dictionary = state.export_state().material_order.order
	check.call(first_shipment.get("units") == State.MaterialOrder.MAX_UNITS and first_shipment.get("manifest", []).size() == 4, "Expanded queue respects twenty-unit shipment capacity")
	# The first four targets are generator contacts. Keep all required
	# supply connected while repairing them (a matching CLOSE is valid).
	var airborne := {}
	for second in range(240):
		var snapshot := state.export_state()
		var count := 0
		for record in snapshot.recovered_contacts.values():
			if record.phase == State.RECOVERED_DRONE:
				count += 1
		if count >= 4:
			airborne = snapshot
			break
		state.advance(1.0)
	check.call(not airborne.is_empty(), "Four independent field repairs share a shipment and return concurrently")
	if not airborne.is_empty():
		var seen := {}
		for target in airborne.recovered_contacts:
			var record: Dictionary = airborne.recovered_contacts[target]
			if record.phase == State.RECOVERED_DRONE:
				seen[record.drone] = true
		check.call(seen.size() >= 4 and state.reclamation_drone_return_reading().rows.size() >= 4 and state.reclamation_drone_return_reading().rows.size() <= Logistics.SLOT_COUNT, "Reported active scrap is bounded by the real repair fleet")
		var restored := State.new(Fixture.new())
		var restore_error := restored.restore_candidate(airborne)
		check.call(restore_error.is_empty() and restored.export_state() == airborne, "Restore expanded concurrent custody: " + restore_error)
		if restore_error.is_empty():
			state.advance(70.0)
			restored.advance(70.0)
			check.call(state.export_state() == restored.export_state(), "Rebuilt active-return index preserves exact unloading and continuation")
	# Continue ordinary fulfillment without any emergency bypass.
	for second in range(900):
		if not state.repair_jobs.has_jobs():
			break
		state.advance(1.0)
	check.call(not state.repair_jobs.has_jobs(), "Expanded authorized jobs drain through ordinary capacity")
	state.advance(float(Logistics.SCRAP_RETURN_SECONDS))
	var final := state.export_state()
	for target in targets:
		var record: Dictionary = final.recovered_contacts.get(target, {})
		check.call(state.electrical.contact_fault_occurrence(target) == 0 and record.get("phase") == State.RECOVERED_ACCEPTED and int(record.get("accepted", 0)) + int(record.get("diverted", 0)) == Electrical.TIE_RECOVERED_UNITS, "One exact replacement and removed lot / " + target)
		check.call(not state.alerts.readings().any(func(item: Dictionary) -> bool: return item.key == "electrical/" + target + "/CONTACT_FAULT"), "Received repair clears contact caution / " + target)
	session.free()

static func _check_repair_partitions(check: Callable, snapshot: Dictionary) -> void:
	var bulk := Session.new(Fixture.new())
	var stepped := Session.new(Fixture.new())
	var accelerated := Session.new(Fixture.new())
	var withdrawn := Session.new(Fixture.new())
	var valid := true
	for candidate in [bulk, stepped, accelerated, withdrawn]:
		var problem: String = candidate.state.restore_candidate(snapshot)
		check.call(problem.is_empty(), "Repair partition fixture restores: " + problem)
		valid = valid and problem.is_empty()
	if valid:
		bulk.advance(40.0)
		for _i in range(40):
			stepped.advance(1.0)
		accelerated.set_time_rate(5)
		for _i in range(16):
			accelerated.advance_realtime(0.5)
		var expected := stepped.state.export_state()
		var forecast := stepped.state.electrical.readings()
		check.call(bulk.state.export_state() == expected and accelerated.state.export_state() == expected, "Repair bulk, one-second and fractional 5x state equivalence")
		check.call(bulk.state.electrical.readings() == forecast and accelerated.state.electrical.readings() == forecast, "Repair partitions produce identical electrical forecasts")
		check.call(not forecast.tie.closed and stepped.state.electrical.service_evidence("BT-01").outcomes.get("REPAIR", {}).get("success", false), "Partition oracle reaches completed physical repair and receipt")
		check.call(withdrawn.electrical_command("close", "BT-01").accepted and withdrawn.state.electrical.tie_service_condition() == "WELD REPORTED" and not withdrawn.state.electrical.tie_position_mismatch(), "Withdrawing failed command retains received weld diagnosis")
		withdrawn.advance(40.0)
		check.call(withdrawn.state.electrical.readings().tie.closed and withdrawn.state.electrical.acquire_service_finding("BT-01", withdrawn.state.scenario_seconds()) == Electrical.TIE_CLEAR_FINDING and not withdrawn.state.electrical.tie_position_mismatch(), "Repair honors withdrawn OPEN and leaves tie closed")
	for candidate in [bulk, stepped, accelerated, withdrawn]:
		candidate.free()


static func _check_failed_material_repair(check: Callable) -> void:
	var session := Session.new(Fixture.new())
	var state := session.state
	check.call(state.electrical.set_generator_running_for_scenario("GT-03", true) and state.electrical.set_connected("GT-03", true) and state.electrical.set_feeder_priority("FDR-03", 1) and state.electrical.weld_tie_for_scenario(true), "Failed repair fixture supplies real material handling")
	# Preserve free rack space for this particular restocking case.
	for id in State.Reclamation.IDS:
		state.reclamation.set_enabled(id, false)
	state.refresh_communications_power()
	check.call(session.equipment_service_command(Logistics.INSPECT, Electrical.TIE_SERVICE_TARGET).accepted, "Failed repair fixture requests diagnosis")
	session.advance(40.0)
	check.call(session.equipment_service_command(Logistics.REPAIR, Electrical.TIE_SERVICE_TARGET).accepted, "Failed repair fixture authorizes supplies")
	_bay_outage(state, Logistics.REPAIR_BAY, true)
	for second in range(120):
		if state.material_order.live_order_status() == State.MaterialOrder.STAGED:
			break
		session.advance(1.0)
	check.call(state.material_order.live_order_status() == State.MaterialOrder.STAGED and state.material_order.cargo_drone().is_empty(), "Ready supplies await a repair bay without occupying a drone")
	if state.material_order.live_order_status() != State.MaterialOrder.STAGED:
		session.free()
		return
	var waiting := state.export_state()
	var staged_lanes: Dictionary = state.logistics_material_reading().get("lanes", {})
	check.call(staged_lanes.get("inbound", {}).get("units", -1) == Electrical.TIE_REPAIR_UNITS and staged_lanes.get("inbound", {}).get("staged", -1) == Electrical.TIE_REPAIR_UNITS and staged_lanes.get("return", {}).get("units", -1) == 0, "MAT-01 staged supplies are physically reported despite repair-bay outage")
	check.call(state.export_state() == waiting, "Physical lane observation does not mutate custody")
	var restored := State.new(Fixture.new())
	check.call(restored.restore_candidate(waiting).is_empty() and restored.export_state() == waiting, "Staged authorized repair restores while bay is offline")
	_bay_outage(state, Logistics.REPAIR_BAY, false)
	for second in range(20):
		if state.material_status_for("BT-01") == State.MaterialOrder.CARRIED:
			break
		session.advance(1.0)
	check.call(state.material_status_for("BT-01") == State.MaterialOrder.CARRIED, "Restored bay permits real staged repair dispatch")
	if state.material_status_for("BT-01") != State.MaterialOrder.CARRIED:
		session.free()
		return
	var cargo := state.material_for_target("BT-01").return_claim()
	# Controlled physical intervention makes the assigned procedure obsolete;
	# A second physical weld with the same symptom and cost is a distinct
	# occurrence. No new received evidence has authorized its replacement.
	var old_job := state.repair_jobs.job_for(Electrical.TIE_SERVICE_TARGET)
	check.call(state.electrical.complete_service_repair(Electrical.TIE_SERVICE_TARGET, state.scenario_seconds()), "Controlled fixture removes weld after dispatch")
	check.call(state.electrical.weld_tie_for_scenario(true) and state.electrical.contact_fault_occurrence(Electrical.TIE_SERVICE_TARGET) > old_job.occurrence, "New weld cannot inherit dispatched authorization")
	state.refresh_communications_power()
	var obsolete := state.export_state()
	var obsolete_copy := State.new(Fixture.new())
	check.call(obsolete_copy.restore_candidate(obsolete).is_empty() and obsolete_copy.export_state() == obsolete, "Obsolete in-flight authorization retains reciprocal cargo across restore")
	session.advance(40.0)
	check.call(state.material_status_for("BT-01") == State.MaterialOrder.FAILED_RETURN and state.material_for_target("BT-01").return_claim() == cargo and not state.electrical.service_evidence(Electrical.TIE_SERVICE_TARGET).outcomes.get("REPAIR", {}).get("success", true), "Failed procedure consumes no supplies; return lot stays with drone")
	check.call(state.electrical.contact_fault_occurrence(Electrical.TIE_SERVICE_TARGET) > old_job.occurrence, "Failed old procedure leaves the new weld physically intact")
	var failed := state.export_state()
	check.call(failed.recovered_contacts.is_empty() and failed.reclamation_return.is_empty(), "Failed repair produces no recovered contact")
	restored = State.new(Fixture.new())
	check.call(restored.restore_candidate(failed).is_empty() and restored.export_state() == failed, "Failed sortie retains matching returned-cargo identity")
	var missing_cargo := failed.duplicate(true)
	missing_cargo.material_assignments.erase(Electrical.TIE_SERVICE_TARGET)
	missing_cargo.repair_jobs.jobs.clear()
	check.call(State.new(Fixture.new()).restore_candidate(missing_cargo) == "INCONSISTENT REPAIR MATERIAL MISSION", "Reject failed returning BT-01 mission with both cargo and authorization removed")
	session.advance(float(Logistics.SCRAP_RETURN_SECONDS - 1))
	check.call(state.material_status_for("BT-01") == State.MaterialOrder.FAILED_RETURN, "Unused cargo cannot leave returning drone early")
	# Counterfactual destination saturation at actual bay-arrival boundary.
	# No pre-reserved ordinary rack space should prevent replenishment.
	var before_arrival := state.export_state()
	var full := before_arrival.duplicate(true)
	full.warehouse.inventory.stored[cargo.category] = State.Warehouse.Inventory.CAPACITY
	# A counterfactual full rack must also have its already-solved
	# replenishment deadline/policy state, just as on a normal boundary.
	full.reclamation.deadline[cargo.category] = -1
	for pair in range(full.reclamation.policy.size()):
		if full.reclamation.policy[pair] == cargo.category:
			full.reclamation.policy[pair] = "AUTO"
	var overflow := State.new(Fixture.new())
	var overflow_problem := overflow.restore_candidate(full)
	check.call(overflow_problem.is_empty(), "Ordinary airborne cargo does not reserve full rack: " + overflow_problem)
	if overflow_problem.is_empty():
		overflow.advance(1.0)
		var event := overflow.return_material.diversion_reading()
		check.call(not overflow.return_material.has_order() and overflow.material_for_target("BT-01") == null and event.get("units") == cargo.units and event.get("category") == cargo.category and overflow.warehouse.reclamation_capacity_inputs().stored[cargo.category] == State.Warehouse.Inventory.CAPACITY, "Full rack diverts unused supplies at actual return without warehouse receipt")
		var diverted := overflow.export_state()
		var diversion_copy := State.new(Fixture.new())
		check.call(diversion_copy.restore_candidate(diverted).is_empty() and diversion_copy.export_state() == diverted, "Abstract depot handoff evidence restores without replay")
	# A different-category full return container cannot absorb the
	# approaching drone's cargo. Retain the real drone's identity.
	var congested := before_arrival.duplicate(true)
	var serial: int = congested.material_order.next_serial
	congested.material_order.next_serial += 1
	congested.return_material.serial = serial
	congested.return_material.phase = State.MaterialOrder.RETURN_PREPARE
	congested.return_material.remaining = State.MaterialOrder.RECEIPT_SECONDS
	congested.return_material.counts = {"STRUCTURAL": 20}
	var held_state := State.new(Fixture.new())
	var hold_problem := held_state.restore_candidate(congested)
	check.call(hold_problem.is_empty(), "Full return container restores alongside approaching failed sortie: " + hold_problem)
	if hold_problem.is_empty():
		held_state.logistics.set_material_pickup_operational_for_scenario(false)
		held_state.refresh_communications_power()
		held_state.advance(1.0)
		var holder := held_state.material_for_target("BT-01")
		var drone: String = before_arrival.material_assignments["BT-01"].drone
		check.call(holder != null and holder.live_order_status() == State.MaterialOrder.RETURN_WAIT and holder.cargo_drone() == drone and held_state.logistics.drone_docked_state(drone) == "RETURN CARGO", "Full container retains cargo aboard the actual docked drone")
		var held_snapshot := held_state.export_state()
		var held_copy := State.new(Fixture.new())
		var held_problem := held_copy.restore_candidate(held_snapshot)
		check.call(held_problem.is_empty() and held_copy.export_state() == held_snapshot, "Held drone cargo restores: " + held_problem)
		var foreign_order := held_snapshot.duplicate(true)
		foreign_order.material_assignments["BT-01"].service_order = held_snapshot.logistics.next_order - 1 if held_snapshot.material_assignments["BT-01"].service_order != held_snapshot.logistics.next_order - 1 else 1
		if foreign_order.material_assignments["BT-01"].service_order != held_snapshot.material_assignments["BT-01"].service_order:
			check.call(not State.new(Fixture.new()).restore_candidate(foreign_order).is_empty(), "Reject parked BT-01 cargo without its exact failed outcome")
		held_state.logistics.set_material_pickup_operational_for_scenario(true)
		held_state.refresh_communications_power()
		for i in range(120):
			if held_state.material_for_target("BT-01") == null and not held_state.return_material.has_order():
				break
			held_state.advance(1.0)
		check.call(held_state.material_for_target("BT-01") == null and not held_state.return_material.has_order() and held_state.logistics.drone_docked_state(drone) != "RETURN CARGO", "Draining the full container releases drone and subsequent return")
	session.advance(1.0)
	check.call(state.return_material.live_order_status() == State.MaterialOrder.RETURN_PREPARE and state.return_material.claims().get(cargo.category, 0) == cargo.units and not state.material_order.has_order(), "Drone return retains intact lot in independent return carrier")
	var return_lanes: Dictionary = state.logistics_material_reading().get("lanes", {})
	check.call(return_lanes.get("inbound", {}).get("phase") == "IDLE" and return_lanes.get("return", {}).get("units", -1) == cargo.units and return_lanes.get("return", {}).get("counts", {}).get(cargo.category, 0) == cargo.units, "Unused returned cargo appears on return lane only at actual admission")
	var observed_return := false
	var observed_receipt := false
	var observed_overview_transit := false
	for second in range(100):
		if not state.return_material.has_order():
			break
		var before := state.export_state()
		var reading := state.warehouse_readings()
		var lane: Dictionary = reading.transfers.returns
		var carrier: Dictionary = state.logistics_traffic_readings().return_transfer
		if lane.get("phase") == "IN TRANSIT" and lane.reporting:
			observed_overview_transit = true
			check.call(carrier.phase == "IN TRANSIT" and carrier.units == cargo.units and carrier.progress == 1.0 - float(lane.remaining) / State.MaterialOrder.TRANSIT_SECONDS, "Overview return carrier follows actual mixed shipment transit")
		if lane.reporting and lane.get("counts", {}).get(cargo.category, 0) == cargo.units:
			for rack in reading.racks:
				if rack.category == cargo.category and rack.get("inbound_known", false):
					check.call(rack.inbound == cargo.units and rack.outbound == 0, "Return commitment counts external carrier or matching receipt exactly once")
					observed_return = true
					observed_receipt = observed_receipt or lane.get("receipt_claimed", false)
		check.call(state.export_state() == before, "Warehouse projection is read-only across return custody")
		session.advance(1.0)
	check.call(observed_return and observed_receipt and observed_overview_transit, "Warehouse and overview observations cover actual return custody boundaries")
	check.call(not state.return_material.has_order(), "Failed repair supplies return through real receiving")
	session.free()


static func _check_recovered_contact(check: Callable, snapshot: Dictionary) -> void:
	var state := State.new(Fixture.new())
	var problem := state.restore_candidate(snapshot)
	check.call(problem.is_empty(), "Recovered contact fixture restores: " + problem)
	if not problem.is_empty():
		return
	var plant = state.reclamation
	var category := Electrical.TIE_REPAIR_CATEGORY
	var units := Electrical.TIE_RECOVERED_UNITS
	check.call(state.electrical.set_generator_running_for_scenario("GT-03", true) and state.electrical.set_connected("GT-03", true) and state.electrical.set_feeder_priority("FDR-03", 1) and state.electrical.set_tie_closed(true), "Recovery fixture supplies logistics and retains closed tie command")
	check.call(plant.set_enabled(State.Reclamation.IMP, false) and plant.set_enabled(State.Reclamation.RCL, false), "Recovery fixture isolates import and preparation")
	state.refresh_communications_power()
	# The separate powered intake fixture can be occupied without
	# reserving, gating or receiving the real field-return cargo.
	check.call(state.stage_reclamation_return_for_scenario("MECHANICAL", 1), "Active repair does not reserve passive intake fixture")
	state.advance(39.0)
	check.call(state.export_state().recovered_contacts.is_empty(), "No damaged cargo before successful replacement")
	state.advance(1.0)
	var returned := state.export_state()
	var recovered: Dictionary = returned.recovered_contacts["BT-01"]
	check.call(recovered.get("phase") == State.RECOVERED_DRONE and recovered.get("remaining") == units and returned.logistics.missions[recovered.drone].remaining == Logistics.SCRAP_RETURN_SECONDS, "Successful replacement generates exactly one damaged lot aboard assigned drone")
	if recovered.is_empty():
		return
	var inbound := state.reclamation_drone_return_reading()
	check.call(inbound.reporting and inbound.rows.size() == 1 and inbound.rows[0] == {"drone": recovered.drone, "category": category, "units": units, "carried": units, "phase": "IN TRANSIT", "remaining": 40}, "Reported contact recovery is actual airborne cargo independent of IMP/MAT")
	check.call(state.export_state() == returned, "Return projection does not mutate custody")
	var bad := returned.duplicate(true)
	bad.recovered_contacts.erase("BT-01")
	check.call(State.new(Fixture.new()).restore_candidate(bad) == "INCONSISTENT RECOVERED CONTACT CUSTODY", "Reject missing recovered lot for successful work")
	bad = returned.duplicate(true)
	bad.recovered_contacts["BT-01"].order += 1
	check.call(State.new(Fixture.new()).restore_candidate(bad) == "INCONSISTENT RECOVERED CONTACT CUSTODY", "Reject foreign recovered lot identity")
	var copy := State.new(Fixture.new())
	problem = copy.restore_candidate(returned)
	check.call(problem.is_empty() and copy.export_state() == returned, "Returning recovered cargo restores: " + problem)
	state.advance(float(Logistics.SCRAP_HANDOFF_SECONDS - 1))
	var prior := state.export_state()
	check.call(prior.recovered_contacts["BT-01"].phase == State.RECOVERED_DRONE and prior.reclamation.raw[category] == 0 and prior.reclamation_return == returned.reclamation_return, "No damaged material enters hopper before actual unload")
	var unloading := state.reclamation_drone_return_reading()
	check.call(unloading.get("rows", []).size() == 1 and unloading.rows[0].phase == "UNLOADING" and unloading.rows[0].remaining == 1, "Contact countdown ends at actual hopper handoff")
	bad = prior.duplicate(true)
	bad.recovered_contacts["BT-01"].phase = State.RECOVERED_ACCEPTED
	bad.recovered_contacts["BT-01"].remaining = 0
	bad.recovered_contacts["BT-01"].accepted = units
	check.call(State.new(Fixture.new()).restore_candidate(bad) == "INCONSISTENT RECOVERED CONTACT CUSTODY", "Reject premature completed hopper handoff")
	# Saturated hopper branches retain valid raw counts and no invented
	# preparation/yield credit. Exercise partial and complete overflow.
	for space in [2, 0]:
		var full := prior.duplicate(true)
		full.reclamation.raw["STRUCTURAL"] = State.Reclamation.RAW_CAPACITY - space
		var overflow := State.new(Fixture.new())
		var overflow_problem := overflow.restore_candidate(full)
		check.call(overflow_problem.is_empty(), "Saturated hopper branch restores: " + overflow_problem)
		if overflow_problem.is_empty():
			overflow.advance(1.0)
			var diverted := overflow.export_state()
			check.call(diverted.recovered_contacts["BT-01"].accepted == space and diverted.recovered_contacts["BT-01"].diverted == units - space and diverted.recovered_contacts["BT-01"].remaining == 0 and diverted.reclamation.raw[category] == space and diverted.reclamation.credit[category] == 0 and diverted.reclamation_return == prior.reclamation_return, "Direct unloading splits raw acceptance and abstract depot overflow without yield")
			var overflow_copy := State.new(Fixture.new())
			check.call(overflow_copy.restore_candidate(diverted).is_empty() and overflow_copy.export_state() == diverted, "Direct diversion persists without replay")
			var observed := overflow.reclamation_drone_return_reading()
			check.call(observed.get("recent_diverted", 0) == units - space and observed.get("rows", []).is_empty(), "Overflow pulse reports actual diverted quantity only after unload")
			check.call(overflow_copy.reclamation_drone_return_reading() == observed, "Recent diversion observation is deterministic after restore")
			overflow.advance(12.0)
			check.call(not overflow.reclamation_drone_return_reading().has("recent_diverted"), "Overflow indication expires without replay")
	state.advance(1.0)
	var deposited := state.export_state()
	check.call(deposited.recovered_contacts["BT-01"].phase == State.RECOVERED_ACCEPTED and deposited.recovered_contacts["BT-01"].remaining == 0 and deposited.recovered_contacts["BT-01"].accepted == units and deposited.recovered_contacts["BT-01"].diverted == 0 and deposited.reclamation.raw[category] == units and deposited.reclamation.credit[category] == 0 and deposited.reclamation_return == prior.reclamation_return and state.logistics.has_mission(recovered.drone), "Passive hopper accepts damaged lot despite disabled import and occupied terminal; drone still returning")
	check.call(state.reclamation_drone_return_reading().get("rows", []).is_empty() and not state.reclamation_drone_return_reading().has("recent_diverted"), "Accepted contact disappears without diversion pulse while drone returns to bay")
	if problem.is_empty():
		copy.advance(float(Logistics.SCRAP_HANDOFF_SECONDS))
		check.call(copy.export_state() == deposited, "Direct hopper handoff deterministic after restore")
	bad = deposited.duplicate(true)
	bad.recovered_contacts["BT-01"].phase = State.RECOVERED_DRONE
	bad.recovered_contacts["BT-01"].remaining = units
	bad.recovered_contacts["BT-01"].accepted = 0
	check.call(State.new(Fixture.new()).restore_candidate(bad) == "INCONSISTENT RECOVERED CONTACT CUSTODY", "Reject retained cargo after direct handoff")
	copy = State.new(Fixture.new())
	problem = copy.restore_candidate(deposited)
	check.call(problem.is_empty() and copy.export_state() == deposited, "Final approach after hopper handoff restores: " + problem)
	state.advance(float(Logistics.RETURN_SECONDS))
	check.call(not state.logistics.has_mission(recovered.drone) and state.export_state().recovered_contacts["BT-01"] == deposited.recovered_contacts["BT-01"] and plant.export_state().raw[category] == units, "Bay arrival does not repeat damaged material acceptance")
	if problem.is_empty():
		copy.advance(float(Logistics.RETURN_SECONDS))
		check.call(copy.export_state() == state.export_state(), "Final approach deterministic after restore")
	check.call(plant.set_enabled(State.Reclamation.IMP, true) and plant.set_enabled(State.Reclamation.RCL, true), "Enable preparation for recovered material")
	state.refresh_communications_power()
	for second in range(90):
		if plant.export_state().raw[category] == 0:
			break
		state.advance(1.0)
	var prepared := plant.export_state()
	check.call(prepared.raw[category] == 0 and prepared.credit[category] == (3 * units) % 4, "Actual recovered material follows existing fractional recovery yield")

static func _check_emergency_repair(check: Callable) -> void:
	_check_handler_material_delivery(check, true)
	_check_handler_material_delivery(check, false)
	_check_handler_material_delivery(check, true, 0)
	_check_handler_material_delivery(check, true, 4)
	_check_depot_failed_return(check)
	_check_recoverable_depot_fixture(check)
	_check_total_logistics_collapse(check)
	_check_queued_repair_jobs(check)
	_check_oldest_fulfillable_job(check)
	_check_protected_emergency(check, false)
	_check_protected_emergency(check, true)
	_check_failed_rack_return(check)

# Exercise the exact rack failure-return boundary with real station,
# mission and warehouse owners. Delivery cannot normally become invalid
# with the current production procedure, so branch a detached snapshot
# at the handoff into the otherwise valid failed-delivery state.
static func _check_failed_rack_return(check: Callable) -> void:
	var session := Session.new(Fixture.new())
	var state := session.state
	var target := State.Warehouse.REPLACEMENT_TARGET
	var category := State.Warehouse.REPLACEMENT_CATEGORY
	var units := State.Warehouse.REPLACEMENT_UNITS
	var dock := State.Warehouse.dock_for_handler(target)
	check.call(state.electrical.set_generator_running_for_scenario("GT-03", true) and state.electrical.set_connected("GT-03", true) and state.electrical.set_feeder_priority("FDR-03", 1) and state.warehouse.fail_replacement_for_scenario(), "Rack failure fixture establishes real replacement fault")
	# Commit unrelated ordinary cargo before disabling its receipt.
	check.call(state.request_repair_material_for_scenario(Electrical.TIE_REPAIR_CATEGORY, 5), "Rack failure fixture commits unrelated transfer")
	state.refresh_communications_power()
	for i in range(120):
		if state.material_order.live_order_status() == State.MaterialOrder.TRANSIT:
			break
		state.advance(1.0)
	check.call(state.material_order.live_order_status() == State.MaterialOrder.TRANSIT, "Unrelated transfer physically committed")
	if state.material_order.live_order_status() != State.MaterialOrder.TRANSIT:
		session.free()
		return
	state.logistics.set_material_pickup_operational_for_scenario(false)
	for id in State.Warehouse.CONSUMERS:
		if id != dock:
			check.call(state.warehouse.set_enabled(id, false) and state.warehouse.set_operable_for_scenario(id, false), "Rack return bypasses ordinary warehouse machinery")
	for id in State.Reclamation.IDS:
		state.reclamation.set_enabled(id, false)
	check.call(state.warehouse.set_accessible_for_scenario(category, false), "Rack return bypasses normal rack access")
	state.refresh_communications_power()
	state.advance(float(State.MaterialOrder.TRANSIT_SECONDS + State.Warehouse.LOCAL_INSPECTION_SECONDS))
	var start_stock: int = state.warehouse.reclamation_capacity_inputs().stored[category]
	var launched := session.equipment_service_command("EMERGENCY", target)
	check.call(launched.accepted and launched.get("supply_source") == Logistics.SOURCE_RACK, "Actual emergency rack launch while ordinary cargo is stranded")
	if not launched.accepted:
		session.free()
		return
	var started := state.scenario_seconds()
	_bay_outage(state, dock, true)
	state.advance(float(Logistics.EMERGENCY_MISSION_SECONDS - Logistics.RACK_RETURN_SECONDS))
	# Make the dock's solved request zero in either counterfactual phase.
	# Changing a saved REPAIR to WAIT MATERIAL must not forge power demand.
	check.call(state.warehouse.set_enabled(dock, false), "Disable local tooling after handoff")
	state.refresh_communications_power()
	var delivered := state.export_state()
	check.call(delivered.emergency_material.order.phase == State.MaterialOrder.LOCAL_STAGED and delivered.material_order.order.phase == State.MaterialOrder.RECEIVE and delivered.warehouse.inventory.stored[category] == start_stock - units, "Actual extraction and delivery boundary reached with ordinary channel still blocked")
	if delivered.emergency_material.order.phase != State.MaterialOrder.LOCAL_STAGED:
		session.free()
		return
	# Counterfactual failed handoff: the parts never entered local custody.
	# Nothing else (mission clock, inventory, fault or evidence) changes.
	var failed := delivered.duplicate(true)
	failed.emergency_material.order.phase = State.MaterialOrder.FAILED_RETURN
	failed.emergency_material.order.cancel_requested = true
	failed.warehouse.maintenance[target] = {"phase": "WAIT MATERIAL", "remaining": 0}
	var branch := State.new(Fixture.new())
	var problem := branch.restore_candidate(failed)
	check.call(problem.is_empty(), "Detached failed rack handoff restores: " + problem)
	if not problem.is_empty():
		session.free()
		return
	var old: Dictionary = failed.material_order.order
	var drone: String = failed.emergency_material.order.drone
	var before_claim := branch.emergency_material.return_claim()
	check.call(before_claim.units == units, "Failed delivery retains exact reserved rack capacity")
	var wrong := {"order": int(failed.emergency_material.order.service_order) + 1, "drone": drone, "supply_source": Logistics.SOURCE_RACK}
	check.call(not branch.emergency_material.finish_rack_return(branch.warehouse, wrong) and branch.export_state() == failed, "Foreign mission cannot place emergency cargo")
	branch.advance(float(Logistics.RACK_RETURN_SECONDS - Logistics.RETURN_SECONDS - 1))
	var prior := branch.export_state()
	check.call(branch.scenario_seconds() == started + 149 and prior.emergency_material.order.phase == State.MaterialOrder.FAILED_RETURN and prior.warehouse.inventory.stored[category] == start_stock - units and branch.emergency_material.return_claim() == before_claim, "No restock before direct handoff at 150 seconds")
	var copy := State.new(Fixture.new())
	problem = copy.restore_candidate(prior)
	check.call(problem.is_empty() and copy.export_state() == prior, "In-flight failed rack cargo restores: " + problem)
	branch.advance(1.0)
	var returned := branch.export_state()
	check.call(returned.emergency_material.order.phase == State.MaterialOrder.RACK_RETURNED and returned.warehouse.inventory.stored[category] == start_stock and branch.emergency_material.return_claim().is_empty() and returned.material_order.order == old and branch.logistics.has_mission(drone), "Exact rack restock bypasses occupied MAT-01, retains mission for final approach")
	if problem.is_empty():
		copy.advance(1.0)
		check.call(copy.export_state() == returned, "Rack placement deterministic after restore")
	var bad := prior.duplicate(true)
	bad.emergency_material.order.phase = State.MaterialOrder.RACK_RETURNED
	check.call(not State.new(Fixture.new()).restore_candidate(bad).is_empty(), "Reject rack return before physical handoff")
	bad = returned.duplicate(true)
	bad.emergency_material.order.phase = State.MaterialOrder.FAILED_RETURN
	check.call(not State.new(Fixture.new()).restore_candidate(bad).is_empty(), "Reject retained rack cargo after physical handoff")
	copy = State.new(Fixture.new())
	problem = copy.restore_candidate(returned)
	check.call(problem.is_empty() and copy.export_state() == returned, "Post-handoff final approach restores: " + problem)
	branch.advance(float(Logistics.RETURN_SECONDS))
	check.call(not branch.emergency_material.has_order() and not branch.logistics.has_mission(drone) and branch.material_order.export_state().order == old and branch.warehouse.reclamation_capacity_inputs().stored[category] == start_stock and branch.warehouse.export_state().faults[target], "Rack return releases emergency lane at bay arrival despite stranded ordinary cargo")
	if problem.is_empty():
		copy.advance(float(Logistics.RETURN_SECONDS))
		check.call(copy.export_state() == branch.export_state(), "Final rack return deterministic")
	session.free()

# Real committed ordinary cargo stranded at MAT-01. Exercise both an
# unrelated electrical shipment and the same procedure's obsolete cargo.
static func _check_protected_emergency(check: Callable, same_target: bool) -> void:
	var session := Session.new(Fixture.new())
	var state := session.state
	var tie := Electrical.TIE_SERVICE_TARGET
	var handler := State.Warehouse.REPLACEMENT_TARGET
	var target := handler if same_target else tie
	session.set_config_paused(true)
	var welded := session.debug_weld_tie()
	session.set_config_paused(false)
	var powered := state.electrical.set_generator_running_for_scenario("GT-03", true) and state.electrical.set_connected("GT-03", true) and state.electrical.set_feeder_priority("FDR-03", 1)
	check.call(welded and powered and state.warehouse.fail_replacement_for_scenario(), "Protected emergency fixture installs real faults")
	state.refresh_communications_power()
	var inspection := session.equipment_service_command(Logistics.INSPECT, tie)
	if not inspection.accepted:
		check.call(false, "Protected emergency fixture requests inspection")
		session.free()
		return
	state.advance(float(Logistics.DISPATCH_SECONDS + Logistics.SERVICE_SECONDS))
	var ordinary := session.equipment_service_command(Logistics.REPAIR, target)
	check.call(ordinary.accepted, "Protected emergency fixture authorizes ordinary job")
	for i in range(120):
		if state.material_order.live_order_status() == State.MaterialOrder.TRANSIT:
			break
		state.advance(1.0)
	check.call(state.material_order.live_order_status() == State.MaterialOrder.TRANSIT, "Ordinary cargo physically committed before outage")
	if state.material_order.live_order_status() != State.MaterialOrder.TRANSIT:
		session.free()
		return
	state.logistics.set_material_pickup_operational_for_scenario(false)
	state.refresh_communications_power()
	state.advance(float(State.MaterialOrder.TRANSIT_SECONDS))
	var stranded: Dictionary = state.material_order.export_state().order
	check.call(stranded.phase == State.MaterialOrder.RECEIVE, "Committed ordinary cargo stranded at unavailable MAT-01")
	var pending := session.equipment_service_command(Logistics.REPAIR, handler) if not same_target else ordinary
	check.call(pending.accepted, "Handler authorization exists alongside stranded cargo")
	var launched := session.equipment_service_command("EMERGENCY", handler)
	check.call(launched.accepted and state.emergency_material.live_order_status() == State.MaterialOrder.EMERGENCY_PICKUP, "Protected emergency launch bypasses occupied ordinary channel")
	if not launched.accepted:
		session.free()
		return
	var concurrent := state.export_state()
	var old: Dictionary = concurrent.material_order.order
	var emergency: Dictionary = concurrent.emergency_material.order
	check.call(old.serial == stranded.serial and old.units == stranded.units and old.manifest == stranded.manifest and old.cancel_requested == same_target and emergency.serial != old.serial and emergency.job_id == launched.job_id, "Ordinary cargo identity conserved; only same procedure superseded")
	check.call((launched.job_id != ordinary.job_id if same_target else launched.job_id == pending.job_id) and state.repair_jobs.job_for(handler).emergency and not session.equipment_service_command("EMERGENCY", handler).accepted and state.export_state() == concurrent, "Emergency job identity and exclusive protected capacity")
	var copy := State.new(Fixture.new())
	var problem := copy.restore_candidate(concurrent)
	check.call(problem.is_empty() and copy.export_state() == concurrent, "Concurrent protected and ordinary custody restore: " + problem)
	var bad := concurrent.duplicate(true)
	bad.emergency_material.order.serial = old.serial
	bad.emergency_material.order.shipment_serial = old.serial
	check.call(not State.new(Fixture.new()).restore_candidate(bad).is_empty(), "Reject duplicate serial across protected and ordinary lanes")
	state.advance(float(Logistics.EMERGENCY_MISSION_SECONDS + Logistics.DELIVERY_SCRAP_RETURN_SECONDS - Logistics.RACK_RETURN_SECONDS))
	check.call(not state.warehouse.export_state().faults[handler] and not state.emergency_material.has_order() and state.material_order.has_order() and state.material_order.lot_serial() == old.serial, "Emergency repair completes independently while ordinary cargo remains stranded")
	if problem.is_empty():
		copy.advance(float(Logistics.EMERGENCY_MISSION_SECONDS + Logistics.DELIVERY_SCRAP_RETURN_SECONDS - Logistics.RACK_RETURN_SECONDS))
		check.call(copy.export_state() == state.export_state(), "Protected recovery continuation deterministic")
	state.logistics.set_material_pickup_operational_for_scenario(true)
	state.refresh_communications_power()
	for i in range(240):
		if not state.repair_jobs.has_jobs():
			break
		state.advance(1.0)
	check.call(not state.repair_jobs.has_jobs() and not state.material_order.has_order() and not state.emergency_material.has_order() and not state.warehouse.export_state().faults[handler] and (state.warehouse.replacement_scrap_units() == State.Warehouse.REPLACEMENT_UNITS or state.export_state().dock_scrap.get("units") == State.Warehouse.REPLACEMENT_UNITS or state.export_state().delivery_scrap.get("units") == State.Warehouse.REPLACEMENT_UNITS), "Restored ordinary channel clears without duplicate installation")
	session.free()

# Two real diagnosed procedures, not fabricated production targets.
# The queued job must hold neither cargo nor a drone until promotion.
static func _check_queued_repair_jobs(check: Callable) -> void:
	var session := Session.new(Fixture.new())
	var state := session.state
	var tie := Electrical.TIE_SERVICE_TARGET
	var handler := State.Warehouse.REPLACEMENT_TARGET
	session.set_config_paused(true)
	var welded := session.debug_weld_tie()
	session.set_config_paused(false)
	var powered := state.electrical.set_generator_running_for_scenario("GT-03", true) and state.electrical.set_connected("GT-03", true) and state.electrical.set_feeder_priority("FDR-03", 1)
	check.call(welded and powered and state.warehouse.fail_replacement_for_scenario(), "Queue fixture installs two real faults")
	state.refresh_communications_power()
	var inspection := session.equipment_service_command(Logistics.INSPECT, tie)
	check.call(inspection.accepted, "Queue fixture requests tie diagnosis")
	if not inspection.accepted:
		session.free()
		return
	state.advance(float(Logistics.DISPATCH_SECONDS + Logistics.SERVICE_SECONDS))
	var first := session.equipment_service_command(Logistics.REPAIR, tie)
	var second := session.equipment_service_command(Logistics.REPAIR, handler)
	check.call(first.accepted and second.accepted, "Two diagnosed material repairs independently authorized")
	if not first.accepted or not second.accepted:
		session.free()
		return
	var saved := state.export_state()
	var jobs: Array = saved.repair_jobs.jobs
	check.call(jobs.size() == 2, "Two authorization records persisted")
	if jobs.size() != 2:
		session.free()
		return
	check.call(jobs[0].target == tie and jobs[0].procedure == State.RepairJobs.CONTACT and jobs[0].id == saved.material_order.order.job_id and jobs[0].lot_serial == saved.material_order.order.serial and jobs[1].target == handler and jobs[1].procedure == State.RepairJobs.DRIVE and jobs[1].lot_serial == 0 and saved.warehouse.demand["MECHANICAL"] == 0, "Waiting repair has identity but no physical allocation")
	check.call(state.equipment_service_reading(handler).material_order.phase == "QUEUED" and not session.equipment_service_command(Logistics.REPAIR, handler).accepted and state.export_state() == saved, "Queue status and duplicate rejection are stable")
	var copy := State.new(Fixture.new())
	var problem := copy.restore_candidate(saved)
	check.call(problem.is_empty() and copy.export_state() == saved, "Queued authorizations restore exactly: " + problem)
	var bad := saved.duplicate(true)
	bad.repair_jobs.jobs[0].lot_serial += 1
	check.call(not State.new(Fixture.new()).restore_candidate(bad).is_empty(), "Reject mismatched job-to-lot identity")
	bad = saved.duplicate(true)
	bad.repair_jobs.jobs[1].procedure = State.RepairJobs.CONTACT
	check.call(not State.new(Fixture.new()).restore_candidate(bad).is_empty(), "Reject incorrect component procedure")
	bad = saved.duplicate(true)
	bad.repair_jobs.jobs[1].id = bad.repair_jobs.jobs[0].id
	check.call(not State.new(Fixture.new()).restore_candidate(bad).is_empty(), "Reject duplicate job identity")
	bad = saved.duplicate(true)
	bad.repair_jobs.jobs.remove_at(0)
	check.call(not State.new(Fixture.new()).restore_candidate(bad).is_empty(), "Reject lot without authorization")
	if problem.is_empty():
		check.call(copy.cancel_repair_job(jobs[1].id) and copy.repair_jobs.job_for(handler).is_empty() and copy.material_order.export_state() == saved.material_order and copy.warehouse.export_state() == saved.warehouse and not copy.cancel_repair_job(jobs[1].id), "Cancel waiting authorization without altering physical custody or warehouse demand")
		copy = State.new(Fixture.new())
		problem = copy.restore_candidate(saved)
		check.call(problem.is_empty(), "Restore queue before deterministic continuation")
	for second_index in range(240):
		if state.material_order.target_id() == handler:
			break
		state.advance(1.0)
		if problem.is_empty():
			copy.advance(1.0)
	check.call(state.material_order.target_id() == handler and state.material_order.job_id() == jobs[1].id and state.material_status_for(tie) == State.MaterialOrder.CARRIED, "Next queued job promoted with original authorization while prior drone is still working")
	if problem.is_empty():
		check.call(copy.export_state() == state.export_state(), "Queued promotion deterministic after restore")
	var saw_overlap := false
	for second_index in range(240):
		if not state.repair_jobs.has_jobs():
			break
		state.advance(1.0)
		var active: Dictionary = state.export_state().logistics.missions
		var targets: Array = []
		for mission in active.values():
			if mission.kind == Logistics.REPAIR:
				targets.append(mission.target)
		if tie in targets and handler in targets and not saw_overlap:
			saw_overlap = true
			var concurrent := state.export_state()
			var concurrent_copy := State.new(Fixture.new())
			var concurrent_problem := concurrent_copy.restore_candidate(concurrent)
			check.call(concurrent_problem.is_empty() and concurrent_copy.export_state() == concurrent, "Concurrent real missions restore with independent cargo: " + concurrent_problem)
			if not concurrent.material_assignments.is_empty() and concurrent.material_assignments.size() == 2:
				var duplicate := concurrent.duplicate(true)
				duplicate.material_assignments[handler].serial = duplicate.material_assignments[tie].serial
				check.call(not State.new(Fixture.new()).restore_candidate(duplicate).is_empty(), "Reject duplicate assigned cargo serial")
	check.call(saw_overlap, "Two real material-dependent repair sorties overlap")
	check.call(not state.repair_jobs.has_jobs() and not state.material_order.has_order() and state.export_state().material_assignments.is_empty() and not state.warehouse.export_state().faults[handler], "Both authorized jobs finish without a second player request")
	_check_parked_return_contention(check, saved)
	session.free()

# A failed first sortie returns while the next container is committed.
# Keep the failed lot outside the incoming position until it is free.
static func _check_parked_return_contention(check: Callable, snapshot: Dictionary) -> void:
	var state := State.new(Fixture.new())
	var problem := state.restore_candidate(snapshot)
	check.call(problem.is_empty(), "Parked return fixture restores two authorizations: " + problem)
	if not problem.is_empty():
		return
	var tie := Electrical.TIE_SERVICE_TARGET
	var handler := State.Warehouse.REPLACEMENT_TARGET
	for id in State.Reclamation.IDS:
		state.reclamation.set_enabled(id, false)
	state.refresh_communications_power()
	for i in range(120):
		if state.material_status_for(tie) == State.MaterialOrder.CARRIED:
			break
		state.advance(1.0)
	check.call(state.material_status_for(tie) == State.MaterialOrder.CARRIED and not state.material_order.has_order(), "First ordinary pickup releases inbound position")
	if state.material_status_for(tie) != State.MaterialOrder.CARRIED:
		return
	var original_claim := state.material_for_target(tie).return_claim()
	check.call(state.electrical.complete_service_repair(tie, state.scenario_seconds()), "Controlled fixture invalidates assigned tie work")
	state.refresh_communications_power()
	check.call(state.material_order.target_id() == handler, "Next ordinary shipment admitted during first sortie")
	state.logistics.set_material_pickup_operational_for_scenario(false)
	state.refresh_communications_power()
	state.advance(float(Logistics.SCRAP_MISSION_SECONDS))
	check.call(state.return_material.live_order_status() == State.MaterialOrder.RETURN_PREPARE and state.return_material.claims().get(original_claim.category, 0) == original_claim.units and state.material_order.target_id() == handler, "Failed return enters independent carrier despite occupied incoming position")
	if state.return_material.live_order_status() != State.MaterialOrder.RETURN_PREPARE:
		return
	var parked := state.export_state()
	check.call(not state.logistics_material_reading().has("lanes"), "Faulted MAT-01 suppresses both live lane readings, rather than reporting false empty containers")
	var copy := State.new(Fixture.new())
	problem = copy.restore_candidate(parked)
	check.call(problem.is_empty() and copy.export_state() == parked, "Independent return and unrelated shipment restore: " + problem)
	var malformed := parked.duplicate(true)
	malformed.return_material.serial = malformed.material_order.order.serial
	check.call(not State.new(Fixture.new()).restore_candidate(malformed).is_empty(), "Reject duplicate outbound and return serial")
	malformed = parked.duplicate(true)
	malformed.return_material.counts = {}
	check.call(not State.new(Fixture.new()).restore_candidate(malformed).is_empty(), "Reject identified return container with no cargo")
	state.warehouse.set_enabled(State.Warehouse.RECEIVING, false)
	state.logistics.set_material_pickup_operational_for_scenario(true)
	state.refresh_communications_power()
	if problem.is_empty():
		copy.warehouse.set_enabled(State.Warehouse.RECEIVING, false)
		copy.logistics.set_material_pickup_operational_for_scenario(true)
		copy.refresh_communications_power()
	for i in range(240):
		if state.repair_jobs.job_for(handler).is_empty():
			break
		state.advance(1.0)
		if problem.is_empty():
			copy.advance(1.0)
	check.call(state.return_material.live_order_status() == State.MaterialOrder.RETURN_RECEIVE and state.return_material.claims().get(original_claim.category, 0) == original_claim.units and not state.material_order.has_order() and not state.warehouse.export_state().faults[handler], "Blocked warehouse receiver does not prevent unrelated shipment and repair completing")
	var blocked := state.export_state()
	var blocked_copy := State.new(Fixture.new())
	var blocked_problem := blocked_copy.restore_candidate(blocked)
	check.call(blocked_problem.is_empty() and blocked_copy.export_state() == blocked, "Blocked independent return restores: " + blocked_problem)
	state.warehouse.set_enabled(State.Warehouse.RECEIVING, true)
	state.refresh_communications_power()
	if problem.is_empty():
		copy.warehouse.set_enabled(State.Warehouse.RECEIVING, true)
		copy.refresh_communications_power()
	for i in range(240):
		if not state.repair_jobs.has_jobs() and not state.return_material.has_order():
			break
		state.advance(1.0)
		if problem.is_empty():
			copy.advance(1.0)
	check.call(not state.repair_jobs.has_jobs() and not state.return_material.has_order() and state.export_state().material_assignments.is_empty() and not state.material_order.has_order() and not state.warehouse.export_state().faults[handler], "Return and next repair complete through actual handoffs")
	if problem.is_empty():
		check.call(copy.export_state() == state.export_state(), "Parked return continuation deterministic")

# Real production queue: obstruct the older electrical category before
# commitment; the mechanical job must proceed without an administrative lock.
static func _check_oldest_fulfillable_job(check: Callable) -> void:
	var session := Session.new(Fixture.new())
	var state := session.state
	var tie := Electrical.TIE_SERVICE_TARGET
	var handler := State.Warehouse.REPLACEMENT_TARGET
	var category := Electrical.TIE_REPAIR_CATEGORY
	session.set_config_paused(true)
	var welded := session.debug_weld_tie()
	session.set_config_paused(false)
	var powered := state.electrical.set_generator_running_for_scenario("GT-03", true) and state.electrical.set_connected("GT-03", true) and state.electrical.set_feeder_priority("FDR-03", 1)
	check.call(welded and powered and state.warehouse.fail_replacement_for_scenario() and state.warehouse.set_accessible_for_scenario(category, false), "Oldest fulfillable fixture obstructs electrical rack")
	state.refresh_communications_power()
	var inspection := session.equipment_service_command(Logistics.INSPECT, tie)
	check.call(inspection.accepted, "Oldest fulfillable fixture requests tie diagnosis")
	if not inspection.accepted:
		session.free()
		return
	state.advance(float(Logistics.DISPATCH_SECONDS + Logistics.SERVICE_SECONDS))
	var first := session.equipment_service_command(Logistics.REPAIR, tie)
	check.call(first.accepted and not state.material_order.has_order() and state.warehouse.outbound_demand(category) == 0, "Unavailable category remains an unallocated authorization")
	var second := session.equipment_service_command(Logistics.REPAIR, handler)
	check.call(second.accepted and state.material_order.target_id() == handler and state.repair_jobs.job_for(tie).lot_serial == 0, "Later accessible category prepares first")
	if not first.accepted or not second.accepted or state.material_order.target_id() != handler:
		session.free()
		return
	var waiting := state.export_state()
	var copy := State.new(Fixture.new())
	var problem := copy.restore_candidate(waiting)
	check.call(problem.is_empty() and copy.export_state() == waiting, "Skipped oldest job and later manifest restore: " + problem)
	check.call(state.warehouse.set_accessible_for_scenario(category, true), "Restore ordinary rack access")
	state.refresh_communications_power()
	if problem.is_empty():
		copy.warehouse.set_accessible_for_scenario(category, true)
		copy.refresh_communications_power()
	for i in range(240):
		if state.material_order.target_id() == tie:
			break
		state.advance(1.0)
		if problem.is_empty():
			copy.advance(1.0)
	check.call(state.material_order.target_id() == tie and state.material_order.job_id() == first.job_id and state.material_status_for(handler) == State.MaterialOrder.CARRIED, "Restored older job retains original identity and is promoted at prior pickup")
	if problem.is_empty():
		check.call(copy.export_state() == state.export_state(), "Oldest fulfillable continuation deterministic after restore")
	session.free()

# The operator-facing fixture must be recoverable through the normal
# commands, not merely prove that emergency material bypasses forced gates.
static func _check_recoverable_depot_fixture(check: Callable) -> void:
	var session := Session.new(Fixture.new())
	session.set_config_paused(true)
	var started := session.start_logistics_debug("handler_depot_recovery")
	check.call(started, "Recoverable depot fixture starts")
	if not started:
		session.free()
		return
	session.set_config_paused(false)
	var state := session.state
	var category := State.Warehouse.REPLACEMENT_CATEGORY
	var handler := State.Warehouse.REPLACEMENT_TARGET
	var rack: String = State.Warehouse.RACK_IDS[State.Warehouse.Inventory.CATEGORIES.find(category)]
	state.advance(float(State.Warehouse.LOCAL_INSPECTION_SECONDS))
	var dispatch := session.equipment_service_command("EMERGENCY", handler)
	check.call(dispatch.accepted and dispatch.get("supply_source") == Logistics.SOURCE_DEPOT, "Recoverable fixture dispatches real depot delivery")
	if not dispatch.accepted:
		session.free()
		return
	state.advance(float(Logistics.DEPOT_MISSION_SECONDS + Logistics.DELIVERY_SCRAP_RETURN_SECONDS - Logistics.DEPOT_RETURN_SECONDS))
	check.call(not state.warehouse.export_state().faults[handler] and not state.material_order.has_order(), "Recoverable fixture installs depot lot and releases mission")
	for target in [State.Warehouse.DISPATCH, rack, State.Warehouse.RECEIVING]:
		var inspection_requested := false
		var repair_requested := false
		# Routine findings and temporary fleet/reporting contention are
		# legitimate: use the same validated commands as the operator.
		for attempt in range(60):
			if session.equipment_service_command(Logistics.REPAIR, target).accepted:
				repair_requested = true
				break
			if not inspection_requested:
				inspection_requested = session.equipment_service_command(Logistics.INSPECT, target).accepted
			state.advance(5.0)
		check.call(repair_requested, "Recoverable fixture authorizes physical repair of " + target)
		if not repair_requested:
			session.free()
			return
		state.advance(float(Logistics.MISSION_SECONDS))
		check.call(not state.warehouse.export_state().faults[target], "Recoverable fixture restores " + target)
	# Real replenishment must be able to resume. No scenario flag reset or
	# stock injection after entry; allow the slow strategic production path.
	for attempt in range(120):
		if state.warehouse.reclamation_capacity_inputs().stored[category] >= State.Warehouse.REPLACEMENT_UNITS:
			break
		state.advance(10.0)
	check.call(state.warehouse.reclamation_capacity_inputs().stored[category] >= State.Warehouse.REPLACEMENT_UNITS, "Recovered warehouse resumes actual reclamation replenishment")
	session.free()

# A real recoverable collapse of the installed logistics owners. Faults
# and losses are injected only at entry. All subsequent recovery uses
# normal commands, actual supplied work and the station timeline.
static func _check_total_logistics_collapse(check: Callable) -> void:
	var session := Session.new(Fixture.new())
	var state := session.state
	var category := State.Warehouse.REPLACEMENT_CATEGORY
	var handler := State.Warehouse.REPLACEMENT_TARGET
	var rack: String = State.Warehouse.RACK_IDS[State.Warehouse.Inventory.CATEGORIES.find(category)]
	var powered := state.electrical.set_generator_running_for_scenario("GT-03", true) and state.electrical.set_connected("GT-03", true) and state.electrical.set_feeder_priority("FDR-03", 1)
	check.call(powered and state.warehouse.set_stored_for_scenario(category, 0) and state.warehouse.fail_replacement_for_scenario(), "Collapse starts with real replacement fault and empty mechanical rack")
	for target in [State.Warehouse.DISPATCH, rack, State.Warehouse.RECEIVING]:
		check.call(state.warehouse.fail_external_equipment_for_scenario(target), "Collapse faults ordinary machinery " + target)
	for target in [State.Reclamation.IMP, State.Reclamation.RCL]:
		check.call(state.reclamation.fail_for_scenario(target) and state.reclamation.fail_for_scenario(target, true), "Collapse faults plant mechanism and tooling " + target)
	var fleet := state.logistics.export_state()
	for bay in Logistics.BAY_IDS:
		for id in fleet.bays[bay].slots:
			check.call(state.logistics.strand_drone_for_scenario(id) and state.logistics.lose_disabled_drone_for_scenario(id), "Collapse removes fleet identity " + id)
		check.call(state.logistics.damage_bay_for_scenario(bay), "Collapse damages bay " + bay)
	state.refresh_communications_power()
	var collapsed := state.export_state()
	var repair_slot := Logistics.slot_target(Logistics.REPAIR_BAY, 0)
	var inspection_slot := Logistics.slot_target(Logistics.INSPECTION_BAY, 0)
	check.call(collapsed.logistics.drones.is_empty() and not session.logistics_command("build", repair_slot).accepted and not session.equipment_service_command("EMERGENCY", handler).accepted and state.export_state() == collapsed, "No usable drones or phantom recovery actions before protected restoration")
	var copy := State.new(Fixture.new())
	var problem := copy.restore_candidate(collapsed)
	check.call(problem.is_empty(), "Collapsed station restores: " + problem)
	state.advance(299.0)
	var prior := state.export_state()
	check.call(prior.logistics.bays[Logistics.REPAIR_BAY].condition == Logistics.INOPERATIVE and prior.logistics.bays[Logistics.INSPECTION_BAY].condition == Logistics.INOPERATIVE and prior.logistics.drones.is_empty(), "Minimum fleet recovery cannot complete early")
	state.advance(1.0)
	var restored := state.export_state()
	check.call(restored.logistics.bays[Logistics.REPAIR_BAY].condition == Logistics.MINIMUM and restored.logistics.bays[Logistics.INSPECTION_BAY].condition == Logistics.MINIMUM and restored.logistics.drones.is_empty(), "Powered minimum bay restoration works without drones or warehouse stock")
	if problem.is_empty():
		for second in range(30):
			copy.advance(10.0)
		check.call(copy.export_state() == restored, "Collapsed station bulk and split restoration agree")
	var building: bool = session.logistics_command("build", inspection_slot).accepted and session.logistics_command("build", repair_slot).accepted
	check.call(building, "Operator can build replacement fleets through minimum bay capability")
	if not building:
		session.free()
		return
	var ordinary := session.equipment_service_command(Logistics.REPAIR, handler)
	check.call(ordinary.accepted and not state.material_order.has_order(), "Ordinary authorization waits behind empty and inaccessible rack")
	state.advance(299.0)
	check.call(state.logistics.export_state().drones.is_empty(), "Fleet construction does not deliver early")
	state.advance(1.0)
	var built := state.export_state()
	var drone: String = built.logistics.bays[Logistics.REPAIR_BAY].slots[0]
	check.call(built.logistics.drones.size() == 2 and not drone.is_empty() and built.logistics.drones.get(drone, {}).get("endurance") == 0 and not session.equipment_service_command("EMERGENCY", handler).accepted, "New drone has no retroactive charging or emergency endurance")
	if drone.is_empty():
		session.free()
		return
	var combined_duration := Logistics.DEPOT_PICKUP_AT + Logistics.DISPATCH_SECONDS + Logistics.SERVICE_SECONDS + Logistics.DELIVERY_SCRAP_RETURN_SECONDS
	var charge_seconds := ceili(float(combined_duration) / Logistics.CHARGE_PER_SECOND)
	state.advance(float(charge_seconds - 1))
	var undercharged := state.export_state()
	check.call(undercharged.logistics.drones[drone].endurance == (charge_seconds - 1) * Logistics.CHARGE_PER_SECOND and not session.equipment_service_command("EMERGENCY", handler).accepted and state.export_state() == undercharged, "Emergency route rejects insufficient full-itinerary endurance without mutation")
	state.advance(1.0)
	var before := state.export_state()
	var dispatched := session.equipment_service_command("EMERGENCY", handler)
	check.call(dispatched.accepted and dispatched.get("drone") == drone and dispatched.get("supply_source") == Logistics.SOURCE_DEPOT and dispatched.get("job_id") == ordinary.get("job_id"), "One rebuilt repair drone uses protected depot supply and supersedes queued intent")
	if not dispatched.accepted:
		session.free()
		return
	var launched := state.export_state()
	copy = State.new(Fixture.new())
	problem = copy.restore_candidate(launched)
	check.call(problem.is_empty(), "Rebuilt-fleet emergency mission restores: " + problem)
	state.advance(float(combined_duration - 1))
	var approach := state.export_state()
	check.call(approach.logistics.missions.get(drone, {}).get("remaining") == 1 and approach.logistics.drones[drone].endurance == before.logistics.drones[drone].endurance - combined_duration + 1 and approach.delivery_scrap.get("phase") == "UNLOADED", "Combined route spends real endurance and deposits scrap before final approach")
	state.advance(1.0)
	var recovered := state.export_state()
	check.call(not recovered.logistics.missions.has(drone) and recovered.logistics.drones[drone].endurance == before.logistics.drones[drone].endurance - combined_duration and not recovered.warehouse.faults[handler] and not state.emergency_material.has_order() and not state.repair_jobs.has_jobs(), "Recovered handler and drone return at exact endurance boundary")
	check.call(recovered.emergency_material.depot_input == State.Warehouse.REPLACEMENT_UNITS and recovered.emergency_material.depot_returned == 0 and recovered.delivery_scrap.get("accepted", -1) + recovered.delivery_scrap.get("diverted", -1) == State.Warehouse.REPLACEMENT_UNITS and recovered.warehouse.replacement_scrap == 0, "One strategic lot installed and exactly one removed lot retired")
	for target in [State.Reclamation.IMP, State.Reclamation.RCL]:
		var machine: Dictionary = recovered.reclamation.machines[target]
		check.call(not machine.primary_fault and not machine.tooling_fault and machine.tooling_restored_at >= 0 and machine.repair_at >= machine.tooling_restored_at, "Plant independently restores tooling then primary machinery " + target)
	if problem.is_empty():
		for second in range(combined_duration):
			copy.advance(1.0)
		check.call(copy.export_state() == recovered, "Combined emergency, collection and protected plant recovery deterministic after restore")
	for target in [State.Warehouse.DISPATCH, rack, State.Warehouse.RECEIVING]:
		var inspection_requested := false
		var repair_requested := false
		for attempt in range(100):
			if session.equipment_service_command(Logistics.REPAIR, target).accepted:
				repair_requested = true
				break
			if not inspection_requested:
				inspection_requested = session.equipment_service_command(Logistics.INSPECT, target).accepted
			state.advance(5.0)
		check.call(repair_requested, "Rebuilt fleet authorizes recovery of " + target)
		if not repair_requested:
			session.free()
			return
		state.advance(float(Logistics.MISSION_SECONDS))
		check.call(not state.warehouse.export_state().faults[target], "Rebuilt fleet restores " + target)
	for attempt in range(180):
		if state.warehouse.reclamation_capacity_inputs().stored[category] >= State.Warehouse.REPLACEMENT_UNITS:
			break
		state.advance(10.0)
	check.call(state.warehouse.reclamation_capacity_inputs().stored[category] >= State.Warehouse.REPLACEMENT_UNITS, "Collapsed logistics returns to actual mechanical replenishment")
	var settled := state.export_state()
	copy = State.new(Fixture.new())
	problem = copy.restore_candidate(settled)
	check.call(problem.is_empty(), "Recovered logistics snapshot restores: " + problem)
	if problem.is_empty():
		state.advance(600.0)
		for second in range(60):
			copy.advance(10.0)
		check.call(copy.export_state() == state.export_state(), "Recovered logistics ten-minute bulk and split unattended continuation agree")
		check.call(not state.repair_jobs.has_jobs() and not state.emergency_material.has_order() and state.export_state().delivery_scrap == settled.delivery_scrap and state.warehouse.replacement_scrap_units() == 0, "Unattended recovery does not repeat installation or scrap handoff")
	session.free()

static func _check_handler_material_delivery(check: Callable, emergency: bool, depot_stock: int = -1) -> void:
	var session := Session.new(Fixture.new())
	var state := session.state
	var target := State.Warehouse.REPLACEMENT_TARGET
	var category := State.Warehouse.REPLACEMENT_CATEGORY
	var units := State.Warehouse.REPLACEMENT_UNITS
	var dock := State.Warehouse.dock_for_handler(target)
	var depot := depot_stock >= 0
	if depot:
		check.call(state.warehouse.set_stored_for_scenario(category, depot_stock), "Depot fixture sets empty or partial warehouse stock")
		for id in State.Reclamation.IDS:
			state.reclamation.set_enabled(id, false)
	check.call(state.electrical.set_generator_running_for_scenario("GT-03", true) and state.electrical.set_connected("GT-03", true) and state.electrical.set_feeder_priority("FDR-03", 1) and state.warehouse.fail_replacement_for_scenario(), "Handler replacement fixture")
	if emergency:
		for id in State.Warehouse.CONSUMERS:
			if id != dock:
				check.call(state.warehouse.set_enabled(id, false) and state.warehouse.set_operable_for_scenario(id, false), "Emergency fixture disables ordinary warehouse machinery")
		check.call(state.warehouse.set_accessible_for_scenario(category, false), "Emergency fixture blocks normal rack access")
		state.logistics.set_material_pickup_operational_for_scenario(false)
	state.refresh_communications_power()
	var before := state.export_state()
	check.call(not session.equipment_service_command("EMERGENCY", target).accepted and state.export_state() == before, "Emergency delivery requires specific received diagnosis")
	state.advance(float(State.Warehouse.LOCAL_INSPECTION_SECONDS))
	var waiting := state.export_state()
	check.call(waiting.warehouse.maintenance[target].phase == "WAIT MATERIAL" and state.warehouse.replacement_requirement().get("units") == units and waiting.warehouse.faults[target], "Local inspection identifies material-dependent drive fault")
	if waiting.warehouse.maintenance[target].phase != "WAIT MATERIAL":
		session.free()
		return
	var ordinary := session.equipment_service_command(Logistics.REPAIR, target)
	check.call(ordinary.accepted and (not state.material_order.has_order() if emergency else state.material_order.target_id() == target), "Diagnosed local procedure authorizes ordinary fulfillment or waits unallocated behind blocked machinery")
	var duplicate := session.equipment_service_command(Logistics.REPAIR, target)
	check.call(not duplicate.accepted and String(duplicate.message).begins_with("HND-01 / REPAIR"), "Ordinary rejected authorization is not labelled emergency")
	var stock: int = state.warehouse.reclamation_capacity_inputs().stored[category]
	if emergency:
		var result := session.equipment_service_command("EMERGENCY", target)
		check.call(result.accepted and result.get("job_id", 0) == ordinary.get("job_id", -1) and state.emergency_material.live_order_status() == State.MaterialOrder.EMERGENCY_PICKUP, "Explicit emergency authorization retains waiting job identity despite blocked machinery")
		if not result.accepted:
			session.free()
			return
	else:
		for second in range(120):
			if state.material_status_for(target) == State.MaterialOrder.CARRIED:
				break
			state.advance(1.0)
		check.call(state.material_status_for(target) == State.MaterialOrder.CARRIED, "Ordinary fulfillment dispatches local delivery only after staging")
		if state.material_status_for(target) != State.MaterialOrder.CARRIED:
			session.free()
			return
	var started := state.scenario_seconds()
	var reserved := state.export_state()
	var reserved_cargo: Dictionary = reserved.emergency_material.order if emergency else reserved.material_assignments[target]
	var drone: String = reserved_cargo.drone
	var mission: Dictionary = reserved.logistics.missions[drone]
	var expected_source := Logistics.SOURCE_DEPOT if depot else (Logistics.SOURCE_RACK if emergency else Logistics.SOURCE_ORDINARY)
	check.call(mission.delivery and mission.get("emergency", false) == emergency and mission.get("supply_source", Logistics.SOURCE_ORDINARY) == expected_source and reserved_cargo.supply_source == expected_source, "Delivery sortie distinct from field repair and exact source latched")
	check.call(not session.equipment_service_command("EMERGENCY", target).accepted and state.export_state() == reserved, "Duplicate delivery authorization rejected")
	var copy := State.new(Fixture.new())
	var problem := copy.restore_candidate(reserved)
	check.call(problem.is_empty() and copy.export_state() == reserved, "Delivery mission restores: " + problem)
	var bad := reserved.duplicate(true)
	if emergency:
		bad.emergency_material.order = {}
	else:
		bad.material_assignments.erase(target)
	check.call(not State.new(Fixture.new()).restore_candidate(bad).is_empty(), "Reject delivery mission without material order")
	# The dock may lose power after diagnosis. Physical drone handoff
	# remains possible; powered local installation must not run.
	_bay_outage(state, dock, true)
	if problem.is_empty():
		_bay_outage(copy, dock, true)
	if depot:
		check.call(mission.remaining == Logistics.DEPOT_MISSION_SECONDS and reserved.warehouse.inventory.emergency.is_empty() and reserved.warehouse.inventory.stored[category] == stock and reserved.emergency_material.depot_input == 0 and state.emergency_material.return_claim().is_empty(), "Depot launch has no rack reservation, early input or warehouse return claim")
		bad = reserved.duplicate(true)
		bad.emergency_material.order.supply_source = Logistics.SOURCE_RACK
		check.call(not State.new(Fixture.new()).restore_candidate(bad).is_empty(), "Reject mismatched depot mission source")
		state.advance(float(Logistics.DEPOT_PICKUP_AT - 1))
		check.call(state.emergency_material.export_state().depot_input == 0 and state.emergency_material.live_order_status() == State.MaterialOrder.EMERGENCY_PICKUP, "Depot input not recorded before retrieval")
		state.advance(1.0)
		var picked := state.export_state()
		check.call(picked.emergency_material.depot_input == units and picked.emergency_material.depot_returned == 0 and picked.warehouse.inventory.stored[category] == stock and picked.warehouse.inventory.emergency.is_empty() and state.material_status_for(target) == State.MaterialOrder.CARRIED and state.emergency_material.return_claim().is_empty(), "Depot pickup accounts exactly one full lot without changing partial rack stock")
		if problem.is_empty():
			copy.advance(float(Logistics.DEPOT_PICKUP_AT))
			check.call(copy.export_state() == picked, "Depot pickup restored continuation matches")
		copy = State.new(Fixture.new())
		problem = copy.restore_candidate(picked)
		check.call(problem.is_empty() and copy.export_state() == picked, "Depot cargo restores: " + problem)
		bad = picked.duplicate(true)
		bad.emergency_material.depot_input = 0
		check.call(not State.new(Fixture.new()).restore_candidate(bad).is_empty(), "Reject depot cargo without strategic input")
	elif emergency:
		check.call(mission.remaining == Logistics.EMERGENCY_MISSION_SECONDS and reserved.warehouse.inventory.emergency.units == units and reserved.warehouse.inventory.stored[category] == stock and reserved.warehouse.demand[category] == 0, "Emergency dispatch reserves real rack stock without early withdrawal")
		bad = reserved.duplicate(true)
		bad.warehouse.inventory.emergency.recipient_serial += 1
		check.call(not State.new(Fixture.new()).restore_candidate(bad).is_empty(), "Reject unrelated emergency rack claim")
		state.advance(float(Logistics.EMERGENCY_PICKUP_AT - 1))
		check.call(state.warehouse.emergency_claim() == reserved.warehouse.inventory.emergency and state.warehouse.reclamation_capacity_inputs().stored[category] == stock and state.emergency_material.live_order_status() == State.MaterialOrder.EMERGENCY_PICKUP, "Emergency stock remains at rack before extraction completion")
		state.advance(1.0)
		var picked := state.export_state()
		check.call(picked.warehouse.inventory.emergency.is_empty() and picked.warehouse.inventory.stored[category] == stock - units and state.material_status_for(target) == State.MaterialOrder.CARRIED, "Emergency extraction withdraws actual rack stock exactly once")
		if problem.is_empty():
			copy.advance(float(Logistics.EMERGENCY_PICKUP_AT))
			check.call(copy.export_state() == picked, "Emergency extraction restored continuation matches")
		copy = State.new(Fixture.new())
		problem = copy.restore_candidate(picked)
		check.call(problem.is_empty() and copy.export_state() == picked, "Extracted delivery cargo restores: " + problem)
	state.advance(39.0)
	check.call(state.export_state().warehouse.maintenance[target].phase == "WAIT MATERIAL", "Drone travel and handoff do not perform local repair early")
	state.advance(1.0)
	var delivered := state.export_state()
	check.call(state.scenario_seconds() == started + (190 if depot else (110 if emergency else 40)) and (delivered.emergency_material.order if emergency else delivered.material_assignments[target]).phase == State.MaterialOrder.LOCAL_STAGED and delivered.warehouse.faults[target] and delivered.warehouse.maintenance[target].remaining == State.Warehouse.LOCAL_REPAIR_SECONDS, "Delivery ends at handoff; repair waits for supplied local tooling")
	if problem.is_empty():
		copy.advance(40.0)
		check.call(copy.export_state() == delivered, "Delivery restored continuation matches")
	if state.material_status_for(target) != State.MaterialOrder.LOCAL_STAGED:
		session.free()
		return
	check.call(not state.warehouse.service_evidence(target).outcomes.has("REPAIR") and delivered.recovered_contacts.is_empty() and delivered.warehouse.replacement_scrap == 0, "Delivery produces no fictitious field repair or scrap")
	bad = delivered.duplicate(true)
	if emergency:
		bad.emergency_material.order = {}
	else:
		bad.material_assignments.erase(target)
	check.call(not State.new(Fixture.new()).restore_candidate(bad).is_empty(), "Reject local work without its delivered lot")
	_check_combined_delivery_scrap(check, delivered, dock, drone)
	state.advance(float(Logistics.DELIVERY_DIRECT_RETURN_SECONDS))
	var paused := state.export_state()
	check.call(not state.logistics.has_mission(drone) and (paused.emergency_material.order if emergency else paused.material_assignments[target]).phase == State.MaterialOrder.LOCAL_STAGED and (paused.emergency_material.order if emergency else paused.material_assignments[target]).drone.is_empty() and paused.warehouse.faults[target] and paused.warehouse.maintenance[target].remaining == State.Warehouse.LOCAL_REPAIR_SECONDS, "Drone returns on time; unpowered dock retains supplies and unspent work")
	copy = State.new(Fixture.new())
	problem = copy.restore_candidate(paused)
	check.call(problem.is_empty() and copy.export_state() == paused, "Unpowered local repair restores: " + problem)
	_bay_outage(state, dock, false)
	state.advance(float(State.Warehouse.LOCAL_REPAIR_SECONDS - 1))
	check.call(state.export_state().warehouse.faults[target] and state.material_status_for(target) == State.MaterialOrder.LOCAL_STAGED, "Local installation consumes nothing early")
	state.advance(1.0)
	var installed := state.export_state()
	check.call(not installed.warehouse.faults[target] and installed.warehouse.replacement_scrap == units and installed.warehouse.local_inspections[target].repair.success and state.material_for_target(target) == null, "Supplied dock installs parts, consumes lot and retains removed assembly")
	if problem.is_empty():
		_bay_outage(copy, dock, false)
		copy.advance(float(State.Warehouse.LOCAL_REPAIR_SECONDS))
		check.call(copy.export_state() == installed, "Local installation deterministic after restore")
	state.advance(10.0)
	check.call(state.export_state().warehouse.replacement_scrap == units, "Removed assembly generated exactly once")
	if depot:
		check.call(state.emergency_material.export_state().depot_input == units and state.emergency_material.export_state().depot_returned == 0 and state.warehouse.reclamation_capacity_inputs().stored[category] == stock, "Installed depot lot retains exact strategic input and untouched warehouse stock")
	if not emergency:
		_check_dock_scrap(check, state)
	session.free()

# Branch the real delivery at its handoff. The original branch retains the
# power outage and tests delayed installation plus independent collection.
static func _check_combined_delivery_scrap(check: Callable, snapshot: Dictionary, dock: String, drone: String) -> void:
	var state := State.new(Fixture.new())
	var problem := state.restore_candidate(snapshot)
	check.call(problem.is_empty(), "Combined delivery handoff restores: " + problem)
	if not problem.is_empty():
		return
	_bay_outage(state, dock, false)
	for id in [State.Reclamation.IMP, State.Reclamation.RCL]:
		var machine: Dictionary = state.reclamation.export_state().machines[id]
		if machine.enabled and not machine.shutdown:
			check.call(state.reclamation.set_enabled(id, false), "Combined collection isolates powered reclamation " + id)
	state.refresh_communications_power()
	var before_observation := state.export_state()
	var service := state.logistics_readings()
	if service.bays[Logistics.REPAIR_BAY].available:
		var wait := {}
		for row in service.bays[Logistics.REPAIR_BAY].slots:
			if row.id == drone:
				wait = row
		check.call(wait.get("phase") == "INSTALL WAIT" and wait.get("phase_remaining") == 10, "Reported local handoff projects actual installation wait boundary")
	check.call(service.operations.local_install == "INSTALLING" and state.export_state() == before_observation, "Reported local installation is distinct from active field tasks and projection is read-only")
	state.advance(9.0)
	check.call(state.export_state().delivery_scrap.is_empty() and state.warehouse.replacement_scrap_units() == 0, "No scrap before supplied installation")
	state.advance(1.0)
	var selected := state.export_state()
	var units := State.Warehouse.REPLACEMENT_UNITS
	var category := State.Warehouse.REPLACEMENT_CATEGORY
	var record: Dictionary = selected.delivery_scrap
	check.call(record.get("drone") == drone and record.get("phase") == "PICKUP" and selected.dock_scrap.is_empty() and selected.warehouse.replacement_scrap == units and selected.logistics.missions[drone].remaining == 80, "Delivery drone claims new scrap without a second sortie")
	if record.is_empty():
		return
	var copy := State.new(Fixture.new())
	problem = copy.restore_candidate(selected)
	check.call(problem.is_empty(), "Combined route commitment restores: " + problem)
	var bad := selected.duplicate(true)
	bad.delivery_scrap = {}
	check.call(State.new(Fixture.new()).restore_candidate(bad) == "INCONSISTENT DELIVERY SCRAP CUSTODY", "Reject missing combined collection record")
	state.advance(9.0)
	check.call(state.warehouse.replacement_scrap_units() == units, "Combined pickup requires real handling time")
	state.advance(1.0)
	var picked := state.export_state()
	check.call(picked.delivery_scrap.phase == "CARRIED" and picked.warehouse.replacement_scrap == 0 and picked.logistics.missions[drone].remaining == Logistics.SCRAP_RETURN_SECONDS, "Delivery drone physically collects removed module")
	var inbound := state.reclamation_drone_return_reading()
	check.call(inbound.get("rows", []).size() == 1 and inbound.rows[0].drone == drone and inbound.rows[0].carried == units and inbound.rows[0].remaining == 40, "Combined delivery scrap route reports actual cargo and deposition countdown")
	var travel: Array = state.logistics_traffic_readings().travel
	check.call(travel.any(func(leg: Dictionary) -> bool: return leg.get("drone") == drone and leg.route == "SCRAP" and leg.get("cargo", false) and leg.progress == 0.0), "Combined scrap pickup activates actual loaded overview route")
	if problem.is_empty():
		copy.advance(10.0)
		check.call(copy.export_state() == picked, "Combined pickup deterministic across restore")
	state.advance(39.0)
	var prior := state.export_state()
	check.call(prior.delivery_scrap.phase == "CARRIED", "Combined cargo retained until hopper unloading")
	state.advance(1.0)
	var deposited := state.export_state()
	check.call(deposited.delivery_scrap.phase == "UNLOADED" and deposited.delivery_scrap.accepted + deposited.delivery_scrap.diverted == units and deposited.reclamation.raw[category] == prior.reclamation.raw[category] + deposited.delivery_scrap.accepted and deposited.logistics.missions[drone].remaining == Logistics.RETURN_SECONDS, "Same drone deposits scrap into passive hopper or depot")
	copy = State.new(Fixture.new())
	problem = copy.restore_candidate(deposited)
	check.call(problem.is_empty(), "Combined unloading restores: " + problem)
	state.advance(30.0)
	check.call(not state.logistics.has_mission(drone) and state.export_state().delivery_scrap == deposited.delivery_scrap and state.material_for_target(State.Warehouse.REPLACEMENT_TARGET) == null, "Combined sortie releases original delivery identity after return")
	if problem.is_empty():
		copy.advance(30.0)
		check.call(copy.export_state() == state.export_state(), "Combined return deterministic after restore")

static func _check_dock_scrap(check: Callable, state: State) -> void:
	check.call(state.reclamation.set_enabled(State.Reclamation.IMP, false) and state.reclamation.set_enabled(State.Reclamation.RCL, false), "Dock scrap fixture isolates powered intake and preparation")
	state.refresh_communications_power()
	for second in range(120):
		if not state.export_state().dock_scrap.is_empty():
			break
		state.advance(1.0)
	var launched := state.export_state()
	var record: Dictionary = launched.dock_scrap
	check.call(not record.is_empty() and record.get("phase") == "PICKUP" and launched.warehouse.replacement_scrap == State.Warehouse.REPLACEMENT_UNITS, "Idle repair drone autonomously claims dock scrap without early pickup")
	if record.is_empty() or record.get("phase") != "PICKUP":
		return
	var units: int = record.units
	var category := State.Warehouse.REPLACEMENT_CATEGORY
	var drone: String = record.drone
	var before_pickup: int = 39 - (state.scenario_seconds() - int(record.started_at))
	state.advance(float(before_pickup))
	var prior := state.export_state()
	check.call(prior.warehouse.replacement_scrap == units and prior.dock_scrap.phase == "PICKUP", "Dock scrap remains until real pickup")
	var waiting := state.reclamation_drone_return_reading()
	check.call(waiting.get("rows", []).size() == 1 and waiting.rows[0].phase == "AWAIT PICKUP" and waiting.rows[0].carried == 0 and waiting.rows[0].remaining == 41, "Committed scrap pickup is not counted as cargo")
	var copy := State.new(Fixture.new())
	var problem := copy.restore_candidate(prior)
	check.call(problem.is_empty(), "Dock pickup snapshot restores: " + problem)
	var bad := prior.duplicate(true)
	bad.dock_scrap = {}
	check.call(State.new(Fixture.new()).restore_candidate(bad) == "INCONSISTENT DOCK SCRAP CUSTODY", "Reject missing collection custody")
	state.advance(1.0)
	var picked := state.export_state()
	check.call(picked.warehouse.replacement_scrap == 0 and picked.dock_scrap.phase == "CARRIED" and picked.logistics.missions[drone].remaining == Logistics.SCRAP_RETURN_SECONDS, "Physical pickup transfers dock scrap into real drone custody")
	var inbound := state.reclamation_drone_return_reading()
	check.call(inbound.get("rows", []).size() == 1 and inbound.rows[0].carried == units and inbound.rows[0].remaining == 40 and inbound.rows[0].phase == "IN TRANSIT", "Actual autonomous pickup appears as inbound material")
	if problem.is_empty():
		copy.advance(1.0)
		check.call(copy.export_state() == picked, "Pickup deterministic across restore")
	state.advance(39.0)
	var unloading := state.export_state()
	check.call(unloading.dock_scrap.phase == "CARRIED" and unloading.reclamation.raw[category] == prior.reclamation.raw[category], "No early hopper receipt")
	var overflow_snapshot := unloading.duplicate(true)
	for kind in State.Reclamation.CATEGORIES:
		overflow_snapshot.reclamation.raw[kind] = 0
	overflow_snapshot.reclamation.raw["STRUCTURAL"] = State.Reclamation.RAW_CAPACITY
	var overflow := State.new(Fixture.new())
	problem = overflow.restore_candidate(overflow_snapshot)
	check.call(problem.is_empty(), "Full hopper collection snapshot restores: " + problem)
	if problem.is_empty():
		overflow.advance(1.0)
		check.call(overflow.export_state().dock_scrap.diverted == units and overflow.export_state().dock_scrap.accepted == 0, "Full hopper diverts dock scrap without blocking return")
		check.call(overflow.reclamation_drone_return_reading().get("recent_diverted", 0) == units, "Autonomous scrap diversion activates overflow indication")
	state.advance(1.0)
	var deposited := state.export_state()
	check.call(deposited.dock_scrap.phase == "UNLOADED" and deposited.dock_scrap.accepted + deposited.dock_scrap.diverted == units and deposited.reclamation.raw[category] == unloading.reclamation.raw[category] + deposited.dock_scrap.accepted and state.logistics.has_mission(drone), "Passive unloading accounts for every unit at 80 seconds")
	copy = State.new(Fixture.new())
	problem = copy.restore_candidate(deposited)
	check.call(problem.is_empty(), "Unloaded collection restores: " + problem)
	state.advance(30.0)
	check.call(not state.logistics.has_mission(drone) and state.export_state().dock_scrap == deposited.dock_scrap, "Collection returns at 110 seconds without repeated deposit")
	if problem.is_empty():
		copy.advance(30.0)
		check.call(copy.export_state() == state.export_state(), "Collection final approach deterministic across restore")

# Isolated custody failure branch; the installed fault does not normally
# invalidate its diagnosis during the autonomous delivery sortie.
static func _check_depot_failed_return(check: Callable) -> void:
	var warehouse := State.Warehouse.new()
	var order := State.MaterialOrder.new()
	var category := State.Warehouse.REPLACEMENT_CATEGORY
	var units := State.Warehouse.REPLACEMENT_UNITS
	var target := State.Warehouse.REPLACEMENT_TARGET
	var mission := {"order": 1, "drone": "RD-01", "supply_source": Logistics.SOURCE_DEPOT}
	check.call(warehouse.set_stored_for_scenario(category, 4) and order.begin_emergency(target, category, units, 0, warehouse, mission, 1), "Isolated failed depot delivery authorization")
	check.call(order.extract_emergency(warehouse, mission), "Failed delivery fixture picks up depot supplies")
	order.finish_work(false)
	check.call(order.live_order_status() == State.MaterialOrder.FAILED_RETURN and order.return_claim().is_empty() and order.export_state().depot_returned == 0, "Failed depot delivery retains unused cargo without MAT-01 claim")
	var saved := order.export_state()
	var copy := State.MaterialOrder.new()
	check.call(copy.restore_state(saved, warehouse, "BT-01", true), "Failed depot delivery custody restores")
	var wrong := mission.duplicate()
	wrong.order = 2
	check.call(not order.finish_depot_return(wrong) and order.export_state() == saved, "Foreign depot return rejected")
	check.call(order.finish_depot_return(mission) and copy.finish_depot_return(mission) and order.export_state() == copy.export_state() and order.export_state().depot_returned == units and not order.finish_depot_return(mission), "Depot handoff credits unused lot exactly once")
	order.finish_failed_return(true)
	check.call(order.live_order_status() == State.MaterialOrder.DEPOT_RETURNED, "Returned lot identity retained until bay arrival")
	order.finish_failed_return(false)
	check.call(not order.has_order() and order.export_state().depot_input == units and order.export_state().depot_returned == units and warehouse.emergency_available(category) == 4, "Failed depot return closes without warehouse changes")
