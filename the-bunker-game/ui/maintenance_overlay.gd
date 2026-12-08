extends Control
## Shared maintenance presentation. Instruments provide zone geometry and
## detached descriptions. This control never issues an equipment operation.
signal selection_changed(target: String)
signal destination_requested(destination: String, target: String)
signal service_requested(kind: String, target: String)
const SERVICE_KINDS := ["INSPECT", "REPAIR"]
const Style = preload("res://ui/maintenance_style.gd")
const Palettes = preload("res://ui/palettes.gd")
var palette_id := "amber"
var active := false
var selected_key := ""
var selected_target := ""
var _zones: Array[Dictionary] = []
var _canvas_size := Vector2(960, 450)
var _header_height := 38.0
var _body_factor := -1.0
var _body_origin := Vector2.ZERO
var _hover := ""
var _popup_hover := ""
var _pointer_inside := false
var _pointer_position := Vector2.ZERO
var _pressed: Dictionary = {}
var _details: Dictionary = {}
var _service_feedback: Dictionary = {}
var _dots: ImageTexture
var _popup: Control
# Only the two current header caps are retained; rectangle changes replace
# their geometry. Palette and telemetry changes do not affect clipping.
var _cap_geometry_rect := Rect2()
var _left_cap_bands: Array[PackedVector2Array] = []
var _right_cap_bands: Array[PackedVector2Array] = []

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

# Instruments with independently anchored chrome may supply their actual
# body transform; legacy centered instruments retain their default mapping.
func configure_body_transform(origin: Vector2, factor: float) -> void:
	if _body_origin == origin and _body_factor == factor:
		return
	_body_origin = origin
	_body_factor = factor
	cancel_press()
	queue_redraw()
	if is_instance_valid(_popup):
		_popup.queue_redraw()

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
		# Do not cancel a held request just because the clock/readings change.
		# Any change to action authorization or geometry invalidates the press.
		var old_rect := _popup_rect()
		var old_actions: Dictionary = _details.get("actions", {})
		_details = value
		if old_actions != _details.get("actions", {}) or old_rect != _popup_rect():
			cancel_press()
		_popup.show()
		if _pointer_inside:
			_update_pointer(_pointer_position)
		_popup.queue_redraw()

func close_popup() -> bool:
	if selected_key.is_empty():
		return false
	selected_key = ""
	selected_target = ""
	_details = {}
	_service_feedback = {}
	_popup_hover = ""
	cancel_press()
	_popup.hide()
	queue_redraw()
	selection_changed.emit("")
	return true

func cancel_press() -> void:
	var service_held: bool = _pressed.get("kind") == "service" or _pressed.get("control") == "close"
	_pressed = {}
	if service_held and is_instance_valid(_popup):
		_popup.queue_redraw()

func action_available(kind: String, target: String) -> bool:
	return active and is_visible_in_tree() and target == selected_target and not selected_key.is_empty() and _details.get("id") == target and bool(_details.get("actions", {}).get(kind, {}).get("available", false))

func show_service_result(target: String, result: Dictionary) -> void:
	if active and target == selected_target and _details.get("id") == target:
		_service_feedback = {"accepted": result.accepted, "message": result.message}
		_popup.queue_redraw()

func _clear_pointer() -> void:
	_pointer_inside = false
	cancel_press()
	if not _popup_hover.is_empty():
		_popup_hover = ""
		_popup.queue_redraw()
	if not _hover.is_empty():
		_hover = ""
		queue_redraw()

func _resized() -> void:
	cancel_press()
	_popup_hover = ""
	if active:
		queue_redraw()
		_popup.queue_redraw()

func _factor() -> float:
	return _body_factor if _body_factor >= 0.0 else minf(size.x / _canvas_size.x, size.y / _canvas_size.y)

func _origin() -> Vector2:
	return _body_origin if _body_factor >= 0.0 else (size - _canvas_size * _factor()) * 0.5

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
	# Explicit nested hit regions take precedence over their containing
	# assembly. Return the canonical zone, retaining a stable popup anchor.
	for zone in _zones:
		if zone.has("alternate_rect"):
			var alternate: Rect2 = zone.alternate_rect
			if alternate.has_point(virtual_point):
				return zone
	for zone in _zones:
		if zone.get("header_space", false):
			if zone.rect.has_point(point / _header_scale()):
				return zone
		elif zone.rect.has_point(virtual_point):
			return zone
	return {}

func _service_kinds() -> Array:
	return SERVICE_KINDS + ["EMERGENCY"] if _details.get("actions", {}).has("EMERGENCY") else SERVICE_KINDS

func _popup_rect() -> Rect2:
	if _details.is_empty():
		return Rect2()
	var width := minf(368.0, size.x - 16.0)
	var height: float = 302.0 + _details.rows.size() * 14.0 if _details.has("actions") else 234.0 + _details.rows.size() * 16.0
	if _details.get("actions", {}).has("EMERGENCY"):
		height += 14.0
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

# Service buttons share geometry with drawing. The compact live layout is
# fixed across timer updates; coordinates are workspace-local.
func _service_button_rect(index: int) -> Rect2:
	var rect := _popup_rect()
	var count := _service_kinds().size()
	var width := (rect.size.x - 24.0 - 6.0 * (count - 1)) / count
	return Rect2(rect.position.x + 12.0 + index * (width + 6.0),
		rect.position.y + 226.0 + _details.rows.size() * 14.0, width, 29.0)

func _binding_at(point: Vector2) -> Dictionary:
	# The opaque window owns its entire rectangle, including disabled buttons.
	# Exposed schematic zones remain selectable while the window is open.
	var popup_open := not selected_key.is_empty()
	if popup_open:
		if _close_rect().has_point(point):
			return {"kind": "dismiss", "source": selected_key, "control": "close"}
		if _popup_rect().has_point(point):
			if _details.has("actions"):
				for i in range(_service_kinds().size()):
					var kind: String = _service_kinds()[i]
					if _service_button_rect(i).has_point(point) and action_available(kind, selected_target):
						return {"kind": "service", "source": selected_key, "target": selected_target, "operation": kind}
			return {"kind": "popup", "source": selected_key}
	var zone := _zone_at(point)
	if zone.is_empty():
		return {"kind": "dismiss", "source": selected_key, "control": "background"} if popup_open else {}
	return {"kind": "zone", "key": zone.key, "target": zone.target,
		"destination": zone.get("destination", ""), "source": selected_key}

func _update_pointer(point: Vector2) -> void:
	var binding := _binding_at(point)
	var key: String = binding.get("key", "")
	if key != _hover:
		_hover = key
		queue_redraw()
	var popup_key := ""
	if binding.get("control") == "close":
		popup_key = "close"
	elif binding.get("kind") == "service":
		popup_key = binding.operation
	if popup_key != _popup_hover:
		_popup_hover = popup_key
		_popup.queue_redraw()
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if binding.get("kind") in ["zone", "dismiss", "service"] else Control.CURSOR_ARROW

func _gui_input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventMouseMotion:
		_pointer_inside = true
		_pointer_position = event.position
		_update_pointer(event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		_pointer_inside = true
		_pointer_position = event.position
		_update_pointer(event.position)
		var binding := _binding_at(event.position)
		if event.pressed:
			_pressed = binding
			if binding.get("kind") == "service" or binding.get("control") == "close":
				_popup.queue_redraw()
			return
		var execute := not binding.is_empty() and binding == _pressed
		cancel_press()
		if not execute:
			return
		if binding.kind == "dismiss":
			close_popup()
		elif binding.kind == "service":
			if action_available(binding.operation, binding.target):
				service_requested.emit(binding.operation, binding.target)
		elif binding.kind == "zone":
			if not String(binding.destination).is_empty():
				# Explicit maintenance navigation is safe; no underlying
				# operational control is ever invoked by this overlay.
				close_popup()
				destination_requested.emit(binding.destination, binding.target)
				return
			_select_zone(binding.key, binding.target)

# Explicit navigation to an installed maintenance zone, e.g. from alerts.
# Uses the same selection transaction as pointer input, never a command.
func open_target(target: String) -> bool:
	if not active:
		return false
	for zone in _zones:
		if zone.target == target and not zone.get("navigation_only", false) and String(zone.get("destination", "")).is_empty():
			_select_zone(zone.key, target)
			return selected_target == target and not _details.is_empty()
	return false

func _select_zone(key: String, target: String) -> void:
	if selected_key == key and selected_target == target:
		return
	cancel_press()
	selected_key = key
	selected_target = target
	# Never display the previous target's observations while rebinding.
	_details = {}
	_service_feedback = {}
	_popup_hover = ""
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
	# Draw nested regions after their surrounding assemblies.
	for zone in _zones:
		if zone.has("alternate_rect"):
			var rect: Rect2 = zone.alternate_rect
			var hot: bool = zone.key == _hover or zone.key == selected_key
			draw_rect(rect.grow(-1.0), ink if hot else accent, false, 1.6 if hot else 0.8)
	draw_set_transform(Vector2.ZERO)

func _right_text(canvas: Control, font: Font, right: float, y: float, value: String, ink: Color, font_size: int = 12) -> void:
	var width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	canvas.draw_string(font, Vector2(right - width, y), value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)

func _refresh_cap_geometry(rect: Rect2) -> void:
	if rect == _cap_geometry_rect and not _left_cap_bands.is_empty():
		return
	_cap_geometry_rect = rect
	_left_cap_bands = Style.striped_cap_polygons(Rect2(rect.position + Vector2(1, 1), Vector2(8, 24)))
	_right_cap_bands = Style.striped_cap_polygons(Rect2(rect.end.x - 9, rect.position.y + 1, 8, 24))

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
	_refresh_cap_geometry(Rect2(rect.position, Vector2(rect.size.x, 26)))
	Style.striped_cap(canvas, Rect2(rect.position + Vector2(1, 1), Vector2(8, 24)), palette_id, true, Style.CapEdge.RIGHT, _left_cap_bands)
	Style.striped_cap(canvas, Rect2(rect.end.x - 9, y + 1, 8, 24), palette_id, true, Style.CapEdge.LEFT, _right_cap_bands)
	canvas.draw_rect(rect, border, false)
	canvas.draw_string(font, Vector2(x, y + 17), "DETAILS / " + _details.id, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 52, 12, ink)
	var close := _close_rect()
	Style.recessed(canvas, close, palette_id, true, _pressed.get("control") == "close", _popup_hover == "close")
	canvas.draw_string(font, close.position + Vector2(0, 14), "X", HORIZONTAL_ALIGNMENT_CENTER, close.size.x, 12, ink)
	canvas.draw_string(font, Vector2(x, y + 45), _details.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, ink)
	canvas.draw_string(font, Vector2(x, y + 64), "OPERATIONAL MONITORING", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, muted)
	if _details.has("actions"):
		_draw_service_body(canvas, rect, font, ink, muted, border)
		return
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

# Keep unsupported equipment on the original lightweight popup layout.
# Supported servicing uses a compact fixed-row body with explicit receipt,
# reporting and authorization information; no independent countdowns.
func _draw_service_body(canvas: Control, rect: Rect2, font: Font, ink: Color, muted: Color, border: Color) -> void:
	var x := rect.position.x + 12.0
	var right := rect.end.x - 12.0
	var y := rect.position.y + 78.0
	var warning := Palettes.color(palette_id, "warning")
	for row in _details.rows:
		_service_row(canvas, font, x, right, y, row, muted, warning if row[1] == "MISMATCH" else ink)
		y += 14.0
	var condition: String = _details.condition
	_service_row(canvas, font, x, right, y, ["PHYSICAL CONDITION", condition], muted, warning if condition == "WELD REPORTED" else ink)
	y += 9.0
	canvas.draw_line(Vector2(x, y), Vector2(right, y), border)
	y += 15.0
	canvas.draw_string(font, Vector2(x, y), "PHYSICAL INSPECTION / " + ("LIVE" if _details.reporting.INSPECT else "REPORTING OFFLINE"), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, muted)
	y += 15.0
	for row in _details.inspection_rows:
		_service_row(canvas, font, x, right, y, row, muted, ink)
		y += 14.0
	canvas.draw_line(Vector2(x, y - 6), Vector2(right, y - 6), border)
	y += 8.0
	var service_heading := "SERVICING / EXTERNAL DRONES"
	if _details.has("repair_cost"):
		service_heading = "SERVICING / COST: " + String(_details.repair_cost)
	canvas.draw_string(font, Vector2(x, y), service_heading, HORIZONTAL_ALIGNMENT_LEFT, right - x, 11, muted)
	y += 15.0
	for row in _details.service_rows:
		_service_row(canvas, font, x, right, y, row, muted, ink)
		y += 14.0
	for i in range(_service_kinds().size()):
		var kind: String = _service_kinds()[i]
		var button := _service_button_rect(i)
		var enabled := action_available(kind, selected_target)
		var held: bool = _pressed.get("kind") == "service" and _pressed.get("operation") == kind
		Style.action_button(canvas, button, palette_id, enabled, held, enabled and _popup_hover == kind)
		var captions := ["INSPECT", "REPAIR", "EMERGENCY"] if _service_kinds().size() == 3 else ["REQUEST INSPECTION", "REQUEST REPAIR"]
		canvas.draw_string(font, button.position + Vector2(2, 18 + (1 if held else 0)), captions[i], HORIZONTAL_ALIGNMENT_CENTER, button.size.x - 4, 11, ink if enabled else muted)
		var reason: String = _details.actions[kind].reason
		var text := kind + " / " + ("READY" if enabled else reason)
		canvas.draw_string(font, Vector2(x, button.end.y + 12 + i * 14), text, HORIZONTAL_ALIGNMENT_LEFT, right - x, 11, muted)
	if not _service_feedback.is_empty():
		var feedback_y := _service_button_rect(0).end.y + 12.0 + _service_kinds().size() * 14.0
		canvas.draw_string(font, Vector2(x, feedback_y), "LAST CMD / " + String(_service_feedback.message), HORIZONTAL_ALIGNMENT_LEFT, right - x, 11, ink if _service_feedback.accepted else warning)

func _service_row(canvas: Control, font: Font, x: float, right: float, y: float, row: Array, muted: Color, ink: Color) -> void:
	# Leave room for long evidence timestamps and outcome strings without
	# letting left and right columns overlap.
	var value: String = row[1]
	var value_width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
	canvas.draw_string(font, Vector2(x, y), row[0], HORIZONTAL_ALIGNMENT_LEFT, maxf(0.0, right - x - value_width - 8.0), 11, muted)
	_right_text(canvas, font, right, y, value, ink, 11)
