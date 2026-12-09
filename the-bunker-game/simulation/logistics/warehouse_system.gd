extends RefCounted
## Timed warehouse owner. No station/UI calls or local electrical solver.
## The caller reconciles at coherent boundaries, solves the requested loads,
## then advances one elapsed second with the actual delivered allocation.
const Inventory = preload("res://simulation/logistics/warehouse_inventory.gd")
const RailGraph = preload("res://simulation/logistics/warehouse_rail_graph.gd")
const RECEIVING := "RCV-01"
const DISPATCH := "DSP-01"
const DOCKS := ["DCK-01", "DCK-02"]
const ORDINARY_CONSUMERS := ["HND-01", "HND-02", RECEIVING, DISPATCH]
const CONSUMERS := ["HND-01", "HND-02", RECEIVING, DISPATCH, "DCK-01", "DCK-02"]
const RACK_IDS := ["STG-01", "STG-02", "STG-03", "STG-04"]
const DEFAULT_FEEDER := "FDR-03"
const DOCK_STANDBY_KW := 0.5
const DOCK_ACTIVE_KW := 3.0
const RETRIEVAL_SECONDS := 12
const LOCAL_INSPECTION_SECONDS := 5
const ROUTINE_INSPECTION_INTERVAL := 300
const ROUTINE_INSPECTION_STAGGER := 60
const LOCAL_REPAIR_SECONDS := 10
const LOCAL_TARGETS := ["HND-01", "HND-02", "DCK-01", "DCK-02"]
const EXTERNAL_TARGETS := ["STG-01", "STG-02", "STG-03", "STG-04", "RCV-01", "DSP-01", "DCK-01", "DCK-02", "HND-01", "HND-02"]
const FINDING_FAULT := "SERVICE FAULT REPORTED"
const FINDING_CLEAR := "NO COVERED FAULT REPORTED"
const FINDING_REPLACEMENT := "DRIVE MODULE REPLACEMENT REQUIRED"
const REPLACEMENT_TARGET := "HND-01"
const REPLACEMENT_CATEGORY := "MECHANICAL"
const REPLACEMENT_UNITS := 5
const DESCRIPTIONS := {"HND-01": "WAREHOUSE HANDLER 01", "HND-02": "WAREHOUSE HANDLER 02",
	RECEIVING: "WAREHOUSE RECEIVING", DISPATCH: "WAREHOUSE DISPATCH",
	"DCK-01": "WAREHOUSE MAINTENANCE DOCK 01", "DCK-02": "WAREHOUSE MAINTENANCE DOCK 02"}
const SUPPLY_EPS := 0.0000001
const POSITION_SECONDS := 8
const RETURN_SECONDS := 6
const REDEPLOY_SECONDS := 8
const EXTERNAL_HANDOFF_SECONDS := 2
const RECEIVING_LOAD_SECONDS := 2
const DISPATCH_UNLOAD_SECONDS := 2
const RACK_LOAD_SECONDS := 3
const RACK_UNLOAD_SECONDS := 3
var _inventory := Inventory.new()
# Installed stations provide the shared capacity admission boundary. Standalone
# warehouse fixtures retain their independent owner contract; no guard is saved.
var _receipt_guard: Callable
var _release_guard: Callable
var _demand: Dictionary = {}
var _enabled: Dictionary = {}
var _operable: Dictionary = {}
var _accessible: Dictionary = {}
# Timers contain remaining active seconds for the current phase only.
var _timers: Dictionary = {}
# Separate operational travel clock; task timers and custody remain frozen during return/redeployment.
var _parking: Dictionary = {}
var _rail_graph := RailGraph.new()
# Route identity is retained independently of task/parking clocks. No
# ordinary occupation or traffic exclusion is introduced in F1.
var _routes: Dictionary = {}
# Representative diagnosed drive and dock service-mechanism faults. Dock
# controller/telemetry remains independent of its failed service mechanism.
var _faults: Dictionary = {}
var _maintenance: Dictionary = {}
# One representative material-dependent handler fault. Removed assemblies
# remain at the dock until a real scrap transport path is commissioned.
var _replacement_required := false
var _replacement_scrap := 0
var _local_inspections: Dictionary = {}
var _inspection_start: int
var _service_evidence: Dictionary = {}
var _outbound_streak := 0
# Runtime-only derived demand and proof of no assignment work. A timer
# decrement alone does not change demand, except retrieval (which changes
# swept interlock eligibility and already dirties reconciliation).
var _demand_cache: Dictionary = {}
var _idle_quiescent := false
var force_uncached_demand_for_test := false
var _dirty := true:
	set(value):
		_dirty = value
		if value:
			_invalidate_demand()
var _last_ready: Array = []
var _last_stations: Array = []

func _invalidate_demand() -> void:
	_demand_cache.clear()
	_idle_quiescent = false

# A previously reconciled, parked, empty-work owner cannot admit any
# assignment in response to changed supply. Still check both due times.
# Commands, receipts, failures, recovery and restore revoke this proof.
func can_skip_idle_reconcile(now: int) -> bool:
	return not force_uncached_demand_for_test and _idle_quiescent and not _dirty \
		and now < int(_local_inspections["HND-01"].due_at) and now < int(_local_inspections["HND-02"].due_at)

func _update_idle_proof() -> void:
	_idle_quiescent = false
	if _dirty or not _timers.is_empty() or _outbound_streak != 0:
		return
	for id in Inventory.HANDLERS:
		if _faults[id] or _parking[id].mode != "PARKED" or _maintenance[id].phase != "IDLE":
			return
	for category in Inventory.CATEGORIES:
		if int(_demand[category]) != 0 or _inventory.available_receiving(category) != 0:
			return
	_idle_quiescent = true

func _init(start_time: int = 0) -> void:
	_inspection_start = start_time
	for category in Inventory.CATEGORIES:
		_demand[category] = 0
		_accessible[category] = true
	for id in CONSUMERS:
		_enabled[id] = true
		_operable[id] = true
	for id in EXTERNAL_TARGETS:
		_faults[id] = false
		_service_evidence[id] = {"last": {}, "outcomes": {}}
	for id in Inventory.HANDLERS:
		_parking[id] = {"mode": "PARKED", "remaining": 0, "shutdown": false, "origin": {}}
		_maintenance[id] = {"phase": "IDLE", "remaining": 0}
		_local_inspections[id] = {"due_at": _initial_inspection_due(id), "last": {}, "recovery_last": {}, "repair": {}}
		_routes[id] = {"work": {}, "travel": {}, "timing": {"empty": {}, "loaded": {}, "travel": {}}, "blocked": false, "retrieval_start": {}}

static func handoff_seconds(_units: int) -> int:
	return EXTERNAL_HANDOFF_SECONDS

# Each custody leg ends in a stationary transfer at its endpoint.
# Remaining time plus the picked flag determines the phase; there is no
# duplicate phase clock or continuous position in the owner.
static func transfer_dwell_seconds(job: Dictionary, picked: bool) -> int:
	if job.direction == Inventory.INBOUND:
		return RACK_UNLOAD_SECONDS if picked else RECEIVING_LOAD_SECONDS
	return DISPATCH_UNLOAD_SECONDS if picked else RACK_LOAD_SECONDS

static func loaded_travel_seconds(units: int) -> int:
	# Loaded traversal has a fixed travel floor and a modest cargo penalty.
	return POSITION_SECONDS + ceili(float(units) / 3.0)

static func handler_leg_seconds(job: Dictionary, picked: bool) -> int:
	return (loaded_travel_seconds(int(job.units)) if picked else POSITION_SECONDS) + transfer_dwell_seconds(job, picked)

static func transfer_phase(job: Dictionary, picked: bool) -> String:
	if job.direction == Inventory.INBOUND:
		return "RACK UNLOAD" if picked else "RCV LOAD"
	return "DSP UNLOAD" if picked else "RACK LOAD"

func _usable(id: String) -> bool:
	return _enabled[id] and _operable[id] and not (id in ORDINARY_CONSUMERS and _faults[id])

static func dock_for_handler(id: String) -> String:
	return DOCKS[Inventory.HANDLERS.find(id)]

static func handler_for_dock(id: String) -> String:
	return Inventory.HANDLERS[DOCKS.find(id)]

# Representative drive failure at an observed simulation boundary.
# This remains a scenario input, not a player command or random source.
func fail_drive_for_scenario(id: String) -> bool:
	if id not in Inventory.HANDLERS or _faults[id] or _parking[id].mode not in ["WORK", "PARKED", "RETURN", "REDEPLOY"]:
		return false
	var mode: String = _parking[id].mode
	_faults[id] = true
	if mode == "PARKED":
		_maintenance[id] = {"phase": "INSPECT", "remaining": LOCAL_INSPECTION_SECONDS}
	else:
		# A return or redeployment already retains the original work
		# phase. Retrieval departs from its CURRENT physical anchor.
		var origin: Dictionary = _task_origin(id) if mode == "WORK" else _parking[id].origin.duplicate(true)
		_set_motion(id, "RETRIEVE", RETRIEVAL_SECONDS, origin)
	_dirty = true
	_refresh_rail_constraints()
	return true

func fail_replacement_for_scenario() -> bool:
	if _replacement_required or _replacement_scrap + REPLACEMENT_UNITS > Inventory.CAPACITY or not fail_drive_for_scenario(REPLACEMENT_TARGET):
		return false
	_replacement_required = true
	return true

# Actionable received local diagnosis, not a generic inferred drive fault.
func replacement_requirement() -> Dictionary:
	var assessment := service_assessment(REPLACEMENT_TARGET)
	if assessment.condition != FINDING_REPLACEMENT or assessment.source != "LOCAL":
		return {}
	return {"category": REPLACEMENT_CATEGORY, "units": REPLACEMENT_UNITS, "diagnosis_at": assessment.last.acquired_at}

func accept_local_replacement(diagnosis_at: int) -> bool:
	var requirement := replacement_requirement()
	if not _replacement_required or _maintenance[REPLACEMENT_TARGET].phase != "WAIT MATERIAL" or requirement.is_empty() or requirement.diagnosis_at != diagnosis_at:
		return false
	_maintenance[REPLACEMENT_TARGET] = {"phase": "REPAIR", "remaining": LOCAL_REPAIR_SECONDS}
	_dirty = true
	return true

func local_replacement_work() -> bool:
	return _replacement_required and _maintenance[REPLACEMENT_TARGET].phase == "REPAIR"

func local_replacement_completed(now: int) -> bool:
	return not _replacement_required and _local_inspections[REPLACEMENT_TARGET].repair.get("completed_at") == now

func valid_local_replacement_custody(diagnosis_at: int, installed: bool, now: int) -> bool:
	var evidence: Dictionary = _local_inspections[REPLACEMENT_TARGET]
	if evidence.recovery_last.get("finding") != FINDING_REPLACEMENT or evidence.recovery_last.get("acquired_at") != diagnosis_at:
		return false
	if installed:
		var completed: int = evidence.repair.get("completed_at", -1)
		return not _replacement_required and evidence.repair.get("success", false) and completed >= diagnosis_at + LOCAL_REPAIR_SECONDS and completed <= now
	return local_replacement_work()

# Passive removed modules remain available independently of dock power.
func replacement_scrap_units() -> int:
	return _replacement_scrap

func take_replacement_scrap(units: int) -> bool:
	if units < 1 or units > Inventory.HANDLER_CAPACITY or units % REPLACEMENT_UNITS != 0 or units > _replacement_scrap:
		return false
	_replacement_scrap -= units
	return true

# External servicing will own actual dock repair; this controlled fixture
# setter is deliberately not available through normal operator commands.
func set_dock_fault_for_scenario(id: String, failed: bool) -> bool:
	if id not in DOCKS:
		return false
	_faults[id] = failed
	_cancel_uncovered_routine(id)
	_dirty = true
	return true

# A failed or manually isolated dock loses integrated coverage; temporary
# electrical shedding pauses local work rather than churning the roster.
func local_coverage(target: String) -> bool:
	if target in Inventory.HANDLERS:
		var dock := dock_for_handler(target)
		return _enabled[dock] and _operable[dock] and not _faults[dock]
	if target in DOCKS:
		return _enabled[target] and _operable[target] and not _faults[target]
	return false

func _initial_inspection_due(id: String) -> int:
	return _inspection_start + ROUTINE_INSPECTION_INTERVAL + Inventory.HANDLERS.find(id) * ROUTINE_INSPECTION_STAGGER

func _routine_due(id: String, now: int) -> bool:
	return now >= int(_local_inspections[id].due_at) and not _faults[id] and local_coverage(id)

func _cancel_uncovered_routine(dock: String) -> void:
	var handler := handler_for_dock(dock)
	if not local_coverage(dock) and _maintenance[handler].phase == "ROUTINE":
		_maintenance[handler] = {"phase": "IDLE", "remaining": 0}

# Routine pair checks cover both assemblies; recovery inspection/repair
# covers the handler drive only. Neither refreshes the external rota.
func _local_finding(target: String) -> Dictionary:
	if target not in LOCAL_TARGETS:
		return {}
	var handler := handler_for_dock(target) if target in DOCKS else target
	var record: Dictionary = _local_inspections[handler]
	var last: Dictionary = record.last
	var recovery: Dictionary = record.recovery_last
	if target in Inventory.HANDLERS and not recovery.is_empty() and (last.is_empty() or recovery.acquired_at > last.acquired_at):
		last = recovery
	return last

# Only a currently supplied dock can report live inspection progress.
# Historical evidence was received at the supplied completion boundary.
func local_inspection_reading(target: String, allocation: Dictionary) -> Dictionary:
	if target not in LOCAL_TARGETS:
		return {}
	var handler := handler_for_dock(target) if target in DOCKS else target
	var dock := dock_for_handler(handler)
	var record: Dictionary = _local_inspections[handler]
	var result := {"due_at": record.due_at, "last": _local_finding(target).duplicate(),
		"routine_last": record.last.duplicate(), "reporting": _supplied(dock, allocation)}
	if target in Inventory.HANDLERS:
		result["recovery_last"] = record.recovery_last.duplicate()
		result["repair"] = record.repair.duplicate()
	if result.reporting:
		result["maintenance"] = _maintenance[handler].duplicate()
	return result

func routine_external_targets() -> Array:
	var result: Array = []
	for target in EXTERNAL_TARGETS:
		if not local_coverage(target):
			result.append(target)
	return result

# Representative rack access and station mechanism faults are independent
# from scenario availability switches.
func fail_external_equipment_for_scenario(target: String) -> bool:
	if target not in RACK_IDS + [RECEIVING, DISPATCH] or _faults[target]:
		return false
	_faults[target] = true
	_dirty = true
	return true

func _rack_accessible(category: String) -> bool:
	return _accessible[category] and not _faults[RACK_IDS[Inventory.CATEGORIES.find(category)]]

static func valid_service_finding(finding: Variant) -> bool:
	return finding is String and finding in [FINDING_FAULT, FINDING_CLEAR, FINDING_REPLACEMENT]

func acquire_service_finding(target: String, _now: int) -> String:
	if target not in EXTERNAL_TARGETS or local_coverage(target):
		return ""
	return FINDING_REPLACEMENT if target == REPLACEMENT_TARGET and _replacement_required else (FINDING_FAULT if _faults[target] else FINDING_CLEAR)

# One evidence precedence rule for both operator readouts and authorization.
# Keep the raw external receipt intact for cross-owner rota validation.
# The coordinator commits external acquisition after local advancement;
# an equally dated external finding/outcome wins the stable tie.
func service_assessment(target: String) -> Dictionary:
	var evidence: Dictionary = _service_evidence.get(target, {})
	var last: Dictionary = evidence.get("last", {})
	var source := "" if last.is_empty() else "EXTERNAL"
	var local := _local_finding(target)
	if not local.is_empty() and (last.is_empty() or local.acquired_at > last.acquired_at):
		last = local
		source = "LOCAL"
	var external_repair: Dictionary = evidence.get("outcomes", {}).get("REPAIR", {})
	var local_repair: Dictionary = _local_inspections[target].repair if target in Inventory.HANDLERS else {}
	var repair := external_repair
	var repair_source := "" if repair.is_empty() else "EXTERNAL"
	if not local_repair.is_empty() and (repair.is_empty() or local_repair.completed_at > repair.completed_at):
		repair = local_repair
		repair_source = "LOCAL"
	var condition: String = last.get("finding", "NOT ASSESSED")
	# A failed later mission does not invalidate a previously received
	# successful local repair. A new physical finding can supersede it.
	for result in [external_repair, local_repair]:
		if not result.is_empty() and result.success and (last.is_empty() or result.completed_at >= last.acquired_at):
			condition = "VERIFY AFTER REPAIR"
	return {"last": last.duplicate(), "source": source, "repair": repair.duplicate(),
		"repair_source": repair_source, "condition": condition}

func service_condition(target: String) -> String:
	return service_assessment(target).condition

func service_authorization(kind: String, target: String, _now: int) -> bool:
	if target not in EXTERNAL_TARGETS or local_coverage(target):
		return false
	if kind == "INSPECT":
		return true
	# A stranded carriage cannot be repaired on the rails in this slice.
	# Restore its dock and retrieve it first.
	return kind == "REPAIR" and service_condition(target) == FINDING_FAULT and (target not in Inventory.HANDLERS or _parking[target].mode == "PARKED")

func complete_service_repair(target: String, _now: int) -> bool:
	if target not in EXTERNAL_TARGETS or not _faults[target] or local_coverage(target) or (target == REPLACEMENT_TARGET and _replacement_required):
		return false
	if target in Inventory.HANDLERS:
		if _parking[target].mode != "PARKED":
			return false
		_maintenance[target] = {"phase": "IDLE", "remaining": 0}
	_faults[target] = false
	_dirty = true
	return true

static func _valid_service_last(record: Variant) -> bool:
	return record is Dictionary and (record.is_empty() or (record.size() == 2 and record.get("acquired_at") is int and record.acquired_at >= 0 and valid_service_finding(record.get("finding"))))

static func _valid_service_outcome(report: Variant, kind: String, target: String) -> bool:
	return report is Dictionary and report.size() == 6 and kind in ["INSPECT", "REPAIR"] and report.get("kind") == kind and report.get("target") == target and report.get("order") is int and report.order > 0 and report.get("completed_at") is int and report.completed_at >= 0 and report.get("success") is bool and report.get("drone") is String and not report.drone.is_empty()

func receive_service_inspection(report: Dictionary) -> bool:
	var target: String = report.get("target", "")
	if target not in EXTERNAL_TARGETS or report.size() != 3:
		return false
	var record := {"acquired_at": report.get("acquired_at"), "finding": report.get("finding")}
	if not _valid_service_last(record) or record.is_empty():
		return false
	var previous: Dictionary = _service_evidence[target].last
	if not previous.is_empty() and record.acquired_at <= previous.acquired_at:
		return record == previous
	_service_evidence[target].last = record
	return true

func receive_service_outcome(report: Dictionary) -> bool:
	var target: String = report.get("target", "")
	var kind: String = report.get("kind", "")
	if target not in EXTERNAL_TARGETS or not _valid_service_outcome(report, kind, target):
		return false
	var previous: Dictionary = _service_evidence[target].outcomes.get(kind, {})
	if not previous.is_empty() and report.order <= previous.order:
		return report == previous
	_service_evidence[target].outcomes[kind] = report.duplicate(true)
	return true

func service_evidence(target: String) -> Dictionary:
	return _service_evidence.get(target, {}).duplicate(true)

func _dock_can_retrieve(handler: String) -> bool:
	var dock := dock_for_handler(handler)
	return _usable(dock) and not _faults[dock] and _faults[handler] and _parking[handler].mode == "RETRIEVE" and not _routes[handler].blocked

func _next_retrieval_anchor(id: String) -> Dictionary:
	var record: Dictionary = _routes[id]
	var duration: int = record.timing.travel.movement
	return _rail_graph.anchor_at(record.travel, duration - int(_parking[id].remaining) + 1, duration)

# Resolve simultaneous recovery from the same boundary. Stable HND-01
# precedence is only needed for a conflicting next-interval sweep.
# An unsupplied winning dock does not authorize the other to cross it.
func _recovery_waiting(id: String) -> bool:
	if id != Inventory.HANDLERS[1] or not _dock_can_retrieve(id):
		return false
	var first: String = Inventory.HANDLERS[0]
	if not _dock_can_retrieve(first):
		return false
	return _rail_graph.recovery_conflict(_routes[first].travel, rail_anchor(first), _next_retrieval_anchor(first),
		_routes[id].travel, rail_anchor(id), _next_retrieval_anchor(id))

func _dock_work(id: String) -> bool:
	if not _usable(id) or _faults[id]:
		return false
	var handler := handler_for_dock(id)
	if _parking[handler].mode == "RETRIEVE":
		return _dock_can_retrieve(handler) and not _recovery_waiting(handler)
	return _parking[handler].mode == "PARKED" and _maintenance[handler].phase not in ["IDLE", "WAIT MATERIAL"]

# Enable intent is exposed through validated station commands; scenario
# capability setters are not. Neither consumes material nor advances time.
func set_enabled(id: String, enabled: bool) -> bool:
	if id not in CONSUMERS:
		return false
	if id in Inventory.HANDLERS:
		var parking: Dictionary = _parking[id]
		if enabled:
			_enabled[id] = true
			parking.shutdown = false
		elif parking.mode == "PARKED":
			_enabled[id] = false
			parking.shutdown = false
		else:
			# Actual isolation happens only on confirmed arrival.
			parking.shutdown = true
	else:
		_enabled[id] = enabled
		if id in DOCKS:
			_cancel_uncovered_routine(id)
	_dirty = true
	return true

func set_operable_for_scenario(id: String, operable: bool) -> bool:
	if id not in CONSUMERS:
		return false
	_operable[id] = operable
	if id in DOCKS:
		_cancel_uncovered_routine(id)
	_dirty = true
	return true

func set_accessible_for_scenario(category: String, accessible: bool) -> bool:
	if category not in Inventory.CATEGORIES:
		return false
	_accessible[category] = accessible
	_dirty = true
	return true

# Narrow authoritative capacity projection for the reclamation coordinator.
# Physical shelf stock is distinct from accessible stock and capacity charge.
func reclamation_capacity_inputs() -> Dictionary:
	var stored := {}
	var allowance := {}
	for category in Inventory.CATEGORIES:
		stored[category] = _inventory.physical_stored(category)
		allowance[category] = _inventory.production_allowance(category)
	return {"stored": stored, "allowance": allowance}

func receiving_handoff() -> Dictionary:
	return _inventory.handoff_job(true)

# Narrow receipt activity for overview carrier endpoint indication.
func receiving_work_active(allocation: Dictionary) -> bool:
	return _phase_supplied(RECEIVING, allocation)

func bind_receipt_guard(guard: Callable) -> void:
	assert(not _receipt_guard.is_valid() and guard.is_valid())
	_receipt_guard = guard

func begin_receipt(category: String, units: int, source_serial: int = 0, source_kind: String = "") -> bool:
	if _receipt_guard.is_valid() and not _receipt_guard.call(category, units, source_serial, source_kind):
		return false
	if not _usable(RECEIVING) or not _inventory.reserve_receipt(category, units, source_serial, source_kind):
		return false
	_timers[RECEIVING] = handoff_seconds(units)
	_dirty = true
	return true

func begin_mixed_return(counts: Dictionary, serial: int) -> bool:
	if not _usable(RECEIVING) or not _receipt_guard.is_valid():
		return false
	var total := 0
	for category in counts:
		if category not in Inventory.CATEGORIES or not counts[category] is int or counts[category] <= 0 or counts[category] > Inventory.HANDLER_CAPACITY or not _receipt_guard.call(category, counts[category], serial, "material_return_mixed"):
			return false
		total += int(counts[category])
	if not _receipt_guard.call("MIXED", total, serial, "material_return_mixed") or not _inventory.reserve_mixed_return(counts, serial):
		return false
	_timers[RECEIVING] = handoff_seconds(Inventory.HANDLER_CAPACITY)
	_dirty = true
	return true

# Aggregate physical demand; the station's single identified material
# order owns authorization. Detached scenarios retain their abstract sink.
func outbound_demand(category: String) -> int:
	return int(_demand.get(category, 0))

func can_cancel_uncommitted_outbound(category: String, units: int) -> bool:
	return category in Inventory.CATEGORIES and units > 0 and units <= outbound_demand(category) - _inventory.outbound_committed(category)

func cancel_uncommitted_outbound(category: String, units: int) -> bool:
	if not can_cancel_uncommitted_outbound(category, units):
		return false
	_demand[category] -= units
	_dirty = true
	return true

func set_stored_for_scenario(category: String, units: int) -> bool:
	if not _demand.has(category) or _demand[category] != 0 or not _inventory.set_stored_for_scenario(category, units):
		return false
	_dirty = true
	return true

# Emergency access is deliberately independent of ordinary machinery and
# electrical availability. The station owns mission and cargo authorization.
func emergency_available(category: String) -> int:
	return _inventory.available_stored(category)

# Read-only ordinary shipment capacity at this solved boundary. A full
# job must fit actual uncommitted stock and staging, and an eligible
# supplied handler must have a credible route. No reservation or forecast.
func ordinary_shipment_available(category: String, allocation: Dictionary, now: int) -> int:
	if category not in Inventory.CATEGORIES or not _rack_accessible(category) or not _usable(DISPATCH) or not _supplied(DISPATCH, allocation):
		return 0
	var units := mini(Inventory.HANDLER_CAPACITY, mini(_inventory.available_stored(category), _inventory.dispatch_space()))
	if units <= 0:
		return 0
	for id in Inventory.HANDLERS:
		var parking: Dictionary = _parking[id]
		if not _usable(id) or not _supplied(id, allocation) or parking.shutdown or _timers.has(id) or parking.mode not in ["PARKED", "AWAY", "RETURN"] or _routine_due(id, now):
			continue
		var job := {"direction": Inventory.OUTBOUND, "category": category, "units": units}
		if not _rail_graph.task_plan(Inventory.HANDLERS.find(id), job, rail_anchor(id), _obstruction_for(id)).is_empty():
			return units
	return 0

func emergency_claim() -> Dictionary:
	return _inventory.emergency_claim()

func reserve_emergency(category: String, units: int, serial: int) -> bool:
	var reserved := _inventory.reserve_emergency(category, units, serial)
	if reserved:
		_dirty = true
	return reserved

func complete_emergency(expected: Dictionary) -> bool:
	var completed := _inventory.complete_emergency(expected)
	if completed:
		_dirty = true
	return completed

# Exceptional rack placement deliberately bypasses ordinary access,
# handling and power. Station-owned cargo identity authorizes the call.
func restock_emergency(category: String, units: int) -> bool:
	var accepted := _inventory.restock_emergency(category, units)
	if accepted:
		_dirty = true
	return accepted

func bind_release_guard(guard: Callable) -> void:
	assert(not _release_guard.is_valid() and guard.is_valid())
	_release_guard = guard

func request_outbound(category: String, units: int) -> bool:
	if category not in Inventory.CATEGORIES or units <= 0 or units > Inventory.CAPACITY - int(_demand[category]):
		return false
	_demand[category] += units
	_dirty = true
	return true

# A recipient serial identifies one batch, not a whole repair order.
# The coordinator must allocate unique positive serials and match custody.
func begin_release(category: String, units: int, recipient_serial: int = 0) -> bool:
	if _release_guard.is_valid() and not _release_guard.call(category, units, recipient_serial):
		return false
	if not _usable(DISPATCH) or not _inventory.reserve_release(category, units, recipient_serial):
		return false
	_timers[DISPATCH] = handoff_seconds(units)
	_dirty = true
	return true

# Completed preparation retains the physical stage and originating rack
# charge until a supplied, explicit recipient exchange. No autonomous sink.
func dispatch_handoff() -> Dictionary:
	return _inventory.handoff_job(false)

func ready_release() -> Dictionary:
	var job := dispatch_handoff()
	return job if job.has("recipient_serial") and _timers.get(DISPATCH, -1) == 0 else {}

# Caller validates destination capacity and commits recipient custody at the
# same coordinator boundary. A rejected/stale identity changes nothing.
func accept_release(expected: Dictionary, allocation: Dictionary) -> bool:
	var job := ready_release()
	if job.is_empty() or job != expected or not _usable(DISPATCH) or not _supplied(DISPATCH, allocation):
		return false
	if not _inventory.complete_release(expected):
		return false
	_demand[job.category] -= job.units
	_timers.erase(DISPATCH)
	_dirty = true
	return true

func cancel_unpicked(handler: String) -> bool:
	if handler not in Inventory.HANDLERS or _parking[handler].mode in ["REDEPLOY", "RETRIEVE"]:
		return false
	var job := _inventory.handler_job(handler)
	var remaining := int(_timers.get(handler, 0))
	if not _inventory.cancel_handler(handler):
		return false
	if _parking[handler].mode == "WORK":
		_set_motion(handler, "AWAY", 0, {"job": job, "remaining": remaining})
	_timers.erase(handler)
	if _parking[handler].mode == "PARKED":
		_routes[handler].work = {}
		_routes[handler].timing.empty = {}
		_routes[handler].timing.loaded = {}
	_dirty = true
	return true

func cancel_handoff(id: String) -> bool:
	if id not in [RECEIVING, DISPATCH]:
		return false
	var canceled := _inventory.cancel_receipt() if id == RECEIVING else _inventory.cancel_release()
	if canceled:
		_timers.erase(id)
		_dirty = true
	return canceled

func _candidate(handler: String, direction: String, ready_stations: Array) -> Dictionary:
	var station: String = RECEIVING if direction == Inventory.INBOUND else DISPATCH
	if station not in ready_stations or not _usable(station):
		return {}
	for category in Inventory.CATEGORIES:
		if not _rack_accessible(category):
			continue
		var units := _inventory.available_receiving(category)
		if direction == Inventory.OUTBOUND:
			units = mini(_inventory.available_stored(category), int(_demand[category]) - _inventory.outbound_committed(category))
			units = mini(units, _inventory.dispatch_space())
		units = mini(units, Inventory.HANDLER_CAPACITY)
		if units > 0:
			var job := {"direction": direction, "category": category, "units": units}
			var plan := _rail_graph.task_plan(Inventory.HANDLERS.find(handler), job, rail_anchor(handler), _obstruction_for(handler))
			if not plan.is_empty():
				return {"job": job, "plan": plan}
	return {}

func _obstruction_for(id: String) -> Dictionary:
	for other in Inventory.HANDLERS:
		if other != id and _faults[other] and _parking[other].mode == "RETRIEVE":
			return rail_anchor(other)
	return {}

func _nominal_movement(job: Dictionary, key: String) -> int:
	return loaded_travel_seconds(job.units) if key == "loaded" else POSITION_SECONDS

func _nominal_travel(mode: String) -> int:
	return RETURN_SECONDS if mode == "RETURN" else (REDEPLOY_SECONDS if mode == "REDEPLOY" else RETRIEVAL_SECONDS)

func _new_timing(route: Dictionary, reference: Dictionary, nominal: int, dwell: int) -> Dictionary:
	var weight := _rail_graph.route_weight(reference)
	# A coincident nominal departure has no measurable speed; use one
	# central rack span as its finite reference rather than a zero divisor.
	if weight == 0:
		weight = 210 * RailGraph.SCALE
	# Near-coincident partial anchors must not imply arbitrarily slow
	# travel over a subsequent long detour.
	weight = maxi(weight, RailGraph.SCALE)
	var movement := maxi(nominal, ceili(float(_rail_graph.route_weight(route)) * nominal / weight))
	return {"movement": movement, "dwell": dwell, "spent": 0, "weight": weight}

static func _duration(timing: Dictionary) -> int:
	return int(timing.movement) + int(timing.dwell)

func _revised_timing(timing: Dictionary, remaining: int, route: Dictionary, nominal: int) -> Dictionary:
	var dwell := mini(remaining, int(timing.dwell))
	var movement := maxi(remaining - dwell, ceili(float(_rail_graph.route_weight(route)) * nominal / int(timing.weight)))
	return {"movement": movement, "dwell": dwell,
		"spent": int(timing.spent) + _duration(timing) - remaining, "weight": timing.weight}

func _install_work(id: String, job: Dictionary, plan: Dictionary, departure: Dictionary) -> void:
	var record: Dictionary = _routes[id]
	var reference := _rail_graph.task_plan(Inventory.HANDLERS.find(id), job, departure)
	record.work = plan
	for key in ["empty", "loaded"]:
		record.timing[key] = _new_timing(plan[key], reference[key], _nominal_movement(job, key), transfer_dwell_seconds(job, key == "loaded"))
	record.blocked = false
	_timers[id] = _duration(record.timing.empty)

func _revise_work_leg(id: String, key: String, route: Dictionary, job: Dictionary, remaining: int, current: bool) -> void:
	var record: Dictionary = _routes[id]
	record.timing[key] = _revised_timing(record.timing[key], remaining, route, _nominal_movement(job, key))
	record.work[key] = route
	if current:
		_timers[id] = _duration(record.timing[key])

# Reconcile only at actual topology/assignment/phase boundaries. A route
# clear from the current anchor is retained, including its original clock.
func _refresh_rail_constraints() -> bool:
	var changed := false
	for id in Inventory.HANDLERS:
		var record: Dictionary = _routes[id]
		var mode: String = _parking[id].mode
		var obstruction := _obstruction_for(id)
		var blocked := false
		if not obstruction.is_empty() and (not _faults[id] or mode == "RETRIEVE"):
			if mode == "WORK":
				var job := _inventory.handler_job(id)
				var key := "loaded" if job.picked else "empty"
				var at := rail_anchor(id)
				var tail := _rail_graph.tail(record.work[key], at)
				var clear := _rail_graph.route_clear(tail, obstruction)
				if job.picked:
					if not clear:
						var replacement := _rail_graph.best_delivery(Inventory.HANDLERS.find(id), job, at, obstruction)
						if replacement.is_empty():
							blocked = true
						else:
							_revise_work_leg(id, key, replacement, job, int(_timers[id]), true)
							changed = true
				else:
					var loaded_clear := _rail_graph.route_clear(record.work.loaded, obstruction)
					if not clear or not loaded_clear:
						# Prefer keeping a reachable pickup and reroute only
						# the future loaded leg where possible.
						var delivery := _rail_graph.best_delivery(Inventory.HANDLERS.find(id), job, record.work.empty.finish, obstruction) if clear else {}
						if not delivery.is_empty():
							_revise_work_leg(id, "loaded", delivery, job, _duration(record.timing.loaded), false)
							changed = true
						else:
							var replacement := _rail_graph.task_plan(Inventory.HANDLERS.find(id), job, at, obstruction)
							if replacement.is_empty():
								blocked = true
							else:
								_revise_work_leg(id, "empty", replacement.empty, job, int(_timers[id]), true)
								_revise_work_leg(id, "loaded", replacement.loaded, job, _duration(record.timing.loaded), false)
								changed = true
			elif mode in ["RETURN", "REDEPLOY", "RETRIEVE"]:
				var at := rail_anchor(id)
				var tail := _rail_graph.tail(record.travel, at)
				if not _rail_graph.route_clear(tail, obstruction):
					var replacement := _rail_graph.shortest_avoiding(at, record.travel.finish, obstruction)
					if replacement.is_empty():
						blocked = true
					else:
						record.timing.travel = _revised_timing(record.timing.travel, int(_parking[id].remaining), replacement, _nominal_travel(mode))
						record.travel = replacement
						_parking[id].remaining = _duration(record.timing.travel)
						changed = true
		if record.blocked != blocked:
			record.blocked = blocked
			changed = true
	if changed:
		_invalidate_demand()
	return changed

func _work_anchor(id: String, job: Dictionary, remaining: int) -> Dictionary:
	var route: Dictionary = _routes[id].work["loaded" if job.picked else "empty"]
	var timing: Dictionary = _routes[id].timing["loaded" if job.picked else "empty"]
	var movement: int = timing.movement
	return _rail_graph.anchor_at(route, movement - maxi(0, remaining - int(timing.dwell)), movement)

func rail_anchor(id: String) -> Dictionary:
	var parking: Dictionary = _parking[id]
	match parking.mode:
		"PARKED":
			return RailGraph.node_anchor(dock_for_handler(id))
		"WORK":
			return _work_anchor(id, _inventory.handler_job(id), int(_timers[id]))
		"AWAY":
			return _work_anchor(id, parking.origin.job, parking.origin.remaining)
		"RETURN", "REDEPLOY", "RETRIEVE":
			var duration: int = _routes[id].timing.travel.movement
			return _rail_graph.anchor_at(_routes[id].travel, duration - int(parking.remaining), duration)
	return {}

func _set_motion(id: String, mode: String, remaining: int = 0, origin: Dictionary = {}) -> void:
	_invalidate_demand()
	var parking: Dictionary = _parking[id]
	if mode in ["RETURN", "RETRIEVE", "REDEPLOY"]:
		var departure := rail_anchor(id)
		_routes[id].retrieval_start = departure.duplicate() if mode == "RETRIEVE" else {}
		var destination := RailGraph.node_anchor(dock_for_handler(id))
		if mode == "REDEPLOY":
			destination = _work_anchor(id, origin.job, origin.remaining)
		_routes[id].travel = _rail_graph.shortest(departure, destination)
		assert(not _routes[id].travel.is_empty())
		_routes[id].timing.travel = _new_timing(_routes[id].travel, _routes[id].travel, _nominal_travel(mode), 0)
	elif mode != "AWAY":
		_routes[id].travel = {}
		_routes[id].timing.travel = {}
		_routes[id].retrieval_start = {}
		if mode == "PARKED" and not _timers.has(id):
			_routes[id].work = {}
			_routes[id].timing.empty = {}
			_routes[id].timing.loaded = {}
	_routes[id].blocked = false
	parking.mode = mode
	parking.remaining = remaining
	parking.origin = origin

func _task_origin(id: String) -> Dictionary:
	return {"job": _inventory.handler_job(id), "remaining": int(_timers[id])}

func _start_return(id: String, origin: Dictionary) -> void:
	_set_motion(id, "RETURN", RETURN_SECONDS, origin)

func _endpoint_ready(id: String, ready_stations: Array) -> bool:
	if not _work_available(id) or _routes[id].blocked:
		return false
	var job := _inventory.handler_job(id)
	if job.direction == Inventory.INBOUND and not job.picked:
		return RECEIVING in ready_stations
	if job.direction == Inventory.OUTBOUND and job.picked:
		return DISPATCH in ready_stations
	return true

# The caller supplies availability for new assignments from the current
# electrical boundary (standby supply or an equivalent explicit capability).
# Already committed tasks are NEVER reassigned on a power change.
func reconcile(ready_handlers: Array, ready_stations: Array = [RECEIVING, DISPATCH], now: int = 0) -> bool:
	# A due pair reserves its next ordinary parking opportunity. Existing
	# work and returns keep their physical timers and cargo commitments.
	var routine_started := false
	for id in Inventory.HANDLERS:
		if _routine_due(id, now) and _parking[id].mode == "PARKED" and _maintenance[id].phase == "IDLE":
			_maintenance[id] = {"phase": "ROUTINE", "remaining": LOCAL_INSPECTION_SECONDS}
			_invalidate_demand()
			routine_started = true
	var ready: Array = []
	for id in Inventory.HANDLERS:
		if id in ready_handlers and _usable(id):
			ready.append(id)
	if not routine_started and not _dirty and ready == _last_ready and ready_stations == _last_stations:
		return false
	_last_ready = ready
	_last_stations = ready_stations.duplicate()
	_dirty = false
	# Full reconciliation may admit work or revise an effective path.
	_invalidate_demand()
	var changed := _refresh_rail_constraints() or routine_started
	var eligible: Array = []
	for id in Inventory.HANDLERS:
		var parking: Dictionary = _parking[id]
		if _routine_due(id, now) and parking.mode in ["PARKED", "AWAY", "RETURN"]:
			continue
		if parking.mode == "WORK" and parking.shutdown and _usable(id) and not _endpoint_ready(id, ready_stations):
			_start_return(id, _task_origin(id))
			changed = true
		elif parking.mode == "PARKED" and _timers.has(id) and id in ready and not parking.shutdown and _endpoint_ready(id, ready_stations):
			# Rejoin the abstract interrupted phase anchor before spending
			# any of the preserved task time. No cargo transition here.
			_set_motion(id, "REDEPLOY", REDEPLOY_SECONDS, _task_origin(id))
			changed = true
		if id in ready and not parking.shutdown and not (parking.mode == "WORK" and _routes[id].blocked):
			eligible.append(id)
	var busy_in := false
	var busy_out := false
	for id in eligible:
		var job := _inventory.handler_job(id)
		if not job.is_empty():
			busy_in = busy_in or job.direction == Inventory.INBOUND
			busy_out = busy_out or job.direction == Inventory.OUTBOUND
	for id in eligible:
		if _timers.has(id) or _parking[id].mode not in ["PARKED", "AWAY", "RETURN"]:
			continue
		var inbound := _candidate(id, Inventory.INBOUND, ready_stations)
		var outbound := _candidate(id, Inventory.OUTBOUND, ready_stations)
		if inbound.is_empty() and (eligible.size() == 1 or _obstruction_for(id).is_empty()):
			_outbound_streak = 0
		if inbound.is_empty() and outbound.is_empty():
			continue
		var choose_in := outbound.is_empty()
		if not inbound.is_empty() and not outbound.is_empty():
			if eligible.size() == 1:
				choose_in = _outbound_streak >= 2
			else:
				# Prefer a direction not already served by a ready handler.
				choose_in = (busy_out and not busy_in) or (not _obstruction_for(id).is_empty() and _outbound_streak >= 2)
		var selected: Dictionary = inbound if choose_in else outbound
		var job: Dictionary = selected.job
		var departure := rail_anchor(id)
		if not _inventory.reserve_handler(id, job.direction, job.category, job.units):
			assert(false, "Warehouse candidate lost its reservation")
			return changed
		_install_work(id, job, selected.plan, departure)
		_set_motion(id, "WORK")
		changed = true
		if choose_in:
			_outbound_streak = 0
			busy_in = true
		else:
			if not inbound.is_empty():
				_outbound_streak = mini(2, _outbound_streak + 1)
			busy_out = true
	# Ordinary return is interruptible by a new assignment; a requested
	# shutdown is not. AWAY is only a same-boundary completion/cancel state.
	for id in Inventory.HANDLERS:
		if _parking[id].mode == "AWAY":
			_start_return(id, _parking[id].origin)
			changed = true
	changed = _refresh_rail_constraints() or changed
	_update_idle_proof()
	return changed

func _work_available(id: String) -> bool:
	if not _usable(id) or not _timers.has(id):
		return false
	if id in [RECEIVING, DISPATCH]:
		return int(_timers[id]) > 0
	var job := _inventory.handler_job(id)
	if job.direction == Inventory.INBOUND:
		return _rack_accessible(job.category) if job.picked else _usable(RECEIVING)
	return _usable(DISPATCH) if job.picked else _rack_accessible(job.category)

func _phase_available(id: String) -> bool:
	if id in Inventory.HANDLERS:
		if not _usable(id) or _routes[id].blocked:
			return false
		if _parking[id].mode in ["RETURN", "REDEPLOY"]:
			return true
		if _parking[id].mode != "WORK":
			return false
	return _work_available(id)

func requested_kw(id: String) -> float:
	if force_uncached_demand_for_test or id not in CONSUMERS:
		return _calculate_requested_kw(id)
	if not _demand_cache.has(id):
		_demand_cache[id] = _calculate_requested_kw(id)
	return float(_demand_cache[id])

func _calculate_requested_kw(id: String) -> float:
	if id not in CONSUMERS or not _usable(id):
		return 0.0
	if id in DOCKS:
		return DOCK_ACTIVE_KW if _dock_work(id) else DOCK_STANDBY_KW
	if _phase_available(id):
		return 5.0 if id in Inventory.HANDLERS else 2.0
	return 1.0 if id in Inventory.HANDLERS else 0.5

static func nominal_kw(id: String) -> float:
	return 1.0 if id in Inventory.HANDLERS else (DOCK_STANDBY_KW if id in DOCKS else 0.5)

static func consumer_priority(id: String) -> int:
	# Continue after the three installed service-center consumers on FDR-03.
	return 4 + CONSUMERS.find(id)

func requests(include_metadata: bool = true) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id in CONSUMERS:
		var demand := requested_kw(id)
		var request := {"id": id, "requested_kw": demand, "minimum_kw": demand}
		if include_metadata:
			request["nominal_kw"] = nominal_kw(id)
			request["description"] = DESCRIPTIONS[id]
		result.append(request)
	return result

func _supplied(id: String, allocation: Dictionary) -> bool:
	var demand := requested_kw(id)
	return demand > 0.0 and float(allocation.get(id, 0.0)) + SUPPLY_EPS >= demand

# Use actual current electrical readiness, not a local capacity estimate.
# Assignment may raise demand; the coordinator submits the revised vector
# once before integrating time. Shed committed work remains assigned.
func reconcile_supply(allocation: Dictionary, now: int = 0) -> bool:
	var ready_handlers: Array = []
	var ready_stations: Array = []
	for id in Inventory.HANDLERS:
		if _supplied(id, allocation):
			ready_handlers.append(id)
	for id in [RECEIVING, DISPATCH]:
		if _supplied(id, allocation):
			ready_stations.append(id)
	return reconcile(ready_handlers, ready_stations, now)

func _phase_supplied(id: String, allocation: Dictionary) -> bool:
	if not _phase_available(id) or not _supplied(id, allocation):
		return false
	if id not in Inventory.HANDLERS or _parking[id].mode in ["RETURN", "REDEPLOY"]:
		return true
	var job := _inventory.handler_job(id)
	# Powered station access is needed during pickup from receiving or
	# placement into dispatch. Other phases need only the handler and the
	# applicable rack access gate; no retroactive progress on restoration.
	if job.direction == Inventory.INBOUND and not job.picked:
		return _supplied(RECEIVING, allocation)
	if job.direction == Inventory.OUTBOUND and job.picked:
		return _supplied(DISPATCH, allocation)
	return true

# Validate the complete allocation before touching any timers or custody.
# All eligibility and supply checks use the start-of-interval state.
func advance_interval(allocation: Dictionary, now: int = 0) -> bool:
	var advancing: Array = []
	for id in CONSUMERS:
		var demand := requested_kw(id)
		var value: Variant = allocation.get(id)
		if not (value is int or value is float) or not is_finite(float(value)) or float(value) < 0.0 or float(value) > demand + SUPPLY_EPS:
			return false
	if _timers.is_empty() and not _faults["HND-01"] and not _faults["HND-02"] and _parking["HND-01"].mode not in ["RETURN", "REDEPLOY"] and _parking["HND-02"].mode not in ["RETURN", "REDEPLOY"] and _maintenance["HND-01"].phase == "IDLE" and _maintenance["HND-02"].phase == "IDLE":
		return true
	# Capture local service eligibility before any elapsed work commits.
	var dock_work: Array = []
	for dock in DOCKS:
		if _dock_work(dock) and _supplied(dock, allocation):
			dock_work.append(handler_for_dock(dock))
	var travelling: Array = []
	for id in ORDINARY_CONSUMERS:
		if not _phase_supplied(id, allocation):
			continue
		if id in Inventory.HANDLERS and _parking[id].mode in ["RETURN", "REDEPLOY"]:
			travelling.append(id)
		else:
			advancing.append(id)
	for id in advancing:
		_timers[id] -= 1
	for id in travelling:
		_parking[id].remaining -= 1
	# Fixed completion order: external acceptance, release, then HND-01/02.
	# Newly admitted or newly unblocked work never consumes the elapsed second.
	for id in [RECEIVING, DISPATCH, "HND-01", "HND-02"]:
		if id not in advancing or int(_timers[id]) != 0:
			continue
		if id == RECEIVING:
			var accepted := _inventory.complete_receipt()
			assert(accepted)
			_timers.erase(id)
		elif id == DISPATCH:
			var job := _inventory.handoff_job(false)
			if not job.has("recipient_serial"):
				var released := _inventory.complete_release()
				assert(released)
				_demand[job.category] -= job.units
				_timers.erase(id)
			# Tagged release stays at zero, waiting for explicit acceptance.
		else:
			var job := _inventory.handler_job(id)
			if not job.picked:
				var picked := _inventory.pickup(id)
				assert(picked)
				_timers[id] = _duration(_routes[id].timing.loaded)
			else:
				var placed := _inventory.place(id)
				assert(placed)
				_timers.erase(id)
				_set_motion(id, "AWAY", 0, {"job": job, "remaining": 0})
		_dirty = true
	for id in travelling:
		var parking: Dictionary = _parking[id]
		if parking.remaining != 0:
			continue
		if parking.mode == "RETURN":
			_set_motion(id, "PARKED")
			if parking.shutdown:
				_enabled[id] = false
				parking.shutdown = false
		else:
			_set_motion(id, "WORK")
		_dirty = true
	for id in dock_work:
		var parking: Dictionary = _parking[id]
		var maintenance: Dictionary = _maintenance[id]
		if parking.mode == "RETRIEVE":
			parking.remaining -= 1
			# Changed obstruction may admit a previously unreachable batch.
			_dirty = true
			if parking.remaining == 0:
				_set_motion(id, "PARKED")
				if parking.shutdown:
					_enabled[id] = false
					parking.shutdown = false
				_maintenance[id] = {"phase": "INSPECT", "remaining": LOCAL_INSPECTION_SECONDS}
				_dirty = true
		else:
			maintenance.remaining -= 1
			if maintenance.remaining == 0:
				if maintenance.phase == "ROUTINE":
					# Both mechanisms pass the currently modeled covered checks.
					# No receipt exists before all supplied work is complete.
					_local_inspections[id].due_at = now + ROUTINE_INSPECTION_INTERVAL
					_local_inspections[id].last = {"acquired_at": now, "finding": FINDING_CLEAR}
					_maintenance[id] = {"phase": "IDLE", "remaining": 0}
				elif maintenance.phase == "INSPECT":
					assert(_faults[id])
					var replacement: bool = id == REPLACEMENT_TARGET and _replacement_required
					_local_inspections[id].recovery_last = {"acquired_at": now, "finding": FINDING_REPLACEMENT if replacement else FINDING_FAULT}
					_maintenance[id] = {"phase": "WAIT MATERIAL", "remaining": 0} if replacement else {"phase": "REPAIR", "remaining": LOCAL_REPAIR_SECONDS}
				else:
					assert(maintenance.phase == "REPAIR" and parking.mode == "PARKED")
					if id == REPLACEMENT_TARGET and _replacement_required:
						_replacement_required = false
						_replacement_scrap += REPLACEMENT_UNITS
					_faults[id] = false
					_local_inspections[id].repair = {"completed_at": now, "success": true}
					_maintenance[id] = {"phase": "IDLE", "remaining": 0}
				_dirty = true
	# Retrieval movement can change the fault exclusion at the committed
	# boundary. Never advance newly accessible work in the elapsed interval.
	if not dock_work.is_empty() or _dirty:
		if _refresh_rail_constraints():
			_dirty = true
	return true

# Focused detached observed projection. The current provisional reporting
# model permits rack stock reporting while at least one ordinary warehouse
# mechanism is supplied. Individual machine job details require its supply.
# No latent fault/repair evidence or fake maintenance progress is reported.
func stock_reporting(allocation: Dictionary) -> bool:
	for id in ORDINARY_CONSUMERS:
		if _supplied(id, allocation):
			return true
	return false

# Only aggregate reported work and ordinary demand for the overview.
# No inventory export, rail geometry or per-handler work dictionaries.
func overview_reading(allocation: Dictionary) -> Dictionary:
	var reported := 0
	var active := 0
	for id in CONSUMERS:
		if not _supplied(id, allocation):
			continue
		reported += 1
		active += int(_dock_work(id) if id in DOCKS else _phase_supplied(id, allocation))
	var result := {"reported": reported, "total": CONSUMERS.size(), "active": active}
	if stock_reporting(allocation):
		var demand := 0
		for category in Inventory.CATEGORIES:
			demand += outbound_demand(category)
		result["demand"] = demand
	return result

func readings(allocation: Dictionary) -> Dictionary:
	var reporting := stock_reporting(allocation)
	var result := {"reporting": reporting, "racks": [], "equipment": {}}
	var inventory := _inventory.export_state() if reporting else {}
	for i in range(Inventory.CATEGORIES.size()):
		var category: String = Inventory.CATEGORIES[i]
		var rack := {"id": RACK_IDS[i], "category": category, "capacity": Inventory.CAPACITY, "available": reporting}
		if reporting:
			rack["stored"] = inventory.stored[category]
			rack["accessible"] = _rack_accessible(category)
			rack["inbound"] = _inventory.inbound_committed(category)
			rack["outbound"] = outbound_demand(category)
			rack["outbound_committed"] = _inventory.outbound_committed(category)
			rack["available_stock"] = _inventory.available_stored(category)
			var emergency: Dictionary = inventory.emergency
			rack["emergency_reserved"] = int(emergency.get("units", 0)) if emergency.get("category") == category else 0
		result.racks.append(rack)
	for id in CONSUMERS:
		var powered := _supplied(id, allocation)
		var entry := {"id": id, "enabled": _enabled[id], "requested_kw": requested_kw(id),
			"delivered_kw": float(allocation.get(id, 0.0)), "reporting": powered,
			"status": "OFF" if not _enabled[id] else ("UNAVAILABLE" if not powered else "STANDBY")}
		if id in Inventory.HANDLERS:
			var parking: Dictionary = _parking[id]
			# Command intent is available independently of equipment supply.
			entry["enabled"] = _enabled[id] and not parking.shutdown
			entry["shutdown_pending"] = parking.shutdown
			# OFF confirms a completed parking/isolation sequence, not live cargo.
			if not _enabled[id] or powered:
				entry["parked"] = parking.mode == "PARKED"
			if powered and parking.mode == "WORK":
				entry["rail_work"] = _routes[id].work.duplicate(true)
			if powered and parking.mode in ["RETURN", "REDEPLOY"]:
				entry["rail_travel"] = _routes[id].travel.duplicate(true)
				entry["travel"] = {"kind": parking.mode, "remaining": parking.remaining,
					"duration": _duration(_routes[id].timing.travel),
					"origin": parking.origin.duplicate(true)}
			# The independent dock reports the representative covered fault
			# and its own retrieval position, never live primary cargo data.
			var dock := dock_for_handler(id)
			if _faults[id] and _supplied(dock, allocation):
				entry["dock_tracking"] = true
				entry["parked"] = parking.mode == "PARKED"
				entry["status"] = "OFF" if not _enabled[id] else "FAULT"
				if parking.mode == "RETRIEVE":
					entry["rail_travel"] = _routes[id].travel.duplicate(true)
					entry["status"] = "ACTIVE" if _dock_work(dock) else "BLOCKED"
					entry["travel"] = {"kind": "RETRIEVE", "remaining": parking.remaining,
						"duration": _duration(_routes[id].timing.travel), "origin": parking.origin.duplicate(true)}
			if powered or entry.get("dock_tracking", false):
				entry["rail_anchor"] = rail_anchor(id)
				if _routes[id].blocked:
					entry["rail_blocked"] = true
				if entry.get("dock_tracking", false) and _recovery_waiting(id):
					entry["recovery_wait"] = true
				if entry.get("dock_tracking", false) and parking.mode == "RETRIEVE":
					entry["rail_obstruction"] = entry.rail_anchor.duplicate()
					entry["rail_fouled_nodes"] = _rail_graph.fouled_nodes(entry.rail_anchor)
		if id in DOCKS:
			entry["maintenance_supported"] = true
			if powered:
				var handler := handler_for_dock(id)
				var parking: Dictionary = _parking[handler]
				var maintenance: Dictionary = _maintenance[handler]
				if _faults[id]:
					entry["status"] = "FAULT"
					entry["maintenance"] = {"phase": "ESCALATE", "remaining": 0}
				elif parking.mode == "RETRIEVE" and _routes[handler].blocked:
					entry["status"] = "BLOCKED"
					entry["maintenance"] = {"phase": "RAIL BLOCKED", "remaining": parking.remaining}
				elif parking.mode == "RETRIEVE" and _recovery_waiting(handler):
					entry["status"] = "BLOCKED"
					entry["maintenance"] = {"phase": "INTERLOCK", "remaining": parking.remaining}
				elif maintenance.phase == "WAIT MATERIAL":
					entry["status"] = "BLOCKED"
					entry["maintenance"] = maintenance.duplicate()
				elif _dock_work(id):
					entry["status"] = "ACTIVE"
					entry["maintenance"] = {"phase": "RETRIEVE", "remaining": parking.remaining} if parking.mode == "RETRIEVE" else maintenance.duplicate()
		elif powered:
			var job: Dictionary = _inventory.handler_job(id) if id in Inventory.HANDLERS else _inventory.handoff_job(id == RECEIVING)
			if not job.is_empty():
				entry["status"] = "ACTIVE" if _phase_supplied(id, allocation) else "BLOCKED"
				entry["job"] = job
				entry["remaining"] = _timers[id]
				if id == DISPATCH and job.has("recipient_serial") and _timers[id] == 0:
					entry["phase"] = "WAIT ACCEPTANCE"
				entry["duration"] = _duration(_routes[id].timing["loaded" if job.picked else "empty"]) if id in Inventory.HANDLERS else handoff_seconds(job.units)
				if id in Inventory.HANDLERS:
					var timing: Dictionary = _routes[id].timing
					var dwell: int = timing["loaded" if job.picked else "empty"].dwell
					var remaining := int(_timers[id])
					entry["transfer_dwell_seconds"] = dwell
					entry["loaded_dwell_seconds"] = timing.loaded.dwell
					entry["loaded_duration"] = _duration(timing.loaded)
					entry["phase"] = transfer_phase(job, job.picked) if remaining <= dwell else ("CARRYING" if job.picked else "POSITIONING")
					entry["phase_remaining"] = remaining if remaining <= dwell else remaining - dwell
					entry["task_duration"] = _duration(timing.empty) + int(timing.empty.spent) + _duration(timing.loaded) + int(timing.loaded.spent)
					entry["task_remaining"] = remaining if job.picked else remaining + _duration(timing.loaded)
			if id in Inventory.HANDLERS:
				var parking: Dictionary = _parking[id]
				if parking.mode in ["RETURN", "REDEPLOY"]:
					entry["status"] = "BLOCKED" if _routes[id].blocked else "ACTIVE"
				elif parking.mode == "PARKED" and not job.is_empty():
					entry["status"] = "BLOCKED"
					entry["phase"] = "SUSPENDED"
				if _routes[id].blocked:
					entry["phase"] = "RAIL BLOCKED"
			if id == RECEIVING or id == DISPATCH:
				var staged: Dictionary = inventory.receiving if id == RECEIVING else inventory.dispatch
				entry["staged"] = staged.duplicate()
				entry["capacity"] = Inventory.STAGING_CAPACITY
				if id == DISPATCH:
					entry["space"] = _inventory.dispatch_space()
		result.equipment[id] = entry
	return result

func export_state() -> Dictionary:
	return {"inventory": _inventory.export_state(), "demand": _demand.duplicate(),
		"enabled": _enabled.duplicate(), "operable": _operable.duplicate(),
		"accessible": _accessible.duplicate(), "timers": _timers.duplicate(),
		"outbound_streak": _outbound_streak, "parking": _parking.duplicate(true),
		"faults": _faults.duplicate(), "maintenance": _maintenance.duplicate(true),
		"service_evidence": _service_evidence.duplicate(true), "routes": _routes.duplicate(true),
		"local_inspections": _local_inspections.duplicate(true), "replacement_required": _replacement_required, "replacement_scrap": _replacement_scrap}

static func _valid_flags(value: Variant, ids: Array) -> bool:
	if not value is Dictionary or value.size() != ids.size():
		return false
	for id in ids:
		if not value.get(id) is bool:
			return false
	return true

static func _valid_origin(origin: Dictionary) -> bool:
	if origin.size() != 2 or not origin.get("remaining") is int or not origin.get("job") is Dictionary:
		return false
	var job: Dictionary = origin.job
	if job.size() != 4 or job.get("direction") not in [Inventory.INBOUND, Inventory.OUTBOUND] or job.get("category") not in Inventory.CATEGORIES:
		return false
	if not job.get("units") is int or job.units <= 0 or job.units > Inventory.HANDLER_CAPACITY or not job.get("picked") is bool:
		return false
	return origin.remaining >= 0 and origin.remaining <= 100000

static func _valid_rail_timing(value: Dictionary, maximum_dwell: int) -> bool:
	if value.size() != 4:
		return false
	for key in ["movement", "dwell", "spent", "weight"]:
		if not value.get(key) is int or value[key] < 0:
			return false
	return value.dwell <= maximum_dwell and value.movement <= 100000 and value.spent <= 100000 and value.weight > 0 and value.weight <= 100000000

func restore_state(state: Dictionary, now: int = -1) -> bool:
	if state.size() != 15 or not state.get("inventory") is Dictionary or not state.get("replacement_required") is bool or not state.get("replacement_scrap") is int or state.replacement_scrap < 0 or state.replacement_scrap > Inventory.CAPACITY or state.replacement_scrap % REPLACEMENT_UNITS != 0:
		return false
	var candidate := Inventory.new()
	if not candidate.restore_state(state.inventory):
		return false
	if not _valid_flags(state.get("enabled"), CONSUMERS) or not _valid_flags(state.get("operable"), CONSUMERS) or not _valid_flags(state.get("accessible"), Inventory.CATEGORIES):
		return false
	var demand: Variant = state.get("demand")
	var timers: Variant = state.get("timers")
	var streak: Variant = state.get("outbound_streak")
	if not demand is Dictionary or demand.size() != Inventory.CATEGORIES.size() or not timers is Dictionary or not streak is int or streak < 0 or streak > 2:
		return false
	for category in Inventory.CATEGORIES:
		var units: Variant = demand.get(category)
		if not units is int or units < candidate.outbound_committed(category) or units > Inventory.CAPACITY:
			return false
	var active := 0
	for id in ORDINARY_CONSUMERS:
		var job: Dictionary = candidate.handler_job(id) if id in Inventory.HANDLERS else candidate.handoff_job(id == RECEIVING)
		if job.is_empty():
			if timers.has(id):
				return false
			continue
		active += 1
		var remaining: Variant = timers.get(id)
		var maximum: int = 100000 if id in Inventory.HANDLERS else handoff_seconds(job.units)
		var minimum := 0 if id == DISPATCH and job.has("recipient_serial") else 1
		if not remaining is int or remaining < minimum or remaining > maximum:
			return false
	if active != timers.size():
		return false
	if not _valid_flags(state.get("faults"), EXTERNAL_TARGETS):
		return false
	var evidence_state: Variant = state.get("service_evidence")
	if not evidence_state is Dictionary or evidence_state.size() != EXTERNAL_TARGETS.size():
		return false
	for target in EXTERNAL_TARGETS:
		var evidence: Variant = evidence_state.get(target)
		if not evidence is Dictionary or evidence.size() != 2 or not _valid_service_last(evidence.get("last")) or not evidence.get("outcomes") is Dictionary:
			return false
		for kind in evidence.outcomes:
			if not kind is String or not _valid_service_outcome(evidence.outcomes[kind], kind, target):
				return false
	var local_state: Variant = state.get("local_inspections")
	if not local_state is Dictionary or local_state.size() != Inventory.HANDLERS.size():
		return false
	for id in Inventory.HANDLERS:
		var record: Variant = local_state.get(id)
		if not record is Dictionary or record.size() != 4 or not record.get("due_at") is int or not _valid_service_last(record.get("last")) or not _valid_service_last(record.get("recovery_last")) or not record.get("repair") is Dictionary:
			return false
		var recovery: Dictionary = record.recovery_last
		var repair: Dictionary = record.repair
		if not recovery.is_empty() and ((recovery.finding != FINDING_FAULT and not (id == REPLACEMENT_TARGET and recovery.finding == FINDING_REPLACEMENT)) or (now >= 0 and (recovery.acquired_at < _inspection_start + LOCAL_INSPECTION_SECONDS or recovery.acquired_at > now))):
			return false
		if not repair.is_empty():
			if recovery.is_empty() or repair.size() != 2 or not repair.get("completed_at") is int or repair.completed_at < 0 or not repair.get("success") is bool or not repair.success:
				return false
			if now >= 0 and (repair.completed_at < _inspection_start + LOCAL_INSPECTION_SECONDS + LOCAL_REPAIR_SECONDS or repair.completed_at > now or (repair.completed_at >= recovery.acquired_at and repair.completed_at < recovery.acquired_at + LOCAL_REPAIR_SECONDS)):
				return false
		if record.last.is_empty():
			if record.due_at != _initial_inspection_due(id):
				return false
		elif record.last.finding != FINDING_CLEAR or record.last.acquired_at < _initial_inspection_due(id) + LOCAL_INSPECTION_SECONDS or record.due_at != record.last.acquired_at + ROUTINE_INSPECTION_INTERVAL or (now >= 0 and record.last.acquired_at > now):
			return false
	var maintenance_state: Variant = state.get("maintenance")
	if not maintenance_state is Dictionary or maintenance_state.size() != Inventory.HANDLERS.size():
		return false
	var route_state: Variant = state.get("routes")
	if not route_state is Dictionary or route_state.size() != Inventory.HANDLERS.size():
		return false
	var parking_state: Variant = state.get("parking")
	if not parking_state is Dictionary or parking_state.size() != Inventory.HANDLERS.size():
		return false
	for id in Inventory.HANDLERS:
		var parking: Variant = parking_state.get(id)
		if not parking is Dictionary or parking.size() != 4 or not parking.get("shutdown") is bool or not parking.get("remaining") is int or not parking.get("origin") is Dictionary:
			return false
		var mode: Variant = parking.get("mode")
		if mode not in ["PARKED", "WORK", "AWAY", "RETURN", "REDEPLOY", "RETRIEVE"]:
			return false
		var has_task: bool = timers.has(id)
		var remaining: int = parking.remaining
		if not state.enabled[id] and (mode != "PARKED" or parking.shutdown):
			return false
		if mode == "PARKED" and parking.shutdown:
			return false
		if mode == "WORK" and not has_task or mode == "AWAY" and has_task or mode == "REDEPLOY" and not has_task:
			return false
		var maintenance: Variant = maintenance_state.get(id)
		if not maintenance is Dictionary or maintenance.size() != 2 or not maintenance.get("remaining") is int:
			return false
		var service_phase: Variant = maintenance.get("phase")
		if service_phase not in ["IDLE", "INSPECT", "REPAIR", "ROUTINE", "WAIT MATERIAL"]:
			return false
		var service_max: int = LOCAL_INSPECTION_SECONDS if service_phase in ["INSPECT", "ROUTINE"] else (LOCAL_REPAIR_SECONDS if service_phase == "REPAIR" else 0)
		if (service_max == 0 and maintenance.remaining != 0) or (service_max > 0 and (maintenance.remaining <= 0 or maintenance.remaining > service_max)):
			return false
		if service_phase == "WAIT MATERIAL" and (id != REPLACEMENT_TARGET or not state.replacement_required or local_state[id].recovery_last.get("finding") != FINDING_REPLACEMENT):
			return false
		if id == REPLACEMENT_TARGET and state.replacement_required:
			if not state.faults[id] or state.replacement_scrap + REPLACEMENT_UNITS > Inventory.CAPACITY or (service_phase == "REPAIR" and local_state[id].recovery_last.get("finding") != FINDING_REPLACEMENT):
				return false
		if service_phase == "REPAIR":
			var recovery: Dictionary = local_state[id].recovery_last
			if recovery.get("finding") == FINDING_REPLACEMENT and (id != REPLACEMENT_TARGET or not state.replacement_required):
				return false
			var repair: Dictionary = local_state[id].repair
			if recovery.is_empty() or (now >= 0 and (now < recovery.acquired_at + LOCAL_REPAIR_SECONDS - maintenance.remaining or (not repair.is_empty() and repair.completed_at >= recovery.acquired_at))):
				return false
		if state.faults[id]:
			if mode not in ["PARKED", "RETRIEVE"] or (mode == "RETRIEVE" and service_phase != "IDLE") or (mode == "PARKED" and service_phase not in ["INSPECT", "REPAIR", "WAIT MATERIAL"]):
				return false
		elif service_phase == "ROUTINE":
			var dock := dock_for_handler(id)
			if mode != "PARKED" or not state.enabled[dock] or not state.operable[dock] or state.faults[dock] or (now >= 0 and now < local_state[id].due_at + LOCAL_INSPECTION_SECONDS - maintenance.remaining):
				return false
		elif mode == "RETRIEVE" or service_phase != "IDLE":
			return false
		var travelling: bool = mode in ["RETURN", "REDEPLOY", "RETRIEVE"]
		if (not travelling and remaining != 0) or (travelling and (remaining <= 0 or remaining > 100000)):
			return false
		var origin: Dictionary = parking.origin
		if mode in ["RETURN", "REDEPLOY", "AWAY", "RETRIEVE"]:
			if not _valid_origin(origin):
				return false
			if has_task and (origin.job != candidate.handler_job(id) or origin.remaining != timers[id]):
				return false
		elif not origin.is_empty():
			return false
		var route_record: Variant = route_state.get(id)
		if not route_record is Dictionary or route_record.size() != 5 or not route_record.get("retrieval_start") is Dictionary or not route_record.get("work") is Dictionary or not route_record.get("travel") is Dictionary or not route_record.get("timing") is Dictionary or not route_record.get("blocked") is bool:
			return false
		var route_job: Dictionary = candidate.handler_job(id) if has_task else origin.get("job", {})
		var work: Dictionary = route_record.work
		var travel: Dictionary = route_record.travel
		var timing: Dictionary = route_record.timing
		if timing.size() != 3 or not timing.get("empty") is Dictionary or not timing.get("loaded") is Dictionary or not timing.get("travel") is Dictionary:
			return false
		if route_record.blocked and mode not in ["WORK", "RETURN", "REDEPLOY", "RETRIEVE"]:
			return false
		if mode == "RETRIEVE":
			if not _rail_graph.valid_anchor(route_record.retrieval_start):
				return false
		elif not route_record.retrieval_start.is_empty():
			return false
		if route_job.is_empty():
			if not work.is_empty() or not timing.empty.is_empty() or not timing.loaded.is_empty():
				return false
		else:
			if not _rail_graph.valid_task_plan(work, route_job, Inventory.HANDLERS.find(id)):
				return false
			for key in ["empty", "loaded"]:
				if not _valid_rail_timing(timing[key], transfer_dwell_seconds(route_job, key == "loaded")):
					return false
			for key in ["empty", "loaded"]:
				if timing[key].movement == 0 and not work[key].pieces.is_empty():
					return false
			if timing.loaded.spent == 0 and work.loaded.start != work.empty.finish:
				return false
			var work_timing: Dictionary = timing["loaded" if route_job.picked else "empty"]
			if has_task and int(timers[id]) > _duration(work_timing) or not origin.is_empty() and int(origin.remaining) > _duration(work_timing):
				return false
		if mode in ["RETURN", "REDEPLOY", "RETRIEVE"]:
			if not _rail_graph.valid_route(travel) or not _valid_rail_timing(timing.travel, 0) or remaining > _duration(timing.travel):
				return false
			var dock := RailGraph.node_anchor(dock_for_handler(id))
			var origin_route: Dictionary = work["loaded" if origin.job.picked else "empty"]
			var origin_timing: Dictionary = timing["loaded" if origin.job.picked else "empty"]
			var movement: int = origin_timing.movement
			var origin_anchor := _rail_graph.anchor_at(origin_route, movement - maxi(0, int(origin.remaining) - int(origin_timing.dwell)), movement)
			if mode == "REDEPLOY":
				if (timing.travel.spent == 0 and travel.start != dock) or travel.finish != origin_anchor:
					return false
			elif mode == "RETRIEVE":
				if (timing.travel.spent == 0 and travel.start != route_record.retrieval_start) or travel.finish != dock:
					return false
			elif (timing.travel.spent == 0 and travel.start != origin_anchor) or travel.finish != dock:
				return false
		elif not travel.is_empty() or not timing.travel.is_empty():
			return false
	# Recompute the saved constraint from the validated routes and current
	# timers before accepting the derived blocked flag or supplied demand.
	for id in Inventory.HANDLERS:
		var record: Dictionary = route_state[id]
		var mode: String = parking_state[id].mode
		var obstruction := {}
		for other in Inventory.HANDLERS:
			if id != other and state.faults[other] and parking_state[other].mode == "RETRIEVE":
				var other_record: Dictionary = route_state[other]
				var duration: int = other_record.timing.travel.movement
				obstruction = _rail_graph.anchor_at(other_record.travel, duration - int(parking_state[other].remaining), duration)
		var blocked := false
		if not obstruction.is_empty() and (not state.faults[id] or mode == "RETRIEVE"):
			if mode == "WORK":
				var job := candidate.handler_job(id)
				var key := "loaded" if job.picked else "empty"
				var timing: Dictionary = record.timing[key]
				var movement: int = timing.movement
				var at := _rail_graph.anchor_at(record.work[key], movement - maxi(0, int(timers[id]) - int(timing.dwell)), movement)
				blocked = not _rail_graph.route_clear(_rail_graph.tail(record.work[key], at), obstruction)
				if not job.picked:
					blocked = blocked or not _rail_graph.route_clear(record.work.loaded, obstruction)
			elif mode in ["RETURN", "REDEPLOY", "RETRIEVE"]:
				var duration: int = record.timing.travel.movement
				var at := _rail_graph.anchor_at(record.travel, duration - int(parking_state[id].remaining), duration)
				blocked = not _rail_graph.route_clear(_rail_graph.tail(record.travel, at), obstruction)
		if record.blocked != blocked:
			return false
	_inventory = candidate
	_demand = demand.duplicate()
	_enabled = state.enabled.duplicate()
	_operable = state.operable.duplicate()
	_accessible = state.accessible.duplicate()
	_timers = timers.duplicate()
	_parking = parking_state.duplicate(true)
	_routes = route_state.duplicate(true)
	_faults = state.faults.duplicate()
	_service_evidence = evidence_state.duplicate(true)
	_maintenance = maintenance_state.duplicate(true)
	_local_inspections = local_state.duplicate(true)
	_replacement_required = state.replacement_required
	_replacement_scrap = state.replacement_scrap
	_outbound_streak = streak
	_dirty = true
	_last_ready = []
	_last_stations = []
	return true
