extends Control
## Presentation only: fixed physical slots, a content area, and a shared signal.
signal slot_pressed(slot: int)
signal maintenance_mode_requested
signal time_rate_requested(rate: int)
# Presentation-only commits; ordinary paint and input remain unchanged.
signal backing_paint_changed(reason: String)
signal backing_structure_changing(reason: String)
const CommandButton = preload("res://ui/command_button.gd")
const StationClock = preload("res://ui/instrumentation/station_clock.gd")
const Keys = preload("res://ui/mfd_keys.gd")
const Palettes = preload("res://ui/palettes.gd")
const Softkey = preload("res://ui/mfd_softkey.gd")
const TactileSoftkey = preload("res://ui/instrumentation/instrument_softkey.gd")
const BakedProfile = preload("res://ui/instrumentation/shell_baked_profile.gd")
const ExecutionIndicator = preload("res://ui/instrumentation/execution_indicator.gd")
const AlertBar = preload("res://ui/alert_bar.gd")
const MaintenanceToggle = preload("res://ui/maintenance_toggle.gd")
const ConsoleFascia = preload("res://ui/instrumentation/console_fascia.gd")
const TactileAlertBar = preload("res://ui/instrumentation/instrument_alert_bar.gd")
const TactileMaintenance = preload("res://ui/instrumentation/instrument_maintenance_toggle.gd")

# Logical pixels; keep the existing workspace and hardware slot alignment.
const WORKSPACE_BOTTOM := 116
const BOTTOM_PANEL_HEIGHT := 66
const ALERT_STRIP_HEIGHT := ConsoleFascia.ALERT_HEIGHT
# Keep both frame strokes in the reserved workspace margins.
const MAINTENANCE_FRAME_INNER := 3.0
const MAINTENANCE_FRAME_OUTER := 7.0
const MAINTENANCE_TAG_X := 136.0
const MAINTENANCE_TAG_CAPTION := "MAINTENANCE MODE"

var content: VBoxContainer
var alert_strip: Control
var alert_bar: AlertBar
var maintenance_toggle: MaintenanceToggle
var footer_row: HBoxContainer
var footer_indicators: HBoxContainer
var execution_indicator: ExecutionIndicator
var station_clock: StationClock
var status: Label
var time_status: CommandButton
var _time_target := 1
var _time_accelerated := false
var fps_status: Label
var _fps_timer: Timer
var buttons: Array[Softkey] = []
var _background: ColorRect
var fascia: Control
var _status_recess := Rect2()
var _fascia_extent := Vector2.ZERO
var _fascia_layout_pending := false
var _maintenance_frame: Control
var _palette := "amber"
var _palette_applied := false
var _baked_pilot := false
var _baked_refresh_pending := false
var _generation: Array[int] = [0,0,0,0,0,0,0,0,0,0]

func _ready() -> void:
	_background = ColorRect.new()
	add_child(_background)
	_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_background.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# The approved B2.1 plate/recess is a retained, input-transparent region.
	# It sits behind the controls and is independent of live bit/alert draws.
	fascia = Control.new()
	fascia.name = "ConsoleFascia"
	fascia.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fascia)
	fascia.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	fascia.offset_top = -ConsoleFascia.HEIGHT
	fascia.offset_bottom = 0.0
	fascia.draw.connect(_draw_fascia)

	content = VBoxContainer.new()
	add_child(content)
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.offset_left = 16
	content.offset_top = 16
	content.offset_right = -38
	content.offset_bottom = -WORKSPACE_BOTTOM
	content.add_theme_constant_override("separation", 12)

	# Paint outside the instrument's clipped canvas, without altering its
	# layout, hit testing or render-cache coordinates.
	_maintenance_frame = Control.new()
	_maintenance_frame.name = "MaintenanceFrame"
	_maintenance_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_maintenance_frame.hide()
	add_child(_maintenance_frame)
	_maintenance_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_maintenance_frame.draw.connect(_draw_maintenance_frame)
	content.resized.connect(_maintenance_frame.queue_redraw)

	# Persistent station alert instrument, independent of page content.
	alert_strip = Control.new()
	alert_strip.name = "AlertStrip"
	alert_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(alert_strip)
	alert_strip.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	alert_strip.offset_left = ConsoleFascia.MARGIN
	alert_strip.offset_right = -ConsoleFascia.MARGIN
	# Nominal B2.1 placement until the real font-derived row is laid out.
	alert_strip.offset_top = -ConsoleFascia.HEIGHT + ConsoleFascia.alert_top(0.0, ConsoleFascia.STATUS_TOP)
	alert_strip.offset_bottom = alert_strip.offset_top + ALERT_STRIP_HEIGHT
	alert_bar = TactileAlertBar.new()
	alert_strip.add_child(alert_bar)
	alert_bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	alert_bar.offset_right = -MaintenanceToggle.WIDTH - 6.0
	maintenance_toggle = TactileMaintenance.new()
	alert_strip.add_child(maintenance_toggle)
	maintenance_toggle.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	maintenance_toggle.offset_left = -MaintenanceToggle.WIDTH
	maintenance_toggle.offset_right = 0
	maintenance_toggle.requested.connect(func() -> void: maintenance_mode_requested.emit())

	var bottom := PanelContainer.new()
	var bottom_style := StyleBoxFlat.new()
	bottom_style.draw_center = false
	bottom_style.content_margin_left = 4
	bottom_style.content_margin_right = 4
	bottom_style.content_margin_top = 3
	bottom_style.content_margin_bottom = 5
	bottom.add_theme_stylebox_override("panel", bottom_style)
	add_child(bottom)
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top = -BOTTOM_PANEL_HEIGHT
	bottom.offset_bottom = 0
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 4)
	margin.add_theme_constant_override("margin_right", 4)
	bottom.add_child(margin)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 4)
	margin.add_child(stack)
	footer_row = HBoxContainer.new()
	footer_row.name = "FooterStatusRow"
	# Keep the former heading row height independent of text visibility.
	footer_row.custom_minimum_size.y = maxf(ExecutionIndicator.HEIGHT, ceilf(Palettes.technical_font().get_height(12)))
	footer_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(footer_row)
	var left_space := Control.new()
	left_space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer_row.add_child(left_space)
	# A non-container child preserves equal-width footer spacers, independent
	# of the measured legend width and the centered TIME/FPS group.
	execution_indicator = ExecutionIndicator.new()
	execution_indicator.name = "StationExecution"
	left_space.add_child(execution_indicator)
	execution_indicator.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	execution_indicator.offset_left = 0.0
	execution_indicator.offset_right = execution_indicator.serial_housing_width()
	execution_indicator.offset_top = -ExecutionIndicator.HEIGHT * 0.5
	execution_indicator.offset_bottom = ExecutionIndicator.HEIGHT * 0.5
	station_clock = StationClock.new()
	station_clock.name = "StationClock"
	station_clock.activity = execution_indicator
	left_space.add_child(station_clock)
	footer_indicators = HBoxContainer.new()
	footer_indicators.name = "CenteredIndicators"
	footer_indicators.add_theme_constant_override("separation", 16)
	footer_indicators.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer_row.add_child(footer_indicators)
	time_status = CommandButton.new()
	time_status.name = "TimeRate"
	time_status.focus_mode = Control.FOCUS_NONE
	time_status.custom_minimum_size.y = ExecutionIndicator.HEIGHT
	time_status.add_theme_font_size_override("font_size", 10)
	time_status.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	time_status.command_pressed.connect(func() -> void: time_rate_requested.emit(_time_target))
	footer_indicators.add_child(time_status)
	time_status.hide()
	fps_status = Label.new()
	fps_status.add_theme_font_size_override("font_size", 11)
	fps_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer_indicators.add_child(fps_status)
	fps_status.hide()
	_fps_timer = Timer.new()
	_fps_timer.wait_time = 1.0
	_fps_timer.ignore_time_scale = true
	_fps_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	_fps_timer.timeout.connect(_refresh_fps_overlay)
	add_child(_fps_timer)
	# Preserve actual notices in the right half without shifting the centered
	# indicators. Clipping makes this an equal-width, zero-minimum spacer.
	var right_space := Control.new()
	right_space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer_row.add_child(right_space)
	status = Label.new()
	status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status.add_theme_font_size_override("font_size", 11)
	status.clip_text = true
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right_space.add_child(status)
	status.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	status.offset_right = -ConsoleFascia.NOTICE_INSET

	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 5)
	stack.add_child(row)
	for slot in range(7):
		var button := _new_button(slot)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row.add_child(button)

	buttons[0].resized.connect(_fit_execution_indicator)
	_fit_execution_indicator.call_deferred()
	fascia.item_rect_changed.connect(_schedule_fascia_layout)
	footer_row.item_rect_changed.connect(_schedule_fascia_layout)
	execution_indicator.item_rect_changed.connect(_schedule_fascia_layout)
	_schedule_fascia_layout()

	# Reference rail: 23 x 69 logical pixels, 99 px center pitch.
	for index in range(3):
		var button := _new_button(index + 7)
		add_child(button)
		button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
		button.offset_left = -25
		button.offset_right = -2
		button.offset_top = -133.5 + index * 99.0
		button.offset_bottom = button.offset_top + 69
		button.vertical = true
	apply_palette(_palette)
	# Opt-in only. Do not silently adopt the experimental renderer.
	if OS.get_cmdline_user_args().has("--shell-baked") and DisplayServer.get_name() != "headless":
		set_baked_pilot_enabled(true)

func set_baked_pilot_enabled(enabled: bool) -> void:
	_baked_pilot = enabled
	if enabled and not get_viewport().size_changed.is_connected(_schedule_baked_profile):
		get_viewport().size_changed.connect(_schedule_baked_profile)
	_schedule_baked_profile()

func _schedule_baked_profile() -> void:
	if _baked_refresh_pending:
		return
	_baked_refresh_pending = true
	_refresh_baked_profile.call_deferred()

func _refresh_baked_profile() -> void:
	_baked_refresh_pending = false
	if not is_inside_tree():
		return
	var profile: Resource
	if _baked_pilot:
		profile = BakedProfile.load_profile(RenderingServer.get_current_rendering_driver_name(),get_window().size,_palette)
	for slot in range(buttons.size()):
		(buttons[slot] as TactileSoftkey).set_baked_profile(profile,slot,_baked_pilot)
	(alert_bar as TactileAlertBar).set_baked_profile(profile,10,_baked_pilot)
	(maintenance_toggle as TactileMaintenance).set_baked_profile(profile,11,_baked_pilot)

func _fit_execution_indicator() -> void:
	var width := buttons[0].size.x
	if width > 0.0:
		execution_indicator.fit_width(width)
		execution_indicator.offset_right = execution_indicator.serial_housing_width()

# Only actual geometry changes schedule this work. Coalesce container
# notifications, then convert the real status/activity extents into the
# backing's own coordinate system (no nominal viewport-width assumptions).
func _schedule_fascia_layout() -> void:
	if _fascia_layout_pending:
		return
	_fascia_layout_pending = true
	_sync_fascia_layout.call_deferred()

func _sync_fascia_layout() -> void:
	_fascia_layout_pending = false
	if not is_inside_tree():
		return
	var to_backing := fascia.get_global_transform().affine_inverse()
	var footer_rect: Rect2 = to_backing * footer_row.get_global_rect()
	var activity_rect: Rect2 = to_backing * execution_indicator.get_global_rect()
	# Keep the nominal 18 px display, allowing actual taller font metrics
	# without stealing space from the existing key bank.
	var display_height := maxf(ConsoleFascia.STATUS_HEIGHT, footer_rect.size.y + 2.0)
	var display_top := footer_rect.get_center().y - display_height * 0.5
	var recess := ConsoleFascia.status_rect(activity_rect.end.x, display_top, fascia.size.x - ConsoleFascia.MARGIN)
	recess.size.y = display_height
	var alert_y := ConsoleFascia.alert_top(0.0, display_top)
	alert_strip.offset_top = -ConsoleFascia.HEIGHT + alert_y
	alert_strip.offset_bottom = alert_strip.offset_top + ALERT_STRIP_HEIGHT
	if recess != _status_recess or fascia.size != _fascia_extent:
		backing_paint_changed.emit("shell fascia layout")
		_status_recess = recess
		_fascia_extent = fascia.size
		fascia.queue_redraw()

func status_display_rect() -> Rect2:
	return _status_recess

func _draw_fascia() -> void:
	ConsoleFascia.draw_plate(fascia, Rect2(Vector2.ZERO, fascia.size), _palette)
	ConsoleFascia.draw_recess(fascia, _status_recess, _palette, 1.0)

func configure_time_rate(caption: String, rate: int, available: bool) -> void:
	_time_target = 5 if rate == 1 else 1
	var accelerated := rate == 5
	if accelerated != _time_accelerated:
		_time_accelerated = accelerated
		ConsoleFascia.style_status_command(time_status, _palette, _time_accelerated)
	var binding: Array = ["time_rate", _time_target] if available else []
	time_status.set_command_binding(binding)
	if time_status.disabled != not available:
		time_status.disabled = not available
	if time_status.text != caption:
		time_status.text = caption
	time_status.show()

func set_fps_overlay_enabled(enabled: bool) -> void:
	fps_status.visible = enabled
	if enabled:
		_refresh_fps_overlay()
		if _fps_timer.is_stopped():
			_fps_timer.start()
	else:
		_fps_timer.stop()

func _refresh_fps_overlay() -> void:
	if fps_status.visible:
		fps_status.text = "%d FPS" % Engine.get_frames_per_second()

func _new_button(slot: int) -> Softkey:
	var button := TactileSoftkey.new()
	button.command_pressed.connect(func() -> void: slot_pressed.emit(slot))
	buttons.append(button)
	return button

# A release after navigation or a side-command change must never activate the
# replacement command at the same physical position.
func invalidate_pointer_presses() -> void:
	maintenance_toggle.cancel_press()
	time_status.cancel_command_press()
	station_clock.cancel_command_press()
	for button in buttons:
		button.cancel_command_press()

func apply_palette(id: String) -> void:
	# Navigation still invalidates commands and refreshes readings separately.
	if _palette_applied and id == _palette:
		return
	backing_structure_changing.emit("shell palette")
	_palette = id
	_palette_applied = true
	theme = Palettes.make_theme(id)
	_background.color = Palettes.color(id, "background")
	fascia.queue_redraw()
	alert_bar.apply_palette(id)
	execution_indicator.set_palette(id)
	ConsoleFascia.style_status_command(time_status, id, _time_accelerated)
	fps_status.add_theme_color_override("font_color", Palettes.color(id, "muted"))
	station_clock.apply_palette(id)
	maintenance_toggle.apply_palette(id)
	if _maintenance_frame.visible:
		_maintenance_frame.queue_redraw()
	for button in buttons:
		button.palette_id = id
		button.queue_redraw()
	if _baked_pilot:
		_schedule_baked_profile()

func set_maintenance_state(available: bool, active: bool) -> void:
	maintenance_toggle.configure(available, active)
	_maintenance_frame.visible = available and active
	if _maintenance_frame.visible:
		_maintenance_frame.queue_redraw()

func _draw_maintenance_frame() -> void:
	var workspace := content.get_rect()
	_maintenance_frame.draw_rect(workspace.grow(MAINTENANCE_FRAME_INNER), Palettes.color(_palette, "border_bright"), false, 1.0)
	_maintenance_frame.draw_rect(workspace.grow(MAINTENANCE_FRAME_OUTER), Palettes.color(_palette, "border"), false, 1.0)
	# A plate docked into the upper double frame, in the header's annotation
	# space. Its opaque fill interrupts both frame lines behind the caption.
	var font := get_theme_default_font()
	var tag := _maintenance_tag_rect()
	_maintenance_frame.draw_rect(tag, Palettes.color(_palette, "panel"))
	_maintenance_frame.draw_rect(tag, Palettes.color(_palette, "border_bright"), false, 1.0)
	var baseline := tag.position.y + (tag.size.y - font.get_height(10)) * 0.5 + font.get_ascent(10)
	_maintenance_frame.draw_string(font, Vector2(tag.position.x, baseline), MAINTENANCE_TAG_CAPTION,
		HORIZONTAL_ALIGNMENT_CENTER, tag.size.x, 10, Palettes.color(_palette, "text_bright"))

func _maintenance_tag_rect() -> Rect2:
	var workspace := content.get_rect()
	var font := get_theme_default_font()
	var width := font.get_string_size(MAINTENANCE_TAG_CAPTION, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 8.0
	return Rect2(workspace.position + Vector2(MAINTENANCE_TAG_X, -MAINTENANCE_FRAME_OUTER), Vector2(width, 24.0))

func configure_slots(captions: Array[String], compatibility: bool, active_slot: int = -1) -> void:
	assert(captions.size() == 10)
	for slot in range(10):
		buttons[slot].subsystem_active = slot == active_slot
		buttons[slot].configure(captions[slot], Keys.caption_for(slot, compatibility), Keys.NATIVE_NAMES[slot])

func flash(slot: int) -> void:
	_generation[slot] += 1
	var generation := _generation[slot]
	var button := buttons[slot]
	button.flashing = true
	button.queue_redraw()
	await get_tree().create_timer(0.16).timeout
	if generation == _generation[slot]:
		button.flashing = false
		button.queue_redraw()
