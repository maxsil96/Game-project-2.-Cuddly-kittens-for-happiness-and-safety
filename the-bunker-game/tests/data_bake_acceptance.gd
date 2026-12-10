extends Control
## Production startup and transition gate, shared by standalone editor and
## tokenized Windows export. Real app, starting library, native input,
## no user saves/preferences written or private media opened by automation.
const AppScene = preload("res://main.tscn")
const DataPage = preload("res://ui/data_page.gd")
const Cartridge = preload("res://ui/instrumentation/data_baked_profile.gd")
const Compact = preload("res://ui/instrumentation/data_compact_profile.gd")
const Identity = preload("res://ui/instrumentation/data_bake_identity.gd")
const Palettes = preload("res://ui/palettes.gd")
const Report = preload("res://simulation/debug/profile_report.gd")
const MESSAGE := "narrative.entertainment.01.v1"
const MEDIA := "narrative.entertainment.media.01.v1"
const FRAMES := 8

var _app
var _native := Vector2i.ZERO
var _driver := ""
var _directory := ""
var _report := {}
var _cartridge_profiles := {}
var _cartridge_atlases := {}
var _compact_profiles := {}
var _compact_atlases := {}
var _finished := false
var _passed := false

func _ready() -> void:
	set_process(false)
	_directory = Report.directory().path_join("data_bake_acceptance_%s_%d" % [Time.get_datetime_string_from_system(true).replace(":", "-"), OS.get_process_id()])
	_report = Report.metadata()
	_report.merge({"protocol":"data-bake-acceptance-v2", "input_route":"native command signals / application switch" if OS.has_feature("template") else "viewport pointer / key events", "complete":false, "pass":false,
		"exported":OS.has_feature("template"), "driver":RenderingServer.get_current_rendering_driver_name(),
		"gpu":RenderingServer.get_video_adapter_name(), "args":Array(OS.get_cmdline_user_args()),
		"cases":[], "inventory":[], "errors":[], "resource_note":"Weak references track Resource objects, not physical VRAM."})
	if DirAccess.make_dir_recursive_absolute(_directory) != OK:
		push_error("Cannot create DATA acceptance report directory")
		get_tree().quit(2)
		return
	if DisplayServer.get_name() == "headless" or Engine.is_embedded_in_editor() or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		_finish("Requires standalone graphical Compatibility context")
		return
	_driver = RenderingServer.get_current_rendering_driver_name()
	_report["identity_origin"] = "export-time packed manifest" if OS.has_feature("template") else "source files"
	_report["cartridge_identity"] = Cartridge.source_hashes()
	_report["compact_identity"] = Compact.source_hashes()
	_report["packed_identity_present"] = FileAccess.file_exists(Identity.PACKED_PATH)
	if _report.cartridge_identity.is_empty() or _report.compact_identity.is_empty() or (OS.has_feature("template") and not _report.packed_identity_present):
		_finish("Missing current DATA identity; export plugin or source checkout not available")
		return
	_app = AppScene.instantiate()
	add_child(_app)
	_app.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_app.station_session.set_physics_process(false)
	await get_tree().create_timer(1.0, true, false, true).timeout
	_native = get_window().size
	var original_palette: String = _app.preferences.palette
	_report["physical"] = str(_native)
	_report["logical"] = str(get_viewport_rect().size)
	_report["initial_palette"] = original_palette
	if _native != DisplayServer.screen_get_size(get_window().current_screen) or _native not in [Vector2i(1024,600),Vector2i(1366,768),Vector2i(2560,1440)]:
		_finish("Set saved resolution to supported native fullscreen before running")
		return
	for palette in Palettes.IDS:
		for path in [Cartridge.profile_path(_driver,_native,palette), Compact.profile_path(_driver,_native,palette)]:
			var available := ResourceLoader.exists(path) and ResourceLoader.exists(path.get_basename()+".png")
			_report.inventory.append({"profile":path,"available":available})
			if not available:
				_report.errors.append("Missing packed/imported asset: " + path)
	if not _report.errors.is_empty():
		_finish("Native target profiles unavailable")
		return
	var args := OS.get_cmdline_user_args()
	if not _app._baked_rendering_requested or not _app._data_baking_pilot or not _app._data_compact_pilot or args.has("--data-baked") or args.has("--data-compact-baked") or args.has("--data-procedural") or args.has("--shell-procedural"):
		_finish("Expected ordinary default startup without renderer override")
		return
	# Source run proves viewport input; exported run exercises the same native
	# command-binding signals without relying on synthetic OS window input.
	_click(_app.shell.buttons[5])
	if not await _observe("default_DATA", "data", 6, 6, 12):
		_finish("Default DATA navigation or coverage mismatch; actual page: " + str(_app.page))
		return
	var view := _view()
	var archive = _app.station_session.state.archive
	var starter_count := view._records.size()
	_report["starting_library"] = {"records":starter_count,"unread":archive.unread_count(),"message":archive.contains(MESSAGE),"media":archive.contains(MEDIA)}
	if starter_count != 10 or archive.unread_count() != 4 or not archive.contains(MESSAGE) or not archive.contains(MEDIA):
		_finish("Unexpected fresh starting library")
		return
	_press_p()
	if not await _observe("P_native", "data", 0, 0, 0):
		_finish("Native switch failed")
		return
	_press_p()
	if not await _observe("P_baked", "data", 6, 6, 12):
		_finish("Baked switch failed")
		return
	_click(view._categories["CORRESPONDENCE"])
	if not await _observe("open_messages", "data", 6, 6, 12) or view.category != "CORRESPONDENCE":
		_finish("Cartridge pointer navigation failed")
		return
	# Press the real compact SORT cap, switch renderer while held, release.
	# Rendering is not a command binding change; exactly one sort must occur.
	var prior_sort := view.newest_first
	var sort_button: Button = view._header_sort
	_pointer(sort_button, true)
	_press_p()
	await _settle()
	_pointer(sort_button, false)
	if not await _observe("held_sort_across_P", "data", 0, 0, 0) or view.newest_first == prior_sort:
		_finish("Held native command lost across renderer switch")
		return
	_press_p()
	if not await _observe("browser_reenable", "data", 6, 6, 12):
		_finish("Browser reenable failed")
		return
	var row := _find_row(view, MESSAGE)
	if row == null:
		_finish("Starting message not visible")
		return
	_click(row)
	await _settle()
	if view.library_id != MESSAGE or view._open.disabled:
		_finish("File selection failed")
		return
	_click(view._open)
	if not await _observe("open_message", "data_record", 6, 7, 12) or _view().viewer_id != MESSAGE:
		_finish("Reader navigation failed")
		return
	view = _view()
	_click(view._reader_expand)
	if not await _observe("expand_message", "data_record", 0, 7, 12) or not view.reader_expanded:
		_finish("Reader expand or hidden release failed")
		return
	_click(view._reader_expand)
	if not await _observe("collapse_message", "data_record", 6, 7, 12) or view.reader_expanded:
		_finish("Reader collapse recovery failed")
		return
	var unread_before: int = archive.unread_count()
	_click(view._viewer_attachment)
	if not await _observe("follow_attachment", "data", 6, 6, 12):
		_finish("Attachment index navigation failed")
		return
	view = _view()
	if view.category != "MEDIA" or view.library_id != MEDIA or archive.unread_count() != unread_before or view._open.disabled:
		_finish("Attachment selection must not mark media read")
		return
	_click(view._open)
	if not await _observe("open_media", "data_record", 6, 7, 12):
		_finish("Media reader coverage failed")
		return
	view = _view()
	if view.viewer_id != MEDIA or not is_instance_valid(view._media_player):
		_finish("Media reader missing")
		return
	var player = view._media_player
	_report["media_status"] = player._status
	_click(view._reader_expand)
	if not await _observe("expand_media", "data_record", 0, 7, 12) or view._media_player != player or not view.reader_expanded:
		_finish("Media expansion replaced player or lost coverage")
		return
	_click(view._reader_expand)
	if not await _observe("collapse_media", "data_record", 6, 7, 12) or view._media_player != player or view.reader_expanded:
		_finish("Media collapse replaced player or lost coverage")
		return
	_click(view._workspace_buttons["SOFTWARE"])
	if not await _observe("software_native", "data_software", 0, 0, 12):
		_finish("SOFTWARE should not acquire DATA atlases")
		return
	_click(_view()._workspace_buttons["ARCHIVE"])
	if not await _observe("archive_return", "data_record", 6, 7, 12) or _view().viewer_id != MEDIA:
		_finish("SOFTWARE return did not preserve reader")
		return
	_click(_view()._index_button)
	if not await _observe("record_index", "data", 6, 6, 12):
		_finish("Record index failed")
		return
	_click(_app.shell.buttons[0])
	if not await _observe("leave_DATA", "home", 0, 0, 12):
		_finish("DATA resources retained on navigation")
		return
	_click(_app.shell.buttons[5])
	if not await _observe("return_DATA", "data", 6, 6, 12):
		_finish("DATA return failed")
		return
	# Palette changes through the real application render path, in-memory only.
	for palette in Palettes.IDS:
		_app.preferences.palette = palette
		_app._render()
		if not await _observe("palette_"+palette, "data", 6, 6, 12):
			_finish("Palette transition failed: "+palette)
			return
	_app.preferences.palette = original_palette
	_app._render()
	if not await _observe("palette_restore", "data", 6, 6, 12):
		_finish("Palette restoration failed")
		return
	get_window().mode = Window.MODE_WINDOWED
	await get_tree().process_frame
	get_window().size = Vector2i(900,540)
	if not await _observe("unsupported_resize", "data", 0, 0, 0, 32) or get_window().size == _native:
		_finish("Unsupported window fallback failed")
		return
	_app._apply_resolution()
	if not await _observe("restore_native", "data", 6, 6, 12, 32) or get_window().size != _native:
		_finish("Native window restoration failed")
		return
	_press_p()
	if not await _observe("final_disable", "data", 0, 0, 0):
		_finish("Final disable retained DATA resources")
		return
	_app.queue_free()
	await _settle()
	var alive := _resource_counts()
	_report["after_app_free"] = alive
	if alive != [0,0,0,0]:
		_finish("DATA profile/atlas retained after app free")
		return
	_finish()

func _view() -> DataPage:
	return _app._archive_page as DataPage if is_instance_valid(_app) else null

func _find_row(view: DataPage, id: String) -> Button:
	for row in view._rows:
		if row.is_visible_in_tree() and row.get_meta("record_id", "") == id:
			return row
	return null

func _pointer(button: Button, pressed: bool) -> void:
	if not is_instance_valid(button) or button.disabled or not button.is_visible_in_tree():
		return
	# The native editor viewport route passed every v1 case. A Windows
	# template did not deliver the first synthetic GUI click (HOME remained).
	# Keep that separate failure in evidence; use deterministic native
	# CommandButton signal order in exports, not a direct page assignment
	# or a bypass of command capture/validation. Real exported pointer/key
	# interaction remains an ordinary-game manual check.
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
	get_viewport().push_input(event, true)

func _click(button: Button) -> void:
	_pointer(button, true)
	_pointer(button, false)

func _press_p() -> void:
	if OS.has_feature("template"):
		_app._set_debug_baked_rendering(not _app._baked_rendering_requested)
		return
	var event := InputEventKey.new()
	event.keycode = KEY_P
	event.physical_keycode = KEY_P
	event.pressed = true
	get_viewport().push_input(event, true)
	event.pressed = false
	get_viewport().push_input(event, true)

func _settle(frames: int = FRAMES) -> void:
	for i in range(frames):
		await get_tree().process_frame
		await RenderingServer.frame_post_draw

func _track(resource: Resource, refs: Dictionary) -> void:
	if resource != null:
		refs[resource.get_instance_id()] = weakref(resource)

func _remember_resources() -> void:
	var view := _view()
	if view == null:
		return
	for button in view._categories.values():
		_track(button._profile, _cartridge_profiles)
		_track(button._atlas, _cartridge_atlases)
	for replay in view._compact_replays.values():
		_track(replay._profile, _compact_profiles)
		_track(replay._atlas, _compact_atlases)

func _live_count(refs: Dictionary) -> int:
	var count := 0
	for ref in refs.values():
		if ref.get_ref() != null:
			count += 1
	return count

func _resource_counts() -> Array:
	return [_live_count(_cartridge_profiles),_live_count(_cartridge_atlases),_live_count(_compact_profiles),_live_count(_compact_atlases)]

func _observe(name: String, expected_page: String, cartridges: int, compact: int, shell: int, frames: int = FRAMES) -> bool:
	await _settle(frames)
	var view := _view()
	var cartridge_status := view.cartridge_bake_status() if view != null else {"baked":0,"total":0}
	var compact_status := view.compact_bake_status() if view != null else {"baked":0,"total":0}
	var shell_status: Dictionary = _app._baked_rendering_status()
	_remember_resources()
	var alive := _resource_counts()
	var expected_alive := [1 if cartridges > 0 else 0,1 if cartridges > 0 else 0,1 if compact > 0 else 0,1 if compact > 0 else 0]
	var passed: bool = _app.page == expected_page and cartridge_status.baked == cartridges and compact_status.baked == compact and shell_status.baked == shell and shell_status.total == 12 and alive == expected_alive
	_report.cases.append({"name":name,"pass":passed,"page":_app.page,"window":str(get_window().size),
		"cartridges":cartridge_status,"compact":compact_status,"shell":shell_status,"live_resources":alive,"expected_resources":expected_alive,
		"renderer_notice":_app._baked_rendering_notice})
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
	_report["complete"] = reason.is_empty()
	_passed = _report.errors.is_empty() and reason.is_empty()
	_report["pass"] = _passed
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
	label.text = "DATA BAKE ACCEPTANCE %s\n%s\n%s\nESC TO EXIT" % ["PASSED" if _passed else "FAILED",_directory,"; ".join(_report.errors)]
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color",Color("#ffe0a3"))
	background.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	print(label.text)
	set_process(true)

func _process(_delta: float) -> void:
	if _finished and (Input.is_physical_key_pressed(KEY_ESCAPE) or Input.is_key_pressed(KEY_ESCAPE)):
		get_tree().quit(0 if _passed else 2)

func _input(event: InputEvent) -> void:
	if _finished and event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE):
		get_tree().quit(0 if _passed else 2)
