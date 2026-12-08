extends RefCounted
## One mixed 20-unit return container. Destination commitments begin at
## admission; surplus goes to abstract strategic storage at the handoff.
const Warehouse = preload("res://simulation/logistics/warehouse_system.gd")
const Inventory = Warehouse.Inventory
const Material = preload("res://simulation/logistics/repair_material_order.gd")
const CAPACITY := 20
var _load: Dictionary = {}
var _serial := 0
var _phase := ""
var _remaining := 0
var _diverted := 0
var _last_diversion: Dictionary = {}

func has_order() -> bool:
	return _serial > 0

func lot_serial() -> int:
	return _serial

func live_order_status() -> String:
	return _phase

func units() -> int:
	var total := 0
	for amount in _load.values():
		total += int(amount)
	return total

func admission(category: String, amount: int, allowance: int) -> Dictionary:
	if category not in Inventory.CATEGORIES or amount < 1 or amount > CAPACITY:
		return {}
	var restock := mini(amount, maxi(0, allowance))
	if restock > 0 and ((has_order() and (_phase != Material.RETURN_PREPARE or _remaining != Material.RECEIPT_SECONDS)) or restock > CAPACITY - units()):
		return {}
	return {"restock": restock, "depot": amount - restock}

func admit(category: String, amount: int, allowance: int, serial: int, now: int) -> bool:
	var plan := admission(category, amount, allowance)
	if plan.is_empty() or (plan.restock > 0 and (serial <= 0 or serial >= Material.SERIAL_LIMIT or (has_order() and serial != _serial))):
		return false
	if plan.restock > 0:
		if not has_order():
			_serial = serial
			_phase = Material.RETURN_PREPARE
			_remaining = Material.RECEIPT_SECONDS
		_load[category] = int(_load.get(category, 0)) + int(plan.restock)
	if plan.depot > 0:
		_diverted += int(plan.depot)
		_last_diversion = {"category": category, "units": plan.depot, "at": now, "total": _diverted}
	return true

func claims() -> Dictionary:
	return _load.duplicate()

func expected_receipt() -> Dictionary:
	if _phase != Material.RETURN_RECEIVE:
		return {}
	return {"category": "MIXED", "units": units(), "counts": _load.duplicate(), "source_serial": _serial, "source_kind": "material_return_mixed"}

func matching_receipt(warehouse: Warehouse) -> bool:
	return _phase == Material.RETURN_RECEIVE and warehouse.receiving_handoff() == expected_receipt()

func allows_receipt(category: String, amount: int, serial: int) -> bool:
	return _phase == Material.RETURN_RECEIVE and serial == _serial and amount > 0 and amount == (units() if category == "MIXED" else int(_load.get(category, 0)))

func reconcile(warehouse: Warehouse, allocation: Dictionary) -> bool:
	if _phase != Material.RETURN_RECEIVE:
		return false
	var demand := warehouse.requested_kw(Warehouse.RECEIVING)
	if demand <= 0.0 or float(allocation.get(Warehouse.RECEIVING, 0.0)) + Warehouse.SUPPLY_EPS < demand:
		return false
	return warehouse.begin_mixed_return(_load, _serial)

func advance_interval(warehouse: Warehouse, _allocation: Dictionary, material_supplied: bool, receipt_at_start: bool = false) -> void:
	match _phase:
		Material.RETURN_PREPARE:
			if material_supplied:
				_remaining -= 1
				if _remaining == 0:
					_phase = Material.RETURN_TRANSIT
					_remaining = Material.TRANSIT_SECONDS
		Material.RETURN_TRANSIT:
			_remaining -= 1
			if _remaining == 0:
				_phase = Material.RETURN_RECEIVE
		Material.RETURN_RECEIVE:
			if receipt_at_start and warehouse.receiving_handoff().is_empty():
				_load = {}
				_serial = 0
				_phase = ""
				_remaining = 0

func diversion_reading() -> Dictionary:
	return _last_diversion.duplicate()

func reading(_repair_reporting: bool = false) -> Dictionary:
	if not has_order():
		return {}
	return {"serial": _serial, "category": "MIXED", "units": units(), "counts": _load.duplicate(), "phase": _phase, "remaining": _remaining, "staged": units() if _phase == Material.RETURN_PREPARE else 0}

func export_state() -> Dictionary:
	return {"serial": _serial, "phase": _phase, "remaining": _remaining, "counts": _load.duplicate(), "diverted": _diverted, "last_diversion": _last_diversion.duplicate()}

func restore_state(saved: Dictionary, next_serial: int, now: int, enabled: bool) -> bool:
	if saved.size() != 6 or not saved.get("serial") is int or saved.serial < 0 or saved.serial >= next_serial or not saved.get("phase") is String or not saved.get("remaining") is int or not saved.get("counts") is Dictionary or not saved.get("diverted") is int or saved.diverted < 0 or not saved.get("last_diversion") is Dictionary:
		return false
	var total := 0
	for category in saved.counts:
		if category not in Inventory.CATEGORIES or not saved.counts[category] is int or saved.counts[category] <= 0:
			return false
		total += int(saved.counts[category])
	if total > CAPACITY or (saved.serial == 0) != (total == 0):
		return false
	if not enabled and (total != 0 or saved.diverted != 0):
		return false
	if total == 0:
		if saved.phase != "" or saved.remaining != 0:
			return false
	else:
		match saved.phase:
			Material.RETURN_PREPARE:
				if saved.remaining < 1 or saved.remaining > Material.RECEIPT_SECONDS:
					return false
			Material.RETURN_TRANSIT:
				if saved.remaining < 1 or saved.remaining > Material.TRANSIT_SECONDS:
					return false
			Material.RETURN_RECEIVE:
				if saved.remaining != 0:
					return false
			_:
				return false
	var event: Dictionary = saved.last_diversion
	if saved.diverted == 0:
		if not event.is_empty():
			return false
	elif event.size() != 4 or event.get("category") not in Inventory.CATEGORIES or not event.get("units") is int or event.units < 1 or event.units > CAPACITY or event.units > saved.diverted or not event.get("at") is int or event.at < 0 or event.at > now or event.get("total") != saved.diverted:
		return false
	_serial = saved.serial
	_phase = saved.phase
	_remaining = saved.remaining
	_load = saved.counts.duplicate()
	_diverted = saved.diverted
	_last_diversion = event.duplicate()
	return true
