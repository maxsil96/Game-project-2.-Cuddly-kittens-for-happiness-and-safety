extends RefCounted
## Shared terrestrial session owner. Default construction retains legacy HF.
## Authored scenarios select one known direct destination per physical radio.
## Values are provisional fictional presets, not surveyed RF.
const RELAY_ID := "RLY-01"
const RELAY_CHANNEL := "A"
const CARRIER_SNR_DB := 3.0
const DATA_SNR_DB := 6.0
const ACQUIRE_SECONDS := 3
const TIMEOUT_SECONDS := 12
const REPLY_DELAY_SECONDS := 2

# Scenario inputs, not directly visible to local instruments. The external node
# can continue emitting and accepting requests while Meridian is offline.
const Infrastructure = preload("res://simulation/communications/external_infrastructure.gd")
var world: Infrastructure
var _uplink_id := "HF-01"
var _legacy := true
var _targets: Dictionary = {}
var _actual_targets: Dictionary = {}
var _rate_limit := 96

func _init(infrastructure: Infrastructure = null, uplink_id: String = "HF-01") -> void:
	assert(uplink_id in ["HF-01", "VHF-01"], "Invalid terrestrial antenna")
	world = infrastructure if infrastructure != null else Infrastructure.new()
	_uplink_id = uplink_id
	_legacy = not world.has_authored_manifest() and uplink_id == "HF-01"
	if not _legacy:
		var band := "HF" if uplink_id == "HF-01" else "VHF"
		_rate_limit = 128 if band == "HF" else 2048
		for link in world.known_local_links().values():
			if link.band == band:
				_targets[link.target] = int(link.rate)
		for link in world.actual_local_links().values():
			if link.band == band:
				_actual_targets[link.target] = int(link.rate)
		# An authored channel is a stable target identity, not a renumbered slot.
		var ids := _targets.keys()
		ids.sort()
		_channel = String(ids[0]) if not ids.is_empty() else ""

func available_channels() -> Array[String]:
	var result: Array[String] = []
	if _legacy:
		result.append("A")
		result.append("B")
	else:
		result.assign(_targets.keys())
		result.sort()
	return result

func _target() -> String:
	return RELAY_ID if _legacy else _channel

func _has_selected_target() -> bool:
	return _channel == RELAY_CHANNEL if _legacy else _targets.has(_channel)

func _physical_target() -> bool:
	return _has_selected_target() and (_legacy or _actual_targets.has(_target()))
var _rx_loss_db := 0.0
var _tx_loss_db := 0.0
var _noise_dbm := -108.0

# Configured local state and observed link state.
var _channel := RELAY_CHANNEL
var _rack := ""
var _hf_ready := false
var _rack_ready := false
var _rack_free := true
var _state := "IDLE"
var _reason := "NOT CONFIGURED"
var _acquire_elapsed := 0
var _handshake_seconds := 0
var _last_verified_at := -1
var _network_rate := 0
var _measurement: Dictionary = {}

# One outstanding request; retain the most recent successfully received report.
var _transfer := "IDLE"
var _request_id := 0
var _request_bytes := 0
var _sent_bytes := 0
var _response_bytes := 0
var _received_bytes := 0
var _wait_seconds := 0
var _pending_reply: Dictionary = {}
var _last_report: Dictionary = {}
var _interval_tx := 0
var _interval_rx := 0

func active() -> bool:
	return _state in ["ACQUIRING", "LINKED"]

func _transferring() -> bool:
	return _transfer in ["TX REQUEST", "WAIT REPLY", "RX RESPONSE"]

# Scenario/test inputs only. Link-local propagation inputs can later be supplied
# by shared environment/world models; no general weather model is implied.
func set_relay_condition(beacon: bool, receiver: bool, upstream: bool) -> void:
	world.set_relay_condition(beacon, receiver, upstream)

func set_path_conditions(rx_loss_db: float, tx_loss_db: float, noise_dbm: float) -> bool:
	if not is_finite(rx_loss_db) or not is_finite(tx_loss_db) or not is_finite(noise_dbm):
		return false
	if rx_loss_db < 0.0 or tx_loss_db < 0.0 or noise_dbm < -150.0 or noise_dbm > -30.0:
		return false
	_rx_loss_db = rx_loss_db
	_tx_loss_db = tx_loss_db
	_noise_dbm = noise_dbm
	return true

func configure_channel(channel: String) -> bool:
	if active() or not channel in available_channels() or channel == _channel:
		return false
	_channel = channel
	_measurement.clear()
	# Authored presets identify different endpoints. A previous endpoint's
	# handshake cannot be presented as verification of the new one.
	# Keep historical received reports with their own source identity.
	if not _legacy:
		_last_verified_at = -1
		_network_rate = 0
		_acquire_elapsed = 0
		_handshake_seconds = 0
	_state = "IDLE"
	_reason = "PRESET SELECTED"
	return true

func configure_rack(rack: String) -> bool:
	if active() or not rack in ["", "NET-01", "NET-02"] or rack == _rack:
		return false
	_rack = rack
	# The station refreshes the readiness of the newly selected rack.
	_rack_ready = false
	_state = "IDLE"
	_reason = "PROCESSOR UNASSIGNED" if rack.is_empty() else "PROCESSOR ASSIGNED"
	return true

# Supply/POST changes invalidate local capability immediately but do not
# integrate acquisition, radio observations, transmission or endpoint time.
func refresh_local(hf_ready: bool, rack_ready: bool, rack_free: bool = true) -> void:
	_rack_free = rack_free
	_hf_ready = hf_ready
	_rack_ready = rack_ready and not _rack.is_empty()
	if not _hf_ready:
		_measurement.clear()
	if active() and (not _hf_ready or not _rack_ready):
		_drop("LOCAL EQUIPMENT UNAVAILABLE", "LOST")

func can_connect() -> bool:
	return not active() and _hf_ready and _rack_ready and _rack_free and not _channel.is_empty()

func request_connect() -> bool:
	if not can_connect():
		return false
	_state = "ACQUIRING"
	_reason = "AWAITING TWO-WAY HANDSHAKE"
	_acquire_elapsed = 0
	_handshake_seconds = 0
	return true

func request_disconnect() -> bool:
	if not active():
		return false
	_drop("OPERATOR DISCONNECT", "IDLE")
	return true

func can_query() -> bool:
	return _state == "LINKED" and not _transferring()

func request_status() -> bool:
	if not can_query():
		return false
	_request_id += 1
	_request_bytes = ("STATUS %06d" % _request_id).to_utf8_buffer().size()
	_sent_bytes = 0
	_response_bytes = 0
	_received_bytes = 0
	_wait_seconds = 0
	_pending_reply.clear()
	_transfer = "TX REQUEST"
	return true

func _drop(reason: String, state: String) -> void:
	_state = state
	_reason = reason
	if _transferring():
		_transfer = "INTERRUPTED"
	_pending_reply.clear()

func _rate_bytes_per_second(snr: float) -> int:
	if snr < DATA_SNR_DB:
		return 0
	if _legacy:
		return clampi(floori(16.0 + (snr - DATA_SNR_DB) * 4.0), 16, 96)
	var limit := mini(_rate_limit, int(_targets.get(_target(), _rate_limit)))
	# Preserve SNR dependence, reach the provisional class rate under nominal conditions.
	return maxi(1, floori(float(limit) * clampf((snr - DATA_SNR_DB + 2.0) / 10.0, 0.1, 1.0)))

# Called only from station stepping. The observation is the selected receiver's
# measurement, not a copy of the remote node or hidden uplink conditions.
func _observe(scenario_time: int) -> void:
	_measurement.clear()
	if not _hf_ready or _channel.is_empty():
		return
	var strength := -92.0 - _rx_loss_db
	var snr := strength - _noise_dbm
	var carrier := _physical_target() and world.beacon_available(_target()) and snr >= CARRIER_SNR_DB
	_measurement = {"observed_at": scenario_time, "noise_dbm": _noise_dbm,
		"carrier": carrier, "signal_dbm": strength if carrier else null,
		"snr_db": snr if carrier else null}

func _two_way() -> bool:
	return _hf_ready and _rack_ready and _physical_target() and world.receiver_available(_target()) and _measurement.get("carrier", false) and float(_measurement.snr_db) >= DATA_SNR_DB and _uplink_snr() >= DATA_SNR_DB

func _uplink_snr() -> float:
	# Remote receiver is modeled separately from the local receiver.
	return -94.0 - _tx_loss_db - (-108.0)

# The remote reply is constructed only after the request is transmitted and
# reaches the endpoint. Its request ID acknowledges the actual local request.
func _relay_status_reply(scenario_time: int) -> Dictionary:
	var payload: String
	if _legacy:
		payload = "RLY-01 / STATUS ACK %06d\nUPSTREAM: %s\nSERVICE UPTIME: %d s" % [
			_request_id, "AVAILABLE" if world.relay_upstream() else "NO ROUTE", world.relay_uptime()]
	else:
		payload = "%s / STATUS ACK %06d\nUPSTREAM: %s" % [_target(), _request_id, "AVAILABLE" if world.ground_upstream(_target()) else "NO ROUTE"]
	return {"source": _target(), "request_id": _request_id, "issued_at": scenario_time,
		"text": payload, "bytes": payload.to_utf8_buffer().size()}

func _advance_transfer(scenario_time: int) -> void:
	match _transfer:
		"TX REQUEST":
			var before := _sent_bytes
			_sent_bytes = mini(_request_bytes, _sent_bytes + _rate_bytes_per_second(_uplink_snr()))
			_interval_tx += _sent_bytes - before
			if _sent_bytes == _request_bytes:
				_transfer = "WAIT REPLY"
		"WAIT REPLY":
			_wait_seconds += 1
			if _wait_seconds == 1:
				_pending_reply = _relay_status_reply(scenario_time)
			if _wait_seconds >= REPLY_DELAY_SECONDS:
				_response_bytes = _pending_reply.bytes
				_transfer = "RX RESPONSE"
		"RX RESPONSE":
			var before := _received_bytes
			_received_bytes = mini(_response_bytes, _received_bytes + _rate_bytes_per_second(float(_measurement.snr_db)))
			_interval_rx += _received_bytes - before
			if _received_bytes == _response_bytes:
				_last_report = _pending_reply.duplicate(true)
				_last_report["received_at"] = scenario_time
				_pending_reply.clear()
				_transfer = "ACKNOWLEDGED"

# One whole elapsed interval, with local capability captured before POST
# progresses for the same interval. The endpoint evolves even with no local link.
func advance_interval(scenario_time: int) -> void:
	_interval_tx = 0
	_interval_rx = 0
	_observe(scenario_time)
	if _state == "ACQUIRING":
		_acquire_elapsed += 1
		if _two_way():
			_handshake_seconds += 1
			if _handshake_seconds >= ACQUIRE_SECONDS:
				_state = "LINKED"
				_reason = "TWO-WAY HANDSHAKE VERIFIED"
				_last_verified_at = scenario_time
				_update_network_rate()
		else:
			_handshake_seconds = 0
		if _state == "ACQUIRING" and _acquire_elapsed >= TIMEOUT_SECONDS:
			_drop("NO REPLY" if _measurement.get("carrier", false) else "NO CARRIER", "FAILED")
	elif _state == "LINKED":
		if not _two_way():
			_drop("REPLY LOST" if _measurement.get("carrier", false) else "CARRIER LOST", "LOST")
			return
		# Small periodic control exchange abstracts link supervision.
		_last_verified_at = scenario_time
		_update_network_rate()
		_advance_transfer(scenario_time)

func interval_bytes() -> Dictionary:
	return {"tx": _interval_tx, "rx": _interval_rx}

func readings() -> Dictionary:
	return {"relay_id": _target(), "directory_channel": RELAY_CHANNEL if _legacy else _target(),
		"channels": available_channels(), "legacy_channels": _legacy,
		"channel": _channel, "rack": _rack, "hf_ready": _hf_ready, "rack_ready": _rack_ready, "rack_free": _rack_free,
		"state": _state, "reason": _reason, "active": active(), "can_connect": can_connect(),
		"can_query": can_query(), "acquire_elapsed": _acquire_elapsed, "acquire_timeout": TIMEOUT_SECONDS,
		"handshake_seconds": _handshake_seconds, "handshake_required": ACQUIRE_SECONDS,
		"last_verified_at": _last_verified_at, "measurement": _measurement.duplicate(true),
		"carrier_threshold_db": CARRIER_SNR_DB, "data_threshold_db": DATA_SNR_DB,
		"network_rate": int(network_uplink().rate),
		"transfer": _transfer, "request_id": _request_id, "request_bytes": _request_bytes,
		"sent_bytes": _sent_bytes, "response_bytes": _response_bytes, "received_bytes": _received_bytes,
		"last_report": _last_report.duplicate(true)}

func assigned_rack() -> String:
	return _rack

func is_linked() -> bool:
	return _state == "LINKED"

func _update_network_rate() -> void:
	_network_rate = mini(_rate_bytes_per_second(float(_measurement.snr_db)), _rate_bytes_per_second(_uplink_snr()))

# Local configuration only; loss of readiness or carrier does not change it.
func network_binding_descriptor() -> Dictionary:
	if not _has_selected_target() or _rack.is_empty():
		return {}
	return {"uplink": _uplink_id, "target": _target(), "rack": _rack, "channel": _channel}

func network_uplink() -> Dictionary:
	var rate := _network_rate if is_linked() else 0
	return {"id": _uplink_id, "target": _target(), "linked": is_linked(), "state": _state,
		"rate": rate, "busy": _transferring(), "configured": _has_selected_target() and not _rack.is_empty()}

# Store the actual exchange phase, pending reply and local observations.
# World conditions belong to the independently restored infrastructure.
const SAVE_FIELDS := ["_rx_loss_db", "_tx_loss_db", "_noise_dbm", "_channel", "_rack",
	"_hf_ready", "_rack_ready", "_rack_free", "_state", "_reason", "_acquire_elapsed",
	"_handshake_seconds", "_last_verified_at", "_network_rate", "_measurement", "_transfer",
	"_request_id", "_request_bytes", "_sent_bytes", "_response_bytes", "_received_bytes",
	"_wait_seconds", "_pending_reply", "_last_report", "_interval_tx", "_interval_rx"]

func export_state() -> Dictionary:
	var snapshot := {}
	for field in SAVE_FIELDS:
		snapshot[field] = get(field)
	return snapshot.duplicate(true)

func restore_state(snapshot: Dictionary, scenario_seconds: int) -> bool:
	if scenario_seconds < 0 or snapshot.size() != SAVE_FIELDS.size():
		return false
	var candidate = get_script().new(world, _uplink_id)
	for field in SAVE_FIELDS:
		if not snapshot.has(field) or typeof(snapshot[field]) != typeof(candidate.get(field)):
			return false
		candidate.set(field, snapshot[field])
	if not candidate._valid_saved_state(scenario_seconds):
		return false
	var detached: Dictionary = snapshot.duplicate(true)
	for field in SAVE_FIELDS:
		set(field, detached[field])
	return true

func _valid_saved_report(record: Dictionary, now: int, received: bool, max_id: int) -> bool:
	if record.is_empty():
		return true
	if record.size() != (6 if received else 5) or not (record.get("source") == RELAY_ID if _legacy else _targets.has(record.get("source"))) or not record.get("request_id") is int or not record.get("issued_at") is int or not record.get("text") is String or not record.get("bytes") is int:
		return false
	if record.request_id < 1 or record.request_id > max_id or record.issued_at < 0 or record.issued_at > now or record.bytes <= 0 or record.bytes != record.text.to_utf8_buffer().size():
		return false
	return not received or (record.get("received_at") is int and record.received_at >= record.issued_at and record.received_at <= now)

func _valid_saved_state(now: int) -> bool:
	if not is_finite(_rx_loss_db) or not is_finite(_tx_loss_db) or not is_finite(_noise_dbm) or _rx_loss_db < 0.0 or _tx_loss_db < 0.0 or _noise_dbm < -150.0 or _noise_dbm > -30.0:
		return false
	if (not _channel.is_empty() and _channel not in available_channels()) or _rack not in ["", "NET-01", "NET-02"] or (_rack.is_empty() and _rack_ready):
		return false
	if _state not in ["IDLE", "ACQUIRING", "LINKED", "FAILED", "LOST"] or _reason.is_empty():
		return false
	if _acquire_elapsed < 0 or _acquire_elapsed > TIMEOUT_SECONDS or _handshake_seconds < 0 or _handshake_seconds > ACQUIRE_SECONDS or _handshake_seconds > _acquire_elapsed or _last_verified_at < -1 or _last_verified_at > now:
		return false
	if _network_rate < 0 or _network_rate > _rate_limit:
		return false
	if active() and (not _hf_ready or not _rack_ready or _channel.is_empty()):
		return false
	if _state == "ACQUIRING" and (_acquire_elapsed >= TIMEOUT_SECONDS or _handshake_seconds >= ACQUIRE_SECONDS):
		return false
	if _state == "LINKED" and (_handshake_seconds != ACQUIRE_SECONDS or _last_verified_at < 0 or _network_rate < (16 if _legacy else 1)):
		return false
	if not _measurement.is_empty():
		if not _hf_ready or _channel.is_empty() or _measurement.size() != 5 or not _measurement.get("observed_at") is int or not _measurement.get("noise_dbm") is float or not _measurement.get("carrier") is bool:
			return false
		if _measurement.observed_at < 0 or _measurement.observed_at > now or not is_finite(_measurement.noise_dbm) or _measurement.noise_dbm < -150.0 or _measurement.noise_dbm > -30.0:
			return false
		if _measurement.carrier:
			if not _has_selected_target() or not _measurement.get("signal_dbm") is float or not _measurement.get("snr_db") is float or not is_finite(_measurement.signal_dbm) or not is_finite(_measurement.snr_db) or _measurement.snr_db < CARRIER_SNR_DB:
				return false
			if not is_equal_approx(_measurement.signal_dbm - _measurement.noise_dbm, _measurement.snr_db):
				return false
		elif not _measurement.has("signal_dbm") or not _measurement.has("snr_db") or _measurement.signal_dbm != null or _measurement.snr_db != null:
			return false
	if _state == "LINKED" and (not _measurement.get("carrier", false) or _measurement.observed_at != _last_verified_at):
		return false
	if _transfer not in ["IDLE", "TX REQUEST", "WAIT REPLY", "RX RESPONSE", "ACKNOWLEDGED", "INTERRUPTED"] or (_transferring() and _state != "LINKED"):
		return false
	if _request_id < 0 or _request_bytes < 0 or _sent_bytes < 0 or _sent_bytes > _request_bytes or _response_bytes < 0 or _received_bytes < 0 or _received_bytes > _response_bytes or _wait_seconds < 0 or _wait_seconds > REPLY_DELAY_SECONDS:
		return false
	if _interval_tx < 0 or _interval_tx > _rate_limit or _interval_rx < 0 or _interval_rx > _rate_limit:
		return false
	if not _valid_saved_report(_pending_reply, now, false, _request_id) or not _valid_saved_report(_last_report, now, true, _request_id):
		return false
	if _request_id == 0:
		return _transfer == "IDLE" and _request_bytes == 0 and _response_bytes == 0 and _wait_seconds == 0 and _pending_reply.is_empty() and _last_report.is_empty()
	if _request_bytes != ("STATUS %06d" % _request_id).to_utf8_buffer().size() or _transfer == "IDLE":
		return false
	if not _pending_reply.is_empty() and (_pending_reply.request_id != _request_id or _pending_reply.source != _target()):
		return false
	match _transfer:
		"TX REQUEST":
			return _sent_bytes < _request_bytes and _response_bytes == 0 and _wait_seconds == 0 and _pending_reply.is_empty()
		"WAIT REPLY":
			return _sent_bytes == _request_bytes and _response_bytes == 0 and _wait_seconds < REPLY_DELAY_SECONDS and (_pending_reply.is_empty() == (_wait_seconds == 0))
		"RX RESPONSE":
			return _sent_bytes == _request_bytes and _wait_seconds == REPLY_DELAY_SECONDS and not _pending_reply.is_empty() and _response_bytes == _pending_reply.bytes and _received_bytes < _response_bytes
		"ACKNOWLEDGED":
			return _sent_bytes == _request_bytes and _received_bytes == _response_bytes and _pending_reply.is_empty() and not _last_report.is_empty() and _last_report.request_id == _request_id and _last_report.bytes == _response_bytes
		"INTERRUPTED":
			return _pending_reply.is_empty()
	return false
