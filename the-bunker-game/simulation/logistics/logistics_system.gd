extends RefCounted
## Initial service-center owner: docked fleet, charging, dock repair and local
## bay recovery, routine duty and explicit service missions. Actual allocations
## are supplied by the caller, never inferred
## from a feeder or UI. All mutable truth stays in this owner.
const Rota = preload("res://simulation/logistics/inspection_rota.gd")
const INSPECTION_BAY := "IBAY-01"
const REPAIR_BAY := "RBAY-01"
const MATERIAL_PICKUP := "MAT-01"
const BAY_IDS := [INSPECTION_BAY, REPAIR_BAY]
const SLOT_COUNT := 6
const BASE_KW := 4.0
const CHARGER_KW := 2.0
const ENDURANCE_SECONDS := 600
const RECHARGE_SECONDS := 120
const CHARGE_PER_SECOND := 5
const DOCK_REPAIR_SECONDS := 10
const MINIMUM_RECOVERY_SECONDS := 300
const DISPATCH_SECONDS := 30
const SERVICE_SECONDS := 10
const RETURN_SECONDS := 30
const MISSION_SECONDS := DISPATCH_SECONDS + SERVICE_SECONDS + RETURN_SECONDS
const SCRAP_HANDOFF_SECONDS := DISPATCH_SECONDS + SERVICE_SECONDS
const SCRAP_RETURN_SECONDS := SCRAP_HANDOFF_SECONDS + RETURN_SECONDS
const SCRAP_MISSION_SECONDS := DISPATCH_SECONDS + SERVICE_SECONDS + SCRAP_RETURN_SECONDS
# First emergency procedure is a five-unit HND-01 dock delivery.
const DELIVERY_TARGET := "HND-01"
const EMERGENCY_EXTRACTION_SECONDS := 40 # 30 + 2 * 5
const EMERGENCY_PICKUP_AT := DISPATCH_SECONDS + EMERGENCY_EXTRACTION_SECONDS
const RACK_RETURN_SECONDS := DISPATCH_SECONDS + SERVICE_SECONDS + RETURN_SECONDS
const EMERGENCY_MISSION_SECONDS := EMERGENCY_PICKUP_AT + DISPATCH_SECONDS + SERVICE_SECONDS + RACK_RETURN_SECONDS
const SOURCE_ORDINARY := "ORDINARY"
const SOURCE_RACK := "RACK"
const SOURCE_DEPOT := "DEPOT"
const DEPOT_PICKUP_AT := DISPATCH_SECONDS + 120
const DEPOT_RETURN_SECONDS := DISPATCH_SECONDS + SERVICE_SECONDS + RETURN_SECONDS
const DEPOT_MISSION_SECONDS := DEPOT_PICKUP_AT + DISPATCH_SECONDS + SERVICE_SECONDS + DEPOT_RETURN_SECONDS

# A successful delivery waits at most ten seconds for installation.
# Failed handoffs retain their original source-specific return itinerary.
const DELIVERY_WAIT_SECONDS := 10
const DELIVERY_SCRAP_RETURN_SECONDS := DELIVERY_WAIT_SECONDS + SERVICE_SECONDS + SCRAP_RETURN_SECONDS
const DELIVERY_DIRECT_RETURN_SECONDS := DELIVERY_WAIT_SECONDS + RETURN_SECONDS
const DELIVERY_ROUTE_SCRAP := "SCRAP"
const DELIVERY_ROUTE_DIRECT := "DIRECT"

static func mission_return_seconds(mission: Dictionary) -> int:
	if mission.get("delivery_route") == DELIVERY_ROUTE_SCRAP:
		return DELIVERY_SCRAP_RETURN_SECONDS
	if mission.get("delivery_route") == DELIVERY_ROUTE_DIRECT:
		return DELIVERY_DIRECT_RETURN_SECONDS
	if mission.get("supply_source") == SOURCE_DEPOT:
		return DEPOT_RETURN_SECONDS
	if mission.get("supply_source") == SOURCE_RACK:
		return RACK_RETURN_SECONDS
	return SCRAP_RETURN_SECONDS if mission.get("scrap_return", false) or mission.get("kind") == COLLECT_SCRAP else RETURN_SECONDS

static func emergency_pickup_at(mission: Dictionary) -> int:
	return DEPOT_PICKUP_AT if mission.get("supply_source") == SOURCE_DEPOT else EMERGENCY_PICKUP_AT

static func mission_duration(mission: Dictionary) -> int:
	if mission.has("delivery_route"):
		return delivery_handoff_seconds(mission) + mission_return_seconds(mission)
	if mission.get("supply_source") == SOURCE_DEPOT:
		return DEPOT_MISSION_SECONDS
	if mission.get("emergency", false):
		return EMERGENCY_MISSION_SECONDS
	return SCRAP_MISSION_SECONDS if mission.get("scrap_return", false) or mission.get("kind") == COLLECT_SCRAP else MISSION_SECONDS

static func delivery_handoff_seconds(mission: Dictionary) -> int:
	return (emergency_pickup_at(mission) if mission.get("emergency", false) else 0) + DISPATCH_SECONDS + SERVICE_SECONDS

static func mission_work_end(mission: Dictionary) -> int:
	return int(mission.started_at) + mission_duration(mission) - mission_return_seconds(mission)
# Read-only itinerary projection using actual scheduled boundaries.
static func mission_phase_reading(mission: Dictionary) -> Dictionary:
	var remaining: int = mission.remaining
	var elapsed := mission_duration(mission) - remaining
	var pickup := emergency_pickup_at(mission) if mission.get("emergency", false) else 0
	var handoff := delivery_handoff_seconds(mission)
	var phase := "RETURNING"
	var seconds := remaining
	if pickup > 0 and elapsed < pickup:
		if elapsed < DISPATCH_SECONDS:
			phase = "TO DEPOT" if mission.get("supply_source") == SOURCE_DEPOT else "TO RACK"
			seconds = DISPATCH_SECONDS - elapsed
		else:
			phase = "EXTRACTION"
			seconds = pickup - elapsed
	elif elapsed < handoff:
		if elapsed < handoff - SERVICE_SECONDS:
			phase = "DISPATCH"
			seconds = handoff - SERVICE_SECONDS - elapsed
		else:
			phase = "HANDOFF" if mission.get("delivery", false) else ("INSPECT" if mission.kind == INSPECT else ("PICKUP" if mission.kind == COLLECT_SCRAP else "REPAIR"))
			seconds = handoff - elapsed
	elif mission.get("delivery", false) and not mission.has("delivery_route") and elapsed < handoff + DELIVERY_WAIT_SECONDS:
		# Do not assert installation or a chosen return route before evidence.
		return {"phase": "ROUTE PENDING"}
	elif mission.get("delivery_route") == DELIVERY_ROUTE_SCRAP and elapsed < handoff + DELIVERY_WAIT_SECONDS + SERVICE_SECONDS:
		phase = "SCRAP PICKUP"
		seconds = handoff + DELIVERY_WAIT_SECONDS + SERVICE_SECONDS - elapsed
	elif (mission.get("delivery_route") == DELIVERY_ROUTE_SCRAP or mission.get("scrap_return", false) or mission.kind == COLLECT_SCRAP) and remaining > RETURN_SECONDS:
		phase = "TO HOPPER" if remaining > RETURN_SECONDS + SERVICE_SECONDS else "HOPPER WORK"
		seconds = remaining - RETURN_SECONDS - SERVICE_SECONDS if remaining > RETURN_SECONDS + SERVICE_SECONDS else remaining - RETURN_SECONDS
	elif mission.get("emergency", false) and not mission.has("delivery_route") and remaining > RETURN_SECONDS:
		phase = "TO DEPOT" if mission.get("supply_source") == SOURCE_DEPOT else "TO RACK"
		if remaining <= RETURN_SECONDS + SERVICE_SECONDS:
			phase = "STOCK RETURN"
		seconds = remaining - RETURN_SECONDS - SERVICE_SECONDS if remaining > RETURN_SECONDS + SERVICE_SECONDS else remaining - RETURN_SECONDS
	return {"phase": phase, "phase_remaining": seconds}

const RETRIEVAL_SECONDS := 70
const PRODUCTION_SECONDS := 300
const PRODUCTION_KW := 4.0
# Defensive persistence limit, not a practical gameplay capacity. The limit
# itself is an exhausted next-counter sentinel, never an issued identity.
const COUNTER_LIMIT := 2147483647
const INSPECT := "INSPECT"
const REPAIR := "REPAIR"
const COLLECT_SCRAP := "COLLECT SCRAP"
const SCRAP_DOCK := "DCK-01"
const DEFAULT_FEEDER := "FDR-03"
# Same numerical tolerance as the electrical binary allocation solver.
const SUPPLY_EPS := 0.0000001
const INITIAL_ENDURANCE := {
	INSPECTION_BAY: [600, 504, 408, 312, 216, 120],
	REPAIR_BAY: [552, 456, 600, 264, 360, 168],
}
const FULL := "FULL"
const MINIMUM := "MINIMUM"
const INOPERATIVE := "INOPERATIVE"

# Slots own assigned identity, not physical occupancy. Routine drones keep
# their slots and consume endurance while away.
var _bays: Dictionary = {}
var _drones: Dictionary = {}
var _cargo_hold: Callable

func bind_cargo_hold(guard: Callable) -> void:
	assert(not _cargo_hold.is_valid() and guard.is_valid())
	_cargo_hold = guard

func _holds_cargo(id: String) -> bool:
	return _cargo_hold.is_valid() and _cargo_hold.call(id) == true

var _material_pickup_operational := true
var _rota: Rota
var _roster_start: int
var _targets: Array
var _repair_targets: Array[String] = []
var _scrap_return_targets: Array[String] = []
var _missions: Dictionary = {}
var _pending_services: Array[Dictionary] = []
var _next_order := 1
# Retrieval is internal logistics work, not an external equipment callback.
var _retrievals: Dictionary = {}
# Disposable owner-local summary. Charge/timer decrements within the same
# operating regime do not change demand or whether dock work is needed.
var _bay_work: Dictionary = {}

func _init(inspection_targets: Array = [], roster_start: int = 0, repair_targets: Array = [], scrap_return_targets: Array = []) -> void:
	_targets = inspection_targets.duplicate()
	for target in repair_targets:
		assert(target is String and not target.is_empty() and target not in _repair_targets, "Invalid repair target")
		_repair_targets.append(target)
	for target in scrap_return_targets:
		assert(target in _repair_targets and target not in _scrap_return_targets and target != DELIVERY_TARGET)
		_scrap_return_targets.append(target)
	_roster_start = roster_start
	_rota = Rota.new(_targets, _roster_start)
	for bay_id in BAY_IDS:
		var slots: Array = []
		for slot in range(SLOT_COUNT):
			var id := _initial_id(bay_id, slot)
			slots.append(id)
			_drones[id] = {"endurance": INITIAL_ENDURANCE[bay_id][slot], "repair_remaining": 0, "routine": false, "disabled": false}
		_bays[bay_id] = {"condition": FULL, "recovery_remaining": 0, "slots": slots, "next_serial": SLOT_COUNT + 1, "production": []}

static func _initial_id(bay_id: String, slot: int) -> String:
	return "%s-%02d" % ["ID" if bay_id == INSPECTION_BAY else "RD", slot + 1]

func _bay_for_drone(id: String) -> String:
	for bay_id in BAY_IDS:
		if id in _bays[bay_id].slots and not id.is_empty():
			return bay_id
	return ""

func _docked(id: String) -> bool:
	if id.is_empty():
		return false
	var drone: Dictionary = _drones[id]
	return not drone.disabled and not drone.routine and not _missions.has(id) and not _retrievals.has(id)

func _being_retrieved(id: String) -> bool:
	for job in _retrievals.values():
		if job.target == id:
			return true
	return false

func _bay_available(bay_id: String, allocation: Dictionary) -> bool:
	var bay: Dictionary = _bays[bay_id]
	var demand := _bay_demand(bay_id)
	return bay.condition != INOPERATIVE and _valid_allocation(allocation.get(bay_id), demand) and float(allocation[bay_id]) + SUPPLY_EPS >= demand

func service_reporting(bay_id: String, allocation: Dictionary) -> bool:
	return bay_id in BAY_IDS and _bay_available(bay_id, allocation)

static func is_consumer(id: String) -> bool:
	return id in BAY_IDS or id == MATERIAL_PICKUP

static func consumer_priority(id: String) -> int:
	# Default order within FDR-03 only; ELECTRICAL owns subsequent policy.
	return 1 if id == INSPECTION_BAY else (2 if id == REPAIR_BAY else 3)

# Stable IDs and nominal replacement metadata are installation definitions.
# Requests remain pure: no state transition or power consumption on query.
func requests(include_metadata: bool = true) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for bay_id in BAY_IDS:
		var demand := _bay_demand(bay_id)
		result.append(_request(bay_id, demand, include_metadata))
	result.append(_request(MATERIAL_PICKUP, BASE_KW, include_metadata))
	return result

static func _request(id: String, demand: float, include_metadata: bool) -> Dictionary:
	# PROVISIONAL: whole-consumer binary allocation. Replace this boundary when
	# ELECTRICAL supports sub-component supply; do not encode local priorities.
	var request := {"id": id, "requested_kw": demand, "minimum_kw": demand}
	if include_metadata:
		request["nominal_kw"] = BASE_KW
		request["description"] = "INSPECTION DRONE BAY" if id == INSPECTION_BAY else ("REPAIR DRONE BAY" if id == REPAIR_BAY else "MATERIAL PICKUP")
	return request

static func _dock_limit(bay: Dictionary) -> int:
	match bay.condition:
		FULL:
			return SLOT_COUNT
		MINIMUM:
			# Provisional reduced capability: one charger and one repair slot.
			return 1
	return 0

func _invalidate_bay_work() -> void:
	_bay_work.clear()

func _work_summary(bay_id: String) -> Dictionary:
	if _bay_work.has(bay_id):
		return _bay_work[bay_id]
	var bay: Dictionary = _bays[bay_id]
	var limit := _dock_limit(bay)
	var summary := {"demand": BASE_KW, "active": true}
	if limit > 0:
		var charging := 0
		var repairing := false
		for id in bay.slots:
			if not _docked(id):
				continue
			var drone: Dictionary = _drones[id]
			if drone.endurance < ENDURANCE_SECONDS:
				charging = mini(limit, charging + 1)
			repairing = repairing or drone.repair_remaining > 0
		var building: bool = not bay.production.is_empty()
		summary.demand = BASE_KW + CHARGER_KW * charging + (PRODUCTION_KW if building else 0.0)
		summary.active = charging > 0 or repairing or building
	_bay_work[bay_id] = summary
	return summary

func _bay_demand(bay_id: String) -> float:
	return _work_summary(bay_id).demand

static func _valid_allocation(value: Variant, requested_kw: float) -> bool:
	if not value is float and not value is int:
		return false
	var kw := float(value)
	return is_finite(kw) and kw >= 0.0 and kw <= requested_kw

# A request is an immediate assignment, not a queued promise. The station
# supplies the current solved allocation and a read-only equipment eligibility
# callback; only the equipment owner may accept physical completion.
# One read-only dispatch check shared by previews and actual reservations.
# Check bay availability before exposing live assignment/capacity details.
# The owner callback must be side-effect free and may reject on its own
# observed authorization/interlock policy. It is not physical completion.
func _service_dispatch(kind: String, target: String, now: int, allocation: Dictionary, eligible: Callable, planning: bool = false, emergency: bool = false, supply_source: String = SOURCE_RACK, delivery: bool = false) -> Dictionary:
	if not _supports_service(kind, target) or (emergency and (kind != REPAIR or target != DELIVERY_TARGET or supply_source not in [SOURCE_RACK, SOURCE_DEPOT])):
		return {"reason": "UNSUPPORTED OPERATION OR TARGET"}
	if now < _roster_start or not eligible.is_valid():
		return {"reason": "SERVICE NOT INITIALIZED"}
	if _next_order >= COUNTER_LIMIT:
		return {"reason": "ORDER LIMIT REACHED"}
	var bay_id := INSPECTION_BAY if kind == INSPECT else REPAIR_BAY
	var bay: Dictionary = _bays[bay_id]
	if not _bay_available(bay_id, allocation):
		return {"reason": "BAY UNAVAILABLE"}
	if kind == INSPECT and not _rota.can_dispatch():
		return {"reason": "INSPECTION REPORT PENDING"}
	for report in _pending_services:
		if report.kind == kind:
			return {"reason": "SERVICE OUTCOME PENDING"}
		if report.target == target:
			# Keep cross-bay uncertainty until receipt, even after physical
			# work or return. Never disclose a hidden completion via eligibility.
			return {"reason": "TARGET STATUS UNCONFIRMED"}
	for mission in _missions.values():
		if mission.kind != COLLECT_SCRAP and mission.target == target and mission.remaining > mission_return_seconds(mission):
			var other_bay := INSPECTION_BAY if mission.kind == INSPECT else REPAIR_BAY
			if not _bay_available(other_bay, allocation):
				# Reject a conflicting request without reporting a live
				# assignment through the other bay's failed reporting path.
				return {"reason": "TARGET STATUS UNCONFIRMED"}
			return {"reason": "TARGET ALREADY ASSIGNED"}
	# Routine findings have no explicit service outcome. Defer repair
	# until this target's previously acquired evidence is received, without
	# disclosing its contents or blocking unrelated targets.
	if kind == REPAIR and _rota.has_pending_for(target):
		return {"reason": "TARGET STATUS UNCONFIRMED"}
	# Planning a material order does not reserve or require a ready drone.
	if planning:
		return {"reason": ""} if eligible.call(kind, target, now) == true else {"reason": "EQUIPMENT NOT AUTHORIZED"}
	# Prefer a healthy docked drone with sufficient endurance, then retask
	# a routine inspection drone. Stable slot order breaks ties.
	var route := {"emergency": emergency, "supply_source": supply_source if emergency else SOURCE_ORDINARY, "scrap_return": kind == REPAIR and target in _scrap_return_targets}
	var required_endurance := delivery_handoff_seconds(route) + DELIVERY_SCRAP_RETURN_SECONDS if delivery else mission_duration(route)
	var selected := ""
	for routine in [false, true]:
		for id in bay.slots:
			if id.is_empty():
				continue
			var drone: Dictionary = _drones[id]
			if drone.routine == routine and not drone.disabled and not _holds_cargo(id) and not _missions.has(id) and not _retrievals.has(id) and drone.repair_remaining == 0 and drone.endurance >= required_endurance:
				selected = id
				break
		if not selected.is_empty():
			break
	if selected.is_empty():
		return {"reason": "NO READY DRONE"}
	if eligible.call(kind, target, now) != true:
		return {"reason": "EQUIPMENT NOT AUTHORIZED"}
	return {"reason": "", "drone": selected}

# Narrow shared inspection work state for automatic supervision. No
# scheduler or new order source: routine and explicit evidence both count.
func inspection_activity(target: String) -> String:
	if _rota.has_pending_for(target):
		return "AWAITING REPORT"
	for report in _pending_services:
		if report.kind == INSPECT and report.target == target:
			return "AWAITING REPORT"
	for mission in _missions.values():
		if mission.kind == INSPECT and mission.target == target and mission.remaining > mission_return_seconds(mission):
			return "ASSIGNED"
	return ""

# Detached operator-facing availability; never reserves a drone or advances
# time. Do not expose the internal candidate identity as an assignment.
func service_availability(kind: String, target: String, now: int, allocation: Dictionary, eligible: Callable) -> Dictionary:
	var dispatch := _service_dispatch(kind, target, now, allocation, eligible)
	return {"available": dispatch.has("drone"), "reason": dispatch.reason}

func service_planning_availability(kind: String, target: String, now: int, allocation: Dictionary, eligible: Callable) -> Dictionary:
	var result := _service_dispatch(kind, target, now, allocation, eligible, true)
	return {"available": result.reason.is_empty(), "reason": result.reason}

# Narrow physical mission identity for the station custody boundary.
func repair_mission_for(target: String, remaining: int = -1) -> Dictionary:
	for id in _missions:
		var mission: Dictionary = _missions[id]
		var boundary := mission_return_seconds(mission) if remaining < 0 else remaining
		if mission.kind == REPAIR and mission.target == target and mission.remaining == boundary:
			return {"order": mission.order, "drone": id, "supply_source": mission.get("supply_source", SOURCE_ORDINARY)}
	return {}

# Focused repair-bay observation for the three bounded scrap custody
# records. Do not construct fleet slots or expose unrelated missions.
func scrap_route_remaining(drone: String, order: int, allocation: Dictionary) -> int:
	if not _bay_available(REPAIR_BAY, allocation):
		return -1
	var mission: Dictionary = _missions.get(drone, {})
	if mission.get("order", -1) != order:
		return -1
	if not (mission.get("scrap_return", false) or mission.get("delivery_route") == DELIVERY_ROUTE_SCRAP or mission.get("kind") == COLLECT_SCRAP):
		return -1
	return int(mission.remaining)

func has_mission(drone: String) -> bool:
	return _missions.has(drone)

func emergency_service_availability(target: String, now: int, allocation: Dictionary, eligible: Callable, supply_source: String = SOURCE_RACK) -> Dictionary:
	var dispatch := _service_dispatch(REPAIR, target, now, allocation, eligible, false, true, supply_source, true)
	return {"available": dispatch.has("drone"), "reason": dispatch.reason}

func request_service(kind: String, target: String, now: int, allocation: Dictionary, eligible: Callable, emergency: bool = false, delivery: bool = false, supply_source: String = SOURCE_RACK) -> Dictionary:
	if (emergency and not delivery) or (delivery and (kind != REPAIR or target != DELIVERY_TARGET)):
		return {}
	var dispatch := _service_dispatch(kind, target, now, allocation, eligible, false, emergency, supply_source, delivery)
	if not dispatch.has("drone"):
		return {}
	var selected: String = dispatch.drone
	_drones[selected].routine = false
	var order := _next_order
	_next_order += 1
	_missions[selected] = {"order": order, "kind": kind, "target": target, "started_at": now, "remaining": mission_duration({"emergency": emergency, "supply_source": supply_source if emergency else SOURCE_ORDINARY, "scrap_return": kind == REPAIR and target in _scrap_return_targets})}
	if emergency:
		_missions[selected]["emergency"] = true
		_missions[selected]["supply_source"] = supply_source
	if delivery:
		_missions[selected]["delivery"] = true
	if kind == REPAIR and target in _scrap_return_targets:
		_missions[selected]["scrap_return"] = true
	_invalidate_bay_work()
	return {"order": order, "drone": selected, "supply_source": supply_source} if emergency else {"order": order, "drone": selected}

# Narrow detached identity for the local delivery owner. Retiming at the
# wait boundary preserves the real handoff timestamp and elapsed endurance.
func delivery_mission_for(drone: String) -> Dictionary:
	var mission: Dictionary = _missions.get(drone, {})
	return mission.duplicate() if mission.get("delivery", false) else {}

func select_delivery_return(drone: String, now: int, collect: bool) -> bool:
	var mission: Dictionary = _missions.get(drone, {})
	if not mission.get("delivery", false) or mission.has("delivery_route") or now != mission_work_end(mission) + DELIVERY_WAIT_SECONDS:
		return false
	var remaining := (DELIVERY_SCRAP_RETURN_SECONDS if collect else DELIVERY_DIRECT_RETURN_SECONDS) - DELIVERY_WAIT_SECONDS
	if _drones[drone].endurance < remaining:
		return false
	mission["delivery_route"] = DELIVERY_ROUTE_SCRAP if collect else DELIVERY_ROUTE_DIRECT
	mission.remaining = remaining
	return true

func delivery_scrap_mission() -> Dictionary:
	for id in _missions:
		var mission: Dictionary = _missions[id]
		if mission.get("delivery_route") == DELIVERY_ROUTE_SCRAP:
			var result := mission.duplicate()
			result["drone"] = id
			# Shared scrap custody measures time from collection commitment.
			result.started_at = mission_work_end(mission) + DELIVERY_WAIT_SECONDS
			return result
	return {}

# Low-priority logistics-only mission. Source cargo stays with its owner
# until the station observes the actual pickup boundary.
func request_scrap_collection(now: int, allocation: Dictionary) -> Dictionary:
	if now < _roster_start or _next_order >= COUNTER_LIMIT or not _bay_available(REPAIR_BAY, allocation):
		return {}
	for mission in _missions.values():
		if mission.kind == COLLECT_SCRAP:
			return {}
	for report in _pending_services:
		if report.kind == REPAIR:
			return {}
	for id in _bays[REPAIR_BAY].slots:
		if not _docked(id):
			continue
		var drone: Dictionary = _drones[id]
		if _holds_cargo(id) or drone.repair_remaining != 0 or drone.endurance < SCRAP_MISSION_SECONDS:
			continue
		var order := _next_order
		_next_order += 1
		_missions[id] = {"order": order, "kind": COLLECT_SCRAP, "target": SCRAP_DOCK, "started_at": now, "remaining": SCRAP_MISSION_SECONDS}
		_invalidate_bay_work()
		return {"order": order, "drone": id}
	return {}

func scrap_collection_mission() -> Dictionary:
	for id in _missions:
		var mission: Dictionary = _missions[id]
		if mission.kind == COLLECT_SCRAP:
			var result := mission.duplicate()
			result["drone"] = id
			return result
	return {}

# Focused detached projection for equipment details. Do not query full fleet
# readings or expose an unreported mission through an unavailable bay.
func target_service_reading(target: String, now: int, allocation: Dictionary, eligible: Callable, active_targets: Variant = null) -> Dictionary:
	if target not in _targets and target not in _repair_targets:
		return {}
	var reading := {"actions": {}, "reporting": {}, "missions": [], "inspection": {}}
	for kind in [INSPECT, REPAIR]:
		if not _supports_service(kind, target):
			continue
		var bay_id := INSPECTION_BAY if kind == INSPECT else REPAIR_BAY
		var reporting := _bay_available(bay_id, allocation)
		reading.reporting[kind] = reporting
		reading.actions[kind] = service_availability(kind, target, now, allocation, eligible)
		if not reporting:
			continue
		for id in _missions:
			var mission: Dictionary = _missions[id]
			if mission.target != target or mission.kind != kind:
				continue
			# Equipment operators need arrival/work estimates, not fleet
			# turnaround. Returning drones retain fleet occupancy, not the
			# equipment work reservation.
			var remaining: int = mission.remaining
			var return_seconds := mission_return_seconds(mission)
			if remaining <= return_seconds:
				continue
			var outbound := remaining > SERVICE_SECONDS + return_seconds
			reading.missions.append({"order": mission.order, "kind": "DELIVERY" if mission.get("delivery", false) else kind, "drone": id,
				"phase": "DISPATCH" if outbound else "WORK",
				"phase_remaining": remaining - return_seconds - (SERVICE_SECONDS if outbound else 0)})
	# Received inspection evidence and its intended due time survive outages.
	reading.inspection = _rota.received_reading(target, now, active_targets)
	return reading

func _supports_service(kind: String, target: String) -> bool:
	return (kind == INSPECT and target in _targets) or (kind == REPAIR and target in _repair_targets)

# Scenario-only stranding input. Do not silently erase active external
# missions, undelivered results, or another retrieval; their interruption
# semantics require a separate explicit outcome contract.
func strand_drone_for_scenario(id: String) -> bool:
	var drone: Dictionary = _drones.get(id, {})
	if drone.is_empty() or drone.disabled or _holds_cargo(id) or _missions.has(id) or _retrievals.has(id) or drone.repair_remaining > 0:
		return false
	for report in _pending_services:
		if report.drone == id:
			return false
	drone.routine = false
	drone.disabled = true
	_invalidate_bay_work()
	return true

# Retrieval commits one healthy repair drone for the entire 70-second
# journey. The stranded unit keeps its original assigned slot.
func _retriever_for(target: String, allocation: Dictionary) -> String:
	if _next_order >= COUNTER_LIMIT or not _drones.has(target) or not _drones[target].disabled or _being_retrieved(target) or not _bay_available(REPAIR_BAY, allocation):
		return ""
	for id in _bays[REPAIR_BAY].slots:
		if not _docked(id):
			continue
		var drone: Dictionary = _drones[id]
		if not _holds_cargo(id) and drone.repair_remaining == 0 and drone.endurance >= RETRIEVAL_SECONDS:
			return id
	return ""

func request_retrieval(target: String, now: int, allocation: Dictionary) -> Dictionary:
	if now < _roster_start:
		return {}
	var id := _retriever_for(target, allocation)
	if id.is_empty():
		return {}
	var order := _next_order
	_next_order += 1
	_retrievals[id] = {"target": target, "order": order, "started_at": now, "remaining": RETRIEVAL_SECONDS}
	_invalidate_bay_work()
	return {"order": order, "drone": id}

# Operator eligibility includes a functioning observation path for the
# selected target. Owner/scenario calls can still exercise physical recovery.
func recovery_actions(id: String, allocation: Dictionary) -> Array[String]:
	var actions: Array[String] = []
	var bay_id := _bay_for_drone(id)
	if bay_id.is_empty() or not _bay_available(bay_id, allocation) or not _drones[id].disabled or _being_retrieved(id):
		return actions
	if not _retriever_for(id, allocation).is_empty():
		actions.append("retrieve")
	if _can_reserve_production(_bays[bay_id]):
		actions.append("abandon")
	return actions

# Slots may be vacant, assigned or reserved by one construction job.
static func slot_target(bay_id: String, slot: int) -> String:
	return "%s:slot:%d" % [bay_id, slot]

func _can_reserve_production(bay: Dictionary) -> bool:
	# Every queued job must have an issuable serial at completion.
	return int(bay.next_serial) < COUNTER_LIMIT - bay.production.size()

func _slot_reserved(bay: Dictionary, slot: int) -> bool:
	for job in bay.production:
		if job.slot == slot:
			return true
	return false

# Explicit construction authorization for an observed, genuinely vacant slot.
# Canonical target keys, power and queue capacity are revalidated at dispatch.
func request_build(target: String, allocation: Dictionary) -> bool:
	var parts := target.split(":")
	if parts.size() != 3 or parts[0] not in BAY_IDS or parts[1] != "slot" or not parts[2].is_valid_int():
		return false
	var bay_id: String = parts[0]
	var slot := int(parts[2])
	if slot < 0 or slot >= SLOT_COUNT or target != slot_target(bay_id, slot) or not _bay_available(bay_id, allocation):
		return false
	var bay: Dictionary = _bays[bay_id]
	if bay.slots[slot] != "" or _slot_reserved(bay, slot) or not _can_reserve_production(bay):
		return false
	bay.production.append({"slot": slot, "remaining": PRODUCTION_SECONDS})
	_invalidate_bay_work()
	return true

# Scenario-only permanent loss of an already stranded, unreserved unit.
# Unlike abandonment, this leaves a known vacancy without authorizing work.
func lose_disabled_drone_for_scenario(id: String) -> bool:
	var bay_id := _bay_for_drone(id)
	if bay_id.is_empty() or not _drones[id].disabled or _being_retrieved(id):
		return false
	var bay: Dictionary = _bays[bay_id]
	bay.slots[bay.slots.find(id)] = ""
	_drones.erase(id)
	_invalidate_bay_work()
	return true

# Explicit irreversible abandonment atomically removes the unit and reserves
# its slot for replacement; the operator need not issue BUILD afterwards.
func abandon_drone(id: String, confirmed: bool, allocation: Dictionary) -> bool:
	if not confirmed or not _drones.has(id) or not _drones[id].disabled or _being_retrieved(id):
		return false
	var bay_id := _bay_for_drone(id)
	if bay_id.is_empty() or not _bay_available(bay_id, allocation):
		return false
	var bay: Dictionary = _bays[bay_id]
	if not _can_reserve_production(bay):
		return false
	var slot: int = bay.slots.find(id)
	bay.slots[slot] = ""
	_drones.erase(id)
	bay.production.append({"slot": slot, "remaining": PRODUCTION_SECONDS})
	_invalidate_bay_work()
	return true

func _advance_retrievals() -> void:
	if _retrievals.is_empty():
		return
	for id in _bays[REPAIR_BAY].slots:
		if not _retrievals.has(id):
			continue
		var job: Dictionary = _retrievals[id]
		_drones[id].endurance -= 1
		job.remaining -= 1
		if job.remaining == 0:
			var recovered: Dictionary = _drones[job.target]
			recovered.disabled = false
			recovered.repair_remaining = DOCK_REPAIR_SECONDS
			_retrievals.erase(id)
			_invalidate_bay_work()

# Only bounded active fleet work is visited. Physical work and report receipt
# are separate; an outage cannot erase completed work or repeat a repair.
func _advance_missions(now: int, acquire: Callable, complete_repair: Callable, extract_emergency: Callable) -> Array:
	var inspected: Array = []
	if _missions.is_empty():
		return inspected
	for bay_id in BAY_IDS:
		for id in _bays[bay_id].slots:
			if not _missions.has(id):
				continue
			var mission: Dictionary = _missions[id]
			var drone: Dictionary = _drones[id]
			drone.endurance -= 1
			mission.remaining -= 1
			if mission.get("emergency", false) and mission.remaining == mission_duration(mission) - emergency_pickup_at(mission):
				var extracted: bool = extract_emergency.call(mission.target, {"order": mission.order, "drone": id, "supply_source": mission.supply_source}) == true
				assert(extracted, "Authorized emergency material pickup failed")
			if mission.kind != COLLECT_SCRAP and mission.remaining == mission_return_seconds(mission):
				var success := false
				if mission.kind == INSPECT:
					success = _rota.acquire_target(mission.target, now, acquire)
					inspected.append(mission.target)
				else:
					success = complete_repair.call(mission.target, now) == true
				# A delivery is not a field repair. Its physical handoff is
				# recorded by the station material order and local dock.
				if not mission.get("delivery", false):
					_pending_services.append({"order": mission.order, "kind": mission.kind, "target": mission.target,
						"drone": id, "completed_at": now, "success": success})
			if mission.remaining == 0:
				_missions.erase(id)
				_invalidate_bay_work()
	return inspected

func _deliver_services(inspection_reporting: bool, repair_reporting: bool, deliver_service: Callable) -> void:
	if _pending_services.is_empty():
		return
	var retained: Array[Dictionary] = []
	# An unavailable or rejecting bay does not block the other bay's receipts.
	for report in _pending_services:
		var reporting := inspection_reporting if report.kind == INSPECT else repair_reporting
		if reporting and deliver_service.call(report.duplicate()) == true:
			continue
		retained.append(report)
		if report.kind == INSPECT:
			inspection_reporting = false
		else:
			repair_reporting = false
	_pending_services = retained

# Advance exactly one authorized station second with the supply for that
# interval. Validate all required values before any mutation. Additional
# entries in a station-wide allocation are deliberately ignored.
func advance_interval(allocation: Dictionary, now: int = 0, acquire: Callable = Callable(), deliver: Callable = Callable(), complete_repair: Callable = Callable(), deliver_service: Callable = Callable(), active_targets: Variant = null, extract_emergency: Callable = Callable()) -> bool:
	if _rota.has_targets() and (now <= _roster_start or not acquire.is_valid() or not deliver.is_valid()):
		return false
	if not _missions.is_empty() or not _pending_services.is_empty():
		if now <= _roster_start or not deliver_service.is_valid():
			return false
		for mission in _missions.values():
			if now != int(mission.started_at) + mission_duration(mission) - int(mission.remaining) + 1 or (mission.kind == REPAIR and not complete_repair.is_valid()) or (mission.get("emergency", false) and not extract_emergency.is_valid()):
				return false
	for job in _retrievals.values():
		if now != int(job.started_at) + RETRIEVAL_SECONDS - int(job.remaining) + 1:
			return false
	var inspection_kw := _bay_demand(INSPECTION_BAY)
	var repair_kw := _bay_demand(REPAIR_BAY)
	if not _valid_allocation(allocation.get(INSPECTION_BAY), inspection_kw) or not _valid_allocation(allocation.get(REPAIR_BAY), repair_kw) or not _valid_allocation(allocation.get(MATERIAL_PICKUP), BASE_KW):
		return false
	var inspection: Dictionary = _bays[INSPECTION_BAY]
	var inspection_powered := float(allocation[INSPECTION_BAY]) + SUPPLY_EPS >= inspection_kw
	var reporting: bool = inspection_powered and inspection.condition != INOPERATIVE
	var repair_powered := float(allocation[REPAIR_BAY]) + SUPPLY_EPS >= repair_kw
	var repair_reporting: bool = repair_powered and _bays[REPAIR_BAY].condition != INOPERATIVE
	# Dock work precedes the abstract return boundary, so newly returning
	# drones cannot charge retroactively. A restored bay cannot dispatch
	# using capabilities that were absent at interval start.
	if inspection_powered:
		_advance_powered_bay(INSPECTION_BAY)
	if repair_powered:
		_advance_powered_bay(REPAIR_BAY)
	var inspected := _advance_missions(now, acquire, complete_repair, extract_emergency)
	_advance_retrievals()
	if _rota.has_targets():
		var contributors := 0
		for id in inspection.slots:
			if id.is_empty():
				continue
			var drone: Dictionary = _drones[id]
			if drone.routine:
				contributors += 1
				drone.endurance -= 1
				if drone.endurance == 0:
					drone.routine = false
					_invalidate_bay_work()
		if active_targets != null:
			for mission in _missions.values():
				if mission.kind != COLLECT_SCRAP and mission.remaining >= mission_return_seconds(mission) and mission.target not in inspected:
					inspected.append(mission.target)
		_rota.advance_interval(contributors, now, reporting, acquire, deliver, inspected, active_targets)
		if reporting and _rota.can_dispatch():
			for id in inspection.slots:
				if not _docked(id):
					continue
				var drone: Dictionary = _drones[id]
				if drone.endurance == ENDURANCE_SECONDS and drone.repair_remaining == 0:
					drone.routine = true
					_invalidate_bay_work()
	_deliver_services(reporting, repair_reporting, deliver_service)
	return true

func _advance_powered_bay(bay_id: String) -> void:
	if not _work_summary(bay_id).active:
		return
	var bay: Dictionary = _bays[bay_id]
	if bay.condition == INOPERATIVE:
		bay.recovery_remaining -= 1
		if bay.recovery_remaining == 0:
			bay.condition = MINIMUM
			_invalidate_bay_work()
		# Newly restored capability cannot do dock work in the elapsed interval.
		return
	var charge_slots := _dock_limit(bay)
	var repair_slots := charge_slots
	for id in bay.slots:
		if not _docked(id):
			continue
		var drone: Dictionary = _drones[id]
		# Independent operations; neither borrows the other's capacity.
		if charge_slots > 0 and drone.endurance < ENDURANCE_SECONDS:
			drone.endurance = mini(ENDURANCE_SECONDS, drone.endurance + CHARGE_PER_SECOND)
			charge_slots -= 1
			if drone.endurance == ENDURANCE_SECONDS:
				_invalidate_bay_work()
		if repair_slots > 0 and drone.repair_remaining > 0:
			drone.repair_remaining -= 1
			repair_slots -= 1
			if drone.repair_remaining == 0:
				_invalidate_bay_work()
	# One construction at a time per bay, independently of dock operations.
	# The new unit cannot charge until the following authorized interval.
	if not bay.production.is_empty():
		var job: Dictionary = bay.production[0]
		job.remaining -= 1
		if job.remaining == 0:
			var new_id := _initial_id(bay_id, int(bay.next_serial) - 1)
			bay.next_serial += 1
			bay.slots[job.slot] = new_id
			_drones[new_id] = {"endurance": 0, "repair_remaining": 0, "routine": false, "disabled": false}
			bay.production.pop_front()
			_invalidate_bay_work()

# Pure physical queries for integration and tests. These are NOT operator
# observations; later reporting must gate them on actual observation paths.
func drone_docked_state(id: String) -> String:
	var drone: Dictionary = _drones.get(id, {})
	if drone.is_empty():
		return ""
	if drone.disabled:
		return "RETRIEVING" if _being_retrieved(id) else "DISABLED"
	if _retrievals.has(id):
		return "RETRIEVAL"
	if _missions.has(id):
		var mission: Dictionary = _missions[id]
		var remaining: int = mission.remaining
		var return_seconds := mission_return_seconds(mission)
		return "DISPATCH" if remaining > SERVICE_SECONDS + return_seconds else ("WORK" if remaining > return_seconds else "RETURNING")
	if drone.routine:
		return "ROUTINE"
	if drone.repair_remaining > 0:
		return "BAY_REPAIR"
	if _holds_cargo(id):
		return "RETURN CARGO"
	return "READY" if drone.endurance == ENDURANCE_SECONDS else "TURNAROUND"

func material_pickup_available(delivered_kw: float) -> bool:
	return _material_pickup_operational and is_finite(delivered_kw) and delivered_kw + SUPPLY_EPS >= BASE_KW

# Physical, read-only capacity; not a telemetry assertion.
func routine_capacity() -> int:
	var count := 0
	for id in _bays[INSPECTION_BAY].slots:
		if not id.is_empty():
			count += int(_drones[id].routine)
	return count

func received_inspections(now: int, active_targets: Variant = null) -> Array[Dictionary]:
	return _rota.received_readings(now, active_targets)

# Explicit scenario inputs, not operator commands or random degradation.
# Dock-only damage is separate from the explicit stranding fixture.
func damage_docked_drone_for_scenario(id: String) -> bool:
	var drone: Dictionary = _drones.get(id, {})
	if drone.is_empty() or not _docked(id) or drone.repair_remaining > 0:
		return false
	drone.repair_remaining = DOCK_REPAIR_SECONDS
	_invalidate_bay_work()
	return true

func damage_bay_for_scenario(id: String) -> bool:
	var bay: Dictionary = _bays.get(id, {})
	if bay.is_empty() or bay.condition == INOPERATIVE:
		return false
	bay.condition = INOPERATIVE
	bay.recovery_remaining = MINIMUM_RECOVERY_SECONDS
	_invalidate_bay_work()
	return true

func set_material_pickup_operational_for_scenario(operational: bool) -> void:
	_material_pickup_operational = operational

# Detached projection, requested only for the visible instrument or a
# command boundary. No hidden fleet state, live countdown, or guessed
# historical charge is exposed through a failed reporting path.
func service_readings(allocation: Dictionary, now: int, active_targets: Variant = null) -> Dictionary:
	var bays := {}
	var repair_reporting := _bay_available(REPAIR_BAY, allocation)
	for bay_id in BAY_IDS:
		var bay: Dictionary = _bays[bay_id]
		var available := _bay_available(bay_id, allocation)
		var reading := {"available": available, "requested_kw": _bay_demand(bay_id),
			"delivered_kw": float(allocation.get(bay_id, 0.0))}
		bays[bay_id] = reading
		if not available:
			continue
		var slots: Array[Dictionary] = []
		var docked_count := 0
		var chargers := _dock_limit(bay)
		var repairs := chargers
		for index in range(SLOT_COUNT):
			var id: String = bay.slots[index]
			# Assigned capacity is distinct from observed physical occupancy.
			var row := {"slot": index, "id": id, "docked": _docked(id)}
			if id.is_empty():
				row["state"] = "VACANT"
				row["actions"] = ["build"] if _can_reserve_production(bay) else []
				for queue_index in range(bay.production.size()):
					var job: Dictionary = bay.production[queue_index]
					if job.slot == index:
						row["state"] = "BUILDING" if queue_index == 0 else "QUEUED"
						row["actions"] = []
						row["remaining"] = job.remaining
						row["queue_position"] = queue_index + 1
						break
				slots.append(row)
				continue
			var drone: Dictionary = _drones[id]
			var status := drone_docked_state(id)
			row["state"] = status
			row["actions"] = recovery_actions(id, allocation) if drone.disabled else []
			if not drone.disabled:
				row["endurance"] = drone.endurance
			if row.docked:
				docked_count += 1
				if drone.endurance < ENDURANCE_SECONDS and chargers > 0:
					row["charge_remaining"] = ceili(float(ENDURANCE_SECONDS - drone.endurance) / CHARGE_PER_SECOND)
					chargers -= 1
					if status == "TURNAROUND":
						row.state = "CHARGING"
				elif status == "TURNAROUND":
					row.state = "WAIT CHARGE"
				if drone.repair_remaining > 0 and repairs > 0:
					row["repair_remaining"] = drone.repair_remaining
					repairs -= 1
			elif drone.routine:
				row["remaining"] = drone.endurance
			elif _missions.has(id):
				var mission: Dictionary = _missions[id]
				row["target"] = mission.target
				row["operation"] = "DELIVERY" if mission.get("delivery", false) else mission.kind
				row["remaining"] = mission.remaining
				row.merge(mission_phase_reading(mission), true)
				row["supply_source"] = mission.get("supply_source", SOURCE_ORDINARY)
				if mission.remaining > mission_return_seconds(mission):
					row["work_remaining"] = int(mission.remaining) - mission_return_seconds(mission)
			elif _retrievals.has(id):
				var retrieval: Dictionary = _retrievals[id]
				row["target"] = retrieval.target
				row["remaining"] = retrieval.remaining
			elif status == "RETRIEVING" and repair_reporting:
				for performer in _retrievals:
					if _retrievals[performer].target == id:
						row["performer"] = performer
						row["remaining"] = _retrievals[performer].remaining
						break
			slots.append(row)
		reading["condition"] = bay.condition
		reading["slots"] = slots
		reading["capacity"] = SLOT_COUNT
		reading["dock_limit"] = _dock_limit(bay)
		reading["assigned"] = SLOT_COUNT - bay.slots.count("")
		reading["docked"] = docked_count
		reading["production_count"] = bay.production.size()
	var schedule := {"available": bays[INSPECTION_BAY].available}
	if schedule.available:
		schedule["configured"] = _rota.has_targets()
		schedule["routine"] = routine_capacity()
		var inspections := received_inspections(now, active_targets)
		var overdue := 0
		var active_count := 0
		for record in inspections:
			if active_targets != null and record.target not in active_targets:
				continue
			active_count += 1
			if record.overdue_seconds > 0:
				overdue += 1
		schedule["targets"] = active_count
		schedule["overdue"] = overdue
	return {"bays": bays, "schedule": schedule, "material": material_reading(float(allocation.get(MATERIAL_PICKUP, 0.0)))}

# Narrow observed overview. Do not construct slot/task/roster dictionaries
# or scan the equipment catalogue for this schematic.
func traffic_readings(allocation: Dictionary) -> Dictionary:
	var bays := {}
	var travel: Array[Dictionary] = []
	var repair_reporting := _bay_available(REPAIR_BAY, allocation)
	var next_return := -1
	for bay_id in BAY_IDS:
		var available := _bay_available(bay_id, allocation)
		var reading := {"available": available}
		bays[bay_id] = reading
		if not available:
			continue
		var away := 0
		var due_back := 0
		var docked := 0
		for slot in range(SLOT_COUNT):
			var id: String = _bays[bay_id].slots[slot]
			if id.is_empty():
				continue
			if _docked(id):
				docked += 1
				continue
			away += 1
			var drone: Dictionary = _drones[id]
			var remaining := -1
			if drone.routine:
				remaining = drone.endurance
			elif _missions.has(id):
				var mission: Dictionary = _missions[id]
				remaining = mission.remaining
				# Inspection origin is not retained; do not imply a bay
				# departure or return for a retasked routine inspection.
				if bay_id == REPAIR_BAY:
					var leg := mission_traffic_leg(mission)
					if not leg.is_empty():
						leg["slot"] = slot
						leg["drone"] = id
						leg["target"] = mission.target
						travel.append(leg)
			elif _retrievals.has(id):
				remaining = _retrievals[id].remaining
				_append_travel(travel, slot, remaining, true)
			elif repair_reporting and drone.disabled:
				for job in _retrievals.values():
					if job.target == id:
						remaining = job.remaining
						break
			if remaining > 0:
				due_back += 1
				next_return = remaining if next_return < 0 else mini(next_return, remaining)
		reading["away"] = away
		reading["due_back"] = due_back
		reading["docked"] = docked
	# Earliest *known* return, not a guarantee about an unobserved bay.
	return {"bays": bays, "travel": travel, "next_return": next_return}

# The facility schematic is symbolic, not a geographical map. Emergency
# return guideways represent source-facing legs through the service network,
# never an additional bay stop. Only actual timed legs produce moving glyphs.
static func mission_traffic_leg(mission: Dictionary) -> Dictionary:
	var remaining: int = mission.remaining
	var elapsed := mission_duration(mission) - remaining
	var pickup := emergency_pickup_at(mission) if mission.get("emergency", false) else 0
	var handoff := delivery_handoff_seconds(mission)
	var source: String = mission.get("supply_source", SOURCE_ORDINARY)
	var route := ""
	var progress := 0.0
	var requires_failed_return := false
	if remaining <= 0:
		return {}
	if remaining <= RETURN_SECONDS:
		route = "DEPOT_RETURN" if pickup > 0 and not mission.has("delivery_route") else "RETURN"
		if route == "DEPOT_RETURN" and source == SOURCE_RACK:
			route = "RACK_RETURN"
		progress = float(RETURN_SECONDS - remaining) / RETURN_SECONDS
	elif pickup > 0 and elapsed < DISPATCH_SECONDS:
		route = "DEPOT_OUT" if source == SOURCE_DEPOT else "RACK_OUT"
		progress = float(elapsed) / DISPATCH_SECONDS
	elif elapsed >= pickup and elapsed < handoff - SERVICE_SECONDS:
		route = "OUT" if pickup == 0 else ("DEPOT_RETURN" if source == SOURCE_DEPOT else "RACK_RETURN")
		progress = float(elapsed - pickup) / DISPATCH_SECONDS
	elif mission.get("delivery_route") == DELIVERY_ROUTE_SCRAP or mission.get("scrap_return", false) or mission.kind == COLLECT_SCRAP:
		if remaining <= SCRAP_RETURN_SECONDS and remaining > RETURN_SECONDS + SERVICE_SECONDS:
			route = "SCRAP"
			progress = float(SCRAP_RETURN_SECONDS - remaining) / DISPATCH_SECONDS
	elif pickup > 0 and not mission.has("delivery_route") and elapsed >= handoff and remaining > RETURN_SECONDS + SERVICE_SECONDS:
		# A candidate leg only: station must confirm actual failed cargo.
		requires_failed_return = true
		route = "DEPOT_OUT" if source == SOURCE_DEPOT else "RACK_OUT"
		progress = float(RACK_RETURN_SECONDS - remaining) / DISPATCH_SECONDS
	if route.is_empty():
		return {}
	return {"route": route, "progress": clampf(progress, 0.0, 1.0), "recovery": false, "requires_failed_return": requires_failed_return}

# Retrieval uses the same provisional 30/10/30 presentation split as repair.
# Its authoritative completion remains the existing single 70-second timer.
static func _append_travel(travel: Array[Dictionary], slot: int, remaining: int, recovery: bool) -> void:
	var duration := RETRIEVAL_SECONDS if recovery else MISSION_SECONDS
	var elapsed := duration - remaining
	if elapsed < DISPATCH_SECONDS:
		travel.append({"slot": slot, "route": "OUT", "progress": float(elapsed) / DISPATCH_SECONDS, "recovery": false})
	elif remaining <= RETURN_SECONDS:
		travel.append({"slot": slot, "route": "RETURN", "progress": float(RETURN_SECONDS - remaining) / RETURN_SECONDS, "recovery": recovery})

# Dedicated material instrument needs no fleet or schedule projection.
func material_reading(material_kw: float) -> Dictionary:
	var material_powered := is_finite(material_kw) and material_kw + SUPPLY_EPS >= BASE_KW
	var material := {"available": material_powered, "delivered_kw": material_kw, "requested_kw": BASE_KW}
	if material_powered:
		material["operational"] = _material_pickup_operational
	return material

func export_state() -> Dictionary:
	return {"bays": _bays.duplicate(true), "drones": _drones.duplicate(true),
		"material_pickup_operational": _material_pickup_operational, "rota": _rota.export_state(),
		"missions": _missions.duplicate(true), "pending_services": _pending_services.duplicate(true), "next_order": _next_order, "retrievals": _retrievals.duplicate(true)}

static func _bounded_int(value: Variant, low: int, high: int) -> bool:
	return value is int and value >= low and value <= high

# Validate the complete current owner schema before replacing any live data.
# Slots contain a canonical live identity, a reserved vacancy, or a genuine
# unreserved vacancy. Serial counters prevent identity reuse.
func restore_state(snapshot: Dictionary, now: int = 0) -> bool:
	if snapshot.size() != 8 or not snapshot.get("retrievals") is Dictionary or not snapshot.get("missions") is Dictionary or not snapshot.get("pending_services") is Array or not _bounded_int(snapshot.get("next_order"), 1, COUNTER_LIMIT) or not snapshot.get("rota") is Dictionary or not snapshot.get("bays") is Dictionary or not snapshot.get("drones") is Dictionary or not snapshot.get("material_pickup_operational") is bool:
		return false
	var bays: Dictionary = snapshot.bays
	var drones: Dictionary = snapshot.drones
	if bays.size() != BAY_IDS.size() or drones.size() > SLOT_COUNT * BAY_IDS.size():
		return false
	var remaining_endurance := 0
	var seen := {}
	for bay_id in BAY_IDS:
		var bay: Variant = bays.get(bay_id)
		if not bay is Dictionary or bay.size() != 5 or not bay.get("slots") is Array or not bay.get("condition") is String or not _bounded_int(bay.get("next_serial"), SLOT_COUNT + 1, COUNTER_LIMIT) or not bay.get("production") is Array:
			return false
		if bay.condition not in [FULL, MINIMUM, INOPERATIVE] or not _bounded_int(bay.get("recovery_remaining"), 0, MINIMUM_RECOVERY_SECONDS):
			return false
		if (bay.condition == INOPERATIVE) != (bay.recovery_remaining > 0):
			return false
		if bay.slots.size() != SLOT_COUNT or bay.production.size() > SLOT_COUNT or bay.next_serial > COUNTER_LIMIT - bay.production.size():
			return false
		var reserved := {}
		for index in range(bay.production.size()):
			var job: Variant = bay.production[index]
			if not job is Dictionary or job.size() != 2 or not _bounded_int(job.get("slot"), 0, SLOT_COUNT - 1) or reserved.has(job.slot) or not _bounded_int(job.get("remaining"), 1, PRODUCTION_SECONDS):
				return false
			if bay.slots[job.slot] != "" or (index > 0 and job.remaining != PRODUCTION_SECONDS):
				return false
			reserved[job.slot] = true
		for slot in range(SLOT_COUNT):
			var id: Variant = bay.slots[slot]
			if not id is String:
				return false
			if id.is_empty():
				continue
			var prefix := "ID-" if bay_id == INSPECTION_BAY else "RD-"
			if not id.begins_with(prefix) or not id.substr(3).is_valid_int() or seen.has(id):
				return false
			var serial := int(id.substr(3))
			if serial < 1 or serial >= bay.next_serial or id != _initial_id(bay_id, serial - 1):
				return false
			seen[id] = true
			var drone: Variant = drones.get(id)
			if not drone is Dictionary or drone.size() != 4 or not drone.get("disabled") is bool or not drone.get("routine") is bool or not _bounded_int(drone.get("endurance"), 0, ENDURANCE_SECONDS) or not _bounded_int(drone.get("repair_remaining"), 0, DOCK_REPAIR_SECONDS):
				return false
			if drone.disabled and (drone.routine or drone.repair_remaining != 0):
				return false
			if drone.routine:
				if bay_id != INSPECTION_BAY or not _rota.has_targets() or drone.endurance == 0 or drone.repair_remaining != 0:
					return false
				remaining_endurance += int(drone.endurance)
	if seen.size() != drones.size() or not _valid_mission_state(snapshot, now) or not _valid_retrieval_state(snapshot, now):
		return false
	var candidate := Rota.new(_targets, _roster_start)
	if not candidate.restore_state(snapshot.rota, now, remaining_endurance):
		return false
	for report in snapshot.pending_services:
		if report.kind == INSPECT and report.success and not candidate.covers_acquisition(report.target, report.completed_at):
			return false
	for mission in snapshot.missions.values():
		if mission.kind == REPAIR and mission.remaining > mission_return_seconds(mission) and candidate.has_pending_for(mission.target):
			return false
	_rota = candidate
	_missions = snapshot.missions.duplicate(true)
	_retrievals = snapshot.retrievals.duplicate(true)
	_pending_services.assign(snapshot.pending_services.duplicate(true))
	_next_order = snapshot.next_order
	_bays = bays.duplicate(true)
	_drones = drones.duplicate(true)
	_material_pickup_operational = snapshot.material_pickup_operational
	_invalidate_bay_work()
	return true

func _valid_mission_state(snapshot: Dictionary, now: int) -> bool:
	if snapshot.missions.size() > 2 * SLOT_COUNT or snapshot.pending_services.size() > 2 * SLOT_COUNT:
		return false
	var orders := {}
	var work_windows := {}
	var collecting := false
	for id in snapshot.missions:
		var mission: Variant = snapshot.missions[id]
		if not snapshot.drones.has(id) or not mission is Dictionary or mission.size() != 5 + int(mission.has("emergency")) + int(mission.has("delivery")) + int(mission.has("supply_source")) + int(mission.has("scrap_return")) + int(mission.has("delivery_route")):
			return false
		if not mission.get("kind") is String or not mission.get("target") is String:
			return false
		if mission.kind == COLLECT_SCRAP:
			if mission.target != SCRAP_DOCK or mission.size() != 5:
				return false
		elif not _supports_service(mission.kind, mission.target):
			return false
		if mission.has("scrap_return") != (mission.kind == REPAIR and mission.target in _scrap_return_targets) or (mission.has("scrap_return") and mission.scrap_return != true):
			return false
		if mission.has("delivery") and (not mission.delivery is bool or not mission.delivery or mission.kind != REPAIR or mission.target != DELIVERY_TARGET):
			return false
		if mission.has("emergency") and (not mission.emergency is bool or not mission.emergency or not mission.get("delivery", false) or mission.get("supply_source") not in [SOURCE_RACK, SOURCE_DEPOT]):
			return false
		if mission.has("supply_source") != mission.has("emergency"):
			return false
		if mission.has("delivery_route") and (not mission.get("delivery", false) or mission.delivery_route not in [DELIVERY_ROUTE_SCRAP, DELIVERY_ROUTE_DIRECT]):
			return false
		var duration := mission_duration(mission)
		var bay_id := INSPECTION_BAY if mission.kind == INSPECT else REPAIR_BAY
		if id not in snapshot.bays[bay_id].slots:
			return false
		if not _bounded_int(mission.get("order"), 1, snapshot.next_order - 1) or orders.has(mission.order) or not _bounded_int(mission.get("remaining"), 1, duration):
			return false
		if not _bounded_int(mission.get("started_at"), _roster_start, now) or now - mission.started_at != duration - mission.remaining:
			return false
		var drone: Dictionary = snapshot.drones[id]
		if drone.disabled or drone.routine or drone.repair_remaining != 0 or drone.endurance < mission.remaining or drone.endurance + duration - mission.remaining > ENDURANCE_SECONDS:
			return false
		if mission.get("delivery", false):
			if drone.endurance + duration - mission.remaining < delivery_handoff_seconds(mission) + DELIVERY_SCRAP_RETURN_SECONDS:
				return false
			if mission.has("delivery_route") and now < mission_work_end(mission) + DELIVERY_WAIT_SECONDS:
				return false
		if mission.kind == COLLECT_SCRAP:
			if collecting:
				return false
			collecting = true
			orders[mission.order] = id
			continue
		# A target is exclusive during dispatch/work, not during return.
		# Validate non-overlapping work windows even for returning missions.
		var work_end := mission_work_end(mission)
		var windows: Array = work_windows.get(mission.target, [])
		for window in windows:
			if mission.started_at < window[1] and window[0] < work_end:
				return false
		windows.append([mission.started_at, work_end])
		work_windows[mission.target] = windows
		orders[mission.order] = id
	var reported := {}
	var report_drones := {}
	var previous := _roster_start
	for report in snapshot.pending_services:
		if not report is Dictionary or report.size() != 6 or not report.get("kind") is String or not report.get("target") is String or not _supports_service(report.kind, report.target) or not report.get("success") is bool:
			return false
		if not _bounded_int(report.get("order"), 1, snapshot.next_order - 1) or reported.has(report.order) or not _bounded_int(report.get("completed_at"), _roster_start + DISPATCH_SECONDS + SERVICE_SECONDS, now) or report.completed_at < previous:
			return false
		var bay_id := INSPECTION_BAY if report.kind == INSPECT else REPAIR_BAY
		if not report.get("drone") is String or not snapshot.drones.has(report.drone) or report.drone not in snapshot.bays[bay_id].slots or snapshot.drones[report.drone].disabled or report_drones.has(report.drone):
			return false
		if snapshot.missions.has(report.drone):
			var mission: Dictionary = snapshot.missions[report.drone]
			if mission.get("delivery", false) or mission.order != report.order or mission.kind != report.kind or mission.target != report.target or mission.remaining > mission_return_seconds(mission) or report.completed_at != mission_work_end(mission):
				return false
		elif orders.has(report.order) or now < report.completed_at + (SCRAP_RETURN_SECONDS if report.kind == REPAIR and report.target in _scrap_return_targets else RETURN_SECONDS):
			return false
		reported[report.order] = true
		report_drones[report.drone] = true
		previous = report.completed_at
	return true

func _valid_retrieval_state(snapshot: Dictionary, now: int) -> bool:
	if snapshot.retrievals.size() > SLOT_COUNT:
		return false
	var targets := {}
	var orders := {}
	for mission in snapshot.missions.values():
		orders[mission.order] = true
	for report in snapshot.pending_services:
		orders[report.order] = true
	for id in snapshot.retrievals:
		var job: Variant = snapshot.retrievals[id]
		if not snapshot.drones.has(id) or id not in snapshot.bays[REPAIR_BAY].slots or snapshot.missions.has(id) or not job is Dictionary or job.size() != 4:
			return false
		if not job.get("target") is String or not snapshot.drones.has(job.target) or not snapshot.drones[job.target].disabled or targets.has(job.target):
			return false
		if not _bounded_int(job.get("order"), 1, snapshot.next_order - 1) or orders.has(job.order) or not _bounded_int(job.get("remaining"), 1, RETRIEVAL_SECONDS):
			return false
		if not _bounded_int(job.get("started_at"), _roster_start, now) or now - job.started_at != RETRIEVAL_SECONDS - job.remaining:
			return false
		var drone: Dictionary = snapshot.drones[id]
		if drone.disabled or drone.routine or drone.repair_remaining != 0 or drone.endurance < job.remaining or drone.endurance + RETRIEVAL_SECONDS - job.remaining > ENDURANCE_SECONDS:
			return false
		targets[job.target] = true
		orders[job.order] = true
	return true
