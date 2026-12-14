extends RefCounted
## Installed communications electronics. Power state is not operational readiness.
## Ratings are provisional baseline electrical inputs, not RF output ratings.
const EQUIPMENT := [
	{"id": "NET-01", "kind": "rack", "rated_kw": 2.0},
	{"id": "NET-02", "kind": "rack", "rated_kw": 2.0},
	{"id": "SAT-01", "kind": "satellite", "rated_kw": 0.4},
	{"id": "SAT-02", "kind": "satellite", "rated_kw": 0.4},
	{"id": "HF-01", "kind": "hf", "rated_kw": 0.12},
	{"id": "VHF-01", "kind": "vhf", "rated_kw": 0.08},
]
const Alerts = preload("res://simulation/station_alerts.gd")
const EPS := 0.0000001
# Exact versioned demonstration package; not a starting unlock or generic registry.
const DRIVE_FIRMWARE_PACKAGE := "sample.bank.dsc.v1"
# Provisional durations, in whole simulation seconds. Local electronics only.
const COMMON_TESTS := [
	{"id": "controller", "label": "CONTROLLER SELF TEST", "seconds": 2, "critical": true},
	{"id": "memory", "label": "MEMORY SELF TEST", "seconds": 2, "critical": true},
	{"id": "interface", "label": "LOCAL INTERFACE TEST", "seconds": 2, "critical": true},
]
const KIND_TESTS := {
	"rack": [{"id": "storage", "label": "LOCAL STORAGE TEST", "seconds": 3, "critical": true}],
	"satellite": [{"id": "modem", "label": "MODEM SELF TEST", "seconds": 3, "critical": true},
		{"id": "drive", "label": "DRIVE CONTROLLER TEST", "seconds": 4, "critical": false}],
	"hf": [{"id": "receiver", "label": "RECEIVER SELF TEST", "seconds": 3, "critical": true}],
	"vhf": [{"id": "receiver", "label": "RECEIVER SELF TEST", "seconds": 3, "critical": true}],
}

var _equipment: Array[Dictionary] = []
# Last confirmed failed POST checks; retained until that check passes.
var _post_alerts: Dictionary = {}

func _init() -> void:
	for spec in EQUIPMENT:
		var unit: Dictionary = spec.duplicate(true)
		unit["power_requested"] = true
		unit["delivered_kw"] = 0.0
		unit["power_state"] = "UNPOWERED"
		unit["powered_seconds"] = 0
		unit["last_interval_kw"] = 0.0
		unit["last_interval_powered"] = false
		unit["run_requested"] = true
		unit["auto_restart"] = true
		unit["operation_state"] = "READY"
		unit["test_index"] = 0
		unit["test_elapsed"] = 0
		unit["sequence_elapsed"] = 0
		unit["sequence_total"] = 0
		unit["tests_current"] = true
		# Empty denotes the existing baseline firmware, not a missing controller.
		unit["drive_firmware_package"] = ""
		unit["tests"] = []
		unit["component_health"] = {}
		var specs: Array = COMMON_TESTS + KIND_TESTS[unit.kind]
		for test_spec in specs:
			var test: Dictionary = test_spec.duplicate(true)
			test["result"] = "PASS"
			unit.tests.append(test)
			unit.component_health[test.id] = true
			unit.sequence_total += test.seconds
		# Scenario prehistory: healthy equipment already completed local POST.
		# The first supply refresh validates readiness; no elapsed time or energy is credited.
		unit.test_index = unit.tests.size()
		unit.sequence_elapsed = unit.sequence_total
		_equipment.append(unit)

func _find(id: String) -> Dictionary:
	for unit in _equipment:
		if unit.id == id:
			return unit
	return {}

# Model input for electrical intent; does not by itself request startup.
func set_power_intent(id: String, enabled: bool) -> bool:
	var unit := _find(id)
	if unit.is_empty():
		return false
	unit.power_requested = enabled
	if not enabled:
		unit.run_requested = false
	return true

# Equipment commands validate intent independently of the electrical feeder.
func request_start(id: String) -> bool:
	var unit := _find(id)
	if unit.is_empty() or unit.run_requested:
		return false
	unit.power_requested = true
	unit.run_requested = true
	return true

func request_stop(id: String) -> bool:
	var unit := _find(id)
	if unit.is_empty() or not unit.power_requested:
		return false
	return set_power_intent(id, false)

func request_post(id: String) -> bool:
	var unit := _find(id)
	if unit.is_empty() or unit.power_state != "POWERED" or not unit.operation_state in ["READY", "DEGRADED", "FAULT"]:
		return false
	_begin_post(unit)
	return true

# Station validates possession and idle/session boundaries before calling.
# Commit the image atomically, then reuse the existing powered POST sequence.
# Power loss during POST does not undo the committed image.
func drive_firmware_blocker(id: String, package: String) -> String:
	var unit := _find(id)
	if unit.is_empty() or unit.kind != "satellite" or package != DRIVE_FIRMWARE_PACKAGE:
		return "INCOMPATIBLE TARGET"
	if unit.drive_firmware_package == package:
		return "REVISION ALREADY INSTALLED"
	if unit.power_state != "POWERED" or not unit.run_requested:
		return "CONTROLLER POWER REQUIRED"
	if unit.operation_state not in ["READY", "DEGRADED", "FAULT"]:
		return "CONTROLLER BUSY"
	return ""

func flash_drive_firmware(id: String, package: String) -> bool:
	if not drive_firmware_blocker(id, package).is_empty():
		return false
	var unit := _find(id)
	unit.drive_firmware_package = package
	_begin_post(unit)
	return true

func drive_firmware_package(id: String) -> String:
	var unit := _find(id)
	return String(unit.get("drive_firmware_package", ""))

func set_auto_restart(id: String, enabled: bool) -> bool:
	var unit := _find(id)
	if unit.is_empty() or unit.auto_restart == enabled:
		return false
	unit.auto_restart = enabled
	# Manual policy cancels an outstanding automatic restart.
	if not enabled and unit.operation_state == "UNPOWERED" and unit.run_requested:
		unit.run_requested = false
	return true

# Scenario/test input only. Detected on the next local POST.
func set_component_health(id: String, component: String, healthy: bool) -> bool:
	var unit := _find(id)
	if unit.is_empty() or not unit.component_health.has(component):
		return false
	unit.component_health[component] = healthy
	return true

func _begin_post(unit: Dictionary) -> void:
	unit.operation_state = "INITIALIZING"
	unit.tests_current = false
	unit.test_index = 0
	unit.test_elapsed = 0
	unit.sequence_elapsed = 0
	for test in unit.tests:
		test.result = "PENDING"
	unit.tests[0].result = "RUNNING"

func _interrupt_post(unit: Dictionary) -> void:
	if unit.operation_state == "INITIALIZING":
		for test in unit.tests:
			if test.result == "RUNNING":
				test.result = "INTERRUPTED"
			elif test.result == "PENDING":
				test.result = "NOT RUN"
	unit.tests_current = false

func _advance_post(unit: Dictionary) -> bool:
	if unit.operation_state != "INITIALIZING":
		return false
	var test: Dictionary = unit.tests[unit.test_index]
	unit.test_elapsed += 1
	unit.sequence_elapsed += 1
	if unit.test_elapsed < test.seconds:
		return false
	test.result = "PASS" if unit.component_health[test.id] else "FAIL"
	var failed: bool = test.result == "FAIL"
	_record_post_result(unit.id, test)
	unit.test_index += 1
	unit.test_elapsed = 0
	if failed and test.critical:
		for remaining in unit.tests:
			if remaining.result == "PENDING":
				remaining.result = "NOT RUN"
		unit.operation_state = "FAULT"
		unit.tests_current = true
		return true
	if unit.test_index < unit.tests.size():
		unit.tests[unit.test_index].result = "RUNNING"
		return failed
	unit.operation_state = "READY"
	for completed in unit.tests:
		if completed.result == "FAIL":
			unit.operation_state = "DEGRADED"
	unit.tests_current = true
	return failed

# Collect binary electronics demand. Heating and variable radio modes are not yet modeled.
# The full form is used for installation metadata. Routine power updates
# need only the same demand vector, without descriptions or nominal ratings.
func requests(include_metadata: bool = true) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for unit in _equipment:
		var demand: float = unit.rated_kw if unit.power_requested else 0.0
		var request := {"id": unit.id, "requested_kw": demand, "minimum_kw": demand}
		if include_metadata:
			request["description"] = {"rack": "NETWORK PROCESSOR", "satellite": "SATELLITE TERMINAL", "hf": "HF TRANSCEIVER", "vhf": "VHF TRANSCEIVER"}.get(unit.kind, unit.id)
			request["nominal_kw"] = unit.rated_kw
		result.append(request)
	return result

func _is_powered(unit: Dictionary, delivered_kw: float) -> bool:
	return unit.power_requested and delivered_kw + EPS >= float(unit.rated_kw)

# A zero-time refresh publishes the allocation for the next interval, not elapsed energy.
func refresh_supply(allocation: Dictionary) -> void:
	for unit in _equipment:
		var delivered: float = allocation.get(unit.id, 0.0)
		unit.delivered_kw = delivered
		var was_powered: bool = unit.power_state == "POWERED"
		if not unit.power_requested:
			_interrupt_post(unit)
			unit.power_state = "OFF"
			unit.operation_state = "OFF"
		elif not _is_powered(unit, delivered):
			_interrupt_post(unit)
			unit.power_state = "UNPOWERED"
			unit.operation_state = "UNPOWERED"
			if was_powered and not unit.auto_restart:
				unit.run_requested = false
		else:
			unit.power_state = "POWERED"
			if not unit.run_requested:
				unit.operation_state = "NEED START"
			elif unit.operation_state in ["OFF", "UNPOWERED", "NEED START"]:
				_begin_post(unit)

# Called exactly once per elapsed whole second with the allocation used by electrical.step().
# Returns whether a new failing result needs reconciliation before supply changes.
func advance_interval(allocation: Dictionary) -> bool:
	var post_failure_observed := false
	for unit in _equipment:
		var delivered: float = allocation.get(unit.id, 0.0)
		unit.last_interval_kw = delivered
		unit.last_interval_powered = _is_powered(unit, delivered)
		if unit.last_interval_powered:
			unit.powered_seconds += 1
			if _advance_post(unit):
				post_failure_observed = true
	return post_failure_observed

# Instrument telemetry excludes latent scenario health flags.
func _reading(unit: Dictionary) -> Dictionary:
	var snapshot := unit.duplicate(true)
	snapshot.erase("component_health")
	return snapshot

func equipment_reading(id: String) -> Dictionary:
	var unit := _find(id)
	return {} if unit.is_empty() else _reading(unit)

func readings() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for unit in _equipment:
		result.append(_reading(unit))
	return result

# Focused dependency query; a local POST pass is required for the first HF slice.
func is_ready(id: String) -> bool:
	var unit := _find(id)
	return not unit.is_empty() and unit.power_state == "POWERED" and unit.operation_state == "READY"

# A failed drive-controller POST leaves stationary RF capability available.
func is_satellite_rf_ready(id: String) -> bool:
	var unit := _find(id)
	return not unit.is_empty() and unit.kind == "satellite" and unit.power_state == "POWERED" and unit.operation_state in ["READY", "DEGRADED"]

# A completed check updates the evidence while its elapsed interval is still
# powered. An interrupted sequence does not erase results from completed checks.
func _record_post_result(id: String, test: Dictionary) -> void:
	var key := id + "/POST/" + String(test.id)
	if test.result == "PASS":
		_post_alerts.erase(key)
	else:
		_post_alerts[key] = {"id": key, "equipment_id": id, "severity": Alerts.Severity.CAUTION,
			"caption": id + " " + String(test.id).to_upper() + " POST FAIL",
			"description": String(test.label) + " reported FAIL. " + ("Critical local test; equipment operation unavailable." if test.critical else "Noncritical local test; equipment capability degraded."),
			"destination": {"system": "communications", "instrument": "equipment", "equipment": id}}

func alert_conditions() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for unit in _equipment:
		var id: String = unit.id
		var current: bool = unit.power_state == "POWERED" and (unit.tests_current or unit.operation_state == "INITIALIZING")
		for test in unit.tests:
			var key := id + "/POST/" + String(test.id)
			if _post_alerts.has(key):
				var record: Dictionary = _post_alerts[key].duplicate(true)
				record.observation = Alerts.Observation.CONFIRMED if current and test.result == "FAIL" else Alerts.Observation.STALE
				result.append(record)
	return result

# The installed test definitions remain static. Save observed results and
# hidden component condition independently: a fault need not yet be detected.
const SAVE_FIELDS := ["power_requested", "delivered_kw", "power_state", "powered_seconds",
	"last_interval_kw", "last_interval_powered", "run_requested", "auto_restart",
	"operation_state", "test_index", "test_elapsed", "sequence_elapsed", "tests_current", "drive_firmware_package"]

func export_state() -> Dictionary:
	var units := {}
	for unit in _equipment:
		var record := {}
		for field in SAVE_FIELDS:
			record[field] = unit[field]
		var results := {}
		for test in unit.tests:
			results[test.id] = test.result
		record["results"] = results
		record["component_health"] = unit.component_health.duplicate(true)
		units[unit.id] = record
	return {"units": units, "post_alerts": _post_alerts.duplicate(true)}

func restore_state(snapshot: Dictionary, playable_seconds: int) -> bool:
	if playable_seconds < 0 or snapshot.size() != 2 or not snapshot.get("units") is Dictionary or not snapshot.get("post_alerts") is Dictionary:
		return false
	var candidate = get_script().new()
	if not candidate._restore_units(snapshot.units, playable_seconds):
		return false
	# A retained failure may predate an interrupted or restarted POST. Rebuild
	# its fixed caption/route from the installed check, not today's health.
	var evidence: Dictionary = snapshot.post_alerts
	for unit in candidate._equipment:
		for test in unit.tests:
			var key: String = unit.id + "/POST/" + test.id
			if test.result == "FAIL" and not evidence.has(key):
				return false
			if evidence.has(key):
				if test.result == "PASS":
					return false
				var failed: Dictionary = test.duplicate()
				failed.result = "FAIL"
				candidate._record_post_result(unit.id, failed)
	if candidate._post_alerts != evidence:
		return false
	_equipment = candidate._equipment
	_post_alerts = candidate._post_alerts
	return true

func _restore_units(units: Dictionary, playable_seconds: int) -> bool:
	if units.size() != _equipment.size():
		return false
	for unit in _equipment:
		var record: Variant = units.get(unit.id)
		if not record is Dictionary or record.size() != SAVE_FIELDS.size() + 2:
			return false
		for field in SAVE_FIELDS:
			if not record.has(field) or typeof(record[field]) != typeof(unit[field]):
				return false
			if record[field] is float and not is_finite(record[field]):
				return false
			unit[field] = record[field]
		var results: Variant = record.get("results")
		var health: Variant = record.get("component_health")
		if not results is Dictionary or not health is Dictionary or results.size() != unit.tests.size() or health.size() != unit.tests.size():
			return false
		for test in unit.tests:
			var result: Variant = results.get(test.id)
			if not result is String or result not in ["PASS", "FAIL", "RUNNING", "PENDING", "INTERRUPTED", "NOT RUN"] or not health.get(test.id) is bool:
				return false
			test.result = result
			unit.component_health[test.id] = health[test.id]
		if not _valid_saved_unit(unit, playable_seconds):
			return false
	return true

func _valid_saved_unit(unit: Dictionary, playable_seconds: int) -> bool:
	if not unit.drive_firmware_package.is_empty() and (unit.kind != "satellite" or unit.drive_firmware_package != DRIVE_FIRMWARE_PACKAGE):
		return false
	if unit.delivered_kw < 0.0 or unit.delivered_kw > unit.rated_kw + EPS or unit.last_interval_kw < 0.0 or unit.last_interval_kw > unit.rated_kw + EPS:
		return false
	if unit.powered_seconds < 0 or unit.powered_seconds > playable_seconds:
		return false
	if unit.last_interval_powered and (unit.last_interval_kw + EPS < unit.rated_kw or unit.powered_seconds == 0):
		return false
	if unit.run_requested and not unit.power_requested:
		return false
	var expected_power := "OFF" if not unit.power_requested else ("POWERED" if _is_powered(unit, unit.delivered_kw) else "UNPOWERED")
	if unit.power_state != expected_power:
		return false
	if expected_power != "POWERED":
		if unit.operation_state != expected_power or unit.tests_current:
			return false
	elif not unit.run_requested:
		if unit.operation_state != "NEED START" or unit.tests_current:
			return false
	elif unit.operation_state not in ["INITIALIZING", "READY", "DEGRADED", "FAULT"]:
		return false
	if unit.test_index < 0 or unit.test_index > unit.tests.size() or unit.test_elapsed < 0:
		return false
	var completed_seconds := 0
	var critical_failure := false
	var any_failure := false
	for i in range(unit.tests.size()):
		var test: Dictionary = unit.tests[i]
		if i < unit.test_index:
			if test.result not in ["PASS", "FAIL"] or critical_failure:
				return false
			completed_seconds += int(test.seconds)
			if test.result == "FAIL":
				any_failure = true
				critical_failure = test.critical
		elif i == unit.test_index and test.result in ["RUNNING", "INTERRUPTED"]:
			if unit.test_elapsed >= test.seconds or critical_failure:
				return false
		elif test.result not in ["PENDING", "NOT RUN"]:
			return false
	if unit.sequence_elapsed != completed_seconds + unit.test_elapsed or unit.sequence_elapsed > unit.sequence_total:
		return false
	if unit.test_index == unit.tests.size() and unit.test_elapsed != 0:
		return false
	if unit.operation_state == "INITIALIZING":
		if unit.tests_current or unit.test_index >= unit.tests.size() or critical_failure or unit.tests[unit.test_index].result != "RUNNING":
			return false
		for i in range(unit.test_index + 1, unit.tests.size()):
			if unit.tests[i].result != "PENDING":
				return false
	else:
		# A stopped/shed incomplete POST retains its interrupted check.
		# A critical failure instead ends at the next NOT RUN check.
		if unit.test_index < unit.tests.size():
			var interrupted := not critical_failure
			if unit.tests[unit.test_index].result != ("INTERRUPTED" if interrupted else "NOT RUN"):
				return false
			if not interrupted and unit.test_elapsed != 0:
				return false
			for i in range(unit.test_index + 1, unit.tests.size()):
				if unit.tests[i].result != "NOT RUN":
					return false
		if unit.operation_state in ["READY", "DEGRADED", "FAULT"]:
			if not unit.tests_current or unit.test_elapsed != 0:
				return false
			if unit.operation_state == "FAULT":
				if not critical_failure:
					return false
			elif unit.test_index != unit.tests.size() or critical_failure or (unit.operation_state == "DEGRADED") != any_failure:
				return false
	return true
