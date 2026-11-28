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
	check(state.station_datetime().hour == 8, "Scenario begins at 08:00")
	check(state.external_comms_status == State.Status.FAULT, "Initial communications fault")
	check(state.power_status == State.Status.NOMINAL, "Initial power condition")
	check(state.habitat_status == State.Status.NO_TELEMETRY, "Unknown telemetry")
	check(state.comms_outage_seconds() == 259200, "Initial outage duration")
	state.advance(0.5)
	check(state.elapsed_seconds() == 0, "Fractional second")
	state.advance(0.5)
	check(state.elapsed_seconds() == 1, "Accumulated second")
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
	session.queue_free()
	await process_frame
	print("Station smoke: %d failure(s)" % failures)
	quit(0 if failures == 0 else 1)
