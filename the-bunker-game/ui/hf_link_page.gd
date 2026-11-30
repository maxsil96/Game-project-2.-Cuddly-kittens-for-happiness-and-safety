extends VBoxContainer
## HF instrument. Displays detached observations and emits no simulation changes.
const Palettes = preload("res://ui/palettes.gd")
signal command_requested(command: Dictionary)
signal slots_changed
signal overview_requested

class LinkPath extends Control:
	const Colors = preload("res://ui/palettes.gd")
	var palette_id := "amber"
	var snapshot: Dictionary = {}

	func refresh(value: Dictionary) -> void:
		snapshot = value
		queue_redraw()

	func _draw() -> void:
		if snapshot.is_empty() or size.x <= 0.0 or size.y <= 0.0:
			return
		var scale_factor := minf(size.x / 900.0, size.y / 64.0)
		var origin := (size - Vector2(900, 64) * scale_factor) * 0.5
		draw_set_transform(origin, 0.0, Vector2.ONE * scale_factor)
		var bright := Colors.color(palette_id, "text_bright")
		var muted := Colors.color(palette_id, "muted")
		var accent := Colors.color(palette_id, "accent")
		var border := Colors.color(palette_id, "border")
		var warning := Colors.color(palette_id, "warning")
		var font := get_theme_default_font()
		var rack_name: String = snapshot.rack if not snapshot.rack.is_empty() else "UNASSIGNED"
		var names := [rack_name, "HF-01", snapshot.relay_id]
		var subtitles := ["UNASSIGNED" if snapshot.rack.is_empty() else ("NOT READY" if not snapshot.rack_ready else ("RESERVED HERE" if snapshot.active else ("FREE" if snapshot.rack_free else "USED ELSEWHERE"))),
			"READY" if snapshot.hf_ready else "NOT READY", "VERIFIED" if snapshot.state == "LINKED" else "DIRECTORY ENTRY"]
		var boxes := [Rect2(10, 6, 205, 52), Rect2(348, 6, 205, 52), Rect2(685, 6, 205, 52)]
		for i in range(boxes.size()):
			var rect: Rect2 = boxes[i]
			var line_color := accent if (i == 0 and snapshot.rack_ready) or (i == 1 and snapshot.hf_ready) or (i == 2 and snapshot.state == "LINKED") else border
			draw_rect(rect, Colors.color(palette_id, "panel"))
			draw_rect(rect, line_color, false, 1.5)
			draw_string(font, rect.position + Vector2(0, 21), names[i], HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 18, bright)
			draw_string(font, rect.position + Vector2(0, 39), subtitles[i], HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 12, muted)
		if snapshot.active:
			draw_line(Vector2(215,34),Vector2(348,34),accent,2.0)
		elif not snapshot.rack.is_empty():
			draw_dashed_line(Vector2(215,34),Vector2(348,34),muted,1.5,6.0)
		var carrier: bool = snapshot.measurement.get("carrier", false)
		var path_color := accent if snapshot.state == "LINKED" or carrier else muted
		if snapshot.state == "LINKED":
			draw_line(Vector2(553, 34), Vector2(685, 34), path_color, 2.0)
			draw_polyline(PackedVector2Array([Vector2(672, 29), Vector2(682, 34), Vector2(672, 39)]), path_color, 1.5)
			draw_polyline(PackedVector2Array([Vector2(566, 29), Vector2(556, 34), Vector2(566, 39)]), path_color, 1.5)
		else:
			for x in range(555, 683, 12):
				draw_line(Vector2(x, 34), Vector2(mini(x + 6, 683), 34), path_color, 1.5)
		if carrier and snapshot.state != "LINKED":
			draw_polyline(PackedVector2Array([Vector2(566,29),Vector2(556,34),Vector2(566,39)]),path_color,1.5)
		var caption := "2-WAY VERIFIED" if snapshot.state == "LINKED" else ("CARRIER" if carrier else ("NO OBSERVATION" if snapshot.measurement.is_empty() else "NO CARRIER"))
		draw_string(font, Vector2(553, 21), caption, HORIZONTAL_ALIGNMENT_CENTER, 132, 10, path_color if snapshot.state != "LOST" else warning)
		draw_string(font, Vector2(215, 21), "RESERVED" if snapshot.active else ("CONFIGURED" if not snapshot.rack.is_empty() else "NO ROUTE"), HORIZONTAL_ALIGNMENT_CENTER, 133, 10, muted)
		draw_set_transform(Vector2.ZERO)

# Fixed-scale scalar instruments, not a spectrum or reconstructed RF waveform.
class ReceiverMeters extends Control:
	const Colors = preload("res://ui/palettes.gd")
	const SCALES := [[-130.0,-50.0],[-150.0,-30.0],[0.0,40.0]]
	const NAMES := ["SIGNAL","NOISE","SNR"]
	var palette_id := "amber"
	var values: Array = [null,null,null]

	func refresh(observation: Dictionary) -> void:
		values = [observation.get("signal_dbm"),observation.get("noise_dbm"),observation.get("snr_db")]
		if not observation.get("carrier",false):
			values[0] = null
			values[2] = null
		queue_redraw()

	func _draw() -> void:
		var font := get_theme_default_font()
		var ink := Colors.color(palette_id,"accent")
		var text := Colors.color(palette_id,"text_bright")
		var muted := Colors.color(palette_id,"muted")
		var border := Colors.color(palette_id,"border")
		var empty := Colors.color(palette_id,"panel_alt")
		var width := maxf(1.0,size.x-8.0)
		for i in range(3):
			var y := 12.0+float(i)*33.0
			var value = values[i]
			var low: float = SCALES[i][0]
			var high: float = SCALES[i][1]
			var units := " dB" if i == 2 else " dBm"
			var reading := "--" if value == null else "%.1f" % float(value)
			draw_string(font,Vector2(4,y),NAMES[i],HORIZONTAL_ALIGNMENT_LEFT,-1,11,muted)
			draw_string(font,Vector2(4,y),reading+units,HORIZONTAL_ALIGNMENT_RIGHT,width,11,text)
			var fraction := 0.0 if value == null else clampf((float(value)-low)/(high-low),0.0,1.0)
			var segment_width := width/24.0
			for j in range(24):
				var rect := Rect2(4.0+float(j)*segment_width,y+4.0,maxf(1.0,segment_width-2.0),9.0)
				draw_rect(rect,ink if value != null and fraction >= float(j+1)/24.0 else empty)
				draw_rect(rect,border,false)
			draw_string(font,Vector2(4,y+24),"%d" % int(low),HORIZONTAL_ALIGNMENT_LEFT,-1,9,muted)
			draw_string(font,Vector2(4,y+24),"%d" % int(high),HORIZONTAL_ALIGNMENT_RIGHT,width,9,muted)

var palette_id: String
var _snapshot: Dictionary = {}
var _headline: Label
var _path: LinkPath
var _config: Label
var _signal: Label
var _acquisition: Label
var _transfer: Label
var _transfer_progress: ProgressBar
var _report_header: Label
var _report: Label
var _result: Label
var _meters: ReceiverMeters
var _channel_button: Button
var _rack_button: Button
var _connect_button: Button
var _query_button: Button
var _inhibitor: Label
var _query_status: Label
var _traffic: Label
var _normal: VBoxContainer
var _register: Control
var _choice_heading: Label
var _choice_status: Label
var _choice_rows: Array[Button] = []
var _apply: Button
var _cancel: Button
var _choice_key := ""
var _original := ""
var _candidate := ""
var _generation := 0
var _rack_conditions: Dictionary = {}

func _init(palette: String) -> void:
	palette_id = palette

func _label(parent: Control, value: String, font_size: int, role: String) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Palettes.color(palette_id, role))
	parent.add_child(label)
	return label

func _panel(parent: Container, ratio: float) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = ratio
	parent.add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 3)
	panel.add_child(stack)
	return stack

func _ready() -> void:
	add_theme_constant_override("separation", 3)
	var header := HBoxContainer.new()
	add_child(header)
	var back := Button.new()
	back.text = "COMMS"
	back.focus_mode = Control.FOCUS_NONE
	back.add_theme_font_size_override("font_size",12)
	back.pressed.connect(func() -> void: overview_requested.emit())
	header.add_child(back)
	_headline = _label(header, "", 14, "text_bright")
	_headline.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_headline.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_path = LinkPath.new()
	_path.palette_id = palette_id
	_path.custom_minimum_size.y = 64
	add_child(_path)
	add_child(HSeparator.new())
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	add_child(body)
	var left := _panel(body, 1.0)
	_normal = left
	_label(left, "// LINK CONFIGURATION", 12, "accent")
	var config := HBoxContainer.new()
	left.add_child(config)
	_channel_button = _button(config)
	_rack_button = _button(config)
	_config = _label(left, "", 11, "text")
	left.add_child(HSeparator.new())
	_label(left, "// RECEIVER OBSERVATION", 13, "accent")
	_signal = _label(left, "", 11, "text_bright")
	_meters = ReceiverMeters.new()
	_meters.palette_id = palette_id
	_meters.custom_minimum_size = Vector2(190,105)
	left.add_child(_meters)
	_acquisition = _label(left, "", 11, "text")
	_acquisition.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_connect_button = _button(left)
	_inhibitor = _label(left,"",10,"muted")
	_inhibitor.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_build_register(left.get_parent())
	var right := _panel(body, 1.15)
	_label(right, "// DATA EXCHANGE / STATUS QUERY", 13, "accent")
	_transfer = _label(right, "", 12, "text_bright")
	_transfer_progress = ProgressBar.new()
	_transfer_progress.custom_minimum_size.y = 12
	_transfer_progress.show_percentage = false
	_transfer_progress.add_theme_stylebox_override("background", Palettes.style(palette_id, "panel_alt", "border"))
	_transfer_progress.add_theme_stylebox_override("fill", Palettes.style(palette_id, "active_bg", "accent"))
	right.add_child(_transfer_progress)
	_traffic = _label(right,"",11,"text")
	_query_button = _button(right)
	_query_status = _label(right,"",10,"muted")
	_query_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	right.add_child(HSeparator.new())
	_report_header = _label(right, "", 13, "accent")
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = 80
	right.add_child(scroll)
	_report = _label(scroll, "", 12, "text")
	_report.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_report.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result = _label(self, "COMMAND CHANNEL READY", 13, "muted")
	_result.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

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

func _command(caption: String, action: String, value: String = "") -> Dictionary:
	return {"caption":caption,"action":action,"value":value}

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
	b.text = caption
	b.disabled = not enabled
	b.set_meta("command",_command("",action,value))

func _build_register(panel: Control) -> void:
	_register = Control.new()
	_register.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_child(_register)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation",5)
	_register.add_child(stack)
	stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_choice_heading = _label(stack,"",13,"accent")
	_choice_status = _label(stack,"",12,"text_bright")
	stack.add_child(HSeparator.new())
	for i in range(3):
		var b := _button(stack)
		b.custom_minimum_size.y = 28
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_choice_rows.append(b)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(spacer)
	var actions := HBoxContainer.new()
	stack.add_child(actions)
	_apply = _button(actions)
	_cancel = _button(actions)
	_register.hide()

func _choices() -> Array[String]:
	var values: Array[String] = []
	if _choice_key == "channel":
		values.assign(["A","B"])
	elif _choice_key == "rack":
		values.assign(["NET-01","NET-02",""])
	return values

func _name(value: String) -> String:
	if value.is_empty():
		return "UNASSIGNED" if _choice_key == "rack" else "--"
	return ("CH "+value) if _choice_key == "channel" else value

func _preview_valid() -> bool:
	return not _choice_key.is_empty() and not _snapshot.is_empty() and not _snapshot.active and _snapshot.get(_choice_key,"") == _original

func _open_choice(key: String) -> void:
	if _snapshot.is_empty() or _snapshot.active or not _choice_key.is_empty() or key not in ["channel","rack"]:
		return
	_choice_key = key
	_original = str(_snapshot[key])
	_candidate = _original
	_generation += 1
	_update_controls()
	slots_changed.emit()

func cancel_preview() -> bool:
	if _choice_key.is_empty():
		return false
	_choice_key = ""
	_original = ""
	_candidate = ""
	_generation += 1
	_update_controls()
	slots_changed.emit()
	return true

func execute_command(cmd: Dictionary) -> void:
	match cmd.action:
		"choose":
			_open_choice(cmd.value)
		"pick":
			if _preview_valid() and cmd.value in _choices() and cmd.value != _candidate:
				_candidate = cmd.value
				_generation += 1
				_update_controls()
				slots_changed.emit()
		"apply":
			if _preview_valid() and cmd.value == _candidate and _candidate in _choices() and _candidate != _original:
				var key := _choice_key
				var chosen := _candidate
				cancel_preview()
				command_requested.emit(_command("",key,chosen))
		"cancel":
			cancel_preview()
		_:
			if _choice_key.is_empty():
				command_requested.emit(cmd)

func _update_controls() -> void:
	if _snapshot.is_empty():
		return
	var preview := not _choice_key.is_empty()
	_set_button(_channel_button,"CH "+(_snapshot.channel if not _snapshot.channel.is_empty() else "--"),"choose","channel",not preview and not _snapshot.active)
	_set_button(_rack_button,_snapshot.rack if not _snapshot.rack.is_empty() else "NO NET","choose","rack",not preview and not _snapshot.active)
	_set_button(_connect_button,"DROP SESSION" if _snapshot.active else "CONNECT","disconnect" if _snapshot.active else "connect","",not preview and (_snapshot.active or _snapshot.can_connect))
	_set_button(_query_button,"QUERY","query","",not preview and _snapshot.can_query)
	var reason := ""
	if _snapshot.active:
		reason = "DROP FIRST TO CHANGE CONFIGURATION"
	elif not _snapshot.can_connect:
		if not _snapshot.hf_ready:
			reason = "RADIO NOT READY"
		elif _snapshot.channel.is_empty():
			reason = "SELECT CHANNEL"
		elif _snapshot.rack.is_empty():
			reason = "ASSIGN PROCESSOR"
		elif not _snapshot.rack_ready:
			reason = "PROCESSOR NOT READY"
		elif not _snapshot.rack_free:
			reason = "PROCESSOR RESERVED ELSEWHERE"
	_inhibitor.text = reason
	_query_status.text = "FINISH CONFIGURATION" if preview else ("LINK REQUIRED" if _snapshot.state != "LINKED" else ("EXCHANGE IN PROGRESS" if not _snapshot.can_query else ""))
	_normal.modulate.a = 0.0 if preview else 1.0
	_register.visible = preview
	if not preview:
		return
	_choice_heading.text = "// CHANNEL SELECT" if _choice_key == "channel" else "// PROCESSOR SELECT"
	_choice_status.text = "CURRENT: "+_name(_original)+"\nPENDING: "+_name(_candidate)
	var choices := _choices()
	for i in range(_choice_rows.size()):
		var b := _choice_rows[i]
		b.visible = i < choices.size()
		if not b.visible:
			continue
		var value := choices[i]
		var caption := _name(value)
		if _choice_key == "rack" and not value.is_empty():
			caption += " / "+str(_rack_conditions.get(value,"--"))
		elif _choice_key == "channel" and value == _snapshot.directory_channel:
			caption += " / "+str(_snapshot.relay_id)+" DIRECTORY"
		if value == _original:
			caption += " *"
		var selected := value == _candidate
		_set_button(b,("> " if selected else "  ")+caption,"pick",value,true)
		var style := Palettes.style(palette_id,"active_bg" if selected else "panel","accent" if selected else "border")
		style.content_margin_top = 2
		style.content_margin_bottom = 2
		b.add_theme_stylebox_override("normal",style)
	_set_button(_apply,"APPLY","apply",_candidate,_candidate != _original)
	_set_button(_cancel,"CANCEL","cancel","",true)

func _stamp(seconds: int) -> String:
	if seconds < 0:
		return "--"
	return "T+%03d:%02d:%02d" % [floori(float(seconds) / 3600.0), floori(float(seconds % 3600) / 60.0), seconds % 60]

func refresh(snapshot: Dictionary, now: int, rack_conditions: Dictionary = {}, traffic: Dictionary = {}) -> void:
	_snapshot = snapshot
	_rack_conditions = rack_conditions
	_path.refresh(snapshot)
	_headline.text = "HF-01 / %s     %s" % [snapshot.state, snapshot.reason]
	_headline.add_theme_color_override("font_color", Palettes.color(palette_id, "warning" if snapshot.state in ["FAILED", "LOST"] else "text_bright"))
	_config.text = "DIRECTORY %s / CH %s\nHF %s / NET %s" % [snapshot.relay_id,snapshot.directory_channel,"READY" if snapshot.hf_ready else "NOT READY",str(_rack_conditions.get(snapshot.rack,"UNASSIGNED"))]
	var obs: Dictionary = snapshot.measurement
	_signal.text = "NO CURRENT OBSERVATION" if obs.is_empty() else ("RX CARRIER DETECTED" if obs.carrier else "NO CARRIER DETECTED")
	_meters.refresh(obs)
	if snapshot.state == "ACQUIRING":
		_acquisition.text = "ACQUIRE %d/%d s\nVERIFY %d/%d s" % [snapshot.acquire_elapsed,snapshot.acquire_timeout,snapshot.handshake_seconds,snapshot.handshake_required]
	else:
		_acquisition.text = "LAST VERIFIED "+_stamp(snapshot.last_verified_at)
	var rx_total: String = str(snapshot.response_bytes) if snapshot.response_bytes > 0 else "--"
	_transfer.text = "%s / REQ %06d\nTX %d/%d B    RX %d/%s B" % [snapshot.transfer, snapshot.request_id,
		snapshot.sent_bytes, snapshot.request_bytes, snapshot.received_bytes, rx_total]
	# Response length is unknown before the reply arrives; display progress
	# for the current transfer phase rather than implying total completion.
	_transfer_progress.visible = snapshot.response_bytes > 0 or (snapshot.transfer == "TX REQUEST" and snapshot.request_bytes > 0)
	if snapshot.response_bytes > 0:
		_transfer_progress.max_value = snapshot.response_bytes
		_transfer_progress.value = snapshot.received_bytes
	elif snapshot.transfer == "WAIT REPLY":
		_transfer_progress.max_value = 1
		_transfer_progress.value = 0
	else:
		_transfer_progress.max_value = maxi(1, snapshot.request_bytes)
		_transfer_progress.value = snapshot.sent_bytes
	var interval: Dictionary = traffic.get("uplinks",{}).get("HF-01",{})
	_traffic.text = "LAST INTERVAL / --\nNATIVE TX -- / RX --\nROUTED TX -- / RX --"
	if int(traffic.get("interval_end",-1)) >= 0 and not snapshot.rack.is_empty() and interval.get("rack","") == snapshot.rack:
		_traffic.text = "LAST INTERVAL / %s\nNATIVE TX %d B / RX %d B\nROUTED TX %d B / RX %d B" % [_stamp(int(traffic.interval_end)),int(interval.get("native_tx",0)),int(interval.get("native_rx",0)),int(interval.get("routed_tx",0)),int(interval.get("routed_rx",0))]
	var report: Dictionary = snapshot.last_report
	if report.is_empty():
		_report_header.text = "RECEIVED REPORT / NONE"
		_report.text = "NO ACKNOWLEDGED STATUS REPORT"
	else:
		_report_header.text = "LAST REPORT / %s / AGE %d s" % [report.source, maxi(0, now - int(report.received_at))]
		_report.text = "%s\n\n%d B / ISSUED %s\nRECEIVED %s" % [report.text,report.bytes,_stamp(report.issued_at),_stamp(report.received_at)]
	if not _choice_key.is_empty() and not _preview_valid():
		cancel_preview()
	_update_controls()

func command_slots() -> Dictionary:
	var slots := {}
	if _snapshot.is_empty():
		return slots
	if not _choice_key.is_empty():
		var choices := _choices()
		for i in range(choices.size()):
			slots[i] = _command(_name(choices[i]),"pick",choices[i])
		if _candidate != _original:
			slots[3] = _command("APPLY","apply",_candidate)
		slots[7] = _command("CANCEL","cancel")
		return slots
	if not _snapshot.active:
		slots[0] = {"caption": "CH A" if _snapshot.channel != "A" else "CH B",
			"action": "channel", "value": "A" if _snapshot.channel != "A" else "B"}
		slots[1] = {"caption": "NET-01" if _snapshot.rack != "NET-01" else "NET-02",
			"action": "rack", "value": "NET-01" if _snapshot.rack != "NET-01" else "NET-02"}
	if not _snapshot.active and not _snapshot.rack.is_empty():
		slots[4] = _command("UNASSIGN","rack","")
	if _snapshot.can_connect:
		slots[2] = {"caption": "CONNECT", "action": "connect", "value": ""}
	elif _snapshot.active:
		slots[2] = {"caption": "DROP", "action": "disconnect", "value": ""}
	if _snapshot.can_query:
		slots[3] = {"caption": "QUERY", "action": "query", "value": ""}
	return slots

func show_result(result: Dictionary) -> void:
	_result.text = result.message
	_result.add_theme_color_override("font_color", Palettes.color(palette_id, "accent" if result.accepted else "warning"))
