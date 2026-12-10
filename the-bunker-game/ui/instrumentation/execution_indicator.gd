extends Control
## Accepted COMP ACT / R2 housing. Static construction is retained separately
## from the nine changing bit cells; no station dependency or local clock.
const P = preload("res://ui/palettes.gd")
const SERIAL_LEGEND := "COMP ACT"
const SERIAL_BITS := "10000110010001110000100101000110000100111001000001101000010011000100000111010001100100001101001000001110001001100001000110010000"
const STEP_SECONDS := 0.35
const HEIGHT := 16.0
const CELL_COUNT := 9

var palette_id := "phosphor"
var phase := 0
var large := false
var serial_text_width := 0.0
var _fitted_width := 0.0
var _cells: Control
var _mask := serial_mask(0)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	serial_text_width = ceilf(P.technical_font().get_string_size(SERIAL_LEGEND, HORIZONTAL_ALIGNMENT_LEFT, -1, 15 if large else 10).x)
	custom_minimum_size = Vector2(serial_housing_width(), HEIGHT * _magnification())
	_cells = Control.new()
	_cells.name = "SerialCells"
	_cells.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_cells)
	_cells.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cells.draw.connect(_draw_cells)
	resized.connect(_redraw_geometry)

func _magnification() -> float:
	return 1.5 if large else 1.0

func serial_divider_x() -> float:
	return 8.0 * _magnification() + serial_text_width

func serial_housing_width() -> float:
	return _fitted_width if _fitted_width > 0.0 else serial_divider_x() + (11.0 + CELL_COUNT * 9.0) * _magnification()

# Layout changes only: preserve the legend and margins, adjust bit pitch.
func fit_width(width: float) -> void:
	if width < serial_divider_x() + (11.0 + CELL_COUNT * 3.0) * _magnification() or is_equal_approx(width, _fitted_width):
		return
	_fitted_width = width
	custom_minimum_size.x = width
	_redraw_geometry()

func _track_width() -> float:
	return serial_housing_width() - serial_divider_x() - 6.0 * _magnification()

# Bit i is the ith visible cell from the left. Phase shifts right.
static func serial_mask(value: int) -> int:
	var mask := 0
	for i in range(CELL_COUNT):
		if SERIAL_BITS.unicode_at(posmod(i - value, SERIAL_BITS.length())) == 49:
			mask |= 1 << i
	return mask

func set_phase(value: int) -> void:
	phase = posmod(value, SERIAL_BITS.length())
	var mask := serial_mask(phase)
	if mask == _mask:
		return
	_mask = mask
	if is_instance_valid(_cells):
		_cells.queue_redraw()

func set_palette(id: String) -> void:
	if palette_id != id:
		palette_id = id
		_redraw_geometry()

func _redraw_geometry() -> void:
	queue_redraw()
	if is_instance_valid(_cells):
		_cells.queue_redraw()

func _draw() -> void:
	# The exact selected B housing from the workshop, with measured legend.
	var magnification := _magnification()
	var top := (size.y - HEIGHT * magnification) * 0.5
	var fs := 15 if large else 10
	var font := P.technical_font()
	var baseline := (size.y - font.get_height(fs)) * 0.5 + font.get_ascent(fs)
	var housing_width := serial_housing_width()
	var divider := serial_divider_x()
	var track_x := divider + 3.0 * magnification
	var panel := P.color(palette_id, "panel")
	var edge := P.color(palette_id, "border")
	draw_rect(Rect2(Vector2(0.5, top + 0.5), Vector2(housing_width - 1.0, HEIGHT * magnification - 1.0)), panel)
	draw_rect(Rect2(Vector2(0.5, top + 0.5), Vector2(housing_width - 1.0, HEIGHT * magnification - 1.0)), edge, false)
	draw_rect(Rect2(Vector2(2, top + 2.0 * magnification), Vector2(housing_width - 4.0, 12.0 * magnification)), P.color(palette_id, "background"))
	draw_line(Vector2(2, top + 14.0 * magnification), Vector2(housing_width - 2, top + 14.0 * magnification), P.color(palette_id, "border_bright"), 1.0)
	draw_string(font, Vector2(5.0 * magnification, baseline), SERIAL_LEGEND, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, P.color(palette_id, "text_bright"))
	draw_line(Vector2(divider, top + 3.0 * magnification), Vector2(divider, top + 13.0 * magnification), edge)
	draw_rect(Rect2(Vector2(track_x, top + 3.0 * magnification), Vector2(_track_width(), 10 * magnification)), panel)

func _draw_cells() -> void:
	var magnification := _magnification()
	var top := (size.y - HEIGHT * magnification) * 0.5
	var track_x := serial_divider_x() + 3.0 * magnification
	var accent := P.color(palette_id, "accent")
	var off := P.color(palette_id, "panel_alt")
	var pitch := (_track_width() - 5.0 * magnification) / CELL_COUNT
	for i in range(CELL_COUNT):
		var cell := Rect2(Vector2(track_x + 3.0 * magnification + i * pitch, top + 4 * magnification), Vector2(maxf(1.0, pitch - 2.0 * magnification), 8 * magnification))
		_cells.draw_rect(cell, accent if _mask & (1 << i) else off)
