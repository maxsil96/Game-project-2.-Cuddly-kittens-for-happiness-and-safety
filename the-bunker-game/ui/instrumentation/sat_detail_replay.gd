extends RefCounted
## Explicit detail paint hooks on the existing live owners. Native order
## is unchanged: skin then live suffix, on the same CanvasItem. For heater
## caps the native engine backing is already painted before custom _draw.
## No polling, capture, readback or profile acquisition in these hooks.
const Profile = preload("res://ui/instrumentation/sat_detail_profile.gd")
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
var profile: Resource
var stage := "native"
var condition_mask := -1
var numeric_variant := -1
var observed := {}
var statuses := {}

func numeric_role(rect: Rect2) -> String:
	if rect.position == Vector2(584,199):
		return "azimuth"
	if rect.position == Vector2(768,199):
		return "elevation"
	if rect.position == Vector2(584,303):
		return "signal"
	if rect.position == Vector2(706,303):
		return "noise"
	if rect.position == Vector2(828,303):
		return "snr"
	return ""

# Visual-only diagnostic overrides. Ordinary usage keeps both at -1.
func numeric_value(role: String,value: Variant) -> Variant:
	if numeric_variant < 0 or role not in Profile.NUMBERS:
		return value
	var index: int = Profile.NUMBERS.find(role)
	match numeric_variant:
		0: return null
		1: return [359.9,89.9,-112.7,-138.4,25.7][index]
		2: return [0.0,0.1,-3.0,-99.9,-12.1][index]
	return value

func condition_lit(index: int,actual: bool) -> bool:
	return actual if condition_mask < 0 else bool(condition_mask & (1 << index))

func hide_foreground(role: String) -> bool:
	return role in Profile.ROLES and stage in ["blank","prefix"]

func _observe(owner: CanvasItem,role: String,rect: Rect2,state: String) -> Dictionary:
	var geometry := Profile.geometry(owner,rect)
	observed[role] = {"geometry":geometry,"state":state}
	return geometry

func _replay(owner: CanvasItem,role: String,actual: Dictionary,state: String,palette: String) -> bool:
	statuses[role] = "procedural"
	if stage != "replay" or profile == null or state not in Profile.states(role):
		return false
	var view: Variant = _view_ref.get_ref() if _view_ref != null else null
	if not is_instance_valid(view) or (view._rack_preview and role not in Profile.CONDITIONS):
		return false
	if profile.get_meta("palette","") != palette or profile.get_meta("physical",Vector2i.ZERO) != owner.get_window().size or profile.get_meta("logical",Vector2.ZERO) != owner.get_viewport().get_visible_rect().size or profile.get_meta("driver","") != RenderingServer.get_current_rendering_driver_name():
		return false
	var entries: Dictionary = profile.get_meta("entries",{})
	var entry: Dictionary = entries.get(role,{})
	if not Profile.matches(entry,actual):
		return false
	var regions: Dictionary = entry.get("regions",{})
	var region: Rect2i = regions.get(state,Rect2i())
	var atlas := profile.get_meta("atlas",null) as Texture2D
	var crop: Rect2i = actual.crop
	if atlas == null or not Profile.Shell.region_valid(region,Vector2i(atlas.get_size()),crop):
		return false
	var transform := owner.get_viewport().get_final_transform()*owner.get_global_transform_with_canvas()
	var destination: Rect2 = transform.affine_inverse()*Rect2(crop)
	owner.draw_texture_rect_region(atlas,destination,Rect2(region),Color.WHITE,false,true)
	statuses[role] = "baked"
	return true

func paint_recess(owner: CanvasItem,role: String,rect: Rect2) -> bool:
	if role not in Profile.NUMBERS and role not in Profile.PAIR:
		return false
	var actual := _observe(owner,role,rect,"housing")
	if stage == "blank":
		return true
	# Both live owners inherit the SAT palette; the supplied profile is
	# checked against the actual view palette set by the binding below.
	return _replay(owner,role,actual,"housing",_palette())

var _view_ref: WeakRef

func bind_view(view: Control) -> void:
	_view_ref = weakref(view)

func _palette() -> String:
	var view: Variant = _view_ref.get_ref() if _view_ref != null else null
	return str(view.get("palette_id")) if is_instance_valid(view) else ""

func paint_condition(owner: CanvasItem,index: int,plan: Dictionary,lit: bool) -> bool:
	var role := "condition_%d" % index
	var rect: Rect2 = plan.rect
	var state := "on" if lit else "off"
	var actual := _observe(owner,role,rect.grow(1.0),state)
	if stage == "blank":
		return true
	if stage == "prefix":
		Draw.draw_ordered_skin(owner,plan.source,false)
		return true
	if _replay(owner,role,actual,state,_palette()):
		Draw._draw_annunciator_caption(owner,plan)
		return true
	return false

func paint_heater(mode: int,indicator: bool,focused: bool,button: Button,role: String) -> bool:
	var state := Profile.heater_state(button,mode)
	var actual := _observe(button,role,Rect2(Vector2.ZERO,button.size),state)
	if stage != "replay":
		return false
	var font := Draw.P.technical_font()
	var palette := str(button.get("palette_id"))
	if palette != _palette():
		return false
	var plan := Draw.compact_button_plan(Rect2(Vector2.ZERO,button.size),button.text,palette,font,button.get_theme_font_size("font_size"),mode,bool(button.get("lamp")),indicator,focused)
	if plan.is_empty() or not _replay(button,role,actual,state,palette):
		return false
	Draw.draw_ordered_skin(button,Draw.compact_geometry_source(plan).slice(9),false)
	Draw.draw_compact_caption(button,plan,font)
	return true

func coverage(roles: Array) -> Dictionary:
	var counts := {}
	var baked := 0
	for role in roles:
		var status: String = statuses.get(role,"procedural")
		counts[status] = int(counts.get(status,0))+1
		if status == "baked":
			baked += 1
	return {"total":roles.size(),"baked":baked,"counts":counts,"roles":statuses.duplicate()}
