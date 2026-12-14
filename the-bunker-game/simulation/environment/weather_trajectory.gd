extends RefCounted
## Pure analytical regional strip geometry. No clock, random state, UI,
## equipment, transport or environmental effects are owned here.
## Coordinates are integer fractions of the fixed authored horizontal region.
const REGION_SPAN := 1000000
const MAX_TIME := 2147483647
const MAX_INTENSITY := 1000

# Exact ceiling division of bounded nonnegative integer travel distances.
@warning_ignore("integer_division")
static func _travel_seconds(distance: int, speed: int) -> int:
	return (distance + speed - 1) / speed

static func _end_unchecked(plan: Dictionary) -> int:
	var hold: Dictionary = plan.hold
	if not hold.is_empty() and hold.dissipate:
		return int(plan.start) + _travel_seconds(hold.distance,plan.speed) + int(hold.seconds)
	return int(plan.start) + _travel_seconds(REGION_SPAN + int(plan.width),plan.speed) + int(hold.get("seconds",0))

# Explicit data-only plans, suitable for detached persistence and admission.
# Direction +1 enters x=0, -1 enters x=REGION_SPAN. A hold distance is
# measured along travel from that entry, not in presentation coordinates.
static func valid_plan(value: Variant) -> bool:
	if not value is Dictionary or value.size() != 8:
		return false
	for field in ["id","type"]:
		if not value.get(field) is String or value[field].strip_edges().is_empty() or value[field].length() > 128:
			return false
	for field in ["start","direction","width","speed","intensity"]:
		if not value.get(field) is int:
			return false
	if value.start < 0 or value.start > MAX_TIME or value.direction not in [-1,1]:
		return false
	if value.width < 1 or value.width > REGION_SPAN or value.speed < 1 or value.speed > REGION_SPAN or value.intensity < 1 or value.intensity > MAX_INTENSITY:
		return false
	if not value.get("hold") is Dictionary:
		return false
	var hold: Dictionary = value.hold
	if not hold.is_empty():
		if hold.size() != 3 or not hold.get("distance") is int or not hold.get("seconds") is int or not hold.get("dissipate") is bool:
			return false
		if hold.distance < 0 or hold.distance > REGION_SPAN or hold.seconds < 1 or hold.seconds > MAX_TIME:
			return false
	return _end_unchecked(value) <= MAX_TIME

static func valid_coordinate(value: Variant) -> bool:
	return value is int and value >= 0 and value <= REGION_SPAN

# Whole-second convention: evaluate continuous geometry at integer station
# boundaries. Leading edge inclusive, trailing edge exclusive. Round both
# crossings upward, so an entirely sub-tick visit has no discrete exposure.
static func end_at(plan: Dictionary) -> int:
	return _end_unchecked(plan) if valid_plan(plan) else -1

static func _crossing(plan: Dictionary, distance: int) -> int:
	var hold: Dictionary = plan.hold
	var delay := 0
	# Equality is reached before the hold; do not delay the crossing of a
	# leading or trailing edge which is already at its exact threshold.
	if not hold.is_empty() and distance > int(hold.distance):
		if hold.dissipate:
			return -1
		delay = hold.seconds
	return int(plan.start) + _travel_seconds(distance,plan.speed) + delay

static func _exposure_unchecked(plan: Dictionary, x: int) -> Dictionary:
	var distance := x if plan.direction == 1 else REGION_SPAN - x
	var arrival := _crossing(plan,distance)
	if arrival < 0:
		return {}
	var clearance := _crossing(plan,distance + int(plan.width))
	if clearance < 0:
		clearance = _end_unchecked(plan)
	if arrival >= clearance:
		return {}
	return {"arrival":arrival,"clearance":clearance}

static func exposure(plan: Dictionary, x: int) -> Dictionary:
	if not valid_plan(plan) or not valid_coordinate(x):
		return {}
	return _exposure_unchecked(plan,x)

# Optional private geometry query at a station boundary. This is actual
# truth and must never be directly published as an operator forecast.
static func bounds_at(plan: Dictionary, now: int) -> Dictionary:
	if not valid_plan(plan) or now < int(plan.start) or now >= _end_unchecked(plan):
		return {}
	var elapsed := now - int(plan.start)
	var distance := elapsed * int(plan.speed)
	var hold: Dictionary = plan.hold
	if not hold.is_empty() and distance > int(hold.distance):
		distance = maxi(hold.distance,distance - int(hold.seconds) * int(plan.speed))
	var leading := distance if plan.direction == 1 else REGION_SPAN - distance
	return {"leading":leading,"trailing":leading - int(plan.direction) * int(plan.width)}

# Build once at admission from actual immutable ground coordinates. No
# per-tick node scan, sampled trajectory, or independent per-node clock.
# Clearances precede arrivals at equal seconds, then stable source identity.
# Invalid input or a valid plan with no discrete visits yields an empty list.
static func exposure_schedule(plan: Dictionary, coordinates: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not valid_plan(plan):
		return result
	for source in coordinates:
		if not source is String or source.is_empty() or not valid_coordinate(coordinates[source]):
			return []
		var visit := _exposure_unchecked(plan,coordinates[source])
		if visit.is_empty():
			continue
		result.append({"event":plan.id,"source":source,"kind":"ARRIVAL","time":visit.arrival})
		result.append({"event":plan.id,"source":source,"kind":"CLEARANCE","time":visit.clearance})
	result.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:
		if a.time != b.time:
			return a.time < b.time
		if a.kind != b.kind:
			return a.kind == "CLEARANCE"
		return a.source < b.source)
	return result
