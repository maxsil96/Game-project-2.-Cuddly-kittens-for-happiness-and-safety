extends SceneTree
const Electrical = preload("res://simulation/electrical/electrical_system.gd")
const Session = preload("res://simulation/station_session.gd")
const State = preload("res://simulation/station_state.gd")
const Diagnostics = preload("res://simulation/electrical/electrical_diagnostics.gd")
const Profiler = preload("res://simulation/debug/simulation_profiler.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func near(actual: float, expected: float, message: String) -> void:
	check(absf(actual - expected) < 0.00001, "%s: expected %.6f, got %.6f" % [message, expected, actual])

func check_balance(model: Electrical) -> void:
	var r := model.readings()
	for bus in r.buses.values():
		near(bus.generation_kw + bus.battery_discharge_kw + bus.aux_discharge_kw + bus.import_kw,
			bus.served_kw + bus.battery_charge_kw + bus.aux_charge_kw + bus.local_charge_kw, "AC bus balance " + bus.id)
		check(bus.served_kw <= bus.demand_kw + 0.00001, "Served bounded")
	var demand_sum := 0.0
	var served_sum := 0.0
	for feeder in r.feeders:
		var requested := 0.0
		var delivered := 0.0
		for consumer in r.consumers:
			if consumer.feeder_id != feeder.id:
				continue
			requested += consumer.requested_kw
			delivered += consumer.delivered_kw
			check(consumer.delivered_kw >= 0.0 and consumer.delivered_kw <= consumer.requested_kw + 0.00001, "Consumer supply bounded")
			check(consumer.delivered_kw <= 0.00001 or consumer.delivered_kw + 0.00001 >= consumer.minimum_kw, "Minimum useful supply")
		near(feeder.demand_kw, requested, "Feeder demand derived")
		near(feeder.served_kw, delivered, "Feeder service derived")
		near(feeder.unserved_kw, requested - delivered, "Feeder deficit derived")
		check(delivered <= feeder.capacity_kw + 0.00001 and (feeder.connected or delivered <= 0.00001), "Feeder capacity and isolation")
		demand_sum += requested
		served_sum += delivered
	near(r.demand_kw, demand_sum, "Station request counted once")
	near(r.served_kw, served_sum, "Station delivery counted once")
	for bus in r.buses.values():
		var bus_requested := 0.0
		var bus_delivered := 0.0
		for feeder in r.feeders:
			if feeder.bus == bus.id:
				bus_requested += feeder.demand_kw
				bus_delivered += feeder.served_kw
		near(bus.demand_kw, bus_requested, "Bus demand derived from feeders")
		near(bus.served_kw, bus_delivered, "Bus supply derived from feeders")
	for unit in r.generators:
		check(unit.output_kw >= 0.0 and unit.output_kw <= unit.available_kw + 0.00001, "Generator bounded")
		check(unit.connected or unit.output_kw == 0.0, "Disconnected generator has no output")
	for bank in r.banks:
		check(bank.stored_kwh >= 0.0 and bank.stored_kwh <= bank.capacity_kwh, "Battery energy bounded")
		check(bank.ac_charge_kw + bank.solar_charge_kw <= bank.max_charge_kw + 0.00001, "Charge bounded")
		check(bank.discharge_kw <= bank.discharge_limit_kw + 0.00001, "Configured discharge bounded")
		check(bank.ac_charge_kw + bank.solar_charge_kw <= bank.charge_limit_kw + 0.00001, "Configured charge bounded")
		var forecast: float = bank.stored_kwh + bank.storage_power_kw / 3600.0
		check(forecast >= minf(bank.stored_kwh, bank.reserve_kwh) - 0.00001, "Reserve cannot be crossed by discharge")
		check(forecast <= maxf(bank.stored_kwh, bank.target_kwh) + 0.00001, "Charge target cannot be crossed")
		if bank.ac_charge_kw > 0.00001:
			for other in r.banks:
				check(other.discharge_kw <= 0.00001 or (bank.bus != other.bus and not r.tie.closed), "No AC charge while connected bank exports")
		check(bank.discharge_kw == 0.0 or bank.ac_charge_kw == 0.0, "No simultaneous AC input and output")
		near(bank.storage_power_kw, (bank.ac_charge_kw + bank.solar_charge_kw) * bank.efficiency - bank.discharge_kw / bank.efficiency, "Net stored power includes conversion losses")
		var next_energy: float = bank.stored_kwh + bank.storage_power_kw / 3600.0
		check(next_energy >= -0.00001 and next_energy <= bank.capacity_kwh + 0.00001, "Forecast storage bounds")
		check(bank.connected or (bank.ac_charge_kw == 0.0 and bank.discharge_kw == 0.0), "Isolated AC bank")
	var aux: Dictionary = r.auxiliary
	var aux_output: float = aux.output_kw.A + aux.output_kw.B + aux.recovery_kw
	check(aux_output >= 0.0 and aux_output <= aux.max_output_kw + 0.00001, "Shared AUX output bounded")
	check(aux.charge_kw >= 0.0 and aux.charge_kw <= aux.max_charge_kw + 0.00001, "AUX charge bounded")
	check(aux_output <= 0.00001 or aux.charge_kw <= 0.00001, "No AUX AC cycling")
	check(aux.stored_kwh >= 0.0 and aux.stored_kwh <= aux.capacity_kwh, "AUX energy bounded")
	var aux_next: float = aux.stored_kwh + aux.storage_power_kw / 3600.0
	check(aux_next >= -0.00001 and aux_next <= aux.capacity_kwh + 0.00001, "AUX forecast bounded")
	for port in ["A", "B"]:
		check(aux.output_kw[port] <= 0.00001 or aux.outputs[port], "AUX port isolation")
		near(r.buses[port].aux_discharge_kw, aux.output_kw[port], "AUX bus injection")
	for local in r.local_auxiliary:
		check(local.stored_kwh >= 0.0 and local.stored_kwh <= local.capacity_kwh, "Local AUX energy bounds")
		check(local.ac_charge_kw + local.dc_charge_kw <= local.max_charge_kw + 0.00001, "Local charger bound")
		near(local.ac_inputs.A + local.ac_inputs.B, local.ac_charge_kw, "Local AC inputs sum once")
		check(local.ac_inputs.A >= 0.0 and local.ac_inputs.B >= 0.0, "Local input nonnegative")
		check(local.load_kw <= local.max_output_kw + 0.00001, "Local output bound")
		var forecast: float = local.stored_kwh + local.storage_power_kw / 3600.0
		check(forecast >= -0.00001 and forecast <= local.capacity_kwh + 0.00001, "Local energy forecast")
	check(absf(r.tie.power_kw) <= r.tie.capacity_kw + 0.00001, "Tie capacity")
	check(r.tie.closed or r.tie.power_kw == 0.0, "Open tie isolates")
	check(r.fuel_l >= 0.0, "Fuel bounded")
	if not r.last_interval.is_empty():
		near(r.last_interval.balance_error_kwh, 0.0, "Interval energy conservation")

func _without_aux() -> Electrical:
	var model := Electrical.new()
	model.set_auxiliary_setting("aux_mode", "ISOLATED")
	for id in ["AUX-CTRL", "AUX-DG", "AUX-GEO"]:
		model.set_local_aux_route(id, "OFF")
	return model

func _run() -> void:
	_test_welded_tie()
	_test_pv01_contact_physical_slice()
	_test_all_field_contacts()
	_test_contact_evidence_identity()
	_test_electrical_persistence()
	_test_conditional_solver()
	_test_atomic_reorder()
	_test_consumer_request_batch_validation()
	var m := _without_aux()
	var r := m.readings()
	check(r.generators.size() == 4 and r.panels.size() == 3 and r.banks.size() == 2, "Nine generation/storage units")
	check(r.feeders.size() == 4 and r.consumers.size() == 1 and r.consumers[0].residual, "Four feeders and single residual load")
	near(r.ac_installed_kw, 330.0, "Installed AC capacity")
	near(r.ac_available_kw, 120.0, "Initial online capacity")
	near(r.served_kw, 100.0, "Normal load served")
	near(r.generators[0].output_kw, r.generators[1].output_kw, "Proportional geothermal sharing")
	check(r.banks[0].power_kw > 0.0 and r.banks[1].power_kw == 0.0, "Primary charges, backup reserved")
	check(not r.buses.B.energized, "Reserve bus initially dead")
	check_balance(m)
	var old_energy: float = r.banks[0].stored_kwh
	near(r.banks[0].ac_charge_kw, 20.0, "Renewable spare capacity charges")
	near(r.banks[0].solar_charge_kw, 0.48, "All three 800 W panels trickle charge")
	for panel in r.panels:
		near(panel.rated_kw, 0.8, "Panel nameplate rating")
		near(panel.output_kw, 0.16, "Panel output at initial solar factor")
	m.step()
	near(m.readings().banks[0].stored_kwh - old_energy, 20.48 * 0.95 / 3600.0, "Charging efficiency")
	check_balance(m)
	r.banks[0].stored_kwh = -100.0
	check(m.readings().banks[0].stored_kwh > 0.0, "Snapshot detached")

	check(m.set_equipment_health("GT-01", 0.0), "Individual geothermal failure")
	r = m.readings()
	near(r.ac_available_kw, 60.0, "Remaining geothermal capacity")
	near(r.banks[0].discharge_kw, 40.0, "Battery bridges partial failure")
	check(not m.set_generator_running_for_scenario("GT-01", true), "Failed unit cannot start")
	check(m.set_geothermal_factor(0.0), "Shared plant failure")
	near(m.readings().banks[0].discharge_kw, 100.0, "Primary bridges total failure")
	old_energy = m.readings().banks[0].stored_kwh
	m.step()
	near(old_energy - m.readings().banks[0].stored_kwh, (100.0 / 0.95 - 0.48 * 0.95) / 3600.0, "Solar offsets depletion with conversion losses")
	check_balance(m)
	m.set_connected("BAT-A", false)
	m.set_generator_running_for_scenario("DG-01", true)
	m.set_connected("DG-01", true)
	near(m.readings().served_kw, 0.0, "Diesel isolated on B")
	check(m.readings().buses.B.energized and not m.readings().buses.A.energized, "Bus energization follows isolation")
	var idle_fuel: float = m.readings().fuel_l
	m.step()
	near(idle_fuel - m.readings().fuel_l, 3.0 / 3600.0, "Diesel consumes idle fuel without load")
	m.set_tie_closed(true)
	near(m.readings().served_kw, 100.0, "Diesel recovery via tie")
	near(m.readings().tie.power_kw, -100.0, "B to A negative transfer")
	var fuel: float = m.readings().fuel_l
	m.step()
	near(fuel - m.readings().fuel_l, 28.0 / 3600.0, "Diesel idle and load fuel")
	check_balance(m)
	m.set_consumer_request("RESIDUAL", 250.0)
	m.set_connected("BAT-B", true)
	near(m.readings().tie.power_kw, -150.0, "Tie limits remote capacity")
	near(m.readings().unserved_kw, 100.0, "Unserved power reported")
	check_balance(m)
	m.set_fuel_l(0.001)
	m.step()
	near(m.readings().fuel_l, 0.0, "Fuel depleted without underflow")
	check(not m.readings().generators[3].running, "Diesel stops when empty")
	check_balance(m)
	m.set_battery_energy("BAT-B", 0.001)
	m.step()
	near(m.readings().banks[1].stored_kwh, 0.0, "Battery depleted without underflow")
	near(m.readings().served_kw, 0.0, "Empty bank stops discharge")
	check_balance(m)

	m = _without_aux()
	m.set_geothermal_factor(0.0)
	m.set_connected("BAT-A", false)
	m.set_solar_factor(1.0)
	m.set_solar_target("BAT-B")
	m.set_battery_energy("BAT-B", 99.0)
	near(m.readings().solar_output_kw, 2.4, "Full irradiance array output")
	m.set_battery_energy("BAT-B", 99.9999)
	near(m.readings().banks[1].solar_charge_kw, 0.0001 * 3600.0 / 0.95, "Near-full bank bounds solar charge")
	m.step()
	near(m.readings().banks[1].stored_kwh, 100.0, "Solar charges isolated AC bank")
	near(m.readings().solar_output_kw, 0.0, "Full bank curtails solar")
	check_balance(m)
	check(not m.set_feeder_bus("FDR-01", "B"), "Live feeder transfer rejected")
	m.set_connected("FDR-01", false)
	check(m.set_feeder_bus("FDR-01", "B"), "Isolated feeder transferred")
	m.set_connected("FDR-01", true)
	m.set_connected("BAT-B", true)
	near(m.readings().served_kw, 100.0, "Transferred feeder supplied locally")
	check(not m.set_consumer_request("RESIDUAL", -1.0), "Negative demand rejected")
	check(not m.set_solar_factor(NAN) and not m.set_connected("UNKNOWN", true), "Invalid inputs rejected")
	check_balance(m)

	# Independent PV input can support the inverter while cells discharge.
	m = _without_aux()
	m.set_geothermal_factor(0.0)
	m.set_solar_factor(1.0)
	m.set_consumer_request("RESIDUAL", 50.0)
	r = m.readings()
	near(r.banks[0].discharge_kw, 50.0, "AC inverter supplies load")
	near(r.banks[0].solar_charge_kw, 2.4, "PV still feeds discharging bank")
	near(r.banks[0].storage_power_kw, 2.4 * 0.95 - 50.0 / 0.95, "Net cell depletion")
	check(r.banks[0].status == "DISCHARGING", "Discharging despite solar contribution")
	old_energy = r.banks[0].stored_kwh
	m.step()
	near(m.readings().banks[0].stored_kwh - old_energy, r.banks[0].storage_power_kw / 3600.0, "Solar-assisted energy integration")
	check_balance(m)
	m.set_consumer_request("RESIDUAL", 1.0)
	r = m.readings()
	check(r.banks[0].status == "CHARGING" and r.banks[0].discharge_kw > 0.0, "Solar surplus charges cells while inverter exports")
	m.step()
	check_balance(m)
	m.set_battery_energy("BAT-A", 100.0)
	r = m.readings()
	near(r.banks[0].solar_charge_kw, 1.0 / (0.95 * 0.95), "Full bank accepts only PV needed for inverter")
	near(r.banks[0].storage_power_kw, 0.0, "Full bank remains full")
	m.step()
	check_balance(m)
	m.set_consumer_request("RESIDUAL", 100.0)
	m.set_battery_energy("BAT-A", 0.0)
	r = m.readings()
	near(r.served_kw, 2.4 * 0.95 * 0.95, "Empty bank passes only available converted PV to load")
	near(r.banks[0].storage_power_kw, 0.0, "PV pass-through cannot deplete empty cells")
	m.step()
	near(m.readings().banks[0].stored_kwh, 0.0, "Empty bank stays bounded")
	check_balance(m)
	m.set_connected("BAT-A", false)
	r = m.readings()
	near(r.served_kw, 0.0, "AC isolation blocks PV export")
	near(r.banks[0].solar_charge_kw, 2.4, "Isolated bank still receives PV")
	m.step()
	check_balance(m)
	m.set_solar_target("BAT-B")
	m.set_connected("BAT-B", true)
	m.set_battery_energy("BAT-B", 50.0)
	m.set_tie_closed(true)
	r = m.readings()
	near(r.banks[0].solar_charge_kw, 0.0, "Unselected bank receives no PV")
	near(r.banks[1].solar_charge_kw, 2.4, "Selected backup receives PV while exporting")
	near(r.tie.power_kw, -100.0, "Backup supplies remote load")
	m.step()
	check_balance(m)

	# Diesel can charge either bank, but only via a connected path and
	# remaining capacity after serving demand. Solar disabled for exact checks.
	m = _without_aux()
	m.set_geothermal_factor(0.0)
	m.set_solar_factor(0.0)
	m.set_battery_energy("BAT-B", 50.0)
	# Explicit diesel-first and charging opt-in for this charging fixture.
	m.set_source_order(["geothermal", "diesel", "BAT-A", "BAT-B"])
	m.set_power_setting("BAT-A", "diesel_charge", true)
	m.set_power_setting("BAT-B", "diesel_charge", true)
	m.set_connected("BAT-B", true)
	m.set_generator_running_for_scenario("DG-01", true)
	m.set_connected("DG-01", true)
	near(m.readings().banks[1].ac_charge_kw, 25.0, "Diesel charges local backup with tie open")
	near(m.readings().banks[0].ac_charge_kw, 0.0, "No diesel charging across open tie")
	m.set_connected("DG-01", false)
	near(m.readings().banks[1].ac_charge_kw, 0.0, "Open diesel feeder prevents charging")
	m.set_connected("DG-01", true)
	m.set_connected("BAT-B", false)
	near(m.readings().banks[1].ac_charge_kw, 0.0, "Isolated backup cannot AC charge")
	m.set_connected("BAT-B", true)
	check_balance(m)
	m.set_tie_closed(true)
	r = m.readings()
	near(r.served_kw, 100.0, "Diesel serves load before charging")
	near(r.banks[0].ac_charge_kw, 25.0, "Diesel charges primary across tie")
	near(r.banks[1].ac_charge_kw, 25.0, "Diesel charges backup simultaneously")
	near(r.generators[3].output_kw, 150.0, "Diesel output includes charging")
	near(r.tie.power_kw, -125.0, "Tie includes remote charging")
	old_energy = r.banks[0].stored_kwh
	var old_backup: float = r.banks[1].stored_kwh
	fuel = r.fuel_l
	m.step()
	near(m.readings().banks[0].stored_kwh - old_energy, 25.0 * 0.95 / 3600.0, "Diesel primary energy accounting")
	near(m.readings().banks[1].stored_kwh - old_backup, 25.0 * 0.95 / 3600.0, "Diesel backup energy accounting")
	near(fuel - m.readings().fuel_l, (3.0 + 150.0 * 0.25) / 3600.0, "Diesel charging consumes fuel")
	check_balance(m)
	m.set_consumer_request("RESIDUAL", 145.0)
	near(m.readings().banks[0].ac_charge_kw, 5.0, "Charging limited by remaining capacity")
	near(m.readings().banks[1].ac_charge_kw, 0.0, "Primary charge priority")
	m.set_consumer_request("RESIDUAL", 160.0)
	near(m.readings().banks[0].ac_charge_kw, 0.0, "No charging while discharging")
	near(m.readings().banks[1].ac_charge_kw, 0.0, "No spare generation")
	check_balance(m)
	m.set_consumer_request("RESIDUAL", 100.0)
	m.set_geothermal_factor(1.0)
	near(m.readings().generators[0].output_kw + m.readings().generators[1].output_kw, 120.0, "Geothermal preferred for charging")
	near(m.readings().generators[3].output_kw, 30.0, "Diesel fills remaining charge demand")
	check_balance(m)

	m = _without_aux()
	m.set_consumer_request("RESIDUAL", 0.0)
	check(m.register_consumer("TEST-B", "FDR-02", 120.0), "Register synthetic test demand")
	m.set_tie_closed(true)
	near(m.readings().tie.power_kw, 120.0, "A to B positive transfer")
	check_balance(m)
	_test_distribution()
	_test_power_management()
	_test_auxiliary()
	_test_local_auxiliary()
	_test_protected_control()
	# Repeated mixed states exercise conservation and per-bus balance.
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i in range(200):
		m.set_tie_closed(rng.randf() > 0.5)
		m.set_geothermal_factor(rng.randf())
		m.set_solar_factor(rng.randf())
		m.set_consumer_request("RESIDUAL", rng.randf_range(0.0, 240.0))
		var request := rng.randf_range(0.0, 240.0)
		m.set_consumer_request("TEST-B", request, request if rng.randf() > 0.5 else 0.0)
		m.set_feeder_priority("FDR-01", rng.randi_range(1, 4))
		m.set_feeder_priority("FDR-02", rng.randi_range(1, 4))
		m.assign_consumer("TEST-B", "FDR-02" if rng.randf() > 0.5 else "FDR-03")
		m.set_generator_running_for_scenario("DG-01", rng.randf() > 0.5)
		m.set_connected("DG-01", rng.randf() > 0.5)
		m.set_connected("BAT-A", rng.randf() > 0.5)
		m.set_connected("BAT-B", rng.randf() > 0.5)
		m.set_solar_target("BAT-A" if rng.randf() > 0.5 else "BAT-B")
		var order: Array = m.readings().source_order
		var first_index := rng.randi_range(0, 3)
		var second_index := rng.randi_range(0, 3)
		var swap: String = order[first_index]
		order[first_index] = order[second_index]
		order[second_index] = swap
		m.set_source_order(order)
		for id in ["BAT-A", "BAT-B"]:
			m.set_power_setting(id, "reserve_pct", 0.0)
			m.set_power_setting(id, "target_pct", rng.randf_range(50.0, 100.0))
			m.set_power_setting(id, "reserve_pct", rng.randf_range(0.0, 50.0))
			m.set_power_setting(id, "charge_limit_kw", rng.randf_range(0.0, 25.0))
			m.set_power_setting(id, "discharge_limit_kw", rng.randf_range(0.0, 100.0))
			m.set_power_setting(id, "diesel_charge", rng.randf() > 0.5)
		check_balance(m)
		m.step()
		check_balance(m)

	# The electrical model sees the same whole-second steps for different frame chunks.
	var first := State.new()
	var second := State.new()
	first.advance(7.0)
	for i in range(70):
		second.advance(0.1)
	near(first.electrical.readings().banks[0].stored_kwh, second.electrical.readings().banks[0].stored_kwh, "Chunk-independent storage progression")
	near(first.electrical.readings().fuel_l, second.electrical.readings().fuel_l, "Chunk-independent fuel progression")

	var session := Session.new()
	root.add_child(session)
	session.set_physics_process(false)
	var initial_bank: Dictionary = session.state.electrical.readings().banks[0]
	var before: float = initial_bank.stored_kwh
	# Initial drone charging raises demand above online generation. Use
	# the actual interval-start storage flow, including conversion losses.
	var stored_power: float = initial_bank.storage_power_kw
	check(stored_power < 0.0, "Initial charging demand draws on primary battery")
	session.advance(0.5)
	near(session.state.electrical.readings().banks[0].stored_kwh, before, "No partial electrical tick")
	session.advance(0.5)
	check(session.state.elapsed_seconds() == 1, "Session advances one whole second without UI")
	near(session.state.electrical.readings().banks[0].stored_kwh, before + stored_power / 3600.0, "Session integrates interval-start battery flow without UI")
	session.state.electrical.set_auxiliary_setting("aux_mode", "ISOLATED")
	session.state.electrical.set_geothermal_factor(0.0)
	session.state.electrical.set_connected("BAT-A", false)
	check(session.state.power_status == State.Status.FAULT, "Station status derived from unmet demand")
	session.queue_free()
	await process_frame
	print("Electrical smoke: %d failure(s)" % failures)
	quit(0 if failures == 0 else 1)

func _test_consumer_request_batch_validation() -> void:
	var model := Electrical.new()
	check(model.register_consumer("TEST", "FDR-01", 2.0), "Register batch test consumer")
	var before := model.readings()
	var update := {"id": "TEST", "requested_kw": 4, "minimum_kw": 2.0}
	var invalid_entries := [
		null,
		{"id": "UNKNOWN", "requested_kw": 2.0, "minimum_kw": 0.0},
		{"id": "TEST", "requested_kw": 3.0, "minimum_kw": 1.0},
		{"id": "RESIDUAL", "requested_kw": NAN, "minimum_kw": 0.0},
		{"id": "RESIDUAL", "requested_kw": 1.0, "minimum_kw": 2.0},
		{"id": "RESIDUAL", "requested_kw": 5.0, "minimum_kw": 1.0},
		{"id": "RESIDUAL", "requested_kw": "5.0", "minimum_kw": 0.0},
		{"id": "RESIDUAL", "requested_kw": 5.0},
	]
	for invalid in invalid_entries:
		check(not model.set_consumer_requests([update, invalid]), "Reject invalid batch member %s" % str(invalid))
		check(model.readings() == before, "Invalid member leaves the entire preceding demand update unapplied")
	check(model.set_consumer_requests([]) and model.readings() == before, "Empty batch is a successful no-op")
	check(model.set_consumer_requests([update]), "A valid batch accepts numeric integers and floats")
	var consumer := model.consumer_reading("TEST")
	near(consumer.requested_kw, 4.0, "Batch publishes requested demand")
	near(consumer.minimum_kw, 2.0, "Batch publishes minimum demand")
	near(consumer.delivered_kw, 4.0, "Batch publishes solved allocation")
	var after := model.readings()
	check(model.set_consumer_requests([update]) and model.readings() == after, "An unchanged batch preserves the published state")

func _test_distribution() -> void:
	var model := _without_aux()
	check(model.register_consumer("TEST-C", "FDR-01", 20.0, 20.0, 2, 20.0), "Atomic residual replacement")
	near(model.readings().demand_kw, 100.0, "Replacement does not double-count")
	near(model.consumer_reading("RESIDUAL").requested_kw, 80.0, "Residual reduced")
	var before := model.readings()
	check(not model.register_consumer("TEST-C", "FDR-02", 1.0), "Duplicate ID rejected")
	check(not model.register_consumer("BAD", "FDR-02", 1.0, 2.0), "Invalid minimum rejected")
	check(not model.register_consumer("BAD", "FDR-02", 1.0, 0.0, 1, 81.0), "Residual overdraw rejected")
	check(not model.set_consumer_request("TEST-C", NAN), "Invalid request rejected")
	check(not model.assign_consumer("TEST-C", "MISSING") and not model.set_feeder_priority("FDR-01", 0), "Invalid configuration rejected")
	check(before == model.readings(), "Rejected operations leave state unchanged")
	var detached := model.consumer_reading("TEST-C")
	detached.delivered_kw = -1.0
	near(model.consumer_reading("TEST-C").delivered_kw, 20.0, "Detached consumer reading")
	model.set_consumer_request("RESIDUAL", 0.0)
	model.set_connected("BAT-A", false)
	model.set_solar_factor(0.0)
	model.set_geothermal_factor(0.25) # 30 kW on A.
	model.set_consumer_request("TEST-C", 40.0, 40.0)
	check(model.register_consumer("TEST-D", "FDR-01", 25.0, 0.0, 3), "Lower-priority consumer")
	near(model.consumer_reading("TEST-C").delivered_kw, 0.0, "Impossible minimum sheds entirely")
	near(model.consumer_reading("TEST-D").delivered_kw, 25.0, "Unused allocation released")
	near(model.readings().ac_generation_kw, 25.0, "No phantom demand from failed minimum")
	model.set_geothermal_factor(0.5) # 60 kW.
	near(model.consumer_reading("TEST-C").delivered_kw, 40.0, "Automatic restoration")
	near(model.consumer_reading("TEST-D").delivered_kw, 20.0, "Partial lower-priority service")
	model.set_consumer_priority("TEST-D", 1)
	near(model.consumer_reading("TEST-D").delivered_kw, 25.0, "Consumer priority applies")
	near(model.consumer_reading("TEST-C").delivered_kw, 0.0, "Binary consumer sheds at new priority")
	model.set_consumer_priority("TEST-C", 1)
	near(model.consumer_reading("TEST-C").delivered_kw, 40.0, "Equal priority resolved by stable consumer ID")
	near(model.consumer_reading("TEST-D").delivered_kw, 20.0, "Equal priority allocation deterministic")
	var before_move := model.readings()
	check(not model.move_priority("RESIDUAL", -1, false) and not model.move_priority("FDR-01", -1, true), "Order boundaries reject")
	check(not model.move_priority("TEST-C", 0, false) and not model.move_priority("MISSING", 1, true), "Invalid order moves reject")
	check(before_move == model.readings(), "Rejected reorder does not change readings")
	check(model.move_priority("TEST-D", -1, false), "Move across tied priorities")
	near(model.consumer_reading("TEST-D").delivered_kw, 25.0, "Atomic move changes allocation")
	check(model.consumer_reading("TEST-D").priority == 2 and model.consumer_reading("TEST-C").priority == 3, "Tied order normalizes to adjacent ranks")
	check(model.move_priority("TEST-C", -1, false), "Restore previous consumer order")
	model.assign_consumer("TEST-C", "FDR-02")
	model.set_feeder_priority("FDR-02", 1)
	model.set_feeder_priority("FDR-01", 2)
	model.set_tie_closed(true)
	near(model.consumer_reading("TEST-C").delivered_kw, 40.0, "Remote high-priority consumer before local demand")
	near(model.consumer_reading("TEST-D").delivered_kw, 20.0, "Local demand receives remainder")
	near(model.readings().tie.power_kw, 40.0, "Tie serves remote priority")
	model.set_tie_closed(false)
	near(model.consumer_reading("TEST-C").delivered_kw, 0.0, "Priority cannot bypass open tie")
	near(model.consumer_reading("TEST-D").delivered_kw, 25.0, "Unreachable demand does not block local consumer")
	model.set_tie_closed(true)
	model.set_connected("FDR-02", false)
	near(model.consumer_reading("TEST-C").delivered_kw, 0.0, "Feeder isolation")
	check(model.consumer_reading("TEST-C").supply_status == "ISOLATED", "Isolated status")
	near(model.readings().demand_kw, 65.0, "Disconnected demand remains requested")
	model.set_connected("FDR-02", true)
	check_balance(model)
	model.step()
	check_balance(model)

	# Full two-bus service requires choosing source contributions globally.
	# 120 geothermal A, 150 diesel B; B requests 150 first, A requests 120.
	# Source-first remote dispatch must not make later local demand infeasible.
	model = _without_aux()
	model.set_solar_factor(0.0)
	model.set_connected("BAT-A", false)
	model.set_generator_running_for_scenario("DG-01", true)
	model.set_connected("DG-01", true)
	model.set_tie_closed(true)
	model.set_consumer_request("RESIDUAL", 120.0, 0.0)
	model.register_consumer("TEST-REMOTE", "FDR-02", 150.0, 150.0)
	model.set_feeder_priority("FDR-02", 1)
	model.set_feeder_priority("FDR-01", 2)
	near(model.readings().served_kw, 270.0, "Both buses served through feasible source allocation")
	near(model.readings().tie.power_kw, 0.0, "Net tie flow reflects actual balance")
	check_balance(model)
	# Tie-limited case: 180 geo + 100 primary battery on A, 150 diesel B.
	# High-priority B can take 300, but not more; later A retains local power.
	model.set_generator_running_for_scenario("GT-03", true)
	model.set_connected("GT-03", true)
	model.set_connected("BAT-A", true)
	model.set_consumer_request("RESIDUAL", 130.0)
	# Split remote demand across feeders because each is rated 250 kW.
	model.set_consumer_request("TEST-REMOTE", 250.0, 250.0)
	model.set_connected("FDR-04", true)
	model.set_feeder_priority("FDR-04", 1)
	model.register_consumer("TEST-REMOTE-2", "FDR-04", 50.0, 50.0)
	near(model.readings().served_kw, 430.0, "Tie-limited global allocation uses local and remote sources")
	near(model.readings().tie.power_kw, 150.0, "Transfer rating enforced")
	check_balance(model)
	model.set_consumer_request("TEST-REMOTE", 260.0, 260.0)
	near(model.consumer_reading("TEST-REMOTE").delivered_kw, 0.0, "Minimum above feeder rating is shed")
	model.set_consumer_request("TEST-REMOTE", 300.0, 0.0)
	near(model.consumer_reading("TEST-REMOTE").delivered_kw, 250.0, "Feeder rating bounds proportional consumer")
	check_balance(model)
	model.step()
	check_balance(model)

func _test_power_management() -> void:
	var m := _without_aux()
	check(m.readings().source_order == ["geothermal", "BAT-A", "BAT-B", "diesel"], "Default renewable and storage first")
	m.set_solar_factor(0.0)
	m.set_geothermal_factor(0.0)
	m.set_tie_closed(true)
	m.set_connected("BAT-B", true)
	m.set_generator_running_for_scenario("DG-01", true)
	m.set_connected("DG-01", true)
	m.set_consumer_request("RESIDUAL", 230.0)
	var r := m.readings()
	near(r.banks[0].discharge_kw, 100.0, "Primary first")
	near(r.banks[1].discharge_kw, 100.0, "Backup second")
	near(r.generators[3].output_kw, 30.0, "Diesel only remaining deficit")
	check(m.move_source("diesel", -1) and m.move_source("diesel", -1), "Raise diesel")
	r = m.readings()
	# A needs 230 kW; tie limits B to 150, so primary supplies remainder.
	near(r.generators[3].output_kw, 150.0, "Configured diesel-first")
	near(r.banks[0].discharge_kw, 80.0, "Primary supplies remainder")
	near(r.banks[1].discharge_kw, 0.0, "Backup conserved")
	var before := m.readings()
	check(not m.set_source_order(["geothermal", "BAT-A", "BAT-A", "diesel"]), "Duplicate source rejected")
	check(not m.move_source("geothermal", -1) and not m.move_source("missing", 1), "Order boundaries validated")
	check(not m.set_power_setting("BAT-A", "charge_limit_kw", 26.0), "Charge above hardware limit rejected")
	check(not m.set_power_setting("BAT-A", "reserve_pct", NAN) and not m.set_power_setting("BAT-A", "diesel_charge", 1), "Invalid settings rejected")
	check(not m.set_power_setting("GT-01", "output_limit_kw", 61.0), "Generator rating enforced")
	check(before == m.readings(), "Rejected commands nonmutating")
	check(m.set_power_setting("BAT-A", "reserve_pct", 50.0), "Reserve set")
	check(not m.set_power_setting("BAT-A", "target_pct", 49.0), "Target below reserve rejected")
	m.set_source_order(["geothermal", "BAT-A", "BAT-B", "diesel"])
	m.set_battery_energy("BAT-A", 50.001)
	m.set_consumer_request("RESIDUAL", 100.0)
	near(m.readings().banks[0].discharge_kw, 0.001 * 3600.0 * 0.95, "Interval discharge limited to reserve")
	m.step()
	near(m.readings().banks[0].stored_kwh, 50.0, "Reserve reached")
	near(m.readings().banks[0].discharge_kw, 0.0, "Reserve inhibits cell export")
	m.set_solar_factor(1.0)
	near(m.readings().banks[0].discharge_kw, 2.4 * 0.95 * 0.95, "PV pass-through at reserve")
	check_balance(m)
	m.set_power_setting("BAT-A", "discharge_limit_kw", 1.0)
	near(m.readings().banks[0].discharge_kw, 1.0, "Export cap includes PV")
	m.set_power_setting("BAT-A", "charge_limit_kw", 0.5)
	near(m.readings().solar_output_kw, 0.5, "Charge cap includes PV")
	check_balance(m)
	m = _without_aux()
	m.set_solar_factor(0.0)
	m.set_power_setting("BAT-A", "target_pct", 90.0)
	m.set_battery_energy("BAT-A", 89.999)
	near(m.readings().banks[0].ac_charge_kw, 0.001 * 3600.0 / 0.95, "Target bounds AC input")
	m.step()
	near(m.readings().banks[0].stored_kwh, 90.0, "Target reached")
	near(m.readings().banks[0].ac_charge_kw, 0.0, "Target curtails charging")
	m.set_power_setting("BAT-A", "target_pct", 80.0)
	near(m.readings().banks[0].stored_kwh, 90.0, "Lower target does not discard energy")
	m.set_power_setting("GT-01", "output_limit_kw", 30.0)
	near(m.readings().generators[0].available_kw, 30.0, "Generator cap")
	check(not m.readings().generators[0].derated, "Policy cap not a condition fault")
	check_balance(m)
	m = _without_aux()
	m.set_solar_factor(0.0)
	m.set_power_setting("BAT-A", "discharge_limit_kw", 0.0)
	m.register_consumer("TEST-MIN", "FDR-01", 30.0, 30.0, 2)
	near(m.consumer_reading("TEST-MIN").delivered_kw, 0.0, "Infeasible minimum shed")
	near(m.readings().banks[0].ac_charge_kw, 20.0, "Opportunistic charging despite deficit")
	m.set_power_setting("BAT-A", "geo_charge", false)
	near(m.readings().banks[0].ac_charge_kw, 0.0, "Geothermal charge permission independent")
	m.set_consumer_request("TEST-MIN", 0.0)
	m.set_generator_running_for_scenario("DG-01", true)
	m.set_connected("DG-01", true)
	m.set_tie_closed(true)
	m.set_connected("BAT-B", true)
	m.set_battery_energy("BAT-B", 50.0)
	m.set_power_setting("BAT-B", "geo_charge", false)
	near(m.readings().banks[1].ac_charge_kw, 0.0, "Diesel charge inhibited by default")
	m.set_power_setting("BAT-B", "diesel_charge", true)
	near(m.readings().banks[1].ac_charge_kw, 25.0, "Diesel charge opt-in")
	m.set_power_setting("BAT-A", "discharge_limit_kw", 100.0)
	m.set_geothermal_factor(0.0)
	m.set_consumer_request("RESIDUAL", 150.0)
	near(m.readings().banks[1].ac_charge_kw, 0.0, "No AC recharge loop with exporting bank")
	check_balance(m)

func _test_auxiliary() -> void:
	var m := Electrical.new()
	# Isolate the control charger in exact buffer-only fixtures; dual-bus
	# recovery is covered separately and in mixed-state tests below.
	m.set_local_aux_route("AUX-CTRL", "OFF")
	var r := m.readings()
	check(r.auxiliary.mode == "AUTO" and r.auxiliary.status == "ARMED", "Initial AUX armed")
	near(r.auxiliary.stored_kwh, 3.0, "Initial AUX full")
	m.set_solar_factor(0.0)
	m.set_connected("BAT-A", false)
	m.set_geothermal_factor(0.0)
	r = m.readings()
	near(r.served_kw, 100.0, "AUTO bridges loss")
	near(r.auxiliary.output_kw.A, 100.0, "AUX supplies A")
	check(r.auxiliary.remaining_seconds == 30, "AUTO starts 30-second window")
	var before := m.readings()
	check(not m.set_auxiliary_setting("aux_auto_seconds", 0) and not m.set_auxiliary_setting("aux_output_a", 1), "Invalid AUX settings rejected")
	check(not m.set_auxiliary_setting("aux_charge_feed", "C") and not m.set_auxiliary_energy(NAN), "Invalid feed and energy rejected")
	check(before == m.readings(), "Rejected AUX settings nonmutating")
	m.set_auxiliary_setting("aux_auto_seconds", 30)
	check(before == m.readings(), "Repeated forecast does not spend energy or time")
	for i in range(29):
		m.step()
		check_balance(m)
	check(m.readings().auxiliary.remaining_seconds == 1, "AUTO counts elapsed intervals")
	m.step()
	r = m.readings()
	near(r.auxiliary.stored_kwh, 3.0 - 100.0 * 30.0 / 3600.0 / 0.95, "AUTO energy spent")
	check(r.auxiliary.status == "TIMEOUT" and r.auxiliary.remaining_seconds == 0, "AUTO timeout")
	near(r.served_kw, 0.0, "Sustained blackout not retriggered")
	m.step()
	near(m.readings().served_kw, 0.0, "Timeout persists")
	m.set_auxiliary_setting("aux_mode", "MANUAL")
	near(m.readings().served_kw, 100.0, "Manual recovery after timeout")
	m.set_auxiliary_setting("aux_mode", "AUTO")
	near(m.readings().served_kw, 0.0, "Mode cycling does not retrigger AUTO")
	m.set_geothermal_factor(1.0)
	check(not m.readings().auxiliary.episode, "Normal restoration rearms")
	near(m.readings().auxiliary.charge_kw, 10.0, "Spare generation recharges AUX")
	m.set_geothermal_factor(0.0)
	near(m.readings().served_kw, 100.0, "Next interruption bridges")
	m.set_connected("FDR-01", false)
	near(m.readings().served_kw, 0.0, "AUX cannot bypass open feeder")
	check_balance(m)

	# Both isolated buses share one store and rating, not two 150 kW sources.
	m = Electrical.new()
	m.set_local_aux_route("AUX-CTRL", "OFF")
	m.set_auxiliary_setting("aux_mode", "MANUAL")
	m.set_solar_factor(0.0)
	m.set_connected("BAT-A", false)
	m.set_geothermal_factor(0.0)
	m.set_consumer_request("RESIDUAL", 100.0)
	m.register_consumer("AUX-TEST-B", "FDR-02", 100.0)
	r = m.readings()
	near(r.served_kw, 150.0, "Shared two-port output cap")
	near(r.auxiliary.output_kw.A, 100.0, "Priority A served")
	near(r.auxiliary.output_kw.B, 50.0, "B receives remainder")
	near(r.tie.power_kw, 0.0, "Independent inverter ports do not close tie")
	m.set_feeder_priority("FDR-02", 1)
	m.set_feeder_priority("FDR-01", 2)
	near(m.readings().auxiliary.output_kw.B, 100.0, "Priority across independent ports")
	m.set_auxiliary_setting("aux_output_b", false)
	near(m.readings().served_kw, 100.0, "Isolated B port cannot supply B")
	m.set_tie_closed(true)
	near(m.readings().served_kw, 150.0, "Single AUX port can supply across tie")
	near(m.readings().auxiliary.output_kw.A, 150.0, "Only A port exports")
	check_balance(m)
	m.set_auxiliary_energy(0.001)
	m.step()
	near(m.readings().auxiliary.stored_kwh, 0.0, "AUX depleted without underflow")
	near(m.readings().served_kw, 0.0, "Empty AUX cannot sustain load")
	check_balance(m)
	m.set_auxiliary_setting("aux_mode", "ISOLATED")
	m.set_geothermal_factor(1.0)
	m.set_consumer_request("RESIDUAL", 0.0)
	m.set_consumer_request("AUX-TEST-B", 0.0)
	near(m.readings().auxiliary.charge_kw, 0.0, "Isolated AUX cannot charge")
	m.set_auxiliary_setting("aux_mode", "STANDBY")
	m.set_auxiliary_setting("aux_charge_feed", "B")
	m.set_tie_closed(false)
	near(m.readings().auxiliary.charge_kw, 0.0, "No charger supply across open tie")
	m.set_tie_closed(true)
	near(m.readings().auxiliary.charge_kw, 10.0, "Charge feed B via closed tie")
	near(m.readings().tie.power_kw, 10.0, "AUX charger contributes to tie flow")
	check_balance(m)
	m.step()
	check_balance(m)

	# Mixed normal and shared reserve states, priority changes, single-port
	# operation, recharge, and resource-bound near-empty intervals.
	var rng := RandomNumberGenerator.new()
	rng.seed = 702
	m = Electrical.new()
	m.register_consumer("AUX-TEST-B", "FDR-02", 120.0)
	for i in range(240):
		m.set_auxiliary_setting("aux_mode", ["AUTO", "MANUAL", "STANDBY", "ISOLATED"][i % 4])
		m.set_auxiliary_setting("aux_output_a", rng.randf() > 0.3)
		m.set_auxiliary_setting("aux_output_b", rng.randf() > 0.3)
		m.set_auxiliary_setting("aux_charge_feed", ["A", "B", "OFF"][rng.randi_range(0, 2)])
		m.set_tie_closed(rng.randf() > 0.5)
		m.set_geothermal_factor(rng.randf())
		m.set_solar_factor(rng.randf())
		m.set_connected("BAT-A", rng.randf() > 0.5)
		m.set_connected("BAT-B", rng.randf() > 0.5)
		m.set_generator_running_for_scenario("DG-01", rng.randf() > 0.5)
		m.set_connected("DG-01", rng.randf() > 0.5)
		m.set_consumer_request("RESIDUAL", rng.randf_range(0.0, 250.0))
		var request := rng.randf_range(0.0, 250.0)
		m.set_consumer_request("AUX-TEST-B", request, request if rng.randf() > 0.5 else 0.0)
		m.set_feeder_priority("FDR-01", rng.randi_range(1, 4))
		m.set_feeder_priority("FDR-02", rng.randi_range(1, 4))
		if i % 8 == 0:
			m.set_auxiliary_energy(0.001 if i % 16 == 0 else 2.9999)
		check_balance(m)
		m.step()
		check_balance(m)

func _local(m: Electrical, id: String) -> Dictionary:
	for local in m.readings().local_auxiliary:
		if local.id == id:
			return local
	return {}

func _test_local_auxiliary() -> void:
	var m := Electrical.new()
	m.set_auxiliary_setting("aux_mode", "ISOLATED")
	m.set_solar_factor(0.0)
	m.set_local_aux_route("AUX-GEO", "OFF")
	m.set_local_aux_route("AUX-DG", "OFF")
	m.set_local_aux_route("AUX-CTRL", "OFF")
	m.set_geothermal_factor(0.0)
	m.set_connected("BAT-A", false)
	m.set_local_aux_energy("AUX-DG", 0.0)
	var before := m.readings()
	check(not m.set_generator_running("DG-01", true), "Empty starter interlock")
	check(before == m.readings(), "Rejected start nonmutating")
	check(not m.set_local_aux_route("AUX-DG", "UNKNOWN") and not m.set_local_aux_energy("AUX-DG", NAN), "Invalid recovery inputs")
	m.set_local_aux_energy("AUX-DG", 0.5)
	check(m.set_generator_running("DG-01", true), "Diesel can black start without live AC")
	check(m.readings().generators[3].status == "STARTING" and not m.readings().generators[3].running, "Start is not immediate generation")
	check(not m.set_generator_running("DG-01", true), "Duplicate startup rejected")
	for i in range(4):
		m.step()
		check_balance(m)
	check(m.readings().generators[3].startup_remaining == 1, "Four seconds progress")
	near(_local(m, "AUX-DG").stored_kwh, 0.5 - 40.0 / 3600.0 / 0.95, "Startup consumes actual energy")
	m.step()
	check(m.readings().generators[3].running and not m.readings().generators[3].connected, "Completion does not close feeder")
	near(m.readings().last_interval.generation_kwh, 0.0, "No retroactive generation")
	m.set_connected("DG-01", true)
	m.set_tie_closed(true)
	near(m.readings().served_kw, 100.0, "Diesel restores facility")
	check_balance(m)
	m.set_geothermal_factor(1.0)
	check(m.set_generator_running("GT-03", true), "Geothermal startup accepted")
	m.step()
	var spent: float = _local(m, "AUX-GEO").stored_kwh
	check(m.set_generator_running("GT-03", false), "Cancel startup")
	near(_local(m, "AUX-GEO").stored_kwh, spent, "Cancel refunds no energy")
	check(m.set_generator_running("GT-03", true), "Restart cancelled sequence")
	m.set_local_aux_energy("AUX-GEO", 0.0)
	check(m.readings().generators[2].startup_remaining == 0 and m.readings().generators[2].status == "ABORTED", "Supply loss aborts startup")
	check_balance(m)

	# Explicit charging can draw from main batteries even with generators down.
	m = Electrical.new()
	m.set_local_aux_route("AUX-CTRL", "OFF")
	m.set_auxiliary_setting("aux_mode", "ISOLATED")
	m.set_geothermal_factor(0.0)
	m.set_solar_factor(0.0)
	m.set_consumer_request("RESIDUAL", 0.0)
	m.set_local_aux_energy("AUX-DG", 0.0)
	m.set_local_aux_route("AUX-DG", "REC-A")
	near(_local(m, "AUX-DG").ac_charge_kw, 1.0, "Recovery load draws from primary battery")
	near(m.readings().banks[0].discharge_kw, 1.0, "Recovery energy not free")
	m.step()
	check_balance(m)
	near(_local(m, "AUX-DG").stored_kwh, 0.95 / 3600.0, "Recovery charge integrated")
	m.set_local_aux_route("AUX-DG", "REC-B")
	near(_local(m, "AUX-DG").ac_charge_kw, 0.0, "Open tie blocks remote recovery")
	m.set_local_aux_route("AUX-DG", "PV")
	m.set_solar_factor(1.0)
	near(m.readings().solar_output_kw, 1.0, "PV routed to local charger and limited")
	near(m.readings().banks[0].solar_charge_kw, 0.0, "No double-counted PV")
	m.step()
	check_balance(m)
	m.set_local_aux_route("AUX-GEO", "PV")
	check(_local(m, "AUX-DG").route == "OFF" and m.readings().solar_target == "AUX-GEO", "PV selector exclusive")
	m.set_local_aux_route("AUX-DG", "AUX-01")
	m.set_auxiliary_setting("aux_mode", "MANUAL")
	m.set_auxiliary_setting("aux_output_a", false)
	m.set_auxiliary_setting("aux_output_b", false)
	near(m.readings().auxiliary.recovery_kw, 1.0, "Independent recovery converter")
	near(m.readings().auxiliary.charge_kw, 0.0, "No self recharge")
	m.step()
	check_balance(m)
	m.set_local_aux_route("AUX-CTRL", "OFF")
	m.set_local_aux_energy("AUX-CTRL", 0.000001)
	m.step()
	check(not m.readings().control_powered, "Protected control reserve exhaustion reported")
	check_balance(m)

func _test_protected_control() -> void:
	var m := Electrical.new()
	var ctrl := _local(m, "AUX-CTRL")
	check(ctrl.route == "PROTECTED", "Protected dual-input mode defaults on")
	check(ctrl.status == "MAINTAINING", "Full control UPS maintains net storage")
	near(ctrl.ac_charge_kw, 0.1 / (0.95 * 0.95), "Control maintenance includes conversion losses")
	check(not m.set_local_aux_route("AUX-GEO", "PROTECTED") and not m.set_local_aux_route("AUX-DG", "PROTECTED"), "Protected mode only for control supply")
	m.set_auxiliary_setting("aux_mode", "ISOLATED")
	m.set_solar_factor(0.0)
	m.set_local_aux_route("AUX-GEO", "AUTO-A")
	m.set_generator_running_for_scenario("GT-02", false)
	check(m.set_generator_running("GT-02", true), "Concurrent startup with battery supplement")
	m.set_local_aux_energy("AUX-CTRL", 0.5)
	ctrl = _local(m, "AUX-CTRL")
	near(ctrl.ac_inputs.A, 0.25, "Protected charger draws from A including battery supply")
	near(ctrl.ac_inputs.B, 0.0, "Dead B cannot contribute")
	check(ctrl.status == "CHARGING" and ctrl.storage_power_kw > 0.0, "Control charges during geothermal startup")
	check(_local(m, "AUX-GEO").charge_reason == "STORAGE EXPORT" and _local(m, "AUX-GEO").status == "DISCHARGING", "Ordinary AUTO inhibited explicitly")
	m.set_connected("BAT-B", true)
	ctrl = _local(m, "AUX-CTRL")
	near(ctrl.ac_inputs.A, 0.125, "Shared charge from A")
	near(ctrl.ac_inputs.B, 0.125, "Shared charge from B")
	near(m.readings().tie.power_kw, 0.0, "Independent charger inputs do not join buses")
	near(m.readings().buses.A.local_charge_kw, 0.125, "A charger bus sink")
	near(m.readings().buses.B.local_charge_kw, 0.125, "B charger bus sink")
	check_balance(m)
	m.step()
	check_balance(m)
	m.set_connected("BAT-A", false)
	m.set_geothermal_factor(0.0)
	ctrl = _local(m, "AUX-CTRL")
	near(ctrl.ac_inputs.B, 0.25, "B takes over when A is lost")
	near(ctrl.ac_inputs.A, 0.0, "No input from dead A")
	m.set_connected("BAT-B", false)
	ctrl = _local(m, "AUX-CTRL")
	check(ctrl.charge_reason == "AC CAPACITY" and ctrl.status == "DISCHARGING", "Blackout drains protected reserve")
	m.set_auxiliary_setting("aux_mode", "MANUAL")
	m.set_consumer_request("RESIDUAL", 150.0)
	ctrl = _local(m, "AUX-CTRL")
	near(ctrl.ac_charge_kw, 0.0, "Fully loaded buffer has no residual charger capacity")
	m.set_consumer_request("RESIDUAL", 149.9)
	ctrl = _local(m, "AUX-CTRL")
	near(ctrl.ac_charge_kw, 0.1, "Dual inputs share remaining AUX capacity")
	check(ctrl.status == "DISCHARGING", "Partial charging can still deplete storage")
	check_balance(m)
	m.step()
	check_balance(m)
	m.set_consumer_request("RESIDUAL", 0.0)
	m.set_local_aux_route("AUX-CTRL", "OFF")
	check(_local(m, "AUX-CTRL").charge_reason == "ROUTE OFF", "Off route explicit")

func _test_atomic_reorder() -> void:
	var m := Electrical.new()
	check(m.reorder_source("diesel", "geothermal"), "Atomic source reorder")
	check(m.readings().source_order == ["diesel", "geothermal", "BAT-A", "BAT-B"], "Final dispatch order")
	var source_before := m.readings()
	check(not m.reorder_source("diesel", "diesel") and not m.reorder_source("diesel", "missing"), "Invalid source drop rejected")
	check(source_before == m.readings(), "Invalid source drop nonmutating")
	check(m.reorder_source("diesel", "BAT-B"), "Restore source order")
	check(m.readings().banks[1].available_export_kw == 0.0, "Isolated bank available export zero")
	check(m.reorder_priority("FDR-04", "FDR-01", true), "Feeder rank drop")
	check(m.readings().feeders[3].priority == 1 and m.readings().feeders[0].priority == 2, "Atomic feeder rank normalization")
	check(m.register_consumer("DROP-A", "FDR-01", 0.0, 0.0, 2), "Drop fixture A")
	check(m.register_consumer("DROP-B", "FDR-01", 0.0, 0.0, 3), "Drop fixture B")
	check(m.register_consumer("DROP-C", "FDR-02", 0.0, 0.0, 1), "Drop fixture C")
	check(m.reorder_priority("DROP-B", "RESIDUAL", false), "Consumer rank drop")
	check(m.consumer_reading("DROP-B").priority == 1 and m.consumer_reading("DROP-A").priority == 3, "Consumer final order")
	var before := m.readings()
	check(not m.reorder_priority("DROP-B", "DROP-C", false) and not m.reorder_priority("DROP-B", "DROP-B", false), "Invalid cross-group and same-row drops")
	check(before == m.readings(), "Rejected drops nonmutating")
	check_balance(m)

func _test_welded_tie() -> void:
	var model := Electrical.new()
	var initial := model.export_state()
	check(not model.weld_tie_for_scenario() and model.export_state() == initial, "An open tie cannot form a weld")
	check(model.set_tie_closed(true), "Close healthy tie")
	var healthy := model.readings()
	var observed := model.observation_readings()
	check(model.weld_tie_for_scenario() and model.readings() == healthy and model.observation_readings() == observed, "Latent weld changes physical truth but not operational telemetry")
	check(model.acquire_service_finding("BT-01", 100) == "CONTACT WELDED CLOSED" and model.acquire_service_finding("UNKNOWN", 100).is_empty(), "Physical acquisition identifies only supported contact fault")
	check(model.set_tie_closed(false), "Welded tie accepts OPEN command")
	var failed: Dictionary = model.readings().tie
	check(failed.closed and not failed.commanded_closed and failed.position_mismatch, "Welded tie retains actual position and reports mismatch")
	check_balance(model)
	check(model.readings().tie.power_kw == healthy.tie.power_kw, "Failed OPEN preserves physical power topology")
	check(not model.weld_tie_for_scenario(true), "Already welded tie is not reset by repeated injection")
	var snapshot := model.export_state()
	var restored := Electrical.new()
	check(restored.restore_state(snapshot) and restored.export_state() == snapshot and restored.readings() == model.readings(), "Latent fault and last failed command survive restore")
	var invalid := snapshot.duplicate(true)
	invalid.tie_closed = false
	check(not restored.restore_state(invalid) and restored.export_state() == snapshot, "Impossible open welded contact restore rejected atomically")
	check(not restored.complete_service_repair("UNKNOWN", 140) and restored.export_state() == snapshot, "Wrong repair target rejected")
	check(restored.complete_service_repair("BT-01", 140), "Physical repair removes weld")
	check(restored.set_consumer_requests([]), "Reconcile changed repair topology even with no demand changes")
	check(not restored.readings().tie.closed and not restored.tie_position_mismatch() and is_zero_approx(restored.readings().tie.power_kw), "Repair follows retained OPEN command and reconciles actual power topology")
	check(not restored.complete_service_repair("BT-01", 140), "Completed weld repair cannot be repeated")
	check(restored.acquire_service_finding("BT-01", 141) == "NO WELD DETECTED", "Subsequent inspection establishes no weld within its coverage")
	var repaired := restored.export_state()
	var repaired_copy := Electrical.new()
	check(repaired_copy.restore_state(repaired) and repaired_copy.readings() == restored.readings(), "Repaired contact in commanded position survives restore")
	var impossible := repaired.duplicate(true)
	impossible.tie_closed = true
	check(not repaired_copy.restore_state(impossible) and repaired_copy.export_state() == repaired, "Healthy contact with unmatched position rejected")
	check(repaired_copy.set_tie_closed(true) and repaired_copy.readings().tie.closed and not repaired_copy.tie_position_mismatch(), "Repaired contact responds normally to subsequent CLOSE")
	check_balance(repaired_copy)

func _test_pv01_contact_physical_slice() -> void:
	var model := Electrical.new()
	var target := Electrical.PV01_CONTACT_TARGET
	var pristine := model.export_state()
	check(not model.weld_contact_for_scenario("PV-99/DC-ISOLATOR", true) and model.export_state() == pristine, "Only installed contact identities accept fixture injection")
	check(model.set_connected("PV-01", false), "Healthy PV isolator opens")
	var opened := model.export_state()
	check(not model.weld_contact_for_scenario(target) and model.export_state() == opened, "An open PV contact cannot weld")
	check(model.set_connected("PV-01", true), "Healthy PV isolator closes")
	var observed := model.readings()
	var compact := model.observation_readings()
	check(model.weld_contact_for_scenario(target), "Closed PV isolator can weld")
	check(model.readings() == observed and model.observation_readings() == compact, "Latent PV weld and occurrence are not telemetry")
	var first := model.contact_fault_occurrence(target)
	check(first > 0 and not model.weld_contact_for_scenario(target, true), "One active weld retains its occurrence")
	check(model.set_connected("PV-01", false), "Welded PV isolator accepts OPEN")
	var failed: Dictionary = model.readings().panels[0]
	check(failed.connected and not failed.commanded_closed and failed.position_mismatch, "PV actual position and commanded position differ")
	check(is_equal_approx(failed.available_kw, observed.panels[0].available_kw) and is_equal_approx(failed.output_kw, observed.panels[0].output_kw), "Failed PV OPEN preserves actual generation")
	check(model.contact_fault_occurrence("BT-01") == 0, "Independent contacts retain independent faults")
	var saved := model.export_state()
	var restored := Electrical.new()
	check(restored.restore_state(saved) and restored.export_state() == saved and restored.readings() == model.readings(), "PV weld and failed command restore exactly")
	var invalid := saved.duplicate(true)
	invalid.contacts[target].serial = 0
	check(not restored.restore_state(invalid) and restored.export_state() == saved, "Active weld without occurrence rejected atomically")
	invalid = saved.duplicate(true)
	invalid.panels["PV-01"].connected = false
	check(not restored.restore_state(invalid) and restored.export_state() == saved, "Impossible open welded PV contact rejected atomically")
	check(not restored.complete_contact_replacement(target, first + 1) and restored.export_state() == saved, "Wrong occurrence cannot repair PV contact")
	check(restored.complete_contact_replacement(target, first) and restored.set_consumer_requests([]), "Matching physical replacement reconciles unchanged demand")
	var repaired: Dictionary = restored.readings().panels[0]
	check(not repaired.connected and not repaired.position_mismatch and is_zero_approx(repaired.output_kw) and is_zero_approx(repaired.available_kw), "Replacement follows outstanding OPEN and removes solar input")
	var reference := Electrical.new()
	check(reference.restore_state(restored.export_state()), "Repaired PV state is restorable")
	_check_solver_step(restored, reference, "PV isolator physical replacement")
	check(restored.set_connected("PV-01", true) and restored.weld_contact_for_scenario(target), "PV contact can fail again")
	var second := restored.contact_fault_occurrence(target)
	check(second > first and not restored.complete_contact_replacement(target, first), "Old occurrence cannot clear recurrence")
	check(restored.complete_contact_replacement(target, second), "Correct recurrence identity repairs only its own weld")

# Every installed field contact uses the same physical command boundary;
# existing reference tests separately cover BT-01 and PV-01.
func _test_all_field_contacts() -> void:
	check(Electrical.INSTALLED_CONTACT_TARGETS.size() == 14, "Exactly fourteen installed switchgear identities")
	for target in Electrical.INSTALLED_CONTACT_TARGETS:
		if target in [Electrical.TIE_SERVICE_TARGET, Electrical.PV01_CONTACT_TARGET]:
			continue
		var model := Electrical.new()
		var parent: String = target.get_slice("/", 0)
		var group: String = "generators" if target.ends_with("/OUTPUT-CONTACT") else ("feeders" if target.ends_with("/ISOLATOR") else ("banks" if target.ends_with("/AC-ISOLATOR") else "panels"))
		var initial := model.export_state()
		check(model.contact_target_for_parent(parent) == target, "Stable physical identity / " + target)
		check(model.set_connected(parent, false) and not model.weld_contact_for_scenario(target), "Open contact cannot weld / " + target)
		check(model.set_connected(parent, true), "Healthy contact closes / " + target)
		var before := model.readings()
		var compact := model.observation_readings()
		check(model.weld_contact_for_scenario(target) and model.readings() == before and model.observation_readings() == compact, "Latent fault is not reported / " + target)
		var occurrence := model.contact_fault_occurrence(target)
		check(occurrence == 1 and not model.weld_contact_for_scenario(target, true), "Weld occurrence stable / " + target)
		check(model.set_connected(parent, false) and model.contact_position_mismatch(target), "Failed OPEN retains actual position / " + target)
		var failed: Dictionary = {}
		var healthy: Dictionary = {}
		for record in model.readings()[group]:
			if record.id == parent:
				failed = record.duplicate(true)
		for record in before[group]:
			if record.id == parent:
				healthy = record.duplicate(true)
		check(not failed.is_empty() and failed.get("connected") and not failed.get("commanded_closed") and failed.get("position_mismatch"), "Actual and commanded position differ / " + target)
		if not failed.is_empty():
			failed["commanded_closed"] = true
			failed["position_mismatch"] = false
			check(failed == healthy, "Failed OPEN preserves actual equipment output and allocation / " + target)
		if group == "feeders":
			check(not model.set_feeder_bus(parent, "B" if healthy.bus == "A" else "A"), "Welded feeder blocks transfer despite OPEN command / " + target)
		var snapshot := model.export_state()
		var restored := Electrical.new()
		check(restored.restore_state(snapshot) and restored.export_state() == snapshot and restored.readings() == model.readings(), "Restore exact physical weld / " + target)
		var invalid := snapshot.duplicate(true)
		invalid[group][parent].connected = false
		check(not restored.restore_state(invalid) and restored.export_state() == snapshot, "Reject impossible welded-open contact / " + target)
		invalid = snapshot.duplicate(true)
		invalid.contacts.erase(target)
		check(not restored.restore_state(invalid), "Reject missing installed contact / " + target)
		check(not restored.complete_contact_replacement(target, occurrence + 1) and restored.export_state() == snapshot, "Wrong occurrence rejected / " + target)
		check(restored.complete_contact_replacement(target, occurrence) and restored.set_consumer_requests([]), "Replacement reconciles topology / " + target)
		var repaired := restored.export_state()
		check(not repaired[group][parent].connected and not restored.contact_position_mismatch(target) and restored.contact_fault_occurrence(target) == 0, "Repair follows retained OPEN / " + target)
		var reference := Electrical.new()
		check(reference.restore_state(repaired), "Restored repaired topology / " + target)
		_check_solver_step(restored, reference, "Switchgear replacement / " + target)
		check(restored.set_connected(parent, true) and restored.weld_contact_for_scenario(target) and restored.contact_fault_occurrence(target) > occurrence and not restored.complete_contact_replacement(target, occurrence), "Recurrence rejects obsolete work / " + target)
		check(initial.contacts.size() == repaired.contacts.size(), "Bounded contact catalogue / " + target)

func _test_contact_evidence_identity() -> void:
	var model := Electrical.new()
	var target := Electrical.TIE_SERVICE_TARGET
	check(model.weld_tie_for_scenario(true), "Occurrence evidence fixture")
	var acquired := model.acquire_contact_evidence(target, 100)
	check(acquired == {"finding": Electrical.TIE_WELD_FINDING, "occurrence": 1} and model.tie_repair_requirement().is_empty(), "Acquisition is not receipt")
	check(model.complete_contact_replacement(target, 1) and model.weld_tie_for_scenario(true), "Physical recurrence before delayed receipt")
	var report := acquired.duplicate()
	report["target"] = target
	report["acquired_at"] = 100
	check(model.receive_service_inspection(report) and model.tie_repair_requirement().occurrence == 1, "Delayed receipt keeps occurrence acquired, not current latent truth")
	check(not model.complete_contact_replacement(target, model.tie_repair_requirement().occurrence), "Old diagnosis cannot repair new weld")
	var impossible := report.duplicate()
	impossible.acquired_at = 101
	impossible.occurrence = 3
	check(not model.receive_service_inspection(impossible), "Unallocated occurrence rejected")
	var copy := Electrical.new()
	var snapshot := model.export_state()
	check(copy.restore_state(snapshot) and copy.tie_repair_requirement() == model.tie_repair_requirement(), "Stale occurrence evidence survives restore")
	var fresh := model.acquire_contact_evidence(target, 102)
	fresh["target"] = target
	fresh["acquired_at"] = 102
	check(model.receive_service_inspection(fresh) and model.tie_repair_requirement().occurrence == 2, "New received evidence identifies recurrence")

func _test_electrical_persistence() -> void:
	var pristine := Electrical.new()
	var pristine_copy := Electrical.new()
	var initial: Dictionary = bytes_to_var(var_to_bytes(pristine.export_state()))
	check(pristine_copy.restore_state(initial) and pristine_copy.readings() == pristine.readings(), "Restore initial state before any accounting interval")
	var model := Electrical.new()
	var diagnostics := Diagnostics.new()
	check(model.register_consumer("TEST-LOAD", "FDR-01", 2.0, 1.0, 3, 0.0, "Test load"), "Persistence fixture installs consumer")
	diagnostics.observe(model.readings(), 100)
	check(model.set_battery_energy("BAT-A", 20.0), "Persistence fixture low reserve")
	diagnostics.observe(model.readings(), 100)
	check(model.set_battery_energy("BAT-A", 27.0), "Persistence fixture hysteresis recovery band")
	check(model.set_connected("BAT-A", false), "Persistence fixture isolates bank")
	check(model.set_equipment_health("GT-02", 0.0), "Persistence fixture deficit")
	check(model.set_generator_running("DG-01", true), "Persistence fixture active startup")
	check(model.set_local_aux_route("AUX-GEO", "PV"), "Persistence fixture solar recovery route")
	check(model.set_source_order(["diesel", "BAT-B", "geothermal", "BAT-A"]), "Persistence fixture dispatch policy")
	for i in range(3):
		model.step()
		diagnostics.observe(model.readings(), 101 + i)
	var before := model.readings()
	check(before.generators[3].startup_remaining == 2 and before.auxiliary.remaining_seconds > 0, "Save while startup and AUX AUTO are active")
	check(diagnostics.export_state().reserve_active["BAT-A"], "Save retains hysteresis latch above low threshold")
	var snapshot: Dictionary = bytes_to_var(var_to_bytes(model.export_state()))
	var history_snapshot: Dictionary = bytes_to_var(var_to_bytes(diagnostics.export_state()))
	var restored := Electrical.new()
	check(not restored.restore_state(snapshot), "Unknown installed consumer rejects restore")
	check(restored.register_consumer("TEST-LOAD", "FDR-01", 2.0, 1.0, 3, 0.0, "Test load"), "Restore fixture installs same consumer")
	check(restored.restore_state(snapshot), "Restore electrical owner state")
	check(restored.readings() == before and restored.export_state() == snapshot, "Rebuild forecast without spending energy or rearming AUTO")
	var observer := Diagnostics.new()
	check(observer.restore_state(history_snapshot, restored.readings(), 103), "Restore diagnostic history and hysteresis")
	check(observer.export_state() == history_snapshot, "Diagnostic state preserved without artificial observations")
	var bad := snapshot.duplicate(true)
	bad.banks["BAT-A"].stored_kwh = 101.0
	check(not restored.restore_state(bad) and restored.readings() == before, "Invalid battery energy rejected atomically")
	bad = snapshot.duplicate(true)
	bad.consumers["TEST-LOAD"].feeder_id = "FDR-99"
	check(not restored.restore_state(bad) and restored.readings() == before, "Invalid feeder rejected atomically")
	bad = snapshot.duplicate(true)
	bad.aux.episode = false
	check(not restored.restore_state(bad) and restored.readings() == before, "Invalid AUTO episode rejected")
	var invalid_history := history_snapshot.duplicate(true)
	invalid_history.events[-1].scenario_seconds = 104
	check(not observer.restore_state(invalid_history, restored.readings(), 103) and observer.export_state() == history_snapshot, "Future history rejected atomically")
	# Evolve well beyond the saved startup completion and AUTO expiry.
	for i in range(45):
		model.step()
		restored.step()
		diagnostics.observe(model.readings(), 104 + i)
		observer.observe(restored.readings(), 104 + i)
		check(model.readings() == restored.readings(), "Restored electrical continuation matches at +%d" % (i + 1))
		check(diagnostics.export_state() == observer.export_state(), "Restored observer continuation matches at +%d" % (i + 1))
	check_balance(restored)
	var timeout := restored.readings()
	check(timeout.auxiliary.episode and timeout.auxiliary.remaining_seconds == 0, "Continuation reaches exhausted AUTO window")
	var timeout_snapshot: Dictionary = bytes_to_var(var_to_bytes(restored.export_state()))
	check(restored.restore_state(timeout_snapshot) and restored.readings() == timeout, "Restoring timed-out AUTO does not rearm the window")
	var invalid_reserve := observer.export_state()
	invalid_reserve.reserve_active["AUX-CTRL"] = 99
	var observation_before := observer.export_state()
	check(not observer.restore_state(invalid_reserve, restored.readings(), 148) and observer.export_state() == observation_before, "Invalid hysteresis latch leaves observer unchanged")

# Same physical mutations on both paths. Check the actual retained
# forecast and full-solve reference at each elapsed boundary.
func _check_solver_step(model: Electrical, reference: Electrical, context: String) -> void:
	reference.force_full_solve_for_test = true
	var revision := model.observation_revision()
	model.step()
	reference.step()
	check(model.observation_revision() == revision + 1, "Every elapsed interval advances observation revision / " + context)
	check(model.export_state() == reference.export_state(), "Conditional persistent equivalence / " + context)
	check(model.readings() == reference.readings(), "Conditional forecast equivalence / " + context)
	# Formatted instrument readings can conceal different raw local reasons.
	check(model._local_aux == reference._local_aux, "Conditional raw local allocation equivalence / " + context)
	check_balance(model)

func _test_conditional_solver() -> void:
	var model := Electrical.new()
	var reference := Electrical.new()
	reference.force_full_solve_for_test = true
	var capture := Profiler.new()
	model.profiler = capture
	for owner in [model, reference]:
		owner.set_local_aux_route("AUX-CTRL", "OFF")
		owner.set_local_aux_energy("AUX-CTRL", 0.5)
	var before: Array = capture.report().scopes
	var command_solves := 0
	for row in before:
		if row.scope == "electrical.solve":
			command_solves = row.calls
	for i in range(60):
		_check_solver_step(model, reference, "conditional stable interval")
	var stable := capture.report()
	check(stable.solver_execution.reused == 60 and stable.solver_execution.fallback == 0, "Stable intervals actually skip solver")
	var solves := 0
	for row in stable.scopes:
		if row.scope == "electrical.solve":
			solves = row.calls
	check(solves == command_solves, "Reuse does not call full solver")
	# Changed charge headroom, reserve-limited export, startup and buffer
	# transitions must fall back while keeping exact state and audit.
	for owner in [model, reference]:
		owner.set_battery_energy("BAT-A", 99.9999)
	_check_solver_step(model, reference, "conditional charge target")
	for owner in [model, reference]:
		owner.set_battery_energy("BAT-A", 87.0)
		owner.set_power_setting("BAT-A", "reserve_pct", 87.0)
	_check_solver_step(model, reference, "conditional reserve")
	for owner in [model, reference]:
		owner.set_generator_running("GT-03", true)
	for i in range(32):
		_check_solver_step(model, reference, "conditional startup and completion")
	for owner in [model, reference]:
		owner.set_geothermal_factor(0.0)
		owner.set_connected("BAT-A", false)
		owner.set_connected("BAT-B", false)
	for i in range(35):
		_check_solver_step(model, reference, "conditional buffer episode and timeout")
	for owner in [model, reference]:
		owner.set_geothermal_factor(1.0)
		owner.set_connected("BAT-A", true)
		owner.set_power_setting("BAT-A", "reserve_pct", 0.0)
		owner.set_generator_running_for_scenario("DG-01", true)
		owner.set_fuel_l(0.0009)
	for i in range(4):
		_check_solver_step(model, reference, "conditional fuel limit and recovery")
	var execution: Dictionary = capture.report().solver_execution
	check(execution.steps == 133 and execution.reused + execution.fallback == 133, "Conditional elapsed outcomes reconcile")
	check(execution.fallback_reasons.get("startup active", 0) >= 30, "Startup always falls back")
	check(execution.fallback_reasons.get("buffer interruption episode", 0) >= 30, "Buffer timeout retains full solves")
	check(execution.fallback_reasons.get("main storage constraint changed", 0) >= 1, "Resource boundary falls back")
	check(execution.fallback_reasons.get("generation constraint changed", 0) >= 1, "Fuel-limited generation falls back")
	# Keep explicit coverage of non-AUTO and local auxiliary constraints
	# from the earlier eligibility experiment.
	for owner in [model, reference]:
		owner.set_auxiliary_setting("aux_mode", "MANUAL")
	_check_solver_step(model, reference, "conditional manual buffer")
	check(capture.report().solver_execution.fallback_reasons.get("buffer not AUTO", 0) >= 1, "Manual buffer always falls back")
	for owner in [model, reference]:
		owner.set_auxiliary_setting("aux_mode", "AUTO")
		owner.set_local_aux_route("AUX-CTRL", "OFF")
		owner.set_local_aux_energy("AUX-CTRL", 0.00001)
	_check_solver_step(model, reference, "conditional local control depletion")
	check(capture.report().solver_execution.fallback_reasons.get("local auxiliary constraint changed", 0) >= 1, "Changing local load constraint falls back")
	# A fresh owner restores the authoritative state, not reuse metadata.
	var restored := Electrical.new()
	var restored_reference := Electrical.new()
	check(restored.restore_state(model.export_state()) and restored_reference.restore_state(reference.export_state()), "Conditional restore after mixed trajectory")
	for i in range(20):
		_check_solver_step(restored, restored_reference, "conditional uninstrumented restored interval")
