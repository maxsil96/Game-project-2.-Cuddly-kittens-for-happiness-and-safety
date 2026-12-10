extends "res://ui/mfd_softkey.gd"
## Shared tactile MFD renderer used by the production shell and visual workshop.
const BakedProfile = preload("res://ui/instrumentation/shell_baked_profile.gd")
var _baked_profile: Resource
var _baked_slot := -1
var _baked_enabled := false
var _skin_item: Node2D
var _skin_atlas: Texture2D
var _skin_destination := Rect2()
var _skin_region := Rect2()
var _skin_binding: Array = []
var _skin_status := "procedural"

func set_baked_profile(profile: Resource, slot: int, enabled: bool) -> void:
	_baked_profile = profile
	_baked_slot = slot
	_baked_enabled = enabled
	set_notify_transform(enabled)
	if enabled and profile != null and not is_instance_valid(_skin_item) and is_inside_tree():
		# Sibling keeps the unrotated control transform, including rail phase.
		# Containers ignore non-Control children.
		_skin_item = Node2D.new()
		_skin_item.name = "BakedSkin"
		_skin_item.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		_skin_item.hide()
		_skin_item.draw.connect(_paint_atlas)
		get_parent().add_child(_skin_item)
		get_parent().move_child(_skin_item,get_index())
		visibility_changed.connect(_sync_skin_visibility)
	if not enabled or profile == null:
		_fallback_skin("procedural" if not enabled else "missing_profile")
	queue_redraw()

func _paint_atlas() -> void:
	if _skin_atlas != null and not _skin_binding.is_empty():
		_skin_item.draw_texture_rect_region(_skin_atlas,_skin_destination,_skin_region,Color.WHITE,false,true)

func _sync_skin_visibility() -> void:
	if is_instance_valid(_skin_item):
		_skin_item.visible = is_visible_in_tree() and not _skin_binding.is_empty()

func baked_skin_status() -> String:
	return _skin_status

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and _baked_enabled and is_inside_tree():
		queue_redraw()

func _exit_tree() -> void:
	if is_instance_valid(_skin_item):
		_skin_item.hide()
		_skin_item.queue_free()
		_skin_item = null
	if visibility_changed.is_connected(_sync_skin_visibility):
		visibility_changed.disconnect(_sync_skin_visibility)
	_skin_atlas = null
	_skin_binding.clear()

func _fallback_skin(reason: String) -> bool:
	_skin_status = reason
	if is_instance_valid(_skin_item):
		_skin_item.hide()
		_skin_atlas = null
		_skin_binding.clear()
		_skin_item.queue_redraw()
	return false

# Ordinary sibling CanvasItem with identical local placement to native key.
# Retained commands change only when binding changes; redraw is coalesced.
func _draw_baked_skin(active: bool, down: bool, highlighted: bool) -> bool:
	if not _baked_enabled:
		return _fallback_skin("procedural")
	if _baked_profile == null or not is_instance_valid(_skin_item):
		return _fallback_skin("missing_profile")
	if _baked_profile.get_meta("palette","") != palette_id or _baked_profile.get_meta("logical",Vector2.ZERO) != get_viewport_rect().size:
		return _fallback_skin("profile_mismatch")
	var entries: Dictionary = _baked_profile.get_meta("entries",{})
	var entry: Dictionary = entries.get(str(_baked_slot),{})
	var t := BakedProfile.project(self)
	if entry.is_empty() or not BakedProfile.geometry_matches(entry,t,size,vertical):
		return _fallback_skin("geometry_mismatch")
	var state := BakedProfile.state_id(active,down,highlighted)
	var regions: Dictionary = entry.get("regions",{})
	var region: Rect2i = regions.get(state,Rect2i())
	var crop: Rect2i = entry.crop
	var atlas := _baked_profile.get_meta("atlas",null) as Texture2D
	if atlas == null or not BakedProfile.region_valid(region,Vector2i(atlas.get_size()),crop):
		return _fallback_skin("unsupported_state")
	var inverse := t.affine_inverse()
	var destination: Rect2 = inverse * Rect2(crop)
	var binding := [atlas.get_rid(),region,destination]
	_skin_item.transform = get_transform()
	if binding != _skin_binding:
		_skin_atlas = atlas
		_skin_destination = destination
		_skin_region = Rect2(region)
		_skin_binding = binding
		_skin_item.queue_redraw()
	_sync_skin_visibility()
	_skin_status = "baked"
	return true

func _draw() -> void:
	var extent := size
	if vertical:
		draw_set_transform(Vector2(0, size.y), -PI / 2)
		extent = Vector2(size.y, size.x)
	var active := not disabled
	var down := active and (flashing or get_draw_mode() == BaseButton.DRAW_PRESSED or get_draw_mode() == BaseButton.DRAW_HOVER_PRESSED)
	var hover := active and get_draw_mode() == BaseButton.DRAW_HOVER
	if not _draw_baked_skin(active, down, hover or subsystem_active):
		_paint_skin(extent, active, down, hover or subsystem_active)
	_paint_foreground(extent, active, down)
	draw_set_transform(Vector2.ZERO)

# Keep the original ordered physical construction and the live foreground
# independently callable for the developer-only offline bake experiment.
func _paint_skin(extent: Vector2, active: bool, down: bool, highlighted: bool) -> void:
	var bg := Palettes.color(palette_id, "background")
	var border := Palettes.color(palette_id, "border")
	var light := Palettes.color(palette_id, "border_bright")
	var dark := bg.darkened(0.55)
	var face := Palettes.color(palette_id, "panel_alt" if active else "panel")
	if highlighted:
		face = Palettes.color(palette_id, "active_bg")
	if down:
		face = face.lerp(bg, 0.14)
	var outer := Rect2(Vector2(0.5, 0.5), extent - Vector2.ONE)
	var cap := outer.grow(-2.0)
	if down:
		cap.position.y += 1.0
		cap.size.y -= 1.0
	draw_rect(outer, bg)
	draw_rect(outer, border, false)
	draw_rect(cap, face)
	var top := dark if down else light
	var bottom := light if down else dark
	if not active:
		top = border
		bottom = border
	if vertical:
		# Approved side key: former C, flush cap with recessed light channel.
		draw_rect(cap, border if not active else light, false)
		draw_line(Vector2(cap.position.x + 1, cap.position.y + 1), Vector2(cap.end.x - 1, cap.position.y + 1), dark if down else light)
		draw_rect(Rect2(cap.position, Vector2(2, cap.size.y)), border)
		draw_rect(Rect2(Vector2(cap.end.x - 2, cap.position.y), Vector2(2, cap.size.y)), border)
	else:
		# Approved horizontal key: cartridge with inset indicator, no lower light channel.
		draw_rect(cap, border)
		cap = cap.grow(-2.0)
		draw_rect(cap, face)
		_edges(cap, top, bottom, 1.0)
		draw_rect(cap.grow(-1.0), face.lerp(border, 0.35), false)

func _paint_foreground(extent: Vector2, active: bool, down: bool) -> void:
	var bg := Palettes.color(palette_id, "background")
	var border := Palettes.color(palette_id, "border")
	var light := Palettes.color(palette_id, "border_bright")
	var dark := bg.darkened(0.55)
	var accent := Palettes.color(palette_id, "accent")
	var bright := Palettes.color(palette_id, "text_bright")
	var muted := Palettes.color(palette_id, "muted")
	var font := get_theme_default_font()
	var ink := bright if active else muted
	var y_shift := 1.0 if down else 0.0
	if vertical:
		var legend := command + " " + key_hint if active else key_hint
		draw_string(font, Vector2(3, 14 + y_shift), legend, HORIZONTAL_ALIGNMENT_CENTER, extent.x - 6, 10, ink)
		if active:
			var channel := Rect2(6, extent.y - 5, extent.x - 12, 4)
			draw_rect(channel, dark)
			draw_line(Vector2(8, extent.y - 3), Vector2(extent.x - 8, extent.y - 3), accent if down else light, 1.0)
			if down:
				draw_line(Vector2(8, extent.y - 4), Vector2(extent.x - 8, extent.y - 4), accent, 1.0)
	else:
		var hint_baseline := 3.0 + font.get_ascent(10)
		draw_string(font, Vector2(7, hint_baseline + y_shift), key_hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, muted)
		if active:
			if detail.is_empty():
				var lamp := Rect2(extent.x - 21, 7 + y_shift, 12, 4)
				draw_rect(lamp.grow(1.0), dark)
				draw_rect(lamp, accent if subsystem_active or down else border)
				if subsystem_active or down:
					draw_line(lamp.position + Vector2(1, 0), Vector2(lamp.end.x - 1, lamp.position.y), accent.lightened(0.35))
			else:
				var layout := context_detail_layout(extent, font, detail, down)
				var lamp: Rect2 = layout.lamp
				draw_rect(lamp.grow(1.0), dark)
				draw_rect(lamp, accent)
				var text_area: Rect2 = layout.text_area
				draw_string(font, Vector2(text_area.position.x, layout.baseline), detail, HORIZONTAL_ALIGNMENT_RIGHT, text_area.size.x, 10, accent)
			var baseline := extent.y - 7.0 - font.get_descent(14) + y_shift
			draw_string(font, Vector2(5, baseline), command, HORIZONTAL_ALIGNMENT_CENTER, extent.x - 10, 14, ink)
			if subsystem_active:
				# Approved centered end lights, 10 logical px tall and 2 px wide.
				var cy := extent.y * 0.5
				for x in [2.0, extent.x - 2.0]:
					draw_line(Vector2(x, cy - 5.0), Vector2(x, cy + 5.0), accent, 2.0)
		else:
			var cy := extent.y - 6.0 - font.get_height(14) * 0.5
			draw_line(Vector2(extent.x * 0.5 - 8, cy), Vector2(extent.x * 0.5 + 8, cy), border)

# Contextual details share the top-right live foreground lane, not the
# baked skin. Fit within the inset cap, leaving the physical hint clear.
static func context_detail_layout(extent: Vector2, font: Font, value: String, down: bool) -> Dictionary:
	var fs := 10
	var shift := 1.0 if down else 0.0
	var baseline := 5.0 + font.get_ascent(fs) + shift
	var right := extent.x - 7.0
	var width := minf(ceilf(font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x), maxf(0.0, right - 41.0))
	var left := right - width
	return {"text_area": Rect2(left, baseline - font.get_ascent(fs), width, font.get_height(fs)),
		"baseline": baseline, "lamp": Rect2(left - 9.0, floorf(baseline - font.get_ascent(fs) * 0.5 - 2.0), 5, 4)}

func _edges(rect: Rect2, top: Color, bottom: Color, width: float) -> void:
	draw_line(rect.position, Vector2(rect.end.x, rect.position.y), top, width)
	draw_line(rect.position, Vector2(rect.position.x, rect.end.y), top, width)
	draw_line(Vector2(rect.position.x, rect.end.y), rect.end, bottom, width)
	draw_line(Vector2(rect.end.x, rect.position.y), rect.end, bottom, width)
