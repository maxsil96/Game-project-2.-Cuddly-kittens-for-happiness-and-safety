extends RefCounted
## Immutable assets retained by the application controller across navigation.
## Standalone instruments may own a local instance; no node references or
## script-static state. Mutable commands, animation buffers and controls stay local.
var particle_quads: Dictionary = {}
var particle_textures: Dictionary = {}
var service_hit_styles: Dictionary = {}
var service_gauge_mask: ImageTexture

# COMMS logical geometry is independent of layout and palette. Compact styles
# are palette-specific. Source-style entries retain only the current source
# and its compact copy per palette/state, not an unbounded theme history.
var comms_fitted_art: Dictionary = {}
var comms_anchors: Dictionary = {}
var comms_regions: Dictionary = {}
var comms_paths: Dictionary = {}
var comms_hatches: Dictionary = {}
var comms_styles: Dictionary = {}
var comms_source_styles: Dictionary = {}

# Immutable physical-pixel glyph masks only; no node refs, values or theme.
# Retained CanvasItem local refs protect textures still in command lists.
const DIGIT_POOL_LIMIT := 24
var comms_digit_atlases: Dictionary = {}

func compact_digit_atlas(metrics: Vector3i, bitmap_factory: Callable) -> ImageTexture:
	if not comms_digit_atlases.has(metrics):
		if comms_digit_atlases.size() >= DIGIT_POOL_LIMIT:
			comms_digit_atlases.erase(comms_digit_atlases.keys()[0])
		var bitmap: Image = bitmap_factory.call(metrics)
		comms_digit_atlases[metrics] = ImageTexture.create_from_image(bitmap)
	return comms_digit_atlases[metrics]

# Fixed Logistics MAIN paths, rails, marks, highlight edges and fitted art.
# Geometry containers are read-only; styles are bounded by palette/state.
var logistics_geometry: Dictionary = {}
var logistics_hit_styles: Dictionary = {}

# DATA native selection, scrollbar and volume skin variants; no record data or view state.
var data_styles: Dictionary = {}
var data_volume_skins: Dictionary = {}

# Only the immutable loaded-script source identity is retained across DATA
# navigation. The visible page owns each atlas; no texture/profile cache.
const DataBakeProfile = preload("res://ui/instrumentation/data_baked_profile.gd")
var _data_cartridge_hashes: Dictionary = {}
var _data_cartridge_hashes_checked := false

func _data_cartridge_source_hashes() -> Dictionary:
	if not _data_cartridge_hashes_checked:
		_data_cartridge_hashes_checked = true
		_data_cartridge_hashes = DataBakeProfile.source_hashes()
	return _data_cartridge_hashes

func acquire_data_cartridge_profile(driver: String, physical: Vector2i, palette: String, timing: Dictionary) -> Resource:
	var was_checked := _data_cartridge_hashes_checked
	var profile := DataBakeProfile.load_profile(driver, physical, palette, _data_cartridge_source_hashes, timing)
	if timing.has("hash_us"):
		timing["hash_cache_hit"] = was_checked
	return profile

# Compact profiles use independent source identities and local page ownership.
const DataCompactProfile = preload("res://ui/instrumentation/data_compact_profile.gd")
var _data_compact_hashes: Dictionary = {}
var _data_compact_hashes_checked := false

func _data_compact_source_hashes() -> Dictionary:
	if not _data_compact_hashes_checked:
		_data_compact_hashes_checked = true
		_data_compact_hashes = DataCompactProfile.source_hashes()
	return _data_compact_hashes

func acquire_data_compact_profile(driver: String, physical: Vector2i, palette: String, timing: Dictionary) -> Resource:
	var was_checked := _data_compact_hashes_checked
	var profile := DataCompactProfile.load_profile(driver, physical, palette, _data_compact_source_hashes, timing)
	if timing.has("hash_us"):
		timing["hash_cache_hit"] = was_checked
	return profile

# SAT banks share normalized per-file fingerprints in a source run. In a
# tokenized export each complete bank must independently match the manifest.
# Neither cache retains profiles, textures or mutable presentation state.
const SatIdentity = preload("res://ui/instrumentation/data_bake_identity.gd")
const SatCompact = preload("res://ui/instrumentation/sat_compact_profile.gd")
const SatStatic = preload("res://ui/instrumentation/sat_static_profile.gd")
const SatDetail = preload("res://ui/instrumentation/sat_detail_profile.gd")
var _sat_file_hashes: Dictionary = {}
var _sat_bank_hashes: Dictionary = {}

func _sat_source_hashes(bank: String, paths: Array) -> Dictionary:
	if _sat_bank_hashes.has(bank):
		return _sat_bank_hashes[bank]
	var hashes := {}
	if OS.has_feature("template"):
		hashes = SatIdentity.current(paths,bank)
	else:
		for path in paths:
			if not _sat_file_hashes.has(path):
				if not FileAccess.file_exists(path):
					_sat_bank_hashes[bank] = {}
					return {}
				_sat_file_hashes[path] = FileAccess.get_file_as_string(path).replace("\r\n","\n").sha256_text()
			hashes[path] = _sat_file_hashes[path]
	if not SatIdentity.valid_hashes(paths,hashes):
		hashes = {}
	_sat_bank_hashes[bank] = hashes
	return hashes

func acquire_sat_profile(bank: String, driver: String, physical: Vector2i, logical: Vector2, palette: String, timing: Dictionary) -> Resource:
	var checked := _sat_bank_hashes.has(bank)
	var profile: Resource
	match bank:
		"sat_compact":
			profile = SatCompact.load_profile(driver,physical,logical,palette,_sat_source_hashes.bind(bank,SatCompact.source_paths()),timing)
		"sat_static":
			profile = SatStatic.load_profile(driver,physical,logical,palette,_sat_source_hashes.bind(bank,SatStatic.source_paths()),timing)
		"sat_detail":
			profile = SatDetail.load_profile(driver,physical,logical,palette,_sat_source_hashes.bind(bank,SatDetail.source_paths()),timing)
		_:
			return null
	if timing.has("hash_us"):
		timing["hash_cache_hit"] = checked
	timing["valid"] = profile != null
	return profile

# Use actual platform font bounds when deciding whether it is safe to
# move a fixed caption past another caption. If any reordered pair may
# overlap, retain the original text order rather than change its coverage.
# All fixed captions occupy authored label/header regions, not stock,
# carriage, gauge or warning backgrounds. Dynamic readouts remain native.
static func grouped_caption_plan(source: Array, font: Font) -> Array:
	var sizes: Array = []
	var groups: Dictionary = {}
	var bounds: Array[Rect2] = []
	for i in range(source.size()):
		var entry: Array = source[i]
		var pixels: int = entry[2]
		if not groups.has(pixels):
			sizes.append(pixels)
			groups[pixels] = []
		groups[pixels].append(i)
		var extent := font.get_string_size(entry[1], HORIZONTAL_ALIGNMENT_LEFT, -1, pixels)
		var at: Vector2 = entry[0]
		bounds.append(Rect2(at - Vector2(0, font.get_ascent(pixels)), Vector2(extent.x, font.get_height(pixels))).grow(1.0))
	var order: Array = []
	for pixels in sizes:
		order.append_array(groups[pixels])
	var result: Array = []
	for i in range(order.size()):
		for j in range(i + 1, order.size()):
			if int(order[i]) > int(order[j]) and bounds[order[i]].intersects(bounds[order[j]]):
				return source.duplicate()
		result.append(source[order[i]])
	return result

