extends "res://ui/logistics_page.gd"
## Process mimic: retained fixed schematic, observed registers and a bounded
## animation overlay. All decisions and elapsed work belong to StationState.
const Plant = preload("res://simulation/logistics/reclamation_system.gd")
const SERVICE := "logistics_reclamation"
const RCL_ART = preload("res://assets/illustrations/reclamation_reclaimator.svg")
const HOPPER := Rect2(12, 126, 130, 170)
const RECLAIM := Rect2(170, 121, 188, 180)
const EXPORT := Rect2(814, 153, 134, 116)
const BUFFERS := [Rect2(392, 93, 100, 44), Rect2(392, 157, 100, 44), Rect2(392, 221, 100, 44), Rect2(392, 285, 100, 44)]
const LINE_RECTS := [Rect2(542, 87, 236, 56), Rect2(542, 151, 236, 56), Rect2(542, 215, 236, 56), Rect2(542, 279, 236, 56)]
const SHORT := ["ELEC", "ELTR", "MECH", "STRC"]
const RETURN_LABEL := Rect2(12, 307, 130, 32)
const EQUIPMENT_CONTROL := Rect2(12, 346, 180, 24)
const PREPARED_BUS_X := 510.0
const STRATEGIC_BUS_X := 530.0
const LAMP_BOTTOM := 434.0
const ANNUNCIATOR_RULE_Y := 376.0
const PREPARE_BUS_X := 379.0
const OUTPUT_BUS_X := 798.0
const PLANT_LAMPS := ["IMPORT FAULT", "RCL FAULT", "EXPORT BLOCKED", "STAGE FULL", "POWER LIMITED", "FEED UNAVAILABLE"]
const LINE_LAMPS := ["SHUTDOWN", "FAULT", "RESTORING"]
signal equipment_command_requested(action: String, target: String, value: String)

var _mimic: Node2D
var _registers: Node2D
var _motion: Node2D
var _controls: Node2D
var _readings := {}
var _targets := {}
var _policy_buttons := {}
var _enable_button: CommandButton
var selected_id := ""
var _feedback := ""
var _flow_routes: Array[PackedVector2Array] = []
var _phase := 0.0
var _motion_rate := 0

func _init(palette: String = "amber") -> void:
	super(palette, SERVICE)

func _ready() -> void:
	_mimic = _make_layer("ProcessSchematic", _draw_mimic)
	_registers = _make_layer("ObservedRegisters", _draw_registers)
	_motion = _make_layer("MaterialTraces", _draw_motion)
	_controls = Node2D.new()
	add_child(_controls)
	for id in Plant.IDS:
		var target := _new_button(_equipment_rect(id), "")
		for style in ["normal", "pressed", "hover", "hover_pressed", "focus", "disabled"]:
			var skin := StyleBoxFlat.new()
			skin.bg_color = Color.TRANSPARENT
			if style in ["hover", "pressed", "hover_pressed"]:
				skin.border_color = _color("border_bright")
				skin.set_border_width_all(1)
			target.add_theme_stylebox_override(style, skin)
		target.set_command_binding(["select", id])
		target.command_pressed.connect(_select_equipment.bind(id))
		_targets[id] = target
	for pair in range(2):
		var button := _new_button(Rect2(542 + pair * 120, 64, 116, 19), "AUTO")
		button.command_pressed.connect(_request_policy.bind(pair))
		_policy_buttons[pair] = button
	_enable_button = _new_button(EQUIPMENT_CONTROL, "SELECT EQUIPMENT")
	_enable_button.command_pressed.connect(_request_enable)
	resized.connect(_layout)
	visibility_changed.connect(_visibility)
	_layout()
	_sync_controls()
	_visibility()

func _make_layer(label: String, callback: Callable) -> Node2D:
	var layer := Node2D.new()
	layer.name = label
	layer.draw.connect(callback)
	add_child(layer)
	return layer

func _new_button(bounds: Rect2, label: String) -> CommandButton:
	var button := CommandButton.new()
	button.text = label
	button.position = bounds.position
	button.size = bounds.size
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", _font)
	button.add_theme_font_size_override("font_size", 11)
	for role in ["font_color", "font_hover_color", "font_pressed_color"]:
		button.add_theme_color_override(role, _color("text_bright"))
	button.add_theme_color_override("font_disabled_color", _color("muted"))
	for style in ["normal", "hover", "pressed", "disabled"]:
		var skin := Palettes.style(palette_id, "panel" if style in ["normal", "disabled"] else "active_bg", "border" if style == "disabled" else "border_bright")
		skin.content_margin_left = 2
		skin.content_margin_right = 2
		skin.content_margin_top = 0
		skin.content_margin_bottom = 0
		button.add_theme_stylebox_override(style, skin)
	_controls.add_child(button)
	button.size = bounds.size
	return button

func _layout() -> void:
	_scale = maxf(0.001, minf(size.x / CANVAS.x, size.y / CANVAS.y))
	_offset = (size - CANVAS * _scale) * 0.5
	for layer in [_mimic, _registers, _motion, _controls]:
		if is_instance_valid(layer):
			_set_layer_transform(layer, _offset, _scale)

func _draw() -> void:
	pass # Children own the three independent retained layers.

func _equipment_rect(id: String) -> Rect2:
	if id == Plant.IMP:
		return HOPPER
	if id == Plant.RCL:
		return RECLAIM
	if id == Plant.EXP:
		return EXPORT
	return LINE_RECTS[Plant.LINES.find(id)]

func _entry(id: String) -> Dictionary:
	return _readings.get("equipment", {}).get(id, {})

func _select_equipment(id: String) -> void:
	selected_id = "" if selected_id == id else id
	_feedback = ""
	_sync_controls()
	_registers.queue_redraw()

func _sync_controls() -> void:
	if not is_instance_valid(_enable_button):
		return
	var entry := _entry(selected_id)
	var action := "enable" if not entry.get("enabled", false) else "disable"
	_enable_button.disabled = entry.is_empty()
	_enable_button.text = "SELECT EQUIPMENT" if entry.is_empty() else ("%s / %s" % [selected_id, "ENABLE" if action == "enable" else "DISABLE"])
	_enable_button.set_command_binding([] if entry.is_empty() else [action, selected_id])
	var policies: Array = _readings.get("policy", ["AUTO", "AUTO"])
	for pair in range(2):
		var button: CommandButton = _policy_buttons[pair]
		var current: String = policies[pair]
		var reporting := bool(_entry(Plant.LINES[pair * 2]).get("reporting", false)) or bool(_entry(Plant.LINES[pair * 2 + 1]).get("reporting", false))
		button.text = "%s %s" % ["PRC" if pair == 0 else "FAB", current if current == "AUTO" else SHORT[Plant.CATEGORIES.find(current)]]
		button.disabled = not reporting
		button.set_command_binding([pair, current, _next_policy(pair)] if reporting else [])

func _next_policy(pair: int) -> String:
	var options := ["AUTO", Plant.CATEGORIES[pair * 2], Plant.CATEGORIES[pair * 2 + 1]]
	var current: String = _readings.get("policy", ["AUTO", "AUTO"])[pair]
	return options[(options.find(current) + 1) % options.size()]

func _request_policy(pair: int) -> void:
	if not _policy_buttons[pair].disabled:
		equipment_command_requested.emit("policy", "PRC" if pair == 0 else "FAB", _next_policy(pair))

func _request_enable() -> void:
	var entry := _entry(selected_id)
	if not entry.is_empty() and not _enable_button.disabled:
		equipment_command_requested.emit("disable" if entry.get("enabled", false) else "enable", selected_id, "")

func command_feedback(result: Dictionary) -> void:
	_feedback = str(result.get("message", ""))
	_registers.queue_redraw()

func refresh(reading: Dictionary, rate: int = 0) -> void:
	_motion_rate = rate
	if reading != _readings:
		_readings = reading
		_sync_controls()
		_rebuild_flows()
		_registers.queue_redraw()
	_visibility()

func _visibility() -> void:
	if not is_instance_valid(_motion):
		return
	var active := is_visible_in_tree() and _motion_rate > 0 and not _flow_routes.is_empty()
	set_process(active)
	_motion.visible = is_visible_in_tree() and not _flow_routes.is_empty()
	if not is_visible_in_tree():
		for button in _targets.values():
			button.cancel_command_press()
		for button in _policy_buttons.values():
			button.cancel_command_press()
		_enable_button.cancel_command_press()

func _process(delta: float) -> void:
	_phase = fposmod(_phase + delta * float(_motion_rate) * 45.0, 1440.0)
	_motion.queue_redraw()

func _ink(target: CanvasItem, at: Vector2, value: String, pixels: int = 12, role: String = "text") -> void:
	target.draw_string(_font, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, _color(role))

func _right_ink(target: CanvasItem, at: Vector2, value: String, pixels: int = 12, role: String = "text") -> void:
	_ink(target, at - Vector2(_font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x, 0), value, pixels, role)

func _box(target: CanvasItem, bounds: Rect2, role: String = "border") -> void:
	target.draw_rect(bounds, _color("panel"))
	target.draw_rect(bounds, _color(role), false, 1.0)

func _route(points: Array) -> PackedVector2Array:
	return PackedVector2Array(points)

func _pipe(points: Array, strategic: bool = false) -> void:
	var packed := _route(points)
	if strategic:
		for i in range(packed.size() - 1):
			_mimic.draw_dashed_line(packed[i], packed[i+1], _color("border_bright"), 1.0, 5.0)
	else:
		_mimic.draw_polyline(packed, _color("border_bright"), 1.0)

# Both categories in each pair connect to one manifold. Prepared and
# strategic feed have separate inlet heights; crossing routes do not join.
func _prepared_inlet(index: int) -> Vector2:
	return Vector2(LINE_RECTS[index].position.x, BUFFERS[index].get_center().y)

func _strategic_inlet(index: int) -> Vector2:
	return Vector2(LINE_RECTS[index].position.x, LINE_RECTS[index].get_center().y - 12.0)

func _prepared_route(category: int, line: int) -> PackedVector2Array:
	if category < 0 or category >= 4 or line < 0 or line >= 4 or (category >> 1) != (line >> 1):
		return PackedVector2Array()
	var start := Vector2(BUFFERS[category].end.x, BUFFERS[category].get_center().y)
	var finish := _prepared_inlet(line)
	var points := [start, Vector2(PREPARED_BUS_X, start.y)]
	if start.y != finish.y:
		points.append(Vector2(PREPARED_BUS_X, finish.y))
	points.append(finish)
	return _route(points)

func _strategic_route(line: int) -> PackedVector2Array:
	var finish := _strategic_inlet(line)
	return _route([Vector2(142, 77), Vector2(154, 77), Vector2(154, 64),
		Vector2(STRATEGIC_BUS_X, 64), Vector2(STRATEGIC_BUS_X, finish.y), finish])

func _intake_route() -> PackedVector2Array:
	return _route([Vector2(HOPPER.end.x, HOPPER.get_center().y),
		Vector2(RECLAIM.position.x, RECLAIM.get_center().y)])

func _reclaim_route(index: int) -> PackedVector2Array:
	var y: float = BUFFERS[index].get_center().y
	var center := RECLAIM.get_center()
	return _route([Vector2(RECLAIM.end.x, center.y), Vector2(PREPARE_BUS_X, center.y),
		Vector2(PREPARE_BUS_X, y), Vector2(BUFFERS[index].position.x, y)])

func _output_route(index: int) -> PackedVector2Array:
	var y: float = LINE_RECTS[index].get_center().y
	var finish_y := EXPORT.get_center().y
	return _route([Vector2(LINE_RECTS[index].end.x, y), Vector2(OUTPUT_BUS_X, y),
		Vector2(OUTPUT_BUS_X, finish_y), Vector2(EXPORT.position.x, finish_y)])

func _line_label_rect(index: int) -> Rect2:
	return Rect2(460 + index * 121, ANNUNCIATOR_RULE_Y - 9, 116, 13)

func _plant_lamp_rect(index: int) -> Rect2:
	return Rect2(12 + (index % 3) * 144, LAMP_BOTTOM - 50 + floori(float(index) / 3.0) * 27, 138, 23)

func _line_lamp_rect(index: int, row: int) -> Rect2:
	return Rect2(460 + index * 121, LAMP_BOTTOM - 52 + row * 18, 116, 16)

func _draw_mimic() -> void:
	var target := _mimic
	_box(target, Rect2(4, 2, 952, 36))
	_ink(target, Vector2(14, 17), "RECLAMATION CENTER", 17, "text_bright")
	_ink(target, Vector2(14, 31), "MERIDIAN / LOGISTICS", 11, "muted")
	for section in [[12, "01 / MATERIAL INTAKE"], [170, "02 / PREPARATION"], [392, "03 / PREPARED FEED"], [542, "04 / PRODUCTION"], [814, "05 / DISPATCH"]]:
		_ink(target, Vector2(section[0], 51), section[1], 10, "muted")
	_box(target, Rect2(12, 61, 130, 32))
	_ink(target, Vector2(20, 74), "STRATEGIC DEPOT", 11, "text_bright")
	_ink(target, Vector2(20, 87), "FEED / DIVERT", 10, "muted")
	_box(target, RETURN_LABEL)
	_ink(target, RETURN_LABEL.position + Vector2(8, 13), "DRONE RETURNS", 11, "text_bright")
	_ink(target, RETURN_LABEL.position + Vector2(8, 26), "RETURNED MATERIAL", 10, "muted")
	_pipe([Vector2(RETURN_LABEL.get_center().x, RETURN_LABEL.position.y), Vector2(HOPPER.get_center().x, HOPPER.end.y)])
	_pipe([Vector2(142, 77), Vector2(154, 77), Vector2(154, 64), Vector2(STRATEGIC_BUS_X, 64)], true)
	# Break the dashed vertical route at solid prepared-feed crossings.
	# Each strategic inlet is offset from the solid inlet.
	var strategic_y := 64.0
	for i in range(4):
		var inlet := _strategic_inlet(i)
		_pipe([Vector2(STRATEGIC_BUS_X, strategic_y), Vector2(STRATEGIC_BUS_X, inlet.y)], true)
		_pipe([Vector2(STRATEGIC_BUS_X, inlet.y), inlet], true)
		if i < 3:
			var crossing := _prepared_inlet(i).y
			_pipe([Vector2(STRATEGIC_BUS_X, inlet.y), Vector2(STRATEGIC_BUS_X, crossing - 3.0)], true)
			strategic_y = crossing + 3.0
	# Independent pair manifolds: no cross-pair paths.
	for pair in range(2):
		var first := _prepared_inlet(pair * 2)
		var second := _prepared_inlet(pair * 2 + 1)
		_pipe([Vector2(PREPARED_BUS_X, first.y), Vector2(PREPARED_BUS_X, second.y)])
	# Single common output manifold, not four superimposed trunks.
	_pipe([Vector2(OUTPUT_BUS_X, LINE_RECTS[0].get_center().y), Vector2(OUTPUT_BUS_X, LINE_RECTS[3].get_center().y)])
	_pipe([Vector2(OUTPUT_BUS_X, EXPORT.get_center().y), Vector2(EXPORT.position.x, EXPORT.get_center().y)])
	_ink(target, Vector2(190, 61), "STRATEGIC FEED BYPASS", 10, "muted")
	_pipe(Array(_intake_route()))
	_pipe([Vector2(RECLAIM.end.x, RECLAIM.get_center().y), Vector2(PREPARE_BUS_X, RECLAIM.get_center().y)])
	_pipe([Vector2(PREPARE_BUS_X, BUFFERS[0].get_center().y), Vector2(PREPARE_BUS_X, BUFFERS[3].get_center().y)])
	for i in range(4):
		var buffer: Rect2 = BUFFERS[i]
		var line: Rect2 = LINE_RECTS[i]
		var y := buffer.get_center().y
		var ly := line.get_center().y
		_pipe([Vector2(PREPARE_BUS_X, y), Vector2(buffer.position.x, y)])
		_pipe([Vector2(buffer.end.x, y), Vector2(PREPARED_BUS_X, y), _prepared_inlet(i)])
		target.draw_circle(Vector2(PREPARED_BUS_X, y), 2.0, _color("border_bright"))
		_pipe([Vector2(line.end.x, ly), Vector2(OUTPUT_BUS_X, ly)])
		target.draw_circle(Vector2(OUTPUT_BUS_X, ly), 2.0, _color("border_bright"))
		_box(target, buffer)
		_box(target, line)
		_ink(target, buffer.position + Vector2(6, 12), "BUF-0%d" % (i + 1), 10, "muted")
		_right_ink(target, Vector2(buffer.end.x - 6, buffer.position.y + 12), SHORT[i], 11, "text_bright")
		_ink(target, line.position + Vector2(7, 14), Plant.LINES[i], 13, "text_bright")
	_box(target, HOPPER)
	_ink(target, HOPPER.position + Vector2(8, 15), "IMP-01", 14, "text_bright")
	_ink(target, HOPPER.position + Vector2(8, 28), "RAW HOPPER", 11, "muted")
	var outline := PackedVector2Array()
	for point in [Vector2(16, 40), Vector2(114, 40), Vector2(114, 117), Vector2(87, 131), Vector2(43, 131), Vector2(16, 117), Vector2(16, 40)]:
		outline.append(HOPPER.position + point)
	target.draw_polyline(outline, _color("border_bright"), 1.0)
	_box(target, RECLAIM, "border_bright")
	_ink(target, RECLAIM.position + Vector2(8, 20), "RCL-01", 17, "text_bright")
	_ink(target, RECLAIM.position + Vector2(8, 35), "RECLAIMATOR", 11, "muted")
	target.draw_texture_rect(RCL_ART, Rect2(RECLAIM.position + Vector2(12, 44), Vector2(164, 92)), false, _color("border_bright"))
	_box(target, EXPORT)
	_ink(target, EXPORT.position + Vector2(8, 17), "EXP-01", 14, "text_bright")
	_ink(target, EXPORT.position + Vector2(8, 31), "FINISHED STAGE", 11, "muted")
	var export_x := EXPORT.get_center().x
	_pipe([Vector2(export_x, EXPORT.end.y), Vector2(export_x, EXPORT.end.y + 35), Vector2(EXPORT.end.x, EXPORT.end.y + 35)])
	_ink(target, Vector2(EXPORT.position.x + 37, EXPORT.end.y + 49), "TO WAREHOUSE >", 11, "muted")
	# A thin division rule with inset equipment labels, no bank headings.
	target.draw_line(Vector2(12, ANNUNCIATOR_RULE_Y), Vector2(948, ANNUNCIATOR_RULE_Y), _color("border"))
	for i in range(4):
		var label := _line_label_rect(i)
		_box(target, label)
		var width := _font.get_string_size(Plant.LINES[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		_ink(target, label.get_center() + Vector2(-width * 0.5, 3.5), Plant.LINES[i], 10, "text_bright")

func _gauge(bounds: Rect2, ratio: float, known: bool, role: String = "accent", segments: int = 10) -> void:
	var target := _registers
	target.draw_rect(bounds, _color("panel_alt"))
	target.draw_rect(bounds, _color("border"), false)
	if not known:
		return
	var width := (bounds.size.x - 4.0) / float(segments)
	for i in range(segments):
		var amount := clampf(ratio * segments - i, 0.0, 1.0)
		if amount > 0.0:
			target.draw_rect(Rect2(bounds.position + Vector2(2 + i * width, 2), Vector2(maxf(0.0, width - 2) * amount, bounds.size.y - 4)), _color(role))

func _work_progress(id: String, job: Dictionary) -> float:
	if job.is_empty():
		return 0.0
	var duration := 5
	if id in Plant.LINES:
		duration = int(job.units) * (4 if job.mode == "FAST" else 12)
	return clampf(1.0 - float(job.remaining) / float(duration), 0.0, 1.0)

func _status_role(entry: Dictionary) -> String:
	var status: String = entry.get("status", "UNAVAILABLE")
	if status == "FAULT":
		return "alert_warning"
	if status in ["BLOCKED", "SHUTDOWN", "RESTORING"]:
		return "alert_caution"
	return "accent" if status == "ACTIVE" else "muted"

func _lamp(bounds: Rect2, legend: String, active: bool, role: String, known: bool = true) -> void:
	var target := _registers
	target.draw_rect(bounds, _color(role) if active else _color("panel"))
	target.draw_rect(bounds, _color(role) if active else _color("border"), false)
	var ink := "background" if active else ("muted" if known else "border_bright")
	var value := legend if known or active else legend + " ?"
	var width := _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
	_ink(target, bounds.get_center() + Vector2(-width * 0.5, 3), value, 10, ink)

func _draw_registers() -> void:
	var target := _registers
	var requested := 0.0
	var delivered := 0.0
	var limited := false
	for id in Plant.IDS:
		var entry := _entry(id)
		requested += float(entry.get("requested_kw", 0.0))
		delivered += float(entry.get("delivered_kw", 0.0))
		limited = limited or float(entry.get("delivered_kw", 0.0)) + Plant.EPS < float(entry.get("requested_kw", 0.0))
		var bounds := _equipment_rect(id)
		_right_ink(target, Vector2(bounds.end.x - 6, bounds.position.y + 15), entry.get("status", "UNAVAILABLE"), 10, _status_role(entry))
		if id == selected_id:
			target.draw_rect(bounds.grow(2), _color("text_bright"), false, 1.0)
	_right_ink(target, Vector2(946, 17), "PLANT %.1f / %.1f kW" % [delivered, requested], 14, "text_bright")
	_right_ink(target, Vector2(946, 31), "TRANSFER TEST" if _readings.get("production_available", false) else "TRANSFER NOT COMMISSIONED", 10, "muted")
	var raw: Dictionary = _readings.get("raw", {})
	var raw_known: bool = raw.get("reporting", false)
	_ink(target, HOPPER.position + Vector2(16, 155), "%03d / 200" % raw.total if raw_known else "--- / 200", 15, "accent" if raw_known else "muted")
	if raw_known:
		var blocks := ceili(float(raw.total) / 5.0)
		for i in range(mini(40, blocks)):
			target.draw_rect(Rect2(HOPPER.position + Vector2(26 + (i % 10) * 8, 112 - floori(float(i) / 10.0) * 8), Vector2(6, 6)), _color("border_bright"))
	var rcl := _entry(Plant.RCL)
	var rcl_job: Dictionary = rcl.get("work", {})
	_ink(target, RECLAIM.position + Vector2(10, 150), "PREPARE %02d RAW" % rcl_job.units if not rcl_job.is_empty() else "NO ACTIVE BATCH" if rcl.get("reporting", false) else "NO TELEMETRY", 11, "muted")
	_gauge(Rect2(RECLAIM.position + Vector2(10, 159), Vector2(168, 12)), _work_progress(Plant.RCL, rcl_job), rcl.get("reporting", false))
	for i in range(4):
		var buffer: Rect2 = BUFFERS[i]
		var store: Dictionary = _readings.get("prepared", {}).get(Plant.CATEGORIES[i], {})
		var known: bool = store.get("reporting", false)
		_gauge(Rect2(buffer.position + Vector2(6, 22), Vector2(55, 13)), float(store.get("stored", 0)) / 10.0, known)
		_right_ink(target, Vector2(buffer.end.x - 5, buffer.end.y - 9), "%d/10" % store.stored if known else "--", 11, "text")
		var line: Rect2 = LINE_RECTS[i]
		var id: String = Plant.LINES[i]
		var entry := _entry(id)
		var job: Dictionary = entry.get("work", {})
		var label := "NO ACTIVE BATCH" if entry.get("reporting", false) else "NO TELEMETRY"
		if not job.is_empty():
			label = "%s / %s" % [job.category, job.mode]
		_ink(target, line.position + Vector2(7, 29), label, 11, "muted")
		var progress := _work_progress(id, job)
		_gauge(Rect2(line.position + Vector2(7, 36), Vector2(178, 13)), progress, entry.get("reporting", false), _status_role(entry), 12)
		_right_ink(target, Vector2(line.end.x - 7, line.position.y + 47), "%d%%" % roundi(progress * 100.0) if not job.is_empty() else "--", 11, "muted")
	var finished: Dictionary = _readings.get("finished", {})
	var finished_known: bool = finished.get("reporting", false)
	_ink(target, EXPORT.position + Vector2(16, 55), "%02d / 20" % finished.total if finished_known else "-- / 20", 17, "text_bright")
	_gauge(Rect2(EXPORT.position + Vector2(10, 65), Vector2(114, 13)), float(finished.get("total", 0)) / 20.0, finished_known)
	_ink(target, EXPORT.position + Vector2(10, 98), "%d RESERVED" % finished.get("reserved", 0) if finished_known else "NO TELEMETRY", 11, "muted")
	var imp := _entry(Plant.IMP)
	var exp := _entry(Plant.EXP)
	var plant_flags := [imp.get("status") == "FAULT", rcl.get("status") == "FAULT", exp.get("status") == "BLOCKED",
		finished_known and int(finished.get("total", 0)) + int(finished.get("reserved", 0)) >= 20, limited, imp.get("status") in ["OFF", "FAULT", "UNAVAILABLE"]]
	var plant_known := [imp.get("reporting", false), rcl.get("reporting", false), exp.get("reporting", false), finished_known, not _readings.is_empty(), not imp.is_empty()]
	for i in range(6):
		var bounds := _plant_lamp_rect(i)
		_lamp(bounds, PLANT_LAMPS[i], plant_flags[i], "alert_warning" if i < 2 else "alert_caution", plant_known[i])
	for i in range(4):
		var entry := _entry(Plant.LINES[i])
		var status: String = entry.get("status", "UNAVAILABLE")
		for row in range(3):
			var active: bool = status == LINE_LAMPS[row] or (row == 0 and status == "OFF")
			_lamp(_line_lamp_rect(i, row), LINE_LAMPS[row], active, "alert_warning" if row == 1 else "alert_caution", entry.get("reporting", false) or status == "OFF")
	var message := _feedback if not _feedback.is_empty() else ("" if selected_id.is_empty() else selected_id + " / " + str(_entry(selected_id).get("status", "UNAVAILABLE")))
	_ink(target, Vector2(202, 361), message, 11, "muted")

func _active(id: String) -> bool:
	var entry := _entry(id)
	return entry.get("status") == "ACTIVE" and int(entry.get("work", {}).get("remaining", 0)) > 0 and entry.get("maintenance", {}).is_empty() and float(entry.get("delivered_kw", 0.0)) + Plant.EPS >= float(entry.get("requested_kw", 0.0))

func _rebuild_flows() -> void:
	_flow_routes.clear()
	if _active(Plant.RCL):
		var job: Dictionary = _entry(Plant.RCL).work
		var index := Plant.CATEGORIES.find(job.category)
		if index >= 0:
			_flow_routes.append(_intake_route())
			_flow_routes.append(_reclaim_route(index))
	for i in range(4):
		var id: String = Plant.LINES[i]
		if not _active(id):
			continue
		var job: Dictionary = _entry(id).work
		var category := Plant.CATEGORIES.find(job.category)
		if job.mode == "FAST" and category >= 0:
			var route := _prepared_route(category, i)
			if not route.is_empty():
				_flow_routes.append(route)
		elif job.mode == "STRATEGIC":
			_flow_routes.append(_strategic_route(i))
		# Processing indication, not a transfer receipt or an item in transit.
		_flow_routes.append(_output_route(i))
	_motion.queue_redraw()

func _draw_motion() -> void:
	for route in _flow_routes:
		var total := 0.0
		for i in range(route.size() - 1):
			total += route[i].distance_to(route[i + 1])
		if total <= 0.0:
			continue
		var count := mini(10, maxi(1, floori(total / 20.0)))
		for particle in range(count):
			var offset := fposmod(_phase + float(particle) * total / count, total)
			for i in range(route.size() - 1):
				var length := route[i].distance_to(route[i + 1])
				if length <= 0.0:
					continue
				if offset <= length:
					var at := route[i].lerp(route[i + 1], offset / length)
					_motion.draw_rect(Rect2(at - Vector2(2, 1), Vector2(4, 2)), _color("accent"))
					break
				offset -= length
