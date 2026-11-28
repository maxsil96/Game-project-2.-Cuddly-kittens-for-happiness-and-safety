extends RefCounted
## Authoritative electrical equipment, command boundary and power/energy balance.
## A solve forecasts the next one-second interval without spending resources.
## A step integrates that solution, then refreshes readings for the next interval.
const Config = preload("res://simulation/electrical/electrical_config.gd")
const Network = preload("res://simulation/electrical/electrical_network.gd")
const EPS := 0.0000001

var _network := Network.new()
var _generators: Array[Dictionary] = []
var _panels: Array[Dictionary] = []
var _banks: Array[Dictionary] = []
var _loads: Array[Dictionary] = []
var _buses: Dictionary = {}
var _geo_factor := 1.0
var _solar_factor := Config.INITIAL_SOLAR_FACTOR
var _solar_target := "BAT-A"
var _fuel_l := Config.FUEL_CAPACITY_L
var _last_interval: Dictionary = {}

func _init() -> void:
	for index in range(3):
		_generators.append(_generator("GT-%02d" % (index + 1), "geothermal", "A", Config.GEO_KW, index < 2))
		_panels.append({"id": "PV-%02d" % (index + 1), "rated_kw": Config.PV_KW,
			"health": 1.0, "connected": true, "available_kw": 0.0, "output_kw": 0.0})
	_generators.append(_generator("DG-01", "diesel", "B", Config.DIESEL_KW, false))
	_banks.append(_battery("BAT-A", "A", Config.INITIAL_PRIMARY_KWH, true))
	_banks.append(_battery("BAT-B", "B", Config.INITIAL_BACKUP_KWH, false))
	_loads.append({"id": "LOAD-A", "bus": "A", "connected": true, "demand_kw": Config.INITIAL_LOAD_A_KW, "served_kw": 0.0})
	_loads.append({"id": "LOAD-B", "bus": "B", "connected": true, "demand_kw": Config.INITIAL_LOAD_B_KW, "served_kw": 0.0})
	_solve()

func _generator(id: String, kind: String, bus: String, rated_kw: float, running: bool) -> Dictionary:
	return {"id": id, "kind": kind, "bus": bus, "rated_kw": rated_kw,
		"running": running, "connected": running, "health": 1.0,
		"available_kw": 0.0, "output_kw": 0.0}

func _battery(id: String, bus: String, stored: float, connected: bool) -> Dictionary:
	return {"id": id, "bus": bus, "connected": connected, "stored_kwh": stored,
		"capacity_kwh": Config.BATTERY_KWH, "max_charge_kw": Config.BATTERY_CHARGE_KW,
		"max_discharge_kw": Config.BATTERY_DISCHARGE_KW, "efficiency": Config.BATTERY_EFFICIENCY,
		"ac_charge_kw": 0.0, "solar_charge_kw": 0.0, "discharge_kw": 0.0}

func _find(records: Array[Dictionary], id: String) -> Dictionary:
	for record in records:
		if record.id == id:
			return record
	return {}

# Commands return acceptance; rejected requests leave the model unchanged.
# Events/condition inputs use the same authoritative boundary.
func set_generator_running(id: String, running: bool) -> bool:
	var unit := _find(_generators, id)
	if unit.is_empty():
		return false
	if running and (unit.health <= 0.0 or (unit.kind == "geothermal" and _geo_factor <= 0.0) or (unit.kind == "diesel" and _fuel_l <= EPS)):
		return false
	unit.running = running
	_solve()
	return true

func set_connected(id: String, connected: bool) -> bool:
	for records in [_generators, _panels, _banks, _loads]:
		var record := _find(records, id)
		if not record.is_empty():
			record.connected = connected
			_solve()
			return true
	return false

func set_tie_closed(closed: bool) -> bool:
	_network.tie_closed = closed
	_solve()
	return true

# Feeder assignment represents an installed A/B transfer connection, not arbitrary wiring.
# Transfer only while disconnected; the caller must explicitly reconnect.
func set_load_bus(id: String, bus: String) -> bool:
	var load := _find(_loads, id)
	if load.is_empty() or bus not in Network.BUSES or load.connected:
		return false
	load.bus = bus
	_solve()
	return true

func set_load_demand(id: String, kw: float) -> bool:
	var load := _find(_loads, id)
	if load.is_empty() or not is_finite(kw) or kw < 0.0:
		return false
	load.demand_kw = kw
	_solve()
	return true

func set_solar_target(id: String) -> bool:
	if id != "" and _find(_banks, id).is_empty():
		return false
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

func _hours() -> float:
	return Config.STEP_SECONDS / 3600.0

func _available_generator(unit: Dictionary) -> float:
	if not unit.running:
		return 0.0
	var capacity: float = unit.rated_kw * unit.health
	if unit.kind == "geothermal":
		return capacity * _geo_factor
	# Reserve idle burn first; bound electrical output by remaining interval fuel.
	var fuel_rate := _fuel_l / _hours()
	return minf(capacity, maxf(0.0, (fuel_rate - Config.DIESEL_IDLE_L_PER_H) / Config.DIESEL_L_PER_KWH))

func _charge_headroom(bank: Dictionary) -> float:
	if bank.discharge_kw > 0.0:
		return 0.0
	var energy_limit: float = (bank.capacity_kwh - bank.stored_kwh) / (bank.efficiency * _hours())
	return maxf(0.0, minf(bank.max_charge_kw, energy_limit) - bank.ac_charge_kw - bank.solar_charge_kw)

# The selected DC controller feeds the bank-side DC link independently of
# the AC inverter. Input conversion and inverter output conversion both lose
# energy. PV can support AC output even if stored energy is exhausted.
func _solar_input_capacity(bank: Dictionary) -> float:
	if bank.id != _solar_target:
		return 0.0
	var available := 0.0
	for panel in _panels:
		available += panel.available_kw
	return minf(bank.max_charge_kw, available)

func _discharge_capacity(bank: Dictionary) -> float:
	if not bank.connected:
		return 0.0
	var dc_supply: float = bank.stored_kwh / _hours() + _solar_input_capacity(bank) * bank.efficiency
	return minf(bank.max_discharge_kw, dc_supply * bank.efficiency)

func _storage_power(bank: Dictionary) -> float:
	# Positive is actual cell energy gain; negative is depletion. AC input
	# and output cannot coexist, but independent DC input can offset output.
	return (bank.ac_charge_kw + bank.solar_charge_kw) * bank.efficiency - bank.discharge_kw / bank.efficiency

func _solve() -> void:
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
	for load in _loads:
		load.served_kw = 0.0

	# Serve demand before charging. For each source class serve local loads first,
	# then remote loads through the rated tie. Split equally capable geothermal
	# units proportionally to available capacity, rather than loading one first.
	_dispatch_generators("geothermal")
	_dispatch_generators("diesel")
	_dispatch_batteries()
	_charge_from_solar()
	_charge_from_ac("geothermal")
	_charge_from_ac("diesel")
	_update_buses()

func _dispatch_generators(kind: String) -> void:
	for local_only in [true, false]:
		for load in _loads:
			if not load.connected:
				continue
			for bus in Network.BUSES:
				if (bus == load.bus) != local_only:
					continue
				var need: float = maxf(0.0, load.demand_kw - load.served_kw)
				if need <= EPS:
					break
				load.served_kw += _dispatch_group(kind, bus, load.bus, need)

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

func _dispatch_batteries() -> void:
	# Explicit primary-before-backup discharge policy, preserving reserve unless released.
	for bank in _banks:
		if not bank.connected:
			continue
		for local_only in [true, false]:
			for load in _loads:
				if not load.connected or (load.bus == bank.bus) != local_only:
					continue
				var need: float = maxf(0.0, load.demand_kw - load.served_kw)
				var available: float = maxf(0.0, _discharge_capacity(bank) - bank.discharge_kw)
				var delivered := _network.deliver(bank.bus, load.bus, minf(need, available))
				bank.discharge_kw += delivered
				load.served_kw += delivered

func _charge_from_solar() -> void:
	var bank := _find(_banks, _solar_target)
	if bank.is_empty():
		return
	# DC input supplies the inverter first (if exporting), then stores any
	# surplus. Even a full bank can accept enough PV to offset its AC output.
	# Bound input by both the controller rating and remaining net cell capacity.
	var dc_room: float = (bank.capacity_kwh - bank.stored_kwh) / _hours() + bank.discharge_kw / bank.efficiency
	var remaining := minf(_solar_input_capacity(bank), maxf(0.0, dc_room / bank.efficiency))
	for panel in _panels:
		var delivered := minf(panel.available_kw, remaining)
		panel.output_kw = delivered
		bank.solar_charge_kw += delivered
		remaining = maxf(0.0, remaining - delivered)

func _charge_from_ac(kind: String) -> void:
	# Serve demand first, then charge from spare geothermal before spare diesel.
	# Never charge from another battery or while connected demand is unserved.
	for bank in _banks:
		if not bank.connected:
			continue
		var has_unserved := false
		for load in _loads:
			if load.connected and load.demand_kw - load.served_kw > EPS:
				if load.bus == bank.bus or _network.tie_closed:
					has_unserved = true
		if has_unserved:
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
		for load in _loads:
			if load.bus == bus:
				# Disconnected demand is still unmet; no energy can reach it.
				info.demand_kw += load.demand_kw
				info.served_kw += load.served_kw
		info.unserved_kw = maxf(0.0, info.demand_kw - info.served_kw)
		info.energized = info.energized or info.available_generation_kw > EPS
		info.generation_headroom_kw = maxf(0.0, info.available_generation_kw - info.generation_kw)
		_buses[bus] = info
	if _network.tie_closed and (_buses.A.energized or _buses.B.energized):
		_buses.A.energized = true
		_buses.B.energized = true
	for bus in Network.BUSES:
		var other := "B" if bus == "A" else "A"
		_buses[bus].accessible_generation_headroom_kw = _buses[bus].generation_headroom_kw + minf(
			_buses[other].generation_headroom_kw, _network.transfer_headroom(other, bus))

# Exactly one fixed interval. The station clock determines how many steps elapse.
func step() -> void:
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
	for load in _loads:
		served += load.served_kw * hours
	for bank in _banks:
		stored_before += bank.stored_kwh
		var input_kwh: float = (bank.ac_charge_kw + bank.solar_charge_kw) * hours
		var output_kwh: float = bank.discharge_kw * hours
		var delta := _storage_power(bank) * hours
		losses += input_kwh * (1.0 - bank.efficiency) + output_kwh * (1.0 / bank.efficiency - 1.0)
		bank.stored_kwh = clampf(bank.stored_kwh + delta, 0.0, bank.capacity_kwh)
		stored_after += bank.stored_kwh
	var diesel := _find(_generators, "DG-01")
	var fuel_before := _fuel_l
	if diesel.running:
		_fuel_l = maxf(0.0, _fuel_l - (Config.DIESEL_IDLE_L_PER_H + diesel.output_kw * Config.DIESEL_L_PER_KWH) * hours)
		if _fuel_l <= EPS:
			_fuel_l = 0.0
			diesel.running = false
	_last_interval = {"generation_kwh": generation, "solar_kwh": solar,
		"served_kwh": served, "storage_delta_kwh": stored_after - stored_before,
		"conversion_loss_kwh": losses, "fuel_used_l": fuel_before - _fuel_l,
		"balance_error_kwh": generation + solar - served - (stored_after - stored_before) - losses}
	_solve()

func all_demand_served() -> bool:
	for load in _loads:
		if load.demand_kw - load.served_kw > EPS:
			return false
	return true

# Detached snapshot; UI may format it but cannot mutate the model via its contents.
func readings() -> Dictionary:
	var generators := _generators.duplicate(true)
	var panels := _panels.duplicate(true)
	var banks := _banks.duplicate(true)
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
		bank.status = "CHARGING" if bank.storage_power_kw > EPS else ("DISCHARGING" if bank.storage_power_kw < -EPS else ("IDLE" if bank.connected else "ISOLATED"))
	return {"generators": generators, "panels": panels, "banks": banks,
		"loads": _loads.duplicate(true), "buses": _buses.duplicate(true),
		"tie": {"id": "BT-01", "from": "A", "to": "B", "closed": _network.tie_closed,
			"capacity_kw": _network.tie_capacity_kw, "power_kw": _network.tie_kw},
		"solar_target": _solar_target, "solar_factor": _solar_factor,
		"geothermal_factor": _geo_factor, "fuel_l": _fuel_l, "fuel_capacity_l": Config.FUEL_CAPACITY_L,
		"ac_installed_kw": total_installed, "ac_available_kw": total_available,
		"ac_generation_kw": total_generation, "solar_available_kw": solar_available,
		"solar_output_kw": solar_output, "solar_curtailed_kw": solar_available - solar_output,
		"demand_kw": _buses.A.demand_kw + _buses.B.demand_kw,
		"served_kw": _buses.A.served_kw + _buses.B.served_kw,
		"unserved_kw": _buses.A.unserved_kw + _buses.B.unserved_kw,
		"last_interval": _last_interval.duplicate(true)}
