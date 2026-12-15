extends SceneTree
## Matched headless probe: copy this exact file into both tested revisions.
## Setup is outside the measurement. No runtime switches or save migration.
const State = preload("res://simulation/station_state.gd")
const Session = preload("res://simulation/station_session.gd")
const Infrastructure = preload("res://simulation/communications/external_infrastructure.gd")
const Profiler = preload("res://simulation/debug/simulation_profiler.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> bool:
	if not condition:
		failures += 1
		push_error("TRANSPORT BENCH: " + message)
	return condition

func _arg(name: String, fallback: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--" + name + "="):
			return arg.trim_prefix("--" + name + "=")
	return fallback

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


func _synthetic(size: int) -> State:
	var manifest := _scale_manifest(size)
	manifest.actual.local_links["GROUND:VHF:MERIDIAN:SYN-000"] = {"target":"SYN-000","band":"VHF","rate":2048,"latency":1}
	manifest.initial_known.local_links = manifest.actual.local_links.duplicate(true)
	var station := State.new(null,true,manifest)
	var now := station.scenario_seconds()
	var config = station.network.configuration
	for edge in manifest.initial_known.edges:
		var request: Dictionary = config.request_change(edge,"ENABLED")
		if not check(not request.is_empty(),"Synthetic configuration intent"):
			return null
		var ack: Dictionary = station.external_world.receive_connection_request(config.dispatch(edge,now),now)
		if not check(config.receive_ack(ack,now),"Synthetic configuration ACK"):
			return null
	station.refresh_communications_power()
	if not check(station.hf_link.configure_rack("NET-01") and station.vhf_link.configure_rack("NET-02"),"Synthetic racks"):
		return null
	station.refresh_communications_power()
	if not check(station.hf_link.request_connect() and station.vhf_link.request_connect(),"Synthetic acquire"):
		return null
	station.refresh_communications_power()
	station.advance(3.0)
	if not check(station.hf_link.is_linked() and station.vhf_link.is_linked(),"Synthetic native links"):
		return null
	if not check(station.reconstructed_network_candidates().has("SYN-%03d" % (size-1)),"Synthetic far endpoint candidate"):
		return null
	station.advance(30.0)
	return station

func _commissioned(manifest: Dictionary) -> Session:
	var session := Session.new(null,false,manifest)
	var station := session.state
	station.environment.set_conditions(5.0,0.0)
	var initial := station.scenario_seconds()
	var known := station.external_world.known_directory(station.known_orbits)
	var choice := {}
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
	if not check(not choice.is_empty(),"Commissioned sustained contact"):
		session.free()
		return null
	if station.vhf_link.readings().channel != "DAT-01" and not check(session.terrestrial_command("VHF-01","channel","DAT-01").accepted,"Commissioned repository access"):
		session.free()
		return null
	if not check(session.terrestrial_command("VHF-01","rack","NET-01").accepted and session.terrestrial_command("VHF-01","connect").accepted,"Commissioned terrestrial acquisition") or not check(session.satellite_command("target","SAT-02",choice.sat).accepted and session.satellite_command("track","SAT-02").accepted and session.satellite_data_command("rack","SAT-02","NET-02").accepted,"Commissioned dish setup"):
		session.free()
		return null
	session.advance(3.0)
	var ground := station.preview_network_chain("VHF-01",["DAT-01","RLY-26","RLY-27"],["GROUND:VHF:DAT-01:RLY-26","GROUND:HF:RLY-26:RLY-27"])
	if not check(session.network_chain_submit(ground).accepted,"Commissioned ground chain"):
		session.free()
		return null
	session.advance(float(choice.offset)-3.0)
	if not check(session.satellite_data_command("connect","SAT-02").accepted,"Commissioned registration"):
		session.free()
		return null
	session.advance(4.0)
	var orbit := station.preview_network_chain("SAT-02",[choice.sat,choice.site],[choice.edge])
	if not check(session.network_chain_submit(orbit).accepted,"Commissioned orbital chain"):
		session.free()
		return null
	# Fixed absolute sample start, not a timing-dependent wait-until-ready.
	session.advance(45.0)
	if not check(station.network.remote_node_reading("RLY-27").node.status == "REACHABLE" and station.network.remote_node_reading(choice.site).node.status == "REACHABLE","Both commissioned routes verified at fixed sample start"):
		session.free()
		return null
	print("TRANSPORT_FIXTURE ",choice.sat," > ",choice.site," start=",station.scenario_seconds())
	return session

func _fingerprint(value: Dictionary) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(var_to_bytes(value))
	return context.finish().hex_encode()

func _measure(label: String, state: State, seconds: int, instrumented: bool) -> void:
	var initial := state.export_state()
	var initial_network: Dictionary = state.network.export_state()
	var start_second := state.scenario_seconds()
	var capture: Profiler = Profiler.new() if instrumented else null
	state.set_profiler(capture)
	var start := Time.get_ticks_usec()
	state.advance(float(seconds))
	var wall_us := Time.get_ticks_usec()-start
	state.set_profiler(null)
	var final_network: Dictionary = state.network.export_state()
	check(state.scenario_seconds() == start_second+seconds,label+" exact elapsed")
	var final_state := state.export_state()
	# Per-revision state fingerprints compare plain/profile repeats, not
	# different transport policies (their evidence histories differ).
	var record := {"case":label,"seconds":seconds,"profiled":instrumented,
		"start_second":start_second,"wall_us":wall_us,
		"exchanges_started":int(final_network._sequence)-int(initial_network._sequence),
		"initial_fingerprint":_fingerprint(initial),
		"final_fingerprint":_fingerprint(final_state)}
	if capture != null:
		record["profile"] = capture.report()
	print("TRANSPORT_BENCH ",JSON.stringify(record))

func _run() -> void:
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://simulation/communications/authored_network.json"))
	if not check(manifest is Dictionary,"Read committed authored manifest"):
		quit(1)
		return
	var seconds := clampi(int(_arg("seconds","120")),30,600)
	var instrumented := _arg("profile","0") == "1"
	var idle := State.new(null,true,manifest)
	idle.advance(30.0)
	_measure("authored-idle",idle,seconds,instrumented)
	var session := _commissioned(manifest)
	if session != null:
		_measure("commissioned-ground-orbit",session.state,seconds,instrumented)
		session.free()
	for size in [25,50]:
		var station := _synthetic(size)
		if station != null:
			_measure("synthetic-loaded-%d" % size,station,seconds,instrumented)
	print("TRANSPORT_BENCH_RESULT failures=",failures)
	quit(0 if failures == 0 else 1)
