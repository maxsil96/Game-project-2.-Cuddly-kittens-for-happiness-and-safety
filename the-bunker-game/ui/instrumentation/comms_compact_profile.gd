extends RefCounted
## COMMS grouped equipment cap candidate. Offline descriptor only; ordinary
## gameplay still uses its existing grouped native painter.
const Static = preload("res://ui/instrumentation/comms_static_profile.gd")
const Shared = preload("res://ui/instrumentation/data_compact_profile.gd")
const Shell = preload("res://ui/instrumentation/shell_baked_profile.gd")
const Identity = preload("res://ui/instrumentation/data_bake_identity.gd")
const DIRECTORY := "res://generated/comms_compact_bake"
const SCHEMA := 1
const MODES = Shared.MODES
const PAD := 2
const ROLES := ["SAT-01/off","SAT-01/anti","SAT-01/deice","SAT-01/target","SAT-01/assign","SAT-01/track","SAT-01/connect","SAT-01/upload","SAT-01/power",
	"SAT-02/off","SAT-02/anti","SAT-02/deice","SAT-02/target","SAT-02/assign","SAT-02/track","SAT-02/connect","SAT-02/upload","SAT-02/power",
	"HF-01/channel","HF-01/assign","HF-01/connect","HF-01/query","HF-01/power",
	"VHF-01/channel","VHF-01/assign","VHF-01/connect","VHF-01/query","VHF-01/power","NET-01/power","NET-02/power"]

static func source_paths() -> Array:
	var paths: Array = Static.SOURCES.duplicate()
	paths.append_array(["res://ui/instrumentation/comms_compact_profile.gd",
		"res://ui/instrumentation/compact_instrument_button.gd","res://ui/instrumentation/data_compact_profile.gd",
		"res://tests/comms_compact_bake_probe.gd"])
	return paths

static func source_hashes() -> Dictionary:
	return Identity.current(source_paths(),"comms_compact")

static func path_for(driver: String,physical: Vector2i,palette: String) -> String:
	return "%s/%s_%dx%d_%s.tres" % [DIRECTORY,driver,physical.x,physical.y,palette]

# Independently passed the compact standard-context Quick gate on laptop.
# Other targets remain zero pending their own native raster verification.
static func replay_phase(driver: String,physical: Vector2i,logical: Vector2) -> Vector2:
	if driver == "opengl3_angle" and physical == Vector2i(1366,768) and logical == Vector2(1067,600):
		return Vector2(-0.5,0.0)
	return Vector2.ZERO

static func has_lamp(role: String) -> bool:
	return role.begins_with("SAT-") and role.get_slice("/",1) in ["off","anti","deice"]

static func state_key(mode: int,lit: bool) -> String:
	return "%d/%d" % [mode,int(lit)]

static func regions_valid(entries: Dictionary,extent: Vector2i,physical: Vector2i) -> bool:
	if entries.size() != ROLES.size() or extent.x <= 0 or extent.y <= 0 or extent.x > 2048 or extent.y > 2048:
		return false
	var bounds := Rect2i(Vector2i.ZERO,extent)
	var screen := Rect2i(Vector2i.ZERO,physical)
	var crops: Array[Rect2i] = []
	var occupied: Array[Rect2i] = []
	for role in ROLES:
		var entry: Dictionary = entries.get(role,{})
		var crop: Rect2i = entry.get("crop",Rect2i())
		if not crop.has_area() or not screen.encloses(crop) or entry.get("lamp",null) != has_lamp(role):
			return false
		var t := Transform2D(entry.get("axis_x",Vector2.ZERO),entry.get("axis_y",Vector2.ZERO),entry.get("origin",Vector2.ZERO))
		var size: Vector2 = entry.get("extent",Vector2.ZERO)
		if not t.x.is_finite() or not t.y.is_finite() or not t.origin.is_finite() or not size.is_finite() or t.x.x <= 0 or t.y.y <= 0 or not is_zero_approx(t.x.y) or not is_zero_approx(t.y.x) or size.x <= 0 or size.y <= 0 or not Shell.geometry_matches(entry,t,size,false):
			return false
		for prior in crops:
			if prior.intersects(crop):
				return false
		crops.append(crop)
		var regions: Dictionary = entry.get("regions",{})
		if regions.size() != MODES.size()*(2 if has_lamp(role) else 1):
			return false
		for mode in MODES:
			for lit in ([false,true] if has_lamp(role) else [false]):
				var region: Rect2i = regions.get(state_key(int(mode),lit),Rect2i())
				var padded := region.grow(PAD)
				if not Shell.region_valid(region,extent,crop) or not bounds.encloses(padded):
					return false
				for prior in occupied:
					if prior.intersects(padded):
						return false
				occupied.append(padded)
	return occupied.size() == 180

static func load_profile(driver: String,physical: Vector2i,logical: Vector2,palette: String) -> Resource:
	var path := path_for(driver,physical,palette)
	if not ResourceLoader.exists(path):
		return null
	var profile := ResourceLoader.load(path) as Resource
	if profile == null or profile.get_meta("schema",0) != SCHEMA or profile.get_meta("driver","") != driver or profile.get_meta("physical",Vector2i.ZERO) != physical or profile.get_meta("logical",Vector2.ZERO) != logical or profile.get_meta("palette","") != palette or profile.get_meta("replay_phase",Vector2.INF) != replay_phase(driver,physical,logical):
		return null
	var hashes := source_hashes()
	if not Identity.valid_hashes(source_paths(),hashes) or profile.get_meta("sources",{}) != hashes:
		return null
	var atlas := profile.get_meta("atlas",null) as Texture2D
	if atlas == null or Vector2i(atlas.get_size()) != profile.get_meta("atlas_size",Vector2i.ZERO) or not regions_valid(profile.get_meta("entries",{}),Vector2i(atlas.get_size()),physical):
		return null
	return profile
