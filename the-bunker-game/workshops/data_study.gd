extends VBoxContainer
## Synthetic DATA design studies only. No StationSession, archive or commands.
const P = preload("res://ui/palettes.gd")
var sample: ArchiveStudy

func _ready() -> void:
	add_theme_constant_override("separation", 6)
	var heading := Label.new()
	heading.text = "DATA / ARCHIVE CONSOLE — EXPLORATORY"
	heading.add_theme_font_size_override("font_size", 17)
	add_child(heading)
	var note := Label.new()
	note.text = "A1 / CARTRIDGE A / FLUSH DISPLAY / I4 — reader and library refinements"
	note.add_theme_font_size_override("font_size", 12)
	add_child(note)
	var toolbar := HBoxContainer.new()
	add_child(toolbar)
	var fixture := OptionButton.new()
	for caption in ["POPULATED FIXTURE", "EMPTY ARCHIVE", "DENSE FIXTURE"]:
		fixture.add_item(caption)
	toolbar.add_child(fixture)
	sample = ArchiveStudy.new()
	sample.custom_minimum_size = Vector2(936, 420)
	add_child(sample)
	fixture.item_selected.connect(sample.set_fixture)
	var instructions := Label.new()
	instructions.text = "Click a generated report to read it; click a binder to browse; click a file to select, OPEN to read.\nEXPAND / COLLAPSE changes only reader height. PREV / NEXT opens adjacent records; RECORD INDEX returns. All records are synthetic."
	instructions.add_theme_font_size_override("font_size", 11)
	add_child(instructions)

func set_palette(id: String) -> void:
	if sample != null:
		sample.set_palette(id)

class ArchiveStudy:
	extends Control
	const P = preload("res://ui/palettes.gd")
	const Cap = preload("res://ui/instrumentation/compact_instrument_button.gd")
	const ICONS = [
		preload("res://assets/illustrations/data_manual.svg"),
		preload("res://assets/illustrations/data_message.svg"),
		preload("res://assets/illustrations/data_package.svg"),
		preload("res://assets/illustrations/data_media.svg"),
		preload("res://assets/illustrations/data_directory.svg"),
		preload("res://assets/illustrations/data_research.svg")]
	const NAMES = ["MANUALS", "MESSAGES", "SOFTWARE", "MEDIA", "DIRECTORY", "RESEARCH"]
	const CODES = ["MNL", "MSG", "PKG", "AV", "NET", "SCI"]
	const REPORTS = [
		["WX-01 / Weather observation", "08:00", "Environmental observation", "Surface temperature: -24 C.\nWind: 12 m/s.\nObservation issued at 08:00 station time."],
		["WX-01 / Local forecast", "07:30", "Weather forecast", "Reduced visibility expected during the next observation period.\nForecast issued at 07:30 station time."],
		["WX-01 / Wind observation", "07:00", "Environmental observation", "Wind observation / 07:00.\nSynthetic workshop report."],
		["WX-01 / Weather observation", "06:00", "Environmental observation", "Surface weather observation / 06:00."],
		["WX-01 / Local forecast", "05:30", "Weather forecast", "Synthetic forecast / 05:30."],
		["WX-01 / Weather observation", "05:00", "Environmental observation", "Surface weather observation / 05:00."],
		["WX-01 / Wind observation", "04:00", "Environmental observation", "Wind observation / 04:00."],
		["WX-01 / Weather observation", "03:00", "Environmental observation", "Surface weather observation / 03:00."]]
	const FILES = [
		["Station operating manual", "Antenna servicing notes"],
		["Entertainment Channels update (1)", "Maintenance correspondence", "Station handover"],
		["Network control firmware", "Data decoder"],
		["D7C04004808.VTR", "Station recording.VTR"],
		["External node directory"],
		["Polar research summary"]]
	var palette_id := "phosphor"
	# Extra synthetic records exercise wrapping and scrolling, not station content.
	const DENSE_MESSAGES = [
		"Revised antenna maintenance schedule",
		"Operations handover for the incoming station crew",
		"WX-01 observation equipment service request",
		"Forwarded correspondence regarding supply delivery",
		"Archive migration and local reference indexing",
		"RE: External communications maintenance",
		"Weather observation procedure amendments",
		"Short note", "Station access and equipment authorization",
		"Quarterly equipment inspection report",
		"Maintenance shift handover / unresolved items",
		"LongUnbrokenArchiveRecordIdentifier-2042-06-21.MSG"]
	const DENSE_MEDIA = [
		"D7C04004809.VTR", "D7C04004810.VTR", "D7C04004811.VTR",
		"D7C04004812.VTR", "Station exterior inspection recording.VTR",
		"D7C04004814.VTR", "D7C04004815.VTR", "D7C04004816.VTR",
		"D7C04004817.VTR", "D7C04004818.VTR", "D7C04004819.VTR"]
	const LONG_MANUAL := "01 / OPERATING GUIDANCE\nInspect the equipment indication before issuing commands. Confirm the reported configuration and operating state. Refer to the applicable equipment procedure before servicing.\n\n02 / RECORD IDENTIFICATION\nThe operator should distinguish an observation from a command outcome. Record the source, issue time and any applicable revision before using an archived observation. Retained information is not necessarily current.\n\n03 / LOCAL REFERENCES\nConsult the relevant manual before requesting equipment service. Compare the indicated equipment identity with the procedure heading. Where information is unavailable, obtain a valid reference rather than assuming a nominal value.\n\n04 / HANDOVER\nRecord outstanding inspection requests and unresolved questions. Distinguish confirmed observations from proposed actions. Preserve the relevant record identity for the next operator.\n\n05 / END OF SPECIMEN\nThis long document is synthetic workshop text for checking the reading surface, paragraph spacing and overflow. It is not a production equipment manual."
	const INDEX_ROWS := 3
	const INDEX_ROW_HEIGHT := 52.0
	var empty := false
	var dense := false
	const INDEX_COLUMNS := 4
	var scroll_row := 0
	var index_scroll: VScrollBar
	var category := -1
	var report := -1
	var file := -1
	var reading := false
	var expanded := false
	var body_scroll: ScrollContainer
	var body_label: Label
	var body_key := ""
	var software := false
	var newest_first := true
	var page := 0
	var read_reports: Dictionary = {}
	var read_files: Dictionary = {}
	var caps: Dictionary = {}
	var rows: Array[Button] = []
	var binders: Array[Button] = []
	var files: Array[Button] = []
	var clear_style := StyleBoxEmpty.new()

	func _ready() -> void:
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_STOP
		_make_cap("archive", "ARCHIVE", _set_workspace.bind(false), true)
		_make_cap("software", "SOFTWARE", _set_workspace.bind(true), true)
		_make_cap("context", "SORT: TIME", _context)
		_make_cap("prev", "PREV", _page.bind(-1))
		_make_cap("next", "NEXT", _page.bind(1))
		_make_cap("open", "OPEN", _open_file)
		_make_cap("expand", "EXPAND", _toggle_expand)
		_make_cap("reader_prev", "PREV", _step_reader.bind(-1))
		_make_cap("reader_next", "NEXT", _step_reader.bind(1))
		for index in range(7):
			rows.append(_target(_read_report.bind(index)))
		for index in range(NAMES.size()):
			binders.append(_target(_select_binder.bind(index)))
		for index in range(12):
			var button := _target(_select_file.bind(index))
			button.gui_input.connect(_file_input.bind(index))
			files.append(button)
		index_scroll = VScrollBar.new()
		index_scroll.focus_mode = Control.FOCUS_NONE
		index_scroll.step = 1.0
		add_child(index_scroll)
		index_scroll.value_changed.connect(_scroll_changed)
		body_scroll = ScrollContainer.new()
		body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		body_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		add_child(body_scroll)
		body_label = Label.new()
		body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		body_label.add_theme_font_override("font", P.technical_font())
		body_label.add_theme_font_size_override("font_size", 12)
		body_label.add_theme_constant_override("line_spacing", 4)
		body_scroll.add_child(body_label)
		body_scroll.hide()
		_style_scroll()
		resized.connect(refresh)
		refresh.call_deferred()

	func _make_cap(key: String, caption: String, action: Callable, lamp: bool = false) -> void:
		var b := Cap.new()
		b.text = caption
		b.lamp = lamp
		b.palette_id = palette_id
		b.add_theme_font_size_override("font_size", 11)
		b.focus_mode = Control.FOCUS_NONE
		add_child(b)
		b.pressed.connect(action)
		caps[key] = b

	func _target(action: Callable) -> Button:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
			b.add_theme_stylebox_override(state, clear_style)
		add_child(b)
		b.pressed.connect(action)
		b.mouse_entered.connect(queue_redraw)
		b.mouse_exited.connect(queue_redraw)
		b.button_down.connect(queue_redraw)
		b.button_up.connect(queue_redraw)
		return b

	func set_palette(id: String) -> void:
		palette_id = id
		for b in caps.values():
			b.palette_id = id
		if index_scroll != null:
			_style_scroll()
		queue_redraw()

	func _style_scroll() -> void:
		for bar in [index_scroll, body_scroll.get_v_scroll_bar()]:
			bar.custom_minimum_size.x = 11
			for state in ["scroll", "scroll_focus", "grabber", "grabber_highlight", "grabber_pressed"]:
				var fill := "panel" if state.begins_with("scroll") else ("panel_alt" if state == "grabber" else "active_bg")
				var border := "border" if state.begins_with("scroll") else ("border_bright" if state == "grabber" else "accent")
				var style := P.style(palette_id,fill,border)
				style.content_margin_left = 0
				style.content_margin_right = 0
				bar.add_theme_stylebox_override(state,style)
		body_label.add_theme_color_override("font_color",P.color(palette_id,"text"))

	func set_fixture(index: int) -> void:
		empty = index == 1
		dense = index == 2
		scroll_row = 0
		category = -1
		report = -1
		file = -1
		reading = false
		expanded = false
		page = 0
		read_reports.clear()
		read_files.clear()
		refresh()

	func _set_workspace(value: bool) -> void:
		software = value
		expanded = false
		scroll_row = 0
		category = -1
		report = -1
		file = -1
		reading = false
		refresh()

	func _context() -> void:
		if reading:
			reading = false
			expanded = false
			report = -1
		else:
			var selected_title := str(_category_files()[file]) if file >= 0 else ""
			newest_first = not newest_first
			file = _category_files().find(selected_title) if not selected_title.is_empty() else -1
			scroll_row = 0
			_reveal_file()
		refresh()

	func _page(delta: int) -> void:
		page = clampi(page + delta, 0, 0 if empty else 1)
		if reading:
			reading = false
			expanded = false
			report = -1
		refresh()

	func _read_report(index: int) -> void:
		var absolute := page * 7 + index
		if empty or absolute >= REPORTS.size():
			return
		report = absolute
		scroll_row = 0
		read_reports[report] = true
		category = -1
		file = -1
		reading = true
		refresh()

	func _select_binder(index: int) -> void:
		category = -1 if category == index and not reading else index
		expanded = false
		scroll_row = 0
		file = -1
		report = -1
		reading = false
		refresh()

	func _files_for(index: int) -> Array:
		var records: Array = FILES[index].duplicate()
		if dense and index == 1:
			records.append_array(DENSE_MESSAGES)
		if dense and index == 3:
			records.append_array(DENSE_MEDIA)
		return records

	func _library_count() -> int:
		var total := 0
		if not empty:
			for index in range(NAMES.size()):
				total += _files_for(index).size()
		return total

	func _category_files() -> Array:
		if category < 0 or empty:
			return []
		var records := _files_for(category)
		if not newest_first:
			records.sort()
		return records

	func _total_rows() -> int:
		return ceili(float(_category_files().size()) / INDEX_COLUMNS)

	func _absolute_file(slot: int) -> int:
		return scroll_row * INDEX_COLUMNS + slot

	func _scroll_changed(value: float) -> void:
		scroll_row = int(value)
		refresh()

	func _wheel(event: InputEvent) -> bool:
		if not reading and not software and category >= 0 and event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				index_scroll.value += -1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1
				return true
		return false

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and Rect2(_right_x()+14,200,size.x-_right_x()-28,157).has_point(event.position):
			if _wheel(event):
				accept_event()

	func _select_file(slot: int) -> void:
		var index := _absolute_file(slot)
		if not reading and slot < INDEX_COLUMNS * INDEX_ROWS and index < _category_files().size():
			file = index
			refresh()

	func _file_input(event: InputEvent, slot: int) -> void:
		if _wheel(event):
			files[slot].accept_event()
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed and event.double_click:
			_select_file(slot)
			_open_file()

	func _open_file() -> void:
		if category >= 0 and file >= 0 and file < _category_files().size() and not empty:
			reading = true
			read_files[_category_files()[file]] = category
			refresh()

	func _toggle_expand() -> void:
		if reading:
			expanded = not expanded
			refresh()

	func _reader_index() -> int:
		return report if report >= 0 else file

	func _reader_count() -> int:
		return REPORTS.size() if report >= 0 else _category_files().size()

	func _reveal_file() -> void:
		if file < 0:
			return
		var row := floori(float(file)/INDEX_COLUMNS)
		if row < scroll_row:
			scroll_row = row
		elif row >= scroll_row + INDEX_ROWS:
			scroll_row = row - INDEX_ROWS + 1

	func _step_reader(delta: int) -> void:
		if not reading:
			return
		var target := _reader_index() + delta
		if target < 0 or target >= _reader_count():
			return
		if report >= 0:
			report = target
			page = floori(float(report)/7)
			read_reports[report] = true
		else:
			file = target
			read_files[_category_files()[file]] = category
			_reveal_file()
		refresh()

	func _left_width() -> float:
		return 276.0

	func _right_x() -> float:
		return _left_width() + 6.0

	func _put(b: Control, rect: Rect2, shown: bool = true) -> void:
		b.position = rect.position
		b.size = rect.size
		b.visible = shown

	func _binder_rect(index: int) -> Rect2:
		return Rect2(_right_x() + 8 + index * 49, 66, 46, 90)

	func _row_rect(index: int) -> Rect2:
		return Rect2(12, 103 + index * 37, _left_width() - 24, 35)

	func _file_rect(slot: int) -> Rect2:
		# Reserve a fixed scrollbar lane even for sparse indices.
		var step := floorf((size.x - _right_x() - 48.0) / INDEX_COLUMNS)
		return Rect2(_right_x() + 16 + (slot % INDEX_COLUMNS) * step, 200 + floori(float(slot) / INDEX_COLUMNS) * INDEX_ROW_HEIGHT, step - 6, INDEX_ROW_HEIGHT - 3)

	func refresh() -> void:
		if not is_node_ready():
			return
		_put(caps.archive, Rect2(148, 1, 94, 32))
		_put(caps.software, Rect2(246, 1, 94, 32))
		caps.archive.indicator_on = not software
		caps.software.indicator_on = software
		caps.archive.disabled = not software
		caps.software.disabled = software
		caps.context.text = "RECORD INDEX" if reading else ("SORT: TIME" if newest_first else "SORT: NAME")
		_put(caps.context, Rect2(size.x - 104, 3, 104, 28), not software)
		_put(caps.prev, Rect2(7, 390, 52, 23), not software)
		_put(caps.next, Rect2(63, 390, 52, 23), not software)
		caps.prev.disabled = page == 0
		caps.next.disabled = empty or page == 1
		_put(caps.open, Rect2(size.x - 81, 384, 65, 24), not software and category >= 0 and not reading)
		caps.open.disabled = file < 0
		caps.expand.text = "COLLAPSE" if expanded else "EXPAND"
		_put(caps.expand,Rect2(346,3,88,28),reading and not software)
		_put(caps.reader_prev,Rect2(size.x-124,384,52,24),reading and not software)
		_put(caps.reader_next,Rect2(size.x-68,384,52,24),reading and not software)
		caps.reader_prev.disabled = _reader_index() <= 0
		caps.reader_next.disabled = _reader_index() >= _reader_count()-1
		for index in range(rows.size()):
			_put(rows[index], _row_rect(index), not software and not empty and page * 7 + index < REPORTS.size())
		for index in range(binders.size()):
			_put(binders[index], _binder_rect(index), not software and not (reading and expanded))
		var browsing := not software and not reading and category >= 0
		var records := _category_files()
		var total_rows := _total_rows()
		scroll_row = clampi(scroll_row,0,maxi(0,total_rows-INDEX_ROWS))
		index_scroll.set_block_signals(true)
		index_scroll.max_value = maxi(INDEX_ROWS,total_rows)
		index_scroll.page = INDEX_ROWS
		index_scroll.value = scroll_row
		index_scroll.set_block_signals(false)
		_put(index_scroll,Rect2(size.x-29,200,11,156),browsing and total_rows > INDEX_ROWS)
		for slot in range(files.size()):
			_put(files[slot], _file_rect(slot), browsing and slot < INDEX_COLUMNS * INDEX_ROWS and _absolute_file(slot) < records.size())
		_sync_reader_body()
		queue_redraw()

	func _ink(role: String) -> Color:
		return P.color(palette_id, role)

	func _text(x: float, y: float, value: String, fs: int = 12, role: String = "text", width: float = -1.0, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
		draw_string(P.technical_font(), Vector2(x, y), value, align, width, fs, _ink(role))

	func _line(a: Vector2, b: Vector2, role: String = "border") -> void:
		draw_line(a, b, _ink(role))

	func _plate(rect: Rect2) -> void:
		draw_rect(rect, _ink("panel").lerp(_ink("panel_alt"), 0.45))
		_line(rect.position, Vector2(rect.end.x, rect.position.y), "border")
		_line(Vector2(rect.position.x, rect.end.y - 1), rect.end - Vector2(0, 1))

	# Palette-relative edges: the light palette also has a recessed surface.
	# Approved S2 flush housing; preserve the content aperture.
	func _screen(rect: Rect2) -> void:
		var plate := _ink("panel").lerp(_ink("panel_alt"), 0.45)
		var edge := plate.lerp(_ink("border_bright"), 0.50)
		var shadow := plate.lerp(_ink("text_bright") if palette_id == "avionics_white" else _ink("background"), 0.42)
		var inner := rect.grow(-6)
		draw_rect(rect, _ink("border"))
		draw_rect(rect.grow(-1), plate)
		draw_rect(rect.grow(-2), _ink("panel_alt"))
		draw_rect(rect.grow(-4), shadow)
		draw_rect(Rect2(rect.position + Vector2(5, rect.size.y - 5), Vector2(rect.size.x - 10, 1)), edge)
		draw_rect(inner, _ink("background"))
		draw_rect(Rect2(inner.position, Vector2(inner.size.x, 2)), shadow.lerp(_ink("background"), 0.45))

	func _section(x: float, y: float, title: String, code: String, right: float) -> void:
		_text(x, y, title, 12, "text_bright")
		_text(right - 70, y, code, 10, "muted", 70, HORIZONTAL_ALIGNMENT_RIGHT)

	func _screen_title(x: float, title: String, context: String) -> void:
		_text(x, 185, title, 13, "text_bright", size.x - x - 155)
		_text(size.x - 145, 185, context, 10, "muted", 125, HORIZONTAL_ALIGNMENT_RIGHT)
		_line(Vector2(x,193),Vector2(size.x-18,193))

	func _field(x: float, y: float, key: String, value: String, role: String = "text") -> void:
		_text(x, y, key, 10, "muted", 74)
		_text(x + 78, y, value, 12, role, size.x - x - 96)

	func _wrap(value: String, width: float, fs: int) -> Array[String]:
		var lines: Array[String] = []
		var font := P.technical_font()
		for paragraph in value.split("\n"):
			var line := ""
			for word in paragraph.split(" "):
				var candidate := word if line.is_empty() else line + " " + word
				if not line.is_empty() and font.get_string_size(candidate, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > width:
					lines.append(line)
					line = word
				else:
					line = candidate
			lines.append(line)
		return lines

	# Real bounded scroll surface; the metadata and reader footer stay fixed.
	func _sync_reader_body() -> void:
		var shown := reading and not software and (report >= 0 or (category >= 0 and category != 3 and file >= 0))
		body_scroll.visible = shown
		if not shown:
			body_key = ""
			return
		var content := ""
		var top := 269.0
		var key := ""
		if report >= 0:
			key = "report:%d" % report
			content = REPORTS[report][3]
			top = 268
		else:
			var subject: String = _category_files()[file]
			key = "%d:%s" % [category,subject]
			match category:
				0:
					content = LONG_MANUAL
					top = 253
				1:
					content = "I cant really vouch for the content but this is the forward of the latest entertainment update.\n\nIt consists of 20 payloads. So I'll let it crawl through the network. It's probably going to take some time." if subject == FILES[1][0] else "Synthetic correspondence for evaluating the message reader."
					top = 250
				2:
					content = "Package metadata and description are shown independently of installation. This specimen has no executable payload."
					top = 296
				4:
					content = "Local reference directory.\n\nThis specimen illustrates the document reading layout. No node identities are supplied by the workshop."
					top = 253
				5:
					content = "Research summary / synthetic specimen.\n\nDocument text is presented in authored case with stable margins and a separate metadata band."
					top = 253
		if expanded:
			top -= 110
		_put(body_scroll,Rect2(_right_x()+18,top,size.x-_right_x()-38,375-top))
		if key != body_key:
			body_key = key
			body_label.text = content
			body_scroll.scroll_vertical = 0
	

	func _draw_binder(index: int) -> void:
		var rect := _binder_rect(index)
		var selected := category == index
		var hover := binders[index].is_hovered()
		var pressed := binders[index].is_pressed()
		var count: int = 0 if empty else _files_for(index).size()
		var unread := count
		for read_category in read_files.values():
			if read_category == index:
				unread -= 1
		var mark := "%02d%s" % [count, "*" if unread > 0 else ""]
		var face := _ink("active_bg" if selected or hover else "panel_alt")
		if pressed:
			face = _ink("panel")
		draw_set_transform(rect.position)
		var outline := PackedVector2Array([Vector2(1,1), Vector2(40,1), Vector2(45,6), Vector2(45,89), Vector2(1,89)])
		draw_colored_polygon(outline, face)
		draw_polyline(PackedVector2Array([Vector2(1,89), Vector2(1,1), Vector2(40,1), Vector2(45,6), Vector2(45,89), Vector2(1,89)]), _ink("border_bright" if selected or hover else "border"))
		draw_rect(Rect2(3, 3, 2, 84), _ink("border_bright"))
		draw_rect(Rect2(8, 8, 31, 57), _ink("background"))
		draw_rect(Rect2(8, 8, 31, 57), _ink("border"), false)
		_line(Vector2(9,64), Vector2(38,64), "border_bright")
		draw_rect(Rect2(8, 69, 31, 11), _ink("background"))
		_line(Vector2(9,84), Vector2(37,84))
		_line(Vector2(9,86), Vector2(37,86))
		if selected:
			draw_rect(Rect2(1, 2, 3, 85), _ink("accent"))
		var font := P.technical_font()
		var ink := _ink("text_bright")
		draw_set_transform(rect.position + Vector2(33, 63), -PI * 0.5)
		draw_string(font, Vector2.ZERO, NAMES[index], HORIZONTAL_ALIGNMENT_CENTER, 54, 10, ink)
		draw_set_transform(rect.position + Vector2(19, 63), -PI * 0.5)
		draw_string(font, Vector2.ZERO, CODES[index], HORIZONTAL_ALIGNMENT_CENTER, 54, 8, ink)
		draw_set_transform(rect.position)
		draw_string(font, Vector2(8, 78), mark, HORIZONTAL_ALIGNMENT_CENTER, 31, 10, _ink("accent"))
		draw_set_transform(Vector2.ZERO)

	func _draw() -> void:
		if not is_node_ready():
			return
		draw_rect(Rect2(Vector2.ZERO, size), _ink("background"))
		_text(0, 17, "DATA", 20, "text_bright")
		_text(0, 32, "LOCAL ARCHIVE", 11, "muted")
		_line(Vector2(0,37), Vector2(size.x,37))
		if software:
			_plate(Rect2(0,44,size.x,376))
			_screen(Rect2(6,67,size.x-12,346))
			_text(12,60,"SOFTWARE / SELECTOR STUDY",12,"accent")
			_text(18,92,"Software workspace composition is outside this initial archive study.",12,"muted")
			return
		var rx := _right_x()
		var rw := size.x - rx
		var library_count := _library_count()
		var total := 0 if empty else REPORTS.size() + library_count
		var unread := total - read_reports.size() - read_files.size()
		_text(size.x-276,22,"TOTAL %02d   UNREAD %02d" % [total,unread],11,"text_bright",166,HORIZONTAL_ALIGNMENT_RIGHT)
		_plate(Rect2(0,44,_left_width(),376))
		_section(9,59,"INFORMATION REGISTER","AUTO",_left_width()-9)
		_screen(Rect2(5,65,_left_width()-10,317))
		_text(15,86,"%02d GENERATED REPORTS" % (0 if empty else REPORTS.size()),10,"muted")
		_text(_left_width()-66,86,"ISSUED",10,"muted",50,HORIZONTAL_ALIGNMENT_RIGHT)
		_line(Vector2(14,94),Vector2(_left_width()-14,94))
		if empty:
			_text(15,117,"No generated reports received.",11,"muted")
		for index in range(7):
			var rect := _row_rect(index)
			var absolute := page * 7 + index
			if not empty and absolute < REPORTS.size():
				var item: Array = REPORTS[absolute]
				if report == absolute or rows[index].is_hovered():
					draw_rect(rect,_ink("active_bg"))
				if report == absolute:
					draw_rect(Rect2(rect.position,Vector2(2,rect.size.y)),_ink("accent"))
				elif not read_reports.has(absolute):
					draw_rect(Rect2(rect.position+Vector2(3,7),Vector2(4,4)),_ink("accent"))
				_text(rect.position.x+10,rect.position.y+13,str(item[0]).trim_prefix("WX-01 / "),11,"text" if read_reports.has(absolute) else "text_bright",rect.size.x-62)
				_text(rect.position.x+10,rect.position.y+27,"WX-01 / "+str(item[2]).to_upper(),9,"muted",rect.size.x-16)
				_text(rect.end.x-44,rect.position.y+13,item[1],11,"text",40,HORIZONTAL_ALIGNMENT_RIGHT)
				_line(Vector2(rect.position.x,rect.end.y),rect.end)
		_text(_left_width()-82,405,"%02d / %02d" % [page+1,1 if empty else 2],10,"muted")
		# One common mounting plate for the shelf and contextual screen.
		_plate(Rect2(rx,44,rw,376))
		if not (reading and expanded):
			_section(rx+8,57,"TECHNICAL LIBRARY","LOCAL",size.x-9)
			draw_rect(Rect2(rx+5,65,rw-10,93),_ink("background"))
			_line(Vector2(rx+5,158),Vector2(size.x-5,158),"border_bright")
			for index in range(NAMES.size()):
				_draw_binder(index)
			_draw_library_summary()
		var screen_top := 52 if reading and expanded else 162
		_screen(Rect2(rx+4,screen_top,rw-8,416-screen_top))
		var x := rx+18
		if reading:
			if expanded:
				draw_set_transform(Vector2(0,-110))
			_draw_reader(x)
			draw_set_transform(Vector2.ZERO)
		elif category >= 0:
			_draw_browser(x)
		else:
			_screen_title(x,"Archive overview","LOCAL INDEX")
			_text(x,215,"LOCAL RECORDS",11,"muted")
			_text(x+116,215,"%02d" % total,18,"text_bright")
			_text(x,234,"UNREAD",11,"muted")
			_text(x+116,234,"%02d" % unread,18,"text_bright")
			_line(Vector2(x,246),Vector2(size.x-15,246))
			_text(x,267,"GENERATED REPORTS",11,"muted")
			_text(x+155,267,"%02d" % (0 if empty else REPORTS.size()),12,"text")
			_text(x,287,"LIBRARY RECORDS",11,"muted")
			_text(x+155,287,"%02d" % library_count,12,"text")

	# Six defined cartridges plus two unmarked future positions.
	# Counts are derived from the same fixture records, not storage capacity.
	func _draw_library_summary() -> void:
		var x := _right_x()+8+8*49
		var right := size.x-12
		_line(Vector2(x,69),Vector2(x,153))
		x += 8
		_text(x,78,"LIBRARY INDEX",9,"muted")
		_text(right-76,78,"FILES",9,"muted",36,HORIZONTAL_ALIGNMENT_RIGHT)
		_text(right-36,78,"NEW",9,"muted",36,HORIZONTAL_ALIGNMENT_RIGHT)
		for index in range(NAMES.size()):
			var count := 0 if empty else _files_for(index).size()
			var unread := count
			for read_category in read_files.values():
				if read_category == index:
					unread -= 1
			var y := 90+index*12
			_text(x,y,NAMES[index],10,"text",right-x-80)
			_text(right-76,y,"%02d" % count,10,"text",36,HORIZONTAL_ALIGNMENT_RIGHT)
			_text(right-36,y,"%02d" % unread,10,"accent" if unread>0 else "muted",36,HORIZONTAL_ALIGNMENT_RIGHT)

	const TYPES = ["DOCUMENT / MANUAL", "CORRESPONDENCE", "SOFTWARE PACKAGE", "VTR MEDIA", "DIRECTORY", "RESEARCH DOCUMENT"]

	# Word wrapping with character fallback for long unbroken file identifiers.
	# Bound the grid to three caption lines; the selected footer shows the title.
	func _file_lines(value: String, width: float) -> Array[String]:
		var lines: Array[String] = []
		var font := P.technical_font()
		for row in _wrap(value,width,10):
			var rest := row
			while font.get_string_size(rest,HORIZONTAL_ALIGNMENT_LEFT,-1,10).x > width and rest.length() > 1:
				var take := rest.length()-1
				while take > 1 and font.get_string_size(rest.left(take),HORIZONTAL_ALIGNMENT_LEFT,-1,10).x > width:
					take -= 1
				lines.append(rest.left(take))
				rest = rest.substr(take)
			lines.append(rest)
		if lines.size() > 3:
			lines.resize(3)
			var last := lines[2]
			while not last.is_empty() and font.get_string_size(last+"…",HORIZONTAL_ALIGNMENT_LEFT,-1,10).x > width:
				last = last.left(last.length()-1)
			lines[2] = last+"…"
		return lines

	func _draw_browser(x: float) -> void:
		var records := _category_files()
		_screen_title(x,str(NAMES[category]).capitalize()+" / Record index","%02d RECORDS" % records.size())
		if records.is_empty():
			_text(x,219,"No local records in this category.",12,"muted")
			return
		for slot in range(INDEX_COLUMNS * INDEX_ROWS):
			var index := _absolute_file(slot)
			if index >= records.size():
				break
			var rect := _file_rect(slot)
			var selected := index == file
			var hovered := files[slot].is_hovered()
			var unread := not read_files.has(records[index])
			if selected or hovered:
				draw_rect(rect,_ink("active_bg"))
			if selected:
				draw_rect(Rect2(rect.position,Vector2(2,rect.size.y)),_ink("accent"))
			# Independent icon and text lanes. State has a fixed baseline below
			# the three reserved title lines, including for single-line names.
			var icon_size := Vector2(40,31) if category == 2 else Vector2(38,38)
			var icon := Rect2(rect.position+Vector2(4+floorf((40-icon_size.x)*0.5),floorf((rect.size.y-icon_size.y)*0.5)),icon_size)
			draw_texture_rect(ICONS[category],icon,false,_ink("accent"))
			var tx := rect.position.x+47
			var text_width := rect.end.x-tx-4
			var lines := _file_lines(records[index],text_width)
			for line_index in range(lines.size()):
				_text(tx,rect.position.y+11+line_index*11,lines[line_index],10,"text_bright" if selected or unread else "text",text_width)
			_text(tx,rect.position.y+44,"NEW" if unread else "READ",9,"accent" if unread else "muted",text_width)
			_line(Vector2(rect.position.x,rect.end.y),rect.end)
		_line(Vector2(x,361),Vector2(size.x-18,361))
		if file >= 0:
			_text(x,376,"SELECTED / "+str(TYPES[category]),9,"muted")
			_text(x,397,records[file],12,"text_bright",size.x-x-90)
		else:
			_text(x,389,"Select a record to inspect.",11,"muted")

	func _draw_reader(x: float) -> void:
		if report >= 0:
			var item: Array = REPORTS[report]
			_screen_title(x,"Automated report","GENERATED")
			_text(x,215,str(item[0]).trim_prefix("WX-01 / "),15,"text_bright",size.x-x-24)
			_field(x,234,"SOURCE","WX-01")
			_field(x,251,"ISSUED",item[1])
			_line(Vector2(x,260),Vector2(size.x-18,260))
			_reader_footer(x,"LOCAL OBSERVATION / GENERATED RECORD")
			return
		var subject: String = _category_files()[file]
		match category:
			0:
				_draw_document(x,subject,"Technical manual","REVISION","01 / WORKSHOP EXAMPLE")
			1:
				_draw_message(x,subject)
			2:
				_draw_package(x,subject)
			3:
				_draw_media(x,subject)
			4:
				_draw_document(x,subject,"Directory record","CLASS","INFRASTRUCTURE")
			5:
				_draw_document(x,subject,"Research document","CLASS","ENVIRONMENTAL")

	func _reader_footer(x: float, value: String, role: String = "muted") -> void:
		# Metadata may be shifted upwards, but navigation stays at the bottom.
		draw_set_transform(Vector2.ZERO)
		_line(Vector2(x,379),Vector2(size.x-18,379))
		_text(x,399,value,11,role,size.x-x-202)
		_text(size.x-198,399,"%02d / %02d" % [_reader_index()+1,_reader_count()],10,"muted",66,HORIZONTAL_ALIGNMENT_RIGHT)

	func _draw_message(x: float, subject: String) -> void:
		_screen_title(x,"Message reader","CORRESPONDENCE")
		_field(x,215,"SUBJECT",subject,"text_bright")
		var sample_message := subject == FILES[1][0]
		_field(x,232,"SENDER","NET:7C04.91B2 / ID:Mel" if sample_message else "WORKSHOP FIXTURE")
		_line(Vector2(x,242),Vector2(size.x-18,242))
		if sample_message:
			_reader_footer(x,"ATTACHMENT   D7C04004808.VTR","accent")
		else:
			_reader_footer(x,"LOCAL MESSAGE")

	func _draw_document(x: float, subject: String, mode: String, key: String, value: String) -> void:
		_screen_title(x,mode,"DOCUMENT")
		_text(x,215,subject,16,"text_bright",size.x-x-22)
		_field(x,235,key,value)
		_line(Vector2(x,245),Vector2(size.x-18,245))
		_reader_footer(x,"LOCAL DOCUMENT / WORKSHOP SPECIMEN")

	func _draw_package(x: float, subject: String) -> void:
		_screen_title(x,"Package inspection","SOFTWARE")
		draw_texture_rect(ICONS[2],Rect2(x,209,88,68),false,_ink("accent"))
		var tx := x + 104
		_text(tx,218,subject,15,"text_bright",size.x-tx-20)
		_field(tx,238,"TYPE","FIRMWARE" if subject == FILES[2][0] else "UTILITY")
		_field(tx,255,"VERSION","WORKSHOP EXAMPLE")
		_field(tx,272,"STATE","LOCAL PACKAGE / NOT INSTALLED")
		_line(Vector2(x,288),Vector2(size.x-18,288))
		_reader_footer(x,"INSPECTION ONLY / NO INSTALL ACTION")

	func _draw_media(x: float, subject: String) -> void:
		_screen_title(x,"Media viewer","VTR")
		var available_width := size.x - x - 20
		var viewport := Rect2(x,204,minf(available_width*0.58,340.0 if expanded else 276.0),263 if expanded else 153)
		draw_rect(viewport,_ink("background"))
		draw_rect(viewport,_ink("border"),false)
		_text(viewport.position.x+8,viewport.position.y+viewport.size.y*0.5+4,"NO PREVIEW PAYLOAD",11,"muted",viewport.size.x-16,HORIZONTAL_ALIGNMENT_CENTER)
		var tx := viewport.end.x + 14
		_text(tx,219,"FILE",10,"muted")
		_text(tx,236,subject,12,"text_bright",size.x-tx-20)
		_text(tx,259,"FORMAT",10,"muted")
		_text(tx,276,"VTR",12,"text")
		_text(tx,299,"PLAYBACK",10,"muted")
		_text(tx,316,"UNAVAILABLE IN STUDY",10,"text",size.x-tx-20)
		_reader_footer(x,"MEDIA FRAME STUDY / NO PLAYBACK")
