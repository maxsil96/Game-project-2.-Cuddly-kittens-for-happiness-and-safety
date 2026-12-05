extends RefCounted
## Controlled equipment-owner callbacks; no fictional production targets.
const Logistics = preload("res://simulation/logistics/logistics_system.gd")
const DemandOracle = preload("res://tests/logistics_owner_checks.gd")
const Rota = preload("res://simulation/logistics/inspection_rota.gd")

class InspectionFixture extends RefCounted:
	var attempts: Array[Dictionary] = []
	var receipts: Array[Dictionary] = []
	var failed_target := ""
	var accepts_reports := true

	func acquire(target: String, now: int) -> String:
		attempts.append({"target": target, "at": now})
		return "" if target == failed_target else "OBSERVED_" + target

	func deliver(report: Dictionary) -> bool:
		if not accepts_reports:
			return false
		receipts.append(report)
		return true

static func _supply(owner: Logistics, inspection_power: bool) -> Dictionary:
	var allocation := DemandOracle.reference_supply(owner)
	if not inspection_power:
		allocation[Logistics.INSPECTION_BAY] = 0.0
	return allocation

static func _step(owner: Logistics, fixture: InspectionFixture, first: int, last: int, powered: bool) -> bool:
	for now in range(first, last + 1):
		if not DemandOracle.requests_match_reference(owner) or not owner.advance_interval(_supply(owner, powered), now, fixture.acquire, fixture.deliver) or not DemandOracle.requests_match_reference(owner):
			return false
	return true

static func run(check: Callable) -> void:
	var dynamic_rota := Rota.new(["A", "B", "C"])
	var dynamic_fixture := InspectionFixture.new()
	check.call(dynamic_rota.received_reading("A", 0, ["A", "C"]).due_at == 60
		and dynamic_rota.received_reading("C", 0, ["A", "C"]).due_at == 120,
		"Routine initial due estimates reflect participating roster")
	for now in range(1, 121):
		dynamic_rota.advance_interval(6, now, true, dynamic_fixture.acquire, dynamic_fixture.deliver, [], ["A", "C"])
	check.call(dynamic_fixture.attempts == [{"target": "A", "at": 60}, {"target": "C", "at": 120}],
		"Routine dynamic roster skips locally covered target and normalizes work")
	var initial_evidence: Dictionary = dynamic_rota.received_reading("A", 120).last
	for now in range(121, 241):
		dynamic_rota.advance_interval(6, now, true, dynamic_fixture.acquire, dynamic_fixture.deliver, [], ["B"])
	check.call(dynamic_fixture.attempts.back() == {"target": "B", "at": 240}
		and dynamic_rota.received_reading("A", 240).last == initial_evidence,
		"Routine coverage transition preserves cursor and historical evidence")
	# The roster's constant-capacity oracle is independent of battery duty
	# cycles. Thirty targets make each of the six contributors worth five
	# successful attempts in 120 seconds.
	var targets: Array[String] = []
	for index in range(30):
		targets.append("T%02d" % index)
	for count in range(7):
		var rota := Rota.new(targets)
		var fixture := InspectionFixture.new()
		for now in range(1, 121):
			rota.advance_interval(count, now, true, fixture.acquire, fixture.deliver)
		check.call(fixture.attempts.size() == count * 5 and fixture.receipts.size() == count * 5, "Routine inspection throughput: %d contributors" % count)
		check.call(rota.export_state().credit == 0 and rota.export_state().cursor == (count * 5) % 30, "Routine exact integer work and cursor")
		if count == 0:
			check.call(rota.received_readings(121)[0].overdue_seconds == 117 and rota.received_readings(121)[0].last.is_empty(), "Routine absence of capacity does not move due time")
	# Preserve partial work as capacity changes; unsuccessful inspections do
	# not reset observed evidence or deadline.
	var rota := Rota.new(["A", "B"])
	var fixture := InspectionFixture.new()
	fixture.failed_target = "A"
	for now in range(1, 31):
		rota.advance_interval(6, now, true, fixture.acquire, fixture.deliver)
	for now in range(31, 91):
		rota.advance_interval(3, now, true, fixture.acquire, fixture.deliver)
	check.call(fixture.attempts == [{"target": "A", "at": 90}] and fixture.receipts.is_empty(), "Routine retains partial work; failed acquisition is not success")
	check.call(rota.received_readings(90)[0].due_at == 60 and rota.received_readings(90)[0].overdue_seconds == 30, "Routine failed attempt retains intended due time")
	for now in range(91, 151):
		rota.advance_interval(6, now, true, fixture.acquire, fixture.deliver)
	check.call(fixture.receipts.size() == 1 and rota.received_readings(150)[1].last.acquired_at == 150, "Routine progresses past failed target")

	# Initially docked drones do not inspect in the elapsed charging interval;
	# fully charged healthy units depart only through a working bay.
	var owner := Logistics.new(["A", "B"])
	fixture = InspectionFixture.new()
	check.call(_step(owner, fixture, 1, 1, true) and owner.routine_capacity() == 1, "Routine initial autonomous dispatch")
	check.call(owner.export_state().drones["ID-01"].endurance == 600, "Routine no retroactive departure work")
	var bay: Dictionary = owner.service_readings(_supply(owner, true), 1).bays[Logistics.INSPECTION_BAY]
	check.call(bay.docked == 5 and bay.assigned == 6 and not bay.slots[0].docked and bay.slots[0].state == "ROUTINE", "Routine departure changes occupancy without losing assignment")
	var traffic := owner.traffic_readings(_supply(owner, true))
	check.call(traffic.travel.is_empty() and traffic.bays[Logistics.INSPECTION_BAY].away == 1 and traffic.bays[Logistics.INSPECTION_BAY].due_back == 1 and traffic.next_return == 600, "Routine duty contributes return estimate without false travel graphics")
	check.call(_step(owner, fixture, 2, 20, true) and owner.routine_capacity() == 2, "Routine newly charged drone joins at boundary")
	check.call(owner.export_state().drones["ID-02"].endurance == 600 and owner.requests()[0].requested_kw == 12.0, "Routine departing drone no longer requests charger power")
	check.call(not owner.damage_docked_drone_for_scenario("ID-01"), "Routine cannot apply dock-only damage to deployed drone")
	# All six deployed, at full charge, isolates the autonomous outage case.
	owner = Logistics.new(["A", "B"])
	var seeded := owner.export_state()
	for id in seeded.bays[Logistics.INSPECTION_BAY].slots:
		seeded.drones[id].routine = true
		seeded.drones[id].endurance = 600
	check.call(owner.restore_state(seeded, 0), "Routine six-drone scenario fixture")
	check.call(owner.requests()[0].requested_kw == 4.0, "Routine deployed drones have no charger demand")
	fixture = InspectionFixture.new()
	check.call(_step(owner, fixture, 1, 120, false), "Routine autonomous work during reporting outage")
	var snapshot := owner.export_state()
	check.call(owner.routine_capacity() == 6 and snapshot.drones["ID-01"].endurance == 480, "Routine outage consumes autonomous endurance")
	check.call(snapshot.rota.pending.size() == 2 and fixture.receipts.is_empty() and owner.received_inspections(120)[0].last.is_empty(), "Routine findings acquired but not delivered")
	var restored := Logistics.new(["A", "B"])
	check.call(restored.restore_state(snapshot, 120) and restored.export_state() == snapshot, "Routine outage state detached round trip")
	var corrupt := snapshot.duplicate(true)
	corrupt.rota.pending[0].acquired_at = 121
	check.call(not restored.restore_state(corrupt, 120) and restored.export_state() == snapshot, "Routine rejects future evidence atomically")
	corrupt = snapshot.duplicate(true)
	corrupt.drones["RD-01"].routine = true
	check.call(not restored.restore_state(corrupt, 120) and restored.export_state() == snapshot, "Routine rejects repair drone as inspection contributor")
	corrupt = snapshot.duplicate(true)
	corrupt.rota.credit = 720
	check.call(not restored.restore_state(corrupt, 120) and restored.export_state() == snapshot, "Routine rejects invalid work credit")
	corrupt = snapshot.duplicate(true)
	corrupt.rota.pending[1] = corrupt.rota.pending[0].duplicate()
	check.call(not restored.restore_state(corrupt, 120) and restored.export_state() == snapshot, "Routine rejects repeated pending evidence")
	var restored_fixture := InspectionFixture.new()
	check.call(_step(owner, fixture, 121, 121, true) and _step(restored, restored_fixture, 121, 121, true), "Routine report delivery after restoration")
	check.call(owner.export_state() == restored.export_state() and fixture.receipts == restored_fixture.receipts, "Routine restored report delivery continuation")
	check.call(fixture.receipts == [{"target": "A", "acquired_at": 60, "finding": "OBSERVED_A"}, {"target": "B", "acquired_at": 120, "finding": "OBSERVED_B"}], "Routine delivers original findings in acquisition order")
	check.call(owner.received_inspections(121)[0].last.acquired_at == 60, "Routine does not resample past findings")
	check.call(_step(owner, fixture, 122, 599, false), "Routine prolonged outage")
	check.call(owner.routine_capacity() == 6 and owner.export_state().drones["ID-01"].endurance == 1, "Routine remains active until endurance boundary")
	check.call(_step(owner, fixture, 600, 600, false), "Routine autonomous return")
	check.call(owner.routine_capacity() == 0 and owner.requests()[0].requested_kw == 16.0 and owner.export_state().drones["ID-01"].endurance == 0, "Routine exhausted fleet returns and requests charge")
	var pending: Array = owner.export_state().rota.pending
	check.call(pending.size() == 8 and _step(owner, fixture, 601, 610, false), "Routine finite undelivered work")
	check.call(owner.export_state().rota.pending == pending and owner.routine_capacity() == 0, "Routine cannot inspect or dispatch without power after endurance exhausted")
	check.call(_step(owner, fixture, 611, 611, true) and owner.export_state().drones["ID-01"].endurance == 5, "Routine charges only in subsequent powered interval")
	check.call(owner.export_state().rota.pending.is_empty() and owner.routine_capacity() == 0, "Routine delivers retained reports without premature departure")
	bay = owner.service_readings(_supply(owner, true), 611).bays[Logistics.INSPECTION_BAY]
	check.call(bay.docked == 6 and bay.slots[0].docked and bay.slots[0].state == "CHARGING", "Routine return observed as docked after reporting restores")
	check.call(_step(owner, fixture, 612, 729, true) and owner.routine_capacity() == 0, "Routine incomplete recharge does not dispatch")
	check.call(_step(owner, fixture, 730, 730, true) and owner.routine_capacity() == 6, "Routine full recharge restores fleet duty")
	bay = owner.service_readings(_supply(owner, true), 730).bays[Logistics.INSPECTION_BAY]
	check.call(bay.docked == 0 and bay.assigned == 6 and not bay.slots[0].docked, "Routine re-departure updates dock count")

	# Failed delivery retains evidence and blocks new sorties, even with
	# power available. Existing authorized work can still finish.
	owner = Logistics.new(["A", "B"])
	check.call(owner.restore_state(seeded, 0), "Routine delivery-rejection fixture")
	fixture = InspectionFixture.new()
	fixture.accepts_reports = false
	check.call(_step(owner, fixture, 1, 720, true), "Routine rejected delivery remains finite")
	check.call(owner.routine_capacity() == 0 and owner.export_state().rota.pending.size() == 10, "Routine pending evidence blocks new dispatch")
	fixture.accepts_reports = true
	check.call(_step(owner, fixture, 721, 721, true) and owner.routine_capacity() == 6 and fixture.receipts.size() == 10, "Routine receipt recovery permits renewed dispatch")
