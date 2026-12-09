extends "res://ui/command_button.gd"
## Native command control using the shared tactile cap. Bind commands through
## CommandButton; lamp state is supplied by the owning observed equipment.
const P = preload("res://ui/palettes.gd")
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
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
	# One immutable empty style per control, shared by its state overrides.
	var empty := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		add_theme_stylebox_override(state, empty)
	resized.connect(queue_redraw)
	for role in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_disabled_color", "font_focus_color"]:
		add_theme_color_override(role, Color.TRANSPARENT)
	mouse_entered.connect(queue_redraw)
	mouse_exited.connect(queue_redraw)
	button_down.connect(queue_redraw)
	button_up.connect(queue_redraw)
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)
	toggled.connect(func(_on: bool) -> void: queue_redraw())


func _draw() -> void:
	_paint(get_draw_mode(), indicator_on, has_focus())

func _paint(mode: int, lamp_on: bool, focused: bool) -> void:
	Draw.draw_button(self, Rect2(Vector2.ZERO, size), text, palette_id, P.technical_font(), get_theme_font_size("font_size"), mode, lamp, lamp_on, focused)
