extends VBoxContainer
## Equipment register and selected-device instrument. Emits selection changes;
## commands are explicit requests dispatched by the main MFD controller.
signal selection_changed
signal related_requested(action: String, target: String)
signal command_requested(command: Dictionary)
const Palettes = preload("res://ui/palettes.gd")
const Diagnostics = preload("res://simulation/electrical/electrical_diagnostics.gd")
const TITLES := {"geo": "GEOTHERMAL GENERATION", "diesel": "EMERGENCY DIESEL",
	"solar": "PHOTOVOLTAIC GENERATION", "storage": "ENERGY STORAGE", "switchgear": "SWITCHGEAR"}
var palette_id: String
var section: String
var selected_id: String
var _snapshot: Dictionary = {}
var _devices: Array[Dictionary] = []
var _rows: Dictionary = {}
var _row_selected: Dictionary = {}
var _register: VBoxContainer
var _detail: Label
var _selected_title: Label
var _status: Label
var _result: Label
var _instructions: Label
var _related_aux: Button
var _related_policy: Button
var _operation_buttons: Dictionary = {}
var _operation_presses: Dictionary = {}
var _diagram: EquipmentDiagram

func _init(id: String, category: String, selection: String = "") -> void:
	palette_id = id
	section = category
	selected_id = selection

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(body)
	var left := PanelContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 0.95
	body.add_child(left)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	left.add_child(list)
	if section in ["storage", "solar", "switchgear"]:
		left.size_flags_stretch_ratio = 1.10
		_diagram = EquipmentDiagram.new(palette_id, section)
		_diagram.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_diagram.selection_requested.connect(select_device)
		_diagram.operation_requested.connect(_diagram_operation)
		list.add_child(_diagram)
	else:
		_label(list, "// EQUIPMENT REGISTER", 13, "accent")
		_register = VBoxContainer.new()
		_register.add_theme_constant_override("separation", 6)
		list.add_child(_register)
	var right := PanelContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.0 if is_instance_valid(_diagram) else 1.35
	body.add_child(right)
	var detail := VBoxContainer.new()
	detail.add_theme_constant_override("separation", 6)
	right.add_child(detail)
	_label(detail, "// SELECTED EQUIPMENT", 13, "accent")
	_selected_title = _label(detail, "", 22, "text_bright")
	_status = _label(detail, "", 14, "accent")
	_detail = _label(detail, "", 13 if is_instance_valid(_diagram) else 15, "text_bright")
	_detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_instructions = _label(detail, "", 12, "muted")
	_instructions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var operations := HBoxContainer.new()
	detail.add_child(operations)
	operations.visible = not is_instance_valid(_diagram)
	for slot in ([] if is_instance_valid(_diagram) else [2, 3, 4, 5, 6]):
		var button := Button.new()
		button.focus_mode = Control.FOCUS_NONE
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 30
		button.add_theme_font_size_override("font_size", 13)
		button.button_down.connect(_capture_operation.bind(slot))
		button.pressed.connect(_activate_operation.bind(slot))
		operations.add_child(button)
		button.hide()
		_operation_buttons[slot] = button
	if section in ["geo", "diesel", "storage"]:
		var links := HBoxContainer.new()
		detail.add_child(links)
		if section in ["geo", "diesel"]:
			_related_aux = _related_button(links, "START RESERVE >", "related_aux")
		_related_policy = _related_button(links, "POWER MGT >", "related_policy")
	_result = _label(self, "COMMAND CHANNEL READY", 14, "muted")

func _related_button(parent: Control, caption: String, action: String) -> Button:
	var button := Button.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size.y = 28
	button.add_theme_font_size_override("font_size", 12)
	button.pressed.connect(func() -> void: related_requested.emit(action, selected_id))
	parent.add_child(button)
	return button

func _label(parent: Control, value: String, font_size: int, role: String) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Palettes.color(palette_id, role))
	parent.add_child(label)
	return label

func refresh(snapshot: Dictionary) -> void:
	_snapshot = snapshot
	_devices.clear()
	match section:
		"geo", "diesel":
			for unit in snapshot.generators:
				if unit.kind == ("geothermal" if section == "geo" else "diesel"):
					_devices.append(unit)
		"solar":
			for panel in snapshot.panels:
				_devices.append(panel)
			_devices.append({"id": "PV-CTRL", "status": "ROUTING", "target": snapshot.solar_target})
		"storage":
			for bank in snapshot.banks:
				_devices.append(bank)
		"switchgear":
			_devices.append(snapshot.tie)
			for bus in ["A", "B"]:
				var record: Dictionary = snapshot.buses[bus].duplicate()
				record.id = "BUS-" + bus
				record.bus = bus
				_devices.append(record)
	if _device().is_empty() and not _devices.is_empty():
		selected_id = _devices[0].id
	_sync_rows()
	_update_detail()

func _device() -> Dictionary:
	for device in _devices:
		if device.id == selected_id:
			return device
	return {}

func select_device(id: String) -> void:
	for device in _devices:
		if device.id == id and id != selected_id:
			selected_id = id
			_sync_rows()
			_update_detail()
			selection_changed.emit()
			return

func cycle_selection(direction: int) -> void:
	if _devices.size() < 2:
		return
	for i in range(_devices.size()):
		if _devices[i].id == selected_id:
			select_device(_devices[posmod(i + direction, _devices.size())].id)
			return

func _sync_rows() -> void:
	if is_instance_valid(_diagram):
		return
	# Equipment identities are stable in the installed network. Only rebuild
	# the register when membership changes, not on every telemetry tick.
	var ids: Array = []
	for device in _devices:
		ids.append(device.id)
	if ids != _rows.keys():
		for child in _register.get_children():
			_register.remove_child(child)
			child.queue_free()
		_rows.clear()
		_row_selected.clear()
		for device in _devices:
			var id: String = device.id
			var button := Button.new()
			button.focus_mode = Control.FOCUS_NONE
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.custom_minimum_size.y = 37 if section == "switchgear" else 43
			button.add_theme_font_size_override("font_size", 14)
			button.pressed.connect(select_device.bind(id))
			_register.add_child(button)
			_rows[id] = button
	for device in _devices:
		var button: Button = _rows[device.id]
		var selected: bool = device.id == selected_id
		var caption := ("%s %s   %s" % [">" if selected else " ", device.id, _row_status(device)])
		if button.text != caption:
			button.text = caption
		if not _row_selected.has(device.id) or _row_selected[device.id] != selected:
			_row_selected[device.id] = selected
			var style := Palettes.style(palette_id, "active_bg" if selected else "panel", "accent" if selected else "border")
			button.add_theme_stylebox_override("normal", style)

func _row_status(d: Dictionary) -> String:
	if d.id == "BT-01":
		return "CLOSED" if d.closed else "OPEN"
	if String(d.id).begins_with("BUS-"):
		return "%s / %.1f kW" % ["LIVE" if d.energized else "DEAD", d.served_kw]
	if d.id == "PV-CTRL":
		return d.target if not d.target.is_empty() else "OFF"
	if section in ["geo", "diesel", "storage"] and (d.get("position_mismatch", false) or d.get("service_condition", "") == "WELD REPORTED"):
		var operation: String = d.status if section == "storage" else Diagnostics.generator_operation(d)
		return "%s / %s / %s" % [operation, "POS MISMATCH" if d.get("position_mismatch", false) else "WELD REPORTED", "CL" if d.connected else "OP"]
	if section == "storage":
		return "%s / %.1f%%" % [d.status, d.soc * 100.0]
	if section in ["geo", "diesel"]:
		var operation := Diagnostics.generator_operation(d)
		var condition := Diagnostics.equipment_condition(d, _snapshot.geothermal_factor if section == "geo" else 1.0)
		return "%s %s / %s / %s" % [Diagnostics.operation_glyph(operation), operation, Diagnostics.glyph(Diagnostics.severity_for(condition)), "CL" if d.connected else "OP"]
	if section == "solar":
		if d.get("position_mismatch", false) or d.get("service_condition", "") == "WELD REPORTED":
			return "%s / %s" % ["POS MISMATCH" if d.get("position_mismatch", false) else "WELD REPORTED", "CL" if d.connected else "OP"]
		var condition := Diagnostics.equipment_condition(d)
		return "%s %s / %s / %s" % [Diagnostics.operation_glyph(d.status), d.status, Diagnostics.glyph(Diagnostics.severity_for(condition)), "CL" if d.connected else "OP"]
	return "%s / %s" % [d.status, "CL" if d.connected else "OP"]

func _update_detail() -> void:
	var d := _device()
	if d.is_empty():
		return
	_selected_title.text = d.id
	_status.text = _row_status(d)
	var lines: Array[String] = []
	var guidance := ""
	match section:
		"geo", "diesel":
			lines = ["FEEDER          BUS %s / %s" % [d.bus, "CLOSED" if d.connected else "OPEN"],
				"RATED / LIMIT   %.1f / %.1f kW" % [d.rated_kw, d.output_limit_kw],
				"AVAILABLE       %7.1f kW" % d.available_kw,
				"DELIVERED       %7.1f kW" % d.output_kw,
				"CONDITION       %s / %.1f%%" % [Diagnostics.equipment_condition(d, _snapshot.geothermal_factor if section == "geo" else 1.0), d.health * 100.0]]
			if section == "geo":
				lines.append("PLANT CAPACITY  %7.1f%%" % (_snapshot.geothermal_factor * 100.0))
			else:
				lines.append("FUEL             %.1f / %.0f L" % [_snapshot.fuel_l, _snapshot.fuel_capacity_l])
			for local in _snapshot.local_auxiliary:
				if local.id == d.startup_supply:
					lines.append("START RESERVE   %s / %.3f kWh" % [local.id, local.stored_kwh])
			if d.startup_remaining > 0:
				lines.append("STARTUP         %d / %d s REMAINING" % [d.startup_remaining, d.startup_total])
			elif not d.startup_result.is_empty():
				lines.append("LAST START      " + d.startup_result)
			guidance = "Startup uses local auxiliary energy. Feeder connection is independent. AUX POWER configures charging routes."
		"solar":
			if d.id == "PV-CTRL":
				lines = ["CHARGE TARGET   %s" % _row_status(d),
					"AVAILABLE       %7.2f kW" % _snapshot.solar_available_kw,
					"DELIVERED       %7.2f kW" % _snapshot.solar_output_kw,
					"CURTAILED       %7.2f kW" % _snapshot.solar_curtailed_kw]
				guidance = "Select a main battery or disconnect the DC route here. AUX POWER / LOCAL RESERVES selects local auxiliary PV destinations."
			else:
				lines = ["DC CONTACT      %s" % ("CLOSED" if d.connected else "OPEN"),
					"RATED OUTPUT    %7.2f kW" % d.rated_kw,
					"AVAILABLE       %7.2f kW" % d.available_kw,
					"DELIVERED       %7.2f kW" % d.output_kw,
					"CONDITION       %s / %.1f%%" % [Diagnostics.equipment_condition(d), d.health * 100.0],
					"SOLAR INPUT     %7.1f%%" % (_snapshot.solar_factor * 100.0)]
				guidance = "Open or close the panel's DC connection. Select PV-CTRL to redirect charging."
				if d.has("commanded_closed"):
					lines.insert(1, "COMMAND         %s" % ("CLOSED" if d.commanded_closed else "OPEN"))
					lines.insert(2, "POSITION        %s" % ("MISMATCH" if d.position_mismatch else "MATCH"))
					lines.insert(3, "INSPECTION      %s" % d.service_condition)
					guidance = "The control reverses the requested position; the contact and output show actual position."
		"storage":
			lines = ["AC FEEDER       BUS %s / %s" % [d.bus, "CLOSED" if d.connected else "OPEN"],
				"STORED ENERGY   %.2f / %.0f kWh" % [d.stored_kwh, d.capacity_kwh],
				"NET STORED      %+7.2f kW" % d.storage_power_kw,
				"AC CHARGE       %7.2f kW" % d.ac_charge_kw,
				"PV INPUT        %7.2f kW" % d.solar_charge_kw,
				"AC OUTPUT       %7.2f kW" % d.discharge_kw,
				"LIMIT IN / OUT  %.0f / %.0f kW" % [d.charge_limit_kw, d.discharge_limit_kw],
				"RESERVE/TARGET  %.0f / %.0f%%" % [d.reserve_pct, d.target_pct],
				"USABLE ENERGY   %.2f kWh" % d.usable_kwh,
				"AVAILABLE OUT  %.2f kW" % d.available_export_kw]
			guidance = "POWER MGT adjusts reserve, target, limits and AC charging permission. PV can feed an isolated bank."
		"switchgear":
			if d.id == "BT-01":
				lines = ["TERMINALS       %s / %s" % [d.from, d.to],
					"CONTACT         %s" % _row_status(d),
					"COMMAND         %s" % ("CLOSED" if d.get("commanded_closed", d.closed) else "OPEN"),
					"POSITION        %s" % ("MISMATCH" if d.get("position_mismatch", false) else "MATCH"),
					"INSPECTION      %s" % d.get("service_condition", "NOT ASSESSED"),
					"TRANSFER        %+7.1f kW" % d.power_kw,
					"RATED TRANSFER  %7.1f kW" % d.capacity_kw,
					"BUS A           %s" % ("LIVE" if _snapshot.buses.A.energized else "DEAD"),
					"BUS B           %s" % ("LIVE" if _snapshot.buses.B.energized else "DEAD")]
				guidance = "Positive transfer is A to B. The control reverses the requested position; the contact and transfer show actual position."
			else:
				lines = ["GEN OUT/AVAIL/INST   %.1f / %.1f / %.0f kW" % [d.generation_kw, d.available_generation_kw, d.installed_generation_kw],
					"DEL / REQ / UNMET    %.1f / %.1f / %.1f kW" % [d.served_kw, d.demand_kw, d.unserved_kw],
					"AC SPARE LOCAL/REACH %.1f / %.1f kW" % [d.generation_headroom_kw, d.accessible_generation_headroom_kw],
					"TIE NET IMPORT      %+7.1f kW" % d.import_kw,
					"BAT IN / OUT        %.1f / %.1f kW" % [d.battery_charge_kw, d.battery_discharge_kw],
					"AUX IN / OUT        %.1f / %.1f kW" % [d.aux_charge_kw, d.aux_discharge_kw],
					"LOCAL RESERVE IN    %.2f kW" % d.local_charge_kw,
					"GEN  " + _bus_members("generators", d.bus),
					"BAT  " + _bus_members("banks", d.bus),
					"FDR  " + _bus_members("feeders", d.bus)]
				guidance = "CL/OP = installed contact state. Reachable spare includes remaining tie capacity; it is not additive across buses."
	if section in ["geo", "diesel", "storage"] and (d.get("position_mismatch", false) or d.get("service_condition", "") == "WELD REPORTED"):
		lines.insert(1, "CMD %s / %s" % ["CL" if d.commanded_closed else "OP", "POS MISMATCH" if d.position_mismatch else "WELD REPORTED"])
	_detail.text = "\n".join(PackedStringArray(lines))
	_instructions.text = guidance
	var warning: bool = d.get("status", "") in ["FAULT", "FUEL EMPTY", "ABORTED"] or d.get("derated", false) or d.get("position_mismatch", false) or d.get("service_condition", "") == "WELD REPORTED"
	if String(d.id).begins_with("BUS-"):
		warning = not d.energized or d.unserved_kw > 0.000001
	if d.has("health"):
		warning = warning or d.health < 1.0
	var status_color := Palettes.color(palette_id, "warning" if warning else "accent")
	if not _status.has_theme_color_override("font_color") or _status.get_theme_color("font_color") != status_color:
		_status.add_theme_color_override("font_color", status_color)
	_sync_operations()
	if is_instance_valid(_diagram):
		_diagram.refresh(_snapshot, selected_id)

func _diagram_operation(action: String, target: String) -> void:
	# Diagram contacts are independent of body selection. Select the exact
	# target, then resolve the same explicit command as the native shortcut.
	select_device(target)
	if selected_id != target:
		return
	for command in command_slots().values():
		if command.get("action") == action and command.get("target") == target:
			command_requested.emit(command)
			return

func _sync_operations() -> void:
	var commands := command_slots()
	for slot in _operation_presses.keys():
		if _operation_presses[slot] != commands.get(slot, {}):
			_operation_presses.erase(slot)
	for slot in _operation_buttons:
		var button: Button = _operation_buttons[slot]
		var command: Dictionary = commands.get(slot, {})
		button.visible = not command.is_empty()
		button.disabled = command.is_empty()
		if not command.is_empty():
			var caption: String = command.caption
			if selected_id == "PV-CTRL":
				var route: String = ["BAT-A", "BAT-B", ""][slot - 4]
				if _snapshot.solar_target == route:
					caption = "[ " + caption + " ]"
			button.text = caption

func _capture_operation(slot: int) -> void:
	_operation_presses[slot] = command_slots().get(slot, {}).duplicate(true)

func _activate_operation(slot: int) -> void:
	var captured: Dictionary = _operation_presses.get(slot, {})
	_operation_presses.erase(slot)
	var current: Dictionary = command_slots().get(slot, {})
	if not captured.is_empty() and captured == current:
		command_requested.emit(captured)

func _bus_members(group: String, bus: String) -> String:
	var members: Array[String] = []
	for record in _snapshot[group]:
		if record.bus == bus:
			members.append(record.id + "/" + ("CL" if record.connected else "OP"))
	return " ".join(members) if not members.is_empty() else "--"

# Explicit target values, never implicit toggles executed against mutable state.
func command_slots() -> Dictionary:
	var d := _device()
	var slots := {}
	if d.is_empty():
		return slots
	if _devices.size() > 1:
		slots[0] = {"caption": "PREV", "action": "prev"}
		slots[1] = {"caption": "NEXT", "action": "next"}
	if section in ["geo", "diesel"]:
		var active: bool = d.running or d.startup_remaining > 0
		slots[2] = _command("ABORT" if d.startup_remaining > 0 else ("STOP" if d.running else "START"), "stop" if active else "start")
	if section in ["geo", "diesel"]:
		slots[8] = _command("START AUX", "related_aux")
	if section in ["geo", "diesel", "storage"]:
		slots[9] = _command("POWER MGT", "related_policy")
	if d.id == "PV-CTRL":
		slots[4] = _command("TO BAT-A", "solar_a")
		slots[5] = _command("TO BAT-B", "solar_b")
		slots[6] = _command("DC OFF", "solar_off")
	elif d.id == "BT-01":
		slots[3] = _command("OPEN TIE" if d.commanded_closed else "CLOSE TIE", "open" if d.commanded_closed else "close")
	elif not String(d.id).begins_with("BUS-"):
		var commanded: bool = d.get("commanded_closed", d.connected)
		slots[3] = _command("OPEN" if commanded else "CLOSE", "open" if commanded else "close")
	return slots

func _command(caption: String, action: String) -> Dictionary:
	return {"caption": caption, "action": action, "target": selected_id}

func show_result(result: Dictionary) -> void:
	_result.text = result.message
	_result.add_theme_color_override("font_color", Palettes.color(palette_id, "accent" if result.accepted and not result.get("position_mismatch", false) else "warning"))


# A dedicated graphical instrument for the three currently modeled electrical
# groups. No timers, model writes or hidden machinery state; geometry and
# command hit areas share a single virtual coordinate system.
class EquipmentDiagram extends Control:
	signal selection_requested(target: String)
	signal operation_requested(action: String, target: String)
	const BASE := Vector2(480, 350)
	var palette: String
	var kind: String
	var selected := ""
	var readings: Dictionary = {}
	var _key: Array = []
	var _pressed: Dictionary = {}
	var _hover := ""
	var ink: Color
	var dim: Color
	var accent: Color
	var border: Color
	var warn: Color
	var font: Font

	func _init(id: String, category: String) -> void:
		palette = id
		kind = category
		mouse_filter = Control.MOUSE_FILTER_STOP
		clip_contents = true

	func _ready() -> void:
		resized.connect(queue_redraw)
		mouse_exited.connect(_clear_pointer)

	# Compare the displayed captions and discrete states. Only the meter
	# invalidation key ignores movement below one sixteenth of a screen
	# pixel; the painter and command path retain the exact readings.
	func _span_key(fraction: float, width: float) -> Array:
		var clamped := clampf(fraction, -1.0, 1.0)
		var pixels := width * _scale() * (absf(get_screen_transform().get_scale().x) if is_inside_tree() else 1.0)
		return [signf(clamped), absf(clamped) >= 1.0, roundi(clamped * pixels * 16.0)]

	func _visual_signature(snapshot: Dictionary, selection: String) -> Array:
		var key: Array = [selection]
		match kind:
			"storage":
				key.append_array([snapshot.buses.A.energized, snapshot.buses.B.energized])
				for bank in snapshot.banks:
					key.append([bank.id, bank.bus, bank.connected, bank.status, bank.get("commanded_closed", bank.connected), bank.get("position_mismatch", false), bank.get("service_condition", "") == "WELD REPORTED",
						_span_key(bank.soc, 191.0), bank.reserve_pct, bank.target_pct,
						"%.1f/%.2f/%.0f" % [bank.soc * 100.0, bank.stored_kwh, bank.capacity_kwh],
						_kw(bank.ac_charge_kw), _kw(bank.discharge_kw), _kw(bank.solar_charge_kw),
						bank.ac_charge_kw > 0.000001, bank.discharge_kw > 0.000001, bank.solar_charge_kw > 0.000001,
						"%+.2f" % bank.storage_power_kw])
			"solar":
				key.append_array([snapshot.solar_target, _kw(snapshot.solar_available_kw),
					_kw(snapshot.solar_output_kw), _kw(snapshot.solar_curtailed_kw),
					"%.0f" % (snapshot.solar_factor * 100.0), snapshot.solar_output_kw > 0.000001])
				for panel in snapshot.panels:
					key.append([panel.id, panel.connected, panel.status, panel.health < 1.0, panel.get("commanded_closed", panel.connected), panel.get("position_mismatch", false), panel.get("service_condition", ""),
						_kw(panel.output_kw), _kw(panel.available_kw), panel.output_kw > 0.000001])
			"switchgear":
				for bus in ["A", "B"]:
					var b: Dictionary = snapshot.buses[bus]
					key.append([b.energized, b.unserved_kw > 0.000001,
						"%.1f/%.1f/%.1f/%.1f/%.1f" % [b.generation_kw, b.demand_kw, b.served_kw, b.unserved_kw, b.generation_headroom_kw]])
				var tie: Dictionary = snapshot.tie
				key.append([tie.closed, tie.commanded_closed, tie.get("position_mismatch", false), tie.get("service_condition", ""), "%+.1f" % tie.power_kw, "%.0f" % tie.capacity_kw,
					_span_key(tie.power_kw / maxf(tie.capacity_kw, 0.001), 216.0),
					0 if absf(tie.power_kw) < 0.000001 else signf(tie.power_kw)])
		return key

	func refresh(snapshot: Dictionary, selection: String) -> void:
		var key := _visual_signature(snapshot, selection)
		if not readings.is_empty() and _pressed.get("action") in ["open", "close"]:
			if _pressed.get("target") == "BT-01" and readings.tie.commanded_closed != snapshot.tie.commanded_closed:
				_pressed = {}
			elif kind in ["solar", "storage"]:
				var target: String = _pressed.get("target", "")
				var group := "panels" if kind == "solar" else "banks"
				for record in snapshot[group]:
					if record.id == target:
						if _pressed.action != ("open" if record.get("commanded_closed", record.connected) else "close"):
							_pressed = {}
						break
		readings = snapshot
		selected = selection
		if key != _key:
			_key = key
			queue_redraw()

	func _scale() -> float:
		return minf(size.x / BASE.x, size.y / BASE.y)

	func _origin() -> Vector2:
		return (size - BASE * _scale()) * 0.5

	func _text(x: float, y: float, value: String, px: int = 13, color: Color = Color.WHITE) -> void:
		draw_string(font, Vector2(x, y), value, HORIZONTAL_ALIGNMENT_LEFT, -1, px, ink if color == Color.WHITE else color)

	func _center(x: float, y: float, value: String, px: int = 13, color: Color = Color.WHITE) -> void:
		var width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		_text(x - width * 0.5, y, value, px, color)

	func _region(rect: Rect2, id: String, action: String, label: String) -> Dictionary:
		return {"rect": rect, "target": id, "action": action, "label": label, "key": id + "/" + action}

	func _regions() -> Array[Dictionary]:
		var result: Array[Dictionary] = []
		if readings.is_empty():
			return result
		match kind:
			"storage":
				for i in range(readings.banks.size()):
					var b: Dictionary = readings.banks[i]
					var x := 10.0 + i * 235.0
					var commanded: bool = b.get("commanded_closed", b.connected)
					result.append(_region(Rect2(x + 12, 55, 196, 46), b.id, "open" if commanded else "close", "OPEN AC" if commanded else "CLOSE AC"))
					result.append(_region(Rect2(x, 34, 225, 302), b.id, "select", b.id + " / INSPECT"))
			"solar":
				for i in range(readings.panels.size()):
					var p: Dictionary = readings.panels[i]
					var x := 80.0 + i * 160.0
					var commanded: bool = p.get("commanded_closed", p.connected)
					result.append(_region(Rect2(x - 36, 119, 72, 43), p.id, "open" if commanded else "close", "OPEN DC" if commanded else "CLOSE DC"))
					result.append(_region(Rect2(x - 68, 26, 136, 91), p.id, "select", p.id + " / INSPECT"))
				result.append(_region(Rect2(66, 187, 348, 60), "PV-CTRL", "select", "PV-CTRL / INSPECT"))
				for i in range(3):
					var route: String = ["BAT-A", "", "BAT-B"][i]
					var action: String = ["solar_a", "solar_off", "solar_b"][i]
					result.append(_region(Rect2(10 + i * 160, 283, 140, 44), "PV-CTRL", action, "OFF" if route.is_empty() else route))
			"switchgear":
				for i in range(2):
					var bus: String = ["A", "B"][i]
					result.append(_region(Rect2(8 + i * 294, 30, 170, 190), "BUS-" + bus, "select", "BUS-" + bus + " / INSPECT"))
				result.append(_region(Rect2(181, 88, 118, 76), "BT-01", "open" if readings.tie.commanded_closed else "close", "OPEN TIE" if readings.tie.commanded_closed else "CLOSE TIE"))
				result.append(_region(Rect2(181, 30, 118, 48), "BT-01", "select", "BT-01 / INSPECT"))
		return result

	func _at(pos: Vector2) -> Dictionary:
		var scale := _scale()
		if scale <= 0.0:
			return {}
		var point := (pos - _origin()) / scale
		for region in _regions():
			if region.rect.has_point(point):
				return region
		return {}

	func _clear_pointer() -> void:
		_pressed.clear()
		_hover = ""
		mouse_default_cursor_shape = Control.CURSOR_ARROW
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			var region := _at(event.position)
			var key: String = region.get("key", "")
			mouse_default_cursor_shape = Control.CURSOR_ARROW if key.is_empty() else Control.CURSOR_POINTING_HAND
			if key != _hover:
				_hover = key
				queue_redraw()
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			var region := _at(event.position)
			if event.pressed:
				_pressed = region
			else:
				var execute := not region.is_empty() and region == _pressed
				_pressed = {}
				if execute:
					if region.action == "select":
						selection_requested.emit(region.target)
					else:
						operation_requested.emit(region.action, region.target)
			accept_event()

	func _draw() -> void:
		if readings.is_empty() or _scale() <= 0.0:
			return
		# Resize and hover repaints can also publish the latest visible state.
		_key = _visual_signature(readings, selected)
		font = get_theme_default_font()
		ink = Palettes.color(palette, "text_bright")
		dim = Palettes.color(palette, "muted")
		accent = Palettes.color(palette, "accent")
		border = Palettes.color(palette, "border")
		warn = Palettes.color(palette, "warning")
		draw_set_transform(_origin(), 0.0, Vector2.ONE * _scale())
		match kind:
			"storage":
				_draw_storage()
			"solar":
				_draw_solar()
			"switchgear":
				_draw_switchgear()
		draw_set_transform(Vector2.ZERO)

	func _frame(rect: Rect2, id: String, hot: bool = false) -> void:
		draw_rect(rect, Palettes.color(palette, "panel_alt" if hot else "panel"))
		draw_rect(rect, accent if selected == id or hot else border, false, 1.5 if selected == id else 1.0)

	func _contact(x: float, y: float, closed: bool, left_active: bool, right_active: bool, id: String, width: float = 54.0, command: Variant = null, fault: bool = false) -> void:
		var left_color := accent if left_active else dim
		var right_color := accent if right_active else dim
		var hot := _hover == id + ("/open" if (closed if command == null else bool(command)) else "/close")
		if hot:
			draw_rect(Rect2(x - width * 0.5 - 7, y - 18, width + 14, 36), Palettes.color(palette, "active_bg"))
		draw_line(Vector2(x - width * 0.5, y), Vector2(x - 15, y), left_color, 2)
		draw_line(Vector2(x + 15, y), Vector2(x + width * 0.5, y), right_color, 2)
		draw_circle(Vector2(x - 15, y), 2.5, left_color)
		draw_circle(Vector2(x + 15, y), 2.5, right_color)
		draw_line(Vector2(x - 15, y), Vector2(x + 15, y if closed else y - 13), warn if fault else (ink if hot else left_color), 2)

	func _arrow(point: Vector2, direction: Vector2, color: Color) -> void:
		var side := direction.orthogonal()
		draw_line(point - direction * 7 + side * 4, point, color, 2)
		draw_line(point - direction * 7 - side * 4, point, color, 2)

	func _meter(rect: Rect2, value: float, reserve: float = -1.0, target: float = -1.0) -> void:
		draw_rect(rect, Palettes.color(palette, "background"))
		# Inset solid segments leave the heavier frame visually independent.
		var inner := rect.grow(-5.0)
		var step := inner.size.x / 18.0
		for i in range(18):
			var cell := Rect2(inner.position + Vector2(i * step + 1.0, 0), Vector2(maxf(0.0, step - 2.0), inner.size.y))
			draw_rect(cell, Palettes.color(palette, "panel_alt"))
			var fraction := clampf(value * 18.0 - i, 0.0, 1.0)
			if fraction > 0.0:
				draw_rect(Rect2(cell.position, Vector2(cell.size.x * fraction, cell.size.y)), accent)
		if reserve > 0.0:
			var limit := clampf(reserve, 0.0, 1.0) * inner.size.x
			for i in range(ceili(limit / 7.0)):
				var x := float(i) * 7.0
				var length := minf(minf(10.0, limit - x), inner.size.y)
				draw_line(inner.position + Vector2(x, inner.size.y), inner.position + Vector2(x + length, inner.size.y - length), warn)
			draw_line(inner.position + Vector2(limit, 0), inner.position + Vector2(limit, inner.size.y), warn, 2)
		if target >= 0:
			var x := inner.position.x + clampf(target, 0.0, 1.0) * inner.size.x
			draw_line(Vector2(x, inner.position.y - 2), Vector2(x, inner.end.y + 2), ink, 2)
		draw_rect(rect, Palettes.color(palette, "border_bright"), false, 2.0)

	func _kw(value: float) -> String:
		return "%.0f W" % (value * 1000.0) if absf(value) < 1.0 else "%.2f kW" % value

	func _draw_storage() -> void:
		_text(10, 18, "// BANKS / AC CONVERSION / DC INPUT", 13, accent)
		for i in range(readings.banks.size()):
			var b: Dictionary = readings.banks[i]
			var x := 10.0 + i * 235.0
			_frame(Rect2(x, 34, 225, 302), b.id, _hover == b.id + "/select")
			_text(x + 10, 52, b.id + (" / PRIMARY" if i == 0 else " / BACKUP"), 14)
			var live: bool = readings.buses[b.bus].energized
			var mismatch: bool = b.get("position_mismatch", false)
			var diagnosed: bool = b.get("service_condition", "") == "WELD REPORTED"
			_contact(x + 112, 77, b.connected, live, live and b.connected, b.id, 132, b.get("commanded_closed", b.connected), mismatch or diagnosed)
			if b.ac_charge_kw > 0.000001:
				_arrow(Vector2(x + 148, 68), Vector2.RIGHT, accent)
			elif b.discharge_kw > 0.000001:
				_arrow(Vector2(x + 76, 68), Vector2.LEFT, accent)
			_center(x + 112, 100, "BUS %s / %s / %s" % [b.bus, "CL" if b.connected else "OP", "LIVE" if live else "DEAD"], 11, accent if live else dim)
			_center(x + 112, 121, b.status + (" / MISMATCH" if mismatch else (" / WELD" if diagnosed else "")), 11 if mismatch or diagnosed else 12, warn if mismatch or diagnosed else ink)
			_meter(Rect2(x + 12, 136, 201, 40), b.soc, b.reserve_pct / 100.0, b.target_pct / 100.0)
			_text(x + 12, 199, "%.1f%%" % (b.soc * 100.0), 22)
			_text(x + 12, 218, "%.2f / %.0f kWh" % [b.stored_kwh, b.capacity_kwh], 13)
			_text(x + 12, 237, "RES %.0f%% / TGT %.0f%%" % [b.reserve_pct, b.target_pct], 12, dim)
			_text(x + 12, 258, "AC IN  " + _kw(b.ac_charge_kw), 13)
			_text(x + 12, 275, "AC OUT " + _kw(b.discharge_kw), 13)
			_text(x + 12, 292, "PV IN  " + _kw(b.solar_charge_kw), 13, accent if b.solar_charge_kw > 0.000001 else dim)
			_text(x + 12, 319, "NET STORED %+.2f kW" % b.storage_power_kw, 13)

	func _draw_solar() -> void:
		_text(10, 18, "// ARRAY / IRRADIANCE %.0f%%" % (readings.solar_factor * 100.0), 13, accent)
		for i in range(readings.panels.size()):
			var p: Dictionary = readings.panels[i]
			var x := 80.0 + i * 160.0
			_frame(Rect2(x - 68, 26, 136, 91), p.id, _hover == p.id + "/select")
			var color := warn if p.health < 1.0 else (accent if p.output_kw > 0.000001 else dim)
			draw_rect(Rect2(x - 34, 35, 68, 28), color, false)
			for col in range(1, 4):
				draw_line(Vector2(x - 34 + 17 * col, 35), Vector2(x - 34 + 17 * col, 63), color)
			draw_line(Vector2(x - 34, 49), Vector2(x + 34, 49), color)
			_center(x, 78, p.id, 13)
			_center(x, 94, p.status, 11, color)
			_center(x, 109, _kw(p.output_kw) + " / " + _kw(p.available_kw), 11)
			var mismatch: bool = p.get("position_mismatch", false)
			var diagnosed: bool = p.get("service_condition", "") == "WELD REPORTED"
			_contact(x, 136, p.connected, p.output_kw > 0.000001, p.output_kw > 0.000001, p.id, 54.0, p.get("commanded_closed", p.connected), mismatch or diagnosed)
			var contact_caption := "DC " + ("CL" if p.connected else "OP")
			if mismatch or diagnosed:
				contact_caption += " / " + ("MISMATCH" if mismatch else "WELD")
			_center(x, 157, contact_caption, 10 if mismatch or diagnosed else 11, warn if mismatch or diagnosed else ink)
			draw_line(Vector2(x, 162), Vector2(x, 176), color)
		draw_line(Vector2(80, 176), Vector2(400, 176), accent if readings.solar_output_kw > 0.000001 else dim, 2)
		draw_line(Vector2(240, 176), Vector2(240, 187), dim)
		_frame(Rect2(66, 187, 348, 60), "PV-CTRL", _hover == "PV-CTRL/select")
		_center(240, 203, "PV-CTRL / " + _kw(readings.solar_output_kw) + " OUT", 14)
		_center(240, 220, "AVAIL " + _kw(readings.solar_available_kw) + " / CURTAIL " + _kw(readings.solar_curtailed_kw), 12)
		var local: bool = String(readings.solar_target).begins_with("AUX-")
		_center(240, 238, "TARGET " + ("OFF" if readings.solar_target.is_empty() else readings.solar_target) + (" / AUX POWER" if local else ""), 12, accent)
		# The displayed DC destinations are mutually exclusive; OFF is a
		# command, not a physical circuit. Only the selected branch connects.
		for i: int in [0, 2]:
			var x: float = 80.0 + i * 160.0
			var target: String = "BAT-A" if i == 0 else "BAT-B"
			var active: bool = readings.solar_target == target
			var color := accent if active and readings.solar_output_kw > 0.000001 else dim
			draw_line(Vector2(x, 267), Vector2(x, 283), color)
			if active:
				draw_line(Vector2(240, 247), Vector2(240, 267), color, 2)
				draw_line(Vector2(240, 267), Vector2(x, 267), color, 2)
				if readings.solar_output_kw > 0.000001:
					_arrow(Vector2(x, 282), Vector2.DOWN, color)
			else:
				draw_line(Vector2(x, 267), Vector2(x + (12.0 if i == 0 else -12.0), 260), dim)
		for i in range(3):
			var route: String = ["BAT-A", "", "BAT-B"][i]
			var action: String = ["solar_a", "solar_off", "solar_b"][i]
			var rect := Rect2(10 + i * 160, 283, 140, 44)
			var active: bool = readings.solar_target == route
			var hot := _hover == "PV-CTRL/" + action
			draw_rect(rect, Palettes.color(palette, "active_bg" if active or hot else "panel"))
			draw_rect(rect, accent if active or hot else border, false)
			_center(rect.get_center().x, 301, "OFF" if route.is_empty() else route, 14)
			_center(rect.get_center().x, 318, "SELECTED" if active else "SELECT >", 11, accent if active else dim)

	func _draw_switchgear() -> void:
		_text(10, 18, "// AC BUS COUPLING / BT-01", 13, accent)
		var tie: Dictionary = readings.tie
		for i in range(2):
			var bus: String = ["A", "B"][i]
			var b: Dictionary = readings.buses[bus]
			var x := 8.0 + i * 294.0
			var id := "BUS-" + bus
			var color := accent if b.energized else dim
			_frame(Rect2(x, 30, 170, 190), id, _hover == id + "/select")
			_text(x + 9, 52, id + " >", 16)
			_text(x + 9, 73, "LIVE" if b.energized else "DEAD", 13, color)
			draw_line(Vector2(x + 9, 119), Vector2(x + 161, 119), color, 3)
			_text(x + 9, 103, "GEN %.1f kW" % b.generation_kw, 12)
			_text(x + 9, 142, "REQ %.1f kW" % b.demand_kw, 12)
			_text(x + 9, 160, "DEL %.1f kW" % b.served_kw, 12)
			_text(x + 9, 178, "UNS %.1f kW" % b.unserved_kw, 12, warn if b.unserved_kw > 0.000001 else dim)
			_text(x + 9, 201, "SPARE %.1f kW" % b.generation_headroom_kw, 12)
		_frame(Rect2(181, 30, 118, 48), "BT-01", _hover == "BT-01/select")
		_center(240, 49, "BT-01 >", 14)
		var mismatch: bool = tie.get("position_mismatch", false)
		var diagnosed: bool = tie.get("service_condition", "") == "WELD REPORTED"
		_center(240, 67, "CLOSED" if tie.closed else "OPEN", 12, warn if mismatch or diagnosed else ink)
		if mismatch or diagnosed:
			_center(240, 84, "POS MISMATCH" if mismatch else "WELD REPORTED", 10, warn)
		draw_line(Vector2(169, 119), Vector2(192, 119), accent if readings.buses.A.energized else dim, 2)
		draw_line(Vector2(288, 119), Vector2(311, 119), accent if readings.buses.B.energized else dim, 2)
		_contact(240, 119, tie.closed, readings.buses.A.energized, readings.buses.B.energized, "BT-01", 96)
		_center(240, 151, "OPEN >" if tie.commanded_closed else "CLOSE >", 11)
		_center(240, 192, "%+.1f kW" % tie.power_kw, 14)
		_center(240, 244, "TIE TRANSFER / %.0f kW RATED" % tie.capacity_kw, 13)
		var rect := Rect2(24, 264, 432, 24)
		draw_rect(rect, Palettes.color(palette, "background"))
		var span := clampf(tie.power_kw / maxf(tie.capacity_kw, 0.001), -1.0, 1.0) * rect.size.x * 0.5
		draw_rect(Rect2(240 + minf(span, 0.0), rect.position.y + 2, absf(span), rect.size.y - 4), accent)
		draw_rect(rect, border, false)
		draw_line(Vector2(240, 259), Vector2(240, 293), ink, 2)
		_text(24, 308, "B TO A", 12, dim)
		_center(240, 308, "0", 12, dim)
		_text(402, 308, "A TO B", 12, dim)
		_center(240, 331, "NO TRANSFER" if absf(tie.power_kw) < 0.000001 else ("A > B" if tie.power_kw > 0.0 else "B > A"), 13)
