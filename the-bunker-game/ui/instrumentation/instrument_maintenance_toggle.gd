extends "res://ui/maintenance_toggle.gd"
## Approved compact maintenance cap. Retains the base control command guard.
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")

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

func lamp_on() -> bool:
	return available and engaged

func cap_mode() -> int:
	var mode := BaseButton.DRAW_NORMAL
	if not available:
		mode = BaseButton.DRAW_DISABLED
	elif _held:
		mode = BaseButton.DRAW_HOVER_PRESSED if _hover else BaseButton.DRAW_PRESSED
	elif _hover:
		mode = BaseButton.DRAW_HOVER
	return mode

static func paint_shoulders(target: Control, rect: Rect2, palette: String, enabled: bool) -> void:
	# Preserve original shoulder geometry and order for the native path.
	if rect.size.x >= 32 and rect.size.y >= 28:
		Style.striped_cap(target, Rect2(rect.position + Vector2(2, 2), Vector2(5, rect.size.y - 4)), palette, enabled, Style.CapEdge.RIGHT)
		Style.striped_cap(target, Rect2(rect.end.x - 7, rect.position.y + 2, 5, rect.size.y - 4), palette, enabled, Style.CapEdge.LEFT)

static func paint_maintenance_skin(target: Control, bounds: Rect2, palette: String, mode: int) -> void:
	var rect := Rect2(bounds.position+Vector2(1,2),bounds.size-Vector2(2,4))
	Draw.draw_compact_skin(target,rect,palette,mode,6.0)
	paint_shoulders(target,rect,palette,mode != BaseButton.DRAW_DISABLED)

func _draw() -> void:
	var bounds := Rect2(Vector2.ZERO,size)
	var rect := Rect2(1,2,size.x-2,size.y-4)
	var mode := cap_mode()
	if is_instance_valid(_baked_skin) and _baked_skin.bind_skin(bounds,mode,palette_id):
		Draw.draw_compact_foreground(self,rect,"MAINTENANCE",palette_id,get_theme_default_font(),10,mode,"MODE",true,lamp_on(),6.0)
	else:
		Draw.draw_compact_button(self,rect,"MAINTENANCE",palette_id,get_theme_default_font(),10,mode,"MODE",true,lamp_on(),6.0)
		paint_shoulders(self,rect,palette_id,available)
