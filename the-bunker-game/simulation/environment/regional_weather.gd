extends RefCounted
## Private actual regional weather owner. One admitted plan at a time.
## The station authorizes time; no wall clock, background process or UI.
const Trajectory = preload("res://simulation/environment/weather_trajectory.gd")
const Forecast = preload("res://simulation/environment/weather_forecast.gd")
var _coordinates: Dictionary
var _reporting_coordinates: Dictionary = {}
var _sequence := 0
var _plan: Dictionary = {}
var _admitted_at := -1
# Derived, reconstructed once from immutable plan/geometry on admission/load.
var _schedule: Array[Dictionary] = []
var _cursor := 0
var _opportunities: Array[Dictionary] = []
var _observation_cursor := 0
var _exposed: Dictionary = {}
var _next_due := -1
var _end := -1

func _init(coordinates: Dictionary = {}, reporting_sources: Array = []) -> void:
	_coordinates = coordinates.duplicate(true)
	for source in reporting_sources:
		if _coordinates.has(source) and _coordinates.has("MERIDIAN"):
			_reporting_coordinates[source] = _coordinates[source]

func next_event_id() -> String:
	return "weather.event/%d" % (_sequence + 1)

func admit(plan: Dictionary, now: int, observer: Callable = Callable()) -> bool:
	if not _plan.is_empty() or now < 0 or _sequence >= Trajectory.MAX_TIME or not Trajectory.valid_plan(plan):
		return false
	if plan.id != next_event_id() or plan.start < now or _coordinates.is_empty():
		return false
	_sequence += 1
	_prepare(plan,now)
	# Immediate scripted admission consumes boundaries at the current second,
	# not on the next tick. No retroactive admission or observations.
	advance_to(now,observer)
	return true

func _prepare(plan: Dictionary, admitted_at: int) -> void:
	_plan = plan.duplicate(true)
	_admitted_at = admitted_at
	_schedule = Trajectory.exposure_schedule(_plan,_coordinates)
	_opportunities = Forecast.schedule(_plan,_admitted_at,_reporting_coordinates)
	_cursor = 0
	_observation_cursor = 0
	_exposed.clear()
	_end = Trajectory.end_at(_plan)
	_set_next_due()

func _set_next_due() -> void:
	_next_due = int(_schedule[_cursor].time) if _cursor < _schedule.size() else _end
	if _observation_cursor < _opportunities.size():
		_next_due = mini(_next_due,int(_opportunities[_observation_cursor].time))

func _retire() -> void:
	_plan.clear()
	_admitted_at = -1
	_schedule.clear()
	_opportunities.clear()
	_cursor = 0
	_observation_cursor = 0
	_exposed.clear()
	_next_due = -1
	_end = -1

# Normal idle/steady advancement is one scalar comparison. At a boundary
# process only due rows in the canonical order; no full site scan.
func has_due(now: int) -> bool:
	return _next_due >= 0 and now >= _next_due

func advance_to(now: int, observer: Callable = Callable()) -> void:
	if not has_due(now):
		return
	while _cursor < _schedule.size() and int(_schedule[_cursor].time) <= now:
		var row: Dictionary = _schedule[_cursor]
		if row.kind == "ARRIVAL":
			_exposed[row.source] = row.time
		else:
			_exposed.erase(row.source)
		_cursor += 1
	# Actual exposure is coherent before same-second observations. Final
	# clearance observations are processed before retiring the plan.
	# Restore and geometry-only seeks have no observer and replay nothing.
	while _observation_cursor < _opportunities.size() and int(_opportunities[_observation_cursor].time) <= now:
		var opportunity: Dictionary = _opportunities[_observation_cursor]
		if observer.is_valid() and int(opportunity.time) == now:
			observer.call(_plan,_admitted_at,opportunity.source,_reporting_coordinates[opportunity.source],_coordinates["MERIDIAN"],opportunity.stage,now)
		_observation_cursor += 1
	if now >= _end:
		_retire()
	else:
		_set_next_due()

func is_exposed(source: String) -> bool:
	return _exposed.has(source)

# Internal diagnostics / future model integration only. Never publish as
# operator knowledge. All returned mutable containers are detached.
func exposure_reading() -> Dictionary:
	return {"plan":_plan.duplicate(true),"exposed":_exposed.duplicate(),"next_due":_next_due}

func export_state() -> Dictionary:
	return {"sequence":_sequence,"plan":_plan.duplicate(true),"admitted_at":_admitted_at}

# Restore without executing consequences: exposures and cursor are pure
# derived state. A finished plan must already have been retired.
func restore_state(snapshot: Dictionary, now: int, scenario_start: int) -> bool:
	if snapshot.size() != 3 or not snapshot.get("sequence") is int or snapshot.sequence < 0 or snapshot.sequence > Trajectory.MAX_TIME or not snapshot.get("plan") is Dictionary or not snapshot.get("admitted_at") is int:
		return false
	var plan: Dictionary = snapshot.plan
	if plan.is_empty():
		if snapshot.admitted_at != -1:
			return false
		_retire()
		_sequence = snapshot.sequence
		return true
	if _coordinates.is_empty() or snapshot.sequence <= 0 or not Trajectory.valid_plan(plan) or plan.id != "weather.event/%d" % snapshot.sequence:
		return false
	if snapshot.admitted_at < scenario_start or snapshot.admitted_at > now or plan.start < snapshot.admitted_at or Trajectory.end_at(plan) <= now:
		return false
	_sequence = snapshot.sequence
	_prepare(plan,snapshot.admitted_at)
	advance_to(now)
	return true
