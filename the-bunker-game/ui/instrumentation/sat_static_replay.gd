extends Node
## Opt-in adapter for the existing three independent static draw owners.
## They contain no live foreground, so replay on the same CanvasItem
## preserves order without introducing an additional overlapping sibling.
## No polling, capture, or readback. Ordinary application policy remains native.
const Profile = preload("res://ui/instrumentation/sat_static_profile.gd")

class TransformObserver extends Node2D:
	var target: CanvasItem
	func _ready() -> void:
		set_notify_transform(true)
	func _notification(what: int) -> void:
		if what == NOTIFICATION_TRANSFORM_CHANGED and is_instance_valid(target):
			target.queue_redraw()

var _view: Control
var _profile: Resource
var _owners := {}
var _observers := {}
var _status := {}

func install(view: Control, profile: Resource, groups: Array) -> bool:
	_view = view
	_profile = profile
	if profile == null or groups.is_empty():
		return false
	for group in groups:
		var owner := Profile.group_owner(view,group)
		var painter := Profile.native_painter(view,group)
		if not is_instance_valid(owner) or not owner.draw.is_connected(painter):
			release()
			return false
		_owners[group] = owner
		_status[group] = "pending"
		owner.draw.disconnect(painter)
		owner.draw.connect(_paint.bind(group))
		var observer := TransformObserver.new()
		observer.target = owner
		owner.add_child(observer)
		_observers[group] = observer
		owner.queue_redraw()
	return true

func _paint(group: String) -> void:
	var owner: CanvasItem = _owners.get(group)
	if not is_instance_valid(owner) or not is_instance_valid(_view):
		return
	if _profile != null and _profile.get_meta("palette","") == _view.palette_id and _profile.get_meta("physical",Vector2i.ZERO) == _view.get_window().size and _profile.get_meta("logical",Vector2.ZERO) == _view.get_viewport_rect().size and _profile.get_meta("driver","") == RenderingServer.get_current_rendering_driver_name() and group in Profile.active_groups(_view):
		var entries: Dictionary = _profile.get_meta("entries",{})
		var atlas := _profile.get_meta("atlas",null) as Texture2D
		var commands: Array = []
		if atlas != null:
			for role in Profile.roles_for(group):
				var actual := Profile.geometry(_view,role)
				var entry: Dictionary = entries.get(role,{})
				if not Profile.matches(entry,actual):
					break
				var region: Rect2i = entry.get("region",Rect2i())
				var crop: Rect2i = actual.crop
				if not Profile.Shell.region_valid(region,Vector2i(atlas.get_size()),crop):
					break
				var transform := owner.get_viewport().get_final_transform()*owner.get_global_transform_with_canvas()
				var destination: Rect2 = transform.affine_inverse()*Rect2(crop)
				commands.append([destination,Rect2(region)])
		if commands.size() == Profile.roles_for(group).size():
			for command in commands:
				owner.draw_texture_rect_region(atlas,command[0],command[1],Color.WHITE,false,true)
			_status[group] = "baked"
			return
	_status[group] = "procedural"
	Profile.native_painter(_view,group).call()

func coverage() -> Dictionary:
	var counts := {}
	var total := 0
	var baked := 0
	for group in _owners:
		var count: int = Profile.roles_for(group).size()
		total += count
		var status: String = _status.get(group,"pending")
		counts[status] = int(counts.get(status,0))+count
		if status == "baked":
			baked += count
	return {"baked":baked,"total":total,"counts":counts,"groups":_status.duplicate()}

func release() -> void:
	for group in _owners:
		var owner: CanvasItem = _owners[group]
		if is_instance_valid(owner):
			var callback := _paint.bind(group)
			if owner.draw.is_connected(callback):
				owner.draw.disconnect(callback)
			if is_instance_valid(_view):
				var painter := Profile.native_painter(_view,group)
				if painter.is_valid() and not owner.draw.is_connected(painter):
					owner.draw.connect(painter)
			owner.queue_redraw()
	for observer in _observers.values():
		if is_instance_valid(observer):
			observer.set_notify_transform(false)
			observer.queue_free()
	_owners.clear()
	_observers.clear()
	_status.clear()
	_profile = null

func _exit_tree() -> void:
	release()
