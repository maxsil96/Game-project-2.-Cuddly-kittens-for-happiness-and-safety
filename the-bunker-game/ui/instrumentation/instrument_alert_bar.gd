extends "res://ui/alert_bar.gd"
## Approved B2.1 alert channel and tactile register cap. Input and reflow
## stay with AlertBar; this renderer is shared by the workshop and live shell.
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
const Console = preload("res://ui/instrumentation/console_fascia.gd")

const CompactSkin = preload("res://ui/instrumentation/shell_compact_skin.gd")
var _baked_skin: CompactSkin
var _baked_active := false

func set_baked_profile(profile: Resource, slot: int, enabled: bool) -> void:
	set_notify_transform(enabled)
	if enabled and profile != null and not is_instance_valid(_baked_skin) and is_inside_tree():
		_baked_skin = CompactSkin.new()
		_baked_skin.attach_to(self)
	if is_instance_valid(_baked_skin):
		_baked_skin.configure(profile,slot,enabled)
	_baked_active = enabled
	queue_redraw()

func baked_skin_status() -> String:
	return _baked_skin.status if is_instance_valid(_baked_skin) else ("missing_profile" if _baked_active else "procedural")

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and _baked_active and is_inside_tree():
		queue_redraw()

func _exit_tree() -> void:
	if is_instance_valid(_baked_skin):
		_baked_skin.hide()
		_baked_skin.queue_free()
		_baked_skin = null

var _register_baked := false

func register_rect() -> Rect2:
	if _hits.is_empty():
		return Rect2()
	return _hits.back().rect

func register_hover_native() -> bool:
	return not _register_baked

# Include the original hover backing in the opaque crop, before the cap.
static func paint_register_skin(target: CanvasItem, rect: Rect2, palette: String, mode: int) -> void:
	if mode in [BaseButton.DRAW_HOVER,BaseButton.DRAW_HOVER_PRESSED]:
		target.draw_rect(rect,Palettes.color(palette,"panel_alt"))
	Draw.draw_compact_skin(target,rect.grow(-1.0),palette,mode)

func display_rect() -> Rect2:
	var end_x := size.x - 120.0
	if not _hits.is_empty():
		var register: Rect2 = _hits.back().rect
		end_x = register.position.x
	return Rect2(0, 1, maxf(0, end_x - 3.0), size.y - 2)

func _draw() -> void:
	_register_baked = is_instance_valid(_baked_skin) and _baked_skin.bind_skin(register_rect(),register_draw_mode(),palette_id)
	Console.draw_recess(self, display_rect(), palette_id, 2.0, true)
	super._draw()

func register_draw_mode() -> int:
	var hot := _hover and _hover_key.is_empty()
	if _pressed and _pressed_key.is_empty():
		return BaseButton.DRAW_HOVER_PRESSED if hot else BaseButton.DRAW_PRESSED
	return BaseButton.DRAW_HOVER if hot else BaseButton.DRAW_NORMAL

func _draw_register(rect: Rect2, label: String, font: Font, _ink: Color, _border: Color) -> void:
	if _register_baked:
		Draw.draw_compact_foreground(self,rect.grow(-1.0),label,palette_id,font,FONT_SIZE,register_draw_mode())
	else:
		Draw.draw_compact_button(self, rect.grow(-1.0), label, palette_id, font, FONT_SIZE, register_draw_mode())

func _gui_input(event: InputEvent) -> void:
	var before := register_draw_mode()
	super._gui_input(event)
	if before != register_draw_mode():
		queue_redraw()
