extends Control
## Standalone native-framebuffer proof of the first COMMS construction bank.
## Probe uses transient textures; generation writes only after the full
## palette matrix passes. Ordinary gameplay never enters capture mode.
const Shared = preload("res://tests/shared_graphics_compare.gd")
const Run = preload("res://tests/bake_diagnostic_run.gd")
const Generator = preload("res://tests/shell_bake_generate.gd")
const Profile = preload("res://ui/instrumentation/comms_static_profile.gd")
const Overview = preload("res://ui/communications_overview.gd")
const P = preload("res://ui/palettes.gd")
const Report = preload("res://simulation/debug/profile_report.gd")
const CONTEXTS := ["standard","deselected","assign_sat","assign_vhf","long_range","assign_lr","rack_off"]
@export var verify_only := false
@export var probe_only := false
var _timing := Run.new()
var _fixture: Shared
var _view: Overview
var _physical := Vector2i.ZERO
var _logical := Vector2.ZERO
var _driver := ""
var _output := ""
var _report := {}
var _complete := false
var _error := ""
var _alignment_textures := {}

func _ready() -> void:
	if DisplayServer.get_name() == "headless" or Engine.is_embedded_in_editor() or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		push_error("COMMS static bake requires standalone Compatibility")
		get_tree().quit(2)
		return
	_driver = RenderingServer.get_current_rendering_driver_name()
	var mode := "probe" if probe_only else ("verify" if verify_only else "generate")
	_output = Report.directory().path_join("comms_static_bake_%s_%s_%d" % [mode,Time.get_datetime_string_from_system(true).replace(":","-"),OS.get_process_id()])
	_report = Report.metadata()
	_report.merge({"protocol":"comms-static-bake-v1","mode":mode,"verify_only":verify_only,"complete":false,"profiles":[],"cases":[],"captures":[],"replay_filter":"nearest","replay_coordinates":"physical_draw_transform","sources":Profile.source_hashes()})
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
	_report["replay_phase"] = str(Profile.replay_phase(_driver,_physical,_logical))
	_report["projection"] = str(get_viewport().get_final_transform())
	if not _timing.target_matches(_driver,_physical,_logical) or _physical not in Generator.TARGETS or _logical != Vector2(Generator.logical_size(_physical)):
		_finish("Actual display/driver differs from supported requested native target")
		return
	if not verify_only and not probe_only and DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Profile.DIRECTORY)) != OK:
		_finish("Cannot create COMMS static bank directory")
		return
	await _run()

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if not _complete:
			_report["interrupted"] = true
			_write_report(true)
		get_tree().quit(0 if _complete else 2)

func _write_report(force: bool = false) -> void:
	_timing.checkpoint(_report,_output.path_join("manifest.json"),force)

func _finish(reason: String = "") -> void:
	if is_instance_valid(_view):
		_view.set_static_capture("")
		_view.set_static_bake_profile(null)
	_complete = reason.is_empty()
	_report["complete"] = _complete
	_report["error"] = reason
	_write_report(true)
	var backdrop := ColorRect.new()
	backdrop.color = Color("#15110b")
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var label := Label.new()
	label.text = ("COMMS STATIC BAKE COMPLETE" if _complete else "COMMS STATIC BAKE FAILED / "+reason)+"\n"+_output+"\nESC TO EXIT"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	backdrop.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_viewport().gui_disable_input = false
	if not _complete:
		push_error(reason)
	if _timing.auto_exit:
		get_tree().quit(0 if _complete else 2)

func _capture(frames: int = 4) -> Image:
	var begin := Time.get_ticks_usec()
	for i in range(frames):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_timing.record("frame_wait",begin)
	begin = Time.get_ticks_usec()
	var image := get_viewport().get_texture().get_image()
	_timing.record("framebuffer_readback",begin)
	if image == null or image.is_empty() or image.get_size() != _physical or get_window().size != _physical or get_viewport_rect().size != _logical or not get_window().has_focus():
		return null
	begin = Time.get_ticks_usec()
	image.convert(Image.FORMAT_RGBA8)
	_timing.record("image_format",begin)
	return image

func _fixed_shell() -> bool:
	var shell: Dictionary = _fixture.app._baked_rendering_status()
	return int(shell.baked) == 12 and int(shell.total) == 12

func _prepare(palette: String,context: String) -> bool:
	if is_instance_valid(_view):
		_view.set_static_bake_profile(null)
	_fixture.app.preferences.palette = palette
	var begin := Time.get_ticks_usec()
	_error = _fixture.prepare_case({"page":"communications","frozen":true,"rate":1},_timing.record_fixture)
	_timing.record("fixture_prepare",begin)
	if not _error.is_empty():
		return false
	_view = _fixture.app._communications as Overview
	if not is_instance_valid(_view) or not _view.authored_radios or _view._equipment_canvases.size() != 6:
		_error = "Authored COMMS fixture missing"
		return false
	_fixture.app.shell._fps_timer.stop()
	_view.select_device("SAT-01")
	if context in ["long_range","assign_lr"]:
		var paired: Dictionary = _fixture.app.station_session.satellite_command("mode","SAT-01","LONG RANGE")
		_fixture.app._refresh_overview()
		if not paired.accepted or not _view._coupled():
			_error = "LONG RANGE fixture rejected"
			return false
	elif context == "deselected":
		_view._deselect()
		if not _view.selected_id.is_empty():
			return false
	elif context == "rack_off":
		var unit: Dictionary = {}
		for item in _view._devices:
			if item.id == "NET-02":
				unit = item
		if unit.is_empty():
			return false
		if unit.run_requested:
			var stopped: Dictionary = _fixture.app.station_session.communications_command("stop","NET-02")
			if not stopped.accepted:
				_error = "Rack stop fixture rejected"
				return false
			_fixture.app._refresh_overview()
		_view.select_device("NET-02")
		for item in _view._devices:
			if item.id == "NET-02" and item.run_requested:
				return false
	if context in ["assign_sat","assign_vhf","assign_lr"]:
		var id := "VHF-01" if context == "assign_vhf" else "SAT-01"
		_view.execute_command({"action":"assign","target":id})
		if _view._assignment != id or not _view._assignment_valid():
			_error = "Assignment preview fixture rejected: "+id
			return false
	if await _capture() == null or not _fixed_shell():
		_error = "Display/fixed shell coverage failed"
		return false
	return true

# Hide only later draw owners and foreground controls in actual tree order.
# Earlier backing stays visible, including the live routing under bays.
func _hide_later(owner: CanvasItem) -> Array:
	var saved: Array = []
	var current: Node = owner
	while current != _view._canvas:
		var parent := current.get_parent()
		if parent == null:
			break
		for i in range(current.get_index()+1,parent.get_child_count()):
			var child := parent.get_child(i) as CanvasItem
			if child != null:
				saved.append([child,child.visible])
				child.hide()
		current = parent
	return saved

func _capture_group(palette: String,context: String,group: String,canonical: Dictionary) -> bool:
	var owner := Profile.owner(_view,group)
	if not is_instance_valid(owner):
		_error = "Missing owner "+group
		return false
	var entries := {}
	var crops: Array[Rect2i] = []
	for role in Profile.roles_for(group):
		var entry := Profile.geometry(_view,role)
		if entry.is_empty():
			_error = "Unsupported geometry "+role
			return false
		for other in crops:
			if other.intersects(entry.crop):
				_error = "Same-owner crop overlap "+role
				return false
		entries[role] = entry
		crops.append(entry.crop)
	var saved := _hide_later(owner)
	_view.set_static_capture(group,true)
	var blank := await _capture()
	_view.set_static_capture(group,false)
	var native := await _capture()
	_view.set_static_capture("")
	for item in saved:
		if is_instance_valid(item[0]):
			item[0].visible = item[1]
	var outside := blank != null and native != null and Generator.outside_bank_matches(native,blank,crops)
	var row := {"palette":palette,"context":context,"group":group,"outside_exact":outside,"roles":{},"passed":false}
	_report.captures.append(row)
	if not outside:
		_error = "Capture differs outside reserved crops: "+group
		return false
	for role in entries:
		var entry: Dictionary = entries[role]
		var backing := blank.get_region(entry.crop)
		var clipped := native.get_region(entry.crop)
		var nonblank := clipped.get_data() != backing.get_data()
		var stable := true
		if canonical.has(role):
			var prior: Dictionary = canonical[role]
			stable = Profile.matches(prior.entry,entry) and prior.backing.get_data() == backing.get_data() and prior.image.get_data() == clipped.get_data()
		else:
			canonical[role] = {"entry":entry,"backing":backing,"image":clipped}
		row.roles[role] = {"crop":str(entry.crop),"nonblank":nonblank,"stable":stable}
		if not nonblank or not stable:
			_error = "Blank or context-dependent static crop: "+role
			return false
	row.passed = true
	return await _capture() != null

func _pack(canonical: Dictionary) -> Dictionary:
	if canonical.size() != Profile.ROLES.size():
		return {}
	var sizes: Array[Vector2i] = []
	for role in Profile.ROLES:
		if not canonical.has(role):
			return {}
		var image: Image = canonical[role].image
		sizes.append(image.get_size())
	var limit := Profile.atlas_limit(_physical)
	var packing := Generator.pack_sizes(sizes,limit.x,limit.y)
	if packing.is_empty():
		return {}
	var extent: Vector2i = packing.size
	var atlas := Image.create_empty(extent.x,extent.y,false,Image.FORMAT_RGBA8)
	atlas.fill(Color.BLACK)
	var entries := {}
	for i in range(Profile.ROLES.size()):
		var role: String = Profile.ROLES[i]
		var entry: Dictionary = canonical[role].entry.duplicate(true)
		var region: Rect2i = packing.regions[i]
		Generator.blit_padded(atlas,canonical[role].image,region)
		entry["region"] = region
		entries[role] = entry
	if not Profile.regions_valid(entries,extent,_physical):
		return {}
	return {"image":atlas,"entries":entries,"extent":extent}

func _metadata(palette: String,packed: Dictionary) -> Dictionary:
	return {"schema":Profile.SCHEMA,"driver":_driver,"physical":_physical,"logical":_logical,"palette":palette,
		"sources":_report.sources,"atlas_size":packed.extent,"entries":packed.entries,
		"replay_phase":Profile.replay_phase(_driver,_physical,_logical)}

func _compare(palette: String,context: String,groups: Array,profile: Resource,treatment: String = "") -> bool:
	_view.set_static_bake_profile(null)
	var native := await _capture(_timing.comparison_frames)
	if native == null or not _fixed_shell():
		_error = "Native reference or shell coverage failed"
		return false
	var entries: Dictionary = profile.get_meta("entries",{})
	var crops: Array[Rect2i] = []
	var roles: Array = []
	for group in groups:
		for role in Profile.roles_for(group):
			var actual := Profile.geometry(_view,role)
			if not Profile.matches(entries.get(role,{}),actual):
				_error = "Replay geometry mismatch: "+role
				return false
			roles.append(role)
			crops.append(actual.crop)
	_view.set_static_bake_profile(profile,groups)
	if not treatment.is_empty() and treatment != "current":
		if not _install_alignment_treatment(profile,groups,treatment):
			_view.set_static_bake_profile(null)
			_error = "Alignment treatment install rejected: "+treatment
			return false
	var first := await _capture(1)
	var first_status := _view.static_bake_status()
	var settled := await _capture(_timing.comparison_frames)
	var settled_status := _view.static_bake_status()
	var begin := Time.get_ticks_usec()
	var deltas := {}
	var first_max := 0
	var settled_max := 0
	for i in range(roles.size()):
		var a := _timing.compare_crop(native,first,crops[i])
		var b := _timing.compare_crop(native,settled,crops[i])
		deltas[roles[i]] = [a,b]
		first_max = maxi(first_max,a)
		settled_max = maxi(settled_max,b)
	var outside := native != null and first != null and settled != null and Generator.outside_bank_matches(first,native,crops) and Generator.outside_bank_matches(settled,native,crops)
	var fixed := _fixed_shell()
	_timing.record("pixel_compare",begin)
	var passed := outside and first_max <= 1 and settled_max <= 1 and int(first_status.baked) == roles.size() and int(first_status.total) == roles.size() and int(settled_status.baked) == roles.size() and int(settled_status.total) == roles.size() and fixed
	var row := {"palette":palette,"context":context,"groups":groups,"roles":deltas,"first_max_delta":first_max,"settled_max_delta":settled_max,"outside_exact":outside,"first_coverage":first_status,"settled_coverage":settled_status,"shell":_fixture.app._baked_rendering_status(),"passed":passed}
	if treatment.is_empty():
		if not passed:
			row["failure_artifacts"] = _save_failure_images(native,first,settled,profile,roles,crops,deltas,outside)
		_report.cases.append(row)
		_write_report()
	else:
		row["treatment"] = treatment
		row["diagnostic_only"] = true
		if not passed:
			row["failure_artifacts"] = _save_failure_images(native,first,settled,profile,roles,crops,deltas,outside,"alignment_%s_" % treatment)
		_report.alignment_cases.append(row)
	_view.set_static_bake_profile(null)
	if not passed:
		_error = "Framebuffer/coverage mismatch"
	return passed

# Keep exact diagnostic crops on rejection only, plus the actual atlas
# region. This makes line-order, sampling and foreground discrepancies
# distinguishable from a bare maximum delta in the next report.
func _save_failure_images(native: Image,first: Image,settled: Image,profile: Resource,roles: Array,crops: Array[Rect2i],deltas: Dictionary,outside: bool,prefix: String = "failure_") -> Array:
	var files := []
	var atlas: Texture2D = profile.get_meta("atlas")
	var atlas_image := atlas.get_image()
	var entries: Dictionary = profile.get_meta("entries",{})
	for i in range(roles.size()):
		var role: String = roles[i]
		var delta: Array = deltas[role]
		if delta[0] <= 1 and delta[1] <= 1:
			continue
		var stem := prefix+"%03d_%s" % [_report.cases.size(),role.replace("/","_")]
		var images := {"native":native,"first":first,"settled":settled}
		for key in images:
			var image: Image = images[key]
			if image != null:
				var name := stem+"_"+str(key)+".png"
				if image.get_region(crops[i]).save_png(_output.path_join(name)) == OK:
					files.append(name)
		if atlas_image != null:
			var name := stem+"_atlas.png"
			var region: Rect2i = entries[role].region
			if atlas_image.get_region(region).save_png(_output.path_join(name)) == OK:
				files.append(name)
	if not outside:
		for pair in [["native",native],["first",first],["settled",settled]]:
			var image: Image = pair[1]
			if image != null:
				var name := prefix+"%03d_full_%s.png" % [_report.cases.size(),pair[0]]
				if image.save_png(_output.path_join(name)) == OK:
					files.append(name)
	return files

func _save(palette: String,packed: Dictionary) -> Dictionary:
	var path := Profile.path_for(_driver,_physical,palette)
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
	for key in _metadata(palette,packed):
		file.store_string("metadata/%s = %s\n" % [key,var_to_str(_metadata(palette,packed)[key])])
	file.close()
	return {"resource":path,"png":png_path,"png_exact":true,"sha256":FileAccess.get_sha256(png_path)}

func _transient_profile(palette: String,packed: Dictionary) -> Resource:
	var profile := Resource.new()
	var metadata := _metadata(palette,packed)
	for key in metadata:
		profile.set_meta(key,metadata[key])
	profile.set_meta("atlas",ImageTexture.create_from_image(packed.image))
	return profile

# Failure-only, transient diagnostic. Never changes the ordinary replay
# implementation or the accepted case rows; the original failure remains.
func _install_alignment_treatment(profile: Resource,groups: Array,treatment: String) -> bool:
	_alignment_textures.clear()
	var atlas: Texture2D = profile.get_meta("atlas")
	var entries: Dictionary = profile.get_meta("entries",{})
	if treatment == "standalone":
		var image := atlas.get_image()
		if image == null or image.is_empty():
			return false
		for group in groups:
			for role in Profile.roles_for(group):
				var region: Rect2i = entries[role].region
				_alignment_textures[role] = ImageTexture.create_from_image(image.get_region(region))
	for group in groups:
		var layer: Control = _view._static_bake_layers.get(group)
		if not is_instance_valid(layer):
			return false
		var original := Callable(_view,"_draw_static_bake_layer").bind(group,layer)
		if not layer.draw.is_connected(original):
			return false
		layer.draw.disconnect(original)
		layer.draw.connect(_paint_alignment.bind(group,layer,profile,treatment))
		layer.queue_redraw()
	return true

func _paint_alignment(group: String,layer: Control,profile: Resource,treatment: String) -> void:
	var target := Profile.owner(_view,group)
	var commands: Array = _view._static_bake_commands(group,target)
	var roles := Profile.roles_for(group)
	for role in roles:
		_view._static_bake_results[role] = "baked" if not commands.is_empty() else "procedural"
	if commands.is_empty():
		return
	_view._draw_bay_fill(layer,group)
	var atlas: Texture2D = profile.get_meta("atlas")
	var inverse := Profile.Shell.project(layer).affine_inverse()
	layer.draw_set_transform_matrix(inverse)
	for i in range(commands.size()):
		var dest: Rect2 = commands[i][0]
		var region: Rect2 = commands[i][1]
		match treatment:
			"standalone":
				var texture: Texture2D = _alignment_textures[roles[i]]
				layer.draw_texture_rect(texture,dest,false)
			"polygon":
				var extent := atlas.get_size()
				var points := PackedVector2Array([dest.position,Vector2(dest.end.x,dest.position.y),dest.end,Vector2(dest.position.x,dest.end.y)])
				var uv := PackedVector2Array([region.position/extent,Vector2(region.end.x,region.position.y)/extent,region.end/extent,Vector2(region.position.x,region.end.y)/extent])
				layer.draw_polygon(points,PackedColorArray([Color.WHITE]),uv,atlas)
			"phase_left":
				dest.position.x -= 0.5
				layer.draw_texture_rect_region(atlas,dest,region,Color.WHITE,false,true)
			"phase_right":
				dest.position.x += 0.5
				layer.draw_texture_rect_region(atlas,dest,region,Color.WHITE,false,true)
			_:
				layer.draw_texture_rect_region(atlas,dest,region,Color.WHITE,false,true)
	layer.draw_set_transform_matrix(Transform2D.IDENTITY)

func _alignment_diagnose(palette: String,context: String,failed_group: String,profile: Resource) -> void:
	_report["alignment_cases"] = []
	_report["alignment_geometry"] = {}
	var entries: Dictionary = profile.get_meta("entries",{})
	var atlas: Texture2D = profile.get_meta("atlas")
	_report["alignment_atlas_size"] = str(atlas.get_size())
	for role in Profile.ROLES:
		var owner := Profile.owner(_view,Profile.group_for(role))
		var actual := Profile.geometry(_view,role)
		_report.alignment_geometry[role] = {"owner_transform":str(owner.get_global_transform_with_canvas()),"projected_transform":str(Profile.Shell.project(owner)),"rect":str(actual.get("rect")),"crop":str(actual.get("crop")),"origin":str(actual.get("origin")),"region":str(entries.get(role,{}).get("region"))}
	# Screen every other owner with the current treatment, even after the
	# first rejection. Then isolate atlas-vs-standalone, rectangle-vs-quad
	# and horizontal sampling phase on at most two failed owners.
	var failed: Array = [failed_group]
	for group in Profile.GROUPS:
		if group == failed_group:
			continue
		print("COMMS ALIGNMENT SCREEN: ",group)
		if not await _compare(palette,context,[group],profile,"current"):
			failed.append(group)
	for group in failed.slice(0,2):
		for treatment in ["standalone","polygon","phase_left","phase_right"]:
			print("COMMS ALIGNMENT TEST: ",group," / ",treatment)
			await _compare(palette,context,[group],profile,treatment)
	_alignment_textures.clear()

func _verify_context(palette: String,context: String,profile: Resource) -> bool:
	print("COMMS STATIC VERIFY: ",palette," / ",context)
	if not await _prepare(palette,context):
		_error = "Verification fixture rejected: "+context+" / "+_error
		return false
	if _timing.tier != "quick" or context == "standard":
		for group in Profile.GROUPS:
			if not await _compare(palette,context,[group],profile):
				var rejection: String = "Single-owner replay rejected: "+palette+" / "+context+" / "+str(group)+" / "+_error
				if probe_only and _timing.tier == "quick" and context == "standard" and not _report.cases.is_empty() and not bool(_report.cases.back().passed):
					await _alignment_diagnose(palette,context,group,profile)
				_error = rejection
				return false
	if not await _compare(palette,context,Profile.GROUPS,profile):
		_error = "Combined replay rejected: "+palette+" / "+context+" / "+_error
		return false
	return true

func _run() -> void:
	var pending := {}
	for palette in _timing.selected_palettes(P.IDS):
		var canonical := {}
		var packed := {}
		var profile: Resource
		var standard_checked := false
		if verify_only:
			profile = Profile.load_profile(_driver,_physical,_logical,palette)
			if profile == null:
				_finish("Missing or stale imported profile: "+palette)
				return
			var atlas: Texture2D = profile.get_meta("atlas")
			var imported := atlas.get_image()
			var png := Image.load_from_file(Profile.path_for(_driver,_physical,palette).get_basename()+".png")
			if imported == null or png == null or imported.is_empty() or png.is_empty():
				_finish("Cannot inspect imported atlas")
				return
			imported.convert(Image.FORMAT_RGBA8)
			png.convert(Image.FORMAT_RGBA8)
			if imported.get_size() != png.get_size() or imported.get_data() != png.get_data():
				_finish("Lossless import mismatch: "+palette)
				return
		else:
			for context in CONTEXTS:
				print("COMMS STATIC CAPTURE: ",palette," / ",context)
				if not await _prepare(palette,context):
					_finish("Fixture rejected: "+str(context)+" / "+_error)
					return
				for group in Profile.GROUPS:
					if not await _capture_group(palette,context,group,canonical):
						_finish("Capture rejected: "+palette+" / "+context+" / "+group+" / "+_error)
						return
				# Quick probes first verify the standard capture against
				# a freshly restored fixture. Reject an incorrect replay
				# before capturing the six remaining contexts. On success
				# still require every original capture and comparison.
				if probe_only and _timing.tier == "quick" and context == "standard":
					packed = _pack(canonical)
					if packed.is_empty():
						_finish("Incomplete or oversized bank: "+palette)
						return
					profile = _transient_profile(palette,packed)
					if not await _verify_context(palette,context,profile):
						_finish(_error)
						return
					standard_checked = true
			if not standard_checked:
				packed = _pack(canonical)
				if packed.is_empty():
					_finish("Incomplete or oversized bank: "+palette)
					return
				profile = _transient_profile(palette,packed)
		for context in CONTEXTS:
			if standard_checked and context == "standard":
				continue
			if not await _verify_context(palette,context,profile):
				_finish(_error)
				return
		if verify_only:
			_report.profiles.append({"palette":palette,"import_exact":true,"roles":Profile.ROLES.size()})
		else:
			var extent: Vector2i = packed.extent
			_report.profiles.append({"palette":palette,"roles":Profile.ROLES.size(),"atlas_size":str(extent),"rgba8_bytes":extent.x*extent.y*4})
			if not probe_only:
				pending[palette] = packed
		_write_report()
	for palette in pending:
		var saved := _save(palette,pending[palette])
		if saved.is_empty():
			_finish("Profile write failed; do not commit partial outputs: "+palette)
			return
		for row in _report.profiles:
			if row.palette == palette:
				row.merge(saved)
	_finish()
