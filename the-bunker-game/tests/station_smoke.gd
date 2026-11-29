extends SceneTree
const State = preload("res://simulation/station_state.gd")
const Session = preload("res://simulation/station_session.gd")
var failures := 0
var notifications := 0

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _run() -> void:
	var state := State.new()
	check(state.station_datetime().day == 12 and state.station_datetime().hour == 8, "Scenario begins on 12 February at 08:00")
	check(state.scenario_seconds() == 259200 and state.elapsed_seconds() == 0, "One timeline starts at T+72h / playable zero")
	_test_communications()
	check(state.external_comms_status == State.Status.FAULT, "Initial communications fault")
	check(state.power_status == State.Status.NOMINAL, "Initial power condition")
	check(state.habitat_status == State.Status.NO_TELEMETRY, "Unknown telemetry")
	check(state.comms_outage_seconds() == 259200, "Initial outage duration")
	state.advance(0.5)
	check(state.elapsed_seconds() == 0, "Fractional second")
	state.advance(0.5)
	check(state.elapsed_seconds() == 1 and state.scenario_seconds() == 259201, "Accumulated second advances both time references")
	state.advance(-20.0)
	check(state.elapsed_seconds() == 1, "Negative delta rejected")
	state.advance(57600.0 - 1.0)
	check(state.station_datetime().day == 13 and state.station_datetime().hour == 0, "Calendar day rollover")
	check(state.comms_outage_seconds() == 259200 + 57600, "Outage ages with station time")
	var session := Session.new()
	root.add_child(session)
	session.set_physics_process(false)
	session.readings_changed.connect(func() -> void: notifications += 1)
	session.advance(0.5)
	check(notifications == 0, "No notification before whole second")
	session.advance(0.5)
	check(notifications == 1, "One notification on second boundary")
	session.advance(2.0)
	check(notifications == 2 and session.state.elapsed_seconds() == 3, "Coalesced update for larger delta")
	var before_command := session.state.elapsed_seconds()
	var before_powered: int = session.state.communications.equipment_reading("HF-01").powered_seconds
	check(session.electrical_command("open", "FDR-01").accepted, "Isolate communications feeder")
	check(session.state.communications.equipment_reading("HF-01").power_state == "UNPOWERED", "Accepted electrical command refreshes consumer immediately")
	check(session.state.elapsed_seconds() == before_command and session.state.communications.equipment_reading("HF-01").powered_seconds == before_powered, "Command integrates no time")
	check(session.electrical_command("close", "FDR-01").accepted, "Restore communications feeder")
	check(session.state.communications.equipment_reading("HF-01").power_state == "POWERED", "Restored power is not link readiness")
	check(session.state.external_comms_status == State.Status.FAULT, "Electrical restoration cannot restore unmodeled external link")
	session.queue_free()
	await process_frame
	print("Station smoke: %d failure(s)" % failures)
	quit(0 if failures == 0 else 1)

func _test_communications() -> void:
	var station := State.new()
	var model = station.electrical
	var comms = station.communications
	check(comms.readings().size() == 6, "Six independently registered electronics units")
	check(is_equal_approx(model.readings().demand_kw, 100.0), "Initial demand conserved")
	check(is_equal_approx(model.consumer_reading("RESIDUAL").requested_kw, 98.3), "Only nominal real loads replace residual")
	for unit in comms.readings():
		var consumer: Dictionary = model.consumer_reading(unit.id)
		check(not consumer.is_empty() and is_equal_approx(consumer.requested_kw, unit.rated_kw)
			and is_equal_approx(consumer.minimum_kw, unit.rated_kw) and unit.power_state == "POWERED", "Registered binary powered device " + unit.id)
	var detached: Dictionary = comms.equipment_reading("HF-01")
	detached.power_requested = false
	check(comms.equipment_reading("HF-01").power_requested, "Detached communications telemetry")
	check(not station.set_communications_power("INVALID", false), "Reject unknown equipment")
	check(station.set_communications_power("HF-01", false), "Model power intent off")
	check(comms.equipment_reading("HF-01").power_state == "OFF" and is_zero_approx(model.consumer_reading("HF-01").requested_kw), "Off is distinct from shed")
	check(is_equal_approx(model.readings().demand_kw, 99.88), "Dynamic demand is not residual replacement")
	check(station.set_communications_power("HF-01", true), "Model power intent on")
	check(model.assign_consumer("HF-01", "FDR-02"), "Reassign real consumer")
	station.advance(1.0)
	check(comms.equipment_reading("HF-01").power_state == "UNPOWERED" and comms.equipment_reading("HF-01").power_requested, "Unavailable bus retains intent")
	check(comms.equipment_reading("NET-01").powered_seconds == 1, "Other consumer advances independently")
	check(model.assign_consumer("HF-01", "FDR-01"), "Restore feed")
	station.advance(1.0)
	check(comms.equipment_reading("HF-01").powered_seconds == 1, "Powered interval counted after restoration")
	# Exhaust the source during the interval: the next forecast is unpowered,
	# but the actual last interval must still count as supplied.
	for unit in comms.readings():
		if unit.id != "HF-01":
			station.set_communications_power(unit.id, false)
	model.set_consumer_request("RESIDUAL", 0.0)
	model.set_geothermal_factor(0.0)
	model.set_solar_factor(0.0)
	model.set_battery_energy("BAT-A", 0.12 / 3600.0 / 0.95)
	station.advance(1.0)
	var hf: Dictionary = comms.equipment_reading("HF-01")
	check(hf.last_interval_powered and is_equal_approx(hf.last_interval_kw, 0.12), "Dependent model uses integrated allocation")
	check(hf.power_state == "UNPOWERED" and hf.powered_seconds == 2, "Next forecast differs after battery exhaustion")
	check(is_equal_approx(model.readings().last_interval.served_kwh, 0.12 / 3600.0), "Electrical energy matches communications interval")
	station.advance(1.0)
	hf = comms.equipment_reading("HF-01")
	check(not hf.last_interval_powered and hf.powered_seconds == 2, "Unpowered interval does not advance supplied time")
