extends RefCounted
## Authorized component work, independent of physical material/mission custody.
## Increment A allows one bound lot and multiple waiting jobs. No drone,
## stock reservation or shipment is created by authorization itself.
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

func bound_job() -> Dictionary:
	for job in _jobs:
		if job.lot_serial > 0:
			return job.duplicate()
	return {}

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
	if serial < 1:
		return false
	var bound := bound_job()
	if not bound.is_empty() and bound.id != id:
		return false
	for job in _jobs:
		if job.id == id:
			job.lot_serial = serial
			return true
	return false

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
	var bound := false
	for job in snapshot.jobs:
		if not job is Dictionary or job.size() != 8 or not job.get("id") is int or job.id <= previous_id or job.id >= snapshot.next_id or not job.get("target") is String or job.target.is_empty() or targets.has(job.target) or not job.get("procedure") is String or job.procedure.is_empty() or not job.get("category") is String or job.category.is_empty() or not job.get("units") is int or job.units < 1 or job.units > 20 or not job.get("diagnosis_at") is int or not job.get("requested_at") is int or job.diagnosis_at < start or job.diagnosis_at > job.requested_at or job.requested_at < previous_time or job.requested_at > now or not job.get("lot_serial") is int or job.lot_serial < 0 or job.lot_serial >= SERIAL_LIMIT:
			return false
		if job.lot_serial > 0:
			if bound:
				return false
			bound = true
		targets[job.target] = true
		previous_id = job.id
		previous_time = job.requested_at
	_next_id = snapshot.next_id
	_jobs.assign(snapshot.jobs.duplicate(true))
	return true
