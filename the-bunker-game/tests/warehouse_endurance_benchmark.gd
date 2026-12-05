extends SceneTree
## Automated, detached warehouse performance/endurance probe. The developer
## traffic driver supplies ordinary transactions at fixed whole-second
## boundaries; no stock injection, simulated frame rate or gameplay save.
const State = preload("res://simulation/station_state.gd")
const Workloads = preload("res://simulation/debug/profile_workloads.gd")
const Warehouse = preload("res://simulation/logistics/warehouse_system.gd")
const Inventory = preload("res://simulation/logistics/warehouse_inventory.gd")
const Preview = preload("res://simulation/debug/warehouse_traversal_preview.gd")
const Profiler = preload("res://simulation/debug/simulation_profiler.gd")

func _initialize() -> void:
	call_deferred("_run")

func _arg(name: String, fallback: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--" + name + "="):
			return arg.trim_prefix("--" + name + "=")
	return fallback

func _failure(message: String) -> Dictionary:
	printerr("FAIL: ", message)
	return {}

# Count only physical custody. Unpicked reservations are already in the
# source; pending handoffs remain with their current owner until completion.
static func _physical(ledger: Dictionary, category: String) -> int:
	var total := int(ledger.stored[category]) + int(ledger.receiving[category]) + int(ledger.dispatch[category])
	for job in ledger.handlers.values():
		if job.picked and job.category == category:
			total += int(job.units)
	return total

static func _conserves(before: Dictionary, after: Dictionary) -> bool:
	for category in Inventory.CATEGORIES:
		var expected := _physical(before, category)
		if not before.receipt.is_empty() and after.receipt.is_empty() and before.receipt.category == category:
			expected += int(before.receipt.units)
		if not before.release.is_empty() and after.release.is_empty() and before.release.category == category:
			expected -= int(before.release.units)
		if _physical(after, category) != expected:
			return false
	return true

static func _bounded_evidence(snapshot: Dictionary) -> bool:
	var records: Dictionary = snapshot.local_inspections
	if records.size() != Inventory.HANDLERS.size():
		return false
	for id in Inventory.HANDLERS:
		var record: Dictionary = records[id]
		if record.size() != 4 or not record.due_at is int:
			return false
		for field in ["last", "recovery_last", "repair"]:
			if not record[field] is Dictionary or record[field].size() not in [0, 2]:
				return false
	return true

func _measure(baseline: Dictionary, case_id: String, seconds: int, instrumented: bool, restore_every: int) -> Dictionary:
	var state := State.new()
	var problem := state.restore_candidate(baseline)
	if not problem.is_empty():
		return _failure("baseline restore: " + problem)
	# Endurance reference uses the prior scalar calculations and linear
	# registry scans, in addition to reconstructing runtime state at saves.
	var reference := restore_every > 0
	state.warehouse.force_uncached_demand_for_test = reference
	state.electrical.force_linear_consumer_lookup_for_test = reference
	var preview := Preview.new()
	if not preview.start(state.warehouse):
		return _failure("traffic setup")
	preview.tick(state.warehouse, state.elapsed_seconds())
	state.refresh_communications_power()
	var capture: Profiler = Profiler.new() if instrumented else null
	state.set_profiler(capture)
	var start_second := state.elapsed_seconds()
	var active_seconds := 0
	var recovery_seconds := 0
	var routine_receipts := 0
	var repair_receipts := 0
	var restores := 0
	var work_us := 0
	var fixture_us := 0
	var check_us := 0
	var fault_count := 0
	var fault_index := 0
	var fault_times: Array = []
	if case_id == "recovery":
		fault_times = [120]
	elif case_id == "endurance":
		fault_times = [420, 1500]
	var before := state.warehouse.export_state()
	var wall_start := Time.get_ticks_usec()
	for second in range(seconds):
		var fixture_start := Time.get_ticks_usec()
		var changed := false
		for index in range(fault_times.size()):
			var trigger: int = fault_times[index]
			var id: String = Inventory.HANDLERS[index % Inventory.HANDLERS.size()]
			var dock: String = Warehouse.dock_for_handler(id)
			if second == trigger:
				if not state.warehouse.set_enabled(dock, false) or not state.warehouse.fail_drive_for_scenario(id):
					return _failure("fault input rejected at %d" % second)
				fault_count += 1
				fault_index = index
				changed = true
			elif second == trigger + 30:
				if not state.warehouse.set_enabled(dock, true):
					return _failure("dock restoration rejected")
				changed = true
			elif second == trigger + 270 and before.faults[id]:
				return _failure("handler did not recover within fixture window")
		if changed:
			state.refresh_communications_power()
			before = state.warehouse.export_state()
		fixture_us += Time.get_ticks_usec() - fixture_start
		var step_start := Time.get_ticks_usec()
		state.advance(1.0)
		work_us += Time.get_ticks_usec() - step_start
		var check_start := Time.get_ticks_usec()
		var after := state.warehouse.export_state()
		if not _conserves(before.inventory, after.inventory) or not _bounded_evidence(after):
			return _failure("custody/evidence invariant at %d" % (second + 1))
		for id in Inventory.HANDLERS:
			if before.local_inspections[id].last != after.local_inspections[id].last:
				routine_receipts += 1
			if before.local_inspections[id].repair != after.local_inspections[id].repair:
				repair_receipts += 1
		if not before.inventory.handlers.is_empty():
			active_seconds += 1
		if before.faults["HND-01"] or before.faults["HND-02"]:
			recovery_seconds += 1
		check_us += Time.get_ticks_usec() - check_start
		fixture_start = Time.get_ticks_usec()
		if preview.tick(state.warehouse, state.elapsed_seconds()):
			state.refresh_communications_power()
		before = state.warehouse.export_state()
		fixture_us += Time.get_ticks_usec() - fixture_start
		if restore_every > 0 and (second + 1) % restore_every == 0 and second + 1 < seconds:
			var checkpoint := state.export_state()
			var candidate := State.new()
			problem = candidate.restore_candidate(checkpoint)
			if not problem.is_empty() or candidate.export_state() != checkpoint:
				return _failure("checkpoint restore at %d: %s" % [second + 1, problem])
			state = candidate
			state.warehouse.force_uncached_demand_for_test = reference
			state.electrical.force_linear_consumer_lookup_for_test = reference
			state.set_profiler(capture)
			restores += 1
			before = state.warehouse.export_state()
	var wall_us := Time.get_ticks_usec() - wall_start
	state.set_profiler(null)
	if state.elapsed_seconds() != start_second + seconds:
		return _failure("incorrect elapsed time")
	if preview.completed_cycles < 4 or active_seconds < seconds / 4 or routine_receipts < 2:
		return _failure("warehouse workload not exercised: cycles=%d active=%d routine=%d" % [preview.completed_cycles, active_seconds, routine_receipts])
	if repair_receipts != fault_count or before.faults["HND-01"] or before.faults["HND-02"]:
		return _failure("expected completed local recoveries: %d / %d (last fixture %d)" % [repair_receipts, fault_count, fault_index])
	var metrics := {"case": case_id, "seconds": seconds, "instrumented": instrumented,
		"restore_every": restore_every, "restores": restores, "reference_lookup": reference, "wall_s": wall_us / 1000000.0,
		"simulation_s": work_us / 1000000.0, "fixture_s": fixture_us / 1000000.0,
		"checks_s": check_us / 1000000.0, "steps_per_s": seconds * 1000000.0 / maxf(1.0, float(work_us)),
		"completed_cycles": preview.completed_cycles, "active_seconds": active_seconds,
		"recovery_seconds": recovery_seconds, "routine_receipts": routine_receipts, "repair_receipts": repair_receipts}
	print("WAREHOUSE_BENCH ", JSON.stringify(metrics))
	if capture != null:
		print("WAREHOUSE_PROFILE ", JSON.stringify(capture.report()))
	return {"snapshot": state.export_state(), "forecast": state.electrical.readings(), "metrics": metrics}

func _run() -> void:
	var case_id := _arg("case", "active")
	var instrumented := _arg("profile", "0") == "1"
	if case_id not in ["active", "recovery", "endurance"]:
		_failure("unknown warehouse case")
		quit(2)
		return
	var seconds := 3600 if case_id == "endurance" else 600
	var fixture := Workloads.baseline("nominal")
	if not fixture.ok:
		_failure("nominal fixture: " + str(fixture.get("error", "")))
		quit(1)
		return
	var first := _measure(fixture.snapshot, case_id, seconds, instrumented, 0)
	if first.is_empty():
		quit(1)
		return
	if case_id == "endurance":
		# Same external input sequence, independent station continuation.
		# Keep the fixture's driver state outside gameplay persistence.
		var restored := _measure(fixture.snapshot, case_id, seconds, false, 600)
		if restored.is_empty() or restored.snapshot != first.snapshot or restored.forecast != first.forecast:
			_failure("endurance restore continuation mismatch")
			quit(1)
			return
		print("WAREHOUSE_EQUIVALENCE full-state and forecast match")
	print("WAREHOUSE_BENCH_RESULT failures=0")
	quit(0)
