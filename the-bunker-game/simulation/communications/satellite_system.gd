extends RefCounted
## Local dish mechanics, independently supplied heaters and observed carrier lock.
const Contacts = preload("res://simulation/communications/satellite_contacts.gd")
const Alerts = preload("res://simulation/station_alerts.gd")
const DataSession = preload("res://simulation/communications/satellite_data_session.gd")
const IDS := ["SAT-01", "SAT-02"]
const STANDARD := "STANDARD"
const LONG_RANGE := "LONG RANGE"
const LONG_RANGE_ID := "SAT-LR"
const HEATER_MODES := {"OFF": 0.0, "ANTI-ICE": 1.0, "DE-ICE": 3.0}
const ICE_LOCK_THRESHOLD := 0.02
const RF_ICE_THRESHOLD := 0.55
const AZ_SPEED := 6.0
const EL_SPEED := 3.0
const LOCK_SECONDS := 3
const EPS := 0.0000001

var contacts: Contacts
var _units: Array[Dictionary] = []
var _data: Dictionary = {}
var _ice_alert_observations: Dictionary = {}

# The ordinary per-dish target and data configuration remain in their owners.
# In coupled mode these shared controls supply the active target/intent instead.
var _mode := STANDARD
var _long_range_target := ""
var _long_range_tracking := false
var _long_range_tx := "SAT-01"
var _long_range_data := DataSession.new()

func _init(infrastructure = null, known = null, scenario_fixture: RefCounted = null) -> void:
	contacts = Contacts.new(infrastructure, known, scenario_fixture)
	for i in range(IDS.size()):
		_data[IDS[i]] = DataSession.new()
		_units.append({"id": IDS[i], "heater_id": "HTG-0%d" % (i + 1),
			"heater_mode": "ANTI-ICE", "heater_kw": 0.0, "ice": 0.8 if i == 0 else 0.0,
			"ice_interlock": i == 0, "rf_ready": false, "drive_ready": false,
			"target": "", "track_requested": false, "azimuth_deg": 0.0, "elevation_deg": 10.0,
			"motion": "NO CONTROL", "contact": "UNCONFIGURED", "lock_seconds": 0, "measurement": {}})

func _find(id: String) -> Dictionary:
	for unit in _units:
		if unit.id == id:
			return unit
	return {}

func long_range_active() -> bool:
	return _mode == LONG_RANGE

func _active_target(unit: Dictionary) -> String:
	return _long_range_target if long_range_active() else String(unit.target)

func _active_tracking(unit: Dictionary) -> bool:
	return _long_range_tracking if long_range_active() else bool(unit.track_requested)

func _clear_observation(unit: Dictionary) -> void:
	unit.lock_seconds = 0
	unit.measurement = {}
	unit.contact = "UNCONFIGURED" if _active_target(unit).is_empty() else ("TUNED" if unit.rf_ready else "NO RX")

# The mode is owned by the pair, never by an individual dish. No time, motion,
# automatic TRACK or connection is introduced by this atomic command.
func set_mode(id: String, mode: String) -> bool:
	if id not in IDS or mode not in [STANDARD, LONG_RANGE] or mode == _mode:
		return false
	if _long_range_tracking or _long_range_data.active():
		return false
	for unit in _units:
		if unit.track_requested or _data[unit.id].active():
			return false
	_mode = mode
	_long_range_tracking = false
	for unit in _units:
		_clear_observation(unit)
		_refresh_motion(unit)
	return true

func set_long_range_tx(id: String, transmitter: String) -> bool:
	if id not in IDS or not long_range_active() or transmitter not in IDS or transmitter == _long_range_tx or _long_range_data.active():
		return false
	_long_range_tx = transmitter
	for unit in _units:
		_clear_observation(unit)
	return true

# Separate shared configuration/session, never alias the two ordinary sessions.
# This slice permits rack configuration only; RF/data acquisition follows.
func long_range_session() -> RefCounted:
	return _long_range_data

func configure_long_range_rack(id: String, rack: String) -> bool:
	return id in IDS and long_range_active() and _long_range_data.configure_rack(rack)

func long_range_readings() -> Dictionary:
	return {"mode": _mode, "target": _long_range_target, "track_requested": _long_range_tracking,
		"tx": _long_range_tx, "rx": IDS[1] if _long_range_tx == IDS[0] else IDS[0],
		"data": _long_range_data.readings()}

func heater_requests() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for unit in _units:
		result.append({"id": unit.heater_id, "description": unit.id + " HEATER", "requested_kw": HEATER_MODES[unit.heater_mode],
			"minimum_kw": 0.0, "nominal_kw": 0.0})
	return result

func set_heater(id: String, mode: String) -> bool:
	var unit := _find(id)
	if unit.is_empty() or not HEATER_MODES.has(mode) or unit.heater_mode == mode:
		return false
	unit.heater_mode = mode
	return true

func select_target(id: String, target: String) -> bool:
	var unit := _find(id)
	if unit.is_empty():
		return false
	if long_range_active():
		if not contacts.long_range_target(target) or target == _long_range_target or _long_range_tracking or _long_range_data.active():
			return false
		_long_range_target = target
		for member in _units:
			_clear_observation(member)
		return true
	if not contacts.ordinary_target(target) or unit.target == target or unit.track_requested or _data[id].active():
		return false
	unit.target = target
	_clear_observation(unit)
	return true

# Only called during the station's validated membership transaction.
func replace_known_catalogue(candidate) -> void:
	contacts.replace_known_catalogue(candidate)
	if not _long_range_target.is_empty() and not contacts.long_range_target(_long_range_target):
		_long_range_data.invalidate_target()
		_long_range_target = ""
		_long_range_tracking = false
		if long_range_active():
			for member in _units:
				_clear_observation(member)
				_refresh_motion(member)
	for unit in _units:
		if unit.target.is_empty() or contacts.ordinary_target(unit.target):
			continue
		_data[unit.id].invalidate_target()
		unit.target = ""
		unit.track_requested = false
		if not long_range_active():
			_clear_observation(unit)
			_refresh_motion(unit)

func set_tracking(id: String, enabled: bool) -> bool:
	var unit := _find(id)
	if unit.is_empty() or _active_target(unit).is_empty() or _active_tracking(unit) == enabled:
		return false
	if long_range_active():
		_long_range_tracking = enabled
		for member in _units:
			_refresh_motion(member)
	else:
		unit.track_requested = enabled
	return true

func refresh_local(id: String, rf_ready: bool, drive_ready: bool, heater_kw: float) -> void:
	var unit := _find(id)
	if unit.is_empty():
		return
	unit.rf_ready = rf_ready
	unit.drive_ready = drive_ready
	unit.heater_kw = heater_kw
	if not rf_ready:
		unit.lock_seconds = 0
		unit.measurement = {}
		unit.contact = "UNCONFIGURED" if _active_target(unit).is_empty() else "NO RX"
	_refresh_motion(unit)

func _refresh_motion(unit: Dictionary) -> void:
	if not unit.rf_ready:
		unit.motion = "NO CONTROL"
	elif not _active_tracking(unit):
		unit.motion = "HOLD"
	elif not unit.drive_ready:
		unit.motion = "DRIVE FAULT"
	elif unit.ice_interlock:
		unit.motion = "ICE LOCK"
	else:
		# Current settled/positioning status is resolved by the timed step.
		if unit.motion not in ["SLEW", "TRACK", "PREPOSITION"]:
			unit.motion = "SLEW"

func _angle_error(current: float, target: float) -> float:
	return fposmod(target - current + 180.0, 360.0) - 180.0

func _advance_ice(unit: Dictionary, weather: Dictionary, heater_kw: float) -> void:
	var accumulation: float = 0.002 * float(weather.freezing_precipitation) if float(weather.temperature_c) <= 0.0 else 0.0
	var melt := 0.002 * heater_kw
	if float(weather.temperature_c) > 0.0:
		melt += 0.001
	unit.ice = clampf(float(unit.ice) + accumulation - melt, 0.0, 1.0)
	if unit.ice >= ICE_LOCK_THRESHOLD:
		unit.ice_interlock = true
	elif unit.ice <= EPS:
		unit.ice = 0.0
		unit.ice_interlock = false

func _advance_dish(unit: Dictionary, prediction: Dictionary) -> void:
	_refresh_motion(unit)
	if not unit.rf_ready or not unit.drive_ready or not _active_tracking(unit) or unit.ice_interlock or prediction.is_empty():
		return
	var az_delta := _angle_error(unit.azimuth_deg, prediction.azimuth_deg) if prediction.get("azimuth_valid", true) else 0.0
	unit.azimuth_deg = fposmod(float(unit.azimuth_deg) + clampf(az_delta, -AZ_SPEED, AZ_SPEED), 360.0)
	unit.elevation_deg = move_toward(unit.elevation_deg, prediction.elevation_deg, EL_SPEED)
	var error := _pointing_error(unit, prediction)
	unit.motion = "SLEW" if error > 0.1 else ("TRACK" if prediction.visible else "PREPOSITION")

func _pointing_error(unit: Dictionary, prediction: Dictionary) -> float:
	# Actual angular separation on the unit sphere; well-defined at zenith.
	var az_delta := deg_to_rad(_angle_error(unit.azimuth_deg, prediction.azimuth_deg))
	var a := deg_to_rad(float(unit.elevation_deg))
	var b := deg_to_rad(float(prediction.elevation_deg))
	return rad_to_deg(acos(clampf(sin(a) * sin(b) + cos(a) * cos(b) * cos(az_delta), -1.0, 1.0)))

func _observe(unit: Dictionary, prediction: Dictionary, actual: Dictionary, now: int) -> void:
	unit.measurement = {}
	var target := _active_target(unit)
	if target.is_empty():
		unit.contact = "UNCONFIGURED"
		unit.lock_seconds = 0
		return
	if not unit.rf_ready or long_range_active():
		# Do not reuse the short-range LEO RF model for HEO. Paired motion
		# is implemented; long-range RF observations follow in the next slice.
		unit.contact = "NO RX"
		unit.lock_seconds = 0
		return
	if prediction.is_empty() or not prediction.visible:
		unit.contact = "WAIT PASS"
		unit.lock_seconds = 0
		return
	if actual.is_empty() or not actual.visible:
		unit.contact = "SEARCH"
		unit.lock_seconds = 0
		unit.measurement = {"observed_at": now, "carrier": false, "noise_dbm": -100.0,
			"signal_dbm": null, "snr_db": null}
		return
	var error := _pointing_error(unit, actual)
	var ice_loss := 28.0 * clampf((float(unit.ice) - RF_ICE_THRESHOLD) / (1.0 - RF_ICE_THRESHOLD), 0.0, 1.0)
	var strength := -76.0 - minf(45.0, error * 3.0) - ice_loss
	var snr := strength - (-100.0)
	var carrier := contacts.beacon_available(target) and snr >= 6.0
	unit.measurement = {"observed_at": now, "carrier": carrier, "noise_dbm": -100.0,
		"signal_dbm": strength if carrier else null, "snr_db": snr if carrier else null}
	if carrier and snr >= 10.0 and error <= 2.5:
		unit.lock_seconds = mini(int(unit.lock_seconds) + 1, LOCK_SECONDS)
		unit.contact = "LOCKED" if unit.lock_seconds == LOCK_SECONDS else "ACQUIRING"
	else:
		unit.lock_seconds = 0
		unit.contact = "CARRIER" if carrier else "SEARCH"

# Motion uses interval-start interlock/readiness; heating and observations are
# resolved at the end. A newly thawed drive cannot move retroactively.
func advance_interval(now: int, weather: Dictionary, allocation: Dictionary) -> void:
	for unit in _units:
		var target := _active_target(unit)
		var prediction := contacts.prediction(target, now)
		_advance_dish(unit, prediction)
		_advance_ice(unit, weather, allocation.get(unit.heater_id, 0.0))
		_observe(unit, prediction, contacts.actual_prediction(target, now), now)
		# Ordinary sessions stay inactive in coupled mode; their configuration
		# and retained reports survive. Advance only to clear interval bytes.
		_data[unit.id].advance_interval(now, unit, prediction if not long_range_active() else {}, contacts)
		_refresh_motion(unit)

func readings(now: int) -> Dictionary:
	var result := {}
	for unit in _units:
		var snapshot: Dictionary = unit.duplicate(true)
		snapshot["heater_requested_kw"] = HEATER_MODES[unit.heater_mode]
		snapshot["target"] = _active_target(unit)
		snapshot["track_requested"] = _active_tracking(unit)
		snapshot["role"] = ("TX" if unit.id == _long_range_tx else "RX") if long_range_active() else "TX/RX"
		snapshot["prediction"] = contacts.prediction(snapshot.target, now)
		snapshot["data"] = _data[unit.id].readings()
		# Heater control/supply is available independently. Antenna sensor
		# readings require the initialized terminal; no hidden ice truth on UI.
		if not unit.rf_ready:
			snapshot.ice = null
			snapshot.ice_interlock = null
			snapshot.azimuth_deg = null
			snapshot.elevation_deg = null
		result[unit.id] = snapshot
	return {"units": result, "predictions": contacts.predictions(now), "long_range": long_range_readings()}

func data_session(id: String) -> RefCounted:
	return _data.get(id)

func refresh_data_local(id: String, rack_ready: bool, rack_free: bool) -> void:
	var unit := _find(id)
	if unit.is_empty():
		return
	_data[id].refresh_local(unit.target, unit.rf_ready and not long_range_active(),
		unit.contact == "LOCKED" and not long_range_active(), rack_ready, rack_free)

func refresh_long_range_local(rack_ready: bool, rack_free: bool) -> void:
	# A shared rack can be configured and inspected, but there is no RF
	# acquisition or registration in this slice.
	_long_range_data.refresh_local(_long_range_target, false, false, rack_ready, rack_free)

func reserves_rack(rack: String, except_id: String = "") -> bool:
	if except_id != LONG_RANGE_ID and _long_range_data.active() and _long_range_data.rack == rack:
		return true
	for id in IDS:
		if id != except_id and _data[id].active() and _data[id].rack == rack:
			return true
	return false

# Share the same observation gate as readings(): no ice telemetry without
# initialized RF electronics. Existing mechanical interlock provides hysteresis.
func observe_alerts() -> void:
	for unit in _units:
		var id: String = unit.id
		if unit.rf_ready:
			if unit.ice_interlock:
				_ice_alert_observations[id] = Alerts.Observation.CONFIRMED
			else:
				_ice_alert_observations.erase(id)
		elif _ice_alert_observations.has(id):
			_ice_alert_observations[id] = Alerts.Observation.STALE

func alert_conditions() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id: String in _ice_alert_observations:
		result.append({"id": id + "/ICE", "equipment_id": id, "severity": Alerts.Severity.CAUTION,
			"caption": id + " ICE INTERLOCK", "description": "Observed antenna icing inhibits dish motion. Inspect heater supply and ice telemetry.",
			"destination": {"system": "communications", "instrument": "satellite", "equipment": id},
			"observation": _ice_alert_observations[id]})
	return result

func network_uplinks(now: int) -> Array[Dictionary]:
	var links: Array[Dictionary] = []
	for unit in _units:
		if long_range_active():
			links.append({"id": unit.id, "target": "", "linked": false, "state": "COUPLED",
				"rate": 0, "remaining": 0, "busy": false, "configured": false})
			continue
		var data = _data[unit.id]
		var linked: bool = data.state == "LINKED"
		var rate: int = data.network_rate()
		var prediction := contacts.prediction(unit.target, now)
		var remaining: int = prediction.get("seconds_remaining", 0)
		links.append({"id": unit.id, "target": unit.target, "linked": linked,
			"state": data.state, "rate": rate, "remaining": remaining, "busy": data.transferring(), "configured": not unit.target.is_empty() and not data.rack.is_empty()})
	return links
