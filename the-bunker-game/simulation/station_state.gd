extends RefCounted
## Shared simulation timeline and authoritative subsystem instances.
enum Status { NOMINAL, FAULT, NO_TELEMETRY }

const STATION_NAME := "MERIDIAN STATION"
# Scenario-local epoch, three days before the playable start.
const SCENARIO_EPOCH := "2026-02-09T08:00:00"
const SCENARIO_START_SECONDS := 3 * 86400
const INITIAL_COMMS_OUTAGE_SECONDS := 3 * 86400

const Electrical = preload("res://simulation/electrical/electrical_system.gd")
const Communications = preload("res://simulation/communications/communications_system.gd")
const HFLink = preload("res://simulation/communications/hf_link.gd")
const StationEnvironment = preload("res://simulation/station_environment.gd")
const Satellites = preload("res://simulation/communications/satellite_system.gd")

var electrical := Electrical.new()
var communications := Communications.new()
const Infrastructure = preload("res://simulation/communications/external_infrastructure.gd")
const NetworkRouter = preload("res://simulation/communications/network_router.gd")
var external_world := Infrastructure.new()
var hf_link := HFLink.new(external_world)
var environment := StationEnvironment.new()
var satellites := Satellites.new(external_world)
var network := NetworkRouter.new(external_world)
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

func _init() -> void:
	_epoch_unix = Time.get_unix_time_from_datetime_string(SCENARIO_EPOCH)
	# Preserve the 100 kW base budget; initial anti-icing adds 2 kW. Assignment and priority remain
	# ordinary electrical configuration, not communications-owned state.
	var priority := 3
	for request in _power_requests():
		var registered := electrical.register_consumer(request.id, "FDR-01",
			request.requested_kw, request.minimum_kw, priority, request.nominal_kw)
		assert(registered, "Invalid installed communications consumer")
		priority += 1
	refresh_communications_power()

func _power_requests() -> Array[Dictionary]:
	var requests := communications.requests()
	requests.append_array(satellites.heater_requests())
	return requests

func _collect_communications_requests() -> void:
	for request in _power_requests():
		var current := electrical.consumer_reading(request.id)
		if current.requested_kw != request.requested_kw or current.minimum_kw != request.minimum_kw:
			var accepted := electrical.set_consumer_request(request.id, request.requested_kw, request.minimum_kw)
			assert(accepted, "Invalid communications power request")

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

func network_uplinks(now: int) -> Array[Dictionary]:
	var links: Array[Dictionary] = [hf_link.network_uplink()]
	links.append_array(satellites.network_uplinks(now))
	return links

func _refresh_satellite_local() -> void:
	for i in range(Satellites.IDS.size()):
		var id: String = Satellites.IDS[i]
		var heater := electrical.consumer_reading("HTG-0%d" % (i + 1))
		satellites.refresh_local(id, communications.is_satellite_rf_ready(id), communications.is_ready(id), heater.delivered_kw)
		var data = satellites.data_session(id)
		var rack: String = data.rack
		satellites.refresh_data_local(id, communications.is_ready(rack), _rack_free(rack, id))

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
			external_world.advance_interval()
			hf_link.advance_interval(scenario_seconds() + 1)
			satellites.advance_interval(scenario_seconds() + 1, environment.conditions(), allocation)
			var end_links := network_uplinks(scenario_seconds() + 1)
			# A native transfer that finished this second already used its interval.
			for i in range(end_links.size()):
				end_links[i].busy = end_links[i].busy or start_links[i].busy
			network.advance_interval(scenario_seconds() + 1, end_links)
			communications.advance_interval(allocation)
			_stepped_seconds += 1
			refresh_communications_power()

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
