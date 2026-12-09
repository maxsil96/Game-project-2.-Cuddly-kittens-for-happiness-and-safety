extends RefCounted
## Read-only communications-owned assessment of published local observations.
## No inspection of hidden component health, new alerts or persisted latches.
const Alerts = preload("res://simulation/station_alerts.gd")
const CATEGORIES := ["electronics_supply", "heater_supply", "post_failure", "ice_lock", "drive_fault"]
enum State { INACTIVE, STALE, CONFIRMED }

static func _add(records: Dictionary, category: String, equipment: String, state: int, evidence: String) -> void:
	var entries: Dictionary = records[category]
	var previous: Dictionary = entries.get(equipment, {})
	if previous.is_empty() or int(previous.state) < state:
		entries[equipment] = {"equipment": equipment, "state": state, "evidence": [evidence]}
	elif int(previous.state) == state and evidence not in previous.evidence:
		previous.evidence.append(evidence)

static func _shortfall(reading: Dictionary, delivered_key: String, requested_key: String) -> bool:
	return reading.has(delivered_key) and reading.has(requested_key) and float(reading[delivered_key]) + 0.000001 < float(reading[requested_key])

static func assess(devices: Array[Dictionary], consumers: Dictionary, satellites: Dictionary, alerts: Array[Dictionary]) -> Dictionary:
	var records := {}
	for category in CATEGORIES:
		records[category] = {}
	for unit in devices:
		var id: String = unit.id
		var supply: Dictionary = consumers.get(id, {})
		if _shortfall(supply, "delivered_kw", "requested_kw"):
			_add(records, "electronics_supply", id, State.CONFIRMED, "REQUESTED SUPPLY NOT DELIVERED")
	for id in satellites:
		var sat: Dictionary = satellites[id]
		if _shortfall(sat, "heater_kw", "heater_requested_kw"):
			_add(records, "heater_supply", str(id), State.CONFIRMED, "REQUESTED HEAT SUPPLY NOT DELIVERED")
		if sat.get("ice_interlock") == true:
			_add(records, "ice_lock", str(id), State.CONFIRMED, "OBSERVED ICE INTERLOCK")
		if sat.get("motion", "") == "DRIVE FAULT":
			_add(records, "drive_fault", str(id), State.CONFIRMED, "REPORTED DRIVE FAULT")
	for item in alerts:
		var equipment: String = item.get("equipment_id", "")
		var source: String = item.get("source", "")
		var key: String = item.get("id", "")
		var observation: int = item.get("observation", -1)
		if equipment.is_empty() or observation not in [Alerts.Observation.CONFIRMED, Alerts.Observation.STALE]:
			continue
		var state := State.CONFIRMED if observation == Alerts.Observation.CONFIRMED else State.STALE
		var evidence: String = item.get("caption", key)
		if source == "communications.electronics":
			_add(records, "post_failure", equipment, state, evidence)
			if key.ends_with("/POST/drive"):
				_add(records, "drive_fault", equipment, state, evidence)
		elif source == "communications.antenna" and key.ends_with("/ICE"):
			_add(records, "ice_lock", equipment, state, evidence)
	var report := {}
	for category in CATEGORIES:
		var entries: Dictionary = records[category]
		var state := State.INACTIVE
		var affected: Array = entries.values()
		for entry in affected:
			if int(entry.state) == State.CONFIRMED:
				state = State.CONFIRMED
				break
			if int(entry.state) == State.STALE:
				state = State.STALE
		report[category] = {"state": state, "affected": affected}
	return report
