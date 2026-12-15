extends RefCounted
## Read-only electrical maintenance projection over existing detached readings.
## Contact IDs distinguish installed connection roles; only real contact
## targets receive the owner-provided external service projection.
static func contact_id(parent: String, role: String) -> String:
	return parent + "/" + role

static func _row(label: String, value: String) -> Array:
	return [label, value]

static func _position(closed: bool) -> String:
	return "CLOSED" if closed else "OPEN"

static func _find(readings: Dictionary, group: String, id: String) -> Dictionary:
	for item in readings.get(group, []):
		if item.id == id:
			return item
	return {}

# Resolve the complete identifier against installed readings and supported
# component roles. This is a presentation identity, not a service catalogue.
static func _resolve(readings: Dictionary, target: String) -> Dictionary:
	if readings.is_empty() or target.is_empty():
		return {}
	var parts := target.split("/", true)
	if parts.size() > 2 or parts[0].is_empty() or (parts.size() == 2 and parts[1].is_empty()):
		return {}
	var parent := parts[0]
	var role := parts[1] if parts.size() == 2 else ""
	var group := ""
	var kind := ""
	var record: Dictionary = {}
	if target == "BT-01":
		record = readings.get("tie", {})
		kind = "tie"
	elif target == "AUX-01":
		record = readings.get("auxiliary", {})
		kind = "auxiliary"
	elif target == "PV-CTRL":
		if readings.has("solar_target") and readings.has("solar_available_kw") and readings.has("solar_output_kw"):
			return {"parent": parent, "kind": "solar_controller", "record": readings}
		return {}
	elif role == "OUTPUT-CONTACT":
		group = "generators"
		kind = "generator_contact"
	elif parent.begins_with("FDR-") and role in ["", "ISOLATOR"]:
		group = "feeders"
		kind = "feeder" if role.is_empty() else "feeder_contact"
	elif parent.begins_with("BAT-") and role in ["", "AC-ISOLATOR"]:
		group = "banks"
		kind = "battery" if role.is_empty() else "battery_contact"
	elif parent.begins_with("PV-") and role in ["", "DC-ISOLATOR"]:
		group = "panels"
		kind = "panel" if role.is_empty() else "panel_contact"
	if not group.is_empty():
		record = _find(readings, group, parent)
	if kind.is_empty() or record.is_empty() or record.get("id", "") != parent:
		return {}
	return {"parent": parent, "kind": kind, "record": record}

# Zone reconstruction only needs identity validation, not formatted telemetry.
static func supports_target(readings: Dictionary, target: String) -> bool:
	return not _resolve(readings, target).is_empty()

static func describe(readings: Dictionary, target: String, service: Dictionary = {}) -> Dictionary:
	var resolved := _resolve(readings, target)
	if resolved.is_empty():
		return {}
	var parent: String = resolved.parent
	var record: Dictionary = resolved.record
	var rows: Array = []
	var name := ""
	match resolved.kind:
		"tie":
			name = "BUS TIE CONTACT"
			rows = [_row("TERMINALS", "A / B"), _row("POSITION", _position(record.closed)), _row("COMMAND", _position(record.get("commanded_closed", record.closed))), _row("TRANSFER", "%+.1f kW" % record.power_kw), _row("RATING", "%.0f kW" % record.capacity_kw)]
			if record.get("position_mismatch", false):
				rows.append(_row("POSITION FEEDBACK", "MISMATCH"))
		"generator_contact":
			name = "GENERATOR OUTPUT CONTACT"
			rows = [_row("GENERATOR", parent), _row("BUS", record.bus), _row("POSITION", _position(record.connected)), _row("OUTPUT", "%.1f kW" % record.output_kw)]
		"feeder_contact":
			name = "FEEDER ISOLATION CONTACT"
			rows = [_row("FEEDER", parent), _row("BUS", record.bus), _row("POSITION", _position(record.connected)), _row("DELIVERED", "%.1f kW" % record.served_kw)]
		"feeder":
			name = "DISTRIBUTION FEEDER"
			rows = [_row("BUS", record.bus), _row("CONTACT", _position(record.connected)), _row("DEL / DEMAND", "%.1f / %.1f kW" % [record.served_kw, record.demand_kw]), _row("UNSERVED", "%.1f kW" % record.unserved_kw), _row("RATING", "%.0f kW" % record.capacity_kw)]
		"battery_contact":
			name = "BATTERY AC CONTACT"
			rows = [_row("ASSEMBLY", parent), _row("BUS", record.bus), _row("POSITION", _position(record.connected)), _row("AC CHARGE", "%.2f kW" % record.ac_charge_kw), _row("AC DISCHARGE", "%.2f kW" % record.discharge_kw)]
		"battery":
			name = "BATTERY ASSEMBLY"
			rows = [_row("BUS", record.bus), _row("STATUS", record.status), _row("CHARGE", "%.1f%%" % (record.soc * 100.0)), _row("ENERGY", "%.1f / %.0f kWh" % [record.stored_kwh, record.capacity_kwh]), _row("NET STORAGE", "%+.2f kW" % record.storage_power_kw)]
		"solar_controller":
			name = "SOLAR CONTROLLER"
			rows = [_row("DESTINATION", record.solar_target if not record.solar_target.is_empty() else "OFF"), _row("AVAILABLE", "%.2f kW" % record.solar_available_kw), _row("OUTPUT", "%.2f kW" % record.solar_output_kw)]
		"panel_contact":
			name = "SOLAR ISOLATION CONTACT"
			rows = [_row("PANEL", parent), _row("POSITION", _position(record.connected)), _row("OUTPUT", "%.2f kW" % record.output_kw)]
		"panel":
			name = "SOLAR PANEL"
			rows = [_row("STATUS", record.status), _row("CONTACT", _position(record.connected)), _row("AVAILABLE", "%.2f kW" % record.available_kw), _row("OUTPUT", "%.2f kW" % record.output_kw), _row("RATING", "%.2f kW" % record.rated_kw)]
		"auxiliary":
			name = "STATION AUXILIARY BUFFER"
			rows = [_row("MODE", record.mode), _row("STATUS", record.status), _row("ENERGY", "%.2f / %.2f kWh" % [record.stored_kwh, record.capacity_kwh]), _row("OUTPUT A / B", "%.1f / %.1f kW" % [record.output_kw.A, record.output_kw.B]), _row("CHARGE", "%.1f kW" % record.charge_kw)]
	if name.is_empty():
		return {}
	var detail := {"id": target, "name": name, "rows": rows, "condition": "NOT ASSESSED", "inspection": "NOT IMPLEMENTED", "servicing": "NOT IMPLEMENTED"}
	if resolved.kind in ["tie", "generator_contact", "feeder_contact", "battery_contact", "panel_contact"] and not service.is_empty():
		# Fixed row count keeps service buttons in place when feedback changes.
		if resolved.kind == "tie":
			if not record.get("position_mismatch", false):
				rows.append(_row("POSITION FEEDBACK", "MATCH"))
		else:
			rows.append(_row("COMMAND", _position(record.get("commanded_closed", record.connected))))
			rows.append(_row("POSITION FEEDBACK", "MISMATCH" if record.get("position_mismatch", false) else "MATCH"))
		_add_service(detail, record, service)
	return detail

static func _stamp(epoch: int, second: int) -> String:
	return Time.get_datetime_string_from_unix_time(epoch + second, true).replace("T", " ")

static func _duration(seconds: int) -> String:
	return "%d:%02d:%02d" % [floori(float(seconds) / 3600.0), floori(float(seconds) / 60.0) % 60, seconds % 60]

static func _outcome_text(outcome: Dictionary, epoch: int) -> String:
	if outcome.is_empty():
		return "NO RECEIPT"
	return ("%s / %s" % ["SUCCESS" if outcome.success else "FAILED", _stamp(epoch, outcome.completed_at)])

static func _add_service(detail: Dictionary, record: Dictionary, service: Dictionary) -> void:
	var inspection: Dictionary = service.inspection
	var last: Dictionary = inspection.last
	var now: int = service.now
	var epoch: int = service.epoch_unix
	detail.condition = record.get("service_condition", "NOT ASSESSED")
	detail.inspection = last.get("finding", "NO REPORT RECEIVED")
	detail.servicing = "EXTERNAL / DRONES"
	var due: int = inspection.due_at
	var due_text := "OVERDUE " + _duration(now - due) if now > due else "IN " + _duration(due - now)
	detail["inspection_rows"] = [
		_row("LAST FINDING", detail.inspection),
		_row("ACQUIRED", "—" if last.is_empty() else _stamp(epoch, last.acquired_at)),
		_row("AGE / NEXT DUE", ("—" if last.is_empty() else _duration(now - int(last.acquired_at))) + " / " + due_text)]
	var active := "NO ACTIVE WORK REPORTED"
	for mission in service.missions:
		var phase_label := "ARRIVES IN" if mission.phase == "DISPATCH" else "WORK ENDS IN"
		active = "%s %s / %s %ds" % [mission.kind, mission.drone, phase_label, mission.phase_remaining]
	var reporting: Dictionary = service.reporting
	if not reporting.INSPECT or not reporting.REPAIR:
		if service.missions.is_empty():
			active = "LIVE STATUS INCOMPLETE"
	var material: Dictionary = service.get("material_order", {})
	if service.missions.is_empty() and not material.is_empty():
		active = "REPAIR / " + String(material.get("phase", "MATERIAL STATUS UNCONFIRMED"))
	var requirement: Dictionary = service.get("material_requirement", {})
	if not requirement.is_empty():
		detail["repair_cost"] = "%02d %s" % [requirement.units, requirement.category]
	detail["service_rows"] = [
		_row("MISSION", active),
		_row("INSPECT RESULT", _outcome_text(service.outcomes.get("INSPECT", {}), epoch)),
		_row("REPAIR RESULT", _outcome_text(service.outcomes.get("REPAIR", {}), epoch))]
	detail["actions"] = service.actions.duplicate(true)
	detail["reporting"] = reporting.duplicate(true)
	# Translate the owner's generic refusal into a concrete observed reason
	# for this target. Authorization itself remains in the owner.
	if detail.actions.REPAIR.reason == "EQUIPMENT NOT AUTHORIZED":
		detail.actions.REPAIR.reason = "NO UNRESOLVED WELD DIAGNOSIS"

