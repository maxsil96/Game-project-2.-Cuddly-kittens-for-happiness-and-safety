extends RefCounted
## Shared deterministic starting conditions for developer captures and headless tests.
const Session = preload("res://simulation/station_session.gd")
const CASES := ["nominal", "active", "distress"]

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
		_accept(session.satellite_data_command("download", "SAT-02"), errors)
		_accept(session.hf_command("query"), errors)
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

static func _accept(result: Dictionary, errors: Array[String]) -> void:
	if not bool(result.get("accepted", false)):
		errors.append(str(result.get("message", "COMMAND REJECTED")))
