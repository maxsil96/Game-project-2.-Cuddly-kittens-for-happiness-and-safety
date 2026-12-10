extends "res://ui/command_button.gd"
## Station clock presentation. The host supplies a detached station timestamp;
## the button owns only the session-local display format and hit region.
const P = preload("res://ui/palettes.gd")
const Console = preload("res://ui/instrumentation/console_fascia.gd")
const FONT_SIZE := 10
const HEIGHT := 16.0
const INNER_GAP := 4.0
const MARGIN_RIGHT := 4.0

var activity: Control
var show_date := false
var _stamp: Dictionary = {}
var _desired_width := 0.0
var _palette := ""
var _layout_pending := false

func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	clip_text = true
	alignment = HORIZONTAL_ALIGNMENT_LEFT
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	add_theme_font_size_override("font_size", FONT_SIZE)
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	offset_top = -HEIGHT * 0.5
	offset_bottom = HEIGHT * 0.5
	set_command_binding(["station_clock_format", true])
	command_pressed.connect(toggle_format)
	(get_parent() as Control).resized.connect(_schedule_layout)
	activity.item_rect_changed.connect(_schedule_layout)
	_measure_width()
	_schedule_layout()
	_refresh_caption()

func apply_palette(id: String) -> void:
	if _palette == id:
		return
	_palette = id
	# Read as lettering on the recessed display, not a separate cap.
	# Empty styleboxes retain the original margins and native hit geometry.
	var display_style := StyleBoxEmpty.new()
	display_style.content_margin_left = 5
	display_style.content_margin_right = 5
	display_style.content_margin_top = 0
	display_style.content_margin_bottom = 0
	for mode in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		add_theme_stylebox_override(mode, display_style)
	add_theme_color_override("font_color", P.color(id, "text"))
	add_theme_color_override("font_hover_color", P.color(id, "text_bright"))
	add_theme_color_override("font_pressed_color", P.color(id, "accent"))
	add_theme_color_override("font_hover_pressed_color", P.color(id, "accent"))
	add_theme_color_override("font_disabled_color", P.color(id, "muted"))
	_schedule_layout()

func set_datetime(stamp: Dictionary) -> void:
	if stamp == _stamp:
		return
	_stamp = stamp.duplicate()
	_refresh_caption()

func toggle_format() -> void:
	show_date = not show_date
	set_command_binding(["station_clock_format", not show_date])
	_measure_width()
	_refresh_caption()
	_schedule_layout()

func _refresh_caption() -> void:
	if _stamp.is_empty():
		return
	var caption := "%02d:%02d:%02d" % [_stamp.hour, _stamp.minute, _stamp.second]
	if show_date:
		caption += "  %04d-%02d-%02d" % [_stamp.year, _stamp.month, _stamp.day]
	if text != caption:
		text = caption

func _measure_width() -> void:
	# Technical font is monospaced; reserve the complete format once, not
	# on each simulation second. Same 5 px side margins as TIME.
	var sample := "00:00:00  0000-00-00" if show_date else "00:00:00"
	_desired_width = ceilf(P.technical_font().get_string_size(sample, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x) + 10.0

func _schedule_layout() -> void:
	if _layout_pending:
		return
	_layout_pending = true
	_fit.call_deferred()

func _fit() -> void:
	_layout_pending = false
	if not is_inside_tree() or not is_instance_valid(activity):
		return
	var parent := get_parent() as Control
	var left := activity.get_rect().end.x + Console.ACTIVITY_GAP + INNER_GAP
	var available := maxf(0.0, parent.size.x - left - MARGIN_RIGHT)
	# Keep the centered controls independent, including unsupported
	# narrow layouts. Never grow the spacer or cover its neighbor.
	offset_top = -HEIGHT * 0.5
	offset_bottom = HEIGHT * 0.5
	offset_left = left
	offset_right = left + minf(_desired_width, available)
	visible = available >= _desired_width
