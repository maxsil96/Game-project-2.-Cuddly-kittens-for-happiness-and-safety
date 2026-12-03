extends Control
## Single-line instrument with direct operator command requests. All electrical values and switch states come
## from one detached model snapshot. Coordinates are graphical, not simulation.
signal command_requested(action: String, target: String)
signal maintenance_service_requested(kind: String, target: String)
# Injected by the active instrument controller. No query without selection.
var maintenance_service_provider: Callable
# Resolve the current opt-in capture at the actual deferred boundary.
var presentation_profiler: Callable
const WorkspaceGeometry = preload("res://ui/workspace_geometry_target.gd")
var workspace_geometry: WorkspaceGeometry
const PresentationResources = preload("res://ui/presentation_resources.gd")
const RenderProbe = preload("res://ui/render_probe.gd")
const StrokeBatch = preload("res://ui/stroke_batch.gd")
const PreparedStroke = preload("res://ui/prepared_stroke.gd")
const GaugeBatch = preload("res://ui/gauge_batch.gd")
const RetainedMeshSurface = preload("res://ui/retained_mesh_surface.gd")
var gauge_geometry := false
var shape_factor := "none"
# Session-local SHAPES invalidation comparator. No new drawing surfaces.
var narrow_invalidation := false
var section_invalidation := false
var prepared_reuse := false
var retained_mesh_resources := false
# Opt-in regional PREP/EQUAL comparator; existing paths remain controls.
var regional_geometry := false
const REGION_IDS := ["supply", "distribution", "storage", "registers"]
const REGION_STARTS := ["rails", "auxiliary", "banks", "register"]
var _draw_regions: Array[Dictionary] = []
var _section_offsets: Dictionary = {}
var _region_layout_key: Array = []
var _region_text_generation := 0
var _region_text_displayed := -1
var _previous_runs: Array = []
# Fixed authored sections, owned exclusively by this instrument instance.
var _sections: Dictionary = {}
var _section_collected: Array[String] = []
var _section_reused: Array[String] = []
var _section_style: Array = []
var _measure_section_changes := false
var _section_changes: Dictionary = {}
var _pending_capture_reasons: Array[String] = []
var _full_dirty := true
var _header_dirty := false
var _footer_dirty := false
var _footer_start := -1
var _background_indices: Array = []
var _next_background_indices: Array = []
var _gauge_spans: Array = []
var _next_gauge_spans: Array = []
var _gauge_scale := Vector2.ZERO
var _gauge_stats: Dictionary = {}
var mesh_geometry := false
var mixed_geometry := false
var batched_geometry := false
var _batch_commands: Array = []
var _batch_stats: Dictionary = {}
var render_omit := "none"
var shared_resources: PresentationResources
const Palettes = preload("res://ui/palettes.gd")
const Diagnostics = preload("res://simulation/electrical/electrical_diagnostics.gd")
const MaintenanceOverlay = preload("res://ui/maintenance_overlay.gd")
const MaintenanceObservations = preload("res://simulation/electrical/maintenance_observations.gd")
const CANVAS := Vector2(960, 450)
const EPS := 0.000001
const HEADER_SIZE := Vector2(960, 38)
const POWER_START := 522.0
const DIAGNOSTIC_GAP := 8.0
const DIAGNOSTIC_RECT := Rect2(POWER_START - DIAGNOSTIC_GAP - 270.0, 1, 270, 34)
const DIAGNOSTIC_NAMES := ["SERVICE", "CONDITION", "RESILIENCE"]
const BUS_Y := 166.0
const A_END := 445.0
const B_START := 515.0
const B_END := 932.0
const SOLAR_X := 480.0
var palette_id := "amber"
var _readings: Dictionary = {}
var _diag_axes: Array = []
var _diag_states: Array = []
var _static_key: Array = []
var _motion_key: Array = []
var _font: Font
var _accent: Color
var _ink: Color
var _dim: Color
var _frame: Color
var _warn: Color
var _bg: Color
var _effects: FlowEffects
var _tie_fault_effect: TieFaultEffect
var _cache_static := true
var _native_geometry := false
var _static_target: Control
var _static_viewport: SubViewport
var _static_surface: Control
var _static_texture: TextureRect
var _static_pixels := Vector2i.ZERO
var _text_canvas: Control
var _collecting_static := false
var _static_rebuild_pending := false
var _geometry_resize_pending := true
var _size_request_pending := true
var _geometry_commands: Array = []
var _text_commands: Array = []
var _next_geometry: Array = []
var _next_text: Array = []
var _header_key: Array = []
var _interaction_canvas: Control
var _maintenance: MaintenanceOverlay
var _maintenance_region_key: Array = []
var _region_cache: Array[Dictionary] = []
var _regions_dirty := true
var _region_key: Array = []
var selected_id := ""
var _hover_target := ""
var _pressed: Dictionary = {}
var _blank_pressed := false
var _double_inspect := false
var _command_result := ""
var _command_accepted := true

func _init(id: String = "amber", cache_static: bool = true, native_geometry: bool = false) -> void:
	palette_id = id
	_cache_static = cache_static
	_native_geometry = cache_static and native_geometry
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true

func _ready() -> void:
	resized.connect(_resize_schematic)
	if gauge_geometry:
		set_notify_transform(true)
	mouse_exited.connect(_clear_hover)
	if _cache_static:
		_create_static_cache()
		get_viewport().size_changed.connect(_resize_static_cache)
		visibility_changed.connect(_cache_visibility_changed)
	else:
		_static_target = self
	_interaction_canvas = Control.new()
	_interaction_canvas.name = "InteractionHighlights"
	_interaction_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_interaction_canvas)
	_interaction_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_interaction_canvas.draw.connect(_draw_interactions)
	if shared_resources == null:
		shared_resources = PresentationResources.new()
	_effects = FlowEffects.new()
	_effects.shared_resources = shared_resources
	_effects.palette_id = palette_id
	add_child(_effects)
	_effects.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if _native_geometry and render_omit == "effects":
		_effects.hide()
	_refresh_effects()
	_refresh_tie_fault_effect()
	_invalidate_static()

# Both layered modes collect identical commands; only the geometry target differs.
func _create_static_cache() -> void:
	if _native_geometry:
		if regional_geometry:
			for id in range(REGION_IDS.size()):
				var target := Control.new()
				target.name = "NativeRegion_" + str(REGION_IDS[id])
				target.mouse_filter = Control.MOUSE_FILTER_IGNORE
				add_child(target)
				target.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				_draw_regions.append({"target": target, "source": [], "spans": [], "backgrounds": [], "plan": {}, "scale": Vector2.ZERO, "generation": 0, "displayed": -1, "draws": 0})
				target.draw.connect(_draw_native_region.bind(id))
			_static_surface = _draw_regions[0].target
		else:
			_static_surface = RetainedMeshSurface.new() if retained_mesh_resources and prepared_reuse and section_invalidation and shape_factor == "shapes" else Control.new()
			_static_surface.name = "NativeSchematicGeometry"
			_static_surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(_static_surface)
			_static_surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			_static_surface.draw.connect(_draw_native_geometry)
	else:
		if workspace_geometry == null:
			workspace_geometry = WorkspaceGeometry.new()
			add_child(workspace_geometry)
		workspace_geometry.acquire(self, _draw_cached_geometry, _draw_bridge_geometry)
		_static_viewport = workspace_geometry.viewport
		_static_surface = workspace_geometry.surface
		_static_texture = workspace_geometry.display
	_static_target = _static_surface
	# Render all lettering directly in the main viewport, with its native
	# font oversampling and pixel density. The texture holds geometry only.
	_text_canvas = Control.new()
	_text_canvas.name = "DirectSchematicText"
	_text_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_text_canvas)
	_text_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_text_canvas.draw.connect(_draw_direct_text)
	_resize_static_cache()

func _owns_geometry() -> bool:
	return is_instance_valid(workspace_geometry) and workspace_geometry.owns(self)

func _has_layered_geometry() -> bool:
	return (_native_geometry and is_instance_valid(_static_surface)) or _owns_geometry()

func _exit_tree() -> void:
	_region_layout_key.clear()
	if _owns_geometry():
		workspace_geometry.release(self)

func _notification(what: int) -> void:
	if regional_geometry and what == NOTIFICATION_POST_ENTER_TREE and is_instance_valid(_text_canvas):
		_region_layout_key.clear()
		_resize_static_cache()
	if what == NOTIFICATION_TRANSFORM_CHANGED and gauge_geometry and is_inside_tree():
		if regional_geometry:
			_region_layout_request("transform")
			return
		# Parent transforms can change the support guard without resizing.
		# Retire the old retained draw list even if a draw precedes rebuild.
		if is_instance_valid(_static_surface):
			_static_surface.queue_redraw()
		_invalidate_static("transform")

# Pinned 4.7.2 viewport.cpp applies stretch * global_canvas_transform to
# the renderer; get_global_transform_with_canvas adds canvas/item transform.
# In root CANVAS_ITEMS mode Window uses screen_size as render target size
# (window.cpp _update_viewport_size). Do not use ViewportTexture.get_size().
func _gauge_projection_scale(target: Control = null) -> Vector2:
	var viewport := get_viewport()
	var window := viewport as Window
	if window == null or window != get_tree().root or DisplayServer.get_name() == "headless" or Engine.is_embedded_in_editor() or window.is_embedded() or window.content_scale_mode != Window.CONTENT_SCALE_MODE_CANVAS_ITEMS or viewport.msaa_2d != Viewport.MSAA_DISABLED or viewport.is_snap_2d_transforms_to_pixel_enabled() or viewport.is_snap_2d_vertices_to_pixel_enabled() or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		return Vector2.ZERO
	if not is_instance_valid(_static_surface):
		return Vector2.ZERO
	var factor := minf(size.x / CANVAS.x, size.y / CANVAS.y)
	var design := Transform2D(0.0, Vector2.ONE * factor, 0.0, (size - CANVAS * factor) * 0.5)
	var item: Control = _static_surface if target == null else target
	return GaugeBatch.projected_scale(viewport.get_final_transform() * item.get_global_transform_with_canvas() * design, factor > 0.0)

func _resize_static_cache() -> void:
	if not _has_layered_geometry():
		return
	if regional_geometry:
		_region_layout_request("resize")
		return
	_size_request_pending = true
	if gauge_geometry and is_instance_valid(_static_surface):
		_static_surface.queue_redraw()
	_invalidate_static("resize")

func _cache_visibility_changed() -> void:
	if not _has_layered_geometry():
		return
	if not is_visible_in_tree():
		if _owns_geometry():
			workspace_geometry.suspend(self)
		_geometry_resize_pending = true
		_region_layout_key.clear()
		return
	_resize_static_cache()

func _apply_static_size() -> void:
	_size_request_pending = false
	if _native_geometry:
		_geometry_resize_pending = true
		_text_canvas.queue_redraw()
		return
	# Match the current on-screen pixel density, not the 960x450 design grid.
	var screen_scale := get_screen_transform().get_scale().abs()
	var pixels := Vector2i(ceili(size.x * screen_scale.x), ceili(size.y * screen_scale.y))
	pixels = Vector2i(maxi(2, pixels.x), maxi(2, pixels.y))
	# Keep within the renderer's practical texture limit at supported resolutions.
	pixels = Vector2i(mini(4096, pixels.x), mini(4096, pixels.y))
	var logical := Vector2i(maxi(2, roundi(size.x)), maxi(2, roundi(size.y)))
	_static_pixels = pixels
	if workspace_geometry.apply_size(self, pixels, logical, size):
		_geometry_resize_pending = true
		_text_canvas.queue_redraw()

func _invalidate_static(reason: String = "full") -> void:
	if _native_geometry and shape_factor == "shapes" and presentation_profiler.is_valid():
		var capture = presentation_profiler.call()
		if capture != null:
			capture.record_invalidation_request("electrical.shapes", reason)
			var classified := reason if reason in ["header", "footer", "telemetry", "selection", "resize", "transform", "guard"] else "full"
			if classified not in _pending_capture_reasons:
				_pending_capture_reasons.append(classified)
	if section_invalidation and not regional_geometry and reason in ["full", "resize", "transform", "guard"]:
		_sections.clear()
		_previous_runs.clear()
	if narrow_invalidation and _native_geometry and shape_factor == "shapes":
		match reason:
			"header": _header_dirty = true
			"footer": _footer_dirty = true
			_: _full_dirty = true
	if _has_layered_geometry():
		# Coalesce the snapshot, diagnostics and command-result publications
		# from one command/tick into a single coherent presentation update.
		if is_inside_tree() and is_visible_in_tree() and not _static_rebuild_pending:
			_static_rebuild_pending = true
			_rebuild_static_cache.call_deferred()
	else:
		queue_redraw()

func _rebuild_static_cache() -> void:
	_static_rebuild_pending = false
	if not is_inside_tree() or not is_visible_in_tree() or not _has_layered_geometry() or size.x <= 0.0 or size.y <= 0.0:
		return
	var capture = presentation_profiler.call() if presentation_profiler.is_valid() else null
	var reasons := _pending_capture_reasons
	_pending_capture_reasons = []
	if narrow_invalidation and _native_geometry and shape_factor == "shapes" and not _full_dirty and not _size_request_pending and not _geometry_resize_pending and not _readings.is_empty() and _footer_start >= 0 and not _geometry_commands.is_empty():
		if _header_dirty or _footer_dirty:
			if capture != null:
				capture.record_invalidation_pass(reasons, true)
			_rebuild_partial_text(capture)
		return
	_full_dirty = false
	_header_dirty = false
	_footer_dirty = false
	if capture != null:
		capture.record_invalidation_pass(reasons, false)
		capture.begin_scope("ui.electrical.geometry.first" if _geometry_commands.is_empty() else "ui.electrical.geometry.refresh")
	if _size_request_pending:
		if regional_geometry:
			_size_request_pending = false
		else:
			_apply_static_size()
	_section_offsets.clear()
	_next_geometry = []
	_next_text = []
	_footer_start = -1
	_next_gauge_spans = []
	_next_background_indices = []
	_section_collected.clear()
	_section_reused.clear()
	_collecting_static = true
	var measuring_sections := capture != null and section_invalidation and _native_geometry and shape_factor == "shapes" and not _readings.is_empty()
	_measure_section_changes = measuring_sections
	_section_changes = {}
	if measuring_sections:
		capture.begin_scope("ui.electrical.sections.assemble")
	_draw_static()
	if measuring_sections:
		capture.end_scope()
		capture.record_sections(_section_collected, _section_reused)
		capture.record_section_changes(_section_changes)
	_measure_section_changes = false
	_collecting_static = false
	# Numeric changes need not redraw the render target if the actual
	# shapes, colors and bars are identical.
	var next_scale := _gauge_projection_scale() if gauge_geometry else Vector2.ZERO
	var gauge_changed := gauge_geometry and (next_scale != _gauge_scale or _gauge_spans != _next_gauge_spans or _background_indices != _next_background_indices)
	var geometry_changed := _geometry_resize_pending or _next_geometry != _geometry_commands or gauge_changed
	if regional_geometry:
		var region_layout_changed := _geometry_resize_pending or _effective_region_layout() != _region_layout_key
		var change: Dictionary = {}
		if capture != null and (geometry_changed or region_layout_changed):
			capture.begin_scope("ui.electrical.geometry.classify")
			if _geometry_commands.is_empty() or _gauge_spans.is_empty():
				change = {"kind": "initial", "gauges": []}
			elif region_layout_changed or next_scale != _gauge_scale:
				change = {"kind": "layout", "gauges": []}
			else:
				change = GaugeBatch.classify_source_change(_geometry_commands, _gauge_spans, _background_indices, _next_geometry, _next_gauge_spans, _next_background_indices)
			capture.end_scope()
		geometry_changed = _prepare_regions(capture)
		if capture != null and geometry_changed and not change.is_empty():
			capture.record_geometry_change(change.kind, change.gauges, int(_gauge_stats.get("batched_gauges", 0)))
	elif geometry_changed:
		var classify := capture != null and _native_geometry and shape_factor == "shapes"
		var change: Dictionary = {}
		if classify:
			capture.begin_scope("ui.electrical.geometry.classify")
			if _geometry_commands.is_empty() or _gauge_spans.is_empty():
				change = {"kind": "initial", "gauges": []}
			elif _geometry_resize_pending or next_scale != _gauge_scale:
				change = {"kind": "layout", "gauges": []}
			else:
				change = GaugeBatch.classify_source_change(_geometry_commands, _gauge_spans, _background_indices, _next_geometry, _next_gauge_spans, _next_background_indices)
			capture.end_scope()
		if next_scale != _gauge_scale or _geometry_resize_pending or not prepared_reuse:
			_previous_runs.clear()
		if _native_geometry and (batched_geometry or mesh_geometry) and (_geometry_commands != _next_geometry or _batch_stats.is_empty() or gauge_changed):
			if capture != null:
				capture.begin_scope("ui.electrical." + _native_geometry_mode() + ".prepare" if gauge_geometry else ("ui.electrical.mixed.prepare" if mixed_geometry else ("ui.electrical.mesh.prepare" if mesh_geometry else "ui.electrical.batch.prepare")))
			var input := _next_geometry
			var authorized: Dictionary = {}
			if gauge_geometry:
				if capture != null:
					capture.begin_scope("ui.electrical.gauge.spans")
				var gauge_plan := GaugeBatch.prepare(_next_geometry, _next_gauge_spans, next_scale, _next_background_indices if _next_gauge_spans.size() == 3 else [])
				input = gauge_plan.commands
				authorized = gauge_plan.authorized_backgrounds
				_background_indices = _next_background_indices
				_gauge_stats = gauge_plan.stats
				_gauge_scale = next_scale
				_gauge_spans = _next_gauge_spans
				if capture != null:
					capture.end_scope()
			var reuse_enabled := prepared_reuse and section_invalidation and shape_factor == "shapes"
			var prior: Variant = _previous_runs if reuse_enabled else null
			var prepared := PreparedStroke.prepare(input, mixed_geometry, shape_factor, authorized, prior) if mesh_geometry else StrokeBatch.prepare(input, true)
			_previous_runs = prepared.get("runs", [])
			_batch_commands = prepared.commands
			_batch_stats = prepared.stats
			if capture != null:
				capture.end_scope()
				if classify:
					capture.record_preparation_work(prepared.get("reuse", {"generated_groups": _batch_stats.triangle_groups, "generated_vertices": _batch_stats.vertices, "generated_indices": _batch_stats.indices}))
		if classify:
			capture.record_geometry_change(change.kind, change.gauges, int(_gauge_stats.get("batched_gauges", 0)))
		_geometry_commands = _next_geometry
		_geometry_resize_pending = false
		if _native_geometry:
			_static_surface.queue_redraw()
		else:
			workspace_geometry.request_render(self)
	var header := _current_header_key()
	var lettering_changed := _next_text != _text_commands
	var header_changed := header != _header_key
	if lettering_changed:
		_text_commands = _next_text
	if header_changed:
		_header_key = header
	if lettering_changed or header_changed or (regional_geometry and _region_text_displayed != _region_text_generation):
		if regional_geometry:
			_region_text_generation += 1
		_text_canvas.queue_redraw()
	if capture != null:
		var layout := RenderProbe.layout(self, str(_static_pixels) if not _native_geometry else "not applicable",
			render_omit if _native_geometry else "none", _geometry_commands)
		if _native_geometry and (batched_geometry or mesh_geometry):
			layout["prepared_shapes" if shape_factor != "none" else ("prepared_mixed" if mixed_geometry else ("prepared_stroke" if mesh_geometry else "stroke_batch"))] = _batch_stats
			layout["geometry_replay_entries"] = _batch_commands.size()
			if gauge_geometry:
				layout["gauge_batch"] = _gauge_stats
		if regional_geometry:
			layout["regions"] = _region_report()
		capture.record_composition("electrical." + (_native_geometry_mode() if _native_geometry else "cached"),
			_geometry_commands, _text_commands.size(), geometry_changed, lettering_changed or header_changed, layout)
		capture.end_scope()

# Exact layout equality includes all actual target transforms even when the
# gauge projection is unsupported. Real changes always win over retention.
func _effective_region_layout() -> Array:
	if not is_inside_tree() or not is_instance_valid(_text_canvas) or _draw_regions.is_empty():
		return []
	var key: Array = [size, get_viewport().get_final_transform(), get_global_transform_with_canvas(), _text_canvas.size, _text_canvas.get_global_transform_with_canvas()]
	for region in _draw_regions:
		var target: Control = region.target
		key.append([target.size, target.get_global_transform_with_canvas(), _gauge_projection_scale(target)])
	return key

func _regions_coherent() -> bool:
	if _region_layout_key.is_empty() or _region_layout_key != _effective_region_layout() or _region_text_generation != _region_text_displayed:
		return false
	for region in _draw_regions:
		if region.plan.is_empty() or region.generation != region.displayed:
			return false
	return true

func _region_layout_request(reason: String) -> void:
	if not is_instance_valid(_text_canvas):
		return
	if is_visible_in_tree() and not _geometry_resize_pending and _regions_coherent():
		var capture = presentation_profiler.call() if presentation_profiler.is_valid() else null
		if capture != null:
			capture.record_region_work("equivalent_layout_skips")
		return
	_size_request_pending = true
	_geometry_resize_pending = true
	# A draw before deferred preparation must use the original source if
	# projection changed. Do not retain stale reordered gauge commands.
	for region in _draw_regions:
		var target: Control = region.target
		target.queue_redraw()
	_region_text_generation += 1
	_text_canvas.queue_redraw()
	_invalidate_static(reason)

# Slices follow authored order, not spatial clipping. Gauge spans and mask
# provenance remain within their original section, with indices rebased.
func _region_source(id: int) -> Dictionary:
	var start := int(_section_offsets.get(REGION_STARTS[id], 0 if id == 0 else _next_geometry.size()))
	var end := int(_section_offsets.get(REGION_STARTS[id + 1], _next_geometry.size())) if id + 1 < REGION_STARTS.size() else _next_geometry.size()
	var spans: Array = []
	var backgrounds: Array = []
	for original in _next_gauge_spans:
		if int(original.start) >= start and int(original.end) <= end:
			var span: Dictionary = original.duplicate()
			span.start -= start
			span.end -= start
			spans.append(span)
	if _next_gauge_spans.size() == 3:
		for index: int in _next_background_indices:
			if index >= start and index < end:
				backgrounds.append(index - start)
	return {"source": _next_geometry.slice(start, end), "spans": spans, "backgrounds": backgrounds}

func _prepare_regions(capture) -> bool:
	var key := _effective_region_layout()
	var layout_changed := _geometry_resize_pending or key != _region_layout_key
	if layout_changed:
		_region_text_generation += 1
	var touched: Array[int] = []
	for id in range(_draw_regions.size()):
		var region: Dictionary = _draw_regions[id]
		var target: Control = region.target
		var source := _region_source(id)
		var scale := _gauge_projection_scale(target)
		if not layout_changed and region.source == source.source and region.spans == source.spans and region.backgrounds == source.backgrounds and region.scale == scale and not region.plan.is_empty() and region.displayed == region.generation:
			continue
		if capture != null:
			capture.begin_scope("ui.electrical.regional.prepare")
		var gauge := GaugeBatch.prepare(source.source, source.spans, scale, source.backgrounds)
		var prior: Array = [] if layout_changed or region.scale != scale else region.plan.get("runs", [])
		var prepared := PreparedStroke.prepare(gauge.commands, true, "shapes", gauge.authorized_backgrounds, prior)
		region.source = source.source
		region.spans = source.spans
		region.backgrounds = source.backgrounds
		region.scale = scale
		region.plan = prepared
		region.gauge = gauge.stats
		region.generation = int(region.generation) + 1
		touched.append(id)
		if capture != null:
			capture.end_scope()
			capture.record_preparation_work(prepared.reuse)
			capture.record_region_work("preparations")
			capture.record_region_work("source_entries_prepared", region.source.size())
			capture.record_region_work("prepared_" + str(REGION_IDS[id]))
	# No display submission until all plans correspond to the same snapshot.
	for id in touched:
		var target: Control = _draw_regions[id].target
		target.queue_redraw()
	if capture != null and not touched.is_empty():
		for id in range(_draw_regions.size()):
			if id not in touched:
				capture.record_region_work("avoided_group_submissions", int(_draw_regions[id].plan.get("stats", {}).get("triangle_groups", 0)))
	_geometry_commands = _next_geometry
	_gauge_spans = _next_gauge_spans
	_background_indices = _next_background_indices
	_gauge_scale = _gauge_projection_scale()
	_region_layout_key = key
	_geometry_resize_pending = false
	# Aggregate only on changes; these fields are diagnostic/reference views,
	# never the replay authority. Keep prior controls' report format.
	if not touched.is_empty():
		_batch_commands = []
		_batch_stats = {}
		_gauge_stats = {}
		for region in _draw_regions:
			_batch_commands.append_array(region.plan.get("commands", []))
			_sum_region_stats(_batch_stats, region.plan.get("stats", {}))
			_sum_region_stats(_gauge_stats, region.get("gauge", {}))
	return not touched.is_empty()

static func _sum_region_stats(total: Dictionary, stats: Dictionary) -> void:
	for field in stats:
		var value: Variant = stats[field]
		if value is int:
			total[field] = int(total.get(field, 0)) + int(value)
		elif value is Array:
			if not total.has(field):
				total[field] = []
			total[field].append_array(value)
		elif value is Dictionary:
			if not total.has(field):
				total[field] = {}
			for entry in value:
				total[field][entry] = int(total[field].get(entry, 0)) + int(value[entry])
		else:
			total[field] = value

func _region_report() -> Array:
	var result: Array = []
	for id in range(_draw_regions.size()):
		var region: Dictionary = _draw_regions[id]
		result.append({"id": REGION_IDS[id], "source_entries": region.source.size(), "plan_stats": region.plan.get("stats", {}), "draws": region.draws, "generation": region.generation, "displayed_generation": region.displayed, "projection": str(region.scale)})
	return result

func _draw_native_region(id: int) -> void:
	if not is_inside_tree() or not is_visible_in_tree():
		return
	var region: Dictionary = _draw_regions[id]
	var target: Control = region.target
	_replay_geometry(target, "shapes", region)
	region.draws = int(region.draws) + 1
	var capture = presentation_profiler.call() if presentation_profiler.is_valid() else null
	if capture != null:
		capture.record_region_work("draws")
		capture.record_region_work("draw_" + str(REGION_IDS[id]))

func _current_header_key() -> Array:
	return [] if _readings.is_empty() else [balance_metrics(_readings), "%.0f" % _readings.ac_installed_kw, _diag_axes, _diag_states]

# Full collection owns the ordered prefix; the footer is always the last
# text fragment. Reuse its authoring helper, not a second formatter.
func _rebuild_partial_text(capture) -> void:
	var header_requested := _header_dirty
	var footer_requested := _footer_dirty
	_header_dirty = false
	_footer_dirty = false
	if capture != null:
		capture.begin_scope("ui.electrical.text.partial")
	var header := _current_header_key()
	var changed := header != _header_key
	_header_key = header
	if footer_requested:
		_next_text = []
		_collecting_static = true
		_draw_command_text()
		_collecting_static = false
		var next := _text_commands.slice(0, _footer_start)
		next.append_array(_next_text)
		changed = changed or next != _text_commands
		_text_commands = next
	if changed:
		_text_canvas.queue_redraw()
	if capture != null:
		capture.record_partial_text("electrical.shapes", header_requested, footer_requested, changed, _text_commands.size())
		capture.end_scope()

func _native_geometry_mode() -> String:
	if shape_factor in ["arrows", "shapes"]:
		return shape_factor
	return "gauge" if gauge_geometry else ("mixed" if mixed_geometry else ("mesh" if mesh_geometry else ("batched" if batched_geometry else "native")))

func _draw_native_geometry() -> void:
	if _native_geometry and is_inside_tree() and is_visible_in_tree():
		_replay_geometry(_static_surface, _native_geometry_mode())

func _draw_cached_geometry() -> void:
	if _owns_geometry():
		_replay_geometry(_static_surface, "cached")
		workspace_geometry.mark_drawn(self)

func _draw_bridge_geometry() -> void:
	if _owns_geometry():
		_replay_geometry(workspace_geometry.bridge, "bridge")

func _replay_geometry(target: Control, phase: String, region: Dictionary = {}) -> void:
	var factor := minf(size.x / CANVAS.x, size.y / CANVAS.y)
	if factor <= 0.0:
		return
	var capture = presentation_profiler.call() if presentation_profiler.is_valid() else null
	if capture != null:
		capture.begin_scope("ui.electrical.replay." + phase)
	target.draw_set_transform((size - CANVAS * factor) * 0.5, 0.0, Vector2.ONE * factor)
	var commands := RenderProbe.geometry_for(_geometry_commands, render_omit) if _native_geometry and render_omit != "none" else _geometry_commands
	if phase in ["batched", "mesh", "mixed", "gauge", "arrows", "shapes"]:
		commands = _batch_commands
	var guarded := phase in ["gauge", "arrows", "shapes"]
	var current_scale := _gauge_projection_scale(target) if guarded else Vector2.ZERO
	var plan_scale: Vector2 = _gauge_scale if region.is_empty() else region.scale
	var stats: Dictionary = _batch_stats if region.is_empty() else region.plan.get("stats", {})
	var source: Array = _geometry_commands if region.is_empty() else region.source
	if not region.is_empty():
		commands = region.plan.get("commands", source)
	var guard_fallback := guarded and current_scale != plan_scale
	var guard_rebuild_pending := _static_rebuild_pending
	if guard_fallback:
		# A draw can precede the coalesced resize/transform rebuild. Never
		# replay reordered geometry under a stale projection. One transition
		# uses original native commands; prepare the new plan deferred.
		commands = source
		_invalidate_static("guard")
	var resource_surface := target as RetainedMeshSurface
	if resource_surface != null:
		resource_surface.begin_replay()
	for command in commands:
		match command[0]:
			"triangles":
				if resource_surface != null and not guard_fallback and phase == "shapes":
					resource_surface.submit_triangle(command, capture)
				else:
					RenderingServer.canvas_item_add_triangle_array(target.get_canvas_item(), command[1], command[2], command[3])
			"multiline":
				target.draw_multiline(command[1], command[2], command[3], command[4])
			"rect":
				target.draw_rect(command[1], command[2], command[3], command[4])
			"line":
				target.draw_line(command[1], command[2], command[3], command[4], true)
			"circle":
				target.draw_circle(command[1], command[2], command[3])
			"arc":
				target.draw_arc(command[1], command[2], command[3], command[4], command[5], command[6], command[7], command[8])
			"polyline":
				target.draw_polyline(command[1], command[2], command[3], command[4])
			"polygon":
				target.draw_colored_polygon(command[1], command[2])
	target.draw_set_transform(Vector2.ZERO)
	var resource_work: Dictionary = resource_surface.end_replay() if resource_surface != null else {}
	if not region.is_empty():
		region.displayed = -1 if guard_fallback or region.plan.is_empty() else region.generation
	if capture != null:
		if resource_surface != null:
			capture.record_mesh_resources(resource_work)
		if guard_fallback:
			capture.record_gauge_guard_fallback("electrical." + phase, gauge_guard_reason(stats.is_empty(), plan_scale, current_scale), _size_request_pending, guard_rebuild_pending, source.is_empty())
		elif phase in ["mesh", "mixed", "gauge", "arrows", "shapes"] and not stats.is_empty():
			capture.record_triangle_submission(stats.triangle_groups, stats.vertices, stats.indices, "electrical." + phase, int(resource_work.get("mesh_draws", 0)))
		capture.end_scope()

# Classify only observed mismatches; zero is the unsupported projection sentinel.
static func gauge_guard_reason(no_plan: bool, previous: Vector2, current: Vector2) -> String:
	if no_plan:
		return "no_plan"
	if previous == Vector2.ZERO and current != Vector2.ZERO:
		return "unsupported_to_supported"
	if previous != Vector2.ZERO and current == Vector2.ZERO:
		return "supported_to_unsupported"
	if previous != Vector2.ZERO and current != Vector2.ZERO and previous != current:
		return "scale_changed"
	return "other"

func _draw_direct_text() -> void:
	if _native_geometry and render_omit == "overlay":
		return
	var factor := minf(size.x / CANVAS.x, size.y / CANVAS.y)
	if factor <= 0.0:
		return
	var capture = presentation_profiler.call() if presentation_profiler.is_valid() else null
	if capture != null:
		capture.begin_scope("ui.electrical.text.draw")
	if not _readings.is_empty():
		draw_header(_text_canvas, palette_id, "ELECTRICAL", _readings, _diag_axes, _diag_states)
	_text_canvas.draw_set_transform((size - CANVAS * factor) * 0.5, 0.0, Vector2.ONE * factor)
	var font := get_theme_default_font()
	for entry in _text_commands:
		_text_canvas.draw_string(font, entry[0], entry[1], HORIZONTAL_ALIGNMENT_LEFT, -1, entry[2], entry[3])
	_text_canvas.draw_set_transform(Vector2.ZERO)
	if regional_geometry:
		_region_text_displayed = _region_text_generation
	if capture != null:
		capture.end_scope()

func refresh(snapshot: Dictionary) -> void:
	# Retain full precision for telemetry; invalidate drawings only when the
	# visible state changes. A one-second energy tick often changes no pixels.
	# A replaced tie command binding must not revive a held press even if
	# another command restores the original binding before release.
	if _pressed.get("key") == "BT-01/contact" and not _readings.is_empty() and _readings.tie.commanded_closed != snapshot.tie.commanded_closed:
		_pressed = {}
	_readings = snapshot
	var region_key := _region_signature()
	if region_key != _region_key:
		_region_key = region_key
		_regions_dirty = true
		if is_instance_valid(_interaction_canvas):
			_interaction_canvas.queue_redraw()
	var next_key := _static_signature(snapshot)
	if next_key != _static_key:
		_static_key = next_key
		_invalidate_static("telemetry")
	_refresh_effects()
	_refresh_tie_fault_effect()
	_refresh_maintenance()

func refresh_diagnostics(report: Dictionary) -> void:
	var axes: Array = [report.service.severity, report.condition.severity, report.resilience.severity]
	var states: Array = [report.service.state, report.condition.state, report.resilience.state]
	if axes != _diag_axes or states != _diag_states:
		_diag_axes = axes
		_diag_states = states
		_invalidate_static("header")

func _refresh_effects() -> void:
	if not is_instance_valid(_effects):
		return
	var next_key := _motion_signature(_readings)
	if next_key == _motion_key:
		return
	_motion_key = next_key
	_effects.configure(_effect_geometry())

# Lazily retain a tiny presentation-only animation above the schematic and
# below maintenance windows. The real closed contact and flow stay visible.
func _refresh_tie_fault_effect() -> void:
	if not is_inside_tree() or not is_instance_valid(_effects):
		return
	var mismatch: bool = _readings.get("tie", {}).get("position_mismatch", false)
	if mismatch and not is_instance_valid(_tie_fault_effect):
		_tie_fault_effect = TieFaultEffect.new()
		_tie_fault_effect.palette_id = palette_id
		add_child(_tie_fault_effect)
		move_child(_tie_fault_effect, _effects.get_index() + 1)
		_tie_fault_effect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if is_instance_valid(_tie_fault_effect):
		_tie_fault_effect.set_fault_active(mismatch)

# These keys describe presentation, not model state. Use the same precision
# as the displayed text and bars; keep discrete status/flow changes exact.
func _static_signature(r: Dictionary) -> Array:
	if r.is_empty():
		return []
	var key: Array = [
		"%.0f/%.1f/%.1f/%.2f/%.1f/%.1f/%.1f" % [r.ac_installed_kw, r.ac_available_kw,
			r.ac_generation_kw, r.solar_output_kw, r.demand_kw, r.served_kw, r.unserved_kw],
		r.unserved_kw > EPS, r.solar_target, r.solar_output_kw > EPS,
		"%.0f/%.0f" % [r.fuel_l, r.fuel_capacity_l],
		_bar_fraction(r.fuel_l / r.fuel_capacity_l), r.fuel_l / r.fuel_capacity_l > 0.1,
		r.tie.id, r.tie.from, r.tie.to, r.tie.closed, r.tie.get("position_mismatch", false), r.tie.get("service_condition", ""), "%+.1f" % r.tie.power_kw,
		_flow_sign(r.tie.power_kw)]
	var aux: Dictionary = r.auxiliary
	key.append([aux.mode, aux.status, "%.0f/%.1f/%.1f/%.1f" % [aux.soc * 100.0, aux.output_kw.A, aux.output_kw.B, aux.charge_kw],
		aux.outputs.A, aux.outputs.B, aux.charge_feed, aux.remaining_seconds,
		"%+.1f" % (aux.output_kw.A + aux.output_kw.B + aux.recovery_kw - aux.charge_kw),
		_flow_sign(aux.output_kw.A - (aux.charge_kw if aux.charge_feed == "A" else 0.0)),
		_flow_sign(aux.output_kw.B - (aux.charge_kw if aux.charge_feed == "B" else 0.0))])
	for bus in ["A", "B"]:
		var info: Dictionary = r.buses[bus]
		key.append([info.energized, "%.1f/%.1f/%.1f/%.1f/%.1f" % [info.generation_kw,
			info.demand_kw, info.served_kw, info.generation_headroom_kw, info.unserved_kw], info.unserved_kw > EPS, info.local_charge_kw > EPS])
	for unit in r.generators:
		key.append([unit.id, unit.bus, unit.kind, unit.status, unit.running, unit.connected, unit.derated, unit.startup_remaining,
			"%.1f/%.1f" % [unit.output_kw, unit.available_kw], unit.output_kw > EPS, unit.available_kw > EPS,
			Diagnostics.generator_operation(unit), Diagnostics.equipment_condition(unit, r.geothermal_factor if unit.kind == "geothermal" else 1.0)])
	for load in r.feeders:
		key.append([load.id, load.bus, load.connected, _feeder_value(load), load.priority,
			load.served_kw > EPS, load.unserved_kw > EPS])
	for bank in r.banks:
		key.append([bank.id, bank.bus, bank.connected, bank.status,
			"%.1f/%+.2f/%.1f/%.0f/%.2f" % [bank.soc * 100.0, bank.storage_power_kw,
				bank.stored_kwh, bank.capacity_kwh, bank.solar_charge_kw],
			_bar_fraction(bank.soc), bank.soc > 0.1, absf(bank.storage_power_kw) > EPS,
			bank.ac_charge_kw > EPS, bank.discharge_kw > EPS, bank.solar_charge_kw > EPS])
	for panel in r.panels:
		key.append([panel.id, panel.status, panel.connected, "%.2f" % panel.output_kw, panel.output_kw > EPS])
	if not selected_id.is_empty():
		key.append(_selected_record())
		if selected_id.begins_with("GT-"):
			key.append(r.geothermal_factor)
		elif selected_id == "PV-CTRL":
			key.append("%.2f" % r.solar_available_kw)
	return key

func _motion_signature(r: Dictionary) -> Array:
	if r.is_empty():
		return []
	# Bus-segment directions depend on exact injections, not rounded readings.
	# Storage energy and fuel reserves do not enter this key unless they change
	# actual flow or equipment state.
	var key: Array = [r.buses.A.energized, r.buses.B.energized, r.tie.closed,
		r.tie.from, r.tie.to, r.tie.power_kw, r.solar_target, r.solar_output_kw]
	key.append([r.auxiliary.output_kw.A, r.auxiliary.output_kw.B, r.auxiliary.charge_kw, r.auxiliary.charge_feed,
		r.buses.A.local_charge_kw, r.buses.B.local_charge_kw])
	for unit in r.generators:
		key.append([unit.id, unit.bus, unit.running, unit.status, unit.derated, unit.connected, unit.output_kw])
	for load in r.feeders:
		key.append([load.id, load.bus, load.connected, load.served_kw])
	for bank in r.banks:
		key.append([bank.id, bank.bus, bank.connected, bank.storage_power_kw,
			bank.ac_charge_kw, bank.discharge_kw, bank.solar_charge_kw])
	for panel in r.panels:
		key.append([panel.id, panel.connected, panel.output_kw])
	return key

func _flow_sign(kw: float) -> int:
	return 1 if kw > EPS else (-1 if kw < -EPS else 0)

func _bar_fraction(fraction: float) -> float:
	# One tenth of a percentage point is already subpixel at the base layout.
	return roundf(clampf(fraction, 0.0, 1.0) * 1000.0) / 1000.0

func _draw() -> void:
	if not _cache_static:
		_static_target = self
		var capture = presentation_profiler.call() if presentation_profiler.is_valid() else null
		if capture != null:
			capture.begin_scope("ui.electrical.legacy_direct.draw")
		_draw_static()
		if capture != null:
			capture.end_scope()

func _draw_static() -> void:
	var factor := minf(size.x / CANVAS.x, size.y / CANVAS.y)
	if factor <= 0.0:
		return
	if not _collecting_static:
		_static_target.draw_set_transform((size - CANVAS * factor) * 0.5, 0.0, Vector2.ONE * factor)
	_font = get_theme_default_font()
	_accent = Palettes.color(palette_id, "accent")
	_ink = Palettes.color(palette_id, "text_bright")
	_dim = Palettes.color(palette_id, "muted")
	_frame = Palettes.color(palette_id, "border")
	_warn = Palettes.color(palette_id, "warning")
	_bg = Palettes.color(palette_id, "background")
	if _readings.is_empty():
		_sections.clear()
		_previous_runs.clear()
		_text(Vector2(12, 27), "ELECTRICAL", 24, _ink)
		_line(Vector2(8, 52), Vector2(952, 52), _frame)
		_text(Vector2(8, 80), "NO TELEMETRY", 15, _warn)
		if not _collecting_static:
			_static_target.draw_set_transform(Vector2.ZERO)
		return
	# The common top strip is anchored independently of the height-fitted
	# schematic, so page transitions cannot shift its title or annunciators.
	if not _collecting_static:
		_draw_balance()
		_static_target.draw_set_transform((size - CANVAS * factor) * 0.5, 0.0, Vector2.ONE * factor)
	if _collecting_static and section_invalidation and _native_geometry and shape_factor == "shapes":
		_draw_sections()
	else:
		_sections.clear()
		_draw_network()
		_draw_register()
		_draw_inspection_links()
		if not selected_id.is_empty():
			_draw_context()
		_draw_command_strip()
	if not _collecting_static:
		_static_target.draw_set_transform(Vector2.ZERO)

# Collect each authored section into local coordinates in the command stream.
# Rebase provenance on assembly, never mutate retained commands or spans.
func _collect_section(id: String, key: Array, author: Callable) -> void:
	if regional_geometry:
		_section_offsets[id] = _next_geometry.size()
	var fragment: Dictionary = _sections.get(id, {})
	if fragment.is_empty() or fragment.key != key:
		var geometry := _next_geometry
		var lettering := _next_text
		var spans := _next_gauge_spans
		var backgrounds := _next_background_indices
		_next_geometry = []
		_next_text = []
		_next_gauge_spans = []
		_next_background_indices = []
		author.call()
		if _measure_section_changes:
			var kind := "new"
			if not fragment.is_empty():
				var changed_geometry: bool = fragment.geometry != _next_geometry or fragment.spans != _next_gauge_spans or fragment.backgrounds != _next_background_indices
				kind = "geometry" if changed_geometry else ("text_only" if fragment.text != _next_text else "identical")
			_section_changes[id] = kind
		fragment = {"key": key.duplicate(true), "geometry": _next_geometry, "text": _next_text,
			"spans": _next_gauge_spans, "backgrounds": _next_background_indices}
		_sections[id] = fragment
		_next_geometry = geometry
		_next_text = lettering
		_next_gauge_spans = spans
		_next_background_indices = backgrounds
		_section_collected.append(id)
	else:
		_section_reused.append(id)
	var offset := _next_geometry.size()
	if id == "footer":
		_footer_start = _next_text.size()
	_next_geometry.append_array(fragment.geometry)
	_next_text.append_array(fragment.text)
	for source: Dictionary in fragment.spans:
		var span := source.duplicate()
		span.start += offset
		span.end += offset
		_next_gauge_spans.append(span)
	for index: int in fragment.backgrounds:
		_next_background_indices.append(index + offset)

# Exact dependencies are deliberately conservative; only display-formatted
# fields and existing bar/flow thresholds may be reduced. Source methods
# remain the single authority for authored geometry/text and their order.
func _draw_sections() -> void:
	var style: Array = [palette_id, _font, _accent, _ink, _dim, _frame, _warn, _bg]
	if style != _section_style:
		_sections.clear()
		_previous_runs.clear()
		_section_style = style
	var r := _readings
	var live: Array = [r.buses.A.energized, r.buses.B.energized]
	var tie: Dictionary = r.tie
	_collect_section("rails", [live, tie.id, tie.from, tie.to, tie.closed, tie.get("position_mismatch", false), tie.get("service_condition", ""), "%+.1f" % tie.power_kw, _flow_sign(tie.power_kw)], _draw_network_rails)
	var generators: Array = [live]
	for unit in r.generators:
		generators.append([unit.id, unit.bus, unit.kind, unit.status, unit.running, unit.connected, unit.derated, unit.startup_remaining,
			"%.1f/%.1f" % [unit.output_kw, unit.available_kw], unit.output_kw > EPS, unit.available_kw > EPS,
			Diagnostics.generator_operation(unit), Diagnostics.equipment_condition(unit, r.geothermal_factor if unit.kind == "geothermal" else 1.0)])
	_collect_section("generators", generators, _draw_generators)
	var fraction: float = r.fuel_l / r.fuel_capacity_l
	_collect_section("fuel", ["%.0f / %.0f L" % [r.fuel_l, r.fuel_capacity_l], _bar_fraction(fraction), fraction > 0.1], _draw_fuel)
	var aux: Dictionary = r.auxiliary
	_collect_section("auxiliary", [live, aux.mode, aux.status, "%.0f" % (aux.soc * 100.0), aux.outputs.A, aux.outputs.B, aux.charge_feed,
		"%+.1f" % (aux.output_kw.A + aux.output_kw.B + aux.recovery_kw - aux.charge_kw),
		_flow_sign(aux.output_kw.A - (aux.charge_kw if aux.charge_feed == "A" else 0.0)),
		_flow_sign(aux.output_kw.B - (aux.charge_kw if aux.charge_feed == "B" else 0.0)),
		r.buses.A.local_charge_kw > EPS, r.buses.B.local_charge_kw > EPS], _draw_auxiliary)
	var feeders: Array = [live]
	for load in r.feeders:
		feeders.append([load.id, load.bus, load.connected, load.priority, _feeder_value(load), load.unserved_kw > EPS])
	_collect_section("feeders", feeders, _draw_loads)
	var banks: Array = [live]
	var solar: Array = [r.solar_target, "%.2f" % r.solar_output_kw, r.solar_output_kw > EPS]
	for bank in r.banks:
		banks.append([bank.id, bank.bus, bank.connected, bank.status, "%.1f%%" % (bank.soc * 100.0),
			"%.1f/%.0f" % [bank.stored_kwh, bank.capacity_kwh], "%+.2f" % bank.storage_power_kw,
			_bar_fraction(bank.soc), bank.soc > 0.1, absf(bank.storage_power_kw) > EPS, bank.ac_charge_kw > EPS, bank.discharge_kw > EPS])
		solar.append([bank.id, "%.2f" % bank.solar_charge_kw, bank.solar_charge_kw > EPS])
	_collect_section("banks", banks, _draw_banks)
	for panel in r.panels:
		solar.append([panel.id, panel.status, panel.connected, "%.2f" % panel.output_kw, panel.output_kw > EPS])
	_collect_section("solar", solar, _draw_solar)
	var register: Array = [live, not selected_id.is_empty()]
	for bus in ["A", "B"]:
		var info: Dictionary = r.buses[bus]
		register.append(["%.1f/%.1f/%.1f/%.1f/%.1f" % [info.generation_kw, info.demand_kw, info.served_kw, info.generation_headroom_kw, info.unserved_kw], info.unserved_kw > EPS])
	_collect_section("register", register, _draw_register)
	_collect_section("links", [], _draw_inspection_links)
	var context: Array = [selected_id, _selected_record(), _equipment_actions(selected_id)]
	if selected_id.begins_with("GT-"):
		context.append(r.geothermal_factor)
	elif selected_id == "PV-CTRL":
		context.append_array([r.solar_target, r.solar_output_kw, r.solar_available_kw])
	_collect_section("context", context, _draw_context)
	_collect_section("footer", [_command_result, _command_accepted], _draw_command_strip)

# Shared station balance presentation: quantities stay distinct from equipment output.
static func balance_metrics(r: Dictionary) -> Array[Dictionary]:
	return [
		{"label": "AC OUT / AVAIL", "value": "%.1f / %.1f kW" % [r.ac_generation_kw, r.ac_available_kw], "role": "text_bright"},
		{"label": "DEL / DEMAND", "value": "%.1f / %.1f kW" % [r.served_kw, r.demand_kw], "role": "warning" if r.unserved_kw > EPS else "accent"},
		{"label": "UNSERVED", "value": "%.1f kW" % r.unserved_kw, "role": "warning" if r.unserved_kw > EPS else "muted"}]

# Draw the same header in overview coordinates and in the standalone detail
# strip. The caller supplies the scale; no simulation or navigation lives here.
static func header_scale(width: float) -> float:
	return minf(1.0, width / HEADER_SIZE.x)

static func header_right_shift(width: float) -> float:
	return maxf(0.0, width - HEADER_SIZE.x)

static func diagnostic_rect(width: float) -> Rect2:
	var rect := DIAGNOSTIC_RECT
	rect.position.x += header_right_shift(width)
	return rect

static func draw_header(canvas: Control, palette: String, heading: String, r: Dictionary,
		axes: Array, states: Array, hot: bool = false) -> void:
	var factor := header_scale(canvas.size.x)
	if factor <= 0.0:
		return
	# The title stays left; the annunciator and power columns form one
	# right-anchored instrument with a fixed gap between them.
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * factor)
	var extra_width := header_right_shift(canvas.size.x)
	var diag_rect := diagnostic_rect(canvas.size.x)
	var font: Font = canvas.get_theme_default_font()
	var ink := Palettes.color(palette, "text_bright")
	var dim := Palettes.color(palette, "muted")
	var frame := Palettes.color(palette, "border")
	var accent := Palettes.color(palette, "accent")
	var warning := Palettes.color(palette, "warning")
	canvas.draw_string(font, Vector2(0, 17), heading, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, ink)
	canvas.draw_string(font, Vector2(0, 32), "INSTALLED AC %.0f kW" % r.ac_installed_kw, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, dim)

	# Three separate annunciator windows, with actual state text rather than
	# glyphs alone. The overview's whole register remains an inspection link.
	canvas.draw_rect(diag_rect, accent if hot else frame, false)
	var cell_width: float = diag_rect.size.x / DIAGNOSTIC_NAMES.size()
	for i in range(DIAGNOSTIC_NAMES.size()):
		var x: float = diag_rect.position.x + i * cell_width
		var severity: int = axes[i] if i < axes.size() else -1
		var state: String = states[i] if i < states.size() else "NO DATA"
		var role_color: Color = dim if severity < 0 else (warning if severity > 0 else accent)
		if i > 0:
			canvas.draw_line(Vector2(x, diag_rect.position.y), Vector2(x, diag_rect.end.y), frame)
		canvas.draw_rect(Rect2(x + 5, 17, 13, 13), role_color, false)
		var glyph: String = "-" if severity < 0 else Diagnostics.glyph(severity)
		var glyph_width := font.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		canvas.draw_string(font, Vector2(x + 11.5 - glyph_width * 0.5, 28), glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, role_color)
		canvas.draw_string(font, Vector2(x + 5, 13), DIAGNOSTIC_NAMES[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, dim)
		canvas.draw_string(font, Vector2(x + 23, 28), state, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, role_color)

	# Compact right-aligned readings. Keep actual AC generation and facility
	# delivery separate, and never omit the station-wide requested demand.
	var metrics := balance_metrics(r)
	var starts := [POWER_START, 684.0, 847.0]
	var ends := [678.0, 841.0, 950.0]
	for i in range(metrics.size()):
		var metric: Dictionary = metrics[i]
		var x: float = starts[i] + extra_width
		var right: float = ends[i] + extra_width
		var caption: String = metric.label
		var value: String = metric.value
		var caption_width := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		var value_width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		canvas.draw_line(Vector2(x, 3), Vector2(x, 34), frame)
		canvas.draw_string(font, Vector2(right - caption_width, 12), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, dim)
		canvas.draw_string(font, Vector2(right - value_width, 30), value, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Palettes.color(palette, metric.role))
	canvas.draw_line(Vector2(0, HEADER_SIZE.y - 1), Vector2(HEADER_SIZE.x + extra_width, HEADER_SIZE.y - 1), frame)
	canvas.draw_set_transform(Vector2.ZERO)

func _draw_balance() -> void:
	draw_header(_static_target, palette_id, "ELECTRICAL", _readings, _diag_axes, _diag_states)

func _draw_network() -> void:
	_draw_network_rails()
	_draw_generators()
	_draw_fuel()
	_draw_auxiliary()
	_draw_loads()
	_draw_banks()
	_draw_solar()

func _draw_network_rails() -> void:
	var buses: Dictionary = _readings.buses
	# Buses are layout rails; device positions are grouped by reported bus.
	_line(Vector2(28, BUS_Y), Vector2(A_END, BUS_Y), _bus_ink("A"), 3)
	_line(Vector2(B_START, BUS_Y), Vector2(B_END, BUS_Y), _bus_ink("B"), 3)
	_draw_bus_label("A", buses.A.energized)
	_draw_bus_label("B", buses.B.energized)
	_draw_tie(_readings.tie)

func _draw_generators() -> void:
	for item in _generator_layout():
		_draw_generator(item.record, item.x)

func _draw_loads() -> void:
	# Feeder transfers change the actual tapped rail, not just the text.
	for item in _load_layout():
		_draw_load(item.record, item.x)

func _draw_banks() -> void:
	for bank in _readings.banks:
		_draw_bank(bank, _bank_x(bank.id))

# Keep bus labels in the clear space between the auxiliary taps and tie.
func _bus_label_rect(bus: String) -> Rect2:
	return Rect2(397.0 if bus == "A" else 516.0, 120.0, 48.0, 42.0)

func _draw_bus_label(bus: String, live: bool) -> void:
	var rect := _bus_label_rect(bus)
	_center(rect.get_center().x, 136, "BUS " + bus, 12, _bus_ink(bus))
	_center(rect.get_center().x, 153, "LIVE" if live else "DEAD", 12, _bus_ink(bus))

# Two independent converter routes meet the storage symbol, not each other
# electrically. Actual AC transfer follows the reported per-port net flow.
func _draw_auxiliary() -> void:
	var aux: Dictionary = _readings.auxiliary
	for bus in ["A", "B"]:
		var x := 366.0 if bus == "A" else 586.0
		var edge := 406.0 if bus == "A" else 554.0
		var flow: float = aux.output_kw[bus] - (aux.charge_kw if aux.charge_feed == bus else 0.0)
		var ink := _accent if absf(flow) > EPS else _dim
		_line(Vector2(edge, 92), Vector2(x, 92), ink)
		_line(Vector2(x, 92), Vector2(x, 132), ink)
		# Charge and export use this installed converter path. Indicate
		# effective isolation, not a second electrical bus tie.
		var connected: bool = aux.mode != "ISOLATED" and (aux.outputs[bus] or aux.charge_feed == bus)
		_vertical_switch(x, 132, BUS_Y, connected, ink, _bus_ink(bus) if connected else _dim)
		_shape_circle(Vector2(x, BUS_Y), 2.4, ink)
		# Small converter marks make the two paths distinct from the bus tie.
		_shape_background(Rect2(x - 8, 112, 16, 14), _bg)
		_shape_rect(Rect2(x - 8, 112, 16, 14), ink, false, 1.0)
		_line(Vector2(x - 5, 123), Vector2(x + 5, 115), ink)
		if absf(flow) > EPS:
			_arrow(Vector2(x, 105), Vector2(0, 1 if flow > 0.0 else -1), ink)
	var ink := _warn if aux.status in ["EMPTY", "TIMEOUT"] else (_accent if aux.status == "SUPPLYING" else _ink)
	_shape_background(Rect2(406, 61, 148, 44), _bg)
	_shape_rect(Rect2(406, 61, 148, 44), ink, false, 1.0)
	_center(480, 75, "AUX-01  %.0f%%" % (aux.soc * 100.0), 12, ink)
	_center(480, 88, "%s / %s" % [aux.mode, aux.status], 10, ink)
	_center(480, 100, "%+.1f kW" % (aux.output_kw.A + aux.output_kw.B + aux.recovery_kw - aux.charge_kw), 10, ink)
	for bus in ["A", "B"]:
		var x := 390.0 if bus == "A" else 570.0
		var charge: float = _readings.buses[bus].local_charge_kw
		var charge_ink := _accent if charge > EPS else _dim
		_center(x, 105, "LOC", 9, charge_ink)
		_line(Vector2(x, 111), Vector2(x, BUS_Y), charge_ink)
		_shape_circle(Vector2(x, BUS_Y), 2.0, charge_ink)
		if charge > EPS:
			_arrow(Vector2(x, 133), Vector2.UP, charge_ink)

func _draw_command_strip() -> void:
	_line(Vector2(8, 422), Vector2(952, 422), _frame)
	if _collecting_static:
		_footer_start = _next_text.size()
	_draw_command_text()

func _draw_command_text() -> void:
	var result := _command_result if not _command_result.is_empty() else "COMMAND READY"
	var result_color := _warn if not _command_accepted else (_accent if not _command_result.is_empty() else _dim)
	# Keep the command outcome at left, navigation in the middle, and the
	# rejection reason (or optional contextual hint) at right.
	var reason := ""
	var rejection := result.find("REJECTED: ")
	if rejection >= 0:
		reason = result.substr(rejection + 10)
		result = result.substr(0, rejection + 8)
	_text(Vector2(12, 440), result, 12, result_color)
	if not reason.is_empty():
		_draw_footer_reason(reason)

func _draw_footer_reason(reason: String) -> void:
	# Preserve full rejection details without letting them overlap navigation.
	var lines: Array[String] = []
	var line := ""
	for word in reason.split(" ", false):
		var next := word if line.is_empty() else line + " " + word
		if not line.is_empty() and _font.get_string_size(next, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x > 268.0:
			lines.append(line)
			line = word
		else:
			line = next
	if not line.is_empty():
		lines.append(line)
	for i in range(lines.size()):
		_right(Vector2(948, 440 if lines.size() == 1 else 433 + 12 * i), lines[i], 11, _warn)

func _hover_hint() -> String:
	for region in _hit_regions():
		if region.key == _hover_target:
			return region.hint
	return ""

# Same virtual coordinate system as drawing; separate machine and contact
# hit regions. Clicking requests a specific state, never mutates telemetry.
func _region(rect: Rect2, key: String, target: String, action: String, hint: String) -> Dictionary:
	return {"rect": rect, "key": key, "target": target, "action": action, "hint": hint}

func _contact(rect: Rect2, key: String, target: String, closed: bool) -> Dictionary:
	var action := "open" if closed else "close"
	return _region(rect, key, target, action, target + " / " + action.to_upper() + " CONTACT")

# A body is a shortcut when inspection is its sole contextual action.
# The same action list controls both body routing and the contextual panel.
func _body_region(rect: Rect2, key: String, id: String) -> Dictionary:
	var actions := _equipment_actions(id)
	if actions.size() == 1 and actions[0].action == "inspect_selected":
		return _region(rect, key, id, "inspect_selected", id + " / DETAILS")
	return _region(rect, key, id, "select_equipment", id + " / SELECT / DOUBLE-CLICK FOR DETAILS")

func _inspection_links() -> Array[Dictionary]:
	return [
		_region(Rect2(85, 47, 214, 20), "nav:geo", "GT-01", "inspect_selected", "GEOTHERMAL MANAGEMENT >"),
		_region(Rect2(746, 47, 108, 20), "nav:diesel", "DG-01", "inspect_selected", "DIESEL >"),
		_region(Rect2(285, 426, 122, 21), "nav:policy", "", "inspect_power_management", "POWER MGT >"),
		_region(Rect2(413, 426, 132, 21), "nav:distribution", "", "inspect_distribution", "DISTRIBUTION >"),
		_region(Rect2(551, 426, 124, 21), "nav:tie", "BT-01", "inspect_selected", "SWITCHGEAR >")]

func _draw_inspection_links() -> void:
	for link in _inspection_links():
		var rect: Rect2 = link.rect
		_shape_rect(rect, _frame, false)
		_center(rect.get_center().x, rect.get_center().y + 4, link.hint, 11, _ink)

func _region_signature() -> Array:
	if _readings.is_empty():
		return []
	var key: Array = [selected_id, _readings.tie.closed, _readings.tie.commanded_closed, _readings.solar_target, _equipment_actions(selected_id)]
	for group in ["generators", "feeders", "banks", "panels"]:
		var entries: Array = []
		for unit in _readings[group]:
			entries.append([unit.id, unit.get("bus", ""), unit.connected, unit.has("running") and unit.has("startup_remaining")])
		key.append(entries)
	return key

func _hit_regions() -> Array[Dictionary]:
	if _regions_dirty:
		_region_cache = _build_hit_regions()
		_regions_dirty = false
	return _region_cache

func _build_hit_regions() -> Array[Dictionary]:
	var regions: Array[Dictionary] = []
	if _readings.is_empty():
		return regions
	regions.append_array(_inspection_links())
	regions.append(_region(diagnostic_rect(size.x), "diagnostics", "POWER", "inspect_diagnostics", "DIAGNOSTICS / SERVICE, CONDITION AND RESILIENCE"))
	regions.append(_region(_bus_label_rect("A"), "BUS-A/readings", "BUS-A", "inspect_selected", "BUS A / COMPOSITION DETAILS"))
	regions.append(_region(_bus_label_rect("B"), "BUS-B/readings", "BUS-B", "inspect_selected", "BUS B / COMPOSITION DETAILS"))
	regions.append(_body_region(Rect2(406, 61, 148, 44), "AUX-01/body", "AUX-01"))
	for item in _generator_layout():
		var unit: Dictionary = item.record
		regions.append(_body_region(Rect2(item.x - 40, 80, 80, 65), unit.id + "/machine", unit.id))
		regions.append(_contact(Rect2(item.x - 22, 145, 44, 21), unit.id + "/feeder", unit.id, unit.connected))
	for item in _load_layout():
		var load: Dictionary = item.record
		regions.append(_contact(Rect2(item.x - 30, 166, 60, 39), load.id + "/contact", load.id, load.connected))
		regions.append(_body_region(Rect2(item.x - 35, 205, 70, 48), load.id + "/body", load.id))
	regions.append(_contact(Rect2(446, 119, 68, 77), "BT-01/contact", "BT-01", _readings.tie.commanded_closed))
	for bank in _readings.banks:
		var x := _bank_x(bank.id)
		regions.append(_contact(Rect2(x - 29, 187, 58, 55), bank.id + "/AC-contact", bank.id, bank.connected))
		regions.append(_body_region(Rect2(x - 45, 242, 90, 143), bank.id + "/AC-body", bank.id))
	# Each selector contact independently chooses its bank; clicking the
	# selected branch opens it. The controller body selects its instrument.
	regions.append(_body_region(Rect2(SOLAR_X - 57, 294, 114, 23), "PV-CTRL/body", "PV-CTRL"))
	for bank in _readings.banks:
		var x := _bank_x(bank.id)
		var terminal := x + (32.0 if x < SOLAR_X else -32.0)
		var mid := (terminal + SOLAR_X) * 0.5
		var selected: bool = _readings.solar_target == bank.id
		var action := "solar_off" if selected else ("solar_a" if bank.id == "BAT-A" else "solar_b")
		regions.append(_region(Rect2(mid - 18, 254, 36, 40), bank.id + "/DC", "PV-CTRL",
			action, "PV-CTRL / " + ("OPEN " if selected else "ROUTE TO ") + bank.id))
	for i in range(_readings.panels.size()):
		var panel: Dictionary = _readings.panels[i]
		var x := SOLAR_X + (i - 1) * 82.0
		regions.append(_contact(Rect2(x - 22, 326, 44, 22), panel.id + "/DC", panel.id, panel.connected))
		regions.append(_body_region(Rect2(x - 34, 348, 68, 66), panel.id + "/body", panel.id))
	for item in _context_actions():
		regions.append(item)
	return regions

func _target_at(local_point: Vector2) -> Dictionary:
	var factor := minf(size.x / CANVAS.x, size.y / CANVAS.y)
	if factor <= 0.0:
		return {}
	var virtual_point := (local_point - (size - CANVAS * factor) * 0.5) / factor
	for region in _hit_regions():
		# Header hit testing uses the same independent top-left transform
		# as the shared renderer, not the fitted schematic transform.
		if region.key == "diagnostics":
			if region.rect.has_point(local_point / header_scale(size.x)):
				return region
		elif region.rect.has_point(virtual_point):
			return region
	return {}

func _gui_input(event: InputEvent) -> void:
	if maintenance_active():
		_maintenance._gui_input(event)
		return
	if event is InputEventMouseMotion:
		var target := _target_at(event.position)
		var key: String = target.get("key", "")
		var hint: String = target.get("hint", "")
		if tooltip_text != hint:
			tooltip_text = hint
		if key != _hover_target:
			_hover_target = key
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if not key.is_empty() else Control.CURSOR_ARROW
			_interaction_canvas.queue_redraw()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var target := _target_at(event.position)
		if event.pressed:
			_pressed = target
			_blank_pressed = target.is_empty()
			_double_inspect = event.double_click and target.get("action") == "select_equipment" and String(target.get("key", "")).ends_with("/machine") and target.get("target") == selected_id
			accept_event()
			return
		# Release must still be over the same control with the same requested
		# action; dragging or a changed state must not trigger a different command.
		var execute := not target.is_empty() and target == _pressed
		var clear := _blank_pressed and target.is_empty()
		var double_inspect := _double_inspect
		_pressed = {}
		_blank_pressed = false
		_double_inspect = false
		if clear:
			select_equipment("")
			accept_event()
			return
		if execute:
			accept_event()
			if target.action == "select_equipment":
				select_equipment(target.target)
				if double_inspect:
					command_requested.emit("inspect_selected", target.target)
					return
			else:
				if target.action == "inspect_selected" and not String(target.key).begins_with("ctx:"):
					# A direct shortcut must not leave a stale context panel on return.
					select_equipment("")
				command_requested.emit(target.action, target.target)
			# The command synchronously refreshes telemetry through the session.
			var updated := _target_at(event.position)
			tooltip_text = updated.get("hint", "")

# The maintenance overlay is created only on first use of this instrument.
# Its interaction and observation path is entirely separate from normal commands.
func maintenance_active() -> bool:
	return is_instance_valid(_maintenance) and _maintenance.active

func set_maintenance_mode(enabled: bool) -> void:
	if enabled == maintenance_active():
		return
	_clear_hover()
	if enabled:
		# Normal quick-operate controls must not remain apparently actionable.
		select_equipment("")
		if not is_instance_valid(_maintenance):
			_maintenance = MaintenanceOverlay.new()
			_maintenance.palette_id = palette_id
			add_child(_maintenance)
			_maintenance.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			_maintenance.configure_geometry(CANVAS, HEADER_SIZE.y)
			_maintenance.selection_changed.connect(_maintenance_selection_changed)
			_maintenance.destination_requested.connect(_maintenance_navigation)
			_maintenance.service_requested.connect(func(kind: String, target: String) -> void:
				maintenance_service_requested.emit(kind, target))
		_maintenance.set_active(true)
		_refresh_maintenance(true)
	else:
		_maintenance.set_active(false)
		_maintenance_region_key.clear()

func close_maintenance_popup() -> bool:
	return maintenance_active() and _maintenance.close_popup()

func open_maintenance_target(target: String) -> bool:
	return maintenance_active() and _maintenance.open_target(target)

func _maintenance_selection_changed(target: String) -> void:
	if maintenance_active() and not target.is_empty():
		var service: Dictionary = maintenance_service_provider.call(target) if maintenance_service_provider.is_valid() else {}
		_maintenance.set_details(MaintenanceObservations.describe(_readings, target, service))

func _maintenance_navigation(destination: String, target: String) -> void:
	if maintenance_active() and destination in ["inspect_selected", "inspect_diagnostics", "inspect_distribution", "inspect_power_management"]:
		command_requested.emit(destination, target)

func _maintenance_zones() -> Array[Dictionary]:
	var zones: Array[Dictionary] = []
	for region in _hit_regions():
		var key: String = region.key
		var target: String = region.target
		var role := ""
		# Normal instrument navigation remains explicit; these are not physical
		# servicing targets and are not given equipment selection outlines.
		if key.begins_with("nav:") or key == "diagnostics" or key in ["BUS-A/readings", "BUS-B/readings"]:
			zones.append({"key": key, "target": target, "rect": region.rect,
				"destination": region.action, "navigation_only": true, "header_space": key == "diagnostics"})
			continue
		if key.begins_with("ctx:") or key.ends_with("/machine"):
			continue
		if key.ends_with("/feeder"):
			role = "OUTPUT-CONTACT"
		elif key == "BT-01/contact":
			pass
		elif key.ends_with("/contact") and target.begins_with("FDR-"):
			role = "ISOLATOR"
		elif key.ends_with("/AC-contact"):
			role = "AC-ISOLATOR"
		elif key.ends_with("/DC") and target != "PV-CTRL":
			role = "DC-ISOLATOR"
		elif not (key.ends_with("/body") or key.ends_with("/AC-body") or target == "PV-CTRL"):
			continue
		if not role.is_empty():
			target = MaintenanceObservations.contact_id(target, role)
		if MaintenanceObservations.supports_target(_readings, target):
			var rect: Rect2 = region.rect
			# The normal contact hit area also includes the INV/CHG graphic.
			# In maintenance mode it belongs to the abstract battery assembly.
			if key.ends_with("/AC-contact"):
				rect.size.y = 221.0 - rect.position.y
			elif key.ends_with("/AC-body"):
				rect.size.y += rect.position.y - 221.0
				rect.position.y = 221.0
			zones.append({"key": key, "target": target, "rect": rect})
	return zones

func _refresh_maintenance(force: bool = false) -> void:
	if not maintenance_active():
		return
	if force or _maintenance_region_key != _region_key:
		_maintenance_region_key = _region_key.duplicate(true)
		_maintenance.set_zones(_maintenance_zones())
	if not _maintenance.selected_target.is_empty():
		_maintenance_selection_changed(_maintenance.selected_target)

func show_result(result: Dictionary) -> void:
	var accepted: bool = result.accepted and not result.get("position_mismatch", false)
	var changed: bool = _command_result != result.message or _command_accepted != accepted
	_command_result = result.message
	_command_accepted = accepted
	if changed or not narrow_invalidation:
		_invalidate_static("footer")
	_interaction_canvas.queue_redraw()

func _clear_hover() -> void:
	_hover_target = ""
	_pressed = {}
	_blank_pressed = false
	_double_inspect = false
	tooltip_text = ""
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	if is_instance_valid(_interaction_canvas):
		_interaction_canvas.queue_redraw()

func select_equipment(id: String) -> void:
	if selected_id == id:
		return
	selected_id = id
	_region_key = _region_signature()
	_regions_dirty = true
	_invalidate_static("selection")
	if is_instance_valid(_interaction_canvas):
		_interaction_canvas.queue_redraw()

func _resize_schematic() -> void:
	_regions_dirty = true
	# The diagnostics header is width-dependent even when the equipment
	# topology and operational region signature have not changed.
	if maintenance_active():
		_maintenance.cancel_press()
		_refresh_maintenance(true)
	_resize_static_cache()
	if not regional_geometry:
		if is_instance_valid(_text_canvas):
			_text_canvas.queue_redraw()
		_invalidate_static()
	if is_instance_valid(_interaction_canvas):
		_interaction_canvas.queue_redraw()

func _selected_record() -> Dictionary:
	return _equipment_record(selected_id)

func _equipment_record(id: String) -> Dictionary:
	if _readings.is_empty() or id.is_empty():
		return {}
	for group in ["generators", "banks", "feeders", "panels"]:
		for record in _readings[group]:
			if record.id == id:
				return record
	if id == "AUX-01":
		return _readings.auxiliary
	if id == "PV-CTRL":
		return {"id": "PV-CTRL"}
	return {}

# Only meaningful actions not already directly exposed on the schematic.
# Add future contextual commands here; inspection shortcuts adapt automatically.
func _equipment_actions(id: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var record := _equipment_record(id)
	if record.is_empty():
		return result
	if record.has("running") and record.has("startup_remaining"):
		var active: bool = record.running or record.startup_remaining > 0
		var caption := "ABORT START" if record.startup_remaining > 0 else ("STOP" if record.running else "START")
		result.append({"key": "operate", "action": "stop" if active else "start", "caption": caption})
	result.append({"key": "inspect", "action": "inspect_selected", "caption": "DETAILS >"})
	return result

func _context_actions() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var actions := _equipment_actions(selected_id)
	for index in range(actions.size()):
		var action: Dictionary = actions[index]
		result.append(_region(Rect2(620, 360 + index * 28, 195, 24), "ctx:" + action.key,
			selected_id, action.action, action.caption))
	return result

func _draw_context() -> void:
	var record := _selected_record()
	if record.is_empty():
		return
	_line(Vector2(160, 354), Vector2(355, 354), _frame)
	_line(Vector2(620, 354), Vector2(815, 354), _frame)
	_text(Vector2(160, 366), "SELECTED / " + selected_id, 11, _accent)
	var lines: Array[String] = []
	if selected_id.begins_with("GT-") or selected_id.begins_with("DG-"):
		var condition := Diagnostics.equipment_condition(record, _readings.geothermal_factor if record.kind == "geothermal" else 1.0)
		lines = [Diagnostics.generator_operation(record) + " / " + condition,
			"BUS %s / %s" % [record.bus, "CL" if record.connected else "OP"],
			"%.1f / %.1f kW" % [record.output_kw, record.available_kw],
			"START %d s" % record.startup_remaining if record.startup_remaining > 0 else "LIMIT %.1f kW" % record.output_limit_kw]
	elif selected_id.begins_with("BAT-"):
		lines = [record.status, "BUS %s / %s" % [record.bus, "CL" if record.connected else "OP"],
			"USABLE %.1f kWh" % record.usable_kwh, "RES/TGT %.0f / %.0f%%" % [record.reserve_pct, record.target_pct]]
	elif selected_id.begins_with("FDR-"):
		lines = ["BUS %s / %s" % [record.bus, "CL" if record.connected else "OP"],
			"DEL/REQ %.1f/%.1f" % [record.served_kw, record.demand_kw],
			"UNSERVED %.1f kW" % record.unserved_kw, "RATING %.0f kW" % record.capacity_kw]
	elif selected_id == "PV-CTRL":
		lines = ["TARGET " + (_readings.solar_target if not _readings.solar_target.is_empty() else "OFF"),
			"OUTPUT %.2f kW" % _readings.solar_output_kw, "AVAIL %.2f kW" % _readings.solar_available_kw]
	elif selected_id == "AUX-01":
		lines = [record.mode + " / " + record.status, "%.2f kWh" % record.stored_kwh,
			"AC OUT %.1f kW" % (record.output_kw.A + record.output_kw.B), "AUTO LEFT %d s" % record.remaining_seconds]
	else:
		lines = [record.status, "DC " + ("CL" if record.connected else "OP"),
			"%.2f / %.2f kW" % [record.output_kw, record.available_kw],
			Diagnostics.equipment_condition(record)]
	for i in range(lines.size()):
		_text(Vector2(160, 378 + 12 * i), lines[i], 10, _ink)
	for action in _context_actions():
		var rect: Rect2 = action.rect
		_shape_rect(rect, _frame, false, 1.3)
		_center(rect.get_center().x, rect.get_center().y + 4, action.hint, 12, _ink)

# Hover invalidates only this small overlay, never the static diagram.
func _draw_interactions() -> void:
	if _readings.is_empty():
		return
	var canvas := _interaction_canvas
	var factor := minf(size.x / CANVAS.x, size.y / CANVAS.y)
	if factor <= 0.0:
		return
	var font := get_theme_default_font()
	var accent := Palettes.color(palette_id, "accent")
	var ink := Palettes.color(palette_id, "text_bright")
	var frame := Palettes.color(palette_id, "border")
	if _hover_target == "diagnostics":
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * header_scale(size.x))
		canvas.draw_rect(diagnostic_rect(size.x), accent, false)
	canvas.draw_set_transform((size - CANVAS * factor) * 0.5, 0.0, Vector2.ONE * factor)
	for region in _hit_regions():
		if region.key == "diagnostics":
			continue
		if region.key == _hover_target:
			if String(region.key).begins_with("nav:"):
				canvas.draw_rect(region.rect, Palettes.color(palette_id, "panel_alt"))
				canvas.draw_rect(region.rect, accent, false)
				_overlay_center(canvas, font, region.rect.get_center() + Vector2(0, 4), region.hint, 11, ink)
			elif String(region.key).begins_with("ctx:"):
				canvas.draw_rect(region.rect, accent, false, 1.3)
			elif region.key in ["BUS-A/readings", "BUS-B/readings"]:
				canvas.draw_rect(region.rect, frame, false)
				var bus: String = region.target.get_slice("-", 1)
				_overlay_center(canvas, font, Vector2(region.rect.get_center().x, 136), "BUS " + bus, 12, ink)
		if region.action == "select_equipment" and region.target == selected_id:
			canvas.draw_rect(region.rect, accent, false, 2.0)
		elif not selected_id.is_empty() and region.target == selected_id and region.action in ["open", "close"] and not String(region.key).begins_with("ctx:"):
			canvas.draw_rect(region.rect.grow(-2.0), accent, false, 1.0)
		elif region.key == _hover_target:
			canvas.draw_rect(region.rect, ink, false, 1.0)
	if _command_result.find("REJECTED: ") < 0:
		var hint := _hover_hint()
		var width := font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		if not hint.is_empty() and width <= 268.0:
			canvas.draw_string(font, Vector2(948 - width, 440), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, ink)
	canvas.draw_set_transform(Vector2.ZERO)

func _overlay_center(canvas: Control, font: Font, at: Vector2, value: String, font_size: int, color: Color) -> void:
	var width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	canvas.draw_string(font, at - Vector2(width * 0.5, 0), value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)

func _generator_layout() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var used := {"A": 0, "B": 0}
	for unit in _readings.generators:
		var bus: String = unit.bus
		var slots := [80.0, 192.0, 304.0] if bus == "A" else [800.0]
		var index: int = used[bus]
		# Installed topology: three fixed A feeders and one fixed B feeder.
		if index < slots.size():
			result.append({"record": unit, "x": slots[index]})
		used[bus] += 1
	return result

func _load_layout() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var used := {"A": 0, "B": 0}
	for load in _readings.feeders:
		var bus: String = load.bus
		# Four full-width branch bays per bus; no collisions with storage.
		var x: float = (160.0 if bus == "A" else 560.0) + used[bus] * 80.0
		result.append({"record": load, "x": x})
		used[bus] += 1
	return result

func _draw_generator(unit: Dictionary, x: float) -> void:
	var faulty: bool = unit.status == "FAULT" or unit.status == "FUEL EMPTY"
	var status_ink := _warn if faulty or unit.derated else (_accent if unit.running or unit.startup_remaining > 0 else _dim)
	var source_ink := _accent if unit.available_kw > EPS else _dim
	_center(x, 87, unit.id, 15, _ink)
	var operation := Diagnostics.generator_operation(unit)
	var condition := Diagnostics.equipment_condition(unit, _readings.geothermal_factor if unit.kind == "geothermal" else 1.0)
	var severity := Diagnostics.severity_for(condition)
	_center(x - 25, 113, Diagnostics.operation_glyph(operation), 12, _accent if operation in ["RUNNING", "STARTING"] else _dim)
	_center(x + 25, 113, Diagnostics.glyph(severity), 12, _warn if severity > 0 else _accent)
	_shape_arc(Vector2(x, 109), 13, 0.0, TAU, 32, status_ink, 1.7, true)
	if unit.kind == "geothermal":
		var wave := PackedVector2Array()
		for i in range(21):
			wave.append(Vector2(x - 7 + i * 0.7, 109 - sin(i * TAU / 20.0) * 4.0))
		_shape_polyline(wave, status_ink, 1.2, true)
	else:
		_center(x, 113, "G", 11, status_ink)
	var state_caption: String = "START %ds" % unit.startup_remaining if unit.startup_remaining > 0 else ("RUN / DERATE" if unit.running and unit.derated and not faulty else unit.status)
	_center(x, 133, state_caption, 11, status_ink)
	_center(x, 145, "%.1f/%.1f" % [unit.output_kw, unit.available_kw], 12, _ink)
	_vertical_switch(x, 147, BUS_Y, unit.connected, source_ink, _bus_ink(unit.bus))
	if unit.output_kw > EPS:
		_arrow(Vector2(x + 12, 151), Vector2.DOWN, _accent)

func _draw_fuel() -> void:
	# Diesel reserve belongs alongside DG-01, not with the bus register.
	var fraction: float = _readings.fuel_l / _readings.fuel_capacity_l
	var color := _warn if fraction <= 0.1 else _ink
	_text(Vector2(600, 87), "DG-01 FUEL", 12, _dim)
	_text(Vector2(600, 109), "%.0f / %.0f L" % [_readings.fuel_l, _readings.fuel_capacity_l], 13, color)
	_bar(Rect2(600, 117, 144, 11), fraction)
	_line(Vector2(600, 136), Vector2(744, 136), _frame)

func _draw_tie(tie: Dictionary) -> void:
	var x1 := A_END
	var x2 := B_START
	var cy := BUS_Y
	var mismatch: bool = tie.get("position_mismatch", false)
	var diagnosed: bool = tie.get("service_condition", "") == "WELD REPORTED"
	var abnormal := mismatch or diagnosed
	var fault_ink := Palettes.color(palette_id, "alert_warning") if mismatch else _warn
	_center(480, 132, tie.id + (" !" if abnormal else ""), 12, fault_ink if abnormal else _ink)
	_center(480, 145, "CLOSED" if tie.closed else "OPEN", 10, fault_ink if abnormal else (_accent if tie.closed else _dim))
	if mismatch:
		# The retained fault layer supplies the alternating contact glyph.
		# Actual position remains explicit in the CLOSED/OPEN text and flow.
		_line(Vector2(x1, cy), Vector2(473, cy), _bus_ink(tie.from))
		_line(Vector2(487, cy), Vector2(x2, cy), _bus_ink(tie.to))
		_shape_circle(Vector2(473, cy), 1.8, fault_ink)
		_shape_circle(Vector2(487, cy), 1.8, fault_ink)
		# Faint actual-position trace remains beneath both blinking glyphs.
		_line(Vector2(473, cy), Vector2(487, cy if tie.closed else cy - 9), Color(fault_ink, 0.40))
	else:
		if diagnosed:
			_center(480, 157, "WELD REPORTED", 9, _warn)
		_horizontal_switch(x1, x2, cy, tie.closed, _bus_ink(tie.from), _bus_ink(tie.to))
	_center(480, 184, "%+.1f kW" % tie.power_kw, 11, _accent if absf(tie.power_kw) > EPS else _dim)
	if absf(tie.power_kw) > EPS:
		_arrow(Vector2(480, 194), Vector2.RIGHT if tie.power_kw > 0.0 else Vector2.LEFT, _accent)

func _feeder_value(load: Dictionary) -> String:
	# Preserve a decimal even at high loads: a fractional deficit must not
	# become two identical rounded integers.
	return "%.1f/%.1f" % [load.served_kw, load.demand_kw]

func _draw_load(load: Dictionary, x: float) -> void:
	var bus_color := _bus_ink(load.bus)
	var c := _warn if load.unserved_kw > EPS else (bus_color if load.connected else _dim)
	_vertical_switch(x, BUS_Y, 205, load.connected, bus_color, bus_color if load.connected else _dim)
	_center(x + 20, 193, "CL" if load.connected else "OP", 10, _dim)
	_shape_background(Rect2(x - 35, 205, 70, 48), _bg)
	_shape_rect(Rect2(x - 35, 205, 70, 48), c, false)
	_center(x, 220, load.id, 13, _ink)
	var value := _feeder_value(load)
	_center(x, 234, value, 10 if value.length() > 9 else 12, c)
	var rank := 1
	for other in _readings.feeders:
		if other.priority < load.priority or (other.priority == load.priority and String(other.id) < String(load.id)):
			rank += 1
	_center(x, 246, "P%02d%s" % [rank, " !" if load.unserved_kw > EPS else ""], 11, c if load.unserved_kw > EPS else _dim)

func _bank_x(id: String) -> float:
	return 75.0 if id == "BAT-A" else 885.0

func _draw_bank(bank: Dictionary, x: float) -> void:
	var bus_color := _bus_ink(bank.bus)
	var connected_color := bus_color if bank.connected else _dim
	var flow_color := _accent if absf(bank.storage_power_kw) > EPS else _dim
	_vertical_switch(x, BUS_Y, 221, bank.connected, bus_color, connected_color)
	_center(x + 33, 204, "CL" if bank.connected else "OP", 11, connected_color)
	_shape_rect(Rect2(x - 31, 221, 62, 20), connected_color, false)
	_center(x, 235, "INV/CHG", 10, connected_color)
	_line(Vector2(x, 241), Vector2(x, 262), connected_color)
	if bank.ac_charge_kw > EPS or bank.discharge_kw > EPS:
		_arrow(Vector2(x + 13, 249), Vector2.DOWN if bank.ac_charge_kw > EPS else Vector2.UP, _accent)
	_shape_rect(Rect2(x - 32, 262, 64, 25), _ink, false, 1.5)
	_shape_rect(Rect2(x - 8, 258, 16, 4), _ink)
	var gauge_start := _next_geometry.size()
	for i in range(10):
		var fill := clampf(_bar_fraction(bank.soc) * 10.0 - i, 0.0, 1.0)
		_shape_rect(Rect2(x - 28 + i * 5.7, 266, 4.5, 17), _frame, false)
		if fill > 0.0:
			_shape_rect(Rect2(x - 28 + i * 5.7, 266, 4.5 * fill, 17), flow_color if bank.soc > 0.1 else _warn)
	_record_gauge_span(str(bank.id), gauge_start, 10, Vector2(x - 28, 266), 5.7, 4.5, 17.0)
	_center(x, 305, bank.id, 14, _ink)
	_center(x, 327, "%.1f%%" % (bank.soc * 100.0), 20, _warn if bank.soc <= 0.1 else _ink)
	_center(x, 344, "%.1f/%.0f kWh" % [bank.stored_kwh, bank.capacity_kwh], 11, _dim)
	_center(x, 365, "%+.2f kW" % bank.storage_power_kw, 14, flow_color)
	_center(x, 381, bank.status, 11, flow_color)

func _draw_solar() -> void:
	var center := SOLAR_X
	var active: bool = _readings.solar_output_kw > EPS
	var dc_ink := _accent if active else _dim
	# DC charging paths are deliberately distinct from the AC bus paths.
	for bank in _readings.banks:
		var x := _bank_x(bank.id)
		var end := x + (32.0 if x < center else -32.0)
		var selected: bool = _readings.solar_target == bank.id
		var c := _accent if bank.solar_charge_kw > EPS else _dim
		_horizontal_switch(minf(end, center), maxf(end, center), 274, selected, c, c)
		if bank.solar_charge_kw > EPS:
			_arrow(Vector2((end + center) * 0.5 + (18.0 if end > center else -18.0), 265), Vector2.RIGHT if end > center else Vector2.LEFT, _accent)
		_center((end + center) * 0.5, 292, "%.2f kW DC" % bank.solar_charge_kw if selected else "DC OPEN", 11, c)
	var bank_target: bool = _readings.solar_target in ["BAT-A", "BAT-B"]
	_line(Vector2(center, 274), Vector2(center, 294), dc_ink if bank_target else _dim)
	_shape_background(Rect2(center - 57, 294, 114, 23), _bg)
	_shape_rect(Rect2(center - 57, 294, 114, 23), dc_ink, false)
	var local_pv: bool = _readings.solar_target.begins_with("AUX-")
	_center(center, 308, "PV > " + _readings.solar_target if local_pv else "PV %.2f kW" % _readings.solar_output_kw, 11 if local_pv else 12, dc_ink)
	_line(Vector2(center, 317), Vector2(center, 326), dc_ink)
	_line(Vector2(center - 82, 326), Vector2(center + 82, 326), dc_ink)
	for i in range(_readings.panels.size()):
		var panel: Dictionary = _readings.panels[i]
		var x := center + (i - 1) * 82.0
		var c := _warn if panel.status == "FAULT" else (_accent if panel.output_kw > EPS else _dim)
		_vertical_switch(x, 326, 348, panel.connected, dc_ink, c)
		_shape_rect(Rect2(x - 19, 348, 38, 24), c, false, 1.3)
		for j in range(1, 3):
			_line(Vector2(x - 19 + j * 38.0 / 3.0, 348), Vector2(x - 19 + j * 38.0 / 3.0, 372), c)
		_line(Vector2(x - 19, 360), Vector2(x + 19, 360), c)
		_center(x, 386, panel.id, 13, _ink)
		_center(x, 400, "%.2f kW" % panel.output_kw, 12, c)
		if panel.status != "PRODUCING":
			_center(x, 413, panel.status, 10, c)

# Build motion geometry only on telemetry refresh, never in the simulation.
# Each route is an ordered, nonzero delivered-power path. Bus segments show
# diagrammatic net transfer between the drawn taps, not physical AC current.
func _effect_geometry() -> Dictionary:
	var routes: Array[Dictionary] = []
	var pulses: Array[Dictionary] = []
	if _readings.is_empty():
		return {"routes": routes, "pulses": pulses}
	var taps := {"A": [], "B": []}
	for bus in ["A", "B"]:
		if _readings.buses[bus].energized:
			var left := 28.0 if bus == "A" else B_START
			var right := A_END if bus == "A" else B_END
			pulses.append({"kind": "line", "a": Vector2(left, BUS_Y), "b": Vector2(right, BUS_Y)})
	for item in _generator_layout():
		var unit: Dictionary = item.record
		var x: float = item.x
		if unit.running and unit.status == "RUNNING":
			pulses.append({"kind": "circle", "center": Vector2(x, 109), "radius": 13.0,
				"warning": unit.derated})
		if unit.connected and unit.output_kw > EPS:
			_add_flow(routes, unit.id, Vector2(x, 147), Vector2(x, BUS_Y), unit.output_kw)
			taps[unit.bus].append({"x": x, "kw": unit.output_kw})
	for item in _load_layout():
		var load: Dictionary = item.record
		var x: float = item.x
		if load.connected and load.served_kw > EPS:
			_add_flow(routes, load.id, Vector2(x, BUS_Y), Vector2(x, 205), load.served_kw)
			taps[load.bus].append({"x": x, "kw": -load.served_kw})
			pulses.append({"kind": "rect", "rect": Rect2(x - 35, 205, 70, 48)})
	for bank in _readings.banks:
		var x := _bank_x(bank.id)
		var ac_flow: float = bank.ac_charge_kw - bank.discharge_kw
		if bank.connected and absf(ac_flow) > EPS:
			_add_flow(routes, bank.id + "/AC", Vector2(x, BUS_Y), Vector2(x, 221), ac_flow)
			_add_flow(routes, bank.id + "/CONVERTER", Vector2(x, 241), Vector2(x, 262), ac_flow)
			taps[bank.bus].append({"x": x, "kw": -ac_flow})
			pulses.append({"kind": "rect", "rect": Rect2(x - 31, 221, 62, 20)})
		if absf(bank.storage_power_kw) > EPS:
			pulses.append({"kind": "rect", "rect": Rect2(x - 32, 262, 64, 25)})
		if _readings.solar_target == bank.id and bank.solar_charge_kw > EPS:
			var terminal := x + (32.0 if x < SOLAR_X else -32.0)
			_add_flow(routes, bank.id + "/DC", Vector2(SOLAR_X, 274), Vector2(terminal, 274), bank.solar_charge_kw)
	var aux: Dictionary = _readings.auxiliary
	for bus in ["A", "B"]:
		var x := 366.0 if bus == "A" else 586.0
		var edge := 406.0 if bus == "A" else 554.0
		var flow: float = aux.output_kw[bus] - (aux.charge_kw if aux.charge_feed == bus else 0.0)
		if absf(flow) > EPS:
			_add_flow(routes, "AUX-01/" + bus + "/DC", Vector2(edge, 92), Vector2(x, 92), flow)
			_add_flow(routes, "AUX-01/" + bus + "/AC", Vector2(x, 92), Vector2(x, BUS_Y), flow)
			taps[bus].append({"x": x, "kw": flow})
	for bus in ["A", "B"]:
		var x := 390.0 if bus == "A" else 570.0
		var charge: float = _readings.buses[bus].local_charge_kw
		if charge > EPS:
			_add_flow(routes, "LOCAL-AUX/" + bus, Vector2(x, BUS_Y), Vector2(x, 111), charge)
			taps[bus].append({"x": x, "kw": -charge})
	var tie: Dictionary = _readings.tie
	if tie.closed and absf(tie.power_kw) > EPS:
		_add_flow(routes, tie.id, Vector2(A_END, BUS_Y), Vector2(B_START, BUS_Y), tie.power_kw)
		taps[tie.from].append({"x": A_END, "kw": -tie.power_kw})
		taps[tie.to].append({"x": B_START, "kw": tie.power_kw})
	for bus in ["A", "B"]:
		# Sum reported injections from left to right along the drawn ideal bus.
		# No particles on a bus section without a net transfer.
		var entries: Array = taps[bus]
		entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.x < b.x)
		var net := 0.0
		for i in range(entries.size() - 1):
			net += float(entries[i].kw)
			_add_flow(routes, "BUS-" + bus + "/" + str(i),
				Vector2(entries[i].x, BUS_Y), Vector2(entries[i + 1].x, BUS_Y), net)
	for i in range(_readings.panels.size()):
		var panel: Dictionary = _readings.panels[i]
		var x := SOLAR_X + (i - 1) * 82.0
		if panel.connected and panel.output_kw > EPS:
			_add_flow(routes, panel.id, Vector2(x, 348), Vector2(x, 326), panel.output_kw)
			_add_flow(routes, panel.id + "/DC", Vector2(x, 326), Vector2(SOLAR_X, 326), panel.output_kw)
			pulses.append({"kind": "rect", "rect": Rect2(x - 19, 348, 38, 24)})
	if _readings.solar_output_kw > EPS:
		_add_flow(routes, "PV/INPUT", Vector2(SOLAR_X, 326), Vector2(SOLAR_X, 317), _readings.solar_output_kw)
		if _readings.solar_target in ["BAT-A", "BAT-B"]:
			_add_flow(routes, "PV/OUTPUT", Vector2(SOLAR_X, 294), Vector2(SOLAR_X, 274), _readings.solar_output_kw)
		pulses.append({"kind": "rect", "rect": Rect2(SOLAR_X - 57, 294, 114, 23)})
	return {"routes": routes, "pulses": pulses}

func _add_flow(routes: Array[Dictionary], id: String, a: Vector2, b: Vector2, signed_kw: float) -> void:
	if absf(signed_kw) <= EPS or a.is_equal_approx(b):
		return
	routes.append({"id": id, "from": a if signed_kw > 0.0 else b,
		"to": b if signed_kw > 0.0 else a, "kw": absf(signed_kw)})

func _draw_register() -> void:
	# One local register per bus, grouped with its own branch bays.
	_draw_bus_register("A", 160.0, not selected_id.is_empty())
	_draw_bus_register("B", 620.0, not selected_id.is_empty())
	_text(Vector2(160, 264), "DEL/REQ kW", 11, _dim)
	_right(Vector2(815, 264), "DEL/REQ kW", 11, _dim)

func _draw_bus_register(bus: String, x: float, compact: bool) -> void:
	var info: Dictionary = _readings.buses[bus]
	var state_color := _warn if info.unserved_kw > EPS else _bus_ink(bus)
	_line(Vector2(x, 306), Vector2(x + 195, 306), _frame)
	_text(Vector2(x, 320 if compact else 322), "BUS " + bus + "  [kW]", 13, _ink)
	if compact:
		_text(Vector2(x, 334), "GEN %.1f  SPARE %.1f" % [info.generation_kw, info.generation_headroom_kw], 11, _ink)
		_text(Vector2(x, 348), "D/R %.1f/%.1f  U %.1f" % [info.served_kw, info.demand_kw, info.unserved_kw], 11, state_color)
		return
	_text(Vector2(x, 344), "GENERATED", 11, _dim)
	_right(Vector2(x + 195, 344), "%.1f" % info.generation_kw, 14, _ink)
	_text(Vector2(x, 365), "DEL / REQ", 11, _dim)
	_right(Vector2(x + 195, 365), "%.1f/%.1f" % [info.served_kw, info.demand_kw], 13, state_color)
	_text(Vector2(x, 386), "LOCAL AC SPARE", 11, _dim)
	_right(Vector2(x + 195, 386), "%.1f" % info.generation_headroom_kw, 14, _ink)
	_text(Vector2(x, 406), "UNSERVED", 11, _dim)
	_right(Vector2(x + 195, 406), "%.1f" % info.unserved_kw, 14, _warn if info.unserved_kw > EPS else _dim)

func _record_gauge_span(id: String, start: int, count: int, origin: Vector2, pitch: float, width: float, height: float) -> void:
	if _collecting_static and gauge_geometry:
		_next_gauge_spans.append({"id": id, "start": start, "end": _next_geometry.size(), "count": count, "origin": origin, "pitch": pitch, "width": width, "height": height})

func _bar(rect: Rect2, fraction: float) -> void:
	var gauge_start := _next_geometry.size()
	var segment := rect.size.x / 24.0
	for i in range(24):
		var part := clampf(_bar_fraction(fraction) * 24.0 - i, 0.0, 1.0)
		var pos := rect.position + Vector2(i * segment, 0)
		_shape_rect(Rect2(pos, Vector2(segment - 2, rect.size.y)), _frame, false)
		if part > 0.0:
			_shape_rect(Rect2(pos, Vector2((segment - 2) * part, rect.size.y)), _accent if fraction > 0.1 else _warn)
	_record_gauge_span("DG-01 FUEL", gauge_start, 24, rect.position, segment, segment - 2.0, rect.size.y)

func _bus_ink(bus: String) -> Color:
	return _accent if _readings.buses[bus].energized else _dim

func _vertical_switch(x: float, top: float, bottom: float, closed: bool, before: Color, after: Color) -> void:
	var mid := (top + bottom) * 0.5
	var gap := minf(5.0, (bottom - top) * 0.3)
	_line(Vector2(x, top), Vector2(x, mid - gap), before)
	_line(Vector2(x, mid + gap), Vector2(x, bottom), after)
	_shape_circle(Vector2(x, mid - gap), 1.7, before)
	_shape_circle(Vector2(x, mid + gap), 1.7, after)
	_line(Vector2(x, mid - gap), Vector2(x if closed else x + 7, mid + gap), before)

func _horizontal_switch(left: float, right: float, y: float, closed: bool, before: Color, after: Color) -> void:
	var mid := (left + right) * 0.5
	_line(Vector2(left, y), Vector2(mid - 7, y), before)
	_line(Vector2(mid + 7, y), Vector2(right, y), after)
	_shape_circle(Vector2(mid - 7, y), 1.8, before)
	_shape_circle(Vector2(mid + 7, y), 1.8, after)
	_line(Vector2(mid - 7, y), Vector2(mid + 7, y if closed else y - 9), before)

func _arrow(point: Vector2, direction: Vector2, color: Color) -> void:
	var side := Vector2(-direction.y, direction.x)
	_shape_polygon(PackedVector2Array([point + direction * 5,
		point - direction * 4 + side * 3, point - direction * 4 - side * 3]), color)

func _line(a: Vector2, b: Vector2, color: Color, width: float = 1.2) -> void:
	if _collecting_static:
		_next_geometry.append(["line", a, b, color, width])
	else:
		_static_target.draw_line(a, b, color, width, true)

# Only these explicitly authored non-gauge backgrounds can be prepared
# in SHAPES. The source command remains exactly the ordinary native rect.
func _shape_background(rect: Rect2, color: Color) -> void:
	if _collecting_static and shape_factor == "shapes":
		_next_background_indices.append(_next_geometry.size())
	_shape_rect(rect, color)

func _shape_rect(rect: Rect2, color: Color, filled: bool = true, width: float = -1.0) -> void:
	if _collecting_static:
		_next_geometry.append(["rect", rect, color, filled, width])
	else:
		_static_target.draw_rect(rect, color, filled, width)

func _shape_circle(center: Vector2, radius: float, color: Color) -> void:
	if _collecting_static:
		_next_geometry.append(["circle", center, radius, color])
	else:
		_static_target.draw_circle(center, radius, color)

func _shape_arc(center: Vector2, radius: float, start: float, end: float, count: int, color: Color, width: float, aa: bool) -> void:
	if _collecting_static:
		_next_geometry.append(["arc", center, radius, start, end, count, color, width, aa])
	else:
		_static_target.draw_arc(center, radius, start, end, count, color, width, aa)

func _shape_polyline(points: PackedVector2Array, color: Color, width: float, aa: bool) -> void:
	if _collecting_static:
		_next_geometry.append(["polyline", points, color, width, aa])
	else:
		_static_target.draw_polyline(points, color, width, aa)

func _shape_polygon(points: PackedVector2Array, color: Color) -> void:
	if _collecting_static:
		_next_geometry.append(["polygon", points, color])
	else:
		_static_target.draw_colored_polygon(points, color)

func _text(pos: Vector2, value: String, font_size: int, color: Color) -> void:
	if _collecting_static:
		_next_text.append([pos, value, font_size, color])
	else:
		_static_target.draw_string(_font, pos, value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)

func _center(x: float, y: float, value: String, font_size: int, color: Color) -> void:
	var width := _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	_text(Vector2(x - width * 0.5, y), value, font_size, color)

func _right(pos: Vector2, value: String, font_size: int, color: Color) -> void:
	var width := _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	_text(pos - Vector2(width, 0), value, font_size, color)

# Retained open/closed glyphs and a stepped message. Visibility changes
# only at blink boundaries; no static schematic rebuild or model commands.
class TieFaultEffect:
	extends Control

	const STEP := 0.5
	const PERIOD := STEP * 2.0
	var palette_id := "amber"
	var phase := 0.0
	var _fault_active := false
	# Presentation-only latch; -1 forces the initial pose.
	var _applied_pose := -1
	var _layer: Node2D
	var _closed_blade: Node2D
	var _open_blade: Node2D
	var _message: Node2D

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_layer = Node2D.new()
		add_child(_layer)
		_closed_blade = Node2D.new()
		_closed_blade.position = Vector2(473, 166)
		_layer.add_child(_closed_blade)
		_closed_blade.draw.connect(_draw_blade.bind(_closed_blade, true))
		_open_blade = Node2D.new()
		_open_blade.position = Vector2(473, 166)
		_layer.add_child(_open_blade)
		_open_blade.draw.connect(_draw_blade.bind(_open_blade, false))
		_message = Node2D.new()
		_layer.add_child(_message)
		_message.draw.connect(_draw_message)
		resized.connect(_fit)
		visibility_changed.connect(_update_processing)
		_fit()
		_update_pose()
		_update_processing()

	func set_fault_active(value: bool) -> void:
		if value == _fault_active:
			return
		_fault_active = value
		phase = 0.0
		visible = value
		_update_pose()
		_update_processing()

	func _fit() -> void:
		var factor := minf(size.x / 960.0, size.y / 450.0)
		_layer.position = (size - Vector2(960, 450) * factor) * 0.5
		_layer.scale = Vector2.ONE * factor

	func _update_processing() -> void:
		set_process(_fault_active and is_visible_in_tree())

	func _process(delta: float) -> void:
		if not _fault_active or not is_visible_in_tree():
			return
		phase = fmod(phase + delta, PERIOD)
		_update_pose()

	func _update_pose() -> void:
		var closed := phase < STEP
		var pose := int(closed)
		if pose == _applied_pose:
			return
		_applied_pose = pose
		_closed_blade.visible = closed
		_open_blade.visible = not closed
		_message.self_modulate.a = 1.0 if closed else 0.45

	func _draw_blade(blade: Node2D, closed: bool) -> void:
		blade.draw_line(Vector2.ZERO, Vector2(14, 0 if closed else -9), Palettes.color(palette_id, "alert_warning"), 1.6, true)

	func _draw_message() -> void:
		var font := get_theme_default_font()
		var value := "POS MISMATCH"
		var width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
		_message.draw_string(font, Vector2(480 - width * 0.5, 157), value, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Palettes.color(palette_id, "alert_warning"))

# Retained outlines and batched transforms, independent of static text/geometry.
class FlowEffects:
	extends Control

	const VIRTUAL_SIZE := Vector2(960, 450)
	var palette_id := "amber"
	var geometry: Dictionary = {}
	var phase := 0.0
	var _halos: RetainedHalos
	var _particles: BatchedParticles
	var shared_resources: PresentationResources

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = true
		_halos = RetainedHalos.new()
		_halos.palette_id = palette_id
		add_child(_halos)
		_particles = BatchedParticles.new()
		_particles.shared_resources = shared_resources
		_particles.palette_id = palette_id
		add_child(_particles)
		resized.connect(_fit_layers)
		visibility_changed.connect(_update_processing)
		_fit_layers()
		_sync_layers()
		_update_processing()

	func configure(value: Dictionary) -> void:
		if value == geometry:
			return
		geometry = value
		_sync_layers()
		_update_processing()

	func _fit_layers() -> void:
		var factor := minf(size.x / VIRTUAL_SIZE.x, size.y / VIRTUAL_SIZE.y)
		var origin := (size - VIRTUAL_SIZE * factor) * 0.5
		for layer in [_halos, _particles]:
			layer.position = origin
			layer.scale = Vector2.ONE * factor

	func _sync_layers() -> void:
		if not is_instance_valid(_halos) or not is_instance_valid(_particles):
			return
		_halos.configure(geometry.get("pulses", []))
		_particles.configure(geometry.get("routes", []))
		_update_layers()

	func _update_layers() -> void:
		var breath := 0.5 + 0.5 * sin(phase * TAU / 2.5)
		_halos.self_modulate.a = lerpf(0.06, 0.24, breath)
		_particles.animate(phase)

	func _update_processing() -> void:
		set_process(is_visible_in_tree() and not geometry.is_empty()
			and (not geometry.routes.is_empty() or not geometry.pulses.is_empty()))

	func _process(delta: float) -> void:
		phase = fmod(phase + delta, 210.0)
		_update_layers()

# One retained drawing for the equipment outlines. The animation updates a
# single modulation value, rather than rebuilding arcs/lines every frame.
class RetainedHalos:
	extends Node2D
	var palette_id := "amber"
	var _symbols: Array = []
	func configure(symbols: Array) -> void:
		if symbols == _symbols:
			return
		_symbols = symbols
		queue_redraw()

	func _draw() -> void:
		var accent := Palettes.color(palette_id, "accent")
		var warning := Palettes.color(palette_id, "warning")
		for symbol in _symbols:
			var color := warning if symbol.get("warning", false) else accent
			match symbol.kind:
				"line":
					draw_line(symbol.a, symbol.b, Color(color, 1.0), 5.5, true)
				"circle":
					draw_arc(symbol.center, symbol.radius, 0.0, TAU, 32, Color(color, 1.0), 4.0, true)
				"rect":
					draw_rect(symbol.rect, Color(color, 1.0), false, 3.5)

# Two 2D instanced batches: a combined luminous tail, and its bright dot.
# Immutable textures are generated once per supported palette, no shaders or readbacks.
# Only transforms change per frame; clipped tail lengths remain exact.
class BatchedParticles:
	extends Node2D
	const SPEED := 52.0
	const SPACING := 42.0
	const TAIL_LENGTH := 6.0
	const TAIL_HEIGHT := 7.0
	const DOT_SIZE := 4.0
	# Only two fixed quad dimensions and four supported palettes are used.
	# MultiMeshes, transforms and instance buffers remain instrument-local.
	var shared_resources: PresentationResources
	var palette_id := "amber"
	var _routes: Array[Dictionary] = []
	var _route_key: Array = []
	var _tails: MultiMeshInstance2D
	var _dots: MultiMeshInstance2D
	var _tail_buffer := PackedFloat32Array()
	var _dot_buffer := PackedFloat32Array()
	var tail_count := 0
	var dot_count := 0

	func _ready() -> void:
		if shared_resources == null:
			shared_resources = PresentationResources.new()
		_tails = _make_batch(Vector2(1.0, TAIL_HEIGHT))
		_dots = _make_batch(Vector2(DOT_SIZE, DOT_SIZE))
		_update_textures()

	func _make_batch(dimensions: Vector2) -> MultiMeshInstance2D:
		var batch := MultiMeshInstance2D.new()
		if not shared_resources.particle_quads.has(dimensions):
			var quad := QuadMesh.new()
			quad.size = dimensions
			shared_resources.particle_quads[dimensions] = quad
		var instances := MultiMesh.new()
		instances.transform_format = MultiMesh.TRANSFORM_2D
		instances.mesh = shared_resources.particle_quads[dimensions]
		# The whole instrument is a conservative bound. Do not recalculate
		# instance bounds for moving particles every frame.
		instances.custom_aabb = AABB(Vector3(-16.0, -16.0, -1.0), Vector3(992.0, 482.0, 2.0))
		batch.multimesh = instances
		batch.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		add_child(batch)
		return batch

	func configure(routes: Array) -> void:
		var key: Array = []
		for route in routes:
			# Actual kW belongs to telemetry, not animation geometry.
			key.append([route.id, route.from, route.to])
		if key == _route_key:
			return
		_route_key = key
		_routes.clear()
		var capacity := 0
		for route in routes:
			var start: Vector2 = route.from
			var end: Vector2 = route.to
			var length := start.distance_to(end)
			if length <= 0.0:
				continue
			var direction := (end - start) / length
			_routes.append({"start": start, "length": length, "direction": direction,
				"side": direction.orthogonal(), "offset": float(posmod(String(route.id).hash(), 42))})
			capacity += floori((length + TAIL_LENGTH) / SPACING) + 1
		# Keep allocated buffers across topology changes. Grow geometrically
		# only when required; operating a switch must not churn GPU resources.
		var allocated := _tail_buffer.size() / 8
		if capacity > allocated:
			var next_capacity := maxi(32, allocated)
			while next_capacity < capacity:
				next_capacity *= 2
			_tails.multimesh.instance_count = next_capacity
			_dots.multimesh.instance_count = next_capacity
			_tail_buffer.resize(next_capacity * 8)
			_dot_buffer.resize(next_capacity * 8)
		_tails.multimesh.visible_instance_count = 0
		_dots.multimesh.visible_instance_count = 0
		tail_count = 0
		dot_count = 0

	func _update_textures() -> void:
		if shared_resources.particle_textures.has(palette_id):
			_tails.texture = shared_resources.particle_textures[palette_id][0]
			_dots.texture = shared_resources.particle_textures[palette_id][1]
			return
		var accent := Palettes.color(palette_id, "accent")
		var bright := Palettes.color(palette_id, "text_bright")
		# One cross-section encodes the original 5px translucent outer line
		# and 2px bright inner line using straight-alpha source-over blending.
		var tail := Image.create_empty(4, 56, false, Image.FORMAT_RGBA8)
		for y in range(tail.get_height()):
			var distance := absf((float(y) + 0.5) * TAIL_HEIGHT / tail.get_height() - TAIL_HEIGHT * 0.5)
			var outer := clampf(3.0 - distance, 0.0, 1.0)
			var inner := clampf(1.5 - distance, 0.0, 1.0)
			var color := Color(accent, 0.22 * outer).blend(Color(bright, 0.85 * inner))
			# Keep edge RGB valid under linear texture filtering.
			if color.a == 0.0:
				color = Color(accent, 0.0)
			for x in range(tail.get_width()):
				tail.set_pixel(x, y, color)
		_tails.texture = ImageTexture.create_from_image(tail)
		var dot := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
		for y in range(dot.get_height()):
			for x in range(dot.get_width()):
				var at := (Vector2(x, y) + Vector2(0.5, 0.5)) * (DOT_SIZE / dot.get_width()) - Vector2.ONE * DOT_SIZE * 0.5
				# The old circle was a filled 1.7px radius, without explicit AA.
				dot.set_pixel(x, y, Color(bright, 1.0 if at.length() <= 1.7 else 0.0))
		_dots.texture = ImageTexture.create_from_image(dot)
		shared_resources.particle_textures[palette_id] = [_tails.texture, _dots.texture]

	# Godot's 2D MultiMesh buffer layout is two padded rows of four floats.
	# x/y are basis columns, origin is the translated mesh center.
	static func _write_transform(buffer: PackedFloat32Array, index: int, x: Vector2, y: Vector2, origin: Vector2) -> void:
		var i := index * 8
		buffer[i] = x.x
		buffer[i + 1] = y.x
		buffer[i + 2] = 0.0
		buffer[i + 3] = origin.x
		buffer[i + 4] = x.y
		buffer[i + 5] = y.y
		buffer[i + 6] = 0.0
		buffer[i + 7] = origin.y

	func animate(phase: float) -> void:
		tail_count = 0
		dot_count = 0
		for route in _routes:
			var start: Vector2 = route.start
			var length: float = route.length
			var direction: Vector2 = route.direction
			var side: Vector2 = route.side
			var distance := fposmod(phase * SPEED + float(route.offset), SPACING)
			while distance <= length + TAIL_LENGTH:
				var tail := clampf(distance - TAIL_LENGTH, 0.0, length)
				var head := clampf(distance, 0.0, length)
				if head > tail:
					_write_transform(_tail_buffer, tail_count, direction * (head - tail), side, start + direction * ((tail + head) * 0.5))
					tail_count += 1
				if distance <= length:
					_write_transform(_dot_buffer, dot_count, Vector2.RIGHT, Vector2.DOWN, start + direction * distance)
					dot_count += 1
				distance += SPACING
		if _tail_buffer.is_empty():
			return
		if tail_count > 0:
			_tails.multimesh.buffer = _tail_buffer
		if dot_count > 0:
			_dots.multimesh.buffer = _dot_buffer
		_tails.multimesh.visible_instance_count = tail_count
		_dots.multimesh.visible_instance_count = dot_count
