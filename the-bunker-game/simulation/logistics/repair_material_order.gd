extends RefCounted
## One bounded repair-supply lot. Physical custody is warehouse until release,
## carrier until timed MAT-01 acceptance, then staged. No mission/repair authority.
const Warehouse = preload("res://simulation/logistics/warehouse_system.gd")
const Inventory = Warehouse.Inventory
const TRANSIT_SECONDS := 8
const RECEIPT_SECONDS := 2
const MAX_UNITS := Inventory.HANDLER_CAPACITY
const SERIAL_LIMIT := 2147483647
const WAIT := "WAIT STOCK"
const PREPARE := "DISPATCH PREPARATION"
const TRANSIT := "IN TRANSIT"
const RECEIVE := "WAIT RECEIPT"
const STAGED := "STAGED"
var _next_serial := 1
var _order: Dictionary = {}

func _claim() -> Dictionary:
	return {"category": _order.category, "units": _order.units, "recipient_serial": _order.serial}

func allows_release(category: String, units: int, serial: int) -> bool:
	if _order.is_empty():
		return serial == 0
	return _order.phase == WAIT and _claim() == {"category": category, "units": units, "recipient_serial": serial}

func begin(target: String, category: String, units: int, warehouse: Warehouse) -> bool:
	if not _order.is_empty() or target.is_empty() or category not in Inventory.CATEGORIES or units < 1 or units > MAX_UNITS or _next_serial >= SERIAL_LIMIT or not warehouse.dispatch_handoff().is_empty():
		return false
	for key in Inventory.CATEGORIES:
		if warehouse.outbound_demand(key) != 0:
			return false
	if not warehouse.request_outbound(category, units):
		return false
	_order = {"serial": _next_serial, "target": target, "category": category, "units": units, "phase": WAIT, "remaining": 0}
	_next_serial += 1
	return true

func cancel_uncommitted(warehouse: Warehouse) -> bool:
	if _order.is_empty() or _order.phase != WAIT or not warehouse.cancel_uncommitted_outbound(_order.category, _order.units):
		return false
	_order = {}
	return true

# Called at solved readiness boundary; new active demand is resubmitted.
# A canceled preparation can retry without changing material identity.
func reconcile(warehouse: Warehouse, allocation: Dictionary) -> bool:
	if _order.is_empty():
		return false
	if _order.phase == PREPARE and warehouse.dispatch_handoff().is_empty():
		_order.phase = WAIT
	if _order.phase != WAIT:
		return false
	var demand := warehouse.requested_kw(Warehouse.DISPATCH)
	if demand <= 0.0 or float(allocation.get(Warehouse.DISPATCH, 0.0)) + Warehouse.SUPPLY_EPS < demand:
		return false
	if not warehouse.begin_release(_order.category, _order.units, _order.serial):
		return false
	_order.phase = PREPARE
	return true

# Called after warehouse elapsed work with the interval-start allocation.
# A newly released consignment spends its first travel second next interval.
func advance_interval(warehouse: Warehouse, allocation: Dictionary, material_supplied: bool) -> void:
	if _order.is_empty():
		return
	match _order.phase:
		PREPARE:
			if material_supplied and warehouse.accept_release(_claim(), allocation):
				_order.phase = TRANSIT
				_order.remaining = TRANSIT_SECONDS
		TRANSIT:
			_order.remaining -= 1
			if _order.remaining == 0:
				_order.phase = RECEIVE
				_order.remaining = RECEIPT_SECONDS
		RECEIVE:
			if material_supplied:
				_order.remaining -= 1
				if _order.remaining == 0:
					_order.phase = STAGED

# Call only through the MAT-01 reporting gate. No hidden inventory access.
func reading() -> Dictionary:
	if _order.is_empty():
		return {}
	var result := _order.duplicate()
	result["staged"] = _order.units if _order.phase == STAGED else 0
	if _order.phase not in [TRANSIT, RECEIVE]:
		result.erase("remaining")
	return result

func export_state() -> Dictionary:
	return {"next_serial": _next_serial, "order": _order.duplicate()}

# Validate against the already detached/restored warehouse owner.
func restore_state(snapshot: Dictionary, warehouse: Warehouse, target: String, enabled: bool) -> bool:
	if snapshot.size() != 2 or not snapshot.get("next_serial") is int or snapshot.next_serial < 1 or snapshot.next_serial > SERIAL_LIMIT or not snapshot.get("order") is Dictionary:
		return false
	var order: Dictionary = snapshot.order
	var claim := warehouse.dispatch_handoff()
	if order.is_empty():
		if claim.has("recipient_serial"):
			return false
	else:
		if not enabled or order.size() != 6 or not order.get("serial") is int or order.serial != snapshot.next_serial - 1 or order.serial < 1 or order.get("target") != target or order.get("category") not in Inventory.CATEGORIES or not order.get("units") is int or order.units < 1 or order.units > MAX_UNITS or not order.get("remaining") is int:
			return false
		var phase: Variant = order.get("phase")
		if phase not in [WAIT, PREPARE, TRANSIT, RECEIVE, STAGED]:
			return false
		var maximum := TRANSIT_SECONDS if phase == TRANSIT else (RECEIPT_SECONDS if phase == RECEIVE else 0)
		if order.remaining < (1 if maximum > 0 else 0) or order.remaining > maximum:
			return false
		for key in Inventory.CATEGORIES:
			var required: int = order.units if key == order.category and phase in [WAIT, PREPARE] else 0
			if warehouse.outbound_demand(key) != required:
				return false
		var expected := {"category": order.category, "units": order.units, "recipient_serial": order.serial}
		if phase == PREPARE:
			if claim != expected:
				return false
		elif not claim.is_empty():
			return false
	_next_serial = snapshot.next_serial
	_order = order.duplicate()
	return true
