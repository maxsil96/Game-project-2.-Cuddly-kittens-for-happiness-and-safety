extends RefCounted
## A configured data session. Carrier lock is necessary but not sufficient.
const REGISTER_SECONDS := 3
const REGISTER_TIMEOUT := 8
const MIN_SNR := 12.0
const LONG_REGISTER_SECONDS := 5
const LONG_REGISTER_TIMEOUT := 12
const LONG_MIN_SNR := 8.0

var rack := ""
var rack_ready := false
var rack_free := true
var state := "IDLE"
var reason := "NOT CONNECTED"
var _target := ""
var _rf_ready := false
var _carrier_locked := false
var _registration := 0
var _elapsed := 0
var _verified_at := -1
var _uplink_rate := 0
var _downlink_rate := 0
var _transfer := "IDLE"
var _direction := ""
var _sequence := 0
var _bytes := 0
var _total := 0
var _payload := PackedByteArray()
var _issued_at := -1
var _rows := 0
var _last_download: Dictionary = {}
var _download_bytes := PackedByteArray()
var _last_upload: Dictionary = {}
var _interval_tx := 0
var _interval_rx := 0
var _long_range := false
var _phase_wait := 0

func _init(long_range: bool = false) -> void:
	_long_range = long_range

func active() -> bool:
	return state in ["REGISTERING", "LINKED"]

func transferring() -> bool:
	return _transfer in ["REQUEST", "TRANSFER", "WAIT ACK"]

func configure_rack(id: String) -> bool:
	if active() or not id in ["", "NET-01", "NET-02"] or rack == id:
		return false
	rack = id
	rack_ready = false
	return true

func refresh_local(target: String, rf: bool, locked: bool, ready: bool, available: bool) -> void:
	_target = target
	_rf_ready = rf
	_carrier_locked = locked
	rack_ready = ready and not rack.is_empty()
	rack_free = available
	if active() and (not _rf_ready or not rack_ready or not rack_free):
		_drop("LOST", "LOCAL EQUIPMENT UNAVAILABLE")

func can_connect() -> bool:
	return not active() and _rf_ready and _carrier_locked and rack_ready and rack_free and not _target.is_empty()

func connect_session() -> bool:
	if not can_connect():
		return false
	state = "REGISTERING"
	reason = "AWAITING REMOTE REGISTRATION"
	_registration = 0
	_elapsed = 0
	return true

# Station checks retained active bridge intent before calling this.
func reacquire_session() -> bool:
	return state == "LOST" and _verified_at >= 0 and connect_session()

# Directory withdrawal is not an operator disconnect. Retained records survive.
func invalidate_target() -> void:
	if active():
		_drop("LOST", "DIRECTORY WITHDRAWAL")
	_target = ""
	_carrier_locked = false

func disconnect_session() -> bool:
	if not active():
		return false
	_drop("IDLE", "OPERATOR DISCONNECT")
	return true

func _drop(next: String, why: String) -> void:
	state = next
	reason = why
	_uplink_rate = 0
	_downlink_rate = 0
	if transferring():
		_transfer = "INTERRUPTED"
	_payload = PackedByteArray()
	_phase_wait = 0

func can_transfer() -> bool:
	return state == "LINKED" and not transferring()

func request_download() -> bool:
	if not can_transfer():
		return false
	_begin("DOWNLOAD")
	_transfer = "REQUEST"
	_phase_wait = 2 if _long_range else 1
	return true

func request_upload(payload: PackedByteArray, now: int) -> bool:
	if not can_transfer() or payload.is_empty():
		return false
	_begin("UPLOAD")
	_payload = payload.duplicate()
	_total = _payload.size()
	_issued_at = now
	_transfer = "TRANSFER"
	return true

func _begin(direction: String) -> void:
	_sequence += 1
	_direction = direction
	_bytes = 0
	_total = 0
	_rows = 0
	_issued_at = -1
	_payload = PackedByteArray()

func _throughput(snr: float) -> int:
	if _long_range:
		return clampi(floori(128.0 + (snr - LONG_MIN_SNR) * 64.0), 128, 1024)
	return clampi(floori(8192.0 + (snr - MIN_SNR) * 2048.0), 8192, 32768)

func _observe_capacity(now: int, up: float, down: float) -> void:
	_verified_at = now
	_uplink_rate = _throughput(up)
	_downlink_rate = _throughput(down)

func _native_rate() -> int:
	return _uplink_rate if _direction == "UPLOAD" and transferring() else _downlink_rate

# The endpoint and local observations are evaluated once per elapsed interval.
# The last second at LOS does not deliver bytes: the link is no longer observed.
func advance_interval(now: int, unit: Dictionary, prediction: Dictionary, contacts) -> void:
	if not active():
		_interval_tx = 0
		_interval_rx = 0
		return
	var locked: bool = unit.contact == "LOCKED"
	var down: float = float(unit.measurement.get("snr_db", 0.0)) if locked else 0.0
	advance_observed_interval(now, unit.id, prediction, contacts, locked, contacts.uplink_snr(_target, down), down)

# Shared HEO calls the same transfer lifecycle with independently evaluated
# TX and RX quality. These internal values are not remote telemetry.
func advance_observed_interval(now: int, endpoint: String, prediction: Dictionary, contacts, locked: bool, up: float, down: float) -> void:
	_interval_tx = 0
	_interval_rx = 0
	if not active():
		return
	if prediction.is_empty() or not prediction.visible:
		_drop("LOST", "END OF CONTACT")
		return
	if not locked:
		_drop("LOST", "LOCAL RF LOCK LOST" if _long_range else "CARRIER LOCK LOST")
		return
	var threshold := LONG_MIN_SNR if _long_range else MIN_SNR
	var two_way: bool = contacts.receiver_available(_target) and down >= threshold and up >= threshold
	if state == "REGISTERING":
		_elapsed += 1
		_registration = _registration + 1 if two_way else 0
		if _registration >= (LONG_REGISTER_SECONDS if _long_range else REGISTER_SECONDS):
			state = "LINKED"
			reason = "TWO-WAY SESSION VERIFIED"
			_observe_capacity(now, up, down)
		elif _elapsed >= (LONG_REGISTER_TIMEOUT if _long_range else REGISTER_TIMEOUT):
			_drop("FAILED", "NO REGISTRATION REPLY")
		return
	if not two_way:
		_drop("LOST", "REMOTE REPLY LOST")
		return
	_observe_capacity(now, up, down)
	match _transfer:
		"REQUEST":
			_phase_wait -= 1
			if _phase_wait > 0:
				return
			# Remote service builds actual forecast records, not fictitious observed history.
			var archive: Dictionary = contacts.ephemeris_archive(_target, now)
			_payload = archive.payload
			_rows = archive.rows
			_issued_at = now
			_total = _payload.size()
			_transfer = "TRANSFER"
		"TRANSFER":
			var before := _bytes
			_bytes = mini(_total, _bytes + _native_rate())
			if _direction == "UPLOAD":
				_interval_tx += _bytes - before
			else:
				_interval_rx += _bytes - before
			if _bytes == _total:
				if _direction == "UPLOAD":
					contacts.accept_upload(_target, endpoint, _sequence, _payload, now)
				else:
					_download_bytes = _payload.duplicate()
					_last_download = {"source": _target, "sequence": _sequence, "bytes": _total,
						"rows": _rows, "issued_at": _issued_at, "received_at": now,
						"preview": _download_bytes.get_string_from_utf8().get_slice("\n", 1)}
				_transfer = "WAIT ACK"
				_phase_wait = 2 if _long_range else 1
		"WAIT ACK":
			_phase_wait -= 1
			if _phase_wait > 0:
				return
			if _direction == "UPLOAD":
				_last_upload = {"destination": _target, "sequence": _sequence, "bytes": _total,
					"issued_at": _issued_at, "acknowledged_at": now}
			_transfer = "ACKNOWLEDGED"
			_payload = PackedByteArray()

func downloaded_payload() -> PackedByteArray:
	return _download_bytes.duplicate()

func interval_bytes() -> Dictionary:
	return {"tx": _interval_tx, "rx": _interval_rx}

func readings() -> Dictionary:
	return {"rack": rack, "rack_ready": rack_ready, "rack_free": rack_free,
		"state": state, "reason": reason, "active": active(), "can_connect": can_connect(),
		"can_transfer": can_transfer(), "registration": _registration, "elapsed": _elapsed,
		"verified_at": _verified_at, "rate_bps": _native_rate(), "uplink_bps": _uplink_rate, "downlink_bps": _downlink_rate,
		"registration_required": LONG_REGISTER_SECONDS if _long_range else REGISTER_SECONDS,
		"registration_timeout": LONG_REGISTER_TIMEOUT if _long_range else REGISTER_TIMEOUT, "transfer": _transfer,
		"direction": _direction, "sequence": _sequence, "bytes": _bytes, "total": _total,
		"last_download": _last_download.duplicate(true), "last_upload": _last_upload.duplicate(true)}

func network_rate() -> int:
	return mini(_uplink_rate, _downlink_rate)

# The session owns its native protocol, not the antenna or remote endpoint.
# Explicit fields include the bytes already accepted remotely but not yet ACKed.
const SAVE_FIELDS := ["rack", "rack_ready", "rack_free", "state", "reason",
	"_target", "_rf_ready", "_carrier_locked", "_registration", "_elapsed",
	"_verified_at", "_uplink_rate", "_downlink_rate", "_transfer", "_direction",
	"_sequence", "_bytes", "_total", "_payload", "_issued_at", "_rows",
	"_last_download", "_download_bytes", "_last_upload", "_interval_tx",
	"_interval_rx", "_long_range", "_phase_wait"]

func export_state() -> Dictionary:
	var snapshot := {}
	for field in SAVE_FIELDS:
		snapshot[field] = get(field)
	return snapshot.duplicate(true)

func restore_state(snapshot: Dictionary, now: int) -> bool:
	if now < 0 or snapshot.size() != SAVE_FIELDS.size():
		return false
	var candidate = get_script().new(_long_range)
	for field in SAVE_FIELDS:
		if not snapshot.has(field) or typeof(snapshot[field]) != typeof(candidate.get(field)):
			return false
		candidate.set(field, snapshot[field])
	if candidate._long_range != _long_range or not candidate._valid_saved_state(now):
		return false
	var detached := snapshot.duplicate(true)
	for field in SAVE_FIELDS:
		set(field, detached[field])
	return true

func _valid_saved_record(record: Dictionary, now: int, download: bool) -> bool:
	if record.is_empty():
		return true
	var endpoint := "source" if download else "destination"
	var end_time := "received_at" if download else "acknowledged_at"
	if record.size() != (7 if download else 5) or not record.get(endpoint) is String or record[endpoint].is_empty():
		return false
	if not record.get("sequence") is int or record.sequence < 1 or record.sequence > _sequence:
		return false
	if not record.get("bytes") is int or record.bytes <= 0 or not record.get("issued_at") is int or not record.get(end_time) is int:
		return false
	if record.issued_at < 0 or record.issued_at > record[end_time] or record[end_time] > now:
		return false
	if download:
		return record.get("rows") is int and record.rows >= 0 and record.get("preview") is String and record.bytes == _download_bytes.size() and record.preview == _download_bytes.get_string_from_utf8().get_slice("\n", 1)
	return true

func _valid_saved_state(now: int) -> bool:
	var required := LONG_REGISTER_SECONDS if _long_range else REGISTER_SECONDS
	var timeout := LONG_REGISTER_TIMEOUT if _long_range else REGISTER_TIMEOUT
	var min_rate := 128 if _long_range else 8192
	var max_rate := 1024 if _long_range else 32768
	var max_wait := 2 if _long_range else 1
	if rack not in ["", "NET-01", "NET-02"] or (rack.is_empty() and rack_ready):
		return false
	if state not in ["IDLE", "REGISTERING", "LINKED", "FAILED", "LOST"] or reason.is_empty():
		return false
	if _elapsed < 0 or _elapsed > timeout or _registration < 0 or _registration > required or _registration > _elapsed or _verified_at < -1 or _verified_at > now:
		return false
	if active() and (not _rf_ready or not rack_ready or not rack_free or _target.is_empty()):
		return false
	if state == "REGISTERING" and (_elapsed >= timeout or _registration >= required):
		return false
	if state == "LINKED":
		if _registration != required or _verified_at < 0 or _uplink_rate < min_rate or _uplink_rate > max_rate or _downlink_rate < min_rate or _downlink_rate > max_rate:
			return false
	elif _uplink_rate != 0 or _downlink_rate != 0:
		return false
	# Carrier loss may precede the next timed link observation. Do not
	# synthesize a LOST transition merely because a saved carrier is absent.
	if _transfer not in ["IDLE", "REQUEST", "TRANSFER", "WAIT ACK", "ACKNOWLEDGED", "INTERRUPTED"] or (transferring() and state != "LINKED"):
		return false
	if _sequence < 0 or _bytes < 0 or _total < 0 or _bytes > _total or _rows < 0 or _issued_at < -1 or _issued_at > now or _phase_wait < 0 or _phase_wait > max_wait:
		return false
	if _interval_tx < 0 or _interval_tx > max_rate or _interval_rx < 0 or _interval_rx > max_rate or (_interval_tx > 0 and _interval_rx > 0):
		return false
	if not _valid_saved_record(_last_download, now, true) or not _valid_saved_record(_last_upload, now, false):
		return false
	if _last_download.is_empty() != _download_bytes.is_empty():
		return false
	if _sequence == 0:
		return _transfer == "IDLE" and _direction.is_empty() and _total == 0 and _issued_at == -1 and _rows == 0 and _phase_wait == 0 and _payload.is_empty() and _last_download.is_empty() and _last_upload.is_empty()
	if _direction not in ["UPLOAD", "DOWNLOAD"] or _transfer == "IDLE" or (_direction == "UPLOAD" and _rows != 0):
		return false
	match _transfer:
		"REQUEST":
			return _direction == "DOWNLOAD" and _total == 0 and _issued_at == -1 and _rows == 0 and _phase_wait > 0 and _payload.is_empty()
		"TRANSFER":
			return _total > 0 and _bytes < _total and _payload.size() == _total and _issued_at >= 0 and _phase_wait == 0
		"WAIT ACK":
			if _total <= 0 or _bytes != _total or _payload.size() != _total or _issued_at < 0 or _phase_wait <= 0:
				return false
			if _direction == "DOWNLOAD":
				return _last_download.get("sequence") == _sequence and _last_download.get("source") == _target and _last_download.get("issued_at") == _issued_at and _last_download.get("rows") == _rows and _payload == _download_bytes
			return true
		"ACKNOWLEDGED":
			if _total <= 0 or _bytes != _total or not _payload.is_empty() or _phase_wait != 0 or _issued_at < 0:
				return false
			var record := _last_download if _direction == "DOWNLOAD" else _last_upload
			return record.get("sequence") == _sequence and record.get("bytes") == _total and record.get("issued_at") == _issued_at
		"INTERRUPTED":
			return _payload.is_empty() and _phase_wait == 0 and (_issued_at >= 0 or (_direction == "DOWNLOAD" and _total == 0))
	return false
