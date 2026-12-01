extends VBoxContainer
## Source order and policy instrument. Model owns all settings.
signal slots_changed
signal command_requested(action: String, target: String, value: Variant)
const Palettes = preload("res://ui/palettes.gd")
const NAMES := {"geothermal": "GEOTHERMAL", "BAT-A": "PRIMARY BATTERY", "BAT-B": "BACKUP BATTERY", "diesel": "DIESEL"}
var palette_id: String
var selected_source := "geothermal"
var selected_field := 0
var coarse_adjustment := false
var _snapshot: Dictionary = {}
var _source_rows: Dictionary = {}
var _field_rows: Array[Dictionary] = []
var _fields: Array[Dictionary] = []
var _order_list: VBoxContainer
var _settings_list: VBoxContainer
var _settings_title: Label
var _source_info: Label
var _setting_help: Label
var _result: Label
var _policy_meter: EnergyMeter
var _drag_source := ""
var _drop_source := ""
var _drag_start_position := Vector2.ZERO
var _dragging_source := false
var _drag_note: Label
var _source_up: Button
var _source_down: Button
var _order_press: Dictionary = {}

# One compact palette-aware gauge, with actual fill and distinct policy markers.
class EnergyMeter extends Control:
	var palette: String
	var fraction := 0.0
	var reserve := -1.0
	var target := -1.0
	var _visual_key: Array = []
	func _init(id: String) -> void:
		palette = id
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size.y = 12
		resized.connect(queue_redraw)
	func update_values(fill: float, protected: float = -1.0, goal: float = -1.0) -> void:
		fraction = fill
		reserve = protected
		target = goal
		if not is_inside_tree():
			# A canceled slider can finish after its page has been detached.
			# Keep exact readings but defer screen-space work until drawing.
			_visual_key = []
			return
		var key := _meter_key()
		if key != _visual_key:
			_visual_key = key
			queue_redraw()
	func _meter_key() -> Array:
		var clamped := clampf(fraction, 0.0, 1.0)
		# Conservative full-width bound for partial cell movement.
		# Policy markers remain exact, as do the stored values above.
		var pixels := size.x * (absf(get_screen_transform().get_scale().x) if is_inside_tree() else 1.0)
		return [clamped > 0.0, clamped >= 1.0, roundi(clamped * pixels * 16.0), reserve, target]
	func _draw() -> void:
		# A resize or unrelated repaint uses the latest values at its actual scale.
		_visual_key = _meter_key()
		var rect := Rect2(Vector2.ZERO, size)
		var policy := reserve >= 0.0 or target >= 0.0
		var inset := 4.0 if policy else 2.0
		var inner := rect.grow(-inset)
		if not inner.has_area() or inner.size.x <= 0.0 or inner.size.y <= 0.0:
			return
		var accent := Palettes.color(palette, "accent")
		var warning := Palettes.color(palette, "warning")
		draw_rect(rect, Palettes.color(palette, "background"))
		var cells := 18
		var step := inner.size.x / cells
		for i in range(cells):
			var fill := clampf(fraction * cells - i, 0.0, 1.0)
			var cell := Rect2(inner.position + Vector2(i * step + 1.0, 0), Vector2(maxf(0.0, step - 2.0), inner.size.y))
			draw_rect(cell, Palettes.color(palette, "panel_alt"))
			if fill > 0.0:
				draw_rect(Rect2(cell.position, Vector2(cell.size.x * fill, cell.size.y)), accent)
		if reserve > 0.0:
			var limit := clampf(reserve, 0.0, 1.0) * inner.size.x
			for n in range(ceili(limit / 7.0)):
				var x := float(n) * 7.0
				var length := minf(minf(10.0, limit - x), inner.size.y)
				draw_line(inner.position + Vector2(x, inner.size.y), inner.position + Vector2(x + length, inner.size.y - length), warning)
			draw_line(inner.position + Vector2(limit, 0), inner.position + Vector2(limit, inner.size.y), warning, 2.0)
		if target >= 0.0:
			var x := inner.position.x + clampf(target, 0.0, 1.0) * inner.size.x
			draw_line(Vector2(x, inner.position.y - 2), Vector2(x, inner.end.y + 2), Palettes.color(palette, "text_bright"), 2.0)
		draw_rect(rect, Palettes.color(palette, "border_bright" if policy else "border"), false, 2.0 if policy else 1.0)

func _init(id: String) -> void:
	palette_id = id

func _ready() -> void:
	add_theme_constant_override("separation", 6)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	add_child(body)
	var left := _panel(body, 0.9)
	_label(left, "DISPATCH ORDER / FIRST TO LAST", 14, "accent")
	_order_list = VBoxContainer.new()
	_order_list.add_theme_constant_override("separation", 6)
	left.add_child(_order_list)
	var ordering := HBoxContainer.new()
	left.add_child(ordering)
	_source_up = _button(ordering, "MOVE UP", _move_selected.bind(-1))
	_source_down = _button(ordering, "MOVE DOWN", _move_selected.bind(1))
	_source_up.button_down.connect(_capture_order_move.bind(-1))
	_source_down.button_down.connect(_capture_order_move.bind(1))
	_source_up.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_source_down.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_drag_note = _label(left, "DRAG GRIP / RELEASE TO REORDER", 11, "muted")
	_drag_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var note := _label(left, "Actual output / available export [kW]. Supply paths constrain dispatch.", 11, "muted")
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var right := _panel(body, 1.3)
	_settings_title = _label(right, "", 15, "accent")
	_source_info = _label(right, "", 12, "muted")
	_policy_meter = EnergyMeter.new(palette_id)
	_policy_meter.custom_minimum_size.y = 18
	right.add_child(_policy_meter)
	_settings_list = VBoxContainer.new()
	_settings_list.add_theme_constant_override("separation", 5)
	right.add_child(_settings_list)
	_setting_help = _label(right, "", 12, "muted")
	_setting_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Reserve room for the longest explanation without shifting controls.
	_setting_help.custom_minimum_size.y = 45
	_result = _label(self, "COMMAND READY", 13, "muted")

func _panel(parent: Control, ratio: float) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = ratio
	parent.add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 6)
	panel.add_child(content)
	return content

func _label(parent: Control, value: String, font_size: int, role: String) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Palettes.color(palette_id, role))
	parent.add_child(label)
	return label

func _button(parent: Control, value: String, callback: Callable, minimum: float = 0.0) -> Button:
	var button := Button.new()
	button.text = value
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(minimum, 32)
	button.add_theme_font_size_override("font_size", 13)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button

func _record(id: String) -> Dictionary:
	for items in [_snapshot.get("generators", []), _snapshot.get("banks", [])]:
		for item in items:
			if item.id == id:
				return item
	return {}

func _field(id: String, key: String, label: String, maximum: float, step: float, unit: String = "kW") -> Dictionary:
	return {"id": id, "key": key, "label": label, "max": maximum, "step": step, "unit": unit}

func _make_fields() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if selected_source in ["geothermal", "diesel"]:
		for unit in _snapshot.generators:
			if unit.kind == selected_source:
				result.append(_field(unit.id, "output_limit_kw", unit.id + " LIMIT", unit.rated_kw, 5.0))
	else:
		var bank := _record(selected_source)
		if not bank.is_empty():
			result.append(_field(bank.id, "reserve_pct", "MIN. RESERVE", 100.0, 5.0, "%"))
			result.append(_field(bank.id, "target_pct", "CHARGE TARGET", 100.0, 5.0, "%"))
			result.append(_field(bank.id, "charge_limit_kw", "MAX. INPUT", bank.max_charge_kw, 1.0))
			result.append(_field(bank.id, "discharge_limit_kw", "MAX. OUTPUT", bank.max_discharge_kw, 5.0))
			result.append(_field(bank.id, "geo_charge", "ALLOW GEO CHG", 1.0, 1.0, ""))
			result.append(_field(bank.id, "diesel_charge", "ALLOW DG CHG", 1.0, 1.0, ""))
	return result

func refresh(snapshot: Dictionary) -> void:
	var previous: Array = _snapshot.get("source_order", [])
	_snapshot = snapshot
	if previous != snapshot.source_order or _source_rows.is_empty():
		_build_sources()
	if _field_rows.is_empty():
		_build_fields()
	_sync()

func _clear(parent: Control) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

func _build_sources() -> void:
	_clear(_order_list)
	_source_rows.clear()
	for id in _snapshot.source_order:
		var row := HBoxContainer.new()
		_order_list.add_child(row)
		var grip := _label(row, "⠿", 16, "muted")
		grip.custom_minimum_size.x = 25
		grip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		grip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		grip.mouse_filter = Control.MOUSE_FILTER_STOP
		grip.mouse_default_cursor_shape = Control.CURSOR_MOVE
		grip.tooltip_text = "Drag to reorder dispatch"
		grip.gui_input.connect(_source_grip.bind(id))
		var stack := VBoxContainer.new()
		stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		stack.add_theme_constant_override("separation", 1)
		row.add_child(stack)
		var select := _button(stack, "", select_source.bind(id))
		select.alignment = HORIZONTAL_ALIGNMENT_LEFT
		select.custom_minimum_size.y = 36
		var meter := EnergyMeter.new(palette_id)
		stack.add_child(meter)
		_source_rows[id] = {"row": row, "grip": grip, "select": select, "meter": meter}

func _source_grip(event: InputEvent, id: String) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_drag_source = id
		_drag_start_position = _source_rows[id].grip.get_global_transform_with_canvas() * event.position
		_dragging_source = false
		_drop_source = ""

func _input(event: InputEvent) -> void:
	if _drag_source.is_empty():
		return
	if event is InputEventMouseMotion:
		var point: Vector2 = event.position
		_dragging_source = _dragging_source or point.distance_to(_drag_start_position) > 6.0
		if _dragging_source:
			_drop_source = ""
			for id in _source_rows:
				if id != _drag_source and _row_contains(id, point):
					_drop_source = id
					break
			_sync_drop_preview()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		var source := _drag_source
		var anchor := ""
		if _dragging_source:
			var point: Vector2 = event.position
			for id in _source_rows:
				if id != source and _row_contains(id, point):
					anchor = id
					break
		cancel_source_drag()
		if not anchor.is_empty():
			_drop_order(source, anchor)
		get_viewport().set_input_as_handled()

func _row_contains(id: String, point: Vector2) -> bool:
	var row: Control = _source_rows[id].row
	return Rect2(Vector2.ZERO, row.size).has_point(row.get_global_transform_with_canvas().affine_inverse() * point)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and not _drag_source.is_empty():
		cancel_source_drag()

func _sync_drop_preview() -> void:
	for id in _source_rows:
		var row: Dictionary = _source_rows[id]
		var hot: bool = id == _drop_source
		row.grip.text = "v" if hot and _snapshot.source_order.find(_drag_source) < _snapshot.source_order.find(id) else ("^" if hot else "⠿")
		var grip_color := Palettes.color(palette_id, "accent" if hot else "muted")
		if not row.grip.has_theme_color_override("font_color") or row.grip.get_theme_color("font_color") != grip_color:
			row.grip.add_theme_color_override("font_color", grip_color)
	_drag_note.text = ("MOVE %s %s %s" % [_drag_source, "AFTER" if _snapshot.source_order.find(_drag_source) < _snapshot.source_order.find(_drop_source) else "BEFORE", _drop_source]) if not _drop_source.is_empty() else "DRAG GRIP / RELEASE TO REORDER"

func cancel_source_drag() -> bool:
	if _drag_source.is_empty():
		return false
	_drag_source = ""
	_drop_source = ""
	_dragging_source = false
	_sync_drop_preview()
	return true

# BACK/CANCEL cancels a source drag or a pending slider edit in place.
func cancel_preview() -> bool:
	var cancelled := cancel_source_drag()
	if not _order_press.is_empty():
		_order_press.clear()
		cancelled = true
	for row in _field_rows:
		if row.get("dragging", false):
			row.dragging = false
			cancelled = true
	if cancelled:
		_sync()
	return cancelled

func _drop_order(source: String, anchor: String) -> void:
	if source == anchor or source not in _snapshot.source_order or anchor not in _snapshot.source_order:
		return
	select_source(source)
	command_requested.emit("reorder_source", source, anchor)

func _build_fields() -> void:
	_clear(_settings_list)
	_field_rows.clear()
	_fields = _make_fields()
	selected_field = clampi(selected_field, 0, maxi(0, _fields.size() - 1))
	for i in range(_fields.size()):
		var f := _fields[i]
		var row := HBoxContainer.new()
		_settings_list.add_child(row)
		var select := _button(row, f.label, select_field.bind(i), 145)
		select.alignment = HORIZONTAL_ALIGNMENT_LEFT
		select.tooltip_text = _help_text(f)
		if f.unit.is_empty():
			var toggle := _button(row, "", _toggle.bind(i))
			toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_field_rows.append({"select": select, "toggle": toggle})
		else:
			var minus := _button(row, "−", _adjust.bind(i, -1, false), 32)
			var slider := HSlider.new()
			slider.focus_mode = Control.FOCUS_NONE
			slider.scrollable = false
			slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			slider.custom_minimum_size.x = 80
			slider.min_value = 0.0
			slider.max_value = f.max
			slider.step = 1.0
			_style_slider(slider)
			row.add_child(slider)
			var plus := _button(row, "+", _adjust.bind(i, 1, false), 32)
			var value := _label(row, "", 13, "text_bright")
			value.custom_minimum_size.x = 82
			value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			_field_rows.append({"select": select, "minus": minus, "plus": plus, "slider": slider, "value": value, "dragging": false})
			slider.drag_started.connect(_drag_start.bind(i))
			slider.drag_ended.connect(_drag_end.bind(i))
			slider.value_changed.connect(_slider_preview.bind(i))

func _style_slider(slider: HSlider) -> void:
	for part in ["slider", "grabber_area", "grabber_area_highlight"]:
		var track := StyleBoxFlat.new()
		track.bg_color = Palettes.color(palette_id, "panel_alt" if part == "slider" else "border_bright")
		track.border_color = Palettes.color(palette_id, "border")
		track.set_border_width_all(1)
		track.content_margin_top = 3
		track.content_margin_bottom = 3
		slider.add_theme_stylebox_override(part, track)
	for part in ["grabber", "grabber_highlight", "grabber_disabled"]:
		var image := Image.create_empty(10, 20, false, Image.FORMAT_RGBA8)
		image.fill(Palettes.color(palette_id, "text_bright" if part == "grabber_highlight" else ("muted" if part == "grabber_disabled" else "accent")))
		slider.add_theme_icon_override(part, ImageTexture.create_from_image(image))

func _drag_start(i: int) -> void:
	_field_rows[i].dragging = true
	select_field(i)

func _drag_end(changed: bool, i: int) -> void:
	var row := _field_rows[i]
	var was_dragging: bool = row.dragging
	row.dragging = false
	if changed and was_dragging:
		_submit(i, row.slider.value)
	else:
		_sync()

func _slider_preview(value: float, i: int) -> void:
	var row := _field_rows[i]
	row.value.text = "%.0f %s" % [value, _fields[i].unit]
	var field: Dictionary = _fields[i]
	if field.key in ["reserve_pct", "target_pct"] and row.dragging:
		var bank := _record(field.id)
		_policy_meter.update_values(bank.soc, value / 100.0 if field.key == "reserve_pct" else bank.reserve_pct / 100.0,
			value / 100.0 if field.key == "target_pct" else bank.target_pct / 100.0)

func _bounds(f: Dictionary) -> Vector2:
	var record := _record(f.id)
	return Vector2(record.reserve_pct if f.key == "target_pct" else 0.0,
		record.target_pct if f.key == "reserve_pct" else f.max)

func _help_text(f: Dictionary) -> String:
	match f.key:
		"reserve_pct":
			return "Protects this percentage of total battery capacity from discharge. Solar can still supply the inverter at the reserve."
		"target_pct":
			return "Charging stops at this charge level. Lowering the target does not discard energy already stored."
		"charge_limit_kw":
			return "Maximum combined AC and solar input to this bank. Lower it to restrict charging power."
		"discharge_limit_kw":
			return "Maximum AC power this bank can supply, including solar pass-through. Set to 0 to inhibit export."
		"geo_charge":
			return "Allows spare geothermal output to charge this bank. Does not change dispatch priority or solar charging."
		"diesel_charge":
			return "Allows spare diesel output to charge this bank at the cost of fuel. Does not start the generator."
		"output_limit_kw":
			return "%s: caps available electrical output. A zero limit does not stop the generator." % f.id
	return ""

func _field_value(i: int) -> Variant:
	var f := _fields[i]
	return _record(f.id)[f.key]

func _submit(i: int, value: Variant) -> void:
	select_field(i)
	var f := _fields[i]
	command_requested.emit(f.key, f.id, value)

func _toggle(i: int) -> void:
	_submit(i, not bool(_field_value(i)))

func _adjusted_value(i: int, direction: int, use_context_step: bool = true) -> float:
	var f := _fields[i]
	var bounds := _bounds(f)
	var step_size: float = f.step if use_context_step and coarse_adjustment else 1.0
	return clampf(float(_field_value(i)) + direction * step_size, bounds.x, bounds.y)

func _adjust(i: int, direction: int, use_context_step: bool = true) -> void:
	_submit(i, _adjusted_value(i, direction, use_context_step))

func _order_move(direction: int) -> Dictionary:
	var rank: int = _snapshot.source_order.find(selected_source)
	var adjacent: int = rank + direction
	if rank < 0 or adjacent < 0 or adjacent >= _snapshot.source_order.size():
		return {}
	return {"source": selected_source, "anchor": _snapshot.source_order[adjacent], "direction": direction}

func _capture_order_move(direction: int) -> void:
	_order_press = _order_move(direction)

func _move_selected(direction: int) -> void:
	var captured: Dictionary = _order_press
	_order_press = {}
	if not captured.is_empty() and captured == _order_move(direction):
		_move(captured.source, direction)

func _move(id: String, direction: int) -> void:
	select_source(id)
	command_requested.emit("move_source", id, direction)

func inspect_equipment(id: String) -> void:
	var record := _record(id)
	if record.is_empty():
		return
	select_source(record.get("kind", id))
	for i in range(_fields.size()):
		if _fields[i].id == id:
			select_field(i)
			return

func select_source(id: String) -> void:
	if id not in _snapshot.source_order or id == selected_source:
		return
	_order_press.clear()
	selected_source = id
	selected_field = 0
	_build_fields()
	_sync()

func select_field(i: int) -> void:
	if i < 0 or i >= _fields.size():
		return
	selected_field = i
	_sync()

func _source_output(id: String) -> float:
	if id in ["geothermal", "diesel"]:
		var total := 0.0
		for unit in _snapshot.generators:
			if unit.kind == id:
				total += float(unit.output_kw)
		return total
	return float(_record(id).discharge_kw)

func _source_available(id: String) -> float:
	if id in ["geothermal", "diesel"]:
		var total := 0.0
		for unit in _snapshot.generators:
			if unit.kind == id and unit.connected:
				total += float(unit.available_kw)
		return total
	return float(_record(id).available_export_kw)

func _select_style(row: Dictionary, selected: bool) -> void:
	if row.get("selected", null) != selected:
		row.selected = selected
		row.select.add_theme_stylebox_override("normal", Palettes.style(palette_id, "active_bg" if selected else "panel", "accent" if selected else "border"))

func _sync() -> void:
	for n in range(_snapshot.source_order.size()):
		var id: String = _snapshot.source_order[n]
		var row: Dictionary = _source_rows[id]
		var output := _source_output(id)
		var available := _source_available(id)
		row.select.text = "%02d %s\n%.1f / %.1f kW" % [n + 1, NAMES[id], output, available]
		row.meter.update_values(output / available if available > 0.000001 else 0.0)
		_select_style(row, id == selected_source)
	var rank: int = _snapshot.source_order.find(selected_source)
	_source_up.disabled = rank <= 0
	_source_down.disabled = rank < 0 or rank >= _snapshot.source_order.size() - 1
	_settings_title.text = NAMES[selected_source] + " / CONFIGURED LIMITS"
	if selected_source in ["BAT-A", "BAT-B"]:
		var bank := _record(selected_source)
		_source_info.text = "SOC %.1f%% / USABLE %.1f kWh   RES %.0f%% / TGT %.0f%%" % [bank.soc * 100.0, bank.usable_kwh, bank.reserve_pct, bank.target_pct]
		_policy_meter.show()
		var reserve: float = bank.reserve_pct
		var target: float = bank.target_pct
		# Toggle rows have no slider or drag state. Only energy-policy
		# sliders can override the committed meter markers during a preview.
		for i in range(_fields.size()):
			var key: String = _fields[i].key
			if key not in ["reserve_pct", "target_pct"]:
				continue
			var row: Dictionary = _field_rows[i]
			if not row.get("dragging", false):
				continue
			if key == "reserve_pct":
				reserve = row.slider.value
			else:
				target = row.slider.value
		_policy_meter.update_values(bank.soc, reserve / 100.0, target / 100.0)
		_policy_meter.tooltip_text = "Hatched = protected reserve; bright marker = charge target; fill = actual state of charge."
	else:
		_source_info.text = "OUTPUT LIMITS [kW]"
		_policy_meter.hide()
	_setting_help.text = _help_text(_fields[selected_field]) if not _fields.is_empty() else ""
	for i in range(_fields.size()):
		var row := _field_rows[i]
		var f := _fields[i]
		var value: Variant = _field_value(i)
		_select_style(row, i == selected_field)
		if f.unit.is_empty():
			row.toggle.text = "ENABLED" if value else "INHIBITED"
		elif not row.dragging:
			var bounds := _bounds(f)
			if row.slider.min_value != bounds.x:
				row.slider.min_value = bounds.x
			if row.slider.max_value != bounds.y:
				row.slider.max_value = bounds.y
			row.slider.editable = bounds.y > bounds.x
			if row.slider.value != float(value):
				row.slider.set_value_no_signal(float(value))
			row.value.text = "%.0f %s" % [value, f.unit]
			row.minus.disabled = float(value) <= bounds.x
			row.plus.disabled = float(value) >= bounds.y
	slots_changed.emit()

func command_slots() -> Dictionary:
	var slots := {}
	var n: int = _snapshot.source_order.find(selected_source)
	if n > 0:
		slots[0] = {"caption": "PREV SRC", "target": _snapshot.source_order[n - 1]}
		slots[2] = {"caption": "SRC UP", "binding": _order_move(-1)}
	if n < _snapshot.source_order.size() - 1:
		slots[1] = {"caption": "NEXT SRC", "target": _snapshot.source_order[n + 1]}
		slots[3] = {"caption": "SRC DOWN", "binding": _order_move(1)}
	if selected_field > 0:
		slots[4] = {"caption": "PREV OPT", "binding": [selected_source, selected_field - 1]}
	if selected_field < _fields.size() - 1:
		slots[5] = {"caption": "NEXT OPT", "binding": [selected_source, selected_field + 1]}
	if not _fields.is_empty():
		var f := _fields[selected_field]
		if f.unit.is_empty():
			slots[6] = {"caption": "DISABLE" if _field_value(selected_field) else "ENABLE", "binding": [f.id, f.key]}
		else:
			slots[6] = {"caption": "FINE STEP" if coarse_adjustment else "COARSE STEP", "binding": [f.id, f.key]}
			var bounds := _bounds(f)
			var value := float(_field_value(selected_field))
			if value > bounds.x:
				slots[8] = {"caption": "LESS", "binding": [f.id, f.key, coarse_adjustment, _adjusted_value(selected_field, -1)]}
			if value < bounds.y:
				slots[9] = {"caption": "MORE", "binding": [f.id, f.key, coarse_adjustment, _adjusted_value(selected_field, 1)]}
	return slots

func execute_slot(slot: int) -> void:
	if not command_slots().has(slot):
		return
	var n: int = _snapshot.source_order.find(selected_source)
	match slot:
		0, 1:
			select_source(_snapshot.source_order[n + (-1 if slot == 0 else 1)])
		2, 3:
			_move(selected_source, -1 if slot == 2 else 1)
		4, 5:
			select_field(selected_field + (-1 if slot == 4 else 1))
		6:
			if _fields[selected_field].unit.is_empty():
				_toggle(selected_field)
			else:
				coarse_adjustment = not coarse_adjustment
				_sync()
		8, 9:
			_adjust(selected_field, -1 if slot == 8 else 1)

func show_result(result: Dictionary) -> void:
	_result.text = result.message
	_result.add_theme_color_override("font_color", Palettes.color(palette_id, "accent" if result.accepted else "warning"))
	_sync()
