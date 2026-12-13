extends RefCounted
## Finite SAT live-housing bank. Values, legends, markers, lamp/focus
## suffixes and all native command surfaces remain authoritative.
const Static = preload("res://ui/instrumentation/sat_static_profile.gd")
const Shell = preload("res://ui/instrumentation/shell_baked_profile.gd")
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
const Identity = preload("res://ui/instrumentation/data_bake_identity.gd")
const Cartridge = preload("res://ui/instrumentation/data_baked_profile.gd")
const SCHEMA := 1
const PAD := 2
const DIRECTORY := "res://generated/sat_detail_bake"
const NUMBERS := ["azimuth","elevation","signal","noise","snr"]
const PAIR := ["pair_0","pair_1","pair_2"]
const CONDITIONS := ["condition_0","condition_1","condition_2","condition_3","condition_4"]
const HEATERS := ["heat_off","heat_anti_ice","heat_de_ice"]
const ROLES := NUMBERS + PAIR + CONDITIONS + HEATERS
const ENABLED_MODES := [BaseButton.DRAW_NORMAL,BaseButton.DRAW_HOVER,BaseButton.DRAW_PRESSED,BaseButton.DRAW_HOVER_PRESSED]

static func states(role: String) -> Array:
	if role in CONDITIONS:
		return ["off","on"]
	if role in HEATERS:
		var result: Array = ["disabled_selected","disabled_blocked"]
		for mode in ENABLED_MODES:
			result.append("enabled_%d" % mode)
		return result
	return ["housing"] if role in NUMBERS or role in PAIR else []

static func heater_state(button: Button, mode: int) -> String:
	# The native engine style and font underneath the prefix differ in
	# selected and preview-blocked states. Never map a synthetic disabled
	# mode onto an enabled engine backing, or vice versa.
	if button.disabled:
		if mode != BaseButton.DRAW_DISABLED:
			return ""
		return "disabled_selected" if bool(button.get("indicator_on")) else "disabled_blocked"
	return "enabled_%d" % mode if mode in ENABLED_MODES and not bool(button.get("indicator_on")) else ""

static func housing_roles(view: Control) -> Array:
	var result := CONDITIONS.duplicate()
	if not view._rack_preview:
		result.append_array(NUMBERS)
		if view._long_range:
			result.append_array(PAIR)
	return result

static func active_roles(view: Control) -> Array:
	var result := housing_roles(view)
	if not view._rack_preview:
		result.append_array(HEATERS)
	return result

static func path_for(driver: String,physical: Vector2i,palette: String) -> String:
	return "%s/%s_%dx%d_%s.tres" % [DIRECTORY,driver,physical.x,physical.y,palette]

static func source_paths() -> Array:
	var paths: Array = Static.source_paths()
	paths.append_array(["res://ui/instrumentation/sat_detail_profile.gd","res://ui/instrumentation/sat_detail_replay.gd"])
	return paths

static func source_hashes() -> Dictionary:
	return Identity.current(source_paths(),"sat_detail")

static func geometry(owner: CanvasItem,rect: Rect2) -> Dictionary:
	if not is_instance_valid(owner) or not owner.is_visible_in_tree() or not rect.has_area() or not Draw.compact_geometry_supported(owner):
		return {}
	var transform := owner.get_viewport().get_final_transform()*owner.get_global_transform_with_canvas()
	var t := transform*Transform2D(0.0,rect.position)
	var crop := Shell.crop_for(t,rect.size)
	if not crop.has_area() or not Rect2i(Vector2i.ZERO,owner.get_window().size).encloses(crop):
		return {}
	var ancestor: Node = owner
	while ancestor is CanvasItem:
		if ancestor is Control and ancestor.clip_contents:
			var control := ancestor as Control
			if not Cartridge.interior(Shell.project(control),Rect2(Vector2.ZERO,control.size)).encloses(crop):
				return {}
		ancestor = ancestor.get_parent()
	return {"axis_x":t.x,"axis_y":t.y,"origin":t.origin,"extent":rect.size,"rect":rect,"crop":crop,"vertical":false}

static func matches(entry: Dictionary,actual: Dictionary) -> bool:
	return Static.matches(entry,actual)

static func regions_valid(entries: Dictionary,atlas_size: Vector2i,physical: Vector2i) -> bool:
	if entries.size() != ROLES.size() or atlas_size.x <= 0 or atlas_size.y <= 0 or atlas_size.x > 2048 or atlas_size.y > 2048:
		return false
	var bounds := Rect2i(Vector2i.ZERO,atlas_size)
	var screen := Rect2i(Vector2i.ZERO,physical)
	var occupied: Array[Rect2i] = []
	var crops: Array[Rect2i] = []
	for role in ROLES:
		var entry: Dictionary = entries.get(role,{})
		var crop: Rect2i = entry.get("crop",Rect2i())
		if not crop.has_area() or not screen.encloses(crop):
			return false
		for other in crops:
			if other.intersects(crop):
				return false
		crops.append(crop)
		var regions: Dictionary = entry.get("regions",{})
		if regions.size() != states(role).size():
			return false
		for state in states(role):
			var region: Rect2i = regions.get(state,Rect2i())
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
