extends RefCounted
## Presentation-only two-carriage route coordination. Real work clocks and
## custody never depend on this planner. Conservative swept AABBs are checked
## adaptively; a rejected candidate need not be a collision.
const Rails = preload("res://ui/warehouse_rail_topology.gd")
const HALF := Vector2(20.0, 9.0)
const CLEARANCE := 0.5
const MAX_CHECKS := 48
const MAX_SUBDIVISION := 9
const BIASES := [0.0, 0.35, -0.35, 0.6, -0.6]

static func movement_seconds(entry: Dictionary) -> float:
	return float(maxi(1, int(entry.get("duration", 1)) - int(entry.get("transfer_dwell_seconds", 0))))

static func phase(entry: Dictionary) -> float:
	return clampf(float(int(entry.get("duration", 1)) - int(entry.get("remaining", 0))) / movement_seconds(entry), 0.0, 1.0)

static func curve(start: float = 0.0, mapped: float = 0.0, bias: float = 0.0) -> Dictionary:
	return {"start": start, "mapped": mapped, "bias": clampf(bias, -0.6, 0.6)}

# Monotone quadratic remapping of remaining work. Replanning anchors
# at the currently displayed fraction, not the original linear clock.
static func map_progress(progress: float, mapping: Dictionary) -> float:
	var start := float(mapping.get("start", 0.0))
	var mapped := float(mapping.get("mapped", 0.0))
	if start >= 1.0:
		return 1.0
	var t := clampf((progress - start) / (1.0 - start), 0.0, 1.0)
	return lerpf(mapped, 1.0, t + float(mapping.get("bias", 0.0)) * t * (1.0 - t))

# Authoritative paths retain exact integer-second and section boundaries.
# A local speed bias within each interval is only a cosmetic interpolation.
static func route_progress(route: Dictionary, progress: float, mapping: Dictionary, duration: float) -> float:
	if not route.has("spans") or route.weight <= 0:
		return map_progress(progress, mapping)
	var p := clampf(progress, 0.0, 1.0)
	var lo := floorf(p * duration + 0.000001) / duration
	var hi := minf(1.0, lo + 1.0 / duration)
	var previous := 0.0
	for span in route.spans:
		var boundary := float(span.weight_end) / float(route.weight)
		if p <= boundary:
			lo = maxf(lo, previous)
			hi = minf(hi, boundary)
			break
		previous = boundary
	if hi <= lo + 0.000001 or p <= lo or p >= hi:
		return p
	var t := (p - lo) / (hi - lo)
	return lerpf(lo, hi, t + clampf(float(mapping.get("bias", 0.0)), -0.6, 0.6) * t * (1.0 - t))

static func pose(plan: Dictionary, entry: Dictionary, extra_seconds: float = 0.0) -> Dictionary:
	if plan.is_empty() or entry.get("job", {}).is_empty():
		return {}
	var key := "loaded" if entry.job.picked else "empty"
	var p := clampf(phase(entry) + maxf(0.0, extra_seconds) / movement_seconds(entry), 0.0, 1.0)
	return Rails.pose_at(plan[key], route_progress(plan[key], p, plan.get(key + "_curve", {}), movement_seconds(entry)))

static func pose_bounds(at: Dictionary) -> Rect2:
	if at.is_empty():
		return Rect2()
	var angle := float(at.angle)
	var half := HALF + Vector2.ONE * CLEARANCE
	var extent := Vector2(absf(cos(angle)) * half.x + absf(sin(angle)) * half.y,
		absf(sin(angle)) * half.x + absf(cos(angle)) * half.y)
	return Rect2(Vector2(at.position) - extent, extent * 2.0)

# Instantaneous oriented rectangle test for the displayed fallback.
static func overlaps(a: Dictionary, b: Dictionary) -> bool:
	if a.is_empty() or b.is_empty():
		return false
	var ax := Vector2.RIGHT.rotated(float(a.angle))
	var bx := Vector2.RIGHT.rotated(float(b.angle))
	var ay := ax.orthogonal()
	var by := bx.orthogonal()
	var delta: Vector2 = b.position - a.position
	var half := HALF + Vector2.ONE * CLEARANCE
	for axis in [ax, ay, bx, by]:
		var radius := half.x * (absf(axis.dot(ax)) + absf(axis.dot(bx))) + half.y * (absf(axis.dot(ay)) + absf(axis.dot(by)))
		if absf(delta.dot(axis)) >= radius:
			return false
	return true

# Enclose every center on the polyline interval. A straight tangent has
# exact constant footprint extents; at bends use the circumscribed radius.
# The expanded distance range covers the +/-1 tangent in Rails.pose_at.
static func swept_bounds(route: Dictionary, from_fraction: float, to_fraction: float) -> Rect2:
	if float(route.length) <= 0.001:
		return pose_bounds(Rails.pose_at(route, 0.0))
	var points: PackedVector2Array = route.points
	var lo := float(route.length) * Rails.geometric_fraction(route, minf(from_fraction, to_fraction))
	var hi := float(route.length) * Rails.geometric_fraction(route, maxf(from_fraction, to_fraction))
	var first := Rails.point_along(points, lo)
	var last := Rails.point_along(points, hi)
	var lower := first.min(last)
	var upper := first.max(last)
	var direction := Vector2.ZERO
	var curved := false
	var distance := 0.0
	for i in range(1, points.size()):
		var segment := points[i] - points[i - 1]
		var span := segment.length()
		var end := distance + span
		if end >= lo - 1.0 and distance <= hi + 1.0 and span > 0.001:
			var axis := segment / span
			if direction == Vector2.ZERO:
				direction = axis
			elif absf(direction.cross(axis)) > 0.00001:
				curved = true
		if end > lo and end < hi:
			lower = lower.min(points[i])
			upper = upper.max(points[i])
		distance = end
		if distance > hi + 1.0:
			break
	var half := HALF + Vector2.ONE * CLEARANCE
	var extent := Vector2.ONE * half.length() if curved else Vector2(
		absf(direction.x) * half.x + absf(direction.y) * half.y,
		absf(direction.y) * half.x + absf(direction.x) * half.y)
	if direction == Vector2.ZERO:
		extent = half
	return Rect2(lower - extent, upper - lower + extent * 2.0)

# Predict only the observed current work and its known remaining loaded
# phase; never hypothesize an assignment following completion. BLOCKED,
# OFF, idle and unknown handlers are stationary or absent.
static func _legs(entry: Dictionary, plan: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if entry.get("status", "") != "ACTIVE" or plan.is_empty() or entry.get("job", {}).is_empty():
		return result
	var key := "loaded" if entry.job.picked else "empty"
	var remaining := float(entry.remaining)
	if remaining > 0.0:
		result.append({"route": plan[key], "curve": plan.get(key + "_curve", {}),
			"begin": 0.0, "end": remaining, "duration": float(entry.duration),
			"dwell": float(entry.get("transfer_dwell_seconds", 0))})
	if key == "empty":
		var dwell := float(entry.get("loaded_dwell_seconds", 0))
		var duration := float(entry.get("loaded_duration", float(entry.job.units) + dwell))
		result.append({"route": plan.loaded, "curve": plan.get("loaded_curve", {}),
			"begin": remaining, "end": remaining + duration, "duration": duration, "dwell": dwell})
	return result

static func _at(leg: Dictionary, time: float) -> float:
	var duration := maxf(1.0, float(leg.duration) - float(leg.get("dwell", 0.0)))
	var p := clampf((float(leg.duration) - float(leg.end) + time) / duration, 0.0, 1.0)
	return route_progress(leg.route, p, leg.curve, duration)

static func _sweep(legs: Array[Dictionary], stationary: Dictionary, begin: float, end: float) -> Rect2:
	var midpoint := (begin + end) * 0.5
	for leg in legs:
		if midpoint >= float(leg.begin) and midpoint <= float(leg.end):
			return swept_bounds(leg.route, _at(leg, begin), _at(leg, end))
	return pose_bounds(stationary)

static func _clear_interval(a: Array[Dictionary], b: Array[Dictionary], pa: Dictionary, pb: Dictionary,
		begin: float, end: float, depth: int) -> bool:
	var aa := _sweep(a, pa, begin, end)
	var bb := _sweep(b, pb, begin, end)
	if not aa.has_area() or not bb.has_area() or not aa.intersects(bb, true):
		return true
	if depth >= MAX_SUBDIVISION:
		return false
	var middle := (begin + end) * 0.5
	return _clear_interval(a, b, pa, pb, begin, middle, depth + 1) and _clear_interval(a, b, pa, pb, middle, end, depth + 1)

# Check to the first predicted job completion (next material planning
# boundary), splitting at both pickup boundaries. Subsequent idle/new work
# is not predicted. No animation clock or actual reservation is created.
static func pair_clear(entries: Array, plans: Array, stationary: Array, limit: float = -1.0) -> bool:
	var a := _legs(entries[0], plans[0])
	var b := _legs(entries[1], plans[1])
	var pa: Dictionary = pose(plans[0], entries[0]) if not a.is_empty() else stationary[0]
	var pb: Dictionary = pose(plans[1], entries[1]) if not b.is_empty() else stationary[1]
	if overlaps(pa, pb):
		return false
	if a.is_empty() and b.is_empty():
		return true
	var horizon := float(a[-1].end) if not a.is_empty() else float(b[-1].end)
	if not b.is_empty():
		horizon = minf(horizon, float(b[-1].end))
	if limit > 0.0:
		horizon = minf(horizon, limit)
	var cuts: Array[float] = [0.0, horizon]
	for leg in a + b:
		for boundary in [float(leg.end) - float(leg.get("dwell", 0.0)), float(leg.end)]:
			if boundary > 0.0 and boundary < horizon and boundary not in cuts:
				cuts.append(boundary)
	cuts.sort()
	for i in range(1, cuts.size()):
		if not _clear_interval(a, b, pa, pb, cuts[i - 1], cuts[i], 0):
			return false
	return true

# Keep the current route and already displayed progress at a changed
# planning boundary. Only future distance is remapped. New jobs may also
# offer different paths; never change a moving vehicle's path underneath it.
static func adjusted(plan: Dictionary, entry: Dictionary, bias: float) -> Dictionary:
	if plan.is_empty():
		return {}
	var result := plan.duplicate()
	var key := "loaded" if entry.job.picked else "empty"
	var p := phase(entry)
	result[key + "_curve"] = curve(p, map_progress(p, plan.get(key + "_curve", {})), bias)
	if key == "empty":
		result["loaded_curve"] = curve(0.0, 0.0, bias)
	return result

static func options(entry: Dictionary, base: Dictionary, alternatives: Array) -> Array[Dictionary]:
	var result: Array[Dictionary] = [base]
	if base.is_empty() or entry.get("status", "") != "ACTIVE":
		return result
	# Try small timing changes on the retained/shortest path first, then
	# alternate paths, then their timing variants, in stable order.
	for bias in BIASES.slice(1):
		result.append(adjusted(base, entry, float(bias)))
	for alternative in alternatives:
		if alternative != base:
			result.append(alternative)
	for alternative in alternatives:
		if alternative == base:
			continue
		for bias in BIASES.slice(1):
			result.append(adjusted(alternative, entry, float(bias)))
	return result

static func choose(entries: Array, first: Array[Dictionary], second: Array[Dictionary], stationary: Array) -> Dictionary:
	var attempts := 0
	# Diagonal enumeration prefers changing one plan by a small amount
	# over changing both drastically. Stable handler index breaks ties.
	for rank in range(first.size() + second.size() - 1):
		for i in range(mini(rank + 1, first.size())):
			var j := rank - i
			if j >= second.size():
				continue
			var pair: Array = [first[i], second[j]]
			attempts += 1
			if pair_clear(entries, pair, stationary):
				return {"plans": pair, "clear": true, "attempts": attempts}
			if attempts >= MAX_CHECKS:
				return {"plans": [first[0], second[0]], "clear": false, "attempts": attempts}
	return {"plans": [first[0], second[0]], "clear": false, "attempts": attempts}
