extends VBoxContainer
## Pointer-first developer instrument. Controller owns capture and benchmark lifetime.
signal action_requested(action: String, value: Variant)
const Palettes = preload("res://ui/palettes.gd")
const CommandButton = preload("res://ui/command_button.gd")
const Report = preload("res://simulation/debug/profile_report.gd")
var _palette: String
var _case: String
var _seconds: int
var _instrumented: bool
var _solver_probe: bool
var _select_buttons: Array[Button] = []
var _capture_button: Button
var _run_button: Button
var _cancel_button: Button
var _export_button: Button
var _back_button: Button
var _status: Label
var _progress: ProgressBar
var _summary: TextEdit
var _last_summary := ""
var _feedback: Label

func _init(palette: String, case_id: String, seconds: int, instrumented: bool, solver_probe: bool = false) -> void:
	_palette = palette
	_case = case_id
	_seconds = seconds
	_instrumented = instrumented
	_solver_probe = solver_probe

func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 6)
	_label("SIMULATION PROFILER", 22, "text_bright")
	_label("LIVE CAPTURE: ARM / PLAY / RETURN TO CONFIG TO STOP.", 13, "accent")
	var capture := HBoxContainer.new()
	add_child(capture)
	_capture_button = _button(capture, "ARM / RESUME MAIN", "capture")
	_label("CONTROLLED BENCHMARK // ISOLATED STATION", 15, "text_bright")
	var cases := HBoxContainer.new()
	add_child(cases)
	for id in ["nominal", "active", "distress"]:
		_select_buttons.append(_button(cases, id.to_upper(), "case", id, id == _case))
	var durations := HBoxContainer.new()
	add_child(durations)
	for duration in [60, 600, 3600, 36000]:
		var caption: String = {60: "60 S", 600: "10 MIN", 3600: "1 H", 36000: "10 H"}[duration]
		_select_buttons.append(_button(durations, caption, "seconds", duration, duration == _seconds))
	var actions := HBoxContainer.new()
	add_child(actions)
	_select_buttons.append(_button(actions, "TIMINGS: ON" if _instrumented else "TIMINGS: OFF", "instrumented", not _instrumented, _instrumented))
	_select_buttons.append(_button(actions, "SOLVER PROBE: ON" if _solver_probe else "SOLVER PROBE: OFF", "solver_probe", not _solver_probe, _solver_probe))
	_run_button = _button(actions, "RUN", "run")
	_cancel_button = _button(actions, "CANCEL RUN", "cancel")
	_status = _label("READY // LIVE STATION PAUSED", 13, "accent")
	_progress = ProgressBar.new()
	_progress.show_percentage = true
	_progress.custom_minimum_size.y = 18
	add_child(_progress)
	_summary = TextEdit.new()
	_summary.editable = false
	_summary.wrap_mode = TextEdit.LINE_WRAPPING_NONE
	_summary.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_summary.custom_minimum_size.y = 48
	_summary.add_theme_font_size_override("font_size", 12)
	add_child(_summary)
	_feedback = _label("", 12, "muted")
	var exports := HBoxContainer.new()
	add_child(exports)
	_export_button = _button(exports, "EXPORT JSON / TXT", "export")
	_button(exports, "OPEN FOLDER", "folder")
	_back_button = _button(exports, "BACK / DEBUG", "back")

func _label(caption: String, font_size: int, role: String) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Palettes.color(_palette, role))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(label)
	return label

func _button(parent: Control, caption: String, action: String, value: Variant = null, selected: bool = false) -> Button:
	var button := CommandButton.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size.y = 29
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if selected:
		button.add_theme_stylebox_override("normal", Palettes.style(_palette, "active_bg", "accent"))
	button.set_command_binding([caption])
	button.command_pressed.connect(func() -> void: action_requested.emit(action, value))
	parent.add_child(button)
	return button

func update_view(running: bool, status: String, progress: float, result: Dictionary, feedback: String) -> void:
	_status.text = status if running else "READY // LIVE STATION PAUSED"
	_progress.value = progress
	_capture_button.disabled = running
	_run_button.disabled = running
	_cancel_button.disabled = not running
	_export_button.disabled = running or result.is_empty()
	_back_button.disabled = running
	for button in _select_buttons:
		button.disabled = running
	if not running:
		var next := "NO CAPTURE RECORDED" if result.is_empty() else Report.summary(result)
		if next != _last_summary:
			_last_summary = next
			_summary.text = next
	_feedback.text = feedback
