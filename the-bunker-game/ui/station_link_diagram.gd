extends Control
## Symbolic communications diagram, not a floor plan or physical routing map.
const Palettes = preload("res://ui/palettes.gd")
const State = preload("res://simulation/station_state.gd")
var palette_id := "amber"
var link_status: int = State.Status.NO_TELEMETRY

func _ready() -> void:
	resized.connect(queue_redraw)

func set_link_status(value: int) -> void:
	if link_status != value:
		link_status = value
		queue_redraw()

func _draw() -> void:
	var scale_factor := minf(size.x / 420.0, size.y / 260.0)
	if scale_factor <= 0.0:
		return
	var offset := (size - Vector2(420, 260) * scale_factor) * 0.5
	draw_set_transform(offset, 0.0, Vector2.ONE * scale_factor)
	var ink := Palettes.color(palette_id, "text_bright")
	var frame := Palettes.color(palette_id, "border")
	var accent := Palettes.color(palette_id, "accent")
	var dim := Palettes.color(palette_id, "muted")
	var fault := Palettes.color(palette_id, "warning")
	var link_ink := dim
	var font := get_theme_default_font()
	# Minimal registration grid, confined to the diagram.
	for x in range(20, 420, 20):
		for y in range(20, 240, 20):
			draw_rect(Rect2(x, y, 1, 1), frame)
	# Original symbolic isometric outline of the predominantly above-ground station.
	# It represents the installation as a whole; no internal geometry is asserted.
	var front := PackedVector2Array([Vector2(48, 105), Vector2(150, 137), Vector2(150, 200), Vector2(48, 168), Vector2(48, 105)])
	var roof := PackedVector2Array([Vector2(48, 105), Vector2(106, 67), Vector2(208, 99), Vector2(150, 137), Vector2(48, 105)])
	var side := PackedVector2Array([Vector2(150, 137), Vector2(208, 99), Vector2(208, 162), Vector2(150, 200)])
	for outline in [front, roof, side]:
		draw_polyline(outline, ink, 1.6, true)
	for i in range(1, 6):
		var t := float(i) / 6.0
		draw_line(Vector2(48, 105).lerp(Vector2(150, 137), t), Vector2(48, 168).lerp(Vector2(150, 200), t), frame, 1, true)
	for i in range(1, 4):
		var t := float(i) / 4.0
		draw_line(Vector2(150, 137).lerp(Vector2(208, 99), t), Vector2(150, 200).lerp(Vector2(208, 162), t), frame, 1, true)
	draw_line(Vector2(106, 67), Vector2(106, 44), ink, 1.5, true)
	draw_line(Vector2(94, 48), Vector2(118, 48), ink, 1.5, true)
	draw_rect(Rect2(102, 40, 8, 8), accent, false, 1.5)
	# The link reflects only the modeled external communications state.
	var status_text := "UNKNOWN"
	match link_status:
		State.Status.NOMINAL:
			link_ink = accent
			status_text = "LINK NOMINAL"
		State.Status.FAULT:
			link_ink = fault
			status_text = "LINK LOST"
	draw_line(Vector2(110, 44), Vector2(244, 44), link_ink, 1.5, true)
	if link_status == State.Status.NOMINAL:
		draw_line(Vector2(244, 44), Vector2(348, 44), link_ink, 1.5, true)
	else:
		for x in range(244, 348, 13):
			draw_line(Vector2(x, 44), Vector2(mini(x + 6, 348), 44), link_ink, 1.5)
		if link_status == State.Status.FAULT:
			draw_line(Vector2(269, 37), Vector2(283, 51), fault, 2)
			draw_line(Vector2(283, 37), Vector2(269, 51), fault, 2)
	draw_line(Vector2(348, 44), Vector2(348, 73), link_ink, 1.5, true)
	var node := PackedVector2Array([Vector2(348, 73), Vector2(376, 89), Vector2(348, 105), Vector2(320, 89), Vector2(348, 73)])
	draw_polyline(node, link_ink, 1.5, true)
	draw_rect(Rect2(344, 85, 8, 8), link_ink, false, 1)
	draw_string(font, Vector2(222, 27), "EXTERNAL COMMS", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, dim)
	draw_string(font, Vector2(245, 123), status_text, HORIZONTAL_ALIGNMENT_CENTER, 160, 15, link_ink)
	draw_string(font, Vector2(24, 224), State.STATION_NAME, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, ink)
	draw_string(font, Vector2(24, 243), "INSTALLATION SYMBOL / NOT TO SCALE", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, dim)
	draw_set_transform(Vector2.ZERO)
