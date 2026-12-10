extends Control
## Presentation only: fixed physical slots, a content area, and a shared signal.
signal slot_pressed(slot: int)
signal context_command_requested(slot: int)
signal softkey_mode_requested
signal maintenance_mode_requested
const Keys = preload("res://ui/mfd_keys.gd")
const Palettes = preload("res://ui/palettes.gd")
const Softkey = preload("res://ui/mfd_softkey.gd")
const TactileSoftkey = preload("res://ui/instrumentation/instrument_softkey.gd")
const AlertBar = preload("res://ui/alert_bar.gd")
const MaintenanceToggle = preload("res://ui/maintenance_toggle.gd")

# Logical pixels; keep the existing workspace and hardware slot alignment.
const WORKSPACE_BOTTOM := 116
const BOTTOM_PANEL_HEIGHT := 66
const ALERT_STRIP_HEIGHT := 38
const ALERT_STRIP_GAP := 4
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
var status: Label
var time_status: Label
var fps_status: Label
var _fps_timer: Timer
var mode_button: Button
var command_menu: MenuButton
var _menu_captions: Array[String] = []
var buttons: Array[Softkey] = []
var _background: ColorRect
var _alert_rule: ColorRect
var _maintenance_frame: Control
var _palette := "amber"
var _palette_applied := false
var _generation: Array[int] = [0,0,0,0,0,0,0,0,0,0]

func _ready() -> void:
	_background = ColorRect.new()
	add_child(_background)
	_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_background.mouse_filter = Control.MOUSE_FILTER_IGNORE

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
	alert_strip.offset_left = 8
	alert_strip.offset_right = -8
	alert_strip.offset_top = -(BOTTOM_PANEL_HEIGHT + ALERT_STRIP_GAP + ALERT_STRIP_HEIGHT)
	alert_strip.offset_bottom = -(BOTTOM_PANEL_HEIGHT + ALERT_STRIP_GAP)
	_alert_rule = ColorRect.new()
	_alert_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	alert_strip.add_child(_alert_rule)
	_alert_rule.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_alert_rule.offset_bottom = 1
	alert_bar = AlertBar.new()
	alert_strip.add_child(alert_bar)
	alert_bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	alert_bar.offset_right = -MaintenanceToggle.WIDTH - 6.0
	maintenance_toggle = MaintenanceToggle.new()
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
	footer_row.custom_minimum_size.y = ceilf(Palettes.technical_font().get_height(12))
	footer_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(footer_row)
	var left_space := Control.new()
	left_space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer_row.add_child(left_space)
	footer_indicators = HBoxContainer.new()
	footer_indicators.name = "CenteredIndicators"
	footer_indicators.add_theme_constant_override("separation", 16)
	footer_indicators.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer_row.add_child(footer_indicators)
	time_status = Label.new()
	time_status.add_theme_font_size_override("font_size", 11)
	time_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	status = Label.new()
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.add_theme_font_size_override("font_size", 11)
	status.clip_text = true
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer_row.add_child(status)

	# Legacy bottom-context bindings and their signal paths are retained for
	# the next cleanup phase, but no longer exposed in the player footer.
	command_menu = MenuButton.new()
	command_menu.text = "CMDS"
	command_menu.hide()
	add_child(command_menu)
	_style_header_button(command_menu)
	command_menu.get_popup().id_pressed.connect(func(slot: int) -> void: context_command_requested.emit(slot))
	mode_button = Button.new()
	mode_button.text = "MODE: SYS"
	mode_button.hide()
	add_child(mode_button)
	_style_header_button(mode_button)
	mode_button.pressed.connect(func() -> void: softkey_mode_requested.emit())
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 5)
	stack.add_child(row)
	for slot in range(7):
		var button := _new_button(slot)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row.add_child(button)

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

# A release after navigation or a mode change must never activate the
# replacement command at the same physical position.
func invalidate_pointer_presses() -> void:
	maintenance_toggle.cancel_press()
	for button in buttons:
		button.cancel_command_press()

func apply_palette(id: String) -> void:
	# Navigation still invalidates commands and refreshes readings separately.
	if _palette_applied and id == _palette:
		return
	_palette = id
	_palette_applied = true
	theme = Palettes.make_theme(id)
	_background.color = Palettes.color(id, "background")
	_alert_rule.color = Palettes.color(id, "border")
	alert_bar.apply_palette(id)
	maintenance_toggle.apply_palette(id)
	if _maintenance_frame.visible:
		_maintenance_frame.queue_redraw()
	_style_header_button(command_menu)
	_style_header_button(mode_button)
	for button in buttons:
		button.palette_id = id
		button.queue_redraw()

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

func _style_header_button(button: Button) -> void:
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 12)
	# Keep the header in the original compact strip, independent of default
	# theme button padding.
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Palettes.color(_palette, "panel_alt")
		style.border_color = Palettes.color(_palette, "accent")
		style.set_border_width_all(1)
		style.content_margin_left = 5
		style.content_margin_right = 5
		style.content_margin_top = 0
		style.content_margin_bottom = 0
		if state == "normal" or state == "disabled":
			style.draw_center = false
		button.add_theme_stylebox_override(state, style)

func configure_slots(captions: Array[String], compatibility: bool, active_slot: int = -1) -> void:
	assert(captions.size() == 10)
	for slot in range(10):
		buttons[slot].subsystem_active = slot == active_slot
		buttons[slot].configure(captions[slot], Keys.caption_for(slot, compatibility), Keys.NATIVE_NAMES[slot])

func close_context_menu() -> void:
	if is_instance_valid(command_menu):
		command_menu.get_popup().hide()

func configure_context_controls(captions: Array[String], contextual: bool) -> void:
	mode_button.text = "MODE: CTX" if contextual else "MODE: SYS"
	# Intentionally hidden in both modes until the legacy path is removed.
	mode_button.hide()
	command_menu.hide()
	if _menu_captions != captions:
		close_context_menu()
		_menu_captions = captions.duplicate()
		var popup := command_menu.get_popup()
		popup.clear()
		for slot in range(7):
			if not captions[slot].is_empty():
				popup.add_item(captions[slot], slot)
	command_menu.disabled = command_menu.get_popup().item_count == 0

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
