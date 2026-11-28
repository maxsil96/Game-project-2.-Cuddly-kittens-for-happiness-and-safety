extends Control
## Single-line instrument with direct operator command requests. All electrical values and switch states come
## from one detached model snapshot. Coordinates are graphical, not simulation.
signal command_requested(action: String, target: String)
const Palettes = preload("res://ui/palettes.gd")
const CANVAS := Vector2(960, 450)
const EPS := 0.000001
const BUS_Y := 166.0
var palette_id := "amber"
var _readings: Dictionary = {}
var _static_key: Array = []
var _motion_key: Array = []
var _font: Font
var _accent: Color
var _ink: Color
var _dim: Color
var _frame: Color
var _warn: Color
var _bg: Color
var _effects: FlowEffects
var _hover_target := ""
var _pressed: Dictionary = {}
var _command_result := ""
var _command_accepted := true

func _init(id: String = "amber") -> void:
	palette_id = id
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true

func _ready() -> void:
	resized.connect(queue_redraw)
	mouse_exited.connect(_clear_hover)
	_effects = FlowEffects.new()
	_effects.palette_id = palette_id
	add_child(_effects)
	_effects.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_refresh_effects()

func refresh(snapshot: Dictionary) -> void:
	# Retain full precision for telemetry; invalidate drawings only when the
	# visible state changes. A one-second energy tick often changes no pixels.
	_readings = snapshot
	var next_key := _static_signature(snapshot)
	if next_key != _static_key:
		_static_key = next_key
		queue_redraw()
	_refresh_effects()

func _refresh_effects() -> void:
	if not is_instance_valid(_effects):
		return
	var next_key := _motion_signature(_readings)
	if next_key == _motion_key:
		return
	_motion_key = next_key
	_effects.configure(_effect_geometry())

# These keys describe presentation, not model state. Use the same precision
# as the displayed text and bars; keep discrete status/flow changes exact.
func _static_signature(r: Dictionary) -> Array:
	if r.is_empty():
		return []
	var key: Array = [
		"%.1f/%.1f/%.1f/%.2f/%.1f/%.1f/%.1f" % [r.ac_installed_kw, r.ac_available_kw,
			r.ac_generation_kw, r.solar_output_kw, r.demand_kw, r.served_kw, r.unserved_kw],
		r.unserved_kw > EPS, r.solar_target, r.solar_output_kw > EPS,
		"%.1f/%.0f/%.1f" % [r.fuel_l, r.fuel_capacity_l, r.fuel_l / r.fuel_capacity_l * 100.0],
		_bar_fraction(r.fuel_l / r.fuel_capacity_l), r.fuel_l / r.fuel_capacity_l > 0.1,
		r.tie.id, r.tie.from, r.tie.to, r.tie.closed, "%+.1f" % r.tie.power_kw,
		_flow_sign(r.tie.power_kw)]
	for bus in ["A", "B"]:
		var info: Dictionary = r.buses[bus]
		key.append([info.energized, "%.1f/%.1f/%.1f/%.1f" % [info.generation_kw,
			info.demand_kw, info.served_kw, info.accessible_generation_headroom_kw]])
	for unit in r.generators:
		key.append([unit.id, unit.bus, unit.kind, unit.status, unit.running, unit.connected, unit.derated,
			"%.1f/%.1f" % [unit.output_kw, unit.available_kw], unit.output_kw > EPS, unit.available_kw > EPS])
	for load in r.feeders:
		key.append([load.id, load.bus, load.connected, _feeder_value(load),
			load.served_kw > EPS, load.served_kw + EPS < load.demand_kw])
	for bank in r.banks:
		key.append([bank.id, bank.bus, bank.connected, bank.status,
			"%.1f/%+.2f/%.1f/%.0f/%.2f" % [bank.soc * 100.0, bank.storage_power_kw,
				bank.stored_kwh, bank.capacity_kwh, bank.solar_charge_kw],
			_bar_fraction(bank.soc), bank.soc > 0.1, absf(bank.storage_power_kw) > EPS,
			bank.ac_charge_kw > EPS, bank.discharge_kw > EPS, bank.solar_charge_kw > EPS])
	for panel in r.panels:
		key.append([panel.id, panel.status, panel.connected, "%.2f" % panel.output_kw, panel.output_kw > EPS])
	return key

func _motion_signature(r: Dictionary) -> Array:
	if r.is_empty():
		return []
	# Bus-segment directions depend on exact injections, not rounded readings.
	# Storage energy and fuel reserves do not enter this key unless they change
	# actual flow or equipment state.
	var key: Array = [r.buses.A.energized, r.buses.B.energized, r.tie.closed,
		r.tie.from, r.tie.to, r.tie.power_kw, r.solar_target, r.solar_output_kw]
	for unit in r.generators:
		key.append([unit.id, unit.bus, unit.running, unit.status, unit.derated, unit.connected, unit.output_kw])
	for load in r.feeders:
		key.append([load.id, load.bus, load.connected, load.served_kw])
	for bank in r.banks:
		key.append([bank.id, bank.bus, bank.connected, bank.storage_power_kw,
			bank.ac_charge_kw, bank.discharge_kw, bank.solar_charge_kw])
	for panel in r.panels:
		key.append([panel.id, panel.connected, panel.output_kw])
	return key

func _flow_sign(kw: float) -> int:
	return 1 if kw > EPS else (-1 if kw < -EPS else 0)

func _bar_fraction(fraction: float) -> float:
	# One tenth of a percentage point is already subpixel at the base layout.
	return roundf(clampf(fraction, 0.0, 1.0) * 1000.0) / 1000.0

func _draw() -> void:
	var factor := minf(size.x / CANVAS.x, size.y / CANVAS.y)
	if factor <= 0.0:
		return
	draw_set_transform((size - CANVAS * factor) * 0.5, 0.0, Vector2.ONE * factor)
	_font = get_theme_default_font()
	_accent = Palettes.color(palette_id, "accent")
	_ink = Palettes.color(palette_id, "text_bright")
	_dim = Palettes.color(palette_id, "muted")
	_frame = Palettes.color(palette_id, "border")
	_warn = Palettes.color(palette_id, "warning")
	_bg = Palettes.color(palette_id, "background")
	_text(Vector2(8, 25), "ELECTRICAL SYSTEMS", 24, _ink)
	_text(Vector2(8, 41), "02 / GENERATION & STORAGE", 12, _accent)
	_right(Vector2(952, 23), "MERIDIAN STATION", 14, _dim)
	_line(Vector2(8, 49), Vector2(952, 49), _frame)
	if _readings.is_empty():
		_text(Vector2(8, 80), "NO TELEMETRY", 15, _warn)
		draw_set_transform(Vector2.ZERO)
		return
	_draw_network()
	_draw_register()
	_draw_selection()
	draw_set_transform(Vector2.ZERO)

func _draw_network() -> void:
	draw_rect(Rect2(8, 58, 652, 356), _frame, false)
	_text(Vector2(20, 76), "// ELECTRICAL SINGLE-LINE", 13, _accent)
	_right(Vector2(648, 76), "AC / DC", 11, _dim)
	var buses: Dictionary = _readings.buses
	# Buses are layout rails; device positions are grouped by reported bus.
	_line(Vector2(28, BUS_Y), Vector2(395, BUS_Y), _bus_ink("A"), 3)
	_line(Vector2(475, BUS_Y), Vector2(644, BUS_Y), _bus_ink("B"), 3)
	_text(Vector2(28, 157), "BUS A", 12, _bus_ink("A"))
	_right(Vector2(644, 157), "BUS B", 12, _bus_ink("B"))
	_text(Vector2(28, 182), "LIVE" if buses.A.energized else "DEAD", 11, _bus_ink("A"))
	_right(Vector2(644, 182), "LIVE" if buses.B.energized else "DEAD", 11, _bus_ink("B"))
	_draw_tie(_readings.tie)

	for item in _generator_layout():
		_draw_generator(item.record, item.x)

	# Feeder transfers change the actual tapped rail, not just the text.
	for item in _load_layout():
		_draw_load(item.record, item.x)

	for bank in _readings.banks:
		_draw_bank(bank, _bank_x(bank.id))
	_draw_solar()
	_line(Vector2(8, 422), Vector2(952, 422), _frame)
	_text(Vector2(14, 438), "BRIGHT AC = LIVE   OPEN = ISOLATED   TRACE = POWER FLOW", 11, _dim)
	_right(Vector2(950, 438), _command_result if not _command_result.is_empty() else "CLICK SYMBOL / CONTACT", 11, _accent if _command_accepted and not _command_result.is_empty() else (_warn if not _command_accepted else _dim))

# Same virtual coordinate system as drawing; separate machine and contact
# hit regions. Clicking requests a specific state, never mutates telemetry.
func _region(rect: Rect2, key: String, target: String, action: String, hint: String) -> Dictionary:
	return {"rect": rect, "key": key, "target": target, "action": action, "hint": hint}

func _contact(rect: Rect2, key: String, target: String, closed: bool) -> Dictionary:
	var action := "open" if closed else "close"
	return _region(rect, key, target, action, target + " / " + action.to_upper() + " CONTACT")

func _hit_regions() -> Array[Dictionary]:
	var regions: Array[Dictionary] = []
	if _readings.is_empty():
		return regions
	for item in _generator_layout():
		var unit: Dictionary = item.record
		var action := "stop" if unit.running else "start"
		regions.append(_region(Rect2(item.x - 40, 80, 80, 65), unit.id + "/machine", unit.id,
			action, unit.id + " / " + action.to_upper() + " GENERATOR"))
		regions.append(_contact(Rect2(item.x - 22, 145, 44, 21), unit.id + "/feeder", unit.id, unit.connected))
	for item in _load_layout():
		var load: Dictionary = item.record
		var width: float = 22.0 if load.bus == "B" else 44.0
		regions.append(_contact(Rect2(item.x - width * 0.5, 166, width, 39), load.id + "/contact", load.id, load.connected))
		regions.append(_region(Rect2(item.x - width * 0.5, 205, width, 37), load.id + "/body", load.id,
			"inspect_feeder", load.id + " / INSPECT FEEDER"))
	regions.append(_contact(Rect2(398, 119, 74, 77), "BT-01/contact", "BT-01", _readings.tie.closed))
	for bank in _readings.banks:
		var x := _bank_x(bank.id)
		regions.append(_contact(Rect2(x - 29, 187, 58, 55), bank.id + "/AC-contact", bank.id, bank.connected))
		regions.append(_contact(Rect2(x - 45, 242, 90, 136), bank.id + "/AC-body", bank.id, bank.connected))
	# Each selector contact independently chooses its bank; clicking the
	# selected branch opens it. The controller body is a passive indicator.
	for bank in _readings.banks:
		var x := _bank_x(bank.id)
		var terminal := x + (32.0 if x < 344.0 else -32.0)
		var mid := (terminal + 344.0) * 0.5
		var selected: bool = _readings.solar_target == bank.id
		var action := "solar_off" if selected else ("solar_a" if bank.id == "BAT-A" else "solar_b")
		regions.append(_region(Rect2(mid - 18, 254, 36, 40), bank.id + "/DC", "PV-CTRL",
			action, "PV-CTRL / " + ("OPEN " if selected else "ROUTE TO ") + bank.id))
	for i in range(_readings.panels.size()):
		var panel: Dictionary = _readings.panels[i]
		regions.append(_contact(Rect2(344.0 + (i - 1) * 82.0 - 34, 326, 68, 85),
			panel.id + "/DC", panel.id, panel.connected))
	return regions

func _target_at(local_point: Vector2) -> Dictionary:
	var factor := minf(size.x / CANVAS.x, size.y / CANVAS.y)
	if factor <= 0.0:
		return {}
	var virtual_point := (local_point - (size - CANVAS * factor) * 0.5) / factor
	for region in _hit_regions():
		if region.rect.has_point(virtual_point):
			return region
	return {}

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var target := _target_at(event.position)
		var key: String = target.get("key", "")
		tooltip_text = target.get("hint", "")
		if key != _hover_target:
			_hover_target = key
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if not key.is_empty() else Control.CURSOR_ARROW
			queue_redraw()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var target := _target_at(event.position)
		if event.pressed:
			_pressed = target
			if not target.is_empty():
				accept_event()
			return
		# Release must still be over the same control with the same requested
		# action; dragging or a changed state must not trigger a different command.
		var execute := not target.is_empty() and target == _pressed
		_pressed = {}
		if execute:
			accept_event()
			command_requested.emit(target.action, target.target)
			# The command synchronously refreshes telemetry through the session.
			var updated := _target_at(event.position)
			tooltip_text = updated.get("hint", "")

func show_result(result: Dictionary) -> void:
	_command_result = result.message
	_command_accepted = result.accepted
	queue_redraw()

func _clear_hover() -> void:
	_hover_target = ""
	_pressed = {}
	tooltip_text = ""
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	queue_redraw()

func _draw_selection() -> void:
	if _hover_target.is_empty():
		return
	for region in _hit_regions():
		if region.key == _hover_target:
			draw_rect(region.rect, _ink, false, 1.0)
			break

# Shared positions for static symbols and the animated overlay.
func _generator_layout() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var used := {"A": 0, "B": 0}
	for unit in _readings.generators:
		var bus: String = unit.bus
		var slots := [80.0, 192.0, 304.0] if bus == "A" else [580.0]
		var index: int = used[bus]
		# Installed topology: three fixed A feeders and one fixed B feeder.
		if index < slots.size():
			result.append({"record": unit, "x": slots[index]})
		used[bus] += 1
	return result

func _load_layout() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var used := {"A": 0, "B": 0}
	for load in _readings.feeders:
		var bus: String = load.bus
		# Compact interim layout accommodates every feeder on either bus.
		# Full distribution instruments and layout refinement follow separately.
		var x: float = 322.0 - used[bus] * 60.0 if bus == "A" else 486.0 + used[bus] * 24.0
		result.append({"record": load, "x": x})
		used[bus] += 1
	return result

func _draw_generator(unit: Dictionary, x: float) -> void:
	var faulty: bool = unit.status == "FAULT" or unit.status == "FUEL EMPTY"
	var status_ink := _warn if faulty or unit.derated else (_accent if unit.running else _dim)
	var source_ink := _accent if unit.available_kw > EPS else _dim
	_center(x, 92, unit.id, 13, _ink)
	draw_arc(Vector2(x, 109), 11, 0.0, TAU, 32, status_ink, 1.5, true)
	if unit.kind == "geothermal":
		var wave := PackedVector2Array()
		for i in range(21):
			wave.append(Vector2(x - 7 + i * 0.7, 109 - sin(i * TAU / 20.0) * 4.0))
		draw_polyline(wave, status_ink, 1.2, true)
	else:
		_center(x, 113, "G", 11, status_ink)
	_center(x, 131, unit.status + (" / DERATE" if unit.derated and not faulty else ""), 10, status_ink)
	_center(x, 143, "%.1f / %.1f kW" % [unit.output_kw, unit.available_kw], 10, _ink)
	_vertical_switch(x, 147, BUS_Y, unit.connected, source_ink, _bus_ink(unit.bus))
	if unit.output_kw > EPS:
		_arrow(Vector2(x + 12, 151), Vector2.DOWN, _accent)

func _draw_tie(tie: Dictionary) -> void:
	var x1 := 395.0
	var x2 := 475.0
	var cy := BUS_Y
	_center(435, 132, tie.id, 12, _ink)
	_center(435, 145, "CLOSED" if tie.closed else "OPEN", 10, _accent if tie.closed else _dim)
	_horizontal_switch(x1, x2, cy, tie.closed, _bus_ink(tie.from), _bus_ink(tie.to))
	_center(435, 184, "%+.1f kW" % tie.power_kw, 11, _accent if absf(tie.power_kw) > EPS else _dim)
	if absf(tie.power_kw) > EPS:
		_arrow(Vector2(435, 194), Vector2.RIGHT if tie.power_kw > 0.0 else Vector2.LEFT, _accent)

func _feeder_value(load: Dictionary) -> String:
	# Compact B-side labels have room for four characters at the base scale.
	return "%.0f" % load.served_kw if load.bus == "B" and load.served_kw >= 99.95 else "%.1f" % load.served_kw

func _draw_load(load: Dictionary, x: float) -> void:
	var bus_color := _bus_ink(load.bus)
	var served_color := bus_color if load.connected else _dim
	_vertical_switch(x, BUS_Y, 205, load.connected, bus_color, served_color)
	_line(Vector2(x - 7, 205), Vector2(x + 7, 205), served_color)
	_line(Vector2(x - 7, 205), Vector2(x, 213), served_color)
	_line(Vector2(x + 7, 205), Vector2(x, 213), served_color)
	if load.served_kw > EPS:
		_arrow(Vector2(x + 10, 193), Vector2.DOWN, _accent)
	_center(x, 226, "F" + String(load.id).right(2), 10, _ink)
	_center(x, 238, _feeder_value(load), 10, _warn if load.served_kw + EPS < load.demand_kw else _dim)

func _bank_x(id: String) -> float:
	return 90.0 if id == "BAT-A" else 598.0

func _draw_bank(bank: Dictionary, x: float) -> void:
	var bus_color := _bus_ink(bank.bus)
	var connected_color := bus_color if bank.connected else _dim
	var flow_color := _accent if absf(bank.storage_power_kw) > EPS else _dim
	_vertical_switch(x, BUS_Y, 221, bank.connected, bus_color, connected_color)
	_center(x + 33, 204, "CL" if bank.connected else "OP", 10, connected_color)
	draw_rect(Rect2(x - 31, 221, 62, 20), connected_color, false)
	_center(x, 235, "INV/CHG", 10, connected_color)
	_line(Vector2(x, 241), Vector2(x, 262), connected_color)
	if bank.ac_charge_kw > EPS or bank.discharge_kw > EPS:
		_arrow(Vector2(x + 13, 249), Vector2.DOWN if bank.ac_charge_kw > EPS else Vector2.UP, _accent)
	draw_rect(Rect2(x - 32, 262, 64, 25), _ink, false, 1.5)
	draw_rect(Rect2(x - 8, 258, 16, 4), _ink)
	for i in range(10):
		var fill := clampf(_bar_fraction(bank.soc) * 10.0 - i, 0.0, 1.0)
		draw_rect(Rect2(x - 28 + i * 5.7, 266, 4.5, 17), _frame, false)
		if fill > 0.0:
			draw_rect(Rect2(x - 28 + i * 5.7, 266, 4.5 * fill, 17), flow_color if bank.soc > 0.1 else _warn)
	_center(x, 304, "%s  %05.1f%%" % [bank.id, bank.soc * 100.0], 13, _ink)
	_center(x, 319, "%+.2f kW" % bank.storage_power_kw, 13, flow_color)
	_center(x, 334, bank.status, 11, flow_color)
	_center(x, 348, "%.1f / %.0f kWh" % [bank.stored_kwh, bank.capacity_kwh], 11, _dim)
	_center(x, 362, "AC " + ("CONNECTED" if bank.connected else "ISOLATED"), 10, connected_color)
	_center(x, 376, "PV IN +%.2f kW" % bank.solar_charge_kw, 10, _dim)

func _draw_solar() -> void:
	var center := 344.0
	var active: bool = _readings.solar_output_kw > EPS
	var dc_ink := _accent if active else _dim
	# DC charging paths are deliberately distinct from the AC bus paths.
	for bank in _readings.banks:
		var x := _bank_x(bank.id)
		var end := x + (32.0 if x < center else -32.0)
		var selected: bool = _readings.solar_target == bank.id
		var c := _accent if bank.solar_charge_kw > EPS else _dim
		_horizontal_switch(minf(end, center), maxf(end, center), 274, selected, c, c)
		if bank.solar_charge_kw > EPS:
			_arrow(Vector2((end + center) * 0.5 + (18.0 if end > center else -18.0), 265), Vector2.RIGHT if end > center else Vector2.LEFT, _accent)
	_line(Vector2(center, 274), Vector2(center, 294), dc_ink)
	draw_rect(Rect2(center - 57, 294, 114, 23), _bg)
	draw_rect(Rect2(center - 57, 294, 114, 23), dc_ink, false)
	_center(center, 308, "PV CHARGE CTRL", 11, dc_ink)
	_line(Vector2(center, 317), Vector2(center, 326), dc_ink)
	_line(Vector2(center - 82, 326), Vector2(center + 82, 326), dc_ink)
	for i in range(_readings.panels.size()):
		var panel: Dictionary = _readings.panels[i]
		var x := center + (i - 1) * 82.0
		var c := _warn if panel.status == "FAULT" else (_accent if panel.output_kw > EPS else _dim)
		_vertical_switch(x, 326, 348, panel.connected, dc_ink, c)
		draw_rect(Rect2(x - 19, 348, 38, 24), c, false, 1.3)
		for j in range(1, 3):
			_line(Vector2(x - 19 + j * 38.0 / 3.0, 348), Vector2(x - 19 + j * 38.0 / 3.0, 372), c)
		_line(Vector2(x - 19, 360), Vector2(x + 19, 360), c)
		_center(x, 385, panel.id, 11, _ink)
		_center(x, 397, "%.2f kW" % panel.output_kw, 10, c)
		_center(x, 408, panel.status, 9, c)

# Build motion geometry only on telemetry refresh, never in the simulation.
# Each route is an ordered, nonzero delivered-power path. Bus segments show
# diagrammatic net transfer between the drawn taps, not physical AC current.
func _effect_geometry() -> Dictionary:
	var routes: Array[Dictionary] = []
	var pulses: Array[Dictionary] = []
	if _readings.is_empty():
		return {"routes": routes, "pulses": pulses}
	var taps := {"A": [], "B": []}
	for bus in ["A", "B"]:
		if _readings.buses[bus].energized:
			var left := 28.0 if bus == "A" else 475.0
			var right := 395.0 if bus == "A" else 644.0
			pulses.append({"kind": "line", "a": Vector2(left, BUS_Y), "b": Vector2(right, BUS_Y)})
	for item in _generator_layout():
		var unit: Dictionary = item.record
		var x: float = item.x
		if unit.running and unit.status == "RUNNING":
			pulses.append({"kind": "circle", "center": Vector2(x, 109), "radius": 11.0,
				"warning": unit.derated})
		if unit.connected and unit.output_kw > EPS:
			_add_flow(routes, unit.id, Vector2(x, 147), Vector2(x, BUS_Y), unit.output_kw)
			taps[unit.bus].append({"x": x, "kw": unit.output_kw})
	for item in _load_layout():
		var load: Dictionary = item.record
		var x: float = item.x
		if load.connected and load.served_kw > EPS:
			_add_flow(routes, load.id, Vector2(x, BUS_Y), Vector2(x, 205), load.served_kw)
			taps[load.bus].append({"x": x, "kw": -load.served_kw})
			pulses.append({"kind": "line", "a": Vector2(x - 7, 205), "b": Vector2(x + 7, 205)})
	for bank in _readings.banks:
		var x := _bank_x(bank.id)
		var ac_flow: float = bank.ac_charge_kw - bank.discharge_kw
		if bank.connected and absf(ac_flow) > EPS:
			_add_flow(routes, bank.id + "/AC", Vector2(x, BUS_Y), Vector2(x, 221), ac_flow)
			_add_flow(routes, bank.id + "/CONVERTER", Vector2(x, 241), Vector2(x, 262), ac_flow)
			taps[bank.bus].append({"x": x, "kw": -ac_flow})
			pulses.append({"kind": "rect", "rect": Rect2(x - 31, 221, 62, 20)})
		if absf(bank.storage_power_kw) > EPS:
			pulses.append({"kind": "rect", "rect": Rect2(x - 32, 262, 64, 25)})
		if _readings.solar_target == bank.id and bank.solar_charge_kw > EPS:
			var terminal := x + (32.0 if x < 344.0 else -32.0)
			_add_flow(routes, bank.id + "/DC", Vector2(344, 274), Vector2(terminal, 274), bank.solar_charge_kw)
	var tie: Dictionary = _readings.tie
	if tie.closed and absf(tie.power_kw) > EPS:
		_add_flow(routes, tie.id, Vector2(395, BUS_Y), Vector2(475, BUS_Y), tie.power_kw)
		taps[tie.from].append({"x": 395.0, "kw": -tie.power_kw})
		taps[tie.to].append({"x": 475.0, "kw": tie.power_kw})
	for bus in ["A", "B"]:
		# Sum reported injections from left to right along the drawn ideal bus.
		# No particles on a bus section without a net transfer.
		var entries: Array = taps[bus]
		entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.x < b.x)
		var net := 0.0
		for i in range(entries.size() - 1):
			net += float(entries[i].kw)
			_add_flow(routes, "BUS-" + bus + "/" + str(i),
				Vector2(entries[i].x, BUS_Y), Vector2(entries[i + 1].x, BUS_Y), net)
	for i in range(_readings.panels.size()):
		var panel: Dictionary = _readings.panels[i]
		var x := 344.0 + (i - 1) * 82.0
		if panel.connected and panel.output_kw > EPS:
			_add_flow(routes, panel.id, Vector2(x, 348), Vector2(x, 326), panel.output_kw)
			_add_flow(routes, panel.id + "/DC", Vector2(x, 326), Vector2(344, 326), panel.output_kw)
			pulses.append({"kind": "rect", "rect": Rect2(x - 19, 348, 38, 24)})
	if _readings.solar_output_kw > EPS:
		_add_flow(routes, "PV/INPUT", Vector2(344, 326), Vector2(344, 317), _readings.solar_output_kw)
		_add_flow(routes, "PV/OUTPUT", Vector2(344, 294), Vector2(344, 274), _readings.solar_output_kw)
		pulses.append({"kind": "rect", "rect": Rect2(287, 294, 114, 23)})
	return {"routes": routes, "pulses": pulses}

func _add_flow(routes: Array[Dictionary], id: String, a: Vector2, b: Vector2, signed_kw: float) -> void:
	if absf(signed_kw) <= EPS or a.is_equal_approx(b):
		return
	routes.append({"id": id, "from": a if signed_kw > 0.0 else b,
		"to": b if signed_kw > 0.0 else a, "kw": absf(signed_kw)})

func _draw_register() -> void:
	draw_rect(Rect2(670, 58, 282, 356), _frame, false)
	_text(Vector2(682, 76), "// POWER BALANCE", 13, _accent)
	var r := _readings
	var y := 97.0
	_metric(y, "AC INSTALLED", "%.1f kW" % r.ac_installed_kw, _dim)
	_metric(y + 20, "AC AVAILABLE", "%.1f kW" % r.ac_available_kw, _ink)
	_metric(y + 40, "AC GENERATED", "%.1f kW" % r.ac_generation_kw, _ink)
	_metric(y + 60, "PV GENERATED", "%.2f kW" % r.solar_output_kw, _ink)
	_metric(y + 80, "DEMAND / SERVED kW", "%.1f / %.1f" % [r.demand_kw, r.served_kw], _ink)
	_metric(y + 100, "UNSERVED", "%.1f kW" % r.unserved_kw, _warn if r.unserved_kw > EPS else _dim)
	_line(Vector2(682, 205), Vector2(940, 205), _frame)
	_text(Vector2(682, 222), "// BUS REGISTER [kW]", 12, _accent)
	_right(Vector2(864, 238), "A / LIVE" if r.buses.A.energized else "A / DEAD", 11, _bus_ink("A"))
	_right(Vector2(940, 238), "B / LIVE" if r.buses.B.energized else "B / DEAD", 11, _bus_ink("B"))
	var rows := [["GEN", "generation_kw"], ["LOAD", "demand_kw"], ["SERVED", "served_kw"], ["HEADROOM*", "accessible_generation_headroom_kw"]]
	for i in range(rows.size()):
		var key: String = rows[i][1]
		var row_y := 254.0 + i * 16.0
		_text(Vector2(682, row_y), rows[i][0], 11, _dim)
		_right(Vector2(864, row_y), "%.1f" % r.buses.A[key], 12, _ink)
		_right(Vector2(940, row_y), "%.1f" % r.buses.B[key], 12, _ink)
	_text(Vector2(682, 315), "* ONLINE AC / NOT ADDITIVE", 10, _dim)
	_line(Vector2(682, 324), Vector2(940, 324), _frame)
	_text(Vector2(682, 341), "DG-01 / FUEL RESERVE", 12, _accent)
	_right(Vector2(940, 341), "%.1f%%" % (r.fuel_l / r.fuel_capacity_l * 100.0), 12, _ink)
	_bar(Rect2(682, 349, 258, 12), r.fuel_l / r.fuel_capacity_l)
	_metric(377, "FUEL", "%.1f / %.0f L" % [r.fuel_l, r.fuel_capacity_l], _ink)
	_metric(394, "PV CHARGE TARGET", r.solar_target if not r.solar_target.is_empty() else "OFF", _ink)
	_text(Vector2(682, 408), "FEEDER OUTPUT [kW]", 10, _dim)
	_right(Vector2(940, 408), "DEMAND UNMET" if r.unserved_kw > EPS else "DEMAND SERVED", 10, _warn if r.unserved_kw > EPS else _accent)

func _metric(y: float, label: String, value: String, color: Color) -> void:
	_text(Vector2(682, y), label, 11, _dim)
	_right(Vector2(940, y), value, 13, color)

func _bar(rect: Rect2, fraction: float) -> void:
	var segment := rect.size.x / 24.0
	for i in range(24):
		var part := clampf(_bar_fraction(fraction) * 24.0 - i, 0.0, 1.0)
		var pos := rect.position + Vector2(i * segment, 0)
		draw_rect(Rect2(pos, Vector2(segment - 2, rect.size.y)), _frame, false)
		if part > 0.0:
			draw_rect(Rect2(pos, Vector2((segment - 2) * part, rect.size.y)), _accent if fraction > 0.1 else _warn)

func _bus_ink(bus: String) -> Color:
	return _accent if _readings.buses[bus].energized else _dim

func _vertical_switch(x: float, top: float, bottom: float, closed: bool, before: Color, after: Color) -> void:
	var mid := (top + bottom) * 0.5
	var gap := minf(5.0, (bottom - top) * 0.3)
	_line(Vector2(x, top), Vector2(x, mid - gap), before)
	_line(Vector2(x, mid + gap), Vector2(x, bottom), after)
	draw_circle(Vector2(x, mid - gap), 1.7, before)
	draw_circle(Vector2(x, mid + gap), 1.7, after)
	_line(Vector2(x, mid - gap), Vector2(x if closed else x + 7, mid + gap), before)

func _horizontal_switch(left: float, right: float, y: float, closed: bool, before: Color, after: Color) -> void:
	var mid := (left + right) * 0.5
	_line(Vector2(left, y), Vector2(mid - 7, y), before)
	_line(Vector2(mid + 7, y), Vector2(right, y), after)
	draw_circle(Vector2(mid - 7, y), 1.8, before)
	draw_circle(Vector2(mid + 7, y), 1.8, after)
	_line(Vector2(mid - 7, y), Vector2(mid + 7, y if closed else y - 9), before)

func _arrow(point: Vector2, direction: Vector2, color: Color) -> void:
	var side := Vector2(-direction.y, direction.x)
	draw_colored_polygon(PackedVector2Array([point + direction * 5,
		point - direction * 4 + side * 3, point - direction * 4 - side * 3]), color)

func _line(a: Vector2, b: Vector2, color: Color, width: float = 1.2) -> void:
	draw_line(a, b, color, width, true)

func _text(pos: Vector2, value: String, font_size: int, color: Color) -> void:
	draw_string(_font, pos, value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)

func _center(x: float, y: float, value: String, font_size: int, color: Color) -> void:
	var width := _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	_text(Vector2(x - width * 0.5, y), value, font_size, color)

func _right(pos: Vector2, value: String, font_size: int, color: Color) -> void:
	var width := _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	_text(pos - Vector2(width, 0), value, font_size, color)

# A small independent CanvasItem redraws only motion; the text and schematic
# remain cached between telemetry updates. No shaders, timers or model writes.
class FlowEffects:
	extends Control

	const VIRTUAL_SIZE := Vector2(960, 450)
	const TRACE_SPEED := 52.0
	const TRACE_SPACING := 42.0
	var palette_id := "amber"
	var geometry: Dictionary = {}
	var phase := 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = true
		resized.connect(queue_redraw)
		visibility_changed.connect(_update_processing)
		_update_processing()

	func configure(value: Dictionary) -> void:
		if value == geometry:
			return
		geometry = value
		_update_processing()
		# When stopping, clear the old overlay immediately. While running the
		# normal per-frame redraw handles changed geometry without a phase reset.
		if not is_processing():
			queue_redraw()

	func _update_processing() -> void:
		set_process(is_visible_in_tree() and not geometry.is_empty()
			and (not geometry.routes.is_empty() or not geometry.pulses.is_empty()))

	func _process(delta: float) -> void:
		# Frame-synchronous motion: no secondary 30 Hz accumulator to produce
		# uneven frame intervals or an extra redraw at the simulation boundary.
		phase = fmod(phase + delta, 210.0)
		queue_redraw()

	func _draw() -> void:
		if geometry.is_empty():
			return
		var factor := minf(size.x / VIRTUAL_SIZE.x, size.y / VIRTUAL_SIZE.y)
		if factor <= 0.0:
			return
		draw_set_transform((size - VIRTUAL_SIZE * factor) * 0.5, 0.0, Vector2.ONE * factor)
		var accent := Palettes.color(palette_id, "accent")
		var bright := Palettes.color(palette_id, "text_bright")
		var warning := Palettes.color(palette_id, "warning")
		# Slow, shallow phosphor breathing. Preserve a solid static trace.
		var breath := 0.5 + 0.5 * sin(phase * TAU / 2.5)
		for symbol in geometry.pulses:
			var color := warning if symbol.get("warning", false) else accent
			var halo := Color(color, lerpf(0.06, 0.24, breath))
			match symbol.kind:
				"line":
					draw_line(symbol.a, symbol.b, halo, 5.5, true)
				"circle":
					draw_arc(symbol.center, symbol.radius, 0.0, TAU, 32, halo, 4.0, true)
				"rect":
					draw_rect(symbol.rect, halo, false, 3.5)
		for route in geometry.routes:
			_draw_trace(route, accent, bright)
		draw_set_transform(Vector2.ZERO)

	func _draw_trace(route: Dictionary, accent: Color, bright: Color) -> void:
		var start: Vector2 = route.from
		var end: Vector2 = route.to
		var length := start.distance_to(end)
		if length <= 0.0:
			return
		var direction := (end - start) / length
		# Identical visual speed for every nonzero flow; the numeric kW readings
		# carry magnitude. Offset by stable ID to avoid a global synchronized flash.
		var offset := fposmod(phase * TRACE_SPEED + float(posmod(String(route.id).hash(), 42)), TRACE_SPACING)
		var distance := offset
		while distance <= length + 6.0:
			var tail := clampf(distance - 6.0, 0.0, length)
			var head := clampf(distance, 0.0, length)
			if head > tail:
				draw_line(start + direction * tail, start + direction * head, Color(accent, 0.22), 5.0, true)
				draw_line(start + direction * tail, start + direction * head, Color(bright, 0.85), 2.0, true)
			if distance <= length:
				draw_circle(start + direction * distance, 1.7, bright)
			distance += TRACE_SPACING
