extends "res://ui/instrumentation/compact_instrument_button.gd"
## SAT-local adapter over the established compact-cap painter and DATA
## sibling replay. No new input surfaces or alternate dispatch.
const Replay = preload("res://ui/instrumentation/data_compact_replay.gd")
var _replay: Replay
var _capture_stage := ""
var _capture_mode := -1
var _capture_indicator := false
var _capture_focus := false
# Optional detail-bank painter for the three heater caps only. The native
# engine disabled backing is drawn before this custom same-item prefix.
var detail_painter: Callable

func set_bake_profile(profile: Resource, role: String) -> void:
	if is_instance_valid(_replay):
		_replay.release()
		_replay.queue_free()
		_replay = null
	if profile != null:
		_replay = Replay.new()
		_replay.install(self,role,profile)
	queue_redraw()

func bake_status() -> String:
	return _replay.status if is_instance_valid(_replay) else "procedural"

# Developer-only appearance override. Actual held command and Button
# state are never changed by capture. Blank/prefix preserve engine style.
func set_bake_capture(stage: String = "", mode: int = -1, indicator: bool = false, focused: bool = false) -> void:
	_capture_stage = stage
	_capture_mode = mode
	_capture_indicator = indicator
	_capture_focus = focused
	if is_instance_valid(_replay) and stage in ["blank","prefix","native"]:
		_replay._fallback("capture_native")
	queue_redraw()

func _paint(mode: int) -> void:
	var actual_mode := mode if _capture_mode < 0 else _capture_mode
	var actual_indicator := indicator_on if _capture_mode < 0 else lamp and _capture_indicator
	var actual_focus := has_focus() if _capture_mode < 0 else _capture_focus
	if _capture_stage == "blank":
		return
	if _capture_stage == "prefix":
		var plan := Draw.compact_button_plan(Rect2(Vector2.ZERO,size),text,palette_id,P.technical_font(),get_theme_font_size("font_size"),actual_mode,lamp,actual_indicator,actual_focus)
		if not plan.is_empty():
			Draw.draw_ordered_skin(self,Draw.compact_geometry_source(plan).slice(0,9),false)
		return
	if _capture_stage != "native" and detail_painter.is_valid():
		if bool(detail_painter.call(actual_mode,actual_indicator,actual_focus)):
			return
	if _capture_stage != "native" and is_instance_valid(_replay):
		if _replay.paint(palette_id,actual_mode,lamp,actual_indicator,actual_focus):
			return
	if _capture_stage.is_empty() and _capture_mode < 0:
		super._paint(mode)
	else:
		Draw.draw_button(self,Rect2(Vector2.ZERO,size),text,palette_id,P.technical_font(),get_theme_font_size("font_size"),actual_mode,lamp,actual_indicator,actual_focus,Transform2D.IDENTITY,true)
