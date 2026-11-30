extends VBoxContainer
## Session control and last-record data terminal. No transfer behavior in UI.
const Palettes = preload("res://ui/palettes.gd")
signal navigation_requested(instrument: String, terminal: String)
var palette_id: String
var terminal_id: String
var _nav_buttons: Dictionary = {}
var _unit: Dictionary = {}
var _headline: Label
var _path: Label
var _status: Label
var _contact: Label
var _rate: Label
var _transfer: Label
var _progress: ProgressBar
var _download: Label
var _upload: Label
var _result: Label

func _init(palette: String, id: String) -> void:
	palette_id = palette
	terminal_id = id

func _label(parent: Control, text: String, size: int, role: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", Palettes.color(palette_id, role))
	parent.add_child(label)
	return label

func _panel(parent: Container) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 6)
	panel.add_child(stack)
	return stack

func _navigation_strip(active: String) -> void:
	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation",4)
	add_child(nav)
	for item in [["COMMS","communications"],["SAT CTRL","satellite"],["SAT DATA","satellite_data"]]:
		var button := Button.new()
		button.text = item[0]
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size",12)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.disabled = item[1] == active
		button.add_theme_stylebox_override("disabled",Palettes.style(palette_id,"active_bg","accent"))
		button.add_theme_color_override("font_disabled_color",Palettes.color(palette_id,"text_bright"))
		button.pressed.connect(_navigate.bind(str(item[1]),terminal_id))
		_nav_buttons[item[1]] = button
		nav.add_child(button)
	nav.add_child(VSeparator.new())
	for id in ["SAT-01","SAT-02"]:
		var button := Button.new()
		button.text = id
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size",12)
		button.disabled = id == terminal_id
		button.add_theme_stylebox_override("disabled",Palettes.style(palette_id,"active_bg","accent"))
		button.add_theme_color_override("font_disabled_color",Palettes.color(palette_id,"text_bright"))
		button.pressed.connect(_navigate.bind(active,id))
		_nav_buttons[id] = button
		nav.add_child(button)

func _navigate(instrument: String, id: String) -> void:
	navigation_requested.emit(instrument,id)

func _ready() -> void:
	add_theme_constant_override("separation", 4)
	_navigation_strip("satellite_data")
	_headline = _label(self, "", 17, "text_bright")
	_path = _label(self, "", 14, "accent")
	add_child(HSeparator.new())
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	add_child(body)
	var left := _panel(body)
	_label(left, "// SESSION CONTROL", 13, "accent")
	_status = _label(left, "", 13, "text")
	_contact = _label(left, "", 13, "text")
	_rate = _label(left, "", 13, "text_bright")
	left.add_child(HSeparator.new())
	_label(left, "// ACTIVE DATA EXCHANGE", 13, "accent")
	_transfer = _label(left, "", 14, "text_bright")
	_progress = ProgressBar.new()
	_progress.custom_minimum_size.y = 13
	_progress.show_percentage = false
	_progress.add_theme_stylebox_override("background", Palettes.style(palette_id, "panel_alt", "border"))
	_progress.add_theme_stylebox_override("fill", Palettes.style(palette_id, "active_bg", "accent"))
	left.add_child(_progress)
	var right := _panel(body)
	_label(right, "// RECEIVED EPHEMERIS ARCHIVE", 13, "accent")
	_download = _label(right, "", 13, "text")
	_download.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(HSeparator.new())
	_label(right, "// DIAGNOSTIC UPLOAD / LAST ACK", 13, "accent")
	_upload = _label(right, "", 13, "text")
	_upload.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result = _label(self, "COMMAND CHANNEL READY", 13, "muted")
	_result.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

func _stamp(seconds: int) -> String:
	return "--" if seconds < 0 else "T+%03d:%02d:%02d" % [floori(float(seconds) / 3600.0), floori(float(seconds % 3600) / 60.0), seconds % 60]

func refresh(snapshot: Dictionary, now: int) -> void:
	_unit = snapshot.units[terminal_id]
	var data: Dictionary = _unit.data
	_headline.text = "%s / %s / %s" % [terminal_id, data.state, data.reason]
	_headline.add_theme_color_override("font_color", Palettes.color(palette_id, "warning" if data.state in ["LOST", "FAILED"] else "text_bright"))
	_path.text = "%s   >   %s   >   %s" % [data.rack if not data.rack.is_empty() else "UNASSIGNED", terminal_id, _unit.target if not _unit.target.is_empty() else "NO TARGET"]
	var rack_status := "UNASSIGNED" if data.rack.is_empty() else ("NOT READY" if not data.rack_ready else (("IN USE" if data.active else "AVAILABLE") if data.rack_free else "RESERVED ELSEWHERE"))
	_status.text = "PROCESSOR  %s\nCARRIER    %s" % [rack_status, _unit.contact]
	if data.state == "REGISTERING":
		_status.text += "\nREGISTER   %d/3 s   TIMEOUT %d/8 s" % [data.registration, data.elapsed]
	else:
		_status.text += "\nVERIFIED   %s" % _stamp(data.verified_at)
	var prediction: Dictionary = _unit.prediction
	_contact.text = "NO TARGET SELECTED" if prediction.is_empty() else ("PREDICTED LOS IN %d s" % prediction.seconds_remaining if prediction.visible else "PREDICTED AOS IN %d s" % prediction.seconds_to_start)
	_rate.text = "CAPACITY   %.1f KiB/s" % (float(data.rate_bps) / 1024.0) if data.state == "LINKED" and data.rate_bps > 0 else "CAPACITY   --"
	var total: String = str(data.total) if data.total > 0 else "--"
	_transfer.text = "%s / %s\nREQ %06d   %d / %s B" % [data.direction if not data.direction.is_empty() else "DATA", data.transfer, data.sequence, data.bytes, total]
	_progress.max_value = maxi(1, data.total)
	_progress.value = data.bytes
	var received: Dictionary = data.last_download
	if received.is_empty():
		_download.text = "NO ARCHIVE RECEIVED"
	else:
		_download.text = "%s / REQ %06d\n%d RECORDS / %d B\nISSUED   %s\nRECEIVED %s\nAGE      %d s\nFIRST RECORD: %s" % [received.source, received.sequence, received.rows, received.bytes, _stamp(received.issued_at), _stamp(received.received_at), maxi(0, now - int(received.received_at)), received.preview]
	var uploaded: Dictionary = data.last_upload
	if uploaded.is_empty():
		_upload.text = "NO ACKNOWLEDGED UPLOAD"
	else:
		_upload.text = "%s / REQ %06d\n%d B ACCEPTED\nISSUED %s\nACK    %s" % [uploaded.destination, uploaded.sequence, uploaded.bytes, _stamp(uploaded.issued_at), _stamp(uploaded.acknowledged_at)]

func command_slots() -> Dictionary:
	var slots := {}
	if _unit.is_empty():
		return slots
	var data: Dictionary = _unit.data
	if not data.active:
		if data.rack != "NET-01":
			slots[0] = _command("NET-01", "rack", "NET-01")
		if data.rack != "NET-02":
			slots[1] = _command("NET-02", "rack", "NET-02")
	if data.active:
		slots[2] = _command("DROP", "disconnect")
	elif data.can_connect:
		slots[2] = _command("CONNECT", "connect")
	if data.can_transfer:
		slots[3] = _command("GET EPH", "download")
		slots[4] = _command("SEND DIAG", "upload")
	return slots

func _command(caption: String, action: String, value: String = "") -> Dictionary:
	return {"caption": caption, "action": action, "value": value}

func show_result(result: Dictionary) -> void:
	_result.text = result.message
	_result.add_theme_color_override("font_color", Palettes.color(palette_id, "accent" if result.accepted else "warning"))
