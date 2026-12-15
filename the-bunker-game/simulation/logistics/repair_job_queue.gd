extends RefCounted
## Authorized component work, independent of physical material/mission custody.
## Waiting jobs, one outbound shipment and independent assigned lots.
## Authorization itself does not reserve stock or fleet capacity.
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
		if job.target == target and not job.superseded:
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
	if capacity <= 0:
		return result
	for job in _jobs:
		if job.lot_serial != 0 or job.emergency or job.superseded:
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
		if job.lot_serial == 0 and not job.emergency and not job.superseded:
			result.append(job.duplicate())
	return result

func has_emergency() -> bool:
	for job in _jobs:
		if job.emergency:
			return true
	return false

func can_authorize(target: String) -> bool:
	var ordinary := 0
	for job in _jobs:
		if not job.emergency:
			ordinary += 1
	return _next_id < SERIAL_LIMIT and ordinary < MAX_JOBS and job_for(target).is_empty()

func can_authorize_emergency(target: String) -> bool:
	if has_emergency() or _next_id >= SERIAL_LIMIT:
		return false
	# Existing ordinary intent can be converted or superseded.
	var existing := job_for(target)
	return existing.is_empty() or not existing.emergency

func authorize(target: String, procedure: String, category: String, units: int, diagnosis_at: int, now: int, emergency: bool = false, occurrence: int = 0) -> int:
	if occurrence < 0 or occurrence > SERIAL_LIMIT:
		return 0
	if (not can_authorize_emergency(target) if emergency else not can_authorize(target)) or not job_for(target).is_empty() or target.is_empty() or procedure.is_empty() or category.is_empty() or units < 1 or units > 20 or diagnosis_at < 0 or diagnosis_at > now:
		return 0
	var id := _next_id
	_next_id += 1
	_jobs.append({"id": id, "target": target, "procedure": procedure, "category": category, "units": units, "diagnosis_at": diagnosis_at, "occurrence": occurrence, "requested_at": now, "lot_serial": 0, "emergency": emergency, "superseded": false})
	return id

# Only after physical emergency admission succeeds. Unallocated or released
# ordinary intent retains its ID; committed canceled custody retains the
# old ID while a new authorization owns emergency work.
func convert_to_emergency(id: int) -> bool:
	if has_emergency():
		return false
	for job in _jobs:
		if job.id == id and not job.superseded:
			job.emergency = true
			return true
	return false

func supersede(id: int) -> bool:
	for job in _jobs:
		if job.id == id and job.lot_serial > 0 and not job.emergency and not job.superseded:
			job.superseded = true
			return true
	return false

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
		if job.lot_serial == serial and job.id not in ids:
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
	if snapshot.size() != 2 or not snapshot.get("next_id") is int or snapshot.next_id < 1 or snapshot.next_id > SERIAL_LIMIT or not snapshot.get("jobs") is Array or snapshot.jobs.size() > MAX_JOBS + 1:
		return false
	var previous_id := 0
	var previous_time := start
	var targets := {}
	var groups := {}
	var ordinary := 0
	var emergency_count := 0
	for job in snapshot.jobs:
		if not job is Dictionary or job.size() != 11 or not job.get("occurrence") is int or job.occurrence < 0 or job.occurrence > SERIAL_LIMIT or not job.get("emergency") is bool or not job.get("superseded") is bool or not job.get("id") is int or job.id <= previous_id or job.id >= snapshot.next_id or not job.get("target") is String or job.target.is_empty() or (not job.superseded and targets.has(job.target)) or not job.get("procedure") is String or job.procedure.is_empty() or not job.get("category") is String or job.category.is_empty() or not job.get("units") is int or job.units < 1 or job.units > 20 or not job.get("diagnosis_at") is int or not job.get("requested_at") is int or job.diagnosis_at < start or job.diagnosis_at > job.requested_at or job.requested_at < previous_time or job.requested_at > now or not job.get("lot_serial") is int or job.lot_serial < 0 or job.lot_serial >= SERIAL_LIMIT:
			return false
		if job.lot_serial > 0:
			var group: Dictionary = groups.get(job.lot_serial, {"category": job.category, "units": 0})
			if group.category != job.category:
				return false
			group.units += int(job.units)
			if group.units > 20:
				return false
			groups[job.lot_serial] = group
		if job.superseded and (job.emergency or job.lot_serial == 0):
			return false
		if job.emergency:
			emergency_count += 1
			if emergency_count > 1 or job.lot_serial == 0:
				return false
		else:
			ordinary += 1
			if ordinary > MAX_JOBS:
				return false
		if not job.superseded:
			targets[job.target] = true
		previous_id = job.id
		previous_time = job.requested_at
	_next_id = snapshot.next_id
	_jobs.assign(snapshot.jobs.duplicate(true))
	return true
