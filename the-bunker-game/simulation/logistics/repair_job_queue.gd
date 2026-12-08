extends RefCounted
## Authorized component work, independent of physical material/mission custody.
## One bound shipment and multiple waiting jobs. No drone, stock
## reservation or shipment is created by authorization itself.
const SERIAL_LIMIT := 2147483647
const MAX_JOBS := 16
const CONTACT := "CONTACT_REPLACEMENT"
const DRIVE := "DRIVE_MODULE_REPLACEMENT"
var _next_id := 1
var _jobs: Array[Dictionary] = []

func has_jobs() -> bool:
	return not _jobs.is_empty()

func job_for(target: String) -> Dictionary:
	for job in _jobs:
		if job.target == target:
			return job.duplicate()
	return {}

func bound_jobs() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for job in _jobs:
		if job.lot_serial > 0:
			result.append(job.duplicate())
	return result

# Select the oldest fulfillable job, then complete same-category allocations
# in request order. The caller supplies real usable stock/route capacity.
# Pure proposal: no demand, stock, job or serial changes.
func plan_shipment(available: Dictionary, capacity: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var category := ""
	var remaining := 0
	if capacity <= 0 or not bound_jobs().is_empty():
		return result
	for job in _jobs:
		if job.lot_serial != 0:
			continue
		if category.is_empty():
			var limit := mini(capacity, int(available.get(job.category, 0)))
			if job.units > limit:
				continue
			category = job.category
			remaining = limit
		if job.category == category and job.units <= remaining:
			result.append(job.duplicate())
			remaining -= int(job.units)
	return result

func waiting_jobs() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for job in _jobs:
		if job.lot_serial == 0:
			result.append(job.duplicate())
	return result

func can_authorize(target: String) -> bool:
	return _next_id < SERIAL_LIMIT and _jobs.size() < MAX_JOBS and job_for(target).is_empty()

func authorize(target: String, procedure: String, category: String, units: int, diagnosis_at: int, now: int) -> int:
	if not can_authorize(target) or target.is_empty() or procedure.is_empty() or category.is_empty() or units < 1 or units > 20 or diagnosis_at < 0 or diagnosis_at > now:
		return 0
	var id := _next_id
	_next_id += 1
	_jobs.append({"id": id, "target": target, "procedure": procedure, "category": category, "units": units, "diagnosis_at": diagnosis_at, "requested_at": now, "lot_serial": 0})
	return id

# Replacement of an uncommitted lot by emergency fulfillment preserves
# its authorization identity, but the new physical lot gets a new serial.
func bind(id: int, serial: int) -> bool:
	return bind_shipment([id], serial)

func bind_shipment(ids: Array, serial: int) -> bool:
	if serial < 1 or ids.is_empty():
		return false
	var selected: Array[Dictionary] = []
	var previous := 0
	var category := ""
	var units := 0
	for id in ids:
		if not id is int or id <= previous:
			return false
		var found := false
		for job in _jobs:
			if job.id == id:
				if not category.is_empty() and category != job.category:
					return false
				category = job.category
				units += int(job.units)
				selected.append(job)
				found = true
				break
		if not found or units > 20:
			return false
		previous = id
	for job in _jobs:
		if job.lot_serial > 0 and job.id not in ids:
			return false
	# Only a singleton can be rebound for the existing emergency conversion.
	if selected.size() > 1:
		for job in selected:
			if job.lot_serial != 0:
				return false
	for job in selected:
		job.lot_serial = serial
	return true

func retire(id: int) -> bool:
	for i in range(_jobs.size()):
		if _jobs[i].id == id:
			_jobs.remove_at(i)
			return true
	return false

func export_state() -> Dictionary:
	return {"next_id": _next_id, "jobs": _jobs.duplicate(true)}

func restore_state(snapshot: Dictionary, start: int, now: int) -> bool:
	if snapshot.size() != 2 or not snapshot.get("next_id") is int or snapshot.next_id < 1 or snapshot.next_id > SERIAL_LIMIT or not snapshot.get("jobs") is Array or snapshot.jobs.size() > MAX_JOBS:
		return false
	var previous_id := 0
	var previous_time := start
	var targets := {}
	var bound_serial := 0
	var bound_category := ""
	var bound_units := 0
	for job in snapshot.jobs:
		if not job is Dictionary or job.size() != 8 or not job.get("id") is int or job.id <= previous_id or job.id >= snapshot.next_id or not job.get("target") is String or job.target.is_empty() or targets.has(job.target) or not job.get("procedure") is String or job.procedure.is_empty() or not job.get("category") is String or job.category.is_empty() or not job.get("units") is int or job.units < 1 or job.units > 20 or not job.get("diagnosis_at") is int or not job.get("requested_at") is int or job.diagnosis_at < start or job.diagnosis_at > job.requested_at or job.requested_at < previous_time or job.requested_at > now or not job.get("lot_serial") is int or job.lot_serial < 0 or job.lot_serial >= SERIAL_LIMIT:
			return false
		if job.lot_serial > 0:
			if bound_serial != 0 and (job.lot_serial != bound_serial or job.category != bound_category):
				return false
			bound_serial = job.lot_serial
			bound_category = job.category
			bound_units += int(job.units)
			if bound_units > 20:
				return false
		targets[job.target] = true
		previous_id = job.id
		previous_time = job.requested_at
	_next_id = snapshot.next_id
	_jobs.assign(snapshot.jobs.duplicate(true))
	return true
