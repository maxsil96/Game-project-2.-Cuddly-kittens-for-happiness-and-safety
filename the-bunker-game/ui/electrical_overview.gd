extends Control
## Read-only single-line instrument. All electrical values and switch states come
## from one detached model snapshot. Coordinates are graphical, not simulation.
const Palettes = preload("res://ui/palettes.gd")
const CANVAS := Vector2(960, 450)
const EPS := 0.000001
const BUS_Y := 166.0
var palette_id := "amber"
var _readings: Dictionary = {}
var _font: Font
var _accent: Color
var _ink: Color
var _dim: Color
var _frame: Color
var _warn: Color
var _bg: Color

func _init(id: String = "amber") -> void:
	palette_id = id
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true

func _ready() -> void:
	resized.connect(queue_redraw)

func refresh(snapshot: Dictionary) -> void:
	_readings = snapshot
	queue_redraw()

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

	var slots_a := [80.0, 192.0, 304.0]
	var slots_b := [580.0]
	var used := {"A": 0, "B": 0}
	for unit in _readings.generators:
		var bus: String = unit.bus
		var slots: Array = slots_a if bus == "A" else slots_b
		var index: int = used[bus]
		# The current model has three fixed A feeders and one fixed B feeder.
		if index < slots.size():
			_draw_generator(unit, slots[index])
		used[bus] += 1

	# Feeder transfers change the actual tapped rail, not just the text.
	used = {"A": 0, "B": 0}
	for load in _readings.loads:
		var bus: String = load.bus
		var x: float = (322.0 if bus == "A" else 492.0) + used[bus] * 50.0
		_draw_load(load, x)
		used[bus] += 1

	for bank in _readings.banks:
		_draw_bank(bank, _bank_x(bank.id))
	_draw_solar()
	_line(Vector2(8, 422), Vector2(952, 422), _frame)
	_text(Vector2(14, 438), "AC BRIGHT = LIVE   DC BRIGHT = FLOW   OPEN CONTACT = ISOLATED   ARROW = FLOW", 11, _dim)
	_right(Vector2(950, 438), "READ ONLY / LIVE TELEMETRY", 11, _dim)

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

func _draw_load(load: Dictionary, x: float) -> void:
	var bus_color := _bus_ink(load.bus)
	var served_color := bus_color if load.connected else _dim
	_vertical_switch(x, BUS_Y, 205, load.connected, bus_color, served_color)
	_line(Vector2(x - 7, 205), Vector2(x + 7, 205), served_color)
	_line(Vector2(x - 7, 205), Vector2(x, 213), served_color)
	_line(Vector2(x + 7, 205), Vector2(x, 213), served_color)
	if load.served_kw > EPS:
		_arrow(Vector2(x + 10, 193), Vector2.DOWN, _accent)
	_center(x, 226, load.id, 10, _ink)
	_center(x, 238, "%.1f" % load.served_kw, 10, _warn if load.served_kw + EPS < load.demand_kw else _dim)

func _bank_x(id: String) -> float:
	return 90.0 if id == "BAT-A" else 598.0

func _draw_bank(bank: Dictionary, x: float) -> void:
	var bus_color := _bus_ink(bank.bus)
	var connected_color := bus_color if bank.connected else _dim
	var flow_color := _accent if absf(bank.power_kw) > EPS else _dim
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
		var fill := clampf(bank.soc * 10.0 - i, 0.0, 1.0)
		draw_rect(Rect2(x - 28 + i * 5.7, 266, 4.5, 17), _frame, false)
		if fill > 0.0:
			draw_rect(Rect2(x - 28 + i * 5.7, 266, 4.5 * fill, 17), flow_color if bank.soc > 0.1 else _warn)
	_center(x, 304, "%s  %05.1f%%" % [bank.id, bank.soc * 100.0], 13, _ink)
	_center(x, 319, "%+.2f kW" % bank.power_kw, 13, flow_color)
	_center(x, 334, bank.status, 11, flow_color)
	_center(x, 348, "%.1f / %.0f kWh" % [bank.stored_kwh, bank.capacity_kwh], 11, _dim)
	_center(x, 362, "AC " + ("CONNECTED" if bank.connected else "ISOLATED"), 10, connected_color)
	_center(x, 376, "DC +%.2f kW" % bank.solar_charge_kw, 10, _dim)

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
	_text(Vector2(682, 408), "LOAD MODEL: AGGREGATE", 10, _dim)
	_right(Vector2(940, 408), "DEMAND UNMET" if r.unserved_kw > EPS else "DEMAND SERVED", 10, _warn if r.unserved_kw > EPS else _accent)

func _metric(y: float, label: String, value: String, color: Color) -> void:
	_text(Vector2(682, y), label, 11, _dim)
	_right(Vector2(940, y), value, 13, color)

func _bar(rect: Rect2, fraction: float) -> void:
	var segment := rect.size.x / 24.0
	for i in range(24):
		var part := clampf(fraction * 24.0 - i, 0.0, 1.0)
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
