extends RefCounted
## Shared deterministic starting conditions for developer captures and headless tests.
const Session = preload("res://simulation/station_session.gd")
const RemoteServices = preload("res://simulation/communications/remote_service_records.gd")
const CASES := ["nominal", "active", "remote", "network", "distress"]

static func baseline(case_id: String) -> Dictionary:
	if case_id not in CASES:
		return {"ok": false, "error": "UNKNOWN WORKLOAD"}
	var session := Session.new()
	# Both benchmark paths start from a fixture prepared by the original solver.
	session.state.electrical.force_full_solve_for_test = true
	var errors: Array[String] = []
	# Unattached session: no scene-tree physics advancement.
	if case_id == "active":
		_accept(session.satellite_command("target", "SAT-02", "LEO-010"), errors)
		_accept(session.satellite_command("track", "SAT-02"), errors)
		_accept(session.satellite_data_command("rack", "SAT-02", "NET-01"), errors)
		if session.state.hf_link.readings().channel != "A":
			_accept(session.hf_command("channel", "A"), errors)
		_accept(session.hf_command("rack", "NET-02"), errors)
		_accept(session.hf_command("connect"), errors)
		session.advance(180.0)
		_accept(session.satellite_data_command("connect", "SAT-02"), errors)
		session.advance(4.0)
		if session.state.satellites.data_session("SAT-02").state != "LINKED":
			errors.append("SAT-02 NOT LINKED")
		if not session.state.hf_link.is_linked():
			errors.append("HF NOT LINKED")
		_accept(session.satellite_data_command("upload", "SAT-02"), errors)
		_accept(session.hf_command("query"), errors)
	elif case_id in ["remote", "network"]:
		_prepare_routed(session, case_id, errors)
	elif case_id == "distress":
		# Deliberate scenario inputs, not player commands or changes to the live station.
		var electrical = session.state.electrical
		if not electrical.set_geothermal_factor(0.25):
			errors.append("GEOTHERMAL INPUT REJECTED")
		if not electrical.set_battery_energy("BAT-A", 0.5):
			errors.append("BATTERY INPUT REJECTED")
		session.state.refresh_communications_power()
	session.advance(0.375)
	var snapshot := session.state.export_state()
	session.free()
	if not errors.is_empty():
		return {"ok": false, "error": "; ".join(errors)}
	return {"ok": true, "snapshot": snapshot}

# Use the production scenario, validated commands and real exchanges.
# Preparation is outside the measured interval. No synthetic timing graph,
# preseeded evidence, or alternate simulation algorithm is involved.
static func _prepare_routed(session: Session, case_id: String, errors: Array[String]) -> void:
	var state := session.state
	var start := state.scenario_seconds()
	var network_case := case_id == "network"
	if network_case:
		_accept(session.satellite_command("target", "SAT-02", "LEO-010"), errors)
		_accept(session.satellite_command("track", "SAT-02"), errors)
		_accept(session.satellite_data_command("rack", "SAT-02", "NET-01"), errors)
	if state.hf_link.readings().channel != "A":
		_accept(session.hf_command("channel", "A"), errors)
	_accept(session.hf_command("rack", "NET-02" if network_case else "NET-01"), errors)
	_accept(session.hf_command("connect"), errors)
	if not errors.is_empty():
		return
	session.advance(15.0)
	if not state.hf_link.is_linked():
		errors.append("HF NOT LINKED")
		return
	_accept(session.network_chain_submit(state.preview_network_chain("HF-01", ["RLY-01", "RLY-02", "WX-01"], ["T05", "T03"])), errors)
	if not errors.is_empty():
		return
	for step in range(100):
		session.advance(1.0)
		var reading: Dictionary = state.network.remote_node_reading("WX-01").node
		if reading.status == "REACHABLE" and reading.path.get("edges", []) == ["T05", "T03"]:
			break
	var weather: Dictionary = state.network.remote_node_reading("WX-01").node
	if weather.status != "REACHABLE" or weather.path.get("edges", []) != ["T05", "T03"]:
		errors.append("VERIFIED HF WEATHER ROUTE NOT ESTABLISHED")
		return
	if network_case:
		_prepare_orbital_route(session, start, errors)
	else:
		_prepare_remote_download(session, errors)

static func _prepare_remote_download(session: Session, errors: Array[String]) -> void:
	var state := session.state
	for action in ["discover", "index"]:
		var result := session.remote_command(action, "WX-01")
		_accept(result, errors)
		if not errors.is_empty():
			return
		for step in range(60):
			session.advance(1.0)
			if not state.network.remote_services.jobs.has(result.job_id):
				break
		if state.network.remote_services.jobs.has(result.job_id) or not state.network.remote_services.observations.get("WX-01", {}).has(action.to_upper()):
			errors.append("REMOTE %s NOT RECEIVED" % action.to_upper())
			return
	var content: String = RemoteServices.DOCUMENT_ID
	var download := session.remote_command("download", "WX-01", content)
	_accept(download, errors)
	if not errors.is_empty():
		return
	for step in range(60):
		session.advance(1.0)
		var job: Dictionary = state.network.remote_services.jobs.get(download.job_id, {})
		if job.get("state") == "ACTIVE" and job.get("received", 0) > 0:
			if not state.archive.contains(content):
				return
			break
	errors.append("REMOTE DOWNLOAD NOT ACTIVELY RECEIVING")

static func _prepare_orbital_route(session: Session, start: int, errors: Array[String]) -> void:
	var state := session.state
	# Existing production acquisition fixture uses this target and opening.
	var wait := maxi(0, start + 180 - state.scenario_seconds())
	session.advance(float(wait))
	_accept(session.satellite_data_command("connect", "SAT-02"), errors)
	if not errors.is_empty():
		return
	session.advance(4.0)
	if state.satellites.data_session("SAT-02").state != "LINKED":
		errors.append("SAT-02 NOT LINKED")
		return
	# S10W has a later terrestrial contact than local AOS. Use observed
	# command eligibility and wait for an available control-plane slot.
	var submitted := false
	for step in range(180):
		var preview := state.preview_network_chain("SAT-02", ["LEO-010", "WX-01"], ["S10W"])
		if not preview.is_empty() and state.network_chain_rejection(preview).is_empty():
			_accept(session.network_chain_submit(preview), errors)
			submitted = errors.is_empty()
			break
		session.advance(1.0)
	if not submitted:
		errors.append("SATELLITE BRIDGE NOT SUBMITTED")
		return
	for step in range(90):
		session.advance(1.0)
		var reading := state.network.readings()
		if not reading.edges["S10W"].configured:
			continue
		var hf_verified := false
		var sat_verified := false
		for evidence in reading.nodes["WX-01"].route_observations:
			if evidence.outcome != "REACHABLE" or not evidence.locally_valid:
				continue
			hf_verified = hf_verified or (evidence.path.uplink == "HF-01" and evidence.path.edges == ["T05", "T03"])
			sat_verified = sat_verified or (evidence.path.uplink == "SAT-02" and evidence.path.edges == ["S10W"])
		if hf_verified and sat_verified:
			return
	errors.append("CONCURRENT VERIFIED HF AND ORBITAL ROUTES NOT ESTABLISHED")

static func _accept(result: Dictionary, errors: Array[String]) -> void:
	if not bool(result.get("accepted", false)):
		errors.append(str(result.get("message", "COMMAND REJECTED")))
