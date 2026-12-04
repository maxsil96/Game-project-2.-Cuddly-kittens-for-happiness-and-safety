extends "res://ui/logistics_page.gd"
## First live warehouse schematic. Fixed geometry, stock and telemetry
## overlays, two retained carriage glyphs, native target-bound hit controls.
## Detached warehouse observations; bounded frame motion only for visible glyphs.
signal equipment_command_requested(action: String, target: String)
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
# Original equipment footprints; fewer, taller storage bays.
const RACKS := [Rect2(280, 48, 190, 113), Rect2(490, 48, 190, 113),
	Rect2(280, 207, 190, 113), Rect2(490, 207, 190, 113)]
const STATIONS := [Rect2(12, 108, 108, 150), Rect2(840, 108, 108, 150)]
const DOCK_RECTS := [Rect2(149, 242, 108, 78), Rect2(703, 242, 108, 78)]
const PANELS := [Rect2(12, 336, 318, 94), Rect2(630, 336, 318, 94)]
const INVENTORY_PANEL := Rect2(342, 336, 276, 94)
const PANEL_PROGRESS := Rect2(9, 61, 150, 5)
const HANDLER_CONTROL := Rect2(9, 69, 145, 22)
const DOCK_CONTROL := Rect2(164, 69, 145, 22)
const RAIL_Y = RailTopology.RAIL_Y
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
var _structure: Node2D
var _dock_layers: Array[Node2D] = []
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
var _feedback := ""
var _feedback_rejected := false
var _layout_key: Array = []
var _rail_topology := RailTopology.new()
var _rail_paths: Array[PackedVector2Array] = []
# Preserve plans across workspace reconstruction within this station.
# Only presentation state; no authority or persisted route reservations.
var route_memory: Dictionary = {}
# Set at construction only for the isolated continuous developer workload.
var traversal_preview := false
var _task_plans: Array[Dictionary] = [{}, {}]
var _position_limited: Array[bool] = [false, false]
var _route_search_clear := true
const VISUAL_RETURN_SECONDS := 6
var _observed_second := -1
var _motion_rate := 0
var _visual_extra := 0.0
var _motion_offsets: Array[float] = [0.0, 0.0]
var _returns: Array[Dictionary] = [{}, {}]
var _motion_entries: Array = [{}, {}]
var _motion_plans: Array[Dictionary] = [{}, {}]
var _guard_index := -1

func _init(palette: String = "amber") -> void:
	super(palette, SERVICE, false)
	mouse_filter = Control.MOUSE_FILTER_STOP

func _ready() -> void:
	set_process(false)
	_rail_paths = _rail_topology.drawing_paths()
	_structure = _layer("WarehouseStructure", _draw_structure)
	for i in range(2):
		_dock_layers.append(_layer("Dock%d" % (i + 1), _draw_dock.bind(i)))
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
		_add_target("panel:" + Model.Inventory.HANDLERS[i], Rect2(PANELS[i].position, Vector2(PANELS[i].size.x, 22)), Model.Inventory.HANDLERS[i])
		_add_command(Model.Inventory.HANDLERS[i], Rect2(PANELS[i].position + HANDLER_CONTROL.position, HANDLER_CONTROL.size))
		_add_command(Model.DOCKS[i], Rect2(PANELS[i].position + DOCK_CONTROL.position, DOCK_CONTROL.size))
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
	for layer in _dock_layers:
		_set_layer_transform(layer, _offset, _scale)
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
	if key.begins_with("command:"):
		var pixels := maxi(9, roundi(11.0 * _scale))
		if button.get_theme_font_size("font_size") != pixels:
			button.add_theme_font_size_override("font_size", pixels)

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
		_sync_dynamic()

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

# Compatibility helper for focused route/geometry checks. All actual
# planning uses the same named sections as the retained drawing paths.
static func positioning_path(index: int, source: Vector2) -> PackedVector2Array:
	var topology := RailTopology.new()
	var route := topology.shortest_route(RailTopology.dock_node(index), topology.node_at(source))
	return route.get("points", PackedVector2Array())

static func _path_length(points: PackedVector2Array) -> float:
	return RailTopology.path_length(points)

static func point_along(points: PackedVector2Array, distance: float) -> Vector2:
	return RailTopology.point_along(points, distance)

static func task_candidates(topology: RailTopology, index: int, job: Dictionary, start_pose: Dictionary = {}) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if job.is_empty():
		return result
	var rack_index := Model.Inventory.CATEGORIES.find(job.get("category", ""))
	if rack_index < 0:
		return result
	var inbound: bool = job.get("direction", "") == Model.Inventory.INBOUND
	# Keep the original preferred lane first, but offer both access
	# lanes at an observed departure. They are equivalent abstractions.
	var lane_groups: Array = [[], []]
	for preference in range(2):
		var lane := index if preference == 0 else 1 - index
		var rack := RailTopology.rail_node(lane, "RACK-W" if rack_index % 2 == 0 else "RACK-E")
		var source := RailTopology.rail_node(lane, "RECEIVING") if inbound else rack
		var destination := rack if inbound else RailTopology.rail_node(lane, "DISPATCH")
		var empty_routes := topology.route_candidates(RailTopology.dock_node(index), source) if start_pose.is_empty() else topology.routes_from_position(start_pose.position, source)
		for empty in empty_routes:
			for loaded in topology.route_candidates(source, destination):
				lane_groups[preference].append({"empty": empty, "loaded": loaded})
	# Interleave lane preferences so both shortest choices enter the
	# bounded candidate search before long detours.
	for j in range(maxi(lane_groups[0].size(), lane_groups[1].size())):
		for group in lane_groups:
			if j < group.size():
				result.append(group[j])
	return result

static func task_plan(topology: RailTopology, index: int, job: Dictionary) -> Dictionary:
	var candidates := task_candidates(topology, index, job)
	return candidates[0] if not candidates.is_empty() else {}

static func _job_key(entry: Dictionary) -> Array:
	var job: Dictionary = entry.get("job", {})
	return [] if job.is_empty() else [job.get("direction"), job.get("category"), job.get("units")]

static func _completed_pose(old: Dictionary, plan: Dictionary, gap: int) -> Dictionary:
	# Only infer the delivery anchor at a directly observed completion
	# boundary, not after unobserved multi-task history.
	if gap != 1 or old.get("status", "") != "ACTIVE" or old.get("remaining", 0) != 1:
		return {}
	if not old.get("job", {}).get("picked", false) or plan.is_empty():
		return {}
	return RailTopology.pose_at(plan.loaded, 1.0)

func _return_entry(info: Dictionary) -> Dictionary:
	var remaining := VISUAL_RETURN_SECONDS - maxi(0, _observed_second - int(info.get("started", _observed_second)))
	return {"status": "ACTIVE", "job": {"picked": true, "units": VISUAL_RETURN_SECONDS},
		"duration": VISUAL_RETURN_SECONDS, "remaining": maxi(0, remaining)}

func _return_candidates(index: int, start: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if start.is_empty():
		return result
	for route in _rail_topology.routes_from_position(start.position, RailTopology.dock_node(index)):
		if float(route.length) > 0.001:
			result.append({"loaded": route})
	return result

func _coordinate_routes(entries: Array) -> void:
	if entries[0].is_empty() or entries[1].is_empty():
		return
	var bases: Array[Dictionary] = [{}, {}]
	var alternatives: Array = [[], []]
	var stationary: Array = [{}, {}]
	var effective: Array = entries.duplicate()
	var returns: Array[Dictionary] = [{}, {}]
	var changed := false
	var gap := _observed_second - int(route_memory.get("stamp", _observed_second))
	for i in range(2):
		var id: String = Model.Inventory.HANDLERS[i]
		var entry: Dictionary = entries[i]
		var previous: Dictionary = route_memory.get(id, {})
		var old: Dictionary = previous.get("entry", {})
		var job: Dictionary = entry.get("job", {})
		var old_job: Dictionary = old.get("job", {})
		var known: bool = entry.get("reporting", false)
		var key := _job_key(entry)
		var old_key := _job_key(old)
		var plan: Dictionary = previous.get("plan", {})
		var old_return: Dictionary = previous.get("return", {})
		var complete := _completed_pose(old, plan, gap)
		var new_job: bool = not job.is_empty() and (key != old_key or plan.is_empty()
			or (not job.picked and old_job.get("picked", false))
			or (job.get("picked", false) == old_job.get("picked", false) and int(entry.get("remaining", 0)) > int(old.get("remaining", 0))))
		if handler_off(entry):
			stationary[i] = last_observed_poses.get(id, {})
			bases[i] = plan
		elif not known:
			bases[i] = {}
		elif job.is_empty():
			var returning: Dictionary = old_return
			if not returning.is_empty() and _return_entry(returning).remaining <= 0:
				returning = {}
			elif returning.is_empty():
				var start: Dictionary = complete
				if start.is_empty() and handler_off(old) and gap >= 0 and gap <= 1:
					start = last_observed_poses.get(id, {})
				var candidates := _return_candidates(i, start)
				if not candidates.is_empty():
					returning = {"started": _observed_second, "plan": candidates[0]}
					_motion_offsets[i] = _visual_extra
					alternatives[i] = candidates
					changed = true
			returns[i] = returning
			if returning.is_empty():
				stationary[i] = carriage_pose(i, entry)
			else:
				effective[i] = _return_entry(returning)
				bases[i] = returning.plan
				stationary[i] = VisualRoutes.pose(bases[i], effective[i])
		else:
			if new_job:
				_motion_offsets[i] = _visual_extra
				var resume: bool = handler_off(old) and not plan.is_empty() and previous.get("job_key", []) == key
				if resume:
					new_job = false
				else:
					var start: Dictionary = {}
					if not job.picked and is_zero_approx(VisualRoutes.phase(entry)) and gap >= 0 and gap <= 1:
						start = complete
						if start.is_empty() and not old_return.is_empty():
							# Interrupt at the last displayed position, not at
							# a predicted hidden future position.
							start = last_observed_poses.get(id, {})
							if start.is_empty():
								start = VisualRoutes.pose(old_return.plan, _return_entry(old_return))
					var candidates := task_candidates(_rail_topology, i, job, start)
					if candidates.is_empty():
						candidates = task_candidates(_rail_topology, i, job)
					plan = candidates[0] if not candidates.is_empty() else {}
					if not job.picked and is_zero_approx(VisualRoutes.phase(entry)):
						alternatives[i] = candidates
			bases[i] = plan
			stationary[i] = VisualRoutes.pose(plan, entry)
		if old.get("status", "") != entry.get("status", "") and entry.get("status", "") == "ACTIVE":
			_motion_offsets[i] = _visual_extra
		changed = changed or new_job or old.get("status", "") != entry.get("status", "") or (known and key != old_key)
		changed = changed or old_return.is_empty() != returns[i].is_empty()
	if changed:
		var first := VisualRoutes.options(effective[0], bases[0], alternatives[0])
		var second := VisualRoutes.options(effective[1], bases[1], alternatives[1])
		var chosen := VisualRoutes.choose(effective, first, second, stationary)
		bases[0] = chosen.plans[0]
		bases[1] = chosen.plans[1]
		route_memory["clear"] = chosen.clear
	_route_search_clear = route_memory.get("clear", true)
	_motion_entries = effective
	_motion_plans = bases
	_returns = returns
	for i in range(2):
		var id: String = Model.Inventory.HANDLERS[i]
		var entry: Dictionary = entries[i]
		var old_record: Dictionary = route_memory.get(id, {})
		var remembered_key: Array = old_record.get("job_key", []) if handler_off(entry) else _job_key(entry)
		if not returns[i].is_empty():
			returns[i]["plan"] = bases[i]
			_task_plans[i] = {}
		else:
			_task_plans[i] = bases[i]
		route_memory[id] = {"entry": entry, "plan": _task_plans[i], "job_key": remembered_key, "return": returns[i]}
	route_memory["stamp"] = _observed_second

# Presentation coordinates, not physical path/position authority. At idle
# show a parked carriage, otherwise interpolate the reported phase only.
static func carriage_pose(index: int, entry: Dictionary, plan: Dictionary = {}) -> Dictionary:
	var job: Dictionary = entry.get("job", {})
	if job.is_empty():
		return {"position": _dock_position(index), "angle": PI * 0.5}
	var paths := plan if not plan.is_empty() else task_plan(RailTopology.new(), index, job)
	if paths.is_empty():
		return {}
	return VisualRoutes.pose(paths, entry)

static func carriage_position(index: int, entry: Dictionary) -> Vector2:
	return carriage_pose(index, entry).get("position", Vector2.ZERO)

# Axis-aligned native hit region follows the rotated artwork, including
# the vertical parked orientation. Selection does not depend on texture alpha.
static func carriage_bounds(at: Vector2, angle: float) -> Rect2:
	return Transform2D(angle, at) * CAR_RECT

# Engaged artwork represents the idle parking abstraction, not a repair
# state. Missing telemetry, disabled/unpowered dock, or assigned work
# cannot assert engagement. No independent mechanical state is invented.
static func dock_engaged(handler: Dictionary, dock: Dictionary) -> bool:
	return handler.get("reporting", false) and handler.get("status", "") == "STANDBY" \
		and handler.get("job", {}).is_empty() and dock.get("reporting", false) \
		and dock.get("status", "") == "STANDBY"

# An explicit OFF command is known independently of device telemetry.
# Retain the last observed schematic position, but never invent a dock
# position if an off handler has not been observed in this station session.
static func handler_off(entry: Dictionary) -> bool:
	return entry.has("enabled") and not entry.enabled and entry.get("status", "") == "OFF"

static func inventory_quantity_text(rack: Dictionary) -> String:
	var capacity := int(rack.get("capacity", 0))
	if capacity <= 0:
		return UNKNOWN
	var quantity := ("%03d" % int(rack.stored)) if rack_stock_fraction(rack) >= 0.0 else UNKNOWN
	return "%s / %03d" % [quantity, capacity]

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
	var entries: Array = [_equipment(Model.Inventory.HANDLERS[0]), _equipment(Model.Inventory.HANDLERS[1])]
	_coordinate_routes(entries)
	_guard_index = -1
	var initial := _display_poses(entries, 0.0)
	if not initial[0].is_empty() and not initial[1].is_empty():
		if VisualRoutes.overlaps(initial[0], initial[1]) or (not _route_search_clear and not VisualRoutes.pair_clear(_motion_entries, _motion_plans, initial, 1.0)):
			_guard_index = _fallback_index()
	_apply_carriages(entries)
	_update_motion_processing()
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

func _display_poses(entries: Array, extra: float) -> Array[Dictionary]:
	var poses: Array[Dictionary] = [{}, {}]
	for i in range(2):
		var id: String = Model.Inventory.HANDLERS[i]
		var entry: Dictionary = entries[i]
		if entry.get("reporting", false):
			if not _returns[i].is_empty() or not entry.get("job", {}).is_empty():
				var time := maxf(0.0, extra - _motion_offsets[i]) if _motion_entries[i].get("status", "") == "ACTIVE" else 0.0
				poses[i] = VisualRoutes.pose(_motion_plans[i], _motion_entries[i], time)
			else:
				poses[i] = carriage_pose(i, entry)
		elif handler_off(entry):
			poses[i] = last_observed_poses.get(id, {})
		elif not entry.is_empty():
			last_observed_poses.erase(id)
	return poses

func _fallback_index() -> int:
	# Prefer a genuine stationary obstacle over a moving glyph, and
	# ordinary handling over decorative return when both are moving.
	var a_active: bool = _motion_entries[0].get("status", "") == "ACTIVE"
	var b_active: bool = _motion_entries[1].get("status", "") == "ACTIVE"
	if a_active != b_active:
		return 0 if a_active else 1
	if _returns[0].is_empty() != _returns[1].is_empty():
		return 1 if _returns[0].is_empty() else 0
	return 1

func _apply_carriages(entries: Array) -> void:
	var poses := _display_poses(entries, _visual_extra)
	var previous_limited := _position_limited
	_position_limited = [false, false]
	var hide_index := _guard_index
	if hide_index < 0 and VisualRoutes.overlaps(poses[0], poses[1]):
		hide_index = _fallback_index()
	if hide_index >= 0 and not poses[0].is_empty() and not poses[1].is_empty():
		_position_limited[hide_index] = true
		poses[hide_index] = {}
	if previous_limited != _position_limited:
		_readout_layer.queue_redraw()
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
		if known:
			if not pose.is_empty():
				last_observed_poses[id] = pose.duplicate()
			elif _position_limited[i]:
				last_observed_poses.erase(id)
		var visible_pose := not pose.is_empty()
		var key: Array = [visible_pose, known and job.get("picked", false), entry.get("status", "UNAVAILABLE")]
		var at: Vector2 = pose.get("position", Vector2.ZERO)
		var angle: float = pose.get("angle", 0.0)
		var position_on_canvas := _offset + at * _scale
		if carriage.position != position_on_canvas or carriage.scale != Vector2.ONE * _scale:
			_set_layer_transform(carriage, position_on_canvas, _scale)
		if not is_equal_approx(carriage.rotation, angle):
			carriage.rotation = angle
			carriage.queue_redraw()
		carriage.visible = visible_pose
		if key != _carriage_keys[i]:
			_carriage_keys[i] = key
			carriage.queue_redraw()
		var rect := carriage_bounds(at, angle).grow(4.0)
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

func _update_motion_processing() -> void:
	var moving := false
	for i in range(2):
		if not _motion_plans[i].is_empty() and _motion_entries[i].get("status", "") == "ACTIVE":
			moving = true
	set_process(is_visible_in_tree() and _motion_rate > 0 and _visual_extra < 1.0 and moving)

func _process(delta: float) -> void:
	if not is_processing() or _motion_rate <= 0 or not is_visible_in_tree():
		return
	# Bounded depiction of the next nominal whole-second work interval.
	# Freeze at its endpoint if a real publication has not arrived.
	_visual_extra = minf(1.0, _visual_extra + maxf(0.0, delta) * float(_motion_rate))
	_apply_carriages([_equipment(Model.Inventory.HANDLERS[0]), _equipment(Model.Inventory.HANDLERS[1])])
	_update_motion_processing()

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
	# Ties use continuous distance rather than restarting at every short
	# curve sample. Geometry is authored once in the retained structure.
	var marks := PackedVector2Array()
	var length := _path_length(points)
	var distance := 6.0
	while distance <= length - 6.0:
		var center := point_along(points, distance)
		var normal := (point_along(points, distance + 1.0) - point_along(points, distance - 1.0)).normalized().orthogonal()
		marks.append(center - normal * 3.0)
		marks.append(center + normal * 3.0)
		distance += 12.0
	if not marks.is_empty():
		layer.draw_multiline(marks, _color("border"), 1.0, true)

func _draw_structure(layer: Node2D) -> void:
	_paint_caption(layer, Vector2(12, 17), "WAREHOUSE", 20, "text_bright")
	_paint_caption(layer, Vector2(12, 32), "TEST / TRAVERSAL LOOP" if traversal_preview else "STORAGE / MATERIAL HANDLING", 11, "accent" if traversal_preview else "muted")
	layer.draw_line(Vector2(8, 39), Vector2(952, 39), _color("border"))
	for rect in [Rect2(572, 1, 150, 34), Rect2(730, 1, 108, 34), Rect2(846, 1, 102, 34)]:
		_paint_frame(layer, rect)
	_paint_caption(layer, Vector2(580, 13), "STOCK TELEMETRY", 10, "muted")
	_paint_caption(layer, Vector2(738, 13), "ACTIVE WORK", 10, "muted")
	_paint_caption(layer, Vector2(854, 13), "MAINTENANCE", 10, "muted")
	for path in _rail_paths:
		_rail(layer, path)
	for i in range(4):
		var rect: Rect2 = RACKS[i]
		var label := rack_label_rect(i)
		_paint_frame(layer, rect)
		layer.draw_texture_rect(RACK_ART, rack_art_rect(i), false, _color("border_bright"))
		var rule_y := label.end.y if i < 2 else label.position.y
		layer.draw_line(Vector2(rect.position.x + 8, rule_y), Vector2(rect.end.x - 8, rule_y), _color("border"), 1.0)
	for i in range(2):
		var rect: Rect2 = STATIONS[i]
		_paint_frame(layer, rect)
		_paint_center(layer, rect.position + Vector2(54, 17), "RECEIVING" if i == 0 else "DISPATCH", 13, "text_bright")
		for slot in range(10):
			layer.draw_rect(Rect2(rect.position + Vector2(25 + (slot % 2) * 30, 43 + floori(float(slot) / 2.0) * 15), Vector2(25, 12)), _color("border"), false, 1.0)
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
		layer.draw_line(rect.position + Vector2(164, 23), rect.position + Vector2(164, 66), _color("border"))
		layer.draw_rect(Rect2(rect.position + PANEL_PROGRESS.position, PANEL_PROGRESS.size), _color("border"), false, 1.0)
	_paint_frame(layer, INVENTORY_PANEL)
	_paint_caption(layer, INVENTORY_PANEL.position + Vector2(9, 16), "INVENTORY / STORED", 13, "text_bright")
	layer.draw_line(INVENTORY_PANEL.position + Vector2(8, 21), INVENTORY_PANEL.position + Vector2(268, 21), _color("border"))
	layer.draw_line(INVENTORY_PANEL.position + Vector2(8, 78), INVENTORY_PANEL.position + Vector2(268, 78), _color("border"))

func _draw_dock(layer: Node2D, index: int) -> void:
	layer.draw_texture_rect(DOCK_ENGAGED_ART if _dock_engaged[index] else DOCK_ART,
		dock_art_rect(index), false, _color("border_bright"))

func _draw_stock(layer: Node2D) -> void:
	for i in range(_stock_key.size()):
		var key: Array = _stock_key[i]
		if not key[0]:
			continue
		for slot in key[1]:
			var rect := slot_rect(i, slot)
			# Chamfered cassette face and fork-foot silhouette echo the
			# overview warehouse icon, without baking stock into the asset.
			var p := rect.position
			# Taller cassette face; feet end at the slot bottom, aligned
			# to the SVG bearing planes (27, 51, 75).
			var outline := PackedVector2Array([p + Vector2(2, 5), p + Vector2(5, 2),
				p + Vector2(24, 2), p + Vector2(27, 5), p + Vector2(27, 14.5),
				p + Vector2(2, 14.5), p + Vector2(2, 5)])
			layer.draw_colored_polygon(outline.slice(0, outline.size() - 1), _color("active_bg"))
			layer.draw_polyline(outline, _color("border_bright"), 1.0, true)
			layer.draw_line(p + Vector2(11, 8), p + Vector2(18, 8), _color("text"), 1.0)
			for foot in [5, 13, 21]:
				layer.draw_rect(Rect2(p + Vector2(foot, 14.5), Vector2(3, 3.5)), _color("border_bright"))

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
		var label := rack_label_rect(i)
		var baseline := label.position.y + 16.0
		_paint_caption(layer, Vector2(label.position.x + 9, baseline), Model.Inventory.CATEGORIES[i], 13, "text")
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
	for i in range(4):
		var rack := _rack(i)
		var at := INVENTORY_PANEL.position + Vector2(9, 33 + i * 14)
		var known := rack_stock_fraction(rack) >= 0.0
		all_known = all_known and known
		total_stored += int(rack.get("stored", 0)) if known else 0
		total_capacity += int(rack.get("capacity", 0))
		_paint_caption(layer, at, Model.Inventory.CATEGORIES[i], 11, "text")
		_paint_right(layer, Vector2(INVENTORY_PANEL.end.x - 9, at.y), inventory_quantity_text(rack), 12, "text_bright" if known else "muted")
	_paint_caption(layer, INVENTORY_PANEL.position + Vector2(9, 89), "TOTAL", 10, "muted")
	var total_text := ("%03d / %03d" % [total_stored, total_capacity]) if all_known else (UNKNOWN + (" / %03d" % total_capacity if total_capacity > 0 else ""))
	_paint_right(layer, INVENTORY_PANEL.position + Vector2(267, 89), total_text, 11, "text_bright" if all_known else "muted")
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
		var dock_status := str(dock.get("status", "UNAVAILABLE"))
		if dock_status == "UNAVAILABLE":
			dock_status = "UNAVAIL."
		_paint_right(layer, DOCK_RECTS[i].end - Vector2(4, 3), dock_status, 10, "muted")
		entry = _equipment(Model.Inventory.HANDLERS[i])
		p = PANELS[i].position
		var job: Dictionary = entry.get("job", {})
		var off := handler_off(entry)
		var handler_status := str(entry.get("status", "UNAVAILABLE"))
		_paint_right(layer, p + Vector2(309, 16), handler_status, 11, "alert_warning" if off else ("warning" if handler_status == "BLOCKED" else "muted"))
		var task: String = str(job.direction) + " / " + str(job.category) if not job.is_empty() else ("LAST KNOWN POS." if off and _carriage_keys[i][0] else ("POSITION UNKNOWN" if off else ("NO TASK" if entry.get("reporting", false) else "NO TELEMETRY")))
		if not _returns[i].is_empty():
			task = "RETURN / VISUAL"
		_paint_caption(layer, p + Vector2(9, 30), task, 11, "alert_warning" if off else "text")
		var cargo := UNKNOWN if not entry.get("reporting", false) else ("%02d / 20" % (int(job.units) if job.get("picked", false) else 0))
		_paint_caption(layer, p + Vector2(9, 44), "CARGO " + cargo, 11)
		if not job.is_empty():
			var total_duration := int(entry.get("task_duration", 5 + int(job.units)))
			var task_remaining := int(entry.get("task_remaining", int(entry.remaining) + (0 if job.picked else int(job.units))))
			var fraction := clampf(1.0 - float(task_remaining) / float(maxi(1, total_duration)), 0.0, 1.0)
			var progress := Rect2(p + PANEL_PROGRESS.position, PANEL_PROGRESS.size).grow(-1.0)
			layer.draw_rect(Rect2(progress.position, Vector2(progress.size.x * fraction, progress.size.y)), _color("accent"))
			_paint_caption(layer, p + Vector2(9, 57), ("BLOCKED" if entry.status == "BLOCKED" else str(entry.get("phase", "CARRYING" if job.picked else "POSITIONING"))) + " / %ds" % int(entry.get("phase_remaining", entry.remaining)), 10, "muted")
		elif off and not _carriage_keys[i][0]:
			# A red identifier in the panel when no last position is
			# available; never place an invented vehicle on the schematic.
			_paint_caption(layer, p + Vector2(9, 57), "OFF / NO POSITION", 10, "alert_warning")
		_paint_right(layer, p + Vector2(309, 30), "HND %.1f/%.1f kW" % [entry.get("delivered_kw", 0.0), entry.get("requested_kw", 0.0)], 11)
		_paint_right(layer, p + Vector2(309, 44), "DCK %.1f/%.1f kW" % [dock.get("delivered_kw", 0.0), dock.get("requested_kw", 0.0)], 11)
		_paint_right(layer, p + Vector2(309, 57), "POS. DETAIL LIMITED" if _position_limited[i] else "REPAIR / NO DATA", 10, "warning" if _position_limited[i] else "muted")
	var status := _feedback if not _feedback.is_empty() else ("SELECTED / " + selected_id if not selected_id.is_empty() else "")
	_paint_center(layer, Vector2(480, 332), status, 11, "warning" if _feedback_rejected else "accent")

func _draw_carriage(layer: Node2D, index: int) -> void:
	var key: Array = _carriage_keys[index]
	if key.is_empty() or not key[0]:
		return
	# Opaque chassis silhouette prevents rails showing through the art.
	var body := PackedVector2Array([Vector2(-17, -7), Vector2(17, -7), Vector2(19, -5),
		Vector2(19, 5), Vector2(17, 7), Vector2(-17, 7), Vector2(-19, 5), Vector2(-19, -5)])
	layer.draw_colored_polygon(body, _color("panel_alt"))
	var tint := "alert_warning" if key[2] == "OFF" else ("warning" if key[2] == "BLOCKED" else "border_bright")
	layer.draw_texture_rect(HANDLER_ART, CAR_RECT, false, _color(tint))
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
	_paint_center(layer, Vector2(0, 3), "%02d" % (index + 1), 8, "alert_warning" if key[2] == "OFF" else "text_bright")
	layer.draw_set_transform(Vector2.ZERO)

func _draw_selection(layer: Node2D) -> void:
	if selected_id.is_empty() or not _hits.has(selected_id):
		return
	var button: Button = hit_buttons[selected_id]
	if button.visible:
		layer.draw_rect(_hits[selected_id].grow(2), _color("accent"), false, 2.0)
