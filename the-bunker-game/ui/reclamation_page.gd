extends "res://ui/logistics_page.gd"
## Process mimic: retained fixed schematic, observed registers and a bounded
## animation overlay. All decisions and elapsed work belong to StationState.
const Plant = preload("res://simulation/logistics/reclamation_system.gd")
const StrokeBatch = preload("res://ui/stroke_batch.gd")
const SERVICE := "logistics_reclamation"
const RCL_ART = preload("res://assets/illustrations/reclamation_reclaimator.svg")
const HOPPER := Rect2(12, 126, 130, 170)
const RECLAIM := Rect2(170, 121, 188, 180)
const EXPORT := Rect2(814, 153, 134, 116)
const EXPORT_STATUS := Rect2(814, 61, 134, 80)
const WAREHOUSE_LINK := Rect2(814, 307, 134, 26)
const DEPOT_TERMINAL := Rect2(170, 61, 130, 32)
const RAW_CONTENTS := Rect2(12, 61, 130, 57)
const BUFFERS := [Rect2(392, 93, 100, 44), Rect2(392, 157, 100, 44), Rect2(392, 221, 100, 44), Rect2(392, 285, 100, 44)]
const LINE_RECTS := [Rect2(542, 87, 236, 56), Rect2(542, 151, 236, 56), Rect2(542, 215, 236, 56), Rect2(542, 279, 236, 56)]
const SHORT := ["ELEC", "ELTR", "MECH", "STRC"]
const RETURN_LABEL := Rect2(12, 307, 198, 63)
const EQUIPMENT_PANEL := Rect2(218, 307, 140, 63)
const EQUIPMENT_CONTROL := Rect2(224, 342, 128, 22)
const PREPARED_BUS_X := 510.0
const STRATEGIC_BUS_X := 530.0
const LAMP_BOTTOM := 434.0
const PLANT_PLATE := Rect2(8, 380, 434, 58)
const LINE_PLATE := Rect2(456, 380, 487, 58)
# Inset fill coordinates inside the existing tapered vessel outline.
const HATCH_TOP := 42.0
const HATCH_SHOULDER := 115.0
const HATCH_BOTTOM := 129.0
const HATCH_STEP := 7
const ANNUNCIATOR_RULE_Y := 376.0
const PREPARE_BUS_X := 379.0
const OUTPUT_BUS_X := 798.0
const PLANT_LAMPS := ["IMPORT FAULT", "RCL FAULT", "EXPORT BLOCKED", "STAGE FULL", "POWER LIMITED", "FEED UNAVAILABLE"]
const LINE_LAMPS := ["SHUTDOWN", "FAULT", "RESTORING"]
signal equipment_command_requested(action: String, target: String, value: String)
signal maintenance_service_requested(kind: String, target: String)
const MaintenanceOverlay = preload("res://ui/maintenance_overlay.gd")
var maintenance_service_provider: Callable
var _maintenance: MaintenanceOverlay

var presentation_profiler: Callable
var _chrome: Node2D
var _chrome_key: Array = []
var _mimic: Node2D
var _mimic_source_commands: Array = []
var _mimic_plan: Array = []
var _mimic_caption_count := 0
var _mimic_bevel_plan: Array = []
var _registers: Node2D
const REGISTER_SECTIONS := ["EquipmentStatus", "RawStock", "DroneReturns", "ReclaimWork", "Line0", "Line1", "Line2", "Line3", "Export", "Annunciators", "Feedback"]
var _register_layers: Array[Node2D] = []
var _register_keys: Array = []
var _motion: Node2D
var _controls: Node2D
var _readings := {}
var _targets := {}
var _policy_buttons := {}
var _enable_button: CommandButton
var _warehouse_button: CommandButton
var selected_id := ""
var _feedback := ""
var _flow_routes: Array[PackedVector2Array] = []
var _hopper_hatch := PackedVector2Array()
var _phase := 0.0
var _motion_rate := 0

func _init(palette: String = "amber") -> void:
	super(palette, SERVICE)

func _ready() -> void:
	_prepare_hopper_hatch()
	_chrome = _make_layer("ReclamationHeader", _draw_plant_header)
	_prepare_mimic()
	_mimic = _make_layer("ProcessSchematic", _draw_mimic)
	_registers = Node2D.new()
	_registers.name = "ObservedRegisters"
	add_child(_registers)
	for index in range(REGISTER_SECTIONS.size()):
		var layer := Node2D.new()
		layer.name = REGISTER_SECTIONS[index]
		_registers.add_child(layer)
		layer.draw.connect(_profile_draw.bind("ObservedRegisters." + REGISTER_SECTIONS[index], _draw_register_section.bind(index, layer)))
		_register_layers.append(layer)
		_register_keys.append([])
	_sync_registers()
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
	_warehouse_button = _new_button(WAREHOUSE_LINK, "TO WAREHOUSE >")
	_warehouse_button.set_command_binding([SERVICE, "logistics_warehouse"])
	_warehouse_button.command_pressed.connect(func() -> void: facility_requested.emit("logistics_warehouse"))
	resized.connect(_layout)
	visibility_changed.connect(_visibility)
	_layout()
	_sync_controls()
	_visibility()

func mimic_backend() -> String:
	return "native_grouped"

func register_backend() -> String:
	return "native_grouped_lamps"

func _make_layer(label: String, callback: Callable) -> Node2D:
	var layer := Node2D.new()
	layer.name = label
	layer.draw.connect(_profile_draw.bind(label, callback))
	add_child(layer)
	return layer

func _profile_draw(label: String, callback: Callable) -> void:
	var capture: Profiler = presentation_profiler.call() if presentation_profiler.is_valid() else null
	if capture != null:
		capture.begin_scope("ui.reclamation.draw." + label)
	callback.call()
	if capture != null:
		capture.end_scope()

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
	var chrome := overview_chrome_scale(size.x)
	var header_pixels := OVERVIEW_HEADER_HEIGHT * chrome
	var body_height := CANVAS.y - OVERVIEW_HEADER_HEIGHT
	var available := maxf(0.0, size.y - header_pixels)
	_scale = maxf(0.001, minf(size.x / CANVAS.x, available / body_height))
	_offset = Vector2((size.x - CANVAS.x * _scale) * 0.5,
		header_pixels + (available - body_height * _scale) - OVERVIEW_HEADER_HEIGHT * _scale)
	for layer in [_mimic, _registers, _motion, _controls]:
		if is_instance_valid(layer):
			_set_layer_transform(layer, _offset, _scale)
	if is_instance_valid(_chrome):
		_set_layer_transform(_chrome, Vector2.ZERO, chrome)
		_sync_plant_header()
	if is_instance_valid(_maintenance):
		_maintenance.configure_body_transform(_offset, _scale)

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
	if maintenance_active():
		return
	selected_id = "" if selected_id == id else id
	_feedback = ""
	_sync_controls()
	_sync_registers()

func _sync_controls() -> void:
	if not is_instance_valid(_enable_button):
		return
	var entry := _entry(selected_id)
	var action := "enable" if not entry.get("enabled", false) else "disable"
	_enable_button.disabled = entry.is_empty() or maintenance_active()
	_enable_button.text = "SELECT EQUIPMENT" if entry.is_empty() else ("%s / %s" % [selected_id, "ENABLE" if action == "enable" else "DISABLE"])
	_enable_button.set_command_binding([] if entry.is_empty() else [action, selected_id])
	var policies: Array = _readings.get("policy", ["AUTO", "AUTO"])
	for pair in range(2):
		var button: CommandButton = _policy_buttons[pair]
		var current: String = policies[pair]
		var reporting := bool(_entry(Plant.LINES[pair * 2]).get("reporting", false)) or bool(_entry(Plant.LINES[pair * 2 + 1]).get("reporting", false))
		button.text = "%s %s" % ["PRC" if pair == 0 else "FAB", current if current == "AUTO" else SHORT[Plant.CATEGORIES.find(current)]]
		button.disabled = not reporting or maintenance_active()
		button.set_command_binding([pair, current, _next_policy(pair)] if reporting else [])

func _next_policy(pair: int) -> String:
	var options := ["AUTO", Plant.CATEGORIES[pair * 2], Plant.CATEGORIES[pair * 2 + 1]]
	var current: String = _readings.get("policy", ["AUTO", "AUTO"])[pair]
	return options[(options.find(current) + 1) % options.size()]

func _request_policy(pair: int) -> void:
	if not maintenance_active() and not _policy_buttons[pair].disabled:
		equipment_command_requested.emit("policy", "PRC" if pair == 0 else "FAB", _next_policy(pair))

func _request_enable() -> void:
	var entry := _entry(selected_id)
	if not maintenance_active() and not entry.is_empty() and not _enable_button.disabled:
		equipment_command_requested.emit("disable" if entry.get("enabled", false) else "enable", selected_id, "")

func maintenance_active() -> bool:
	return is_instance_valid(_maintenance) and _maintenance.active

func set_maintenance_mode(enabled: bool) -> void:
	if enabled == maintenance_active():
		return
	var buttons: Array = _targets.values() + _policy_buttons.values() + [_enable_button, _warehouse_button]
	for button in buttons:
		button.cancel_command_press()
		button.mouse_filter = Control.MOUSE_FILTER_IGNORE if enabled else Control.MOUSE_FILTER_STOP
	if enabled:
		selected_id = ""
		_feedback = ""
		if not is_instance_valid(_maintenance):
			_maintenance = MaintenanceOverlay.new()
			_maintenance.palette_id = palette_id
			add_child(_maintenance)
			_maintenance.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			_maintenance.configure_geometry(CANVAS, OVERVIEW_HEADER_HEIGHT)
			_maintenance.configure_body_transform(_offset, _scale)
			_maintenance.selection_changed.connect(_refresh_maintenance_details)
			_maintenance.service_requested.connect(func(kind: String, target: String) -> void:
				maintenance_service_requested.emit(kind, target))
		_maintenance.set_active(true)
		var zones: Array[Dictionary] = []
		for id in Plant.IDS:
			zones.append({"key": id, "target": id, "rect": _equipment_rect(id)})
		_maintenance.set_zones(zones)
	else:
		_maintenance.set_active(false)
	_sync_controls()
	_sync_registers()

func close_maintenance_popup() -> bool:
	return maintenance_active() and _maintenance.close_popup()

func open_maintenance_target(target: String) -> bool:
	return maintenance_active() and _maintenance.open_target(target)

static func _maintenance_stamp(epoch: int, second: int) -> String:
	return Time.get_datetime_string_from_unix_time(epoch + second, true).replace("T", " ")

static func _maintenance_result(report: Dictionary, epoch: int) -> String:
	return "NO RECEIPT" if report.is_empty() else ("%s / %s" % ["SUCCESS" if report.success else "FAILED", _maintenance_stamp(epoch, report.completed_at)])

func _refresh_maintenance_details(target: String) -> void:
	if not maintenance_active() or target.is_empty() or not maintenance_service_provider.is_valid():
		return
	var service: Dictionary = maintenance_service_provider.call(target)
	if service.is_empty():
		_maintenance.set_details({})
		return
	var entry := _entry(target)
	var assessment: Dictionary = service.assessment
	var last: Dictionary = assessment.last
	var local: Dictionary = service.local_inspection
	# A missing coverage observation is not evidence that local tooling failed.
	var coverage_known := service.has("local_coverage")
	var covered: bool = service.get("local_coverage", false)
	var coverage := ("LOCAL TOOLING" if covered else "EXTERNAL DRONES") if coverage_known else "UNCONFIRMED"
	var due: int = (local.due_at if covered else service.inspection.due_at) if coverage_known else -1
	var now: int = service.now
	var epoch: int = service.epoch_unix
	var due_text := "—" if due < 0 else ("OVERDUE %ds" % (now - due) if now > due else "IN %ds" % (due - now))
	var active := "NO ACTIVE WORK REPORTED"
	if not service.reporting.INSPECT or not service.reporting.REPAIR:
		active = "LIVE STATUS INCOMPLETE"
	if local.reporting:
		var phase: Dictionary = local.get("maintenance", {})
		if not phase.is_empty():
			active = "LOCAL %s / %ds" % [phase.phase, phase.remaining]
		elif covered:
			active = "LOCAL / STANDBY"
	elif covered or not coverage_known:
		active = "LOCAL / NO DATA"
	var investigation: Dictionary = service.get("investigation", {})
	if not investigation.is_empty():
		active = "AUTO INSPECT / " + String(investigation.phase)
	for mission in service.missions:
		active = "%s %s / %s %ds" % [mission.kind, mission.drone, "ARRIVES IN" if mission.phase == "DISPATCH" else "WORK ENDS IN", mission.phase_remaining]
	var actions: Dictionary = service.actions.duplicate(true)
	for kind in ["INSPECT", "REPAIR"]:
		if actions[kind].reason == "EQUIPMENT NOT AUTHORIZED":
			actions[kind].reason = "LOCAL COVERAGE" if coverage_known and covered else ("NO ELIGIBLE DIAGNOSED FAULT" if kind == "REPAIR" else "NOT AUTHORIZED")
	var inspect_result: Dictionary = service.outcomes.get("INSPECT", {})
	var inspect_label := "INSPECT RESULT"
	var local_last: Dictionary = local.last
	if not local_last.is_empty() and (inspect_result.is_empty() or local_last.acquired_at > inspect_result.completed_at):
		inspect_result = {"success": true, "completed_at": local_last.acquired_at}
		inspect_label = "INSPECT / LOCAL"
	var rows := [["STATUS", str(entry.get("status", "UNAVAILABLE"))],
		["DEL / DEMAND", "%.1f / %.1f kW" % [entry.get("delivered_kw", 0.0), entry.get("requested_kw", 0.0)]],
		["COVERAGE", coverage]]
	var details := {"id": target, "name": Plant.DESCRIPTIONS[target], "rows": rows,
		"condition": assessment.condition, "inspection": last.get("finding", "NO REPORT RECEIVED"),
		"servicing": coverage,
		"inspection_rows": [["LAST FINDING" if assessment.source.is_empty() else "LAST / " + assessment.source, last.get("finding", "NO REPORT RECEIVED")],
			["ACQUIRED", "—" if last.is_empty() else _maintenance_stamp(epoch, last.acquired_at)],
			["NEXT DUE", due_text]],
		"service_rows": [["MISSION", active], [inspect_label, _maintenance_result(inspect_result, epoch)],
			["REPAIR / LOCAL" if assessment.repair_source == "LOCAL" else "REPAIR RESULT", _maintenance_result(assessment.repair, epoch)]],
		"actions": actions, "reporting": service.reporting}
	_maintenance.set_details(MaintenanceOverlay.structured_details(details, service, entry, entry))

func command_feedback(result: Dictionary) -> void:
	_feedback = str(result.get("message", ""))
	_sync_registers()

func refresh(reading: Dictionary, rate: int = 0) -> void:
	_motion_rate = rate
	if reading != _readings:
		_readings = reading
		_sync_controls()
		_rebuild_flows()
		_sync_registers()
		_sync_plant_header()
	if maintenance_active():
		_refresh_maintenance_details(_maintenance.selected_target)
	_visibility()

func _visibility() -> void:
	if not is_instance_valid(_motion):
		return
	var show_motion := is_visible_in_tree() and not _flow_routes.is_empty()
	set_process(show_motion and _motion_rate > 0)
	_motion.visible = show_motion
	if not is_visible_in_tree():
		for button in _targets.values():
			button.cancel_command_press()
		for button in _policy_buttons.values():
			button.cancel_command_press()
		_enable_button.cancel_command_press()
		_warehouse_button.cancel_command_press()

func _process(delta: float) -> void:
	_phase = fposmod(_phase + delta * float(_motion_rate) * 45.0, 1440.0)
	_motion.queue_redraw()

func _ink(target: CanvasItem, at: Vector2, value: String, pixels: int = 12, role: String = "text") -> void:
	target.draw_string(_font, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, _color(role))

func _right_ink(target: CanvasItem, at: Vector2, value: String, pixels: int = 12, role: String = "text") -> void:
	_ink(target, at - Vector2(_font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x, 0), value, pixels, role)

func _mimic_box(source: Array, bounds: Rect2, role: String = "border") -> void:
	source.append(["rect", bounds, _color("panel"), true, -1.0])
	source.append(["rect", bounds, _color(role), false, 1.0])

func _route(points: Array) -> PackedVector2Array:
	return PackedVector2Array(points)

func _mimic_pipe(source: Array, points: Array, strategic: bool = false) -> void:
	var packed := _route(points)
	if strategic:
		for i in range(packed.size() - 1):
			source.append(["dash", packed[i], packed[i+1], _color("border_bright")])
	else:
		source.append(["polyline", packed, _color("border_bright")])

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

func _strategic_start() -> Vector2:
	return Vector2(DEPOT_TERMINAL.end.x, DEPOT_TERMINAL.get_center().y)

# Overflow enters the left depot port. The central crossing with the
# solid intake pipe is not a junction; the dashed underpass is interrupted.
static func _overflow_route() -> PackedVector2Array:
	var x := (HOPPER.end.x + RECLAIM.position.x) * 0.5
	var y := DEPOT_TERMINAL.get_center().y
	return PackedVector2Array([Vector2(x, RETURN_LABEL.position.y), Vector2(x, y), Vector2(DEPOT_TERMINAL.position.x, y)])

func _strategic_route(line: int) -> PackedVector2Array:
	var finish := _strategic_inlet(line)
	var start := _strategic_start()
	return _route([start, Vector2(STRATEGIC_BUS_X, start.y), Vector2(STRATEGIC_BUS_X, finish.y), finish])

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

# Same native hairline endpoints and original per-frame painter order.
func _bevel_commands(bounds: Rect2, recessed: bool) -> Array:
	var base := _color("panel_alt")
	var light := base.lerp(Color.WHITE, 0.24)
	var dark := base.lerp(Color.BLACK, 0.50)
	var upper := dark if recessed else light
	var lower := light if recessed else dark
	var tl := bounds.position
	var br := bounds.end - Vector2.ONE
	var tr := Vector2(br.x, tl.y)
	var bl := Vector2(tl.x, br.y)
	return [["rect", bounds, base, true, -1.0],
		["line", bl, tl, upper, -1.0], ["line", tl, tr, upper, -1.0],
		["line", tr, br, lower, -1.0], ["line", br, bl, lower, -1.0]]

func _lamp_face_rect(bounds: Rect2) -> Rect2:
	return bounds.grow(-2.0)

func _lamp_frame_bounds() -> Array[Rect2]:
	var frames: Array[Rect2] = []
	for i in range(6):
		frames.append(_plant_lamp_rect(i))
	for i in range(4):
		for row in range(3):
			frames.append(_line_lamp_rect(i, row))
	return frames

# Only the independent recessed child frames may be reordered. Parent
# plates, later lettering, and all other structural primitives are barriers.
# Conservatively reject touching/overlapping coverage, including hairlines.
func _annunciator_commands(grouped: bool) -> Array:
	var result := _bevel_commands(PLANT_PLATE, false)
	result.append_array(_bevel_commands(LINE_PLATE, false))
	var frames := _lamp_frame_bounds()
	var disjoint := true
	for i in range(frames.size()):
		for j in range(i + 1, frames.size()):
			if frames[i].grow(0.5).intersects(frames[j].grow(0.5), true):
				disjoint = false
	if not grouped or not disjoint:
		for bounds in frames:
			result.append_array(_bevel_commands(bounds, true))
		return result
	var upper: Array = []
	var lower: Array = []
	for bounds in frames:
		var frame := _bevel_commands(bounds, true)
		result.append(frame[0])
		upper.append_array(frame.slice(1, 3))
		lower.append_array(frame.slice(3, 5))
	var edges := upper + lower
	var plan := StrokeBatch.prepare(edges, false)
	result.append_array(plan.commands)
	return result

# The hatch has an anchored lattice; only the level truncates its lines.
# All of these geometry helpers use local vessel coordinates until drawing.
func _hopper_span(y: float) -> Vector2:
	var taper := clampf((y - HATCH_SHOULDER) / (HATCH_BOTTOM - HATCH_SHOULDER), 0.0, 1.0)
	return Vector2(lerpf(18.0, 44.0, taper), lerpf(112.0, 86.0, taper))

func _hopper_level(units: int) -> float:
	return lerpf(HATCH_BOTTOM, HATCH_TOP, clampf(float(units) / 200.0, 0.0, 1.0))

func _hopper_polygon(units: int) -> PackedVector2Array:
	var polygon := PackedVector2Array()
	if units <= 0:
		return polygon
	var top := _hopper_level(units)
	var span := _hopper_span(top)
	var base := _hopper_span(HATCH_BOTTOM)
	polygon.append(Vector2(span.x, top))
	polygon.append(Vector2(span.y, top))
	if top < HATCH_SHOULDER:
		var shoulder := _hopper_span(HATCH_SHOULDER)
		polygon.append(Vector2(shoulder.y, HATCH_SHOULDER))
	polygon.append(Vector2(base.y, HATCH_BOTTOM))
	polygon.append(Vector2(base.x, HATCH_BOTTOM))
	if top < HATCH_SHOULDER:
		var shoulder := _hopper_span(HATCH_SHOULDER)
		polygon.append(Vector2(shoulder.x, HATCH_SHOULDER))
	return polygon

func _prepare_hopper_hatch() -> void:
	_hopper_hatch.clear()
	var polygon := _hopper_polygon(200)
	# Intersect two families of fixed 45-degree lines with the convex
	# silhouette once. The result is a packed list of ordered endpoints.
	for direction in [-1.0, 1.0]:
		for offset in range(-120, 246, HATCH_STEP):
			var start := Vector2(float(offset), 0.0)
			var finish := Vector2(float(offset) + float(direction) * HOPPER.size.y, HOPPER.size.y)
			var first := Vector2.ZERO
			var last := Vector2.ZERO
			var count := 0
			for i in range(polygon.size()):
				var crossing: Variant = Geometry2D.segment_intersects_segment(start, finish, polygon[i], polygon[(i + 1) % polygon.size()])
				if crossing == null:
					continue
				var at: Vector2 = crossing
				if count == 0:
					first = at
					last = at
				else:
					if at.y < first.y:
						first = at
					if at.y > last.y:
						last = at
				count += 1
			if count >= 2 and last.y - first.y > 0.001:
				_hopper_hatch.append(first)
				_hopper_hatch.append(last)

func _hopper_hatch_at(units: int) -> PackedVector2Array:
	if units >= 200:
		return _hopper_hatch.duplicate()
	var result := PackedVector2Array()
	if units <= 0:
		return result
	var top := _hopper_level(units)
	for i in range(0, _hopper_hatch.size(), 2):
		var first := _hopper_hatch[i]
		var last := _hopper_hatch[i + 1]
		if last.y <= top:
			continue
		if first.y < top:
			first = first.lerp(last, (top - first.y) / (last.y - first.y))
		result.append(first)
		result.append(last)
	return result

func _draw_hopper_fill(target: CanvasItem, units: int, known: bool) -> void:
	if not known:
		var label := "NO TELEMETRY"
		var width := _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		_ink(target, HOPPER.position + Vector2(65.0 - width * 0.5, 85), label, 10, "muted")
		return
	if units <= 0:
		return
	var polygon := _hopper_polygon(units)
	var hatch := _hopper_hatch_at(units)
	for i in range(polygon.size()):
		polygon[i] += HOPPER.position
	for i in range(hatch.size()):
		hatch[i] += HOPPER.position
	target.draw_colored_polygon(polygon, _color("panel_alt"))
	if not hatch.is_empty():
		target.draw_multiline(hatch, _color("border_bright"), 1.0)
	var top := _hopper_level(units)
	var span := _hopper_span(top)
	target.draw_line(HOPPER.position + Vector2(span.x, top), HOPPER.position + Vector2(span.y, top), _color("accent"))

func _plant_power() -> Vector2:
	var totals := Vector2.ZERO
	for id in Plant.IDS:
		var entry := _entry(id)
		totals.x += float(entry.get("delivered_kw", 0.0))
		totals.y += float(entry.get("requested_kw", 0.0))
	return totals

func _sync_plant_header() -> void:
	if not is_instance_valid(_chrome):
		return
	var key: Array = [overview_right_shift(size.x), _plant_power(), _readings.get("production_available", false), not _readings.is_empty()]
	if key != _chrome_key:
		_chrome_key = key
		_chrome.queue_redraw()

func _draw_plant_header() -> void:
	var target := _chrome
	var shift := overview_right_shift(size.x)
	var power := _plant_power()
	var known := not _readings.is_empty()
	var limited := power.x + Plant.EPS < power.y
	_ink(target, Vector2(0, 17), "RECLAMATION CENTER", 20, "text_bright")
	_ink(target, Vector2(0, 32), "MATERIAL PROCESSING / LOGISTICS", 11, "muted")
	var labels := ["PRODUCTION", "DEL / DEMAND", "UNSERVED"]
	var values := ["ENABLED" if _readings.get("production_available", false) else "INHIBITED",
		"%.1f / %.1f kW" % [power.x, power.y], "%.1f kW" % maxf(0.0, power.y - power.x)]
	var roles := ["muted", "warning" if limited else "accent", "warning" if limited else "muted"]
	for i in range(3):
		var rect := overview_summary_rect(i, size.x)
		target.draw_line(Vector2(rect.position.x, 3), Vector2(rect.position.x, 34), _color("border"))
		_right_ink(target, Vector2(rect.end.x, 12), labels[i], 10, "muted")
		_right_ink(target, Vector2(rect.end.x, 30), values[i] if known else "--", 15 if i > 0 else 12, roles[i])
	target.draw_line(Vector2(0, 37), Vector2(CANVAS.x + shift, 37), _color("border"))

# The fixed schematic's source remains native and ordered. Only captions
# in explicitly authored safe panel areas can cross subsequent geometry.
func _mimic_caption(source: Array, at: Vector2, value: String, pixels: int, role: String, safe: Rect2, right: bool = false) -> void:
	if right:
		at.x -= _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	source.append(["caption", [at, value, pixels, role], safe])

func _caption_bounds(entry: Array) -> Rect2:
	var pixels: int = entry[2]
	var at: Vector2 = entry[0]
	var extent := _font.get_string_size(entry[1], HORIZONTAL_ALIGNMENT_LEFT, -1, pixels)
	return Rect2(at - Vector2(0, _font.get_ascent(pixels)), Vector2(extent.x, _font.get_height(pixels))).grow(1.0)

func _prepare_mimic() -> void:
	_mimic_source_commands = _authored_mimic()
	_mimic_plan = []
	_mimic_caption_count = 0
	_mimic_bevel_plan = _annunciator_commands(true)
	var captions: Array = []
	for i in range(_mimic_source_commands.size()):
		var command: Array = _mimic_source_commands[i]
		var movable := false
		if command[0] == "caption" and command[2].has_area():
			var bounds := _caption_bounds(command[1])
			movable = command[2].encloses(bounds)
			# Never cross any potentially overlapping caption, including
			# the native-only titles and any font-dependent fallback.
			if movable:
				for j in range(_mimic_source_commands.size()):
					var other: Array = _mimic_source_commands[j]
					if i != j and other[0] == "caption" and bounds.intersects(_caption_bounds(other[1]), true):
						movable = false
						break
		if movable:
			captions.append(command[1])
		elif command[0] == "annunciators":
			_mimic_plan.append_array(_mimic_bevel_plan)
		else:
			_mimic_plan.append(command)
	_mimic_caption_count = captions.size()
	for entry in LogisticsResources.grouped_caption_plan(captions, _font):
		_mimic_plan.append(["caption", entry, Rect2()])

func _draw_mimic() -> void:
	var target := _mimic
	for command in _mimic_plan:
		match command[0]:
			"caption":
				var entry: Array = command[1]
				_ink(target, entry[0], entry[1], entry[2], entry[3])
			"rect":
				target.draw_rect(command[1], command[2], command[3], command[4])
			"line":
				target.draw_line(command[1], command[2], command[3], command[4])
			"multiline":
				target.draw_multiline(command[1], command[2], command[3], command[4])
			"dash":
				target.draw_dashed_line(command[1], command[2], command[3], 1.0, 5.0)
			"polyline":
				target.draw_polyline(command[1], command[2], 1.0)
			"circle":
				target.draw_circle(command[1], command[2], command[3])
			"texture":
				target.draw_texture_rect(command[1], command[2], command[3], command[4])

func _authored_mimic() -> Array:
	var source: Array = []
	for section in [[12, "01 / MATERIAL INTAKE"], [170, "02 / PREPARATION"], [392, "03 / PREPARED FEED"], [542, "04 / PRODUCTION"], [814, "05 / DISPATCH"]]:
		_mimic_caption(source, Vector2(section[0], 51), section[1], 10, "muted", Rect2(), false)
	_mimic_box(source, DEPOT_TERMINAL)
	_mimic_caption(source, DEPOT_TERMINAL.position + Vector2(8, 13), "STRATEGIC DEPOT", 11, "text_bright", DEPOT_TERMINAL.grow(-2.0), false)
	_mimic_caption(source, DEPOT_TERMINAL.position + Vector2(8, 26), "FEED / DIVERT", 10, "muted", DEPOT_TERMINAL.grow(-2.0), false)
	_mimic_box(source, RAW_CONTENTS)
	_mimic_caption(source, RAW_CONTENTS.position + Vector2(8, 13), "RAW CONTENTS", 11, "text_bright", RAW_CONTENTS.grow(-2.0), false)
	source.append(["line", RAW_CONTENTS.position + Vector2(5, 18), Vector2(RAW_CONTENTS.end.x - 5, RAW_CONTENTS.position.y + 18), _color("border"), -1.0])
	_mimic_box(source, EQUIPMENT_PANEL)
	_mimic_caption(source, EQUIPMENT_PANEL.position + Vector2(6, 12), "EQUIPMENT CONTROL", 10, "muted", EQUIPMENT_PANEL.grow(-2.0), false)
	_mimic_box(source, RETURN_LABEL)
	_mimic_caption(source, RETURN_LABEL.position + Vector2(8, 13), "DRONE RETURNS", 11, "text_bright", RETURN_LABEL.grow(-2.0), false)
	source.append(["line", RETURN_LABEL.position + Vector2(5, 18), Vector2(RETURN_LABEL.end.x - 5, RETURN_LABEL.position.y + 18), _color("border"), -1.0])
	_mimic_pipe(source, [Vector2(HOPPER.get_center().x, RETURN_LABEL.position.y), Vector2(HOPPER.get_center().x, HOPPER.end.y)])
	var overflow := _overflow_route()
	var crossing_y := HOPPER.get_center().y
	var crossing_x := overflow[0].x
	_mimic_pipe(source, [overflow[0], Vector2(crossing_x, crossing_y + 4.0)], true)
	_mimic_pipe(source, [Vector2(crossing_x, crossing_y - 4.0), overflow[1], overflow[2]], true)
	var strategic_start := _strategic_start()
	_mimic_pipe(source, [strategic_start, Vector2(STRATEGIC_BUS_X, strategic_start.y)], true)
	# Break the dashed vertical route at solid prepared-feed crossings.
	# Each strategic inlet is offset from the solid inlet.
	var strategic_y := strategic_start.y
	for i in range(4):
		var inlet := _strategic_inlet(i)
		_mimic_pipe(source, [Vector2(STRATEGIC_BUS_X, strategic_y), Vector2(STRATEGIC_BUS_X, inlet.y)], true)
		_mimic_pipe(source, [Vector2(STRATEGIC_BUS_X, inlet.y), inlet], true)
		if i < 3:
			var crossing := _prepared_inlet(i).y
			_mimic_pipe(source, [Vector2(STRATEGIC_BUS_X, inlet.y), Vector2(STRATEGIC_BUS_X, crossing - 3.0)], true)
			strategic_y = crossing + 3.0
	# Independent pair manifolds: no cross-pair paths.
	for pair in range(2):
		var first := _prepared_inlet(pair * 2)
		var second := _prepared_inlet(pair * 2 + 1)
		_mimic_pipe(source, [Vector2(PREPARED_BUS_X, first.y), Vector2(PREPARED_BUS_X, second.y)])
	# Single common output manifold, not four superimposed trunks.
	_mimic_pipe(source, [Vector2(OUTPUT_BUS_X, LINE_RECTS[0].get_center().y), Vector2(OUTPUT_BUS_X, LINE_RECTS[3].get_center().y)])
	_mimic_pipe(source, [Vector2(OUTPUT_BUS_X, EXPORT.get_center().y), Vector2(EXPORT.position.x, EXPORT.get_center().y)])
	_mimic_caption(source, Vector2(309, 72), "STRATEGIC FEED BYPASS", 10, "muted", Rect2(), false)
	_mimic_pipe(source, Array(_intake_route()))
	_mimic_pipe(source, [Vector2(RECLAIM.end.x, RECLAIM.get_center().y), Vector2(PREPARE_BUS_X, RECLAIM.get_center().y)])
	_mimic_pipe(source, [Vector2(PREPARE_BUS_X, BUFFERS[0].get_center().y), Vector2(PREPARE_BUS_X, BUFFERS[3].get_center().y)])
	for i in range(4):
		var buffer: Rect2 = BUFFERS[i]
		var line: Rect2 = LINE_RECTS[i]
		var y := buffer.get_center().y
		var ly := line.get_center().y
		_mimic_pipe(source, [Vector2(PREPARE_BUS_X, y), Vector2(buffer.position.x, y)])
		_mimic_pipe(source, [Vector2(buffer.end.x, y), Vector2(PREPARED_BUS_X, y), _prepared_inlet(i)])
		source.append(["circle", Vector2(PREPARED_BUS_X, y), 2.0, _color("border_bright")])
		_mimic_pipe(source, [Vector2(line.end.x, ly), Vector2(OUTPUT_BUS_X, ly)])
		source.append(["circle", Vector2(OUTPUT_BUS_X, ly), 2.0, _color("border_bright")])
		_mimic_box(source, buffer)
		_mimic_box(source, line)
		_mimic_caption(source, buffer.position + Vector2(6, 12), "BUF-0%d" % (i + 1), 10, "muted", buffer.grow(-2.0), false)
		_mimic_caption(source, Vector2(buffer.end.x - 6, buffer.position.y + 12), SHORT[i], 11, "text_bright", buffer.grow(-2.0), true)
		_mimic_caption(source, line.position + Vector2(7, 14), Plant.LINES[i], 13, "text_bright", line.grow(-2.0), false)
	_mimic_box(source, HOPPER)
	_mimic_caption(source, HOPPER.position + Vector2(8, 15), "IMP-01", 14, "text_bright", Rect2(HOPPER.position + Vector2(2, 2), Vector2(HOPPER.size.x - 4, 36)), false)
	_mimic_caption(source, HOPPER.position + Vector2(8, 28), "RAW HOPPER", 11, "muted", Rect2(HOPPER.position + Vector2(2, 2), Vector2(HOPPER.size.x - 4, 36)), false)
	var outline := PackedVector2Array()
	for point in [Vector2(16, 40), Vector2(114, 40), Vector2(114, 117), Vector2(87, 131), Vector2(43, 131), Vector2(16, 117), Vector2(16, 40)]:
		outline.append(HOPPER.position + point)
	source.append(["polyline", outline, _color("border_bright")])
	for units in [50, 100, 150]:
		var y := _hopper_level(units)
		source.append(["line", HOPPER.position + Vector2(117, y), HOPPER.position + Vector2(123, y), _color("muted"), -1.0])
	_mimic_box(source, RECLAIM, "border_bright")
	_mimic_caption(source, RECLAIM.position + Vector2(8, 20), "RCL-01", 17, "text_bright", Rect2(RECLAIM.position + Vector2(2, 2), Vector2(RECLAIM.size.x - 4, 40)), false)
	_mimic_caption(source, RECLAIM.position + Vector2(8, 35), "RECLAIMATOR", 11, "muted", Rect2(RECLAIM.position + Vector2(2, 2), Vector2(RECLAIM.size.x - 4, 40)), false)
	source.append(["texture", RCL_ART, Rect2(RECLAIM.position + Vector2(12, 44), Vector2(164, 92)), false, _color("border_bright")])
	_mimic_box(source, EXPORT)
	_mimic_caption(source, EXPORT.position + Vector2(8, 17), "EXP-01", 14, "text_bright", EXPORT.grow(-2.0), false)
	_mimic_caption(source, EXPORT.position + Vector2(8, 31), "FINISHED STAGE", 11, "muted", EXPORT.grow(-2.0), false)
	_mimic_box(source, EXPORT_STATUS)
	_mimic_caption(source, EXPORT_STATUS.position + Vector2(8, 14), "EXPORT STATUS", 11, "text_bright", Rect2(EXPORT_STATUS.position + Vector2(2, 2), Vector2(EXPORT_STATUS.size.x - 4, 16)), false)
	source.append(["line", EXPORT_STATUS.position + Vector2(5, 20), Vector2(EXPORT_STATUS.end.x - 5, EXPORT_STATUS.position.y + 20), _color("border"), -1.0])
	var export_x := EXPORT.get_center().x
	_mimic_pipe(source, [Vector2(export_x, EXPORT.end.y), Vector2(export_x, WAREHOUSE_LINK.position.y)])
	source.append(["annunciators"])
	# A thin division rule with inset equipment labels, no bank headings.
	source.append(["line", Vector2(12, ANNUNCIATOR_RULE_Y), Vector2(948, ANNUNCIATOR_RULE_Y), _color("border"), -1.0])
	for i in range(4):
		var label := _line_label_rect(i)
		_mimic_box(source, label)
		var width := _font.get_string_size(Plant.LINES[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		_mimic_caption(source, label.get_center() + Vector2(-width * 0.5, 3.5), Plant.LINES[i], 10, "text_bright", Rect2(), false)
	return source

func _gauge(target: CanvasItem, bounds: Rect2, ratio: float, known: bool, role: String = "accent", segments: int = 10) -> void:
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

# One ordered native source for each lens, including exact observed text.
func _lamp_commands(bounds: Rect2, legend: String, active: bool, role: String, known: bool = true) -> Array:
	var inner := _lamp_face_rect(bounds)
	var face := _color(role) if active else _color("panel").lerp(_color("panel_alt"), 0.45)
	var ink := "background" if active else ("muted" if known else "border_bright")
	var value := legend if known or active else legend + " ?"
	var width := _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
	return [["rect", inner, face, true, -1.0],
		["line", inner.position, inner.position + Vector2(inner.size.x - 1.0, 0), face.lerp(Color.WHITE, 0.17), -1.0],
		["line", Vector2(inner.position.x, inner.end.y - 1.0), inner.end - Vector2.ONE, face.lerp(Color.BLACK, 0.22), -1.0],
		["caption", [inner.get_center() + Vector2(-width * 0.5, 3), value, 10, ink]]]

# Reorder only within this authored bank. Include actual caption extents
# and a conservative hairline margin in each independent lens footprint.
# If platform fonts or geometry overlap, replay the whole native bank.
func _lamp_plan(groups: Array, grouped: bool) -> Array:
	var native: Array = []
	var coverage: Array[Rect2] = []
	for group in groups:
		native.append_array(group)
		var inner: Rect2 = group[0][1]
		coverage.append(inner.grow(1.0).merge(_caption_bounds(group[3][1])))
	if not grouped:
		return native
	for i in range(coverage.size()):
		for j in range(i + 1, coverage.size()):
			if coverage[i].intersects(coverage[j], true):
				return native
	var result: Array = []
	for group in groups:
		result.append(group[0])
	# Separate upper/lower passes preserve per-lens painter order. Exact
	# color groups use the same negative-width native line endpoints.
	for edge in [1, 2]:
		var colors: Dictionary = {}
		for group in groups:
			var command: Array = group[edge]
			var color: Color = command[3]
			if not colors.has(color):
				colors[color] = []
			colors[color].append(command)
		for color in colors:
			var plan := StrokeBatch.prepare(colors[color], false)
			result.append_array(plan.commands)
	# All captions use the same native font size. Submit them consecutively
	# after their own lens edges; no caption crosses another lens footprint.
	for group in groups:
		result.append(group[3])
	return result

func _draw_lamp_bank(target: CanvasItem, groups: Array) -> void:
	for command in _lamp_plan(groups, true):
		match command[0]:
			"rect":
				target.draw_rect(command[1], command[2], command[3], command[4])
			"line":
				target.draw_line(command[1], command[2], command[3], command[4])
			"multiline":
				target.draw_multiline(command[1], command[2], command[3], command[4])
			"caption":
				var entry: Array = command[1]
				_ink(target, entry[0], entry[1], entry[2], entry[3])

# A display of actual committed work, not a fictional warehouse order queue.
# The carrier takes precedence over any subsequent local batch.
func _export_status_rows(reading: Dictionary) -> Array:
	var transfer: Dictionary = reading.get("transfer", {})
	var exp: Dictionary = reading.get("equipment", {}).get(Plant.EXP, {})
	var work: Dictionary = exp.get("work", {})
	var phase: String = transfer.get("phase", "")
	var category := ""
	var units := 0
	var detail := ""
	if transfer.get("reporting", false) and phase != "IDLE" and not phase.is_empty():
		category = str(transfer.get("category", ""))
		units = int(transfer.get("units", 0))
		if phase == "IN TRANSIT":
			detail = "ARRIVAL 00:%02d" % int(transfer.get("remaining", 0))
		elif phase == "WAIT RECEIPT":
			phase = "AWAIT RECEIPT"
			detail = "AT RECEIVER"
		elif phase in ["RECEIVING", "RECEIPT PAUSED"]:
			detail = "AT RECEIVER"
	elif exp.get("reporting", false) and not work.is_empty():
		category = str(work.get("category", ""))
		units = int(work.get("units", 0))
		if not exp.get("maintenance", {}).is_empty() or exp.get("status") in ["FAULT", "RESTORING", "BLOCKED"] and int(work.get("remaining", 0)) > 0:
			phase = "LOAD PAUSED"
		elif int(work.get("remaining", 0)) == 0:
			phase = "READY TO RELEASE"
		else:
			phase = "LOADING"
			var seconds := int(work.get("remaining", 0))
			detail = "LOAD %02d:%02d" % [floori(float(seconds) / 60.0), seconds % 60]
	elif not transfer.get("reporting", false):
		phase = "NO TELEMETRY"
	elif not reading.get("production_available", false):
		phase = "INHIBITED"
	elif exp.get("status") == "OFF":
		phase = "EXPORT OFF"
	elif not exp.get("reporting", false):
		phase = "EXPORT UNAVAILABLE"
	elif exp.get("status") in ["FAULT", "RESTORING", "BLOCKED"]:
		phase = str(exp.status)
	else:
		phase = "IDLE"
	var quantity := ""
	if not category.is_empty():
		var transported: bool = transfer.get("reporting", false) and transfer.get("phase", "IDLE") != "IDLE" and not String(transfer.get("phase", "")).is_empty()
		quantity = "%02d CARGO" % units if transported else "%02d COMMITTED" % units
	return [phase, category if not category.is_empty() else ("--" if phase in ["NO TELEMETRY", "EXPORT UNAVAILABLE"] else "NO ACTIVE BATCH"), quantity, detail]

func _draw_export_status(target: CanvasItem, rows: Array) -> void:
	var phase: String = rows[0]
	var role := "accent" if phase in ["LOADING", "IN TRANSIT", "RECEIVING", "READY TO RELEASE"] else ("alert_caution" if phase in ["AWAIT RECEIPT", "RECEIPT PAUSED", "LOAD PAUSED", "FAULT", "BLOCKED", "RESTORING"] else "muted")
	_ink(target, EXPORT_STATUS.position + Vector2(8, 34), phase, 10, role)
	_ink(target, EXPORT_STATUS.position + Vector2(8, 48), rows[1], 11, "text")
	_ink(target, EXPORT_STATUS.position + Vector2(8, 61), rows[2], 10, "text_bright")
	_ink(target, EXPORT_STATUS.position + Vector2(8, 74), rows[3], 10, "muted")

func _operation_detail(entry: Dictionary) -> String:
	if entry.get("status") == "OFF":
		return "DISABLED"
	if entry.get("blocked_cause") == "POWER":
		return "POWER LIMITED"
	if not entry.get("reporting", false):
		return "NO TELEMETRY"
	var maintenance: Dictionary = entry.get("maintenance", {})
	if not maintenance.is_empty():
		return "%s / %02d s" % [maintenance.get("phase", "SERVICE"), int(maintenance.get("remaining", 0))]
	if entry.has("blocked_cause"):
		return str(entry.blocked_cause)
	var admission: Dictionary = entry.get("admission", {})
	if admission.has("remaining"):
		var seconds := int(admission.remaining)
		return "%s / %02d:%02d" % [admission.reason, floori(float(seconds) / 60.0), seconds % 60]
	return str(admission.get("reason", "NO ACTIVE BATCH"))

func _plant_annunciators(reading: Dictionary) -> Dictionary:
	var equipment: Dictionary = reading.get("equipment", {})
	var imp: Dictionary = equipment.get(Plant.IMP, {})
	var rcl: Dictionary = equipment.get(Plant.RCL, {})
	var exp: Dictionary = equipment.get(Plant.EXP, {})
	var transfer: Dictionary = reading.get("transfer", {})
	var finished: Dictionary = reading.get("finished", {})
	var limited := false
	for entry in equipment.values():
		limited = limited or float(entry.get("delivered_kw", 0.0)) + Plant.EPS < float(entry.get("requested_kw", 0.0))
	var blocked: bool = exp.get("status") == "BLOCKED" or (transfer.get("reporting", false) and transfer.get("phase") in ["WAIT RECEIPT", "RECEIPT PAUSED"])
	var stage_full: bool = finished.get("reporting", false) and int(finished.get("total", 0)) + int(finished.get("reserved", 0)) >= Plant.FINISHED_CAPACITY
	return {"flags": [imp.get("diagnosed_fault", false), rcl.get("diagnosed_fault", false), blocked, stage_full, limited, imp.has("strategic_feed_available") and not imp.strategic_feed_available],
		"known": [imp.has("diagnosed_fault"), rcl.has("diagnosed_fault"), blocked or (exp.get("reporting", false) and transfer.get("reporting", false)), finished.get("reporting", false), not reading.is_empty(), imp.has("strategic_feed_available")]}

func _line_annunciators(entry: Dictionary) -> Dictionary:
	return {"flags": [entry.has("enabled") and not entry.enabled, entry.get("diagnosed_fault", false), entry.get("restoring_tooling", false)],
		"known": [entry.has("enabled"), entry.has("diagnosed_fault"), entry.has("restoring_tooling")]}

# Compact, observed registers. Actual active scrap cargos are bounded by
# the six repair drones, independent of the installed target catalogue.
func _draw_raw_contents(target: CanvasItem, raw: Dictionary) -> void:
	var known: bool = raw.get("reporting", false)
	var counts: Dictionary = raw.get("counts", {})
	for i in range(4):
		var pos := RAW_CONTENTS.position + Vector2(7 + (i % 2) * 62, 33 + floori(float(i) / 2.0) * 17)
		_ink(target, pos, SHORT[i], 10, "muted")
		_right_ink(target, pos + Vector2(54, 0), "%03d" % int(counts.get(Plant.CATEGORIES[i], 0)) if known else "---", 11, "text_bright" if known else "muted")

static func drone_return_rows(observation: Dictionary) -> Array:
	var result := []
	if not observation.get("reporting", false):
		return result
	for record in observation.get("rows", []):
		var index := Plant.CATEGORIES.find(record.category)
		var category: String = SHORT[index] if index >= 0 else "?"
		var seconds: int = record.remaining
		var amount := "%02d %s" % [record.units, category]
		result.append([str(record.drone), amount, str(record.phase), "%02d:%02d" % [floori(float(seconds) / 60.0), seconds % 60]])
	return result

# Five/six active routes use two columns of three rows, with an explicit
# phase key. Keep the existing detailed register for ordinary loads.
static func compact_drone_return_rows(rows: Array) -> Array:
	var result := []
	for row in rows:
		var amount: String = row[1]
		var compact_amount := amount.get_slice(" ", 0) + amount.get_slice(" ", 1).left(1)
		# Distinguish electrical/electronics without relying on color.
		if amount.ends_with("ELTR"):
			compact_amount = amount.get_slice(" ", 0) + "T"
		result.append("%s %s %s %s" % [row[0], compact_amount, "P" if row[2] == "AWAIT PICKUP" else "R", row[3]])
	return result

func _draw_drone_returns(target: CanvasItem, known: bool, rows: Array) -> void:
	if not known:
		_ink(target, RETURN_LABEL.position + Vector2(8, 37), "NO DATA", 12, "muted")
		return
	if rows.is_empty():
		_ink(target, RETURN_LABEL.position + Vector2(8, 37), "STANDBY", 12, "muted")
		return
	if rows.size() > 4:
		_right_ink(target, Vector2(RETURN_LABEL.end.x - 5, RETURN_LABEL.position.y + 13), "P PICKUP / R RETURN", 8, "muted")
		var compact := compact_drone_return_rows(rows)
		for i in range(compact.size()):
			var x := RETURN_LABEL.position.x + 5.0 + (i % 2) * 98.0
			var y := RETURN_LABEL.position.y + 29.0 + floori(float(i) / 2.0) * 14.0
			_ink(target, Vector2(x, y), compact[i], 9, "muted" if rows[i][2] == "AWAIT PICKUP" else "accent")
		return
	for i in range(rows.size()):
		var row: Array = rows[i]
		var dense := rows.size() > 3
		var y := RETURN_LABEL.position.y + (27 + i * 11 if dense else 29 + i * 14)
		var pixels := 9 if dense else 10
		var role := "muted" if row[2] == "AWAIT PICKUP" else "accent"
		_ink(target, Vector2(RETURN_LABEL.position.x + 6, y), row[0], pixels, "text_bright")
		_ink(target, Vector2(RETURN_LABEL.position.x + 43, y), row[1], pixels, role)
		_ink(target, Vector2(RETURN_LABEL.position.x + 96, y), row[2], 9, role)
		_right_ink(target, Vector2(RETURN_LABEL.end.x - 5, y), row[3], pixels, "text_bright")

func _equipment_feedback_message() -> String:
	return _feedback if not _feedback.is_empty() else ("NO SELECTION" if selected_id.is_empty() else selected_id + " / " + str(_entry(selected_id).get("status", "UNAVAILABLE")))

func _draw_equipment_feedback(target: CanvasItem, message: String) -> void:
	var width := EQUIPMENT_PANEL.size.x - 12.0
	var pixels := 10
	while pixels > 9 and _font.get_string_size(message, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x > width:
		pixels -= 1
	while not message.is_empty() and _font.get_string_size(message, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x > width:
		message = message.substr(0, message.length() - 1)
	_ink(target, EQUIPMENT_PANEL.position + Vector2(6, 25), message, pixels, "muted")

# Project only actual visible dependencies. These immutable section values
# drive both invalidation and drawing, so keys cannot drift from the author.
# Whole-section order is the original native register sequence; the lens
# bank remains one grouped, overlap-guarded draw.
func _register_values(index: int) -> Array:
	match index:
		0:
			var rows := []
			for id in Plant.IDS:
				var entry := _entry(id)
				rows.append([entry.get("status", "UNAVAILABLE"), _status_role(entry), id == selected_id])
			return rows
		1:
			var raw: Dictionary = _readings.get("raw", {})
			var known: bool = raw.get("reporting", false)
			return [{"reporting": known, "total": int(raw.get("total", 0)) if known else 0,
				"counts": raw.get("counts", {}).duplicate() if known else {}}]
		2:
			var observed: Dictionary = _readings.get("drone_returns", {})
			return [bool(observed.get("reporting", false)), drone_return_rows(observed)]
		3:
			var rcl := _entry(Plant.RCL)
			var job: Dictionary = rcl.get("work", {})
			var label := "PREPARE %02d RAW" % job.units if not job.is_empty() and rcl.get("maintenance", {}).is_empty() and not rcl.has("blocked_cause") else _operation_detail(rcl)
			return [label, _work_progress(Plant.RCL, job), rcl.get("reporting", false)]
		8:
			var finished: Dictionary = _readings.get("finished", {})
			var known: bool = finished.get("reporting", false)
			return [known, int(finished.get("total", 0)) if known else 0, int(finished.get("reserved", 0)) if known else 0, _export_status_rows(_readings)]
		9:
			var lamps := [_plant_annunciators(_readings)]
			for id in Plant.LINES:
				lamps.append(_line_annunciators(_entry(id)))
			return lamps
		10:
			return [_equipment_feedback_message()]
		_:
			var i := index - 4
			var store: Dictionary = _readings.get("prepared", {}).get(Plant.CATEGORIES[i], {})
			var known: bool = store.get("reporting", false)
			var id: String = Plant.LINES[i]
			var entry := _entry(id)
			var job: Dictionary = entry.get("work", {})
			var label := _operation_detail(entry)
			if not job.is_empty() and not entry.has("blocked_cause") and entry.get("maintenance", {}).is_empty():
				label = "%s / %s" % [job.category, job.mode]
			return [known, int(store.get("stored", 0)) if known else 0, label,
				_work_progress(id, job), entry.get("reporting", false), _status_role(entry), not job.is_empty()]

func _sync_registers() -> void:
	if not is_instance_valid(_registers):
		return
	var capture: Profiler = presentation_profiler.call() if presentation_profiler.is_valid() else null
	var changed := 0
	for index in range(_register_layers.size()):
		var values := _register_values(index)
		var key := [palette_id, _font, values]
		if key != _register_keys[index]:
			_register_keys[index] = key
			_register_layers[index].queue_redraw()
			changed += 1
	if capture != null:
		capture.record_region_work("register_sections_changed", changed, "reclamation.native")
		capture.record_region_work("register_sections_retained", _register_layers.size() - changed, "reclamation.native")

func _draw_register_section(index: int, target: CanvasItem) -> void:
	if _register_keys[index].is_empty():
		return
	var values: Array = _register_keys[index][2]
	match index:
		0:
			for i in range(Plant.IDS.size()):
				var bounds := _equipment_rect(Plant.IDS[i])
				var row: Array = values[i]
				_right_ink(target, Vector2(bounds.end.x - 6, bounds.position.y + 15), row[0], 10, row[1])
				if row[2]:
					target.draw_rect(bounds.grow(2), _color("text_bright"), false, 1.0)
		1:
			var raw: Dictionary = values[0]
			var known: bool = raw.reporting
			_ink(target, HOPPER.position + Vector2(16, 155), "%03d / 200" % raw.total if known else "--- / 200", 15, "accent" if known else "muted")
			_draw_hopper_fill(target, raw.total, known)
			_draw_raw_contents(target, raw)
		2:
			_draw_drone_returns(target, values[0], values[1])
		3:
			_ink(target, RECLAIM.position + Vector2(10, 150), values[0], 11, "muted")
			_gauge(target, Rect2(RECLAIM.position + Vector2(10, 159), Vector2(168, 12)), values[1], values[2])
		8:
			var known: bool = values[0]
			_ink(target, EXPORT.position + Vector2(16, 55), "%02d / 20" % values[1] if known else "-- / 20", 17, "text_bright")
			_gauge(target, Rect2(EXPORT.position + Vector2(10, 65), Vector2(114, 13)), float(values[1]) / 20.0, known)
			_ink(target, EXPORT.position + Vector2(10, 98), "%d RESERVED" % values[2] if known else "NO TELEMETRY", 11, "muted")
			_draw_export_status(target, values[3])
		9:
			var lens_groups: Array = []
			for i in range(6):
				lens_groups.append(_lamp_commands(_plant_lamp_rect(i), PLANT_LAMPS[i], values[0].flags[i], "alert_warning" if i < 2 else "alert_caution", values[0].known[i]))
			for i in range(4):
				var line_lamps: Dictionary = values[i + 1]
				for row in range(3):
					lens_groups.append(_lamp_commands(_line_lamp_rect(i, row), LINE_LAMPS[row], line_lamps.flags[row], "alert_warning" if row == 1 else "alert_caution", line_lamps.known[row]))
			_draw_lamp_bank(target, lens_groups)
		10:
			_draw_equipment_feedback(target, values[0])
		_:
			var i := index - 4
			var buffer: Rect2 = BUFFERS[i]
			var known: bool = values[0]
			_gauge(target, Rect2(buffer.position + Vector2(6, 22), Vector2(55, 13)), float(values[1]) / 10.0, known)
			_right_ink(target, Vector2(buffer.end.x - 5, buffer.end.y - 9), "%d/10" % values[1] if known else "--", 11, "text")
			var line: Rect2 = LINE_RECTS[i]
			_ink(target, line.position + Vector2(7, 29), values[2], 11, "muted")
			_gauge(target, Rect2(line.position + Vector2(7, 36), Vector2(178, 13)), values[3], values[4], values[5], 12)
			_right_ink(target, Vector2(line.end.x - 7, line.position.y + 47), "%d%%" % roundi(float(values[3]) * 100.0) if values[6] else "--", 11, "muted")

func _active(id: String) -> bool:
	var entry := _entry(id)
	return entry.get("status") == "ACTIVE" and int(entry.get("work", {}).get("remaining", 0)) > 0 and entry.get("maintenance", {}).is_empty() and float(entry.get("delivered_kw", 0.0)) + Plant.EPS >= float(entry.get("requested_kw", 0.0))

func _rebuild_flows() -> void:
	_flow_routes.clear()
	if int(_readings.get("drone_returns", {}).get("recent_diverted", 0)) > 0:
		_flow_routes.append(_overflow_route())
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
					# Preserve the nonjoining intake crossing for overflow particles.
					if route[0].y != RETURN_LABEL.position.y or absf(at.y - HOPPER.get_center().y) > 4.0:
						_motion.draw_rect(Rect2(at - Vector2(2, 1), Vector2(4, 2)), _color("accent"))
					break
				offset -= length
