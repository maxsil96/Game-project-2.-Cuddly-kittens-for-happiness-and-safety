extends "res://ui/instrumentation/instrument_softkey.gd"
## Developer-only harness; production never instantiates this subclass.
enum Path { SKIN_ONLY, NATIVE_FULL, ATLAS_SKIN, ATLAS_FULL, LEGACY_FULL }
var paint_path := Path.SKIN_ONLY
var atlas: Texture2D
var region := Rect2()
var destination := Rect2()

func _paint_skin(extent: Vector2, active: bool, down: bool, highlighted: bool) -> void:
	if paint_path == Path.LEGACY_FULL and atlas != null:
		draw_texture_rect_region(atlas, destination, region, Color.WHITE, false, true)
	elif paint_path in [Path.SKIN_ONLY, Path.NATIVE_FULL]:
		super._paint_skin(extent, active, down, highlighted)

func _paint_foreground(extent: Vector2, active: bool, down: bool) -> void:
	if paint_path in [Path.NATIVE_FULL, Path.ATLAS_FULL, Path.LEGACY_FULL]:
		super._paint_foreground(extent, active, down)
