extends "res://ui/logistics_page.gd"
## Retained, pointer-first fleet supervision instrument. Reads only the
## detached, power-gated service projection; commands go through StationSession.
signal instrument_requested(destination: String)
signal recovery_requested(action: String, target: String, confirmed: bool)
var presentation_profiler: Callable
const WorkspaceGeometry = preload("res://ui/workspace_geometry_target.gd")
var workspace_geometry: WorkspaceGeometry
const PresentationResources = preload("res://ui/presentation_resources.gd")
const RenderProbe = preload("res://ui/render_probe.gd")
const StrokeBatch = preload("res://ui/stroke_batch.gd")
var batched_geometry := false
var regional_geometry := false
const REGION_IDS := ["header", "inspection", "repair", "information", "material"]
var _draw_regions: Array[Dictionary] = []
var _region_offsets: Array[Vector2i] = []
var _region_layout_key: Array = []
var _batch_commands: Array = []
var _batch_stats: Dictionary = {}
var render_omit := "none"
var shared_resources: PresentationResources
var _native_geometry := false
const Model = preload("res://simulation/logistics/logistics_system.gd")
const SERVICE := "logistics_service"
const SUBPAGES := {
	"logistics_diagnostics": "DIAGNOSTICS",
	"logistics_schedule": "INSPECTION SCHEDULE",
	"logistics_material": "MATERIAL PICKUP"
}
const HEADER_KEYS := ["logistics_diagnostics", "logistics_schedule", "logistics_material"]
const HEADER_CAPTIONS := ["DIAGNOSTICS", "SCHEDULE", "MAT. STATUS"]
# Same 960-wide, 38-high independently anchored strip as ELECTRICAL.
const HEADER_HEIGHT := 38.0
const HEADER_RECTS := [Rect2(244, 1, 270, 34), Rect2(522, 1, 210, 34), Rect2(740, 1, 210, 34)]
const CHARGE_SEGMENTS := 10
const GAUGE_PITCH := 8
const GAUGE_FILL_WIDTH := GAUGE_PITCH - 1
const GAUGE_SIZE := Vector2i(CHARGE_SEGMENTS * GAUGE_PITCH, 6)
const DIAGNOSTIC_NAMES := ["INSPECTION", "REPAIR", "MATERIAL"]
const DIAGNOSTIC_PLACEHOLDER := "NO DATA"
const BAY_RECTS := [Rect2(12, 48, 318, 382), Rect2(630, 48, 318, 382)]
const DETAIL_RECT := Rect2(342, 48, 276, 222)
const MATERIAL_RECT := Rect2(342, 280, 276, 150)
const DRONE_ART := [preload("res://assets/illustrations/logistics_inspection_drone.svg"), preload("res://assets/illustrations/logistics_repair_drone.svg")]
const MATERIAL_ART = preload("res://assets/illustrations/logistics_material_pickup.svg")
const COMMANDS := ["retrieve", "abandon", "cancel", "build"]
var _readings: Dictionary = {}
var selected_id := ""
var _confirm_id := ""
var _feedback := ""
var _feedback_rejected := false
var hit_buttons: Dictionary = {}
var _hit_rects: Dictionary = {}
var _hit_signature: Array = []
var _geometry_viewport: SubViewport
var _geometry_surface: Control
var _geometry_texture: TextureRect
var _text_surface: Control
var _geometry_commands: Array = []
var _text_commands: Array = []
var _next_geometry: Array = []
var _next_text: Array = []
var _collecting := false
var _rebuild_pending := false
var _geometry_resize_pending := false
var _size_request_pending := true
var _geometry_pixels := Vector2i.ZERO
var _gauge_fill_texture: ImageTexture


func _init(palette: String = "amber", destination: String = SERVICE, native_geometry: bool = false) -> void:
	super(palette, destination, false)
	_native_geometry = native_geometry and destination == SERVICE
	mouse_filter = Control.MOUSE_FILTER_STOP

func _ready() -> void:
	set_process(false)
	if instrument == SERVICE:
		regional_geometry = regional_geometry and _native_geometry and batched_geometry
		if shared_resources == null:
			shared_resources = PresentationResources.new()
		_create_render_cache()
		get_viewport().size_changed.connect(_viewport_size_changed)
		for index in range(HEADER_KEYS.size()):
			var destination: String = HEADER_KEYS[index]
			_add_hit(destination, HEADER_RECTS[index], _open.bind(destination), HEADER_CAPTIONS[index])
		for index in range(Model.BAY_IDS.size()):
			var bay_id: String = Model.BAY_IDS[index]
			var rect: Rect2 = BAY_RECTS[index]
			_add_hit(bay_id, Rect2(rect.position, Vector2(rect.size.x, 49)), _select.bind(bay_id), "BAY STATUS")
			for slot in range(Model.SLOT_COUNT):
				_add_hit(_slot_button(bay_id, slot), slot_rect(index, slot), _select_slot.bind(bay_id, slot), "SELECT SLOT")
			for command in range(COMMANDS.size()):
				var action: String = COMMANDS[command]
				_add_hit(_command_button(bay_id, action), command_rect(index, command), _command.bind(bay_id, action), action.to_upper())
		_add_hit(Model.MATERIAL_PICKUP, MATERIAL_RECT, _select.bind(Model.MATERIAL_PICKUP), "MATERIAL PICKUP / DOUBLE CLICK FOR DETAILS")
		hit_buttons[Model.MATERIAL_PICKUP].gui_input.connect(_material_input)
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

func _add_hit(key: String, rect: Rect2, callback: Callable, hint: String) -> void:
	var button := CommandButton.new()
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.tooltip_text = hint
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
	_resize_render_cache()
	if not regional_geometry:
		_invalidate_render()

func _visibility_changed() -> void:
	if not is_visible_in_tree():
		for button in hit_buttons.values():
			button.cancel_command_press()
		_confirm_id = ""
		_update_hits()
		if _owns_geometry():
			workspace_geometry.suspend(self)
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
	if not selected_id.is_empty() and selected_id not in Model.BAY_IDS and selected_id != Model.MATERIAL_PICKUP and _selected_row().is_empty():
		selected_id = ""
	if not _confirm_id.is_empty() and (_confirm_id != selected_id or "abandon" not in _selected_row().get("actions", [])):
		_confirm_id = ""
	_update_hits()
	_invalidate_render()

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
	if not is_visible_in_tree():
		return
	if selected_id != id:
		selected_id = id
		_confirm_id = ""
		_feedback = ""
		_update_hits()
		_invalidate_render()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_select("")
		accept_event()

func _material_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed and event.double_click and is_visible_in_tree():
		hit_buttons[Model.MATERIAL_PICKUP].cancel_command_press()
		hit_buttons[Model.MATERIAL_PICKUP].accept_event()
		_open("logistics_material")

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
	var signature: Array = [selected_id, _confirm_id, selected_bay, actions.duplicate()]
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
			button.disabled = key.is_empty()
		for action in COMMANDS:
			var button = hit_buttons.get(_command_button(bay_id, action))
			if button == null:
				continue
			var allowed: bool = bay_id == selected_bay and (action in actions if _confirm_id.is_empty() else action in ["abandon", "cancel"])
			button.set_command_binding([instrument, bay_id, action, selected_id, _confirm_id, allowed])
			button.disabled = not allowed
			button.visible = (bay_id == selected_bay and not _confirm_id.is_empty()) if action == "cancel" else (allowed if action == "build" else true)

func _command(bay_id: String, action: String) -> void:
	if not is_visible_in_tree() or _selected_bay() != bay_id:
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
	recovery_requested.emit(action, target, confirmed)

func command_feedback(result: Dictionary) -> void:
	_feedback = str(result.get("message", ""))
	_feedback_rejected = not bool(result.get("accepted", false))
	_invalidate_render()

# One on-demand geometry target, with lettering and native input rendered
# directly at the main viewport's resolution. Keep the existing composition
# as the single source of drawing commands (including the direct subpages).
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
	if _native_geometry:
		if regional_geometry:
			# Preserve global geometry-before-lettering order, not interleaved pairs.
			for id in range(REGION_IDS.size()):
				var target := Control.new()
				target.name = "ServiceGeometry_" + str(REGION_IDS[id])
				target.mouse_filter = Control.MOUSE_FILTER_IGNORE
				add_child(target)
				target.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				_draw_regions.append({"geometry": target, "source": [], "text": [], "plan": {}, "generation": 0, "displayed": -1, "text_generation": 0, "text_displayed": -1, "draws": 0, "text_draws": 0})
				target.draw.connect(_draw_native_region.bind(id))
			_geometry_surface = _draw_regions[0].geometry
		else:
			_geometry_surface = Control.new()
			_geometry_surface.name = "NativeServiceGeometry"
			_geometry_surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(_geometry_surface)
			_geometry_surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			_geometry_surface.draw.connect(_draw_native_geometry)
	else:
		if workspace_geometry == null:
			workspace_geometry = WorkspaceGeometry.new()
			add_child(workspace_geometry)
		workspace_geometry.acquire(self, _draw_cached_geometry, _draw_bridge_geometry)
		_geometry_viewport = workspace_geometry.viewport
		_geometry_surface = workspace_geometry.surface
		_geometry_texture = workspace_geometry.display
	if regional_geometry:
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
	else:
		_text_surface = Control.new()
		_text_surface.name = "DirectServiceText"
		_text_surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_text_surface)
		_text_surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_text_surface.draw.connect(_draw_cached_text)

func _viewport_size_changed() -> void:
	_resize_render_cache()
	if not regional_geometry:
		_invalidate_render()

func _owns_geometry() -> bool:
	return is_instance_valid(workspace_geometry) and workspace_geometry.owns(self)

func _has_layered_geometry() -> bool:
	return (_native_geometry and is_instance_valid(_geometry_surface)) or _owns_geometry()

func _exit_tree() -> void:
	_region_layout_key.clear()
	if _owns_geometry():
		workspace_geometry.release(self)

func _notification(what: int) -> void:
	if regional_geometry and is_inside_tree() and is_instance_valid(_text_surface):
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
		return
	if regional_geometry and is_visible_in_tree() and not _geometry_resize_pending and not _size_request_pending and _regions_coherent():
		var capture = presentation_profiler.call() if presentation_profiler.is_valid() else null
		if capture != null:
			capture.record_region_work("equivalent_layout_skips", 1, "service.regional")
		return
	_size_request_pending = true
	_invalidate_render()

func _apply_render_size() -> void:
	_size_request_pending = false
	if _native_geometry:
		_geometry_resize_pending = true
		if not regional_geometry:
			_text_surface.queue_redraw()
		return
	var screen_scale := get_screen_transform().get_scale().abs()
	var pixels := Vector2i(clampi(ceili(size.x * screen_scale.x), 2, 4096), clampi(ceili(size.y * screen_scale.y), 2, 4096))
	var logical := Vector2i(maxi(2, roundi(size.x)), maxi(2, roundi(size.y)))
	_geometry_pixels = pixels
	if workspace_geometry.apply_size(self, pixels, logical, size):
		_geometry_resize_pending = true
		_text_surface.queue_redraw()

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
	_draw_content()
	_collecting = false
	var geometry_changed := _geometry_resize_pending or _next_geometry != _geometry_commands
	var text_changed := _next_text != _text_commands
	if regional_geometry:
		var changed := _prepare_regions(capture)
		geometry_changed = changed.x > 0
		text_changed = changed.y > 0
	elif geometry_changed:
		if _native_geometry and batched_geometry and (_geometry_commands != _next_geometry or _batch_stats.is_empty()):
			if capture != null:
				capture.begin_scope("ui.service.batch.prepare")
			var prepared := StrokeBatch.prepare(_next_geometry, false)
			_batch_commands = prepared.commands
			_batch_stats = prepared.stats
			if capture != null:
				capture.end_scope()
		_geometry_commands = _next_geometry
		_geometry_resize_pending = false
		if _native_geometry:
			_geometry_surface.queue_redraw()
		else:
			workspace_geometry.request_render(self)
	if text_changed and not regional_geometry:
		_text_commands = _next_text
		_text_surface.queue_redraw()
	if capture != null:
		var layout := RenderProbe.layout(self, str(_geometry_pixels) if not _native_geometry else "not applicable",
			render_omit if _native_geometry else "none", _geometry_commands)
		if _native_geometry and batched_geometry:
			layout["stroke_batch"] = _batch_stats
			layout["geometry_replay_entries"] = _batch_commands.size()
		if regional_geometry:
			layout["regions"] = _region_report()
		capture.record_composition("service.regional" if regional_geometry else ("service.batched" if _native_geometry and batched_geometry else ("service.native" if _native_geometry else "service.cached")),
			_geometry_commands, _text_commands.size(), geometry_changed, text_changed, layout)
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
	for id in range(_draw_regions.size()):
		var region: Dictionary = _draw_regions[id]
		var start: Vector2i = _region_offsets[id]
		var end: Vector2i = _region_offsets[id + 1] if id + 1 < _region_offsets.size() else Vector2i(_next_geometry.size(), _next_text.size())
		var source := _next_geometry.slice(start.x, end.x)
		var lettering := _next_text.slice(start.y, end.y)
		var source_changed: bool = region.source != source or region.plan.is_empty()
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
		if layout_changed or region.text != lettering or region.text_displayed != region.text_generation:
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
	_geometry_commands = _next_geometry
	_text_commands = _next_text
	_geometry_resize_pending = false
	_region_layout_key = key
	if not geometry_touched.is_empty():
		_batch_commands = []
		_batch_stats = {}
		for region in _draw_regions:
			_batch_commands.append_array(region.plan.commands)
			for field in region.plan.stats:
				_batch_stats[field] = int(_batch_stats.get(field, 0)) + int(region.plan.stats[field])
	return Vector2i(geometry_touched.size(), text_touched.size())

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
	_replay_geometry(target, "regional", region)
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

func _draw_native_geometry() -> void:
	if _native_geometry and is_inside_tree() and is_visible_in_tree():
		_replay_geometry(_geometry_surface, "batched" if batched_geometry else "native")

func _draw_cached_geometry() -> void:
	if _owns_geometry():
		_replay_geometry(_geometry_surface, "cached")
		workspace_geometry.mark_drawn(self)

func _draw_bridge_geometry() -> void:
	if _owns_geometry():
		_replay_geometry(workspace_geometry.bridge, "bridge")

func _replay_geometry(target: Control, phase: String, region: Dictionary = {}) -> void:
	var capture = presentation_profiler.call() if presentation_profiler.is_valid() else null
	if capture != null:
		capture.begin_scope("ui.service.replay." + phase)
	var commands := RenderProbe.geometry_for(_geometry_commands, render_omit) if _native_geometry and render_omit != "none" else _geometry_commands
	if phase == "batched":
		commands = _batch_commands
	elif phase == "regional":
		commands = region.plan.get("commands", [])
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

func _draw_cached_text() -> void:
	if _native_geometry and render_omit == "overlay":
		return
	_replay_text(_text_surface, _text_commands, [Vector2.ZERO, Vector2.ONE])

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
	if regional_geometry and _collecting:
		_region_offsets.append(Vector2i(_next_geometry.size(), _next_text.size()))

func _draw_content() -> void:
	_mark_region()
	_draw_header()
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
		_draw_information()
		_mark_region()
		_draw_material(MATERIAL_RECT)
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
	_shape_line(Vector2(0, HEADER_HEIGHT - 1), Vector2(CANVAS.x + header_right_shift(size.x), HEADER_HEIGHT - 1), _color("border"))
	_render_transform(Vector2.ZERO)

# A single clickable register, analogous to ELECTRICAL's diagnostic header.
# No assessment or severity is fabricated until diagnostics are implemented.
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
		_shape_rect(Rect2(x + 5, 17, 13, 13), _color("muted"), false)
		_center(Vector2(x + 11.5, 28), "-", 11, "muted")
		_caption(Vector2(x + 23, 28), DIAGNOSTIC_PLACEHOLDER, 12, "muted")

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
	var rect: Rect2 = BAY_RECTS[index]
	var bay := _bay(bay_id)
	var available: bool = bay.get("available", false)
	_frame(rect, "accent" if selected_id == bay_id else "border")
	_caption(rect.position + Vector2(10, 17), "INSPECTION BAY" if index == 0 else "REPAIR BAY", 14, "text_bright")
	_caption(rect.position + Vector2(10, 35), bay_id + " / " + str(bay.get("condition", "NO TELEMETRY")), 11, "text" if available else "muted")
	_right(rect.position + Vector2(rect.size.x - 10, 13), "DEL / REQ", 10, "muted")
	_right(rect.position + Vector2(rect.size.x - 10, 34), _power_label(bay), 15, "text_bright" if available else "muted")
	_line(rect, rect.position.y + 45)
	_fit_text(rect.position + Vector2(10, 59), "ASSIGNED %02d/06  DOCKED %02d" % [bay.assigned, bay.docked] if available else "ASSIGNED —/06  DOCKED —", 209, 11, "muted")
	_right(rect.position + Vector2(rect.size.x - 10, 59), "BUILD QUEUE %d" % bay.production_count if available else "BUILD QUEUE —", 11, "muted")
	for slot in range(Model.SLOT_COUNT):
		_draw_slot(index, slot)
	_line(rect, rect.position.y + 318)
	var selected := _selected_bay() == bay_id
	_fit_text(rect.position + Vector2(10, 332), "SELECTED: " + selected_id if selected else "NO UNIT SELECTED", rect.size.x - 20, 11, "accent" if selected else "muted")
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
	_fit_text(rect.position + Vector2(59, 48), status, 85, 11, role)
	var info := ""
	if row.has("charge_remaining"):
		info = "FULL " + _duration(row.charge_remaining)
	elif row.has("repair_remaining"):
		info = "FIX " + _duration(row.repair_remaining)
	elif status == "QUEUED":
		info = "QUEUE %d" % row.queue_position
	elif row.has("remaining"):
		info = _duration(row.remaining)
	elif status == "READY":
		info = "DOCKED"
	elif status == "DISABLED":
		info = "RECOVERY"
	_fit_text(rect.position + Vector2(59, 64), info, 85, 11, "muted")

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
	_caption(Vector2(354, 68), "UNIT / TASK INFORMATION", 14, "text_bright")
	_line(DETAIL_RECT, DETAIL_RECT.position.y + 28)
	var row := _selected_row()
	if not row.is_empty():
		var status: String = row.state
		var role := _status_role(status)
		_fit_text(Vector2(354, 97), str(row.id) if not str(row.id).is_empty() else "FLEET SLOT %d" % (row.slot + 1), 152, 16, "text_bright")
		var presence := "EMPTY" if str(row.id).is_empty() else ("DOCKED" if row.docked else "AWAY")
		_right(Vector2(606, 97), "BAY: " + presence, 11, "text_bright" if row.docked else "muted")
		var task := status + (" / " + str(row.operation) if row.has("operation") else "")
		_fit_text(Vector2(354, 117), task, 252, 13, role)
		if status == "VACANT":
			_detail_field(137, "CONSTRUCTION", "AVAILABLE" if "build" in row.actions else "UNAVAILABLE")
			_detail_field(155, "BUILD DURATION", _duration(Model.PRODUCTION_SECONDS))
			if "build" in row.actions:
				_fit_text(Vector2(354, 191), "SELECT BUILD TO RESERVE SLOT", 252, 11, "muted")
		elif row.has("endurance"):
			_detail_field(137, "CHARGE", "%d%%" % roundi(float(row.endurance) * 100.0 / Model.ENDURANCE_SECONDS))
		if row.has("target"):
			_detail_field(155, "TARGET", str(row.target))
		elif row.has("performer"):
			_detail_field(155, "RECOVERY UNIT", str(row.performer))
		elif status == "DISABLED":
			_detail_field(155, "RETRIEVAL", "AVAILABLE" if "retrieve" in row.actions else "UNAVAILABLE")
		elif status == "QUEUED":
			_detail_field(155, "QUEUE POSITION", str(row.queue_position))
		elif status == "ROUTINE":
			_detail_field(155, "ASSIGNMENT", "ROUTINE ROTA")
		if row.has("work_remaining"):
			_detail_field(173, "WORK END IN", _duration(row.work_remaining))
		if row.has("remaining"):
			_detail_field(191, "BUILD REMAINING" if status in ["BUILDING", "QUEUED"] else "RETURN IN", _duration(row.remaining) if status != "QUEUED" else UNKNOWN)
		if row.has("charge_remaining"):
			_detail_field(209, "FULL CHARGE IN", _duration(row.charge_remaining))
		if row.has("repair_remaining"):
			_detail_field(227, "REPAIR IN", _duration(row.repair_remaining))
		elif status == "BAY_REPAIR":
			_detail_field(227, "REPAIR", "WAITING")
		if not _confirm_id.is_empty() and _confirm_id == selected_id:
			_fit_text(Vector2(354, 245), "ABANDON " + selected_id + "?", 252, 12, "alert_warning")
			_fit_text(Vector2(354, 260), "LOSS IRREVERSIBLE / BUILD REPLACEMENT", 252, 11, "alert_warning")
	elif selected_id in Model.BAY_IDS:
		var bay := _bay(selected_id)
		_caption(Vector2(354, 98), selected_id, 16, "text_bright")
		_detail_field(124, "CONDITION", str(bay.get("condition", "NO TELEMETRY")))
		_detail_field(146, "SUPPLY", _power_label(bay))
		_detail_field(168, "CHARGE/FIX SLOTS", str(bay.get("dock_limit", UNKNOWN)))
		_detail_field(190, "DOCKED / ASSIGNED", "%02d / %02d" % [bay.docked, bay.assigned] if bay.get("available", false) else UNKNOWN)
		_detail_field(212, "BUILD QUEUE", str(bay.get("production_count", UNKNOWN)))
	elif selected_id == Model.MATERIAL_PICKUP:
		_caption(Vector2(354, 98), Model.MATERIAL_PICKUP, 16, "text_bright")
		_detail_field(126, "SUPPLY", _power_label(_readings.get("material", {})))
		_detail_field(150, "TRANSFERS", "UNAVAILABLE")
		_caption(Vector2(354, 184), "DOUBLE CLICK FOR STATUS", 12, "muted")
	else:
		_caption(Vector2(354, 98), "SERVICE SUMMARY", 16, "text_bright")
		var schedule: Dictionary = _readings.get("schedule", {})
		_detail_field(126, "ROUTINE DRONES", "%s/06" % schedule.get("routine", UNKNOWN))
		_detail_field(150, "ROSTER", ("ACTIVE" if schedule.configured else "NO TARGETS") if schedule.get("available", false) else UNKNOWN)
		_detail_field(174, "TARGETS", str(schedule.get("targets", UNKNOWN)))
		_detail_field(198, "OVERDUE", str(schedule.get("overdue", UNKNOWN)))
		_fit_text(Vector2(354, 224), "SELECT A BAY OR UNIT", 252, 12, "muted")
	if not _feedback.is_empty() and _confirm_id.is_empty():
		_line(DETAIL_RECT, 239)
		_fit_text(Vector2(354, 257), _feedback, 252, 11, "alert_warning" if _feedback_rejected else "accent")

func _draw_material(rect: Rect2) -> void:
	var material: Dictionary = _readings.get("material", {})
	_frame(rect, "accent" if selected_id == Model.MATERIAL_PICKUP else "border")
	_caption(rect.position + Vector2(12, 19), "MATERIAL PICKUP", 14, "text_bright")
	_right(rect.position + Vector2(rect.size.x - 10, 19), Model.MATERIAL_PICKUP, 11, "muted")
	_line(rect, rect.position.y + 28)
	var status := "NO TELEMETRY"
	var role := "muted"
	if material.get("available", false):
		status = "OPERATIONAL" if material.operational else "FAULT"
		role = "text_bright" if material.operational else "alert_warning"
	_shape_texture(MATERIAL_ART, fitted_art(Rect2(rect.position + Vector2(12, 34), Vector2(rect.size.x - 24, rect.size.y - 78)), MATERIAL_ART.get_size()), false, _color(role))
	_caption(rect.position + Vector2(12, rect.size.y - 25), status, 12, role)
	_right(rect.position + Vector2(rect.size.x - 10, rect.size.y - 25), _power_label(material), 12)
	_line(rect, rect.end.y - 18)
	_caption(rect.position + Vector2(12, rect.size.y - 5), "TRANSFERS UNAVAILABLE", 11, "muted")

func _draw_placeholder() -> void:
	_frame(Rect2(12, 52, 936, 378))
	if instrument == "logistics_material":
		_draw_material(Rect2(32, 74, 390, 236))
		_caption(Vector2(446, 105), "// CONFIGURATION", 18, "text_bright")
		_caption(Vector2(446, 137), "MATERIAL HANDLING CONTROLS NOT IMPLEMENTED", 13, "muted")
	elif instrument == "logistics_schedule":
		_caption(Vector2(32, 94), "// DETAILED INSPECTION REGISTER", 18, "text_bright")
		_caption(Vector2(32, 128), "DETAILED SCHEDULE INSTRUMENT NOT IMPLEMENTED", 14, "muted")
	else:
		_caption(Vector2(32, 94), "// SERVICE CENTER DIAGNOSTICS", 18, "text_bright")
		_caption(Vector2(32, 128), "DIAGNOSTIC INSTRUMENT NOT IMPLEMENTED", 14, "muted")
	_caption(Vector2(32, 408), "BACK TO SERVICE CENTER", 13, "accent")
