extends "res://ui/logistics_page.gd"
## First live warehouse schematic. Fixed geometry, stock and telemetry
## overlays, two retained carriage glyphs, native target-bound hit controls.
## Detached warehouse observations; bounded frame motion only for visible glyphs.
signal equipment_command_requested(action: String, target: String)
signal maintenance_service_requested(kind: String, target: String)
const MaintenanceOverlay = preload("res://ui/maintenance_overlay.gd")
var maintenance_service_provider: Callable
var presentation_profiler: Callable
# Set only before construction of an isolated diagnostic case.
var isolation_omit := "none"
var _maintenance: MaintenanceOverlay
const Model = preload("res://simulation/logistics/warehouse_system.gd")
const RailTopology = preload("res://ui/warehouse_rail_topology.gd")
const VisualRoutes = preload("res://ui/warehouse_visual_routes.gd")
const SERVICE := "logistics_warehouse"
# Shared immutable white/alpha artwork; logical slot geometry is authored
# against its viewBox. No material quantities or containers in the SVG.
const RACK_ART = preload("res://assets/illustrations/warehouse_storage_rack.svg")
const RACK_ART_SIZE := Vector2(190, 90)
const RACK_LABEL_HEIGHT := 22.0
const RACK_GAUGE_SIZE := Vector2(78, 10)
const RACK_GAUGE_SEGMENTS := 5
const RACK_SLOT_COLUMNS := 5
const RACK_SLOT_ROWS := 3
const RACK_SLOT_COUNT := RACK_SLOT_COLUMNS * RACK_SLOT_ROWS
const RACK_SLOT_ORIGIN := Vector2(13, 9)
const RACK_SLOT_PITCH := Vector2(33, 24)
const RACK_SLOT_SIZE := Vector2(29, 18)
# Imported 4x white/alpha masks preserve the three original palette roles.
# Non-overlapping slot extents allow same-texture passes without reordering
# any overlapping cassette components. No per-page raster target.
const CASSETTE_MASKS := [
	preload("res://assets/illustrations/warehouse_cassette_fill.svg"),
	preload("res://assets/illustrations/warehouse_cassette_outline.svg"),
	preload("res://assets/illustrations/warehouse_cassette_mark.svg")
]
const CASSETTE_ROLES := ["active_bg", "border_bright", "text"]
# Original equipment footprints; fewer, taller storage bays.
const RACKS := [Rect2(280, 48, 190, 113), Rect2(490, 48, 190, 113),
	Rect2(280, 207, 190, 113), Rect2(490, 207, 190, 113)]
const STATIONS := [Rect2(12, 108, 108, 150), Rect2(840, 108, 108, 150)]
const FACILITY_LINKS := [Rect2(12, 74, 108, 24), Rect2(840, 74, 108, 24)]
const LINK_DESTINATIONS := ["logistics_reclamation", "logistics_service"]
const DOCK_RECTS := [Rect2(149, 242, 108, 78), Rect2(703, 242, 108, 78)]
const PANELS := [Rect2(12, 336, 290, 94), Rect2(658, 336, 290, 94)]
const INVENTORY_PANEL := Rect2(314, 336, 332, 94)
const TRANSFER_PANELS := [Rect2(132, 48, 136, 113), Rect2(692, 48, 136, 113)]
const MATERIAL_SHORT := ["EL", "EC", "ME", "ST"]
const MATERIAL_ROLES := ["text_bright", "accent", "muted", "border_bright"]
const PANEL_PROGRESS := Rect2(8, 61, 132, 5)
const HANDLER_CONTROL := Rect2(8, 69, 133, 22)
const DOCK_CONTROL := Rect2(149, 69, 133, 22)
const RAIL_Y = RailTopology.RAIL_Y
# Fixed 4x transparent rail atlas, tightly packed per path and palette role.
# Keep native rail geometry for reference and fallback if topology changes.
const RAIL_MASK_ATLAS = preload("res://assets/illustrations/warehouse_rail_masks.svg")
const RAIL_MASK_SIZE := Vector2(2912, 532)
const RAIL_MASK_DESTS := [
	Rect2(118, 168, 724, 10),
	Rect2(118, 189, 724, 10),
	Rect2(268, 168, 85, 31),
	Rect2(198, 189, 68, 81),
	Rect2(607, 168, 85, 31),
	Rect2(694, 189, 68, 81)
]
const RAIL_MASK_SOURCES := [
	[Rect2(8, 8, 2896, 40), Rect2(8, 56, 2896, 40)],
	[Rect2(8, 104, 2896, 40), Rect2(8, 152, 2896, 40)],
	[Rect2(8, 200, 340, 124), Rect2(356, 200, 340, 124)],
	[Rect2(704, 200, 272, 324), Rect2(984, 200, 272, 324)],
	[Rect2(1264, 200, 340, 124), Rect2(1612, 200, 340, 124)],
	[Rect2(1960, 200, 272, 324), Rect2(2240, 200, 272, 324)]
]
const RAIL_MASK_CENTERLINES := [
	[Vector2(120, 173), Vector2(840, 173)],
	[Vector2(120, 194), Vector2(840, 194)],
	[Vector2(271, 194), Vector2(278.475, 193.587), Vector2(285.463, 192.444), Vector2(292.063, 190.719), Vector2(298.37, 188.556), Vector2(304.484, 186.101), Vector2(310.5, 183.5), Vector2(316.516, 180.899), Vector2(322.63, 178.444), Vector2(328.938, 176.281), Vector2(335.537, 174.556), Vector2(342.525, 173.413), Vector2(350, 173)],
	[Vector2(203, 268), Vector2(203, 242), Vector2(203.55, 236.434), Vector2(205.153, 230.806), Vector2(207.734, 225.219), Vector2(211.222, 219.778), Vector2(215.543, 214.587), Vector2(220.625, 209.75), Vector2(226.394, 205.372), Vector2(232.778, 201.556), Vector2(239.703, 198.406), Vector2(247.097, 196.028), Vector2(254.887, 194.524), Vector2(263, 194)],
	[Vector2(689, 194), Vector2(681.525, 193.587), Vector2(674.537, 192.444), Vector2(667.938, 190.719), Vector2(661.63, 188.556), Vector2(655.516, 186.101), Vector2(649.5, 183.5), Vector2(643.484, 180.899), Vector2(637.37, 178.444), Vector2(631.063, 176.281), Vector2(624.463, 174.556), Vector2(617.475, 173.413), Vector2(610, 173)],
	[Vector2(757, 268), Vector2(757, 242), Vector2(756.45, 236.434), Vector2(754.847, 230.806), Vector2(752.266, 225.219), Vector2(748.778, 219.778), Vector2(744.457, 214.587), Vector2(739.375, 209.75), Vector2(733.606, 205.372), Vector2(727.222, 201.556), Vector2(720.297, 198.406), Vector2(712.903, 196.028), Vector2(705.113, 194.524), Vector2(697, 194)]
]
const STATION_IDS := [Model.RECEIVING, Model.DISPATCH]
# Replaceable top-down assets: dock entrance (54,0), bay center (54,26),
# handler local long axis +X; cargo cradle is centered on the anchor.
const DOCK_ART = preload("res://assets/illustrations/warehouse_dock.svg")
const DOCK_ENGAGED_ART = preload("res://assets/illustrations/warehouse_dock_engaged.svg")
const HANDLER_ART = preload("res://assets/illustrations/warehouse_handler.svg")
const DOCK_ART_SIZE := Vector2(108, 66)
const DOCK_PARK_ANCHOR := Vector2(54, 26)
const DOCK_BAY_RECT := Rect2(41, 2, 26, 49)
const CAR_RECT := Rect2(-20, -9, 40, 18)
const CAR_CARGO_RECT := Rect2(-8, -5, 16, 10)
var _readings: Dictionary = {}
var selected_id := ""
var hit_buttons: Dictionary = {}
var _hits: Dictionary = {}
var _command_targets: Dictionary = {}
var _chrome: Node2D
var _chrome_key: Array = []
var _structure: Node2D
var _dock_layers: Array[Node2D] = []
var _obstruction_layer: Node2D
var _obstruction_key: Array = []
var _dock_fault_labels: Array[Node2D] = []
var _handler_fault_labels: Array[Node2D] = []
const FAULT_PULSE_SECONDS := 1.6
const FAULT_PULSE_MIN := 0.45
var _fault_pulse_elapsed := 0.0
var _dock_engaged: Array[bool] = [false, false]
var _stock_layer: Node2D
var _readout_layer: Node2D
var _selection_layer: Node2D
var _carriages: Array[Node2D] = []
var _carriage_keys: Array = [[], []]
# Shared station-scoped presentation memory; only last OBSERVED poses.
# Not serialized, not an authority on physical positions or cargo.
var last_observed_poses: Dictionary = {}
var _stock_key: Array = []
var _readout_key: Array = []
var _idle_publications_skipped := 0
var _readout_invalidations := 0
var _feedback := ""
var _feedback_rejected := false
var _layout_key: Array = []
var _rail_topology := RailTopology.new()
var _rail_paths: Array[PackedVector2Array] = []
var _rail_mask_compatible := false
# Fixed text only. Source and reordered plan have the same baselines,
# values, sizes and palette roles; no cached glyph raster or telemetry.
var _collecting_fixed_captions := false
var _fixed_caption_source: Array = []
var _fixed_caption_plan: Array = []
# Preserve plans across workspace reconstruction within this station.
# Only presentation state; no authority or persisted route reservations.
var route_memory: Dictionary = {}
# Set at construction only for the isolated continuous developer workload.
var traversal_preview := false
var _task_plans: Array[Dictionary] = [{}, {}]
var _position_limited: Array[bool] = [false, false]
const POSITION_MARKER_RECT := Rect2(-13, -9, 26, 18)
var _marker_offsets: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
const RETURN_SECONDS := Model.RETURN_SECONDS
var _observed_second := -1
var _motion_rate := 0
var _visual_extra := 0.0
var _motion_offsets: Array[float] = [0.0, 0.0]
var _returns: Array[Dictionary] = [{}, {}]
var _motion_entries: Array = [{}, {}]
var _motion_plans: Array[Dictionary] = [{}, {}]

func _init(palette: String = "amber") -> void:
	super(palette, SERVICE, false)
	mouse_filter = Control.MOUSE_FILTER_STOP

func _ready() -> void:
	set_process(false)
	_rail_paths = _rail_topology.drawing_paths()
	_rail_mask_compatible = rail_mask_matches(_rail_paths)
	_chrome = _layer("WarehouseHeader", _draw_header)
	_structure = _layer("WarehouseStructure", _draw_structure)
	_obstruction_layer = _layer("RailObstructions", _draw_obstructions)
	for i in range(2):
		_dock_layers.append(_layer("Dock%d" % (i + 1), _draw_dock.bind(i)))
	_stock_layer = _layer("WarehouseStock", _draw_stock)
	_readout_layer = _layer("WarehouseReadouts", _draw_readouts)
	for i in range(2):
		var label := _layer("DockFaultLabel%d" % (i + 1), _draw_fault_label.bind("[SERVICE FAULT]"))
		label.hide()
		_dock_fault_labels.append(label)
	for i in range(2):
		var carriage := _layer("Carriage%d" % (i + 1), _draw_carriage.bind(i))
		_carriages.append(carriage)
		var label := Node2D.new()
		label.name = "FaultLabel"
		carriage.add_child(label)
		label.draw.connect(_draw_fault_label.bind(label, "[FAULT]"))
		label.hide()
		_handler_fault_labels.append(label)
	_selection_layer = _layer("WarehouseSelection", _draw_selection)
	for i in range(4):
		_add_target(Model.RACK_IDS[i], RACKS[i])
	for i in range(2):
		_add_target(STATION_IDS[i], STATIONS[i])
		_add_target(Model.DOCKS[i], DOCK_RECTS[i])
		_add_target(Model.Inventory.HANDLERS[i], Rect2())
		# Fixed handler supervision header remains selectable when carriage
		# telemetry is unavailable. The moving target is a separate hit.
		_add_target("panel:" + Model.Inventory.HANDLERS[i], Rect2(PANELS[i].position, Vector2(PANELS[i].size.x, 22)), Model.Inventory.HANDLERS[i])
		_add_command(Model.Inventory.HANDLERS[i], Rect2(PANELS[i].position + HANDLER_CONTROL.position, HANDLER_CONTROL.size))
		_add_command(Model.DOCKS[i], Rect2(PANELS[i].position + DOCK_CONTROL.position, DOCK_CONTROL.size))
	for i in range(2):
		_add_facility_link(i)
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
	button.command_pressed.connect(_command.bind(id))
	add_child(button)
	hit_buttons[key] = button
	_hits[key] = rect
	_command_targets[id] = button

func _add_facility_link(index: int) -> void:
	var destination: String = LINK_DESTINATIONS[index]
	var key := "link:" + destination
	var button := CommandButton.new()
	button.text = "RECLAMATION" if index == 0 else "SERVICE CENTER"
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", _font)
	button.add_theme_font_size_override("font_size", 11)
	for role in ["font_color", "font_hover_color", "font_pressed_color"]:
		button.add_theme_color_override(role, _color("text_bright"))
	for style in ["normal", "hover", "pressed", "disabled"]:
		var skin := Palettes.style(palette_id, "panel" if style in ["normal", "disabled"] else "active_bg", "border" if style == "disabled" else "border_bright")
		skin.content_margin_left = 2
		skin.content_margin_right = 2
		skin.content_margin_top = 0
		skin.content_margin_bottom = 0
		button.add_theme_stylebox_override(style, skin)
	button.set_command_binding([SERVICE, destination])
	button.command_pressed.connect(func() -> void:
		if not maintenance_active():
			facility_requested.emit(destination))
	add_child(button)
	hit_buttons[key] = button
	_hits[key] = FACILITY_LINKS[index]

func _layout() -> void:
	if not is_instance_valid(_structure):
		return
	var chrome := overview_chrome_scale(size.x)
	var header_pixels := OVERVIEW_HEADER_HEIGHT * chrome
	var body_height := CANVAS.y - OVERVIEW_HEADER_HEIGHT
	var available := maxf(0.0, size.y - header_pixels)
	var factor := maxf(0.001, minf(size.x / CANVAS.x, available / body_height))
	var offset := Vector2((size.x - CANVAS.x * factor) * 0.5, header_pixels + (available - body_height * factor) * 0.5 - OVERVIEW_HEADER_HEIGHT * factor)
	var next: Array = [size, factor, offset]
	if next == _layout_key:
		return
	_layout_key = next
	_scale = factor
	_offset = offset
	_set_layer_transform(_chrome, Vector2.ZERO, chrome)
	_sync_header()
	if is_instance_valid(_maintenance):
		_maintenance.configure_body_transform(_offset, _scale)
	for layer in [_structure, _obstruction_layer, _stock_layer, _readout_layer, _selection_layer]:
		_set_layer_transform(layer, _offset, _scale)
	for layer in _dock_layers:
		_set_layer_transform(layer, _offset, _scale)
	for i in range(2):
		var rect: Rect2 = DOCK_RECTS[i]
		_set_layer_transform(_dock_fault_labels[i], _offset + Vector2(rect.get_center().x, rect.end.y + 12.0) * _scale, _scale)
	for button in hit_buttons.values():
		button.cancel_command_press()
	_sync_dynamic()
	_layout_hits()

func _layout_hits() -> void:
	for key in _hits:
		_layout_hit(key)

func _layout_hit(key: String, moving: bool = false) -> void:
	var button: Button = hit_buttons[key]
	var rect: Rect2 = _hits[key]
	var at := _offset + rect.position * _scale
	var extent := rect.size * _scale
	if button.position != at or button.size != extent:
		# A moving selection target keeps its identity; native release
		# still has to land on it. Layout and command changes cancel.
		if not moving:
			button.cancel_command_press()
		button.position = at
		button.size = extent
	if key.begins_with("command:") or key.begins_with("link:"):
		var pixels := maxi(9, roundi(11.0 * _scale))
		if button.get_theme_font_size("font_size") != pixels:
			button.add_theme_font_size_override("font_size", pixels)

func maintenance_active() -> bool:
	return is_instance_valid(_maintenance) and _maintenance.active

func set_maintenance_mode(enabled: bool) -> void:
	if enabled == maintenance_active():
		return
	for button in hit_buttons.values():
		button.cancel_command_press()
		button.mouse_filter = Control.MOUSE_FILTER_IGNORE if enabled else Control.MOUSE_FILTER_STOP
	if enabled:
		_select("")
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
		_sync_maintenance_zones()
	else:
		_maintenance.set_active(false)

# Keep the stable supervision header as the canonical selection/popup
# anchor. A confirmed parked handler also owns its nested dock-bay hit
# region. This is observation-driven, never tied to animated carriage poses.
func _sync_maintenance_zones() -> void:
	var zones: Array[Dictionary] = []
	for target in Model.EXTERNAL_TARGETS:
		var key: String = "panel:" + target if target in Model.Inventory.HANDLERS else target
		var zone := {"key": key, "target": target, "rect": _hits[key]}
		if target in Model.Inventory.HANDLERS:
			var entry := _equipment(target)
			if entry.get("parked", false) and hit_buttons[target].visible:
				zone["alternate_rect"] = dock_bay_rect(Model.Inventory.HANDLERS.find(target))
		zones.append(zone)
	_maintenance.set_zones(zones)

func close_maintenance_popup() -> bool:
	return maintenance_active() and _maintenance.close_popup()

func open_maintenance_target(target: String) -> bool:
	return maintenance_active() and _maintenance.open_target(target)

static func _service_stamp(epoch: int, second: int) -> String:
	return Time.get_datetime_string_from_unix_time(epoch + second, true).replace("T", " ")

static func _service_result(report: Dictionary, epoch: int) -> String:
	return "NO RECEIPT" if report.is_empty() else ("%s / %s" % ["SUCCESS" if report.success else "FAILED", _service_stamp(epoch, report.completed_at)])

func _refresh_maintenance_details(target: String) -> void:
	if not maintenance_active() or target.is_empty() or not maintenance_service_provider.is_valid():
		return
	var service: Dictionary = maintenance_service_provider.call(target)
	if service.is_empty():
		_maintenance.set_details({})
		return
	var entry := _equipment(target)
	var name: String = Model.DESCRIPTIONS.get(target, "STORAGE / " + str(Model.Inventory.CATEGORIES[Model.RACK_IDS.find(target)]) if target in Model.RACK_IDS else target)
	var rows: Array = []
	if target in Model.RACK_IDS:
		var rack := _rack(Model.RACK_IDS.find(target))
		rows = [["STOCK", inventory_quantity_text(rack)], ["ACCESS", "UNKNOWN" if not rack.get("available", false) else ("AVAILABLE" if rack.get("accessible", false) else "BLOCKED")]]
	else:
		rows = [["STATUS", str(entry.get("status", "UNAVAILABLE"))],
			["DEL / DEMAND", "%.1f / %.1f kW" % [entry.get("delivered_kw", 0.0), entry.get("requested_kw", 0.0)]]]
	rows.append(["COVERAGE", "LOCAL DOCK" if service.local_coverage else "EXTERNAL"])
	var inspection: Dictionary = service.inspection
	var assessment: Dictionary = service.assessment
	var last: Dictionary = assessment.last
	var epoch: int = service.epoch_unix
	var due: int = inspection.due_at
	var now: int = service.now
	var local: Dictionary = service.get("local_inspection", {})
	var local_covered: bool = service.local_coverage and not local.is_empty()
	var source: String = assessment.source
	if local_covered:
		due = local.due_at
	if source == "LOCAL":
		source = "LOCAL DOCK" if local_covered else "LOCAL HISTORY"
	elif source == "EXTERNAL" and local_covered:
		source = "EXTERNAL HISTORY"
	var due_text := ("OVERDUE %ds" % (now - due)) if now > due else ("IN %ds" % (due - now))
	var active := "NO ACTIVE WORK REPORTED"
	for mission in service.missions:
		active = "%s %s / %s %ds" % [mission.kind, mission.drone, "ARRIVES IN" if mission.phase == "DISPATCH" else "WORK ENDS IN", mission.phase_remaining]
	if service.missions.is_empty() and (not service.reporting.INSPECT or not service.reporting.REPAIR):
		active = "LIVE STATUS INCOMPLETE"
	if local_covered and service.missions.is_empty():
		var dock_id := target if target in Model.DOCKS else Model.dock_for_handler(target)
		var dock_entry := _equipment(dock_id)
		var phase: Dictionary = dock_entry.get("maintenance", {})
		active = "LOCAL / NO DATA"
		if dock_entry.get("reporting", false):
			active = "LOCAL / STANDBY" if phase.is_empty() else ("WAIT MATERIAL" if phase.phase == "WAIT MATERIAL" else "%s / %ds" % ["INSPECT" if phase.phase == "ROUTINE" else phase.phase, phase.remaining])
	var actions: Dictionary = service.actions.duplicate(true)
	for kind in ["INSPECT", "REPAIR"]:
		if actions[kind].reason == "EQUIPMENT NOT AUTHORIZED":
			actions[kind].reason = "LOCAL COVERAGE" if service.local_coverage else ("NO ELIGIBLE DIAGNOSED FAULT / ACCESS" if kind == "REPAIR" else "NOT AUTHORIZED")
	var inspect_result: Dictionary = service.outcomes.get("INSPECT", {})
	var inspect_label := "INSPECT RESULT"
	var local_last: Dictionary = local.get("last", {})
	if not local_last.is_empty() and (inspect_result.is_empty() or local_last.acquired_at > inspect_result.completed_at):
		inspect_result = {"success": true, "completed_at": local_last.acquired_at}
		inspect_label = "INSPECT / LOCAL"
	var repair_label := "REPAIR / LOCAL" if assessment.repair_source == "LOCAL" else "REPAIR RESULT"
	var details := {"id": target, "name": name, "rows": rows,
		"condition": service.condition, "inspection": last.get("finding", "NO REPORT RECEIVED"),
		"servicing": ("LOCAL / DOCK" if local_covered else "EXTERNAL / DRONES"), "inspection_rows": [
			["LAST FINDING" if source.is_empty() or local.is_empty() else "LAST / " + source, last.get("finding", "NO REPORT RECEIVED")],
			["ACQUIRED", "—" if last.is_empty() else _service_stamp(epoch, last.acquired_at)],
			["NEXT DUE", due_text]],
		"service_rows": [["MISSION", active], [inspect_label, _service_result(inspect_result, epoch)],
			[repair_label, _service_result(assessment.repair, epoch)]],
		"actions": actions, "reporting": service.reporting}
	var requirement: Dictionary = service.get("material_requirement", {})
	if not requirement.is_empty():
		details["repair_cost"] = "%02d %s" % [requirement.units, requirement.category]
	var tooling: Dictionary = _equipment(service.integrated_owner) if service.has("integrated_owner") else {}
	_maintenance.set_details(MaintenanceOverlay.structured_details(details, service, entry, tooling))

func _warehouse_visibility() -> void:
	for button in hit_buttons.values():
		button.cancel_command_press()
	if is_visible_in_tree():
		_sync_dynamic()
	else:
		set_process(false)

func _draw() -> void:
	pass # The base placeholder must never draw beneath the warehouse.

func refresh(readings: Dictionary, observed_second: int = -1, motion_rate: int = 0) -> void:
	var changed := readings != _readings
	var clock_changed := observed_second != _observed_second or motion_rate != _motion_rate
	if not changed and not clock_changed:
		return
	if observed_second != _observed_second:
		_visual_extra = 0.0
		_motion_offsets = [0.0, 0.0]
	_observed_second = observed_second
	_motion_rate = motion_rate
	if changed:
		_readings = readings.duplicate(true)
	if is_node_ready():
		# Clock-only publications at confirmed parked idle need no route,
		# occupancy, hit or drawing refresh. Keep the observation stamp and
		# selected maintenance details current, including their due countdown.
		if not changed and _parked_idle_observations():
			route_memory["stamp"] = _observed_second
			_idle_publications_skipped += 1
			_update_motion_processing()
			if maintenance_active():
				_refresh_maintenance_details(_maintenance.selected_target)
		else:
			_sync_dynamic()

func _parked_idle_observations() -> bool:
	for id in Model.Inventory.HANDLERS:
		var entry := _equipment(id)
		if not entry.get("reporting", false) or not entry.get("parked", false) or entry.get("status", "") != "STANDBY" or not entry.get("job", {}).is_empty() or not entry.get("travel", {}).is_empty():
			return false
	return true

func _capture():
	return presentation_profiler.call() if presentation_profiler.is_valid() else null

func _equipment(id: String) -> Dictionary:
	return _readings.get("equipment", {}).get(id, {})

func _rack(index: int) -> Dictionary:
	var racks: Array = _readings.get("racks", [])
	return racks[index] if index < racks.size() else {}

# Slots are graphical occupancy only, not material identities. Seven is
# coprime with the 15-cell grid, so each rank occurs exactly once per rack.
static func occupied_slots(stored: int, capacity: int, rack_index: int) -> Array:
	var result: Array = []
	var count := clampi(roundi(float(RACK_SLOT_COUNT) * float(stored) / float(maxi(1, capacity))), 0, RACK_SLOT_COUNT)
	for slot in range(RACK_SLOT_COUNT):
		if (slot * 7 + rack_index * 3) % RACK_SLOT_COUNT < count:
			result.append(slot)
	return result

# Label strips are on the outside of the equipment/hit frames,
# leaving the artwork adjacent to the rails.
static func rack_art_rect(index: int) -> Rect2:
	var offset := Vector2(0, RACK_LABEL_HEIGHT if index < 2 else 1.0)
	return Rect2(RACKS[index].position + offset, RACK_ART_SIZE)

static func rack_label_rect(index: int) -> Rect2:
	var rack: Rect2 = RACKS[index]
	var y := rack.position.y if index < 2 else rack.end.y - RACK_LABEL_HEIGHT
	return Rect2(Vector2(rack.position.x, y), Vector2(rack.size.x, RACK_LABEL_HEIGHT))

static func rack_gauge_rect(index: int) -> Rect2:
	var label := rack_label_rect(index)
	return Rect2(Vector2(label.end.x - 9.0 - RACK_GAUGE_SIZE.x,
		label.get_center().y - RACK_GAUGE_SIZE.y * 0.5), RACK_GAUGE_SIZE)

# A negative fraction denotes unavailable telemetry, never empty stock.
static func rack_stock_fraction(rack: Dictionary) -> float:
	var capacity := int(rack.get("capacity", 0))
	if not rack.get("available", false) or not rack.has("stored") or capacity <= 0:
		return -1.0
	return clampf(float(rack.stored) / float(capacity), 0.0, 1.0)

static func slot_rect(index: int, slot: int) -> Rect2:
	var offset := RACK_SLOT_ORIGIN + Vector2(slot % RACK_SLOT_COLUMNS, floori(float(slot) / float(RACK_SLOT_COLUMNS))) * RACK_SLOT_PITCH
	return Rect2(rack_art_rect(index).position + offset, RACK_SLOT_SIZE)

static func dock_art_rect(index: int) -> Rect2:
	return Rect2(DOCK_RECTS[index].position, DOCK_ART_SIZE)

static func _dock_position(index: int) -> Vector2:
	return dock_art_rect(index).position + DOCK_PARK_ANCHOR

static func dock_bay_rect(index: int) -> Rect2:
	return Rect2(dock_art_rect(index).position + DOCK_BAY_RECT.position, DOCK_BAY_RECT.size)

static func dock_spur(index: int) -> PackedVector2Array:
	return RailTopology.dock_spur(index)

static func crossover(index: int) -> PackedVector2Array:
	return RailTopology.crossover(index)

static func _job_key(entry: Dictionary) -> Array:
	var job: Dictionary = entry.get("job", {})
	return [] if job.is_empty() else [job.get("direction"), job.get("category"), job.get("units")]

# Travel is an owner observation. The synthetic picked leg is only an
# adapter for the visual clearance planner, never a cargo reading.
func _travel_entry(entry: Dictionary) -> Dictionary:
	var travel: Dictionary = entry.travel
	return {"status": entry.status, "job": {"picked": true, "units": travel.duration},
		"duration": travel.duration, "remaining": travel.remaining}

func _coordinate_routes(entries: Array) -> void:
	var bases: Array[Dictionary] = [{}, {}]
	var stationary: Array = [{}, {}]
	var effective: Array = [{}, {}]
	var travels: Array[Dictionary] = [{}, {}]
	var work_plans: Array[Dictionary] = [{}, {}]
	var plan_keys: Array = [[], []]
	var changed := false
	for i in range(2):
		var id: String = Model.Inventory.HANDLERS[i]
		var entry: Dictionary = entries[i]
		var previous: Dictionary = route_memory.get(id, {})
		var old: Dictionary = previous.get("entry", {})
		var job: Dictionary = entry.get("job", {})
		var old_job: Dictionary = old.get("job", {})
		var known: bool = entry.get("reporting", false) or entry.get("dock_tracking", false)
		var key := _job_key(entry)
		var old_key: Array = _job_key(old) if old.get("reporting", false) else previous.get("job_key", [])
		var plan: Dictionary = previous.get("plan", {})
		var plan_key: Array = previous.get("plan_key", [])
		var old_travel: Dictionary = previous.get("return", {})
		var travel: Dictionary = entry.get("travel", {})
		var new_job := false
		if handler_off(entry):
			if entry.get("parked", false):
				stationary[i] = {"position": _dock_position(i), "angle": PI * 0.5}
			else:
				stationary[i] = last_observed_poses.get(id, {})
		elif not known:
			pass
		elif not travel.is_empty() and entry.has("rail_travel"):
			# The owner provides the complete route, including partial ends.
			# Only cosmetic timing variants may enter the clearance planner.
			var travel_plan: Dictionary = old_travel.get("plan", {})
			if travel_plan.is_empty() or old.get("rail_travel", {}) != entry.rail_travel or old_travel.get("kind") != travel.kind or int(travel.remaining) > int(old_travel.get("remaining", 0)):
				var route := _rail_topology.route_from_record(entry.rail_travel)
				travel_plan = {} if route.is_empty() else {"loaded": route}
				_motion_offsets[i] = _visual_extra
				changed = true
			travels[i] = travel.duplicate(true)
			effective[i] = _travel_entry(entry)
			bases[i] = travel_plan
			stationary[i] = VisualRoutes.pose(travel_plan, effective[i])
		elif entry.has("rail_work") and not job.is_empty() and not entry.get("parked", false):
			var record: Dictionary = entry.rail_work
			new_job = plan.is_empty() or key != plan_key or old.get("rail_work", {}) != record \
				or (job.picked == old_job.get("picked", false) and int(entry.get("remaining", 0)) > int(old.get("remaining", 0)))
			if new_job:
				var empty := _rail_topology.route_from_record(record.get("empty", {}))
				var loaded := _rail_topology.route_from_record(record.get("loaded", {}))
				plan = {} if empty.is_empty() or loaded.is_empty() else {"empty": empty, "loaded": loaded}
				plan_key = key
				_motion_offsets[i] = _visual_extra
			effective[i] = entry
			bases[i] = plan
			stationary[i] = VisualRoutes.pose(plan, entry)
		else:
			# An incomplete observation cannot authorize a new route. Only
			# confirmed parking or a reported anchor may supply a static pose.
			stationary[i] = _observed_stationary_pose(i, entry)
		work_plans[i] = plan
		plan_keys[i] = plan_key
		if old.get("status", "") != entry.get("status", "") and entry.get("status", "") == "ACTIVE":
			_motion_offsets[i] = _visual_extra
		changed = changed or new_job or old.get("status", "") != entry.get("status", "") or (known and key != old_key)
		changed = changed or old_travel.get("kind") != travel.get("kind") or old.get("parked", false) != entry.get("parked", false)
	if changed:
		var first := VisualRoutes.options(effective[0], bases[0])
		var second := VisualRoutes.options(effective[1], bases[1])
		var chosen := VisualRoutes.choose(effective, first, second, stationary)
		bases[0] = chosen.plans[0]
		bases[1] = chosen.plans[1]
		route_memory["clear"] = chosen.clear
	_motion_entries = effective
	_motion_plans = bases
	_returns = travels
	for i in range(2):
		var id: String = Model.Inventory.HANDLERS[i]
		var entry: Dictionary = entries[i]
		var old_record: Dictionary = route_memory.get(id, {})
		var remembered_key: Array = _job_key(entry) if entry.get("reporting", false) else old_record.get("job_key", [])
		if not travels[i].is_empty():
			travels[i]["plan"] = bases[i]
		elif not bases[i].is_empty() and not effective[i].get("job", {}).is_empty():
			work_plans[i] = bases[i]
		_task_plans[i] = work_plans[i]
		# Retain a plan across temporary loss of supply for deterministic
		# reconstruction, but do not display unreported movement.
		var remembered_travel: Dictionary = travels[i] if entry.get("reporting", false) or entry.get("dock_tracking", false) else old_record.get("return", {})
		var fault_tracked: bool = entry.get("dock_tracking", false) or (not entry.get("reporting", false) and old_record.get("fault_tracked", false))
		route_memory[id] = {"entry": entry, "plan": work_plans[i], "plan_key": plan_keys[i], "job_key": remembered_key, "return": remembered_travel, "fault_tracked": fault_tracked}
	route_memory["stamp"] = _observed_second

func _observed_stationary_pose(index: int, entry: Dictionary) -> Dictionary:
	if entry.get("parked", false):
		return {"position": _dock_position(index), "angle": PI * 0.5}
	var anchor: Dictionary = entry.get("rail_anchor", {})
	# A zero-length record validates the owner anchor using the same
	# geometry adapter as movement, without inventing a path.
	return RailTopology.pose_at(_rail_topology.route_from_record({"start": anchor, "finish": anchor, "pieces": []}), 0.0)

# Axis-aligned native hit region follows the rotated artwork, including
# the vertical parked orientation. Selection does not depend on texture alpha.
static func carriage_bounds(at: Vector2, angle: float) -> Rect2:
	return Transform2D(angle, at) * CAR_RECT

# Engaged artwork requires reported authoritative parking and dock supply.
# A supplied routine check also confirms the isolated carriage is parked.
static func dock_engaged(handler: Dictionary, dock: Dictionary) -> bool:
	var phase: String = dock.get("maintenance", {}).get("phase", "")
	return (handler.get("reporting", false) or handler.get("dock_tracking", false) or (phase == "ROUTINE" and handler_off(handler))) and handler.get("parked", false) \
		and dock.get("reporting", false) and (dock.get("status", "") == "STANDBY" or phase in ["INSPECT", "REPAIR", "ROUTINE", "WAIT MATERIAL"])

# OFF confirms a completed parking/isolation sequence; shutdown intent
# alone does not assert OFF or remove a loaded vehicle's telemetry.
static func handler_off(entry: Dictionary) -> bool:
	return entry.has("enabled") and not entry.enabled and entry.get("status", "") == "OFF"

# Dock tracking is an observed fault, not primary cargo telemetry. Retain
# this evidence only within the current station's presentation lifetime.
func _last_fault_position(index: int, entry: Dictionary) -> bool:
	var id: String = Model.Inventory.HANDLERS[index]
	return not entry.get("reporting", false) and not entry.get("dock_tracking", false) \
		and route_memory.get(id, {}).get("fault_tracked", false) and last_observed_poses.has(id)

func _carriage_status(index: int, entry: Dictionary) -> String:
	if entry.get("dock_tracking", false):
		return "FAULT"
	if _last_fault_position(index, entry):
		return "LAST POSITION"
	return str(entry.get("status", "UNAVAILABLE"))

static func inventory_quantity_text(rack: Dictionary) -> String:
	var capacity := int(rack.get("capacity", 0))
	if capacity <= 0:
		return UNKNOWN
	var quantity := ("%03d" % int(rack.stored)) if rack_stock_fraction(rack) >= 0.0 else UNKNOWN
	return "%s / %03d" % [quantity, capacity]

func _sync_dynamic() -> void:
	if not is_instance_valid(_stock_layer):
		return
	var capture = _capture()
	if capture != null:
		capture.begin_scope("ui.warehouse.sync")
	var stock: Array = []
	for i in range(4):
		var rack := _rack(i)
		stock.append([rack.get("available", false), occupied_slots(int(rack.get("stored", 0)), int(rack.get("capacity", 100)), i)])
	if stock != _stock_key:
		_stock_key = stock
		_stock_layer.queue_redraw()
	_selection_layer.queue_redraw()
	var entries: Array = [_equipment(Model.Inventory.HANDLERS[0]), _equipment(Model.Inventory.HANDLERS[1])]
	var obstructions: Array = []
	for entry in entries:
		var anchor: Dictionary = entry.get("rail_obstruction", {})
		if anchor.has("node"):
			obstructions.append({"node": anchor.node})
		elif anchor.has("section"):
			obstructions.append({"section": anchor.section})
		for node in entry.get("rail_fouled_nodes", []):
			var marker := {"node": node}
			if marker not in obstructions:
				obstructions.append(marker)
	if obstructions != _obstruction_key:
		_obstruction_key = obstructions
		_obstruction_layer.queue_redraw()
	if capture != null:
		capture.begin_scope("ui.warehouse.routes")
	_coordinate_routes(entries)
	if capture != null:
		capture.end_scope()
	_apply_carriages(entries)
	# Include pose availability: it changes OFF / NO POSITION readouts.
	# Snapshot dictionaries are detached and replaced, not mutated.
	_sync_header()
	var readout_key: Array = [_readings, _carriage_keys.duplicate(true)]
	if readout_key != _readout_key:
		_readout_key = readout_key
		_readout_invalidations += 1
		_readout_layer.queue_redraw()
	for i in range(2):
		_dock_fault_labels[i].visible = not dock_fault_caption(_equipment(Model.DOCKS[i])).is_empty()
	_update_fault_pulse(0.0)
	_update_motion_processing()
	for id in _command_targets:
		var entry := _equipment(id)
		var enabled: bool = entry.get("enabled", false)
		var button: CommandButton = _command_targets[id]
		var action := "disable" if enabled else "enable"
		button.set_command_binding([SERVICE, id, action] if not entry.is_empty() else [])
		button.disabled = entry.is_empty()
		var caption := "CANCEL OFF" if entry.get("shutdown_pending", false) else (("DOCK" if id in Model.DOCKS else "HANDLER") + (" OFF" if enabled else " ON"))
		if button.text != caption:
			button.text = caption
	_layout_hits()
	if maintenance_active():
		_sync_maintenance_zones()
		_refresh_maintenance_details(_maintenance.selected_target)
	if capture != null:
		capture.end_scope()

func _display_poses(entries: Array, extra: float) -> Array[Dictionary]:
	var poses: Array[Dictionary] = [{}, {}]
	for i in range(2):
		var id: String = Model.Inventory.HANDLERS[i]
		var entry: Dictionary = entries[i]
		if entry.get("reporting", false) or entry.get("dock_tracking", false):
			if not _motion_plans[i].is_empty():
				var time := maxf(0.0, extra - _motion_offsets[i]) if _motion_entries[i].get("status", "") == "ACTIVE" else 0.0
				poses[i] = VisualRoutes.pose(_motion_plans[i], _motion_entries[i], time)
			else:
				poses[i] = _observed_stationary_pose(i, entry)
		elif _last_fault_position(i, entry):
			# No prediction, cargo claim or physical obstruction from stale evidence.
			poses[i] = last_observed_poses[id]
		elif handler_off(entry):
			poses[i] = {"position": _dock_position(i), "angle": PI * 0.5} if entry.get("parked", false) else last_observed_poses.get(id, {})
		elif not entry.is_empty():
			last_observed_poses.erase(id)
	return poses

func _fallback_index() -> int:
	# Prefer full artwork for a confirmed fault, then a genuine stationary
	# obstacle, then ordinary handling over return. Both remain represented.
	var a := _equipment(Model.Inventory.HANDLERS[0])
	var b := _equipment(Model.Inventory.HANDLERS[1])
	var a_fault: bool = a.get("dock_tracking", false)
	var b_fault: bool = b.get("dock_tracking", false)
	if a_fault != b_fault:
		return 1 if a_fault else 0
	var a_stale := _last_fault_position(0, a)
	var b_stale := _last_fault_position(1, b)
	if a_stale != b_stale:
		return 0 if a_stale else 1
	var a_active: bool = _motion_entries[0].get("status", "") == "ACTIVE"
	var b_active: bool = _motion_entries[1].get("status", "") == "ACTIVE"
	if a_active != b_active:
		return 0 if a_active else 1
	if _returns[0].is_empty() != _returns[1].is_empty():
		return 1 if _returns[0].is_empty() else 0
	return 1

# Bounds include the upright fault/stale caption as well as the body.
func _caption_bounds(body: Rect2, status: String) -> Rect2:
	if status not in ["FAULT", "LAST POSITION"]:
		return body
	var width := _font.get_string_size("[%s]" % status, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 4.0
	return body.merge(Rect2(Vector2(body.get_center().x - width * 0.5, body.position.y - 14.0), Vector2(width, 13.0)))

# The label is offset in screen space; the dot stays on the reported rail
# pose. Use a fixed bounded search, not a frame-time traffic solver.
func _position_marker_offset(index: int, poses: Array[Dictionary], entries: Array) -> Vector2:
	var other := 1 - index
	var at: Vector2 = poses[index].position
	var full := carriage_bounds(poses[other].position, poses[other].angle)
	full = _caption_bounds(full, _carriage_status(other, entries[other])).grow(8.0)
	var status := _carriage_status(index, entries[index])
	var direction := 1.0 if at.x >= full.get_center().x else -1.0
	for offset in [Vector2(42 * direction, 0), Vector2(-42 * direction, 0),
		Vector2(0, 40), Vector2(0, -40), Vector2(72 * direction, 0),
		Vector2(-72 * direction, 0), Vector2(0, 64), Vector2(0, -64)]:
		var marker := Rect2(at + offset + POSITION_MARKER_RECT.position, POSITION_MARKER_RECT.size)
		var bounds := _caption_bounds(marker, status).grow(4.0)
		if not bounds.intersects(full) and Rect2(8, 40, 944, 289).encloses(bounds):
			return offset
	# Overlapping carriage centers are within one footprint; a lateral
	# callout at this distance remains outside that footprint.
	return Vector2(112 * direction, 0)

func _apply_carriages(entries: Array) -> void:
	var poses := _display_poses(entries, _visual_extra)
	var previous_limited := _position_limited
	_position_limited = [false, false]
	if VisualRoutes.overlaps(poses[0], poses[1]):
		_position_limited[_fallback_index()] = true
	for i in range(2):
		var id: String = Model.Inventory.HANDLERS[i]
		var entry: Dictionary = entries[i]
		var known: bool = entry.get("reporting", false)
		var job: Dictionary = entry.get("job", {})
		var carriage := _carriages[i]
		var pose: Dictionary = poses[i]
		var engaged: bool = dock_engaged(entry, _equipment(Model.DOCKS[i])) and not pose.is_empty() and Vector2(pose.position).is_equal_approx(_dock_position(i))
		if engaged != _dock_engaged[i]:
			_dock_engaged[i] = engaged
			_dock_layers[i].queue_redraw()
		var stale := _last_fault_position(i, entry)
		if not stale and (known or entry.get("dock_tracking", false) or (handler_off(entry) and entry.get("parked", false))):
			if not pose.is_empty():
				last_observed_poses[id] = pose.duplicate()
		var visible_pose := not pose.is_empty()
		var key: Array = [visible_pose, known and job.get("picked", false), _carriage_status(i, entry)]
		var at: Vector2 = pose.get("position", Vector2.ZERO)
		var angle: float = pose.get("angle", 0.0)
		var marker_offset := _position_marker_offset(i, poses, entries) if _position_limited[i] else Vector2.ZERO
		if previous_limited[i] != _position_limited[i] or _marker_offsets[i] != marker_offset:
			_marker_offsets[i] = marker_offset
			carriage.z_index = 1 if _position_limited[i] else 0
			carriage.queue_redraw()
		var position_on_canvas := _offset + at * _scale
		if carriage.position != position_on_canvas or carriage.scale != Vector2.ONE * _scale:
			_set_layer_transform(carriage, position_on_canvas, _scale)
		if not is_equal_approx(carriage.rotation, angle):
			carriage.rotation = angle
			carriage.queue_redraw()
		carriage.visible = visible_pose
		var fault_label := _handler_fault_labels[i]
		fault_label.visible = visible_pose and key[2] == "FAULT"
		if fault_label.visible:
			var top := POSITION_MARKER_RECT.position.y if _position_limited[i] else carriage_bounds(Vector2.ZERO, angle).position.y
			fault_label.position = (marker_offset + Vector2(0, top - 4.0)).rotated(-angle)
			fault_label.rotation = -angle
		if key != _carriage_keys[i]:
			_carriage_keys[i] = key
			carriage.queue_redraw()
		var rect := (Rect2(at + marker_offset + POSITION_MARKER_RECT.position, POSITION_MARKER_RECT.size) if _position_limited[i] else carriage_bounds(at, angle)).grow(4.0)
		var button: Button = hit_buttons[id]
		var hit_changed: bool = _hits[id] != rect or button.visible != visible_pose
		_hits[id] = rect
		if button.visible != visible_pose:
			button.cancel_command_press()
			button.visible = visible_pose
			button.disabled = not visible_pose
		if hit_changed:
			_layout_hit(id, true)
			if selected_id == id:
				_selection_layer.queue_redraw()

func _motion_pending() -> bool:
	if _motion_rate <= 0 or _visual_extra >= 1.0:
		return false
	for i in range(2):
		if not _motion_plans[i].is_empty() and _motion_entries[i].get("status", "") == "ACTIVE":
			return true
	return false

func _fault_pulse_active() -> bool:
	for i in range(2):
		if _dock_fault_labels[i].visible or _handler_fault_labels[i].visible:
			return true
	return false

static func fault_pulse_alpha(elapsed: float) -> float:
	return lerpf(FAULT_PULSE_MIN, 1.0, 0.5 + 0.5 * cos(TAU * elapsed / FAULT_PULSE_SECONDS))

# Only retained label CanvasItems change opacity. No geometry rebuild,
# per-frame owner query, or simulated-time dependency.
func _update_fault_pulse(delta: float) -> void:
	_fault_pulse_elapsed = fposmod(_fault_pulse_elapsed + maxf(0.0, delta), FAULT_PULSE_SECONDS) if _fault_pulse_active() else 0.0
	var alpha := fault_pulse_alpha(_fault_pulse_elapsed)
	for i in range(2):
		for label in [_dock_fault_labels[i], _handler_fault_labels[i]]:
			label.self_modulate = Color(1.0, 1.0, 1.0, alpha if label.visible else 1.0)

func _update_motion_processing() -> void:
	set_process(is_visible_in_tree() and (_motion_pending() or _fault_pulse_active()))

func _process(delta: float) -> void:
	if not is_processing() or not is_visible_in_tree():
		return
	var capture = _capture()
	if capture != null:
		capture.begin_scope("ui.warehouse.motion")
	# Bounded depiction of the next nominal whole-second work interval.
	# Freeze at its endpoint if a real publication has not arrived.
	if _motion_pending():
		_visual_extra = minf(1.0, _visual_extra + maxf(0.0, delta) * float(_motion_rate))
		_apply_carriages([_equipment(Model.Inventory.HANDLERS[0]), _equipment(Model.Inventory.HANDLERS[1])])
	_update_fault_pulse(delta)
	_update_motion_processing()
	if capture != null:
		capture.end_scope()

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
	return not maintenance_active() and is_visible_in_tree() and _command_targets.has(id) and not entry.is_empty() and action == ("disable" if entry.enabled else "enable")

func _command(id: String) -> void:
	var action := "disable" if _equipment(id).get("enabled", false) else "enable"
	if can_command(action, id):
		equipment_command_requested.emit(action, id)

func command_feedback(result: Dictionary) -> void:
	_feedback = str(result.get("message", ""))
	_feedback_rejected = not result.get("accepted", false)
	_readout_layer.queue_redraw()

# Shared source for native replay and mask-source regression. Ties use
# continuous distance rather than restarting at every short curve sample.
static func rail_geometry(points: PackedVector2Array) -> Array:
	var marks := PackedVector2Array()
	var length := RailTopology.path_length(points)
	var distance := 6.0
	while distance <= length - 6.0:
		var center := RailTopology.point_along(points, distance)
		var normal := (RailTopology.point_along(points, distance + 1.0) - RailTopology.point_along(points, distance - 1.0)).normalized().orthogonal()
		marks.append(center - normal * 3.0)
		marks.append(center + normal * 3.0)
		distance += 12.0
	return [offset_rail(points, -3.0), offset_rail(points, 3.0), marks]

static func rail_mask_matches(paths: Array[PackedVector2Array]) -> bool:
	if paths.size() != RAIL_MASK_CENTERLINES.size() or RAIL_MASK_ATLAS.get_size() != RAIL_MASK_SIZE:
		return false
	for i in range(paths.size()):
		var expected: Array = RAIL_MASK_CENTERLINES[i]
		var points: PackedVector2Array = paths[i]
		if points.size() != expected.size():
			return false
		for j in range(points.size()):
			if points[j].distance_to(expected[j]) > 0.002:
				return false
	return true

func rail_backend() -> String:
	if isolation_omit == "native_rails" or not _rail_mask_compatible:
		return "native"
	return "mask_atlas"

func _rail(layer: Node2D, points: PackedVector2Array) -> void:
	var geometry := rail_geometry(points)
	for i in range(2):
		layer.draw_polyline(geometry[i], _color("border_bright"), 1.0, true)
	if not geometry[2].is_empty():
		layer.draw_multiline(geometry[2], _color("border"), 1.0, true)

func _draw_rails(layer: Node2D) -> void:
	match rail_backend():
		"native":
			for path in _rail_paths:
				_rail(layer, path)
		"mask_atlas":
			# Preserve original painter order at crossovers and spurs:
			# each path's bright rails, then dim ties, then the next path.
			for i in range(RAIL_MASK_DESTS.size()):
				layer.draw_texture_rect_region(RAIL_MASK_ATLAS, RAIL_MASK_DESTS[i], RAIL_MASK_SOURCES[i][0], _color("border_bright"))
				layer.draw_texture_rect_region(RAIL_MASK_ATLAS, RAIL_MASK_DESTS[i], RAIL_MASK_SOURCES[i][1], _color("border"))

# Retained warning overlay. Only a supplied dock's confirmed location
# is shown, never a stale UI pose or an inferred hidden fault.
func _draw_obstructions(layer: Node2D) -> void:
	for anchor in _obstruction_key:
		var path := _rail_topology.obstruction_path(anchor)
		if path.size() == 1:
			layer.draw_arc(path[0], 7.0, 0.0, TAU, 20, _color("alert_warning"), 2.0, true)
		elif path.size() > 1:
			layer.draw_polyline(path, _color("alert_warning"), 2.5, true)

func lettering_backend() -> String:
	if isolation_omit == "native_lettering":
		return "native"
	return "grouped_fixed"

static func _rack_caption(index: int) -> Array:
	var label := rack_label_rect(index)
	return [label.position + Vector2(9, 16), Model.Inventory.CATEGORIES[index], 13, "text"]

static func _inventory_caption(index: int) -> Array:
	return [INVENTORY_PANEL.position + Vector2(9, 33 + index * 14), Model.Inventory.CATEGORIES[index], 11, "text"]

static func _total_caption() -> Array:
	return [INVENTORY_PANEL.position + Vector2(9, 89), "TOTAL", 10, "muted"]

static func fixed_readout_captions() -> Array:
	var result: Array = []
	for i in range(4):
		result.append(_rack_caption(i))
	for i in range(4):
		result.append(_inventory_caption(i))
	result.append(_total_caption())
	return result

# Shared native caption ordering; retain the warehouse diagnostic API.
static func grouped_caption_plan(source: Array, font: Font) -> Array:
	return LogisticsResources.grouped_caption_plan(source, font)

func _paint_fixed_entry(target: CanvasItem, entry: Array) -> void:
	_paint_caption(target, entry[0], entry[1], entry[2], entry[3])

func _finish_fixed_captions(layer: Node2D) -> void:
	_collecting_fixed_captions = false
	_fixed_caption_source.append_array(fixed_readout_captions())
	_fixed_caption_plan = grouped_caption_plan(_fixed_caption_source, _font)
	# Paint in contiguous font-size runs with the same native font path.
	# No rasterization, offscreen surface, font substitution or quality change.
	for entry in _fixed_caption_plan:
		layer.draw_string(_font, entry[0], entry[1], HORIZONTAL_ALIGNMENT_LEFT, -1, entry[2], _color(entry[3]))

func _draw_structure(layer: Node2D) -> void:
	_collecting_fixed_captions = lettering_backend() == "grouped_fixed"
	_fixed_caption_source = []
	_fixed_caption_plan = []
	var capture = _capture()
	if capture != null:
		capture.begin_scope("ui.warehouse.draw.structure")
	for i in range(2):
		var transfer: Rect2 = TRANSFER_PANELS[i]
		_paint_frame(layer, transfer)
		_paint_caption(layer, transfer.position + Vector2(6, 14), "INBOUND" if i == 0 else "OUTBOUND", 12, "text_bright")
		layer.draw_line(transfer.position + Vector2(5, 19), Vector2(transfer.end.x - 5, transfer.position.y + 19), _color("border"))
		if i == 0:
			layer.draw_line(transfer.position + Vector2(5, 65), Vector2(transfer.end.x - 5, transfer.position.y + 65), _color("border"))
	_draw_rails(layer)
	for i in range(4):
		var rect: Rect2 = RACKS[i]
		var label := rack_label_rect(i)
		_paint_frame(layer, rect)
		layer.draw_texture_rect(RACK_ART, rack_art_rect(i), false, _color("border_bright"))
		var rule_y := label.end.y if i < 2 else label.position.y
		layer.draw_line(Vector2(rect.position.x + 8, rule_y), Vector2(rect.end.x - 8, rule_y), _color("border"), 1.0)
	for i in range(2):
		var rect: Rect2 = STATIONS[i]
		var link: Rect2 = FACILITY_LINKS[i]
		layer.draw_line(Vector2(link.get_center().x, link.end.y), Vector2(rect.get_center().x, rect.position.y), _color("border_bright"))
		_paint_frame(layer, rect)
		_paint_center(layer, rect.position + Vector2(54, 17), "RECEIVING" if i == 0 else "DISPATCH", 13, "text_bright")
		for slot in range(10):
			layer.draw_rect(staging_cell_rect(i, slot), _color("border"), false, 1.0)
		rect = DOCK_RECTS[i]
		var art := dock_art_rect(i)
		# Opaque panel backing clears the underlying through-lead drawing;
		# the SVG has an open throat and matching internal rails.
		layer.draw_rect(art, _color("panel"))
		var footer := Rect2(Vector2(rect.position.x, art.end.y), Vector2(rect.size.x, rect.end.y - art.end.y))
		_paint_frame(layer, footer)
		_paint_caption(layer, footer.position + Vector2(4, 9), Model.DOCKS[i], 10, "text")
		rect = PANELS[i]
		_paint_frame(layer, rect)
		_paint_caption(layer, rect.position + Vector2(9, 16), "HANDLER %02d" % (i + 1), 14, "text_bright")
		layer.draw_line(rect.position + Vector2(145, 23), rect.position + Vector2(145, 66), _color("border"))
		layer.draw_rect(Rect2(rect.position + PANEL_PROGRESS.position, PANEL_PROGRESS.size), _color("border"), false, 1.0)
	_paint_frame(layer, INVENTORY_PANEL)
	_paint_caption(layer, INVENTORY_PANEL.position + Vector2(8, 16), "INVENTORY", 13, "text_bright")
	for column in [["STORED", 165], ["IN", 214], ["OUT", 264], ["EMR", 323]]:
		_paint_right(layer, INVENTORY_PANEL.position + Vector2(column[1], 16), column[0], 10, "muted")
	layer.draw_line(INVENTORY_PANEL.position + Vector2(8, 21), INVENTORY_PANEL.position + Vector2(324, 21), _color("border"))
	layer.draw_line(INVENTORY_PANEL.position + Vector2(8, 78), INVENTORY_PANEL.position + Vector2(324, 78), _color("border"))
	if _collecting_fixed_captions:
		_finish_fixed_captions(layer)

	if capture != null:
		capture.end_scope()

# A reporting controller can diagnose its independent service mechanism.
# Isolation or loss of telemetry is not a confirmed physical fault.
static func dock_fault_caption(entry: Dictionary) -> String:
	return "[SERVICE FAULT]" if entry.get("reporting", false) and entry.get("status", "") == "FAULT" and entry.get("maintenance", {}).get("phase", "") == "ESCALATE" else ""

func _draw_dock(layer: Node2D, index: int) -> void:
	layer.draw_texture_rect(DOCK_ENGAGED_ART if _dock_engaged[index] else DOCK_ART,
		dock_art_rect(index), false, _color("border_bright"))

func _draw_stock(layer: Node2D) -> void:
	var capture = _capture()
	if capture != null:
		capture.begin_scope("ui.warehouse.draw.stock")
	var occupied: Array[Rect2] = []
	for i in range(_stock_key.size()):
		var key: Array = _stock_key[i]
		if not key[0]:
			continue
		for slot in key[1]:
			occupied.append(slot_rect(i, slot))
	# Three contiguous, shared-texture passes replace six interleaved
	# polygon/AA polyline/line/foot commands per observed cassette.
	for part in range(CASSETTE_MASKS.size()):
		var texture: Texture2D = CASSETTE_MASKS[part]
		var tint := _color(CASSETTE_ROLES[part])
		for rect in occupied:
			layer.draw_texture_rect(texture, rect, false, tint)
	if capture != null:
		capture.end_scope()

static func _staged_total(entry: Dictionary) -> int:
	var total := 0
	for units in entry.get("staged", {}).values():
		total += int(units)
	return total

func _draw_rack_gauge(layer: Node2D, index: int, fraction: float) -> void:
	var rect := rack_gauge_rect(index)
	layer.draw_rect(rect, _color("panel"))
	var inner := rect.grow(-1.0)
	if fraction < 0.0:
		# A muted hatch explicitly distinguishes no reading from zero stock.
		for x in range(0, int(inner.size.x) - 6, 8):
			var start := inner.position + Vector2(x, inner.size.y)
			layer.draw_line(start, start + Vector2(6, -inner.size.y), _color("muted"), 1.0)
	else:
		if fraction > 0.0:
			layer.draw_rect(Rect2(inner.position, Vector2(inner.size.x * fraction, inner.size.y)), _color("accent"))
		for step in range(1, RACK_GAUGE_SEGMENTS):
			var x := inner.position.x + inner.size.x * float(step) / float(RACK_GAUGE_SEGMENTS)
			layer.draw_line(Vector2(x, inner.position.y), Vector2(x, inner.end.y), _color("panel"), 1.0)
	layer.draw_rect(rect, _color("border_bright") if fraction >= 0.0 else _color("muted"), false, 1.0)

# Independently anchored chrome; body geometry and rail poses stay
# in the original 960 x 440 authored coordinate space.
func _header_observation() -> Array:
	var reporting: bool = _readings.get("reporting", false)
	var active := 0
	var ordinary_reporting := 0
	var maintenance_active_count := 0
	var maintenance_reporting := 0
	var maintenance_fault := false
	var power := Vector2.ZERO
	var power_known := true
	for id in Model.CONSUMERS:
		var entry := _equipment(id)
		power_known = power_known and entry.has("requested_kw") and entry.has("delivered_kw")
		power += Vector2(float(entry.get("delivered_kw", 0.0)), float(entry.get("requested_kw", 0.0)))
		if id in Model.ORDINARY_CONSUMERS:
			ordinary_reporting += int(entry.get("reporting", false))
			active += int(entry.get("status") == "ACTIVE")
		if id in Model.DOCKS:
			maintenance_reporting += int(entry.get("reporting", false))
			maintenance_active_count += int(entry.get("status") == "ACTIVE")
			maintenance_fault = maintenance_fault or entry.get("status") == "FAULT"
	return [overview_right_shift(size.x), reporting, active, maintenance_reporting, maintenance_active_count, maintenance_fault, power, power_known, ordinary_reporting]

func _sync_header() -> void:
	if not is_instance_valid(_chrome):
		return
	var key := _header_observation()
	if key != _chrome_key:
		_chrome_key = key
		_chrome.queue_redraw()

func _draw_header(layer: Node2D) -> void:
	var reading := _header_observation()
	var shift: float = reading[0]
	_paint_caption(layer, Vector2(0, 17), "WAREHOUSE", 20, "text_bright")
	_paint_caption(layer, Vector2(0, 32), "TEST / TRAVERSAL LOOP" if traversal_preview else "STORAGE / MATERIAL HANDLING", 11, "accent" if traversal_preview else "muted")
	var labels := ["STOCK TELEMETRY", "ACTIVE WORK", "MAINTENANCE"]
	var values := ["AVAILABLE" if reading[1] else "NO DATA", (str(reading[2]) + " / 4" if reading[8] == 4 else (str(reading[2]) + " / PARTIAL" if reading[8] > 0 else UNKNOWN)),
		"FAULT" if reading[5] else (str(reading[4]) + " ACTIVE" if reading[3] == 2 else ("PARTIAL" if reading[3] == 1 else "NO DATA"))]
	for i in range(3):
		var rect := Rect2(244 + i * 143 + shift, 1, 139, 34)
		_paint_frame(layer, rect)
		_paint_caption(layer, rect.position + Vector2(6, 12), labels[i], 10, "muted")
		_paint_caption(layer, rect.position + Vector2(6, 28), values[i], 12, "alert_warning" if i == 2 and reading[5] else "text_bright")
	var power: Vector2 = reading[6]
	var limited := power.x + Model.SUPPLY_EPS < power.y
	for i in range(2):
		var rect := overview_summary_rect(i + 1, size.x)
		layer.draw_line(Vector2(rect.position.x, 3), Vector2(rect.position.x, 34), _color("border"))
		_paint_right(layer, Vector2(rect.end.x, 12), "DEL / DEMAND" if i == 0 else "UNSERVED", 10, "muted")
		var value := ("%.1f / %.1f kW" % [power.x, power.y]) if i == 0 else ("%.1f kW" % maxf(0.0, power.y - power.x))
		_paint_right(layer, Vector2(rect.end.x, 30), value if reading[7] else UNKNOWN, 15, "warning" if limited else ("accent" if i == 0 else "muted"))
	layer.draw_line(Vector2(0, 37), Vector2(CANVAS.x + shift, 37), _color("border"))

static func _timer(seconds: int) -> String:
	return "%02d:%02d" % [floori(float(seconds) / 60.0), seconds % 60]

static func staging_cell_rect(index: int, slot: int) -> Rect2:
	return Rect2(STATIONS[index].position + Vector2(8 + (slot % 5) * 19, 45 + floori(float(slot) / 5.0) * 17), Vector2(16, 13))

static func staging_segments(counts: Dictionary) -> Array:
	var segments := []
	var offset := 0
	for i in range(Model.Inventory.CATEGORIES.size()):
		var amount := int(counts.get(Model.Inventory.CATEGORIES[i], 0))
		for unit in range(amount):
			if offset >= Model.Inventory.STAGING_CAPACITY:
				return segments
			segments.append([floori(float(offset) / 4.0), offset % 4, i])
			offset += 1
	return segments

func _draw_staging_composition(layer: Node2D, index: int, entry: Dictionary) -> void:
	var known: bool = entry.get("reporting", false)
	var counts: Dictionary = entry.get("staged", {})
	if known:
		# Merge adjacent units of one category in a cell into one draw.
		# At most thirteen colored rectangles per full forty-unit buffer.
		var segments := staging_segments(counts)
		var cursor := 0
		while cursor < segments.size():
			var first: Array = segments[cursor]
			var count := 1
			while cursor + count < segments.size():
				var next: Array = segments[cursor + count]
				if next[0] != first[0] or next[2] != first[2]:
					break
				count += 1
			var cell := staging_cell_rect(index, first[0]).grow(-1.0)
			var width := cell.size.x / 4.0
			layer.draw_rect(Rect2(cell.position + Vector2(width * first[1], 0), Vector2(width * count, cell.size.y)), _color(MATERIAL_ROLES[first[2]]))
			cursor += count
	for i in range(4):
		var at: Vector2 = STATIONS[index].position + Vector2(8 + (i % 2) * 48, 92 + floori(float(i) / 2.0) * 16)
		_paint_caption(layer, at, MATERIAL_SHORT[i], 10, MATERIAL_ROLES[i] if known else "muted")
		_paint_right(layer, at + Vector2(38, 0), "%02d" % int(counts.get(Model.Inventory.CATEGORIES[i], 0)) if known else UNKNOWN, 10, "text_bright" if known else "muted")

static func transfer_phase(reading: Dictionary) -> String:
	if not reading.get("reporting", false):
		return "NO DATA"
	return {"RETURN PREPARATION": "PREPARING", "WAIT RECEIPT": "AWAIT RECEIPT", "DISPATCH PREPARATION": "LOADING"}.get(reading.get("phase", "IDLE"), reading.get("phase", "IDLE"))

func _fit_register(layer: Node2D, at: Vector2, value: String, width: float, pixels: int = 11, role: String = "text") -> void:
	while pixels > 9 and _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x > width:
		pixels -= 1
	while not value.is_empty() and _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x > width:
		value = value.substr(0, value.length() - 1)
	_paint_caption(layer, at, value, pixels, role)

func _draw_inbound_row(layer: Node2D, rect: Rect2, y: float, label: String, reading: Dictionary) -> void:
	var phase := transfer_phase(reading)
	_paint_caption(layer, Vector2(rect.position.x + 6, y), label, 10, "muted")
	if reading.has("units"):
		_paint_right(layer, Vector2(rect.end.x - 6, y), "%02d" % int(reading.units), 11, "text_bright")
	var detail := str(reading.get("category", ""))
	if reading.has("counts"):
		var parts: Array[String] = []
		for i in range(4):
			var amount := int(reading.counts.get(Model.Inventory.CATEGORIES[i], 0))
			if amount > 0:
				parts.append("%s%02d" % [MATERIAL_SHORT[i], amount])
		detail = " ".join(parts)
	_fit_register(layer, Vector2(rect.position.x + 6, y + 12), detail, rect.size.x - 12, 11)
	var timed: bool = reading.has("remaining") and int(reading.remaining) > 0 and phase in ["PREPARING", "IN TRANSIT", "RECEIVING"]
	_fit_register(layer, Vector2(rect.position.x + 6, y + 24), phase, rect.size.x - (48 if timed else 12), 10, "accent" if timed else "muted")
	if timed:
		_paint_right(layer, Vector2(rect.end.x - 6, y + 24), _timer(int(reading.remaining)), 10, "text_bright")

func _draw_transfer_registers(layer: Node2D) -> void:
	var transfers: Dictionary = _readings.get("transfers", {})
	var incoming: Rect2 = TRANSFER_PANELS[0]
	_draw_inbound_row(layer, incoming, incoming.position.y + 30, "RECLAMATION", transfers.get("reclamation", {}))
	_draw_inbound_row(layer, incoming, incoming.position.y + 77, "MAT-01 RETURN", transfers.get("returns", {}))
	var outgoing: Rect2 = TRANSFER_PANELS[1]
	var shipment: Dictionary = transfers.get("dispatch", {})
	var phase := transfer_phase(shipment)
	_paint_caption(layer, outgoing.position + Vector2(6, 30), "TO MAT-01", 10, "muted")
	_fit_register(layer, outgoing.position + Vector2(6, 45), str(shipment.get("category", "")), 124, 11)
	_fit_register(layer, outgoing.position + Vector2(6, 60), phase, 124, 11, "accent" if phase in ["LOADING", "IN TRANSIT", "RECEIVING"] else "muted")
	if shipment.has("units"):
		var transported := phase in ["IN TRANSIT", "RECEIVING", "AWAIT RECEIPT"]
		_paint_caption(layer, outgoing.position + Vector2(6, 74), "SHIPMENT" if transported else "REQUESTED", 10, "muted")
		_paint_right(layer, Vector2(outgoing.end.x - 6, outgoing.position.y + 74), "%02d" % int(shipment.units), 11)
		_paint_caption(layer, outgoing.position + Vector2(6, 88), "CARGO" if transported else "COMMITTED", 10, "muted")
		_paint_right(layer, Vector2(outgoing.end.x - 6, outgoing.position.y + 88), "%02d" % int(shipment.committed) if shipment.has("committed") else UNKNOWN, 11)
	if shipment.has("remaining") and int(shipment.remaining) > 0:
		_paint_caption(layer, outgoing.position + Vector2(6, 103), "PHASE TIME", 10, "muted")
		_paint_right(layer, Vector2(outgoing.end.x - 6, outgoing.position.y + 103), _timer(int(shipment.remaining)), 11, "text_bright")

func _draw_readouts(layer: Node2D) -> void:
	var capture = _capture()
	if capture != null:
		capture.begin_scope("ui.warehouse.draw.readouts")
	_draw_transfer_registers(layer)
	for i in range(4):
		var rack := _rack(i)
		if lettering_backend() != "grouped_fixed":
			_paint_fixed_entry(layer, _rack_caption(i))
		var fraction := rack_stock_fraction(rack)
		var available := fraction >= 0.0
		_draw_rack_gauge(layer, i, fraction)
		var warning := "NO TELEMETRY" if not available else ("ACCESS BLOCKED" if not rack.get("accessible", true) else "")
		if not warning.is_empty():
			var art := rack_art_rect(i)
			var at := art.position + Vector2(art.size.x * 0.5, 31)
			var width := _font.get_string_size(warning, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
			var backing := Rect2(at - Vector2(width * 0.5 + 6, 12), Vector2(width + 12, 16))
			layer.draw_rect(backing, _color("panel"))
			layer.draw_rect(backing, _color("warning"), false, 1.0)
			_paint_center(layer, at, warning, 11, "warning")
	var total_stored := 0
	var total_capacity := 0
	var all_known := true
	var all_inbound_known := true
	var totals := Vector3i.ZERO
	for i in range(4):
		var rack := _rack(i)
		var at := INVENTORY_PANEL.position + Vector2(8, 33 + i * 14)
		var known := rack_stock_fraction(rack) >= 0.0
		all_known = all_known and known
		total_stored += int(rack.get("stored", 0)) if known else 0
		total_capacity += int(rack.get("capacity", 0))
		if lettering_backend() != "grouped_fixed":
			_paint_fixed_entry(layer, _inventory_caption(i))
		_paint_right(layer, Vector2(INVENTORY_PANEL.position.x + 165, at.y), inventory_quantity_text(rack), 11, "text_bright" if known else "muted")
		var incoming_known: bool = known and rack.get("inbound_known", false)
		all_inbound_known = all_inbound_known and incoming_known
		var incoming := int(rack.get("inbound", 0))
		var outgoing := int(rack.get("outbound", 0))
		var emergency := int(rack.get("emergency_reserved", 0))
		totals += Vector3i(incoming, outgoing, emergency)
		_paint_right(layer, Vector2(INVENTORY_PANEL.position.x + 214, at.y), "%02d" % incoming if incoming_known else UNKNOWN, 11, "accent" if incoming_known and incoming > 0 else "muted")
		_paint_right(layer, Vector2(INVENTORY_PANEL.position.x + 264, at.y), "%02d" % outgoing if known else UNKNOWN, 11, "text_bright" if known and outgoing > 0 else "muted")
		_paint_right(layer, Vector2(INVENTORY_PANEL.position.x + 323, at.y), "%02d" % emergency if known else UNKNOWN, 11, "warning" if known and emergency > 0 else "muted")
	if lettering_backend() != "grouped_fixed":
		_paint_fixed_entry(layer, _total_caption())
	var total_text := ("%03d / %03d" % [total_stored, total_capacity]) if all_known else (UNKNOWN + (" / %03d" % total_capacity if total_capacity > 0 else ""))
	_paint_right(layer, INVENTORY_PANEL.position + Vector2(165, 89), total_text, 11, "text_bright" if all_known else "muted")
	_paint_right(layer, INVENTORY_PANEL.position + Vector2(214, 89), str(totals.x) if all_inbound_known else UNKNOWN, 11, "muted")
	_paint_right(layer, INVENTORY_PANEL.position + Vector2(264, 89), str(totals.y) if all_known else UNKNOWN, 11, "muted")
	_paint_right(layer, INVENTORY_PANEL.position + Vector2(323, 89), str(totals.z) if all_known else UNKNOWN, 11, "muted")
	for i in range(2):
		var entry := _equipment(STATION_IDS[i])
		var p: Vector2 = STATIONS[i].position
		var known: bool = entry.get("reporting", false)
		var total := _staged_total(entry)
		_paint_center(layer, p + Vector2(54, 34), ("%02d/40" % total) if known else UNKNOWN + "/40", 14)
		_draw_staging_composition(layer, i, entry)
		_paint_center(layer, p + Vector2(54, 135), str(entry.get("status", "UNAVAILABLE")), 11, "text" if known else "warning")
		if entry.get("status") == "ACTIVE" and int(entry.get("remaining", 0)) > 0:
			_paint_center(layer, p + Vector2(54, 147), _timer(int(entry.remaining)), 10, "muted")
		var dock := _equipment(Model.DOCKS[i])
		var dock_status := str(dock.get("status", "UNAVAILABLE"))
		if dock_status == "UNAVAILABLE":
			dock_status = "UNAVAIL."
		var fault_caption := dock_fault_caption(dock)
		_paint_right(layer, DOCK_RECTS[i].end - Vector2(4, 3), dock_status, 10, "alert_warning" if not fault_caption.is_empty() else "muted")
		entry = _equipment(Model.Inventory.HANDLERS[i])
		p = PANELS[i].position
		var job: Dictionary = entry.get("job", {})
		var off := handler_off(entry)
		var display_status := _carriage_status(i, entry)
		var rail_blocked: bool = entry.get("rail_blocked", false)
		var interlock: bool = entry.get("recovery_wait", false)
		var handler_status := "RAIL BLOCKED" if rail_blocked else ("INTERLOCK" if interlock else ("SHUTDOWN" if entry.get("shutdown_pending", false) else display_status))
		_paint_right(layer, p + Vector2(282, 16), handler_status, 11, "alert_warning" if display_status == "FAULT" or off else ("warning" if handler_status in ["BLOCKED", "RAIL BLOCKED"] else "muted"))
		var task: String = str(job.direction) + " / " + str(job.category) if not job.is_empty() else ("LAST KNOWN POS." if off and _carriage_keys[i][0] else ("POSITION UNKNOWN" if off else ("NO TASK" if entry.get("reporting", false) else "NO TELEMETRY")))
		var travel: Dictionary = entry.get("travel", {})
		if not travel.is_empty():
			task = "DOCK RETRIEVAL" if travel.kind == "RETRIEVE" else ("RETURN TO DOCK" if travel.kind == "RETURN" else "REDEPLOY / RESUME")
		elif display_status == "LAST POSITION":
			task = "TRACKING LOST"
		elif off and entry.get("parked", false):
			task = "PARKED / OFF"
		elif entry.get("parked", false) and job.is_empty():
			task = "PARKED"
		_fit_register(layer, p + Vector2(8, 30), task, 132, 11, "alert_warning" if off else "text")
		var cargo := UNKNOWN if not entry.get("reporting", false) else ("%02d / 20" % (int(job.units) if job.get("picked", false) else 0))
		_paint_caption(layer, p + Vector2(8, 44), "CARGO " + cargo, 11)
		if not travel.is_empty():
			var fraction := clampf(1.0 - float(travel.remaining) / float(travel.duration), 0.0, 1.0)
			var progress := Rect2(p + PANEL_PROGRESS.position, PANEL_PROGRESS.size).grow(-1.0)
			layer.draw_rect(Rect2(progress.position, Vector2(progress.size.x * fraction, progress.size.y)), _color("accent"))
			var travel_phase := "RAIL BLOCKED" if rail_blocked else ("INTERLOCK" if interlock else str(travel.kind))
			var travel_timed: bool = not rail_blocked and not interlock and entry.get("status") == "ACTIVE"
			_fit_register(layer, p + Vector2(8, 57), travel_phase + (" / " + _timer(int(travel.remaining)) if travel_timed else ""), 132, 10, "muted" if travel_timed else "warning")
		elif not job.is_empty():
			var total_duration := int(entry.get("task_duration", 5 + int(job.units)))
			var task_remaining := int(entry.get("task_remaining", int(entry.remaining) + (0 if job.picked else int(job.units))))
			var fraction := clampf(1.0 - float(task_remaining) / float(maxi(1, total_duration)), 0.0, 1.0)
			var progress := Rect2(p + PANEL_PROGRESS.position, PANEL_PROGRESS.size).grow(-1.0)
			layer.draw_rect(Rect2(progress.position, Vector2(progress.size.x * fraction, progress.size.y)), _color("accent"))
			var job_phase := "SUSPENDED" if entry.get("parked", false) else ("RAIL BLOCKED" if rail_blocked else ("BLOCKED" if entry.status == "BLOCKED" else str(entry.get("phase", "CARRYING" if job.picked else "POSITIONING"))))
			var job_timed: bool = entry.status == "ACTIVE" and not rail_blocked and not entry.get("parked", false)
			_fit_register(layer, p + Vector2(8, 57), job_phase + (" / " + _timer(int(entry.get("phase_remaining", entry.remaining))) if job_timed else ""), 132, 10, "muted" if job_timed else "warning")
		elif off and not _carriage_keys[i][0]:
			# A red identifier in the panel when no last position is
			# available; never place an invented vehicle on the schematic.
			_paint_caption(layer, p + Vector2(8, 57), "OFF / NO POSITION", 10, "alert_warning")
		_paint_right(layer, p + Vector2(282, 30), "HND %.1f/%.1f kW" % [entry.get("delivered_kw", 0.0), entry.get("requested_kw", 0.0)], 11)
		_paint_right(layer, p + Vector2(282, 44), "DCK %.1f/%.1f kW" % [dock.get("delivered_kw", 0.0), dock.get("requested_kw", 0.0)], 11)
		var local: Dictionary = dock.get("maintenance", {})
		var service_text := "LOCAL / STANDBY" if dock.get("reporting", false) else "LOCAL / NO DATA"
		if not local.is_empty():
			service_text = "EXTERNAL REQUIRED" if local.phase == "ESCALATE" else str("INSPECT" if local.phase == "ROUTINE" else local.phase)
			if dock.get("status") == "ACTIVE" and int(local.remaining) > 0:
				service_text += " / " + _timer(int(local.remaining))
		_paint_right(layer, p + Vector2(282, 57), service_text, 10, "alert_warning" if not fault_caption.is_empty() else ("warning" if local.get("phase", "") in ["RAIL BLOCKED", "INTERLOCK"] else "muted"))
	var status := _feedback if not _feedback.is_empty() else ("SELECTED / " + selected_id if not selected_id.is_empty() else "")
	_paint_center(layer, Vector2(480, 332), status, 11, "warning" if _feedback_rejected else "accent")
	if capture != null:
		capture.end_scope()

# Base alignment helpers call this virtual paint method. Collect only
# fixed captions; live telemetry and controls retain native lettering.
func _paint_caption(target: CanvasItem, at: Vector2, value: String, pixels: int = 14, role: String = "text") -> void:
	if _collecting_fixed_captions:
		_fixed_caption_source.append([at, value, pixels, role])
		return
	super(target, at, value, pixels, role)

func _draw_fault_label(layer: Node2D, caption: String) -> void:
	var width := _font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
	layer.draw_string(_font, Vector2(-width * 0.5, 0), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, _color("alert_warning"))

func _draw_carriage(layer: Node2D, index: int) -> void:
	var key: Array = _carriage_keys[index]
	if key.is_empty() or not key[0]:
		return
	var tint := "alert_warning" if key[2] in ["OFF", "FAULT"] else ("warning" if key[2] == "BLOCKED" else "border_bright")
	var stale_color := Color("#626970") if palette_id == "avionics_white" else Color("#969b9f")
	var carriage_color: Color = stale_color if key[2] == "LAST POSITION" else _color(tint)
	if _position_limited[index]:
		# An upright callout, not a second fabricated carriage position.
		var offset: Vector2 = _marker_offsets[index]
		var marker := Rect2(offset + POSITION_MARKER_RECT.position, POSITION_MARKER_RECT.size)
		layer.draw_set_transform(Vector2.ZERO, -layer.rotation)
		layer.draw_line(Vector2.ZERO, offset, carriage_color, 1.0, true)
		layer.draw_circle(Vector2.ZERO, 3.0, carriage_color)
		layer.draw_rect(marker, _color("panel_alt"))
		layer.draw_rect(marker, carriage_color, false, 1.0)
		layer.draw_string(_font, offset + Vector2(-6, 4), "%02d" % (index + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, carriage_color)
		if key[2] in ["FAULT", "LAST POSITION"]:
			var caption := "[%s]" % key[2]
			var at := offset + Vector2(0, POSITION_MARKER_RECT.position.y - 4.0)
			var width := _font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			layer.draw_rect(Rect2(at - Vector2(width * 0.5 + 2, 10), Vector2(width + 4, 13)), _color("panel"))
			if key[2] == "LAST POSITION":
				layer.draw_string(_font, at - Vector2(width * 0.5, 0), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, carriage_color)
		layer.draw_set_transform(Vector2.ZERO)
		return
	# Opaque chassis silhouette prevents rails showing through the art.
	var body := PackedVector2Array([Vector2(-17, -7), Vector2(17, -7), Vector2(19, -5),
		Vector2(19, 5), Vector2(17, 7), Vector2(-17, 7), Vector2(-19, 5), Vector2(-19, -5)])
	layer.draw_colored_polygon(body, _color("panel_alt"))
	layer.draw_texture_rect(HANDLER_ART, CAR_RECT, false, carriage_color)
	if key[1]:
		var p := CAR_CARGO_RECT.position
		var extent := CAR_CARGO_RECT.size
		var cargo := PackedVector2Array([p + Vector2(2, 0), p + Vector2(extent.x - 2, 0),
			p + Vector2(extent.x, 2), p + Vector2(extent.x, extent.y - 2),
			p + Vector2(extent.x - 2, extent.y), p + Vector2(2, extent.y),
			p + Vector2(0, extent.y - 2), p + Vector2(0, 2)])
		layer.draw_colored_polygon(cargo, _color("active_bg"))
		var outline := cargo.duplicate()
		outline.append(cargo[0])
		layer.draw_polyline(outline, _color("accent"), 1.0, true)
	# Keep the identifier upright even as the vehicle follows curves.
	layer.draw_set_transform(Vector2.ZERO, -layer.rotation)
	_paint_center(layer, Vector2(0, 3), "%02d" % (index + 1), 8, "alert_warning" if key[2] in ["OFF", "FAULT"] else "text_bright")
	if key[2] in ["FAULT", "LAST POSITION"]:
		var caption := "[%s]" % key[2]
		# Keep the label above the rotated footprint, upright in screen space.
		var top := carriage_bounds(Vector2.ZERO, layer.rotation).position.y
		var at := Vector2(0, top - 4.0)
		var width := _font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		layer.draw_rect(Rect2(at - Vector2(width * 0.5 + 2, 10), Vector2(width + 4, 13)), _color("panel"))
		if key[2] == "LAST POSITION":
			layer.draw_string(_font, at - Vector2(width * 0.5, 0), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, carriage_color)
	layer.draw_set_transform(Vector2.ZERO)

func _draw_selection(layer: Node2D) -> void:
	if selected_id.is_empty() or not _hits.has(selected_id):
		return
	var button: Button = hit_buttons[selected_id]
	if button.visible:
		layer.draw_rect(_hits[selected_id].grow(2), _color("accent"), false, 2.0)
