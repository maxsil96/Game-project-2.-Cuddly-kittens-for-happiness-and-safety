extends SceneTree
const Ground = preload("res://simulation/communications/authored_ground_directory.gd")
const Records = preload("res://simulation/communications/network_connection_records.gd")
const State = preload("res://simulation/station_state.gd")
const Session = preload("res://simulation/station_session.gd")
const Radio = preload("res://simulation/communications/hf_link.gd")
const Router = preload("res://simulation/communications/network_router.gd")
const Catalogue = preload("res://simulation/communications/orbital_catalogue.gd")
const Infrastructure = preload("res://simulation/communications/external_infrastructure.gd")
var failures := 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _initialize() -> void:
	var visible := {"kind": "RELAY", "designation": "Aster", "anchor": [1000, 300],
		"hf": true, "vhf": true, "dishes": 0, "forward": true}
	var hidden := visible.duplicate(true)
	hidden.designation = "Hidden"
	hidden.anchor = [1800, 350]
	var actual_nodes := {"RLY-01": visible.duplicate(true), "MIL-01": hidden}
	actual_nodes["RLY-01"]["online"] = true
	actual_nodes["MIL-01"]["online"] = false
	var edge := {"a": "RLY-01", "b": "MIL-01", "band": "HF", "rate": 128, "latency": 1}
	var local := {"target": "RLY-01", "band": "VHF", "rate": 2048, "latency": 1}
	var hf_local := {"target": "RLY-01", "band": "HF", "rate": 128, "latency": 1}
	var hidden_local := {"target": "MIL-01", "band": "HF", "rate": 128, "latency": 1}
	var manifest := {"actual": {"nodes": actual_nodes, "edges": {"HF": edge},
		"local_links": {"VHF": local, "HF": hf_local, "HIDDEN": hidden_local}, "posts": {}},
		"initial_known": {"nodes": {"RLY-01": visible}, "edges": {}, "local_links": {"VHF": local, "HF": hf_local}}}
	var actual := Ground.directory(manifest, false)
	var known := Ground.directory(manifest, true)
	check(actual.nodes.size() == 2 and known.nodes.size() == 1, "Known directory must omit hidden station")
	check(actual.edges.size() == 1 and known.edges.is_empty(), "Hidden incident edge must be omitted")
	check(actual.nodes["RLY-01"].ground_anchor == Vector2(1000, 300), "Exact authored anchor")
	check(not actual.nodes["MIL-01"].has("online"), "Condition separate from topology")
	check(not Ground.initial_conditions(manifest)["MIL-01"].online, "Initial offline condition")
	check(Records.edge_kind(actual, "HF") == "GROUND", "Native ground edge classification")
	check(Infrastructure.remaining_for(actual.edges.HF, null, 0) == -1, "Persistent terrestrial contact")
	check(Ground.local_links(manifest, true).VHF.target == "RLY-01", "Native uplink kept separate")
	# Exercise real owners, not only the pure adapter. No legacy ground nodes
	# or old remote orbit schedules should enter an explicit authored scenario.
	var world := Infrastructure.new(null, null, manifest)
	var router := Router.new(world)
	check(world.directory().nodes.has("MIL-01"), "Actual world retains hidden installation")
	check(not world.receiver_available("MIL-01"), "Initial offline condition gates receiver")
	check(world.set_node_online("MIL-01", true) and world.receiver_available("MIL-01"), "Power recovery does not require repairing receiver")
	check(world.edge_available("HF", 0), "Authored ground link is physically available")
	check(world.ground_upstream("RLY-01"), "Generic ground upstream query")
	check(not router.known_remote_node("MIL-01"), "Router does not import hidden truth")
	check(router.known_remote_node("RLY-01"), "Router consumes authored known directory")
	check(not router.known_remote_node("RLY-02"), "Legacy nodes excluded")
	check(world.directory().edges.has("HF") and not world.directory().edges.has("T02"), "No legacy terrestrial edge")
	check(not world.directory().edges.has("S01W"), "No legacy remote orbital contacts")
	check(world.known_local_links().VHF.target == "RLY-01", "Known direct uplink candidate")
	var detached := world.actual_local_links()
	detached.VHF.target = "MIL-01"
	check(world.actual_local_links().VHF.target == "RLY-01", "Uplink definitions detached")
	router.replace_known_catalogue(Catalogue.new(), 0)
	check(router.known_remote_node("RLY-01") and not router.known_remote_node("MIL-01"), "Catalogue replacement preserves authored ground knowledge")
	var links: Array[Dictionary] = []
	var state := router.export_state()
	check(router.restore_state(state, 0, links), "Router restore uses authored historical directory")
	check(not router.known_remote_node("MIL-01"), "Restore cannot disclose hidden station")
	var hf := Radio.new(world, "HF-01")
	var vhf := Radio.new(world, "VHF-01")
	check(hf.available_channels() == ["RLY-01"] and not hf.configure_channel("MIL-01"), "Only known direct channels are selectable")
	check(vhf.available_channels() == ["RLY-01"], "VHF channel derived from authored compatibility")
	check(hf.configure_rack("NET-01") and vhf.configure_rack("NET-02"), "Independent rack assignments")
	hf.refresh_local(true, true)
	vhf.refresh_local(true, true)
	check(hf.request_connect() and vhf.request_connect(), "Independent sessions acquire")
	for second in range(1, 4):
		hf.advance_interval(second)
		vhf.advance_interval(second)
	check(hf.is_linked() and vhf.is_linked(), "Both native radio sessions linked")
	check(hf.network_uplink().rate == 128 and vhf.network_uplink().rate == 2048, "Provisional band rate separation")
	var descriptors: Array[Dictionary] = [hf.network_binding_descriptor(), vhf.network_binding_descriptor()]
	var bindings := router.connection_bindings(descriptors)
	check(bindings.has("HF-01") and bindings.has("VHF-01"), "Both native bindings recognized")
	check(Records.binding(known, "VHF-01", "MIL-01", "NET-01", "MIL-01").is_empty(), "Hidden binding rejected")
	var radio_links: Array[Dictionary] = [hf.network_uplink(), vhf.network_uplink()]
	router.refresh_local(3, radio_links)
	router.reconcile_connection_bindings(bindings)
	var candidates := router.reconstructed_candidates(bindings)
	check(candidates.has("RLY-01") and candidates["RLY-01"].size() >= 2, "Both terrestrial direct routes need no orbital bridge")
	check(vhf.restore_state(vhf.export_state(), 3), "VHF owner round trip")
	check(hf.restore_state(hf.export_state(), 3), "HF owner round trip")
	check(vhf.request_status(), "VHF status query")
	for second in range(4, 10):
		vhf.advance_interval(second)
	check(vhf.readings().last_report.get("source") == "RLY-01", "VHF delivers source-specific status")
	check(vhf.request_disconnect() and hf.is_linked(), "Dropping VHF leaves HF linked")
	# Full StationState coordination via the ordinary session command boundary.
	var session := Session.new(null, false, manifest)
	var station := session.state
	check(station.vhf_link != null and station.terrestrial_radio("VHF-01") == station.vhf_link, "Authored station selects both radios")
	check(session.hf_command("rack", "NET-01").accepted, "Assign HF processor")
	check(session.terrestrial_command("VHF-01", "rack", "NET-01").accepted, "Configure same rack before reservation")
	check(session.hf_command("connect").accepted, "HF reserves rack on acquisition")
	check(not session.terrestrial_command("VHF-01", "connect").accepted, "VHF cannot share active HF rack")
	check(session.terrestrial_command("VHF-01", "rack", "NET-02").accepted, "Assign second rack to VHF")
	check(session.terrestrial_command("VHF-01", "connect").accepted, "Independent VHF acquisition")
	station.advance(3.0)
	check(station.hf_link.is_linked() and station.vhf_link.is_linked(), "Station steps both radios")
	check(station.network_bindings().has("VHF-01"), "Station publishes VHF binding")
	check(session.terrestrial_command("VHF-01", "query").accepted, "Station admits VHF native query")
	station.advance(1.0)
	check(station.communications_traffic().uplinks["VHF-01"].native_tx > 0, "VHF native bytes recorded")
	check(station.communications_traffic().uplinks["VHF-01"].rack == "NET-02", "VHF traffic has interval-start rack")
	var saved := station.export_state()
	var restored := State.new(null, true, manifest)
	var problem := restored.restore_candidate(saved)
	check(problem.is_empty(), "Full authored station round trip: " + problem)
	check(restored.export_state() == saved, "Exact authored station save shape")
	var altered := manifest.duplicate(true)
	altered.actual.nodes["MIL-01"].anchor = [1810, 350]
	var mismatch := State.new(null, true, altered)
	check(mismatch.restore_candidate(saved) == "INCOMPATIBLE AUTHORED SCENARIO", "Changed layout rejects stale snapshot")
	check(not State.new().restore_candidate(saved).is_empty(), "Legacy scenario rejects authored snapshot")
	check(session.communications_command("stop", "NET-02").accepted, "Stop second rack")
	check(station.vhf_link.readings().state == "LOST" and station.hf_link.is_linked(), "Rack failure affects only associated radio")
	session.free()
	print("Authored ground smoke: %d failure(s)" % failures)
	quit(0 if failures == 0 else 1)
