extends SceneTree
const Electrical = preload("res://simulation/electrical/electrical_system.gd")
const Session = preload("res://simulation/station_session.gd")
const State = preload("res://simulation/station_state.gd")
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
		near(bus.generation_kw + bus.battery_discharge_kw + bus.import_kw,
			bus.served_kw + bus.battery_charge_kw, "AC bus balance " + bus.id)
		check(bus.served_kw <= bus.demand_kw + 0.00001, "Served bounded")
	for unit in r.generators:
		check(unit.output_kw >= 0.0 and unit.output_kw <= unit.available_kw + 0.00001, "Generator bounded")
		check(unit.connected or unit.output_kw == 0.0, "Disconnected generator has no output")
	for bank in r.banks:
		check(bank.stored_kwh >= 0.0 and bank.stored_kwh <= bank.capacity_kwh, "Battery energy bounded")
		check(bank.ac_charge_kw + bank.solar_charge_kw <= bank.max_charge_kw + 0.00001, "Charge bounded")
		check(bank.discharge_kw <= bank.max_discharge_kw + 0.00001, "Discharge bounded")
		check(bank.discharge_kw == 0.0 or bank.ac_charge_kw + bank.solar_charge_kw == 0.0, "No simultaneous charging and discharging")
		check(bank.connected or (bank.ac_charge_kw == 0.0 and bank.discharge_kw == 0.0), "Isolated AC bank")
	check(absf(r.tie.power_kw) <= r.tie.capacity_kw + 0.00001, "Tie capacity")
	check(r.tie.closed or r.tie.power_kw == 0.0, "Open tie isolates")
	check(r.fuel_l >= 0.0, "Fuel bounded")
	if not r.last_interval.is_empty():
		near(r.last_interval.balance_error_kwh, 0.0, "Interval energy conservation")

func _run() -> void:
	var m := Electrical.new()
	var r := m.readings()
	check(r.generators.size() == 4 and r.panels.size() == 3 and r.banks.size() == 2, "Nine generation/storage units")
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
	check(not m.set_generator_running("GT-01", true), "Failed unit cannot start")
	check(m.set_geothermal_factor(0.0), "Shared plant failure")
	near(m.readings().banks[0].discharge_kw, 100.0, "Primary bridges total failure")
	old_energy = m.readings().banks[0].stored_kwh
	m.step()
	near(old_energy - m.readings().banks[0].stored_kwh, 100.0 / (0.95 * 3600.0), "Discharge efficiency")
	check_balance(m)
	m.set_connected("BAT-A", false)
	m.set_generator_running("DG-01", true)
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
	m.set_load_demand("LOAD-A", 250.0)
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

	m = Electrical.new()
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
	check(not m.set_load_bus("LOAD-A", "B"), "Live feeder transfer rejected")
	m.set_connected("LOAD-A", false)
	check(m.set_load_bus("LOAD-A", "B"), "Isolated feeder transferred")
	m.set_connected("LOAD-A", true)
	m.set_connected("BAT-B", true)
	near(m.readings().served_kw, 100.0, "Transferred feeder supplied locally")
	check(not m.set_load_demand("LOAD-A", -1.0), "Negative demand rejected")
	check(not m.set_solar_factor(NAN) and not m.set_connected("UNKNOWN", true), "Invalid inputs rejected")
	check_balance(m)

	# Diesel can charge either bank, but only via a connected path and
	# remaining capacity after serving demand. Solar disabled for exact checks.
	m = Electrical.new()
	m.set_geothermal_factor(0.0)
	m.set_solar_factor(0.0)
	m.set_battery_energy("BAT-B", 50.0)
	m.set_connected("BAT-B", true)
	m.set_generator_running("DG-01", true)
	m.set_connected("DG-01", true)
	near(m.readings().banks[1].ac_charge_kw, 25.0, "Diesel charges local backup with tie open")
	near(m.readings().banks[0].ac_charge_kw, 0.0, "No diesel charging across open tie")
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
	m.set_load_demand("LOAD-A", 145.0)
	near(m.readings().banks[0].ac_charge_kw, 5.0, "Charging limited by remaining capacity")
	near(m.readings().banks[1].ac_charge_kw, 0.0, "Primary charge priority")
	m.set_load_demand("LOAD-A", 160.0)
	near(m.readings().banks[0].ac_charge_kw, 0.0, "No charging while discharging")
	near(m.readings().banks[1].ac_charge_kw, 0.0, "No spare generation")
	check_balance(m)
	m.set_load_demand("LOAD-A", 100.0)
	m.set_geothermal_factor(1.0)
	near(m.readings().generators[0].output_kw + m.readings().generators[1].output_kw, 120.0, "Geothermal preferred for charging")
	near(m.readings().generators[3].output_kw, 30.0, "Diesel fills remaining charge demand")
	check_balance(m)

	m = Electrical.new()
	m.set_load_demand("LOAD-A", 0.0)
	m.set_load_demand("LOAD-B", 120.0)
	m.set_tie_closed(true)
	near(m.readings().tie.power_kw, 120.0, "A to B positive transfer")
	check_balance(m)
	# Repeated mixed states exercise conservation and per-bus balance.
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i in range(200):
		m.set_tie_closed(rng.randf() > 0.5)
		m.set_geothermal_factor(rng.randf())
		m.set_solar_factor(rng.randf())
		m.set_load_demand("LOAD-A", rng.randf_range(0.0, 240.0))
		m.set_load_demand("LOAD-B", rng.randf_range(0.0, 240.0))
		m.set_generator_running("DG-01", rng.randf() > 0.5)
		m.set_connected("DG-01", rng.randf() > 0.5)
		m.set_connected("BAT-A", rng.randf() > 0.5)
		m.set_connected("BAT-B", rng.randf() > 0.5)
		m.set_solar_target("BAT-A" if rng.randf() > 0.5 else "BAT-B")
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
	var before: float = session.state.electrical.readings().banks[0].stored_kwh
	session.advance(0.5)
	near(session.state.electrical.readings().banks[0].stored_kwh, before, "No partial electrical tick")
	session.advance(0.5)
	check(session.state.electrical.readings().banks[0].stored_kwh > before, "Session steps model without UI")
	session.state.electrical.set_geothermal_factor(0.0)
	session.state.electrical.set_connected("BAT-A", false)
	check(session.state.power_status == State.Status.FAULT, "Station status derived from unmet demand")
	session.queue_free()
	await process_frame
	print("Electrical smoke: %d failure(s)" % failures)
	quit(0 if failures == 0 else 1)
