extends RefCounted
## Authoritative electrical equipment, command boundary and power/energy balance.
## A solve forecasts the next one-second interval without spending resources.
## A step integrates that solution, then refreshes readings for the next interval.
const Config = preload("res://simulation/electrical/electrical_config.gd")
const Network = preload("res://simulation/electrical/electrical_network.gd")
const Contact = preload("res://simulation/electrical/switchgear_contact.gd")
const EPS := 0.0000001
const Profiler = preload("res://simulation/debug/simulation_profiler.gd")
var profiler: Profiler
# Test/benchmark-only reference override. Never persisted or a player command.
var force_full_solve_for_test := false
# Runtime-only observation stamp: accepted mutations, every elapsed step
# (including reuse) and successful restore advance it.
var _observation_revision := 0

func observation_revision() -> int:
	return _observation_revision

var _network := Network.new()
# Actual contact positions remain in the electrical network/equipment records.
# Command and latent weld state are private to the electrical owner.
var _contacts: Dictionary = {}
# Direct references to installed physical records; never a second position.
var _contact_records: Dictionary = {}
var _contact_by_parent: Dictionary = {}
# A physical repair can change topology after the elapsed interval. Batch
# its forecast with the station's next demand reconciliation, not mid-work.
var _topology_reconcile_pending := false
const TIE_SERVICE_TARGET := "BT-01"
const PV01_CONTACT_TARGET := "PV-01/DC-ISOLATOR"
# Stable order preserves the two previously commissioned identities.
const INSTALLED_CONTACT_TARGETS := [
	TIE_SERVICE_TARGET, PV01_CONTACT_TARGET,
	"GT-01/OUTPUT-CONTACT", "GT-02/OUTPUT-CONTACT", "GT-03/OUTPUT-CONTACT", "DG-01/OUTPUT-CONTACT",
	"FDR-01/ISOLATOR", "FDR-02/ISOLATOR", "FDR-03/ISOLATOR", "FDR-04/ISOLATOR",
	"BAT-A/AC-ISOLATOR", "BAT-B/AC-ISOLATOR",
	"PV-02/DC-ISOLATOR", "PV-03/DC-ISOLATOR",
]
# All physical contacts now participate in real shared servicing.
# The additional debug actions remain gated until instrument commissioning.
const CONTACT_TARGETS := INSTALLED_CONTACT_TARGETS
const DEBUG_CONTACT_TARGETS := [TIE_SERVICE_TARGET, PV01_CONTACT_TARGET]
const TIE_REPAIR_CATEGORY := "ELECTRICAL"
const TIE_REPAIR_UNITS := 5 # Provisional contact-assembly replacement cost.
const TIE_RECOVERED_UNITS := 5 # Damaged electrical units from the removed assembly.
const TIE_WELD_FINDING := "CONTACT WELDED CLOSED"
const TIE_CLEAR_FINDING := "NO WELD DETECTED"
# Received evidence is historical and never derived from latent condition.
var _contact_evidence: Dictionary = {}
var _generators: Array[Dictionary] = []
var _panels: Array[Dictionary] = []
var _banks: Array[Dictionary] = []
var _feeders: Array[Dictionary] = []
var _consumers: Array[Dictionary] = []
# Index the same authoritative records, not a second registry or forecast.
# Only registration and validated restore replace registry membership.
var _consumer_by_id: Dictionary = {}
var force_linear_consumer_lookup_for_test := false
var _buses: Dictionary = {}
var _geo_factor := 1.0
var _solar_factor := Config.INITIAL_SOLAR_FACTOR
var _solar_target := "BAT-A"
var _fuel_l := Config.FUEL_CAPACITY_L
var _last_interval: Dictionary = {}
var _source_order: Array = Config.DEFAULT_SOURCE_ORDER.duplicate()
var _local_aux: Array[Dictionary] = []
# Independent inverter ports share one store and one aggregate output ceiling.
var _aux := {"id": "AUX-01", "stored_kwh": Config.AUX_KWH,
	"capacity_kwh": Config.AUX_KWH, "max_output_kw": Config.AUX_OUTPUT_KW,
	"max_charge_kw": Config.AUX_CHARGE_KW, "efficiency": Config.AUX_EFFICIENCY,
	"mode": "AUTO", "outputs": {"A": true, "B": true}, "charge_feed": "A",
	"auto_seconds": Config.AUX_AUTO_SECONDS, "remaining_seconds": 0,
	"episode": false, "normal_deficit_kw": 0.0,
	"output_kw": {"A": 0.0, "B": 0.0}, "charge_kw": 0.0, "recovery_kw": 0.0}

func _init() -> void:
	for spec in Config.LOCAL_AUX_SPECS:
		var local: Dictionary = spec.duplicate(true)
		local.merge({"stored_kwh": local.capacity_kwh, "efficiency": Config.AUX_EFFICIENCY,
			"ac_charge_kw": 0.0, "ac_inputs": {"A": 0.0, "B": 0.0},
			"dc_charge_kw": 0.0, "load_kw": 0.0, "requested_kw": 0.0, "charge_reason": ""})
		_local_aux.append(local)
	for index in range(3):
		_generators.append(_generator("GT-%02d" % (index + 1), "geothermal", "A", Config.GEO_KW, index < 2))
		_panels.append({"id": "PV-%02d" % (index + 1), "rated_kw": Config.PV_KW,
			"health": 1.0, "connected": true, "available_kw": 0.0, "output_kw": 0.0})
	_generators.append(_generator("DG-01", "diesel", "B", Config.DIESEL_KW, false))
	_banks.append(_battery("BAT-A", "A", Config.INITIAL_PRIMARY_KWH, true))
	_banks.append(_battery("BAT-B", "B", Config.INITIAL_BACKUP_KWH, false))
	for i in range(4):
		_feeders.append({"id": "FDR-%02d" % (i + 1), "bus": "A" if i % 2 == 0 else "B",
			"connected": true, "capacity_kw": Config.FEEDER_KW, "priority": i + 1,
			"demand_kw": 0.0, "served_kw": 0.0, "unserved_kw": 0.0})
	_install_contacts()
	var residual := _consumer("RESIDUAL", "FDR-01", Config.INITIAL_RESIDUAL_KW, 0.0, 1, true)
	_consumers.append(residual)
	_consumer_by_id["RESIDUAL"] = residual
	_solve()

# Compose once from the installed identity catalogue and authoritative
# equipment records. Restoring detached records mutates these same objects.
func _install_contacts() -> void:
	_contacts[TIE_SERVICE_TARGET] = Contact.new(_network.tie_closed)
	for target in CONTACT_TARGETS:
		_contact_evidence[target] = {"last": {}, "outcomes": {}}
	for target in INSTALLED_CONTACT_TARGETS:
		if target == TIE_SERVICE_TARGET:
			continue
		var parent: String = target.get_slice("/", 0)
		var record: Dictionary = {}
		for records in [_generators, _panels, _banks, _feeders]:
			record = _find(records, parent)
			if not record.is_empty():
				break
		assert(not record.is_empty() and not _contact_by_parent.has(parent), "Invalid installed contact identity")
		_contact_records[target] = record
		_contact_by_parent[parent] = target
		_contacts[target] = Contact.new(record.connected)

func contact_target_for_parent(parent: String) -> String:
	return TIE_SERVICE_TARGET if parent == TIE_SERVICE_TARGET else _contact_by_parent.get(parent, "")

func _generator(id: String, kind: String, bus: String, rated_kw: float, running: bool) -> Dictionary:
	return {"id": id, "kind": kind, "bus": bus, "rated_kw": rated_kw,
		"running": running, "connected": running, "health": 1.0, "output_limit_kw": rated_kw,
		"available_kw": 0.0, "output_kw": 0.0, "startup_remaining": 0, "startup_result": ""}

func _battery(id: String, bus: String, stored: float, connected: bool) -> Dictionary:
	return {"id": id, "bus": bus, "connected": connected, "stored_kwh": stored,
		"capacity_kwh": Config.BATTERY_KWH, "max_charge_kw": Config.BATTERY_CHARGE_KW,
		"max_discharge_kw": Config.BATTERY_DISCHARGE_KW, "efficiency": Config.BATTERY_EFFICIENCY,
		"charge_limit_kw": Config.BATTERY_CHARGE_KW, "discharge_limit_kw": Config.BATTERY_DISCHARGE_KW,
		"reserve_pct": 0.0, "target_pct": 100.0, "geo_charge": true, "diesel_charge": false,
		"ac_charge_kw": 0.0, "solar_charge_kw": 0.0, "discharge_kw": 0.0}

func _find(records: Array[Dictionary], id: String) -> Dictionary:
	for record in records:
		if record.id == id:
			return record
	return {}

func _find_consumer(id: String) -> Dictionary:
	if force_linear_consumer_lookup_for_test:
		return _find(_consumers, id)
	return _consumer_by_id.get(id, {})

func _rebuild_consumer_index() -> void:
	_consumer_by_id.clear()
	for record in _consumers:
		_consumer_by_id[record.id] = record

# Commands return acceptance; rejected requests leave the model unchanged.
# Events/condition inputs use the same authoritative boundary.
func _startup_supply(unit: Dictionary) -> Dictionary:
	return _find(_local_aux, "AUX-GEO" if unit.kind == "geothermal" else "AUX-DG")

func _startup_kw(unit: Dictionary) -> float:
	return Config.GEO_START_KW if unit.kind == "geothermal" else Config.DIESEL_START_KW

func _startup_seconds(unit: Dictionary) -> int:
	return Config.GEO_START_SECONDS if unit.kind == "geothermal" else Config.DIESEL_START_SECONDS

func _can_run(unit: Dictionary) -> bool:
	return unit.health > 0.0 and (unit.kind != "geothermal" or _geo_factor > 0.0) and (unit.kind != "diesel" or _fuel_l > EPS)

func set_generator_running(id: String, running: bool) -> bool:
	var unit := _find(_generators, id)
	if unit.is_empty():
		return false
	if running:
		if not _can_run(unit) or unit.running or unit.startup_remaining > 0:
			return false
		var local := _startup_supply(unit)
		var required: float = _startup_kw(unit) * _startup_seconds(unit) * _hours() / local.efficiency
		if local.stored_kwh + EPS < required or _startup_kw(unit) > local.max_output_kw:
			return false
		for other in _generators:
			if other.kind == unit.kind and other.startup_remaining > 0:
				return false
		unit.startup_remaining = _startup_seconds(unit)
		unit.startup_result = "IN PROGRESS"
	else:
		if unit.startup_remaining > 0:
			unit.startup_result = "CANCELLED"
		unit.startup_remaining = 0
		unit.running = false
	_solve()
	return true

# Scenario/test input, never an operator command. Existing running machinery
# can be installed in a fixture without replaying its pre-scenario startup.
func set_generator_running_for_scenario(id: String, running: bool) -> bool:
	var unit := _find(_generators, id)
	if unit.is_empty() or (running and not _can_run(unit)):
		return false
	unit.running = running
	unit.startup_remaining = 0
	unit.startup_result = ""
	_solve()
	return true

func set_connected(id: String, connected: bool) -> bool:
	var target: String = _contact_by_parent.get(id, "")
	if target.is_empty():
		return false
	var record: Dictionary = _contact_records[target]
	var contact := _contact_for(target)
	record.connected = contact.command(connected, record.connected)
	_solve()
	return true

func set_tie_closed(closed: bool) -> bool:
	# Acceptance means the command was issued, not that the contact moved.
	_network.tie_closed = _contact_for(TIE_SERVICE_TARGET).command(closed, _network.tie_closed)
	_solve()
	return true

func contact_position_mismatch(target: String) -> bool:
	var contact := _contact_for(target)
	return contact != null and contact.mismatch(_contact_actual(target))

func tie_position_mismatch() -> bool:
	return contact_position_mismatch(TIE_SERVICE_TARGET)

# Only installed physical identities resolve; commissioning is a separate
# service/debug boundary, not a second physical registry.
func _contact_for(target: String) -> Contact:
	return _contacts.get(target)

func _contact_actual(target: String) -> bool:
	if target == TIE_SERVICE_TARGET:
		return _network.tie_closed
	return _contact_records[target].connected

# Private model-to-model/fixture query, never exposed by readings.
func contact_fault_occurrence(target: String) -> int:
	var contact := _contact_for(target)
	return contact.occurrence() if contact != null else 0

# Explicit developer/fixture boundary only; no natural fault generation.
func weld_contact_for_scenario(target: String, prepare_closed: bool = false) -> bool:
	var contact := _contact_for(target)
	if contact == null or contact.welded or contact.serial >= Contact.SERIAL_LIMIT:
		return false
	if not _contact_actual(target):
		if not prepare_closed:
			return false
		if target == TIE_SERVICE_TARGET:
			set_tie_closed(true)
		else:
			set_connected(_contact_records[target].id, true)
	return contact.weld(_contact_actual(target))

func weld_tie_for_scenario(prepare_closed: bool = false) -> bool:
	return weld_contact_for_scenario(TIE_SERVICE_TARGET, prepare_closed)

# Acquisition is a physical work callback, not an operator observation.
# Only delivery of this evidence will establish the received finding.
func acquire_service_finding(target: String, _now: int) -> String:
	var contact := _contact_for(target)
	if contact == null:
		return ""
	return TIE_WELD_FINDING if contact.welded else TIE_CLEAR_FINDING

# Physical acquisition captures the occurrence at work time, not when a
# delayed receipt reaches the station. The transport carries it separately
# from the human-readable finding. Zero denotes a clear weld inspection.
func acquire_contact_evidence(target: String, now: int) -> Dictionary:
	var finding := acquire_service_finding(target, now)
	if finding.is_empty():
		return {}
	return {"finding": finding, "occurrence": contact_fault_occurrence(target)}

func valid_contact_evidence(target: String, record: Dictionary) -> bool:
	var contact := _contact_for(target)
	if contact == null or not valid_tie_finding(record.get("finding")) or not record.get("occurrence") is int:
		return false
	var occurrence: int = record.occurrence
	return occurrence >= 0 and occurrence <= contact.serial and ((occurrence > 0) == (record.finding == TIE_WELD_FINDING))

func contact_serial(target: String) -> int:
	var contact := _contact_for(target)
	return contact.serial if contact != null else 0

# This is a classification of received evidence, not live physical truth.
func contact_service_condition(target: String) -> String:
	if target not in CONTACT_TARGETS:
		return "NOT ASSESSED"
	var evidence: Dictionary = _contact_evidence[target]
	var inspection: Dictionary = evidence.last
	var outcome: Dictionary = evidence.outcomes.get("REPAIR", {})
	if not outcome.is_empty() and outcome.success:
		# Routine acquisition follows repair work within a shared interval.
		# A clear finding at the same timestamp therefore verifies the weld.
		if inspection.is_empty() or int(outcome.completed_at) > int(inspection.acquired_at) or (outcome.completed_at == inspection.acquired_at and inspection.finding != TIE_CLEAR_FINDING):
			return "VERIFY AFTER REPAIR"
	if inspection.is_empty():
		return "NOT ASSESSED"
	return "WELD REPORTED" if inspection.finding == TIE_WELD_FINDING else "NO WELD REPORTED"

func tie_service_condition() -> String:
	return contact_service_condition(TIE_SERVICE_TARGET)

# Authorization uses received diagnosis, not hidden fault truth.
# Both commissioned contact replacements provisionally use the same
# single-category field procedure and material/scrap quantity.
func contact_repair_requirement(target: String) -> Dictionary:
	if contact_service_condition(target) != "WELD REPORTED":
		return {}
	var inspection: Dictionary = _contact_evidence[target].last
	return {"category": TIE_REPAIR_CATEGORY, "units": TIE_REPAIR_UNITS, "diagnosis_at": inspection.acquired_at,
		"procedure": "CONTACT_REPLACEMENT", "occurrence": inspection.occurrence}

func tie_repair_requirement() -> Dictionary:
	return contact_repair_requirement(TIE_SERVICE_TARGET)

func service_authorization(kind: String, target: String, _now: int) -> bool:
	if target not in CONTACT_TARGETS:
		return false
	if kind == "INSPECT":
		return true
	return kind == "REPAIR" and contact_service_condition(target) == "WELD REPORTED"

static func valid_tie_finding(finding: Variant) -> bool:
	return finding is String and finding in [TIE_WELD_FINDING, TIE_CLEAR_FINDING]

static func _valid_contact_inspection(record: Variant) -> bool:
	return record is Dictionary and (record.is_empty() or (record.size() == 3 and record.get("acquired_at") is int and record.acquired_at >= 0 and valid_tie_finding(record.get("finding")) and record.get("occurrence") is int and record.occurrence >= 0 and ((record.occurrence > 0) == (record.finding == TIE_WELD_FINDING))))

static func _valid_contact_outcome(report: Variant, kind: String, target: String) -> bool:
	return report is Dictionary and report.size() == 6 and kind in ["INSPECT", "REPAIR"] and report.get("kind") == kind and report.get("target") == target and report.get("order") is int and report.order > 0 and report.get("completed_at") is int and report.completed_at >= 0 and report.get("success") is bool and report.get("drone") is String and not report.drone.is_empty()

func receive_service_inspection(report: Dictionary) -> bool:
	var target: Variant = report.get("target")
	if report.size() != 4 or target not in CONTACT_TARGETS:
		return false
	var record := {"acquired_at": report.get("acquired_at"), "finding": report.get("finding"), "occurrence": report.get("occurrence")}
	if not _valid_contact_inspection(record) or not valid_contact_evidence(target, record):
		return false
	var previous: Dictionary = _contact_evidence[target].last
	if not previous.is_empty() and record.acquired_at <= previous.acquired_at:
		return record == previous
	_contact_evidence[target].last = record
	_observation_revision += 1
	return true

func receive_service_outcome(report: Dictionary) -> bool:
	var kind: String = report.get("kind", "")
	var target: Variant = report.get("target")
	if target not in CONTACT_TARGETS or not _valid_contact_outcome(report, kind, target):
		return false
	var outcomes: Dictionary = _contact_evidence[target].outcomes
	var previous: Dictionary = outcomes.get(kind, {})
	if not previous.is_empty() and report.order <= previous.order:
		return report == previous
	outcomes[kind] = report.duplicate(true)
	_observation_revision += 1
	return true

func service_evidence(target: String) -> Dictionary:
	var evidence: Dictionary = _contact_evidence.get(target, {})
	return evidence.duplicate(true)

# Repair restores the actuator and immediately follows its retained command.
# The station reconciles the changed topology with the next demand vector
# before publication; elapsed-interval allocation remains untouched.
func complete_contact_replacement(target: String, expected_occurrence: int) -> bool:
	var contact := _contact_for(target)
	if contact == null or not contact.clear_weld(expected_occurrence):
		return false
	if _contact_actual(target) != contact.commanded_closed:
		if target == TIE_SERVICE_TARGET:
			_network.tie_closed = contact.commanded_closed
		else:
			_contact_records[target].connected = contact.commanded_closed
		_topology_reconcile_pending = true
	return true

# Controlled physical-intervention fixture, retained for existing model tests.
# Production field work must call complete_contact_replacement with the
# occurrence bound to its received diagnosis and authorized job.
func complete_service_repair(target: String, _now: int) -> bool:
	return target == TIE_SERVICE_TARGET and complete_contact_replacement(target, contact_fault_occurrence(target))

# Feeder assignment represents an installed A/B transfer connection, not arbitrary wiring.
# Transfer only while disconnected; the caller must explicitly reconnect.
func set_feeder_bus(id: String, bus: String) -> bool:
	var feeder := _find(_feeders, id)
	if feeder.is_empty() or bus not in Network.BUSES or feeder.connected:
		return false
	feeder.bus = bus
	_solve()
	return true

func _consumer(id: String, feeder: String, requested: float, minimum: float, priority: int, residual: bool = false, description: String = "") -> Dictionary:
	return {"id": id, "description": description if not description.is_empty() else ("UNMODELED STATION LOAD" if residual else id), "feeder_id": feeder, "requested_kw": requested, "minimum_kw": minimum,
		"priority": priority, "delivered_kw": 0.0, "unserved_kw": requested,
		"supply_status": "OFF", "residual": residual}

func _valid_request(requested: float, minimum: float) -> bool:
	return is_finite(requested) and is_finite(minimum) and requested >= 0.0 and minimum >= 0.0 and minimum <= requested

# Model-only registration. When replacing previously budgeted consumption,
# transfer its nominal share out of RESIDUAL atomically (not a second load).
# A genuinely new/additional consumer may use zero replacement.
func register_consumer(id: String, feeder: String, requested: float, minimum: float = 0.0,
		priority: int = 1, replace_residual_kw: float = 0.0, description: String = "") -> bool:
	var residual := _find_consumer("RESIDUAL")
	if id.strip_edges().is_empty() or id != id.strip_edges() or not _find_consumer(id).is_empty():
		return false
	if _find(_feeders, feeder).is_empty() or not _valid_request(requested, minimum) or priority < 1:
		return false
	if not is_finite(replace_residual_kw) or replace_residual_kw < 0.0 or replace_residual_kw > residual.requested_kw:
		return false
	residual.requested_kw -= replace_residual_kw
	var record := _consumer(id, feeder, requested, minimum, priority, false, description)
	_consumers.append(record)
	_consumer_by_id[id] = record
	_solve()
	return true

func set_consumer_request(id: String, requested: float, minimum: float = 0.0) -> bool:
	return set_consumer_requests([{"id": id, "requested_kw": requested, "minimum_kw": minimum}])

# Stage the entire demand update before the solver observes any change.
func set_consumer_requests(requests: Array) -> bool:
	var seen := {}
	var changes: Array[Dictionary] = []
	for request in requests:
		if not request is Dictionary:
			return false
		var id: Variant = request.get("id")
		var requested: Variant = request.get("requested_kw")
		var minimum: Variant = request.get("minimum_kw")
		if not id is String or seen.has(id):
			return false
		if typeof(requested) not in [TYPE_INT, TYPE_FLOAT] or typeof(minimum) not in [TYPE_INT, TYPE_FLOAT]:
			return false
		var requested_kw := float(requested)
		var minimum_kw := float(minimum)
		var consumer := _find_consumer(id)
		if consumer.is_empty() or not _valid_request(requested_kw, minimum_kw):
			return false
		# Residual is a proportional unmodeled scenario budget.
		if consumer.residual and minimum_kw != 0.0:
			return false
		seen[id] = true
		if consumer.requested_kw != requested_kw or consumer.minimum_kw != minimum_kw:
			changes.append({"consumer": consumer, "requested_kw": requested_kw, "minimum_kw": minimum_kw})
	for change in changes:
		change.consumer.requested_kw = change.requested_kw
		change.consumer.minimum_kw = change.minimum_kw
	if not changes.is_empty() or _topology_reconcile_pending:
		_solve()
	return true

func consumer_reading(id: String) -> Dictionary:
	return _find_consumer(id).duplicate(true)

# Scalar model-to-model query for installed consumers. Unlike the public
# detached record this does not copy unrelated configuration or readings.
# Unknown IDs are a wiring/programming error, not a valid zero allocation.
func consumer_delivered_kw(id: String) -> float:
	var consumer := _find_consumer(id)
	assert(not consumer.is_empty(), "Unknown installed electrical consumer: " + id)
	return consumer.delivered_kw

# Demand actually submitted to the current solved electrical boundary.
func consumer_requested_kw(id: String) -> float:
	var consumer := _find_consumer(id)
	assert(not consumer.is_empty(), "Unknown installed electrical consumer: " + id)
	return consumer.requested_kw

# Operator configuration; an installed selector moves exactly one consumer
# atomically (break-before-make, no modeled transient or dual bus path).
func assign_consumer(id: String, feeder: String) -> bool:
	var consumer := _find_consumer(id)
	if consumer.is_empty() or _find(_feeders, feeder).is_empty():
		return false
	consumer.feeder_id = feeder
	_solve()
	return true

func set_feeder_priority(id: String, priority: int) -> bool:
	var feeder := _find(_feeders, id)
	if feeder.is_empty() or priority < 1:
		return false
	feeder.priority = priority
	_solve()
	return true

func set_consumer_priority(id: String, priority: int) -> bool:
	var consumer := _find_consumer(id)
	if consumer.is_empty() or priority < 1:
		return false
	consumer.priority = priority
	_solve()
	return true

func set_solar_target(id: String) -> bool:
	if id != "" and _find(_banks, id).is_empty() and _find(_local_aux, id).is_empty():
		return false
	for local in _local_aux:
		if local.route == "PV" and local.id != id:
			local.route = "OFF"
		if local.id == id:
			local.route = "PV"
	_solar_target = id
	_solve()
	return true

func set_solar_factor(factor: float) -> bool:
	if not _valid_factor(factor):
		return false
	_solar_factor = factor
	_solve()
	return true

func set_geothermal_factor(factor: float) -> bool:
	if not _valid_factor(factor):
		return false
	_geo_factor = factor
	_solve()
	return true

func set_equipment_health(id: String, factor: float) -> bool:
	if not _valid_factor(factor):
		return false
	for records in [_generators, _panels]:
		var record := _find(records, id)
		if not record.is_empty():
			record.health = factor
			if factor == 0.0 and record.has("running"):
				record.running = false
			_solve()
			return true
	return false

func _valid_factor(value: float) -> bool:
	return is_finite(value) and value >= 0.0 and value <= 1.0

# Resource inputs for scenario setup or future explicit refueling/maintenance.
func set_fuel_l(liters: float) -> bool:
	if not is_finite(liters) or liters < 0.0 or liters > Config.FUEL_CAPACITY_L:
		return false
	_fuel_l = liters
	if _fuel_l <= EPS:
		_fuel_l = 0.0
		var diesel := _find(_generators, "DG-01")
		diesel.running = false
	_solve()
	return true

func set_battery_energy(id: String, kwh: float) -> bool:
	var bank := _find(_banks, id)
	if bank.is_empty() or not is_finite(kwh) or kwh < 0.0 or kwh > bank.capacity_kwh:
		return false
	bank.stored_kwh = kwh
	_solve()
	return true

# Policy changes are atomic forecasts; they do not spend energy.
func set_source_order(order: Array) -> bool:
	if order.size() != Config.DEFAULT_SOURCE_ORDER.size():
		return false
	for id in Config.DEFAULT_SOURCE_ORDER:
		if order.count(id) != 1:
			return false
	_source_order = order.duplicate()
	_solve()
	return true

func reorder_source(id: String, anchor: String) -> bool:
	var order := _source_order.duplicate()
	var source := order.find(id)
	var destination := order.find(anchor)
	if source < 0 or destination < 0 or source == destination:
		return false
	order.remove_at(source)
	order.insert(destination, id)
	return set_source_order(order)

func move_source(id: String, direction: int) -> bool:
	var index := _source_order.find(id)
	var next := index + direction
	if index < 0 or (direction != -1 and direction != 1) or next < 0 or next >= _source_order.size():
		return false
	var order := _source_order.duplicate()
	order[index] = order[next]
	order[next] = id
	return set_source_order(order)

func set_power_setting(id: String, setting: String, value: Variant) -> bool:
	var bank := _find(_banks, id)
	if setting in ["geo_charge", "diesel_charge"]:
		if bank.is_empty() or not value is bool:
			return false
		bank[setting] = value
		_solve()
		return true
	if not (value is float or value is int) or not is_finite(float(value)):
		return false
	var number := float(value)
	if number < 0.0:
		return false
	if setting == "output_limit_kw":
		var unit := _find(_generators, id)
		if unit.is_empty() or number > unit.rated_kw:
			return false
		unit[setting] = number
	elif not bank.is_empty():
		match setting:
			"charge_limit_kw":
				if number > bank.max_charge_kw:
					return false
			"discharge_limit_kw":
				if number > bank.max_discharge_kw:
					return false
			"reserve_pct":
				if number > bank.target_pct:
					return false
			"target_pct":
				if number < bank.reserve_pct or number > 100.0:
					return false
			_:
				return false
		bank[setting] = number
	else:
		return false
	_solve()
	return true

# Installed controls; isolation inhibits both charging and discharge but
# retains configuration. A new AUTO window requires normal service recovery.
func set_auxiliary_setting(setting: String, value: Variant) -> bool:
	match setting:
		"aux_mode":
			if not value is String or value not in ["AUTO", "MANUAL", "STANDBY", "ISOLATED"]:
				return false
			if _aux.mode != value:
				_aux.remaining_seconds = 0
			_aux.mode = value
		"aux_output_a", "aux_output_b":
			if not value is bool:
				return false
			_aux.outputs["A" if setting == "aux_output_a" else "B"] = value
		"aux_charge_feed":
			if not value is String or value not in ["A", "B", "OFF"]:
				return false
			_aux.charge_feed = value
		"aux_auto_seconds":
			if not value is int or value < 1 or value > Config.AUX_MAX_AUTO_SECONDS:
				return false
			_aux.auto_seconds = value
			# Never extend the already active interruption by editing the preset.
			_aux.remaining_seconds = mini(_aux.remaining_seconds, value)
		_:
			return false
	_solve()
	return true

func set_auxiliary_energy(kwh: float) -> bool:
	if not is_finite(kwh) or kwh < 0.0 or kwh > _aux.capacity_kwh:
		return false
	_aux.stored_kwh = kwh
	_solve()
	return true

func _aux_capacity() -> float:
	if _aux.mode != "MANUAL" and not (_aux.mode == "AUTO" and _aux.remaining_seconds > 0):
		return 0.0
	if not (_aux.outputs.A or _aux.outputs.B):
		return 0.0
	return minf(_aux.max_output_kw, _aux.stored_kwh * _aux.efficiency / _hours())

func _aux_storage_power() -> float:
	return _aux.charge_kw * _aux.efficiency - (_aux.output_kw.A + _aux.output_kw.B + _aux.recovery_kw) / _aux.efficiency

func _refresh_aux_episode() -> void:
	# This is the forecast WITHOUT the buffer, not the buffered service state.
	# A disconnected feeder is not an interruption the buffer can bridge.
	var deficit := 0.0
	for feeder in _feeders:
		if feeder.connected:
			deficit += float(feeder.unserved_kw)
	_aux.normal_deficit_kw = deficit
	if deficit <= EPS:
		_aux.episode = false
		_aux.remaining_seconds = 0
	elif not _aux.episode:
		_aux.episode = true
		if _aux.mode == "AUTO":
			_aux.remaining_seconds = _aux.auto_seconds

func set_local_aux_route(id: String, route: String) -> bool:
	var local := _find(_local_aux, id)
	if local.is_empty() or (route not in Config.LOCAL_AUX_ROUTES and not (id == "AUX-CTRL" and route == Config.CTRL_ROUTE)):
		return false
	if route == "PV":
		return set_solar_target(id)
	if _solar_target == id:
		_solar_target = ""
	local.route = route
	_solve()
	return true

# Scenario/maintenance input; never exposed as a player energy-setting command.
func set_local_aux_energy(id: String, kwh: float) -> bool:
	var local := _find(_local_aux, id)
	if local.is_empty() or not is_finite(kwh) or kwh < 0.0 or kwh > local.capacity_kwh:
		return false
	local.stored_kwh = kwh
	_solve()
	return true

func _local_storage_power(local: Dictionary) -> float:
	return (local.ac_charge_kw + local.dc_charge_kw) * local.efficiency - local.load_kw / local.efficiency

func _local_charge_ceiling(local: Dictionary, load_kw: float) -> float:
	# A local UPS may accept input while feeding its own dedicated load.
	var room: float = (local.capacity_kwh - local.stored_kwh) / _hours() + load_kw / local.efficiency
	return minf(local.max_charge_kw, room / local.efficiency)

func _local_charge_room(local: Dictionary) -> float:
	return maxf(0.0, _local_charge_ceiling(local, local.load_kw) - local.ac_charge_kw - local.dc_charge_kw)

func _prepare_local_aux() -> void:
	for local in _local_aux:
		local.ac_charge_kw = 0.0
		local.ac_inputs = {"A": 0.0, "B": 0.0}
		local.dc_charge_kw = 0.0
		local.charge_reason = ""
		local.load_kw = 0.0
		local.requested_kw = 0.0
	var ctrl := _find(_local_aux, "AUX-CTRL")
	ctrl.requested_kw = Config.CTRL_LOAD_KW
	ctrl.load_kw = minf(Config.CTRL_LOAD_KW, ctrl.stored_kwh * ctrl.efficiency / _hours())
	for unit in _generators:
		if unit.startup_remaining <= 0:
			continue
		var local := _startup_supply(unit)
		var kw := _startup_kw(unit)
		if not _can_run(unit) or local.stored_kwh * local.efficiency / _hours() + EPS < kw:
			unit.startup_remaining = 0
			unit.startup_result = "ABORTED / INTERLOCK"
			continue
		local.requested_kw += kw
		local.load_kw += kw

# Recovery loads use the same two-bus feasibility envelope as feeders.
# Separate isolated AC inputs do not create an additional bus tie.
func _add_local_ac(local: Dictionary, bus: String, kw: float) -> void:
	local.ac_inputs[bus] += kw
	local.ac_charge_kw += kw

func _recovery_input(local: Dictionary, bus: String, limit: float, capacity: Dictionary, served: Dictionary, aux_capacity: float, tie_limit: float) -> void:
	var room := maxf(0.0, minf(capacity[bus] + (aux_capacity if _aux.outputs[bus] else 0.0) + tie_limit - served[bus],
		capacity.A + capacity.B + aux_capacity - served.A - served.B))
	var kw := minf(limit, minf(room, _local_charge_room(local)))
	_add_local_ac(local, bus, kw)
	served[bus] += kw

func _allocate_recovery(aux_capacity: float) -> void:
	# Recovery is allocated after facility service, with CTRL first among
	# these recovery loads. Main storage and active AUX-01 may contribute.
	var capacity := _source_capacity()
	var served := {"A": 0.0, "B": 0.0}
	for feeder in _feeders:
		served[feeder.bus] += feeder.served_kw
	var tie_limit: float = _network.tie_capacity_kw if _network.tie_closed else 0.0
	for local in _local_aux:
		if local.route == Config.CTRL_ROUTE:
			# Aim for equal input contributions when feasible, then use
			# either live path for the remainder. One shared charge limit.
			var half := _local_charge_room(local) * 0.5
			for bus in Network.BUSES:
				_recovery_input(local, bus, half, capacity, served, aux_capacity, tie_limit)
			for bus in Network.BUSES:
				_recovery_input(local, bus, _local_charge_room(local), capacity, served, aux_capacity, tie_limit)
		elif local.route in ["REC-A", "REC-B"]:
			_recovery_input(local, local.route.right(1), _local_charge_room(local), capacity, served, aux_capacity, tie_limit)
		else:
			continue
		local.charge_reason = "AC CAPACITY" if _local_charge_room(local) > EPS else "INPUT SATISFIED"

func _charge_local_aux() -> void:
	for local in _local_aux:
		if local.route in ["AUTO-A", "AUTO-B"]:
			var bus: String = local.route.right(1)
			if _local_charge_room(local) <= EPS:
				local.charge_reason = "INPUT SATISFIED"
				continue
			if _island_exporting(bus):
				local.charge_reason = "STORAGE EXPORT"
				continue
			for kind in ["geothermal", "diesel"]:
				for source in [bus, "B" if bus == "A" else "A"]:
					_add_local_ac(local, bus, _dispatch_group(kind, source, bus, _local_charge_room(local)))
			local.charge_reason = "NO SURPLUS" if _local_charge_room(local) > EPS else "INPUT SATISFIED"
		elif local.route == "AUX-01" and _aux.mode == "MANUAL":
			# Dedicated isolated recovery converter shares the station buffer's
			# output ceiling and stored energy, even with AC ports open.
			var available := minf(_aux.max_output_kw, _aux.stored_kwh * _aux.efficiency / _hours())
			var room := maxf(0.0, available - _aux.output_kw.A - _aux.output_kw.B - _aux.recovery_kw)
			local.dc_charge_kw = minf(room, _local_charge_room(local))
			_aux.recovery_kw += local.dc_charge_kw
			local.charge_reason = "BUFFER CAPACITY" if _local_charge_room(local) > EPS else "INPUT SATISFIED"
		elif local.route == "AUX-01":
			local.charge_reason = "BUFFER NOT MANUAL"
		elif local.route == "PV":
			local.charge_reason = "PV CAPACITY" if _local_charge_room(local) > EPS else "INPUT SATISFIED"
		elif local.route == "OFF":
			local.charge_reason = "ROUTE OFF"

func _local_ac_charge(bus: String) -> float:
	var total := 0.0
	for local in _local_aux:
		total += float(local.ac_inputs[bus])
	return total

func _reserve_energy(bank: Dictionary) -> float:
	return bank.capacity_kwh * bank.reserve_pct / 100.0

func _target_energy(bank: Dictionary) -> float:
	return bank.capacity_kwh * bank.target_pct / 100.0

func _hours() -> float:
	return Config.STEP_SECONDS / 3600.0

func _available_generator(unit: Dictionary) -> float:
	if not unit.running:
		return 0.0
	var capacity: float = unit.rated_kw * unit.health
	if unit.kind == "geothermal":
		return minf(capacity * _geo_factor, unit.output_limit_kw)
	# Reserve idle burn first; bound electrical output by remaining interval fuel.
	var fuel_rate := _fuel_l / _hours()
	return minf(minf(capacity, unit.output_limit_kw), maxf(0.0, (fuel_rate - Config.DIESEL_IDLE_L_PER_H) / Config.DIESEL_L_PER_KWH))

func _bank_charge_ceiling(bank: Dictionary) -> float:
	var energy_limit: float = maxf(0.0, _target_energy(bank) - bank.stored_kwh) / (bank.efficiency * _hours())
	return minf(bank.charge_limit_kw, energy_limit)

func _charge_headroom(bank: Dictionary) -> float:
	if bank.discharge_kw > 0.0:
		return 0.0
	return maxf(0.0, _bank_charge_ceiling(bank) - bank.ac_charge_kw - bank.solar_charge_kw)

func _bank_solar_ceiling(bank: Dictionary) -> float:
	var dc_room: float = maxf(0.0, _target_energy(bank) - bank.stored_kwh) / _hours() + bank.discharge_kw / bank.efficiency
	return minf(_solar_input_capacity(bank), maxf(0.0, dc_room / bank.efficiency))

# The selected DC controller feeds the bank-side DC link independently of
# the AC inverter. Input conversion and inverter output conversion both lose
# energy. PV can support AC output even if stored energy is exhausted.
func _solar_input_capacity(bank: Dictionary) -> float:
	if bank.id != _solar_target:
		return 0.0
	var available := 0.0
	for panel in _panels:
		available += panel.available_kw
	return minf(bank.charge_limit_kw, available)

func _discharge_capacity(bank: Dictionary) -> float:
	if not bank.connected:
		return 0.0
	var usable := maxf(0.0, bank.stored_kwh - _reserve_energy(bank))
	var dc_supply: float = usable / _hours() + _solar_input_capacity(bank) * bank.efficiency
	return minf(bank.discharge_limit_kw, dc_supply * bank.efficiency)

func _storage_power(bank: Dictionary) -> float:
	# Positive is actual cell energy gain; negative is depletion. AC input
	# and output cannot coexist, but independent DC input can offset output.
	return (bank.ac_charge_kw + bank.solar_charge_kw) * bank.efficiency - bank.discharge_kw / bank.efficiency

func _solve() -> void:
	_topology_reconcile_pending = false
	if profiler != null:
		profiler.begin_scope("electrical.solve")
	_network.reset_flow()
	for unit in _generators:
		unit.available_kw = _available_generator(unit)
		unit.output_kw = 0.0
	for panel in _panels:
		panel.available_kw = panel.rated_kw * panel.health * _solar_factor if panel.connected else 0.0
		panel.output_kw = 0.0
	for bank in _banks:
		bank.ac_charge_kw = 0.0
		bank.solar_charge_kw = 0.0
		bank.discharge_kw = 0.0
	_aux.output_kw = {"A": 0.0, "B": 0.0}
	_aux.charge_kw = 0.0
	_aux.recovery_kw = 0.0
	_prepare_local_aux()
	# First solve normal service to identify an interruption without feedback
	# from AUX itself. Reallocate from scratch if the buffer is available.
	_allocate_consumers()
	_refresh_aux_episode()
	var aux_capacity := _aux_capacity()
	if aux_capacity > EPS:
		_allocate_consumers(aux_capacity)
	_allocate_recovery(aux_capacity)
	_dispatch_allocated_demand(aux_capacity)
	_charge_from_solar()
	_charge_local_aux()
	_charge_auxiliary()
	_charge_from_ac("geothermal")
	_charge_from_ac("diesel")
	_update_buses()
	_observation_revision += 1
	if profiler != null:
		profiler.end_scope()

# A two-bus feasibility envelope is exact: total demand <= total supply,
# and each bus's demand <= its local supply + tie capacity. This lets us
# reserve useful consumer service without committing any source flows.
func _source_capacity() -> Dictionary:
	var capacity := {"A": 0.0, "B": 0.0}
	for unit in _generators:
		if unit.connected:
			capacity[unit.bus] += unit.available_kw
	for bank in _banks:
		capacity[bank.bus] += _discharge_capacity(bank)
	return capacity

# Adjacent moves normalize the relevant ordered list atomically, even if
# scenario inputs supplied tied or non-contiguous priorities.
# Move to the current rank of a stable target ID, with one final solve.
# Dropping across a consumer group is an assignment, not a priority move.
func reorder_priority(id: String, anchor: String, feeder_order: bool) -> bool:
	var ordered: Array[Dictionary] = []
	if feeder_order:
		ordered = _feeders.duplicate()
	else:
		var selected := _find_consumer(id)
		if selected.is_empty():
			return false
		for consumer in _consumers:
			if consumer.feeder_id == selected.feeder_id:
				ordered.append(consumer)
	ordered.sort_custom(_priority_less)
	var source := -1
	var destination := -1
	for i in range(ordered.size()):
		if ordered[i].id == id:
			source = i
		if ordered[i].id == anchor:
			destination = i
	if source < 0 or destination < 0 or source == destination:
		return false
	var item: Dictionary = ordered.pop_at(source)
	ordered.insert(destination, item)
	for i in range(ordered.size()):
		ordered[i].priority = i + 1
	_solve()
	return true

func move_priority(id: String, direction: int, feeder_order: bool) -> bool:
	if direction != -1 and direction != 1:
		return false
	var ordered: Array[Dictionary] = []
	if feeder_order:
		ordered = _feeders.duplicate()
	else:
		var selected := _find_consumer(id)
		if selected.is_empty():
			return false
		for consumer in _consumers:
			if consumer.feeder_id == selected.feeder_id:
				ordered.append(consumer)
	ordered.sort_custom(_priority_less)
	for i in range(ordered.size()):
		if ordered[i].id != id:
			continue
		var other := i + direction
		if other < 0 or other >= ordered.size():
			return false
		var item: Dictionary = ordered[i]
		ordered[i] = ordered[other]
		ordered[other] = item
		for j in range(ordered.size()):
			ordered[j].priority = j + 1
		_solve()
		return true
	return false

func _priority_less(a: Dictionary, b: Dictionary) -> bool:
	if a.priority == b.priority:
		return String(a.id) < String(b.id)
	return a.priority < b.priority

func _allocate_consumers(aux_capacity: float = 0.0) -> void:
	var capacity := _source_capacity()
	var tie_limit: float = _network.tie_capacity_kw if _network.tie_closed else 0.0
	var served := {"A": 0.0, "B": 0.0}
	# Each enabled port can access the entire shared capacity, but the
	# combined service envelope counts that capacity only once.
	var local_aux := {"A": aux_capacity if _aux.outputs.A else 0.0,
		"B": aux_capacity if _aux.outputs.B else 0.0}
	for feeder in _feeders:
		feeder.demand_kw = 0.0
		feeder.served_kw = 0.0
		feeder.unserved_kw = 0.0
	for consumer in _consumers:
		consumer.delivered_kw = 0.0
		consumer.unserved_kw = consumer.requested_kw
		consumer.supply_status = "OFF" if consumer.requested_kw <= EPS else "SHED"
		var feeder := _find(_feeders, consumer.feeder_id)
		feeder.demand_kw += consumer.requested_kw
		if not feeder.connected and consumer.requested_kw > EPS:
			consumer.supply_status = "ISOLATED"
	var ordered := _feeders.duplicate()
	ordered.sort_custom(_priority_less)
	for feeder in ordered:
		if not feeder.connected:
			feeder.unserved_kw = feeder.demand_kw
			continue
		var members: Array[Dictionary] = []
		for consumer in _consumers:
			if consumer.feeder_id == feeder.id:
				members.append(consumer)
		members.sort_custom(_priority_less)
		var bus: String = feeder.bus
		for consumer in members:
			if consumer.requested_kw <= EPS:
				continue
			var room := maxf(0.0, minf(feeder.capacity_kw - feeder.served_kw,
				minf(capacity[bus] + local_aux[bus] + tie_limit - served[bus],
					capacity.A + capacity.B + aux_capacity - served.A - served.B)))
			var delivered := minf(consumer.requested_kw, room)
			# Failed minimum: no reservation, no phantom generation or energy.
			if delivered + EPS < consumer.minimum_kw or delivered <= EPS:
				continue
			consumer.delivered_kw = delivered
			consumer.unserved_kw = maxf(0.0, consumer.requested_kw - delivered)
			consumer.supply_status = "SERVED" if consumer.unserved_kw <= EPS else "PARTIAL"
			feeder.served_kw += delivered
			served[bus] += delivered
		feeder.unserved_kw = maxf(0.0, feeder.demand_kw - feeder.served_kw)

# Commit source flows only after consumer service is fixed. For each bus,
# generation can be at most local demand plus export capacity. Given the
# feasibility envelope, the sum of the two upper bounds covers the service
# target; greedily fill in source preference order within those bounds.
# This re-routes earlier source contributions if needed rather than locking
# a scarce tie direction during the consumer pass.
func _dispatch_allocated_demand(aux_capacity: float = 0.0) -> void:
	var demand := {"A": 0.0, "B": 0.0}
	for feeder in _feeders:
		demand[feeder.bus] += feeder.served_kw
	for bus in Network.BUSES:
		demand[bus] += _local_ac_charge(bus)
	var tie_limit: float = _network.tie_capacity_kw if _network.tie_closed else 0.0
	var total: float = demand.A + demand.B
	var remaining := total
	var room := {"A": demand.A + tie_limit, "B": demand.B + tie_limit}
	var produced := {"A": 0.0, "B": 0.0}
	for source in _source_order:
		if source in ["geothermal", "diesel"]:
			for bus in Network.BUSES:
				var kw := _dispatch_group(source, bus, bus, minf(remaining, room[bus]))
				room[bus] = maxf(0.0, room[bus] - kw)
				produced[bus] += kw
				remaining = maxf(0.0, remaining - kw)
		else:
			var bank := _find(_banks, source)
			var bus: String = bank.bus
			var kw := minf(_discharge_capacity(bank), minf(remaining, room[bus]))
			bank.discharge_kw = kw
			room[bus] = maxf(0.0, room[bus] - kw)
			produced[bus] += kw
			remaining = maxf(0.0, remaining - kw)
	# Ordinary sources have already contributed in their configured order.
	# With both independent ports enabled, cover local deficits first.
	# With a single port, the feasibility envelope bounds any tie export.
	if aux_capacity > EPS and remaining > EPS:
		for bus in Network.BUSES:
			if not _aux.outputs[bus]:
				continue
			var need: float = remaining
			if _aux.outputs.A and _aux.outputs.B:
				need = maxf(0.0, demand[bus] - produced[bus])
			var kw := minf(minf(remaining, aux_capacity), minf(room[bus], need))
			_aux.output_kw[bus] = kw
			produced[bus] += kw
			remaining = maxf(0.0, remaining - kw)
			aux_capacity = maxf(0.0, aux_capacity - kw)
	var net: float = produced.A - demand.A
	if net > 0.0:
		_network.deliver("A", "B", net)
	elif net < 0.0:
		_network.deliver("B", "A", -net)

func _dispatch_group(kind: String, from_bus: String, to_bus: String, requested: float) -> float:
	var candidates: Array[Dictionary] = []
	var capacity := 0.0
	for unit in _generators:
		if unit.kind == kind and unit.connected and unit.bus == from_bus:
			var spare: float = maxf(0.0, unit.available_kw - unit.output_kw)
			if spare > EPS:
				candidates.append(unit)
				capacity += spare
	if capacity <= EPS:
		return 0.0
	var delivered := _network.deliver(from_bus, to_bus, minf(capacity, requested))
	for unit in candidates:
		unit.output_kw += delivered * (unit.available_kw - unit.output_kw) / capacity
	return delivered

func _charge_from_solar() -> void:
	var bank := _find(_banks, _solar_target)
	if bank.is_empty():
		var local := _find(_local_aux, _solar_target)
		if not local.is_empty() and local.route == "PV":
			var room := _local_charge_room(local)
			for panel in _panels:
				var delivered := minf(panel.available_kw, room)
				panel.output_kw = delivered
				local.dc_charge_kw += delivered
				room = maxf(0.0, room - delivered)
		return
	# DC input supplies the inverter first (if exporting), then stores any
	# surplus. Even a full bank can accept enough PV to offset its AC output.
	# Bound input by both the controller rating and remaining net cell capacity.
	var remaining := _bank_solar_ceiling(bank)
	for panel in _panels:
		var delivered := minf(panel.available_kw, remaining)
		panel.output_kw = delivered
		bank.solar_charge_kw += delivered
		remaining = maxf(0.0, remaining - delivered)

func _island_exporting(bus: String) -> bool:
	for bank in _banks:
		if bank.discharge_kw > EPS and (bank.bus == bus or _network.tie_closed):
			return true
	for port in Network.BUSES:
		if _aux.output_kw[port] > EPS and (port == bus or _network.tie_closed):
			return true
	return false

func _aux_charge_ceiling() -> float:
	return minf(_aux.max_charge_kw, maxf(0.0, _aux.capacity_kwh - _aux.stored_kwh) / (_aux.efficiency * _hours()))

func _charge_auxiliary() -> void:
	# Automatic reserve maintenance from remaining generation, never from
	# itself or routine main-bank discharge. Recovery charging comes later.
	var bus: String = _aux.charge_feed
	if _aux.mode == "ISOLATED" or bus == "OFF" or _aux.output_kw.A + _aux.output_kw.B + _aux.recovery_kw > EPS or _island_exporting(bus):
		return
	var room := _aux_charge_ceiling()
	for kind in ["geothermal", "diesel"]:
		for from_bus in [bus, "B" if bus == "A" else "A"]:
			var delivered := _dispatch_group(kind, from_bus, bus, maxf(0.0, room - _aux.charge_kw))
			_aux.charge_kw += delivered

func _charge_from_ac(kind: String) -> void:
	# Feasible consumer allocation is complete. Infeasible requests do not
	# block surplus charging. Avoid counteracting bank export in the island.
	for bank in _banks:
		if not bank.connected or not bank["geo_charge" if kind == "geothermal" else "diesel_charge"]:
			continue
		if _island_exporting(bank.bus):
			continue
		for bus in [bank.bus, "B" if bank.bus == "A" else "A"]:
			var delivered := _dispatch_group(kind, bus, bank.bus, _charge_headroom(bank))
			bank.ac_charge_kw += delivered

func _update_buses() -> void:
	_buses.clear()
	for bus in Network.BUSES:
		var info := {"id": bus, "energized": false, "generation_kw": 0.0,
			"available_generation_kw": 0.0, "installed_generation_kw": 0.0,
			"demand_kw": 0.0, "served_kw": 0.0, "unserved_kw": 0.0,
			"battery_charge_kw": 0.0, "battery_discharge_kw": 0.0,
			"aux_charge_kw": _aux.charge_kw if _aux.charge_feed == bus else 0.0,
			"aux_discharge_kw": _aux.output_kw[bus], "local_charge_kw": _local_ac_charge(bus),
			"import_kw": -_network.tie_kw if bus == "A" else _network.tie_kw,
			"generation_headroom_kw": 0.0, "accessible_generation_headroom_kw": 0.0}
		for unit in _generators:
			if unit.bus != bus:
				continue
			info.installed_generation_kw += unit.rated_kw
			if unit.connected:
				info.available_generation_kw += unit.available_kw
				info.generation_kw += unit.output_kw
		for bank in _banks:
			if bank.bus == bus:
				info.battery_charge_kw += bank.ac_charge_kw
				info.battery_discharge_kw += bank.discharge_kw
				if _discharge_capacity(bank) > EPS:
					info.energized = true
		for load in _feeders:
			if load.bus == bus:
				# Disconnected demand is still unmet; no energy can reach it.
				info.demand_kw += load.demand_kw
				info.served_kw += load.served_kw
		info.unserved_kw = maxf(0.0, info.demand_kw - info.served_kw)
		info.energized = info.energized or info.available_generation_kw > EPS or (_aux.outputs[bus] and _aux_capacity() > EPS)
		info.generation_headroom_kw = maxf(0.0, info.available_generation_kw - info.generation_kw)
		_buses[bus] = info
	if _network.tie_closed and (_buses.A.energized or _buses.B.energized):
		_buses.A.energized = true
		_buses.B.energized = true
	for bus in Network.BUSES:
		var other := "B" if bus == "A" else "A"
		_buses[bus].accessible_generation_headroom_kw = _buses[bus].generation_headroom_kw + minf(
			_buses[other].generation_headroom_kw, _network.transfer_headroom(other, bus))

# Owner-local validity contract. Only interval integration changes inputs
# between these signatures; all accepted commands and restore solve normally.
# Exclude operational transitions and compare effective resource ceilings exactly.
func _solver_reuse_inputs() -> Dictionary:
	for unit in _generators:
		if unit.startup_remaining > 0:
			return {"reason": "startup active"}
	if _aux.mode != "AUTO":
		return {"reason": "buffer not AUTO"}
	if _aux.episode or _aux.remaining_seconds > 0 or _aux.normal_deficit_kw > EPS:
		return {"reason": "buffer interruption episode"}
	var generators: Array = []
	for unit in _generators:
		generators.append([unit.running, _available_generator(unit)])
	var banks: Array = []
	for bank in _banks:
		# Compare the AC ceiling even when not used, conservatively.
		# PV uses the retained discharge prediction; equivalent dispatch
		# is required before this can be used as a validity rule.
		banks.append([_discharge_capacity(bank), _bank_charge_ceiling(bank),
			_bank_solar_ceiling(bank)])
	var local_inputs: Array = []
	for local in _local_aux:
		var load := minf(Config.CTRL_LOAD_KW, local.stored_kwh * local.efficiency / _hours()) if local.id == "AUX-CTRL" else 0.0
		local_inputs.append([load, _local_charge_ceiling(local, load)])
	return {"reason": "", "generation": generators, "main storage": banks,
		"local auxiliary": local_inputs, "buffer charge": _aux_charge_ceiling()}

func _solver_reuse_reason(before: Dictionary, after: Dictionary) -> String:
	if not str(before.reason).is_empty():
		return before.reason
	if not str(after.reason).is_empty():
		return after.reason
	for key in ["generation", "main storage", "local auxiliary", "buffer charge"]:
		if before[key] != after[key]:
			return key + " constraint changed"
	return ""

# Exactly one fixed interval. The station clock determines how many steps elapse.
func step() -> void:
	var before_inputs: Dictionary
	if not force_full_solve_for_test:
		if profiler != null:
			profiler.begin_scope("electrical.reuse_check")
		before_inputs = _solver_reuse_inputs()
		if profiler != null:
			profiler.end_scope()
	var hours := _hours()
	var stored_before := 0.0
	var stored_after := 0.0
	var losses := 0.0
	var generation := 0.0
	var solar := 0.0
	var served := 0.0
	for unit in _generators:
		generation += unit.output_kw * hours
	for panel in _panels:
		solar += panel.output_kw * hours
	for load in _feeders:
		served += load.served_kw * hours
	for bank in _banks:
		stored_before += bank.stored_kwh
		var input_kwh: float = (bank.ac_charge_kw + bank.solar_charge_kw) * hours
		var output_kwh: float = bank.discharge_kw * hours
		var delta := _storage_power(bank) * hours
		losses += input_kwh * (1.0 - bank.efficiency) + output_kwh * (1.0 / bank.efficiency - 1.0)
		bank.stored_kwh = clampf(bank.stored_kwh + delta, 0.0, bank.capacity_kwh)
		stored_after += bank.stored_kwh
	# Shared auxiliary storage enters the same conservation audit.
	stored_before += float(_aux.stored_kwh)
	var aux_input: float = _aux.charge_kw * hours
	var aux_output: float = (_aux.output_kw.A + _aux.output_kw.B + _aux.recovery_kw) * hours
	losses += aux_input * (1.0 - _aux.efficiency) + aux_output * (1.0 / _aux.efficiency - 1.0)
	_aux.stored_kwh = clampf(_aux.stored_kwh + _aux_storage_power() * hours, 0.0, _aux.capacity_kwh)
	stored_after += float(_aux.stored_kwh)
	if _aux.mode == "AUTO" and _aux.remaining_seconds > 0:
		_aux.remaining_seconds -= 1
	var local_load := 0.0
	for local in _local_aux:
		stored_before += float(local.stored_kwh)
		var input_kwh: float = (local.ac_charge_kw + local.dc_charge_kw) * hours
		var output_kwh: float = local.load_kw * hours
		losses += input_kwh * (1.0 - local.efficiency) + output_kwh * (1.0 / local.efficiency - 1.0)
		local_load += output_kwh
		local.stored_kwh = clampf(local.stored_kwh + _local_storage_power(local) * hours, 0.0, local.capacity_kwh)
		stored_after += float(local.stored_kwh)
	var diesel := _find(_generators, "DG-01")
	var fuel_before := _fuel_l
	if diesel.running:
		_fuel_l = maxf(0.0, _fuel_l - (Config.DIESEL_IDLE_L_PER_H + diesel.output_kw * Config.DIESEL_L_PER_KWH) * hours)
		if _fuel_l <= EPS:
			_fuel_l = 0.0
			diesel.running = false
	# Completion is a next-interval availability change, not generation
	# credited retroactively to the startup interval.
	for unit in _generators:
		if unit.startup_remaining > 0:
			unit.startup_remaining -= 1
			if unit.startup_remaining == 0:
				unit.running = true
				unit.startup_result = "COMPLETE"
	_last_interval = {"generation_kwh": generation, "solar_kwh": solar,
		"served_kwh": served, "storage_delta_kwh": stored_after - stored_before,
		"conversion_loss_kwh": losses, "fuel_used_l": fuel_before - _fuel_l,
		"aux_input_kwh": aux_input, "aux_output_kwh": aux_output,
		"local_load_kwh": local_load,
		"balance_error_kwh": generation + solar - served - local_load - (stored_after - stored_before) - losses}
	if force_full_solve_for_test:
		_solve()
		if profiler != null:
			profiler.record_solver_execution("reference")
		return
	# A rejected start boundary cannot become eligible in this interval.
	# Avoid constructing the second signature in that case.
	if profiler != null:
		profiler.begin_scope("electrical.reuse_check")
	var reason: String = before_inputs.reason
	if reason.is_empty():
		reason = _solver_reuse_reason(before_inputs, _solver_reuse_inputs())
	if profiler != null:
		profiler.end_scope()
	if reason.is_empty():
		# Resource evolution and interval accounting still occurred. Keep the
		# coherent allocation and advance the observation revision.
		_observation_revision += 1
		if profiler != null:
			profiler.record_solver_execution("reused")
	else:
		_solve()
		if profiler != null:
			profiler.record_solver_execution("fallback", reason)

func all_demand_served() -> bool:
	for load in _feeders:
		if load.demand_kw - load.served_kw > EPS:
			return false
	return true

# Share derived observation values with the full instrument readings.
func _bank_status(bank: Dictionary, storage_power_kw: float) -> String:
	return "CHARGING" if storage_power_kw > EPS else ("DISCHARGING" if storage_power_kw < -EPS else ("IDLE" if bank.connected else "ISOLATED"))

func _aux_status() -> String:
	return "ISOLATED" if _aux.mode == "ISOLATED" else ("SUPPLYING" if _aux.output_kw.A + _aux.output_kw.B + _aux.recovery_kw > EPS else ("CHARGING" if _aux.charge_kw > EPS else ("EMPTY" if _aux.stored_kwh <= EPS else ("TIMEOUT" if _aux.mode == "AUTO" and _aux.episode and _aux.remaining_seconds == 0 else ("ARMED" if _aux.mode == "AUTO" else "READY")))))

# Detached projection of fields required by electrical diagnostics. Do not
# include unrelated consumer rows, flow detail, audit data or presentation
# strings. Keep the arithmetic and ordering shared with readings().
func observation_readings() -> Dictionary:
	var generators: Array[Dictionary] = []
	for unit in _generators:
		generators.append({"id": unit.id, "kind": unit.kind, "health": unit.health,
			"connected": unit.connected, "running": unit.running, "output_limit_kw": unit.output_limit_kw,
			"startup_remaining": unit.startup_remaining, "startup_result": unit.startup_result,
			"startup_total": _startup_seconds(unit), "startup_supply": _startup_supply(unit).id})
	var panels: Array[Dictionary] = []
	for panel in _panels:
		var observed := {"id": panel.id, "health": panel.health, "connected": panel.connected}
		panels.append(observed)
	var banks: Array[Dictionary] = []
	for bank in _banks:
		banks.append({"id": bank.id, "bus": bank.bus, "connected": bank.connected,
			"capacity_kwh": bank.capacity_kwh, "usable_kwh": maxf(0.0, bank.stored_kwh - _reserve_energy(bank)),
			"discharge_limit_kw": bank.discharge_limit_kw, "status": _bank_status(bank, _storage_power(bank))})
	var locals: Array[Dictionary] = []
	for local in _local_aux:
		locals.append({"id": local.id, "route": local.route, "soc": local.stored_kwh / local.capacity_kwh,
			"stored_kwh": local.stored_kwh, "efficiency": local.efficiency, "max_output_kw": local.max_output_kw})
	var feeders: Array[Dictionary] = []
	for feeder in _feeders:
		feeders.append({"id": feeder.id, "bus": feeder.bus, "connected": feeder.connected,
			"demand_kw": feeder.demand_kw, "unserved_kw": feeder.unserved_kw})
	for records in [generators, panels, banks, feeders]:
		for record in records:
			_project_contact(record)
	return {"generators": generators, "panels": panels, "banks": banks, "local_auxiliary": locals,
		"feeders": feeders, "auxiliary": {"soc": _aux.stored_kwh / _aux.capacity_kwh,
			"mode": _aux.mode, "outputs": _aux.outputs.duplicate(), "output_kw": _aux.output_kw.duplicate(),
			"recovery_kw": _aux.recovery_kw, "normal_deficit_kw": _aux.normal_deficit_kw, "status": _aux_status()},
		"buses": {"A": {"available_generation_kw": _buses.A.available_generation_kw, "energized": _buses.A.energized},
			"B": {"available_generation_kw": _buses.B.available_generation_kw, "energized": _buses.B.energized}},
		"tie": {"contact_target": TIE_SERVICE_TARGET, "closed": _network.tie_closed, "commanded_closed": _contact_for(TIE_SERVICE_TARGET).commanded_closed,
			"position_mismatch": tie_position_mismatch(), "service_condition": tie_service_condition(), "capacity_kw": _network.tie_capacity_kw},
		"control_powered": _find(_local_aux, "AUX-CTRL").load_kw + EPS >= Config.CTRL_LOAD_KW,
		"geothermal_factor": _geo_factor, "fuel_l": _fuel_l, "fuel_capacity_l": Config.FUEL_CAPACITY_L,
		"demand_kw": _buses.A.demand_kw + _buses.B.demand_kw,
		"served_kw": _buses.A.served_kw + _buses.B.served_kw,
		"unserved_kw": _buses.A.unserved_kw + _buses.B.unserved_kw}

# Both detached projections carry the same canonical installed identity,
# observed command/position and received condition, never private weld/serial.
func _project_contact(record: Dictionary) -> void:
	var target: String = _contact_by_parent[record.id]
	var contact := _contact_for(target)
	record["contact_target"] = target
	record["commanded_closed"] = contact.commanded_closed
	record["position_mismatch"] = contact.mismatch(record.connected)
	record["service_condition"] = contact_service_condition(target)

# Detached snapshot; UI may format it but cannot mutate the model via its contents.
func readings() -> Dictionary:
	var generators := _generators.duplicate(true)
	var panels := _panels.duplicate(true)
	var banks := _banks.duplicate(true)
	var feeders := _feeders.duplicate(true)
	for records in [generators, panels, banks, feeders]:
		for record in records:
			_project_contact(record)
	var total_installed := 0.0
	var total_available := 0.0
	var total_generation := 0.0
	var solar_available := 0.0
	var solar_output := 0.0
	for unit in generators:
		total_installed += unit.rated_kw
		total_available += unit.available_kw if unit.connected else 0.0
		total_generation += unit.output_kw
		unit.status = "FAULT" if unit.health <= 0.0 or (unit.kind == "geothermal" and _geo_factor <= 0.0) else ("RUNNING" if unit.running else "STANDBY")
		if unit.kind == "diesel" and _fuel_l <= EPS:
			unit.status = "FUEL EMPTY"
		unit.startup_total = _startup_seconds(unit)
		unit.startup_supply = _startup_supply(unit).id
		if unit.startup_remaining > 0:
			unit.status = "STARTING"
		elif not unit.running and unit.startup_result.begins_with("ABORTED") and unit.status == "STANDBY":
			unit.status = "ABORTED"
		unit.derated = unit.health < 1.0 or (unit.kind == "geothermal" and _geo_factor < 1.0)
	for panel in panels:
		solar_available += panel.available_kw
		solar_output += panel.output_kw
		panel.status = "FAULT" if panel.health <= 0.0 else ("ISOLATED" if not panel.connected else ("PRODUCING" if panel.output_kw > EPS else ("CURTAILED" if panel.available_kw > EPS else "NO INPUT")))
	for bank in banks:
		# Positive terminal power charges; negative discharges. AC isolation
		# remains independent of the DC solar connection.
		bank.power_kw = bank.ac_charge_kw + bank.solar_charge_kw - bank.discharge_kw
		bank.soc = bank.stored_kwh / bank.capacity_kwh
		bank.storage_power_kw = _storage_power(bank)
		bank.reserve_kwh = _reserve_energy(bank)
		bank.target_kwh = _target_energy(bank)
		bank.usable_kwh = maxf(0.0, bank.stored_kwh - bank.reserve_kwh)
		bank.available_export_kw = _discharge_capacity(bank)
		bank.status = _bank_status(bank, bank.storage_power_kw)
	var aux := _aux.duplicate(true)
	aux.soc = aux.stored_kwh / aux.capacity_kwh
	aux.storage_power_kw = _aux_storage_power()
	aux.available_kw = _aux_capacity()
	aux.status = _aux_status()
	var locals := _local_aux.duplicate(true)
	for local in locals:
		local.soc = local.stored_kwh / local.capacity_kwh
		local.storage_power_kw = _local_storage_power(local)
		if local.storage_power_kw > EPS:
			local.status = "CHARGING"
		elif local.stored_kwh <= EPS:
			local.status = "EMPTY"
		elif local.storage_power_kw < -EPS:
			local.status = "DISCHARGING"
		elif local.load_kw > EPS:
			local.status = "MAINTAINING"
		else:
			local.status = "READY"
		# Distinguish charging policy from net energy state. A limited
		# input may still charge, or may merely reduce local depletion.
		var input: float = local.ac_charge_kw + local.dc_charge_kw
		if local.charge_reason == "INPUT SATISFIED":
			local.charge_reason = "CHARGER LIMIT" if input >= local.max_charge_kw - EPS else ("INPUT ACTIVE" if input > EPS else "FULL")
		elif input > EPS:
			local.charge_reason = "LIMITED / " + local.charge_reason
	return {"generators": generators, "panels": panels, "banks": banks, "auxiliary": aux,
		"local_auxiliary": locals, "control_powered": _find(_local_aux, "AUX-CTRL").load_kw + EPS >= Config.CTRL_LOAD_KW,
		"source_order": _source_order.duplicate(),
		"feeders": feeders, "consumers": _consumers.duplicate(true), "buses": _buses.duplicate(true),
		"tie": {"id": "BT-01", "contact_target": TIE_SERVICE_TARGET, "from": "A", "to": "B", "closed": _network.tie_closed,
			"commanded_closed": _contact_for(TIE_SERVICE_TARGET).commanded_closed, "position_mismatch": tie_position_mismatch(),
			"service_condition": tie_service_condition(), "capacity_kw": _network.tie_capacity_kw, "power_kw": _network.tie_kw},
		"solar_target": _solar_target, "solar_factor": _solar_factor,
		"geothermal_factor": _geo_factor, "fuel_l": _fuel_l, "fuel_capacity_l": Config.FUEL_CAPACITY_L,
		"ac_installed_kw": total_installed, "ac_available_kw": total_available,
		"ac_generation_kw": total_generation, "solar_available_kw": solar_available,
		"solar_output_kw": solar_output, "solar_curtailed_kw": solar_available - solar_output,
		"demand_kw": _buses.A.demand_kw + _buses.B.demand_kw,
		"served_kw": _buses.A.served_kw + _buses.B.served_kw,
		"unserved_kw": _buses.A.unserved_kw + _buses.B.unserved_kw,
		"last_interval": _last_interval.duplicate(true)}

# Persist owner inputs, operation progress and last completed accounting.
# Installed ratings and the next-interval forecast are reconstructed, never
# accepted as independent values from the save file.
const SAVE_GENERATOR_FIELDS := ["running", "connected", "health", "output_limit_kw", "startup_remaining", "startup_result"]
const SAVE_PANEL_FIELDS := ["health", "connected"]
const SAVE_BANK_FIELDS := ["connected", "stored_kwh", "charge_limit_kw", "discharge_limit_kw", "reserve_pct", "target_pct", "geo_charge", "diesel_charge"]
const SAVE_FEEDER_FIELDS := ["bus", "connected", "priority"]
const SAVE_CONSUMER_FIELDS := ["feeder_id", "requested_kw", "minimum_kw", "priority"]
const SAVE_LOCAL_FIELDS := ["stored_kwh", "route"]
const SAVE_AUX_FIELDS := ["stored_kwh", "mode", "outputs", "charge_feed", "auto_seconds", "remaining_seconds", "episode"]
const SAVE_INTERVAL_FIELDS := ["generation_kwh", "solar_kwh", "served_kwh", "storage_delta_kwh", "conversion_loss_kwh", "fuel_used_l", "aux_input_kwh", "aux_output_kwh", "local_load_kwh", "balance_error_kwh"]

static func _save_fields(record: Dictionary, fields: Array) -> Dictionary:
	var result := {}
	for field in fields:
		result[field] = record[field]
	return result.duplicate(true)

static func _save_rows(records: Array[Dictionary], fields: Array) -> Dictionary:
	var result := {}
	for record in records:
		result[record.id] = _save_fields(record, fields)
	return result

func export_state() -> Dictionary:
	var contacts := {}
	for target in INSTALLED_CONTACT_TARGETS:
		contacts[target] = _contact_for(target).export_state()
	return {"generators": _save_rows(_generators, SAVE_GENERATOR_FIELDS),
		"panels": _save_rows(_panels, SAVE_PANEL_FIELDS),
		"banks": _save_rows(_banks, SAVE_BANK_FIELDS),
		"feeders": _save_rows(_feeders, SAVE_FEEDER_FIELDS),
		"consumers": _save_rows(_consumers, SAVE_CONSUMER_FIELDS),
		"local_aux": _save_rows(_local_aux, SAVE_LOCAL_FIELDS),
		"aux": _save_fields(_aux, SAVE_AUX_FIELDS),
		"tie_closed": _network.tie_closed, "contacts": contacts,
		"contact_evidence": _contact_evidence.duplicate(true),
		"geo_factor": _geo_factor,
		"solar_factor": _solar_factor, "solar_target": _solar_target,
		"fuel_l": _fuel_l, "source_order": _source_order.duplicate(),
		"last_interval": _last_interval.duplicate(true)}

static func _save_bounded(value: Variant, lower: float, upper: float) -> bool:
	return typeof(value) in [TYPE_FLOAT, TYPE_INT] and is_finite(float(value)) and float(value) >= lower and float(value) <= upper

# Match the explicit schema against the installed records, not arbitrary IDs
# or extra fields. Apply only to detached records before any solve.
static func _restore_fields(record: Dictionary, fields: Array, data: Variant) -> bool:
	if not data is Dictionary or data.size() != fields.size():
		return false
	for field in fields:
		if not data.has(field) or typeof(data[field]) != typeof(record[field]):
			return false
		if data[field] is float and not is_finite(data[field]):
			return false
	record.merge(data.duplicate(true), true)
	return true

static func _restore_rows(records: Array[Dictionary], fields: Array, data: Variant) -> bool:
	if not data is Dictionary or data.size() != records.size():
		return false
	for record in records:
		if not _restore_fields(record, fields, data.get(record.id)):
			return false
	return true

# The receiving model must already have the intended installed consumer
# registry. On failure it is untouched. Rebuilding the forecast on a detached
# candidate must not rearm AUX AUTO or change a saved operation's progress.
func restore_state(snapshot: Dictionary) -> bool:
	if snapshot.size() != 16:
		return false
	if not snapshot.get("contacts") is Dictionary or snapshot.contacts.size() != INSTALLED_CONTACT_TARGETS.size():
		return false
	if not snapshot.get("contact_evidence") is Dictionary or snapshot.contact_evidence.size() != CONTACT_TARGETS.size():
		return false
	for target in CONTACT_TARGETS:
		var evidence: Variant = snapshot.contact_evidence.get(target)
		if not evidence is Dictionary or evidence.size() != 2 or not _valid_contact_inspection(evidence.get("last")) or not evidence.get("outcomes") is Dictionary:
			return false
		for kind in evidence.outcomes:
			if not kind is String or not _valid_contact_outcome(evidence.outcomes[kind], kind, target):
				return false
	if not snapshot.get("tie_closed") is bool or not _save_bounded(snapshot.get("geo_factor"), 0.0, 1.0) or not _save_bounded(snapshot.get("solar_factor"), 0.0, 1.0) or not _save_bounded(snapshot.get("fuel_l"), 0.0, Config.FUEL_CAPACITY_L):
		return false
	if not snapshot.get("solar_target") is String or not snapshot.get("source_order") is Array or not snapshot.get("last_interval") is Dictionary:
		return false
	var order: Array = snapshot.source_order
	if order.size() != Config.DEFAULT_SOURCE_ORDER.size():
		return false
	for id in Config.DEFAULT_SOURCE_ORDER:
		if order.count(id) != 1:
			return false
	var interval: Dictionary = snapshot.last_interval
	if not interval.is_empty():
		if interval.size() != SAVE_INTERVAL_FIELDS.size():
			return false
		for field in SAVE_INTERVAL_FIELDS:
			var value: Variant = interval.get(field)
			if not value is float or not is_finite(value):
				return false
			if field not in ["storage_delta_kwh", "balance_error_kwh"] and value < 0.0:
				return false

	var candidate = get_script().new()
	# Only registered consumer definitions vary from the fixed constructor.
	candidate._consumers = _consumers.duplicate(true)
	candidate._rebuild_consumer_index()
	if not _restore_rows(candidate._generators, SAVE_GENERATOR_FIELDS, snapshot.get("generators")) or not _restore_rows(candidate._panels, SAVE_PANEL_FIELDS, snapshot.get("panels")) or not _restore_rows(candidate._banks, SAVE_BANK_FIELDS, snapshot.get("banks")):
		return false
	if not _restore_rows(candidate._feeders, SAVE_FEEDER_FIELDS, snapshot.get("feeders")) or not _restore_rows(candidate._consumers, SAVE_CONSUMER_FIELDS, snapshot.get("consumers")) or not _restore_rows(candidate._local_aux, SAVE_LOCAL_FIELDS, snapshot.get("local_aux")):
		return false
	if not _restore_fields(candidate._aux, SAVE_AUX_FIELDS, snapshot.get("aux")):
		return false
	candidate._network.tie_closed = snapshot.tie_closed
	for target in INSTALLED_CONTACT_TARGETS:
		if not candidate._contact_for(target).restore_state(snapshot.contacts.get(target), candidate._contact_actual(target)):
			return false
	for target in CONTACT_TARGETS:
		var last: Dictionary = snapshot.contact_evidence[target].last
		if not last.is_empty() and not candidate.valid_contact_evidence(target, last):
			return false
	candidate._contact_evidence = snapshot.contact_evidence.duplicate(true)
	candidate._geo_factor = float(snapshot.geo_factor)
	candidate._solar_factor = float(snapshot.solar_factor)
	candidate._fuel_l = float(snapshot.fuel_l)
	candidate._solar_target = snapshot.solar_target
	candidate._source_order = order.duplicate()
	candidate._last_interval = interval.duplicate(true)
	if not candidate._valid_restored_inputs():
		return false
	candidate._solve()
	if candidate.export_state() != snapshot:
		return false
	_generators = candidate._generators
	_panels = candidate._panels
	_banks = candidate._banks
	_feeders = candidate._feeders
	_consumers = candidate._consumers
	_consumer_by_id = candidate._consumer_by_id
	_local_aux = candidate._local_aux
	_aux = candidate._aux
	_network = candidate._network
	_topology_reconcile_pending = false
	_contacts = candidate._contacts
	_contact_records = candidate._contact_records
	_contact_by_parent = candidate._contact_by_parent
	_contact_evidence = candidate._contact_evidence
	_buses = candidate._buses
	_geo_factor = candidate._geo_factor
	_solar_factor = candidate._solar_factor
	_fuel_l = candidate._fuel_l
	_solar_target = candidate._solar_target
	_source_order = candidate._source_order
	_last_interval = candidate._last_interval
	_observation_revision += 1
	return true

func _valid_restored_inputs() -> bool:
	var starting_kinds: Array = []
	for unit in _generators:
		if not _valid_factor(unit.health) or not _save_bounded(unit.output_limit_kw, 0.0, unit.rated_kw):
			return false
		if unit.startup_remaining < 0 or unit.startup_remaining > _startup_seconds(unit) or unit.startup_result not in ["", "IN PROGRESS", "COMPLETE", "CANCELLED", "ABORTED / INTERLOCK"]:
			return false
		if unit.startup_remaining > 0:
			if unit.running or unit.kind in starting_kinds or unit.startup_result != "IN PROGRESS":
				return false
			starting_kinds.append(unit.kind)
		elif unit.startup_result == "IN PROGRESS":
			return false
		if unit.running and (unit.health == 0.0 or (unit.kind == "diesel" and _fuel_l <= EPS)):
			return false
	for panel in _panels:
		if not _valid_factor(panel.health):
			return false
	for bank in _banks:
		if not _save_bounded(bank.stored_kwh, 0.0, bank.capacity_kwh) or not _save_bounded(bank.charge_limit_kw, 0.0, bank.max_charge_kw) or not _save_bounded(bank.discharge_limit_kw, 0.0, bank.max_discharge_kw):
			return false
		if not _save_bounded(bank.reserve_pct, 0.0, 100.0) or not _save_bounded(bank.target_pct, bank.reserve_pct, 100.0):
			return false
	for feeder in _feeders:
		if feeder.bus not in Network.BUSES or feeder.priority < 1:
			return false
	var demand := 0.0
	for consumer in _consumers:
		if _find(_feeders, consumer.feeder_id).is_empty() or consumer.priority < 1 or not _valid_request(consumer.requested_kw, consumer.minimum_kw) or (consumer.residual and consumer.minimum_kw != 0.0):
			return false
		demand += consumer.requested_kw
	if not is_finite(demand):
		return false
	if not _save_bounded(_aux.stored_kwh, 0.0, _aux.capacity_kwh) or _aux.mode not in ["AUTO", "MANUAL", "STANDBY", "ISOLATED"] or _aux.charge_feed not in ["A", "B", "OFF"]:
		return false
	if _aux.outputs.size() != 2 or not _aux.outputs.get("A") is bool or not _aux.outputs.get("B") is bool:
		return false
	if _aux.auto_seconds < 1 or _aux.auto_seconds > Config.AUX_MAX_AUTO_SECONDS or _aux.remaining_seconds < 0 or _aux.remaining_seconds > _aux.auto_seconds:
		return false
	if _aux.remaining_seconds > 0 and (_aux.mode != "AUTO" or not _aux.episode):
		return false
	if not _solar_target.is_empty() and _find(_banks, _solar_target).is_empty() and _find(_local_aux, _solar_target).is_empty():
		return false
	for local in _local_aux:
		if not _save_bounded(local.stored_kwh, 0.0, local.capacity_kwh):
			return false
		if local.route not in Config.LOCAL_AUX_ROUTES and not (local.id == "AUX-CTRL" and local.route == Config.CTRL_ROUTE):
			return false
		if (local.route == "PV") != (local.id == _solar_target):
			return false
	return true
