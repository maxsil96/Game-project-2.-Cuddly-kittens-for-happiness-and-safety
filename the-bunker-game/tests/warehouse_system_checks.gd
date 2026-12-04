extends RefCounted
const Warehouse = preload("res://simulation/logistics/warehouse_system.gd")
const Inventory = preload("res://simulation/logistics/warehouse_inventory.gd")
const State = preload("res://simulation/station_state.gd")
const Session = preload("res://simulation/station_session.gd")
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
	check.call(Warehouse.handoff_seconds(1) == 2 and Warehouse.handoff_seconds(20) == 2
		and Warehouse.handoff_seconds(40) == 2, "Warehouse external handoff duration is independent of batch size")
	check.call(_step(owner, Warehouse.handoff_seconds(20) - 1) and owner.export_state().inventory.receiving[E] == 0,
		"Warehouse receipt requires two elapsed seconds")
	check.call(_step(owner, 1) and owner.export_state().inventory.receiving[E] == 20,
		"Warehouse receipt accepts at exact handoff boundary")
	# Separate fixture so both directions are eligible at the same boundary.
	owner = Warehouse.new()
	check.call(owner.begin_receipt(E, 20) and _step(owner, Warehouse.handoff_seconds(20), [])
		and owner.request_outbound(M, 20), "Warehouse prepares mixed workload")
	owner.reconcile([H1, H2])
	var s := owner.export_state()
	check.call(s.inventory.handlers[H1].direction == Inventory.OUTBOUND
		and s.inventory.handlers[H2].direction == Inventory.INBOUND, "Warehouse two handlers split directions")
	check.call(owner.requested_kw(H1) == 5.0 and owner.requested_kw(H2) == 5.0,
		"Warehouse active demand follows tasks")
	check.call(Warehouse.loaded_travel_seconds(1) == 9 and Warehouse.loaded_travel_seconds(3) == 9
		and Warehouse.loaded_travel_seconds(4) == 10 and Warehouse.loaded_travel_seconds(20) == 15,
		"Warehouse loaded travel has eight-second base plus rounded cargo penalty")
	for units in range(1, 21):
		check.call(Warehouse.loaded_travel_seconds(units) == 8 + ceili(float(units) / 3.0),
			"Warehouse loaded traversal formula at quantity %d" % units)
	check.call(_step(owner, 7) and not owner.export_state().inventory.handlers[H1].picked,
		"Warehouse positioning retains source custody")
	check.call(_step(owner, 1) and not owner.export_state().inventory.handlers[H1].picked
		and not owner.export_state().inventory.handlers[H2].picked, "Warehouse reaches both loading endpoints after eight seconds")
	var dwell_supply := {}
	for id in Warehouse.CONSUMERS:
		dwell_supply[id] = owner.requested_kw(id)
	var rack_load: Dictionary = owner.readings(dwell_supply).equipment[H1]
	check.call(rack_load.phase == "RACK LOAD" and rack_load.phase_remaining == 3
		and rack_load.task_remaining == 20, "Warehouse distinct three-second rack loading observation")
	var receiving_load: Dictionary = owner.readings(dwell_supply).equipment[H2]
	check.call(receiving_load.phase == "RCV LOAD" and receiving_load.phase_remaining == 2,
		"Warehouse distinct two-second receiving load observation")
	check.call(_step(owner, 1) and not owner.export_state().inventory.handlers[H2].picked
		and owner.export_state().inventory.receiving[E] == 20, "Warehouse receiving retains custody during loading")
	check.call(_step(owner, 1) and owner.export_state().inventory.handlers[H2].picked
		and owner.export_state().inventory.receiving[E] == 0
		and not owner.export_state().inventory.handlers[H1].picked
		and owner.export_state().inventory.stored[M] == 80, "Warehouse receiving pickup at ten seconds; rack loading still active")
	var loading_snapshot := owner.export_state()
	var loading_restore := Warehouse.new()
	check.call(loading_restore.restore_state(loading_snapshot) and _step(loading_restore, 1)
		and _step(owner, 1) and loading_restore.export_state() == owner.export_state()
		and owner.export_state().inventory.handlers[H1].picked
		and owner.export_state().inventory.stored[M] == 60, "Warehouse rack load completes after three supplied seconds and survives restore")
	s = owner.export_state()
	check.call(_step(owner, 8, [], [H1, H2]) and owner.export_state() == s,
		"Warehouse lost power retains progress and cargo")
	check.call(owner.set_operable_for_scenario(Warehouse.DISPATCH, false)
		and _step(owner, Warehouse.loaded_travel_seconds(20) - 1) and owner.export_state().inventory.stored[E] == 80
		and owner.export_state().timers[H2] == 3
		and owner.export_state().timers[H1] == Warehouse.loaded_travel_seconds(20) + Warehouse.DISPATCH_UNLOAD_SECONDS, "Warehouse blocked destination pauses outbound; inbound reaches rack")
	for id in Warehouse.CONSUMERS:
		dwell_supply[id] = owner.requested_kw(id)
	var rack_unload: Dictionary = owner.readings(dwell_supply).equipment[H2]
	check.call(rack_unload.phase == "RACK UNLOAD" and rack_unload.phase_remaining == 3,
		"Warehouse distinct three-second rack unloading observation")
	var unloading_snapshot := owner.export_state()
	check.call(_step(owner, 2, [], [H2]) and owner.export_state() == unloading_snapshot,
		"Warehouse interrupted rack unload retains cargo and clock")
	check.call(_step(owner, 2) and owner.export_state().inventory.stored[E] == 80
		and owner.export_state().inventory.handlers[H2].picked, "Warehouse rack unload retains cargo until completion")
	check.call(_step(owner, 1) and owner.export_state().inventory.stored[E] == 100,
		"Warehouse rack unload completes after three supplied seconds")
	check.call(owner.set_operable_for_scenario(Warehouse.DISPATCH, true)
		and owner.set_enabled(H1, false) and _step(owner, 7)
		and owner.export_state().timers[H1] == Warehouse.loaded_travel_seconds(20) + Warehouse.DISPATCH_UNLOAD_SECONDS, "Warehouse manual isolation retains cargo")
	check.call(owner.set_enabled(H1, true) and _step(owner, Warehouse.loaded_travel_seconds(20))
		and owner.export_state().inventory.dispatch[M] == 0, "Warehouse reaches dispatch before unloading")
	for id in Warehouse.CONSUMERS:
		dwell_supply[id] = owner.requested_kw(id)
	var dispatch_unload: Dictionary = owner.readings(dwell_supply).equipment[H1]
	check.call(dispatch_unload.phase == "DSP UNLOAD" and dispatch_unload.phase_remaining == 2,
		"Warehouse distinct two-second dispatch unloading observation")
	var dispatch_snapshot := owner.export_state()
	check.call(_step(owner, 1, [], [Warehouse.DISPATCH]) and owner.export_state() == dispatch_snapshot,
		"Warehouse dispatch power interruption freezes unloading")
	check.call(_step(owner, 1) and owner.export_state().inventory.dispatch[M] == 0,
		"Warehouse dispatch retains handler cargo until second unloading second")
	var restored := Warehouse.new()
	check.call(restored.restore_state(owner.export_state()) and _step(restored, 1)
		and _step(owner, 1) and restored.export_state() == owner.export_state()
		and owner.export_state().inventory.dispatch[M] == 20, "Warehouse loaded task restore and exact placement")
	check.call(owner.begin_release(M, 20) and _step(owner, Warehouse.handoff_seconds(20) - 1)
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
	check.call(owner.begin_receipt(E, 20) and _step(owner, Warehouse.handoff_seconds(20), [])
		and owner.request_outbound(M, 60), "Warehouse fairness workload")
	check.call(_step(owner, 28, [H1]) and owner.begin_release(M, 20)
		and _step(owner, 28, [H1]), "Warehouse completes two preferred outbound tasks")
	owner.reconcile([H1])
	check.call(owner.export_state().inventory.handlers[H1].direction == Inventory.INBOUND,
		"Warehouse third single-handler task serves waiting inbound")
	check.call(_step(owner, 28, [H1]) and owner.export_state().inventory.stored[E] == 100,
		"Warehouse bounded inbound waiting")

static func run_station(check: Callable) -> void:
	var session := Session.new()
	var state := session.state
	var initial := state.warehouse.export_state()
	var reading := state.warehouse_readings()
	check.call(reading.reporting and reading.racks.size() == 4 and reading.racks[0].stored == 80
		and reading.equipment.size() == 6, "Warehouse installed focused readings")
	for request in state.warehouse.requests():
		var consumer := state.electrical.consumer_reading(request.id)
		check.call(consumer.feeder_id == Warehouse.DEFAULT_FEEDER and consumer.requested_kw == request.requested_kw
			and consumer.minimum_kw == request.minimum_kw and consumer.delivered_kw >= request.requested_kw,
			"Warehouse installed consumer " + request.id)
	reading.racks[0].stored = 1
	check.call(state.warehouse.export_state() == initial, "Warehouse station projection is detached")
	state.advance(1.0)
	check.call(state.warehouse.export_state() == initial, "Warehouse normal play has no invented traffic")
	check.call(state.warehouse.begin_receipt(E, 20) and state.warehouse.request_outbound(M, 20),
		"Warehouse isolated station workload")
	state.refresh_communications_power()
	var outbound_pickup_seconds := Warehouse.POSITION_SECONDS + Warehouse.RACK_LOAD_SECONDS
	check.call(state.warehouse.export_state().timers[H1] == outbound_pickup_seconds
		and state.electrical.consumer_reading(H1).requested_kw == 5.0
		and state.electrical.consumer_reading(Warehouse.RECEIVING).requested_kw == 2.0,
		"Warehouse assignment requests actual work power before elapsed interval")
	var interval_demand: float = state.electrical.readings().demand_kw
	state.advance(0.375)
	check.call(state.warehouse.export_state().timers[H1] == outbound_pickup_seconds, "Warehouse no fractional advancement")
	state.advance(0.625)
	check.call(state.warehouse.export_state().timers[H1] == outbound_pickup_seconds - 1
		and is_equal_approx(state.electrical.readings().last_interval.served_kwh, interval_demand / 3600.0),
		"Warehouse whole-second actual work load accounted once")
	state.advance(19.0)
	var snapshot := state.export_state()
	check.call(snapshot.warehouse.inventory.handlers[H1].picked and snapshot.warehouse.inventory.handlers[H2].picked,
		"Warehouse two concurrent loaded handlers in live station")
	var restored := State.new()
	var problem := restored.restore_candidate(snapshot)
	check.call(problem.is_empty() and restored.export_state() == snapshot, "Warehouse station save round trip: " + problem)
	if problem.is_empty():
		state.advance(20.0)
		for i in range(20):
			restored.advance(1.0)
		check.call(state.export_state() == restored.export_state(), "Warehouse partitioned restored station continuation")
	# Reset to an in-flight candidate for isolated electrical tests.
	restored = State.new()
	if restored.restore_candidate(snapshot).is_empty():
		state = restored
		session.state = state
		check.call(state.electrical.set_connected("FDR-02", false) and state.electrical.assign_consumer(H1, "FDR-02"),
			"Warehouse isolate one handler")
		state.refresh_communications_power()
		var before := state.warehouse.export_state()
		state.advance(2.0)
		check.call(state.warehouse.export_state().timers[H1] == before.timers[H1]
			and state.warehouse.export_state().timers[H2] == before.timers[H2] - 2,
			"Warehouse independent elapsed allocation")
		check.call(not state.warehouse_readings().equipment[H1].reporting
			and not state.warehouse_readings().equipment[H1].has("job"), "Warehouse no live cargo reading through shed supply")
		check.call(session.warehouse_command("disable", H2).accepted
			and state.electrical.consumer_reading(H2).requested_kw == 0.0,
			"Warehouse validated isolation affects power without advancing")
		before = state.warehouse.export_state()
		check.call(not session.warehouse_command("inject", H2).accepted
			and not session.warehouse_command("disable", "UNKNOWN").accepted
			and state.warehouse.export_state() == before, "Warehouse rejects unsupported commands")
		check.call(state.electrical.set_connected("FDR-03", false), "Warehouse blackout fixture")
		state.refresh_communications_power()
		reading = state.warehouse_readings()
		check.call(not reading.reporting and not reading.racks[0].has("stored"), "Warehouse blackout does not report empty stock")
		var bad := state.export_state()
		bad.warehouse.timers[H1] = -1
		check.call(not State.new().restore_candidate(bad).is_empty(), "Warehouse station rejects corrupt phase")
	session.free()
