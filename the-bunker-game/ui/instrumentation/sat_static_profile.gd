extends RefCounted
## Offline SAT construction/reference bank. The existing static CanvasItems
## are independent of their foreground. Replay their native order, never
## composite a live reading, native input surface or marker into a texture.
const Compact = preload("res://ui/instrumentation/sat_compact_profile.gd")
const Shell = preload("res://ui/instrumentation/shell_baked_profile.gd")
const Identity = preload("res://ui/instrumentation/data_bake_identity.gd")
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
const Cartridge = preload("res://ui/instrumentation/data_baked_profile.gd")
const SCHEMA := 1
const PAD := 2
const DIRECTORY := "res://generated/sat_static_bake"
const ROLES := ["header","path","sky_fascia","contact_fascia","feedback","console","sky_grid"]
const GROUPS := ["face","console","sky_grid"]
const FACE_ROLES := ["header","path","sky_fascia","contact_fascia","feedback"]
# Include one logical unit around width-one native outlines.
const RECTS := {"header":Rect2(3,3,954,40),"path":Rect2(359,46,598,37),
	"sky_fascia":Rect2(3,46,352,361),"contact_fascia":Rect2(359,85,212,322),
	"feedback":Rect2(359,411,598,36),"console":Rect2(575,85,382,322),
	"sky_grid":Rect2(0,0,334,327)}

static func path_for(driver: String, physical: Vector2i, palette: String) -> String:
	return "%s/%s_%dx%d_%s.tres" % [DIRECTORY,driver,physical.x,physical.y,palette]

static func source_paths() -> Array:
	var paths: Array = Compact.source_paths()
	paths.append_array(["res://ui/instrumentation/sat_static_profile.gd","res://ui/instrumentation/sat_static_replay.gd"])
	return paths

static func source_hashes() -> Dictionary:
	return Identity.current(source_paths(),"sat_static")

static func roles_for(group: String) -> Array:
	return FACE_ROLES.duplicate() if group == "face" else [group]

static func group_owner(view: Control, group: String) -> CanvasItem:
	match group:
		"face": return view._face
		"console": return view._normal_readings
		"sky_grid": return view._sky._grid_layer
	return null

static func native_painter(view: Control, group: String) -> Callable:
	match group:
		"face": return Callable(view,"_paint_face")
		"console": return Callable(view,"_paint_console")
		"sky_grid": return Callable(view._sky,"_draw_grid")
	return Callable()

static func active_groups(view: Control) -> Array:
	var result := ["face"]
	if not view._rack_preview:
		result.append("console")
	if view._sky.show_terrain:
		result.append("sky_grid")
	return result

static func geometry(view: Control, role: String) -> Dictionary:
	var group := "face" if role in FACE_ROLES else role
	var owner := group_owner(view,group)
	if not is_instance_valid(owner) or not owner.is_visible_in_tree() or not Draw.compact_geometry_supported(owner):
		return {}
	if group == "console" and view._rack_preview:
		return {}
	if group == "sky_grid" and (not view._sky.show_terrain or view._sky.size != Vector2(334,327)):
		return {}
	var rect: Rect2 = RECTS.get(role,Rect2())
	if not rect.has_area():
		return {}
	var transform := owner.get_viewport().get_final_transform()*owner.get_global_transform_with_canvas()
	var t := transform*Transform2D(0.0,rect.position)
	var crop := Shell.crop_for(t,rect.size)
	if not crop.has_area() or not Rect2i(Vector2i.ZERO,view.get_window().size).encloses(crop):
		return {}
	var ancestor: Node = owner
	while ancestor is CanvasItem:
		if ancestor is Control and ancestor.clip_contents:
			var control := ancestor as Control
			if not Cartridge.interior(Shell.project(control),Rect2(Vector2.ZERO,control.size)).encloses(crop):
				return {}
		ancestor = ancestor.get_parent()
	return {"axis_x":t.x,"axis_y":t.y,"origin":t.origin,"extent":rect.size,"rect":rect,"crop":crop,"vertical":false}

static func matches(entry: Dictionary, actual: Dictionary) -> bool:
	if entry.is_empty() or actual.is_empty() or entry.get("rect") != actual.get("rect"):
		return false
	var t := Transform2D(actual.axis_x,actual.axis_y,actual.origin)
	return Shell.geometry_matches(entry,t,actual.extent,false)

# Desktop's unscaled native header is wider than 2048 physical pixels.
# Keep the existing laptop/cyberdeck bound; only this desktop bank needs
# a wider single page. Actual used extent, not the limit, is allocated.
static func atlas_limit(physical: Vector2i) -> Vector2i:
	return Vector2i(4096,2048) if physical == Vector2i(2560,1440) else Vector2i(2048,2048)

static func regions_valid(entries: Dictionary, atlas_size: Vector2i, physical: Vector2i) -> bool:
	var limit := atlas_limit(physical)
	if entries.size() != ROLES.size() or atlas_size.x <= 0 or atlas_size.y <= 0 or atlas_size.x > limit.x or atlas_size.y > limit.y:
		return false
	var bounds := Rect2i(Vector2i.ZERO,atlas_size)
	var screen := Rect2i(Vector2i.ZERO,physical)
	var occupied: Array[Rect2i] = []
	var face_crops: Array[Rect2i] = []
	for role in ROLES:
		var entry: Dictionary = entries.get(role,{})
		var crop: Rect2i = entry.get("crop",Rect2i())
		var region: Rect2i = entry.get("region",Rect2i())
		var padded := region.grow(PAD)
		if entry.get("rect") != RECTS[role] or not screen.encloses(crop) or not Shell.region_valid(region,atlas_size,crop) or not bounds.encloses(padded):
			return false
		for prior in occupied:
			if prior.intersects(padded):
				return false
		occupied.append(padded)
		if role in FACE_ROLES:
			for prior in face_crops:
				if prior.intersects(crop):
					return false
			face_crops.append(crop)
	# Sky reference intentionally composites over its native fascia.
	return true

static func load_profile(driver: String, physical: Vector2i, logical: Vector2, palette: String, hash_provider: Callable = Callable(), timing: Dictionary = {}) -> Resource:
	var path := path_for(driver,physical,palette)
	var started := Time.get_ticks_usec()
	var exists := ResourceLoader.exists(path)
	timing["exists_us"] = Time.get_ticks_usec()-started
	if not exists:
		return null
	started = Time.get_ticks_usec()
	var profile := ResourceLoader.load(path) as Resource
	timing["load_us"] = Time.get_ticks_usec()-started
	if profile == null or profile.get_meta("schema",0) != SCHEMA or profile.get_meta("driver","") != driver or profile.get_meta("physical",Vector2i.ZERO) != physical or profile.get_meta("logical",Vector2.ZERO) != logical or profile.get_meta("palette","") != palette:
		return null
	started = Time.get_ticks_usec()
	var hashes: Dictionary = hash_provider.call() if hash_provider.is_valid() else source_hashes()
	timing["hash_us"] = Time.get_ticks_usec()-started
	if not Identity.valid_hashes(source_paths(),hashes) or profile.get_meta("sources",{}) != hashes:
		return null
	started = Time.get_ticks_usec()
	var atlas := profile.get_meta("atlas",null) as Texture2D
	if atlas == null or Vector2i(atlas.get_size()) != profile.get_meta("atlas_size",Vector2i.ZERO) or not regions_valid(profile.get_meta("entries",{}),Vector2i(atlas.get_size()),physical):
		return null
	timing["validate_us"] = Time.get_ticks_usec()-started
	return profile
