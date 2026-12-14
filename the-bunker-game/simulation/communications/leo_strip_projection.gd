extends RefCounted
## Experimental local-contact-anchored LEO projection. No changes to local
## pointing, acquisition, HEO or the legacy remote catalogue. Phase windows
## are canonical integer seconds; geometry is evaluated only at construction.
const Geometry = preload("res://simulation/communications/orbital_geometry.gd")
const Catalogue = preload("res://simulation/communications/orbital_catalogue.gd")
const MAP_WIDTH := 2880.0
const MERIDIAN_X := 864.0
const DEFAULT_WIDTH := 960.0
# Grazing contacts remain in native local acquisition. They are too short
# to calibrate a sensible fixed-width remote sweep.
const MIN_SWEEP_SECONDS := 60

# East component of the spacecraft relative to Meridian's rotating meridian.
# Not an Earth-fixed longitude (which can wrap rapidly near the pole).
static func east_at(elements: Dictionary, phase: int) -> float:
	var p := Geometry.position_at(elements, phase)
	var angle := deg_to_rad(float(Geometry.MERIDIAN.longitude)) + TAU * 4.0 * float(Geometry.cycle_phase(phase)) / float(Geometry.CYCLE_SECONDS)
	return -sin(angle) * p[0] + cos(angle) * p[1]

# Each native local contact supplies duration and timing; infer sweep direction
# from the eastward motion around its midpoint. Linear motion is a deliberate
# gameplay abstraction, not a radio footprint inferred from altitude.
static func passes(catalogue: Catalogue, id: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not catalogue.protocol_id(id).begins_with("LEO-"):
		return result
	var elements := catalogue.definition(id)
	for window in catalogue.local_cycle_windows(id):
		var start: int = window[0]
		var end: int = window[1]
		if end - start < MIN_SWEEP_SECONDS:
			continue
		var middle := start + ((end - start) >> 1)
		var direction := 1 if east_at(elements, middle + 10) >= east_at(elements, middle - 10) else -1
		result.append({"start": start, "end": end, "direction": direction})
	return result

# A pass covers Meridian for [start,end). At the boundaries its leading/
# trailing edges coincide with Meridian. Keep the unwrapped center for
# visualization; callers may clip the rectangle to map bounds.
static func center_at(pass_record: Dictionary, phase: float, width: float = DEFAULT_WIDTH) -> float:
	var duration := float(pass_record.end - pass_record.start)
	return MERIDIAN_X + float(pass_record.direction) * width * ((phase - float(pass_record.start)) / duration - 0.5)

# Round the time translation once, so every site has the same contact length
# for a pass, and the Meridian reference reproduces the original windows.
# Rounding error is at most half a second; merge overlaps on the cycle.
static func windows_for(pass_records: Array[Dictionary], x: float, width: float = DEFAULT_WIDTH) -> Array:
	assert(is_finite(width) and width > 0.0 and width <= MAP_WIDTH)
	assert(is_finite(x) and x >= 0.0 and x <= MAP_WIDTH)
	var cycle := Geometry.CYCLE_SECONDS
	var pieces: Array = []
	for p in pass_records:
		var duration: int = p.end - p.start
		var shift := roundi(float(p.direction) * (x - MERIDIAN_X) * float(duration) / width)
		var start := posmod(int(p.start) + shift, cycle)
		var end := start + duration
		pieces.append([start, mini(end, cycle)])
		if end > cycle:
			pieces.append([0, end - cycle])
	pieces.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
	var merged: Array = []
	for piece in pieces:
		if not merged.is_empty() and int(piece[0]) <= int(merged[-1][1]):
			merged[-1][1] = maxi(int(merged[-1][1]), int(piece[1]))
		else:
			merged.append(piece.duplicate())
	if merged.size() > 1 and merged[0][0] == 0 and merged[-1][1] == cycle:
		var first: Array = merged.pop_front()
		merged[-1][1] = cycle + int(first[1])
	return merged

# Current absolute scenario-clock view, using the existing baseline offset.
static func contact_at(pass_records: Array[Dictionary], x: float, now: int, width: float = DEFAULT_WIDTH) -> Dictionary:
	return Catalogue.contact_at(windows_for(pass_records, x, width), now, Catalogue.Baseline.SCENARIO_PHASE_OFFSET)


# Presentation projection of the SAME unwrapped passes used by windows_for.
# Return only strips intersecting the full panorama at this absolute scenario
# time. Preserve true boundaries (including off-map portions) so the painter
# can clip without inventing a physical boundary at the crop edge.
# Width can be very small in an authored draft: consider all cycle copies
# that intersect the map, not just the nearest local pass.
static func active_spans(pass_records: Array[Dictionary], now: int, width: float = DEFAULT_WIDTH, view_min: float = 0.0, view_max: float = MAP_WIDTH) -> Array[Dictionary]:
	assert(is_finite(width) and width > 0.0 and width <= MAP_WIDTH)
	assert(is_finite(view_min) and is_finite(view_max) and view_min < view_max)
	var result: Array[Dictionary] = []
	var phase := float(Geometry.cycle_phase(now, Catalogue.Baseline.SCENARIO_PHASE_OFFSET))
	var cycle := float(Geometry.CYCLE_SECONDS)
	for p in pass_records:
		var duration := float(p.end - p.start)
		var velocity := float(p.direction) * width / duration
		var initial_center := MERIDIAN_X - float(p.direction) * width * 0.5
		var first := float(p.start) + (view_min - width * 0.5 - initial_center) / velocity
		var last := float(p.start) + (view_max + width * 0.5 - initial_center) / velocity
		var lo := ceili((minf(first,last) - phase) / cycle)
		var hi := floori((maxf(first,last) - phase) / cycle)
		for copy in range(lo,hi+1):
			var center := center_at(p,phase+float(copy)*cycle,width)
			var left := center-width*0.5
			var right := center+width*0.5
			if right > view_min and left < view_max:
				result.append({"left": left, "right": right, "direction": int(p.direction)})
	return result
