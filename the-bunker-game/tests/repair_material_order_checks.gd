extends RefCounted
const State = preload("res://simulation/station_state.gd")
const Order = preload("res://simulation/logistics/repair_material_order.gd")
const Warehouse = preload("res://simulation/logistics/warehouse_system.gd")
const Logistics = preload("res://simulation/logistics/logistics_system.gd")
const E := "ELECTRICAL"

static func _phase(state: State) -> String:
	return state.material_order.export_state().order.get("phase", "")

static func _restore(state: State, check: Callable, label: String) -> State:
	var snapshot := state.export_state()
	var restored := State.new()
	var problem := restored.restore_candidate(snapshot)
	check.call(problem.is_empty() and restored.export_state() == snapshot, "Material order restore " + label + ": " + problem)
	return restored if problem.is_empty() else null

# Controlled authorization fixtures exercise future same-category workloads
# using the real warehouse and material transport owners. No production
# equipment or repair outcomes are fabricated.
static func _check_batch_transport(check: Callable) -> void:
	var queue := State.RepairJobs.new()
	var a := queue.authorize("BT-01", "TEST", E, 5, 0, 0)
	var b := queue.authorize("TEST-02", "TEST", "STRUCTURAL", 5, 0, 1)
	var c := queue.authorize("TEST-03", "TEST", E, 10, 0, 2)
	var d := queue.authorize("TEST-04", "TEST", "MECHANICAL", 5, 0, 3)
	var before := queue.export_state()
	var all_available := {"ELECTRICAL": 80, "STRUCTURAL": 80, "MECHANICAL": 80}
	var planned := queue.plan_shipment(all_available, 20)
	check.call(planned.size() == 2 and planned[0].id == a and planned[1].id == c and queue.export_state() == before, "Batch planner groups oldest category, preserves request order and mutates nothing")
	var limited := queue.plan_shipment({"ELECTRICAL": 2, "STRUCTURAL": 80, "MECHANICAL": 80}, 20)
	check.call(limited.size() == 1 and limited[0].id == b, "Oldest fulfillable job skips shortage without losing priority")
	limited = queue.plan_shipment(all_available, 10)
	check.call(limited.size() == 1 and limited[0].id == a, "Batch planner never divides a job or exceeds capacity")
	check.call(not queue.bind_shipment([a, b], 1) and not queue.bind_shipment([a, a], 1) and queue.export_state() == before, "Reject mixed-category and duplicate manifests atomically")
	var full := State.RepairJobs.new()
	for i in range(5):
		full.authorize("FIXTURE-%d" % i, "TEST", E, 5, 0, i)
	check.call(full.plan_shipment(all_available, 20).size() == 4, "Four complete five-unit allocations fill one container")
	var warehouse := Warehouse.new()
	var order := Order.new()
	check.call(order.begin_shipment(planned, warehouse) and queue.bind_shipment([a, c], order.lot_serial()), "Commit aggregate shipment with reciprocal authorization manifest")
	var committed: Dictionary = order.export_state().order
	if committed.is_empty():
		return
	check.call(committed.units == 15 and committed.manifest == [{"job_id": a, "units": 5}, {"job_id": c, "units": 10}] and warehouse.outbound_demand(E) == 15 and warehouse.outbound_demand("STRUCTURAL") == 0, "One exact physical warehouse demand for two allocations")
	var next_job := queue.authorize("TEST-05", "TEST", E, 5, 0, 4)
	check.call(next_job > 0 and queue.plan_shipment(all_available, 20)[0].id == b and order.export_state().order.manifest == committed.manifest, "Later authorization cannot alter committed container")
	var now := 0
	for i in range(120):
		if order.live_order_status() == Order.STAGED:
			break
		_batch_tick(warehouse, order, now)
		now += 1
	check.call(order.live_order_status() == Order.STAGED and order.return_claim().units == 15 and warehouse.emergency_available(E) == Warehouse.Inventory.INITIAL_STOCK - 15 and warehouse.outbound_demand(E) == 0, "Actual warehouse transport delivers one fifteen-unit container")
	if order.live_order_status() != Order.STAGED:
		return
	check.call(order.can_pickup(queue.job_for("BT-01"), {"category": E, "units": 5, "diagnosis_at": 0}) and not order.begin_shipment([planned[0]], warehouse), "Shared container occupies single staging position")
	var staged := order.export_state()
	var reading := order.reading(true)
	reading.manifest[0].units = 99
	check.call(order.export_state() == staged, "Manifest projection is detached")
	var copy := Warehouse.new()
	var restored := Order.new()
	var queue_copy := State.RepairJobs.new()
	check.call(copy.restore_state(warehouse.export_state(), now) and restored.restore_state(staged, copy, "BT-01", true) and queue_copy.restore_state(queue.export_state(), 0, now) and restored.export_state() == staged and queue_copy.export_state() == queue.export_state(), "Restore physical aggregate and ordered manifest exactly")
	var bad := staged.duplicate(true)
	bad.order.manifest[1].units -= 1
	check.call(not Order.new().restore_state(bad, copy, "BT-01", true), "Reject manifest that does not account for all physical units")
	bad = staged.duplicate(true)
	bad.order.manifest[1].job_id = a
	check.call(not Order.new().restore_state(bad, copy, "BT-01", true), "Reject duplicate allocation in shipment")
	check.call(order.cancel_allocation(a, warehouse) and order.live_order_status() == Order.STAGED and order.export_state().order.manifest == committed.manifest and order.export_state().order.canceled_jobs == [a] and not order.cancel_allocation(a, warehouse), "Partial cancellation preserves committed manifest and identifies orphaned allocation")
	check.call(order.cancel_allocation(c, warehouse) and order.live_order_status() == Order.RETURN_PREPARE, "All canceled allocations initiate actual aggregate return")
	for i in range(120):
		if not order.has_order():
			break
		_batch_tick(warehouse, order, now)
		now += 1
	check.call(not order.has_order(), "Canceled shared container completes normal physical return")
	for i in range(120):
		if warehouse.emergency_available(E) == Warehouse.Inventory.INITIAL_STOCK:
			break
		_batch_tick(warehouse, order, now)
		now += 1
	check.call(warehouse.emergency_available(E) == Warehouse.Inventory.INITIAL_STOCK, "All fifteen intact units restocked without loss or duplication")
	queue.retire(a)
	queue.retire(c)
	var following := queue.plan_shipment(all_available, 20)
	check.call(following.size() == 1 and following[0].id == b and not queue.job_for("TEST-04").is_empty() and d > 0, "Older structural job retains priority after electrical batch")

static func _batch_tick(warehouse: Warehouse, order: Order, now: int) -> void:
	var allocation := {}
	for id in Warehouse.CONSUMERS:
		allocation[id] = warehouse.requested_kw(id)
	warehouse.reconcile_supply(allocation, now)
	order.reconcile(warehouse, allocation)
	for id in Warehouse.CONSUMERS:
		allocation[id] = warehouse.requested_kw(id)
	var receiving := order.matching_receipt(warehouse)
	assert(warehouse.advance_interval(allocation, now + 1))
	order.advance_interval(warehouse, allocation, true, receiving)

# Use the production staged-allocation path and actual six-slot fleet
# owner, with a controlled repair catalogue (not new production faults).
static func _fleet_supply(fleet: Logistics) -> Dictionary:
	var allocation := {}
	for request in fleet.requests(false):
		allocation[request.id] = request.requested_kw
	return allocation

static func _fixture_requirement(_target: String) -> Dictionary:
	return {"category": E, "units": 5, "diagnosis_at": 0}

static func _fixture_admit(_kind: String, _target: String, _now: int) -> bool:
	return true

static func _fixture_complete(_target: String, _now: int) -> bool:
	return true

static func _fixture_receive(_report: Dictionary) -> bool:
	return true

static func _fixture_request(job: Dictionary, fleet: Logistics, now: int) -> Dictionary:
	# Solve full fixture supply against current demand after each launch.
	return fleet.request_service(Logistics.REPAIR, job.target, now, _fleet_supply(fleet), _fixture_admit)

static func _bind_pickups(queue: State.RepairJobs, records: Array[Dictionary], check: Callable) -> void:
	for record in records:
		check.call(queue.bind(record.job_id, record.serial), "Individual pickup rebinds its authorization")

static func _check_shared_pickups(check: Callable, mode: String) -> void:
	var targets := ["BT-01", "TEST-02", "TEST-03", "TEST-04"]
	var queue := State.RepairJobs.new()
	for target in targets:
		queue.authorize(target, "TEST", E, 5, 0, 0)
	var warehouse := Warehouse.new()
	var order := Order.new()
	var fleet := Logistics.new([], 0, targets)
	var planned := queue.plan_shipment({"ELECTRICAL": 80}, 20)
	var ids: Array = []
	for job in planned:
		ids.append(job.id)
	check.call(order.begin_shipment(planned, warehouse) and queue.bind_shipment(ids, order.lot_serial()), "Four authorized allocations commit one shared container")
	var now := 0
	for i in range(120):
		if order.live_order_status() == Order.STAGED:
			break
		_batch_tick(warehouse, order, now)
		now += 1
	check.call(order.live_order_status() == Order.STAGED and order.return_claim().units == 20 and warehouse.emergency_available(E) == Warehouse.Inventory.INITIAL_STOCK - 20, "Twenty-unit container reaches real MAT-01 staging")
	if order.live_order_status() != Order.STAGED:
		return
	var shipment := order.lot_serial()
	var original := order.export_state()
	var jobs := queue.bound_jobs()
	if mode == "partial":
		for drone in ["RD-04", "RD-05", "RD-06"]:
			check.call(fleet.damage_docked_drone_for_scenario(drone), "Three drones temporarily need dock repair")
	elif mode == "orphan":
		check.call(order.cancel_allocation(ids[3], warehouse), "Cancel one committed allocation without deleting its five units")
	# A wrong quantity or foreign lot must never admit a mission.
	var foreign := jobs[0].duplicate()
	foreign.lot_serial += 1
	check.call(not order.can_pickup(foreign, _fixture_requirement(foreign.target)) and not order.can_pickup(jobs[0], {"category": E, "units": 6, "diagnosis_at": 0}), "Reject foreign allocation and incorrect procedure cost")
	var picked := order.dispatch_allocations(jobs, _fixture_requirement, _fixture_request.bind(fleet, now), warehouse)
	_bind_pickups(queue, picked, check)
	var expected := 4 if mode == "all" else 3
	var mission_state: Dictionary = fleet.export_state().missions
	check.call(picked.size() == expected and mission_state.size() == expected, "Shared container dispatches all eligible real drones at one boundary: " + mode)
	var serials := {}
	var allocated_units := 0
	for record in picked:
		allocated_units += int(record.units)
		check.call(record.shipment_serial == shipment and not serials.has(record.serial) and record.units == 5 and mission_state[record.drone].order == record.service_order and mission_state[record.drone].started_at == now and mission_state[record.drone].remaining == Logistics.MISSION_SECONDS, "Each allocation retains unique cargo and real mission identity at same time")
		serials[record.serial] = true
		var cargo := Order.new()
		check.call(cargo.restore_state({"next_serial": order.next_serial(), "order": record, "depot_input": 0, "depot_returned": 0}, warehouse, record.target, true, true) and cargo.return_claim().units == 5, "Independent allocation custody restores")
	var residual := order.return_claim()
	check.call(allocated_units + int(residual.get("units", 0)) == 20 and warehouse.emergency_available(E) == Warehouse.Inventory.INITIAL_STOCK - 20 and order.next_serial() >= original.next_serial, "Container split conserves physical stock and aggregate return claims")
	if mode == "all":
		check.call(not order.has_order() and order.dispatch_allocations(jobs, _fixture_requirement, _fixture_request.bind(fleet, now), warehouse).is_empty(), "Empty container releases outbound position; duplicate pickup impossible")
		return
	check.call(order.has_order() and order.lot_serial() == shipment and order.job_id() == ids[3] and order.return_claim().units == 5 and not order.begin_shipment([jobs[0]], warehouse), "Residual five units occupy original container and block another inbound shipment")
	if mode == "orphan":
		check.call(order.live_order_status() == Order.RETURN_PREPARE and order.export_state().order.cancel_requested, "Last orphaned allocation enters actual unused-stock return")
		for i in range(120):
			if not order.has_order():
				break
			_batch_tick(warehouse, order, now)
			now += 1
		check.call(not order.has_order(), "Orphaned residual clears through powered return path")
		return
	check.call(order.live_order_status() == Order.STAGED and order.reading(true).staged == 5, "Unassigned allocation stays staged until a drone is ready")
	var residual_state := order.export_state()
	var queue_state := queue.export_state()
	var fleet_state := fleet.export_state()
	var restored := Order.new()
	var restored_queue := State.RepairJobs.new()
	var restored_fleet := Logistics.new([], 0, targets)
	var ok := restored.restore_state(residual_state, warehouse, targets[3], true) and restored_queue.restore_state(queue_state, 0, now) and restored_fleet.restore_state(fleet_state, now)
	check.call(ok and restored.export_state() == residual_state and restored_queue.export_state() == queue_state and restored_fleet.export_state() == fleet_state, "Partial container, split job identities and actual fleet restore")
	if not ok:
		return
	# All three unavailable drones need only the existing ten supplied
	# dock repair seconds. The first three sorties remain in flight.
	for i in range(Logistics.DOCK_REPAIR_SECONDS):
		now += 1
		check.call(fleet.advance_interval(_fleet_supply(fleet), now, Callable(), Callable(), _fixture_complete, _fixture_receive) and restored_fleet.advance_interval(_fleet_supply(restored_fleet), now, Callable(), Callable(), _fixture_complete, _fixture_receive), "Actual dock repair progresses while first missions travel")
	var last := order.dispatch_allocations(queue.bound_jobs(), _fixture_requirement, _fixture_request.bind(fleet, now), warehouse)
	var last_copy := restored.dispatch_allocations(restored_queue.bound_jobs(), _fixture_requirement, _fixture_request.bind(restored_fleet, now), warehouse)
	_bind_pickups(queue, last, check)
	_bind_pickups(restored_queue, last_copy, check)
	check.call(last.size() == 1 and last[0].job_id == ids[3] and last[0].serial == shipment and not order.has_order() and fleet.export_state().missions.size() == 4, "Fourth drone collects residual lot when ready, clearing MAT-01")
	check.call(last == last_copy and order.export_state() == restored.export_state() and queue.export_state() == restored_queue.export_state() and fleet.export_state() == restored_fleet.export_state(), "Partial pickup continuation deterministic after restore")

# Real mixed warehouse handoff with the new independent return owner.
# Fixture admits already-returned stock; no fake repair or extra carrier.
static func _check_mixed_returns(check: Callable) -> void:
	var warehouse := Warehouse.new()
	var container := State.ReturnContainer.new()
	var mech := "MECHANICAL"
	var structural := "STRUCTURAL"
	check.call(warehouse.set_stored_for_scenario(E, 94) and warehouse.set_stored_for_scenario(structural, 100), "Return fixture has six electrical spaces and saturated structural rack")
	warehouse.bind_receipt_guard(func(category: String, units: int, serial: int, kind: String) -> bool:
		return kind == "material_return_mixed" and container.allows_receipt(category, units, serial))
	check.call(container.admit(E, 10, 6, 1, 0) and container.admit(mech, 14, 20, 1, 0), "Admit mixed load and divert only electrical surplus")
	check.call(container.units() == 20 and container.claims() == {E: 6, mech: 14} and container.diversion_reading().get("total") == 4, "Mixed return capacity and exact destination split")
	var loaded := container.export_state()
	check.call(not container.admit(mech, 1, 6, 1, 0) and container.export_state() == loaded, "Full container backpressure does not divert material with available rack space")
	check.call(container.admit(structural, 5, 0, 1, 0) and container.units() == 20 and container.diversion_reading().get("total") == 9, "Full rack can divert directly even while return container is full")
	var copy := State.ReturnContainer.new()
	var saved := container.export_state()
	check.call(copy.restore_state(saved, 2, 0, true) and copy.export_state() == saved, "Mixed container and bounded diversion evidence restore")
	var bad := saved.duplicate(true)
	bad.counts[mech] += 1
	check.call(not State.ReturnContainer.new().restore_state(bad, 2, 0, true), "Reject overcapacity mixed container")
	# Individual counts must be bounded before summation (signed wraparound).
	bad = saved.duplicate(true)
	bad.counts = {E: 9223372036854775807, mech: 9223372036854775807, structural: 22}
	check.call(not copy.restore_state(bad, 2, 0, true) and copy.export_state() == saved, "Reject overflowing mixed count sum atomically")
	for i in range(Order.RECEIPT_SECONDS + Order.TRANSIT_SECONDS):
		container.advance_interval(warehouse, {}, true)
	check.call(container.live_order_status() == Order.RETURN_RECEIVE, "Return carrier uses existing elapsed travel")
	check.call(not warehouse.begin_mixed_return({E: 6}, 1) and not warehouse.begin_mixed_return(container.claims(), 2), "Reject incomplete or foreign mixed receipt")
	var allocation := {}
	for id in Warehouse.CONSUMERS:
		allocation[id] = warehouse.requested_kw(id)
	check.call(container.reconcile(warehouse, allocation), "Real warehouse accepts exact mixed return manifest")
	var receipt := warehouse.receiving_handoff()
	check.call(receipt == container.expected_receipt() and warehouse.reclamation_capacity_inputs().allowance[E] == 0 and warehouse.reclamation_capacity_inputs().allowance[mech] == 6, "Mixed receipt commits both rack destinations exactly once")
	receipt.counts[E] = 100
	check.call(container.matching_receipt(warehouse), "Receiving observation is detached")
	var receiving := warehouse.export_state()
	var receiver_copy := Warehouse.new()
	check.call(receiver_copy.restore_state(receiving, 0) and receiver_copy.export_state() == receiving, "Mixed receiving claim persists")
	var invalid_receipt: Dictionary = receiving.inventory.duplicate(true)
	invalid_receipt.receipt.counts = {E: 9223372036854775807, mech: 9223372036854775807, structural: 22}
	check.call(not Warehouse.Inventory.new().restore_state(invalid_receipt), "Reject overflowing mixed receiving manifest")
	for i in range(Warehouse.EXTERNAL_HANDOFF_SECONDS):
		for id in Warehouse.CONSUMERS:
			allocation[id] = warehouse.requested_kw(id)
		var at_start := container.matching_receipt(warehouse)
		check.call(warehouse.advance_interval(allocation, i + 1), "Actual powered mixed receipt")
		container.advance_interval(warehouse, allocation, true, at_start)
	var inventory: Dictionary = warehouse.export_state().inventory
	check.call(not container.has_order() and inventory.receiving[E] == 6 and inventory.receiving[mech] == 14 and inventory.stored[E] == 94 and inventory.stored[structural] == 100, "Mixed load enters receiving buffer intact for ordinary single-category sorting")
	check.call(container.diversion_reading().get("total") == 9, "Receipt does not replay abstract depot diversion")

# The actual fleet admission boundary must exclude cargo-holding drones
# without excluding their dock charging. This fixture isolates the guard.
static func _check_return_cargo_guard(check: Callable) -> void:
	var fleet := Logistics.new([], 0, ["BT-01"])
	var held := {"RD-01": true, "RD-02": true, "RD-03": true, "RD-04": true, "RD-05": true, "RD-06": true}
	fleet.bind_cargo_hold(func(id: String) -> bool: return held.has(id))
	check.call(fleet.drone_docked_state("RD-01") == "RETURN CARGO" and fleet.request_service(Logistics.REPAIR, "BT-01", 0, _fleet_supply(fleet), _fixture_admit).is_empty(), "Cargo-holding drones cannot start another sortie")
	held.erase("RD-01")
	var assigned := fleet.request_service(Logistics.REPAIR, "BT-01", 0, _fleet_supply(fleet), _fixture_admit)
	check.call(assigned.get("drone") == "RD-01", "Unloaded drone becomes eligible without new construction")

static func run_station(check: Callable) -> void:
	_check_mixed_returns(check)
	_check_return_cargo_guard(check)
	_check_batch_transport(check)
	_check_shared_pickups(check, "all")
	_check_shared_pickups(check, "partial")
	_check_shared_pickups(check, "orphan")
	var state := State.new()
	check.call(state.electrical.set_generator_running_for_scenario("GT-03", true) and state.electrical.set_connected("GT-03", true) and state.electrical.set_feeder_priority("FDR-03", 1), "Material fulfillment fixture supplies machinery")
	state.refresh_communications_power()
	var initial := state.export_state()
	check.call(not state.request_repair_material_for_scenario(E, 0) and not state.request_repair_material_for_scenario(E, 21) and state.export_state() == initial, "Material order rejects invalid quantities atomically")
	check.call(state.request_repair_material_for_scenario(E, 5) and state.cancel_repair_material_for_scenario() and state.warehouse.outbound_demand(E) == 0, "Cancel before commitment releases only demand")
	check.call(state.request_repair_material_for_scenario(E, 5) and not state.request_repair_material_for_scenario(E, 1), "Single order reserves bounded destination")
	state.refresh_communications_power()
	check.call(not state.material_order.cancel_uncommitted(state.warehouse), "Committed order cannot discard stock")
	check.call(not state.warehouse.begin_release(E, 5, 999), "Station rejects foreign recipient")
	_restore(state, check, "handler commitment")
	var order: Dictionary = state.material_order.export_state().order
	check.call(order.serial == 2, "Canceled identity is not reused")
	for second in range(90):
		if _phase(state) == Order.PREPARE:
			break
		state.advance(1.0)
	check.call(_phase(state) == Order.PREPARE, "Actual handler stages material and starts identified preparation")
	if _phase(state) != Order.PREPARE:
		return
	var before := state.export_state()
	check.call(before.warehouse.inventory.dispatch[E] == 5 and before.warehouse.demand[E] == 5 and state.warehouse.reclamation_capacity_inputs().allowance[E] == 20, "Dispatch preparation retains stock charge")
	_restore(state, check, "preparation")
	var bad := before.duplicate(true)
	bad.material_order.order.serial = before.material_order.next_serial
	check.call(not State.new().restore_candidate(bad).is_empty(), "Reject mismatched order serial")
	bad = before.duplicate(true)
	bad.material_order.order = {}
	check.call(not State.new().restore_candidate(bad).is_empty(), "Reject orphan dispatch claim")
	state.logistics.set_material_pickup_operational_for_scenario(false)
	state.refresh_communications_power()
	state.advance(5.0)
	check.call(_phase(state) == Order.PREPARE and not state.warehouse.ready_release().is_empty() and state.warehouse.outbound_demand(E) == 5, "Faulted MAT-01 delays carrier release")
	check.call(not state.logistics_material_reading().has("order"), "Faulted material terminal hides live order")
	_restore(state, check, "prepared blocked")
	state.logistics.set_material_pickup_operational_for_scenario(true)
	state.refresh_communications_power()
	state.advance(1.0)
	order = state.material_order.export_state().order
	check.call(order.phase == Order.TRANSIT and order.remaining == Order.TRANSIT_SECONDS and state.warehouse.outbound_demand(E) == 0 and state.warehouse.reclamation_capacity_inputs().allowance[E] == 25, "Exact release moves stock to carrier and begins full transit")
	if order.phase != Order.TRANSIT:
		return
	var restored := _restore(state, check, "transit")
	if restored != null:
		restored.advance(3.0)
		state.advance(1.0)
		state.advance(2.0)
		check.call(restored.export_state() == state.export_state(), "Material carrier partition/restore equivalence")
	else:
		state.advance(3.0)
	state.logistics.set_material_pickup_operational_for_scenario(false)
	state.refresh_communications_power()
	state.advance(float(Order.TRANSIT_SECONDS - 3))
	order = state.material_order.export_state().order
	check.call(order.phase == Order.RECEIVE and order.remaining == Order.RECEIPT_SECONDS, "Arrival creates no staged stock and spends no receipt work")
	state.advance(5.0)
	check.call(state.material_order.export_state().order == order, "MAT-01 fault pauses receipt")
	_restore(state, check, "paused receipt")
	state.logistics.set_material_pickup_operational_for_scenario(true)
	state.refresh_communications_power()
	state.advance(1.0)
	check.call(_phase(state) == Order.RECEIVE and state.logistics_material_reading().order.staged == 0, "First supplied receipt second does not stage material")
	_restore(state, check, "active receipt")
	state.advance(1.0)
	check.call(_phase(state) == Order.STAGED and state.logistics_material_reading().order.staged == 5, "Exact supplied receipt adopts full lot once")
	var final := state.export_state()
	var reading := state.logistics_material_reading()
	reading.order.units = 99
	check.call(state.export_state() == final and not state.material_order.cancel_uncommitted(state.warehouse) and not state.request_repair_material_for_scenario(E, 1), "Staged lot is retained, read-only and cannot be overwritten")
	state.advance(5.0)
	check.call(state.material_order.export_state() == final.material_order, "No automatic repair, consumption or duplicate delivery")
	_restore(state, check, "staged")
	bad = state.export_state()
	bad.material_order.order.remaining = 1
	check.call(not State.new().restore_candidate(bad).is_empty(), "Reject impossible staged timer")

	# Retain a return-capacity claim from release through acceptance.
	check.call(state._reclamation_capacity_inputs().allowance[E] == state.warehouse.reclamation_capacity_inputs().allowance[E] - 5, "Unused material has reserved warehouse return capacity")
	check.call(state.cancel_repair_material_for_scenario() and not state.cancel_repair_material_for_scenario(), "Committed cancellation is latched once")
	check.call(_phase(state) == Order.RETURN_PREPARE, "Staged cancel starts powered return preparation")
	state.logistics.set_material_pickup_operational_for_scenario(false)
	state.refresh_communications_power()
	state.advance(3.0)
	check.call(state.material_order.export_state().order.remaining == Order.RECEIPT_SECONDS, "Return preparation pauses when MAT-01 fails")
	state.logistics.set_material_pickup_operational_for_scenario(true)
	state.refresh_communications_power()
	state.advance(float(Order.RECEIPT_SECONDS))
	check.call(_phase(state) == Order.RETURN_TRANSIT and state.material_order.export_state().order.remaining == Order.TRANSIT_SECONDS, "Return release starts full transit")
	_restore(state, check, "return transit")
	check.call(state.warehouse.set_enabled(Warehouse.RECEIVING, false), "Return fixture isolates receiver")
	state.refresh_communications_power()
	state.advance(float(Order.TRANSIT_SECONDS))
	check.call(_phase(state) == Order.RETURN_RECEIVE and state.warehouse.receiving_handoff().is_empty(), "Return carrier waits without losing custody")
	_restore(state, check, "return waiting")
	check.call(state.warehouse.set_enabled(Warehouse.RECEIVING, true), "Return fixture reenables receiver")
	state.refresh_communications_power()
	for second in range(100):
		if state.material_order.matching_receipt(state.warehouse):
			break
		state.advance(1.0)
	check.call(state.material_order.matching_receipt(state.warehouse), "Return claims the actual receiver")
	if not state.material_order.matching_receipt(state.warehouse):
		return
	check.call(state._reclamation_capacity_inputs().allowance[E] == state.warehouse.reclamation_capacity_inputs().allowance[E] - (0 if state._reclamation_transfer.is_empty() or state._matching_reclamation_receipt() or state._reclamation_transfer.category != E else int(state._reclamation_transfer.units)), "Return receipt replaces external capacity charge")
	_restore(state, check, "return receiving")
	var invalid := state.export_state()
	invalid.warehouse.inventory.receipt.source_serial += 1
	check.call(not State.new().restore_candidate(invalid).is_empty(), "Reject mismatched return receipt")
	state.advance(float(Warehouse.handoff_seconds(5)))
	check.call(_phase(state).is_empty(), "Return acceptance retires canceled order")
	check.call(state.request_repair_material_for_scenario(E, 1), "Next order admitted after real return")
