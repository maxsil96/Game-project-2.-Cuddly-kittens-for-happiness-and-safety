extends RefCounted
const Warehouse = preload("res://simulation/logistics/warehouse_system.gd")
const Inventory = preload("res://simulation/logistics/warehouse_inventory.gd")
const E := "ELECTRICAL"
const M := "MECHANICAL"
const H1 := "HND-01"
const H2 := "HND-02"

static func _step(owner: Warehouse, seconds: int, ready: Array = [H1, H2], cut: Array = []) -> bool:
	for i in range(seconds):
		owner.reconcile(ready)
		var supply := {}
		for id in Warehouse.CONSUMERS:
			supply[id] = 0.0 if id in cut else owner.requested_kw(id)
		if not owner.advance_interval(supply):
			return false
	return true

static func run(check: Callable) -> void:
	var owner := Warehouse.new()
	var initial := owner.export_state()
	check.call(_step(owner, 120) and owner.export_state() == initial, "Warehouse idle does not invent traffic")
	check.call(owner.begin_receipt(E, 20) and not owner.begin_receipt(M, 1)
		and owner.request_outbound(M, 20), "Warehouse admits bounded explicit work")
	check.call(_step(owner, 9) and owner.export_state().inventory.receiving[E] == 0,
		"Warehouse receipt requires ten elapsed seconds")
	check.call(_step(owner, 1) and owner.export_state().inventory.receiving[E] == 20,
		"Warehouse receipt accepts at exact handoff boundary")
	# Separate fixture so both directions are eligible at the same boundary.
	owner = Warehouse.new()
	check.call(owner.begin_receipt(E, 20) and _step(owner, 10, [])
		and owner.request_outbound(M, 20), "Warehouse prepares mixed workload")
	owner.reconcile([H1, H2])
	var s := owner.export_state()
	check.call(s.inventory.handlers[H1].direction == Inventory.OUTBOUND
		and s.inventory.handlers[H2].direction == Inventory.INBOUND, "Warehouse two handlers split directions")
	check.call(owner.requested_kw(H1) == 5.0 and owner.requested_kw(H2) == 5.0,
		"Warehouse active demand follows tasks")
	check.call(_step(owner, 4) and not owner.export_state().inventory.handlers[H1].picked,
		"Warehouse positioning retains source custody")
	check.call(_step(owner, 1) and owner.export_state().inventory.handlers[H1].picked
		and owner.export_state().inventory.handlers[H2].picked, "Warehouse pickup at five seconds")
	s = owner.export_state()
	check.call(_step(owner, 8, [], [H1, H2]) and owner.export_state() == s,
		"Warehouse lost power retains progress and cargo")
	check.call(owner.set_operable_for_scenario(Warehouse.DISPATCH, false)
		and _step(owner, 20) and owner.export_state().inventory.stored[E] == 100
		and owner.export_state().timers[H1] == 20, "Warehouse blocked destination pauses loaded outbound only")
	check.call(owner.set_operable_for_scenario(Warehouse.DISPATCH, true)
		and owner.set_enabled(H1, false) and _step(owner, 7)
		and owner.export_state().timers[H1] == 20, "Warehouse manual isolation retains cargo")
	check.call(owner.set_enabled(H1, true) and _step(owner, 19)
		and owner.export_state().inventory.dispatch[M] == 0, "Warehouse placement waits full carrying time")
	var restored := Warehouse.new()
	check.call(restored.restore_state(owner.export_state()) and _step(restored, 1)
		and _step(owner, 1) and restored.export_state() == owner.export_state()
		and owner.export_state().inventory.dispatch[M] == 20, "Warehouse loaded task restore and exact placement")
	check.call(owner.begin_release(M, 20) and _step(owner, 9)
		and owner.export_state().inventory.dispatch[M] == 20 and _step(owner, 1)
		and owner.export_state().demand[M] == 0, "Warehouse timed release retires demand once")
	s = owner.export_state()
	check.call(not owner.advance_interval({}) and owner.export_state() == s,
		"Warehouse rejects incomplete allocation atomically")
	var invalid := s.duplicate(true)
	invalid.timers[H1] = 1
	check.call(not owner.restore_state(invalid) and owner.export_state() == s,
		"Warehouse rejects timer without cargo claim")
	owner = Warehouse.new()
	check.call(owner.begin_receipt(E, 20) and _step(owner, 10, [])
		and owner.request_outbound(M, 60), "Warehouse fairness workload")
	check.call(_step(owner, 25, [H1]) and owner.begin_release(M, 20)
		and _step(owner, 25, [H1]), "Warehouse completes two preferred outbound tasks")
	owner.reconcile([H1])
	check.call(owner.export_state().inventory.handlers[H1].direction == Inventory.INBOUND,
		"Warehouse third single-handler task serves waiting inbound")
	check.call(_step(owner, 25, [H1]) and owner.export_state().inventory.stored[E] == 100,
		"Warehouse bounded inbound waiting")
