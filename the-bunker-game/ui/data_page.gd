extends VBoxContainer
## Detached local archive presentation; OPEN and validated double-click request a read transition.
signal slots_changed
signal open_requested(id: String)
signal workspace_requested(workspace: String)
signal index_requested
const Palettes = preload("res://ui/palettes.gd")
const CommandButton = preload("res://ui/command_button.gd")
const PresentationResources = preload("res://ui/presentation_resources.gd")
var shared_resources: PresentationResources
# Presentation-only examples, visible only with the explicit DATA SAMPLES fixture.
# These are not installed software, capabilities or runtime model records.
const SOFTWARE_EXAMPLES := {
	"demo.firmware": {"title": "Network control firmware", "kind": "FIRMWARE", "version": "2.04 (EXAMPLE)", "target": "Network processor (example)", "description": "Illustrates equipment-specific control software. Actual installed versions and supported controls will come from the equipment owner."},
	"demo.system": {"title": "Station information services", "kind": "SYSTEM SOFTWARE", "version": "1.08 (EXAMPLE)", "target": "Station services (example)", "description": "Illustrates shared station software. No station capability is installed or enabled by this demonstration."},
	"demo.utility": {"title": "Data decoder", "kind": "UTILITY", "version": "1.00 (EXAMPLE)", "target": "Local records (example)", "description": "Illustrates an operator utility. A future decoder will accept a retained record and appropriate key material. Processing is not implemented."}
}
const ROWS := 7
const FILTERS := ["ALL", "ROUTINE", "ENVIRONMENTAL", "INFRASTRUCTURE", "SOFTWARE", "CORRESPONDENCE", "DOCUMENTS"]

var palette_id: String
var revision := -1
var category := "ALL"
var selected_id := ""
var viewer_id := ""
var workspace := "ARCHIVE"
var software_selection := ""
var _workspace_buttons: Dictionary = {}
var _software_rows: Dictionary = {}
var _software_title: Label
var _software_details: Label
var _software_description: Label
var _index_button: Button
var newest_first := true
var _records: Array[Dictionary] = []
var _viewer_record: Dictionary = {}
var _visible: Array[Dictionary] = []
# Disposable per-publication presentation index; no archive ownership or
# hidden page retention. Entries reference the detached records only.
var _records_by_id: Dictionary = {}
var _category_counts: Dictionary = {}
var _header_caption := ""
var _software_examples_available := false
var _visible_key: Array = []
var _visible_indices: Dictionary = {}
var _viewer_content_key: Array = []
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

func _init(palette: String, position: Dictionary = {}, view_id: String = "", software: bool = false, software_id: String = "") -> void:
	palette_id = palette
	category = position.get("category", "ALL")
	if category not in FILTERS:
		category = "ALL"
	selected_id = position.get("selection", "")
	newest_first = position.get("newest_first", true)
	workspace = "SOFTWARE" if software else "ARCHIVE"
	software_selection = software_id
	viewer_id = view_id if not software else ""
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
	_header_mode = _label(top, "// SOFTWARE MANAGEMENT" if workspace == "SOFTWARE" else "// LOCAL ARCHIVE", 14, "accent")
	_header_mode.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(spacer)
	_header_counts = _label(top, "", 12, "text_bright")
	_header_counts.size_flags_horizontal = Control.SIZE_SHRINK_END
	var lower := HBoxContainer.new()
	header.add_child(lower)
	for name in ["ARCHIVE", "SOFTWARE"]:
		var button := _button(lower, name, _request_workspace.bind(name))
		button.custom_minimum_size.x = 116
		button.toggle_mode = true
		button.set_pressed_no_signal(workspace == name)
		_style_selection(button, workspace == name)
		_workspace_buttons[name] = button
	_summary = _label(lower, "", 12, "accent")
	_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if workspace == "ARCHIVE" and viewer_id.is_empty():
		_header_sort = _button(lower, "NEWEST FIRST", toggle_sort)
		_header_sort.custom_minimum_size.x = 130
	elif workspace == "ARCHIVE":
		_index_button = _button(lower, "RECORD INDEX", _request_index)
		_index_button.custom_minimum_size.x = 130

func _request_workspace(name: String) -> void:
	for key in _workspace_buttons:
		_workspace_buttons[key].set_pressed_no_signal(key == workspace)
	if name != workspace:
		workspace_requested.emit(name)

func _request_index() -> void:
	if workspace == "ARCHIVE" and not viewer_id.is_empty():
		index_requested.emit()

func _ready() -> void:
	if shared_resources == null:
		shared_resources = PresentationResources.new()
	add_theme_constant_override("separation", 6)
	_build_header()
	if workspace == "SOFTWARE":
		_build_software()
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
	if not viewer_id.is_empty():
		_build_viewer(body)
		return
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
	# The controller publishes the first detached snapshot after _ready.
	# Do not clear the remembered selection against an empty placeholder.
	_open.disabled = true

func _build_viewer(parent: Control) -> void:
	var record_panel := _panel(parent, true)
	_label(record_panel, "// RECORD READER", 12, "accent")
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

func _build_software() -> void:
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	add_child(body)
	var register := _panel(body, true)
	register.get_parent().size_flags_stretch_ratio = 1.0
	_label(register, "// INSTALLED SOFTWARE REGISTER", 12, "accent")
	_label(register, "INSTALLED STATE UNAVAILABLE", 13, "muted")
	_label(register, "// DEVELOPMENT EXAMPLES", 12, "accent")
	for id in SOFTWARE_EXAMPLES:
		var item: Dictionary = SOFTWARE_EXAMPLES[id]
		var row := _button(register, "%s / %s" % [item.kind, item.title], select_software.bind(id))
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.custom_minimum_size.y = 36
		row.hide()
		_software_rows[id] = row
	var detail := _panel(body, true)
	detail.get_parent().size_flags_stretch_ratio = 1.2
	_label(detail, "// COMPONENT INSPECTION", 12, "accent")
	_software_title = _label(detail, "", 18, "text_bright")
	_software_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_software_details = _label(detail, "", 12, "muted")
	_software_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.add_child(HSeparator.new())
	_software_description = _label(detail, "", 14, "text")
	_software_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var notice := _panel(self)
	_label(notice, "SOFTWARE REGISTER / INSPECTION ONLY", 12, "accent")
	_label(notice, "Installation, capability management and utility execution are not implemented.", 12, "muted")
	# Preserve remembered selection until the first real snapshot arrives.

func _has_software_examples() -> bool:
	return _software_examples_available

func _sync_software() -> void:
	_sync_header_counts()
	var examples := _has_software_examples()
	if not examples or not SOFTWARE_EXAMPLES.has(software_selection):
		software_selection = "demo.firmware" if examples else ""
	_set_label_text(_summary, "03 EXAMPLES / INSTALLED STATE UNAVAILABLE" if examples else "INSTALLED STATE UNAVAILABLE")
	for id in _software_rows:
		var row: Button = _software_rows[id]
		row.visible = examples
		_style_selection(row, id == software_selection)
	if software_selection.is_empty():
		_set_label_text(_software_title, "NO COMPONENT SELECTED")
		_set_label_text(_software_details, "No owner-reported installed software records are available.")
		_set_label_text(_software_description, "This workspace will display owner-reported software when installation and utility gameplay are implemented.")
	else:
		var item: Dictionary = SOFTWARE_EXAMPLES[software_selection]
		_set_label_text(_software_title, item.title)
		_set_label_text(_software_details, "DEVELOPMENT EXAMPLE / NOT INSTALLED\n%s\nVERSION: %s\nTARGET: %s" % [item.kind, item.version, item.target])
		_set_label_text(_software_description, item.description)
	slots_changed.emit()

func select_software(id: String) -> void:
	if workspace == "SOFTWARE" and _has_software_examples() and SOFTWARE_EXAMPLES.has(id):
		software_selection = id
		_sync_software()

func _restore_scroll() -> void:
	if is_instance_valid(_viewer_scroll):
		_viewer_scroll.scroll_vertical = _initial_scroll

func _stamp(seconds: int) -> String:
	if seconds < 0:
		return "—"
	return "T+%03d:%02d:%02d" % [floori(seconds / 3600.0), floori(seconds / 60.0) % 60, seconds % 60]

func refresh(records: Array[Dictionary], current_revision: int, viewer_record: Dictionary = {}) -> void:
	if revision == current_revision:
		return
	revision = current_revision
	_records = records
	# Only the active reader receives the exact content payload. The index
	# contains metadata for all retained records, not document bodies.
	_viewer_record = viewer_record if not viewer_id.is_empty() and viewer_record.get("id", "") == viewer_id else {}
	_index_publication()
	if workspace == "SOFTWARE":
		_sync_software()
	elif not viewer_id.is_empty():
		_sync_header_counts()
		_sync_categories()
		_sync_viewer()
	else:
		_sync_register()

# Count each retention/category class in one pass on revision change.
# Preserve the authoritative newest-first order (including tie order).
func _index_publication() -> void:
	_records_by_id = {}
	_category_counts = {}
	for name in FILTERS:
		_category_counts[name] = 0
	var unread := 0
	for record in _records:
		_records_by_id[record.id] = record
		if record.routine:
			_category_counts["ROUTINE"] += 1
		else:
			_category_counts["ALL"] += 1
			if record.category in FILTERS and record.category not in ["ALL", "ROUTINE"]:
				_category_counts[record.category] += 1
			if not record.read:
				unread += 1
	_header_caption = "DOCS %02d   UNREAD %02d   ROUTINE %02d" % [_category_counts["ALL"], unread, _category_counts["ROUTINE"]]
	_software_examples_available = bool(_records_by_id.get("sample.software.v1", {}).get("sample", false))
	_visible_key = []

func position() -> Dictionary:
	if workspace == "SOFTWARE":
		return {"software_selection": software_selection}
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

func _sync_visible() -> void:
	var key: Array = [revision, category, newest_first]
	if key == _visible_key:
		return
	_visible_key = key
	_visible = _filtered()
	_visible_indices = {}
	for i in range(_visible.size()):
		_visible_indices[_visible[i].id] = i

func _state_text(record: Dictionary) -> String:
	return "ROUTINE" if record.routine else ("READ" if record.read else "UNREAD")

func _sync_header_counts() -> void:
	_set_label_text(_header_counts, _header_caption)

func _set_label_text(label: Label, value: String) -> void:
	if label.text != value:
		label.text = value

func _selection_style(fill: String, border: String) -> StyleBoxFlat:
	var key := [palette_id, fill, border]
	if not shared_resources.data_styles.has(key):
		shared_resources.data_styles[key] = Palettes.style(palette_id, fill, border)
	return shared_resources.data_styles[key]

func _style_selection(button: Button, selected: bool) -> void:
	if button.has_meta("archive_selected") and button.get_meta("archive_selected") == selected:
		return
	button.set_meta("archive_selected", selected)
	var normal := _selection_style("text_bright" if selected else "background", "accent" if selected else "border")
	var hover := _selection_style("text_bright" if selected else "panel_alt", "accent")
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

func _sync_categories() -> void:
	for name in FILTERS:
		var count: int = _category_counts.get(name, 0)
		var button: Button = _categories[name]
		var caption := "%s  %d" % ["ALL DOCS" if name == "ALL" else name, count]
		if button.text != caption:
			button.text = caption
		if button.button_pressed != (category == name):
			button.set_pressed_no_signal(category == name)
		_style_selection(button, category == name)

func _sync_register() -> void:
	_sync_header_counts()
	_sync_visible()
	_index = _visible_indices.get(selected_id, -1)
	if _index < 0 and not _visible.is_empty():
		_index = 0
	selected_id = _visible[_index].id if _index >= 0 else ""
	var first: int = floori(_index / float(ROWS)) * ROWS if _index >= 0 else 0
	var last: int = mini(first + ROWS, _visible.size())
	_set_label_text(_summary, "%d–%d / %d RECORDS" % [first + 1 if last > 0 else 0, last, _visible.size()])
	_sync_categories()
	for i in range(ROWS):
		var row = _rows[i]
		var at: int = first + i
		if at >= _visible.size():
			if row.text != "—":
				row.text = "—"
			row.disabled = true
			if not row.tooltip_text.is_empty():
				row.tooltip_text = ""
			_bind_row(row, "", i)
			_style_selection(row, false)
			continue
		var record: Dictionary = _visible[at]
		row.disabled = false
		var caption := "%s %s  %-8s  %s%s" % [">" if at == _index else " ", _stamp(record.received_at), _state_text(record), record.title, " / SAMPLE" if record.sample else ""]
		if row.text != caption:
			row.text = caption
		if row.tooltip_text != record.title:
			row.tooltip_text = record.title
		_bind_row(row, record.id, i)
		_style_selection(row, at == _index)
	_open.disabled = _index < 0
	_open.set_command_binding([] if _index < 0 else ["open", selected_id])
	_newer.disabled = first == 0
	_older.disabled = last == _visible.size()
	_sort.text = "NEWEST FIRST" if newest_first else "OLDEST FIRST"
	_set_label_text(_metadata, "NO RECORDS IN THIS CATEGORY" if _index < 0 else _metadata_text(_visible[_index]))
	slots_changed.emit()

func _metadata_text(record: Dictionary) -> String:
	return "%s / %s / %d SIMULATED B%s\nISSUED %s   RECEIVED %s%s" % [
		record.category, record.source, record.size, " / DEVELOPMENT SAMPLE" if record.sample else "",
		_stamp(record.issued_at), _stamp(record.received_at),
		"   VALID UNTIL " + _stamp(record.valid_until) + " / EXPIRES " + _stamp(record.expires_at) if record.routine else ""]

func _sync_viewer() -> void:
	var record: Dictionary = _viewer_record
	if _records_by_id.has(viewer_id) and not record.is_empty():
		_set_label_text(_summary, record.category + " / " + _state_text(record))
		_set_label_text(_viewer_title, record.title)
		_set_label_text(_viewer_meta, _metadata_text(record))
		# Authored bodies take precedence over generated fields, as before.
		# Include field order in the key: it determines the rendered lines.
		var key: Array = ["body", record.body] if not record.body.is_empty() else ["fields", record.fields.keys(), record.fields.values()]
		if key != _viewer_content_key:
			_viewer_content_key = key
			if not record.body.is_empty():
				_set_label_text(_viewer_body, record.body)
			else:
				var lines := PackedStringArray()
				for field in record.fields:
					lines.append("%s: %s" % [field, record.fields[field]])
				_set_label_text(_viewer_body, "\n".join(lines))
		return
	_viewer_content_key = []
	_set_label_text(_summary, "RECORD EXPIRED / UNAVAILABLE")
	_set_label_text(_viewer_title, "RECORD NOT RETAINED")
	_set_label_text(_viewer_meta, "LOCAL ARCHIVE")
	_set_label_text(_viewer_body, "The selected record is no longer available. Return to the register.")

func set_category(name: String) -> void:
	if workspace != "ARCHIVE" or name not in FILTERS:
		return
	_last_row_id = ""
	_last_row_index = -1
	category = name
	if not viewer_id.is_empty():
		selected_id = ""
		_request_index()
		return
	_sync_register()

func select_record(id: String) -> void:
	if _visible_indices.has(id):
		selected_id = id
		_sync_register()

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
	if workspace == "ARCHIVE" and viewer_id.is_empty() and _index >= 0:
		open_requested.emit(selected_id)

func command_slots() -> Dictionary:
	var slots := {}
	if workspace == "SOFTWARE":
		return slots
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
