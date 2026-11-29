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
var _feeders: Array[Dictionary] = []
var _consumers: Array[Dictionary] = []
var _buses: Dictionary = {}
var _geo_factor := 1.0
var _solar_factor := Config.INITIAL_SOLAR_FACTOR
var _solar_target := "BAT-A"
var _fuel_l := Config.FUEL_CAPACITY_L
var _last_interval: Dictionary = {}
var _source_order: Array = Config.DEFAULT_SOURCE_ORDER.duplicate()

func _init() -> void:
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
	_consumers.append(_consumer("RESIDUAL", "FDR-01", Config.INITIAL_RESIDUAL_KW, 0.0, 1, true))
	_solve()

func _generator(id: String, kind: String, bus: String, rated_kw: float, running: bool) -> Dictionary:
	return {"id": id, "kind": kind, "bus": bus, "rated_kw": rated_kw,
		"running": running, "connected": running, "health": 1.0, "output_limit_kw": rated_kw,
		"available_kw": 0.0, "output_kw": 0.0}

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
	for records in [_generators, _panels, _banks, _feeders]:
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
func set_feeder_bus(id: String, bus: String) -> bool:
	var feeder := _find(_feeders, id)
	if feeder.is_empty() or bus not in Network.BUSES or feeder.connected:
		return false
	feeder.bus = bus
	_solve()
	return true

func _consumer(id: String, feeder: String, requested: float, minimum: float, priority: int, residual: bool = false) -> Dictionary:
	return {"id": id, "feeder_id": feeder, "requested_kw": requested, "minimum_kw": minimum,
		"priority": priority, "delivered_kw": 0.0, "unserved_kw": requested,
		"supply_status": "OFF", "residual": residual}

func _valid_request(requested: float, minimum: float) -> bool:
	return is_finite(requested) and is_finite(minimum) and requested >= 0.0 and minimum >= 0.0 and minimum <= requested

# Model-only registration. When replacing previously budgeted consumption,
# transfer its nominal share out of RESIDUAL atomically (not a second load).
# A genuinely new/additional consumer may use zero replacement.
func register_consumer(id: String, feeder: String, requested: float, minimum: float = 0.0,
		priority: int = 1, replace_residual_kw: float = 0.0) -> bool:
	var residual := _find(_consumers, "RESIDUAL")
	if id.strip_edges().is_empty() or id != id.strip_edges() or not _find(_consumers, id).is_empty():
		return false
	if _find(_feeders, feeder).is_empty() or not _valid_request(requested, minimum) or priority < 1:
		return false
	if not is_finite(replace_residual_kw) or replace_residual_kw < 0.0 or replace_residual_kw > residual.requested_kw:
		return false
	residual.requested_kw -= replace_residual_kw
	_consumers.append(_consumer(id, feeder, requested, minimum, priority))
	_solve()
	return true

func set_consumer_request(id: String, requested: float, minimum: float = 0.0) -> bool:
	var consumer := _find(_consumers, id)
	if consumer.is_empty() or not _valid_request(requested, minimum):
		return false
	# Residual is a proportional unmodeled scenario budget, not equipment.
	if consumer.residual and minimum != 0.0:
		return false
	consumer.requested_kw = requested
	consumer.minimum_kw = minimum
	_solve()
	return true

func consumer_reading(id: String) -> Dictionary:
	return _find(_consumers, id).duplicate(true)

# Operator configuration; an installed selector moves exactly one consumer
# atomically (break-before-make, no modeled transient or dual bus path).
func assign_consumer(id: String, feeder: String) -> bool:
	var consumer := _find(_consumers, id)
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
	var consumer := _find(_consumers, id)
	if consumer.is_empty() or priority < 1:
		return false
	consumer.priority = priority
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

func _charge_headroom(bank: Dictionary) -> float:
	if bank.discharge_kw > 0.0:
		return 0.0
	var energy_limit: float = maxf(0.0, _target_energy(bank) - bank.stored_kwh) / (bank.efficiency * _hours())
	return maxf(0.0, minf(bank.charge_limit_kw, energy_limit) - bank.ac_charge_kw - bank.solar_charge_kw)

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
	_allocate_consumers()
	_dispatch_allocated_demand()
	_charge_from_solar()
	_charge_from_ac("geothermal")
	_charge_from_ac("diesel")
	_update_buses()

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
func move_priority(id: String, direction: int, feeder_order: bool) -> bool:
	if direction != -1 and direction != 1:
		return false
	var ordered: Array[Dictionary] = []
	if feeder_order:
		ordered = _feeders.duplicate()
	else:
		var selected := _find(_consumers, id)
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

func _allocate_consumers() -> void:
	var capacity := _source_capacity()
	var tie_limit: float = _network.tie_capacity_kw if _network.tie_closed else 0.0
	var served := {"A": 0.0, "B": 0.0}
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
				minf(capacity[bus] + tie_limit - served[bus], capacity.A + capacity.B - served.A - served.B)))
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
func _dispatch_allocated_demand() -> void:
	var demand := {"A": 0.0, "B": 0.0}
	for feeder in _feeders:
		demand[feeder.bus] += feeder.served_kw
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
		return
	# DC input supplies the inverter first (if exporting), then stores any
	# surplus. Even a full bank can accept enough PV to offset its AC output.
	# Bound input by both the controller rating and remaining net cell capacity.
	var dc_room: float = maxf(0.0, _target_energy(bank) - bank.stored_kwh) / _hours() + bank.discharge_kw / bank.efficiency
	var remaining := minf(_solar_input_capacity(bank), maxf(0.0, dc_room / bank.efficiency))
	for panel in _panels:
		var delivered := minf(panel.available_kw, remaining)
		panel.output_kw = delivered
		bank.solar_charge_kw += delivered
		remaining = maxf(0.0, remaining - delivered)

func _charge_from_ac(kind: String) -> void:
	# Feasible consumer allocation is complete. Infeasible requests do not
	# block surplus charging. Avoid counteracting bank export in the island.
	for bank in _banks:
		if not bank.connected or not bank["geo_charge" if kind == "geothermal" else "diesel_charge"]:
			continue
		var exporting := false
		for other in _banks:
			if other.discharge_kw > EPS and (other.bus == bank.bus or _network.tie_closed):
				exporting = true
		if exporting:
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
		for load in _feeders:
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
	for load in _feeders:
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
		bank.reserve_kwh = _reserve_energy(bank)
		bank.target_kwh = _target_energy(bank)
		bank.usable_kwh = maxf(0.0, bank.stored_kwh - bank.reserve_kwh)
		bank.status = "CHARGING" if bank.storage_power_kw > EPS else ("DISCHARGING" if bank.storage_power_kw < -EPS else ("IDLE" if bank.connected else "ISOLATED"))
	return {"generators": generators, "panels": panels, "banks": banks,
		"source_order": _source_order.duplicate(),
		"feeders": _feeders.duplicate(true), "consumers": _consumers.duplicate(true), "buses": _buses.duplicate(true),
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
