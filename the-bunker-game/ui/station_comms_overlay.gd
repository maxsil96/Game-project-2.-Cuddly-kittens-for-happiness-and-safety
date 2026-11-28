extends Control
## Logical external link status, independent of station artwork.
## A gap means loss of end-to-end connectivity, not a localized hardware fault.
const Palettes = preload("res://ui/palettes.gd")
const State = preload("res://simulation/station_state.gd")

var palette_id := "amber"
var start_point := Vector2.ZERO
var link_status: int = State.Status.NO_TELEMETRY

func set_link_status(value: int) -> void:
	if link_status != value:
		link_status = value
		queue_redraw()

func _draw() -> void:
	var ink := Palettes.color(palette_id, "muted")
	var bg := Palettes.color(palette_id, "background")
	var label := "LINK UNKNOWN"
	match link_status:
		State.Status.NOMINAL:
			ink = Palettes.color(palette_id, "accent")
			label = "LINK NOMINAL"
		State.Status.FAULT:
			ink = Palettes.color(palette_id, "warning")
			label = "LINK LOST"
	var font := get_theme_default_font()
	var y := start_point.y
	var from := start_point + Vector2(4, 0)
	var to := Vector2(320, y)
	# An abstract network endpoint, aligned with the antenna terminal.
	if link_status == State.Status.NOMINAL:
		draw_line(from, to, ink, 1.5, true)
	elif link_status == State.Status.FAULT:
		var middle := (from + to) * 0.5
		_dashes(from, middle - Vector2(11, 0), ink)
		_dashes(middle + Vector2(11, 0), to, ink)
		draw_line(middle + Vector2(-5, -5), middle + Vector2(5, 5), ink, 2, true)
		draw_line(middle + Vector2(-5, 5), middle + Vector2(5, -5), ink, 2, true)
	else:
		_dashes(from, to, ink)
	# Keep endpoint marks above the route; no static status color in the asset.
	draw_rect(Rect2(start_point - Vector2(4, 4), Vector2(8, 8)), bg)
	draw_rect(Rect2(start_point - Vector2(4, 4), Vector2(8, 8)), ink, false, 1.5)
	var network := Rect2(320, y - 12, 24, 24)
	draw_rect(network, bg)
	draw_rect(network, ink, false, 1.5)
	for row in range(3):
		var line_y := y - 6 + row * 6
		draw_line(Vector2(325, line_y), Vector2(339, line_y), ink, 1)
	# Align the network caption and its status below the remote endpoint,
	# outside the station artwork. No claim about where the failure occurred.
	draw_string(font, Vector2(246, y + 31), "EXTERNAL NETWORK", HORIZONTAL_ALIGNMENT_CENTER, 172, 11, Palettes.color(palette_id, "muted"))
	draw_string(font, Vector2(246, y + 53), label, HORIZONTAL_ALIGNMENT_CENTER, 172, 15, ink)
	draw_string(font, Vector2(246, y + 70), "END-TO-END STATUS", HORIZONTAL_ALIGNMENT_CENTER, 172, 10, Palettes.color(palette_id, "muted"))

func _dashes(from: Vector2, to: Vector2, ink: Color) -> void:
	var x := from.x
	while x < to.x:
		draw_line(Vector2(x, from.y), Vector2(minf(x + 6.0, to.x), from.y), ink, 1.5, true)
		x += 11.0
