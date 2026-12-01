extends SceneTree
## Opt-in comparative workload, never a gameplay scenario or a CI gate.
## Run with the pinned Godot build after importing the project:
## godot --headless --path the-bunker-game --script res://tests/network_benchmark.gd
## Each case represents 60 real seconds at 1x or 5x, without sleeping.
## Optional: append -- --skip-broad-5x to omit the two expensive broad 5x cases.
## Append -- --reconstructed-only for four separate configured-planner cases.
## These time candidate batches and validation, NOT integrated transport.
## Soft per-case budget checked between iterations; not a hard timeout inside router calls.
## Inspired by COMMS-003; timings are comparable only on matching builds/hosts/workloads.
## Router cases inject registered uplinks; the full-station case uses actual HF equipment.
const Catalogue = preload("res://simulation/communications/orbital_catalogue.gd")
const Infrastructure = preload("res://simulation/communications/external_infrastructure.gd")
const Router = preload("res://simulation/communications/network_router.gd")
const Session = preload("res://simulation/station_session.gd")
const WALL_SECONDS := 60
const REAL_START := 259200 + 727 # existing HEO-001/X01/LEO-001/S01W regression window
const SYNTHETIC_START := 259200 + 10
const EXPECTED_CASES := 10
const CASE_BUDGET_US := 90_000_000
var failures := 0
var completed_cases := 0

# Stress scale and sparse compatibility, not a proposed orbital baseline.
# 48 LEO, 2 HEO, 4 ground, 75 ground/orbit edges, 8 crosslinks,
# 3 ground edges. Staggered scripted contacts; crosslinks held available.
class ScaleFixture extends RefCounted:
	# Only the reconstructed workload needs physical HEO binding metadata.
	# Keep the original legacy fixture identical for baseline comparison.
	var reconstructed := false

	func _init(use_reconstructed: bool = false) -> void:
		reconstructed = use_reconstructed

	func augment_directory(directory: Dictionary) -> Dictionary:
		var result := directory.duplicate(true)
		for index in range(1, 49):
			var id := "BENCH-LEO-%02d" % index
			result.nodes[id] = {"kind": "ORBITAL", "position": Vector2.ZERO,
				"dishes": 0, "forward": true}
			var start := floori(float(index - 1) / 4.0) * 50
			var windows := [[start, mini(600, start + 80)]]
			var primary := "WX-01" if index % 2 == 1 else "RLY-03"
			result.edges["B%02dA" % index] = {"a": id, "b": primary,
				"rate": 16384, "latency": 1, "windows": windows, "period": 600}
			if index <= 27:
				result.edges["B%02dB" % index] = {"a": id,
					"b": "RLY-03" if primary == "WX-01" else "WX-01",
					"rate": 16384, "latency": 1, "windows": windows, "period": 600}
		for index in range(1, 3):
			var id := "BENCH-HEO-%02d" % index
			result.nodes[id] = {"kind": "ORBITAL", "position": Vector2.ZERO,
				"dishes": 0, "forward": true}
			if reconstructed:
				result.nodes[id]["orbit_class"] = "HEO"
			for peer in range(index, 49, 12):
				result.edges["BX%02d" % peer] = {"a": id, "b": "BENCH-LEO-%02d" % peer,
					"rate": 512, "latency": 1, "windows": []}
		return result

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error("NETWORK BENCHMARK: " + message)

func _stats(samples: Array[int]) -> Dictionary:
	if samples.is_empty():
		return {"n": 0}
	var sorted := samples.duplicate()
	sorted.sort()
	var total := 0
	for sample in sorted:
		total += sample
	return {"n": sorted.size(), "total_us": total,
		"median_us": (float(sorted[floori(float(sorted.size() - 1) * 0.5)]) + float(sorted[floori(float(sorted.size()) * 0.5)])) / 2.0,
		"p95_us": sorted[clampi(ceili(float(sorted.size()) * 0.95) - 1, 0, sorted.size() - 1)],
		"max_us": sorted[-1]}

func _link(id: String, target: String, rate: int, latency: int, remaining: int = -1) -> Dictionary:
	return {"id": id, "target": target, "linked": true, "configured": true,
		"state": "LINKED", "rate": rate, "busy": false, "remaining": remaining, "latency": latency}

func _count_evidence(snapshot: Dictionary) -> int:
	var count := 0
	for node in snapshot.nodes.values():
		count += node.route_observations.size()
	return count

func _count_reports(snapshot: Dictionary) -> int:
	var count := 0
	for node in snapshot.nodes.values():
		if not node.report.is_empty():
			count += 1
	return count

func _router_case(synthetic: bool, broad: bool, speed: int) -> void:
	var case_name := "synthetic_50" if synthetic else "production_22"
	var profile := "broad_legacy_authorization" if broad else "configured_subset"
	print("NETWORK_BENCH_START ", case_name, " ", profile, " speed=", speed)
	var case_begin := Time.get_ticks_usec()
	var fixture: RefCounted = ScaleFixture.new() if synthetic else null
	var known: Catalogue = null if synthetic else Catalogue.new()
	var actual: Catalogue = null if synthetic else Catalogue.new(true)
	var world := Infrastructure.new(actual, fixture)
	var router := Router.new(world, known, fixture)
	var directory := world.directory()
	var start: int = SYNTHETIC_START if synthetic else REAL_START
	var heo := "BENCH-HEO-01" if synthetic else "HEO-001"
	var selected: Array[String] = []
	if synthetic:
		selected.assign(["T01", "T02", "T03", "BX01", "B01A", "BX13", "B13A"])
	else:
		selected.assign(["T01", "T02", "T03", "X01", "S01W", "X02", "S14R"])
	var ids: Array[String] = []
	if broad:
		ids.assign(directory.edges.keys())
	else:
		ids.assign(selected)
	ids.sort()
	check(directory.nodes.size() == (54 if synthetic else 26), "node count")
	check(directory.edges.size() == (86 if synthetic else 37), "edge count")
	# Healthy ground backbone is an explicit workload input, not a change to scenario defaults.
	check(world.set_edge_enabled("T01", true), "enable benchmark T01")
	for id in ids:
		check(router.authorize(id, true), "authorize " + id)
	var links: Array[Dictionary] = [_link("HF-01", "RLY-01", 48, 1),
		_link("SAT-LR", heo, 1024, 2)]
	if not synthetic:
		var initial := known.prediction(known.object_id(heo), start)
		check(initial.get("visible", false), "production HEO local contact at start")
		links[1].remaining = -1 if initial.get("continuous", false) else int(initial.get("seconds_remaining", 0))
		check(world.edge_available("X01", start) and world.edge_available("S01W", start), "production opening crosslink/remote overlap")
	router.refresh_local(start, links)
	check(router.prefer("WX-01", "SAT-LR"), "prefer selected HEO bridge")
	var snapshot := router.readings()
	check(snapshot.nodes["WX-01"].candidate.get("uplink", "") == "SAT-LR", "opening HEO path")
	check(router.request_verify("WX-01"), "queue opening probe")
	var steps: Array[int] = []
	var readings: Array[int] = []
	var contacts: Array[int] = []
	var commands: Array[int] = []
	var peak_pending := 0
	var peak_evidence := 0
	var tx := 0
	var rx := 0
	var query_accepts := 0
	var uplink_totals := {"HF-01": {"tx": 0, "rx": 0}, "SAT-LR": {"tx": 0, "rx": 0}}
	var busy_samples := 0
	var linked_sat_samples := 0
	var begin := Time.get_ticks_usec()
	for elapsed in range(1, WALL_SECONDS * speed + 1):
		if Time.get_ticks_usec() - case_begin >= CASE_BUDGET_US:
			print("NETWORK_BENCH_ABORT ", case_name, " ", profile, " speed=", speed, " completed_simulated_seconds=", elapsed - 1, " reason=soft_time_budget")
			check(false, "router case exceeded soft time budget; partial samples are not a completed case")
			return
		if elapsed > 1 and (elapsed - 1) % 30 == 0:
			print("NETWORK_BENCH_PROGRESS ", case_name, " ", profile, " speed=", speed, " simulated_seconds=", elapsed - 1, "/", WALL_SECONDS * speed)
		var now: int = start + elapsed
		var timer := Time.get_ticks_usec()
		if not synthetic:
			var contact := known.prediction(known.object_id(heo), now)
			var linked := bool(contact.visible)
			links[1].linked = linked
			links[1].state = "LINKED" if linked else "LOST"
			links[1].rate = 1024 if linked else 0
			links[1].remaining = -1 if contact.continuous else int(contact.seconds_remaining)
			contacts.append(Time.get_ticks_usec() - timer)
		if links[1].linked:
			linked_sat_samples += 1
		# Native contention injected at the router boundary, not a simulated native transfer.
		links[1].busy = elapsed % 60 >= 20 and elapsed % 60 < 27
		if links[1].busy:
			busy_samples += 1
		if elapsed % 15 == 0:
			timer = Time.get_ticks_usec()
			for target in ["RLY-01", "WX-01"]:
				if router.request_status(target):
					query_accepts += 1
			commands.append(Time.get_ticks_usec() - timer)
		timer = Time.get_ticks_usec()
		world.advance_interval()
		router.advance_interval(now, links)
		steps.append(Time.get_ticks_usec() - timer)
		var interval := router.interval_bytes()
		for uplink in interval:
			var count: Dictionary = interval[uplink]
			tx += int(count.tx)
			rx += int(count.rx)
			if uplink_totals.has(uplink):
				uplink_totals[uplink].tx += int(count.tx)
				uplink_totals[uplink].rx += int(count.rx)
		timer = Time.get_ticks_usec()
		snapshot = router.readings()
		readings.append(Time.get_ticks_usec() - timer)
		peak_pending = maxi(peak_pending, snapshot.pending.size())
		peak_evidence = maxi(peak_evidence, _count_evidence(snapshot))
	var workload_us := Time.get_ticks_usec() - begin
	if Time.get_ticks_usec() - case_begin >= CASE_BUDGET_US:
		print("NETWORK_BENCH_BUDGET_EXCEEDED ", case_name, " ", profile, " speed=", speed, " after final iteration")
	check(peak_pending == 2, "exercise simultaneous uplinks")
	check(tx > 0 and rx > 0 and query_accepts > 0 and _count_reports(snapshot) > 0, "exercise real exchanges and received reports")
	for uplink in uplink_totals:
		check(uplink_totals[uplink].tx > 0 and uplink_totals[uplink].rx > 0, "both directions on " + uplink)
	check(busy_samples > 0 and linked_sat_samples > 0, "exercise native contention and satellite access")
	print("NETWORK_BENCH ", JSON.stringify({"case": "synthetic_50" if synthetic else "production_22",
		"profile": "broad_legacy_authorization" if broad else "configured_subset",
		"speed": speed, "represented_wall_seconds": WALL_SECONDS,
		"simulated_seconds": WALL_SECONDS * speed, "nodes": directory.nodes.size(),
		"edges": directory.edges.size(), "authorized_edges": ids.size(), "start": start,
		"workload_elapsed_us": workload_us, "world_router_step": _stats(steps),
		"router_reading": _stats(readings), "local_heo_prediction": _stats(contacts),
		"query_commands": _stats(commands), "peak_pending": peak_pending,
		"peak_evidence": peak_evidence, "final_evidence": _count_evidence(snapshot),
		"reports": _count_reports(snapshot), "query_accepts": query_accepts,
		"routed_tx": tx, "routed_rx": rx, "uplink_totals": uplink_totals, "busy_samples": busy_samples,
		"satellite_linked_samples": linked_sat_samples}))
	completed_cases += 1

func _station_case(speed: int) -> void:
	print("NETWORK_BENCH_START full_station_hf speed=", speed)
	var case_begin := Time.get_ticks_usec()
	# Production composition, actual equipment and HF session. Orbital/dual-uplink
	# contention is covered separately by the isolated router cases above.
	var session := Session.new()
	var state = session.state
	check(state.external_world.set_edge_enabled("T01", true), "station benchmark backbone")
	check(session.hf_command("channel", "A").accepted, "station HF channel")
	check(session.hf_command("rack", "NET-01").accepted, "station HF rack")
	check(session.hf_command("connect").accepted, "station HF connect")
	session.advance(3.0)
	check(state.hf_link.is_linked(), "station HF registered")
	for id in ["T01", "T02", "T03"]:
		check(session.network_command("authorize", id).accepted, "station permission " + id)
	check(session.set_time_rate(speed), "station speed")
	var frames: Array[int] = []
	var whole: Array[int] = []
	var readings: Array[int] = []
	var predictions: Array[int] = []
	var tx := 0
	var rx := 0
	var start: int = state.elapsed_seconds()
	var previous := start
	var begin := Time.get_ticks_usec()
	for frame in range(WALL_SECONDS * 60):
		if Time.get_ticks_usec() - case_begin >= CASE_BUDGET_US:
			print("NETWORK_BENCH_ABORT full_station_hf speed=", speed, " completed_simulated_seconds=", state.elapsed_seconds() - start, " reason=soft_time_budget")
			check(false, "station case exceeded soft time budget")
			session.free()
			return
		var timer := Time.get_ticks_usec()
		session.advance_realtime(1.0 / 60.0)
		var duration := Time.get_ticks_usec() - timer
		frames.append(duration)
		var elapsed: int = state.elapsed_seconds()
		if elapsed != previous:
			whole.append(duration)
			previous = elapsed
			timer = Time.get_ticks_usec()
			var snapshot: Dictionary = state.network.readings()
			readings.append(Time.get_ticks_usec() - timer)
			timer = Time.get_ticks_usec()
			var forecast: Array[Dictionary] = state.known_orbits.predictions(state.scenario_seconds())
			predictions.append(Time.get_ticks_usec() - timer)
			check(forecast.size() == 22 and snapshot.nodes.size() == 26, "production readings")
			for count in state.network.interval_bytes().values():
				tx += int(count.tx)
				rx += int(count.rx)
	var workload_us := Time.get_ticks_usec() - begin
	check(state.elapsed_seconds() - start == WALL_SECONDS * speed, "station elapsed time")
	check(whole.size() == WALL_SECONDS * speed, "station whole-second publications")
	check(tx > 0 and rx > 0, "station actual routed exchanges")
	print("NETWORK_BENCH ", JSON.stringify({"case": "full_station_hf", "speed": speed,
		"represented_wall_seconds": WALL_SECONDS, "simulated_seconds": state.elapsed_seconds() - start,
		"workload_elapsed_us": workload_us, "physics_callback": _stats(frames),
		"whole_second_callback": _stats(whole), "router_reading": _stats(readings),
		"all_local_predictions": _stats(predictions), "routed_tx": tx, "routed_rx": rx}))
	session.free()
	completed_cases += 1

# Test-only delivered requests and received ACKs seed the already-configured
# topology. This deliberately does not pretend to benchmark timed establishment.
func _reconstructed_case(synthetic: bool, speed: int) -> void:
	var case_name := "reconstructed_50" if synthetic else "reconstructed_22"
	print("NETWORK_BENCH_START ", case_name, " speed=", speed)
	var case_begin := Time.get_ticks_usec()
	var fixture: RefCounted = ScaleFixture.new(true) if synthetic else null
	var known: Catalogue = null if synthetic else Catalogue.new()
	var actual: Catalogue = null if synthetic else Catalogue.new(true)
	var world := Infrastructure.new(actual, fixture)
	var router := Router.new(world, known, fixture)
	var directory := world.directory()
	var start: int = SYNTHETIC_START if synthetic else REAL_START
	var heo := "BENCH-HEO-01" if synthetic else "HEO-001"
	var first_leo := "BENCH-LEO-01" if synthetic else "LEO-001"
	var second_leo := "BENCH-LEO-13" if synthetic else "LEO-014"
	var first_edges := ["BX01", "B01A"] if synthetic else ["X01", "S01W"]
	var second_edges := ["BX13", "B13A"] if synthetic else ["X02", "S14R"]
	var second_target := "WX-01" if synthetic else "RLY-03"
	var ids: Array = ["T01", "T02", "T03"] + first_edges + second_edges
	check(directory.nodes.size() == (54 if synthetic else 26), "reconstructed node count")
	check(directory.edges.size() == (86 if synthetic else 37), "reconstructed edge count")
	check(world.set_edge_enabled("T01", true), "reconstructed healthy ground backbone")
	var local := router.configuration
	for id in ids:
		var request := local.request_change(id, "ENABLED")
		if request.is_empty():
			check(false, "reconstructed queue " + id)
			return
		var ack := world.receive_connection_request(local.dispatch(id, start), start)
		if not local.receive_ack(ack, start):
			check(false, "reconstructed ACK " + id)
			return
	var links: Array[Dictionary] = [_link("HF-01", "RLY-01", 48, 1),
		_link("SAT-LR", heo, 1024, 2)]
	var descriptors: Array[Dictionary] = [
		{"uplink": "HF-01", "target": "RLY-01", "rack": "NET-01", "channel": "A"},
		{"uplink": "SAT-LR", "target": heo, "rack": "NET-02", "transmitter": "SAT-01"}]
	var bindings := router.connection_bindings(descriptors)
	if not synthetic:
		var initial := known.prediction(known.object_id(heo), start)
		links[1].linked = bool(initial.visible)
		links[1].remaining = -1 if initial.continuous else int(initial.seconds_remaining)
	router.refresh_local(start, links)
	var first := router.activate_connection_bridge("SAT-LR", [heo, first_leo, "WX-01"], first_edges, bindings)
	var second := router.activate_connection_bridge("SAT-LR", [heo, second_leo, second_target], second_edges, bindings)
	if first.is_empty() or second.is_empty() or first == second:
		check(false, "activate both explicit reconstructed bridges")
		return
	var opening := router.reconstructed_candidates(bindings)
	var opening_path := false
	for path in opening.get("WX-01", []):
		if path.uplink == "SAT-LR" and path.edges == first_edges:
			opening_path = true
	check(opening_path, "reconstructed opening selected HEO route")
	var cold: Array[int] = []
	var warm: Array[int] = []
	var validation: Array[int] = []
	var refresh: Array[int] = []
	var contacts: Array[int] = []
	var peak_candidates := 0
	var peak_destinations := 0
	var hf_samples := 0
	var sat_samples := 0
	var first_samples := 0
	var second_samples := 0
	var valid_count := 0
	var begin := Time.get_ticks_usec()
	for elapsed in range(1, WALL_SECONDS * speed + 1):
		if Time.get_ticks_usec() - case_begin >= CASE_BUDGET_US:
			print("NETWORK_BENCH_ABORT ", case_name, " speed=", speed, " completed_simulated_seconds=", elapsed - 1, " reason=soft_time_budget")
			check(false, "reconstructed case exceeded soft time budget")
			return
		if elapsed > 1 and (elapsed - 1) % 30 == 0:
			print("NETWORK_BENCH_PROGRESS ", case_name, " speed=", speed, " simulated_seconds=", elapsed - 1, "/", WALL_SECONDS * speed)
		var now := start + elapsed
		var timer := Time.get_ticks_usec()
		if not synthetic:
			var contact := known.prediction(known.object_id(heo), now)
			var linked := bool(contact.visible)
			links[1].linked = linked
			links[1].state = "LINKED" if linked else "LOST"
			links[1].rate = 1024 if linked else 0
			links[1].remaining = -1 if contact.continuous else int(contact.seconds_remaining)
			contacts.append(Time.get_ticks_usec() - timer)
		timer = Time.get_ticks_usec()
		router.refresh_local(now, links)
		refresh.append(Time.get_ticks_usec() - timer)
		timer = Time.get_ticks_usec()
		var routes := router.reconstructed_candidates(bindings)
		cold.append(Time.get_ticks_usec() - timer)
		timer = Time.get_ticks_usec()
		var repeated := router.reconstructed_candidates(bindings)
		warm.append(Time.get_ticks_usec() - timer)
		check(routes == repeated, "same-second reconstructed batch deterministic")
		# Time only eligibility checks here; count coverage separately.
		timer = Time.get_ticks_usec()
		var all_valid := true
		for paths in routes.values():
			for path in paths:
				if not router.reconstructed_path_valid(path, bindings):
					all_valid = false
		validation.append(Time.get_ticks_usec() - timer)
		if not all_valid:
			check(false, "reconstructed batch emitted ineligible candidate")
			return
		var count := 0
		var hf := false
		var sat := false
		var first_seen := false
		var second_seen := false
		for target in routes:
			for path in routes[target]:
				count += 1
				hf = hf or path.uplink == "HF-01"
				sat = sat or path.uplink == "SAT-LR"
				if path.uplink == "SAT-LR":
					first_seen = first_seen or path.edges == first_edges
					second_seen = second_seen or path.edges == second_edges
		valid_count += count
		peak_candidates = maxi(peak_candidates, count)
		peak_destinations = maxi(peak_destinations, routes.size())
		hf_samples += int(hf)
		sat_samples += int(sat)
		first_samples += int(first_seen)
		second_samples += int(second_seen)
	var workload_us := Time.get_ticks_usec() - begin
	check(hf_samples == WALL_SECONDS * speed and sat_samples > 0 and first_samples > 0, "exercise both configured access types and first bridge")
	# The second synthetic remote window opens after 150 seconds.
	if synthetic and speed == 5:
		check(second_samples > 0, "exercise second selected synthetic bridge")
	check(valid_count > 0 and router.export_state()["_pending"].is_empty(), "planner-only workload with no legacy transactions")
	print("NETWORK_BENCH_RECONSTRUCTED ", JSON.stringify({"case": case_name, "speed": speed,
		"represented_wall_seconds": WALL_SECONDS, "simulated_seconds": WALL_SECONDS * speed,
		"nodes": directory.nodes.size(), "edges": directory.edges.size(), "confirmed_edges": ids.size(),
		"active_bridges": 2, "start": start, "workload_elapsed_us": workload_us,
		"cold_candidate_batch": _stats(cold), "same_second_candidate_batch": _stats(warm),
		"all_candidate_validation": _stats(validation), "refresh_local": _stats(refresh),
		"local_heo_prediction": _stats(contacts), "peak_candidates": peak_candidates,
		"peak_destinations": peak_destinations, "validated_candidates": valid_count,
		"hf_samples": hf_samples, "satellite_samples": sat_samples,
		"first_bridge_samples": first_samples, "second_bridge_samples": second_samples}))
	completed_cases += 1

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	for arg in args:
		if arg not in ["--skip-broad-5x", "--reconstructed-only"]:
			push_error("Unknown benchmark option: " + arg)
			quit(1)
			return
	var skip_broad_5x := "--skip-broad-5x" in args
	var reconstructed_only := "--reconstructed-only" in args
	if skip_broad_5x and reconstructed_only:
		push_error("Choose legacy subset or reconstructed-only mode, not both")
		quit(1)
		return
	var expected_cases := 4 if reconstructed_only else (8 if skip_broad_5x else EXPECTED_CASES)
	print("NETWORK_BENCH_ENV ", JSON.stringify({"engine": Engine.get_version_info(),
		"os": OS.get_name(), "processor": OS.get_processor_name(),
		"logical_processors": OS.get_processor_count(), "represented_wall_seconds": WALL_SECONDS}))
	if reconstructed_only:
		for speed in [1, 5]:
			_reconstructed_case(false, speed)
			_reconstructed_case(true, speed)
		check(completed_cases == expected_cases, "missing reconstructed cases: %d/%d" % [completed_cases, expected_cases])
		print("NETWORK_BENCH_RECONSTRUCTED_COMPLETE failures=", failures, " completed=", completed_cases, "/", expected_cases)
		quit(0 if failures == 0 else 1)
		return
	for speed in [1, 5]:
		_router_case(false, false, speed)
		if speed != 5 or not skip_broad_5x:
			_router_case(false, true, speed)
		_router_case(true, false, speed)
		if speed != 5 or not skip_broad_5x:
			_router_case(true, true, speed)
		_station_case(speed)
	# A runtime script error can abort an individual case without calling check().
	# Require every case to finish, independently of explicit assertions.
	check(completed_cases == expected_cases, "missing completed cases: %d/%d" % [completed_cases, expected_cases])
	print("NETWORK_BENCH_COMPLETE failures=", failures, " completed=", completed_cases, "/", expected_cases, " skip_broad_5x=", skip_broad_5x)
	quit(0 if failures == 0 else 1)
