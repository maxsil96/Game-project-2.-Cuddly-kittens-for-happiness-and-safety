extends Node
## Developer-only COMMS grouped-cap replay for the incremental benchmark.
## Same ordered independent texture/foreground layers as the verified
## diagnostic. Native buttons and original bank remain authoritative.
const Profile = preload("res://ui/instrumentation/comms_compact_profile.gd")
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
const Geometry = preload("res://ui/instrumentation/data_compact_profile.gd")
const Match = preload("res://ui/instrumentation/data_baked_profile.gd")
const Shell = preload("res://ui/instrumentation/shell_baked_profile.gd")
const Cap = preload("res://ui/instrumentation/compact_instrument_button.gd")
const P = preload("res://ui/palettes.gd")
var _view: Control
var _bank: Control
var _skin: Control
var _foreground: Control
var _profile: Resource
var _atlas: Texture2D
var _caps := {}
var _binding := {}
var _drawn := {}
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
	_bank = view.get("_cap_bank") as Control
	_atlas = profile.get_meta("atlas",null) as Texture2D
	if not is_instance_valid(_bank) or _atlas == null:
		return false
	var controls: Dictionary = view.get("_controls")
	var installed: Array = _bank.get("caps")
	for role in Profile.ROLES:
		var button := controls.get(role) as Cap
		if not is_instance_valid(button) or button not in installed:
			return false
		_caps[role] = button
	if installed.size() != Profile.ROLES.size():
		return false
	_skin = _new_layer("BenchmarkCompactSkin")
	_foreground = _new_layer("BenchmarkCompactForeground")
	_skin.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_foreground.texture_filter = _bank.texture_filter
	_skin.draw.connect(_paint_skin)
	_foreground.draw.connect(_paint_foreground)
	var parent := _bank.get_parent()
	parent.move_child(_skin,_bank.get_index()+1)
	parent.move_child(_foreground,_skin.get_index()+1)
	for button in _caps.values():
		button.appearance_changed.connect(_schedule)
	_bank.connect("projection_changed",_schedule)
	_view.get_viewport().size_changed.connect(_schedule)
	_schedule()
	return true

func _new_layer(label: String) -> Control:
	var layer := Control.new()
	layer.name = label
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.position = _bank.position
	layer.size = _bank.size
	layer.hide()
	_bank.get_parent().add_child(layer)
	return layer

func _schedule() -> void:
	if _released or _pending:
		return
	_pending = true
	_refresh.call_deferred()

func _build() -> Dictionary:
	if _released or not is_instance_valid(_view) or not is_instance_valid(_bank) or not is_instance_valid(_skin) or not is_instance_valid(_foreground) or _profile == null or _atlas == null:
		return {}
	if not bool(_view.get("authored_radios")) or not bool(_bank.get("grouped")) or not Draw.compact_matrix_supported(_bank):
		return {}
	if _profile.get_meta("palette","") != _view.get("palette_id") or _profile.get_meta("physical",Vector2i.ZERO) != _view.get_window().size or _profile.get_meta("logical",Vector2.ZERO) != _view.get_viewport_rect().size or _profile.get_meta("driver","") != RenderingServer.get_current_rendering_driver_name():
		return {}
	var transform := Shell.project(_bank)
	for layer in [_skin,_foreground]:
		var projection := Shell.project(layer)
		if layer.get_parent() != _bank.get_parent() or not Shell.near(transform.origin,projection.origin) or not Shell.near(transform.x,projection.x) or not Shell.near(transform.y,projection.y):
			return {}
	var coupled: bool = _view.call("_coupled")
	var entries: Dictionary = _profile.get_meta("entries",{})
	var plans := []
	var commands := []
	var roles := []
	for role in Profile.ROLES:
		var button: Cap = _caps.get(role)
		var expected: bool = not (coupled and role in ["SAT-02/assign","SAT-02/upload"])
		if not is_instance_valid(button) or button.get_parent() != _bank.get_parent() or button.visible != expected or button.is_visible_in_tree() != expected or not button.external_paint or button.lamp != Profile.has_lamp(role) or button.palette_id != _view.get("palette_id"):
			return {}
		if not expected:
			continue
		var actual := Geometry.geometry(button)
		var entry: Dictionary = entries.get(role,{})
		if not Match.matches(entry,actual):
			return {}
		var mode := int(button.get_draw_mode())
		if mode not in Profile.MODES:
			return {}
		var plan := Draw.compact_button_plan(Rect2(button.position,button.size),button.text,button.palette_id,P.technical_font(),button.get_theme_font_size("font_size"),mode,button.lamp,button.indicator_on,button.has_focus())
		if plan.is_empty():
			return {}
		var region: Rect2i = entry.get("regions",{}).get(Profile.state_key(mode,button.lamp and button.indicator_on),Rect2i())
		var crop: Rect2i = actual.crop
		if not Shell.region_valid(region,Vector2i(_atlas.get_size()),crop):
			return {}
		plans.append(plan)
		commands.append([Rect2(crop),Rect2(region)])
		roles.append(role)
	var phases := Draw.panel_cap_phases(plans)
	if phases.is_empty() or roles.size() != (28 if coupled else 30):
		return {}
	return {"plans":plans,"commands":commands,"roles":roles,"suffix":phases[1],"transform":transform}

func _fallback(reason: String) -> void:
	_reason = reason
	_binding.clear()
	_drawn.clear()
	_foreground_drawn = false
	if is_instance_valid(_skin):
		_skin.hide()
	if is_instance_valid(_foreground):
		_foreground.hide()
	if is_instance_valid(_bank):
		_bank.show()
		_bank.queue_redraw()

func _refresh() -> void:
	_pending = false
	if _released:
		return
	refreshes += 1
	var next := _build()
	if next.is_empty():
		_fallback("geometry/state/group rejected")
		return
	if next == _binding and not _bank.visible and _skin.visible and _foreground.visible:
		return
	_binding = next
	_drawn.clear()
	_foreground_drawn = false
	_reason = "bound"
	_bank.hide()
	_skin.show()
	_foreground.show()
	_skin.queue_redraw()
	_foreground.queue_redraw()

func _paint_skin() -> void:
	_drawn.clear()
	if _binding.is_empty() or _atlas == null:
		return
	var transform: Transform2D = _binding.transform
	var phase: Vector2 = _profile.get_meta("replay_phase")
	_skin.draw_set_transform_matrix(transform.affine_inverse())
	for i in range(_binding.commands.size()):
		var command: Array = _binding.commands[i]
		var destination: Rect2 = command[0]
		destination.position += phase
		_skin.draw_texture_rect_region(_atlas,destination,command[1],Color.WHITE,false,true)
		_drawn[_binding.roles[i]] = true
	_skin.draw_set_transform_matrix(Transform2D.IDENTITY)

func _paint_foreground() -> void:
	_foreground_drawn = false
	if _binding.is_empty():
		return
	Draw.draw_ordered_skin(_foreground,_binding.suffix,true)
	var plans: Array = _binding.plans
	var sizes: Array[int] = []
	for plan in plans:
		if int(plan.pixels) not in sizes:
			sizes.append(int(plan.pixels))
	for pixels in sizes:
		for plan in plans:
			if int(plan.pixels) == pixels:
				Draw.draw_compact_caption(_foreground,plan,P.technical_font())
	_foreground_drawn = true

func coverage() -> Dictionary:
	var current := _build()
	var valid: bool = not current.is_empty() and current == _binding and not _pending and not _bank.visible and _skin.is_visible_in_tree() and _foreground.is_visible_in_tree() and _foreground_drawn and _drawn.size() == current.get("roles",[]).size()
	for role in current.get("roles",[]):
		valid = valid and _drawn.has(role)
	return {"valid":valid,"baked":_drawn.size(),"total":current.get("roles",[]).size(),"roles":_drawn.keys(),"reason":_reason,"refreshes":refreshes,"foreground":_foreground_drawn}

func release() -> void:
	if _released:
		return
	_released = true
	_fallback("released")
	for button in _caps.values():
		if is_instance_valid(button) and button.appearance_changed.is_connected(_schedule):
			button.appearance_changed.disconnect(_schedule)
	if is_instance_valid(_bank) and _bank.is_connected("projection_changed",_schedule):
		_bank.disconnect("projection_changed",_schedule)
	if is_instance_valid(_view) and _view.is_inside_tree() and _view.get_viewport().size_changed.is_connected(_schedule):
		_view.get_viewport().size_changed.disconnect(_schedule)
	for layer in [_skin,_foreground]:
		if is_instance_valid(layer):
			layer.queue_free()
	_caps.clear()
	_profile = null
	_atlas = null

func _exit_tree() -> void:
	release()
