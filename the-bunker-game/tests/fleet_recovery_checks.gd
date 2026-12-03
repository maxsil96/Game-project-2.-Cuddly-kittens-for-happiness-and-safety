extends RefCounted
## Fleet recovery and production checks, with explicit scenario damage.
const Logistics = preload("res://simulation/logistics/logistics_system.gd")
const DemandOracle = preload("res://tests/logistics_owner_checks.gd")
const State = preload("res://simulation/station_state.gd")

static func _supply(owner: Logistics, inspection: bool = true, repair: bool = true) -> Dictionary:
	var allocation := DemandOracle.reference_supply(owner)
	if not inspection:
		allocation[Logistics.INSPECTION_BAY] = 0.0
	if not repair:
		allocation[Logistics.REPAIR_BAY] = 0.0
	return allocation

static func _step(owner: Logistics, first: int, last: int, inspection: bool = true, repair: bool = true) -> bool:
	for now in range(first, last + 1):
		if not DemandOracle.requests_match_reference(owner) or not owner.advance_interval(_supply(owner, inspection, repair), now) or not DemandOracle.requests_match_reference(owner):
			return false
	return true

static func _station_supply(state: State) -> Dictionary:
	var allocation := {}
	for request in state.logistics.requests(false):
		allocation[request.id] = state.electrical.consumer_delivered_kw(request.id)
	return allocation

static func run(check: Callable) -> void:
	var owner := Logistics.new()
	var initial := owner.export_state()
	check.call(not owner.abandon_drone("ID-01", true, _supply(owner)) and owner.request_retrieval("ID-01", 0, _supply(owner)).is_empty() and owner.export_state() == initial, "Recovery rejects healthy targets atomically")
	check.call(owner.strand_drone_for_scenario("ID-06"), "Recovery explicit stranding")
	check.call(owner.drone_docked_state("ID-06") == "DISABLED" and owner.requests()[0].requested_kw == 12.0, "Recovery disabled drone retains slot without charger demand")
	var before := owner.export_state()
	check.call(not owner.abandon_drone("ID-06", false, _supply(owner)) and not owner.abandon_drone("ID-06", true, _supply(owner, false)) and owner.export_state() == before, "Recovery abandonment requires confirmation and available bay")
	check.call(owner.request_retrieval("ID-06", 0, _supply(owner, true, false)).is_empty() and owner.export_state() == before, "Recovery rejects unpowered dispatch")
	var job := owner.request_retrieval("ID-06", 0, _supply(owner))
	check.call(job == {"order": 1, "drone": "RD-01"} and owner.drone_docked_state("ID-06") == "RETRIEVING" and owner.drone_docked_state("RD-01") == "RETRIEVAL", "Recovery reserves both drones")
	before = owner.export_state()
	check.call(owner.request_retrieval("ID-06", 0, _supply(owner)).is_empty() and not owner.abandon_drone("ID-06", true, _supply(owner)) and owner.export_state() == before, "Recovery rejects conflicting work or abandonment")
	check.call(not owner.advance_interval(_supply(owner), 2) and owner.export_state() == before, "Recovery rejects skipped active interval")
	check.call(_step(owner, 1, 69, false, false) and owner.drone_docked_state("ID-06") == "RETRIEVING", "Recovery autonomous retrieval during complete outage")
	var snapshot := owner.export_state()
	var restored := Logistics.new()
	check.call(restored.restore_state(snapshot, 69) and restored.export_state() == snapshot, "Recovery active retrieval round trip")
	var corrupt := snapshot.duplicate(true)
	corrupt.retrievals["RD-01"].target = "ID-05"
	check.call(not restored.restore_state(corrupt, 69) and restored.export_state() == snapshot, "Recovery rejects healthy retrieval target")
	corrupt = snapshot.duplicate(true)
	corrupt.retrievals["RD-02"] = corrupt.retrievals["RD-01"].duplicate()
	check.call(not restored.restore_state(corrupt, 69) and restored.export_state() == snapshot, "Recovery rejects duplicate retrieval")
	check.call(_step(owner, 70, 70, false, false) and _step(restored, 70, 70, false, false) and owner.export_state() == restored.export_state(), "Recovery restored retrieval continuation")
	snapshot = owner.export_state()
	check.call(owner.drone_docked_state("ID-06") == "BAY_REPAIR" and snapshot.drones["ID-06"].repair_remaining == 10 and snapshot.drones["ID-06"].endurance == 120, "Recovery returns to bay without retroactive repair or charge")
	check.call(snapshot.drones["RD-01"].endurance == 482 and owner.drone_docked_state("RD-01") == "TURNAROUND", "Recovery releases performing drone after 70 seconds")
	check.call(_step(owner, 71, 79) and owner.export_state().drones["ID-06"].repair_remaining == 1, "Recovery nine seconds of dock repair")
	check.call(_step(owner, 80, 80) and owner.export_state().drones["ID-06"].endurance == 170 and owner.drone_docked_state("ID-06") == "TURNAROUND", "Recovery simultaneous charging and completed bay repair")

	# Two authorized losses reserve distinct slots but only one construction
	# draws power and advances in each bay.
	owner = Logistics.new()
	check.call(owner.strand_drone_for_scenario("ID-01") and owner.abandon_drone("ID-01", true, _supply(owner)), "Recovery first abandonment")
	check.call(owner.requests()[0].requested_kw == 18.0 and owner.export_state().drones.size() == 11, "Recovery construction and five chargers demand")
	check.call(owner.strand_drone_for_scenario("ID-02") and owner.abandon_drone("ID-02", true, _supply(owner)), "Recovery second abandonment queues")
	check.call(owner.requests()[0].requested_kw == 16.0 and owner.export_state().bays[Logistics.INSPECTION_BAY].production.size() == 2, "Recovery queue adds no extra construction draw")
	check.call(owner.request_retrieval("ID-01", 0, _supply(owner)).is_empty() and not owner.abandon_drone("ID-01", true, _supply(owner)), "Recovery abandoned identity irrecoverable")
	check.call(owner.damage_docked_drone_for_scenario("ID-03"), "Recovery concurrent dock repair fixture")
	check.call(_step(owner, 1, 10), "Recovery production and repair coexist")
	snapshot = owner.export_state()
	check.call(snapshot.drones["ID-03"].repair_remaining == 0 and snapshot.drones["ID-03"].endurance == 458 and snapshot.bays[Logistics.INSPECTION_BAY].production[0].remaining == 290 and snapshot.bays[Logistics.INSPECTION_BAY].production[1].remaining == 300, "Recovery independent charging, repair and construction progress")
	check.call(_step(owner, 11, 299), "Recovery approaches construction boundary")
	snapshot = owner.export_state()
	check.call(snapshot.bays[Logistics.INSPECTION_BAY].production[0].remaining == 1 and snapshot.drones.size() == 10, "Recovery no early replacement")
	check.call(_step(owner, 300, 300, false) and owner.export_state() == snapshot, "Recovery production interruption retains progress")
	check.call(restored.restore_state(snapshot, 300), "Recovery production reservation restore")
	corrupt = snapshot.duplicate(true)
	corrupt.bays[Logistics.INSPECTION_BAY].production[1].slot = 0
	check.call(not restored.restore_state(corrupt, 300) and restored.export_state() == snapshot, "Recovery rejects duplicate reserved slot")
	corrupt = snapshot.duplicate(true)
	corrupt.bays[Logistics.INSPECTION_BAY].production[1].remaining = 299
	check.call(not restored.restore_state(corrupt, 300) and restored.export_state() == snapshot, "Recovery rejects simultaneous construction progress")
	corrupt = snapshot.duplicate(true)
	corrupt.bays[Logistics.INSPECTION_BAY].production.pop_back()
	check.call(restored.restore_state(corrupt, 300) and restored.service_readings(_supply(restored), 300).bays[Logistics.INSPECTION_BAY].slots[1].state == "VACANT", "Recovery accepts genuine unreserved vacancy")
	check.call(restored.restore_state(snapshot, 300), "Recovery restores original reservation for continuation")
	check.call(_step(owner, 301, 301) and _step(restored, 301, 301) and owner.export_state() == restored.export_state(), "Recovery construction continues exactly after restoration")
	snapshot = owner.export_state()
	check.call(snapshot.bays[Logistics.INSPECTION_BAY].slots[0] == "ID-07" and snapshot.drones["ID-07"].endurance == 0 and snapshot.bays[Logistics.INSPECTION_BAY].production[0].remaining == 300, "Recovery replacement receives new identity without retroactive charging or next-job progress")
	check.call(_step(owner, 302, 601) and owner.export_state().bays[Logistics.INSPECTION_BAY].slots[1] == "ID-08" and owner.export_state().drones.size() == 12, "Recovery sequential production restores installed capacity")
	check.call(owner.export_state().bays[Logistics.INSPECTION_BAY].production.is_empty() and owner.requests()[0].requested_kw == 6.0, "Recovery production demand ends with last build")

	# All repair units stranded, with a working bay or a failed bay. No
	# material pickup, external service callbacks or repair drones required
	# to construct the first replacement and retrieve a second unit.
	for damaged in [false, true]:
		owner = Logistics.new()
		for id in owner.export_state().bays[Logistics.REPAIR_BAY].slots:
			check.call(owner.strand_drone_for_scenario(id), "Recovery stranded repair fleet fixture")
		owner.set_material_pickup_operational_for_scenario(false)
		check.call(owner.request_retrieval("RD-02", 0, _supply(owner)).is_empty(), "Recovery cannot retrieve without repair capacity")
		var now := 0
		if damaged:
			check.call(owner.damage_bay_for_scenario(Logistics.REPAIR_BAY), "Recovery failed repair bay fixture")
			check.call(_step(owner, 1, 299), "Recovery bay self-restores without drones")
			check.call(not owner.abandon_drone("RD-01", true, _supply(owner)), "Recovery cannot command inoperative bay")
			check.call(_step(owner, 300, 300) and owner.export_state().bays[Logistics.REPAIR_BAY].condition == Logistics.MINIMUM, "Recovery minimum functionality reached")
			now = 300
		check.call(owner.abandon_drone("RD-01", true, _supply(owner)) and owner.requests()[1].requested_kw == 8.0, "Recovery powered construction from total fleet loss")
		check.call(_step(owner, now + 1, now + 300) and owner.export_state().drones.has("RD-07"), "Recovery manufactures first repair drone")
		now += 300
		check.call(_step(owner, now + 1, now + 14), "Recovery replacement acquires mission endurance")
		now += 14
		check.call(owner.request_retrieval("RD-02", now, _supply(owner)).get("drone") == "RD-07", "Recovery first replacement retrieves a stranded unit")
		check.call(_step(owner, now + 1, now + 80) and not owner.export_state().drones["RD-02"].disabled and owner.export_state().drones["RD-02"].repair_remaining == 0, "Recovery total fleet loss is recoverable")

	# A completely vacant fleet must be recoverable without a repair drone.
	owner = Logistics.new()
	for id in owner.export_state().bays[Logistics.REPAIR_BAY].slots:
		check.call(owner.strand_drone_for_scenario(id) and owner.lose_disabled_drone_for_scenario(id), "Recovery permanent scenario loss leaves a vacancy")
	var vacant: Dictionary = owner.service_readings(_supply(owner), 0).bays[Logistics.REPAIR_BAY]
	check.call(vacant.assigned == 0 and vacant.docked == 0 and not vacant.slots[0].docked and vacant.production_count == 0 and vacant.slots[0].state == "VACANT" and vacant.slots[0].actions == ["build"], "Recovery known vacant fleet exposes build without reservation")
	var target := Logistics.slot_target(Logistics.REPAIR_BAY, 0)
	before = owner.export_state()
	check.call(not owner.request_build(target, _supply(owner, true, false)) and not owner.request_build("RBAY-01:slot:6", _supply(owner)) and not owner.request_build("RBAY-01:slot:00", _supply(owner)) and not owner.request_build(Logistics.slot_target(Logistics.INSPECTION_BAY, 0), _supply(owner)) and owner.export_state() == before, "Recovery rejects unavailable, invalid and occupied build slots")
	check.call(restored.restore_state(before) and restored.export_state() == before, "Recovery vacant fleet persists")
	check.call(owner.request_build(target, _supply(owner)) and not owner.request_build(target, _supply(owner)) and owner.requests()[1].requested_kw == 8.0, "Recovery build reserves vacant slot once with actual demand")
	var building: Dictionary = owner.service_readings(_supply(owner), 0).bays[Logistics.REPAIR_BAY]
	check.call(building.docked == 0 and building.assigned == 0 and not building.slots[0].docked and building.slots[0].state == "BUILDING", "Recovery building reservation is not a present unit")
	check.call(_step(owner, 1, 299) and owner.drone_docked_state("RD-07").is_empty(), "Recovery manual build takes full duration")
	check.call(_step(owner, 300, 300) and owner.export_state().bays[Logistics.REPAIR_BAY].slots[0] == "RD-07" and owner.export_state().drones["RD-07"].endurance == 0, "Recovery empty fleet can manufacture its first drone")

	var manufactured: Dictionary = owner.service_readings(_supply(owner), 300).bays[Logistics.REPAIR_BAY]
	check.call(manufactured.docked == 1 and manufactured.assigned == 1 and manufactured.slots[0].docked and manufactured.slots[0].id == "RD-07", "Recovery completed replacement first occupies its dock")

	_counter_checks(check)

	# Installed consumer demand, actual delivered power and station save.
	var state := State.new()
	check.call(state.logistics.strand_drone_for_scenario("ID-01"), "Recovery installed scenario damage")
	state.refresh_communications_power()
	check.call(state.logistics.abandon_drone("ID-01", true, _station_supply(state)), "Recovery installed production authorization")
	state.refresh_communications_power()
	check.call(is_equal_approx(state.electrical.consumer_reading(Logistics.INSPECTION_BAY).requested_kw, 18.0) and is_equal_approx(state.electrical.readings().demand_kw, 126.0), "Recovery installed construction demand counted once")
	state.advance(1.0)
	check.call(state.logistics.export_state().bays[Logistics.INSPECTION_BAY].production[0].remaining == 299, "Recovery station advances powered production")
	state.electrical.set_connected("FDR-03", false)
	state.refresh_communications_power()
	state.advance(1.0)
	check.call(state.logistics.export_state().bays[Logistics.INSPECTION_BAY].production[0].remaining == 299, "Recovery station outage pauses construction")
	var saved := state.export_state()
	var candidate := State.new()
	var error := candidate.restore_candidate(saved)
	check.call(error.is_empty() and candidate.export_state() == saved, "Recovery installed production save round trip: " + error)
	if error.is_empty():
		for station in [state, candidate]:
			station.electrical.set_connected("FDR-03", true)
			station.refresh_communications_power()
			station.advance(299.0)
		check.call(state.export_state() == candidate.export_state() and state.logistics.export_state().drones.has("ID-07"), "Recovery installed restored production continuation")

static func _counter_checks(check: Callable) -> void:
	var owner := Logistics.new()
	for id in ["RD-01", "RD-02"]:
		check.call(owner.strand_drone_for_scenario(id) and owner.lose_disabled_drone_for_scenario(id), "Recovery counter fixture leaves vacant slot")
	check.call(owner.strand_drone_for_scenario("RD-03"), "Recovery counter fixture leaves disabled unit")
	var snapshot := owner.export_state()
	snapshot.bays[Logistics.REPAIR_BAY].next_serial = Logistics.COUNTER_LIMIT - 1
	snapshot.next_order = Logistics.COUNTER_LIMIT
	check.call(owner.restore_state(snapshot), "Recovery accepts bounded near-exhausted counters")
	check.call(owner.request_retrieval("RD-03", 0, _supply(owner)).is_empty() and owner.export_state() == snapshot and owner.recovery_actions("RD-03", _supply(owner)) == ["abandon"], "Recovery rejects exhausted order without removing abandonment")
	var first := Logistics.slot_target(Logistics.REPAIR_BAY, 0)
	var second := Logistics.slot_target(Logistics.REPAIR_BAY, 1)
	check.call(owner.request_build(first, _supply(owner)), "Recovery may reserve the final issuable serial")
	var reserved := owner.export_state()
	check.call(not owner.request_build(second, _supply(owner)) and not owner.abandon_drone("RD-03", true, _supply(owner)) and owner.export_state() == reserved, "Recovery cannot overbook remaining identity capacity")
	var reading: Dictionary = owner.service_readings(_supply(owner), 0).bays[Logistics.REPAIR_BAY]
	check.call(reading.slots[1].state == "VACANT" and reading.slots[1].actions.is_empty() and reading.slots[2].actions.is_empty(), "Recovery exhausted authorization is absent from readings")
	var corrupt := reserved.duplicate(true)
	corrupt.bays[Logistics.REPAIR_BAY].next_serial = Logistics.COUNTER_LIMIT
	check.call(not owner.restore_state(corrupt) and owner.export_state() == reserved, "Recovery rejects saved queue without enough issuable serials")
	corrupt = reserved.duplicate(true)
	corrupt.bays[Logistics.REPAIR_BAY].next_serial = Logistics.COUNTER_LIMIT + 1
	check.call(not owner.restore_state(corrupt) and owner.export_state() == reserved, "Recovery rejects out-of-range serial")
	check.call(_step(owner, 1, Logistics.PRODUCTION_SECONDS), "Recovery final reserved identity completes normally")
	var complete := owner.export_state()
	var last_id := "RD-%02d" % (Logistics.COUNTER_LIMIT - 1)
	check.call(complete.bays[Logistics.REPAIR_BAY].slots[0] == last_id and complete.bays[Logistics.REPAIR_BAY].next_serial == Logistics.COUNTER_LIMIT and complete.drones.has(last_id), "Recovery final identity remains canonical")
	check.call(owner.restore_state(complete) and not owner.request_build(second, _supply(owner)) and owner.export_state() == complete, "Recovery exhausted serial is restorable without overflow")
