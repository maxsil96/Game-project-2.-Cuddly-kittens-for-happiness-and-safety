extends Control
## Production SAT policy/ownership gate on the actual native laptop target.
## Source uses viewport input; templates use native command signal order.
## No user saves, appearance overrides or runtime captures.
const AppScene = preload("res://main.tscn")
const Page = preload("res://ui/satellite_page.gd")
const Compact = preload("res://ui/instrumentation/sat_compact_profile.gd")
const Static = preload("res://ui/instrumentation/sat_static_profile.gd")
const Detail = preload("res://ui/instrumentation/sat_detail_profile.gd")
const Identity = preload("res://ui/instrumentation/data_bake_identity.gd")
const Palettes = preload("res://ui/palettes.gd")
const Report = preload("res://simulation/debug/profile_report.gd")
var _app
var _native := Vector2i.ZERO
var _directory := ""
var _report := {}
var _profiles := {}
var _atlases := {}
var _finished := false
var _passed := false

func _ready() -> void:
	_directory = Report.directory().path_join("sat_bake_acceptance_%s_%d" % [Time.get_datetime_string_from_system(true).replace(":","-"),OS.get_process_id()])
	_report = Report.metadata()
	_report["run_id"] = OS.get_environment("MERIDIAN_BAKE_RUN_ID")
	_report.merge({"protocol":"sat-bake-acceptance-v1","exported":OS.has_feature("template"),"input_route":"native command signals / application switch" if OS.has_feature("template") else "viewport pointer / key events","cases":[],"errors":[],"pass":false,"complete":false,"identity_origin":"packed manifest" if OS.has_feature("template") else "source files","resource_note":"Weak references are Resource objects, not measured VRAM."})
	if DirAccess.make_dir_recursive_absolute(_directory) != OK:
		get_tree().quit(2)
		return
	if DisplayServer.get_name() == "headless" or Engine.is_embedded_in_editor() or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		_finish("Requires standalone Compatibility")
		return
	_report["packed_identity_present"] = FileAccess.file_exists(Identity.PACKED_PATH)
	_report["source_identities"] = {"compact":Compact.source_hashes(),"static":Static.source_hashes(),"detail":Detail.source_hashes()}
	for hashes in _report.source_identities.values():
		if hashes.is_empty():
			_finish("Missing source or export identity")
			return
	_app = AppScene.instantiate()
	add_child(_app)
	_app.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_app.station_session.set_physics_process(false)
	_app.preferences.show_fps = false
	_app.shell.set_fps_overlay_enabled(false)
	await get_tree().create_timer(1.0,true,false,true).timeout
	_native = get_window().size
	var driver := RenderingServer.get_current_rendering_driver_name()
	var original_palette: String = _app.preferences.palette
	_report["physical"] = str(_native)
	_report["logical"] = str(get_viewport_rect().size)
	_report["driver"] = driver
	if _native != Vector2i(1366,768) or driver != "opengl3_angle" or _native != DisplayServer.screen_get_size(get_window().current_screen):
		_finish("Select verified laptop ANGLE native fullscreen; other SAT targets deferred")
		return
	if not _app._baked_rendering_requested or not _app._sat_baking_pilot:
		_finish("Expected ordinary default policy")
		return
	# Fixture enters SAT once through the real application render path.
	_open_sat("SAT-01")
	if not await _observe("default_STD","SAT-01",31,31,12):
		_finish("Default STD coverage failed")
		return
	var view := _view()
	var state_before: Dictionary = _app.station_session.state.export_state()
	_press_p()
	if not await _observe("P_native","SAT-01",0,31,0) or _app.station_session.state.export_state() != state_before:
		_finish("P native or state preservation failed")
		return
	_press_p()
	if not await _observe("P_baked","SAT-01",31,31,12):
		_finish("P baked failed")
		return
	var attempts: int = view._sat_bake_controller.acquisition.attempts
	_click(view._smart_rows[0])
	if not await _observe("target_preview","SAT-01",31,31,12) or not view._target_preview or view._sat_bake_controller.acquisition.attempts != attempts:
		_finish("Target preview or unnecessary acquisition")
		return
	_click(view._smart_cancel)
	if not await _observe("target_cancel","SAT-01",31,31,12) or view._target_preview or view._sat_bake_controller.acquisition.attempts != attempts:
		_finish("Target cancel failed")
		return
	# Hold the actual mode cap across a renderer switch, then release.
	_pointer(view._mode_button,true)
	_press_p()
	await _settle()
	_pointer(view._mode_button,false)
	if not await _observe("held_mode_across_P","SAT-01",0,35,0) or not view._long_range:
		_finish("Held native mode command lost")
		return
	_press_p()
	if not await _observe("LR_reenable","SAT-01",35,35,12):
		_finish("LR activation failed")
		return
	attempts = view._sat_bake_controller.acquisition.attempts
	_click(view._mode_button)
	if not await _observe("LR_to_STD","SAT-01",31,31,12) or view._long_range or view._sat_bake_controller.acquisition.attempts != attempts:
		_finish("Mode role rebinding or acquisition failed")
		return
	_click(view._nav_buttons["SAT-02"])
	if not await _observe("dish_navigation","SAT-02",31,31,12):
		_finish("Native dish navigation failed")
		return
	view = _view()
	attempts = view._sat_bake_controller.acquisition.attempts
	_click(view._rack_box)
	if not await _observe("rack_preview","SAT-02",20,20,12) or not view._rack_preview or view._sat_bake_controller.acquisition.attempts != attempts:
		_finish("Rack preview coverage or acquisition failed")
		return
	_click(view._cancel)
	if not await _observe("rack_cancel","SAT-02",31,31,12) or view._rack_preview or view._sat_bake_controller.acquisition.attempts != attempts:
		_finish("Rack cancellation failed")
		return
	_click(view._mode_button)
	if not await _observe("STD_to_LR","SAT-02",35,35,12) or not view._long_range or view._sat_bake_controller.acquisition.attempts != attempts:
		_finish("Live STD to LR rebind failed")
		return
	_click(view._role_button)
	if not await _observe("role_swap","SAT-02",35,35,12) or view._sat_bake_controller.acquisition.attempts != attempts:
		_finish("Role swap coverage failed")
		return
	_click(view._mode_button)
	if not await _observe("return_STD","SAT-02",31,31,12):
		_finish("Return STD failed")
		return
	for palette in Palettes.IDS:
		_app.preferences.palette = palette
		_app._render()
		if not await _observe("palette_"+palette,"SAT-02",31,31,12):
			_finish("Palette failed: "+palette)
			return
	_app.preferences.palette = original_palette
	_app._render()
	if not await _observe("palette_restore","SAT-02",31,31,12):
		_finish("Palette restore failed")
		return
	get_window().mode = Window.MODE_WINDOWED
	await get_tree().process_frame
	get_window().size = Vector2i(900,540)
	if not await _observe("unsupported_resize","SAT-02",0,31,0,32) or get_window().size == _native:
		_finish("Unsupported size fallback failed")
		return
	_app._apply_resolution()
	if not await _observe("native_recovery","SAT-02",31,31,12,32) or get_window().size != _native:
		_finish("Native size recovery failed")
		return
	_click(_app.shell.buttons[6])
	await _settle()
	if _app.page != "settings" or _live_counts() != [0,0]:
		_finish("Navigation retained SAT resources")
		return
	_app._open_debug_view()
	await _settle()
	var menu = _app.shell.content.get_child(0)
	_click(menu._baked_toggle)
	await _settle()
	if _app._baked_rendering_requested:
		_finish("CONFIG DEBUG procedural switch failed")
		return
	_open_sat("SAT-01")
	if not await _observe("menu_policy_native","SAT-01",0,31,0):
		_finish("CONFIG policy not retained")
		return
	_press_p()
	if not await _observe("menu_policy_reenable","SAT-01",31,31,12):
		_finish("P reenable after CONFIG failed")
		return
	_click(_app.shell.buttons[0])
	if not await _observe("leave_SAT","",0,0,12):
		_finish("Leaving SAT retained resources")
		return
	_open_sat("SAT-01")
	if not await _observe("return_SAT","SAT-01",31,31,12):
		_finish("Return SAT failed")
		return
	_app.queue_free()
	await _settle()
	_report["after_app_free"] = _live_counts()
	if _report.after_app_free != [0,0]:
		_finish("Profiles or atlases remain after application destruction")
		return
	_finish()

func _open_sat(id: String) -> void:
	_app._communications_selection = id
	_app.page = "satellite"
	_app._render()

func _view() -> Page:
	return _app._satellite as Page if is_instance_valid(_app) else null

func _pointer(button: Button, pressed: bool) -> void:
	if not is_instance_valid(button) or button.disabled or not button.is_visible_in_tree():
		return
	if OS.has_feature("template"):
		if pressed:
			button.button_down.emit()
		else:
			button.button_up.emit()
			button.pressed.emit()
		return
	var pos := button.get_global_rect().get_center()
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = pos
	event.global_position = pos
	get_viewport().push_input(event,true)

func _click(button: Button) -> void:
	_pointer(button,true)
	_pointer(button,false)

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

func _settle(frames: int = 8) -> void:
	for i in range(frames):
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

func _live_counts() -> Array:
	return [_live_count(_profiles),_live_count(_atlases)]

func _observe(name: String, dish: String, baked: int, total: int, shell: int, frames: int = 8) -> bool:
	await _settle(frames)
	var view := _view()
	var coverage: Dictionary = view.sat_bake_status() if view != null else {"baked":0,"total":0}
	var acquisition := {}
	if view != null and is_instance_valid(view._sat_bake_controller):
		var controller = view._sat_bake_controller
		for profile in [controller._compact,controller._static,controller._detail]:
			_track(profile)
		acquisition = controller.acquisition.duplicate(true)
	var alive := _live_counts()
	var expected_alive := [3,3] if baked > 0 else [0,0]
	var shell_status: Dictionary = _app._baked_rendering_status()
	var passed: bool = (view == null if dish.is_empty() else view != null and view.terminal_id == dish) and coverage.baked == baked and coverage.total == total and shell_status.baked == shell and alive == expected_alive
	_report.cases.append({"name":name,"pass":passed,"page":_app.page,"dish":view.terminal_id if view != null else "","coverage":coverage,"shell":shell_status,"acquisition":acquisition,"live_resources":alive,"expected_resources":expected_alive,"window":str(get_window().size)})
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
	_report["complete"] = _passed
	_report["pass"] = _passed
	_write()
	if not OS.get_environment("MERIDIAN_BAKE_RUN_ID").is_empty():
		print("BAKE_MANIFEST: ",_directory.path_join("manifest.json"))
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
	label.text = "SAT BAKE ACCEPTANCE %s\n%s\n%s\nESC TO EXIT" % ["PASSED" if _passed else "FAILED",_directory,"; ".join(_report.errors)]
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
