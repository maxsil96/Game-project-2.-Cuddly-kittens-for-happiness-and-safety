extends RefCounted
## Equipment fixture owns the fault, physical completion and received reports.
const Logistics = preload("res://simulation/logistics/logistics_system.gd")
const DemandOracle = preload("res://tests/logistics_owner_checks.gd")

class ServiceFixture extends RefCounted:
	var eligible := true
	var allow_repair := true
	var accepts_reports := true
	var broken := true
	var acquisitions: Array[Dictionary] = []
	var inspections: Array[Dictionary] = []
	var repairs: Array[Dictionary] = []
	var results: Array[Dictionary] = []

	func can_service(_kind: String, _target: String, _now: int) -> bool:
		return eligible

	func acquire(target: String, now: int) -> String:
		acquisitions.append({"target": target, "at": now})
		return "OBSERVED"

	func deliver(report: Dictionary) -> bool:
		inspections.append(report)
		return true

	func repair(target: String, now: int) -> bool:
		repairs.append({"target": target, "at": now})
		if not allow_repair or not broken:
			return false
		broken = false
		return true

	func deliver_result(report: Dictionary) -> bool:
		if not accepts_reports:
			return false
		results.append(report)
		return true

static func _supply(owner: Logistics, inspection: bool = true, repair: bool = true) -> Dictionary:
	var allocation := DemandOracle.reference_supply(owner)
	if not inspection:
		allocation[Logistics.INSPECTION_BAY] = 0.0
	if not repair:
		allocation[Logistics.REPAIR_BAY] = 0.0
	return allocation

static func _step(owner: Logistics, fixture: ServiceFixture, first: int, last: int, inspection: bool = true, repair: bool = true) -> bool:
	for now in range(first, last + 1):
		if not DemandOracle.requests_match_reference(owner) or not owner.advance_interval(_supply(owner, inspection, repair), now, fixture.acquire, fixture.deliver, fixture.repair, fixture.deliver_result) or not DemandOracle.requests_match_reference(owner):
			return false
	return true

static func run(check: Callable) -> void:
	_check_unreported_handoff(check)
	var owner := Logistics.new(["A", "B"], 0, ["C"])
	var fixture := ServiceFixture.new()
	var initial := owner.export_state()
	check.call(owner.service_availability(Logistics.INSPECT, "A", 0, _supply(owner), fixture.can_service) == {"available": true, "reason": ""}, "Service preview reports ready without assigning")
	check.call(owner.service_availability("UNKNOWN", "A", 0, _supply(owner), fixture.can_service).reason == "UNSUPPORTED OPERATION OR TARGET", "Service preview rejects unknown operation")
	check.call(owner.service_availability(Logistics.INSPECT, "A", -1, _supply(owner), fixture.can_service).reason == "SERVICE NOT INITIALIZED", "Service preview rejects pre-roster dispatch")
	check.call(owner.service_availability(Logistics.REPAIR, "A", 0, _supply(owner), fixture.can_service).reason == "UNSUPPORTED OPERATION OR TARGET", "Service preview rejects unsupported target")
	check.call(owner.service_availability(Logistics.INSPECT, "A", 0, _supply(owner, false), fixture.can_service) == {"available": false, "reason": "BAY UNAVAILABLE"}, "Service preview hides capacity when bay unavailable")
	check.call(owner.export_state() == initial, "Service availability queries do not mutate owner")
	check.call(owner.request_service("UNKNOWN", "A", 0, _supply(owner), fixture.can_service).is_empty(), "Service rejects unknown operation")
	check.call(owner.request_service(Logistics.REPAIR, "A", 0, _supply(owner), fixture.can_service).is_empty(), "Service rejects unsupported target")
	check.call(owner.request_service(Logistics.INSPECT, "A", 0, _supply(owner, false), fixture.can_service).is_empty(), "Service rejects unpowered dispatch")
	fixture.eligible = false
	check.call(owner.service_availability(Logistics.INSPECT, "A", 0, _supply(owner), fixture.can_service) == {"available": false, "reason": "EQUIPMENT NOT AUTHORIZED"}, "Service preview shares owner authorization")
	check.call(owner.request_service(Logistics.INSPECT, "A", 0, _supply(owner), fixture.can_service).is_empty() and owner.export_state() == initial, "Service rejected requests are atomic")
	fixture.eligible = true
	var seeded := initial.duplicate(true)
	for id in seeded.bays[Logistics.INSPECTION_BAY].slots:
		seeded.drones[id].routine = true
		seeded.drones[id].endurance = 600
	check.call(owner.restore_state(seeded, 0), "Service routine reassignment fixture")
	var request := owner.request_service(Logistics.INSPECT, "A", 0, _supply(owner), fixture.can_service)
	check.call(request == {"order": 1, "drone": "ID-01"} and owner.routine_capacity() == 5, "Service targeted inspection consumes one routine contributor")
	check.call(owner.drone_docked_state("ID-01") == "DISPATCH" and owner.requests()[0].requested_kw == 4.0, "Service dispatch excludes charge")
	check.call(owner.traffic_readings(_supply(owner)).travel.is_empty(), "Service overview does not invent a departure for retasked inspection")
	var before := owner.export_state()
	check.call(owner.service_availability(Logistics.INSPECT, "A", 0, _supply(owner), fixture.can_service).reason == "TARGET ALREADY ASSIGNED" and owner.export_state() == before, "Service preview reports existing assignment without mutation")
	check.call(owner.request_service(Logistics.INSPECT, "A", 0, _supply(owner), fixture.can_service).is_empty() and owner.export_state() == before, "Service rejects duplicate target reservation")
	check.call(not owner.damage_docked_drone_for_scenario("ID-01"), "Service deployed unit is not docked")
	check.call(not owner.advance_interval(_supply(owner), 2, fixture.acquire, fixture.deliver, fixture.repair, fixture.deliver_result) and owner.export_state() == before, "Service rejects skipped active interval")
	check.call(_step(owner, fixture, 1, 29, false) and owner.drone_docked_state("ID-01") == "DISPATCH" and fixture.acquisitions.is_empty(), "Service outbound boundary")
	check.call(_step(owner, fixture, 30, 30, false) and owner.drone_docked_state("ID-01") == "WORK", "Service work starts after 30 seconds")
	check.call(_step(owner, fixture, 31, 39, false) and fixture.acquisitions.is_empty(), "Service no early inspection")
	var snapshot := owner.export_state()
	var restored := Logistics.new(["A", "B"], 0, ["C"])
	check.call(restored.restore_state(snapshot, 39) and restored.export_state() == snapshot, "Service in-work snapshot")
	var corrupt := snapshot.duplicate(true)
	corrupt.missions["ID-01"].remaining = 30
	check.call(not restored.restore_state(corrupt, 39) and restored.export_state() == snapshot, "Service invalid phase time rejected")
	corrupt = snapshot.duplicate(true)
	corrupt.drones["ID-01"].routine = true
	check.call(not restored.restore_state(corrupt, 39) and restored.export_state() == snapshot, "Service cannot double count routine and explicit duty")
	corrupt = snapshot.duplicate(true)
	corrupt.drones["ID-01"].endurance = 1
	check.call(not restored.restore_state(corrupt, 39) and restored.export_state() == snapshot, "Service rejects insufficient remaining endurance")
	var restored_fixture := ServiceFixture.new()
	check.call(_step(owner, fixture, 40, 40, false) and _step(restored, restored_fixture, 40, 40, false), "Service work completes autonomously during outage")
	check.call(owner.export_state() == restored.export_state() and fixture.acquisitions == restored_fixture.acquisitions, "Service restored work completes once")
	check.call(owner.drone_docked_state("ID-01") == "RETURNING" and fixture.acquisitions == [{"target": "A", "at": 40}], "Service acquisition occurs at work boundary")
	check.call(owner.received_inspections(40)[0].last.is_empty() and fixture.results.is_empty(), "Service inspection and outcome not received during outage")
	snapshot = owner.export_state()
	check.call(snapshot.pending_services.size() == 1 and snapshot.rota.pending.size() == 1 and restored.restore_state(snapshot, 40), "Service pending evidence and returning mission restore")
	corrupt = snapshot.duplicate(true)
	corrupt.pending_services[0].completed_at = 39
	check.call(not restored.restore_state(corrupt, 40) and restored.export_state() == snapshot, "Service rejects mismatched completion report")
	corrupt = snapshot.duplicate(true)
	corrupt.rota.pending.clear()
	check.call(not restored.restore_state(corrupt, 40) and restored.export_state() == snapshot, "Service rejects successful inspection outcome without evidence")
	check.call(_step(owner, fixture, 41, 69, false) and owner.drone_docked_state("ID-01") == "RETURNING", "Service returning drone remains committed")
	# At t=70 the routine cursor also attempts A, but the explicit finding
	# has already been acquired at t=40; these are distinct observations.
	check.call(_step(owner, fixture, 70, 70, false) and owner.drone_docked_state("ID-01") == "TURNAROUND", "Service full mission occupies 70 seconds")
	check.call(owner.export_state().drones["ID-01"].endurance == 530 and owner.requests()[0].requested_kw == 6.0, "Service mission energy and next charger request")
	check.call(_step(owner, fixture, 71, 71, true), "Service report restoration and charging")
	check.call(owner.export_state().drones["ID-01"].endurance == 535 and fixture.results.size() == 1, "Service return does not charge retroactively")
	check.call(fixture.results[0].completed_at == 40 and fixture.results[0].success and fixture.inspections[0].acquired_at == 40, "Service receipt preserves original work and acquisition times")
	check.call(_step(owner, fixture, 72, 84, true) and owner.routine_capacity() == 6, "Service replenished inspection drone rejoins rota")

	# Repair mission needs no inspection roster. Owner applies repair only at
	# the physical completion boundary, independently from report delivery.
	owner = Logistics.new([], 0, ["C", "D"])
	fixture = ServiceFixture.new()
	request = owner.request_service(Logistics.REPAIR, "C", 0, _supply(owner), fixture.can_service)
	check.call(request == {"order": 1, "drone": "RD-01"} and owner.requests()[1].requested_kw == 12.0, "Service repair dispatch with adequate partial charge")
	var bay: Dictionary = owner.service_readings(_supply(owner), 0).bays[Logistics.REPAIR_BAY]
	check.call(bay.docked == 5 and bay.assigned == 6 and not bay.slots[0].docked and bay.slots[0].state == "DISPATCH", "Service repair outbound occupancy")
	var traffic := owner.traffic_readings(_supply(owner))
	check.call(traffic.travel == [{"slot": 0, "route": "OUT", "progress": 0.0, "recovery": false, "requires_failed_return": false, "drone": "RD-01", "target": "C"}], "Service repair observed outbound travel")
	check.call(_step(owner, fixture, 1, 39, true, false) and fixture.broken and fixture.repairs.is_empty(), "Service repair cannot complete early")
	bay = owner.service_readings(_supply(owner), 39).bays[Logistics.REPAIR_BAY]
	check.call(not bay.slots[0].docked and bay.slots[0].state == "WORK", "Service repair working occupancy")
	check.call(owner.traffic_readings(_supply(owner)).travel.is_empty(), "Service repair work is off map")
	check.call(_step(owner, fixture, 40, 40, true, false) and not fixture.broken and fixture.repairs == [{"target": "C", "at": 40}], "Service actual repair completes during bay outage")
	check.call(fixture.results.is_empty(), "Service hidden repair outcome while bay offline")
	bay = owner.service_readings(_supply(owner), 40).bays[Logistics.REPAIR_BAY]
	check.call(not bay.slots[0].docked and bay.slots[0].state == "RETURNING", "Service repair returning occupancy")
	traffic = owner.traffic_readings(_supply(owner))
	check.call(traffic.travel == [{"slot": 0, "route": "RETURN", "progress": 0.0, "recovery": false, "requires_failed_return": false, "drone": "RD-01", "target": "C"}], "Service repair return is a single drone")
	var hidden := owner.traffic_readings(_supply(owner, true, false))
	check.call(hidden.travel.is_empty() and not hidden.bays[Logistics.REPAIR_BAY].has("away") and hidden.next_return == -1, "Service overview repair outage conceals travel and return estimates")
	snapshot = owner.export_state()
	restored = Logistics.new([], 0, ["C", "D"])
	check.call(restored.restore_state(snapshot, 40), "Service restore after physical repair")
	check.call(restored.traffic_readings(_supply(restored)) == traffic, "Service overview travel reconstructs from restored mission")
	restored_fixture = ServiceFixture.new()
	restored_fixture.broken = false
	check.call(_step(owner, fixture, 41, 70, true, false) and _step(restored, restored_fixture, 41, 70, true, false), "Service restored return continuation")
	check.call(owner.export_state() == restored.export_state() and restored_fixture.repairs.is_empty(), "Service restoration never reapplies completed repair")
	check.call(owner.service_availability(Logistics.REPAIR, "D", 70, _supply(owner), fixture.can_service).reason == "SERVICE OUTCOME PENDING", "Service preview reports unreconciled same-kind outcome")
	check.call(owner.request_service(Logistics.REPAIR, "D", 70, _supply(owner), fixture.can_service).is_empty(), "Service unreconciled outcome blocks new same-kind dispatch")
	check.call(_step(owner, fixture, 71, 71) and fixture.results.size() == 1 and fixture.results[0].success, "Service repair receipt on power restoration")
	bay = owner.service_readings(_supply(owner), 71).bays[Logistics.REPAIR_BAY]
	check.call(bay.docked == 6 and bay.slots[0].docked and bay.slots[0].state == "CHARGING", "Service repair return occupancy")
	fixture.broken = true
	fixture.allow_repair = false
	request = owner.request_service(Logistics.REPAIR, "D", 71, _supply(owner), fixture.can_service)
	check.call(request.get("order") == 2, "Service monotonic identity and next dispatch")
	check.call(_step(owner, fixture, 72, 111) and fixture.broken and fixture.results.size() == 2 and not fixture.results[1].success, "Service revalidates physical repair outcome")
	check.call(owner.drone_docked_state(request.drone) == "RETURNING", "Service rejected completion still requires return")

	# Receipt availability is per bay; an inspection reporting outage
	# cannot hide an independently delivered repair receipt.
	owner = Logistics.new(["A"], 0, ["C"])
	fixture = ServiceFixture.new()
	check.call(not owner.request_service(Logistics.INSPECT, "A", 0, _supply(owner), fixture.can_service).is_empty(), "Service independent inspection request")
	check.call(not owner.request_service(Logistics.REPAIR, "C", 0, _supply(owner), fixture.can_service).is_empty(), "Service independent repair request")
	check.call(_step(owner, fixture, 1, 40, false, true), "Service concurrent independent missions")
	check.call(fixture.results.size() == 1 and fixture.results[0].kind == Logistics.REPAIR and owner.export_state().pending_services.size() == 1, "Service separate bay reporting paths")
	check.call(_step(owner, fixture, 41, 41) and fixture.results.size() == 2 and fixture.results[1].kind == Logistics.INSPECT, "Service retained inspection outcome delivered later")

	# Exact mission/rota overlap: six contributors on a 3-target rota
	# would acquire A at 40s; with one retasked drone the work credit
	# is lower. Seed credit so both attempts reach A at the same second.
	owner = Logistics.new(["A"], 0, [])
	fixture = ServiceFixture.new()
	seeded = owner.export_state()
	for id in seeded.bays[Logistics.INSPECTION_BAY].slots:
		seeded.drones[id].routine = true
		seeded.drones[id].endurance = 600
	seeded.rota.credit = 520
	check.call(owner.restore_state(seeded, 0), "Service coincident acquisition fixture")
	check.call(not owner.request_service(Logistics.INSPECT, "A", 0, _supply(owner), fixture.can_service).is_empty(), "Service coincident targeted request")
	check.call(_step(owner, fixture, 1, 40, false), "Service coincident routine and targeted acquisition")
	check.call(fixture.acquisitions == [{"target": "A", "at": 40}] and owner.export_state().rota.pending.size() == 1 and owner.export_state().rota.credit == 0, "Service shared completion boundary samples once")
	_evidence_and_counter_checks(check)

static func _evidence_and_counter_checks(check: Callable) -> void:
	var owner := Logistics.new(["A"])
	var fixture := ServiceFixture.new()
	fixture.accepts_reports = false
	check.call(not owner.request_service(Logistics.INSPECT, "A", 0, _supply(owner), fixture.can_service).is_empty(), "Service independently retained result fixture")
	check.call(_step(owner, fixture, 1, 40), "Service delivers finding while result receipt is rejected")
	var snapshot := owner.export_state()
	var restored := Logistics.new(["A"])
	check.call(snapshot.rota.pending.is_empty() and snapshot.rota.latest.A.acquired_at == 40 and snapshot.pending_services.size() == 1 and restored.restore_state(snapshot, 40), "Service received finding satisfies retained successful outcome")
	check.call(_step(owner, fixture, 41, 300), "Service routine observations continue with separately retained outcome")
	snapshot = owner.export_state()
	check.call(snapshot.rota.latest.A.acquired_at > 40 and snapshot.pending_services.size() == 1 and restored.restore_state(snapshot, 300) and restored.export_state() == snapshot, "Service superseded finding satisfies retained successful outcome")
	var corrupt := snapshot.duplicate(true)
	corrupt.rota.latest.clear()
	check.call(not restored.restore_state(corrupt, 300) and restored.export_state() == snapshot, "Service rejects retained success after evidence removal")

	owner = Logistics.new([], 0, ["C", "D"])
	snapshot = owner.export_state()
	snapshot.next_order = Logistics.COUNTER_LIMIT - 1
	check.call(owner.restore_state(snapshot) and owner.request_service(Logistics.REPAIR, "C", 0, _supply(owner), fixture.can_service).get("order") == Logistics.COUNTER_LIMIT - 1, "Service may issue final representable operation identity")
	snapshot = owner.export_state()
	check.call(snapshot.next_order == Logistics.COUNTER_LIMIT and owner.request_service(Logistics.REPAIR, "D", 0, _supply(owner), fixture.can_service).is_empty() and owner.export_state() == snapshot, "Service exhausted operation identity cannot advance")
	corrupt = snapshot.duplicate(true)
	corrupt.next_order = Logistics.COUNTER_LIMIT + 1
	check.call(not owner.restore_state(corrupt) and owner.export_state() == snapshot, "Service rejects counter beyond defensive limit")

# Use a permissive equipment owner to isolate the logistics uncertainty
# gate from BT-01's diagnosis requirement. Test both reporting paths.
static func _check_unreported_handoff(check: Callable) -> void:
	for first_kind in [Logistics.INSPECT, Logistics.REPAIR]:
		var other_kind: String = Logistics.REPAIR if first_kind == Logistics.INSPECT else Logistics.INSPECT
		var owner := Logistics.new(["A"], 0, ["A"])
		var fixture := ServiceFixture.new()
		var assigned := owner.request_service(first_kind, "A", 0, _supply(owner), fixture.can_service)
		check.call(not assigned.is_empty(), "Unreported handoff fixture " + first_kind)
		if assigned.is_empty():
			continue
		var inspect_online: bool = first_kind != Logistics.INSPECT
		var repair_online: bool = first_kind != Logistics.REPAIR
		for bounds in [[1, 39], [40, 40], [41, 70]]:
			check.call(_step(owner, fixture, bounds[0], bounds[1], inspect_online, repair_online), "Unreported mission advances " + first_kind)
			var before := owner.export_state()
			var allocation := _supply(owner, inspect_online, repair_online)
			check.call(owner.service_availability(other_kind, "A", bounds[1], allocation, fixture.can_service) == {"available": false, "reason": "TARGET STATUS UNCONFIRMED"} and owner.request_service(other_kind, "A", bounds[1], allocation, fixture.can_service).is_empty() and owner.export_state() == before, "Other bay cannot infer hidden work/return boundary " + first_kind)
		check.call(owner.service_availability(other_kind, "A", 70, _supply(owner), fixture.can_service).reason == "TARGET STATUS UNCONFIRMED", "Restored supply alone does not deliver completion evidence")
		check.call(_step(owner, fixture, 71, 71) and owner.service_availability(other_kind, "A", 71, _supply(owner), fixture.can_service).available, "Received outcome permits eligible handoff " + first_kind)
