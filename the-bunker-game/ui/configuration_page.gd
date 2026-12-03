extends VBoxContainer
## Application presentation only. The controller owns preferences, session
## timing, confirmation state and navigation.
signal setting_requested(kind: String, value: Variant)
signal action_requested(action: String)

const Palettes = preload("res://ui/palettes.gd")
const Preferences = preload("res://ui/preferences.gd")
const CommandButton = preload("res://ui/command_button.gd")
const StationState = preload("res://simulation/station_state.gd")
var palette_id: String
var _resolution_index: int
var _keyboard_compatibility: bool
var _time_rate: int
var _confirming_quit: bool
var _session_view: Dictionary
var _vsync_enabled: bool
var _fps_limit: int
var _show_fps: bool
var _debug_open: bool
var _power_static_cache: bool
var _native_geometry: bool
var _batched_geometry: bool
var _mesh_geometry: bool
var _mixed_geometry: bool
var _gauge_geometry: bool
var _shape_factor: String
var _narrow_invalidation: bool
var _section_invalidation: bool
var _prepared_reuse: bool
var _retained_mesh_resources: bool
var _regional_geometry: bool
var _graphics_uncapped: bool
const RenderProbe = preload("res://ui/render_probe.gd")
var _render_omit: String
var _logistics_activity_preview: bool
var _logistics_debug_preset: String

func _init(palette: String, resolution_index: int, keyboard_compatibility: bool, time_rate: int, confirming_quit: bool = false, session_view: Dictionary = {}, vsync_enabled: bool = true, fps_limit: int = Preferences.DEFAULT_FPS_LIMIT, show_fps: bool = false, debug_open: bool = false, power_static_cache: bool = true, logistics_activity_preview: bool = false, logistics_debug_preset: String = "", native_geometry: bool = false, graphics_uncapped: bool = false, render_omit: String = "none", batched_geometry: bool = false, mesh_geometry: bool = false, mixed_geometry: bool = false, gauge_geometry: bool = false, shape_factor: String = "none", narrow_invalidation: bool = false, section_invalidation: bool = false, prepared_reuse: bool = false, retained_mesh_resources: bool = false, regional_geometry: bool = false) -> void:
	palette_id = palette
	_resolution_index = resolution_index
	_keyboard_compatibility = keyboard_compatibility
	_time_rate = time_rate
	_confirming_quit = confirming_quit
	_session_view = session_view.duplicate(true)
	_vsync_enabled = vsync_enabled
	_fps_limit = fps_limit
	_show_fps = show_fps
	_debug_open = debug_open
	_power_static_cache = power_static_cache
	_native_geometry = native_geometry
	_batched_geometry = batched_geometry
	_mesh_geometry = mesh_geometry
	_mixed_geometry = mixed_geometry
	_gauge_geometry = gauge_geometry
	_shape_factor = shape_factor
	_narrow_invalidation = narrow_invalidation
	_section_invalidation = section_invalidation
	_prepared_reuse = prepared_reuse
	_retained_mesh_resources = retained_mesh_resources
	_regional_geometry = regional_geometry
	_graphics_uncapped = graphics_uncapped
	_render_omit = render_omit
	_logistics_activity_preview = logistics_activity_preview
	_logistics_debug_preset = logistics_debug_preset

func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 12)
	if _confirming_quit:
		_build_quit()
	elif not _session_view.is_empty():
		_build_session()
	elif _debug_open:
		_build_debug()
	else:
		_build_configuration()

func _label(caption: String, font_size: int, role: String) -> void:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Palettes.color(palette_id, role))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(label)

func _button(parent: Control, caption: String, callback: Callable, selected: bool = false, enabled: bool = true) -> void:
	var button := CommandButton.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size.y = 34
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if selected:
		button.add_theme_stylebox_override("normal", Palettes.style(palette_id, "active_bg", "accent"))
	button.disabled = not enabled
	button.set_command_binding([caption])
	button.command_pressed.connect(callback)
	parent.add_child(button)

func _setting(parent: Control, caption: String, kind: String, value: Variant, selected: bool) -> void:
	_button(parent, caption, func() -> void: setting_requested.emit(kind, value), selected)

func _action(parent: Control, caption: String, action: String, enabled: bool = true) -> void:
	_button(parent, caption, func() -> void: action_requested.emit(action), false, enabled)

func _row(caption: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var title := Label.new()
	title.text = caption
	title.custom_minimum_size.x = 195
	title.add_theme_color_override("font_color", Palettes.color(palette_id, "muted"))
	row.add_child(title)
	add_child(row)
	return row

func _build_configuration() -> void:
	_label("SYSTEM CONFIGURATION", 25, "text_bright")
	_label("SIMULATION PAUSED // TEST ACTIVE — END TEST IN DEBUG BEFORE SAVING OR LOADING." if not _logistics_debug_preset.is_empty() else "SIMULATION PAUSED // Changes to interface preferences save immediately.", 14, "accent")
	var palette_row := _row("DISPLAY PALETTE")
	for i in range(Palettes.IDS.size()):
		_setting(palette_row, Palettes.NAMES[i], "palette", Palettes.IDS[i], palette_id == Palettes.IDS[i])
	var resolution_row := _row("SCREEN RESOLUTION")
	for i in range(Preferences.RESOLUTIONS.size()):
		var dimensions: Vector2i = Preferences.RESOLUTIONS[i]
		_setting(resolution_row, "%d × %d" % [dimensions.x, dimensions.y], "resolution", i, _resolution_index == i)
	var keyboard_row := _row("F1–F10 ALIASES")
	_setting(keyboard_row, "ENABLED", "keyboard", true, _keyboard_compatibility)
	_setting(keyboard_row, "DISABLED", "keyboard", false, not _keyboard_compatibility)
	var rendering_row := _row("RENDERING")
	_setting(rendering_row, "VSYNC: ON" if _vsync_enabled else "VSYNC: OFF", "vsync", not _vsync_enabled, _vsync_enabled)
	var next_limit: int = Preferences.FPS_LIMITS[(Preferences.FPS_LIMITS.find(_fps_limit) + 1) % Preferences.FPS_LIMITS.size()]
	_setting(rendering_row, "FPS LIMIT: %d" % _fps_limit, "fps_limit", next_limit, false)
	_setting(rendering_row, "FPS OVERLAY: ON" if _show_fps else "FPS OVERLAY: OFF", "show_fps", not _show_fps, _show_fps)
	var speed_row := _row("SIMULATION SPEED")
	_setting(speed_row, "1×", "time_rate", 1, _time_rate == 1)
	_setting(speed_row, "5×", "time_rate", 5, _time_rate == 5)
	_label("DEBUG cap override active; saved FPS limit applies when restored. VSync may still limit FPS." if _graphics_uncapped else "Native MFD keys remain enabled. Simulation speed applies on exit. VSync may further limit FPS.", 13, "muted")
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(spacer)
	var actions := HBoxContainer.new()
	add_child(actions)
	_action(actions, "SAVE / LOAD", "session", _logistics_debug_preset.is_empty())
	_action(actions, "DEBUG", "debug")
	_action(actions, "EXIT CONFIG / MAIN", "exit")
	_action(actions, "QUIT GAME", "quit")

func _cycle_invalidation() -> void:
	if _regional_geometry:
		setting_requested.emit("regional_geometry", false)
	elif _retained_mesh_resources:
		setting_requested.emit("regional_geometry", true)
	elif _prepared_reuse:
		setting_requested.emit("retained_mesh_resources", true)
	elif _section_invalidation:
		setting_requested.emit("prepared_reuse", true)
	elif _narrow_invalidation:
		setting_requested.emit("section_invalidation", true)
	else:
		setting_requested.emit("narrow_invalidation", true)

func _build_debug() -> void:
	add_theme_constant_override("separation", 6)
	_label("DEVELOPER / DEBUG", 25, "text_bright")
	_label("SIMULATION PAUSED // Explicit developer actions.", 14, "accent")
	_label("POWER / RENDERING", 18, "text_bright")
	var cache_row := _row("GEOMETRY")
	(cache_row.get_child(0) as Control).custom_minimum_size.x = 75
	cache_row.add_theme_constant_override("separation", 4)
	_setting(cache_row, "CACHED", "power_static_cache", true, _power_static_cache and not _native_geometry)
	_setting(cache_row, "DIRECT", "power_static_cache", false, not _power_static_cache)
	_setting(cache_row, "NATIVE", "native_geometry", true, _native_geometry and not _batched_geometry)
	_setting(cache_row, "BATCHED", "batched_geometry", true, _batched_geometry and not _mesh_geometry)
	_setting(cache_row, "MESH", "mesh_geometry", true, _mesh_geometry and not _mixed_geometry)
	_setting(cache_row, "MIXED", "mixed_geometry", true, _mixed_geometry and not _gauge_geometry)
	_setting(cache_row, "GAUGE", "gauge_geometry", true, _gauge_geometry and _shape_factor == "none")
	var factors_row := _row("FACTORS")
	(factors_row.get_child(0) as Control).custom_minimum_size.x = 75
	factors_row.add_theme_constant_override("separation", 4)
	_setting(factors_row, "ARROWS", "shape_factor", "arrows", _shape_factor == "arrows")
	_setting(factors_row, "SHAPES", "shape_factor", "shapes", _shape_factor == "shapes")
	_setting(factors_row, "CAP: OFF" if _graphics_uncapped else "CAP: ON", "graphics_uncapped", not _graphics_uncapped, _graphics_uncapped)
	var next_omit: String = RenderProbe.MODES[(RenderProbe.MODES.find(_render_omit) + 1) % RenderProbe.MODES.size()]
	_button(factors_row, "OMIT: " + _render_omit.to_upper(), func() -> void: setting_requested.emit("render_omit", next_omit), _render_omit != "none", _native_geometry and not _batched_geometry)

	var inv_label := "INV: REGION" if _regional_geometry else ("INV: RES" if _retained_mesh_resources else ("INV: PREP" if _prepared_reuse else ("INV: SECT" if _section_invalidation else ("INV: ON" if _narrow_invalidation else "INV: OFF"))))
	_button(factors_row, inv_label, _cycle_invalidation, _narrow_invalidation or _section_invalidation, _shape_factor == "shapes")

	var logistics_row := _row("LOGISTICS ACTIVITY")
	_setting(logistics_row, "PREVIEW OFF", "logistics_activity_preview", false, not _logistics_activity_preview)
	_setting(logistics_row, "PREVIEW ON", "logistics_activity_preview", true, _logistics_activity_preview)
	_label("Visual demo only; open LOGISTICS to inspect. No simulated transfers.", 12, "muted")
	var service_row := _row("SERVICE CENTER TEST")
	_action(service_row, "MIXED FLEET", "test_logistics_mixed")
	_action(service_row, "FLEET LOSS", "test_logistics_fleet_loss")
	_action(service_row, "END TEST", "end_logistics_test", not _logistics_debug_preset.is_empty())
	_label("Isolated station; saves/loads blocked. Select a preset to start or restart; END TEST restores the original station." if _logistics_debug_preset.is_empty() else "TEST ACTIVE: " + _logistics_debug_preset.to_upper() + " // Original station suspended. Restart or END TEST.", 12, "muted")
	var fault_row := _row("ELECTRICAL FAULT")
	_action(fault_row, "CLOSE + WELD BT-01", "test_weld_tie")
	_label("Mutates current station; fault persists in saves. No inspection evidence injected.", 12, "muted")
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(spacer)
	var actions := HBoxContainer.new()
	add_child(actions)
	_action(actions, "PROFILER", "profiler")
	_action(actions, "SCALE BENCH", "scale_bench")
	_action(actions, "TEST POWER / RESUME", "test_power")
	_action(actions, "DATA SAMPLES", "test_data")
	_label("DATA SAMPLES adds labelled local example files; records may persist in saves.", 12, "muted")
	_action(actions, "BACK TO CONFIG", "close_debug")

func _build_quit() -> void:
	_label("QUIT GAME?", 25, "text_bright")
	_label("The current session will end. Unsaved progress will be lost.", 16, "warning")
	_label("Simulation remains paused until you leave CONFIG.", 14, "muted")
	var row := HBoxContainer.new()
	add_child(row)
	_action(row, "CANCEL", "cancel_quit")
	_action(row, "CONFIRM QUIT", "confirm_quit")

static func _calendar(seconds: int) -> String:
	# Presentation bound only; avoid asking Time to format out-of-range dates.
	if seconds < 0 or seconds > 253402300799:
		return "DATE OUT OF RANGE"
	return Time.get_datetime_string_from_unix_time(seconds, true)

static func _duration(seconds: int) -> String:
	return "%dd %02dh %02dm %02ds" % [floori(float(seconds) / 86400.0), floori(float(seconds % 86400) / 3600.0), floori(float(seconds % 3600) / 60.0), seconds % 60]

func _slot_details(info: Dictionary) -> String:
	if info.get("status") == "EMPTY":
		return "EMPTY SLOT"
	if info.get("status") != "AVAILABLE":
		return info.get("error", "UNREADABLE SAVE")
	var elapsed: int = info.playable_seconds
	var epoch := Time.get_unix_time_from_datetime_string(StationState.SCENARIO_EPOCH)
	var start := epoch + StationState.SCENARIO_START_SECONDS
	var station_date := _calendar(start + elapsed) if elapsed <= 253402300799 - start else "DATE OUT OF RANGE"
	var prefix := "RECOVERY / " if info.get("recovered", false) else ""
	return prefix + "Saved %s UTC | Station %s | +%s" % [_calendar(info.saved_at), station_date, _duration(elapsed)]

func _build_session() -> void:
	var selected: int = _session_view.selected
	var confirming: String = _session_view.confirming
	var slots: Array = _session_view.slots
	var info: Dictionary = slots[selected - 1]
	_label("SESSION / SAVE & LOAD", 25, "text_bright")
	_label("SIMULATION PAUSED // Five local save slots", 14, "accent")
	if not confirming.is_empty():
		_label(("REPLACE SAVE" if confirming == "overwrite" else "LOAD GAME") + " / SLOT %02d?" % selected, 20, "warning")
		_label(_slot_details(info), 14, "muted")
		_label("The existing file will be replaced." if confirming == "overwrite" else "The current station will be replaced. Unsaved progress will be lost.", 16, "text_bright")
		var confirm_row := HBoxContainer.new()
		add_child(confirm_row)
		_action(confirm_row, "CANCEL", "cancel_session_confirmation")
		_action(confirm_row, "CONFIRM OVERWRITE" if confirming == "overwrite" else "CONFIRM LOAD", "confirm_session")
		return
	for entry in slots:
		var slot: int = entry.slot
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		add_child(row)
		_button(row, "SLOT %02d" % slot, func() -> void: setting_requested.emit("save_slot", slot), selected == slot)
		var details := Label.new()
		details.text = _slot_details(entry)
		details.add_theme_font_size_override("font_size", 12)
		details.add_theme_color_override("font_color", Palettes.color(palette_id, "warning" if entry.status == "INVALID" else "muted"))
		details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		# Keep the slot selector compact and give metadata the rest of the row.
		var selector := row.get_child(0) as Button
		selector.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		selector.custom_minimum_size.x = 114
		row.add_child(details)
	var feedback: String = _session_view.get("feedback", "")
	if not feedback.is_empty():
		_label(feedback, 14, "warning" if _session_view.get("failed", false) else "accent")
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(spacer)
	var actions := HBoxContainer.new()
	add_child(actions)
	_action(actions, "SAVE", "save_slot")
	_action(actions, "LOAD", "load_slot", info.status == "AVAILABLE")
	_action(actions, "REFRESH", "refresh_slots")
	_action(actions, "OPEN SAVE FOLDER", "open_save_folder")
	_action(actions, "BACK TO CONFIG", "close_session")
