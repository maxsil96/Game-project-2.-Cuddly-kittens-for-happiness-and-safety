extends Control
## Preliminary read-only logistics instrument. All geometry is conceptual.
## No facility telemetry, service simulation, or gameplay timers exist yet.
signal facility_requested(destination: String)
const Palettes = preload("res://ui/palettes.gd")
const FACILITIES := {
	"logistics_reclamation": "RECLAMATION CENTER",
	"logistics_warehouse": "WAREHOUSE",
	"logistics_service": "SERVICE CENTER"
}
const ORDER := ["logistics_reclamation", "logistics_warehouse", "logistics_service"]
const DESCRIPTIONS := {
	"logistics_reclamation": ["Receives returned material and strategic reserve feed.", "Processes usable stock for the warehouse."],
	"logistics_warehouse": ["Stores operational supplies and replacement assemblies.", "Dispatches to the service center and wider station."],
	"logistics_service": ["Coordinates shared inspection and physical maintenance.", "Houses, maintains and dispatches service units."]
}
const CANVAS := Vector2(960, 440)
const FACILITY_RECTS := [Rect2(40, 137, 240, 150), Rect2(360, 137, 240, 150), Rect2(680, 137, 240, 150)]
var palette_id: String
var instrument: String
var facility_buttons: Dictionary = {}
var _font: Font
var _scale := 1.0
var _offset := Vector2.ZERO

func _init(palette: String = "amber", destination: String = "logistics") -> void:
	palette_id = palette
	instrument = destination
	_font = Palettes.technical_font()
	custom_minimum_size = Vector2(0, 0)
	mouse_filter = Control.MOUSE_FILTER_PASS
	clip_contents = true

func _ready() -> void:
	if instrument == "logistics":
		for index in range(ORDER.size()):
			var destination: String = ORDER[index]
			var button := Button.new()
			button.name = destination
			button.tooltip_text = "OPEN " + FACILITIES[destination]
			button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			for style in ["normal", "hover", "pressed", "focus"]:
				var box := StyleBoxFlat.new()
				box.draw_center = false
				box.border_color = _color("accent")
				box.set_border_width_all(0 if style == "normal" else 2)
				button.add_theme_stylebox_override(style, box)
			button.pressed.connect(func() -> void: facility_requested.emit(destination))
			add_child(button)
			facility_buttons[destination] = button
	resized.connect(_layout)
	_layout()

func _layout() -> void:
	_scale = maxf(0.001, minf(size.x / CANVAS.x, size.y / CANVAS.y))
	_offset = (size - CANVAS * _scale) * 0.5
	for index in range(ORDER.size()):
		if facility_buttons.has(ORDER[index]):
			var button: Button = facility_buttons[ORDER[index]]
			var rect: Rect2 = FACILITY_RECTS[index]
			button.position = _offset + rect.position * _scale
			button.size = rect.size * _scale
	queue_redraw()

func _color(role: String) -> Color:
	return Palettes.color(palette_id, role)

func _caption(at: Vector2, value: String, pixels: int = 14, role: String = "text") -> void:
	draw_string(_font, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, _color(role))

func _center(at: Vector2, value: String, pixels: int = 14, role: String = "text") -> void:
	var width := _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	_caption(at - Vector2(width * 0.5, 0), value, pixels, role)

func _frame(rect: Rect2, role: String = "border") -> void:
	draw_rect(rect, _color("panel"))
	draw_rect(rect, _color(role), false, 1.0)

func _rail(points: PackedVector2Array, service: bool = false) -> void:
	# Static schematic: no moving cargo or drones without model evidence.
	var tint := _color("muted") if service else _color("border_bright")
	for i in range(points.size() - 1):
		var a := points[i]
		var b := points[i + 1]
		if service:
			draw_dashed_line(a, b, tint, 1.5, 5.0)
		else:
			draw_line(a, b, tint, 1.5)
			var normal := (b - a).normalized().orthogonal() * 3.0
			draw_line(a + normal, b + normal, tint, 1.0)
	var end := points[points.size() - 1]
	var direction := (end - points[points.size() - 2]).normalized()
	var wing := direction.orthogonal() * 5.0
	draw_polyline(PackedVector2Array([end - direction * 10.0 + wing, end, end - direction * 10.0 - wing]), tint, 1.5)

# Legend silhouettes identify future activity glyphs; they are not reported units.
func _cargo_symbol(at: Vector2) -> void:
	var ink := _color("muted")
	draw_line(at + Vector2(0, -8), at + Vector2(30, -8), ink, 2.0)
	draw_line(at + Vector2(15, -8), at + Vector2(15, -3), ink)
	draw_rect(Rect2(at + Vector2(5, -3), Vector2(20, 12)), ink, false)
	draw_line(at + Vector2(11, -3), at + Vector2(11, 9), ink)
	draw_line(at + Vector2(19, -3), at + Vector2(19, 9), ink)

func _service_symbol(at: Vector2) -> void:
	var ink := _color("muted")
	draw_line(at + Vector2(5, 0), at + Vector2(25, 0), ink, 2.0)
	draw_rect(Rect2(at + Vector2(11, -4), Vector2(8, 8)), ink, false)
	for x in [5, 25]:
		draw_circle(at + Vector2(x, 0), 4, ink, false, 1.0)

func _art(index: int, origin: Vector2) -> void:
	# Replace these simple placeholder drawings with facility SVGs when available.
	var ink := _color("text")
	var dim := _color("border_bright")
	var face := _color("panel_alt")
	var x := origin.x
	var y := origin.y
	if index == 0:
		# Processing chambers and a hopper.
		for i in range(3):
			var p := Vector2(x + 14 + i * 46, y + 20)
			draw_rect(Rect2(p, Vector2(35, 44)), face)
			draw_rect(Rect2(p, Vector2(35, 44)), ink, false)
			draw_line(p + Vector2(0, 10), p + Vector2(35, 10), dim)
			draw_line(p + Vector2(0, 34), p + Vector2(35, 34), dim)
		draw_polyline(PackedVector2Array([Vector2(x + 16, y + 12), Vector2(x + 140, y + 12), Vector2(x + 140, y + 20)]), ink, 2.0)
		draw_rect(Rect2(x + 54, y + 64, 46, 10), dim, false)
	elif index == 1:
		# Rack banks / storage cells.
		for row in range(3):
			for column in range(6):
				var r := Rect2(x + 9 + column * 23, y + 8 + row * 22, 19, 17)
				draw_rect(r, face)
				draw_rect(r, ink, false)
				draw_line(r.position + Vector2(3, 12), r.position + Vector2(16, 12), dim)
		draw_rect(Rect2(x + 5, y + 4, 146, 70), dim, false)
	else:
		# Docking / service bays.
		for i in range(3):
			var r := Rect2(x + 9 + i * 48, y + 10, 42, 60)
			draw_rect(r, face)
			draw_rect(r, ink, false)
			draw_rect(Rect2(r.position + Vector2(7, 11), Vector2(28, 33)), dim, false)
			draw_line(r.position + Vector2(6, 51), r.position + Vector2(36, 51), dim, 2.0)
		draw_line(Vector2(x + 5, y + 76), Vector2(x + 151, y + 76), ink)

func _draw() -> void:
	draw_set_transform(_offset, 0.0, Vector2(_scale, _scale))
	_frame(Rect2(1, 1, 958, 438))
	_caption(Vector2(17, 26), "// LOGISTICS / " + ("OVERVIEW" if instrument == "logistics" else str(FACILITIES.get(instrument, ""))), 19, "text_bright")
	_caption(Vector2(17, 47), "SCHEMATIC ONLY  /  LIVE TELEMETRY NOT IMPLEMENTED", 13, "muted")
	draw_line(Vector2(16, 55), Vector2(944, 55), _color("border"))
	if instrument != "logistics":
		_draw_detail()
		return
	# Minor depot above the three equal-prominence primary facilities.
	_frame(Rect2(284, 67, 232, 32))
	_center(Vector2(400, 87), "STRATEGIC DEPOT", 14, "muted")
	_rail(PackedVector2Array([Vector2(350, 99), Vector2(350, 116), Vector2(160, 116), Vector2(160, 137)]))
	_rail(PackedVector2Array([Vector2(450, 99), Vector2(450, 116), Vector2(480, 116), Vector2(480, 137)]))
	_rail(PackedVector2Array([Vector2(280, 207), Vector2(360, 207)]))
	_rail(PackedVector2Array([Vector2(600, 207), Vector2(680, 207)]))
	for i in range(ORDER.size()):
		var rect: Rect2 = FACILITY_RECTS[i]
		_frame(rect, "border_bright")
		_center(Vector2(rect.get_center().x, 158), FACILITIES[ORDER[i]], 16, "text_bright")
		_art(i, Vector2(rect.get_center().x - 78, 171))
		_center(Vector2(rect.get_center().x, 269), "NO TELEMETRY", 14, "muted")
	_center(Vector2(320, 194), "STOCK", 12, "muted")
	_center(Vector2(640, 194), "SUPPLY", 12, "muted")
	# Separate station boundary endpoints avoid a fictitious physical floorplan.
	_rail(PackedVector2Array([Vector2(160, 350), Vector2(160, 287)]))
	_rail(PackedVector2Array([Vector2(480, 287), Vector2(480, 350)]))
	_rail(PackedVector2Array([Vector2(746, 287), Vector2(746, 350)]), true)
	_rail(PackedVector2Array([Vector2(854, 350), Vector2(854, 287)]), true)
	_caption(Vector2(173, 312), "RETURNS", 13, "muted")
	_caption(Vector2(493, 312), "DISPATCH", 13, "muted")
	_caption(Vector2(690, 307), "OUT", 12, "muted")
	_caption(Vector2(690, 324), "—", 14, "text")
	_caption(Vector2(866, 307), "DUE BACK", 12, "muted")
	_caption(Vector2(866, 324), "—", 14, "text")
	_frame(Rect2(40, 350, 880, 42))
	_center(Vector2(480, 375), "WIDER STATION / MATERIAL & SERVICE BOUNDARY", 15, "text")
	_cargo_symbol(Vector2(20, 409))
	_caption(Vector2(58, 415), "CARGO RAIL", 13, "muted")
	_service_symbol(Vector2(280, 409))
	_caption(Vector2(318, 415), "SERVICE UNITS", 13, "muted")
	_caption(Vector2(612, 415), "SELECT FACILITY TO OPEN", 13, "accent")

func _draw_detail() -> void:
	var index := ORDER.find(instrument)
	if index < 0:
		return
	_frame(Rect2(22, 75, 270, 212), "border_bright")
	_center(Vector2(157, 101), FACILITIES[instrument], 17, "text_bright")
	_art(index, Vector2(79, 143))
	_center(Vector2(157, 260), "PLACEHOLDER GRAPHIC", 13, "muted")
	_frame(Rect2(310, 75, 628, 212))
	_caption(Vector2(328, 102), "// FACILITY ROLE", 15, "accent")
	var lines: Array = DESCRIPTIONS[instrument]
	for i in range(lines.size()):
		_caption(Vector2(328, 135 + i * 24), lines[i], 15, "text")
	_caption(Vector2(328, 220), "STATUS: NO TELEMETRY", 17, "muted")
	_caption(Vector2(328, 250), "OPERATIONAL CONTROLS NOT IMPLEMENTED", 14, "muted")
	_frame(Rect2(22, 308, 916, 93))
	_caption(Vector2(39, 338), "LIVE OPERATIONS", 15, "accent")
	_caption(Vector2(39, 370), "Readings and controls will be provided by the simulation owner.", 15, "muted")
	_caption(Vector2(22, 425), "BACK / LOGISTICS TO RETURN TO OVERVIEW", 13, "accent")
