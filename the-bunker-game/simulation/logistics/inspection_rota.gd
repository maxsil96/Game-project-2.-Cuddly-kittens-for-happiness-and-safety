extends RefCounted
## Equal-work cyclic roster, driven only by the station interval. Target
## definitions and acquisition/delivery callbacks belong to station composition,
## not saved state. Empty acquisition means unsuccessful physical inspection.
const WORK_PER_ATTEMPT := 720
const NOMINAL_CYCLE := 120
const MAX_FINDING_LENGTH := 128
var _targets: Array[String] = []
var _start: int
var _cursor := 0
var _credit := 0
var _latest: Dictionary = {}
var _pending: Array[Dictionary] = []

func _init(targets: Array = [], start_second: int = 0) -> void:
	assert(start_second >= 0)
	var seen := {}
	for target in targets:
		assert(target is String and not target.is_empty() and not seen.has(target), "Invalid inspection roster")
		seen[target] = true
		_targets.append(target)
	_start = start_second

func has_targets() -> bool:
	return not _targets.is_empty()

func can_dispatch() -> bool:
	# A failed report delivery cannot grow a backlog indefinitely: do not
	# authorize more sorties until the existing evidence has been delivered.
	return has_targets() and _pending.is_empty()

# Authorization must not change when earlier acquired evidence arrives
# during a repair. Expose only a target-specific pending boolean internally.
func has_pending_for(target: String) -> bool:
	for report in _pending:
		if report.target == target:
			return true
	return false

# One acquisition path for routine and explicit inspections. The target
# owner's finding is retained until its reporting path accepts delivery.
func acquire_target(target: String, now: int, acquire: Callable) -> bool:
	if target not in _targets:
		return false
	var acquired: Variant = acquire.call(target, now)
	var finding: Variant = acquired.get("finding") if acquired is Dictionary else acquired
	if not finding is String or finding.is_empty() or finding.length() > MAX_FINDING_LENGTH:
		return false
	var report := {"target": target, "acquired_at": now, "finding": finding}
	if acquired is Dictionary:
		if acquired.size() != 2 or not acquired.get("occurrence") is int or acquired.occurrence < 0 or acquired.occurrence > 2147483647:
			return false
		report["occurrence"] = acquired.occurrence
	_pending.append(report)
	return true

# Only the attempt boundary calls the target owner. A failed acquisition
# spends its work, without fabricating a finding or resetting a due date.
func advance_interval(contributors: int, now: int, reporting: bool, acquire: Callable, deliver: Callable, already_attempted: Array = [], active_targets: Variant = null) -> void:
	if not has_targets():
		return
	var active: Array = _targets if active_targets == null else active_targets
	# Keep the stable catalogue cursor and received/pending evidence across
	# coverage changes. Work credit is normalized to the active roster size.
	_credit += contributors * active.size()
	while not active.is_empty() and _credit >= WORK_PER_ATTEMPT:
		_credit -= WORK_PER_ATTEMPT
		for i in range(_targets.size()):
			var target := _targets[_cursor]
			_cursor = (_cursor + 1) % _targets.size()
			if target not in active:
				continue
			# Do not duplicate explicit inspection/repair at this boundary.
			if target not in already_attempted:
				acquire_target(target, now, acquire)
			break
	if reporting and not _pending.is_empty():
		var delivered := 0
		for report in _pending:
			# Target owner consumes a detached report in acquisition order.
			if deliver.call(report.duplicate()) != true:
				break
			var received := {"acquired_at": report.acquired_at, "finding": report.finding}
			if report.has("occurrence"):
				received["occurrence"] = report.occurrence
			_latest[report.target] = received
			delivered += 1
		if delivered > 0:
			_pending = _pending.slice(delivered)

# Last RECEIVED evidence and intended due time, never an assertion of live
# physical condition. Callers must gate live status on the reporting path.
func _received_at(index: int, now: int, active_targets: Variant = null) -> Dictionary:
	var target := _targets[index]
	var last: Dictionary = _latest.get(target, {})
	var active: Array = _targets if active_targets == null else active_targets
	var active_index := active.find(target)
	# Initial due estimates reflect the participating roster, not the
	# entire capability catalogue. Existing evidence keeps its own due date.
	var due := _start + ceili(float((active_index + 1) * NOMINAL_CYCLE) / active.size()) if active_index >= 0 else _start + NOMINAL_CYCLE
	if not last.is_empty():
		due = int(last.acquired_at) + NOMINAL_CYCLE
	return {"target": target, "last": last.duplicate(), "due_at": due,
		"overdue_seconds": maxi(0, now - due)}

func received_reading(target: String, now: int, active_targets: Variant = null) -> Dictionary:
	var index := _targets.find(target)
	return {} if index < 0 else _received_at(index, now, active_targets)

func received_readings(now: int, active_targets: Variant = null) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for index in range(_targets.size()):
		result.append(_received_at(index, now, active_targets))
	return result

# A retained successful explicit outcome requires its original finding, or
# a received observation at least as recent (the register may supersede it).
# Later undelivered observations alone cannot prove the original was received.
func covers_acquisition(target: String, acquired_at: int) -> bool:
	var latest: Dictionary = _latest.get(target, {})
	if not latest.is_empty() and int(latest.acquired_at) >= acquired_at:
		return true
	for report in _pending:
		if report.target == target and report.acquired_at == acquired_at:
			return true
	return false

func export_state() -> Dictionary:
	return {"cursor": _cursor, "credit": _credit, "latest": _latest.duplicate(true),
		"pending": _pending.duplicate(true)}

func _valid_evidence(record: Variant, now: int, pending: bool) -> bool:
	if not record is Dictionary or record.size() != (3 if pending else 2) + int(record.has("occurrence")):
		return false
	if record.has("occurrence") and (not record.occurrence is int or record.occurrence < 0 or record.occurrence > 2147483647):
		return false
	if not record.get("acquired_at") is int or record.acquired_at <= _start or record.acquired_at > now:
		return false
	return record.get("finding") is String and not record.finding.is_empty() and record.finding.length() <= MAX_FINDING_LENGTH

# Rebuild only from validated state. Roster membership is scenario-owned.
# At most 6 * 600 drone-seconds can remain after an undelivered report
# stops dispatch: at most five routine cycles plus a boundary and up to
# six already assigned targeted acquisitions.
func restore_state(snapshot: Dictionary, now: int, remaining_endurance: int) -> bool:
	if snapshot.size() != 4 or not snapshot.get("cursor") is int or not snapshot.get("credit") is int or not snapshot.get("latest") is Dictionary or not snapshot.get("pending") is Array:
		return false
	if not has_targets():
		return snapshot == export_state()
	if now < _start or snapshot.cursor < 0 or snapshot.cursor >= _targets.size() or snapshot.credit < 0 or snapshot.credit >= WORK_PER_ATTEMPT:
		return false
	if snapshot.latest.size() > _targets.size() or snapshot.pending.size() > 5 * _targets.size() + 7:
		return false
	if not snapshot.pending.is_empty():
		var possible: int = floori(float(snapshot.credit + remaining_endurance * _targets.size()) / WORK_PER_ATTEMPT)
		if snapshot.pending.size() + possible > 5 * _targets.size() + 7:
			return false
	var last_times := {}
	for target in snapshot.latest:
		var record: Variant = snapshot.latest[target]
		if target not in _targets or not _valid_evidence(record, now, false):
			return false
		last_times[target] = record.acquired_at
	var previous_time := _start
	for record in snapshot.pending:
		if not _valid_evidence(record, now, true) or not record.get("target") is String or record.target not in _targets:
			return false
		if record.acquired_at < previous_time or record.acquired_at <= int(last_times.get(record.target, _start)):
			return false
		previous_time = record.acquired_at
		last_times[record.target] = record.acquired_at
	_cursor = snapshot.cursor
	_credit = snapshot.credit
	_latest = snapshot.latest.duplicate(true)
	_pending.assign(snapshot.pending.duplicate(true))
	return true
