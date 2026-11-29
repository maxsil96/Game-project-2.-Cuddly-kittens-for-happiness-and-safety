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
var _summary: Label
var _result: Label

func _init(id: String) -> void:
	palette_id = id

func _ready() -> void:
	add_theme_constant_override("separation", 6)
	_label(self, "POWER MANAGEMENT", 24, "text_bright")
	_summary = _label(self, "", 13, "muted")
	add_child(HSeparator.new())
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	add_child(body)
	var left := _panel(body, 0.9)
	_label(left, "DISPATCH ORDER", 15, "accent")
	_order_list = VBoxContainer.new()
	_order_list.add_theme_constant_override("separation", 6)
	left.add_child(_order_list)
	var note := _label(left, "Priority applies within available supply paths.", 11, "muted")
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var right := _panel(body, 1.3)
	_settings_title = _label(right, "", 15, "accent")
	_source_info = _label(right, "", 12, "muted")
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
			result.append(_field(bank.id, "reserve_pct", "RESERVE", 100.0, 5.0, "%"))
			result.append(_field(bank.id, "target_pct", "TARGET", 100.0, 5.0, "%"))
			result.append(_field(bank.id, "charge_limit_kw", "CHARGE LIMIT", bank.max_charge_kw, 1.0))
			result.append(_field(bank.id, "discharge_limit_kw", "EXPORT LIMIT", bank.max_discharge_kw, 5.0))
			result.append(_field(bank.id, "geo_charge", "GEO CHARGE", 1.0, 1.0, ""))
			result.append(_field(bank.id, "diesel_charge", "DIESEL CHARGE", 1.0, 1.0, ""))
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
		var select := _button(row, "", select_source.bind(id))
		select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		select.alignment = HORIZONTAL_ALIGNMENT_LEFT
		select.custom_minimum_size.y = 54
		var up := _button(row, "↑", _move.bind(id, -1), 32)
		var down := _button(row, "↓", _move.bind(id, 1), 32)
		_source_rows[id] = {"select": select, "up": up, "down": down}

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
		if f.unit.is_empty():
			var toggle := _button(row, "", _toggle.bind(i))
			toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_field_rows.append({"select": select, "toggle": toggle})
		else:
			var minus := _button(row, "−", _adjust.bind(i, -1), 32)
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
			var plus := _button(row, "+", _adjust.bind(i, 1), 32)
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
	row.dragging = false
	if changed:
		_submit(i, row.slider.value)
	else:
		_sync()

func _slider_preview(value: float, i: int) -> void:
	var row := _field_rows[i]
	row.value.text = "%.0f %s" % [value, _fields[i].unit]

func _bounds(f: Dictionary) -> Vector2:
	var record := _record(f.id)
	return Vector2(record.reserve_pct if f.key == "target_pct" else 0.0,
		record.target_pct if f.key == "reserve_pct" else f.max)

func _help_text(f: Dictionary) -> String:
	match f.key:
		"reserve_pct":
			return "Protects this percentage of stored energy from discharge. Solar can still supply the inverter at the reserve."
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

func _adjust(i: int, direction: int) -> void:
	var f := _fields[i]
	var bounds := _bounds(f)
	var step_size: float = f.step if coarse_adjustment else 1.0
	_submit(i, clampf(float(_field_value(i)) + direction * step_size, bounds.x, bounds.y))

func _move(id: String, direction: int) -> void:
	select_source(id)
	command_requested.emit("move_source", id, direction)

func select_source(id: String) -> void:
	if id not in _snapshot.source_order or id == selected_source:
		return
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

func _select_style(row: Dictionary, selected: bool) -> void:
	if row.get("selected", null) != selected:
		row.selected = selected
		row.select.add_theme_stylebox_override("normal", Palettes.style(palette_id, "active_bg" if selected else "panel", "accent" if selected else "border"))

func _sync() -> void:
	_summary.text = "DELIVERED / DEMAND   %.1f / %.1f kW     UNSERVED   %.1f kW" % [_snapshot.served_kw, _snapshot.demand_kw, _snapshot.unserved_kw]
	_summary.add_theme_color_override("font_color", Palettes.color(palette_id, "warning" if _snapshot.unserved_kw > 0.000001 else "muted"))
	for n in range(_snapshot.source_order.size()):
		var id: String = _snapshot.source_order[n]
		var row: Dictionary = _source_rows[id]
		row.select.text = "%02d  %s\n    %.1f kW" % [n + 1, NAMES[id], _source_output(id)]
		_select_style(row, id == selected_source)
		row.up.disabled = n == 0
		row.down.disabled = n == _snapshot.source_order.size() - 1
	_settings_title.text = NAMES[selected_source] + " / LIMITS"
	if selected_source in ["BAT-A", "BAT-B"]:
		var bank := _record(selected_source)
		_source_info.text = "%s / %.1f%% SOC / %.1f kWh ABOVE RESERVE" % [bank.id, bank.soc * 100.0, bank.usable_kwh]
	else:
		_source_info.text = "OUTPUT LIMITS [kW]"
	if coarse_adjustment:
		_source_info.text += " / COARSE"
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
			row.slider.min_value = bounds.x
			row.slider.max_value = bounds.y
			row.slider.editable = bounds.y > bounds.x
			row.slider.set_value_no_signal(float(value))
			row.value.text = "%.0f %s" % [value, f.unit]
			row.minus.disabled = float(value) <= bounds.x
			row.plus.disabled = float(value) >= bounds.y
	slots_changed.emit()

func command_slots() -> Dictionary:
	var slots := {}
	var n: int = _snapshot.source_order.find(selected_source)
	if n > 0:
		slots[0] = {"caption": "PREV SRC"}
		slots[2] = {"caption": "SRC UP"}
	if n < _snapshot.source_order.size() - 1:
		slots[1] = {"caption": "NEXT SRC"}
		slots[3] = {"caption": "SRC DOWN"}
	if selected_field > 0:
		slots[4] = {"caption": "PREV OPT"}
	if selected_field < _fields.size() - 1:
		slots[5] = {"caption": "NEXT OPT"}
	if not _fields.is_empty():
		var f := _fields[selected_field]
		if f.unit.is_empty():
			slots[6] = {"caption": "DISABLE" if _field_value(selected_field) else "ENABLE"}
		else:
			slots[6] = {"caption": "FINE STEP" if coarse_adjustment else "COARSE STEP"}
			var bounds := _bounds(f)
			var value := float(_field_value(selected_field))
			if value > bounds.x:
				slots[8] = {"caption": "LESS"}
			if value < bounds.y:
				slots[9] = {"caption": "MORE"}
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
