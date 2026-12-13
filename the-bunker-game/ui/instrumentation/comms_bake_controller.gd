extends Node
## COMMS visible-page ownership. Only exact verified target/palette
## profiles are acquired. The rejected compact bank is never loaded.
const Static = preload("res://ui/instrumentation/comms_static_profile.gd")
const Matrix = preload("res://ui/instrumentation/comms_annunciator_profile.gd")
const MatrixReplay = preload("res://ui/instrumentation/comms_annunciator_replay.gd")
var _view: Control
var _viewport: Viewport
var _window: Window
var _requested := false
var _pending := false
var _key: Array = []
var _static: Resource
var _matrix: Resource
var _replay: MatrixReplay
var acquisition := {"attempts":0,"last":{}}

func configure(view: Control) -> void:
	_view = view
	_viewport = view.get_viewport()
	_window = view.get_window()
	_viewport.size_changed.connect(schedule)
	if _window != _viewport:
		_window.size_changed.connect(schedule)
	_view.visibility_changed.connect(_visibility_changed)

func set_requested(enabled: bool) -> void:
	_requested = enabled and DisplayServer.get_name() != "headless" and not Engine.is_embedded_in_editor() and RenderingServer.get_current_rendering_method() == "gl_compatibility"
	if not _requested:
		_release()
		return
	schedule()

func _visibility_changed() -> void:
	if not is_instance_valid(_view) or not _view.is_visible_in_tree():
		_release()
	else:
		schedule()

func schedule() -> void:
	if not _requested or _pending or not is_inside_tree():
		return
	_pending = true
	_refresh.call_deferred()

func _target_key() -> Array:
	return [RenderingServer.get_current_rendering_driver_name(),_view.get_window().size,_view.get_viewport_rect().size,_view.palette_id]

func _refresh() -> void:
	_pending = false
	if not _requested or not is_inside_tree() or not is_instance_valid(_view) or not _view.is_visible_in_tree() or not bool(_view.authored_radios):
		return
	var key := _target_key()
	if key == _key:
		return
	_release()
	_key = key
	var started := Time.get_ticks_usec()
	var static_started := Time.get_ticks_usec()
	_static = Static.load_profile(key[0],key[1],key[2],key[3])
	if _static != null:
		_view.set_static_bake_profile(_static,Static.GROUPS)
	var static_us := Time.get_ticks_usec()-static_started
	var matrix_started := Time.get_ticks_usec()
	_matrix = Matrix.load_profile(key[0],key[1],key[2],key[3])
	if _matrix != null and _static == null:
		_matrix = null # Matrix was certified over the static register backing.
	if _matrix != null:
		_replay = MatrixReplay.new()
		_view.add_child(_replay)
		if not _replay.install(_view,_matrix):
			_replay.release()
			_replay.queue_free()
			_replay = null
			_matrix = null
	acquisition["attempts"] = int(acquisition.attempts)+1
	acquisition["last"] = {"static_us":static_us,"matrix_us":Time.get_ticks_usec()-matrix_started,"total_us":Time.get_ticks_usec()-started,"static_loaded":_static != null,"matrix_loaded":_matrix != null}

# Native publication/command refresh has finished updating all readings.
# Ordinary unchanged publications do not rebuild plans or reacquire assets.
func sync_context() -> void:
	if not _requested or not is_instance_valid(_view):
		return
	if _target_key() != _key:
		schedule()
	if is_instance_valid(_replay):
		_replay.sync_context()

func _release() -> void:
	_key.clear()
	if is_instance_valid(_replay):
		_replay.release()
		_replay.queue_free()
	_replay = null
	_matrix = null
	if _static != null and is_instance_valid(_view) and _view._static_bake_profile == _static:
		_view.set_static_bake_profile(null)
	_static = null

func coverage() -> Dictionary:
	var static_status: Dictionary = _view.static_bake_status() if is_instance_valid(_view) else {"baked":0,"total":0}
	var matrix_status: Dictionary = _replay.coverage() if is_instance_valid(_replay) else {"baked":0,"total":10,"valid":false,"reason":"native"}
	var static_baked := int(static_status.baked)
	var matrix_baked := int(matrix_status.baked) if bool(matrix_status.valid) else 0
	return {"requested":_requested,"static":static_status,"matrix":matrix_status,"total":20,"baked":static_baked+matrix_baked,"acquisition":acquisition.duplicate(true)}

func _exit_tree() -> void:
	_requested = false
	if is_instance_valid(_viewport) and _viewport.size_changed.is_connected(schedule):
		_viewport.size_changed.disconnect(schedule)
	if is_instance_valid(_window) and _window != _viewport and _window.size_changed.is_connected(schedule):
		_window.size_changed.disconnect(schedule)
	if is_instance_valid(_view) and _view.visibility_changed.is_connected(_visibility_changed):
		_view.visibility_changed.disconnect(_visibility_changed)
	_release()
	_view = null
