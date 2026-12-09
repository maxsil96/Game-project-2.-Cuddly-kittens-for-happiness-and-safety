extends Button
## Presentation-only compact cap for instruments with an existing command
## dispatcher. No extra command signal, binding, or toggle ownership.
const P = preload("res://ui/palettes.gd")
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
static var _empty_style := StyleBoxEmpty.new()
signal appearance_changed
var external_paint := false
var prepared_individual := false
var _last_external_mode := -1
var paint_probe := false
var paint_calls := 0
var paint_us := 0

var palette_id := "phosphor":
	set(value):
		if palette_id != value:
			palette_id = value
			refresh_appearance()
var lamp := false:
	set(value):
		if lamp != value:
			lamp = value
			refresh_appearance()
var indicator_on := false:
	set(value):
		if indicator_on != value:
			indicator_on = value
			refresh_appearance()

func _ready() -> void:
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		add_theme_stylebox_override(state, _empty_style)
	for role in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_disabled_color", "font_focus_color"]:
		add_theme_color_override(role, Color.TRANSPARENT)
	clip_text = true
	item_rect_changed.connect(refresh_appearance)
	visibility_changed.connect(refresh_appearance)
	theme_changed.connect(refresh_appearance)
	mouse_entered.connect(refresh_appearance)
	mouse_exited.connect(refresh_appearance)
	button_down.connect(refresh_appearance)
	button_up.connect(refresh_appearance)
	focus_entered.connect(refresh_appearance)
	focus_exited.connect(refresh_appearance)

func refresh_appearance() -> void:
	queue_redraw()
	appearance_changed.emit()

# An owning instrument may paint a disjoint authored bank instead of the
# individual cap. Native geometry, text, disabled state and input remain.
func set_external_paint(enabled: bool) -> void:
	if external_paint == enabled:
		return
	external_paint = enabled
	_last_external_mode = -1
	self_modulate = Color(1,1,1,0) if enabled else Color.WHITE
	refresh_appearance()

func set_prepared_individual(enabled: bool) -> void:
	if prepared_individual == enabled:
		return
	prepared_individual = enabled
	set_notify_transform(enabled)
	queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and prepared_individual and is_inside_tree():
		queue_redraw()

func _draw() -> void:
	var mode := int(get_draw_mode())
	if external_paint:
		# Covers engine-driven draw-mode changes in addition to the explicit
		# event notifications. No polling and no recursive redraw loop.
		if mode != _last_external_mode:
			_last_external_mode = mode
			appearance_changed.emit()
		return
	var started := Time.get_ticks_usec() if paint_probe else 0
	_paint(mode)
	if paint_probe:
		paint_calls += 1
		paint_us += Time.get_ticks_usec()-started

func _paint(mode: int) -> void:
	if prepared_individual:
		var plan := Draw.compact_button_plan(Rect2(Vector2.ZERO,size),text,palette_id,P.technical_font(),get_theme_font_size("font_size"),mode,lamp,indicator_on,has_focus())
		if not plan.is_empty():
			Draw.draw_compact_bank(self,[plan],P.technical_font(),true)
		return
	Draw.draw_button(self, Rect2(Vector2.ZERO, size), text, palette_id, P.technical_font(), get_theme_font_size("font_size"), mode, lamp, indicator_on, has_focus(), Transform2D.IDENTITY, true)
