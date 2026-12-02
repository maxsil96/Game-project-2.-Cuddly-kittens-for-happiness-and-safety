extends "res://ui/command_button.gd"
## Draws a dedicated station command tile while retaining BaseButton input behavior.
const Palettes = preload("res://ui/palettes.gd")

var palette_id := "amber"
var command := ""
var key_hint := ""
var vertical := false
var flashing := false
var subsystem_active := false
var detail := ""

func set_detail(value: String) -> void:
	if detail != value:
		detail = value
		queue_redraw()

func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	resized.connect(queue_redraw)
	mouse_entered.connect(queue_redraw)
	mouse_exited.connect(queue_redraw)
	button_down.connect(queue_redraw)
	button_up.connect(queue_redraw)
	for style_name in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		add_theme_stylebox_override(style_name, StyleBoxEmpty.new())

func configure(caption: String, hint: String, native_hint: String) -> void:
	command = caption
	key_hint = hint
	disabled = command.is_empty()
	tooltip_text = command + " / " + native_hint if not disabled else ""
	queue_redraw()

func _draw() -> void:
	var extent := size
	if vertical:
		draw_set_transform(Vector2(0, size.y), -PI / 2)
		extent = Vector2(size.y, size.x)
	var font := get_theme_default_font()
	var active := not disabled
	var down := active and (flashing or get_draw_mode() == BaseButton.DRAW_PRESSED or get_draw_mode() == BaseButton.DRAW_HOVER_PRESSED)
	var hover := active and get_draw_mode() == BaseButton.DRAW_HOVER
	var bright := Palettes.color(palette_id, "text_bright")
	var accent := Palettes.color(palette_id, "accent")
	var muted := Palettes.color(palette_id, "muted")
	var border := Palettes.color(palette_id, "border")
	var fill := Palettes.color(palette_id, "background")
	if down:
		fill = bright
	elif hover or subsystem_active:
		fill = Palettes.color(palette_id, "panel_alt")
	var fg := Palettes.color(palette_id, "background") if down else bright
	var edge := accent if active else border
	draw_rect(Rect2(Vector2(0.5, 0.5), extent - Vector2.ONE), fill)
	draw_rect(Rect2(Vector2(0.5, 0.5), extent - Vector2.ONE), edge, false, 1.0)
	if vertical:
		# Narrow physical rail: single compact rotated caption.
		var label := command + " " + key_hint if active else key_hint
		var ink := fg if active else muted
		draw_string(font, Vector2(3, 15), label, HORIZONTAL_ALIGNMENT_CENTER, extent.x - 6, 10, ink)
		if active:
			draw_line(Vector2(4, extent.y - 3), Vector2(extent.x - 4, extent.y - 3), fg if down else accent, 2)
	else:
		# Compact two-tier tile: keep text separate from the physical key hint.
		var hint_size := 10
		var command_size := 14
		var hint_baseline := 3.0 + font.get_ascent(hint_size)
		draw_string(font, Vector2(7, hint_baseline), key_hint, HORIZONTAL_ALIGNMENT_LEFT, -1, hint_size, fg if down else muted)
		if active:
			if detail.is_empty():
				draw_rect(Rect2(extent.x - 15, 5, 8, 4), fg if down else accent)
			else:
				draw_string(font, Vector2(32, hint_baseline), detail, HORIZONTAL_ALIGNMENT_RIGHT, maxf(0, extent.x - 39), hint_size, fg if down else accent)
			# Align the command's full font metrics above the lower feedback line.
			var baseline := extent.y - 6.0 - font.get_descent(command_size)
			draw_string(font, Vector2(4, baseline), command, HORIZONTAL_ALIGNMENT_CENTER, extent.x - 8, command_size, fg)
			draw_line(Vector2(7, extent.y - 3), Vector2(extent.x - 7, extent.y - 3), fg if down else accent, 3 if subsystem_active else 2)
			if subsystem_active:
				draw_line(Vector2(2, 2), Vector2(extent.x - 2, 2), fg if down else accent, 2)
		else:
			var cy := extent.y - 6.0 - font.get_height(command_size) * 0.5
			draw_line(Vector2(extent.x * 0.5 - 8, cy), Vector2(extent.x * 0.5 + 8, cy), border, 1)
	draw_set_transform(Vector2.ZERO)
