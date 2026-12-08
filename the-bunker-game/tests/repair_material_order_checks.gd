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

static func run_station(check: Callable) -> void:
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
	bad.material_order.order.serial += 1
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
