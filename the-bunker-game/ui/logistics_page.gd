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
const DEPOT_RECT := Rect2(65, 63, 190, 32)
const SUMMARY_RECTS := [Rect2(536, 62, 122, 54), Rect2(667, 62, 122, 54), Rect2(798, 62, 122, 54)]
const ACTIVITY_RECT := Rect2(40, 338, 880, 94)
const ACTIVITY_COLUMNS := [Rect2(40, 338, 280, 94), Rect2(320, 338, 320, 94), Rect2(640, 338, 280, 94)]
const UNKNOWN := "—"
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

func _right(at: Vector2, value: String, pixels: int = 14, role: String = "text") -> void:
	var width := _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	_caption(at - Vector2(width, 0), value, pixels, role)

func _frame(rect: Rect2, role: String = "border") -> void:
	draw_rect(rect, _color("panel"))
	draw_rect(rect, _color(role), false, 1.0)

# Offset a continuous centerline equally to either side. Use a miter at bends
# so the rails meet instead of drawing disconnected, one-sided segments.
static func offset_rail(points: PackedVector2Array, distance: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	for i in range(points.size()):
		var before := (points[i] - points[i - 1]).normalized().orthogonal() if i > 0 else (points[1] - points[0]).normalized().orthogonal()
		var after := (points[i + 1] - points[i]).normalized().orthogonal() if i < points.size() - 1 else before
		var miter := (before + after).normalized()
		var projection := miter.dot(after)
		result.append(points[i] + (miter * (distance / projection) if absf(projection) > 0.001 else after * distance))
	return result

static func arrow_points(points: PackedVector2Array) -> PackedVector2Array:
	var end := points[points.size() - 1]
	var direction := (end - points[points.size() - 2]).normalized()
	var tip := end - direction * 3.0
	var base := tip - direction * 9.0
	var wing := direction.orthogonal() * 5.0
	return PackedVector2Array([base + wing, tip, base - wing])

func _rail(points: PackedVector2Array, service: bool = false) -> void:
	# Static schematic: no moving cargo or drones without model evidence.
	var tint := _color("muted") if service else _color("border_bright")
	if service:
		for i in range(points.size() - 1):
			draw_dashed_line(points[i], points[i + 1], tint, 1.5, 5.0)
	else:
		draw_polyline(offset_rail(points, -2.0), tint, 1.0, true)
		draw_polyline(offset_rail(points, 2.0), tint, 1.0, true)
	draw_polyline(arrow_points(points), tint, 1.5, true)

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
	# Match the open electrical/communications workspace: title, thin rule,
	# and local instrument frames rather than an enclosing panel.
	_caption(Vector2(12, 27), "LOGISTICS" if instrument == "logistics" else str(FACILITIES.get(instrument, "")), 24, "text_bright")
	draw_line(Vector2(8, 41), Vector2(952, 41), _color("border"))
	if instrument != "logistics":
		_draw_detail()
		return
	# Depot directly above reclamation; compact supervision register at upper right.
	_frame(DEPOT_RECT)
	_draw_supervision()
	_center(Vector2(160, 83), "STRATEGIC DEPOT", 14, "muted")
	_rail(PackedVector2Array([Vector2(160, 95), Vector2(160, 137)]))
	_rail(PackedVector2Array([Vector2(255, 79), Vector2(480, 79), Vector2(480, 137)]))
	_rail(PackedVector2Array([Vector2(280, 207), Vector2(360, 207)]))
	_rail(PackedVector2Array([Vector2(600, 207), Vector2(680, 207)]))
	for i in range(ORDER.size()):
		var rect: Rect2 = FACILITY_RECTS[i]
		# Thin local equipment frame, with a caption rule like other instruments.
		draw_rect(rect, _color("border"), false, 1.0)
		_center(Vector2(rect.get_center().x, 158), FACILITIES[ORDER[i]], 16, "text_bright")
		draw_line(Vector2(rect.position.x + 8, 165), Vector2(rect.end.x - 8, 165), _color("border"))
		_art(i, Vector2(rect.get_center().x - 78, 171))
		_center(Vector2(rect.get_center().x, 269), "NO TELEMETRY", 14, "muted")
	_center(Vector2(320, 194), "STOCK", 12, "muted")
	_center(Vector2(640, 194), "SUPPLY", 12, "muted")
	# Separate station-facing paths terminate at the relevant register column.
	var boundary_y := ACTIVITY_RECT.position.y
	_rail(PackedVector2Array([Vector2(160, boundary_y), Vector2(160, 287)]))
	_rail(PackedVector2Array([Vector2(480, 287), Vector2(480, boundary_y)]))
	_rail(PackedVector2Array([Vector2(746, 287), Vector2(746, boundary_y)]), true)
	_rail(PackedVector2Array([Vector2(854, boundary_y), Vector2(854, 287)]), true)
	_caption(Vector2(173, 313), "RETURNS", 13, "muted")
	_caption(Vector2(493, 313), "DISPATCH", 13, "muted")
	_right(Vector2(735, 313), "OUT", 12, "muted")
	_caption(Vector2(864, 313), "RETURN", 12, "muted")
	_draw_station_activity()

func _draw_supervision() -> void:
	# Presentation-only fields. No invented counts or countdowns; populate
	# from owner readings once internal transport and servicing are implemented.
	var captions := ["INTERNAL MOVES", "SERVICE QUEUE", "NEXT INSPECTION"]
	for index in range(SUMMARY_RECTS.size()):
		var rect: Rect2 = SUMMARY_RECTS[index]
		_frame(rect)
		_center(Vector2(rect.get_center().x, rect.position.y + 16), captions[index], 12, "muted")
		draw_line(rect.position + Vector2(6, 22), Vector2(rect.end.x - 6, rect.position.y + 22), _color("border"))
		_center(Vector2(rect.get_center().x, rect.position.y + 43), UNKNOWN, 18, "muted")

func _activity_column(index: int, heading: String, labels: Array, values: Array) -> void:
	var rect: Rect2 = ACTIVITY_COLUMNS[index]
	_caption(rect.position + Vector2(10, 17), heading, 14, "text_bright")
	for row in range(labels.size()):
		var baseline := rect.position.y + 40 + row * 19
		_caption(Vector2(rect.position.x + 10, baseline), labels[row], 13, "text")
		_right(Vector2(rect.end.x - 10, baseline), values[row], 14, "muted")

func _draw_station_activity() -> void:
	# A station-boundary register, not a fourth selectable facility.
	_frame(ACTIVITY_RECT)
	draw_line(Vector2(40, 362), Vector2(920, 362), _color("border"))
	for index in range(1, ACTIVITY_COLUMNS.size()):
		var column: Rect2 = ACTIVITY_COLUMNS[index]
		draw_line(column.position, Vector2(column.position.x, column.end.y), _color("border"))
	_activity_column(0, "MATERIAL RETURNS", ["IN TRANSIT", "NEXT RECEIPT ETA"], [UNKNOWN, UNKNOWN])
	_activity_column(1, "SUPPLY DISPATCH", ["IN TRANSIT", "NEXT DELIVERY ETA"], [UNKNOWN, UNKNOWN])
	_activity_column(2, "SERVICE DRONES", ["AWAY (INSP / REP)", "RETURNING / DUE BACK", "NEXT RETURN ETA"], [UNKNOWN + " / " + UNKNOWN, UNKNOWN + " / " + UNKNOWN, UNKNOWN])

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
