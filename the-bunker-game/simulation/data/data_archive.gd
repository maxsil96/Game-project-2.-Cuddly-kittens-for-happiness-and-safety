extends RefCounted
## Local committed information only; no simulated transport or host filesystem.
const SoftwareExamples = preload("res://simulation/data/software_examples.gd")
const WeatherPackage = preload("res://simulation/data/weather_reporting_package.gd")
const WeatherReport = preload("res://simulation/data/weather_routine_report.gd")
const WeatherForecast = preload("res://simulation/environment/weather_forecast.gd")
const EVENT_HISTORY_LIMIT := 3
const Decoder = preload("res://simulation/data/record_decoder.gd")
const Examples = preload("res://simulation/data/archive_examples.gd")
const Authored = preload("res://simulation/data/authored_documents.gd")
const Narrative = preload("res://simulation/data/authored_narrative.gd")
const CATEGORIES := ["ENVIRONMENTAL", "INFRASTRUCTURE", "SOFTWARE", "CORRESPONDENCE", "DOCUMENTS"]
var _records: Dictionary = {}
# Derived index of retained live routine observations; never a second owner.
var _weather_latest: Dictionary = {}
# Derived sorted IDs, at most three received event reports per source.
var _weather_events: Dictionary = {}
var _next_expiry := -1
var _unread := 0
var revision := 0
# A single committed local read/return cycle. The immutable source ID
# represents the byte-for-byte RAM copy; the archive remains the original.
const UPLOAD_COPY_SECONDS := 6
const UPLOAD_CYCLE_SECONDS := 10
var _upload_job: Dictionary = {}

func unread_count() -> int:
	return _unread

func _valid_text(value: Variant, limit: int) -> bool:
	return value is String and not value.strip_edges().is_empty() and value.length() <= limit

func _valid_generated(value: Variant) -> bool:
	if not value is Dictionary or value.size() != 4:
		return false
	if not _valid_text(value.get("title"), 160) or value.get("category") not in CATEGORIES or not value.get("size") is int or value.size <= 0 or value.size > 1000000000:
		return false
	if not value.get("fields") is Dictionary or value.fields.is_empty() or value.fields.size() > 64:
		return false
	for key in value.fields:
		if not _valid_text(key, 80):
			return false
		var field: Variant = value.fields[key]
		if field is float:
			if not is_finite(field):
				return false
		elif field is String:
			if field.length() > 2048:
				return false
		elif not field is int and not field is bool:
			return false
	return true

func _valid_record(id: Variant, record: Variant, now: int) -> bool:
	if not _valid_text(id, 160) or not record is Dictionary or record.size() != 10:
		return false
	if not _valid_text(record.get("source"), 160) or not record.get("read") is bool or not record.get("sample") is bool:
		return false
	for key in ["issued_at", "received_at", "valid_until", "expires_at"]:
		if not record.get(key) is int:
			return false
	if record.issued_at < 0 or record.received_at < record.issued_at or record.received_at > now:
		return false
	if record.valid_until != -1 and record.valid_until < record.issued_at:
		return false
	if record.expires_at != -1 and (record.expires_at <= now or record.expires_at <= record.received_at):
		return false
	if not record.get("definition") is String or not record.get("generated") is Dictionary or not record.get("routine") is bool:
		return false
	if id.begins_with(WeatherReport.PREFIX):
		var issued := WeatherReport.issued_from_id(record.source,id)
		if issued < 0 or issued != record.issued_at or not record.definition.is_empty() or record.sample or not record.routine or record.expires_at != -1:
			return false
		var expected := WeatherReport.observation(record.source,issued)
		return record.valid_until == expected.valid_until and record.generated == WeatherReport.archive_content(expected)
	if id.begins_with(WeatherForecast.PREFIX):
		if not record.definition.is_empty() or record.sample or not record.routine or record.expires_at != -1 or not _valid_generated(record.generated):
			return false
		var event := _event_payload(id,record)
		return WeatherForecast.valid_report(event,now) and record.generated == WeatherForecast.archive_content(event)
	if record.routine != (record.expires_at != -1):
		return false
	if record.definition.is_empty():
		# Reserve canonical authored identities for their actual revision.
		return id != WeatherPackage.ID and SoftwareExamples.find_id(id) < 0 and not Decoder.INPUTS.has(id) and not Authored.DEFINITIONS.has(id) and not Narrative.DEFINITIONS.has(id) and not Narrative.MANUAL_TITLES.has(id) and _valid_generated(record.generated)
	if id != record.definition or record.routine or not record.generated.is_empty():
		return false
	if record.sample:
		if Decoder.INPUTS.has(id):
			return record.source == Decoder.SOURCE and record.issued_at == record.received_at and record.valid_until == -1
		if Narrative.DEFINITIONS.has(id):
			return record.source == Narrative.PREVIEW_SOURCE and record.issued_at == record.received_at and record.valid_until == -1 and record.expires_at == -1
		if SoftwareExamples.find_id(id) >= 0:
			return record.source == SoftwareExamples.SOURCE and record.issued_at == record.received_at and record.valid_until == -1
		return Examples.AUTHORED.has(id)
	# Pre-existing local possession, distinct from remote receipts and samples.
	if Narrative.is_starting_id(id) or id == WeatherPackage.ID:
		return record.source == Narrative.STARTING_SOURCE and record.issued_at == record.received_at and record.valid_until == -1 and record.expires_at == -1
	var definition := Authored.definition(id)
	return not definition.is_empty() and record.source == definition.source and record.issued_at == definition.descriptor.issued_at and record.valid_until == -1 and record.expires_at == -1

func _store(id: String, record: Dictionary, now: int) -> bool:
	if _records.has(id) or not _valid_record(id, record, now):
		return false
	_records[id] = record.duplicate(true)
	if not record.routine and not record.read:
		_unread += 1
	if record.expires_at >= 0 and (_next_expiry < 0 or record.expires_at < _next_expiry):
		_next_expiry = record.expires_at
	revision += 1
	return true

# Commit boundaries for trusted transport/producer integrations.
# No caller may infer successful receipt from a UI selection.
func receive_authored(id: String, source: String, issued: int, now: int, sample: bool = false) -> bool:
	return _store(id, {"definition": id, "generated": {}, "source": source, "issued_at": issued,
		"received_at": now, "valid_until": -1, "expires_at": -1, "read": false,
		"sample": sample, "routine": false}, now)

# Consume only a completed validated transport receipt at the station
# interval boundary. Duplicate possession is a successful idempotent handoff,
# never a replacement of the original record or its local read state.
func commit_remote_receipt(receipt: Dictionary, now: int) -> bool:
	if receipt.size() != 5 or not receipt.get("id") is String or not receipt.get("source") is String or not receipt.get("size") is int or not receipt.get("issued_at") is int or not receipt.get("received_at") is int:
		return false
	var definition := Authored.definition(receipt.id)
	if definition.is_empty() or receipt.source != definition.source or receipt.size != definition.descriptor.size or receipt.issued_at != definition.descriptor.issued_at or receipt.received_at != now:
		return false
	if contains(receipt.id):
		var existing: Dictionary = _records[receipt.id]
		return existing.definition == receipt.id and not existing.sample and existing.source == receipt.source and existing.issued_at == receipt.issued_at and existing.received_at <= now
	return receive_authored(receipt.id, receipt.source, receipt.issued_at, now)

func commit_weather_receipt(receipt: Dictionary, now: int) -> bool:
	if receipt.get("size")==WeatherForecast.BYTES:
		return _commit_event_receipt(receipt,now)
	if not WeatherReport.valid_receipt(receipt,now):
		return false
	var source: String = receipt.source
	var id: String = receipt.id
	var previous: String = _weather_latest.get(source,"")
	if not previous.is_empty() and _records[previous].issued_at >= receipt.issued_at:
		return true
	var record := {"definition":"","generated":WeatherReport.archive_content(receipt),"source":source,
		"issued_at":receipt.issued_at,"received_at":now,"valid_until":receipt.valid_until,"expires_at":-1,
		"read":false,"sample":false,"routine":true}
	if not _store(id,record,now):
		return false
	if not previous.is_empty():
		_records.erase(previous)
	_weather_latest[source] = id
	return true

static func _event_payload(id: String, record: Dictionary) -> Dictionary:
	var fields: Dictionary = record.generated.get("fields",{})
	return {"id":id,"source":record.source,"event":fields.get("EVENT",""),
		"stage":fields.get("MILESTONE",""),"issued_at":record.issued_at,
		"valid_until":record.valid_until,"size":record.generated.get("size",0),"fields":fields.duplicate(true)}

func _commit_event_receipt(receipt: Dictionary, now: int) -> bool:
	if not WeatherForecast.valid_receipt(receipt,now):
		return false
	var source: String = receipt.source
	var id: String = receipt.id
	var payload := receipt.duplicate(true)
	payload.erase("received_at")
	if _records.has(id):
		return _event_payload(id,_records[id])==payload
	var ids: Array = _weather_events.get(source,[])
	if ids.size()>=EVENT_HISTORY_LIMIT and not WeatherForecast.earlier(_event_payload(ids[0],_records[ids[0]]),payload):
		return true
	var record := {"definition":"","generated":WeatherForecast.archive_content(payload),"source":source,
		"issued_at":payload.issued_at,"received_at":now,"valid_until":payload.valid_until,"expires_at":-1,
		"read":false,"sample":false,"routine":true}
	if not _store(id,record,now):
		return false
	ids.append(id)
	ids.sort_custom(func(a: String,b: String) -> bool:
		return WeatherForecast.earlier(_event_payload(a,_records[a]),_event_payload(b,_records[b])))
	while ids.size()>EVENT_HISTORY_LIMIT:
		_records.erase(ids.pop_front())
	_weather_events[source]=ids
	return true

# Detached payloads for station cross-owner validation; no private plan.
func weather_event_payloads() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for ids in _weather_events.values():
		for id in ids:
			result.append(_event_payload(id,_records[id]))
	return result

func weather_records() -> Dictionary:
	var result := {}
	for source in _weather_latest:
		result[source] = record(_weather_latest[source])
	return result

func receive_generated(id: String, content: Dictionary, source: String, issued: int, now: int,
		valid_until: int, expires_at: int, sample: bool = false) -> bool:
	if id.begins_with(WeatherReport.PREFIX) or id.begins_with(WeatherForecast.PREFIX):
		return false
	return _store(id, {"definition": "", "generated": content, "source": source, "issued_at": issued,
		"received_at": now, "valid_until": valid_until, "expires_at": expires_at, "read": false,
		"sample": sample, "routine": expires_at != -1}, now)

func contains(id: String) -> bool:
	return _records.has(id)

func mark_read(id: String) -> bool:
	if not _records.has(id) or _records[id].read:
		return false
	_records[id].read = true
	if not _records[id].routine:
		_unread -= 1
	revision += 1
	return true

# Cheap ordinary boundary: only inspect records when a deadline is due.
func advance_to(now: int) -> void:
	if _next_expiry < 0 or now < _next_expiry:
		return
	_next_expiry = -1
	for id in _records.keys():
		var expiry: int = _records[id].expires_at
		if expiry < 0:
			continue
		if expiry <= now:
			_records.erase(id)
			revision += 1
		elif _next_expiry < 0 or expiry < _next_expiry:
			_next_expiry = expiry

# Compact, detached projection for library/register browsing. Authorship is
# derived from the validated record representation, not retention or category.
# No body or generated fields are copied until the exact record is requested.
func index_readings() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id in _records:
		var value: Dictionary = _records[id]
		var authored: bool = not value.definition.is_empty()
		var descriptor: Dictionary = value.generated
		if authored:
			descriptor = _authored_content(value)
		# All surviving record fields and descriptor fields are validated scalars.
		var entry: Dictionary = value.duplicate()
		entry.erase("generated")
		entry["id"] = id
		entry["authored"] = authored
		entry["title"] = descriptor.title
		entry["category"] = descriptor.category
		entry["size"] = descriptor.size
		result.append(entry)
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.received_at > b.received_at if a.received_at != b.received_at else a.id < b.id)
	return result

func record(id: String) -> Dictionary:
	if not _records.has(id):
		return {}
	var value: Dictionary = _records[id].duplicate(true)
	var content: Dictionary = value.generated
	if not value.definition.is_empty():
		content = _authored_content(value)
	value["id"] = id
	value["title"] = content.title
	value["category"] = content.category
	value["size"] = content.size
	value["body"] = content.get("body", "")
	value["fields"] = content.get("fields", {}).duplicate(true)
	value.erase("generated")
	return value

# Authoring metadata is resolved only on explicit request for a possessed
# record. It is not part of index_readings() or the viewer's record payload.
# Saves retain the stable definition identity, not a second metadata copy.
func authored_metadata(id: String) -> Dictionary:
	if not contains(id) or _records[id].definition != id or not Narrative.DEFINITIONS.has(id):
		return {}
	return Narrative.DEFINITIONS[id].metadata.duplicate(true)

func _authored_content(value: Dictionary) -> Dictionary:
	if value.sample:
		return _sample_definition(value.definition)
	if value.definition == WeatherPackage.ID:
		return WeatherPackage.definition()
	if Narrative.is_starting_id(value.definition):
		return Narrative.starting_definition(value.definition)
	var definition := Authored.definition(value.definition)
	var content: Dictionary = definition.descriptor.duplicate(true)
	content["body"] = definition.body
	return content

# Fresh gameplay session only: initial possession, not an acquisition event.
# A nonempty archive is never repopulated or used to repair a loaded save.
func provision_starting_library(now: int) -> int:
	if not _records.is_empty() or now < 0:
		return 0
	var ids: Array = Narrative.STARTING_ENTERTAINMENT + Narrative.MANUAL_TITLES.keys() + [WeatherPackage.ID]
	for id in ids:
		var record := {"definition": id, "generated": {}, "source": Narrative.STARTING_SOURCE,
			"issued_at": now, "received_at": now, "valid_until": -1, "expires_at": -1,
			"read": Narrative.MANUAL_TITLES.has(id) or id == WeatherPackage.ID, "sample": false, "routine": false}
		var stored := _store(id, record, now)
		assert(stored, "Invalid starting library definition")
	return ids.size()

func _sample_definition(id: String) -> Dictionary:
	if Decoder.INPUTS.has(id):
		return Decoder.definition(id)
	if Narrative.DEFINITIONS.has(id):
		return Narrative.DEFINITIONS[id]
	var index := SoftwareExamples.find_id(id)
	if index >= 0:
		return SoftwareExamples.definition(index)
	return Examples.AUTHORED.get(id, {})

# Explicit developer preview of authored content whose world placement has
# not been assigned. No transport evidence, attachment receipt or capability.
func load_narrative_preview(now: int) -> int:
	var added := 0
	for id in Narrative.DEFINITIONS:
		if receive_authored(id, Narrative.PREVIEW_SOURCE, now, now, true):
			added += 1
	return added

# Only locally held authored packages with an explicit manifest occupy a
# cassette. A matching category, title or narrative description is insufficient.
func software_manifest(id: String) -> Dictionary:
	return _manifest_for_record(id,_records.get(id,{}))

func _manifest_for_record(id: String, record: Dictionary) -> Dictionary:
	if record.get("definition","") != id or id.is_empty():
		return {}
	if record.sample:
		return SoftwareExamples.manifest(id)
	if id == WeatherPackage.ID:
		return WeatherPackage.MANIFEST.duplicate(true)
	return Authored.definition(id).get("software",{}).duplicate(true)

# Absolute station time defines this deterministic local cycle; no UI
# callback, additional clock, simulated transport, or idle scan is needed.
func upload_ram(now: int) -> Dictionary:
	if _upload_job.is_empty():
		return {}
	var id: String = _upload_job.id
	var manifest := software_manifest(id)
	var elapsed := clampi(now-int(_upload_job.started_at),0,UPLOAD_CYCLE_SECONDS)
	return {"id": id, "name": manifest.short_name, "code": manifest.code,
		"rev": manifest.rev, "elapsed": elapsed, "duration": UPLOAD_CYCLE_SECONDS,
		"copy_seconds": UPLOAD_COPY_SECONDS, "staged": elapsed >= UPLOAD_COPY_SECONDS,
		"busy": elapsed < UPLOAD_CYCLE_SECONDS}

func stage_upload(id: String, now: int) -> bool:
	if not _upload_job.is_empty():
		return false
	var manifest := software_manifest(id)
	if manifest.get("group",-1) != SoftwareExamples.Group.UPLOAD:
		return false
	if now < int(_records[id].received_at):
		return false
	_upload_job = {"id": id, "started_at": now}
	return true

func clear_upload(id: String, now: int) -> bool:
	if _upload_job.get("id","") != id or id.is_empty() or now-int(_upload_job.started_at) < UPLOAD_CYCLE_SECONDS:
		return false
	_upload_job.clear()
	return true

func software_readings() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id in _records:
		var package := software_manifest(id)
		if package.is_empty():
			continue
		var record: Dictionary = _records[id]
		var content := _authored_content(record)
		package.merge({"id":id,"title":content.title,"size":content.size,"read":record.read,
			"source":record.source,"sample":record.sample,"received_at":record.received_at})
		result.append(package)
	result.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:
		return a.received_at < b.received_at if a.received_at != b.received_at else a.id < b.id)
	return result

func load_software_samples(now: int) -> int:
	var added := 0
	for data in SoftwareExamples.DATA:
		if receive_authored(data.id,SoftwareExamples.SOURCE,now,now,true):
			added += 1
	for id in Decoder.INPUTS:
		if receive_authored(id,Decoder.SOURCE,now,now,true):
			added += 1
	return added

func readings() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id in _records:
		result.append(record(id))
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.received_at > b.received_at if a.received_at != b.received_at else a.id < b.id)
	return result

# Explicit developer fixture. No network receipt is fabricated. Sample
# lifetime is a fixture choice, not a future weather service policy.
func load_samples(now: int) -> int:
	var added := 0
	for id in Examples.AUTHORED:
		if receive_authored(id, "LOCAL SAMPLE", now, now, true):
			added += 1
	if receive_generated("sample.weather.live", Examples.ROUTINE, "LOCAL SAMPLE", now, now, now + 300, now + 600, true):
		added += 1
	return added

func export_state() -> Dictionary:
	return {"records": _records.duplicate(true), "upload_job": _upload_job.duplicate()}

func restore_state(snapshot: Dictionary, now: int) -> bool:
	if snapshot.size() != 2 or not snapshot.get("records") is Dictionary or not snapshot.get("upload_job") is Dictionary:
		return false
	var records: Dictionary = snapshot.records
	var weather_latest := {}
	var weather_events := {}
	for id in records:
		if not _valid_record(id, records[id], now):
			return false
		if id.begins_with(WeatherReport.PREFIX):
			var source: String = records[id].source
			if weather_latest.has(source):
				return false
			weather_latest[source] = id
		elif id.begins_with(WeatherForecast.PREFIX):
			var source: String = records[id].source
			var ids: Array = weather_events.get(source,[])
			ids.append(id)
			if ids.size()>EVENT_HISTORY_LIMIT:
				return false
			weather_events[source]=ids
	for ids in weather_events.values():
		ids.sort_custom(func(a: String,b: String) -> bool:
			return WeatherForecast.earlier(_event_payload(a,records[a]),_event_payload(b,records[b])))
	var job: Dictionary = snapshot.upload_job
	if not job.is_empty():
		if job.size() != 2 or not job.get("id") is String or not job.get("started_at") is int or not records.has(job.id):
			return false
		if _manifest_for_record(job.id,records[job.id]).get("group",-1) != SoftwareExamples.Group.UPLOAD or job.started_at < records[job.id].received_at or job.started_at > now:
			return false
	# Commit only after validating the complete candidate. A rejected RAM
	# snapshot must not replace the live record set or invalidate its caches.
	_records = records.duplicate(true)
	_weather_latest = weather_latest
	_weather_events = weather_events
	_upload_job = job.duplicate()
	_next_expiry = -1
	_unread = 0
	for id in _records:
		var value: Dictionary = _records[id]
		if not value.routine and not value.read:
			_unread += 1
		if value.expires_at >= 0 and (_next_expiry < 0 or value.expires_at < _next_expiry):
			_next_expiry = value.expires_at
	revision += 1
	return true
