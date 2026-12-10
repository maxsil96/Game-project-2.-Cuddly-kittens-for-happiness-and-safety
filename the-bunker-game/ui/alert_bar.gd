extends Control
## Persistent non-scrolling view of detached active alerts.
signal open_requested(key: String)
const Palettes = preload("res://ui/palettes.gd")
const Alerts = preload("res://simulation/station_alerts.gd")
const FONT_SIZE := 13
var palette_id := "amber"
var _items: Array[Dictionary] = []
var _hits: Array[Dictionary] = []
var _pressed_key := ""
var _pressed := false
var _hover_key := ""
var _hover := false
var hidden_count := 0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	clip_contents = true
	resized.connect(_reflow)
	mouse_exited.connect(func() -> void:
		_hover = false
		queue_redraw())

func apply_palette(id: String) -> void:
	palette_id = id
	_reflow()

func refresh(records: Array[Dictionary]) -> void:
	var items: Array[Dictionary] = []
	for record in records:
		items.append({"key": record.key, "severity": record.severity,
			"caption": record.caption, "observation": record.observation})
	if items == _items:
		return
	_items = items
	_reflow()

static func caption(record: Dictionary) -> String:
	return String(record.caption) + (" [STALE]" if record.observation == Alerts.Observation.STALE else "")

static func severity_name(value: int) -> String:
	match value:
		Alerts.Severity.WARNING: return "WARNING"
		Alerts.Severity.CAUTION: return "CAUTION"
	return "ADVISORY"

static func severity_color(palette: String, value: int) -> Color:
	match value:
		Alerts.Severity.WARNING: return Palettes.color(palette, "alert_warning")
		Alerts.Severity.CAUTION: return Palettes.color(palette, "alert_caution")
	return Palettes.color(palette, "alert_advisory")

func _reflow() -> void:
	if not is_inside_tree():
		return
	var font := get_theme_default_font()
	_hits.clear()
	hidden_count = _items.size()
	# Reserve sufficient space for the register link even when all items overflow.
	var link_width := maxf(120.0, font.get_string_size("ALERTS +%d >" % _items.size(), HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x + 20.0)
	var limit := maxf(0.0, size.x - link_width - 6.0)
	var x := 8.0
	for record in _items:
		var width := ceilf(font.get_string_size(caption(record), HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x) + 32.0
		if x + width > limit:
			break # Preserve the highest-priority prefix; do not skip a long warning.
		_hits.append({"key": record.key, "rect": Rect2(x, 15, width, 22), "record": record})
		x += width
		hidden_count -= 1
	_hits.append({"key": "", "rect": Rect2(limit + 6, 1, link_width, 36)})
	queue_redraw()

func _draw() -> void:
	var font := get_theme_default_font()
	var muted := Palettes.color(palette_id, "muted")
	var ink := Palettes.color(palette_id, "text_bright")
	var border := Palettes.color(palette_id, "border")
	draw_string(font, Vector2(8, 12), "ACTIVE ALERTS / %02d" % _items.size(), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, muted)
	if _items.is_empty():
		draw_string(font, Vector2(8, 30), "NO ACTIVE ALERTS", HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, muted)
	for hit in _hits:
		var rect: Rect2 = hit.rect
		if _hover and _hover_key == hit.key and (hit.key != "" or register_hover_native()):
			draw_rect(rect, Palettes.color(palette_id, "panel_alt"))
		if hit.key == "":
			var label := "ALERTS +%d >" % hidden_count if hidden_count > 0 else "ALERTS >"
			_draw_register(rect, label, font, ink, border)
			continue
		var record: Dictionary = hit.record
		var color := severity_color(palette_id, record.severity)
		var center := rect.position + Vector2(8, 11)
		match record.severity:
			Alerts.Severity.WARNING:
				draw_colored_polygon(PackedVector2Array([center + Vector2(0,-5), center + Vector2(-5,5), center + Vector2(5,5)]), color)
			Alerts.Severity.CAUTION:
				draw_rect(Rect2(center - Vector2(4,4), Vector2(8,8)), color)
			_:
				draw_arc(center, 4.5, 0, TAU, 16, color, 1.5, true)
		draw_string(font, rect.position + Vector2(19, 15), caption(record), HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, color)
		draw_line(Vector2(rect.end.x - 5, rect.position.y + 4), Vector2(rect.end.x - 5, rect.end.y - 4), border)

# Visual hooks; default appearance and input unchanged.
func register_hover_native() -> bool:
	return true

func _draw_register(rect: Rect2, label: String, font: Font, ink: Color, border: Color) -> void:
	draw_rect(rect.grow(-1), border, false)
	draw_string(font, Vector2(rect.position.x + 5, 25), label, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x - 10, FONT_SIZE, ink)

func _hit(point: Vector2) -> Dictionary:
	for hit in _hits:
		if hit.rect.has_point(point):
			return hit
	return {}

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var hit := _hit(event.position)
		_hover = not hit.is_empty()
		_hover_key = hit.get("key", "")
		queue_redraw()
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		var hit := _hit(event.position)
		if event.pressed:
			_pressed = not hit.is_empty()
			_pressed_key = hit.get("key", "")
		else:
			var activate: bool = _pressed and not hit.is_empty() and String(hit.get("key", "")) == _pressed_key
			_pressed = false
			if activate:
				open_requested.emit(hit.key)
