extends VBoxContainer
## Read-only assessment and event history. Paging is presentation state.
signal pages_changed
signal inspect_requested(target: String)
const Palettes = preload("res://ui/palettes.gd")
const Diagnostics = preload("res://simulation/electrical/electrical_diagnostics.gd")
const State = preload("res://simulation/station_state.gd")
const ROWS := 6
var palette_id: String
var _page := 0
var _offset := 0
var _report: Dictionary = {}
var _events: Array = []
var _axes: Dictionary = {}
var _metrics: Label
var _findings: Array = []
var _finding_id := ""
var _finding_button: Button
var _finding_list: ItemList
var _finding_index: Label
var _rows: Array[Button] = []
var _selected_sequence := -1
var _row_targets: Array[String] = []
var _page_label: Label
var _newer: Button
var _older: Button

func _init(id: String) -> void:
	palette_id = id

func _ready() -> void:
	add_theme_constant_override("separation", 6)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	add_child(body)
	var left := _panel(body, 1.0)
	_label(left, "// ELECTRICAL ASSESSMENT", 14, "accent")
	for axis in ["service", "condition", "resilience"]:
		var row := HBoxContainer.new()
		left.add_child(row)
		var caption := _label(row, axis.to_upper(), 13, "muted")
		caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var value := _label(row, "", 15, "text_bright")
		var detail := _label(left, "", 12, "text")
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_axes[axis] = {"value": value, "detail": detail}
	_label(left, "// RESERVE REGISTER", 14, "accent")
	_metrics = _label(left, "", 12, "text_bright")
	var finding_header := HBoxContainer.new()
	left.add_child(finding_header)
	var finding_title := _label(finding_header, "// CURRENT FINDINGS", 13, "accent")
	finding_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_finding_index = _label(finding_header, "", 12, "muted")
	_finding_list = ItemList.new()
	_finding_list.focus_mode = Control.FOCUS_NONE
	_finding_list.custom_minimum_size.y = 56
	_finding_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_finding_list.add_theme_font_size_override("font_size", 12)
	_finding_list.add_theme_stylebox_override("panel", Palettes.style(palette_id, "background", "border"))
	_finding_list.add_theme_stylebox_override("selected", Palettes.style(palette_id, "active_bg", "accent"))
	_finding_list.add_theme_stylebox_override("selected_focus", Palettes.style(palette_id, "active_bg", "accent"))
	_finding_list.add_theme_color_override("font_selected_color", Palettes.color(palette_id, "text_bright"))
	_finding_list.auto_height = false
	_finding_list.tooltip_text = "Local electrical findings, not the station-wide alert register."
	_finding_list.item_selected.connect(_select_finding_row)
	left.add_child(_finding_list)
	_finding_button = _button(left, "", inspect_finding)
	_finding_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_finding_button.custom_minimum_size.y = 38
	_finding_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var right := _panel(body, 1.3)
	_label(right, "// DETECTED EVENTS / NEWEST FIRST", 14, "accent")
	for i in range(ROWS):
		var row := _button(right, "", _inspect_row.bind(i))
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.custom_minimum_size.y = 39
		row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_rows.append(row)
		_row_targets.append("")
	var nav := HBoxContainer.new()
	right.add_child(nav)
	_newer = _button(nav, "< NEWER", change_page.bind(-1))
	_page_label = _label(nav, "", 12, "muted")
	_page_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_page_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_older = _button(nav, "OLDER >", change_page.bind(1))
	_label(self, "LOCAL DIAGNOSTICS / + NOMINAL   ! ADVISORY   X CRITICAL / HISTORY: 128 OBSERVED TRANSITIONS", 11, "muted")

func _panel(parent: Control, ratio: float) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = ratio
	parent.add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 4)
	panel.add_child(stack)
	return stack

func _label(parent: Control, value: String, font_size: int, role: String) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Palettes.color(palette_id, role))
	parent.add_child(label)
	return label

func _button(parent: Control, caption: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size.y = 30
	button.add_theme_font_size_override("font_size", 12)
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func refresh(report: Dictionary, events: Array) -> void:
	_report = report
	for axis in _axes:
		var item: Dictionary = report[axis]
		var row: Dictionary = _axes[axis]
		row.value.text = "[%s] %s" % [Diagnostics.glyph(item.severity), item.state]
		var color := _severity_color(int(item.severity), "accent")
		if not row.value.has_theme_color_override("font_color") or row.value.get_theme_color("font_color") != color:
			row.value.add_theme_color_override("font_color", color)
		row.detail.text = item.detail if axis != "resilience" else "Normal supply and recovery readiness"
	_metrics.text = "GEN SHORT %.1f kW   ALTERNATES %d\nCONNECTED A/B  %.1f / %.1f kWh\nISOLATED A/B   %.1f / %.1f kWh\nCTRL %.0f%%  BUFFER %.0f%%  FUEL %.0f%%" % [
		report.generation_shortfall_kw, report.alternate_count, report.usable_kwh.A, report.usable_kwh.B,
		report.isolated_kwh.A, report.isolated_kwh.B,
		report.control_soc * 100.0, report.buffer_soc * 100.0, report.fuel_pct]
	if _findings != report.findings or _finding_button.text.is_empty():
		_findings = report.findings
		_rebuild_finding_list()
		_sync_findings()
	if events != _events or _page_label.text.is_empty():
		var anchor: Dictionary = _event_at(0) if _offset > 0 else {}
		_events = events
		if anchor.is_empty():
			_set_offset(0)
		else:
			_restore_anchor(int(anchor.sequence))
		_sync_events()

func _severity_color(severity: int, nominal: String = "text") -> Color:
	return Palettes.color(palette_id, "alert_warning" if severity >= 2 else ("alert_caution" if severity == 1 else nominal))

func _finding_position() -> int:
	for i in range(_findings.size()):
		if _findings[i].id == _finding_id:
			return i
	return -1

func _rebuild_finding_list() -> void:
	_finding_list.clear()
	for finding in _findings:
		var caption := "[%s] %s / %s" % [Diagnostics.glyph(finding.severity), finding.target, finding.caption]
		var i := _finding_list.add_item(caption)
		_finding_list.set_item_tooltip(i, caption)
		_finding_list.set_item_metadata(i, finding.id)
		_finding_list.set_item_custom_fg_color(i, _severity_color(int(finding.severity)))

func _select_finding_row(index: int) -> void:
	if index < 0 or index >= _finding_list.item_count:
		return
	_finding_id = String(_finding_list.get_item_metadata(index))
	_sync_findings()

func _sync_findings() -> void:
	var index := _finding_position()
	if _findings.is_empty():
		_finding_id = ""
		_finding_button.text = "NO CURRENT FINDINGS"
		_finding_button.disabled = true
		_finding_button.tooltip_text = ""
		_finding_index.text = "00 / 00"
	else:
		if index < 0:
			index = 0
		var finding: Dictionary = _findings[index]
		_finding_id = finding.id
		_finding_list.select(index)
		_finding_list.ensure_current_is_visible()
		var link := inspectable(finding.target)
		_finding_button.text = "[%s] %s%s\n%s" % [Diagnostics.glyph(finding.severity), finding.target,
			"  >" if link else "", finding.caption]
		_finding_button.disabled = not link
		_finding_button.tooltip_text = finding.caption + ("\nInspect " + finding.target if link else "\nStation-level finding")
		var color := _severity_color(int(finding.severity))
		_finding_button.add_theme_color_override("font_color", color)
		_finding_button.add_theme_color_override("font_disabled_color", color)
		_finding_index.text = "%02d / %02d" % [index + 1, _findings.size()]
	pages_changed.emit()

func finding_count() -> int:
	return _findings.size()

func cycle_finding(direction: int) -> void:
	if _findings.size() < 2:
		return
	_finding_id = _findings[posmod(_finding_position() + direction, _findings.size())].id
	_sync_findings()

func selected_finding_target() -> String:
	var index := _finding_position()
	if index >= 0 and inspectable(_findings[index].target):
		return _findings[index].target
	return ""

func inspect_finding() -> void:
	var target := selected_finding_target()
	if not target.is_empty():
		inspect_requested.emit(target)

func _set_offset(offset: int) -> void:
	_offset = clampi(offset, 0, maxi(0, _events.size() - 1))
	_page = floori(float(_offset) / ROWS)

func _sequence_offset(sequence: int) -> int:
	for i in range(_events.size()):
		if _events[i].sequence == sequence:
			return _events.size() - 1 - i
	return -1

func _restore_anchor(sequence: int) -> void:
	var offset := _sequence_offset(sequence)
	# If the anchored event aged out, show the oldest retained window.
	_set_offset(offset if offset >= 0 else maxi(0, _events.size() - ROWS))

func can_page(direction: int) -> bool:
	return _offset > 0 if direction < 0 else _offset + ROWS < _events.size()

func change_page(direction: int) -> void:
	if can_page(direction):
		_set_offset(_offset + direction * ROWS)
		_selected_sequence = -1
		_sync_events()

func position() -> Dictionary:
	var anchor := _event_at(0)
	return {"anchor": int(anchor.get("sequence", -1)), "selection": _selected_sequence, "offset": _offset, "finding": _finding_id}

# Only installed targets with an existing detailed instrument are links.
static func inspectable(target: String) -> bool:
	return target.begins_with("GT-") or target.begins_with("DG-") or target.begins_with("BAT-") or target.begins_with("PV-") or target.begins_with("FDR-") or target in ["AUX-01", "AUX-CTRL", "AUX-DG", "AUX-GEO", "BT-01", "BUS-A", "BUS-B"]

func _event_at(row: int) -> Dictionary:
	var index := _events.size() - 1 - _offset - row
	return _events[index] if index >= 0 and index < _events.size() else {}

func selected_target() -> String:
	for i in range(ROWS):
		var event := _event_at(i)
		if not event.is_empty() and event.sequence == _selected_sequence and inspectable(event.target):
			return event.target
	return ""

func move_selection(direction: int) -> void:
	var choices: Array[int] = []
	for i in range(ROWS):
		var event := _event_at(i)
		if not event.is_empty() and inspectable(event.target):
			choices.append(event.sequence)
	if choices.is_empty():
		return
	var index := choices.find(_selected_sequence)
	_selected_sequence = choices[0 if index < 0 else posmod(index + direction, choices.size())]
	_sync_events()

func inspect_selected() -> void:
	var target := selected_target()
	if not target.is_empty():
		inspect_requested.emit(target)

func _inspect_row(i: int) -> void:
	var event := _event_at(i)
	if not event.is_empty() and inspectable(event.target):
		_selected_sequence = event.sequence
		inspect_requested.emit(event.target)

func restore_position(saved: Dictionary) -> void:
	_finding_id = saved.get("finding", "")
	_sync_findings()
	_selected_sequence = int(saved.get("selection", -1))
	var anchor: int = saved.get("anchor", -1)
	if anchor >= 0:
		_restore_anchor(anchor)
	else:
		_set_offset(int(saved.get("offset", 0)))
	# A retained selected event must remain accessible on return.
	var selected_offset := _sequence_offset(_selected_sequence)
	if selected_offset >= 0 and (selected_offset < _offset or selected_offset >= _offset + ROWS):
		_set_offset(selected_offset)
	_sync_events()

func _sync_events() -> void:
	var epoch := Time.get_unix_time_from_datetime_string(State.SCENARIO_EPOCH)
	for i in range(ROWS):
		var row := _rows[i]
		var index := _events.size() - 1 - _offset - i
		if index < 0:
			row.text = "NO OBSERVED TRANSITIONS" if i == 0 and _events.is_empty() else ""
			row.disabled = true
			row.tooltip_text = ""
			_row_targets[i] = ""
			row.add_theme_color_override("font_disabled_color", Palettes.color(palette_id, "muted"))
			continue
		var event: Dictionary = _events[index]
		var stamp := Time.get_datetime_dict_from_unix_time(epoch + int(event.scenario_seconds))
		row.text = "%02d-%02d %02d:%02d:%02d  [%s] %s / %s\n    %s > %s" % [
			stamp.month, stamp.day, stamp.hour, stamp.minute, stamp.second,
			Diagnostics.glyph(event.severity), event.target, event.channel, event.previous, event.value]
		var link := inspectable(event.target)
		_row_targets[i] = event.target if link else ""
		row.disabled = not link
		var color := _severity_color(int(event.severity))
		row.add_theme_color_override("font_color", color)
		row.add_theme_color_override("font_disabled_color", color)
		row.add_theme_stylebox_override("normal", Palettes.style(palette_id, "active_bg" if event.sequence == _selected_sequence else "panel", "accent" if event.sequence == _selected_sequence else "border"))
		row.tooltip_text = row.text + ("\nInspect " + event.target if link else "\nSystem-level observation")
		if link:
			row.text += "  >"
	if selected_target().is_empty():
		_selected_sequence = -1
	_page_label.text = "%03d–%03d / %03d%s" % [0 if _events.is_empty() else _offset + 1,
		mini(_offset + ROWS, _events.size()), _events.size(), " LIVE" if _offset == 0 else ""]
	_newer.disabled = not can_page(-1)
	_older.disabled = not can_page(1)
	pages_changed.emit()
