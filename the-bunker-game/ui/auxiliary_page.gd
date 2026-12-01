extends VBoxContainer
## Station buffer instrument. All energy, mode and routing live in the model.
signal slots_changed
signal command_requested(action: String, target: String, value: Variant)
const Palettes = preload("res://ui/palettes.gd")
const CommandButton = preload("res://ui/command_button.gd")
const MODES := ["AUTO", "MANUAL", "STANDBY", "ISOLATED"]
const FEEDS := ["A", "B", "OFF"]
const Config = preload("res://simulation/electrical/electrical_config.gd")
const ROUTES := Config.LOCAL_AUX_ROUTES
const ROUTE_CAPTIONS := {"AUTO-A": "AUTO / BUS A", "AUTO-B": "AUTO / BUS B",
	"REC-A": "RECOVERY / A", "REC-B": "RECOVERY / B", "PV": "SOLAR DC",
	"AUX-01": "AUX-01 DC", "OFF": "OFF", "PROTECTED": "PROTECTED / A+B"}
const LOCAL_NAMES := {"AUX-CTRL": "PROTECTED CONTROLS", "AUX-DG": "DIESEL STARTER", "AUX-GEO": "GEOTHERMAL STARTUP"}
var _local_view := false
var _locals: Array = []
var _local_id := "AUX-CTRL"
var _pending_route := ""
var _buffer_body: HBoxContainer
var _local_body: HBoxContainer
var _buffer_tab: Button
var _local_tab: Button
var _local_rows: Dictionary = {}
var _source_buttons: Dictionary = {}
var _policy_buttons: Dictionary = {}
var _policy_row: HBoxContainer
var _route_state: Label
var _apply_button: CommandButton
var _cancel_button: Button
var _local_title: Label
var _local_reading: Label
var _local_bar: ProgressBar
var _local_help: Label
var _control_powered := true
var _route_graph: RouteGraph
var _routing_snapshot: Dictionary = {}

# Selected reserve wiring instrument. Solid active paths show measured input,
# outlined configured paths show zero flow, dotted paths are unselected.
class RouteGraph extends Control:
	signal source_selected(source: String)
	const SOURCES := ["A", "B", "PV", "AUX-01"]
	var palette: String
	var local: Dictionary = {}
	var snapshot: Dictionary = {}
	var pending := ""
	var font: Font
	var pressed_source := ""
	var _visual_key: Array = []
	func _init(id: String) -> void:
		palette = id
		font = Palettes.technical_font()
		custom_minimum_size.y = 124
		mouse_filter = Control.MOUSE_FILTER_STOP
		resized.connect(queue_redraw)
	func update_readings(record: Dictionary, readings: Dictionary, preview: String) -> void:
		local = record
		snapshot = readings
		pending = preview
		var key := _visual_signature()
		if key != _visual_key:
			_visual_key = key
			queue_redraw()
	func _visual_signature() -> Array:
		if local.is_empty():
			return []
		var key: Array = [local.id, local.route, pending, "%.0f" % (local.soc * 100.0),
			local.load_kw > 0.000001, _load_caption(local.load_kw)]
		for source in SOURCES:
			var kw := _input_kw(source)
			key.append([_source_state(source), kw > 0.000001, _input_caption(kw) if _configured(source, local.route) else ""])
		return key
	func _input_caption(kw: float) -> String:
		return "%.0f W" % (kw * 1000.0) if kw < 1.0 else "%.2f kW" % kw
	func _load_caption(kw: float) -> String:
		return "%.0f W" % (kw * 1000.0) if kw < 1.0 else "%.1f kW" % kw
	func _source_rect(i: int) -> Rect2:
		return Rect2(2, 4 + i * 30, 70, 24)
	func _source_at(pos: Vector2) -> String:
		for i in range(SOURCES.size()):
			if _source_rect(i).has_point(pos):
				return SOURCES[i]
		return ""
	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			var source := _source_at(event.position)
			if event.pressed:
				pressed_source = source
			elif not source.is_empty() and source == pressed_source:
				source_selected.emit(source)
				pressed_source = ""
			else:
				pressed_source = ""
			accept_event()
	func _configured(source: String, route: String) -> bool:
		if source in ["A", "B"]:
			return route == "PROTECTED" or route == "AUTO-" + source or route == "REC-" + source
		return route == source
	func _input_kw(source: String) -> float:
		if source in ["A", "B"]:
			return local.ac_inputs[source]
		return local.dc_charge_kw if local.route == source else 0.0
	func _source_state(source: String) -> String:
		if snapshot.is_empty():
			return "--"
		if source in ["A", "B"]:
			return "LIVE" if snapshot.buses[source].energized else "DEAD"
		if source == "PV":
			return "INPUT" if snapshot.solar_available_kw > 0.000001 else "NO INPUT"
		return snapshot.auxiliary.mode
	func _draw() -> void:
		if local.is_empty() or size.x < 190:
			return
		var ink := Palettes.color(palette, "text_bright")
		var accent := Palettes.color(palette, "accent")
		var dim := Palettes.color(palette, "muted")
		var border := Palettes.color(palette, "border")
		var destination := Rect2(size.x - 92, 40, 90, 44)
		for i in range(SOURCES.size()):
			var source: String = SOURCES[i]
			var rect := _source_rect(i)
			var kw := _input_kw(source)
			var configured := _configured(source, local.route)
			var preview := not pending.is_empty() and _configured(source, pending)
			var color := accent if kw > 0.000001 else (ink if configured else border)
			var a := Vector2(rect.end.x, rect.get_center().y)
			var elbow := Vector2(84 + i * 7, a.y)
			var terminal := Vector2(destination.position.x, 46 + i * 10)
			var points := PackedVector2Array([a, elbow, Vector2(elbow.x, terminal.y), terminal])
			if configured:
				draw_polyline(points, color, 2.0 if kw > 0.000001 else 1.0)
			else:
				for n in range(points.size() - 1):
					draw_dashed_line(points[n], points[n + 1], dim if preview else border, 1.0, 4.0)
			draw_rect(rect, Palettes.color(palette, "active_bg" if configured else "panel_alt"))
			draw_rect(rect, accent if preview or configured else border, false)
			draw_string(font, rect.position + Vector2(5, 10), "BUS " + source if source in ["A", "B"] else source, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, ink)
			draw_string(font, rect.position + Vector2(5, 21), _source_state(source), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, dim)
			if configured:
				draw_string(font, Vector2(112, a.y - 3), _input_caption(kw), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, color)
			if kw > 0.000001:
				draw_colored_polygon(PackedVector2Array([terminal, terminal + Vector2(-5, -3), terminal + Vector2(-5, 3)]), accent)
		draw_rect(destination, Palettes.color(palette, "panel_alt"))
		draw_rect(destination, accent, false)
		draw_string(font, destination.position + Vector2(5, 16), local.id, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, ink)
		draw_string(font, destination.position + Vector2(5, 33), "%.0f%% SOC" % (local.soc * 100.0), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, ink)
		var load_start := Vector2(destination.get_center().x, destination.end.y)
		var load_end := load_start + Vector2(0, 12)
		var load_color := accent if local.load_kw > 0.000001 else dim
		draw_line(load_start, load_end, load_color, 2.0 if local.load_kw > 0.000001 else 1.0)
		if local.load_kw > 0.000001:
			draw_colored_polygon(PackedVector2Array([load_end, load_end + Vector2(-4, -5), load_end + Vector2(4, -5)]), accent)
		draw_string(font, Vector2(destination.position.x, 110), "LOAD " + _load_caption(local.load_kw), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, ink)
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
	var header := HBoxContainer.new()
	add_child(header)
	_title = _label(header, "ENERGY STORE REGISTER", 12, "accent")
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_buffer_tab = _button(header, "BUFFER", _show_local.bind(false))
	_buffer_tab.size_flags_horizontal = Control.SIZE_SHRINK_END
	_local_tab = _button(header, "LOCAL RESERVES", _show_local.bind(true))
	_local_tab.size_flags_horizontal = Control.SIZE_SHRINK_END
	var body := HBoxContainer.new()
	_buffer_body = body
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
	_build_local_view()
	_result = _label(self, "COMMAND READY", 13, "muted")

func _build_local_view() -> void:
	_local_body = HBoxContainer.new()
	_local_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_local_body.add_theme_constant_override("separation", 12)
	add_child(_local_body)
	var left := _panel(_local_body, 0.9)
	_label(left, "LOCAL ENERGY STORES", 15, "accent")
	for id in ["AUX-CTRL", "AUX-DG", "AUX-GEO"]:
		var row := _button(left, "", _select_local.bind(id))
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.custom_minimum_size.y = 65
		_local_rows[id] = row
		row.custom_minimum_size.y = 49
		row.add_theme_font_size_override("font_size", 12)
	_label(left, "INPUT PATHS / SELECT SOURCE", 12, "accent")
	_route_graph = RouteGraph.new(palette_id)
	left.add_child(_route_graph)
	_route_graph.source_selected.connect(_preview_source)
	var right := _panel(_local_body, 1.3)
	_local_title = _label(right, "", 16, "accent")
	_local_bar = ProgressBar.new()
	_local_bar.max_value = 100.0
	_local_bar.show_percentage = false
	_local_bar.custom_minimum_size.y = 18
	_local_bar.add_theme_stylebox_override("background", Palettes.style(palette_id, "background", "border"))
	_local_bar.add_theme_stylebox_override("fill", Palettes.style(palette_id, "active_bg", "accent"))
	right.add_child(_local_bar)
	_local_reading = _label(right, "", 13, "text_bright")
	_label(right, "INPUT SOURCE", 13, "accent")
	var sources := GridContainer.new()
	sources.columns = 3
	sources.add_theme_constant_override("h_separation", 6)
	sources.add_theme_constant_override("v_separation", 4)
	right.add_child(sources)
	for source in ["A", "B", "A+B", "PV", "AUX-01", "OFF"]:
		var caption: String = "BUS " + source if source in ["A", "B"] else source
		_source_buttons[source] = _button(sources, caption, _preview_source.bind(source))
		_source_buttons[source].custom_minimum_size.y = 25
	_policy_row = HBoxContainer.new()
	right.add_child(_policy_row)
	_label(_policy_row, "POLICY", 12, "muted")
	for policy in ["AUTO", "REC"]:
		_policy_buttons[policy] = _button(_policy_row, "RECOVERY" if policy == "REC" else "AUTO", _preview_policy.bind(policy))
		_policy_buttons[policy].custom_minimum_size.y = 25
	_route_state = _label(right, "", 12, "text_bright")
	var commands := HBoxContainer.new()
	right.add_child(commands)
	_apply_button = _button(commands, "APPLY ROUTE", _commit_preview, true) as CommandButton
	_apply_button.custom_minimum_size.y = 26
	_cancel_button = _button(commands, "CANCEL", _cancel_preview)
	_cancel_button.custom_minimum_size.y = 26
	_local_help = _label(right, "", 12, "muted")
	_local_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_local_help.custom_minimum_size.y = 45
	_local_body.hide()

func inspect_local(id: String) -> void:
	_select_local(id)
	_show_local(true)

func _show_local(enabled: bool) -> void:
	_local_view = enabled
	if not enabled:
		_pending_route = ""
	_buffer_body.visible = not enabled
	_local_body.visible = enabled
	_selected(_buffer_tab, not enabled)
	_selected(_local_tab, enabled)
	_sync_local()
	slots_changed.emit()

func _local_record() -> Dictionary:
	for local in _locals:
		if local.id == _local_id:
			return local
	return {}

func _select_local(id: String) -> void:
	if id not in LOCAL_NAMES:
		return
	_local_id = id
	_pending_route = ""
	_sync_local()
	slots_changed.emit()

func _available_routes() -> Array:
	var result := ROUTES.duplicate()
	if _local_id == "AUX-CTRL":
		result.append(Config.CTRL_ROUTE)
	return result

func _route_source(route: String) -> String:
	if route == "PROTECTED":
		return "A+B"
	if route.begins_with("AUTO-") or route.begins_with("REC-"):
		return route.get_slice("-", 1)
	return route

func _preview_source(source: String) -> void:
	var local := _local_record()
	if local.is_empty() or (source == "A+B" and _local_id != "AUX-CTRL"):
		return
	var selected: String = local.route if _pending_route.is_empty() else _pending_route
	var route := source
	if source in ["A", "B"]:
		# Keep an explicitly selected single-bus policy; protected dual input
		# is never mistaken for a single-bus recovery selection.
		route = ("REC-" if selected.begins_with("REC-") else "AUTO-") + source
	elif source == "A+B":
		route = "PROTECTED"
	_set_preview(route)

func _preview_policy(policy: String) -> void:
	var local := _local_record()
	if local.is_empty():
		return
	var source := _route_source(local.route if _pending_route.is_empty() else _pending_route)
	if source in ["A", "B"] and policy in ["AUTO", "REC"]:
		_set_preview(policy + "-" + source)

func _set_preview(route: String) -> void:
	if route not in _available_routes():
		return
	_pending_route = "" if route == _local_record().route else route
	_sync_local()
	slots_changed.emit()

func _cancel_preview() -> void:
	_pending_route = ""
	_sync_local()
	slots_changed.emit()

func _commit_preview() -> void:
	if not _confirmation_binding(_local_record()).is_empty():
		_apply_route(_pending_route)

func _confirmation_binding(local: Dictionary) -> Array:
	if not _local_view or local.is_empty() or _pending_route.is_empty() or _pending_route == local.route:
		return []
	return [_local_id, local.route, _pending_route]

func _route_help(route: String) -> String:
	match route:
		"PROTECTED":
			return "Redundant A/B recovery inputs share 0.25 kW. Can use batteries or active AUX-01; facility demand is allocated first."
		"AUTO-A", "AUTO-B":
			return "Recharge from spare generation on the selected bus. Does not intentionally drain main storage."
		"REC-A", "REC-B":
			return "Deliberate recovery load on the selected bus after facility loads. May discharge main batteries."
		"PV":
			return "Route the sole solar controller to this reserve. Disconnects the previous PV destination."
		"AUX-01":
			return "Use the station buffer's independent DC recovery converter. Requires AUX-01 in MANUAL."
		_:
			return "Disconnect charging input. The local reserve continues supplying its own loads."

func _power_text(kw: float, signed: bool = false) -> String:
	if absf(kw) < 1.0:
		return ("%+.0f W" if signed else "%.0f W") % (kw * 1000.0)
	return ("%+.2f kW" if signed else "%.2f kW") % kw

func _sync_local() -> void:
	var local := _local_record()
	if local.is_empty():
		return
	for record in _locals:
		var button: Button = _local_rows[record.id]
		button.text = "%s / %s\n%.2f / %.2f kWh   %s\n%s" % [record.id, LOCAL_NAMES[record.id],
			record.stored_kwh, record.capacity_kwh, record.status, record.route]
		_selected(button, record.id == _local_id)
	_local_title.text = _local_id + " / " + LOCAL_NAMES[_local_id]
	_local_bar.value = local.soc * 100.0
	var control := ""
	if _local_id == "AUX-CTRL":
		control = "\nCONTROL SUPPLY: " + ("POWERED" if _control_powered else "INSUFFICIENT")
	_local_reading.text = "%.3f / %.2f kWh   %.1f%% / %s\nINPUT %s   LOAD %s / %s\nNET %s   CHARGE: %s%s" % [
		local.stored_kwh, local.capacity_kwh, local.soc * 100.0, local.status,
		_power_text(local.ac_charge_kw + local.dc_charge_kw), _power_text(local.load_kw), _power_text(local.requested_kw),
		_power_text(local.storage_power_kw, true), local.charge_reason, control]
	var selected: String = local.route if _pending_route.is_empty() else _pending_route
	var source := _route_source(selected)
	for id in _source_buttons:
		var button: Button = _source_buttons[id]
		button.visible = id != "A+B" or _local_id == "AUX-CTRL"
		_selected(button, id == source)
	_policy_row.visible = source in ["A", "B", "A+B"]
	for policy in _policy_buttons:
		var button: Button = _policy_buttons[policy]
		button.disabled = source == "A+B"
		_selected(button, selected.begins_with(policy + "-") or (source == "A+B" and policy == "REC"))
	var binding := _confirmation_binding(local)
	var changed := not binding.is_empty()
	_route_state.text = "CURRENT: " + ROUTE_CAPTIONS[local.route] + ("  >  " + ROUTE_CAPTIONS[selected] if changed else "")
	_apply_button.set_command_binding(binding)
	_apply_button.disabled = not changed
	_cancel_button.disabled = not changed
	_local_help.text = _route_help(selected)
	_route_graph.update_readings(local, _routing_snapshot, _pending_route)

func _apply_route(route: String) -> void:
	_pending_route = ""
	command_requested.emit("local_aux_route", _local_id, route)
	_sync_local()
	slots_changed.emit()

func _cycle_route(direction: int) -> void:
	var local := _local_record()
	var route: String = local.route if _pending_route.is_empty() else _pending_route
	var choices := _available_routes()
	_set_preview(choices[posmod(choices.find(route) + direction, choices.size())])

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

func _button(parent: Control, value: String, callback: Callable, guarded := false) -> Button:
	var button: Button = CommandButton.new() if guarded else Button.new()
	button.text = value
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size.y = 32
	button.add_theme_font_size_override("font_size", 13)
	if button is CommandButton:
		(button as CommandButton).command_pressed.connect(callback)
	else:
		button.pressed.connect(callback)
	parent.add_child(button)
	return button

func _request(action: String, value: Variant) -> void:
	command_requested.emit(action, "AUX-01", value)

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
	_routing_snapshot = snapshot
	var next: Dictionary = snapshot.auxiliary
	var local_changed: bool = _locals != snapshot.local_auxiliary or _control_powered != snapshot.control_powered
	_locals = snapshot.local_auxiliary
	_control_powered = snapshot.control_powered
	if local_changed:
		_sync_local()
	elif _local_view:
		_route_graph.update_readings(_local_record(), _routing_snapshot, _pending_route)
	if next == _aux:
		if local_changed:
			slots_changed.emit()
		return
	_aux = next
	_selected(_buffer_tab, not _local_view)
	_selected(_local_tab, _local_view)
	_energy.text = "%.2f / %.2f kWh" % [_aux.stored_kwh, _aux.capacity_kwh]
	_bar.value = _aux.soc * 100.0
	_mode_reading.text = "%s / %s" % [_aux.mode, _aux.status]
	_mode_reading.add_theme_color_override("font_color", Palettes.color(palette_id, "warning" if _aux.status in ["TIMEOUT", "EMPTY"] else "accent"))
	var total: float = _aux.output_kw.A + _aux.output_kw.B + _aux.recovery_kw
	var endurance := "--"
	if total > 0.000001:
		var seconds := floori(_aux.stored_kwh * _aux.efficiency / total * 3600.0)
		endurance = "%d m %02d s" % [floori(float(seconds) / 60.0), seconds % 60]
	_flows.text = "OUTPUT A      %7.1f kW\nOUTPUT B      %7.1f kW\nRECOVERY DC   %7.1f kW\nTOTAL / MAX   %.1f / %.0f kW\nAC CHARGE     %7.1f kW\nNET STORED    %+7.1f kW\nNORMAL DEFICIT %6.1f kW\nENERGY TIME   %s\nAUTO LEFT     %d s" % [
		_aux.output_kw.A, _aux.output_kw.B, _aux.recovery_kw, total, _aux.max_output_kw,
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
	if _local_view:
		var local := _local_record()
		var route_context := [_local_id, local.route, _pending_route]
		slots[0] = {"caption": "PREV AUX", "binding": _local_id}
		slots[1] = {"caption": "NEXT AUX", "binding": _local_id}
		slots[2] = {"caption": "PREV ROUTE", "binding": route_context}
		slots[3] = {"caption": "NEXT ROUTE", "binding": route_context}
		var binding := _confirmation_binding(local)
		if not binding.is_empty():
			slots[4] = {"caption": "APPLY", "binding": binding}
			slots[7] = {"caption": "CANCEL", "binding": binding}
		slots[8] = {"caption": "BUFFER"}
		return slots
	slots[0] = {"caption": "MODE " + MODES[(MODES.find(_aux.mode) + 1) % MODES.size()]}
	if _aux.auto_seconds > 1:
		slots[1] = {"caption": "LESS", "value": _aux.auto_seconds - 1}
	if _aux.auto_seconds < 120:
		slots[2] = {"caption": "MORE", "value": _aux.auto_seconds + 1}
	if _aux.mode != "ISOLATED":
		slots[3] = {"caption": "ISOLATE"}
		slots[4] = {"caption": "A OFF" if _aux.outputs.A else "A ON"}
		slots[5] = {"caption": "B OFF" if _aux.outputs.B else "B ON"}
		slots[6] = {"caption": "CHG " + FEEDS[(FEEDS.find(_aux.charge_feed) + 1) % FEEDS.size()]}
	slots[8] = {"caption": "LOCAL AUX"}
	return slots

func execute_slot(slot: int) -> void:
	if not command_slots().has(slot):
		return
	if _local_view:
		match slot:
			0, 1:
				var ids := ["AUX-CTRL", "AUX-DG", "AUX-GEO"]
				_select_local(ids[posmod(ids.find(_local_id) + (-1 if slot == 0 else 1), ids.size())])
			2, 3:
				_cycle_route(-1 if slot == 2 else 1)
			4:
				_commit_preview()
			7:
				_cancel_preview()
			8:
				_show_local(false)
		return
	match slot:
		0:
			_request("aux_mode", MODES[(MODES.find(_aux.mode) + 1) % MODES.size()])
		1, 2:
			_adjust_timeout(-1 if slot == 1 else 1)
		3:
			_request("aux_mode", "ISOLATED")
		4, 5:
			_toggle_port("A" if slot == 4 else "B")
		6:
			_request("aux_charge_feed", FEEDS[(FEEDS.find(_aux.charge_feed) + 1) % FEEDS.size()])
		8:
			_show_local(true)

func show_result(result: Dictionary) -> void:
	_result.text = result.message
	_result.add_theme_color_override("font_color", Palettes.color(palette_id, "accent" if result.accepted else "warning"))
