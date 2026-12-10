extends VBoxContainer
## Exploratory station-execution indicators. Synthetic, bounded workshop timing.
## No production shell, station commands or telemetry dependencies.
const P = preload("res://ui/palettes.gd")
const Softkey = preload("res://ui/instrumentation/instrument_softkey.gd")
const TITLES := ["A / SEQUENTIAL", "D / HEARTBEAT", "E / SCANNER", "F / CYCLE COUNTER", "R2 / SERIAL WORD"]
const SERIAL_STUDY := 4
# Common period of the 4, 14, 100 and 128 step patterns.
const PHASE_PERIOD := 22400
const LABELS := ["SYS ACT", "WATCH", "SCAN", "CYCLE", "COMP ACT"]
const PERIODS := [0.7, 0.35, 0.18]
var palette_id := "phosphor"
var phase := 0
var paused := false
var selected := SERIAL_STUDY
var timer: Timer
var samples: Array[Indicator] = []
var preview: Indicator
var preview_keys: Array[Softkey] = []
var choices: Array[Button] = []
var pause_button: Button
var run_status: Label

class Indicator:
	extends Control
	const P = preload("res://ui/palettes.gd")
	const Typography = preload("res://ui/instrumentation/instrument_typography.gd")
	# Exact circular word from VISUAL_DIRECTION.md.
	const SERIAL_LEGEND := "COMP ACT"
	const SERIAL_BITS := "10000110010001110000100101000110000100111001000001101000010011000100000111010001100100001101001000001110001001100001000110010000"
	var palette_id := "phosphor"
	var study := 0
	var phase := 0
	var large := false

	# Measure static housing geometry once per specimen size, not each tick.
	var serial_text_width := 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)
		serial_text_width = ceilf(P.technical_font().get_string_size(SERIAL_LEGEND, HORIZONTAL_ALIGNMENT_LEFT, -1, 15 if large else 10).x)
		_refresh_minimum()

	func serial_divider_x() -> float:
		var scale_factor := 1.5 if large else 1.0
		return 8.0 * scale_factor + serial_text_width

	func serial_housing_width() -> float:
		var scale_factor := 1.5 if large else 1.0
		return serial_divider_x() + 101.0 * scale_factor

	func _refresh_minimum() -> void:
		if study == 4:
			custom_minimum_size.x = serial_housing_width()
		else:
			custom_minimum_size.x = 218.0 if large else 140.0

	func visual_phase(value: int) -> int:
		match study:
			0: return value % 4
			1: return floori(float(value % 4) / 2.0)
			2: return value % 14
			4: return serial_mask(value)
			_: return value % 100

	# Bit i corresponds to the ith visible cell from the left. Increasing
	# phase shifts the displayed word right; use positive modulo at wrap.
	static func serial_mask(value: int) -> int:
		var mask := 0
		for i in range(10):
			if SERIAL_BITS.unicode_at(posmod(i - value, SERIAL_BITS.length())) == 49:
				mask |= 1 << i
		return mask

	func set_phase(value: int) -> void:
		var old := visual_phase(phase)
		phase = value
		if old != visual_phase(phase):
			queue_redraw()

	func set_study(value: int) -> void:
		if study != value:
			study = value
			_refresh_minimum()
			queue_redraw()

	func set_palette(id: String) -> void:
		if palette_id != id:
			palette_id = id
			queue_redraw()

	func _lamp(rect: Rect2, level: int, edge: Color, off: Color, accent: Color, bright: Color) -> void:
		var fill := accent if level == 2 else (off.lerp(accent, 0.42) if level == 1 else off)
		draw_rect(rect, fill)
		draw_rect(rect, edge, false)
		if level == 2:
			draw_line(rect.position + Vector2(1, 1), Vector2(rect.end.x - 1, rect.position.y + 1), bright)

	func _draw() -> void:
		var bg := P.color(palette_id, "background")
		var edge := P.color(palette_id, "border")
		var off := P.color(palette_id, "panel_alt")
		var accent := P.color(palette_id, "accent")
		var bright := P.color(palette_id, "text_bright")
		if study == 4:
			_draw_serial(bg, edge, off, accent)
			return
		var fs := 15 if large else 11
		var graphic_x := 85.0 if large else 53.0
		var graphic_w := 126.0 if large else 78.0
		var h := 22.0 if large else 12.0
		var y := (size.y - h) * 0.5
		var font := P.technical_font()
		var baseline := (size.y - font.get_height(fs)) * 0.5 + font.get_ascent(fs)
		var legend: String = ["SYS ACT", "WATCH", "SCAN", "CYCLE"][study]
		Typography.draw_label(self, Vector2(0, baseline), legend, palette_id, fs, "muted")
		var track := Rect2(graphic_x, y, graphic_w, h)
		draw_rect(track, bg.darkened(0.35))
		draw_rect(track, edge, false)
		var inner := track.grow(-2.0)
		var p := visual_phase(phase)
		match study:
			0, 1, 2:
				var count: int = [4, 2, 8][study]
				var active := p
				var trail := -1
				if study == 2:
					active = p if p <= 7 else 14 - p
					var previous := (p + 13) % 14
					trail = previous if previous <= 7 else 14 - previous
				var pitch := inner.size.x / count
				for i in range(count):
					var level := 2 if i == active else (1 if i == trail else 0)
					var lamp := Rect2(inner.position + Vector2(i * pitch, 0), Vector2(pitch - 2, inner.size.y))
					_lamp(lamp, level, edge, off, accent, bright)
			3:
				var number_size := 17 if large else 10
				var number_baseline := y + h - (3.0 if large else 1.0)
				Typography.draw_readout(self, Vector2(graphic_x + (42 if large else 27), number_baseline), "%02d" % p, palette_id, number_size, "accent", 36 if large else 22)
				var lamp := Rect2(Vector2(track.end.x - (27 if large else 17), inner.position.y), Vector2(22 if large else 12, inner.size.y))
				_lamp(lamp, 2 if p % 2 == 0 else 0, edge, off, accent, bright)

	func _draw_serial(bg: Color, edge: Color, off: Color, accent: Color) -> void:
		# Selected B housing. Legend-to-divider gap is measured, not fixed.
		var magnification := 1.5 if large else 1.0
		var top := (size.y - 16.0 * magnification) * 0.5
		var fs := 15 if large else 10
		var font := P.technical_font()
		var baseline := (size.y - font.get_height(fs)) * 0.5 + font.get_ascent(fs)
		var housing_width := serial_housing_width()
		var divider := serial_divider_x()
		var track_x := divider + 3.0 * magnification
		var panel := P.color(palette_id, "panel")
		var light := P.color(palette_id, "border_bright")
		var bright := P.color(palette_id, "text_bright")
		draw_rect(Rect2(Vector2(0.5, top + 0.5), Vector2(housing_width - 1.0, 16.0 * magnification - 1.0)), panel)
		draw_rect(Rect2(Vector2(0.5, top + 0.5), Vector2(housing_width - 1.0, 16.0 * magnification - 1.0)), edge, false)
		draw_rect(Rect2(Vector2(2, top + 2.0 * magnification), Vector2(housing_width - 4.0, 12.0 * magnification)), bg)
		draw_line(Vector2(2, top + 14.0 * magnification), Vector2(housing_width - 2, top + 14.0 * magnification), light, 1.0)
		draw_string(font, Vector2(5.0 * magnification, baseline), SERIAL_LEGEND, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, bright)
		draw_line(Vector2(divider, top + 3.0 * magnification), Vector2(divider, top + 13.0 * magnification), edge)
		draw_rect(Rect2(Vector2(track_x, top + 3.0 * magnification), Vector2(95, 10) * magnification), panel)
		var mask := serial_mask(phase)
		for i in range(10):
			var cell := Rect2(Vector2(track_x + (3 + i * 9) * magnification, top + 4 * magnification), Vector2(7, 8) * magnification)
			draw_rect(cell, accent if mask & (1 << i) else off)

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	_label(self, "08 / STATION EXECUTION INDICATORS", 17)
	_label(self, "EXPLORATORY / synthetic clock, no live telemetry", 12)
	var controls := HBoxContainer.new()
	add_child(controls)
	var speed := OptionButton.new()
	for legend in ["SLOW / 700 ms", "NORMAL / 350 ms", "FAST / 180 ms"]:
		speed.add_item(legend)
	speed.select(1)
	controls.add_child(speed)
	speed.item_selected.connect(_set_speed)
	pause_button = Button.new()
	pause_button.text = "PAUSE"
	controls.add_child(pause_button)
	pause_button.pressed.connect(func() -> void: set_paused(not paused))
	run_status = _label(controls, "STATION EXECUTION / RUNNING", 12)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 8)
	add_child(grid)
	for index in range(TITLES.size()):
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(cell)
		var pick := Button.new()
		pick.text = TITLES[index]
		pick.toggle_mode = true
		cell.add_child(pick)
		choices.append(pick)
		pick.pressed.connect(select_study.bind(index))
		var sample := Indicator.new()
		sample.study = index
		sample.large = true
		sample.custom_minimum_size = Vector2(218, 34)
		cell.add_child(sample)
		samples.append(sample)
		_label(cell, ["Four-step supervisory sequence", "Alternating watchdog phase lamps", "Bidirectional scan with one trailing light", "Two-digit cycle index and phase lamp", "128-bit circular word / left to right"][index], 11)
	_label(self, "FOOTER CONTEXT / SELECT A SPECIMEN ABOVE", 13)
	var alert := PanelContainer.new()
	alert.custom_minimum_size.y = 38
	add_child(alert)
	var alert_text := _label(alert, "ALERTS    [EXTERNAL COMMS LOST]                                      MAINTENANCE", 12)
	alert_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var footer := HBoxContainer.new()
	footer.custom_minimum_size.y = 16
	add_child(footer)
	preview = Indicator.new()
	preview.custom_minimum_size = Vector2(140, 16)
	footer.add_child(preview)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)
	_label(footer, "STATION TIME / 1×", 11)
	var keys := HBoxContainer.new()
	keys.add_theme_constant_override("separation", 5)
	add_child(keys)
	var captions := ["MAIN", "ELECTRICAL", "COMMS", "", "LOGISTICS", "DATA", "CONFIG"]
	for i in range(captions.size()):
		var key := Softkey.new()
		key.custom_minimum_size.y = 38
		key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		key.mouse_filter = Control.MOUSE_FILTER_IGNORE
		keys.add_child(key)
		key.configure(captions[i], "F%d" % (i + 15), "")
		key.subsystem_active = i == 1
		preview_keys.append(key)
	_label(self, "Native-height footer row / illustrative alert and time text / non-interactive keys", 11)
	timer = Timer.new()
	timer.wait_time = PERIODS[1]
	add_child(timer)
	timer.timeout.connect(advance_phase)
	visibility_changed.connect(_sync_timer)
	select_study(SERIAL_STUDY)
	_sync_timer()

func _label(parent: Control, value: String, fs: int) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", fs)
	parent.add_child(label)
	return label

func select_study(index: int) -> void:
	selected = clampi(index, 0, TITLES.size() - 1)
	for i in range(choices.size()):
		choices[i].set_pressed_no_signal(i == selected)
	preview.set_study(selected)
	preview.set_phase(phase)

func set_palette(id: String) -> void:
	palette_id = id
	for sample in samples:
		sample.set_palette(id)
	preview.set_palette(id)
	for key in preview_keys:
		if key.palette_id != id:
			key.palette_id = id
			key.queue_redraw()

func set_paused(value: bool) -> void:
	if paused == value:
		return
	paused = value
	pause_button.text = "RESUME" if paused else "PAUSE"
	run_status.text = "STATION EXECUTION / PAUSED" if paused else "STATION EXECUTION / RUNNING"
	_sync_timer()

func _set_speed(index: int) -> void:
	timer.wait_time = PERIODS[index]
	if not timer.is_stopped():
		timer.start()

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
	phase = (phase + 1) % PHASE_PERIOD
	for sample in samples:
		sample.set_phase(phase)
	preview.set_phase(phase)
