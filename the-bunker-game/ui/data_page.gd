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
const FILTERS := ["DOCUMENTS", "CORRESPONDENCE", "SOFTWARE", "MEDIA", "INFRASTRUCTURE", "ENVIRONMENTAL"]
const BINDER_NAMES := {"DOCUMENTS": "MANUALS", "CORRESPONDENCE": "MESSAGES", "SOFTWARE": "SOFTWARE", "MEDIA": "MEDIA", "INFRASTRUCTURE": "DIRECTORY", "ENVIRONMENTAL": "RESEARCH"}
const BINDER_CODES := {"DOCUMENTS": "MNL", "CORRESPONDENCE": "MSG", "SOFTWARE": "PKG", "MEDIA": "AV", "INFRASTRUCTURE": "NET", "ENVIRONMENTAL": "SCI"}

var palette_id: String
var revision := -1
var category := ""
var active_pane := "generated"
var generated_id := ""
var library_id := ""
var generated_page := 0
var library_page := 0
var _generated: Array[Dictionary] = []
var _library: Array[Dictionary] = []
var _groups: Dictionary = {}
var _generated_rows: Array[Button] = []
var _generated_open: CommandButton
var _generated_prev: CommandButton
var _generated_next: CommandButton
var _generated_summary: Label
var _library_summary: Label
var _dashboard: VBoxContainer
var _browser: VBoxContainer
var _dashboard_total: Label
var _dashboard_unread: Label
var _unread_total := 0
var _last_clicked_row: CommandButton
var _last_clicked_id := ""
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
	category = position.get("category", "")
	if category not in FILTERS:
		category = ""
	active_pane = position.get("pane", "generated")
	generated_id = position.get("generated_id", "")
	library_id = position.get("library_id", "")
	generated_page = maxi(0, int(position.get("generated_page", 0)))
	library_page = maxi(0, int(position.get("library_page", 0)))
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
	if workspace == "ARCHIVE":
		_build_archive_header()
		return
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

func _build_archive_header() -> void:
	var header := _panel(self)
	header.get_parent().custom_minimum_size.y = 38
	var top := HBoxContainer.new()
	header.add_child(top)
	_label(top, "DATA", 20, "text_bright").size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	for name in ["ARCHIVE", "SOFTWARE"]:
		var button := _button(top, name, _request_workspace.bind(name))
		button.custom_minimum_size.x = 94
		button.toggle_mode = true
		button.set_pressed_no_signal(workspace == name)
		_style_selection(button, workspace == name)
		_workspace_buttons[name] = button
	_summary = _label(top, "", 12, "accent")
	_summary.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_header_counts = _label(top, "", 12, "text_bright")
	_header_counts.size_flags_horizontal = Control.SIZE_SHRINK_END
	if viewer_id.is_empty():
		_header_sort = _button(top, "SORT: TIME", toggle_sort)
		_header_sort.custom_minimum_size.x = 100
	else:
		_index_button = _button(top, "RECORD INDEX", _request_index)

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
	if not viewer_id.is_empty():
		_build_viewer(self)
		return
	_build_archive()

func _build_archive() -> void:
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 6)
	add_child(body)
	var left := _panel(body, true)
	left.get_parent().size_flags_stretch_ratio = 1.0
	_label(left, "// INFORMATION REGISTER", 12, "accent")
	_generated_summary = _label(left, "", 11, "muted")
	for i in range(ROWS):
		var row := _record_button(left, "generated")
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_generated_rows.append(row)
	var generated_actions := HBoxContainer.new()
	left.add_child(generated_actions)
	_generated_prev = _action_button(generated_actions, "PREV", _page_pane.bind("generated", -1))
	_generated_next = _action_button(generated_actions, "NEXT", _page_pane.bind("generated", 1))
	_generated_open = _action_button(generated_actions, "OPEN", _open_pane.bind("generated"))
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 2.0
	body.add_child(right)
	var shelf := _panel(right)
	_label(shelf, "// TECHNICAL LIBRARY", 12, "accent")
	var binders := HBoxContainer.new()
	binders.add_theme_constant_override("separation", 3)
	shelf.add_child(binders)
	for name in FILTERS:
		var button := CommandButton.new()
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(42, 72)
		button.add_theme_font_size_override("font_size", 11)
		button.set_command_binding(["binder", name])
		button.command_pressed.connect(set_category.bind(name))
		binders.add_child(button)
		_categories[name] = button
	var shelf_space := Control.new()
	shelf_space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	binders.add_child(shelf_space)
	var contents := _panel(right, true)
	contents.gui_input.connect(_empty_contents_input)
	_library_summary = _label(contents, "", 12, "accent")
	_library_summary.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dashboard = VBoxContainer.new()
	_dashboard.size_flags_vertical = Control.SIZE_EXPAND_FILL
	contents.add_child(_dashboard)
	_dashboard_total = _label(_dashboard, "", 22, "text_bright")
	_dashboard_unread = _label(_dashboard, "", 16, "accent")
	_browser = VBoxContainer.new()
	_browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
	contents.add_child(_browser)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_browser.add_child(grid)
	for i in range(ROWS):
		var item := _record_button(grid, "library")
		item.custom_minimum_size.y = 44
		item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		item.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_rows.append(item)
	var footer := HBoxContainer.new()
	_browser.add_child(footer)
	_metadata = _label(footer, "", 11, "muted")
	_metadata.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_newer = _action_button(footer, "PREV", _page_pane.bind("library", -1))
	_older = _action_button(footer, "NEXT", _page_pane.bind("library", 1))
	_open = _action_button(footer, "OPEN", _open_pane.bind("library"))
	_browser.gui_input.connect(_empty_contents_input)
	grid.gui_input.connect(_empty_contents_input)

func _record_button(parent: Control, pane: String) -> CommandButton:
	var row := CommandButton.new()
	row.focus_mode = Control.FOCUS_NONE
	row.alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_theme_font_size_override("font_size", 12)
	row.gui_input.connect(_record_input.bind(row))
	row.command_pressed.connect(_choose_record.bind(row, pane))
	parent.add_child(row)
	return row

func _action_button(parent: Control, caption: String, callback: Callable) -> CommandButton:
	var button := CommandButton.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 11)
	button.command_pressed.connect(callback)
	parent.add_child(button)
	return button

func _empty_contents_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		library_id = ""
		_reset_double_click()
		_sync_register()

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
		_sync_viewer()
	else:
		_sync_register()

# Partition detached metadata once per publication. Preserve unchanged
# visible collections, including their order, across unrelated revisions.
func _index_publication() -> void:
	_records_by_id = {}
	var groups: Dictionary = {}
	var generated: Array[Dictionary] = []
	_category_counts = {}
	_unread_total = 0
	for name in FILTERS:
		groups[name] = []
		_category_counts[name] = 0
	for record in _records:
		_records_by_id[record.id] = record
		if not record.routine and not record.read:
			_unread_total += 1
		if record.authored:
			if groups.has(record.category):
				groups[record.category].append(record)
				_category_counts[record.category] += 1
		else:
			generated.append(record)
	if generated != _generated:
		_generated = generated
	for name in FILTERS:
		if groups[name] != _groups.get(name, []):
			_groups[name] = groups[name]
		elif not _groups.has(name):
			_groups[name] = []
	_header_caption = "TOTAL %02d   UNREAD %02d" % [_records.size(), _unread_total]
	_software_examples_available = bool(_records_by_id.get("sample.software.v1", {}).get("sample", false))

func position() -> Dictionary:
	if workspace == "SOFTWARE":
		return {"software_selection": software_selection}
	return {"category": category, "pane": active_pane, "generated_id": generated_id,
		"library_id": library_id, "generated_page": generated_page, "library_page": library_page,
		"newest_first": newest_first,
		"scroll": _viewer_scroll.scroll_vertical if is_instance_valid(_viewer_scroll) else 0}

func _sync_visible() -> void:
	var source: Array = _groups.get(category, [])
	var key: Array = [category, newest_first, source]
	if key == _visible_key:
		return
	_visible_key = key
	_library = []
	_library.assign(source)
	if not newest_first:
		_library.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var comparison: int = String(a.title).nocasecmp_to(String(b.title))
			return a.id < b.id if comparison == 0 else comparison < 0)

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

func _reset_double_click() -> void:
	_last_clicked_row = null
	_last_clicked_id = ""

func _record_input(event: InputEvent, row: CommandButton) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var id: String = row.get_meta("record_id", "")
		row.set_meta("double_id", id if event.double_click and row == _last_clicked_row and id == _last_clicked_id and not row.disabled else "")

func _choose_record(row: CommandButton, pane: String) -> void:
	var id: String = row.get_meta("record_id", "")
	if id.is_empty() or not _records_by_id.has(id):
		return
	var double_open: bool = row.get_meta("double_id", "") == id and row == _last_clicked_row and id == _last_clicked_id
	row.set_meta("double_id", "")
	active_pane = pane
	if pane == "generated":
		generated_id = id
	else:
		library_id = id
	_sync_register()
	_last_clicked_row = row
	_last_clicked_id = id
	if double_open:
		_open_pane(pane)

func _sync_categories() -> void:
	for name in FILTERS:
		var button: Button = _categories[name]
		var caption := "%s\n%02d\n○" % [BINDER_CODES[name], _category_counts.get(name, 0)]
		if button.text != caption:
			button.text = caption
		button.tooltip_text = BINDER_NAMES[name]
		_style_selection(button, category == name)

func _sync_register() -> void:
	_sync_header_counts()
	_sync_categories()
	_sync_visible()
	# Reentry may originate from an exact remote record on a later page.
	if revision >= 0 and not library_id.is_empty() and not category.is_empty():
		var selected_at := _find_record(_library, library_id)
		if selected_at >= 0:
			library_page = floori(selected_at / float(ROWS))
	_dashboard.visible = category.is_empty()
	_browser.visible = not category.is_empty()
	_set_label_text(_dashboard_total, "TOTAL RECORDS   %02d" % _records.size())
	_set_label_text(_dashboard_unread, "UNREAD          %02d" % _unread_total)
	_set_label_text(_library_summary, "// INFORMATION OVERVIEW" if category.is_empty() else "// " + BINDER_NAMES[category])
	_header_sort.text = "SORT: TIME" if newest_first else "SORT: NAME"
	_header_sort.disabled = category.is_empty()
	generated_page = _sync_pane("generated", _generated, _generated_rows, generated_page, _generated_prev, _generated_next, _generated_open)
	library_page = _sync_pane("library", _library, _rows, library_page, _newer, _older, _open)
	_set_label_text(_generated_summary, "%02d RECORDS / PAGE %02d" % [_generated.size(), generated_page + 1])
	var entry: Dictionary = _records_by_id.get(library_id, {})
	_set_label_text(_metadata, "%02d RECORDS" % _library.size() if entry.is_empty() else String(entry.title))
	_visible = _generated if active_pane == "generated" else _library
	selected_id = generated_id if active_pane == "generated" else library_id
	_index = _find_record(_visible, selected_id)
	slots_changed.emit()

func _find_record(records: Array[Dictionary], id: String) -> int:
	for i in range(records.size()):
		if records[i].id == id:
			return i
	return -1

func _sync_pane(pane: String, records: Array[Dictionary], rows: Array[Button], page_number: int,
		prev: CommandButton, next: CommandButton, open: CommandButton) -> int:
	var id := generated_id if pane == "generated" else library_id
	if _find_record(records, id) < 0:
		id = ""
	if pane == "generated":
		generated_id = id
	else:
		library_id = id
	page_number = clampi(page_number, 0, maxi(0, ceili(records.size() / float(ROWS)) - 1))
	for i in range(rows.size()):
		var row: CommandButton = rows[i]
		var at := page_number * ROWS + i
		var record: Dictionary = records[at] if at < records.size() else {}
		var target: String = record.get("id", "")
		if row.get_meta("record_id", "") != target:
			if row == _last_clicked_row:
				_reset_double_click()
			row.set_meta("double_id", "")
			row.set_meta("record_id", target)
		row.set_command_binding([] if target.is_empty() else ["select", pane, target])
		row.disabled = target.is_empty()
		var caption := "—"
		if not record.is_empty():
			caption = "%s\n%s%s" % [_stamp(record.received_at) if pane == "generated" else _state_text(record), record.title, " / SAMPLE" if record.sample else ""]
		if row.text != caption:
			row.text = caption
		row.tooltip_text = record.get("title", "")
		_style_selection(row, not target.is_empty() and target == id and pane == active_pane)
	prev.disabled = page_number == 0
	next.disabled = (page_number + 1) * ROWS >= records.size()
	prev.set_command_binding([] if prev.disabled else ["page", pane, category if pane == "library" else "", page_number, -1])
	next.set_command_binding([] if next.disabled else ["page", pane, category if pane == "library" else "", page_number, 1])
	var at := _find_record(records, id)
	open.disabled = at < 0 or floori(at / float(ROWS)) != page_number
	open.set_command_binding([] if open.disabled else ["open", pane, id])
	return page_number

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
	if workspace != "ARCHIVE" or not viewer_id.is_empty() or (not name.is_empty() and name not in FILTERS):
		return
	category = "" if name == category else name
	active_pane = "generated" if category.is_empty() else "library"
	library_id = ""
	library_page = 0
	_reset_double_click()
	_sync_register()

func close_binder() -> bool:
	if category.is_empty() or not viewer_id.is_empty() or workspace != "ARCHIVE":
		return false
	set_category("")
	return true

func select_record(id: String) -> void:
	var record: Dictionary = _records_by_id.get(id, {})
	if record.is_empty() or not viewer_id.is_empty():
		return
	if record.authored:
		if record.category != category:
			return
		var at := _find_record(_library, id)
		if at < 0:
			return
		active_pane = "library"
		library_id = id
		library_page = floori(at / float(ROWS))
	else:
		var at := _find_record(_generated, id)
		if at < 0:
			return
		active_pane = "generated"
		generated_id = id
		generated_page = floori(at / float(ROWS))
	_reset_double_click()
	_sync_register()

func move_selection(direction: int) -> void:
	if not _visible.is_empty():
		select_record(_visible[clampi(_index + direction, 0, _visible.size() - 1)].id)

func _page_pane(pane: String, direction: int) -> void:
	active_pane = pane
	if pane == "generated":
		generated_page += direction
		generated_id = ""
	else:
		library_page += direction
		library_id = ""
	_reset_double_click()
	_sync_register()

func change_page(direction: int) -> void:
	_page_pane(active_pane, direction)

func toggle_sort() -> void:
	if category.is_empty() or not viewer_id.is_empty():
		return
	newest_first = not newest_first
	_reset_double_click()
	_sync_visible()
	var at := _find_record(_library, library_id)
	library_page = floori(at / float(ROWS)) if at >= 0 else 0
	_sync_register()

func _open_pane(pane: String) -> void:
	var id := generated_id if pane == "generated" else library_id
	var button := _generated_open if pane == "generated" else _open
	if workspace == "ARCHIVE" and viewer_id.is_empty() and not button.disabled and _records_by_id.has(id):
		active_pane = pane
		open_requested.emit(id)

func open_selected() -> void:
	_open_pane(active_pane)

func command_slots() -> Dictionary:
	var slots := {}
	if workspace != "ARCHIVE" or not viewer_id.is_empty():
		return slots
	var prev := _generated_prev if active_pane == "generated" else _newer
	var next := _generated_next if active_pane == "generated" else _older
	var open := _generated_open if active_pane == "generated" else _open
	if _index > 0:
		slots[0] = ["PREV", "prev"]
	if _index + 1 < _visible.size():
		slots[1] = ["NEXT", "next"]
	if not open.disabled:
		slots[2] = ["OPEN", "open"]
	if not prev.disabled:
		slots[3] = ["PREV PAGE", "page_prev"]
	if not next.disabled:
		slots[4] = ["NEXT PAGE", "page_next"]
	if not category.is_empty():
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
