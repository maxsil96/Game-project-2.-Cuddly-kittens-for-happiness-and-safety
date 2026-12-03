extends Node
## One lazily allocated, session-owned geometry target. An exclusive lease
## borrows it for the active instrument; no controls, telemetry or drawing
## callbacks survive release. Standalone instruments may own a local target.
var viewport: SubViewport
var surface: Control
var display: TextureRect
var bridge: Control
var _borrower: Control
var _generation := 0
var _completion: Callable
var _render_requested := false

func _ensure_viewport() -> void:
	if is_instance_valid(viewport):
		return
	viewport = SubViewport.new()
	viewport.name = "WorkspaceGeometry"
	viewport.disable_3d = true
	viewport.transparent_bg = true
	viewport.gui_disable_input = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	viewport.size_2d_override_stretch = true
	viewport.size = Vector2i(2, 2)
	add_child(viewport)

func owns(borrower: Control) -> bool:
	return is_instance_valid(_borrower) and _borrower == borrower

func acquire(borrower: Control, cached_draw: Callable, direct_draw: Callable) -> void:
	assert(_borrower == null, "Workspace geometry already leased")
	_ensure_viewport()
	_generation += 1
	_borrower = borrower
	surface = Control.new()
	surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport.add_child(surface)
	surface.draw.connect(cached_draw)
	# The old texture may still contain the last instrument's pixels.
	# Show fresh direct geometry until the new offscreen frame completes.
	bridge = Control.new()
	bridge.name = "InitialDirectGeometry"
	bridge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	borrower.add_child(bridge)
	bridge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bridge.draw.connect(direct_draw)
	display = TextureRect.new()
	display.name = "CachedWorkspaceGeometry"
	display.mouse_filter = Control.MOUSE_FILTER_IGNORE
	display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	display.stretch_mode = TextureRect.STRETCH_SCALE
	var material := CanvasItemMaterial.new()
	material.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	display.material = material
	display.texture = viewport.get_texture()
	display.hide()
	borrower.add_child(display)
	display.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func apply_size(borrower: Control, pixels: Vector2i, logical: Vector2i, surface_size: Vector2) -> bool:
	if not owns(borrower):
		return false
	var changed := viewport.size != pixels or viewport.size_2d_override != logical or surface.size != surface_size
	if viewport.size != pixels:
		viewport.size = pixels
	if viewport.size_2d_override != logical:
		viewport.size_2d_override = logical
	if surface.size != surface_size:
		surface.size = surface_size
	if changed:
		_cancel_completion()
		display.hide()
		bridge.show()
	return changed

func request_render(borrower: Control) -> void:
	if not owns(borrower):
		return
	surface.queue_redraw()
	if bridge.visible:
		_cancel_completion()
		_render_requested = true
		bridge.queue_redraw()
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

# Called only from the actual fresh cached surface draw callback, never
# from deferred command collection alone. No synchronous GPU wait/readback.
func mark_drawn(borrower: Control) -> void:
	if not owns(borrower) or not _render_requested or not bridge.visible or not borrower.is_visible_in_tree() or _completion.is_valid():
		return
	_completion = _finish_frame.bind(_generation)
	RenderingServer.frame_post_draw.connect(_completion, CONNECT_ONE_SHOT | CONNECT_DEFERRED)

func _finish_frame(generation: int) -> void:
	if generation != _generation or not _completion.is_valid():
		return
	_completion = Callable()
	if not _render_requested or not is_instance_valid(_borrower) or not _borrower.is_visible_in_tree():
		return
	_render_requested = false
	bridge.hide()
	display.show()

func _cancel_completion() -> void:
	if _completion.is_valid() and RenderingServer.frame_post_draw.is_connected(_completion):
		RenderingServer.frame_post_draw.disconnect(_completion)
	_completion = Callable()
	_render_requested = false
	# Also invalidate a completion already queued for deferred delivery.
	_generation += 1

func suspend(borrower: Control) -> void:
	if not owns(borrower):
		return
	_cancel_completion()
	if is_instance_valid(viewport):
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED

func release(borrower: Control) -> void:
	if not owns(borrower):
		return
	suspend(borrower)
	if is_instance_valid(display):
		display.hide()
		display.texture = null
	if is_instance_valid(bridge):
		bridge.hide()
		for connection in bridge.draw.get_connections():
			bridge.draw.disconnect(connection.callable)
	# Explicitly sever callbacks and remove the previous CanvasItem before
	# reuse. Also tolerate child teardown during application exit.
	if is_instance_valid(surface):
		for connection in surface.draw.get_connections():
			surface.draw.disconnect(connection.callable)
		if is_instance_valid(viewport) and surface.get_parent() == viewport:
			viewport.remove_child(surface)
		surface.queue_free()
	surface = null
	display = null
	bridge = null
	_borrower = null

func _exit_tree() -> void:
	_cancel_completion()
