extends SceneTree
const Keys = preload("res://ui/mfd_keys.gd")
const Preferences = preload("res://ui/preferences.gd")
const Palettes = preload("res://ui/palettes.gd")
const Scene = preload("res://main.tscn")
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _run() -> void:
	var native = [KEY_F15, KEY_F16, KEY_F17, KEY_F18, KEY_F19, KEY_F20, KEY_F21, KEY_F24, KEY_F23, KEY_F22]
	var regular = [KEY_F1, KEY_F2, KEY_F3, KEY_F4, KEY_F5, KEY_F6, KEY_F7, KEY_F8, KEY_F9, KEY_F10]
	for slot in range(10):
		check(Keys.slot_for(native[slot], false) == slot, "Native mapping")
		check(Keys.slot_for(native[slot], true) == slot, "Native mapping in compatibility mode")
		check(Keys.slot_for(regular[slot], true) == slot, "Regular mapping")
		check(Keys.slot_for(regular[slot], false) == -1, "Regular alias disabled")
	check(Keys.slot_for(KEY_A, true) == -1, "Unrelated key")
	var path := "user://interface_test_%d.cfg" % OS.get_process_id()
	var prefs = Preferences.new(path)
	check(prefs.resolution() == Vector2i(1024,600), "Default size")
	for i in range(3):
		prefs.cycle_resolution()
	check(prefs.resolution_index == 0, "Resolution cycles")
	for i in range(4):
		prefs.cycle_palette()
	check(prefs.palette == "amber", "Palette cycles")
	prefs.palette = "avionics_white"
	prefs.resolution_index = 2
	prefs.keyboard_compatibility = false
	check(prefs.save_settings() == OK, "Save settings")
	var loaded = Preferences.new(path)
	check(loaded.load_settings() == OK, "Load settings")
	check(loaded.palette == prefs.palette and loaded.resolution_index == 2 and not loaded.keyboard_compatibility, "Round trip")
	var broken := ConfigFile.new()
	broken.set_value("interface", "palette", "unknown")
	broken.set_value("interface", "resolution_index", 99)
	broken.set_value("interface", "keyboard_compatibility", "invalid")
	check(broken.save(path) == OK, "Write malformed values")
	check(loaded.load_settings() == OK, "Load malformed values")
	check(loaded.palette == "amber" and loaded.resolution_index == 0 and loaded.keyboard_compatibility, "Invalid values fallback")
	for id in Palettes.IDS:
		check(Palettes.make_theme(id) != null, "Palette theme")
	var app = Scene.instantiate()
	root.add_child(app)
	await process_frame
	app.preferences.path = path
	app.preferences.palette = "amber"
	app.preferences.resolution_index = 0
	app.preferences.keyboard_compatibility = true
	app._render()
	check(app.shell.buttons.size() == 10, "Ten softkeys")
	app.station_session.set_physics_process(false)
	check(is_instance_valid(app._overview), "Station overview present")
	check(app._overview._readings[1].text == "FAULT DETECTED", "Communications fault visible")
	check(app._overview._readings[0].text == "NOMINAL", "Power status visible")
	var previous_clock: String = app._overview._clock.text
	app.station_session.advance(1.0)
	check(app._overview._clock.text != previous_clock, "Clock updates without rebuilding page")
	app.shell.buttons[6].pressed.emit()
	check(app.page == "settings", "Pointer settings dispatch")
	var before_settings: int = app.station_session.state.elapsed_seconds()
	app.station_session.advance(60.0)
	check(app.station_session.state.elapsed_seconds() == before_settings + 60, "Station continues while settings open")
	app._dispatch(0)
	check(app.preferences.palette == "spacecraft_blue", "Cycle palette through dispatch")
	app._dispatch(1)
	check(app.preferences.resolution_index == 1, "Cycle resolution through dispatch")
	app._dispatch(2)
	check(not app.preferences.keyboard_compatibility, "Toggle keyboard through dispatch")
	app._dispatch(9)
	check(app.page == "settings", "Inactive slot does nothing")
	app._dispatch(7)
	check(app.page == "home", "Back dispatch")
	check(is_instance_valid(app._overview), "Overview recreated")
	check(app._overview._readings[1].text == "FAULT DETECTED", "Fault retained after navigation")
	await create_timer(0.2).timeout
	app.queue_free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("Interface smoke: %d failure(s)" % failures)
	quit(0 if failures == 0 else 1)
