extends "res://ui/instrumentation/instrument_softkey.gd"
## Developer-only harness; production never instantiates this subclass.
enum Path { SKIN_ONLY, NATIVE_FULL, ATLAS_FULL }
var paint_path := Path.SKIN_ONLY
var atlas: Texture2D
var region := Rect2()
var destination := Rect2()

func _paint_skin(extent: Vector2, active: bool, down: bool, highlighted: bool) -> void:
	if paint_path == Path.ATLAS_FULL and atlas != null:
		draw_texture_rect_region(atlas, destination, region, Color.WHITE, false, true)
	else:
		super._paint_skin(extent, active, down, highlighted)

func _paint_foreground(extent: Vector2, active: bool, down: bool) -> void:
	if paint_path != Path.SKIN_ONLY:
		super._paint_foreground(extent, active, down)
