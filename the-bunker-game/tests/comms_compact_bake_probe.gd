extends "res://tests/comms_static_bake_diagnostic.gd"
## Developer-only grouped-cap raster screening. No production painter or
## source fingerprint is changed. The accepted static bank remains active.
const Cap = preload("res://ui/instrumentation/compact_instrument_button.gd")
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
const Geometry = preload("res://ui/instrumentation/data_compact_profile.gd")
const Match = preload("res://ui/instrumentation/data_baked_profile.gd")
const Shell = preload("res://ui/instrumentation/shell_baked_profile.gd")
const Identity = preload("res://ui/instrumentation/data_bake_identity.gd")
const CompactProfile = preload("res://ui/instrumentation/comms_compact_profile.gd")
const MODES = Geometry.MODES
var _bank: Control
var _skin: Control
var _foreground: Control
var _controls_by_role := {}
var _installed_caps := {}
var _hidden_roles: Array[String] = []
var _entries := {}
var _crops: Array[Rect2i] = []
var _plans := {}
var _mode := -1
var _lit := false
var _stage_name := "blank"
var _atlas: Texture2D
var _regions := {}
var _drawn := 0
var _replay_phase := Vector2.ZERO

func _ready() -> void:
	if DisplayServer.get_name() == "headless" or Engine.is_embedded_in_editor() or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		push_error("COMMS compact probe requires standalone Compatibility")
		get_tree().quit(2)
		return
	_driver = RenderingServer.get_current_rendering_driver_name()
	var mode := "probe" if probe_only else ("verify" if verify_only else "generate")
	_output = Report.directory().path_join("comms_compact_bake_%s_%s_%d" % [mode,Time.get_datetime_string_from_system(true).replace(":","-"),OS.get_process_id()])
	_report = Report.metadata()
	_report.merge({"protocol":"comms-compact-bake-v1","mode":mode,"verify_only":verify_only,"complete":false,"profiles":[],"cases":[],"captures":[],"replay_filter":"nearest","replay_coordinates":"physical_draw_transform","sources":CompactProfile.source_hashes(),"native_clones":[],"context_inventory":[]})
	if probe_only:
		_timing.tier = "quick" # F6 defaults to the bounded Amber screen.
	var problem := _timing.configure(verify_only or probe_only,P.IDS)
	if DirAccess.make_dir_recursive_absolute(_output) != OK or _report.sources.is_empty():
		_finish("Source identity or report directory unavailable")
		return
	if not problem.is_empty():
		_finish(problem)
		return
	_fixture = Shared.new()
	_fixture.test_mode = true
	_fixture._shared_tier = "comms"
	add_child(_fixture)
	_fixture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fixture.set_process_input(false)
	_fixture.app.preferences.show_fps = false
	_fixture.app.shell.set_fps_overlay_enabled(false)
	_fixture.app._baked_rendering_requested = true
	_fixture.app.shell.set_baked_pilot_enabled(true)
	_timing.configure_fixture(_fixture.app,_report)
	get_viewport().gui_disable_input = true
	await get_tree().create_timer(1.0).timeout
	_physical = get_window().size
	_logical = get_viewport_rect().size
	_report["physical"] = str(_physical)
	_report["logical"] = str(_logical)
	_report["driver"] = _driver
	_replay_phase = CompactProfile.replay_phase(_driver,_physical,_logical)
	_report["replay_phase"] = str(_replay_phase)
	_report["foreground_filter_policy"] = "same_as_native_bank"
	_report["projection"] = str(get_viewport().get_final_transform())
	if not _timing.target_matches(_driver,_physical,_logical) or _physical not in Generator.TARGETS or _logical != Vector2(Generator.logical_size(_physical)):
		_finish("Actual display/driver differs from supported requested native target")
		return
	if not verify_only and not probe_only and DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CompactProfile.DIRECTORY)) != OK:
		_finish("Cannot create COMMS compact bank directory")
		return
	await _run()


func _cleanup_cap_probe() -> void:
	if is_instance_valid(_bank):
		_bank.show()
	for layer in [_skin,_foreground]:
		if is_instance_valid(layer):
			layer.hide()
			layer.queue_free()
	_skin = null
	_foreground = null
	_bank = null
	_atlas = null
	_regions.clear()
	_plans.clear()
	_controls_by_role.clear()
	_installed_caps.clear()
	_hidden_roles.clear()

func _finish(reason: String = "") -> void:
	_cleanup_cap_probe()
	super._finish(reason)
	# Base diagnostic uses a shared status backdrop. Report protocol and
	# directory identify this as the compact feasibility probe.
	var backdrop := get_child(get_child_count()-1)
	for child in backdrop.get_children():
		if child is Label:
			child.text = child.text.replace("COMMS STATIC BAKE","COMMS COMPACT BAKE")

func _static_fixed() -> bool:
	var status: Dictionary = _view.static_bake_status()
	return _fixed_shell() and int(status.baked) == 10 and int(status.total) == 10

func _prepare_caps(palette: String,context: String) -> bool:
	_cleanup_cap_probe()
	if not await _prepare(palette,context):
		return false
	var profile := Profile.load_profile(_driver,_physical,_logical,palette)
	if profile == null:
		_error = "Verified COMMS static profile missing or stale"
		return false
	_view.set_static_bake_profile(profile,Profile.GROUPS)
	if await _capture() == null or not _static_fixed():
		_error = "Static 10/10 or shell 12/12 coverage failed"
		return false
	_bank = _view._cap_bank
	if not is_instance_valid(_bank) or not bool(_bank.get("grouped")) or not Draw.compact_matrix_supported(_bank):
		_error = "Native grouped-cap bank unavailable"
		return false
	_entries.clear()
	_crops.clear()
	# Long-range mode explicitly hides two shared-bay controls. Validate
	# the entire installed inventory but only capture/replay visible roles.
	var coupled: bool = _view._coupled()
	if coupled != (context in ["long_range","assign_lr"]):
		_error = "Unexpected coupled state for context: "+context
		return false
	if coupled:
		_hidden_roles.assign(["SAT-02/assign","SAT-02/upload"])
	for role in _view._controls:
		var button := _view._controls[role] as Cap
		if button == null or button not in (_bank.get("caps") as Array):
			continue
		if role not in CompactProfile.ROLES or button.lamp != CompactProfile.has_lamp(str(role)) or not button.external_paint or button.get_parent() != _bank.get_parent():
			_error = "Native cap ownership mismatch: "+str(role)
			return false
		_installed_caps[role] = button
		var expected_visible: bool = role not in _hidden_roles
		if button.visible != expected_visible or button.is_visible_in_tree() != expected_visible:
			_error = "Unexpected cap visibility: "+str(role)+" / "+context
			return false
		if not expected_visible:
			continue
		var entry := Geometry.geometry(button)
		if entry.is_empty():
			_error = "Unsupported cap projection: "+str(role)
			return false
		entry["lamp"] = button.lamp
		var crop: Rect2i = entry.crop
		for other in _crops:
			if crop.intersects(other):
				_error = "Overlapping projected crops: "+str(role)
				return false
		_entries[role] = entry
		_crops.append(crop)
		_controls_by_role[role] = button
	if _installed_caps.size() != CompactProfile.ROLES.size() or _installed_caps.size() != (_bank.get("caps") as Array).size() or _entries.size() != CompactProfile.ROLES.size()-_hidden_roles.size():
		_error = "Incomplete grouped cap inventory: "+str(_installed_caps.size())+" installed / "+str(_entries.size())+" visible"
		return false
	for role in CompactProfile.ROLES:
		if not _installed_caps.has(role):
			_error = "Missing installed cap: "+role
			return false
	var lamps := 0
	var inventory := []
	for role in _controls_by_role:
		var button: Cap = _controls_by_role[role]
		if button.lamp:
			lamps += 1
		inventory.append({"role":role,"caption":button.text,"lamp":button.lamp,"mode":int(button.get_draw_mode()),"indicator":button.indicator_on,"geometry":_entries[role]})
	if lamps != 6:
		_error = "Unexpected heater lamp inventory"
		return false
	_report["inventory"] = inventory
	_report.context_inventory.append({"palette":palette,"context":context,"installed":_installed_caps.size(),"visible":_entries.size(),"hidden_roles":_hidden_roles.duplicate(),"roles":_entries.keys()})
	_skin = _new_layer("ProbeCapSkin")
	_foreground = _new_layer("ProbeCapForeground")
	_skin.draw.connect(_paint_skin)
	_foreground.draw.connect(_paint_foreground)
	var parent := _bank.get_parent()
	parent.move_child(_skin,_bank.get_index()+1)
	parent.move_child(_foreground,_skin.get_index()+1)
	_skin.hide()
	_foreground.hide()
	return true

func _new_layer(label: String) -> Control:
	var layer := Control.new()
	layer.name = label
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.position = _bank.position
	layer.size = _bank.size
	# Native glyphs must keep the original inherited font sampling.
	layer.texture_filter = _bank.texture_filter
	_bank.get_parent().add_child(layer)
	return layer

func _visibility_valid() -> bool:
	for role in _installed_caps:
		var button: Cap = _installed_caps[role]
		var expected: bool = role not in _hidden_roles
		if not is_instance_valid(button) or button.visible != expected or button.is_visible_in_tree() != expected or not button.external_paint:
			return false
	return true

func _set_stage(stage: String,mode: int = -1,lit: bool = false) -> bool:
	_stage_name = stage
	_mode = mode
	_lit = lit
	_drawn = 0
	_plans.clear()
	if not is_instance_valid(_bank) or not bool(_bank.get("grouped")) or not _visibility_valid():
		return false
	for role in _controls_by_role:
		var button: Cap = _controls_by_role[role]
		var draw_mode: int = int(button.get_draw_mode()) if mode < 0 else mode
		var indicator: bool = button.indicator_on if mode < 0 else (button.lamp and lit)
		var plan := Draw.compact_button_plan(Rect2(button.position,button.size),button.text,button.palette_id,P.technical_font(),button.get_theme_font_size("font_size"),draw_mode,button.lamp,indicator,button.has_focus())
		if plan.is_empty() or not Match.matches(_entries[role],Geometry.geometry(button)):
			return false
		_plans[role] = {"plan":plan,"state":_key(draw_mode,indicator and button.lamp)}
	if Draw.panel_cap_phases(_plan_list()).is_empty():
		return false
	var actual := stage == "actual"
	_bank.visible = actual
	_skin.visible = not actual
	_skin.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if stage in ["replay","prefix_replay"] else _bank.texture_filter
	_foreground.texture_filter = _bank.texture_filter
	_foreground.visible = stage == "replay"
	_skin.queue_redraw()
	_foreground.queue_redraw()
	return true

func _plan_list() -> Array:
	var result := []
	for role in _plans:
		result.append(_plans[role].plan)
	return result

func _key(mode: int,lit: bool) -> String:
	return "%d/%d" % [mode,int(lit)]

func _paint_skin() -> void:
	var plans := _plan_list()
	if _stage_name == "prefix":
		var phases := Draw.panel_cap_phases(plans)
		if not phases.is_empty():
			Draw.draw_ordered_skin(_skin,phases[0],true)
	elif _stage_name == "native":
		Draw.draw_panel_cap_bank(_skin,plans,P.technical_font())
	elif _stage_name in ["replay","prefix_replay"] and _atlas != null:
		var transform := Shell.project(_skin)
		var reference := Shell.project(_bank)
		if not Shell.near(transform.origin,reference.origin) or not Shell.near(transform.x,reference.x) or not Shell.near(transform.y,reference.y):
			return
		_skin.draw_set_transform_matrix(transform.affine_inverse())
		for role in _plans:
			var crop: Rect2i = _entries[role].crop
			var region: Rect2i = _regions.get(role,{}).get(_plans[role].state,Rect2i())
			if not Shell.region_valid(region,Vector2i(_atlas.get_size()),crop):
				continue
			var destination := Rect2(crop)
			# Independent candidate: test the already observed laptop phase;
			# acceptance is contingent on this bank's own pixel comparison.
			destination.position += _replay_phase
			_skin.draw_texture_rect_region(_atlas,destination,Rect2(region),Color.WHITE,false,true)
			_drawn += 1
		_skin.draw_set_transform_matrix(Transform2D.IDENTITY)

func _paint_foreground() -> void:
	if _stage_name != "replay":
		return
	var plans := _plan_list()
	var phases := Draw.panel_cap_phases(plans)
	if phases.is_empty():
		return
	Draw.draw_ordered_skin(_foreground,phases[1],true)
	var sizes: Array[int] = []
	for plan in plans:
		if int(plan.pixels) not in sizes:
			sizes.append(int(plan.pixels))
	for pixels in sizes:
		for plan in plans:
			if int(plan.pixels) == pixels:
				Draw.draw_compact_caption(_foreground,plan,P.technical_font())

func _capture_stage(stage: String,mode: int = -1,lit: bool = false,frames: int = 4) -> Image:
	if not _set_stage(stage,mode,lit):
		_error = "Cap stage validation failed: "+stage
		return null
	var image := await _capture(frames)
	if not _static_fixed() or not bool(_bank.get("grouped")) or not _visibility_valid():
		_error = "Fixed static/shell or grouped native coverage lost"
		return null
	return image

func _pack_states(canonical: Dictionary) -> Dictionary:
	var sizes: Array[Vector2i] = []
	var keys := []
	if canonical.size() != CompactProfile.ROLES.size():
		return {}
	for role in CompactProfile.ROLES:
		if not canonical.has(role):
			return {}
		for state in canonical[role].states:
			var image: Image = canonical[role].states[state]
			sizes.append(image.get_size())
			keys.append([role,state])
	if keys.size() != 180:
		_error = "Expected 180 finite cap skins; actual "+str(keys.size())
		return {}
	var packed := Generator.pack_sizes(sizes)
	if packed.is_empty():
		_error = "Cap skins exceed existing 2048-square atlas limit"
		return {}
	var extent: Vector2i = packed.size
	var image := Image.create_empty(extent.x,extent.y,false,Image.FORMAT_RGBA8)
	image.fill(Color.BLACK)
	var entries := {}
	for role in CompactProfile.ROLES:
		var entry: Dictionary = canonical[role].entry.duplicate(true)
		entry["regions"] = {}
		entries[role] = entry
	for i in range(keys.size()):
		var role: String = keys[i][0]
		var state: String = keys[i][1]
		var region: Rect2i = packed.regions[i]
		Generator.blit_padded(image,canonical[role].states[state],region)
		entries[role].regions[state] = region
	if not CompactProfile.regions_valid(entries,extent,_physical):
		_error = "Packed compact inventory invalid"
		return {}
	return {"image":image,"entries":entries,"extent":extent}

func _compact_metadata(palette: String,packed: Dictionary) -> Dictionary:
	return {"schema":CompactProfile.SCHEMA,"driver":_driver,"physical":_physical,"logical":_logical,"palette":palette,
		"sources":_report.sources,"atlas_size":packed.extent,"entries":packed.entries,"replay_phase":_replay_phase}

func _compact_transient(palette: String,packed: Dictionary) -> Resource:
	var profile := Resource.new()
	var metadata := _compact_metadata(palette,packed)
	for key in metadata:
		profile.set_meta(key,metadata[key])
	profile.set_meta("atlas",ImageTexture.create_from_image(packed.image))
	return profile

func _bind_compact(profile: Resource) -> bool:
	if profile == null:
		return false
	var entries: Dictionary = profile.get_meta("entries",{})
	if not CompactProfile.regions_valid(entries,profile.get_meta("atlas_size",Vector2i.ZERO),_physical):
		return false
	_atlas = profile.get_meta("atlas",null) as Texture2D
	if _atlas == null or Vector2i(_atlas.get_size()) != profile.get_meta("atlas_size",Vector2i.ZERO):
		return false
	_regions.clear()
	for role in _entries:
		var entry: Dictionary = entries.get(role,{})
		if not Match.matches(entry,_entries[role]) or entry.get("lamp",null) != _entries[role].lamp:
			_error = "Compact profile geometry mismatch: "+str(role)
			return false
		_regions[role] = entry.regions
	return _regions.size() == _entries.size()

func _capture_bank(canonical: Dictionary,context: String) -> bool:
	var blank := await _capture_stage("blank")
	if blank == null:
		return false
	for role in _entries:
		var crop: Rect2i = _entries[role].crop
		var backing := blank.get_region(crop)
		if canonical.has(role):
			if not Match.matches(canonical[role].entry,_entries[role]) or canonical[role].entry.lamp != _entries[role].lamp or canonical[role].backing.get_data() != backing.get_data():
				_error = "Cap backing or geometry changed: "+context+" / "+str(role)
				return false
		else:
			canonical[role] = {"entry":_entries[role],"backing":backing,"states":{}}
	for mode in MODES:
		for lit in [false,true]:
			var image := await _capture_stage("prefix",int(mode),lit)
			if image == null or not Generator.outside_bank_matches(image,blank,_crops):
				_error = "Cap prefix spills outside reserved crops"
				return false
			for role in _entries:
				var button: Cap = _controls_by_role[role]
				var state := _key(int(mode),lit and button.lamp)
				var crop: Rect2i = _entries[role].crop
				var clipped := image.get_region(crop)
				if clipped.get_data() == canonical[role].backing.get_data():
					_error = "Blank cap prefix: "+str(role)
					return false
				if canonical[role].states.has(state) and canonical[role].states[state].get_data() != clipped.get_data():
					_error = "Cap prefix differs across captures: "+context+" / "+str(role)+" / "+state
					return false
				canonical[role].states[state] = clipped
			_report.captures.append({"palette":_view.palette_id,"context":context,"mode":int(mode),"lit":lit,"roles":_entries.size(),"hidden_roles":_hidden_roles.duplicate(),"outside_exact":true})
			_write_report()
	return true

func _counters() -> Dictionary:
	var viewport := get_viewport()
	return {"draws":viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
		"primitives":viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS,Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)}

func _compare_caps(context: String,mode: int = -1,lit: bool = false) -> bool:
	var native := await _capture_stage("actual" if mode < 0 else "native",mode,lit)
	var native_counts := _counters()
	if native == null:
		return false
	var first := await _capture_stage("replay",mode,lit,1)
	var first_drawn := _drawn
	var settled := await _capture(_timing.comparison_frames)
	var candidate_counts := _counters()
	var max_first := 0
	var max_settled := 0
	var deltas := {}
	for role in _entries:
		var crop: Rect2i = _entries[role].crop
		var a := _timing.compare_crop(native,first,crop)
		var b := _timing.compare_crop(native,settled,crop)
		deltas[role] = [a,b]
		max_first = maxi(max_first,a)
		max_settled = maxi(max_settled,b)
	var outside := first != null and settled != null and Generator.outside_bank_matches(first,native,_crops) and Generator.outside_bank_matches(settled,native,_crops)
	var passed: bool = outside and max_first <= 1 and max_settled <= 1 and first_drawn == _entries.size() and _drawn == _entries.size() and _static_fixed() and _visibility_valid()
	var row := {"palette":_view.palette_id,"context":context,"mode":mode,"lit":lit,"first_max_delta":max_first,"settled_max_delta":max_settled,"outside_exact":outside,"first_coverage":first_drawn,"settled_coverage":_drawn,"expected_coverage":_entries.size(),"hidden_roles":_hidden_roles.duplicate(),"roles":deltas,"native_canvas":native_counts,"candidate_canvas":candidate_counts,"passed":passed}
	if not passed:
		for role in deltas:
			if maxi(deltas[role][0],deltas[role][1]) <= 1:
				continue
			var name: String = str(role).replace("/","_")
			var crop: Rect2i = _entries[role].crop
			native.get_region(crop).save_png(_output.path_join(name+"_native.png"))
			if first != null:
				first.get_region(crop).save_png(_output.path_join(name+"_first.png"))
			if settled != null:
				settled.get_region(crop).save_png(_output.path_join(name+"_settled.png"))
			break
		_error = "Grouped cap replay fidelity/coverage rejected"
	_report.cases.append(row)
	_write_report()
	if not passed:
		await _diagnose_prefix(mode,lit)
	return passed

# A failed complete comparison is never promoted by this diagnostic.
# Compare the opaque prefix without captions or lamp hairlines to
# separate sampling errors from native foreground/ordering differences.
func _diagnose_prefix(mode: int,lit: bool) -> void:
	var original_phase := _replay_phase
	var native := await _capture_stage("prefix",mode,lit)
	var rows := []
	if native != null:
		var phases: Array[Vector2] = [original_phase]
		if original_phase != Vector2.ZERO:
			phases.append(Vector2.ZERO)
		for phase in phases:
			_replay_phase = phase
			var candidate := await _capture_stage("prefix_replay",mode,lit)
			var deltas := {}
			var worst := 0
			for role in _entries:
				var crop: Rect2i = _entries[role].crop
				var delta := _timing.compare_crop(native,candidate,crop)
				deltas[role] = delta
				worst = maxi(worst,delta)
			var outside := candidate != null and Generator.outside_bank_matches(candidate,native,_crops)
			rows.append({"phase":str(phase),"max_delta":worst,"roles":deltas,"outside_exact":outside,"coverage":_drawn,"diagnostic_only":true})
	_replay_phase = original_phase
	_report["prefix_diagnostic"] = rows
	_write_report()

# Verify that the relocated native painter is identical before using
# synthetic modes as reference. No raster atlas involved in this check.
func _compare_native_clone(context: String) -> bool:
	var original := await _capture_stage("actual")
	var clone := await _capture_stage("native")
	var worst := 0
	for role in _entries:
		worst = maxi(worst,_timing.compare_crop(original,clone,_entries[role].crop))
	var outside := original != null and clone != null and Generator.outside_bank_matches(clone,original,_crops)
	var passed := outside and worst <= 1
	var row := {"palette":_view.palette_id,"context":context,"max_delta":worst,"outside_exact":outside,"passed":passed,"native_filter":int(_bank.texture_filter),"clone_filter":int(_skin.texture_filter),"foreground_filter":int(_foreground.texture_filter)}
	_report["native_clone"] = row
	_report.native_clones.append(row)
	_write_report()
	if not passed:
		_error = "Relocated native grouped painter differs before raster replay"
	return passed

func _save_compact(palette: String,packed: Dictionary) -> Dictionary:
	var path := CompactProfile.path_for(_driver,_physical,palette)
	var png_path := path.get_basename()+".png"
	var image: Image = packed.image
	if image.save_png(ProjectSettings.globalize_path(png_path)) != OK:
		return {}
	var reload := Image.load_from_file(ProjectSettings.globalize_path(png_path))
	if reload == null or reload.is_empty():
		return {}
	reload.convert(Image.FORMAT_RGBA8)
	if reload.get_size() != image.get_size() or reload.get_data() != image.get_data():
		return {}
	var file := FileAccess.open(ProjectSettings.globalize_path(path),FileAccess.WRITE)
	if file == null:
		return {}
	file.store_string("[gd_resource type=\"Resource\" load_steps=2 format=3]\n\n[ext_resource type=\"Texture2D\" path=\"%s\" id=\"1_atlas\"]\n\n[resource]\nmetadata/atlas = ExtResource(\"1_atlas\")\n" % png_path)
	for key in _compact_metadata(palette,packed):
		file.store_string("metadata/%s = %s\n" % [key,var_to_str(_compact_metadata(palette,packed)[key])])
	file.close()
	return {"resource":path,"png":png_path,"png_exact":true,"sha256":FileAccess.get_sha256(png_path)}

func _verify_caps_context(palette: String,context: String,profile: Resource) -> bool:
	if not await _prepare_caps(palette,context):
		return false
	if not _bind_compact(profile):
		if _error.is_empty():
			_error = "Cannot bind complete compact bank"
		return false
	if not await _compare_native_clone(context):
		return false
	if not await _compare_caps(context):
		return false
	for mode in MODES:
		for lit in [false,true]:
			if not await _compare_caps(context,int(mode),lit):
				return false
	return true

func _run() -> void:
	_report["scope"] = "Grouped cap offline candidate; static and shell fixed, no ordinary activation."
	var contexts: Array = ["standard"] if probe_only else CONTEXTS.duplicate()
	var pending := {}
	for palette in _timing.selected_palettes(P.IDS):
		var canonical := {}
		var packed := {}
		var profile: Resource
		if verify_only:
			profile = CompactProfile.load_profile(_driver,_physical,_logical,palette)
			if profile == null:
				_finish("Missing or stale imported compact profile: "+palette)
				return
			var atlas: Texture2D = profile.get_meta("atlas")
			var imported := atlas.get_image()
			var png := Image.load_from_file(CompactProfile.path_for(_driver,_physical,palette).get_basename()+".png")
			if imported == null or png == null or imported.is_empty() or png.is_empty():
				_finish("Cannot inspect imported compact atlas")
				return
			imported.convert(Image.FORMAT_RGBA8)
			png.convert(Image.FORMAT_RGBA8)
			if imported.get_size() != png.get_size() or imported.get_data() != png.get_data():
				_finish("Lossless compact import mismatch: "+palette)
				return
			_report.profiles.append({"palette":palette,"import_exact":true,"roles":30,"states":180})
		else:
			for context in contexts:
				print("COMMS COMPACT CAPTURE: ",palette," / ",context)
				if not await _prepare_caps(palette,context) or not await _capture_bank(canonical,context):
					_finish("Capture rejected: "+palette+" / "+str(context)+" / "+_error)
					return
			packed = _pack_states(canonical)
			if packed.is_empty():
				_finish("Incomplete or oversized compact bank: "+palette+" / "+_error)
				return
			profile = _compact_transient(palette,packed)
			var extent: Vector2i = packed.extent
			_report.profiles.append({"palette":palette,"atlas_size":str(extent),"raw_rgba_bytes":extent.x*extent.y*4,"roles":30,"states":180})
		for context in contexts:
			print("COMMS COMPACT VERIFY: ",palette," / ",context)
			if not await _verify_caps_context(palette,context,profile):
				_finish("Replay rejected: "+palette+" / "+str(context)+" / "+_error)
				return
		_cleanup_cap_probe()
		if not verify_only and not probe_only:
			pending[palette] = packed
		_write_report()
	# All palettes and contexts must pass before any persistent output.
	for palette in pending:
		var saved := _save_compact(palette,pending[palette])
		if saved.is_empty():
			_finish("Compact profile write failed; do not commit partial outputs: "+palette)
			return
		for row in _report.profiles:
			if row.palette == palette:
				row.merge(saved)
	_finish()
