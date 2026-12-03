extends RefCounted
## Capture-only layout observations. Transforms are diagnostic, not proof of
## physical framebuffer dimensions.
static func layout(item: Control) -> Dictionary:
	return {"logical_size": str(item.size), "screen_scale": str(item.get_screen_transform().get_scale().abs()),
		"viewport_transform": str(item.get_viewport_transform()),
		"global_with_canvas": str(item.get_global_transform_with_canvas()),
		"screen_transform": str(item.get_screen_transform()),
		"viewport_stretch": str(item.get_viewport().get_stretch_transform()),
		"cache_pixels": "not applicable", "omit": "none"}
