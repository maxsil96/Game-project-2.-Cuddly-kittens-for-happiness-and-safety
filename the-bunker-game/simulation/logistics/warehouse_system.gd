extends RefCounted
## Standalone timed warehouse owner. Station integration is a later increment.
## The caller reconciles at coherent boundaries, solves the requested loads,
## then advances one elapsed second with the actual delivered allocation.
const Inventory = preload("res://simulation/logistics/warehouse_inventory.gd")
const RECEIVING := "RCV-01"
const DISPATCH := "DSP-01"
const CONSUMERS := ["HND-01", "HND-02", RECEIVING, DISPATCH]
const SUPPLY_EPS := 0.0000001
const POSITION_SECONDS := 5
var _inventory := Inventory.new()
var _demand: Dictionary = {}
var _enabled: Dictionary = {}
var _operable: Dictionary = {}
var _accessible: Dictionary = {}
# Timers contain remaining active seconds for the current phase only.
var _timers: Dictionary = {}
var _outbound_streak := 0
var _dirty := true
var _last_ready: Array = []

func _init() -> void:
	for category in Inventory.CATEGORIES:
		_demand[category] = 0
		_accessible[category] = true
	for id in CONSUMERS:
		_enabled[id] = true
		_operable[id] = true

static func handoff_seconds(units: int) -> int:
	return 5 + ceili(float(units) / 4.0)

func _usable(id: String) -> bool:
	return _enabled[id] and _operable[id]

# Scenario inputs only until validated station commands and equipment faults
# exist. They do not consume material or advance time.
func set_enabled(id: String, enabled: bool) -> bool:
	if id not in CONSUMERS:
		return false
	_enabled[id] = enabled
	_dirty = true
	return true

func set_operable_for_scenario(id: String, operable: bool) -> bool:
	if id not in CONSUMERS:
		return false
	_operable[id] = operable
	_dirty = true
	return true

func set_accessible_for_scenario(category: String, accessible: bool) -> bool:
	if category not in Inventory.CATEGORIES:
		return false
	_accessible[category] = accessible
	_dirty = true
	return true

func begin_receipt(category: String, units: int) -> bool:
	if not _usable(RECEIVING) or not _inventory.reserve_receipt(category, units):
		return false
	_timers[RECEIVING] = handoff_seconds(units)
	_dirty = true
	return true

# Bounded aggregate demand for a single abstract external sink. Future
# multi-recipient orders must not use this as an identity/authorization model.
func request_outbound(category: String, units: int) -> bool:
	if category not in Inventory.CATEGORIES or units <= 0 or units > Inventory.CAPACITY - int(_demand[category]):
		return false
	_demand[category] += units
	_dirty = true
	return true

func begin_release(category: String, units: int) -> bool:
	if not _usable(DISPATCH) or not _inventory.reserve_release(category, units):
		return false
	_timers[DISPATCH] = handoff_seconds(units)
	_dirty = true
	return true

func cancel_unpicked(handler: String) -> bool:
	if not _inventory.cancel_handler(handler):
		return false
	_timers.erase(handler)
	_dirty = true
	return true

func cancel_handoff(id: String) -> bool:
	if id not in [RECEIVING, DISPATCH]:
		return false
	var canceled := _inventory.cancel_receipt() if id == RECEIVING else _inventory.cancel_release()
	if canceled:
		_timers.erase(id)
		_dirty = true
	return canceled

func _candidate(direction: String) -> Dictionary:
	if not _usable(RECEIVING if direction == Inventory.INBOUND else DISPATCH):
		return {}
	for category in Inventory.CATEGORIES:
		if not _accessible[category]:
			continue
		var units := _inventory.available_receiving(category)
		if direction == Inventory.OUTBOUND:
			units = mini(_inventory.available_stored(category), int(_demand[category]) - _inventory.outbound_committed(category))
			units = mini(units, _inventory.dispatch_space())
		units = mini(units, Inventory.HANDLER_CAPACITY)
		if units > 0:
			return {"direction": direction, "category": category, "units": units}
	return {}

# The caller supplies availability for new assignments from the current
# electrical boundary (standby supply or an equivalent explicit capability).
# Already committed tasks are NEVER reassigned on a power change.
func reconcile(ready_handlers: Array) -> void:
	var ready: Array = []
	for id in Inventory.HANDLERS:
		if id in ready_handlers and _usable(id):
			ready.append(id)
	if not _dirty and ready == _last_ready:
		return
	_last_ready = ready
	_dirty = false
	var busy_in := false
	var busy_out := false
	for id in ready:
		var job := _inventory.handler_job(id)
		if not job.is_empty():
			busy_in = busy_in or job.direction == Inventory.INBOUND
			busy_out = busy_out or job.direction == Inventory.OUTBOUND
	for id in ready:
		if _timers.has(id):
			continue
		var inbound := _candidate(Inventory.INBOUND)
		var outbound := _candidate(Inventory.OUTBOUND)
		if inbound.is_empty():
			_outbound_streak = 0
		if inbound.is_empty() and outbound.is_empty():
			break
		var choose_in := outbound.is_empty()
		if not inbound.is_empty() and not outbound.is_empty():
			if ready.size() == 1:
				choose_in = _outbound_streak >= 2
			else:
				# Prefer a direction not already served by a ready handler.
				choose_in = busy_out and not busy_in
		var job: Dictionary = inbound if choose_in else outbound
		if not _inventory.reserve_handler(id, job.direction, job.category, job.units):
			assert(false, "Warehouse candidate lost its reservation")
			return
		_timers[id] = POSITION_SECONDS
		if choose_in:
			_outbound_streak = 0
			busy_in = true
		else:
			if not inbound.is_empty():
				_outbound_streak = mini(2, _outbound_streak + 1)
			busy_out = true

func _phase_available(id: String) -> bool:
	if not _usable(id) or not _timers.has(id):
		return false
	if id in [RECEIVING, DISPATCH]:
		return true
	var job := _inventory.handler_job(id)
	if job.direction == Inventory.INBOUND:
		return _accessible[job.category] if job.picked else _usable(RECEIVING)
	return _usable(DISPATCH) if job.picked else _accessible[job.category]

func requested_kw(id: String) -> float:
	if id not in CONSUMERS or not _usable(id):
		return 0.0
	if _phase_available(id):
		return 5.0 if id in Inventory.HANDLERS else 2.0
	return 1.0 if id in Inventory.HANDLERS else 0.5

# Validate the complete allocation before touching any timers or custody.
# All eligibility and supply checks use the start-of-interval state.
func advance_interval(allocation: Dictionary) -> bool:
	var advancing: Array = []
	for id in CONSUMERS:
		var demand := requested_kw(id)
		var value: Variant = allocation.get(id)
		if not (value is int or value is float) or not is_finite(float(value)) or float(value) < 0.0 or float(value) > demand + SUPPLY_EPS:
			return false
		if _phase_available(id) and float(value) + SUPPLY_EPS >= demand:
			advancing.append(id)
	for id in advancing:
		_timers[id] -= 1
	# Fixed completion order: external acceptance, release, then HND-01/02.
	# Newly admitted or newly unblocked work never consumes the elapsed second.
	for id in [RECEIVING, DISPATCH, "HND-01", "HND-02"]:
		if id not in advancing or int(_timers[id]) != 0:
			continue
		if id == RECEIVING:
			var accepted := _inventory.complete_receipt()
			assert(accepted)
			_timers.erase(id)
		elif id == DISPATCH:
			var job := _inventory.handoff_job(false)
			var released := _inventory.complete_release()
			assert(released)
			_demand[job.category] -= job.units
			_timers.erase(id)
		else:
			var job := _inventory.handler_job(id)
			if not job.picked:
				var picked := _inventory.pickup(id)
				assert(picked)
				_timers[id] = job.units
			else:
				var placed := _inventory.place(id)
				assert(placed)
				_timers.erase(id)
		_dirty = true
	return true

func export_state() -> Dictionary:
	return {"inventory": _inventory.export_state(), "demand": _demand.duplicate(),
		"enabled": _enabled.duplicate(), "operable": _operable.duplicate(),
		"accessible": _accessible.duplicate(), "timers": _timers.duplicate(),
		"outbound_streak": _outbound_streak}

static func _valid_flags(value: Variant, ids: Array) -> bool:
	if not value is Dictionary or value.size() != ids.size():
		return false
	for id in ids:
		if not value.get(id) is bool:
			return false
	return true

func restore_state(state: Dictionary) -> bool:
	if state.size() != 7 or not state.get("inventory") is Dictionary:
		return false
	var candidate := Inventory.new()
	if not candidate.restore_state(state.inventory):
		return false
	if not _valid_flags(state.get("enabled"), CONSUMERS) or not _valid_flags(state.get("operable"), CONSUMERS) or not _valid_flags(state.get("accessible"), Inventory.CATEGORIES):
		return false
	var demand: Variant = state.get("demand")
	var timers: Variant = state.get("timers")
	var streak: Variant = state.get("outbound_streak")
	if not demand is Dictionary or demand.size() != Inventory.CATEGORIES.size() or not timers is Dictionary or not streak is int or streak < 0 or streak > 2:
		return false
	for category in Inventory.CATEGORIES:
		var units: Variant = demand.get(category)
		if not units is int or units < candidate.outbound_committed(category) or units > Inventory.CAPACITY:
			return false
	var active := 0
	for id in CONSUMERS:
		var job: Dictionary = candidate.handler_job(id) if id in Inventory.HANDLERS else candidate.handoff_job(id == RECEIVING)
		if job.is_empty():
			if timers.has(id):
				return false
			continue
		active += 1
		var remaining: Variant = timers.get(id)
		var maximum: int = (int(job.units) if job.picked else POSITION_SECONDS) if id in Inventory.HANDLERS else handoff_seconds(job.units)
		if not remaining is int or remaining <= 0 or remaining > maximum:
			return false
	if active != timers.size():
		return false
	_inventory = candidate
	_demand = demand.duplicate()
	_enabled = state.enabled.duplicate()
	_operable = state.operable.duplicate()
	_accessible = state.accessible.duplicate()
	_timers = timers.duplicate()
	_outbound_streak = streak
	_dirty = true
	_last_ready = []
	return true
