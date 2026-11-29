extends VBoxContainer
## Read-only assessment and event history. Paging is presentation state.
signal pages_changed
const Palettes = preload("res://ui/palettes.gd")
const Diagnostics = preload("res://simulation/electrical/electrical_diagnostics.gd")
const State = preload("res://simulation/station_state.gd")
const ROWS := 6
var palette_id: String
var _page := 0
var _report: Dictionary = {}
var _events: Array = []
var _axes: Dictionary = {}
var _metrics: Label
var _issues: Label
var _rows: Array[Label] = []
var _page_label: Label
var _newer: Button
var _older: Button

func _init(id: String) -> void:
	palette_id = id

func _ready() -> void:
	add_theme_constant_override("separation", 6)
	_label(self, "ELECTRICAL DIAGNOSTICS", 24, "text_bright")
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	add_child(body)
	var left := _panel(body, 1.0)
	_label(left, "// SYSTEM ASSESSMENT", 14, "accent")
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
	_issues = _label(left, "", 11, "muted")
	_issues.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var right := _panel(body, 1.3)
	_label(right, "// DETECTED EVENTS / NEWEST FIRST", 14, "accent")
	for i in range(ROWS):
		var row := _label(right, "", 12, "text")
		row.custom_minimum_size.y = 39
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_rows.append(row)
	var nav := HBoxContainer.new()
	right.add_child(nav)
	_newer = _button(nav, "< NEWER", change_page.bind(-1))
	_page_label = _label(nav, "", 12, "muted")
	_page_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_page_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_older = _button(nav, "OLDER >", change_page.bind(1))
	_label(self, "OBSERVED TRANSITIONS / STATION TIME / LAST 128 EVENTS", 11, "muted")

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
		row.value.add_theme_color_override("font_color", Palettes.color(palette_id, "warning" if item.severity > 0 else "accent"))
		row.detail.text = item.detail if axis != "resilience" else "Normal supply and recovery readiness"
	_metrics.text = "GEN SHORTFALL     %.1f kW\nA CONNECTED       %.1f kWh\nB CONNECTED       %.1f kWh\nA / B ISOLATED    %.1f / %.1f kWh\nALTERNATE CAND.   %d\nCTRL / BUFFER     %.0f / %.0f%%\nDIESEL FUEL       %.0f%%" % [
		report.generation_shortfall_kw, report.usable_kwh.A, report.usable_kwh.B,
		report.isolated_kwh.A, report.isolated_kwh.B, report.alternate_count,
		report.control_soc * 100.0, report.buffer_soc * 100.0, report.fuel_pct]
	_issues.text = "NO RESILIENCE RESTRICTIONS" if report.issues.is_empty() else " / ".join(report.issues)
	if events != _events or _page_label.text.is_empty():
		_events = events
		_page = mini(_page, _last_page())
		_sync_events()

func _last_page() -> int:
	return maxi(0, ceili(float(_events.size()) / ROWS) - 1)

func can_page(direction: int) -> bool:
	return _page + direction >= 0 and _page + direction <= _last_page()

func change_page(direction: int) -> void:
	if can_page(direction):
		_page += direction
		_sync_events()

func _sync_events() -> void:
	var epoch := Time.get_unix_time_from_datetime_string(State.SCENARIO_EPOCH)
	for i in range(ROWS):
		var row := _rows[i]
		var index := _events.size() - 1 - _page * ROWS - i
		if index < 0:
			row.text = "NO OBSERVED TRANSITIONS" if i == 0 and _events.is_empty() else ""
			row.add_theme_color_override("font_color", Palettes.color(palette_id, "muted"))
			continue
		var event: Dictionary = _events[index]
		var stamp := Time.get_datetime_dict_from_unix_time(epoch + int(event.scenario_seconds))
		row.text = "%02d-%02d %02d:%02d:%02d  [%s] %s / %s\n    %s > %s" % [
			stamp.month, stamp.day, stamp.hour, stamp.minute, stamp.second,
			Diagnostics.glyph(event.severity), event.target, event.channel, event.previous, event.value]
		row.add_theme_color_override("font_color", Palettes.color(palette_id, "warning" if event.severity > 0 else "text"))
	_page_label.text = "%02d / %02d" % [_page + 1, _last_page() + 1]
	_newer.disabled = not can_page(-1)
	_older.disabled = not can_page(1)
	pages_changed.emit()
