extends VBoxContainer
## Workshop-only open-bottom B2 fascia comparisons. No station commands.
const P = preload("res://ui/palettes.gd")
const Alerts = preload("res://simulation/station_alerts.gd")
const Softkey = preload("res://ui/instrumentation/instrument_softkey.gd")
const TITLES := ["B2.1 / CENTERED ALERTS — BASELINE", "R1 / MATCHED DISPLAY RECESS", "R2 / QUIET UPPER EDGE"]
const SELECTED_VARIANT := 0
var palette_id := "phosphor"
var samples: Array[Fascia] = []
var side_keys: Array[Softkey] = []
var timer: Timer
var phase := 0
var paused := false
var alert_case := 2
var maintenance_state := 0
var selected_slot := 1
var time_rate := 1
var fps_visible := true
var notice_visible := false
var feedback: Label
var maintenance_choice: OptionButton
var pause_button: Button

# Inherit real interaction and reflow; override only compact control appearance.
class TactileAlertBar:
	extends "res://ui/alert_bar.gd"
	const Draw = preload("res://ui/instrumentation/instrument_draw.gd")

	var matched_rim := false

	func display_rect() -> Rect2:
		var end_x := size.x - 120.0
		if not _hits.is_empty():
			var register: Rect2 = _hits.back().rect
			end_x = register.position.x
		return Rect2(0, 1, maxf(0, end_x - 3.0), size.y - 2)

	func _draw() -> void:
		var frame := display_rect()
		if frame.size.x > 4 and frame.size.y > 4:
			var bg := Palettes.color(palette_id, "background")
			var edge := Palettes.color(palette_id, "border")
			draw_rect(frame, Palettes.color(palette_id, "panel"))
			var inset := frame.grow(-2.0)
			draw_rect(inset, bg)
			draw_line(inset.position, Vector2(inset.end.x, inset.position.y), bg.darkened(0.35))
			if matched_rim:
				# Same lip hierarchy as COMP ACT, without another full outline.
				draw_line(frame.position, Vector2(frame.end.x, frame.position.y), edge)
				draw_line(frame.position, Vector2(frame.position.x, frame.end.y), edge)
				draw_line(Vector2(frame.end.x, frame.position.y), frame.end, edge)
			draw_line(Vector2(inset.position.x, inset.end.y), inset.end, Palettes.color(palette_id, "border_bright"))
		super._draw()

	func register_draw_mode() -> int:
		var hot := _hover and _hover_key.is_empty()
		if _pressed and _pressed_key.is_empty():
			return BaseButton.DRAW_HOVER_PRESSED if hot else BaseButton.DRAW_PRESSED
		return BaseButton.DRAW_HOVER if hot else BaseButton.DRAW_NORMAL

	func _draw_register(rect: Rect2, label: String, font: Font, _ink: Color, _border: Color) -> void:
		Draw.draw_compact_button(self, rect.grow(-1.0), label, palette_id, font, FONT_SIZE, register_draw_mode())

	func _gui_input(event: InputEvent) -> void:
		var before := register_draw_mode()
		super._gui_input(event)
		if before != register_draw_mode():
			queue_redraw()

class TactileMaintenance:
	extends "res://ui/maintenance_toggle.gd"
	const Draw = preload("res://ui/instrumentation/instrument_draw.gd")

	func lamp_on() -> bool:
		return available and engaged

	func _draw() -> void:
		var rect := Rect2(1, 2, size.x - 2, size.y - 4)
		var mode := BaseButton.DRAW_NORMAL
		if not available:
			mode = BaseButton.DRAW_DISABLED
		elif _held:
			mode = BaseButton.DRAW_HOVER_PRESSED if _hover else BaseButton.DRAW_PRESSED
		elif _hover:
			mode = BaseButton.DRAW_HOVER
		Draw.draw_compact_button(self, rect, "MAINTENANCE", palette_id, get_theme_default_font(), 10, mode, "MODE", true, lamp_on(), 6.0)
		# Keep the maintenance motif in narrow mounting shoulders, not on the cap.
		if rect.size.x >= 32 and rect.size.y >= 28:
			Style.striped_cap(self, Rect2(rect.position + Vector2(2, 2), Vector2(5, rect.size.y - 4)), palette_id, available, Style.CapEdge.RIGHT)
			Style.striped_cap(self, Rect2(rect.end.x - 7, rect.position.y + 2, 5, rect.size.y - 4), palette_id, available, Style.CapEdge.LEFT)

class Fascia:
	extends Control
	signal selected(slot: int)
	signal alert_selected(key: String)
	signal maintenance_requested
	signal time_requested
	const P = preload("res://ui/palettes.gd")
	const ExecutionIndicator = preload("res://ui/instrumentation/execution_indicator.gd")
	const CommandButton = preload("res://ui/command_button.gd")
	const Softkey = preload("res://ui/instrumentation/instrument_softkey.gd")
	const AlertBar = preload("res://ui/alert_bar.gd")
	const MaintenanceToggle = preload("res://ui/maintenance_toggle.gd")
	const SHELL_HEIGHT := 108.0
	const KEY_HEIGHT := 38.0
	const KEY_BOTTOM := 5.0
	const ALERT_HEIGHT := 38.0
	const STATUS_TOP := 44.0
	const SYS := ["MAIN", "ELECTRICAL", "COMMS", "", "LOGISTICS", "DATA", "CONFIG"]
	var variant := 0
	var palette_id := "phosphor"
	var alert_bar: TactileAlertBar
	var maintenance: TactileMaintenance
	var activity: ExecutionIndicator
	var keys: Array[Softkey] = []
	var status_row: HBoxContainer
	var key_row: HBoxContainer
	var center_group: HBoxContainer
	var notice: Label
	var time_status: CommandButton
	var fps: Label
	var _activity_width := 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(936, 140)
		clip_contents = true
		alert_bar = TactileAlertBar.new()
		alert_bar.matched_rim = variant == 1
		add_child(alert_bar)
		alert_bar.open_requested.connect(func(key: String) -> void: alert_selected.emit(key))
		maintenance = TactileMaintenance.new()
		add_child(maintenance)
		maintenance.requested.connect(func() -> void: maintenance_requested.emit())
		status_row = HBoxContainer.new()
		status_row.add_theme_constant_override("separation", 6)
		status_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(status_row)
		var left := Control.new()
		left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		left.mouse_filter = Control.MOUSE_FILTER_IGNORE
		status_row.add_child(left)
		activity = ExecutionIndicator.new()
		left.add_child(activity)
		activity.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
		activity.offset_top = -8
		activity.offset_bottom = 8
		activity.offset_right = activity.serial_housing_width()
		center_group = HBoxContainer.new()
		center_group.add_theme_constant_override("separation", 16)
		center_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
		status_row.add_child(center_group)
		time_status = CommandButton.new()
		time_status.focus_mode = Control.FOCUS_NONE
		time_status.custom_minimum_size.y = 16
		time_status.add_theme_font_size_override("font_size", 10)
		center_group.add_child(time_status)
		time_status.command_pressed.connect(func() -> void: time_requested.emit())
		fps = Label.new()
		fps.text = "60 FPS"
		fps.add_theme_font_size_override("font_size", 11)
		fps.mouse_filter = Control.MOUSE_FILTER_IGNORE
		center_group.add_child(fps)
		var right := Control.new()
		right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		right.mouse_filter = Control.MOUSE_FILTER_IGNORE
		status_row.add_child(right)
		notice = Label.new()
		notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		notice.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		notice.clip_text = true
		notice.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		notice.add_theme_font_size_override("font_size", 11)
		notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
		right.add_child(notice)
		notice.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		notice.offset_right = -4.0
		key_row = HBoxContainer.new()
		key_row.add_theme_constant_override("separation", 5)
		key_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(key_row)
		for index in range(SYS.size()):
			var key := Softkey.new()
			key.custom_minimum_size.y = KEY_HEIGHT
			key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			key_row.add_child(key)
			key.configure(SYS[index], "F%d" % (index + 15), "")
			key.command_pressed.connect(func() -> void: selected.emit(index))
			keys.append(key)
		keys[0].resized.connect(_fit_activity)
		resized.connect(_layout)
		_layout()
		_fit_activity.call_deferred()
		set_palette(palette_id)

	func _fit_activity() -> void:
		var width := keys[0].size.x
		if width <= 0.0:
			return
		activity.fit_width(width)
		activity.offset_right = activity.serial_housing_width()
		_activity_width = activity.serial_housing_width()
		queue_redraw()

	func status_display_rect() -> Rect2:
		var x := 8.0 + _activity_width + 5.0
		return Rect2(x, size.y - SHELL_HEIGHT + STATUS_TOP, maxf(0, size.x - 8.0 - x), 18.0)

	func configure_time(rate: int, paused: bool) -> void:
		time_status.text = "TIME %d× / PAUSED" % rate if paused else "TIME %d×" % rate
		time_status.set_command_binding(["time_rate", 5 if rate == 1 else 1])

	func _layout() -> void:
		var y := size.y - SHELL_HEIGHT
		# Equal plate clearance between upper boundary and status recess.
		var alert_y := y + (STATUS_TOP - ALERT_HEIGHT) * 0.5
		alert_bar.position = Vector2(8, alert_y)
		alert_bar.size = Vector2(maxf(0, size.x - 16 - MaintenanceToggle.WIDTH - 6), ALERT_HEIGHT)
		maintenance.position = Vector2(size.x - 8 - MaintenanceToggle.WIDTH, alert_y)
		maintenance.size = Vector2(MaintenanceToggle.WIDTH, ALERT_HEIGHT)
		status_row.position = Vector2(8, y + STATUS_TOP + 1.0)
		status_row.size = Vector2(maxf(0, size.x - 16), 16)
		key_row.position = Vector2(8, size.y - KEY_BOTTOM - KEY_HEIGHT)
		key_row.size = Vector2(maxf(0, size.x - 16), KEY_HEIGHT)
		queue_redraw()

	func _style_command(button: Button) -> void:
		# Match PR86's installed 10 px TIME cap and palette state roles.
		var roles := {"normal": ["panel", "border"], "hover": ["panel_alt", "border_bright"],
			"pressed": ["active_bg", "accent"], "hover_pressed": ["active_bg", "accent"],
			"disabled": ["background", "border"]}
		for mode in roles:
			var style := P.style(palette_id, roles[mode][0], roles[mode][1])
			style.content_margin_top = 0
			style.content_margin_bottom = 0
			style.content_margin_left = 5
			style.content_margin_right = 5
			button.add_theme_stylebox_override(mode, style)

	func set_palette(id: String) -> void:
		palette_id = id
		alert_bar.apply_palette(id)
		maintenance.apply_palette(id)
		activity.set_palette(id)
		for key in keys:
			if key.palette_id != id:
				key.palette_id = id
				key.queue_redraw()
		_style_command(time_status)
		queue_redraw()

	func set_navigation(slot: int) -> void:
		for index in range(keys.size()):
			var key := keys[index]
			var caption: String = SYS[index]
			var active := index == slot
			if key.command != caption:
				key.configure(caption, key.key_hint, "")
			key.set_command_binding([index, caption] if not caption.is_empty() else [])
			if key.subsystem_active != active:
				key.subsystem_active = active
				key.queue_redraw()

	func _draw() -> void:
		var y := size.y - SHELL_HEIGHT
		if size.x < 32 or y < 0:
			return
		var bg := P.color(palette_id, "background")
		var panel := P.color(palette_id, "panel")
		var face := P.color(palette_id, "panel_alt")
		var edge := P.color(palette_id, "border")
		var light := P.color(palette_id, "border_bright")
		var plate := panel.lerp(face, 0.45)
		draw_rect(Rect2(Vector2.ZERO, size), bg)
		draw_line(Vector2(16, 8), Vector2(size.x - 38, 8), edge)
		draw_string(P.technical_font(), Vector2(16, 22), "ELECTRICAL / INSTRUMENT WORKSPACE", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, P.color(palette_id, "muted"))
		# The display edge closes the plate; no lower enclosing rule.
		draw_rect(Rect2(0, y, size.x, SHELL_HEIGHT), plate)
		draw_line(Vector2(0, y + 0.5), Vector2(size.x, y + 0.5), edge if variant == 2 else light)
		# Alert recess ends before both plate-mounted commands.
		var display := status_display_rect()
		if display.size.x > 4:
			draw_rect(display, panel)
			var inset := display.grow(-1.0)
			draw_rect(inset, bg)
			if variant == 1:
				draw_line(display.position, Vector2(display.end.x, display.position.y), edge)
				draw_line(display.position, Vector2(display.position.x, display.end.y), edge)
				draw_line(Vector2(display.end.x, display.position.y), display.end, edge)
			draw_line(Vector2(inset.position.x, inset.end.y), inset.end, light)

func _ready() -> void:
	add_theme_constant_override("separation", 6)
	_label("09 / SHARED CONSOLE FASCIA", 17)
	_label("B2.1 BASELINE / centered alert row / two local refinements", 12)
	var controls := HBoxContainer.new()
	add_child(controls)
	var alerts := OptionButton.new()
	for title in ["NO ALERTS", "SINGLE ALERT", "MULTIPLE ALERTS", "OVERFLOW / STALE"]:
		alerts.add_item(title)
	alerts.select(alert_case)
	controls.add_child(alerts)
	alerts.item_selected.connect(set_alert_case)
	maintenance_choice = OptionButton.new()
	for title in ["MAINT: OFF", "MAINT: ON", "MAINT: UNAVAILABLE"]:
		maintenance_choice.add_item(title)
	controls.add_child(maintenance_choice)
	maintenance_choice.item_selected.connect(set_maintenance)
	var fps_toggle := CheckButton.new()
	fps_toggle.text = "FPS"
	fps_toggle.button_pressed = true
	controls.add_child(fps_toggle)
	fps_toggle.toggled.connect(set_fps_visible)
	var notice_toggle := CheckButton.new()
	notice_toggle.text = "NOTICE"
	controls.add_child(notice_toggle)
	notice_toggle.toggled.connect(set_notice_visible)
	pause_button = Button.new()
	pause_button.text = "PAUSE"
	controls.add_child(pause_button)
	pause_button.pressed.connect(func() -> void: set_paused(not paused))
	feedback = _label("WORKSHOP / Click alerts, maintenance, TIME or MFD keys to compare feedback", 11)
	for index in range(TITLES.size()):
		_label(TITLES[index], 13)
		var sample := Fascia.new()
		sample.variant = index
		add_child(sample)
		samples.append(sample)
		sample.selected.connect(_select_slot)
		sample.alert_selected.connect(_alert_feedback)
		sample.maintenance_requested.connect(func() -> void: set_maintenance(0 if maintenance_state == 1 else 1))
		sample.time_requested.connect(func() -> void: set_time_rate(5 if time_rate == 1 else 1))
	_label("SIDE RAIL / APPROVED NATIVE 23 × 69 / 99 PX PITCH", 13)
	var rail := Control.new()
	rail.custom_minimum_size.y = 267
	rail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rail)
	for index in range(3):
		var key := Softkey.new()
		key.vertical = true
		rail.add_child(key)
		key.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		key.offset_left = -25
		key.offset_right = -2
		key.offset_top = index * 99.0
		key.offset_bottom = key.offset_top + 69
		var caption: String = ["BACK", "DETAIL", ""][index]
		key.configure(caption, "F%d" % (24 - index), "")
		key.set_command_binding([caption] if not caption.is_empty() else [])
		key.command_pressed.connect(func() -> void: feedback.text = "WORKSHOP / SIDE: " + caption)
		side_keys.append(key)
	timer = Timer.new()
	timer.wait_time = 0.35
	add_child(timer)
	timer.timeout.connect(advance_phase)
	visibility_changed.connect(_sync_timer)
	set_palette(palette_id)
	set_alert_case(alert_case)
	set_maintenance(maintenance_state)
	set_time_rate(time_rate)
	for sample in samples:
		sample.set_navigation(selected_slot)
	_sync_timer()

func _label(value: String, fs: int) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", fs)
	add_child(label)
	return label

func set_palette(id: String) -> void:
	palette_id = id
	for sample in samples:
		sample.set_palette(id)
	for key in side_keys:
		if key.palette_id != id:
			key.palette_id = id
			key.queue_redraw()

func _record(key: String, caption: String, severity: int, stale: bool = false) -> Dictionary:
	return {"key": key, "caption": caption, "severity": severity, "observation": Alerts.Observation.STALE if stale else Alerts.Observation.CONFIRMED}

func set_alert_case(value: int) -> void:
	alert_case = clampi(value, 0, 3)
	var records: Array[Dictionary] = []
	if alert_case >= 2:
		records.append(_record("gen", "GENERATOR FAULT", Alerts.Severity.WARNING))
	if alert_case >= 1:
		records.append(_record("comms", "EXTERNAL COMMS LOST", Alerts.Severity.CAUTION))
	if alert_case == 3:
		records.append(_record("reserve", "LOW RESERVE", Alerts.Severity.CAUTION, true))
		for i in range(5):
			records.append(_record("adv%d" % i, "EQUIPMENT CHECK %02d" % (i + 1), Alerts.Severity.ADVISORY))
	for sample in samples:
		sample.alert_bar.refresh(records)

func set_maintenance(value: int) -> void:
	maintenance_state = clampi(value, 0, 2)
	maintenance_choice.select(maintenance_state)
	for sample in samples:
		sample.maintenance.configure(maintenance_state != 2, maintenance_state == 1)

func set_fps_visible(value: bool) -> void:
	fps_visible = value
	for sample in samples:
		sample.fps.visible = value

func set_notice_visible(value: bool) -> void:
	notice_visible = value
	for sample in samples:
		sample.notice.text = "DISPLAY LIMIT / TEST" if value else ""

func _select_slot(slot: int) -> void:
	selected_slot = slot
	for sample in samples:
		sample.set_navigation(selected_slot)
	feedback.text = "WORKSHOP / SUBSYSTEM: " + Fascia.SYS[slot]

func set_time_rate(value: int) -> void:
	time_rate = 5 if value == 5 else 1
	for sample in samples:
		sample.configure_time(time_rate, paused)

func _alert_feedback(key: String) -> void:
	feedback.text = "WORKSHOP / ALERT REGISTER" if key.is_empty() else "WORKSHOP / ALERT: " + key

func set_paused(value: bool) -> void:
	if paused == value:
		return
	paused = value
	pause_button.text = "RESUME" if paused else "PAUSE"
	for sample in samples:
		sample.configure_time(time_rate, paused)
	_sync_timer()

func _sync_timer() -> void:
	if timer == null:
		return
	if paused or not is_visible_in_tree():
		timer.stop()
	elif timer.is_stopped():
		timer.start()

func advance_phase() -> void:
	if paused or not is_visible_in_tree():
		return
	phase = (phase + 1) % 128
	for sample in samples:
		sample.activity.set_phase(phase)
