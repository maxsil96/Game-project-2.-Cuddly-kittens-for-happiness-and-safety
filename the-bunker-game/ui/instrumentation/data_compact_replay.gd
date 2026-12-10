extends Node2D
## Transform observer lives under the native Button; texture sibling is
## ordered immediately before it, as in the accepted feasibility probe.
## No new input surfaces and no per-frame processing.
const Profile = preload("res://ui/instrumentation/data_compact_profile.gd")
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
const CartridgeProfile = preload("res://ui/instrumentation/data_baked_profile.gd")
var _button: Button
var _profile: Resource
var _role := ""
var _skin: Node2D
var _atlas: Texture2D
var _destination := Rect2()
var _region := Rect2()
var _binding: Array = []
var status := "procedural"

func install(button: Button, role: String, profile: Resource) -> void:
	_button = button
	_role = role
	_profile = profile
	button.add_child(self)
	set_notify_transform(true)
	_skin = Node2D.new()
	_skin.name = "CompactBakedSkin"
	_skin.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_skin.hide()
	_skin.draw.connect(_paint_texture)
	button.get_parent().add_child(_skin)
	button.get_parent().move_child(_skin, button.get_index())
	button.visibility_changed.connect(_visibility_changed)
	button.queue_redraw()

func _paint_texture() -> void:
	if _atlas != null and not _binding.is_empty():
		_skin.draw_texture_rect_region(_atlas, _destination, _region, Color.WHITE, false, true)

func _visibility_changed() -> void:
	if not is_instance_valid(_button):
		return
	if not _button.is_visible_in_tree():
		_fallback("hidden")
	else:
		_button.queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and is_instance_valid(_button) and is_inside_tree():
		_fallback("geometry_pending")
		_button.queue_redraw()

func _fallback(reason: String) -> bool:
	status = reason
	if is_instance_valid(_skin):
		_skin.hide()
		if not _binding.is_empty():
			_binding.clear()
			_atlas = null
			_skin.queue_redraw()
	return false

func release() -> void:
	set_notify_transform(false)
	_fallback("procedural")
	if is_instance_valid(_button):
		if _button.visibility_changed.is_connected(_visibility_changed):
			_button.visibility_changed.disconnect(_visibility_changed)
		_button.queue_redraw()
	if is_instance_valid(_skin):
		_skin.queue_free()
		_skin = null
	_profile = null
	_atlas = null
	_binding.clear()

func _exit_tree() -> void:
	release()

func paint(palette: String, mode: int, lamp: bool, indicator: bool, focused: bool) -> bool:
	if _profile == null or not is_instance_valid(_skin):
		return _fallback("missing_profile")
	if _profile.get_meta("palette", "") != palette or _profile.get_meta("physical", Vector2i.ZERO) != _button.get_window().size or _profile.get_meta("logical", Vector2.ZERO) != _button.get_viewport_rect().size or _profile.get_meta("driver", "") != RenderingServer.get_current_rendering_driver_name():
		return _fallback("profile_mismatch")
	var entries: Dictionary = _profile.get_meta("entries", {})
	var entry: Dictionary = entries.get(_role, {})
	var actual := Profile.geometry(_button)
	if not CartridgeProfile.matches(entry, actual):
		return _fallback("geometry_mismatch")
	var regions: Dictionary = entry.get("regions", {})
	var region: Rect2i = regions.get(str(mode), Rect2i())
	var atlas := _profile.get_meta("atlas", null) as Texture2D
	var crop: Rect2i = actual.crop
	if atlas == null or not Profile.ShellProfile.region_valid(region, Vector2i(atlas.get_size()), crop):
		return _fallback("invalid_region")
	var font := Draw.P.technical_font()
	var plan := Draw.compact_button_plan(Rect2(Vector2.ZERO, _button.size), _button.text, palette, font, _button.get_theme_font_size("font_size"), mode, lamp, indicator, focused)
	if plan.is_empty():
		return _fallback("invalid_plan")
	var commands := Draw.compact_geometry_source(plan)
	if commands.size() < 9:
		return _fallback("invalid_plan")
	var t := Transform2D(actual.axis_x, actual.axis_y, actual.origin)
	var destination: Rect2 = t.affine_inverse() * Rect2(crop)
	var binding := [atlas.get_rid(), region, destination]
	_skin.transform = _button.get_transform()
	if binding != _binding:
		_atlas = atlas
		_destination = destination
		_region = Rect2(region)
		_binding = binding
		_skin.queue_redraw()
	_skin.show()
	status = "baked"
	Draw.draw_ordered_skin(_button, commands.slice(9), false)
	Draw.draw_compact_caption(_button, plan, font)
	return true
