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

# Immutable physical-pixel glyph masks and G9 palette-composed glyphs only;
# no node refs, readout values or mutable theme state.
# Retained CanvasItem local refs protect textures still in command lists.
const DIGIT_POOL_LIMIT := 24
var comms_digit_atlases: Dictionary = {}

func compact_digit_atlas(metrics: Vector3i, bitmap_factory: Callable, palette_id: String = "") -> ImageTexture:
	# Keep the original metric key for white masks. A palette variant is
	# separate, bounded by the same pool; the factory binds its palette.
	var key: Variant = metrics if palette_id.is_empty() else "%s:%s" % [metrics,palette_id]
	if not comms_digit_atlases.has(key):
		if comms_digit_atlases.size() >= DIGIT_POOL_LIMIT:
			comms_digit_atlases.erase(comms_digit_atlases.keys()[0])
		var bitmap: Image = bitmap_factory.call(metrics)
		comms_digit_atlases[key] = ImageTexture.create_from_image(bitmap)
	return comms_digit_atlases[key]

# Fixed Logistics MAIN paths, rails, marks, highlight edges and fitted art.
# Geometry containers are read-only; styles are bounded by palette/state.
var logistics_geometry: Dictionary = {}
var logistics_hit_styles: Dictionary = {}

# DATA native selection and scrollbar style variants; no record data or view state.
var data_styles: Dictionary = {}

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

