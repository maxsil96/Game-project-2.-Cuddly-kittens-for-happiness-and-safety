extends Node2D
## Retained, input-transparent compact cap sibling. Never generates artwork.
const Profile = preload("res://ui/instrumentation/shell_baked_profile.gd")
var _profile: Resource
var _slot := -1
var _enabled := false
var _owner_control: Control
var _atlas: Texture2D
var _destination := Rect2()
var _region := Rect2()
var _binding: Array = []
var status := "procedural"

func attach_to(control: Control) -> void:
	name = "BakedCompactSkin"
	_owner_control = control
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	hide()
	control.get_parent().add_child(self)
	control.get_parent().move_child(self,control.get_index())
	control.visibility_changed.connect(sync_visibility)

func configure(profile: Resource, slot: int, enabled: bool) -> void:
	_profile = profile
	_slot = slot
	_enabled = enabled
	if not enabled or profile == null:
		fallback("procedural" if not enabled else "missing_profile")

func sync_visibility() -> void:
	visible = is_instance_valid(_owner_control) and _owner_control.is_visible_in_tree() and not _binding.is_empty()

func fallback(reason: String) -> bool:
	status = reason
	hide()
	_atlas = null
	if not _binding.is_empty():
		_binding.clear()
		queue_redraw()
	return false

func bind_skin(rect: Rect2, mode: int, palette: String) -> bool:
	if not _enabled:
		return fallback("procedural")
	if _profile == null:
		return fallback("missing_profile")
	if _profile.get_meta("palette","") != palette or _profile.get_meta("logical",Vector2.ZERO) != _owner_control.get_viewport_rect().size:
		return fallback("profile_mismatch")
	var entries: Dictionary = _profile.get_meta("entries",{})
	var entry: Dictionary = entries.get(str(_slot),{})
	var t := Profile.project(_owner_control)
	var local := t.translated_local(rect.position)
	if entry.is_empty() or not Profile.geometry_matches(entry,local,rect.size,false):
		return fallback("geometry_mismatch")
	var regions: Dictionary = entry.get("regions",{})
	var region: Rect2i = regions.get(Profile.compact_state(mode),Rect2i())
	var crop: Rect2i = entry.crop
	var atlas := _profile.get_meta("atlas",null) as Texture2D
	if atlas == null or not Profile.region_valid(region,Vector2i(atlas.get_size()),crop):
		return fallback("unsupported_state")
	var destination: Rect2 = t.affine_inverse() * Rect2(crop)
	var binding := [atlas.get_rid(),region,destination]
	transform = _owner_control.get_transform()
	if binding != _binding:
		_atlas = atlas
		_destination = destination
		_region = Rect2(region)
		_binding = binding
		queue_redraw()
	status = "baked"
	sync_visibility()
	return true

func _draw() -> void:
	if _atlas != null and not _binding.is_empty():
		draw_texture_rect_region(_atlas,_destination,_region,Color.WHITE,false,true)
