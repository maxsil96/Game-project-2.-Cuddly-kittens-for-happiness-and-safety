extends RefCounted
## Session clock and authoritative subsystem instances.
enum Status { NOMINAL, FAULT, NO_TELEMETRY }

const STATION_NAME := "MERIDIAN STATION"
# Provisional scenario start, interpreted as station-local calendar time.
const START_DATETIME := "2026-02-12T08:00:00"
const INITIAL_COMMS_OUTAGE_SECONDS := 3 * 86400

const Electrical = preload("res://simulation/electrical/electrical_system.gd")

var electrical := Electrical.new()
var power_status: Status:
	get:
		return Status.NOMINAL if electrical.all_demand_served() else Status.FAULT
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
		var previous := elapsed_seconds()
		_elapsed += seconds
		# One electrical step per whole simulated second; no dependency on frames.
		for tick in range(previous, elapsed_seconds()):
			electrical.step()

func elapsed_seconds() -> int:
	return floori(_elapsed + 0.000001)

func station_datetime() -> Dictionary:
	return Time.get_datetime_dict_from_unix_time(_start_unix + elapsed_seconds())

func comms_outage_seconds() -> int:
	# Initial continuous outage only; repair/reconnection behavior is not modeled.
	return INITIAL_COMMS_OUTAGE_SECONDS + elapsed_seconds()
