extends VBoxContainer
## Read-only equipment register and POST instrument. Operations use the MFD controller.
signal selection_changed
const Palettes = preload("res://ui/palettes.gd")
const TYPES := {"rack": "PROCESSING RACK", "satellite": "SATELLITE TERMINAL", "hf": "HF TRANSCEIVER", "vhf": "VHF TRANSCEIVER"}

var palette_id: String
var selected_id := ""
var _devices: Array[Dictionary] = []
var _consumers: Dictionary = {}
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
var _result: Label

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
	left.size_flags_stretch_ratio = 0.85
	body.add_child(left)
	_register = VBoxContainer.new()
	_register.add_theme_constant_override("separation", 5)
	left.add_child(_register)
	_label(_register, "// INSTALLED EQUIPMENT", 13, "accent")
	var right := PanelContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.25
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
	_result = _label(self, "COMMAND CHANNEL READY", 13, "muted")
	_result.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

func refresh(devices: Array[Dictionary], electrical: Dictionary) -> void:
	_devices = devices
	_consumers.clear()
	for consumer in electrical.consumers:
		_consumers[consumer.id] = consumer
	if _device().is_empty() and not _devices.is_empty():
		selected_id = _devices[0].id
	_sync_rows()
	_update_detail()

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
	if state in ["FAULT", "DEGRADED", "UNPOWERED", "FAIL", "INTERRUPTED"]:
		return "warning"
	if state in ["READY", "INITIALIZING", "PASS", "RUNNING"]:
		return "accent"
	return "muted"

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
			button.add_theme_font_size_override("font_size", 15)
			button.pressed.connect(select_device.bind(unit.id))
			_register.add_child(button)
			_rows[unit.id] = button
		var row: Button = _rows[unit.id]
		var selected: bool = unit.id == selected_id
		var caption := "%s %-6s   %s" % [">" if selected else " ", unit.id, unit.operation_state]
		if row.text != caption:
			row.text = caption
			row.add_theme_color_override("font_color", Palettes.color(palette_id, _role(unit.operation_state)))
		if not _row_selected.has(unit.id) or _row_selected[unit.id] != selected:
			_row_selected[unit.id] = selected
			row.add_theme_stylebox_override("normal", Palettes.style(palette_id, "active_bg" if selected else "panel", "accent" if selected else "border"))
		if unit.operation_state == "READY":
			ready += 1
		elif unit.operation_state == "DEGRADED":
			degraded += 1
		if unit.power_state == "POWERED":
			powered += 1
		var supply: Dictionary = _consumers.get(unit.id, {})
		demand += float(supply.get("requested_kw", 0.0))
		delivered += float(supply.get("delivered_kw", 0.0))
	_summary.text = "READY %02d/%02d   DEGRADED %02d   POWERED %02d   SUPPLY %.2f / %.2f kW" % [ready, _devices.size(), degraded, powered, delivered, demand]

func _update_detail() -> void:
	var unit := _device()
	if unit.is_empty():
		return
	_detail_title.text = "%s / %s" % [unit.id, TYPES[unit.kind]]
	_status.text = "%s   //   %s" % [unit.operation_state, unit.power_state]
	_status.add_theme_color_override("font_color", Palettes.color(palette_id, _role(unit.operation_state)))
	var supply: Dictionary = _consumers.get(unit.id, {})
	_power.text = "FEED %s    %.2f / %.2f kW    RESTART %s" % [supply.get("feeder_id", "--"), unit.delivered_kw, supply.get("requested_kw", 0.0), "AUTO" if unit.auto_restart else "MANUAL"]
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
			line.add_theme_color_override("font_color", Palettes.color(palette_id, _role(test.result)))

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
	if selected_id == "HF-01":
		slots[6] = _command("HF LINK", "hf_link")
	return slots

func _command(caption: String, action: String) -> Dictionary:
	return {"caption": caption, "action": action, "target": selected_id}

func show_result(result: Dictionary) -> void:
	_result.text = result.message
	_result.add_theme_color_override("font_color", Palettes.color(palette_id, "accent" if result.accepted else "warning"))
