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
var _long_range_data := DataSession.new(true)
const HEO_REFERENCE_KM := 40000.0
const HEO_NOISE_DBM := -110.0
const HEO_RX_REFERENCE_DBM := -90.0
const HEO_TX_REFERENCE_SNR := 17.0
const HEO_POINTING_LIMIT := 2.5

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
func mode_change_blocker() -> String:
	if _long_range_data.active():
		return "DROP SHARED SESSION"
	for id in IDS:
		if _data[id].active():
			return "DROP " + id
	if _long_range_tracking:
		return "HOLD PAIR"
	for unit in _units:
		if unit.track_requested:
			return "HOLD " + String(unit.id)
	return ""

func set_mode(id: String, mode: String) -> bool:
	if id not in IDS or mode not in [STANDARD, LONG_RANGE] or mode == _mode or not mode_change_blocker().is_empty():
		return false
	if mode == LONG_RANGE:
		var common_rack: String = _data[IDS[0]].rack
		if not common_rack.is_empty() and common_rack == _data[IDS[1]].rack:
			_long_range_data.configure_rack(common_rack)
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
func long_range_session() -> RefCounted:
	return _long_range_data

func operator_data_session(id: String) -> RefCounted:
	if id not in IDS:
		return null
	return _long_range_data if long_range_active() else _data[id]

func long_range_readings() -> Dictionary:
	return {"mode": _mode, "target": _long_range_target, "track_requested": _long_range_tracking,
		"tx": _long_range_tx, "rx": IDS[1] if _long_range_tx == IDS[0] else IDS[0],
		"data": _long_range_data.readings(), "mode_blocker": mode_change_blocker(),
		"can_swap": long_range_active() and not _long_range_data.active()}

func heater_requests(include_metadata: bool = true) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for unit in _units:
		var request := {"id": unit.heater_id, "requested_kw": HEATER_MODES[unit.heater_mode], "minimum_kw": 0.0}
		if include_metadata:
			request["description"] = unit.id + " HEATER"
			request["nominal_kw"] = 0.0
		result.append(request)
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

# No firmware changes while the terminal is reserved by tracking or a data
# session. Coupled mode must be left explicitly before servicing either drive.
func drive_firmware_blocker(id: String) -> String:
	var unit := _find(id)
	if unit.is_empty():
		return "INCOMPATIBLE TARGET"
	if long_range_active():
		return "EXIT LONG RANGE MODE"
	if unit.track_requested:
		return "HOLD DISH FIRST"
	if _data[id].active() or _data[id].transferring():
		return "END DATA SESSION FIRST"
	return ""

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
	if long_range_active():
		_observe_long_range(unit, prediction, actual, now)
		return
	if not unit.rf_ready:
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

# Separate effective link budgets at the reference range. These are
# provisional installed narrow-band RF characteristics, not measured hardware.
static func long_range_loss_db(range_km: float) -> float:
	return 20.0 * log(maxf(1.0, range_km) / HEO_REFERENCE_KM) / log(10.0)

func _long_range_local_ready(unit: Dictionary) -> bool:
	return long_range_active() and _long_range_tracking and unit.rf_ready and unit.drive_ready and not unit.ice_interlock

func _observe_long_range(unit: Dictionary, prediction: Dictionary, actual: Dictionary, now: int) -> void:
	unit.measurement = {}
	if not unit.rf_ready:
		unit.contact = "NO CONTROL"
		unit.lock_seconds = 0
		return
	if prediction.is_empty() or not prediction.visible:
		unit.contact = "WAIT PASS"
		unit.lock_seconds = 0
		return
	if unit.id == _long_range_tx:
		# TX has local pointing/readiness only, not a fictional remote SNR reading.
		unit.lock_seconds = 0
		unit.contact = "TX READY" if _long_range_local_ready(unit) and _pointing_error(unit, prediction) <= HEO_POINTING_LIMIT else "TX INHIBITED"
		return
	var carrier := false
	var signal_dbm := 0.0
	var snr := 0.0
	var error := 180.0
	if not actual.is_empty() and actual.visible:
		error = _pointing_error(unit, actual)
		var ice_loss := 28.0 * clampf((float(unit.ice) - RF_ICE_THRESHOLD) / (1.0 - RF_ICE_THRESHOLD), 0.0, 1.0)
		signal_dbm = HEO_RX_REFERENCE_DBM - long_range_loss_db(actual.range_km) - minf(45.0, error * 3.0) - ice_loss
		snr = signal_dbm - HEO_NOISE_DBM
		carrier = contacts.beacon_available(_long_range_target) and snr >= 4.0
	unit.measurement = {"observed_at": now, "carrier": carrier, "noise_dbm": HEO_NOISE_DBM,
		"signal_dbm": signal_dbm if carrier else null, "snr_db": snr if carrier else null}
	if carrier and snr >= DataSession.LONG_MIN_SNR and error <= HEO_POINTING_LIMIT and _long_range_local_ready(unit):
		unit.lock_seconds = mini(int(unit.lock_seconds) + 1, LOCK_SECONDS)
		unit.contact = "LOCKED" if unit.lock_seconds == LOCK_SECONDS else "ACQUIRING"
	else:
		unit.lock_seconds = 0
		unit.contact = "CARRIER" if carrier else "SEARCH"

func _long_range_receiver() -> Dictionary:
	return _find(IDS[1] if _long_range_tx == IDS[0] else IDS[0])

func _advance_long_range(now: int, prediction: Dictionary, actual: Dictionary) -> void:
	var tx := _find(_long_range_tx)
	var rx := _long_range_receiver()
	var locked: bool = _long_range_local_ready(tx) and _long_range_local_ready(rx) and tx.contact == "TX READY" and rx.contact == "LOCKED"
	var down: float = float(rx.measurement.snr_db) if locked else 0.0
	var up := -100.0
	if locked and not actual.is_empty() and actual.visible:
		var error := _pointing_error(tx, actual)
		up = HEO_TX_REFERENCE_SNR - long_range_loss_db(actual.range_km) - minf(45.0, error * 3.0) - contacts.world.uplink_loss(_long_range_target)
		if error > HEO_POINTING_LIMIT:
			up = -100.0
	_long_range_data.advance_observed_interval(now, LONG_RANGE_ID, prediction, contacts, locked, up, down)

# Motion uses interval-start interlock/readiness; heating and observations are
# resolved at the end. A newly thawed drive cannot move retroactively.
func advance_interval(now: int, weather: Dictionary, allocation: Dictionary) -> void:
	var coupled := long_range_active()
	var shared_prediction := contacts.prediction(_long_range_target, now) if coupled else {}
	var shared_actual := contacts.actual_prediction(_long_range_target, now) if coupled else {}
	for unit in _units:
		var target := _active_target(unit)
		var prediction := shared_prediction if coupled else contacts.prediction(target, now)
		var actual := shared_actual if coupled else contacts.actual_prediction(target, now)
		_advance_dish(unit, prediction)
		_advance_ice(unit, weather, allocation.get(unit.heater_id, 0.0))
		_observe(unit, prediction, actual, now)
		# Ordinary sessions stay inactive in coupled mode; their configuration
		# and retained reports survive. Advance only to clear interval bytes.
		_data[unit.id].advance_interval(now, unit, prediction if not coupled else {}, contacts)
		_refresh_motion(unit)
	if coupled:
		_advance_long_range(now, shared_prediction, shared_actual)

# The overview needs constellation contact timing, not pointing markers.
# Keep per-terminal readings and the default full projection unchanged.
func readings(now: int, include_constellation_geometry: bool = true) -> Dictionary:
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
	var predictions := contacts.predictions(now) if include_constellation_geometry else contacts.timing_predictions(now)
	return {"units": result, "predictions": predictions, "long_range": long_range_readings()}

func data_session(id: String) -> RefCounted:
	return _data.get(id)

func refresh_data_local(id: String, rack_ready: bool, rack_free: bool) -> void:
	var unit := _find(id)
	if unit.is_empty():
		return
	_data[id].refresh_local(unit.target, unit.rf_ready and not long_range_active(),
		unit.contact == "LOCKED" and not long_range_active(), rack_ready, rack_free)

func refresh_long_range_local(rack_ready: bool, rack_free: bool) -> void:
	var tx := _find(_long_range_tx)
	var rx := _long_range_receiver()
	var ready := _long_range_local_ready(tx) and _long_range_local_ready(rx)
	var locked: bool = tx.contact == "TX READY" and rx.contact == "LOCKED"
	_long_range_data.refresh_local(_long_range_target, ready, locked, rack_ready, rack_free)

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

# Only the active mode's tracked configuration participates. No RF sample,
# power availability or current rack readiness enters the stable identity.
func network_binding_descriptors() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if long_range_active():
		if _long_range_tracking and not _long_range_target.is_empty() and not _long_range_data.rack.is_empty():
			result.append({"uplink": LONG_RANGE_ID, "target": _long_range_target,
				"rack": _long_range_data.rack, "transmitter": _long_range_tx})
		return result
	for unit in _units:
		var data = _data[unit.id]
		if unit.track_requested and not unit.target.is_empty() and not data.rack.is_empty():
			result.append({"uplink": unit.id, "target": unit.target, "rack": data.rack})
	return result

func network_uplinks(now: int) -> Array[Dictionary]:
	var links: Array[Dictionary] = []
	if long_range_active():
		var prediction := contacts.prediction(_long_range_target, now)
		var linked := _long_range_data.state == "LINKED"
		links.append({"id": LONG_RANGE_ID, "target": _long_range_target, "linked": linked,
			"state": _long_range_data.state, "rate": _long_range_data.network_rate() if linked else 0,
			"remaining": prediction.get("seconds_remaining", 0), "busy": _long_range_data.transferring(),
			"configured": not _long_range_target.is_empty() and not _long_range_data.rack.is_empty(),
			"latency": 2})
		return links
	for unit in _units:
		var data = _data[unit.id]
		var linked: bool = data.state == "LINKED"
		var rate: int = data.network_rate()
		var prediction := contacts.prediction(unit.target, now)
		var remaining: int = prediction.get("seconds_remaining", 0)
		links.append({"id": unit.id, "target": unit.target, "linked": linked,
			"state": data.state, "rate": rate, "remaining": remaining, "busy": data.transferring(), "configured": not unit.target.is_empty() and not data.rack.is_empty()})
	return links

# Persist the mechanical truth even when the instrument cannot observe it.
# Ordinary and shared sessions retain their own independent configuration.
const SAVE_UNIT_FIELDS := ["heater_mode", "heater_kw", "ice", "ice_interlock",
	"rf_ready", "drive_ready", "target", "track_requested", "azimuth_deg",
	"elevation_deg", "motion", "contact", "lock_seconds", "measurement"]

func export_state() -> Dictionary:
	var units := {}
	var sessions := {}
	for unit in _units:
		var record := {}
		for field in SAVE_UNIT_FIELDS:
			record[field] = unit[field]
		units[unit.id] = record.duplicate(true)
		sessions[unit.id] = _data[unit.id].export_state()
	return {"units": units, "sessions": sessions, "ice_alerts": _ice_alert_observations.duplicate(true),
		"mode": _mode, "long_range_target": _long_range_target,
		"long_range_tracking": _long_range_tracking, "long_range_tx": _long_range_tx,
		"long_range_session": _long_range_data.export_state()}

# The receiving owner is constructed using the already restored known
# catalogue and actual world. No motion, RF observation or transfer is run.
func restore_state(snapshot: Dictionary, now: int) -> bool:
	if now < 0 or snapshot.size() != 8 or not snapshot.get("units") is Dictionary or not snapshot.get("sessions") is Dictionary or not snapshot.get("ice_alerts") is Dictionary or not snapshot.get("long_range_session") is Dictionary:
		return false
	if snapshot.get("mode") not in [STANDARD, LONG_RANGE] or not snapshot.get("long_range_target") is String or not snapshot.get("long_range_tracking") is bool or snapshot.get("long_range_tx") not in IDS:
		return false
	if not snapshot.long_range_target.is_empty() and not contacts.long_range_target(snapshot.long_range_target):
		return false
	if snapshot.long_range_tracking and (snapshot.mode != LONG_RANGE or snapshot.long_range_target.is_empty()):
		return false
	if snapshot.units.size() != IDS.size() or snapshot.sessions.size() != IDS.size():
		return false
	var staged_units: Array[Dictionary] = _units.duplicate(true)
	var staged_sessions := {}
	var staged_shared := DataSession.new(true)
	if not staged_shared.restore_state(snapshot.long_range_session, now):
		return false
	if staged_shared._target != snapshot.long_range_target or (staged_shared.active() and snapshot.mode != LONG_RANGE):
		return false
	var reservations: Array[String] = []
	if staged_shared.active():
		reservations.append(staged_shared.rack)
	for unit in staged_units:
		var record: Variant = snapshot.units.get(unit.id)
		if not record is Dictionary or record.size() != SAVE_UNIT_FIELDS.size():
			return false
		for field in SAVE_UNIT_FIELDS:
			if not record.has(field) or typeof(record[field]) != typeof(unit[field]):
				return false
			unit[field] = record[field]
		if not _valid_saved_unit(unit, snapshot.mode, snapshot.long_range_target, snapshot.long_range_tx, now):
			return false
		if snapshot.mode == LONG_RANGE and unit.track_requested:
			return false
		var saved_session: Variant = snapshot.sessions.get(unit.id)
		if not saved_session is Dictionary:
			return false
		var session := DataSession.new()
		if not session.restore_state(saved_session, now) or session._target != unit.target:
			return false
		if session._rf_ready != (unit.rf_ready and snapshot.mode == STANDARD) or session._carrier_locked != (unit.contact == "LOCKED" and snapshot.mode == STANDARD):
			return false
		if session.active():
			if snapshot.mode != STANDARD or session.rack in reservations:
				return false
			reservations.append(session.rack)
		staged_sessions[unit.id] = session
	var tx: Dictionary = staged_units[0] if snapshot.long_range_tx == IDS[0] else staged_units[1]
	var rx: Dictionary = staged_units[1] if snapshot.long_range_tx == IDS[0] else staged_units[0]
	var shared_ready: bool = snapshot.mode == LONG_RANGE and snapshot.long_range_tracking and tx.rf_ready and tx.drive_ready and not tx.ice_interlock and rx.rf_ready and rx.drive_ready and not rx.ice_interlock
	if staged_shared._rf_ready != shared_ready or staged_shared._carrier_locked != (tx.contact == "TX READY" and rx.contact == "LOCKED"):
		return false
	var ice_alerts: Dictionary = snapshot.ice_alerts
	for id in ice_alerts:
		if id not in IDS or not ice_alerts[id] is int or ice_alerts[id] not in [Alerts.Observation.CONFIRMED, Alerts.Observation.STALE]:
			return false
	for unit in staged_units:
		if unit.rf_ready:
			if unit.ice_interlock:
				if ice_alerts.get(unit.id) != Alerts.Observation.CONFIRMED:
					return false
			elif ice_alerts.has(unit.id):
				return false
		elif ice_alerts.has(unit.id) and ice_alerts[unit.id] != Alerts.Observation.STALE:
			return false
	for id in IDS:
		if not _valid_saved_endpoint(staged_sessions[id], id, now):
			return false
	if not _valid_saved_endpoint(staged_shared, LONG_RANGE_ID, now):
		return false
	_units = staged_units.duplicate(true)
	_data = staged_sessions
	_long_range_data = staged_shared
	_mode = snapshot.mode
	_long_range_target = snapshot.long_range_target
	_long_range_tracking = snapshot.long_range_tracking
	_long_range_tx = snapshot.long_range_tx
	_ice_alert_observations = ice_alerts.duplicate(true)
	return true

func _valid_saved_endpoint(session: DataSession, id: String, now: int) -> bool:
	var world_directory: Dictionary = contacts.world.directory().nodes
	# Retained reports can refer to a target withdrawn from the known
	# catalogue. Check the actual installed endpoint, not today's knowledge.
	for record in [session._last_upload]:
		if not record.is_empty():
			var target: String = record.get("source", record.get("destination", ""))
			if not world_directory.has(target) or (id == LONG_RANGE_ID) != target.begins_with("HEO-"):
				return false
	if session._transfer == "WAIT ACK" and session._direction == "UPLOAD":
		var remote := contacts.world.uploaded_record(session._target, id)
		if remote.get("sequence") != session._sequence or remote.get("payload") != session._payload or not remote.get("received_at") is int or remote.received_at < session._issued_at or remote.received_at > now:
			return false
	return true

func _valid_saved_unit(unit: Dictionary, mode: String, shared_target: String, transmitter: String, now: int) -> bool:
	if not HEATER_MODES.has(unit.heater_mode) or not is_finite(unit.heater_kw) or unit.heater_kw < 0.0 or unit.heater_kw > HEATER_MODES[unit.heater_mode] + EPS:
		return false
	if not is_finite(unit.ice) or unit.ice < 0.0 or unit.ice > 1.0 or (unit.ice >= ICE_LOCK_THRESHOLD and not unit.ice_interlock) or (unit.ice <= EPS and unit.ice_interlock):
		return false
	if not is_finite(unit.azimuth_deg) or unit.azimuth_deg < 0.0 or unit.azimuth_deg >= 360.0 or not is_finite(unit.elevation_deg) or unit.elevation_deg < -90.0 or unit.elevation_deg > 90.0:
		return false
	if (not unit.target.is_empty() and not contacts.ordinary_target(unit.target)) or (unit.track_requested and unit.target.is_empty()) or (unit.drive_ready and not unit.rf_ready):
		return false
	var target: String = shared_target if mode == LONG_RANGE else unit.target
	if unit.motion not in ["NO CONTROL", "HOLD", "DRIVE FAULT", "ICE LOCK", "SLEW", "TRACK", "PREPOSITION"] or unit.contact not in ["UNCONFIGURED", "TUNED", "NO RX", "NO CONTROL", "WAIT PASS", "SEARCH", "CARRIER", "ACQUIRING", "LOCKED", "TX READY", "TX INHIBITED"]:
		return false
	if (target.is_empty() != (unit.contact == "UNCONFIGURED")) or unit.lock_seconds < 0 or unit.lock_seconds > LOCK_SECONDS:
		return false
	if (unit.contact == "LOCKED") != (unit.lock_seconds == LOCK_SECONDS):
		return false
	if unit.contact == "ACQUIRING":
		if unit.lock_seconds <= 0 or unit.lock_seconds >= LOCK_SECONDS:
			return false
	elif unit.contact != "LOCKED" and unit.lock_seconds != 0:
		return false
	var tx: bool = mode == LONG_RANGE and unit.id == transmitter
	if unit.contact in ["TX READY", "TX INHIBITED"] and not tx:
		return false
	var measurement: Dictionary = unit.measurement
	if not measurement.is_empty():
		if tx or not unit.rf_ready or target.is_empty() or measurement.size() != 5 or not measurement.get("observed_at") is int or measurement.observed_at < 0 or measurement.observed_at > now:
			return false
		if not measurement.get("noise_dbm") is float or measurement.noise_dbm != (HEO_NOISE_DBM if mode == LONG_RANGE else -100.0) or not measurement.get("carrier") is bool:
			return false
		if measurement.carrier:
			if not measurement.get("signal_dbm") is float or not measurement.get("snr_db") is float or not is_finite(measurement.signal_dbm) or not is_finite(measurement.snr_db) or not is_equal_approx(measurement.signal_dbm - measurement.noise_dbm, measurement.snr_db):
				return false
		elif not measurement.has("signal_dbm") or not measurement.has("snr_db") or measurement.signal_dbm != null or measurement.snr_db != null:
			return false
	if unit.contact in ["LOCKED", "ACQUIRING", "CARRIER"] and not measurement.get("carrier", false):
		return false
	return true
