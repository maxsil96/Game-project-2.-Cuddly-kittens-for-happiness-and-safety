extends VBoxContainer
## Read-only station overview. Never advances or changes session state.
const StationState = preload("res://simulation/station_state.gd")
const Palettes = preload("res://ui/palettes.gd")

var _palette: String
var _clock: Label
var _fault_text: Label
var _readings: Array[Label] = []

func _init(palette_id: String = "amber") -> void:
	_palette = palette_id
	add_theme_constant_override("separation", 12)

func _ready() -> void:
	var header := HBoxContainer.new()
	add_child(header)
	var title_stack := VBoxContainer.new()
	title_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_stack.add_theme_constant_override("separation", 2)
	header.add_child(title_stack)
	title_stack.add_child(_label(StationState.STATION_NAME, 25, "text_bright"))
	title_stack.add_child(_label("STATION STATUS / GENERAL OVERVIEW", 13, "muted"))
	_clock = _label("", 20, "text_bright")
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_clock.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_clock)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(grid)
	for caption in ["ELECTRICAL POWER", "EXTERNAL COMMUNICATIONS", "HABITAT / ENVIRONMENT", "TECHNICAL SYSTEMS", "RESEARCH SYSTEMS", "STORAGE SYSTEMS"]:
		var panel := PanelContainer.new()
		panel.custom_minimum_size.y = 70
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		grid.add_child(panel)
		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation", 3)
		column.alignment = BoxContainer.ALIGNMENT_CENTER
		panel.add_child(column)
		column.add_child(_label(caption, 14, "text"))
		var reading := _label("", 22, "text_bright")
		column.add_child(reading)
		_readings.append(reading)

	var fault_panel := PanelContainer.new()
	add_child(fault_panel)
	_fault_text = _label("", 15, "warning")
	_fault_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fault_panel.add_child(_fault_text)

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
	var statuses: Array[int] = [
		state.power_status, state.external_comms_status, state.habitat_status,
		state.technical_status, state.research_status, state.storage_status]
	for index in range(statuses.size()):
		var reading := _readings[index]
		var role := "muted"
		match statuses[index]:
			StationState.Status.NOMINAL:
				reading.text = "NOMINAL"
				role = "accent"
			StationState.Status.FAULT:
				reading.text = "FAULT DETECTED"
				role = "warning"
			_:
				reading.text = "NO TELEMETRY"
		reading.add_theme_color_override("font_color", Palettes.color(_palette, role))
	if state.external_comms_status == StationState.Status.FAULT:
		var duration := state.comms_outage_seconds()
		var days := floori(float(duration) / 86400.0)
		var hours := floori(float(duration % 86400) / 3600.0)
		var minutes := floori(float(duration % 3600) / 60.0)
		_fault_text.text = "EXTERNAL LINK LOST  /  %02d D %02d H %02d M  /  CAUSE UNDETERMINED" % [days, hours, minutes]
		_fault_text.add_theme_color_override("font_color", Palettes.color(_palette, "warning"))
	else:
		_fault_text.text = "EXTERNAL COMMUNICATIONS  /  " + _readings[1].text
		_fault_text.add_theme_color_override("font_color", Palettes.color(_palette, "text"))
