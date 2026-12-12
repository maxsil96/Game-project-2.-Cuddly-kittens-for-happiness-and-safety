extends VBoxContainer
## Shared HF/VHF instrument. Displays detached observations and emits no simulation changes.
const RadioControls = preload("res://ui/terrestrial_radio_controls.gd")
const Palettes = preload("res://ui/palettes.gd")
const RecessPaint = preload("res://ui/instrumentation/recessed_screen.gd")
const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
const Cap = preload("res://ui/instrumentation/compact_instrument_button.gd")
const CANVAS := Vector2(960,450)
const HEADER := Rect2(4,4,952,38)
const PATH_FRAME := Rect2(4,47,952,54)
const CONFIG_FRAME := Rect2(4,106,246,300)
const RECEIVER_FRAME := Rect2(256,106,320,300)
const EXCHANGE_FRAME := Rect2(582,106,374,300)
const CONFIG_SCREEN := Rect2(12,178,230,92)
const ACQUISITION_SCREEN := Rect2(12,290,230,70)
const RECEIVER_SCREEN := Rect2(264,126,304,238)
const CONDITION_BANK := Rect2(264,370,304,28)
const PHASE_BANK := Rect2(8,21,358,18)
const TRANSFER_SCREEN := Rect2(590,148,358,90)
const REPORT_SCREEN := Rect2(590,286,358,112)
const FEEDBACK_FRAME := Rect2(4,412,952,34)
signal command_requested(command: Dictionary)
signal slots_changed
signal overview_requested
signal antenna_requested(terminal: String)

class LinkPath extends Control:
	signal rack_requested
	const PATH_SIZE := Vector2(900,52)
	const RACK_RECT := Rect2(10,4,205,44)
	const Colors = preload("res://ui/palettes.gd")
	const Recess = preload("res://ui/instrumentation/recessed_screen.gd")
	var palette_id := "amber"
	var radio_id := "HF-01"
	var snapshot: Dictionary = {}
	var rack_selectable := false
	var _held := false
	var _held_generation := -1
	var generation := 0
	var _hovered := false
	var _visual_key: Array = []

	func _ready() -> void:
		mouse_exited.connect(_clear_pointer_hover)
		resized.connect(_sync_visual)
		_sync_visual()

	func _clear_pointer_hover() -> void:
		_hovered = false
		mouse_default_cursor_shape = Control.CURSOR_ARROW
		_sync_visual()

	func _sync_visual() -> void:
		var key: Array = []
		if not snapshot.is_empty():
			var measurement: Dictionary = snapshot.get("measurement", {})
			var hot := is_inside_tree() and rack_selectable and _hovered and _rack_hit(get_local_mouse_position())
			key = [palette_id, size, snapshot.rack, snapshot.rack_ready, snapshot.rack_free, snapshot.hf_ready, snapshot.active, snapshot.relay_id, snapshot.state, measurement.is_empty(), measurement.get("carrier", false), hot]
		if key != _visual_key:
			_visual_key = key
			queue_redraw()

	func _scale_factor() -> float:
		return minf(size.x/PATH_SIZE.x,size.y/PATH_SIZE.y)

	func _origin() -> Vector2:
		return (size-PATH_SIZE*_scale_factor())*0.5

	func _rack_hit(point: Vector2) -> bool:
		var factor := _scale_factor()
		return factor > 0.0 and RACK_RECT.has_point((point-_origin())/factor)

	func set_rack_access(enabled: bool, revision: int) -> void:
		if generation != revision or not enabled:
			_held = false
		generation = revision
		rack_selectable = enabled
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if enabled and _hovered else Control.CURSOR_ARROW
		_sync_visual()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			_hovered = _rack_hit(event.position)
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if rack_selectable and _hovered else Control.CURSOR_ARROW
			_sync_visual()
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_held = rack_selectable and _rack_hit(event.position)
				_held_generation = generation
			else:
				var activate := _held and rack_selectable and _held_generation == generation and _rack_hit(event.position)
				_held = false
				if activate:
					rack_requested.emit()
			accept_event()

	func refresh(value: Dictionary) -> void:
		snapshot = value
		_sync_visual()

	func _draw() -> void:
		if snapshot.is_empty() or size.x <= 0.0 or size.y <= 0.0:
			return
		var scale_factor := _scale_factor()
		var origin := _origin()
		draw_set_transform(origin, 0.0, Vector2.ONE * scale_factor)
		var bright := Colors.color(palette_id, "text_bright")
		var muted := Colors.color(palette_id, "muted")
		var accent := Colors.color(palette_id, "accent")
		var border := Colors.color(palette_id, "border")
		var warning := Colors.color(palette_id, "warning")
		var font := get_theme_default_font()
		var rack_name: String = snapshot.rack if not snapshot.rack.is_empty() else "UNASSIGNED"
		var names := [rack_name, radio_id, snapshot.relay_id if not snapshot.relay_id.is_empty() else "NO TARGET"]
		var subtitles := ["UNASSIGNED" if snapshot.rack.is_empty() else ("NOT READY" if not snapshot.rack_ready else ("RESERVED HERE" if snapshot.active else ("FREE" if snapshot.rack_free else "USED ELSEWHERE"))),
			"READY" if snapshot.hf_ready else "NOT READY", "VERIFIED" if snapshot.state == "LINKED" else "DIRECTORY ENTRY"]
		var boxes := [RACK_RECT, Rect2(348,4,205,44), Rect2(685,4,205,44)]
		for i in range(boxes.size()):
			var rect: Rect2 = boxes[i]
			var line_color := accent if (i == 0 and snapshot.rack_ready) or (i == 1 and snapshot.hf_ready) or (i == 2 and snapshot.state == "LINKED") else border
			var hot: bool = i == 0 and rack_selectable and _hovered and _rack_hit(get_local_mouse_position())
			draw_rect(rect, Colors.color(palette_id, "panel_alt") if hot else Recess.fascia_ink(palette_id))
			draw_rect(rect, accent if hot else line_color, false, 1.5)
			draw_string(font, rect.position + Vector2(0, 18), names[i], HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 16, bright)
			draw_string(font, rect.position + Vector2(0, 34), subtitles[i], HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 11, muted)
		if snapshot.active:
			draw_line(Vector2(215,28),Vector2(348,28),accent,2.0)
		elif not snapshot.rack.is_empty():
			draw_dashed_line(Vector2(215,28),Vector2(348,28),muted,1.5,6.0)
		var carrier: bool = snapshot.measurement.get("carrier", false)
		var path_color := accent if snapshot.state == "LINKED" or carrier else muted
		if snapshot.state == "LINKED":
			draw_line(Vector2(553, 28), Vector2(685, 28), path_color, 2.0)
			draw_polyline(PackedVector2Array([Vector2(672, 23), Vector2(682, 28), Vector2(672, 33)]), path_color, 1.5)
			draw_polyline(PackedVector2Array([Vector2(566, 23), Vector2(556, 28), Vector2(566, 33)]), path_color, 1.5)
		else:
			for x in range(555, 683, 12):
				draw_line(Vector2(x, 28), Vector2(mini(x + 6, 683), 28), path_color, 1.5)
		if carrier and snapshot.state != "LINKED":
			draw_polyline(PackedVector2Array([Vector2(566,23),Vector2(556,28),Vector2(566,33)]),path_color,1.5)
		var caption := "2-WAY VERIFIED" if snapshot.state == "LINKED" else ("CARRIER" if carrier else ("NO OBSERVATION" if snapshot.measurement.is_empty() else "NO CARRIER"))
		draw_string(font, Vector2(553, 16), caption, HORIZONTAL_ALIGNMENT_CENTER, 132, 10, path_color if snapshot.state != "LOST" else warning)
		draw_string(font, Vector2(215, 16), "RESERVED" if snapshot.active else ("CONFIGURED" if not snapshot.rack.is_empty() else "NO ROUTE"), HORIZONTAL_ALIGNMENT_CENTER, 133, 10, muted)
		draw_set_transform(Vector2.ZERO)

# Fixed-scale scalar instruments, not a spectrum or reconstructed RF waveform.
class ReceiverMeters extends Control:
	const Colors = preload("res://ui/palettes.gd")
	const SCALES := [[-130.0,-50.0],[-150.0,-30.0],[0.0,40.0]]
	const NAMES := ["SIGNAL","NOISE","SNR"]
	const MeterDraw = preload("res://ui/instrumentation/instrument_draw.gd")
	const Typography = preload("res://ui/instrumentation/instrument_typography.gd")
	const Recess = preload("res://ui/instrumentation/recessed_screen.gd")
	var palette_id := "amber"
	var values: Array = [null,null,null]
	var thresholds := Vector2(3.0,6.0)

	func refresh(observation: Dictionary, limits: Vector2 = Vector2(3.0,6.0)) -> void:
		var next: Array = [observation.get("signal_dbm"),observation.get("noise_dbm"),observation.get("snr_db")]
		if not observation.get("carrier",false):
			next[0] = null
			next[2] = null
		if values != next or thresholds != limits:
			values = next
			thresholds = limits
			queue_redraw()

	func _draw() -> void:
		var font := get_theme_default_font()
		var text := Colors.color(palette_id,"text_bright")
		var muted := Colors.color(palette_id,"muted")
		var width := maxf(1.0,size.x-8.0)
		var pitch := size.y/3.0
		var compact := pitch < 42.0
		for i in range(3):
			var y := 12.0+float(i)*pitch
			var value = values[i]
			var low: float = SCALES[i][0]
			var high: float = SCALES[i][1]
			var units := " dB" if i == 2 else " dBm"
			var reading := "--" if value == null else "%.1f" % float(value)
			draw_string(font,Vector2(4,y),NAMES[i],HORIZONTAL_ALIGNMENT_LEFT,-1,11 if compact else 12,muted)
			if compact:
				draw_string(font,Vector2(4,y),reading+units,HORIZONTAL_ALIGNMENT_RIGHT,width,11,text)
			else:
				var number_rect := Rect2(size.x-144,y-15,140,20)
				var display := Typography.layout_recessed_display([[[reading if value != null else "0.0","number","text_bright"],[units.strip_edges(),"text","muted"]]],14,number_rect.size,number_rect.size.x)
				if not display.is_empty():
					var window: Rect2 = display.window
					window.position += number_rect.position
					Recess.draw_recess(self,window,palette_id,1.0)
					if value == null:
						MeterDraw.draw_centered_label(self,window,"--",muted,11)
						MeterDraw.draw_centered_label(self,Rect2(Vector2(window.end.x+2,window.position.y),Vector2(number_rect.end.x-window.end.x-2,window.size.y)),units.strip_edges(),muted,10)
					else:
						Typography.draw_recessed_display(self,display,palette_id,number_rect.position,true,false)
			var fraction := 0.0 if value == null else clampf((float(value)-low)/(high-low),0.0,1.0)
			var track_height := 8.0 if compact else clampf(pitch-32.0,9.0,16.0)
			var track := Rect2(4,y+(8.0 if not compact else 4.0),width,track_height)
			MeterDraw.draw_progress(self,track,fraction,palette_id,24)
			if i == 2 and not compact:
				for threshold in [thresholds.x,thresholds.y]:
					var x := track.position.x+1.0+(track.size.x-2.0)*clampf(float(threshold)/40.0,0.0,1.0)
					draw_line(Vector2(x,track.position.y-2),Vector2(x,track.end.y+2),text,1.0)
			var scale_y := y+22.0 if compact else y+track_height+22.0
			draw_string(font,Vector2(4,scale_y),"%d" % int(low),HORIZONTAL_ALIGNMENT_LEFT,-1,9 if compact else 10,muted)
			draw_string(font,Vector2(4,scale_y),"%d" % int(high),HORIZONTAL_ALIGNMENT_RIGHT,width,9 if compact else 10,muted)

var palette_id: String
var radio_id: String
var vhf_available := true
var _nav_buttons: Dictionary = {}
var _header_title: Label
var _radio_binding: Array = []
var _snapshot: Dictionary = {}
var _headline: Label
var _path: LinkPath
var _config: Label
var _signal: Label
var _acquisition: Label
var _obs_summary: Label
var _threshold_summary: Label
var _diagnostics: Control
var _phases: Control
var _diagnostic_key: Array = []
var _phase_key := ""
var _report_source: Label
var _transfer: Label
var _transfer_progress: ProgressBar
var _report_header: Label
var _report: Label
var _result: Label
var _meters: ReceiverMeters
var _channel_button: Button
var _rack_button: Button
var _connect_button: Button
var _query_button: Button
var _inhibitor: Label
var _query_status: Label
var _traffic: Label
var _holder: Control
var _face: Control
var _normal: Control
var _report_scroll: ScrollContainer
const PREVIEW_SCREEN := Rect2(8,24,358,228)
var _register: Control
var _choice_heading: Label
var _choice_status: Label
var _choice_rows: Array[Button] = []
var _apply: Button
var _cancel: Button
var _choice_key := ""
var _original := ""
var _candidate := ""
var _generation := 0
var _rack_conditions: Dictionary = {}

func _init(palette: String, terminal: String = "HF-01") -> void:
	assert(terminal in ["HF-01","VHF-01"])
	palette_id = palette
	radio_id = terminal

func _label(parent: Control, value: String, font_size: int, role: String) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Palettes.color(palette_id, role))
	parent.add_child(label)
	return label

func _place(node: Control, rect: Rect2) -> void:
	node.position = rect.position
	node.size = rect.size

func _fixed_label(parent: Control, rect: Rect2, value: String, fs: int, role: String) -> Label:
	var label := _label(parent,value,fs,role)
	label.add_theme_font_override("font",Palettes.technical_font())
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.clip_text = true
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_place(label,rect)
	return label

func _button(parent: Control, rect: Rect2, tactile: bool = true) -> Button:
	var b: Button = Cap.new() if tactile else Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.clip_text = true
	b.add_theme_font_size_override("font_size",11)
	parent.add_child(b)
	if b is Cap:
		b.palette_id = palette_id
		b.set_prepared_individual(true)
	else:
		for mode in ["normal","hover","pressed","disabled"]:
			var idle: bool = mode in ["normal","disabled"]
			b.add_theme_stylebox_override(mode,_register_style("background" if idle else "panel_alt","background" if idle else "border",true,true))
	_place(b,rect)
	b.button_down.connect(_capture.bind(b))
	b.pressed.connect(_release.bind(b))
	return b

func _fixed_navigation(key: String, caption: String, x: float, selected: bool, available: bool, action: Callable) -> void:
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
	_place(button,Rect2(x,9,76,28))
	button.pressed.connect(action)
	_nav_buttons[key] = button

func _request_antenna(terminal: String) -> void:
	antenna_requested.emit(terminal)

func _ready() -> void:
	_holder = Control.new()
	_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_holder)
	_face = Control.new()
	_face.size = CANVAS
	_face.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_holder.add_child(_face)
	_face.draw.connect(_paint_face)
	_holder.resized.connect(_fit)
	_fit()
	var terminals := ["SAT-01","SAT-02","HF-01","VHF-01"]
	for i in range(terminals.size()):
		var terminal: String = terminals[i]
		_fixed_navigation(terminal,terminal,632.0+float(i)*80.0,terminal == radio_id,terminal != "VHF-01" or vhf_available,_request_antenna.bind(terminal))
	# Two-line heading centered as a group within the 38-unit fascia.
	_header_title = _fixed_label(_face,Rect2(12,6,608,20),radio_id+" / "+("HF LINK CONTROL" if radio_id == "HF-01" else "VHF REGIONAL CONTROL"),16,"text_bright")
	_headline = _fixed_label(_face,Rect2(12,26,608,14),"",10,"text")
	_headline.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_path = LinkPath.new()
	_path.palette_id = palette_id
	_path.radio_id = radio_id
	_face.add_child(_path)
	_place(_path,PATH_FRAME.grow(-1))
	_path.rack_requested.connect(_open_choice.bind("rack"))
	_fixed_label(_face,Rect2(12,108,230,16),"CONFIGURATION / ACQUISITION",11,"muted")
	_channel_button = _button(_face,Rect2(12,128,230,23))
	_rack_button = _button(_face,Rect2(12,153,230,23))
	_config = _fixed_label(_face,Rect2(18,184,218,80),"",11,"text")
	_config.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_fixed_label(_face,Rect2(12,272,230,16),"LINK ACQUISITION",11,"muted")
	_acquisition = _fixed_label(_face,Rect2(18,294,218,44),"",11,"text_bright")
	_acquisition.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inhibitor = _fixed_label(_face,Rect2(18,338,218,18),"",10,"muted")
	_inhibitor.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_connect_button = _button(_face,Rect2(12,368,230,30))
	_fixed_label(_face,Rect2(264,108,304,16),"RECEIVER OBSERVATION",11,"muted")
	_signal = _fixed_label(_face,Rect2(270,130,292,18),"",11,"text_bright")
	_signal.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_obs_summary = _fixed_label(_face,Rect2(270,148,292,16),"",10,"muted")
	_meters = ReceiverMeters.new()
	_meters.palette_id = palette_id
	_meters.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_face.add_child(_meters)
	_place(_meters,Rect2(270,170,292,172))
	_threshold_summary = _fixed_label(_face,Rect2(274,346,284,14),"",10,"muted")
	_diagnostics = Control.new()
	_diagnostics.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_face.add_child(_diagnostics)
	_place(_diagnostics,Rect2(Vector2.ZERO,CANVAS))
	_diagnostics.draw.connect(_paint_diagnostics)
	_normal = Control.new()
	_normal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_face.add_child(_normal)
	_place(_normal,EXCHANGE_FRAME)
	_normal.draw.connect(_paint_exchange)
	_fixed_label(_normal,Rect2(8,2,358,16),"DATA EXCHANGE / STATUS QUERY",11,"muted")
	_phases = Control.new()
	_phases.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_normal.add_child(_phases)
	_place(_phases,PHASE_BANK)
	_phases.draw.connect(_paint_phases)
	_transfer = _fixed_label(_normal,Rect2(14,46,346,30),"",11,"text_bright")
	_transfer_progress = ProgressBar.new()
	_transfer_progress.show_percentage = false
	_transfer_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_transfer_progress.add_theme_stylebox_override("background",StyleBoxEmpty.new())
	_transfer_progress.add_theme_stylebox_override("fill",StyleBoxEmpty.new())
	_normal.add_child(_transfer_progress)
	_place(_transfer_progress,Rect2(14,78,346,8))
	_transfer_progress.draw.connect(func(): Draw.draw_progress(_transfer_progress,Rect2(Vector2.ZERO,_transfer_progress.size),_transfer_progress.value/maxf(1.0,_transfer_progress.max_value),palette_id,16))
	_traffic = _fixed_label(_normal,Rect2(14,88,346,39),"",10,"text")
	_query_button = _button(_normal,Rect2(8,136,358,24))
	_query_status = _fixed_label(_normal,Rect2(14,161,346,16),"",10,"muted")
	_query_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_report_header = _fixed_label(_normal,Rect2(14,184,346,16),"",11,"text_bright")
	_report_source = _fixed_label(_normal,Rect2(14,200,346,14),"",10,"muted")
	_report_header.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_report_scroll = ScrollContainer.new()
	_report_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_normal.add_child(_report_scroll)
	_place(_report_scroll,Rect2(14,216,346,72))
	_report = _label(_report_scroll,"",11,"text")
	_report.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_report.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_build_register(_face)
	_result = _fixed_label(_face,FEEDBACK_FRAME.grow(-7),"COMMAND CHANNEL READY",11,"text")
	_result.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

func _fit() -> void:
	var factor := maxf(0.001,minf(_holder.size.x/CANVAS.x,_holder.size.y/CANVAS.y))
	_face.scale = Vector2.ONE*factor
	_face.position = ((_holder.size-CANVAS*factor)*0.5).round()
	_face.queue_redraw()

func _fascia(target: CanvasItem, rect: Rect2) -> void:
	target.draw_rect(rect,RecessPaint.fascia_ink(palette_id))
	target.draw_rect(rect,Palettes.color(palette_id,"border"),false)

func _paint_face() -> void:
	for frame in [HEADER,PATH_FRAME,CONFIG_FRAME,RECEIVER_FRAME,EXCHANGE_FRAME]:
		_fascia(_face,frame)
	for screen in [CONFIG_SCREEN,ACQUISITION_SCREEN,RECEIVER_SCREEN]:
		RecessPaint.draw_recess(_face,screen,palette_id,2.0,true)
	RecessPaint.draw_recess(_face,FEEDBACK_FRAME,palette_id,1.0)

func _paint_exchange() -> void:
	for screen in [TRANSFER_SCREEN,REPORT_SCREEN]:
		RecessPaint.draw_recess(_normal,Rect2(screen.position-EXCHANGE_FRAME.position,screen.size),palette_id,2.0,true)

# Retain a small paint key. Unrelated traffic/report changes do not
# regenerate the local observation and acquisition instrument.
func _condition_states() -> Array:
	var obs: Dictionary = _snapshot.get("measurement",{})
	return [bool(_snapshot.get("hf_ready",false)),bool(obs.get("carrier",false)),
		bool(_snapshot.get("active",false)) and bool(_snapshot.get("rack_ready",false)),
		_snapshot.get("state","") == "ACQUIRING",_snapshot.get("state","") == "LINKED"]

func _refresh_diagnostics() -> void:
	var key: Array = [_condition_states(),_snapshot.state,
		_snapshot.acquire_elapsed,_snapshot.acquire_timeout,_snapshot.handshake_seconds,_snapshot.handshake_required]
	if key != _diagnostic_key:
		_diagnostic_key = key
		_diagnostics.queue_redraw()
	var phase: String = _snapshot.transfer
	if phase != _phase_key:
		_phase_key = phase
		_phases.queue_redraw()

func _paint_diagnostics() -> void:
	if _snapshot.is_empty():
		return
	var states := _condition_states()
	var plans: Array = []
	for i in range(5):
		var rect := Rect2(CONDITION_BANK.position+Vector2(float(i)*61,0),Vector2(60,28))
		var plan := Draw.compact_annunciator_plan(rect,["RDY","CARR","NET","ACQ","LINK"][i],palette_id,"accent" if states[i] else "",10,false,false)
		plan.layout.label = (plan.layout.lens as Rect2).grow(-1)
		plan.inks.on = false
		plans.append(plan)
	Draw.draw_compact_annunciator_bank(_diagnostics,plans)
	if _snapshot.state == "ACQUIRING":
		var tracks := [Rect2(18,307,218,7),Rect2(18,329,218,7)]
		var elapsed := [int(_snapshot.acquire_elapsed),int(_snapshot.handshake_seconds)]
		var required := [maxi(1,int(_snapshot.acquire_timeout)),maxi(1,int(_snapshot.handshake_required))]
		for i in range(2):
			var track: Rect2 = tracks[i]
			var caption := "%s %d/%d s" % [["ACQUIRE","VERIFY"][i],elapsed[i],required[i]]
			Draw.draw_centered_label(_diagnostics,Rect2(track.position-Vector2(0,14),Vector2(track.size.x,13)),caption,Palettes.color(palette_id,"text_bright"),10)
			Draw.draw_progress(_diagnostics,track,float(elapsed[i])/float(required[i]),palette_id,required[i])

func _phase_index() -> int:
	return ["TX REQUEST","WAIT REPLY","RX RESPONSE","ACKNOWLEDGED"].find(_phase_key)

func _paint_phases() -> void:
	var plans: Array = []
	for i in range(4):
		var rect := Rect2(float(i)*90,0,88,18)
		var plan := Draw.compact_annunciator_plan(rect,["TX REQ","WAIT","RX REPLY","ACK"][i],palette_id,"accent" if i == _phase_index() else "",9,false,false)
		plan.layout.label = (plan.layout.lens as Rect2).grow(-1)
		plan.inks.on = false
		plans.append(plan)
	Draw.draw_compact_annunciator_bank(_phases,plans)

func _command(caption: String, action: String, value: String = "") -> Dictionary:
	return {"caption":caption,"action":action,"value":value}

func _capture(b: Button) -> void:
	b.set_meta("held",b.get_meta("command",{}).duplicate(true))
	b.set_meta("generation",_generation)

func _release(b: Button) -> void:
	var command: Dictionary = b.get_meta("held",{})
	if b.has_meta("held"):
		b.remove_meta("held")
	if b.disabled or not b.is_visible_in_tree() or command.is_empty() or command != b.get_meta("command",{}) or b.get_meta("generation",-1) != _generation:
		return
	execute_command(command)

func _set_button(b: Button, caption: String, action: String, value: String, enabled: bool) -> void:
	b.text = caption
	b.disabled = not enabled
	b.set_meta("command",_command("",action,value))

func _build_register(panel: Control) -> void:
	_register = Control.new()
	_register.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_child(_register)
	_place(_register,EXCHANGE_FRAME)
	_register.draw.connect(_paint_register)
	_choice_heading = _fixed_label(_register,Rect2(8,2,358,18),"",11,"muted")
	_choice_status = _fixed_label(_register,Rect2(16,30,342,42),"",12,"text_bright")
	for i in range(3):
		var b := _button(_register,Rect2(16,80+float(i)*42,342,34),false)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_choice_rows.append(b)
	_fixed_label(_register,Rect2(16,218,342,24),"ASSIGNMENT DOES NOT RESERVE A PROCESSOR",10,"muted")
	_apply = _button(_register,Rect2(8,260,175,32))
	_cancel = _button(_register,Rect2(191,260,175,32))
	_register.hide()

func _paint_register() -> void:
	_fascia(_register,Rect2(Vector2.ZERO,EXCHANGE_FRAME.size))
	RecessPaint.draw_recess(_register,PREVIEW_SCREEN,palette_id,2.0,true)

func _choices() -> Array[String]:
	var values: Array[String] = []
	if _choice_key == "channel":
		values.assign(_snapshot.get("channels", ["A","B"]))
	elif _choice_key == "rack":
		values.assign(["NET-01","NET-02",""])
	return values

func _name(value: String) -> String:
	if value.is_empty():
		return "UNASSIGNED" if _choice_key == "rack" else "--"
	return ("CH "+value) if _choice_key == "channel" else value

func _preview_valid() -> bool:
	return not _choice_key.is_empty() and not _snapshot.is_empty() and not _snapshot.active and _snapshot.get(_choice_key,"") == _original

func _open_choice(key: String) -> void:
	if _snapshot.is_empty() or _snapshot.active or not _choice_key.is_empty() or key not in ["channel","rack"] or (key == "channel" and not _snapshot.get("legacy_channels",true)):
		return
	_choice_key = key
	_original = str(_snapshot[key])
	_candidate = _original
	_generation += 1
	_update_controls()
	slots_changed.emit()

func cancel_preview() -> bool:
	if _choice_key.is_empty():
		return false
	_choice_key = ""
	_original = ""
	_candidate = ""
	_generation += 1
	_update_controls()
	slots_changed.emit()
	return true

func execute_command(cmd: Dictionary) -> void:
	match cmd.action:
		"choose":
			_open_choice(cmd.value)
		"pick":
			if _preview_valid() and cmd.value in _choices() and cmd.value != _candidate:
				_candidate = cmd.value
				_generation += 1
				_update_controls()
				slots_changed.emit()
		"apply":
			if _preview_valid() and cmd.value == _candidate and _candidate in _choices() and _candidate != _original:
				var key := _choice_key
				var chosen := _candidate
				cancel_preview()
				command_requested.emit(_command("",key,chosen))
		"cancel":
			cancel_preview()
		_:
			if _choice_key.is_empty():
				command_requested.emit(cmd)

func _update_controls() -> void:
	if _snapshot.is_empty():
		return
	var preview := not _choice_key.is_empty()
	_path.set_rack_access(not preview and not _snapshot.active,_generation)
	if _snapshot.get("legacy_channels",true):
		_set_button(_channel_button,RadioControls.channel_caption(_snapshot),"choose","channel",not preview and not _snapshot.active)
	else:
		var next := RadioControls.next_channel(_snapshot)
		_set_button(_channel_button,RadioControls.channel_caption(_snapshot),"channel",next,not preview and not next.is_empty())
	_set_button(_rack_button,_snapshot.rack if not _snapshot.rack.is_empty() else "NO NET","choose","rack",not preview and not _snapshot.active)
	_set_button(_connect_button,"DROP SESSION" if _snapshot.active else "CONNECT","disconnect" if _snapshot.active else "connect","",not preview and (_snapshot.active or _snapshot.can_connect))
	_set_button(_query_button,"QUERY","query","",not preview and _snapshot.can_query)
	var reason := ""
	if _snapshot.active:
		reason = "DROP FIRST TO CHANGE CONFIGURATION"
	elif not _snapshot.can_connect:
		if not _snapshot.hf_ready:
			reason = "RADIO NOT READY"
		elif _snapshot.channel.is_empty():
			reason = "SELECT CHANNEL"
		elif _snapshot.rack.is_empty():
			reason = "ASSIGN PROCESSOR"
		elif not _snapshot.rack_ready:
			reason = "PROCESSOR NOT READY"
		elif not _snapshot.rack_free:
			reason = "PROCESSOR RESERVED ELSEWHERE"
	_inhibitor.text = "APPLY OR CANCEL CONFIGURATION" if preview else reason
	_query_status.text = "FINISH CONFIGURATION" if preview else ("LINK REQUIRED" if _snapshot.state != "LINKED" else ("EXCHANGE IN PROGRESS" if not _snapshot.can_query else ""))
	_normal.modulate.a = 0.0 if preview else 1.0
	# Keep geometry stable, but hide normal controls from input while
	# the right-hand preview owns the same region.
	_normal.visible = not preview
	_register.visible = preview
	if not preview:
		return
	_choice_heading.text = "// CHANNEL SELECT" if _choice_key == "channel" else "// PROCESSOR SELECT"
	_choice_status.text = "CURRENT: "+_name(_original)+"\nPENDING: "+_name(_candidate)
	var choices := _choices()
	for i in range(_choice_rows.size()):
		var b := _choice_rows[i]
		b.visible = i < choices.size()
		if not b.visible:
			continue
		var value := choices[i]
		var caption := _name(value)
		if _choice_key == "rack" and not value.is_empty():
			caption += " / "+str(_rack_conditions.get(value,"--"))
		elif _choice_key == "channel" and value == _snapshot.directory_channel:
			caption += " / "+str(_snapshot.relay_id)+" DIRECTORY"
		if value == _original:
			caption += " *"
		var selected := value == _candidate
		_set_button(b,("> " if selected else "  ")+caption,"pick",value,true)
		var style := _register_style("active_bg" if selected else "background","accent" if selected else "background", true,true)
		if not b.has_theme_stylebox_override("normal") or b.get_theme_stylebox("normal") != style:
			b.add_theme_stylebox_override("normal",style)
	_set_button(_apply,"APPLY","apply",_candidate,_candidate != _original)
	_set_button(_cancel,"CANCEL","cancel","",true)

# Immutable variants are bounded by authored roles and margins.
var _register_styles: Dictionary = {}

func _register_style(fill: String, border: String, vertical: bool = false, horizontal: bool = false) -> StyleBoxFlat:
	var key := [palette_id, fill, border, vertical, horizontal]
	if not _register_styles.has(key):
		var style := Palettes.style(palette_id, fill, border)
		if vertical:
			style.content_margin_top = 2
			style.content_margin_bottom = 2
		if horizontal:
			style.content_margin_left = 3
			style.content_margin_right = 3
		_register_styles[key] = style
	return _register_styles[key]

func _stamp(seconds: int) -> String:
	if seconds < 0:
		return "--"
	return "T+%03d:%02d:%02d" % [floori(float(seconds) / 3600.0), floori(float(seconds % 3600) / 60.0), seconds % 60]

func refresh(snapshot: Dictionary, now: int, rack_conditions: Dictionary = {}, traffic: Dictionary = {}) -> void:
	# A replaced binding cancels held commands, even if it later returns.
	var binding: Array = [snapshot.channel,snapshot.rack,snapshot.active,snapshot.get("channels",[])]
	if _radio_binding != binding:
		_radio_binding = binding.duplicate(true)
		_generation += 1
	_snapshot = snapshot
	_rack_conditions = rack_conditions
	_path.refresh(snapshot)
	_headline.text = "%s / %s     %s" % [radio_id,snapshot.state, snapshot.reason]
	_headline.add_theme_color_override("font_color", Palettes.color(palette_id, "warning" if snapshot.state in ["FAILED", "LOST"] else "text_bright"))
	_config.text = "DIRECTORY %s\nCH %s\n%s %s\nNET %s" % [snapshot.relay_id,snapshot.directory_channel,radio_id.get_slice("-",0),"READY" if snapshot.hf_ready else "NOT READY",str(_rack_conditions.get(snapshot.rack,"UNASSIGNED"))]
	var obs: Dictionary = snapshot.measurement
	var tuned: String = snapshot.channel if not snapshot.channel.is_empty() else "--"
	_signal.text = "CH "+tuned+" / "+("NO CURRENT OBSERVATION" if obs.is_empty() else ("RX CARRIER DETECTED" if obs.carrier else "NO CARRIER DETECTED"))
	var thresholds := Vector2(float(snapshot.carrier_threshold_db),float(snapshot.data_threshold_db))
	_meters.refresh(obs,thresholds)
	var age := "--" if obs.is_empty() else "%d s" % maxi(0,now-int(obs.observed_at))
	var margin := "%+.1f dB" % (float(obs.snr_db)-thresholds.y) if obs.get("carrier",false) else "--"
	_obs_summary.text = "OBS AGE "+age+" / RX MARGIN "+margin
	_threshold_summary.text = "CARR %.0f dB / DATA %.0f dB" % [thresholds.x,thresholds.y]
	_acquisition.visible = snapshot.state != "ACQUIRING"
	_acquisition.text = "LAST VERIFIED "+_stamp(snapshot.last_verified_at)+"\nCAPACITY "+("%d B/s" % int(snapshot.network_rate) if snapshot.state == "LINKED" else "--")
	_refresh_diagnostics()
	var rx_total: String = str(snapshot.response_bytes) if snapshot.response_bytes > 0 else "--"
	_transfer.text = "%s / REQ %06d\nTX %d/%d B    RX %d/%s B" % [snapshot.transfer, snapshot.request_id,
		snapshot.sent_bytes, snapshot.request_bytes, snapshot.received_bytes, rx_total]
	# Response length is unknown before the reply arrives; display progress
	# for the current transfer phase rather than implying total completion.
	_transfer_progress.visible = snapshot.response_bytes > 0 or (snapshot.transfer == "TX REQUEST" and snapshot.request_bytes > 0)
	if snapshot.response_bytes > 0:
		_transfer_progress.max_value = snapshot.response_bytes
		_transfer_progress.value = snapshot.received_bytes
	elif snapshot.transfer == "WAIT REPLY":
		_transfer_progress.max_value = 1
		_transfer_progress.value = 0
	else:
		_transfer_progress.max_value = maxi(1, snapshot.request_bytes)
		_transfer_progress.value = snapshot.sent_bytes
	var interval: Dictionary = traffic.get("uplinks",{}).get(radio_id,{})
	_traffic.text = "LAST INTERVAL / --\nNATIVE TX -- / RX --\nROUTED TX -- / RX --"
	if int(traffic.get("interval_end",-1)) >= 0 and not snapshot.rack.is_empty() and interval.get("rack","") == snapshot.rack:
		_traffic.text = "LAST INTERVAL / %s\nNATIVE TX %d B / RX %d B\nROUTED TX %d B / RX %d B" % [_stamp(int(traffic.interval_end)),int(interval.get("native_tx",0)),int(interval.get("native_rx",0)),int(interval.get("routed_tx",0)),int(interval.get("routed_rx",0))]
	var report: Dictionary = snapshot.last_report
	if report.is_empty():
		_report_source.text = ""
		_report_header.text = "RECEIVED REPORT / NONE"
		_report.text = "NO ACKNOWLEDGED STATUS REPORT"
	else:
		_report_header.text = "LAST REPORT / %s / AGE %d s" % [report.source, maxi(0, now - int(report.received_at))]
		_report_source.text = "CURRENT TARGET" if report.source == snapshot.relay_id else "RETAINED / DIFFERENT TARGET"
		_report.text = "%s\n\n%d B / ISSUED %s\nRECEIVED %s" % [report.text,report.bytes,_stamp(report.issued_at),_stamp(report.received_at)]
	if not _choice_key.is_empty() and not _preview_valid():
		cancel_preview()
	_update_controls()

func command_context() -> Array:
	return [radio_id,_generation,_choice_key, _original, _snapshot.get("channel", ""), _snapshot.get("rack", "")]

func command_slots() -> Dictionary:
	var slots := {}
	if _snapshot.is_empty():
		return slots
	if not _choice_key.is_empty():
		var choices := _choices()
		for i in range(choices.size()):
			slots[i] = _command(_name(choices[i]),"pick",choices[i])
		if _candidate != _original:
			slots[3] = _command("APPLY","apply",_candidate)
		slots[7] = _command("CANCEL","cancel")
		return slots
	if not _snapshot.active:
		if _snapshot.get("legacy_channels", true):
			slots[0] = {"caption": "CH A" if _snapshot.channel != "A" else "CH B",
				"action": "channel", "value": "A" if _snapshot.channel != "A" else "B"}
		else:
			var next := RadioControls.next_channel(_snapshot)
			if not next.is_empty():
				slots[0] = _command("NEXT CH", "channel", next)
		slots[1] = {"caption": "NET-01" if _snapshot.rack != "NET-01" else "NET-02",
			"action": "rack", "value": "NET-01" if _snapshot.rack != "NET-01" else "NET-02"}
	if not _snapshot.active and not _snapshot.rack.is_empty():
		slots[4] = _command("UNASSIGN","rack","")
	if _snapshot.can_connect:
		slots[2] = {"caption": "CONNECT", "action": "connect", "value": ""}
	elif _snapshot.active:
		slots[2] = {"caption": "DROP", "action": "disconnect", "value": ""}
	if _snapshot.can_query:
		slots[3] = {"caption": "QUERY", "action": "query", "value": ""}
	return slots

func show_result(result: Dictionary) -> void:
	_result.text = result.message
	_result.add_theme_color_override("font_color", Palettes.color(palette_id, "accent" if result.accepted else "warning"))
