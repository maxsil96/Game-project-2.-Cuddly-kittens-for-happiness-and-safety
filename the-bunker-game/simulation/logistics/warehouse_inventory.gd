extends RefCounted
## Physical warehouse custody and commitments. Only the warehouse
## equipment owner may invoke these transitions at authorized work boundaries.
## This ledger has no clock, power solver, equipment diagnosis or UI access.
const CATEGORIES := ["ELECTRICAL", "ELECTRONIC", "MECHANICAL", "STRUCTURAL"]
const HANDLERS := ["HND-01", "HND-02"]
const CAPACITY := 100
const INITIAL_STOCK := 80
const STAGING_CAPACITY := 40
const HANDLER_CAPACITY := 20
const INBOUND := "INBOUND"
const OUTBOUND := "OUTBOUND"

var _state: Dictionary

func _init() -> void:
	_state = {"stored": _counts(INITIAL_STOCK), "receiving": _counts(0),
		"dispatch": _counts(0), "handlers": {}, "receipt": {}, "release": {}, "emergency": {}}

static func _counts(amount: int) -> Dictionary:
	var result := {}
	for category in CATEGORIES:
		result[category] = amount
	return result

static func _total(counts: Dictionary) -> int:
	var result := 0
	for category in CATEGORIES:
		result += int(counts[category])
	return result

static func _job_units(job: Dictionary, category: String) -> int:
	if job.is_empty():
		return 0
	if job.get("source_kind") == "material_return_mixed":
		return int(job.counts.get(category, 0))
	return int(job.units) if job.category == category else 0

# A reservation is a claim, not additional physical custody.
static func _reserved_source(state: Dictionary, direction: String, category: String) -> int:
	var result := 0
	for job in state.handlers.values():
		if job.direction == direction and job.category == category and not job.picked:
			result += int(job.units)
	return result

static func _carried(state: Dictionary, direction: String, category: String) -> int:
	var result := 0
	for job in state.handlers.values():
		if job.direction == direction and job.category == category and job.picked:
			result += int(job.units)
	return result

static func _storage_charge(state: Dictionary, category: String) -> int:
	# Outbound custody still charges the originating rack until release.
	return int(state.stored[category]) + int(state.dispatch[category]) + _carried(state, OUTBOUND, category)

static func _inbound_commitment(state: Dictionary, category: String) -> int:
	return int(state.receiving[category]) + _carried(state, INBOUND, category) + _job_units(state.receipt, category)

static func _receiving_charge(state: Dictionary) -> int:
	var receipt: Dictionary = state.receipt
	return _total(state.receiving) + (0 if receipt.is_empty() else int(receipt.units))

static func _dispatch_charge(state: Dictionary) -> int:
	var result := _total(state.dispatch)
	for job in state.handlers.values():
		if job.direction == OUTBOUND:
			result += int(job.units)
	return result

# Narrow read-only queries for the machinery owner. Claims and cargo are
# derived from the two bounded handler slots; no detached full-state copy.
func available_receiving(category: String) -> int:
	if category not in CATEGORIES:
		return 0
	return int(_state.receiving[category]) - _reserved_source(_state, INBOUND, category)

func outbound_committed(category: String) -> int:
	if category not in CATEGORIES:
		return 0
	var result := int(_state.dispatch[category])
	for job in _state.handlers.values():
		if job.direction == OUTBOUND and job.category == category:
			result += int(job.units)
	return result

# Counts accepted rack-bound material exactly once across receipt,
# staging and picked handler custody. Reserved source stock is not cargo.
func inbound_committed(category: String) -> int:
	return _inbound_commitment(_state, category) if category in CATEGORIES else 0

func dispatch_space() -> int:
	return STAGING_CAPACITY - _dispatch_charge(_state)

func handler_job(handler: String) -> Dictionary:
	return _state.handlers.get(handler, {}).duplicate()

func handoff_job(receiving: bool) -> Dictionary:
	var job: Dictionary = _state.receipt if receiving else _state.release
	return job.duplicate(true)

func production_allowance(category: String) -> int:
	if category not in CATEGORIES:
		return 0
	return CAPACITY - _storage_charge(_state, category) - _inbound_commitment(_state, category)

func physical_stored(category: String) -> int:
	return int(_state.stored[category]) if category in CATEGORIES else 0

# Isolated developer fixtures cannot rewrite committed cargo.
func set_stored_for_scenario(category: String, units: int) -> bool:
	if category not in CATEGORIES or units < 0 or units > CAPACITY or not _state.handlers.is_empty() or not _state.receipt.is_empty() or not _state.release.is_empty() or not _state.emergency.is_empty() or _total(_state.receiving) != 0 or _total(_state.dispatch) != 0:
		return false
	_state.stored[category] = units
	return true

func available_stored(category: String) -> int:
	if category not in CATEGORIES:
		return 0
	return int(_state.stored[category]) - _reserved_source(_state, OUTBOUND, category) - _job_units(_state.emergency, category)

# The exceptional service-access path does not use a rack, handler or
# dispatch-machine capability gate. Reserve real uncommitted rack stock.
func emergency_claim() -> Dictionary:
	return _state.emergency.duplicate()

func reserve_emergency(category: String, units: int, serial: int) -> bool:
	if category not in CATEGORIES or units <= 0 or units > HANDLER_CAPACITY or serial <= 0 or serial >= 2147483647 or not _state.emergency.is_empty() or units > available_stored(category):
		return false
	_state.emergency = {"category": category, "units": units, "recipient_serial": serial}
	return true

func complete_emergency(expected: Dictionary) -> bool:
	if expected.is_empty() or _state.emergency != expected:
		return false
	_state.stored[expected.category] -= expected.units
	_state.emergency = {}
	return true

# Direct emergency placement spends the station's existing external
# return-capacity claim, not a powered receiver reservation. The caller
# validates the matching sortie/cargo before this physical transition.
func restock_emergency(category: String, units: int) -> bool:
	if category not in CATEGORIES or units <= 0 or units > HANDLER_CAPACITY or units > production_allowance(category):
		return false
	_state.stored[category] += units
	return true

# One receiving handoff at a time. The material still belongs to the source
# until completion; the reservation charges both receiving and rack capacity.
func reserve_receipt(category: String, units: int, source_serial: int = 0, source_kind: String = "") -> bool:
	if source_kind != "" and (source_kind != "material_return" or source_serial <= 0):
		return false
	if category not in CATEGORIES or units <= 0 or units > STAGING_CAPACITY or not _state.receipt.is_empty() or source_serial < 0 or source_serial >= 2147483647:
		return false
	if units > production_allowance(category) or units > STAGING_CAPACITY - _receiving_charge(_state):
		return false
	_state.receipt = {"category": category, "units": units}
	# A tagged receipt belongs to exactly one external reclamation cargo.
	# Legacy independent scenario receipts have no source serial.
	if source_serial > 0:
		_state.receipt["source_serial"] = source_serial
		if not source_kind.is_empty():
			_state.receipt["source_kind"] = source_kind
	return true

# Reserve a whole mixed return container atomically. The warehouse
# handles category sorting from its existing receiving buffer.
func reserve_mixed_return(counts: Dictionary, serial: int) -> bool:
	if not _state.receipt.is_empty() or serial <= 0 or serial >= 2147483647 or counts.is_empty():
		return false
	var total := 0
	for category in counts:
		if category not in CATEGORIES or not counts[category] is int or counts[category] <= 0 or counts[category] > production_allowance(category):
			return false
		total += int(counts[category])
	if total > HANDLER_CAPACITY or total > STAGING_CAPACITY - _receiving_charge(_state):
		return false
	_state.receipt = {"category": "MIXED", "units": total, "counts": counts.duplicate(), "source_serial": serial, "source_kind": "material_return_mixed"}
	return true

func cancel_receipt() -> bool:
	if _state.receipt.is_empty():
		return false
	_state.receipt = {}
	return true

func complete_receipt() -> bool:
	var job: Dictionary = _state.receipt
	if job.is_empty():
		return false
	if job.get("source_kind") == "material_return_mixed":
		for category in job.counts:
			_state.receiving[category] += int(job.counts[category])
	else:
		_state.receiving[job.category] += job.units
	_state.receipt = {}
	return true

# A single-category batch per handler. Inbound shelf capacity was committed
# at receipt. Outbound dispatch capacity is committed at task reservation.
func reserve_handler(handler: String, direction: String, category: String, units: int) -> bool:
	if handler not in HANDLERS or direction not in [INBOUND, OUTBOUND] or category not in CATEGORIES:
		return false
	if units <= 0 or units > HANDLER_CAPACITY or _state.handlers.has(handler):
		return false
	if direction == INBOUND:
		if units > int(_state.receiving[category]) - _reserved_source(_state, INBOUND, category):
			return false
	else:
		if units > available_stored(category) or units > STAGING_CAPACITY - _dispatch_charge(_state):
			return false
	_state.handlers[handler] = {"direction": direction, "category": category, "units": units, "picked": false}
	return true

# A pre-pickup cancellation releases claims. Loaded tasks cannot be
# canceled by dropping custody; retain them until placement or a separately
# designed, explicit cargo recovery transition.
func cancel_handler(handler: String) -> bool:
	if not _state.handlers.has(handler) or _state.handlers[handler].picked:
		return false
	_state.handlers.erase(handler)
	return true

func pickup(handler: String) -> bool:
	var job: Dictionary = _state.handlers.get(handler, {})
	if job.is_empty() or job.picked:
		return false
	var source: Dictionary = _state.receiving if job.direction == INBOUND else _state.stored
	source[job.category] -= job.units
	job.picked = true
	return true

func place(handler: String) -> bool:
	var job: Dictionary = _state.handlers.get(handler, {})
	if job.is_empty() or not job.picked:
		return false
	var destination: Dictionary = _state.stored if job.direction == INBOUND else _state.dispatch
	destination[job.category] += job.units
	_state.handlers.erase(handler)
	return true

# One dispatch handoff at a time. Cargo remains in staging until physical
# acceptance by the next owner; the originating rack charge is retired then.
func reserve_release(category: String, units: int, recipient_serial: int = 0) -> bool:
	if category not in CATEGORIES or units <= 0 or units > STAGING_CAPACITY or not _state.release.is_empty() or recipient_serial < 0 or recipient_serial >= 2147483647:
		return false
	if units > int(_state.dispatch[category]):
		return false
	_state.release = {"category": category, "units": units}
	if recipient_serial > 0:
		_state.release["recipient_serial"] = recipient_serial
	return true

func cancel_release() -> bool:
	if _state.release.is_empty():
		return false
	_state.release = {}
	return true

func complete_release(expected: Dictionary = {}) -> bool:
	var job: Dictionary = _state.release
	if job.is_empty():
		return false
	# Tagged cargo may only leave custody at the matching recipient
	# acceptance boundary. Untagged fixture releases retain their old API.
	if job.has("recipient_serial") and job != expected:
		return false
	if not expected.is_empty() and job != expected:
		return false
	_state.dispatch[job.category] -= job.units
	_state.release = {}
	return true

# Detached physical snapshot for owner persistence and tests, NOT an
# instrument reading. Reporting/access gates belong to the equipment owner.
func export_state() -> Dictionary:
	return _state.duplicate(true)

static func _valid_counts(value: Variant) -> bool:
	if not value is Dictionary or value.size() != CATEGORIES.size():
		return false
	for category in CATEGORIES:
		var amount: Variant = value.get(category)
		if not amount is int or amount < 0 or amount > CAPACITY:
			return false
	return true

static func _valid_transfer(value: Variant, receiving: bool = false) -> bool:
	if not value is Dictionary:
		return false
	if value.is_empty():
		return true
	if receiving and value.get("source_kind") == "material_return_mixed":
		if value.size() != 5 or value.get("category") != "MIXED" or not value.get("source_serial") is int or value.source_serial <= 0 or value.source_serial >= 2147483647 or not value.get("counts") is Dictionary or not value.get("units") is int:
			return false
		var total := 0
		for category in value.counts:
			if category not in CATEGORIES or not value.counts[category] is int or value.counts[category] <= 0 or value.counts[category] > HANDLER_CAPACITY:
				return false
			total += int(value.counts[category])
		return total == value.units and total > 0 and total <= HANDLER_CAPACITY
	if value.get("category") not in CATEGORIES or not value.get("units") is int or value.units <= 0 or value.units > STAGING_CAPACITY:
		return false
	if value.size() == 2:
		return true
	var identity := "source_serial" if receiving else "recipient_serial"
	if not value.get(identity) is int or value[identity] <= 0 or value[identity] >= 2147483647:
		return false
	return value.size() == 3 or (receiving and value.size() == 4 and value.get("source_kind") == "material_return")

static func _valid_state(state: Dictionary) -> bool:
	if state.size() != 7:
		return false
	for key in ["stored", "receiving", "dispatch"]:
		if not _valid_counts(state.get(key)):
			return false
	if not _valid_transfer(state.get("receipt"), true) or not _valid_transfer(state.get("release")) or not _valid_transfer(state.get("emergency")):
		return false
	var emergency: Dictionary = state.emergency
	if not emergency.is_empty() and (not emergency.has("recipient_serial") or emergency.units > HANDLER_CAPACITY):
		return false
	var handlers: Variant = state.get("handlers")
	if not handlers is Dictionary or handlers.size() > HANDLERS.size():
		return false
	for handler in handlers:
		if handler not in HANDLERS:
			return false
		var job: Variant = handlers[handler]
		if not job is Dictionary or job.size() != 4:
			return false
		if job.get("direction") not in [INBOUND, OUTBOUND] or job.get("category") not in CATEGORIES:
			return false
		if not job.get("units") is int or job.units <= 0 or job.units > HANDLER_CAPACITY or not job.get("picked") is bool:
			return false
	if _receiving_charge(state) > STAGING_CAPACITY or _dispatch_charge(state) > STAGING_CAPACITY:
		return false
	for category in CATEGORIES:
		if _storage_charge(state, category) + _inbound_commitment(state, category) > CAPACITY:
			return false
		if _reserved_source(state, INBOUND, category) > int(state.receiving[category]):
			return false
		if _reserved_source(state, OUTBOUND, category) + _job_units(emergency, category) > int(state.stored[category]):
			return false
		if _job_units(state.release, category) > int(state.dispatch[category]):
			return false
	return true

# Reject invalid or overcommitted data without modifying the live ledger.
func restore_state(snapshot: Dictionary) -> bool:
	if not _valid_state(snapshot):
		return false
	_state = snapshot.duplicate(true)
	return true
