extends Control
## Standalone presentation laboratory. No simulation or production navigation.

const P = preload("res://ui/palettes.gd")
var palette_id := "phosphor"
var specimens: Array = []
var matrix: PanelSample
var meters: PanelSample
var latch: Specimen
var feedback: Label
var presses := 0
var variant_pickers: Dictionary = {}
var quick_variant_buttons: Dictionary = {}

class Specimen:
	extends Button
	const P = preload("res://ui/palettes.gd")
	var palette_id := "phosphor"
	var forced_mode := -1
	var lamp := false
	var variant := 0

	func _ready() -> void:
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
			add_theme_stylebox_override(state, StyleBoxEmpty.new())
		for role in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_disabled_color", "font_focus_color"]:
			add_theme_color_override(role, Color.TRANSPARENT)
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)
		button_down.connect(queue_redraw)
		button_up.connect(queue_redraw)
		focus_entered.connect(queue_redraw)
		focus_exited.connect(queue_redraw)
		toggled.connect(func(_on: bool) -> void: queue_redraw())

	func _draw() -> void:
		var mode := get_draw_mode() if forced_mode < 0 else forced_mode
		var depressed := mode == DRAW_PRESSED or mode == DRAW_HOVER_PRESSED
		var unavailable := mode == DRAW_DISABLED
		var bg := P.color(palette_id, "background")
		var rim := P.color(palette_id, "border")
		var light := P.color(palette_id, "border_bright")
		var dark := bg.darkened(0.55)
		var face := P.color(palette_id, "panel_alt")
		if mode == DRAW_HOVER or mode == DRAW_HOVER_PRESSED:
			face = P.color(palette_id, "active_bg")
		if unavailable:
			face = bg.lerp(face, 0.4)
			light = rim
		var outer := Rect2(Vector2(0.5, 0.5), size - Vector2.ONE)
		var recess := outer.grow(-4.0)
		var cap := recess.grow(-3.0)
		var bevel := 2.0
		if variant == 1: # Low-profile machined key.
			recess = outer.grow(-2.0)
			cap = recess.grow(-1.0)
			bevel = 1.0
		elif variant == 2: # Molded cap with visible travel.
			recess = outer.grow(-3.0)
			cap = Rect2(7, 7 if depressed else 4, size.x - 14, size.y - 14)
			bevel = 3.0
		elif variant == 3: # Sealed membrane control.
			recess = outer.grow(-2.0)
			cap = recess.grow(-3.0)
			bevel = 1.0
		draw_rect(outer, bg)
		draw_rect(outer, rim, false, 1.0)
		draw_rect(recess, dark)
		draw_rect(recess, rim, false, 1.0)
		if variant == 2:
			draw_rect(cap.grow(3.0), rim)
		if variant == 3:
			var a := cap.position
			var b := cap.end
			var points := PackedVector2Array([a + Vector2(4, 0), Vector2(b.x - 4, a.y), Vector2(b.x, a.y + 4), b - Vector2(0, 4), b - Vector2(4, 0), Vector2(a.x + 4, b.y), Vector2(a.x, b.y - 4), a + Vector2(0, 4)])
			draw_colored_polygon(points, face)
			points.append(points[0])
			draw_polyline(points, dark if depressed else light, 1.0, true)
			draw_line(Vector2(a.x + 8, b.y - 3), Vector2(b.x - 8, b.y - 3), light if depressed else rim, 2.0)
		else:
			draw_rect(cap, face)
		var hi := dark if depressed else light
		var lo := light if depressed else dark
		if variant != 3:
			draw_line(cap.position, Vector2(cap.end.x, cap.position.y), hi, bevel)
			draw_line(cap.position, Vector2(cap.position.x, cap.end.y), hi, bevel)
			draw_line(Vector2(cap.position.x, cap.end.y), cap.end, lo, bevel)
			draw_line(Vector2(cap.end.x, cap.position.y), cap.end, lo, bevel)
		if lamp:
			var lamp_color := P.color(palette_id, "accent") if button_pressed else face.lerp(rim, 0.23)
			draw_rect(Rect2(Vector2(size.x * 0.5 - 16.0, cap.position.y + 5.0), Vector2(32.0, 4.0)), lamp_color)
		var font := P.technical_font()
		var fs := get_theme_font_size("font_size")
		var ink := P.color(palette_id, "muted" if unavailable else "text_bright")
		var offset := 1.0 if depressed else 0.0
		var baseline := cap.position.y + (cap.size.y - font.get_height(fs)) * 0.5 + font.get_ascent(fs) + offset
		if lamp and variant != 0:
			baseline += 4.0
		draw_string(font, Vector2(0, baseline), text, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, ink)
		if has_focus() and forced_mode < 0:
			draw_rect(outer.grow(-2.0), P.color(palette_id, "accent"), false, 1.0)

class PanelSample:
	extends Control
	const P = preload("res://ui/palettes.gd")
	var palette_id := "phosphor"
	var is_meter := false
	var auto_on := false
	var fault_on := true
	var lamp_test := false
	var value := 65.0
	var telemetry := true
	var variant := 0

	func _ink(role: String) -> Color:
		return P.color(palette_id, role)

	func _label(rect: Rect2, legend: String, ink: Color, fs: int = 14) -> void:
		var font := P.technical_font()
		var baseline := rect.position.y + (rect.size.y - font.get_height(fs)) * 0.5 + font.get_ascent(fs)
		draw_string(font, Vector2(rect.position.x, baseline), legend, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, fs, ink)

	func _lens(rect: Rect2, legend: String, role: String) -> void:
		if variant != 0:
			_alternate_lens(rect, legend, role)
			return
		var bg := _ink("background")
		draw_rect(rect, _ink("border"), false, 1.0)
		var socket := rect.grow(-3.0)
		draw_rect(socket, bg.darkened(0.4))
		var lens_rect := socket.grow(-2.0)
		var on := role != ""
		var face := _ink(role) if on else _ink("panel_alt")
		var ink := _ink("muted")
		if on:
			ink = Color("#101810") if face.get_luminance() > 0.35 else Color("#fff9eb")
		draw_rect(lens_rect, face)
		draw_line(lens_rect.position + Vector2(2, 2), Vector2(lens_rect.end.x - 2, lens_rect.position.y + 2), face.lightened(0.35) if on else _ink("border").lerp(face, 0.65), 2.0)
		_label(lens_rect, legend, ink)

	func _alternate_lens(rect: Rect2, legend: String, role: String) -> void:
		var on := role != ""
		var signal_color := _ink(role) if on else _ink("border")
		draw_rect(rect, _ink("background"))
		draw_rect(rect, _ink("border"), false)
		if variant == 1: # Flush backlit tile, broad light-emitting area.
			var glass := rect.grow(-2.0)
			var face := signal_color if on else _ink("panel_alt")
			draw_rect(glass, face)
			draw_rect(glass, face.lightened(0.25) if on else signal_color, false)
			var ink := Color("#101810") if face.get_luminance() > 0.35 else Color("#fff9eb")
			_label(glass, legend, ink if on else _ink("muted"))
		elif variant == 2: # Separate lamp strip and engraved legend.
			var plate := rect.grow(-3.0)
			draw_rect(plate, _ink("panel_alt"))
			var strip := Rect2(plate.position + Vector2(3, 3), Vector2(plate.size.x - 6, 6))
			draw_rect(strip, signal_color if on else _ink("background"))
			draw_rect(strip, _ink("border"), false)
			_label(Rect2(plate.position + Vector2(0, 7), plate.size - Vector2(0, 7)), legend, _ink("text_bright") if on else _ink("muted"))
		else: # Smoked glass with luminous legend and perimeter.
			var glass := rect.grow(-4.0)
			draw_rect(glass, _ink("background").lerp(_ink("panel_alt"), 0.55))
			draw_rect(glass, signal_color, false, 2.0 if on else 1.0)
			_label(glass, legend, signal_color if on else _ink("muted"))

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), _ink("panel"))
		draw_rect(Rect2(Vector2(0.5, 0.5), size - Vector2.ONE), _ink("border"), false)
		if is_meter:
			_draw_meters()
			return
		var names := ["BUS A LIVE", "BUS B LIVE", "LOW POWER", "GEN FAULT", "TIE OPEN", "ISOLATED", "AUX READY", "COMMS LOST", "OVERLOAD"]
		var roles := ["accent", "accent" if auto_on else "", "", "alert_warning" if fault_on else "", "", "", "accent", "alert_caution", ""]
		_label(Rect2(8, 2, size.x - 16, 24), "SYSTEM ANNUNCIATOR / A01", _ink("text"))
		var cell := Vector2((size.x - 28.0) / 3.0, (size.y - 42.0) / 3.0)
		for i in range(9):
			var pos := Vector2(8 + (i % 3) * (cell.x + 6), 30 + floori(i / 3.0) * (cell.y + 4))
			var role: String = roles[i]
			if lamp_test and role == "":
				role = "accent"
			_lens(Rect2(pos, cell), names[i], role)

	func _draw_meters() -> void:
		var w := (size.x - 32.0) / 3.0
		for i in range(3):
			var r := Rect2(8 + i * (w + 8), 8, w, size.y - 16)
			draw_rect(r, _ink("background"))
			draw_rect(r, _ink("border"), false, 1.0)
			if variant == 1:
				draw_rect(r.grow(-3.0), _ink("border"), false)
			elif variant == 2:
				draw_rect(r, _ink("panel_alt"))
				draw_rect(Rect2(r.position + Vector2(5, 22), Vector2(w - 10, 32)), _ink("background"))
				draw_rect(r, _ink("border_bright"), false)
			var title: String = ["SEGMENTED CAPACITY", "DIGITAL READOUT", "BIPOLAR TRANSFER"][i]
			_label(Rect2(r.position, Vector2(w, 22)), title, _ink("muted"), 12)
			var reading := "-- / NO DATA"
			if telemetry:
				reading = ("%d %%" % roundi(value)) if i == 0 else (("%05.1f kW" % (value * 1.8)) if i == 1 else ("%+.1f kW" % (value - 50.0)))
			_label(Rect2(r.position + Vector2(0, 24), Vector2(w, 28)), reading, _ink("text_bright"), 19)
			var track := Rect2(r.position + Vector2(12, 59), Vector2(w - 24, 16))
			if i == 0:
				var pitch := track.size.x / 20.0
				for j in range(20):
					var segment := Rect2(track.position + Vector2(j * pitch, 0), Vector2(pitch - (1 if variant == 2 else 2), 16))
					draw_rect(segment, _ink("accent") if telemetry and j < roundi(value / 5.0) else _ink("panel_alt"))
					draw_rect(segment, _ink("border"), false, 1.0)
			elif i == 2:
				draw_rect(track, _ink("panel_alt"))
				draw_rect(track, _ink("border"), false, 1.0)
				var mid := track.get_center().x
				var delta := (value - 50.0) / 100.0 * track.size.x
				if telemetry:
					draw_rect(Rect2(minf(mid, mid + delta), track.position.y + 2, absf(delta), 12), _ink("accent"))
				draw_line(Vector2(mid, track.position.y - 4), Vector2(mid, track.end.y + 4), _ink("text_bright"))
			if variant == 1 and i != 1:
				for tick in range(5):
					var x := track.position.x + track.size.x * tick / 4.0
					draw_line(Vector2(x, track.end.y + 2), Vector2(x, track.end.y + (6 if tick % 2 == 0 else 4)), _ink("muted"))

func _ready() -> void:
	var margin := MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	margin.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	scroll.add_child(body)
	_heading(body, "MERIDIAN / VISUAL WORKSHOP     //     DEV ONLY", 22)
	var toolbar := HBoxContainer.new()
	body.add_child(toolbar)
	var chooser := OptionButton.new()
	for name_text in P.NAMES:
		chooser.add_item(name_text)
	toolbar.add_child(chooser)
	chooser.item_selected.connect(func(index: int) -> void: _apply_palette(P.IDS[index]))
	_heading(toolbar, "  B / SWITCHABLE COMPONENT STUDIES", 14)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 12)
	body.add_child(columns)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(left)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(right)
	_heading(left, "01 / BUTTONS", 17)
	_variant_picker(left, ["A / REFERENCE BEVEL", "B / MACHINED COMPACT", "C / MOLDED KEYCAP", "D / SEALED MEMBRANE"], _set_button_variant, "buttons")
	var baseline := HBoxContainer.new()
	left.add_child(baseline)
	var original := Button.new()
	original.text = "CURRENT THEME"
	original.custom_minimum_size = Vector2(0, 34)
	original.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	baseline.add_child(original)
	original.pressed.connect(_count_press)
	var original_disabled := Button.new()
	original_disabled.text = "DISABLED"
	original_disabled.disabled = true
	original_disabled.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	baseline.add_child(original_disabled)
	var grid := GridContainer.new()
	grid.columns = 2
	left.add_child(grid)
	for mode in [BaseButton.DRAW_NORMAL, BaseButton.DRAW_HOVER, BaseButton.DRAW_PRESSED, BaseButton.DRAW_DISABLED]:
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(cell)
		var sample := _specimen(cell, "START")
		sample.forced_mode = mode
		sample.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sample.focus_mode = Control.FOCUS_NONE
		var caption := _heading(cell, ["NORMAL", "PRESSED", "HOVER", "DISABLED"][mode], 12)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var live := HBoxContainer.new()
	left.add_child(live)
	var action := _specimen(live, "START")
	action.pressed.connect(_count_press)
	latch = _specimen(live, "ENABLE")
	latch.toggle_mode = true
	latch.lamp = true
	latch.toggled.connect(func(on: bool) -> void:
		matrix.auto_on = on
		matrix.queue_redraw()
		_update_feedback())
	feedback = _heading(left, "", 13)
	_heading(right, "02 / ANNUNCIATORS", 17)
	matrix = PanelSample.new()
	matrix.custom_minimum_size = Vector2(420, 190)
	_variant_picker(right, ["A / RECESSED LENS", "B / FLUSH BACKLIGHT", "C / SPLIT LAMP + LEGEND", "D / SMOKED GLASS"], _set_lens_variant, "lenses")
	right.add_child(matrix)
	var lamps := HBoxContainer.new()
	right.add_child(lamps)
	var fault := CheckButton.new()
	fault.text = "GEN FAULT"
	fault.button_pressed = true
	lamps.add_child(fault)
	fault.toggled.connect(func(on: bool) -> void:
		matrix.fault_on = on
		matrix.queue_redraw())
	var test := CheckButton.new()
	test.text = "LAMP TEST"
	lamps.add_child(test)
	test.toggled.connect(func(on: bool) -> void:
		matrix.lamp_test = on
		matrix.queue_redraw())
	_heading(body, "03 / METER STUDIES", 17)
	meters = PanelSample.new()
	meters.is_meter = true
	meters.custom_minimum_size = Vector2(0, 100)
	_variant_picker(body, ["A / BASELINE", "B / INSTRUMENT SCALE", "C / RECESSED READOUT"], _set_meter_variant, "meters")
	body.add_child(meters)
	var meter_controls := HBoxContainer.new()
	body.add_child(meter_controls)
	_heading(meter_controls, "TEST VALUE", 13)
	var slider := HSlider.new()
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.min_value = 0
	slider.max_value = 100
	slider.step = 1
	slider.value = 65
	meter_controls.add_child(slider)
	slider.value_changed.connect(func(v: float) -> void:
		meters.value = v
		meters.queue_redraw())
	var telemetry := CheckButton.new()
	telemetry.text = "TELEMETRY"
	telemetry.button_pressed = true
	meter_controls.add_child(telemetry)
	telemetry.toggled.connect(func(on: bool) -> void:
		meters.telemetry = on
		meters.queue_redraw())
	var quick := HBoxContainer.new()
	quick.add_theme_constant_override("separation", 14)
	body.add_child(quick)
	_quick_variant_bank(quick, "BUTTONS", "buttons", 4, _set_button_variant)
	_quick_variant_bank(quick, "ANNUNCIATORS", "lenses", 4, _set_lens_variant)
	_quick_variant_bank(quick, "METERS", "meters", 3, _set_meter_variant)
	_heading(body, "EXPLORATORY / NO LIVE STATION COMMANDS OR TELEMETRY", 12)
	_apply_palette(palette_id)
	_update_feedback()

func _variant_picker(parent: Control, names: Array, callback: Callable, family: String) -> void:
	var picker := OptionButton.new()
	for legend in names:
		picker.add_item(legend)
	parent.add_child(picker)
	picker.select(0)
	variant_pickers[family] = picker
	picker.item_selected.connect(callback)

func _quick_variant_bank(parent: Control, title: String, family: String, count: int, callback: Callable) -> void:
	var bank := HBoxContainer.new()
	bank.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(bank)
	_heading(bank, title, 13)
	var buttons: Array[Button] = []
	for index in range(count):
		var button := Button.new()
		button.text = ["A", "B", "C", "D"][index]
		button.toggle_mode = true
		button.custom_minimum_size = Vector2(32, 30)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bank.add_child(button)
		button.set_pressed_no_signal(index == 0)
		button.pressed.connect(callback.bind(index))
		buttons.append(button)
	quick_variant_buttons[family] = buttons

func _sync_variant_controls(family: String, index: int) -> void:
	var picker: OptionButton = variant_pickers[family]
	picker.select(index)
	for i in range(quick_variant_buttons[family].size()):
		var button: Button = quick_variant_buttons[family][i]
		button.set_pressed_no_signal(i == index)

func _set_button_variant(index: int) -> void:
	_sync_variant_controls("buttons", index)
	for specimen in specimens:
		specimen.variant = index
		specimen.queue_redraw()

func _set_lens_variant(index: int) -> void:
	_sync_variant_controls("lenses", index)
	matrix.variant = index
	matrix.queue_redraw()

func _set_meter_variant(index: int) -> void:
	_sync_variant_controls("meters", index)
	meters.variant = index
	meters.queue_redraw()

func _heading(parent: Control, title: String, fs: int) -> Label:
	var label := Label.new()
	label.text = title
	label.add_theme_font_size_override("font_size", fs)
	parent.add_child(label)
	return label

func _specimen(parent: Control, legend: String) -> Specimen:
	var b := Specimen.new()
	b.text = legend
	b.custom_minimum_size = Vector2(0, 44)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(b)
	specimens.append(b)
	return b

func _count_press() -> void:
	presses += 1
	_update_feedback()

func _update_feedback() -> void:
	feedback.text = "COMMANDS / %02d    LATCH / %s" % [presses, "ENGAGED" if latch.button_pressed else "DISENGAGED"]

func _apply_palette(id: String) -> void:
	palette_id = id
	theme = P.make_theme(id)
	for specimen in specimens:
		specimen.palette_id = id
		specimen.queue_redraw()
	for panel in [matrix, meters]:
		panel.palette_id = id
		panel.queue_redraw()
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), P.color(palette_id, "background"))
