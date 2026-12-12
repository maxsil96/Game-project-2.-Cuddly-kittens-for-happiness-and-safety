extends "res://tests/comms_annunciator_bake_probe.gd"
## Transient independently selectable central lens skins. Capture actual
## projected cell partitions with the original native painter order.
## No production source changes or persistent assets.
var _cell_crops: Array[Rect2i] = []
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
	var mode := "probe"
	_output = Report.directory().path_join("comms_annunciator_cells_%s_%s_%d" % [mode,Time.get_datetime_string_from_system(true).replace(":","-"),OS.get_process_id()])
	_report = Report.metadata()
	_report.merge({"protocol":"comms-annunciator-cells-v1","mode":mode,"verify_only":false,"complete":false,"profiles":[],"cases":[],"captures":[],"replay_filter":"nearest","replay_coordinates":"physical_draw_transform","sources":Profile.source_hashes()})
	_timing.tier = "quick"
	var problem := _timing.configure(true,P.IDS)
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
	await _run()



func _partition() -> bool:
	_cell_crops.clear()
	var t := Shell.project(_owner)
	var left: Rect2 = _view._annunciator_cell(0)
	var right: Rect2 = _view._annunciator_cell(5)
	var split_x := roundi((t * Vector2((left.end.x+right.position.x)*0.5,left.position.y)).x)
	var xs: Array[int] = [_crop.position.x,split_x,_crop.end.x]
	var ys: Array[int] = [_crop.position.y]
	for row in range(4):
		var above: Rect2 = _view._annunciator_cell(row)
		var below: Rect2 = _view._annunciator_cell(row+1)
		ys.append(roundi((t * Vector2(above.position.x,(above.end.y+below.position.y)*0.5)).y))
	ys.append(_crop.end.y)
	var area := 0
	for col in range(2):
		for row in range(5):
			var cell := Rect2i(xs[col],ys[row],xs[col+1]-xs[col],ys[row+1]-ys[row])
			if not cell.has_area() or not _crop.encloses(cell):
				return false
			area += cell.get_area()
			_cell_crops.append(cell)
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
	for state in range(3):
		var states := _pattern(state,false,state == 2)
		if not _apply_states(states):
			return false
		var prefix := await _capture_stage_matrix("prefix")
		if prefix == null or not Generator.outside_bank_matches(prefix,blank,crops):
			_error = "Cell capture spills outside matrix"
			return false
		for i in range(10):
			var key := _key(i,states[i])
			var crop := _cell_crops[i]
			var image := prefix.get_region(crop)
			var backing := blank.get_region(crop)
			if image.get_data() == backing.get_data():
				_error = "Empty cell prefix: "+key
				return false
			if _canonical.has(key):
				var prior: Dictionary = _canonical[key]
				if prior.crop != crop or prior.backing.get_data() != backing.get_data() or prior.image.get_data() != image.get_data():
					_error = "Context-dependent cell crop: "+context+" / "+key
					return false
			else:
				_canonical[key] = {"crop":crop,"backing":backing,"image":image}
		_report.captures.append({"palette":palette,"context":context,"states":states,"outside_exact":true,"cells":10})
	return _canonical.size() == 21

func _pack_cells(palette: String) -> bool:
	if _canonical.size() != 21:
		return false
	var keys := _canonical.keys()
	var sizes: Array[Vector2i] = []
	for key in keys:
		var image: Image = _canonical[key].image
		sizes.append(image.get_size())
	var packed := Generator.pack_sizes(sizes)
	if packed.is_empty():
		return false
	var extent: Vector2i = packed.size
	var atlas := Image.create_empty(extent.x,extent.y,false,Image.FORMAT_RGBA8)
	atlas.fill(Color.BLACK)
	_regions.clear()
	for i in range(keys.size()):
		var region: Rect2i = packed.regions[i]
		Generator.blit_padded(atlas,_canonical[keys[i]].image,region)
		_regions[keys[i]] = region
	_texture = ImageTexture.create_from_image(atlas)
	_report.profiles.append({"palette":palette,"states":keys.size(),"atlas_size":str(extent),"raw_rgba_bytes":extent.x*extent.y*4})
	return _texture != null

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
	_phase = Profile.replay_phase(_driver,_physical,_logical)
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
	_report["scope"] = "Transient 21-state central cell atlas, standard/LR actual and mixed synthetic states; static fixed and caps native."
	for palette in _timing.selected_palettes(P.IDS):
		_canonical.clear()
		_regions.clear()
		for context in ["standard","long_range"]:
			if not await _prepare_matrix(palette,context) or not _partition():
				_finish("Matrix geometry rejected: "+context+" / "+_error)
				return
			var actual := _actual_states()
			if not await _capture_cells(palette,context):
				_finish("Cell capture rejected: "+context+" / "+_error)
				return
			if not _pack_cells(palette):
				_finish("Incomplete cell atlas")
				return
			if not await _compare_cells(palette,context,actual,true):
				_finish(_error)
				return
			for mixed in [false,true]:
				for offset in range(3):
					for mode_on in [false,true]:
						if not await _compare_cells(palette,context,_pattern(offset,mixed,mode_on),false):
							_finish(_error)
							return
	_finish()
