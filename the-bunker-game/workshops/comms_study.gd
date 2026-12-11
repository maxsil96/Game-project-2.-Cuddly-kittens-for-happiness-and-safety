extends VBoxContainer
## COMMS layout study. Detached, synthetic specimens; no session or command dispatcher.
const P = preload("res://ui/palettes.gd")
var sample: OverviewStudy
var palette_id := "phosphor"
var description: Label
const DESCRIPTIONS = [
	"A / CURRENT GEOMETRY — 45-unit corridor, original cap order and three lower registers.",
	"BASELINE / CONTACT — accepted four-bay layout with contextual header and side-by-side registers.",
	"B / INSTRUMENT PANELS — enlarged local command caps, explicit equipment observations.",
	"C / SIGNAL CHAIN — two rows of compact antennas, routing spine and processor bank on the right.",
	"D / CHANNEL CONSOLE — four horizontal channel strips, vertical patch field and operator registers."
]

func _ready() -> void:
	add_theme_constant_override("separation", 4)
	var toolbar := HBoxContainer.new()
	add_child(toolbar)
	var variant := OptionButton.new()
	for caption in ["A / REFERENCE", "REFINED BASELINE", "B / INSTRUMENT PANELS", "C / SIGNAL CHAIN", "D / CHANNEL CONSOLE"]:
		variant.add_item(caption)
	variant.add_theme_font_size_override("font_size", 12)
	toolbar.add_child(variant)
	variant.select(1)
	var fixture := OptionButton.new()
	for caption in ["IDLE / CONFIGURED", "ACTIVE / TRANSFERS", "IMPAIRED / BLOCKED", "SAT-LR / PAIRED"]:
		fixture.add_item(caption)
	fixture.add_theme_font_size_override("font_size", 12)
	toolbar.add_child(fixture)
	description = Label.new()
	description.add_theme_font_size_override("font_size", 11)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.text = DESCRIPTIONS[1]
	add_child(description)
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(0, 450)
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.clip_contents = true
	add_child(holder)
	sample = OverviewStudy.new()
	sample.palette_id = palette_id
	sample.size = OverviewStudy.CANVAS
	holder.add_child(sample)
	holder.resized.connect(_fit.bind(holder))
	_fit(holder)
	variant.item_selected.connect(_variant)
	fixture.item_selected.connect(sample.set_fixture)
	var note := Label.new()
	note.text = "DEV ONLY / synthetic observations. A reconstructs source geometry, not an exact production render. Click art, faceplates, sockets or enabled caps; no station actions. Scroll to inspect the full 960 × 450 specimen."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 11)
	add_child(note)

func _fit(holder: Control) -> void:
	if not is_instance_valid(sample):
		return
	var factor := clampf(holder.size.x / OverviewStudy.CANVAS.x, 0.001, 1.0)
	sample.scale = Vector2.ONE * factor
	sample.position = Vector2(maxf(0.0, (holder.size.x - OverviewStudy.CANVAS.x * factor) * 0.5), 0)

func _variant(index: int) -> void:
	description.text = DESCRIPTIONS[index]
	sample.set_variant(index)

func set_palette(id: String) -> void:
	palette_id = id
	if is_instance_valid(sample):
		sample.set_palette(id)


class OverviewStudy:
	extends Control
	const P = preload("res://ui/palettes.gd")
	const D = preload("res://ui/instrumentation/instrument_draw.gd")
	const Cap = preload("res://ui/instrumentation/compact_instrument_button.gd")
	const Geometry = preload("res://ui/comms_asset_geometry.gd")
	const CANVAS := Vector2(960, 450)
	const IDS := ["SAT-01", "SAT-02", "HF-01", "VHF-01", "NET-01", "NET-02"]
	const KINDS := ["satellite", "satellite", "hf", "vhf", "processor", "processor"]
	const ART := {
		"satellite": preload("res://assets/illustrations/comms_satellite.svg"),
		"hf": preload("res://assets/illustrations/comms_hf.svg"),
		"vhf": preload("res://assets/illustrations/comms_vhf.svg"),
		"processor": preload("res://assets/illustrations/comms_processor.svg")
	}
	var palette_id := "phosphor"
	var variant := 1
	var fixture := 0
	var selected := 0
	var feedback := "SELECT ARTWORK / FACEPLATE — WORKSHOP ONLY"
	var caps: Array[Control] = []

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		_rebuild_caps()

	func set_variant(index: int) -> void:
		variant = clampi(index, 0, 4)
		feedback = "LAYOUT CHANGED / NO COMMAND ISSUED"
		_rebuild_caps()

	func set_fixture(index: int) -> void:
		fixture = clampi(index, 0, 3)
		feedback = "FIXTURE CHANGED / NO COMMAND ISSUED"
		_rebuild_caps()

	func set_palette(id: String) -> void:
		palette_id = id
		for cap in caps:
			if cap is Cap:
				cap.palette_id = id
		queue_redraw()

	func _ink(role: String) -> Color:
		return P.color(palette_id, role)

	func _text(rect: Rect2, value: String, fs: int = 10, role: String = "text") -> void:
		var font := P.technical_font()
		var baseline := rect.position.y + (rect.size.y - font.get_height(fs)) * 0.5 + font.get_ascent(fs)
		draw_string(font, Vector2(rect.position.x, baseline), value, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x, fs, _ink(role))

	func _frame(rect: Rect2, title: String = "") -> void:
		draw_rect(rect, _ink("panel"))
		draw_rect(rect, _ink("border"), false)
		if not title.is_empty():
			_text(Rect2(rect.position + Vector2(6, 1), Vector2(rect.size.x - 12, 13)), title, 10, "muted")
			draw_line(rect.position + Vector2(0, 15), rect.position + Vector2(rect.size.x, 15), _ink("border"))

	func _bay(i: int) -> Rect2:
		if variant == 3:
			if i < 4:
				return Rect2(4+float(i%2)*246,44+floorf(float(i)/2.0)*130,242,116)
			return Rect2(626,44+float(i-4)*130,330,116)
		if variant == 4:
			if i < 4:
				return Rect2(4,44+float(i)*100,400,94)
			return Rect2(510,44+float(i-4)*106,190,100)
		if i < 4:
			return Rect2(float(i) * 240.0 + 4.0, 44, 232, 212 if variant == 0 else 234)
		return Rect2(4 + float(i - 4) * 184.0, 305, 178, 139)

	func _rack_stack_x() -> float:
		return 90.0

	func _rack_stack_width() -> float:
		return 84.0

	func _face(i: int) -> Rect2:
		var b := _bay(i)
		if variant == 3:
			return Rect2(b.position+Vector2(4,3),Vector2(234,30)) if i < 4 else Rect2(b.position+Vector2(130,4),Vector2(194,43))
		if variant == 4:
			return Rect2(b.position+Vector2(98,4),Vector2(138,34)) if i < 4 else Rect2(b.position+Vector2(92,4),Vector2(94,43))
		if i < 4:
			return Rect2(float(i) * 240.0 + 5.0, 45, 230, 34)
		return Rect2(b.position + Vector2(90, 4), Vector2(84, 43))

	func _art_rect(i: int) -> Rect2:
		var b := _bay(i)
		if i < 4:
			if variant == 2:
				return Rect2(b.position+Vector2(7,62),Vector2(128,128))
			if variant == 3:
				return Rect2(b.position+Vector2(3,34),Vector2(70,70))
			if variant == 4:
				return Rect2(b.position+Vector2(4,3),Vector2(88,88))
			var x := float(i) * 240.0
			return Rect2(x + 4, 102, 154, 154) if i < 2 else Rect2(x + 6, 104, 148, 148)
		var geometry: Dictionary = Geometry.GEOMETRY["processor"]
		var points: Array = geometry.regions.selection_region
		var first: Array = points[0]
		var bounds := Rect2(Vector2(float(first[0]), float(first[1])), Vector2.ZERO)
		for xy in points:
			bounds = bounds.expand(Vector2(float(xy[0]), float(xy[1])))
		var dims: Array = geometry.size
		var extent := Vector2.ONE * (94.0 if variant >= 3 else 110.0)
		var center := b.position + Vector2(70,58) if variant == 3 else (b.position+Vector2(49,50) if variant == 4 else b.position+Vector2(44,69.5))
		return Rect2(center - bounds.get_center() / Vector2(float(dims[0]), float(dims[1])) * extent, extent)

	func _art_point(i: int, xy: Array) -> Vector2:
		var geometry: Dictionary = Geometry.GEOMETRY[KINDS[i]]
		var dims: Array = geometry.size
		var source := Vector2(float(dims[0]), float(dims[1]))
		var rect := _art_rect(i)
		var fitted := source * minf(rect.size.x / source.x, rect.size.y / source.y)
		return rect.get_center() - fitted * 0.5 + Vector2(float(xy[0]), float(xy[1])) / source * fitted

	func _anchor(i: int) -> Vector2:
		return _art_point(i, Geometry.GEOMETRY[KINDS[i]].anchors.data_port)

	func _port(i: int) -> Vector2:
		var anchor := _anchor(i)
		var b := _bay(i)
		if variant == 3:
			return b.position+Vector2(74,107) if i < 4 else b.position+Vector2(10,58)
		if variant == 4:
			return b.position+Vector2(390,80) if i < 4 else b.position+Vector2(10,50)
		if i >= 4:
			return Vector2(anchor.x, 315)
		if variant == 0:
			return Vector2(anchor.x, 246)
		# The local bank sits under the artwork; the internal lead skirts it.
		return Vector2(float(i) * 240.0 + 156, 268)

	func _ready_unit(i: int) -> bool:
		return not (fixture == 2 and i == 1)

	func _linked(i: int) -> bool:
		return (fixture == 1 and i in [0, 2]) or (fixture == 3 and i in [0, 1])

	func _rack(i: int) -> int:
		if fixture == 3 and i < 2:
			return 4
		if fixture == 2 and i == 3:
			return -1
		return 4 if i < 2 else 5

	func _owner(i: int) -> String:
		if fixture == 3 and i == 4:
			return "SAT-LR"
		if fixture == 1:
			return "SAT-01" if i == 4 else "HF-01"
		return "FREE"

	func _target(i: int) -> String:
		if fixture == 3 and i < 2:
			return "HEO-001"
		return ["LEO-007", "LEO-012", "RLY-01", "RLY-02"][i]

	func _tracking(i: int) -> bool:
		return i < 2 and (_linked(i) or (fixture == 0 and i == 0))

	func _carrier(i: int) -> bool:
		if i == 0 and fixture == 3:
			return false # TX dish has no independent RX indication.
		return _linked(i) or (fixture == 0 and i in [0, 2]) or (fixture == 2 and i == 3)

	func _inhibitor(i: int) -> String:
		if not _ready_unit(i):
			return "POST FAIL / NOT READY"
		if fixture == 3 and i == 1:
			return "SHARED CONTROL / SAT-01"
		if _rack(i) < 0:
			return "ASSIGN NET FIRST"
		if _linked(i):
			return "SESSION LINKED"
		if _owner(_rack(i)) != "FREE":
			return "NET RESERVED"
		if not _carrier(i):
			return "NO CARRIER"
		return "CONNECT AVAILABLE"

	func _cap(rect: Rect2, caption: String, i: int, enabled: bool = true, lamp: bool = false, on: bool = false) -> void:
		var b := Cap.new()
		b.palette_id = palette_id
		b.lamp = lamp
		b.indicator_on = on
		var compact_captions := {"ANTI-ICE":"ANTI", "SEND DIAG":"DIAG", "SAT CTRL":"CTRL", "SAT DATA":"DATA"}
		b.text = str(compact_captions.get(caption,caption)) if variant >= 3 and rect.size.x < 52.0 else caption
		b.disabled = not enabled
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 9 if lamp or rect.size.y < 20.0 else 10)
		add_child(b)
		b.position = rect.position
		b.size = rect.size
		b.pressed.connect(_preview.bind(i, caption))
		caps.append(b)

	func _hit(rect: Rect2, i: int) -> void:
		var b := Button.new()
		b.flat = true
		b.focus_mode = Control.FOCUS_NONE
		b.self_modulate = Color.TRANSPARENT
		add_child(b)
		b.position = rect.position
		b.size = rect.size
		b.pressed.connect(_select.bind(i))
		caps.append(b)

	func _rebuild_caps() -> void:
		for cap in caps:
			remove_child(cap)
			cap.queue_free()
		caps.clear()
		_cap(Rect2(845, 266, 107, 28) if variant == 0 else Rect2(845, 6, 107, 26), "CATALOGUE", -1)
		for i in range(6):
			_hit(_face(i), i)
			var port := _port(i)
			_cap(Rect2(port - Vector2(9, 9), Vector2(18, 18)), "o" if i >= 4 or _rack(i) >= 0 else "+", i, i >= 4 or not _linked(i))
			if i >= 4:
				_cap(_rack_power_rect(i), "STOP", i)
				continue
			if i < 2:
				for j in range(3):
					_cap(_heater_rect(i,j), ["OFF", "ANTI-ICE", "DE-ICE"][j], i, j != 1, true, j == 1)
			var linked := _linked(i)
			var pair_secondary := fixture == 3 and i == 1
			var ready := _ready_unit(i)
			var rack_caption: String = IDS[_rack(i)] if _rack(i) >= 0 else "NO NET"
			var connect_ok := linked or _inhibitor(i) == "CONNECT AVAILABLE"
			var commands: Array
			var enabled: Array
			if i < 2:
				commands = ["CAT", "HOLD" if _tracking(i) else "TRACK", "DROP" if linked else "CONNECT", rack_caption, "SEND DIAG", "STOP"]
				enabled = [true, ready, connect_ok, not linked, linked, true]
				if pair_secondary:
					commands = ["CAT", "SAT CTRL", "SAT DATA", "", "", "STOP"]
					enabled = [true, true, true, false, false, true]
				elif variant > 0:
					commands = [commands[0], commands[3], commands[1], commands[2], commands[4], commands[5]]
					enabled = [enabled[0], enabled[3], enabled[1], enabled[2], enabled[4], enabled[5]]
			else:
				commands = [_target(i), "DROP" if linked else "CONNECT", rack_caption, "QUERY", "", "STOP"]
				enabled = [not linked, connect_ok, not linked, linked, false, true]
				if variant > 0:
					commands = [commands[0], commands[2], commands[1], commands[3], "", commands[5]]
					enabled = [enabled[0], enabled[2], enabled[1], enabled[3], false, enabled[5]]
			for j in range(6):
				var caption: String = commands[j]
				if not caption.is_empty():
					_cap(_command_rect(i,j), caption, i, enabled[j])
		var info := _info_rect()
		var command_width := 62.0 if variant == 0 else (info.size.x - 24.0) / 3.0
		for j in range(3):
			_cap(Rect2(info.position.x+8+float(j)*(command_width+4), info.end.y-18, command_width, 17), ["INSPECT", "DETAIL", "EQUIP"][j], -2)
		var operations := _traffic_rect()
		_cap(Rect2(758, 416, 192, 19) if variant == 0 else Rect2(operations.position.x, 416, 950-operations.position.x, 19), "NETWORK / ACTIVITY", -1)
		queue_redraw()

	func _rack_power_rect(i: int) -> Rect2:
		var b := _bay(i)
		if variant == 3:
			return Rect2(b.position+Vector2(230,85),Vector2(94,23))
		if variant == 4:
			return Rect2(b.position+Vector2(94,77),Vector2(90,20))
		return Rect2(b.position + Vector2(90,113),Vector2(84,22))

	func _heater_rect(i: int, j: int) -> Rect2:
		var b := _bay(i)
		if variant == 3:
			return Rect2(b.position+Vector2(86+float(j)*50,35),Vector2(48,17))
		if variant == 4:
			return Rect2(b.position+Vector2(242+float(j)*50,4),Vector2(48,18))
		return Rect2(float(i)*240.0+8+float(j)*76,81,72,20)

	func _command_rect(i: int, j: int) -> Rect2:
		var b := _bay(i)
		if variant == 3:
			return Rect2(b.position+Vector2(86+float(j%3)*50,54+floorf(float(j)/3.0)*20),Vector2(48,18))
		if variant == 4:
			return Rect2(b.position+Vector2(242+float(j%3)*50,25+floorf(float(j)/3.0)*21),Vector2(48,19))
		if variant == 2:
			return Rect2(b.position+Vector2(142,62+float(j)*25),Vector2(84,23))
		var rows := [106.0,130.0,156.0,180.0,204.0,230.0]
		return Rect2(float(i)*240.0+162,rows[j],68,22)

	func _select(i: int) -> void:
		selected = i
		feedback = IDS[i] + " / SELECTED FOR INSPECTION"
		queue_redraw()

	func _preview(i: int, caption: String) -> void:
		if i == -2:
			i = selected
		if i >= 0:
			selected = i
		feedback = ("SYSTEM" if i < 0 else str(IDS[i])) + " / " + caption + " — SPECIMEN ONLY"
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			for i in range(6):
				if _art_rect(i).has_point(event.position) and _bay(i).has_point(event.position):
					_select(i)
					accept_event()
					return

	# Logical rectangles are checked without relying on a headless raster.
	func geometry_issues() -> Array[String]:
		var issues: Array[String] = []
		var info := _info_rect()
		var matrix := _matrix_rect()
		var traffic := _traffic_rect()
		if info.intersects(matrix) or matrix.intersects(traffic) or info.intersects(traffic):
			issues.append("Lower register intersection")
		for j in range(10):
			var cell := _matrix_cell(j)
			cell.position += matrix.position
			if not matrix.encloses(cell):
				issues.append("Annunciator outside matrix: " + str(cell))
		if variant > 0 and variant < 3:
			var display := _corridor().grow(-2.0)
			for i in range(4):
				var y := _lane(i)
				if y-2.0 < display.position.y or y+2.0 > display.end.y:
					issues.append("Route lane or arrow outside recessed face: " + str(i))
		if variant > 0:
			if traffic.intersects(_download_rect()) or matrix.intersects(_download_rect()) or info.intersects(_download_rect()):
				issues.append("Activity and download register intersection")
			for i in range(6):
				for region in [info,matrix,traffic,_download_rect()]:
					if _bay(i).intersects(region):
						issues.append("Equipment/register intersection: " + IDS[i])
		for i in range(caps.size()):
			var r := Rect2(caps[i].position, caps[i].size)
			if not Rect2(Vector2.ZERO, CANVAS).encloses(r):
				issues.append("Control outside canvas: " + str(r))
			for j in range(i):
				var other := Rect2(caps[j].position, caps[j].size)
				if r.intersects(other):
					issues.append("Control intersection: " + str(r) + " / " + str(other))
		return issues

	func _header() -> void:
		_text(Rect2(0, 0, 190, 21), "COMMUNICATIONS", 20, "text_bright")
		_text(Rect2(0, 22, 185, 14), "SYSTEM OPERATIONS", 11, "muted")
		var links := 2 if fixture == 1 else (1 if fixture == 3 else 0)
		var ready := "5/6 READY" if fixture == 2 else "6/6 READY"
		var free := "%d FREE" % (2 - links)
		var active := "02" if fixture == 1 else ("01" if fixture == 3 else "00")
		var labels: Array
		var values: Array
		var widths: Array
		if variant == 0:
			labels = ["EQUIPMENT", "LINK", "PROCESSING", "NEXT AOS / PRED", "NEXT LOS / PRED", "EXCHANGES", "DEL / DEMAND", "UNSERVED"]
			values = [ready, "%d LINKED" % links, free, "LEO-012 03:42", "LEO-007 06:18", active, "1.2 / 1.2 kW", "0.0 kW"]
			widths = [88, 88, 88, 114, 114, 72, 126, 76]
		else:
			labels = ["STATION CONDITION", "SESSION / NET", "SELECTED CONTACT", "EXCHANGES", "DEL / DEMAND"]
			values = ["DEGRADED / 5 READY" if fixture == 2 else "6 / 6 READY", "%d LINK / %d FREE" % [links, 2-links], _selected_contact(), active, "1.2 / 1.2 kW"]
			widths = [146, 127, 175, 76, 125]
		var x := 190.0
		for i in range(labels.size()):
			var width: float = widths[i]
			var rect := Rect2(x, 1, width - 4, 34)
			if variant == 0 and i < 3:
				_frame(rect)
			else:
				draw_line(rect.position, rect.position + Vector2(0, 34), _ink("border"))
			_text(Rect2(x+5, 2, width-10, 13), labels[i], 9, "muted")
			_text(Rect2(x+5, 16, width-10, 17), values[i], 11, "alert_caution" if fixture == 2 and i == 0 else "text_bright")
			x += width
		draw_line(Vector2(0, 37), Vector2(960, 37), _ink("border"))

	func _selected_contact() -> String:
		if selected >= 4:
			return IDS[selected] + " / " + _owner(selected)
		if selected >= 2:
			return _target(selected) + (" / CARRIER" if _carrier(selected) else " / NO CARR")
		if fixture == 3:
			return "HEO-001 / " + ("TX" if selected == 0 else "RX")
		# Authored synthetic predicted windows; independent of actual RF observation.
		return _target(selected) + (" / LOS 06:18" if selected == 0 else " / AOS 03:42")

	func _corridor() -> Rect2:
		return Rect2(4, 258, 952, 45) if variant == 0 else Rect2(4, 280, 952, 24)

	func _lane(i: int) -> float:
		return 266.0 + float(i)*10.0 if variant == 0 else 284.0 + float(i)*5.0

	func _routes() -> void:
		if variant >= 3:
			_broad_routes()
			return
		var corridor := _corridor()
		if variant == 0:
			_frame(corridor)
			draw_line(Vector2(839, 258), Vector2(839, 303), _ink("border"))
		else:
			# Same physical bezel, recessed face and directional edges as the LED windows.
			# Preserve the four lane coordinates, socket hit regions and route paint order.
			D.draw_display_housing(self, corridor, palette_id)
		for active in [false, true]:
			for i in range(4):
				var rack := _rack(i)
				if rack < 0 or _linked(i) != active:
					continue
				var a := _port(i)
				var b := _port(rack)
				var y := _lane(i)
				var points := PackedVector2Array([a, Vector2(a.x, y), Vector2(b.x, y), b])
				if active:
					draw_polyline(points, _ink("accent"), 1.5, true)
				else:
					for j in range(3):
						draw_dashed_line(points[j], points[j+1], _ink("muted"), 1.0, 5.0)
				# Fixed observed interval arrows, not animated fictional traffic.
				if active and fixture == 1:
					var tx := i == 0
					var direction := signf(a.x-b.x) if tx else signf(b.x-a.x)
					var tip := Vector2(lerpf(a.x,b.x,0.55), y)
					if not is_zero_approx(direction):
						var half_height := 3.0 if variant == 0 else 2.0
						draw_colored_polygon(PackedVector2Array([tip, tip+Vector2(-5*direction,-half_height), tip+Vector2(-5*direction,half_height)]), _ink("text_bright"))

	func _broad_routes() -> void:
		if variant == 3:
			D.draw_display_housing(self,Rect2(500,44,122,260),palette_id)
			for y in [160.0,290.0]:
				D.draw_display_housing(self,Rect2(4,y,496,14),palette_id)
			_text(Rect2(506,45,110,15),"ROUTING FIELD",9,"muted")
		else:
			D.draw_display_housing(self,Rect2(408,44,98,394),palette_id)
			_text(Rect2(413,46,88,15),"PATCH FIELD",9,"muted")
		for active in [false,true]:
			for i in range(4):
				var rack := _rack(i)
				if rack < 0 or _linked(i) != active:
					continue
				var a := _port(i)
				var b := _port(rack)
				var lane := 518.0+float(i)*26 if variant == 3 else 423.0+float(i)*21
				var points: PackedVector2Array
				if variant == 3:
					var gutter := _bay(i).end.y+4+float(i%2)*5
					points = PackedVector2Array([a,Vector2(a.x,gutter),Vector2(lane,gutter),Vector2(lane,b.y),b])
				else:
					points = PackedVector2Array([a,Vector2(lane,a.y),Vector2(lane,b.y),b])
				if active:
					draw_polyline(points,_ink("accent"),1.5,true)
				else:
					for j in range(points.size()-1):
						draw_dashed_line(points[j],points[j+1],_ink("muted"),1.0,5.0)
				if active and fixture == 1:
					var tip := Vector2(lane,(points[points.size()-3].y+b.y)*0.5)
					var direction := signf(b.y-points[points.size()-3].y)
					if i == 0:
						direction = -direction
					if not is_zero_approx(direction):
						draw_colored_polygon(PackedVector2Array([tip,tip+Vector2(-2,-5*direction),tip+Vector2(2,-5*direction)]),_ink("text_bright"))

	func _local_bank(i: int, rect: Rect2) -> void:
		var labels: Array = ["RDY","TRK","RF","LINK"] if i < 2 else ["RDY","CARR","LINK"]
		var states: Array = [_ready_unit(i),_tracking(i),_carrier(i),_linked(i)] if i < 2 else [_ready_unit(i),_carrier(i),_linked(i)]
		if fixture == 3 and i < 2:
			labels[3] = "PAIR"
			if i == 0:
				labels[2] = "TX"
				states[2] = true
		var width := rect.size.x/float(labels.size())
		for j in range(labels.size()):
			D.draw_annunciator(self,Rect2(rect.position+Vector2(float(j)*width,0),Vector2(width-2,rect.size.y)),labels[j],palette_id,"accent" if states[j] else "",9,true)

	func _art_observation(i: int) -> void:
		draw_texture_rect(ART[KINDS[i]],_art_rect(i),false,_ink("text_bright") if _ready_unit(i) else Color(_ink("muted"),0.8))
		if _carrier(i):
			var origin := _art_point(i,Geometry.GEOMETRY[KINDS[i]].anchors.rf_origin)
			if i >= 2:
				draw_arc(origin,7,PI,TAU,12,_ink("accent"),1.0,true)
			else:
				var axis := _art_point(i,Geometry.GEOMETRY[KINDS[i]].anchors.rf_axis)-origin
				var direction := axis.normalized()
				draw_line(origin,origin+direction*15+direction.orthogonal()*5,_ink("accent"),1.0,true)
				draw_line(origin,origin+direction*15-direction.orthogonal()*5,_ink("accent"),1.0,true)
		if selected == i:
			var poly := PackedVector2Array()
			for xy in Geometry.GEOMETRY[KINDS[i]].regions.selection_region:
				poly.append(_art_point(i,xy))
			if not poly.is_empty():
				poly.append(poly[0])
				draw_polyline(poly,_ink("accent"),1.3,true)

	func _alternate_antenna(i: int) -> void:
		var b := _bay(i)
		var anchor := _anchor(i)
		var port := _port(i)
		if variant == 2:
			draw_line(b.position+Vector2(138,62),b.position+Vector2(138,208),_ink("border"))
			draw_line(b.position+Vector2(142,109),b.position+Vector2(226,109),_ink("border_bright"))
			draw_polyline(PackedVector2Array([anchor,Vector2(anchor.x,250),Vector2(port.x,250),port]),_ink("border"),1.0,true)
			_art_observation(i)
			_text(Rect2(b.position+Vector2(8,190),Vector2(126,12)),_target(i),10,"text_bright")
			_text(Rect2(b.position+Vector2(8,202),Vector2(126,11)),_inhibitor(i),9,"alert_caution" if not _ready_unit(i) else "muted")
			_local_bank(i,Rect2(b.position+Vector2(5,214),Vector2(138,17)))
			_text(Rect2(b.position+Vector2(167,213),Vector2(59,16)),"DATA PORT",9,"muted")
			if i >= 2:
				D.draw_equipment_designation(self,Rect2(b.position+Vector2(6,37),Vector2(130,16)),"HF" if i == 2 else "VHF","LONG RANGE" if i == 2 else "REGIONAL",palette_id)
			if fixture == 3 and i == 1:
				_text(_command_rect(i,3),"SAT-LR PAIR",9,"accent")
				_text(_command_rect(i,4),"CTRL SAT-01",9,"muted")
			return
		if variant == 3:
			draw_polyline(PackedVector2Array([anchor,Vector2(anchor.x,b.end.y-9),port]),_ink("border"),1.0,true)
			_art_observation(i)
			_local_bank(i,Rect2(b.position+Vector2(86,95),Vector2(148,17)))
			if i >= 2:
				_text(Rect2(b.position+Vector2(86,35),Vector2(148,17)),"HF / LONG RANGE" if i == 2 else "VHF / REGIONAL",10,"muted")
			else:
				_text(Rect2(b.position+Vector2(5,104),Vector2(58,11)),"0.3/0.3 kW",9,"muted")
		else:
			draw_polyline(PackedVector2Array([anchor,Vector2(anchor.x,b.end.y-7),Vector2(port.x,b.end.y-7),port]),_ink("border"),1.0,true)
			_art_observation(i)
			_local_bank(i,Rect2(b.position+Vector2(98,43),Vector2(138,17)))
			_text(Rect2(b.position+Vector2(98,63),Vector2(140,16)),_inhibitor(i),9,"alert_caution" if not _ready_unit(i) else "muted")
			if i >= 2:
				_text(Rect2(b.position+Vector2(242,4),Vector2(148,18)),"HF / LONG RANGE" if i == 2 else "VHF / REGIONAL",10,"muted")
			_text(Rect2(b.position+Vector2(245,68),Vector2(124,15)),"DATA PORT",9,"muted")
			if i < 2:
				_text(Rect2(b.position+Vector2(98,80),Vector2(140,12)),"HEAT 0.3 / 0.3 kW",9,"muted")
		if fixture == 3 and i == 1:
			_text(_command_rect(i,3),"LR PAIR",9,"accent")
			_text(_command_rect(i,4),"CTRL 01",9,"muted")

	func _antenna(i: int) -> void:
		if variant >= 2:
			_alternate_antenna(i)
			return
		var x := float(i) * 240.0
		var bay := _bay(i)
		draw_line(Vector2(x+158, 103), Vector2(x+158, 252), _ink("border"))
		draw_line(Vector2(x+162, 227), Vector2(x+230, 227), _ink("border"))
		if variant > 0:
			draw_line(Vector2(x+162, 153), Vector2(x+230, 153), _ink("border_bright"))
		if i >= 2:
			D.draw_equipment_designation(self, Rect2(x+10,81,144,16), "HF" if i == 2 else "VHF", "LONG RANGE" if i == 2 else "REGIONAL", palette_id)
		var anchor := _anchor(i)
		var socket := _port(i)
		if variant == 0:
			draw_line(anchor, socket, _ink("border"), 1.0, true)
		else:
			draw_polyline(PackedVector2Array([anchor, Vector2(anchor.x, 250), Vector2(socket.x, 250), socket]), _ink("border"), 1.0, true)
		draw_texture_rect(ART[KINDS[i]], _art_rect(i), false, _ink("text_bright") if _ready_unit(i) else Color(_ink("muted"), 0.8))
		if _carrier(i):
			var origin := _art_point(i, Geometry.GEOMETRY[KINDS[i]].anchors.rf_origin)
			if i >= 2:
				draw_arc(origin, 10, PI, TAU, 16, _ink("accent"), 1.0, true)
			else:
				var axis := _art_point(i, Geometry.GEOMETRY[KINDS[i]].anchors.rf_axis) - origin
				var direction := axis.normalized()
				var side := direction.orthogonal()
				draw_line(origin, origin+direction*31+side*10, Color(_ink("accent"), 0.55), 1.0, true)
				draw_line(origin, origin+direction*31-side*10, Color(_ink("accent"), 0.55), 1.0, true)
		if fixture == 3 and i == 1:
			_text(Rect2(x+163,180,67,22), "SAT-LR PAIR", 9, "accent")
			_text(Rect2(x+163,204,67,22), "CTRL SAT-01", 9, "muted")
		if variant > 0:
			var labels: Array = ["RDY", "TRK", "RF", "LINK"] if i < 2 else ["RDY", "CARR", "LINK"]
			if fixture == 3 and i == 0:
				labels[2] = "TX"
			var states: Array = [_ready_unit(i), _tracking(i), _carrier(i), _linked(i)] if i < 2 else [_ready_unit(i), _carrier(i), _linked(i)]
			if fixture == 3 and i == 0:
				states[2] = true
			if fixture == 3 and i < 2:
				labels[3] = "PAIR"
			var width := 138.0 / float(labels.size())
			for j in range(labels.size()):
				var rect := Rect2(x+9+float(j)*width, 258, width-2, 17)
				D.draw_annunciator(self, rect, labels[j], palette_id, "accent" if states[j] else "", 9, true)
			# Physical socket remains separately clickable beside the bank.
			_text(Rect2(x+171, 257, 59, 16), "DATA PORT", 9, "muted")
		elif i < 2:
			D.draw_local_status(self, Rect2(x+11, 104, 67, 13), "TRACKING" if _tracking(i) else "HOLD", palette_id, "accent" if _tracking(i) else "muted")
		if selected == i:
			var poly := PackedVector2Array()
			for xy in Geometry.GEOMETRY[KINDS[i]].regions.selection_region:
				poly.append(_art_point(i, xy))
			if not poly.is_empty():
				poly.append(poly[0])
				draw_polyline(poly, _ink("accent"), 1.3, true)
		if not _ready_unit(i):
			_text(Rect2(bay.position.x+9, 237, 135, 14), "POST FAIL", 10, "alert_caution")

	func _rack_panel(i: int) -> void:
		var bay := _bay(i)
		if variant >= 3:
			_broad_rack(i,bay)
			return
		var stack := _rack_stack_x()
		var well := stack-2.0
		draw_line(bay.position+Vector2(well,4), bay.position+Vector2(well,135), _ink("border"))
		draw_line(_port(i), _anchor(i), _ink("border"), 1.0, true)
		draw_texture_rect(ART["processor"], _art_rect(i), false, _ink("text_bright"))
		_text(Rect2(bay.position+Vector2(stack+4,48), Vector2(_rack_stack_width()-4,13)), "0.10 kW DEL", 10)
		_text(Rect2(bay.position+Vector2(stack+4,63), Vector2(_rack_stack_width()-4,13)), "0.10 kW REQ", 10, "muted")
		for n in range(6):
			draw_rect(Rect2(bay.position+Vector2(stack+4+float(n%3)*23,82+floorf(float(n)/3.0)*12), Vector2(18,8)), _ink("accent" if n < 3 else "border"), n < 3)
		_text(Rect2(bay.position+Vector2(stack+6,99), Vector2(_rack_stack_width()-8,12)), "RESERVED" if _owner(i) != "FREE" else "AVAILABLE", 9, "muted")

	func _broad_rack(i: int, bay: Rect2) -> void:
		var anchor := _anchor(i)
		var port := _port(i)
		draw_polyline(PackedVector2Array([port,Vector2(port.x+12,port.y),Vector2(port.x+12,anchor.y),anchor]),_ink("border"),1.0,true)
		draw_texture_rect(ART["processor"],_art_rect(i),false,_ink("text_bright"))
		var stack := 130.0 if variant == 3 else 94.0
		var width := 190.0 if variant == 3 else 90.0
		_text(Rect2(bay.position+Vector2(stack,49),Vector2(width,12)),"0.10 kW DEL / REQ" if variant == 3 else "0.10 / 0.10 kW",10)
		_text(Rect2(bay.position+Vector2(stack,63),Vector2(width,12)), "RESERVED" if _owner(i) != "FREE" else "AVAILABLE",9,"accent" if _owner(i) != "FREE" else "muted")
		if variant == 3:
			for n in range(6):
				draw_rect(Rect2(bay.position+Vector2(stack+float(n%3)*23,81+floorf(float(n)/3.0)*12),Vector2(18,8)),_ink("accent" if n < 3 else "border"),n < 3)

	func _register_rows(rect: Rect2, rows: Array) -> void:
		for j in range(rows.size()):
			var row: Array = rows[j]
			_text(Rect2(rect.position+Vector2(7, 18+float(j)*15), Vector2(rect.size.x-14, 14)), row[0], 10, row[1])

	func _info_rect() -> Rect2:
		if variant == 3:
			return Rect2(4,305,300,131)
		if variant == 4:
			return Rect2(706,44,250,131)
		return Rect2(372,305,216 if variant == 0 else 174,131)

	func _matrix_rect() -> Rect2:
		if variant == 3:
			return Rect2(308,305,156,131)
		if variant == 4:
			return Rect2(510,256,156,131)
		return Rect2(592 if variant == 0 else 550,305,156,131)

	func _matrix_cell(index: int) -> Rect2:
		if variant == 0:
			return D.compact_matrix_cell(index)
		return Rect2(4+floori(float(index)/5.0)*75,17+(index%5)*22,73,21)

	func _traffic_rect() -> Rect2:
		if variant == 3:
			return Rect2(468,305,240,109)
		if variant == 4:
			return Rect2(706,180,122,234)
		return Rect2(752,305,204,131) if variant == 0 else Rect2(710,305,118,109)

	func _download_rect() -> Rect2:
		if variant == 3:
			return Rect2(712,305,244,109)
		if variant == 4:
			return Rect2(832,180,124,234)
		return Rect2(832,305,124,109)

	func _registers() -> void:
		var info := _info_rect()
		var cond := _matrix_rect()
		var traffic := _traffic_rect()
		_frame(info, "SELECTED EQUIPMENT")
		_frame(cond, "ANNUNCIATORS")
		_frame(traffic, "ACTIVITY / %02d" % (2 if fixture == 1 else (1 if fixture == 3 else 0)) if variant == 0 else "TX / RX ACTIVITY")
		if selected < 4:
			var selected_rack := _rack(selected)
			var lines := [[IDS[selected]+" / "+("READY" if _ready_unit(selected) else "FAULT"), "text_bright"],
				["TARGET  "+_target(selected), "text"],
				["NET     "+(str(IDS[selected_rack]) if selected_rack >= 0 else "UNASSIGNED"), "text"],
				[_inhibitor(selected), "accent" if _linked(selected) else ("alert_caution" if fixture == 2 else "muted")],
				["MODE  "+("LONG RANGE" if fixture == 3 else "STANDARD") if selected < 2 else ("NATIVE RADIO / ROUTED" if variant == 0 else "NATIVE / ROUTED"), "muted"]]
			_register_rows(info, lines)
		else:
			_register_rows(info, [[IDS[selected]+" / READY","text_bright"],["OWNER  "+_owner(selected),"text"],["0.10 / 0.10 kW","text"],["POST COMPLETE","accent"]])
		for j in range(10):
			var rect := _matrix_cell(j)
			rect.position += cond.position
			var names := ["ELEC PWR","HEAT PWR","POST FAIL","ICE LOCK","DRV FAIL","SAT-LR"]
			var name_text: String = names[j] if j < names.size() else "RSVD %02d" % (j+1)
			var role := "alert_caution" if fixture == 2 and j == 2 else ("accent" if fixture == 3 and j == 5 else "")
			D.draw_annunciator(self, rect, name_text, palette_id, role, 9, true, fixture == 2 and j == 4, j >= names.size())
		if variant == 0:
			var legend := D.compact_matrix_legend_rect()
			legend.position += cond.position
			D.draw_centered_label(self, legend, "! ACTIVE / ? STALE", _ink("muted"), 9)
		if variant == 0:
			if fixture == 1:
				_register_rows(traffic, [["SAT-01 / NATIVE DIAG","text_bright"],["TX  384 / 768 B","text"],["HF-01 / RLY-01 FILE","text_bright"],["RX  1.5 / 4.0 KiB","text"]])
				D.draw_progress(self, Rect2(traffic.position+Vector2(8,83), Vector2(traffic.size.x-16,9)), 0.375, palette_id, 18)
			elif fixture == 3:
				_register_rows(traffic, [["SAT-LR / NATIVE DIAG","text_bright"],["WAIT ACK","text"],["TX SAT-01 / RX SAT-02","muted"]])
			else:
				_register_rows(traffic, [["NO ACTIVE EXCHANGES","muted"]])
		else:
			var download := _download_rect()
			_frame(download, "DOWNLOADS")
			if fixture == 1:
				_register_rows(traffic, [["SAT-01 / TX","text_bright"],["384 / 768 B","text"],["HF-01 / RX","text_bright"],["1.5 KiB","text"]])
				_register_rows(download, [["RLY-01 / FILE","text_bright"],["RX 1.5 / 4 KiB","text"],["ACTIVE","accent"]])
				D.draw_progress(self, Rect2(download.position+Vector2(8,75),Vector2(download.size.x-16,10)), 0.375, palette_id, 12)
			elif fixture == 3:
				_register_rows(traffic, [["SAT-LR / DIAG","text_bright"],["WAIT ACK","text"],["RX SAT-02","muted"]])
				_register_rows(download, [["NO ACTIVE JOB","muted"]])
			else:
				_register_rows(traffic, [["NO EXCHANGES","muted"]])
				_register_rows(download, [["NO ACTIVE JOB","muted"]])
		if variant == 4:
			var routing := Rect2(510,392,190,40)
			_frame(routing,"ROUTING STATUS")
			var reserved := 2 if fixture == 1 else (1 if fixture == 3 else 0)
			var configured := 3 if fixture in [2,3] else 4
			_text(Rect2(routing.position+Vector2(7,19),Vector2(176,15)),"%d CONFIG / %d RESERVED" % [configured,reserved],10,"text")
		var feedback_x := 510.0 if variant == 4 else info.position.x
		_frame(Rect2(feedback_x,436,956-feedback_x,14))
		_text(Rect2(feedback_x+8,436,948-feedback_x,14), feedback, 9, "muted")

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, CANVAS), _ink("background"))
		_header()
		for i in range(6):
			_frame(_bay(i))
		_routes()
		var faces: Array = []
		for i in range(6):
			if i < 4:
				_antenna(i)
			else:
				_rack_panel(i)
			var identity: String = IDS[i]
			if fixture == 3 and i < 2:
				identity += " TX" if i == 0 else " RX"
			var context := _target(i) if i < 4 else _owner(i)
			var state := "READY" if _ready_unit(i) else "FAULT"
			faces.append(D.faceplate_plan(_face(i), i >= 4, identity, state, context, palette_id, "accent" if _ready_unit(i) else "alert_caution", _ink("text"), selected == i, BaseButton.DRAW_NORMAL))
		D.draw_faceplate_bank(self, faces)
		for i in range(2 if variant < 3 else 0):
			var face := _face(i)
			var layout := D.faceplate_layout(face.size, false)
			var well: Rect2 = layout.status_face
			_text(Rect2(face.position+Vector2(well.position.x,well.end.y+1),Vector2(well.size.x,14)), "ANTI-ICE 0.3 / 0.3 kW", 9, "muted")
		_registers()
