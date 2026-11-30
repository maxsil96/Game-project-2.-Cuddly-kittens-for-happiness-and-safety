extends VBoxContainer
## Active alert register, with fixed row window and complete scrollable detail.
signal selection_changed
signal inspect_requested(destination: Dictionary)
const Bar = preload("res://ui/alert_bar.gd")
const Alerts = preload("res://simulation/station_alerts.gd")
const Palettes = preload("res://ui/palettes.gd")
const CommandButton = preload("res://ui/command_button.gd")
const ROWS := 6
const State = preload("res://simulation/station_state.gd")
var palette_id: String
var _records: Array[Dictionary] = []
var _selected := ""
var _index := -1
var _rows: Array[Button] = []
var _summary: Label
var _detail: Label
var _scroll: ScrollContainer
var _inspect: CommandButton
var _prev: Button
var _next: Button
var _can_inspect: Callable

func _init(palette: String, can_inspect: Callable) -> void:
	palette_id = palette
	_can_inspect = can_inspect

func _ready() -> void:
	add_theme_constant_override("separation", 5)
	_summary = Label.new()
	_summary.add_theme_font_size_override("font_size", 17)
	add_child(_summary)
	var header := Label.new()
	header.text = "SEVERITY   FIRST SEEN          SOURCE / CONDITION"
	header.add_theme_font_size_override("font_size", 12)
	header.add_theme_color_override("font_color", Palettes.color(palette_id, "muted"))
	add_child(header)
	for i in range(ROWS):
		var button := Button.new()
		button.custom_minimum_size.y = 29
		button.focus_mode = Control.FOCUS_NONE
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.add_theme_font_size_override("font_size", 13)
		button.pressed.connect(_choose_row.bind(i))
		add_child(button)
		_rows.append(button)
	var navigation := HBoxContainer.new()
	add_child(navigation)
	_prev = _button(navigation, "PREV PAGE", func() -> void: change_page(-1))
	_next = _button(navigation, "NEXT PAGE", func() -> void: change_page(1))
	_inspect = CommandButton.new()
	_inspect.text = "INSPECT"
	_inspect.focus_mode = Control.FOCUS_NONE
	_inspect.command_pressed.connect(inspect)
	navigation.add_child(_inspect)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_scroll)
	_detail = Label.new()
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.add_theme_font_size_override("font_size", 14)
	_scroll.add_child(_detail)
	_scroll.get_v_scroll_bar().changed.connect(func() -> void: selection_changed.emit())
	_scroll.get_v_scroll_bar().value_changed.connect(func(_value: float) -> void: selection_changed.emit())
	_sync()

func _button(parent: Control, caption: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(callback)
	parent.add_child(button)
	return button

func refresh(records: Array[Dictionary]) -> void:
	var visible: Array[Dictionary] = []
	for record in records:
		var item := record.duplicate(true)
		# Last confirmation is meaningful in the stale state, not a live clock.
		if item.observation == Alerts.Observation.CONFIRMED:
			item.erase("last_confirmed_at")
		visible.append(item)
	if visible == _records:
		return
	var prior := _index
	_records = visible
	_index = -1
	for i in range(_records.size()):
		if _records[i].key == _selected:
			_index = i
			break
	if _index < 0 and not _records.is_empty():
		_index = clampi(prior, 0, _records.size() - 1)
	_sync()

func selected_key() -> String:
	return _selected

func select_key(key: String) -> void:
	for i in range(_records.size()):
		if _records[i].key == key:
			_index = i
			_sync()
			return

func can_move(delta: int) -> bool:
	return _index >= 0 and _index + signi(delta) >= 0 and _index + signi(delta) < _records.size()

func move(delta: int) -> void:
	if can_move(delta):
		_index = clampi(_index + delta, 0, _records.size() - 1)
		_sync()

func _page_start() -> int:
	return floori(float(maxi(0, _index)) / ROWS) * ROWS

func can_page(direction: int) -> bool:
	var start := _page_start() + direction * ROWS
	return start >= 0 and start < _records.size()

func change_page(direction: int) -> void:
	if can_page(direction):
		_index = _page_start() + direction * ROWS
		_sync()

func _choose_row(row: int) -> void:
	var i := _page_start() + row
	if i < _records.size():
		_index = i
		_sync()

func can_inspect() -> bool:
	return _index >= 0 and _can_inspect.is_valid() and _can_inspect.call(_records[_index].destination)

func inspection_binding() -> Array:
	if not can_inspect():
		return []
	var record := _records[_index]
	return [record.key, record.raised_at, record.destination]

func inspect() -> void:
	if can_inspect():
		inspect_requested.emit(_records[_index].destination.duplicate(true))

func can_scroll(direction: int) -> bool:
	var scrollbar := _scroll.get_v_scroll_bar()
	return scrollbar.value > scrollbar.min_value if direction < 0 else scrollbar.value < scrollbar.max_value - scrollbar.page - 0.5

func scroll_detail(direction: int) -> void:
	_scroll.scroll_vertical += direction * maxi(24, int(_scroll.size.y) - 24)

static func _stamp(seconds: int) -> String:
	var date := Time.get_datetime_dict_from_unix_time(Time.get_unix_time_from_datetime_string(State.SCENARIO_EPOCH) + seconds)
	return "%02d-%02d %02d:%02d:%02d" % [date.month, date.day, date.hour, date.minute, date.second]

func _sync() -> void:
	var prior_key := _selected
	_selected = _records[_index].key if _index >= 0 else ""
	var start := _page_start()
	_summary.text = "%02d ACTIVE CONDITIONS  //  %02d-%02d OF %02d" % [_records.size(), start + 1 if _index >= 0 else 0, mini(start + ROWS, _records.size()), _records.size()]
	for row in range(ROWS):
		var button := _rows[row]
		var i := start + row
		button.disabled = i >= _records.size()
		if button.disabled:
			button.text = "—"
			button.tooltip_text = ""
			continue
		var item := _records[i]
		var color := Bar.severity_color(palette_id, item.severity)
		button.text = "%-8s  %s  %s / %s" % [Bar.severity_name(item.severity), _stamp(item.raised_at), item.source.to_upper(), Bar.caption(item)]
		button.tooltip_text = item.caption
		for role in ["font_color", "font_hover_color", "font_pressed_color"]:
			button.add_theme_color_override(role, color)
		button.add_theme_stylebox_override("normal", Palettes.style(palette_id, "active_bg" if i == _index else "panel", "accent" if i == _index else "border"))
	_prev.disabled = not can_page(-1)
	_next.disabled = not can_page(1)
	var binding := inspection_binding()
	_inspect.set_command_binding(binding)
	_inspect.disabled = binding.is_empty()
	if _index < 0:
		_detail.text = "NO ACTIVE ALERTS"
	else:
		var item := _records[_index]
		var quality := "STALE / LAST CONFIRMED " + _stamp(item.last_confirmed_at) if item.observation == Alerts.Observation.STALE else "CONFIRMED"
		_detail.text = "%s / %s\nSOURCE: %s    EQUIPMENT: %s\nFIRST SEEN: %s    SEVERITY CHANGED: %s\n%s\n\n%s\n\n%s" % [Bar.severity_name(item.severity), item.caption, item.source.to_upper(), item.equipment_id if not item.equipment_id.is_empty() else "—", _stamp(item.raised_at), _stamp(item.severity_changed_at), quality, item.description, "INSPECTION AVAILABLE" if can_inspect() else "NO INSPECTION DESTINATION"]
	if prior_key != _selected:
		_scroll.scroll_vertical = 0
	selection_changed.emit()
