extends Node
## Active instrument backing policy (COMMS and Electrical).
## The generic helper owns the one target. The original filename is retained
## for compatibility with the accepted diagnostics.
## No alternative painter, input handler or simulation state.
const Backing = preload("res://ui/instrumentation/retained_backing.gd")
var _app: Control
var _view: Control
var _shell: Control
var _bake: Node
var _instrument := ""
var _helper: Backing
var _requested := false
var _epoch := 0
var _waiting := false
var _post_callback := Callable()
var _connections: Array[Array] = []
var _reason := "native"
var _attempts := 0
var _backend_ok := false
var _driver := ""
var _platform := ""
var _arm64 := false
var _portability_probe := false

func configure(app: Control) -> void:
	_app = app
	_driver = RenderingServer.get_current_rendering_driver_name()
	_platform = OS.get_name()
	_arm64 = OS.has_feature("arm64")
	_backend_ok = DisplayServer.get_name() != "headless" and not Engine.is_embedded_in_editor() and RenderingServer.get_current_rendering_method() == "gl_compatibility"
	# Only the standalone benchmark host may admit uncertified targets.
	# Normal game B / --retained-backing remains laptop-only until P5 review.
	var parent_script: Script = app.get_parent().get_script() if app.get_parent() != null else null
	_portability_probe = parent_script != null and parent_script.resource_path == "res://tests/shared_graphics_compare.gd" and OS.get_cmdline_user_args().has("--retained-portability-compare")
	_helper = Backing.new()
	add_child(_helper)

# Pure target classification also used by headless policy tests. Do not
# infer approval from a driver alone or from a logical viewport dimension.
static func portability_target(driver: String, extent: Vector2i, platform: String, arm64: bool) -> String:
	if driver == "opengl3" and extent == Vector2i(2560,1440) and platform == "Windows":
		return "desktop"
	if driver == "opengl3_es" and extent == Vector2i(1024,600) and platform == "Linux" and arm64:
		return "cyberdeck"
	return ""

static func target_geometry_supported(driver: String, extent: Vector2i, mode: int, platform: String, arm64: bool, portability_probe: bool = false) -> bool:
	if mode not in [Window.MODE_FULLSCREEN,Window.MODE_EXCLUSIVE_FULLSCREEN]:
		return false
	if driver == "opengl3_angle" and extent == Vector2i(1366,768):
		return true
	return portability_probe and not portability_target(driver,extent,platform,arm64).is_empty()

static func target_supported(window: Window, portability_probe: bool = false) -> bool:
	return DisplayServer.get_name() != "headless" and not Engine.is_embedded_in_editor() and RenderingServer.get_current_rendering_method() == "gl_compatibility" and target_geometry_supported(RenderingServer.get_current_rendering_driver_name(),window.size,window.mode,OS.get_name(),OS.has_feature("arm64"),portability_probe)

func set_requested(enabled: bool) -> void:
	_requested = enabled
	if not enabled:
		_suspend("disabled")
	else:
		_schedule()

func _connect(event: Signal, callback: Callable) -> void:
	event.connect(callback)
	_connections.append([event,callback])

func bind_view(view: Control, shell: Control, bake: Node, instrument: String = "communications") -> void:
	unbind_view()
	_instrument = instrument
	_view = view
	_shell = shell
	_bake = bake
	_connect(view.backing_paint_changed,_paint_changed)
	_connect(view.backing_structure_changing,_structure_changing)
	_connect(shell.backing_paint_changed,_paint_changed)
	_connect(shell.backing_structure_changing,_structure_changing)
	_connect(view.visibility_changed,_structure_visibility)
	_connect(view.tree_exiting,unbind_view)
	_connect(view.get_window().size_changed,_window_changed)
	_schedule()

func unbind_view() -> void:
	_suspend("page departure")
	for pair in _connections:
		var event: Signal = pair[0]
		var callback: Callable = pair[1]
		if not event.is_null() and event.is_connected(callback):
			event.disconnect(callback)
	_connections.clear()
	_view = null
	_shell = null
	_bake = null
	_instrument = ""

func _eligible() -> bool:
	if not (_requested and is_instance_valid(_app) and _app.is_inside_tree() and is_instance_valid(_view) and _view.is_inside_tree() and _view.is_visible_in_tree() and is_instance_valid(_shell) and _app.page == _instrument and _app._graphics_isolation == null and _app._profile_capture == null and not _app._profile_benchmark.running and _backend_ok and target_geometry_supported(_driver,_app.get_window().size,_app.get_window().mode,_platform,_arm64,_portability_probe)):
		return false
	match _instrument:
		"communications":
			return _app._communications == _view and _view.authored_radios and _view._static_capture_group.is_empty()
		"electrical":
			return _app._electrical_overview == _view and _view._has_layered_geometry() and not _view._readings.is_empty()
	return false

# Initial settling only: cap/matrix foreground changes must never force
# detachment on a steady backing. Structural source swaps signal separately.
func _ready_to_capture() -> bool:
	if not _eligible() or _shell._fascia_layout_pending or _shell._baked_refresh_pending:
		return false
	if _instrument == "electrical":
		return _view.backing_capture_ready()
	return not _view._bank_refresh_pending and _view._static_capture_group.is_empty() and (not is_instance_valid(_bake) or not _bake._pending)

func _cancel_wait() -> void:
	_epoch += 1
	_waiting = false
	if _post_callback.is_valid() and RenderingServer.frame_post_draw.is_connected(_post_callback):
		RenderingServer.frame_post_draw.disconnect(_post_callback)
	_post_callback = Callable()

func _suspend(reason: String) -> void:
	_cancel_wait()
	if is_instance_valid(_helper):
		_helper.release(reason)
	_reason = reason

func _schedule() -> void:
	if _waiting or not _eligible() or _helper.status().attached:
		return
	_waiting = true
	_post_callback = _native_frame.bind(_epoch)
	RenderingServer.frame_post_draw.connect(_post_callback,CONNECT_ONE_SHOT)

func _native_frame(epoch: int) -> void:
	if epoch == _epoch:
		_post_callback = Callable()
		_try_attach.call_deferred(epoch)

func _try_attach(epoch: int) -> void:
	if epoch != _epoch:
		return
	_waiting = false
	if not _eligible():
		return
	if not _ready_to_capture():
		_schedule()
		return
	# Wait until the helper's queued teardown has actually left the tree.
	for item in _app.get_window().get_children():
		if item.is_queued_for_deletion():
			_schedule()
			return
	var roots: Array[CanvasItem] = [_shell._background,_shell.fascia]
	if _instrument == "electrical":
		roots.append_array(_view.backing_geometry_roots())
	else:
		roots.append(_view._body_canvas)
	_attempts += 1
	var problem := _helper.attach(_app.get_window(),_shell,roots,_eligible)
	_reason = "attached" if problem.is_empty() else problem
	# Do not spin on structural failures. A new explicit layout/skin event,
	# re-entry or the user's diagnostic toggle can rearm the path.

func _paint_changed(reason: String) -> void:
	if is_instance_valid(_helper):
		_helper.invalidate(reason)

func _structure_changing(reason: String) -> void:
	_suspend(reason)
	_schedule()

func _structure_visibility() -> void:
	_structure_changing("view visibility")

func _window_changed() -> void:
	_structure_changing("window geometry")

func status() -> Dictionary:
	var result := _helper.status() if is_instance_valid(_helper) else {}
	result["instrument"] = _instrument
	result["requested"] = _requested
	result["waiting"] = _waiting
	result["attempts"] = _attempts
	result["policy_reason"] = _reason
	return result

func _exit_tree() -> void:
	unbind_view()
