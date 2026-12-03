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
# At most four aggregate buckets (two destinations, first/repeat in capture).
# The next two frame-start gaps may include work unrelated to navigation.
const NAVIGATION_GAPS := 2
var _navigation_visits: Dictionary = {}
var _navigation_frames: Dictionary = {}
var _navigation_bucket := ""
var _navigation_remaining := 0

# Elapsed intervals only. The electrical.solve scope also includes command solves.
var _solver_execution := {"steps": 0, "reused": 0, "fallback": 0,
	"reference": 0, "fallback_reasons": {}}

func record_solver_execution(kind: String, reason: String = "") -> void:
	_solver_execution.steps += 1
	_solver_execution[kind] += 1
	if kind == "fallback":
		var reasons: Dictionary = _solver_execution.fallback_reasons
		reasons[reason] = int(reasons.get(reason, 0)) + 1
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

func record_navigation(destination: String) -> void:
	if destination not in ["electrical", "service"]:
		cancel_navigation_window()
		return
	var visits := int(_navigation_visits.get(destination, 0))
	_navigation_visits[destination] = visits + 1
	_navigation_bucket = destination + (".first" if visits == 0 else ".repeat")
	_navigation_remaining = NAVIGATION_GAPS
	if not _navigation_frames.has(_navigation_bucket):
		_navigation_frames[_navigation_bucket] = {"visits": 0, "gaps": 0, "max_gap_us": 0}
	_navigation_frames[_navigation_bucket].visits += 1

func cancel_navigation_window() -> void:
	_navigation_remaining = 0
	_navigation_bucket = ""

func record_frame_gap(duration: int) -> void:
	_frame_count += 1
	_frame_max = maxi(_frame_max, duration)
	if _navigation_remaining > 0:
		var row: Dictionary = _navigation_frames[_navigation_bucket]
		row.gaps += 1
		row.max_gap_us = maxi(row.max_gap_us, duration)
		_navigation_remaining -= 1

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
		"frames": {"count": _frame_count, "max_gap_us": _frame_max,
			"navigation": _navigation_frames.duplicate(true)},
		"solver_execution": _solver_execution.duplicate(true)}
	return result
