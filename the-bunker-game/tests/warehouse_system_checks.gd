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

static func _test_rail_identity(check: Callable) -> void:
	var graph := Warehouse.RailGraph.new()
	check.call(graph.node_ids().size() == 20 and graph.section_ids().size() == 20,
		"Warehouse coordinate-free graph matches installed topology")
	for start in graph.node_ids():
		for finish in graph.node_ids():
			var a := Warehouse.RailGraph.node_anchor(start)
			var b := Warehouse.RailGraph.node_anchor(finish)
			var routes := graph.candidates(a, b)
			check.call(not routes.is_empty() and routes.size() <= 2 and graph.valid_route(routes[0])
				and routes == graph.candidates(a, b), "Warehouse deterministic bounded model paths")
	var edge := "L-RACK-W:L-RACK-E"
	var middle := graph.section_anchor(edge, Warehouse.RailGraph.SCALE / 2)
	var route := graph.shortest(middle, Warehouse.RailGraph.node_anchor("L-RACK-E"))
	check.call(graph.valid_route(route) and graph.anchor_at(route, 0, 8) == middle
		and graph.anchor_at(route, 8, 8) == Warehouse.RailGraph.node_anchor("L-RACK-E"),
		"Warehouse model partial segment starts and arrives at exact node")
	var owner := Warehouse.new()
	check.call(owner.request_outbound(M, 20) and _step(owner, 4, [H1]), "Warehouse route identity fixture")
	var saved := owner.export_state()
	var anchor := owner.rail_anchor(H1)
	var restored := Warehouse.new()
	check.call(restored.restore_state(saved) and restored.rail_anchor(H1) == anchor
		and restored.export_state() == saved, "Warehouse authoritative route and location restore")
	check.call(_step(owner, 3, [H1], [H1]) and owner.rail_anchor(H1) == anchor
		and owner.export_state() == saved, "Warehouse route anchor freezes with interrupted supply")
	check.call(owner.fail_drive_for_scenario(H1)
		and owner.export_state().routes[H1].travel.start == anchor
		and owner.rail_anchor(H1) == anchor, "Warehouse retrieval starts at owner fault location")
	var corrupt := owner.export_state()
	corrupt.routes[H1].travel.pieces[0][0] = "UNKNOWN"
	check.call(not Warehouse.new().restore_state(corrupt), "Warehouse rejects unknown persisted section")
	check.call(_step(owner, Warehouse.RETRIEVAL_SECONDS, [], [H1])
		and owner.rail_anchor(H1) == Warehouse.RailGraph.node_anchor("DCK-01"),
		"Warehouse authoritative retrieval reaches dock before local inspection")

static func _test_obstructions(check: Callable) -> void:
	var graph := Warehouse.RailGraph.new()
	var bridge := graph.section_anchor("L-DOCK-L:L-SW-L", 5000)
	var left := Warehouse.RailGraph.node_anchor("DCK-01")
	var right := Warehouse.RailGraph.node_anchor("DCK-02")
	var rack := Warehouse.RailGraph.node_anchor("U-RACK-W")
	check.call(graph.shortest_avoiding(left, rack, bridge).is_empty()
		and not graph.shortest_avoiding(right, rack, bridge).is_empty(),
		"Warehouse bridge obstruction separates only affected component")
	check.call("L-SW-L" in graph.fouled_nodes(bridge)
		and "CROSS-L" in graph.blocked_sections(bridge)
		and "CROSS-R" not in graph.blocked_sections(bridge),
		"Warehouse short failed section fouls adjacent crossover")
	var switch_route := graph.shortest_avoiding(right, Warehouse.RailGraph.node_anchor("U-RECEIVING"), bridge)
	var switch_sections: Array = []
	for piece in switch_route.get("pieces", []):
		switch_sections.append(piece[0])
	check.call("CROSS-R" in switch_sections and "CROSS-L" not in switch_sections
		and graph.route_clear(switch_route, bridge),
		"Warehouse alternate receiving route must use right crossover")
	# Force the alternative left crossover: the unconstrained shortest
	# path from the right dock already uses CROSS-R and is safe.
	var unsafe := graph.shortest(right, Warehouse.RailGraph.node_anchor("U-RECEIVING"), ["L-DOCK-L:L-SW-L", "CROSS-R"])
	var unsafe_sections: Array = []
	for piece in unsafe.get("pieces", []):
		unsafe_sections.append(piece[0])
	check.call(graph.valid_route(unsafe) and "CROSS-L" in unsafe_sections
		and "CROSS-R" not in unsafe_sections and bridge.section not in unsafe_sections
		and not graph.route_clear(unsafe, bridge),
		"Warehouse rejects a section-clear route through a fouled switch")
	var central := graph.section_anchor("L-RACK-W:L-RACK-E", 5000)
	var detour := graph.shortest_avoiding(Warehouse.RailGraph.node_anchor("L-RACK-W"),
		Warehouse.RailGraph.node_anchor("L-RACK-E"), central)
	check.call(not detour.is_empty() and graph.route_clear(detour, central)
		and graph.route_weight(detour) > 210 * Warehouse.RailGraph.SCALE,
		"Warehouse central loop permits genuine alternate path")
	var escape := graph.shortest_avoiding(graph.section_anchor("L-DOCK-L:L-SW-L", 2000), left, bridge)
	check.call(not escape.is_empty() and graph.route_clear(escape, bridge),
		"Warehouse carriage already on obstructed section can exit without crossing failure")
	var junction := Warehouse.RailGraph.node_anchor("L-DOCK-L")
	check.call(graph.shortest_avoiding(left, rack, junction).is_empty()
		and not graph.shortest_avoiding(junction, left, junction).is_empty(),
		"Warehouse obstructed junction blocks entry but permits departure")
	# Commit both jobs before the fault; actual timers establish positions.
	var owner := Warehouse.new()
	check.call(owner.begin_receipt(E, 20) and _step(owner, Warehouse.handoff_seconds(20), [])
		and owner.request_outbound(M, 20) and _step(owner, 4), "Warehouse active reroute fixture")
	var before := owner.export_state()
	var healthy_anchor := owner.rail_anchor(H2)
	check.call(owner.set_dock_fault_for_scenario("DCK-01", true) and owner.fail_drive_for_scenario(H1),
		"Warehouse fault stops independent retrieval")
	var after := owner.export_state()
	var fault := owner.rail_anchor(H1)
	check.call(fault.get("section", "") == bridge.section
		and after.routes[H2].work.empty != before.routes[H2].work.empty
		and owner.rail_anchor(H2) == healthy_anchor
		and not after.routes[H2].blocked
		and graph.route_clear(after.routes[H2].work.empty, fault)
		and graph.route_clear(after.routes[H2].work.loaded, fault),
		"Warehouse active job replans from exact authoritative anchor")
	var actual_sections: Array = []
	for piece in after.routes[H2].work.empty.pieces:
		actual_sections.append(piece[0])
	check.call("CROSS-R" in actual_sections and "CROSS-L" not in actual_sections,
		"Warehouse actual reroute reverses toward clear right switch")
	check.call(after.inventory == before.inventory and after.timers[H2] >= before.timers[H2]
		and owner.requested_kw(H2) == 5.0,
		"Warehouse exceptional detour preserves custody and remaining budget")
	var restored := Warehouse.new()
	check.call(restored.restore_state(after) and restored.export_state() == after,
		"Warehouse detoured route restores exactly")
	check.call(_step(owner, 60) and _step(restored, 60)
		and owner.export_state() == restored.export_state()
		and owner.export_state().inventory.stored[E] == 100
		and owner.export_state().faults[H1],
		"Warehouse healthy handler completes accessible work despite stranded fault")

	# HND-02 is carrying a batch at the narrow left bridge as HND-01
	# departs its dock. No path exists from that component to either rack.
	owner = Warehouse.new()
	check.call(owner.begin_receipt(E, 20)
		and _step(owner, Warehouse.handoff_seconds(20), [])
		and _step(owner, Warehouse.POSITION_SECONDS + Warehouse.RECEIVING_LOAD_SECONDS + 7, [H2])
		and owner.request_outbound(M, 20) and _step(owner, 1),
		"Warehouse cut-off fixture")
	before = owner.export_state()
	check.call(owner.set_dock_fault_for_scenario("DCK-02", true) and owner.fail_drive_for_scenario(H2),
		"Warehouse loaded bridge failure")
	after = owner.export_state()
	check.call(owner.rail_anchor(H2).get("section", "") == bridge.section
		and after.routes[H1].blocked and after.inventory == before.inventory
		and after.timers[H1] == before.timers[H1] and owner.requested_kw(H1) == 1.0,
		"Warehouse disconnected committed work retains claims at standby")
	check.call(_step(owner, 3) and owner.export_state() == after,
		"Warehouse rail-blocked work and failed retrieval do not advance")
	restored = Warehouse.new()
	check.call(restored.restore_state(after) and restored.export_state() == after,
		"Warehouse suspended rail blockage survives restore")
	var invalid := after.duplicate(true)
	invalid.routes[H1].blocked = false
	check.call(not Warehouse.new().restore_state(invalid), "Warehouse rejects incoherent saved obstruction flag")
	check.call(owner.set_dock_fault_for_scenario("DCK-02", false) and _step(owner, Warehouse.RETRIEVAL_SECONDS)
		and not owner.export_state().routes[H1].blocked,
		"Warehouse actual retrieval releases inaccessible route")
	check.call(_step(owner, 60) and owner.export_state().inventory.dispatch[M] == 20
		and owner.export_state().inventory.stored[E] == 100,
		"Warehouse recovered operations deliver each original batch once")

static func _test_recovery_paths(check: Callable) -> void:
	var graph := Warehouse.RailGraph.new()
	var left := Warehouse.RailGraph.node_anchor("DCK-01")
	var right := Warehouse.RailGraph.node_anchor("DCK-02")
	var west := graph.section_anchor("SPUR-L", 5000)
	var east := graph.section_anchor("SPUR-R", 5000)
	var a := graph.shortest(west, left)
	var b := graph.shortest(east, right)
	check.call(not graph.recovery_conflict(a, west, left, b, east, right),
		"Warehouse disjoint retrieval intervals may run together")
	var across := graph.shortest(left, right)
	var reverse := graph.shortest(right, left)
	check.call(graph.recovery_conflict(across, left, right, reverse, right, left),
		"Warehouse opposing recovery sweeps cannot swap through one another")
	var owner := Warehouse.new()
	# Fault during an empty ordinary return: completed delivery is not a
	# new suspended task and never re-enters inventory custody.
	check.call(owner.request_outbound(M, 20) and _step(owner, Warehouse.handler_leg_seconds({"direction": Inventory.OUTBOUND, "units": 20}, false) + Warehouse.handler_leg_seconds({"direction": Inventory.OUTBOUND, "units": 20}, true), [H1])
		and _step(owner, 2, []), "Warehouse empty return fault fixture")
	var before := owner.export_state()
	var at := owner.rail_anchor(H1)
	check.call(before.parking[H1].mode == "RETURN" and not before.timers.has(H1)
		and owner.fail_drive_for_scenario(H1)
		and owner.export_state().routes[H1].retrieval_start == at and owner.rail_anchor(H1) == at,
		"Warehouse return fault starts at actual location without inventing task")
	var failed := owner.export_state()
	var restored := Warehouse.new()
	check.call(restored.restore_state(failed) and _step(owner, 27, []) and _step(restored, 27, [])
		and restored.export_state() == owner.export_state()
		and owner.export_state().inventory == before.inventory and not owner.export_state().faults[H1]
		and owner.export_state().parking[H1].mode == "PARKED",
		"Warehouse empty return failure recovers and restores without duplicate custody")

	# Fail a loaded handler twice, the second time during redeployment.
	owner = Warehouse.new()
	check.call(owner.request_outbound(M, 20) and _step(owner, 15, [H1]), "Warehouse redeployment fault fixture")
	before = owner.export_state()
	var resume := owner.rail_anchor(H1)
	check.call(owner.fail_drive_for_scenario(H1) and _step(owner, 27, [])
		and _step(owner, 3, [H1]), "Warehouse repaired handler enters redeployment")
	at = owner.rail_anchor(H1)
	check.call(owner.export_state().parking[H1].mode == "REDEPLOY" and owner.fail_drive_for_scenario(H1)
		and owner.export_state().routes[H1].retrieval_start == at
		and owner.rail_anchor(H1) == at and owner.export_state().timers == before.timers,
		"Warehouse redeployment fault separates physical fault location from preserved work")
	failed = owner.export_state()
	restored = Warehouse.new()
	check.call(restored.restore_state(failed) and _step(owner, 27, []) and _step(restored, 27, [])
		and _step(owner, Warehouse.REDEPLOY_SECONDS, [H1]) and _step(restored, Warehouse.REDEPLOY_SECONDS, [H1])
		and owner.rail_anchor(H1) == resume and restored.export_state() == owner.export_state()
		and owner.export_state().timers == before.timers and owner.export_state().inventory == before.inventory,
		"Warehouse second recovery returns to original suspended phase without spending task clock")
	check.call(_step(owner, int(before.timers[H1]), [H1])
		and owner.export_state().inventory.dispatch[M] == 20,
		"Warehouse repeated retrieval still delivers committed cargo once")

	# Both fail on disjoint dock spurs. There is no ordinary shared
	# traffic reservation and no artificial global recovery serialization.
	owner = Warehouse.new()
	check.call(owner.request_outbound(M, 40) and _step(owner, 1)
		and owner.fail_drive_for_scenario(H1) and owner.fail_drive_for_scenario(H2),
		"Warehouse simultaneous disjoint drive failures")
	check.call(owner.requested_kw("DCK-01") == 3.0 and owner.requested_kw("DCK-02") == 3.0
		and _step(owner, 1, [])
		and owner.export_state().parking[H1].remaining == Warehouse.RETRIEVAL_SECONDS - 1
		and owner.export_state().parking[H2].remaining == Warehouse.RETRIEVAL_SECONDS - 1,
		"Warehouse both disjoint recoveries consume one supplied interval")

	# Real dual-failure debug fixture. The second carriage is trapped on
	# the receiving tail, while the first can withdraw to its left dock.
	var session := Session.new()
	session.set_config_paused(true)
	check.call(session.start_logistics_debug("warehouse_dual_recovery"), "Warehouse isolated dual recovery fixture")
	session.set_config_paused(false)
	var state := session.state
	owner = state.warehouse
	before = owner.export_state()
	check.call(before.faults[H1] and before.faults[H2] and before.routes[H2].blocked
		and not before.routes[H1].blocked and owner.requested_kw("DCK-02") == 0.5
		and owner.requested_kw("DCK-01") == 0.0, "Warehouse second retrieval waits on real obstruction")
	state.advance(3.0)
	check.call(owner.export_state() == before, "Warehouse dual failure remains stationary while clearing dock isolated")
	check.call(session.warehouse_command("enable", "DCK-01").accepted,
		"Warehouse operator restores clearing dock")
	var saved := state.export_state()
	var restored_state := State.new(null, false)
	var problem := restored_state.restore_candidate(saved)
	check.call(problem.is_empty(), "Warehouse dual recovery station restore: " + problem)
	state.advance(1.0)
	check.call(owner.export_state().parking[H1].remaining == int(before.parking[H1].remaining) - 1
		and owner.export_state().parking[H2].remaining == before.parking[H2].remaining,
		"Warehouse waiting recovery cannot spend first clearing interval retroactively")
	state.advance(180.0)
	check.call(not owner.export_state().faults[H1] and not owner.export_state().faults[H2]
		and owner.export_state().inventory.stored[E] == 100
		and owner.export_state().inventory.dispatch[M] == 20,
		"Warehouse clearing first recovery releases second and conserves both batches")
	if problem.is_empty():
		restored_state.advance(181.0)
		check.call(restored_state.export_state() == state.export_state(), "Warehouse dual recovery continuation deterministic after restore")
	session.free()

static func run(check: Callable) -> void:
	_test_identified_release(check)
	_test_periodic_local_inspections(check)
	_test_local_recovery_evidence(check)
	_test_rail_identity(check)
	_test_obstructions(check)
	_test_recovery_paths(check)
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
	check.call(rack_load.rail_anchor == s.routes[H1].work.empty.finish
		and rack_load.rail_work == s.routes[H1].work, "Warehouse endpoint dwell retains observed authoritative route")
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
	var suspended_time: int = owner.export_state().timers[H1]
	check.call(owner.set_enabled(H1, false), "Warehouse accepts graceful shutdown request on blocked loaded task")
	owner.reconcile([H1, H2])
	var returning := owner.export_state()
	check.call(returning.parking[H1].mode == "RETURN" and returning.parking[H1].remaining == Warehouse.RETURN_SECONDS
		and returning.enabled[H1] and returning.parking[H1].shutdown and owner.requested_kw(H1) == 5.0,
		"Warehouse blocked loaded handler returns on its own drive before isolation")
	var return_restore := Warehouse.new()
	check.call(return_restore.restore_state(returning) and _step(return_restore, 1, [], [H1, H2])
		and _step(owner, 1, [], [H1, H2]) and return_restore.export_state() == owner.export_state()
		and owner.export_state() == returning, "Warehouse interrupted return freezes both timers and survives restore")
	check.call(_step(owner, Warehouse.RETURN_SECONDS - 1) and owner.export_state().enabled[H1]
		and owner.export_state().parking[H1].remaining == 1, "Warehouse no early isolation during return")
	check.call(_step(owner, 1) and not owner.export_state().enabled[H1]
		and owner.export_state().parking[H1].mode == "PARKED"
		and owner.export_state().inventory.handlers[H1].picked
		and owner.export_state().timers[H1] == suspended_time and owner.requested_kw(H1) == 0.0,
		"Warehouse parked OFF preserves loaded task, time and cargo")
	check.call(owner.set_enabled(H1, true) and _step(owner, 2)
		and owner.export_state().parking[H1].mode == "PARKED"
		and owner.export_state().timers[H1] == suspended_time and owner.requested_kw(H1) == 1.0,
		"Warehouse re-enabled blocked task waits at dock at standby power")
	check.call(owner.set_operable_for_scenario(Warehouse.DISPATCH, true)
		and _step(owner, Warehouse.REDEPLOY_SECONDS - 1)
		and owner.export_state().parking[H1].mode == "REDEPLOY"
		and owner.export_state().timers[H1] == suspended_time, "Warehouse redeployment preserves task clock")
	var redeploy_snapshot := owner.export_state()
	var redeploy_restore := Warehouse.new()
	check.call(redeploy_restore.restore_state(redeploy_snapshot) and _step(redeploy_restore, 1)
		and _step(owner, 1) and redeploy_restore.export_state() == owner.export_state()
		and owner.export_state().parking[H1].mode == "WORK"
		and owner.export_state().timers[H1] == suspended_time, "Warehouse resumes original task only after redeployment boundary")
	check.call(_step(owner, Warehouse.loaded_travel_seconds(20))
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
	# Healthy shutdown finishes work, prevents new admissions and powers
	# the return even if another demand is waiting.
	owner = Warehouse.new()
	check.call(owner.request_outbound(M, 40), "Warehouse graceful shutdown workload")
	check.call(_step(owner, 1, [H1]) and owner.set_enabled(H1, false)
		and owner.requested_kw(H1) == 5.0 and owner.export_state().parking[H1].shutdown,
		"Warehouse active shutdown intent does not isolate drive")
	check.call(owner.set_enabled(H1, true) and not owner.export_state().parking[H1].shutdown
		and owner.set_enabled(H1, false), "Warehouse cancels and can reissue shutdown")
	check.call(_step(owner, 27, [H1]) and owner.export_state().inventory.dispatch[M] == 20
		and owner.export_state().inventory.handlers.is_empty(), "Warehouse shutdown completes existing viable task only")
	owner.reconcile([H1])
	check.call(owner.export_state().parking[H1].mode == "RETURN"
		and owner.export_state().parking[H1].remaining == Warehouse.RETURN_SECONDS, "Warehouse shutdown return admitted at delivery boundary")
	check.call(owner.set_operable_for_scenario(H1, false) and _step(owner, 3, [H1])
		and owner.export_state().parking[H1].remaining == Warehouse.RETURN_SECONDS
		and owner.export_state().enabled[H1], "Warehouse disabling fault cannot assert parking")
	check.call(owner.set_operable_for_scenario(H1, true) and _step(owner, Warehouse.RETURN_SECONDS, [H1])
		and owner.export_state().parking[H1].mode == "PARKED" and not owner.export_state().enabled[H1]
		and owner.export_state().inventory.dispatch[M] == 20, "Warehouse healthy recovery finishes parking before isolation")
	check.call(owner.set_enabled(H1, true) and _step(owner, 28, [H1])
		and owner.export_state().inventory.dispatch[M] == 40, "Warehouse re-enabled parked handler admits new work")
	owner.reconcile([H1])
	check.call(owner.export_state().parking[H1].mode == "RETURN" and owner.requested_kw(H1) == 5.0,
		"Warehouse ordinary idle return is authoritative and powered")
	check.call(owner.begin_release(M, 20) and owner.request_outbound(E, 1)
		and _step(owner, Warehouse.handoff_seconds(20), [H1])
		and _step(owner, 1, [H1]) and owner.export_state().parking[H1].mode == "WORK",
		"Warehouse new assignment interrupts ordinary idle return")
	var corrupt := owner.export_state()
	corrupt.parking[H1].mode = "PARKED"
	corrupt.parking[H1].remaining = 1
	check.call(not Warehouse.new().restore_state(corrupt), "Warehouse rejects incoherent parking timer")
	_test_local_recovery(check)

static func _test_local_recovery(check: Callable) -> void:
	var owner := Warehouse.new()
	var dock := Warehouse.DOCKS[0]
	check.call(owner.request_outbound(M, 20) and _step(owner, 15, [H1]), "Warehouse recovery fixture has loaded travelling handler")
	var before := owner.export_state()
	check.call(before.inventory.handlers[H1].picked and owner.fail_drive_for_scenario(H1)
		and owner.requested_kw(H1) == 0.0 and owner.requested_kw(dock) == Warehouse.DOCK_ACTIVE_KW,
		"Warehouse independent dock drives recovery without handler power")
	var failed := owner.export_state()
	check.call(failed.parking[H1].mode == "RETRIEVE" and failed.parking[H1].remaining == Warehouse.RETRIEVAL_SECONDS,
		"Warehouse failed drive begins real retrieval, not teleportation")
	check.call(_step(owner, 2, [], [dock]) and owner.export_state() == failed,
		"Warehouse retrieval waits through dock supply loss")
	check.call(owner.set_dock_fault_for_scenario(dock, true) and _step(owner, 3, [])
		and owner.export_state().parking[H1].remaining == Warehouse.RETRIEVAL_SECONDS
		and owner.requested_kw(dock) == Warehouse.DOCK_STANDBY_KW,
		"Warehouse failed dock cannot retrieve failed handler")
	var supply := {}
	for id in Warehouse.CONSUMERS:
		supply[id] = owner.requested_kw(id)
	var readings := owner.readings(supply)
	check.call(readings.equipment[dock].maintenance.phase == "ESCALATE"
		and readings.equipment[H1].travel.kind == "RETRIEVE" and readings.equipment[H1].status == "BLOCKED"
		and not readings.equipment[H1].has("job"), "Warehouse observed escalation and no fictitious primary cargo telemetry")
	check.call(owner.set_dock_fault_for_scenario(dock, false) and _step(owner, Warehouse.RETRIEVAL_SECONDS - 1, [], [H1])
		and owner.export_state().parking[H1].mode == "RETRIEVE"
		and owner.export_state().maintenance[H1].phase == "IDLE", "Warehouse cannot inspect before actual dock arrival")
	var saved := owner.export_state()
	var restored := Warehouse.new()
	check.call(restored.restore_state(saved) and _step(restored, 1, [], [H1])
		and _step(owner, 1, [], [H1]) and restored.export_state() == owner.export_state()
		and owner.export_state().parking[H1].mode == "PARKED"
		and owner.export_state().maintenance[H1].remaining == Warehouse.LOCAL_INSPECTION_SECONDS,
		"Warehouse retrieval restore and exact physical arrival")
	check.call(_step(owner, Warehouse.LOCAL_INSPECTION_SECONDS, [], [H1])
		and owner.export_state().maintenance[H1].phase == "REPAIR"
		and owner.export_state().faults[H1], "Warehouse local inspection precedes material-free repair")
	check.call(owner.set_enabled(dock, false), "Warehouse independent dock isolation")
	saved = owner.export_state()
	check.call(_step(owner, 3, []) and owner.export_state() == saved,
		"Warehouse isolated dock pauses repair")
	check.call(owner.set_enabled(dock, true) and _step(owner, Warehouse.LOCAL_REPAIR_SECONDS - 1, [], [H1])
		and owner.export_state().faults[H1], "Warehouse no early physical repair")
	check.call(_step(owner, 1, [], [H1]) and not owner.export_state().faults[H1]
		and owner.export_state().inventory == before.inventory and owner.export_state().timers == before.timers,
		"Warehouse repair preserves task and custody exactly")
	check.call(_step(owner, Warehouse.REDEPLOY_SECONDS, [H1])
		and owner.export_state().parking[H1].mode == "WORK" and owner.export_state().timers == before.timers,
		"Warehouse repaired handler redeploys before resuming preserved task")
	check.call(_step(owner, int(before.timers[H1]), [H1]) and owner.export_state().inventory.dispatch[M] == 20,
		"Warehouse repaired task delivers cargo exactly once")
	owner = Warehouse.new()
	check.call(owner.set_enabled(H1, false) and owner.fail_drive_for_scenario(H1)
		and _step(owner, Warehouse.LOCAL_INSPECTION_SECONDS + Warehouse.LOCAL_REPAIR_SECONDS, [], [H1])
		and not owner.export_state().faults[H1] and not owner.export_state().enabled[H1]
		and owner.requested_kw(H1) == 0.0, "Warehouse independent dock repairs isolated parked handler without enabling it")

static func run_station(check: Callable) -> void:
	_test_idle_demand_reuse(check)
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
		var shutdown_timer: int = state.warehouse.export_state().timers[H2]
		check.call(session.warehouse_command("disable", H2).accepted
			and state.electrical.consumer_reading(H2).requested_kw == 5.0
			and state.warehouse.export_state().parking[H2].shutdown
			and state.warehouse.export_state().timers[H2] == shutdown_timer,
			"Warehouse validated shutdown preserves active power and task time without advancing")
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
	_test_external_servicing(check)
	_test_external_repair_boundary(check)

static func _test_external_servicing(check: Callable) -> void:
	var session := Session.new()
	session.set_config_paused(true)
	check.call(session.start_logistics_debug("warehouse_escalation"), "Warehouse isolated double-fault fixture")
	session.set_config_paused(false)
	var state := session.state
	var dock := Warehouse.DOCKS[0]
	var before := state.warehouse.export_state()
	check.call(state.routine_service_targets().size() == 10
		and dock in state.routine_service_targets() and H1 in state.routine_service_targets()
		and H2 not in state.routine_service_targets(), "Warehouse dynamic external roster covers failed local pair only")
	check.call(not session.equipment_service_command("REPAIR", dock).accepted
		and not session.equipment_service_command("INSPECT", H2).accepted,
		"Warehouse repair needs diagnosis; healthy local pair excludes external service")
	var inspection := session.equipment_service_command("INSPECT", dock)
	check.call(inspection.accepted, "Warehouse external inspection dispatches actual drone")
	state.advance(39.0)
	check.call(state.warehouse.service_evidence(dock).last.is_empty()
		and state.warehouse.export_state().parking[H1] == before.parking[H1],
		"Warehouse inspection cannot diagnose early or retrieve through failed dock")
	state.advance(1.0)
	check.call(state.warehouse.service_evidence(dock).last.get("finding") == Warehouse.FINDING_FAULT
		and state.equipment_service_reading(dock).actions.REPAIR.available,
		"Warehouse received external diagnosis authorizes repair before drone return")
	var repair := session.equipment_service_command("REPAIR", dock)
	check.call(repair.accepted, "Warehouse shared repair drone dispatch")
	var saved := state.export_state()
	var restored := State.new()
	var problem := restored.restore_candidate(saved)
	check.call(problem.is_empty() and restored.export_state() == saved, "Warehouse external mission restore: " + problem)
	state.advance(39.0)
	check.call(state.warehouse.export_state().faults[dock]
		and state.warehouse.export_state().parking[H1] == before.parking[H1],
		"Warehouse failed dock persists until external work completes")
	state.advance(1.0)
	check.call(not state.warehouse.export_state().faults[dock]
		and state.warehouse.export_state().parking[H1].remaining == Warehouse.RETRIEVAL_SECONDS
		and state.warehouse.service_evidence(dock).outcomes.REPAIR.success,
		"Warehouse external dock repair restores capability without retroactive retrieval")
	if problem.is_empty():
		restored.advance(40.0)
		check.call(restored.export_state() == state.export_state(), "Warehouse external servicing restore continuation")
	check.call(dock not in state.routine_service_targets() and H1 not in state.routine_service_targets()
		and state.warehouse.service_evidence(dock).last.get("finding") == Warehouse.FINDING_FAULT,
		"Warehouse restored local coverage preserves received external evidence")
	state.advance(float(Warehouse.RETRIEVAL_SECONDS + Warehouse.LOCAL_INSPECTION_SECONDS + Warehouse.LOCAL_REPAIR_SECONDS))
	check.call(not state.warehouse.export_state().faults[H1]
		and state.warehouse.export_state().parking[H1].mode == "REDEPLOY"
		and state.warehouse.export_state().timers[H1] == before.timers[H1],
		"Warehouse repaired dock independently recovers handler and preserves suspended task")
	var completed := state.export_state()
	check.call(State.new().restore_candidate(completed).is_empty(), "Warehouse multi-owner service evidence restores coherently")
	session.free()
	# Exercise representative stationary faults independently of scenario gates.
	var owner := Warehouse.new()
	for target in Warehouse.RACK_IDS + [Warehouse.RECEIVING, Warehouse.DISPATCH]:
		check.call(owner.fail_external_equipment_for_scenario(target)
			and owner.acquire_service_finding(target, 1) == Warehouse.FINDING_FAULT
			and owner.complete_service_repair(target, 2)
			and owner.acquire_service_finding(target, 3) == Warehouse.FINDING_CLEAR,
			"Warehouse stationary representative inspection/repair " + target)

# Explicit boundary time for the scheduled service fixture. Other owner
# fixtures continue to exercise mechanics independently of the calendar.
static func _local_tick(owner: Warehouse, now: int, cut: Array = [], ready: Array = [H1, H2]) -> bool:
	owner.reconcile(ready, [Warehouse.RECEIVING, Warehouse.DISPATCH], now)
	var supply := {}
	for id in Warehouse.CONSUMERS:
		supply[id] = 0.0 if id in cut else owner.requested_kw(id)
	return owner.advance_interval(supply, now + 1)

static func _test_periodic_local_inspections(check: Callable) -> void:
	var owner := Warehouse.new()
	var due := Warehouse.ROUTINE_INSPECTION_INTERVAL
	var dock := Warehouse.DOCKS[0]
	check.call(_local_tick(owner, due - 1) and owner.requested_kw(dock) == Warehouse.DOCK_STANDBY_KW,
		"Warehouse routine inspection does not start before due boundary")
	owner.reconcile([H1, H2], [Warehouse.RECEIVING, Warehouse.DISPATCH], due)
	var before := owner.export_state()
	check.call(before.maintenance[H1] == {"phase": "ROUTINE", "remaining": Warehouse.LOCAL_INSPECTION_SECONDS}
		and before.maintenance[H2].phase == "IDLE" and owner.requested_kw(dock) == Warehouse.DOCK_ACTIVE_KW,
		"Warehouse staggered routine inspection admits full dock demand")
	check.call(_local_tick(owner, due, [dock]) and owner.export_state() == before,
		"Warehouse unsupplied inspection does not advance or issue evidence")
	check.call(_local_tick(owner, due + 1) and owner.export_state().maintenance[H1].remaining == Warehouse.LOCAL_INSPECTION_SECONDS - 1,
		"Warehouse supplied inspection advances exactly once")
	var saved := owner.export_state()
	var restored := Warehouse.new()
	check.call(restored.restore_state(saved, due + 2), "Warehouse active routine inspection restores")
	var bad := saved.duplicate(true)
	bad.local_inspections[H1].due_at += 1
	check.call(not Warehouse.new().restore_state(bad, due + 2), "Warehouse rejects inconsistent inspection schedule")
	for i in range(Warehouse.LOCAL_INSPECTION_SECONDS - 1):
		_local_tick(owner, due + 2 + i)
		_local_tick(restored, due + 2 + i)
	var completed := owner.export_state()
	check.call(completed == restored.export_state() and completed.inventory == before.inventory
		and completed.local_inspections[H1].last.acquired_at == due + Warehouse.LOCAL_INSPECTION_SECONDS + 1
		and completed.local_inspections[H1].last.finding == Warehouse.FINDING_CLEAR
		and completed.local_inspections[H1].due_at == completed.local_inspections[H1].last.acquired_at + due
		and owner.service_evidence(H1).last.is_empty(),
		"Warehouse completed pair check preserves custody, repeats from receipt and remains independent of external evidence")
	check.call(owner.local_inspection_reading(dock, {}).last == owner.local_inspection_reading(H1, {}).last
		and not owner.local_inspection_reading(dock, {}).reporting
		and not owner.local_inspection_reading(dock, {}).has("maintenance"),
		"Warehouse pair shares acquired evidence without inventing live progress")
	owner = Warehouse.new()
	owner.reconcile([H1], [Warehouse.RECEIVING, Warehouse.DISPATCH], due)
	check.call(owner.set_enabled(dock, false) and owner.export_state().maintenance[H1].phase == "IDLE"
		and H1 in owner.routine_external_targets() and dock in owner.routine_external_targets(),
		"Warehouse loss of local coverage cancels routine check and returns pair to external rota")
	check.call(owner.set_enabled(dock, true) and _local_tick(owner, due + 1)
		and owner.export_state().maintenance[H1].remaining == Warehouse.LOCAL_INSPECTION_SECONDS - 1
		and H1 not in owner.routine_external_targets(), "Warehouse overdue local coverage resumes with a fresh check")
	owner = Warehouse.new()
	check.call(owner.request_outbound(M, 40) and _local_tick(owner, due - 1, [], [H1]),
		"Warehouse due-under-load fixture")
	var committed := owner.export_state()
	check.call(_local_tick(owner, due, [], [H1]) and owner.export_state().maintenance[H1].phase == "IDLE"
		and owner.export_state().timers[H1] == committed.timers[H1] - 1,
		"Warehouse due inspection does not interrupt committed handling")
	var inspected := false
	for i in range(70):
		_local_tick(owner, due + 1 + i, [], [H1])
		if not owner.export_state().local_inspections[H1].last.is_empty():
			inspected = true
			break
	check.call(inspected and owner.export_state().inventory.dispatch[M] == 20
		and owner.export_state().parking[H1].mode == "PARKED",
		"Warehouse due handler delivers first batch and parks for inspection before taking another")
	# Isolate scheduled idle warehouse inspection from commissioned supply traffic.
	var state := State.new(null, false)
	state.advance(float(due))
	var snapshot := state.export_state()
	var station_restored := State.new(null, false)
	var problem := station_restored.restore_candidate(snapshot)
	check.call(snapshot.warehouse.maintenance[H1].phase == "ROUTINE"
		and state.electrical.consumer_reading(dock).requested_kw == Warehouse.DOCK_ACTIVE_KW
		and state.equipment_service_reading(H1).local_inspection.maintenance.phase == "ROUTINE"
		and problem.is_empty(), "Warehouse station scheduled inspection and power restore: " + problem)
	if problem.is_empty():
		state.advance(float(Warehouse.LOCAL_INSPECTION_SECONDS))
		for i in range(Warehouse.LOCAL_INSPECTION_SECONDS):
			station_restored.advance(1.0)
		check.call(state.export_state() == station_restored.export_state()
			and state.equipment_service_reading(dock).local_inspection.last.acquired_at == State.SCENARIO_START_SECONDS + due + Warehouse.LOCAL_INSPECTION_SECONDS,
			"Warehouse station partitioned inspection continuation and receipt timestamp")

# Restore a failed dock during a conflicting retrieval interval. The
# pre-completion DCK-02 allocation is still authoritative for that second.
static func _test_external_repair_boundary(check: Callable) -> void:
	var session := Session.new()
	var state := session.state
	var owner := state.warehouse
	var first_dock := Warehouse.DOCKS[0]
	var second_dock := Warehouse.DOCKS[1]
	var setup := owner.set_enabled(H1, false) and owner.begin_receipt(E, 20)
	state.refresh_communications_power()
	state.advance(float(Warehouse.EXTERNAL_HANDOFF_SECONDS + 6))
	setup = setup and owner.request_outbound(M, 20) and owner.set_enabled(H1, true)
	state.refresh_communications_power()
	state.advance(1.0)
	setup = setup and owner.set_dock_fault_for_scenario(first_dock, true) and owner.fail_drive_for_scenario(H1) and owner.fail_drive_for_scenario(H2)
	state.refresh_communications_power()
	# Hold the second dock without losing coverage or changing eligibility.
	setup = setup and state.electrical.set_connected("FDR-02", false) and state.electrical.assign_consumer(second_dock, "FDR-02")
	state.refresh_communications_power()
	var before := owner.export_state()
	var shadow := Warehouse.new(State.SCENARIO_START_SECONDS)
	var conflict := shadow.restore_state(before, state.scenario_seconds()) and shadow.set_dock_fault_for_scenario(first_dock, false)
	check.call(setup and conflict and owner.requested_kw(second_dock) == Warehouse.DOCK_ACTIVE_KW
		and shadow.requested_kw(second_dock) == Warehouse.DOCK_STANDBY_KW,
		"Warehouse external repair fixture changes a conflicting retrieval from active to interlock")
	if not setup or not conflict or shadow.requested_kw(second_dock) != Warehouse.DOCK_STANDBY_KW:
		session.free()
		return
	var inspected: bool = session.equipment_service_command("INSPECT", first_dock).accepted
	check.call(inspected, "Warehouse conflicting dock inspection dispatched")
	state.advance(40.0)
	var dispatched: bool = session.equipment_service_command("REPAIR", first_dock).accepted
	check.call(dispatched, "Warehouse conflicting dock repair dispatched")
	if not dispatched:
		session.free()
		return
	state.advance(39.0)
	check.call(owner.export_state().parking == before.parking and owner.export_state().faults[first_dock],
		"Warehouse both recovery clocks held until final repair boundary")
	check.call(state.electrical.assign_consumer(second_dock, Warehouse.DEFAULT_FEEDER), "Warehouse restore second dock supply")
	state.refresh_communications_power()
	check.call(state.electrical.consumer_reading(second_dock).delivered_kw == Warehouse.DOCK_ACTIVE_KW,
		"Warehouse captured second dock active allocation before repair")
	var snapshot := state.export_state()
	var restored := State.new()
	var problem := restored.restore_candidate(snapshot)
	check.call(problem.is_empty(), "Warehouse conflicting repair boundary restore: " + problem)
	state.advance(1.0)
	var after := owner.export_state()
	check.call(not after.faults[first_dock]
		and after.parking[H1].remaining == before.parking[H1].remaining
		and after.parking[H2].remaining == int(before.parking[H2].remaining) - 1
		and after.inventory == before.inventory
		and owner.service_evidence(first_dock).outcomes.REPAIR.success,
		"Warehouse repair cannot retroactively revoke the other dock's elapsed retrieval or start its own")
	if problem.is_empty():
		restored.advance(1.0)
		check.call(restored.export_state() == state.export_state(), "Warehouse repair/interlock boundary restores deterministically")
	session.free()

static func _test_local_recovery_evidence(check: Callable) -> void:
	var owner := Warehouse.new()
	var dock := Warehouse.DOCKS[0]
	check.call(owner.set_enabled(dock, false) and owner.fail_drive_for_scenario(H1)
		and owner.receive_service_inspection({"target": H1, "acquired_at": 1, "finding": owner.acquire_service_finding(H1, 1)})
		and owner.service_authorization("REPAIR", H1, 1), "Warehouse external diagnosis initially authorizes repair")
	check.call(owner.set_enabled(dock, true), "Warehouse restore local coverage for evidence fixture")
	for i in range(Warehouse.LOCAL_INSPECTION_SECONDS - 1):
		_local_tick(owner, 1 + i)
	check.call(owner.local_inspection_reading(H1, {}).last.is_empty(),
		"Warehouse recovery inspection emits no premature finding")
	_local_tick(owner, 5)
	var local := owner.local_inspection_reading(H1, {})
	check.call(local.last == {"acquired_at": 6, "finding": Warehouse.FINDING_FAULT}
		and local.recovery_last == local.last and local.repair.is_empty()
		and local.due_at == Warehouse.ROUTINE_INSPECTION_INTERVAL
		and owner.local_inspection_reading(dock, {}).last.is_empty(),
		"Warehouse completed recovery inspection diagnoses handler only and preserves periodic schedule")
	var saved := owner.export_state()
	var restored := Warehouse.new()
	check.call(restored.restore_state(saved, 6), "Warehouse recovery finding restores during repair")
	var bad := saved.duplicate(true)
	bad.local_inspections[H1].recovery_last.acquired_at = 7
	check.call(not Warehouse.new().restore_state(bad, 6), "Warehouse rejects future local recovery finding")
	bad = saved.duplicate(true)
	bad.local_inspections[H1].recovery_last = {}
	check.call(not Warehouse.new().restore_state(bad, 6), "Warehouse rejects local repair without inspection evidence")
	for i in range(Warehouse.LOCAL_REPAIR_SECONDS - 1):
		_local_tick(owner, 6 + i)
		_local_tick(restored, 6 + i)
	check.call(owner.service_assessment(H1).condition == Warehouse.FINDING_FAULT
		and owner.local_inspection_reading(H1, {}).repair.is_empty(),
		"Warehouse repair outcome is not emitted before physical completion")
	_local_tick(owner, 15)
	_local_tick(restored, 15)
	var assessed := owner.service_assessment(H1)
	check.call(owner.export_state() == restored.export_state()
		and assessed.last.finding == Warehouse.FINDING_FAULT and assessed.source == "LOCAL"
		and assessed.repair == {"completed_at": 16, "success": true} and assessed.repair_source == "LOCAL"
		and assessed.condition == "VERIFY AFTER REPAIR",
		"Warehouse completed repair records outcome without inventing a clear finding")
	check.call(owner.set_enabled(dock, false) and not owner.service_authorization("REPAIR", H1, 16)
		and owner.service_evidence(H1).last.finding == Warehouse.FINDING_FAULT,
		"Warehouse newer local recovery supersedes obsolete external diagnosis without rewriting external history")
	var delayed := {"target": H1, "acquired_at": 3, "finding": Warehouse.FINDING_FAULT}
	check.call(owner.receive_service_inspection(delayed) and not owner.service_authorization("REPAIR", H1, 17)
		and owner.service_assessment(H1).source == "LOCAL", "Warehouse delayed older external report cannot revive diagnosis")
	check.call(owner.set_enabled(dock, true), "Warehouse reestablish periodic local coverage")
	for i in range(Warehouse.LOCAL_INSPECTION_SECONDS):
		_local_tick(owner, Warehouse.ROUTINE_INSPECTION_INTERVAL + i)
	assessed = owner.service_assessment(H1)
	check.call(assessed.last.finding == Warehouse.FINDING_CLEAR and assessed.condition == Warehouse.FINDING_CLEAR
		and owner.local_inspection_reading(dock, {}).last == assessed.last
		and owner.local_inspection_reading(H1, {}).recovery_last.acquired_at == 6,
		"Warehouse subsequent routine check verifies repair while retaining recovery history")
	check.call(owner.set_enabled(dock, false) and not owner.service_authorization("REPAIR", H1, 305),
		"Warehouse newer clear local finding denies superseded external diagnosis after coverage loss")
	check.call(owner.fail_drive_for_scenario(H1)
		and owner.receive_service_inspection({"target": H1, "acquired_at": 306, "finding": owner.acquire_service_finding(H1, 306)})
		and owner.service_authorization("REPAIR", H1, 306)
		and owner.service_assessment(H1).source == "EXTERNAL", "Warehouse newer external fault supersedes local history")
	saved = owner.export_state()
	check.call(Warehouse.new().restore_state(saved, 306), "Warehouse mixed local/external history restores")
	bad = saved.duplicate(true)
	bad.local_inspections[H1].repair.completed_at = 7
	check.call(not Warehouse.new().restore_state(bad, 306), "Warehouse rejects repair outcome before supplied work can complete")

# Paired station run covers changes that must invalidate the idle proof:
# electrical supply, elapsed inspection deadline, input, and restored state.
static func _test_idle_demand_reuse(check: Callable) -> void:
	var optimized := State.new(null, false)
	var reference := State.new(null, false)
	reference.warehouse.force_uncached_demand_for_test = true
	reference.electrical.force_linear_consumer_lookup_for_test = true
	var before := optimized.export_state()
	check.call(reference.restore_candidate(before).is_empty(), "Warehouse idle reference fixture restores")
	reference.warehouse.force_uncached_demand_for_test = true
	reference.electrical.force_linear_consumer_lookup_for_test = true
	optimized.refresh_communications_power()
	reference.refresh_communications_power()
	check.call(optimized.warehouse.can_skip_idle_reconcile(optimized.scenario_seconds())
		and not reference.warehouse.can_skip_idle_reconcile(reference.scenario_seconds()),
		"Warehouse idle proof admits reuse only on optimized path")
	var identical := true
	for second in range(390):
		for state in [optimized, reference]:
			if second == 10:
				state.electrical.set_connected("FDR-03", false)
				state.refresh_communications_power()
			elif second == 20:
				state.electrical.set_connected("FDR-03", true)
				state.refresh_communications_power()
			elif second == 30:
				state.warehouse.begin_receipt(E, 20)
				state.warehouse.request_outbound(M, 20)
				state.refresh_communications_power()
			elif second == 290:
				state.warehouse.set_enabled("DCK-01", false)
				state.refresh_communications_power()
			elif second == 310:
				state.warehouse.set_enabled("DCK-01", true)
				state.refresh_communications_power()
			state.advance(1.0)
		identical = identical and optimized.export_state() == reference.export_state() and optimized.electrical.readings() == reference.electrical.readings()
		if not identical:
			break
	check.call(identical, "Warehouse cached and uncached demand paths match every supplied boundary")
	check.call(optimized.warehouse.export_state().inventory.stored[E] == 100
		and optimized.warehouse.export_state().inventory.dispatch[M] == 20
		and not optimized.warehouse.local_inspection_reading(H1, {}).last.is_empty()
		and not optimized.warehouse.local_inspection_reading(H2, {}).last.is_empty(),
		"Warehouse idle reuse fixture actually exercises custody and both scheduled inspections")
	var snapshot := optimized.export_state()
	var restored := State.new(null, false)
	var problem := restored.restore_candidate(snapshot)
	check.call(problem.is_empty() and restored.export_state() == snapshot
		and restored.electrical.readings() == optimized.electrical.readings(),
		"Warehouse demand and consumer indices reconstruct after restore: " + problem)
	if problem.is_empty():
		optimized.advance(10.0)
		restored.advance(10.0)
		check.call(restored.export_state() == optimized.export_state(), "Warehouse restored derived state preserves continuation")


static func _test_identified_release(check: Callable) -> void:
	var owner := Warehouse.new()
	check.call(owner.request_outbound(E, 5) and _step(owner, 60), "Identified release stages real warehouse stock")
	check.call(owner.begin_release(E, 5, 1), "Identified dispatch preparation begins")
	var expected := owner.dispatch_handoff()
	var supply := {}
	for id in Warehouse.CONSUMERS:
		supply[id] = owner.requested_kw(id)
	check.call(owner.ready_release().is_empty() and not owner.accept_release(expected, supply), "Recipient cannot accept before preparation")
	check.call(_step(owner, Warehouse.handoff_seconds(5), [H1, H2], [Warehouse.DISPATCH]) and owner.ready_release().is_empty(), "Shed dispatch cannot prepare cargo")
	check.call(_step(owner, Warehouse.handoff_seconds(5)) and owner.ready_release() == expected, "Prepared cargo awaits recipient acceptance")
	var ready := owner.export_state()
	check.call(ready.inventory.dispatch[E] == 5 and ready.demand[E] == 5 and owner.reclamation_capacity_inputs().allowance[E] == 20 and owner.requested_kw(Warehouse.DISPATCH) == 0.5, "Prepared release retains physical stage, demand and rack charge at standby")
	check.call(_step(owner, 10) and owner.ready_release() == expected and owner.export_state().inventory == ready.inventory, "No automatic sink consumes tagged release")
	var saved := owner.export_state()
	var restored := Warehouse.new()
	check.call(restored.restore_state(saved) and restored.export_state() == saved and restored.ready_release() == expected, "Ready dispatch persists exact custody")
	var bad := saved.duplicate(true)
	bad.inventory.release.erase("recipient_serial")
	check.call(not Warehouse.new().restore_state(bad), "Legacy release cannot remain at zero timer")
	for id in Warehouse.CONSUMERS:
		supply[id] = owner.requested_kw(id)
	supply[Warehouse.DISPATCH] = 0.0
	check.call(not owner.accept_release(expected, supply) and owner.export_state() == saved, "Recipient acceptance requires actual dispatch supply")
	supply[Warehouse.DISPATCH] = owner.requested_kw(Warehouse.DISPATCH)
	var stale := expected.duplicate()
	stale.recipient_serial = 2
	check.call(not owner.accept_release(stale, supply) and owner.export_state() == saved, "Wrong recipient identity leaves ready cargo unchanged")
	check.call(owner.accept_release(expected, supply) and restored.accept_release(expected, supply) and not owner.accept_release(expected, supply) and owner.export_state() == restored.export_state(), "Recipient acceptance retires exact batch once after restore")
	check.call(owner.reclamation_capacity_inputs().allowance[E] == 25 and owner.export_state().demand[E] == 0, "Recipient acceptance alone releases stock capacity and demand")
	check.call(owner.request_outbound(E, 5) and _step(owner, 60) and owner.begin_release(E, 5, 2) and _step(owner, Warehouse.handoff_seconds(5)), "Second identical quantity has a distinct recipient identity")
	check.call(not owner.accept_release(expected, supply), "Stale first batch cannot accept next batch")
	check.call(owner.cancel_handoff(Warehouse.DISPATCH) and owner.ready_release().is_empty() and owner.export_state().inventory.dispatch[E] == 5 and owner.export_state().demand[E] == 5, "Cancel prepared release retains staged material for retry")
