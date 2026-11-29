extends RefCounted
## Installed communications electronics. Power state is not operational readiness.
## Ratings are provisional baseline electrical inputs, not RF output ratings.
const EQUIPMENT := [
	{"id": "NET-01", "kind": "rack", "rated_kw": 0.35},
	{"id": "NET-02", "kind": "rack", "rated_kw": 0.35},
	{"id": "SAT-01", "kind": "satellite", "rated_kw": 0.4},
	{"id": "SAT-02", "kind": "satellite", "rated_kw": 0.4},
	{"id": "HF-01", "kind": "hf", "rated_kw": 0.12},
	{"id": "VHF-01", "kind": "vhf", "rated_kw": 0.08},
]
const EPS := 0.0000001

var _equipment: Array[Dictionary] = []

func _init() -> void:
	for spec in EQUIPMENT:
		var unit: Dictionary = spec.duplicate(true)
		unit["power_requested"] = true
		unit["delivered_kw"] = 0.0
		unit["power_state"] = "UNPOWERED"
		unit["powered_seconds"] = 0
		unit["last_interval_kw"] = 0.0
		unit["last_interval_powered"] = false
		_equipment.append(unit)

func _find(id: String) -> Dictionary:
	for unit in _equipment:
		if unit.id == id:
			return unit
	return {}

# Model input; not yet an installed operator command or startup procedure.
func set_power_intent(id: String, enabled: bool) -> bool:
	var unit := _find(id)
	if unit.is_empty():
		return false
	unit.power_requested = enabled
	return true

# Collect binary electronics demand. Heating and variable radio modes are not yet modeled.
func requests() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for unit in _equipment:
		var demand: float = unit.rated_kw if unit.power_requested else 0.0
		result.append({"id": unit.id, "requested_kw": demand, "minimum_kw": demand,
			"nominal_kw": unit.rated_kw})
	return result

func _is_powered(unit: Dictionary, delivered_kw: float) -> bool:
	return unit.power_requested and delivered_kw + EPS >= float(unit.rated_kw)

# A zero-time refresh publishes the allocation for the next interval, not elapsed energy.
func refresh_supply(allocation: Dictionary) -> void:
	for unit in _equipment:
		var delivered: float = allocation.get(unit.id, 0.0)
		unit.delivered_kw = delivered
		if not unit.power_requested:
			unit.power_state = "OFF"
		elif _is_powered(unit, delivered):
			unit.power_state = "POWERED"
		else:
			unit.power_state = "UNPOWERED"

# Called exactly once per elapsed whole second with the allocation used by electrical.step().
func advance_interval(allocation: Dictionary) -> void:
	for unit in _equipment:
		var delivered: float = allocation.get(unit.id, 0.0)
		unit.last_interval_kw = delivered
		unit.last_interval_powered = _is_powered(unit, delivered)
		if unit.last_interval_powered:
			unit.powered_seconds += 1

func equipment_reading(id: String) -> Dictionary:
	return _find(id).duplicate(true)

func readings() -> Array[Dictionary]:
	return _equipment.duplicate(true)
