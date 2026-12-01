extends RefCounted
## Opt-in, owner-local timing capture. No gameplay state, signals or save fields.
## Inclusive timings include nested scopes; exclusive timings subtract children.
const SAMPLE_LIMIT := 36000
const SPIKE_LIMIT := 10
var _names: Array[String] = []
var _starts: Array[int] = []
var _children: Array[int] = []
var _scopes: Dictionary = {}
var _samples: Array[int] = []
var _spikes: Array[Dictionary] = []
var _step_count := 0
var _step_total := 0
var _step_max := 0
var _frame_count := 0
var _frame_max := 0

# Temporary, explicitly selected electrical eligibility experiment.
# No experiment counters or timing values enter authoritative model state.
var solver_probe_enabled := false
# Elapsed intervals only. The electrical.solve scope also includes command solves.
var _solver_execution := {"steps": 0, "reused": 0, "fallback": 0,
	"reference": 0, "shadow": 0, "fallback_reasons": {}}

func record_solver_execution(kind: String, reason: String = "") -> void:
	_solver_execution.steps += 1
	_solver_execution[kind] += 1
	if kind == "fallback":
		var reasons: Dictionary = _solver_execution.fallback_reasons
		reasons[reason] = int(reasons.get(reason, 0)) + 1
var _solver_probe := {"checks": 0, "eligible": 0, "verified": 0, "mismatches": 0,
	"check_us": 0, "comparison_us": 0, "eligible_solve_us": 0,
	"verified_solve_us": 0, "total_step_solve_us": 0,
	"rejections": {}, "mismatch_examples": []}

func _init(enable_solver_probe: bool = false) -> void:
	solver_probe_enabled = enable_solver_probe

func record_solver_probe(reason: String, differences: Array[String], check_us: int, comparison_us: int, solve_us: int) -> void:
	assert(solver_probe_enabled)
	_solver_probe.checks += 1
	_solver_probe.check_us += check_us
	_solver_probe.comparison_us += comparison_us
	_solver_probe.total_step_solve_us += solve_us
	if not reason.is_empty():
		var rejections: Dictionary = _solver_probe.rejections
		rejections[reason] = int(rejections.get(reason, 0)) + 1
		return
	_solver_probe.eligible += 1
	_solver_probe.eligible_solve_us += solve_us
	if differences.is_empty():
		_solver_probe.verified += 1
		_solver_probe.verified_solve_us += solve_us
	else:
		_solver_probe.mismatches += 1
		if _solver_probe.mismatch_examples.size() < SPIKE_LIMIT:
			_solver_probe.mismatch_examples.append({"check": _solver_probe.checks, "fields": differences.duplicate()})

func solver_probe_mismatches() -> int:
	return int(_solver_probe.mismatches)

func begin_scope(id: String) -> void:
	_names.append(id)
	_children.append(0)
	_starts.append(Time.get_ticks_usec())

func end_scope() -> int:
	var now := Time.get_ticks_usec()
	assert(not _names.is_empty(), "Unbalanced profiling scope")
	var id: String = _names.pop_back()
	var start: int = _starts.pop_back()
	var child: int = _children.pop_back()
	var duration := maxi(0, now - start)
	if not _children.is_empty():
		_children[_children.size() - 1] += duration
	if not _scopes.has(id):
		_scopes[id] = {"calls": 0, "inclusive_us": 0, "exclusive_us": 0, "max_us": 0}
	var row: Dictionary = _scopes[id]
	row.calls += 1
	row.inclusive_us += duration
	row.exclusive_us += maxi(0, duration - child)
	row.max_us = maxi(row.max_us, duration)
	return duration

func record_step(duration: int, station_second: int) -> void:
	_step_count += 1
	_step_total += duration
	_step_max = maxi(_step_max, duration)
	if _samples.size() < SAMPLE_LIMIT:
		_samples.append(duration)
	if _spikes.size() < SPIKE_LIMIT or duration > int(_spikes.back().us):
		_spikes.append({"station_second": station_second, "us": duration})
		_spikes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.us) > int(b.us))
		if _spikes.size() > SPIKE_LIMIT:
			_spikes.pop_back()

func record_frame_gap(duration: int) -> void:
	_frame_count += 1
	_frame_max = maxi(_frame_max, duration)

static func _percentile(samples: Array[int], fraction: float) -> int:
	if samples.is_empty():
		return 0
	return samples[clampi(ceili(samples.size() * fraction) - 1, 0, samples.size() - 1)]

func report() -> Dictionary:
	assert(_names.is_empty(), "Capture must end at a coherent boundary")
	var sorted: Array[int] = _samples.duplicate()
	sorted.sort()
	var rows: Array[Dictionary] = []
	var exclusive_total := 0
	for id in _scopes:
		exclusive_total += int(_scopes[id].exclusive_us)
	for id in _scopes:
		var row: Dictionary = _scopes[id].duplicate()
		row["scope"] = id
		row["mean_us"] = float(row.inclusive_us) / maxi(1, int(row.calls))
		row["exclusive_percent"] = 100.0 * float(row.exclusive_us) / maxi(1, exclusive_total)
		rows.append(row)
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.exclusive_us) > int(b.exclusive_us))
	var result := {"scopes": rows, "exclusive_total_us": exclusive_total,
		"steps": {"count": _step_count, "total_us": _step_total,
			"mean_us": float(_step_total) / maxi(1, _step_count), "median_us": _percentile(sorted, 0.5),
			"p95_us": _percentile(sorted, 0.95), "p99_us": _percentile(sorted, 0.99),
			"max_us": _step_max, "sample_count": sorted.size(), "samples_truncated": _step_count > SAMPLE_LIMIT,
			"worst": _spikes.duplicate(true)},
		"frames": {"count": _frame_count, "max_gap_us": _frame_max},
		"solver_execution": _solver_execution.duplicate(true)}
	if solver_probe_enabled:
		var probe := _solver_probe.duplicate(true)
		probe["eligible_percent"] = 100.0 * int(probe.eligible) / maxi(1, int(probe.checks))
		# Ideal savings estimate excludes shadow comparisons, recording and
		# normal profiler overhead. A false positive invalidates deployment.
		probe["estimated_net_us"] = int(probe.verified_solve_us) - int(probe.check_us)
		result["solver_probe"] = probe
	return result
