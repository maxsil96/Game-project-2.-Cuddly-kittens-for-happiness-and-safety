extends RefCounted
## One bounded repair-supply lot. Physical custody is warehouse until release,
## carrier until timed MAT-01 acceptance, then staged or assigned to a repair.
## Equipment owns the physical work; this owner accounts for its supplies.
const Warehouse = preload("res://simulation/logistics/warehouse_system.gd")
const Inventory = Warehouse.Inventory
const Logistics = preload("res://simulation/logistics/logistics_system.gd")
const TRANSIT_SECONDS := 8
const RECEIPT_SECONDS := 2
const MAX_UNITS := Inventory.HANDLER_CAPACITY
const SERIAL_LIMIT := 2147483647
const WAIT := "WAIT STOCK"
const PREPARE := "DISPATCH PREPARATION"
const TRANSIT := "IN TRANSIT"
const RECEIVE := "WAIT RECEIPT"
const STAGED := "STAGED"
const EMERGENCY_PICKUP := "EMERGENCY EXTRACTION"
const CARRIED := "REPAIR IN PROGRESS"
const LOCAL_STAGED := "DELIVERED TO LOCAL DOCK"
const LOCAL_CONSUMED := "LOCAL REPAIR COMPLETE"
const CONSUMED := "REPAIR REPORT PENDING"
const FAILED_RETURN := "DRONE RETURNING SUPPLIES"
const DEPOT_RETURNED := "DEPOT RETURN COMPLETE"
const RACK_RETURNED := "RACK RETURN COMPLETE"
const RETURN_WAIT := "RETURN WAITING FOR MAT-01"
const RETURN_PREPARE := "RETURN PREPARATION"
const RETURN_TRANSIT := "RETURN TRANSIT"
const RETURN_RECEIVE := "RETURN RECEIPT"
var _next_serial := 1
var _order: Dictionary = {}
# Cumulative boundary receipts, not a remaining strategic reserve.
var _depot_input := 0
var _depot_returned := 0

func _claim() -> Dictionary:
	return {"category": _order.category, "units": _order.units, "recipient_serial": _order.serial}

func allows_release(category: String, units: int, serial: int) -> bool:
	if _order.is_empty():
		return serial == 0
	return _order.phase == WAIT and _claim() == {"category": category, "units": units, "recipient_serial": serial}

func can_begin(category: String, units: int, warehouse: Warehouse) -> bool:
	if not _order.is_empty() or category not in Inventory.CATEGORIES or units < 1 or units > MAX_UNITS or _next_serial >= SERIAL_LIMIT or not warehouse.dispatch_handoff().is_empty():
		return false
	for key in Inventory.CATEGORIES:
		if warehouse.outbound_demand(key) != 0:
			return false
	return true

func begin(target: String, category: String, units: int, warehouse: Warehouse, diagnosis_at: int = -1, job_id: int = 0) -> bool:
	if target.is_empty() or diagnosis_at < -1 or (diagnosis_at >= 0) != (job_id > 0) or not can_begin(category, units, warehouse):
		return false
	if not warehouse.request_outbound(category, units):
		return false
	_order = {"serial": _next_serial, "shipment_serial": _next_serial, "target": target, "category": category, "units": units, "phase": WAIT, "remaining": 0, "cancel_requested": false, "diagnosis_at": diagnosis_at, "service_order": 0, "drone": "", "supply_source": Logistics.SOURCE_ORDINARY, "job_id": job_id, "manifest": [{"job_id": job_id, "units": units}] if job_id > 0 else [], "canceled_jobs": []}
	_next_serial += 1
	return true

# A single physical container carries the immutable, whole-job manifest.
# The existing transport/receipt state machine advances the aggregate.
# After receipt only actual allocation pickup can subtract manifest entries.
func begin_shipment(jobs: Array, warehouse: Warehouse) -> bool:
	if jobs.is_empty():
		return false
	var first: Dictionary = jobs[0]
	var manifest: Array[Dictionary] = []
	var total := 0
	var previous_id := 0
	for job in jobs:
		if job.category != first.category or job.id <= previous_id or job.units <= 0 or job.diagnosis_at < 0:
			return false
		total += int(job.units)
		if total > MAX_UNITS:
			return false
		manifest.append({"job_id": job.id, "units": job.units})
		previous_id = job.id
	if not begin(first.target, first.category, total, warehouse, first.diagnosis_at, first.id):
		return false
	_order.manifest = manifest
	return true

func is_shared_shipment() -> bool:
	return not _order.is_empty() and _order.manifest.size() > 1

func includes_job(id: int) -> bool:
	if _order.is_empty() or id <= 0:
		return false
	for allocation in _order.manifest:
		if allocation.job_id == id:
			return true
	return false

# Mark a committed allocation without changing the container's physical
# manifest or count. All-canceled containers use the existing return path.
func cancel_allocation(id: int, warehouse: Warehouse) -> bool:
	if not includes_job(id) or _order.cancel_requested or id in _order.canceled_jobs:
		return false
	if not is_shared_shipment():
		return request_cancel(warehouse)
	_order.canceled_jobs.append(id)
	if _order.canceled_jobs.size() == _order.manifest.size():
		return request_cancel(warehouse)
	return true

# Emergency conversion is allowed only before ordinary physical commitment.
# The shared order remains the sole lot; no speculative duplicate delivery.
func emergency_source(category: String, units: int, warehouse: Warehouse) -> String:
	return Logistics.SOURCE_RACK if warehouse.emergency_available(category) >= units else Logistics.SOURCE_DEPOT

func can_begin_emergency(target: String, category: String, units: int, warehouse: Warehouse, source: String, protected_lane: bool = false) -> bool:
	if target != Warehouse.REPLACEMENT_TARGET or category != Warehouse.REPLACEMENT_CATEGORY or units != Warehouse.REPLACEMENT_UNITS:
		return false
	if not warehouse.emergency_claim().is_empty() or source != emergency_source(category, units, warehouse) or _next_serial >= SERIAL_LIMIT:
		return false
	if _order.is_empty():
		return protected_lane or can_begin(category, units, warehouse)
	if not is_repair_order() or is_shared_shipment() or _order.target != target or _order.phase != WAIT or _order.cancel_requested or _order.category != category or _order.units != units or not warehouse.dispatch_handoff().is_empty():
		return false
	return warehouse.can_cancel_uncommitted_outbound(category, units)

func begin_emergency(target: String, category: String, units: int, diagnosis_at: int, warehouse: Warehouse, assigned: Dictionary, job_id: int, protected_lane: bool = false) -> bool:
	var source := String(assigned.get("supply_source", ""))
	if not can_begin_emergency(target, category, units, warehouse, source, protected_lane) or diagnosis_at < 0 or job_id <= 0 or assigned.get("order", 0) <= 0 or String(assigned.get("drone", "")).is_empty():
		return false
	if not _order.is_empty():
		var canceled := cancel_uncommitted(warehouse)
		assert(canceled)
	if source == Logistics.SOURCE_RACK:
		var reserved := warehouse.reserve_emergency(category, units, _next_serial)
		assert(reserved, "Validated emergency rack claim failed")
		if not reserved:
			return false
	_order = {"serial": _next_serial, "shipment_serial": _next_serial, "target": target, "category": category, "units": units, "phase": EMERGENCY_PICKUP, "remaining": 0, "cancel_requested": false, "diagnosis_at": diagnosis_at, "service_order": assigned.order, "drone": assigned.drone, "supply_source": source, "job_id": job_id, "manifest": [{"job_id": job_id, "units": units}], "canceled_jobs": []}
	_next_serial += 1
	return true

func extract_emergency(warehouse: Warehouse, mission: Dictionary) -> bool:
	if _order.is_empty() or _order.phase != EMERGENCY_PICKUP or _order.service_order != mission.get("order") or _order.drone != mission.get("drone") or _order.supply_source != mission.get("supply_source"):
		return false
	if _order.supply_source == Logistics.SOURCE_DEPOT:
		_depot_input += int(_order.units)
	elif _order.supply_source != Logistics.SOURCE_RACK or not warehouse.complete_emergency(_claim()):
		return false
	_order.phase = CARRIED
	return true

func cancel_uncommitted(warehouse: Warehouse) -> bool:
	if _order.is_empty() or _order.phase != WAIT or not warehouse.cancel_uncommitted_outbound(_order.category, _order.units):
		return false
	_order = {}
	return true

# Once stock is committed, finish the outward fulfillment and return it
# intact. No handler reversal or deletion of physical cargo.
func request_cancel(warehouse: Warehouse) -> bool:
	if _order.is_empty() or _order.cancel_requested or _order.phase in [EMERGENCY_PICKUP, CARRIED, FAILED_RETURN, DEPOT_RETURNED, RACK_RETURNED, CONSUMED, LOCAL_STAGED, LOCAL_CONSUMED, RETURN_WAIT]:
		return false
	if cancel_uncommitted(warehouse):
		return true
	if is_shared_shipment():
		for allocation in _order.manifest:
			if allocation.job_id not in _order.canceled_jobs:
				_order.canceled_jobs.append(allocation.job_id)
	_order.cancel_requested = true
	if _order.phase == STAGED:
		_order.phase = RETURN_PREPARE
		_order.remaining = RECEIPT_SECONDS
	return true

func return_claim() -> Dictionary:
	if _order.is_empty() or _order.supply_source == Logistics.SOURCE_DEPOT or _order.phase not in [TRANSIT, RECEIVE, STAGED, RETURN_WAIT, RETURN_PREPARE, RETURN_TRANSIT, RETURN_RECEIVE, CARRIED, FAILED_RETURN, LOCAL_STAGED]:
		return {}
	return {"category": _order.category, "units": _order.units, "source_serial": _order.serial, "source_kind": "material_return"}

func matching_receipt(warehouse: Warehouse) -> bool:
	return not _order.is_empty() and _order.phase == RETURN_RECEIVE and warehouse.receiving_handoff() == return_claim()

func allows_receipt(category: String, units: int, serial: int) -> bool:
	return not _order.is_empty() and _order.phase == RETURN_RECEIVE and return_claim() == {"category": category, "units": units, "source_serial": serial, "source_kind": "material_return"}

# Called at solved readiness boundary; new active demand is resubmitted.
# A canceled preparation can retry without changing material identity.
func reconcile(warehouse: Warehouse, allocation: Dictionary) -> bool:
	if _order.is_empty():
		return false
	if _order.phase == PREPARE and warehouse.dispatch_handoff().is_empty():
		_order.phase = WAIT
	if _order.phase == RETURN_RECEIVE:
		var demand := warehouse.requested_kw(Warehouse.RECEIVING)
		if demand <= 0.0 or float(allocation.get(Warehouse.RECEIVING, 0.0)) + Warehouse.SUPPLY_EPS < demand:
			return false
		return warehouse.begin_receipt(_order.category, _order.units, _order.serial, "material_return")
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
func advance_interval(warehouse: Warehouse, allocation: Dictionary, material_supplied: bool, receipt_at_start: bool = false) -> void:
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
					_order.phase = RETURN_PREPARE if _order.cancel_requested else STAGED
					_order.remaining = RECEIPT_SECONDS if _order.cancel_requested else 0
		RETURN_PREPARE:
			if material_supplied:
				_order.remaining -= 1
				if _order.remaining == 0:
					_order.phase = RETURN_TRANSIT
					_order.remaining = TRANSIT_SECONDS
		RETURN_TRANSIT:
			_order.remaining -= 1
			if _order.remaining == 0:
				_order.phase = RETURN_RECEIVE
		RETURN_RECEIVE:
			if receipt_at_start and warehouse.receiving_handoff().is_empty():
				_order = {}

# Real orders alone authorize drone pickup. The controlled logistics fixture
# cannot be used to repair a fault. Repeated same-procedure diagnosis may
# refresh before dispatch; lock its received acquisition identity at pickup.
func is_repair_order() -> bool:
	return not _order.is_empty() and _order.diagnosis_at >= 0

# Pure allocation readiness. A shared pickup creates a fresh cargo serial;
# the residual container retains its original shipment serial.
func can_pickup(job: Dictionary, requirement: Dictionary) -> bool:
	if not is_repair_order() or _order.phase != STAGED or _order.cancel_requested or _order.supply_source != Logistics.SOURCE_ORDINARY or job.is_empty() or requirement.is_empty():
		return false
	if job.get("lot_serial") != _order.serial or job.get("category") != _order.category or job.get("category") != requirement.get("category") or job.get("units") != requirement.get("units") or job.get("diagnosis_at", -1) > requirement.get("diagnosis_at", -1) or job.get("id") in _order.canceled_jobs or (is_shared_shipment() and _next_serial >= SERIAL_LIMIT):
		return false
	for entry in _order.manifest:
		if entry.job_id == job.id and entry.units == job.units:
			return true
	return false

# Run in stable authorization order at a single solved receipt boundary.
# The request callback must return an actual newly assigned fleet mission
# (or {}), after revalidating its owner-specific work authorization.
func dispatch_allocations(jobs: Array[Dictionary], requirement_for: Callable, request: Callable, warehouse: Warehouse) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for job in jobs:
		if not has_order() or _order.phase != STAGED:
			break
		var requirement: Dictionary = requirement_for.call(job.target)
		if not can_pickup(job, requirement):
			continue
		var assigned: Dictionary = request.call(job)
		if assigned.is_empty():
			continue
		var cargo := _pickup_allocation(job, requirement, assigned, jobs, warehouse)
		assert(not cargo.is_empty(), "Assigned drone must receive its exact staged allocation")
		if not cargo.is_empty():
			result.append(cargo)
	return result

func _pickup_allocation(job: Dictionary, requirement: Dictionary, assigned: Dictionary, jobs: Array[Dictionary], warehouse: Warehouse) -> Dictionary:
	if not can_pickup(job, requirement) or assigned.get("order", 0) <= 0 or String(assigned.get("drone", "")).is_empty():
		return {}
	# Keep the original serial for a final singleton. Earlier allocations
	# acquire distinct serials from the same monotonic source.
	var serial: int = _order.serial
	if is_shared_shipment():
		serial = _next_serial
		_next_serial += 1
	var cargo := {"serial": serial, "shipment_serial": _order.shipment_serial, "target": job.target, "category": job.category, "units": job.units, "phase": CARRIED, "remaining": 0, "cancel_requested": false, "diagnosis_at": requirement.diagnosis_at, "service_order": assigned.order, "drone": assigned.drone, "supply_source": Logistics.SOURCE_ORDINARY, "job_id": job.id, "manifest": [{"job_id": job.id, "units": job.units}], "canceled_jobs": []}
	for i in range(_order.manifest.size()):
		if _order.manifest[i].job_id == job.id:
			_order.manifest.remove_at(i)
			break
	_order.units -= int(job.units)
	if _order.manifest.is_empty():
		assert(_order.units == 0)
		_order = {}
		return cargo
	# The residual record's legacy anchor follows its first remaining
	# allocation, including canceled allocations that still have custody.
	var first_id: int = _order.manifest[0].job_id
	for remaining_job in jobs:
		if remaining_job.id == first_id:
			_order.job_id = first_id
			_order.target = remaining_job.target
			_order.diagnosis_at = remaining_job.diagnosis_at
			break
	assert(_order.job_id == first_id)
	if _order.canceled_jobs.size() == _order.manifest.size():
		if _order.manifest.size() == 1:
			_order.canceled_jobs.clear()
		var canceled := request_cancel(warehouse)
		assert(canceled, "Orphaned residual must enter physical return path")
	return cargo

func has_order() -> bool:
	return not _order.is_empty()

func job_id() -> int:
	return int(_order.get("job_id", 0))

func lot_serial() -> int:
	return int(_order.get("serial", 0))

func next_serial() -> int:
	return _next_serial

# The station coordinates one monotonic serial space across both lanes.
# Synchronize only after a validated launch, never on a preview.
func advance_serial_to(serial: int) -> void:
	assert(serial >= _next_serial and serial <= SERIAL_LIMIT)
	_next_serial = serial

func can_cancel_uncommitted(warehouse: Warehouse) -> bool:
	return has_order() and _order.phase == WAIT and warehouse.can_cancel_uncommitted_outbound(_order.category, _order.units)

func allocation_canceled(id: int) -> bool:
	return includes_job(id) and (_order.cancel_requested or id in _order.canceled_jobs)

func adopt_assignment(record: Dictionary) -> void:
	assert(_order.is_empty() and record.get("phase") == CARRIED and record.get("supply_source") == Logistics.SOURCE_ORDINARY)
	_order = record
	_next_serial = int(record.serial) + 1

# An independently returned lot waits at its reserved passive bay cargo
# position until the separate return carrier is free. No powered transfer
# occurs at bay arrival.
func park_failed_assignment(mission_exists: bool) -> void:
	if _order.is_empty() or _order.phase != FAILED_RETURN or mission_exists:
		return
	_order.phase = RETURN_WAIT
	_order.remaining = 0
	# Keep the original drone and mission identity while it holds cargo.

func accept_parked_return(record: Dictionary) -> bool:
	if has_order() or record.get("phase") != RETURN_WAIT or int(record.get("serial", 0)) >= _next_serial:
		return false
	_order = record
	_order.phase = RETURN_PREPARE
	_order.remaining = RECEIPT_SECONDS
	return true

# A fully canceled, received repair shipment can leave the inbound
# position at the next return-lane admission boundary. No powered work
# or transit is spent by the custody transfer itself.
func take_received_return() -> Dictionary:
	if not is_repair_order() or _order.phase != RETURN_PREPARE or _order.remaining != RECEIPT_SECONDS or not _order.cancel_requested:
		return {}
	var record := _order
	_order = {}
	record.phase = RETURN_WAIT
	record.remaining = 0
	return record

func take_parked_return() -> Dictionary:
	if _order.is_empty() or _order.phase != RETURN_WAIT:
		return {}
	var record := _order
	_order = {}
	return record

# Return only canceled allocations that are physically received or
# unused cargo from a completed sortie. Do not remove committed transit.
func return_candidates() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not is_repair_order() or _order.supply_source != Logistics.SOURCE_ORDINARY or _order.phase not in [STAGED, RETURN_PREPARE, RETURN_WAIT]:
		return result
	if _order.phase == RETURN_PREPARE and _order.remaining != RECEIPT_SECONDS:
		return result
	for entry in _order.manifest:
		if allocation_canceled(entry.job_id):
			result.append({"job_id": entry.job_id, "category": _order.category, "units": entry.units})
	return result

# Caller admits the exact whole allocation to restock/depot first.
# Once unloaded, the job is no longer needed for physical custody.
func release_return_allocation(id: int, jobs: Array[Dictionary]) -> bool:
	for candidate in return_candidates():
		if candidate.job_id != id:
			continue
		for i in range(_order.manifest.size()):
			if _order.manifest[i].job_id == id:
				_order.manifest.remove_at(i)
				break
		_order.units -= int(candidate.units)
		_order.canceled_jobs.erase(id)
		if _order.manifest.is_empty():
			assert(_order.units == 0)
			_order = {}
			return true
		var first_id: int = _order.manifest[0].job_id
		for job in jobs:
			if job.id == first_id:
				_order.job_id = first_id
				_order.target = job.target
				_order.diagnosis_at = job.diagnosis_at
				break
		assert(_order.job_id == first_id)
		if _order.manifest.size() == 1 and _order.canceled_jobs.size() == 1:
			_order.canceled_jobs.clear()
			_order.cancel_requested = true
			_order.phase = RETURN_PREPARE
			_order.remaining = RECEIPT_SECONDS
		return true
	return false

func target_id() -> String:
	return String(_order.get("target", ""))

func local_delivery_accepted() -> void:
	assert(_order.phase == CARRIED and _order.target == Warehouse.REPLACEMENT_TARGET)
	_order.phase = LOCAL_STAGED

func finish_local_installation() -> void:
	assert(_order.phase == LOCAL_STAGED)
	if _order.drone.is_empty():
		_order = {}
	else:
		_order.phase = LOCAL_CONSUMED

func finish_local_delivery_return(mission_exists: bool) -> void:
	if _order.is_empty() or _order.phase not in [LOCAL_STAGED, LOCAL_CONSUMED] or mission_exists or _order.drone.is_empty():
		return
	if _order.phase == LOCAL_CONSUMED:
		_order = {}
	else:
		_order.drone = ""
		_order.service_order = 0

func matches_requirement(requirement: Dictionary) -> bool:
	return is_repair_order() and not requirement.is_empty() and _order.category == requirement.get("category") and _order.units == requirement.get("units") and _order.diagnosis_at <= int(requirement.get("diagnosis_at", -1))

func work_authorized(target: String, diagnosis_at: int, mission: Dictionary) -> bool:
	return is_repair_order() and _order.phase == CARRIED and _order.target == target and _order.diagnosis_at == diagnosis_at and mission.get("order") == _order.service_order and mission.get("drone") == _order.drone and mission.get("supply_source", Logistics.SOURCE_ORDINARY) == _order.supply_source

func finish_work(success: bool) -> void:
	assert(_order.phase == CARRIED)
	if success:
		# Installation consumes supplies and frees the return claim now,
		# but keep the identity until the repair bay receives its outcome.
		_order.phase = CONSUMED
	else:
		_order.phase = FAILED_RETURN
		_order.cancel_requested = true

# Failed depot delivery returns intact stock at the depot handoff.
# Retain mission identity for the final 30-second approach to the bay.
func finish_depot_return(mission: Dictionary) -> bool:
	if _order.is_empty() or _order.phase != FAILED_RETURN or _order.supply_source != Logistics.SOURCE_DEPOT or mission.get("supply_source") != Logistics.SOURCE_DEPOT or mission.get("order") != _order.service_order or mission.get("drone") != _order.drone:
		return false
	_depot_returned += int(_order.units)
	_order.phase = DEPOT_RETURNED
	return true

# Rack placement spends the exact existing external return claim at
# the direct handoff. No receiver, handler, MAT-01 or reclamation gate.
func finish_rack_return(warehouse: Warehouse, mission: Dictionary) -> bool:
	if _order.is_empty() or _order.phase != FAILED_RETURN or _order.supply_source != Logistics.SOURCE_RACK or mission.get("supply_source") != Logistics.SOURCE_RACK or mission.get("order") != _order.service_order or mission.get("drone") != _order.drone:
		return false
	if not warehouse.restock_emergency(_order.category, _order.units):
		return false
	_order.phase = RACK_RETURNED
	return true

# Ordinary cargo drops at MAT-01; emergency cargo has already returned.
func finish_failed_return(mission_exists: bool) -> void:
	if _order.is_empty() or _order.phase not in [FAILED_RETURN, DEPOT_RETURNED, RACK_RETURNED] or mission_exists:
		return
	if _order.supply_source != Logistics.SOURCE_ORDINARY:
		var returned := DEPOT_RETURNED if _order.supply_source == Logistics.SOURCE_DEPOT else RACK_RETURNED
		assert(_order.phase == returned, "Emergency return must precede bay arrival")
		if _order.phase == returned:
			_order = {}
		return
	_order.phase = RETURN_PREPARE
	_order.remaining = RECEIPT_SECONDS
	_order.service_order = 0
	_order.drone = ""

func receive_outcome(report: Dictionary) -> void:
	if not _order.is_empty() and _order.phase == CONSUMED and report.get("order") == _order.service_order and report.get("drone") == _order.drone and report.get("target") == _order.target and report.get("kind") == "REPAIR" and report.get("success") == true:
		_order = {}

func cargo_drone() -> String:
	return String(_order.get("drone", ""))

func live_order_status() -> String:
	return String(_order.get("phase", ""))

# Call only through the MAT-01 reporting gate. No hidden inventory access.
func reading(repair_reporting: bool = false) -> Dictionary:
	if _order.is_empty():
		return {}
	var result := _order.duplicate(true)
	# MAT-01 knows its supplies have departed, not the unreceived result
	# of the field procedure. The repair bay is the evidence path.
	if _order.phase in [EMERGENCY_PICKUP, CARRIED, CONSUMED, FAILED_RETURN, DEPOT_RETURNED, RACK_RETURNED]:
		result["phase"] = "REPAIR DISPATCHED" if not repair_reporting or _order.phase == CONSUMED else _order.phase
		result.erase("cancel_requested")
	result["staged"] = _order.units if _order.phase in [STAGED, RETURN_PREPARE] else 0
	# The local dock is a separate reporting path. MAT cannot expose its
	# installation outcome or the field handoff as its own live telemetry.
	if _order.phase in [LOCAL_STAGED, LOCAL_CONSUMED]:
		result["phase"] = "DELIVERY DISPATCHED"
		result.erase("cancel_requested")
	if _order.phase not in [TRANSIT, RECEIVE, RETURN_PREPARE, RETURN_TRANSIT]:
		result.erase("remaining")
	return result

func export_state() -> Dictionary:
	return {"next_serial": _next_serial, "order": _order.duplicate(true), "depot_input": _depot_input, "depot_returned": _depot_returned}

# Validate against the already detached/restored warehouse owner.
func restore_state(snapshot: Dictionary, warehouse: Warehouse, target: String, enabled: bool, detached: bool = false, lane: String = "") -> bool:
	if snapshot.size() != 4 or not snapshot.get("next_serial") is int or snapshot.next_serial < 1 or snapshot.next_serial > SERIAL_LIMIT or not snapshot.get("order") is Dictionary:
		return false
	if not snapshot.get("depot_input") is int or not snapshot.get("depot_returned") is int or snapshot.depot_input < 0 or snapshot.depot_returned < 0 or snapshot.depot_returned > snapshot.depot_input or snapshot.depot_input > (snapshot.next_serial - 1) * Warehouse.REPLACEMENT_UNITS or snapshot.depot_input % Warehouse.REPLACEMENT_UNITS != 0 or snapshot.depot_returned % Warehouse.REPLACEMENT_UNITS != 0 or (not enabled and snapshot.depot_input != 0):
		return false
	var order: Dictionary = snapshot.order
	var claim := warehouse.dispatch_handoff()
	if order.is_empty():
		if lane not in ["emergency", "return"] and claim.has("recipient_serial"):
			return false
	else:
		if not enabled or order.size() != 15 or not order.get("diagnosis_at") is int or order.diagnosis_at < -1 or not order.get("job_id") is int or order.job_id < 0 or order.job_id >= SERIAL_LIMIT or (order.diagnosis_at >= 0) != (order.job_id > 0) or not order.get("service_order") is int or not order.get("drone") is String or not order.get("cancel_requested") is bool or not order.get("serial") is int or order.serial >= snapshot.next_serial or order.serial < 1 or not order.get("shipment_serial") is int or order.shipment_serial < 1 or order.shipment_serial > order.serial or order.get("target") not in [target, Warehouse.REPLACEMENT_TARGET] or order.get("category") not in Inventory.CATEGORIES or not order.get("units") is int or order.units < 1 or order.units > MAX_UNITS or not order.get("remaining") is int:
			return false
		var phase: Variant = order.get("phase")
		var source: Variant = order.get("supply_source")
		if detached and (source != Logistics.SOURCE_ORDINARY or phase not in [CARRIED, FAILED_RETURN, CONSUMED, LOCAL_STAGED, LOCAL_CONSUMED, RETURN_WAIT] or order.job_id <= 0):
			return false
		if not detached and lane != "emergency" and phase == RETURN_WAIT:
			return false
		if not order.get("manifest") is Array or not order.get("canceled_jobs") is Array:
			return false
		var previous_id := 0
		var total := 0
		var manifest_ids: Array = []
		for entry in order.manifest:
			if not entry is Dictionary or entry.size() != 2 or not entry.get("job_id") is int or entry.job_id <= previous_id or entry.job_id >= SERIAL_LIMIT or not entry.get("units") is int or entry.units <= 0 or entry.units > MAX_UNITS:
				return false
			previous_id = entry.job_id
			total += int(entry.units)
			manifest_ids.append(entry.job_id)
		if order.job_id == 0:
			if not manifest_ids.is_empty() or not order.canceled_jobs.is_empty():
				return false
		elif manifest_ids.is_empty() or manifest_ids[0] != order.job_id or total != order.units:
			return false
		var canceled_ids: Array = []
		for id in order.canceled_jobs:
			if not id is int or id not in manifest_ids or id in canceled_ids:
				return false
			canceled_ids.append(id)
		if manifest_ids.size() > 1:
			if source != Logistics.SOURCE_ORDINARY or phase not in [WAIT, PREPARE, TRANSIT, RECEIVE, STAGED, RETURN_PREPARE, RETURN_TRANSIT, RETURN_RECEIVE] or (canceled_ids.size() == manifest_ids.size()) != order.cancel_requested:
				return false
		elif not canceled_ids.is_empty():
			return false
		if source not in [Logistics.SOURCE_ORDINARY, Logistics.SOURCE_RACK, Logistics.SOURCE_DEPOT]:
			return false
		if order.shipment_serial != order.serial and (source != Logistics.SOURCE_ORDINARY or phase in [WAIT, PREPARE, TRANSIT, RECEIVE, STAGED] or order.manifest.size() != 1):
			return false
		if lane == "emergency" and (source == Logistics.SOURCE_ORDINARY or phase not in [EMERGENCY_PICKUP, CARRIED, FAILED_RETURN, DEPOT_RETURNED, RACK_RETURNED, LOCAL_STAGED, LOCAL_CONSUMED]):
			return false
		if lane == "ordinary" and (source != Logistics.SOURCE_ORDINARY or (order.job_id > 0 and (phase in [RETURN_TRANSIT, RETURN_RECEIVE] or (phase == RETURN_PREPARE and order.remaining != RECEIPT_SECONDS)))):
			return false
		if lane == "return" and (source != Logistics.SOURCE_ORDINARY or order.job_id <= 0 or phase not in [RETURN_PREPARE, RETURN_TRANSIT, RETURN_RECEIVE]):
			return false
		if source != Logistics.SOURCE_ORDINARY and (order.target != Warehouse.REPLACEMENT_TARGET or order.category != Warehouse.REPLACEMENT_CATEGORY or order.units != Warehouse.REPLACEMENT_UNITS or phase not in [EMERGENCY_PICKUP, CARRIED, FAILED_RETURN, DEPOT_RETURNED, RACK_RETURNED, LOCAL_STAGED, LOCAL_CONSUMED]):
			return false
		if source == Logistics.SOURCE_DEPOT:
			if phase == RACK_RETURNED or (phase == EMERGENCY_PICKUP and snapshot.depot_input > (order.serial - 1) * Warehouse.REPLACEMENT_UNITS) or (phase not in [EMERGENCY_PICKUP, DEPOT_RETURNED] and snapshot.depot_input - snapshot.depot_returned < order.units) or (phase == DEPOT_RETURNED and snapshot.depot_returned < order.units):
				return false
		elif phase == DEPOT_RETURNED or (source == Logistics.SOURCE_ORDINARY and phase in [EMERGENCY_PICKUP, RACK_RETURNED]):
			return false
		if phase not in [WAIT, PREPARE, TRANSIT, RECEIVE, STAGED, RETURN_WAIT, RETURN_PREPARE, RETURN_TRANSIT, RETURN_RECEIVE, EMERGENCY_PICKUP, CARRIED, FAILED_RETURN, DEPOT_RETURNED, RACK_RETURNED, CONSUMED, LOCAL_STAGED, LOCAL_CONSUMED]:
			return false
		if (phase in [RETURN_WAIT, RETURN_PREPARE, RETURN_TRANSIT, RETURN_RECEIVE, FAILED_RETURN, DEPOT_RETURNED, RACK_RETURNED] and not order.cancel_requested) or (phase in [STAGED, EMERGENCY_PICKUP, CARRIED, CONSUMED, LOCAL_STAGED, LOCAL_CONSUMED] and order.cancel_requested):
			return false
		if (phase in [EMERGENCY_PICKUP, LOCAL_STAGED, LOCAL_CONSUMED] and order.target != Warehouse.REPLACEMENT_TARGET) or (phase == CONSUMED and order.target != target) or (order.target == Warehouse.REPLACEMENT_TARGET and order.diagnosis_at < 0):
			return false
		if phase in [EMERGENCY_PICKUP, CARRIED, FAILED_RETURN, DEPOT_RETURNED, RACK_RETURNED, CONSUMED, LOCAL_CONSUMED, RETURN_WAIT] or (phase == LOCAL_STAGED and not order.drone.is_empty()):
			if order.diagnosis_at < 0 or order.service_order <= 0 or order.drone.is_empty():
				return false
		elif order.service_order != 0 or not order.drone.is_empty():
			return false
		var maximum := TRANSIT_SECONDS if phase in [TRANSIT, RETURN_TRANSIT] else (RECEIPT_SECONDS if phase in [RECEIVE, RETURN_PREPARE] else 0)
		if order.remaining < (1 if maximum > 0 else 0) or order.remaining > maximum:
			return false
		if not detached and lane not in ["emergency", "return"]:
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
	if detached:
		if order.is_empty() or order.manifest.size() != 1 or snapshot.depot_input != 0 or snapshot.depot_returned != 0:
			return false
		_order = order.duplicate(true)
		_next_serial = snapshot.next_serial
		return true
	if lane in ["ordinary", "return"] and (snapshot.depot_input != 0 or snapshot.depot_returned != 0):
		return false
	if lane not in ["ordinary", "return"]:
		var emergency := warehouse.emergency_claim()
		if not order.is_empty() and order.phase == EMERGENCY_PICKUP and order.supply_source == Logistics.SOURCE_RACK:
			if emergency != {"category": order.category, "units": order.units, "recipient_serial": order.serial}:
				return false
		elif not emergency.is_empty():
			return false
	var receipt := warehouse.receiving_handoff()
	if lane not in ["emergency", "ordinary", "return"] and receipt.get("source_kind") == "material_return":
		if order.is_empty() or order.phase != RETURN_RECEIVE or receipt != {"category": order.category, "units": order.units, "source_serial": order.serial, "source_kind": "material_return"}:
			return false
	_next_serial = snapshot.next_serial
	_depot_input = snapshot.depot_input
	_depot_returned = snapshot.depot_returned
	_order = order.duplicate(true)
	return true
