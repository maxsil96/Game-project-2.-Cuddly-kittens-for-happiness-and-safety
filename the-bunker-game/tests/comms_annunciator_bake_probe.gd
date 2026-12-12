extends "res://tests/comms_static_bake_diagnostic.gd"
## Bound the benefit of central matrix construction replay before designing
## per-cell atlases or changing the mixed local equipment draw owners.
## Whole-matrix actual-state textures are transient screening only.
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
const Shell = preload("res://ui/instrumentation/shell_baked_profile.gd")
const Conditions = preload("res://simulation/communications/communications_conditions.gd")
var _owner: Control
var _skin: Control
var _foreground: Control
var _plans := []
var _crop := Rect2i()
var _texture: ImageTexture
var _stage_name := "blank"
var _painted := false
var _foreground_painted := false
var _phase := Vector2.ZERO

func _ready() -> void:
	if DisplayServer.get_name() == "headless" or Engine.is_embedded_in_editor() or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		push_error("COMMS annunciator probe requires standalone Compatibility")
		get_tree().quit(2)
		return
	_driver = RenderingServer.get_current_rendering_driver_name()
	var mode := "probe"
	_output = Report.directory().path_join("comms_annunciator_bake_%s_%s_%d" % [mode,Time.get_datetime_string_from_system(true).replace(":","-"),OS.get_process_id()])
	_report = Report.metadata()
	_report.merge({"protocol":"comms-annunciator-probe-v1","mode":mode,"verify_only":false,"complete":false,"profiles":[],"cases":[],"captures":[],"replay_filter":"nearest","replay_coordinates":"physical_draw_transform","sources":Profile.source_hashes()})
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


func _cleanup_matrix() -> void:
	if is_instance_valid(_owner):
		_owner.show()
		_owner.queue_redraw()
	for layer in [_skin,_foreground]:
		if is_instance_valid(layer):
			layer.hide()
			layer.queue_free()
	_owner = null
	_skin = null
	_foreground = null
	_texture = null
	_plans.clear()

func _finish(reason: String = "") -> void:
	_cleanup_matrix()
	super._finish(reason)
	var backdrop := get_child(get_child_count()-1)
	for child in backdrop.get_children():
		if child is Label:
			child.text = child.text.replace("COMMS STATIC BAKE","COMMS ANNUNCIATOR PROBE")

func _fixed() -> bool:
	var status: Dictionary = _view.static_bake_status()
	return _fixed_shell() and int(status.baked) == 10 and int(status.total) == 10 and bool(_view._cap_bank.grouped) and _view._cap_bank.is_visible_in_tree()

func _new_layer(label: String) -> Control:
	var layer := Control.new()
	layer.name = label
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.position = _owner.position
	layer.size = _owner.size
	layer.texture_filter = _owner.texture_filter
	layer.hide()
	_owner.get_parent().add_child(layer)
	return layer

func _prepare_matrix(palette: String,context: String) -> bool:
	_cleanup_matrix()
	if not await _prepare(palette,context):
		return false
	var profile := Profile.load_profile(_driver,_physical,_logical,palette)
	if profile == null:
		_error = "Verified static profile unavailable"
		return false
	_view.set_static_bake_profile(profile,Profile.GROUPS)
	if await _capture() == null or not _fixed():
		_error = "Fixed static/shell/native cap coverage rejected"
		return false
	_owner = _view._annunciator_canvas
	if not is_instance_valid(_owner) or not Draw.compact_geometry_supported(_owner):
		_error = "Annunciator owner unavailable"
		return false
	var bounds := Rect2()
	# Match the existing authored matrix plan. Compare the relocated full
	# native painter against the actual owner before trusting the prefix.
	for i in range(10):
		var rect: Rect2 = _view._annunciator_cell(i)
		bounds = rect if i == 0 else bounds.merge(rect)
		var mode_lamp: bool = i == _view.SAT_LR_ANNUNCIATOR
		var defined: bool = i < Conditions.CATEGORIES.size() or mode_lamp
		var state: int = _view._annunciator_key[i] if defined and i < _view._annunciator_key.size() else Conditions.State.INACTIVE
		var caption: String = "SAT-LR" if mode_lamp else (_view.ANNUNCIATOR_CAPTIONS[i] if defined else "RSVD %02d" % (i+1))
		var role := "" if state == Conditions.State.INACTIVE else ("accent" if mode_lamp else "alert_caution")
		var plan := Draw.compact_annunciator_plan(rect,caption,palette,role,9,state == Conditions.State.STALE,not defined)
		if mode_lamp:
			plan.inks.on = false
		if not defined:
			plan.inks.ink = (plan.inks.ink as Color).lerp(P.color(palette,"background"),0.20)
			plan.source[1][2] = P.color(palette,"border").lerp(P.color(palette,"background"),0.55)
		_plans.append(plan)
	var transform := Shell.project(_owner)
	var padded := bounds.grow(1.0)
	_crop = Shell.crop_for(transform*Transform2D(0.0,padded.position),padded.size)
	if not _crop.has_area() or not Rect2i(Vector2i.ZERO,_physical).encloses(_crop):
		_error = "Matrix projected crop rejected"
		return false
	_skin = _new_layer("ProbeMatrixSkin")
	_foreground = _new_layer("ProbeMatrixForeground")
	_skin.draw.connect(_paint_skin)
	_foreground.draw.connect(_paint_foreground)
	var parent := _owner.get_parent()
	parent.move_child(_skin,_owner.get_index()+1)
	parent.move_child(_foreground,_skin.get_index()+1)
	return true

func _paint_skin() -> void:
	if _stage_name == "native":
		Draw.draw_compact_annunciator_bank(_skin,_plans,true)
	elif _stage_name == "prefix":
		var phases := Draw.compact_annunciator_phases(_plans) if Draw.compact_matrix_supported(_skin) else []
		if phases.is_empty():
			for plan in _plans:
				Draw.draw_ordered_skin(_skin,plan.source)
		else:
			for phase in phases:
				Draw.draw_ordered_skin(_skin,phase,true)
	elif _stage_name == "replay" and _texture != null:
		var transform := Shell.project(_skin)
		var reference := Shell.project(_owner)
		if not Shell.near(transform.origin,reference.origin) or not Shell.near(transform.x,reference.x) or not Shell.near(transform.y,reference.y):
			return
		_skin.draw_set_transform_matrix(transform.affine_inverse())
		var destination := Rect2(_crop)
		destination.position += _phase
		_skin.draw_texture_rect(_texture,destination,false)
		_skin.draw_set_transform_matrix(Transform2D.IDENTITY)
		_painted = true

func _paint_foreground() -> void:
	if _stage_name != "replay":
		return
	for plan in _plans:
		Draw._draw_annunciator_caption(_foreground,plan)
	_foreground_painted = true

func _capture_stage_matrix(stage: String,frames: int = 4) -> Image:
	_stage_name = stage
	_painted = false
	_foreground_painted = false
	_owner.visible = stage == "actual"
	_skin.visible = stage != "actual"
	_foreground.visible = stage == "replay"
	_skin.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if stage == "replay" else _owner.texture_filter
	_foreground.texture_filter = _owner.texture_filter
	_skin.queue_redraw()
	_foreground.queue_redraw()
	var image := await _capture(frames)
	return image if _fixed() else null

func _counts() -> Dictionary:
	var viewport := get_viewport()
	return {"draws":viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
		"primitives":viewport.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS,Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)}

func _screen_matrix(palette: String,context: String) -> bool:
	if not await _prepare_matrix(palette,context):
		return false
	var crops: Array[Rect2i] = [_crop]
	var actual := await _capture_stage_matrix("actual")
	var native_counts := _counts()
	var clone := await _capture_stage_matrix("native")
	var clone_delta := _timing.compare_crop(actual,clone,_crop)
	var clone_exact := actual != null and clone != null and Generator.outside_bank_matches(clone,actual,crops)
	if clone_delta > 1 or not clone_exact:
		_report.cases.append({"palette":palette,"context":context,"clone_delta":clone_delta,"clone_outside_exact":clone_exact,"passed":false})
		_error = "Native matrix clone mismatch"
		return false
	var blank := await _capture_stage_matrix("blank")
	var prefix := await _capture_stage_matrix("prefix")
	if blank == null or prefix == null or not Generator.outside_bank_matches(prefix,blank,crops):
		_error = "Matrix prefix capture spilled outside crop"
		return false
	var raster := prefix.get_region(_crop)
	if raster.get_data() == blank.get_region(_crop).get_data():
		_error = "Empty matrix prefix"
		return false
	_texture = ImageTexture.create_from_image(raster)
	_phase = Profile.replay_phase(_driver,_physical,_logical)
	var first := await _capture_stage_matrix("replay",1)
	var first_coverage := _painted and _foreground_painted
	var settled := await _capture(_timing.comparison_frames)
	var candidate_counts := _counts()
	var first_delta := _timing.compare_crop(actual,first,_crop)
	var settled_delta := _timing.compare_crop(actual,settled,_crop)
	var outside := actual != null and first != null and settled != null and Generator.outside_bank_matches(first,actual,crops) and Generator.outside_bank_matches(settled,actual,crops)
	var passed := outside and first_delta <= 1 and settled_delta <= 1 and first_coverage and _painted and _foreground_painted and _fixed()
	_report.cases.append({"palette":palette,"context":context,"actual_key":_view._annunciator_key.duplicate(),"crop":str(_crop),"phase":str(_phase),"native_disjoint":Draw.compact_bank_disjoint(_plans),"native_phases":not Draw.compact_annunciator_phases(_plans).is_empty(),"clone_delta":clone_delta,"clone_outside_exact":clone_exact,"first_max_delta":first_delta,"settled_max_delta":settled_delta,"outside_exact":outside,"first_coverage":first_coverage,"settled_coverage":_painted and _foreground_painted,"native_canvas":native_counts,"candidate_canvas":candidate_counts,"passed":passed})
	if not passed:
		actual.get_region(_crop).save_png(_output.path_join(context+"_native.png"))
		raster.save_png(_output.path_join(context+"_prefix.png"))
		if first != null:
			first.get_region(_crop).save_png(_output.path_join(context+"_first.png"))
		if settled != null:
			settled.get_region(_crop).save_png(_output.path_join(context+"_settled.png"))
		_error = "Matrix replay fidelity rejected"
	_write_report()
	return passed

func _run() -> void:
	_report["scope"] = "Central matrix actual-state whole-prefix upper-bound screen, not a production finite-state profile or performance test. Static fixed, compact native."
	for palette in _timing.selected_palettes(P.IDS):
		for context in ["standard","long_range"]:
			if not await _screen_matrix(palette,context):
				_finish(_error if not _error.is_empty() else "Matrix screen failed")
				return
	_finish()
