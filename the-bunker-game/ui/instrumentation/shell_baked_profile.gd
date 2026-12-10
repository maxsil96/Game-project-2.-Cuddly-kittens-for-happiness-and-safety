extends RefCounted
## Experimental imported atlas contract. No generation/readback in production.
const DIRECTORY := "res://generated/shell_bake"
const SCHEMA := 3
const SLOT_COUNT := 12
const REGION_COUNT := 59
const SOURCES := ["res://ui/instrumentation/instrument_softkey.gd","res://ui/palettes.gd","res://ui/mfd_shell.gd","res://ui/instrumentation/shell_baked_profile.gd","res://ui/instrumentation/instrument_draw.gd","res://ui/instrumentation/instrument_alert_bar.gd","res://ui/instrumentation/instrument_maintenance_toggle.gd","res://ui/instrumentation/shell_compact_skin.gd","res://ui/alert_bar.gd","res://ui/maintenance_style.gd","res://ui/maintenance_toggle.gd","res://ui/instrumentation/console_fascia.gd"]
const STATES := ["disabled","normal","selected","pressed","selected_pressed"]
const EPS := 0.001

static func profile_path(driver: String, physical: Vector2i, palette: String) -> String:
	return "%s/%s_%dx%d_%s.tres" % [DIRECTORY,driver,physical.x,physical.y,palette]

static func source_hashes() -> Dictionary:
	var hashes := {}
	for path in SOURCES:
		hashes[path] = FileAccess.get_file_as_string(path).replace("\r\n","\n").sha256_text()
	return hashes

static func source_matches(hashes: Dictionary) -> bool:
	for path in SOURCES:
		if not hashes.has(path) or str(hashes[path]).length() != 64:
			return false
		if FileAccess.file_exists(path) and FileAccess.get_file_as_string(path).replace("\r\n","\n").sha256_text() != hashes[path]:
			return false
	return true

static func load_profile(driver: String, physical: Vector2i, palette: String) -> Resource:
	var path := profile_path(driver,physical,palette)
	if not ResourceLoader.exists(path):
		return null
	var resource := ResourceLoader.load(path) as Resource
	if resource == null or resource.get_meta("schema",0) != SCHEMA or resource.get_meta("driver","") != driver or resource.get_meta("palette","") != palette:
		return null
	if resource.get_meta("physical",Vector2i.ZERO) != physical or not source_matches(resource.get_meta("sources",{})):
		return null
	var atlas := resource.get_meta("atlas",null) as Texture2D
	if atlas == null or Vector2i(atlas.get_size()) != resource.get_meta("atlas_size",Vector2i.ZERO):
		return null
	return resource

static func state_id(active: bool, down: bool, highlighted: bool) -> String:
	if not active:
		return "" if highlighted else "disabled"
	if down:
		return "selected_pressed" if highlighted else "pressed"
	return "selected" if highlighted else "normal"

static func compact_state(mode: int) -> String:
	match mode:
		BaseButton.DRAW_DISABLED: return "disabled"
		BaseButton.DRAW_HOVER: return "selected"
		BaseButton.DRAW_PRESSED: return "pressed"
		BaseButton.DRAW_HOVER_PRESSED: return "selected_pressed"
	return "normal"

static func compact_mode(state: String) -> int:
	match state:
		"disabled": return BaseButton.DRAW_DISABLED
		"selected": return BaseButton.DRAW_HOVER
		"pressed": return BaseButton.DRAW_PRESSED
		"selected_pressed": return BaseButton.DRAW_HOVER_PRESSED
	return BaseButton.DRAW_NORMAL

static func slot_states(slot: int) -> Array:
	return STATES.slice(1) if slot == 10 else STATES

static func project(control: Control) -> Transform2D:
	return control.get_viewport().get_final_transform() * control.get_global_transform_with_canvas()

static func near(a: Vector2,b: Vector2) -> bool:
	return absf(a.x-b.x) <= EPS and absf(a.y-b.y) <= EPS

static func crop_for(t: Transform2D, extent: Vector2) -> Rect2i:
	var end := t * extent
	var start := Vector2i(t.origin.floor())
	return Rect2i(start,Vector2i(end.ceil())-start)

static func geometry_matches(entry: Dictionary, t: Transform2D, extent: Vector2, vertical: bool) -> bool:
	if not near(t.x,entry.get("axis_x",Vector2.ZERO)) or not near(t.y,entry.get("axis_y",Vector2.ZERO)):
		return false
	if not near(t.origin,entry.get("origin",Vector2.ZERO)) or extent != entry.get("extent",Vector2.ZERO) or vertical != entry.get("vertical",false):
		return false
	return crop_for(t,extent) == entry.get("crop",Rect2i())

static func region_valid(region: Rect2i, atlas_size: Vector2i, crop: Rect2i) -> bool:
	return region.size == crop.size and region.size.x > 0 and region.size.y > 0 and Rect2i(Vector2i.ZERO,atlas_size).encloses(region)
