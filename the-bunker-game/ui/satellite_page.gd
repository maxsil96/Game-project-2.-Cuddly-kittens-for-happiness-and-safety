extends VBoxContainer
## Predicted sky contacts and measured antenna/receiver state.
const Palettes = preload("res://ui/palettes.gd")
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
const Typography = preload("res://ui/instrumentation/instrument_typography.gd")
const Cap = preload("res://ui/instrumentation/sat_compact_cap.gd")
const BakeProfile = preload("res://ui/instrumentation/sat_compact_profile.gd")
const RecessPaint = preload("res://ui/instrumentation/recessed_screen.gd")
const DetailReplay = preload("res://ui/instrumentation/sat_detail_replay.gd")
const SatBakeController = preload("res://ui/instrumentation/sat_bake_controller.gd")
const PresentationResources = preload("res://ui/presentation_resources.gd")
signal navigation_requested(instrument: String, terminal: String)
signal command_requested(command: Dictionary)
signal slots_changed

class SkyPlot extends Control:
	signal target_requested(id: String)
	const Colors = preload("res://ui/palettes.gd")
	const Geometry = preload("res://simulation/communications/orbital_geometry.gd")
	var register_ids: Array[String] = []
	var trajectory: Array[Dictionary] = []
	var heo_trajectories: Dictionary = {}
	var show_terrain := false:
		set(value):
			if show_terrain != value:
				show_terrain = value
				_sync_grid()
	var _grid_layer: Node2D
	var _grid_key: Array = []
	var palette_id := "amber"
	var unit: Dictionary = {}
	var predictions: Array[Dictionary] = []
	var pending := ""
	var selectable := false
	var long_range := false
	var show_leo := true
	var leo_ids: Array[String] = []
	var _held := ""
	var _generation := 0
	var instrument_face := false

	func _ready() -> void:
		_grid_layer = Node2D.new()
		_grid_layer.name = "SkyReferenceGrid"
		_grid_layer.show_behind_parent = true
		add_child(_grid_layer)
		_grid_layer.draw.connect(_draw_grid)
		resized.connect(_sync_grid)
		theme_changed.connect(_sync_grid)
		_sync_grid()

	func _sync_grid() -> void:
		if not is_instance_valid(_grid_layer):
			return
		var key: Array = [size, palette_id, show_terrain, get_theme_default_font()]
		if key != _grid_key:
			_grid_key = key
			_grid_layer.queue_redraw()

	func set_selection(enabled: bool, candidate: String, generation: int) -> void:
		if not enabled or generation != _generation or candidate != pending:
			_held = ""
		_generation = generation
		selectable = enabled
		pending = candidate
		queue_redraw()

	func refresh(terminal: Dictionary, passes: Array[Dictionary]) -> void:
		if terminal.get("target","") != unit.get("target","") or terminal.get("track_requested",false) != unit.get("track_requested",false) or terminal.get("data",{}).get("active",false) != unit.get("data",{}).get("active",false):
			_held = ""
		unit = terminal
		predictions = passes
		queue_redraw()

	func _show_contact(contact: Dictionary) -> bool:
		if long_range and not contact.get("long_range", false):
			return show_leo and contact.id in leo_ids
		return contact.get("long_range", false) or contact.id in register_ids or contact.id == unit.get("target", "") or contact.id == pending

	func _radius() -> float:
		return maxf(1.0, minf(size.x, size.y) * 0.5 - 20.0)

	func _marker_caption(contact: Dictionary) -> String:
		var id: String = contact.id
		return id.get_slice("-", 1) if contact.has("orbital_id") else id

	func _point(azimuth: float, elevation: float, center: Vector2, radius: float) -> Vector2:
		var a := deg_to_rad(azimuth)
		return center + Vector2(sin(a), -cos(a)) * radius * (90.0 - elevation) / 90.0

	# Resolve only unambiguous hits on predicted markers, never the measured
	# dish crosshair. Overlap opens the contact register for explicit disambiguation.
	func _hit(point: Vector2) -> String:
		var radius := _radius()
		var hits: Array[String] = []
		for contact in predictions:
			if bool(contact.get("long_range", false)) != long_range or not _show_contact(contact):
				continue
			var p := _point(contact.azimuth_deg,contact.elevation_deg,size*0.5,radius)
			if p.distance_to(point) <= 13.0:
				hits.append(str(contact.id))
		return hits[0] if hits.size() == 1 else ("AMBIGUOUS" if hits.size() > 1 else "")

	func _gui_input(event: InputEvent) -> void:
		if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT:
			return
		if event.pressed:
			_held = _hit(event.position) if selectable else ""
		else:
			var released := _hit(event.position) if selectable else ""
			var chosen := _held
			_held = ""
			if not chosen.is_empty() and chosen == released:
				target_requested.emit("" if chosen == "AMBIGUOUS" else chosen)
		accept_event()

	func _draw_grid() -> void:
		var radius := _radius()
		var center := size * 0.5
		var border := Colors.color(palette_id, "border")
		var muted := Colors.color(palette_id, "muted")
		var font := get_theme_default_font()
		# Separate directional terrain from the circular antenna floor.
		if show_terrain:
			var terrain_color := Color("#69b9ec") if palette_id == "amber" else Colors.color(palette_id, "alert_advisory")
			var horizon := PackedVector2Array()
			for az in range(0, 361, 3):
				var angle := float(az)
				var elevation := maxf(float(Geometry.MERIDIAN.floor_deg), Geometry.terrain_horizon(angle))
				var inner := _point(angle, elevation, center, radius)
				horizon.append(inner)
				if elevation > float(Geometry.MERIDIAN.floor_deg) + 0.1 and az % 6 == 0:
					_grid_layer.draw_line(_point(angle - 3.0, float(Geometry.MERIDIAN.floor_deg), center, radius), inner, Color(terrain_color, 0.65), 1.0, true)
			_grid_layer.draw_polyline(horizon, terrain_color, 1.0, true)
			var floor_radius := radius * (90.0 - float(Geometry.MERIDIAN.floor_deg)) / 90.0
			for i in range(48):
				_grid_layer.draw_arc(center, floor_radius, TAU * float(i) / 48.0, TAU * (float(i) + 0.55) / 48.0, 3, muted, 1.0, true)
		for elevation in [0.0, 30.0, 60.0]:
			var ring: float = radius * (90.0 - float(elevation)) / 90.0
			_grid_layer.draw_arc(center,ring,0,TAU,64,border,1.0,true)
			_grid_layer.draw_string(font,center+Vector2(4,-ring+11),"%d°" % int(elevation),HORIZONTAL_ALIGNMENT_LEFT,-1,9,muted)
		_grid_layer.draw_line(center - Vector2(radius, 0), center + Vector2(radius, 0), border)
		_grid_layer.draw_line(center - Vector2(0, radius), center + Vector2(0, radius), border)
		_grid_layer.draw_string(font, center + Vector2(-5, -radius - 7), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, muted)
		_grid_layer.draw_string(font, center + Vector2(radius + 7, 5), "E", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, muted)
		_grid_layer.draw_string(font, center + Vector2(-5, radius + 17), "S", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, muted)
		_grid_layer.draw_string(font, center + Vector2(-radius - 17, 5), "W", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, muted)

	func _draw() -> void:
		var radius := _radius()
		var center := size * 0.5
		var muted := Colors.color(palette_id, "muted")
		var accent := Colors.color(palette_id, "accent")
		var bright := Colors.color(palette_id, "text_bright")
		var font := get_theme_default_font()
		# Thin dotted HEO pass traces remain secondary to the selected LEO track.
		for points in heo_trajectories.values():
			for i in range(1, points.size(), 3):
				var a: Dictionary = points[i - 1]
				var b: Dictionary = points[i]
				draw_line(_point(a.azimuth_deg, a.elevation_deg, center, radius),
					_point(b.azimuth_deg, b.elevation_deg, center, radius), muted, 1.0, true)
		for i in range(1, trajectory.size()):
			if i % 2 == 1:
				var a: Dictionary = trajectory[i - 1]
				var b: Dictionary = trajectory[i]
				draw_line(_point(a.azimuth_deg, a.elevation_deg, center, radius),
					_point(b.azimuth_deg, b.elevation_deg, center, radius), accent, 1.1, true)
		for contact in predictions:
			if not _show_contact(contact):
				continue
			var p := _point(contact.azimuth_deg, contact.elevation_deg, center, radius)
			var color := accent if contact.id == unit.get("target", "") else muted
			if contact.get("long_range", false):
				# Larger diamond: HEO class is readable without relying on palette.
				var diamond := PackedVector2Array([p + Vector2(0, -8), p + Vector2(8, 0), p + Vector2(0, 8), p + Vector2(-8, 0)])
				color = bright if contact.visible else muted
				if contact.visible:
					draw_colored_polygon(diamond, color)
				diamond.append(diamond[0])
				draw_polyline(diamond, color, 1.5, true)
			elif contact.visible:
				draw_circle(p, 4.0, color)
			else:
				draw_arc(p, 5.0, 0, TAU, 12, color, 1.0, true)
			if contact.id == unit.get("target",""):
				draw_arc(p,12 if contact.get("long_range", false) else 9,0,TAU,24,accent,1.2,true)
			if contact.id == pending:
				draw_rect(Rect2(p-Vector2(12,12),Vector2(24,24)),bright,false,1.0)
			var caption := _marker_caption(contact)
			var label_width := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
			var gap := 10.0 if contact.get("long_range", false) else 7.0
			var label_pos := p + Vector2(gap, -5)
			if p.x > center.x:
				label_pos.x = p.x - gap - label_width
			draw_string(font, label_pos, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, color)
		if unit.get("azimuth_deg") != null and unit.get("elevation_deg") != null:
			var actual := _point(unit.azimuth_deg, unit.elevation_deg, center, radius)
			_draw_actual_pointing(actual,bright)
		if instrument_face:
			_draw_legend(muted,font)

	# Workshop variations override the glyph, not the projection or hit tests.
	func _draw_actual_pointing(actual: Vector2, bright: Color) -> void:
		if instrument_face:
			for x in [-1,1]:
				for y in [-1,1]:
					var corner: Vector2 = actual+Vector2(x*9,y*9)
					draw_polyline(PackedVector2Array([corner-Vector2(x*5,0),corner,corner-Vector2(0,y*5)]),bright,1.5,true)
			draw_circle(actual,1.4,bright)
			return
		draw_rect(Rect2(actual - Vector2(6, 6), Vector2(12, 12)), bright, false, 2.0)
		draw_line(actual - Vector2(10, 0), actual + Vector2(10, 0), bright)
		draw_line(actual - Vector2(0, 10), actual + Vector2(0, 10), bright)

	func _draw_legend(ink: Color,font: Font) -> void:
		var y := size.y-29.0
		draw_circle(Vector2(8,y-4),3.0,ink)
		draw_string(font,Vector2(15,y),"LEO",HORIZONTAL_ALIGNMENT_LEFT,-1,10,ink)
		draw_polyline(PackedVector2Array([Vector2(47,y-8),Vector2(51,y-4),Vector2(47,y),Vector2(43,y-4),Vector2(47,y-8)]),ink,1.0,true)
		draw_string(font,Vector2(55,y),"HEO",HORIZONTAL_ALIGNMENT_LEFT,-1,10,ink)
		draw_string(font,Vector2(5,y+12),"FILLED / VIS",HORIZONTAL_ALIGNMENT_LEFT,-1,9,ink)
		draw_string(font,Vector2(5,y+24),"OPEN / AOS",HORIZONTAL_ALIGNMENT_LEFT,-1,9,ink)
		# Use a small printed reticle in the corner, not a full plot marker.
		var at := Vector2(size.x-79,y+3)
		for x in [-1,1]:
			for v in [-1,1]:
				var corner: Vector2 = at+Vector2(x*5,v*5)
				draw_polyline(PackedVector2Array([corner-Vector2(x*3,0),corner,corner-Vector2(0,v*3)]),ink,1.0,true)
		draw_circle(at,1.0,ink)
		draw_string(font,Vector2(size.x-69,y+7),"POINTING",HORIZONTAL_ALIGNMENT_LEFT,-1,10,ink)
		if show_terrain:
			draw_string(font,Vector2(size.x-86,y+23),"TERR / 10°",HORIZONTAL_ALIGNMENT_LEFT,-1,10,ink)


const CANVAS := Vector2(960,450)
const PATH := Rect2(360,47,596,35)
const PATH_NODE_SIZE := Vector2(180,27)
const PATH_NODE_Y := 51.0
const PLOT := Rect2(4,47,350,359)
const SKY_DISPLAY := Rect2(8,65,342,334)
const CONTACTS := Rect2(360,86,210,320)
const CONTACT_DISPLAY := Rect2(367,106,196,165)
const CONFIGURED_DISPLAY := Rect2(367,283,196,78)
const CONSOLE := Rect2(576,86,380,320)
const MODE_FRAME := Rect2(576,86,380,79)
const POINTING_FRAME := Rect2(576,169,380,101)
const RECEIVER_FRAME := Rect2(576,274,380,76)
const FEEDBACK_FRAME := Rect2(360,412,596,34)
const FEEDBACK_COMMAND := Rect2(368,414,288,30)
const FEEDBACK_SESSION := Rect2(668,414,280,30)
var _holder: Control
var _face: Control
var _face_live: Control
var _console_live: Control
var _face_live_key: Array = []
var _console_live_key: Array = []
# Optional verified developer bank. Null preserves the exact native painter.
var _detail_bank: DetailReplay
var _sat_bake_controller: SatBakeController
# One current layout per authored measurement aperture; never a history.
var _number_layouts: Dictionary = {}
var _mode_current: Cap
var _catalogue_action: Button
var _path_summary: Label
var _contact_identity: Label
var _contact_prediction: Label
var _contact_columns: Array = []
var _operation := ""
var palette_id: String
var terminal_id: String
var vhf_available := true
var _header_title: Label
var _nav_buttons: Dictionary = {}
var _unit: Dictionary = {}
var _pair: Dictionary = {}
var _long_range := false
var _mode_button: Button
var _mode_status: Label
var _role_button: Button
var _leo_toggle: Button
var show_leo := true
var _partner: Label
var _headline: Label
var _rack_box: Button
var _terminal_box: Button
var _orb_box: Button
var _local_wire: Label
var _remote_wire: Label
var _sky: SkyPlot
var _passes: Label
var _target: Label
var _orientation: Label
var _receiver: Label
var _heater: Label
var _ice: Label
var _ice_bar: ProgressBar
var _result: Label
var _predictions: Array[Dictionary] = []
var _target_preview := false
var _rack_preview := false
var _rack_conditions: Dictionary = {}
var _choice_heading: Label
var _original_target := ""
var _candidate := ""
var _choice_ids: Array[String] = []
var _preview_generation := 0
var _target_rows: Array[Button] = []
var _normal_readings: Control
var _selection_overlay: Control
var _choice_status: Label
var _apply: Button
var _cancel: Button
var _track_button: Button
var _session_button: Button
var _heat_buttons: Array[Cap] = []
const SMART_ROWS := 5
var _smart_ids: Array[String] = []
var _smart_rows: Array[Button] = []
var _smart_heading: Label
var _smart_status: Label
var _smart_cancel: Button
var _forecast: Callable
var _now := 0

func _init(palette: String, id: String) -> void:
	palette_id = palette
	terminal_id = id

func _label(parent: Control, value: String, font_size: int, role: String) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Palettes.color(palette_id, role))
	parent.add_child(label)
	return label

func _path_box(parent: Control) -> Button:
	var button := Button.new()
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size = Vector2(110, 36)
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 13)
	parent.add_child(button)
	return button

# Immutable variants are bounded by authored roles and margins.
var _register_styles: Dictionary = {}

func _register_style(fill: String, border: String, vertical: bool = false, horizontal: bool = false) -> StyleBoxFlat:
	var key := [palette_id, fill, border, vertical, horizontal]
	if not _register_styles.has(key):
		var style := Palettes.style(palette_id, "background" if fill == "display" else fill, "background" if border == "display" else border)
		if fill == "display":
			# Idle contact rows share the surrounding electronic screen face.
			style.bg_color = Palettes.color(palette_id,"background")
			if border == "display":
				style.border_color = style.bg_color
		if vertical:
			style.content_margin_top = 0
			style.content_margin_bottom = 0
		if horizontal:
			style.content_margin_left = 3
			style.content_margin_right = 3
		_register_styles[key] = style
	return _register_styles[key]

func _set_ink(control: Control, property: String, ink: Color) -> void:
	if not control.has_theme_color_override(property) or control.get_theme_color(property) != ink:
		control.add_theme_color_override(property,ink)

func _path_status(button: Button, name: String, status: String, role: String) -> void:
	button.text = name + "\n" + status
	_set_ink(button,"font_color",Palettes.color(palette_id,role))
	_set_ink(button,"font_disabled_color",Palettes.color(palette_id,role))
	var style := _register_style("panel", "accent" if role == "accent" else "border",true,true)
	if not button.has_theme_stylebox_override("normal") or button.get_theme_stylebox("normal") != style:
		button.add_theme_stylebox_override("normal", style)
		button.add_theme_stylebox_override("disabled", style)
	button.size = PATH_NODE_SIZE

func _navigate(instrument: String, id: String) -> void:
	navigation_requested.emit(instrument,id)

func _place(node: Control, rect: Rect2) -> void:
	node.position = rect.position
	node.size = rect.size

func _fixed_label(parent: Control, rect: Rect2, value: String, fs: int, role: String) -> Label:
	var l := _label(parent,value,fs,role)
	l.add_theme_font_override("font",Palettes.technical_font())
	l.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	l.clip_text = true
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_place(l,rect)
	return l

func _fixed_control(parent: Control, rect: Rect2, compact: bool = true) -> Button:
	var button: Button = Cap.new() if compact else Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.clip_text = true
	button.add_theme_font_size_override("font_size",11)
	parent.add_child(button)
	if button is Cap:
		(button as Cap).palette_id = palette_id
	else:
		for state in ["normal","disabled","hover","pressed"]:
			button.add_theme_stylebox_override(state,_register_style("panel_alt" if state in ["hover","pressed"] else "background","border" if state in ["hover","pressed"] else "background",true,true))
	_place(button,rect)
	button.button_down.connect(_capture_control.bind(button))
	button.pressed.connect(_release_control.bind(button))
	return button

func _fixed_navigation(rect: Rect2, caption: String, instrument: String, id: String, key: String, selected: bool, available: bool = true) -> void:
	var button := Cap.new()
	button.palette_id = palette_id
	button.text = caption
	button.clip_text = true
	button.focus_mode = Control.FOCUS_NONE
	button.disabled = selected or not available
	button.lamp = selected
	button.indicator_on = selected
	button.add_theme_font_size_override("font_size",11)
	_face.add_child(button)
	_place(button,rect)
	button.pressed.connect(_navigate.bind(instrument,id))
	_nav_buttons[key] = button

func _ready() -> void:
	# Stable native controls and authored logical composition. No gameplay
	# dependency on the synthetic workshop or new command dispatcher.
	_holder = Control.new()
	_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_holder)
	_face = Control.new()
	_face.size = CANVAS
	_face.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR # scaled technical text; numerical instruments retain vector digits
	_holder.add_child(_face)
	_face.draw.connect(_paint_face)
	_face_live = _paint_layer(_face, "FaceConditions", _paint_face_live)
	_holder.resized.connect(_fit)
	_fit()
	var nav := [["SAT DATA","satellite_data",terminal_id,"satellite_data"],["CATALOGUE","catalogue",terminal_id,"catalogue"],["SAT-01","satellite","SAT-01","SAT-01"],["SAT-02","satellite","SAT-02","SAT-02"],["HF-01","hf_link","HF-01","HF-01"],["VHF-01","vhf_link","VHF-01","VHF-01"]]
	for i in range(nav.size()):
		var entry: Array = nav[i]
		_fixed_navigation(Rect2(472+float(i)*80,9,76,28),entry[0],entry[1],entry[2],entry[3],entry[3] in ["satellite",terminal_id],entry[3] != "VHF-01" or vhf_available)
	_header_title = _fixed_label(_face,Rect2(12,6,452,20),terminal_id+" / ANTENNA CONTROL",16,"text_bright")
	_headline = _fixed_label(_face,Rect2(12,26,452,14),"",10,"text_bright")
	_headline.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_rack_box = _path_box(_face)
	_rack_box.pressed.connect(_open_rack)
	_local_wire = _fixed_label(_face,Rect2(549,PATH_NODE_Y,18,27),"",8,"muted")
	_terminal_box = _path_box(_face)
	_terminal_box.pressed.connect(_navigate.bind("satellite_data",terminal_id))
	_remote_wire = _fixed_label(_face,Rect2(749,PATH_NODE_Y,18,27),"",8,"muted")
	_orb_box = _path_box(_face)
	_orb_box.pressed.connect(_target_shortcut)
	var path_boxes: Array[Button] = [_rack_box,_terminal_box,_orb_box]
	for i in range(3):
		var button := path_boxes[i]
		button.custom_minimum_size = Vector2.ZERO
		button.clip_text = true
		button.add_theme_font_size_override("font_size",10)
		for state in ["normal","disabled","hover","pressed"]:
			var style := Palettes.style(palette_id,"panel","border")
			style.content_margin_top = 0
			style.content_margin_bottom = 0
			button.add_theme_stylebox_override(state,style)
		_place(button,Rect2(Vector2(368+float(i)*200,PATH_NODE_Y),PATH_NODE_SIZE))
	_path_summary = _fixed_label(_face,FEEDBACK_SESSION,"",11,"text")
	_path_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_path_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sky = SkyPlot.new()
	_sky.palette_id = palette_id
	_sky.instrument_face = true
	_sky.add_theme_font_override("font",Palettes.technical_font())
	_face.add_child(_sky)
	_place(_sky,Rect2(12,68,334,327))
	_sky.target_requested.connect(_sky_target)
	_smart_heading = _fixed_label(_face,Rect2(368,87,194,16),"CONTACT REGISTER",11,"muted")
	for i in range(SMART_ROWS):
		var row := _fixed_control(_face,Rect2(372,124+float(i)*28,186,26),false)
		_smart_rows.append(row)
		_contact_columns.append([
			_fixed_label(row,Rect2(5,0,80,26),"",11,"text"),
			_fixed_label(row,Rect2(88,0,33,26),"",11,"muted"),
			_fixed_label(row,Rect2(122,0,59,26),"",11,"text")])
		_contact_columns[i][2].horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_passes = _fixed_label(_face,Rect2(375,182,180,67),"",10,"muted")
	_contact_identity = _fixed_label(_face,Rect2(375,301,180,22),"--",16,"text_bright")
	_contact_prediction = _fixed_label(_face,Rect2(375,324,180,17),"",11,"text")
	_smart_status = _fixed_label(_face,Rect2(375,343,180,15),"",11,"text")
	_smart_cancel = _fixed_control(_face,Rect2(367,369,196,27))
	_catalogue_action = Cap.new()
	_catalogue_action.palette_id = palette_id
	_catalogue_action.text = "OPEN CATALOGUE"
	_catalogue_action.focus_mode = Control.FOCUS_NONE
	_catalogue_action.add_theme_font_size_override("font_size",11)
	_face.add_child(_catalogue_action)
	_place(_catalogue_action,Rect2(367,369,196,27))
	_catalogue_action.pressed.connect(_navigate.bind("catalogue",terminal_id))
	_leo_toggle = _fixed_control(_face,Rect2(367,369,196,27))
	_normal_readings = Control.new()
	_normal_readings.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_face.add_child(_normal_readings)
	_normal_readings.size = CANVAS
	_normal_readings.draw.connect(_paint_console)
	_console_live = _paint_layer(_normal_readings, "ConsoleReadings", _paint_console_live)
	_mode_status = _fixed_label(_normal_readings,Rect2(584,135,225,26),"",11,"muted")
	_mode_button = _fixed_control(_normal_readings,Rect2(768,106,176,24))
	_mode_current = _fixed_control(_normal_readings,Rect2(584,106,176,24)) as Cap
	_mode_current.disabled = true
	_partner = _fixed_label(_normal_readings,Rect2(584,135,225,26),"",10,"muted")
	_role_button = _fixed_control(_normal_readings,Rect2(817,136,127,24))
	_target = _fixed_label(_normal_readings,Rect2(584,231,176,15),"",11,"text")
	_orientation = _label(_normal_readings,"",10,"text")
	_orientation.hide()
	_receiver = _fixed_label(_normal_readings,Rect2(584,321,360,15),"",11,"text")
	_track_button = _fixed_control(_normal_readings,Rect2(584,246,176,20))
	_session_button = _fixed_control(_normal_readings,Rect2(768,246,176,20))
	_heater = _fixed_label(_normal_readings,Rect2(733,355,211,15),"",11,"muted")
	for i in range(3):
		_heat_buttons.append(_fixed_control(_normal_readings,Rect2(584+float(i)*75,373,70,27)) as Cap)
	_ice = _fixed_label(_normal_readings,Rect2(817,369,130,14),"",11,"text")
	_ice_bar = ProgressBar.new()
	_ice_bar.show_percentage = false
	_ice_bar.max_value = 100.0
	_ice_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ice_bar.add_theme_stylebox_override("background",StyleBoxEmpty.new())
	_ice_bar.add_theme_stylebox_override("fill",StyleBoxEmpty.new())
	_normal_readings.add_child(_ice_bar)
	_place(_ice_bar,Rect2(817,382,126,6))
	_ice_bar.draw.connect(func(): Draw.draw_progress(_ice_bar,Rect2(Vector2.ZERO,_ice_bar.size),_ice_bar.value/100.0,palette_id,16))
	_build_target_register(_face)
	_result = _fixed_label(_face,FEEDBACK_COMMAND,"COMMAND CHANNEL READY",11,"text")
	_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

# Native first-child layers preserve the original paint order: parent
# construction, live ink, then existing native controls. Their local
# coordinate space and inherited transform/filter remain identical.
func _paint_layer(parent: Control, layer_name: String, painter: Callable) -> Control:
	var layer := Control.new()
	layer.name = layer_name
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.size = CANVAS
	parent.add_child(layer)
	layer.draw.connect(painter)
	return layer

# Candidate inventory, not certified bake coverage. Each entry is an
# actual native owner. Geometry/visibility/clip/backing are evaluated
# separately in STANDARD, LONG RANGE and preview contexts.
func bake_button_candidates() -> Dictionary:
	var roles: Dictionary = {}
	for key in _nav_buttons:
		roles["nav_" + str(key)] = _nav_buttons[key]
	roles.merge({"contact_cancel": _smart_cancel, "contact_catalogue": _catalogue_action,
		"contact_leo_toggle": _leo_toggle, "mode_current": _mode_current,
		"mode_switch": _mode_button, "swap_role": _role_button,
		"track": _track_button, "session": _session_button,
		"heat_off": _heat_buttons[0], "heat_anti_ice": _heat_buttons[1], "heat_de_ice": _heat_buttons[2],
		"rack_apply": _apply, "rack_cancel": _cancel})
	return roles

# A physical mode slot changes position in LONG RANGE. Use distinct
# verified role-position identities; do not scale or move captured pixels.
func compact_bake_roles() -> Dictionary:
	var result := {}
	var candidates := bake_button_candidates()
	for role in candidates:
		var button: Cap = candidates[role]
		if role.begins_with("heat_") or not button.is_visible_in_tree():
			continue
		if _rack_preview and button.get_parent() == _normal_readings:
			continue
		var identity: String = role
		if role in ["mode_current","mode_switch"]:
			identity += "_lr" if _long_range else "_std"
		result[identity] = button
	return result

# Ordinary application policy uses the view-owned controller.
func set_sat_baking(enabled: bool, resources: PresentationResources) -> void:
	if not is_instance_valid(_sat_bake_controller):
		if not enabled:
			return
		_sat_bake_controller = SatBakeController.new()
		add_child(_sat_bake_controller)
		_sat_bake_controller.configure(self,resources)
	_sat_bake_controller.set_requested(enabled)

func sat_bake_status() -> Dictionary:
	if is_instance_valid(_sat_bake_controller):
		return _sat_bake_controller.coverage()
	return SatBakeController.status_for(self)

# Explicit developer fixture binding, independent of production policy.
func set_compact_bake_profile(profile: Resource) -> void:
	var visible := compact_bake_roles()
	for button in bake_button_candidates().values():
		button.set_bake_profile(null, "")
	if profile == null:
		return
	for role in visible:
		visible[role].set_bake_profile(profile,role)

func compact_bake_status() -> Dictionary:
	var counts := {}
	var visible := compact_bake_roles()
	for button in visible.values():
		var status: String = button.bake_status()
		counts[status] = int(counts.get(status,0))+1
	return {"total":visible.size(),"baked":int(counts.get("baked",0)),"counts":counts}

func _fit() -> void:
	var factor := maxf(0.001,minf(_holder.size.x/CANVAS.x,_holder.size.y/CANVAS.y))
	_face.scale = Vector2.ONE*factor
	_face.position = ((_holder.size-CANVAS*factor)*0.5).round()
	_face.queue_redraw()
	_face_live.queue_redraw()
	if is_instance_valid(_normal_readings):
		_normal_readings.queue_redraw()
		_console_live.queue_redraw()
	if is_instance_valid(_sat_bake_controller):
		_sat_bake_controller.schedule()

func _build_target_register(panel: Control) -> void:
	_selection_overlay = Control.new()
	_selection_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_child(_selection_overlay)
	_place(_selection_overlay,CONSOLE)
	_selection_overlay.draw.connect(_paint_overlay)
	_choice_heading = _fixed_label(_selection_overlay,Rect2(8,5,364,16),"PROCESSOR SELECT / PREVIEW",11,"muted")
	_choice_status = _fixed_label(_selection_overlay,Rect2(8,27,364,42),"",12,"text_bright")
	for i in range(3):
		var row := _fixed_control(_selection_overlay,Rect2(8,80+float(i)*38,364,30),false)
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_target_rows.append(row)
	_apply = _fixed_control(_selection_overlay,Rect2(8,283,176,27))
	_cancel = _fixed_control(_selection_overlay,Rect2(192,283,180,27))
	_selection_overlay.hide()

func _paint_overlay() -> void:
	_frame(_selection_overlay,Rect2(Vector2.ZERO,CONSOLE.size))
	_printed(_selection_overlay,Rect2(8,205,364,24),"ASSIGNMENT DOES NOT RESERVE A PROCESSOR",10)

func _ink(role: String) -> Color:
	return Palettes.color(palette_id,role)

func _printed(target: CanvasItem, rect: Rect2, value: String, fs: int = 10, role: String = "muted") -> void:
	var font := Palettes.technical_font()
	var baseline := Vector2(rect.position.x,rect.position.y+(rect.size.y-font.get_height(fs))*0.5+font.get_ascent(fs))
	# Snap the font origin in physical viewport coordinates, not only in the
	# authored grid, where fractional scaling would reintroduce subpixels.
	var screen := target.get_viewport().get_final_transform()*target.get_global_transform_with_canvas()
	if absf(screen.determinant()) > 0.000001:
		baseline = screen.affine_inverse()*(screen*baseline).round()
	target.draw_string(font,baseline,value,HORIZONTAL_ALIGNMENT_LEFT,rect.size.x,fs,_ink(role))

func _frame(target: CanvasItem, rect: Rect2, caption: String = "") -> void:
	target.draw_rect(rect,RecessPaint.fascia_ink(palette_id))
	target.draw_rect(rect,_ink("border"),false)
	if not caption.is_empty():
		_printed(target,Rect2(rect.position+Vector2(7,1),Vector2(rect.size.x-14,15)),caption)

func _recess(target: CanvasItem,rect: Rect2,shallow: bool = false) -> void:
	RecessPaint.draw_recess(target,rect,palette_id,1.0 if shallow else 2.0,not shallow)

func _paint_face() -> void:
	_frame(_face,Rect2(4,4,952,38))
	_frame(_face,PATH)
	_frame(_face,PLOT,"SKY POSITION / PREDICTED CONTACTS")
	_recess(_face,SKY_DISPLAY)
	_frame(_face,CONTACTS)
	_recess(_face,CONTACT_DISPLAY)
	_recess(_face,CONFIGURED_DISPLAY)
	_printed(_face,Rect2(377,109,80,13),"CONTACT",10)
	_printed(_face,Rect2(460,109,33,13),"STATE",10)
	_printed(_face,Rect2(494,109,64,13),"AOS/LOS",10)
	_recess(_face,FEEDBACK_FRAME,true)
	_face.draw_line(Vector2(662,419),Vector2(662,439),_ink("border"))

func _condition_states() -> Array:
	if _unit.is_empty():
		return []
	var tx: bool = _long_range and _unit.role == "TX"
	return [["RDY",_operation == "READY"],["TRK",_unit.motion == "TRACK"],["TX ROLE" if tx else "RF",tx or _unit.measurement.get("carrier",false)],["PAIR" if _long_range else "LINK",_unit.data.state == "LINKED"],["ICE LK",_unit.ice_interlock == true]]

func _paint_face_live() -> void:
	_printed(_face_live,Rect2(375,286,180,14),"PENDING CONTACT" if _target_preview else "CONFIGURED CONTACT",10)
	var states := _condition_states()
	for i in range(states.size()):
		var condition: Array = states[i]
		var lit: bool = bool(condition[1]) if _detail_bank == null else _detail_bank.condition_lit(i,bool(condition[1]))
		var plan := Draw.compact_annunciator_plan(Rect2(4+float(i)*70,412,66,34),condition[0],palette_id,("alert_caution" if i == 4 else "accent") if lit else "",10,false,false)
		if i != 4:
			plan.layout.label = (plan.layout.lens as Rect2).grow(-1)
			plan.inks.on = false
		if _detail_bank == null or not _detail_bank.paint_condition(_face_live,i,plan,lit):
			Draw.draw_compact_annunciator_bank(_face_live,[plan])

func _number_layout(rect: Rect2,value: Variant,unit: String,pixels: int) -> Dictionary:
	var formatted := "0.0" if value == null else "%.1f" % float(value)
	var role := "muted" if value == null else "text_bright"
	var key := [formatted, role, unit, pixels, rect.size]
	var retained: Dictionary = _number_layouts.get(rect.position,{})
	if retained.get("key",[]) != key:
		retained = {"key":key,"display":Typography.layout_recessed_display([[[formatted,"number",role],[unit,"text","muted"]]],pixels,rect.size,rect.size.x)}
		_number_layouts[rect.position] = retained
	return retained.display

func _number(target: CanvasItem,rect: Rect2,value: Variant,unit: String,pixels: int) -> void:
	var role := ""
	if _detail_bank != null:
		role = _detail_bank.numeric_role(rect)
		value = _detail_bank.numeric_value(role,value)
	var display := _number_layout(rect,value,unit,pixels)
	if not display.is_empty():
		var window: Rect2 = display.window
		window.position += rect.position
		if _detail_bank == null or not _detail_bank.paint_recess(target,role,window):
			_recess(target,window,true)
	if _detail_bank != null and _detail_bank.hide_foreground(role):
		return
	if value == null:
		# Preserve the original unavailable aperture and conventional text.
		Draw.draw_centered_label(target,rect,"-- "+unit,_ink("muted"),10)
	elif not display.is_empty():
		Typography.draw_recessed_display(target,display,palette_id,rect.position,true,false)

func _paint_console() -> void:
	var face := _normal_readings
	_frame(face,MODE_FRAME,"ANTENNA OPERATING MODE")
	_frame(face,POINTING_FRAME,"POINTING / TRACK CONTROL")
	_frame(face,RECEIVER_FRAME,"RECEIVER OBSERVATION")
	_frame(face,Rect2(576,354,380,52),"HEATING / ICE CONTROL")

func _paint_console_live() -> void:
	var face := _console_live
	if _unit.is_empty():
		return
	if _long_range:
		for i in range(3):
			var rect := Rect2(584+float(i)*76,134,71,27)
			var detail_role := "pair_%d" % i
			if _detail_bank == null or not _detail_bank.paint_recess(face,detail_role,rect):
				_recess(face,rect,true)
			if _detail_bank != null and _detail_bank.hide_foreground(detail_role):
				continue
			Draw.draw_centered_label(face,Rect2(rect.position,Vector2(71,12)),["SAT-01","PAIR TARGET","SAT-02"][i],_ink("muted"),8)
			var role: String = ("TX" if _pair.get("tx","") == "SAT-01" else "RX") if i == 0 else (_unit.target if i == 1 else ("TX" if _pair.get("tx","") == "SAT-02" else "RX"))
			Draw.draw_centered_label(face,Rect2(rect.position+Vector2(0,12),Vector2(71,13)),role if not role.is_empty() else "--",_ink("text_bright"),10)
		face.draw_line(Vector2(655,147),Vector2(660,147),_ink("accent"))
		face.draw_line(Vector2(731,147),Vector2(736,147),_ink("accent"))
	var prediction: Dictionary = _unit.prediction
	for i in range(2):
		var x := 584.0+float(i)*184
		var field: String = ["azimuth_deg","elevation_deg"][i]
		_printed(face,Rect2(x,185,176,14),["ACTUAL AZIMUTH","ACTUAL ELEVATION"][i],11,"text")
		_number(face,Rect2(x,199,176,20),_unit.get(field),"deg",16)
		_printed(face,Rect2(x,219,176,13),("PRED" if prediction.get("visible",false) else "NEXT AOS")+" "+("%.1f deg" % float(prediction[field]) if prediction.has(field) else "--"),11,"text")
	_printed(face,Rect2(768,231,176,15),"MOTION: "+str(_unit.motion),11,"warning" if _unit.motion in ["ICE LOCK","DRIVE FAULT","NO CONTROL"] else "text_bright")
	var obs: Dictionary = _unit.measurement
	var tx: bool = _long_range and _unit.role == "TX"
	for i in range(3):
		var x := 584.0+float(i)*122
		var field: String = ["signal_dbm","noise_dbm","snr_db"][i]
		_printed(face,Rect2(x,289,116,14),["SIGNAL","NOISE","SNR"][i],11,"text")
		var value: Variant = obs.get(field) if not tx and (i == 1 or obs.get("carrier",false)) else null
		_number(face,Rect2(x,303,116,19),value,"dB" if i == 2 else "dBm",14)
	var data: Dictionary = _unit.data
	if not tx and not obs.is_empty():
		Draw.draw_progress(face,Rect2(705,326,56,6),clampf(float(_unit.lock_seconds)/3.0,0.0,1.0),palette_id,3)
	if data.state == "REGISTERING":
		var required := maxi(1,int(data.get("registration_required",3)))
		_printed(face,Rect2(768,321,108,15),"REG %d/%d s" % [data.registration,required],11,"text_bright")
		Draw.draw_progress(face,Rect2(877,326,67,6),clampf(float(data.registration)/required,0.0,1.0),palette_id,required)
		_printed(face,Rect2(584,336,360,13),"REGISTRATION / TIMEOUT %d/%d s" % [data.elapsed,data.get("registration_timeout",8)],11,"text")
	else:
		_printed(face,Rect2(584,336,360,13),"SESSION VERIFIED" if data.state == "LINKED" else "SESSION / "+str(data.state),11,"text")
	if _unit.ice != null:
		_printed(face,Rect2(817,389,126,13),("RF LOSS / " if float(_unit.ice)>0.55 else "")+("ICE LOCK" if _unit.ice_interlock else "ICE CLEAR"),10,"warning" if _unit.ice_interlock or float(_unit.ice)>0.55 else "muted")

# Retain the live draw lists by their exact visible dependencies. Do not
# gate command/held binding updates on a paint signature. Keep the hidden
# normal console dirty until it next becomes visible.
func _console_signature() -> Array:
	if _unit.is_empty():
		return []
	var prediction: Dictionary = _unit.prediction
	var obs: Dictionary = _unit.measurement
	var data: Dictionary = _unit.data
	return [_long_range, _pair.get("tx",""), _unit.get("target",""), _unit.get("role",""),
		_unit.azimuth_deg, _unit.elevation_deg, _unit.motion, prediction.get("visible",false),
		prediction.get("azimuth_deg"), prediction.get("elevation_deg"),
		obs.is_empty(), obs.get("carrier",false), obs.get("signal_dbm"), obs.get("noise_dbm"), obs.get("snr_db"),
		_unit.lock_seconds, data.state, data.get("registration"), data.get("registration_required",3),
		data.get("elapsed"), data.get("registration_timeout",8), _unit.ice, _unit.ice_interlock]

func _sync_paint_regions() -> void:
	var face_key := [_target_preview, _condition_states()]
	if face_key != _face_live_key:
		_face_live_key = face_key
		_face_live.queue_redraw()
	if not _rack_preview:
		var console_key := _console_signature()
		if console_key != _console_live_key:
			_console_live_key = console_key
			_console_live.queue_redraw()

func _session_summary() -> String:
	var data: Dictionary = _unit.data
	if data.state == "LINKED":
		return "SESSION VERIFIED / CAPACITY "+("TX %d / RX %d B/s" % [data.uplink_bps,data.downlink_bps] if _long_range else "%.1f KiB/s" % (float(data.rate_bps)/1024.0))
	if data.state == "REGISTERING":
		return "REGISTRATION IN PROGRESS"
	return str(data.reason) if not str(data.reason).is_empty() else str(data.state)

func _duration(seconds: int) -> String:
	return "%02d:%02d" % [floori(float(seconds) / 60.0), seconds % 60] if seconds < 3600 else "%02d:%02d:%02d" % [seconds/3600,(seconds/60)%60,seconds%60]

func _capture_control(button: Button) -> void:
	button.set_meta("held",button.get_meta("command",{}).duplicate(true))
	button.set_meta("generation",_preview_generation)

func _release_control(button: Button) -> void:
	var cmd: Dictionary = button.get_meta("held",{})
	if button.has_meta("held"):
		button.remove_meta("held")
	if not button.is_visible_in_tree() or button.disabled or cmd.is_empty() or cmd != button.get_meta("command",{}) or button.get_meta("generation",-1) != _preview_generation:
		return
	execute_command(cmd)

func _set_button(button: Button, caption: String, action: String, value: String, enabled: bool) -> void:
	var command := _command("", action, value)
	if button.has_meta("held") and (not enabled or button.get_meta("held") != command):
		button.remove_meta("held")
	button.text = caption
	button.disabled = not enabled
	button.set_meta("command", command)

func _preview_active() -> bool:
	return _target_preview or _rack_preview

func _rack_value(id: String) -> String:
	return "" if id == "UNASSIGNED" else id

func _open_rack() -> void:
	if _unit.is_empty() or _unit.data.active or _preview_active():
		return
	_rack_preview = true
	_choice_ids.assign(["NET-01","NET-02","UNASSIGNED"])
	_original_target = _unit.data.rack if not _unit.data.rack.is_empty() else "UNASSIGNED"
	_candidate = _original_target
	_preview_generation += 1
	_update_controls()
	slots_changed.emit()

func _target_allowed() -> bool:
	return not _unit.is_empty() and not _unit.track_requested and not _unit.data.active

func _directory() -> Array[String]:
	var ids: Array[String] = []
	for prediction in _predictions:
		ids.append(str(prediction.id))
	return ids

func _preview_valid() -> bool:
	if _rack_preview:
		return not _unit.is_empty() and not _unit.data.active and _unit.data.rack == _rack_value(_original_target)
	return _target_preview and _target_allowed() and _unit.target == _original_target and _directory() == _choice_ids

func _target_shortcut() -> void:
	_open_target("")

func _sky_target(id: String) -> void:
	_confirm_contact(id)

# Same two deliberate activations for sky, list and contextual selection.
# No timer: touch and physical softkeys may confirm at their own pace.
func _confirm_contact(id: String) -> void:
	if _rack_preview or not _target_allowed():
		return
	if not _target_preview:
		_open_target(id)
	elif not id.is_empty() and _preview_valid() and id in _choice_ids:
		if id != _candidate:
			_pick_target(id)
			return
		var changed: bool = id != _original_target
		cancel_preview()
		if changed:
			command_requested.emit(_command("", "target", id))

func _open_target(id: String) -> void:
	if not _target_allowed() or _preview_active():
		return
	_choice_ids = _directory()
	if _choice_ids.is_empty():
		return
	_target_preview = true
	_original_target = _unit.target
	_candidate = id if id in _choice_ids else _original_target
	_preview_generation += 1
	_update_controls()
	slots_changed.emit()

func cancel_preview() -> bool:
	if not _preview_active():
		return false
	_target_preview = false
	_rack_preview = false
	_candidate = ""
	_original_target = ""
	_choice_ids.clear()
	_sky._held = ""
	_preview_generation += 1
	_update_controls()
	slots_changed.emit()
	return true

func _pick_target(id: String) -> void:
	if not _preview_valid() or id not in _choice_ids:
		return
	if _candidate != id:
		_candidate = id
		_preview_generation += 1
		_update_controls()
		slots_changed.emit()

func execute_command(cmd: Dictionary) -> void:
	match cmd.action:
		"leo_overlay":
			if _long_range:
				show_leo = cmd.value == "ON"
				_sky.show_leo = show_leo
				_update_leo_toggle()
				_sky.queue_redraw()
		"smart_pick":
			_confirm_contact(cmd.value)
		"target_pick":
			if _rack_preview:
				_pick_target(cmd.value)
			else:
				_confirm_contact(cmd.value)
		"target_apply":
			# APPLY remains for processor assignment only.
			if _rack_preview and _preview_valid() and cmd.value == _candidate and _candidate in _choice_ids and _candidate != _original_target:
				var value := _rack_value(_candidate)
				cancel_preview()
				command_requested.emit(_command("", "rack", value))
		"cancel":
			cancel_preview()
		_:
			if not _preview_active():
				command_requested.emit(cmd)

# Pin configured target, prioritize visible duration and closest AOS.
static func smart_ids(predictions: Array[Dictionary], target: String, limit: int = SMART_ROWS) -> Array[String]:
	var sorted := predictions.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.id == b.id:
			return false
		if a.id == target or b.id == target:
			return a.id == target
		if a.visible != b.visible:
			return a.visible
		var at: int = a.seconds_remaining if a.visible else a.seconds_to_start
		var bt: int = b.seconds_remaining if b.visible else b.seconds_to_start
		if at == bt:
			return String(a.id) < String(b.id)
		return at > bt if a.visible else at < bt)
	var result: Array[String] = []
	for contact in sorted.slice(0, limit):
		result.append(String(contact.id))
	return result

func _refresh_smart() -> void:
	if not _target_preview:
		_smart_ids = smart_ids(_predictions, _unit.target)
	var visible := 0
	var by_id := {}
	for contact in _predictions:
		by_id[contact.id] = contact
		if contact.visible:
			visible += 1
	_smart_heading.text = ("HEO " if _long_range else "") + ("CONTACTS %02d/%02d" % [visible, _predictions.size()])
	for i in range(_smart_rows.size()):
		var row := _smart_rows[i]
		var id: String = _smart_ids[i] if i < _smart_ids.size() else ""
		var contact: Dictionary = by_id.get(id, {})
		row.visible = i < _smart_ids.size()
		if contact.is_empty():
			_set_button(row, "", "smart_pick", "", false)
			for column in _contact_columns[i]:
				column.text = "--"
			continue
		var timing := _duration(contact.seconds_remaining if contact.visible else contact.seconds_to_start)
		_set_button(row, "", "smart_pick", id, _target_allowed() and not _rack_preview)
		_contact_columns[i][0].text = id
		_contact_columns[i][1].text = "VIS" if contact.visible else "AOS"
		_set_ink(_contact_columns[i][1],"font_color",_ink("accent" if contact.visible else "muted"))
		_contact_columns[i][2].text = timing
		var style := _register_style("active_bg" if id == _unit.target else "display", "accent" if id == _unit.target or (_target_preview and id == _candidate) else "display", true, true)
		if not row.has_theme_stylebox_override("normal") or row.get_theme_stylebox("normal") != style:
			row.add_theme_stylebox_override("normal", style)
			row.add_theme_stylebox_override("disabled", style)
			row.add_theme_stylebox_override("hover",_register_style("active_bg" if id == _unit.target else "panel_alt","accent" if id == _unit.target or (_target_preview and id == _candidate) else "border",true,true))
			row.add_theme_stylebox_override("pressed",_register_style("active_bg","accent",true,true))
		_set_ink(row,"font_disabled_color",Palettes.color(palette_id,"text" if id != _unit.target else "text_bright"))
	var inspected: String = _candidate if _target_preview else _unit.target
	var inspected_contact: Dictionary = by_id.get(inspected,{})
	_contact_identity.text = inspected if not inspected.is_empty() else "NO TARGET"
	_contact_prediction.text = ("IN VIEW / LOS " + _duration(inspected_contact.seconds_remaining) if inspected_contact.visible else "NEXT / AOS "+_duration(inspected_contact.seconds_to_start)) if not inspected_contact.is_empty() else "--"
	_smart_status.text = "RESELECT TO CONFIRM" if _target_preview else ("DROP SESSION FIRST" if _unit.data.active else ("HOLD TRACKING FIRST" if _unit.track_requested else "SELECT TWICE"))
	_passes.visible = _smart_ids.size() <= 2
	_catalogue_action.visible = not _target_preview and not _long_range
	_catalogue_action.disabled = _rack_preview
	_smart_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_smart_cancel.visible = _target_preview
	_set_button(_smart_cancel,"CANCEL","cancel","",_target_preview)
	_sky.register_ids = _smart_ids.duplicate()
	_sky.show_terrain = not _sky.predictions.is_empty() and _sky.predictions[0].has("orbital_id")
	_sky.trajectory.clear()
	_sky.heo_trajectories.clear()
	if _forecast.is_valid():
		for contact in _sky.predictions:
			if contact.get("long_range", false) and contact.id != (_candidate if _target_preview and not _candidate.is_empty() else _unit.target):
				_sky.heo_trajectories[contact.id] = _forecast.call(contact.id, _now)
	var target: String = _candidate if _target_preview and not _candidate.is_empty() else _unit.target
	if _forecast.is_valid() and not target.is_empty():
		_sky.trajectory.assign(_forecast.call(target, _now))
	_sky.queue_redraw()

func _update_leo_toggle() -> void:
	_leo_toggle.visible = _long_range and not _target_preview
	_set_button(_leo_toggle, "LEO DISPLAY: ON" if show_leo else "LEO DISPLAY: OFF", "leo_overlay", "OFF" if show_leo else "ON", _long_range)

func _update_controls() -> void:
	if _unit.is_empty():
		return
	_refresh_smart()
	_mode_status.text = "MODE: " + ("LONG RANGE" if _long_range else "STANDARD")
	_mode_status.modulate.a = 0.0 if _long_range else 1.0
	_mode_current.text = "LONG RANGE" if _long_range else "STANDARD"
	_mode_current.lamp = true
	_mode_current.indicator_on = true
	_mode_current.position.x = 768 if _long_range else 584
	_mode_button.position.x = 584 if _long_range else 768
	var blocker: String = _pair.get("mode_blocker", "")
	_set_button(_mode_button, ("STANDARD" if _long_range else "LONG RANGE") if blocker.is_empty() else blocker, "mode", "STANDARD" if _long_range else "LONG RANGE", not _preview_active() and blocker.is_empty())
	_update_leo_toggle()
	_role_button.visible = _long_range
	_partner.visible = _long_range
	_partner.modulate.a = 0.0 # paired identity is printed by the mimic
	if _long_range:
		_set_button(_role_button, "SWAP TX / RX", "tx", String(_pair.rx), not _preview_active() and bool(_pair.can_swap))
	_sky.set_selection(_target_allowed() and not _rack_preview,_candidate if _target_preview else "",_preview_generation)
	_orb_box.disabled = not _target_allowed() or _preview_active()
	_rack_box.disabled = _unit.data.active or _preview_active()
	_set_button(_track_button,"HOLD" if _unit.track_requested else "TRACK","hold" if _unit.track_requested else "track","",not _preview_active() and not _unit.target.is_empty())
	var data: Dictionary = _unit.data
	_set_button(_session_button, "DROP" if data.active else "CONNECT", "disconnect" if data.active else "connect", "", not _preview_active() and (data.active or data.can_connect))
	for i in range(3):
		var mode: String = ["OFF","ANTI-ICE","DE-ICE"][i]
		var chosen: bool = _unit.heater_mode == mode
		var b := _heat_buttons[i]
		_set_button(b,mode,"heater",mode,not _preview_active() and not chosen)
		b.lamp = true
		b.indicator_on = chosen
		var style := _register_style("active_bg" if chosen else "background","accent" if chosen else "border", true)
		if not b.has_theme_stylebox_override("disabled") or b.get_theme_stylebox("disabled") != style:
			b.add_theme_stylebox_override("disabled",style)
		_set_ink(b,"font_disabled_color",Palettes.color(palette_id,"text_bright" if chosen else "muted"))
	_normal_readings.modulate.a = 0.0 if _rack_preview else 1.0
	_sync_paint_regions()
	_selection_overlay.visible = _rack_preview
	if is_instance_valid(_sat_bake_controller):
		_sat_bake_controller.sync_context()
	if not _rack_preview:
		return
	_choice_status.text = "CURRENT %s\nPENDING %s" % [_original_target if not _original_target.is_empty() else "--",_candidate if not _candidate.is_empty() else "--"]
	for i in range(_target_rows.size()):
		var row := _target_rows[i]
		row.visible = i < _choice_ids.size()
		if not row.visible:
			continue
		var id := _choice_ids[i]
		var caption := id
		if _rack_preview and id != "UNASSIGNED":
			caption += " / "+str(_rack_conditions.get(id,"--"))
		_set_button(row,("> " if id == _candidate else "  ")+caption+(" *" if id == _original_target else ""),"target_pick",id,true)
		var style := _register_style("active_bg" if id == _candidate else "panel","accent" if id == _candidate else "border", true)
		if not row.has_theme_stylebox_override("normal") or row.get_theme_stylebox("normal") != style:
			row.add_theme_stylebox_override("normal",style)
	_set_button(_apply,"APPLY","target_apply",_candidate,not _candidate.is_empty() and _candidate != _original_target)
	_set_button(_cancel,"CANCEL","cancel","",true)


func _refresh_path(operation: String) -> void:
	var data: Dictionary = _unit.data
	var rack_status := "UNASSIGNED" if data.rack.is_empty() else ("NOT READY" if not data.rack_ready else ("IN USE" if data.active else ("AVAILABLE" if data.rack_free else "RESERVED ELSEWHERE")))
	_rack_box.disabled = data.active
	_path_status(_rack_box, data.rack if not data.rack.is_empty() else "NET --", rack_status, "accent" if data.rack_ready and data.rack_free else ("muted" if data.rack.is_empty() else "warning"))
	_path_status(_terminal_box, terminal_id + (" / " + String(_unit.role) if _long_range else ""), str(data.state), "accent" if operation == "READY" else ("warning" if operation in ["DEGRADED", "FAULT", "UNPOWERED"] else "muted"))
	_orb_box.disabled = _unit.track_requested or data.active
	var contact_status: String = data.state if data.state in ["REGISTERING", "LINKED"] else _unit.contact
	var prediction: Dictionary = _unit.prediction
	var orbital_status: String = contact_status if prediction.is_empty() else contact_status+" / "+("LOS " if prediction.visible else "AOS ")+_duration(prediction.seconds_remaining if prediction.visible else prediction.seconds_to_start)
	_path_status(_orb_box, _unit.target if not _unit.target.is_empty() else "ORB --", orbital_status, "accent" if contact_status in ["LOCKED", "LINKED", "REGISTERING", "ACQUIRING", "CARRIER"] else "muted")
	_local_wire.text = "----" if data.active else ("- - " if not data.rack.is_empty() else "  --")
	_set_ink(_local_wire,"font_color",_ink("accent" if data.active else "muted"))
	_remote_wire.text = "<-->" if data.state == "LINKED" else ("<---" if _unit.measurement.get("carrier", false) else "- - ")
	_set_ink(_remote_wire,"font_color",_ink("accent" if data.state == "LINKED" or _unit.measurement.get("carrier",false) else "muted"))

func refresh(snapshot: Dictionary, operation: String, rack_conditions: Dictionary = {}, now: int = 0, forecast: Callable = Callable()) -> void:
	_now = now
	_operation = operation
	_forecast = forecast
	_rack_conditions = rack_conditions
	var was_long_range := _long_range
	var previous_tx: String = _pair.get("tx", "")
	_pair = snapshot.get("long_range", {})
	_long_range = _pair.get("mode", "STANDARD") == "LONG RANGE"
	_unit = snapshot.units[terminal_id].duplicate(true)
	if _long_range:
		_unit.data = _pair.data
		var other_id := "SAT-02" if terminal_id == "SAT-01" else "SAT-01"
		var other: Dictionary = snapshot.units[other_id]
		_partner.text = "%s %s / %s" % [other_id, other.role, other.contact]
	_predictions.clear()
	var leo_predictions: Array[Dictionary] = []
	for prediction in snapshot.predictions:
		if bool(prediction.get("long_range", false)) == _long_range:
			_predictions.append(prediction)
		if _long_range and not prediction.get("long_range", false):
			leo_predictions.append(prediction)
	_sky.leo_ids = smart_ids(leo_predictions, "")
	_sky.show_leo = show_leo
	_sky.long_range = _long_range
	if was_long_range != _long_range or (_long_range and previous_tx != _pair.tx):
		_preview_generation += 1
		_sky._held = ""
		if _preview_active():
			cancel_preview()
	_refresh_path(operation)
	_path_summary.text = _session_summary().replace(" / CAPACITY ","\nCAPACITY ")
	_sky.refresh(_unit, snapshot.predictions)
	var rows: Array[String] = []
	var contacts: Array = _predictions.duplicate()
	if contacts.size() > 2:
		contacts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if a.visible != b.visible:
				return a.visible
			return int(a.seconds_remaining if a.visible else a.seconds_to_start) < int(b.seconds_remaining if b.visible else b.seconds_to_start))
	for contact in contacts.slice(0, 3):
		rows.append("%s   %s %s" % [contact.id, "LOS IN" if contact.visible else "AOS IN",
			_duration(contact.seconds_remaining if contact.visible else contact.seconds_to_start)])
	_passes.text = "\n".join(rows) if contacts.size() <= 2 else "/// TERRAIN / -- 10° FLOOR"
	for contact in _sky.predictions:
		if contact.get("long_range", false):
			_passes.text += "\nDIAMOND HEO / CIRCLE LEO" if _long_range else "\nCIRCLE LEO / DIAMOND HEO\nHEO PREDICTION ONLY"
			break
	_headline.text = "%s / %s / %s   DATA %s" % [terminal_id + (" " + String(_unit.role) if _long_range else ""), _unit.contact, _unit.motion, _unit.data.state]
	_set_ink(_headline,"font_color",_ink("warning" if _unit.motion in ["ICE LOCK","DRIVE FAULT","NO CONTROL"] else "text_bright"))
	_target.text = "CONTROL: "+("AUTO TRACK" if _unit.track_requested else "HOLD")
	var prediction: Dictionary = _unit.prediction
	var actual := "AZ / EL     -- / --"
	if _unit.azimuth_deg != null:
		actual = "AZ / EL     %06.1f / %05.1f deg" % [_unit.azimuth_deg, _unit.elevation_deg]
	var predicted := "PREDICTED   -- / --"
	if not prediction.is_empty():
		predicted = "%s   %06.1f / %05.1f deg" % ["TRACK POS" if prediction.visible else "NEXT AOS ", prediction.azimuth_deg, prediction.elevation_deg]
	_orientation.text = actual + "\n" + predicted
	var obs: Dictionary = _unit.measurement
	if _long_range and _unit.role == "TX":
		_receiver.text = "TX ROLE / NO RX"
	elif obs.is_empty():
		_receiver.text = "NO RF OBSERVATION"
	elif obs.carrier:
		_receiver.text = "RF LOCK %d/3 s" % _unit.lock_seconds
	else:
		_receiver.text = "NO CARRIER"
	_heater.text = "DEL / REQ %.2f / %.2f kW" % [_unit.heater_kw, _unit.heater_requested_kw]
	_set_ink(_heater,"font_color",_ink("warning" if _unit.heater_kw+0.000001 < _unit.heater_requested_kw else "muted"))
	_ice_bar.visible = _unit.ice != null
	if _unit.ice == null:
		_ice.text = "NO TELEMETRY"
	else:
		_ice.text = "ICE %.1f%%" % (float(_unit.ice)*100.0)
		var ice_percent := float(_unit.ice) * 100.0
		if _ice_bar.value != ice_percent:
			_ice_bar.value = ice_percent
			_ice_bar.queue_redraw()
	if _preview_active() and not _preview_valid():
		cancel_preview()
	_update_controls()

func command_slots() -> Dictionary:
	var slots := {}
	if _unit.is_empty():
		return slots
	if _rack_preview:
		slots[7] = _command("CANCEL","cancel","")
		for i in range(3):
			slots[i] = _command(_choice_ids[i],"target_pick",_choice_ids[i])
		if _candidate != _original_target:
			slots[3] = _command("APPLY","target_apply",_candidate)
		return slots
	if _target_preview:
		slots[7] = _command("CANCEL","cancel","")
		for i in range(_smart_ids.size()):
			slots[i] = _command(_smart_ids[i],"target_pick",_smart_ids[i])
		return slots
	if not _unit.track_requested and not _unit.data.active:
		var ids := _directory()
		for i in range(mini(2,ids.size())):
			if _unit.target != ids[i]:
				slots[i] = _command(ids[i],"target",ids[i])
	if not _unit.target.is_empty():
		slots[2] = _command("HOLD" if _unit.track_requested else "TRACK", "hold" if _unit.track_requested else "track", "")
	if _unit.heater_mode != "OFF":
		slots[3] = _command("HEAT OFF", "heater", "OFF")
	if _unit.heater_mode != "ANTI-ICE":
		slots[4] = _command("ANTI-ICE", "heater", "ANTI-ICE")
	if _unit.heater_mode != "DE-ICE":
		slots[5] = _command("DE-ICE", "heater", "DE-ICE")
	# Keep the established SAT DATA navigation key available. When the
	# target-selection position is free, also offer the session shortcut.
	if not slots.has(0):
		if _unit.data.active:
			slots[0] = _command("DROP", "disconnect", "")
		elif _unit.data.can_connect:
			slots[0] = _command("CONNECT", "connect", "")
	slots[6] = _command("SAT DATA", "data", "")
	slots[9] = _command("CATALOGUE", "catalogue", "")
	if not _unit.data.active:
		slots[8] = _command("NET", "rack", "NET-02" if _unit.data.rack == "NET-01" else "NET-01")
	return slots

func _command(caption: String, action: String, value: String) -> Dictionary:
	var command := {"caption": caption, "action": action, "value": value}
	# Include ownership context in held controls, even when a rack/target
	# caption happens to be identical across mode or role changes.
	var binding: Array = [_long_range]
	if _long_range:
		binding.append(_pair.get("tx", ""))
	if action in ["track", "hold", "target", "smart_pick"] or (action in ["target_pick", "target_apply"] and not _rack_preview):
		binding.append(_unit.get("target", ""))
		if action == "smart_pick" or (action == "target_pick" and not _rack_preview):
			binding.append(_preview_generation)
	elif action in ["connect", "disconnect"]:
		binding.append(_unit.get("target", ""))
		binding.append(_unit.get("data", {}).get("rack", ""))
	elif action == "rack" or (action in ["target_pick", "target_apply"] and _rack_preview):
		binding.append(_unit.get("data", {}).get("rack", ""))
	elif action == "heater":
		binding = [terminal_id, _unit.get("heater_mode", "")]
	command["binding"] = binding
	return command

func show_result(result: Dictionary) -> void:
	_result.text = result.message
	_result.add_theme_color_override("font_color", Palettes.color(palette_id, "accent" if result.accepted else "warning"))
