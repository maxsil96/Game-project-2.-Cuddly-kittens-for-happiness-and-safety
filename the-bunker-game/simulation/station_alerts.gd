extends RefCounted
## Source-owned current conditions; no equipment knowledge or simulation writes.
enum Severity { ADVISORY = 1, CAUTION = 2, WARNING = 3 }
enum Observation { CONFIRMED, STALE }

var _sources: Dictionary = {}
var _source_times: Dictionary = {}

static func valid_source(source: String) -> bool:
	return not source.is_empty() and source == source.strip_edges() and not source.contains("/")

static func _nonempty_string(value: Variant) -> bool:
	return value is String and not value.strip_edges().is_empty()

# Each submission replaces only this source's complete active collection.
# Invalid batches leave all records and timestamps untouched. Same-time
# submissions are valid: operator commands need not advance simulation time.
func replace_source_conditions(source: String, conditions: Array, scenario_seconds: int) -> bool:
	if not valid_source(source) or scenario_seconds < 0 or scenario_seconds < int(_source_times.get(source, -1)):
		return false
	var previous: Dictionary = _sources.get(source, {})
	var next: Dictionary = {}
	for condition in conditions:
		if not condition is Dictionary:
			return false
		var id: Variant = condition.get("id")
		var severity: Variant = condition.get("severity")
		var observation: Variant = condition.get("observation", Observation.CONFIRMED)
		var equipment: Variant = condition.get("equipment_id", "")
		var destination: Variant = condition.get("destination", {})
		if not _nonempty_string(id) or id != id.strip_edges() or next.has(id):
			return false
		if not severity is int or severity < Severity.ADVISORY or severity > Severity.WARNING:
			return false
		if not observation is int or observation not in [Observation.CONFIRMED, Observation.STALE]:
			return false
		if not _nonempty_string(condition.get("caption")) or not _nonempty_string(condition.get("description")):
			return false
		if not equipment is String or not destination is Dictionary:
			return false
		if not destination.is_empty():
			if not _nonempty_string(destination.get("system")) or not _nonempty_string(destination.get("instrument")) or not destination.get("equipment", "") is String:
				return false
		var prior: Dictionary = previous.get(id, {})
		if observation == Observation.STALE:
			# An unavailable observation cannot establish a new fault or change
			# its last known details. The producer must explicitly retain it.
			if prior.is_empty():
				return false
			var stale := prior.duplicate(true)
			stale.observation = Observation.STALE
			next[id] = stale
			continue
		var route := {}
		if not destination.is_empty():
			route = {"system": destination.system, "instrument": destination.instrument,
				"equipment": destination.get("equipment", "")}
		var raised := scenario_seconds if prior.is_empty() else int(prior.raised_at)
		var severity_changed := scenario_seconds if prior.is_empty() or prior.severity != severity else int(prior.severity_changed_at)
		next[id] = {"id": id, "source": source, "key": source + "/" + id,
			"equipment_id": equipment, "severity": severity,
			"caption": condition.caption, "description": condition.description,
			"destination": route, "observation": Observation.CONFIRMED,
			"raised_at": raised, "severity_changed_at": severity_changed,
			"last_confirmed_at": scenario_seconds}
	_sources[source] = next
	_source_times[source] = scenario_seconds
	return true

# Detached active readings, ordered consistently irrespective of source
# submission order, measurement updates or dictionary insertion order.
func readings() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for records in _sources.values():
		for record in records.values():
			result.append(record.duplicate(true))
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.severity != b.severity:
			return a.severity > b.severity
		if a.raised_at != b.raised_at:
			return a.raised_at < b.raised_at
		return String(a.key) < String(b.key))
	return result
