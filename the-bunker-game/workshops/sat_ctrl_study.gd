extends VBoxContainer
## Detached SAT CTRL composition study. Never constructs a station or dispatches commands.
const P = preload("res://ui/palettes.gd")
var palette_id := "phosphor"
var sample: ControlStudy

func _ready() -> void:
	add_theme_constant_override("separation",4)
	var toolbar := HBoxContainer.new()
	add_child(toolbar)
	var fixture := OptionButton.new()
	for caption in ControlStudy.FIXTURES:
		fixture.add_item(caption)
	fixture.add_theme_font_size_override("font_size",12)
	toolbar.add_child(fixture)
	var symbol := OptionButton.new()
	for caption in ["A / BRACKET RETICLE","B / OPEN CHEVRONS","C / APERTURE RING","D / ORIGINAL REFERENCE"]:
		symbol.add_item(caption)
	symbol.add_theme_font_size_override("font_size",12)
	toolbar.add_child(symbol)
	var note := Label.new()
	note.text = "SAT CTRL / THREE-COLUMN CONSOLE     //     SYNTHETIC READINGS"
	note.add_theme_font_size_override("font_size",11)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(note)
	var holder := Control.new()
	holder.custom_minimum_size.y = 450
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.clip_contents = true
	add_child(holder)
	sample = ControlStudy.new()
	sample.palette_id = palette_id
	sample.size = ControlStudy.CANVAS
	holder.add_child(sample)
	holder.resized.connect(_fit.bind(holder))
	_fit(holder)
	fixture.item_selected.connect(sample.set_fixture)
	symbol.item_selected.connect(sample.set_symbol)
	var footer := Label.new()
	footer.text = "DEV ONLY / live sky-plot painter with authored fictional observations. SAT-01/02, target repeat-selection and NET preview can be inspected; other caps show local feedback only. No station actions. Scroll to inspect the full specimen."
	footer.add_theme_font_size_override("font_size",11)
	footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(footer)

func _fit(holder: Control) -> void:
	var factor := clampf(holder.size.x/ControlStudy.CANVAS.x,0.001,1.0)
	sample.scale = Vector2.ONE*factor
	sample.position = Vector2(maxf(0.0,(holder.size.x-ControlStudy.CANVAS.x*factor)*0.5),0)

func set_palette(id: String) -> void:
	palette_id = id
	if is_instance_valid(sample):
		sample.set_palette(id)

# The shared plot still owns contact geometry, input and the retained grid.
class StudySky extends "res://ui/satellite_page.gd".SkyPlot:
	var symbol := 0

	func _draw_actual_pointing(at: Vector2, ink: Color) -> void:
		match symbol:
			0:
				for x in [-1,1]:
					for y in [-1,1]:
						var corner := at+Vector2(x*9,y*9)
						draw_polyline(PackedVector2Array([corner-Vector2(x*5,0),corner,corner-Vector2(0,y*5)]),ink,1.5,true)
				draw_circle(at,1.4,ink)
			1:
				for side in [-1,1]:
					draw_polyline(PackedVector2Array([at+Vector2(side*11,-6),at+Vector2(side*5,0),at+Vector2(side*11,6)]),ink,1.6,true)
				draw_line(at+Vector2(0,-4),at+Vector2(0,4),ink,1.2,true)
			2:
				for i in range(4):
					var angle := float(i)*PI*0.5
					draw_arc(at,10.0,angle+0.20,angle+PI*0.5-0.20,10,ink,1.5,true)
					draw_line(at+Vector2.from_angle(angle)*12,at+Vector2.from_angle(angle)*15,ink,1.2,true)
				draw_circle(at,1.4,ink)
			_:
				super._draw_actual_pointing(at,ink)

	func _draw() -> void:
		super._draw()
		var ink := Colors.color(palette_id,"muted")
		var font := get_theme_default_font()
		var y := size.y-25
		draw_circle(Vector2(8,y-4),3.0,ink)
		draw_string(font,Vector2(16,y),"LEO / IN VIEW",HORIZONTAL_ALIGNMENT_LEFT,-1,9,ink)
		draw_polyline(PackedVector2Array([Vector2(8,y+5),Vector2(12,y+9),Vector2(8,y+13),Vector2(4,y+9),Vector2(8,y+5)]),ink,1.0,true)
		draw_string(font,Vector2(16,y+13),"HEO / HOLLOW: AOS",HORIZONTAL_ALIGNMENT_LEFT,-1,9,ink)
		_draw_actual_pointing(Vector2(size.x-104,y-4),ink)
		draw_string(font,Vector2(size.x-85,y),"POINTING",HORIZONTAL_ALIGNMENT_LEFT,-1,9,ink)
		draw_string(font,Vector2(size.x-106,y+13),"TERRAIN / 10 DEG FLOOR",HORIZONTAL_ALIGNMENT_LEFT,-1,8,ink)

class ControlStudy:
	extends Control
	const P = preload("res://ui/palettes.gd")
	const D = preload("res://ui/instrumentation/instrument_draw.gd")
	const T = preload("res://ui/instrumentation/instrument_typography.gd")
	const Cap = preload("res://ui/instrumentation/compact_instrument_button.gd")
	const Satellite = preload("res://ui/satellite_page.gd")
	const CANVAS := Vector2(960,450)
	const FIXTURES := ["IDLE / CONFIGURED","ACTIVE / TRACKING & LINKED","IMPAIRED / ICE INTERLOCK","SAT-LR / PAIRED","PREPOSITION / BEFORE AOS","RF LOCK / DISCONNECTED","SESSION REGISTERING","EQUIPMENT UNPOWERED","NET RESERVED ELSEWHERE"]
	const HEADER := Rect2(4,4,952,38)
	const PATH := Rect2(360,47,596,41)
	const PLOT := Rect2(4,47,350,359)
	const SKY_DISPLAY := Rect2(8,65,342,334)
	const CONTACT_DISPLAY := Rect2(367,114,196,157)
	const CONFIGURED_DISPLAY := Rect2(367,283,196,78)
	const PATH_NODES := [Rect2(368,49,180,27),Rect2(568,49,180,27),Rect2(768,49,180,27)]
	const CONTACTS := Rect2(360,94,210,312)
	const MODE := Rect2(576,94,380,76)
	const POINTING := Rect2(576,174,380,98)
	const RECEIVER := Rect2(576,276,380,74)
	const HEAT := Rect2(576,354,380,52)
	const CONSOLE := Rect2(576,94,380,312)
	const FOOTER := Rect2(360,412,596,34)
	var palette_id := "phosphor"
	var fixture := 0
	var terminal := 0
	var candidate := ""
	var target := "LEO-017"
	var rack := "NET-01"
	var pending_rack := ""
	var rack_preview := false
	var show_leo := true
	var generation := 0
	var feedback := "COMMAND CHANNEL READY / STUDY ONLY"
	var sky: StudySky
	var symbol := 0
	var caps: Array[Button] = []
	var contact_rows: Array[Button] = []
	var path_nodes: Array[Button] = []
	var contacts: Array[Dictionary] = []

	func _ready() -> void:
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		mouse_filter = Control.MOUSE_FILTER_STOP
		sky = StudySky.new()
		sky.symbol = symbol
		sky.position = SKY_DISPLAY.position+Vector2(4,3)
		sky.size = SKY_DISPLAY.size-Vector2(8,7)
		sky.palette_id = palette_id
		sky.add_theme_font_override("font",P.technical_font())
		add_child(sky)
		sky.show_terrain = true
		sky.target_requested.connect(_choose_contact)
		_refresh()

	func set_fixture(index: int) -> void:
		fixture = clampi(index,0,FIXTURES.size()-1)
		target = "HEO-001" if fixture == 3 else "LEO-017"
		rack = "NET-01"
		candidate = ""
		rack_preview = false
		feedback = "FIXTURE CHANGED / NO STATION COMMAND"
		_refresh()

	func set_symbol(index: int) -> void:
		symbol = clampi(index,0,3)
		sky.symbol = symbol
		sky.queue_redraw()

	func set_terminal(index: int) -> void:
		terminal = clampi(index,0,1)
		candidate = ""
		rack_preview = false
		feedback = "TERMINAL CONTEXT CHANGED / STUDY ONLY"
		_refresh()

	func set_palette(id: String) -> void:
		palette_id = id
		if is_instance_valid(sky):
			sky.palette_id = id
			sky._sync_grid()
			sky.queue_redraw()
		for b in caps:
			if b is Cap:
				b.palette_id = id
		for row in contact_rows:
			_style_contact_row(row)
		for node in path_nodes:
			_style_path_node(node)
		queue_redraw()

	func _ink(role: String) -> Color:
		return P.color(palette_id,role)

	func _text(rect: Rect2,value: String,fs: int = 11,role: String = "text") -> void:
		var font := P.technical_font()
		var baseline := rect.position.y+(rect.size.y-font.get_height(fs))*0.5+font.get_ascent(fs)
		draw_string(font,Vector2(rect.position.x,baseline),value,HORIZONTAL_ALIGNMENT_LEFT,rect.size.x,fs,_ink(role))

	func _frame(rect: Rect2,caption: String = "") -> void:
		draw_rect(rect,_ink("panel"))
		draw_rect(rect,_ink("border"),false)
		if not caption.is_empty():
			_text(Rect2(rect.position+Vector2(7,1),Vector2(rect.size.x-14,15)),caption,10,"muted")

	# Dark terminal faces in the dark palettes; retain the established
	# light-palette contrast hierarchy for Avionics White.
	func _display_face() -> Color:
		var base := _ink("background")
		return base.darkened(0.55) if base.get_luminance() < 0.5 else base.darkened(0.06)

	func _register_display(rect: Rect2) -> void:
		D.draw_display_housing(self,rect,palette_id)
		draw_rect(rect.grow(-3.0),_display_face())

	func _style_contact_row(row: Button) -> void:
		var configured: bool = row.get_meta("contact_id") == target
		var pending: bool = row.get_meta("contact_id") == candidate
		for state in ["normal","hover","pressed","disabled","focus"]:
			var style := StyleBoxFlat.new()
			style.bg_color = _ink("active_bg") if configured else _display_face()
			style.border_color = _ink("accent") if configured or pending else Color.TRANSPARENT
			if state in ["hover","pressed","focus"] and not row.disabled:
				style.bg_color = _ink("active_bg") if state == "pressed" else _ink("panel_alt")
				style.border_color = _ink("accent") if configured or pending else _ink("border_bright")
			style.set_border_width_all(1)
			style.content_margin_left = 6
			style.content_margin_right = 6
			style.content_margin_top = 0
			style.content_margin_bottom = 0
			row.add_theme_stylebox_override(state,style)
		var ink := _ink("text_bright" if configured or pending else "text")
		for role in ["font_color","font_hover_color","font_pressed_color","font_focus_color"]:
			row.add_theme_color_override(role,ink)
		row.add_theme_color_override("font_disabled_color",ink if configured or pending else _ink("muted"))
		for l in row.get_children():
			l.add_theme_color_override("font_color",_ink(l.get_meta("ink_role")))

	func _field(parent: Control, rect: Rect2, value: String, fs: int, role: String, align: int = HORIZONTAL_ALIGNMENT_LEFT) -> void:
		var l := Label.new()
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.text = value
		l.add_theme_font_override("font",P.technical_font())
		l.add_theme_font_size_override("font_size",fs)
		l.add_theme_color_override("font_color",_ink(role))
		l.horizontal_alignment = align
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.clip_text = true
		l.set_meta("ink_role",role)
		parent.add_child(l)
		l.position = rect.position
		l.size = rect.size

	func _style_path_node(node: Button) -> void:
		for state in ["normal","disabled","hover","pressed","focus"]:
			var style := P.style(palette_id,"panel_alt" if state in ["hover","pressed"] and not node.disabled else "panel","accent" if state in ["hover","pressed"] and not node.disabled else "border")
			style.content_margin_top = 0
			style.content_margin_bottom = 0
			node.add_theme_stylebox_override(state,style)
		for l in node.get_children():
			l.add_theme_color_override("font_color",_ink(l.get_meta("ink_role")))

	func _path_node(rect: Rect2, identity: String, state: String, callback: Callable, enabled: bool) -> void:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.clip_text = true
		b.disabled = not enabled
		b.set_meta("authored_rect",rect)
		add_child(b)
		_field(b,Rect2(3,0,rect.size.x-6,14),identity,12,"text_bright",HORIZONTAL_ALIGNMENT_CENTER)
		_field(b,Rect2(3,14,rect.size.x-6,12),state,9,"muted",HORIZONTAL_ALIGNMENT_CENTER)
		_style_path_node(b)
		b.position = rect.position
		b.size = rect.size
		caps.append(b)
		path_nodes.append(b)
		b.pressed.connect(callback)

	func _contact_row(rect: Rect2,id: String,caption: String) -> void:
		var row := Button.new()
		row.set_meta("caption",caption)
		row.set_meta("contact_id",id)
		row.set_meta("authored_rect",rect)
		row.focus_mode = Control.FOCUS_NONE
		row.clip_text = true
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.add_theme_font_override("font",P.technical_font())
		row.add_theme_font_size_override("font_size",11)
		row.disabled = not _can_select()
		add_child(row)
		var point := _contact(id)
		_field(row,Rect2(5,0,80,rect.size.y),id,11,"text_bright" if id == target or id == candidate else "text")
		_field(row,Rect2(88,0,33,rect.size.y),"VIS" if point.visible else "AOS",10,"accent" if point.visible else "muted")
		_field(row,Rect2(122,0,59,rect.size.y),_time_text(point.seconds_remaining if point.visible else point.seconds_to_start),10,"text",HORIZONTAL_ALIGNMENT_RIGHT)
		_style_contact_row(row)
		row.position = rect.position
		row.size = rect.size
		caps.append(row)
		contact_rows.append(row)
		row.pressed.connect(_choose_contact.bind(id))

	func _window(rect: Rect2, value: String, unit: String, role: String = "text_bright", fs: int = 17) -> void:
		var fields := [[value,"number" if value != "--" else "text",role]]
		if value == "--":
			draw_rect(rect,_ink("background"))
			draw_rect(rect,_ink("border"),false)
			D.draw_centered_label(self,rect,"-- "+unit,_ink("muted"),12)
			return
		if not unit.is_empty():
			fields.append([unit,"text","muted"])
		var display := T.layout_recessed_display([fields],fs,rect.size,rect.size.x)
		if not display.is_empty():
			var face: Rect2 = display.window
			face.position += rect.position
			draw_rect(face,_ink("background"))
			draw_rect(face,_ink("border"),false)
			T.draw_recessed_display(self,display,palette_id,rect.position,true,false)

	func _cap(rect: Rect2, caption: String, callback: Callable, enabled: bool = true, lamp: bool = false, on: bool = false) -> void:
		var b := Cap.new()
		b.palette_id = palette_id
		b.text = caption
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size",11)
		b.clip_text = true
		b.disabled = not enabled
		b.lamp = lamp
		b.indicator_on = on
		add_child(b)
		# Apply authored geometry after the compact cap installs its empty
		# native styleboxes in _ready; the default theme has a taller minimum.
		b.position = rect.position
		b.size = rect.size
		b.set_meta("authored_rect",rect)
		caps.append(b)
		b.pressed.connect(callback)

	func _notice(caption: String) -> void:
		feedback = caption+" / WORKSHOP ONLY"
		queue_redraw()

	func _id() -> String:
		return "SAT-01" if terminal == 0 else "SAT-02"

	func _lr() -> bool:
		return fixture == 3

	func _linked() -> bool:
		return fixture in [1,3]

	func _tx() -> bool:
		return _lr() and terminal == 0

	func _powered() -> bool:
		return fixture != 7

	func _tracking() -> bool:
		return fixture in [1,2,3,4,5,6,8]

	func _active() -> bool:
		return _linked() or fixture == 6

	func _locked() -> bool:
		return fixture in [1,3,5,6,8] and not _tx()

	func _motion() -> String:
		if not _powered(): return "NO CONTROL"
		if fixture == 2: return "ICE LOCK"
		if fixture == 4: return "PREPOSITION"
		return "TRACK" if _tracking() else "HOLD"

	func _session_state() -> String:
		return "LINKED" if _linked() else ("REGISTERING" if fixture == 6 else "DISCONNECTED")

	func _inhibitor() -> String:
		if not _powered(): return "NO ELECTRONICS POWER"
		if rack.is_empty(): return "ASSIGN PROCESSOR"
		if fixture == 8: return "NET RESERVED ELSEWHERE"
		if fixture == 2: return "ICE INTERLOCK / NO LOCK"
		if fixture == 4: return "AWAIT CONTACT / AOS"
		if not _locked(): return "RF LOCK REQUIRED"
		return "READY TO CONNECT"

	func _can_select() -> bool:
		return not _active() and not _tracking() and not rack_preview and _powered()

	func _choose_contact(id: String) -> void:
		if not _can_select():
			return
		if id.is_empty():
			_notice("OVERLAPPING CONTACTS / CHOOSE REGISTER ROW")
			return
		if (_lr() and not id.begins_with("HEO")) or (not _lr() and not id.begins_with("LEO")):
			return
		if candidate == id:
			target = id
			candidate = ""
			feedback = "SYNTHETIC TARGET SELECTED / NO STATION COMMAND"
		else:
			candidate = id
			feedback = "RESELECT "+id+" TO CONFIRM / STUDY ONLY"
		_refresh()

	func _cancel() -> void:
		candidate = ""
		rack_preview = false
		feedback = "PREVIEW CANCELLED / STUDY ONLY"
		_refresh()

	func _open_rack() -> void:
		if _active() or not candidate.is_empty():
			return
		rack_preview = true
		pending_rack = rack
		_refresh()

	func _choose_rack(id: String) -> void:
		pending_rack = id
		_refresh()

	func _apply_rack() -> void:
		rack = pending_rack
		_cancel()
		_notice("SYNTHETIC ASSIGNMENT")

	func _toggle_leo() -> void:
		show_leo = not show_leo
		_refresh()

	func _refresh() -> void:
		generation += 1
		# Fixed illustrative predictions, not a second orbital model.
		contacts = [
			{"id":"LEO-017","orbital_id":"LEO-017","azimuth_deg":48.2,"elevation_deg":32.6,"visible":true,"seconds_remaining":272,"seconds_to_start":0,"long_range":false},
			{"id":"LEO-004","orbital_id":"LEO-004","azimuth_deg":135.0,"elevation_deg":38.0,"visible":true,"seconds_remaining":198,"seconds_to_start":0,"long_range":false},
			{"id":"LEO-012","orbital_id":"LEO-012","azimuth_deg":248.0,"elevation_deg":12.0,"visible":false,"seconds_remaining":0,"seconds_to_start":151,"long_range":false},
			{"id":"LEO-022","orbital_id":"LEO-022","azimuth_deg":306.0,"elevation_deg":18.0,"visible":false,"seconds_remaining":0,"seconds_to_start":285,"long_range":false},
			{"id":"LEO-031","orbital_id":"LEO-031","azimuth_deg":188.0,"elevation_deg":15.0,"visible":false,"seconds_remaining":0,"seconds_to_start":392,"long_range":false},
			{"id":"HEO-001","orbital_id":"HEO-001","azimuth_deg":32.0,"elevation_deg":61.0,"visible":true,"seconds_remaining":18600,"seconds_to_start":0,"long_range":true},
			{"id":"HEO-002","orbital_id":"HEO-002","azimuth_deg":280.0,"elevation_deg":50.0,"visible":true,"seconds_remaining":14200,"seconds_to_start":0,"long_range":true}]
		if fixture == 4:
			contacts[0].visible = false
			contacts[0].seconds_remaining = 0
			contacts[0].seconds_to_start = 272
		sky.register_ids.assign(["HEO-001","HEO-002"] if _lr() else ["LEO-017","LEO-004","LEO-012","LEO-022","LEO-031"])
		sky.leo_ids.assign(["LEO-017","LEO-004","LEO-012","LEO-022","LEO-031"])
		sky.long_range = _lr()
		sky.show_leo = show_leo
		var point := _contact(target)
		var trace := _contact(candidate if not candidate.is_empty() else target)
		var az: Variant = point.azimuth_deg if _motion() == "TRACK" else 32.4
		var el: Variant = point.elevation_deg if _motion() == "TRACK" else 18.0
		if not _powered():
			az = null
			el = null
		sky.trajectory.assign(_trace(trace))
		sky.heo_trajectories = {"HEO-001":_trace(_contact("HEO-001")), "HEO-002":_trace(_contact("HEO-002"))}
		sky.refresh({"target":target,"track_requested":_tracking(),"data":{"active":_active()},"azimuth_deg":az,"elevation_deg":el},contacts)
		sky.set_selection(_can_select(),candidate,generation)
		_rebuild_caps()
		queue_redraw()

	func _trace(point: Dictionary) -> Array[Dictionary]:
		var points: Array[Dictionary] = []
		for step in range(13):
			var offset := float(step-6)
			points.append({"azimuth_deg":fposmod(float(point.azimuth_deg)+offset*3.0,360.0),"elevation_deg":clampf(float(point.elevation_deg)+offset*2.0,10.0,89.0)})
		return points

	func _contact(id: String) -> Dictionary:
		for item in contacts:
			if item.id == id:
				return item
		return contacts[0]

	func _time_text(seconds: int) -> String:
		return "%02d:%02d" % [seconds/60,seconds%60] if seconds < 3600 else "%02d:%02d:%02d" % [seconds/3600,(seconds/60)%60,seconds%60]

	func _prediction(item: Dictionary) -> String:
		return ("LOS "+_time_text(item.seconds_remaining)) if item.visible else ("AOS "+_time_text(item.seconds_to_start))

	func _rebuild_caps() -> void:
		for b in caps:
			remove_child(b)
			b.queue_free()
		caps.clear()
		contact_rows.clear()
		path_nodes.clear()
		_cap(Rect2(535,9,98,28),"SAT-01",set_terminal.bind(0),terminal != 0,true,terminal == 0)
		_cap(Rect2(639,9,98,28),"SAT-02",set_terminal.bind(1),terminal != 1,true,terminal == 1)
		_cap(Rect2(743,9,98,28),"CATALOGUE",_notice.bind("CATALOGUE"),not rack_preview and candidate.is_empty())
		_cap(Rect2(847,9,98,28),"SAT DATA",_notice.bind("SAT DATA"),not rack_preview and candidate.is_empty())
		var rack_name := rack if not rack.is_empty() else "UNASSIGNED"
		var rack_state := "RESERVED" if _active() else ("RESERVED ELSEWHERE" if fixture == 8 else ("AVAILABLE" if not rack.is_empty() else "NO ROUTE"))
		_path_node(PATH_NODES[0],rack_name,rack_state,_open_rack,not _active() and candidate.is_empty() and not rack_preview)
		_path_node(PATH_NODES[1],_id()+(" / TX" if _tx() else " / RX" if _lr() else ""),_session_state(),_notice.bind("SAT DATA"),not rack_preview and candidate.is_empty())
		_path_node(PATH_NODES[2],target,_prediction(_contact(target)),_choose_contact.bind(target),_can_select())
		var rows := contacts.slice(5) if _lr() else contacts.slice(0,5)
		for i in range(rows.size()):
			var item: Dictionary = rows[i]
			var id: String = item.id
			var caption := id+" / "+_prediction(item)
			_contact_row(Rect2(372,132+float(i)*26,186,24),id,caption)
		if not candidate.is_empty():
			_cap(Rect2(367,369,196,27),"CANCEL TARGET",_cancel)
		elif _lr():
			_cap(Rect2(367,369,196,27),"LEO MARKERS "+("ON" if show_leo else "OFF"),_toggle_leo,true,true,show_leo)
		else:
			_cap(Rect2(367,369,196,27),"OPEN CATALOGUE",_notice.bind("CATALOGUE"),not rack_preview)
		if rack_preview:
			for i in range(3):
				var choice: String = ["NET-01","NET-02",""][i]
				_cap(Rect2(584,145+float(i)*34,364,29),(choice if not choice.is_empty() else "UNASSIGN")+(" / CURRENT" if choice == rack else ""),_choose_rack.bind(choice),true,true,choice == pending_rack)
			_cap(Rect2(584,369,176,27),"APPLY",_apply_rack,pending_rack != rack)
			_cap(Rect2(768,369,180,27),"CANCEL",_cancel)
			return
		var free := candidate.is_empty() and not _active() and not _tracking() and _powered()
		_cap(Rect2(584,113,176,22),"STANDARD",_notice.bind("STANDARD"),free and _lr(),true,not _lr())
		_cap(Rect2(768,113,176,22),"LONG RANGE",_notice.bind("LONG RANGE"),free and not _lr(),true,_lr())
		if _lr():
			_cap(Rect2(817,143,127,23),"SWAP TX / RX",_notice.bind("SWAP TX / RX"),false)
		_cap(Rect2(584,248,176,20),"HOLD" if _tracking() else "TRACK",_notice.bind("TRACK CONTROL"),candidate.is_empty() and _powered())
		_cap(Rect2(768,248,176,20),"DROP" if _active() else "CONNECT",_notice.bind("SESSION CONTROL"),candidate.is_empty() and (_active() or (_locked() and fixture != 8 and not rack.is_empty())))
		for i in range(3):
			var mode: String = ["OFF","ANTI-ICE","DE-ICE"][i]
			var current := "DE-ICE" if fixture == 2 else "ANTI-ICE"
			_cap(Rect2(584+float(i)*75,373,70,27),mode,_notice.bind(mode),candidate.is_empty() and mode != current,true,mode == current)

	func _condition(rect: Rect2,caption: String,on: bool,fault: bool = false) -> void:
		var plan := D.compact_annunciator_plan(rect,caption,palette_id,("alert_caution" if fault else "accent") if on else "",10,false,false)
		if not fault:
			plan.layout.label = (plan.layout.lens as Rect2).grow(-1)
			plan.inks.on = false
		D.draw_compact_annunciator_bank(self,[plan],true)

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO,CANVAS),_ink("background"))
		_frame(HEADER)
		_text(Rect2(12,5,515,20),_id()+" / ANTENNA CONTROL",16,"text_bright")
		_text(Rect2(12,24,515,15),"LONG RANGE / "+("TX" if _tx() else "RX") if _lr() else "STANDARD OPERATION",10,"muted")
		_frame(PATH)
		var route_ink := _ink("accent" if _linked() else "muted")
		for segment in [Vector2(PATH_NODES[0].end.x,PATH_NODES[1].position.x),Vector2(PATH_NODES[1].end.x,PATH_NODES[2].position.x)]:
			if segment.x == PATH_NODES[0].end.x and rack.is_empty():
				continue
			if _active():
				draw_line(Vector2(segment.x,62),Vector2(segment.y,62),route_ink,1.5)
			else:
				draw_dashed_line(Vector2(segment.x,62),Vector2(segment.y,62),route_ink,1.0,5.0)
		D.draw_centered_label(self,Rect2(368,76,580,11),"SESSION VERIFIED / CAPACITY "+("TX 128 / RX 256 B/s" if _lr() else "24.0 KiB/s") if _linked() else ("REGISTRATION IN PROGRESS" if fixture == 6 else _inhibitor()),_ink("muted"),9)
		_frame(PLOT,"SKY POSITION / PREDICTED CONTACTS")
		D.draw_display_housing(self,SKY_DISPLAY,palette_id)
		_frame(CONTACTS,"CONTACT REGISTER")
		_register_display(CONTACT_DISPLAY)
		_register_display(CONFIGURED_DISPLAY)
		_text(Rect2(377,117,80,13),"CONTACT",9,"muted")
		_text(Rect2(460,117,33,13),"STATE",9,"muted")
		_text(Rect2(494,117,64,13),"AOS/LOS",9,"muted")
		if _lr():
			_text(Rect2(375,190,186,15),"HEO SELECTION ONLY",10,"muted")
			_text(Rect2(375,207,186,15),"LEO MARKERS / PREDICTION",10,"muted")
		var inspected := _contact(candidate if not candidate.is_empty() else target)
		_text(Rect2(375,286,180,14),"PENDING CONTACT" if not candidate.is_empty() else "CONFIGURED CONTACT",10,"muted")
		_text(Rect2(375,301,180,22),inspected.id,16,"text_bright")
		_text(Rect2(375,324,180,17),("IN VIEW / " if inspected.visible else "NEXT / ")+_prediction(inspected),12)
		_text(Rect2(375,343,180,15),"RESELECT TO CONFIRM" if not candidate.is_empty() else ("DROP SESSION FIRST" if _active() else ("HOLD TRACKING FIRST" if _tracking() else ("NO ELECTRONICS POWER" if not _powered() else "SELECT TWICE"))),10,"muted")
		if rack_preview:
			_frame(CONSOLE,"PROCESSOR SELECT / PREVIEW")
			_text(Rect2(584,117,364,20),"CURRENT: "+(rack if not rack.is_empty() else "UNASSIGNED"),12)
			_text(Rect2(584,252,364,20),"PENDING: "+(pending_rack if not pending_rack.is_empty() else "UNASSIGNED"),12,"text_bright")
			_text(Rect2(584,277,364,20),"ASSIGNMENT DOES NOT RESERVE A PROCESSOR",10,"muted")
		else:
			_draw_console()
		var states := [["RDY",_powered()],["TRK",_motion() == "TRACK"],["TX" if _tx() else "RF",_tx() or _locked()],["PAIR" if _lr() else "LINK",_linked()],["ICE LK",fixture == 2]]
		for i in range(states.size()):
			_condition(Rect2(4+float(i)*70,412,66,34),states[i][0],states[i][1],i == 4)
		_frame(FOOTER)
		_text(FOOTER.grow(-8),feedback,11,"muted")

	func _draw_console() -> void:
		_frame(MODE,"ANTENNA OPERATING MODE")
		if _lr():
			for i in range(3):
				var rect := Rect2(584+float(i)*76,140,71,26)
				_register_display(rect)
				D.draw_centered_label(self,Rect2(rect.position,Vector2(71,12)),["SAT-01","PAIR TARGET","SAT-02"][i],_ink("muted"),8)
				D.draw_centered_label(self,Rect2(rect.position+Vector2(0,12),Vector2(71,13)),["TX",target,"RX"][i],_ink("text_bright"),10)
			draw_line(Vector2(655,153),Vector2(660,153),_ink("accent"))
			draw_line(Vector2(731,153),Vector2(736,153),_ink("accent"))
		else:
			_text(Rect2(584,140,360,24),"INDEPENDENT TERMINAL",11,"muted")
		_frame(POINTING,"POINTING / TRACK CONTROL")
		var point := _contact(target)
		var az := ("%.1f" % float(point.azimuth_deg) if _motion() == "TRACK" else "32.4") if _powered() else "--"
		var el := ("%.1f" % float(point.elevation_deg) if _motion() == "TRACK" else "18.0") if _powered() else "--"
		_text(Rect2(584,190,176,13),"ACTUAL AZIMUTH",10,"muted")
		_text(Rect2(768,190,176,13),"ACTUAL ELEVATION",10,"muted")
		_window(Rect2(584,203,176,19),az,"deg","text_bright",16)
		_window(Rect2(768,203,176,19),el,"deg","text_bright",16)
		var prefix := "PRED" if point.visible else "NEXT AOS"
		_text(Rect2(584,222,176,12),"%s %.1f deg" % [prefix,point.azimuth_deg],10,"muted")
		_text(Rect2(768,222,176,12),"%s %.1f deg" % [prefix,point.elevation_deg],10,"muted")
		_text(Rect2(584,235,176,12),"CONTROL: "+("AUTO TRACK" if _tracking() else "HOLD"),10,"muted")
		_text(Rect2(768,235,176,12),"MOTION: "+_motion(),10,"warning" if fixture == 2 else "text_bright")
		_frame(RECEIVER,"RECEIVER OBSERVATION")
		var readings := ["-82.1","-113.4","31.3"] if _locked() else ["--","--" if _tx() or not _powered() else "-113.4","--"]
		for i in range(3):
			var x := 584.0+float(i)*122.0
			_text(Rect2(x,291,116,12),["SIGNAL","NOISE","SNR"][i],10,"muted")
			_window(Rect2(x,303,116,19),readings[i],"dB" if i == 2 else "dBm","text_bright",14)
		if _tx() or not _powered():
			_text(Rect2(584,323,360,12),"TX ROLE / NO RX MEASUREMENT" if _tx() else "NO CURRENT RF OBSERVATION",10,"muted")
		else:
			_text(Rect2(584,323,116,12),"RF LOCK %d/3 s" % (3 if _locked() else 0),9,"muted")
			D.draw_progress(self,Rect2(705,326,56,6),1.0 if _locked() else 0.0,palette_id,3)
		if fixture == 6:
			_text(Rect2(768,323,176,12),"REGISTER 2/3 s",9,"text_bright")
			D.draw_progress(self,Rect2(877,326,67,6),2.0/3.0,palette_id,3)
			_text(Rect2(584,336,360,12),"REGISTRATION / TIMEOUT 4/8 s",9,"muted")
		else:
			_text(Rect2(584,336,360,12),"SESSION VERIFIED" if _linked() else _inhibitor(),9,"muted")
		_frame(HEAT,"HEATING / ICE CONTROL")
		_text(Rect2(733,355,211,15),"DEL / REQ  "+("1.8 / 2.0 kW" if fixture == 2 else "1.0 / 1.0 kW"),10,"warning" if fixture == 2 else "muted")
		_text(Rect2(817,370,126,12),"ICE "+("--" if not _powered() else "62.5%" if fixture == 2 else "12.5%"),9,"warning" if fixture == 2 else "muted")
		if _powered():
			D.draw_progress(self,Rect2(817,382,126,6),0.625 if fixture == 2 else 0.125,palette_id,16)
		_text(Rect2(817,389,126,12),"RF LOSS / ICE LOCK" if fixture == 2 else ("ICE CLEAR" if _powered() else "NO TELEMETRY"),9,"warning" if fixture == 2 else "muted")

	func geometry_issues() -> Array[String]:
		var issues: Array[String] = []
		var bounds := Rect2(Vector2.ZERO,CANVAS)
		var sections: Array[Rect2] = [HEADER,PATH,PLOT,CONTACTS,MODE,POINTING,RECEIVER,HEAT,FOOTER]
		for i in range(sections.size()):
			if not bounds.encloses(sections[i]):
				issues.append("section outside canvas")
			for j in range(i):
				if sections[i].intersects(sections[j]):
					issues.append("section overlap")
		if not PLOT.encloses(SKY_DISPLAY) or not SKY_DISPLAY.grow(-2.0).encloses(Rect2(sky.position,sky.size)):
			issues.append("sky outside display")
		if not CONTACTS.encloses(CONTACT_DISPLAY) or not CONTACTS.encloses(CONFIGURED_DISPLAY) or CONTACT_DISPLAY.intersects(CONFIGURED_DISPLAY):
			issues.append("contact display geometry")
		for node in PATH_NODES:
			if not PATH.encloses(node):
				issues.append("path node outside compact header")
		for row in contact_rows:
			if row is Cap or not CONTACT_DISPLAY.grow(-3.0).encloses(Rect2(row.position,row.size)):
				issues.append("contact row not flat or outside display")
		for i in range(caps.size()):
			var rect := Rect2(caps[i].position,caps[i].size)
			if rect != caps[i].get_meta("authored_rect",Rect2()):
				issues.append("cap differs from authored geometry: "+caps[i].text)
			if not bounds.encloses(rect):
				issues.append("cap outside canvas: "+caps[i].text)
			for j in range(i):
				if rect.intersects(Rect2(caps[j].position,caps[j].size)):
					issues.append("cap overlap: "+caps[i].text+" / "+caps[j].text)
		return issues
