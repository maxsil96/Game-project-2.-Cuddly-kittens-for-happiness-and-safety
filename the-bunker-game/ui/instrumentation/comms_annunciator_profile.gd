extends RefCounted
## Offline central COMMS matrix candidate; no ordinary runtime activation.
const Static = preload("res://ui/instrumentation/comms_static_profile.gd")
const Shell = preload("res://ui/instrumentation/shell_baked_profile.gd")
const Identity = preload("res://ui/instrumentation/data_bake_identity.gd")
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
const Cartridge = preload("res://ui/instrumentation/data_baked_profile.gd")
const DIRECTORY := "res://generated/comms_annunciator_bake"
const SCHEMA := 1
const PAD := 2

static func source_paths() -> Array:
	var paths: Array = Static.SOURCES.duplicate()
	paths.append_array(["res://simulation/communications/communications_conditions.gd",
		"res://ui/instrumentation/comms_annunciator_profile.gd",
		"res://tests/comms_annunciator_bake_probe.gd","res://tests/comms_annunciator_cells_probe.gd"])
	return paths

static func source_hashes() -> Dictionary:
	return Identity.current(source_paths(),"comms_annunciator")

static func path_for(driver: String,physical: Vector2i,palette: String) -> String:
	return "%s/%s_%dx%d_%s.tres" % [DIRECTORY,driver,physical.x,physical.y,palette]

static func replay_phase(driver: String,physical: Vector2i,logical: Vector2) -> Vector2:
	if driver == "opengl3_angle" and physical == Vector2i(1366,768) and logical == Vector2(1067,600):
		return Vector2(-0.5,0.0)
	return Vector2.ZERO

static func states(cell: int) -> Array:
	return [0,1,2] if cell < 5 else ([0,2] if cell == 5 else [0])

static func state_key(cell: int,state: int) -> String:
	return "%d/%d" % [cell,state]

static func geometry(view: Control) -> Dictionary:
	if not is_instance_valid(view) or not bool(view.get("authored_radios")):
		return {}
	var owner: Control = view.get("_annunciator_canvas")
	if not is_instance_valid(owner) or not Draw.compact_geometry_supported(owner):
		return {}
	var bounds := Rect2()
	for i in range(10):
		var rect: Rect2 = view.call("_annunciator_cell",i)
		bounds = rect if i == 0 else bounds.merge(rect)
	bounds = bounds.grow(1.0)
	var t := Shell.project(owner)*Transform2D(0.0,bounds.position)
	var crop := Shell.crop_for(t,bounds.size)
	if not crop.has_area() or not Rect2i(Vector2i.ZERO,view.get_window().size).encloses(crop):
		return {}
	var ancestor: Node = owner
	while ancestor is CanvasItem:
		if ancestor is Control and ancestor.clip_contents:
			var control := ancestor as Control
			if not Cartridge.interior(Shell.project(control),Rect2(Vector2.ZERO,control.size)).encloses(crop):
				return {}
		ancestor = ancestor.get_parent()
	return {"axis_x":t.x,"axis_y":t.y,"origin":t.origin,"extent":bounds.size,"rect":bounds,"crop":crop,"vertical":false}

static func inventory_valid(geometry_entry: Dictionary,crops: Array,regions: Dictionary,atlas_size: Vector2i,physical: Vector2i) -> bool:
	if crops.size() != 10 or regions.size() != 21 or atlas_size.x <= 0 or atlas_size.y <= 0 or atlas_size.x > 2048 or atlas_size.y > 2048:
		return false
	var whole: Rect2i = geometry_entry.get("crop",Rect2i())
	var t := Transform2D(geometry_entry.get("axis_x",Vector2.ZERO),geometry_entry.get("axis_y",Vector2.ZERO),geometry_entry.get("origin",Vector2.ZERO))
	var extent: Vector2 = geometry_entry.get("extent",Vector2.ZERO)
	if not t.x.is_finite() or not t.y.is_finite() or not t.origin.is_finite() or not extent.is_finite() or t.x.x <= 0 or t.y.y <= 0 or not is_zero_approx(t.x.y) or not is_zero_approx(t.y.x) or extent.x <= 0 or extent.y <= 0:
		return false
	if not whole.has_area() or not Rect2i(Vector2i.ZERO,physical).encloses(whole) or not Shell.geometry_matches(geometry_entry,t,extent,false):
		return false
	var area := 0
	var used: Array[Rect2i] = []
	var bounds := Rect2i(Vector2i.ZERO,atlas_size)
	for i in range(10):
		var crop: Rect2i = crops[i]
		if not crop.has_area() or not whole.encloses(crop):
			return false
		for j in range(i):
			if crop.intersects(crops[j]):
				return false
		area += crop.get_area()
		for state in states(i):
			var region: Rect2i = regions.get(state_key(i,state),Rect2i())
			var padded := region.grow(PAD)
			if not Shell.region_valid(region,atlas_size,crop) or not bounds.encloses(padded):
				return false
			for prior in used:
				if prior.intersects(padded):
					return false
			used.append(padded)
	return area == whole.get_area() and used.size() == 21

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
	if atlas == null or Vector2i(atlas.get_size()) != profile.get_meta("atlas_size",Vector2i.ZERO) or not inventory_valid(profile.get_meta("geometry",{}),profile.get_meta("crops",[]),profile.get_meta("regions",{}),Vector2i(atlas.get_size()),physical):
		return null
	return profile
