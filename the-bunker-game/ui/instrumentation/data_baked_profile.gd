extends RefCounted
## DATA cartridge-only offline pilot. Independent of shell profile schema.
const ShellProfile = preload("res://ui/instrumentation/shell_baked_profile.gd")
const DIRECTORY := "res://generated/data_bake"
const SCHEMA := 1
const STATES := ["normal", "highlighted", "pressed", "highlighted_pressed"]
const SLOT_COUNT := 6
const PAD := 2
const SOURCES := ["res://ui/instrumentation/archive_art.gd",
	"res://ui/instrumentation/archive_cartridge_button.gd",
	"res://ui/instrumentation/data_baked_profile.gd", "res://ui/data_page.gd",
	"res://ui/palettes.gd", "res://ui/technical_font.tres",
	"res://ui/mfd_shell.gd", "res://project.godot"]

static func state_id(highlighted: bool, pressed: bool) -> String:
	if pressed:
		return "highlighted_pressed" if highlighted else "pressed"
	return "highlighted" if highlighted else "normal"

static func profile_path(driver: String, physical: Vector2i, palette: String) -> String:
	return "%s/%s_%dx%d_%s.tres" % [DIRECTORY, driver, physical.x, physical.y, palette]

static func source_hashes() -> Dictionary:
	var hashes := {}
	for path in SOURCES:
		if not FileAccess.file_exists(path):
			return {}
		hashes[path] = FileAccess.get_file_as_string(path).replace("\r\n", "\n").sha256_text()
	return hashes

# A physical rectangle fully covered by the owner (inward rounding).
static func interior(t: Transform2D, rect: Rect2) -> Rect2i:
	var start := Vector2i((t * rect.position).ceil())
	var end := Vector2i((t * rect.end).floor())
	return Rect2i(start, end - start)

static func geometry(button: Control, shelf: Control) -> Dictionary:
	if not is_instance_valid(shelf) or not button.is_inside_tree() or not button.is_visible_in_tree():
		return {}
	var t := ShellProfile.project(button)
	if t.x.x <= 0.0 or t.y.y <= 0.0 or not is_zero_approx(t.x.y) or not is_zero_approx(t.y.x):
		return {}
	var crop := ShellProfile.crop_for(t, button.size)
	if crop.size.x <= 0 or crop.size.y <= 0:
		return {}
	# Match the opaque background painted by DataPage._draw_shelf_housing.
	var backing := Rect2(4, 21, shelf.size.x - 8, maxf(0, shelf.size.y - 25))
	if not interior(ShellProfile.project(shelf), backing).encloses(crop):
		return {}
	var ancestor: Node = button
	while ancestor is Control:
		var control := ancestor as Control
		if control.clip_contents and not interior(ShellProfile.project(control), Rect2(Vector2.ZERO, control.size)).encloses(crop):
			return {}
		ancestor = control.get_parent()
	return {"axis_x":t.x, "axis_y":t.y, "origin":t.origin, "extent":button.size,
		"vertical":false, "crop":crop, "clip_contents":button.clip_contents}

static func matches(entry: Dictionary, actual: Dictionary) -> bool:
	if entry.is_empty() or actual.is_empty():
		return false
	var t := Transform2D(actual.axis_x, actual.axis_y, actual.origin)
	return ShellProfile.geometry_matches(entry, t, actual.extent, false) and entry.get("clip_contents", true) == actual.clip_contents

static func regions_valid(entries: Dictionary, atlas_size: Vector2i, physical: Vector2i) -> bool:
	if entries.size() != SLOT_COUNT or atlas_size.x <= 0 or atlas_size.y <= 0 or atlas_size.x > 2048 or atlas_size.y > 2048:
		return false
	var occupied: Array[Rect2i] = []
	var crops: Array[Rect2i] = []
	var bounds := Rect2i(Vector2i.ZERO, atlas_size)
	for slot in range(SLOT_COUNT):
		var entry: Dictionary = entries.get(str(slot), {})
		var crop: Rect2i = entry.get("crop", Rect2i())
		if crop.size.x <= 0 or crop.size.y <= 0 or not Rect2i(Vector2i.ZERO, physical).encloses(crop):
			return false
		for other in crops:
			if crop.intersects(other):
				return false
		crops.append(crop)
		var regions: Dictionary = entry.get("regions", {})
		if regions.size() != STATES.size():
			return false
		for state in STATES:
			var region: Rect2i = regions.get(state, Rect2i())
			var padded := region.grow(PAD)
			if not ShellProfile.region_valid(region, atlas_size, crop) or not bounds.encloses(padded):
				return false
			for other in occupied:
				if padded.intersects(other):
					return false
			occupied.append(padded)
	return true

# The optional provider is application-owned and caches only source hashes,
# never a Resource or a mutable view. Standalone callers still hash directly.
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
	# Developer-only pilot: fail closed when source fingerprints cannot be
	# read (e.g. exported source is absent). Export support is a later gate.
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
