extends RefCounted
## G3: frozen production COMMS opaque-prefix proof, not a production cache.
## The source controls remain in the root Window and retain their input.
const BACKING := 1 << 17
const REPLAY := 1 << 18

var root: Window
var child: SubViewport
var replay: Node2D
var mode := "A"
var error := ""
var wanted := 1
var resident := -1
var submitted := 0
var completed := 0
var fallbacks := 0
var pending := -1
var source_count := 0
var prefix_paths: Array[String] = []
var projection := Transform2D.IDENTITY
var original_root_mask := 0
var _applied_mode := ""
var _host: Control
var _source_roots: Array[CanvasItem] = []
var _source: Array[CanvasItem] = []
var _ancestors: Array[CanvasItem] = []
var _saved_masks: Dictionary = {}
var _signals: Array[Signal] = []
var _signal_callbacks: Array[Callable] = []
var track_reasons := false
var invalidation_reasons: Dictionary = {}
var _installed := false
var _structure_dirty := false
var _root_canvas_transform := Transform2D.IDENTITY

func _collect(node: Node, items: Array[CanvasItem]) -> bool:
	if node is CanvasLayer or node is Viewport or node is CanvasGroup:
		return false
	if node is CanvasItem:
		items.append(node as CanvasItem)
	for descendant in node.get_children():
		if not _collect(descendant,items):
			return false
	return true

func _watch(event: Signal, reason: String) -> void:
	var callback: Callable = invalidate.bind(reason) if track_reasons else invalidate
	event.connect(callback)
	_signals.append(event)
	_signal_callbacks.append(callback)

func invalidate(reason: String = "explicit") -> void:
	wanted += 1
	if track_reasons:
		invalidation_reasons[reason] = int(invalidation_reasons.get(reason,0))+1

func _tree_changed() -> void:
	if _installed:
		_structure_dirty = true

func _check_order(source_roots: Array[CanvasItem], ancestors: Array[CanvasItem]) -> String:
	# The only visible earlier siblings on these paths may be prefix roots.
	for source_root in source_roots:
		var node: Node = source_root
		while node != _host:
			var parent := node.get_parent()
			if parent == null or not parent is CanvasItem:
				return "Prefix is not on the original default canvas ancestry"
			for sibling in parent.get_children():
				if sibling == node:
					break
				if sibling is CanvasItem and sibling.is_visible_in_tree() and sibling not in source_roots and sibling != replay:
					return "Unexpected earlier visible sibling: " + str(sibling.get_path())
			if parent not in ancestors and parent not in source_roots:
				ancestors.append(parent as CanvasItem)
			node = parent
	return ""

func install(host: Control, app: Control) -> String:
	_host = host
	root = host.get_window()
	if root != host.get_viewport() or root.transparent_bg or root.use_hdr_2d or root.msaa_2d != Viewport.MSAA_DISABLED or root.snap_2d_transforms_to_pixel or root.snap_2d_vertices_to_pixel:
		return "Unsupported root viewport for opaque prefix"
	var shell: Control = app.shell
	var view: Control = app._communications
	_source_roots = [shell._background,shell.fascia,view._body_canvas]
	var all: Array[CanvasItem] = []
	if not _collect(host,all):
		return "Independent canvas/group/viewport in fixture"
	var order_error := _check_order(_source_roots,_ancestors)
	if not order_error.is_empty():
		return order_error
	for source_root in _source_roots:
		prefix_paths.append(str(source_root.get_path()))
		if not _collect(source_root,_source):
			return "Independent canvas/group in backing source"
	original_root_mask = root.canvas_cull_mask
	if (original_root_mask & 1) == 0:
		return "Default canvas layer excluded"
	for item in all:
		if (item.visibility_layer & (BACKING | REPLAY)) != 0:
			return "Reserved mask collision: " + str(item.get_path())
		if item.is_visible_in_tree() and (item.top_level or item.z_index < 0):
			return "Unsupported visible canvas order: " + str(item.get_path())
		if item in _source or item in _ancestors:
			if item.visibility_layer != 1 or item.z_index != 0 or item.top_level:
				return "Non-default source/ancestor mask or order: " + str(item.get_path())
		elif item.is_visible_in_tree() and item.show_behind_parent and item.get_parent() in _ancestors:
			return "Unexpected behind-parent paint on prefix ancestry: " + str(item.get_path())
	for item in _ancestors:
		_saved_masks[item] = item.visibility_layer
		item.visibility_layer |= BACKING
	for item in _source:
		_saved_masks[item] = item.visibility_layer
		item.visibility_layer = BACKING
	source_count = _source.size()
	projection = root.get_final_transform()
	_root_canvas_transform = root.canvas_transform
	child = SubViewport.new()
	child.name = "ResearchPrefixViewport"
	child.size = root.size
	child.size_2d_override = Vector2i.ZERO
	child.size_2d_override_stretch = false
	child.disable_3d = true
	child.gui_disable_input = true
	child.transparent_bg = false
	child.use_hdr_2d = root.use_hdr_2d
	child.msaa_2d = root.msaa_2d
	child.snap_2d_transforms_to_pixel = root.snap_2d_transforms_to_pixel
	child.snap_2d_vertices_to_pixel = root.snap_2d_vertices_to_pixel
	child.canvas_item_default_texture_filter = root.canvas_item_default_texture_filter
	child.canvas_item_default_texture_repeat = root.canvas_item_default_texture_repeat
	child.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	child.render_target_update_mode = SubViewport.UPDATE_DISABLED
	child.world_2d = root.find_world_2d()
	root.add_child(child)
	child.canvas_cull_mask = BACKING
	child.global_canvas_transform = projection
	child.canvas_transform = root.canvas_transform
	if child.find_world_2d() != root.find_world_2d() or child.size != root.size:
		return "Shared world or physical extent mismatch"
	for item in _source:
		var expected := projection * item.get_global_transform_with_canvas()
		var actual := child.get_final_transform() * child.canvas_transform * item.get_global_transform()
		if not actual.is_equal_approx(expected) or item.get_viewport() != root:
			return "Source projection or root ownership mismatch: " + str(item.get_path())
	replay = Node2D.new()
	replay.name = "ResearchPrefixReplay"
	replay.visibility_layer = REPLAY
	replay.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	shell.add_child(replay)
	shell.move_child(replay,0)
	replay.transform = (projection * shell.get_global_transform_with_canvas()).affine_inverse()
	replay.draw.connect(_draw_replay)
	_apply_mode("A")
	for item in _source:
		var source_name := str(item.get_path())
		_watch(item.draw,source_name+":draw")
		_watch(item.visibility_changed,source_name+":visibility")
		_watch(item.item_rect_changed,source_name+":rect")
	for item in _ancestors:
		var ancestor_name := str(item.get_path())
		_watch(item.item_rect_changed,ancestor_name+":rect")
		_watch(item.visibility_changed,ancestor_name+":visibility")
	host.get_tree().tree_changed.connect(_tree_changed)
	RenderingServer.frame_pre_draw.connect(_pre_draw)
	RenderingServer.frame_post_draw.connect(_post_draw)
	_installed = true
	return ""

func _draw_replay() -> void:
	replay.draw_texture_rect(child.get_texture(),Rect2(Vector2.ZERO,Vector2(child.size)),false)

func _apply_mode(next: String) -> void:
	if _applied_mode == next:
		return
	var mask := original_root_mask & ~(BACKING | REPLAY)
	if next == "A":
		mask |= BACKING
	elif next in ["C","R"]:
		mask |= REPLAY
	root.canvas_cull_mask = mask
	_applied_mode = next

func select(next: String) -> void:
	mode = next
	if next in ["A","O"]:
		resident = -1
		child.render_target_update_mode = SubViewport.UPDATE_DISABLED
	elif next in ["C","R"]:
		invalidate()

# A structural event is rare in the frozen trial. Reclassify only then;
# later foreground additions are harmless, newly unmasked prefix items aren't.
func _revalidate_structure() -> String:
	var actual_source: Array[CanvasItem] = []
	var actual_ancestors: Array[CanvasItem] = []
	for source_root in _source_roots:
		if not is_instance_valid(source_root) or not source_root.is_inside_tree() or not _collect(source_root,actual_source):
			return "Prefix source no longer valid"
	if actual_source != _source:
		return "Prefix source membership/order changed"
	var problem := _check_order(_source_roots,actual_ancestors)
	if not problem.is_empty():
		return problem
	if actual_ancestors != _ancestors:
		return "Prefix ancestry changed"
	var all: Array[CanvasItem] = []
	if not _collect(_host,all):
		return "Independent canvas/group appeared in fixture"
	for item in all:
		if item == replay:
			continue
		if item.is_visible_in_tree() and (item.top_level or item.z_index < 0):
			return "Unexpected visible canvas order: " + str(item.get_path())
		if item in _source:
			if item.visibility_layer != BACKING or item.z_index != 0 or item.top_level:
				return "Prefix source mask/order changed"
		elif item in _ancestors:
			if item.visibility_layer != (int(_saved_masks[item]) | BACKING) or item.z_index != 0 or item.top_level:
				return "Prefix ancestor mask/order changed"
		elif (item.visibility_layer & (BACKING | REPLAY)) != 0 or (item.is_visible_in_tree() and item.show_behind_parent and item.get_parent() in _ancestors):
			return "New foreground overlaps prefix boundary or uses reserved mask"
	return ""

func _pre_draw() -> void:
	if not _installed:
		return
	if root.size != child.size or not root.get_final_transform().is_equal_approx(projection) or not root.canvas_transform.is_equal_approx(_root_canvas_transform):
		error = "Prefix viewport projection changed"
	if _structure_dirty and error.is_empty():
		_structure_dirty = false
		error = _revalidate_structure()
	if not error.is_empty():
		if _applied_mode != "A":
			fallbacks += 1
		_apply_mode("A")
		child.render_target_update_mode = SubViewport.UPDATE_DISABLED
		resident = -1
		return
	_apply_mode(mode)
	if mode not in ["C","R"]:
		return
	if mode == "R":
		invalidate()
	if resident != wanted:
		pending = wanted
		submitted += 1
		# The server resets UPDATE_ONCE after rendering; the node property
		# is not authoritative. Explicitly request it on each miss.
		child.render_target_update_mode = SubViewport.UPDATE_ONCE

func _post_draw() -> void:
	if pending < 0:
		return
	completed += 1
	if pending == wanted and error.is_empty():
		resident = pending
	pending = -1

func counters(viewport: Viewport) -> Dictionary:
	return {
		"draws":viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
		"objects":viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS,Viewport.RENDER_INFO_OBJECTS_IN_FRAME),
		"primitives":viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS,Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)}

func whole_counters() -> Dictionary:
	return {
		"draws":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		"objects":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
		"primitives":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)}

func memory() -> Dictionary:
	return {
		"video":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED),
		"texture":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED),
		"buffer":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED)}

func counters_for_frame(updated: bool) -> Dictionary:
	# A skipped child retains its last viewport counters; do not count them.
	return {"root":counters(root),"child":counters(child) if updated else {"draws":0,"objects":0,"primitives":0},"whole":whole_counters(),"updated":updated}

func release() -> void:
	_installed = false
	if RenderingServer.frame_pre_draw.is_connected(_pre_draw):
		RenderingServer.frame_pre_draw.disconnect(_pre_draw)
	if RenderingServer.frame_post_draw.is_connected(_post_draw):
		RenderingServer.frame_post_draw.disconnect(_post_draw)
	if is_instance_valid(_host) and _host.is_inside_tree() and _host.get_tree().tree_changed.is_connected(_tree_changed):
		_host.get_tree().tree_changed.disconnect(_tree_changed)
	for i in range(_signals.size()):
		var event := _signals[i]
		var callback := _signal_callbacks[i]
		if not event.is_null() and event.is_connected(callback):
			event.disconnect(callback)
	_signals.clear()
	_signal_callbacks.clear()
	if is_instance_valid(replay):
		replay.hide()
		replay.free()
		replay = null
	for item in _saved_masks:
		if is_instance_valid(item):
			item.visibility_layer = int(_saved_masks[item])
	if not _saved_masks.is_empty() and is_instance_valid(root):
		root.canvas_cull_mask = original_root_mask
	_saved_masks.clear()
	if is_instance_valid(child):
		child.render_target_update_mode = SubViewport.UPDATE_DISABLED
		child.free()
		child = null
	_source_roots.clear()
	_source.clear()
	_ancestors.clear()
	resident = -1
	pending = -1
