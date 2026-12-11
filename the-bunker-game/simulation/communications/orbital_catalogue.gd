extends RefCounted
## Immutable catalogue snapshots. The known snapshot is independently
## provisioned from explicit scenario IDs, never from live world readings.
const Geometry = preload("res://simulation/communications/orbital_geometry.gd")
const Baseline = preload("res://simulation/communications/orbital_baseline.gd")

var _records: Dictionary = {}
var _protocol_ids: Dictionary = {}
var _object_ids: Dictionary = {}
var _remote: Dictionary = {}
var _crosslinks: Dictionary = {}

# The station validates membership before constructing a replacement.
static func valid_known_ids(ids: Array) -> bool:
	var seen := {}
	for id in ids:
		if not id is String or not id in Baseline.KNOWN_IDS or seen.has(id):
			return false
		seen[id] = true
	return true

func _init(world_catalogue: bool = false, known_ids: Variant = null) -> void:
	var ids: Array = Baseline.RECORDS.keys() if world_catalogue else Baseline.KNOWN_IDS
	if known_ids != null:
		assert(not world_catalogue and known_ids is Array and valid_known_ids(known_ids), "Invalid known catalogue membership")
		ids = known_ids
	for id in ids:
		var record: Dictionary = Baseline.RECORDS[id].duplicate(true)
		assert(Geometry.valid_elements(record) and valid_windows(record.windows), "Invalid baked orbital record: " + String(id))
		_records[id] = record
		var serial := int(String(id).get_slice("-", 1))
		var protocol := "LEO-%03d" % serial if serial <= 20 else "HEO-%03d" % (serial - 20)
		assert(not _object_ids.has(protocol), "Duplicate orbital protocol identity")
		_protocol_ids[id] = protocol
		_object_ids[protocol] = id
	# Each catalogue owns detached compatible contact records, never live world data.
	for site in Baseline.REMOTE_SITES:
		var source: Dictionary = Baseline.REMOTE_SITES[site]
		assert(Geometry.valid_observer(source.observer), "Invalid remote observer: " + String(site))
		var entries: Dictionary = {}
		for id in source.windows:
			assert(Baseline.RECORDS.has(id) and valid_windows(source.windows[id]), "Invalid remote contact: " + String(site) + "/" + String(id))
			if _records.has(id):
				entries[id] = source.windows[id].duplicate(true)
		_remote[site] = {"observer": source.observer.duplicate(true), "windows": entries}
	for edge in Baseline.CROSSLINKS:
		var entry: Dictionary = Baseline.CROSSLINKS[edge]
		assert(Baseline.RECORDS.has(entry.a) and Baseline.RECORDS.has(entry.b) and valid_windows(entry.windows), "Invalid orbital crosslink: " + String(edge))
		if _records.has(entry.a) and _records.has(entry.b):
			_crosslinks[edge] = entry.duplicate(true)

func ids() -> Array[String]:
	var result: Array[String] = []
	for id in _records:
		result.append(String(id))
	result.sort()
	return result

func definition(id: String) -> Dictionary:
	if not _records.has(id):
		return {}
	var record: Dictionary = _records[id].duplicate(true)
	record.erase("windows")
	record["id"] = id
	return record

# Canonical non-overlapping half-open cycle intervals. A seam-crossing interval
# starts in the cycle and ends beyond it. Full-cycle visibility is special.
static func valid_windows(windows: Array) -> bool:
	var cycle := Geometry.CYCLE_SECONDS
	var previous_end := -1
	for item in windows:
		if not item is Array or item.size() != 2 or not item[0] is int or not item[1] is int:
			return false
		var start: int = item[0]
		var end: int = item[1]
		if start < 0 or start >= cycle or end <= start or end > start + cycle or start <= previous_end:
			return false
		if end - start == cycle and (start != 0 or windows.size() != 1):
			return false
		previous_end = end
	if not windows.is_empty() and previous_end >= cycle + int(windows[0][0]):
		return windows.size() == 1 and windows[0] == [0, cycle]
	return true

# Caller supplies validated windows. Return absolute scenario times, never
# confuse phase with game time. Continuous/no-contact cases have no fake LOS/AOS.
static func contact_at(windows: Array, now: int, offset: int = 0) -> Dictionary:
	var result := {"visible": false, "has_contact": not windows.is_empty(), "continuous": false,
		"start": null, "end": null, "seconds_to_start": null, "seconds_remaining": 0}
	if windows.is_empty():
		return result
	var cycle := Geometry.CYCLE_SECONDS
	if windows.size() == 1 and windows[0] == [0, cycle]:
		result.visible = true
		result.continuous = true
		result.seconds_to_start = 0
		result.seconds_remaining = null
		return result
	var phase := Geometry.cycle_phase(now, offset)
	# Validated half-open windows have strictly increasing ends. Only the
	# last interval can survive from the previous cycle. Otherwise find the
	# first end strictly after phase, or wrap to the next cycle's first.
	var last: Array = windows[-1]
	var shift := 0
	var item: Array
	if int(last[1]) - cycle > phase:
		item = last
		shift = -cycle
	else:
		var low := 0
		var high := windows.size()
		while low < high:
			var mid := low + ((high - low) >> 1)
			if int(windows[mid][1]) <= phase:
				low = mid + 1
			else:
				high = mid
		if low == windows.size():
			low = 0
			shift = cycle
		item = windows[low]
	var start: int = int(item[0]) + shift
	var end: int = int(item[1]) + shift
	result.visible = start <= phase
	result.start = now + start - phase
	result.end = now + end - phase
	result.seconds_to_start = maxi(0, start - phase)
	result.seconds_remaining = end - phase if result.visible else 0
	return result

# Known local contact timing only. No analytic pointing or marker allocation.
func local_cycle_windows(id: String) -> Array:
	return _records.get(id, {}).get("windows", []).duplicate(true)

func contact_window(id: String, now: int) -> Dictionary:
	if not _records.has(id):
		return {}
	var record: Dictionary = _records[id]
	var window := contact_at(record.windows, now, Baseline.SCENARIO_PHASE_OFFSET)
	window["id"] = id
	window["designation"] = record.designation
	return window

func prediction(id: String, now: int) -> Dictionary:
	if not _records.has(id):
		return {}
	var record: Dictionary = _records[id]
	var prediction := contact_at(record.windows, now, Baseline.SCENARIO_PHASE_OFFSET)
	prediction["id"] = id
	prediction["designation"] = record.designation
	var current := Geometry.pointing(record, now, Geometry.MERIDIAN, Baseline.SCENARIO_PHASE_OFFSET)
	prediction["current_pointing"] = current
	# Predicted marker, not actual observed antenna/radio state.
	var marker: Dictionary = current.duplicate(true)
	if not prediction.visible and prediction.has_contact:
		marker = Geometry.pointing(record, int(prediction.start), Geometry.MERIDIAN, Baseline.SCENARIO_PHASE_OFFSET)
	prediction["marker"] = marker if prediction.has_contact else {}
	return prediction

func predictions(now: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id in ids():
		result.append(prediction(id, now))
	return result

# Remote ground geometry is independent of Meridian's local horizon. An absent
# compatible edge is not a prediction of blackout; it is not a route candidate.
func remote_sites() -> Array[String]:
	var result: Array[String] = []
	for site in _remote:
		result.append(String(site))
	result.sort()
	return result

func remote_observer(site: String) -> Dictionary:
	if not _remote.has(site):
		return {}
	return _remote[site].observer.duplicate(true)

func remote_ids(site: String) -> Array[String]:
	var result: Array[String] = []
	if _remote.has(site):
		for id in _remote[site].windows:
			result.append(String(id))
	result.sort()
	return result

func remote_contact(id: String, site: String, now: int) -> Dictionary:
	if not _records.has(id) or not _remote.has(site) or not _remote[site].windows.has(id):
		return {}
	var reading := contact_at(_remote[site].windows[id], now, Baseline.SCENARIO_PHASE_OFFSET)
	reading["id"] = id
	reading["site"] = site
	return reading

# Current simultaneous geometric opportunity only. This is not authorization,
# verification, receiver readiness or a guarantee of available service.
# No fabricated future intersection AOS when the two individual windows differ.
func simultaneous_contact(id: String, site: String, now: int) -> Dictionary:
	var remote := remote_contact(id, site, now)
	if remote.is_empty():
		return {}
	var local := contact_at(_records[id].windows, now, Baseline.SCENARIO_PHASE_OFFSET)
	var visible: bool = local.visible and remote.visible
	var remaining: Variant = 0
	if visible:
		if local.continuous:
			remaining = remote.seconds_remaining
		elif remote.continuous:
			remaining = local.seconds_remaining
		else:
			remaining = mini(int(local.seconds_remaining), int(remote.seconds_remaining))
	return {"id": id, "site": site, "visible": visible, "seconds_remaining": remaining}

# Detached compatible endpoints and independent predicted contact windows.
func crosslink_ids() -> Array[String]:
	var result: Array[String] = []
	for id in _crosslinks:
		result.append(String(id))
	result.sort()
	return result

func crosslink_definition(id: String) -> Dictionary:
	if not _crosslinks.has(id):
		return {}
	var record: Dictionary = _crosslinks[id]
	return {"a": record.a, "b": record.b}

func crosslink_contact(id: String, now: int) -> Dictionary:
	if not _crosslinks.has(id):
		return {}
	return contact_at(_crosslinks[id].windows, now, Baseline.SCENARIO_PHASE_OFFSET)

func crosslink_visible(id: String, now: int) -> bool:
	if not _crosslinks.has(id):
		return false
	var record: Dictionary = _crosslinks[id]
	return Geometry.crosslink_visible(_records[record.a], _records[record.b], now, Baseline.SCENARIO_PHASE_OFFSET)

# Fixed initial protocol identities. A future display rename must not change
# this alias or the stable internal object ID.
func protocol_id(id: String) -> String:
	return _protocol_ids.get(id, "")

func object_id(protocol: String) -> String:
	return _object_ids.get(protocol, "")

# Direct analytical pointing for a known record; no contact search or UI marker.
func pointing_at(id: String, now: int) -> Dictionary:
	if not _records.has(id):
		return {}
	return Geometry.pointing(_records[id], now, Geometry.MERIDIAN, Baseline.SCENARIO_PHASE_OFFSET)

# Bounded forecast in absolute scenario time, clipped to the requested horizon.
func local_forecast(id: String, now: int, horizon: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not _records.has(id) or horizon <= 0:
		return result
	var limit := now + mini(horizon, Geometry.CYCLE_SECONDS)
	var cursor := now
	while cursor < limit:
		var contact := contact_at(_records[id].windows, cursor, Baseline.SCENARIO_PHASE_OFFSET)
		if not contact.has_contact:
			break
		if contact.continuous:
			result.append({"start": cursor, "end": limit})
			break
		var start := maxi(cursor, int(contact.start))
		var end := mini(limit, int(contact.end))
		if start >= limit or end <= start:
			break
		result.append({"start": start, "end": end})
		cursor = end
	return result
