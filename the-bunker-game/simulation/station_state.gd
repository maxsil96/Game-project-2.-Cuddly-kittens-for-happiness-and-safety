extends RefCounted
## Initial station/session state. Detailed equipment behavior belongs in later models.
enum Status { NOMINAL, FAULT, NO_TELEMETRY }

const STATION_NAME := "MERIDIAN STATION"
# Provisional scenario start, interpreted as station-local calendar time.
const START_DATETIME := "2026-02-12T08:00:00"
const INITIAL_COMMS_OUTAGE_SECONDS := 3 * 86400

var power_status: Status = Status.NOMINAL
var external_comms_status: Status = Status.FAULT
var habitat_status: Status = Status.NO_TELEMETRY
var technical_status: Status = Status.NO_TELEMETRY
var research_status: Status = Status.NO_TELEMETRY
var storage_status: Status = Status.NO_TELEMETRY

var _start_unix: int
var _elapsed: float = 0.0

func _init() -> void:
	_start_unix = Time.get_unix_time_from_datetime_string(START_DATETIME)

func advance(seconds: float) -> void:
	if is_finite(seconds) and seconds > 0.0:
		_elapsed += seconds

func elapsed_seconds() -> int:
	return floori(_elapsed + 0.000001)

func station_datetime() -> Dictionary:
	return Time.get_datetime_dict_from_unix_time(_start_unix + elapsed_seconds())

func comms_outage_seconds() -> int:
	# Initial continuous outage only; repair/reconnection behavior is not modeled.
	return INITIAL_COMMS_OUTAGE_SECONDS + elapsed_seconds()
