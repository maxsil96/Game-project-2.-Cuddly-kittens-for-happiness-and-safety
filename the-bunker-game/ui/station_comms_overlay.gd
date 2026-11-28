extends Control
## Logical external link status, independent of station artwork.
## The broken route represents end-to-end failure, not its physical location.
const Palettes = preload("res://ui/palettes.gd")
const State = preload("res://simulation/station_state.gd")

var palette_id := "amber"
var start_point := Vector2.ZERO
var link_status: int = State.Status.NO_TELEMETRY
var fault_bright := true

func set_link_status(value: int) -> void:
	if link_status != value:
		link_status = value
		queue_redraw()

func set_fault_bright(value: bool) -> void:
	if fault_bright != value:
		fault_bright = value
		if link_status == State.Status.FAULT:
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
	var bend := Vector2(332, y)
	var terminal := Vector2(332, y + 36)
	var center := terminal + Vector2(0, 16)
	# Keep the line above the artwork; turn down outside the asset bounds.
	match link_status:
		State.Status.NOMINAL:
			draw_line(from, bend, ink, 1.5, true)
			draw_line(bend, terminal, ink, 1.5, true)
		State.Status.FAULT:
			var broken_start := Vector2(222, y)
			var cross := Vector2(277, y)
			draw_line(from, broken_start, ink, 1.5, true)
			if fault_bright:
				_dashes(broken_start, cross - Vector2(11, 0), ink)
				_dashes(cross + Vector2(11, 0), bend, ink)
				_dashes(bend, terminal, ink)
				draw_line(cross + Vector2(-5, -5), cross + Vector2(5, 5), ink, 2, true)
				draw_line(cross + Vector2(-5, 5), cross + Vector2(5, -5), ink, 2, true)
		_:
			_dashes(from, bend, ink)
			_dashes(bend, terminal, ink)
	# Station terminal and abstract remote network stay steady.
	draw_rect(Rect2(start_point - Vector2(4, 4), Vector2(8, 8)), bg)
	draw_rect(Rect2(start_point - Vector2(4, 4), Vector2(8, 8)), ink, false, 1.5)
	var diamond := PackedVector2Array([terminal, center + Vector2(28, 0),
		center + Vector2(0, 16), center - Vector2(28, 0), terminal])
	draw_polyline(diamond, ink, 1.5, true)
	draw_rect(Rect2(center - Vector2(4, 4), Vector2(8, 8)), ink, false, 1)
	draw_string(font, Vector2(246, center.y + 34), "EXTERNAL NETWORK", HORIZONTAL_ALIGNMENT_CENTER, 172, 11, Palettes.color(palette_id, "muted"))
	draw_string(font, Vector2(246, center.y + 56), label, HORIZONTAL_ALIGNMENT_CENTER, 172, 15, ink)
	draw_string(font, Vector2(246, center.y + 73), "END-TO-END STATUS", HORIZONTAL_ALIGNMENT_CENTER, 172, 10, Palettes.color(palette_id, "muted"))

func _dashes(from: Vector2, to: Vector2, ink: Color) -> void:
	var length := from.distance_to(to)
	if length <= 0.0:
		return
	var direction := (to - from) / length
	var offset := 0.0
	while offset < length:
		draw_line(from + direction * offset, from + direction * minf(offset + 6.0, length), ink, 1.5, true)
		offset += 11.0
