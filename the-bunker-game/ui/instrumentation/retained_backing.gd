extends Node
## One optional opaque, ordered backing per Window. The presentation owner
## certifies paint-free ancestors and fixed paint order/resources; it calls
## invalidate before a paint change, and release before a structural change.
## This helper never owns the source painters, inputs or simulation.
const BACKING := 1 << 17
const REPLAY := 1 << 18
const RESERVED := BACKING | REPLAY
const OWNER_META := &"_retained_backing_owner"

var _window: Window
var _parent: CanvasItem
var _roots: Array[CanvasItem] = []
var _sources: Array[CanvasItem] = []
var _ancestors: Array[CanvasItem] = []
var _clipped_ancestors: Dictionary = {}
var _early_hidden: Array[CanvasItem] = []
var _ready_source: Callable
var _child: SubViewport
var _replay: Node2D
var _saved_masks: Dictionary = {}
var _owned_masks: Dictionary = {}
var _original_mask := 0
var _expected_reserved := 0
var _projection := Transform2D.IDENTITY
var _canvas_transform := Transform2D.IDENTITY
var _parent_projection := Transform2D.IDENTITY
var _root_projections: Array[Transform2D] = []
var _world: World2D
var _extent := Vector2i.ZERO
var _target := RID()
var _settings: Array = []
var _connections: Array[Array] = []
var _lease := 0
var _attached := false
var _structure_dirty := false
var _replay_ready := false
var _wanted := 0
var _resident := -1
var _pending := -1
var _reason := "native"
var _requests := 0
var _confirmed := 0
var _hits := 0
var _fallbacks := 0

func status() -> Dictionary:
	return {"attached":_attached,"lease":_lease,"reason":_reason,"generation":_wanted,"resident":_resident,
		"pending":_pending,"requests":_requests,"confirmed":_confirmed,"hits":_hits,"fallbacks":_fallbacks,
		"replaying":_attached and _expected_reserved == REPLAY,"source_items":_sources.size(),"size":_extent}

func _connect(event: Signal, callback: Callable) -> void:
	event.connect(callback)
	_connections.append([event,callback])

func _owner_ready() -> bool:
	return _ready_source.is_valid() and bool(_ready_source.call())

func _viewport_settings() -> Array:
	return [_window.transparent_bg,_window.use_hdr_2d,_window.msaa_2d,
		_window.snap_2d_transforms_to_pixel,_window.snap_2d_vertices_to_pixel,
		_window.canvas_item_default_texture_filter,_window.canvas_item_default_texture_repeat]

func _neutral_ancestor(item: CanvasItem) -> bool:
	return item.modulate == Color.WHITE and item.self_modulate == Color.WHITE and item.material == null and not item.use_parent_material and not item.top_level and item.z_index == 0 and not item.y_sort_enabled and not item.show_behind_parent and item.clip_children == CanvasItem.CLIP_CHILDREN_DISABLED and (not item is Control or not item.clip_contents or (_parent != item and _parent.is_ancestor_of(item)))

func _collect_source(node: Node, result: Array[CanvasItem]) -> bool:
	# A non-CanvasItem in this branch would break inherited canvas culling.
	if not node is CanvasItem or node is CanvasGroup:
		return false
	result.append(node as CanvasItem)
	for descendant in node.get_children():
		if not _collect_source(descendant,result):
			return false
	return true

func _ground_opaque() -> bool:
	if _roots.is_empty() or not is_instance_valid(_roots[0]) or not _roots[0] is ColorRect:
		return false
	var ground: ColorRect = _roots[0]
	if not ground.is_visible_in_tree() or ground.color.a != 1.0 or ground.modulate != Color.WHITE or ground.self_modulate != Color.WHITE:
		return false
	var t := _projection * ground.get_global_transform_with_canvas()
	if not is_zero_approx(t.x.y) or not is_zero_approx(t.y.x) or t.x.x <= 0.0 or t.y.y <= 0.0:
		return false
	var rect: Rect2 = t * Rect2(Vector2.ZERO,ground.size)
	return rect.grow(0.01).encloses(Rect2(Vector2.ZERO,Vector2(_extent)))

func _scan(node: Node, plan: Dictionary, owned: bool) -> String:
	# Inspect the entire participating window, not merely the page subtree.
	# Only our own disabled/hidden resources are exempted.
	if node == _child or node == _replay:
		return ""
	if node is Viewport or node is CanvasLayer or node is CanvasGroup:
		return "Independent viewport/canvas/group in window"
	if node is CanvasItem:
		var item := node as CanvasItem
		var source: bool = item in plan.sources
		var ancestor: bool = item in plan.ancestors
		var visible := item.is_visible_in_tree()
		var expected := 1
		if owned:
			if source:
				expected = BACKING
			elif ancestor:
				expected = 1 | BACKING
		if source or ancestor:
			if item.visibility_layer != expected or item.top_level or item.z_index != 0 or item.y_sort_enabled or item.get_viewport() != _window or item.get_canvas() != _world.canvas:
				return "Unsupported source/ancestor mask, order or canvas: "+str(item.get_path())
			if item.material != null or item.use_parent_material:
				return "Unsupported source material: "+str(item.get_path())
			if ancestor and not _neutral_ancestor(item):
				return "Non-neutral common ancestor: "+str(item.get_path())
			if item in _roots:
				if item.show_behind_parent or not visible:
					return "Hidden or behind-parent prefix root"
				plan.seen.append(item)
		else:
			if (item.visibility_layer & RESERVED) != 0:
				return "Reserved visibility bit collision: "+str(item.get_path())
			# Reject property configurations which could cross the prefix,
			# including hidden items with unsafe order that later appear.
			if item.top_level or item.z_index < 0 or item.y_sort_enabled or (item.show_behind_parent and item.get_parent() in plan.ancestors):
				return "Unproven foreground order: "+str(item.get_path())
			if plan.seen.size() < _roots.size():
				if visible:
					return "Visible paint before end of prefix: "+str(item.get_path())
				plan.early.append(item)
	for descendant in node.get_children():
		var problem := _scan(descendant,plan,owned)
		if not problem.is_empty():
			return problem
	return ""

func _inspect(owned: bool) -> Dictionary:
	var sources: Array[CanvasItem] = []
	var ancestors: Array[CanvasItem] = []
	for source_root in _roots:
		if not is_instance_valid(source_root) or not source_root.is_inside_tree() or source_root.is_queued_for_deletion() or source_root in sources or not _collect_source(source_root,sources):
			return {"error":"Invalid or overlapping source roots"}
		var parent := source_root.get_parent()
		while parent != _window:
			if not is_instance_valid(parent) or not parent is CanvasItem or parent in sources:
				return {"error":"Source is not on a continuous original canvas ancestry"}
			if parent not in ancestors:
				ancestors.append(parent as CanvasItem)
			parent = parent.get_parent()
	for item in ancestors:
		if item in sources:
			return {"error":"Overlapping source and common ancestor"}
	if _parent not in ancestors:
		return {"error":"Replay parent must be a neutral prefix ancestor"}
	# Replay is the first child of its parent. Require that parent to
	# contain every source root, with no preceding independent paint.
	for source_root in _roots:
		if not _parent.is_ancestor_of(source_root):
			return {"error":"Replay parent does not contain entire prefix"}
	var plan := {"sources":sources,"ancestors":ancestors,"seen":[],"early":[]}
	for node in _window.get_children():
		var problem := _scan(node,plan,owned)
		if not problem.is_empty():
			return {"error":problem}
	if plan.seen != _roots:
		return {"error":"Source roots are not in declared paint order"}
	if not _ground_opaque():
		return {"error":"Prefix does not start with a full opaque ground"}
	plan["error"] = ""
	return plan

## Caller certifies that common ancestors do not paint, all included
## resources are stable or explicitly invalidated, and readiness is pure.
## Call after a coherent native frame; attach does not delay input.
func attach(window: Window, replay_parent: CanvasItem, roots: Array[CanvasItem], readiness: Callable) -> String:
	if _attached:
		return "Release the current attachment before attaching"
	_reason = "native"
	if not is_inside_tree() or not is_instance_valid(window) or not is_instance_valid(replay_parent) or not window.is_inside_tree() or get_window() != window or window.has_meta(OWNER_META):
		return "Window unavailable or already owned"
	if roots.is_empty() or not readiness.is_valid() or not bool(readiness.call()):
		return "Source not ready"
	if window.size.x <= 1 or window.size.y <= 1 or window.transparent_bg or window.use_hdr_2d or window.msaa_2d != Viewport.MSAA_DISABLED or window.snap_2d_transforms_to_pixel or window.snap_2d_vertices_to_pixel or (window.canvas_cull_mask & 1) == 0:
		return "Unsupported root viewport"
	_window = window
	_parent = replay_parent
	_roots.assign(roots)
	_ready_source = readiness
	_world = window.find_world_2d()
	_extent = window.size
	_projection = window.get_final_transform()
	_canvas_transform = window.canvas_transform
	_parent_projection = _projection * replay_parent.get_global_transform_with_canvas()
	_settings = _viewport_settings()
	if is_zero_approx(_parent_projection.determinant()):
		return _reject("Singular replay projection")
	var plan := _inspect(false)
	if not str(plan.error).is_empty():
		return _reject(plan.error)
	_sources.assign(plan.sources)
	_ancestors.assign(plan.ancestors)
	# A paint-free descendant of the replay parent can clip its own
	# original children. Shared canvas, identical extent/projection and
	# preserved ancestor masks retain the renderer's original clip rect.
	# Never allow a clip on the full-frame replay parent or above it.
	_clipped_ancestors.clear()
	for item in _ancestors:
		if item is Control and item.clip_contents:
			_clipped_ancestors[item] = [item.size,item.get_global_transform_with_canvas()]
	_early_hidden.assign(plan.early)
	_root_projections.clear()
	for source_root in _roots:
		_root_projections.append(_projection * source_root.get_global_transform_with_canvas())
	_original_mask = window.canvas_cull_mask
	_lease += 1
	_window.set_meta(OWNER_META,get_instance_id())
	# Allocation/projection checks precede any original item mask edits.
	_child = SubViewport.new()
	_child.name = "RetainedBackingViewport"
	_child.size = _extent
	_child.size_2d_override = Vector2i.ZERO
	_child.size_2d_override_stretch = false
	_child.disable_3d = true
	_child.gui_disable_input = true
	_child.transparent_bg = false
	_child.canvas_item_default_texture_filter = window.canvas_item_default_texture_filter
	_child.canvas_item_default_texture_repeat = window.canvas_item_default_texture_repeat
	_child.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_child.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_child.world_2d = _world
	window.add_child(_child)
	_child.canvas_cull_mask = BACKING
	_child.global_canvas_transform = _projection
	_child.canvas_transform = _canvas_transform
	if not _child.is_inside_tree() or _child.find_world_2d() != _world or _child.size != _extent:
		return _reject("Shared world or physical extent mismatch")
	for item in _sources:
		var expected := _projection * item.get_global_transform_with_canvas()
		var actual := _child.get_final_transform()*_child.canvas_transform*item.get_global_transform()
		if not actual.is_equal_approx(expected):
			return _reject("Source projection mismatch: "+str(item.get_path()))
	_replay = Node2D.new()
	_replay.name = "RetainedBackingReplay"
	_replay.visibility_layer = REPLAY
	_replay.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_replay.transform = _parent_projection.affine_inverse()
	_replay.hide()
	_parent.add_child(_replay)
	_parent.move_child(_replay,0)
	if not _replay.is_inside_tree():
		return _reject("Replay could not attach")
	if not _owner_ready():
		return _reject("Readiness changed during allocation")
	# Commit both sets of owned bits as a single main-thread transaction.
	for item in _ancestors:
		_saved_masks[item] = item.visibility_layer
		item.visibility_layer |= BACKING
		_owned_masks[item] = item.visibility_layer
	for item in _sources:
		_saved_masks[item] = item.visibility_layer
		item.visibility_layer = BACKING
		_owned_masks[item] = BACKING
	_attached = true
	_set_root_mode(BACKING)
	_wanted = 1
	_resident = -1
	_pending = -1
	_replay_ready = false
	_structure_dirty = false
	_requests = 0
	_confirmed = 0
	_hits = 0
	_fallbacks = 0
	_connect(_replay.draw,_draw_replay.bind(_lease))
	for item in _sources:
		_connect(item.draw,_source_draw.bind(_lease))
		_connect(item.visibility_changed,_structure_event.bind(_lease))
		_connect(item.item_rect_changed,_layout_event.bind(_lease))
		_connect(item.tree_exiting,_departed.bind(_lease))
	for item in _ancestors:
		_connect(item.visibility_changed,_structure_event.bind(_lease))
		_connect(item.item_rect_changed,_layout_event.bind(_lease))
		_connect(item.tree_exiting,_departed.bind(_lease))
	for item in _early_hidden:
		_connect(item.visibility_changed,_structure_event.bind(_lease))
	_connect(window.size_changed,_layout_event.bind(_lease))
	_connect(window.visibility_changed,_departed.bind(_lease))
	_connect(get_tree().tree_changed,_tree_event.bind(_lease))
	_connect(RenderingServer.frame_pre_draw,_pre_draw.bind(_lease))
	_connect(RenderingServer.frame_post_draw,_post_draw.bind(_lease))
	_replay.show()
	_reason = "awaiting capture"
	if not _owner_ready():
		return _reject("Readiness changed during mask commit")
	return ""

func _reject(problem: String) -> String:
	release(problem)
	return problem

func _set_root_mode(bits: int) -> void:
	if not is_instance_valid(_window):
		return
	if (_window.canvas_cull_mask & RESERVED) != bits:
		_window.canvas_cull_mask = (_window.canvas_cull_mask & ~RESERVED) | bits
	_expected_reserved = bits

func _live(id: int) -> bool:
	return _attached and id == _lease

## Explicit paint generation. Layout, order and resource ownership changes
## require release/rebind by the page owner, not simply a redraw.
func invalidate(reason: String = "paint changed") -> void:
	if not _attached:
		return
	if not is_instance_valid(_window) or (_window.canvas_cull_mask & RESERVED) != _expected_reserved:
		_fallback("Root mask conflict during invalidation")
		return
	_wanted += 1
	_resident = -1
	_reason = reason
	_set_root_mode(BACKING)

func _source_draw(id: int) -> void:
	if _live(id):
		invalidate("source redraw")

func _tree_event(id: int) -> void:
	if _live(id):
		_structure_dirty = true

func _structure_event(id: int) -> void:
	if _live(id):
		_structure_dirty = true
		invalidate("source/early visibility")

func _layout_event(id: int) -> void:
	if _live(id):
		# Explicit owner can reacquire once layout is coherent.
		_fallback("layout changed")

func _departed(id: int) -> void:
	if _live(id):
		_fallback("source/window departed")

func _draw_replay(id: int) -> void:
	if _live(id) and is_instance_valid(_child):
		_replay.draw_texture_rect(_child.get_texture(),Rect2(Vector2.ZERO,Vector2(_extent)),false)
		_replay_ready = true

func _guard() -> String:
	if not is_instance_valid(_window) or not is_instance_valid(_parent) or not is_instance_valid(_child) or not is_instance_valid(_replay):
		return "Attachment owner or target lost"
	if not _window.visible or _window.mode == Window.MODE_MINIMIZED or not _parent.is_visible_in_tree() or not _owner_ready():
		return "Source not visible/ready"
	if _window.get_meta(OWNER_META,0) != get_instance_id() or (_window.canvas_cull_mask & RESERVED) != _expected_reserved or (_window.canvas_cull_mask & 1) == 0:
		return "Root mask/lease conflict"
	if _window.size != _extent or _window.find_world_2d() != _world or _window.get_final_transform() != _projection or _window.canvas_transform != _canvas_transform or _viewport_settings() != _settings or _projection*_parent.get_global_transform_with_canvas() != _parent_projection:
		return "Root/shell projection or settings changed"
	if _child.size != _extent or _child.find_world_2d() != _world or _child.canvas_cull_mask != BACKING or _child.global_canvas_transform != _projection or _child.canvas_transform != _canvas_transform or _replay.visibility_layer != REPLAY:
		return "Owned viewport/replay configuration changed"
	if not _neutral_ancestor(_parent):
		return "Replay parent no longer neutral"
	# Check the bounded ancestry, not the live foreground tree. Clip
	# property changes need not generate a source draw or rect signal.
	for item in _ancestors:
		if not is_instance_valid(item):
			return "Source ancestor lost"
		if item is Control:
			if item.clip_contents != _clipped_ancestors.has(item):
				return "Source ancestor clipping changed"
			if item.clip_contents and [item.size,item.get_global_transform_with_canvas()] != _clipped_ancestors[item]:
				return "Source ancestor clip rect changed"
	for i in range(_roots.size()):
		var item := _roots[i]
		if not is_instance_valid(item) or not item.is_visible_in_tree() or _projection*item.get_global_transform_with_canvas() != _root_projections[i]:
			return "Source root projection or visibility changed"
	# Small, fixed membership check, not a per-frame tree walk. Other
	# property changes are governed by the explicit owner contract.
	for item in _owned_masks:
		if not is_instance_valid(item) or item.is_queued_for_deletion() or item.visibility_layer != int(_owned_masks[item]):
			return "Owned item mask or membership changed"
	return ""

func _pre_draw(id: int) -> void:
	if not _live(id):
		return
	var problem := _guard()
	if not problem.is_empty():
		_fallback(problem)
		return
	if _structure_dirty:
		_structure_dirty = false
		var plan := _inspect(true)
		if not str(plan.error).is_empty() or plan.sources != _sources or plan.ancestors != _ancestors or plan.early != _early_hidden:
			_fallback("Prefix membership/order changed: "+str(plan.error))
			return
	if _resident == _wanted and _replay_ready:
		_set_root_mode(REPLAY)
		_hits += 1
		return
	_set_root_mode(BACKING)
	if not _replay_ready or _pending >= 0:
		return
	if not _ground_opaque():
		_fallback("Opaque ground changed")
		return
	_target = RenderingServer.viewport_get_render_target(_child.get_viewport_rid())
	if not _target.is_valid():
		_fallback("Invalid capture target")
		return
	_pending = _wanted
	_requests += 1
	# Keep the root native on a miss. Never display an image whose capture
	# is unconfirmed. UPDATE_ONCE is reissued explicitly on every request.
	_child.render_target_update_mode = SubViewport.UPDATE_ONCE

func _post_draw(id: int) -> void:
	if not _live(id) or _pending < 0:
		return
	var generation := _pending
	_pending = -1
	var problem := _guard()
	if not problem.is_empty():
		_fallback(problem)
		return
	var rid := _child.get_viewport_rid()
	# In pinned 4.7.2 the server resets ONCE only after processing that
	# target; the SubViewport node property does not reflect this reset.
	# Query only on a miss, never on a steady hit. This proves submission,
	# not GPU completion. Native remains visible throughout this frame.
	if RenderingServer.viewport_get_update_mode(rid) != RenderingServer.VIEWPORT_UPDATE_DISABLED or RenderingServer.viewport_get_render_target(rid) != _target or _child.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME) <= 0:
		_fallback("Capture not acknowledged by renderer")
		return
	_confirmed += 1
	if generation == _wanted and not _structure_dirty:
		_resident = generation
		_reason = "resident"
	else:
		_resident = -1
		_reason = "superseded capture"

func _fallback(reason: String) -> void:
	_fallbacks += 1
	release(reason)

func release(reason: String = "native") -> void:
	# Invalidate the lease before any callback caused by teardown. Restore
	# native source masks synchronously; destruction may be end-of-frame.
	_attached = false
	_lease += 1
	for pair in _connections:
		var event: Signal = pair[0]
		var callback: Callable = pair[1]
		if not event.is_null() and event.is_connected(callback):
			event.disconnect(callback)
	_connections.clear()
	if is_instance_valid(_replay):
		_replay.hide()
		_replay.queue_free()
	_replay = null
	if is_instance_valid(_child):
		_child.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_child.queue_free()
	_child = null
	for item in _saved_masks:
		if is_instance_valid(item):
			# Preserve unrelated externally owned bits.
			item.visibility_layer = (item.visibility_layer & ~(RESERVED|1)) | (int(_saved_masks[item]) & (RESERVED|1))
	var owned := not _saved_masks.is_empty()
	_saved_masks.clear()
	_owned_masks.clear()
	if is_instance_valid(_window):
		if owned or _window.get_meta(OWNER_META,0) == get_instance_id():
			_window.canvas_cull_mask = (_window.canvas_cull_mask & ~RESERVED) | (_original_mask & RESERVED)
		if _window.get_meta(OWNER_META,0) == get_instance_id():
			_window.remove_meta(OWNER_META)
	_roots.clear()
	_sources.clear()
	_ancestors.clear()
	_clipped_ancestors.clear()
	_early_hidden.clear()
	_root_projections.clear()
	_ready_source = Callable()
	_window = null
	_parent = null
	_world = null
	_extent = Vector2i.ZERO
	_target = RID()
	_pending = -1
	_resident = -1
	_replay_ready = false
	_structure_dirty = false
	_expected_reserved = 0
	_reason = reason

func _exit_tree() -> void:
	release("owner exit")
