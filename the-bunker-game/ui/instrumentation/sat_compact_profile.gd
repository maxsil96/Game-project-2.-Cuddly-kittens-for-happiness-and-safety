extends RefCounted
## First SAT CTRL compact skin bank. The existing DATA replay validates
## each actual geometry and state independently; this validates the
## complete bounded imported inventory before binding any owner.
const Shared = preload("res://ui/instrumentation/data_compact_profile.gd")
const Identity = preload("res://ui/instrumentation/data_bake_identity.gd")
const Shell = preload("res://ui/instrumentation/shell_baked_profile.gd")
const MODES = Shared.MODES
const PAD := 2
const SCHEMA := 1
const DIRECTORY := "res://generated/sat_compact_bake"
const ROLES := ["nav_satellite_data","nav_catalogue","nav_SAT-01","nav_SAT-02","nav_HF-01","nav_VHF-01",
	"contact_cancel","contact_catalogue","contact_leo_toggle","mode_current_std","mode_switch_std",
	"mode_current_lr","mode_switch_lr","swap_role","track","session","rack_apply","rack_cancel"]
const SOURCES := ["res://ui/satellite_page.gd","res://ui/main.gd","res://ui/mfd_shell.gd","res://project.godot",
	"res://ui/instrumentation/sat_compact_cap.gd","res://ui/instrumentation/sat_compact_profile.gd",
	"res://ui/instrumentation/compact_instrument_button.gd","res://ui/instrumentation/instrument_draw.gd",
	"res://ui/instrumentation/recessed_screen.gd","res://ui/instrumentation/instrument_typography.gd",
	"res://ui/instrumentation/data_compact_replay.gd","res://ui/instrumentation/data_compact_profile.gd",
	"res://ui/instrumentation/data_baked_profile.gd","res://ui/instrumentation/shell_baked_profile.gd",
	"res://ui/instrumentation/data_bake_identity.gd","res://ui/palettes.gd","res://ui/technical_font.tres",
	"res://ui/instrumentation/sat_bake_controller.gd","res://ui/presentation_resources.gd"]

static func path_for(driver: String, physical: Vector2i, palette: String) -> String:
	return "%s/%s_%dx%d_%s.tres" % [DIRECTORY,driver,physical.x,physical.y,palette]

static func source_paths() -> Array:
	return SOURCES.duplicate()

static func source_hashes() -> Dictionary:
	return Identity.current(source_paths(),"sat_compact")

static func regions_valid(entries: Dictionary, atlas_size: Vector2i, physical: Vector2i) -> bool:
	if entries.size() != ROLES.size() or atlas_size.x <= 0 or atlas_size.y <= 0 or atlas_size.x > 2048 or atlas_size.y > 2048:
		return false
	var bounds := Rect2i(Vector2i.ZERO,atlas_size)
	var screen := Rect2i(Vector2i.ZERO,physical)
	var occupied: Array[Rect2i] = []
	for role in ROLES:
		var entry: Dictionary = entries.get(role,{})
		var crop: Rect2i = entry.get("crop",Rect2i())
		if not crop.has_area() or not screen.encloses(crop):
			return false
		var regions: Dictionary = entry.get("regions",{})
		if regions.size() != MODES.size():
			return false
		for mode in MODES:
			var region: Rect2i = regions.get(str(mode),Rect2i())
			var padded := region.grow(PAD)
			if not Shell.region_valid(region,atlas_size,crop) or not bounds.encloses(padded):
				return false
			for prior in occupied:
				if prior.intersects(padded):
					return false
			occupied.append(padded)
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
