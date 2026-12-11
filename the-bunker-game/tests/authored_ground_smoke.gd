extends SceneTree
const Ground = preload("res://simulation/communications/authored_ground_directory.gd")
const Records = preload("res://simulation/communications/network_connection_records.gd")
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
	var manifest := {"actual": {"nodes": actual_nodes, "edges": {"HF": edge},
		"local_links": {"VHF": local}, "posts": {}},
		"initial_known": {"nodes": {"RLY-01": visible}, "edges": {}, "local_links": {"VHF": local}}}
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
	print("Authored ground smoke: %d failure(s)" % failures)
	quit(0 if failures == 0 else 1)
