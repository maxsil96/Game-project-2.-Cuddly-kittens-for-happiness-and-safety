extends VBoxContainer
## HF instrument. Displays detached observations and emits no simulation changes.
const Palettes = preload("res://ui/palettes.gd")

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
		var scale_factor := minf(size.x / 900.0, size.y / 90.0)
		var origin := (size - Vector2(900, 90) * scale_factor) * 0.5
		draw_set_transform(origin, 0.0, Vector2.ONE * scale_factor)
		var bright := Colors.color(palette_id, "text_bright")
		var muted := Colors.color(palette_id, "muted")
		var accent := Colors.color(palette_id, "accent")
		var border := Colors.color(palette_id, "border")
		var warning := Colors.color(palette_id, "warning")
		var font := get_theme_default_font()
		var rack_name: String = snapshot.rack if not snapshot.rack.is_empty() else "UNASSIGNED"
		var names := [rack_name, "HF-01", snapshot.relay_id]
		var subtitles := [("READY" if snapshot.rack_free else "RESERVED") if snapshot.rack_ready else "NOT READY",
			"READY" if snapshot.hf_ready else "NOT READY", "DIRECTORY ENTRY"]
		var boxes := [Rect2(10, 21, 205, 57), Rect2(348, 21, 205, 57), Rect2(685, 21, 205, 57)]
		for i in range(boxes.size()):
			var rect: Rect2 = boxes[i]
			var line_color := accent if (i == 0 and snapshot.rack_ready) or (i == 1 and snapshot.hf_ready) or (i == 2 and snapshot.state == "LINKED") else border
			draw_rect(rect, Colors.color(palette_id, "panel"))
			draw_rect(rect, line_color, false, 1.5)
			draw_string(font, rect.position + Vector2(0, 22), names[i], HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 18, bright)
			draw_string(font, rect.position + Vector2(0, 42), subtitles[i], HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 12, muted)
		var local_ready: bool = snapshot.rack_ready and snapshot.rack_free and snapshot.hf_ready
		draw_line(Vector2(215, 49), Vector2(348, 49), accent if local_ready else border, 2.0)
		var carrier: bool = snapshot.measurement.get("carrier", false)
		var path_color := accent if snapshot.state == "LINKED" or carrier else muted
		if snapshot.state == "LINKED":
			draw_line(Vector2(553, 49), Vector2(685, 49), path_color, 2.0)
			draw_polyline(PackedVector2Array([Vector2(672, 44), Vector2(682, 49), Vector2(672, 54)]), path_color, 1.5)
			draw_polyline(PackedVector2Array([Vector2(566, 44), Vector2(556, 49), Vector2(566, 54)]), path_color, 1.5)
		else:
			for x in range(555, 683, 12):
				draw_line(Vector2(x, 49), Vector2(mini(x + 6, 683), 49), path_color, 1.5)
		var caption := "2-WAY VERIFIED" if snapshot.state == "LINKED" else ("CARRIER" if carrier else "UNVERIFIED")
		draw_string(font, Vector2(553, 36), caption, HORIZONTAL_ALIGNMENT_CENTER, 132, 10, path_color if snapshot.state != "LOST" else warning)
		draw_string(font, Vector2(215, 36), "LOCAL PATH", HORIZONTAL_ALIGNMENT_CENTER, 133, 10, muted)
		draw_set_transform(Vector2.ZERO)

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
	stack.add_theme_constant_override("separation", 5)
	panel.add_child(stack)
	return stack

func _ready() -> void:
	add_theme_constant_override("separation", 6)
	_headline = _label(self, "", 16, "text_bright")
	_path = LinkPath.new()
	_path.palette_id = palette_id
	_path.custom_minimum_size.y = 90
	add_child(_path)
	add_child(HSeparator.new())
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	add_child(body)
	var left := _panel(body, 0.95)
	_label(left, "// LINK CONFIGURATION", 13, "accent")
	_config = _label(left, "", 14, "text_bright")
	left.add_child(HSeparator.new())
	_label(left, "// RECEIVER OBSERVATION", 13, "accent")
	_signal = _label(left, "", 14, "text")
	_acquisition = _label(left, "", 13, "muted")
	_acquisition.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var right := _panel(body, 1.15)
	_label(right, "// DATA EXCHANGE / STATUS QUERY", 13, "accent")
	_transfer = _label(right, "", 13, "text_bright")
	_transfer_progress = ProgressBar.new()
	_transfer_progress.custom_minimum_size.y = 12
	_transfer_progress.show_percentage = false
	_transfer_progress.add_theme_stylebox_override("background", Palettes.style(palette_id, "panel_alt", "border"))
	_transfer_progress.add_theme_stylebox_override("fill", Palettes.style(palette_id, "active_bg", "accent"))
	right.add_child(_transfer_progress)
	right.add_child(HSeparator.new())
	_report_header = _label(right, "", 13, "accent")
	_report = _label(right, "", 14, "text")
	_report.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result = _label(self, "COMMAND CHANNEL READY", 13, "muted")
	_result.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

func _stamp(seconds: int) -> String:
	if seconds < 0:
		return "--"
	return "T+%03d:%02d:%02d" % [floori(float(seconds) / 3600.0), floori(float(seconds % 3600) / 60.0), seconds % 60]

func refresh(snapshot: Dictionary, now: int) -> void:
	_snapshot = snapshot
	_path.refresh(snapshot)
	_headline.text = "HF-01 / %s     %s" % [snapshot.state, snapshot.reason]
	_headline.add_theme_color_override("font_color", Palettes.color(palette_id, "warning" if snapshot.state in ["FAILED", "LOST"] else "text_bright"))
	var channel: String = snapshot.channel if not snapshot.channel.is_empty() else "--"
	var rack: String = snapshot.rack if not snapshot.rack.is_empty() else "--"
	_config.text = "DIRECTORY  %s / CH-%s\nPRESET     %s\nPROCESSOR  %s\nHF / NET   %s / %s" % [
		snapshot.relay_id, snapshot.directory_channel, channel, rack,
		"READY" if snapshot.hf_ready else "NOT READY", ("READY" if snapshot.rack_free else "RESERVED") if snapshot.rack_ready else "NOT READY"]
	var obs: Dictionary = snapshot.measurement
	if obs.is_empty():
		_signal.text = "CARRIER    --\nSIGNAL     -- dBm\nNOISE      -- dBm\nSNR        -- dB"
	else:
		_signal.text = "CARRIER    %s\nSIGNAL     %s dBm\nNOISE      %.1f dBm\nSNR        %s dB" % [
			"DETECTED" if obs.carrier else "NOT DETECTED",
			"%.1f" % obs.signal_dbm if obs.carrier else "--", obs.noise_dbm,
			"%.1f" % obs.snr_db if obs.carrier else "--"]
	if snapshot.state == "ACQUIRING":
		_acquisition.text = "ACQUIRE %d/%d s / VERIFY %d/%d s" % [snapshot.acquire_elapsed,
			snapshot.acquire_timeout, snapshot.handshake_seconds, snapshot.handshake_required]
	else:
		_acquisition.text = "LAST VERIFIED  %s" % _stamp(snapshot.last_verified_at)
	var rx_total: String = str(snapshot.response_bytes) if snapshot.response_bytes > 0 else "--"
	_transfer.text = "%s / REQ %06d\nTX %d/%d B    RX %d/%s B" % [snapshot.transfer, snapshot.request_id,
		snapshot.sent_bytes, snapshot.request_bytes, snapshot.received_bytes, rx_total]
	# Response length is unknown before the reply arrives; display progress
	# for the current transfer phase rather than implying total completion.
	if snapshot.response_bytes > 0:
		_transfer_progress.max_value = snapshot.response_bytes
		_transfer_progress.value = snapshot.received_bytes
	elif snapshot.transfer == "WAIT REPLY":
		_transfer_progress.max_value = 1
		_transfer_progress.value = 0
	else:
		_transfer_progress.max_value = maxi(1, snapshot.request_bytes)
		_transfer_progress.value = snapshot.sent_bytes
	var report: Dictionary = snapshot.last_report
	if report.is_empty():
		_report_header.text = "RECEIVED REPORT / NONE"
		_report.text = "NO ACKNOWLEDGED STATUS REPORT"
	else:
		_report_header.text = "LAST REPORT / %s / AGE %d s" % [report.source, maxi(0, now - int(report.received_at))]
		_report.text = "%s\n\nISSUED    %s\nRECEIVED  %s" % [report.text, _stamp(report.issued_at), _stamp(report.received_at)]

func command_slots() -> Dictionary:
	var slots := {}
	if _snapshot.is_empty():
		return slots
	if not _snapshot.active:
		slots[0] = {"caption": "CH A" if _snapshot.channel != "A" else "CH B",
			"action": "channel", "value": "A" if _snapshot.channel != "A" else "B"}
		slots[1] = {"caption": "NET-01" if _snapshot.rack != "NET-01" else "NET-02",
			"action": "rack", "value": "NET-01" if _snapshot.rack != "NET-01" else "NET-02"}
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
