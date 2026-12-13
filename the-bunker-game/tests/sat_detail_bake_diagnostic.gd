extends "res://tests/sat_static_bake_diagnostic.gd"
## Capture only the finite housing/lens/cap prefix; compare with real
## native foreground restored. The established static and compact banks
## remain fixed baked. No player saves or synthetic station mutations.
const DetailProfile = preload("res://ui/instrumentation/sat_detail_profile.gd")
const DetailReplay = preload("res://ui/instrumentation/sat_detail_replay.gd")
const HEATER_MODES := ["OFF","ANTI-ICE","DE-ICE"]
var _detail: DetailReplay

func _ready() -> void:
	if DisplayServer.get_name() == "headless" or Engine.is_embedded_in_editor() or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		push_error("SAT detail bake requires standalone Compatibility")
		get_tree().quit(2)
		return
	print("SAT DETAIL START: diagnostic ready")
	_driver = RenderingServer.get_current_rendering_driver_name()
	_output = Report.directory().path_join("sat_detail_bake_%s_%s_%d" % ["verify" if verify_only else "generate",Time.get_datetime_string_from_system(true).replace(":","-"),OS.get_process_id()])
	print("SAT DETAIL START: report metadata")
	_report = Report.metadata()
	print("SAT DETAIL START: source identity")
	_report.merge({"protocol":"sat-detail-bake-v1","verify_only":verify_only,"complete":false,"profiles":[],"cases":[],"sources":DetailProfile.source_hashes()})
	var selection_error := _timing.configure(verify_only,P.IDS)
	if DirAccess.make_dir_recursive_absolute(_output) != OK or _report.sources.is_empty():
		_finish("Source identity or report directory unavailable")
		return
	if not selection_error.is_empty():
		_finish(selection_error)
		return
	print("SAT DETAIL START: report directory ",_output)
	_write_report()
	print("SAT DETAIL START: construct shared fixture")
	_fixture = Shared.new()
	_fixture.test_mode = true
	_fixture._shared_tier = "comms"
	add_child(_fixture)
	print("SAT DETAIL START: fixture constructed")
	_fixture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fixture.set_process_input(false)
	_fixture.app.preferences.show_fps = false
	_fixture.app.shell.set_fps_overlay_enabled(false)
	_timing.configure_fixture(_fixture.app,_report)
	_fixture.app._baked_rendering_requested = true
	_fixture.app.shell.set_baked_pilot_enabled(true)
	get_viewport().gui_disable_input = true
	print("SAT DETAIL START: wait for initial display")
	await get_tree().create_timer(1.0).timeout
	print("SAT DETAIL START: initial display settled")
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
	if not verify_only and DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DetailProfile.DIRECTORY)) != OK:
		_finish("Cannot create SAT detail bank directory")
		return
	print("SAT DETAIL START: target confirmed ",_driver," ",_physical," / ",_logical)
	await _run()


func _finish(reason: String = "") -> void:
	_release_detail()
	super._finish(reason)
	var backdrop := get_child(get_child_count()-1)
	var label := backdrop.get_child(0) as Label
	label.text = label.text.replace("SAT STATIC BAKE","SAT DETAIL BAKE")

func _release_detail() -> void:
	if is_instance_valid(_view):
		for button in _view._heat_buttons:
			button.detail_painter = Callable()
			button.set_bake_capture()
		_view._detail_bank = null
		_view._face_live.queue_redraw()
		_view._console_live.queue_redraw()
	_detail = null

func _prepare_detail(palette: String,context: Array) -> bool:
	_release_detail()
	if not await super._prepare_static(palette,context):
		return false
	var begin := Time.get_ticks_usec()
	var static_profile := StaticProfile.load_profile(_driver,_physical,_logical,palette)
	_timing.record("fixed_profile_acquire",begin)
	if static_profile == null:
		_error = "Verified static profile missing/stale"
		return false
	_static_replay = Replay.new()
	_view.add_child(_static_replay)
	if not _static_replay.install(_view,static_profile,StaticProfile.active_groups(_view)):
		_error = "Static adapter install failed"
		return false
	_detail = DetailReplay.new()
	_detail.bind_view(_view)
	_view._detail_bank = _detail
	for i in range(3):
		var button := _view._heat_buttons[i]
		button.detail_painter = _detail.paint_heater.bind(button,DetailProfile.HEATERS[i])
	_set_detail_stage("native")
	return await _capture() != null and _fixed_detail_coverage(context)

func _fixed_detail_coverage(context: Array) -> bool:
	var expected := 6 if context[1] == "rack" else 7
	if not _fixed_coverage(context) or not is_instance_valid(_static_replay):
		return false
	var static_status := _static_replay.coverage()
	var valid: bool = int(static_status.baked) == expected and int(static_status.total) == expected
	if not valid:
		_error = "Fixed static coverage failed: "+str(static_status)
	return valid

func _select_heater(mode: String,context: Array) -> bool:
	if _view._unit.heater_mode != mode:
		var outcome: Dictionary = _fixture.app.station_session.satellite_command("heater",_view.terminal_id,mode)
		if not bool(outcome.get("accepted",false)):
			_error = "Heater command rejected: "+str(outcome)
			return false
		_fixture.app._refresh_overview()
	if _view._unit.heater_mode != mode or (context[1] == "target" and not _view._target_preview):
		_error = "Heater fixture state or preview mismatch"
		return false
	return await _capture() != null and _fixed_detail_coverage(context)

func _set_detail_stage(stage: String,mask: int = -1,variant: int = -1) -> void:
	_detail.stage = stage
	_detail.condition_mask = mask
	_detail.numeric_variant = variant
	_detail.observed.clear()
	_detail.statuses.clear()
	_view._face_live.queue_redraw()
	_view._console_live.queue_redraw()
	for button in _view._heat_buttons:
		button.queue_redraw()

func _heater_stage(stage: String,enabled_mode: int = -1,focused: bool = false) -> void:
	for button in _view._heat_buttons:
		var mode: int = BaseButton.DRAW_DISABLED if button.disabled else enabled_mode
		button.set_bake_capture(stage,mode,button.indicator_on,focused)

func _inventory(roles: Array,heater_mode: int = -1) -> Dictionary:
	var entries := {}
	var crops: Array[Rect2i] = []
	for role in roles:
		var entry: Dictionary
		var state: String
		if role in DetailProfile.HEATERS:
			var button := _view._heat_buttons[DetailProfile.HEATERS.find(role)]
			entry = DetailProfile.geometry(button,Rect2(Vector2.ZERO,button.size))
			var mode: int = BaseButton.DRAW_DISABLED if button.disabled else (int(button.get_draw_mode()) if heater_mode < 0 else heater_mode)
			state = DetailProfile.heater_state(button,mode)
		else:
			var observation: Dictionary = _detail.observed.get(role,{})
			entry = observation.get("geometry",{})
			state = observation.get("state","")
		if entry.is_empty() or state not in DetailProfile.states(role):
			_error = "Unsupported detail crop/state: "+role+" / "+state
			return {}
		var crop: Rect2i = entry.crop
		for other in crops:
			if other.intersects(crop):
				_error = "Simultaneous detail crops overlap: "+role
				return {}
		crops.append(crop)
		entries[role] = {"entry":entry,"state":state}
	return {"entries":entries,"crops":crops}

func _record_capture(blank: Image,prefix: Image,inventory: Dictionary,canonical: Dictionary) -> bool:
	if blank == null or prefix == null or inventory.is_empty() or not Generator.outside_bank_matches(prefix,blank,inventory.crops):
		_error = "Detail prefix spills outside reserved crops"
		return false
	for role in inventory.entries:
		var record: Dictionary = inventory.entries[role]
		var entry: Dictionary = record.entry
		var state: String = record.state
		var backing := blank.get_region(entry.crop)
		var clipped := prefix.get_region(entry.crop)
		if clipped.get_data() == backing.get_data():
			_error = "Blank detail prefix: "+role+" / "+state
			return false
		if not canonical.has(role):
			canonical[role] = {"entry":entry,"backings":{},"images":{}}
		var prior: Dictionary = canonical[role]
		if not DetailProfile.matches(prior.entry,entry):
			_error = "Detail aperture varies by context: "+role
			return false
		if prior.images.has(state):
			if prior.backings[state].get_data() != backing.get_data() or prior.images[state].get_data() != clipped.get_data():
				_error = "Detail backing or prefix varies: "+role+" / "+state
				return false
		else:
			prior.backings[state] = backing
			prior.images[state] = clipped
	return true

func _capture_housings(canonical: Dictionary) -> bool:
	var roles := DetailProfile.housing_roles(_view)
	for mask in [0,31]:
		_set_detail_stage("blank",mask,0)
		var blank := await _capture()
		_set_detail_stage("prefix",mask,0)
		var prefix := await _capture()
		var inventory := _inventory(roles)
		if not _record_capture(blank,prefix,inventory,canonical):
			return false
	_set_detail_stage("native")
	return await _capture() != null

func _capture_heaters(canonical: Dictionary,context: Array) -> bool:
	for selected in HEATER_MODES:
		if not await _select_heater(selected,context):
			return false
		# In target preview every engine cap is disabled; one capture
		# covers the actual selected/blocked states without duplicate modes.
		var modes: Array = DetailProfile.ENABLED_MODES
		if _view._target_preview:
			for button in _view._heat_buttons:
				if not button.disabled:
					_error = "Target preview must disable all heater commands"
					return false
			modes = [BaseButton.DRAW_DISABLED]
		for enabled_mode in modes:
			_heater_stage("blank",enabled_mode)
			var blank := await _capture()
			_heater_stage("prefix",enabled_mode)
			var prefix := await _capture()
			var inventory := _inventory(DetailProfile.HEATERS,enabled_mode)
			if not _record_capture(blank,prefix,inventory,canonical):
				return false
		_heater_stage("",-1)
		if await _capture() == null:
			return false
	return true

func _pack_detail(canonical: Dictionary) -> Dictionary:
	if canonical.size() != DetailProfile.ROLES.size():
		return {}
	var sizes: Array[Vector2i] = []
	for role in DetailProfile.ROLES:
		if not canonical.has(role) or canonical[role].images.size() != DetailProfile.states(role).size():
			return {}
		for state in DetailProfile.states(role):
			if not canonical[role].images.has(state):
				return {}
			var image: Image = canonical[role].images[state]
			sizes.append(image.get_size())
	var packed := Generator.pack_sizes(sizes)
	if packed.is_empty():
		return {}
	var extent: Vector2i = packed.size
	var atlas := Image.create_empty(extent.x,extent.y,false,Image.FORMAT_RGBA8)
	atlas.fill(Color.BLACK)
	var entries := {}
	var index := 0
	for role in DetailProfile.ROLES:
		var entry: Dictionary = canonical[role].entry.duplicate(true)
		entry["regions"] = {}
		for state in DetailProfile.states(role):
			var region: Rect2i = packed.regions[index]
			Generator.blit_padded(atlas,canonical[role].images[state],region)
			entry.regions[state] = region
			index += 1
		entries[role] = entry
	return {"image":atlas,"entries":entries,"extent":extent}

func _compare_detail(palette: String,context: Array,profile: Resource,mask: int,variant: int,mode: int,focused: bool) -> bool:
	var roles := DetailProfile.active_roles(_view)
	_detail.profile = profile
	_set_detail_stage("native",mask,variant)
	if not _view._rack_preview:
		_heater_stage("native",mode,focused)
	var native := await _capture(_timing.comparison_frames)
	var inventory := _inventory(roles,mode)
	if native == null or inventory.is_empty() or not _fixed_detail_coverage(context):
		return false
	var entries: Dictionary = profile.get_meta("entries",{})
	for role in roles:
		if not DetailProfile.matches(entries.get(role,{}),inventory.entries[role].entry):
			_error = "Detail geometry mismatch: "+role
			return false
	_set_detail_stage("replay",mask,variant)
	if not _view._rack_preview:
		_heater_stage("replay",mode,focused)
	var first := await _capture(1)
	var first_status := _detail.coverage(roles)
	var settled := await _capture(_timing.comparison_frames)
	var settled_status := _detail.coverage(roles)
	var compare_begin := Time.get_ticks_usec()
	var worst_first := 0
	var worst_settled := 0
	var deltas := {}
	for role in roles:
		var crop: Rect2i = inventory.entries[role].entry.crop
		var a := _timing.compare_crop(native,first,crop)
		var b := _timing.compare_crop(native,settled,crop)
		deltas[role] = [a,b]
		worst_first = maxi(worst_first,a)
		worst_settled = maxi(worst_settled,b)
	var outside: bool = native != null and first != null and settled != null and Generator.outside_bank_matches(first,native,inventory.crops) and Generator.outside_bank_matches(settled,native,inventory.crops)
	_timing.record("pixel_compare",compare_begin)
	var passed: bool = outside and worst_first <= 1 and worst_settled <= 1 and int(first_status.baked) == roles.size() and int(settled_status.baked) == roles.size() and _fixed_detail_coverage(context)
	_report.cases.append({"palette":palette,"context":context,"heater":_view._unit.heater_mode,"mode":mode,"mask":mask,"numeric_variant":variant,"focus":focused,
		"roles":deltas,"first_max_delta":worst_first,"settled_max_delta":worst_settled,"outside_exact":outside,
		"first_coverage":first_status,"settled_coverage":settled_status,"compact":_view.compact_bake_status(),"static":_static_replay.coverage(),"shell":_fixture.app._baked_rendering_status(),"passed":passed})
	_write_report()
	_set_detail_stage("native")
	_heater_stage("",-1)
	if not passed:
		_error = "Detail framebuffer or activation mismatch"
	return passed

func _verify_detail_context(palette: String,context: Array,profile: Resource) -> bool:
	if not await _prepare_detail(palette,context):
		return false
	if _view._rack_preview:
		for mask in ([0,31,-1] if _timing.tier == "quick" else [0,31,21,-1]):
			if not await _compare_detail(palette,context,profile,mask,-1,-1,false):
				return false
		return true
	for selected in HEATER_MODES:
		if not await _select_heater(selected,context):
			return false
		var masks := [0,31,21,10]
		var variants := [0,1,2,-1]
		# Quick retains all actual heater modes, one synthetic appearance per
		# selection and the actual-state control. Full keeps every variant.
		var indices: Array = [HEATER_MODES.find(selected)] if _timing.tier == "quick" else range(DetailProfile.ENABLED_MODES.size())
		for i in indices:
			if not await _compare_detail(palette,context,profile,masks[i],variants[i],DetailProfile.ENABLED_MODES[i],i%2 == 1):
				return false
		# Ordinary actual draw modes/readings/lens states as negative control.
		if not await _compare_detail(palette,context,profile,-1,-1,-1,false):
			return false
	return true

func _run() -> void:
	var pending := {}
	for palette in _timing.selected_palettes(P.IDS):
		var canonical := {}
		var packed := {}
		var profile: Resource
		if verify_only:
			print("SAT DETAIL IMPORT: ",palette," / load profile")
			profile = DetailProfile.load_profile(_driver,_physical,_logical,palette)
			if profile == null:
				_finish("Missing or stale imported detail profile: "+palette)
				return
			var path := DetailProfile.path_for(_driver,_physical,palette)
			var atlas: Texture2D = profile.get_meta("atlas")
			print("SAT DETAIL IMPORT: ",palette," / atlas readback")
			var imported := atlas.get_image()
			print("SAT DETAIL IMPORT: ",palette," / disk PNG")
			var png := Image.load_from_file(path.get_basename()+".png")
			if imported == null or png == null or imported.is_empty() or png.is_empty():
				_finish("Cannot inspect imported detail atlas: "+palette)
				return
			print("SAT DETAIL IMPORT: ",palette," / compare bytes")
			imported.convert(Image.FORMAT_RGBA8)
			png.convert(Image.FORMAT_RGBA8)
			if imported.get_size() != png.get_size() or imported.get_data() != png.get_data():
				_finish("Lossless detail import mismatch: "+palette)
				return
			print("SAT DETAIL IMPORT: ",palette," / exact")
		else:
			for context in CONTEXTS:
				print("SAT DETAIL CAPTURE: ",palette," / ",context)
				if not await _prepare_detail(palette,context) or not await _capture_housings(canonical):
					_finish("Housing capture rejected: "+palette+" / "+str(context)+" / "+_error)
					return
				if not _view._rack_preview and not await _capture_heaters(canonical,context):
					_finish("Heater capture rejected: "+palette+" / "+str(context)+" / "+_error)
					return
			packed = _pack_detail(canonical)
			if packed.is_empty() or not DetailProfile.regions_valid(packed.entries,packed.extent,_physical):
				_finish("Incomplete or oversized detail bank: "+palette+" / "+str(canonical.keys()))
				return
			profile = Resource.new()
			var metadata := _detail_metadata(palette,packed)
			for key in metadata:
				profile.set_meta(key,metadata[key])
			profile.set_meta("atlas",ImageTexture.create_from_image(packed.image))
		for context in CONTEXTS:
			print("SAT DETAIL VERIFY: ",palette," / ",context)
			if not await _verify_detail_context(palette,context,profile):
				_finish("Detail replay rejected: "+palette+" / "+str(context)+" / "+_error)
				return
		if verify_only:
			_report.profiles.append({"palette":palette,"import_exact":true,"roles":DetailProfile.ROLES.size()})
		else:
			pending[palette] = packed
		_write_report()
	for palette in pending:
		var saved := _save_detail(palette,pending[palette])
		if saved.is_empty():
			_finish("Detail profile write failed; do not commit partial outputs: "+palette)
			return
		saved.merge({"palette":palette,"roles":DetailProfile.ROLES.size(),"atlas_size":str(pending[palette].extent)})
		_report.profiles.append(saved)
	_finish()

func _detail_metadata(palette: String,packed: Dictionary) -> Dictionary:
	return {"schema":DetailProfile.SCHEMA,"driver":_driver,"physical":_physical,"logical":_logical,"palette":palette,
		"sources":_report.sources,"atlas_size":packed.extent,"entries":packed.entries}

func _save_detail(palette: String, packed: Dictionary) -> Dictionary:
	var path := DetailProfile.path_for(_driver,_physical,palette)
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
	var metadata := _detail_metadata(palette,packed)
	for key in metadata:
		file.store_string("metadata/%s = %s\n" % [key,var_to_str(metadata[key])])
	file.close()
	return {"resource":path,"png":png_path,"png_exact":true,"sha256":FileAccess.get_sha256(png_path)}


