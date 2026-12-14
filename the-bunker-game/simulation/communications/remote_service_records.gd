extends RefCounted
## Compact local service knowledge and transfer intent. The router alone
## dispatches and advances transport; this owner never searches routes.
const KINDS := ["DISCOVER", "INDEX", "DOWNLOAD", "UPLOAD", "WEATHER"]
const WeatherReport = preload("res://simulation/data/weather_routine_report.gd")
const WeatherForecast = preload("res://simulation/environment/weather_forecast.gd")
const WeatherPackage = preload("res://simulation/data/weather_reporting_package.gd")
const JOB_LIMIT := 8
const FRAME_BYTES := 32
const Authored = preload("res://simulation/data/authored_documents.gd")
# Directory responses use the same immutable revision definition as DATA.
const DOCUMENT_ID := Authored.WX_ID
const DOCUMENT := Authored.WX_DESCRIPTOR
var jobs: Dictionary = {}
var observations: Dictionary = {}
var sequence := 0
# Derived receipt index; ordinary intervals do no job scan when none completes.
var _completed: Dictionary = {}
var _repository_scope: String

func _init(scope: String = "legacy") -> void:
	_repository_scope = scope

static func valid_request(request: Variant) -> bool:
	if not request is Dictionary or request.size() != 5:
		return false
	if not request.get("target") is String or request.target.is_empty() or request.target.length() > 160 or request.get("kind") not in KINDS:
		return false
	if not request.get("content") is String or request.content.length() > 160 or not request.get("size") is int or not request.get("offset") is int:
		return false
	if request.kind == "UPLOAD":
		return request.content == WeatherPackage.ID and request.size == WeatherPackage.BYTES and request.offset == 0
	if request.kind == "WEATHER":
		return request.offset == 0 and ((request.size == WeatherReport.BYTES and WeatherReport.issued_from_id(request.target,request.content) >= 0) or (request.size == WeatherForecast.BYTES and WeatherForecast.identity_valid(request.target,request.content)))
	if request.kind == "DOWNLOAD":
		return not request.content.is_empty() and request.size > 0 and request.size <= 1000000000 and request.offset >= 0 and request.offset < request.size
	return request.content.is_empty() and request.size == 0 and request.offset == 0

# Called at actual remote request delivery, never during local admission.
static func reply_for(request: Dictionary, now: int, scope: String = "legacy", pinned: Dictionary = {}) -> Dictionary:
	if not valid_request(request):
		return {}
	var data := {}
	var accepted := true
	var entries := Authored.repository_entries(request.target, scope)
	match request.kind:
		"DISCOVER":
			data = {"services": ["STATUS", "REPOSITORY"] if not entries.is_empty() else ["STATUS"]}
		"INDEX":
			accepted = not entries.is_empty()
			if accepted:
				data = {"entries": entries}
		"UPLOAD":
			# Actual compatibility, receiver and installation are validated by
			# the world owner at delivery; this defines the canonical ACK.
			data = {"package": WeatherPackage.ID}
		"WEATHER":
			if not pinned.is_empty():
				if pinned.get("id")!=request.content or pinned.get("source")!=request.target or pinned.get("size")!=request.size or not valid_weather_payload(pinned,now):
					return {}
				data = pinned.duplicate(true)
			elif request.size == WeatherReport.BYTES:
				var issued := WeatherReport.issued_from_id(request.target,request.content)
				if issued > now:
					return {}
				data = WeatherReport.observation(request.target,issued)
			else:
				return {}
		"DOWNLOAD":
			var descriptor := Authored.descriptor_for(request.target, request.content, scope)
			accepted = not descriptor.is_empty() and request.size == descriptor.size
			if accepted:
				data = {"descriptor": descriptor, "offset": request.offset}
	return {"target": request.target, "kind": request.kind, "issued_at": now,
		"accepted": accepted, "data": data}

static func valid_reply(request: Dictionary, reply: Variant, now: int, scope: String = "legacy", pinned: Dictionary = {}) -> bool:
	if not reply is Dictionary:
		return false
	if reply.is_empty():
		return true
	return reply.get("issued_at") is int and reply.issued_at >= 0 and reply.issued_at <= now and reply == reply_for(request, reply.issued_at, scope, pinned)

static func request_bytes(request: Dictionary) -> int:
	return FRAME_BYTES + request.content.to_utf8_buffer().size() + (int(request.size) if request.kind == "UPLOAD" else 0)

static func response_bytes(request: Dictionary, reply: Dictionary) -> int:
	if not reply.accepted:
		return FRAME_BYTES
	match request.kind:
		"DISCOVER":
			return 64 + 32 * reply.data.services.size()
		"INDEX":
			return 64 + 128 * reply.data.entries.size()
		"UPLOAD":
			return FRAME_BYTES
		"WEATHER", "DOWNLOAD":
			return FRAME_BYTES + int(request.size) - int(request.offset)
	return 0

# Conservative protocol-size estimates use local request/descriptor only.
static func estimated_response_bytes(request: Dictionary, partial: bool = false) -> int:
	match request.kind:
		"DISCOVER":
			return 128
		"INDEX":
			return 192
		"UPLOAD":
			return FRAME_BYTES
		"WEATHER":
			return FRAME_BYTES + int(request.size)
		"DOWNLOAD":
			return FRAME_BYTES + (1 if partial else int(request.size) - int(request.offset))
	return 0

func descriptor(target: String, content: String) -> Dictionary:
	var index: Dictionary = observations.get(target, {}).get("INDEX", {})
	for entry in index.get("data", {}).get("entries", []):
		if entry.id == content:
			return entry.duplicate(true)
	return {}

func request_rejection(kind: String, target: String, content: String = "") -> String:
	if kind == "WEATHER":
		return "AUTOMATIC SERVICE ONLY"
	if kind not in KINDS or target.is_empty() or target.length() > 160 or content.length() > 160 or (kind not in ["DOWNLOAD", "UPLOAD"] and not content.is_empty()):
		return "UNKNOWN REQUEST"
	if kind == "INDEX":
		var discovered: Dictionary = observations.get(target, {}).get("DISCOVER", {})
		if discovered.is_empty():
			return "SERVICE REGISTER NOT LOADED"
		if "REPOSITORY" not in discovered.data.services:
			return "REPOSITORY NOT REPORTED"
	if kind == "UPLOAD":
		if content != WeatherPackage.ID:
			return "UNSUPPORTED UPLOAD"
		if observations.get(target, {}).has("UPLOAD"):
			return "INSTALLATION ALREADY ACKNOWLEDGED"
	if kind == "DOWNLOAD" and descriptor(target, content).is_empty():
		return "CONTENT DESCRIPTOR NOT LOADED"
	for job in jobs.values():
		if job.request.kind == kind and job.request.target == target and job.request.content == content:
			return "REQUEST ALREADY RETAINED"
	if jobs.size() >= JOB_LIMIT:
		return "REMOTE JOB QUEUE FULL"
	return ""

func prepare(kind: String, target: String, content: String = "") -> Dictionary:
	if not request_rejection(kind, target, content).is_empty():
		return {}
	var request := {"kind": kind, "target": target, "content": content, "size": 0, "offset": 0}
	if kind == "UPLOAD":
		request.size = WeatherPackage.BYTES
	elif kind == "DOWNLOAD":
		request.size = descriptor(target, content).size
	return request if valid_request(request) else {}

func enqueue(request: Dictionary, now: int) -> int:
	# The router has checked a viable known route; no bytes sent here.
	if not valid_request(request) or prepare(request.kind, request.target, request.content) != request:
		return 0
	sequence += 1
	jobs[sequence] = {"request": request.duplicate(true), "state": "QUEUED",
		"received": 0, "queued_at": now, "last_rx_at": -1, "receipt": {}}
	return sequence

# Private scheduler admission, not a local operator command. Only one
# automatic attempt can occupy the shared bounded job register.
static func valid_weather_payload(report: Dictionary, now: int) -> bool:
	if report.get("size")==WeatherForecast.BYTES:
		return WeatherForecast.valid_report(report,now)
	if not report.get("source") is String or not report.get("issued_at") is int or report.issued_at<0 or report.issued_at>now:
		return false
	return report==WeatherReport.observation(report.source,report.issued_at)

func enqueue_weather(report: Dictionary, now: int) -> int:
	var request := {"kind":"WEATHER","target":report.get("source",""),"content":report.get("id",""),"size":report.get("size",0),"offset":0}
	# Background admission never consumes the last operator queue slot.
	if jobs.size() >= JOB_LIMIT - 1 or not valid_request(request) or not valid_weather_payload(report,now):
		return 0
	for job in jobs.values():
		if job.request.kind == "WEATHER":
			return 0
	sequence += 1
	jobs[sequence] = {"request":request,"state":"ACTIVE","received":0,"queued_at":now,"last_rx_at":-1,"receipt":{}}
	return sequence

func resume_request(id: int) -> Dictionary:
	var job: Dictionary = jobs.get(id, {})
	if job.is_empty() or job.state != "INTERRUPTED" or job.request.kind != "DOWNLOAD":
		return {}
	var request: Dictionary = job.request.duplicate(true)
	var entry := descriptor(request.target, request.content)
	if entry.is_empty() or entry.size != request.size or job.received >= request.size:
		return {}
	request.offset = job.received
	return request

func resume(id: int, now: int) -> bool:
	var request := resume_request(id)
	if request.is_empty():
		return false
	jobs[id].request = request
	jobs[id].state = "QUEUED"
	jobs[id].queued_at = now
	jobs[id].last_rx_at = -1
	return true

func queued_ids() -> Array:
	var result := []
	for id in jobs:
		if jobs[id].state == "QUEUED":
			result.append(id)
	result.sort_custom(func(a: int, b: int) -> bool:
		return jobs[a].queued_at < jobs[b].queued_at if jobs[a].queued_at != jobs[b].queued_at else a < b)
	return result

func start(id: int) -> void:
	jobs[id].state = "ACTIVE"
	jobs[id].last_rx_at = -1

func receive_progress(id: int, reply: Dictionary, frame_received: int, now: int) -> void:
	var job: Dictionary = jobs[id]
	job.last_rx_at = now
	if job.request.kind in ["DOWNLOAD","WEATHER"] and reply.accepted:
		job.received = int(job.request.offset) + maxi(0, frame_received - FRAME_BYTES)

func finish(id: int, outcome: String, reply: Dictionary, now: int) -> String:
	var job: Dictionary = jobs[id]
	var request: Dictionary = job.request
	if outcome == "REACHABLE" and reply.accepted:
		if request.kind == "WEATHER":
			job.state = "RECEIVED"
			job.receipt = reply.data.duplicate(true)
			job.receipt["received_at"] = now
			_completed[id] = true
		elif request.kind == "DOWNLOAD":
			job.state = "RECEIVED"
			job.receipt = {"id": request.content, "source": request.target, "size": request.size,
				"issued_at": reply.data.descriptor.issued_at, "received_at": now}
			_completed[id] = true
		else:
			if not observations.has(request.target):
				observations[request.target] = {}
			observations[request.target][request.kind] = {"data": reply.data.duplicate(true),
				"issued_at": reply.issued_at, "received_at": now}
			jobs.erase(id)
		return "RECEIVED"
	if outcome != "CANCELED" and request.kind == "DOWNLOAD":
		job.state = "INTERRUPTED"
	else:
		jobs.erase(id)
	return "DENIED" if outcome == "REACHABLE" else outcome

# Station coordinator owns the handoff. Retire only the exact receipt
# after DATA has accepted it. This is not a remote acknowledgement.
func has_completed_receipts() -> bool:
	return not _completed.is_empty()

func completed_receipts() -> Dictionary:
	var result := {}
	for id in _completed:
		result[id] = jobs[id].receipt.duplicate(true)
	return result

func retire_receipt(id: int, receipt: Dictionary) -> bool:
	if not _completed.has(id) or jobs[id].state != "RECEIVED" or jobs[id].receipt != receipt:
		return false
	_completed.erase(id)
	jobs.erase(id)
	return true

# In-flight event stage/identity is not received meteorological evidence.
# Keep byte progress and service identity; publish payload only via DATA.
static func public_job(job: Dictionary) -> Dictionary:
	var result := job.duplicate(true)
	if result.request.kind=="WEATHER" and result.request.size==WeatherForecast.BYTES:
		result.request.content=""
	return result

func readings(known: Dictionary) -> Dictionary:
	var result := {"observations": {}, "jobs": {}}
	for target in observations:
		if known.has(target):
			result.observations[target] = observations[target].duplicate(true)
	for id in jobs:
		if known.has(jobs[id].request.target):
			result.jobs[id] = public_job(jobs[id])
	return result

func export_state() -> Dictionary:
	return {"sequence": sequence, "observations": observations.duplicate(true), "jobs": jobs.duplicate(true)}

func restore_state(snapshot: Variant, now: int, historical: Dictionary, known: Dictionary) -> bool:
	if not snapshot is Dictionary or snapshot.size() != 3 or not snapshot.get("sequence") is int or snapshot.sequence < 0:
		return false
	if not snapshot.get("observations") is Dictionary or not snapshot.get("jobs") is Dictionary or snapshot.jobs.size() > JOB_LIMIT:
		return false
	for target in snapshot.observations:
		var records: Variant = snapshot.observations[target]
		if not historical.has(target) or not records is Dictionary or records.is_empty():
			return false
		for kind in records:
			var record: Variant = records[kind]
			if kind not in ["DISCOVER", "INDEX", "UPLOAD"] or not record is Dictionary or record.size() != 3:
				return false
			if not record.get("issued_at") is int or not record.get("received_at") is int or record.issued_at < 0 or record.received_at < record.issued_at or record.received_at > now:
				return false
			var request := {"kind": kind, "target": target, "content": "", "size": 0, "offset": 0}
			if kind == "UPLOAD":
				if historical[target].get("kind") != WeatherPackage.TARGET_KIND:
					return false
				request.content = WeatherPackage.ID
				request.size = WeatherPackage.BYTES
			var reply := reply_for(request, record.issued_at, _repository_scope)
			if not reply.accepted or record.get("data") != reply.data:
				return false
		if records.has("INDEX") and not records.has("DISCOVER"):
			return false
	var seen := {}
	var weather_seen := false
	for id in snapshot.jobs:
		var job: Variant = snapshot.jobs[id]
		if not id is int or id <= 0 or id > snapshot.sequence or not job is Dictionary or job.size() != 6 or not valid_request(job.get("request")):
			return false
		var request: Dictionary = job.request
		if not historical.has(request.target) or job.get("state") not in ["QUEUED", "ACTIVE", "INTERRUPTED", "RECEIVED"]:
			return false
		if job.state in ["QUEUED", "ACTIVE"] and not known.has(request.target):
			return false
		var key := "%s/%s/%s" % [request.target, request.kind, request.content]
		if seen.has(key):
			return false
		seen[key] = true
		if not job.get("received") is int or not job.get("queued_at") is int or not job.get("last_rx_at") is int or not job.get("receipt") is Dictionary:
			return false
		if job.queued_at < 0 or job.queued_at > now or job.last_rx_at < -1 or job.last_rx_at > now or (job.last_rx_at >= 0 and job.last_rx_at < job.queued_at):
			return false
		var records: Dictionary = snapshot.observations.get(request.target, {})
		if request.kind == "UPLOAD" and (historical[request.target].get("kind") != WeatherPackage.TARGET_KIND or records.has("UPLOAD")):
			return false
		if request.kind == "INDEX" and "REPOSITORY" not in records.get("DISCOVER", {}).get("data", {}).get("services", []):
			return false
		if request.kind == "WEATHER":
			var issued := WeatherReport.issued_from_id(request.target,request.content)
			if weather_seen or historical[request.target].get("kind") != WeatherPackage.TARGET_KIND or job.state != "ACTIVE" or (request.size == WeatherReport.BYTES and issued > job.queued_at) or job.received < 0 or job.received >= request.size or (job.received > 0 and job.last_rx_at < 0):
				return false
			weather_seen = true
		elif request.kind == "DOWNLOAD":
			var matching := false
			for entry in records.get("INDEX", {}).get("data", {}).get("entries", []):
				if entry.id == request.content and entry.size == request.size:
					matching = true
			if not matching or job.received < request.offset or job.received > request.size or (job.received > request.offset and job.last_rx_at < 0):
				return false
		elif job.received != 0 or job.state in ["INTERRUPTED", "RECEIVED"]:
			return false
		if job.state == "QUEUED" and (job.received != request.offset or job.last_rx_at != -1):
			return false
		if job.state == "RECEIVED":
			var source_descriptor := Authored.descriptor_for(request.target, request.content, _repository_scope)
			if source_descriptor.is_empty() or job.received != request.size or job.last_rx_at < 0 or job.receipt != {"id": request.content, "source": request.target, "size": request.size, "issued_at": source_descriptor.issued_at, "received_at": job.last_rx_at}:
				return false
		elif not job.receipt.is_empty() or (request.kind == "DOWNLOAD" and job.received == request.size):
			return false
	sequence = snapshot.sequence
	jobs = snapshot.jobs.duplicate(true)
	observations = snapshot.observations.duplicate(true)
	_completed.clear()
	for id in jobs:
		if jobs[id].state == "RECEIVED":
			_completed[id] = true
	return true
