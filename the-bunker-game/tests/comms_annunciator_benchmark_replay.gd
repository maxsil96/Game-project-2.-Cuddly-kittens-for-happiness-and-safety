extends Node
## Benchmark-only central matrix replay. Refresh after real readings
## publications, not every rendered frame. Native matrix remains fallback.
const Profile = preload("res://ui/instrumentation/comms_annunciator_profile.gd")
const Static = preload("res://ui/instrumentation/comms_static_profile.gd")
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
const Shell = preload("res://ui/instrumentation/shell_baked_profile.gd")
const P = preload("res://ui/palettes.gd")
const Conditions = preload("res://simulation/communications/communications_conditions.gd")
var _view: Control
var _session: Node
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

func install(view: Control,profile: Resource,session: Node) -> bool:
	_view = view
	_profile = profile
	_session = session
	if not is_instance_valid(view) or profile == null or not is_instance_valid(session):
		return false
	_owner = view.get("_annunciator_canvas") as Control
	_atlas = profile.get_meta("atlas",null) as Texture2D
	if not is_instance_valid(_owner) or _atlas == null:
		return false
	_skin = _new_layer("BenchmarkMatrixSkin")
	_foreground = _new_layer("BenchmarkMatrixForeground")
	_skin.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_foreground.texture_filter = _owner.texture_filter
	_skin.draw.connect(_paint_skin)
	_foreground.draw.connect(_paint_foreground)
	var parent := _owner.get_parent()
	parent.move_child(_skin,_owner.get_index()+1)
	parent.move_child(_foreground,_skin.get_index()+1)
	_session.connect("readings_changed",_schedule)
	_view.get_viewport().size_changed.connect(_schedule)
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
	var plans := []
	var commands := []
	var states: Array[int] = []
	for i in range(10):
		var state: int = key[i] if i < key.size() else Conditions.State.INACTIVE
		if state not in Profile.states(i):
			return {}
		var mode_lamp := i == 5
		var defined := i < 5 or mode_lamp
		var caption: String = "SAT-LR" if mode_lamp else (_view.ANNUNCIATOR_CAPTIONS[i] if defined else "RSVD %02d" % (i+1))
		var role := "" if state == Conditions.State.INACTIVE else ("accent" if mode_lamp else "alert_caution")
		var plan := Draw.compact_annunciator_plan(_view._annunciator_cell(i),caption,palette,role,9,state == Conditions.State.STALE,not defined)
		if mode_lamp:
			plan.inks.on = false
		if not defined:
			plan.inks.ink = (plan.inks.ink as Color).lerp(P.color(palette,"background"),0.20)
			plan.source[1][2] = P.color(palette,"border").lerp(P.color(palette,"background"),0.55)
		var crop: Rect2i = crops[i]
		var region: Rect2i = regions.get(Profile.state_key(i,state),Rect2i())
		if not Shell.region_valid(region,Vector2i(_atlas.get_size()),crop):
			return {}
		plans.append(plan)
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
	if is_instance_valid(_session) and _session.is_connected("readings_changed",_schedule):
		_session.disconnect("readings_changed",_schedule)
	if is_instance_valid(_view) and _view.is_inside_tree() and _view.get_viewport().size_changed.is_connected(_schedule):
		_view.get_viewport().size_changed.disconnect(_schedule)
	for layer in [_skin,_foreground]:
		if is_instance_valid(layer):
			layer.queue_free()
	_profile = null
	_atlas = null

func _exit_tree() -> void:
	release()
