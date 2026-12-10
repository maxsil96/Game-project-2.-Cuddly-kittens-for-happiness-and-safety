extends Control
## Short, real-display acceptance fixture. No normal preference/save writes.
const AppScene = preload("res://main.tscn")
const Profile = preload("res://ui/instrumentation/shell_baked_profile.gd")
const Palettes = preload("res://ui/palettes.gd")
const SaveStore = preload("res://persistence/save_store.gd")
const Report = preload("res://simulation/debug/profile_report.gd")
const TARGETS := [Vector2i(1024,600),Vector2i(1366,768),Vector2i(2560,1440)]
const DRIVERS := ["opengl3","opengl3_angle","opengl3_es"]
const PAGES := ["home","data","electrical","communications","logistics","logistics_service"]
const FRAMES := 8

var _app
var _driver := ""
var _native := Vector2i.ZERO
var _original_palette := ""
var _directory := ""
var _report: Dictionary = {}
var _profiles: Dictionary = {}
var _atlases: Dictionary = {}
var _finished := false
var _passed := false

func _ready() -> void:
	_directory = Report.directory().path_join("shell_bake_acceptance_%s_%d" % [Time.get_datetime_string_from_system(true).replace(":","-"),OS.get_process_id()])
	_report = Report.metadata()
	_report.merge({"protocol":"shell-bake-acceptance-v2","complete":false,"pass":false,"exported":OS.has_feature("template"),
		"driver":RenderingServer.get_current_rendering_driver_name(),"gpu":RenderingServer.get_video_adapter_name(),
		"cases":[],"inventory":[],"errors":[],"memory_note":"Engine texture-memory counters are aggregate, may be zero/unsupported, and are not physical VRAM; weak refs track Godot resource objects, not driver allocations."})
	if DirAccess.make_dir_recursive_absolute(_directory) != OK:
		push_error("Cannot create shell acceptance report directory")
		get_tree().quit(2)
		return
	if DisplayServer.get_name() == "headless" or Engine.is_embedded_in_editor() or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		_finish("Requires standalone graphical Compatibility context")
		return
	_driver = RenderingServer.get_current_rendering_driver_name()
	if _driver not in DRIVERS:
		_finish("Unsupported renderer driver for pilot")
		return
	# Inventory checks do not preload or hold texture resources.
	for driver in DRIVERS:
		for physical in TARGETS:
			for palette in Palettes.IDS:
				var path := Profile.profile_path(driver,physical,palette)
				var png := path.get_basename()+".png"
				var exists := ResourceLoader.exists(path) and ResourceLoader.exists(png)
				_report.inventory.append({"profile":path,"available":exists})
				if not exists:
					_report.errors.append("Missing packed/imported asset: "+path)
	if OS.has_feature("template"):
		var executable := OS.get_executable_path()
		_report["executable_bytes"] = _file_size(executable)
		_report["sidecar_pck_bytes"] = _file_size(executable.get_basename()+".pck")
	_app = AppScene.instantiate()
	add_child(_app)
	_app.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_app.set_process_input(false)
	_app.station_session.set_physics_process(false)
	await get_tree().create_timer(1.0, true, false, true).timeout
	_native = get_window().size
	_original_palette = _app.preferences.palette
	_report["physical"] = str(_native)
	_report["logical"] = str(get_viewport_rect().size)
	_report["initial_palette"] = _original_palette
	_report["max_fps"] = Engine.max_fps
	_report["vsync"] = DisplayServer.window_get_vsync_mode()
	if _native not in TARGETS or _native != DisplayServer.screen_get_size(get_window().current_screen):
		_finish("Set saved resolution to supported native fullscreen before running")
		return
	# Real application page/renderer paths; assign test preferences in memory
	# instead of calling CONFIG setters that persist them.
	# Actual startup with no baked override: coverage is checked before any
	# diagnostic toggle, including in exported builds.
	var startup: Dictionary = _app._baked_rendering_status()
	_report["startup_policy"] = startup
	_report["startup_user_args"] = Array(OS.get_cmdline_user_args())
	if not startup.requested or startup.baked != 12 or OS.get_cmdline_user_args().has("--shell-baked") or OS.get_cmdline_user_args().has("--shell-procedural"):
		_report.errors.append("Expected default baked startup without renderer override")
	await _observe("default_startup",func(): pass,12)
	await _observe("initial_procedural",func(): _app._set_debug_baked_rendering(false),0)
	await _observe("first_enable",func(): _app._set_debug_baked_rendering(true),12)
	for pass_index in range(2):
		for palette in Palettes.IDS:
			await _observe("palette_%d_%s" % [pass_index,palette],func(): _palette(palette),12)
	# Exercise ordinary navigation and return to the same instrument.
	for destination in PAGES + ["home","communications","home"]:
		await _observe("entry_"+destination,func(): _page(destination),12)
	# Real OS window, deliberately unsupported client extent, then native
	# fullscreen through the ordinary application resolution path.
	await _observe("unsupported_resize",_resize_unsupported,0, true)
	if get_window().size in TARGETS:
		_report.errors.append("Unsupported resize did not reach unsupported extent")
	await _observe("restore_native",func(): _app._apply_resolution(),12,true)
	if get_window().size != _native:
		_report.errors.append("Native window was not restored")
	await _observe("restore_palette",func(): _palette(_original_palette),12)
	await _observe("config_entry",func(): _page("settings"),12)
	# Exercise real save transport and UI load reset using an isolated slot.
	var store := SaveStore.new(_directory.path_join("fixture_save"))
	_app._save_store = store
	_app._save_slot = 1
	var old_id: int = _app.station_session.state.get_instance_id()
	var snapshot: Dictionary = _app.station_session.state.export_state()
	var save_result: Dictionary = _app.station_session.save_game(1,false,store)
	_report["fixture_saved"] = save_result.get("ok",false)
	if not save_result.get("ok",false):
		_report.errors.append("Isolated fixture save failed: "+str(save_result))
	else:
		var slots: Array = store.slot_register(_app.station_session.state.SAVE_SCENARIO_ID)
		var identity: Dictionary = slots[0].identity
		await _observe("fixture_load",func(): _app._execute_session_operation("load",identity),12,true)
		var loaded: bool = not _app._session_failed and _app.station_session.state.get_instance_id() != old_id and _app.station_session.state.export_state() == snapshot
		_report["fixture_loaded"] = loaded
		if not loaded:
			_report.errors.append("Isolated load did not replace state with equal snapshot")
		var slot_path := store.slot_path(1)
		for suffix in ["",".bak",".tmp"]:
			if FileAccess.file_exists(slot_path+suffix):
				DirAccess.remove_absolute(slot_path+suffix)
		DirAccess.remove_absolute(store.absolute_directory())
	await _observe("load_exit_config",func(): _page("home"),12)
	# Repeat a disable/enable cycle to expose retained references and cold/reuse
	# costs without instrumenting normal gameplay.
	await _observe("disable",func(): _app._set_debug_baked_rendering(false),0)
	await _observe("reenable",func(): _app._set_debug_baked_rendering(true),12)
	await _observe("final_disable",func(): _app._set_debug_baked_rendering(false),0)
	_app.queue_free()
	await get_tree().process_frame
	for i in range(FRAMES):
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
	var released := _alive(_profiles).is_empty() and _alive(_atlases).is_empty()
	_report["released_after_shell_free"] = released
	_report["final_cache"] = _cache()
	_report["final_texture_bytes_counter"] = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)
	if not released:
		_report.errors.append("Baked resource object retained after shell free")
	_finish()

func _page(destination: String) -> void:
	_app.page = destination
	_app._render()

func _palette(palette: String) -> void:
	_app.preferences.palette = palette
	_app._render()

func _resize_unsupported() -> void:
	get_window().mode = Window.MODE_WINDOWED
	await get_tree().process_frame
	get_window().size = Vector2i(900,540)

static func _file_size(path: String) -> int:
	var file := FileAccess.open(path,FileAccess.READ)
	return file.get_length() if file != null else 0

# Only WeakRefs retained by the diagnostic: never keep a strong resource
# reference across a frame or a transition.
func _remember_resources() -> void:
	for button in _app.shell.buttons:
		var profile: Resource = button._baked_profile
		var atlas: Texture2D = button._skin_atlas
		if profile != null:
			_profiles[profile.get_instance_id()] = weakref(profile)
		if atlas != null:
			_atlases[atlas.get_instance_id()] = weakref(atlas)
	for control in [_app.shell.alert_bar,_app.shell.maintenance_toggle]:
		var skin = control._baked_skin
		if is_instance_valid(skin):
			if skin._profile != null:
				_profiles[skin._profile.get_instance_id()] = weakref(skin._profile)
			if skin._atlas != null:
				_atlases[skin._atlas.get_instance_id()] = weakref(skin._atlas)

static func _alive(refs: Dictionary) -> Array:
	var result := []
	for id in refs:
		if refs[id].get_ref() != null:
			result.append(id)
	return result

func _cache() -> Dictionary:
	var result := {"profiles":[],"atlases":[]}
	for entry in _report.inventory:
		var path: String = entry.profile
		if ResourceLoader.has_cached(path):
			result.profiles.append(path)
		var png := path.get_basename()+".png"
		if ResourceLoader.has_cached(png):
			result.atlases.append(png)
	return result

func _observe(name: String, action: Callable, expected: int, extended: bool = false) -> void:
	var start := Time.get_ticks_usec()
	action.call()
	var synchronous_us := Time.get_ticks_usec()-start
	var frames := []
	var previous := start
	var first_expected := -1
	# Longer bounded window for asynchronous OS geometry/load changes.
	for i in range(32 if extended else FRAMES):
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		var status: Dictionary = _app._baked_rendering_status()
		_remember_resources()
		frames.append({"gap_us":now-previous,"elapsed_us":now-start,"window":str(get_window().size),"coverage":status})
		previous = now
		if status.baked == expected and first_expected < 0:
			first_expected = i+1
	var final: Dictionary = _app._baked_rendering_status()
	var profiles := _alive(_profiles)
	var atlases := _alive(_atlases)
	var allowed := 1 if expected == 12 else 0
	var ok: bool = final.total == 12 and final.baked == expected and profiles.size() == allowed and atlases.size() == allowed
	_report.cases.append({"name":name,"pass":ok,"expected_baked":expected,"first_expected_frame":first_expected,
		"sync_action_us":synchronous_us,"frames":frames,"live_profile_objects":profiles.size(),"live_atlas_objects":atlases.size(),
		"cache":_cache(),"texture_bytes_counter":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)})
	if not ok:
		_report.errors.append("Coverage/resource lifetime mismatch: "+name)
	_write()

func _write() -> void:
	var file := FileAccess.open(_directory.path_join("manifest.json"),FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(_report,"\t"))
		file.close()

func _finish(reason: String = "") -> void:
	if not reason.is_empty():
		_report.errors.append(reason)
	_report["complete"] = reason.is_empty()
	_passed = _report.errors.is_empty() and reason.is_empty()
	_report["pass"] = _passed
	_write()
	_finished = true
	var background := ColorRect.new()
	background.color = Color("#15110b")
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var label := Label.new()
	label.text = "SHELL BAKE ACCEPTANCE %s\n%s\n%s\nESC TO EXIT" % ["PASSED" if _passed else "FAILED",_directory,"; ".join(_report.errors)]
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color",Color("#ffe0a3"))
	background.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	print(label.text)

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_tree().quit(0 if _finished and _passed else 2)
