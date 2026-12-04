extends RefCounted
## Timed warehouse owner. No station/UI calls or local electrical solver.
## The caller reconciles at coherent boundaries, solves the requested loads,
## then advances one elapsed second with the actual delivered allocation.
const Inventory = preload("res://simulation/logistics/warehouse_inventory.gd")
const RECEIVING := "RCV-01"
const DISPATCH := "DSP-01"
const DOCKS := ["DCK-01", "DCK-02"]
const ORDINARY_CONSUMERS := ["HND-01", "HND-02", RECEIVING, DISPATCH]
const CONSUMERS := ["HND-01", "HND-02", RECEIVING, DISPATCH, "DCK-01", "DCK-02"]
const RACK_IDS := ["STG-01", "STG-02", "STG-03", "STG-04"]
const DEFAULT_FEEDER := "FDR-03"
const DOCK_STANDBY_KW := 0.5
const DOCK_ACTIVE_KW := 3.0
const RETRIEVAL_SECONDS := 12
const LOCAL_INSPECTION_SECONDS := 5
const LOCAL_REPAIR_SECONDS := 10
const LOCAL_TARGETS := ["HND-01", "HND-02", "DCK-01", "DCK-02"]
const DESCRIPTIONS := {"HND-01": "WAREHOUSE HANDLER 01", "HND-02": "WAREHOUSE HANDLER 02",
	RECEIVING: "WAREHOUSE RECEIVING", DISPATCH: "WAREHOUSE DISPATCH",
	"DCK-01": "WAREHOUSE MAINTENANCE DOCK 01", "DCK-02": "WAREHOUSE MAINTENANCE DOCK 02"}
const SUPPLY_EPS := 0.0000001
const POSITION_SECONDS := 8
const RETURN_SECONDS := 6
const REDEPLOY_SECONDS := 8
const EXTERNAL_HANDOFF_SECONDS := 2
const RECEIVING_LOAD_SECONDS := 2
const DISPATCH_UNLOAD_SECONDS := 2
const RACK_LOAD_SECONDS := 3
const RACK_UNLOAD_SECONDS := 3
var _inventory := Inventory.new()
var _demand: Dictionary = {}
var _enabled: Dictionary = {}
var _operable: Dictionary = {}
var _accessible: Dictionary = {}
# Timers contain remaining active seconds for the current phase only.
var _timers: Dictionary = {}
# Separate operational travel clock; task timers and custody remain frozen during return/redeployment.
var _parking: Dictionary = {}
# Representative diagnosed drive and dock service-mechanism faults. Dock
# controller/telemetry remains independent of its failed service mechanism.
var _faults: Dictionary = {}
var _maintenance: Dictionary = {}
var _outbound_streak := 0
var _dirty := true
var _last_ready: Array = []
var _last_stations: Array = []

func _init() -> void:
	for category in Inventory.CATEGORIES:
		_demand[category] = 0
		_accessible[category] = true
	for id in CONSUMERS:
		_enabled[id] = true
		_operable[id] = true
	for id in LOCAL_TARGETS:
		_faults[id] = false
	for id in Inventory.HANDLERS:
		_parking[id] = {"mode": "PARKED", "remaining": 0, "shutdown": false, "origin": {}}
		_maintenance[id] = {"phase": "IDLE", "remaining": 0}

static func handoff_seconds(_units: int) -> int:
	return EXTERNAL_HANDOFF_SECONDS

# Each custody leg ends in a stationary transfer at its endpoint.
# Remaining time plus the picked flag determines the phase; there is no
# duplicate phase clock or continuous position in the owner.
static func transfer_dwell_seconds(job: Dictionary, picked: bool) -> int:
	if job.direction == Inventory.INBOUND:
		return RACK_UNLOAD_SECONDS if picked else RECEIVING_LOAD_SECONDS
	return DISPATCH_UNLOAD_SECONDS if picked else RACK_LOAD_SECONDS

static func loaded_travel_seconds(units: int) -> int:
	# Loaded traversal has a fixed travel floor and a modest cargo penalty.
	return POSITION_SECONDS + ceili(float(units) / 3.0)

static func handler_leg_seconds(job: Dictionary, picked: bool) -> int:
	return (loaded_travel_seconds(int(job.units)) if picked else POSITION_SECONDS) + transfer_dwell_seconds(job, picked)

static func transfer_phase(job: Dictionary, picked: bool) -> String:
	if job.direction == Inventory.INBOUND:
		return "RACK UNLOAD" if picked else "RCV LOAD"
	return "DSP UNLOAD" if picked else "RACK LOAD"

func _usable(id: String) -> bool:
	return _enabled[id] and _operable[id] and not (id in Inventory.HANDLERS and _faults[id])

static func dock_for_handler(id: String) -> String:
	return DOCKS[Inventory.HANDLERS.find(id)]

static func handler_for_dock(id: String) -> String:
	return Inventory.HANDLERS[DOCKS.find(id)]

# The first representative fault covers work and parked handlers. Faults
# during other movement and authoritative obstructions are a later slice.
# This is a scenario input, not a player command or automatic fault source.
func fail_drive_for_scenario(id: String) -> bool:
	if id not in Inventory.HANDLERS or _faults[id] or _parking[id].mode not in ["WORK", "PARKED"]:
		return false
	_faults[id] = true
	if _parking[id].mode == "WORK":
		_set_motion(id, "RETRIEVE", RETRIEVAL_SECONDS, _task_origin(id))
	else:
		_maintenance[id] = {"phase": "INSPECT", "remaining": LOCAL_INSPECTION_SECONDS}
	_dirty = true
	return true

# External servicing will own actual dock repair; this controlled fixture
# setter is deliberately not available through normal operator commands.
func set_dock_fault_for_scenario(id: String, failed: bool) -> bool:
	if id not in DOCKS:
		return false
	_faults[id] = failed
	_dirty = true
	return true

func _dock_work(id: String) -> bool:
	if not _usable(id) or _faults[id]:
		return false
	var handler := handler_for_dock(id)
	return _faults[handler] and (_parking[handler].mode == "RETRIEVE" or
		(_parking[handler].mode == "PARKED" and _maintenance[handler].phase != "IDLE"))

# Enable intent is exposed through validated station commands; scenario
# capability setters are not. Neither consumes material nor advances time.
func set_enabled(id: String, enabled: bool) -> bool:
	if id not in CONSUMERS:
		return false
	if id in Inventory.HANDLERS:
		var parking: Dictionary = _parking[id]
		if enabled:
			_enabled[id] = true
			parking.shutdown = false
		elif parking.mode == "PARKED":
			_enabled[id] = false
			parking.shutdown = false
		else:
			# Actual isolation happens only on confirmed arrival.
			parking.shutdown = true
	else:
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
	if handler not in Inventory.HANDLERS or _parking[handler].mode in ["REDEPLOY", "RETRIEVE"]:
		return false
	var job := _inventory.handler_job(handler)
	var remaining := int(_timers.get(handler, 0))
	if not _inventory.cancel_handler(handler):
		return false
	if _parking[handler].mode == "WORK":
		_set_motion(handler, "AWAY", 0, {"job": job, "remaining": remaining})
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

func _candidate(direction: String, ready_stations: Array) -> Dictionary:
	var station: String = RECEIVING if direction == Inventory.INBOUND else DISPATCH
	if station not in ready_stations or not _usable(station):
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

func _set_motion(id: String, mode: String, remaining: int = 0, origin: Dictionary = {}) -> void:
	var parking: Dictionary = _parking[id]
	parking.mode = mode
	parking.remaining = remaining
	parking.origin = origin

func _task_origin(id: String) -> Dictionary:
	return {"job": _inventory.handler_job(id), "remaining": int(_timers[id])}

func _start_return(id: String, origin: Dictionary) -> void:
	_set_motion(id, "RETURN", RETURN_SECONDS, origin)

func _endpoint_ready(id: String, ready_stations: Array) -> bool:
	if not _work_available(id):
		return false
	var job := _inventory.handler_job(id)
	if job.direction == Inventory.INBOUND and not job.picked:
		return RECEIVING in ready_stations
	if job.direction == Inventory.OUTBOUND and job.picked:
		return DISPATCH in ready_stations
	return true

# The caller supplies availability for new assignments from the current
# electrical boundary (standby supply or an equivalent explicit capability).
# Already committed tasks are NEVER reassigned on a power change.
func reconcile(ready_handlers: Array, ready_stations: Array = [RECEIVING, DISPATCH]) -> bool:
	var ready: Array = []
	for id in Inventory.HANDLERS:
		if id in ready_handlers and _usable(id):
			ready.append(id)
	if not _dirty and ready == _last_ready and ready_stations == _last_stations:
		return false
	_last_ready = ready
	_last_stations = ready_stations.duplicate()
	_dirty = false
	var changed := false
	var eligible: Array = []
	for id in Inventory.HANDLERS:
		var parking: Dictionary = _parking[id]
		if parking.mode == "WORK" and parking.shutdown and _usable(id) and not _endpoint_ready(id, ready_stations):
			_start_return(id, _task_origin(id))
			changed = true
		elif parking.mode == "PARKED" and _timers.has(id) and id in ready and not parking.shutdown and _endpoint_ready(id, ready_stations):
			# Rejoin the abstract interrupted phase anchor before spending
			# any of the preserved task time. No cargo transition here.
			_set_motion(id, "REDEPLOY", REDEPLOY_SECONDS, _task_origin(id))
			changed = true
		if id in ready and not parking.shutdown:
			eligible.append(id)
	var busy_in := false
	var busy_out := false
	for id in eligible:
		var job := _inventory.handler_job(id)
		if not job.is_empty():
			busy_in = busy_in or job.direction == Inventory.INBOUND
			busy_out = busy_out or job.direction == Inventory.OUTBOUND
	for id in eligible:
		if _timers.has(id) or _parking[id].mode not in ["PARKED", "AWAY", "RETURN"]:
			continue
		var inbound := _candidate(Inventory.INBOUND, ready_stations)
		var outbound := _candidate(Inventory.OUTBOUND, ready_stations)
		if inbound.is_empty():
			_outbound_streak = 0
		if inbound.is_empty() and outbound.is_empty():
			break
		var choose_in := outbound.is_empty()
		if not inbound.is_empty() and not outbound.is_empty():
			if eligible.size() == 1:
				choose_in = _outbound_streak >= 2
			else:
				# Prefer a direction not already served by a ready handler.
				choose_in = busy_out and not busy_in
		var job: Dictionary = inbound if choose_in else outbound
		if not _inventory.reserve_handler(id, job.direction, job.category, job.units):
			assert(false, "Warehouse candidate lost its reservation")
			return changed
		_timers[id] = handler_leg_seconds(job, false)
		_set_motion(id, "WORK")
		changed = true
		if choose_in:
			_outbound_streak = 0
			busy_in = true
		else:
			if not inbound.is_empty():
				_outbound_streak = mini(2, _outbound_streak + 1)
			busy_out = true
	# Ordinary return is interruptible by a new assignment; a requested
	# shutdown is not. AWAY is only a same-boundary completion/cancel state.
	for id in Inventory.HANDLERS:
		if _parking[id].mode == "AWAY":
			_start_return(id, _parking[id].origin)
			changed = true
	return changed

func _work_available(id: String) -> bool:
	if not _usable(id) or not _timers.has(id):
		return false
	if id in [RECEIVING, DISPATCH]:
		return true
	var job := _inventory.handler_job(id)
	if job.direction == Inventory.INBOUND:
		return _accessible[job.category] if job.picked else _usable(RECEIVING)
	return _usable(DISPATCH) if job.picked else _accessible[job.category]

func _phase_available(id: String) -> bool:
	if id in Inventory.HANDLERS:
		if not _usable(id):
			return false
		if _parking[id].mode in ["RETURN", "REDEPLOY"]:
			return true
		if _parking[id].mode != "WORK":
			return false
	return _work_available(id)

func requested_kw(id: String) -> float:
	if id not in CONSUMERS or not _usable(id):
		return 0.0
	if id in DOCKS:
		return DOCK_ACTIVE_KW if _dock_work(id) else DOCK_STANDBY_KW
	if _phase_available(id):
		return 5.0 if id in Inventory.HANDLERS else 2.0
	return 1.0 if id in Inventory.HANDLERS else 0.5

static func nominal_kw(id: String) -> float:
	return 1.0 if id in Inventory.HANDLERS else (DOCK_STANDBY_KW if id in DOCKS else 0.5)

static func consumer_priority(id: String) -> int:
	# Continue after the three installed service-center consumers on FDR-03.
	return 4 + CONSUMERS.find(id)

func requests(include_metadata: bool = true) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id in CONSUMERS:
		var demand := requested_kw(id)
		var request := {"id": id, "requested_kw": demand, "minimum_kw": demand}
		if include_metadata:
			request["nominal_kw"] = nominal_kw(id)
			request["description"] = DESCRIPTIONS[id]
		result.append(request)
	return result

func _supplied(id: String, allocation: Dictionary) -> bool:
	var demand := requested_kw(id)
	return demand > 0.0 and float(allocation.get(id, 0.0)) + SUPPLY_EPS >= demand

# Use actual current electrical readiness, not a local capacity estimate.
# Assignment may raise demand; the coordinator submits the revised vector
# once before integrating time. Shed committed work remains assigned.
func reconcile_supply(allocation: Dictionary) -> bool:
	var ready_handlers: Array = []
	var ready_stations: Array = []
	for id in Inventory.HANDLERS:
		if _supplied(id, allocation):
			ready_handlers.append(id)
	for id in [RECEIVING, DISPATCH]:
		if _supplied(id, allocation):
			ready_stations.append(id)
	return reconcile(ready_handlers, ready_stations)

func _phase_supplied(id: String, allocation: Dictionary) -> bool:
	if not _phase_available(id) or not _supplied(id, allocation):
		return false
	if id not in Inventory.HANDLERS or _parking[id].mode in ["RETURN", "REDEPLOY"]:
		return true
	var job := _inventory.handler_job(id)
	# Powered station access is needed during pickup from receiving or
	# placement into dispatch. Other phases need only the handler and the
	# applicable rack access gate; no retroactive progress on restoration.
	if job.direction == Inventory.INBOUND and not job.picked:
		return _supplied(RECEIVING, allocation)
	if job.direction == Inventory.OUTBOUND and job.picked:
		return _supplied(DISPATCH, allocation)
	return true

# Validate the complete allocation before touching any timers or custody.
# All eligibility and supply checks use the start-of-interval state.
func advance_interval(allocation: Dictionary) -> bool:
	var advancing: Array = []
	for id in CONSUMERS:
		var demand := requested_kw(id)
		var value: Variant = allocation.get(id)
		if not (value is int or value is float) or not is_finite(float(value)) or float(value) < 0.0 or float(value) > demand + SUPPLY_EPS:
			return false
	if _timers.is_empty() and not _faults["HND-01"] and not _faults["HND-02"] and _parking["HND-01"].mode not in ["RETURN", "REDEPLOY"] and _parking["HND-02"].mode not in ["RETURN", "REDEPLOY"]:
		return true
	# Capture local service eligibility before any elapsed work commits.
	var dock_work: Array = []
	for dock in DOCKS:
		if _dock_work(dock) and _supplied(dock, allocation):
			dock_work.append(handler_for_dock(dock))
	var travelling: Array = []
	for id in ORDINARY_CONSUMERS:
		if not _phase_supplied(id, allocation):
			continue
		if id in Inventory.HANDLERS and _parking[id].mode in ["RETURN", "REDEPLOY"]:
			travelling.append(id)
		else:
			advancing.append(id)
	for id in advancing:
		_timers[id] -= 1
	for id in travelling:
		_parking[id].remaining -= 1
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
				_timers[id] = handler_leg_seconds(job, true)
			else:
				var placed := _inventory.place(id)
				assert(placed)
				_timers.erase(id)
				_set_motion(id, "AWAY", 0, {"job": job, "remaining": 0})
		_dirty = true
	for id in travelling:
		var parking: Dictionary = _parking[id]
		if parking.remaining != 0:
			continue
		if parking.mode == "RETURN":
			_set_motion(id, "PARKED")
			if parking.shutdown:
				_enabled[id] = false
				parking.shutdown = false
		else:
			_set_motion(id, "WORK")
		_dirty = true
	for id in dock_work:
		var parking: Dictionary = _parking[id]
		var maintenance: Dictionary = _maintenance[id]
		if parking.mode == "RETRIEVE":
			parking.remaining -= 1
			if parking.remaining == 0:
				_set_motion(id, "PARKED")
				if parking.shutdown:
					_enabled[id] = false
					parking.shutdown = false
				_maintenance[id] = {"phase": "INSPECT", "remaining": LOCAL_INSPECTION_SECONDS}
				_dirty = true
		else:
			maintenance.remaining -= 1
			if maintenance.remaining == 0:
				if maintenance.phase == "INSPECT":
					_maintenance[id] = {"phase": "REPAIR", "remaining": LOCAL_REPAIR_SECONDS}
				else:
					assert(maintenance.phase == "REPAIR" and parking.mode == "PARKED")
					_faults[id] = false
					_maintenance[id] = {"phase": "IDLE", "remaining": 0}
				_dirty = true
	return true

# Focused detached observed projection. The current provisional reporting
# model permits rack stock reporting while at least one ordinary warehouse
# mechanism is supplied. Individual machine job details require its supply.
# No latent fault/repair evidence or fake maintenance progress is reported.
func readings(allocation: Dictionary) -> Dictionary:
	var reporting := false
	for id in ORDINARY_CONSUMERS:
		reporting = reporting or _supplied(id, allocation)
	var result := {"reporting": reporting, "racks": [], "equipment": {}}
	var inventory := _inventory.export_state() if reporting else {}
	for i in range(Inventory.CATEGORIES.size()):
		var category: String = Inventory.CATEGORIES[i]
		var rack := {"id": RACK_IDS[i], "category": category, "capacity": Inventory.CAPACITY, "available": reporting}
		if reporting:
			rack["stored"] = inventory.stored[category]
			rack["accessible"] = _accessible[category]
		result.racks.append(rack)
	for id in CONSUMERS:
		var powered := _supplied(id, allocation)
		var entry := {"id": id, "enabled": _enabled[id], "requested_kw": requested_kw(id),
			"delivered_kw": float(allocation.get(id, 0.0)), "reporting": powered,
			"status": "OFF" if not _enabled[id] else ("UNAVAILABLE" if not powered else "STANDBY")}
		if id in Inventory.HANDLERS:
			var parking: Dictionary = _parking[id]
			# Command intent is available independently of equipment supply.
			entry["enabled"] = _enabled[id] and not parking.shutdown
			entry["shutdown_pending"] = parking.shutdown
			# OFF confirms a completed parking/isolation sequence, not live cargo.
			if not _enabled[id] or powered:
				entry["parked"] = parking.mode == "PARKED"
			if powered and parking.mode in ["RETURN", "REDEPLOY"]:
				entry["travel"] = {"kind": parking.mode, "remaining": parking.remaining,
					"duration": RETURN_SECONDS if parking.mode == "RETURN" else REDEPLOY_SECONDS,
					"origin": parking.origin.duplicate(true)}
			# The independent dock reports the representative covered fault
			# and its own retrieval position, never live primary cargo data.
			var dock := dock_for_handler(id)
			if _faults[id] and _supplied(dock, allocation):
				entry["dock_tracking"] = true
				entry["parked"] = parking.mode == "PARKED"
				entry["status"] = "OFF" if not _enabled[id] else "FAULT"
				if parking.mode == "RETRIEVE":
					entry["status"] = "ACTIVE" if _dock_work(dock) else "BLOCKED"
					entry["travel"] = {"kind": "RETRIEVE", "remaining": parking.remaining,
						"duration": RETRIEVAL_SECONDS, "origin": parking.origin.duplicate(true)}
		if id in DOCKS:
			entry["maintenance_supported"] = true
			if powered:
				var handler := handler_for_dock(id)
				var parking: Dictionary = _parking[handler]
				var maintenance: Dictionary = _maintenance[handler]
				if _faults[id]:
					entry["status"] = "FAULT"
					entry["maintenance"] = {"phase": "ESCALATE", "remaining": 0}
				elif _dock_work(id):
					entry["status"] = "ACTIVE"
					entry["maintenance"] = {"phase": "RETRIEVE", "remaining": parking.remaining} if parking.mode == "RETRIEVE" else maintenance.duplicate()
		elif powered:
			var job: Dictionary = _inventory.handler_job(id) if id in Inventory.HANDLERS else _inventory.handoff_job(id == RECEIVING)
			if not job.is_empty():
				entry["status"] = "ACTIVE" if _phase_supplied(id, allocation) else "BLOCKED"
				entry["job"] = job
				entry["remaining"] = _timers[id]
				entry["duration"] = handler_leg_seconds(job, job.picked) if id in Inventory.HANDLERS else handoff_seconds(job.units)
				if id in Inventory.HANDLERS:
					var dwell := transfer_dwell_seconds(job, job.picked)
					var remaining := int(_timers[id])
					entry["transfer_dwell_seconds"] = dwell
					entry["loaded_dwell_seconds"] = transfer_dwell_seconds(job, true)
					entry["loaded_duration"] = handler_leg_seconds(job, true)
					entry["phase"] = transfer_phase(job, job.picked) if remaining <= dwell else ("CARRYING" if job.picked else "POSITIONING")
					entry["phase_remaining"] = remaining if remaining <= dwell else remaining - dwell
					entry["task_duration"] = handler_leg_seconds(job, false) + handler_leg_seconds(job, true)
					entry["task_remaining"] = remaining if job.picked else remaining + handler_leg_seconds(job, true)
			if id in Inventory.HANDLERS:
				var parking: Dictionary = _parking[id]
				if parking.mode in ["RETURN", "REDEPLOY"]:
					entry["status"] = "ACTIVE"
				elif parking.mode == "PARKED" and not job.is_empty():
					entry["status"] = "BLOCKED"
					entry["phase"] = "SUSPENDED"
			if id == RECEIVING or id == DISPATCH:
				var staged: Dictionary = inventory.receiving if id == RECEIVING else inventory.dispatch
				entry["staged"] = staged.duplicate()
				entry["capacity"] = Inventory.STAGING_CAPACITY
		result.equipment[id] = entry
	return result

func export_state() -> Dictionary:
	return {"inventory": _inventory.export_state(), "demand": _demand.duplicate(),
		"enabled": _enabled.duplicate(), "operable": _operable.duplicate(),
		"accessible": _accessible.duplicate(), "timers": _timers.duplicate(),
		"outbound_streak": _outbound_streak, "parking": _parking.duplicate(true),
		"faults": _faults.duplicate(), "maintenance": _maintenance.duplicate(true)}

static func _valid_flags(value: Variant, ids: Array) -> bool:
	if not value is Dictionary or value.size() != ids.size():
		return false
	for id in ids:
		if not value.get(id) is bool:
			return false
	return true

static func _valid_origin(origin: Dictionary) -> bool:
	if origin.size() != 2 or not origin.get("remaining") is int or not origin.get("job") is Dictionary:
		return false
	var job: Dictionary = origin.job
	if job.size() != 4 or job.get("direction") not in [Inventory.INBOUND, Inventory.OUTBOUND] or job.get("category") not in Inventory.CATEGORIES:
		return false
	if not job.get("units") is int or job.units <= 0 or job.units > Inventory.HANDLER_CAPACITY or not job.get("picked") is bool:
		return false
	return origin.remaining >= 0 and origin.remaining <= handler_leg_seconds(job, job.picked)

func restore_state(state: Dictionary) -> bool:
	if state.size() != 10 or not state.get("inventory") is Dictionary:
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
	for id in ORDINARY_CONSUMERS:
		var job: Dictionary = candidate.handler_job(id) if id in Inventory.HANDLERS else candidate.handoff_job(id == RECEIVING)
		if job.is_empty():
			if timers.has(id):
				return false
			continue
		active += 1
		var remaining: Variant = timers.get(id)
		var maximum: int = handler_leg_seconds(job, job.picked) if id in Inventory.HANDLERS else handoff_seconds(job.units)
		if not remaining is int or remaining <= 0 or remaining > maximum:
			return false
	if active != timers.size():
		return false
	if not _valid_flags(state.get("faults"), LOCAL_TARGETS):
		return false
	var maintenance_state: Variant = state.get("maintenance")
	if not maintenance_state is Dictionary or maintenance_state.size() != Inventory.HANDLERS.size():
		return false
	var parking_state: Variant = state.get("parking")
	if not parking_state is Dictionary or parking_state.size() != Inventory.HANDLERS.size():
		return false
	for id in Inventory.HANDLERS:
		var parking: Variant = parking_state.get(id)
		if not parking is Dictionary or parking.size() != 4 or not parking.get("shutdown") is bool or not parking.get("remaining") is int or not parking.get("origin") is Dictionary:
			return false
		var mode: Variant = parking.get("mode")
		if mode not in ["PARKED", "WORK", "AWAY", "RETURN", "REDEPLOY", "RETRIEVE"]:
			return false
		var has_task: bool = timers.has(id)
		var remaining: int = parking.remaining
		if not state.enabled[id] and (mode != "PARKED" or parking.shutdown):
			return false
		if mode == "PARKED" and parking.shutdown:
			return false
		if mode == "WORK" and not has_task or mode == "AWAY" and has_task or mode == "REDEPLOY" and not has_task:
			return false
		var maintenance: Variant = maintenance_state.get(id)
		if not maintenance is Dictionary or maintenance.size() != 2 or not maintenance.get("remaining") is int:
			return false
		var service_phase: Variant = maintenance.get("phase")
		if service_phase not in ["IDLE", "INSPECT", "REPAIR"]:
			return false
		var service_max: int = LOCAL_INSPECTION_SECONDS if service_phase == "INSPECT" else (LOCAL_REPAIR_SECONDS if service_phase == "REPAIR" else 0)
		if (service_max == 0 and maintenance.remaining != 0) or (service_max > 0 and (maintenance.remaining <= 0 or maintenance.remaining > service_max)):
			return false
		if state.faults[id]:
			if mode not in ["PARKED", "RETRIEVE"] or (mode == "RETRIEVE" and (not has_task or service_phase != "IDLE")) or (mode == "PARKED" and service_phase == "IDLE"):
				return false
		elif mode == "RETRIEVE" or service_phase != "IDLE":
			return false
		var maximum: int = RETURN_SECONDS if mode == "RETURN" else (REDEPLOY_SECONDS if mode == "REDEPLOY" else (RETRIEVAL_SECONDS if mode == "RETRIEVE" else 0))
		if (maximum == 0 and remaining != 0) or (maximum > 0 and (remaining <= 0 or remaining > maximum)):
			return false
		var origin: Dictionary = parking.origin
		if mode in ["RETURN", "REDEPLOY", "AWAY", "RETRIEVE"]:
			if not _valid_origin(origin):
				return false
			if has_task and (origin.job != candidate.handler_job(id) or origin.remaining != timers[id]):
				return false
		elif not origin.is_empty():
			return false
	_inventory = candidate
	_demand = demand.duplicate()
	_enabled = state.enabled.duplicate()
	_operable = state.operable.duplicate()
	_accessible = state.accessible.duplicate()
	_timers = timers.duplicate()
	_parking = parking_state.duplicate(true)
	_faults = state.faults.duplicate()
	_maintenance = maintenance_state.duplicate(true)
	_outbound_streak = streak
	_dirty = true
	_last_ready = []
	_last_stations = []
	return true
