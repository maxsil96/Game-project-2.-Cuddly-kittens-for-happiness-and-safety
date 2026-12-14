extends VBoxContainer
## Detached local archive presentation; OPEN and validated double-click request a read transition.
signal slots_changed
signal open_requested(id: String)
signal workspace_requested(workspace: String)
signal index_requested
const SoftwareWorkspace = preload("res://ui/software_workspace.gd")
const Palettes = preload("res://ui/palettes.gd")
const CommandButton = preload("res://ui/command_button.gd")
const ArchiveArt = preload("res://ui/instrumentation/archive_art.gd")
const CartridgeButton = preload("res://ui/instrumentation/archive_cartridge_button.gd")
const DataBakeProfile = preload("res://ui/instrumentation/data_baked_profile.gd")
const CompactProfile = preload("res://ui/instrumentation/data_compact_profile.gd")
const CompactReplay = preload("res://ui/instrumentation/data_compact_replay.gd")
const ArchiveMediaPlayer = preload("res://ui/archive_media_player.gd")
const InstrumentDraw = preload("res://ui/instrumentation/instrument_draw.gd")
const PresentationResources = preload("res://ui/presentation_resources.gd")
var shared_resources: PresentationResources
const ROWS := 7
const LIBRARY_ROWS := 12
const LIBRARY_COLUMNS := 4
const FILE_ICON_SIZE := Vector2(38, 38)
const FILE_CELL_SIZE := Vector2(124, 51)
const FILE_TITLE_FONT_SIZE := 11
const REGISTER_TITLE_FONT_SIZE := 12
const REGISTER_DETAIL_FONT_SIZE := 10
const FILE_COLUMN_GAP := 6
const FILE_ROW_GAP := 3
const SOFTWARE_ICON_SIZE := Vector2(40, 31)

const SCROLLBAR_WIDTH := 10
# Match the shared ELECTRICAL instrument header and shell workspace.
const HEADER_HEIGHT := 38.0
const SECTION_GAP := 6
const BINDER_SIZE := Vector2(46, 90)
const BINDER_GAP := 3
const BINDER_SHELF_TARGET := 8
const FILE_ART := {
	"DOCUMENTS": preload("res://assets/illustrations/data_manual.svg"),
	"CORRESPONDENCE": preload("res://assets/illustrations/data_message.svg"),
	"SOFTWARE": preload("res://assets/illustrations/data_package.svg"),
	"MEDIA": preload("res://assets/illustrations/data_media.svg"),
	"INFRASTRUCTURE": preload("res://assets/illustrations/data_directory.svg"),
	"ENVIRONMENTAL": preload("res://assets/illustrations/data_research.svg")
}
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
var _group_versions: Dictionary = {}
var _generated_version := 0
var _library_version := 0
var _generated_indices: Dictionary = {}
var _library_indices: Dictionary = {}
var _pane_keys: Dictionary = {}
var _library_scroll_context: Array = []
var _category_unread: Dictionary = {}
var _generated_rows: Array[Button] = []
var _generated_arrows: Array[CommandButton] = []
# Presentation only: one newest routine report per source, with an
# independently expandable history. Reader/receipt ownership is unchanged.
var _expanded_facilities: Dictionary = {}
var _facility_records: Dictionary = {}
var _facility_heads: Dictionary = {}
var _facility_row_meta: Dictionary = {}
var _generated_projection: Array[Dictionary] = []
var _generated_projection_indices: Dictionary = {}
var _generated_projection_version := 0
var _weather_clock := -1
var _generated_open: CommandButton
var _generated_prev: CommandButton
var _generated_next: CommandButton
var _generated_summary: Label
var _library_summary: Label
var _dashboard: VBoxContainer
var _browser: VBoxContainer
var _dashboard_total: Label
var _dashboard_unread: Label
var _dashboard_generated: Label
var _dashboard_library: Label
var _unread_total := 0
var _last_clicked_row: CommandButton
var _last_clicked_id := ""
var selected_id := ""
var viewer_id := ""
var workspace := "ARCHIVE"
var _software: SoftwareWorkspace
var _software_position: Dictionary
var software_selection: String:
	get:
		return _software.selection() if is_instance_valid(_software) else ""
var _workspace_buttons: Dictionary = {}
var _index_button: CommandButton
var reader_expanded := false
var _reader_expand: CommandButton
var _reader_prev: CommandButton
var _reader_next: CommandButton
var _reader_position: Label
var _reader_status: Label
var _viewer_package_art: TextureRect
var _viewer_heading: HBoxContainer
var _viewer_heading_rule: HSeparator
var _library_summary_rule: HSeparator
var _viewer_body_panel: PanelContainer
var _viewer_body_row: HBoxContainer
var _media_player: ArchiveMediaPlayer
# Main supplies a current-owner check; standalone tests use detached fixture ownership.
var media_record_allowed: Callable
var media_directory_override := ""
var _viewer_overflow_meta: Label
var _initial_browser_scroll := 0
var newest_first := true
var _records: Array[Dictionary] = []
var _viewer_record: Dictionary = {}
var _visible: Array[Dictionary] = []
# Disposable per-publication presentation index; no archive ownership or
# hidden page retention. Entries reference the detached records only.
var _records_by_id: Dictionary = {}
var _category_counts: Dictionary = {}
var _header_caption := ""
var _visible_key: Array = []
var _viewer_content_key: Array = []
var _viewer_sync_key: Array = []
var _index := -1
var _rows: Array[Button] = []
var _categories: Dictionary = {}
var _summary: Label
var _metadata: Label
var _browser_status: Label
var _open: CommandButton
var _older: Button
var _newer: Button
var _viewer_title: Label
var _viewer_meta: Label
var _viewer_body: Label
var _viewer_scroll: ScrollContainer
var _viewer_sender: Label
var _viewer_attachment: CommandButton
var _viewer_attachment_status: Label
var _viewer_footer: VBoxContainer
var _viewer_mode: Label
var _reader_content: VBoxContainer
var _initial_scroll := 0
var _header_counts: Label
var _header_sort: CommandButton
var _archive_header: Control
var _archive_body: HBoxContainer
var _register_frame: PanelContainer
var _shelf_frame: PanelContainer
var _shelf_space: Control
var _contents_space: Control
var _contents_frame: PanelContainer
var _contents_host: Control
var _browser_scroll: ScrollContainer
var _library_grid: GridContainer
var _software_grid := false
var _shelf_counts: Dictionary = {}
var _shelf_summary_keys: Dictionary = {}
var _generated_page_label: Label
var _binder_styles := StyleBoxEmpty.new()
var _cartridge_baking := false
var _cartridge_refresh_pending := false
var _cartridge_active_key: Array = []
var _cartridge_acquisition := {"attempts":0, "releases":0, "last":{}}
var _cartridge_capture_mode := ""
var _cartridge_capture_state: Array = []
var _compact_baking := false
var _compact_key: Array = []
var _compact_replays := {}
var _compact_acquisition := {"attempts":0, "last":{}}
var _compact_refresh_pending := false
var _compact_capture: Array = []

func _init(palette: String, position: Dictionary = {}, view_id: String = "", software: bool = false, software_position: Dictionary = {}) -> void:
	palette_id = palette
	category = position.get("category", "")
	if category not in FILTERS:
		category = ""
	active_pane = position.get("pane", "generated")
	generated_id = position.get("generated_id", "")
	library_id = position.get("library_id", "")
	generated_page = maxi(0, int(position.get("generated_page", 0)))
	for source in position.get("expanded_facilities", []):
		if source is String and not source.is_empty():
			_expanded_facilities[source] = true
	library_page = maxi(0, int(position.get("library_page", 0)))
	newest_first = position.get("newest_first", true)
	workspace = "SOFTWARE" if software else "ARCHIVE"
	_software_position = software_position
	viewer_id = view_id if not software else ""
	_initial_scroll = int(position.get("scroll", 0))
	_initial_browser_scroll = int(position.get("browser_scroll", 0))
	reader_expanded = bool(position.get("expanded", false)) and not viewer_id.is_empty()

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

func _panel(parent: Control, expand: bool = false, bounded: bool = false) -> VBoxContainer:
	var panel := PanelContainer.new()
	# Layout-only archive frames and ordinary panels are immutable,
	# bounded variants owned by the application.
	var key := ["data_panel", palette_id, workspace, bounded]
	if not shared_resources.data_styles.has(key):
		var frame: StyleBoxFlat
		if workspace == "ARCHIVE":
			frame = StyleBoxFlat.new()
			frame.bg_color = Color.TRANSPARENT
			frame.content_margin_left = 18 if bounded else 10
			frame.content_margin_right = 18 if bounded else 10
			frame.content_margin_top = 10 if bounded else 5
			frame.content_margin_bottom = 9 if bounded else 5
		else:
			frame = Palettes.style(palette_id, "background", "border_bright")
		shared_resources.data_styles[key] = frame
	panel.add_theme_stylebox_override("panel", shared_resources.data_styles[key])
	if expand:
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 4)
	if bounded:
		# Only the lower archive panel has variable content. A plain Control
		# supplies a local layout boundary so child minimum sizes cannot
		# enlarge the surrounding instrument or shared shell workspace.
		_contents_host = Control.new()
		_contents_host.mouse_filter = Control.MOUSE_FILTER_PASS
		_contents_host.clip_contents = true
		panel.add_child(_contents_host)
		_contents_host.add_child(stack)
		stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	else:
		panel.add_child(stack)
	return stack

func _build_header() -> void:
	# ELECTRICAL's heading is an unboxed 38 px instrument header, with title
	# baseline 17, annotation baseline 32 and a single rule at y = 37.
	_archive_header = Control.new()
	_archive_header.custom_minimum_size.y = HEADER_HEIGHT
	_archive_header.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_archive_header)
	_archive_header.draw.connect(_draw_archive_header)
	_archive_header.resized.connect(_archive_header.queue_redraw)
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_PASS
	top.add_theme_constant_override("separation", SECTION_GAP)
	_archive_header.add_child(top)
	top.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	top.offset_left = 154
	top.offset_top = 1
	top.offset_bottom = -3
	for name in ["ARCHIVE", "SOFTWARE"]:
		var button := _button(top, name, _request_workspace.bind(name))
		button.custom_minimum_size.x = 94
		button.toggle_mode = true
		button.set_pressed_no_signal(workspace == name)
		_skin_archive_command(button, true)
		_workspace_buttons[name] = button
	if workspace == "SOFTWARE":
		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(spacer)
		return
	if not viewer_id.is_empty():
		_reader_expand = _action_button(top, "COLLAPSE" if reader_expanded else "EXPAND", _toggle_reader_expanded)
		_reader_expand.custom_minimum_size.x = 88
	_summary = _label(top, "", 11, "muted")
	_summary.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_header_counts = _label(top, "", 12, "text_bright")
	_header_counts.size_flags_horizontal = Control.SIZE_SHRINK_END
	if viewer_id.is_empty():
		_header_sort = _action_button(top, "SORT: TIME", toggle_sort)
		_header_sort.custom_minimum_size.x = 100
	else:
		_index_button = _action_button(top, "RECORD INDEX", _request_index)
		_index_button.custom_minimum_size.x = 104

func _draw_archive_header() -> void:
	var font: Font = get_theme_default_font()
	_archive_header.draw_string(font, Vector2(0, 17), "DATA", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Palettes.color(palette_id, "text_bright"))
	_archive_header.draw_string(font, Vector2(0, 32), "SOFTWARE MANAGEMENT" if workspace == "SOFTWARE" else "LOCAL ARCHIVE", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Palettes.color(palette_id, "muted"))
	_archive_header.draw_line(Vector2(0, HEADER_HEIGHT - 1), Vector2(_archive_header.size.x, HEADER_HEIGHT - 1), Palettes.color(palette_id, "border"))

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
	var style_key := ["archive_empty_style"]
	if not shared_resources.data_styles.has(style_key):
		shared_resources.data_styles[style_key] = _binder_styles
	_binder_styles = shared_resources.data_styles[style_key]
	add_theme_constant_override("separation", SECTION_GAP)
	_build_header()
	if workspace == "SOFTWARE":
		_software = SoftwareWorkspace.new(palette_id,_software_position)
		_software.view_record.connect(open_requested.emit)
		_software.changed.connect(slots_changed.emit)
		add_child(_software)
		_software.attach_header(_archive_header)
		return
	# Background GUI clicks outside the contents panel close the binder.
	# Interactive controls keep their native input handling.
	mouse_filter = Control.MOUSE_FILTER_STOP
	gui_input.connect(_empty_shelf_input)
	_build_archive()
	_shelf_frame.visibility_changed.connect(_cartridge_shelf_visibility_changed)

func _build_archive() -> void:
	var body := HBoxContainer.new()
	_archive_body = body
	body.mouse_filter = Control.MOUSE_FILTER_PASS
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", SECTION_GAP)
	add_child(body)
	var left := _panel(body, true)
	_register_frame = left.get_parent()
	_register_frame.mouse_filter = Control.MOUSE_FILTER_PASS
	left.mouse_filter = Control.MOUSE_FILTER_PASS
	_register_frame.custom_minimum_size.x = 276
	_register_frame.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_register_frame.draw.connect(_draw_register_housing)
	_register_frame.resized.connect(_register_frame.queue_redraw)
	_label(left, "INFORMATION REGISTER", 12, "text_bright").mouse_filter = Control.MOUSE_FILTER_IGNORE
	_generated_summary = _label(left, "", 10, "muted")
	_generated_summary.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in range(ROWS):
		var row := _record_button(left, "generated")
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row.custom_minimum_size.y = 31
		_style_record_surface(row)
		row.draw.connect(_draw_generated_row.bind(row))
		_generated_rows.append(row)
		# Independent native child hit surface; no extra layout row or
		# replacement of the retained record button. STOP consumes the tap.
		var arrow := CommandButton.new()
		arrow.focus_mode = Control.FOCUS_NONE
		arrow.mouse_filter = Control.MOUSE_FILTER_STOP
		row.add_child(arrow)
		arrow.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
		arrow.offset_left = -27
		arrow.offset_right = -2
		arrow.offset_top = 2
		arrow.offset_bottom = -2
		_style_record_surface(arrow)
		arrow.draw.connect(_draw_facility_arrow.bind(arrow))
		arrow.command_pressed.connect(_toggle_facility_history.bind(arrow))
		arrow.hide()
		_generated_arrows.append(arrow)
	var generated_actions := HBoxContainer.new()
	generated_actions.mouse_filter = Control.MOUSE_FILTER_PASS
	left.add_child(generated_actions)
	_generated_prev = _action_button(generated_actions, "PREV", _page_pane.bind("generated", -1))
	_generated_next = _action_button(generated_actions, "NEXT", _page_pane.bind("generated", 1))
	_generated_open = _action_button(generated_actions, "OPEN", _open_pane.bind("generated"))
	_generated_page_label = _label(generated_actions, "", 10, "muted")
	_generated_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_generated_page_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var right := VBoxContainer.new()
	right.mouse_filter = Control.MOUSE_FILTER_PASS
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 2.0
	right.add_theme_constant_override("separation", SECTION_GAP)
	body.add_child(right)
	right.draw.connect(_draw_library_plate.bind(right))
	right.resized.connect(right.queue_redraw)
	var shelf := _panel(right)
	_shelf_frame = shelf.get_parent()
	# Six real spines, two unmarked future positions, then the live summary.
	_shelf_frame.draw.connect(_draw_shelf_housing)
	_shelf_frame.resized.connect(_shelf_frame.queue_redraw)
	# Blank shelf, including its gutters and unallocated extension, closes
	# the binder. Native binder buttons still consume their own commands.
	_shelf_frame.mouse_filter = Control.MOUSE_FILTER_STOP
	_shelf_frame.gui_input.connect(_empty_shelf_input)
	shelf.mouse_filter = Control.MOUSE_FILTER_PASS
	_label(shelf, "TECHNICAL LIBRARY", 12, "text_bright").mouse_filter = Control.MOUSE_FILTER_IGNORE
	var binders := HBoxContainer.new()
	binders.mouse_filter = Control.MOUSE_FILTER_PASS
	binders.add_theme_constant_override("separation", BINDER_GAP)
	shelf.add_child(binders)
	for name in FILTERS:
		var button := CartridgeButton.new()
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = BINDER_SIZE
		# The spine IS the hit target. No outer button plate, inset icon or
		# caption underneath it. Retain the native validated command path.
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
			button.add_theme_stylebox_override(state, _binder_styles)
		button.set_command_binding(["binder", name, false])
		button.command_pressed.connect(set_category.bind(name))
		binders.add_child(button)
		button.draw.connect(_draw_binder.bind(button, name))
		button.mouse_entered.connect(button.queue_redraw)
		button.mouse_exited.connect(button.queue_redraw)
		button.button_down.connect(button.queue_redraw)
		button.button_up.connect(button.queue_redraw)
		button.resized.connect(button.queue_redraw)
		_categories[name] = button
	_shelf_space = Control.new()
	_shelf_space.custom_minimum_size.x = (BINDER_SHELF_TARGET - FILTERS.size()) * (BINDER_SIZE.x + BINDER_GAP)
	_shelf_space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	binders.add_child(_shelf_space)
	_build_shelf_summary(binders)
	var contents := _panel(right, true, true)
	_contents_frame = _contents_host.get_parent()
	_contents_frame.mouse_filter = Control.MOUSE_FILTER_STOP
	_contents_frame.draw.connect(_draw_contents_housing)
	_contents_frame.resized.connect(_contents_frame.queue_redraw)
	_contents_frame.gui_input.connect(_empty_contents_input)
	contents.mouse_filter = Control.MOUSE_FILTER_PASS
	_library_summary = _label(contents, "", 13, "text_bright")
	_library_summary.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_library_summary_rule = HSeparator.new()
	contents.add_child(_library_summary_rule)
	if not viewer_id.is_empty():
		_build_viewer(contents)
		_shelf_frame.visible = not reader_expanded
		return
	_dashboard = VBoxContainer.new()
	_dashboard.size_flags_vertical = Control.SIZE_EXPAND_FILL
	contents.add_child(_dashboard)
	_dashboard_total = _label(_dashboard, "", 18, "text_bright")
	_dashboard_unread = _label(_dashboard, "", 18, "text_bright")
	_dashboard.add_child(HSeparator.new())
	_dashboard_generated = _label(_dashboard, "", 12, "muted")
	_dashboard_library = _label(_dashboard, "", 12, "muted")
	_browser = VBoxContainer.new()
	_browser.mouse_filter = Control.MOUSE_FILTER_PASS
	_browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
	contents.add_child(_browser)
	# Keep the action strip outside the scrolling content. At ordinary
	# font sizes all three rows can fit; scroll only for overflow.
	_browser_scroll = ScrollContainer.new()
	_browser_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	_browser_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_browser_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_browser_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	_browser.add_child(_browser_scroll)
	_style_scrollbar(_browser_scroll)
	var file_area := VBoxContainer.new()
	file_area.mouse_filter = Control.MOUSE_FILTER_PASS
	file_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	file_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	file_area.add_theme_constant_override("separation", SECTION_GAP)
	_browser_scroll.add_child(file_area)
	var grid := GridContainer.new()
	_library_grid = grid
	grid.columns = LIBRARY_COLUMNS
	# Equal responsive columns with a fixed scrollbar lane and bounded row pitch.
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", FILE_COLUMN_GAP)
	grid.add_theme_constant_override("v_separation", FILE_ROW_GAP)
	grid.mouse_filter = Control.MOUSE_FILTER_PASS
	file_area.add_child(grid)
	for i in range(LIBRARY_ROWS):
		# Native full-cell command, with passive icon/title/state lanes.
		var cell := Control.new()
		cell.custom_minimum_size = FILE_CELL_SIZE
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		grid.add_child(cell)
		var item := _record_button(cell, "library")
		_build_file_face(item, cell)
		_rows.append(item)
	_contents_space = Control.new()
	_contents_space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_contents_space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	file_area.add_child(_contents_space)
	var footer := HBoxContainer.new()
	footer.mouse_filter = Control.MOUSE_FILTER_PASS
	_browser.add_child(footer)
	var selection_strip := VBoxContainer.new()
	selection_strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	selection_strip.custom_minimum_size.y = 34
	selection_strip.add_theme_constant_override("separation", 1)
	footer.add_child(selection_strip)
	_browser_status = _label(selection_strip, "", 9, "muted")
	_metadata = _label(selection_strip, "", 12, "text_bright")
	_metadata.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_metadata.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_metadata.max_lines_visible = 2
	_metadata.clip_text = true
	_newer = _action_button(footer, "PREV", _page_pane.bind("library", -1))
	_older = _action_button(footer, "NEXT", _page_pane.bind("library", 1))
	_open = _action_button(footer, "OPEN", _open_pane.bind("library"))
	_restore_browser_scroll.call_deferred()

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

# Full native cell; child lanes are input-transparent and cannot resize it.
func _build_file_face(button: CommandButton, cell: Control) -> void:
	button.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_style_record_surface(button)
	button.draw.connect(_draw_file_face.bind(button))
	var art := TextureRect.new()
	art.name = "Artwork"
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	button.add_child(art)
	var caption := _label(button, "", FILE_TITLE_FONT_SIZE, "text_bright")
	caption.name = "Caption"
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caption.max_lines_visible = 3
	caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	caption.clip_text = true
	caption.add_theme_constant_override("line_spacing", -1)
	caption.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	caption.offset_left = 47
	caption.offset_right = -3
	caption.offset_top = 0
	caption.offset_bottom = -13
	# Allow all three title lines at the larger type size on each native
	# system font. Preserve the independent fixed state lane and bounded grid.
	var line_height := ceilf(caption.get_theme_font("font").get_height(FILE_TITLE_FONT_SIZE))
	cell.custom_minimum_size.y = maxf(FILE_CELL_SIZE.y, 3.0 * line_height - 2.0 + 13.0)
	var state := _label(button, "", 9, "muted")
	state.mouse_filter = Control.MOUSE_FILTER_IGNORE
	state.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	state.offset_left = 47
	state.offset_right = -3
	state.offset_top = -13
	state.offset_bottom = -1
	button.set_meta("file_art", art)
	button.set_meta("file_caption", caption)
	button.set_meta("file_state", state)
	_size_file_face(button, false)

func _size_file_face(button: Button, software: bool) -> void:
	var icon_size := SOFTWARE_ICON_SIZE if software else FILE_ICON_SIZE
	var art: TextureRect = button.get_meta("file_art")
	art.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	art.offset_left = 4 + floorf((40 - icon_size.x) * 0.5)
	art.offset_right = art.offset_left + icon_size.x
	art.offset_top = -floorf(icon_size.y * 0.5)
	art.offset_bottom = art.offset_top + icon_size.y

# Software changes only the illustration dimensions, never the index grid.
func _sync_library_layout() -> void:
	var software := category == "SOFTWARE"
	if software == _software_grid:
		return
	_software_grid = software
	for button in _rows:
		_size_file_face(button, software)

func _style_record_surface(button: Button) -> void:
	button.clip_text = true
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		button.add_theme_stylebox_override(state, _binder_styles)
	for role in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_disabled_color", "font_focus_color"]:
		button.add_theme_color_override(role, Color.TRANSPARENT)
	button.mouse_entered.connect(button.queue_redraw)
	button.mouse_exited.connect(button.queue_redraw)
	button.button_down.connect(button.queue_redraw)
	button.button_up.connect(button.queue_redraw)
	button.resized.connect(button.queue_redraw)

func _draw_record_surface(button: Button) -> void:
	var selected: bool = button.get_meta("archive_selected", false)
	if selected or button.is_hovered():
		button.draw_rect(Rect2(Vector2.ZERO, button.size), Palettes.color(palette_id, "active_bg"))
	if selected:
		button.draw_rect(Rect2(0, 0, 2, button.size.y), Palettes.color(palette_id, "accent"))
	button.draw_line(Vector2(0, button.size.y - 1), Vector2(button.size.x, button.size.y - 1), Palettes.color(palette_id, "border"))

func _draw_file_face(button: Button) -> void:
	if not button.disabled:
		_draw_record_surface(button)

func _draw_facility_arrow(arrow: Button) -> void:
	var color := Palettes.color(palette_id,"accent" if arrow.is_hovered() or arrow.is_pressed() else "text")
	if arrow.is_hovered() or arrow.is_pressed():
		arrow.draw_rect(Rect2(Vector2.ZERO,arrow.size),Palettes.color(palette_id,"active_bg"))
	arrow.draw_line(Vector2(0,5),Vector2(0,arrow.size.y-5),Palettes.color(palette_id,"border"))
	var center := arrow.size*0.5
	if bool(arrow.get_meta("expanded",false)):
		arrow.draw_polyline(PackedVector2Array([center+Vector2(-5,-2),center+Vector2(0,3),center+Vector2(5,-2)]),color,1.5,true)
	else:
		arrow.draw_polyline(PackedVector2Array([center+Vector2(-2,-5),center+Vector2(3,0),center+Vector2(-2,5)]),color,1.5,true)

func _generated_display(record: Dictionary) -> Dictionary:
	if record.is_empty():
		return {}
	var issued: bool = int(record.issued_at) >= 0
	var result := {"title": record.title, "unread": not record.routine and not record.read,
		"issued": issued, "stamp": _stamp(record.issued_at if issued else record.received_at),
		"detail": "%s / %s%s" % [record.source, record.category, " / SAMPLE" if record.sample else ""]}
	var group: Dictionary = _facility_row_meta.get(record.id,{})
	if not group.is_empty():
		var caption: String = record.title
		var prefix: String = record.source + " / "
		if caption.begins_with(prefix):
			caption=caption.substr(prefix.length())
		# The event identity is already received evidence in this exact
		# record ID. Make successive storms distinguishable in the index.
		if record.id.begins_with("weather.event-report/weather.event/"):
			caption += " / E" + record.id.get_slice("/",2)
		result["facility"]=record.source
		result["history"]=group.history
		result["arrow"]=not group.history and int(group.count)>1
		result["title"]=caption
		result["detail"]=caption if not group.history else record.category
	return result

func _draw_generated_row(button: Button) -> void:
	var record: Dictionary = button.get_meta("generated_display", {})
	if record.is_empty():
		return
	_draw_record_surface(button)
	var font := Palettes.technical_font()
	var unread: bool = record.unread
	var selected: bool = button.get_meta("archive_selected", false)
	if unread and not selected:
		button.draw_rect(Rect2(3, 7, 4, 4), Palettes.color(palette_id, "accent"))
	var y := (button.size.y - 31) * 0.5
	if record.has("facility"):
		var history: bool = record.history
		var end_x := button.size.x - (29.0 if record.arrow else 0.0)
		var left := 23.0 if history else 10.0
		if history:
			var branch_color := Palettes.color(palette_id,"border_bright")
			button.draw_line(Vector2(12,0),Vector2(12,y+11),branch_color)
			button.draw_line(Vector2(12,y+11),Vector2(19,y+11),branch_color)
		var title: String = record.title if history else record.facility
		button.draw_string(font,Vector2(left,y+13),title,HORIZONTAL_ALIGNMENT_LEFT,maxf(0,end_x-left-80),REGISTER_TITLE_FONT_SIZE if history else 15,Palettes.color(palette_id,"text_bright" if not history or selected else "text"))
		button.draw_string(font,Vector2(end_x-79,y+13),record.stamp,HORIZONTAL_ALIGNMENT_RIGHT,76,REGISTER_DETAIL_FONT_SIZE,Palettes.color(palette_id,"text"))
		button.draw_string(font,Vector2(left,y+27),record.detail,HORIZONTAL_ALIGNMENT_LEFT,maxf(0,end_x-left-56),REGISTER_DETAIL_FONT_SIZE,Palettes.color(palette_id,"muted"))
		button.draw_string(font,Vector2(end_x-54,y+27),"ISSUED" if record.issued else "RECEIVED",HORIZONTAL_ALIGNMENT_RIGHT,51,REGISTER_DETAIL_FONT_SIZE,Palettes.color(palette_id,"muted"))
		return
	var issued: bool = record.issued
	var stamp: String = record.stamp
	button.draw_string(font, Vector2(10, y + 13), record.title, HORIZONTAL_ALIGNMENT_LEFT, maxf(0, button.size.x - 91), REGISTER_TITLE_FONT_SIZE, Palettes.color(palette_id, "text_bright" if unread or selected else "text"))
	button.draw_string(font, Vector2(button.size.x - 79, y + 13), stamp, HORIZONTAL_ALIGNMENT_RIGHT, 76, REGISTER_DETAIL_FONT_SIZE, Palettes.color(palette_id, "text"))
	var detail: String = record.detail
	button.draw_string(font, Vector2(10, y + 27), detail, HORIZONTAL_ALIGNMENT_LEFT, maxf(0, button.size.x - 70), REGISTER_DETAIL_FONT_SIZE, Palettes.color(palette_id, "muted"))
	button.draw_string(font, Vector2(button.size.x - 54, y + 27), "ISSUED" if issued else "RECEIVED", HORIZONTAL_ALIGNMENT_RIGHT, 51, REGISTER_DETAIL_FONT_SIZE, Palettes.color(palette_id, "muted"))

func _draw_register_housing() -> void:
	var rect := Rect2(Vector2.ZERO, _register_frame.size)
	ArchiveArt.plate(_register_frame, rect, palette_id)
	ArchiveArt.screen(_register_frame, Rect2(4, 20, rect.size.x - 8, maxf(0, rect.size.y - 52)), palette_id)

func _draw_shelf_housing() -> void:
	var rect := Rect2(Vector2.ZERO, _shelf_frame.size)
	ArchiveArt.plate(_shelf_frame, rect, palette_id)
	_shelf_frame.draw_rect(Rect2(4, 21, rect.size.x - 8, maxf(0, rect.size.y - 25)), Palettes.color(palette_id, "background"))

func _draw_library_plate(plate: Control) -> void:
	ArchiveArt.plate(plate, Rect2(Vector2.ZERO, plate.size), palette_id)

func _draw_contents_housing() -> void:
	ArchiveArt.screen(_contents_frame, Rect2(4, 0, maxf(0, _contents_frame.size.x - 8), _contents_frame.size.y), palette_id)

func _build_shelf_summary(parent: Control) -> void:
	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.add_theme_constant_override("h_separation", 5)
	grid.add_theme_constant_override("v_separation", 0)
	parent.add_child(grid)
	for caption in ["LIBRARY INDEX", "FILES", "NEW"]:
		var heading := _label(grid, caption, 9, "muted")
		heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if caption != "LIBRARY INDEX":
			heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for name in FILTERS:
		var caption := _label(grid, BINDER_NAMES[name], 10, "text")
		caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var count := _label(grid, "00", 10, "text")
		var unread := _label(grid, "00", 10, "muted")
		for value in [count, unread]:
			value.custom_minimum_size.x = 24
			value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			value.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_shelf_counts[name] = [count, unread]
	# Compact the numeric lanes by one cartridge pitch, not the two
	# reserved future positions. The trailing area remains passive.
	var clearance := Control.new()
	clearance.custom_minimum_size.x = BINDER_SIZE.x
	clearance.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(clearance)

# Immutable, palette-specific square track and thumb styles shared by
# browser and reader. No theme changes to other station instruments.
func _style_scrollbar(scroll: ScrollContainer) -> void:
	var bar := scroll.get_v_scroll_bar()
	bar.custom_minimum_size.x = SCROLLBAR_WIDTH
	var roles := {
		"scroll": ["background", "border"],
		"scroll_focus": ["background", "border_bright"],
		"grabber": ["active_bg", "accent"],
		"grabber_highlight": ["accent", "text_bright"],
		"grabber_pressed": ["text_bright", "accent"]
	}
	for state in roles:
		var key := [palette_id, "scrollbar", state]
		if not shared_resources.data_styles.has(key):
			var style := Palettes.style(palette_id, roles[state][0], roles[state][1])
			style.content_margin_left = 0
			style.content_margin_right = 0
			style.content_margin_top = 2 if state.begins_with("scroll") else 6
			style.content_margin_bottom = 2 if state.begins_with("scroll") else 6
			shared_resources.data_styles[key] = style
		bar.add_theme_stylebox_override(state, shared_resources.data_styles[key])
	bar.focus_mode = Control.FOCUS_NONE

func _style_file_selection(button: CommandButton, selected: bool) -> void:
	if button.get_meta("archive_selected", false) != selected:
		button.set_meta("archive_selected", selected)
		button.queue_redraw()

# Paint the shared compact cap while retaining native CommandButton binding
# and press/release validation. Attachments deliberately remain text links.
func _skin_archive_command(button: Button, lamp: bool = false) -> void:
	button.custom_minimum_size.y = 23
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		button.add_theme_stylebox_override(state, _binder_styles)
	for role in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_disabled_color", "font_focus_color"]:
		button.add_theme_color_override(role, Color.TRANSPARENT)
	button.draw.connect(_draw_archive_command.bind(button, lamp))
	button.resized.connect(button.queue_redraw)
	button.mouse_entered.connect(button.queue_redraw)
	button.mouse_exited.connect(button.queue_redraw)
	button.button_down.connect(button.queue_redraw)
	button.button_up.connect(button.queue_redraw)

func _draw_archive_command(button: Button, lamp: bool) -> void:
	var mode := int(button.get_draw_mode())
	var indicator := lamp and button.button_pressed
	var focused := button.has_focus()
	if not _compact_capture.is_empty() and _compact_controls().values().has(button):
		mode = int(_compact_capture[0])
		indicator = lamp and bool(_compact_capture[1])
		focused = bool(_compact_capture[2])
	var replay := _compact_replays.get(button) as CompactReplay
	if replay != null and replay.paint(palette_id, mode, lamp, indicator, focused):
		return
	InstrumentDraw.draw_button(button, Rect2(Vector2.ZERO, button.size), button.text, palette_id, Palettes.technical_font(), button.get_theme_font_size("font_size"), mode, lamp, indicator, focused, Transform2D.IDENTITY, true)

# Stable authored role identities. Footer/media and SOFTWARE remain native.
func _compact_controls() -> Dictionary:
	if workspace != "ARCHIVE":
		return {}
	var result := {"workspace_archive":_workspace_buttons.get("ARCHIVE"), "workspace_software":_workspace_buttons.get("SOFTWARE"),
		"register_prev":_generated_prev, "register_next":_generated_next, "register_open":_generated_open}
	if viewer_id.is_empty():
		result["header_sort"] = _header_sort
	else:
		result["header_expand"] = _reader_expand
		result["header_index"] = _index_button
	return result

func set_compact_baking(enabled: bool) -> void:
	_compact_baking = enabled and DisplayServer.get_name() != "headless" and workspace == "ARCHIVE"
	if not is_inside_tree() or workspace != "ARCHIVE":
		return
	if _compact_baking and not get_viewport().size_changed.is_connected(_schedule_compact_profile):
		get_viewport().size_changed.connect(_schedule_compact_profile)
	_refresh_compact_profile()

func _schedule_compact_profile() -> void:
	if not _compact_baking or _compact_refresh_pending:
		return
	_compact_refresh_pending = true
	_refresh_compact_profile.call_deferred()

func _release_compact_replays() -> void:
	for replay in _compact_replays.values():
		if is_instance_valid(replay):
			replay.release()
			replay.queue_free()
	_compact_replays.clear()

func _refresh_compact_profile() -> void:
	_compact_refresh_pending = false
	if not is_inside_tree():
		return
	if not _compact_baking:
		_compact_key.clear()
		_release_compact_replays()
		return
	var driver := RenderingServer.get_current_rendering_driver_name()
	var physical := get_window().size
	var key := [driver, physical, palette_id]
	if key == _compact_key:
		return
	_compact_key = key
	_release_compact_replays()
	var timing := {}
	var started := Time.get_ticks_usec()
	var profile := shared_resources.acquire_data_compact_profile(driver, physical, palette_id, timing)
	var acquired := Time.get_ticks_usec()
	if profile != null:
		var controls := _compact_controls()
		for role in controls:
			var button := controls[role] as Button
			if not is_instance_valid(button):
				continue
			var replay := CompactReplay.new()
			replay.install(button, role, profile)
			_compact_replays[button] = replay
	timing["bind_us"] = Time.get_ticks_usec() - acquired
	timing["total_us"] = Time.get_ticks_usec() - started
	timing["valid"] = profile != null
	_compact_acquisition["attempts"] = int(_compact_acquisition.attempts) + 1
	_compact_acquisition["last"] = timing

func compact_bake_status() -> Dictionary:
	var counts := {}
	var total := 0
	for button in _compact_controls().values():
		if not is_instance_valid(button) or not button.is_visible_in_tree():
			continue
		var replay := _compact_replays.get(button) as CompactReplay
		var status: String = replay.status if replay != null else ("missing_profile" if _compact_baking else "procedural")
		counts[status] = int(counts.get(status, 0)) + 1
		total += 1
	return {"requested":_compact_baking, "baked":int(counts.get("baked", 0)), "total":total, "counts":counts}

func compact_acquisition_status() -> Dictionary:
	var result := _compact_acquisition.duplicate(true)
	result["retained_slots"] = _compact_replays.size()
	return result

# Developer-only synthetic visual override, never mutates native commands.
func set_compact_capture(mode: int = -1, indicator: bool = false, focused: bool = false) -> void:
	_compact_capture = [] if mode < 0 else [mode, indicator, focused]
	for button in _compact_controls().values():
		if is_instance_valid(button):
			button.queue_redraw()


func _action_button(parent: Control, caption: String, callback: Callable, skin: bool = true) -> CommandButton:
	var button := CommandButton.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 11)
	button.command_pressed.connect(callback)
	parent.add_child(button)
	if skin and workspace == "ARCHIVE":
		_skin_archive_command(button)
		button.custom_minimum_size.x = 52
	return button

func _empty_shelf_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		close_binder()

func _empty_contents_input(event: InputEvent) -> void:
	if not viewer_id.is_empty() or category.is_empty() or not (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed):
		return
	# The contents panel is a separate hit region. Blank clicks only
	# clear a file selection; repeated blank clicks leave the binder open.
	if library_id.is_empty():
		return
	library_id = ""
	active_pane = "library"
	_reset_double_click()
	_sync_register()

func _build_viewer(parent: Control) -> void:
	# A single bounded content region, enlarged in place by hiding the shelf.
	# Package/media differences are local presentation; no hidden browser.
	_reader_content = VBoxContainer.new()
	_reader_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_reader_content.add_theme_constant_override("separation", 3)
	parent.add_child(_reader_content)
	var head := HBoxContainer.new()
	_viewer_heading = head
	head.add_theme_constant_override("separation", 10)
	_reader_content.add_child(head)
	_viewer_package_art = TextureRect.new()
	_viewer_package_art.texture = FILE_ART["SOFTWARE"]
	_viewer_package_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_viewer_package_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_viewer_package_art.custom_minimum_size = Vector2(88, 68)
	_viewer_package_art.modulate = Palettes.color(palette_id, "accent")
	_viewer_package_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(_viewer_package_art)
	_viewer_package_art.hide()
	var heading := VBoxContainer.new()
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_theme_constant_override("separation", 2)
	head.add_child(heading)
	var subject := HBoxContainer.new()
	heading.add_child(subject)
	_viewer_mode = _label(subject, "", 10, "muted")
	_viewer_mode.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_viewer_title = _label(subject, "", 15, "text_bright")
	_viewer_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_viewer_title.max_lines_visible = 2
	_viewer_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_viewer_title.resized.connect(_schedule_overflow_meta)
	_viewer_sender = _label(heading, "", 12, "text")
	_viewer_sender.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_viewer_sender.max_lines_visible = 2
	_viewer_sender.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_viewer_sender.resized.connect(_schedule_overflow_meta)
	_viewer_meta = _label(heading, "", 10, "muted")
	_viewer_meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_viewer_meta.max_lines_visible = 3
	_viewer_meta.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_viewer_meta.resized.connect(_schedule_overflow_meta)
	_viewer_heading_rule = HSeparator.new()
	_reader_content.add_child(_viewer_heading_rule)
	var body_row := HBoxContainer.new()
	_viewer_body_row = body_row
	body_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_row.add_theme_constant_override("separation", 12)
	_reader_content.add_child(body_row)
	_viewer_body_panel = PanelContainer.new()
	_viewer_body_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_viewer_body_panel.size_flags_stretch_ratio = 1.4
	_viewer_body_panel.add_theme_stylebox_override("panel", _binder_styles)
	body_row.add_child(_viewer_body_panel)
	_viewer_scroll = ScrollContainer.new()
	_viewer_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_viewer_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_viewer_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_viewer_body_panel.add_child(_viewer_scroll)
	_style_scrollbar(_viewer_scroll)
	var body_stack := VBoxContainer.new()
	body_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_viewer_scroll.add_child(body_stack)
	_viewer_overflow_meta = _label(body_stack, "", 11, "muted")
	_viewer_overflow_meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_viewer_overflow_meta.hide()
	_viewer_body = _label(body_stack, "", 13, "text")
	_viewer_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_viewer_footer = VBoxContainer.new()
	_viewer_footer.add_theme_constant_override("separation", 3)
	_reader_content.add_child(_viewer_footer)
	_viewer_footer.add_child(HSeparator.new())
	var attachment_row := HBoxContainer.new()
	_viewer_footer.add_child(attachment_row)
	_label(attachment_row, "ATTACHMENT:", 12, "accent").size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_viewer_attachment = _action_button(attachment_row, "", _select_attachment, false)
	_viewer_attachment.add_theme_font_size_override("font_size", 12)
	_viewer_attachment.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_viewer_attachment.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		_viewer_attachment.add_theme_stylebox_override(state, _binder_styles)
	for role in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		_viewer_attachment.add_theme_color_override(role, Palettes.color(palette_id, "accent" if role == "font_color" else "text_bright"))
	_viewer_attachment.draw.connect(_draw_attachment_underline)
	_viewer_attachment_status = _label(attachment_row, "", 11, "muted")
	_reader_content.add_child(HSeparator.new())
	var nav := HBoxContainer.new()
	_reader_content.add_child(nav)
	_reader_status = _label(nav, "", 10, "muted")
	_reader_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_reader_position = _label(nav, "", 10, "muted")
	_reader_position.size_flags_horizontal = Control.SIZE_SHRINK_END
	_reader_position.custom_minimum_size.x = 70
	_reader_position.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_reader_prev = _action_button(nav, "PREV", _step_reader.bind(-1))
	_reader_next = _action_button(nav, "NEXT", _step_reader.bind(1))
	_restore_scroll.call_deferred()

# A very long header must not take over the aperture. If the bounded
# fixed metadata truncates, make its complete text accessible in the body.
var _overflow_meta_pending := false

func _schedule_overflow_meta() -> void:
	if not _overflow_meta_pending:
		_overflow_meta_pending = true
		_sync_overflow_meta.call_deferred()

func _sync_overflow_meta() -> void:
	_overflow_meta_pending = false
	if not is_instance_valid(_viewer_overflow_meta) or not is_inside_tree() or not _viewer_heading.visible:
		return
	var lines := PackedStringArray()
	for label in [_viewer_title, _viewer_sender, _viewer_meta]:
		if label.visible and label.get_line_count() > label.max_lines_visible:
			lines.append(label.text)
	_set_label_text(_viewer_overflow_meta, "\n".join(lines))
	_viewer_overflow_meta.visible = not lines.is_empty()

func _restore_browser_scroll() -> void:
	if is_instance_valid(_browser_scroll):
		_browser_scroll.scroll_vertical = _initial_browser_scroll

func _set_media_layout(media: bool, record: Dictionary = {}) -> void:
	# Media is a dedicated playback surface in the same fixed contents
	# frame. Remove the duplicated document headings, but retain reader
	# navigation and restore ordinary headings for all other record types.
	_viewer_body_panel.visible = not media
	_viewer_heading.visible = not media
	_viewer_heading_rule.visible = not media
	_library_summary.visible = not media
	_library_summary_rule.visible = not media
	if not media:
		if is_instance_valid(_media_player):
			_media_player.hide()
			_viewer_body_row.remove_child(_media_player)
			_media_player.queue_free()
			_media_player = null
		return
	if not is_instance_valid(_media_player):
		_media_player = ArchiveMediaPlayer.new(palette_id, _can_play_media, _binder_styles, _selection_style("background", "border"), media_directory_override)
		_media_player.shared_resources = shared_resources
		_viewer_body_row.add_child(_media_player)
		_style_scrollbar(_media_player._info_scroll)
	var provenance := "%s%s\n%d SIM B\nISS %s\nRX %s" % [
		record.source, " / SAMPLE" if record.sample and record.source != "NARRATIVE PREVIEW" else "",
		record.size, _stamp(record.issued_at), _stamp(record.received_at)]
	_media_player.bind_record(record.id, record.title, provenance)

func _can_play_media(id: String, title: String) -> bool:
	if id != viewer_id or not is_inside_tree() or not is_visible_in_tree():
		return false
	var record: Dictionary = _records_by_id.get(id, {})
	if not record.get("authored", false) or record.get("category", "") != "MEDIA" or record.get("title", "") != title:
		return false
	return not media_record_allowed.is_valid() or bool(media_record_allowed.call(id, title))

func _draw_attachment_underline() -> void:
	if not _viewer_attachment.disabled:
		var y := _viewer_attachment.size.y - 1.0
		_viewer_attachment.draw_line(Vector2(0, y), Vector2(_viewer_attachment.size.x, y), Palettes.color(palette_id, "accent"))

# Resolve only exact, retained authored media identities. A matching filename
# alone does not grant possession, and an unavailable target cannot navigate.
func _is_authored_mail(record: Dictionary) -> bool:
	return record.get("category", "") == "CORRESPONDENCE" and _records_by_id.get(record.get("id", ""), {}).get("authored", false)

func _attachment_target(record: Dictionary) -> String:
	if not _is_authored_mail(record):
		return ""
	var fields: Dictionary = record.get("fields", {})
	if not fields.get("attachment_id") is String or not fields.get("attachment") is String:
		return ""
	var id: String = fields.attachment_id
	var target: Dictionary = _records_by_id.get(id, {})
	if target.get("authored", false) and target.get("category", "") == "MEDIA" and target.get("title", "") == fields.get("attachment", ""):
		return id
	return ""

func _select_attachment() -> void:
	var target := _attachment_target(_viewer_record)
	if viewer_id.is_empty() or target.is_empty() or not _records_by_id.has(viewer_id):
		return
	category = "MEDIA"
	active_pane = "library"
	library_id = target
	library_page = 0
	_initial_browser_scroll = 0
	_reset_double_click()
	# The existing index transition remembers the exact selection. Do not
	# emit open_requested: navigation alone must not mark media read.
	index_requested.emit()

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
	if workspace == "SOFTWARE":
		_software.publish(records)
		return
	_records = records
	# Only the active reader receives the exact content payload. The index
	# contains metadata for all retained records, not document bodies.
	_viewer_record = viewer_record if not viewer_id.is_empty() and viewer_record.get("id", "") == viewer_id else {}
	_index_publication()
	_sync_register()
	if not viewer_id.is_empty():
		_sync_viewer()

# Partition detached metadata once per publication. Preserve unchanged
# visible collections, including their order, across unrelated revisions.
func _index_publication() -> void:
	_records_by_id = {}
	var groups: Dictionary = {}
	var generated: Array[Dictionary] = []
	_category_counts = {}
	_category_unread = {}
	_unread_total = 0
	for name in FILTERS:
		groups[name] = []
		_category_counts[name] = 0
		_category_unread[name] = 0
	for record in _records:
		_records_by_id[record.id] = record
		if not record.routine and not record.read:
			_unread_total += 1
		if record.authored:
			if groups.has(record.category):
				groups[record.category].append(record)
				_category_counts[record.category] += 1
				if not record.read:
					_category_unread[record.category] += 1
		else:
			generated.append(record)
	if generated != _generated:
		_generated = generated
		_generated_version += 1
		_generated_indices = _build_indices(_generated)
		_rebuild_generated_projection()
	for name in FILTERS:
		if not _groups.has(name) or groups[name] != _groups[name]:
			_groups[name] = groups[name]
			_group_versions[name] = int(_group_versions.get(name, 0)) + 1
	_header_caption = "TOTAL %02d   UNREAD %02d" % [_records.size(), _unread_total]

static func _report_time(record: Dictionary) -> int:
	return int(record.issued_at) if int(record.issued_at)>=0 else int(record.received_at)

static func _report_newer(a: Dictionary,b: Dictionary) -> bool:
	var at := _report_time(a)
	var bt := _report_time(b)
	if at!=bt:
		return at>bt
	if a.received_at!=b.received_at:
		return a.received_at>b.received_at
	return a.id<b.id

func _rebuild_generated_projection() -> void:
	_facility_records.clear()
	_facility_heads.clear()
	_facility_row_meta.clear()
	var heads: Array[Dictionary] = []
	for record in _generated:
		# Group automated (routine) live reports only. Explicit local
		# samples and manually acquired durable reports remain independent.
		if not record.routine or record.sample or String(record.source).is_empty():
			heads.append(record)
			continue
		var group: Array = _facility_records.get(record.source,[])
		group.append(record)
		_facility_records[record.source]=group
	for source in _facility_records:
		var group: Array = _facility_records[source]
		group.sort_custom(_report_newer)
		var head: Dictionary = group[0]
		heads.append(head)
		for i in range(group.size()):
			var report: Dictionary = group[i]
			_facility_heads[report.id]=head.id
			_facility_row_meta[report.id]={"history":i>0,"count":group.size()}
	# Preserve the existing standalone order if there are no live groups.
	# Otherwise facility heads are ordered by their latest issue time.
	if not _facility_records.is_empty():
		heads.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:
			var at: int = _report_time(a) if _facility_heads.has(a.id) else int(a.received_at)
			var bt: int = _report_time(b) if _facility_heads.has(b.id) else int(b.received_at)
			return at>bt if at!=bt else (a.received_at>b.received_at if a.received_at!=b.received_at else a.id<b.id))
	for source in _expanded_facilities.keys():
		if not _facility_records.has(source) or _facility_records[source].size()<2:
			_expanded_facilities.erase(source)
	_generated_projection=[]
	for head in heads:
		_generated_projection.append(head)
		if _facility_heads.has(head.id) and _expanded_facilities.has(head.source):
			var group: Array = _facility_records[head.source]
			for i in range(1,group.size()):
				_generated_projection.append(group[i])
	_generated_projection_indices=_build_indices(_generated_projection)
	_generated_projection_version+=1

func _toggle_facility_history(arrow: CommandButton) -> void:
	var source: String = arrow.get_meta("facility","")
	if source.is_empty() or not _facility_records.has(source) or _facility_records[source].size()<2:
		return
	var group: Array = _facility_records[source]
	var head: Dictionary = group[0]
	# Anchor the clicked heading in the fixed seven-row page. Reader
	# identity and its read state do not change on expand/collapse.
	if _expanded_facilities.has(source):
		_expanded_facilities.erase(source)
	else:
		_expanded_facilities[source]=true
	_rebuild_generated_projection()
	generated_page=floori(int(_generated_projection_indices.get(head.id,0))/float(ROWS))
	_reset_double_click()
	_sync_register(false)

func _reveal_generated_record(id: String) -> void:
	if not _facility_heads.has(id) or _generated_projection_indices.has(id):
		return
	var source: String = _records_by_id[id].source
	_expanded_facilities[source]=true
	_rebuild_generated_projection()

func position() -> Dictionary:
	if workspace == "SOFTWARE":
		return _software.snapshot()
	return {"category": category, "pane": active_pane, "generated_id": generated_id,
		"library_id": library_id, "generated_page": generated_page, "library_page": library_page,
		"newest_first": newest_first, "expanded": reader_expanded, "expanded_facilities": _expanded_facilities.keys(),
		"browser_scroll": _browser_scroll.scroll_vertical if is_instance_valid(_browser_scroll) else _initial_browser_scroll,
		"scroll": _viewer_scroll.scroll_vertical if is_instance_valid(_viewer_scroll) else 0}

func _sync_visible() -> void:
	var source: Array = _groups.get(category, [])
	var key: Array = [category, newest_first, _group_versions.get(category, 0)]
	if key == _visible_key:
		return
	_visible_key = key
	_library = []
	_library.assign(source)
	if not newest_first:
		_library.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var comparison: int = String(a.title).nocasecmp_to(String(b.title))
			return a.id < b.id if comparison == 0 else comparison < 0)
	_library_version += 1
	_library_indices = _build_indices(_library)

func _build_indices(records: Array[Dictionary]) -> Dictionary:
	var result := {}
	for i in range(records.size()):
		result[records[i].id] = i
	return result

func _record_index(pane: String, id: String) -> int:
	var indices := _generated_indices if pane == "generated" else _library_indices
	return indices.get(id, -1)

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
	if pane == "generated" and bool(_records_by_id[id].routine):
		# Only the approved routine report pointer action opens directly.
		_reset_double_click()
		if id != viewer_id:
			open_requested.emit(id)
		return
	if not viewer_id.is_empty():
		# A non-routine register selection returns to its index without reading.
		_reset_double_click()
		index_requested.emit()
		return
	_sync_register()
	_last_clicked_row = row
	_last_clicked_id = id
	if double_open:
		_open_pane(pane)

# Local retained procedural spine and live lettering. Only changed
# binder state (or hover/resize) invalidates the visible control.
func _draw_binder(button: CartridgeButton, name: String) -> void:
	var state: Array = button.get_meta("binder_display", [0, 0, false])
	var visual: Array = [bool(state[2]), button.is_hovered(), button.is_pressed()] if _cartridge_capture_state.is_empty() else _cartridge_capture_state
	button.paint(palette_id, BINDER_NAMES[name], BINDER_CODES[name], int(state[0]), int(state[1]), bool(visual[0]), bool(visual[1]), bool(visual[2]), _cartridge_capture_mode)

# Explicit pilot only. Source identity belongs to the application pool;
# the visible shelf owns its profile and releases it on hide/disable/exit.
func set_cartridge_baking(enabled: bool) -> void:
	_cartridge_baking = enabled and DisplayServer.get_name() != "headless"
	if not is_inside_tree() or workspace != "ARCHIVE":
		return
	if _cartridge_baking and not get_viewport().size_changed.is_connected(_schedule_cartridge_profile):
		get_viewport().size_changed.connect(_schedule_cartridge_profile)
	_refresh_cartridge_profile()

func _cartridge_shelf_visibility_changed() -> void:
	if not _cartridge_baking:
		return
	if _shelf_frame.is_visible_in_tree():
		_schedule_cartridge_profile()
	else:
		_refresh_cartridge_profile()

func _schedule_cartridge_profile() -> void:
	if _cartridge_refresh_pending or not _cartridge_baking or not is_instance_valid(_shelf_frame) or not _shelf_frame.is_visible_in_tree():
		return
	_cartridge_refresh_pending = true
	_refresh_cartridge_profile.call_deferred()

func _bind_cartridge_profile(profile: Resource, enabled: bool) -> void:
	for slot in range(FILTERS.size()):
		var button := _categories.get(FILTERS[slot]) as CartridgeButton
		if button != null:
			button.set_baked_profile(profile, slot, _shelf_frame, enabled)

func _refresh_cartridge_profile() -> void:
	_cartridge_refresh_pending = false
	if not is_inside_tree() or not is_instance_valid(_shelf_frame):
		return
	if not _cartridge_baking or not _shelf_frame.is_visible_in_tree():
		if not _cartridge_active_key.is_empty():
			_cartridge_active_key.clear()
			_bind_cartridge_profile(null, false)
			_cartridge_acquisition["releases"] = int(_cartridge_acquisition.releases) + 1
		return
	var driver := RenderingServer.get_current_rendering_driver_name()
	var physical := get_window().size
	var key := [driver, physical, palette_id]
	if key == _cartridge_active_key:
		return
	_cartridge_active_key = key
	var started := Time.get_ticks_usec()
	var timing := {}
	var profile := shared_resources.acquire_data_cartridge_profile(driver, physical, palette_id, timing)
	var acquired := Time.get_ticks_usec()
	_bind_cartridge_profile(profile, true)
	timing["bind_us"] = Time.get_ticks_usec() - acquired
	timing["total_us"] = Time.get_ticks_usec() - started
	timing["valid"] = profile != null
	_cartridge_acquisition["attempts"] = int(_cartridge_acquisition.attempts) + 1
	_cartridge_acquisition["last"] = timing

func cartridge_acquisition_status() -> Dictionary:
	var retained := 0
	for button in _categories.values():
		if button.has_baked_resources():
			retained += 1
	var result := _cartridge_acquisition.duplicate(true)
	result["retained_slots"] = retained
	return result

func cartridge_bake_status() -> Dictionary:
	var counts := {}
	var total := 0
	for button in _categories.values():
		var status: String = button.baked_skin_status()
		if status == "hidden":
			continue
		total += 1
		counts[status] = int(counts.get(status, 0)) + 1
	return {"requested":_cartridge_baking, "baked":int(counts.get("baked", 0)), "total":total, "counts":counts}

func cartridge_geometry() -> Dictionary:
	var entries := {}
	for slot in range(FILTERS.size()):
		var button := _categories.get(FILTERS[slot]) as CartridgeButton
		if button != null and button.is_visible_in_tree():
			entries[str(slot)] = DataBakeProfile.geometry(button, _shelf_frame)
	return entries

# Standalone graphical developer fixtures only. Do not mutate record
# selection or synthesize commands to exercise artwork states.
func set_cartridge_capture(mode: String, visual: Array = []) -> void:
	_cartridge_capture_mode = mode
	_cartridge_capture_state = visual.duplicate()
	for button in _categories.values():
		button.queue_redraw()

func _sync_categories() -> void:
	for name in FILTERS:
		var button: CommandButton = _categories[name]
		button.set_command_binding([] if reader_expanded else ["binder", name, category == name, viewer_id])
		# The shelf is not rendered while expanded. Bindings still invalidate
		# immediately; collapse synchronizes the latest authoritative counts.
		if reader_expanded:
			continue
		var count: int = _category_counts.get(name, 0)
		var unread: int = _category_unread.get(name, 0)
		var display := [count, unread, category == name]
		if button.get_meta("binder_display", []) != display:
			button.set_meta("binder_display", display)
			button.queue_redraw()
		var summary_key := [count, unread]
		if _shelf_summary_keys.get(name, []) == summary_key:
			continue
		_shelf_summary_keys[name] = summary_key
		var labels: Array = _shelf_counts[name]
		_set_label_text(labels[0], "%02d" % count)
		_set_label_text(labels[1], "%02d" % unread)
		var color := Palettes.color(palette_id, "accent" if unread > 0 else "muted")
		if labels[1].get_theme_color("font_color") != color:
			labels[1].add_theme_color_override("font_color", color)

func _sync_register(follow_selection: bool = true) -> void:
	_sync_reader_origin()
	_sync_header_counts()
	_sync_categories()
	_sync_visible()
	generated_page = _sync_pane("generated", _generated_projection, _generated_rows, generated_page, _generated_prev, _generated_next, _generated_open,follow_selection)
	_set_label_text(_generated_summary, "%02d FACILITIES / %02d REPORTS" % [_facility_records.size(),_generated.size()] if not _facility_records.is_empty() else "%02d GENERATED REPORTS" % _generated.size())
	_set_label_text(_generated_page_label, "%02d / %02d" % [generated_page + 1, maxi(1, ceili(float(_generated_projection.size()) / ROWS))])
	if not viewer_id.is_empty():
		# Keep shelf and register live; the lower pane is the reader.
		_visible = _generated_projection if active_pane == "generated" else _library
		selected_id = generated_id if active_pane == "generated" else library_id
		_index = int(_generated_projection_indices.get(selected_id,-1)) if active_pane=="generated" else _record_index(active_pane,selected_id)
		if active_pane == "library" and _index >= 0:
			library_page = floori(_index / float(LIBRARY_ROWS))
		_sync_reader_navigation()
		slots_changed.emit()
		return
	_dashboard.visible = category.is_empty()
	_browser.visible = not category.is_empty()
	if _dashboard.visible:
		_set_label_text(_dashboard_total, "LOCAL RECORDS       %02d" % _records.size())
		_set_label_text(_dashboard_unread, "UNREAD              %02d" % _unread_total)
		_set_label_text(_dashboard_generated, "GENERATED REPORTS   %02d" % _generated.size())
		_set_label_text(_dashboard_library, "LIBRARY RECORDS     %02d" % (_records.size() - _generated.size()))
	_set_label_text(_library_summary, "Archive overview / LOCAL INDEX" if category.is_empty() else "%s / Record index    %02d RECORDS" % [BINDER_NAMES[category].capitalize(), _library.size()])
	var sort_caption := "SORT: TIME" if newest_first else "SORT: NAME"
	if _header_sort.text != sort_caption:
		_header_sort.text = sort_caption
	_header_sort.disabled = category.is_empty()
	_header_sort.set_command_binding([] if category.is_empty() else ["sort", category, newest_first])
	_sync_library_layout()
	library_page = _sync_pane("library", _library, _rows, library_page, _newer, _older, _open)
	var entry: Dictionary = _records_by_id.get(library_id, {})
	var page_text := "PAGE %02d / %02d" % [library_page + 1, maxi(1, ceili(float(_library.size()) / LIBRARY_ROWS))]
	_set_label_text(_browser_status, page_text if entry.is_empty() else "SELECTED / %s / %s    %s" % [entry.category, _state_text(entry), page_text])
	_set_label_text(_metadata, "Select a record to inspect." if entry.is_empty() else entry.title)
	_visible = _generated_projection if active_pane == "generated" else _library
	selected_id = generated_id if active_pane == "generated" else library_id
	_index = int(_generated_projection_indices.get(selected_id,-1)) if active_pane=="generated" else _record_index(active_pane,selected_id)
	slots_changed.emit()

func _sync_pane(pane: String, records: Array[Dictionary], rows: Array[Button], page_number: int,
		prev: CommandButton, next: CommandButton, open: CommandButton, follow_selection: bool = true) -> int:
	var id := generated_id if pane == "generated" else library_id
	var at := int(_generated_projection_indices.get(id,-1)) if pane=="generated" else _record_index(pane,id)
	var capacity := rows.size()
	if at < 0:
		# A collapsed historical selection remains the exact open record;
		# do not substitute its facility's latest report in the reader.
		if not (pane=="generated" and _records_by_id.has(id)):
			id = ""
	else:
		# Keep exact selected record visible on publication or navigation.
		if follow_selection:
			page_number = floori(at / float(capacity))
	if pane == "generated":
		generated_id = id
	else:
		library_id = id
	page_number = clampi(page_number, 0, maxi(0, ceili(records.size() / float(capacity)) - 1))
	var key: Array = [_generated_projection_version if pane == "generated" else _library_version,
		page_number, id, pane == active_pane, viewer_id]
	if _pane_keys.get(pane, []) == key:
		return page_number
	var previous_key: Array = _pane_keys.get(pane, [])
	var scroll_context_changed := false
	var selected_slot_changed := false
	if pane == "library" and is_instance_valid(_browser_scroll):
		var context := [category, newest_first, page_number]
		scroll_context_changed = context != _library_scroll_context
		if scroll_context_changed:
			_library_scroll_context = context
			_browser_scroll.scroll_vertical = 0
		# Capture the old binding before reusing cells. A publication may
		# move the selected identity within the same page.
		selected_slot_changed = at >= 0 and rows[at % capacity].get_meta("record_id", "") != id
	_pane_keys[pane] = key
	for i in range(rows.size()):
		var row: CommandButton = rows[i]
		var slot := page_number * capacity + i
		var record: Dictionary = records[slot] if slot < records.size() else {}
		var target: String = record.get("id", "")
		if row.get_meta("record_id", "") != target:
			if row == _last_clicked_row:
				_reset_double_click()
			row.set_meta("double_id", "")
			row.set_meta("record_id", target)
		row.set_command_binding([] if target.is_empty() else ["select", pane, target, viewer_id])
		row.disabled = target.is_empty()
		if pane == "generated":
			row.mouse_filter = Control.MOUSE_FILTER_IGNORE if target.is_empty() else Control.MOUSE_FILTER_STOP
		var selected := not target.is_empty() and target == id and pane == active_pane
		if pane == "library":
			# Retain blank layout cells only in the final populated row.
			var columns := _library_grid.columns
			var populated := mini(capacity, maxi(0, records.size() - page_number * capacity))
			var occupied_cells := ceili(populated / float(columns)) * columns
			row.get_parent().visible = i < occupied_cells
			row.visible = not target.is_empty()
			var art: TextureRect = row.get_meta("file_art")
			var caption: Label = row.get_meta("file_caption")
			caption.visible = not target.is_empty()
			var texture: Texture2D = FILE_ART.get(record.get("category", ""), null)
			if art.texture != texture:
				art.texture = texture
			var title: String = record.get("title", "")
			_set_label_text(caption, title)
			var state: Label = row.get_meta("file_state")
			_set_label_text(state, "" if record.is_empty() else ("READ" if record.read else "NEW"))
			var state_color := Palettes.color(palette_id, "muted" if record.get("read", true) else "accent")
			if state.get_theme_color("font_color") != state_color:
				state.add_theme_color_override("font_color", state_color)
			var art_color := Palettes.color(palette_id, "accent")
			var text_color := Palettes.color(palette_id, "text_bright" if selected or not record.get("read", true) else "text")
			if art.modulate != art_color:
				art.modulate = art_color
			if caption.get_theme_color("font_color") != text_color:
				caption.add_theme_color_override("font_color", text_color)
		else:
			var caption := "—" if record.is_empty() else "%s%s\n%s%s" % [_stamp(record.received_at), " *" if not record.routine and not record.read else "", record.title, " / SAMPLE" if record.sample else ""]
			if row.text != caption:
				row.text = caption
			# Retain the actual displayed projection, not unrelated record
			# fields (routine read-state, expiry, validity or simulated size).
			var display := _generated_display(record)
			var arrow := _generated_arrows[i]
			var show_arrow: bool = display.get("arrow",false)
			var source: String = record.get("source","") if show_arrow else ""
			var expanded: bool = _expanded_facilities.has(source)
			arrow.visible = show_arrow
			arrow.disabled = not show_arrow
			arrow.set_meta("facility",source)
			arrow.set_meta("expanded",expanded)
			var members: Array = []
			if show_arrow:
				for member in _facility_records[source]:
					members.append(member.id)
			arrow.set_command_binding(["facility_history",source,target,expanded,members] if show_arrow else [])
			arrow.queue_redraw()
			if row.get_meta("generated_display", {}) != display:
				row.set_meta("generated_display", display)
				row.queue_redraw()
		_style_file_selection(row, selected)
	prev.disabled = page_number == 0
	next.disabled = (page_number + 1) * capacity >= records.size()
	prev.set_command_binding([] if prev.disabled else ["page", pane, category if pane == "library" else "", page_number, -1, records[(page_number - 1) * capacity].id, viewer_id])
	next.set_command_binding([] if next.disabled else ["page", pane, category if pane == "library" else "", page_number, 1, records[(page_number + 1) * capacity].id, viewer_id])
	open.disabled = not viewer_id.is_empty() or at < 0 or floori(at / float(capacity)) != page_number
	open.set_command_binding([] if open.disabled else ["open", pane, id])
	if pane == "library" and at >= 0 and is_instance_valid(_browser_scroll) and (scroll_context_changed or selected_slot_changed or previous_key.is_empty() or previous_key[2] != id):
		_ensure_library_selection_visible.call_deferred(id)
	return page_number

func _ensure_library_selection_visible(id: String) -> void:
	if not is_instance_valid(_browser_scroll) or library_id != id or not _browser.visible:
		return
	var at := _record_index("library", id)
	if at >= 0 and floori(at / float(LIBRARY_ROWS)) == library_page:
		var row := _rows[at % LIBRARY_ROWS]
		if row.get_meta("record_id", "") == id:
			_browser_scroll.ensure_control_visible(row.get_parent())

# Canonical received records only: no private event state or cancellation.
static func _is_weather_record(record: Dictionary) -> bool:
	var id: String = record.get("id","")
	return id.begins_with("weather.routine/") or id.begins_with("weather.event-report/")

func _weather_validity(record: Dictionary) -> String:
	if _weather_clock < 0:
		return "REPORT VALIDITY UNKNOWN"
	return "REPORT STALE" if _weather_clock >= int(record.valid_until) else "REPORT VALID"

func publish_weather_clock(now: int) -> void:
	if now == _weather_clock:
		return
	_weather_clock = now
	if not viewer_id.is_empty() and not _viewer_record.is_empty() and _is_weather_record(_viewer_record):
		_set_label_text(_reader_status,_weather_validity(_viewer_record))

func _weather_metadata(record: Dictionary) -> String:
	return "%s / %s / %d SIMULATED B\nISSUED %s   RECEIVED %s\nVALID UNTIL %s" % [
		record.category,record.source,record.size,_stamp(record.issued_at),
		_stamp(record.received_at),_stamp(record.valid_until)]

func _append_weather_range(lines: Array[String], fields: Dictionary, label: String) -> void:
	if not fields.has(label+" ESTIMATE"):
		return
	lines.append(label+" WINDOW")
	for part in ["EARLIEST","ESTIMATE","LATEST"]:
		if fields.has(label+" "+part):
			lines.append("  %s  %s" % [part,_stamp(int(fields[label+" "+part]))])

func _weather_body(record: Dictionary) -> String:
	var fields: Dictionary = record.fields
	var lines: Array[String] = []
	if String(record.id).begins_with("weather.event-report/"):
		var event: String = fields.get("EVENT","")
		lines.append("EVENT E%s / %s" % [event.get_slice("/",1),fields.get("EVENT TYPE","—")])
		var stage: String = fields.get("MILESTONE","")
		var stages := {"EARLY":"EARLY WARNING","LEADING":"LEADING EDGE","TRAILING":"TRAILING EDGE","CLEARANCE":"CLEARANCE"}
		lines.append("OBSERVATION: "+String(stages.get(stage,stage)))
		lines.append("DIRECTION: "+String(fields.get("DIRECTION","—")))
		lines.append("")
		lines.append("LOCAL OBSERVATION / "+String(record.source))
		lines.append(String(fields.get("LOCAL STATUS","—")))
		for field in ["LOCAL ARRIVAL OBSERVED AT","LOCAL CLEARANCE OBSERVED AT"]:
			if fields.has(field):
				lines.append("%s: %s" % [field.trim_prefix("LOCAL "),_stamp(int(fields[field]))])
		_append_weather_range(lines,fields,"LOCAL ARRIVAL")
		_append_weather_range(lines,fields,"LOCAL CLEARANCE")
		lines.append("")
		lines.append("MERIDIAN FORECAST")
		lines.append(String(fields.get("MERIDIAN STATUS","—")))
		_append_weather_range(lines,fields,"MERIDIAN ARRIVAL")
		_append_weather_range(lines,fields,"MERIDIAN CLEARANCE")
		lines.append("CONFIDENCE: "+String(fields.get("MERIDIAN CONFIDENCE","—")))
	else:
		lines.append("LOCAL OBSERVATION / "+String(record.source))
		for field in ["TEMPERATURE C","PRESSURE hPa","WIND m/s","WIND FROM DEG"]:
			if fields.has(field):
				lines.append("%s: %s" % [field,fields[field]])
		lines.append("")
		lines.append("STATION FORECAST")
		lines.append(String(fields.get("FORECAST","—")))
	lines.append("")
	lines.append("Report validity applies to the observation at issue time. Current regional conditions are not independently verified.")
	return "\n".join(PackedStringArray(lines))

func _metadata_text(record: Dictionary) -> String:
	return "%s / %s / %d SIMULATED B%s\nISSUED %s   RECEIVED %s%s" % [
		record.category, record.source, record.size, " / DEVELOPMENT SAMPLE" if record.sample else "",
		_stamp(record.issued_at), _stamp(record.received_at),
		"   VALID UNTIL " + _stamp(record.valid_until) + " / EXPIRES " + _stamp(record.expires_at) if record.routine else ""]

# Reader order follows the visible grouped projection or current binder sort.
# For an open collapsed history, include that facility's retained rows in
# navigation without changing the register or viewer.
func _sync_reader_origin() -> void:
	if viewer_id.is_empty() or not _records_by_id.has(viewer_id):
		return
	var record: Dictionary = _records_by_id[viewer_id]
	if record.authored:
		if category != record.category:
			category = record.category
			_initial_browser_scroll = 0
		active_pane = "library"
		library_id = viewer_id
	else:
		active_pane = "generated"
		generated_id = viewer_id

func _reader_collection() -> Array[Dictionary]:
	var record: Dictionary = _records_by_id.get(viewer_id, {})
	if record.is_empty():
		return []
	if record.authored:
		return _library
	if _generated_projection_indices.has(viewer_id) or not _facility_heads.has(viewer_id):
		return _generated_projection
	var collection: Array[Dictionary] = _generated_projection.duplicate()
	var head_index: int = _generated_projection_indices.get(_facility_heads[viewer_id],-1)
	if head_index >= 0:
		var group: Array = _facility_records[record.source]
		for i in range(1,group.size()):
			collection.insert(head_index+i,group[i])
	return collection

func _reader_index(collection: Array[Dictionary]) -> int:
	for i in range(collection.size()):
		if collection[i].id == viewer_id:
			return i
	return -1

func _reader_adjacent(direction: int) -> String:
	if direction not in [-1, 1]:
		return ""
	var record: Dictionary = _records_by_id.get(viewer_id, {})
	if record.is_empty():
		return ""
	var collection := _reader_collection()
	var index := _reader_index(collection)
	var target := index + direction
	return collection[target].id if index >= 0 and target >= 0 and target < collection.size() else ""

func _sync_reader_navigation() -> void:
	if not is_instance_valid(_reader_prev):
		return
	var collection := _reader_collection()
	var index := _reader_index(collection)
	_set_label_text(_reader_position, "— / —" if index < 0 else "%02d / %02d" % [index + 1, collection.size()])
	for direction in [-1, 1]:
		var button := _reader_prev if direction == -1 else _reader_next
		var target := _reader_adjacent(direction)
		button.disabled = target.is_empty()
		button.set_command_binding([] if target.is_empty() else ["reader_step", viewer_id, direction, target, reader_expanded])
	_reader_expand.text = "COLLAPSE" if reader_expanded else "EXPAND"
	_reader_expand.set_command_binding(["reader_expand", viewer_id, reader_expanded])
	_index_button.set_command_binding(["reader_index", viewer_id, reader_expanded])

func _step_reader(direction: int) -> void:
	var target := _reader_adjacent(direction)
	if not target.is_empty():
		open_requested.emit(target)

func can_open_reader_target(id: String) -> bool:
	if viewer_id.is_empty() or id.is_empty() or id == viewer_id or not _records_by_id.has(id):
		return false
	if id == _reader_adjacent(-1) or id == _reader_adjacent(1):
		return true
	# A pointer-selected routine row can open directly even while reading
	# another collection. Other non-adjacent records still require the index.
	var target: Dictionary = _records_by_id[id]
	return active_pane == "generated" and generated_id == id and not target.authored and target.routine

func show_reader_record(id: String, payload: Dictionary) -> void:
	if viewer_id.is_empty() or not _records_by_id.has(id) or payload.get("id", "") != id:
		return
	var previous_page := library_page
	viewer_id = id
	_reveal_generated_record(id)
	_viewer_record = payload
	_viewer_content_key = []
	_initial_scroll = 0
	_reset_double_click()
	_sync_register()
	if previous_page != library_page:
		_initial_browser_scroll = 0
	_sync_viewer()
	_viewer_scroll.scroll_vertical = 0

func _toggle_reader_expanded() -> void:
	if viewer_id.is_empty():
		return
	var scroll := _viewer_scroll.scroll_vertical
	reader_expanded = not reader_expanded
	# Geometry/context changed. Invalidate commands even if a rapid second
	# toggle reveals their native hit surfaces before a held release.
	for name in _categories:
		_categories[name].cancel_command_press()
	_viewer_attachment.cancel_command_press()
	if is_instance_valid(_media_player):
		_media_player.cancel_transport_presses()
	_reader_prev.cancel_command_press()
	_reader_next.cancel_command_press()
	_index_button.cancel_command_press()
	_shelf_frame.visible = not reader_expanded
	_sync_categories()
	_sync_reader_navigation()
	_sync_viewer()
	slots_changed.emit()
	_restore_reader_scroll_after_layout.call_deferred(viewer_id, reader_expanded, scroll)

func _restore_reader_scroll_after_layout(id: String, expanded: bool, scroll: int) -> void:
	if viewer_id == id and reader_expanded == expanded and is_instance_valid(_viewer_scroll):
		_viewer_scroll.scroll_vertical = scroll

func _sync_viewer() -> void:
	var record: Dictionary = _viewer_record
	var available := _records_by_id.has(viewer_id) and not record.is_empty()
	# Exact detached payload and cross-record attachment availability are
	# independent of unrelated index revisions. Keep the current reader's
	# native layout and body untouched when all visible inputs are equal.
	# Resize signals still schedule overflow checks independently.
	var target := _attachment_target(record) if available else ""
	var key: Array = [viewer_id, available, record if available else {},
		_records_by_id.get(viewer_id, {}).get("authored", false), target, reader_expanded]
	if key == _viewer_sync_key:
		return
	_viewer_sync_key = key
	if available:
		var authored: bool = _records_by_id[viewer_id].authored
		var mail := _is_authored_mail(record)
		var media: bool = authored and record.category == "MEDIA"
		var package: bool = authored and record.category == "SOFTWARE"
		var weather := _is_weather_record(record)
		var reader_title := "Automated report / GENERATED"
		var status := "LOCAL OBSERVATION / GENERATED RECORD"
		if weather:
			reader_title = "Weather report / ENVIRONMENTAL"
			status = _weather_validity(record)
		if authored:
			match record.category:
				"CORRESPONDENCE":
					reader_title = "Message reader / CORRESPONDENCE"
					status = "LOCAL MESSAGE"
				"SOFTWARE":
					reader_title = "Package inspection / SOFTWARE"
					status = "INSPECTION ONLY / NO INSTALL ACTION"
				"MEDIA":
					reader_title = "Media viewer / MEDIA"
					status = "LOCAL MEDIA / VTR VIEWER"
				"INFRASTRUCTURE":
					reader_title = "Directory record / DOCUMENT"
					status = "LOCAL DIRECTORY"
				"ENVIRONMENTAL":
					reader_title = "Research document / DOCUMENT"
					status = "LOCAL DOCUMENT"
				_:
					reader_title = "Technical document / DOCUMENT"
					status = "LOCAL DOCUMENT"
		_viewer_package_art.visible = package
		_set_media_layout(media, record)
		_set_label_text(_reader_status, status)
		_set_label_text(_summary, record.category + " / " + _state_text(record))
		_set_label_text(_library_summary, reader_title)
		_set_label_text(_viewer_mode, "SUBJECT:" if mail else "TITLE:")
		_set_label_text(_viewer_title, record.title)
		var sender: String = record.fields.sender if mail and record.fields.get("sender") is String else ""
		_viewer_sender.visible = not sender.is_empty()
		_set_label_text(_viewer_sender, "SENDER: " + sender if not sender.is_empty() else "")
		_set_label_text(_viewer_meta, _weather_metadata(record) if weather else (_metadata_text(record) if not mail else ("DEVELOPMENT PREVIEW / " if record.sample else "") + "RECEIVED " + _stamp(record.received_at)))
		var attachment: String = record.fields.attachment if mail and record.fields.get("attachment") is String else ""
		_viewer_footer.visible = not attachment.is_empty()
		if _viewer_attachment.text != attachment:
			_viewer_attachment.text = attachment
		_viewer_attachment.disabled = target.is_empty()
		_viewer_attachment.set_command_binding([] if target.is_empty() else ["attachment", viewer_id, target, reader_expanded])
		_set_label_text(_viewer_attachment_status, "NOT RETAINED LOCALLY" if target.is_empty() and not attachment.is_empty() else "")
		# Use public record data only. Private authoring metadata never enters
		# the visible reader, and archived packages do not claim installed state.
		var body_key: Array = ["body", record.body] if not record.body.is_empty() else ["fields", mail, weather, record.category, record.sample, record.size, record.fields.keys(), record.fields.values()]
		if body_key != _viewer_content_key:
			_viewer_content_key = body_key
			if not record.body.is_empty():
				_set_label_text(_viewer_body, record.body)
			elif media:
				_set_label_text(_viewer_body, "")
			elif weather:
				_set_label_text(_viewer_body, _weather_body(record))
			else:
				var lines := PackedStringArray()
				for field in record.fields:
					if not mail or field not in ["sender", "attachment", "attachment_id"]:
						lines.append("%s: %s" % [field, record.fields[field]])
				_set_label_text(_viewer_body, "\n".join(lines))
		_schedule_overflow_meta()
		return
	_viewer_content_key = []
	_viewer_package_art.hide()
	_set_media_layout(false)
	_set_label_text(_reader_status, "RECORD UNAVAILABLE")
	_set_label_text(_summary, "RECORD EXPIRED / UNAVAILABLE")
	_set_label_text(_library_summary, "Record reader")
	_set_label_text(_viewer_mode, "TITLE:")
	_set_label_text(_viewer_title, "RECORD NOT RETAINED")
	_set_label_text(_viewer_meta, "LOCAL ARCHIVE")
	_viewer_sender.hide()
	_viewer_footer.hide()
	_viewer_attachment.disabled = true
	_viewer_attachment.set_command_binding([])
	_set_label_text(_viewer_body, "The selected record is no longer available. Return to the register.")
	_schedule_overflow_meta()

func set_category(name: String) -> void:
	if workspace != "ARCHIVE" or (not name.is_empty() and name not in FILTERS):
		return
	if not viewer_id.is_empty():
		# The selected binder returns to its browser; another binder opens
		# that collection. Blank shelf returns straight to the dashboard.
		if name != category:
			library_id = ""
			library_page = 0
			_initial_browser_scroll = 0
		category = name
		active_pane = "generated" if category.is_empty() else "library"
		_reset_double_click()
		index_requested.emit()
		return
	category = "" if name == category else name
	active_pane = "generated" if category.is_empty() else "library"
	library_id = ""
	library_page = 0
	_reset_double_click()
	_sync_register()

func close_binder() -> bool:
	if workspace != "ARCHIVE" or (category.is_empty() and viewer_id.is_empty()):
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
		var at := _record_index("library", id)
		if at < 0:
			return
		active_pane = "library"
		library_id = id
		library_page = floori(at / float(LIBRARY_ROWS))
	else:
		var at := _record_index("generated", id)
		if at < 0:
			return
		_reveal_generated_record(id)
		at = int(_generated_projection_indices.get(id,-1))
		active_pane = "generated"
		generated_id = id
		generated_page = floori(at / float(ROWS))
	_reset_double_click()
	_sync_register()

func move_selection(direction: int) -> void:
	if not _visible.is_empty():
		var first := (generated_page * ROWS) if active_pane == "generated" else (library_page * LIBRARY_ROWS)
		var target := first if _index < 0 else _index + direction
		select_record(_visible[clampi(target, 0, _visible.size() - 1)].id)

func _page_pane(pane: String, direction: int) -> void:
	active_pane = pane
	if pane == "generated":
		generated_page += direction
		generated_id = ""
	else:
		library_page += direction
		library_id = ""
	_reset_double_click()
	if not viewer_id.is_empty():
		index_requested.emit()
		return
	_sync_register()

func change_page(direction: int) -> void:
	_page_pane(active_pane, direction)

func toggle_sort() -> void:
	if category.is_empty() or not viewer_id.is_empty():
		return
	newest_first = not newest_first
	_reset_double_click()
	_sync_visible()
	var at := _record_index("library", library_id)
	library_page = floori(at / float(LIBRARY_ROWS)) if at >= 0 else 0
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

# Contextual held keys bind to the exact intended next/previous identity,
# not just the current selection, which may remain unchanged on receipt.
func command_context(action: String) -> Array:
	var result := [position()]
	if action in ["prev", "next"] and not _visible.is_empty():
		var first := generated_page * ROWS if active_pane == "generated" else library_page * LIBRARY_ROWS
		var target := first if _index < 0 else _index + (-1 if action == "prev" else 1)
		result.append(_visible[clampi(target, 0, _visible.size() - 1)].id)
	elif action in ["page_prev", "page_next"]:
		var first := generated_page * ROWS if active_pane == "generated" else library_page * LIBRARY_ROWS
		var capacity := ROWS if active_pane == "generated" else LIBRARY_ROWS
		var target := first + (-capacity if action == "page_prev" else capacity)
		if target >= 0 and target < _visible.size():
			result.append(_visible[target].id)
	return result

func execute(action: String) -> void:
	match action:
		"prev": move_selection(-1)
		"next": move_selection(1)
		"open": open_selected()
		"page_prev": change_page(-1)
		"page_next": change_page(1)
		"sort": toggle_sort()
