extends "res://ui/command_button.gd"
## Same native command surface; optional ordinary sibling draws only the skin.
const Profile = preload("res://ui/instrumentation/data_baked_profile.gd")
const Art = preload("res://ui/instrumentation/archive_art.gd")
var _profile: Resource
var _slot := -1
var _shelf: Control
var _enabled := false
var _skin: Node2D
var _atlas: Texture2D
var _destination := Rect2()
var _region := Rect2()
var _binding_key: Array = []
var _status := "procedural"

func set_baked_profile(profile: Resource, slot: int, shelf: Control, enabled: bool) -> void:
	_profile = profile
	_slot = slot
	_shelf = shelf
	_enabled = enabled
	set_notify_transform(enabled and profile != null)
	if enabled and profile != null and not is_instance_valid(_skin) and is_inside_tree():
		_skin = Node2D.new()
		_skin.name = "CartridgeBakedSkin"
		_skin.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		_skin.hide()
		_skin.draw.connect(_paint_atlas)
		get_parent().add_child(_skin)
		get_parent().move_child(_skin, get_index())
		visibility_changed.connect(_sync_skin_visibility)
	if not enabled or profile == null:
		_fallback("missing_profile" if enabled else "procedural")
		_release_skin()
	queue_redraw()

func _paint_atlas() -> void:
	if _atlas != null and not _binding_key.is_empty():
		_skin.draw_texture_rect_region(_atlas, _destination, _region, Color.WHITE, false, true)

func _sync_skin_visibility() -> void:
	if is_instance_valid(_skin):
		_skin.visible = is_visible_in_tree() and not _binding_key.is_empty()
	if is_visible_in_tree() and _enabled:
		queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and _enabled and is_inside_tree():
		_fallback("geometry_pending")
		queue_redraw()

func _release_skin() -> void:
	if is_instance_valid(_skin):
		_skin.hide()
		_skin.queue_free()
		_skin = null
	if visibility_changed.is_connected(_sync_skin_visibility):
		visibility_changed.disconnect(_sync_skin_visibility)
	_atlas = null
	_binding_key.clear()

func _exit_tree() -> void:
	_release_skin()
	_profile = null

func has_baked_resources() -> bool:
	return _profile != null or _atlas != null or is_instance_valid(_skin)

func baked_skin_status() -> String:
	return _status if is_visible_in_tree() else "hidden"

func _fallback(reason: String) -> bool:
	_status = reason
	if is_instance_valid(_skin):
		_skin.hide()
		if not _binding_key.is_empty():
			_binding_key.clear()
			_atlas = null
			_skin.queue_redraw()
	return false

func _replay(palette: String, highlighted: bool, pressed: bool) -> bool:
	if not _enabled:
		return _fallback("procedural")
	if _profile == null or not is_instance_valid(_skin):
		return _fallback("missing_profile")
	if _profile.get_meta("palette", "") != palette or _profile.get_meta("physical", Vector2i.ZERO) != get_window().size or _profile.get_meta("logical", Vector2.ZERO) != get_viewport_rect().size or _profile.get_meta("driver", "") != RenderingServer.get_current_rendering_driver_name():
		return _fallback("profile_mismatch")
	var entries: Dictionary = _profile.get_meta("entries", {})
	var entry: Dictionary = entries.get(str(_slot), {})
	var actual := Profile.geometry(self, _shelf)
	if not Profile.matches(entry, actual):
		return _fallback("geometry_mismatch")
	var state := Profile.state_id(highlighted, pressed)
	var regions: Dictionary = entry.get("regions", {})
	var region: Rect2i = regions.get(state, Rect2i())
	var atlas := _profile.get_meta("atlas", null) as Texture2D
	var crop: Rect2i = actual.crop
	if atlas == null or not Profile.ShellProfile.region_valid(region, Vector2i(atlas.get_size()), crop):
		return _fallback("invalid_region")
	var t := Transform2D(actual.axis_x, actual.axis_y, actual.origin)
	var destination: Rect2 = t.affine_inverse() * Rect2(crop)
	var binding := [atlas.get_rid(), region, destination]
	_skin.transform = get_transform()
	if binding != _binding_key:
		_atlas = atlas
		_destination = destination
		_region = Rect2(region)
		_binding_key = binding
		_skin.queue_redraw()
	_skin.show()
	_status = "baked"
	return true

# Diagnostic modes suppress only artwork, never change the actual command
# binding or native layout. Normal gameplay always uses the empty mode.
func paint(palette: String, title: String, code: String, count: int, unread: int, selected: bool, hover: bool, pressed: bool, mode: String = "") -> void:
	var rect := Rect2(Vector2.ZERO, size)
	if mode == "blank":
		_fallback("capture_blank")
		return
	if mode == "skin":
		_fallback("capture_skin")
		Art.cartridge_skin(self, rect, palette, selected or hover, pressed)
		return
	if not _replay(palette, selected or hover, pressed):
		Art.cartridge_skin(self, rect, palette, selected or hover, pressed)
	Art.cartridge_foreground(self, rect, palette, title, code, count, unread, selected)
