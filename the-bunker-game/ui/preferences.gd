extends RefCounted

const Palettes = preload("res://ui/palettes.gd")
const RESOLUTIONS = [Vector2i(1024, 600), Vector2i(1366, 768), Vector2i(2560, 1440)]
const DEFAULT_PATH = "user://interface.cfg"

var palette: String = "amber"
var resolution_index: int = 0
var keyboard_compatibility: bool = true
var path: String

func _init(settings_path: String = DEFAULT_PATH) -> void:
	path = settings_path

func load_settings() -> Error:
	palette = "amber"
	resolution_index = 0
	keyboard_compatibility = true
	var config := ConfigFile.new()
	var error := config.load(path)
	if error != OK:
		return error
	var saved_palette: Variant = config.get_value("interface", "palette", palette)
	if saved_palette is String and saved_palette in Palettes.IDS:
		palette = saved_palette
	var saved_resolution: Variant = config.get_value("interface", "resolution_index", resolution_index)
	if saved_resolution is int and saved_resolution >= 0 and saved_resolution < RESOLUTIONS.size():
		resolution_index = saved_resolution
	var saved_compat: Variant = config.get_value("interface", "keyboard_compatibility", keyboard_compatibility)
	if saved_compat is bool:
		keyboard_compatibility = saved_compat
	return OK

func save_settings() -> Error:
	var config := ConfigFile.new()
	config.set_value("interface", "palette", palette)
	config.set_value("interface", "resolution_index", resolution_index)
	config.set_value("interface", "keyboard_compatibility", keyboard_compatibility)
	return config.save(path)

func cycle_palette() -> void:
	palette = Palettes.IDS[(Palettes.IDS.find(palette) + 1) % Palettes.IDS.size()]

func cycle_resolution() -> void:
	resolution_index = (resolution_index + 1) % RESOLUTIONS.size()

func resolution() -> Vector2i:
	return RESOLUTIONS[resolution_index]

func resolution_caption() -> String:
	var dimensions := resolution()
	return "%d × %d" % [dimensions.x, dimensions.y]
