extends VBoxContainer
## Session control and last-record data terminal. No transfer behavior in UI.
const Palettes = preload("res://ui/palettes.gd")
signal navigation_requested(instrument: String, terminal: String)
signal command_requested(command: Dictionary)
signal slots_changed
var palette_id: String
var terminal_id: String
var _nav_buttons: Dictionary = {}
var _unit: Dictionary = {}
var _pair: Dictionary = {}
var _long_range := false
var _headline: Label
var _path: Button
var _terminal_box: Button
var _orb_box: Label
var _local_wire: Label
var _remote_wire: Label
var _status: Label
var _contact: Label
var _rate: Label
var _transfer: Label
var _progress: ProgressBar
var _download: Label
var _upload: Label
var _result: Label
var _session_button: Button
var _get_button: Button
var _send_button: Button
var _inhibitor: Label
var _traffic: Label
var _normal: VBoxContainer
var _rack_register: Control
var _rack_rows: Array[Button] = []
var _rack_status: Label
var _apply: Button
var _cancel: Button
var _rack_preview := false
var _original_rack := ""
var _pending_rack := ""
var _rack_conditions: Dictionary = {}
var _generation := 0
const RACK_CHOICES := ["NET-01","NET-02",""]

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
	panel.size_flags_stretch_ratio = 1.0
	parent.add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 4)
	panel.add_child(stack)
	return stack

func _navigation_strip(active: String) -> void:
	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation",4)
	add_child(nav)
	for item in [["COMMS","communications"],["SAT CTRL","satellite"],["SAT DATA","satellite_data"],["CATALOGUE","catalogue"]]:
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
	var path := HBoxContainer.new()
	path.add_theme_constant_override("separation",4)
	add_child(path)
	_path = _button(path)
	_path.custom_minimum_size = Vector2(130,40)
	_path.pressed.disconnect(_release.bind(_path))
	_path.pressed.connect(_open_rack)
	_path.tooltip_text = "Open processor selection register"
	_local_wire = _label(path,"---",13,"muted")
	_terminal_box = _button(path)
	_terminal_box.custom_minimum_size = Vector2(130,40)
	_terminal_box.pressed.disconnect(_release.bind(_terminal_box))
	_terminal_box.pressed.connect(_navigate.bind("satellite",terminal_id))
	_terminal_box.tooltip_text = "Open SAT CTRL"
	_remote_wire = _label(path,"---",13,"muted")
	var orbit_panel := PanelContainer.new()
	orbit_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	path.add_child(orbit_panel)
	_orb_box = _label(orbit_panel,"",12,"text_bright")
	_orb_box.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(HSeparator.new())
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	add_child(body)
	var left := _panel(body)
	_normal = left
	_label(left, "// SESSION CONTROL", 13, "accent")
	_status = _label(left, "", 12, "text")
	_contact = _label(left, "", 12, "text")
	_rate = _label(left, "", 12, "text_bright")
	_session_button = _button(left)
	_inhibitor = _label(left,"",11,"muted")
	_inhibitor.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	left.add_child(HSeparator.new())
	_label(left, "// ACTIVE DATA EXCHANGE", 13, "accent")
	_transfer = _label(left, "", 12, "text_bright")
	_progress = ProgressBar.new()
	_progress.custom_minimum_size.y = 13
	_progress.show_percentage = false
	_progress.add_theme_stylebox_override("background", Palettes.style(palette_id, "panel_alt", "border"))
	_progress.add_theme_stylebox_override("fill", Palettes.style(palette_id, "active_bg", "accent"))
	left.add_child(_progress)
	_traffic = _label(left,"",11,"text")
	var actions := HBoxContainer.new()
	left.add_child(actions)
	_get_button = _button(actions)
	_send_button = _button(actions)
	_build_rack_register(left.get_parent())
	var right := _panel(body)
	_label(right, "// RECEIVED EPHEMERIS ARCHIVE", 13, "accent")
	_download = _record(right)
	right.add_child(HSeparator.new())
	_label(right, "// DIAGNOSTIC UPLOAD / LAST ACK", 13, "accent")
	_upload = _record(right)
	_result = _label(self, "COMMAND CHANNEL READY", 13, "muted")
	_result.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

func _record(parent: VBoxContainer) -> Label:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = 56
	parent.add_child(scroll)
	var reading := _label(scroll,"",12,"text")
	reading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return reading

func _button(parent: Control) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.clip_text = true
	b.add_theme_font_size_override("font_size",12)
	parent.add_child(b)
	for role in ["normal","hover","pressed","disabled"]:
		var style := b.get_theme_stylebox(role).duplicate() as StyleBox
		style.content_margin_top = 2
		style.content_margin_bottom = 2
		style.content_margin_left = 4
		style.content_margin_right = 4
		b.add_theme_stylebox_override(role,style)
	b.button_down.connect(_capture.bind(b))
	b.pressed.connect(_release.bind(b))
	return b

func _capture(b: Button) -> void:
	b.set_meta("held",b.get_meta("command",{}).duplicate(true))
	b.set_meta("generation",_generation)

func _release(b: Button) -> void:
	var command: Dictionary = b.get_meta("held",{})
	if b.has_meta("held"):
		b.remove_meta("held")
	if b.disabled or not b.is_visible_in_tree() or command.is_empty() or command != b.get_meta("command",{}) or b.get_meta("generation",-1) != _generation:
		return
	execute_command(command)

func _set_button(b: Button, caption: String, action: String, value: String, enabled: bool) -> void:
	var command := _command("", action, value)
	if b.has_meta("held") and (not enabled or b.get_meta("held") != command):
		b.remove_meta("held")
	b.text = caption
	b.disabled = not enabled
	b.set_meta("command", command)

func _build_rack_register(panel: Control) -> void:
	_rack_register = Control.new()
	_rack_register.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_child(_rack_register)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation",5)
	_rack_register.add_child(stack)
	stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_label(stack,"// PROCESSOR SELECT",13,"accent")
	_rack_status = _label(stack,"",12,"text_bright")
	for i in range(RACK_CHOICES.size()):
		var b := _button(stack)
		b.custom_minimum_size.y = 28
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_rack_rows.append(b)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(spacer)
	var actions := HBoxContainer.new()
	stack.add_child(actions)
	_apply = _button(actions)
	_cancel = _button(actions)
	_rack_register.hide()

func _rack_name(value: String) -> String:
	return "UNASSIGNED" if value.is_empty() else value

func _rack_valid() -> bool:
	return _rack_preview and not _unit.is_empty() and not _unit.data.active and _unit.data.rack == _original_rack

func _open_rack() -> void:
	if _unit.is_empty() or _unit.data.active or _rack_preview:
		return
	_rack_preview = true
	_original_rack = _unit.data.rack
	_pending_rack = _original_rack
	_generation += 1
	_update_controls()
	slots_changed.emit()

func cancel_preview() -> bool:
	if not _rack_preview:
		return false
	_rack_preview = false
	_original_rack = ""
	_pending_rack = ""
	_generation += 1
	_update_controls()
	slots_changed.emit()
	return true

func execute_command(cmd: Dictionary) -> void:
	match cmd.action:
		"rack_pick":
			if _rack_valid() and cmd.value in RACK_CHOICES and cmd.value != _pending_rack:
				_pending_rack = cmd.value
				_generation += 1
				_update_controls()
				slots_changed.emit()
		"rack_apply":
			if _rack_valid() and cmd.value == _pending_rack and _pending_rack in RACK_CHOICES and _pending_rack != _original_rack:
				var chosen := _pending_rack
				cancel_preview()
				command_requested.emit(_command("","rack",chosen))
		"cancel":
			cancel_preview()
		_:
			if not _rack_preview:
				command_requested.emit(cmd)

func _update_controls() -> void:
	if _unit.is_empty():
		return
	var data: Dictionary = _unit.data
	_path.disabled = data.active or _rack_preview
	_set_button(_session_button,"DROP SESSION" if data.active else "CONNECT","disconnect" if data.active else "connect","",not _rack_preview and (data.active or data.can_connect))
	_set_button(_get_button,"GET EPH","download","",not _rack_preview and data.can_transfer)
	_set_button(_send_button,"SEND DIAG","upload","",not _rack_preview and data.can_transfer)
	var reason := ""
	if not data.active and not data.can_connect:
		if _unit.target.is_empty():
			reason = "SELECT TARGET IN SAT CTRL"
		elif data.rack.is_empty():
			reason = "ASSIGN PROCESSOR"
		elif not data.rack_ready:
			reason = "PROCESSOR NOT READY"
		elif not data.rack_free:
			reason = "PROCESSOR RESERVED ELSEWHERE"
		elif _long_range:
			reason = "CHECK BOTH DISHES IN SAT CTRL"
		elif not _unit.rf_ready:
			reason = "TERMINAL NOT READY"
		else:
			reason = "CARRIER LOCK REQUIRED"
	elif data.state == "REGISTERING":
		reason = "AWAIT REGISTRATION"
	elif data.active and not data.can_transfer:
		reason = "NATIVE EXCHANGE IN PROGRESS"
	_inhibitor.text = reason
	_normal.modulate.a = 0.0 if _rack_preview else 1.0
	_rack_register.visible = _rack_preview
	if not _rack_preview:
		return
	_rack_status.text = "CURRENT: "+_rack_name(_original_rack)+"\nPENDING: "+_rack_name(_pending_rack)
	for i in range(RACK_CHOICES.size()):
		var value: String = RACK_CHOICES[i]
		var b := _rack_rows[i]
		var label := _rack_name(value)
		if not value.is_empty():
			label += " / "+str(_rack_conditions.get(value,"--"))
		if value == _original_rack:
			label += " *"
		var selected := value == _pending_rack
		_set_button(b,("> " if selected else "  ")+label,"rack_pick",value,true)
		var style := Palettes.style(palette_id,"active_bg" if selected else "panel","accent" if selected else "border")
		style.content_margin_top = 2
		style.content_margin_bottom = 2
		b.add_theme_stylebox_override("normal",style)
	_set_button(_apply,"APPLY","rack_apply",_pending_rack,_pending_rack != _original_rack)
	_set_button(_cancel,"CANCEL","cancel","",true)

func _stamp(seconds: int) -> String:
	return "--" if seconds < 0 else "T+%03d:%02d:%02d" % [floori(float(seconds) / 3600.0), floori(float(seconds % 3600) / 60.0), seconds % 60]

func refresh(snapshot: Dictionary, now: int, rack_conditions: Dictionary = {}, traffic: Dictionary = {}) -> void:
	_rack_conditions = rack_conditions
	var was_long_range := _long_range
	var previous_tx: String = _pair.get("tx", "")
	_pair = snapshot.get("long_range", {})
	_long_range = _pair.get("mode", "STANDARD") == "LONG RANGE"
	_unit = snapshot.units[terminal_id].duplicate(true)
	if _long_range:
		_unit.data = _pair.data
	if was_long_range != _long_range or (_long_range and previous_tx != _pair.tx):
		_generation += 1
		if _rack_preview:
			cancel_preview()
	var data: Dictionary = _unit.data
	_headline.text = "%s / %s / %s" % ["SAT-LR / LONG RANGE" if _long_range else terminal_id, data.state, data.reason]
	_headline.add_theme_color_override("font_color", Palettes.color(palette_id, "warning" if data.state in ["LOST", "FAILED"] else "text_bright"))
	var rack_status := "UNASSIGNED" if data.rack.is_empty() else ("NOT READY" if not data.rack_ready else ("IN USE" if data.active else ("AVAILABLE" if data.rack_free else "RESERVED ELSEWHERE")))
	_path.text = _rack_name(data.rack)+"\n"+rack_status
	_terminal_box.text = ("SAT-LR / " + terminal_id + " " + String(_unit.role) if _long_range else terminal_id)+"\n"+_unit.contact
	_orb_box.text = (_unit.target if not _unit.target.is_empty() else "NO TARGET")+"\n"+("VERIFIED" if data.state == "LINKED" else "UNVERIFIED")
	_local_wire.text = "----" if data.active else ("- - " if not data.rack.is_empty() else "  --")
	_local_wire.add_theme_color_override("font_color",Palettes.color(palette_id,"accent" if data.active else "muted"))
	_remote_wire.text = "<-->" if data.state == "LINKED" else ("<---" if _unit.measurement.get("carrier",false) else "- - ")
	_remote_wire.add_theme_color_override("font_color",Palettes.color(palette_id,"accent" if data.state == "LINKED" or _unit.measurement.get("carrier",false) else "muted"))
	_status.text = "PROCESSOR  %s\nCARRIER    %s" % [rack_status, _unit.contact]
	if _long_range:
		_status.text = "PROCESSOR  %s\nTX %s / %s\nRX %s / %s" % [rack_status, _pair.tx, snapshot.units[_pair.tx].contact, _pair.rx, snapshot.units[_pair.rx].contact]
	if data.state == "REGISTERING":
		_status.text += "\nREGISTER   %d/%d s   TIMEOUT %d/%d s" % [data.registration, data.get("registration_required", 3), data.elapsed, data.get("registration_timeout", 8)]
	else:
		_status.text += "\nVERIFIED   %s" % _stamp(data.verified_at)
	var prediction: Dictionary = _unit.prediction
	_contact.text = "NO TARGET SELECTED" if prediction.is_empty() else ("PREDICTED LOS IN %d s" % prediction.seconds_remaining if prediction.visible else "PREDICTED AOS IN %d s" % prediction.seconds_to_start)
	_rate.text = "CAPACITY   %.1f KiB/s" % (float(data.rate_bps) / 1024.0) if data.state == "LINKED" and data.rate_bps > 0 else "CAPACITY   --"
	if _long_range and data.state == "LINKED":
		_rate.text = "CAPACITY TX %d / RX %d B/s" % [data.uplink_bps, data.downlink_bps]
	var total: String = str(data.total) if data.total > 0 else "--"
	_transfer.text = "%s / %s\nREQ %06d   %d / %s B" % [data.direction if not data.direction.is_empty() else "DATA", data.transfer, data.sequence, data.bytes, total]
	_progress.visible = data.total > 0
	_progress.max_value = maxi(1, data.total)
	_progress.value = data.bytes
	var interval: Dictionary = traffic.get("uplinks",{}).get("SAT-LR" if _long_range else terminal_id,{})
	_traffic.text = "LAST INTERVAL / --\nNATIVE TX -- / RX --\nROUTED TX -- / RX --"
	if int(traffic.get("interval_end",-1)) >= 0 and not data.rack.is_empty() and interval.get("rack","") == data.rack:
		_traffic.text = "LAST INTERVAL / %s\nNATIVE TX %d B / RX %d B\nROUTED TX %d B / RX %d B" % [_stamp(int(traffic.interval_end)),int(interval.get("native_tx",0)),int(interval.get("native_rx",0)),int(interval.get("routed_tx",0)),int(interval.get("routed_rx",0))]
	var received: Dictionary = data.last_download
	if received.is_empty():
		_download.text = "NO ARCHIVE RECEIVED"
	else:
		_download.text = "%s / REQ %06d\n%d RECORDS / %d B\nISSUED   %s\nRECEIVED %s\nAGE      %d s\nFIRST RECORD: %s" % [received.source, received.sequence, received.rows, received.bytes, _stamp(received.issued_at), _stamp(received.received_at), maxi(0, now - int(received.received_at)), received.preview]
	var uploaded: Dictionary = data.last_upload
	if uploaded.is_empty():
		_upload.text = "NO ACKNOWLEDGED UPLOAD"
	else:
		_upload.text = "%s / REQ %06d\n%d B ACCEPTED\nISSUED %s\nACK    %s\nAGE    %d s" % [uploaded.destination, uploaded.sequence, uploaded.bytes, _stamp(uploaded.issued_at), _stamp(uploaded.acknowledged_at),maxi(0,now-int(uploaded.acknowledged_at))]
	if _rack_preview and not _rack_valid():
		cancel_preview()
	_update_controls()

func command_slots() -> Dictionary:
	var slots := {}
	if _unit.is_empty():
		return slots
	if _rack_preview:
		for i in range(RACK_CHOICES.size()):
			slots[i] = _command(_rack_name(RACK_CHOICES[i]),"rack_pick",RACK_CHOICES[i])
		if _pending_rack != _original_rack:
			slots[3] = _command("APPLY","rack_apply",_pending_rack)
		slots[7] = _command("CANCEL","cancel")
		return slots
	var data: Dictionary = _unit.data
	if not data.active:
		if data.rack != "NET-01":
			slots[0] = _command("NET-01", "rack", "NET-01")
		if data.rack != "NET-02":
			slots[1] = _command("NET-02", "rack", "NET-02")
		if not data.rack.is_empty():
			slots[5] = _command("UNASSIGN","rack","")
	if data.active:
		slots[2] = _command("DROP", "disconnect")
	elif data.can_connect:
		slots[2] = _command("CONNECT", "connect")
	if data.can_transfer:
		slots[3] = _command("GET EPH", "download")
		slots[4] = _command("SEND DIAG", "upload")
	return slots

func _command(caption: String, action: String, value: String = "") -> Dictionary:
	var command := {"caption": caption, "action": action, "value": value}
	var binding: Array = [_long_range]
	if _long_range:
		binding.append(_pair.get("tx", ""))
	if action in ["connect", "disconnect", "download", "upload"]:
		binding.append(_unit.get("target", ""))
		binding.append(_unit.get("data", {}).get("rack", ""))
	elif action in ["rack", "rack_pick", "rack_apply"]:
		binding.append(_unit.get("data", {}).get("rack", ""))
	command["binding"] = binding
	return command

func show_result(result: Dictionary) -> void:
	_result.text = result.message
	_result.add_theme_color_override("font_color", Palettes.color(palette_id, "accent" if result.accepted else "warning"))
