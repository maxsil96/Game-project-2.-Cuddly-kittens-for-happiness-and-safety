extends Control
## Shared maintenance presentation. Instruments provide zone geometry and
## detached descriptions. This control never issues an equipment operation.
signal selection_changed(target: String)
signal destination_requested(destination: String, target: String)
const Style = preload("res://ui/maintenance_style.gd")
const Palettes = preload("res://ui/palettes.gd")
var palette_id := "amber"
var active := false
var selected_key := ""
var selected_target := ""
var _zones: Array[Dictionary] = []
var _canvas_size := Vector2(960, 450)
var _header_height := 38.0
var _hover := ""
var _pressed: Dictionary = {}
var _details: Dictionary = {}
var _dots: ImageTexture
var _popup: Control

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	_dots = _make_dot_tile()
	_popup = Control.new()
	_popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_popup)
	_popup.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_popup.draw.connect(_draw_popup)
	_popup.hide()
	resized.connect(_resized)
	mouse_exited.connect(_clear_pointer)
	hide()

# One small seamless texture: a solid node and a cross-shaped falloff
# fading before the midpoint between nodes. No animated effect or shader.
static func _make_dot_tile() -> ImageTexture:
	var image := Image.create_empty(24, 24, false, Image.FORMAT_RGBA8)
	image.fill(Color.TRANSPARENT)
	var falloff := [1.0, 0.74, 0.48, 0.38, 0.28, 0.22, 0.16, 0.12, 0.08, 0.055, 0.03]
	for i in range(24):
		var distance := absi(i - 11)
		if distance >= falloff.size():
			continue
		var alpha: float = falloff[distance]
		var pixel := Color(1.0, 1.0, 1.0, alpha)
		image.set_pixel(i, 11, pixel)
		image.set_pixel(11, i, pixel)
	return ImageTexture.create_from_image(image)

func configure_geometry(canvas_size: Vector2, header_height: float) -> void:
	_canvas_size = canvas_size
	_header_height = header_height
	queue_redraw()

func set_active(value: bool) -> void:
	if active == value:
		return
	cancel_press()
	active = value
	mouse_filter = Control.MOUSE_FILTER_STOP if active else Control.MOUSE_FILTER_IGNORE
	visible = active
	if not active:
		close_popup()
		_zones.clear()
	else:
		queue_redraw()

func set_zones(zones: Array[Dictionary]) -> void:
	if not active or zones == _zones:
		return
	_zones = zones
	cancel_press()
	if not selected_key.is_empty():
		var selected := _zone_by_key(selected_key)
		if selected.is_empty() or selected.target != selected_target:
			close_popup()
	queue_redraw()
	_popup.queue_redraw()

func set_details(value: Dictionary) -> void:
	if selected_target.is_empty():
		return
	if value.is_empty() or value.get("id", "") != selected_target:
		close_popup()
		return
	if value != _details:
		_details = value
		_popup.show()
		_popup.queue_redraw()

func close_popup() -> bool:
	if selected_key.is_empty():
		return false
	selected_key = ""
	selected_target = ""
	_details = {}
	cancel_press()
	_popup.hide()
	queue_redraw()
	selection_changed.emit("")
	return true

func cancel_press() -> void:
	_pressed = {}

func _clear_pointer() -> void:
	cancel_press()
	if not _hover.is_empty():
		_hover = ""
		queue_redraw()

func _resized() -> void:
	cancel_press()
	if active:
		queue_redraw()
		_popup.queue_redraw()

func _factor() -> float:
	return minf(size.x / _canvas_size.x, size.y / _canvas_size.y)

func _origin() -> Vector2:
	return (size - _canvas_size * _factor()) * 0.5

func _header_scale() -> float:
	return minf(1.0, size.x / _canvas_size.x)

func _zone_by_key(key: String) -> Dictionary:
	for zone in _zones:
		if zone.key == key:
			return zone
	return {}

func _zone_at(point: Vector2) -> Dictionary:
	var factor := _factor()
	if factor <= 0.0:
		return {}
	var virtual_point := (point - _origin()) / factor
	for zone in _zones:
		if zone.get("header_space", false):
			if zone.rect.has_point(point / _header_scale()):
				return zone
		elif zone.rect.has_point(virtual_point):
			return zone
	return {}

func _popup_rect() -> Rect2:
	if _details.is_empty():
		return Rect2()
	var width := minf(368.0, size.x - 16.0)
	var height: float = 234.0 + _details.rows.size() * 16.0
	var zone := _zone_by_key(selected_key)
	var target_x := size.x * 0.5
	if not zone.is_empty():
		var rect: Rect2 = zone.rect
		target_x = _origin().x + rect.get_center().x * _factor()
	var x := 8.0 if target_x > size.x * 0.5 else size.x - width - 8.0
	var y := maxf(_header_height * _header_scale() + 8.0, (size.y - height) * 0.5)
	return Rect2(x, y, width, height)

func _close_rect() -> Rect2:
	var rect := _popup_rect()
	return Rect2(rect.end.x - 34, rect.position.y + 3, 21, 20)

func _binding_at(point: Vector2) -> Dictionary:
	# The opaque window owns its entire rectangle, including disabled buttons.
	# Exposed schematic zones remain selectable while the window is open.
	var popup_open := not selected_key.is_empty()
	if popup_open:
		if _close_rect().has_point(point):
			return {"kind": "dismiss", "source": selected_key, "control": "close"}
		if _popup_rect().has_point(point):
			return {"kind": "popup", "source": selected_key}
	var zone := _zone_at(point)
	if zone.is_empty():
		return {"kind": "dismiss", "source": selected_key, "control": "background"} if popup_open else {}
	return {"kind": "zone", "key": zone.key, "target": zone.target,
		"destination": zone.get("destination", ""), "source": selected_key}

func _gui_input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventMouseMotion:
		var binding := _binding_at(event.position)
		var key: String = binding.get("key", "")
		if key != _hover:
			_hover = key
			queue_redraw()
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if binding.get("kind") in ["zone", "dismiss"] else Control.CURSOR_ARROW
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		var binding := _binding_at(event.position)
		if event.pressed:
			_pressed = binding
			return
		var execute := not binding.is_empty() and binding == _pressed
		cancel_press()
		if not execute:
			return
		if binding.kind == "dismiss":
			close_popup()
		elif binding.kind == "zone":
			if not String(binding.destination).is_empty():
				# Explicit maintenance navigation is safe; no underlying
				# operational control is ever invoked by this overlay.
				close_popup()
				destination_requested.emit(binding.destination, binding.target)
				return
			if selected_key == binding.key and selected_target == binding.target:
				return
			selected_key = binding.key
			selected_target = binding.target
			# Never display the previous target's observations while rebinding.
			_details = {}
			_popup.hide()
			_hover = ""
			queue_redraw()
			selection_changed.emit(selected_target)

func _draw() -> void:
	if not active or size.x <= 0.0 or size.y <= 0.0:
		return
	var accent := Palettes.color(palette_id, "border_bright")
	var ink := Palettes.color(palette_id, "text_bright")
	var dots_color := accent
	dots_color.a = 0.41
	var header := _header_height * _header_scale()
	if size.y > header:
		draw_texture_rect(_dots, Rect2(1, header, size.x - 2, size.y - header - 1), true, dots_color)
	var font := get_theme_default_font()
	draw_set_transform(_origin(), 0.0, Vector2.ONE * _factor())
	for zone in _zones:
		if zone.get("navigation_only", false):
			continue
		var rect: Rect2 = zone.rect.grow(-1.0)
		var hot: bool = zone.key == _hover or zone.key == selected_key
		draw_rect(rect, ink if hot else accent, false, 1.6 if hot else 0.8)
		if not String(zone.get("destination", "")).is_empty():
			draw_string(font, rect.position + Vector2(3, 11), ">", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, ink)
	draw_set_transform(Vector2.ZERO)

func _right_text(canvas: Control, font: Font, right: float, y: float, value: String, ink: Color, font_size: int = 12) -> void:
	var width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	canvas.draw_string(font, Vector2(right - width, y), value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)

func _draw_popup() -> void:
	if not active or _details.is_empty():
		return
	var canvas := _popup
	var rect := _popup_rect()
	var font := get_theme_default_font()
	var ink := Palettes.color(palette_id, "text_bright")
	var muted := Palettes.color(palette_id, "muted")
	var border := Palettes.color(palette_id, "border_bright")
	var x := rect.position.x + 12.0
	var right := rect.end.x - 12.0
	var y := rect.position.y
	canvas.draw_rect(rect, Palettes.color(palette_id, "panel"))
	canvas.draw_rect(Rect2(rect.position, Vector2(rect.size.x, 26)), Palettes.color(palette_id, "panel_alt"))
	Style.striped_cap(canvas, Rect2(rect.position + Vector2(1, 1), Vector2(8, 24)), palette_id, true, Style.CapEdge.RIGHT)
	Style.striped_cap(canvas, Rect2(rect.end.x - 9, y + 1, 8, 24), palette_id, true, Style.CapEdge.LEFT)
	canvas.draw_rect(rect, border, false)
	canvas.draw_string(font, Vector2(x, y + 17), "DETAILS / " + _details.id, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 52, 12, ink)
	var close := _close_rect()
	Style.recessed(canvas, close, palette_id, true, false)
	canvas.draw_string(font, close.position + Vector2(0, 14), "X", HORIZONTAL_ALIGNMENT_CENTER, close.size.x, 12, ink)
	canvas.draw_string(font, Vector2(x, y + 45), _details.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, ink)
	canvas.draw_string(font, Vector2(x, y + 64), "OPERATIONAL MONITORING", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, muted)
	y += 82
	for row in _details.rows:
		canvas.draw_string(font, Vector2(x, y), row[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, muted)
		_right_text(canvas, font, right, y, row[1], ink)
		y += 16
	canvas.draw_string(font, Vector2(x, y), "PHYSICAL CONDITION", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, muted)
	_right_text(canvas, font, right, y, _details.condition, ink)
	y += 10
	canvas.draw_line(Vector2(x, y), Vector2(right, y), border)
	y += 16
	canvas.draw_string(font, Vector2(x, y), "PHYSICAL INSPECTION", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, muted)
	y += 17
	canvas.draw_string(font, Vector2(x, y), "LAST REPORT / NEXT DUE", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, muted)
	y += 16
	canvas.draw_string(font, Vector2(x, y), _details.inspection, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ink)
	y += 10
	canvas.draw_line(Vector2(x, y), Vector2(right, y), border)
	y += 16
	canvas.draw_string(font, Vector2(x, y), "SERVICING / " + _details.servicing, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, muted)
	y += 9
	var button_width := (right - x - 6.0) * 0.5
	for i in range(2):
		var button := Rect2(x + i * (button_width + 6.0), y, button_width, 29)
		Style.action_button(canvas, button, palette_id, false, false)
		canvas.draw_string(font, button.position + Vector2(2, 18), ["REQUEST INSPECTION", "REQUEST REPAIR"][i], HORIZONTAL_ALIGNMENT_CENTER, button.size.x - 4, 11, muted)
