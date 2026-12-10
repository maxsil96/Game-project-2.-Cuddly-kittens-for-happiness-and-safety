extends "res://ui/alert_bar.gd"
## Approved B2.1 alert channel and tactile register cap. Input and reflow
## stay with AlertBar; this renderer is shared by the workshop and live shell.
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
const Console = preload("res://ui/instrumentation/console_fascia.gd")

func display_rect() -> Rect2:
	var end_x := size.x - 120.0
	if not _hits.is_empty():
		var register: Rect2 = _hits.back().rect
		end_x = register.position.x
	return Rect2(0, 1, maxf(0, end_x - 3.0), size.y - 2)

func _draw() -> void:
	Console.draw_recess(self, display_rect(), palette_id, 2.0, true)
	super._draw()

func register_draw_mode() -> int:
	var hot := _hover and _hover_key.is_empty()
	if _pressed and _pressed_key.is_empty():
		return BaseButton.DRAW_HOVER_PRESSED if hot else BaseButton.DRAW_PRESSED
	return BaseButton.DRAW_HOVER if hot else BaseButton.DRAW_NORMAL

func _draw_register(rect: Rect2, label: String, font: Font, _ink: Color, _border: Color) -> void:
	Draw.draw_compact_button(self, rect.grow(-1.0), label, palette_id, font, FONT_SIZE, register_draw_mode())

func _gui_input(event: InputEvent) -> void:
	var before := register_draw_mode()
	super._gui_input(event)
	if before != register_draw_mode():
		queue_redraw()
