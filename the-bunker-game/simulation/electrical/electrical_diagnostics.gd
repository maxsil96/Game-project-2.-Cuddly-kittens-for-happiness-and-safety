extends RefCounted
## Pure assessment and bounded history of observed electrical transitions.
const Config = preload("res://simulation/electrical/electrical_config.gd")
const PV01_CONTACT_TARGET := "PV-01/DC-ISOLATOR"
const Alerts = preload("res://simulation/station_alerts.gd")
const RESERVE_HYSTERESIS := 0.05
const EPS := 0.000001
const HISTORY_LIMIT := 128
const LOW := 0.25
const CRITICAL := 0.10
var _previous: Dictionary = {}
var _events: Array[Dictionary] = []
var _sequence := 0
var _active_alerts: Array[Dictionary] = []
var _reserve_active: Dictionary = {}

static func _band(fraction: float) -> String:
	if fraction <= EPS:
		return "EMPTY"
	if fraction <= CRITICAL:
		return "CRITICAL"
	if fraction <= LOW:
		return "LOW"
	return "NORMAL"

static func equipment_condition(unit: Dictionary, shared: float = 1.0) -> String:
	if unit.health <= EPS or shared <= EPS:
		return "FAULT"
	if unit.health < 1.0 - EPS or shared < 1.0 - EPS:
		return "DEGRADED"
	return "HEALTHY"

static func severity_for(value: String) -> int:
	return 2 if value in ["FAULT", "EMPTY", "CRITICAL", "OUTAGE", "INSUFFICIENT", "WELD REPORTED", "POSITION MISMATCH"] else (1 if value in ["DEGRADED", "LOW", "REDUCED", "PARTIAL", "ABORTED", "DEFICIT", "TIMEOUT"] else 0)

static func generator_operation(unit: Dictionary) -> String:
	return "STARTING" if unit.startup_remaining > 0 else ("RUNNING" if unit.running else ("ABORTED" if unit.startup_result.begins_with("ABORTED") else "STOPPED"))

static func operation_glyph(operation: String) -> String:
	match operation:
		"RUNNING", "PRODUCING":
			return ">"
		"STARTING":
			return "~"
		"ABORTED":
			return "!"
	return "-"

static func glyph(severity: int) -> String:
	return "X" if severity >= 2 else ("!" if severity == 1 else "+")

static func _axis(value: String, detail: String) -> Dictionary:
	return {"state": value, "severity": severity_for(value), "detail": detail}

static func _finding(target: String, code: String, caption: String, severity: int) -> Dictionary:
	return {"id": target + "/" + code, "target": target, "caption": caption, "severity": severity}

static func summarize(r: Dictionary) -> Dictionary:
	return _assessment(r, true)

# One assessment policy for instruments and observations. The latter needs
# states and alert-relevant findings, not formatted detail or unused totals.
static func _assessment(r: Dictionary, detailed: bool) -> Dictionary:
	var findings: Array[Dictionary] = []
	var service := "IDLE" if r.demand_kw <= EPS else ("SERVED" if r.unserved_kw <= EPS else ("OUTAGE" if r.served_kw <= EPS else "PARTIAL"))
	var faulty := 0
	var degraded := 0
	var alternate := 0
	var local_by_id := {}
	for local in r.local_auxiliary:
		local_by_id[local.id] = local
	for unit in r.generators:
		var condition := equipment_condition(unit, r.geothermal_factor if unit.kind == "geothermal" else 1.0)
		faulty += int(condition == "FAULT")
		degraded += int(condition == "DEGRADED")
		if condition != "HEALTHY":
			findings.append(_finding(unit.id, "CONDITION", condition, severity_for(condition)))
		# Individually available candidates, not a guarantee of simultaneous starts.
		if condition == "FAULT" or unit.output_limit_kw <= EPS or (unit.kind == "diesel" and r.fuel_l <= EPS):
			continue
		if unit.running and not unit.connected:
			alternate += 1
		elif not unit.running and unit.startup_remaining == 0:
			var local: Dictionary = local_by_id[unit.startup_supply]
			var kw := Config.GEO_START_KW if unit.kind == "geothermal" else Config.DIESEL_START_KW
			var need: float = kw * unit.startup_total / 3600.0 / local.efficiency
			var busy := false
			for other in r.generators:
				if other.kind == unit.kind and other.startup_remaining > 0:
					busy = true
			if not busy and local.stored_kwh + EPS >= need and local.max_output_kw >= kw:
				alternate += 1
	for panel in r.panels:
		var condition := equipment_condition(panel)
		faulty += int(condition == "FAULT")
		degraded += int(condition == "DEGRADED")
		if condition != "HEALTHY":
			if detailed:
				findings.append(_finding(panel.id, "CONDITION", condition, severity_for(condition)))
		# Position feedback and received diagnosis are independent of panel health.
		if panel.id == "PV-01":
			var mismatch: bool = panel.get("position_mismatch", false)
			if mismatch or panel.get("service_condition", "") == "WELD REPORTED":
				faulty += 1
				findings.append(_finding(PV01_CONTACT_TARGET, "CONTACT_FAULT", "POSITION MISMATCH" if mismatch else "WELD REPORTED", 2))
	var tie_condition: String = r.tie.get("service_condition", "NOT ASSESSED")
	var tie_mismatch: bool = r.tie.get("position_mismatch", false)
	if tie_condition == "WELD REPORTED" or tie_mismatch:
		faulty += 1
		findings.append(_finding("BT-01", "CONTACT_FAULT", "POSITION MISMATCH" if tie_mismatch else "WELD REPORTED", 2))
	var condition := "FAULT" if faulty > 0 else ("DEGRADED" if degraded > 0 else "HEALTHY")
	var demand := {"A": 0.0, "B": 0.0}
	var connected_deficit := 0.0
	for feeder in r.feeders:
		if feeder.connected:
			demand[feeder.bus] += feeder.demand_kw
			connected_deficit += float(feeder.unserved_kw)
		if feeder.unserved_kw > EPS:
			if detailed:
				findings.append(_finding(feeder.id, "SUPPLY", "SUPPLY DEFICIT" if feeder.connected else "DEMAND ISOLATED", 2 if feeder.connected else 1))
	var gen_a: float = r.buses.A.available_generation_kw
	var gen_b: float = r.buses.B.available_generation_kw
	var tie: float = r.tie.capacity_kw if r.tie.closed else 0.0
	# Generation-only lower bound; no storage, chargers or feeder constraints.
	var shortfall := maxf(0.0, maxf(demand.A + demand.B - gen_a - gen_b,
		maxf(demand.A - gen_a - tie, demand.B - gen_b - tie)))
	var usable := {"A": 0.0, "B": 0.0}
	var isolated := {"A": 0.0, "B": 0.0}
	var low_main := 0
	for bank in r.banks:
		if bank.usable_kwh / bank.capacity_kwh <= LOW or bank.discharge_limit_kw <= EPS:
			low_main += 1
			if detailed:
				findings.append(_finding(bank.id, "RESERVE", "EXPORT INHIBITED" if bank.discharge_limit_kw <= EPS else "USABLE RESERVE LOW", 1))
		if not detailed or bank.discharge_limit_kw <= EPS:
			continue
		if bank.connected:
			usable[bank.bus] += bank.usable_kwh
		else:
			isolated[bank.bus] += bank.usable_kwh
	var low_local := 0
	for local in r.local_auxiliary:
		low_local += int(local.soc <= LOW)
		if local.soc <= LOW and local.id != "AUX-CTRL":
			if detailed:
				findings.append(_finding(local.id, "RESERVE", "RESERVE " + _band(local.soc), severity_for(_band(local.soc))))
		elif local.id == "AUX-CTRL" and local.soc > CRITICAL and local.soc <= LOW and r.control_powered:
			if detailed:
				findings.append(_finding(local.id, "RESERVE", "RESERVE LOW", 1))
	var ctrl: Dictionary = local_by_id["AUX-CTRL"]
	var issues: Array[String] = []
	var has_issue := false
	var critical := false
	if not r.control_powered or ctrl.soc <= CRITICAL:
		has_issue = true
		if detailed:
			issues.append("CONTROL RESERVE CRITICAL")
		if detailed:
			findings.append(_finding("AUX-CTRL", "RESERVE", "CONTROL SUPPLY INSUFFICIENT" if not r.control_powered else "RESERVE CRITICAL", 2))
		critical = true
	if connected_deficit > EPS:
		has_issue = true
		if detailed:
			issues.append("CONNECTED LOAD UNSERVED")
		critical = true
	elif r.auxiliary.normal_deficit_kw > EPS:
		has_issue = true
		if detailed:
			issues.append("NORMAL SUPPLY INSUFFICIENT")
		findings.append(_finding("AUX-01", "NORMAL_SUPPLY", "NORMAL SUPPLY INSUFFICIENT", 2))
		critical = true
	if shortfall > EPS:
		has_issue = true
		if detailed:
			issues.append("GENERATION SHORTFALL")
		if detailed:
			findings.append(_finding("POWER", "GENERATION", "GENERATION SHORTFALL", 1))
	if low_main > 0:
		has_issue = true
		if detailed:
			issues.append("%d MAIN RESERVE LIMITED" % low_main)
	if low_local > 0:
		has_issue = true
		if detailed:
			issues.append("%d LOCAL RESERVE LOW" % low_local)
	if r.auxiliary.soc <= LOW or r.auxiliary.mode != "AUTO" or not (r.auxiliary.outputs.A or r.auxiliary.outputs.B):
		has_issue = true
		if detailed:
			issues.append("AUTO BUFFER NOT READY")
		if detailed:
			findings.append(_finding("AUX-01", "READINESS", "AUTO BUFFER NOT READY", 1))
	if r.fuel_l / r.fuel_capacity_l <= LOW:
		has_issue = true
		if detailed:
			issues.append("DIESEL FUEL LOW")
		if detailed:
			findings.append(_finding("DG-01", "FUEL", "FUEL LOW", 1))
	if alternate == 0:
		has_issue = true
		if detailed:
			issues.append("NO READY ALTERNATE")
		if detailed:
			findings.append(_finding("POWER", "ALTERNATE", "NO READY ALTERNATE", 1))
	findings.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.severity > b.severity if a.severity != b.severity else String(a.id) < String(b.id))
	var resilience := "CRITICAL" if critical else ("REDUCED" if has_issue else "NOMINAL")
	if not detailed:
		return {"service": {"state": service}, "condition": {"state": condition},
			"resilience": {"state": resilience}, "findings": findings,
			"connected_deficit_kw": connected_deficit, "control_soc": ctrl.soc}
	return {"service": _axis(service, "%.1f / %.1f kW delivered" % [r.served_kw, r.demand_kw]),
		"condition": _axis(condition, "%d faulty / %d degraded machines" % [faulty, degraded]),
		"resilience": _axis(resilience,
			" / ".join(issues) if not issues.is_empty() else "Normal supply and reserves available"),
		"issues": issues, "findings": findings, "generation_shortfall_kw": shortfall, "connected_deficit_kw": connected_deficit,
		"usable_kwh": usable, "isolated_kwh": isolated, "alternate_count": alternate,
		"control_soc": ctrl.soc, "buffer_soc": r.auxiliary.soc, "fuel_pct": r.fuel_l / r.fuel_capacity_l * 100.0}

func _record(records: Dictionary, target: String, channel: String, value: String) -> void:
	records[target + "/" + channel] = {"target": target, "channel": channel, "value": value, "severity": severity_for(value)}

func _observations(r: Dictionary, report: Dictionary) -> Dictionary:
	var records := {}
	for axis in ["service", "condition", "resilience"]:
		_record(records, "POWER", axis.to_upper(), report[axis].state)
	for unit in r.generators:
		_record(records, unit.id, "CONDITION", equipment_condition(unit, r.geothermal_factor if unit.kind == "geothermal" else 1.0))
		_record(records, unit.id, "OPERATION", generator_operation(unit))
		_record(records, unit.id, "CONTACT", "CLOSED" if unit.connected else "OPEN")
	for panel in r.panels:
		_record(records, panel.id, "CONDITION", equipment_condition(panel))
		_record(records, panel.id, "CONTACT", "CLOSED" if panel.connected else "OPEN")
		if panel.id == "PV-01":
			_record(records, PV01_CONTACT_TARGET, "POSITION FEEDBACK", "POSITION MISMATCH" if panel.get("position_mismatch", false) else "MATCH")
			_record(records, PV01_CONTACT_TARGET, "INSPECTION", panel.get("service_condition", "NOT ASSESSED"))
	for bank in r.banks:
		_record(records, bank.id, "CONTACT", "CLOSED" if bank.connected else "OPEN")
		_record(records, bank.id, "RESERVE", _band(bank.usable_kwh / bank.capacity_kwh))
		_record(records, bank.id, "FLOW", bank.status)
	for local in r.local_auxiliary:
		_record(records, local.id, "RESERVE", _band(local.soc))
		_record(records, local.id, "ROUTE", local.route)
	_record(records, "AUX-01", "RESERVE", _band(r.auxiliary.soc))
	_record(records, "AUX-01", "MODE", r.auxiliary.mode)
	_record(records, "AUX-01", "OUTPUT", "ACTIVE" if r.auxiliary.output_kw.A + r.auxiliary.output_kw.B + r.auxiliary.recovery_kw > EPS else ("TIMEOUT" if r.auxiliary.status == "TIMEOUT" else "IDLE"))
	_record(records, "AUX-CTRL", "SUPPLY", "POWERED" if r.control_powered else "INSUFFICIENT")
	_record(records, "DG-01", "FUEL", _band(r.fuel_l / r.fuel_capacity_l))
	_record(records, "BT-01", "CONTACT", "CLOSED" if r.tie.closed else "OPEN")
	_record(records, "BT-01", "POSITION FEEDBACK", "POSITION MISMATCH" if r.tie.get("position_mismatch", false) else "MATCH")
	_record(records, "BT-01", "INSPECTION", r.tie.get("service_condition", "NOT ASSESSED"))
	for bus in ["A", "B"]:
		_record(records, "BUS-" + bus, "SUPPLY", "LIVE" if r.buses[bus].energized else "DEAD")
	for feeder in r.feeders:
		var value := "OPEN" if not feeder.connected else ("DEFICIT" if feeder.unserved_kw > EPS else ("LIVE" if r.buses[feeder.bus].energized else "DEAD"))
		_record(records, feeder.id, "SUPPLY", value)
		_record(records, feeder.id, "BUS", feeder.bus)
	return records

# Detailed assessment remains available as a comparison path for regressions.
func observe(r: Dictionary, scenario_seconds: int, detailed: bool = false) -> void:
	# Use the same assessment for history and the electrical alert policy.
	var report := _assessment(r, detailed)
	_record_history(r, report, scenario_seconds)
	_active_alerts = _assess_alerts(r, report)

# Scenario inputs can be recorded before stepping. Alerts observe only the
# coherent published supply, so this sample leaves reserve hysteresis alone.
func observe_history(r: Dictionary, scenario_seconds: int, detailed: bool = false) -> void:
	_record_history(r, _assessment(r, detailed), scenario_seconds)

func _record_history(r: Dictionary, report: Dictionary, scenario_seconds: int) -> void:
	var next := _observations(r, report)
	# Initial snapshot is not an invented history.
	if not _previous.is_empty():
		for key in next:
			var item: Dictionary = next[key]
			if _previous.has(key) and _previous[key].value != item.value:
				_sequence += 1
				var event := item.duplicate()
				event["previous"] = _previous[key].value
				event["scenario_seconds"] = scenario_seconds
				event["sequence"] = _sequence
				_events.append(event)
		while _events.size() > HISTORY_LIMIT:
			_events.pop_front()
	_previous = next

func history() -> Array[Dictionary]:
	return _events.duplicate(true)

static func _alert(id: String, target: String, severity: int, caption: String, description: String, instrument: String, equipment: String) -> Dictionary:
	return {"id": id, "equipment_id": target, "severity": severity, "caption": caption,
		"description": description, "destination": {"system": "electrical", "instrument": instrument, "equipment": equipment}}

func alert_conditions() -> Array[Dictionary]:
	return _active_alerts.duplicate(true)

# Domain policy, separate from the pure assessment and its event history.
# Hysteresis is alert-specific; the local findings retain their existing bands.
func _assess_alerts(r: Dictionary, report: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var normal_deficit := false
	for finding in report.findings:
		var target: String = finding.target
		var code: String = finding.id
		if code == "AUX-01/NORMAL_SUPPLY":
			normal_deficit = true
		elif code in ["BT-01/CONTACT_FAULT", PV01_CONTACT_TARGET + "/CONTACT_FAULT"]:
			# One alert per installed contact; historical diagnosis is not live truth.
			var contact: Dictionary = r.tie if target == "BT-01" else {}
			if target == PV01_CONTACT_TARGET:
				for panel in r.panels:
					if panel.id == "PV-01":
						contact = panel
						break
			var diagnosed: bool = contact.get("service_condition", "") == "WELD REPORTED"
			var mismatch: bool = contact.get("position_mismatch", false)
			var label := "BT-01" if target == "BT-01" else "PV-01 DC"
			var caption := label + (" POSITION MISMATCH" if mismatch else " WELD REPORTED")
			var description := "Received physical inspection reports a welded contact. The diagnosis remains unresolved." if diagnosed else "The reported contact position differs from the accepted command. Physical cause is not established by position feedback."
			if mismatch and diagnosed:
				description += " Commanded and reported positions differ."
			result.append(_alert(code, target, Alerts.Severity.CAUTION, caption, description, "maintenance", target))
		elif code.ends_with("/CONDITION") and (target.begins_with("GT-") or target.begins_with("DG-")):
			var instrument := "geo" if target.begins_with("GT-") else "diesel"
			result.append(_alert(code, target, Alerts.Severity.CAUTION, target + " " + String(finding.caption),
				"Generator condition reported by electrical diagnostics: " + String(finding.caption) + ".", instrument, target))
	# One service warning, not a second warning for each affected feeder.
	if float(report.connected_deficit_kw) > EPS:
		result.append(_alert("POWER/SUPPLY", "POWER", Alerts.Severity.WARNING, "POWER DEFICIT",
			"Connected station load is not fully served. Inspect electrical diagnostics for affected feeders.", "diagnostics", ""))
	elif normal_deficit:
		result.append(_alert("POWER/SUPPLY", "POWER", Alerts.Severity.WARNING, "NORMAL SUPPLY DEFICIT",
			"Normal supply is insufficient; auxiliary support is covering or attempting to cover the deficit.", "auxiliary", "AUX-01"))
	for bank in r.banks:
		var id: String = bank.id
		var fraction: float = bank.usable_kwh / bank.capacity_kwh
		var threshold := LOW + RESERVE_HYSTERESIS if _reserve_active.get(id, false) else LOW
		var low := float(bank.discharge_limit_kw) > EPS and fraction <= threshold
		_reserve_active[id] = low
		if low:
			result.append(_alert(id + "/RESERVE", id, Alerts.Severity.CAUTION, id + " USABLE RESERVE LOW",
				"Energy above the configured reserve is low. Inspect storage and power policy; stored charge is not necessarily usable export.", "storage", id))
	var ctrl_soc: float = report.control_soc
	var prior: int = int(_reserve_active.get("AUX-CTRL", 0))
	var critical: bool = not r.control_powered or ctrl_soc <= (CRITICAL + RESERVE_HYSTERESIS if prior == Alerts.Severity.WARNING else CRITICAL)
	var low_ctrl := ctrl_soc <= (LOW + RESERVE_HYSTERESIS if prior != 0 else LOW)
	var severity := Alerts.Severity.WARNING if critical else (Alerts.Severity.CAUTION if low_ctrl else 0)
	_reserve_active["AUX-CTRL"] = severity
	if severity != 0:
		var caption := "AUX-CTRL SUPPLY LOST" if not r.control_powered else ("AUX-CTRL RESERVE CRITICAL" if critical else "AUX-CTRL RESERVE LOW")
		result.append(_alert("AUX-CTRL/RESERVE", "AUX-CTRL", severity, caption,
			"Protected operator control supply or stored reserve is below its operational margin.", "auxiliary", "AUX-CTRL"))
	return result

# Persist the observer independently of the equipment. Neither importing nor
# reading this snapshot creates a new detection or advances hysteresis.
func export_state() -> Dictionary:
	return {"previous": _previous.duplicate(true), "events": _events.duplicate(true),
		"sequence": _sequence, "active_alerts": _active_alerts.duplicate(true),
		"reserve_active": _reserve_active.duplicate(true)}

static func _valid_observation(item: Variant, key: String, expected: Dictionary) -> bool:
	if not item is Dictionary or not item.get("target") is String or not item.get("channel") is String or not item.get("value") is String:
		return false
	return item.target + "/" + item.channel == key and expected.has(key) and item.get("severity") is int and item.severity == severity_for(item.value)

# Station-level callers supply the already restored electrical forecast and
# the saved scenario clock. No live observer is touched until validation ends.
func restore_state(snapshot: Dictionary, electrical_readings: Dictionary, scenario_seconds: int) -> bool:
	if snapshot.size() != 5 or scenario_seconds < 0:
		return false
	if not snapshot.get("previous") is Dictionary or not snapshot.get("events") is Array or not snapshot.get("sequence") is int or not snapshot.get("active_alerts") is Array or not snapshot.get("reserve_active") is Dictionary:
		return false
	var previous: Dictionary = snapshot.previous
	var events: Array = snapshot.events
	var sequence: int = snapshot.sequence
	var reserve: Dictionary = snapshot.reserve_active
	var active: Array = snapshot.active_alerts
	var report := summarize(electrical_readings)
	var expected := _observations(electrical_readings, report)
	if sequence < 0 or events.size() > HISTORY_LIMIT or events.size() != mini(sequence, HISTORY_LIMIT):
		return false
	# A station save occurs after observation of a coherent forecast.
	if previous != expected:
		return false
	var last_time := -1
	var next_sequence := sequence - events.size() + 1
	for event in events:
		if not event is Dictionary or event.size() != 7:
			return false
		if not event.get("target") is String or not event.get("channel") is String:
			return false
		if not _valid_observation(event, event.target + "/" + event.channel, expected):
			return false
		if not event.get("previous") is String or event.previous == event.value:
			return false
		if not event.get("sequence") is int or event.sequence != next_sequence or not event.get("scenario_seconds") is int:
			return false
		if event.scenario_seconds < last_time or event.scenario_seconds < 0 or event.scenario_seconds > scenario_seconds:
			return false
		last_time = event.scenario_seconds
		next_sequence += 1
	if reserve.size() != 3 or not reserve.get("BAT-A") is bool or not reserve.get("BAT-B") is bool or not reserve.get("AUX-CTRL") is int or reserve["AUX-CTRL"] not in [0, Alerts.Severity.CAUTION, Alerts.Severity.WARNING]:
		return false
	var validator := Alerts.new()
	if not validator.replace_source_conditions("electrical", active, scenario_seconds):
		return false
	# Check consistency with the saved hysteresis latch on a throwaway observer,
	# not by observing the restored live instance.
	var candidate = get_script().new()
	candidate._reserve_active = reserve.duplicate(true)
	if candidate._assess_alerts(electrical_readings, report) != active or candidate._reserve_active != reserve:
		return false
	var restored_events: Array[Dictionary] = []
	for event in events:
		restored_events.append(event.duplicate(true))
	var restored_active: Array[Dictionary] = []
	for condition in active:
		restored_active.append(condition.duplicate(true))
	_previous = previous.duplicate(true)
	_events = restored_events
	_sequence = sequence
	_active_alerts = restored_active
	_reserve_active = reserve.duplicate(true)
	return true
