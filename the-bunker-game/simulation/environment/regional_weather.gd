extends RefCounted
## Private actual regional weather owner. One admitted plan at a time.
## The station authorizes time; no wall clock, background process or UI.
const Trajectory = preload("res://simulation/environment/weather_trajectory.gd")
const Forecast = preload("res://simulation/environment/weather_forecast.gd")
const Generator = preload("res://simulation/environment/weather_generator.gd")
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
# -1 disables autonomous generation (controlled fixtures). Otherwise the
# anchor is scenario start or the last committed plan end. Deadline derives
# from anchor and sequence; it is not an independent saved clock.
var _generation_anchor := -1
var _generation_due := -1

func _init(coordinates: Dictionary = {}, reporting_sources: Array = []) -> void:
	_coordinates = coordinates.duplicate(true)
	for source in reporting_sources:
		if _coordinates.has(source) and _coordinates.has("MERIDIAN"):
			_reporting_coordinates[source] = _coordinates[source]

func enable_generation(scenario_start: int) -> bool:
	if _generation_anchor>=0 or _sequence!=0 or not _plan.is_empty() or scenario_start<0 or _coordinates.is_empty():
		return false
	var due := Generator.admission_at(0,scenario_start)
	if due<0:
		return false
	_generation_anchor=scenario_start
	_generation_due=due
	return true

func generation_due(now: int) -> bool:
	return _generation_due>=0 and now>=_generation_due

func advance_generation(now: int, observer: Callable = Callable()) -> void:
	if not generation_due(now) or not _plan.is_empty():
		return
	# Normal station advancement visits every integer second. Never create
	# retroactive observations when called at an arbitrary later boundary.
	var plan := Generator.plan_for(_sequence,_generation_anchor)
	if not plan.is_empty() and now>_generation_due:
		plan.start=int(plan.start)+now-_generation_due
	if plan.is_empty() or not admit(plan,now,observer):
		# Invalid/unrepresentable input cannot cause a repeated idle attempt.
		_generation_anchor=-1
		_generation_due=-1
		push_error("Invalid autonomous weather plan")

func has_plan() -> bool:
	return not _plan.is_empty()

# Developer-only retirement: do not replay or manufacture observations.
# Caller records the cancellation in retained issue provenance first.
func cancel(now: int) -> bool:
	if not has_plan() or now<_admitted_at or now>=_end:
		return false
	_retire()
	if _generation_anchor>=0:
		_generation_anchor=now
		_generation_due=Generator.admission_at(_sequence,now)
	return true

func next_event_id() -> String:
	return "weather.event/%d" % (_sequence + 1)

func admit(plan: Dictionary, now: int, observer: Callable = Callable()) -> bool:
	if not _plan.is_empty() or now < 0 or _sequence >= Trajectory.MAX_TIME or not Trajectory.valid_plan(plan):
		return false
	if plan.id != next_event_id() or plan.start < now or _coordinates.is_empty():
		return false
	_sequence += 1
	_prepare(plan,now)
	if _generation_anchor>=0:
		_generation_anchor=_end
		_generation_due=Generator.admission_at(_sequence,_generation_anchor)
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
	return {"sequence":_sequence,"plan":_plan.duplicate(true),"admitted_at":_admitted_at,"generation_anchor":_generation_anchor}

# Restore without executing consequences: exposures and cursor are pure
# derived state. A finished plan must already have been retired.
func restore_state(snapshot: Dictionary, now: int, scenario_start: int) -> bool:
	if snapshot.size() != 4 or not snapshot.get("generation_anchor") is int or not snapshot.get("sequence") is int or snapshot.sequence < 0 or snapshot.sequence > Trajectory.MAX_TIME or not snapshot.get("plan") is Dictionary or not snapshot.get("admitted_at") is int:
		return false
	var plan: Dictionary = snapshot.plan
	var anchor: int = snapshot.generation_anchor
	if anchor < -1:
		return false
	var due := -1
	if anchor>=0:
		if anchor<scenario_start or anchor>Trajectory.MAX_TIME or _coordinates.is_empty():
			return false
		if snapshot.sequence==0 and anchor!=scenario_start:
			return false
		if plan.is_empty() and anchor>now:
			return false
		if not plan.is_empty() and (not Trajectory.valid_plan(plan) or anchor!=Trajectory.end_at(plan)):
			return false
		due=Generator.admission_at(snapshot.sequence,anchor)
		if due>=0 and due<=now:
			return false
	if plan.is_empty():
		if snapshot.admitted_at != -1:
			return false
		_retire()
		_sequence = snapshot.sequence
		_generation_anchor=anchor
		_generation_due=due
		return true
	if _coordinates.is_empty() or snapshot.sequence <= 0 or not Trajectory.valid_plan(plan) or plan.id != "weather.event/%d" % snapshot.sequence:
		return false
	if snapshot.admitted_at < scenario_start or snapshot.admitted_at > now or plan.start < snapshot.admitted_at or Trajectory.end_at(plan) <= now:
		return false
	_sequence = snapshot.sequence
	_prepare(plan,snapshot.admitted_at)
	_generation_anchor=anchor
	_generation_due=due
	advance_to(now)
	return true
