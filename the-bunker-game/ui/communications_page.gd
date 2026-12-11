extends VBoxContainer
## Equipment register and POST instrument, with direct validated command controls.
signal selection_changed
signal equipment_command_requested(command: Dictionary)
const EquipmentCommandButton = preload("res://ui/command_button.gd")
const Palettes = preload("res://ui/palettes.gd")
const TYPES := {"rack": "PROCESSING RACK", "satellite": "SATELLITE TERMINAL", "hf": "HF TRANSCEIVER", "vhf": "VHF TRANSCEIVER"}

var palette_id: String
var selected_id := ""
var _devices: Array[Dictionary] = []
var _consumers: Dictionary = {}
var _hf_snapshot: Dictionary = {}
var _vhf_snapshot: Dictionary = {}
var _sat_snapshot: Dictionary = {}
var _scenario_now := 0
var _rows: Dictionary = {}
var _row_selected: Dictionary = {}
var _register: VBoxContainer
var _summary: Label
var _detail_title: Label
var _status: Label
var _power: Label
var _sequence: Label
var _progress: ProgressBar
var _check_rows: Array[Label] = []
var _hf_detail: VBoxContainer
var _hf_heading: Label
var _hf_status: Label
var _hf_config: Label
var _hf_signal: Label
var _hf_activity: Label
var _hf_record: Label
var _sat_detail: VBoxContainer
var _sat_status: Label
var _sat_heat: Label
var _sat_pass: Label
var _result: Label
var _equipment_buttons: Dictionary = {}

func _init(palette: String, selection: String = "") -> void:
	palette_id = palette
	selected_id = selection

func _label(parent: Control, value: String, font_size: int, role: String) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Palettes.color(palette_id, role))
	parent.add_child(label)
	return label

func _ready() -> void:
	add_theme_constant_override("separation", 6)
	_summary = _label(self, "", 15, "text_bright")
	add_child(HSeparator.new())
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(body)
	var left := PanelContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.0
	body.add_child(left)
	_register = VBoxContainer.new()
	_register.add_theme_constant_override("separation", 5)
	left.add_child(_register)
	_label(_register, "// INSTALLED EQUIPMENT", 13, "accent")
	_label(_register, "  %-6s   %-12s  %s" % ["UNIT", "LOCAL STATE", "LINK"], 13, "muted")
	var right := PanelContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.3
	body.add_child(right)
	var detail := VBoxContainer.new()
	detail.add_theme_constant_override("separation", 5)
	right.add_child(detail)
	_detail_title = _label(detail, "", 20, "text_bright")
	_status = _label(detail, "", 15, "accent")
	_power = _label(detail, "", 13, "text")
	detail.add_child(HSeparator.new())
	_sequence = _label(detail, "", 13, "accent")
	_progress = ProgressBar.new()
	_progress.custom_minimum_size.y = 12
	_progress.show_percentage = false
	_progress.add_theme_stylebox_override("background", Palettes.style(palette_id, "panel_alt", "border"))
	_progress.add_theme_stylebox_override("fill", Palettes.style(palette_id, "active_bg", "accent"))
	detail.add_child(_progress)
	var checks := VBoxContainer.new()
	checks.add_theme_constant_override("separation", 3)
	detail.add_child(checks)
	for i in range(5):
		_check_rows.append(_label(checks, "", 14, "text"))
	_hf_detail = VBoxContainer.new()
	_hf_detail.add_theme_constant_override("separation", 3)
	detail.add_child(_hf_detail)
	_hf_detail.add_child(HSeparator.new())
	_hf_heading = _label(_hf_detail, "// HF LINK STATUS", 13, "accent")
	_hf_status = _label(_hf_detail, "", 13, "text_bright")
	_hf_config = _label(_hf_detail, "", 13, "text")
	_hf_signal = _label(_hf_detail, "", 13, "text")
	_hf_activity = _label(_hf_detail, "", 13, "text")
	_hf_record = _label(_hf_detail, "", 12, "muted")
	_hf_detail.hide()
	_sat_detail = VBoxContainer.new()
	_sat_detail.add_theme_constant_override("separation", 3)
	detail.add_child(_sat_detail)
	_sat_detail.add_child(HSeparator.new())
	_label(_sat_detail, "// SATELLITE CONTACT / HEATING", 13, "accent")
	_sat_status = _label(_sat_detail, "", 13, "text_bright")
	_sat_heat = _label(_sat_detail, "", 13, "text")
	_sat_pass = _label(_sat_detail, "", 13, "text")
	_sat_detail.hide()
	var operations := HBoxContainer.new()
	operations.add_theme_constant_override("separation", 4)
	detail.add_child(operations)
	for slot in [2, 3, 4, 5, 6]:
		var button := EquipmentCommandButton.new()
		button.focus_mode = Control.FOCUS_NONE
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 11)
		button.command_pressed.connect(_activate_equipment_command.bind(slot))
		operations.add_child(button)
		_equipment_buttons[slot] = button
	_result = _label(self, "COMMAND CHANNEL READY", 13, "muted")
	_result.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

func refresh(devices: Array[Dictionary], electrical: Dictionary, hf: Dictionary, scenario_now: int, satellite: Dictionary, vhf: Dictionary = {}) -> void:
	_vhf_snapshot = vhf
	_sat_snapshot = satellite.units
	_devices = devices
	_hf_snapshot = hf
	_scenario_now = scenario_now
	_consumers.clear()
	for consumer in electrical.consumers:
		_consumers[consumer.id] = consumer
	if _device().is_empty() and not _devices.is_empty() and _select_default_on_refresh():
		selected_id = _devices[0].id
	_sync_rows()
	_update_detail()

func _select_default_on_refresh() -> bool:
	return true

func _device() -> Dictionary:
	for unit in _devices:
		if unit.id == selected_id:
			return unit
	return {}

func select_device(id: String) -> void:
	if id == selected_id:
		return
	for unit in _devices:
		if unit.id == id:
			selected_id = id
			_sync_rows()
			_update_detail()
			selection_changed.emit()
			return

func cycle_selection(direction: int) -> void:
	for i in range(_devices.size()):
		if _devices[i].id == selected_id:
			select_device(_devices[posmod(i + direction, _devices.size())].id)
			return

func _role(state: String) -> String:
	if state in ["FAULT", "DEGRADED", "UNPOWERED", "FAIL", "INTERRUPTED", "LOST", "FAILED", "NO RX", "ICE LOCK", "DRIVE FAULT"]:
		return "warning"
	if state in ["READY", "INITIALIZING", "PASS", "RUNNING", "LINKED", "ACQUIRING", "LOCKED", "CARRIER", "REGISTERING"]:
		return "accent"
	return "muted"

# Only implemented link telemetry gets a status. Other devices are not
# assigned a fabricated disconnected/online indication.
func _radio_snapshot(id: String) -> Dictionary:
	if id == "HF-01":
		return _hf_snapshot
	return _vhf_snapshot if id == "VHF-01" else {}

func _is_radio(id: String) -> bool:
	return id == "HF-01" or (id == "VHF-01" and not _vhf_snapshot.is_empty())

func _radio_status(id: String) -> String:
	var radio := _radio_snapshot(id)
	if radio.is_empty():
		return "--"
	if radio.state == "IDLE" and (radio.channel.is_empty() or radio.rack.is_empty()):
		return "UNCONFIGURED"
	return radio.state

func _link_status() -> String:
	return _radio_status("HF-01")

func _register_caption(unit: Dictionary, link: String, selected: bool) -> String:
	return "%s %-6s   %-12s  %s" % [">" if selected else " ", unit.id, unit.operation_state, link]

func _sync_rows() -> void:
	var ready := 0
	var degraded := 0
	var powered := 0
	var demand := 0.0
	var delivered := 0.0
	for unit in _devices:
		if not _rows.has(unit.id):
			var button := Button.new()
			button.focus_mode = Control.FOCUS_NONE
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.custom_minimum_size.y = 43
			button.add_theme_font_size_override("font_size", 13)
			button.pressed.connect(select_device.bind(unit.id))
			_register.add_child(button)
			_rows[unit.id] = button
		var row: Button = _rows[unit.id]
		var selected: bool = unit.id == selected_id
		var link: String = _radio_status(unit.id) if _is_radio(unit.id) else "--"
		if _sat_snapshot.has(unit.id):
			var sat: Dictionary = _sat_snapshot[unit.id]
			link = sat.data.state if sat.data.state != "IDLE" else sat.contact
		var caption := _register_caption(unit, link, selected)
		if row.text != caption:
			row.text = caption
		var role := _role(unit.operation_state)
		if link in ["LOST", "FAILED", "LINKED", "ACQUIRING", "LOCKED", "CARRIER", "NO RX", "REGISTERING"]:
			role = _role(link)
		var ink := Palettes.color(palette_id, role)
		if not row.has_theme_color_override("font_color") or row.get_theme_color("font_color") != ink:
			row.add_theme_color_override("font_color", ink)
		if not _row_selected.has(unit.id) or _row_selected[unit.id] != selected:
			_row_selected[unit.id] = selected
			_apply_row_style(row, selected)
		if unit.operation_state == "READY":
			ready += 1
		elif unit.operation_state == "DEGRADED":
			degraded += 1
		if unit.power_state == "POWERED":
			powered += 1
		var supply: Dictionary = _consumers.get(unit.id, {})
		demand += float(supply.get("requested_kw", 0.0))
		delivered += float(supply.get("delivered_kw", 0.0))
	for sat in _sat_snapshot.values():
		demand += float(sat.heater_requested_kw)
		delivered += float(sat.heater_kw)
	var summary := _summary_caption(ready, degraded, powered, delivered, demand)
	if _summary.text != summary:
		_summary.text = summary

func _summary_caption(ready: int, degraded: int, powered: int, delivered: float, demand: float) -> String:
	return "READY %02d/%02d   DEGRADED %02d   POWERED %02d   SUPPLY %.2f / %.2f kW" % [ready, _devices.size(), degraded, powered, delivered, demand]

func _apply_row_style(row: Button, selected: bool) -> void:
	row.add_theme_stylebox_override("normal", Palettes.style(palette_id, "active_bg" if selected else "panel", "accent" if selected else "border"))

func _set_label_ink(label: Label, ink: Color) -> void:
	if not label.has_theme_color_override("font_color") or label.get_theme_color("font_color") != ink:
		label.add_theme_color_override("font_color", ink)

func _update_detail() -> void:
	_sync_equipment_commands()
	var unit := _device()
	if unit.is_empty():
		return
	_detail_title.text = "%s / %s" % [unit.id, TYPES[unit.kind]]
	_status.text = "%s   //   %s" % [unit.operation_state, unit.power_state]
	_set_label_ink(_status, Palettes.color(palette_id, _role(unit.operation_state)))
	var supply: Dictionary = _consumers.get(unit.id, {})
	_power.text = "FEED %s    %.2f / %.2f kW    RESTART %s" % [supply.get("feeder_id", "--"), unit.delivered_kw, supply.get("requested_kw", 0.0), "AUTO" if unit.auto_restart else "MANUAL"]
	if is_instance_valid(_sequence):
		_update_post_detail(unit)
	_update_hf_detail()
	_update_sat_detail()

func _update_post_detail(unit: Dictionary) -> void:
	var heading := "POST / NOT RUN"
	if unit.operation_state == "INITIALIZING":
		heading = "POST / IN PROGRESS"
	elif unit.tests_current:
		heading = "POST / " + ("PASS" if unit.operation_state == "READY" else "FAULT DETECTED")
	elif unit.sequence_elapsed > 0 or unit.tests[0].result == "INTERRUPTED":
		heading = "POST / LAST RECORD (STALE)"
	_sequence.text = "%s    %d / %d s" % [heading, unit.sequence_elapsed, unit.sequence_total]
	_progress.max_value = unit.sequence_total
	_progress.value = unit.sequence_elapsed
	for i in range(_check_rows.size()):
		var line := _check_rows[i]
		line.visible = i < unit.tests.size()
		if line.visible:
			var test: Dictionary = unit.tests[i]
			line.text = "%02d  %-25s %s" % [i + 1, test.label, test.result]
			_set_label_ink(line, Palettes.color(palette_id, _role(test.result)))

func _update_hf_detail() -> void:
	var hf := _radio_snapshot(selected_id)
	_hf_detail.visible = not hf.is_empty()
	if not _hf_detail.visible:
		return
	# The compact COMMS overview shares these readings but has no heading row.
	if is_instance_valid(_hf_heading):
		_hf_heading.text = "// %s LINK STATUS" % selected_id.get_slice("-",0)
	var status := _radio_status(selected_id)
	_hf_status.text = "%s / %s" % [hf.relay_id, status]
	_set_label_ink(_hf_status, Palettes.color(palette_id, _role(status)))
	var channel: String = "CH-" + hf.channel if not hf.channel.is_empty() else "--"
	var rack: String = hf.rack if not hf.rack.is_empty() else "--"
	_hf_config.text = "PRESET %s   NET %s / %s" % [channel, rack, ("READY" if hf.rack_free else "RESERVED") if hf.rack_ready else "NOT READY"]
	var obs: Dictionary = hf.measurement
	if obs.is_empty():
		_hf_signal.text = "RX: NO TELEMETRY"
	elif obs.carrier:
		_hf_signal.text = "RX %.1f dBm   SNR %.1f dB   CARRIER" % [obs.signal_dbm, obs.snr_db]
	else:
		_hf_signal.text = "RX: NO CARRIER   NOISE %.1f dBm" % obs.noise_dbm
	if hf.state == "ACQUIRING":
		_hf_activity.text = "ACQUIRE %d/%d s   VERIFY %d/%d s" % [hf.acquire_elapsed, hf.acquire_timeout, hf.handshake_seconds, hf.handshake_required]
	elif hf.state == "LINKED":
		_hf_activity.text = "DATA: %s" % hf.transfer
		if hf.transfer == "TX REQUEST":
			_hf_activity.text += "  %d/%d B" % [hf.sent_bytes, hf.request_bytes]
		elif hf.transfer == "RX RESPONSE":
			_hf_activity.text += "  %d/%d B" % [hf.received_bytes, hf.response_bytes]
	else:
		_hf_activity.text = hf.reason
	var verified: String = "--" if hf.last_verified_at < 0 else "%d s ago" % maxi(0, _scenario_now - int(hf.last_verified_at))
	var report: Dictionary = hf.last_report
	var report_age: String = "NONE" if report.is_empty() else "%d s ago" % maxi(0, _scenario_now - int(report.received_at))
	_hf_record.text = "VERIFIED %s   REPORT %s%s" % [verified, (str(report.source) + " / ") if not report.is_empty() else "", report_age]

func _update_sat_detail() -> void:
	_sat_detail.visible = _sat_snapshot.has(selected_id)
	if not _sat_detail.visible:
		return
	var sat: Dictionary = _sat_snapshot[selected_id]
	_sat_status.text = "%s / %s / %s" % [sat.target if not sat.target.is_empty() else "--", sat.contact, sat.motion]
	_sat_status.text += " / DATA " + str(sat.data.state)
	_set_label_ink(_sat_status, Palettes.color(palette_id, _role(sat.motion) if sat.motion in ["ICE LOCK", "DRIVE FAULT"] else _role(sat.contact)))
	var ice: String = "--" if sat.ice == null else "%.1f%%" % (float(sat.ice) * 100.0)
	_sat_heat.text = "%s %s %.2f/%.2f kW   ICE %s" % [sat.heater_id, sat.heater_mode, sat.heater_kw, sat.heater_requested_kw, ice]
	var prediction: Dictionary = sat.prediction
	var obs: Dictionary = sat.measurement
	if not obs.is_empty() and obs.carrier:
		_sat_pass.text = "RX %.1f dBm / SNR %.1f dB / %s" % [obs.signal_dbm, obs.snr_db, sat.data.transfer if sat.data.active else "RX ONLY"]
	elif prediction.is_empty():
		_sat_pass.text = "NO TARGET SELECTED"
	elif prediction.visible:
		_sat_pass.text = "PREDICTED LOS IN %d s / NO LOCK" % prediction.seconds_remaining
	else:
		_sat_pass.text = "PREDICTED AOS IN %d s" % prediction.seconds_to_start

func _sync_equipment_commands() -> void:
	var commands := command_slots()
	for slot in _equipment_buttons:
		var button = _equipment_buttons[slot]
		var command: Dictionary = commands.get(slot, {})
		button.set_command_binding([] if command.is_empty() else [command])
		button.disabled = command.is_empty()
		button.text = command.get("caption", ["START", "STOP", "POST", "RESTART", "CONTROL"][slot - 2])

func _activate_equipment_command(slot: int) -> void:
	var command: Dictionary = command_slots().get(slot, {})
	if not command.is_empty() and _equipment_buttons.has(slot):
		equipment_command_requested.emit(command)

func command_slots() -> Dictionary:
	var unit := _device()
	var slots := {}
	if unit.is_empty():
		return slots
	slots[0] = {"caption": "PREV", "action": "prev"}
	slots[1] = {"caption": "NEXT", "action": "next"}
	if not unit.run_requested:
		slots[2] = _command("START", "start")
	if unit.power_requested:
		slots[3] = _command("STOP", "stop")
	if unit.power_state == "POWERED" and unit.operation_state in ["READY", "DEGRADED", "FAULT"]:
		slots[4] = _command("POST", "post")
	slots[5] = _command("MANUAL" if unit.auto_restart else "AUTO", "restart_manual" if unit.auto_restart else "restart_auto")
	if _is_radio(selected_id):
		slots[6] = _command("HF LINK" if selected_id == "HF-01" else "VHF CTRL", "hf_link" if selected_id == "HF-01" else "vhf_link")
	elif _sat_snapshot.has(selected_id):
		slots[6] = _command("SAT CTRL", "satellite")
	slots[8] = _command("NETWORK", "network")
	return slots

func _command(caption: String, action: String) -> Dictionary:
	return {"caption": caption, "action": action, "target": selected_id}

func show_result(result: Dictionary) -> void:
	_result.text = result.message
	_set_label_ink(_result, Palettes.color(palette_id, "accent" if result.accepted else "warning"))
