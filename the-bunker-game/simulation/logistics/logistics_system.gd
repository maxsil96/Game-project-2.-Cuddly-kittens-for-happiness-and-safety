extends RefCounted
## Initial service-center owner: docked fleet, charging, dock repair and local
## bay recovery and abstract routine inspection duty. Explicit service orders
## are not implemented yet. Actual allocations are supplied by the caller, never inferred
## from a feeder or UI. All mutable truth stays in this owner.
const Rota = preload("res://simulation/logistics/inspection_rota.gd")
const INSPECTION_BAY := "IBAY-01"
const REPAIR_BAY := "RBAY-01"
const MATERIAL_PICKUP := "MAT-01"
const BAY_IDS := [INSPECTION_BAY, REPAIR_BAY]
const SLOT_COUNT := 6
const BASE_KW := 4.0
const CHARGER_KW := 2.0
const ENDURANCE_SECONDS := 600
const RECHARGE_SECONDS := 120
const CHARGE_PER_SECOND := 5
const DOCK_REPAIR_SECONDS := 10
const MINIMUM_RECOVERY_SECONDS := 300
const DEFAULT_FEEDER := "FDR-03"
# Same numerical tolerance as the electrical binary allocation solver.
const SUPPLY_EPS := 0.0000001
const INITIAL_ENDURANCE := {
	INSPECTION_BAY: [600, 504, 408, 312, 216, 120],
	REPAIR_BAY: [552, 456, 600, 264, 360, 168],
}
const FULL := "FULL"
const MINIMUM := "MINIMUM"
const INOPERATIVE := "INOPERATIVE"

# Slots own assigned identity, not physical occupancy. Routine drones keep
# their slots and consume endurance while away.
var _bays: Dictionary = {}
var _drones: Dictionary = {}
var _material_pickup_operational := true
var _rota: Rota
var _roster_start: int
var _targets: Array

func _init(inspection_targets: Array = [], roster_start: int = 0) -> void:
	_targets = inspection_targets.duplicate()
	_roster_start = roster_start
	_rota = Rota.new(_targets, _roster_start)
	for bay_id in BAY_IDS:
		var slots: Array = []
		for slot in range(SLOT_COUNT):
			var id := _initial_id(bay_id, slot)
			slots.append(id)
			_drones[id] = {"endurance": INITIAL_ENDURANCE[bay_id][slot], "repair_remaining": 0, "routine": false}
		_bays[bay_id] = {"condition": FULL, "recovery_remaining": 0, "slots": slots}

static func _initial_id(bay_id: String, slot: int) -> String:
	return "%s-%02d" % ["ID" if bay_id == INSPECTION_BAY else "RD", slot + 1]

static func is_consumer(id: String) -> bool:
	return id in BAY_IDS or id == MATERIAL_PICKUP

static func consumer_priority(id: String) -> int:
	# Default order within FDR-03 only; ELECTRICAL owns subsequent policy.
	return 1 if id == INSPECTION_BAY else (2 if id == REPAIR_BAY else 3)

# Stable IDs and nominal replacement metadata are installation definitions.
# Requests remain pure: no state transition or power consumption on query.
func requests(include_metadata: bool = true) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for bay_id in BAY_IDS:
		var demand := _bay_demand(_bays[bay_id])
		result.append(_request(bay_id, demand, include_metadata))
	result.append(_request(MATERIAL_PICKUP, BASE_KW, include_metadata))
	return result

static func _request(id: String, demand: float, include_metadata: bool) -> Dictionary:
	# PROVISIONAL: whole-consumer binary allocation. Replace this boundary when
	# ELECTRICAL supports sub-component supply; do not encode local priorities.
	var request := {"id": id, "requested_kw": demand, "minimum_kw": demand}
	if include_metadata:
		request["nominal_kw"] = BASE_KW
		request["description"] = "INSPECTION DRONE BAY" if id == INSPECTION_BAY else ("REPAIR DRONE BAY" if id == REPAIR_BAY else "MATERIAL PICKUP")
	return request

static func _dock_limit(bay: Dictionary) -> int:
	match bay.condition:
		FULL:
			return SLOT_COUNT
		MINIMUM:
			# Provisional reduced capability: one charger and one repair slot.
			return 1
	return 0

func _bay_demand(bay: Dictionary) -> float:
	var limit := _dock_limit(bay)
	if limit == 0:
		return BASE_KW
	var count := 0
	for id in bay.slots:
		if not _drones[id].routine and _drones[id].endurance < ENDURANCE_SECONDS:
			count += 1
			if count == limit:
				break
	return BASE_KW + CHARGER_KW * count

static func _valid_allocation(value: Variant, requested_kw: float) -> bool:
	if not value is float and not value is int:
		return false
	var kw := float(value)
	return is_finite(kw) and kw >= 0.0 and kw <= requested_kw

# Advance exactly one authorized station second with the supply for that
# interval. Validate all required values before any mutation. Additional
# entries in a station-wide allocation are deliberately ignored.
func advance_interval(allocation: Dictionary, now: int = 0, acquire: Callable = Callable(), deliver: Callable = Callable()) -> bool:
	if _rota.has_targets() and (now <= _roster_start or not acquire.is_valid() or not deliver.is_valid()):
		return false
	var inspection_kw := _bay_demand(_bays[INSPECTION_BAY])
	var repair_kw := _bay_demand(_bays[REPAIR_BAY])
	if not _valid_allocation(allocation.get(INSPECTION_BAY), inspection_kw) or not _valid_allocation(allocation.get(REPAIR_BAY), repair_kw) or not _valid_allocation(allocation.get(MATERIAL_PICKUP), BASE_KW):
		return false
	var inspection: Dictionary = _bays[INSPECTION_BAY]
	var inspection_powered := float(allocation[INSPECTION_BAY]) + SUPPLY_EPS >= inspection_kw
	var reporting: bool = inspection_powered and inspection.condition != INOPERATIVE
	# Dock work precedes the abstract return boundary, so newly returning
	# drones cannot charge retroactively. A restored bay cannot dispatch
	# using capabilities that were absent at interval start.
	if inspection_powered:
		_advance_powered_bay(inspection)
	if float(allocation[REPAIR_BAY]) + SUPPLY_EPS >= repair_kw:
		_advance_powered_bay(_bays[REPAIR_BAY])
	if _rota.has_targets():
		var contributors := 0
		for id in inspection.slots:
			var drone: Dictionary = _drones[id]
			if drone.routine:
				contributors += 1
				drone.endurance -= 1
				if drone.endurance == 0:
					drone.routine = false
		_rota.advance_interval(contributors, now, reporting, acquire, deliver)
		if reporting and _rota.can_dispatch():
			for id in inspection.slots:
				var drone: Dictionary = _drones[id]
				if not drone.routine and drone.endurance == ENDURANCE_SECONDS and drone.repair_remaining == 0:
					drone.routine = true
	return true

func _advance_powered_bay(bay: Dictionary) -> void:
	if bay.condition == INOPERATIVE:
		bay.recovery_remaining -= 1
		if bay.recovery_remaining == 0:
			bay.condition = MINIMUM
		# Newly restored capability cannot do dock work in the elapsed interval.
		return
	var charge_slots := _dock_limit(bay)
	var repair_slots := charge_slots
	for id in bay.slots:
		var drone: Dictionary = _drones[id]
		if drone.routine:
			continue
		# Independent operations; neither borrows the other's capacity.
		if charge_slots > 0 and drone.endurance < ENDURANCE_SECONDS:
			drone.endurance = mini(ENDURANCE_SECONDS, drone.endurance + CHARGE_PER_SECOND)
			charge_slots -= 1
		if repair_slots > 0 and drone.repair_remaining > 0:
			drone.repair_remaining -= 1
			repair_slots -= 1

# Pure physical queries for integration and tests. These are NOT operator
# observations; later reporting must gate them on actual observation paths.
func drone_docked_state(id: String) -> String:
	var drone: Dictionary = _drones.get(id, {})
	if drone.is_empty():
		return ""
	if drone.routine:
		return "ROUTINE"
	if drone.repair_remaining > 0:
		return "BAY_REPAIR"
	return "READY" if drone.endurance == ENDURANCE_SECONDS else "TURNAROUND"

func material_pickup_available(delivered_kw: float) -> bool:
	return _material_pickup_operational and is_finite(delivered_kw) and delivered_kw + SUPPLY_EPS >= BASE_KW

# Physical, read-only capacity; not a telemetry assertion.
func routine_capacity() -> int:
	var count := 0
	for id in _bays[INSPECTION_BAY].slots:
		count += int(_drones[id].routine)
	return count

func received_inspections(now: int) -> Array[Dictionary]:
	return _rota.received_readings(now)

# Explicit scenario inputs, not operator commands or random degradation.
# This fixture affects docked units only; field failures are future work.
func damage_docked_drone_for_scenario(id: String) -> bool:
	var drone: Dictionary = _drones.get(id, {})
	if drone.is_empty() or drone.routine or drone.repair_remaining > 0:
		return false
	drone.repair_remaining = DOCK_REPAIR_SECONDS
	return true

func damage_bay_for_scenario(id: String) -> bool:
	var bay: Dictionary = _bays.get(id, {})
	if bay.is_empty() or bay.condition == INOPERATIVE:
		return false
	bay.condition = INOPERATIVE
	bay.recovery_remaining = MINIMUM_RECOVERY_SECONDS
	return true

func set_material_pickup_operational_for_scenario(operational: bool) -> void:
	_material_pickup_operational = operational

func export_state() -> Dictionary:
	return {"bays": _bays.duplicate(true), "drones": _drones.duplicate(true),
		"material_pickup_operational": _material_pickup_operational, "rota": _rota.export_state()}

static func _bounded_int(value: Variant, low: int, high: int) -> bool:
	return value is int and value >= low and value <= high

# Validate the complete current owner schema before replacing any live data.
# This increment has a fixed installed fleet; subsequent replacement support
# must extend identity/slot validation, not relax it to accept arbitrary IDs.
func restore_state(snapshot: Dictionary, now: int = 0) -> bool:
	if snapshot.size() != 4 or not snapshot.get("rota") is Dictionary or not snapshot.get("bays") is Dictionary or not snapshot.get("drones") is Dictionary or not snapshot.get("material_pickup_operational") is bool:
		return false
	var bays: Dictionary = snapshot.bays
	var drones: Dictionary = snapshot.drones
	if bays.size() != BAY_IDS.size() or drones.size() != SLOT_COUNT * BAY_IDS.size():
		return false
	var remaining_endurance := 0
	for bay_id in BAY_IDS:
		var bay: Variant = bays.get(bay_id)
		if not bay is Dictionary or bay.size() != 3 or not bay.get("slots") is Array or not bay.get("condition") is String:
			return false
		if bay.condition not in [FULL, MINIMUM, INOPERATIVE] or not _bounded_int(bay.get("recovery_remaining"), 0, MINIMUM_RECOVERY_SECONDS):
			return false
		if (bay.condition == INOPERATIVE) != (bay.recovery_remaining > 0):
			return false
		if bay.slots.size() != SLOT_COUNT:
			return false
		for slot in range(SLOT_COUNT):
			var id := _initial_id(bay_id, slot)
			if bay.slots[slot] != id:
				return false
			var drone: Variant = drones.get(id)
			if not drone is Dictionary or drone.size() != 3 or not drone.get("routine") is bool or not _bounded_int(drone.get("endurance"), 0, ENDURANCE_SECONDS) or not _bounded_int(drone.get("repair_remaining"), 0, DOCK_REPAIR_SECONDS):
				return false
			if drone.routine:
				if bay_id != INSPECTION_BAY or not _rota.has_targets() or drone.endurance == 0 or drone.repair_remaining != 0:
					return false
				remaining_endurance += int(drone.endurance)
	var candidate := Rota.new(_targets, _roster_start)
	if not candidate.restore_state(snapshot.rota, now, remaining_endurance):
		return false
	_rota = candidate
	_bays = bays.duplicate(true)
	_drones = drones.duplicate(true)
	_material_pickup_operational = snapshot.material_pickup_operational
	return true
