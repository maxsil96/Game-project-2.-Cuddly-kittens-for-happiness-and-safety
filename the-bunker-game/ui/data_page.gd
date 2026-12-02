extends VBoxContainer
## Detached local archive presentation; OPEN and validated double-click request a read transition.
signal slots_changed
signal open_requested(id: String)
const Palettes = preload("res://ui/palettes.gd")
const CommandButton = preload("res://ui/command_button.gd")
const ROWS := 7
const FILTERS := ["ALL", "ROUTINE", "ENVIRONMENTAL", "INFRASTRUCTURE", "SOFTWARE", "CORRESPONDENCE", "DOCUMENTS"]

var palette_id: String
var revision := -1
var category := "ALL"
var selected_id := ""
var viewer_id := ""
var newest_first := true
var _records: Array[Dictionary] = []
var _visible: Array[Dictionary] = []
var _index := -1
var _rows: Array[Button] = []
var _categories: Dictionary = {}
var _summary: Label
var _metadata: Label
var _open: CommandButton
var _older: Button
var _newer: Button
var _sort: Button
var _viewer_title: Label
var _viewer_meta: Label
var _viewer_body: Label
var _viewer_scroll: ScrollContainer
var _initial_scroll := 0
var _header_counts: Label
var _header_mode: Label
var _last_row_id := ""
var _last_row_index := -1
var _header_sort: Button

func _init(palette: String, position: Dictionary = {}, view_id: String = "") -> void:
	palette_id = palette
	category = position.get("category", "ALL")
	if category not in FILTERS:
		category = "ALL"
	selected_id = position.get("selection", "")
	newest_first = position.get("newest_first", true)
	viewer_id = view_id
	_initial_scroll = int(position.get("scroll", 0))

func _label(parent: Control, caption: String, pixels: int, role: String) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", Palettes.color(palette_id, role))
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(label)
	return label

func _button(parent: Control, caption: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 12)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button

func _panel(parent: Control, expand: bool = false) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Palettes.style(palette_id, "background", "border_bright"))
	if expand:
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 4)
	panel.add_child(stack)
	return stack

func _build_header() -> void:
	var header := _panel(self)
	var top := HBoxContainer.new()
	header.add_child(top)
	_label(top, "DATA", 22, "text_bright").size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_header_mode = _label(top, "// LOCAL ARCHIVE" if viewer_id.is_empty() else "// RECORD READER", 14, "accent")
	_header_mode.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(spacer)
	_header_counts = _label(top, "", 12, "text_bright")
	_header_counts.size_flags_horizontal = Control.SIZE_SHRINK_END
	var lower := HBoxContainer.new()
	header.add_child(lower)
	_label(lower, "MERIDIAN / LOCAL RECORDS", 11, "muted")
	_summary = _label(lower, "", 12, "accent")
	_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if viewer_id.is_empty():
		_header_sort = _button(lower, "NEWEST FIRST", toggle_sort)
		_header_sort.custom_minimum_size.x = 130
	else:
		_label(lower, "LOCAL VIEW", 11, "muted").horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

func _ready() -> void:
	add_theme_constant_override("separation", 6)
	_build_header()
	if not viewer_id.is_empty():
		_build_viewer()
		return
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	add_child(body)
	var sidebar := _panel(body)
	sidebar.get_parent().custom_minimum_size.x = 182
	_label(sidebar, "// DIRECTORY", 12, "accent")
	for name in FILTERS:
		var button := _button(sidebar, name, set_category.bind(name))
		button.custom_minimum_size.y = 31
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.toggle_mode = true
		_categories[name] = button
	var register := _panel(body, true)
	register.add_theme_constant_override("separation", 3)
	_label(register, "// RECORD INDEX", 12, "accent")
	_label(register, "  RECEIVED        STATE      TITLE", 12, "muted")
	for i in range(ROWS):
		var row := CommandButton.new()
		row.focus_mode = Control.FOCUS_NONE
		row.custom_minimum_size.y = 30
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_theme_font_size_override("font_size", 13)
		row.gui_input.connect(_row_input.bind(i))
		row.command_pressed.connect(_choose_row.bind(i))
		register.add_child(row)
		_rows.append(row)
	var actions := HBoxContainer.new()
	register.add_child(actions)
	_newer = _button(actions, "PREV PAGE", change_page.bind(-1))
	_older = _button(actions, "NEXT PAGE", change_page.bind(1))
	_sort = _header_sort
	_open = CommandButton.new()
	_open.text = "OPEN RECORD"
	_open.focus_mode = Control.FOCUS_NONE
	_open.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_open.command_pressed.connect(open_selected)
	actions.add_child(_open)
	var metadata := _panel(self)
	_label(metadata, "// SELECTED RECORD", 11, "accent")
	_metadata = _label(metadata, "", 12, "text")
	_metadata.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_metadata.max_lines_visible = 3
	_sync_register()

func _build_viewer() -> void:
	var record_panel := _panel(self, true)
	_viewer_title = _label(record_panel, "", 20, "text_bright")
	_viewer_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_viewer_meta = _label(record_panel, "", 12, "muted")
	_viewer_meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	record_panel.add_child(HSeparator.new())
	_viewer_scroll = ScrollContainer.new()
	_viewer_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_viewer_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	record_panel.add_child(_viewer_scroll)
	_viewer_body = _label(_viewer_scroll, "", 15, "text")
	_viewer_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_restore_scroll.call_deferred()

func _restore_scroll() -> void:
	if is_instance_valid(_viewer_scroll):
		_viewer_scroll.scroll_vertical = _initial_scroll

func _stamp(seconds: int) -> String:
	if seconds < 0:
		return "—"
	return "T+%03d:%02d:%02d" % [floori(seconds / 3600.0), floori(seconds / 60.0) % 60, seconds % 60]

func refresh(records: Array[Dictionary], current_revision: int) -> void:
	if revision == current_revision:
		return
	revision = current_revision
	_records = records
	if not viewer_id.is_empty():
		_sync_header_counts()
		_sync_viewer()
	else:
		_sync_register()

func position() -> Dictionary:
	return {"category": category, "selection": selected_id, "newest_first": newest_first,
		"scroll": _viewer_scroll.scroll_vertical if is_instance_valid(_viewer_scroll) else 0}

func _matches_category(record: Dictionary, filter: String) -> bool:
	if record.routine:
		return filter == "ROUTINE"
	return filter == "ALL" or record.category == filter

func _filtered() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for record in _records:
		if _matches_category(record, category):
			result.append(record)
	if not newest_first:
		result.reverse()
	return result

func _state_text(record: Dictionary) -> String:
	return "ROUTINE" if record.routine else ("READ" if record.read else "UNREAD")

func _sync_header_counts() -> void:
	var docs := 0
	var unread := 0
	var routine := 0
	for record in _records:
		if record.routine:
			routine += 1
		else:
			docs += 1
			if not record.read:
				unread += 1
	_header_counts.text = "DOCS %02d   UNREAD %02d   ROUTINE %02d" % [docs, unread, routine]

func _style_selection(button: Button, selected: bool) -> void:
	if button.has_meta("archive_selected") and button.get_meta("archive_selected") == selected:
		return
	button.set_meta("archive_selected", selected)
	var normal := Palettes.style(palette_id, "text_bright" if selected else "background", "accent" if selected else "border")
	var hover := Palettes.style(palette_id, "text_bright" if selected else "panel_alt", "accent")
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", normal if selected else hover)
	button.add_theme_stylebox_override("hover_pressed", normal if selected else hover)
	for role in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(role, Palettes.color(palette_id, "background" if selected else "text_bright"))

func _bind_row(row: CommandButton, id: String, index: int) -> void:
	if String(row.get_meta("record_id", "")) != id:
		if _last_row_index == index:
			_last_row_index = -1
			_last_row_id = ""
		row.set_meta("double_id", "")
	row.set_meta("record_id", id)
	row.set_command_binding([] if id.is_empty() else ["select", id])

func _row_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var row: CommandButton = _rows[index]
		var id: String = row.get_meta("record_id", "")
		# A double-click is only an extension of a successfully selected
		# identical row. The CommandButton release still validates the binding.
		row.set_meta("double_id", id if event.double_click and not row.disabled and not id.is_empty() and _last_row_id == id and _last_row_index == index else "")

func _sync_register() -> void:
	_sync_header_counts()
	_visible = _filtered()
	_index = -1
	for i in range(_visible.size()):
		if _visible[i].id == selected_id:
			_index = i
			break
	if _index < 0 and not _visible.is_empty():
		_index = 0
	selected_id = _visible[_index].id if _index >= 0 else ""
	var first: int = floori(_index / float(ROWS)) * ROWS if _index >= 0 else 0
	var last: int = mini(first + ROWS, _visible.size())
	_summary.text = "%d–%d / %d RECORDS" % [first + 1 if last > 0 else 0, last, _visible.size()]
	for name in FILTERS:
		var count := 0
		for record in _records:
			if _matches_category(record, name):
				count += 1
		var button: Button = _categories[name]
		button.text = "%s  %d" % ["ALL DOCS" if name == "ALL" else name, count]
		button.set_pressed_no_signal(category == name)
		_style_selection(button, category == name)
	for i in range(ROWS):
		var row = _rows[i]
		var at: int = first + i
		if at >= _visible.size():
			row.text = "—"
			row.disabled = true
			_bind_row(row, "", i)
			_style_selection(row, false)
			continue
		var record: Dictionary = _visible[at]
		row.disabled = false
		row.text = "%s %s  %-8s  %s%s" % [">" if at == _index else " ", _stamp(record.received_at), _state_text(record), record.title, " / SAMPLE" if record.sample else ""]
		row.tooltip_text = record.title
		_bind_row(row, record.id, i)
		_style_selection(row, at == _index)
	_open.disabled = _index < 0
	_open.set_command_binding([] if _index < 0 else ["open", selected_id])
	_newer.disabled = first == 0
	_older.disabled = last == _visible.size()
	_sort.text = "NEWEST FIRST" if newest_first else "OLDEST FIRST"
	_metadata.text = "NO RECORDS IN THIS CATEGORY" if _index < 0 else _metadata_text(_visible[_index])
	slots_changed.emit()

func _metadata_text(record: Dictionary) -> String:
	return "%s / %s / %d SIMULATED B%s\nISSUED %s   RECEIVED %s%s" % [
		record.category, record.source, record.size, " / DEVELOPMENT SAMPLE" if record.sample else "",
		_stamp(record.issued_at), _stamp(record.received_at),
		"   VALID UNTIL " + _stamp(record.valid_until) + " / EXPIRES " + _stamp(record.expires_at) if record.routine else ""]

func _sync_viewer() -> void:
	for record in _records:
		if record.id != viewer_id:
			continue
		_summary.text = record.category + " / " + _state_text(record)
		_viewer_title.text = record.title
		_viewer_meta.text = _metadata_text(record)
		var lines := PackedStringArray()
		for key in record.fields:
			lines.append("%s: %s" % [key, record.fields[key]])
		_viewer_body.text = record.body if not record.body.is_empty() else "\n".join(lines)
		return
	_summary.text = "RECORD EXPIRED / UNAVAILABLE"
	_viewer_title.text = "RECORD NOT RETAINED"
	_viewer_meta.text = "LOCAL ARCHIVE"
	_viewer_body.text = "The selected record is no longer available. Return to the register."

func set_category(name: String) -> void:
	if name not in FILTERS or not viewer_id.is_empty():
		return
	_last_row_id = ""
	_last_row_index = -1
	category = name
	_sync_register()

func select_record(id: String) -> void:
	for record in _visible:
		if record.id == id:
			selected_id = id
			_sync_register()
			return

func _choose_row(index: int) -> void:
	var first: int = floori(_index / float(ROWS)) * ROWS if _index >= 0 else 0
	if first + index < _visible.size():
		var id: String = _visible[first + index].id
		var row: CommandButton = _rows[index]
		var double_open: bool = String(row.get_meta("double_id", "")) == id and _last_row_id == id and _last_row_index == index
		row.set_meta("double_id", "")
		select_record(id)
		_last_row_id = id
		_last_row_index = index
		if double_open:
			open_selected()

func move_selection(direction: int) -> void:
	if _index >= 0:
		select_record(_visible[clampi(_index + direction, 0, _visible.size() - 1)].id)

func change_page(direction: int) -> void:
	if _index >= 0:
		var first: int = floori(_index / float(ROWS)) * ROWS
		select_record(_visible[clampi(first + direction * ROWS, 0, _visible.size() - 1)].id)

func toggle_sort() -> void:
	_last_row_id = ""
	_last_row_index = -1
	newest_first = not newest_first
	_sync_register()

func open_selected() -> void:
	if _index >= 0:
		open_requested.emit(selected_id)

func command_slots() -> Dictionary:
	var slots := {}
	if not viewer_id.is_empty():
		return slots
	if _index > 0:
		slots[0] = ["PREV", "prev"]
	if _index >= 0 and _index + 1 < _visible.size():
		slots[1] = ["NEXT", "next"]
	if _index >= 0:
		slots[2] = ["OPEN", "open"]
	if not _newer.disabled:
		slots[3] = ["PREV PAGE", "page_prev"]
	if not _older.disabled:
		slots[4] = ["NEXT PAGE", "page_next"]
	slots[5] = ["SORT", "sort"]
	return slots

func execute(action: String) -> void:
	match action:
		"prev": move_selection(-1)
		"next": move_selection(1)
		"open": open_selected()
		"page_prev": change_page(-1)
		"page_next": change_page(1)
		"sort": toggle_sort()
