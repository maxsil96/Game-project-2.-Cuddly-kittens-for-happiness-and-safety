extends "res://tests/sat_compact_bake_diagnostic.gd"
## Capture native opaque static construction over the real backing, then
## restore every foreground before comparing production-style replay.
const StaticProfile = preload("res://ui/instrumentation/sat_static_profile.gd")
const Replay = preload("res://ui/instrumentation/sat_static_replay.gd")
var _static_replay: Replay

func _ready() -> void:
	if DisplayServer.get_name() == "headless" or Engine.is_embedded_in_editor() or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		push_error("SAT static bake requires standalone Compatibility")
		get_tree().quit(2)
		return
	_driver = RenderingServer.get_current_rendering_driver_name()
	_output = Report.directory().path_join("sat_static_bake_%s_%s_%d" % ["verify" if verify_only else "generate",Time.get_datetime_string_from_system(true).replace(":","-"),OS.get_process_id()])
	_report = Report.metadata()
	_report.merge({"protocol":"sat-static-bake-v1","verify_only":verify_only,"complete":false,"profiles":[],"cases":[],"sources":StaticProfile.source_hashes()})
	var selection_error := _timing.configure(verify_only,P.IDS)
	if DirAccess.make_dir_recursive_absolute(_output) != OK or _report.sources.is_empty():
		_finish("Source identity or report directory unavailable")
		return
	if not selection_error.is_empty():
		_finish(selection_error)
		return
	_fixture = Shared.new()
	_fixture.test_mode = true
	_fixture._shared_tier = "comms"
	add_child(_fixture)
	_fixture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fixture.set_process_input(false)
	_fixture.app.preferences.show_fps = false
	_fixture.app.shell.set_fps_overlay_enabled(false)
	_timing.configure_fixture(_fixture.app,_report)
	_fixture.app._baked_rendering_requested = true
	_fixture.app.shell.set_baked_pilot_enabled(true)
	get_viewport().gui_disable_input = true
	await get_tree().create_timer(1.0).timeout
	_physical = get_window().size
	_logical = get_viewport_rect().size
	_report["physical"] = str(_physical)
	_report["logical"] = str(_logical)
	_report["driver"] = _driver
	_report["projection"] = str(get_viewport().get_final_transform())
	if not _timing.target_matches(_driver,_physical,_logical):
		_finish("Actual display/driver differs from requested native target")
		return
	if _physical not in Generator.TARGETS or _logical != Vector2(Generator.logical_size(_physical)):
		_finish("Select supported native fullscreen resolution in CONFIG")
		return
	if not verify_only and DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(StaticProfile.DIRECTORY)) != OK:
		_finish("Cannot create SAT static bank directory")
		return
	await _run()

func _finish(reason: String = "") -> void:
	_release_static()
	super._finish(reason)
	# Parent result backdrop remains the common exit/report mechanism.
	var backdrop := get_child(get_child_count()-1)
	var label := backdrop.get_child(0) as Label
	label.text = label.text.replace("SAT COMPACT BAKE","SAT STATIC BAKE")

func _release_static() -> void:
	if is_instance_valid(_static_replay):
		_static_replay.release()
		_static_replay.queue_free()
		_static_replay = null

func _prepare_static(palette: String, context: Array) -> bool:
	_release_static()
	if not await super._prepare(palette,context):
		return false
	var begin := Time.get_ticks_usec()
	var compact := Profile.load_profile(_driver,_physical,_logical,palette)
	_timing.record("fixed_profile_acquire",begin)
	if compact == null:
		_error = "Verified compact profile missing/stale"
		return false
	_view.set_compact_bake_profile(compact)
	if await _capture() == null:
		return false
	return _fixed_coverage(context)

func _fixed_coverage(context: Array) -> bool:
	var expected := 9 if context[1] == "rack" else (12 if context[1] == "lr" else 11)
	var compact := _view.compact_bake_status()
	var shell: Dictionary = _fixture.app._baked_rendering_status()
	var valid: bool = int(compact.baked) == expected and int(compact.total) == expected and int(shell.baked) == 12 and int(shell.total) == 12
	if not valid:
		_error = "Fixed compact/shell coverage failed: "+str(compact)+" / "+str(shell)
	return valid

func _hide_children(owner: Node, keep: CanvasItem, saved: Array) -> void:
	for child in owner.get_children():
		if child is CanvasItem and child != keep:
			saved.append([child,child.visible])
			child.hide()

func _restore_children(saved: Array) -> void:
	for item in saved:
		if is_instance_valid(item[0]):
			item[0].visible = item[1]

func _capture_group(group: String, canonical: Dictionary) -> bool:
	var owner := StaticProfile.group_owner(_view,group)
	var painter := StaticProfile.native_painter(_view,group)
	if not owner.draw.is_connected(painter):
		_error = "Native painter unavailable: "+group
		return false
	var entries := {}
	var crops: Array[Rect2i] = []
	for role in StaticProfile.roles_for(group):
		var entry := StaticProfile.geometry(_view,role)
		if entry.is_empty():
			_error = "Unsupported static crop: "+role
			return false
		for other in crops:
			if other.intersects(entry.crop):
				_error = "Overlapping same-owner crops"
				return false
		entries[role] = entry
		crops.append(entry.crop)
	var saved: Array = []
	var sky_modulate: Color = _view._sky.self_modulate
	if group == "face":
		_hide_children(_view._face,null,saved)
	elif group == "console":
		_hide_children(_view._face,_view._normal_readings,saved)
		_hide_children(_view._normal_readings,null,saved)
	else:
		_hide_children(_view._face,_view._sky,saved)
		_hide_children(_view._sky,_view._sky._grid_layer,saved)
		_view._sky.self_modulate = Color(1,1,1,0)
	owner.draw.disconnect(painter)
	owner.queue_redraw()
	var blank := await _capture()
	owner.draw.connect(painter)
	owner.queue_redraw()
	var native := await _capture()
	_view._sky.self_modulate = sky_modulate
	_restore_children(saved)
	if blank == null or native == null or not Generator.outside_bank_matches(native,blank,crops):
		_error = "Static native pixels outside reserved crops: "+group
		return false
	for role in entries:
		var entry: Dictionary = entries[role]
		var backing := blank.get_region(entry.crop)
		var clipped := native.get_region(entry.crop)
		if clipped.get_data() == backing.get_data():
			_error = "Blank static region: "+role
			return false
		if canonical.has(role):
			var prior: Dictionary = canonical[role]
			if not StaticProfile.matches(prior.entry,entry) or prior.backing.get_data() != backing.get_data() or prior.image.get_data() != clipped.get_data():
				_error = "Static geometry, backing or pixels vary by context: "+role
				return false
		else:
			canonical[role] = {"entry":entry,"backing":backing,"image":clipped}
	return await _capture() != null

func _pack_static(canonical: Dictionary) -> Dictionary:
	if canonical.size() != StaticProfile.ROLES.size():
		return {}
	var sizes: Array[Vector2i] = []
	for role in StaticProfile.ROLES:
		if not canonical.has(role):
			return {}
		var image: Image = canonical[role].image
		sizes.append(image.get_size())
	var limit := StaticProfile.atlas_limit(_physical)
	var packed := Generator.pack_sizes(sizes,limit.x,limit.y)
	if packed.is_empty():
		return {}
	var extent: Vector2i = packed.size
	var atlas := Image.create_empty(extent.x,extent.y,false,Image.FORMAT_RGBA8)
	atlas.fill(Color.BLACK)
	var entries := {}
	for i in range(StaticProfile.ROLES.size()):
		var role: String = StaticProfile.ROLES[i]
		var entry: Dictionary = canonical[role].entry.duplicate(true)
		var region: Rect2i = packed.regions[i]
		Generator.blit_padded(atlas,canonical[role].image,region)
		entry["region"] = region
		entries[role] = entry
	return {"image":atlas,"entries":entries,"extent":extent}

func _static_metadata(palette: String, packed: Dictionary) -> Dictionary:
	return {"schema":StaticProfile.SCHEMA,"driver":_driver,"physical":_physical,"logical":_logical,"palette":palette,
		"sources":_report.sources,"atlas_size":packed.extent,"entries":packed.entries}

func _static_transient(palette: String, packed: Dictionary) -> Resource:
	var profile := Resource.new()
	var metadata := _static_metadata(palette,packed)
	for key in metadata:
		profile.set_meta(key,metadata[key])
	profile.set_meta("atlas",ImageTexture.create_from_image(packed.image))
	return profile

func _compare_static(palette: String, context: Array, groups: Array, profile: Resource) -> bool:
	_release_static()
	var native := await _capture(_timing.comparison_frames)
	if native == null or not _fixed_coverage(context):
		return false
	var crops: Array[Rect2i] = []
	var entries: Dictionary = profile.get_meta("entries",{})
	var roles: Array = []
	for group in groups:
		for role in StaticProfile.roles_for(group):
			var actual := StaticProfile.geometry(_view,role)
			if not StaticProfile.matches(entries.get(role,{}),actual):
				_error = "Imported static geometry mismatch: "+role
				return false
			roles.append(role)
			crops.append(actual.crop)
	_static_replay = Replay.new()
	_view.add_child(_static_replay)
	if not _static_replay.install(_view,profile,groups):
		_error = "Static adapter install failed"
		return false
	var first := await _capture(1)
	var first_status := _static_replay.coverage()
	var settled := await _capture(_timing.comparison_frames)
	var settled_status := _static_replay.coverage()
	var compare_begin := Time.get_ticks_usec()
	var worst_first := 0
	var worst_settled := 0
	var deltas := {}
	for i in range(roles.size()):
		var a := _timing.compare_crop(native,first,crops[i])
		var b := _timing.compare_crop(native,settled,crops[i])
		deltas[roles[i]] = [a,b]
		worst_first = maxi(worst_first,a)
		worst_settled = maxi(worst_settled,b)
	var outside: bool = native != null and first != null and settled != null and Generator.outside_bank_matches(first,native,crops) and Generator.outside_bank_matches(settled,native,crops)
	var fixed := _fixed_coverage(context)
	_timing.record("pixel_compare",compare_begin)
	var passed: bool = outside and worst_first <= 1 and worst_settled <= 1 and int(first_status.baked) == roles.size() and int(settled_status.baked) == roles.size() and fixed
	_report.cases.append({"palette":palette,"context":context,"groups":groups,"roles":deltas,
		"first_max_delta":worst_first,"settled_max_delta":worst_settled,"outside_exact":outside,
		"first_coverage":first_status,"settled_coverage":settled_status,"compact":_view.compact_bake_status(),"shell":_fixture.app._baked_rendering_status(),"passed":passed})
	_write_report()
	_release_static()
	if not passed:
		_error = "Static framebuffer or coverage mismatch"
	return passed

func _save_static(palette: String, packed: Dictionary) -> Dictionary:
	var path := StaticProfile.path_for(_driver,_physical,palette)
	var png_path := path.get_basename()+".png"
	var image: Image = packed.image
	if image.save_png(ProjectSettings.globalize_path(png_path)) != OK:
		return {}
	var reload := Image.load_from_file(ProjectSettings.globalize_path(png_path))
	if reload == null or reload.is_empty():
		return {}
	reload.convert(Image.FORMAT_RGBA8)
	if reload.get_data() != image.get_data():
		return {}
	var file := FileAccess.open(ProjectSettings.globalize_path(path),FileAccess.WRITE)
	if file == null:
		return {}
	file.store_string("[gd_resource type=\"Resource\" load_steps=2 format=3]\n\n[ext_resource type=\"Texture2D\" path=\"%s\" id=\"1_atlas\"]\n\n[resource]\nmetadata/atlas = ExtResource(\"1_atlas\")\n" % png_path)
	var metadata := _static_metadata(palette,packed)
	for key in metadata:
		file.store_string("metadata/%s = %s\n" % [key,var_to_str(metadata[key])])
	file.close()
	return {"resource":path,"png":png_path,"png_exact":true,"sha256":FileAccess.get_sha256(png_path)}

func _run() -> void:
	var pending := {}
	for palette in _timing.selected_palettes(P.IDS):
		var canonical := {}
		var packed := {}
		var profile: Resource
		if verify_only:
			profile = StaticProfile.load_profile(_driver,_physical,_logical,palette)
			if profile == null:
				_finish("Missing or stale imported static profile: "+palette)
				return
			var path := StaticProfile.path_for(_driver,_physical,palette)
			var atlas: Texture2D = profile.get_meta("atlas")
			var imported := atlas.get_image()
			var png := Image.load_from_file(path.get_basename()+".png")
			if imported == null or png == null or imported.is_empty() or png.is_empty():
				_finish("Cannot inspect imported atlas: "+palette)
				return
			imported.convert(Image.FORMAT_RGBA8)
			png.convert(Image.FORMAT_RGBA8)
			if imported.get_size() != png.get_size() or imported.get_data() != png.get_data():
				_finish("Lossless static import mismatch: "+palette)
				return
		else:
			for context in CONTEXTS:
				print("SAT STATIC CAPTURE: ",palette," / ",context)
				if not await _prepare_static(palette,context):
					_finish("Cannot prepare context: "+str(context)+" / "+_error)
					return
				for group in StaticProfile.active_groups(_view):
					if not await _capture_group(group,canonical):
						_finish("Capture rejected: "+palette+" / "+str(context)+" / "+_error)
						return
			packed = _pack_static(canonical)
			if packed.is_empty() or not StaticProfile.regions_valid(packed.entries,packed.extent,_physical):
				_finish("Incomplete or oversized static bank: "+palette)
				return
			profile = _static_transient(palette,packed)
		for context in CONTEXTS:
			print("SAT STATIC VERIFY: ",palette," / ",context)
			if not await _prepare_static(palette,context):
				_finish("Cannot prepare verification context: "+str(context)+" / "+_error)
				return
			var groups := StaticProfile.active_groups(_view)
			# Test each owner independently; otherwise the nested sky
			# region could conceal a fascia discrepancy. Then test all.
			for group in groups:
				if not await _compare_static(palette,context,[group],profile):
					_finish("Single-owner replay rejected: "+palette+" / "+str(context)+" / "+_error)
					return
			if not await _compare_static(palette,context,groups,profile):
				_finish("Combined replay rejected: "+palette+" / "+str(context)+" / "+_error)
				return
		if verify_only:
			_report.profiles.append({"palette":palette,"import_exact":true,"roles":StaticProfile.ROLES.size()})
		else:
			pending[palette] = packed
		_write_report()
	for palette in pending:
		var saved := _save_static(palette,pending[palette])
		if saved.is_empty():
			_finish("Static profile write failed; do not commit partial outputs: "+palette)
			return
		saved.merge({"palette":palette,"roles":StaticProfile.ROLES.size(),"atlas_size":str(pending[palette].extent)})
		_report.profiles.append(saved)
	_finish()
