extends Node
## Visible COMMS matrix replay. Native painter plans remain authoritative.
## State/geometry events only, no frame polling or runtime capture.
const Profile = preload("res://ui/instrumentation/comms_annunciator_profile.gd")
const Static = preload("res://ui/instrumentation/comms_static_profile.gd")
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
const Shell = preload("res://ui/instrumentation/shell_baked_profile.gd")
class ProjectionObserver extends Node2D:
	var changed: Callable
	var _observed := Transform2D.IDENTITY
	func _ready() -> void:
		set_notify_transform(true)
		_observed = get_global_transform()
	func _notification(what: int) -> void:
		if what == NOTIFICATION_TRANSFORM_CHANGED and is_inside_tree():
			# Consume the dirty global transform even when no draw uses this
			# observer. Otherwise repeated ancestor moves can be coalesced.
			_observed = get_global_transform()
			if changed.is_valid():
				changed.call()
var _view: Control
var _observer: ProjectionObserver
var _backing_layer: Control
var _state_key: Array = []
var _owner: Control
var _skin: Control
var _foreground: Control
var _profile: Resource
var _atlas: Texture2D
var _binding := {}
var _drawn := 0
var _foreground_drawn := false
var _pending := false
var _released := false
var _reason := "pending"
var refreshes := 0

func install(view: Control,profile: Resource) -> bool:
	_view = view
	_profile = profile
	if not is_instance_valid(view) or profile == null:
		return false
	_owner = view.get("_annunciator_canvas") as Control
	_atlas = profile.get_meta("atlas",null) as Texture2D
	if not is_instance_valid(_owner) or _atlas == null:
		return false
	_skin = _new_layer("BakedMatrixSkin")
	_foreground = _new_layer("BakedMatrixForeground")
	_skin.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_foreground.texture_filter = _owner.texture_filter
	_skin.draw.connect(_paint_skin)
	_foreground.draw.connect(_paint_foreground)
	var parent := _owner.get_parent()
	parent.move_child(_skin,_owner.get_index()+1)
	parent.move_child(_foreground,_skin.get_index()+1)
	_observer = ProjectionObserver.new()
	_observer.changed = _schedule
	# Keep the observer visible independently of the swapped native
	# painter and the hidden replay layers during geometry fallback.
	parent.add_child(_observer)
	_owner.item_rect_changed.connect(_schedule)
	# The certified static register backing also owns projection events.
	# Its transform is evaluated by the existing static painter.
	var static_layers: Dictionary = _view.get("_static_bake_layers")
	_backing_layer = static_layers.get("register") as Control
	if is_instance_valid(_backing_layer) and _backing_layer.has_signal("projection_changed"):
		_backing_layer.connect("projection_changed",_schedule)
	_view.get_viewport().size_changed.connect(_schedule)
	sync_context()
	_schedule()
	return true

func _new_layer(label: String) -> Control:
	var layer := Control.new()
	layer.name = label
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.position = _owner.position
	layer.size = _owner.size
	layer.hide()
	_owner.get_parent().add_child(layer)
	return layer

func sync_context() -> void:
	if _released or not is_instance_valid(_view):
		return
	var key: Array = _view.get("_annunciator_key")
	if key != _state_key:
		_state_key = key.duplicate()
		_schedule()

func _schedule() -> void:
	if _released or _pending:
		return
	_pending = true
	_refresh.call_deferred()

func _build() -> Dictionary:
	if _released or not is_instance_valid(_view) or not is_instance_valid(_owner) or not is_instance_valid(_skin) or not is_instance_valid(_foreground) or _profile == null or _atlas == null:
		return {}
	var palette: String = _view.get("palette_id")
	if _profile.get_meta("palette","") != palette or _profile.get_meta("physical",Vector2i.ZERO) != _view.get_window().size or _profile.get_meta("logical",Vector2.ZERO) != _view.get_viewport_rect().size or _profile.get_meta("driver","") != RenderingServer.get_current_rendering_driver_name():
		return {}
	if not bool(_view.call("_static_bake_group_ready","register",_view.get("_register_canvas"))):
		return {}
	var geometry := Profile.geometry(_view)
	if not Static.matches(_profile.get_meta("geometry",{}),geometry):
		return {}
	var transform := Shell.project(_owner)
	for layer in [_skin,_foreground]:
		var projection := Shell.project(layer)
		if layer.get_parent() != _owner.get_parent() or not Shell.near(transform.origin,projection.origin) or not Shell.near(transform.x,projection.x) or not Shell.near(transform.y,projection.y):
			return {}
	var key: Array = _view.get("_annunciator_key")
	if key.size() != 6:
		return {}
	var crops: Array = _profile.get_meta("crops")
	var regions: Dictionary = _profile.get_meta("regions")
	var plans: Array = _view.call("_annunciator_plans")
	if plans.size() != 10:
		return {}
	var commands := []
	var states: Array[int] = []
	for i in range(10):
		var state: int = key[i] if i < key.size() else 0
		if state not in Profile.states(i):
			return {}
		var crop: Rect2i = crops[i]
		var region: Rect2i = regions.get(Profile.state_key(i,state),Rect2i())
		if not Shell.region_valid(region,Vector2i(_atlas.get_size()),crop):
			return {}
		commands.append([Rect2(crop),Rect2(region)])
		states.append(state)
	return {"plans":plans,"commands":commands,"states":states,"transform":transform}

func _fallback(reason: String) -> void:
	_reason = reason
	_binding.clear()
	_drawn = 0
	_foreground_drawn = false
	if is_instance_valid(_skin):
		_skin.hide()
	if is_instance_valid(_foreground):
		_foreground.hide()
	if is_instance_valid(_owner):
		_owner.show()
		_owner.queue_redraw()

func _refresh() -> void:
	_pending = false
	if _released:
		return
	refreshes += 1
	var next := _build()
	if next.is_empty():
		_fallback("geometry/state rejected")
		return
	if next == _binding and not _owner.visible and _skin.visible and _foreground.visible:
		return
	_binding = next
	_drawn = 0
	_foreground_drawn = false
	_reason = "bound"
	_owner.hide()
	_skin.show()
	_foreground.show()
	_skin.queue_redraw()
	_foreground.queue_redraw()

func _paint_skin() -> void:
	_drawn = 0
	if _binding.is_empty() or _atlas == null:
		return
	var transform: Transform2D = _binding.transform
	var phase: Vector2 = _profile.get_meta("replay_phase")
	_skin.draw_set_transform_matrix(transform.affine_inverse())
	for command in _binding.commands:
		var destination: Rect2 = command[0]
		destination.position += phase
		_skin.draw_texture_rect_region(_atlas,destination,command[1],Color.WHITE,false,true)
		_drawn += 1
	_skin.draw_set_transform_matrix(Transform2D.IDENTITY)

func _paint_foreground() -> void:
	_foreground_drawn = false
	if _binding.is_empty():
		return
	for plan in _binding.plans:
		Draw._draw_annunciator_caption(_foreground,plan)
	_foreground_drawn = true

func coverage() -> Dictionary:
	var current := _build()
	var valid: bool = not current.is_empty() and current == _binding and not _pending and not _owner.visible and _skin.is_visible_in_tree() and _foreground.is_visible_in_tree() and _foreground_drawn and _drawn == 10
	return {"valid":valid,"baked":_drawn,"total":10,"states":_binding.get("states",[]).duplicate(),"reason":_reason,"refreshes":refreshes,"foreground":_foreground_drawn}

func release() -> void:
	if _released:
		return
	_released = true
	_fallback("released")
	if is_instance_valid(_owner) and _owner.item_rect_changed.is_connected(_schedule):
		_owner.item_rect_changed.disconnect(_schedule)
	if is_instance_valid(_backing_layer) and _backing_layer.is_connected("projection_changed",_schedule):
		_backing_layer.disconnect("projection_changed",_schedule)
	_backing_layer = null
	if is_instance_valid(_observer):
		_observer.set_notify_transform(false)
		_observer.changed = Callable()
		var observer_parent: Node = _observer.get_parent()
		if observer_parent != null:
			observer_parent.remove_child(_observer)
		_observer.queue_free()
	_observer = null
	if is_instance_valid(_view) and _view.is_inside_tree() and _view.get_viewport().size_changed.is_connected(_schedule):
		_view.get_viewport().size_changed.disconnect(_schedule)
	for layer in [_skin,_foreground]:
		if is_instance_valid(layer):
			var parent: Node = layer.get_parent()
			if parent != null:
				parent.remove_child(layer)
			layer.queue_free()
	_profile = null
	_atlas = null

func _exit_tree() -> void:
	release()
