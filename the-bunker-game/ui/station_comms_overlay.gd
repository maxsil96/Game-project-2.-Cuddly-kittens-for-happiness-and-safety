extends Control
## Logical external link status, independent of station artwork.
## The broken route represents end-to-end failure, not its physical location.
const Palettes = preload("res://ui/palettes.gd")
const State = preload("res://simulation/station_state.gd")

var palette_id := "amber"
var start_point := Vector2.ZERO
var link_status: int = State.Status.NO_TELEMETRY
var fault_intensity := 1.0
var label_intensity := 1.0
var outage_text := ""
var relay_verified := false

# Preserve the existing minute-resolution station outage observation.
# Only visible text changes invalidate this part of the overlay.
func set_fault_details(outage_seconds: int, verified: bool) -> void:
	var next := ""
	if outage_seconds >= 0:
		var days := floori(float(outage_seconds) / 86400.0)
		var hours := floori(float(outage_seconds % 86400) / 3600.0)
		var minutes := floori(float(outage_seconds % 3600) / 60.0)
		next = "%02d D %02d H %02d M" % [days, hours, minutes]
	if next != outage_text or verified != relay_verified:
		outage_text = next
		relay_verified = verified
		queue_redraw()

func set_link_status(value: int) -> void:
	if link_status != value:
		link_status = value
		queue_redraw()

func set_fault_intensity(route_value: float, label_value: float) -> void:
	if not is_equal_approx(fault_intensity, route_value) or not is_equal_approx(label_intensity, label_value):
		fault_intensity = route_value
		label_intensity = label_value
		if link_status == State.Status.FAULT:
			queue_redraw()

# Only the lost-link label pulses. Keep the outage duration, endpoint
# and auxiliary relay annotation continuously legible.
func link_label_color(ink: Color) -> Color:
	return Color(ink, label_intensity) if link_status == State.Status.FAULT else ink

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
			# Draw a faint wider halo, then the sharp phosphor trace.
			var glow := Color(ink, 0.12 * fault_intensity)
			var trace := Color(ink, fault_intensity)
			_draw_broken_route(broken_start, cross, bend, terminal, glow, 4.0)
			_draw_broken_route(broken_start, cross, bend, terminal, trace, 1.5)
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
	draw_string(font, Vector2(246, center.y + 56), label, HORIZONTAL_ALIGNMENT_CENTER, 172, 15, link_label_color(ink))
	if link_status == State.Status.FAULT:
		draw_string(font, Vector2(246, center.y + 73), outage_text, HORIZONTAL_ALIGNMENT_CENTER, 172, 11, ink)
		if relay_verified:
			draw_string(font, Vector2(246, center.y + 90), "RLY-01 LINK VERIFIED", HORIZONTAL_ALIGNMENT_CENTER, 172, 10, Palettes.color(palette_id, "accent"))

func _draw_broken_route(from: Vector2, cross: Vector2, bend: Vector2, terminal: Vector2, ink: Color, width: float) -> void:
	_dashes(from, cross - Vector2(11, 0), ink, width)
	_dashes(cross + Vector2(11, 0), bend, ink, width)
	_dashes(bend, terminal, ink, width)
	draw_line(cross + Vector2(-5, -5), cross + Vector2(5, 5), ink, width + 0.5, true)
	draw_line(cross + Vector2(-5, 5), cross + Vector2(5, -5), ink, width + 0.5, true)

func _dashes(from: Vector2, to: Vector2, ink: Color, width: float = 1.5) -> void:
	var length := from.distance_to(to)
	if length <= 0.0:
		return
	var direction := (to - from) / length
	var offset := 0.0
	while offset < length:
		draw_line(from + direction * offset, from + direction * minf(offset + 6.0, length), ink, width, true)
		offset += 11.0
