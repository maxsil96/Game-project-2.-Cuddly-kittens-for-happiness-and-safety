extends VBoxContainer
## Session control and last-record data terminal. No transfer behavior in UI.
const Palettes = preload("res://ui/palettes.gd")
const Recess = preload("res://ui/instrumentation/recessed_screen.gd")
const Cap = preload("res://ui/instrumentation/compact_instrument_button.gd")
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
const CANVAS := Vector2(960,450)
const LEFT := Rect2(4,106,466,300)
const RIGHT := Rect2(476,106,480,300)
var vhf_available := true
var _holder: Control
var _face: Control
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
var _upload: Label
var _result: Label
var _session_button: Button
var _send_button: Button
var _inhibitor: Label
var _traffic: Label
var _normal: Control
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

func _place(node: Control, rect: Rect2) -> void:
	node.position = rect.position
	node.size = rect.size

func _fixed_label(parent: Control, rect: Rect2, caption: String, fs: int, role: String) -> Label:
	var label := _label(parent,caption,fs,role)
	label.add_theme_font_override("font",Palettes.technical_font())
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.clip_text = true
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_place(label,rect)
	return label

func _navigation_strip() -> void:
	var nav := [["SAT CTRL","satellite",terminal_id],["CATALOGUE","catalogue",terminal_id],["SAT-01","satellite_data","SAT-01"],["SAT-02","satellite_data","SAT-02"],["HF-01","hf_link","HF-01"],["VHF-01","vhf_link","VHF-01"]]
	for i in range(nav.size()):
		var entry: Array = nav[i]
		var key: String = entry[1] if i < 2 else entry[2]
		var button := Cap.new()
		button.palette_id = palette_id
		button.text = entry[0]
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size",11)
		var selected: bool = i >= 2 and entry[2] == terminal_id
		button.disabled = selected or (entry[2] == "VHF-01" and not vhf_available)
		button.lamp = selected
		button.indicator_on = selected
		_face.add_child(button)
		_place(button,Rect2(472+float(i)*80,9,76,28))
		button.pressed.connect(_navigate.bind(entry[1],entry[2]))
		_nav_buttons[key] = button

func _navigate(instrument: String, id: String) -> void:
	navigation_requested.emit(instrument,id)

func _ready() -> void:
	_holder = Control.new()
	_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_holder)
	_face = Control.new()
	_face.size = CANVAS
	_face.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_holder.add_child(_face)
	_face.draw.connect(_paint_face)
	_holder.resized.connect(_fit)
	_fit()
	_navigation_strip()
	_fixed_label(_face,Rect2(12,6,452,20),terminal_id+" / SATELLITE DATA",16,"text_bright")
	_headline = _fixed_label(_face,Rect2(12,26,452,14),"",10,"text_bright")
	_headline.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_path = _button(_face,Rect2(14,53,270,42),false)
	_path.pressed.disconnect(_release.bind(_path))
	_path.pressed.connect(_open_rack)
	_local_wire = _fixed_label(_face,Rect2(287,57,38,34),"---",13,"muted")
	_local_wire.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_terminal_box = _button(_face,Rect2(328,53,304,42),false)
	_terminal_box.pressed.disconnect(_release.bind(_terminal_box))
	_terminal_box.pressed.connect(_navigate.bind("satellite",terminal_id))
	_remote_wire = _fixed_label(_face,Rect2(636,57,38,34),"---",13,"muted")
	_remote_wire.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_orb_box = _fixed_label(_face,Rect2(678,53,268,42),"",12,"text_bright")
	_orb_box.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_normal = Control.new()
	_face.add_child(_normal)
	_place(_normal,LEFT)
	_normal.draw.connect(_paint_session)
	_fixed_label(_normal,Rect2(8,2,450,17),"SESSION CONTROL",11,"muted")
	_status = _fixed_label(_normal,Rect2(14,26,438,64),"",12,"text")
	_contact = _fixed_label(_normal,Rect2(14,90,438,18),"",11,"text")
	_rate = _fixed_label(_normal,Rect2(14,108,438,18),"",12,"text_bright")
	_session_button = _button(_normal,Rect2(8,134,450,26))
	_inhibitor = _fixed_label(_normal,Rect2(14,160,438,16),"",10,"muted")
	_inhibitor.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_fixed_label(_normal,Rect2(8,178,450,16),"ACTIVE DATA EXCHANGE",11,"muted")
	_transfer = _fixed_label(_normal,Rect2(14,198,438,30),"",11,"text_bright")
	_progress = ProgressBar.new()
	_progress.show_percentage = false
	_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_progress.add_theme_stylebox_override("background",StyleBoxEmpty.new())
	_progress.add_theme_stylebox_override("fill",StyleBoxEmpty.new())
	_normal.add_child(_progress)
	_place(_progress,Rect2(14,229,438,8))
	_progress.draw.connect(func(): Draw.draw_progress(_progress,Rect2(Vector2.ZERO,_progress.size),_progress.value/maxf(1.0,_progress.max_value),palette_id,24))
	_traffic = _fixed_label(_normal,Rect2(14,239,438,36),"",10,"text")
	_send_button = _button(_normal,Rect2(8,276,450,20))
	_build_rack_register(_face)
	_fixed_label(_face,Rect2(484,108,464,18),"DIAGNOSTIC UPLOAD / LAST ACK",11,"muted")
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_face.add_child(scroll)
	_place(scroll,Rect2(490,134,452,258))
	_upload = _label(scroll,"",12,"text")
	_upload.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_upload.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result = _fixed_label(_face,Rect2(11,419,938,20),"COMMAND CHANNEL READY",11,"muted")
	_result.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

func _fit() -> void:
	var factor := maxf(0.001,minf(_holder.size.x/CANVAS.x,_holder.size.y/CANVAS.y))
	_face.scale = Vector2.ONE*factor
	_face.position = ((_holder.size-CANVAS*factor)*0.5).round()

func _fascia(target: CanvasItem, rect: Rect2) -> void:
	target.draw_rect(rect,Recess.fascia_ink(palette_id))
	target.draw_rect(rect,Palettes.color(palette_id,"border"),false)

func _paint_face() -> void:
	for rect in [Rect2(4,4,952,38),Rect2(4,47,952,54),LEFT,RIGHT]:
		_fascia(_face,rect)
	Recess.draw_recess(_face,Rect2(678,53,268,42),palette_id,1.0)
	Recess.draw_recess(_face,Rect2(484,128,464,270),palette_id,2.0,true)
	Recess.draw_recess(_face,Rect2(4,412,952,34),palette_id,1.0)

func _paint_session() -> void:
	Recess.draw_recess(_normal,Rect2(8,20,450,110),palette_id,2.0,true)
	Recess.draw_recess(_normal,Rect2(8,194,450,81),palette_id,2.0,true)

func _button(parent: Control, rect: Rect2, tactile: bool = true) -> Button:
	var b: Button = Cap.new() if tactile else Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.clip_text = true
	b.add_theme_font_size_override("font_size",11)
	parent.add_child(b)
	if b is Cap:
		b.palette_id = palette_id
		b.set_prepared_individual(true)
	else:
		for mode in ["normal","hover","pressed","disabled"]:
			var style := Palettes.style(palette_id,"panel_alt" if mode == "hover" or mode == "pressed" else "panel","accent" if mode == "hover" else "border")
			if mode == "normal" or mode == "disabled":
				style.bg_color = Recess.fascia_ink(palette_id)
			style.content_margin_top = 0
			style.content_margin_bottom = 0
			b.add_theme_stylebox_override(mode,style)
	_place(b,rect)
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
	_place(_rack_register,LEFT)
	_rack_register.draw.connect(_paint_rack)
	_fixed_label(_rack_register,Rect2(8,2,450,18),"PROCESSOR SELECT",11,"muted")
	_rack_status = _fixed_label(_rack_register,Rect2(16,30,434,42),"",12,"text_bright")
	for i in range(RACK_CHOICES.size()):
		var b := _button(_rack_register,Rect2(16,80+float(i)*42,434,34),false)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_rack_rows.append(b)
	_apply = _button(_rack_register,Rect2(8,260,220,32))
	_cancel = _button(_rack_register,Rect2(238,260,220,32))
	_rack_register.hide()

func _paint_rack() -> void:
	_fascia(_rack_register,Rect2(Vector2.ZERO,LEFT.size))
	Recess.draw_recess(_rack_register,Rect2(8,24,450,228),palette_id,2.0,true)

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
	_normal.visible = not _rack_preview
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
		var style := _register_style("active_bg" if selected else "background","accent" if selected else "background", true)
		if not b.has_theme_stylebox_override("normal") or b.get_theme_stylebox("normal") != style:
			b.add_theme_stylebox_override("normal",style)
	_set_button(_apply,"APPLY","rack_apply",_pending_rack,_pending_rack != _original_rack)
	_set_button(_cancel,"CANCEL","cancel","",true)

# Immutable variants are bounded by authored roles and margins.
var _register_styles: Dictionary = {}

func _register_style(fill: String, border: String, vertical: bool = false, horizontal: bool = false) -> StyleBoxFlat:
	var key := [palette_id, fill, border, vertical, horizontal]
	if not _register_styles.has(key):
		var style := Palettes.style(palette_id, fill, border)
		if vertical:
			style.content_margin_top = 2
			style.content_margin_bottom = 2
		if horizontal:
			style.content_margin_left = 3
			style.content_margin_right = 3
		_register_styles[key] = style
	return _register_styles[key]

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
		slots[4] = _command("SEND DIAG", "upload")
	return slots

func _command(caption: String, action: String, value: String = "") -> Dictionary:
	var command := {"caption": caption, "action": action, "value": value}
	var binding: Array = [_long_range]
	if _long_range:
		binding.append(_pair.get("tx", ""))
	if action in ["connect", "disconnect", "upload"]:
		binding.append(_unit.get("target", ""))
		binding.append(_unit.get("data", {}).get("rack", ""))
	elif action in ["rack", "rack_pick", "rack_apply"]:
		binding.append(_unit.get("data", {}).get("rack", ""))
	command["binding"] = binding
	return command

func show_result(result: Dictionary) -> void:
	_result.text = result.message
	_result.add_theme_color_override("font_color", Palettes.color(palette_id, "accent" if result.accepted else "warning"))
