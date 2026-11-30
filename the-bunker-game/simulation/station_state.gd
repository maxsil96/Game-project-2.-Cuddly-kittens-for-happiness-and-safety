extends RefCounted
## Shared simulation timeline and authoritative subsystem instances.
enum Status { NOMINAL, FAULT, NO_TELEMETRY }

const STATION_NAME := "MERIDIAN STATION"
# Scenario-local epoch, three days before the playable start.
const SCENARIO_EPOCH := "2026-02-09T08:00:00"
const SCENARIO_START_SECONDS := 3 * 86400
const INITIAL_COMMS_OUTAGE_SECONDS := 3 * 86400
const ELECTRONICS_ALERT_SOURCE := "communications.electronics"

const Alerts = preload("res://simulation/station_alerts.gd")
const Electrical = preload("res://simulation/electrical/electrical_system.gd")
const ElectricalDiagnostics = preload("res://simulation/electrical/electrical_diagnostics.gd")
const Communications = preload("res://simulation/communications/communications_system.gd")
const HFLink = preload("res://simulation/communications/hf_link.gd")
const StationEnvironment = preload("res://simulation/station_environment.gd")
const Satellites = preload("res://simulation/communications/satellite_system.gd")
const Infrastructure = preload("res://simulation/communications/external_infrastructure.gd")
const NetworkRouter = preload("res://simulation/communications/network_router.gd")
const OrbitCatalogue = preload("res://simulation/communications/orbital_catalogue.gd")

var alerts := Alerts.new()
# Explicit source collectors owned by station composition; no global registry.
var _alert_sources: Dictionary = {}
var electrical := Electrical.new()
var electrical_diagnostics := ElectricalDiagnostics.new()
var communications := Communications.new()
var actual_orbits: OrbitCatalogue
var known_orbits: OrbitCatalogue
var known_orbit_revision := 0
var external_world: Infrastructure
var hf_link: HFLink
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
func _init(scenario_fixture: RefCounted = null) -> void:
	if scenario_fixture == null:
		actual_orbits = OrbitCatalogue.new(true)
		known_orbits = OrbitCatalogue.new()
	external_world = Infrastructure.new(actual_orbits, scenario_fixture)
	hf_link = HFLink.new(external_world)
	satellites = Satellites.new(external_world, known_orbits, scenario_fixture)
	network = NetworkRouter.new(external_world, known_orbits, scenario_fixture)
	_epoch_unix = Time.get_unix_time_from_datetime_string(SCENARIO_EPOCH)
	# Preserve the 100 kW base budget; initial anti-icing adds 2 kW. Assignment and priority remain
	# ordinary electrical configuration, not communications-owned state.
	var priority := 3
	for request in _power_requests():
		var registered := electrical.register_consumer(request.id, "FDR-01",
			request.requested_kw, request.minimum_kw, priority, request.nominal_kw, request.description)
		assert(registered, "Invalid installed communications consumer")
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
	return result

func _power_requests() -> Array[Dictionary]:
	var requests := communications.requests()
	requests.append_array(satellites.heater_requests())
	return requests

func _collect_communications_requests() -> void:
	var accepted := electrical.set_consumer_requests(_power_requests())
	assert(accepted, "Invalid communications power requests")

func _communications_allocation() -> Dictionary:
	var allocation := {}
	for request in _power_requests():
		allocation[request.id] = electrical.consumer_reading(request.id).delivered_kw
	return allocation

# Commands re-solve without integrating time. Publish a coherent current supply.
func refresh_communications_power() -> void:
	_collect_communications_requests()
	communications.refresh_supply(_communications_allocation())
	_refresh_hf_local()
	_refresh_satellite_local()
	# Recompute availability after any interrupted reservation is released.
	_refresh_hf_local()
	_refresh_satellite_local()
	network.refresh_local(scenario_seconds(), network_uplinks(scenario_seconds()))
	electrical_diagnostics.observe(electrical.readings(), scenario_seconds())
	satellites.observe_alerts()
	_observe_external_comms()
	_refresh_alerts()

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

func network_uplinks(now: int) -> Array[Dictionary]:
	var links: Array[Dictionary] = [hf_link.network_uplink()]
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

func electrical_report() -> Dictionary:
	return ElectricalDiagnostics.summarize(electrical.readings())

func _refresh_satellite_local() -> void:
	for i in range(Satellites.IDS.size()):
		var id: String = Satellites.IDS[i]
		var heater := electrical.consumer_reading("HTG-0%d" % (i + 1))
		satellites.refresh_local(id, communications.is_satellite_rf_ready(id), communications.is_ready(id), heater.delivered_kw)
		var data = satellites.data_session(id)
		var rack: String = data.rack
		satellites.refresh_data_local(id, communications.is_ready(rack), _rack_free(rack, id))
	var shared_rack: String = satellites.long_range_session().rack
	satellites.refresh_long_range_local(communications.is_ready(shared_rack), _rack_free(shared_rack, Satellites.LONG_RANGE_ID))

func _refresh_hf_local() -> void:
	var rack := hf_link.assigned_rack()
	hf_link.refresh_local(communications.is_ready("HF-01"), communications.is_ready(rack), _rack_free(rack, "HF-01"))

func _rack_free(rack: String, owner: String) -> bool:
	if rack.is_empty():
		return false
	if owner != "HF-01" and hf_link.active() and hf_link.assigned_rack() == rack:
		return false
	return not satellites.reserves_rack(rack, owner)

# Model input for integration tests; operator startup uses the command boundary.
func set_communications_power(id: String, enabled: bool) -> bool:
	if not communications.set_power_intent(id, enabled):
		return false
	refresh_communications_power()
	return true

func advance(seconds: float) -> void:
	if is_finite(seconds) and seconds > 0.0:
		_elapsed += seconds
		var target := floori(_elapsed + 0.000001)
		# Capture direct scenario inputs only at a whole-second boundary,
		# not on every fractional frame. Commands already refresh explicitly.
		if _stepped_seconds < target:
			electrical_diagnostics.observe_history(electrical.readings(), scenario_seconds())
		while _stepped_seconds < target:
			_collect_communications_requests()
			# step() integrates the current solution, then forecasts the next one.
			# Preserve the allocation before stepping to give both models the same interval.
			var allocation := _communications_allocation()
			communications.refresh_supply(allocation)
			_refresh_hf_local()
			_refresh_satellite_local()
			electrical.step()
			# Link tasks use equipment readiness during this interval, not readiness
			# newly achieved by POST at its end.
			var start_links := network_uplinks(scenario_seconds())
			var racks := {"HF-01": hf_link.assigned_rack()}
			for id in Satellites.IDS:
				racks[id] = satellites.data_session(id).rack if not satellites.long_range_active() else ""
			if satellites.long_range_active():
				racks[Satellites.LONG_RANGE_ID] = satellites.long_range_session().rack
			external_world.advance_interval()
			hf_link.advance_interval(scenario_seconds() + 1)
			satellites.advance_interval(scenario_seconds() + 1, environment.conditions(), allocation)
			var end_links := network_uplinks(scenario_seconds() + 1)
			# A native transfer that finished this second already used its interval.
			for i in range(end_links.size()):
				end_links[i].busy = end_links[i].busy or start_links[i].busy
			network.advance_interval(scenario_seconds() + 1, end_links)
			_capture_comms_traffic(scenario_seconds() + 1, racks)
			var post_failure_observed := communications.advance_interval(allocation)
			_stepped_seconds += 1
			# Establish observed failures before the next allocation can make
			# them stale. The session publishes only after both reconciliations.
			if post_failure_observed and _alert_sources.has(ELECTRONICS_ALERT_SOURCE):
				_reconcile_alert_source(ELECTRONICS_ALERT_SOURCE)
			refresh_communications_power()

func _capture_comms_traffic(now: int, racks: Dictionary) -> void:
	var routed := network.interval_bytes()
	var uplinks := {}
	for id in racks:
		var native: Dictionary
		if id == "HF-01":
			native = hf_link.interval_bytes()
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
