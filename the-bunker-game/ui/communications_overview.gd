extends "res://ui/communications_page.gd"
## First graphical operations instrument; reuses the established equipment readings.
signal command_requested(command: Dictionary)
const ArtGeometry = preload("res://ui/comms_asset_geometry.gd")
const ART := {
	"satellite": preload("res://assets/illustrations/comms_satellite.svg"),
	"hf": preload("res://assets/illustrations/comms_hf.svg"),
	"vhf": preload("res://assets/illustrations/comms_vhf.svg"),
	"processor": preload("res://assets/illustrations/comms_processor.svg"),
}
const CANVAS := Vector2(960, 450)
const ANTENNAS := ["SAT-01", "SAT-02", "HF-01", "VHF-01"]
const RACKS := ["NET-01", "NET-02"]
const COLUMN_WIDTH := 240.0
const ANTENNA_STATUS_WIDTH := 196.0
const RACK_STACK_WIDTH := 86.0
var _holder: Control
var _canvas: Control
var _controls: Dictionary = {}
var _heat_labels: Dictionary = {}
var _predictions: Array = []
var _network_snapshot: Dictionary = {}
var _assignment := ""
var _explicitly_deselected := false
var _bank := 0
var _active_exchanges := 0
var _exchange_label: Label

func _ready() -> void:
	_holder = Control.new()
	_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_holder)
	_canvas = Control.new()
	_canvas.size = CANVAS
	_holder.add_child(_canvas)
	_canvas.draw.connect(_draw_diagram)
	_canvas.gui_input.connect(_diagram_input)
	_holder.gui_input.connect(_blank_workspace_input)
	_holder.resized.connect(_fit_canvas)
	_fit_canvas()
	_register = VBoxContainer.new()
	_register.hide()
	_canvas.add_child(_register)
	_summary = _placed_label(Rect2(8, 19, 230, 17), 11, "muted")
	_detail_title = _placed_label(Rect2(494, 307, 452, 19), 15, "text_bright")
	_status = _placed_label(Rect2(494, 326, 452, 15), 12, "accent")
	_power = _placed_label(Rect2(494, 341, 452, 15), 11, "text")
	# The original full POST instrument is retained as the EQUIP detail page.
	var hidden := VBoxContainer.new()
	hidden.hide()
	_canvas.add_child(hidden)
	_sequence = _label(hidden, "", 11, "text")
	_progress = ProgressBar.new()
	hidden.add_child(_progress)
	for i in range(5):
		_check_rows.append(_label(hidden, "", 11, "text"))
	_hf_detail = _detail_group()
	_hf_status = _label(_hf_detail, "", 11, "text_bright")
	_hf_config = _label(_hf_detail, "", 11, "text")
	_hf_signal = _label(_hf_detail, "", 11, "text")
	_hf_activity = _label(_hf_detail, "", 11, "text")
	_hf_record = _label(_hf_detail, "", 11, "muted")
	_sat_detail = _detail_group()
	_sat_status = _label(_sat_detail, "", 11, "text_bright")
	_sat_heat = _label(_sat_detail, "", 11, "text")
	_sat_pass = _label(_sat_detail, "", 11, "text")
	_exchange_label = _placed_label(Rect2(494, 418, 452, 15), 11, "accent")
	_result = _placed_label(Rect2(494, 433, 452, 15), 11, "muted")
	_result.text = "COMMAND CHANNEL READY"
	for id in ANTENNAS:
		var x := float(ANTENNAS.find(id)) * 240.0
		if id.begins_with("SAT"):
			_make_button_row(id, ["off", "anti", "deice"], 43, 64)
			_heat_labels[id] = _placed_label(Rect2(x+16, 67, 208, 14), 11, "text")
			_heat_labels[id].horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_make_button_row(id, ["target", "track", "connect", "power"], 241, 46)
			_make_button_row(id, ["assign", "download", "upload"], 266, 62)
		elif id == "HF-01":
			_make_button_row(id, ["channel", "connect", "power", "assign"], 241, 46)
			_make_button_row(id, ["query"], 266, 80)
		else:
			_make_button_row(id, ["power"], 241, 80)
	for id in RACKS:
		var x := float(RACKS.find(id))*COLUMN_WIDTH
		_make_button(id, "power", Rect2(x+8, 395, RACK_STACK_WIDTH, 23))

func _make_button_row(id: String, keys: Array, y: float, button_width: float) -> void:
	var gap := 4.0
	var width := keys.size()*button_width + (keys.size()-1)*gap
	var left := ANTENNAS.find(id)*COLUMN_WIDTH + (COLUMN_WIDTH-width)*0.5
	for i in range(keys.size()):
		_make_button(id, keys[i], Rect2(left+i*(button_width+gap), y, button_width, 23))

func _fit_canvas() -> void:
	var factor := minf(_holder.size.x / CANVAS.x, _holder.size.y / CANVAS.y)
	if factor <= 0.0:
		return
	_canvas.scale = Vector2.ONE * factor
	_canvas.position = (_holder.size - CANVAS * factor) * 0.5

func _placed_label(rect: Rect2, font_size: int, role: String) -> Label:
	var label := _label(_canvas, "", font_size, role)
	label.position = rect.position
	label.size = rect.size
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func _detail_group() -> VBoxContainer:
	var group := VBoxContainer.new()
	group.position = Vector2(494, 356)
	group.size = Vector2(452, 62)
	group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	group.add_theme_constant_override("separation", 0)
	_canvas.add_child(group)
	return group

# The shared theme has 8 px horizontal padding on each side. Compact
# local controls use smaller margins so captions cannot expand their bays.
func _compact_button(b: Button) -> void:
	b.clip_text = true
	for state in ["normal", "hover", "pressed", "disabled"]:
		var style: StyleBox = b.get_theme_stylebox(state)
		if style.content_margin_left != 3.0 or style.content_margin_top != 2.0:
			var compact := style.duplicate() as StyleBox
			compact.content_margin_left = 3.0
			compact.content_margin_right = 3.0
			compact.content_margin_top = 2.0
			compact.content_margin_bottom = 2.0
			b.add_theme_stylebox_override(state, compact)

func _make_button(id: String, key: String, rect: Rect2) -> void:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 10)
	_canvas.add_child(b)
	_compact_button(b)
	b.position = rect.position
	b.size = rect.size
	b.pressed.connect(_pointer_command.bind(b))
	_controls[id + "/" + key] = b

func _pointer_command(b: Button) -> void:
	if not b.disabled:
		var cmd: Dictionary = b.get_meta("command", {})
		if not cmd.is_empty():
			select_device(cmd.target)
			execute_command(cmd)

func _button(id: String, key: String, caption: String, domain: String, action: String, value: String, enabled: bool) -> void:
	var b: Button = _controls[id + "/" + key]
	b.text = caption
	b.disabled = not enabled or not _assignment.is_empty()
	b.set_meta("command", {"domain": domain, "action": action, "target": id, "value": value})
	b.tooltip_text = caption + " / " + id

func refresh(devices: Array[Dictionary], electrical: Dictionary, hf: Dictionary, scenario_now: int, satellite: Dictionary) -> void:
	_predictions = satellite.predictions
	super.refresh(devices, electrical, hf, scenario_now, satellite)
	_canvas.queue_redraw()

func refresh_network(snapshot: Dictionary) -> void:
	_network_snapshot = snapshot
	var active: Array[String] = []
	if _hf_snapshot.get("transfer", "") in ["TX REQUEST", "WAIT REPLY", "RX RESPONSE"]:
		active.append("HF " + str(_hf_snapshot.transfer))
	for id in _sat_snapshot:
		var data: Dictionary = _sat_snapshot[id].data
		if data.transfer in ["REQUEST", "TRANSFER", "WAIT ACK"]:
			active.append(id + " " + str(data.transfer))
	for txn in snapshot.get("pending", []):
		active.append(str(txn.uplink) + " " + str(txn.kind) + " " + str(txn.phase))
	_active_exchanges = active.size()
	_exchange_label.text = "EXCHANGES: " + ("NONE" if active.is_empty() else " / ".join(active))
	_exchange_label.tooltip_text = _exchange_label.text
	_canvas.queue_redraw()

func _sync_rows() -> void:
	super._sync_rows()
	for unit in _devices:
		var id: String = unit.id
		var row: Button = _rows[id]
		if row.get_parent() != _canvas:
			row.reparent(_canvas, false)
			row.add_theme_font_size_override("font_size", 11)
			row.alignment = HORIZONTAL_ALIGNMENT_CENTER
			row.custom_minimum_size = Vector2.ZERO
		# The parent register replaces the normal style when selection changes.
		_compact_button(row)
		var link := "--"
		if id == "HF-01":
			link = _link_status()
			if not _hf_snapshot.channel.is_empty():
				link = "CH " + str(_hf_snapshot.channel) + " / " + link
		elif _sat_snapshot.has(id):
			var sat: Dictionary = _sat_snapshot[id]
			link = str(sat.data.state) if sat.data.state != "IDLE" else str(sat.contact)
			if not sat.target.is_empty():
				link = str(sat.target) + " / " + link
		if id in ANTENNAS:
			row.text = "%s / %s\n%s" % [id, unit.operation_state, "LOCAL ONLY" if id == "VHF-01" else link]
			row.position = Vector2(ANTENNAS.find(id)*COLUMN_WIDTH+(COLUMN_WIDTH-ANTENNA_STATUS_WIDTH)*0.5, 204)
			row.size = Vector2(ANTENNA_STATUS_WIDTH, 35)
		else:
			row.add_theme_font_size_override("font_size", 10)
			var owner := _rack_owner(id)
			row.text = "%s\n%s\n%s" % [id, unit.operation_state, "FREE" if owner.is_empty() and unit.operation_state == "READY" else (owner if not owner.is_empty() else "UNAVAILABLE")]
			row.position = Vector2(8+RACKS.find(id)*COLUMN_WIDTH, 340)
			row.size = Vector2(RACK_STACK_WIDTH, 52)
		row.tooltip_text = row.text
	_update_buttons()
	var total := 0.0
	var supplied := 0.0
	for unit in _devices:
		var consumer: Dictionary = _consumers.get(unit.id, {})
		total += float(consumer.get("requested_kw", 0.0))
		supplied += float(consumer.get("delivered_kw", 0.0))
	for sat in _sat_snapshot.values():
		total += float(sat.heater_requested_kw)
		supplied += float(sat.heater_kw)
	_summary.text = "SUPPLY %.2f / %.2f kW" % [supplied, total]
	_canvas.queue_redraw()

func _update_detail() -> void:
	if selected_id.is_empty():
		_detail_title.text = "NO EQUIPMENT SELECTED"
		_status.text = ""
		_power.text = ""
		_power.tooltip_text = ""
		_hf_detail.hide()
		_sat_detail.hide()
		return
	super._update_detail()
	for group in [_hf_detail, _sat_detail]:
		for child in group.get_children():
			if child is Label:
				child.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				child.tooltip_text = child.text
	_power.tooltip_text = _power.text
	if _sat_snapshot.has(selected_id):
		var data: Dictionary = _sat_snapshot[selected_id].data
		if data.transfer in ["REQUEST", "TRANSFER", "WAIT ACK"]:
			_sat_pass.text = "DATA %s / %s" % [data.direction, data.transfer]
			if data.total > 0:
				_sat_pass.text += " %d/%d B" % [data.bytes, data.total]

func _update_buttons() -> void:
	for unit in _devices:
		var id: String = unit.id
		var stopping: bool = unit.run_requested
		_button(id, "power", "STOP" if stopping else "START", "equipment", "stop" if stopping else "start", "", unit.power_requested if stopping else not unit.run_requested)
		if _sat_snapshot.has(id):
			var s: Dictionary = _sat_snapshot[id]
			var data: Dictionary = s.data
			for i in range(3):
				var mode: String = ["OFF", "ANTI-ICE", "DE-ICE"][i]
				_button(id, ["off", "anti", "deice"][i], mode, "satellite", "heater", mode, mode != s.heater_mode)
			_heat_labels[id].text = "%s %.1f / %.1f kW" % [s.heater_mode, s.heater_kw, s.heater_requested_kw]
			var target := ""
			var targets: Array[String] = []
			for prediction in _predictions:
				targets.append(prediction.id)
			if not targets.is_empty():
				target = targets[posmod(targets.find(s.target)+1, targets.size())]
			_button(id, "target", target if not target.is_empty() else "TARGET", "satellite", "target", target, not target.is_empty() and target != s.target and not s.track_requested and not data.active)
			_button(id, "track", "HOLD" if s.track_requested else "TRACK", "satellite", "hold" if s.track_requested else "track", "", not s.target.is_empty())
			_button(id, "connect", "DROP" if data.active else "CONN", "data", "disconnect" if data.active else "connect", "", data.active or data.can_connect)
			_button(id, "assign", "ASSIGN", "local", "assign", "", not data.active)
			_button(id, "download", "GET EPH", "data", "download", "", data.can_transfer)
			_button(id, "upload", "SEND DIAG", "data", "upload", "", data.can_transfer)
		elif id == "HF-01":
			var h := _hf_snapshot
			_button(id, "channel", "CH " + ("B" if h.channel == "A" else "A"), "hf", "channel", "B" if h.channel == "A" else "A", not h.active)
			_button(id, "connect", "DROP" if h.active else "CONN", "hf", "disconnect" if h.active else "connect", "", h.active or h.can_connect)
			_button(id, "assign", "ASSIGN", "local", "assign", "", not h.active)
			_button(id, "query", "QUERY", "hf", "query", "", h.can_query)

func _rack_owner(id: String) -> String:
	if _hf_snapshot.get("active", false) and _hf_snapshot.get("rack", "") == id:
		return "HF-01"
	for terminal in _sat_snapshot:
		var data: Dictionary = _sat_snapshot[terminal].data
		if data.active and data.rack == id:
			return terminal
	return ""

func _kind(id: String) -> String:
	if id in RACKS:
		return "processor"
	if id.begins_with("SAT"):
		return "satellite"
	return "hf" if id == "HF-01" else "vhf"

func _art_rect(id: String) -> Rect2:
	if id in RACKS:
		return Rect2(76+240*RACKS.find(id), 317, 128, 128)
	return Rect2(52+240*ANTENNAS.find(id), 77, 136, 136)

func _fitted_art(id: String) -> Rect2:
	var rect := _art_rect(id)
	var dims: Array = ArtGeometry.GEOMETRY[_kind(id)]["size"]
	var source := Vector2(dims[0], dims[1])
	var scaled := source * minf(rect.size.x/source.x, rect.size.y/source.y)
	return Rect2(rect.get_center()-scaled*0.5, scaled)

func _point(id: String, xy: Array) -> Vector2:
	var rect := _fitted_art(id)
	var dims: Array = ArtGeometry.GEOMETRY[_kind(id)]["size"]
	return rect.position + Vector2(float(xy[0])/dims[0], float(xy[1])/dims[1]) * rect.size

func _anchor(id: String, role: String) -> Vector2:
	return _point(id, ArtGeometry.GEOMETRY[_kind(id)].anchors[role])

func _region(id: String, role: String) -> PackedVector2Array:
	var result := PackedVector2Array()
	for xy in ArtGeometry.GEOMETRY[_kind(id)].regions.get(role, []):
		result.append(_point(id, xy))
	return result

func _diagram_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT or not event.pressed:
		return
	for id in ANTENNAS + RACKS:
		var poly := _region(id, "selection_region")
		if (not poly.is_empty() and Geometry2D.is_point_in_polygon(event.position, poly)) or (poly.is_empty() and _fitted_art(id).has_point(event.position)):
			if not _assignment.is_empty():
				if id in RACKS:
					_assign_to(id)
			else:
				select_device(id)
				if event.double_click and id.begins_with("SAT"):
					_canvas.accept_event()
					command_requested.emit({"domain": "navigation", "action": "satellite", "target": id})
					return
			_canvas.accept_event()
			return
	_deselect()
	_canvas.accept_event()

func _blank_workspace_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_deselect()
		_holder.accept_event()

func _deselect() -> void:
	if not _assignment.is_empty():
		_cancel_assignment()
	_explicitly_deselected = true
	_bank = 0
	selected_id = ""
	_sync_rows()
	_update_detail()
	selection_changed.emit()

func _select_default_on_refresh() -> bool:
	return not _explicitly_deselected

func cycle_selection(direction: int) -> void:
	if selected_id.is_empty() and not _devices.is_empty():
		select_device(_devices[0 if direction > 0 else _devices.size()-1].id)
	else:
		super.cycle_selection(direction)

func select_device(id: String) -> void:
	if not _assignment.is_empty():
		if id in RACKS:
			_assign_to(id)
		return
	if id != selected_id:
		_bank = 0
	_explicitly_deselected = false
	super.select_device(id)

func execute_command(cmd: Dictionary) -> void:
	match cmd.action:
		"more":
			_bank = (_bank + 1) % (3 if selected_id.begins_with("SAT") else 2)
			_canvas.queue_redraw()
			selection_changed.emit()
		"assign":
			_assignment = cmd.target
			_update_buttons()
			_canvas.queue_redraw()
			selection_changed.emit()
		"assign_to":
			_assign_to(cmd.value)
		"cancel":
			_cancel_assignment()
		_:
			command_requested.emit(cmd)

func _assign_to(rack: String) -> void:
	if _assignment.is_empty():
		return
	var terminal := _assignment
	_cancel_assignment()
	command_requested.emit({"domain": "hf" if terminal == "HF-01" else "data", "action": "rack", "target": terminal, "value": rack})

func _cancel_assignment() -> void:
	_assignment = ""
	_update_buttons()
	_canvas.queue_redraw()
	selection_changed.emit()

func command_slots() -> Dictionary:
	if not _assignment.is_empty():
		return {0: {"caption":"NET-01", "action":"assign_to", "value":"NET-01"}, 1: {"caption":"NET-02", "action":"assign_to", "value":"NET-02"}, 7: {"caption":"CANCEL", "action":"cancel"}}
	var slots := super.command_slots()
	if selected_id.is_empty():
		return {0: {"caption":"PREV", "action":"prev"}, 1: {"caption":"NEXT", "action":"next"}, 8: {"caption":"NETWORK", "action":"network"}}
	slots.erase(4)
	slots.erase(5)
	slots[5] = {"caption": "EQUIP", "action": "equipment"}
	if selected_id == "HF-01" or selected_id.begins_with("SAT"):
		slots[9] = {"caption": "MORE", "action": "more"}
		if _bank == 0:
			_native_control(slots, 4, "assign")
		else:
			for i in range(2, 7):
				slots.erase(i)
			var keys: Array
			if selected_id == "HF-01":
				keys = ["channel", "connect", "assign", "query"]
			elif _bank == 1:
				keys = ["target", "track", "off", "anti", "deice"]
			else:
				keys = ["connect", "assign", "download", "upload"]
			for i in range(keys.size()):
				_native_control(slots, i+2, keys[i])
			if keys.size() < 5:
				slots[6] = {"caption": "HF LINK" if selected_id == "HF-01" else "SAT CTRL", "action": "hf_link" if selected_id == "HF-01" else "satellite"}
	return slots

func _native_control(slots: Dictionary, slot: int, key: String) -> void:
	var b: Button = _controls.get(selected_id + "/" + key)
	if b != null and not b.disabled:
		var cmd: Dictionary = b.get_meta("command").duplicate()
		cmd["caption"] = b.text
		slots[slot] = cmd

func _ink(role: String) -> Color:
	return Palettes.color(palette_id, role)

func _text_at(pos: Vector2, value: String, font_size: int, role: String) -> void:
	_canvas.draw_string(get_theme_default_font(), pos, value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, _ink(role))

func _draw_diagram() -> void:
	var frame := _ink("border")
	var bright := _ink("text_bright")
	var accent := _ink("accent")
	var warning := _ink("warning")
	var muted := _ink("muted")
	_text_at(Vector2(8, 17), "COMMUNICATIONS", 19, "text_bright")
	_canvas.draw_line(Vector2(0,38), Vector2(960,38), frame)
	var ready := 0
	var linked := 0
	var free := 0
	for u in _devices:
		if u.operation_state == "READY":
			ready += 1
			if u.id in RACKS and _rack_owner(u.id).is_empty():
				free += 1
	if _hf_snapshot.get("state", "") == "LINKED":
		linked += 1
	for s in _sat_snapshot.values():
		if s.data.state == "LINKED":
			linked += 1
	var values := ["%d/%d READY" % [ready,_devices.size()], "%d LINKED" % linked, "%d FREE" % free]
	for i in range(3):
		var x := 240.0+i*96
		_canvas.draw_rect(Rect2(x,2,96,33), frame, false)
		_text_at(Vector2(x+5,13), ["EQUIPMENT","LINK","PROCESSING"][i], 10, "muted")
		_text_at(Vector2(x+5,29), values[i], 12, "text")
	var next_aos: Dictionary = {}
	var next_los: Dictionary = {}
	for p in _predictions:
		if p.visible:
			if next_los.is_empty() or p.seconds_remaining < next_los.seconds_remaining:
				next_los = p
		elif next_aos.is_empty() or p.seconds_to_start < next_aos.seconds_to_start:
			next_aos = p
	for i in range(2):
		var p: Dictionary = next_aos if i==0 else next_los
		var x := 536.0+i*138
		_text_at(Vector2(x,13), "NEXT AOS / PRED" if i==0 else "NEXT LOS / PRED", 10, "muted")
		var seconds: int = p.get("seconds_to_start" if i==0 else "seconds_remaining",0)
		_text_at(Vector2(x,29), "--" if p.is_empty() else "%s %02d:%02d" % [p.id, seconds/60, seconds%60], 13, "text_bright")
	_text_at(Vector2(816,13), "ACTIVE EXCHANGES", 10, "muted")
	_text_at(Vector2(816,29), "%02d" % _active_exchanges, 15, "text_bright")
	for id in ["SAT-01", "SAT-02", "HF-01"]:
		var data: Dictionary = _hf_snapshot if id == "HF-01" else _sat_snapshot.get(id, {}).get("data", {})
		var rack: String = data.get("rack", "")
		if not rack in RACKS:
			continue
		var a := _anchor(id, "data_port")
		var b := _anchor(rack, "data_port")
		var x := float(ANTENNAS.find(id))*240.0+5.0
		var y := 293.0+float(ANTENNAS.find(id))*7.0
		var route := PackedVector2Array([a, Vector2(a.x,201), Vector2(x,201), Vector2(x,y), Vector2(b.x,y), b])
		if data.get("active", false):
			_canvas.draw_polyline(route, accent, 1.7, true)
		else:
			for i in range(route.size()-1):
				_canvas.draw_dashed_line(route[i],route[i+1],muted,1.0,5.0)
	for unit in _devices:
		var id: String = unit.id
		var kind := _kind(id)
		var tint := bright if unit.power_state == "POWERED" else muted
		_canvas.draw_texture_rect(ART[kind], _fitted_art(id), false, tint)
		if _sat_snapshot.has(id):
			var s: Dictionary = _sat_snapshot[id]
			if s.ice != null and float(s.ice) > 0.0:
				_canvas.draw_colored_polygon(_region(id,"ice_region"), Color(warning, 0.08 + 0.42*float(s.ice)))
			if s.ice_interlock == true or s.motion == "DRIVE FAULT":
				var region := _region(id,"drive_region")
				region.append(region[0])
				_canvas.draw_polyline(region,warning,1.5,true)
			if s.measurement.get("carrier",false):
				var a := _anchor(id,"rf_origin")
				var d := (_anchor(id,"rf_axis")-a).normalized()
				var side := d.orthogonal()*12.0
				_canvas.draw_colored_polygon(PackedVector2Array([a,a+d*33.0+side,a+d*33.0-side]),Color(accent,0.22))
		elif id == "HF-01" and _hf_snapshot.get("measurement",{}).get("carrier",false):
			_canvas.draw_arc(_anchor(id,"rf_origin"), 12, PI, TAU, 16, accent, 1.5, true)
		if id == selected_id or (not _assignment.is_empty() and id in RACKS):
			var poly := _region(id,"selection_region")
			if not poly.is_empty():
				poly.append(poly[0])
				_canvas.draw_polyline(poly,accent,1.3,true)
	_canvas.draw_rect(Rect2(486,291,470,158),frame,false)
	_text_at(Vector2(494,303), "INFORMATION REGISTER / " + ["OPS", "PREP" if selected_id.begins_with("SAT") else "LINK", "DATA"][_bank], 10, "muted")
	if not _assignment.is_empty():
		_text_at(Vector2(8,310),"ASSIGN "+_assignment+" / SELECT RACK OR CANCEL",11,"accent")
