extends VBoxContainer
## Application presentation only. The controller owns preferences, session
## timing, confirmation state and navigation.
signal setting_requested(kind: String, value: Variant)
signal action_requested(action: String)

const Palettes = preload("res://ui/palettes.gd")
const Preferences = preload("res://ui/preferences.gd")
const CommandButton = preload("res://ui/command_button.gd")
const StationState = preload("res://simulation/station_state.gd")
const DEBUG_CATEGORIES := {
	"performance": ["PERFORMANCE", "Live profiler capture and reports"],
	"rendering": ["RENDERING", "Baked artwork and frame cap"],
	"electrical": ["ELECTRICAL", "Current-station fault injection"],
	"logistics": ["LOGISTICS", "Isolated facility scenarios"],
	"weather": ["COMMS / WEATHER", "Environmental event control"],
	"data": ["DATA / SOFTWARE", "Local document and package samples"],
}
# Existing controller action IDs remain the sole launch bindings.
const DEBUG_FACILITIES := {
	"service": ["SERVICE CENTER", [
		["test_logistics_mixed", "MIXED FLEET", "Stranded drones and a damaged docked drone.", false],
		["test_logistics_fleet_loss", "FLEET LOSS", "Lost drone, damaged repair bay and failed material pickup.", false],
		["test_material_fulfillment", "MAT. TRANSFER", "Actual electrical repair material demand.", false],
	]],
	"warehouse": ["WAREHOUSE FACILITY", [
		["test_warehouse", "WAREHOUSE", "Finite inbound and outbound material workload.", false],
		["test_warehouse_loop", "WAREHOUSE LOOP", "Continuous ordinary warehouse transfers.", false],
		["test_warehouse_recovery", "WAREHOUSE RECOVERY", "Loaded handler drive failure and recovery.", false],
		["test_warehouse_escalation", "ESCALATION", "Loaded handler failure plus dock fault.", true],
		["test_warehouse_reroute", "REROUTE", "Two assignments and obstructed rail access.", true],
		["test_warehouse_cutoff", "CUT-OFF", "Interrupted transport with drive and dock faults.", true],
		["test_warehouse_dual_recovery", "DUAL RECOVERY", "Two failed handlers and isolated dock.", true],
		["test_handler_material_recovery", "HANDLER PARTS", "Repairable replacement and dispatch faults.", true],
		["test_handler_depot_recovery", "DEPOT PARTS", "Depleted replacement stock and failed receiving.", true],
	]],
	"reclamation": ["RECLAMATION", [
		["test_reclamation", "PRODUCTION", "Two actual return lots staged for processing.", false],
		["test_reclamation_recovery", "RECOVERY", "Processing machinery failure and recovery.", false],
		["test_reclamation_telemetry", "RCL TELEMETRY", "Failed telemetry with controlled electrical supply.", true],
	]],
}
var _debug_workspace: Dictionary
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
var _graphics_uncapped: bool
var _baked_status: Dictionary
var _baked_toggle: CommandButton
var _logistics_activity_preview: bool
var _logistics_debug_preset: String
var _weather_debug: Dictionary

func _init(palette: String, resolution_index: int, keyboard_compatibility: bool, time_rate: int, confirming_quit: bool = false, session_view: Dictionary = {}, vsync_enabled: bool = true, fps_limit: int = Preferences.DEFAULT_FPS_LIMIT, show_fps: bool = false, debug_open: bool = false, logistics_activity_preview: bool = false, logistics_debug_preset: String = "", graphics_uncapped: bool = false, baked_status: Dictionary = {}, weather_debug: Dictionary = {}, debug_workspace: Dictionary = {}) -> void:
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
	_graphics_uncapped = graphics_uncapped
	_baked_status = baked_status.duplicate(true)
	_weather_debug = weather_debug.duplicate(true)
	_debug_workspace = debug_workspace.duplicate(true)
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

func _build_debug() -> void:
	add_theme_constant_override("separation", 6)
	var category: String = _debug_workspace.get("category", "")
	_label("DEVELOPER / DEBUG" if category.is_empty() else "DEBUG / " + str(DEBUG_CATEGORIES[category][0]), 25, "text_bright")
	_label("SIMULATION PAUSED", 14, "accent")
	match category:
		"performance":
			_label("MANUAL CAPTURE // Current station; no synthetic workload.", 14, "muted")
			var row := _row("DIAGNOSTICS")
			_action(row, "PROFILER", "profiler")
			_label("Arm a capture, reproduce the issue, then return to CONFIG. Review and export the result from PROFILER.", 14, "muted")
		"rendering":
			_build_debug_rendering()
		"electrical":
			_label("CURRENT STATION // Changes may persist in saves." if _logistics_debug_preset.is_empty() else "ISOLATED TEST // Changes discarded by END TEST.", 14, "warning")
			var row := _row("FAULT INJECTION")
			_action(row, "CLOSE + WELD BT-01", "test_weld_tie")
			_action(row, "CLOSE + WELD PV-01", "test_weld_pv01")
			_label("Single contact: close and weld; discover the latent fault through an OPEN command or inspection.", 14, "muted")
			var batch := _row("SWITCHGEAR SCENARIOS")
			_action(batch, "WELD + OPEN ALL", "test_weld_all")
			_action(batch, "WELD + OPEN RANDOM", "test_weld_random")
			_label("All 14 contacts or a random 1–13 healthy contacts. Closes, welds and attempts OPEN to expose mismatches immediately. Returns to Electrical; no inspection evidence is fabricated.", 14, "muted")
		"logistics":
			_build_debug_logistics()
		"weather":
			_label("CURRENT STATION // Changes may persist in saves.", 14, "warning")
			var row := _row("WEATHER EVENT")
			_action(row, "TRIGGER WEATHER", "trigger_weather", _weather_debug.get("trigger", false))
			_action(row, "CANCEL WEATHER", "cancel_weather", _weather_debug.get("cancel", false))
			_label("Trigger a test traversal or cancel the current weather event. Unavailable during isolated logistics tests.", 14, "muted")
		"data":
			_label("CURRENT STATION // Local samples may persist in saves." if _logistics_debug_preset.is_empty() else "ISOLATED TEST // Samples discarded by END TEST.", 14, "warning")
			var row := _row("ARCHIVE / SOFTWARE")
			_action(row, "DATA SAMPLES", "test_data")
			_action(row, "DATA NARRATIVE", "test_data_narrative")
			_action(row, "SOFTWARE SAMPLES", "test_software")
			_label("Adds labelled local previews, not remote receipts or installed capabilities.", 14, "muted")
		_:
			_build_debug_hub()
	_build_debug_footer(category)

func _build_debug_hub() -> void:
	var ids: Array = DEBUG_CATEGORIES.keys()
	for i in range(0, ids.size(), 2):
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		add_child(row)
		for j in range(i, mini(i + 2, ids.size())):
			var id: String = ids[j]
			var item: Array = DEBUG_CATEGORIES[id]
			var cell := VBoxContainer.new()
			cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cell.add_theme_constant_override("separation", 2)
			row.add_child(cell)
			_setting(cell, item[0], "debug_category", id, false)
			var hint := Label.new()
			hint.text = item[1]
			hint.add_theme_font_size_override("font_size", 12)
			hint.add_theme_color_override("font_color", Palettes.color(palette_id, "muted"))
			hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			cell.add_child(hint)

func _build_debug_rendering() -> void:
	_label("PRESENTATION ONLY // Saved preferences unchanged.", 14, "muted")
	var renderer_row := _row("RENDERING")
	_baked_toggle = CommandButton.new()
	_baked_toggle.focus_mode = Control.FOCUS_NONE
	_baked_toggle.custom_minimum_size.y = 34
	_baked_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_baked_toggle.set_command_binding(["debug_baked_rendering"])
	_baked_toggle.command_pressed.connect(func() -> void:
		setting_requested.emit("baked_rendering", not bool(_baked_status.get("requested", false))))
	renderer_row.add_child(_baked_toggle)
	update_baked_rendering(_baked_status)
	var frame_row := _row("FRAME CAP")
	_setting(frame_row, "CAP: OFF" if _graphics_uncapped else "CAP: ON", "graphics_uncapped", not _graphics_uncapped, _graphics_uncapped)
	_label("The P shortcut also switches baked artwork. VSync may still limit FPS when the cap is off.", 14, "muted")

static func debug_scenario(facility: String, action: String) -> Array:
	if DEBUG_FACILITIES.has(facility):
		for spec in DEBUG_FACILITIES[facility][1]:
			if spec[0] == action:
				return spec
	return []

func _build_debug_logistics() -> void:
	var facility: String = _debug_workspace.get("facility", "service")
	var specs: Array = DEBUG_FACILITIES[facility][1]
	var selected: String = _debug_workspace.get("scenario", specs[0][0])
	var spec := debug_scenario(facility, selected)
	if spec.is_empty():
		spec = specs[0]
		selected = spec[0]
	var facilities := HBoxContainer.new()
	add_child(facilities)
	for id in DEBUG_FACILITIES:
		_setting(facilities, DEBUG_FACILITIES[id][0], "debug_facility", id, facility == id)
	for advanced in [false, true]:
		var options: Array = []
		for entry in specs:
			if entry[3] == advanced:
				options.append(entry)
		if options.is_empty():
			continue
		_label("ADVANCED SCENARIOS" if advanced else "SCENARIO", 12, "muted")
		for i in range(0, options.size(), 3):
			var row := HBoxContainer.new()
			add_child(row)
			for j in range(i, mini(i + 3, options.size())):
				var entry: Array = options[j]
				_setting(row, entry[1], "debug_scenario", entry[0], selected == entry[0])
	_label(str(spec[2]), 14, "text_bright")
	_label("ISOLATED TEST // Fresh legacy fixture; original station suspended. Save/load locked until END TEST.", 12, "warning")
	var launch := HBoxContainer.new()
	add_child(launch)
	_action(launch, "START TEST" if _logistics_debug_preset.is_empty() else "RESTART TEST", selected)

func _build_debug_footer(category: String) -> void:
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(spacer)
	var active := not _logistics_debug_preset.is_empty()
	var status := PanelContainer.new()
	status.add_theme_stylebox_override("panel", Palettes.style(palette_id, "active_bg", "accent" if active else "muted"))
	add_child(status)
	var contents := VBoxContainer.new()
	contents.add_theme_constant_override("separation", 2)
	status.add_child(contents)
	var indicator := Label.new()
	indicator.text = "ISOLATED TEST // " + _logistics_debug_preset.to_upper().replace("_", " ") if active else "ISOLATED TEST // INACTIVE"
	indicator.add_theme_font_size_override("font_size", 14)
	indicator.add_theme_color_override("font_color", Palettes.color(palette_id, "warning" if active else "muted"))
	contents.add_child(indicator)
	var actions := HBoxContainer.new()
	contents.add_child(actions)
	_action(actions, "END TEST", "end_logistics_test", active)
	_action(actions, "BACK TO CONFIG" if category.is_empty() else "BACK / DEBUG", "close_debug")

func update_baked_rendering(status: Dictionary) -> void:
	_baked_status = status.duplicate(true)
	if not is_instance_valid(_baked_toggle):
		return
	var requested := bool(status.get("requested",false))
	_baked_toggle.text = "BAKED [P]  %d/%d" % [int(status.get("baked",0)),int(status.get("total",12))] if requested else "PROCEDURAL [P]"
	_baked_toggle.remove_theme_stylebox_override("normal")
	if requested:
		_baked_toggle.add_theme_stylebox_override("normal",Palettes.style(palette_id,"active_bg","accent"))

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
