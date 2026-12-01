extends RefCounted
## An isolated, frame-budgeted developer benchmark, not a suspension mechanism.
const State = preload("res://simulation/station_state.gd")
const Profiler = preload("res://simulation/debug/simulation_profiler.gd")
const Workloads = preload("res://simulation/debug/profile_workloads.gd")
const Report = preload("res://simulation/debug/profile_report.gd")
const BUDGET_US := 12000
var running := false
var phase := ""
var done := 0
var verified := 0
var target := 0
var result: Dictionary = {}
var _baseline: Dictionary = {}
var _state: State
var _reference: State
var _capture: Profiler
var _started_us := 0
var _work_us := 0
var _wall_us := 0
var _previous_frame_us := 0
var _max_batch_us := 0
var _max_frame_gap_us := 0
var _batches := 0

func start(case_id: String, seconds: int, instrumented: bool, solver_probe: bool = false) -> bool:
	if running or seconds < 1 or seconds > 36000 or (solver_probe and not instrumented):
		return false
	result = Report.metadata()
	result.merge({"mode": "graphical_single_sliced", "case": case_id, "requested_seconds": seconds,
		"instrumented": instrumented, "solver_probe_enabled": solver_probe, "solver_mode": "shadow" if solver_probe else "conditional",
		"budget_us": BUDGET_US, "correctness": "not checked"})
	var fixture := Workloads.baseline(case_id)
	if not fixture.ok:
		result["correctness"] = "setup failed: " + str(fixture.error)
		return false
	_baseline = fixture.snapshot
	_state = State.new()
	var problem := _state.restore_candidate(_baseline)
	if not problem.is_empty():
		result["correctness"] = "setup failed: " + problem
		_state = null
		_baseline.clear()
		return false
	target = seconds
	done = 0
	verified = 0
	_work_us = 0
	_wall_us = 0
	_max_batch_us = 0
	_max_frame_gap_us = 0
	_batches = 0
	_capture = Profiler.new(solver_probe) if instrumented else null
	_state.set_profiler(_capture)
	phase = "measure"
	running = true
	_started_us = Time.get_ticks_usec()
	_previous_frame_us = 0
	return true

func tick() -> void:
	if not running:
		return
	var started := Time.get_ticks_usec()
	if phase == "measure":
		if _previous_frame_us > 0:
			var gap := started - _previous_frame_us
			_max_frame_gap_us = maxi(_max_frame_gap_us, gap)
			if _capture != null:
				_capture.record_frame_gap(gap)
		_previous_frame_us = started
		while done < target:
			_state.advance(1.0)
			done += 1
			if Time.get_ticks_usec() - started >= BUDGET_US:
				break
		var duration := Time.get_ticks_usec() - started
		_work_us += duration
		_max_batch_us = maxi(_max_batch_us, duration)
		_batches += 1
		if done == target:
			_wall_us = Time.get_ticks_usec() - _started_us
			_state.set_profiler(null)
			# Verification uses the same partitioning without instrumentation.
			# Preparation, verification and reporting are excluded from measured time.
			phase = "prepare reference"
	elif phase == "prepare reference":
		_reference = State.new()
		_reference.electrical.force_full_solve_for_test = true
		var problem := _reference.restore_candidate(_baseline)
		if not problem.is_empty():
			_finish(false, "reference restore failed: " + problem)
			return
		phase = "verify"
	elif phase == "verify":
		while verified < done:
			_reference.advance(1.0)
			verified += 1
			if Time.get_ticks_usec() - started >= BUDGET_US:
				break
		if verified == done:
			var expected := _reference.export_state()
			var actual := _state.export_state()
			var mismatches: Array[String] = []
			for key in expected:
				if not actual.has(key) or actual[key] != expected[key]:
					mismatches.append(str(key))
			if actual.size() != expected.size():
				mismatches.append("owner keys")
			if _state.elapsed_seconds() != int(_baseline.clock.stepped_seconds) + done:
				mismatches.append("elapsed step count")
			if _state.electrical.readings() != _reference.electrical.readings():
				mismatches.append("electrical forecast")
			result["mismatched_owners"] = mismatches
			var matches := mismatches.is_empty()
			_finish(false, "full-state and electrical forecast match (unconditional single-step reference)" if matches else "FAIL: reference mismatch")

func cancel() -> void:
	if running:
		if phase == "measure":
			_wall_us = Time.get_ticks_usec() - _started_us
		_finish(true, "not checked (cancelled)")

func _finish(interrupted: bool, correctness: String) -> void:
	_state.set_profiler(null)
	if _capture != null and _capture.solver_probe_mismatches() > 0:
		correctness = "FAIL: solver shadow mismatch / " + correctness
	result.merge({"completed_seconds": done, "verified_seconds": verified,
		"work_us": _work_us, "wall_us": _wall_us, "batches": _batches,
		"max_batch_us": _max_batch_us, "max_frame_gap_us": _max_frame_gap_us,
		"interrupted": interrupted, "correctness": correctness,
		"phase_at_end": phase, "profile": _capture.report() if _capture != null else {}}, true)
	_state = null
	_reference = null
	_capture = null
	_baseline = {}
	running = false
	phase = ""

func status() -> String:
	if not running:
		return ""
	if phase == "measure":
		return "MEASURING / %d OF %d SIMULATED S" % [done, target]
	if phase == "verify":
		return "REFERENCE CHECK / %d OF %d S (NOT TIMED)" % [verified, target]
	return "PREPARING UNINSTRUMENTED REFERENCE"
