extends RefCounted
## Shared simulation timeline and authoritative subsystem instances.
enum Status { NOMINAL, FAULT, NO_TELEMETRY }

const STATION_NAME := "MERIDIAN STATION"
# Scenario-local epoch, three days before the playable start.
const SCENARIO_EPOCH := "2026-02-09T08:00:00"
const SCENARIO_START_SECONDS := 3 * 86400
const INITIAL_COMMS_OUTAGE_SECONDS := 3 * 86400
const ELECTRONICS_ALERT_SOURCE := "communications.electronics"

const Profiler = preload("res://simulation/debug/simulation_profiler.gd")
var profiler: Profiler

func set_profiler(capture: Profiler) -> void:
	profiler = capture
	electrical.profiler = capture
	network.profiler = capture

const Alerts = preload("res://simulation/station_alerts.gd")
const Archive = preload("res://simulation/data/data_archive.gd")
const Decoder = preload("res://simulation/data/record_decoder.gd")
const Authored = preload("res://simulation/data/authored_documents.gd")
const WeatherPackage = preload("res://simulation/data/weather_reporting_package.gd")
const WeatherReport = preload("res://simulation/data/weather_routine_report.gd")
const Electrical = preload("res://simulation/electrical/electrical_system.gd")
const ElectricalDiagnostics = preload("res://simulation/electrical/electrical_diagnostics.gd")
const Communications = preload("res://simulation/communications/communications_system.gd")
const Logistics = preload("res://simulation/logistics/logistics_system.gd")
const Warehouse = preload("res://simulation/logistics/warehouse_system.gd")
const Reclamation = preload("res://simulation/logistics/reclamation_system.gd")
const MaterialOrder = preload("res://simulation/logistics/repair_material_order.gd")
const ReturnContainer = preload("res://simulation/logistics/ordinary_return_container.gd")
const RepairJobs = preload("res://simulation/logistics/repair_job_queue.gd")
const HFLink = preload("res://simulation/communications/hf_link.gd")
const StationEnvironment = preload("res://simulation/station_environment.gd")
const Satellites = preload("res://simulation/communications/satellite_system.gd")
const Infrastructure = preload("res://simulation/communications/external_infrastructure.gd")
const NetworkRouter = preload("res://simulation/communications/network_router.gd")
const OrbitCatalogue = preload("res://simulation/communications/orbital_catalogue.gd")

var alerts := Alerts.new()
var archive := Archive.new()
var decoder := Decoder.new()
# Explicit source collectors owned by station composition; no global registry.
var _alert_sources: Dictionary = {}
var electrical := Electrical.new()
var electrical_diagnostics := ElectricalDiagnostics.new()
# Station owns the observer and electrical owner for this state lifetime.
# Runtime stamp only; never saved or used to suppress full alert observation.
var _last_electrical_history_revision := -1
var communications := Communications.new()
const SERVICE_TARGETS := Electrical.CONTACT_TARGETS + Warehouse.EXTERNAL_TARGETS + Reclamation.IDS
var logistics := Logistics.new(SERVICE_TARGETS, SCENARIO_START_SECONDS, SERVICE_TARGETS, Electrical.CONTACT_TARGETS)
var warehouse := Warehouse.new(SCENARIO_START_SECONDS)
var reclamation := Reclamation.new(SCENARIO_START_SECONDS)
# Production is normal. Explicit detached warehouse-only fixtures may inhibit
# new production to preserve their authored workload; never a player setting.
var _reclamation_production := true
# One tracked consignment on the captive interfacility carrier. Physical
# custody belongs here from EXP release until RCV acceptance. The source
# serial also identifies the warehouse's capacity reservation.
const RECLAMATION_TRANSIT_SECONDS := 8
var _reclamation_transfer: Dictionary = {}
# Isolated powered IMP-01 fixture terminal; no production drone cargo.
const RETURN_LOT_CAPACITY := Warehouse.Inventory.CAPACITY
var _reclamation_return: Dictionary = {}
# One latest successful replacement/receipt per installed field contact.
# Target identity bounds custody, while order and drone identify the mission.
var _recovered_contacts: Dictionary = {}
# Derived index of active airborne lots only, in stable installed order.
# Rebuilt on detached restore; accepted history never incurs interval work.
var _active_contact_returns: Array[String] = []
# One active dock collection or its latest bounded unloading receipt.
var _dock_scrap: Dictionary = {}
# Separate bounded receipt for the delivery drone, so a previous fallback
# collection can coexist without competing for the newly removed module.
var _delivery_scrap: Dictionary = {}
# One bounded unexpected-loss incident for the installed RCL-01 module.
const TELEMETRY_CONFIRM_SECONDS := 5
const TELEMETRY_RETRY_SECONDS := 60
var _rcl_investigation: Dictionary = {}
const RECOVERED_DRONE := "DRONE RETURN"
const RECOVERED_ACCEPTED := "RETURN PROCESSED"
# Single bounded ordinary fulfillment order. No drone is reserved here.
var material_order := MaterialOrder.new()
var emergency_material := MaterialOrder.new()
# Independent ordinary return carrier. Existing passive assignment
# positions retain failed cargo while this bounded slot is occupied.
var return_material := ReturnContainer.new()
var repair_jobs := RepairJobs.new()
# Independent ordinary mission/local/parked-return custody, one record
# per supported procedure. The outbound owner retains the serial source.
var _material_assignments: Dictionary = {}
var actual_orbits: OrbitCatalogue
var known_orbits: OrbitCatalogue
var known_orbit_revision := 0
var external_world: Infrastructure
var hf_link: HFLink
# Authored scenarios opt into the second native radio; legacy scenario
# retains its existing public/save shape until commissioning.
var vhf_link: HFLink
var _authored_scenario_digest := ""
var environment := StationEnvironment.new()
var satellites: Satellites
var network: NetworkRouter
var power_status: Status:
	get:
		return Status.NOMINAL if electrical.all_demand_served() else Status.FAULT
# Normal external service remains a scenario observation; the auxiliary HF relay is not normal-service restoration.
var external_comms_status: Status = Status.FAULT
var habitat_status: Status = Status.NO_TELEMETRY
var technical_status: Status = Status.NO_TELEMETRY
var research_status: Status = Status.NO_TELEMETRY
var storage_status: Status = Status.NO_TELEMETRY

var _epoch_unix: int
var _elapsed: float = 0.0
var _stepped_seconds: int = 0
var _external_outage_observation: Variant = null
# Latest completed whole-second observation; commands never rewrite it.
var _comms_traffic: Dictionary = {"interval_end": -1, "uplinks": {}}

# Production composition by default; tests may inject deterministic scenarios.
func _init(scenario_fixture: RefCounted = null, reclamation_production: bool = true, authored_manifest: Dictionary = {}) -> void:
	assert(scenario_fixture == null or authored_manifest.is_empty(), "Choose one scenario input")
	_reclamation_production = reclamation_production
	# Weak reference avoids a station/warehouse lifetime cycle.
	var station_ref: WeakRef = weakref(self)
	logistics.bind_cargo_hold(func(drone: String) -> bool:
		var station: Variant = station_ref.get_ref()
		return station != null and station._drone_holds_unused_cargo(drone))
	warehouse.bind_receipt_guard(func(category: String, units: int, serial: int, source_kind: String) -> bool:
		var station: Variant = station_ref.get_ref()
		return station != null and station._allow_warehouse_receipt(category, units, serial, source_kind))
	warehouse.bind_release_guard(func(category: String, units: int, serial: int) -> bool:
		var station: Variant = station_ref.get_ref()
		return station != null and station.material_order.allows_release(category, units, serial))
	if scenario_fixture == null:
		actual_orbits = OrbitCatalogue.new(true)
		known_orbits = OrbitCatalogue.new()
	external_world = Infrastructure.new(actual_orbits, scenario_fixture, authored_manifest)
	hf_link = HFLink.new(external_world)
	if not authored_manifest.is_empty():
		_authored_scenario_digest = JSON.stringify(authored_manifest, "", true, true).sha256_text()
		vhf_link = HFLink.new(external_world, "VHF-01")
	satellites = Satellites.new(external_world, known_orbits, scenario_fixture)
	network = NetworkRouter.new(external_world, known_orbits, scenario_fixture)
	_epoch_unix = Time.get_unix_time_from_datetime_string(SCENARIO_EPOCH)
	# Preserve the 100 kW nominal budget. Heaters and drone charging are
	# additional dynamic demand; feeder assignment is electrical configuration.
	var priority := 3
	for request in _power_requests():
		var feeder := "FDR-01"
		var consumer_priority := priority
		if Logistics.is_consumer(request.id):
			feeder = Logistics.DEFAULT_FEEDER
			consumer_priority = Logistics.consumer_priority(request.id)
		elif request.id in Warehouse.CONSUMERS:
			feeder = Warehouse.DEFAULT_FEEDER
			consumer_priority = Warehouse.consumer_priority(request.id)
		elif request.id in Reclamation.IDS:
			feeder = Reclamation.DEFAULT_FEEDER
			consumer_priority = Reclamation.consumer_priority(request.id)
		var registered := electrical.register_consumer(request.id, feeder,
			request.requested_kw, request.minimum_kw, consumer_priority, request.nominal_kw, request.description)
		assert(registered, "Invalid installed station consumer")
		if feeder == "FDR-01":
			priority += 1
	refresh_communications_power()
	# Register after the initial coherent observation, not before supply settles.
	var electrical_registered := register_alert_source("electrical", electrical_diagnostics.alert_conditions)
	var electronics_registered := register_alert_source(ELECTRONICS_ALERT_SOURCE, communications.alert_conditions)
	var antennas_registered := register_alert_source("communications.antenna", satellites.alert_conditions)
	var station_registered := register_alert_source("station", _station_alert_conditions)
	assert(electrical_registered and electronics_registered and antennas_registered and station_registered, "Invalid installed alert source")

func _observe_external_comms() -> void:
	match external_comms_status:
		Status.FAULT:
			_external_outage_observation = Alerts.Observation.CONFIRMED
		Status.NOMINAL:
			_external_outage_observation = null
		Status.NO_TELEMETRY:
			if _external_outage_observation != null:
				_external_outage_observation = Alerts.Observation.STALE

func _station_alert_conditions() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if _external_outage_observation != null:
		result.append({"id": "EXTERNAL_COMMS", "severity": Alerts.Severity.ADVISORY,
			"caption": "EXTERNAL COMMS LOST", "description": "Normal external communications service is unavailable. Auxiliary link verification does not restore normal service.",
			"destination": {"system": "communications", "instrument": "overview"},
			"observation": _external_outage_observation})
	if not _rcl_investigation.is_empty() and scenario_seconds() >= int(_rcl_investigation.since) + TELEMETRY_CONFIRM_SECONDS:
		result.append({"id": "RCL_TELEMETRY", "equipment": Reclamation.RCL, "severity": Alerts.Severity.ADVISORY,
			"caption": "RCL-01 NO TELEMETRY", "description": "Reclaimator reporting is unexpectedly absent despite usable electrical supply. Automatic inspection investigates the reporting path."})
	return result

func _power_requests(include_metadata: bool = true) -> Array[Dictionary]:
	var requests := communications.requests(include_metadata)
	requests.append_array(satellites.heater_requests(include_metadata))
	requests.append_array(logistics.requests(include_metadata))
	requests.append_array(warehouse.requests(include_metadata))
	requests.append_array(reclamation.requests(include_metadata))
	return requests

# Historical method names retained for callers/reference tests. All installed
# subsystem requests participate in one atomic demand submission.
# Keep one atomic demand submission, then read the current solved allocation
# for exactly that batch of installed consumers. No cross-boundary cache.
func _collect_communications_requests() -> Array[Dictionary]:
	var requests := _power_requests(false)
	var accepted := electrical.set_consumer_requests(requests)
	assert(accepted, "Invalid station power requests")
	# Admit new handling tasks at the solved readiness boundary, then submit
	# any higher work demand before integrating the next elapsed interval.
	var now := scenario_seconds()
	var warehouse_supply := warehouse_allocation() if _reclamation_production else {}
	if repair_jobs.has_jobs():
		_reconcile_repair_jobs(now, warehouse_supply)
	var skip_warehouse := warehouse.can_skip_idle_reconcile(now)
	if not skip_warehouse and not _reclamation_production:
		warehouse_supply = warehouse_allocation()
	var warehouse_changed := not skip_warehouse and warehouse.reconcile_supply(warehouse_supply, now)
	if material_order.reconcile(warehouse, warehouse_supply):
		warehouse_changed = true
	if return_material.reconcile(warehouse, warehouse_supply):
		warehouse_changed = true
	if _reclamation_production and _reconcile_reclamation_receipt(warehouse_supply):
		warehouse_changed = true
	var capacity := _reclamation_capacity_inputs()
	var plant_supply := reclamation_allocation()
	var reconciled := reclamation.reconcile(capacity.stored, capacity.allowance, plant_supply, now, _reclamation_production)
	assert(reconciled, "Invalid reclamation capacity or readiness")
	if _reclamation_production and not _reclamation_return.is_empty():
		_reconcile_reclamation_return(plant_supply)
	if _reclamation_production and _reclamation_transfer.is_empty() and _endpoint_supplied(Reclamation.EXP, reclamation.requested_kw(Reclamation.EXP), plant_supply):
		reclamation.begin_export()
	var reclamation_changed := false
	for request in requests:
		if request.id in Reclamation.IDS and request.requested_kw != reclamation.requested_kw(request.id):
			reclamation_changed = true
			break
	if warehouse_changed or reclamation_changed:
		requests = _power_requests(false)
		accepted = electrical.set_consumer_requests(requests)
		assert(accepted, "Invalid logistics work demand")
	if _reconcile_material_repair(now):
		requests = _power_requests(false)
		accepted = electrical.set_consumer_requests(requests)
		assert(accepted, "Invalid material repair dispatch demand")
	# Cancellation may have retired an uncommitted lot in the same solve.
	# Retire its authorization without admitting another lot after the
	# final power reconciliation; the next normal boundary promotes it.
	_retire_released_repair_job()
	if _admit_dock_scrap(now):
		requests = _power_requests(false)
		accepted = electrical.set_consumer_requests(requests)
		assert(accepted, "Invalid scrap collection dispatch demand")
	if _reconcile_rcl_investigation(now):
		requests = _power_requests(false)
		accepted = electrical.set_consumer_requests(requests)
		assert(accepted, "Invalid investigation dispatch demand")
		# Dispatch changes bay charging demand and may change supply readiness.
		_reconcile_rcl_observation(now)
	return requests

func _reconcile_rcl_observation(now: int) -> void:
	var delivered := electrical.consumer_delivered_kw(Reclamation.RCL)
	reclamation.observe_telemetry(delivered)
	if not _reclamation_production or not reclamation.telemetry_unexpected_loss(delivered):
		_rcl_investigation = {}
	elif _rcl_investigation.is_empty():
		_rcl_investigation = {"since": now}

func _reconcile_rcl_investigation(now: int) -> bool:
	_reconcile_rcl_observation(now)
	if _rcl_investigation.is_empty() or now < int(_rcl_investigation.since) + TELEMETRY_CONFIRM_SECONDS:
		return false
	var last: Dictionary = reclamation.service_evidence(Reclamation.RCL).last
	if not last.is_empty() and last.acquired_at >= _rcl_investigation.since:
		if last.finding == Reclamation.TELEMETRY_FINDING or now < int(last.acquired_at) + TELEMETRY_RETRY_SECONDS:
			return false
	if not logistics.inspection_activity(Reclamation.RCL).is_empty():
		return false
	return not logistics.request_service(Logistics.INSPECT, Reclamation.RCL, now, logistics_allocation(), equipment_service_authorization).is_empty()

# A detached observed projection; never dispatch or advance time from UI.
func rcl_investigation_reading() -> Dictionary:
	if _rcl_investigation.is_empty():
		return {}
	var now := scenario_seconds()
	var since: int = _rcl_investigation.since
	var phase := "CONFIRMING"
	var reason := ""
	if now >= since + TELEMETRY_CONFIRM_SECONDS:
		var last: Dictionary = reclamation.service_evidence(Reclamation.RCL).last
		if not last.is_empty() and last.acquired_at >= since and last.finding == Reclamation.TELEMETRY_FINDING:
			phase = "ASSESSED"
		elif not logistics.service_reporting(Logistics.INSPECTION_BAY, logistics_allocation()):
			phase = "AWAITING CAPACITY"
			reason = "INSPECTION REPORTING UNAVAILABLE"
		else:
			var activity := logistics.inspection_activity(Reclamation.RCL)
			if not activity.is_empty():
				phase = activity
			elif not last.is_empty() and last.acquired_at >= since and now < int(last.acquired_at) + TELEMETRY_RETRY_SECONDS:
				phase = "RETRY COOLDOWN"
			else:
				phase = "AWAITING CAPACITY"
				reason = logistics.service_availability(Logistics.INSPECT, Reclamation.RCL, now, logistics_allocation(), equipment_service_authorization).reason
	return {"since": since, "phase": phase, "reason": reason}

func _communications_allocation(requests: Array[Dictionary]) -> Dictionary:
	var allocation := {}
	for request in requests:
		allocation[request.id] = electrical.consumer_delivered_kw(request.id)
	return allocation

# Narrow current supply/observation projection for the service terminal.
# Never export the authoritative logistics snapshot to UI.
func logistics_allocation() -> Dictionary:
	var allocation := {}
	for id in [Logistics.INSPECTION_BAY, Logistics.REPAIR_BAY, Logistics.MATERIAL_PICKUP]:
		allocation[id] = electrical.consumer_delivered_kw(id)
	return allocation

func warehouse_allocation() -> Dictionary:
	var allocation := {}
	for id in Warehouse.CONSUMERS:
		allocation[id] = electrical.consumer_delivered_kw(id)
	return allocation

func reclamation_allocation() -> Dictionary:
	var allocation := {}
	for id in Reclamation.IDS:
		allocation[id] = electrical.consumer_delivered_kw(id)
	return allocation

func _endpoint_supplied(id: String, request: float, allocation: Dictionary) -> bool:
	return request > 0.0 and float(allocation.get(id, 0.0)) + Reclamation.EPS >= request

func _expected_reclamation_receipt() -> Dictionary:
	if _reclamation_transfer.is_empty():
		return {}
	return {"category": _reclamation_transfer.category, "units": _reclamation_transfer.units, "source_serial": _reclamation_transfer.serial}

func _matching_reclamation_receipt() -> bool:
	return not _reclamation_transfer.is_empty() and warehouse.receiving_handoff() == _expected_reclamation_receipt()

# Warehouse's allowance already charges a matching receiver reservation.
# Charge unreserved cargo externally, but never subtract it a second time.
func _reclamation_capacity_inputs() -> Dictionary:
	var capacity := warehouse.reclamation_capacity_inputs()
	if not _reclamation_transfer.is_empty() and not _matching_reclamation_receipt():
		capacity.allowance[_reclamation_transfer.category] -= _reclamation_transfer.units
	var returning := material_order.return_claim()
	# The isolated no-repair fixture retains its old reservation contract.
	if not material_order.is_repair_order() and not returning.is_empty() and not material_order.matching_receipt(warehouse):
		capacity.allowance[returning.category] -= returning.units
	if not return_material.matching_receipt(warehouse):
		var claims := return_material.claims()
		for category in claims:
			capacity.allowance[category] -= int(claims[category])
	var emergency_claim := emergency_material.return_claim()
	if not emergency_claim.is_empty():
		capacity.allowance[emergency_claim.category] -= emergency_claim.units
	# Ordinary assigned/staged cargo does not reserve speculative rack
	# space. Admission to the mixed return container commits destination.
	return capacity

# A competing receipt may use only uncommitted rack allowance. A tagged
# receipt replaces the exact external carrier claim, never another claim.
func _allow_warehouse_receipt(category: String, units: int, source_serial: int, source_kind: String = "") -> bool:
	if source_kind == "material_return_mixed":
		return _reclamation_production and return_material.allows_receipt(category, units, source_serial)
	if category not in Reclamation.CATEGORIES or units <= 0 or source_serial < 0:
		return false
	if source_kind == "material_return":
		return _reclamation_production and not material_order.is_repair_order() and material_order.allows_receipt(category, units, source_serial)
	if not source_kind.is_empty():
		return false
	if source_serial > 0:
		return _reclamation_production and not _reclamation_transfer.is_empty() and _reclamation_transfer.remaining == 0 and _expected_reclamation_receipt() == {"category": category, "units": units, "source_serial": source_serial}
	var capacity := _reclamation_capacity_inputs()
	return units <= int(capacity.allowance[category]) - reclamation.committed_output(category)

func _valid_reclamation_transfer(cargo: Dictionary) -> bool:
	var receipt := warehouse.receiving_handoff()
	var evidence := reclamation.export_in_flight()
	if receipt.get("source_kind") in ["material_return", "material_return_mixed"]:
		receipt = {} # Validated separately by the material return owners.
	if cargo.is_empty():
		return evidence.is_empty() and not receipt.has("source_serial")
	if not _reclamation_production or cargo.size() != 4 or cargo.get("category") not in Reclamation.CATEGORIES or not cargo.get("units") is int or cargo.units < 1 or cargo.units > 10 or not cargo.get("serial") is int or cargo.serial < 1 or not cargo.get("remaining") is int or cargo.remaining < 0 or cargo.remaining > RECLAMATION_TRANSIT_SECONDS:
		return false
	if evidence != {"category": cargo.category, "units": cargo.units, "serial": cargo.serial}:
		return false
	return not receipt.has("source_serial") or (cargo.remaining == 0 and receipt == {"category": cargo.category, "units": cargo.units, "source_serial": cargo.serial})

# Explicit test source at the terminal, not a gameplay material generator.
# Isolated powered intake fixture only. Real drone cargo bypasses this
# terminal. Reject a second staged lot; retain claimed units until handoff.
func stage_reclamation_return_for_scenario(category: String, units: int) -> bool:
	if not _reclamation_production or category not in Reclamation.CATEGORIES or units < 1 or units > RETURN_LOT_CAPACITY or not _reclamation_return.is_empty() or not reclamation.handoff_claim(Reclamation.IMP).is_empty():
		return false
	_reclamation_return = {"category": category, "units": units, "claim": {}}
	return true

func _reconcile_reclamation_return(allocation: Dictionary) -> void:
	if not _reclamation_return.claim.is_empty() or not _endpoint_supplied(Reclamation.IMP, reclamation.requested_kw(Reclamation.IMP), allocation):
		return
	var admitted := reclamation.begin_return(_reclamation_return.category, _reclamation_return.units)
	if admitted > 0:
		_reclamation_return.claim = reclamation.handoff_claim(Reclamation.IMP)

func _advance_reclamation_return() -> void:
	var ready := reclamation.ready_handoff(Reclamation.IMP)
	if ready.is_empty():
		return
	var claim := reclamation.handoff_claim(Reclamation.IMP)
	var matching: bool = not _reclamation_return.is_empty() and _reclamation_return.claim == claim and ready.category == _reclamation_return.category and ready.units <= _reclamation_return.units
	assert(matching, "Missing matching reclamation return source")
	if not matching:
		return
	var accepted := reclamation.accept_handoff(Reclamation.IMP, ready)
	assert(accepted, "Reclamation return identity changed during acceptance")
	if accepted:
		_reclamation_return.units -= ready.units
		_reclamation_return.claim = {}
		if _reclamation_return.units == 0:
			_reclamation_return = {}

func _contact_return_active(target: String) -> bool:
	var record: Dictionary = _recovered_contacts.get(target, {})
	return not record.is_empty() and record.phase != RECOVERED_ACCEPTED

func material_for_target(target: String) -> MaterialOrder:
	if emergency_material.target_id() == target:
		return emergency_material
	if _material_assignments.has(target):
		return _material_assignments[target]
	if material_order.target_id() == target:
		return material_order
	return null

func material_status_for(target: String) -> String:
	var cargo := material_for_target(target)
	return cargo.live_order_status() if cargo != null else ""

func _contact_return_reserved(target: String) -> bool:
	return material_status_for(target) == MaterialOrder.CARRIED

func _contact_return_slot_available(target: String) -> bool:
	# A target's prior removed assembly must unload before a new one
	# can be reserved. Unrelated targets and hopper capacity never block it.
	return not _contact_return_active(target)

# A successful replacement releases the removed assembly once, into
# the assigned drone's custody. LOGISTICS owns the actual itinerary.
func _recover_contact(target: String, mission: Dictionary, now: int) -> void:
	assert(target in Electrical.CONTACT_TARGETS and _contact_return_slot_available(target), "Missing reserved contact return position")
	_recovered_contacts[target] = {"order": mission.order, "drone": mission.drone, "completed_at": now,
		"remaining": Electrical.TIE_RECOVERED_UNITS, "phase": RECOVERED_DRONE, "accepted": 0, "diverted": 0}
	_index_active_contact_returns()

func _index_active_contact_returns() -> void:
	_active_contact_returns.clear()
	for target in Electrical.CONTACT_TARGETS:
		if _recovered_contacts.get(target, {}).get("phase") == RECOVERED_DRONE:
			_active_contact_returns.append(target)

func _advance_recovered_contacts() -> void:
	if _active_contact_returns.is_empty():
		return
	# Stable installed order makes simultaneous hopper admissions deterministic.
	var changed := false
	for target in _active_contact_returns:
		var record: Dictionary = _recovered_contacts[target]
		var mission := logistics.repair_mission_for(target, Logistics.RETURN_SECONDS)
		if mission.get("order") != record.order or mission.get("drone") != record.drone:
			continue
		# Passive hopper unloading, not a powered IMP-01 transaction.
		var deposited := reclamation.deposit_damaged_components(Electrical.TIE_REPAIR_CATEGORY, record.remaining)
		assert(not deposited.is_empty(), "Invalid identified damaged cargo")
		if deposited.is_empty():
			continue
		record.accepted = deposited.accepted
		record.diverted = deposited.diverted
		record.remaining = 0
		record.phase = RECOVERED_ACCEPTED
		changed = true
	if changed:
		_index_active_contact_returns()

# Collection is admitted after normal fulfillment and never reserves
# hopper capacity. Only one sortie can claim the installed dock source.
func _admit_dock_scrap(now: int) -> bool:
	if not _reclamation_production or warehouse.replacement_scrap_units() == 0:
		return false
	if not logistics.scrap_collection_mission().is_empty():
		return false
	var reserved: int = _delivery_scrap.units if _delivery_scrap.get("phase") == "PICKUP" else 0
	var units := mini(warehouse.replacement_scrap_units() - reserved, Warehouse.Inventory.HANDLER_CAPACITY)
	if units <= 0:
		return false
	var mission := logistics.request_scrap_collection(now, logistics_allocation())
	if mission.is_empty():
		return false
	_dock_scrap = {"order": mission.order, "drone": mission.drone, "started_at": now, "units": units, "phase": "PICKUP", "accepted": 0, "diverted": 0}
	return true

func _advance_delivery_return(now: int, cargo: MaterialOrder) -> void:
	if cargo != null and cargo.live_order_status() in [MaterialOrder.LOCAL_STAGED, MaterialOrder.LOCAL_CONSUMED]:
		var drone := cargo.cargo_drone()
		var mission := logistics.delivery_mission_for(drone)
		if not mission.is_empty() and not mission.has("delivery_route") and now == Logistics.mission_work_end(mission) + Logistics.DELIVERY_WAIT_SECONDS:
			var collect := cargo.live_order_status() == MaterialOrder.LOCAL_CONSUMED
			var chosen := logistics.select_delivery_return(drone, now, collect)
			assert(chosen, "Delivery return route lost its reserved endurance")
			if chosen and collect:
				_delivery_scrap = {"order": mission.order, "drone": drone, "started_at": now, "units": Warehouse.REPLACEMENT_UNITS, "phase": "PICKUP", "accepted": 0, "diverted": 0}
	if not _delivery_scrap.is_empty() and _delivery_scrap.phase != "UNLOADED":
		_advance_scrap_custody(_delivery_scrap, logistics.delivery_scrap_mission())

func _advance_dock_scrap() -> void:
	if not _dock_scrap.is_empty() and _dock_scrap.phase != "UNLOADED":
		_advance_scrap_custody(_dock_scrap, logistics.scrap_collection_mission())

func _advance_scrap_custody(record: Dictionary, mission: Dictionary) -> void:
	if mission.get("order") != record.order or mission.get("drone") != record.drone:
		return
	if mission.remaining == Logistics.SCRAP_RETURN_SECONDS and record.phase == "PICKUP":
		var collected := warehouse.take_replacement_scrap(record.units)
		assert(collected, "Missing dock scrap at physical pickup")
		if collected:
			record.phase = "CARRIED"
	elif mission.remaining == Logistics.RETURN_SECONDS and record.phase == "CARRIED":
		var deposited := reclamation.deposit_damaged_components(Warehouse.REPLACEMENT_CATEGORY, record.units)
		assert(not deposited.is_empty(), "Invalid identified dock scrap")
		if not deposited.is_empty():
			record.accepted = deposited.accepted
			record.diverted = deposited.diverted
			record.phase = "UNLOADED"

func _valid_dock_scrap(record: Dictionary, saved_logistics: Dictionary, now: int, combined: bool = false) -> bool:
	var active := logistics.delivery_scrap_mission() if combined else logistics.scrap_collection_mission()
	var pickup_seconds := Logistics.SERVICE_SECONDS if combined else Logistics.DISPATCH_SECONDS + Logistics.SERVICE_SECONDS
	var total_seconds := pickup_seconds + Logistics.SCRAP_RETURN_SECONDS
	if record.is_empty():
		return active.is_empty()
	if not _reclamation_production or record.size() != 7 or not record.get("order") is int or record.order < 1 or record.order >= saved_logistics.next_order or not record.get("drone") is String or not record.get("started_at") is int or record.started_at < SCENARIO_START_SECONDS or record.started_at > now:
		return false
	if not record.get("units") is int or record.units < 1 or record.units > Warehouse.Inventory.HANDLER_CAPACITY or record.units % Warehouse.REPLACEMENT_UNITS != 0 or not record.get("accepted") is int or not record.get("diverted") is int or record.accepted < 0 or record.diverted < 0 or record.accepted > record.units or record.diverted > record.units:
		return false
	if not record.drone.begins_with("RD-") or not record.drone.substr(3).is_valid_int():
		return false
	var serial := int(record.drone.substr(3))
	if serial < 1 or serial >= saved_logistics.bays[Logistics.REPAIR_BAY].next_serial or record.drone != "RD-%02d" % serial:
		return false
	if combined and record.units != Warehouse.REPLACEMENT_UNITS:
		return false
	var elapsed: int = now - record.started_at
	if elapsed < total_seconds:
		if active.get("order") != record.order or active.get("drone") != record.drone or active.get("started_at") != record.started_at:
			return false
	elif not active.is_empty():
		return false
	if elapsed < pickup_seconds:
		return record.get("phase") == "PICKUP" and record.accepted == 0 and record.diverted == 0 and warehouse.replacement_scrap_units() >= record.units
	if elapsed < total_seconds - Logistics.RETURN_SECONDS:
		return record.get("phase") == "CARRIED" and record.accepted == 0 and record.diverted == 0
	return record.get("phase") == "UNLOADED" and record.accepted + record.diverted == record.units

func _valid_reclamation_return(lot: Dictionary) -> bool:
	var claim := reclamation.handoff_claim(Reclamation.IMP)
	if lot.is_empty():
		return claim.is_empty()
	if not _reclamation_production or lot.size() != 3 or lot.get("category") not in Reclamation.CATEGORIES or not lot.get("units") is int or lot.units < 1 or lot.units > RETURN_LOT_CAPACITY or not lot.get("claim") is Dictionary:
		return false
	if lot.claim != claim:
		return false
	return claim.is_empty() or (claim.category == lot.category and claim.units <= lot.units)

func _reconcile_reclamation_receipt(allocation: Dictionary) -> bool:
	if _reclamation_transfer.is_empty() or int(_reclamation_transfer.remaining) > 0:
		return false
	# A canceled receipt restores the external claim immediately. A
	# different receipt (even identical category/quantity) is not ours.
	if _matching_reclamation_receipt():
		return false
	if not _endpoint_supplied(Warehouse.RECEIVING, warehouse.requested_kw(Warehouse.RECEIVING), allocation):
		return false
	return warehouse.begin_receipt(_reclamation_transfer.category, _reclamation_transfer.units, _reclamation_transfer.serial)

func _advance_reclamation_transfer(receipt_at_start: bool) -> void:
	if not _reclamation_transfer.is_empty():
		# Warehouse advance can complete an existing receipt but cannot
		# cancel or admit one. Only the matching interval-start reservation
		# disappearing during this call is physical acceptance.
		if receipt_at_start and warehouse.receiving_handoff().is_empty():
			var completed := reclamation.complete_export({"category": _reclamation_transfer.category, "units": _reclamation_transfer.units, "serial": _reclamation_transfer.serial})
			assert(completed, "Missing matching reclamation export evidence")
			if completed:
				_reclamation_transfer = {}
		elif int(_reclamation_transfer.remaining) > 0:
			_reclamation_transfer.remaining -= 1
	# Capture a newly released cargo only after advancing any old record.
	# The carrier spends its first travel second in the next interval.
	if not _reclamation_transfer.is_empty():
		return
	var ready := reclamation.ready_handoff(Reclamation.EXP)
	if ready.is_empty():
		return
	var released := reclamation.accept_handoff(Reclamation.EXP, ready)
	assert(released, "Reclamation export identity changed during release")
	if released:
		_reclamation_transfer = {"category": ready.category, "units": ready.units,
			"serial": ready.serial, "remaining": RECLAMATION_TRANSIT_SECONDS}

func reclamation_readings() -> Dictionary:
	var plant_supply := reclamation_allocation()
	var warehouse_supply := warehouse_allocation()
	var result := reclamation.readings(plant_supply, _reclamation_production)
	var capacity := _reclamation_capacity_inputs()
	var warehouse_reporting := warehouse.stock_reporting(warehouse_supply)
	for id in [Reclamation.RCL] + Reclamation.LINES:
		var observation := reclamation.admission_observation(id, capacity.stored, capacity.allowance, scenario_seconds(), plant_supply, _reclamation_production, warehouse_reporting)
		if not observation.is_empty():
			result.equipment[id]["admission"] = observation
	result["transfer"] = reclamation_transfer_reading()
	result["drone_returns"] = reclamation_drone_return_reading()
	return result

# Bounded installed contact and dock custody records, independent of IMP-01,
# MAT-01 and warehouse transport. No future load or completed delivery is
# presented as airborne stock. Repair bay reporting gates live routes.
func reclamation_drone_return_reading() -> Dictionary:
	var allocation := logistics_allocation()
	var result := {"reporting": logistics.service_reporting(Logistics.REPAIR_BAY, allocation)}
	if not result.reporting:
		return result
	var rows: Array[Dictionary] = []
	for target in Electrical.CONTACT_TARGETS:
		var record: Dictionary = _recovered_contacts.get(target, {})
		if record.get("phase") != RECOVERED_DRONE:
			continue
		var received: Dictionary = electrical.service_evidence(target).outcomes.get(Logistics.REPAIR, {})
		if received.get("order") == record.order and received.get("success", false):
			_append_drone_return(rows, record, Electrical.TIE_REPAIR_CATEGORY, int(record.remaining), false, allocation)
	for record in [_delivery_scrap, _dock_scrap]:
		if record.get("phase") in ["PICKUP", "CARRIED"]:
			_append_drone_return(rows, record, Warehouse.REPLACEMENT_CATEGORY, int(record.units), record.phase == "PICKUP", allocation)
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.remaining) < int(b.remaining) if a.remaining != b.remaining else String(a.drone) < String(b.drone))
	result["rows"] = rows
	# Derive recent overflow from the bounded retained physical receipts.
	# Simulation age, not UI entry or refresh, determines the short pulse.
	var diverted := 0
	var now := scenario_seconds()
	for target in Electrical.CONTACT_TARGETS:
		var record: Dictionary = _recovered_contacts.get(target, {})
		if record.get("phase") != RECOVERED_ACCEPTED:
			continue
		var received: Dictionary = electrical.service_evidence(target).outcomes.get(Logistics.REPAIR, {})
		if received.get("order") == record.order and received.get("success", false):
			diverted += _recent_scrap_diversion(record, int(record.completed_at) + Logistics.SCRAP_HANDOFF_SECONDS, now)
	for record in [_delivery_scrap, _dock_scrap]:
		if record.get("phase") != "UNLOADED":
			continue
		var pickup_seconds := Logistics.SERVICE_SECONDS if record == _delivery_scrap else Logistics.DISPATCH_SECONDS + Logistics.SERVICE_SECONDS
		diverted += _recent_scrap_diversion(record, int(record.started_at) + pickup_seconds + Logistics.SCRAP_HANDOFF_SECONDS, now)
	if diverted > 0:
		result["recent_diverted"] = diverted
	return result

# Twelve simulated seconds are sufficient for multiple passes through
# the existing route renderer even at accelerated simulation rates.
static func _recent_scrap_diversion(record: Dictionary, deposited_at: int, now: int) -> int:
	var age := now - deposited_at
	return int(record.get("diverted", 0)) if age >= 0 and age < 12 else 0

func _append_drone_return(rows: Array[Dictionary], record: Dictionary, category: String, units: int, awaiting_pickup: bool, allocation: Dictionary) -> void:
	var remaining := logistics.scrap_route_remaining(record.drone, record.order, allocation)
	if remaining <= Logistics.RETURN_SECONDS:
		return
	var until_deposit := remaining - Logistics.RETURN_SECONDS
	var phase := "AWAIT PICKUP" if awaiting_pickup else ("UNLOADING" if until_deposit <= Logistics.SERVICE_SECONDS else "IN TRANSIT")
	rows.append({"drone": record.drone, "category": category, "units": units,
		"carried": 0 if awaiting_pickup else units, "phase": phase, "remaining": until_deposit})

# Narrow shared endpoint-gated observation: no full plant/rack snapshots,
# no latent cargo when neither endpoint reports, no presentation clock.
func reclamation_transfer_reading() -> Dictionary:
	var export_demand := reclamation.requested_kw(Reclamation.EXP)
	var receiver_demand := warehouse.requested_kw(Warehouse.RECEIVING)
	var export_supplied: bool = export_demand > 0.0 and electrical.consumer_delivered_kw(Reclamation.EXP) + Reclamation.EPS >= export_demand
	var receiver_supplied: bool = receiver_demand > 0.0 and electrical.consumer_delivered_kw(Warehouse.RECEIVING) + Reclamation.EPS >= receiver_demand
	var result := {"reporting": export_supplied or receiver_supplied}
	if not result.reporting:
		return result
	result["phase"] = "IDLE"
	if _reclamation_transfer.is_empty():
		return result
	var remaining: int = _reclamation_transfer.remaining
	if remaining > 0:
		result.phase = "IN TRANSIT"
	elif not _matching_reclamation_receipt():
		result.phase = "WAIT RECEIPT"
	else:
		result.phase = "RECEIVING" if receiver_supplied else "RECEIPT PAUSED"
	result["category"] = _reclamation_transfer.category
	result["units"] = _reclamation_transfer.units
	result["remaining"] = remaining
	result["progress"] = 1.0 - float(remaining) / RECLAMATION_TRANSIT_SECONDS
	return result


func warehouse_readings() -> Dictionary:
	var allocation := warehouse_allocation()
	var result := warehouse.readings(allocation)
	var receiving: Dictionary = result.equipment[Warehouse.RECEIVING]
	var dispatch: Dictionary = result.equipment[Warehouse.DISPATCH]
	var mat_available := logistics.material_pickup_available(electrical.consumer_delivered_kw(Logistics.MATERIAL_PICKUP))
	var reclamation_in := reclamation_transfer_reading()
	if reclamation_in.get("phase") == "RECEIVING":
		if receiving.get("status") == "ACTIVE" and receiving.has("remaining"):
			reclamation_in["remaining"] = receiving.remaining
		else:
			reclamation_in["phase"] = "RECEIPT PAUSED"
	var returns_in := _warehouse_return_reading(mat_available, receiving)
	var shipment := _warehouse_dispatch_reading(mat_available, dispatch, result.racks)
	result["transfers"] = {"reclamation": reclamation_in, "returns": returns_in, "dispatch": shipment}
	# A carrier's destination claim and its matched receipt are the same
	# quantity. Local accepted inventory already includes the receipt.
	# External observations remain independently gated, and an unknown
	# lane makes the combined incoming commitment incomplete.
	if result.reporting:
		for rack in result.racks:
			rack["inbound_known"] = reclamation_in.reporting and returns_in.reporting
			if reclamation_in.reporting and reclamation_in.get("category") == rack.category and not _matching_reclamation_receipt():
				rack.inbound += int(reclamation_in.get("units", 0))
			if returns_in.reporting and not returns_in.get("receipt_claimed", false):
				rack.inbound += int(returns_in.get("counts", {}).get(rack.category, 0))
	return result

func _warehouse_return_reading(mat_available: bool, receiving: Dictionary) -> Dictionary:
	if not mat_available and not receiving.get("reporting", false):
		return {"reporting": false}
	var record := return_material.reading()
	var receipt_claimed := return_material.matching_receipt(warehouse)
	if record.is_empty() and not material_order.is_repair_order() and material_order.live_order_status() in [MaterialOrder.RETURN_PREPARE, MaterialOrder.RETURN_TRANSIT, MaterialOrder.RETURN_RECEIVE]:
		record = material_order.reading()
		receipt_claimed = material_order.matching_receipt(warehouse)
	if record.is_empty():
		return {"reporting": true, "phase": "IDLE"}
	# Only the remote source can report preparation before carrier release.
	if record.phase == MaterialOrder.RETURN_PREPARE and not mat_available:
		return {"reporting": false}
	var counts: Dictionary = record.get("counts", {record.category: record.units}).duplicate()
	var phase: String = record.phase
	var result := {"reporting": true, "phase": phase, "units": int(record.units), "counts": counts, "receipt_claimed": receipt_claimed}
	if phase == MaterialOrder.RETURN_PREPARE:
		result["remaining"] = int(record.get("remaining", 0))
	elif phase == MaterialOrder.RETURN_TRANSIT:
		result["phase"] = "IN TRANSIT"
		result["remaining"] = int(record.get("remaining", 0))
	elif receipt_claimed:
		result["phase"] = "RECEIVING" if receiving.get("status") == "ACTIVE" else "RECEIPT PAUSED"
		if receiving.get("status") == "ACTIVE" and receiving.has("remaining"):
			result["remaining"] = receiving.remaining
	else:
		result["phase"] = "AWAIT RECEIPT"
	return result

func _warehouse_dispatch_reading(mat_available: bool, dispatch: Dictionary, racks: Array) -> Dictionary:
	if not mat_available and not dispatch.get("reporting", false):
		return {"reporting": false}
	var record := material_order.reading()
	if record.is_empty() or record.phase not in [MaterialOrder.WAIT, MaterialOrder.PREPARE, MaterialOrder.TRANSIT, MaterialOrder.RECEIVE]:
		return {"reporting": true, "phase": "IDLE"}
	var phase: String = record.phase
	var result := {"reporting": true, "phase": phase, "category": record.category, "units": int(record.units)}
	if phase in [MaterialOrder.WAIT, MaterialOrder.PREPARE]:
		for rack in racks:
			if rack.category != record.category or not rack.available:
				continue
			result["committed"] = int(rack.outbound_committed)
			if not dispatch.get("reporting", false):
				result.phase = "DISPATCH UNAVAIL."
			elif phase == MaterialOrder.WAIT:
				var outstanding := maxi(0, int(record.units) - int(rack.outbound_committed))
				if outstanding == 0:
					result.phase = "AWAIT RELEASE"
				elif not rack.accessible:
					result.phase = "ACCESS BLOCKED"
				elif int(rack.available_stock) < outstanding:
					result.phase = "AWAIT STOCK"
				elif int(dispatch.get("space", 0)) < outstanding:
					result.phase = "STAGING FULL"
				else:
					result.phase = "AWAIT HANDLER"
		if phase == MaterialOrder.PREPARE:
			if dispatch.get("status") == "BLOCKED":
				result.phase = "TRANSFER PAUSED"
			elif not mat_available and int(dispatch.get("remaining", -1)) == 0:
				result.phase = "AWAIT MAT-01"
			elif dispatch.get("status") == "ACTIVE" and dispatch.has("remaining") and int(dispatch.remaining) > 0:
				result["remaining"] = dispatch.remaining
			elif int(dispatch.get("remaining", -1)) == 0:
				result.phase = "AWAIT RELEASE"
	elif phase == MaterialOrder.TRANSIT:
		result["committed"] = int(record.units)
		result["remaining"] = int(record.remaining)
	else:
		result["committed"] = int(record.units)
		result.phase = "RECEIVING" if mat_available else "AWAIT RECEIPT"
		if mat_available and record.has("remaining"):
			result["remaining"] = record.remaining
	return result

func logistics_readings() -> Dictionary:
	var result := logistics.service_readings(logistics_allocation(), scenario_seconds(), routine_service_targets())
	result.material = logistics_material_reading()
	result["operations"] = _service_operations_reading(result)
	result.operations["local_install"] = _service_delivery_observation(result.bays[Logistics.REPAIR_BAY])
	return result

# The delivery's installed route belongs to the mission owner; knowledge of
# a successful local handoff comes only from the actual dock reporting path.
# One focused local observation, not a scan of all equipment.
func _service_delivery_observation(repair: Dictionary) -> String:
	var cargo := material_for_target(Warehouse.REPLACEMENT_TARGET)
	if cargo == null:
		return "IDLE"
	var local := warehouse.local_inspection_reading(Warehouse.REPLACEMENT_TARGET, warehouse_allocation())
	if not local.get("reporting", false):
		return "UNCONFIRMED"
	var status := cargo.live_order_status()
	if status not in [MaterialOrder.LOCAL_STAGED, MaterialOrder.LOCAL_CONSUMED]:
		return "NO INSTALLATION"
	if repair.available:
		for row in repair.slots:
			if row.get("phase") != "ROUTE PENDING" or row.id != cargo.cargo_drone():
				continue
			var mission := logistics.delivery_mission_for(row.id)
			if not mission.is_empty():
				row["phase"] = "INSTALL WAIT"
				row["phase_remaining"] = maxi(0, Logistics.mission_work_end(mission) + Logistics.DELIVERY_WAIT_SECONDS - scenario_seconds())
	if status == MaterialOrder.LOCAL_CONSUMED:
		return "COMPLETE"
	return "INSTALLING" if local.get("maintenance", {}).get("phase") == "REPAIR" and warehouse.local_coverage(Warehouse.REPLACEMENT_TARGET) else "WAITING"

# Bounded projection of the existing roster and authorization queue. A job
# committed to an outbound shipment is still queued until drone pickup.
# The counters do not include returning drones or claim an unreceived result.
func _service_operations_reading(reading: Dictionary) -> Dictionary:
	var summary := {}
	var schedule: Dictionary = reading.schedule
	if schedule.get("available", false):
		summary["routine"] = schedule.routine
		summary["overdue"] = schedule.overdue
		summary["targets"] = schedule.targets
	var inspection: Dictionary = reading.bays[Logistics.INSPECTION_BAY]
	var repair: Dictionary = reading.bays[Logistics.REPAIR_BAY]
	summary["reporting_bays"] = int(inspection.available) + int(repair.available)
	# Queued intent without a shipment is station-owned; the combined
	# waiting count is unknown if actual MAT custody is not reportable.
	if reading.material.has("lanes"):
		var queued := repair_jobs.waiting_jobs().size()
		for job in repair_jobs.bound_jobs():
			if not job.superseded and material_order.includes_job(job.id) and not material_order.allocation_canceled(job.id):
				queued += 1
		summary["queued"] = queued
	if repair.available:
		var active := 0
		var emergency := 0
		var scrap := 0
		for row in repair.slots:
			var operation: String = row.get("operation", "")
			if operation in [Logistics.REPAIR, "DELIVERY"] and row.has("work_remaining"):
				active += 1
			if row.get("supply_source", Logistics.SOURCE_ORDINARY) != Logistics.SOURCE_ORDINARY:
				emergency += 1
			if operation == Logistics.COLLECT_SCRAP or row.get("phase", "") in ["SCRAP PICKUP", "TO HOPPER", "HOPPER WORK"]:
				scrap += 1
		summary["active"] = active
		summary["emergency"] = emergency
		summary["scrap"] = scrap
	return summary

# Equipment-facing observed status, not authoritative fleet or fault state.
# Only request for the active instrument or command boundary.
func routine_service_targets() -> Array:
	var targets: Array = Electrical.CONTACT_TARGETS + warehouse.routine_external_targets() + reclamation.routine_external_targets()
	# This continuous outage has its own prioritized shared targeted work.
	# Avoid repeating routine coverage while its diagnosis is unresolved.
	if not _rcl_investigation.is_empty():
		targets.erase(Reclamation.RCL)
	return targets

func equipment_service_authorization(kind: String, target: String, now: int) -> bool:
	if target in Reclamation.IDS:
		if target == Reclamation.RCL and kind == Logistics.INSPECT and not _rcl_investigation.is_empty():
			return true
		return reclamation.service_authorization(kind, target, now)
	if target in Electrical.CONTACT_TARGETS:
		return electrical.service_authorization(kind, target, now) and (kind != Logistics.REPAIR or (material_order.can_pickup(repair_jobs.job_for(target), electrical.contact_repair_requirement(target)) and _contact_return_slot_available(target) and logistics.material_pickup_available(electrical.consumer_delivered_kw(Logistics.MATERIAL_PICKUP))))
	return warehouse.service_authorization(kind, target, now)

# A repair request authorizes fulfillment, not immediate drone assignment.
# Pending reports and conflicting work still pass the shared scheduler check.
func contact_repair_order_availability(target: String) -> Dictionary:
	if target not in Electrical.CONTACT_TARGETS:
		return {"available": false, "reason": "UNSUPPORTED CONTACT"}
	if not repair_jobs.can_authorize(target):
		return {"available": false, "reason": "REPAIR JOB ACTIVE OR QUEUE FULL"}
	if not _reclamation_production:
		return {"available": false, "reason": "MATERIAL FULFILLMENT UNAVAILABLE"}
	var available := logistics.service_planning_availability(Logistics.REPAIR, target, scenario_seconds(), logistics_allocation(), electrical.service_authorization)
	if not available.available:
		return available
	var requirement := electrical.contact_repair_requirement(target)
	if requirement.is_empty():
		return {"available": false, "reason": "EQUIPMENT NOT AUTHORIZED"}
	return available

func tie_repair_order_availability() -> Dictionary:
	return contact_repair_order_availability(Electrical.TIE_SERVICE_TARGET)

func _repair_requirement(target: String) -> Dictionary:
	if target in Electrical.CONTACT_TARGETS:
		return electrical.contact_repair_requirement(target)
	if target == Warehouse.REPLACEMENT_TARGET:
		return warehouse.replacement_requirement()
	return {}

func _repair_procedure(target: String) -> String:
	if target in Electrical.CONTACT_TARGETS:
		return RepairJobs.CONTACT
	if target == Warehouse.REPLACEMENT_TARGET:
		return RepairJobs.DRIVE
	return ""

func _job_matches_requirement(job: Dictionary, requirement: Dictionary) -> bool:
	return not requirement.is_empty() and job.category == requirement.get("category") and job.units == requirement.get("units") and job.get("occurrence", 0) == requirement.get("occurrence", 0) and job.procedure == requirement.get("procedure", job.procedure) and job.diagnosis_at <= int(requirement.get("diagnosis_at", -1))

func _authorize_repair_job(target: String, requirement: Dictionary) -> int:
	return repair_jobs.authorize(target, _repair_procedure(target), requirement.category, requirement.units, requirement.diagnosis_at, scenario_seconds(), false, int(requirement.get("occurrence", 0)))

# One aggregate outbound shipment, independent singleton mission custody.
# Retire only authorizations whose last physical/report obligation ended.
func _retire_released_repair_job() -> void:
	if not repair_jobs.has_jobs():
		return
	for target in _material_assignments.keys():
		var cargo: MaterialOrder = _material_assignments[target]
		if not cargo.has_order():
			_material_assignments.erase(target)
	for job in repair_jobs.bound_jobs():
		if material_order.includes_job(job.id) or emergency_material.includes_job(job.id):
			continue
		var cargo: MaterialOrder = _material_assignments.get(job.target)
		if cargo == null or not cargo.includes_job(job.id):
			repair_jobs.retire(job.id)

# Select warehouse destinations before loading. A temporary receiving
# fault or full container is backpressure, not strategic overflow.
func _drone_holds_unused_cargo(drone: String) -> bool:
	for cargo: MaterialOrder in _material_assignments.values():
		if cargo.live_order_status() == MaterialOrder.RETURN_WAIT and cargo.cargo_drone() == drone:
			return true
	return false

func _drain_return_source(source: MaterialOrder, jobs: Array[Dictionary], now: int) -> void:
	for candidate in source.return_candidates():
		var category: String = candidate.category
		var allowance := int(_reclamation_capacity_inputs().allowance[category]) - reclamation.committed_output(category)
		var plan := return_material.admission(category, candidate.units, allowance)
		if plan.is_empty():
			continue
		var fresh: bool = plan.restock > 0 and not return_material.has_order()
		var serial := material_order.next_serial() if fresh else return_material.lot_serial()
		if fresh and serial >= MaterialOrder.SERIAL_LIMIT:
			continue
		var accepted := return_material.admit(category, candidate.units, allowance, serial, now)
		assert(accepted, "Validated return destination admission failed")
		if not accepted:
			continue
		if fresh:
			material_order.advance_serial_to(serial + 1)
		var released := source.release_return_allocation(candidate.job_id, jobs)
		assert(released, "Admitted return lost reciprocal source custody")
		var retired := repair_jobs.retire(candidate.job_id)
		assert(retired, "Unloaded return lost its original authorization")

func _admit_parked_material_return(now: int) -> void:
	# Do not mix the isolated legacy no-repair transfer with real returns.
	if material_order.has_order() and not material_order.is_repair_order():
		return
	var jobs := repair_jobs.bound_jobs()
	_drain_return_source(material_order, jobs, now)
	for job in jobs:
		var cargo: MaterialOrder = _material_assignments.get(job.target)
		if cargo == null or not cargo.includes_job(job.id) or cargo.live_order_status() != MaterialOrder.RETURN_WAIT:
			continue
		_drain_return_source(cargo, jobs, now)
		if not cargo.has_order():
			_material_assignments.erase(job.target)

func _reconcile_repair_jobs(now: int, warehouse_supply: Dictionary) -> void:
	if not repair_jobs.has_jobs():
		return
	_retire_released_repair_job()
	_admit_parked_material_return(now)
	var available := {}
	for job in repair_jobs.waiting_jobs():
		var requirement := _repair_requirement(job.target)
		if not _job_matches_requirement(job, requirement):
			repair_jobs.retire(job.id)
			continue
		if not material_order.has_order() and not available.has(job.category):
			available[job.category] = warehouse.ordinary_shipment_available(job.category, warehouse_supply, now)
	if material_order.has_order():
		return
	var selected := repair_jobs.plan_shipment(available, MaterialOrder.MAX_UNITS)
	if selected.is_empty():
		return
	var ids: Array = []
	for job in selected:
		var requirement := _repair_requirement(job.target)
		job.diagnosis_at = requirement.diagnosis_at
		ids.append(job.id)
	if material_order.begin_shipment(selected, warehouse):
		var linked := repair_jobs.bind_shipment(ids, material_order.lot_serial())
		assert(linked, "Repair shipment lost its authorization manifest")

func request_contact_repair_order(target: String) -> bool:
	if not contact_repair_order_availability(target).available:
		return false
	var id := _authorize_repair_job(target, electrical.contact_repair_requirement(target))
	if id <= 0:
		return false
	_reconcile_repair_jobs(scenario_seconds(), warehouse_allocation())
	return true

func request_tie_repair_order() -> bool:
	return request_contact_repair_order(Electrical.TIE_SERVICE_TARGET)

# Only a real authorized, staged order may initiate a sortie. No drone is
# held while awaiting stock or supply. Revalidate received diagnosis at pickup.
# Separate explicit operator authorization; never a fallback selected by
# ordinary fulfillment. No supply, rack accessibility or MAT-01 requirement.
func handler_material_availability(emergency: bool) -> Dictionary:
	if not _reclamation_production:
		return {"available": false, "reason": "MATERIAL FULFILLMENT UNAVAILABLE"}
	var requirement := warehouse.replacement_requirement()
	if requirement.is_empty():
		return {"available": false, "reason": "NO LOCAL REPLACEMENT DIAGNOSIS"}
	var target := Warehouse.REPLACEMENT_TARGET
	var source := material_order.emergency_source(requirement.category, requirement.units, warehouse) if emergency else Logistics.SOURCE_ORDINARY
	if emergency:
		if emergency_material.has_order() or not repair_jobs.can_authorize_emergency(target) or material_order.next_serial() >= MaterialOrder.SERIAL_LIMIT:
			return {"available": false, "reason": "EMERGENCY CHANNEL ACTIVE OR EXHAUSTED"}
		var ordinary_assignment: MaterialOrder = _material_assignments.get(target)
		if ordinary_assignment != null and ordinary_assignment.live_order_status() != MaterialOrder.RETURN_WAIT:
			return {"available": false, "reason": "TARGET ALREADY ASSIGNED"}
		if not emergency_material.can_begin_emergency(target, requirement.category, requirement.units, warehouse, source, true):
			return {"available": false, "reason": "EMERGENCY SUPPLY UNAVAILABLE"}
	else:
		if not repair_jobs.can_authorize(target):
			return {"available": false, "reason": "REPAIR JOB ACTIVE OR QUEUE FULL"}
	return logistics.emergency_service_availability(target, scenario_seconds(), logistics_allocation(), _handler_delivery_authorization, source) if emergency else logistics.service_planning_availability(Logistics.REPAIR, target, scenario_seconds(), logistics_allocation(), _handler_delivery_authorization)

func _handler_delivery_authorization(kind: String, target: String, _now: int) -> bool:
	return kind == Logistics.REPAIR and target == Warehouse.REPLACEMENT_TARGET and not warehouse.replacement_requirement().is_empty()

func request_handler_material(emergency: bool) -> Dictionary:
	if not handler_material_availability(emergency).available:
		return {}
	var requirement := warehouse.replacement_requirement()
	var target := Warehouse.REPLACEMENT_TARGET
	if not emergency:
		var id := _authorize_repair_job(target, requirement)
		if id <= 0:
			return {}
		_reconcile_repair_jobs(scenario_seconds(), warehouse_allocation())
		return {"planned": true, "job_id": id}
	var existing := repair_jobs.job_for(target)
	var source := material_order.emergency_source(requirement.category, requirement.units, warehouse)
	var assigned := logistics.request_service(Logistics.REPAIR, target, scenario_seconds(), logistics_allocation(), _handler_delivery_authorization, true, true, source)
	if assigned.is_empty():
		return {}
	# A successful launch supersedes only this procedure's ordinary
	# authorization. A committed allocation retains its old identity
	# and physical return obligation, never becomes emergency cargo.
	var id := 0
	if not existing.is_empty():
		if existing.lot_serial == 0:
			id = existing.id
		elif material_order.includes_job(existing.id):
			if not material_order.is_shared_shipment() and material_order.can_cancel_uncommitted(warehouse):
				var released := material_order.cancel_uncommitted(warehouse)
				assert(released)
				id = existing.id
			else:
				var canceled := material_order.allocation_canceled(existing.id) or material_order.cancel_allocation(existing.id, warehouse)
				assert(canceled)
				# Cancellation may have released the entire uncommitted lot.
				if not material_order.includes_job(existing.id):
					id = existing.id
				else:
					var superseded := repair_jobs.supersede(existing.id)
					assert(superseded)
		elif _material_assignments.has(target) and _material_assignments[target].live_order_status() == MaterialOrder.RETURN_WAIT:
			var superseded := repair_jobs.supersede(existing.id)
			assert(superseded)
	if id > 0:
		var converted := repair_jobs.convert_to_emergency(id)
		assert(converted)
	else:
		id = repair_jobs.authorize(target, _repair_procedure(target), requirement.category, requirement.units, requirement.diagnosis_at, scenario_seconds(), true)
	assert(id > 0, "Validated emergency authorization lost its job identity")
	# The shared serial space remains owned by the ordinary coordinator.
	emergency_material.advance_serial_to(material_order.next_serial())
	var bound := emergency_material.begin_emergency(target, requirement.category, requirement.units, requirement.diagnosis_at, warehouse, assigned, id, true)
	assert(bound, "Validated emergency delivery lost its material authorization")
	material_order.advance_serial_to(emergency_material.next_serial())
	var linked := repair_jobs.bind(id, emergency_material.lot_serial()) if bound else false
	assert(linked, "Emergency delivery lost reciprocal job identity")
	if not linked:
		return {}
	assigned["job_id"] = id
	return assigned

func _extract_emergency_material(target: String, mission: Dictionary) -> bool:
	return target == Warehouse.REPLACEMENT_TARGET and emergency_material.target_id() == target and emergency_material.extract_emergency(warehouse, mission)

# Fleet admission remains the real owner boundary, including target
# conflicts, reporting, readiness, endurance and recovered-contact space.
func _request_staged_allocation(job: Dictionary, now: int) -> Dictionary:
	var target: String = job.target
	if job.get("superseded", false) or job.get("emergency", false) or emergency_material.target_id() == target or _material_assignments.has(target) or not logistics.material_pickup_available(electrical.consumer_delivered_kw(Logistics.MATERIAL_PICKUP)):
		return {}
	var local_delivery := target == Warehouse.REPLACEMENT_TARGET
	var authorization := _handler_delivery_authorization if local_delivery else equipment_service_authorization
	var assigned := logistics.request_service(Logistics.REPAIR, target, now, logistics_allocation(), authorization, false, local_delivery)
	if not assigned.is_empty():
		# Launch changes docked charging demand. Resolve actual supply
		# before another allocation can depart at this same boundary.
		var accepted := electrical.set_consumer_requests(_power_requests(false))
		assert(accepted, "Invalid parallel dispatch demand")
	return assigned

func _reconcile_material_repair(now: int) -> bool:
	if not material_order.is_repair_order():
		return false
	var jobs := repair_jobs.bound_jobs()
	var changed := false
	for job in jobs:
		if material_order.includes_job(job.id) and not _job_matches_requirement(job, _repair_requirement(job.target)):
			changed = material_order.cancel_allocation(job.id, warehouse) or changed
	if not material_order.has_order() or material_order.live_order_status() != MaterialOrder.STAGED:
		return changed
	var allocated := material_order.dispatch_allocations(jobs, _repair_requirement, _request_staged_allocation.bind(now), warehouse)
	for record in allocated:
		var target: String = record.target
		assert(not _material_assignments.has(target), "Ordinary pickup must transfer unique custody")
		var linked := repair_jobs.bind(record.job_id, record.serial)
		assert(linked, "Assigned allocation lost reciprocal job identity")
		var cargo := MaterialOrder.new()
		cargo.adopt_assignment(record)
		_material_assignments[target] = cargo
	return changed or not allocated.is_empty()

func _acquire_equipment_finding(target: String, now: int) -> Variant:
	if target in Reclamation.IDS:
		return reclamation.acquire_service_finding(target, now)
	if target in Electrical.CONTACT_TARGETS:
		return electrical.acquire_contact_evidence(target, now)
	return warehouse.acquire_service_finding(target, now)

func _receive_equipment_inspection(report: Dictionary) -> bool:
	if report.get("target") in Reclamation.IDS:
		return reclamation.receive_service_inspection(report)
	return electrical.receive_service_inspection(report) if report.get("target") in Electrical.CONTACT_TARGETS else warehouse.receive_service_inspection(report)

func _complete_equipment_repair(target: String, now: int) -> bool:
	var cargo := material_for_target(target)
	if target == Warehouse.REPLACEMENT_TARGET and cargo != null and cargo.live_order_status() == MaterialOrder.CARRIED:
		var mission := logistics.repair_mission_for(target)
		var requirement := warehouse.replacement_requirement()
		var delivered := cargo.matches_requirement(requirement) and cargo.work_authorized(target, requirement.diagnosis_at, mission) and warehouse.accept_local_replacement(requirement.diagnosis_at)
		if delivered:
			cargo.local_delivery_accepted()
		else:
			cargo.finish_work(false)
		return delivered
	if target in Reclamation.IDS:
		return reclamation.complete_service_repair(target, now, now - Logistics.DISPATCH_SECONDS - Logistics.SERVICE_SECONDS)
	if target in Electrical.CONTACT_TARGETS:
		var mission := logistics.repair_mission_for(target)
		if cargo == null or cargo.live_order_status() != MaterialOrder.CARRIED or mission.get("drone") != cargo.cargo_drone():
			return false
		var requirement := electrical.contact_repair_requirement(target)
		# The cargo's reciprocal job carries the original occurrence through
		# the shared shipment and assigned mission. Revalidate receipt and
		# actual physical occurrence separately; a new equal-cost weld is
		# never a substitute. Fresher evidence of the same weld is allowed.
		var job := repair_jobs.job_for(target)
		var acquired_at: int = cargo.export_state().order.diagnosis_at
		var success: bool = not job.is_empty() and cargo.job_id() == job.id and _job_matches_requirement(job, requirement) and cargo.matches_requirement(requirement) and cargo.work_authorized(target, acquired_at, mission) and electrical.complete_contact_replacement(target, job.occurrence)
		if success:
			_recover_contact(target, mission, now)
		cargo.finish_work(success)
		return success
	return warehouse.complete_service_repair(target, now)

func _receive_equipment_outcome(report: Dictionary) -> bool:
	if report.get("target") in Reclamation.IDS:
		return reclamation.receive_service_outcome(report)
	if report.get("target") in Electrical.CONTACT_TARGETS:
		var accepted := electrical.receive_service_outcome(report)
		if accepted:
			var cargo := material_for_target(report.target)
			if cargo != null:
				cargo.receive_outcome(report)
		return accepted
	return warehouse.receive_service_outcome(report)

func _equipment_service_evidence(target: String) -> Dictionary:
	if target in Reclamation.IDS:
		return reclamation.service_evidence(target)
	return electrical.service_evidence(target) if target in Electrical.CONTACT_TARGETS else warehouse.service_evidence(target)

# Cancellation is a preview of the existing custody-preserving operation.
# An accepted click must still identify the same ordinary authorization.
func repair_cancellation_availability(target: String) -> Dictionary:
	var job := repair_jobs.job_for(target)
	if job.is_empty() or job.emergency:
		return {}
	var result := {"available": false, "reason": "ALREADY ASSIGNED", "job_id": job.id}
	if job.lot_serial == 0:
		result.available = true
		result.reason = ""
	elif material_order.includes_job(job.id):
		if not logistics.material_pickup_available(electrical.consumer_delivered_kw(Logistics.MATERIAL_PICKUP)):
			result.reason = "MATERIAL STATUS UNCONFIRMED"
		elif material_order.allocation_canceled(job.id):
			result.reason = "RETURN REQUIRED"
		elif material_order.live_order_status() in [MaterialOrder.WAIT, MaterialOrder.PREPARE, MaterialOrder.TRANSIT, MaterialOrder.RECEIVE, MaterialOrder.STAGED]:
			result.available = true
			result.reason = ""
	return result

# Only independently reported rack/dispatch observations support a specific
# stock/access explanation. Otherwise retain a truthful broad wait reason.
func _observed_material_wait(job: Dictionary, material: Dictionary) -> String:
	var phase: String = material.get("phase", "")
	if phase == "QUEUED" and material_order.has_order():
		return "OUTBOUND CHANNEL OCCUPIED" if logistics.material_pickup_available(electrical.consumer_delivered_kw(Logistics.MATERIAL_PICKUP)) else "MATERIAL STATUS UNCONFIRMED"
	if phase in ["QUEUED", MaterialOrder.WAIT]:
		var observed := warehouse.readings(warehouse_allocation())
		for rack in observed.racks:
			if rack.category != job.category:
				continue
			if not rack.available:
				return "STOCK UNCONFIRMED"
			if not rack.accessible:
				return "RACK ACCESS BLOCKED"
			if rack.stored < job.units:
				return "INSUFFICIENT STOCK"
		var dispatch: Dictionary = observed.equipment.get(Warehouse.DISPATCH, {})
		if not dispatch.get("reporting", false):
			return "DISPATCH UNAVAILABLE"
		if dispatch.get("status") == "FAULT":
			return "DISPATCH FAULT"
		return "AWAITING WAREHOUSE HANDLING"
	if phase == MaterialOrder.RECEIVE:
		return "AWAITING MAT-01 RECEIPT"
	if phase == MaterialOrder.STAGED:
		return "AWAITING DRONE PICKUP"
	return ""

# Alert navigation is a presentation projection of the established incident.
# Do not alter the persisted alert identity/route in existing format-55 saves.
func operator_alert_readings() -> Array[Dictionary]:
	var result := alerts.readings()
	for record in result:
		if record.source == "station" and record.id == "RCL_TELEMETRY":
			record.destination = {"system": "logistics", "instrument": "maintenance", "equipment": Reclamation.RCL}
	return result

func equipment_service_reading(target: String) -> Dictionary:
	var evidence := _equipment_service_evidence(target)
	if evidence.is_empty():
		return {}
	var reading := logistics.target_service_reading(target, scenario_seconds(), logistics_allocation(), equipment_service_authorization, routine_service_targets())
	if reading.is_empty():
		return {}
	reading["outcomes"] = evidence.outcomes
	if target in Electrical.CONTACT_TARGETS:
		reading.actions.REPAIR = contact_repair_order_availability(target)
		var requirement := electrical.contact_repair_requirement(target)
		if not requirement.is_empty():
			reading["material_requirement"] = {"category": requirement.category, "units": requirement.units}
	var job := repair_jobs.job_for(target)
	var assigned_cargo: MaterialOrder = emergency_material if emergency_material.target_id() == target else _material_assignments.get(target)
	if assigned_cargo != null:
		var delivered := electrical.consumer_delivered_kw(Logistics.MATERIAL_PICKUP)
		if logistics.material_pickup_available(delivered):
			reading["material_order"] = assigned_cargo.reading(logistics.service_reporting(Logistics.REPAIR_BAY, logistics_allocation()))
		else:
			reading["material_order"] = {"phase": "MATERIAL STATUS UNCONFIRMED"}
	elif material_order.target_id() == target and material_order.is_repair_order():
		var material := logistics_material_reading()
		reading["material_order"] = material.get("order", {"phase": "MATERIAL STATUS UNCONFIRMED"})
	if not job.is_empty():
		if job.lot_serial == 0:
			# Accepted operator intent, not hidden progress or equipment truth.
			reading["material_order"] = {"phase": "QUEUED", "category": job.category, "units": job.units}
		elif assigned_cargo == null and material_order.includes_job(job.id) and material_order.is_shared_shipment():
			var material := logistics_material_reading()
			var phase: String = material.get("order", {}).get("phase", "MATERIAL STATUS UNCONFIRMED")
			if job.id in material.get("order", {}).get("canceled_jobs", []):
				phase = "RETURN REQUIRED"
			reading["material_order"] = {"phase": phase, "category": job.category, "units": job.units}
	if target in Reclamation.IDS:
		var assessment := reclamation.service_assessment(target)
		reading["condition"] = assessment.condition
		reading["assessment"] = assessment
		reading["local_inspection"] = reclamation.local_inspection_reading(target, reclamation_allocation())
		if target != Reclamation.RCL or reading.local_inspection.reporting:
			reading["local_coverage"] = reclamation.local_coverage(target)
		if target == Reclamation.RCL:
			reading["investigation"] = rcl_investigation_reading()
	elif target not in Electrical.CONTACT_TARGETS:
		if target == Warehouse.REPLACEMENT_TARGET:
			var requirement := warehouse.replacement_requirement()
			if not requirement.is_empty():
				reading.actions.REPAIR = handler_material_availability(false)
				reading.actions.EMERGENCY = handler_material_availability(true)
				reading["material_requirement"] = {"category": requirement.category, "units": requirement.units}
		var assessment := warehouse.service_assessment(target)
		reading["condition"] = assessment.condition
		reading["assessment"] = assessment
		reading["local_coverage"] = warehouse.local_coverage(target)
		reading["local_inspection"] = warehouse.local_inspection_reading(target, warehouse_allocation())
	# External history remains separate from the owner's combined assessment.
	reading["external_last"] = evidence.get("last", {}).duplicate()
	reading["external_due_applicable"] = target in routine_service_targets()
	var cancel := repair_cancellation_availability(target)
	if not cancel.is_empty():
		reading.actions["CANCEL"] = cancel
	if not job.is_empty():
		reading["repair_job"] = {"id": job.id, "procedure": job.procedure, "units": job.units, "category": job.category, "emergency": job.emergency}
		reading["material_wait"] = _observed_material_wait(job, reading.get("material_order", {}))
	# Equipment specification is stable even if local telemetry is absent.
	if target in Reclamation.IDS:
		reading["integrated_owner"] = target
	elif target in Warehouse.LOCAL_TARGETS:
		reading["integrated_owner"] = target if target in Warehouse.DOCKS else Warehouse.dock_for_handler(target)
	reading["now"] = scenario_seconds()
	reading["epoch_unix"] = _epoch_unix
	return reading

# The overview needs only service travel and fleet counts, not the full
# supervision instrument or inspection roster.
func logistics_traffic_readings() -> Dictionary:
	var service_power := logistics_allocation()
	var result := logistics.traffic_readings(service_power)
	result["stock_transfer"] = reclamation_transfer_reading()
	# Only endpoints and bounded carrier records, no full warehouse or
	# service-center instrument snapshot on overview publications.
	var mat_available := logistics.material_pickup_available(float(service_power[Logistics.MATERIAL_PICKUP]))
	var warehouse_power := warehouse_allocation()
	var dispatch_supplied := _endpoint_supplied(Warehouse.DISPATCH, warehouse.requested_kw(Warehouse.DISPATCH), warehouse_power)
	var receiver_supplied := _endpoint_supplied(Warehouse.RECEIVING, warehouse.requested_kw(Warehouse.RECEIVING), warehouse_power)
	var supply := material_order.reading()
	var returns := return_material.reading()
	if returns.is_empty() and not material_order.is_repair_order() and supply.get("phase") in [MaterialOrder.RETURN_PREPARE, MaterialOrder.RETURN_TRANSIT, MaterialOrder.RETURN_RECEIVE]:
		returns = supply
	result["supply_transfer"] = _overview_carrier(supply, false, dispatch_supplied or mat_available, mat_available)
	result["return_transfer"] = _overview_carrier(returns, true, mat_available or receiver_supplied, warehouse.receiving_work_active(warehouse_power) and (return_material.matching_receipt(warehouse) or material_order.matching_receipt(warehouse)))
	var scrap := reclamation_drone_return_reading()
	result["scrap_returns"] = scrap
	# Only physical custody observations authorize the scrap glyph.
	var carried := {}
	for row in scrap.get("rows", []):
		if row.carried > 0:
			carried[row.drone] = true
	var visible_travel: Array[Dictionary] = []
	for leg in result.travel:
		var cargo: MaterialOrder = material_for_target(str(leg.get("target", ""))) if leg.has("target") else null
		var loaded: bool = cargo != null and cargo.cargo_drone() == leg.get("drone") and cargo.live_order_status() in [MaterialOrder.CARRIED, MaterialOrder.FAILED_RETURN]
		if leg.get("requires_failed_return", false) and (not loaded or cargo.live_order_status() != MaterialOrder.FAILED_RETURN):
			continue
		if leg.route == "SCRAP" and not carried.has(leg.get("drone")):
			continue
		leg["cargo"] = loaded or leg.route == "SCRAP"
		visible_travel.append(leg)
	result.travel = visible_travel
	# H4c: bounded scalar summaries only on overview observations.
	var reclamation_power := reclamation_allocation()
	result["recovery"] = reclamation.overview_reading(reclamation_power)
	result["distribution"] = warehouse.overview_reading(warehouse_power)
	result["mat_reporting"] = mat_available
	# All installed logistics consumers exactly once, including idle demand,
	# dock tooling and MAT-01. Electrical readings remain available when
	# local machinery telemetry is unavailable.
	var delivered := 0.0
	var requested := 0.0
	var unserved := 0.0
	for allocation in [service_power, warehouse_power, reclamation_power]:
		for id in allocation:
			var supplied := float(allocation[id])
			var demand := electrical.consumer_requested_kw(id)
			delivered += supplied
			requested += demand
			unserved += maxf(0.0, demand - supplied)
	result["power"] = {"delivered_kw": delivered, "requested_kw": requested, "unserved_kw": unserved}
	var flows := {}
	if _reclamation_production and reclamation.strategic_feed_activity(reclamation_power):
		flows["FEED"] = true
	if int(scrap.get("recent_diverted", 0)) > 0:
		flows["SCRAP_DIVERSION"] = true
	var diversion := return_material.diversion_reading()
	if mat_available and not diversion.is_empty() and _recent_scrap_diversion({"diverted": diversion.units}, int(diversion.at), scenario_seconds()) > 0:
		flows["USABLE_DIVERSION"] = true
	result["flows"] = flows
	if not flows.is_empty():
		result["flow_stamp"] = scenario_seconds()
	return result

static func _overview_carrier(record: Dictionary, returning: bool, reporting: bool, accepting: bool) -> Dictionary:
	var result := {"reporting": reporting, "phase": "IDLE"}
	if not reporting:
		return {"reporting": false}
	var transit := MaterialOrder.RETURN_TRANSIT if returning else MaterialOrder.TRANSIT
	var receipt := MaterialOrder.RETURN_RECEIVE if returning else MaterialOrder.RECEIVE
	if record.get("phase") not in [transit, receipt]:
		return result
	result["units"] = int(record.units)
	result["category"] = record.category
	if record.has("counts"):
		result["counts"] = record.counts.duplicate()
	if record.phase == transit:
		result["phase"] = "IN TRANSIT"
		result["remaining"] = int(record.remaining)
		result["progress"] = 1.0 - float(record.remaining) / MaterialOrder.TRANSIT_SECONDS
	else:
		result["phase"] = "RECEIVING" if accepting else "WAIT RECEIPT"
		result["progress"] = 1.0
	return result

# Physical lane observations, distinct from authorized or assigned repair
# jobs. A planned quantity is not a loaded container; staged means at MAT.
static func _material_lane(record: Dictionary, inbound: bool) -> Dictionary:
	if record.is_empty():
		return {"phase": "IDLE", "units": 0, "planned": 0, "staged": 0, "counts": {}, "category": ""}
	var phase: String = record.phase
	var planned: int = record.units
	var loaded := 0 if inbound and phase in [MaterialOrder.WAIT, MaterialOrder.PREPARE] else planned
	var counts: Dictionary = record.get("counts", {}).duplicate()
	if loaded > 0 and counts.is_empty():
		counts[record.category] = loaded
	var lane := {"phase": phase, "units": loaded, "planned": planned, "staged": record.get("staged", 0), "counts": counts, "category": record.category}
	if record.has("remaining") and int(record.remaining) > 0:
		lane["remaining"] = record.remaining
	return lane

func logistics_material_reading() -> Dictionary:
	var delivered := electrical.consumer_delivered_kw(Logistics.MATERIAL_PICKUP)
	var result := logistics.material_reading(delivered)
	if logistics.material_pickup_available(delivered):
		var repair_reporting := logistics.service_reporting(Logistics.REPAIR_BAY, logistics_allocation())
		result["order"] = material_order.reading(repair_reporting)
		var assignments: Array[Dictionary] = []
		for job in repair_jobs.bound_jobs():
			var cargo: MaterialOrder = _material_assignments.get(job.target)
			if cargo != null:
				assignments.append(cargo.reading(repair_reporting))
		if emergency_material.has_order():
			result["emergency"] = emergency_material.reading(repair_reporting)
			assignments.append(result.emergency.duplicate(true))
		if return_material.has_order():
			result["return"] = return_material.reading(repair_reporting)
			assignments.append(result["return"].duplicate(true))
		var diversion := return_material.diversion_reading()
		if not diversion.is_empty():
			result["depot_diversion"] = diversion
		result["assignments"] = assignments
		# The controlled transfer fixture uses the same legacy lot owner
		# for its return itinerary; it is mutually exclusive with real jobs.
		# A canceled real inbound lot waiting for return admission remains
		# inbound custody until the independent mixed container accepts it.
		var inbound: Dictionary = result.order
		var outbound: Dictionary = result.get("return", {})
		if not inbound.is_empty() and inbound.phase in [MaterialOrder.RETURN_PREPARE, MaterialOrder.RETURN_TRANSIT, MaterialOrder.RETURN_RECEIVE]:
			if not material_order.is_repair_order():
				outbound = inbound
				inbound = {}
			else:
				inbound = inbound.duplicate()
				inbound.phase = "AWAIT RETURN"
				inbound.erase("remaining")
		result["lanes"] = {"inbound": _material_lane(inbound, true), "return": _material_lane(outbound, false)}
		# Do not reveal latent field success through the material register.
		if repair_reporting:
			var recovered := {}
			var diversions := {}
			for target in Electrical.CONTACT_TARGETS:
				var record: Dictionary = _recovered_contacts.get(target, {})
				if record.is_empty():
					continue
				var received: Dictionary = electrical.service_evidence(target).outcomes.get(Logistics.REPAIR, {})
				if received.get("order") != record.order or not received.get("success", false):
					continue
				recovered[target] = {"phase": record.phase, "category": Electrical.TIE_REPAIR_CATEGORY, "units": record.remaining, "accepted": record.accepted, "diverted": record.diverted}
				if record.diverted > 0:
					diversions[target] = {"order": record.order, "category": Electrical.TIE_REPAIR_CATEGORY, "units": record.diverted, "at": record.completed_at + Logistics.SCRAP_HANDOFF_SECONDS}
			if not recovered.is_empty():
				result["recovered"] = recovered
			if not diversions.is_empty():
				result["damaged_depot_diversion"] = diversions
	return result

# Explicit controlled-source request only. This fixture has no diagnosis
# or repair authority; normal requests use request_tie_repair_order().
func request_repair_material_for_scenario(category: String, units: int) -> bool:
	return _reclamation_production and not repair_jobs.has_jobs() and not return_material.has_order() and material_order.begin(Electrical.TIE_SERVICE_TARGET, category, units, warehouse)

# Model cancellation boundary for the installed job control. Unallocated
# authorization can retire immediately; committed custody follows the
# existing material return protocol. No mid-sortie cancellation.
func cancel_repair_job(job_id: int) -> bool:
	if job_id <= 0:
		return false
	if material_order.includes_job(job_id):
		var canceled := material_order.cancel_allocation(job_id, warehouse)
		if canceled:
			_retire_released_repair_job()
		return canceled
	for job in repair_jobs.waiting_jobs():
		if job.id == job_id:
			return repair_jobs.retire(job_id)
	return false

func cancel_repair_material_for_scenario() -> bool:
	if material_order.job_id() > 0:
		return cancel_repair_job(material_order.job_id())
	return material_order.request_cancel(warehouse)

# Commands re-solve without integrating time. Publish a coherent current supply.
# Only the explicit DSC demonstration currently has a modeled local operation.
# Do not infer support from a title, category or workshop description.
func software_firmware_blocker(package: String, target: String) -> String:
	if package != Communications.DRIVE_FIRMWARE_PACKAGE or archive.software_manifest(package).is_empty():
		return "NO SUPPORTED LOCAL PACKAGE"
	var reason := satellites.drive_firmware_blocker(target)
	if not reason.is_empty():
		return reason
	if network.has_connection_intent(target):
		return "RELEASE NETWORK CONNECTION FIRST"
	return communications.drive_firmware_blocker(target, package)

func software_firmware_reading(package: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if package != Communications.DRIVE_FIRMWARE_PACKAGE or archive.software_manifest(package).is_empty():
		return result
	for target in Satellites.IDS:
		var equipment := communications.equipment_reading(target)
		var reason := software_firmware_blocker(package, target)
		result.append({"target": target, "installed": communications.drive_firmware_package(target) == package,
			"ready": communications.is_ready(target), "operation_state": equipment.operation_state,
			"power_state": equipment.power_state, "blocker": reason})
	return result

func flash_software_firmware(package: String, target: String) -> bool:
	if not software_firmware_blocker(package, target).is_empty():
		return false
	if not communications.flash_drive_firmware(target, package):
		return false
	refresh_communications_power()
	return true

func refresh_communications_power() -> void:
	if profiler != null:
		profiler.begin_scope("station.reconcile")
	if profiler != null:
		profiler.begin_scope("station.demand")
	var requests := _collect_communications_requests()
	if profiler != null:
		profiler.end_scope()
	if profiler != null:
		profiler.begin_scope("station.readiness")
	communications.refresh_supply(_communications_allocation(requests))
	_refresh_terrestrial_local()
	_refresh_satellite_local()
	# Recompute availability after any interrupted reservation is released.
	_refresh_terrestrial_local()
	_refresh_satellite_local()
	if profiler != null:
		profiler.end_scope()
	if profiler != null:
		profiler.begin_scope("network.reconcile")
	network.refresh_local(scenario_seconds(), network_uplinks(scenario_seconds()))
	network.reconcile_connection_bindings(network_bindings())
	if profiler != null:
		profiler.end_scope()
	if profiler != null:
		profiler.begin_scope("electrical.diagnostics")
	_observe_electrical()
	if profiler != null:
		profiler.end_scope()
	if profiler != null:
		profiler.begin_scope("station.observations")
	satellites.observe_alerts()
	_observe_external_comms()
	if profiler != null:
		profiler.end_scope()
	if profiler != null:
		profiler.begin_scope("station.alerts")
	_refresh_alerts()
	if profiler != null:
		profiler.end_scope()
	if profiler != null:
		profiler.end_scope()

# Scenario/developer transaction, not an operator command. Only membership of
# the fixed LEO/HEO baseline is supported; ephemeris edits/discovery later.
func revise_known_orbits(ids: Array) -> bool:
	if known_orbits == null or not OrbitCatalogue.valid_known_ids(ids):
		return false
	var candidate := OrbitCatalogue.new(false, ids)
	if candidate.ids() == known_orbits.ids():
		return false
	# Candidate validated and detached before any owner mutation.
	satellites.replace_known_catalogue(candidate)
	network.replace_known_catalogue(candidate, scenario_seconds())
	known_orbits = candidate
	known_orbit_revision += 1
	refresh_communications_power()
	network.reconcile_queued_after_revision()
	return true

func terrestrial_radio(id: String) -> HFLink:
	match id:
		"HF-01": return hf_link
		"VHF-01": return vhf_link
	return null

func network_bindings() -> Dictionary:
	var descriptors: Array[Dictionary] = satellites.network_binding_descriptors()
	for id in ["HF-01", "VHF-01"]:
		var radio := terrestrial_radio(id)
		if radio == null:
			continue
		var descriptor := radio.network_binding_descriptor()
		if not descriptor.is_empty():
			descriptors.append(descriptor)
	return network.connection_bindings(descriptors)

# Internal validated bridge activation boundary, used by the chain executor
# and controlled fixtures. No caller-supplied equipment identity.
func activate_network_bridge(uplink: String, nodes: Array, edges: Array) -> String:
	return network.activate_connection_bridge(uplink, nodes, edges, network_bindings())

# Internal planner entry with current station-owned equipment identities.
# Player construction uses the preview and timed chain submission below.
func reconstructed_network_candidates() -> Dictionary:
	return network.reconstructed_candidates(network_bindings())

# Pure preview boundary. The instrument supplies only ordered identities
# and requested action; equipment identity is always derived here.
func network_construction_access(target: String) -> Array[Dictionary]:
	return network.construction_access(target, network_bindings())

func preview_network_chain(uplink: String, nodes: Array, edges: Array, desired: String = "ENABLED") -> Dictionary:
	return network.connection_chain_preview(uplink, nodes, edges, desired, network_bindings())

# Internal single-mutation submission for controlled model callers; player commands use timed chains.
func begin_network_exchange(uplink: String, nodes: Array, edges: Array, desired: String) -> bool:
	return network.begin_connection_exchange(uplink, nodes, edges, desired, network_bindings())

# Reconstruct the held preview at submission. Its old rate, status and
# remaining window are advisory; the pinned equipment identity must match.
func network_chain_rejection(preview: Dictionary) -> String:
	if not preview.get("binding") is Dictionary or not preview.get("path") is Dictionary or not preview.get("desired") is String:
		return "INVALID SELECTION"
	var binding: Dictionary = preview.binding
	var path: Dictionary = preview.path
	if not binding.get("uplink") is String or not path.get("nodes") is Array or not path.get("edges") is Array:
		return "INVALID SELECTION"
	var bindings := network_bindings()
	if bindings.get(binding.uplink, {}) != binding:
		return "EQUIPMENT BINDING CHANGED"
	return network.connection_chain_rejection(binding.uplink, path.nodes, path.edges, preview.desired, bindings)

func submit_network_chain(preview: Dictionary) -> int:
	if not preview.get("binding") is Dictionary or not preview.get("path") is Dictionary or not preview.get("desired") is String:
		return 0
	var binding: Dictionary = preview.binding
	var path: Dictionary = preview.path
	if not binding.get("uplink") is String or not path.get("nodes") is Array or not path.get("edges") is Array:
		return 0
	var bindings := network_bindings()
	if bindings.get(binding.uplink, {}) != binding:
		return 0
	return network.begin_connection_chain(binding.uplink, path.nodes, path.edges, preview.desired, bindings)

func network_uplinks(now: int) -> Array[Dictionary]:
	var links: Array[Dictionary] = [hf_link.network_uplink()]
	if vhf_link != null:
		links.append(vhf_link.network_uplink())
	links.append_array(satellites.network_uplinks(now))
	return links

# Collectors return complete current condition arrays from their owning domain.
# Register only at a coherent model boundary; sample once immediately.
func register_alert_source(source: String, collector: Callable) -> bool:
	if not Alerts.valid_source(source) or _alert_sources.has(source) or not collector.is_valid():
		return false
	var conditions: Variant = collector.call()
	if not conditions is Array or not alerts.replace_source_conditions(source, conditions, scenario_seconds()):
		return false
	_alert_sources[source] = collector
	return true

func _refresh_alerts() -> void:
	for source in _alert_sources:
		_reconcile_alert_source(source)

func _reconcile_alert_source(source: String) -> void:
	var collector: Callable = _alert_sources[source]
	if not collector.is_valid():
		push_error("Invalid alert collector: " + source)
		return
	var conditions: Variant = collector.call()
	if not conditions is Array or not alerts.replace_source_conditions(source, conditions, scenario_seconds()):
		# A failed submission is not evidence of recovery.
		push_error("Invalid alert conditions: " + source)

func electrical_report(snapshot: Dictionary = {}) -> Dictionary:
	return ElectricalDiagnostics.summarize(electrical.readings() if snapshot.is_empty() else snapshot)

func _refresh_satellite_local() -> void:
	for i in range(Satellites.IDS.size()):
		var id: String = Satellites.IDS[i]
		var heater_kw := electrical.consumer_delivered_kw("HTG-0%d" % (i + 1))
		satellites.refresh_local(id, communications.is_satellite_rf_ready(id), communications.is_ready(id), heater_kw)
		var data = satellites.data_session(id)
		var rack: String = data.rack
		satellites.refresh_data_local(id, communications.is_ready(rack), _rack_free(rack, id))
	var shared_rack: String = satellites.long_range_session().rack
	satellites.refresh_long_range_local(communications.is_ready(shared_rack), _rack_free(shared_rack, Satellites.LONG_RANGE_ID))

# Retry only a previously linked retained bridge, with current native
# readiness. Rack ownership is reconciled after each registration.
func _reacquire_network_satellites(start_links: Array[Dictionary]) -> bool:
	# Publish a newly lost native session and release its reservation before
	# attempting recovery on a subsequent elapsed boundary. Do not mask the
	# loss or consult hidden receiver availability to decide when to retry.
	var previously_lost: Array[String] = []
	for link in start_links:
		if link.state == "LOST":
			previously_lost.append(link.id)
	var bindings := network_bindings()
	if satellites.long_range_active():
		return "SAT-LR" in previously_lost and bindings.has("SAT-LR") and network.has_connection_intent("SAT-LR") and satellites.long_range_session().reacquire_session()
	var started := false
	for id in Satellites.IDS:
		if id in previously_lost and bindings.has(id) and network.has_connection_intent(id):
			if satellites.data_session(id).reacquire_session():
				started = true
				_refresh_satellite_local()
				_refresh_terrestrial_local()
	return started

func _refresh_terrestrial_local() -> void:
	for id in ["HF-01", "VHF-01"]:
		var radio := terrestrial_radio(id)
		if radio == null:
			continue
		var rack := radio.assigned_rack()
		radio.refresh_local(communications.is_ready(id), communications.is_ready(rack), _rack_free(rack, id))

func _rack_free(rack: String, owner: String) -> bool:
	if rack.is_empty():
		return false
	if owner != "HF-01" and hf_link.active() and hf_link.assigned_rack() == rack:
		return false
	if owner != "VHF-01" and vhf_link != null and vhf_link.active() and vhf_link.assigned_rack() == rack:
		return false
	return not satellites.reserves_rack(rack, owner)

# Model input for integration tests; operator startup uses the command boundary.
func set_communications_power(id: String, enabled: bool) -> bool:
	if not communications.set_power_intent(id, enabled):
		return false
	refresh_communications_power()
	return true

# Coherent observation still occurs after each completed interval and command.
# The separate pre-advance history boundary captures unsampled direct inputs
# without touching reserve hysteresis. An identical owner revision cannot
# introduce a history transition, so only this redundant evaluation is skipped.
func _observe_electrical() -> void:
	electrical_diagnostics.observe(electrical.observation_readings(), scenario_seconds())
	_last_electrical_history_revision = electrical.observation_revision()

func _sample_electrical_history() -> void:
	var revision := electrical.observation_revision()
	if revision == _last_electrical_history_revision:
		return
	if profiler != null:
		profiler.begin_scope("electrical.history")
	electrical_diagnostics.observe_history(electrical.observation_readings(), scenario_seconds())
	_last_electrical_history_revision = revision
	if profiler != null:
		profiler.end_scope()

func admit_weather_event(plan: Dictionary) -> bool:
	# Scenario/developer model boundary, not a local operator command.
	return external_world.admit_weather_event(plan,scenario_seconds())

func advance(seconds: float) -> void:
	if is_finite(seconds) and seconds > 0.0:
		_elapsed += seconds
		var target := floori(_elapsed + 0.000001)
		# Capture direct scenario inputs only at a whole-second boundary,
		# not on every fractional frame. Commands already refresh explicitly.
		if _stepped_seconds < target:
			_sample_electrical_history()
		while _stepped_seconds < target:
			if profiler != null:
				profiler.begin_scope("station.step")
			if profiler != null:
				profiler.begin_scope("station.demand")
			var requests := _collect_communications_requests()
			if profiler != null:
				profiler.end_scope()
			# step() integrates the current solution, then forecasts the next one.
			# Preserve the allocation before stepping to give both models the same interval.
			if profiler != null:
				profiler.begin_scope("station.readiness")
			var allocation := _communications_allocation(requests)
			communications.refresh_supply(allocation)
			_refresh_terrestrial_local()
			_refresh_satellite_local()
			if profiler != null:
				profiler.end_scope()
			if profiler != null:
				profiler.begin_scope("electrical.step")
			electrical.step()
			if profiler != null:
				profiler.end_scope()
			# Link tasks use equipment readiness during this interval, not readiness
			# newly achieved by POST at its end.
			var start_links := network_uplinks(scenario_seconds())
			var racks := {"HF-01": hf_link.assigned_rack()}
			if vhf_link != null:
				racks["VHF-01"] = vhf_link.assigned_rack()
			for id in Satellites.IDS:
				racks[id] = satellites.data_session(id).rack if not satellites.long_range_active() else ""
			if satellites.long_range_active():
				racks[Satellites.LONG_RANGE_ID] = satellites.long_range_session().rack
			if profiler != null:
				profiler.begin_scope("external.advance")
			external_world.advance_interval()
			# Exposure boundaries precede observations at the same second.
			external_world.advance_regional_weather(scenario_seconds() + 1)
			external_world.advance_weather_reports(scenario_seconds() + 1)
			if profiler != null:
				profiler.end_scope()
			if profiler != null:
				profiler.begin_scope("hf.advance")
			hf_link.advance_interval(scenario_seconds() + 1)
			if vhf_link != null:
				vhf_link.advance_interval(scenario_seconds() + 1)
			if profiler != null:
				profiler.end_scope()
			if profiler != null:
				profiler.begin_scope("satellite.advance")
			satellites.advance_interval(scenario_seconds() + 1, environment.conditions(), allocation)
			if profiler != null:
				profiler.end_scope()
			var end_links := network_uplinks(scenario_seconds() + 1)
			# A native transfer that finished this second already used its interval.
			for i in range(end_links.size()):
				end_links[i].busy = end_links[i].busy or start_links[i].busy
			if profiler != null:
				profiler.begin_scope("network.advance")
			network.reconcile_connection_bindings(network_bindings())
			network.advance_interval(scenario_seconds() + 1, end_links)
			if profiler != null:
				profiler.end_scope()
			if profiler != null:
				profiler.begin_scope("station.traffic")
			_capture_comms_traffic(scenario_seconds() + 1, racks)
			if profiler != null:
				profiler.end_scope()
			if profiler != null:
				profiler.begin_scope("communications.advance")
			var post_failure_observed := communications.advance_interval(allocation)
			if profiler != null:
				profiler.end_scope()
			if profiler != null:
				profiler.begin_scope("warehouse.advance")
			# Consume the captured allocation before external repair callbacks
			# can change warehouse eligibility or simultaneous-recovery demand.
			# Restored machinery first participates in the following interval.
			var external_targets := routine_service_targets()
			var transfer_receiving: bool = _reclamation_production and _matching_reclamation_receipt()
			var material_supplied := logistics.material_pickup_available(float(allocation.get(Logistics.MATERIAL_PICKUP, 0.0)))
			var material_receiving := material_order.matching_receipt(warehouse)
			var return_receiving := return_material.matching_receipt(warehouse)
			var inbound_phase := material_order.live_order_status()
			var warehouse_advanced := warehouse.advance_interval(allocation, scenario_seconds() + 1)
			assert(warehouse_advanced, "Invalid warehouse interval allocation")
			if profiler != null:
				profiler.end_scope()
				profiler.begin_scope("reclamation.advance")
			var reclamation_advanced := reclamation.advance_interval(allocation, scenario_seconds() + 1)
			assert(reclamation_advanced, "Invalid reclamation interval allocation")
			if _reclamation_production:
				if not _reclamation_return.is_empty():
					_advance_reclamation_return()
				_advance_reclamation_transfer(transfer_receiving)
			# A canceled real inbound lot waits intact if return storage is
			# occupied. One MAT-01 powered preparation/receipt operation
			# per second for now; inbound receipt has priority.
			if not material_order.is_repair_order() or material_order.live_order_status() != MaterialOrder.RETURN_PREPARE:
				material_order.advance_interval(warehouse, allocation, material_supplied, material_receiving)
			var inbound_handoff := inbound_phase == MaterialOrder.RECEIVE or (inbound_phase == MaterialOrder.PREPARE and material_order.live_order_status() == MaterialOrder.TRANSIT)
			return_material.advance_interval(warehouse, allocation, material_supplied and not inbound_handoff, return_receiving)
			var local_cargo := material_for_target(Warehouse.REPLACEMENT_TARGET)
			if local_cargo != null and local_cargo.live_order_status() == MaterialOrder.LOCAL_STAGED and warehouse.local_replacement_completed(scenario_seconds() + 1):
				local_cargo.finish_local_installation()
			if profiler != null:
				profiler.end_scope()
				profiler.begin_scope("logistics.advance")
			var logistics_advanced := logistics.advance_interval(allocation, scenario_seconds() + 1,
				_acquire_equipment_finding, _receive_equipment_inspection,
				_complete_equipment_repair, _receive_equipment_outcome, external_targets, _extract_emergency_material)
			assert(logistics_advanced, "Invalid logistics interval allocation")
			_advance_delivery_return(scenario_seconds() + 1, local_cargo)
			if emergency_material.live_order_status() == MaterialOrder.FAILED_RETURN:
				# Both direct return handoffs end 30 s before bay arrival.
				var return_mission := logistics.repair_mission_for(Warehouse.REPLACEMENT_TARGET, Logistics.RETURN_SECONDS)
				if return_mission.get("supply_source") == Logistics.SOURCE_DEPOT:
					var returned := emergency_material.finish_depot_return(return_mission)
					assert(returned, "Depot return lost its material identity")
				elif return_mission.get("supply_source") == Logistics.SOURCE_RACK:
					var returned := emergency_material.finish_rack_return(warehouse, return_mission)
					assert(returned, "Reserved emergency rack return lost its material identity or capacity")
			if emergency_material.live_order_status() in [MaterialOrder.FAILED_RETURN, MaterialOrder.DEPOT_RETURNED, MaterialOrder.RACK_RETURNED]:
				emergency_material.finish_failed_return(logistics.has_mission(emergency_material.cargo_drone()))
			if emergency_material.live_order_status() in [MaterialOrder.LOCAL_STAGED, MaterialOrder.LOCAL_CONSUMED]:
				emergency_material.finish_local_delivery_return(logistics.has_mission(emergency_material.cargo_drone()))
			for cargo: MaterialOrder in _material_assignments.values():
				cargo.park_failed_assignment(logistics.has_mission(cargo.cargo_drone()))
				cargo.finish_local_delivery_return(logistics.has_mission(cargo.cargo_drone()))
			_advance_recovered_contacts()
			_advance_dock_scrap()
			if profiler != null:
				profiler.end_scope()
			_stepped_seconds += 1
			_commit_remote_receipts()
			archive.advance_to(scenario_seconds())
			# Establish observed failures before the next allocation can make
			# them stale. The session publishes only after both reconciliations.
			if post_failure_observed and _alert_sources.has(ELECTRONICS_ALERT_SOURCE):
				_reconcile_alert_source(ELECTRONICS_ALERT_SOURCE)
			refresh_communications_power()
			if _reacquire_network_satellites(start_links):
				refresh_communications_power()
			if profiler != null:
				var duration := profiler.end_scope()
				profiler.record_step(duration, scenario_seconds())

# A completed content receipt belongs to DATA in this same whole-second
# station boundary, before any UI publication or save. Link loss and
# subsequent commands cannot revoke already committed content.
func _commit_remote_receipts() -> void:
	if not network.remote_services.has_completed_receipts():
		return
	var receipts := network.remote_services.completed_receipts()
	for id in receipts:
		var receipt: Dictionary = receipts[id]
		var weather: bool = network.remote_services.jobs[id].request.kind == "WEATHER"
		if weather:
			var payload := receipt.duplicate(true)
			payload.erase("received_at")
			if payload != external_world.weather_attempt_payload() or not archive.commit_weather_receipt(receipt,scenario_seconds()):
				push_error("Invalid completed weather receipt: "+str(id))
				continue
			if not external_world.finish_weather_attempt(receipt.source,receipt.id,true):
				push_error("Missing weather receipt pin")
				continue
		elif not archive.commit_remote_receipt(receipt, scenario_seconds()):
			push_error("Invalid completed remote receipt: " + str(id))
			continue
		if not network.remote_services.retire_receipt(id, receipt):
			push_error("Remote receipt retirement failed: " + str(id))

func _capture_comms_traffic(now: int, racks: Dictionary) -> void:
	var routed := network.interval_bytes()
	var uplinks := {}
	for id in racks:
		var native: Dictionary
		if id in ["HF-01", "VHF-01"]:
			native = terrestrial_radio(id).interval_bytes()
		elif id == Satellites.LONG_RANGE_ID:
			native = satellites.long_range_session().interval_bytes()
		else:
			native = satellites.data_session(id).interval_bytes()
		var route: Dictionary = routed.get(id, {})
		uplinks[id] = {"rack": racks[id], "native_tx": native.tx, "native_rx": native.rx,
			"routed_tx": route.get("tx", 0), "routed_rx": route.get("rx", 0)}
	_comms_traffic = {"interval_end": now, "uplinks": uplinks}

func communications_traffic() -> Dictionary:
	return _comms_traffic.duplicate(true)

# Read-only accepted fractional clock for low-cadence presentation sampling.
# This does not change completed-step time or publish model readings.
func execution_elapsed() -> float:
	return _elapsed

# Playable elapsed time; existing callers retain their semantics.
func elapsed_seconds() -> int:
	return _stepped_seconds

func scenario_seconds() -> int:
	return SCENARIO_START_SECONDS + elapsed_seconds()

func station_datetime() -> Dictionary:
	return Time.get_datetime_dict_from_unix_time(_epoch_unix + scenario_seconds())

func comms_outage_seconds() -> int:
	# Initial outage only; actual service restoration is not yet modeled.
	return INITIAL_COMMS_OUTAGE_SECONDS + elapsed_seconds()

# The current fixed orbital baseline is immutable. Persist membership and
# revision, not cached geometry. This helper is used only while composing
# a detached station candidate, before restoring its satellite/router owners.
func export_catalogue_state() -> Dictionary:
	return {"actual_ids": actual_orbits.ids() if actual_orbits != null else [],
		"known_ids": known_orbits.ids() if known_orbits != null else [],
		"revision": known_orbit_revision}

func restore_catalogue_state(snapshot: Dictionary) -> bool:
	if snapshot.size() != 3 or not snapshot.get("actual_ids") is Array or not snapshot.get("known_ids") is Array or not snapshot.get("revision") is int or snapshot.revision < 0:
		return false
	if actual_orbits == null or known_orbits == null:
		return actual_orbits == null and known_orbits == null and snapshot.actual_ids.is_empty() and snapshot.known_ids.is_empty() and snapshot.revision == 0
	if snapshot.actual_ids != actual_orbits.ids() or not OrbitCatalogue.valid_known_ids(snapshot.known_ids):
		return false
	var candidate := OrbitCatalogue.new(false, snapshot.known_ids)
	if candidate.ids() != snapshot.known_ids or (snapshot.revision == 0 and candidate.ids() != OrbitCatalogue.new().ids()):
		return false
	# Rebuild only on the fresh station before owner restoration. A live
	# membership revision must still use revise_known_orbits().
	if _elapsed != 0.0 or _stepped_seconds != 0 or known_orbit_revision != 0:
		return false
	satellites.replace_known_catalogue(candidate)
	network.replace_known_catalogue(candidate, scenario_seconds())
	known_orbits = candidate
	known_orbit_revision = snapshot.revision
	return true

# The save format identifies the fixed installed scenario. Fixture sessions
# may exercise this owner interface, but are not supported gameplay files.
const SAVE_SCENARIO_ID := "meridian-baseline-v1"
const AUTHORED_SAVE_PREFIX := "meridian-authored-v1:"

func save_scenario_id() -> String:
	return AUTHORED_SAVE_PREFIX + _authored_scenario_digest if vhf_link != null else SAVE_SCENARIO_ID
const SAVE_OWNER_KEYS := ["catalogue", "environment", "electrical", "electrical_diagnostics",
	"communications", "external_world", "hf_link", "satellites", "network", "alerts", "archive", "decoder", "logistics", "warehouse", "reclamation", "reclamation_transfer", "reclamation_return", "material_order", "emergency_material", "return_material", "material_assignments", "repair_jobs", "recovered_contacts", "dock_scrap", "delivery_scrap", "rcl_investigation"]

func _export_material_assignments() -> Dictionary:
	var result := {}
	for target in _material_assignments:
		var cargo: MaterialOrder = _material_assignments[target]
		result[target] = cargo.export_state().order
	return result

func export_state() -> Dictionary:
	var snapshot := {"clock": {"elapsed": _elapsed, "stepped_seconds": _stepped_seconds},
		"status": {"external_comms": int(external_comms_status), "habitat": int(habitat_status),
			"technical": int(technical_status), "research": int(research_status), "storage": int(storage_status),
			"outage_observation": _external_outage_observation},
		"traffic": _comms_traffic.duplicate(true),
		"catalogue": export_catalogue_state(), "environment": environment.export_state(),
		"electrical": electrical.export_state(), "electrical_diagnostics": electrical_diagnostics.export_state(),
		"communications": communications.export_state(), "external_world": external_world.export_state(),
		"hf_link": hf_link.export_state(), "satellites": satellites.export_state(),
		"network": network.export_state(), "alerts": alerts.export_state(), "archive": archive.export_state(), "decoder": decoder.export_state(),
		"logistics": logistics.export_state(), "warehouse": warehouse.export_state(),
		"reclamation": reclamation.export_state(), "reclamation_transfer": _reclamation_transfer.duplicate(),
		"reclamation_return": _reclamation_return.duplicate(true), "material_order": material_order.export_state(), "emergency_material": emergency_material.export_state(), "return_material": return_material.export_state(), "material_assignments": _export_material_assignments(), "repair_jobs": repair_jobs.export_state(),
		"recovered_contacts": _recovered_contacts.duplicate(true), "dock_scrap": _dock_scrap.duplicate(), "delivery_scrap": _delivery_scrap.duplicate(), "rcl_investigation": _rcl_investigation.duplicate()}
	if vhf_link != null:
		snapshot["vhf_link"] = vhf_link.export_state()
		snapshot["authored_scenario"] = {"digest": _authored_scenario_digest}
	return snapshot

# Only call on a newly constructed, detached candidate. Failure can leave
# this candidate partially restored; discard it. Never call on live state.
# Empty error string means the entire station is coherent and may be adopted.
func restore_candidate(snapshot: Dictionary) -> String:
	var owners: Array = SAVE_OWNER_KEYS.duplicate()
	if vhf_link != null:
		owners.append_array(["vhf_link", "authored_scenario"])
	if snapshot.size() != owners.size() + 3 or _elapsed != 0.0 or _stepped_seconds != 0:
		return "INVALID STATION SNAPSHOT"
	for key in owners + ["clock", "status", "traffic"]:
		if not snapshot.get(key) is Dictionary:
			return "INVALID STATION OWNER: " + key
	if vhf_link != null and snapshot.authored_scenario != {"digest": _authored_scenario_digest}:
		return "INCOMPATIBLE AUTHORED SCENARIO"
	var clock: Dictionary = snapshot.clock
	if clock.size() != 2 or not clock.get("elapsed") is float or not clock.get("stepped_seconds") is int:
		return "INVALID CLOCK"
	# Bound conversion to the exact integer range of the floating clock.
	if not is_finite(clock.elapsed) or clock.elapsed < 0.0 or clock.elapsed > 9007199254740000.0 or clock.stepped_seconds < 0 or floori(clock.elapsed + 0.000001) != clock.stepped_seconds:
		return "INCONSISTENT CLOCK"
	var statuses: Dictionary = snapshot.status
	if statuses.size() != 6:
		return "INVALID STATION STATUS"
	for field in ["external_comms", "habitat", "technical", "research", "storage"]:
		if not statuses.get(field) is int or statuses[field] not in [Status.NOMINAL, Status.FAULT, Status.NO_TELEMETRY]:
			return "INVALID STATION STATUS"
	if not statuses.has("outage_observation"):
		return "MISSING OUTAGE OBSERVATION"
	var observation: Variant = statuses.outage_observation
	if observation != null and (not observation is int or observation not in [Alerts.Observation.CONFIRMED, Alerts.Observation.STALE]):
		return "INVALID OUTAGE OBSERVATION"
	match statuses.external_comms:
		Status.NOMINAL:
			if observation != null:
				return "INCONSISTENT OUTAGE OBSERVATION"
		Status.FAULT:
			if observation != Alerts.Observation.CONFIRMED:
				return "INCONSISTENT OUTAGE OBSERVATION"
		Status.NO_TELEMETRY:
			if observation != null and observation != Alerts.Observation.STALE:
				return "INCONSISTENT OUTAGE OBSERVATION"
	if not restore_catalogue_state(snapshot.catalogue):
		return "INCOMPATIBLE ORBITAL CATALOGUE"
	_elapsed = clock.elapsed
	_stepped_seconds = clock.stepped_seconds
	external_comms_status = statuses.external_comms as Status
	habitat_status = statuses.habitat as Status
	technical_status = statuses.technical as Status
	research_status = statuses.research as Status
	storage_status = statuses.storage as Status
	_external_outage_observation = observation
	var now := scenario_seconds()
	if not archive.restore_state(snapshot.archive, now):
		return "INVALID LOCAL DATA ARCHIVE"
	if not decoder.restore_state(snapshot.decoder, archive):
		return "INVALID RECORD DECODER STATE"
	if not environment.restore_state(snapshot.environment):
		return "INVALID ENVIRONMENT"
	if not electrical.restore_state(snapshot.electrical):
		return "INVALID ELECTRICAL STATE"
	if not logistics.restore_state(snapshot.logistics, now):
		return "INVALID LOGISTICS STATE"
	if not warehouse.restore_state(snapshot.warehouse, now):
		return "INVALID WAREHOUSE STATE"
	if not material_order.restore_state(snapshot.material_order, warehouse, Electrical.TIE_SERVICE_TARGET, _reclamation_production, false, "ordinary", Electrical.CONTACT_TARGETS.slice(1)):
		return "INCONSISTENT REPAIR MATERIAL ORDER OR DISPATCH"
	if not emergency_material.restore_state(snapshot.emergency_material, warehouse, Electrical.TIE_SERVICE_TARGET, _reclamation_production, false, "emergency") or emergency_material.next_serial() > material_order.next_serial() or (emergency_material.has_order() and emergency_material.lot_serial() == material_order.lot_serial()):
		return "INCONSISTENT EMERGENCY MATERIAL CUSTODY"
	if not return_material.restore_state(snapshot.return_material, material_order.next_serial(), now, _reclamation_production) or (return_material.has_order() and (return_material.lot_serial() in [material_order.lot_serial(), emergency_material.lot_serial()] or (material_order.has_order() and not material_order.is_repair_order()))):
		return "INCONSISTENT ORDINARY RETURN CUSTODY"
	var return_kind: String = warehouse.receiving_handoff().get("source_kind", "")
	if (return_kind == "material_return" and (material_order.is_repair_order() or not material_order.matching_receipt(warehouse))) or (return_kind == "material_return_mixed" and not return_material.matching_receipt(warehouse)):
		return "INCONSISTENT MATERIAL RETURN RECEIPT"
	if not _restore_material_assignments(snapshot.material_assignments):
		return "INCONSISTENT ASSIGNED MATERIAL CUSTODY"
	if not repair_jobs.restore_state(snapshot.repair_jobs, SCENARIO_START_SECONDS, now) or not _valid_repair_job_boundary(snapshot.material_order.order):
		return "INCONSISTENT REPAIR JOB AUTHORIZATION"
	if not reclamation.restore_state(snapshot.reclamation, now):
		return "INVALID RECLAMATION STATE"
	var incident: Dictionary = snapshot.rcl_investigation
	var unexpected: bool = _reclamation_production and reclamation.telemetry_unexpected_loss(electrical.consumer_delivered_kw(Reclamation.RCL))
	if unexpected != (not incident.is_empty()) or (not incident.is_empty() and (incident.size() != 1 or not incident.get("since") is int or incident.since < SCENARIO_START_SECONDS or incident.since > now)):
		return "INCONSISTENT RCL INVESTIGATION"
	_rcl_investigation = incident.duplicate()
	# Restore carrier evidence and receiver claims before cross-owner capacity checks.
	if not _valid_reclamation_transfer(snapshot.reclamation_transfer):
		return "INCONSISTENT RECLAMATION TRANSFER OR RECEIPT"
	_reclamation_transfer = snapshot.reclamation_transfer.duplicate()
	if not _valid_reclamation_return(snapshot.reclamation_return):
		return "INCONSISTENT RECLAMATION RETURN LOT OR CLAIM"
	_reclamation_return = snapshot.reclamation_return.duplicate(true)
	var capacity := _reclamation_capacity_inputs()
	if not reclamation.valid_station_boundary(capacity.stored, capacity.allowance, _reclamation_production):
		return "INCONSISTENT RECLAMATION CAPACITY OR FIXTURE CARGO"
	if not _valid_equipment_service_boundary(snapshot.logistics, now):
		return "INCONSISTENT EQUIPMENT SERVICE EVIDENCE"
	if not _valid_material_repair_boundary(snapshot.logistics, now):
		return "INCONSISTENT REPAIR MATERIAL MISSION"
	if not _valid_recovered_contacts(snapshot.recovered_contacts, snapshot.logistics, now):
		return "INCONSISTENT RECOVERED CONTACT CUSTODY"
	_recovered_contacts = snapshot.recovered_contacts.duplicate(true)
	_index_active_contact_returns()
	if not _valid_dock_scrap(snapshot.dock_scrap, snapshot.logistics, now):
		return "INCONSISTENT DOCK SCRAP CUSTODY"
	_dock_scrap = snapshot.dock_scrap.duplicate()
	if not _valid_dock_scrap(snapshot.delivery_scrap, snapshot.logistics, now, true):
		return "INCONSISTENT DELIVERY SCRAP CUSTODY"
	_delivery_scrap = snapshot.delivery_scrap.duplicate()
	var reserved_scrap: int = _dock_scrap.units if _dock_scrap.get("phase") == "PICKUP" else 0
	reserved_scrap += int(_delivery_scrap.units) if _delivery_scrap.get("phase") == "PICKUP" else 0
	if reserved_scrap > warehouse.replacement_scrap_units() or (not _dock_scrap.is_empty() and _dock_scrap.get("order") == _delivery_scrap.get("order")):
		return "INCONSISTENT DOCK SCRAP SOURCE CLAIMS"
	if not communications.restore_state(snapshot.communications, elapsed_seconds()):
		return "INVALID COMMUNICATIONS ELECTRONICS"
	for target in Satellites.IDS:
		var package := communications.drive_firmware_package(target)
		if not package.is_empty() and archive.software_manifest(package).is_empty():
			return "MISSING INSTALLED FIRMWARE SOURCE"
	if not external_world.restore_state(snapshot.external_world, now, elapsed_seconds()):
		return "INVALID EXTERNAL WORLD"
	if not hf_link.restore_state(snapshot.hf_link, now):
		return "INVALID HF LINK"
	if vhf_link != null and not vhf_link.restore_state(snapshot.vhf_link, now):
		return "INVALID VHF LINK"
	if not satellites.restore_state(snapshot.satellites, now):
		return "INVALID SATELLITE STATE"
	if not _validate_restored_supply():
		return "INCONSISTENT SUPPLY OR LOCAL READINESS"
	if not network.restore_state(snapshot.network, now, network_uplinks(now), network_bindings()):
		return "INVALID NETWORK STATE"
	if not _valid_remote_archive_boundary():
		return "INCONSISTENT REMOTE ARCHIVE RECEIPT"
	if not electrical_diagnostics.restore_state(snapshot.electrical_diagnostics, electrical.readings(), now):
		return "INVALID ELECTRICAL DIAGNOSTICS"
	if not alerts.restore_state(snapshot.alerts, now) or not _validate_restored_alerts():
		return "INCONSISTENT ALERT EVIDENCE"
	if not _validate_restored_traffic(snapshot.traffic):
		return "INVALID LAST TRAFFIC SAMPLE"
	_comms_traffic = snapshot.traffic.duplicate(true)
	if export_state() != snapshot:
		return "STATION SNAPSHOT CHANGED DURING RESTORE"
	# Restore validated the complete history against the current forecast.
	_last_electrical_history_revision = electrical.observation_revision()
	return ""

# Both owners restore detached data before this cross-check. Logistics'
# rota retains the latest receipt for scheduling; the equipment owner has
# the identical evidence for authorization. Never infer condition from it.
# Active field-contact work must have a reciprocal, exact supply consignment.
# A failed returning sortie retains the lot and a matching failed outcome.
func _restore_material_assignments(saved: Dictionary) -> bool:
	if saved.size() > Electrical.CONTACT_TARGETS.size() + 1:
		return false
	var serials := {}
	if material_order.has_order():
		serials[material_order.lot_serial()] = true
	if emergency_material.has_order():
		serials[emergency_material.lot_serial()] = true
	if return_material.has_order():
		serials[return_material.lot_serial()] = true
	for target in saved:
		var record: Variant = saved[target]
		if (target not in Electrical.CONTACT_TARGETS and target != Warehouse.REPLACEMENT_TARGET) or not record is Dictionary or record.get("target") != target or not record.get("serial") is int or record.serial < 1 or record.serial >= material_order.next_serial() or serials.has(record.serial):
			return false
		if not record.get("job_id") is int or material_order.includes_job(record.job_id) or (emergency_material.target_id() == target and record.get("phase") != MaterialOrder.RETURN_WAIT):
			return false
		var cargo := MaterialOrder.new()
		if not cargo.restore_state({"next_serial": int(record.serial) + 1, "order": record, "depot_input": 0, "depot_returned": 0}, warehouse, target if target in Electrical.CONTACT_TARGETS else Electrical.TIE_SERVICE_TARGET, _reclamation_production, true):
			return false
		serials[record.serial] = true
		_material_assignments[target] = cargo
	return true

func _valid_repair_job_boundary(order: Dictionary) -> bool:
	if not _reclamation_production and repair_jobs.has_jobs():
		return false
	if order.get("supply_source") == Logistics.SOURCE_ORDINARY and order.get("phase") in [MaterialOrder.CARRIED, MaterialOrder.FAILED_RETURN, MaterialOrder.CONSUMED, MaterialOrder.LOCAL_STAGED, MaterialOrder.LOCAL_CONSUMED]:
		return false
	var records: Array[Dictionary] = [order, emergency_material.export_state().order]
	for cargo: MaterialOrder in _material_assignments.values():
		records.append(cargo.export_state().order)
	var by_id := {}
	for job in repair_jobs.bound_jobs():
		by_id[job.id] = job
	var seen := {}
	var shipments := {}
	for record in records:
		if not record.is_empty():
			var source_serial: int = record.shipment_serial
			var group: Dictionary = shipments.get(source_serial, {"category": record.category, "units": 0})
			if group.category != record.category:
				return false
			group.units += int(record.units)
			if group.units > MaterialOrder.MAX_UNITS:
				return false
			shipments[source_serial] = group
		var manifest: Array = record.get("manifest", [])
		for i in range(manifest.size()):
			var entry: Dictionary = manifest[i]
			if not by_id.has(entry.job_id) or seen.has(entry.job_id):
				return false
			var job: Dictionary = by_id[entry.job_id]
			if job.units != entry.units or job.lot_serial != record.serial or job.category != record.category:
				return false
			if job.emergency != (record.supply_source != Logistics.SOURCE_ORDINARY):
				return false
			if job.superseded and (record.supply_source != Logistics.SOURCE_ORDINARY or (not record.cancel_requested and job.id not in record.canceled_jobs)):
				return false
			if i == 0 and (job.target != record.target or job.diagnosis_at > record.diagnosis_at):
				return false
			seen[job.id] = true
	if seen.size() != by_id.size():
		return false
	for job in repair_jobs.export_state().jobs:
		if job.procedure != _repair_procedure(job.target) or (job.emergency and job.target != Warehouse.REPLACEMENT_TARGET):
			return false
		if job.target in Electrical.CONTACT_TARGETS:
			if job.category != Electrical.TIE_REPAIR_CATEGORY or job.units != Electrical.TIE_REPAIR_UNITS or job.occurrence <= 0 or job.occurrence > electrical.contact_serial(job.target):
				return false
		elif job.target == Warehouse.REPLACEMENT_TARGET:
			if job.category != Warehouse.REPLACEMENT_CATEGORY or job.units != Warehouse.REPLACEMENT_UNITS or job.occurrence != 0:
				return false
		else:
			return false
		if job.lot_serial == 0 and not _job_matches_requirement(job, _repair_requirement(job.target)):
			return false
	return true

# A failed field procedure retains intact cargo until actual bay unloading.
# Find the exact outcome, never infer failure from absence of a success.
func _contact_repair_outcome(target: String, order_id: int, saved_logistics: Dictionary) -> Dictionary:
	for pending in saved_logistics.pending_services:
		if pending.order == order_id and pending.kind == Logistics.REPAIR and pending.target == target:
			return pending
	var received: Dictionary = electrical.service_evidence(target).outcomes.get(Logistics.REPAIR, {})
	return received if received.get("order") == order_id else {}

func _valid_material_repair_boundary(saved_logistics: Dictionary, now: int) -> bool:
	var held := {}
	for cargo: MaterialOrder in _material_assignments.values():
		if cargo.live_order_status() != MaterialOrder.RETURN_WAIT:
			continue
		var record: Dictionary = cargo.export_state().order
		var drone: String = record.drone
		if held.has(drone) or not saved_logistics.drones.has(drone) or drone not in saved_logistics.bays[Logistics.REPAIR_BAY].slots or saved_logistics.drones[drone].disabled or saved_logistics.drones[drone].routine or saved_logistics.missions.has(drone) or saved_logistics.retrievals.has(drone) or record.service_order >= saved_logistics.next_order:
			return false
		if record.target in Electrical.CONTACT_TARGETS:
			var outcome := _contact_repair_outcome(record.target, record.service_order, saved_logistics)
			if outcome.get("success") != false or outcome.get("drone") != drone or now < int(outcome.get("completed_at", now)) + Logistics.SCRAP_RETURN_SECONDS:
				return false
		held[drone] = true
	var local_cargo := material_for_target(Warehouse.REPLACEMENT_TARGET)
	var local_order: Dictionary = local_cargo.export_state().order if local_cargo != null and not local_cargo.is_shared_shipment() else {}
	if not _valid_handler_delivery_boundary(local_order, saved_logistics, now):
		return false
	for target in Electrical.CONTACT_TARGETS:
		if not _valid_contact_material_boundary(target, saved_logistics, now):
			return false
	return true

func _valid_contact_material_boundary(target: String, saved_logistics: Dictionary, now: int) -> bool:
	var contact_cargo := material_for_target(target)
	var order: Dictionary = contact_cargo.export_state().order if contact_cargo != null and not contact_cargo.is_shared_shipment() else {}
	if not order.is_empty() and order.diagnosis_at >= 0:
		if order.category != Electrical.TIE_REPAIR_CATEGORY or order.units != Electrical.TIE_REPAIR_UNITS or order.diagnosis_at < SCENARIO_START_SECONDS or order.diagnosis_at > now:
			return false
	if not order.is_empty() and order.phase == MaterialOrder.CONSUMED:
		var pending_success := false
		for report in saved_logistics.pending_services:
			if report.kind == Logistics.REPAIR and report.target == target and report.order == order.service_order and report.drone == order.drone and report.success:
				pending_success = true
		if not pending_success:
			return false
	# Conversely, undelivered successful work needs its consumed identity.
	for report in saved_logistics.pending_services:
		if report.kind == Logistics.REPAIR and report.target == target and report.success:
			if order.is_empty() or order.phase != MaterialOrder.CONSUMED or order.service_order != report.order or order.drone != report.drone:
				return false
	var bound := false
	for id in saved_logistics.missions:
		var mission: Dictionary = saved_logistics.missions[id]
		if mission.kind != Logistics.REPAIR or mission.target != target:
			continue
		if mission.remaining > Logistics.mission_return_seconds(mission):
			if order.is_empty() or order.phase != MaterialOrder.CARRIED or order.drone != id or order.service_order != mission.order or order.diagnosis_at > mission.started_at:
				return false
			# An in-flight job can become obsolete while its actual cargo and
			# mission remain valid. The reciprocal job boundary validates
			# identity; work revalidates the current evidence and occurrence.
			var job := repair_jobs.job_for(target)
			if job.is_empty() or job.id != order.job_id or job.occurrence <= 0:
				return false
			bound = true
		else:
			var outcome := _contact_repair_outcome(target, mission.order, saved_logistics)
			if outcome.is_empty():
				return false
			if not outcome.success:
				# The reverse direction matters: removing both the failed lot
				# and its authorization must not make the saved mission valid.
				if order.is_empty() or order.phase != MaterialOrder.FAILED_RETURN or order.drone != id or order.service_order != mission.order:
					return false
				bound = true
	return order.is_empty() or order.phase not in [MaterialOrder.CARRIED, MaterialOrder.FAILED_RETURN] or bound

# A delivery has no external repair report. Its reciprocal record stays
# with the station order until the drone returns and local work completes.
func _valid_handler_delivery_boundary(order: Dictionary, saved_logistics: Dictionary, now: int) -> bool:
	var local_order: bool = not order.is_empty() and order.target == Warehouse.REPLACEMENT_TARGET
	if warehouse.local_replacement_work() != (local_order and order.phase == MaterialOrder.LOCAL_STAGED):
		return false
	if local_order:
		if order.category != Warehouse.REPLACEMENT_CATEGORY or order.units != Warehouse.REPLACEMENT_UNITS or order.diagnosis_at < SCENARIO_START_SECONDS or order.diagnosis_at > now:
			return false
		if order.phase in [MaterialOrder.LOCAL_STAGED, MaterialOrder.LOCAL_CONSUMED] and not warehouse.valid_local_replacement_custody(order.diagnosis_at, order.phase == MaterialOrder.LOCAL_CONSUMED, now):
			return false
	var bound := false
	for id in saved_logistics.missions:
		var mission: Dictionary = saved_logistics.missions[id]
		if not mission.get("delivery", false):
			continue
		if not local_order or bound or order.drone != id or order.service_order != mission.order or order.diagnosis_at > mission.started_at or order.supply_source != mission.get("supply_source", Logistics.SOURCE_ORDINARY):
			return false
		if mission.remaining > Logistics.mission_return_seconds(mission):
			var before_pickup: bool = mission.get("emergency", false) and mission.remaining > Logistics.mission_duration(mission) - Logistics.emergency_pickup_at(mission)
			if order.phase != (MaterialOrder.EMERGENCY_PICKUP if before_pickup else MaterialOrder.CARRIED):
				return false
			var requirement := warehouse.replacement_requirement()
			if requirement.is_empty() or requirement.diagnosis_at != order.diagnosis_at:
				return false
		else:
			if order.phase not in [MaterialOrder.LOCAL_STAGED, MaterialOrder.LOCAL_CONSUMED, MaterialOrder.FAILED_RETURN, MaterialOrder.DEPOT_RETURNED, MaterialOrder.RACK_RETURNED]:
				return false
			var accepted_delivery: bool = order.phase in [MaterialOrder.LOCAL_STAGED, MaterialOrder.LOCAL_CONSUMED]
			var wait_finished := now >= Logistics.mission_work_end(mission) + Logistics.DELIVERY_WAIT_SECONDS
			if mission.has("delivery_route") != (accepted_delivery and wait_finished):
				return false
			if mission.has("delivery_route"):
				var deadline := Logistics.mission_work_end(mission) + Logistics.DELIVERY_WAIT_SECONDS
				var installed_by_deadline: bool = order.phase == MaterialOrder.LOCAL_CONSUMED and warehouse.valid_local_replacement_custody(order.diagnosis_at, true, deadline)
				if (mission.delivery_route == Logistics.DELIVERY_ROUTE_SCRAP) != installed_by_deadline:
					return false
			if order.supply_source != Logistics.SOURCE_ORDINARY:
				if order.phase == MaterialOrder.FAILED_RETURN and mission.remaining <= Logistics.RETURN_SECONDS:
					return false
				if order.phase in [MaterialOrder.DEPOT_RETURNED, MaterialOrder.RACK_RETURNED] and mission.remaining > Logistics.RETURN_SECONDS:
					return false
		bound = true
	return not local_order or order.drone.is_empty() or order.phase == MaterialOrder.RETURN_WAIT or bound

# Compare the bounded recovered-lot receipt to physical mission and report
# evidence. Fixture terminal lots never masquerade as real recovered cargo.
func _valid_recovered_contacts(records: Dictionary, saved_logistics: Dictionary, now: int) -> bool:
	if records.size() > Electrical.CONTACT_TARGETS.size():
		return false
	var orders := {}
	for target in records:
		if target not in Electrical.CONTACT_TARGETS or not records[target] is Dictionary or records[target].is_empty():
			return false
		var order: Variant = records[target].get("order")
		if not order is int or orders.has(order):
			return false
		orders[order] = true
	for target in Electrical.CONTACT_TARGETS:
		if not _valid_recovered_contact(target, records.get(target, {}), saved_logistics, now):
			return false
	return true

func _valid_recovered_contact(target: String, record: Dictionary, saved_logistics: Dictionary, now: int) -> bool:
	var latest: Dictionary = electrical.service_evidence(target).outcomes.get(Logistics.REPAIR, {})
	for report in saved_logistics.pending_services:
		if report.kind == Logistics.REPAIR and report.target == target and report.order > int(latest.get("order", 0)):
			latest = report
	if record.is_empty():
		return not latest.get("success", false)
	if not _reclamation_production or record.size() != 7 or not record.get("order") is int or record.order < 1 or record.order >= saved_logistics.next_order or not record.get("drone") is String or not record.get("completed_at") is int or record.completed_at < SCENARIO_START_SECONDS + Logistics.DISPATCH_SECONDS + Logistics.SERVICE_SECONDS or record.completed_at > now or not record.get("remaining") is int or not record.get("accepted") is int or not record.get("diverted") is int or record.remaining < 0 or record.accepted < 0 or record.diverted < 0 or record.remaining > Electrical.TIE_RECOVERED_UNITS or record.accepted > Electrical.TIE_RECOVERED_UNITS or record.diverted > Electrical.TIE_RECOVERED_UNITS or record.remaining + record.accepted + record.diverted != Electrical.TIE_RECOVERED_UNITS or record.get("phase") not in [RECOVERED_DRONE, RECOVERED_ACCEPTED]:
		return false
	if latest.is_empty() or record.order > latest.order:
		return false
	if latest.success or record.order == latest.order:
		if not latest.success or record.order != latest.order or record.drone != latest.drone or record.completed_at != latest.completed_at:
			return false
	elif record.phase != RECOVERED_ACCEPTED:
		return false
	if not record.drone.begins_with("RD-") or not record.drone.substr(3).is_valid_int():
		return false
	var serial := int(record.drone.substr(3))
	if serial < 1 or serial >= saved_logistics.bays[Logistics.REPAIR_BAY].next_serial or record.drone != "RD-%02d" % serial:
		return false
	var mission: Dictionary = saved_logistics.missions.get(record.drone, {})
	if record.phase == RECOVERED_DRONE:
		return record.remaining == Electrical.TIE_RECOVERED_UNITS and mission.get("order") == record.order and mission.get("kind") == Logistics.REPAIR and mission.get("target") == target and mission.get("scrap_return", false) and mission.remaining > Logistics.RETURN_SECONDS and mission.remaining <= Logistics.SCRAP_RETURN_SECONDS and record.completed_at == Logistics.mission_work_end(mission) and not _contact_return_reserved(target)
	if record.remaining != 0 or now < record.completed_at + Logistics.SCRAP_HANDOFF_SECONDS:
		return false
	if mission.get("order") == record.order:
		return mission.get("target") == target and mission.get("kind") == Logistics.REPAIR and mission.get("scrap_return", false) and mission.remaining <= Logistics.RETURN_SECONDS and record.completed_at == Logistics.mission_work_end(mission)
	return now >= record.completed_at + Logistics.SCRAP_RETURN_SECONDS

func _valid_equipment_service_boundary(saved_logistics: Dictionary, now: int) -> bool:
	var seen_orders := {}
	# Physical completion precedes report delivery; a pending successful
	# reclamation repair also requires equipment-owned clearing evidence.
	for report in saved_logistics.pending_services:
		if report.kind == Logistics.REPAIR and report.success and report.target in Reclamation.IDS:
			if not reclamation.has_repair_clear_evidence(report.target, report.completed_at):
				return false
	for report in saved_logistics.rota.pending:
		if report.target in Electrical.CONTACT_TARGETS:
			if not electrical.valid_contact_evidence(report.target, report):
				return false
		elif report.has("occurrence"):
			return false
		elif report.target in Reclamation.IDS:
			if not Reclamation.valid_service_finding(report.finding) or (report.finding == Reclamation.TELEMETRY_FINDING and report.target != Reclamation.RCL):
				return false
		elif report.target not in Warehouse.EXTERNAL_TARGETS or not Warehouse.valid_service_finding(report.finding):
			return false
	for target in SERVICE_TARGETS:
		var evidence := _equipment_service_evidence(target)
		var latest: Dictionary = saved_logistics.rota.latest.get(target, {})
		if evidence.last != latest:
			return false
		for kind in evidence.outcomes:
			var report: Dictionary = evidence.outcomes[kind]
			if report.completed_at < SCENARIO_START_SECONDS + Logistics.DISPATCH_SECONDS + Logistics.SERVICE_SECONDS or report.completed_at > now or report.order >= saved_logistics.next_order or seen_orders.has(report.order):
				return false
			seen_orders[report.order] = true
			var prefix := "ID-" if kind == Logistics.INSPECT else "RD-"
			if not report.drone.begins_with(prefix) or not report.drone.substr(3).is_valid_int():
				return false
			var serial := int(report.drone.substr(3))
			var bay_id := Logistics.INSPECTION_BAY if kind == Logistics.INSPECT else Logistics.REPAIR_BAY
			if serial < 1 or serial >= saved_logistics.bays[bay_id].next_serial or report.drone != ("%s%02d" % [prefix, serial]):
				return false
			if kind == Logistics.INSPECT and report.success:
				if latest.is_empty() or latest.acquired_at < report.completed_at:
					return false
			for pending in saved_logistics.pending_services:
				if pending.order == report.order or (pending.kind == kind and pending.target == target and pending.order <= report.order):
					return false
			for id in saved_logistics.missions:
				var mission: Dictionary = saved_logistics.missions[id]
				if mission.order == report.order and (mission.get("delivery", false) or id != report.drone or mission.kind != kind or mission.target != report.target or mission.remaining > Logistics.mission_return_seconds(mission) or Logistics.mission_work_end(mission) != report.completed_at):
					return false
	# A returning mission must have exactly one completion outcome, pending
	# delivery or already received. Work must never silently disappear on load.
	# Each completed order is retained as a pending or received outcome.
	for id in saved_logistics.missions:
		var mission: Dictionary = saved_logistics.missions[id]
		if mission.kind == Logistics.COLLECT_SCRAP or mission.remaining > Logistics.mission_return_seconds(mission) or mission.get("delivery", false):
			continue
		var matches := int(seen_orders.has(mission.order))
		for pending in saved_logistics.pending_services:
			if pending.order == mission.order:
				matches += 1
		if matches != 1:
			return false
	return true

# A saved station is always outside the internal router-to-DATA handoff.
# Validate the cross-owner identities without receiving or reading content.
func _valid_remote_archive_boundary() -> bool:
	var services := network.remote_services
	if services.has_completed_receipts():
		return false
	if external_world.has_weather_installations() and not archive.contains(WeatherPackage.ID):
		return false
	for job in services.jobs.values():
		# The accepted attempt retains the immutable package identity even if
		# the operator clears RAM later; durable source possession must remain.
		if job.request.kind == "UPLOAD" and not archive.contains(WeatherPackage.ID):
			return false
		if job.request.kind == "DOWNLOAD" and archive.contains(job.request.content):
			return false
	var outbox := external_world.weather_outbox()
	var weather_records := archive.weather_records()
	for source in weather_records:
		var report: Dictionary = weather_records[source]
		var installed := external_world.weather_installation(source)
		if installed.is_empty() or not WeatherReport.valid_observation(WeatherReport.observation(source,report.issued_at),source,installed.installed_at,scenario_seconds()) or (outbox.has(source) and outbox[source].issued_at <= report.issued_at):
			return false
	var event_payloads := archive.weather_event_payloads()
	for report in event_payloads:
		if not external_world.valid_received_event(report,scenario_seconds()):
			return false
	if not external_world.valid_event_delivery_history(event_payloads):
		return false
	for id in Authored.DEFINITIONS:
		if not archive.contains(id):
			continue
		var definition := Authored.definition(id)
		if services.descriptor(definition.source, id) != definition.descriptor:
			return false
	return true

# Verify that a zero-time dependency reconciliation would leave all saved
# owner state unchanged. This runs only on the detached candidate, never
# the live session, and does not observe alerts or remote RF conditions.
func _validate_restored_supply() -> bool:
	var requests := _power_requests(false)
	for request in requests:
		var consumer := electrical.consumer_reading(request.id)
		if consumer.is_empty() or consumer.requested_kw != request.requested_kw or consumer.minimum_kw != request.minimum_kw:
			return false
	if hf_link.active() and satellites.reserves_rack(hf_link.assigned_rack()):
		return false
	if vhf_link != null and vhf_link.active():
		if satellites.reserves_rack(vhf_link.assigned_rack()) or (hf_link.active() and hf_link.assigned_rack() == vhf_link.assigned_rack()):
			return false
	var electronics_before := communications.export_state()
	var hf_before := hf_link.export_state()
	var vhf_before := vhf_link.export_state() if vhf_link != null else {}
	var satellites_before := satellites.export_state()
	communications.refresh_supply(_communications_allocation(requests))
	_refresh_terrestrial_local()
	_refresh_satellite_local()
	_refresh_terrestrial_local()
	_refresh_satellite_local()
	return communications.export_state() == electronics_before and hf_link.export_state() == hf_before and (vhf_link == null or vhf_link.export_state() == vhf_before) and satellites.export_state() == satellites_before

# Reconciliation of a throwaway alert manager must be idempotent, including
# clocks for sources with no conditions. Do not publish a new observation.
func _validate_restored_alerts() -> bool:
	var snapshot := alerts.export_state()
	if snapshot.sources.size() != _alert_sources.size():
		return false
	var checker := Alerts.new()
	if not checker.restore_state(snapshot, scenario_seconds()):
		return false
	for source in _alert_sources:
		if not snapshot.sources.has(source) or snapshot.source_times.get(source) != scenario_seconds():
			return false
		var collector: Callable = _alert_sources[source]
		var conditions: Variant = collector.call()
		if not conditions is Array or not checker.replace_source_conditions(source, conditions, scenario_seconds()):
			return false
		# STALE reconciliation retains prior details; verify the identity and
		# fixed route/description against the owner's retained condition too.
		for condition in conditions:
			var record: Dictionary = snapshot.sources[source].get(condition.id, {})
			if record.is_empty() or record.severity != condition.severity or record.caption != condition.caption or record.description != condition.description or record.equipment_id != condition.get("equipment_id", ""):
				return false
			var route: Dictionary = condition.get("destination", {})
			var normalized := {} if route.is_empty() else {"system": route.system, "instrument": route.instrument, "equipment": route.get("equipment", "")}
			if record.destination != normalized:
				return false
	return checker.export_state() == snapshot

# Last-interval traffic has interval-start rack assignments and may include
# a formerly active mode. Do not rebuild it from current rack assignments.
func _validate_restored_traffic(sample: Dictionary) -> bool:
	if sample.size() != 2 or not sample.get("interval_end") is int or not sample.get("uplinks") is Dictionary:
		return false
	var rows: Dictionary = sample.uplinks
	if elapsed_seconds() == 0:
		return sample.interval_end == -1 and rows.is_empty()
	var required := ["HF-01", "SAT-01", "SAT-02"]
	if vhf_link != null:
		required.append("VHF-01")
	if sample.interval_end != scenario_seconds() or rows.size() not in [required.size(), required.size() + 1]:
		return false
	for id in required:
		if not rows.has(id):
			return false
	var routed := network.interval_bytes()
	for id in routed:
		if not rows.has(id):
			return false
	for id in rows:
		if id not in required and id != Satellites.LONG_RANGE_ID:
			return false
		var row: Variant = rows[id]
		if not row is Dictionary or row.size() != 5 or row.get("rack") not in ["", "NET-01", "NET-02"]:
			return false
		for field in ["native_tx", "native_rx", "routed_tx", "routed_rx"]:
			if not row.get(field) is int or row[field] < 0:
				return false
		var native: Dictionary
		if id in ["HF-01", "VHF-01"]:
			native = terrestrial_radio(id).interval_bytes()
		elif id == Satellites.LONG_RANGE_ID:
			native = satellites.long_range_session().interval_bytes()
		else:
			native = satellites.data_session(id).interval_bytes()
		var routed_sample: Dictionary = routed.get(id, {})
		if row.native_tx != native.tx or row.native_rx != native.rx or row.routed_tx != routed_sample.get("tx", 0) or row.routed_rx != routed_sample.get("rx", 0):
			return false
		if row.rack.is_empty() and row.native_tx + row.native_rx + row.routed_tx + row.routed_rx != 0:
			return false
		if rows.has(Satellites.LONG_RANGE_ID) and id in Satellites.IDS and (not row.rack.is_empty() or row.native_tx + row.native_rx + row.routed_tx + row.routed_rx != 0):
			return false
	return true
