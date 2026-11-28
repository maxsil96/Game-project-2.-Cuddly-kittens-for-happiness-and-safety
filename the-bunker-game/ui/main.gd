extends Control
## Composes the session and owns navigation and command dispatch; no model logic.
const Shell = preload("res://ui/mfd_shell.gd")
const Keys = preload("res://ui/mfd_keys.gd")
const Preferences = preload("res://ui/preferences.gd")
const Palettes = preload("res://ui/palettes.gd")
const Session = preload("res://simulation/station_session.gd")
const Overview = preload("res://ui/station_overview.gd")
const ElectricalOverview = preload("res://ui/electrical_overview.gd")

var preferences = Preferences.new()
var shell: Shell
var station_session: Session
var _overview: Overview
var _electrical_overview: ElectricalOverview
var page := "home"
var _notice := ""
var _resolution_notice := ""
var _resolution_generation := 0
var _actions: Array[String] = []

func _ready() -> void:
	var error: Error = preferences.load_settings()
	if error != OK and error != ERR_FILE_NOT_FOUND:
		_notice = "PREFERENCES UNREADABLE — DEFAULTS LOADED"
	station_session = Session.new()
	add_child(station_session)
	station_session.readings_changed.connect(_refresh_overview)
	shell = Shell.new()
	add_child(shell)
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shell.slot_pressed.connect(_dispatch)
	if not Engine.is_embedded_in_editor() and DisplayServer.get_name() != "headless":
		get_window().min_size = Vector2i(640, 375)
	_render()
	_apply_resolution()

func _input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return
	if event.ctrl_pressed or event.alt_pressed or event.meta_pressed or event.shift_pressed:
		return
	var key: Key = event.keycode if event.keycode != KEY_NONE else event.physical_keycode
	var slot := Keys.slot_for(key, preferences.keyboard_compatibility)
	if slot < 0:
		return
	get_viewport().set_input_as_handled()
	if event.pressed and not event.echo:
		_dispatch(slot)

func _dispatch(slot: int) -> void:
	if slot < 0 or slot >= _actions.size() or _actions[slot].is_empty():
		return
	var action := _actions[slot]
	match action:
		"settings":
			page = "settings"
			_render()
		"electrical":
			page = "electrical"
			_render()
		"home":
			page = "home"
			_render()
		"palette":
			preferences.cycle_palette()
			_save_and_render()
		"resolution":
			preferences.cycle_resolution()
			_save_and_render()
			_apply_resolution()
		"keyboard":
			preferences.keyboard_compatibility = not preferences.keyboard_compatibility
			_save_and_render()
	shell.flash(slot)

func _save_and_render() -> void:
	var error: Error = preferences.save_settings()
	_notice = "PREFERENCES SAVED" if error == OK else "SAVE FAILED — SESSION ONLY (%s)" % error_string(error)
	_render()

func _render() -> void:
	shell.apply_palette(preferences.palette)
	_overview = null
	_electrical_overview = null
	for child in shell.content.get_children():
		shell.content.remove_child(child)
		child.queue_free()
	var captions: Array[String] = ["", "", "", "", "", "", "", "", "", ""]
	_actions = ["", "", "", "", "", "", "", "", "", ""]
	if page == "settings":
		shell.heading.text = "MFD // CONFIGURATION"
		_add_label("DISPLAY CONFIGURATION", 26, "text_bright")
		_add_setting("DISPLAY PALETTE", Palettes.NAMES[Palettes.IDS.find(preferences.palette)])
		_add_setting("SCREEN RESOLUTION", preferences.resolution_caption())
		_add_setting("REGULAR KEYBOARD", "F1–F10 ENABLED" if preferences.keyboard_compatibility else "F15–F24 ONLY")
		_add_label("Use the lower softkeys to cycle settings. Changes save immediately.", 15, "muted")
		_add_label("Native MFD keys remain active in both keyboard modes.", 14, "muted")
		_bind(captions, 0, "PALETTE", "palette")
		_bind(captions, 1, "RESOLUTION", "resolution")
		_bind(captions, 2, "KEYBOARD", "keyboard")
		_bind(captions, 7, "BACK", "home")
	elif page == "electrical":
		shell.heading.text = "MFD // ELECTRICAL SYSTEMS"
		_electrical_overview = ElectricalOverview.new(preferences.palette)
		_electrical_overview.size_flags_vertical = Control.SIZE_EXPAND_FILL
		shell.content.add_child(_electrical_overview)
		_refresh_overview()
		_bind(captions, 7, "BACK", "home")
	else:
		shell.heading.text = "MFD // STATION OVERVIEW"
		_overview = Overview.new(preferences.palette)
		_overview.size_flags_vertical = Control.SIZE_EXPAND_FILL
		shell.content.add_child(_overview)
		_refresh_overview()
		_bind(captions, 0, "ELECTRICAL", "electrical")
		_bind(captions, 6, "CONFIG", "settings")
		_bind(captions, 8, "CFG", "settings")
	shell.configure_slots(captions, preferences.keyboard_compatibility)
	_update_status()

func _refresh_overview() -> void:
	if is_instance_valid(_overview):
		_overview.refresh(station_session.state)
	if is_instance_valid(_electrical_overview):
		_electrical_overview.refresh(station_session.state.electrical.readings())

func _bind(captions: Array[String], slot: int, caption: String, action: String) -> void:
	captions[slot] = caption
	_actions[slot] = action

func _add_label(value: String, font_size: int, role: String) -> void:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Palettes.color(preferences.palette, role))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	shell.content.add_child(label)

func _add_setting(caption: String, value: String) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.y = 64
	shell.content.add_child(panel)
	var row := HBoxContainer.new()
	panel.add_child(row)
	var title := Label.new()
	title.text = caption
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	var reading := Label.new()
	reading.text = value
	reading.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	reading.add_theme_color_override("font_color", Palettes.color(preferences.palette, "text_bright"))
	reading.add_theme_font_size_override("font_size", 18)
	row.add_child(reading)

func _update_status() -> void:
	shell.status.text = " | ".join(PackedStringArray([_notice, _resolution_notice])) if not _notice.is_empty() and not _resolution_notice.is_empty() else _notice + _resolution_notice

func _apply_resolution() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_resolution_generation += 1
	var generation := _resolution_generation
	var requested: Vector2i = preferences.resolution()
	# The editor owns the embedded OS window; do not request any native
	# window geometry or mode changes, including on startup.
	if Engine.is_embedded_in_editor():
		_resolution_notice = "EDITOR EMBEDDED — RESOLUTION SAVED FOR STANDALONE"
		_update_status()
		return
	var window := get_window()
	var screen := window.current_screen
	var native_size := DisplayServer.screen_get_size(screen)
	# A native-size selection uses fullscreen so the cyberdeck edge labels align
	# to the bezel. Smaller selections are windowed; larger ones fit visibly.
	if requested == native_size:
		window.mode = Window.MODE_FULLSCREEN
		_resolution_notice = "FULLSCREEN %d × %d" % [requested.x, requested.y]
	else:
		window.mode = Window.MODE_WINDOWED
		await get_tree().process_frame
		if generation != _resolution_generation:
			return
		var usable := DisplayServer.screen_get_usable_rect(screen)
		var available := Vector2i(maxi(1, usable.size.x - 24), maxi(1, usable.size.y - 60))
		var scale := minf(1.0, minf(float(available.x) / requested.x, float(available.y) / requested.y))
		var actual := Vector2i(Vector2(requested) * scale)
		window.size = actual
		window.position = usable.position + (usable.size - window.size) / 2
		_resolution_notice = "WINDOW %d × %d" % [window.size.x, window.size.y]
		if window.size != requested:
			_resolution_notice += " (DISPLAY LIMIT)"
	_update_status()
