extends Control
## Persistent shell control. A held press cannot survive instrument changes.
signal requested
const Style = preload("res://ui/maintenance_style.gd")
const Palettes = preload("res://ui/palettes.gd")
const WIDTH := 112.0
var palette_id := "amber"
var available := false
var engaged := false
var _held := false
var _hover := false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_exited.connect(_leave)
	resized.connect(queue_redraw)
	_update_cursor()

func configure(enabled: bool, active: bool) -> void:
	if available == enabled and engaged == (enabled and active):
		return
	cancel_press()
	available = enabled
	engaged = enabled and active
	_update_cursor()
	queue_redraw()

func apply_palette(id: String) -> void:
	palette_id = id
	queue_redraw()

func cancel_press() -> void:
	_held = false
	_hover = false
	queue_redraw()

func _leave() -> void:
	cancel_press()

func _update_cursor() -> void:
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if available else Control.CURSOR_ARROW
	tooltip_text = "MAINTENANCE MODE / SELECT EQUIPMENT" if available else "MAINTENANCE MODE / UNAVAILABLE ON THIS INSTRUMENT"

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var hot := available and Rect2(Vector2.ZERO, size).has_point(event.position)
		if _hover != hot:
			_hover = hot
			queue_redraw()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		var inside := available and Rect2(Vector2.ZERO, size).has_point(event.position)
		if event.pressed:
			_held = inside
			queue_redraw()
		else:
			var activate := _held and inside
			_held = false
			queue_redraw()
			if activate:
				requested.emit()

func _draw() -> void:
	var rect := Rect2(1, 2, size.x - 2, size.y - 4)
	if rect.size.x <= 18 or rect.size.y <= 6:
		return
	Style.recessed(self, rect, palette_id, available, engaged or _held)
	Style.striped_cap(self, Rect2(rect.position + Vector2(1, 1), Vector2(7, rect.size.y - 2)), palette_id, available, Style.CapEdge.RIGHT)
	Style.striped_cap(self, Rect2(rect.end.x - 8, rect.position.y + 1, 7, rect.size.y - 2), palette_id, available, Style.CapEdge.LEFT)
	if _hover and available:
		draw_rect(rect, Palettes.color(palette_id, "accent"), false)
	var font := get_theme_default_font()
	var ink := Palettes.color(palette_id, "text_bright" if available else "muted")
	var dy := 1.0 if engaged or _held else 0.0
	draw_string(font, Vector2(8, 15 + dy), "MAINTENANCE", HORIZONTAL_ALIGNMENT_CENTER, size.x - 16, 11, ink)
	draw_string(font, Vector2(8, 28 + dy), "MODE", HORIZONTAL_ALIGNMENT_CENTER, size.x - 16, 11, ink)
