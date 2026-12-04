extends VBoxContainer
## Station-known orbital catalogue, independent of receiver readiness.
signal selection_changed
signal assignment_requested(terminal: String, target: String)
signal overview_requested
signal control_requested(terminal: String)
signal data_requested(terminal: String)
const Palettes = preload("res://ui/palettes.gd")
const CommandButton = preload("res://ui/command_button.gd")
const PAGE_SIZE := 12

class Forecast extends Control:
	const Colors = preload("res://ui/palettes.gd")
	var palette := "amber"
	var now := 0
	var windows: Array = []
	func _draw() -> void:
		var ink := Colors.color(palette, "accent")
		var border := Colors.color(palette, "border")
		var muted := Colors.color(palette, "muted")
		var width := maxf(1.0, size.x - 12.0)
		draw_rect(Rect2(6, 9, width, 19), border, false)
		for i in range(7):
			var x := 6.0 + width * float(i) / 6.0
			draw_line(Vector2(x, 8), Vector2(x, 31), border)
			draw_string(get_theme_default_font(), Vector2(clampf(x - 8.0, 0.0, maxf(0.0, size.x - 25.0)), 43), "%dh" % (i * 2), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, muted)
		for window in windows:
			var x := 6.0 + width * float(int(window.start) - now) / 43200.0
			var length := width * float(int(window.end) - int(window.start)) / 43200.0
			draw_rect(Rect2(x, 12, maxf(1.0, length), 13), ink)

var selected_id := ""
var terminal_id := "SAT-01"
var _page := 0
var _palette: String
var _ids: Array[String] = []
var _predictions: Dictionary = {}
var _units: Dictionary = {}
var _pair: Dictionary = {}
var _long_range := false
var _revision := 0
var _now := 0
var _record_provider: Callable
var _rows: Array[CommandButton] = []
var _page_label: Label
var _title: Label
var _detail: Label
var _contact: Label
var _forecast: Forecast
var _result: Label
var _assignments: Dictionary = {}
var _nav_buttons: Dictionary = {}
var _prev: CommandButton
var _next: CommandButton

func _init(palette: String, initial: String, terminal: String = "SAT-01") -> void:
	_palette = palette
	selected_id = initial
	terminal_id = terminal if terminal in ["SAT-01", "SAT-02"] else "SAT-01"

func _label(parent: Control, caption: String, font_size: int, role: String = "text") -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Palettes.color(_palette, role))
	parent.add_child(label)
	return label

func _button(parent: Control, caption: String) -> CommandButton:
	var button := CommandButton.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.clip_text = true
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 12)
	parent.add_child(button)
	for role in ["normal", "hover", "pressed", "disabled"]:
		var style := button.get_theme_stylebox(role).duplicate() as StyleBox
		style.content_margin_top = 2
		style.content_margin_bottom = 2
		button.add_theme_stylebox_override(role, style)
	return button

func _panel(parent: Control, ratio: float) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = ratio
	parent.add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 3)
	panel.add_child(stack)
	return stack

func _request_control() -> void:
	control_requested.emit(terminal_id)

func _request_data() -> void:
	data_requested.emit(terminal_id)

func _select_terminal(terminal: String) -> void:
	if terminal not in ["SAT-01", "SAT-02"] or terminal == terminal_id:
		return
	terminal_id = terminal
	_update_navigation()
	_update()
	selection_changed.emit()

func _update_navigation() -> void:
	for id in ["SAT-01", "SAT-02"]:
		var button: CommandButton = _nav_buttons[id]
		button.disabled = id == terminal_id
		button.set_command_binding([] if button.disabled else ["terminal", id])
	_nav_buttons["satellite"].set_command_binding(["control", terminal_id])
	_nav_buttons["satellite_data"].set_command_binding(["data", terminal_id])

func _ready() -> void:
	add_theme_constant_override("separation", 4)
	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation", 4)
	add_child(nav)
	for item in [["COMMS", "communications"], ["SAT CTRL", "satellite"], ["SAT DATA", "satellite_data"], ["CATALOGUE", "catalogue"]]:
		var button := _button(nav, item[0])
		button.disabled = item[1] == "catalogue"
		button.add_theme_stylebox_override("disabled", Palettes.style(_palette, "active_bg", "accent"))
		button.add_theme_color_override("font_disabled_color", Palettes.color(_palette, "text_bright"))
		_nav_buttons[item[1]] = button
	_nav_buttons["communications"].set_command_binding(["comms"])
	_nav_buttons["communications"].command_pressed.connect(func() -> void: overview_requested.emit())
	_nav_buttons["satellite"].command_pressed.connect(_request_control)
	_nav_buttons["satellite_data"].command_pressed.connect(_request_data)
	nav.add_child(VSeparator.new())
	for terminal in ["SAT-01", "SAT-02"]:
		var button := _button(nav, terminal)
		button.clip_text = false
		button.size_flags_horizontal = Control.SIZE_FILL
		button.add_theme_stylebox_override("disabled", Palettes.style(_palette, "active_bg", "accent"))
		button.add_theme_color_override("font_disabled_color", Palettes.color(_palette, "text_bright"))
		button.command_pressed.connect(_select_terminal.bind(terminal))
		_nav_buttons[terminal] = button
	_update_navigation()
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(body)
	var left := _panel(body, 1.0)
	_label(left, "// KNOWN ORBITAL OBJECTS", 14, "accent")
	_label(left, "DESIGNATION    PREDICTED CONTACT", 11, "muted")
	for i in range(PAGE_SIZE):
		var row := _button(left, "")
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.custom_minimum_size.y = 23
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row.command_pressed.connect(_select_row.bind(i))
		_rows.append(row)
	var pager := HBoxContainer.new()
	left.add_child(pager)
	_prev = _button(pager, "PREV")
	_prev.command_pressed.connect(change_page.bind(-1))
	_page_label = _label(pager, "--", 11, "muted")
	_next = _button(pager, "NEXT")
	_next.command_pressed.connect(change_page.bind(1))
	var right := _panel(body, 1.25)
	_title = _label(right, "// OBJECT RECORD", 15, "accent")
	_detail = _label(right, "", 12)
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(HSeparator.new())
	_contact = _label(right, "", 12, "text_bright")
	_label(right, "// LOCAL PREDICTION / NEXT 12 H", 11, "muted")
	_forecast = Forecast.new()
	_forecast.palette = _palette
	_forecast.custom_minimum_size.y = 48
	right.add_child(_forecast)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(spacer)
	var actions := HBoxContainer.new()
	right.add_child(actions)
	for terminal in ["SAT-01", "SAT-02"]:
		var button := _button(actions, "ASSIGN " + terminal)
		button.command_pressed.connect(assign.bind(terminal))
		_assignments[terminal] = button
	_result = _label(self, "KNOWN DIRECTORY / PREDICTIONS, NOT RF OBSERVATIONS", 12, "muted")
	_result.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

func refresh(snapshot: Dictionary, revision: int, now: int, provider: Callable) -> void:
	_now = now
	_revision = revision
	_record_provider = provider
	_units = snapshot.units
	_pair = snapshot.get("long_range", {})
	_long_range = _pair.get("mode", "STANDARD") == "LONG RANGE"
	var previous := _ids.duplicate()
	_ids.clear()
	_predictions.clear()
	for contact in snapshot.predictions:
		_ids.append(String(contact.id))
		_predictions[contact.id] = contact
	_ids.sort()
	if selected_id not in _ids:
		selected_id = _ids[0] if not _ids.is_empty() else ""
	if previous != _ids:
		_page = floori(float(maxi(0, _ids.find(selected_id))) / PAGE_SIZE)
	_update()

func _duration(seconds: int) -> String:
	return "%02d:%02d" % [floori(float(seconds) / 60.0), seconds % 60]

func _page_count() -> int:
	return maxi(1, ceili(float(_ids.size()) / PAGE_SIZE))

func _select_row(index: int) -> void:
	var absolute := _page * PAGE_SIZE + index
	if absolute < _ids.size():
		select_id(_ids[absolute])

func select_id(id: String) -> void:
	if id not in _ids:
		return
	selected_id = id
	_page = floori(float(_ids.find(id)) / PAGE_SIZE)
	_update()
	selection_changed.emit()

func move_selection(direction: int) -> void:
	if not _ids.is_empty():
		select_id(_ids[clampi(_ids.find(selected_id) + direction, 0, _ids.size() - 1)])

func change_page(direction: int) -> void:
	var next := clampi(_page + direction, 0, _page_count() - 1)
	if next == _page:
		return
	_page = next
	select_id(_ids[_page * PAGE_SIZE])

func assignment_binding(terminal: String) -> Array:
	var unit: Dictionary = _units.get(terminal, {})
	var shared: bool = _long_range
	var session: Dictionary = _pair.get("data", {}) if shared else unit.get("data", {})
	if selected_id.is_empty() or bool(_predictions.get(selected_id, {}).get("long_range", false)) != shared or unit.is_empty() or (shared and terminal != terminal_id) or unit.track_requested or session.get("active", false) or unit.target == selected_id:
		return []
	return [selected_id, terminal, unit.target, _revision, shared]

func assign(terminal: String) -> void:
	if not assignment_binding(terminal).is_empty():
		assignment_requested.emit(terminal, selected_id)

func show_result(result: Dictionary) -> void:
	_result.text = result.message
	_result.add_theme_color_override("font_color", Palettes.color(_palette, "accent" if result.accepted else "warning"))

# Immutable variants are bounded by authored roles and margins.
var _register_styles: Dictionary = {}

func _register_style(fill: String, border: String, vertical: bool = false, horizontal: bool = false) -> StyleBoxFlat:
	var key := [_palette, fill, border, vertical, horizontal]
	if not _register_styles.has(key):
		var style := Palettes.style(_palette, fill, border)
		if vertical:
			style.content_margin_top = 2
			style.content_margin_bottom = 2
		if horizontal:
			style.content_margin_left = 3
			style.content_margin_right = 3
		_register_styles[key] = style
	return _register_styles[key]

func _update() -> void:
	for i in range(_rows.size()):
		var row := _rows[i]
		var index := _page * PAGE_SIZE + i
		var id: String = _ids[index] if index < _ids.size() else ""
		var contact: Dictionary = _predictions.get(id, {})
		row.disabled = id.is_empty()
		row.set_command_binding([] if id.is_empty() else [id, _revision])
		row.text = "--" if id.is_empty() else "%s %-9s  %s %s" % [">" if id == selected_id else " ", id, "LOS" if contact.visible else "AOS", _duration(contact.seconds_remaining if contact.visible else contact.seconds_to_start)]
		var style := _register_style("active_bg" if id == selected_id and not id.is_empty() else "panel", "accent" if id == selected_id and not id.is_empty() else "border", true)
		if not row.has_theme_stylebox_override("normal") or row.get_theme_stylebox("normal") != style:
			row.add_theme_stylebox_override("normal", style)
	_page_label.text = "%02d/%02d  · %d KNOWN" % [_page + 1, _page_count(), _ids.size()]
	_prev.disabled = _page == 0
	_next.disabled = _page + 1 >= _page_count()
	_prev.set_command_binding([] if _prev.disabled else [_page, -1, _revision])
	_next.set_command_binding([] if _next.disabled else [_page, 1, _revision])
	var record: Dictionary = _record_provider.call(selected_id, _now) if _record_provider.is_valid() else {}
	_title.text = "// OBJECT RECORD / " + (selected_id if not selected_id.is_empty() else "--")
	_detail.text = "NO ORBITAL ELEMENT RECORD" if record.is_empty() else ("CLASS        %s\nMEAN ALT     %.0f km\nPERIOD       %.2f min\nINCLINATION  %.2f°\nECCENTRICITY %.5f\nRAAN / ARG   %.1f° / %.1f°\nKNOWN SITES  %s" % [record["class"], record.altitude_km, record.period_seconds / 60.0, record.inclination, record.eccentricity, record.raan, record.periapsis, ", ".join(PackedStringArray(record.sites))])
	if not record.get("peers", []).is_empty():
		_detail.text += "\nCROSSLINKS   " + ", ".join(PackedStringArray(record.peers))
	var prediction: Dictionary = _predictions.get(selected_id, {})
	_contact.text = "NO PREDICTION" if prediction.is_empty() else ("PRED %s IN %s" % ["LOS" if prediction.visible else "AOS", _duration(prediction.seconds_remaining if prediction.visible else prediction.seconds_to_start)])
	_forecast.now = _now
	_forecast.windows = record.get("windows", [])
	_forecast.queue_redraw()
	for terminal in _assignments:
		var button: CommandButton = _assignments[terminal]
		var unit: Dictionary = _units.get(terminal, {})
		var binding := assignment_binding(terminal)
		button.visible = not _long_range or terminal == terminal_id
		button.disabled = binding.is_empty()
		button.set_command_binding(binding)
		var session: Dictionary = _pair.get("data", {}) if _long_range else unit.get("data", {})
		var incompatible := bool(prediction.get("long_range", false)) != _long_range
		var caption := "PAIR" if _long_range else String(terminal)
		button.text = caption + (" / STANDARD TARGET" if incompatible and _long_range else (" / LONG RANGE" if incompatible else (" / DROP FIRST" if session.get("active", false) else (" / HOLD FIRST" if unit.get("track_requested", false) else (" / CURRENT" if unit.get("target", "") == selected_id else " / ASSIGN")))))

func command_slots() -> Dictionary:
	var slots := {}
	var index := _ids.find(selected_id)
	if index > 0:
		slots[0] = {"caption": "PREV", "action": "move", "value": -1, "binding": [selected_id, _revision]}
	if index >= 0 and index + 1 < _ids.size():
		slots[1] = {"caption": "NEXT", "action": "move", "value": 1, "binding": [selected_id, _revision]}
	if _page > 0:
		slots[2] = {"caption": "PREV PG", "action": "page", "value": -1, "binding": [_page, _revision]}
	if _page + 1 < _page_count():
		slots[3] = {"caption": "NEXT PG", "action": "page", "value": 1, "binding": [_page, _revision]}
	for i in range(2):
		var terminal := "SAT-0%d" % (i + 1)
		var binding := assignment_binding(terminal)
		if not binding.is_empty():
			slots[4 + i] = {"caption": "SET PAIR" if _long_range else "SET " + terminal, "action": "assign", "value": terminal, "binding": binding}
	return slots

func execute_command(command: Dictionary) -> void:
	match command.action:
		"move":
			move_selection(int(command.value))
		"page":
			change_page(int(command.value))
		"assign":
			if command.binding == assignment_binding(command.value):
				assign(command.value)
