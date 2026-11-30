extends VBoxContainer
## Application presentation only. The controller owns preferences, session
## timing, confirmation state and navigation.
signal setting_requested(kind: String, value: Variant)
signal action_requested(action: String)

const Palettes = preload("res://ui/palettes.gd")
const Preferences = preload("res://ui/preferences.gd")
var palette_id: String
var _resolution_index: int
var _keyboard_compatibility: bool
var _time_rate: int
var _confirming_quit: bool

func _init(palette: String, resolution_index: int, keyboard_compatibility: bool, time_rate: int, confirming_quit: bool = false) -> void:
	palette_id = palette
	_resolution_index = resolution_index
	_keyboard_compatibility = keyboard_compatibility
	_time_rate = time_rate
	_confirming_quit = confirming_quit

func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 12)
	if _confirming_quit:
		_build_quit()
	else:
		_build_configuration()

func _label(caption: String, font_size: int, role: String) -> void:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Palettes.color(palette_id, role))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(label)

func _button(parent: Control, caption: String, callback: Callable, selected: bool = false) -> void:
	var button := Button.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size.y = 34
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if selected:
		button.add_theme_stylebox_override("normal", Palettes.style(palette_id, "active_bg", "accent"))
	button.pressed.connect(callback)
	parent.add_child(button)

func _setting(parent: Control, caption: String, kind: String, value: Variant, selected: bool) -> void:
	_button(parent, caption, func() -> void: setting_requested.emit(kind, value), selected)

func _action(parent: Control, caption: String, action: String) -> void:
	_button(parent, caption, func() -> void: action_requested.emit(action))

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
	_label("SIMULATION PAUSED // Changes to interface preferences save immediately.", 14, "accent")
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
	var speed_row := _row("SIMULATION SPEED")
	_setting(speed_row, "1×", "time_rate", 1, _time_rate == 1)
	_setting(speed_row, "5×", "time_rate", 5, _time_rate == 5)
	_label("Native MFD keys remain enabled. Selected simulation speed takes effect when leaving CONFIG.", 13, "muted")
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(spacer)
	var actions := HBoxContainer.new()
	add_child(actions)
	_action(actions, "EXIT CONFIG / MAIN", "exit")
	_action(actions, "QUIT GAME", "quit")

func _build_quit() -> void:
	_label("QUIT GAME?", 25, "text_bright")
	_label("The current session will end. Unsaved progress will be lost.", 16, "warning")
	_label("Simulation remains paused until you leave CONFIG.", 14, "muted")
	var row := HBoxContainer.new()
	add_child(row)
	_action(row, "CANCEL", "cancel_quit")
	_action(row, "CONFIRM QUIT", "confirm_quit")
