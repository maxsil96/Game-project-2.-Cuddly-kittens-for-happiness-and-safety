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
const FAULT_ROUTE_PHASE_LEAD := 0.30
const FAULT_LABEL_PHASE_LEAD := 0.15
const CAPTIONS = ["ELECTRICAL POWER", "EXTERNAL COMMS", "HABITAT / ENVIRONMENT", "TECHNICAL SYSTEMS", "RESEARCH SYSTEMS", "STORAGE SYSTEMS"]

var _palette: String
var _clock: Label
var _workspace: HBoxContainer
var _register: VBoxContainer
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
	var title := _label(StationState.STATION_NAME, 24, "text_bright")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(title)
	_clock = _label("", 16, "text_bright")
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_clock.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_clock)
	_rule(self, "border_bright")

	_workspace = HBoxContainer.new()
	_workspace.add_theme_constant_override("separation", 10)
	_workspace.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_workspace)
	var diagram_panel := _panel(_workspace, 2.0)
	diagram_panel.add_child(_label("// INSTALLATION / LINK STATUS", 13, "accent"))
	_rule(diagram_panel, "border")
	_diagram = Diagram.new()
	_diagram.palette_id = _palette
	_diagram.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_diagram.custom_minimum_size = Vector2(0, 160)
	diagram_panel.add_child(_diagram)

	_register = _panel(_workspace, 1.0)
	_register.add_child(_label("// SYSTEM REGISTER", 13, "accent"))
	_rule(_register, "border")
	for index in range(CAPTIONS.size()):
		# Use vertical space rather than reduce type size or truncate states.
		var row := VBoxContainer.new()
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 1)
		_register.add_child(row)
		var caption := _label("%02d  %s" % [index + 1, CAPTIONS[index]], 13, "text")
		row.add_child(caption)
		var status := HBoxContainer.new()
		status.alignment = BoxContainer.ALIGNMENT_END
		status.add_theme_constant_override("separation", 6)
		row.add_child(status)
		var marker := _label("", 14, "muted")
		marker.custom_minimum_size.x = 13
		marker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		marker.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		status.add_child(marker)
		_markers.append(marker)
		var reading := _label("", 13, "text_bright")
		reading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		status.add_child(reading)
		_readings.append(reading)
		_rule(_register, "border")
	_summary = _label("", 12, "muted")
	_register.add_child(_summary)

	set_process(false)

func _panel(parent: Container, ratio: float) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = ratio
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
	_clock.text = "%04d-%02d-%02d  %02d:%02d:%02d  STATION TIME" % [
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
	_diagram.set_fault_details(state.comms_outage_seconds() if _comms_fault_active else -1,
		_comms_fault_active and state.hf_link.is_linked())

# One presentation clock with fixed phase offsets for the three fault indicators.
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
	_apply_fault_intensity(1.0, 1.0, 1.0)

func _process(delta: float) -> void:
	if not _comms_fault_active:
		return
	_fault_phase = fmod(_fault_phase + delta, FAULT_BLINK_PERIOD)
	_apply_fault_intensity(_fault_wave(_fault_phase),
		_fault_wave(_fault_phase + FAULT_ROUTE_PHASE_LEAD),
		_fault_wave(_fault_phase + FAULT_LABEL_PHASE_LEAD))

func _fault_wave(phase: float) -> float:
	phase = fposmod(phase, FAULT_BLINK_PERIOD)
	var intensity := 1.0
	if phase >= FAULT_BLINK_PERIOD - FAULT_RISE_SECONDS:
		var rise := (phase - (FAULT_BLINK_PERIOD - FAULT_RISE_SECONDS)) / FAULT_RISE_SECONDS
		intensity = lerpf(FAULT_AFTERGLOW, 1.0, smoothstep(0.0, 1.0, rise))
	elif phase >= FAULT_BRIGHT_SECONDS:
		var decay := clampf((phase - FAULT_BRIGHT_SECONDS) / FAULT_DECAY_SECONDS, 0.0, 1.0)
		intensity = lerpf(FAULT_AFTERGLOW, 1.0, (1.0 - decay) * (1.0 - decay))
	return intensity

func _apply_fault_intensity(register_intensity: float, route_intensity: float, label_intensity: float) -> void:
	# Preserve layout; fixed phase offsets avoid drift and simultaneous fading.
	var reading := _readings[COMMS_INDEX]
	if not is_equal_approx(reading.self_modulate.a, register_intensity):
		reading.self_modulate = Color(1, 1, 1, register_intensity)
	_diagram.set_fault_intensity(route_intensity, label_intensity)
