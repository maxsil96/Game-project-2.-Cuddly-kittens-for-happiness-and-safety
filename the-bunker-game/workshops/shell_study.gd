extends VBoxContainer
## Approved B2.1 reference assembly with synthetic fixtures. No station commands.
const P = preload("res://ui/palettes.gd")
const Alerts = preload("res://simulation/station_alerts.gd")
const Softkey = preload("res://ui/instrumentation/instrument_softkey.gd")
var palette_id := "phosphor"
var sample: Fascia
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

# Use the approved production-capable painters directly; no copied artwork.
class Fascia:
	extends Control
	signal selected(slot: int)
	signal alert_selected(key: String)
	signal maintenance_requested
	signal time_requested
	const P = preload("res://ui/palettes.gd")
	const ExecutionIndicator = preload("res://ui/instrumentation/execution_indicator.gd")
	const CommandButton = preload("res://ui/command_button.gd")
	const StationClock = preload("res://ui/instrumentation/station_clock.gd")
	const Softkey = preload("res://ui/instrumentation/instrument_softkey.gd")
	const TactileAlertBar = preload("res://ui/instrumentation/instrument_alert_bar.gd")
	const TactileMaintenance = preload("res://ui/instrumentation/instrument_maintenance_toggle.gd")
	const Console = preload("res://ui/instrumentation/console_fascia.gd")
	const SHELL_HEIGHT := Console.HEIGHT
	const KEY_HEIGHT := 38.0
	const KEY_BOTTOM := Console.KEY_BOTTOM
	const ALERT_HEIGHT := Console.ALERT_HEIGHT
	const STATUS_TOP := Console.STATUS_TOP
	const SYS := ["MAIN", "ELECTRICAL", "COMMS", "", "LOGISTICS", "DATA", "CONFIG"]
	var palette_id := "phosphor"
	var alert_bar: TactileAlertBar
	var maintenance: TactileMaintenance
	var activity: ExecutionIndicator
	var station_clock: StationClock
	var keys: Array[Softkey] = []
	var status_row: HBoxContainer
	var key_row: HBoxContainer
	var center_group: HBoxContainer
	var notice: Label
	var time_status: CommandButton
	var fps: Label
	var _activity_width := 0.0
	var _time_accelerated := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(936, 140)
		clip_contents = true
		alert_bar = TactileAlertBar.new()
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
		station_clock = StationClock.new()
		station_clock.activity = activity
		left.add_child(station_clock)
		# Fixed illustrative timestamp, no live station dependency.
		station_clock.set_datetime({"year": 2042, "month": 6, "day": 21, "hour": 12, "minute": 34, "second": 56})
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
		notice.offset_right = -Console.NOTICE_INSET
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
		return Console.status_rect(Console.MARGIN + _activity_width, size.y - SHELL_HEIGHT + STATUS_TOP, size.x - Console.MARGIN)

	func configure_time(rate: int, paused: bool) -> void:
		var accelerated := rate == 5
		if accelerated != _time_accelerated:
			_time_accelerated = accelerated
			Console.style_status_command(time_status, palette_id, _time_accelerated)
		time_status.text = "TIME %d× / PAUSED" % rate if paused else "TIME %d×" % rate
		time_status.set_command_binding(["time_rate", 5 if rate == 1 else 1])

	func _layout() -> void:
		var y := size.y - SHELL_HEIGHT
		# Equal plate clearance between upper boundary and status recess.
		var alert_y := Console.alert_top(y, y + STATUS_TOP)
		alert_bar.position = Vector2(8, alert_y)
		alert_bar.size = Vector2(maxf(0, size.x - 16 - TactileMaintenance.WIDTH - 6), ALERT_HEIGHT)
		maintenance.position = Vector2(size.x - 8 - TactileMaintenance.WIDTH, alert_y)
		maintenance.size = Vector2(TactileMaintenance.WIDTH, ALERT_HEIGHT)
		status_row.position = Vector2(8, y + STATUS_TOP + 1.0)
		status_row.size = Vector2(maxf(0, size.x - 16), 16)
		key_row.position = Vector2(8, size.y - KEY_BOTTOM - KEY_HEIGHT)
		key_row.size = Vector2(maxf(0, size.x - 16), KEY_HEIGHT)
		queue_redraw()

	func set_palette(id: String) -> void:
		palette_id = id
		alert_bar.apply_palette(id)
		maintenance.apply_palette(id)
		activity.set_palette(id)
		for key in keys:
			if key.palette_id != id:
				key.palette_id = id
				key.queue_redraw()
		Console.style_status_command(time_status, id, _time_accelerated)
		fps.add_theme_color_override("font_color", P.color(id, "muted"))
		station_clock.apply_palette(id)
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
		var edge := P.color(palette_id, "border")
		draw_rect(Rect2(Vector2.ZERO, size), bg)
		draw_line(Vector2(16, 8), Vector2(size.x - 38, 8), edge)
		draw_string(P.technical_font(), Vector2(16, 22), "ELECTRICAL / INSTRUMENT WORKSPACE", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, P.color(palette_id, "muted"))
		Console.draw_plate(self, Rect2(0, y, size.x, SHELL_HEIGHT), palette_id)
		Console.draw_recess(self, status_display_rect(), palette_id, 1.0)

func _ready() -> void:
	add_theme_constant_override("separation", 6)
	_label("09 / SHARED CONSOLE FASCIA", 17)
	_label("B2.1 APPROVED / centered alert row / shared production artwork", 12)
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
	feedback = _label("WORKSHOP / Click alerts, maintenance, TIME or MFD keys to inspect feedback", 11)
	_label("B2.1 / APPROVED OPEN-BOTTOM FASCIA", 13)
	sample = Fascia.new()
	add_child(sample)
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
	sample.alert_bar.refresh(records)

func set_maintenance(value: int) -> void:
	maintenance_state = clampi(value, 0, 2)
	maintenance_choice.select(maintenance_state)
	sample.maintenance.configure(maintenance_state != 2, maintenance_state == 1)

func set_fps_visible(value: bool) -> void:
	fps_visible = value
	sample.fps.visible = value

func set_notice_visible(value: bool) -> void:
	notice_visible = value
	sample.notice.text = "DISPLAY LIMIT / TEST" if value else ""

func _select_slot(slot: int) -> void:
	selected_slot = slot
	sample.set_navigation(selected_slot)
	feedback.text = "WORKSHOP / SUBSYSTEM: " + Fascia.SYS[slot]

func set_time_rate(value: int) -> void:
	time_rate = 5 if value == 5 else 1
	sample.configure_time(time_rate, paused)

func _alert_feedback(key: String) -> void:
	feedback.text = "WORKSHOP / ALERT REGISTER" if key.is_empty() else "WORKSHOP / ALERT: " + key

func set_paused(value: bool) -> void:
	if paused == value:
		return
	paused = value
	pause_button.text = "RESUME" if paused else "PAUSE"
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
	sample.activity.set_phase(phase)
