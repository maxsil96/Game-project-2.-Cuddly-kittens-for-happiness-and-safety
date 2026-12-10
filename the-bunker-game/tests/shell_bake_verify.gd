extends Control
## Developer-only actual application framebuffer comparison after PNG import.
const AppScene = preload("res://main.tscn")
const Shell = preload("res://ui/mfd_shell.gd")
const Profile = preload("res://ui/instrumentation/shell_baked_profile.gd")
const Generator = preload("res://tests/shell_bake_generate.gd")
const Probe = preload("res://tests/shell_bake_probe.gd")
const P = preload("res://ui/palettes.gd")
const Report = preload("res://simulation/debug/profile_report.gd")
var _app
var _shell: Shell
var _output := ""
var _report := {}
var _driver := ""
var _completed := false

func _ready() -> void:
	if DisplayServer.get_name() == "headless" or Engine.is_embedded_in_editor() or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		push_error("Verify requires a real standalone Compatibility display, not embedded")
		get_tree().quit(2)
		return
	_driver = RenderingServer.get_current_rendering_driver_name()
	_output = Report.directory().path_join("shell_bake_verify_%s_%d" % [Time.get_datetime_string_from_system(true).replace(":","-"),OS.get_process_id()])
	_report = Report.metadata()
	_report.merge({"protocol":"shell-bake-verify-v1","driver":_driver,"gpu":RenderingServer.get_video_adapter_name(),
		"imports":[],"cases":[],"complete":false})
	if DirAccess.make_dir_recursive_absolute(_output) != OK:
		_fail("Cannot create report directory")
		return
	if not _check_imports():
		_fail("Imported atlas missing or differs from source PNG; inspect manifest")
		return
	_app = AppScene.instantiate()
	add_child(_app)
	_app.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_app.set_process_input(false)
	_app.station_session.set_config_paused(true)
	_app.station_session.set_physics_process(false)
	_shell = _app.shell
	_shell.set_baked_pilot_enabled(false)
	for button in _shell.buttons:
		button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Allow the normal app startup resolution/preferences to settle.
	await get_tree().create_timer(1.0).timeout
	_shell._fps_timer.stop()
	_report["physical"] = str(get_window().size)
	_report["logical"] = str(get_viewport_rect().size)
	_report["root_final"] = str(get_viewport().get_final_transform())
	_report["fixture"] = "actual main application; station frozen; native controls retained; synthetic appearance states"
	if get_window().size not in Generator.TARGETS:
		_fail("Use a supported actual window resolution before verifying")
		return
	await _run()

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_tree().quit(0 if _completed else 2)

func _write_report() -> void:
	var file := FileAccess.open(_output.path_join("manifest.json"),FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(_report,"\t"))
		file.close()

func _message(message: String) -> void:
	var background := ColorRect.new()
	background.color = Color("#15110b")
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var label := Label.new()
	label.text = message + "\n" + _output + "\nESC TO EXIT"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color",Color("#ffe0a3"))
	background.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _fail(reason: String) -> void:
	_report["error"] = reason
	_write_report()
	_message("SHELL BAKE VERIFY FAILED\n"+reason)
	push_error(reason)

func _check_imports() -> bool:
	var passed := true
	for physical in Generator.TARGETS:
		for palette in P.IDS:
			var path := Profile.profile_path(_driver,physical,palette)
			var resource := Profile.load_profile(_driver,physical,palette)
			var entry := {"profile":path,"exact":false}
			_report.imports.append(entry)
			if resource == null:
				entry["reason"] = "missing or invalid profile"
				passed = false
				continue
			var atlas := resource.get_meta("atlas") as Texture2D
			var imported := atlas.get_image()
			var png := Image.load_from_file(path.get_basename()+".png")
			if imported == null or png == null or imported.is_empty() or png.is_empty():
				entry["reason"] = "missing image bytes"
				passed = false
				continue
			imported.convert(Image.FORMAT_RGBA8)
			png.convert(Image.FORMAT_RGBA8)
			entry["exact"] = imported.get_size() == png.get_size() and imported.get_data() == png.get_data()
			entry["bytes"] = imported.get_data_size()
			passed = passed and bool(entry.exact)
	return passed

func _state(state: String) -> void:
	for slot in range(_shell.buttons.size()):
		var button = _shell.buttons[slot]
		button.configure("" if state == "disabled" else ("MAIN" if slot < 7 else "BACK"),"F15" if slot < 7 else "F22","")
		button.subsystem_active = state in ["selected","selected_pressed"]
		button.flashing = state in ["pressed","selected_pressed"]
		button.queue_redraw()

func _capture(baked: bool) -> Image:
	_shell.set_baked_pilot_enabled(baked)
	for i in range(4):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image != null and not image.is_empty():
		image.convert(Image.FORMAT_RGBA8)
	return image

func _statuses() -> Array[String]:
	var statuses: Array[String] = []
	for button in _shell.buttons:
		statuses.append(button.baked_skin_status())
	return statuses

func _run() -> void:
	var exact := 0
	var max_delta := 0
	var coverage_ok := true
	var comparisons_ok := true
	var dims := get_window().size
	var target_rect := Rect2i(Vector2i.ZERO,dims)
	var root_projection := get_viewport().get_final_transform()
	var footer_y := floori((root_projection * _shell.fascia.get_global_rect().position).y)
	var rail_x := floori((root_projection * (_shell.content.get_global_rect().end + Vector2(7,0))).x)
	var footer := Rect2i(0,footer_y,dims.x,dims.y-footer_y)
	var rail := Rect2i(rail_x,0,dims.x-rail_x,footer_y)
	if not target_rect.encloses(footer) or not target_rect.encloses(rail):
		_fail("Invalid actual shell bounds")
		return
	for palette in P.IDS:
		_shell.apply_palette(palette)
		for state in Profile.STATES:
			_state(state)
			var native := await _capture(false)
			var native_status := _statuses()
			var baked := await _capture(true)
			var baked_status := _statuses()
			if native == null or baked == null or native.get_size() != dims or baked.get_size() != dims:
				_report["native_capture_size"] = str(native.get_size()) if native != null else "missing"
				_report["baked_capture_size"] = str(baked.get_size()) if baked != null else "missing"
				_fail("Root framebuffer readback is not actual physical size")
				return
			var row := {"palette":palette,"state":state,"native_status":native_status,"baked_status":baked_status,
				"footer":Probe.compare_pixels(native.get_region(footer),baked.get_region(footer)),
				"rail":Probe.compare_pixels(native.get_region(rail),baked.get_region(rail)),"slots":[]}
			_report.cases.append(row)
			coverage_ok = coverage_ok and native_status.count("procedural") == 10 and baked_status.count("baked") == 10
			for slot in range(_shell.buttons.size()):
				var button: Control = _shell.buttons[slot]
				var crop := Profile.crop_for(Profile.project(button),button.size)
				if not target_rect.encloses(crop):
					_fail("Actual key outside framebuffer")
					return
				var diff := Probe.compare_pixels(native.get_region(crop),baked.get_region(crop))
				if not diff.valid:
					_fail("Invalid slot comparison")
					return
				exact += int(diff.exact)
				max_delta = maxi(max_delta,diff.max_channel_delta)
				row.slots.append({"slot":slot,"crop":str(crop),"comparison":diff})
			for region in [row.footer,row.rail]:
				comparisons_ok = comparisons_ok and region.valid and region.max_channel_delta <= 1
			_write_report()
	_shell.set_baked_pilot_enabled(false)
	_report["complete"] = _report.cases.size() == P.IDS.size()*Profile.STATES.size()
	_report["coverage_ok"] = coverage_ok
	_report["full_shell_within_one"] = comparisons_ok
	_report["exact_slot_comparisons"] = exact
	_report["max_slot_channel_delta"] = max_delta
	_report["pass"] = coverage_ok and comparisons_ok and max_delta <= 1
	_completed = _report.complete
	_write_report()
	_message("SHELL BAKE VERIFY COMPLETE\nCoverage: %s | max slot delta: %d | shell within one: %s" % [str(coverage_ok),max_delta,str(comparisons_ok)])
