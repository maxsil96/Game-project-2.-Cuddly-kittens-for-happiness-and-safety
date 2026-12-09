extends Button
## Presentation-only compact cap for instruments with an existing command
## dispatcher. No extra command signal, binding, or toggle ownership.
const P = preload("res://ui/palettes.gd")
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
static var _empty_style := StyleBoxEmpty.new()

var palette_id := "phosphor":
	set(value):
		if palette_id != value:
			palette_id = value
			queue_redraw()
var lamp := false:
	set(value):
		if lamp != value:
			lamp = value
			queue_redraw()
var indicator_on := false:
	set(value):
		if indicator_on != value:
			indicator_on = value
			queue_redraw()

func _ready() -> void:
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		add_theme_stylebox_override(state, _empty_style)
	for role in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_disabled_color", "font_focus_color"]:
		add_theme_color_override(role, Color.TRANSPARENT)
	clip_text = true
	resized.connect(queue_redraw)
	mouse_entered.connect(queue_redraw)
	mouse_exited.connect(queue_redraw)
	button_down.connect(queue_redraw)
	button_up.connect(queue_redraw)
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)

func _draw() -> void:
	_paint(get_draw_mode())

func _paint(mode: int) -> void:
	Draw.draw_button(self, Rect2(Vector2.ZERO, size), text, palette_id, P.technical_font(), get_theme_font_size("font_size"), mode, lamp, indicator_on, has_focus(), Transform2D.IDENTITY, true)
