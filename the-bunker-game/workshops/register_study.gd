extends Control
## Isolated production-layout transcriptions, not live station instruments.
## Reference geometry: warehouse_page.gd _draw_structure/_draw_readouts;
## logistics_page.gd _draw_station_activity/ActivityOverlay;
## electrical_overview.gd _draw_bus_register. Values are synthetic.
const P = preload("res://ui/palettes.gd")
var palette_id := "phosphor"
var kind := 0
var variant := 0

func _ink(role: String) -> Color:
	return P.color(palette_id, role)

func _text(at: Vector2, value: String, pixels: int = 11, role: String = "text") -> void:
	draw_string(P.technical_font(), at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, _ink(role))

func _right(at: Vector2, value: String, pixels: int = 11, role: String = "text") -> void:
	var width := P.technical_font().get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	_text(at - Vector2(width, 0), value, pixels, role)

func _rule(origin: Vector2, y: float, left: float, right: float) -> void:
	draw_line(origin + Vector2(left, y), origin + Vector2(right, y), _ink("border"))

func _housing(rect: Rect2, header_height: float, open_reference: bool = false) -> void:
	var panel := _ink("panel")
	var bg := _ink("background")
	var edge := _ink("border")
	var light := _ink("border_bright")
	if variant == 0 and open_reference:
		return
	draw_rect(rect, panel)
	draw_rect(rect, edge, false)
	match variant:
		1:
			# Stationary rim and recessed screen, without raising noninteractive fields.
			draw_rect(rect.grow(-2.0), bg)
			draw_line(rect.position + Vector2(2, 2), Vector2(rect.end.x - 2, rect.position.y + 2), bg.darkened(0.5))
			draw_line(Vector2(rect.position.x + 2, rect.end.y - 2), rect.end - Vector2(2, 2), light)
		2:
			# Engraved nameplate; only the header projects visually.
			var header := Rect2(rect.position + Vector2.ONE, Vector2(rect.size.x - 2, header_height - 1))
			draw_rect(header, _ink("panel_alt"))
			draw_line(header.position, Vector2(header.end.x, header.position.y), light)
			draw_line(Vector2(header.position.x, header.end.y), header.end, bg.darkened(0.5))
		3:
			# Quiet face with recessed live-value channels.
			draw_rect(rect.grow(-2.0), panel)
			draw_line(rect.position + Vector2(1, 1), Vector2(rect.end.x - 1, rect.position.y + 1), light)

func _field(at: Vector2, width: float, height: float = 12.0) -> void:
	if variant != 3:
		return
	var rect := Rect2(at, Vector2(width, height))
	draw_rect(rect, _ink("background"))
	draw_line(rect.position, Vector2(rect.end.x, rect.position.y), _ink("border"))
	draw_line(Vector2(rect.position.x, rect.end.y), rect.end, _ink("panel_alt"))

func _draw() -> void:
	match kind:
		0:
			_inventory(Vector2(0, 0))
			_transfer(Vector2(340, 0), true)
			_transfer(Vector2(484, 0), false)
			_handler(Vector2(628, 0))
		1:
			_activity()
		2:
			_bus(Vector2(8, 0), "A", false, false)
			_bus(Vector2(229, 0), "B", false, true)
			_bus(Vector2(470, 0), "A", true, false)
			_bus(Vector2(691, 0), "B", true, true)

func _inventory(o: Vector2) -> void:
	_housing(Rect2(o, Vector2(332, 94)), 21)
	_text(o + Vector2(8, 16), "INVENTORY", 13, "text_bright")
	var ends := [165, 214, 264, 323]
	var widths := [77, 42, 42, 48]
	var headings := ["STORED", "IN", "OUT", "EMR"]
	for col in range(4):
		_right(o + Vector2(ends[col], 16), headings[col], 10, "muted")
		_field(o + Vector2(ends[col] - widths[col], 23), widths[col] + 2, 54)
	_rule(o, 21, 8, 324)
	_rule(o, 78, 8, 324)
	var categories := ["ELECTRICAL", "ELECTRONIC", "MECHANICAL", "STRUCTURAL"]
	var rows := [["080 / 100", "04", "02", "00"], ["072 / 100", "00", "03", "02"], ["091 / 100", "00", "00", "00"], ["064 / 100", "08", "05", "01"]]
	for row in range(4):
		var y := 33 + row * 14
		_text(o + Vector2(9, y), categories[row])
		for col in range(4):
			var value: String = rows[row][col]
			var role := "text_bright" if col == 0 or (col == 2 and value != "00") else "muted"
			if col == 1 and value != "00":
				role = "accent"
			elif col == 3 and value != "00":
				role = "warning"
			_right(o + Vector2(ends[col], y), value, 11, role)
	_text(o + Vector2(9, 89), "TOTAL", 10, "muted")
	var totals := ["307 / 400", "12", "10", "3"]
	for col in range(4):
		_right(o + Vector2(ends[col], 89), totals[col], 11, "text_bright" if col == 0 else "muted")

func _transfer(o: Vector2, inbound: bool) -> void:
	_housing(Rect2(o, Vector2(136, 113)), 19)
	_text(o + Vector2(6, 14), "INBOUND" if inbound else "OUTBOUND", 12, "text_bright")
	_rule(o, 19, 5, 131)
	if inbound:
		_rule(o, 65, 5, 131)
		_text(o + Vector2(6, 30), "RECLAMATION", 10, "muted")
		_field(o + Vector2(109, 20), 22)
		_right(o + Vector2(130, 30), "08", 11, "text_bright")
		_text(o + Vector2(6, 42), "STRUCTURAL")
		_text(o + Vector2(6, 54), "IN TRANSIT", 10, "accent")
		_field(o + Vector2(91, 44), 40)
		_right(o + Vector2(130, 54), "00:08", 10, "text_bright")
		_text(o + Vector2(6, 77), "MAT-01 RETURN", 10, "muted")
		_text(o + Vector2(6, 101), "IDLE", 10, "muted")
	else:
		_text(o + Vector2(6, 30), "TO MAT-01", 10, "muted")
		_text(o + Vector2(6, 45), "ELECTRICAL")
		_text(o + Vector2(6, 60), "IN TRANSIT", 11, "accent")
		_field(o + Vector2(91, 64), 40, 42)
		_text(o + Vector2(6, 74), "SHIPMENT", 10, "muted")
		_right(o + Vector2(130, 74), "02")
		_text(o + Vector2(6, 88), "CARGO", 10, "muted")
		_right(o + Vector2(130, 88), "02")
		_text(o + Vector2(6, 103), "PHASE TIME", 10, "muted")
		_right(o + Vector2(130, 103), "00:04", 11, "text_bright")

func _handler(o: Vector2) -> void:
	_housing(Rect2(o, Vector2(290, 94)), 22)
	_text(o + Vector2(9, 16), "HANDLER 01", 14, "text_bright")
	_right(o + Vector2(282, 16), "ACTIVE", 11, "muted")
	draw_line(o + Vector2(145, 23), o + Vector2(145, 66), _ink("border"))
	_field(o + Vector2(149, 20), 134, 45)
	_text(o + Vector2(8, 30), "OUTBOUND / ELECTRICAL")
	_text(o + Vector2(8, 44), "CARGO 02 / 20")
	_text(o + Vector2(8, 57), "CARRYING / 00:04", 10, "muted")
	_right(o + Vector2(282, 30), "HND 0.4/0.4 kW")
	_right(o + Vector2(282, 44), "DCK 0.1/0.1 kW")
	_right(o + Vector2(282, 57), "LOCAL / STANDBY", 10, "muted")
	draw_rect(Rect2(o + Vector2(8, 61), Vector2(132, 5)), _ink("border"), false)
	draw_rect(Rect2(o + Vector2(9, 62), Vector2(74, 3)), _ink("accent"))
	# Static control silhouettes, not wired to equipment; same in every study.
	for i in range(2):
		var rect := Rect2(o + Vector2(8 + i * 141, 69), Vector2(133, 22))
		draw_rect(rect, _ink("panel"))
		draw_rect(rect, _ink("border"), false)
		draw_string(P.technical_font(), rect.position + Vector2(0, 15), ["HANDLER OFF", "DOCK OFF"][i], HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 11, _ink("text_bright"))

func _activity() -> void:
	_housing(Rect2(0, 0, 936, 78), 20)
	_rule(Vector2.ZERO, 20, 0, 936)
	var headings := ["MATERIAL RECOVERY", "DISTRIBUTION", "FLEET OPERATIONS"]
	var labels := [["RAW HOPPER", "FINISHED STOCK", "PROCESS / DATA", "SCRAP CARRIED"], ["RCL → WAREHOUSE", "WAREHOUSE → MAT", "MAT → WAREHOUSE", "ORDINARY DEMAND"], ["AWAY (INSP / REP)", "DUE BACK (INSP / REP)", "KNOWN RETURN ETA", "DOCKED (INSP / REP)"]]
	var values := [["024", "018", "ACTIVE", "006"], ["IN TRANSIT", "RECEIVING", "—", "12"], ["01 / 02", "01 / 00", "00:24", "05 / 04"]]
	for col in range(3):
		var o := Vector2(col * 312, 0)
		if col > 0:
			draw_line(o, o + Vector2(0, 78), _ink("border"))
		_text(o + Vector2(10, 15), headings[col], 14, "text_bright")
		_field(o + Vector2(198, 23), 106, 52)
		for row in range(4):
			var y := 34 + row * 12
			_text(o + Vector2(10, y), labels[col][row], 12)
			var value: String = values[col][row]
			_right(o + Vector2(302, y), value, 12, "muted" if "—" in value else "text")

func _bus(o: Vector2, bus: String, compact: bool, limited: bool) -> void:
	# Production bus registers have a top rule, not a closed panel.
	_housing(Rect2(o, Vector2(195, 46 if compact else 108)), 18, true)
	_rule(o, 0, 0, 195)
	_text(o + Vector2(0, 14 if compact else 16), "BUS " + bus + "  [kW]", 13)
	var state_role := "warning" if limited else "accent"
	var gen := "40.0" if limited else "120.0"
	var spare := "0.0" if limited else "25.0"
	var delivered := "40.0/48.0" if limited else "95.0/95.0"
	var unserved := "8.0" if limited else "0.0"
	if compact:
		_text(o + Vector2(0, 28), "GEN " + gen + "  SPARE " + spare)
		_text(o + Vector2(0, 42), "D/R " + delivered + "  U " + unserved, 11, state_role)
		return
	var labels := ["GENERATED", "DEL / REQ", "LOCAL AC SPARE", "UNSERVED"]
	var readings := [gen, delivered, spare, unserved]
	var roles := ["text", state_role, "text", "warning" if limited else "muted"]
	var ys := [38, 59, 80, 100]
	for row in range(4):
		var y: int = ys[row]
		_field(o + Vector2(110, y - 14), 85, 17)
		_text(o + Vector2(0, y), labels[row], 11, "muted")
		_right(o + Vector2(195, y), readings[row], 13 if row == 1 else 14, roles[row])
