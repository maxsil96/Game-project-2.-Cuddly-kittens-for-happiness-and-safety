extends Control
## Standalone presentation laboratory. No simulation or production navigation.

const P = preload("res://ui/palettes.gd")
const RegisterStudy = preload("res://workshops/register_study.gd")
const MotionStudy = preload("res://workshops/motion_study.gd")
var motion_study: MotionStudy
const ShellStudy = preload("res://workshops/shell_study.gd")
var shell_study: ShellStudy
const DataStudy = preload("res://workshops/data_study.gd")
var data_study: DataStudy
const CommsStudy = preload("res://workshops/comms_study.gd")
var comms_study: CommsStudy
const SatCtrlStudy = preload("res://workshops/sat_ctrl_study.gd")
var sat_ctrl_study: SatCtrlStudy
const NetworkStudy = preload("res://workshops/network_study.gd")
var network_study: NetworkStudy
const SoftwareStudy = preload("res://workshops/software_study.gd")
var software_study: SoftwareStudy
const SoftkeyStudy = preload("res://ui/instrumentation/instrument_softkey.gd")
var register_samples: Array[RegisterStudy] = []
var palette_id := "phosphor"
var specimens: Array = []
var compact_specimens: Array = []
var matrix: PanelSample
var compact_matrix: CompactLensStudy
var digit_study: CompactDigitStudy
var faceplate_samples: Array[FaceplateStudy] = []
var meters: PanelSample
var latch: Specimen
var feedback: Label
var presses := 0
var mfd_keys: Array[SoftkeyStudy] = []
var mfd_side_keys: Array = []
var mfd_feedback: Label
var mfd_selected := 1
var mfd_selector_buttons: Array[Button] = []
var frame_samples: Array[FrameStudy] = []

# Compact controls share the production painter, not station commands.
class CompactSpecimen:
	extends "res://ui/instrumentation/compact_instrument_button.gd"
	var forced_mode := -1

	func _draw() -> void:
		_paint(get_draw_mode() if forced_mode < 0 else forced_mode)

# Forced states are workshop-only; live controls share production-capable code.
class Specimen:
	extends "res://ui/instrumentation/instrument_button.gd"
	var forced_mode := -1

	func _draw() -> void:
		_paint(get_draw_mode() if forced_mode < 0 else forced_mode, button_pressed, has_focus() and forced_mode < 0)

## Owner-selected reference lenses and meters (former A).
class PanelSample:
	extends Control
	const P = preload("res://ui/palettes.gd")
	const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
	const Typography = preload("res://ui/instrumentation/instrument_typography.gd")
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
		Draw.draw_centered_label(self, rect, legend, ink, fs)

	func _lens(rect: Rect2, legend: String, role: String) -> void:
		Draw.draw_annunciator(self, rect, legend, palette_id, role)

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
			var reading_rect := Rect2(r.position + Vector2(0, 24), Vector2(w, 28))
			if telemetry:
				var font := P.technical_font()
				var baseline := reading_rect.position.y + (reading_rect.size.y - font.get_height(19)) * 0.5 + font.get_ascent(19)
				Typography.draw_readout(self, Vector2(reading_rect.get_center().x, baseline), reading, palette_id, 19, "text_bright", w - 12, HORIZONTAL_ALIGNMENT_CENTER)
			else:
				_label(reading_rect, reading, _ink("text_bright"), 19)
			var track := Rect2(r.position + Vector2(12, 59), Vector2(w - 24, 16))
			if i == 0:
				Draw.draw_capacity(self, track, value / 100.0, palette_id, telemetry)
			elif i == 2:
				Draw.draw_bipolar(self, track, (value - 50.0) / 50.0, palette_id, telemetry)


## Actual COMMS cell dimensions; deliberately synthetic observations.
class CompactLensStudy:
	extends Control
	const P = preload("res://ui/palettes.gd")
	const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
	var palette_id := "phosphor"
	var confirmed := true
	var stale := true

	func _draw() -> void:
		draw_rect(Rect2(0,0,156,131), P.color(palette_id,"background"))
		draw_rect(Rect2(0,0,156,131), P.color(palette_id,"border"),false)
		Draw.draw_centered_label(self, Rect2(4,1,148,13), "COMMS / COMPACT LENSES", P.color(palette_id,"muted"),9)
		for index in range(10):
			var cell := Draw.compact_matrix_cell(index)
			var caption: String = ["ELEC PWR","HEAT PWR","POST FAIL","ICE LOCK","DRV FAIL"][index] if index < 5 else "RSVD %02d" % (index+1)
			var role := "alert_caution" if (index == 3 and confirmed) or (index == 2 and stale) else ""
			Draw.draw_annunciator(self,cell,caption,palette_id,role,9,true,index == 2 and stale,index >= 5)
		Draw.draw_centered_label(self,Draw.compact_matrix_legend_rect(),"! ACTIVE / ? STALE",P.color(palette_id,"muted"),9)

## Repeated small digits at the actual supply-readout dimensions.
class FaceplateStudy:
	extends Control
	const P = preload("res://ui/palettes.gd")
	const D = preload("res://ui/instrumentation/instrument_draw.gd")
	var palette_id := "phosphor"
	var rack := false
	var identity := "SAT-01 TX"
	var state := "INITIALIZING"
	var context := "HEO-001 / UNCONFIGURED"
	var selected := true

	func _draw() -> void:
		D.draw_faceplate(self,size,rack,identity,state,context,palette_id,"accent",P.color(palette_id,"muted"),selected,BaseButton.DRAW_NORMAL)

class CompactDigitStudy:
	extends Control
	const P = preload("res://ui/palettes.gd")
	const T = preload("res://ui/instrumentation/instrument_typography.gd")
	const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
	var palette_id := "phosphor"

	func _ready() -> void:
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		resized.connect(queue_redraw)
		set_notify_transform(true)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_TRANSFORM_CHANGED and is_inside_tree():
			queue_redraw()

	func _draw() -> void:
		T.draw_label(self,Vector2(4,12),"COMPACT DIGIT / SUPPLY FIT",palette_id,10,"muted")
		for index in range(2):
			var x := 4.0+index*94.0
			var suffix := " kW" if index == 0 else ""
			var width := 80.0 if index == 0 else 68.0
			var value := "2.00" if index == 0 else "0.08"
			var rows := [[[value,"number","text"],[suffix+" DEL","text","muted"]],[[value,"number","text"],[suffix+" REQ","text","muted"]]]
			var inline_rows := [[[value,"text","text"],[suffix+" DEL","text","muted"]],[[value,"text","text"],[suffix+" REQ","text","muted"]]]
			var layouts := T.layout_field_lines(inline_rows,10,width)
			for line in range(2):
				T.draw_prepared_readout(self,Vector2(x,27+line*13),layouts[line],palette_id,HORIZONTAL_ALIGNMENT_LEFT)
			var recessed := T.layout_recessed_display(rows,10,Vector2(width,30 if index == 0 else 34),40)
			T.draw_recessed_display(self,recessed,palette_id,Vector2(x,46))
		var heat := T.layout_recessed_display([[["ANTI-ICE","text","muted"],["1.0 / 1.0","number","text"],["kW","text","muted"]]],10,Vector2(144,18),68,"ANTI-ICE")
		T.draw_recessed_display(self,heat,palette_id,Vector2(4,84))
		var unknown := T.layout_recessed_display([[["--","number","text"],["DEL","text","muted"]],[["--","number","text"],["REQ","text","muted"]]],10,Vector2(68,34),40)
		T.draw_recessed_display(self,unknown,palette_id,Vector2(192,46))
		var warning := T.layout_recessed_display([[["0.08","number","warning"],["kW","text","muted"]]],10,Vector2(68,18),40)
		T.draw_recessed_display(self,warning,palette_id,Vector2(192,84))
		T.draw_readout(self,Vector2(4,116),"0123456789",palette_id,10,"text",180,HORIZONTAL_ALIGNMENT_LEFT)
		T.draw_label(self,Vector2(4,134),"HEADER / DEDICATED WINDOWS",palette_id,10,"muted")
		var countdown := T.layout_recessed_display([[["290:21","number","text_bright"]]],12,Vector2(58,18),58)
		var identity := T.layout_fields([["HEO-001","text","muted"]],11,42.0)
		T.draw_prepared_readout(self,Vector2(46,138+float(countdown.baseline)),identity,palette_id,HORIZONTAL_ALIGNMENT_RIGHT)
		T.draw_recessed_display(self,countdown,palette_id,Vector2(49,138))
		var power := T.layout_recessed_display([[["7.00 / 7.00","number","accent"],["kW","text","muted"]]],13,Vector2(115,18),115)
		T.draw_recessed_display(self,power,palette_id,Vector2(119,138))
		var unserved := T.layout_recessed_display([[["0.00","number","text_bright"],["kW","text","muted"]]],13,Vector2(62,18),62)
		T.draw_recessed_display(self,unserved,palette_id,Vector2(240,138))
		T.draw_label(self,Vector2(4,174),"COMPACT POST / BYTE PROGRESS",palette_id,10,"muted")
		T.draw_label(self,Vector2(4,189),"ANT POST",palette_id,9,"muted")
		Draw.draw_progress(self,Rect2(56,184,32,4),0.5,palette_id,6)
		T.draw_label(self,Vector2(100,189),"NET POST",palette_id,9,"muted")
		Draw.draw_progress(self,Rect2(154,183,45,5),0.625,palette_id,8)
		T.draw_label(self,Vector2(4,204),"TX 65/100 B",palette_id,9,"muted")
		Draw.draw_progress(self,Rect2(4,208,192,4),0.65,palette_id,24)
		T.draw_label(self,Vector2(4,225),"TX 0/100 B",palette_id,9,"muted")
		Draw.draw_progress(self,Rect2(4,229,192,4),0.0,palette_id,24)
		T.draw_label(self,Vector2(4,246),"RX 99/100 B",palette_id,9,"muted")
		Draw.draw_progress(self,Rect2(4,250,192,4),0.99,palette_id,24)
		T.draw_label(self,Vector2(4,267),"WAIT ACK / NO BYTE FRACTION",palette_id,9,"muted")
		T.draw_label(self,Vector2(4,285),"COMMS / SECONDARY REGISTER LETTERING",palette_id,10,"muted")
		var selected_rows := [
			[["NET-01 / PROCESSOR","text","text_bright"]],
			[["READY","status","accent"],["   //   POWERED","text","text"]],
			[["FDR-01 ","text","muted"],["2.00/2.00","text","text"],[" kW / ","text","muted"],["AUTO","text","text"]],
			[["OWNER: ","text","muted"],["NONE","text","text"]],
			[["CONFIG: ","text","muted"],["SAT-LR, HF-01","text","text"]],
			[["ROUTES: ","text","muted"],["2","text","text"],[" CONFIG / ","text","muted"],["0","text","text"],[" RESERVED","text","muted"]]]
		for index in range(selected_rows.size()):
			T.draw_prepared_readout(self,Vector2(4,300+index*13),T.layout_fields(selected_rows[index],10,200),palette_id,HORIZONTAL_ALIGNMENT_LEFT)
		T.draw_prepared_readout(self,Vector2(4,389),T.layout_fields([["HF-01","text","text_bright"],[" / ","text","muted"],["RLY-01 STATUS","text","text"]],10,192),palette_id,HORIZONTAL_ALIGNMENT_LEFT)
		T.draw_prepared_readout(self,Vector2(4,402),T.layout_fields([["RX RESPONSE ","text","text"],["65/100","text","text"],[" B","text","muted"]],10,192),palette_id,HORIZONTAL_ALIGNMENT_LEFT)
		Draw.draw_progress(self,Rect2(4,406,192,4),0.65,palette_id,24)
		T.draw_label(self,Vector2(4,430),"EQUIPMENT / LOCAL LEGENDS",palette_id,10,"muted")
		Draw.draw_equipment_designation(self,Rect2(4,437,144,16),"HF","LONG RANGE",palette_id)
		Draw.draw_equipment_designation(self,Rect2(155,437,144,16),"VHF","LOCAL CONTROL",palette_id)
		Draw.draw_local_status(self,Rect2(4,460,36,12),"ICE LK",palette_id,"warning")
		Draw.draw_local_status(self,Rect2(48,460,36,12),"ICE LK?",palette_id,"muted")
		Draw.draw_local_status(self,Rect2(92,460,36,12),"HOLD",palette_id,"muted")
		Draw.draw_local_status(self,Rect2(136,460,36,12),"TRK",palette_id,"accent")
		Draw.draw_route_arrow(self,Vector2(195,466),P.color(palette_id,"text_bright"))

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
	chooser.add_theme_font_size_override("font_size", 12)
	toolbar.add_child(chooser)
	chooser.item_selected.connect(func(index: int) -> void: _apply_palette(P.IDS[index]))
	var component_page := VBoxContainer.new()
	component_page.add_theme_constant_override("separation", 8)
	body.add_child(component_page)
	var studies_page := VBoxContainer.new()
	studies_page.add_theme_constant_override("separation", 7)
	body.add_child(studies_page)
	var registers_page := VBoxContainer.new()
	registers_page.add_theme_constant_override("separation", 6)
	body.add_child(registers_page)
	motion_study = MotionStudy.new()
	motion_study.hide()
	body.add_child(motion_study)
	shell_study = ShellStudy.new()
	shell_study.hide()
	body.add_child(shell_study)
	data_study = DataStudy.new()
	data_study.hide()
	body.add_child(data_study)
	comms_study = CommsStudy.new()
	comms_study.hide()
	body.add_child(comms_study)
	sat_ctrl_study = SatCtrlStudy.new()
	sat_ctrl_study.hide()
	body.add_child(sat_ctrl_study)
	network_study = NetworkStudy.new()
	network_study.hide()
	body.add_child(network_study)
	software_study = SoftwareStudy.new()
	software_study.hide()
	body.add_child(software_study)
	var pages: Array[Control] = [component_page, studies_page, registers_page, motion_study, shell_study, data_study, comms_study, sat_ctrl_study, network_study, software_study]
	var tabs: Array[Button] = []
	for tab_name in ["COMPONENTS", "MFD + PANELS", "REGISTERS", "MOTION", "SHELL", "DATA", "COMMS", "SAT CTRL", "NETWORK", "SOFTWARE"]:
		var tab := Button.new()
		tab.text = tab_name
		tab.add_theme_font_size_override("font_size", 12)
		tab.toggle_mode = true
		toolbar.add_child(tab)
		tabs.append(tab)
	for index in range(tabs.size()):
		tabs[index].pressed.connect(_show_workshop_page.bind(index, pages, tabs, scroll))
	_show_workshop_page(0, pages, tabs, scroll)
	_build_register_studies(registers_page)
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
	_heading(left, "COMMS / COMPACT CAP FIT", 12)
	var compact_row := HBoxContainer.new()
	left.add_child(compact_row)
	for mode in [BaseButton.DRAW_NORMAL, BaseButton.DRAW_HOVER, BaseButton.DRAW_PRESSED, BaseButton.DRAW_DISABLED]:
		var sample := CompactSpecimen.new()
		sample.text = "SEND DIAG"
		sample.forced_mode = mode
		sample.custom_minimum_size = Vector2(68, 22)
		sample.add_theme_font_size_override("font_size", 10)
		sample.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sample.focus_mode = Control.FOCUS_NONE
		compact_row.add_child(sample)
		compact_specimens.append(sample)
	var thermal := HBoxContainer.new()
	left.add_child(thermal)
	for mode in ["OFF", "ANTI-ICE", "DE-ICE"]:
		var sample := CompactSpecimen.new()
		sample.text = mode
		sample.lamp = true
		sample.indicator_on = mode == "ANTI-ICE"
		sample.disabled = sample.indicator_on
		sample.custom_minimum_size = Vector2(72, 20)
		sample.add_theme_font_size_override("font_size", 9)
		thermal.add_child(sample)
		compact_specimens.append(sample)
		sample.pressed.connect(func() -> void:
			for other in thermal.get_children():
				other.indicator_on = other == sample
				other.disabled = other.indicator_on
				other.queue_redraw())
	var small := HBoxContainer.new()
	left.add_child(small)
	for legend in ["SAT CTRL", "SAT DATA", "EQUIP"]:
		var sample := CompactSpecimen.new()
		sample.text = legend
		sample.custom_minimum_size = Vector2(64, 17)
		sample.add_theme_font_size_override("font_size", 9)
		small.add_child(sample)
		compact_specimens.append(sample)
		sample.pressed.connect(_count_press)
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
	var compact_lenses := HBoxContainer.new()
	right.add_child(compact_lenses)
	compact_matrix = CompactLensStudy.new()
	compact_matrix.custom_minimum_size = Vector2(156,131)
	compact_lenses.add_child(compact_matrix)
	var lens_controls := VBoxContainer.new()
	compact_lenses.add_child(lens_controls)
	for title in ["ICE LOCK", "STALE POST"]:
		var toggle := CheckButton.new()
		toggle.text = title
		toggle.button_pressed = true
		lens_controls.add_child(toggle)
		toggle.toggled.connect(func(on: bool) -> void:
			if title == "ICE LOCK":
				compact_matrix.confirmed = on
			else:
				compact_matrix.stale = on
			compact_matrix.queue_redraw())
	_heading(body, "03 / METER STUDIES", 17)
	digit_study = CompactDigitStudy.new()
	digit_study.custom_minimum_size = Vector2(306,478)
	body.add_child(digit_study)
	_heading(body,"COMPACT EQUIPMENT FACEPLATES",13)
	var face_row := HBoxContainer.new()
	body.add_child(face_row)
	for rack in [false,true,true]:
		var sample := FaceplateStudy.new()
		sample.rack = rack
		sample.custom_minimum_size = Vector2(84,43) if rack else Vector2(230,34)
		sample.identity = "NET-01" if rack else "SAT-01 TX"
		sample.context = "UNAVAILABLE" if rack else "HEO-001 / UNCONFIGURED"
		sample.selected = faceplate_samples.size() != 2
		if not sample.selected:
			sample.identity = "NET-02"
			sample.state = "READY"
			sample.context = "FREE"
		face_row.add_child(sample)
		faceplate_samples.append(sample)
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

func _show_workshop_page(index: int, pages: Array[Control], tabs: Array[Button], scroll: ScrollContainer) -> void:
	for i in range(pages.size()):
		pages[i].visible = i == index
		tabs[i].set_pressed_no_signal(i == index)
	scroll.scroll_vertical = 0

func _build_register_studies(parent: Control) -> void:
	_heading(parent, "07 / PRODUCTION REGISTER STUDIES", 17)
	_heading(parent, "Same production frames / B-D: all numbers segmented", 12)
	var controls := HBoxContainer.new()
	parent.add_child(controls)
	var groups: Array[VBoxContainer] = []
	var tabs: Array[Button] = []
	var names := ["WAREHOUSE", "LOGISTICS", "ELECTRICAL"]
	var variants := ["A / PRODUCTION REFERENCE", "B / BASELINE: BRACKETS + TRAILING MARKER", "C / BRACKETS ONLY", "D / TRAILING MARKER ONLY"]
	for kind in range(names.size()):
		var button := Button.new()
		button.text = names[kind]
		button.toggle_mode = true
		controls.add_child(button)
		tabs.append(button)
		var group := VBoxContainer.new()
		group.add_theme_constant_override("separation", 5)
		parent.add_child(group)
		groups.append(group)
		for variant in range(variants.size()):
			_heading(group, variants[variant], 13)
			var specimen := RegisterStudy.new()
			specimen.kind = kind
			specimen.variant = variant
			specimen.custom_minimum_size = Vector2(936, [113, 78, 110][kind])
			group.add_child(specimen)
			register_samples.append(specimen)
	for index in range(tabs.size()):
		tabs[index].pressed.connect(_show_register_group.bind(index, groups, tabs))
	_show_register_group(0, groups, tabs)

func _show_register_group(index: int, groups: Array[VBoxContainer], tabs: Array[Button]) -> void:
	for i in range(groups.size()):
		groups[i].visible = i == index
		tabs[i].set_pressed_no_signal(i == index)

func _build_mfd_studies(parent: Control) -> void:
	_heading(parent, "04 / MFD SOFTKEY STUDIES", 17)
	_heading(parent, "Click any command to test navigation selection; hold to inspect the pressed state.", 12)
	_heading(parent, "HORIZONTAL / APPROVED CENTERED END LIGHTS", 13)
	var captions := ["MAIN", "ELECTRICAL", "COMMS", "", "LOGISTICS", "DATA", "CONFIG"]
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	parent.add_child(row)
	for slot in range(captions.size()):
		var key := _study_key(row, captions[slot], "F%d" % (slot + 15), false)
		key.subsystem_active = slot == mfd_selected
		key.command_pressed.connect(_select_mfd.bind(slot))
		mfd_keys.append(key)
	_heading(parent, "SIDE RAIL / 23 × 69 / APPROVED LIGHT CHANNEL BASELINE", 13)
	var side := HBoxContainer.new()
	side.add_theme_constant_override("separation", 5)
	parent.add_child(side)
	for slot in range(3):
		var caption: String = ["BACK", "MODE", ""][slot]
		var key := _study_key(side, caption, "F%d" % (24 - slot), true)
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

func _study_key(parent: Control, caption: String, hint: String, vertical: bool) -> SoftkeyStudy:
	var key := SoftkeyStudy.new()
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
	for i in range(mfd_keys.size()):
		var selected := i == slot
		if mfd_keys[i].subsystem_active != selected:
			mfd_keys[i].subsystem_active = selected
			mfd_keys[i].queue_redraw()
	mfd_feedback.text = "NAVIGATION TEST / " + mfd_keys[slot].command

func _side_feedback(caption: String) -> void:
	mfd_feedback.text = "CONTEXT TEST / " + caption

func _select_mode(index: int) -> void:
	for i in range(mfd_selector_buttons.size()):
		var selected := i == index
		if mfd_selector_buttons[i].button_pressed != selected:
			mfd_selector_buttons[i].set_pressed_no_signal(selected)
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
	if palette_id == id and theme != null:
		return
	palette_id = id
	theme = P.make_theme(id)
	for specimen in specimens + compact_specimens:
		specimen.palette_id = id
	for key in mfd_keys:
		key.palette_id = id
		key.queue_redraw()
	for key in mfd_side_keys:
		key.palette_id = id
		key.queue_redraw()
	for frame in frame_samples:
		frame.palette_id = id
		frame.queue_redraw()
	for specimen in register_samples:
		specimen.palette_id = id
		specimen.queue_redraw()
	motion_study.set_palette(id)
	shell_study.set_palette(id)
	data_study.set_palette(id)
	comms_study.set_palette(id)
	sat_ctrl_study.set_palette(id)
	network_study.set_palette(id)
	software_study.set_palette(id)
	for panel in faceplate_samples:
		panel.palette_id = id
		panel.queue_redraw()
	for panel in [matrix, meters, compact_matrix, digit_study]:
		panel.palette_id = id
		panel.queue_redraw()
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), P.color(palette_id, "background"))
