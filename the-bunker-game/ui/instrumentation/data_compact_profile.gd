extends RefCounted
## Independent offline ARCHIVE compact cap bank. The native foreground and
## command surfaces remain authoritative. No runtime capture or atlas building.
const ShellProfile = preload("res://ui/instrumentation/shell_baked_profile.gd")
const Identity = preload("res://ui/instrumentation/data_bake_identity.gd")
const CartridgeProfile = preload("res://ui/instrumentation/data_baked_profile.gd")
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
const DIRECTORY := "res://generated/data_compact_bake"
const SCHEMA := 1
const ROLES := ["workspace_archive", "workspace_software", "register_prev",
	"register_next", "register_open", "header_sort", "header_expand", "header_index"]
const MODES := [BaseButton.DRAW_NORMAL, BaseButton.DRAW_HOVER, BaseButton.DRAW_PRESSED,
	BaseButton.DRAW_HOVER_PRESSED, BaseButton.DRAW_DISABLED]
const PAD := 2
const SOURCES := ["res://ui/data_page.gd", "res://ui/main.gd",
	"res://ui/instrumentation/data_compact_profile.gd", "res://ui/instrumentation/data_compact_replay.gd",
	"res://ui/instrumentation/instrument_draw.gd", "res://ui/instrumentation/archive_art.gd",
	"res://ui/palettes.gd", "res://ui/technical_font.tres", "res://ui/mfd_shell.gd", "res://project.godot",
	"res://ui/instrumentation/data_bake_identity.gd", "res://ui/instrumentation/data_baked_profile.gd"]

static func roles_for_reader(reader: bool) -> Array:
	var result := ROLES.slice(0, 5)
	if reader:
		result.append_array(["header_expand", "header_index"])
	else:
		result.append("header_sort")
	return result

static func profile_path(driver: String, physical: Vector2i, palette: String) -> String:
	return "%s/%s_%dx%d_%s.tres" % [DIRECTORY, driver, physical.x, physical.y, palette]

static func source_hashes() -> Dictionary:
	return Identity.current(SOURCES, "compact")

static func geometry(button: Button) -> Dictionary:
	if not is_instance_valid(button) or not button.is_inside_tree() or not button.is_visible_in_tree() or not Draw.compact_geometry_supported(button):
		return {}
	var t := ShellProfile.project(button)
	var crop := ShellProfile.crop_for(t, button.size)
	if not crop.has_area() or not Rect2i(Vector2i.ZERO, button.get_window().size).encloses(crop):
		return {}
	var ancestor: Node = button
	while ancestor is Control:
		var control := ancestor as Control
		if control.clip_contents and not CartridgeProfile.interior(ShellProfile.project(control), Rect2(Vector2.ZERO, control.size)).encloses(crop):
			return {}
		ancestor = control.get_parent()
	return {"axis_x":t.x, "axis_y":t.y, "origin":t.origin, "extent":button.size,
		"crop":crop, "vertical":false, "clip_contents":button.clip_contents}

static func regions_valid(entries: Dictionary, atlas_size: Vector2i, physical: Vector2i) -> bool:
	if entries.size() != ROLES.size() or atlas_size.x <= 0 or atlas_size.y <= 0 or atlas_size.x > 2048 or atlas_size.y > 2048:
		return false
	var occupied: Array[Rect2i] = []
	var bounds := Rect2i(Vector2i.ZERO, atlas_size)
	for role in ROLES:
		var entry: Dictionary = entries.get(role, {})
		var crop: Rect2i = entry.get("crop", Rect2i())
		if not crop.has_area() or not Rect2i(Vector2i.ZERO, physical).encloses(crop):
			return false
		var regions: Dictionary = entry.get("regions", {})
		if regions.size() != MODES.size():
			return false
		for mode in MODES:
			var region: Rect2i = regions.get(str(mode), Rect2i())
			var padded := region.grow(PAD)
			if not ShellProfile.region_valid(region, atlas_size, crop) or not bounds.encloses(padded):
				return false
			for other in occupied:
				if padded.intersects(other):
					return false
			occupied.append(padded)
	# SORT and INDEX do not coexist. Each actual role bank must be disjoint.
	for reader in [false, true]:
		var crops: Array[Rect2i] = []
		for role in roles_for_reader(reader):
			var crop: Rect2i = entries[role].crop
			for other in crops:
				if crop.intersects(other):
					return false
			crops.append(crop)
	return true

static func load_profile(driver: String, physical: Vector2i, palette: String, hash_provider: Callable = Callable(), timing: Dictionary = {}) -> Resource:
	var path := profile_path(driver, physical, palette)
	var started := Time.get_ticks_usec()
	var exists := ResourceLoader.exists(path)
	timing["exists_us"] = Time.get_ticks_usec() - started
	if not exists:
		return null
	started = Time.get_ticks_usec()
	var profile := ResourceLoader.load(path) as Resource
	timing["resource_us"] = Time.get_ticks_usec() - started
	if profile == null or profile.get_meta("schema", 0) != SCHEMA or profile.get_meta("driver", "") != driver or profile.get_meta("physical", Vector2i.ZERO) != physical or profile.get_meta("palette", "") != palette:
		return null
	started = Time.get_ticks_usec()
	var hashes: Dictionary = hash_provider.call() if hash_provider.is_valid() else source_hashes()
	timing["hash_us"] = Time.get_ticks_usec() - started
	if hashes.is_empty() or profile.get_meta("sources", {}) != hashes:
		return null
	started = Time.get_ticks_usec()
	var atlas := profile.get_meta("atlas", null) as Texture2D
	if atlas == null or Vector2i(atlas.get_size()) != profile.get_meta("atlas_size", Vector2i.ZERO):
		return null
	var valid := regions_valid(profile.get_meta("entries", {}), Vector2i(atlas.get_size()), physical)
	timing["regions_us"] = Time.get_ticks_usec() - started
	return profile if valid else null
