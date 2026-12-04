extends "res://ui/logistics_page.gd"
## First live warehouse schematic. Fixed geometry, stock and telemetry
## overlays, two retained carriage glyphs, native target-bound hit controls.
## Only detached warehouse observations; no simulation access or frame clock.
signal equipment_command_requested(action: String, target: String)
const Model = preload("res://simulation/logistics/warehouse_system.gd")
const SERVICE := "logistics_warehouse"
const RACKS := [Rect2(280, 48, 190, 113), Rect2(490, 48, 190, 113),
	Rect2(280, 207, 190, 113), Rect2(490, 207, 190, 113)]
const STATIONS := [Rect2(12, 108, 108, 150), Rect2(840, 108, 108, 150)]
const DOCK_RECTS := [Rect2(149, 242, 108, 78), Rect2(703, 242, 108, 78)]
const PANELS := [Rect2(12, 336, 462, 94), Rect2(486, 336, 462, 94)]
const RAIL_Y := [173.0, 194.0]
const STATION_IDS := [Model.RECEIVING, Model.DISPATCH]
const CAR_RECT := Rect2(-23, -10, 46, 20)
var _readings: Dictionary = {}
var selected_id := ""
var hit_buttons: Dictionary = {}
var _hits: Dictionary = {}
var _command_targets: Dictionary = {}
var _structure: Node2D
var _stock_layer: Node2D
var _readout_layer: Node2D
var _selection_layer: Node2D
var _carriages: Array[Node2D] = []
var _carriage_keys: Array = [[], []]
var _stock_key: Array = []
var _feedback := ""
var _feedback_rejected := false
var _layout_key: Array = []

func _init(palette: String = "amber") -> void:
	super(palette, SERVICE, false)
	mouse_filter = Control.MOUSE_FILTER_STOP

func _ready() -> void:
	set_process(false)
	_structure = _layer("WarehouseStructure", _draw_structure)
	_stock_layer = _layer("WarehouseStock", _draw_stock)
	_readout_layer = _layer("WarehouseReadouts", _draw_readouts)
	for i in range(2):
		var carriage := _layer("Carriage%d" % (i + 1), _draw_carriage.bind(i))
		_carriages.append(carriage)
	_selection_layer = _layer("WarehouseSelection", _draw_selection)
	for i in range(4):
		_add_target(Model.RACK_IDS[i], RACKS[i])
	for i in range(2):
		_add_target(STATION_IDS[i], STATIONS[i])
		_add_target(Model.DOCKS[i], DOCK_RECTS[i])
		_add_target(Model.Inventory.HANDLERS[i], Rect2())
		# Fixed handler supervision header remains selectable when carriage
		# telemetry is unavailable. The moving target is a separate hit.
		_add_target("panel:" + Model.Inventory.HANDLERS[i], Rect2(PANELS[i].position, Vector2(220, 22)), Model.Inventory.HANDLERS[i])
		_add_command(Model.Inventory.HANDLERS[i], Rect2(PANELS[i].position + Vector2(248, 64), Vector2(99, 23)))
		_add_command(Model.DOCKS[i], Rect2(PANELS[i].position + Vector2(352, 64), Vector2(100, 23)))
	resized.connect(_layout)
	visibility_changed.connect(_warehouse_visibility)
	_layout()
	_sync_dynamic()

func _layer(layer_name: String, callback: Callable) -> Node2D:
	var layer := Node2D.new()
	layer.name = layer_name
	add_child(layer)
	# Carriages draw in local coordinates; other callbacks draw on the
	# corresponding retained logical canvas.
	layer.draw.connect(callback.bind(layer))
	return layer

func _add_target(key: String, rect: Rect2, target: String = "") -> void:
	var button := CommandButton.new()
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for style in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		var frame := StyleBoxFlat.new()
		frame.draw_center = false
		frame.border_color = _color("accent")
		frame.set_border_width_all(0 if style == "normal" else 2)
		button.add_theme_stylebox_override(style, frame)
	var id := key if target.is_empty() else target
	button.set_command_binding([SERVICE, id])
	button.command_pressed.connect(_select.bind(id))
	add_child(button)
	hit_buttons[key] = button
	_hits[key] = rect

func _add_command(id: String, rect: Rect2) -> void:
	var key := "command:" + id
	var button := CommandButton.new()
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", _font)
	button.add_theme_font_size_override("font_size", 11)
	button.command_pressed.connect(_command.bind(id))
	add_child(button)
	hit_buttons[key] = button
	_hits[key] = rect
	_command_targets[id] = button

func _layout() -> void:
	if not is_instance_valid(_structure):
		return
	var factor := maxf(0.001, minf(size.x / CANVAS.x, size.y / CANVAS.y))
	var offset := (size - CANVAS * factor) * 0.5
	var next: Array = [size, factor, offset]
	if next == _layout_key:
		return
	_layout_key = next
	_scale = factor
	_offset = offset
	for layer in [_structure, _stock_layer, _readout_layer, _selection_layer]:
		_set_layer_transform(layer, _offset, _scale)
	for button in hit_buttons.values():
		button.cancel_command_press()
	_sync_dynamic()
	_layout_hits()

func _layout_hits() -> void:
	for key in _hits:
		var button: Button = hit_buttons[key]
		var rect: Rect2 = _hits[key]
		var at := _offset + rect.position * _scale
		var extent := rect.size * _scale
		if button.position != at or button.size != extent:
			button.cancel_command_press()
			button.position = at
			button.size = extent
		if key.begins_with("command:"):
			var pixels := maxi(9, roundi(11.0 * _scale))
			if button.get_theme_font_size("font_size") != pixels:
				button.add_theme_font_size_override("font_size", pixels)

func _warehouse_visibility() -> void:
	for button in hit_buttons.values():
		button.cancel_command_press()
	if is_visible_in_tree():
		_sync_dynamic()

func _draw() -> void:
	pass # The base placeholder must never draw beneath the warehouse.

func refresh(readings: Dictionary) -> void:
	if readings == _readings:
		return
	_readings = readings.duplicate(true)
	if is_node_ready():
		_sync_dynamic()

func _equipment(id: String) -> Dictionary:
	return _readings.get("equipment", {}).get(id, {})

func _rack(index: int) -> Dictionary:
	var racks: Array = _readings.get("racks", [])
	return racks[index] if index < racks.size() else {}

# The 25 slots are graphic occupancy only, not actual material identities.
static func occupied_slots(stored: int, capacity: int, rack_index: int) -> Array:
	var result: Array = []
	var count := clampi(roundi(25.0 * float(stored) / float(maxi(1, capacity))), 0, 25)
	for slot in range(25):
		if (slot * 7 + rack_index * 3) % 25 < count:
			result.append(slot)
	return result

func _slot_rect(index: int, slot: int) -> Rect2:
	return Rect2(RACKS[index].position + Vector2(13 + (slot % 5) * 33, 25 + floori(float(slot) / 5.0) * 16), Vector2(29, 13))

static func _dock_position(index: int) -> Vector2:
	return DOCK_RECTS[index].position + Vector2(54, 51)

static func _station_position(index: int, outbound: bool) -> Vector2:
	return Vector2(821 if outbound else 139, RAIL_Y[index])

static func _rack_position(index: int, category: String) -> Vector2:
	var rack_index := Model.Inventory.CATEGORIES.find(category)
	return Vector2(RACKS[maxi(0, rack_index)].get_center().x, RAIL_Y[index])

# Presentation coordinates, not physical path/position authority. At idle
# show a parked carriage, otherwise interpolate the reported phase only.
static func carriage_position(index: int, entry: Dictionary) -> Vector2:
	var job: Dictionary = entry.get("job", {})
	if job.is_empty():
		return _dock_position(index)
	var inbound: bool = job.direction == Model.Inventory.INBOUND
	var source := _station_position(index, false) if inbound else _rack_position(index, job.category)
	var destination := _rack_position(index, job.category) if inbound else _station_position(index, true)
	var phase := clampf(1.0 - float(entry.remaining) / float(maxi(1, int(entry.duration))), 0.0, 1.0)
	if job.picked:
		return source.lerp(destination, phase)
	# The initial schematic abstracts off-rail positioning via the dock
	# branch; this does not assert a separately simulated return journey.
	var branch := Vector2(_dock_position(index).x, RAIL_Y[index])
	if phase < 0.35:
		return _dock_position(index).lerp(branch, phase / 0.35)
	return branch.lerp(source, (phase - 0.35) / 0.65)

func _sync_dynamic() -> void:
	if not is_instance_valid(_stock_layer):
		return
	var stock: Array = []
	for i in range(4):
		var rack := _rack(i)
		stock.append([rack.get("available", false), occupied_slots(int(rack.get("stored", 0)), int(rack.get("capacity", 100)), i)])
	if stock != _stock_key:
		_stock_key = stock
		_stock_layer.queue_redraw()
	_readout_layer.queue_redraw()
	_selection_layer.queue_redraw()
	for i in range(2):
		var id: String = Model.Inventory.HANDLERS[i]
		var entry := _equipment(id)
		var known: bool = entry.get("reporting", false)
		var job: Dictionary = entry.get("job", {})
		var key: Array = [known, job.get("picked", false), entry.get("status", "UNAVAILABLE")]
		var carriage := _carriages[i]
		var at := carriage_position(i, entry)
		_set_layer_transform(carriage, _offset + at * _scale, _scale)
		carriage.visible = known
		if key != _carriage_keys[i]:
			_carriage_keys[i] = key
			carriage.queue_redraw()
		var rect := Rect2(at + CAR_RECT.position - Vector2(3, 5), CAR_RECT.size + Vector2(6, 8))
		_hits[id] = rect
		var button: Button = hit_buttons[id]
		if button.visible != known:
			button.cancel_command_press()
			button.visible = known
			button.disabled = not known
	for id in _command_targets:
		var entry := _equipment(id)
		var enabled: bool = entry.get("enabled", false)
		var button: CommandButton = _command_targets[id]
		var action := "disable" if enabled else "enable"
		button.set_command_binding([SERVICE, id, action] if not entry.is_empty() else [])
		button.disabled = entry.is_empty()
		var caption := ("DOCK" if id in Model.DOCKS else "HANDLER") + (" OFF" if enabled else " ON")
		if button.text != caption:
			button.text = caption
	_layout_hits()

func _select(id: String) -> void:
	if not is_visible_in_tree() or id == selected_id:
		return
	selected_id = id
	_feedback = ""
	_selection_layer.queue_redraw()
	_readout_layer.queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_select("")
		accept_event()

func can_command(action: String, id: String) -> bool:
	var entry := _equipment(id)
	return is_visible_in_tree() and _command_targets.has(id) and not entry.is_empty() and action == ("disable" if entry.enabled else "enable")

func _command(id: String) -> void:
	var action := "disable" if _equipment(id).get("enabled", false) else "enable"
	if can_command(action, id):
		equipment_command_requested.emit(action, id)

func command_feedback(result: Dictionary) -> void:
	_feedback = str(result.get("message", ""))
	_feedback_rejected = not result.get("accepted", false)
	_readout_layer.queue_redraw()

func _rail(layer: Node2D, points: PackedVector2Array) -> void:
	for side in [-3.0, 3.0]:
		layer.draw_polyline(offset_rail(points, side), _color("border_bright"), 1.0, true)
	var marks := route_marks(points, 3.0, 12.0, 0.0)
	if not marks.is_empty():
		layer.draw_multiline(marks, _color("border"), 1.0, true)

func _draw_structure(layer: Node2D) -> void:
	_paint_caption(layer, Vector2(12, 27), "WAREHOUSE", 24, "text_bright")
	layer.draw_line(Vector2(8, 39), Vector2(952, 39), _color("border"))
	for rect in [Rect2(572, 1, 150, 34), Rect2(730, 1, 108, 34), Rect2(846, 1, 102, 34)]:
		_paint_frame(layer, rect)
	_paint_caption(layer, Vector2(580, 13), "STOCK TELEMETRY", 10, "muted")
	_paint_caption(layer, Vector2(738, 13), "ACTIVE WORK", 10, "muted")
	_paint_caption(layer, Vector2(854, 13), "MAINTENANCE", 10, "muted")
	for y in RAIL_Y:
		_rail(layer, PackedVector2Array([Vector2(120, y), Vector2(840, y)]))
	for i in range(2):
		var at := _dock_position(i)
		var x := at.x - 39.0 if i == 0 else at.x + 39.0
		_rail(layer, PackedVector2Array([Vector2(x, RAIL_Y[i]), Vector2(at.x, 233), at]))
	for i in range(4):
		var rect: Rect2 = RACKS[i]
		var x := rect.get_center().x
		layer.draw_line(Vector2(x, rect.end.y if i < 2 else rect.position.y), Vector2(x, RAIL_Y[0] if i < 2 else RAIL_Y[1]), _color("border_bright"), 2.0, true)
		_paint_frame(layer, rect)
		for slot in range(25):
			layer.draw_rect(_slot_rect(i, slot), _color("border"), false, 1.0)
		for row in range(5):
			var y := rect.position.y + 39 + row * 16
			layer.draw_line(Vector2(rect.position.x + 9, y), Vector2(rect.end.x - 9, y), _color("border_bright"), 1.0)
	for i in range(2):
		var rect: Rect2 = STATIONS[i]
		_paint_frame(layer, rect)
		_paint_center(layer, rect.position + Vector2(54, 17), "RECEIVING" if i == 0 else "DISPATCH", 13, "text_bright")
		for slot in range(10):
			layer.draw_rect(Rect2(rect.position + Vector2(25 + (slot % 2) * 30, 43 + floori(float(slot) / 2.0) * 15), Vector2(25, 12)), _color("border"), false, 1.0)
		rect = DOCK_RECTS[i]
		_paint_frame(layer, rect)
		_paint_center(layer, rect.position + Vector2(54, 16), "DOCK %02d" % (i + 1), 13, "text_bright")
		var p := rect.position
		layer.draw_polyline(PackedVector2Array([p + Vector2(9, 64), p + Vector2(9, 23), p + Vector2(99, 23), p + Vector2(99, 64)]), _color("border_bright"), 2.0, true)
		for side in [0, 1]:
			var x := 17 if side == 0 else 91
			var reach := 32 if side == 0 else 76
			layer.draw_line(p + Vector2(x, 30), p + Vector2(reach, 39), _color("text"), 2.0, true)
			layer.draw_circle(p + Vector2(reach, 39), 2.0, _color("border_bright"))
		layer.draw_rect(Rect2(_dock_position(i) + CAR_RECT.position, CAR_RECT.size), _color("border"), false, 1.0)
		rect = PANELS[i]
		_paint_frame(layer, rect)
		_paint_caption(layer, rect.position + Vector2(9, 17), "HANDLER %02d" % (i + 1), 14, "text_bright")
		layer.draw_line(rect.position + Vector2(236, 7), rect.position + Vector2(236, 87), _color("border"))
		layer.draw_rect(Rect2(rect.position + Vector2(10, 70), Vector2(212, 10)), _color("border"), false, 1.0)
		_paint_caption(layer, rect.position + Vector2(248, 17), "HANDLING SUPPLY", 11, "muted")
		_paint_caption(layer, rect.position + Vector2(248, 37), "DOCK SUPPLY", 11, "muted")

func _draw_stock(layer: Node2D) -> void:
	for i in range(_stock_key.size()):
		var key: Array = _stock_key[i]
		if not key[0]:
			continue
		for slot in key[1]:
			var rect := _slot_rect(i, slot)
			layer.draw_rect(rect, _color("active_bg"))
			layer.draw_rect(rect, _color("border_bright"), false, 1.0)
			layer.draw_line(rect.position + Vector2(4, 4), rect.position + Vector2(24, 4), _color("text"), 1.0)
			layer.draw_line(rect.position + Vector2(24, 4), rect.position + Vector2(24, 9), _color("text"), 1.0)

static func _staged_total(entry: Dictionary) -> int:
	var total := 0
	for units in entry.get("staged", {}).values():
		total += int(units)
	return total

func _draw_readouts(layer: Node2D) -> void:
	var reporting: bool = _readings.get("reporting", false)
	_paint_caption(layer, Vector2(580, 29), "AVAILABLE" if reporting else "NO TELEMETRY", 12, "text_bright" if reporting else "warning")
	var active := 0
	for id in Model.ORDINARY_CONSUMERS:
		if _equipment(id).get("status", "") == "ACTIVE":
			active += 1
	_paint_caption(layer, Vector2(738, 29), str(active) + " / 4" if reporting else UNKNOWN, 12)
	_paint_caption(layer, Vector2(854, 29), "NO DATA", 11, "muted")
	for i in range(4):
		var rack := _rack(i)
		var p: Vector2 = RACKS[i].position
		_paint_caption(layer, p + Vector2(9, 17), Model.Inventory.CATEGORIES[i], 13, "text_bright")
		var count := "%d/%d" % [rack.stored, rack.capacity] if rack.get("available", false) else UNKNOWN + "/100"
		_paint_right(layer, p + Vector2(181, 17), count, 13, "text_bright")
		if not rack.get("available", false):
			_paint_center(layer, RACKS[i].get_center(), "NO TELEMETRY", 12, "warning")
		elif not rack.get("accessible", true):
			_paint_center(layer, RACKS[i].get_center(), "ACCESS BLOCKED", 12, "warning")
	for i in range(2):
		var entry := _equipment(STATION_IDS[i])
		var p: Vector2 = STATIONS[i].position
		var known: bool = entry.get("reporting", false)
		var total := _staged_total(entry)
		_paint_center(layer, p + Vector2(54, 34), ("%02d/40" % total) if known else UNKNOWN + "/40", 14)
		if known:
			for slot in range(clampi(ceili(float(total) / 4.0), 0, 10)):
				layer.draw_rect(Rect2(p + Vector2(26 + (slot % 2) * 30, 44 + floori(float(slot) / 2.0) * 15), Vector2(23, 10)), _color("active_bg"))
		_paint_center(layer, p + Vector2(54, 135), str(entry.get("status", "UNAVAILABLE")), 11, "text" if known else "warning")
		if entry.has("remaining"):
			_paint_center(layer, p + Vector2(54, 147), "%ds" % entry.remaining, 10, "muted")
		var dock := _equipment(Model.DOCKS[i])
		_paint_center(layer, DOCK_RECTS[i].position + Vector2(54, 74), str(dock.get("status", "UNAVAILABLE")), 10, "muted")
		entry = _equipment(Model.Inventory.HANDLERS[i])
		p = PANELS[i].position
		var job: Dictionary = entry.get("job", {})
		_paint_caption(layer, p + Vector2(9, 35), str(entry.get("status", "UNAVAILABLE")) if job.is_empty() else job.direction + " / " + job.category, 12)
		var cargo := UNKNOWN if not entry.get("reporting", false) else ("%02d / 20" % (int(job.units) if job.get("picked", false) else 0))
		_paint_caption(layer, p + Vector2(9, 52), "CARGO " + cargo, 12)
		if not job.is_empty():
			var elapsed := (5 + int(job.units) - int(entry.remaining)) if job.picked else (5 - int(entry.remaining))
			var fraction := clampf(float(elapsed) / float(5 + int(job.units)), 0.0, 1.0)
			layer.draw_rect(Rect2(p + Vector2(11, 71), Vector2(210 * fraction, 8)), _color("accent"))
			_paint_caption(layer, p + Vector2(9, 65), ("BLOCKED" if entry.status == "BLOCKED" else ("CARRYING" if job.picked else "POSITIONING")) + " / %ds" % entry.remaining, 10, "muted")
		_paint_right(layer, p + Vector2(451, 17), "%.1f / %.1f kW" % [entry.get("delivered_kw", 0.0), entry.get("requested_kw", 0.0)], 11)
		_paint_right(layer, p + Vector2(451, 37), "%.1f / %.1f kW" % [dock.get("delivered_kw", 0.0), dock.get("requested_kw", 0.0)], 11)
		_paint_caption(layer, p + Vector2(248, 54), "AUTO REPAIR — NO TELEMETRY", 10, "muted")
	var status := _feedback if not _feedback.is_empty() else ("SELECTED / " + selected_id if not selected_id.is_empty() else "")
	_paint_center(layer, Vector2(480, 332), status, 11, "warning" if _feedback_rejected else "accent")

func _draw_carriage(index: int, layer: Node2D) -> void:
	var key: Array = _carriage_keys[index]
	if key.is_empty() or not key[0]:
		return
	layer.draw_rect(CAR_RECT, _color("panel_alt"))
	layer.draw_rect(CAR_RECT, _color("warning") if key[2] == "BLOCKED" else _color("border_bright"), false, 1.5)
	layer.draw_rect(Rect2(-18, -6, 22, 12), _color("active_bg") if key[1] else _color("panel"), true)
	layer.draw_rect(Rect2(-18, -6, 22, 12), _color("text"), false, 1.0)
	if key[1]:
		layer.draw_line(Vector2(-15, -3), Vector2(1, -3), _color("accent"))
	_paint_center(layer, Vector2(13, 4), "%02d" % (index + 1), 10, "text_bright")

func _draw_selection(layer: Node2D) -> void:
	if selected_id.is_empty() or not _hits.has(selected_id):
		return
	var button: Button = hit_buttons[selected_id]
	if button.visible:
		layer.draw_rect(_hits[selected_id].grow(2), _color("accent"), false, 2.0)
