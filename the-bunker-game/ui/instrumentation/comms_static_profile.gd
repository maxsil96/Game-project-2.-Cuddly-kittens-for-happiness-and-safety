extends RefCounted
## First COMMS overview bank: existing native draw owners, opaque
## recesses and lower register construction only. No ordinary activation.
const Shell = preload("res://ui/instrumentation/shell_baked_profile.gd")
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
const Cartridge = preload("res://ui/instrumentation/data_baked_profile.gd")
const Identity = preload("res://ui/instrumentation/data_bake_identity.gd")
const SCHEMA := 2
const PAD := 2
const DIRECTORY := "res://generated/comms_static_bake"
const GROUPS := ["routes","SAT-01","SAT-02","HF-01","VHF-01","NET-01","NET-02","register"]
const ROLES := ["routes","SAT-01","SAT-02","HF-01","VHF-01","NET-01/display","NET-01/indicators","NET-02/display","NET-02/indicators","register"]
# The register has four native panels/feedback under one independent
# draw owner. The extra unit contains the native hairline perimeter.
const REGISTER_RECT := Rect2(371,304,586,147)
const SOURCES := ["res://ui/communications_overview.gd","res://ui/communications_page.gd",
	"res://ui/comms_asset_geometry.gd","res://ui/main.gd","res://ui/mfd_shell.gd","res://project.godot",
	"res://ui/instrumentation/comms_static_profile.gd","res://ui/instrumentation/recessed_screen.gd",
	"res://ui/instrumentation/instrument_draw.gd","res://ui/instrumentation/shell_baked_profile.gd",
	"res://ui/instrumentation/data_baked_profile.gd","res://ui/instrumentation/data_bake_identity.gd",
	"res://ui/palettes.gd","res://ui/technical_font.tres"]

static func source_hashes() -> Dictionary:
	return Identity.current(SOURCES,"comms_static")

static func path_for(driver: String,physical: Vector2i,palette: String) -> String:
	return "%s/%s_%dx%d_%s.tres" % [DIRECTORY,driver,physical.x,physical.y,palette]

# The standard-context alignment screen proved this phase for the
# laptop ANGLE target only (routes and SAT-01). All other targets
# retain zero phase and must pass their own full raster gate. Profile
# identity and per-role projected geometry remain mandatory.
static func replay_phase(driver: String,physical: Vector2i,logical: Vector2) -> Vector2:
	if driver == "opengl3_angle" and physical == Vector2i(1366,768) and logical == Vector2(1067,600):
		return Vector2(-0.5,0.0)
	return Vector2.ZERO

static func atlas_limit(physical: Vector2i) -> Vector2i:
	return Vector2i(4096,2048) if physical == Vector2i(2560,1440) else Vector2i(2048,2048)

static func group_for(role: String) -> String:
	return role.get_slice("/",0)

static func roles_for(group: String) -> Array:
	var result := []
	for role in ROLES:
		if group_for(role) == group:
			result.append(role)
	return result

static func owner(view: Control,group: String) -> Control:
	match group:
		"routes": return view._routes_canvas
		"register": return view._register_canvas
		_: return view._equipment_canvases.get(group) as Control

static func rect_for(view: Control,role: String) -> Rect2:
	match role:
		"routes": return (view.AUTHORED_ROUTE_CORRIDOR as Rect2).grow(1.0)
		"register": return REGISTER_RECT
	var group := group_for(role)
	if group in view.ANTENNAS:
		return (view._antenna_display_rect(group) as Rect2).grow(1.0)
	if group in view.RACKS:
		var rect: Rect2 = view._rack_display_rect(group) if role.ends_with("/display") else view._rack_indicator_rect(group)
		return rect.grow(1.0)
	return Rect2()

static func geometry(view: Control,role: String) -> Dictionary:
	if role not in ROLES or not view.authored_radios:
		return {}
	var target := owner(view,group_for(role))
	if not is_instance_valid(target) or not target.is_visible_in_tree() or not Draw.compact_geometry_supported(target):
		return {}
	var rect := rect_for(view,role)
	var transform := Shell.project(target)*Transform2D(0.0,rect.position)
	var crop := Shell.crop_for(transform,rect.size)
	if not crop.has_area() or not Rect2i(Vector2i.ZERO,view.get_window().size).encloses(crop):
		return {}
	var ancestor: Node = target
	while ancestor is CanvasItem:
		if ancestor is Control and ancestor.clip_contents:
			var control := ancestor as Control
			if not Cartridge.interior(Shell.project(control),Rect2(Vector2.ZERO,control.size)).encloses(crop):
				return {}
		ancestor = ancestor.get_parent()
	return {"axis_x":transform.x,"axis_y":transform.y,"origin":transform.origin,"extent":rect.size,"rect":rect,"crop":crop,"vertical":false}

static func matches(entry: Dictionary,actual: Dictionary) -> bool:
	if entry.is_empty() or actual.is_empty() or entry.get("rect") != actual.get("rect"):
		return false
	return Shell.geometry_matches(entry,Transform2D(actual.axis_x,actual.axis_y,actual.origin),actual.extent,false)

static func regions_valid(entries: Dictionary,extent: Vector2i,physical: Vector2i) -> bool:
	var limit := atlas_limit(physical)
	if entries.size() != ROLES.size() or extent.x <= 0 or extent.y <= 0 or extent.x > limit.x or extent.y > limit.y:
		return false
	var bounds := Rect2i(Vector2i.ZERO,extent)
	var screen := Rect2i(Vector2i.ZERO,physical)
	var occupied: Array[Rect2i] = []
	for role in ROLES:
		var entry: Dictionary = entries.get(role,{})
		var region: Rect2i = entry.get("region",Rect2i())
		var crop: Rect2i = entry.get("crop",Rect2i())
		var rect: Rect2 = entry.get("rect",Rect2())
		if not rect.has_area() or not screen.encloses(crop) or not Shell.region_valid(region,extent,crop) or not bounds.encloses(region.grow(PAD)):
			return false
		for prior in occupied:
			if prior.intersects(region.grow(PAD)):
				return false
		occupied.append(region.grow(PAD))
	return true

static func load_profile(driver: String,physical: Vector2i,logical: Vector2,palette: String) -> Resource:
	var path := path_for(driver,physical,palette)
	if not ResourceLoader.exists(path):
		return null
	var profile := ResourceLoader.load(path) as Resource
	if profile == null or profile.get_meta("schema",0) != SCHEMA or profile.get_meta("driver","") != driver or profile.get_meta("physical",Vector2i.ZERO) != physical or profile.get_meta("logical",Vector2.ZERO) != logical or profile.get_meta("palette","") != palette:
		return null
	if profile.get_meta("replay_phase",Vector2.INF) != replay_phase(driver,physical,logical):
		return null
	var hashes := source_hashes()
	if not Identity.valid_hashes(SOURCES,hashes) or profile.get_meta("sources",{}) != hashes:
		return null
	var atlas := profile.get_meta("atlas",null) as Texture2D
	if atlas == null or Vector2i(atlas.get_size()) != profile.get_meta("atlas_size",Vector2i.ZERO) or not regions_valid(profile.get_meta("entries",{}),Vector2i(atlas.get_size()),physical):
		return null
	return profile

# A replay owner must be an independent, transform-identical child of
# the original painter, immediately behind its native foreground.
# Validate a whole group atomically so native fallback never loses a fill
# or leaves a partially baked rack.
static func commands(view: Control,profile: Resource,group: String,target: Control,layer: Control) -> Array:
	if not view.authored_radios or profile.get_meta("palette","") != view.palette_id or profile.get_meta("physical",Vector2i.ZERO) != view.get_window().size or profile.get_meta("logical",Vector2.ZERO) != view.get_viewport_rect().size or profile.get_meta("driver","") != RenderingServer.get_current_rendering_driver_name() or target != owner(view,group):
		return []
	if not is_instance_valid(target) or not is_instance_valid(layer) or layer.get_parent() != target or not layer.show_behind_parent or not Draw.compact_geometry_supported(layer):
		return []
	if profile.get_meta("replay_phase",Vector2.INF) != replay_phase(RenderingServer.get_current_rendering_driver_name(),view.get_window().size,view.get_viewport_rect().size):
		return []
	var transform := Shell.project(target)
	var replay_transform := Shell.project(layer)
	if not Shell.near(transform.x,replay_transform.x) or not Shell.near(transform.y,replay_transform.y) or not Shell.near(transform.origin,replay_transform.origin):
		return []
	var entries: Dictionary = profile.get_meta("entries",{})
	var atlas := profile.get_meta("atlas",null) as Texture2D
	if atlas == null:
		return []
	var result := []
	for role in roles_for(group):
		var actual := geometry(view,role)
		var entry: Dictionary = entries.get(role,{})
		if not matches(entry,actual):
			return []
		var region: Rect2i = entry.get("region",Rect2i())
		var crop: Rect2i = actual.crop
		if not Shell.region_valid(region,Vector2i(atlas.get_size()),crop):
			return []
		# Destination coordinates are native integer physical pixels.
		# Apply the inverse projection as a draw transform instead of
		# placing a fractional rectangle in the scaled body coordinates.
		result.append([Rect2(crop),Rect2(region)])
	return result
