extends "res://ui/logistics_page.gd"
## Retained, pointer-first fleet supervision instrument. Reads only the
## detached, power-gated service projection; commands go through StationSession.
signal instrument_requested(destination: String)
signal recovery_requested(action: String, target: String, confirmed: bool)
var presentation_profiler: Callable
const PresentationResources = preload("res://ui/presentation_resources.gd")
const RenderProbe = preload("res://ui/render_probe.gd")
const StrokeBatch = preload("res://ui/stroke_batch.gd")
const REGION_IDS := ["header", "inspection", "repair", "information", "material"]
var _draw_regions: Array[Dictionary] = []
var _region_offsets: Array[Vector2i] = []
var _region_layout_key: Array = []
var shared_resources: PresentationResources
const Model = preload("res://simulation/logistics/logistics_system.gd")
const MaintenanceOverlay = preload("res://ui/maintenance_overlay.gd")
var _maintenance: MaintenanceOverlay
const SERVICE := "logistics_service"
const SUBPAGES := {
	"logistics_diagnostics": "DIAGNOSTICS",
	"logistics_schedule": "INSPECTION SCHEDULE"
}
const HEADER_KEYS := ["logistics_diagnostics", "logistics_schedule"]
const HEADER_CAPTIONS := ["DIAGNOSTICS", "SCHEDULE"]
# Same 960-wide, 38-high independently anchored strip as ELECTRICAL.
const HEADER_HEIGHT := 38.0
const HEADER_RECTS := [Rect2(244, 1, 270, 34), Rect2(522, 1, 150, 34)]
const CHARGE_SEGMENTS := 10
const GAUGE_PITCH := 8
const GAUGE_FILL_WIDTH := GAUGE_PITCH - 1
const GAUGE_SIZE := Vector2i(CHARGE_SEGMENTS * GAUGE_PITCH, 6)
const DIAGNOSTIC_NAMES := ["INSPECTION", "REPAIR", "MATERIAL"]
const DIAGNOSTIC_PLACEHOLDER := "NO DATA"
const BAY_RECTS := [Rect2(12, 48, 318, 382), Rect2(630, 48, 318, 382)]
const DETAIL_RECT := Rect2(342, 48, 276, 222)
const MATERIAL_RECT := Rect2(342, 280, 276, 150)
const MATERIAL_WAREHOUSE_RECT := Rect2(430, 284, 100, 21)
const MATERIAL_ART_RECT := Rect2(446, 319, 68, 68)
const MATERIAL_CAPACITY := 20
const MATERIAL_CATEGORIES := ["ELECTRICAL", "ELECTRONIC", "MECHANICAL", "STRUCTURAL"]
const MATERIAL_SHORT := ["EL", "EC", "ME", "ST"]
const DRONE_ART := [preload("res://assets/illustrations/logistics_inspection_drone.svg"), preload("res://assets/illustrations/logistics_repair_drone.svg")]
const MATERIAL_ART = preload("res://assets/illustrations/logistics_material_pickup.svg")
const COMMANDS := ["retrieve", "abandon", "cancel", "build"]
var _readings: Dictionary = {}
var selected_id := ""
var _confirm_id := ""
var _feedback := ""
var _feedback_rejected := false
var _feedback_bay := ""
var hit_buttons: Dictionary = {}
var _hit_rects: Dictionary = {}
var _hit_signature: Array = []
var _geometry_surface: Control
var _text_surface: Control
var _geometry_commands: Array = []
var _text_commands: Array = []
var _next_geometry: Array = []
var _next_text: Array = []
var _collecting := false
# Fixed authored fragments inside the existing five ordered regions.
# Retain logical source, not a second renderer or a second displayed plan.
var _reuse_fragments := false
var _fragment_cache: Dictionary = {}
var _fragment_context: Array = []
var _fragment_composed := 0
var _fragment_reused := 0
var _rebuild_pending := false
var _geometry_resize_pending := false
var _size_request_pending := true
var _gauge_fill_texture: ImageTexture


func _init(palette: String = "amber", destination: String = SERVICE) -> void:
	super(palette, destination, false)
	mouse_filter = Control.MOUSE_FILTER_STOP

func _ready() -> void:
	set_process(false)
	if instrument == SERVICE:
		if shared_resources == null:
			shared_resources = PresentationResources.new()
		_create_render_cache()
		get_viewport().size_changed.connect(_viewport_size_changed)
		for index in range(HEADER_KEYS.size()):
			var destination: String = HEADER_KEYS[index]
			_add_hit(destination, HEADER_RECTS[index], _open.bind(destination))
		for index in range(Model.BAY_IDS.size()):
			var bay_id: String = Model.BAY_IDS[index]
			for slot in range(Model.SLOT_COUNT):
				_add_hit(_slot_button(bay_id, slot), slot_rect(index, slot), _select_slot.bind(bay_id, slot))
			for command in range(COMMANDS.size()):
				var action: String = COMMANDS[command]
				_add_hit(_command_button(bay_id, action), command_rect(index, command), _command.bind(bay_id, action))
		_add_hit("logistics_warehouse", MATERIAL_WAREHOUSE_RECT, _open_warehouse)
	visibility_changed.connect(_visibility_changed)
	resized.connect(_layout)
	_layout()
	_update_hits()
	_invalidate_render()

static func slot_rect(bay_index: int, slot: int) -> Rect2:
	return Rect2(BAY_RECTS[bay_index].position + Vector2(9 + (slot % 2) * 151, 66 + floori(float(slot) / 2.0) * 82), Vector2(148, 77))

static func command_rect(bay_index: int, index: int) -> Rect2:
	return Rect2(BAY_RECTS[bay_index].position + Vector2(9 + mini(index, 2) * 101, 342), Vector2(97, 30))

static func _slot_button(bay_id: String, slot: int) -> String:
	return Model.slot_target(bay_id, slot)

static func _command_button(bay_id: String, action: String) -> String:
	return bay_id + ":" + action

func _add_hit(key: String, rect: Rect2, callback: Callable) -> void:
	var button := CommandButton.new()
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if not shared_resources.service_hit_styles.has(palette_id):
		var outlines: Array[StyleBoxFlat] = []
		for width in [0, 2]:
			var outline := StyleBoxFlat.new()
			outline.draw_center = false
			outline.border_color = _color("accent")
			outline.set_border_width_all(width)
			outlines.append(outline)
		shared_resources.service_hit_styles[palette_id] = outlines
	for style in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		button.add_theme_stylebox_override(style, shared_resources.service_hit_styles[palette_id][0 if style in ["normal", "disabled"] else 1])
	button.set_command_binding([instrument, key])
	button.command_pressed.connect(callback)
	add_child(button)
	hit_buttons[key] = button
	_hit_rects[key] = rect

static func header_scale(width: float) -> float:
	return minf(1.0, width / CANVAS.x)

static func header_right_shift(width: float) -> float:
	return maxf(0.0, width - CANVAS.x)

static func header_rect(index: int, width: float) -> Rect2:
	var rect: Rect2 = HEADER_RECTS[index]
	rect.position.x += header_right_shift(width)
	return rect

func _layout() -> void:
	var factor := header_scale(size.x)
	var header_pixels := HEADER_HEIGHT * factor
	var body_height := CANVAS.y - HEADER_HEIGHT
	var available := maxf(0.0, size.y - header_pixels)
	_scale = maxf(0.001, minf(size.x / CANVAS.x, available / body_height))
	_offset = Vector2((size.x - CANVAS.x * _scale) * 0.5,
		header_pixels + (available - body_height * _scale) * 0.5 - HEADER_HEIGHT * _scale)
	for key in hit_buttons:
		var button: Button = hit_buttons[key]
		var header_index := HEADER_KEYS.find(key)
		if header_index >= 0:
			var rect := header_rect(header_index, size.x)
			button.position = rect.position * factor
			button.size = rect.size * factor
		else:
			var rect: Rect2 = _hit_rects[key]
			button.position = _offset + rect.position * _scale
			button.size = rect.size * _scale
	if is_instance_valid(_maintenance):
		_maintenance.configure_body_transform(_offset, _scale)
		if maintenance_active():
			_sync_maintenance_zones()
	_resize_render_cache()

func _visibility_changed() -> void:
	if not is_visible_in_tree():
		for button in hit_buttons.values():
			button.cancel_command_press()
		_confirm_id = ""
		_update_hits()
		if _has_layered_geometry():
			_geometry_resize_pending = true
			_region_layout_key.clear()
	else:
		_resize_render_cache()
		_invalidate_render()

func refresh(readings: Dictionary) -> void:
	if readings == _readings:
		return
	_readings = readings.duplicate(true)
	if not selected_id.is_empty() and _selected_row().is_empty():
		selected_id = ""
	if not _confirm_id.is_empty() and (_confirm_id != selected_id or "abandon" not in _selected_row().get("actions", [])):
		_confirm_id = ""
	_update_hits()
	if maintenance_active():
		_sync_maintenance_zones()
		_refresh_maintenance_details(_maintenance.selected_target)
	_invalidate_render()

func maintenance_active() -> bool:
	return is_instance_valid(_maintenance) and _maintenance.active

func set_maintenance_mode(enabled: bool) -> void:
	if instrument != SERVICE or enabled == maintenance_active():
		return
	for button in hit_buttons.values():
		button.cancel_command_press()
		button.mouse_filter = Control.MOUSE_FILTER_IGNORE if enabled else Control.MOUSE_FILTER_STOP
	selected_id = ""
	_confirm_id = ""
	_feedback = ""
	_feedback_bay = ""
	if enabled:
		if not is_instance_valid(_maintenance):
			_maintenance = MaintenanceOverlay.new()
			_maintenance.palette_id = palette_id
			add_child(_maintenance)
			_maintenance.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			_maintenance.configure_geometry(CANVAS, HEADER_HEIGHT)
			_maintenance.selection_changed.connect(_refresh_maintenance_details)
			_maintenance.destination_requested.connect(func(destination: String, _target: String) -> void: _open(destination))
		_maintenance.configure_body_transform(_offset, _scale)
		_maintenance.set_active(true)
		_sync_maintenance_zones()
	else:
		_maintenance.set_active(false)
	_hit_signature.clear()
	_update_hits()
	_invalidate_render()

func _sync_maintenance_zones() -> void:
	var zones: Array[Dictionary] = []
	# First match wins. Identified roster cards take priority over their
	# containing bay; vacant and reserved slots resolve to the parent.
	for index in range(Model.BAY_IDS.size()):
		var bay_id: String = Model.BAY_IDS[index]
		for slot in range(Model.SLOT_COUNT):
			var row := _row(bay_id, slot)
			var id: String = row.get("id", "")
			if not id.is_empty():
				zones.append({"key": id, "target": id, "rect": slot_rect(index, slot)})
		zones.append({"key": bay_id, "target": bay_id, "rect": BAY_RECTS[index]})
	zones.append({"key": Model.MATERIAL_PICKUP, "target": Model.MATERIAL_PICKUP, "rect": MATERIAL_ART_RECT})
	for index in range(HEADER_KEYS.size()):
		var destination: String = HEADER_KEYS[index]
		zones.append({"key": destination, "target": "", "destination": destination, "header_space": true, "navigation_only": true, "rect": header_rect(index, size.x)})
	_maintenance.set_zones(zones)

func close_maintenance_popup() -> bool:
	return maintenance_active() and _maintenance.close_popup()

func open_maintenance_target(target: String) -> bool:
	return maintenance_active() and _maintenance.open_target(target)

func _refresh_maintenance_details(target: String) -> void:
	if not maintenance_active() or target.is_empty():
		return
	var rows: Array = []
	var name := target
	if target in Model.BAY_IDS:
		var bay := _bay(target)
		name = "INSPECTION DRONE BAY" if target == Model.INSPECTION_BAY else "REPAIR DRONE BAY"
		rows = [["STATUS", str(bay.get("condition", "NO TELEMETRY"))], ["DEL / DEMAND", _power_label(bay)],
			["ASSIGNED", str(bay.get("assigned", UNKNOWN))], ["DOCKED", str(bay.get("docked", UNKNOWN))],
			["CHARGE / FIX SLOTS", str(bay.get("dock_limit", UNKNOWN))], ["BUILD QUEUE", str(bay.get("production_count", UNKNOWN))]]
	elif target == Model.MATERIAL_PICKUP:
		var material: Dictionary = _readings.get("material", {})
		name = "MATERIAL TRANSFER ASSEMBLY"
		var status := "NO TELEMETRY"
		if material.get("available", false):
			status = "OPERATIONAL" if material.operational else "FAULT"
		var lanes: Dictionary = material.get("lanes", {})
		rows = [["STATUS", status], ["DEL / DEMAND", _power_label(material)],
			["INBOUND", _lane_caption(lanes.get("inbound", {}))], ["RETURN", _lane_caption(lanes.get("return", {}))]]
	else:
		for bay_id in Model.BAY_IDS:
			for slot in range(Model.SLOT_COUNT):
				var row := _row(bay_id, slot)
				if row.get("id", "") != target:
					continue
				name = "INSPECTION DRONE" if bay_id == Model.INSPECTION_BAY else "REPAIR DRONE"
				var display := drone_card_reading(row, bay_id)
				var endurance := "%d%%" % roundi(float(row.endurance) / Model.ENDURANCE_SECONDS * 100.0) if row.has("endurance") else UNKNOWN
				rows = [["STATUS", display.activity], ["PRESENCE", "DOCKED" if row.docked else "AWAY"],
					["ENDURANCE", endurance], ["BAY", bay_id], ["DESTINATION", display.destination if not display.destination.is_empty() else UNKNOWN],
					["TIMER", display.timer if not display.timer.is_empty() else UNKNOWN]]
				break
	if rows.is_empty():
		_maintenance.set_details({})
		return
	_maintenance.set_details({"id": target, "name": name, "rows": rows})

func _bay(bay_id: String) -> Dictionary:
	return _readings.get("bays", {}).get(bay_id, {})

func _row(bay_id: String, slot: int) -> Dictionary:
	var slots: Array = _bay(bay_id).get("slots", [])
	return slots[slot] if slot >= 0 and slot < slots.size() else {}

func _row_key(bay_id: String, slot: int) -> String:
	var row := _row(bay_id, slot)
	if row.is_empty():
		return ""
	return _slot_button(bay_id, slot) if str(row.id).is_empty() else str(row.id)

func _selected_bay() -> String:
	for bay_id in Model.BAY_IDS:
		for slot in range(Model.SLOT_COUNT):
			if not selected_id.is_empty() and _row_key(bay_id, slot) == selected_id:
				return bay_id
	return ""

func _selected_row() -> Dictionary:
	for bay_id in Model.BAY_IDS:
		for slot in range(Model.SLOT_COUNT):
			if not selected_id.is_empty() and _row_key(bay_id, slot) == selected_id:
				return _row(bay_id, slot)
	return {}

func _select_slot(bay_id: String, slot: int) -> void:
	_select(_row_key(bay_id, slot))

func _select(id: String) -> void:
	if maintenance_active() or not is_visible_in_tree():
		return
	if selected_id != id:
		selected_id = id
		_confirm_id = ""
		_feedback = ""
		_feedback_bay = ""
		_update_hits()
		_invalidate_render()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_select("")
		accept_event()

func _open_warehouse() -> void:
	if instrument == SERVICE and is_visible_in_tree() and not maintenance_active():
		facility_requested.emit("logistics_warehouse")

func _open(destination: String) -> void:
	if instrument == SERVICE and is_visible_in_tree() and SUBPAGES.has(destination):
		instrument_requested.emit(destination)

func cancel_confirmation() -> bool:
	if _confirm_id.is_empty():
		return false
	_confirm_id = ""
	_update_hits()
	_invalidate_render()
	return true

func _update_hits() -> void:
	if instrument != SERVICE:
		return
	var selected_bay := _selected_bay()
	var actions: Array = _selected_row().get("actions", [])
	# Charge and countdown updates do not alter native held-command bindings.
	var signature: Array = [selected_id, _confirm_id, selected_bay, actions.duplicate(), maintenance_active()]
	for bay_id in Model.BAY_IDS:
		for slot in range(Model.SLOT_COUNT):
			signature.append(_row_key(bay_id, slot))
	if signature == _hit_signature:
		return
	_hit_signature = signature
	for bay_id in Model.BAY_IDS:
		for slot in range(Model.SLOT_COUNT):
			var key := _row_key(bay_id, slot)
			var button = hit_buttons.get(_slot_button(bay_id, slot))
			if button == null:
				continue
			button.set_command_binding([instrument, bay_id, slot, key])
			button.disabled = maintenance_active() or key.is_empty()
		for action in COMMANDS:
			var button = hit_buttons.get(_command_button(bay_id, action))
			if button == null:
				continue
			var allowed: bool = not maintenance_active() and bay_id == selected_bay and (action in actions if _confirm_id.is_empty() else action in ["abandon", "cancel"])
			button.set_command_binding([instrument, bay_id, action, selected_id, _confirm_id, allowed])
			button.disabled = not allowed
			button.visible = (bay_id == selected_bay and not _confirm_id.is_empty()) if action == "cancel" else (allowed if action == "build" else true)

func _command(bay_id: String, action: String) -> void:
	if maintenance_active() or not is_visible_in_tree() or _selected_bay() != bay_id:
		return
	if action == "cancel":
		cancel_confirmation()
		return
	if action not in _selected_row().get("actions", []):
		return
	if not _confirm_id.is_empty() and action != "abandon":
		return
	if action == "abandon" and _confirm_id != selected_id:
		_confirm_id = selected_id
		_update_hits()
		_invalidate_render()
		return
	var target := selected_id
	var confirmed := action == "abandon" and _confirm_id == target
	_confirm_id = ""
	_update_hits()
	_feedback_bay = bay_id
	recovery_requested.emit(action, target, confirmed)

func command_feedback(result: Dictionary) -> void:
	_feedback = str(result.get("message", ""))
	_feedback_rejected = not bool(result.get("accepted", false))
	_invalidate_render()

# Ordered native geometry and overlay regions at the main viewport resolution.
# Keep the existing composition as the single source of authored commands.
func _create_render_cache() -> void:
	# White segmented mask shared by every gauge. Completed segments draw
	# as one cropped texture; a final fractional segment is one rectangle.
	# Palette-independent and immutable across visits.
	if shared_resources.service_gauge_mask == null:
		var mask := Image.create_empty(GAUGE_SIZE.x, GAUGE_SIZE.y, false, Image.FORMAT_RGBA8)
		mask.fill(Color.TRANSPARENT)
		for i in range(CHARGE_SEGMENTS):
			mask.fill_rect(Rect2i(i * GAUGE_PITCH, 0, GAUGE_FILL_WIDTH, GAUGE_SIZE.y), Color.WHITE)
		shared_resources.service_gauge_mask = ImageTexture.create_from_image(mask)
	_gauge_fill_texture = shared_resources.service_gauge_mask
	# All structural surfaces precede all direct overlays.
	for id in range(REGION_IDS.size()):
		var target := Control.new()
		target.name = "ServiceGeometry_" + str(REGION_IDS[id])
		target.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(target)
		target.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_draw_regions.append({"geometry": target, "source": [], "text": [], "plan": {}, "generation": 0, "displayed": -1, "text_generation": 0, "text_displayed": -1, "draws": 0, "text_draws": 0})
		target.draw.connect(_draw_native_region.bind(id))
	_geometry_surface = _draw_regions[0].geometry
	for id in range(REGION_IDS.size()):
		var target := Control.new()
		target.name = "ServiceOverlay_" + str(REGION_IDS[id])
		target.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(target)
		target.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_draw_regions[id]["overlay"] = target
		target.draw.connect(_draw_region_text.bind(id))
	_text_surface = _draw_regions[0].overlay
	set_notify_transform(true)

func _viewport_size_changed() -> void:
	_resize_render_cache()

func _has_layered_geometry() -> bool:
	return is_instance_valid(_geometry_surface)

func _exit_tree() -> void:
	_region_layout_key.clear()

func _notification(what: int) -> void:
	if is_inside_tree() and is_instance_valid(_text_surface):
		if what == NOTIFICATION_POST_ENTER_TREE:
			_region_layout_key.clear()
			_resize_render_cache()
		elif what == NOTIFICATION_TRANSFORM_CHANGED:
			_resize_render_cache()

func _effective_region_layout() -> Array:
	if not is_inside_tree() or _draw_regions.is_empty() or not is_instance_valid(_text_surface):
		return []
	var key: Array = [size, _offset, _scale, get_viewport().get_final_transform(), get_global_transform_with_canvas()]
	for region in _draw_regions:
		for layer in ["geometry", "overlay"]:
			var target: Control = region[layer]
			key.append([target.size, target.get_global_transform_with_canvas()])
	return key

func _regions_coherent() -> bool:
	if _region_layout_key.is_empty() or _effective_region_layout() != _region_layout_key:
		return false
	for region in _draw_regions:
		if region.plan.is_empty() or region.generation != region.displayed or region.text_generation != region.text_displayed:
			return false
	return true

func _resize_render_cache() -> void:
	if not _has_layered_geometry():
		# Directly drawn Service subpages still need their new fitted layout.
		queue_redraw()
		return
	if is_visible_in_tree() and not _geometry_resize_pending and not _size_request_pending and _regions_coherent():
		var capture = presentation_profiler.call() if presentation_profiler.is_valid() else null
		if capture != null:
			capture.record_region_work("equivalent_layout_skips", 1, "service.regional")
		return
	_size_request_pending = true
	_invalidate_render()

func _apply_render_size() -> void:
	_size_request_pending = false
	_geometry_resize_pending = true

func _invalidate_render() -> void:
	if not _has_layered_geometry():
		queue_redraw()
	elif is_inside_tree() and is_visible_in_tree() and not _rebuild_pending:
		_rebuild_pending = true
		_rebuild_render_cache.call_deferred()

func _rebuild_render_cache() -> void:
	_rebuild_pending = false
	if not is_inside_tree() or not is_visible_in_tree() or not _has_layered_geometry() or size.x <= 0.0 or size.y <= 0.0:
		return
	var capture = presentation_profiler.call() if presentation_profiler.is_valid() else null
	if capture != null:
		capture.begin_scope("ui.service.geometry.first" if _geometry_commands.is_empty() else "ui.service.geometry.refresh")
	if _size_request_pending:
		_apply_render_size()
	_next_geometry = []
	_next_text = []
	_region_offsets.clear()
	_collecting = true
	_reuse_fragments = true
	var context := [palette_id, _font]
	if _fragment_context != context:
		_fragment_cache.clear()
		_fragment_context = context
	_fragment_composed = 0
	_fragment_reused = 0
	_draw_content()
	_reuse_fragments = false
	_collecting = false
	var changed := _prepare_regions(capture)
	if capture != null:
		capture.record_region_work("fragment_compositions", _fragment_composed, "service.regional")
		capture.record_region_work("fragment_reuses", _fragment_reused, "service.regional")
		var stats := _aggregate_region_stats()
		var layout := RenderProbe.layout(self)
		layout["stroke_batch"] = stats
		layout["geometry_replay_entries"] = int(stats.get("emitted_entries", 0))
		layout["regions"] = _region_report()
		capture.record_composition("service.regional", _geometry_commands, _text_commands.size(), changed.x > 0, changed.y > 0, layout)
		capture.end_scope()

# Both source streams remain exact ordered references. Each body region
# after the first bay inherits the canonical body transform; replay installs
# that transform at the start without inserting commands into the source.
func _region_transform(id: int) -> Array:
	return [Vector2.ZERO, Vector2.ONE] if id < 2 else [_offset, Vector2.ONE * _scale]

func _prepare_regions(capture) -> Vector2i:
	var key := _effective_region_layout()
	var layout_changed := _geometry_resize_pending or key != _region_layout_key
	var geometry_touched: Array[int] = []
	var text_touched: Array[int] = []
	var geometry_source_changed := false
	var text_source_changed := false
	for id in range(_draw_regions.size()):
		var region: Dictionary = _draw_regions[id]
		var start: Vector2i = _region_offsets[id]
		var end: Vector2i = _region_offsets[id + 1] if id + 1 < _region_offsets.size() else Vector2i(_next_geometry.size(), _next_text.size())
		var source := _next_geometry.slice(start.x, end.x)
		var lettering := _next_text.slice(start.y, end.y)
		var local_geometry_changed: bool = region.source != source
		var local_text_changed: bool = region.text != lettering
		geometry_source_changed = geometry_source_changed or local_geometry_changed
		text_source_changed = text_source_changed or local_text_changed
		var source_changed: bool = local_geometry_changed or region.plan.is_empty()
		if source_changed:
			if capture != null:
				capture.begin_scope("ui.service.regional.prepare")
			region.plan = StrokeBatch.prepare(source, false)
			region.source = source
			if capture != null:
				capture.end_scope()
				capture.record_region_work("preparations", 1, "service.regional")
				capture.record_region_work("source_entries_prepared", source.size(), "service.regional")
		if source_changed or layout_changed or region.displayed != region.generation:
			region.generation = int(region.generation) + 1
			geometry_touched.append(id)
		if layout_changed or local_text_changed or region.text_displayed != region.text_generation:
			region.text = lettering
			region.text_generation = int(region.text_generation) + 1
			text_touched.append(id)
		region.transform = _region_transform(id)
	for id in geometry_touched:
		var target: Control = _draw_regions[id].geometry
		target.queue_redraw()
	for id in text_touched:
		var target: Control = _draw_regions[id].overlay
		target.queue_redraw()
	if capture != null:
		for id in range(_draw_regions.size()):
			if id not in geometry_touched and not geometry_touched.is_empty():
				capture.record_region_work("avoided_geometry_entries", _draw_regions[id].plan.commands.size(), "service.regional")
			if id not in text_touched and not text_touched.is_empty():
				capture.record_region_work("avoided_overlay_entries", _draw_regions[id].text.size(), "service.regional")
	if geometry_source_changed:
		_geometry_commands = _next_geometry
	if text_source_changed:
		_text_commands = _next_text
	_geometry_resize_pending = false
	_region_layout_key = key
	return Vector2i(geometry_touched.size(), text_touched.size())

# Aggregate only on demand for the live profiler or reference tests.
func _aggregate_region_stats() -> Dictionary:
	var stats: Dictionary = {}
	for region in _draw_regions:
		for field in region.plan.get("stats", {}):
			stats[field] = int(stats.get(field, 0)) + int(region.plan.stats[field])
	return stats

func _region_report() -> Array:
	var result: Array = []
	for id in range(_draw_regions.size()):
		var region: Dictionary = _draw_regions[id]
		result.append({"id": REGION_IDS[id], "source_entries": region.source.size(), "overlay_entries": region.text.size(), "plan_stats": region.plan.get("stats", {}), "draws": region.draws, "overlay_draws": region.text_draws})
	return result

func _draw_native_region(id: int) -> void:
	if not is_inside_tree() or not is_visible_in_tree():
		return
	var region: Dictionary = _draw_regions[id]
	var target: Control = region.geometry
	_replay_geometry(target, region)
	region.displayed = region.generation if not region.plan.is_empty() else -1
	region.draws = int(region.draws) + 1
	var capture = presentation_profiler.call() if presentation_profiler.is_valid() else null
	if capture != null:
		capture.record_region_work("geometry_draws", 1, "service.regional")
		capture.record_region_work("geometry_entries_submitted", region.plan.get("commands", []).size(), "service.regional")
		capture.record_region_work("draw_" + str(REGION_IDS[id]), 1, "service.regional")

func _draw_region_text(id: int) -> void:
	if not is_inside_tree() or not is_visible_in_tree():
		return
	var region: Dictionary = _draw_regions[id]
	var target: Control = region.overlay
	_replay_text(target, region.text, region.get("transform", [Vector2.ZERO, Vector2.ONE]))
	region.text_displayed = region.text_generation if not region.plan.is_empty() else -1
	region.text_draws = int(region.text_draws) + 1
	var capture = presentation_profiler.call() if presentation_profiler.is_valid() else null
	if capture != null:
		capture.record_region_work("overlay_draws", 1, "service.regional")
		capture.record_region_work("overlay_entries_submitted", region.text.size(), "service.regional")
		capture.record_region_work("overlay_" + str(REGION_IDS[id]), 1, "service.regional")

func _replay_geometry(target: Control, region: Dictionary) -> void:
	var capture = presentation_profiler.call() if presentation_profiler.is_valid() else null
	if capture != null:
		capture.begin_scope("ui.service.replay.regional")
	var commands: Array = region.plan.get("commands", [])
	var transform: Array = region.get("transform", [Vector2.ZERO, Vector2.ONE])
	target.draw_set_transform(transform[0], 0.0, transform[1])
	for command in commands:
		match command[0]:
			"multiline":
				target.draw_multiline(command[1], command[2], command[3], command[4])
			"transform":
				target.draw_set_transform(command[1], 0.0, command[2])
			"rect":
				target.draw_rect(command[1], command[2], command[3], command[4])
			"line":
				target.draw_line(command[1], command[2], command[3])
			"texture":
				target.draw_texture_rect(command[1], command[2], command[3], command[4])
	target.draw_set_transform(Vector2.ZERO)
	if capture != null:
		capture.end_scope()

# Direct live lettering and compact gauge fills share an overlay. Neither
# invalidates structural geometry. Region replay starts at inherited transform.
func _replay_text(target: Control, commands: Array, transform: Array) -> void:
	var capture = presentation_profiler.call() if presentation_profiler.is_valid() else null
	if capture != null:
		capture.begin_scope("ui.service.text.draw")
	target.draw_set_transform(transform[0], 0.0, transform[1])
	for command in commands:
		match command[0]:
			"transform":
				target.draw_set_transform(command[1], 0.0, command[2])
			"text":
				target.draw_string(_font, command[1], command[2], HORIZONTAL_ALIGNMENT_LEFT, -1, command[3], command[4])
			"gauge":
				_draw_live_gauge(target, command[1], command[2], command[3])
	target.draw_set_transform(Vector2.ZERO)
	if capture != null:
		capture.end_scope()

# Exact existing segment semantics, including proportional partial fill.
# Full segments are combined into a single textured primitive.
static func gauge_parts(fraction: float) -> Vector2:
	var scaled := clampf(fraction, 0.0, 1.0) * CHARGE_SEGMENTS
	var whole := floori(scaled)
	return Vector2(whole, scaled - whole)

func _draw_live_gauge(target: CanvasItem, rect: Rect2, fraction: float, color: Color) -> void:
	var parts := gauge_parts(fraction)
	var pitch := rect.size.x / CHARGE_SEGMENTS
	if parts.x > 0.0:
		var source_width := parts.x * GAUGE_PITCH
		var destination := Rect2(rect.position, Vector2(parts.x * pitch, rect.size.y))
		target.draw_texture_rect_region(_gauge_fill_texture, destination, Rect2(0, 0, source_width, GAUGE_SIZE.y), color)
	if parts.y > 0.0:
		var partial := Rect2(rect.position + Vector2(parts.x * pitch, 0), Vector2((pitch - 1.0) * parts.y, rect.size.y))
		target.draw_rect(partial, color)

func _render_transform(offset: Vector2, _rotation: float = 0.0, factor: Vector2 = Vector2.ONE) -> void:
	if _collecting:
		_next_geometry.append(["transform", offset, factor])
		_next_text.append(["transform", offset, factor])
	else:
		draw_set_transform(offset, 0.0, factor)

func _shape_rect(rect: Rect2, color: Color, filled: bool = true, width: float = -1.0) -> void:
	if _collecting:
		_next_geometry.append(["rect", rect, color, filled, width])
	else:
		draw_rect(rect, color, filled, width)

func _shape_line(from: Vector2, to: Vector2, color: Color) -> void:
	if _collecting:
		_next_geometry.append(["line", from, to, color])
	else:
		draw_line(from, to, color)

func _shape_texture(texture: Texture2D, rect: Rect2, tile: bool, tint: Color) -> void:
	if _collecting:
		_next_geometry.append(["texture", texture, rect, tile, tint])
	else:
		draw_texture_rect(texture, rect, tile, tint)

func _caption(at: Vector2, value: String, pixels: int = 14, role: String = "text") -> void:
	if _collecting:
		_next_text.append(["text", at, value, pixels, _color(role)])
	else:
		super._caption(at, value, pixels, role)

func _frame(rect: Rect2, role: String = "border") -> void:
	_shape_rect(rect, _color("panel"))
	_shape_rect(rect, _color(role), false, 1.0)

func _draw() -> void:
	if instrument != SERVICE:
		_draw_content()

func _mark_region() -> void:
	if _collecting:
		_region_offsets.append(Vector2i(_next_geometry.size(), _next_text.size()))

# Append the same authored commands in the same order. Only production
# collection uses the cache; cold collection and direct fallback do not.
func _compose_fragment(id: String, key: Array, author: Callable) -> void:
	if not _reuse_fragments:
		author.call()
		return
	var prior: Dictionary = _fragment_cache.get(id, {})
	if not prior.is_empty() and prior.key == key:
		_next_geometry.append_array(prior.geometry)
		_next_text.append_array(prior.text)
		_fragment_reused += 1
		return
	var start := Vector2i(_next_geometry.size(), _next_text.size())
	author.call()
	_fragment_cache[id] = {"key": key.duplicate(true), "geometry": _next_geometry.slice(start.x), "text": _next_text.slice(start.y)}
	_fragment_composed += 1

func _header_fragment_key() -> Array:
	return [size.x, not _readings.is_empty(), _service_power(),
		diagnostic_status(_bay(Model.INSPECTION_BAY)), diagnostic_status(_bay(Model.REPAIR_BAY)),
		diagnostic_status(_readings.get("material", {}), true)]

func _draw_content() -> void:
	_mark_region()
	_compose_fragment("header", _header_fragment_key(), _draw_header)
	_mark_region()
	_render_transform(_offset, 0.0, Vector2.ONE * _scale)
	if instrument != SERVICE:
		_draw_placeholder()
	else:
		for index in range(Model.BAY_IDS.size()):
			if index > 0:
				_mark_region()
			_draw_bay(index)
		_mark_region()
		_compose_fragment("information", [_readings.get("operations", {})], _draw_information)
		_mark_region()
		_compose_fragment("material", [_readings.get("material", {}), maintenance_active()], _draw_material.bind(MATERIAL_RECT))
	_render_transform(Vector2.ZERO)

func _draw_header() -> void:
	var factor := header_scale(size.x)
	if factor <= 0.0:
		return
	_render_transform(Vector2.ZERO, 0.0, Vector2.ONE * factor)
	_caption(Vector2(0, 17), "SERVICE CENTER" if instrument == SERVICE else str(SUBPAGES.get(instrument, "")), 20, "text_bright")
	_caption(Vector2(0, 32), "FLEET SUPERVISION" if instrument == SERVICE else "LOGISTICS / SERVICE CENTER", 11, "muted")
	if instrument == SERVICE:
		_draw_diagnostic_annunciator()
		for i in range(1, HEADER_KEYS.size()):
			_draw_key(header_rect(i, size.x), HEADER_CAPTIONS[i], true)
		_draw_power_header()
	_shape_line(Vector2(0, HEADER_HEIGHT - 1), Vector2(CANVAS.x + header_right_shift(size.x), HEADER_HEIGHT - 1), _color("border"))
	_render_transform(Vector2.ZERO)

# The annunciator reports operational availability only; the detailed
# diagnostic instrument remains unimplemented.
func _service_power() -> Vector2:
	var totals := Vector2.ZERO
	for entry in [_bay(Model.INSPECTION_BAY), _bay(Model.REPAIR_BAY), _readings.get("material", {})]:
		totals.x += float(entry.get("delivered_kw", 0.0))
		totals.y += float(entry.get("requested_kw", 0.0))
	return totals

func _draw_power_header() -> void:
	var power := _service_power()
	var limited := power.x + Model.SUPPLY_EPS < power.y
	var known := not _readings.is_empty()
	var labels := ["DEL / DEMAND", "UNSERVED"]
	var values := ["%.1f / %.1f kW" % [power.x, power.y], "%.1f kW" % maxf(0.0, power.y - power.x)]
	for i in range(2):
		var rect := overview_summary_rect(i + 1, size.x)
		_shape_line(Vector2(rect.position.x, 3), Vector2(rect.position.x, 34), _color("border"))
		_right(Vector2(rect.end.x, 12), labels[i], 10, "muted")
		_right(Vector2(rect.end.x, 30), values[i] if known else UNKNOWN, 15, "warning" if limited else ("accent" if i == 0 else "muted"))

static func diagnostic_status(entry: Dictionary, material: bool = false) -> String:
	if entry.is_empty():
		return DIAGNOSTIC_PLACEHOLDER
	if float(entry.get("delivered_kw", 0.0)) + Model.SUPPLY_EPS < float(entry.get("requested_kw", 0.0)):
		return "LOW PWR"
	if not entry.get("available", false):
		return DIAGNOSTIC_PLACEHOLDER
	if material:
		return "ONLINE" if entry.get("operational", false) else "FAULT"
	return "MINIMUM" if entry.get("condition") == Model.MINIMUM else "ONLINE"

# A single clickable register, analogous to ELECTRICAL's diagnostic header.
static func diagnostic_cell_rect(index: int) -> Rect2:
	var rect: Rect2 = HEADER_RECTS[0]
	var cell_width := rect.size.x / DIAGNOSTIC_NAMES.size()
	return Rect2(rect.position + Vector2(index * cell_width, 0), Vector2(cell_width, rect.size.y))

func _draw_diagnostic_annunciator() -> void:
	var rect := header_rect(0, size.x)
	_shape_rect(rect, _color("border"), false)
	for index in range(DIAGNOSTIC_NAMES.size()):
		var cell := diagnostic_cell_rect(index)
		cell.position.x += header_right_shift(size.x)
		var x := cell.position.x
		if index > 0:
			_shape_line(Vector2(x, rect.position.y), Vector2(x, rect.end.y), _color("border"))
		_caption(Vector2(x + 5, 13), DIAGNOSTIC_NAMES[index], 10, "muted")
		var entry: Dictionary = _bay(Model.BAY_IDS[index]) if index < 2 else _readings.get("material", {})
		var status := diagnostic_status(entry, index == 2)
		var role := "accent" if status == "ONLINE" else ("alert_warning" if status == "FAULT" else ("alert_caution" if status in ["LOW PWR", "MINIMUM"] else "muted"))
		_shape_rect(Rect2(x + 5, 17, 13, 13), _color(role), false)
		_center(Vector2(x + 11.5, 28), "+" if status == "ONLINE" else ("-" if status == DIAGNOSTIC_PLACEHOLDER else "!"), 11, role)
		_fit_text(Vector2(x + 23, 28), status, cell.size.x - 26, 11, role)

func _draw_key(rect: Rect2, caption: String, enabled: bool) -> void:
	_shape_rect(rect, _color("panel" if enabled else "background"))
	_shape_rect(rect, _color("border"), false, 1.0)
	_center(Vector2(rect.get_center().x, rect.get_center().y + 4), caption, 12, "text_bright" if enabled else "muted")

func _line(rect: Rect2, y: float) -> void:
	_shape_line(Vector2(rect.position.x + 8, y), Vector2(rect.end.x - 8, y), _color("border"))

func _fit_text(at: Vector2, value: String, width: float, pixels: int = 12, role: String = "text") -> void:
	if _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x > width:
		while not value.is_empty() and _font.get_string_size(value + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x > width:
			value = value.substr(0, value.length() - 1)
		value += "…"
	_caption(at, value, pixels, role)

static func _duration(seconds: int) -> String:
	return "%02d:%02d" % [floori(float(seconds) / 60.0), seconds % 60]

func _status_role(status: String) -> String:
	if status in ["DISABLED", "NO TELEMETRY"]:
		return "alert_warning" if status == "DISABLED" else "muted"
	if status in ["CHARGING", "WAIT CHARGE", "BAY_REPAIR", "BUILDING", "QUEUED", "RETRIEVING"]:
		return "alert_caution"
	return "text_bright"

func _power_label(record: Dictionary) -> String:
	if record.is_empty():
		return UNKNOWN
	return "%.1f/%.1f kW" % [record.get("delivered_kw", 0.0), record.get("requested_kw", 0.0)]

func _draw_bay(index: int) -> void:
	var bay_id: String = Model.BAY_IDS[index]
	var bay := _bay(bay_id)
	_compose_fragment(bay_id + ":header", [bay.get("available", false), bay.get("condition", "NO TELEMETRY"),
		_power_label(bay), bay.get("assigned"), bay.get("docked"), bay.get("production_count")], _draw_bay_header.bind(index))
	for slot in range(Model.SLOT_COUNT):
		var row := _row(bay_id, slot)
		var key := _row_key(bay_id, slot)
		# Use the complete detached card reading: exact endurance fractions,
		# itinerary, state, actions and unknown fields cannot alias.
		_compose_fragment(bay_id + ":slot:" + str(slot), [row, not key.is_empty() and selected_id == key], _draw_slot.bind(index, slot))
	_compose_fragment(bay_id + ":footer", _bay_footer_key(bay_id), _draw_bay_footer.bind(index))

func _bay_footer_key(bay_id: String) -> Array:
	var selected := _selected_bay() == bay_id
	var row := _selected_row() if selected else {}
	var result := [selected, selected_id if selected else "", row.get("id"), row.get("slot"), row.get("docked"),
		_confirm_id if selected else "", _feedback if _feedback_bay == bay_id else "", _feedback_rejected if _feedback_bay == bay_id else false]
	for action in COMMANDS:
		var button = hit_buttons.get(_command_button(bay_id, action))
		result.append([] if button == null else [button.visible, button.disabled])
	return result

func _draw_bay_header(index: int) -> void:
	var bay_id: String = Model.BAY_IDS[index]
	var rect: Rect2 = BAY_RECTS[index]
	var bay := _bay(bay_id)
	var available: bool = bay.get("available", false)
	_frame(rect)
	_caption(rect.position + Vector2(10, 17), "INSPECTION BAY" if index == 0 else "REPAIR BAY", 14, "text_bright")
	_caption(rect.position + Vector2(10, 35), bay_id + " / " + str(bay.get("condition", "NO TELEMETRY")), 11, "text" if available else "muted")
	_right(rect.position + Vector2(rect.size.x - 10, 13), "DEL / REQ", 10, "muted")
	_right(rect.position + Vector2(rect.size.x - 10, 34), _power_label(bay), 15, "text_bright" if available else "muted")
	_line(rect, rect.position.y + 45)
	_fit_text(rect.position + Vector2(10, 59), "ASSIGNED %02d/06  DOCKED %02d" % [bay.assigned, bay.docked] if available else "ASSIGNED —/06  DOCKED —", 209, 11, "muted")
	_right(rect.position + Vector2(rect.size.x - 10, 59), "BUILD QUEUE %d" % bay.production_count if available else "BUILD QUEUE —", 11, "muted")
func _draw_bay_footer(index: int) -> void:
	var bay_id: String = Model.BAY_IDS[index]
	var rect: Rect2 = BAY_RECTS[index]
	_line(rect, rect.position.y + 318)
	var selected := _selected_bay() == bay_id
	var row := _selected_row() if selected else {}
	var selection := ("SLOT %02d" % (int(row.slot) + 1) if str(row.get("id", "")).is_empty() else selected_id) if selected else "NO UNIT SELECTED"
	_fit_text(rect.position + Vector2(10, 329), "SELECTED: " + selection if selected else selection, 196, 11, "accent" if selected else "muted")
	if selected:
		var presence := "EMPTY" if str(row.id).is_empty() else ("DOCKED" if row.docked else "AWAY")
		_right(rect.position + Vector2(rect.size.x - 10, 329), "BAY: " + presence, 10, "muted")
	if selected and not _confirm_id.is_empty():
		_fit_text(rect.position + Vector2(10, 340), "ABANDON " + selected_id + "? LOSS IRREVERSIBLE", rect.size.x - 20, 10, "alert_warning")
	elif _feedback_bay == bay_id and not _feedback.is_empty():
		_fit_text(rect.position + Vector2(10, 340), _feedback, rect.size.x - 20, 10, "alert_warning" if _feedback_rejected else "accent")
	for command in range(COMMANDS.size()):
		var action: String = COMMANDS[command]
		var button = hit_buttons.get(_command_button(bay_id, action))
		if action == "build" and (button == null or not button.visible):
			continue
		if action == "cancel" and (button == null or not button.visible):
			if not hit_buttons[_command_button(bay_id, "build")].visible:
				_shape_rect(command_rect(index, command), _color("border"), false)
			continue
		var caption: String = "CONFIRM" if action == "abandon" and not _confirm_id.is_empty() and selected else action.to_upper()
		_draw_key(command_rect(index, command), caption, button != null and not button.disabled)

func _draw_slot(index: int, slot: int) -> void:
	var bay_id: String = Model.BAY_IDS[index]
	var row := _row(bay_id, slot)
	var rect := slot_rect(index, slot)
	var key := _row_key(bay_id, slot)
	var selected := not key.is_empty() and selected_id == key
	_shape_rect(rect, _color("background"))
	_shape_rect(rect, _color("accent" if selected else "border"), false, 2.0 if selected else 1.0)
	if row.is_empty():
		_caption(rect.position + Vector2(8, 18), "SLOT %02d" % (slot + 1), 12, "muted")
		_center(rect.get_center() + Vector2(0, 7), "NO TELEMETRY", 12, "muted")
		return
	var status: String = row.state
	if status == "VACANT":
		_caption(rect.position + Vector2(8, 18), "SLOT %02d" % (slot + 1), 12, "muted")
		_center(rect.get_center() + Vector2(0, 3), "VACANT", 14, "text_bright")
		_center(rect.get_center() + Vector2(0, 20), "BUILD AVAILABLE" if "build" in row.actions else "BUILD UNAVAILABLE", 10, "muted")
		return
	var role := _status_role(status)
	var id: String = row.id if not str(row.id).is_empty() else "SLOT %02d" % (slot + 1)
	_fit_text(rect.position + Vector2(8, 17), id, 91, 13, "text_bright")
	if row.has("endurance"):
		_right(rect.position + Vector2(140, 17), "%d%%" % roundi(float(row.endurance) / Model.ENDURANCE_SECONDS * 100.0), 12, role)
	else:
		_right(rect.position + Vector2(140, 17), UNKNOWN, 12, "muted")
	var texture: Texture2D = DRONE_ART[index]
	# The retained silhouette belongs to the assigned slot, not a live image
	# of equipment physically present. Away and reserved slots are muted;
	# the task text retains its independent status/alert role.
	_shape_texture(texture, fitted_art(Rect2(rect.position + Vector2(6, 25), Vector2(48, 43)), texture.get_size()), false, _color(role if row.docked else "muted"))
	var bar := Rect2(rect.position + Vector2(59, 26), Vector2(GAUGE_SIZE))
	if row.has("endurance"):
		_draw_segment_bar(bar, float(row.endurance) / Model.ENDURANCE_SECONDS, role)
	elif status in ["BUILDING", "QUEUED"]:
		var progress := 1.0 - float(row.remaining) / Model.PRODUCTION_SECONDS if status == "BUILDING" else 0.0
		_draw_segment_bar(bar, progress, role)
	else:
		_draw_unavailable_gauge(bar)
	var display := drone_card_reading(row, bay_id)
	# Three independent lines. Use a smaller font only for long activity
	# labels rather than truncating an operational distinction.
	var activity: String = display.activity
	var pixels := 11
	while pixels > 9 and _font.get_string_size(activity, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x > 85:
		pixels -= 1
	_fit_text(rect.position + Vector2(59, 45), activity, 85, pixels, role)
	_fit_text(rect.position + Vector2(59, 58), display.destination, 85, 10, "muted")
	_fit_text(rect.position + Vector2(59, 71), display.timer, 85, 11, "text_bright")

# Presentation vocabulary only: preserve the owner's machine identifiers,
# command eligibility and mission/custody semantics.
static func drone_card_reading(row: Dictionary, bay_id: String) -> Dictionary:
	var state: String = row.get("state", "")
	var phase: String = row.get("phase", state)
	var activity: String = {
		"WAIT CHARGE": "AWAIT CHARGE", "TURNAROUND": "AWAIT CHARGE",
		"BAY_REPAIR": "REPAIRING" if row.has("repair_remaining") else "AWAIT REPAIR",
		"ROUTINE": "PATROL", "RETURN CARGO": "AWAIT UNLOAD",
		"RETRIEVAL": "RECOVERING", "RETRIEVING": "UNDER RECOVERY",
		"DISPATCH": "EN ROUTE", "INSPECT": "INSPECTING", "REPAIR": "REPAIRING",
		"TO RACK": "EN ROUTE", "TO DEPOT": "EN ROUTE", "TO HOPPER": "EN ROUTE",
		"EXTRACTION": "EXTRACTING", "HANDOFF": "DELIVERING",
		"INSTALL WAIT": "AWAIT INSTALL", "ROUTE PENDING": "UNCONFIRMED",
		"PICKUP": "COLLECTING", "SCRAP PICKUP": "COLLECTING",
		"HOPPER WORK": "UNLOADING", "STOCK RETURN": "UNLOADING",
		"QUEUED": "BUILD QUEUED"
	}.get(phase, phase)
	var destination := ""
	var timer := ""
	if row.has("phase"):
		match phase:
			"TO RACK":
				destination = "RACK"
			"TO DEPOT":
				destination = "DEPOT"
			"EXTRACTION", "STOCK RETURN":
				destination = "DEPOT" if row.get("supply_source") == Model.SOURCE_DEPOT else "RACK"
			"TO HOPPER", "HOPPER WORK":
				destination = "HOPPER"
			"RETURNING":
				destination = bay_id
			_:
				destination = str(row.get("target", ""))
		if row.has("phase_remaining"):
			timer = _duration(int(row.phase_remaining))
	elif state == "RETRIEVAL" or state == "RETRIEVING":
		destination = str(row.get("target", row.get("performer", "")))
		if row.has("remaining"):
			timer = _duration(int(row.remaining))
	elif state == "BAY_REPAIR":
		# Charging and repair can proceed in parallel. Keep the primary
		# repair timer and show charging separately when observed.
		if row.has("charge_remaining"):
			destination = "CHG " + _duration(int(row.charge_remaining))
		else:
			destination = "DOCKED"
		if row.has("repair_remaining"):
			timer = "FIX " + _duration(int(row.repair_remaining))
	elif state == "ROUTINE":
		destination = "RETURN IN"
		if row.has("remaining"):
			timer = _duration(int(row.remaining))
	elif state == "RETURN CARGO":
		destination = Model.MATERIAL_PICKUP
	elif state == "CHARGING":
		destination = "FULL IN"
		if row.has("charge_remaining"):
			timer = _duration(int(row.charge_remaining))
	elif state == "BUILDING":
		destination = "COMPLETE IN"
		if row.has("remaining"):
			timer = _duration(int(row.remaining))
	elif state == "QUEUED":
		destination = "QUEUE %d" % int(row.queue_position)
	elif state in ["READY", "WAIT CHARGE", "TURNAROUND"]:
		destination = "DOCKED"
	elif state == "DISABLED":
		destination = "RECOVERY"
	return {"activity": activity, "destination": destination, "timer": timer}

# Same outlined, proportional segment language as ELECTRICAL's storage bars,
# with fewer segments for the small drone cards.
# Unknown is not a measured zero. A static hatched outline needs no live fill.
func _draw_unavailable_gauge(rect: Rect2) -> void:
	_shape_rect(rect, _color("muted"), false)
	for x in range(0, GAUGE_SIZE.x - GAUGE_SIZE.y, GAUGE_PITCH):
		var start := rect.position + Vector2(x, rect.size.y)
		_shape_line(start, start + Vector2(rect.size.y, -rect.size.y), _color("muted"))

func _draw_segment_bar(rect: Rect2, fraction: float, role: String) -> void:
	var segment := rect.size.x / CHARGE_SEGMENTS
	for i in range(CHARGE_SEGMENTS):
		var pos := rect.position + Vector2(i * segment, 0)
		_shape_rect(Rect2(pos, Vector2(segment - 1.0, rect.size.y)), _color("border"), false)
		# Direct fallback preserves the same geometry when no cache exists.
		if not _collecting:
			var part := clampf(fraction * CHARGE_SEGMENTS - i, 0.0, 1.0)
			if part > 0.0:
				_shape_rect(Rect2(pos, Vector2((segment - 1.0) * part, rect.size.y)), _color(role))
	if _collecting:
		_next_text.append(["gauge", rect, fraction, _color(role)])

func _detail_field(y: int, key: String, value: String, role: String = "text_bright") -> void:
	_fit_text(Vector2(354, y), key, 115, 11, "muted")
	var width := minf(136, _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x)
	_fit_text(Vector2(606 - width, y), value, 136, 12, role)

func _draw_information() -> void:
	_frame(DETAIL_RECT)
	_caption(Vector2(354, 68), "SERVICE OPERATIONS", 14, "text_bright")
	_line(DETAIL_RECT, DETAIL_RECT.position.y + 28)
	var ops: Dictionary = _readings.get("operations", {})
	var labels := ["ROUTINE", "OVERDUE", "QUEUED", "ACTIVE FIELD"]
	var keys := ["routine", "overdue", "queued", "active"]
	for i in range(keys.size()):
		var tile := Rect2(354 + (i % 2) * 128, 83 + floori(float(i) / 2.0) * 44, 124, 40)
		_shape_rect(tile, _color("border"), false)
		_center(tile.position + Vector2(62, 13), labels[i], 10, "muted")
		var value: String = "%02d" % int(ops[keys[i]]) if ops.has(keys[i]) else UNKNOWN
		var role := "muted" if not ops.has(keys[i]) else ("alert_caution" if i == 1 and int(ops[keys[i]]) > 0 else "text_bright")
		_center(tile.position + Vector2(62, 33), value, 19, role)
	_line(DETAIL_RECT, 174)
	_caption(Vector2(354, 190), "SYSTEM STATUS", 11, "text_bright")
	_detail_field(205, "ROSTER TARGETS", str(ops.get("targets", UNKNOWN)))
	_detail_field(220, "BAY REPORTING", ("%d / 2" % int(ops.reporting_bays)) if ops.has("reporting_bays") else UNKNOWN)
	_detail_field(235, "LOCAL INSTALL", str(ops.get("local_install", UNKNOWN)))
	_detail_field(250, "EMERGENCY ROUTES", str(ops.get("emergency", UNKNOWN)))
	_detail_field(265, "SCRAP ROUTES", str(ops.get("scrap", UNKNOWN)))

# Use the actual observed container load, not an allocated repair job.
static func _lane_caption(lane: Dictionary) -> String:
	if lane.is_empty():
		return "NO DATA"
	var phase: String = lane.phase
	return {
		"IDLE": "IDLE", "WAIT STOCK": "AWAIT WAREHOUSE", "DISPATCH PREPARATION": "WAREHOUSE PREP",
		"IN TRANSIT": "IN TRANSIT", "WAIT RECEIPT": "RECEIVING", "STAGED": "AWAIT PICKUP",
		"AWAIT RETURN": "AWAIT RETURN", "RETURN PREPARATION": "PREPARING", "RETURN TRANSIT": "IN TRANSIT",
		"RETURN RECEIPT": "AWAIT WAREHOUSE"
	}.get(phase, phase)

func _draw_material_lane(rect: Rect2, lane: Dictionary, inbound: bool) -> void:
	var center := rect.get_center().x
	_center(Vector2(center, rect.position.y + 10), "INBOUND" if inbound else "RETURN", 10, "muted")
	var available := not lane.is_empty()
	var units: int = lane.get("units", 0)
	_center(Vector2(center, rect.position.y + 28), "%02d/%02d" % [units, MATERIAL_CAPACITY] if available else "—/20", 16, "text_bright" if available else "muted")
	var gauge := Rect2(rect.position + Vector2(2, 33), Vector2(rect.size.x - 4, 7))
	_shape_rect(gauge, _color("border"), false)
	if available:
		var offset := 0.0
		var counts: Dictionary = lane.counts
		for i in range(MATERIAL_CATEGORIES.size()):
			var amount := int(counts.get(MATERIAL_CATEGORIES[i], 0))
			if amount <= 0:
				continue
			var width := (gauge.size.x - 2.0) * float(amount) / MATERIAL_CAPACITY
			_shape_rect(Rect2(gauge.position + Vector2(1 + offset, 1), Vector2(maxf(0.0, width - 0.5), gauge.size.y - 2)), _color(["text_bright", "accent", "muted", "border_bright"][i]))
			offset += width
	else:
		_shape_line(gauge.position + Vector2(1, gauge.size.y - 1), gauge.position + Vector2(gauge.size.x - 1, 1), _color("muted"))
	if not available:
		_center(Vector2(center, rect.position.y + 54), "UNAVAILABLE", 9, "muted")
		return
	if inbound:
		var category: String = lane.category
		var index := MATERIAL_CATEGORIES.find(category)
		var label: String = MATERIAL_SHORT[index] if index >= 0 else "—"
		_center(Vector2(center, rect.position.y + 53), "%s PLAN %02d" % [label, lane.planned] if units == 0 and int(lane.planned) > 0 else label, 10, "muted")
		_center(Vector2(center, rect.position.y + 65), "AT MAT %02d" % int(lane.staged), 10, "muted")
	else:
		# Compact fixed category cells retain the complete mixed composition.
		_center(Vector2(center, rect.position.y + 53), "EL%02d EC%02d" % [lane.counts.get("ELECTRICAL", 0), lane.counts.get("ELECTRONIC", 0)], 9, "muted")
		_center(Vector2(center, rect.position.y + 65), "ME%02d ST%02d" % [lane.counts.get("MECHANICAL", 0), lane.counts.get("STRUCTURAL", 0)], 9, "muted")

func _draw_lane_process(rect: Rect2, lane: Dictionary, inbound: bool, y: float) -> void:
	var label := ("IN / " if inbound else "OUT / ") + _lane_caption(lane)
	_fit_text(Vector2(rect.position.x + 12, y), label, rect.size.x - 75, 11, "text" if not lane.is_empty() else "muted")
	if lane.has("remaining"):
		_right(Vector2(rect.end.x - 12, y), "%ds" % int(lane.remaining), 11, "text_bright")

func _draw_material(rect: Rect2) -> void:
	var material: Dictionary = _readings.get("material", {})
	_frame(rect)
	_caption(rect.position + Vector2(12, 19), Model.MATERIAL_PICKUP, 14, "text_bright")
	_draw_key(MATERIAL_WAREHOUSE_RECT, "WAREHOUSE", not maintenance_active())
	var status := "NO TELEMETRY"
	var role := "muted"
	if material.get("available", false):
		status = "OPERATIONAL" if material.operational else "FAULT"
		role = "text_bright" if material.operational else "alert_warning"
	_caption(rect.position + Vector2(12, 32), status, 10, role)
	_right(rect.position + Vector2(rect.size.x - 12, 32), _power_label(material), 10)
	_line(rect, rect.position.y + 36)
	var lanes: Dictionary = material.get("lanes", {})
	var inbound: Dictionary = lanes.get("inbound", {})
	var returning: Dictionary = lanes.get("return", {})
	_draw_material_lane(Rect2(rect.position + Vector2(12, 39), Vector2(82, 68)), inbound, true)
	_shape_texture(MATERIAL_ART, fitted_art(MATERIAL_ART_RECT, MATERIAL_ART.get_size()), false, _color(role))
	_draw_material_lane(Rect2(rect.position + Vector2(182, 39), Vector2(82, 68)), returning, false)
	_line(rect, rect.position.y + 110)
	_draw_lane_process(rect, inbound, true, rect.position.y + 125)
	_draw_lane_process(rect, returning, false, rect.position.y + 141)

func _draw_placeholder() -> void:
	_frame(Rect2(12, 52, 936, 378))
	if instrument == "logistics_schedule":
		_caption(Vector2(32, 94), "// DETAILED INSPECTION REGISTER", 18, "text_bright")
		_caption(Vector2(32, 128), "DETAILED SCHEDULE INSTRUMENT NOT IMPLEMENTED", 14, "muted")
	else:
		_caption(Vector2(32, 94), "// SERVICE CENTER DIAGNOSTICS", 18, "text_bright")
		_caption(Vector2(32, 128), "DIAGNOSTIC INSTRUMENT NOT IMPLEMENTED", 14, "muted")
	_caption(Vector2(32, 408), "BACK TO SERVICE CENTER", 13, "accent")
