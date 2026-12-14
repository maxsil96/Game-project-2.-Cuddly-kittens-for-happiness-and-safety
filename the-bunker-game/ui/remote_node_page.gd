extends VBoxContainer
## Local remote-access instrument. All remote data comes from detached
## observations; navigation and presentation never advance the transport.
signal command_requested(command: Dictionary)
signal view_local_requested(id: String)
signal selection_changed
signal log_changed
const Palettes = preload("res://ui/palettes.gd")
const CommandButton = preload("res://ui/command_button.gd")
const InstrumentDraw = preload("res://ui/instrumentation/instrument_draw.gd")
const Capacity = preload("res://ui/instrumentation/route_capacity.gd")
const UploadConfirmation = preload("res://ui/instrumentation/upload_confirmation.gd")
const UploadStatus = preload("res://ui/instrumentation/upload_ram_status.gd")
const WeatherPackage = preload("res://simulation/data/weather_reporting_package.gd")
const WeatherReport = preload("res://simulation/data/weather_routine_report.gd")

var palette_id: String
var target: String
var service := "OVERVIEW"
var selected_content := ""
var selected_package := ""
var _installed_workspace: HBoxContainer
var _installed_empty: Label
var _installed_detail: VBoxContainer
var _installed_count: Label
var _installed_button: CommandButton
var _installed_title: Label
var _installed_ack: Label
var _installed_package_id: Label
var _installed_records: Dictionary = {}
var _snapshot: Dictionary = {}
var _possessed: Dictionary = {}
var _title: Label
var _org_mark: NodeIdentity
var _organization: Label
var _tx: Label
var _rx: Label
var _status_tiles: HBoxContainer
var _status_values: Dictionary = {}
var _status_register: VBoxContainer
var _status_provenance: Label
var _overview_role: Label
var _overview_records: Label
var _overview_route_heading: Label
var _repository_heading: HBoxContainer
var _repository_count: Label
var _repository_detail: VBoxContainer
var _repository_title: Label
var _repository_state: Label
var _entry_meta: Dictionary = {}
var _workspace: PanelContainer
var _columns: HBoxContainer
var _sidebar_panel: PanelContainer
var _upload_panel: PanelContainer
var _overview_register: VBoxContainer
var _preferred_route: Label
var _upload_identity: Label
var _upload_package_info: Label
var _upload_progress: ProgressBar
var _upload_frame: Label
var _upload_ram_id := ""
var _log_panel: PanelContainer
var _log_scroll: ScrollContainer
var _log_button: CommandButton
var expanded_log := false
var _identity: NodeIdentity
var _route_metrics: Label
var _capacity_limit: Label
var _capacity_summary: Label
var _medium_lamps: Control
# 0 = absent, 1 = in path, 2 = limiting. No route means all off.
var _medium_states: Array = [0,0,0]
var _record_info: Label
var _cache_summary: Label
var _connection: Label
var _route: Label
var _service_stamp: Label
var _heading: Label
var _details: Label
var _entries: VBoxContainer
var _entry_buttons: Dictionary = {}
var _entry_ids: Array = []
var _service_buttons: Dictionary = {}
var _progress: Label
var _bar: ProgressBar
var _console: VBoxContainer
var _journal_heading: HBoxContainer
var _journal_empty: Label
var _journal_rows: Array = []
var _journal_events: Array = []
var _journal_expanded := false
var _progress_caption: Label
var _notice: Label
var _buttons: Dictionary = {}
var _commands: Dictionary = {}
var _upload_button: CommandButton
var _upload_label: Label
var _upload_dialog: UploadConfirmation
var _upload_preview: Dictionary = {}
var _upload_ram: Array = ["EMPTY","","muted"]

func _init(palette: String, node: String, context: Dictionary = {}) -> void:
	palette_id = palette
	target = node
	service = context.get("service", "OVERVIEW")
	selected_content = context.get("content", "")
	selected_package = context.get("package", "")

func position() -> Dictionary:
	return {"service": service, "content": selected_content, "package": selected_package}

func _label(parent: Control, text: String, pixels: int, role: String = "text") -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", Palettes.color(palette_id, role))
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(label)
	return label

func _panel(parent: Control, expand: bool = false) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Palettes.style(palette_id, "background", "border_bright"))
	if expand:
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 3)
	panel.add_child(stack)
	return stack

func _button(parent: Control, caption: String, callback: Callable) -> CommandButton:
	var button := CommandButton.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 12)
	button.custom_minimum_size.y = 25
	button.command_pressed.connect(callback)
	parent.add_child(button)
	return button

func _ready() -> void:
	add_theme_constant_override("separation", 5)
	var header := _panel(self)
	var line := HBoxContainer.new()
	header.add_child(line)
	_identity = NodeIdentity.new()
	_identity.palette_id = palette_id
	_identity.custom_minimum_size = Vector2(30, 26)
	line.add_child(_identity)
	_org_mark = NodeIdentity.new()
	_org_mark.palette_id = palette_id
	_org_mark.custom_minimum_size = Vector2(30, 26)
	line.add_child(_org_mark)
	_title = _label(line, target + " // REMOTE ACCESS", 15, "text_bright")
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title.size_flags_stretch_ratio = 1.5
	# Compact fixed-width route summary between identity and connectivity.
	# Reserve the same space when offline so nothing shifts on acquisition.
	_capacity_summary = _label(line,"CAP --",12,"text_bright")
	_capacity_summary.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_capacity_summary.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_capacity_summary.custom_minimum_size.x = 96
	_capacity_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_capacity_summary.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_capacity_summary.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_medium_lamps = Control.new()
	_medium_lamps.custom_minimum_size = Vector2(126,20)
	_medium_lamps.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_medium_lamps.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_medium_lamps.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_medium_lamps.draw.connect(_draw_medium_lamps)
	_medium_lamps.resized.connect(_medium_lamps.queue_redraw)
	line.add_child(_medium_lamps)
	_connection = _label(line, "UNVERIFIED", 12, "warning")
	_connection.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_connection.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var org_line := HBoxContainer.new()
	header.add_child(org_line)
	_organization = _label(org_line, "", 10, "muted")
	_organization.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_route_metrics = _label(org_line, "", 10, "accent")
	_route_metrics.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_route_metrics.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tx = _label(org_line, "TX --", 11, "muted")
	_rx = _label(org_line, "RX --", 11, "muted")
	for lamp in [_tx, _rx]:
		lamp.size_flags_horizontal = Control.SIZE_SHRINK_END
		lamp.custom_minimum_size.x = 62
		lamp.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Left column is a fixed navigation register and a separate upload
	# surface. The right column owns the detail pane and exchange log.
	# Neither variable text nor retained journal rows can grow the shell.
	_columns = HBoxContainer.new()
	_columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_columns.add_theme_constant_override("separation",6)
	add_child(_columns)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 144
	left.add_theme_constant_override("separation",5)
	_columns.add_child(left)
	var sidebar := _panel(left)
	_sidebar_panel = sidebar.get_parent() as PanelContainer
	_label(sidebar,"// NAVIGATION",11,"accent")
	for name in ["OVERVIEW", "STATUS", "SERVICES", "REPOSITORY"]:
		var button := _button(sidebar, name, select_service.bind(name))
		button.toggle_mode = true
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.icon = _service_icon(name)
		button.expand_icon = false
		button.clip_text = true
		button.custom_minimum_size.y = 22
		button.add_theme_font_size_override("font_size",11)
		button.add_theme_constant_override("icon_max_width", 14)
		_service_buttons[name] = button
	# Keep the upload register compact but dock its bottom edge to the
	# same column boundary as the exchange log, including expanded mode.
	var upload_spacer := Control.new()
	upload_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	upload_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(upload_spacer)
	var upload := _panel(left)
	_upload_panel = upload.get_parent() as PanelContainer
	_label(upload,"// UPLOAD RAM",11,"accent")
	_label(upload,"STAGED PACKAGE",9,"muted")
	_upload_identity = _label(upload,"EMPTY",16,"text_bright")
	_upload_identity.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_upload_package_info = _label(upload,"",10,"muted")
	_upload_package_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	upload.add_child(HSeparator.new())
	_upload_label = _label(upload,"",10,"muted")
	_upload_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_upload_frame = _label(upload,"",9,"text")
	_upload_frame.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_upload_frame.hide()
	_upload_progress = ProgressBar.new()
	_upload_progress.custom_minimum_size.y = 7
	_upload_progress.show_percentage = false
	_upload_progress.add_theme_stylebox_override("background",Palettes.style(palette_id,"panel_alt","border"))
	_upload_progress.add_theme_stylebox_override("fill",Palettes.style(palette_id,"active_bg","accent"))
	upload.add_child(_upload_progress)
	_upload_progress.hide()
	_upload_button = _button(upload,"UPLOAD",_open_upload)
	_upload_button.clip_text = true
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation",5)
	_columns.add_child(right)
	var main := _panel(right, true)
	_workspace = main.get_parent() as PanelContainer
	_heading = _label(main, "", 14, "accent")
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	main.add_child(scroll)
	_style_scrollbar(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 3)
	scroll.add_child(body)
	# Each page owns a distinct register; no generic repeated node prose.
	_details = _label(body, "", 11,"muted")
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_build_installed_workspace(body)
	_overview_register = VBoxContainer.new()
	_overview_register.add_theme_constant_override("separation",5)
	body.add_child(_overview_register)
	var overview_metrics := HBoxContainer.new()
	overview_metrics.add_theme_constant_override("separation",4)
	_overview_register.add_child(overview_metrics)
	_overview_role = _metric_cell(overview_metrics,"NODE ROLE")
	_cache_summary = _metric_cell(overview_metrics,"CACHE ENTRIES")
	_overview_records = _metric_cell(overview_metrics,"LOCAL RECORDS")
	_service_stamp = _label(_overview_register,"",10,"muted")
	_service_stamp.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_overview_register.add_child(HSeparator.new())
	_overview_route_heading = _section_label(_overview_register,"PREFERRED TRANSMISSION PATH")
	_route = _label(_overview_register,"",11,"text_bright")
	_route.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_preferred_route = _label(_overview_register,"",10,"muted")
	_preferred_route.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_capacity_limit = _label(_overview_register,"",10,"text")
	_capacity_limit.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_capacity_limit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_capacity_limit.hide()
	_status_register = VBoxContainer.new()
	_status_register.add_theme_constant_override("separation",5)
	body.add_child(_status_register)
	_status_provenance = _label(_status_register,"",10,"muted")
	_status_provenance.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_tiles = HBoxContainer.new()
	_status_tiles.add_theme_constant_override("separation",4)
	_status_register.add_child(_status_tiles)
	for field in ["CONTACT", "SAT TERMINALS", "FORWARDING"]:
		var tile := _panel(_status_tiles, true)
		_label(tile, field, 10, "muted")
		var value := _label(tile, "--", 12, "text_bright")
		value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_status_values[field] = value
	_status_register.hide()
	_status_tiles.hide()
	_repository_heading = HBoxContainer.new()
	body.add_child(_repository_heading)
	_repository_count = _label(_repository_heading,"",10,"muted")
	var table_heading := _label(_repository_heading,"STATE     SIZE",10,"muted")
	table_heading.custom_minimum_size.x = 150
	table_heading.size_flags_horizontal = Control.SIZE_SHRINK_END
	table_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_entries = VBoxContainer.new()
	_entries.add_theme_constant_override("separation",2)
	body.add_child(_entries)
	_repository_detail = _panel(body)
	_section_label(_repository_detail,"SELECTED RECORD")
	_repository_title = _label(_repository_detail,"",14,"text_bright")
	_repository_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_record_info = _label(_repository_detail, "", 10, "muted")
	_record_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_repository_state = _label(_repository_detail,"",11,"text")
	_repository_state.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_repository_detail.get_parent().hide()
	var detail_spacer := Control.new()
	detail_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(detail_spacer)
	# Multiple queued/active exchanges can also grow the transfer summary.
	# Keep it in the already scrollable detail body rather than allowing
	# a multi-line label to push the footer beyond the terminal.
	_progress = _label(body, "", 11, "text_bright")
	_progress.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_progress_caption = _label(main,"",9,"muted")
	_progress_caption.hide()
	_bar = ProgressBar.new()
	_bar.custom_minimum_size.y = 10
	_bar.show_percentage = false
	_bar.add_theme_stylebox_override("background", Palettes.style(palette_id, "panel_alt", "border"))
	_bar.add_theme_stylebox_override("fill", Palettes.style(palette_id, "active_bg", "accent"))
	main.add_child(_bar)
	var actions := HBoxContainer.new()
	main.add_child(actions)
	for slot in [2, 3, 4, 5]:
		var button := _button(actions, "", execute_slot.bind(slot))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_buttons[slot] = button
		button.hide()
	var log := _panel(right)
	_log_panel = log.get_parent() as PanelContainer
	var log_header := HBoxContainer.new()
	log.add_child(log_header)
	_label(log_header, "// LOCAL EXCHANGE LOG", 11, "accent")
	_log_button = _button(log_header, "EXPAND", toggle_log)
	_log_button.set_command_binding([target, "log", expanded_log])
	_log_button.custom_minimum_size.y = 20
	_log_button.add_theme_font_size_override("font_size", 11)
	_log_scroll = ScrollContainer.new()
	_log_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_log_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_scroll.custom_minimum_size.y = 80
	_log_scroll.clip_contents = true
	log.add_child(_log_scroll)
	_style_scrollbar(_log_scroll)
	_build_journal(_log_scroll)
	_notice = _label(self, "LOCAL TERMINAL READY", 11, "muted")
	_notice.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	# Late non-container host: modal geometry is independent of VBox minimums.
	_upload_dialog = UploadConfirmation.new(palette_id)
	_notice.add_child(_upload_dialog)
	_upload_dialog.z_index = 10
	_upload_dialog.confirmed.connect(_confirm_upload)
	_upload_dialog.canceled.connect(cancel_upload_preview)
	resized.connect(_schedule_upload_fit)
	_notice.item_rect_changed.connect(_schedule_upload_fit)
	if get_parent() is HBoxContainer:
		get_parent().resized.connect(_schedule_upload_fit)

func _metric_cell(parent: Control, heading: String) -> Label:
	var tile := _panel(parent,true)
	_label(tile,heading,9,"muted").text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var value := _label(tile,"",15,"text_bright")
	value.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return value

func _section_label(parent: Control, caption: String) -> Label:
	var label := _label(parent,caption,10,"accent")
	var style := Palettes.style(palette_id,"panel_alt","border")
	style.content_margin_top = 1
	style.content_margin_bottom = 1
	style.content_margin_left = 4
	style.content_margin_right = 4
	label.add_theme_stylebox_override("normal",style)
	return label

# One bounded reusable journal, independent of the model ledger.
# The collapsed snapshot has at most five events; expanded at most 24.
func _journal_line(parent: Control, titles: Array) -> Array:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",5)
	parent.add_child(row)
	var cells: Array = []
	# Compact left-aligned columns share the same widths in every row.
	# Long outcome captions retain room without pushing LINK to the rim.
	var widths := [84,86,128,56]
	for i in range(4):
		var label := _label(row,str(titles[i]),9,"muted")
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.custom_minimum_size.x = widths[i]
		label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		cells.append(label)
	return [row,cells]

func _build_journal(parent: Control) -> void:
	# Explicit internal gutter keeps journal text clear of the native
	# vertical scrollbar even when it appears after a layout change.
	var inset := MarginContainer.new()
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inset.add_theme_constant_override("margin_left",2)
	inset.add_theme_constant_override("margin_right",12)
	parent.add_child(inset)
	_console = VBoxContainer.new()
	_console.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_console.add_theme_constant_override("separation",0)
	inset.add_child(_console)
	var heading := _journal_line(_console,["TIME","ACTION","STATE","LINK"])
	_journal_heading = heading[0]
	_journal_heading.hide()
	_journal_empty = _label(_console,"NO RETAINED EXCHANGES",10,"muted")
	for i in range(24):
		var register := VBoxContainer.new()
		register.add_theme_constant_override("separation",0)
		_console.add_child(register)
		var entry := _journal_line(register,["","","",""])
		var detail := _label(register,"",9,"muted")
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_journal_rows.append([register,entry[1],detail])
		register.hide()

func _sync_journal() -> void:
	var events: Array = _snapshot.events
	if events == _journal_events and expanded_log == _journal_expanded:
		return
	_journal_events = events.duplicate(true)
	_journal_expanded = expanded_log
	_journal_heading.visible = not events.is_empty()
	_journal_empty.visible = events.is_empty()
	for i in range(_journal_rows.size()):
		var entry: Array = _journal_rows[i]
		var register: VBoxContainer = entry[0]
		register.visible = i < events.size()
		if not register.visible:
			continue
		var event: Dictionary = events[i]
		var cells: Array = entry[1]
		cells[0].text = _stamp(event.time)
		cells[1].text = str(event.action)
		cells[2].text = str(event.outcome)
		cells[2].add_theme_color_override("font_color",Palettes.color(palette_id,"accent" if event.outcome in ["RECEIVED","COMPLETE"] else ("warning" if event.outcome in ["FAILED","REJECTED","TIMEOUT","UNCERTAIN"] else "text")))
		cells[3].text = str(event.uplink) if not str(event.uplink).is_empty() else "--"
		var detail: Label = entry[2]
		detail.visible = expanded_log
		detail.text = "#%06d / %s / REF %d%s" % [event.id,event.kind,event.reference," / "+event.edge if not event.edge.is_empty() else ""] if expanded_log else ""

func _style_scrollbar(scroll: ScrollContainer) -> void:
	var bar := scroll.get_v_scroll_bar()
	bar.custom_minimum_size.x = 6
	for state in ["scroll","scroll_focus","grabber","grabber_highlight","grabber_pressed"]:
		var track: bool = state in ["scroll","scroll_focus"]
		var style := Palettes.style(palette_id,"background" if track else ("border_bright" if state == "grabber" else "accent"),"border")
		style.content_margin_left = 1
		style.content_margin_right = 1
		style.content_margin_top = 2
		style.content_margin_bottom = 2
		bar.add_theme_stylebox_override(state,style)

# Placeholder design identities, deliberately noncanonical presentation
# metadata. They are never used by discovery, route or service admission.
func _placeholder_org(kind: String, orbit: String) -> Array[String]:
	if kind == "WEATHER":
		return ["PMO", "POLAR METEOROLOGICAL OFFICE"]
	if kind == "ORBITAL":
		if orbit == "HEO":
			return ["SCD", "STRATEGIC COMMS DIRECTORATE"]
		return ["ONA", "ORBITAL NETWORK AUTHORITY"]
	return ["RRS", "REGIONAL RELAY SERVICE"]

func _service_icon(name: String) -> Texture2D:
	var paths: Dictionary = {
		"OVERVIEW": '<rect x="3" y="3" width="12" height="12"/><path d="M6 9h6M9 6v6"/>',
		"STATUS": '<path d="M2 9h4l2-5 3 10 2-5h3"/>',
		"SERVICES": '<rect x="3" y="3" width="12" height="12"/><path d="M6 6h6v6H6zM9 1v2m0 12v2M1 9h2m12 0h2"/>',
		"REPOSITORY": '<path d="M2 5h6l2 2h6v8H2zM2 5V3h6"/>'}
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="18" height="18" viewBox="0 0 18 18"><g fill="none" stroke="#%s" stroke-width="1.4">%s</g></svg>' % [Palettes.color(palette_id, "text_bright").to_html(false), paths[name]]
	var image := Image.new()
	image.load_svg_from_string(svg)
	return ImageTexture.create_from_image(image)

func _schedule_upload_fit() -> void:
	_fit_upload.call_deferred()

func _fit_upload() -> void:
	if not is_instance_valid(_upload_dialog) or not _upload_dialog.visible:
		return
	# In the installed terminal the contextual NETWORK map is a sibling
	# in the same HBox. Cover the entire page workspace, not just this
	# right-hand terminal; the shell/MFD rail remains outside the overlay.
	var host: Control = self
	if get_parent() is HBoxContainer:
		host = get_parent()
	var local_rect: Rect2 = _notice.get_global_transform().affine_inverse() * host.get_global_rect()
	_upload_dialog.position = local_rect.position
	_upload_dialog.fit(local_rect.size)

func _open_upload() -> void:
	if _upload_preview.is_empty() or expanded_log or _upload_dialog.visible:
		return
	for button in _buttons.values():
		button.cancel_command_press()
	_upload_dialog.present(_upload_preview)
	_fit_upload()
	_sync()
	selection_changed.emit()

func cancel_upload_preview() -> bool:
	if not is_instance_valid(_upload_dialog) or not _upload_dialog.visible:
		return false
	_upload_dialog.close()
	_sync()
	selection_changed.emit()
	return true

func _confirm_upload() -> void:
	if not _upload_dialog.visible:
		return
	var held: Dictionary = _upload_dialog.preview.duplicate(true)
	cancel_upload_preview()
	command_requested.emit({"action":"confirm_upload","target":target,"preview":held})

func toggle_log() -> void:
	if _upload_dialog.visible:
		return
	expanded_log = not expanded_log
	_workspace.visible = not expanded_log
	_log_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL if expanded_log else Control.SIZE_FILL
	_log_button.text = "COLLAPSE" if expanded_log else "EXPAND"
	_log_button.set_command_binding([target, "log", expanded_log])
	_log_scroll.scroll_vertical = 0
	for button in _buttons.values():
		button.cancel_command_press()
	_sync()
	log_changed.emit()
	selection_changed.emit()

func _sync_status_tiles(node: Dictionary) -> void:
	_status_register.visible = service == "STATUS"
	_status_tiles.visible = service == "STATUS"
	var report: Dictionary = node.report
	var quality: String = node.equipment_observation.quality
	var equipment: Dictionary = report.get("equipment", {})
	var values := {"CONTACT": "UNKNOWN" if report.is_empty() else "RESPONDED",
		"SAT TERMINALS": "--" if report.is_empty() else "%d / %d" % [equipment.functioning_sat_terminals, node.definition.dishes],
		"FORWARDING": "--" if report.is_empty() else ("ENABLED" if equipment.forwarding else "DISABLED")}
	for field in _status_values:
		var label: Label = _status_values[field]
		label.text = values[field]
		label.add_theme_color_override("font_color", Palettes.color(palette_id, "text_bright" if quality == "CURRENT" else "muted"))

func _stamp(seconds: int) -> String:
	if seconds < 0:
		return "NOT RECEIVED"
	return "T+%02d:%02d:%02d" % [seconds / 3600, (seconds / 60) % 60, seconds % 60]

func _reported() -> Array:
	return _snapshot.get("observations", {}).get("DISCOVER", {}).get("data", {}).get("services", [])

func _local_page(name: String) -> bool:
	return name in ["OVERVIEW","SERVICES"]

func _page_available(name: String) -> bool:
	return _service_buttons.has(name) and (_local_page(name) or name in _reported())

# A local inventory projection, not a remote discovery or a health reading.
# The receipt ledger is the sole authority here; captions and pending jobs
# cannot establish an installation. The current protocol supports WXR only.
func _received_installations() -> Dictionary:
	var ack: Dictionary = _snapshot.get("observations",{}).get("UPLOAD",{})
	if ack.get("data",{}).get("package","") != WeatherPackage.ID:
		return {}
	if not ack.get("received_at") is int or ack.received_at < 0:
		return {}
	return {WeatherPackage.ID: {"received_at":ack.received_at}}

func _build_installed_workspace(parent: Control) -> void:
	_installed_workspace = HBoxContainer.new()
	_installed_workspace.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_installed_workspace.add_theme_constant_override("separation",5)
	parent.add_child(_installed_workspace)
	var inventory := _panel(_installed_workspace)
	inventory.get_parent().custom_minimum_size.x = 124
	_label(inventory,"KNOWN PACKAGES",10,"muted")
	_installed_count = _label(inventory,"0 CONFIRMED",10,"text")
	_installed_button = _button(inventory,"WXR 1.0",_select_package.bind(WeatherPackage.ID))
	_installed_button.toggle_mode = true
	_installed_button.clip_text = true
	_installed_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_installed_button.hide()
	var detail := _panel(_installed_workspace,true)
	_installed_empty = _label(detail,"NO CONFIRMED INSTALLED SOFTWARE\n\nOnly received installation acknowledgments appear here. Remote inventory has not been queried.",11,"muted")
	_installed_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_installed_detail = VBoxContainer.new()
	_installed_detail.add_theme_constant_override("separation",4)
	detail.add_child(_installed_detail)
	_label(_installed_detail,"SELECTED SERVICE",9,"muted")
	_installed_title = _label(_installed_detail,"%s %s" % [WeatherPackage.MANIFEST.code,WeatherPackage.MANIFEST.rev],19,"text_bright")
	_label(_installed_detail,WeatherPackage.definition().title,11,"text").autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_installed_package_id = _label(_installed_detail,WeatherPackage.ID,9,"muted")
	_installed_package_id.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_installed_detail.add_child(HSeparator.new())
	var facts := HBoxContainer.new()
	_installed_detail.add_child(facts)
	var install := VBoxContainer.new()
	install.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	facts.add_child(install)
	_label(install,"INSTALLATION",9,"muted")
	_label(install,"ACK CONFIRMED",12,"accent").autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var activation := VBoxContainer.new()
	activation.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	facts.add_child(activation)
	_label(activation,"ACTIVATION POLICY",9,"muted")
	_label(activation,"AUTOMATIC",12,"text_bright")
	_installed_ack = _label(_installed_detail,"",10,"muted")
	_installed_ack.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_installed_detail.add_child(HSeparator.new())
	_label(_installed_detail,"// REPORTING POLICY",10,"accent")
	var policy := HBoxContainer.new()
	_installed_detail.add_child(policy)
	var initial := VBoxContainer.new()
	initial.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	policy.add_child(initial)
	_label(initial,"FIRST OPPORTUNITY",9,"muted")
	_label(initial,"+%d s" % WeatherReport.INITIAL_DELAY,15,"text_bright")
	var cadence := VBoxContainer.new()
	cadence.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	policy.add_child(cadence)
	_label(cadence,"ROUTINE INTERVAL",9,"muted")
	_label(cadence,"%d s" % WeatherReport.INTERVAL,15,"text_bright")
	_label(_installed_detail,"EVENT REPORTING / SUPPORTED",10,"text")
	_label(_installed_detail,"Operational health not established by installation ACK. Reports depend on availability and weather conditions.",10,"muted").autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label(_installed_detail,"NO CONFIGURABLE PARAMETERS",10,"muted")
	_installed_detail.hide()
	_installed_workspace.hide()

func _select_package(id: String) -> void:
	if service != "SERVICES" or expanded_log or _upload_dialog.visible or not _installed_records.has(id):
		return
	selected_package = id
	_sync_installed_workspace()
	selection_changed.emit()

func _sync_installed_workspace() -> void:
	_installed_workspace.visible = service == "SERVICES"
	if service != "SERVICES":
		_installed_button.set_command_binding([])
		return
	_installed_records = _received_installations()
	if not _installed_records.has(selected_package):
		selected_package = "" if _installed_records.is_empty() else WeatherPackage.ID
	var known := _installed_records.has(WeatherPackage.ID)
	_installed_count.text = "%d CONFIRMED" % _installed_records.size()
	_installed_button.visible = known
	_installed_button.disabled = expanded_log or _upload_dialog.visible
	_installed_button.set_pressed_no_signal(known and selected_package == WeatherPackage.ID)
	_installed_button.set_command_binding([target,"SERVICES",WeatherPackage.ID] if known and not _installed_button.disabled else [])
	_installed_empty.visible = selected_package.is_empty()
	_installed_detail.visible = known and selected_package == WeatherPackage.ID
	_installed_ack.text = "INSTALL ACK / RX "+_stamp(_installed_records[WeatherPackage.ID].received_at) if known else ""

func _job(kind: String, content: String = "") -> Dictionary:
	var jobs: Dictionary = _snapshot.get("jobs", {})
	for id in jobs:
		var job: Dictionary = jobs[id]
		if job.request.kind == kind and job.request.content == content:
			var result := job.duplicate(true)
			result["id"] = id
			return result
	return {}

func _reachable() -> bool:
	return _snapshot.get("node", {}).get("status") == "REACHABLE"

func _command(action: String, content: String = "", job_id: int = 0) -> Dictionary:
	return {"action": action, "target": target, "content": content, "job_id": job_id}

# Called only on an explicit OPEN, never from periodic refresh or workspace
# restoration. Unreachable nodes remain entirely local.
func initial_discovery() -> void:
	if service == "SERVICES" or not _reachable():
		return
	if not _snapshot.get("observations", {}).has("DISCOVER") and _job("DISCOVER").is_empty():
		command_requested.emit(_command("discover"))
	else:
		_request_unloaded_service()

func _request_unloaded_service() -> void:
	if not _reachable():
		return
	if service == "REPOSITORY" and not _snapshot.observations.has("INDEX") and _job("INDEX").is_empty():
		command_requested.emit(_command("index"))
	elif service == "STATUS" and _snapshot.node.report.is_empty() and _snapshot.node.can_query:
		command_requested.emit(_command("query"))

func select_service(name: String) -> void:
	if _upload_dialog.visible or expanded_log:
		return
	if not _page_available(name):
		return
	if name == service:
		_service_buttons[name].set_pressed_no_signal(true)
		return
	for button in _entry_buttons.values():
		button.cancel_command_press()
	for button in _buttons.values():
		button.cancel_command_press()
	service = name
	_sync()
	selection_changed.emit()
	_request_unloaded_service()

func select_content(id: String) -> void:
	if _upload_dialog.visible or expanded_log or service != "REPOSITORY":
		return
	if id not in _entry_ids:
		return
	selected_content = id
	_sync()
	selection_changed.emit()

func refresh(snapshot: Dictionary, possessed: Dictionary, upload: Dictionary = {}, ram: Dictionary = {}) -> void:
	var ram_fields := UploadStatus.fields(ram)
	var ram_id: String = ram.get("id","")
	if snapshot == _snapshot and possessed == _possessed and upload == _upload_preview and ram_fields == _upload_ram and ram_id == _upload_ram_id:
		return
	_snapshot = snapshot
	_possessed = possessed
	_upload_preview = upload.duplicate(true)
	_upload_ram = ram_fields
	_upload_ram_id = ram_id
	if _upload_dialog.visible and _upload_dialog.preview != _upload_preview:
		cancel_upload_preview()
		show_result({"accepted":false,"message":"UPLOAD PREVIEW CANCELED / PACKAGE OR ROUTE CHANGED"})
	if not _page_available(service):
		service = "OVERVIEW"
	_sync()

func _sync_entries(entries: Array) -> void:
	var ids: Array = []
	for entry in entries:
		ids.append(entry.id)
	if ids != _entry_ids:
		for child in _entries.get_children():
			_entries.remove_child(child)
			child.queue_free()
		_entry_buttons.clear()
		_entry_meta.clear()
		_entry_ids = ids
		for id in ids:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation",4)
			_entries.add_child(row)
			var button := _button(row, "", select_content.bind(id))
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.toggle_mode = true
			button.clip_text = true
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.custom_minimum_size.y = 23
			button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			_entry_buttons[id] = button
			var state := _label(row,"",10,"muted")
			state.custom_minimum_size.x = 78
			state.size_flags_horizontal = Control.SIZE_SHRINK_END
			state.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			state.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			state.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			var bytes := _label(row,"",10,"text")
			bytes.custom_minimum_size.x = 68
			bytes.size_flags_horizontal = Control.SIZE_SHRINK_END
			bytes.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			bytes.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			bytes.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			_entry_meta[id] = [state,bytes]
	if selected_content not in ids:
		selected_content = "" if ids.is_empty() else ids[0]
	for entry in entries:
		var button: CommandButton = _entry_buttons[entry.id]
		var job := _job("DOWNLOAD", entry.id)
		var status: String = "LOCAL" if _possessed.has(entry.id) else job.get("state", "REMOTE")
		button.text = str(entry.title)
		button.set_pressed_no_signal(entry.id == selected_content)
		button.disabled = expanded_log or _upload_dialog.visible
		button.set_command_binding([] if button.disabled else [target,"REPOSITORY",entry.id])
		_entry_meta[entry.id][0].text = status
		_entry_meta[entry.id][0].add_theme_color_override("font_color",Palettes.color(palette_id,"accent" if status=="LOCAL" else ("warning" if status=="INTERRUPTED" else "muted")))
		_entry_meta[entry.id][1].text = "%d B" % entry.size

# Orbital crosslinks and satellite-ground legs belong to SAT; native
# identity is explicit. Legacy untyped terrestrial links remain unknown,
# rather than inventing a medium for a directory entry without one.
func _sync_capacity_summary(route: Dictionary) -> void:
	var states := Capacity.states(route)
	var rate: int = route.get("capacity_detail",{}).get("rate",0)
	_capacity_summary.text = "CAP %d B/s" % rate if rate > 0 else "CAP --"
	_capacity_summary.add_theme_color_override("font_color",Palettes.color(palette_id,"text_bright" if rate > 0 else "muted"))
	if states != _medium_states:
		_medium_states = states
		_medium_lamps.queue_redraw()

func _medium_lamp_plans() -> Array:
	return Capacity.plans(_medium_lamps.size,_medium_states,palette_id)

func _draw_medium_lamps() -> void:
	if _medium_lamps.size.x < 72 or _medium_lamps.size.y < 12:
		return
	InstrumentDraw.draw_compact_annunciator_bank(_medium_lamps,_medium_lamp_plans(),true)

func _sync_capacity_limit(route: Dictionary) -> void:
	var line := Capacity.limit_text(route)
	_capacity_limit.text = line
	_capacity_limit.visible = not line.is_empty()
	if _capacity_limit.visible:
		_capacity_limit.add_theme_color_override("font_color",Palettes.color(palette_id,"muted" if route.capacity_detail.limiting[0].kind == "NATIVE" else "text_bright"))

func _sync() -> void:
	if _snapshot.is_empty():
		return
	var node: Dictionary = _snapshot.node
	var observations: Dictionary = _snapshot.observations
	var kind: String = node.definition.kind
	_identity.configure(kind, node.definition.get("orbit_class", ""))
	var org := _placeholder_org(kind, node.definition.get("orbit_class", ""))
	_org_mark.configure(org[0], "")
	_organization.text = "DRAFT ID / " + org[1]
	var traffic: Dictionary = _snapshot.get("traffic", {})
	for direction in ["tx", "rx"]:
		var lamp: Label = _tx if direction == "tx" else _rx
		var count: int = traffic.get(direction, 0)
		lamp.text = "%s %d B" % [direction.to_upper(), count]
		lamp.add_theme_color_override("font_color", Palettes.color(palette_id, "accent" if count > 0 else "muted"))
	_title.text = "%s / %s" % [target, node.definition.get("orbit_class", kind) if kind == "ORBITAL" else kind]
	var active := false
	var active_path: Dictionary = {}
	var selected_job := _job("DOWNLOAD", selected_content) if service == "REPOSITORY" else {}
	if selected_job.get("state") == "ACTIVE":
		active_path = selected_job.path
	else:
		for job in _snapshot.jobs.values():
			if job.state == "ACTIVE":
				active_path = job.get("path", {})
				break
		if active_path.is_empty():
			active_path = _snapshot.status_progress.get("path", {})
	active = not active_path.is_empty()
	var route: Dictionary = active_path if active else node.path
	_connection.text = "REACHABLE" if _reachable() else ("TRANSFER ACTIVE / UNVERIFIED" if active else "OFFLINE / " + str(node.status))
	_connection.add_theme_color_override("font_color", Palettes.color(palette_id, "accent" if _reachable() else "warning"))
	_route_metrics.text = "NO VERIFIED ROUTE" if route.is_empty() else "%s / %s / %.1f s" % ["ACTIVE" if active else "VERIFIED", route.uplink, route.get("latency_seconds", route.latency)]
	_sync_capacity_summary(route)
	_sync_capacity_limit(route)
	_overview_route_heading.text = "ACTIVE TRANSMISSION PATH" if active else "PREFERRED TRANSMISSION PATH"
	_route.text = "NO VERIFIED PATH" if route.is_empty() else "MERIDIAN > " + " > ".join(PackedStringArray(route.nodes))
	_preferred_route.visible = active and route != node.path
	_preferred_route.text = "PREFERRED / NO VERIFIED ROUTE" if node.path.is_empty() else "PREFERRED / MERIDIAN > " + " > ".join(PackedStringArray(node.path.nodes))
	_overview_register.visible = service == "OVERVIEW"
	for name in _service_buttons:
		var button: CommandButton = _service_buttons[name]
		button.visible = _page_available(name)
		button.set_pressed_no_signal(name == service)
		button.disabled = expanded_log or _upload_dialog.visible
		button.set_command_binding([target, name] if button.visible and not button.disabled else [])
	var register: Dictionary = observations.get("DISCOVER", {})
	_service_stamp.text = "REGISTER / NOT LOADED" if register.is_empty() else "REGISTER / RX " + _stamp(register.received_at)
	_heading.text = "// SERVICES / SOFTWARE INVENTORY" if service == "SERVICES" else "// " + service
	_details.visible = service == "STATUS" or service == "REPOSITORY"
	_sync_installed_workspace()
	var entries: Array = observations.get("INDEX", {}).get("data", {}).get("entries", [])
	_cache_summary.text = str(observations.size())
	_overview_records.text = str(_possessed.size())
	_sync_upload(kind)
	_entries.visible = service == "REPOSITORY"
	_repository_heading.visible = service == "REPOSITORY" and not entries.is_empty()
	_repository_detail.get_parent().hide()
	if service == "REPOSITORY":
		_sync_entries(entries)
		_repository_count.text = "%d RECORD(S)" % entries.size()
		for entry in entries:
			if entry.id != selected_content:
				continue
			_repository_detail.get_parent().show()
			_repository_title.text = str(entry.title)
			_record_info.text = "%s / %d B\nID / %s\nISSUED / %s" % [entry.get("category","DOCUMENT"),entry.size,entry.id,_stamp(entry.get("issued_at",-1))]
			var acquisition := _job("DOWNLOAD",entry.id)
			_repository_state.text = "LOCAL COPY AVAILABLE" if _possessed.has(entry.id) else ("REMOTE RECORD" if acquisition.is_empty() else "%s / %d OF %d B RECEIVED" % [acquisition.state,acquisition.received,entry.size])
			break
	_sync_status_tiles(node)
	_commands.clear()
	if service == "OVERVIEW":
		_overview_role.text = "FORWARDING" if node.definition.forward else "ENDPOINT"
		_details.text = ""
		if _reachable() and _job("DISCOVER").is_empty():
			_commands[2] = _command("discover")
	elif service == "STATUS":
		var report: Dictionary = node.report
		_details.text = "STATUS NOT RECEIVED" if report.is_empty() else "%s / RECEIVED OBSERVATION" % node.equipment_observation.quality
		_details.add_theme_color_override("font_color",Palettes.color(palette_id,"accent" if node.equipment_observation.quality=="CURRENT" else "muted"))
		_status_provenance.text = "NO RECEIVED EVIDENCE" if report.is_empty() else "ISS %s   /   RX %s%s" % [_stamp(report.get("issued_at",-1)),_stamp(report.received_at),"   /   ACK #%06d" % report.sequence if report.has("sequence") else ""]
		if node.can_query:
			_commands[2] = _command("query")
	elif service == "REPOSITORY":
		var index: Dictionary = observations.get("INDEX", {})
		_details.add_theme_color_override("font_color",Palettes.color(palette_id,"muted"))
		_details.text = "DIRECTORY NOT LOADED" if index.is_empty() else ("DIRECTORY RX %s" % _stamp(index.received_at)) + (" / NO RECORDS" if entries.is_empty() else "")
		if _reachable() and _job("INDEX").is_empty():
			_commands[2] = _command("index")
		var job := _job("DOWNLOAD", selected_content)
		if _possessed.has(selected_content):
			_commands[3] = _command("view_local", selected_content)
		elif not selected_content.is_empty():
			if job.is_empty() and _reachable():
				_commands[3] = _command("download", selected_content)
			elif job.get("state") == "INTERRUPTED" and _reachable():
				_commands[3] = _command("resume", selected_content, job.id)
			if not job.is_empty() and job.state != "RECEIVED":
				_commands[4] = _command("cancel", selected_content, job.id)
	# Metadata requests may also be canceled explicitly.
	var pending := _job("DISCOVER") if service == "OVERVIEW" else (_job("INDEX") if service == "REPOSITORY" else {})
	if not pending.is_empty():
		_commands[5] = _command("cancel", "", pending.id)
	_sync_progress()
	_sync_journal()
	if expanded_log or _upload_dialog.visible:
		_commands.clear()
	for slot in _buttons:
		var button: CommandButton = _buttons[slot]
		var command: Dictionary = _commands.get(slot, {})
		button.visible = not command.is_empty()
		button.disabled = command.is_empty()
		button.text = caption(slot)
		button.set_command_binding([] if command.is_empty() else [command, service])

# The upload register consumes the same local RAM and exact detached job
# evidence as the D4 command. Never inspect the private installed service.
func _sync_upload(kind: String) -> void:
	var status: Dictionary = _snapshot.get("weather_upload",{})
	var known_package := _upload_ram_id == WeatherPackage.ID
	_upload_identity.text = str(_upload_ram[1]) if not str(_upload_ram[1]).is_empty() else "EMPTY"
	_upload_package_info.text = str(_upload_ram[0])
	if known_package:
		_upload_package_info.text += "\n%d B / REUSABLE" % WeatherPackage.BYTES
	var caption: String = status.get("caption","")
	var job := _job("UPLOAD",WeatherPackage.ID)
	var readiness := ""
	if kind != WeatherPackage.TARGET_KIND:
		readiness = "INCOMPATIBLE" if known_package else "NO SUPPORTED PACKAGE"
	elif _upload_ram[0] == "EMPTY":
		readiness = "STAGE IN DATA"
	elif _upload_ram[0] == "COPYING":
		readiness = "COPY IN PROGRESS"
	elif not known_package:
		readiness = "UNSUPPORTED PACKAGE"
	elif not _upload_preview.is_empty():
		readiness = "READY"
	elif job.is_empty() and not status.has("received_at"):
		# Preflight comes from the same local admission rules as SEND.
		# Empty preflight plus empty staged preview means no viable route/window.
		readiness = _snapshot.get("weather_upload_rejection","")
		if readiness.is_empty():
			readiness = "NO VERIFIED ROUTE / WINDOW"
	var lines := PackedStringArray()
	if not readiness.is_empty():
		lines.append(readiness)
	if not caption.is_empty():
		lines.append("WXR / "+caption)
		if status.has("received_at"):
			lines.append("RX "+_stamp(status.received_at))
	elif kind == WeatherPackage.TARGET_KIND and job.is_empty():
		lines.append("WXR / NO ACK")
	_upload_label.text = "\n".join(lines)
	_upload_label.add_theme_color_override("font_color",Palettes.color(palette_id,"accent" if status.has("received_at") or readiness=="READY" else "muted"))
	_upload_frame.hide()
	_upload_progress.hide()
	if not job.is_empty():
		var phase: String = job.get("phase",job.state)
		_upload_frame.text = "UPLOAD / "+phase
		_upload_frame.show()
		if job.state == "ACTIVE":
			_upload_frame.text += " / "+str(job.path.uplink)
			if phase in ["TX","RX"]:
				_upload_frame.text += "\nFRAME %d/%d B" % [job.bytes,job.total]
				_upload_progress.value = clampf(float(job.bytes)/float(maxi(1,job.total)),0,1)*100.0
				_upload_progress.show()
	_upload_button.disabled = _upload_preview.is_empty() or _upload_dialog.visible or expanded_log
	_upload_button.set_command_binding([] if _upload_button.disabled else ["upload",_upload_preview])

func _sync_progress() -> void:
	# Select the relevant page's exchange. A document bar measures durable
	# received payload; all other bars measure only the identified frame.
	var lines := PackedStringArray()
	var progress := -1.0
	var progress_name := ""
	var focused: Dictionary = {}
	if service == "OVERVIEW":
		focused = _job("DISCOVER")
	elif service == "REPOSITORY":
		focused = _job("DOWNLOAD",selected_content)
		if focused.is_empty():
			focused = _job("INDEX")
	if not focused.is_empty():
		var request: Dictionary = focused.request
		var phase: String = focused.get("phase",focused.state)
		var line := "%s / %s" % [request.kind,phase]
		if focused.state == "ACTIVE":
			line += " / "+str(focused.path.uplink)
		if request.kind == "DOWNLOAD":
			# Acquisition state and payload count are already in SELECTED RECORD.
			progress = float(focused.received)/float(maxi(1,request.size))
			progress_name = "DOCUMENT PAYLOAD / %d OF %d B" % [focused.received,request.size]
			if focused.state == "ACTIVE" and phase == "TX":
				line += " / TX FRAME %d/%d B" % [focused.bytes,focused.total]
		elif focused.state == "ACTIVE" and phase in ["TX","RX"]:
			progress = float(focused.bytes)/float(maxi(1,focused.total))
			progress_name = "%s %s FRAME / %d OF %d B" % [request.kind,phase,focused.bytes,focused.total]
		if focused.last_rx_at >= 0:
			line += " / LAST RX "+_stamp(focused.last_rx_at)
		lines.append(line)
	if service == "STATUS":
		var status: Dictionary = _snapshot.status_progress
		if not status.is_empty():
			var line := "STATUS / "+str(status.phase)
			if status.has("path"):
				line += " / "+str(status.path.uplink)
				if status.phase in ["TX","RX"]:
					progress = float(status.bytes)/float(maxi(1,status.total))
					progress_name = "STATUS %s FRAME / %d OF %d B" % [status.phase,status.bytes,status.total]
			lines.append(line)
	# Automatic weather exchanges remain visible in the journal and header;
	# don't mistake their frames for selected document or service progress.
	_progress.text = "\n".join(lines)
	_progress.visible = not lines.is_empty()
	_progress_caption.text = progress_name
	_progress_caption.visible = progress >= 0
	_bar.visible = progress >= 0
	_bar.value = clampf(progress,0,1)*100.0

func caption(slot: int) -> String:
	var action: String = _commands.get(slot, {}).get("action", "")
	match action:
		"discover", "query", "index":
			return "REFRESH" if (service == "OVERVIEW" and _snapshot.observations.has("DISCOVER")) or (service == "STATUS" and not _snapshot.node.report.is_empty()) or (service == "REPOSITORY" and _snapshot.observations.has("INDEX")) else "REQUEST"
		"view_local":
			return "VIEW LOCAL"
		"download":
			return "DOWNLOAD"
		"resume":
			return "RESUME"
		"cancel":
			return "CANCEL REQ" if slot == 5 else "CANCEL"
	return ""

func command_slots() -> Dictionary:
	var result := {}
	for slot in _commands:
		var command: Dictionary = _commands[slot].duplicate(true)
		command["caption"] = caption(slot)
		result[slot] = command
	return result

func execute_slot(slot: int) -> void:
	var command: Dictionary = _commands.get(slot, {})
	if command.is_empty():
		return
	if command.action == "view_local":
		view_local_requested.emit(command.content)
	else:
		command_requested.emit(command.duplicate(true))

func show_result(result: Dictionary) -> void:
	_notice.text = result.message
	_notice.add_theme_color_override("font_color", Palettes.color(palette_id, "accent" if result.accepted else "warning"))


# Small palette-native identity mark, drawn only when the known class changes.
class NodeIdentity extends Control:
	var palette_id := "amber"
	var _kind := ""
	var _orbit := ""

	func configure(kind: String, orbit: String) -> void:
		if kind == _kind and orbit == _orbit:
			return
		_kind = kind
		_orbit = orbit
		queue_redraw()

	func _draw() -> void:
		var ink := Palettes.color(palette_id, "text_bright")
		var border := Palettes.color(palette_id, "border")
		var p := size * 0.5
		draw_rect(Rect2(Vector2(1, 1), size - Vector2(2, 2)), border, false, 1.0)
		match _kind:
			"PMO":
				draw_arc(p, 10, 0, TAU, 24, ink, 1.4, true)
				for i in range(3):
					var y := float(i - 1) * 5.0
					draw_line(p + Vector2(-7,y), p + Vector2(7,y), ink, 1.2)
			"RRS":
				for i in range(3):
					var x := float(i - 1) * 8.0
					draw_circle(p + Vector2(x, 0), 2.4, ink)
				draw_line(p - Vector2(8,0), p + Vector2(8,0), ink, 1.1)
			"ONA":
				draw_arc(p, 9, 0, TAU, 24, ink, 1.2, true)
				draw_line(p - Vector2(12, -6), p + Vector2(12,-6), ink, 1.3)
				draw_circle(p + Vector2(8,-4), 2.0, ink)
			"SCD":
				draw_polyline(PackedVector2Array([p + Vector2(-10,-9), p + Vector2(10,-9), p + Vector2(7,5), p + Vector2(0,11), p + Vector2(-7,5), p + Vector2(-10,-9)]), ink, 1.5, true)
				draw_line(p + Vector2(-5,-3), p + Vector2(0,3), ink, 1.4)
				draw_line(p + Vector2(0,3), p + Vector2(5,-3), ink, 1.4)
			"ORBITAL":
				if _orbit == "HEO":
					draw_polyline(PackedVector2Array([p + Vector2(0,-10), p + Vector2(10,0), p + Vector2(0,10), p + Vector2(-10,0), p + Vector2(0,-10)]), ink, 1.5, true)
				else:
					draw_rect(Rect2(p - Vector2(5,8), Vector2(10,16)), ink, false, 1.5)
					draw_rect(Rect2(p - Vector2(14,4), Vector2(7,8)), ink, false, 1.0)
					draw_rect(Rect2(p + Vector2(7,-4), Vector2(7,8)), ink, false, 1.0)
			"WEATHER":
				draw_arc(p, 10, 0, TAU, 24, ink, 1.5, true)
				draw_polyline(PackedVector2Array([p + Vector2(-7,2), p + Vector2(-3,-4), p, p + Vector2(4,4), p + Vector2(7,-2)]), ink, 1.3, true)
			_:
				draw_polyline(PackedVector2Array([p + Vector2(0,-10), p + Vector2(10,8), p + Vector2(-10,8), p + Vector2(0,-10)]), ink, 1.5, true)
				draw_line(p + Vector2(0,-5), p + Vector2(0,5), ink, 1.3)
				draw_line(p + Vector2(-4,1), p + Vector2(4,1), ink, 1.3)
