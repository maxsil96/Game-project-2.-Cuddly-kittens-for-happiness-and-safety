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

# Seven-segment masks: top, upper right, lower right, bottom,
# lower left, upper left, middle. No font or texture dependency.
const DIGIT_MASKS := [63, 6, 91, 79, 102, 109, 125, 7, 127, 111]

func _housing(rect: Rect2, open_reference: bool = false) -> void:
	if open_reference:
		return
	draw_rect(rect, _ink("panel"))
	draw_rect(rect, _ink("border"), false)

func _label(at: Vector2, value: String, pixels: int = 11, role: String = "text") -> void:
	_text(at, value, pixels, "muted" if variant != 0 and role == "text" else role)

func _numeric_char(ch: String) -> bool:
	return ch.length() == 1 and ch.unicode_at(0) >= 48 and ch.unicode_at(0) <= 57

func _segment_char(ch: String) -> bool:
	return _numeric_char(ch) or ch in [".", ":", "/", "+", "-"]

func _segment_width(ch: String, pixels: int) -> float:
	if ch == "." or ch == ":":
		return maxf(2.0, roundf(pixels * 0.25))
	return maxf(5.0, roundf(pixels * 0.64))

func _glyph(at: Vector2, ch: String, pixels: int, ink: Color) -> void:
	var pitch := _segment_width(ch, pixels)
	var h := maxf(7.0, float(pixels - 1))
	var w := pitch - 1.0
	var t := 1.0 if pixels < 14 else 2.0
	var p := at - Vector2(0, h)
	if _numeric_char(ch):
		var mid := floorf(h * 0.5)
		var upper := maxf(1.0, mid - t)
		var lower := maxf(1.0, h - mid - t)
		var bars: Array[Rect2] = [
			Rect2(t, 0, maxf(1.0, w - 2 * t), t),
			Rect2(w - t, t, t, upper),
			Rect2(w - t, mid, t, lower),
			Rect2(t, h - t, maxf(1.0, w - 2 * t), t),
			Rect2(0, mid, t, lower),
			Rect2(0, t, t, upper),
			Rect2(t, mid - floorf(t * 0.5), maxf(1.0, w - 2 * t), t)]
		var mask: int = DIGIT_MASKS[int(ch)]
		for k in range(7):
			if mask & (1 << k):
				var bar: Rect2 = bars[k]
				draw_rect(Rect2(p + bar.position, bar.size), ink)
	elif ch == ".":
		draw_rect(Rect2(at - Vector2(0, t), Vector2(t, t)), ink)
	elif ch == ":":
		for y in [0.3, 0.7]:
			draw_rect(Rect2(p + Vector2(0, floorf(h * y)), Vector2(t, t)), ink)
	elif ch == "/":
		draw_line(p + Vector2(w - 1, 1), p + Vector2(0, h - 1), ink, 1.0)
	else:
		draw_rect(Rect2(p + Vector2(0, floorf(h * 0.5)), Vector2(w, t)), ink)
		if ch == "+":
			draw_rect(Rect2(p + Vector2(floorf(w * 0.5), floorf(h * 0.5) - 2), Vector2(t, 5)), ink)

# Each run is measured with the same renderer used to paint it. Only numeric
# telemetry is segmented; letters, identifiers, units and unknowns stay text.
func _runs(value: String, pixels: int, role: String, static_capacity: bool) -> Array:
	var result: Array = []
	# Only explicitly authored fixed capacity denominators are static.
	# Delivered/demand and other observed pairs are both live telemetry.
	var unit_start := value.find(" kW")
	var split := value.find("/") if static_capacity else -1
	var value_role := "text_bright" if role == "text" else role
	for index in range(value.length()):
		var ch := value.substr(index, 1)
		var suffix := (split >= 0 and index >= split) or (unit_start >= 0 and index >= unit_start)
		var is_glyph := _segment_char(ch) and not suffix
		var fs := pixels
		var ink_role := value_role
		if suffix:
			fs = maxi(9, pixels - 1)
			if role in ["text", "text_bright", "muted"]:
				ink_role = "muted"
		if not is_glyph and not _segment_char(ch) and ch != " " and (unit_start < 0 or index < unit_start):
			ink_role = "muted" if role in ["text", "text_bright"] else role
		# Coalesce ordinary text runs for normal font spacing.
		if not is_glyph and not result.is_empty():
			var last: Dictionary = result.back()
			if not last.segment and last.pixels == fs and last.role == ink_role:
				last.text += ch
				continue
		result.append({"text": ch, "pixels": fs, "role": ink_role, "segment": is_glyph})
	return result

func _run_width(run: Dictionary) -> float:
	if run.segment:
		return _segment_width(run.text, run.pixels)
	return P.technical_font().get_string_size(run.text, HORIZONTAL_ALIGNMENT_LEFT, -1, run.pixels).x

func _reading(at: Vector2, value: String, pixels: int = 11, role: String = "text", width: float = 100.0, right: bool = true, static_capacity: bool = false) -> void:
	if variant == 0:
		if right:
			_right(at, value, pixels, role)
		else:
			_text(at, value, pixels, role)
		return
	# Preserve unknown readings as readable text, never an apparent zero.
	if "—" in value:
		if right:
			_right(at, value, pixels, "muted")
		else:
			_text(at, value, pixels, "muted")
		return
	var fs := pixels
	var runs := _runs(value, fs, role, static_capacity)
	var measured := 0.0
	while true:
		measured = 0.0
		for run in runs:
			measured += _run_width(run)
		if measured <= width or fs <= 9:
			break
		fs -= 1
		runs = _runs(value, fs, role, static_capacity)
	# If exceptionally tight, keep the full content and use a local x scale.
	var fit := minf(1.0, width / maxf(1.0, measured))
	var origin := at - Vector2(measured * fit if right else 0.0, 0.0)
	draw_set_transform(origin, 0.0, Vector2(fit, 1.0))
	var x := 0.0
	for run in runs:
		var ink := _ink(run.role)
		if run.segment:
			_glyph(Vector2(x, 0), run.text, run.pixels, ink)
		else:
			draw_string(P.technical_font(), Vector2(x, 0), run.text, HORIZONTAL_ALIGNMENT_LEFT, -1, run.pixels, ink)
		x += _run_width(run)
	draw_set_transform(Vector2.ZERO)

func _status(at: Vector2, value: String, pixels: int = 10, role: String = "muted", width: float = 100.0, right: bool = false) -> void:
	if variant == 0:
		if right:
			_right(at, value, pixels, role)
		else:
			_text(at, value, pixels, role)
		return
	# B: approved bracket + marker. C: brackets only. D: marker only.
	var legend := value if variant == 3 else "[" + value + "]"
	var marker_width := 0.0 if variant == 2 else 8.0
	var fs := pixels
	var length := P.technical_font().get_string_size(legend, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	while length + marker_width > width and fs > 9:
		fs -= 1
		length = P.technical_font().get_string_size(legend, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var fit := minf(1.0, width / maxf(1.0, length + marker_width))
	var origin := at - Vector2((length + marker_width) * fit if right else 0.0, 0)
	draw_set_transform(origin, 0.0, Vector2(fit, 1.0))
	if marker_width > 0.0:
		draw_rect(Rect2(0, -6, 4, 5), _ink(role))
	draw_string(P.technical_font(), Vector2(marker_width, 0), legend, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, _ink(role))
	draw_set_transform(Vector2.ZERO)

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
	_housing(Rect2(o, Vector2(332, 94)))
	_text(o + Vector2(8, 16), "INVENTORY", 13, "text_bright")
	var ends := [165, 214, 264, 323]
	var widths := [77, 42, 42, 48]
	var headings := ["STORED", "IN", "OUT", "EMR"]
	for col in range(4):
		_right(o + Vector2(ends[col], 16), headings[col], 10, "muted")
	_rule(o, 21, 8, 324)
	_rule(o, 78, 8, 324)
	var categories := ["ELECTRICAL", "ELECTRONIC", "MECHANICAL", "STRUCTURAL"]
	var rows := [["080 / 100", "04", "02", "00"], ["072 / 100", "00", "03", "02"], ["091 / 100", "00", "00", "00"], ["064 / 100", "08", "05", "01"]]
	for row in range(4):
		var y := 33 + row * 14
		_label(o + Vector2(9, y), categories[row])
		for col in range(4):
			var value: String = rows[row][col]
			var role := "text_bright" if col == 0 or (col == 2 and value != "00") else "muted"
			if col == 1 and value != "00":
				role = "accent"
			elif col == 3 and value != "00":
				role = "warning"
			_reading(o + Vector2(ends[col], y), value, 11, role, widths[col], true, col == 0)
	_text(o + Vector2(9, 89), "TOTAL", 10, "muted")
	var totals := ["307 / 400", "12", "10", "3"]
	for col in range(4):
		_reading(o + Vector2(ends[col], 89), totals[col], 11, "text_bright" if col == 0 else "muted", widths[col], true, col == 0)

func _transfer(o: Vector2, inbound: bool) -> void:
	_housing(Rect2(o, Vector2(136, 113)))
	_text(o + Vector2(6, 14), "INBOUND" if inbound else "OUTBOUND", 12, "text_bright")
	_rule(o, 19, 5, 131)
	if inbound:
		_rule(o, 65, 5, 131)
		_text(o + Vector2(6, 30), "RECLAMATION", 10, "muted")
		_reading(o + Vector2(130, 30), "08", 11, "text_bright", 22)
		_text(o + Vector2(6, 42), "STRUCTURAL")
		_status(o + Vector2(6, 54), "IN TRANSIT", 10, "accent", 81)
		_reading(o + Vector2(130, 54), "00:08", 10, "text_bright", 38)
		_text(o + Vector2(6, 77), "MAT-01 RETURN", 10, "muted")
		_status(o + Vector2(6, 101), "IDLE", 10, "muted")
	else:
		_text(o + Vector2(6, 30), "TO MAT-01", 10, "muted")
		_text(o + Vector2(6, 45), "ELECTRICAL")
		_status(o + Vector2(6, 60), "IN TRANSIT", 11, "accent", 124)
		_text(o + Vector2(6, 74), "SHIPMENT", 10, "muted")
		_reading(o + Vector2(130, 74), "02", 11, "text", 38)
		_text(o + Vector2(6, 88), "CARGO", 10, "muted")
		_reading(o + Vector2(130, 88), "02", 11, "text", 38)
		_text(o + Vector2(6, 103), "PHASE TIME", 10, "muted")
		_reading(o + Vector2(130, 103), "00:04", 11, "text_bright", 42)

func _handler(o: Vector2) -> void:
	_housing(Rect2(o, Vector2(290, 94)))
	_text(o + Vector2(9, 16), "HANDLER 01", 14, "text_bright")
	_status(o + Vector2(282, 16), "ACTIVE", 11, "muted" if variant == 0 else "accent", 124, true)
	draw_line(o + Vector2(145, 23), o + Vector2(145, 66), _ink("border"))
	_text(o + Vector2(8, 30), "OUTBOUND / ELECTRICAL")
	if variant == 0:
		_text(o + Vector2(8, 44), "CARGO 02 / 20")
		_text(o + Vector2(8, 57), "CARRYING / 00:04", 10, "muted")
	else:
		_label(o + Vector2(8, 44), "CARGO")
		_reading(o + Vector2(140, 44), "02 / 20", 11, "text", 75, true, true)
		_status(o + Vector2(8, 57), "CARRYING", 10, "muted", 87)
		_reading(o + Vector2(140, 57), "00:04", 10, "text_bright", 38)
	_reading(o + Vector2(282, 30), "HND 0.4/0.4 kW", 11, "text", 133)
	_reading(o + Vector2(282, 44), "DCK 0.1/0.1 kW", 11, "text", 133)
	_status(o + Vector2(282, 57), "LOCAL / STANDBY", 10, "muted", 133, true)
	draw_rect(Rect2(o + Vector2(8, 61), Vector2(132, 5)), _ink("border"), false)
	draw_rect(Rect2(o + Vector2(9, 62), Vector2(74, 3)), _ink("accent"))
	# Static control silhouettes, not wired to equipment; same in every study.
	for i in range(2):
		var rect := Rect2(o + Vector2(8 + i * 141, 69), Vector2(133, 22))
		draw_rect(rect, _ink("panel"))
		draw_rect(rect, _ink("border"), false)
		draw_string(P.technical_font(), rect.position + Vector2(0, 15), ["HANDLER OFF", "DOCK OFF"][i], HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 11, _ink("text_bright"))

func _activity() -> void:
	_housing(Rect2(0, 0, 936, 78))
	_rule(Vector2.ZERO, 20, 0, 936)
	var headings := ["MATERIAL RECOVERY", "DISTRIBUTION", "FLEET OPERATIONS"]
	var labels := [["RAW HOPPER", "FINISHED STOCK", "PROCESS / DATA", "SCRAP CARRIED"], ["RCL → WAREHOUSE", "WAREHOUSE → MAT", "MAT → WAREHOUSE", "ORDINARY DEMAND"], ["AWAY (INSP / REP)", "DUE BACK (INSP / REP)", "KNOWN RETURN ETA", "DOCKED (INSP / REP)"]]
	var values := [["024", "018", "ACTIVE", "006"], ["IN TRANSIT", "RECEIVING", "—", "12"], ["01 / 02", "01 / 00", "00:24", "05 / 04"]]
	for col in range(3):
		var o := Vector2(col * 312, 0)
		if col > 0:
			draw_line(o, o + Vector2(0, 78), _ink("border"))
		_text(o + Vector2(10, 15), headings[col], 14, "text_bright")
		for row in range(4):
			var y := 34 + row * 12
			_label(o + Vector2(10, y), labels[col][row], 12)
			var value: String = values[col][row]
			if value in ["ACTIVE", "IN TRANSIT", "RECEIVING"]:
				_status(o + Vector2(302, y), value, 12, "text" if variant == 0 else "accent", 122, true)
			else:
				_reading(o + Vector2(302, y), value, 12, "muted" if "—" in value else "text", 122)

func _bus(o: Vector2, bus: String, compact: bool, limited: bool) -> void:
	# Production bus registers have a top rule, not a closed panel.
	_housing(Rect2(o, Vector2(195, 46 if compact else 108)), true)
	_rule(o, 0, 0, 195)
	_text(o + Vector2(0, 14 if compact else 16), "BUS " + bus + "  [kW]", 13)
	var state_role := "warning" if limited else "accent"
	var gen := "40.0" if limited else "120.0"
	var spare := "0.0" if limited else "25.0"
	var delivered := "40.0/48.0" if limited else "95.0/95.0"
	var unserved := "8.0" if limited else "0.0"
	if compact:
		_reading(o + Vector2(0, 28), "GEN " + gen + "  SPARE " + spare, 11, "text", 195, false)
		_reading(o + Vector2(0, 42), "D/R " + delivered + "  U " + unserved, 11, state_role, 195, false)
		return
	var labels := ["GENERATED", "DEL / REQ", "LOCAL AC SPARE", "UNSERVED"]
	var readings := [gen, delivered, spare, unserved]
	var roles := ["text", state_role, "text", "warning" if limited else "muted"]
	var ys := [38, 59, 80, 100]
	for row in range(4):
		var y: int = ys[row]
		_text(o + Vector2(0, y), labels[row], 11, "muted")
		_reading(o + Vector2(195, y), readings[row], 13 if row == 1 else 14, roles[row], 90)
