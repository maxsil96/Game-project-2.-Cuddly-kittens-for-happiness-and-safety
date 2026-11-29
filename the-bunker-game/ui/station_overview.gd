extends VBoxContainer
## Read-only station overview. Never advances or changes session state.
const StationState = preload("res://simulation/station_state.gd")
const Diagnostics = preload("res://simulation/electrical/electrical_diagnostics.gd")
const Palettes = preload("res://ui/palettes.gd")
const Diagram = preload("res://ui/station_link_diagram.gd")
const COMMS_INDEX := 1
const FAULT_BLINK_PERIOD := 1.0
const FAULT_BRIGHT_SECONDS := 0.5
const FAULT_DECAY_SECONDS := 0.22
const FAULT_RISE_SECONDS := 0.06
const FAULT_AFTERGLOW := 0.24
const CAPTIONS = ["ELECTRICAL POWER", "EXTERNAL COMMS", "HABITAT / ENVIRONMENT", "TECHNICAL SYSTEMS", "RESEARCH SYSTEMS", "STORAGE SYSTEMS"]

var _palette: String
var _clock: Label
var _fault_text: Label
var _summary: Label
var _diagram: Diagram
var _readings: Array[Label] = []
var _markers: Array[Label] = []
var _comms_fault_active := false
var _fault_phase := 0.0

func _init(palette_id: String = "amber") -> void:
	_palette = palette_id
	add_theme_constant_override("separation", 8)

func _ready() -> void:
	var header := HBoxContainer.new()
	add_child(header)
	var title_stack := VBoxContainer.new()
	title_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_stack.add_theme_constant_override("separation", 0)
	header.add_child(title_stack)
	title_stack.add_child(_label(StationState.STATION_NAME, 24, "text_bright"))
	title_stack.add_child(_label("01 / GENERAL STATUS", 12, "accent"))
	_clock = _label("", 16, "text_bright")
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_clock.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_clock)
	_rule(self, "border_bright")

	var workspace := HBoxContainer.new()
	workspace.add_theme_constant_override("separation", 10)
	workspace.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(workspace)
	var diagram_panel := _panel(workspace, 1.0)
	diagram_panel.add_child(_label("// INSTALLATION / LINK STATUS", 13, "accent"))
	_rule(diagram_panel, "border")
	_diagram = Diagram.new()
	_diagram.palette_id = _palette
	_diagram.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_diagram.custom_minimum_size = Vector2(0, 160)
	diagram_panel.add_child(_diagram)

	var register := _panel(workspace, 1.18)
	register.add_child(_label("// SYSTEM REGISTER", 13, "accent"))
	_rule(register, "border")
	var headings := HBoxContainer.new()
	register.add_child(headings)
	var system_title := _label("ID / SYSTEM", 11, "muted")
	system_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	headings.add_child(system_title)
	var state_title := _label("REPORTED STATE", 11, "muted")
	state_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	headings.add_child(state_title)
	for index in range(CAPTIONS.size()):
		var row := HBoxContainer.new()
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 6)
		register.add_child(row)
		var marker := _label("", 14, "muted")
		marker.custom_minimum_size.x = 13
		marker.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(marker)
		_markers.append(marker)
		var caption := _label("%02d  %s" % [index + 1, CAPTIONS[index]], 13, "text")
		caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(caption)
		var reading := _label("", 13, "text_bright")
		reading.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		reading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(reading)
		_readings.append(reading)
		_rule(register, "border")
	_summary = _label("", 12, "muted")
	register.add_child(_summary)

	var fault_panel := _panel(self, 1.0, false)
	fault_panel.add_child(_label("// EVENT / EXTERNAL COMMUNICATIONS", 12, "accent"))
	_fault_text = _label("", 15, "warning")
	_fault_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fault_panel.add_child(_fault_text)

	set_process(false)

func _panel(parent: Container, ratio: float, expand_vertical: bool = true) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = ratio
	if expand_vertical:
		panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", Palettes.style(_palette, "background", "border_bright"))
	parent.add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 4)
	panel.add_child(stack)
	return stack

func _rule(parent: Container, role: String) -> void:
	var rule := ColorRect.new()
	rule.color = Palettes.color(_palette, role)
	rule.custom_minimum_size.y = 1
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(rule)

func _label(value: String, font_size: int, role: String) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Palettes.color(_palette, role))
	return label

func refresh(state: StationState) -> void:
	var stamp := state.station_datetime()
	_clock.text = "%04d-%02d-%02d\n%02d:%02d:%02d  STATION TIME" % [
		stamp.year, stamp.month, stamp.day, stamp.hour, stamp.minute, stamp.second]
	var statuses: Array[int] = [state.power_status, state.external_comms_status, state.habitat_status,
		state.technical_status, state.research_status, state.storage_status]
	var fault_count := 0
	var unknown_count := 0
	var nominal_count := 0
	var degraded_count := 0
	var power := state.electrical_report()
	for index in range(statuses.size()):
		var reading := _readings[index]
		var marker := _markers[index]
		var role := "muted"
		if index == 0 and statuses[index] == StationState.Status.NOMINAL and (power.condition.severity > 0 or power.resilience.severity > 0):
			var severity: int = maxi(power.condition.severity, power.resilience.severity)
			reading.text = "DEGRADED / SERVED"
			marker.text = Diagnostics.glyph(severity)
			reading.add_theme_color_override("font_color", Palettes.color(_palette, "warning"))
			marker.add_theme_color_override("font_color", Palettes.color(_palette, "warning"))
			degraded_count += 1
			continue
		match statuses[index]:
			StationState.Status.NOMINAL:
				reading.text = "NOMINAL"
				marker.text = "+"
				role = "accent"
				nominal_count += 1
			StationState.Status.FAULT:
				reading.text = "FAULT DETECTED"
				marker.text = "!"
				role = "warning"
				fault_count += 1
			_:
				reading.text = "NO TELEMETRY"
				marker.text = "-"
				unknown_count += 1
		reading.add_theme_color_override("font_color", Palettes.color(_palette, role))
		marker.add_theme_color_override("font_color", Palettes.color(_palette, role))
	_summary.text = "%02d NOM / %02d DEG / %02d FAULT / %02d UNKNOWN" % [nominal_count, degraded_count, fault_count, unknown_count]
	_diagram.set_link_status(state.external_comms_status)
	_set_comms_fault_active(state.external_comms_status == StationState.Status.FAULT)
	if state.external_comms_status == StationState.Status.FAULT:
		var duration := state.comms_outage_seconds()
		var days := floori(float(duration) / 86400.0)
		var hours := floori(float(duration % 86400) / 3600.0)
		var minutes := floori(float(duration % 3600) / 60.0)
		_fault_text.text = "NORMAL LINK LOST  /  %02d D %02d H %02d M  /  CAUSE UNDETERMINED" % [days, hours, minutes]
		if state.hf_link.is_linked():
			_fault_text.text += "  /  RLY-01 LINK VERIFIED"
		_fault_text.add_theme_color_override("font_color", Palettes.color(_palette, "warning"))
	else:
		_fault_text.text = "EXTERNAL COMMUNICATIONS  /  " + _readings[1].text
		_fault_text.add_theme_color_override("font_color", Palettes.color(_palette, "text"))

# The overview owns one presentation phase for the route and register text.
# Simulation refreshes do not restart it; non-fault states require no processing.
func _set_comms_fault_active(active: bool) -> void:
	if active == _comms_fault_active:
		return
	_comms_fault_active = active
	_fault_phase = 0.0
	set_process(active)
	var reading := _readings[COMMS_INDEX]
	if active:
		reading.add_theme_color_override("font_outline_color", Color(Palettes.color(_palette, "warning"), 0.12))
		reading.add_theme_constant_override("outline_size", 2)
	else:
		reading.remove_theme_color_override("font_outline_color")
		reading.remove_theme_constant_override("outline_size")
	_apply_fault_intensity(1.0)

func _process(delta: float) -> void:
	if not _comms_fault_active:
		return
	_fault_phase = fmod(_fault_phase + delta, FAULT_BLINK_PERIOD)
	var intensity := 1.0
	if _fault_phase >= FAULT_BLINK_PERIOD - FAULT_RISE_SECONDS:
		var rise := (_fault_phase - (FAULT_BLINK_PERIOD - FAULT_RISE_SECONDS)) / FAULT_RISE_SECONDS
		intensity = lerpf(FAULT_AFTERGLOW, 1.0, smoothstep(0.0, 1.0, rise))
	elif _fault_phase >= FAULT_BRIGHT_SECONDS:
		var decay := clampf((_fault_phase - FAULT_BRIGHT_SECONDS) / FAULT_DECAY_SECONDS, 0.0, 1.0)
		intensity = lerpf(FAULT_AFTERGLOW, 1.0, (1.0 - decay) * (1.0 - decay))
	_apply_fault_intensity(intensity)

func _apply_fault_intensity(intensity: float) -> void:
	# Alpha preserves register layout and keeps the line, cross and text in phase.
	var reading := _readings[COMMS_INDEX]
	if not is_equal_approx(reading.self_modulate.a, intensity):
		reading.self_modulate = Color(1, 1, 1, intensity)
	_diagram.set_fault_intensity(intensity)
