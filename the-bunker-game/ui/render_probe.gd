extends RefCounted
## Temporary opt-in rendering isolation. Full mode returns the existing array
## unchanged. Filtered arrays share read-only entries and preserve draw order.
const MODES := ["none", "strokes", "shapes", "textures", "overlay", "effects", "geometry"]

static func geometry_for(commands: Array, omit: String) -> Array:
	if omit == "geometry":
		return []
	if omit not in ["strokes", "shapes", "textures"]:
		return commands
	var result: Array = []
	for command in commands:
		var kind: String = command[0]
		var stroke := kind in ["line", "arc", "polyline"] or (kind == "rect" and not bool(command[3]))
		var shape := kind in ["circle", "polygon"] or (kind == "rect" and bool(command[3]))
		if (omit == "strokes" and stroke) or (omit == "shapes" and shape) or (omit == "textures" and kind == "texture"):
			continue
		result.append(command)
	return result

static func layout(item: Control, cache_pixels: String, omit: String, geometry: Array) -> Dictionary:
	return {"logical_size": str(item.size), "screen_scale": str(item.get_screen_transform().get_scale().abs()),
		"viewport_transform": str(item.get_viewport_transform()),
		"global_with_canvas": str(item.get_global_transform_with_canvas()),
		"screen_transform": str(item.get_screen_transform()),
		"viewport_stretch": str(item.get_viewport().get_stretch_transform()),
		"cache_pixels": cache_pixels, "omit": omit,
		"geometry_replay_entries": geometry_for(geometry, omit).size()}
