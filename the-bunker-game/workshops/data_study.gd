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
	note.text = "A / persistent generated register + cartridge library + recessed reader"
	note.add_theme_font_size_override("font_size", 12)
	add_child(note)
	var toolbar := HBoxContainer.new()
	add_child(toolbar)
	var fixture := OptionButton.new()
	for caption in ["POPULATED FIXTURE", "EMPTY ARCHIVE"]:
		fixture.add_item(caption)
	toolbar.add_child(fixture)
	var art := OptionButton.new()
	for caption in ["CARTRIDGE A / INSET LABEL", "CARTRIDGE B / PRINTED LABEL", "ORIGINAL SVG / 1x"]:
		art.add_item(caption)
	toolbar.add_child(art)
	var layout := OptionButton.new()
	for caption in ["A1 / COMPACT REGISTER", "A2 / WIDER REGISTER"]:
		layout.add_item(caption)
	toolbar.add_child(layout)
	sample = ArchiveStudy.new()
	sample.custom_minimum_size = Vector2(936, 420)
	add_child(sample)
	fixture.item_selected.connect(func(index: int) -> void: sample.set_empty(index == 1))
	art.item_selected.connect(func(index: int) -> void: sample.binder_style = index; sample.queue_redraw())
	layout.item_selected.connect(func(index: int) -> void: sample.wide_register = index == 1; sample.refresh())
	var instructions := Label.new()
	instructions.text = "Click a generated report to read it; click a binder to browse; click a file to select, OPEN to read.\nRECORD INDEX restores the originating library or report overview. All records and controls are synthetic."
	instructions.add_theme_font_size_override("font_size", 11)
	add_child(instructions)

func set_palette(id: String) -> void:
	if sample != null:
		sample.set_palette(id)

class ArchiveStudy:
	extends Control
	const P = preload("res://ui/palettes.gd")
	const Cap = preload("res://ui/instrumentation/compact_instrument_button.gd")
	const ORIGINAL = preload("res://assets/illustrations/data_binder.svg")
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
	var empty := false
	var binder_style := 0
	var wide_register := false
	var category := -1
	var report := -1
	var file := -1
	var reading := false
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
		for index in range(7):
			rows.append(_target(_read_report.bind(index)))
		for index in range(NAMES.size()):
			binders.append(_target(_select_binder.bind(index)))
		for index in range(3):
			var button := _target(_select_file.bind(index))
			button.gui_input.connect(_file_input.bind(index))
			files.append(button)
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
		queue_redraw()

	func set_empty(value: bool) -> void:
		empty = value
		category = -1
		report = -1
		file = -1
		reading = false
		page = 0
		read_reports.clear()
		read_files.clear()
		refresh()

	func _set_workspace(value: bool) -> void:
		software = value
		category = -1
		report = -1
		file = -1
		reading = false
		refresh()

	func _context() -> void:
		if reading:
			reading = false
			report = -1
		else:
			newest_first = not newest_first
			file = -1
		refresh()

	func _page(delta: int) -> void:
		page = clampi(page + delta, 0, 0 if empty else 1)
		refresh()

	func _read_report(index: int) -> void:
		var absolute := page * 7 + index
		if empty or absolute >= REPORTS.size():
			return
		report = absolute
		read_reports[report] = true
		category = -1
		file = -1
		reading = true
		refresh()

	func _select_binder(index: int) -> void:
		category = -1 if category == index and not reading else index
		file = -1
		report = -1
		reading = false
		refresh()

	func _category_files() -> Array:
		if category < 0:
			return []
		var records: Array = FILES[category].duplicate()
		if not newest_first:
			records.sort()
		return records

	func _select_file(index: int) -> void:
		if category >= 0 and not empty and index < FILES[category].size():
			file = index
			refresh()

	func _file_input(event: InputEvent, index: int) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed and event.double_click:
			_select_file(index)
			_open_file()

	func _open_file() -> void:
		if category >= 0 and file >= 0 and not empty:
			reading = true
			read_files[_category_files()[file]] = category
			refresh()

	func _left_width() -> float:
		return 310.0 if wide_register else 276.0

	func _right_x() -> float:
		return _left_width() + 6.0

	func _put(b: Control, rect: Rect2, shown: bool = true) -> void:
		b.position = rect.position
		b.size = rect.size
		b.visible = shown

	func _binder_rect(index: int) -> Rect2:
		return Rect2(_right_x() + 8 + index * 49, 62, 46, 90)

	func _row_rect(index: int) -> Rect2:
		return Rect2(7, 86 + index * 37, _left_width() - 14, 36)

	func _file_rect(index: int) -> Rect2:
		return Rect2(_right_x() + 17 + index * 135, 205, 124, 84)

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
		_put(caps.open, Rect2(size.x - 75, 384, 65, 24), not software and category >= 0 and not reading)
		caps.open.disabled = file < 0
		for index in range(rows.size()):
			_put(rows[index], _row_rect(index), not software and not empty and page * 7 + index < REPORTS.size())
		for index in range(binders.size()):
			_put(binders[index], _binder_rect(index), not software)
		for index in range(files.size()):
			_put(files[index], _file_rect(index), not software and not empty and not reading and category >= 0 and index < FILES[category].size())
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

	func _screen(rect: Rect2) -> void:
		draw_rect(rect, _ink("border"))
		draw_rect(rect.grow(-1), _ink("panel_alt"))
		var inner := rect.grow(-3)
		draw_rect(inner, _ink("background"))
		draw_rect(Rect2(inner.position, Vector2(inner.size.x, 2)), _ink("background").lerp(_ink("border"), 0.18))
		_line(Vector2(inner.position.x, inner.end.y), Vector2(inner.end.x, inner.end.y), "border_bright")

	func _draw_binder(index: int) -> void:
		var rect := _binder_rect(index)
		var selected := category == index
		var hover := binders[index].is_hovered()
		var pressed := binders[index].is_pressed()
		var count: int = 0 if empty else FILES[index].size()
		var unread := count
		for read_category in read_files.values():
			if read_category == index:
				unread -= 1
		var mark := "%02d%s" % [count, "*" if unread > 0 else ""]
		var face := _ink("active_bg" if selected or hover else "panel_alt")
		if pressed:
			face = _ink("panel")
		draw_set_transform(rect.position)
		if binder_style == 2:
			draw_rect(Rect2(1, 1, 44, 88), _ink("text_bright") if selected else face)
			draw_texture_rect(ORIGINAL, Rect2(0, 0, 46, 90), false, _ink("background" if selected else "accent"))
		else:
			var outline := PackedVector2Array([Vector2(1,1), Vector2(40,1), Vector2(45,6), Vector2(45,89), Vector2(1,89)])
			draw_colored_polygon(outline, face)
			draw_polyline(PackedVector2Array([Vector2(1,89), Vector2(1,1), Vector2(40,1), Vector2(45,6), Vector2(45,89), Vector2(1,89)]), _ink("border_bright" if selected or hover else "border"))
			draw_rect(Rect2(3, 3, 2, 84), _ink("border_bright"))
			draw_rect(Rect2(8, 8, 31, 57), _ink("background") if binder_style == 0 else _ink("muted"))
			if binder_style == 0:
				draw_rect(Rect2(8, 8, 31, 57), _ink("border"), false)
				_line(Vector2(9,64), Vector2(38,64), "border_bright")
			draw_rect(Rect2(8, 69, 31, 11), _ink("background"))
			_line(Vector2(9,84), Vector2(37,84))
			_line(Vector2(9,86), Vector2(37,86))
			if selected:
				draw_rect(Rect2(1, 2, 3, 85), _ink("accent"))
		var font := P.technical_font()
		var ink := _ink("background" if (binder_style == 2 and selected) or binder_style == 1 else "text_bright")
		draw_set_transform(rect.position + Vector2(33, 63), -PI * 0.5)
		draw_string(font, Vector2.ZERO, NAMES[index], HORIZONTAL_ALIGNMENT_CENTER, 54, 10, ink)
		draw_set_transform(rect.position + Vector2(19, 63), -PI * 0.5)
		draw_string(font, Vector2.ZERO, CODES[index], HORIZONTAL_ALIGNMENT_CENTER, 54, 8, ink)
		draw_set_transform(rect.position)
		draw_string(font, Vector2(8, 78 if binder_style != 2 else 75), mark, HORIZONTAL_ALIGNMENT_CENTER, 31, 10, _ink("background" if binder_style == 2 and selected else "accent"))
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
		var total := 0 if empty else 19
		var unread := total - read_reports.size() - read_files.size()
		_text(size.x-276,22,"TOTAL %02d   UNREAD %02d" % [total,unread],11,"text_bright",166,HORIZONTAL_ALIGNMENT_RIGHT)
		_plate(Rect2(0,44,_left_width(),376))
		_text(8,59,"// INFORMATION REGISTER",12,"accent")
		_text(8,73,"%02d GENERATED / PAGE %02d" % [0 if empty else REPORTS.size(),page+1],10,"muted")
		_screen(Rect2(4,79,_left_width()-8,303))
		if empty:
			_text(12,100,"NO GENERATED REPORTS",11,"muted")
		for index in range(7):
			var rect := _row_rect(index)
			var absolute := page * 7 + index
			if not empty and absolute < REPORTS.size():
				var item: Array = REPORTS[absolute]
				if report == absolute or rows[index].is_hovered():
					draw_rect(rect,_ink("active_bg"))
				draw_rect(Rect2(rect.position+Vector2(3,7),Vector2(2,20)),_ink("accent" if report == absolute else "border"))
				_text(rect.position.x+9,rect.position.y+13,item[0],11,"text" if read_reports.has(absolute) else "text_bright",rect.size.x-16)
				_text(rect.position.x+9,rect.position.y+27,"WX / "+str(item[1]),10,"muted")
				_line(Vector2(rect.position.x,rect.end.y),rect.end)
		_text(_left_width()-82,405,"%02d / %02d" % [page+1,1 if empty else 2],10,"muted")
		# One common mounting plate for the shelf and contextual screen.
		_plate(Rect2(rx,44,rw,376))
		_text(rx+8,59,"// TECHNICAL LIBRARY",12,"accent")
		draw_rect(Rect2(rx+5,61,rw-10,94),_ink("background"))
		_line(Vector2(rx+5,155),Vector2(size.x-5,155),"border_bright")
		for index in range(NAMES.size()):
			_draw_binder(index)
		# Deliberately reserve the remaining shelf for real future categories.
		_screen(Rect2(rx+4,162,rw-8,254))
		var x := rx+15
		if reading:
			_draw_reader(x)
		elif category >= 0:
			_draw_browser(x)
		else:
			_text(x,184,"// INFORMATION OVERVIEW",12,"accent")
			_text(x,210,"LOCAL RECORDS",11,"muted")
			_text(x+116,210,"%02d" % total,18,"text_bright")
			_text(x,234,"UNREAD",11,"muted")
			_text(x+116,234,"%02d" % unread,18,"text_bright")
			_line(Vector2(x,246),Vector2(size.x-15,246))
			_text(x,267,"GENERATED REPORTS",11,"muted")
			_text(x+155,267,"%02d" % (0 if empty else REPORTS.size()),12,"text")
			_text(x,287,"LIBRARY RECORDS",11,"muted")
			_text(x+155,287,"%02d" % (0 if empty else 11),12,"text")

	func _draw_browser(x: float) -> void:
		_text(x,184,"// "+str(NAMES[category])+" / RECORD INDEX",12,"accent")
		if empty:
			_text(x,211,"NO LOCAL RECORDS",11,"muted")
			return
		var records := _category_files()
		for index in range(records.size()):
			var r := _file_rect(index)
			var icon_size := Vector2(52,52) if category != 2 else Vector2(70,54)
			var icon_rect := Rect2(r.position+Vector2((r.size.x-icon_size.x)*0.5,0),icon_size)
			if index == file or files[index].is_hovered():
				draw_rect(icon_rect,_ink("active_bg"))
			draw_texture_rect(ICONS[category],icon_rect,false,_ink("accent"))
			_text(r.position.x,r.position.y+70,records[index],10,"text_bright" if file == index else "text",r.size.x,HORIZONTAL_ALIGNMENT_CENTER)
		_line(Vector2(x,374),Vector2(size.x-15,374))
		_text(x,400,"SELECTED: "+str(records[file]) if file >= 0 else "SELECT RECORD",11,"muted",size.x-x-82)

	func _draw_reader(x: float) -> void:
		var subject := ""
		var sender := ""
		var body := ""
		var footer := ""
		if report >= 0:
			var item: Array = REPORTS[report]
			subject = item[0]
			sender = "SOURCE: WX-01 / ISSUE: "+str(item[1])
			body = item[3]
			_text(x,184,"// GENERATED REPORT / READER",12,"accent")
		else:
			subject = _category_files()[file]
			sender = "SOURCE: LOCAL LIBRARY / SYNTHETIC RECORD"
			body = "Synthetic content for the visual workshop.\nNo actual station record is opened."
			if category == 1 and subject == FILES[1][0]:
				sender = "SENDER: NET:7C04.91B2 / ID:Mel"
				body = "I cant really vouch for the content but this is the forward\nof the latest entertainment update.\n\nIt consists of 20 payloads. So I'll let it crawl through\nthe network. It's probably going to take some time."
				footer = "ATTACHMENT: D7C04004808.VTR"
			_text(x,184,"// "+str(NAMES[category])+" / READER",12,"accent")
		_text(x,205,"SUBJECT",10,"muted")
		_text(x+60,205,subject,13,"text_bright",size.x-x-76)
		_text(x,222,sender,10,"muted")
		_line(Vector2(x,230),Vector2(size.x-15,230))
		var y := 250.0
		for line in body.split("\n"):
			_text(x,y,line,12,"text",size.x-x-15)
			y += 18
		_line(Vector2(x,384),Vector2(size.x-15,384))
		_text(x,402,footer if not footer.is_empty() else "LOCAL RECORD / WORKSHOP FIXTURE",11,"accent" if not footer.is_empty() else "muted")
