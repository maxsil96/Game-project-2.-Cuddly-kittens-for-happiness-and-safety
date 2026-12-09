extends RefCounted
## Focused isolated logistics owner checks, invoked by station_smoke.gd.
const WarehouseSystemChecks = preload("res://tests/warehouse_system_checks.gd")
const WarehouseInventoryChecks = preload("res://tests/warehouse_inventory_checks.gd")
const MaterialOrderChecks = preload("res://tests/repair_material_order_checks.gd")
const Logistics = preload("res://simulation/logistics/logistics_system.gd")
const State = preload("res://simulation/station_state.gd")
const ElectricalConfig = preload("res://simulation/electrical/electrical_config.gd")

static func _full_supply(owner: Logistics) -> Dictionary:
	var allocation := {}
	for request in owner.requests(false):
		allocation[request.id] = request.requested_kw
	return allocation

# Independent test oracle: derive demand directly from detached physical
# state, not the owner's cache, dock predicate or power-request helpers.
static func reference_supply(owner: Logistics) -> Dictionary:
	var snapshot := owner.export_state()
	var supply := {Logistics.MATERIAL_PICKUP: Logistics.BASE_KW}
	for bay_id in Logistics.BAY_IDS:
		var bay: Dictionary = snapshot.bays[bay_id]
		var demand: float = Logistics.BASE_KW
		if bay.condition != Logistics.INOPERATIVE:
			var chargers := 0
			for id in bay.slots:
				if id == "":
					continue
				var drone: Dictionary = snapshot.drones[id]
				if not drone.disabled and not drone.routine and not snapshot.missions.has(id) and not snapshot.retrievals.has(id) and drone.endurance < Logistics.ENDURANCE_SECONDS:
					chargers += 1
			var limit: int = 1 if bay.condition == Logistics.MINIMUM else Logistics.SLOT_COUNT
			demand += mini(chargers, limit) * Logistics.CHARGER_KW
			if not bay.production.is_empty():
				demand += Logistics.PRODUCTION_KW
		supply[bay_id] = demand
	return supply

static func requests_match_reference(owner: Logistics) -> bool:
	var expected := reference_supply(owner)
	var requests := owner.requests(false)
	if requests.size() != expected.size():
		return false
	for request in requests:
		if not expected.has(request.id) or request.requested_kw != expected[request.id] or request.minimum_kw != expected[request.id]:
			return false
		expected.erase(request.id)
	return expected.is_empty()

static func _advance(owner: Logistics, seconds: int) -> bool:
	if not requests_match_reference(owner):
		return false
	for i in range(seconds):
		if not owner.advance_interval(reference_supply(owner)) or not requests_match_reference(owner):
			return false
	return true

static func _work_reuse_checks(check: Callable) -> void:
	var owner := Logistics.new()
	var charging: Dictionary = owner._work_summary(Logistics.INSPECTION_BAY)
	check.call(charging.active and charging.demand == 14.0, "Logistics derived work summary includes charging")
	check.call(_advance(owner, 1) and is_same(charging, owner._work_summary(Logistics.INSPECTION_BAY)), "Logistics ordinary charging progress retains demand summary")
	check.call(_advance(owner, 95), "Logistics reaches settled fleet")
	var idle: Dictionary = owner._work_summary(Logistics.INSPECTION_BAY)
	var settled := owner.export_state()
	check.call(not idle.active and idle.demand == 4.0 and not is_same(idle, charging), "Logistics charging boundary invalidates summary")
	check.call(_advance(owner, 120) and owner.export_state() == settled and is_same(idle, owner._work_summary(Logistics.INSPECTION_BAY)), "Logistics idle dock work retains state and summary")
	check.call(not owner.advance_interval({}) and owner.export_state() == settled, "Logistics idle fast path still validates allocation")
	check.call(owner.damage_docked_drone_for_scenario("ID-01") and owner._work_summary(Logistics.INSPECTION_BAY).active and owner.requests()[0].requested_kw == 4.0, "Logistics damage reactivates dock work without additional charger demand")
	check.call(_advance(owner, 10) and owner.export_state() == settled and not owner._work_summary(Logistics.INSPECTION_BAY).active, "Logistics repair completion returns to settled state")
	check.call(owner.damage_bay_for_scenario(Logistics.INSPECTION_BAY) and owner._work_summary(Logistics.INSPECTION_BAY).active, "Logistics damage reactivates minimum bay recovery")
	check.call(owner.restore_state(settled) and not owner._work_summary(Logistics.INSPECTION_BAY).active and owner.export_state() == settled, "Logistics restore discards derived work summary")

static func run(check: Callable) -> void:
	WarehouseInventoryChecks.run(check)
	WarehouseSystemChecks.run(check)
	_work_reuse_checks(check)
	var owner := Logistics.new()
	var initial := owner.export_state()
	check.call(initial.bays.size() == 2 and initial.drones.size() == 12, "Logistics installs two six-unit bays")
	var ids := {}
	for bay in initial.bays.values():
		check.call(bay.slots.size() == 6 and bay.condition == Logistics.FULL, "Logistics initial bay capacity and condition")
		for id in bay.slots:
			check.call(not ids.has(id) and initial.drones.has(id), "Logistics unique assigned identity")
			ids[id] = true
			check.call(initial.drones[id].endurance >= 120 and initial.drones[id].endurance <= 600, "Logistics initial charge bounds")
	var requests := owner.requests()
	check.call(requests.size() == 3 and requests[0].id == Logistics.INSPECTION_BAY and requests[1].id == Logistics.REPAIR_BAY and requests[2].id == Logistics.MATERIAL_PICKUP, "Logistics stable consumer identities")
	check.call(requests[0].requested_kw == 14.0 and requests[1].requested_kw == 14.0 and requests[2].requested_kw == 4.0, "Logistics initial docked charging demand")
	for request in requests:
		check.call(request.minimum_kw == request.requested_kw and request.nominal_kw == 4.0, "Logistics provisional binary supply and residual share")
	requests[0].requested_kw = 0.0
	var detached := owner.export_state()
	detached.drones["ID-02"].endurance = 0
	check.call(owner.export_state() == initial and owner.requests()[0].requested_kw == 14.0, "Logistics queries are detached and do not advance")
	check.call(not owner.advance_interval({}) and owner.export_state() == initial, "Logistics rejects incomplete supply atomically")
	var invalid := _full_supply(owner)
	invalid[Logistics.REPAIR_BAY] = 100.0
	check.call(not owner.advance_interval(invalid) and owner.export_state() == initial, "Logistics rejects excessive supply atomically")
	invalid = _full_supply(owner)
	invalid[Logistics.MATERIAL_PICKUP] = NAN
	check.call(not owner.advance_interval(invalid) and owner.export_state() == initial, "Logistics rejects nonfinite allocation atomically")

	check.call(_advance(owner, 19), "Logistics advances charging")
	check.call(owner.export_state().drones["ID-02"].endurance == 599 and owner.drone_docked_state("ID-02") == "TURNAROUND", "Logistics exact charge boundary")
	check.call(_advance(owner, 1) and owner.export_state().drones["ID-02"].endurance == 600, "Logistics clamps final charge")
	check.call(owner.drone_docked_state("ID-02") == "READY" and owner.requests()[0].requested_kw == 12.0, "Logistics completed charge releases dynamic demand")

	owner = Logistics.new()
	check.call(owner.damage_docked_drone_for_scenario("ID-06"), "Logistics scenario dock damage")
	var damaged := owner.export_state()
	check.call(not owner.damage_docked_drone_for_scenario("ID-06") and not owner.damage_docked_drone_for_scenario("UNKNOWN") and owner.export_state() == damaged, "Logistics reject invalid damage without mutation")
	var allocation := _full_supply(owner)
	allocation[Logistics.INSPECTION_BAY] = 13.0
	check.call(owner.advance_interval(allocation), "Logistics accepts insufficient delivered power as a valid interval")
	check.call(owner.export_state().drones["ID-06"] == damaged.drones["ID-06"] and owner.export_state().drones["RD-01"].endurance == 557, "Logistics shed bay pauses charge and repair; other bay continues")
	check.call(_advance(owner, 9), "Logistics simultaneous dock work")
	var repairing: Dictionary = owner.export_state().drones["ID-06"]
	check.call(repairing.repair_remaining == 1 and repairing.endurance == 165 and owner.drone_docked_state("ID-06") == "BAY_REPAIR", "Logistics independent charge and repair progress")
	check.call(_advance(owner, 1) and owner.drone_docked_state("ID-06") == "TURNAROUND", "Logistics repaired but still charging")
	check.call(_advance(owner, 86) and owner.drone_docked_state("ID-06") == "READY", "Logistics ready only after both prerequisites")
	check.call(owner.requests()[0].requested_kw == 4.0 and owner.requests()[1].requested_kw == 4.0, "Logistics fully charged bays return to base load")

	owner = Logistics.new()
	check.call(owner.damage_bay_for_scenario(Logistics.INSPECTION_BAY), "Logistics bay failure")
	check.call(owner.requests()[0].requested_kw == 4.0, "Logistics damaged bay requests recovery base only")
	check.call(_advance(owner, 299), "Logistics elapsed recovery")
	var boundary := owner.export_state()
	check.call(boundary.bays[Logistics.INSPECTION_BAY].recovery_remaining == 1 and boundary.drones["ID-02"].endurance == 504, "Logistics minimum recovery has not completed early")
	allocation = _full_supply(owner)
	allocation[Logistics.INSPECTION_BAY] = 0.0
	check.call(owner.advance_interval(allocation) and owner.export_state() == boundary, "Logistics recovery interruption preserves progress")
	var restored := Logistics.new()
	check.call(restored.restore_state(boundary) and restored.export_state() == boundary, "Logistics detached recovery restore")
	check.call(_advance(owner, 1) and _advance(restored, 1), "Logistics recovery continues after restore")
	var recovered := owner.export_state()
	check.call(recovered == restored.export_state() and recovered.bays[Logistics.INSPECTION_BAY].condition == Logistics.MINIMUM, "Logistics recovery restores minimum capability only")
	check.call(recovered.drones["ID-02"].endurance == 504 and owner.requests()[0].requested_kw == 6.0, "Logistics no retroactive charging at recovery boundary")
	check.call(_advance(owner, 20) and _advance(restored, 20) and owner.export_state() == restored.export_state(), "Logistics restored continuation exact")
	check.call(owner.export_state().drones["ID-02"].endurance == 600 and owner.export_state().drones["ID-03"].endurance == 408, "Logistics minimum bay charges one slot at a time")
	check.call(_advance(owner, 1) and owner.export_state().drones["ID-03"].endurance == 413, "Logistics reduced bay progresses to next slot")
	check.call(not owner.material_pickup_available(0.0) and owner.material_pickup_available(4.0), "Logistics material handoff supply dependency")
	owner.set_material_pickup_operational_for_scenario(false)
	check.call(not owner.material_pickup_available(4.0), "Logistics material handoff independent physical fault")

	var snapshot := owner.export_state()
	for kind in ["duplicate_slot", "negative_charge", "invalid_repair", "invalid_condition", "wrong_recovery", "missing_drone", "wrong_type", "foreign_id"]:
		var corrupt := snapshot.duplicate(true)
		match kind:
			"duplicate_slot":
				corrupt.bays[Logistics.REPAIR_BAY].slots[0] = "ID-01"
			"negative_charge":
				corrupt.drones["ID-01"].endurance = -1
			"invalid_repair":
				corrupt.drones["ID-01"].repair_remaining = 11
			"invalid_condition":
				corrupt.bays[Logistics.REPAIR_BAY].condition = "UNKNOWN"
			"wrong_recovery":
				corrupt.bays[Logistics.REPAIR_BAY].recovery_remaining = 1
			"missing_drone":
				corrupt.drones.erase("ID-01")
			"wrong_type":
				corrupt.drones["ID-01"].endurance = 600.0
			"foreign_id":
				corrupt.drones["OTHER"] = corrupt.drones["ID-01"]
				corrupt.drones.erase("ID-01")
		check.call(not owner.restore_state(corrupt) and owner.export_state() == snapshot, "Logistics atomic restore rejection: " + kind)
	check.call(restored.restore_state(snapshot) and restored.export_state() == snapshot, "Logistics round-trip includes handoff and recovery condition")
	snapshot.drones["ID-01"].endurance = 0
	check.call(restored.export_state().drones["ID-01"].endurance == 600, "Logistics restored state does not alias source")

# Explicit legacy electrical test fixture; no elapsed time or fictitious
# charging in the production station. Callers reconcile requests afterwards.
static func fully_charge_for_fixture(owner: Logistics, now: int) -> void:
	var snapshot := owner.export_state()
	for drone in snapshot.drones.values():
		drone.endurance = Logistics.ENDURANCE_SECONDS
	var accepted := owner.restore_state(snapshot, now)
	assert(accepted, "Invalid fully charged logistics fixture")

static func run_station(check: Callable) -> void:
	WarehouseSystemChecks.run_station(check)
	MaterialOrderChecks.run_station(check)
	var state := State.new()
	var electrical := state.electrical
	check.call(is_equal_approx(electrical.consumer_reading("RESIDUAL").requested_kw, 72.0), "Logistics nominal residual budget including warehouse and reclamation")
	check.call(electrical.readings().consumers.size() == 25, "Station installs three service, six warehouse and seven reclamation consumers")
	check.call(is_equal_approx(electrical.readings().demand_kw, 122.0), "Logistics initial station demand")
	for request in state.logistics.requests():
		var consumer := electrical.consumer_reading(request.id)
		check.call(consumer.feeder_id == Logistics.DEFAULT_FEEDER and consumer.requested_kw == request.requested_kw and consumer.minimum_kw == request.minimum_kw and consumer.delivered_kw + Logistics.SUPPLY_EPS >= request.requested_kw, "Logistics installed supply " + request.id)
	var initial := state.logistics.export_state()
	state.advance(0.375)
	check.call(state.logistics.export_state() == initial, "Logistics fractional-only station advance does not spend charge")
	state.advance(0.625)
	check.call(state.logistics.export_state().drones["ID-02"].endurance == 509, "Logistics station advances exactly once per whole second")
	check.call(is_equal_approx(electrical.readings().last_interval.served_kwh, 122.0 / 3600.0), "Logistics interval energy included once")
	var snapshot := state.export_state()
	var restored := State.new()
	var problem := restored.restore_candidate(snapshot)
	check.call(problem.is_empty() and restored.export_state() == snapshot, "Logistics installed save round trip: " + problem)
	if problem.is_empty():
		state.advance(19.0)
		for j in range(19):
			restored.advance(1.0)
		check.call(state.export_state() == restored.export_state(), "Logistics bulk and restored per-second continuation")
		check.call(state.logistics.drone_docked_state("ID-02") == "ROUTINE" and electrical.consumer_reading(Logistics.INSPECTION_BAY).requested_kw == 12.0, "Logistics charge boundary dispatches routine inspector and updates next demand")
	var corrupt := state.export_state()
	corrupt.logistics.drones["ID-02"].endurance = -1
	check.call(not State.new().restore_candidate(corrupt).is_empty(), "Logistics rejects invalid owner in station restore")
	corrupt = state.export_state()
	corrupt.electrical.consumers[Logistics.INSPECTION_BAY].requested_kw = 4.0
	corrupt.electrical.consumers[Logistics.INSPECTION_BAY].minimum_kw = 4.0
	check.call(not State.new().restore_candidate(corrupt).is_empty(), "Logistics rejects mismatched restored power requests")

	# Isolate only one bay through the operator-configurable feeder assignment.
	check.call(electrical.set_connected("FDR-02", false) and electrical.assign_consumer(Logistics.REPAIR_BAY, "FDR-02"), "Logistics independent bay outage fixture")
	var before := state.logistics.export_state()
	state.refresh_communications_power()
	check.call(state.logistics.export_state() == before and electrical.consumer_delivered_kw(Logistics.REPAIR_BAY) == 0.0, "Logistics zero-time reconciliation does not advance")
	state.advance(1.0)
	check.call(state.logistics.export_state().drones["RD-04"] == before.drones["RD-04"] and state.logistics.export_state().drones["ID-06"].endurance == before.drones["ID-06"].endurance + 5, "Logistics independent charging on actual delivery")
	check.call(electrical.assign_consumer(Logistics.REPAIR_BAY, Logistics.DEFAULT_FEEDER), "Logistics restore bay assignment")
	state.refresh_communications_power()
	state.advance(1.0)
	check.call(state.logistics.export_state().drones["RD-04"].endurance == before.drones["RD-04"].endurance + 5, "Logistics charging resumes")

	# Final battery-supported second counts despite next-forecast supply loss.
	state = State.new()
	electrical = state.electrical
	electrical.set_auxiliary_setting("aux_mode", "ISOLATED")
	electrical.set_local_aux_route("AUX-CTRL", "OFF")
	electrical.set_solar_factor(0.0)
	electrical.set_connected("FDR-01", false)
	electrical.set_connected("FDR-02", false)
	electrical.assign_consumer(Logistics.REPAIR_BAY, "FDR-02")
	electrical.assign_consumer(Logistics.MATERIAL_PICKUP, "FDR-02")
	electrical.set_geothermal_factor(0.0)
	electrical.set_battery_energy("BAT-A", 14.0 / 3600.0 / ElectricalConfig.BATTERY_EFFICIENCY)
	state.refresh_communications_power()
	check.call(is_equal_approx(electrical.consumer_delivered_kw(Logistics.INSPECTION_BAY), 14.0), "Logistics final powered interval fixture")
	state.advance(1.0)
	check.call(state.logistics.export_state().drones["ID-02"].endurance == 509 and is_zero_approx(electrical.consumer_delivered_kw(Logistics.INSPECTION_BAY)), "Logistics consumes interval-start allocation before exhaustion")
	check.call(is_equal_approx(electrical.readings().last_interval.served_kwh, 14.0 / 3600.0), "Logistics last supplied energy matches charger interval")
	state.advance(1.0)
	check.call(state.logistics.export_state().drones["ID-02"].endurance == 509, "Logistics no charging after source exhausted")
