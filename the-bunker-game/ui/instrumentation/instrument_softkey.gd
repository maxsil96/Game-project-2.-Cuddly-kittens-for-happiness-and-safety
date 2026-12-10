extends "res://ui/mfd_softkey.gd"
## Shared tactile MFD renderer used by the production shell and visual workshop.
func _draw() -> void:
	var extent := size
	if vertical:
		draw_set_transform(Vector2(0, size.y), -PI / 2)
		extent = Vector2(size.y, size.x)
	var active := not disabled
	var down := active and (flashing or get_draw_mode() == BaseButton.DRAW_PRESSED or get_draw_mode() == BaseButton.DRAW_HOVER_PRESSED)
	var hover := active and get_draw_mode() == BaseButton.DRAW_HOVER
	_paint_skin(extent, active, down, hover or subsystem_active)
	_paint_foreground(extent, active, down)
	draw_set_transform(Vector2.ZERO)

# Keep the original ordered physical construction and the live foreground
# independently callable for the developer-only offline bake experiment.
func _paint_skin(extent: Vector2, active: bool, down: bool, highlighted: bool) -> void:
	var bg := Palettes.color(palette_id, "background")
	var border := Palettes.color(palette_id, "border")
	var light := Palettes.color(palette_id, "border_bright")
	var dark := bg.darkened(0.55)
	var face := Palettes.color(palette_id, "panel_alt" if active else "panel")
	if highlighted:
		face = Palettes.color(palette_id, "active_bg")
	if down:
		face = face.lerp(bg, 0.14)
	var outer := Rect2(Vector2(0.5, 0.5), extent - Vector2.ONE)
	var cap := outer.grow(-2.0)
	if down:
		cap.position.y += 1.0
		cap.size.y -= 1.0
	draw_rect(outer, bg)
	draw_rect(outer, border, false)
	draw_rect(cap, face)
	var top := dark if down else light
	var bottom := light if down else dark
	if not active:
		top = border
		bottom = border
	if vertical:
		# Approved side key: former C, flush cap with recessed light channel.
		draw_rect(cap, border if not active else light, false)
		draw_line(Vector2(cap.position.x + 1, cap.position.y + 1), Vector2(cap.end.x - 1, cap.position.y + 1), dark if down else light)
		draw_rect(Rect2(cap.position, Vector2(2, cap.size.y)), border)
		draw_rect(Rect2(Vector2(cap.end.x - 2, cap.position.y), Vector2(2, cap.size.y)), border)
	else:
		# Approved horizontal key: cartridge with inset indicator, no lower light channel.
		draw_rect(cap, border)
		cap = cap.grow(-2.0)
		draw_rect(cap, face)
		_edges(cap, top, bottom, 1.0)
		draw_rect(cap.grow(-1.0), face.lerp(border, 0.35), false)

func _paint_foreground(extent: Vector2, active: bool, down: bool) -> void:
	var bg := Palettes.color(palette_id, "background")
	var border := Palettes.color(palette_id, "border")
	var light := Palettes.color(palette_id, "border_bright")
	var dark := bg.darkened(0.55)
	var accent := Palettes.color(palette_id, "accent")
	var bright := Palettes.color(palette_id, "text_bright")
	var muted := Palettes.color(palette_id, "muted")
	var font := get_theme_default_font()
	var ink := bright if active else muted
	var y_shift := 1.0 if down else 0.0
	if vertical:
		var legend := command + " " + key_hint if active else key_hint
		draw_string(font, Vector2(3, 14 + y_shift), legend, HORIZONTAL_ALIGNMENT_CENTER, extent.x - 6, 10, ink)
		if active:
			var channel := Rect2(6, extent.y - 5, extent.x - 12, 4)
			draw_rect(channel, dark)
			draw_line(Vector2(8, extent.y - 3), Vector2(extent.x - 8, extent.y - 3), accent if down else light, 1.0)
			if down:
				draw_line(Vector2(8, extent.y - 4), Vector2(extent.x - 8, extent.y - 4), accent, 1.0)
	else:
		var hint_baseline := 3.0 + font.get_ascent(10)
		draw_string(font, Vector2(7, hint_baseline + y_shift), key_hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, muted)
		if active:
			if detail.is_empty():
				var lamp := Rect2(extent.x - 21, 7 + y_shift, 12, 4)
				draw_rect(lamp.grow(1.0), dark)
				draw_rect(lamp, accent if subsystem_active or down else border)
				if subsystem_active or down:
					draw_line(lamp.position + Vector2(1, 0), Vector2(lamp.end.x - 1, lamp.position.y), accent.lightened(0.35))
			else:
				draw_string(font, Vector2(32, hint_baseline + y_shift), detail, HORIZONTAL_ALIGNMENT_RIGHT, maxf(0, extent.x - 41), 10, accent)
			var baseline := extent.y - 7.0 - font.get_descent(14) + y_shift
			draw_string(font, Vector2(5, baseline), command, HORIZONTAL_ALIGNMENT_CENTER, extent.x - 10, 14, ink)
			if subsystem_active:
				# Approved centered end lights, 10 logical px tall and 2 px wide.
				var cy := extent.y * 0.5
				for x in [2.0, extent.x - 2.0]:
					draw_line(Vector2(x, cy - 5.0), Vector2(x, cy + 5.0), accent, 2.0)
		else:
			var cy := extent.y - 6.0 - font.get_height(14) * 0.5
			draw_line(Vector2(extent.x * 0.5 - 8, cy), Vector2(extent.x * 0.5 + 8, cy), border)

func _edges(rect: Rect2, top: Color, bottom: Color, width: float) -> void:
	draw_line(rect.position, Vector2(rect.end.x, rect.position.y), top, width)
	draw_line(rect.position, Vector2(rect.position.x, rect.end.y), top, width)
	draw_line(Vector2(rect.position.x, rect.end.y), rect.end, bottom, width)
	draw_line(Vector2(rect.end.x, rect.position.y), rect.end, bottom, width)
