extends SceneTree
## Development-only test of the compiled authoring draft. The production
## composition and source draft are never changed by this script.
const State = preload("res://simulation/station_state.gd")
const Session = preload("res://simulation/station_session.gd")
const Infrastructure = preload("res://simulation/communications/external_infrastructure.gd")
const Catalogue = preload("res://simulation/communications/orbital_catalogue.gd")
const Router = preload("res://simulation/communications/network_router.gd")
const RemoteServices = preload("res://simulation/communications/remote_service_records.gd")
const SaveStore = preload("res://persistence/save_store.gd")
const WeatherTrajectory = preload("res://simulation/environment/weather_trajectory.gd")
const WeatherReport = preload("res://simulation/data/weather_routine_report.gd")
const RegionalWeather = preload("res://simulation/environment/regional_weather.gd")
const WeatherForecast = preload("res://simulation/environment/weather_forecast.gd")
const WeatherGenerator = preload("res://simulation/environment/weather_generator.gd")
var failures := 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or not FileAccess.file_exists(args[0]):
		push_error("Supply compiled manifest path after --")
		quit(1)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if not parsed is Dictionary or parsed.get("schema_version") != 2:
		push_error("Invalid compiled manifest")
		quit(1)
		return
	_test_subsecond_transport()
	_test_auto_verify_policy()
	_test_subsecond_shared_budget()
	_test_repository_scope()
	_test_regional_weather_owner()
	_test_live_weather_observations()
	_test_evicted_event_pin()
	_test_autonomous_weather()
	_test_weather_cancellation()
	_test_actual_weather_ground(parsed)
	# Exercise the newly available extreme west/east locations through
	# actual world ownership, independent of the existing commissioned sites.
	var extended := _manifest({"WX-EDGE-W":_node("WEATHER",0.0,0,false),
		"WX-EDGE-E":_node("WEATHER",3840.0,0,false)}, {}, {})
	extended.initial_known.nodes.erase("WX-EDGE-E")
	_test_actual_weather_ground(extended)
	_test_mixed_and_orbital()
	_test_ground_tree_scopes()
	_test_draft(parsed)
	_test_edge_projection(parsed)
	# The committed scenario is the stable gameplay baseline, not the mutable draft.
	if args[0].ends_with("authored_network.json"):
		_test_commissioned_integration(parsed)
		_test_authored_retune(parsed)
	if "--scale" in args:
		for size in [25, 50, 100, 200]:
			_benchmark("synthetic-%d" % size, _scale_manifest(size), 120)
		for size in [25, 50]:
			_test_loaded(size)
	print("Authored scenario smoke: %d failure(s)" % failures)
	quit(0 if failures == 0 else 1)

# Original pure prediction/row construction is the independent oracle.
# Sample each projected schedule at exact boundaries, consecutive seconds,
# cycle wrap and backwards seeks; do not time the test or alter the clock.
func _test_edge_projection(manifest: Dictionary) -> void:
	var station := State.new(null,true,manifest)
	var router: Router = station.network
	var catalogue: Catalogue = router._known_catalogue
	var before := station.export_state()
	var now := station.scenario_seconds()
	var predicted_count := 0
	var cycle: int = Catalogue.Geometry.CYCLE_SECONDS
	var offset: int = Catalogue.Baseline.SCENARIO_PHASE_OFFSET
	for id in router._directory.edges:
		var definition: Dictionary = router._directory.edges[id]
		var times: Array[int] = [now,now+1,now+2,now-1,now+cycle]
		if definition.has("projected_windows"):
			predicted_count += 1
			for window in definition.projected_windows:
				var aos: int = int(window[0])-offset+cycle
				var los: int = int(window[1])-offset+cycle
				times.append_array([aos-1,aos,aos+1,los-1,los,los+1,aos])
		for second in times:
			check(router._predicted_remaining(id,second)==Infrastructure.remaining_for(definition,catalogue,second),"Exact predicted remaining "+str(id)+"/"+str(second))
	check(predicted_count>0,"Edge projection fixture exercises authored orbital windows")
	var original := router.readings()
	var map := router.map_readings()
	_test_node_projection(router)
	check(original.edges.keys()==router._directory.edges.keys(),"Full edge projection preserves directory ordering")
	for id in original.edges:
		var definition: Dictionary = router._directory.edges[id]
		var expected := {}
		for field in definition:
			if field!="projected_windows":
				expected[field] = definition[field]
		expected = expected.duplicate(true)
		expected["configured"] = router.configuration.configured_for_use(id)
		expected["connection"] = router.configuration.edge_reading(id)
		expected["remaining"] = Infrastructure.remaining_for(definition,catalogue,now)
		expected["predicted"] = int(expected.remaining)!=0
		check(original.edges[id]==expected,"Full detached edge projection parity "+str(id))
		check(map.edges[id].predicted==expected.predicted and map.edges[id].connection==expected.connection,"Map edge dynamic parity "+str(id))
	# Both nested definitions and mutable record containers must detach.
	var changed := router.readings()
	for id in changed.edges:
		changed.edges[id].windows.append([1,2])
		changed.edges[id].connection.clear()
		changed.edges[id].a = "ALTERED"
	check(router.readings()==original and station.export_state()==before,"Edge projection templates and records remain detached")
	var clone := State.new(null,true,manifest)
	check(clone.restore_candidate(before).is_empty() and clone.network.readings()==original,"Restored projection reconstructs exact derived templates")

# Reference uses the unchanged complete ranked command queries, including
# the original independent verified-only ranking. Exercise actual live
# candidates and waiting/expired observations, not synthetic UI rows.
func _test_node_projection(router: Router) -> void:
	var full := router.readings()
	var map := router.map_readings()
	var before := router.export_state()
	for id in full.nodes:
		var row: Dictionary = full.nodes[id]
		var best := router._best(id)
		var verified := router._best(id, "VERIFY", true)
		check(row.candidate==best and row.path==verified,"Node ranked candidate and verified path parity "+str(id))
		check(row.can_verify==router._can_verify(id) and row.can_query==router._can_query(id),"Node command eligibility parity "+str(id))
		check(map.nodes[id].status==row.status and map.nodes[id].path==verified,"Map node status/path parity "+str(id))
		var terminal: Dictionary = router.remote_node_reading(id).node
		check(terminal.status==row.status and terminal.can_query==row.can_query,"Terminal eligibility/status parity "+str(id))
	check(router.export_state()==before,"Node projection leaves persisted state unchanged")

func _node(kind: String, x: float, dishes: int, forward: bool = true) -> Dictionary:
	return {"kind": kind, "designation": kind, "anchor": [x, 300.0],
		"hf": true, "vhf": true, "dishes": dishes, "forward": forward}

func _manifest(nodes: Dictionary, edges: Dictionary, links: Dictionary) -> Dictionary:
	var actual := nodes.duplicate(true)
	for id in actual:
		actual[id]["online"] = true
	return {"schema_version": 2, "coverage_width": 960, "actual": {"nodes": actual,
		"edges": edges.duplicate(true), "local_links": links.duplicate(true), "posts": {}},
		"initial_known": {"nodes": nodes.duplicate(true), "edges": edges.duplicate(true),
		"local_links": links.duplicate(true)}}

func _edge(a: String, b: String, band: String) -> Dictionary:
	return {"a": a, "b": b, "band": band, "rate": 128 if band == "HF" else 2048, "latency": 1}

# The authored transport clock is finer than the station clock, but both
# controls and received evidence must still restore at station boundaries.
# Permanent policy assertions independent of the retired duplicate scheduler.
# Isolated known paths/evidence are seeded here; no world delivery is implied.
func _test_auto_verify_policy() -> void:
	var edge := "GROUND:VHF:RLY-A:RLY-B"
	var manifest := _manifest({"RLY-A": _node("RELAY", 1344.0,0), "RLY-B": _node("RELAY", 1420.0,0)},
		{edge: _edge("RLY-A","RLY-B","VHF")},
		{"GROUND:VHF:MERIDIAN:RLY-A":{"target":"RLY-A","band":"VHF","rate":2048,"latency":1}})
	var now := 259200
	for scenario in ["urgent","not_due","cooldown","expired","short_window"]:
		var world := Infrastructure.new(Catalogue.new(true),null,manifest)
		var router := Router.new(world,Catalogue.new())
		var config = router.configuration
		check(not config.request_change(edge,"ENABLED").is_empty(),"Policy fixture intent")
		check(config.receive_ack(world.receive_connection_request(config.dispatch(edge,now),now),now),"Policy fixture ACK")
		var links: Array[Dictionary] = [{"id":"VHF-01","target":"RLY-A","linked":true,"configured":true,"state":"LINKED","rate":2048,"busy":false,"remaining":-1,"latency":1}]
		var descriptors: Array[Dictionary] = [{"uplink":"VHF-01","target":"RLY-A","rack":"NET-01","channel":"RLY-A"}]
		var bindings := router.connection_bindings(descriptors)
		router.refresh_local(now,links)
		router.reconcile_connection_bindings(bindings)
		var path_a: Dictionary = router._best("RLY-A","VERIFY")
		var path_b: Dictionary = router._best("RLY-B","VERIFY")
		check(not path_a.is_empty() and not path_b.is_empty(),"Policy fixture paths")
		if path_a.is_empty() or path_b.is_empty():
			continue
		var verified := now-31 if scenario != "expired" else now-46
		var attempted := now-5 if scenario in ["not_due","cooldown"] else verified
		router._records["RLY-B"].evidence[router._key(path_b)] = {"path":path_b.duplicate(true),
			"verified_at":verified,"attempt_at":attempted,"outcome_at":verified,"outcome":"REACHABLE","retry_at":-1}
		if scenario == "cooldown":
			router._records["RLY-A"].evidence[router._key(path_a)] = {"path":path_a.duplicate(true),
				"verified_at":-1,"attempt_at":now-30,"outcome_at":now-5,"outcome":"NO REPLY","retry_at":now+10}
		if scenario == "short_window":
			links[0].remaining = 1
			router.refresh_local(now,links)
		router._schedule_auto()
		var selected: Dictionary = router._pending.get("VHF-01",{})
		match scenario:
			"urgent":
				check(selected.get("target","") == "RLY-B","Urgent still-verified route beats unattempted path")
			"not_due","expired":
				check(selected.get("target","") == "RLY-A","Not-due or expired evidence cannot outrank unattempted route")
			"cooldown","short_window":
				check(selected.is_empty(),"Cooldown or insufficient window prevents dispatch")

func _test_subsecond_transport() -> void:
	var edge_id := "GROUND:VHF:RLY-A:RLY-B"
	var manifest := _manifest({"RLY-A": _node("RELAY", 1344.0, 0), "RLY-B": _node("RELAY", 1420.0, 0)},
		{edge_id: _edge("RLY-A", "RLY-B", "VHF")},
		{"GROUND:VHF:MERIDIAN:RLY-A": {"target": "RLY-A", "band": "VHF", "rate": 2048, "latency": 1}})
	var world := Infrastructure.new(Catalogue.new(true), null, manifest)
	var router := Router.new(world, Catalogue.new())
	for rate in [128, 512, 2048, 16384]:
		var sum := 0
		for slot in range(5):
			router._transport_slice = slot
			var grant: int = router._slice_bytes(rate)
			check(grant >= floori(float(rate) / 5.0) and grant <= ceili(float(rate) / 5.0), "Subsecond grant bounded")
			sum += grant
		check(sum == rate, "Five slices conserve exact capacity %d" % rate)
	router._transport_slice = 0
	check(router._minimum_byte_ticks(26,128) == 1 and router._byte_ticks(26,128) == 2, "Restore lower bound differs from conservative estimate at fractional grant")
	var now := 259200
	var links: Array[Dictionary] = [{"id":"VHF-01","target":"RLY-A","linked":true,"configured":true,
		"state":"LINKED","rate":2048,"busy":false,"remaining":-1,"latency":1}]
	var descriptors: Array[Dictionary] = [{"uplink":"VHF-01","target":"RLY-A","rack":"NET-01","channel":"RLY-A"}]
	var bindings := router.connection_bindings(descriptors)
	router.refresh_local(now, links)
	router.reconcile_connection_bindings(bindings)
	var direct: Dictionary = router._best("RLY-A","VERIFY")
	check(not direct.is_empty() and router._duration(direct,"VERIFY") == 4, "One-hop small exchange estimate is four 200 ms ticks")
	if direct.is_empty():
		return
	check(not router._duration_fits(1,4) and router._duration_fits(2,4), "No delivery in interval ending at LOS")
	router._begin("RLY-A",direct,"VERIFY",true)
	now += 1
	router.advance_interval(now,links)
	var observation := router.remote_node_reading("RLY-A")
	check(observation.node.status == "REACHABLE" and is_equal_approx(float(observation.node.path.get("latency_seconds",0)),0.2), "Direct verification completes in one station interval; published latency correct")
	var bytes: Dictionary = router.interval_bytes().get("VHF-01",{})
	check(bytes.get("tx",0) == 13 and bytes.get("rx",0) == 10, "Same-second request and reply conserve exact frame bytes")
	check(router.route_traffic().routes.size() == 2, "Substeps aggregate into one observed TX and RX path")
	check(router.begin_connection_chain("VHF-01",["RLY-A","RLY-B"],[edge_id],"ENABLED",bindings) > 0,"Submit two-hop control")
	now += 1
	router.advance_interval(now,links)
	var snapshot := router.export_state()
	var tr: Dictionary = snapshot._control.get("VHF-01",{})
	check(tr.get("phase","") == "WAIT REPLY" and tr.get("transit_ticks",-1) == 4 and tr.get("turn_tick",-1) == (now-1)*5+3, "Two-hop control completes four transit ticks after TX")
	check(world.configured_edge_state(edge_id) == "ENABLED" and not router.configuration.configured_for_use(edge_id), "Remote effect precedes received acknowledgement")
	var copy := Router.new(world,Catalogue.new())
	check(copy.restore_state(snapshot,now,links,bindings) and copy.export_state() == snapshot,"Subsecond transit and reciprocal remote commit restore exactly")
	if not tr.is_empty():
		var corrupt := snapshot.duplicate(true)
		corrupt._control["VHF-01"].turn_tick = now*5+1
		check(not copy.restore_state(corrupt,now,links,bindings),"Reject impossible subsecond turn")
	links[0].busy = true
	now += 1
	router.advance_interval(now,links)
	var waiting: Dictionary = router.export_state()._control.get("VHF-01",{})
	check(waiting.get("phase","") == "WAIT REPLY" and waiting.get("reply_wait_ticks",-1) == 0 and router.interval_bytes().is_empty(), "Native occupancy blocks all five receive slices, not propagation")
	links[0].busy = false
	now += 1
	router.advance_interval(now,links)
	check(router.configuration.configured_for_use(edge_id),"Free interval receives ACK")
	# Direct hidden loss still requires twelve eligible seconds after
	# modeled transit; local transmission is not proof of delivery.
	var failed_world := Infrastructure.new(Catalogue.new(true),null,manifest)
	var failed := Router.new(failed_world,Catalogue.new())
	var failure_start := 259200
	var failed_bindings := failed.connection_bindings(descriptors)
	failed.refresh_local(failure_start,links)
	failed.reconcile_connection_bindings(failed_bindings)
	check(failed_world.set_receiver("RLY-A",false),"Inject hidden remote loss")
	var failed_path: Dictionary = failed._best("RLY-A","VERIFY")
	check(not failed_path.is_empty(),"Known direct route survives hidden loss")
	if failed_path.is_empty():
		return
	failed._begin("RLY-A",failed_path,"VERIFY",true)
	for second in range(1,13):
		failed.advance_interval(failure_start+second,links)
		check(failed.readings().nodes["RLY-A"].status != "NO REPLY","No premature subsecond timeout")
		check(failed.interval_bytes().get("VHF-01",{}).get("rx",0) == 0,"No fabricated RX on hidden loss")
	failed.advance_interval(failure_start+13,links)
	check(failed.readings().nodes["RLY-A"].status == "NO REPLY","Twelve eligible receive seconds after propagation")

# Two routed replies share a real confirmed HF segment, while the
# native access uses independent radios. Check full-second conservation
# against an otherwise identical uncached delivery execution.
func _test_subsecond_shared_budget() -> void:
	var shared := "GROUND:HF:RLY-A:RLY-B"
	var edge_c := "GROUND:HF:RES-C:RLY-B"
	var edge_d := "GROUND:HF:RES-D:RLY-B"
	# Exercise the new repository category on a real intermediate hop,
	# with the same shared bidirectional budget as a plain relay.
	var manifest := _manifest({"RLY-A": _node("RELAY", 1344.0,0), "RLY-B": _node("REPOSITORY", 1380.0,0),
		"RES-C": _node("RESEARCH", 1420.0,0,false), "RES-D": _node("RESEARCH", 1460.0,0,false)},
		{shared: _edge("RLY-A","RLY-B","HF"), edge_c: _edge("RLY-B","RES-C","HF"), edge_d: _edge("RLY-B","RES-D","HF")},
		{"GROUND:HF:MERIDIAN:RLY-A":{"target":"RLY-A","band":"HF","rate":128,"latency":1},
			"GROUND:VHF:MERIDIAN:RLY-A":{"target":"RLY-A","band":"VHF","rate":2048,"latency":1}})
	var world := Infrastructure.new(Catalogue.new(true),null,manifest)
	var router := Router.new(world,Catalogue.new())
	var now := 259200
	var config = router.configuration
	for edge in [shared,edge_c,edge_d]:
		var request: Dictionary = config.request_change(edge,"ENABLED")
		check(not request.is_empty(),"Shared budget fixture request")
		var ack: Dictionary = world.receive_connection_request(config.dispatch(edge,now),now)
		check(config.receive_ack(ack,now),"Shared budget fixture ACK")
	var links: Array[Dictionary] = [
		{"id":"HF-01","target":"RLY-A","linked":true,"configured":true,"state":"LINKED","rate":128,"busy":false,"remaining":-1,"latency":1},
		{"id":"VHF-01","target":"RLY-A","linked":true,"configured":true,"state":"LINKED","rate":2048,"busy":false,"remaining":-1,"latency":1}]
	var descriptors: Array[Dictionary] = [{"uplink":"HF-01","target":"RLY-A","rack":"NET-01","channel":"RLY-A"},
		{"uplink":"VHF-01","target":"RLY-A","rack":"NET-02","channel":"RLY-A"}]
	var bindings := router.connection_bindings(descriptors)
	router.refresh_local(now,links)
	router.reconcile_connection_bindings(bindings)
	var path_c: Dictionary = {}
	var path_d: Dictionary = {}
	for path in router.reconstructed_candidates(bindings).get("RES-C",[]):
		if path.uplink == "HF-01":
			path_c = path
	for path in router.reconstructed_candidates(bindings).get("RES-D",[]):
		if path.uplink == "VHF-01":
			path_d = path
	check(not path_c.is_empty() and not path_d.is_empty(),"Shared budget paths reconstructed")
	if path_c.is_empty() or path_d.is_empty():
		return
	router._begin("RES-C",path_c,"STATUS",true)
	router._begin("RES-D",path_d,"STATUS",true)
	var snapshot := router.export_state()
	var reference := Router.new(world,Catalogue.new())
	check(reference.restore_state(snapshot,now,links,bindings),"Shared budget reference restore")
	reference.force_uncached_transport_delivery_for_test = true
	reference.force_uncached_ground_evidence_for_test = true
	var shared_bytes := 0
	var both := false
	for second in range(1,11):
		router.advance_interval(now+second,links)
		reference.advance_interval(now+second,links)
		check(router.export_state() == reference.export_state(),"Cached and uncached subsecond delivery equivalent")
		check(router.route_traffic() == reference.route_traffic(),"Exact traffic projection across delivery cache")
		var sum := 0
		var active := {}
		for sample in router.route_traffic().routes:
			if shared in sample.edges:
				sum += int(sample.bytes)
				active[sample.uplink] = true
		check(sum == router.readings().edge_bytes_last_interval.get(shared,0) and sum <= 128,"Shared bidirectional HF budget conserved")
		shared_bytes += sum
		both = both or active.size() == 2
	check(shared_bytes > 128 and both,"Real shared traffic uses both uplinks")
	check(not router.remote_node_reading("RES-C").node.report.is_empty() and not router.remote_node_reading("RES-D").node.report.is_empty(),"Both shared-edge reports delivered")
	# Warm a proof, then change locally observed eligibility without moving
	# the simulation clock. Hidden actual failures remain delivery-only.
	now += 10
	router.refresh_local(now,links)
	reference.refresh_local(now,links)
	check(not router._ground_evidence_proofs.is_empty(),"Ground evidence proof populated")
	var key_c: String = router._key(path_c)
	var key_d: String = router._key(path_d)
	check(router._records["RES-C"].evidence[key_c].outcome == "REACHABLE" and router._records["RES-D"].evidence[key_d].outcome == "REACHABLE","Proof fixture has two reachable observations")
	links[0].busy = true
	links[0].rate = 64
	router.refresh_local(now,links)
	reference.refresh_local(now,links)
	check(router.export_state() == reference.export_state(),"Busy and positive rate change preserves exact evidence")
	check(not router._ground_evidence_proofs.is_empty(),"Unchanged eligibility reuses proofs")
	links[0].linked = false
	router.refresh_local(now,links)
	reference.refresh_local(now,links)
	check(router.export_state() == reference.export_state(),"Immediate native loss matches uncached validation")
	check(router._records["RES-C"].evidence[key_c].outcome == "INTERRUPTED" and router._records["RES-D"].evidence[key_d].outcome == "REACHABLE","Native loss invalidates only dependent path")
	links[0].linked = true
	links[0].busy = false
	links[0].rate = 128
	router.refresh_local(now,links)
	reference.refresh_local(now,links)
	check(router.export_state() == reference.export_state() and router._records["RES-C"].evidence[key_c].outcome == "INTERRUPTED","Native reacquisition cannot revive old evidence")
	# A pending withdrawal is enough to invalidate the other proof, even
	# before dispatch/remote mutation. Restore on an existing owner clears
	# all derived proof state, including paths whose record keys recur.
	var before_cut := router.export_state()
	check(not router.configuration.request_change(shared,"DISABLED").is_empty() and not reference.configuration.request_change(shared,"DISABLED").is_empty(),"Queue matching local withdrawals")
	router.refresh_local(now,links)
	reference.refresh_local(now,links)
	check(router.export_state() == reference.export_state() and router._records["RES-D"].evidence[key_d].outcome == "INTERRUPTED","Pending withdrawal immediately invalidates warm ground evidence")
	check(router.restore_state(before_cut,now,links,bindings),"Restore prior valid ground evidence on existing owner")
	check(router._ground_evidence_proofs.is_empty() and router._ground_evidence_dependencies.is_empty(),"Restore clears all evidence proof dependencies")
	check(reference.restore_state(before_cut,now,links,bindings),"Restore uncached reference")
	router.refresh_local(now,links)
	reference.refresh_local(now,links)
	check(router.export_state() == reference.export_state(),"Restored evidence continuation exact")

func _test_repository_scope() -> void:
	var manifest := _manifest({"WX-01": _node("WEATHER", 1344.0, 0, false)}, {}, {})
	var world := Infrastructure.new(Catalogue.new(true), null, manifest)
	var request := {"kind": "DISCOVER", "target": "WX-01", "content": "", "size": 0, "offset": 0}
	var legacy := RemoteServices.reply_for(request, 0)
	var commissioned := world.remote_service_reply(request, 0)
	check(legacy.data.services == ["STATUS","REPOSITORY"] and commissioned.get("data", {}).get("services", []) == ["STATUS"], "Coincident WX identity does not expose legacy document")
	check(not RemoteServices.valid_reply(request, legacy, 0, world.repository_scope()), "Authored transport rejects legacy reply")
	var records := {"sequence": 0, "jobs": {}, "observations": {"WX-01": {"DISCOVER": {"issued_at": 0, "received_at": 1, "data": legacy.data}}}}
	var historical := {"WX-01": {}}
	var owner := RemoteServices.new(world.repository_scope())
	check(not owner.restore_state(records, 1, historical, historical), "Authored restore rejects legacy service evidence")
	records.observations["WX-01"]["DISCOVER"].data = commissioned.get("data", {})
	check(owner.restore_state(records, 1, historical, historical), "Authored restore retains scoped STATUS evidence")

func _test_mixed_and_orbital() -> void:
	var manifest := _manifest({"GTE-A": _node("GATEWAY", 1344.0, 1),
		"RLY-B": _node("RELAY", 1380.0, 0), "RES-C": _node("RESEARCH", 1480.0, 0, false)},
		{"GROUND:VHF:GTE-A:RLY-B": _edge("GTE-A", "RLY-B", "VHF"),
		"GROUND:HF:RES-C:RLY-B": _edge("RLY-B", "RES-C", "HF")},
		{"GROUND:VHF:GTE-A:MERIDIAN": {"target": "GTE-A", "band": "VHF", "rate": 2048, "latency": 1}})
	var session := Session.new(null, false, manifest)
	var station := session.state
	check(session.terrestrial_command("VHF-01", "rack", "NET-01").accepted, "Assign VHF rack")
	check(session.terrestrial_command("VHF-01", "connect").accepted, "Acquire VHF")
	station.advance(3.0)
	check(station.vhf_link.is_linked(), "VHF linked")
	var path_nodes := ["GTE-A", "RLY-B", "RES-C"]
	var path_edges := ["GROUND:VHF:GTE-A:RLY-B", "GROUND:HF:RES-C:RLY-B"]
	var preview := station.preview_network_chain("VHF-01", path_nodes, path_edges)
	check(preview.get("path", {}).get("rate") == 128, "Mixed chain has HF bottleneck")
	var submitted := session.network_chain_submit(preview)
	check(submitted.accepted, "Explicit mixed-band chain: " + submitted.message)
	station.advance(90.0)
	var report := station.network.remote_node_reading("RES-C")
	check(report.node.status == "REACHABLE" and report.node.path.get("rate") == 128, "Timed mixed-band route verified")
	var detail: Dictionary = report.node.path.get("capacity_detail",{})
	check(detail.get("uplink_rate") == 2048 and detail.get("rate") == 128 and detail.get("segments",[]).size() == 3, "Mixed terminal capacity uses current uplink and known ordered segments")
	check(detail.get("limiting",[]) == [{"kind":"HF","id":path_edges[1],"from":"RLY-B","to":"RES-C","rate":128}], "Terminal names the actual limiting known HF hop in route order")
	var direct: Dictionary = station.network.remote_node_reading("GTE-A").node.path.get("capacity_detail",{})
	check(direct.get("rate") == 2048 and direct.get("limiting",[]) == [{"kind":"NATIVE","id":"VHF-01","from":"MERIDIAN","to":"GTE-A","rate":2048}], "Direct route is native-limited")
	var tied: Dictionary = station.network.remote_node_reading("RLY-B").node.path.get("capacity_detail",{})
	check(tied.get("rate") == 2048 and tied.get("limiting",[]).size() == 2, "Equal native and remote rates are both retained as limiting segments")
	var projection_before := station.export_state()
	report.node.path.capacity_detail.segments[0].rate = 1
	check(station.export_state() == projection_before and station.network.remote_node_reading("RES-C").node.path.capacity_detail.uplink_rate == 2048, "Capacity details are detached and never persisted")
	for edge in path_edges:
		check(station.external_world.configured_edge_state(edge) == "ENABLED", "Actual remote ACK committed: " + edge)
	var saved := station.export_state()
	var restored := State.new(null, true, manifest)
	var problem := restored.restore_candidate(saved)
	check(problem.is_empty() and restored.export_state() == saved, "Active mixed-chain snapshot round trip: " + problem)
	check(station.external_world.set_edge_enabled(path_edges[1], false), "Inject physical edge failure")
	station.advance(70.0)
	check(station.network.remote_node_reading("RES-C").node.status != "REACHABLE", "Failed verification retires stale route")
	check(station.network.remote_node_reading("RES-C").node.path.is_empty(),"Lost verified route does not retain capacity diagnosis")
	session.free()

	# Deterministic orbital transport test at native uplink boundary. The
	# injected uplink stands for a linked, tracked dish; native acquisition
	# itself remains covered by the existing satellite instrument tests.
	var catalogue := Catalogue.new(true)
	var world := Infrastructure.new(catalogue, null, manifest)
	var router := Router.new(world, Catalogue.new())
	var sat := "LEO-001"
	var edge_id := "SAT:LEO-001:GTE-A"
	var windows: Array = world.directory().edges[edge_id].projected_windows
	var now := -1
	for window in windows:
		if window[1] - window[0] >= 180:
			now = int(window[0]) - Catalogue.Baseline.SCENARIO_PHASE_OFFSET + 5
			break
	check(now >= 0, "Select sustained native/remote overlap")
	if now < 0:
		return
	var object_id := catalogue.object_id(sat)
	var local := catalogue.contact_window(object_id, now)
	check(local.visible and world.edge_available(edge_id, now), "Both native and remote contact visible")
	var descriptors: Array[Dictionary] = [{"uplink": "SAT-01", "target": sat, "rack": "NET-01"}]
	var bindings := router.connection_bindings(descriptors)
	var links: Array[Dictionary] = [{"id": "SAT-01", "target": sat, "linked": true,
		"state": "LINKED", "rate": 16384, "busy": false, "configured": true, "remaining": int(local.seconds_remaining)}]
	router.refresh_local(now, links)
	router.reconcile_connection_bindings(bindings)
	check(router.begin_connection_chain("SAT-01", [sat, "GTE-A"], [edge_id], "ENABLED", bindings) > 0, "Explicit orbital bridge admission")
	for step in range(1, 45):
		links[0].remaining = int(local.seconds_remaining) - step
		router.advance_interval(now + step, links)
	check(world.configured_edge_state(edge_id) == "ENABLED", "Orbital connection ACK committed")
	check(router.remote_node_reading("GTE-A").node.status == "REACHABLE", "Orbital route verified")
	check(world.set_dishes("GTE-A", 0), "Inject remote dish fault")
	for step in range(45, 115):
		links[0].remaining = int(local.seconds_remaining) - step
		router.advance_interval(now + step, links)
	check(router.remote_node_reading("GTE-A").node.status != "REACHABLE", "Orbital route loses evidence after dish fault")

# A bounded representative full-station workload. No injected linked
# uplinks, seeded ACKs, synthetic graph or hidden repository content.
func _test_commissioned_integration(manifest: Dictionary) -> void:
	var session := Session.new(null, false, manifest)
	var station := session.state
	# Keep the fixture independent of initial icing; actual drive, RF,
	# rack reservation, electrical supply and registration still run.
	station.environment.set_conditions(5.0,0.0)
	var known := station.external_world.known_directory(station.known_orbits)
	var initial := station.scenario_seconds()
	var choice := {}
	# Pick the first sustained known local/remote overlap after enough time
	# for mechanical acquisition. Do not prescribe an orbital identity.
	for offset in range(180,601,20):
		for edge_id in known.edges:
			var edge: Dictionary = known.edges[edge_id]
			if not edge_id.begins_with("SAT:") or not known.nodes[edge.b].forward:
				continue
			var local := station.known_orbits.contact_window(station.known_orbits.object_id(edge.a),initial+offset)
			if not local.get("visible",false) or int(local.get("seconds_remaining",0)) < 150:
				continue
			if Infrastructure.remaining_for(edge,station.known_orbits,initial+offset) < 150:
				continue
			choice = {"sat":edge.a,"site":edge.b,"edge":edge_id,"offset":offset}
			break
		if not choice.is_empty():
			break
	check(not choice.is_empty(),"Commissioned integration has sustained opening orbital window")
	if choice.is_empty():
		session.free()
		return
	var ground_nodes := ["DAT-01","RLY-26","RLY-27"]
	var ground_edges := ["GROUND:VHF:DAT-01:RLY-26","GROUND:HF:RLY-26:RLY-27"]
	if station.vhf_link.readings().channel != "DAT-01":
		check(session.terrestrial_command("VHF-01","channel","DAT-01").accepted,"Select commissioned repository access")
	check(session.terrestrial_command("VHF-01","rack","NET-01").accepted and session.terrestrial_command("VHF-01","connect").accepted,"Commissioned VHF acquisition")
	check(session.satellite_command("target","SAT-02",choice.sat).accepted and session.satellite_command("track","SAT-02").accepted and session.satellite_data_command("rack","SAT-02","NET-02").accepted,"Commissioned actual dish target/tracking/rack")
	session.advance(3.0)
	check(station.vhf_link.is_linked(),"Commissioned ground link established")
	var ground_preview := station.preview_network_chain("VHF-01",ground_nodes,ground_edges)
	check(ground_preview.get("path",{}).get("rate") == 128 and session.network_chain_submit(ground_preview).accepted,"Submit real mixed-band chain")
	session.advance(float(choice.offset)-3.0)
	var satellite = station.satellites.data_session("SAT-02")
	check(station.network.remote_node_reading("RLY-27").node.status == "REACHABLE","Commissioned mixed-band remote verified")
	check(satellite.can_connect() and session.satellite_data_command("connect","SAT-02").accepted,"Real dish acquired and registers")
	session.advance(4.0)
	check(satellite.state == "LINKED","Real satellite registration linked")
	var orbital_nodes: Array = [choice.sat,choice.site]
	var orbital_edges: Array = [choice.edge]
	var orbital_preview := station.preview_network_chain("SAT-02",orbital_nodes,orbital_edges)
	var submitted := session.network_chain_submit(orbital_preview)
	check(submitted.accepted,"Submit real orbital chain: " + submitted.message)
	if not submitted.accepted:
		session.free()
		return
	for i in range(45):
		if station.network.remote_node_reading(choice.site).node.status == "REACHABLE":
			break
		session.advance(1.0)
	var remote := station.network.remote_node_reading(choice.site)
	check(remote.node.status == "REACHABLE" and remote.node.path.get("uplink","") == "SAT-02","Commissioned orbital route verified via real native session")
	check(station.external_world.configured_edge_state(choice.edge) == "ENABLED","Actual orbital ACK received")
	_test_node_projection(station.network)
	var first := session.remote_command("discover","RLY-27")
	var second := session.remote_command("discover",choice.site)
	check(first.accepted and second.accepted,"Concurrent real ground/orbital discovery admitted")
	if not first.accepted or not second.accepted:
		session.free()
		return
	# Auto verification may briefly occupy a native slot. Require both
	# real exchanges to coexist rather than assuming immediate dispatch.
	var concurrent := false
	for i in range(20):
		var pending := station.network.pending_exchange_readings()
		var active := {}
		for row in pending:
			if row.kind == "DISCOVER":
				active[row.uplink] = true
		if active.has("VHF-01") and active.has("SAT-02"):
			concurrent = true
			break
		session.advance(1.0)
	check(concurrent,"Simultaneous routed application exchanges on both native racks")
	# CONFIG file persistence with active transport; compare continuation
	# through actual session time-rate API, not merely owner bulk stepping.
	var snapshot := station.export_state()
	var directory := "user://commissioned_comms_integration_%d" % OS.get_process_id()
	var store := SaveStore.new(directory)
	session.set_config_paused(true)
	var saved := session.save_game(1,true,store)
	check(saved.ok,"Save full live orbital/ground session: " + str(saved.get("error","")))
	var reference := Session.new(null,false,manifest)
	reference.set_config_paused(true)
	var loaded := reference.load_game(1,store)
	check(loaded.ok and reference.state.export_state() == snapshot,"Restore simultaneous application transport exactly: " + str(loaded.get("error","")))
	if loaded.ok:
		reference.set_config_paused(false)
		reference.set_time_rate(5)
		reference.state.network.force_uncached_ground_evidence_for_test = true
	session.set_config_paused(false)
	session.set_time_rate(1)
	for batch in range(4):
		for step in range(5):
			session.advance_realtime(1.0)
		if loaded.ok:
			reference.advance_realtime(1.0)
			check(reference.state.export_state() == station.export_state(),"Live 1x/5x continuation checkpoint %d" % batch)
	reference.free()
	for suffix in ["",".bak"]:
		var path: String = store.slot_path(1)+str(suffix)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(directory))
	check(station.network.remote_node_reading("RLY-27").observations.get("DISCOVER",{}).get("data",{}).get("services",[]) == ["STATUS"],"Mixed route actual service reply")
	check(station.network.remote_node_reading(choice.site).observations.get("DISCOVER",{}).get("data",{}).get("services",[]) == ["STATUS"],"Orbital actual service reply")
	# Interrupt a real in-flight STATUS request, rather than only testing
	# loss after the application has completed. Retain received evidence.
	var prior_report: Dictionary = station.network.remote_node_reading(choice.site).node.report.duplicate(true)
	check(session.network_command("query",choice.site).accepted,"Orbital STATUS request admitted before loss")
	var in_flight := false
	for i in range(20):
		var progress: Dictionary = station.network.remote_node_reading(choice.site).status_progress
		if progress.get("path",{}).get("uplink","") == "SAT-02":
			in_flight = true
			break
		session.advance(1.0)
	check(in_flight,"STATUS request active on actual orbital path before interruption")
	_test_node_projection(station.network)
	check(station.external_world.set_beacon(choice.sat,false),"Inject beacon outage at live orbital target")
	session.advance(1.0)
	check(satellite.state == "LOST" and station.vhf_link.is_linked(),"Orbital loss isolated from ground native owner")
	check(station.network.remote_node_reading(choice.site).node.status != "REACHABLE" and station.network.remote_node_reading("RLY-27").node.status == "REACHABLE","Only orbital evidence becomes unusable")
	var interrupted := station.network.remote_node_reading(choice.site)
	check(interrupted.status_progress.is_empty() and interrupted.node.report == prior_report,"Interrupted STATUS cannot publish a false reply")
	check(str(station.network.readings().query_notices.get(choice.site,"")).contains("INTERRUPTED"),"Interrupted request has explicit operator outcome")
	_test_node_projection(station.network)
	check(station.external_world.set_beacon(choice.sat,true),"Restore orbital beacon")
	for i in range(30):
		if satellite.state == "LINKED" and station.network.remote_node_reading(choice.site).node.status == "REACHABLE":
			break
		session.advance(1.0)
	check(satellite.state == "LINKED" and station.network.remote_node_reading(choice.site).node.status == "REACHABLE","Retained intent reacquires and verifies same orbital route")
	check(station.network.remote_node_reading(choice.site).status_progress.is_empty() and station.network.remote_node_reading(choice.site).node.report == prior_report,"Reacquisition does not silently retry interrupted application request")
	check(session.network_command("query",choice.site).accepted,"Operator explicitly retries STATUS")
	for i in range(20):
		if station.network.remote_node_reading(choice.site).node.report != prior_report:
			break
		session.advance(1.0)
	var report: Dictionary = station.network.remote_node_reading(choice.site).node.report
	check(report != prior_report and report.get("source","") == choice.site,"Explicit retry obtains actual new remote report")
	var remaining: int = station.external_world.predicted_remaining(choice.edge,station.scenario_seconds())
	check(remaining > 0 and remaining < 1200,"Bounded remaining orbital window")
	if remaining > 0 and remaining < 1200:
		session.advance(float(remaining)+1.0)
		check(station.network.remote_node_reading(choice.site).node.status != "REACHABLE","Actual passage of predicted LOS retires orbital route")
		check(station.network.remote_node_reading("RLY-27").node.status == "REACHABLE","Ground route remains reachable after orbital expiry")
	print("Commissioned integration: %s > %s, concurrent=%s, simulated %d s" % [choice.sat,choice.site,concurrent,station.scenario_seconds()-initial])
	session.free()

# A preset change used to mean A/B on one fixed endpoint. In authored
# operation it changes the endpoint identity; historical report ownership
# must survive, but the prior target's handshake must not.
func _test_authored_retune(manifest: Dictionary) -> void:
	var session := Session.new(null,false,manifest)
	var station := session.state
	for id in ["HF-01","VHF-01"]:
		var radio := station.terrestrial_radio(id)
		var channels := radio.available_channels()
		check(channels.size() >= 2,"Authored retune fixture has alternatives: " + id)
		if channels.size() < 2:
			continue
		var first: String = channels[0]
		var second: String = channels[1]
		check(session.terrestrial_command(id,"rack","NET-01" if id == "HF-01" else "NET-02").accepted and session.terrestrial_command(id,"connect").accepted,"Acquire initial native target: " + id)
		session.advance(3.0)
		check(radio.is_linked() and radio.readings().last_verified_at == station.scenario_seconds(),"Initial target verified: " + id)
		check(session.terrestrial_command(id,"query").accepted,"Request initial native report: " + id)
		session.advance(12.0)
		var report: Dictionary = radio.readings().last_report
		check(report.get("source","") == first,"Initial report is source-specific: " + id)
		check(session.terrestrial_command(id,"disconnect").accepted,"Drop before retune: " + id)
		check(radio.readings().last_verified_at >= 0,"Disconnect preserves same-target historical verification: " + id)
		var now := station.scenario_seconds()
		check(session.terrestrial_command(id,"channel",second).accepted,"Change authored endpoint: " + id)
		var reading := radio.readings()
		check(reading.relay_id == second and reading.last_verified_at == -1 and reading.measurement.is_empty() and reading.handshake_seconds == 0 and not radio.network_uplink().linked,"Retune clears previous target verification: " + id)
		check(reading.last_report == report and station.scenario_seconds() == now,"Retune preserves received source record without advancing time: " + id)
		var before := station.export_state()
		var restored := State.new(null,true,manifest)
		var error := restored.restore_candidate(before)
		check(error.is_empty() and restored.export_state() == before,"Retuned station and historical report restore exactly: " + error)
		check(session.terrestrial_command(id,"connect").accepted,"Acquire second native target: " + id)
		session.advance(3.0)
		check(radio.is_linked() and radio.readings().last_verified_at == station.scenario_seconds() and radio.readings().last_report == report,"Second target establishes fresh verification without replacing history: " + id)
	session.free()

func _test_draft(manifest: Dictionary) -> void:
	var begin := Time.get_ticks_usec()
	var session := Session.new(null, false, manifest)
	var station := session.state
	var init_usec := Time.get_ticks_usec() - begin
	var actual := station.external_world.directory()
	var known := station.external_world.known_directory(station.known_orbits)
	var sites := 0
	var known_sites := 0
	for id in manifest.actual.nodes:
		check(actual.nodes.has(id), "Compiled ground node consumed: " + id)
		if int(manifest.actual.nodes[id].dishes) > 0:
			sites += 1
		if not manifest.initial_known.nodes.has(id):
			check(not known.nodes.has(id), "Hidden node excluded: " + id)
	for id in manifest.initial_known.nodes:
		if int(manifest.initial_known.nodes[id].dishes) > 0:
			known_sites += 1
	var sat_edges := 0
	var known_sat_edges := 0
	for id in actual.edges:
		if id.begins_with("SAT:"):
			sat_edges += 1
		check(actual.nodes.has(actual.edges[id].a) and actual.nodes.has(actual.edges[id].b), "Actual edge endpoints")
	for id in known.edges:
		if id.begins_with("SAT:"):
			known_sat_edges += 1
		check(known.nodes.has(known.edges[id].a) and known.nodes.has(known.edges[id].b), "Known edge endpoints")
	check(sat_edges == 20 * sites and known_sat_edges == 20 * known_sites, "Generated orbital edge count")
	check(actual.nodes.size() == manifest.actual.nodes.size() + 22, "All orbital and ground nodes")
	check(actual.edges.size() == manifest.actual.edges.size() + sat_edges + 4, "All actual compatible edges")
	print("Authored scenario: %d actual / %d known nodes, %d actual / %d known edges, %d remote posts, %d native candidates; init %.2f ms" % [
		actual.nodes.size(), known.nodes.size(), actual.edges.size(), known.edges.size(),
		manifest.actual.posts.size(), manifest.actual.local_links.size(), init_usec / 1000.0])
	_measure("owner-idle", station, 120)
	# Exercise selectable online direct destinations without depending on
	# the owner's provisional names, numbering or exact network structure.
	var connected := 0
	for id in ["HF-01", "VHF-01"]:
		var radio := station.terrestrial_radio(id)
		for channel in radio.available_channels():
			if not manifest.actual.nodes.get(channel, {}).get("online", false):
				continue
			if radio.readings().channel != channel:
				check(session.terrestrial_command(id, "channel", channel).accepted, "Select authored direct target")
			var rack := "NET-01" if id == "HF-01" else "NET-02"
			check(session.terrestrial_command(id, "rack", rack).accepted, "Assign authored rack")
			check(session.terrestrial_command(id, "connect").accepted, "Connect authored uplink")
			connected += 1
			break
	station.advance(3.0)
	var linked := 0
	for id in ["HF-01", "VHF-01"]:
		if station.terrestrial_radio(id).is_linked():
			linked += 1
	check(linked == connected, "All selected authored online uplinks acquire")
	_measure("owner-active-%d-uplinks" % linked, station, 120)
	var snapshot := station.export_state()
	var restored := State.new(null, true, manifest)
	var problem := restored.restore_candidate(snapshot)
	check(problem.is_empty() and restored.export_state() == snapshot, "Full owner snapshot round trip: " + problem)
	_test_authored_files(session, manifest)
	session.free()
	_measure("legacy-idle", State.new(), 120)

func _test_authored_files(session: Session, manifest: Dictionary) -> void:
	var directory := "user://authored_save_test_%d" % OS.get_process_id()
	var store := SaveStore.new(directory)
	for slot in [1,2]:
		for suffix in ["",".bak"]:
			var path: String = store.slot_path(slot) + str(suffix)
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var identity := session.save_scenario_id()
	var snapshot := session.state.export_state()
	check(identity.begins_with(State.AUTHORED_SAVE_PREFIX) and identity != State.SAVE_SCENARIO_ID, "Distinct authored slot identity")
	check(not session.save_game(1, false, store).ok, "Authored file save requires CONFIG pause")
	session.set_config_paused(true)
	var saved := session.save_game(1, false, store)
	check(saved.ok, "Authored gameplay file save: " + str(saved.get("error","")))
	if saved.ok:
		check(store.slot_register(identity)[0].status == "AVAILABLE" and store.slot_register(State.SAVE_SCENARIO_ID)[0].status == "INVALID", "Authored slot incompatible with legacy")
		var changed := manifest.duplicate(true)
		changed.coverage_width = float(manifest.get("coverage_width", 960)) + 1.0
		var other := Session.new(null, false, changed)
		other.set_config_paused(true)
		var other_before := other.state.export_state()
		check(other.save_scenario_id() != identity and store.slot_register(other.save_scenario_id())[0].status == "INVALID", "Changed manifest slot incompatible")
		check(not other.load_game(1, store).ok and other.state.export_state() == other_before, "Incompatible file leaves station unchanged")
		other.free()
		var corrupted := snapshot.duplicate(true)
		corrupted.authored_scenario.digest = "wrong"
		check(store.write_slot(2, SaveStore.envelope(identity, session.state.elapsed_seconds(), corrupted)).ok, "Mismatched owner digest fixture")
		check(not session.load_game(2, store).ok and session.state.export_state() == snapshot, "Owner digest validated independently of slot identity")
		session.set_time_rate(5)
		session.set_config_paused(false)
		session.advance(7.5)
		session.set_config_paused(true)
		var loaded := session.load_game(1, store)
		check(loaded.ok and session.state.export_state() == snapshot and session.is_config_paused() and session.time_rate() == 5, "Authored file round trip retains exact state, pause and rate: " + str(loaded.get("error","")))
		if loaded.ok:
			var uninterrupted := State.new(null, true, manifest)
			check(uninterrupted.restore_candidate(snapshot).is_empty(), "Continuation reference")
			uninterrupted.advance(17.5)
			session.set_config_paused(false)
			session.advance(17.5)
			check(session.state.export_state() == uninterrupted.export_state(), "Authored file continuation matches detached reference")
	for slot in [1,2]:
		for suffix in ["",".bak"]:
			var path: String = store.slot_path(slot) + str(suffix)
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(directory))

# Permanent unique paths must be identical to the existing general planner.
# Exercise branches, non-forwarding endpoints, cycles and parallel bands.
func _test_ground_tree_scopes() -> void:
	for shape in ["line", "branch", "cycle", "parallel"]:
		var nodes := {"RLY-A": _node("RELAY", 1344.0, 0), "RLY-B": _node("RELAY", 1380.0, 0),
			"RLY-C": _node("RELAY", 1420.0, 0), "RES-D": _node("RESEARCH", 1460.0, 0, false),
			"RES-E": _node("RESEARCH", 1500.0, 0, false)}
		var edges := {"GROUND:HF:RLY-A:RLY-B": _edge("RLY-A", "RLY-B", "HF"),
			"GROUND:HF:RES-D:RLY-B": _edge("RLY-B", "RES-D", "HF")}
		if shape == "line":
			edges.erase("GROUND:HF:RES-D:RLY-B")
			edges["GROUND:HF:RLY-B:RLY-C"] = _edge("RLY-B", "RLY-C", "HF")
			edges["GROUND:HF:RES-D:RLY-C"] = _edge("RLY-C", "RES-D", "HF")
			edges["GROUND:HF:RES-D:RES-E"] = _edge("RES-D", "RES-E", "HF")
		else:
			edges["GROUND:HF:RLY-A:RLY-C"] = _edge("RLY-A", "RLY-C", "HF")
			edges["GROUND:HF:RES-E:RLY-C"] = _edge("RLY-C", "RES-E", "HF")
		if shape == "cycle":
			edges["GROUND:HF:RLY-B:RLY-C"] = _edge("RLY-B", "RLY-C", "HF")
		if shape == "parallel":
			edges["GROUND:VHF:RLY-A:RLY-B"] = _edge("RLY-A", "RLY-B", "VHF")
		var manifest := _manifest(nodes, edges, {"GROUND:HF:MERIDIAN:RLY-A": {"target": "RLY-A",
			"band": "HF", "rate": 128, "latency": 1}})
		var station := State.new(null, true, manifest)
		var now := station.scenario_seconds()
		var config = station.network.configuration
		for edge in edges:
			var request: Dictionary = config.request_change(edge, "ENABLED")
			check(not request.is_empty(), shape + " configuration intent")
			var ack: Dictionary = station.external_world.receive_connection_request(config.dispatch(edge, now), now)
			check(config.receive_ack(ack, now), shape + " configuration ACK")
		station.refresh_communications_power()
		check(station.hf_link.configure_rack("NET-01"), shape + " rack")
		station.refresh_communications_power()
		check(station.hf_link.request_connect(), shape + " acquisition")
		station.refresh_communications_power()
		station.advance(3.0)
		check(station.hf_link.is_linked(), shape + " linked")
		var ground: Dictionary = config.confirmed_edges()
		var link: Dictionary = station.hf_link.network_uplink()
		var fast: Dictionary = station.network._collect_permanent_ground_tree(link, ground)
		var unique: bool = shape in ["line", "branch"]
		check(fast.is_empty() != unique, shape + " unique-path detection or general fallback")
		var general := {}
		station.network._search_scope(link, general, {"confirmed": ground, "orbital_hops": []})
		if unique:
			check(fast == general and fast.keys() == general.keys(), shape + " exact tree/general candidate identity and ordering")
		var candidates := station.reconstructed_network_candidates()
		station.network.force_uncached_ground_scopes_for_test = true
		var reference := station.reconstructed_network_candidates()
		station.network.force_uncached_ground_scopes_for_test = false
		check(candidates == reference and candidates.keys() == reference.keys(), shape + " public candidate equivalence")
		check(candidates.has("RES-D"), shape + " terminal reachable in candidate graph")
		check(candidates.has("RES-E") == (shape != "line"), shape + " non-forwarding endpoint stops traversal")
		if candidates.has("RES-D"):
			check(candidates["RES-D"].size() == (1 if unique else 2), shape + " correct alternative count")
		var snapshot := station.export_state()
		var comparison := State.new(null, true, manifest)
		var error := comparison.restore_candidate(snapshot)
		check(error.is_empty(), shape + " restore: " + error)
		if not error.is_empty():
			continue
		comparison.network.force_uncached_ground_scopes_for_test = true
		comparison.network.force_uncached_ground_evidence_for_test = true
		var start := Time.get_ticks_usec()
		station.advance(60.0)
		var fast_usec := Time.get_ticks_usec() - start
		start = Time.get_ticks_usec()
		comparison.advance(60.0)
		var reference_usec := Time.get_ticks_usec() - start
		check(station.export_state() == comparison.export_state(), shape + " exact 60 s continuation")
		check(station.network.map_readings() == comparison.network.map_readings(), shape + " exact final map")
		print("Ground scope %s: 60 s cached %.2f ms / general uncached %.2f ms" % [shape,
			fast_usec / 1000.0, reference_usec / 1000.0])

func _scale_manifest(size: int) -> Dictionary:
	var nodes := {}
	var edges := {}
	for i in range(size):
		var id := "SYN-%03d" % i
		nodes[id] = _node("GATEWAY" if i % 4 == 0 else "RELAY", 1344.0 + float(i % 40) * 35.0, 1 if i % 4 == 0 else 0)
		if i > 0:
			var a := "SYN-%03d" % (i - 1)
			edges["GROUND:HF:%s:%s" % [a, id]] = _edge(a, id, "HF")
			if i % 2 == 0:
				edges["GROUND:VHF:%s:%s" % [a, id]] = _edge(a, id, "VHF")
	return _manifest(nodes, edges, {"GROUND:HF:MERIDIAN:SYN-000": {"target": "SYN-000", "band": "HF", "rate": 128, "latency": 1}})

func _benchmark(label: String, manifest: Dictionary, seconds: int) -> void:
	var station := State.new(null, true, manifest)
	_measure(label, station, seconds)

func _measure(label: String, station: State, seconds: int) -> void:
	var step_usec := 0
	var map_usec := 0
	var map_count := 0
	for i in range(seconds):
		var start := Time.get_ticks_usec()
		station.advance(1.0)
		step_usec += Time.get_ticks_usec() - start
		if i % 5 == 0:
			start = Time.get_ticks_usec()
			var reading := station.network.map_readings()
			map_usec += Time.get_ticks_usec() - start
			map_count += 1
			check(not reading.nodes.is_empty(), "Map projection nonempty")
	print("Authored benchmark %s: %d ticks, %.2f steps/s, %.3f ms mean map projection (%d samples)" % [
		label, seconds, seconds * 1000000.0 / maxf(1.0, step_usec), map_usec / (1000.0 * map_count), map_count])


# Deliberately commissioned developer fixture. Pre-existing configuration
# is seeded through exact request/ACK owner interfaces, not the player UI.
# This isolates steady-state routing and concurrent transport from the
# time required to manually establish dozens of compatible links.
func _test_loaded(size: int) -> void:
	var manifest := _scale_manifest(size)
	manifest.actual.local_links["GROUND:VHF:MERIDIAN:SYN-000"] = {"target": "SYN-000", "band": "VHF", "rate": 2048, "latency": 1}
	manifest.initial_known.local_links = manifest.actual.local_links.duplicate(true)
	var station := State.new(null, true, manifest)
	var now := station.scenario_seconds()
	var config = station.network.configuration
	for edge in manifest.initial_known.edges:
		var request: Dictionary = config.request_change(edge, "ENABLED")
		check(not request.is_empty(), "Loaded fixture configuration intent")
		var ack: Dictionary = station.external_world.receive_connection_request(config.dispatch(edge, now), now)
		check(config.receive_ack(ack, now), "Loaded fixture exact configuration ACK")
	station.refresh_communications_power()
	check(station.hf_link.configure_rack("NET-01") and station.vhf_link.configure_rack("NET-02"), "Loaded fixture racks")
	station.refresh_communications_power()
	check(station.hf_link.request_connect() and station.vhf_link.request_connect(), "Loaded fixture acquisition")
	station.refresh_communications_power()
	station.advance(3.0)
	check(station.hf_link.is_linked() and station.vhf_link.is_linked(), "Loaded fixture linked")
	var candidates := station.reconstructed_network_candidates()
	check(candidates.has("SYN-%03d" % (size - 1)), "Loaded full ground chain routable")
	# Reference and cached searches use the exact same immutable topology.
	var target := "SYN-%03d" % (size - 1)
	station.network.force_uncached_ground_scopes_for_test = true
	var reference := station.reconstructed_network_candidates()
	station.network.force_uncached_ground_scopes_for_test = false
	check(candidates == reference, "Cached ground candidate identity/order equivalence")
	if candidates.has(target):
		candidates[target][0].rate = 1
		check(station.reconstructed_network_candidates() == reference, "Caller cannot mutate retained candidates")

	_measure("synthetic-loaded-%d" % size, station, 120)
	var snapshot := station.export_state()
	var partitioned := State.new(null, true, manifest)
	var bulk := State.new(null, true, manifest)
	var error := partitioned.restore_candidate(snapshot)
	check(error.is_empty(), "Loaded partition restore: " + error)
	error = bulk.restore_candidate(snapshot)
	check(error.is_empty(), "Loaded bulk restore: " + error)
	if not error.is_empty():
		return
	# Same authoritative timeline; 5-second batches approximate 5x stepping
	# boundaries, not measured interactive FPS or a sleep wake-policy test.
	var start := Time.get_ticks_usec()
	for i in range(12):
		partitioned.advance(5.0)
	var partition_usec := Time.get_ticks_usec() - start
	start = Time.get_ticks_usec()
	bulk.network.force_uncached_ground_scopes_for_test = true
	bulk.advance(60.0)
	var bulk_usec := Time.get_ticks_usec() - start
	check(partitioned.export_state() == bulk.export_state(), "Loaded partition/bulk deterministic state")
	check(partitioned.network.map_readings() == bulk.network.map_readings(), "Loaded map projection equivalence")
	print("Authored loaded comparison %d: 60 s in %.2f ms (cached 5s batches), %.2f ms (uncached bulk)" % [size, partition_usec / 1000.0, bulk_usec / 1000.0])
	# Compare only the within-interval delivery cache, using identical
	# advancement partitions and unchanged ground-route caching.
	var transport_cached := State.new(null,true,manifest)
	var transport_reference := State.new(null,true,manifest)
	var cached_error := transport_cached.restore_candidate(snapshot)
	var reference_error := transport_reference.restore_candidate(snapshot)
	check(cached_error.is_empty() and reference_error.is_empty(),"Delivery comparison restores")
	if cached_error.is_empty() and reference_error.is_empty():
		transport_reference.network.force_uncached_transport_delivery_for_test = true
		start = Time.get_ticks_usec()
		transport_cached.advance(60.0)
		var cached_usec := Time.get_ticks_usec() - start
		start = Time.get_ticks_usec()
		transport_reference.advance(60.0)
		var uncached_usec := Time.get_ticks_usec() - start
		check(transport_cached.export_state() == transport_reference.export_state(),"Exact delivery-cache comparison state")
		print("Authored transport cache %d: 60 s cached %.2f ms / uncached %.2f ms" % [size,cached_usec/1000.0,uncached_usec/1000.0])
	# Preserve per-second exact continuation across cached and uncached
	# local evidence validation, including hidden failure and recovery.
	var auto_fast := State.new(null,true,manifest)
	var auto_reference := State.new(null,true,manifest)
	var fast_error := auto_fast.restore_candidate(snapshot)
	var auto_error := auto_reference.restore_candidate(snapshot)
	check(fast_error.is_empty() and auto_error.is_empty(),"Scheduler comparison restores")
	if fast_error.is_empty() and auto_error.is_empty():
		auto_reference.network.force_uncached_ground_evidence_for_test = true
		var fault_edge := "GROUND:HF:SYN-000:SYN-001"
		for step in range(60):
			if step == 10 or step == 35:
				var enabled := step == 35
				check(auto_fast.external_world.set_edge_enabled(fault_edge,enabled) and auto_reference.external_world.set_edge_enabled(fault_edge,enabled),"Scheduler comparison hidden fault transition")
			auto_fast.advance(1.0)
			auto_reference.advance(1.0)
			check(auto_fast.export_state() == auto_reference.export_state(),"Exact cached/uncached state/dispatch %d sites step %d" % [size,step])
			check(auto_fast.network.route_traffic() == auto_reference.network.route_traffic(),"Exact cached/uncached traffic")
		check(auto_fast.network.map_readings() == auto_reference.network.map_readings(),"Exact cached/uncached final map")
	# Pending disable is a local eligibility change even before ACK. Compare
	# against the reference immediately and after an exact timed boundary.
	var cut := "GROUND:HF:SYN-000:SYN-001"
	check(not station.network.configuration.request_change(cut, "DISABLED").is_empty(), "Withdraw configured edge")
	var changed := station.reconstructed_network_candidates()
	station.network.force_uncached_ground_scopes_for_test = true
	check(changed == station.reconstructed_network_candidates() and not changed.has(target), "Configuration change invalidates ground scope")
	station.network.force_uncached_ground_scopes_for_test = false
	station.refresh_communications_power()
	station.advance(1.0)
	check(not station.reconstructed_network_candidates().has(target), "Withdrawn link cannot return via cached scope")


# Actual authored coordinates, including unknown installations, use the
# station clock. No topology or physical effects are introduced.
func _test_regional_weather_owner() -> void:
	var manifest := _manifest({"WX-WEST":_node("WEATHER", 384.0,0,false),
		"WX-HIDDEN":_node("WEATHER", 1920.0,0,false),
		"WX-EAST":_node("WEATHER", 3072.0,0,false)}, {}, {})
	manifest.initial_known.nodes.erase("WX-HIDDEN")
	var station := State.new(null,true,manifest)
	var world := station.external_world
	var weather := world.regional_weather
	var start := station.scenario_seconds()
	var before := station.export_state()
	var map_before := station.network.map_readings()
	var plan := {"id":weather.next_event_id(),"type":"STORM","start":start+2,
		"direction":1,"width":200000,"speed":100000,"intensity":500,
		"hold":{"distance":500000,"seconds":4,"dissipate":true}}
	var past := plan.duplicate(true)
	past.start = start-1
	check(not station.admit_weather_event(past) and station.export_state()==before,"Reject past event admission without mutation")
	check(station.admit_weather_event(plan),"Admit future event on actual authored ground")
	check(not station.admit_weather_event(plan),"Reject overlapping or concurrent scheduled event")
	check(station.network.map_readings()==map_before and not station.network.known_remote_node("WX-HIDDEN"),"Private plan admission discloses no event or hidden station")
	var admitted := weather.exposure_reading()
	check(admitted.exposed.is_empty() and admitted.next_due==start+3,"Future plan has first analytically scheduled ground transition")
	plan.hold.seconds = 999
	admitted.plan.clear()
	check(weather.exposure_reading().plan.hold.seconds==4,"Admission and reading detach mutable caller data")
	var pending := station.export_state()
	var pending_copy := State.new(null,true,manifest)
	var pending_error := pending_copy.restore_candidate(pending)
	check(pending_error.is_empty() and pending_copy.export_state()==pending,"Future event save reconstructs exact schedule: "+pending_error)
	station.advance(3.0)
	check(weather.is_exposed("WX-WEST") and not weather.is_exposed("MERIDIAN"),"West site exposed at first actual boundary")
	station.advance(3.0)
	check(not weather.is_exposed("WX-WEST") and weather.is_exposed("MERIDIAN"),"Meridian anchor enters at its correct boundary")
	station.advance(2.0)
	# The held strip spans (300000,500000]; canonical V09 Meridian
	# (350000) is now inside, not exactly at the former trailing boundary.
	check(weather.is_exposed("MERIDIAN") and weather.is_exposed("WX-HIDDEN") and not weather.is_exposed("WX-EAST"),"Stationary strip includes V09 Meridian and hidden actual site, not unvisited east")
	var mid := station.export_state()
	var clone := State.new(null,true,manifest)
	var error := clone.restore_candidate(mid)
	check(error.is_empty() and clone.export_state()==mid and clone.external_world.regional_weather.exposure_reading()==weather.exposure_reading(),"Mid-event restore reconstructs exposure and cursor: "+error)
	var malformed := mid.duplicate(true)
	malformed.external_world.regional_weather.plan.id = "weather.event/999"
	check(State.new(null,true,manifest).restore_candidate(malformed)=="INVALID EXTERNAL WORLD","Reject forged event sequence identity")
	malformed = mid.duplicate(true)
	malformed.external_world.regional_weather.admitted_at = start-1
	check(State.new(null,true,manifest).restore_candidate(malformed)=="INVALID EXTERNAL WORLD","Reject pre-scenario admission")
	station.advance(3.0)
	check(weather.exposure_reading()=={"plan":{},"exposed":{},"next_due":-1},"Dissipation processes last clearances and retires plan")
	check(station.environment.export_state()==before.environment,"Regional event does not change existing physical environment")
	if error.is_empty():
		for step in range(12):
			clone.advance(0.25)
		check(clone.export_state()==station.export_state(),"Mid-event fractional partitions match bulk advancement")
	if pending_error.is_empty():
		for step in range(11):
			pending_copy.advance(1.0)
		check(pending_copy.export_state()==station.export_state(),"Future plan restored and whole-second partitioned continuation match")
	var immediate := {"id":weather.next_event_id(),"type":"STORM","start":station.scenario_seconds(),"direction":-1,
		"width":200000,"speed":100000,"intensity":300,"hold":{}}
	check(station.admit_weather_event(immediate),"Retired plan frees admission for next monotonic identity")
	check(not station.admit_weather_event(immediate),"Immediate duplicate rejected")
	station.advance(12.0)
	var finished := station.export_state()
	var finished_copy := State.new(null,true,manifest)
	check(finished_copy.restore_candidate(finished).is_empty() and finished_copy.external_world.regional_weather.next_event_id()=="weather.event/3","Retired sequence survives save without unbounded plan history")
	var endpoint := RegionalWeather.new({"ENTRY":0})
	var endpoint_plan := {"id":endpoint.next_event_id(),"type":"STORM","start":start,"direction":1,
		"width":100000,"speed":100000,"intensity":100,"hold":{}}
	check(endpoint.admit(endpoint_plan,start) and endpoint.is_exposed("ENTRY"),"Immediate admission applies current-second exposure, not next tick")
	endpoint.advance_to(start+1)
	check(not endpoint.is_exposed("ENTRY"),"Immediate entry clears exactly one second later")
	endpoint.advance_to(start+11)
	check(endpoint.exposure_reading().plan.is_empty(),"Event retires after region clearance even with no remaining exposure rows")

	# Isolate actual observation at a due boundary; seed only the existing
	# complete installation boundary, never an observation or forecast.
	var observing := Infrastructure.new(Catalogue.new(true),null,manifest)
	var request := {"kind":"UPLOAD","target":"WX-HIDDEN","content":"software.wxr.v1","size":4096,"offset":0}
	check(observing.remote_service_reply(request,start).get("accepted",false),"Fixture seeds actual reporting installation")
	var due := start+WeatherReport.INITIAL_DELAY
	var active := {"id":observing.regional_weather.next_event_id(),"type":"STORM","start":due-5,
		"direction":1,"width":200000,"speed":100000,"intensity":500,
		"hold":{"distance":500000,"seconds":10,"dissipate":true}}
	check(observing.regional_weather.admit(active,start),"Schedule report-time exposure")
	observing.regional_weather.advance_to(due)
	observing.advance_weather_reports(due)
	check(observing.regional_weather.is_exposed("WX-HIDDEN") and not observing.has_weather_reports(),"Exposure at report deadline suppresses contradictory fresh routine all-clear")
	observing.regional_weather.advance_to(start+WeatherReport.INTERVAL)
	observing.advance_weather_reports(start+WeatherReport.INTERVAL)
	check(observing.weather_outbox().get("WX-HIDDEN",{})==WeatherReport.observation("WX-HIDDEN",start+WeatherReport.INTERVAL),"Clearance resumes original routine cadence without retroactive report")


# Run against both the compiled draft and committed scenario CI inputs.
# Independent fixed-anchor geometry oracle; no known-directory selection,
# orbital display coordinates, or UI state can alter actual exposure.
func _test_actual_weather_ground(manifest: Dictionary) -> void:
	var world := Infrastructure.new(Catalogue.new(true),null,manifest)
	var coordinates := {"MERIDIAN":350000}
	for source in manifest.actual.nodes:
		coordinates[source] = roundi(float(manifest.actual.nodes[source].anchor[0])/3840.0*1000000.0)
	var start := 259200
	for direction in [1,-1]:
		var plan := {"id":world.regional_weather.next_event_id(),"type":"STORM","start":start,
			"direction":direction,"width":200000,"speed":100000,"intensity":100,"hold":{}}
		check(world.regional_weather.admit(plan,start),"Admit authored actual-region traversal")
		for offset in range(13):
			world.regional_weather.advance_to(start+offset)
			var expected := {}
			for source in coordinates:
				var distance: int = coordinates[source] if direction==1 else 1000000-int(coordinates[source])
				if distance<=offset*100000 and distance>offset*100000-200000:
					expected[source] = start+ceili(float(distance)/100000.0)
			check(world.regional_weather.exposure_reading().exposed==expected,"Actual authored source exposure matches fixed-anchor geometry / %d / %d"%[direction,offset])
		start += 13

func _event_stages(world: Infrastructure, source: String) -> Array[String]:
	var result: Array[String] = []
	for report in world.weather_event_outbox().get(source,[]):
		result.append(report.stage)
	return result

func _event_install(world: Infrastructure, source: String, now: int) -> bool:
	var request := {"kind":"UPLOAD","target":source,"content":"software.wxr.v1","size":4096,"offset":0}
	return world.remote_service_reply(request,now).get("accepted",false)

func _test_live_weather_observations() -> void:
	var manifest := _manifest({"WX-HIDDEN":_node("WEATHER", 384.0,0,false),
		"WX-MISS":_node("WEATHER", 384.0,0,false),"WX-LATE":_node("WEATHER", 384.0,0,false),
		"WX-BARE":_node("WEATHER", 384.0,0,false),"WX-UNVISITED":_node("WEATHER", 3072.0,0,false)}, {}, {})
	manifest.initial_known.nodes.erase("WX-HIDDEN")
	var station := State.new(null,true,manifest)
	var world := station.external_world
	var start := station.scenario_seconds()
	station.archive.provision_starting_library(start)
	for source in ["WX-HIDDEN","WX-MISS","WX-UNVISITED"]:
		check(_event_install(world,source,start),"Seed actual completed WXR installation "+source)
	var map_before := station.network.map_readings()
	var plan := {"id":world.regional_weather.next_event_id(),"type":"STORM","start":start+110,
		"direction":1,"width":200000,"speed":10000,"intensity":500,
		"hold":{"distance":250000,"seconds":10,"dissipate":true}}
	check(station.admit_weather_event(plan),"Admit future event with current-second early observation")
	check(_event_stages(world,"WX-HIDDEN")==["EARLY"] and _event_stages(world,"WX-MISS")==["EARLY"],"Installed operational sources observe immediate early boundary including undiscovered site")
	check(world.weather_event_outbox().size()==2 and station.network.map_readings()==map_before,"Uninstalled/unvisited sites and local map receive no fabricated report")
	check(world.set_receiver("WX-MISS",false),"Disable receiver before leading milestone")
	station.advance(120.0)
	check(_event_stages(world,"WX-HIDDEN")==["EARLY","LEADING"] and _event_stages(world,"WX-MISS")==["EARLY"],"Only actual operational source observes leading boundary")
	check(_event_install(world,"WX-LATE",station.scenario_seconds()),"Install late service after leading opportunity")
	check(_event_stages(world,"WX-LATE").is_empty(),"Late installation does not replay missed early/leading observations")
	station.advance(1.0)
	check(_event_stages(world,"WX-HIDDEN")==["EARLY","LEADING","TRAILING"] and _event_stages(world,"WX-LATE")==["TRAILING"],"Late service observes next actual distinct trailing opportunity")
	check(_event_stages(world,"WX-MISS")==["EARLY"] and world.set_receiver("WX-MISS",true),"Unavailable source misses trailing opportunity and recovers without backfill")
	var mid := station.export_state()
	var copy := State.new(null,true,manifest)
	var error := copy.restore_candidate(mid)
	check(error.is_empty() and copy.export_state()==mid and copy.external_world.weather_event_outbox()==world.weather_event_outbox(),"Mid-event restore retains committed observations and skips consumed milestones: "+error)
	var malformed := mid.duplicate(true)
	if malformed.external_world.weather_event_reports.has("WX-HIDDEN"):
		malformed.external_world.weather_event_reports["WX-HIDDEN"][0].report.fields["LOCAL STATUS"] = "FORGED"
		check(State.new(null,true,manifest).restore_candidate(malformed)=="INVALID EXTERNAL WORLD","Reject forged committed observation")
	station.advance(24.0)
	check(world.regional_weather.exposure_reading().plan.is_empty(),"Final dissolution retires actual event")
	check(_event_stages(world,"WX-HIDDEN")==["LEADING","TRAILING","CLEARANCE"] and _event_stages(world,"WX-MISS")==["EARLY","CLEARANCE"] and _event_stages(world,"WX-LATE")==["TRAILING","CLEARANCE"],"Final clearance observed before retirement; bounded latest three and missed stages remain missed")
	var final_reports := world.weather_event_outbox()
	var expected := WeatherForecast.observe(plan,start,"WX-HIDDEN",100000,350000,"CLEARANCE",start+145,true)
	var hidden: Array = final_reports.get("WX-HIDDEN",[])
	check(not hidden.is_empty() and hidden[-1]==expected and not hidden[-1].has("plan"),"Actual committed clearance matches exact deterministic payload, with no plan in report")
	check(_event_stages(world,"WX-BARE").is_empty() and _event_stages(world,"WX-UNVISITED").is_empty(),"Uninstalled and unvisited sites never produce event observations")
	if not hidden.is_empty():
		hidden[-1].fields.clear()
		check(world.weather_event_outbox()["WX-HIDDEN"][-1]==expected,"Outgoing event register returns detached committed values")
	if error.is_empty():
		for step in range(24):
			copy.advance(1.0)
		check(copy.export_state()==station.export_state(),"Partitioned restored milestone continuation matches bulk station advance")
	var retired := station.export_state()
	var retired_copy := State.new(null,true,manifest)
	var retired_error := retired_copy.restore_candidate(retired)
	check(retired_error.is_empty() and retired_copy.export_state()==retired,"Bounded issue provenance restores exact reports after event retirement: "+retired_error)
	check(not station.archive.contains(expected.id),"Private event producer cannot inject local DATA receipt")
	station.advance(35.0)
	check(not world.weather_outbox().has("WX-HIDDEN") and world.weather_outbox().has("WX-UNVISITED"),"Post-clearance grace suppresses contradictory routine while unvisited source follows ordinary cadence")

	# Existing routine transfer pins survive observation supersession. This
	# isolates the remote owner boundary without inventing a network receipt.
	var remote := Infrastructure.new(Catalogue.new(true),null,manifest)
	check(_event_install(remote,"WX-HIDDEN",start),"Seed remote reporting capability")
	var routine_due := start+WeatherReport.INTERVAL
	remote.advance_weather_reports(routine_due)
	var old: Dictionary = remote.weather_outbox().get("WX-HIDDEN",{})
	check(not old.is_empty() and remote.pin_weather_attempt("WX-HIDDEN",old),"Pin existing immutable routine report")
	var next := plan.duplicate(true)
	next.id = remote.regional_weather.next_event_id()
	next.start = routine_due+110
	check(remote.admit_weather_event(next,routine_due),"Admit event with early warning while routine is pinned")
	check(not remote.has_weather_reports() and remote.weather_attempt_matches("WX-HIDDEN",old.get("id","")) and _event_stages(remote,"WX-HIDDEN")==["EARLY"],"Observed event supersedes unsent routine without changing in-flight pin")
	var pin_state := remote.export_state()
	var pin_copy := Infrastructure.new(Catalogue.new(true),null,manifest)
	check(pin_copy.restore_state(pin_state,routine_due,routine_due-start) and pin_copy.export_state()==pin_state,"Routine pin without routine outbox restores against superseding event evidence")
	check(remote.finish_weather_attempt("WX-HIDDEN",old.get("id",""),true) and _event_stages(remote,"WX-HIDDEN")==["EARLY"],"Completing old routine cannot erase newer event reports")
	for offset in [120,121,145]:
		remote.advance_regional_weather(routine_due+offset)
	check(_event_stages(remote,"WX-HIDDEN")==["LEADING","TRAILING","CLEARANCE"],"Remote exact observation sequence remains bounded")
	remote.advance_weather_reports(start+360)
	remote.advance_weather_reports(start+540)
	check(not remote.has_weather_reports() and _event_stages(remote,"WX-HIDDEN").size()==3,"Clearance evidence survives routine deadlines inside validity grace")
	check(remote.set_receiver("WX-HIDDEN",false),"Inoperative source at first eligible all-clear")
	remote.advance_weather_reports(start+720)
	check(not remote.has_weather_reports() and _event_stages(remote,"WX-HIDDEN").size()==3,"No purge without legitimate new operational routine")
	check(remote.set_receiver("WX-HIDDEN",true),"Restore operational source")
	remote.advance_weather_reports(start+900)
	check(remote.weather_outbox().get("WX-HIDDEN",{})==WeatherReport.observation("WX-HIDDEN",start+900) and remote.weather_event_outbox().is_empty(),"Original cadence emits fresh all-clear and purges obsolete unsent event evidence")

# A background event pin can outlive its three-entry source register.
# This focused owner test supplements real interrupted RX coverage.
func _test_evicted_event_pin() -> void:
	var manifest := _manifest({"WX-01":_node("WEATHER", 384.0,0,false)}, {}, {})
	var world := Infrastructure.new(Catalogue.new(true),null,manifest)
	var start := 259200
	check(_event_install(world,"WX-01",start),"Install source for evicted pin fixture")
	var plan := {"id":world.regional_weather.next_event_id(),"type":"STORM","start":start+110,
		"direction":1,"width":200000,"speed":10000,"intensity":500,
		"hold":{"distance":250000,"seconds":10,"dissipate":true}}
	check(world.admit_weather_event(plan,start),"Issue early event for pin fixture")
	var early: Dictionary = world.weather_delivery_candidates().get("WX-01",{})
	check(not early.is_empty() and world.pin_weather_attempt("WX-01",early),"Pin original early event")
	for offset in [120,121,145]:
		world.advance_regional_weather(start+offset)
	check(_event_stages(world,"WX-01")==["LEADING","TRAILING","CLEARANCE"] and world.weather_attempt_payload()==early,"New milestones evict queued early report without changing pin")
	var snapshot := world.export_state()
	var copy := Infrastructure.new(Catalogue.new(true),null,manifest)
	check(copy.restore_state(snapshot,start+145,145) and copy.export_state()==snapshot,"Evicted event pin restores with bounded original provenance")
	var request := {"kind":"WEATHER","target":"WX-01","content":early.get("id",""),"size":512,"offset":0}
	var reply := world.remote_service_reply(request,start+145)
	check(reply.get("data",{})==early,"Actual response uses committed pin rather than retired trajectory")
	check(world.finish_weather_attempt("WX-01",early.get("id",""),true) and _event_stages(world,"WX-01")==["LEADING","TRAILING","CLEARANCE"] and world.has_weather_delivery(),"Completion of evicted pin cannot remove newer pending entries")

# Pure balance and identity checks, plus live fresh gameplay composition,
# no-route production, actual 5x continuation and detached save restore.
func _test_autonomous_weather() -> void:
	var start := State.SCENARIO_START_SECONDS
	var anchor := start
	var modes := {}
	var directions := {}
	for sequence in range(32):
		var due := WeatherGenerator.admission_at(sequence,anchor)
		var plan := WeatherGenerator.plan_for(sequence,anchor)
		check(WeatherTrajectory.valid_plan(plan) and plan==WeatherGenerator.plan_for(sequence,anchor),"Autonomous plan is valid and deterministic")
		if plan.is_empty():
			return
		var gap := due-anchor
		check(gap>=(300 if sequence==0 else 480) and gap<=(600 if sequence==0 else 1080) and plan.id=="weather.event/%d"%(sequence+1) and plan.start==due+180,"Admission gap, stable identity and approach interval")
		check(plan.width>=180000 and plan.width<=350000 and plan.speed>=900 and plan.speed<=1800 and plan.intensity>=250 and plan.intensity<=800,"Generated parameters within prototype bounds")
		directions[plan.direction]=true
		var hold: Dictionary = plan.hold
		if hold.is_empty():
			modes["TRAVERSE"]=true
		else:
			check(hold.distance>=300000 and hold.distance<=750000 and hold.seconds>=120 and hold.seconds<=300,"Generated stationary hold bounded")
			modes["DISSOLVE" if hold.dissipate else "ONWARD"]=true
		anchor=WeatherTrajectory.end_at(plan)
		check(anchor>due,"Generated event ends after admission")
	check(modes.size()==3 and directions.size()==2,"Deterministic sequence exercises both directions and all three trajectory families")
	check(WeatherGenerator.admission_at(0,WeatherTrajectory.MAX_TIME)==-1 and WeatherGenerator.plan_for(0,WeatherTrajectory.MAX_TIME).is_empty(),"No unrepresentable event beyond scenario horizon")

	var manifest := _manifest({"WX-WEST":_node("WEATHER", 384.0,0,false),
		"WX-EAST":_node("WEATHER", 3456.0,0,false)}, {}, {})
	manifest.initial_known.nodes.erase("WX-EAST")
	var session := Session.new(null,true,manifest)
	var station := session.state
	var world := station.external_world
	var regional := world.regional_weather
	var first_due := WeatherGenerator.admission_at(0,start)
	var first_plan := WeatherGenerator.plan_for(0,start)
	check(regional.export_state().generation_anchor==start and not regional.enable_generation(start),"Fresh commissioned game enables exactly one autonomous schedule")
	check(State.new(null,true,manifest).external_world.regional_weather.export_state().generation_anchor==-1,"Raw fixture composition stays scripted")
	check(_event_install(world,"WX-WEST",start) and _event_install(world,"WX-EAST",start),"Seed actual WXR installation without local route")
	session.advance(float(first_due-start-1))
	check(regional.exposure_reading().plan.is_empty() and not regional.generation_due(station.scenario_seconds()),"No premature autonomous event")
	var before := station.export_state()
	var restored := State.new(null,true,manifest)
	var restore_error := restored.restore_candidate(before)
	check(restore_error.is_empty() and restored.export_state()==before,"Pre-admission generation anchor restores exactly: "+restore_error)
	var forged := before.duplicate(true)
	forged.external_world.regional_weather.generation_anchor=start+1
	check(State.new(null,true,manifest).restore_candidate(forged)=="INVALID EXTERNAL WORLD","Reject forged initial generation anchor")
	session.advance(1.0)
	check(regional.exposure_reading().plan==first_plan and regional.export_state().admitted_at==first_due,"Live station admits exact deterministic plan at deadline")
	check(not station.admit_weather_event(first_plan),"Single-plan bound includes future autonomous event")
	var event_end := WeatherTrajectory.end_at(first_plan)
	var active := station.export_state()
	var active_copy := State.new(null,true,manifest)
	var active_error := active_copy.restore_candidate(active)
	check(active_error.is_empty() and active_copy.export_state()==active,"Future autonomous plan and next anchor restore exactly: "+active_error)
	forged=active.duplicate(true)
	forged.external_world.regional_weather.generation_anchor=event_end-1
	check(State.new(null,true,manifest).restore_candidate(forged)=="INVALID EXTERNAL WORLD","Reject generation anchor inconsistent with committed plan")
	# The nearest entry-side source is always visited, even if dissolved.
	var source := "WX-WEST" if first_plan.direction==1 else "WX-EAST"
	var x := 100000 if first_plan.direction==1 else 900000
	var opportunities := WeatherForecast.opportunities(first_plan,first_due,source,x)
	var early_time: int = opportunities[0].time
	var until := early_time+1
	var delta := until-station.scenario_seconds()
	check(session.set_time_rate(5),"Enable actual session 5x path")
	for step in range(delta):
		session.advance_realtime(0.2)
	check(station.scenario_seconds()==until and _event_stages(world,source)==["EARLY"],"Autonomous early report issues while disconnected through actual 5x advancement")
	check(station.archive.weather_event_payloads().is_empty() and not str(station.network.map_readings()).contains("weather.event/"),"No local forecast or map truth without actual receipt")
	if restore_error.is_empty():
		restored.advance(float(until-(first_due-1)))
		check(restored.export_state()==station.export_state(),"Pre-admission restored bulk and actual 5x continuation agree")
	if active_error.is_empty():
		for step in range(delta):
			active_copy.advance(1.0)
		check(active_copy.export_state()==station.export_state(),"Active plan restore and 1x/5x continuation agree")
	# Check the actual local clearance first. A source may legitimately
	# resume routine reporting before the strip clears the whole region.
	var clearance: int = opportunities[-1].time
	session.advance(float(clearance-station.scenario_seconds()))
	check(_event_stages(world,source)==["LEADING","TRAILING","CLEARANCE"],"Generated event produces bounded complete offline observations at local clearance")
	# Advance across retirement and next admission as a long unattended step.
	session.advance(float(event_end-station.scenario_seconds()))
	check(regional.exposure_reading().plan.is_empty() and regional.export_state().generation_anchor==event_end,"Retirement preserves recurrence anchor, no overlapping plan")
	var second_due := WeatherGenerator.admission_at(1,event_end)
	var second_plan := WeatherGenerator.plan_for(1,event_end)
	var idle := station.export_state()
	var idle_copy := State.new(null,true,manifest)
	var idle_error := idle_copy.restore_candidate(idle)
	check(idle_error.is_empty() and idle_copy.export_state()==idle,"Between-event idle generation anchor restores exactly: "+idle_error)
	session.advance(float(second_due-event_end))
	check(regional.exposure_reading().plan==second_plan and regional.export_state().admitted_at==second_due,"Long advancement admits next event only after retirement and gap")
	if idle_error.is_empty():
		idle_copy.advance(float(second_due-event_end))
		check(idle_copy.export_state()==station.export_state(),"Between-event restore reproduces next plan and all owner state")
	session.free()

	# Explicit scripted admission during an enabled idle period supersedes
	# the initial pending schedule, without creating an overlapping event.
	var scripted := RegionalWeather.new({"MERIDIAN":300000})
	check(scripted.enable_generation(start),"Enable pure owner for scripted override fixture")
	var override := {"id":scripted.next_event_id(),"type":"STORM","start":start,
		"direction":1,"width":200000,"speed":100000,"intensity":100,"hold":{}}
	check(scripted.admit(override,start),"Explicit scenario admission while generator idle")
	var override_end := WeatherTrajectory.end_at(override)
	scripted.advance_to(override_end)
	var override_due := WeatherGenerator.admission_at(1,override_end)
	check(not scripted.generation_due(override_due-1),"Scripted retirement replaces original recurrence anchor")
	scripted.advance_generation(override_due)
	check(scripted.exposure_reading().plan==WeatherGenerator.plan_for(1,override_end),"Autonomous continuation after scripted event remains deterministic")

func _test_weather_cancellation() -> void:
	var manifest := _manifest({"WX-01":_node("WEATHER", 384.0,0,false)}, {}, {})
	var world := Infrastructure.new(Catalogue.new(true),null,manifest)
	var start := State.SCENARIO_START_SECONDS
	check(world.regional_weather.enable_generation(start) and _event_install(world,"WX-01",start),"Enable recurrence and actual WXR source")
	check(world.trigger_weather_for_debug(start),"Admit full debug traversal")
	var plan: Dictionary = world.regional_weather.exposure_reading().plan
	var rows := WeatherForecast.opportunities(plan,start,"WX-01",100000)
	for row in rows.slice(0,2):
		world.advance_regional_weather(row.time)
	var now: int = rows[1].time
	var retained: Dictionary = world.weather_event_outbox()
	var early: Dictionary = retained["WX-01"][0]
	check(world.regional_weather.is_exposed("WX-01") and world.pin_weather_attempt("WX-01",early),"Pin issued early report during actual local exposure")
	check(world.cancel_weather_for_debug(now),"Cancel active actual exposure")
	check(world.regional_weather.exposure_reading()=={"plan":{},"exposed":{},"next_due":-1} and world.weather_event_outbox()==retained and world.weather_attempt_payload()==early,"Cancellation clears geometry but preserves issued evidence and immutable pin")
	var snapshot := world.export_state()
	var restored := Infrastructure.new(Catalogue.new(true),null,manifest)
	check(restored.restore_state(snapshot,now,now-start) and restored.export_state()==snapshot,"Cancelled event provenance and active pin restore exactly")
	var bad := snapshot.duplicate(true)
	bad.weather_attempt_issue.cancelled_at=-1
	check(not Infrastructure.new(Catalogue.new(true),null,manifest).restore_state(bad,now,now-start),"Reject cancellation inconsistent with retained pin provenance")
	bad=snapshot.duplicate(true)
	bad.weather_event_reports["WX-01"][0].cancelled_at=now+1
	check(not Infrastructure.new(Catalogue.new(true),null,manifest).restore_state(bad,now,now-start),"Reject future cancellation provenance")
	var request := {"kind":"WEATHER","target":"WX-01","content":early.id,"size":512,"offset":0}
	check(world.remote_service_reply(request,now).get("data",{})==early and world.finish_weather_attempt("WX-01",early.id,true),"Cancelled event pin delivers original evidence, not synthetic clearance")
	var due := WeatherGenerator.admission_at(1,now)
	check(world.regional_weather.export_state().generation_anchor==now and not world.regional_weather.generation_due(due-1),"Cancellation restarts normal recurrence gap at actual cancellation")
	world.advance_regional_weather(int(rows[-1].time))
	check(world.weather_event_outbox()==retained,"No fabricated trailing or clearance observation after cancellation")
	world.advance_regional_weather(due)
	check(world.regional_weather.exposure_reading().plan==WeatherGenerator.plan_for(1,now),"Autonomous recurrence survives debug cancellation")
