extends Control
## Composes replaceable artwork with a state-driven overlay on a shared virtual canvas.
const Palettes = preload("res://ui/palettes.gd")
const State = preload("res://simulation/station_state.gd")
const CommsOverlay = preload("res://ui/station_comms_overlay.gd")
const EXTERIOR = preload("res://assets/illustrations/station_exterior.svg")
const CANVAS_SIZE := Vector2(420, 260)
const ART_RECT := Rect2(12, 0, 232, 232)
const ART_SIZE := Vector2(512, 512)
const ART_COMMS_ANCHOR := Vector2(208, 64)

var palette_id := "amber"
var link_status: int = State.Status.NO_TELEMETRY
var _overlay: CommsOverlay
var _origin := Vector2.ZERO
var _scale_factor := 0.0

func _ready() -> void:
	_overlay = CommsOverlay.new()
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.palette_id = palette_id
	_overlay.start_point = ART_RECT.position + ART_RECT.size * (ART_COMMS_ANCHOR / ART_SIZE)
	_overlay.link_status = link_status
	add_child(_overlay)
	_overlay.size = CANVAS_SIZE
	resized.connect(_update_layout)
	_update_layout()

func _update_layout() -> void:
	_scale_factor = minf(size.x / CANVAS_SIZE.x, size.y / CANVAS_SIZE.y)
	_origin = (size - CANVAS_SIZE * _scale_factor) * 0.5
	_overlay.visible = _scale_factor > 0.0
	if _overlay.visible:
		_overlay.position = _origin
		_overlay.scale = Vector2.ONE * _scale_factor
	queue_redraw()

func set_link_status(value: int) -> void:
	link_status = value
	if is_instance_valid(_overlay):
		_overlay.set_link_status(value)

func set_fault_details(outage_seconds: int, relay_verified: bool) -> void:
	if is_instance_valid(_overlay):
		_overlay.set_fault_details(outage_seconds, relay_verified)

func set_fault_intensity(value: float) -> void:
	if is_instance_valid(_overlay):
		_overlay.set_fault_intensity(value)

func _draw() -> void:
	if _scale_factor <= 0.0:
		return
	draw_set_transform(_origin, 0.0, Vector2.ONE * _scale_factor)
	var ink := Palettes.color(palette_id, "text_bright")
	var frame := Palettes.color(palette_id, "border")
	var dim := Palettes.color(palette_id, "muted")
	var font := get_theme_default_font()
	for x in range(20, 420, 20):
		for y in range(20, 230, 20):
			draw_rect(Rect2(x, y, 1, 1), frame)
	draw_texture_rect(EXTERIOR, ART_RECT, false, ink)
	draw_string(font, Vector2(16, 238), State.STATION_NAME, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, ink)
	draw_string(font, Vector2(16, 253), "INSTALLATION SYMBOL / NOT TO SCALE", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, dim)
	draw_set_transform(Vector2.ZERO)
