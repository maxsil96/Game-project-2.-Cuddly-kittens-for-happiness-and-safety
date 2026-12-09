extends SceneTree
## Detached ten-hour, production-composed logistics endurance comparison.
## The same external fault/authorization boundaries drive both continuations.
## No gameplay state is mutated outside the disposable scenario stations.
const State = preload("res://simulation/station_state.gd")
const Session = preload("res://simulation/station_session.gd")
const Profiler = preload("res://simulation/debug/simulation_profiler.gd")
const Warehouse = State.Warehouse
const Logistics = State.Logistics
const TARGET := Warehouse.REPLACEMENT_TARGET
const UNITS := Warehouse.REPLACEMENT_UNITS
const HOUR := 3600
const CHECKPOINT := 600
const REPAIR_WINDOW := 600

func _initialize() -> void:
	call_deferred("_run")

func _fail(message: String) -> void:
	printerr("FAIL: ", message)

func _advance(session: Session, seconds: int, reference: bool, metrics: Dictionary) -> void:
	var start := Time.get_ticks_usec()
	if reference:
		for i in range(seconds):
			session.state.advance(1.0)
	else:
		session.state.advance(float(seconds))
	metrics.work_us += Time.get_ticks_usec() - start
	metrics.seconds += seconds

# The owner restore checks reciprocal claims and evidence. Explicitly
# bound the relevant retained records and check the plant admission
# boundary even on the uninterrupted continuation.
func _check_boundary(state: State, saved: Dictionary) -> bool:
	var capacity := state._reclamation_capacity_inputs()
	if not state.reclamation.valid_station_boundary(capacity.stored, capacity.allowance, true):
		return false
	if saved.logistics.drones.size() > Logistics.SLOT_COUNT * Logistics.BAY_IDS.size() or saved.repair_jobs.jobs.size() > State.RepairJobs.MAX_JOBS + 1:
		return false
	if saved.warehouse.local_inspections.size() != Warehouse.Inventory.HANDLERS.size():
		return false
	if saved.reclamation.machines.size() != State.Reclamation.IDS.size():
		return false
	for field in ["dock_scrap", "delivery_scrap"]:
		if saved[field].size() not in [0, 7]:
			return false
	for category in Warehouse.Inventory.CATEGORIES:
		if int(capacity.stored[category]) < 0 or int(capacity.stored[category]) > Warehouse.Inventory.CAPACITY or int(capacity.allowance[category]) < 0:
			return false
	return true

func _check_restore(session: Session, saved: Dictionary, adopt: bool, metrics: Dictionary) -> bool:
	var start := Time.get_ticks_usec()
	var copy := State.new()
	var problem := copy.restore_candidate(saved)
	if not problem.is_empty() or copy.export_state() != saved or copy.electrical.readings() != session.state.electrical.readings():
		_fail("checkpoint restore at %d: %s" % [session.state.elapsed_seconds(), problem])
		return false
	if adopt:
		var capture := session.state.profiler
		session.state.set_profiler(null)
		session.state = copy
		session.state.set_profiler(capture)
		metrics.restores += 1
	metrics.validation_us += Time.get_ticks_usec() - start
	return true

# Compare identical command boundaries, including active cargo/mission phases,
# not only the quiet state after work has retired.
func _checkpoint(session: Session, reference: bool, metrics: Dictionary, expected: Array, checkpoints: Array) -> bool:
	var saved := session.state.export_state()
	var index: int = metrics.checkpoints
	if not _check_boundary(session.state, saved):
		_fail("capacity/evidence boundary at %d" % session.state.elapsed_seconds())
		return false
	if reference and (index >= expected.size() or saved != expected[index]):
		var different := []
		if index < expected.size():
			for key in saved:
				if saved[key] != expected[index].get(key):
					different.append(key)
		_fail("partition/restore mismatch at %d: %s" % [session.state.elapsed_seconds(), str(different)])
		return false
	if not reference:
		checkpoints.append(saved)
	metrics.checkpoints += 1
	return _check_restore(session, saved, reference, metrics)

func _repair_cycle(session: Session, hour: int, reference: bool, metrics: Dictionary, expected: Array, checkpoints: Array) -> bool:
	var state := session.state
	var initial := state.export_state()
	var emergency := hour % 2 == 1
	# Actual representative drive failure. The emergency procedure has
	# deliberately unavailable ordinary dispatch and MAT-01.
	if not state.warehouse.fail_replacement_for_scenario():
		_fail("replacement fault rejected in hour " + str(hour))
		return false
	if emergency:
		if not state.warehouse.set_enabled(Warehouse.DISPATCH, false):
			return false
		state.logistics.set_material_pickup_operational_for_scenario(false)
	state.refresh_communications_power()
	var accepted := false
	var command: Dictionary = {}
	for offset in range(0, REPAIR_WINDOW, 10):
		if not accepted and not state.warehouse.replacement_requirement().is_empty():
			command = session.equipment_service_command("EMERGENCY" if emergency else Logistics.REPAIR, TARGET)
			accepted = command.accepted
		_advance(session, 10, reference, metrics)
		if offset + 10 in [30, 90, 150, 300]:
			if not _checkpoint(session, reference, metrics, expected, checkpoints):
				return false
			state = session.state
	var settled := state.export_state()
	var repair: Dictionary = settled.warehouse.local_inspections[TARGET].repair
	if not accepted or settled.warehouse.faults[TARGET] or not repair.get("success", false) or repair == initial.warehouse.local_inspections[TARGET].repair:
		_fail("no new completed physical replacement in hour %d (accepted=%s, phase=%s)" % [hour, accepted, str(settled.warehouse.maintenance.get(TARGET, {}))])
		return false
	if state.repair_jobs.has_jobs() or state.material_order.has_order() or state.emergency_material.has_order() or not settled.material_assignments.is_empty() or state.warehouse.replacement_scrap_units() != 0:
		_fail("replacement custody did not drain in hour " + str(hour))
		return false
	var new_receipts := []
	for field in ["delivery_scrap", "dock_scrap"]:
		var receipt: Dictionary = settled[field]
		if receipt != initial[field]:
			new_receipts.append(receipt)
	if new_receipts.size() != 1:
		_fail("expected one new retained scrap receipt in hour " + str(hour))
		return false
	var receipt: Dictionary = new_receipts[0]
	if receipt.get("phase") != "UNLOADED" or receipt.get("units") != UNITS or int(receipt.get("accepted", -1)) + int(receipt.get("diverted", -1)) != UNITS:
		_fail("removed module did not retire exactly once in hour " + str(hour))
		return false
	if emergency:
		if command.get("supply_source") not in [Logistics.SOURCE_RACK, Logistics.SOURCE_DEPOT]:
			_fail("unexpected emergency source")
			return false
		metrics.emergency += 1
		if command.supply_source == Logistics.SOURCE_DEPOT:
			metrics.depot += 1
		if not state.warehouse.set_enabled(Warehouse.DISPATCH, true):
			return false
		state.logistics.set_material_pickup_operational_for_scenario(true)
		state.refresh_communications_power()
	else:
		metrics.ordinary += 1
	metrics.scrap_accepted += int(receipt.accepted)
	metrics.scrap_diverted += int(receipt.diverted)
	metrics.installed_units += UNITS
	metrics.last_delivery = settled.delivery_scrap
	metrics.last_dock = settled.dock_scrap
	return true

func _measure(baseline: Dictionary, hours: int, reference: bool, instrumented: bool, expected: Array) -> Dictionary:
	var session := Session.new()
	var problem := session.state.restore_candidate(baseline)
	if not problem.is_empty():
		_fail("baseline restore: " + problem)
		session.free()
		return {}
	var capture: Profiler = Profiler.new() if instrumented else null
	session.state.set_profiler(capture)
	var metrics := {"seconds": 0, "work_us": 0, "validation_us": 0, "restores": 0, "checkpoints": 0, "ordinary": 0, "emergency": 0, "depot": 0,
		"installed_units": 0, "scrap_accepted": 0, "scrap_diverted": 0, "last_delivery": {}, "last_dock": {}}
	var checkpoints := []
	var start := Time.get_ticks_usec()
	for hour in range(hours):
		if not _repair_cycle(session, hour, reference, metrics, expected, checkpoints):
			session.free()
			return {}
		for offset in range(REPAIR_WINDOW, HOUR + 1, CHECKPOINT):
			# Check the actual settled repair before the quiet continuation,
			# then every ten minutes. Never repeat the fault during restore.
			if offset > REPAIR_WINDOW:
				_advance(session, CHECKPOINT, reference, metrics)
			var saved := session.state.export_state()
			if saved.delivery_scrap != metrics.last_delivery or saved.dock_scrap != metrics.last_dock or session.state.repair_jobs.has_jobs() or session.state.material_order.has_order() or session.state.emergency_material.has_order() or session.state.warehouse.replacement_scrap_units() != 0:
				_fail("custody/evidence boundary or duplicate scrap at hour %d offset %d" % [hour, offset])
				session.free()
				return {}
			if not _checkpoint(session, reference, metrics, expected, checkpoints):
				session.free()
				return {}
	var final := session.state.export_state()
	var forecast := session.state.electrical.readings()
	var initial_handoff: int = baseline.reclamation.next_handoff
	if session.state.elapsed_seconds() != int(baseline.clock.stepped_seconds) + hours * HOUR or metrics.seconds != hours * HOUR or metrics.ordinary + metrics.emergency != hours or metrics.installed_units != metrics.scrap_accepted + metrics.scrap_diverted or int(final.reclamation.next_handoff) <= initial_handoff:
		_fail("endurance clock, lifecycle or production evidence mismatch")
		session.free()
		return {}
	metrics["exports_admitted"] = int(final.reclamation.next_handoff) - initial_handoff
	metrics["final_stock"] = final.warehouse.inventory.stored
	metrics["serialized_bytes"] = var_to_bytes(final).size()
	metrics["wall_us"] = Time.get_ticks_usec() - start
	metrics["steps_per_s"] = float(metrics.seconds) * 1000000.0 / maxf(1.0, float(metrics.work_us))
	metrics["reference"] = reference
	metrics["instrumented"] = instrumented
	metrics.erase("last_delivery")
	metrics.erase("last_dock")
	print("MATERIAL_ENDURANCE ", JSON.stringify(metrics))
	if capture != null:
		print("MATERIAL_PROFILE ", JSON.stringify(capture.report()))
	session.state.set_profiler(null)
	session.free()
	return {"snapshot": final, "forecast": forecast, "checkpoints": checkpoints}

func _run() -> void:
	var hours := 10
	var instrumented := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--hours="):
			hours = int(arg.trim_prefix("--hours="))
		if arg == "--profile=1":
			instrumented = true
	if hours < 1 or hours > 10:
		_fail("hours must be in 1..10")
		quit(2)
		return
	var initial := State.new()
	if not initial.electrical.set_generator_running_for_scenario("GT-03", true) or not initial.electrical.set_connected("GT-03", true) or not initial.electrical.set_feeder_priority("FDR-03", 1):
		_fail("powered fixture setup")
		quit(1)
		return
	initial.refresh_communications_power()
	var baseline := initial.export_state()
	var first := _measure(baseline, hours, false, instrumented, [])
	if first.is_empty():
		quit(1)
		return
	var second := _measure(baseline, hours, true, false, first.checkpoints)
	if second.is_empty() or first.snapshot != second.snapshot or first.forecast != second.forecast:
		_fail("final full-state or electrical forecast mismatch")
		quit(1)
		return
	print("MATERIAL_EQUIVALENCE all checkpoints, final full-state and forecast match")
	print("MATERIAL_ENDURANCE_RESULT failures=0")
	quit(0)
