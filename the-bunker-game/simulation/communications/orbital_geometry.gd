extends RefCounted
## Pure, repeatable spherical two-body geometry. Angles in degrees, distances
## in km, absolute station scenario seconds mapped to the common integer cycle.
## Scalar floats deliberately avoid Vector3's build-dependent component precision.

const CYCLE_SECONDS := 344656
const EARTH_RADIUS_KM := 6371.0
const MU := 398600.4418
const MERIDIAN := {"latitude": -72.2, "longitude": 21.5, "height_km": 1.4, "floor_deg": 10.0, "terrain": true}

static func _finite_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))

static func semi_major_axis(revolutions: int) -> float:
	if revolutions <= 0:
		return 0.0
	return pow(MU * pow(float(CYCLE_SECONDS) / float(revolutions) / TAU, 2.0), 1.0 / 3.0)

static func valid_elements(elements: Dictionary) -> bool:
	if not elements.get("rev") is int or int(elements.rev) <= 0:
		return false
	for field in ["inclination", "eccentricity", "raan", "periapsis", "phase"]:
		if not _finite_number(elements.get(field)):
			return false
	var eccentricity: float = float(elements.eccentricity)
	var inclination: float = float(elements.inclination)
	return eccentricity >= 0.0 and eccentricity < 1.0 and inclination >= 0.0 and inclination <= 180.0 and semi_major_axis(int(elements.rev)) * (1.0 - eccentricity) > EARTH_RADIUS_KM

static func valid_observer(observer: Dictionary) -> bool:
	for field in ["latitude", "longitude", "height_km", "floor_deg"]:
		if not _finite_number(observer.get(field)):
			return false
	return absf(float(observer.latitude)) <= 90.0 and float(observer.height_km) >= 0.0 and float(observer.floor_deg) >= 0.0 and float(observer.floor_deg) < 90.0 and observer.get("terrain", false) is bool

static func cycle_phase(scenario_seconds: int, offset: int = 0) -> int:
	# Reduce before adding: no large accumulated phase, even after long saves.
	return posmod(posmod(scenario_seconds, CYCLE_SECONDS) + posmod(offset, CYCLE_SECONDS), CYCLE_SECONDS)

static func terrain_horizon(azimuth_deg: float) -> float:
	var south := fposmod(azimuth_deg, 360.0) - 180.0
	var east := fposmod(azimuth_deg + 90.0, 360.0) - 180.0
	return 6.0 + 20.0 * exp(-0.69 * pow(south / 50.0, 4.0)) + 2.0 * exp(-pow(east / 35.0, 2.0))

static func _eccentric_anomaly(mean: float, eccentricity: float) -> float:
	var anomaly := mean
	for iteration in range(12):
		var delta := (anomaly - eccentricity * sin(anomaly) - mean) / (1.0 - eccentricity * cos(anomaly))
		anomaly -= delta
		if absf(delta) < 1.0e-13:
			return anomaly
	# Monotone Kepler equation on [0, TAU]; robust fallback for high e.
	var low := 0.0
	var high := TAU
	for iteration in range(54):
		var mid := (low + high) * 0.5
		if mid - eccentricity * sin(mid) < mean:
			low = mid
		else:
			high = mid
	return (low + high) * 0.5

static func position_at(elements: Dictionary, scenario_seconds: int, offset: int = 0) -> PackedFloat64Array:
	if not valid_elements(elements):
		return PackedFloat64Array()
	var phase := cycle_phase(scenario_seconds, offset)
	var rev: int = elements.rev
	var eccentricity: float = float(elements.eccentricity)
	var mean := fposmod(TAU * float(rev) * float(phase) / float(CYCLE_SECONDS) + deg_to_rad(float(elements.phase)), TAU)
	var anomaly := _eccentric_anomaly(mean, eccentricity)
	var axis := semi_major_axis(rev)
	var x := axis * (cos(anomaly) - eccentricity)
	var y := axis * sqrt(1.0 - eccentricity * eccentricity) * sin(anomaly)
	var inclination := deg_to_rad(float(elements.inclination))
	var node := deg_to_rad(float(elements.raan))
	var argument := deg_to_rad(float(elements.periapsis))
	var u := x * cos(argument) - y * sin(argument)
	var v := x * sin(argument) + y * cos(argument)
	return PackedFloat64Array([u * cos(node) - v * cos(inclination) * sin(node),
		u * sin(node) + v * cos(inclination) * cos(node), v * sin(inclination)])

static func pointing(elements: Dictionary, scenario_seconds: int, observer: Dictionary = MERIDIAN, offset: int = 0) -> Dictionary:
	if not valid_observer(observer):
		return {}
	var position := position_at(elements, scenario_seconds, offset)
	if position.is_empty():
		return {}
	var phase := cycle_phase(scenario_seconds, offset)
	var longitude := deg_to_rad(float(observer.longitude)) + TAU * 4.0 * float(phase) / float(CYCLE_SECONDS)
	var latitude := deg_to_rad(float(observer.latitude))
	var meridian := cos(longitude) * position[0] + sin(longitude) * position[1]
	var east := -sin(longitude) * position[0] + cos(longitude) * position[1]
	var north := -sin(latitude) * meridian + cos(latitude) * position[2]
	var up := cos(latitude) * meridian + sin(latitude) * position[2] - EARTH_RADIUS_KM - float(observer.height_km)
	var horizontal := sqrt(east * east + north * north)
	var azimuth_valid := horizontal > 1.0e-8
	var azimuth := fposmod(rad_to_deg(atan2(east, north)), 360.0) if azimuth_valid else 0.0
	var elevation := rad_to_deg(atan2(up, horizontal))
	var terrain := terrain_horizon(azimuth) if bool(observer.get("terrain", false)) else 0.0
	var horizon := maxf(float(observer.floor_deg), terrain)
	return {"azimuth_deg": azimuth, "azimuth_valid": azimuth_valid, "elevation_deg": elevation,
		"range_km": sqrt(horizontal * horizontal + up * up), "terrain_horizon_deg": terrain,
		"effective_horizon_deg": horizon, "visible": elevation >= horizon}

# Segment closest approach to spherical Earth; no endpoint-only visibility test.
static func crosslink_visible(a: Dictionary, b: Dictionary, now: int, offset: int = 0) -> bool:
	var first := position_at(a, now, offset)
	var second := position_at(b, now, offset)
	if first.is_empty() or second.is_empty():
		return false
	var dx := second[0] - first[0]
	var dy := second[1] - first[1]
	var dz := second[2] - first[2]
	var length_sq := dx * dx + dy * dy + dz * dz
	if length_sq <= 0.0:
		return false
	var q := clampf(-(first[0] * dx + first[1] * dy + first[2] * dz) / length_sq, 0.0, 1.0)
	var x := first[0] + q * dx
	var y := first[1] + q * dy
	var z := first[2] + q * dz
	return x * x + y * y + z * z >= EARTH_RADIUS_KM * EARTH_RADIUS_KM
