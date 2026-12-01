extends RefCounted

const Palettes = preload("res://ui/palettes.gd")
const RESOLUTIONS = [Vector2i(1024, 600), Vector2i(1366, 768), Vector2i(2560, 1440)]
const FPS_LIMITS = [30, 60, 90, 120]
const DEFAULT_FPS_LIMIT := 60
const DEFAULT_PATH = "user://interface.cfg"

var palette: String = "amber"
var resolution_index: int = 0
var keyboard_compatibility: bool = true
var vsync_enabled: bool = true
var fps_limit: int = DEFAULT_FPS_LIMIT
var show_fps: bool = false
var path: String

func _init(settings_path: String = DEFAULT_PATH) -> void:
	path = settings_path

func load_settings() -> Error:
	palette = "amber"
	resolution_index = 0
	keyboard_compatibility = true
	vsync_enabled = true
	fps_limit = DEFAULT_FPS_LIMIT
	show_fps = false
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
	var saved_vsync: Variant = config.get_value("interface", "vsync_enabled", vsync_enabled)
	if saved_vsync is bool:
		vsync_enabled = saved_vsync
	var saved_limit: Variant = config.get_value("interface", "fps_limit", fps_limit)
	if saved_limit is int and saved_limit in FPS_LIMITS:
		fps_limit = saved_limit
	var saved_overlay: Variant = config.get_value("interface", "show_fps", show_fps)
	if saved_overlay is bool:
		show_fps = saved_overlay
	return OK

func save_settings() -> Error:
	var config := ConfigFile.new()
	config.set_value("interface", "palette", palette)
	config.set_value("interface", "resolution_index", resolution_index)
	config.set_value("interface", "keyboard_compatibility", keyboard_compatibility)
	config.set_value("interface", "vsync_enabled", vsync_enabled)
	config.set_value("interface", "fps_limit", fps_limit)
	config.set_value("interface", "show_fps", show_fps)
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
