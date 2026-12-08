extends Control
## Shared maintenance presentation. Instruments provide zone geometry and
## detached descriptions. This control never issues an equipment operation.
signal selection_changed(target: String)
signal destination_requested(destination: String, target: String)
signal service_requested(kind: String, target: String)
const SERVICE_KINDS := ["INSPECT", "REPAIR"]
const WINDOW_WIDTH := 400.0
const PANEL_HEIGHT := 130.0
const REGISTER_ROW_HEIGHT := 17.0
const REGISTER_MIN_ROWS := 3
const FOOTER_HEIGHT := 76.0
const COLLAPSED_FOOTER_HEIGHT := 24.0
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

func action_job_id(kind: String) -> int:
	return int(_details.get("actions", {}).get(kind, {}).get("job_id", 0))

func show_service_result(target: String, result: Dictionary, kind: String = "") -> void:
	if active and target == selected_target and _details.get("id") == target:
		_service_feedback = {"accepted": result.accepted, "message": result.message, "kind": kind}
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
	var result: Array = SERVICE_KINDS.duplicate()
	for kind in ["CANCEL", "EMERGENCY"]:
		if _details.get("actions", {}).has(kind):
			result.append(kind)
	return result

func _header_body_height() -> float:
	return 50.0 + 14.0 * maxf(2.0, ceilf(float(_details.get("header_rows", []).size()) / 2.0))

func _register_height() -> float:
	return 19.0 + REGISTER_ROW_HEIGHT * maxi(REGISTER_MIN_ROWS, _details.get("faults", []).size())

func _service_top(rect: Rect2) -> float:
	return rect.position.y + _header_body_height() + 6.0 + _register_height() + 6.0

func _service_panel_rect(index: int, rect: Rect2) -> Rect2:
	var width := (rect.size.x - 24.0 - 6.0) * 0.5
	return Rect2(rect.position.x + 12.0 + index * (width + 6.0), _service_top(rect), width, PANEL_HEIGHT)

func _popup_rect() -> Rect2:
	if _details.is_empty():
		return Rect2()
	var structured := _details.has("external_panels")
	var width := minf(WINDOW_WIDTH if structured else 368.0, size.x - 16.0)
	var height: float = 234.0 + _details.rows.size() * 16.0
	if structured:
		var footer := FOOTER_HEIGHT if not _details.get("integrated", {}).is_empty() else COLLAPSED_FOOTER_HEIGHT
		height = _header_body_height() + 6.0 + _register_height() + 6.0 + PANEL_HEIGHT + 6.0 + footer + 8.0
	elif _details.has("actions"):
		height = 302.0 + _details.rows.size() * 14.0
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
	if _details.has("external_panels"):
		var kind: String = _service_kinds()[index]
		var panel := _service_panel_rect(0 if kind == "INSPECT" else 1, rect)
		if kind in SERVICE_KINDS:
			return Rect2(panel.position + Vector2(5, 80), Vector2(panel.size.x - 10, 25))
		var half := (panel.size.x - 14.0) * 0.5
		return Rect2(panel.position + Vector2(5.0 + (half + 4.0 if kind == "EMERGENCY" else 0.0), 108), Vector2(half, 18))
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
						return {"kind": "service", "source": selected_key, "target": selected_target, "operation": kind, "job_id": action_job_id(kind)}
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
	if _details.has("external_panels"):
		_draw_structured_body(canvas, rect, font, ink, muted, border)
		return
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

# Shared detached presentation. Equipment-specific providers retain their
# original rows for read-only details and existing evidence consumers; all
# supported instruments use these independently sourced panels.
static func _short_stamp(epoch: int, second: int) -> String:
	if second < 0:
		return "NO RECORD"
	return Time.get_datetime_string_from_unix_time(epoch + second, true).replace("T", " ").substr(5, 14)

static func _due(now: int, due: int) -> String:
	if due < 0:
		return "UNCONFIRMED"
	return ("OVERDUE " if now > due else "DUE IN ") + "%ds" % absi(now - due)

static func _receipt(outcome: Dictionary, epoch: int) -> String:
	if outcome.is_empty():
		return "NO RECORD"
	return ("OK " if outcome.get("success", false) else "FAIL ") + _short_stamp(epoch, int(outcome.get("completed_at", -1)))

static func _motion_text(mission: Dictionary) -> Array:
	return [str(mission.kind) + " / " + str(mission.drone), ("ARRIVES IN " if mission.phase == "DISPATCH" else "WORK ENDS IN ") + "%ds" % int(mission.phase_remaining)]

static func _fault_row(name: String, status: String, cost: String, role: String) -> Dictionary:
	return {"name": name, "status": status, "cost": cost, "role": role}

static func _material_progress(phase: String, wait: String) -> String:
	if not wait.is_empty() or phase in ["QUEUED", "WAIT STOCK", "WAIT RECEIPT", "STAGED", "RETURN REQUIRED", "RETURN WAITING FOR MAT-01"]:
		return "waiting"
	if phase in ["DISPATCH PREPARATION", "IN TRANSIT", "REPAIR DISPATCHED", "DELIVERY DISPATCHED", "REPAIR IN PROGRESS", "EMERGENCY EXTRACTION"]:
		return "progress"
	return "unknown" if not phase.is_empty() else "fault"

static func structured_details(detail: Dictionary, service: Dictionary, equipment: Dictionary = {}, tooling: Dictionary = {}) -> Dictionary:
	if detail.is_empty() or service.is_empty() or not detail.has("actions"):
		return detail
	var epoch: int = service.epoch_unix
	var now: int = service.now
	var actions: Dictionary = detail.actions
	var header: Array = []
	for row in detail.rows:
		if row[0] != "COVERAGE":
			header.append(row)
	detail["header_rows"] = header
	var owner: String = service.get("integrated_owner", "")
	var local: Dictionary = service.get("local_inspection", {})
	var local_reported: bool = local.get("reporting", false)
	var coverage_known := service.has("local_coverage")
	var covered: bool = service.get("local_coverage", false)
	var local_phase: Dictionary = tooling.get("maintenance", local.get("maintenance", {})) if local_reported else {}
	var phase: String = local_phase.get("phase", "IDLE")
	var local_status := "UNCONFIRMED"
	if not owner.is_empty():
		if local_reported:
			local_status = "STANDBY" if covered else "UNAVAILABLE"
			if phase not in ["IDLE", ""]:
				local_status = phase
		elif tooling.has("delivered_kw") and float(tooling.delivered_kw) + 0.001 < float(tooling.get("requested_kw", 0.0)):
			local_status = "NO POWER"
		elif tooling.get("status") == "OFF":
			local_status = "OFF"
	var diag_status := local_status
	var repair_status := local_status
	if local_reported and covered:
		diag_status = "STANDBY"
		repair_status = "STANDBY"
		if phase in ["CHECK", "DIAGNOSE", "ROUTINE", "INSPECT"]:
			diag_status = "INSPECTING"
		elif phase not in ["IDLE", ""]:
			repair_status = phase
	var local_last: Dictionary = local.get("last", {})
	# Only acquisition timestamps exist for most current receipts; do not
	# label one as the time reporting last reached the station.
	if equipment.get("status") == "NO TELEMETRY" and not local_last.is_empty():
		header.append(["LAST LOCAL CHECK", _short_stamp(epoch, int(local_last.get("acquired_at", -1)))])
	if local_reported and not covered and phase == "RESTORE":
		diag_status = "UNAVAILABLE"
		repair_status = "RESTORING"
	var local_repair: Dictionary = local.get("repair", {})
	var assessment: Dictionary = service.get("assessment", {})
	if local_repair.is_empty() and assessment.get("repair_source") == "LOCAL":
		local_repair = assessment.get("repair", {})
	var local_due := _due(now, int(local.get("due_at", -1))) if local_reported and covered else "DUE UNCONFIRMED"
	var local_diag_detail := local_due
	var local_repair_detail := _receipt(local_repair, epoch)
	if diag_status == "INSPECTING":
		local_diag_detail = "%ds REMAINING" % int(local_phase.get("remaining", 0))
	if repair_status in ["REPAIR", "RESTORE", "RESTORING", "RETRIEVE"]:
		local_repair_detail = "%ds REMAINING" % int(local_phase.get("remaining", 0))
	detail["integrated"] = {} if owner.is_empty() else {"owner": owner, "diagnostics": [diag_status, "LAST " + _short_stamp(epoch, int(local_last.get("acquired_at", -1))), local_diag_detail], "repair": [repair_status, local_repair_detail], "reporting": local_reported}
	var external_last: Dictionary = service.get("external_last", {})
	var inspection: Dictionary = service.inspection
	var material: Dictionary = service.get("material_order", {})
	var job: Dictionary = service.get("repair_job", {})
	var material_phase: String = material.get("phase", "")
	var wait: String = service.get("material_wait", "")
	var investigation: Dictionary = service.get("investigation", {})
	var inspect_status := "STANDBY"
	var inspect_detail: String = external_last.get("finding", "NO REPORT RECEIVED")
	var repair_task := "STANDBY"
	var repair_detail := "NO ACTIVE WORK"
	if not service.reporting.get("INSPECT", false):
		inspect_status = "REPORTING OFFLINE"
	if not service.reporting.get("REPAIR", false):
		repair_task = "REPORTING OFFLINE"
	if not investigation.is_empty():
		inspect_status = "AUTO / " + String(investigation.phase)
		if not String(investigation.reason).is_empty():
			inspect_detail = investigation.reason
	if not material_phase.is_empty():
		repair_task = material_phase
		repair_detail = wait if not wait.is_empty() else ("ORDER #%d" % int(job.get("id", 0)) if not job.is_empty() else "MATERIAL FULFILLMENT")
	var has_repair_mission := false
	for mission in service.missions:
		var lines := _motion_text(mission)
		if mission.kind == "INSPECT":
			inspect_status = lines[0]
			inspect_detail = lines[1]
		else:
			has_repair_mission = true
			repair_task = lines[0]
			repair_detail = lines[1]
	var due_text := _due(now, int(inspection.get("due_at", -1))) if service.get("external_due_applicable", false) else ("LOCAL COVERAGE" if coverage_known and covered else "NO ROUTINE DEADLINE")
	if not has_repair_mission and not service.reporting.get("REPAIR", false) and material_phase in ["REPAIR DISPATCHED", "DELIVERY DISPATCHED"]:
		repair_detail = "LIVE STATUS UNCONFIRMED"
	var repair_outcome: Dictionary = service.outcomes.get("REPAIR", {})
	detail["external_panels"] = [
		["LAST " + _short_stamp(epoch, int(external_last.get("acquired_at", -1))), due_text, inspect_status, inspect_detail],
		["LAST " + _receipt(repair_outcome, epoch), repair_task, repair_detail, ""]
	]
	var faults: Array[Dictionary] = []
	var condition: String = detail.condition
	var finding: String = detail.inspection
	var status: String = equipment.get("status", "")
	var requirement: Dictionary = service.get("material_requirement", {})
	var cost := "NONE" if condition in ["SERVICE FAULT REPORTED", "PRIMARY FAULT", "TOOLING FAULT", "PRIMARY + TOOLING FAULT", "TELEMETRY FAULT"] else "UNKNOWN"
	if not requirement.is_empty():
		cost = "%02d %s" % [requirement.units, requirement.category]
	elif not job.is_empty():
		cost = "%02d %s" % [job.units, job.category]
	var role := _material_progress(material_phase, wait)
	var work_status := "REPAIR REQUIRED"
	if not material_phase.is_empty():
		work_status = wait if not wait.is_empty() else material_phase
	if local_reported and phase in ["WAIT MATERIAL", "RAIL BLOCKED", "INTERLOCK"] and not has_repair_mission and material_phase.is_empty():
		role = "waiting" if not job.is_empty() or phase != "WAIT MATERIAL" else "fault"
		work_status = phase
	if has_repair_mission:
		role = "progress"
		work_status = repair_task
	var local_work := local_reported and phase in ["REPAIR", "RESTORE", "RETRIEVE"]
	# Do not assign primary and tooling work to the same fault if only one
	# procedure is progressing. Combined diagnoses remain distinct rows.
	if condition == "VERIFY AFTER REPAIR":
		faults.append(_fault_row(finding if not finding.begins_with("NO ") else "REPAIRED EQUIPMENT", "VERIFICATION REQUIRED", "—", "fault"))
	elif condition == "PRIMARY + TOOLING FAULT":
		faults.append(_fault_row("PRIMARY FAULT", "REPAIRING" if local_work and phase == "REPAIR" else "REPAIR REQUIRED", "NONE", "progress" if local_work and phase == "REPAIR" else "fault"))
		faults.append(_fault_row("TOOLING FAULT", "RESTORING" if local_work and phase == "RESTORE" else work_status, "NONE", "progress" if local_work and phase == "RESTORE" else role))
	elif condition in ["WELD REPORTED", "SERVICE FAULT REPORTED", "DRIVE MODULE REPLACEMENT REQUIRED", "PRIMARY FAULT", "TOOLING FAULT", "TELEMETRY FAULT"]:
		if local_work and condition != "TELEMETRY FAULT":
			role = "progress"
			work_status = phase
		var name: String = {"WELD REPORTED": "CONTACT WELD", "DRIVE MODULE REPLACEMENT REQUIRED": "DRIVE MODULE", "SERVICE FAULT REPORTED": "SERVICE FAULT", "TELEMETRY FAULT": "TELEMETRY MODULE"}.get(condition, finding)
		if not has_repair_mission and not service.reporting.get("REPAIR", false) and material_phase in ["REPAIR DISPATCHED", "DELIVERY DISPATCHED"] and not local_work:
			role = "waiting"
			work_status = "STATUS UNCONFIRMED"
		faults.append(_fault_row(name, work_status, cost, role))
	elif detail.rows.has(["POSITION FEEDBACK", "MISMATCH"]):
		faults.append(_fault_row("POSITION MISMATCH", "REQUIRES INSPECTION", "UNKNOWN", "fault"))
	elif status == "NO TELEMETRY" and not investigation.is_empty():
		faults.append(_fault_row("TELEMETRY LOSS", "REQUIRES INSPECTION", "UNKNOWN", "fault"))
	elif status == "FAULT" or detail.rows.has(["ACCESS", "BLOCKED"]):
		faults.append(_fault_row("EQUIPMENT FAULT" if status == "FAULT" else "ACCESS BLOCKED", "REQUIRES INSPECTION", "UNKNOWN", "fault"))
	# Unexpected telemetry loss remains conspicuous alongside other findings.
	if status == "NO TELEMETRY" and not investigation.is_empty() and condition != "TELEMETRY FAULT" and not faults.is_empty() and faults[0].name != "TELEMETRY LOSS":
		faults.append(_fault_row("TELEMETRY LOSS", "REQUIRES INSPECTION", "UNKNOWN", "fault"))
	detail["faults"] = faults
	return detail

func _fault_color(role: String, ink: Color, muted: Color) -> Color:
	match role:
		"fault":
			return Palettes.color(palette_id, "alert_warning")
		"waiting":
			return Palettes.color(palette_id, "alert_caution")
		"progress":
			return Color("#226739") if palette_id == "avionics_white" else Color("#81cd9c")
		"unknown":
			return muted
	return ink

# Ellipsis keeps compact labels inside their own fields rather than
# shrinking font sizes or overlapping adjacent controls.
func _field(canvas: Control, font: Font, point: Vector2, width: float, value: String, color: Color, font_size: int = 11) -> void:
	var shown := value
	if font.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width:
		while not shown.is_empty() and font.get_string_size(shown + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width:
			shown = shown.left(shown.length() - 1)
		shown += "…"
	canvas.draw_string(font, point, shown, HORIZONTAL_ALIGNMENT_LEFT, width, font_size, color)

func _draw_structured_body(canvas: Control, rect: Rect2, font: Font, ink: Color, muted: Color, border: Color) -> void:
	var x := rect.position.x + 12.0
	var right := rect.end.x - 12.0
	var half := (right - x - 6.0) * 0.5
	var header: Array = _details.header_rows
	for i in range(header.size()):
		var row: Array = header[i]
		var point := Vector2(x + (half + 6.0) * (i % 2), rect.position.y + 59.0 + 14.0 * floorf(float(i) / 2.0))
		_field(canvas, font, point, half, str(row[0]) + " / " + str(row[1]), _fault_color("fault", ink, muted) if row[1] in ["MISMATCH", "FAULT", "NO TELEMETRY"] else ink)
	var register := Rect2(x, rect.position.y + _header_body_height() + 6.0, right - x, _register_height())
	canvas.draw_rect(register, border, false)
	canvas.draw_rect(Rect2(register.position, Vector2(register.size.x, 18)), Palettes.color(palette_id, "panel_alt"))
	_field(canvas, font, register.position + Vector2(5, 13), register.size.x - 10, "FAULT REGISTER", ink)
	var faults: Array = _details.faults
	if faults.is_empty():
		_field(canvas, font, register.position + Vector2(5, 32), register.size.x - 10, "NO ACTIVE FAULT REPORTED", muted)
	for i in range(faults.size()):
		var fault: Dictionary = faults[i]
		var row_y := register.position.y + 19.0 + i * REGISTER_ROW_HEIGHT
		var color := _fault_color(fault.role, ink, muted)
		canvas.draw_rect(Rect2(x + 2, row_y + 2, 3, REGISTER_ROW_HEIGHT - 4), color)
		var content_width := register.size.x - 14.0
		_field(canvas, font, Vector2(x + 9, row_y + 12), content_width * 0.39, fault.name, color, 10)
		_field(canvas, font, Vector2(x + 11 + content_width * 0.39, row_y + 12), content_width * 0.37 - 4, fault.status, color, 10)
		_field(canvas, font, Vector2(x + 11 + content_width * 0.76, row_y + 12), content_width * 0.24 - 3, fault.cost, ink, 10)
	for i in range(2):
		var panel := _service_panel_rect(i, rect)
		canvas.draw_rect(panel, border, false)
		canvas.draw_rect(Rect2(panel.position, Vector2(panel.size.x, 18)), Palettes.color(palette_id, "panel_alt"))
		_field(canvas, font, panel.position + Vector2(5, 13), panel.size.x - 10, ["EXT. INSPECTION", "EXT. REPAIR"][i], ink)
		var lines: Array = _details.external_panels[i]
		for j in range(lines.size()):
			var line: String = lines[j]
			if j == 3 and line.is_empty():
				var action: Dictionary = _details.actions[SERVICE_KINDS[i]]
				line = "READY" if action.available else action.reason
				if i == 1 and _service_feedback.get("kind") in ["REPAIR", "CANCEL", "EMERGENCY"] and not _service_feedback.get("accepted", false):
					line = str(_service_feedback.message)
			_field(canvas, font, panel.position + Vector2(5, 31 + 14 * j), panel.size.x - 10, line, muted if j == 0 else ink, 10)
		# Bottom strip belongs to the individual action element.
		if i == 0:
			var action: Dictionary = _details.actions.INSPECT
			var feedback := "READY" if action.available else str(action.reason)
			if _service_feedback.get("kind") == "INSPECT":
				feedback = str(_service_feedback.message)
			_field(canvas, font, panel.position + Vector2(5, 120), panel.size.x - 10, feedback, muted, 10)
	for i in range(_service_kinds().size()):
		var kind: String = _service_kinds()[i]
		var button := _service_button_rect(i)
		var enabled := action_available(kind, selected_target)
		var held: bool = _pressed.get("kind") == "service" and _pressed.get("operation") == kind
		Style.action_button(canvas, button, palette_id, enabled, held, enabled and _popup_hover == kind)
		var caption: String = {"INSPECT": "REQUEST INSPECTION", "REPAIR": "REQUEST REPAIR", "CANCEL": "CANCEL", "EMERGENCY": "EMERGENCY"}[kind]
		canvas.draw_string(font, button.position + Vector2(2, 12 if kind in ["CANCEL", "EMERGENCY"] else 16), caption, HORIZONTAL_ALIGNMENT_CENTER, button.size.x - 4, 10, ink if enabled else muted)
	var footer_y := _service_top(rect) + PANEL_HEIGHT + 6.0
	var integrated: Dictionary = _details.integrated
	var footer := Rect2(x, footer_y, right - x, FOOTER_HEIGHT if not integrated.is_empty() else COLLAPSED_FOOTER_HEIGHT)
	canvas.draw_rect(footer, border, false)
	if integrated.is_empty():
		_field(canvas, font, footer.position + Vector2(5, 15), footer.size.x - 10, "INTEGRATED MAINTENANCE / NOT INSTALLED", muted)
		canvas.draw_line(footer.position + Vector2(1, footer.size.y - 2), footer.end - Vector2(1, footer.size.y - 2), Palettes.color(palette_id, "border"), 1.0)
		return
	var heading := "INTEGRATED MAINTENANCE"
	if integrated.owner != _details.id:
		heading += " / " + String(integrated.owner)
	_field(canvas, font, footer.position + Vector2(5, 13), footer.size.x - 10, heading, ink)
	canvas.draw_line(footer.position + Vector2(0, 18), footer.position + Vector2(footer.size.x, 18), border)
	canvas.draw_line(footer.position + Vector2(footer.size.x * 0.5, 18), footer.position + Vector2(footer.size.x * 0.5, footer.size.y), border)
	for i in range(2):
		var point := footer.position + Vector2(5 + i * footer.size.x * 0.5, 30)
		_field(canvas, font, point, half - 5, ["DIAGNOSTICS", "AUTO-REPAIR"][i], muted, 10)
		var lines: Array = integrated.diagnostics if i == 0 else integrated.repair
		for j in range(lines.size()):
			_field(canvas, font, point + Vector2(0, 13 + 13 * j), half - 5, str(lines[j]), ink if j == 0 else muted, 10)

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
