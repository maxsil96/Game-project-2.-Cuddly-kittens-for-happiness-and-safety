extends RefCounted
## Read-only electrical maintenance projection over existing detached readings.
## Contact IDs distinguish installed connection roles; no new physical state,
## independent faults, service registration or save fields are introduced.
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

static func describe(readings: Dictionary, target: String) -> Dictionary:
	if readings.is_empty() or target.is_empty():
		return {}
	var parent := target.get_slice("/", 0)
	var role := target.get_slice("/", 1)
	var rows: Array = []
	var name := ""
	var record: Dictionary = {}
	if target == "BT-01":
		record = readings.tie
		name = "BUS TIE CONTACT"
		rows = [_row("TERMINALS", "A / B"), _row("POSITION", _position(record.closed)), _row("TRANSFER", "%+.1f kW" % record.power_kw), _row("RATING", "%.0f kW" % record.capacity_kw)]
	elif role == "OUTPUT-CONTACT":
		record = _find(readings, "generators", parent)
		if record.is_empty():
			return {}
		name = "GENERATOR OUTPUT CONTACT"
		rows = [_row("GENERATOR", parent), _row("BUS", record.bus), _row("POSITION", _position(record.connected)), _row("OUTPUT", "%.1f kW" % record.output_kw)]
	elif parent.begins_with("FDR-"):
		record = _find(readings, "feeders", parent)
		if record.is_empty():
			return {}
		if role == "ISOLATOR":
			name = "FEEDER ISOLATION CONTACT"
			rows = [_row("FEEDER", parent), _row("BUS", record.bus), _row("POSITION", _position(record.connected)), _row("DELIVERED", "%.1f kW" % record.served_kw)]
		elif role.is_empty():
			name = "DISTRIBUTION FEEDER"
			rows = [_row("BUS", record.bus), _row("CONTACT", _position(record.connected)), _row("DEL / DEMAND", "%.1f / %.1f kW" % [record.served_kw, record.demand_kw]), _row("UNSERVED", "%.1f kW" % record.unserved_kw), _row("RATING", "%.0f kW" % record.capacity_kw)]
	elif parent.begins_with("BAT-"):
		record = _find(readings, "banks", parent)
		if record.is_empty():
			return {}
		if role == "AC-ISOLATOR":
			name = "BATTERY AC CONTACT"
			rows = [_row("ASSEMBLY", parent), _row("BUS", record.bus), _row("POSITION", _position(record.connected)), _row("AC CHARGE", "%.2f kW" % record.ac_charge_kw), _row("AC DISCHARGE", "%.2f kW" % record.discharge_kw)]
		elif role.is_empty():
			name = "BATTERY ASSEMBLY"
			rows = [_row("BUS", record.bus), _row("STATUS", record.status), _row("CHARGE", "%.1f%%" % (record.soc * 100.0)), _row("ENERGY", "%.1f / %.0f kWh" % [record.stored_kwh, record.capacity_kwh]), _row("NET STORAGE", "%+.2f kW" % record.storage_power_kw)]
	elif target == "PV-CTRL":
		name = "SOLAR CONTROLLER"
		rows = [_row("DESTINATION", readings.solar_target if not readings.solar_target.is_empty() else "OFF"), _row("AVAILABLE", "%.2f kW" % readings.solar_available_kw), _row("OUTPUT", "%.2f kW" % readings.solar_output_kw)]
	elif parent.begins_with("PV-"):
		record = _find(readings, "panels", parent)
		if record.is_empty():
			return {}
		if role == "DC-ISOLATOR":
			name = "SOLAR ISOLATION CONTACT"
			rows = [_row("PANEL", parent), _row("POSITION", _position(record.connected)), _row("OUTPUT", "%.2f kW" % record.output_kw)]
		elif role.is_empty():
			name = "SOLAR PANEL"
			rows = [_row("STATUS", record.status), _row("CONTACT", _position(record.connected)), _row("AVAILABLE", "%.2f kW" % record.available_kw), _row("OUTPUT", "%.2f kW" % record.output_kw), _row("RATING", "%.2f kW" % record.rated_kw)]
	elif target == "AUX-01":
		record = readings.auxiliary
		name = "STATION AUXILIARY BUFFER"
		rows = [_row("MODE", record.mode), _row("STATUS", record.status), _row("ENERGY", "%.2f / %.2f kWh" % [record.stored_kwh, record.capacity_kwh]), _row("OUTPUT A / B", "%.1f / %.1f kW" % [record.output_kw.A, record.output_kw.B]), _row("CHARGE", "%.1f kW" % record.charge_kw)]
	if name.is_empty():
		return {}
	return {"id": target, "name": name, "rows": rows, "condition": "NOT ASSESSED", "inspection": "NOT IMPLEMENTED", "servicing": "NOT IMPLEMENTED"}
