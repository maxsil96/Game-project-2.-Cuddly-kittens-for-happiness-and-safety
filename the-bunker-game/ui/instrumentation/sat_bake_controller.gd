extends Node
## Visible SAT page owns its profiles and replay hooks. Application resources
## retain normalized source identity only, never the atlas or this view.
const Compact = preload("res://ui/instrumentation/sat_compact_profile.gd")
const Static = preload("res://ui/instrumentation/sat_static_profile.gd")
const Detail = preload("res://ui/instrumentation/sat_detail_profile.gd")
const StaticReplay = preload("res://ui/instrumentation/sat_static_replay.gd")
const DetailReplay = preload("res://ui/instrumentation/sat_detail_replay.gd")
const Resources = preload("res://ui/presentation_resources.gd")

class RedrawObserver extends Node2D:
	var target: CanvasItem
	func _ready() -> void:
		set_notify_transform(true)
	func _notification(what: int) -> void:
		if what == NOTIFICATION_TRANSFORM_CHANGED and is_instance_valid(target):
			target.queue_redraw()

var _view: Control
var _resources: Resources
var _viewport: Viewport
var _window: Window
var _requested := false
var _pending := false
var _key: Array = []
var _compact: Resource
var _static: Resource
var _detail: Resource
var _compact_roles := {}
var _static_replay: StaticReplay
var _detail_replay: DetailReplay
var _detail_observers: Array[Node2D] = []
var _context: Array = []
var acquisition := {"attempts":0,"last":{}}

func configure(view: Control, resources: Resources) -> void:
	_view = view
	_resources = resources
	_viewport = view.get_viewport()
	_window = view.get_window()
	_viewport.size_changed.connect(schedule)
	if _window != _viewport:
		_window.size_changed.connect(schedule)
	view.visibility_changed.connect(_visibility_changed)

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

func _refresh() -> void:
	_pending = false
	if not _requested or not is_inside_tree() or not is_instance_valid(_view) or not _view.is_visible_in_tree():
		return
	var driver := RenderingServer.get_current_rendering_driver_name()
	var physical := _view.get_window().size
	var logical := _view.get_viewport_rect().size
	var palette: String = _view.palette_id
	var key := [driver,physical,logical,palette]
	if key == _key:
		return
	_release()
	_key = key
	var started := Time.get_ticks_usec()
	var timings := {"compact":{},"static":{},"detail":{}}
	_compact = _resources.acquire_sat_profile("sat_compact",driver,physical,logical,palette,timings.compact)
	_static = _resources.acquire_sat_profile("sat_static",driver,physical,logical,palette,timings.static)
	_detail = _resources.acquire_sat_profile("sat_detail",driver,physical,logical,palette,timings.detail)
	if _static != null:
		_static_replay = StaticReplay.new()
		_view.add_child(_static_replay)
		# Retain the three owner connections across mode/preview changes.
		# The painter itself guards currently active groups.
		if not _static_replay.install(_view,_static,Static.GROUPS):
			_static_replay.queue_free()
			_static_replay = null
			_static = null
	if _detail != null:
		_detail_replay = DetailReplay.new()
		_detail_replay.profile = _detail
		_detail_replay.bind_view(_view)
		_detail_replay.stage = "replay"
		_view._detail_bank = _detail_replay
		var owners: Array = [_view._face_live,_view._console_live]
		owners.append_array(_view._heat_buttons)
		for owner in owners:
			var observer := RedrawObserver.new()
			observer.target = owner
			owner.add_child(observer)
			_detail_observers.append(observer)
	sync_context()
	timings["total_us"] = Time.get_ticks_usec()-started
	acquisition["attempts"] = int(acquisition.attempts)+1
	acquisition["last"] = timings

# Called after native control visibility/mode changes. No disk access and
# no rebinding for ordinary unchanged publications.
func sync_context() -> void:
	if not _requested or _key.is_empty() or not is_instance_valid(_view):
		return
	var context := [_view._long_range,_view._target_preview,_view._rack_preview,_view._sky.show_terrain]
	if context == _context:
		return
	_context = context
	if _compact != null:
		var roles: Dictionary = _view.compact_bake_roles()
		for role in _compact_roles:
			if not roles.has(role) or roles[role] != _compact_roles[role]:
				_compact_roles[role].set_bake_profile(null,"")
		for role in roles:
			if not _compact_roles.has(role) or _compact_roles[role] != roles[role]:
				roles[role].set_bake_profile(_compact,role)
		_compact_roles = roles
	if is_instance_valid(_static_replay):
		for group in Static.GROUPS:
			Static.group_owner(_view,group).queue_redraw()
	if _detail_replay != null:
		_detail_replay.statuses.clear()
		for i in range(_view._heat_buttons.size()):
			var button: Button = _view._heat_buttons[i]
			button.set("detail_painter",Callable() if _view._rack_preview else _detail_replay.paint_heater.bind(button,Detail.HEATERS[i]))
			button.queue_redraw()
		_view._face_live.queue_redraw()
		_view._console_live.queue_redraw()

func _release() -> void:
	_key.clear()
	_context.clear()
	if is_instance_valid(_view):
		for button in _compact_roles.values():
			if is_instance_valid(button):
				button.set_bake_profile(null,"")
		if _detail_replay != null:
			for button in _view._heat_buttons:
				if is_instance_valid(button):
					button.set("detail_painter",Callable())
					button.queue_redraw()
			_view._detail_bank = null
			_view._face_live.queue_redraw()
			_view._console_live.queue_redraw()
	_compact_roles.clear()
	if is_instance_valid(_static_replay):
		_static_replay.release()
		_static_replay.queue_free()
	_static_replay = null
	for observer in _detail_observers:
		if is_instance_valid(observer):
			observer.set_notify_transform(false)
			observer.queue_free()
	_detail_observers.clear()
	_detail_replay = null
	_compact = null
	_static = null
	_detail = null

func coverage() -> Dictionary:
	return status_for(_view,_static_replay,_detail_replay)

static func status_for(view: Control, replay: StaticReplay = null, detail: DetailReplay = null) -> Dictionary:
	var compact: Dictionary = view.compact_bake_status()
	var static_counts := {}
	var groups := Static.active_groups(view)
	var statuses: Dictionary = replay.coverage().groups if is_instance_valid(replay) else {}
	for group in groups:
		var state: String = statuses.get(group,"procedural")
		static_counts[state] = int(static_counts.get(state,0))+Static.roles_for(group).size()
	var static_total := 0
	for count in static_counts.values():
		static_total += int(count)
	var static_status := {"total":static_total,"baked":int(static_counts.get("baked",0)),"counts":static_counts}
	var roles := Detail.active_roles(view)
	var detail_status: Dictionary = detail.coverage(roles) if detail != null else {"total":roles.size(),"baked":0,"counts":{"procedural":roles.size()}}
	return {"compact":compact,"static":static_status,"detail":detail_status,"total":int(compact.total)+static_total+int(detail_status.total),"baked":int(compact.baked)+int(static_status.baked)+int(detail_status.baked)}

func _exit_tree() -> void:
	_requested = false
	if is_instance_valid(_viewport) and _viewport.size_changed.is_connected(schedule):
		_viewport.size_changed.disconnect(schedule)
	if is_instance_valid(_window) and _window != _viewport and _window.size_changed.is_connected(schedule):
		_window.size_changed.disconnect(schedule)
	if is_instance_valid(_view) and _view.visibility_changed.is_connected(_visibility_changed):
		_view.visibility_changed.disconnect(_visibility_changed)
	_release()
	_resources = null
	_view = null
