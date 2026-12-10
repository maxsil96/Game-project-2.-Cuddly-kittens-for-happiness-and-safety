extends "res://ui/maintenance_toggle.gd"
## Approved compact maintenance cap. Retains the base control command guard.
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")

func lamp_on() -> bool:
	return available and engaged

func _draw() -> void:
	var rect := Rect2(1, 2, size.x - 2, size.y - 4)
	var mode := BaseButton.DRAW_NORMAL
	if not available:
		mode = BaseButton.DRAW_DISABLED
	elif _held:
		mode = BaseButton.DRAW_HOVER_PRESSED if _hover else BaseButton.DRAW_PRESSED
	elif _hover:
		mode = BaseButton.DRAW_HOVER
	Draw.draw_compact_button(self, rect, "MAINTENANCE", palette_id, get_theme_default_font(), 10, mode, "MODE", true, lamp_on(), 6.0)
	# Keep the maintenance motif in narrow mounting shoulders, not on the cap.
	if rect.size.x >= 32 and rect.size.y >= 28:
		Style.striped_cap(self, Rect2(rect.position + Vector2(2, 2), Vector2(5, rect.size.y - 4)), palette_id, available, Style.CapEdge.RIGHT)
		Style.striped_cap(self, Rect2(rect.end.x - 7, rect.position.y + 2, 5, rect.size.y - 4), palette_id, available, Style.CapEdge.LEFT)
