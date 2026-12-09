extends RefCounted
## Standalone reclamation owner. The caller supplies warehouse capacity and
## actual interval power. External handoffs are explicit two-phase transactions.
const Inventory = preload("res://simulation/logistics/warehouse_inventory.gd")
const CATEGORIES = Inventory.CATEGORIES
const IMP := "IMP-01"
const EXP := "EXP-01"
const RCL := "RCL-01"
const LINES := ["PRC-01", "PRC-02", "FAB-01", "FAB-02"]
const IDS := [IMP, EXP, RCL, "PRC-01", "PRC-02", "FAB-01", "FAB-02"]
const RAW_CAPACITY := 200
const PREPARED_CAPACITY := 10
const FINISHED_CAPACITY := 20
const DELAY := 120
const HANDOFF_LIMIT := 2147483647
const DEFAULT_FEEDER := "FDR-03"
const DESCRIPTIONS := {IMP: "RECLAMATION IMPORT", EXP: "RECLAMATION EXPORT", RCL: "RECLAIMATOR",
	"PRC-01": "PROCESSING LINE 01", "PRC-02": "PROCESSING LINE 02",
	"FAB-01": "FABRICATION LINE 01", "FAB-02": "FABRICATION LINE 02"}
const EPS := 0.0000001
const TELEMETRY_FINDING := "TELEMETRY FAULT"
const EXTERNAL_FINDINGS := ["NO COVERED FAULT", "PRIMARY FAULT", "TOOLING FAULT", "PRIMARY + TOOLING FAULT", TELEMETRY_FINDING]
const STANDBY := {IMP: 0.5, EXP: 0.5, RCL: 2.0, "PRC-01": 1.0, "PRC-02": 1.0, "FAB-01": 1.0, "FAB-02": 1.0}
const ACTIVE := {IMP: 3.0, EXP: 3.0, RCL: 18.0, "PRC-01": 12.0, "PRC-02": 12.0, "FAB-01": 16.0, "FAB-02": 16.0}
const MAINT_SECONDS := {"CHECK": 5, "DIAGNOSE": 5, "REPAIR": 30, "RESTORE": 300}
var _state: Dictionary

static func _counts(amount: int = 0) -> Dictionary:
	var result := {}
	for category in CATEGORIES:
		result[category] = amount
	return result

static func _total(counts: Dictionary) -> int:
	var total := 0
	for category in CATEGORIES:
		total += int(counts[category])
	return total

func _init(start_time: int = 0) -> void:
	_state = {"raw": _counts(), "prepared": _counts(), "finished": _counts(), "credit": _counts(),
		"deadline": _counts(-1), "machines": {}, "policy": ["AUTO", "AUTO"],
		"pair_cursor": [0, 0], "rcl_cursor": 0, "rcl_preferred": true, "export_cursor": 0, "next_handoff": 1, "export_in_flight": {},
		"rcl_telemetry": {"fault": false, "cleared_at": -1, "local": {"finding": {}, "repair_at": -1, "tooling_restored_at": -1, "due_at": start_time + 380}}}
	for i in range(IDS.size()):
		_state.machines[IDS[i]] = {"enabled": true, "shutdown": false,
			"primary_fault": false, "tooling_fault": false, "diagnosed": false,
			"work": {}, "maintenance": {}, "suspended": {},
			"due_at": start_time + 300 + 40 * i, "finding": {}, "repair_at": -1,
			"tooling_restored_at": -1, "cleared_at": {"PRIMARY": -1, "TOOLING": -1},
			"external": {"last": {}, "outcomes": {}}}

func _machine(id: String) -> Dictionary:
	return _state.machines[id]

static func _job_units(job: Dictionary, category: String) -> int:
	return int(job.units) if not job.is_empty() and job.category == category else 0

static func _output(state: Dictionary, category: String) -> int:
	var total := int(state.finished[category])
	for id in LINES:
		total += _job_units(state.machines[id].work, category)
	return total

func committed_output(category: String) -> int:
	return _output(_state, category) if category in CATEGORIES else 0

static func _prepared_claim(state: Dictionary, category: String) -> int:
	var total := 0
	for id in LINES:
		var job: Dictionary = state.machines[id].work
		if not job.is_empty() and job.mode == "FAST":
			total += _job_units(job, category)
	return total

func _available_prepared(category: String) -> int:
	return int(_state.prepared[category]) - _prepared_claim(_state, category)

func _finished_space() -> int:
	var total := 0
	for category in CATEGORIES:
		total += committed_output(category)
	return FINISHED_CAPACITY - total

func _raw_space() -> int:
	var job: Dictionary = _machine(IMP).work
	var claim := int(job.units) if not job.is_empty() and job.mode == "RETURN" else 0
	return RAW_CAPACITY - _total(_state.raw) - claim

static func _yield(units: int, credit: int) -> int:
	@warning_ignore("integer_division")
	return (3 * units + credit) / 4

func _feed_open() -> bool:
	var m := _machine(IMP)
	return m.enabled and not m.primary_fault and m.maintenance.is_empty()

func requested_kw(id: String) -> float:
	if id not in IDS:
		return 0.0
	var m := _machine(id)
	if not m.enabled:
		return 0.0
	var service: Dictionary = m.maintenance
	if not service.is_empty():
		return 3.0 if service.phase in ["CHECK", "DIAGNOSE"] else 4.0
	var job: Dictionary = m.work
	if m.primary_fault or job.is_empty() or job.remaining == 0:
		return float(STANDBY[id])
	if id in LINES and job.mode == "STRATEGIC" and not _feed_open():
		return float(STANDBY[id])
	return float(ACTIVE[id])

static func consumer_priority(id: String) -> int:
	return 10 + IDS.find(id)

func requests(include_metadata: bool = true) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for i in range(IDS.size()):
		var id: String = IDS[i]
		var kw := requested_kw(id)
		var entry := {"id": id, "requested_kw": kw, "minimum_kw": kw}
		if include_metadata:
			entry["nominal_kw"] = STANDBY[id]
			entry["description"] = DESCRIPTIONS[id]
		result.append(entry)
	return result

func _valid_allocation(allocation: Dictionary) -> bool:
	for id in IDS:
		var value: Variant = allocation.get(id)
		if not (value is int or value is float) or not is_finite(float(value)) or float(value) < 0.0 or float(value) > requested_kw(id) + EPS:
			return false
	return true

func _supplied(id: String, allocation: Dictionary) -> bool:
	var request := requested_kw(id)
	return request > 0.0 and float(allocation.get(id, 0.0)) + EPS >= request

func _idle_primary(id: String) -> bool:
	var m := _machine(id)
	return m.enabled and not m.shutdown and not m.primary_fault and not m.tooling_fault and m.maintenance.is_empty() and m.work.is_empty()

func set_enabled(id: String, enabled: bool) -> bool:
	if id not in IDS:
		return false
	var m := _machine(id)
	if enabled:
		if m.enabled and not m.shutdown:
			return false
		m.enabled = true
		m.shutdown = false
	else:
		if not m.enabled or m.shutdown:
			return false
		m.shutdown = true
		_finish_shutdown(id)
	return true

func _finish_shutdown(id: String) -> void:
	var m := _machine(id)
	if m.shutdown and m.work.is_empty() and m.maintenance.is_empty():
		m.enabled = false
		m.shutdown = false

func set_policy(pair: int, category: String) -> bool:
	if pair < 0 or pair >= 2 or (category != "AUTO" and category not in CATEGORIES.slice(pair * 2, pair * 2 + 2)) or _state.policy[pair] == category:
		return false
	_state.policy[pair] = category
	return true

# Only scenario/test callers inject latent faults. This is not a player command.
func fail_for_scenario(id: String, tooling: bool = false) -> bool:
	if id not in IDS:
		return false
	var m := _machine(id)
	var key := "tooling_fault" if tooling else "primary_fault"
	if m[key]:
		return false
	m[key] = true
	if not tooling:
		m.diagnosed = false
	return true

# The installed RCL reporting module is independent of machinery and tooling.
# Scenario hooks change only physical truth; no inspection or receipt is forged.
func fail_telemetry_for_scenario() -> bool:
	if _state.rcl_telemetry.fault:
		return false
	_state.rcl_telemetry.fault = true
	return true

func restore_telemetry_for_scenario(now: int) -> bool:
	if not _state.rcl_telemetry.fault or now < 0:
		return false
	_state.rcl_telemetry.fault = false
	_state.rcl_telemetry.cleared_at = now
	return true

func telemetry_reporting(delivered_kw: float) -> bool:
	var demand := requested_kw(RCL)
	return demand > 0.0 and delivered_kw + EPS >= demand and not _state.rcl_telemetry.fault

# Expected reporting excludes commanded shutdown and actual shed supply.
func telemetry_unexpected_loss(delivered_kw: float) -> bool:
	var machine := _machine(RCL)
	var demand := requested_kw(RCL)
	return machine.enabled and not machine.shutdown and demand > 0.0 and delivered_kw + EPS >= demand and not telemetry_reporting(delivered_kw)

# Cache only actually received local evidence. No per-step dictionary
# allocation when the report has not changed.
func observe_telemetry(delivered_kw: float) -> void:
	if telemetry_reporting(delivered_kw):
		_capture_local_telemetry()

func _capture_local_telemetry() -> void:
	var machine := _machine(RCL)
	var local: Dictionary = _state.rcl_telemetry.local
	if local.finding != machine.finding or local.repair_at != machine.repair_at or local.tooling_restored_at != machine.tooling_restored_at or local.due_at != machine.due_at:
		_state.rcl_telemetry.local = {"finding": machine.finding.duplicate(), "repair_at": machine.repair_at, "tooling_restored_at": machine.tooling_restored_at, "due_at": machine.due_at}

# Local coverage describes installed capability, not temporary electrical supply.
func local_coverage(target: String) -> bool:
	return target in IDS and _machine(target).enabled and not _machine(target).tooling_fault

func routine_external_targets() -> Array:
	var result: Array = []
	for id in IDS:
		if not local_coverage(id):
			result.append(id)
	return result

static func valid_service_finding(finding: Variant) -> bool:
	return finding is String and finding in EXTERNAL_FINDINGS

func acquire_service_finding(target: String, _now: int) -> String:
	if target not in IDS:
		return ""
	# RCL can be visited by an already assigned investigation even after
	# telemetry or local maintenance recovers during travel.
	if target == RCL and _state.rcl_telemetry.fault:
		return TELEMETRY_FINDING
	if target != RCL and local_coverage(target):
		return ""
	var m := _machine(target)
	if m.tooling_fault:
		return "PRIMARY + TOOLING FAULT" if m.primary_fault else "TOOLING FAULT"
	return "PRIMARY FAULT" if m.primary_fault else "NO COVERED FAULT"

func service_evidence(target: String) -> Dictionary:
	return _machine(target).external.duplicate(true) if target in IDS else {}

# Restore-only cross-owner evidence check. The latest physical clearing
# of either class cannot predate a successfully completed external repair.
# Later local/external work may have superseded the original class timestamp.
func has_repair_clear_evidence(target: String, completed_at: int) -> bool:
	if target not in IDS or completed_at < 0:
		return false
	var clear: Dictionary = _machine(target).cleared_at
	return maxi(maxi(clear.PRIMARY, clear.TOOLING), int(_state.rcl_telemetry.cleared_at) if target == RCL else -1) >= completed_at

static func _valid_external_last(record: Variant, now: int) -> bool:
	return record is Dictionary and (record.is_empty() or (record.size() == 2 and record.get("acquired_at") is int and record.acquired_at >= 0 and record.acquired_at <= now and valid_service_finding(record.get("finding"))))

static func _valid_external_outcome(report: Variant, kind: String, target: String, now: int) -> bool:
	return report is Dictionary and report.size() == 6 and kind in ["INSPECT", "REPAIR"] and report.get("kind") == kind and report.get("target") == target and report.get("order") is int and report.order > 0 and report.get("completed_at") is int and report.completed_at >= 0 and report.completed_at <= now and report.get("success") is bool and report.get("drone") is String and not report.drone.is_empty()

func receive_service_inspection(report: Dictionary) -> bool:
	var target: String = report.get("target", "")
	if target not in IDS or report.size() != 3:
		return false
	var record := {"acquired_at": report.get("acquired_at"), "finding": report.get("finding")}
	if not _valid_external_last(record, 2147483647) or record.is_empty() or (record.finding == TELEMETRY_FINDING and target != RCL):
		return false
	var external: Dictionary = _machine(target).external
	if not external.last.is_empty() and record.acquired_at <= external.last.acquired_at:
		return record == external.last
	external.last = record
	return true

func receive_service_outcome(report: Dictionary) -> bool:
	var target: String = report.get("target", "")
	var kind: String = report.get("kind", "")
	if target not in IDS or not _valid_external_outcome(report, kind, target, 2147483647):
		return false
	var outcomes: Dictionary = _machine(target).external.outcomes
	var previous: Dictionary = outcomes.get(kind, {})
	if not previous.is_empty() and report.order <= previous.order:
		return report == previous
	outcomes[kind] = report.duplicate(true)
	return true

# Authorization uses received external diagnosis, never latent fault truth.
# A combined diagnosis authorizes tooling only; reassess after intervention.
func _authorized_fault(target: String, at: int) -> String:
	var m := _machine(target)
	var last: Dictionary = m.external.last
	if last.is_empty() or last.acquired_at > at:
		return ""
	var outcome: Dictionary = m.external.outcomes.get("REPAIR", {})
	if not outcome.is_empty() and outcome.success and outcome.completed_at >= last.acquired_at:
		return ""
	if last.finding == TELEMETRY_FINDING:
		return "TELEMETRY" if target == RCL and _state.rcl_telemetry.cleared_at < last.acquired_at else ""
	if last.finding in ["TOOLING FAULT", "PRIMARY + TOOLING FAULT"]:
		return "TOOLING" if m.tooling_restored_at < last.acquired_at else ""
	if last.finding == "PRIMARY FAULT" and m.repair_at < last.acquired_at:
		return "PRIMARY"
	return ""

func service_authorization(kind: String, target: String, now: int) -> bool:
	if target not in IDS:
		return false
	if kind == "INSPECT":
		return not local_coverage(target)
	if kind != "REPAIR":
		return false
	var fault := _authorized_fault(target, now)
	return not fault.is_empty() and (fault == "TELEMETRY" or not local_coverage(target))

# Completion checks the diagnosis that existed at dispatch, physical fault
# continuity and local coverage. No fallback to a different fault.
func complete_service_repair(target: String, now: int, dispatched_at: int) -> bool:
	if target not in IDS or dispatched_at < 0:
		return false
	var m := _machine(target)
	var fault := _authorized_fault(target, dispatched_at)
	if fault == "TELEMETRY":
		if not _state.rcl_telemetry.fault or _state.rcl_telemetry.cleared_at >= m.external.last.acquired_at:
			return false
		_state.rcl_telemetry.fault = false
		_state.rcl_telemetry.cleared_at = now
		return true
	if local_coverage(target) or fault.is_empty() or int(m.cleared_at[fault]) >= int(m.external.last.acquired_at):
		return false
	if fault == "TOOLING":
		if not m.tooling_fault:
			return false
		m.tooling_fault = false
		if m.maintenance.get("phase") == "RESTORE":
			m.maintenance = m.suspended
			m.suspended = {}
	else:
		if not m.primary_fault or m.tooling_fault:
			return false
		m.primary_fault = false
		m.diagnosed = false
		if m.maintenance.get("phase") in ["DIAGNOSE", "REPAIR"]:
			m.maintenance = {}
	m.cleared_at[fault] = now
	_finish_shutdown(target)
	return true

func service_assessment(target: String) -> Dictionary:
	if target not in IDS:
		return {}
	var m := _machine(target)
	var last: Dictionary = m.external.last
	var source := "" if last.is_empty() else "EXTERNAL"
	var repair: Dictionary = m.external.outcomes.get("REPAIR", {})
	var local: Dictionary = _state.rcl_telemetry.local if target == RCL else m
	# A local primary inspection does not resolve a received telemetry diagnosis.
	var unresolved_telemetry: bool = last.get("finding") == TELEMETRY_FINDING and (not repair.get("success", false) or repair.get("completed_at", -1) < last.acquired_at)
	if not local.finding.is_empty() and not unresolved_telemetry and (last.is_empty() or local.finding.acquired_at > last.acquired_at):
		last = local.finding
		source = "LOCAL"
	var repair_source := "" if repair.is_empty() else "EXTERNAL"
	var local_at := maxi(local.repair_at, local.tooling_restored_at) if last.get("finding") != TELEMETRY_FINDING else -1
	if local_at >= 0 and (repair.is_empty() or local_at > repair.completed_at):
		repair = {"success": true, "completed_at": local_at}
		repair_source = "LOCAL"
	var condition: String = last.get("finding", "NOT ASSESSED")
	if (local_at >= 0 and local_at >= last.get("acquired_at", -1)) or (not repair.is_empty() and repair.success and repair.completed_at >= last.get("acquired_at", -1)):
		condition = "VERIFY AFTER REPAIR"
	return {"last": last.duplicate(), "source": source, "repair": repair.duplicate(), "repair_source": repair_source, "condition": condition}

func local_inspection_reading(target: String, allocation: Dictionary) -> Dictionary:
	if target not in IDS:
		return {}
	var m := _machine(target)
	var reporting: bool = _supplied(target, allocation) and (target != RCL or not _state.rcl_telemetry.fault)
	var local: Dictionary = _state.rcl_telemetry.local if target == RCL else m
	var result := {"due_at": local.due_at, "last": local.finding.duplicate(), "reporting": reporting}
	if reporting:
		result["maintenance"] = m.maintenance.duplicate()
	return result

# External source retains cargo until accept_return succeeds. A full hopper
# selects diversion, not an unbounded overflow inventory.
func _new_handoff(category: String, mode: String, units: int) -> Dictionary:
	var serial: int = _state.next_handoff
	_state.next_handoff += 1
	return {"category": category, "mode": mode, "units": units, "remaining": 5, "serial": serial}

# Passive hopper delivery by an identified drone. No IMP-01 power
# or work; already committed powered receipts retain their space.
# The station retires the source cargo at this exact boundary.
func deposit_damaged_components(category: String, units: int) -> Dictionary:
	if category not in CATEGORIES or units < 1 or units > Inventory.HANDLER_CAPACITY:
		return {}
	var accepted := mini(units, maxi(0, _raw_space()))
	_state.raw[category] += accepted
	return {"accepted": accepted, "diverted": units - accepted}

func begin_return(category: String, offered: int) -> int:
	if category not in CATEGORIES or offered <= 0 or not _idle_primary(IMP) or _state.next_handoff >= HANDOFF_LIMIT:
		return 0
	var space := _raw_space()
	var units := mini(10, offered)
	var mode := "DIVERT" if space == 0 else "RETURN"
	if mode == "RETURN":
		units = mini(units, space)
	_machine(IMP).work = _new_handoff(category, mode, units)
	return units

func begin_export() -> bool:
	if not _idle_primary(EXP) or not _state.export_in_flight.is_empty() or _state.next_handoff >= HANDOFF_LIMIT:
		return false
	for offset in range(4):
		var index := (int(_state.export_cursor) + offset) % 4
		var category: String = CATEGORIES[index]
		var units := mini(10, int(_state.finished[category]))
		if units > 0:
			_machine(EXP).work = _new_handoff(category, "EXPORT", units)
			_state.export_cursor = (index + 1) % 4
			return true
	return false

func handoff_claim(id: String) -> Dictionary:
	if id not in [IMP, EXP]:
		return {}
	var claim: Dictionary = _machine(id).work.duplicate()
	claim.erase("remaining")
	return claim

func ready_handoff(id: String) -> Dictionary:
	if id not in [IMP, EXP]:
		return {}
	var job: Dictionary = _machine(id).work
	return job.duplicate() if not job.is_empty() and job.remaining == 0 else {}

# Caller coordinates the matching source debit / destination acceptance.
# An elapsed handoff remains ready and retains custody until acknowledged.
func accept_handoff(id: String, expected: Dictionary) -> bool:
	var job := ready_handoff(id)
	if job.is_empty() or job != expected:
		return false
	if id == IMP and job.mode == "RETURN":
		_state.raw[job.category] += job.units
	elif id == EXP:
		if not _state.export_in_flight.is_empty():
			return false
		_state.finished[job.category] -= job.units
		_state.export_in_flight = {"category": job.category, "units": job.units, "serial": job.serial}
	_machine(id).work = {}
	_finish_shutdown(id)
	return true

# Identity evidence only; physical cargo is held by the station carrier.
func export_in_flight() -> Dictionary:
	return _state.export_in_flight.duplicate()

func complete_export(expected: Dictionary) -> bool:
	if expected.is_empty() or expected != _state.export_in_flight:
		return false
	_state.export_in_flight = {}
	return true

func _maintain(id: String, now: int) -> void:
	var m := _machine(id)
	if not m.enabled:
		return
	var current: Dictionary = m.maintenance
	if not current.is_empty():
		if m.tooling_fault and current.phase != "RESTORE":
			m.suspended = current
			m.maintenance = {"phase": "RESTORE", "remaining": 300}
		return
	var busy: bool = not m.work.is_empty()
	if m.shutdown and not busy:
		_finish_shutdown(id)
		return
	if m.tooling_fault:
		if m.primary_fault or not busy:
			m.maintenance = {"phase": "RESTORE", "remaining": 300}
		return
	if m.primary_fault:
		var phase := "REPAIR" if m.diagnosed else "DIAGNOSE"
		m.maintenance = {"phase": phase, "remaining": MAINT_SECONDS[phase]}
	elif not busy and not m.shutdown and now >= int(m.due_at):
		m.maintenance = {"phase": "CHECK", "remaining": 5}

func _rcl_candidate(category: String) -> int:
	var space := PREPARED_CAPACITY - int(_state.prepared[category])
	for n in range(mini(8, int(_state.raw[category])), 0, -1):
		if _yield(n, int(_state.credit[category])) <= space:
			return n
	return 0

func _admit_rcl(stored: Dictionary) -> void:
	var preferred := ""
	var general := ""
	var lowest := PREPARED_CAPACITY + 1
	for offset in range(4):
		var index := (int(_state.rcl_cursor) + offset) % 4
		var category: String = CATEGORIES[index]
		if _rcl_candidate(category) == 0:
			continue
		if general.is_empty():
			general = category
		var prepared := _available_prepared(category)
		if stored[category] < Inventory.CAPACITY and prepared < lowest:
			preferred = category
			lowest = prepared
	var use_preferred: bool = not preferred.is_empty() and (_state.rcl_preferred or general.is_empty())
	var selected := preferred if use_preferred else general
	if selected.is_empty():
		return
	_machine(RCL).work = {"category": selected, "mode": "PREPARE", "units": _rcl_candidate(selected), "remaining": 5}
	if not use_preferred:
		_state.rcl_cursor = (CATEGORIES.find(selected) + 1) % 4
	_state.rcl_preferred = not use_preferred

func _uncommitted_requirement(category: String, allowance: Dictionary) -> int:
	return int(allowance[category]) - committed_output(category)

func _line_candidate(category: String, allowance: Dictionary, now: int, feed: bool) -> Dictionary:
	var units := mini(5, mini(_finished_space(), _uncommitted_requirement(category, allowance)))
	if units <= 0:
		return {}
	var prepared := _available_prepared(category)
	if prepared > 0:
		units = mini(units, prepared)
		return {"category": category, "mode": "FAST", "units": units, "remaining": 4 * units}
	if not feed or int(_state.deadline[category]) < 0 or now < int(_state.deadline[category]):
		return {}
	return {"category": category, "mode": "STRATEGIC", "units": units, "remaining": 12 * units}

func _admit_line(id: String, allowance: Dictionary, now: int, feed: bool) -> void:
	@warning_ignore("integer_division")
	var pair := LINES.find(id) / 2
	var base := 2 * pair
	var first: int = _state.pair_cursor[pair]
	var policy: String = _state.policy[pair]
	if policy != "AUTO":
		first = CATEGORIES.find(policy) - base
	else:
		var other_id: String = LINES[base + (1 if id == LINES[base] else 0)]
		var other: Dictionary = _machine(other_id).work
		if not other.is_empty():
			first = 1 - (CATEGORIES.find(other.category) - base)
	for index in [first, 1 - first]:
		var category: String = CATEGORIES[base + index]
		var candidate := _line_candidate(category, allowance, now, feed)
		if not candidate.is_empty():
			_machine(id).work = candidate
			if policy == "AUTO":
				_state.pair_cursor[pair] = 1 - index
			return

static func _valid_counts(value: Variant, low: int, high: int) -> bool:
	if not value is Dictionary or value.size() != 4:
		return false
	for category in CATEGORIES:
		var n: Variant = value.get(category)
		if not n is int or n < low or n > high:
			return false
	return true

func _valid_warehouse(stored: Dictionary, allowance: Dictionary) -> bool:
	if not _valid_counts(stored, 0, Inventory.CAPACITY) or not _valid_counts(allowance, 0, Inventory.CAPACITY):
		return false
	for category in CATEGORIES:
		if stored[category] + allowance[category] > Inventory.CAPACITY or committed_output(category) > allowance[category]:
			return false
	return true

# Returns acceptance, not whether demand changed. Caller collects the revised
# requests once after reconciliation before integrating the next second.
func reconcile(stored: Dictionary, allowance: Dictionary, allocation: Dictionary, now: int, production_available: bool = true) -> bool:
	if now < 0 or not _valid_warehouse(stored, allowance) or not _valid_allocation(allocation):
		return false
	for category in CATEGORIES:
		if stored[category] == Inventory.CAPACITY:
			_state.deadline[category] = -1
			for pair in range(2):
				if _state.policy[pair] == category:
					_state.policy[pair] = "AUTO"
		elif _state.deadline[category] == -1:
			_state.deadline[category] = now + DELAY
	# Capture prior readiness before changing any requests.
	var ready := {}
	for id in IDS:
		ready[id] = _supplied(id, allocation)
	for id in IDS:
		_maintain(id, now)
		_finish_shutdown(id)
	if not production_available:
		return true
	if ready[RCL] and _idle_primary(RCL):
		_admit_rcl(stored)
	var feed: bool = ready[IMP] and _feed_open() and not _machine(IMP).shutdown
	for id in LINES:
		if ready[id] and _idle_primary(id):
			_admit_line(id, allowance, now, feed)
	return true

func _complete_local(id: String, now: int) -> void:
	var m := _machine(id)
	var service: Dictionary = m.maintenance
	var phase: String = service.phase
	m.maintenance = {}
	match phase:
		"RESTORE":
			m.tooling_fault = false
			m.tooling_restored_at = now
			m.cleared_at.TOOLING = now
			m.maintenance = m.suspended
			m.suspended = {}
		"CHECK", "DIAGNOSE":
			m.diagnosed = m.primary_fault
			m.finding = {"acquired_at": now, "finding": "PRIMARY FAULT" if m.primary_fault else "NO COVERED FAULT"}
			if phase == "CHECK":
				m.due_at = now + 300
			# Do not lose diagnosis when an OFF request is finishing work.
		"REPAIR":
			m.primary_fault = false
			m.diagnosed = false
			m.repair_at = now
			m.cleared_at.PRIMARY = now
	_finish_shutdown(id)

func _complete_primary(id: String) -> void:
	var m := _machine(id)
	var job: Dictionary = m.work
	var category: String = job.category
	var units: int = job.units
	if id in [IMP, EXP]:
		return # Explicit external acceptance at a coherent boundary.
	if id == RCL:
		var credit := int(_state.credit[category])
		_state.raw[category] -= units
		_state.prepared[category] += _yield(units, credit)
		_state.credit[category] = (3 * units + credit) % 4
	else:
		if job.mode == "FAST":
			_state.prepared[category] -= units
		_state.finished[category] += units
	m.work = {}
	_finish_shutdown(id)

func advance_interval(allocation: Dictionary, now: int) -> bool:
	if now < 0 or not _valid_allocation(allocation):
		return false
	var rcl_reported := telemetry_reporting(float(allocation.get(RCL, 0.0)))
	var primary: Array[String] = []
	var maintenance: Array[String] = []
	var feed := _feed_open() and _supplied(IMP, allocation)
	for id in IDS:
		var m := _machine(id)
		if not _supplied(id, allocation):
			continue
		if not m.maintenance.is_empty():
			if m.maintenance.phase == "RESTORE" or not m.tooling_fault:
				maintenance.append(id)
		elif not m.primary_fault and not m.work.is_empty() and m.work.remaining > 0:
			if id not in LINES or m.work.mode != "STRATEGIC" or feed:
				primary.append(id)
	# Eligibility was captured before any completed work changes a dependency.
	for id in primary:
		var m := _machine(id)
		m.work.remaining -= 1
		if m.work.remaining == 0:
			_complete_primary(id)
	for id in maintenance:
		var m := _machine(id)
		m.maintenance.remaining -= 1
		if m.maintenance.remaining == 0:
			_complete_local(id, now)
	if rcl_reported:
		_capture_local_telemetry()
	return true

# A production-inhibited warehouse fixture cannot contain reclamation cargo.
# Check the coherent cross-owner state without making admissions/observations.
func valid_station_boundary(stored: Dictionary, allowance: Dictionary, production_available: bool) -> bool:
	if not _valid_warehouse(stored, allowance):
		return false
	for category in CATEGORIES:
		if (stored[category] == Inventory.CAPACITY) != (_state.deadline[category] == -1):
			return false
		if stored[category] == Inventory.CAPACITY and category in _state.policy:
			return false
	if not production_available:
		if not _state.export_in_flight.is_empty():
			return false
		for key in ["raw", "prepared", "finished", "credit"]:
			if _total(_state[key]) != 0:
				return false
		for id in IDS:
			if not _machine(id).work.is_empty():
				return false
	return true

# Read-only assessment of the same admission predicates as the scheduler.
# Only project this for a powered idle machine. Never advance or reserve here.
func admission_observation(id: String, stored: Dictionary, allowance: Dictionary, now: int, allocation: Dictionary, production_available: bool, warehouse_reporting: bool) -> Dictionary:
	if id != RCL and id not in LINES:
		return {}
	if not _supplied(id, allocation) or not _idle_primary(id) or (id == RCL and _state.rcl_telemetry.fault):
		return {}
	if not production_available:
		return {"reason": "NOT COMMISSIONED"}
	if id == RCL:
		if _total(_state.raw) == 0:
			return {"reason": "RAW HOPPER EMPTY"}
		for category in CATEGORIES:
			if _rcl_candidate(category) > 0:
				return {"reason": "READY"}
		return {"reason": "PREPARED BUFFERS FULL"}
	if not warehouse_reporting:
		return {"reason": "WAREHOUSE NO DATA"}
	@warning_ignore("integer_division")
	var base := (LINES.find(id) / 2) * 2
	var feed: bool = _feed_open() and _supplied(IMP, allocation) and not _machine(IMP).shutdown
	var required := false
	var full := true
	var delay := -1
	var waiting_import := false
	for index in range(base, base + 2):
		var category: String = CATEGORIES[index]
		full = full and int(stored[category]) == Inventory.CAPACITY
		if _uncommitted_requirement(category, allowance) <= 0:
			continue
		required = true
		if not _line_candidate(category, allowance, now, feed).is_empty():
			return {"reason": "READY"}
		if _available_prepared(category) > 0:
			continue
		var deadline: int = _state.deadline[category]
		if deadline > now:
			var remaining := deadline - now
			delay = remaining if delay < 0 else mini(delay, remaining)
		else:
			waiting_import = true
	if not required:
		return {"reason": "STOCK TARGET MET" if full else "STOCK COMMITTED"}
	if _finished_space() <= 0:
		return {"reason": "OUTPUT STAGE FULL"}
	if waiting_import:
		return {"reason": "IMPORT UNAVAILABLE"}
	if delay >= 0:
		return {"reason": "MFG. DELAY", "remaining": delay}
	return {"reason": "AWAITING FEEDSTOCK"}

# Detached live telemetry, distinct from physical truth and saved evidence.
# A powered reporting path is required for numeric material quantities.
# Narrow overview observation: strategic production draws raw feed through
# IMP directly, not via a tracked carrier. No stock or job snapshot.
func strategic_feed_activity(allocation: Dictionary) -> bool:
	if not _feed_open() or not _supplied(IMP, allocation):
		return false
	for id in LINES:
		var machine := _machine(id)
		var work: Dictionary = machine.work
		if machine.enabled and not machine.primary_fault and machine.maintenance.is_empty() and _supplied(id, allocation) and work.get("mode") == "STRATEGIC" and int(work.get("remaining", 0)) > 0:
			return true
	return false

# Compact overview observation; use the same reporting and supplied-work
# predicates as the detailed plant instrument, without its work snapshots.
func overview_reading(allocation: Dictionary) -> Dictionary:
	var rcl_reporting := telemetry_reporting(float(allocation.get(RCL, 0.0)))
	var raw_reporting := _supplied(IMP, allocation) or rcl_reporting
	var finished_reporting := _supplied(EXP, allocation)
	var feed := _feed_open() and _supplied(IMP, allocation)
	var reported := 0
	var active := 0
	var process_reported := 0
	var processing := 0
	for id in IDS:
		var reporting: bool = _supplied(id, allocation) and (id != RCL or rcl_reporting)
		if not reporting:
			continue
		reported += 1
		var m := _machine(id)
		var primary: bool = m.maintenance.is_empty() and not m.primary_fault and not m.work.is_empty() and m.work.remaining > 0 and (id not in LINES or m.work.mode != "STRATEGIC" or feed)
		var maintenance: bool = not m.maintenance.is_empty() and (m.maintenance.phase == "RESTORE" or not m.tooling_fault)
		active += int(primary or maintenance)
		if id == RCL or id in LINES:
			process_reported += 1
			processing += int(primary)
		if id in LINES:
			finished_reporting = true
	var result := {"reported": reported, "total": IDS.size(), "active": active, "process_reported": process_reported, "processing": processing}
	if raw_reporting:
		result["raw"] = _total(_state.raw)
		result["raw_capacity"] = RAW_CAPACITY
	if finished_reporting:
		result["finished"] = _total(_state.finished)
		result["finished_capacity"] = FINISHED_CAPACITY
	return result

func readings(allocation: Dictionary, production_available: bool) -> Dictionary:
	var result := {"production_available": production_available, "equipment": {},
		"policy": _state.policy.duplicate(), "raw": {"capacity": RAW_CAPACITY},
		"prepared": {}, "finished": {"capacity": FINISHED_CAPACITY}, "cycles": {}}
	var powered := {}
	for id in IDS:
		powered[id] = _supplied(id, allocation)
	var feed := _feed_open() and bool(powered[IMP])
	var rcl_reporting: bool = powered[RCL] and not _state.rcl_telemetry.fault
	var raw_reporting: bool = powered[IMP] or rcl_reporting
	var finished_reporting: bool = powered[EXP]
	for id in LINES:
		finished_reporting = finished_reporting or bool(powered[id])
	result.raw["reporting"] = raw_reporting
	result.finished["reporting"] = finished_reporting
	if raw_reporting:
		result.raw["counts"] = _state.raw.duplicate()
		result.raw["total"] = _total(_state.raw)
	if finished_reporting:
		result.finished["counts"] = _state.finished.duplicate()
		result.finished["total"] = _total(_state.finished)
		result.finished["reserved"] = FINISHED_CAPACITY - _finished_space() - _total(_state.finished)
	for i in range(CATEGORIES.size()):
		var category: String = CATEGORIES[i]
		@warning_ignore("integer_division")
		var base := (i / 2) * 2
		var reporting: bool = rcl_reporting or powered[LINES[base]] or powered[LINES[base + 1]]
		var buffer := {"id": "BUF-0%d" % (i + 1), "category": category,
			"capacity": PREPARED_CAPACITY, "reporting": reporting}
		if reporting:
			buffer["stored"] = _state.prepared[category]
			buffer["reserved"] = _prepared_claim(_state, category)
		result.prepared[category] = buffer
		if reporting or finished_reporting:
			result.cycles[category] = {"deadline": _state.deadline[category], "committed": committed_output(category)}
	for id in IDS:
		var m := _machine(id)
		var reporting: bool = powered[id] and (id != RCL or rcl_reporting)
		var local: Dictionary = _state.rcl_telemetry.local if id == RCL else m
		var entry := {"id": id, "enabled": m.enabled and not m.shutdown,
			"shutdown_pending": m.shutdown, "reporting": reporting,
			"requested_kw": requested_kw(id), "delivered_kw": float(allocation.get(id, 0.0)),
			"status": "OFF" if not m.enabled else ("STANDBY" if reporting else "UNAVAILABLE"),
			"last_finding": local.finding.duplicate(true), "repair_at": local.repair_at}
		# Independent observed conditions; maintenance/shutdown may take
		# precedence in the primary caption without hiding a diagnosis.
		if id == IMP:
			# Lack of supplied readiness is itself observable electrically.
			# Pending shutdown prevents new strategic admissions.
			entry["strategic_feed_available"] = feed and not m.shutdown
		if reporting:
			entry["diagnosed_fault"] = m.diagnosed
			entry["restoring_tooling"] = m.maintenance.get("phase") == "RESTORE"
			entry["work"] = m.work.duplicate(true)
			entry["maintenance"] = m.maintenance.duplicate(true)
			entry["due_at"] = m.due_at
			if not m.maintenance.is_empty():
				entry.status = "RESTORING" if m.maintenance.phase == "RESTORE" else "ACTIVE"
			elif m.diagnosed:
				entry.status = "FAULT"
			elif m.primary_fault:
				entry.status = "BLOCKED"
			elif not m.work.is_empty():
				if id in LINES and m.work.mode == "STRATEGIC" and not feed:
					entry.status = "BLOCKED"
					entry["blocked_cause"] = "IMPORT SUPPLY" if not powered[IMP] else "IMPORT UNAVAILABLE"
				elif m.work.remaining == 0:
					entry.status = "BLOCKED"
					entry["blocked_cause"] = "HANDOFF ACCEPTANCE"
				else:
					entry.status = "ACTIVE"
			if m.shutdown:
				entry.status = "SHUTDOWN"
		elif m.enabled and requested_kw(id) > 0.0:
			entry["blocked_cause"] = "NO TELEMETRY" if powered[id] else "POWER"
			if powered[id]:
				entry.status = "NO TELEMETRY"
		result.equipment[id] = entry
	return result

# This snapshot is physical truth for persistence/test fixtures, not telemetry.
func export_state() -> Dictionary:
	return _state.duplicate(true)

static func _valid_service(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	if value.is_empty():
		return true
	var phase: Variant = value.get("phase")
	return value.size() == 2 and phase in MAINT_SECONDS and value.get("remaining") is int and value.remaining > 0 and value.remaining <= MAINT_SECONDS[phase]

static func _valid_work(id: String, value: Variant) -> bool:
	if not value is Dictionary:
		return false
	if value.is_empty():
		return true
	if value.size() != (5 if id in [IMP, EXP] else 4) or value.get("category") not in CATEGORIES or not value.get("units") is int or value.units <= 0 or not value.get("remaining") is int:
		return false
	if id in [IMP, EXP] and (not value.get("serial") is int or value.serial <= 0 or value.serial >= HANDOFF_LIMIT):
		return false
	var mode: Variant = value.get("mode")
	var limit := 5
	var max_units := 10
	if id == IMP:
		if mode not in ["RETURN", "DIVERT"]:
			return false
	elif id == EXP:
		if mode != "EXPORT":
			return false
	elif id == RCL:
		if mode != "PREPARE":
			return false
		max_units = 8
	else:
		@warning_ignore("integer_division")
		var pair := LINES.find(id) / 2
		if mode not in ["FAST", "STRATEGIC"] or value.category not in CATEGORIES.slice(pair * 2, pair * 2 + 2):
			return false
		max_units = 5
		limit = int(value.units) * (4 if mode == "FAST" else 12)
	return value.units <= max_units and value.remaining >= (0 if id in [IMP, EXP] else 1) and value.remaining <= limit

static func _valid_machine(id: String, m: Variant, now: int, telemetry_clear: int = -1) -> bool:
	if not m is Dictionary or m.size() != 14:
		return false
	for key in ["enabled", "shutdown", "primary_fault", "tooling_fault", "diagnosed"]:
		if not m.get(key) is bool:
			return false
	if not _valid_work(id, m.get("work")) or not _valid_service(m.get("maintenance")) or not _valid_service(m.get("suspended")):
		return false
	if not m.get("due_at") is int or m.due_at < 0 or not m.get("repair_at") is int or m.repair_at < -1 or m.repair_at > now:
		return false
	var clear: Variant = m.get("cleared_at")
	if not clear is Dictionary or clear.size() != 2 or not m.get("tooling_restored_at") is int:
		return false
	for fault in ["PRIMARY", "TOOLING"]:
		if not clear.get(fault) is int or clear[fault] < -1 or clear[fault] > now:
			return false
	if m.tooling_restored_at < -1 or m.tooling_restored_at > clear.TOOLING or m.repair_at > clear.PRIMARY:
		return false
	var external: Variant = m.get("external")
	if not external is Dictionary or external.size() != 2 or not _valid_external_last(external.get("last"), now) or not external.get("outcomes") is Dictionary:
		return false
	if external.last.get("finding") == TELEMETRY_FINDING and id != RCL:
		return false
	for kind in external.outcomes:
		if not kind is String or not _valid_external_outcome(external.outcomes[kind], kind, id, now):
			return false
	var repair: Dictionary = external.outcomes.get("REPAIR", {})
	if not repair.is_empty() and repair.success and maxi(maxi(clear.PRIMARY, clear.TOOLING), telemetry_clear) < repair.completed_at:
		return false
	var finding: Variant = m.get("finding")
	if not finding is Dictionary:
		return false
	if not finding.is_empty() and (finding.size() != 2 or not finding.get("acquired_at") is int or finding.acquired_at < 0 or finding.acquired_at > now or finding.get("finding") not in ["PRIMARY FAULT", "NO COVERED FAULT"]):
		return false
	if m.diagnosed and (not m.primary_fault or finding.get("finding") != "PRIMARY FAULT"):
		return false
	if not m.enabled and (m.shutdown or not m.work.is_empty() or not m.maintenance.is_empty() or not m.suspended.is_empty()):
		return false
	if m.shutdown and m.work.is_empty() and m.maintenance.is_empty():
		return false # Safe shutdown completes synchronously at this boundary.
	if not m.suspended.is_empty():
		if m.maintenance.get("phase") != "RESTORE" or m.suspended.phase == "RESTORE":
			return false
		if m.suspended.phase in ["DIAGNOSE", "REPAIR"] and not m.primary_fault:
			return false
		if m.suspended.phase == "REPAIR" and not m.diagnosed:
			return false
		if m.suspended.phase == "CHECK" and not m.work.is_empty():
			return false
	var phase: String = m.maintenance.get("phase", "")
	if phase == "RESTORE" and not m.tooling_fault:
		return false
	if phase in ["DIAGNOSE", "REPAIR"] and not m.primary_fault:
		return false
	if phase == "REPAIR" and not m.diagnosed:
		return false
	if phase == "CHECK" and not m.work.is_empty():
		return false
	return true

static func _valid_state(state: Dictionary, now: int) -> bool:
	if state.size() != 14 or now < 0:
		return false
	if not _valid_counts(state.get("raw"), 0, RAW_CAPACITY) or not _valid_counts(state.get("prepared"), 0, PREPARED_CAPACITY) or not _valid_counts(state.get("finished"), 0, FINISHED_CAPACITY) or not _valid_counts(state.get("credit"), 0, 3) or not _valid_counts(state.get("deadline"), -1, now + DELAY):
		return false
	var machines: Variant = state.get("machines")
	if not machines is Dictionary or machines.size() != IDS.size():
		return false
	var telemetry: Variant = state.get("rcl_telemetry")
	if not telemetry is Dictionary or telemetry.size() != 3 or not telemetry.get("fault") is bool or not telemetry.get("cleared_at") is int or telemetry.cleared_at < -1 or telemetry.cleared_at > now:
		return false
	var local: Variant = telemetry.get("local")
	if not local is Dictionary or local.size() != 4 or not local.get("due_at") is int or local.due_at < 0 or local.due_at > now + 380:
		return false
	for key in ["repair_at", "tooling_restored_at"]:
		if not local.get(key) is int or local[key] < -1 or local[key] > now:
			return false
	if not _valid_external_last(local.get("finding"), now) or local.finding.get("finding", "NO COVERED FAULT") not in ["PRIMARY FAULT", "NO COVERED FAULT"]:
		return false
	for id in IDS:
		if not _valid_machine(id, machines.get(id), now, telemetry.cleared_at if id == RCL else -1):
			return false
	var policy: Variant = state.get("policy")
	var cursors: Variant = state.get("pair_cursor")
	if not policy is Array or policy.size() != 2 or not cursors is Array or cursors.size() != 2:
		return false
	for pair in range(2):
		if policy[pair] != "AUTO" and policy[pair] not in CATEGORIES.slice(pair * 2, pair * 2 + 2):
			return false
		if not cursors[pair] is int or cursors[pair] not in [0, 1]:
			return false
	for key in ["rcl_cursor", "export_cursor"]:
		if not state.get(key) is int or state[key] < 0 or state[key] >= 4:
			return false
	if not state.get("rcl_preferred") is bool or not state.get("next_handoff") is int or state.next_handoff < 1 or state.next_handoff > HANDOFF_LIMIT:
		return false
	var serials: Array = []
	for id in [IMP, EXP]:
		var handoff: Dictionary = machines[id].work
		if not handoff.is_empty():
			if handoff.serial >= state.next_handoff or handoff.serial in serials:
				return false
			serials.append(handoff.serial)
	var flight: Variant = state.get("export_in_flight")
	if not flight is Dictionary:
		return false
	if not flight.is_empty():
		if flight.size() != 3 or flight.get("category") not in CATEGORIES or not flight.get("units") is int or flight.units < 1 or flight.units > 10 or not flight.get("serial") is int or flight.serial < 1 or flight.serial >= state.next_handoff or flight.serial in serials or not machines[EXP].work.is_empty():
			return false
	var incoming: Dictionary = machines[IMP].work
	var raw_claim := int(incoming.units) if not incoming.is_empty() and incoming.mode == "RETURN" else 0
	if _total(state.raw) + raw_claim > RAW_CAPACITY:
		return false
	var prep: Dictionary = machines[RCL].work
	var finished_charge := 0
	for category in CATEGORIES:
		var n := _job_units(prep, category)
		if n > state.raw[category] or state.prepared[category] + _yield(n, state.credit[category]) > PREPARED_CAPACITY:
			return false
		if _prepared_claim(state, category) > state.prepared[category] or _job_units(machines[EXP].work, category) > state.finished[category]:
			return false
		finished_charge += _output(state, category)
	return finished_charge <= FINISHED_CAPACITY

func restore_state(snapshot: Dictionary, now: int) -> bool:
	if not _valid_state(snapshot, now):
		return false
	_state = snapshot.duplicate(true)
	return true
