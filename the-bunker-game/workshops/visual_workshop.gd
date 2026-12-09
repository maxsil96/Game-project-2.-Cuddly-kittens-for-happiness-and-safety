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
var mfd_rows: Array = []
var mfd_side_keys: Array = []
var mfd_feedback: Label
var mfd_selected := 1
var mfd_selector_buttons: Array[Button] = []
var frame_samples: Array[FrameStudy] = []

class Specimen:
	extends Button
	const P = preload("res://ui/palettes.gd")
	var palette_id := "phosphor"
	var forced_mode := -1
	var lamp := false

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
		# Owner-selected refined button geometry (former B).
		var recess := outer.grow(-3.0)
		var cap := recess.grow(-3.0)
		var bevel := 2.0
		if depressed:
			cap.position.y += 1.0
			cap.size.y -= 1.0
		face = face.lerp(bg, 0.12 if depressed else 0.04)
		draw_rect(outer, bg)
		draw_rect(outer, rim, false, 1.0)
		draw_rect(recess, dark)
		draw_rect(recess, rim, false, 1.0)
		draw_rect(cap, face)
		var hi := dark if depressed else light
		var lo := light if depressed else dark
		draw_line(cap.position, Vector2(cap.end.x, cap.position.y), hi, bevel)
		draw_line(cap.position, Vector2(cap.position.x, cap.end.y), hi, bevel)
		draw_line(Vector2(cap.position.x, cap.end.y), cap.end, lo, bevel)
		draw_line(Vector2(cap.end.x, cap.position.y), cap.end, lo, bevel)
		var inner := cap.grow(-2.0)
		draw_rect(inner, face.lerp(rim, 0.35), false, 1.0)
		var font := P.technical_font()
		var fs := get_theme_font_size("font_size")
		var ink := P.color(palette_id, "muted" if unavailable else "text_bright")
		var label_area := cap
		if lamp:
			# Dedicated top lamp gutter; text is centered in the remaining area.
			var lamp_width := 38.0
			var lamp_rect := Rect2(Vector2(cap.get_center().x - lamp_width * 0.5, cap.position.y + 4.0), Vector2(lamp_width, 4.0))
			var lamp_color := P.color(palette_id, "accent") if button_pressed else face.lerp(rim, 0.23)
			draw_rect(lamp_rect.grow(2.0), dark)
			draw_rect(lamp_rect.grow(1.0), rim, false, 1.0)
			draw_rect(lamp_rect, lamp_color)
			if button_pressed:
				draw_line(lamp_rect.position + Vector2(1, 0), Vector2(lamp_rect.end.x - 1, lamp_rect.position.y), lamp_color.lightened(0.35))
			label_area.position.y += 13.0
			label_area.size.y -= 15.0
		var baseline := label_area.position.y + (label_area.size.y - font.get_height(fs)) * 0.5 + font.get_ascent(fs)
		draw_string(font, Vector2(0, baseline), text, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, ink)
		if has_focus() and forced_mode < 0:
			draw_rect(outer.grow(-2.0), P.color(palette_id, "accent"), false, 1.0)

## Owner-selected reference lenses and meters (former A).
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

	func _ink(role: String) -> Color:
		return P.color(palette_id, role)

	func _label(rect: Rect2, legend: String, ink: Color, fs: int = 14) -> void:
		var font := P.technical_font()
		var baseline := rect.position.y + (rect.size.y - font.get_height(fs)) * 0.5 + font.get_ascent(fs)
		draw_string(font, Vector2(rect.position.x, baseline), legend, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, fs, ink)

	func _lens(rect: Rect2, legend: String, role: String) -> void:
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
					var segment := Rect2(track.position + Vector2(j * pitch, 0), Vector2(pitch - 2, 16))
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


## Workshop-only derivatives; the production softkey remains unchanged.
class SoftkeyStudy:
	extends "res://ui/mfd_softkey.gd"
	var study := 0

	func _draw() -> void:
		var extent := size
		if vertical:
			draw_set_transform(Vector2(0, size.y), -PI / 2)
			extent = Vector2(size.y, size.x)
		var active := not disabled
		var down := active and (flashing or get_draw_mode() == BaseButton.DRAW_PRESSED or get_draw_mode() == BaseButton.DRAW_HOVER_PRESSED)
		var hover := active and get_draw_mode() == BaseButton.DRAW_HOVER
		var bg := Palettes.color(palette_id, "background")
		var border := Palettes.color(palette_id, "border")
		var light := Palettes.color(palette_id, "border_bright")
		var dark := bg.darkened(0.55)
		var accent := Palettes.color(palette_id, "accent")
		var bright := Palettes.color(palette_id, "text_bright")
		var muted := Palettes.color(palette_id, "muted")
		var face := Palettes.color(palette_id, "panel_alt" if active else "panel")
		if hover or subsystem_active:
			face = Palettes.color(palette_id, "active_bg")
		if down:
			face = face.lerp(bg, 0.14)
		var outer := Rect2(Vector2(0.5, 0.5), extent - Vector2.ONE)
		var cap := outer.grow(-2.0)
		if down:
			cap.position.y += 1.0
			cap.size.y -= 1.0
		draw_rect(outer, bg)
		draw_rect(outer, border, false)
		draw_rect(cap, face)
		var top := dark if down else light
		var bottom := light if down else dark
		if not active:
			top = border
			bottom = border
		if vertical:
			# Reference: former C, flush elastomer key with feedback rail.
			draw_rect(cap, border if not active else light, false)
			draw_line(Vector2(cap.position.x + 1, cap.position.y + 1), Vector2(cap.end.x - 1, cap.position.y + 1), dark if down else light)
			if study == 1:
				# Define the shallow cap with a reversible edge pair.
				_edges(cap.grow(-1.0), top, bottom, 1.0)
			elif study == 2:
				# Small end shoulders and a separate feedback channel.
				draw_rect(Rect2(cap.position, Vector2(2, cap.size.y)), border)
				draw_rect(Rect2(Vector2(cap.end.x - 2, cap.position.y), Vector2(2, cap.size.y)), border)
		else:
			# Reference: former D, mounted cartridge with narrow shoulders.
			draw_rect(cap, border)
			if study == 1:
				# Machined shoulder: stationary housing and independently traveling cap.
				var housing := outer.grow(-2.0)
				draw_rect(housing, border)
				_edges(housing, light if active else border, dark if active else border, 1.0)
				cap = housing.grow(-3.0)
				if down:
					cap.position.y += 1.0
					cap.size.y -= 1.0
				draw_rect(cap.grow(1.0), dark)
			else:
				cap = cap.grow(-2.0)
			draw_rect(cap, face)
			_edges(cap, top, bottom, 1.0)
			if study == 2:
				# Cartridge with a finer inner molding and distinct light channels.
				draw_rect(cap.grow(-1.0), face.lerp(border, 0.35), false)
		var font := get_theme_default_font()
		var ink := bright if active else muted
		var y_shift := 1.0 if down else 0.0
		if vertical:
			var legend := command + " " + key_hint if active else key_hint
			draw_string(font, Vector2(3, 14 + y_shift), legend, HORIZONTAL_ALIGNMENT_CENTER, extent.x - 6, 10, ink)
			if active:
				if study == 2:
					var channel := Rect2(6, extent.y - 5, extent.x - 12, 4)
					draw_rect(channel, dark)
					draw_line(Vector2(8, extent.y - 3), Vector2(extent.x - 8, extent.y - 3), accent if down else light, 1.0)
					if down:
						draw_line(Vector2(8, extent.y - 4), Vector2(extent.x - 8, extent.y - 4), accent, 1.0)
				else:
					draw_line(Vector2(6, extent.y - 3), Vector2(extent.x - 6, extent.y - 3), accent if down else light, 2.0)
		else:
			var hint_baseline := 3.0 + font.get_ascent(10)
			draw_string(font, Vector2(7, hint_baseline + y_shift), key_hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, muted)
			if active:
				if detail.is_empty():
					var lamp := Rect2(extent.x - 19, 5 + y_shift, 12, 4)
					draw_rect(lamp.grow(1.0), dark)
					draw_rect(lamp, accent if subsystem_active or down else border)
					if study == 2 and (subsystem_active or down):
						draw_line(lamp.position + Vector2(1, 0), Vector2(lamp.end.x - 1, lamp.position.y), accent.lightened(0.35))
				else:
					draw_string(font, Vector2(32, hint_baseline + y_shift), detail, HORIZONTAL_ALIGNMENT_RIGHT, maxf(0, extent.x - 41), 10, accent)
				var baseline := extent.y - 7.0 - font.get_descent(14) + y_shift
				draw_string(font, Vector2(5, baseline), command, HORIZONTAL_ALIGNMENT_CENTER, extent.x - 10, 14, ink)
				var rail_color := accent if subsystem_active or down else light
				if study == 2:
					var channel := Rect2(6, extent.y - 5, extent.x - 12, 4)
					draw_rect(channel, dark)
					draw_line(Vector2(8, extent.y - 3), Vector2(extent.x - 8, extent.y - 3), rail_color, 2.0 if subsystem_active else 1.0)
				else:
					draw_line(Vector2(7, extent.y - 3), Vector2(extent.x - 7, extent.y - 3), rail_color, 3.0 if subsystem_active else 1.0)
				if subsystem_active:
					if study == 2:
						# Short brackets distinguish selection without lighting the entire housing.
						for x in [2.0, extent.x - 2.0]:
							draw_line(Vector2(x, 6), Vector2(x, 13), accent, 2.0)
							draw_line(Vector2(x, extent.y - 13), Vector2(x, extent.y - 6), accent, 2.0)
					else:
						draw_line(Vector2(2, 5), Vector2(2, extent.y - 5), accent, 2.0)
						draw_line(Vector2(extent.x - 2, 5), Vector2(extent.x - 2, extent.y - 5), accent, 2.0)
			else:
				var cy := extent.y - 6.0 - font.get_height(14) * 0.5
				draw_line(Vector2(extent.x * 0.5 - 8, cy), Vector2(extent.x * 0.5 + 8, cy), border)
		draw_set_transform(Vector2.ZERO)

	func _edges(rect: Rect2, top: Color, bottom: Color, width: float) -> void:
		draw_line(rect.position, Vector2(rect.end.x, rect.position.y), top, width)
		draw_line(rect.position, Vector2(rect.position.x, rect.end.y), top, width)
		draw_line(Vector2(rect.position.x, rect.end.y), rect.end, bottom, width)
		draw_line(Vector2(rect.end.x, rect.position.y), rect.end, bottom, width)

## Non-interactive register framing specimens, drawn at logical resolution.
class FrameStudy:
	extends Control
	const P = preload("res://ui/palettes.gd")
	var palette_id := "phosphor"
	var study := 0

	func _draw() -> void:
		var bg := P.color(palette_id, "background")
		var panel := P.color(palette_id, "panel")
		var border := P.color(palette_id, "border")
		var light := P.color(palette_id, "border_bright")
		var ink := P.color(palette_id, "text")
		var bright := P.color(palette_id, "text_bright")
		var font := P.technical_font()
		var r := Rect2(Vector2(0.5, 0.5), size - Vector2.ONE)
		draw_rect(r, panel)
		draw_rect(r, border, false)
		if study == 1:
			draw_rect(r.grow(-3.0), bg)
			draw_line(Vector2(4, 25), Vector2(size.x - 4, 25), border)
			draw_line(Vector2(3, 3), Vector2(size.x - 3, 3), light)
		elif study == 2:
			draw_rect(Rect2(1, 1, size.x - 2, 24), P.color(palette_id, "panel_alt"))
			draw_line(Vector2(1, 25), Vector2(size.x - 1, 25), light)
			for x in [5.0, size.x - 5.0]:
				draw_line(Vector2(x - 2, 6), Vector2(x + 2, 6), border)
		draw_string(font, Vector2(12, 17), "AC DISTRIBUTION", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ink)
		draw_string(font, Vector2(12, 47), "BUS A", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, ink)
		draw_string(font, Vector2(12, 47), "120.0 kW", HORIZONTAL_ALIGNMENT_RIGHT, size.x - 24, 14, bright)
		draw_line(Vector2(12, 55), Vector2(size.x - 12, 55), border)
		draw_string(font, Vector2(12, 73), "BUS B", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, ink)
		draw_string(font, Vector2(12, 73), "STANDBY", HORIZONTAL_ALIGNMENT_RIGHT, size.x - 24, 13, ink)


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
	var component_page := VBoxContainer.new()
	component_page.add_theme_constant_override("separation", 8)
	body.add_child(component_page)
	var studies_page := VBoxContainer.new()
	studies_page.add_theme_constant_override("separation", 7)
	body.add_child(studies_page)
	var components_tab := Button.new()
	components_tab.text = "COMPONENTS"
	toolbar.add_child(components_tab)
	var studies_tab := Button.new()
	studies_tab.text = "MFD + PANELS"
	toolbar.add_child(studies_tab)
	components_tab.toggle_mode = true
	studies_tab.toggle_mode = true
	components_tab.set_pressed_no_signal(true)
	studies_page.hide()
	components_tab.pressed.connect(func() -> void:
		component_page.show()
		studies_page.hide()
		components_tab.set_pressed_no_signal(true)
		studies_tab.set_pressed_no_signal(false)
		scroll.scroll_vertical = 0)
	studies_tab.pressed.connect(func() -> void:
		component_page.hide()
		studies_page.show()
		components_tab.set_pressed_no_signal(false)
		studies_tab.set_pressed_no_signal(true)
		scroll.scroll_vertical = 0)
	body = component_page
	_build_mfd_studies(studies_page)
	_heading(body, "APPROVED WORKSHOP BASELINE", 14)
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
	# Taller cap provides a genuine lamp gutter above the legend.
	latch.custom_minimum_size.y = 56.0
	action.custom_minimum_size.y = 56.0
	latch.toggled.connect(func(on: bool) -> void:
		matrix.auto_on = on
		matrix.queue_redraw()
		_update_feedback())
	feedback = _heading(left, "", 13)
	_heading(right, "02 / ANNUNCIATORS", 17)
	matrix = PanelSample.new()
	matrix.custom_minimum_size = Vector2(420, 190)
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
	_heading(body, "EXPLORATORY / NO LIVE STATION COMMANDS OR TELEMETRY", 12)
	_apply_palette(palette_id)
	_update_feedback()

func _build_mfd_studies(parent: Control) -> void:
	_heading(parent, "04 / MFD SOFTKEY STUDIES", 17)
	_heading(parent, "Click any command to compare navigation selection; hold to inspect the pressed state.", 12)
	var names := ["A / CARTRIDGE BASELINE (FORMER D)", "B / MACHINED SHOULDER", "C / RECESSED LIGHT CHANNEL"]
	var captions := ["MAIN", "ELECTRICAL", "COMMS", "", "LOGISTICS", "DATA", "CONFIG"]
	for study in range(names.size()):
		_heading(parent, names[study], 13)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 5)
		parent.add_child(row)
		var keys: Array[SoftkeyStudy] = []
		for slot in range(captions.size()):
			var key := _study_key(row, study, captions[slot], "F%d" % (slot + 15), false)
			key.subsystem_active = slot == mfd_selected
			key.command_pressed.connect(_select_mfd.bind(slot))
			keys.append(key)
		mfd_rows.append(keys)
	var side := HBoxContainer.new()
	side.add_theme_constant_override("separation", 16)
	parent.add_child(side)
	_heading(parent, "SIDE RAIL / 23 × 69 / REFINEMENTS", 13)
	parent.move_child(side, parent.get_child_count() - 1)
	var side_names := ["A / FLUSH BASELINE (FORMER C)", "B / SHALLOW BEVEL", "C / LIGHT CHANNEL"]
	for study in range(side_names.size()):
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		side.add_child(cell)
		_heading(cell, side_names[study], 12)
		var pair := HBoxContainer.new()
		pair.add_theme_constant_override("separation", 5)
		cell.add_child(pair)
		for slot in range(3):
			var caption: String = ["BACK", "MODE", ""][slot]
			var key := _study_key(pair, study, caption, "F%d" % (24 - slot), true)
			key.command_pressed.connect(_side_feedback.bind(caption))
			mfd_side_keys.append(key)
	mfd_feedback = _heading(parent, "NAVIGATION TEST / ELECTRICAL", 12)
	_heading(parent, "05 / REGISTER FRAMES", 17)
	var frames := HBoxContainer.new()
	frames.add_theme_constant_override("separation", 8)
	parent.add_child(frames)
	for study in range(3):
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		frames.add_child(cell)
		_heading(cell, ["A / FLAT", "B / RECESSED", "C / HEADER PLATE"][study], 12)
		var frame := FrameStudy.new()
		frame.study = study
		frame.custom_minimum_size = Vector2(0, 84)
		cell.add_child(frame)
		frame_samples.append(frame)
	_heading(parent, "06 / SEGMENTED MODE SELECTOR", 17)
	var modes := HBoxContainer.new()
	modes.add_theme_constant_override("separation", 2)
	parent.add_child(modes)
	for index in range(3):
		var key := _specimen(modes, ["OFF", "AUTO", "MANUAL"][index])
		key.toggle_mode = true
		key.set_pressed_no_signal(index == 1)
		key.pressed.connect(_select_mode.bind(index))
		mfd_selector_buttons.append(key)
	_heading(parent, "WORKSHOP ONLY / NO LIVE COMMANDS", 12)

func _study_key(parent: Control, study: int, caption: String, hint: String, vertical: bool) -> SoftkeyStudy:
	var key := SoftkeyStudy.new()
	key.study = study
	key.vertical = vertical
	key.custom_minimum_size = Vector2(23, 69) if vertical else Vector2(0, 38)
	if not vertical:
		key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(key)
	key.configure(caption, hint, hint)
	key.set_command_binding([caption] if not caption.is_empty() else [])
	return key

func _select_mfd(slot: int) -> void:
	mfd_selected = slot
	for keys in mfd_rows:
		for i in range(keys.size()):
			keys[i].subsystem_active = i == slot
			keys[i].queue_redraw()
	mfd_feedback.text = "NAVIGATION TEST / " + mfd_rows[0][slot].command

func _side_feedback(caption: String) -> void:
	mfd_feedback.text = "CONTEXT TEST / " + caption

func _select_mode(index: int) -> void:
	for i in range(mfd_selector_buttons.size()):
		mfd_selector_buttons[i].set_pressed_no_signal(i == index)
		mfd_selector_buttons[i].queue_redraw()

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
	for keys in mfd_rows:
		for key in keys:
			key.palette_id = id
			key.queue_redraw()
	for key in mfd_side_keys:
		key.palette_id = id
		key.queue_redraw()
	for frame in frame_samples:
		frame.palette_id = id
		frame.queue_redraw()
	for panel in [matrix, meters]:
		panel.palette_id = id
		panel.queue_redraw()
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), P.color(palette_id, "background"))
