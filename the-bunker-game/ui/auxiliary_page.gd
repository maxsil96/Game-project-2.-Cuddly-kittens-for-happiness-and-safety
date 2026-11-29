extends VBoxContainer
## Station buffer instrument. All energy, mode and routing live in the model.
signal slots_changed
signal command_requested(action: String, value: Variant)
const Palettes = preload("res://ui/palettes.gd")
const MODES := ["AUTO", "MANUAL", "STANDBY", "ISOLATED"]
const FEEDS := ["A", "B", "OFF"]
var palette_id: String
var _aux: Dictionary = {}
var _title: Label
var _energy: Label
var _bar: ProgressBar
var _flows: Label
var _mode_reading: Label
var _timeout: Label
var _result: Label
var _help: Label
var _modes: Dictionary = {}
var _feeds: Dictionary = {}
var _ports: Dictionary = {}
var _less: Button
var _more: Button

func _init(id: String) -> void:
	palette_id = id

func _ready() -> void:
	add_theme_constant_override("separation", 6)
	_title = _label(self, "AUXILIARY POWER / AUX-01", 24, "text_bright")
	add_child(HSeparator.new())
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	add_child(body)
	var left := _panel(body, 1.0)
	_label(left, "STATION BUFFER", 16, "accent")
	_energy = _label(left, "", 20, "text_bright")
	_bar = ProgressBar.new()
	_bar.max_value = 100.0
	_bar.show_percentage = false
	_bar.custom_minimum_size.y = 24
	_bar.add_theme_stylebox_override("background", Palettes.style(palette_id, "background", "border"))
	_bar.add_theme_stylebox_override("fill", Palettes.style(palette_id, "active_bg", "accent"))
	left.add_child(_bar)
	_mode_reading = _label(left, "", 14, "accent")
	_flows = _label(left, "", 14, "text_bright")
	_flows.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var right := _panel(body, 1.3)
	_label(right, "OPERATING MODE", 14, "accent")
	var modes := HBoxContainer.new()
	right.add_child(modes)
	for mode in MODES:
		_modes[mode] = _button(modes, mode, _request.bind("aux_mode", mode))
	_label(right, "INDEPENDENT INVERTER PORTS", 14, "accent")
	var ports := HBoxContainer.new()
	right.add_child(ports)
	for bus in ["A", "B"]:
		_ports[bus] = _button(ports, "", _toggle_port.bind(bus))
	_label(right, "AC CHARGING FEED", 14, "accent")
	var feeds := HBoxContainer.new()
	right.add_child(feeds)
	for feed in FEEDS:
		_feeds[feed] = _button(feeds, "BUS " + feed if feed != "OFF" else "OFF", _request.bind("aux_charge_feed", feed))
	_label(right, "AUTO DISCHARGE WINDOW", 14, "accent")
	var timing := HBoxContainer.new()
	right.add_child(timing)
	_less = _button(timing, "−", _adjust_timeout.bind(-1))
	_timeout = _label(timing, "", 16, "text_bright")
	_timeout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_timeout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_more = _button(timing, "+", _adjust_timeout.bind(1))
	_help = _label(right, "", 12, "muted")
	_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help.custom_minimum_size.y = 45
	_result = _label(self, "COMMAND READY", 13, "muted")

func _panel(parent: Control, ratio: float) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = ratio
	parent.add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 6)
	panel.add_child(content)
	return content

func _label(parent: Control, value: String, font_size: int, role: String) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Palettes.color(palette_id, role))
	parent.add_child(label)
	return label

func _button(parent: Control, value: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = value
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size.y = 32
	button.add_theme_font_size_override("font_size", 13)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button

func _request(action: String, value: Variant) -> void:
	command_requested.emit(action, value)

func _toggle_port(bus: String) -> void:
	_request("aux_output_a" if bus == "A" else "aux_output_b", not _aux.outputs[bus])

func _adjust_timeout(direction: int) -> void:
	_request("aux_auto_seconds", clampi(_aux.auto_seconds + direction, 1, 120))

func _selected(button: Button, active: bool) -> void:
	if button.has_meta("selected") and button.get_meta("selected") == active:
		return
	button.set_meta("selected", active)
	button.add_theme_stylebox_override("normal", Palettes.style(palette_id, "active_bg" if active else "panel", "accent" if active else "border"))

func refresh(snapshot: Dictionary) -> void:
	var next: Dictionary = snapshot.auxiliary
	if next == _aux:
		return
	_aux = next
	_energy.text = "%.2f / %.2f kWh" % [_aux.stored_kwh, _aux.capacity_kwh]
	_bar.value = _aux.soc * 100.0
	_mode_reading.text = "%s / %s" % [_aux.mode, _aux.status]
	_mode_reading.add_theme_color_override("font_color", Palettes.color(palette_id, "warning" if _aux.status in ["TIMEOUT", "EMPTY"] else "accent"))
	var total: float = _aux.output_kw.A + _aux.output_kw.B
	var endurance := "--"
	if total > 0.000001:
		var seconds := floori(_aux.stored_kwh * _aux.efficiency / total * 3600.0)
		endurance = "%d m %02d s" % [floori(float(seconds) / 60.0), seconds % 60]
	_flows.text = "OUTPUT A      %7.1f kW\nOUTPUT B      %7.1f kW\nTOTAL / MAX   %.1f / %.0f kW\nAC CHARGE     %7.1f kW\nNET STORED    %+7.1f kW\nNORMAL DEFICIT %6.1f kW\nENERGY TIME   %s\nAUTO LEFT     %d s" % [
		_aux.output_kw.A, _aux.output_kw.B, total, _aux.max_output_kw,
		_aux.charge_kw, _aux.storage_power_kw, _aux.normal_deficit_kw, endurance, _aux.remaining_seconds]
	for mode in MODES:
		_selected(_modes[mode], mode == _aux.mode)
	for bus in ["A", "B"]:
		_ports[bus].text = "BUS %s / %s" % [bus, "ENABLED" if _aux.outputs[bus] else "ISOLATED"]
		_selected(_ports[bus], _aux.outputs[bus])
		_ports[bus].disabled = _aux.mode == "ISOLATED"
	for feed in FEEDS:
		_selected(_feeds[feed], feed == _aux.charge_feed)
		_feeds[feed].disabled = _aux.mode == "ISOLATED"
	_timeout.text = "%d s" % _aux.auto_seconds
	_less.disabled = _aux.auto_seconds <= 1
	_more.disabled = _aux.auto_seconds >= 120
	match _aux.mode:
		"AUTO":
			_help.text = "Bridges deficits once per interruption. Normal supply must recover to rearm AUTO. Use MANUAL to override timeout."
		"MANUAL":
			_help.text = "Supplies deficits after normal sources until disabled or depleted."
		"STANDBY":
			_help.text = "Maintains charge from spare generation. Output inhibited."
		"ISOLATED":
			_help.text = "All input and output inhibited. Port and feed selections retained."
	slots_changed.emit()

func command_slots() -> Dictionary:
	var slots := {}
	if _aux.is_empty():
		return slots
	for i in range(MODES.size()):
		if MODES[i] != _aux.mode:
			slots[i] = {"caption": MODES[i]}
	if _aux.mode != "ISOLATED":
		slots[4] = {"caption": "A OFF" if _aux.outputs.A else "A ON"}
		slots[5] = {"caption": "B OFF" if _aux.outputs.B else "B ON"}
		slots[6] = {"caption": "CHG " + FEEDS[(FEEDS.find(_aux.charge_feed) + 1) % FEEDS.size()]}
	if _aux.auto_seconds > 1:
		slots[8] = {"caption": "LESS"}
	if _aux.auto_seconds < 120:
		slots[9] = {"caption": "MORE"}
	return slots

func execute_slot(slot: int) -> void:
	if not command_slots().has(slot):
		return
	match slot:
		0, 1, 2, 3:
			_request("aux_mode", MODES[slot])
		4, 5:
			_toggle_port("A" if slot == 4 else "B")
		6:
			_request("aux_charge_feed", FEEDS[(FEEDS.find(_aux.charge_feed) + 1) % FEEDS.size()])
		8, 9:
			_adjust_timeout(-1 if slot == 8 else 1)

func show_result(result: Dictionary) -> void:
	_result.text = result.message
	_result.add_theme_color_override("font_color", Palettes.color(palette_id, "accent" if result.accepted else "warning"))
