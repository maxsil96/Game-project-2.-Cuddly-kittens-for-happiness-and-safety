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
	_label(list, "// EQUIPMENT REGISTER", 13, "accent")
	_register = VBoxContainer.new()
	_register.add_theme_constant_override("separation", 6)
	list.add_child(_register)
	var right := PanelContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.35
	body.add_child(right)
	var detail := VBoxContainer.new()
	detail.add_theme_constant_override("separation", 6)
	right.add_child(detail)
	_label(detail, "// SELECTED EQUIPMENT", 13, "accent")
	_selected_title = _label(detail, "", 22, "text_bright")
	_status = _label(detail, "", 14, "accent")
	_detail = _label(detail, "", 15, "text_bright")
	_detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_instructions = _label(detail, "", 12, "muted")
	_instructions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var operations := HBoxContainer.new()
	detail.add_child(operations)
	for slot in [2, 3, 4, 5, 6]:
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
	if section == "storage":
		return "%s / %.1f%%" % [d.status, d.soc * 100.0]
	if section in ["geo", "diesel"]:
		var operation := Diagnostics.generator_operation(d)
		var condition := Diagnostics.equipment_condition(d, _snapshot.geothermal_factor if section == "geo" else 1.0)
		return "%s %s / %s / %s" % [Diagnostics.operation_glyph(operation), operation, Diagnostics.glyph(Diagnostics.severity_for(condition)), "CL" if d.connected else "OP"]
	if section == "solar":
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
		"storage":
			lines = ["AC FEEDER       BUS %s / %s" % [d.bus, "CLOSED" if d.connected else "OPEN"],
				"STORED ENERGY   %.2f / %.0f kWh" % [d.stored_kwh, d.capacity_kwh],
				"NET STORED      %+7.2f kW" % d.storage_power_kw,
				"AC CHARGE       %7.2f kW" % d.ac_charge_kw,
				"PV INPUT        %7.2f kW" % d.solar_charge_kw,
				"AC OUTPUT       %7.2f kW" % d.discharge_kw,
				"LIMIT IN / OUT  %.0f / %.0f kW" % [d.charge_limit_kw, d.discharge_limit_kw],
				"RESERVE/TARGET  %.0f / %.0f%%" % [d.reserve_pct, d.target_pct]]
			guidance = "POWER MGT adjusts reserve, target, limits and AC charging permission. PV can feed an isolated bank."
		"switchgear":
			if d.id == "BT-01":
				lines = ["TERMINALS       %s / %s" % [d.from, d.to],
					"CONTACT         %s" % _row_status(d),
					"TRANSFER        %+7.1f kW" % d.power_kw,
					"RATED TRANSFER  %7.1f kW" % d.capacity_kw,
					"BUS A           %s" % ("LIVE" if _snapshot.buses.A.energized else "DEAD"),
					"BUS B           %s" % ("LIVE" if _snapshot.buses.B.energized else "DEAD")]
				guidance = "Positive transfer is A to B. Opening the tie isolates the two buses."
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
	_detail.text = "\n".join(PackedStringArray(lines))
	_instructions.text = guidance
	var warning: bool = d.get("status", "") in ["FAULT", "FUEL EMPTY", "ABORTED"] or d.get("derated", false)
	if String(d.id).begins_with("BUS-"):
		warning = not d.energized or d.unserved_kw > 0.000001
	if d.has("health"):
		warning = warning or d.health < 1.0
	_status.add_theme_color_override("font_color", Palettes.color(palette_id, "warning" if warning else "accent"))
	_sync_operations()

func _sync_operations() -> void:
	var commands := command_slots()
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
		slots[3] = _command("OPEN TIE" if d.closed else "CLOSE TIE", "open" if d.closed else "close")
	elif not String(d.id).begins_with("BUS-"):
		slots[3] = _command("OPEN" if d.connected else "CLOSE", "open" if d.connected else "close")
	return slots

func _command(caption: String, action: String) -> Dictionary:
	return {"caption": caption, "action": action, "target": selected_id}

func show_result(result: Dictionary) -> void:
	_result.text = result.message
	_result.add_theme_color_override("font_color", Palettes.color(palette_id, "accent" if result.accepted else "warning"))
