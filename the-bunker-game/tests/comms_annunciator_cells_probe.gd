extends "res://tests/comms_annunciator_bake_probe.gd"
## Transient independently selectable central lens skins. Capture actual
## projected cell partitions with the original native painter order.
## No production source changes or persistent assets.
const CellProfile = preload("res://ui/instrumentation/comms_annunciator_profile.gd")
var _cell_crops: Array[Rect2i] = []
var _geometry := {}
var _canonical := {}
var _regions := {}
var _states: Array[int] = []
var _drawn := 0

func _ready() -> void:
	if DisplayServer.get_name() == "headless" or Engine.is_embedded_in_editor() or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		push_error("COMMS annunciator cell probe requires standalone Compatibility")
		get_tree().quit(2)
		return
	_driver = RenderingServer.get_current_rendering_driver_name()
	var mode := "probe" if probe_only else ("verify" if verify_only else "generate")
	_output = Report.directory().path_join("comms_annunciator_bake_%s_%s_%d" % [mode,Time.get_datetime_string_from_system(true).replace(":","-"),OS.get_process_id()])
	_report = Report.metadata()
	_report.merge({"protocol":"comms-annunciator-bake-v1","partitions":[],"mode":mode,"verify_only":verify_only,"complete":false,"profiles":[],"cases":[],"captures":[],"replay_filter":"nearest","replay_coordinates":"physical_draw_transform","sources":CellProfile.source_hashes()})
	if probe_only:
		_timing.tier = "quick"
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
	if not verify_only and not probe_only and DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CellProfile.DIRECTORY)) != OK:
		_finish("Cannot create COMMS annunciator bank directory")
		return
	await _run()



# State-dependent pixel ownership is measured, not inferred from the
# nominal logical gap. A one-pixel raster rim can cross its rounded
# midpoint. Rectangles are half-open in physical pixel coordinates.
func _changed_bounds(reference: Image,candidate: Image) -> Rect2i:
	if reference == null or candidate == null or reference.get_size() != candidate.get_size():
		return Rect2i()
	var extent := reference.get_size()
	var a := reference.get_data()
	var b := candidate.get_data()
	var low := extent
	var high := Vector2i(-1,-1)
	for y in range(extent.y):
		for x in range(extent.x):
			var offset := (y*extent.x+x)*4
			if a[offset] != b[offset] or a[offset+1] != b[offset+1] or a[offset+2] != b[offset+2] or a[offset+3] != b[offset+3]:
				low.x = mini(low.x,x)
				low.y = mini(low.y,y)
				high.x = maxi(high.x,x)
				high.y = maxi(high.y,y)
	if high.x < low.x or high.y < low.y:
		return Rect2i()
	return Rect2i(_crop.position+low,high-low+Vector2i.ONE)

func _partition(changes: Dictionary) -> bool:
	_cell_crops.clear()
	var t := Shell.project(_owner)
	var first_left: Rect2 = _view._annunciator_cell(0)
	var first_right: Rect2 = _view._annunciator_cell(5)
	var nominal_x := roundi((t * Vector2((first_left.end.x+first_right.position.x)*0.5,first_left.position.y)).x)
	var min_x := _crop.position.x+1
	var max_x := _crop.end.x-1
	for cell in changes:
		var changed: Rect2i = changes[cell]
		if int(cell) < 5:
			min_x = maxi(min_x,changed.end.x)
		else:
			max_x = mini(max_x,changed.position.x)
	if min_x > max_x:
		_error = "Overlapping state dependencies across matrix columns"
		return false
	var split_x := clampi(nominal_x,min_x,max_x)
	var xs: Array[int] = [_crop.position.x,split_x,_crop.end.x]
	var ys: Array[int] = [_crop.position.y]
	var cuts := [{"axis":"x","nominal":nominal_x,"minimum":min_x,"maximum":max_x,"actual":split_x}]
	for row in range(4):
		var above: Rect2 = _view._annunciator_cell(row)
		var below: Rect2 = _view._annunciator_cell(row+1)
		var nominal_y := roundi((t * Vector2(above.position.x,(above.end.y+below.position.y)*0.5)).y)
		var min_y := ys[-1]+1
		var max_y := _crop.end.y-(4-row)
		for cell in changes:
			var changed: Rect2i = changes[cell]
			if int(cell)%5 <= row:
				min_y = maxi(min_y,changed.end.y)
			else:
				max_y = mini(max_y,changed.position.y)
		if min_y > max_y:
			_error = "Overlapping state dependencies across matrix row "+str(row)
			return false
		var split_y := clampi(nominal_y,min_y,max_y)
		ys.append(split_y)
		cuts.append({"axis":"y","row":row,"nominal":nominal_y,"minimum":min_y,"maximum":max_y,"actual":split_y})
	ys.append(_crop.end.y)
	var area := 0
	for col in range(2):
		for row in range(5):
			var cell := Rect2i(xs[col],ys[row],xs[col+1]-xs[col],ys[row+1]-ys[row])
			if not cell.has_area() or not _crop.encloses(cell):
				return false
			area += cell.get_area()
			_cell_crops.append(cell)
	for cell in changes:
		if not _cell_crops[int(cell)].encloses(changes[cell]):
			_error = "Measured dependency escapes its cell: "+str(cell)
			return false
	_report.partitions.append({"palette":_view.palette_id,"cuts":cuts,"changed_bounds":changes.duplicate(true),"crops":_cell_crops.duplicate()})
	return area == _crop.get_area()

func _actual_states() -> Array[int]:
	var result: Array[int] = []
	for i in range(10):
		result.append(int(_view._annunciator_key[i]) if i < _view._annunciator_key.size() else Conditions.State.INACTIVE)
	return result

func _apply_states(states: Array[int]) -> bool:
	if states.size() != 10:
		return false
	_states = states.duplicate()
	_plans.clear()
	for i in range(10):
		var state := states[i]
		var mode_lamp := i == 5
		var defined := i < 5 or mode_lamp
		if state not in [0,1,2] or (mode_lamp and state == 1) or (not defined and state != 0):
			return false
		var caption: String = "SAT-LR" if mode_lamp else (_view.ANNUNCIATOR_CAPTIONS[i] if defined else "RSVD %02d" % (i+1))
		var role := "" if state == Conditions.State.INACTIVE else ("accent" if mode_lamp else "alert_caution")
		var palette: String = _view.palette_id
		var plan := Draw.compact_annunciator_plan(_view._annunciator_cell(i),caption,palette,role,9,state == Conditions.State.STALE,not defined)
		if mode_lamp:
			plan.inks.on = false
		if not defined:
			plan.inks.ink = (plan.inks.ink as Color).lerp(P.color(palette,"background"),0.20)
			plan.source[1][2] = P.color(palette,"border").lerp(P.color(palette,"background"),0.55)
		_plans.append(plan)
	return true

func _paint_skin() -> void:
	if _stage_name != "replay":
		super._paint_skin()
		return
	_drawn = 0
	if _texture == null or _cell_crops.size() != 10:
		return
	var transform := Shell.project(_skin)
	var reference := Shell.project(_owner)
	if not Shell.near(transform.origin,reference.origin) or not Shell.near(transform.x,reference.x) or not Shell.near(transform.y,reference.y):
		return
	var commands := []
	for i in range(10):
		var region: Rect2i = _regions.get(_key(i,_states[i]),Rect2i())
		if not Shell.region_valid(region,Vector2i(_texture.get_size()),_cell_crops[i]):
			return
		commands.append([Rect2(_cell_crops[i]),Rect2(region)])
	_skin.draw_set_transform_matrix(transform.affine_inverse())
	for command in commands:
		var destination: Rect2 = command[0]
		destination.position += _phase
		_skin.draw_texture_rect_region(_texture,destination,command[1],Color.WHITE,false,true)
		_drawn += 1
	_skin.draw_set_transform_matrix(Transform2D.IDENTITY)
	_painted = _drawn == 10

func _key(cell: int,state: int) -> String:
	return "%d/%d" % [cell,state]

func _pattern(offset: int,mixed: bool,mode_on: bool) -> Array[int]:
	var result: Array[int] = []
	for i in range(10):
		result.append(posmod(offset+i,3) if mixed and i < 5 else (offset if i < 5 else (2 if i == 5 and mode_on else 0)))
	return result

func _capture_cells(palette: String,context: String) -> bool:
	var blank := await _capture_stage_matrix("blank")
	if blank == null:
		return false
	var crops: Array[Rect2i] = [_crop]
	var inactive := _pattern(0,false,false)
	if not _apply_states(inactive):
		return false
	var prefix := await _capture_stage_matrix("prefix")
	if prefix == null or not Generator.outside_bank_matches(prefix,blank,crops):
		_error = "Inactive matrix prefix spills outside crop"
		return false
	var baseline := prefix.get_region(_crop)
	var backing := blank.get_region(_crop)
	var samples := {}
	var changes := {}
	# Change exactly one lamp at a time. This measures its physical
	# dependency, including rim pixels in a nominal neighbor's gap.
	for i in range(6):
		for state in ([1,2] if i < 5 else [2]):
			var states := inactive.duplicate()
			states[i] = state
			if not _apply_states(states):
				return false
			var capture := await _capture_stage_matrix("prefix")
			if capture == null or not Generator.outside_bank_matches(capture,blank,crops):
				_error = "Isolated cell prefix spills outside matrix: "+_key(i,state)
				return false
			var raster := capture.get_region(_crop)
			var changed := _changed_bounds(baseline,raster)
			if not changed.has_area():
				_error = "No visible construction change for "+_key(i,state)
				return false
			changes[i] = (changes[i] as Rect2i).merge(changed) if changes.has(i) else changed
			samples[_key(i,state)] = raster
			_report.captures.append({"palette":palette,"context":context,"cell":i,"state":state,"changed":str(changed),"outside_exact":true})
	if not _partition(changes):
		return false
	_report.partitions.back()["context"] = context
	# Use the inactive matrix as the common invariant construction.
	# Each nonzero variant comes from its own isolated native capture.
	for i in range(10):
		var crop := _cell_crops[i]
		var local := Rect2i(crop.position-_crop.position,crop.size)
		for state in ([0,1,2] if i < 5 else ([0,2] if i == 5 else [0])):
			var key := _key(i,state)
			var raster: Image = baseline if state == 0 else samples[key]
			var image := raster.get_region(local)
			var blank_cell := backing.get_region(local)
			if image.get_data() == blank_cell.get_data():
				_error = "Empty cell prefix: "+key
				return false
			if state != 0:
				var own: Array[Rect2i] = [local]
				if not Generator.outside_bank_matches(raster,baseline,own):
					_error = "Isolated cell state affects another partition: "+key
					return false
			if _canonical.has(key):
				var prior: Dictionary = _canonical[key]
				if prior.crop != crop or prior.backing.get_data() != blank_cell.get_data() or prior.image.get_data() != image.get_data():
					_error = "Context-dependent cell crop: "+context+" / "+key
					return false
			else:
				_canonical[key] = {"crop":crop,"backing":blank_cell,"image":image}
	_report.captures.append({"palette":palette,"context":context,"state":"inactive_base","outside_exact":true,"cells":10})
	_write_report()
	return _canonical.size() == 21

func _pack_cells() -> Dictionary:
	if _canonical.size() != 21:
		return {}
	var keys := _canonical.keys()
	var sizes: Array[Vector2i] = []
	for key in keys:
		var image: Image = _canonical[key].image
		sizes.append(image.get_size())
	var packed := Generator.pack_sizes(sizes)
	if packed.is_empty():
		return {}
	var extent: Vector2i = packed.size
	var atlas := Image.create_empty(extent.x,extent.y,false,Image.FORMAT_RGBA8)
	atlas.fill(Color.BLACK)
	var regions := {}
	for i in range(keys.size()):
		var region: Rect2i = packed.regions[i]
		Generator.blit_padded(atlas,_canonical[keys[i]].image,region)
		regions[keys[i]] = region
	if not CellProfile.inventory_valid(_geometry,_cell_crops,regions,extent,_physical):
		return {}
	return {"image":atlas,"extent":extent,"geometry":_geometry.duplicate(true),"crops":_cell_crops.duplicate(),"regions":regions}

func _metadata_cells(palette: String,packed: Dictionary) -> Dictionary:
	return {"schema":CellProfile.SCHEMA,"driver":_driver,"physical":_physical,"logical":_logical,"palette":palette,"sources":_report.sources,"atlas_size":packed.extent,"geometry":packed.geometry,"crops":packed.crops,"regions":packed.regions,"replay_phase":CellProfile.replay_phase(_driver,_physical,_logical)}

func _transient_cells(palette: String,packed: Dictionary) -> Resource:
	var resource := Resource.new()
	var metadata := _metadata_cells(palette,packed)
	for key in metadata:
		resource.set_meta(key,metadata[key])
	resource.set_meta("atlas",ImageTexture.create_from_image(packed.image))
	return resource

func _bind_cells(profile: Resource) -> bool:
	if profile == null:
		return false
	var actual := CellProfile.geometry(_view)
	var expected: Dictionary = profile.get_meta("geometry",{})
	if not Profile.matches(expected,actual) or actual.get("crop") != _crop:
		_error = "Matrix projected geometry mismatch"
		return false
	var crops: Array = profile.get_meta("crops",[])
	var regions: Dictionary = profile.get_meta("regions",{})
	var atlas_size: Vector2i = profile.get_meta("atlas_size",Vector2i.ZERO)
	if not CellProfile.inventory_valid(expected,crops,regions,atlas_size,_physical):
		return false
	_texture = profile.get_meta("atlas",null) as Texture2D
	if _texture == null or Vector2i(_texture.get_size()) != atlas_size:
		return false
	_cell_crops.assign(crops)
	# Replay working state must not alias pending descriptor metadata.
	_regions = regions.duplicate(true)
	return true

func _save_cells(palette: String,packed: Dictionary) -> Dictionary:
	var path := CellProfile.path_for(_driver,_physical,palette)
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
	var metadata := _metadata_cells(palette,packed)
	for key in metadata:
		file.store_string("metadata/%s = %s\n" % [key,var_to_str(metadata[key])])
	file.close()
	return {"resource":path,"png":png_path,"png_exact":true,"sha256":FileAccess.get_sha256(png_path)}

func _compare_cells(palette: String,context: String,states: Array[int],actual: bool) -> bool:
	if not _apply_states(states):
		return false
	var native := await _capture_stage_matrix("actual" if actual else "native")
	var native_counts := _counts()
	if native == null:
		return false
	if actual:
		var clone := await _capture_stage_matrix("native")
		var whole: Array[Rect2i] = [_crop]
		if clone == null or _timing.compare_crop(native,clone,_crop) != 0 or not Generator.outside_bank_matches(clone,native,whole):
			_error = "Actual native matrix clone mismatch"
			return false
	_phase = CellProfile.replay_phase(_driver,_physical,_logical)
	_drawn = 0
	var first := await _capture_stage_matrix("replay",1)
	var first_drawn := _drawn
	var first_fg := _foreground_painted
	var settled := await _capture(_timing.comparison_frames)
	var candidate_counts := _counts()
	var first_delta := _timing.compare_crop(native,first,_crop)
	var settled_delta := _timing.compare_crop(native,settled,_crop)
	var crops: Array[Rect2i] = [_crop]
	var outside := first != null and settled != null and Generator.outside_bank_matches(first,native,crops) and Generator.outside_bank_matches(settled,native,crops)
	var passed := outside and first_delta <= 1 and settled_delta <= 1 and first_drawn == 10 and _drawn == 10 and first_fg and _foreground_painted and _fixed()
	_report.cases.append({"palette":palette,"context":context,"actual":actual,"states":states,"first_max_delta":first_delta,"settled_max_delta":settled_delta,"outside_exact":outside,"first_coverage":first_drawn,"settled_coverage":_drawn,"native_canvas":native_counts,"candidate_canvas":candidate_counts,"passed":passed})
	_write_report()
	if not passed:
		native.get_region(_crop).save_png(_output.path_join(context+"_native.png"))
		if first != null:
			first.get_region(_crop).save_png(_output.path_join(context+"_first.png"))
		if settled != null:
			settled.get_region(_crop).save_png(_output.path_join(context+"_settled.png"))
		_error = "Independent cell replay rejected: "+str(states)
	return passed

func _run() -> void:
	_report["scope"] = "21-state central cell bank, measured isolated-state ownership; actual and mixed native comparisons, static fixed and caps native."
	var contexts: Array = ["standard","long_range"] if probe_only else CONTEXTS.duplicate()
	var pending := {}
	for palette in _timing.selected_palettes(P.IDS):
		_canonical.clear()
		_regions = {}
		_geometry = {}
		var packed := {}
		var profile: Resource
		if verify_only:
			profile = CellProfile.load_profile(_driver,_physical,_logical,palette)
			if profile == null:
				_finish("Missing or stale imported matrix profile: "+palette)
				return
			var atlas: Texture2D = profile.get_meta("atlas")
			var imported := atlas.get_image()
			var png := Image.load_from_file(CellProfile.path_for(_driver,_physical,palette).get_basename()+".png")
			if imported == null or png == null or imported.is_empty() or png.is_empty():
				_finish("Cannot inspect imported matrix atlas")
				return
			imported.convert(Image.FORMAT_RGBA8)
			png.convert(Image.FORMAT_RGBA8)
			if imported.get_size() != png.get_size() or imported.get_data() != png.get_data():
				_finish("Lossless matrix import mismatch: "+palette)
				return
			_report.profiles.append({"palette":palette,"import_exact":true,"roles":10,"states":21})
		else:
			for context in contexts:
				print("COMMS ANNUNCIATOR CAPTURE: ",palette," / ",context)
				if not await _prepare_matrix(palette,context):
					_finish("Matrix geometry rejected: "+context+" / "+_error)
					return
				var actual := CellProfile.geometry(_view)
				if actual.is_empty() or actual.get("crop") != _crop or (not _geometry.is_empty() and not Profile.matches(_geometry,actual)):
					_finish("Matrix geometry changed: "+context)
					return
				_geometry = actual
				if not await _capture_cells(palette,context):
					_finish("Cell capture rejected: "+context+" / "+_error)
					return
			packed = _pack_cells()
			if packed.is_empty():
				_finish("Incomplete matrix atlas")
				return
			profile = _transient_cells(palette,packed)
			var extent: Vector2i = packed.extent
			_report.profiles.append({"palette":palette,"atlas_size":str(extent),"raw_rgba_bytes":extent.x*extent.y*4,"roles":10,"states":21})
		for context in contexts:
			print("COMMS ANNUNCIATOR VERIFY: ",palette," / ",context)
			if not await _prepare_matrix(palette,context) or not _bind_cells(profile):
				_finish("Matrix replay binding rejected: "+context+" / "+_error)
				return
			var actual := _actual_states()
			if not await _compare_cells(palette,context,actual,true):
				_finish(_error)
				return
			for mixed in [false,true]:
				for offset in range(3):
					for mode_on in [false,true]:
						if not await _compare_cells(palette,context,_pattern(offset,mixed,mode_on),false):
							_finish(_error)
							return
		_cleanup_matrix()
		if not verify_only and not probe_only:
			pending[palette] = packed
		_write_report()
	# Validate every pending descriptor before any persistent output.
	for palette in pending:
		var candidate: Dictionary = pending[palette]
		if not CellProfile.inventory_valid(candidate.geometry,candidate.crops,candidate.regions,candidate.extent,_physical):
			_finish("Pending matrix descriptor invalid: "+palette)
			return
	# Persist nothing until all four palettes and seven contexts passed.
	for palette in pending:
		var saved := _save_cells(palette,pending[palette])
		if saved.is_empty():
			_finish("Matrix profile write failed; do not commit partial outputs: "+palette)
			return
		for row in _report.profiles:
			if row.palette == palette:
				row.merge(saved)
	_finish()
