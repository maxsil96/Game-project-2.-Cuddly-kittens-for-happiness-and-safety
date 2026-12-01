extends SceneTree
## Opt-in feasibility probe for main 72300b7; not gameplay or a CI gate.
## Run from the repository root after importing the project:
## godot --headless --path the-bunker-game --script res://tests/suspension_benchmark.gd -- --seconds=600 --case=nominal --mode=all
## Modes: bulk, single, publish, sliced, all. Cases: nominal, active, distress.
## --profile=1 enables scope timing; --solver-probe=1 adds shadow eligibility checks.
## --solver-compare=1 compares two measured bulk runs, conditional vs unconditional.
## --export=1 writes JSON/TXT reports.
## --budget-ms=12 --stop-after=120 (sliced only; synthetic manual stop)
const State = preload("res://simulation/station_state.gd")
const Session = preload("res://simulation/station_session.gd")
const Alerts = preload("res://simulation/station_alerts.gd")
const Workloads = preload("res://simulation/debug/profile_workloads.gd")
const Profiler = preload("res://simulation/debug/simulation_profiler.gd")
const Report = preload("res://simulation/debug/profile_report.gd")
var failures: int = 0
var publications: int = 0
var read_us: int = 0
var sink: Dictionary = {}

func _initialize() -> void:
	call_deferred("_run")

func _arg(name: String, fallback: String) -> String:
	var prefix := "--" + name + "="
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(prefix):
			return arg.trim_prefix(prefix)
	return fallback

func _check(condition: bool, message: String) -> bool:
	if not condition:
		failures += 1
		printerr("FAIL: ", message)
	return condition

func _baseline(case_id: String) -> Dictionary:
	var fixture := Workloads.baseline(case_id)
	if not _check(bool(fixture.ok), str(fixture.get("error", ""))):
		return {}
	return fixture.snapshot

func _publish(state: State) -> void:
	# Representative MAIN reading construction, not actual instrument rendering.
	var start := Time.get_ticks_usec()
	sink = {"alerts": state.alerts.readings(), "electrical": state.electrical_report(),
		"clock": state.station_datetime(), "outage": state.comms_outage_seconds(),
		"power": state.power_status, "comms": state.external_comms_status}
	read_us += Time.get_ticks_usec() - start
	publications += 1

func _measure(mode: String, baseline: Dictionary, seconds: int, budget_us: int, stop_after: int, solver_reference: bool = false) -> Dictionary:
	var session := Session.new()
	var state := session.state
	state.electrical.force_full_solve_for_test = solver_reference
	var problem := state.restore_candidate(baseline)
	if not _check(problem.is_empty(), "restore baseline: " + problem):
		session.free()
		return {}
	var capture: Profiler = Profiler.new(_arg("solver-probe", "0") == "1") if _arg("profile", "0") == "1" else null
	state.set_profiler(capture)
	var start_step := state.elapsed_seconds()
	publications = 0
	read_us = 0
	if mode == "publish":
		session.readings_changed.connect(_publish.bind(state))
	var done := 0
	var batch_count := 0
	var max_batch_us := 0
	var max_frame_gap_us := 0
	var work_us := 0
	var max_step_us := 0
	var previous_frame_us := Time.get_ticks_usec()
	var wall_start := previous_frame_us
	var target := seconds if stop_after <= 0 else mini(seconds, stop_after)
	var interrupted := false
	if mode == "bulk":
		state.advance(float(target))
		done = target
		work_us = Time.get_ticks_usec() - wall_start
	elif mode == "sliced":
		# One whole-second call per step. Yield between wall-time-budgeted batches.
		# Alert polling is intentionally included; this is a conservative prototype.
		var prior: Dictionary = _alert_severities(state)
		while done < target:
			var batch_start := Time.get_ticks_usec()
			while done < target:
				var step_start := Time.get_ticks_usec()
				state.advance(1.0)
				var current: Dictionary = _alert_severities(state)
				# Exercise per-step transition detection without auto-waking this throughput test.
				var _transition := _first_transition(prior, current, Alerts.Severity.WARNING)
				prior = current
				done += 1
				max_step_us = maxi(max_step_us, Time.get_ticks_usec() - step_start)
				if Time.get_ticks_usec() - batch_start >= budget_us:
					break
			var batch_us := Time.get_ticks_usec() - batch_start
			work_us += batch_us
			max_batch_us = maxi(max_batch_us, batch_us)
			batch_count += 1
			await process_frame
			var now := Time.get_ticks_usec()
			max_frame_gap_us = maxi(max_frame_gap_us, now - previous_frame_us)
			if capture != null:
				capture.record_frame_gap(now - previous_frame_us)
			previous_frame_us = now
			# Optional real input when run with a focused graphical Godot window.
			if Input.is_key_pressed(KEY_ESCAPE):
				interrupted = true
				break
	else:
		for i in range(target):
			if mode == "publish":
				session.advance(1.0)
			else:
				state.advance(1.0)
			done += 1
		work_us = Time.get_ticks_usec() - wall_start
	var wall_us := Time.get_ticks_usec() - wall_start
	var final := state.export_state()
	var forecast := state.electrical.readings()
	_check(state.elapsed_seconds() == start_step + done, mode + ": exact completed steps")
	_check(is_equal_approx(float(final.clock.elapsed), float(baseline.clock.elapsed) + done), mode + ": fractional clock retained")
	var metrics := {"mode": mode, "steps": done, "wall_s": wall_us / 1000000.0,
		"steps_per_s": done * 1000000.0 / maxf(1.0, float(wall_us)),
		"work_s": work_us / 1000000.0, "publications": publications, "reading_s": read_us / 1000000.0,
		"batches": batch_count, "max_batch_ms": max_batch_us / 1000.0,
		"max_step_ms": max_step_us / 1000.0, "max_frame_gap_ms": max_frame_gap_us / 1000.0,
		"interrupted": interrupted or (stop_after > 0 and done < seconds)}
	print(JSON.stringify(metrics))
	state.set_profiler(null)
	var report := Report.metadata()
	report.merge({"mode": "headless_" + mode, "completed_seconds": done, "wall_us": wall_us,
		"work_us": work_us, "instrumented": capture != null, "solver_probe_enabled": capture != null and capture.solver_probe_enabled, "interrupted": metrics.interrupted,
		"solver_mode": "shadow" if capture != null and capture.solver_probe_enabled else ("unconditional" if solver_reference else "conditional"),
		"metrics": metrics, "profile": capture.report() if capture != null else {}})
	session.free()
	return {"snapshot": final, "forecast": forecast, "done": done, "interrupted": interrupted, "report": report}

func _alert_severities(state: State) -> Dictionary:
	var result := {}
	for record in state.alerts.readings():
		result[record.key] = int(record.severity)
	return result

func _first_transition(prior: Dictionary, current: Dictionary, minimum: int) -> String:
	# Illustrative severity-only policy, not the approved final wake policy.
	for key in current:
		if int(current[key]) >= minimum and (not prior.has(key) or int(current[key]) > int(prior[key])):
			return str(key)
	return ""

func _wake_probe() -> void:
	# Synthetic source only in an isolated test state; no production faults invented.
	# Initial warning must not wake; a transient one-second warning at +3 must.
	var state := State.new()
	var ref: WeakRef = weakref(state)
	var collector := func() -> Array:
		var t: int = ref.get_ref().elapsed_seconds()
		var records: Array = [{"id": "EXISTING", "severity": Alerts.Severity.WARNING,
			"caption": "TEST EXISTING", "description": "Benchmark fixture"}]
		if t == 3:
			records.append({"id": "TRANSIENT", "severity": Alerts.Severity.WARNING,
				"caption": "TEST TRANSIENT", "description": "Benchmark fixture"})
		return records
	if not _check(state.register_alert_source("benchmark", collector), "register synthetic alert source"):
		return
	state.advance(0.375)
	var prior := _alert_severities(state)
	var stopped := -1
	# Check after each complete second. Ignore unrelated station alerts in this probe.
	for i in range(10):
		# Starting at +0.375, reach the next whole-second boundary exactly.
		state.advance(0.625 if i == 0 else 1.0)
		var current := _alert_severities(state)
		var fixture_prior := {}
		var fixture_current := {}
		for key in prior:
			if str(key).begins_with("benchmark/"):
				fixture_prior[key] = prior[key]
		for key in current:
			if str(key).begins_with("benchmark/"):
				fixture_current[key] = current[key]
		if _first_transition(fixture_prior, fixture_current, Alerts.Severity.WARNING) == "benchmark/TRANSIENT":
			stopped = state.elapsed_seconds()
			break
		prior = current
	_check(stopped == 3, "transient alert stops on first observed second")
	_check(float(state.export_state().clock.elapsed) == 3.0, "wake stops at exact boundary, no fractional overshoot")
	state.advance(1.0)
	_check(not _alert_severities(state).has("benchmark/TRANSIENT"), "transient clears on next interval")
	print("WAKE_PROBE stop_step=", stopped, " (synthetic alert; not a sleep implementation)")

func _run() -> void:
	var seconds := _arg("seconds", "600").to_int()
	var case_id := _arg("case", "nominal")
	var mode := _arg("mode", "all")
	var budget_ms := _arg("budget-ms", "12").to_int()
	var stop_after := _arg("stop-after", "0").to_int()
	var compare_solver := _arg("solver-compare", "0") == "1"
	if _arg("solver-compare", "0") not in ["0", "1"] or (compare_solver and (mode != "bulk" or _arg("solver-probe", "0") == "1")):
		printerr("Solver comparison requires bulk mode without shadow probe")
		quit(2)
		return
	if _arg("solver-probe", "0") not in ["0", "1"] or (_arg("solver-probe", "0") == "1" and _arg("profile", "0") != "1"):
		printerr("Solver probe requires --profile=1 and --solver-probe=0 or 1")
		quit(2)
		return
	if seconds < 1 or seconds > 36000 or budget_ms < 1 or budget_ms > 100 or stop_after < 0 or (stop_after > 0 and mode != "sliced") or case_id not in Workloads.CASES or mode not in ["all", "bulk", "single", "publish", "sliced"]:
		printerr("Invalid arguments")
		quit(2)
		return
	print("SUSPENSION_BENCH ", JSON.stringify({"engine": Engine.get_version_info().string,
		"os": OS.get_name(), "cpu": OS.get_processor_name(), "logical_cpus": OS.get_processor_count(),
		"case": case_id, "seconds": seconds, "mode": mode, "budget_ms": budget_ms}))
	var baseline := _baseline(case_id)
	if failures > 0:
		quit(1)
		return
	var reference: Dictionary = {}
	var reports: Array[Dictionary] = []
	var modes: Array = ["bulk", "single", "publish", "sliced"] if mode == "all" else [mode]
	for selected in modes:
		print("BEGIN ", selected)
		var result: Dictionary = await _measure(str(selected), baseline, seconds, budget_ms * 1000, stop_after)
		if result.is_empty():
			quit(1)
			return
		var report: Dictionary = result.report
		report.merge({"case": case_id, "requested_seconds": seconds, "budget_us": budget_ms * 1000,
			"correctness": "clock checks; no cross-partition comparison"})
		if result.done < seconds:
			# Independent continuation to the exact stopped point (outside timed run).
			var expected := State.new()
			var problem := expected.restore_candidate(baseline)
			_check(problem.is_empty(), "interruption reference restore")
			if problem.is_empty():
				expected.advance(float(result.done))
				var equal := _check(result.snapshot == expected.export_state(), "interrupted complete state equals reference at stop")
				report.correctness = "full-state match at stop" if equal else "FAIL: reference mismatch"
			else:
				report.correctness = "FAIL: reference restore"
		elif reference.is_empty():
			reference = result.snapshot
		else:
			var mismatches: Array = []
			for key in reference:
				if reference[key] != result.snapshot.get(key):
					mismatches.append(key)
			_check(mismatches.is_empty(), str(selected) + " full-state mismatch owners: " + str(mismatches))
			print("EQUIVALENCE ", selected, " owners_mismatched=", mismatches)
			report.correctness = "full-state match (bulk reference)" if mismatches.is_empty() else "FAIL: reference mismatch"
		if compare_solver:
			print("BEGIN unconditional bulk reference")
			var full: Dictionary = await _measure("bulk", baseline, seconds, budget_ms * 1000, 0, true)
			if full.is_empty():
				quit(1)
				return
			var different: Array[String] = []
			for key in full.snapshot:
				if not result.snapshot.has(key) or result.snapshot[key] != full.snapshot[key]:
					different.append(str(key))
			if result.snapshot.size() != full.snapshot.size():
				different.append("owner keys")
			if result.forecast != full.forecast:
				different.append("electrical forecast")
			_check(different.is_empty(), "conditional solver mismatch: " + str(different))
			var comparison := "full-state and electrical forecast match (unconditional bulk reference)" if different.is_empty() else "FAIL: conditional solver mismatch"
			var full_report: Dictionary = full.report
			full_report.merge({"case": case_id, "requested_seconds": seconds, "budget_us": budget_ms * 1000,
				"correctness": comparison, "mismatched_owners": different})
			report.correctness = comparison
			report["mismatched_owners"] = different
			print("SOLVER_EQUIVALENCE mismatched=", different)
			reports.append(full_report)
		if report.solver_probe_enabled:
			var probe: Dictionary = report.profile.solver_probe
			if not _check(probe.mismatches == 0, str(selected) + ": solver shadow mismatch " + str(probe.mismatch_examples)):
				report.correctness = "FAIL: solver shadow mismatch / " + str(report.correctness)
		reports.append(report)
	_wake_probe()
	for report in reports:
		report["benchmark_failures"] = failures
		if report.instrumented:
			print("PROFILE ", JSON.stringify(report))
		if _arg("export", "0") == "1":
			var written := Report.write(report)
			_check(bool(written.ok), str(written.get("error", "")))
			if written.ok:
				print("REPORT ", written.path)
	print("SUSPENSION_BENCH_RESULT failures=", failures)
	quit(0 if failures == 0 else 1)
