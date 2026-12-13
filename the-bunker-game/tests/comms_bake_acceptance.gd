extends Control
## Ordinary default policy and visible resource lifecycle on the verified
## native laptop target. No saved game or synthetic state injection.
const AppScene = preload("res://main.tscn")
const Report = preload("res://simulation/debug/profile_report.gd")
const Static = preload("res://ui/instrumentation/comms_static_profile.gd")
const Matrix = preload("res://ui/instrumentation/comms_annunciator_profile.gd")
const Palettes = preload("res://ui/palettes.gd")
var _app
var _directory := ""
var _report := {}
var _profiles := {}
var _atlases := {}
var _finished := false
var _passed := false

func _ready() -> void:
	_directory = Report.directory().path_join("comms_bake_acceptance_%s_%d" % [Time.get_datetime_string_from_system(true).replace(":","-"),OS.get_process_id()])
	_report = Report.metadata()
	_report.merge({"protocol":"comms-bake-acceptance-v1","exported":OS.has_feature("template"),"cases":[],"errors":[],"pass":false,"complete":false,"resource_note":"Weak refs are resource objects, not measured VRAM."})
	if DirAccess.make_dir_recursive_absolute(_directory) != OK:
		get_tree().quit(2)
		return
	if DisplayServer.get_name() == "headless" or Engine.is_embedded_in_editor() or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		_finish("Requires standalone Compatibility")
		return
	_report["sources"] = {"static":Static.source_hashes(),"matrix":Matrix.source_hashes()}
	_app = AppScene.instantiate()
	add_child(_app)
	_app.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_app.station_session.set_physics_process(false)
	_app.preferences.show_fps = false
	_app.shell.set_fps_overlay_enabled(false)
	await get_tree().create_timer(1.0,true,false,true).timeout
	_report["physical"] = str(get_window().size)
	_report["logical"] = str(get_viewport_rect().size)
	_report["driver"] = RenderingServer.get_current_rendering_driver_name()
	if get_window().size != Vector2i(1366,768) or RenderingServer.get_current_rendering_driver_name() != "opengl3_angle" or not _app._baked_rendering_requested or not _app._comms_baking_pilot:
		_finish("Select verified laptop ANGLE native target and ordinary baking policy")
		return
	var original_palette: String = _app.preferences.palette
	_open("communications")
	if not await _observe("default",20,12,2):
		_finish("Default COMMS coverage failed")
		return
	var state_before: Dictionary = _app.station_session.state.export_state()
	_press_p()
	if not await _observe("P_native",0,0,0) or _app.station_session.state.export_state() != state_before:
		_finish("P native or state preservation failed")
		return
	_press_p()
	if not await _observe("P_baked",20,12,2):
		_finish("P baked failed")
		return
	var controller = _app._comms_bake
	var attempts: int = controller.acquisition.attempts
	var view: Control = _app._communications
	view.select_device("SAT-01")
	var outcome: Dictionary = _app.station_session.satellite_command("mode","SAT-01","LONG RANGE")
	_app._refresh_overview()
	if not bool(outcome.get("accepted",false)) or not await _observe("long_range",20,12,2) or not bool(view._coupled()) or int(controller.acquisition.attempts) != attempts or int(controller._replay.coverage().states[5]) != 2:
		_finish("Long-range mode/state or unnecessary acquisition")
		return
	outcome = _app.station_session.satellite_command("mode","SAT-01","STANDARD")
	_app._refresh_overview()
	if not bool(outcome.get("accepted",false)) or not await _observe("standard",20,12,2) or bool(view._coupled()) or int(controller.acquisition.attempts) != attempts or int(controller._replay.coverage().states[5]) != 0:
		_finish("Standard mode/state or unnecessary acquisition")
		return
	var original_position: Vector2 = view._canvas.position
	# Two independent cycles with physics stopped, unchanged readings
	# and no renderer toggles: recovery must be projection-event driven.
	for i in range(2):
		var before_refresh: int = controller._replay.refreshes
		view._canvas.position = original_position + Vector2(7 if i == 0 else -9,0)
		if not await _observe("unsupported_projection_%d" % (i+1),0,12,2) or int(controller._replay.refreshes) <= before_refresh or int(controller.acquisition.attempts) != attempts:
			_finish("Geometry fallback failed: cycle "+str(i+1))
			return
		before_refresh = controller._replay.refreshes
		view._canvas.position = original_position
		if not await _observe("projection_recovery_%d" % (i+1),20,12,2) or int(controller._replay.refreshes) <= before_refresh or int(controller.acquisition.attempts) != attempts:
			_finish("Geometry recovery failed: cycle "+str(i+1))
			return
	_open("satellite")
	if not await _observe("leave_for_sat",0,12,0):
		_finish("COMMS resources retained after SAT navigation")
		return
	_report["sat_after_comms"] = _app._satellite.sat_bake_status()
	if int(_report.sat_after_comms.baked) != int(_report.sat_after_comms.total) or int(_report.sat_after_comms.total) == 0:
		_finish("Existing SAT production baking not active")
		return
	_open("communications")
	if not await _observe("return_comms",20,12,2):
		_finish("Return to COMMS failed")
		return
	for palette in Palettes.IDS:
		_app.preferences.palette = palette
		_open("communications")
		if not await _observe("palette_"+palette,20,12,2):
			_finish("Palette activation failed: "+palette)
			return
	_app.preferences.palette = original_palette
	_open("home")
	if not await _observe("leave_home",0,12,0):
		_finish("COMMS resources retained after leaving")
		return
	_finish()

func _open(page: String) -> void:
	_app._communications_selection = "SAT-01"
	_app.page = page
	_app._render()

func _press_p() -> void:
	if OS.has_feature("template"):
		_app._set_debug_baked_rendering(not _app._baked_rendering_requested)
		return
	var event := InputEventKey.new()
	event.keycode = KEY_P
	event.physical_keycode = KEY_P
	event.pressed = true
	get_viewport().push_input(event,true)
	event.pressed = false
	get_viewport().push_input(event,true)

func _settle() -> void:
	for i in range(8):
		await get_tree().process_frame
		await RenderingServer.frame_post_draw

func _track(profile: Resource) -> void:
	if profile == null:
		return
	_profiles[profile.get_instance_id()] = weakref(profile)
	var atlas := profile.get_meta("atlas",null) as Texture2D
	if atlas != null:
		_atlases[atlas.get_instance_id()] = weakref(atlas)

func _live_count(refs: Dictionary) -> int:
	var count := 0
	for ref in refs.values():
		if ref.get_ref() != null:
			count += 1
	return count

func _observe(name: String,baked: int,shell: int,resources: int) -> bool:
	await _settle()
	var coverage := {"baked":0,"total":0}
	if is_instance_valid(_app._comms_bake):
		var controller = _app._comms_bake
		_track(controller._static)
		_track(controller._matrix)
		coverage = controller.coverage()
	var actual := [_live_count(_profiles),_live_count(_atlases)]
	var shell_status: Dictionary = _app._baked_rendering_status()
	var native_caps := true
	if _app.page == "communications":
		var view: Control = _app._communications
		native_caps = bool(view._cap_bank.grouped) and view._cap_bank.is_visible_in_tree()
		if baked == 0:
			native_caps = native_caps and view._annunciator_canvas.is_visible_in_tree()
	var passed: bool = int(coverage.baked) == baked and int(shell_status.baked) == shell and actual == [resources,resources] and native_caps
	_report.cases.append({"name":name,"pass":passed,"page":_app.page,"coverage":coverage,"shell":shell_status,"native_caps":native_caps,"resources":actual,"expected_resources":[resources,resources]})
	_write()
	return passed

func _write() -> void:
	var file := FileAccess.open(_directory.path_join("manifest.json"),FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(_report,"\t"))
		file.close()

func _finish(reason: String = "") -> void:
	if not reason.is_empty():
		_report.errors.append(reason)
	_passed = reason.is_empty()
	_report["pass"] = _passed
	_report["complete"] = _passed
	_write()
	if is_instance_valid(_app):
		_app.hide()
		_app.set_process_input(false)
		_app.station_session.set_config_paused(true)
	_finished = true
	var background := ColorRect.new()
	background.color = Color("#15110b")
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var label := Label.new()
	label.text = "COMMS BAKE ACCEPTANCE %s\n%s\n%s\nESC TO EXIT" % ["PASSED" if _passed else "FAILED",_directory,"; ".join(_report.errors)]
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	background.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	print(label.text)
	if OS.get_cmdline_user_args().has("--bake-auto-exit"):
		get_tree().quit(0 if _passed else 2)

func _input(event: InputEvent) -> void:
	if _finished and event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE):
		get_tree().quit(0 if _passed else 2)
