extends RefCounted
## Controlled counterpart: no normal-game cargo, station composition or UI.
const Plant = preload("res://simulation/logistics/reclamation_system.gd")
const Warehouse = preload("res://simulation/logistics/warehouse_system.gd")
const State = preload("res://simulation/station_state.gd")
const Session = preload("res://simulation/station_session.gd")
const Fleet = preload("res://simulation/logistics/logistics_system.gd")
const E := "ELECTRICAL"
const T := "ELECTRONIC"
const M := "MECHANICAL"
const P1 := "PRC-01"
const P2 := "PRC-02"

static func _counts(n: int) -> Dictionary:
	var result := {}
	for category in Plant.CATEGORIES:
		result[category] = n
	return result

static func _supply(owner: Plant, shed: Array = []) -> Dictionary:
	var result := {}
	for id in Plant.IDS:
		result[id] = 0.0 if id in shed else owner.requested_kw(id)
	return result

static func _tick(owner: Plant, stored: Dictionary, allowance: Dictionary, now: int, shed: Array = []) -> bool:
	return owner.reconcile(stored, allowance, _supply(owner, shed), now) and owner.advance_interval(_supply(owner, shed), now + 1)

static func _work(owner: Plant, id: String) -> Dictionary:
	return owner.export_state().machines[id].work

static func _seed_return(owner: Plant, category: String, units: int, now: int) -> bool:
	if owner.begin_return(category, units) != units:
		return false
	for i in range(5):
		if not owner.advance_interval(_supply(owner), now + i + 1):
			return false
	var job := owner.ready_handoff(Plant.IMP)
	return not job.is_empty() and owner.accept_handoff(Plant.IMP, job)

static func _check_admission_observations(check: Callable) -> void:
	var owner := Plant.new()
	var stored := _counts(80)
	var allowance := _counts(20)
	owner.reconcile(stored, allowance, _supply(owner), 0)
	var before := owner.export_state()
	var reading := owner.admission_observation(P1, stored, allowance, 36, _supply(owner), true, true)
	check.call(reading == {"reason": "MFG. DELAY", "remaining": 84}, "Reclamation idle assessment uses actual manufacturing deadline")
	check.call(owner.admission_observation(Plant.RCL, stored, allowance, 36, _supply(owner), true, true) == {"reason": "RAW HOPPER EMPTY"}, "Reclaimator reports empty raw hopper")
	check.call(owner.admission_observation(P1, stored, allowance, 36, _supply(owner), true, false) == {"reason": "WAREHOUSE NO DATA"}, "Reclamation does not disclose unobserved warehouse constraints")
	check.call(owner.admission_observation(P1, stored, allowance, 36, _supply(owner, [P1]), true, true).is_empty(), "Shed line has no live admission observation")
	check.call(owner.admission_observation(P1, _counts(100), _counts(0), 36, _supply(owner), true, true) == {"reason": "STOCK TARGET MET"}, "Reclamation full racks distinguished from commitments")
	check.call(owner.admission_observation(P1, stored, _counts(0), 36, _supply(owner), true, true) == {"reason": "STOCK COMMITTED"}, "Reclamation commitments distinguished from physical stock")
	check.call(owner.admission_observation(P1, stored, allowance, 120, _supply(owner, [Plant.IMP]), true, true) == {"reason": "IMPORT UNAVAILABLE"}, "Expired delay and unavailable import inhibit manufacture")
	check.call(owner.export_state() == before, "Admission diagnostics never mutate owner or reservations")

static func _check_annunciator_observations(check: Callable) -> void:
	var plant := Plant.new()
	var stored := _counts(100)
	var allowance := _counts(0)
	check.call(plant.begin_return(E, 1) == 1 and plant.fail_for_scenario(Plant.IMP), "Annunciator fixture retains committed import")
	var entry: Dictionary = plant.readings(_supply(plant), true).equipment[Plant.IMP]
	check.call(not entry.diagnosed_fault and not entry.strategic_feed_available, "Latent import fault inhibits observed feed without diagnosing it")
	for now in range(5):
		_tick(plant, stored, allowance, now)
	plant.reconcile(stored, allowance, _supply(plant), 5)
	entry = plant.readings(_supply(plant), true).equipment[Plant.IMP]
	check.call(entry.status == "ACTIVE" and entry.diagnosed_fault and not entry.strategic_feed_available and not entry.restoring_tooling, "Local repair retains independent diagnosed fault and feed inhibition")
	check.call(plant.set_enabled(Plant.IMP, false) and plant.fail_for_scenario(Plant.IMP, true), "Annunciator concurrent shutdown and tooling failure fixture")
	plant.reconcile(stored, allowance, _supply(plant), 5)
	entry = plant.readings(_supply(plant), true).equipment[Plant.IMP]
	check.call(entry.status == "SHUTDOWN" and entry.diagnosed_fault and entry.restoring_tooling and entry.shutdown_pending and not entry.enabled and not entry.strategic_feed_available, "Shutdown, fault and restoration remain independent")
	entry = plant.readings(_supply(plant, [Plant.IMP]), true).equipment[Plant.IMP]
	check.call(not entry.has("diagnosed_fault") and not entry.has("restoring_tooling") and not entry.enabled and not entry.strategic_feed_available, "Shed telemetry hides live fault and restoration but retains command intent and feed unavailability")
	var routine := Plant.new()
	routine.reconcile(stored, allowance, _supply(routine), 300)
	entry = routine.readings(_supply(routine), true).equipment[Plant.IMP]
	check.call(entry.status == "ACTIVE" and not entry.strategic_feed_available and not entry.diagnosed_fault, "Routine import check inhibits strategic feed without a fault")
	for now in range(300, 305):
		_tick(routine, stored, allowance, now)
	entry = routine.readings(_supply(routine), true).equipment[Plant.IMP]
	check.call(entry.strategic_feed_available, "Strategic feed observation recovers after routine check")

static func run(check: Callable) -> void:
	_check_admission_observations(check)
	_check_annunciator_observations(check)
	var owner := Plant.new()
	var stored := _counts(100)
	var allowance := _counts(0)
	var total := 0.0
	for id in Plant.IDS:
		total += owner.requested_kw(id)
	check.call(is_equal_approx(total, 7.0), "Reclamation installed-definition standby total")
	var initial := owner.export_state()
	var impossible_shutdown := initial.duplicate(true)
	impossible_shutdown.machines[Plant.IMP].shutdown = true
	check.call(not owner.restore_state(impossible_shutdown, 0) and owner.export_state() == initial, "Reclamation rejects empty pending shutdown atomically")
	check.call(not owner.set_enabled("UNKNOWN", false) and not owner.set_policy(0, M) and owner.begin_return(E, 0) == 0 and not owner.advance_interval({}, 1) and owner.export_state() == initial, "Reclamation invalid command/allocation leaves state unchanged")
	check.call(_seed_return(owner, E, 1, 0), "Reclamation timed return acceptance")
	for now in range(5, 10):
		check.call(_tick(owner, stored, allowance, now), "Reclamation credit-only interval")
	var state := owner.export_state()
	check.call(state.raw[E] == 0 and state.prepared[E] == 0 and state.credit[E] == 3, "Reclamation one raw unit retains fractional credit")
	check.call(_seed_return(owner, E, 7, 10), "Reclamation second return")
	for now in range(15, 20):
		_tick(owner, stored, allowance, now)
	state = owner.export_state()
	check.call(state.prepared[E] == 6 and state.credit[E] == 0 and state.raw[E] == 0, "Reclamation partitioned yield exact")
	stored[E] = 90
	allowance[E] = 10
	check.call(owner.set_policy(0, E) and owner.set_enabled(Plant.IMP, false), "Reclamation manual concentration and independent import isolation")
	check.call(_tick(owner, stored, allowance, 20), "Reclamation fast admission")
	check.call(_work(owner, P1).units == 5 and _work(owner, P2).units == 1 and owner.committed_output(E) == 6, "Reclamation concurrent lines reserve distinct prepared feed")
	var saved := owner.export_state()
	var restored := Plant.new()
	check.call(restored.restore_state(saved, 21) and restored.export_state() == saved, "Reclamation restores committed batches")
	var bad := saved.duplicate(true)
	bad.prepared[E] = 0
	check.call(not restored.restore_state(bad, 21) and restored.export_state() == saved, "Reclamation rejects overclaimed prepared feed atomically")
	for now in range(21, 40):
		check.call(_tick(owner, stored, allowance, now) and _tick(restored, stored, allowance, now), "Reclamation continuation interval")
	check.call(owner.export_state() == restored.export_state() and owner.export_state().finished[E] == 6, "Reclamation exact restored continuation and passive finished staging")
	check.call(owner.begin_export(), "Reclamation handoff admission")
	for now in range(40, 45):
		_tick(owner, stored, allowance, now)
	var handoff := owner.ready_handoff(Plant.EXP)
	check.call(handoff.get("units") == 6 and owner.committed_output(E) == 6, "Reclamation ready handoff retains source stock")
	check.call(owner.accept_handoff(Plant.EXP, handoff) and not owner.accept_handoff(Plant.EXP, handoff), "Reclamation acceptance exactly once")
	check.call(owner.complete_export({"category": E, "units": 6, "serial": handoff.serial}), "Reclamation destination confirms exact release identity")
	# Fixture destination accounts for the received material immediately.
	stored[E] = 96
	allowance[E] = 4
	for now in range(45, 140):
		_tick(owner, stored, allowance, now)
	check.call(_work(owner, P1).is_empty() and _work(owner, P2).is_empty(), "Reclamation no manufacture without IMP")
	check.call(owner.set_enabled(Plant.IMP, true), "Reclamation import recovery")
	_tick(owner, stored, allowance, 140)
	var strategic := _work(owner, P1)
	check.call(strategic.get("mode") == "STRATEGIC" and strategic.get("units") == 4 and owner.committed_output(E) == 4, "Reclamation expired delay and global allowance bound")
	var remaining: int = strategic.get("remaining", -1)
	_tick(owner, stored, allowance, 141, [Plant.IMP])
	check.call(_work(owner, P1).get("remaining") == remaining and owner.requested_kw(P1) == 12.0, "Reclamation strategic dependency shedding retains active demand and progress")
	check.call(owner.set_enabled(P1, false) and owner.set_enabled(P1, true), "Reclamation pending shutdown cancel")
	check.call(owner.fail_for_scenario(P1) and owner.fail_for_scenario(P1, true), "Reclamation combined latent failure")
	var now := 142
	for i in range(335):
		_tick(owner, stored, allowance, now + i)
	state = owner.export_state()
	check.call(not state.machines[P1].primary_fault and not state.machines[P1].tooling_fault and state.machines[P1].work.remaining == remaining, "Reclamation protected tooling-first recovery preserves batch")
	check.call(state.machines[P1].repair_at == now + 335, "Reclamation exact recovery duration")
	for i in range(remaining):
		_tick(owner, stored, allowance, now + 335 + i)
	check.call(owner.export_state().finished[E] == 4, "Reclamation resumes interrupted manufacture")
	check.call(owner.begin_export(), "Reclamation remaining handoff")
	now += 335 + remaining
	for i in range(5):
		_tick(owner, stored, allowance, now + i)
	handoff = owner.ready_handoff(Plant.EXP)
	check.call(owner.accept_handoff(Plant.EXP, handoff), "Reclamation final accepted handoff")
	stored[E] = 100
	allowance[E] = 0
	_tick(owner, stored, allowance, now + 5)
	state = owner.export_state()
	check.call(state.policy[0] == "AUTO" and state.deadline[E] == -1, "Reclamation actual full stock releases override and cycle")
	stored[E] = 99
	allowance[E] = 1
	_tick(owner, stored, allowance, now + 6)
	check.call(owner.export_state().policy[0] == "AUTO" and owner.export_state().deadline[E] == now + 126, "Reclamation later deficit starts fresh cycle without priority resurrection")

	var fairness := Plant.new()
	stored = _counts(80)
	allowance = _counts(20)
	check.call(fairness.set_enabled(P2, false), "Reclamation single-line fixture")
	for time in range(121):
		_tick(fairness, stored, allowance, time)
	check.call(_work(fairness, P1).get("category") == E, "Reclamation AUTO initial deterministic assignment")
	for time in range(121, 181):
		_tick(fairness, stored, allowance, time)
	check.call(_work(fairness, P1).get("category") == T, "Reclamation AUTO surviving line alternates")
	# Separate fixture exercises bounded staging and raw overflow, independent
	# of real station sources and warehouse recipients.
	var overflow := Plant.new()
	for i in range(20):
		check.call(_seed_return(overflow, M, 10, i * 5), "Reclamation raw hopper chunk")
	check.call(overflow.begin_return(M, 10) == 10, "Reclamation full hopper selects diversion")
	for time in range(100, 105):
		overflow.advance_interval(_supply(overflow), time + 1)
	var diverted := overflow.ready_handoff(Plant.IMP)
	check.call(diverted.get("mode") == "DIVERT" and overflow.accept_handoff(Plant.IMP, diverted) and overflow.export_state().raw[M] == 200 and overflow.export_state().credit[M] == 0, "Reclamation overflow does not create recovery credit")

	var replay := Plant.new()
	check.call(replay.begin_return(E, 1) == 1, "Reclamation first identical return")
	for i in range(5):
		replay.advance_interval(_supply(replay), i + 1)
	var old_handoff := replay.ready_handoff(Plant.IMP)
	check.call(replay.accept_handoff(Plant.IMP, old_handoff), "Reclamation first return accepted")
	check.call(replay.begin_return(E, 1) == 1, "Reclamation repeated identical return")
	for i in range(5):
		replay.advance_interval(_supply(replay), i + 6)
	var new_handoff := replay.ready_handoff(Plant.IMP)
	check.call(not replay.accept_handoff(Plant.IMP, old_handoff) and replay.accept_handoff(Plant.IMP, new_handoff)
		and replay.export_state().raw[E] == 2, "Reclamation stale acceptance cannot consume newer identical cargo")

	var blocked := Plant.new()
	stored = _counts(80)
	allowance = _counts(20)
	check.call(blocked.set_enabled(Plant.EXP, false) and blocked.set_policy(0, E), "Reclamation export isolated, manual priority")
	for time in range(121):
		_tick(blocked, stored, allowance, time)
	check.call(_work(blocked, P1).get("category") == E and _work(blocked, P2).get("category") == E, "Reclamation manual pair concentration")
	check.call(blocked.set_enabled(P1, false), "Reclamation pending shutdown during active production")
	var pending := blocked.export_state()
	check.call(pending.machines[P1].shutdown and pending.machines[P1].enabled, "Reclamation safe shutdown retains active job")
	for time in range(121, 180):
		_tick(blocked, stored, allowance, time)
	state = blocked.export_state()
	check.call(not state.machines[P1].enabled and state.finished[E] == 10 and not blocked.begin_export(), "Reclamation blocked export permits completed output and safe shutdown")
	for time in range(180, 240):
		_tick(blocked, stored, allowance, time)
	check.call(blocked.committed_output(E) == 10 and _work(blocked, P2).is_empty(), "Reclamation full staging blocks new work without deleting output")
	var saturated := blocked.export_state()
	var invalid := saturated.duplicate(true)
	invalid.finished[E] += 1
	check.call(not blocked.restore_state(invalid, 240) and blocked.export_state() == saturated, "Reclamation rejects aggregate staging overflow")
	check.call(blocked.set_enabled(Plant.EXP, true) and blocked.begin_export(), "Reclamation restored export can dispatch")
	for time in range(240, 245):
		_tick(blocked, stored, allowance, time)
	var release := blocked.ready_handoff(Plant.EXP)
	check.call(blocked.accept_handoff(Plant.EXP, release), "Reclamation releases actual staged capacity")
	# Fixture warehouse accepts the released batch and charges its capacity.
	var category: String = release.get("category", E)
	var units: int = release.get("units", 0)
	stored[category] += units
	allowance[category] -= units
	# Cover all outstanding Electrical allowance while leaving physical
	# stock deficient, so the latched override must serve Electronic.
	allowance[E] = blocked.committed_output(E)
	_tick(blocked, stored, allowance, 245)
	check.call(_work(blocked, P2).get("category") == T and blocked.export_state().policy[0] == E, "Reclamation blocked priority serves other category without clearing latch")

static func run_station(check: Callable) -> void:
	var station := State.new()
	var initial := station.export_state()
	check.call(is_equal_approx(station.electrical.consumer_reading("RESIDUAL").requested_kw, 72.0)
		and is_equal_approx(station.electrical.readings().demand_kw, 122.0), "Reclamation replaces exactly seven nominal residual kW")
	for id in Plant.IDS:
		var consumer := station.electrical.consumer_reading(id)
		check.call(consumer.feeder_id == Plant.DEFAULT_FEEDER and consumer.priority == Plant.consumer_priority(id)
			and consumer.requested_kw == Plant.STANDBY[id] and consumer.minimum_kw == consumer.requested_kw,
			"Reclamation registered consumer " + id)
	check.call(station.reclamation.export_state().deadline[E] == station.scenario_seconds() + Plant.DELAY, "Reclamation installed cycle latches at initial physical deficit")
	station.advance(0.5)
	check.call(station.reclamation.export_state() == initial.reclamation, "Reclamation fractional advance does not spend work")
	station.advance(0.5)
	var before := station.reclamation.export_state()
	var reading := station.reclamation_readings()
	check.call(reading.production_available and reading.raw.get("total") == 0 and reading.equipment[P1].reporting,
		"Normal reclamation exposes powered telemetry without fabricated raw feed")
	reading.raw.counts[E] = 77
	check.call(station.reclamation.export_state() == before, "Reclamation detached stock observations")
	var snapshot := station.export_state()
	var restored := State.new()
	var problem := restored.restore_candidate(snapshot)
	check.call(problem.is_empty() and restored.export_state() == snapshot, "Reclamation installed owner save round trip: " + problem)
	if problem.is_empty():
		station.advance(118.0)
		restored.advance(118.0)
		check.call(station.export_state() == restored.export_state() and station.reclamation.committed_output(E) == 0,
			"Normal reclamation respects the manufacturing delay")
	var corrupt := station.export_state()
	corrupt.reclamation.raw[E] = Plant.RAW_CAPACITY + 1
	check.call(not State.new().restore_candidate(corrupt).is_empty(), "Reclamation rejects raw capacity overflow")
	corrupt = station.export_state()
	corrupt.reclamation.credit[E] = 4
	check.call(not State.new().restore_candidate(corrupt).is_empty(), "Reclamation malformed saved credit rejected")
	# Actual electrical isolation, not a fake local power state. FDR-02
	# may be supplied by this point in the station fixture.
	check.call(station.electrical.set_connected("FDR-02", false) or not station.electrical.readings().feeders[1].connected,
		"Reclamation explicitly isolates destination feeder")
	for id in Plant.IDS:
		check.call(station.electrical.assign_consumer(id, "FDR-02"), "Reclamation reassign consumer " + id)
	station.refresh_communications_power()
	reading = station.reclamation_readings()
	check.call(not reading.raw.reporting and not reading.raw.has("total") and not reading.prepared[E].has("stored")
		and not reading.finished.has("total") and not reading.equipment[P1].has("work"), "Reclamation absent reporting never presents false zero stock or hidden work")
	var session := Session.new()
	var live := session.state
	check.call(session.reclamation_command("disable", P1).accepted and session.state.reclamation.requested_kw(P1) == 0.0,
		"Reclamation validated operator shutdown")
	check.call(session.reclamation_command("enable", P1).accepted and session.reclamation_command("policy", "PRC", E).accepted,
		"Reclamation validated enable and pair policy")
	check.call(not session.reclamation_command("policy", "FAB", E).accepted and not session.reclamation_command("fault", P1).accepted,
		"Reclamation rejects incompatible category and scenario mutation")
	session.set_config_paused(true)
	check.call(not session.reclamation_command("disable", P1).accepted, "Reclamation CONFIG pause rejects operator command")
	var live_snapshot := live.export_state()
	var started := session.start_logistics_debug("reclamation")
	check.call(started, "Reclamation isolated supplied material fixture")
	if started:
		check.call(session.state != live and session.state.reclamation_readings().production_available,
			"Reclamation source fixture remains detached from normal station")
		session.set_config_paused(false)
		_check_transfer(session.state, check)
		session.set_config_paused(true)
		check.call(not session.save_game(0).ok, "Isolated fixture cannot write gameplay files")
		check.call(session.end_logistics_debug() and session.state == live and live.export_state() == live_snapshot,
			"Reclamation developer fixture restores original station exactly")
	session.free()
	_check_normal_production(check)
	_check_return_lot(check)
	_check_external_service(check)
	_check_delayed_inspection_authorization(check)
	_check_telemetry_investigation(check)


# Isolated real station, actual power and existing handler/receiving paths.
# Deliberately inhibit the receiver before the first release, then exercise
# its claim transfer, outage, cancellation and repeated admission.
static func _check_active_restore(station: State, check: Callable, phase: String) -> void:
	var snapshot := station.export_state()
	var restored := State.new()
	var problem := restored.restore_candidate(snapshot)
	check.call(problem.is_empty() and restored.export_state() == snapshot, "Active carrier restore " + phase + ": " + problem)
	if problem.is_empty():
		var counterpart := State.new()
		if counterpart.restore_candidate(snapshot).is_empty():
			restored.advance(12.0)
			for second in range(12):
				counterpart.advance(1.0)
			check.call(restored.export_state() == counterpart.export_state(), "Active carrier continuation " + phase)
	var invalid := snapshot.duplicate(true)
	invalid.reclamation_transfer.serial += 1
	var rejected := State.new()
	check.call(not rejected.restore_candidate(invalid).is_empty(), "Reject mismatched export identity " + phase)
	invalid = snapshot.duplicate(true)
	invalid.reclamation_transfer = {}
	rejected = State.new()
	check.call(not rejected.restore_candidate(invalid).is_empty(), "Reject missing carrier with outstanding evidence " + phase)

static func _check_transfer(station: State, check: Callable) -> void:
	var warehouse := station.warehouse
	check.call(warehouse.set_enabled(Warehouse.RECEIVING, false), "Transfer fixture isolates warehouse receiving")
	station.refresh_communications_power()
	for second in range(80):
		if not station._reclamation_transfer.is_empty():
			break
		station.advance(1.0)
	var cargo: Dictionary = station._reclamation_transfer.duplicate()
	check.call(not cargo.is_empty(), "Real production releases a carrier consignment")
	if cargo.is_empty():
		return
	var category: String = cargo.category
	var units: int = cargo.units
	var serial: int = cargo.serial
	var initial_stored: int = warehouse.reclamation_capacity_inputs().stored[category]
	check.call(cargo.remaining == State.RECLAMATION_TRANSIT_SECONDS and units > 0 and units <= 10,
		"Export release starts full transit time and bounded cargo")
	var observed := station.logistics_traffic_readings().get("stock_transfer", {}) as Dictionary
	check.call(observed.get("phase") == "IN TRANSIT" and observed.get("progress") == 0.0, "Overview observes actual carrier release")
	_check_active_restore(station, check, "transit")
	var allowance: Dictionary = warehouse.reclamation_capacity_inputs()
	check.call(station._reclamation_capacity_inputs().allowance[category] == allowance.allowance[category] - units,
		"In-transit cargo retains its external warehouse capacity claim")
	station.advance(float(State.RECLAMATION_TRANSIT_SECONDS - 1))
	check.call(station._reclamation_transfer.get("remaining") == 1 and warehouse.receiving_handoff().is_empty(),
		"Transit spends only subsequent elapsed seconds")
	station.advance(1.0)
	check.call(station._reclamation_transfer.get("remaining") == 0 and station._reclamation_transfer.get("serial") == serial
		and warehouse.receiving_handoff().is_empty(), "Carrier waits at unavailable receiver without losing custody")
	observed = station.reclamation_transfer_reading()
	check.call(observed.get("phase") == "WAIT RECEIPT" and observed.get("progress") == 1.0, "Overview observes actual arrival and waiting")
	_check_active_restore(station, check, "waiting")
	check.call(warehouse.set_enabled(Warehouse.RECEIVING, true), "Transfer fixture restores receiving")
	# An untagged admission cannot consume the carrier/plant commitments.
	var free: int = station._reclamation_capacity_inputs().allowance[category] - station.reclamation.committed_output(category)
	check.call(not station._allow_warehouse_receipt(category, free + 1, 0), "Competing receipt cannot consume committed rack capacity")
	check.call(not warehouse.begin_receipt(category, units, serial + 1), "Reject foreign tagged receipt at actual receiving boundary")
	station.refresh_communications_power()
	var receipt := warehouse.receiving_handoff()
	check.call(receipt == {"category": category, "units": units, "source_serial": serial},
		"Receiver reserves only matching identified cargo")
	check.call(station._reclamation_capacity_inputs().allowance[category] == warehouse.reclamation_capacity_inputs().allowance[category],
		"Receiver reservation replaces rather than duplicates external claim")
	if receipt.is_empty():
		return
	station.advance(1.0)
	check.call(warehouse.receiving_handoff() == receipt and station._reclamation_transfer.get("serial") == serial,
		"First receipt second cannot create physical warehouse custody")
	_check_active_restore(station, check, "receiving")
	check.call(warehouse.set_enabled(Warehouse.RECEIVING, false), "Transfer fixture interrupts receipt")
	station.refresh_communications_power()
	station.advance(3.0)
	check.call(warehouse.receiving_handoff() == receipt and station._reclamation_transfer.get("serial") == serial,
		"Unavailable receiver freezes receipt with source cargo retained")
	observed = station.reclamation_transfer_reading()
	check.call(observed.get("phase") == "RECEIPT PAUSED", "Overview observes interrupted receiving")
	var before_observation := station.export_state()
	check.call(station.reclamation_transfer_reading() == observed and station.export_state() == before_observation, "Overview transfer observation is detached and pure")
	_check_active_restore(station, check, "paused receipt")
	check.call(warehouse.cancel_handoff(Warehouse.RECEIVING), "Transfer fixture cancels interrupted receipt")
	station.refresh_communications_power()
	check.call(warehouse.receiving_handoff().is_empty() and station._reclamation_transfer.get("serial") == serial
		and station._reclamation_capacity_inputs().allowance[category] == warehouse.reclamation_capacity_inputs().allowance[category] - units,
		"Canceled receipt restores external claim without losing cargo")
	check.call(warehouse.set_enabled(Warehouse.RECEIVING, true), "Transfer fixture restores receiver for retry")
	station.refresh_communications_power()
	check.call(warehouse.receiving_handoff() == receipt, "Receipt retry uses the same source identity")
	station.advance(1.0)
	check.call(warehouse.receiving_handoff() == receipt, "Canceled receipt restarts full receiving duration")
	station.advance(1.0)
	check.call(warehouse.receiving_handoff().is_empty() and station._reclamation_transfer.get("serial", -1) != serial
		and warehouse.reclamation_capacity_inputs().stored[category] == initial_stored,
		"Actual receipt retires carrier custody exactly once without instantaneous shelving")
	var stored := false
	for second in range(80):
		if int(warehouse.reclamation_capacity_inputs().stored[category]) >= initial_stored + units:
			stored = true
			break
		station.advance(1.0)
	check.call(stored, "Ordinary warehouse handler shelves received reclamation cargo")

# Normal production starts with no returned cargo and uses actual depot feed.
# Provide the existing third train and prioritize logistics in this explicit
# test to exercise all categories without relying on battery endurance.
static func _check_normal_production(check: Callable) -> void:
	var station := State.new()
	check.call(station.electrical.set_generator_running_for_scenario("GT-03", true)
		and station.electrical.set_connected("GT-03", true)
		and station.electrical.set_feeder_priority("FDR-03", 1), "Commissioning fixture supplies the ordinary plant")
	station.refresh_communications_power()
	station.advance(float(Plant.DELAY - 1))
	var saved := station.export_state()
	check.call(saved.reclamation.finished == _counts(0) and saved.reclamation.next_handoff == 1, "Normal plant creates no cargo before strategic delay")
	station.advance(1.0)
	var active: Dictionary = station.export_state().reclamation
	var strategic := false
	for id in Plant.LINES:
		strategic = strategic or active.machines[id].work.get("mode") == "STRATEGIC"
	check.call(strategic, "Normal plant admits strategic production without fixture returns")
	var active_line := ""
	for id in Plant.LINES:
		if active.machines[id].work.get("mode") == "STRATEGIC":
			active_line = id
			break
	if not active_line.is_empty():
		var before: Dictionary = active.machines[active_line].work
		check.call(station.electrical.set_connected("FDR-03", false), "Commissioning fixture interrupts plant feeder")
		station.refresh_communications_power()
		station.advance(3.0)
		check.call(_work(station.reclamation, active_line) == before, "Normal strategic batch retains committed work through outage")
		check.call(station.electrical.set_connected("FDR-03", true), "Commissioning fixture restores plant feeder")
		station.refresh_communications_power()
	var saw_cargo := false
	for second in range(180):
		station.advance(1.0)
		if not station._reclamation_transfer.is_empty():
			saw_cargo = true
			break
	check.call(saw_cargo, "Normal production releases real carrier cargo")
	if saw_cargo:
		var snapshot := station.export_state()
		var restored := State.new()
		var problem := restored.restore_candidate(snapshot)
		check.call(problem.is_empty() and restored.export_state() == snapshot, "Normal active cargo save/restore: " + problem)
		if problem.is_empty():
			station.advance(30.0)
			restored.advance(30.0)
			check.call(station.export_state() == restored.export_state(), "Normal active cargo continuation matches original")
	var valid := true
	for interval in range(30):
		station.advance(60.0)
		var capacity := station._reclamation_capacity_inputs()
		valid = valid and station.reclamation.valid_station_boundary(capacity.stored, capacity.allowance, true)
		if capacity.stored == _counts(Warehouse.Inventory.CAPACITY):
			break
	var final := station.export_state()
	check.call(valid and final.warehouse.inventory.stored == _counts(Warehouse.Inventory.CAPACITY), "Normal sustained production fills all four racks without overcommitment")
	check.call(final.reclamation.raw == _counts(0) and final.reclamation.prepared == _counts(0) and final.reclamation.credit == _counts(0), "Normal strategic production does not invent reclaimed feed")
	if final.warehouse.inventory.stored == _counts(Warehouse.Inventory.CAPACITY):
		var serial: int = final.reclamation.next_handoff
		station.advance(125.0)
		check.call(station.reclamation.export_state().next_handoff == serial and station._reclamation_transfer.is_empty(), "Full warehouse stops further production and export")

# Controlled source custody; disable preparation so raw saturation is stable.
static func _check_return_lot(check: Callable) -> void:
	var station := State.new()
	check.call(station.reclamation.set_enabled(Plant.RCL, false), "Return lot fixture isolates preparation")
	station.refresh_communications_power()
	for units in [100, 95]:
		check.call(station.stage_reclamation_return_for_scenario(M, units), "Stage bounded terminal return lot")
		station.refresh_communications_power()
		for second in range(60):
			if station._reclamation_return.is_empty():
				break
			station.advance(1.0)
		check.call(station._reclamation_return.is_empty(), "Large return lot accepts successive timed chunks")
	check.call(station.reclamation.export_state().raw[M] == 195, "Return lot fills raw hopper with exactly accepted units")
	check.call(not station.stage_reclamation_return_for_scenario(M, State.RETURN_LOT_CAPACITY + 1), "Oversized terminal lot rejected")
	check.call(station.stage_reclamation_return_for_scenario(E, 25), "Stage mixed acceptance and overflow lot")
	check.call(not station.stage_reclamation_return_for_scenario(M, 1), "Occupied return terminal rejects second lot")
	station.refresh_communications_power()
	var pending := station.export_state()
	check.call(pending.reclamation_return.units == 25 and pending.reclamation_return.claim.get("units") == 5 and pending.reclamation_return.claim.get("mode") == "RETURN", "Partial hopper space reserved without source debit")
	station.advance(4.0)
	check.call(station._reclamation_return.get("units") == 25 and station.reclamation.export_state().raw[E] == 0, "Return custody remains at source before fifth supplied second")
	station.advance(1.0)
	var overflow := station.export_state()
	check.call(overflow.reclamation.raw[E] == 5 and overflow.reclamation_return.get("units") == 20 and overflow.reclamation_return.claim.get("mode") == "DIVERT", "Partial acceptance debits source exactly once and admits overflow")
	station.advance(2.0)
	check.call(station.electrical.set_connected("FDR-03", false), "Interrupt supplied diversion")
	station.refresh_communications_power()
	var paused := station.export_state()
	station.advance(4.0)
	check.call(station._reclamation_return == paused.reclamation_return and _work(station.reclamation, Plant.IMP) == paused.reclamation.machines[Plant.IMP].work, "Interrupted diversion retains exact cargo and progress")
	var snapshot := station.export_state()
	var restored := State.new()
	var problem := restored.restore_candidate(snapshot)
	check.call(problem.is_empty() and restored.export_state() == snapshot, "Active return/diversion restore: " + problem)
	var bad := snapshot.duplicate(true)
	bad.reclamation_return = {}
	check.call(not State.new().restore_candidate(bad).is_empty(), "Reject orphaned import claim")
	bad = snapshot.duplicate(true)
	bad.reclamation_return.claim.serial += 1
	check.call(not State.new().restore_candidate(bad).is_empty(), "Reject mismatched import serial")
	check.call(station.electrical.set_connected("FDR-03", true), "Restore diversion supply")
	station.refresh_communications_power()
	station.advance(3.0)
	check.call(station._reclamation_return.get("units") == 10 and station.reclamation.export_state().raw[E] == 5, "Completed diversion retires only its chunk, never creates raw feed")
	station.advance(5.0)
	check.call(station._reclamation_return.is_empty() and station.reclamation.export_state().raw[M] == 195 and station.reclamation.export_state().raw[E] == 5 and station.reclamation.export_state().credit == _counts(0), "All excess diverted without recovery credit or phantom inventory")
	if problem.is_empty():
		restored.electrical.set_connected("FDR-03", true)
		restored.refresh_communications_power()
		restored.advance(8.0)
		check.call(station.export_state() == restored.export_state(), "Return/diversion restored continuation exactly matches original")

# Exercise the existing actual service mission and receipt path. The
# protected restoration is deliberately still incomplete at drone arrival.
static func _check_external_service(check: Callable) -> void:
	var session := Session.new()
	var state := session.state
	var target := Plant.RCL
	check.call(target not in state.routine_service_targets() and not state.equipment_service_authorization("INSPECT", target, state.scenario_seconds()), "Healthy reclamation tooling excludes external duty")
	check.call(state.reclamation.fail_for_scenario(target, true) and state.reclamation.fail_for_scenario(target), "Combined reclamation fault fixture")
	state.refresh_communications_power()
	check.call(target in state.routine_service_targets() and not state.equipment_service_authorization("REPAIR", target, state.scenario_seconds()), "Lost tooling coverage restores inspection but no latent repair authorization")
	var inspect := session.equipment_service_command("INSPECT", target)
	check.call(inspect.accepted, "External reclamation inspection dispatched")
	if inspect.accepted:
		session.advance(40.0)
		var evidence := state.reclamation.service_evidence(target)
		check.call(evidence.last.get("finding") == "PRIMARY + TOOLING FAULT", "External inspection receives both supported fault classes")
		var repair := session.equipment_service_command("REPAIR", target)
		check.call(repair.accepted, "Received tooling diagnosis authorizes repair")
		if repair.accepted:
			session.advance(20.0)
			var snapshot := state.export_state()
			var restored := State.new()
			var problem := restored.restore_candidate(snapshot)
			check.call(problem.is_empty() and restored.export_state() == snapshot, "Reclamation active external repair restore: " + problem)
			session.advance(20.0)
			var machine: Dictionary = state.reclamation.export_state().machines[target]
			check.call(not machine.tooling_fault and machine.primary_fault and machine.external.outcomes.get("REPAIR", {}).get("success", false), "Drone restores tooling first, retains primary fault")
			check.call(target not in state.routine_service_targets(), "Restored tooling removes redundant external routine coverage")
			var completed := state.export_state()
			var completed_restore := State.new()
			check.call(completed_restore.restore_candidate(completed).is_empty(), "Completed external repair retains valid clearing evidence")
			var missing_clear := completed.duplicate(true)
			missing_clear.reclamation.machines[target].cleared_at.TOOLING = -1
			missing_clear.reclamation.machines[target].cleared_at.PRIMARY = -1
			check.call(not State.new().restore_candidate(missing_clear).is_empty(), "Reject successful reclamation repair without physical clearing evidence")
			if problem.is_empty():
				restored.advance(20.0)
				check.call(restored.export_state() == state.export_state(), "Reclamation external mission deterministic continuation")
			# A field mission can finish while both its reporting bay and
			# local restoration are unpowered. Its physical clear must
			# survive save/restore before the outcome is received.
			var pending_station := State.new()
			if pending_station.restore_candidate(snapshot).is_empty():
				check.call(pending_station.electrical.set_connected("FDR-03", false), "Pending repair evidence fixture isolates reporting")
				pending_station.refresh_communications_power()
				pending_station.advance(20.0)
				var pending_snapshot := pending_station.export_state()
				var pending_success := false
				for report in pending_snapshot.logistics.pending_services:
					if report.target == target and report.kind == "REPAIR" and report.success:
						pending_success = true
				check.call(pending_success and not pending_snapshot.reclamation.machines[target].tooling_fault, "External repair clears tooling before pending report delivery")
				check.call(State.new().restore_candidate(pending_snapshot).is_empty(), "Pending successful repair restores with physical evidence")
				pending_snapshot.reclamation.machines[target].cleared_at.TOOLING = -1
				pending_snapshot.reclamation.machines[target].cleared_at.PRIMARY = -1
				check.call(not State.new().restore_candidate(pending_snapshot).is_empty(), "Reject pending successful reclamation repair without physical clearing evidence")
			else:
				check.call(false, "Pending repair evidence fixture restores in-flight mission")
			session.advance(35.0)
			machine = state.reclamation.export_state().machines[target]
			check.call(not machine.primary_fault and machine.repair_at >= 0, "Restored local tooling autonomously repairs primary fault")
	session.free()
	# Direct owner fixture: stale external diagnosis cannot repair a later
	# fault after local tooling restoration, even if the same class recurs.
	var plant := Plant.new()
	check.call(plant.fail_for_scenario(P1, true), "Tooling stale diagnosis fixture")
	check.call(plant.receive_service_inspection({"target": P1, "finding": "TOOLING FAULT", "acquired_at": 1}), "Receive tooling diagnosis")
	var stored := _counts(100)
	var allowance := _counts(0)
	for now in range(1, 301):
		_tick(plant, stored, allowance, now)
	check.call(plant.fail_for_scenario(P1, true) and not plant.complete_service_repair(P1, 320, 280), "Superseded tooling repair cannot fix unrelated recurring fault")


# Use the actual roster acquisition/receipt and station dispatch boundaries.
# Explicit acquisition calls are a controlled routine-attempt fixture, not a
# targeted inspection mission (which already has a pending outcome guard).
static func _check_delayed_inspection_authorization(check: Callable) -> void:
	var session := Session.new()
	var state := session.state
	var target := Plant.RCL
	check.call(session.reclamation_command("disable", target).accepted and state.reclamation.fail_for_scenario(target), "Delayed diagnosis fixture isolates primary-faulted equipment")
	state.advance(1.0)
	check.call(state.logistics._rota.acquire_target(target, state.scenario_seconds(), state._acquire_equipment_finding), "Acquire initial primary diagnosis")
	state.advance(1.0)
	check.call(state.reclamation.service_evidence(target).last.get("finding") == "PRIMARY FAULT", "Initial diagnosis received")
	check.call(state.reclamation.fail_for_scenario(target, true), "New tooling fault after received primary diagnosis")
	state.advance(1.0)
	check.call(state.logistics._rota.acquire_target(target, state.scenario_seconds(), state._acquire_equipment_finding), "Acquire undelivered combined diagnosis")
	var before := state.export_state()
	var preview := state.logistics.service_availability("REPAIR", target, state.scenario_seconds(), state.logistics_allocation(), state.equipment_service_authorization)
	check.call(preview == {"available": false, "reason": "TARGET STATUS UNCONFIRMED"}, "Pending routine diagnosis blocks repair preview without revealing finding")
	var other_preview := state.logistics.service_availability("REPAIR", Plant.IMP, state.scenario_seconds(), state.logistics_allocation(), func(_kind: String, _target: String, _now: int) -> bool: return true)
	check.call(other_preview.available, "Pending diagnosis does not block unrelated otherwise eligible target")
	var rejected := session.equipment_service_command("REPAIR", target)
	check.call(not rejected.accepted and rejected.message.contains("TARGET STATUS UNCONFIRMED") and state.export_state() == before, "Pending diagnosis rejects repair atomically")
	var restored := State.new()
	check.call(restored.restore_candidate(before).is_empty() and restored.export_state() == before, "Pending routine diagnosis restores before dispatch")
	# Construct an otherwise well-formed conflicting dispatch using the
	# shared owner's ordinary assignment path on a copy without the pending report.
	var detached := State.new()
	var clear := before.duplicate(true)
	clear.logistics.rota.pending.clear()
	if detached.restore_candidate(clear).is_empty():
		var dispatched := detached.logistics.request_service("REPAIR", target, detached.scenario_seconds(), detached.logistics_allocation(), detached.equipment_service_authorization)
		check.call(not dispatched.is_empty(), "Prior diagnosis would otherwise authorize repair")
		if not dispatched.is_empty():
			detached.refresh_communications_power()
			var corrupt := detached.export_state()
			check.call(State.new().restore_candidate(corrupt).is_empty(), "Control snapshot restores active repair without pending evidence")
			corrupt.logistics.rota.pending = before.logistics.rota.pending.duplicate(true)
			check.call(not State.new().restore_candidate(corrupt).is_empty(), "Restore rejects active repair with pending target diagnosis")
	else:
		check.call(false, "Prior diagnosis fixture restores")
	state.advance(1.0)
	restored.advance(1.0)
	check.call(state.export_state() == restored.export_state() and state.reclamation.service_evidence(target).last.get("finding") == "PRIMARY + TOOLING FAULT", "Delivered evidence and restored continuation agree")
	var repair := session.equipment_service_command("REPAIR", target)
	check.call(repair.accepted, "Received combined diagnosis permits new tooling-first dispatch")
	if repair.accepted:
		session.advance(40.0)
		var machine: Dictionary = state.reclamation.export_state().machines[target]
		check.call(not machine.tooling_fault and machine.primary_fault and machine.external.outcomes.get("REPAIR", {}).get("success", false), "Newly authorized repair clears tooling only")
	session.free()


# Real station, shared inspection acquisition/receipt and material-free repair.
static func _check_telemetry_investigation(check: Callable) -> void:
	var session := Session.new()
	var state := session.state
	var target := Plant.RCL
	check.call(state.electrical.set_generator_running_for_scenario("GT-03", true) and state.electrical.set_connected("GT-03", true) and state.electrical.set_feeder_priority("FDR-03", 1), "Telemetry fixture supplies reclamation")
	check.call(session.reclamation_command("disable", target).accepted and state.reclamation.fail_telemetry_for_scenario(), "Independent telemetry fixture while intentionally disabled")
	state.refresh_communications_power()
	state.advance(10.0)
	check.call(state.rcl_investigation_reading().is_empty(), "Intentional shutdown cannot initiate investigation")
	check.call(state.electrical.set_connected("FDR-02", false) and state.electrical.assign_consumer(target, "FDR-02") and session.reclamation_command("enable", target).accepted, "Telemetry fixture with shed supply")
	state.advance(10.0)
	check.call(state.rcl_investigation_reading().is_empty(), "Shed supply cannot initiate investigation")
	check.call(state.electrical.assign_consumer(target, Plant.DEFAULT_FEEDER), "Restore independent RCL supply")
	state.refresh_communications_power()
	var start := state.scenario_seconds()
	check.call(state.rcl_investigation_reading().get("phase") == "CONFIRMING" and not state.reclamation_readings().equipment[target].reporting and state.reclamation.local_coverage(target) and not state.equipment_service_authorization("REPAIR", target, start), "Powered loss is observed symptom, not diagnosis or primary fault")
	var pre := state.export_state()
	var copy := State.new()
	var problem := copy.restore_candidate(pre)
	check.call(problem.is_empty(), "Telemetry confirmation restores: " + problem)
	var bad := pre.duplicate(true)
	bad.rcl_investigation = {}
	check.call(State.new().restore_candidate(bad) == "INCONSISTENT RCL INVESTIGATION", "Reject missing powered-loss incident")
	# A separate branch tests capacity loss before dispatch and retry on
	# restoration, without inventing a reservation while waiting.
	if problem.is_empty():
		check.call(copy.electrical.assign_consumer(Fleet.INSPECTION_BAY, "FDR-02"), "Unavailable inspection bay fixture")
		copy.refresh_communications_power()
		copy.advance(5.0)
		var waiting := copy.export_state()
		check.call(copy.rcl_investigation_reading().get("phase") == "AWAITING CAPACITY" and waiting.logistics.next_order == pre.logistics.next_order, "Confirmed investigation waits without committing a drone")
		var waiting_copy := State.new()
		check.call(waiting_copy.restore_candidate(waiting).is_empty(), "Capacity-wait incident restores")
		check.call(copy.electrical.assign_consumer(Fleet.INSPECTION_BAY, Fleet.DEFAULT_FEEDER), "Restore dispatch supply")
		copy.refresh_communications_power()
		check.call(copy.logistics.inspection_activity(target) == "ASSIGNED", "Waiting investigation uses restored inspection capacity")
	# The machinery can still process damaged material; no live job readout.
	check.call(state.reclamation.deposit_damaged_components(M, 5).accepted == 5, "Controlled scrap input during telemetry outage")
	state.refresh_communications_power()
	state.advance(4.0)
	check.call(state.rcl_investigation_reading().get("phase") == "CONFIRMING" and state.logistics.inspection_activity(target).is_empty(), "No auto inspection before confirmation deadline")
	state.advance(1.0)
	var assigned := state.export_state()
	check.call(state.rcl_investigation_reading().get("phase") == "ASSIGNED" and state.logistics.inspection_activity(target) == "ASSIGNED" and not state.reclamation_readings().equipment[target].has("work"), "Confirmed loss dispatches one real inspection while hiding live work")
	if state.logistics.inspection_activity(target) != "ASSIGNED":
		session.free()
		return
	var order: int = assigned.logistics.next_order
	check.call(not session.equipment_service_command("INSPECT", target).accepted and state.export_state() == assigned, "Manual request cannot duplicate auto assignment")
	copy = State.new()
	problem = copy.restore_candidate(assigned)
	check.call(problem.is_empty(), "Assigned investigation restores: " + problem)
	# Receive the actual physical acquisition only after inspection reporting returns.
	check.call(state.electrical.assign_consumer(Fleet.INSPECTION_BAY, "FDR-02"), "Isolate only inspection reporting")
	state.refresh_communications_power()
	state.advance(40.0)
	var pending := state.export_state()
	check.call(state.reclamation.service_evidence(target).last.is_empty() and state.logistics.inspection_activity(target) == "AWAITING REPORT" and not state.equipment_service_authorization("REPAIR", target, state.scenario_seconds()), "Pending physical diagnosis cannot authorize repair")
	check.call(pending.reclamation.raw[M] == 0 and pending.reclamation.credit[M] == 3, "Independent machinery processes material despite missing telemetry")
	copy = State.new()
	problem = copy.restore_candidate(pending)
	check.call(problem.is_empty(), "Pending investigation restores: " + problem)
	check.call(state.electrical.assign_consumer(Fleet.INSPECTION_BAY, Fleet.DEFAULT_FEEDER), "Restore inspection reporting")
	state.refresh_communications_power()
	state.advance(1.0)
	check.call(state.reclamation.service_evidence(target).last.get("finding") == Plant.TELEMETRY_FINDING and state.rcl_investigation_reading().get("phase") == "ASSESSED", "Received physical diagnosis authorizes applicable reporting repair")
	if problem.is_empty():
		check.call(copy.electrical.assign_consumer(Fleet.INSPECTION_BAY, Fleet.DEFAULT_FEEDER), "Restore copied inspection reporting")
		copy.refresh_communications_power()
		copy.advance(1.0)
		check.call(copy.export_state() == state.export_state(), "Pending report restored continuation is deterministic")
	state.advance(65.0)
	check.call(state.export_state().logistics.next_order == order and state.rcl_investigation_reading().get("phase") == "ASSESSED", "Unresolved diagnosis does not cause repeated inspections")
	var repair := session.equipment_service_command("REPAIR", target)
	check.call(repair.accepted, "Operator authorizes material-free reporting module repair")
	if not repair.accepted:
		session.free()
		return
	state.advance(40.0)
	var restored := state.export_state()
	check.call(not restored.reclamation.rcl_telemetry.fault and state.reclamation_readings().equipment[target].reporting and state.rcl_investigation_reading().is_empty() and state.reclamation.service_evidence(target).outcomes.get("REPAIR", {}).get("success", false), "External repair restores only reporting path and closes incident")
	copy = State.new()
	check.call(copy.restore_candidate(restored).is_empty(), "Completed telemetry repair restores with physical clear")
	# A distinct transient outage clears before confirmation and does not
	# dispatch another inspection. A later real loss starts a fresh incident.
	check.call(state.reclamation.fail_telemetry_for_scenario(), "Second telemetry outage")
	state.refresh_communications_power()
	state.advance(2.0)
	check.call(state.reclamation.restore_telemetry_for_scenario(state.scenario_seconds()), "Transient telemetry restoration")
	state.refresh_communications_power()
	state.advance(5.0)
	check.call(state.rcl_investigation_reading().is_empty() and state.export_state().logistics.next_order == restored.logistics.next_order, "Transient recovery closes incident without dispatch")
	check.call(state.reclamation.fail_telemetry_for_scenario(), "Third telemetry outage")
	state.refresh_communications_power()
	state.advance(5.0)
	var fresh := state.export_state()
	check.call(state.logistics.inspection_activity(target) == "ASSIGNED" and fresh.logistics.next_order == restored.logistics.next_order + 1, "New outage starts distinct inspection")
	check.call(state.reclamation.restore_telemetry_for_scenario(state.scenario_seconds()), "Reporting recovers during assigned travel")
	state.refresh_communications_power()
	state.advance(40.0)
	check.call(state.rcl_investigation_reading().is_empty() and state.reclamation.service_evidence(target).last.get("finding") == "NO COVERED FAULT", "Already dispatched inspection acquires actual restored condition")
	session.free()

	# Local work independently completes despite a missing reporting module.
	# Its physical result must not appear as newly received live evidence.
	var plant := Plant.new()
	check.call(plant.fail_telemetry_for_scenario() and plant.fail_for_scenario(target), "Independent local recovery during telemetry loss")
	var stored := _counts(100)
	var allowance := _counts(0)
	for second in range(35):
		check.call(_tick(plant, stored, allowance, second), "Supplied hidden local recovery interval")
	var hidden := plant.export_state()
	var reading := plant.local_inspection_reading(target, _supply(plant))
	check.call(not hidden.machines[target].primary_fault and hidden.machines[target].repair_at == 35 and not reading.reporting and reading.last.is_empty() and plant.service_assessment(target).repair.is_empty(), "Hidden local recovery does not forge received telemetry")
	check.call(plant.restore_telemetry_for_scenario(35), "Restore independent owner telemetry")
	plant.observe_telemetry(plant.requested_kw(target))
	check.call(plant.service_assessment(target).repair.get("completed_at") == 35, "Restored reporting receives actual original local repair timestamp")
