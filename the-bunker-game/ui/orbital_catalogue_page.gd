extends VBoxContainer
## Station-known orbital catalogue, independent of receiver readiness.
signal selection_changed
signal assignment_requested(terminal: String, target: String)
signal overview_requested
signal control_requested(terminal: String)
signal data_requested(terminal: String)
const Palettes = preload("res://ui/palettes.gd")
const CommandButton = preload("res://ui/command_button.gd")
const PAGE_SIZE := 12
const Recess = preload("res://ui/instrumentation/recessed_screen.gd")
const CANVAS := Vector2(960,450)
var vhf_available := true
var _holder: Control
var _face: Control
var _header_status: Label
signal antenna_requested(terminal: String)

# Keep the existing held-binding CommandButton contract; only its
# visible skin is the shared compact instrument cap.
class BoundCap extends "res://ui/command_button.gd":
	const Draw = preload("res://ui/instrumentation/instrument_draw.gd")
	const P = preload("res://ui/palettes.gd")
	var palette_id := "amber"
	var indicator_on := false
	var lamp := false
	func _ready() -> void:
		for mode in ["normal","hover","pressed","hover_pressed","disabled","focus"]:
			add_theme_stylebox_override(mode,StyleBoxEmpty.new())
		for role in ["font_color","font_hover_color","font_pressed_color","font_hover_pressed_color","font_disabled_color","font_focus_color"]:
			add_theme_color_override(role,Color.TRANSPARENT)
		item_rect_changed.connect(queue_redraw)
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)
		button_down.connect(queue_redraw)
		button_up.connect(queue_redraw)
	func _draw() -> void:
		var plan := Draw.compact_button_plan(Rect2(Vector2.ZERO,size),text,palette_id,P.technical_font(),get_theme_font_size("font_size"),int(get_draw_mode()),lamp,indicator_on,has_focus())
		if not plan.is_empty():
			Draw.draw_compact_bank(self,[plan],P.technical_font(),true)

class Forecast extends Control:
	const Colors = preload("res://ui/palettes.gd")
	var palette := "amber"
	var now := 0
	var windows: Array = []
	func _draw() -> void:
		var ink := Colors.color(palette, "accent")
		var border := Colors.color(palette, "border")
		var muted := Colors.color(palette, "muted")
		var width := maxf(1.0, size.x - 12.0)
		var track_height := maxf(19.0, size.y - 25.0)
		var track := Rect2(6, 9, width, track_height)
		draw_rect(track, border, false)
		for i in range(7):
			var x := 6.0 + width * float(i) / 6.0
			draw_line(Vector2(x, 8), Vector2(x, track.end.y + 3.0), border)
			draw_string(get_theme_default_font(), Vector2(clampf(x - 8.0, 0.0, maxf(0.0, size.x - 25.0)), size.y - 1.0), "%dh" % (i * 2), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, muted)
		for window in windows:
			var x := 6.0 + width * float(int(window.start) - now) / 43200.0
			var length := width * float(int(window.end) - int(window.start)) / 43200.0
			draw_rect(Rect2(x, 12, maxf(1.0, length), track_height - 6.0), ink)

var selected_id := ""
var terminal_id := "SAT-01"
var _page := 0
var _palette: String
var _ids: Array[String] = []
var _predictions: Dictionary = {}
var _units: Dictionary = {}
var _pair: Dictionary = {}
var _long_range := false
var _revision := 0
var _now := 0
var _record_provider: Callable
var _rows: Array[CommandButton] = []
var _page_label: Label
var _title: Label
var _record_scroll: ScrollContainer
var _detail: Label
var _contact: Label
var _forecast: Forecast
var _result: Label
var _assignments: Dictionary = {}
var _nav_buttons: Dictionary = {}
var _prev: CommandButton
var _next: CommandButton

func _init(palette: String, initial: String, terminal: String = "SAT-01") -> void:
	_palette = palette
	selected_id = initial
	terminal_id = terminal if terminal in ["SAT-01", "SAT-02"] else "SAT-01"

func _label(parent: Control, caption: String, font_size: int, role: String = "text") -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Palettes.color(_palette, role))
	parent.add_child(label)
	return label

func _place(node: Control, rect: Rect2) -> void:
	node.position = rect.position
	node.size = rect.size

func _fixed_label(parent: Control, rect: Rect2, caption: String, fs: int, role: String = "text") -> Label:
	var label := _label(parent,caption,fs,role)
	label.add_theme_font_override("font",Palettes.technical_font())
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.clip_text = true
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_place(label,rect)
	return label

func _button(parent: Control, caption: String, rect: Rect2, tactile: bool = true) -> CommandButton:
	var button: CommandButton = BoundCap.new() if tactile else CommandButton.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.clip_text = true
	button.add_theme_font_size_override("font_size",11)
	parent.add_child(button)
	if button is BoundCap:
		button.palette_id = _palette
	else:
		for role in ["normal","hover","pressed","disabled"]:
			var idle: bool = role in ["normal","disabled"]
			button.add_theme_stylebox_override(role,_register_style("background" if idle else "panel_alt","background" if idle else "border",true,true))
	_place(button,rect)
	return button

func _request_control() -> void:
	control_requested.emit(terminal_id)

func _request_data() -> void:
	data_requested.emit(terminal_id)

func _select_terminal(terminal: String) -> void:
	if terminal not in ["SAT-01", "SAT-02"] or terminal == terminal_id:
		return
	terminal_id = terminal
	_update_navigation()
	_update()
	selection_changed.emit()

func _update_navigation() -> void:
	for id in ["SAT-01", "SAT-02"]:
		var button: CommandButton = _nav_buttons[id]
		button.disabled = id == terminal_id
		(button as BoundCap).lamp = button.disabled
		(button as BoundCap).indicator_on = button.disabled
		button.queue_redraw()
		button.set_command_binding([] if button.disabled else ["terminal", id])
	_nav_buttons["satellite"].set_command_binding(["control", terminal_id])
	_nav_buttons["satellite_data"].set_command_binding(["data", terminal_id])
	_header_status.text = terminal_id+" / KNOWN ORBITAL DIRECTORY"
	for id in ["HF-01","VHF-01"]:
		var button: CommandButton = _nav_buttons[id]
		button.set_command_binding([] if button.disabled else ["antenna",id,terminal_id])


func _request_antenna(id: String) -> void:
	antenna_requested.emit(id)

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
	_fixed_label(_face,Rect2(12,6,452,20),"ORBITAL CATALOGUE",16,"text_bright")
	_header_status = _fixed_label(_face,Rect2(12,26,452,14),"",10,"muted")
	var items := [["SAT CTRL","satellite"],["SAT DATA","satellite_data"],["SAT-01","SAT-01"],["SAT-02","SAT-02"],["HF-01","HF-01"],["VHF-01","VHF-01"]]
	for i in range(items.size()):
		var item: Array = items[i]
		var button := _button(_face,item[0],Rect2(472+float(i)*80,9,76,28))
		_nav_buttons[item[1]] = button
		if i >= 4:
			button.disabled = item[1] == "VHF-01" and not vhf_available
			button.command_pressed.connect(_request_antenna.bind(item[1]))
		elif i >= 2:
			button.command_pressed.connect(_select_terminal.bind(item[1]))
	_nav_buttons["satellite"].command_pressed.connect(_request_control)
	_nav_buttons["satellite_data"].command_pressed.connect(_request_data)
	_update_navigation()
	_fixed_label(_face,Rect2(12,49,388,18),"KNOWN ORBITAL OBJECTS",11,"muted")
	_fixed_label(_face,Rect2(18,73,376,16),"DESIGNATION / PREDICTED CONTACT",10,"muted")
	for i in range(PAGE_SIZE):
		var row := _button(_face,"",Rect2(18,91+float(i)*22,376,22),false)
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.command_pressed.connect(_select_row.bind(i))
		_rows.append(row)
	_prev = _button(_face,"PREV",Rect2(12,370,102,28))
	_prev.command_pressed.connect(change_page.bind(-1))
	_page_label = _fixed_label(_face,Rect2(118,370,176,28),"--",11,"muted")
	_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_next = _button(_face,"NEXT",Rect2(298,370,102,28))
	_next.command_pressed.connect(change_page.bind(1))
	_title = _fixed_label(_face,Rect2(422,49,526,18),"OBJECT RECORD",11,"muted")
	_record_scroll = ScrollContainer.new()
	_record_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_face.add_child(_record_scroll)
	_place(_record_scroll,Rect2(428,76,514,146))
	_detail = _label(_record_scroll,"",12)
	_detail.add_theme_font_override("font",Palettes.technical_font())
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_fixed_label(_face,Rect2(422,232,526,16),"LOCAL PREDICTION / NEXT 12 H",11,"muted")
	_contact = _fixed_label(_face,Rect2(428,257,514,18),"",12,"text_bright")
	_forecast = Forecast.new()
	_forecast.palette = _palette
	_face.add_child(_forecast)
	_place(_forecast,Rect2(428,279,514,84))
	for i in range(2):
		var terminal: String = ["SAT-01","SAT-02"][i]
		var button := _button(_face,"ASSIGN "+terminal,Rect2(422+float(i)*266,370,260,28))
		button.command_pressed.connect(assign.bind(terminal))
		_assignments[terminal] = button
	_result = _fixed_label(_face,Rect2(11,419,938,20),"KNOWN DIRECTORY / PREDICTIONS, NOT RF OBSERVATIONS",11,"muted")
	_result.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

func _fit() -> void:
	var factor := maxf(0.001,minf(_holder.size.x/CANVAS.x,_holder.size.y/CANVAS.y))
	_face.scale = Vector2.ONE*factor
	_face.position = ((_holder.size-CANVAS*factor)*0.5).round()

func _paint_face() -> void:
	for rect in [Rect2(4,4,952,38),Rect2(4,47,404,359),Rect2(414,47,542,359)]:
		_face.draw_rect(rect,Recess.fascia_ink(_palette))
		_face.draw_rect(rect,Palettes.color(_palette,"border"),false)
	for rect in [Rect2(12,69,388,294),Rect2(422,69,526,159),Rect2(422,251,526,116)]:
		Recess.draw_recess(_face,rect,_palette,2.0,true)
	Recess.draw_recess(_face,Rect2(4,412,952,34),_palette,1.0)

func refresh(snapshot: Dictionary, revision: int, now: int, provider: Callable) -> void:
	_now = now
	_revision = revision
	_record_provider = provider
	_units = snapshot.units
	_pair = snapshot.get("long_range", {})
	_long_range = _pair.get("mode", "STANDARD") == "LONG RANGE"
	var previous := _ids.duplicate()
	_ids.clear()
	_predictions.clear()
	for contact in snapshot.predictions:
		_ids.append(String(contact.id))
		_predictions[contact.id] = contact
	_ids.sort()
	if selected_id not in _ids:
		selected_id = _ids[0] if not _ids.is_empty() else ""
	if previous != _ids:
		_page = floori(float(maxi(0, _ids.find(selected_id))) / PAGE_SIZE)
	_update()

func _duration(seconds: int) -> String:
	return "%02d:%02d" % [floori(float(seconds) / 60.0), seconds % 60]

func _page_count() -> int:
	return maxi(1, ceili(float(_ids.size()) / PAGE_SIZE))

func _select_row(index: int) -> void:
	var absolute := _page * PAGE_SIZE + index
	if absolute < _ids.size():
		select_id(_ids[absolute])

func select_id(id: String) -> void:
	if id not in _ids:
		return
	if selected_id != id:
		_record_scroll.scroll_vertical = 0
	selected_id = id
	_page = floori(float(_ids.find(id)) / PAGE_SIZE)
	_update()
	selection_changed.emit()

func move_selection(direction: int) -> void:
	if not _ids.is_empty():
		select_id(_ids[clampi(_ids.find(selected_id) + direction, 0, _ids.size() - 1)])

func change_page(direction: int) -> void:
	var next := clampi(_page + direction, 0, _page_count() - 1)
	if next == _page:
		return
	_page = next
	select_id(_ids[_page * PAGE_SIZE])

func assignment_binding(terminal: String) -> Array:
	var unit: Dictionary = _units.get(terminal, {})
	var shared: bool = _long_range
	var session: Dictionary = _pair.get("data", {}) if shared else unit.get("data", {})
	if selected_id.is_empty() or bool(_predictions.get(selected_id, {}).get("long_range", false)) != shared or unit.is_empty() or (shared and terminal != terminal_id) or unit.track_requested or session.get("active", false) or unit.target == selected_id:
		return []
	return [selected_id, terminal, unit.target, _revision, shared]

func assign(terminal: String) -> void:
	if not assignment_binding(terminal).is_empty():
		assignment_requested.emit(terminal, selected_id)

func show_result(result: Dictionary) -> void:
	_result.text = result.message
	_result.add_theme_color_override("font_color", Palettes.color(_palette, "accent" if result.accepted else "warning"))

# Immutable variants are bounded by authored roles and margins.
var _register_styles: Dictionary = {}

func _register_style(fill: String, border: String, vertical: bool = false, horizontal: bool = false) -> StyleBoxFlat:
	var key := [_palette, fill, border, vertical, horizontal]
	if not _register_styles.has(key):
		var style := Palettes.style(_palette, fill, border)
		if vertical:
			style.content_margin_top = 2
			style.content_margin_bottom = 2
		if horizontal:
			style.content_margin_left = 3
			style.content_margin_right = 3
		_register_styles[key] = style
	return _register_styles[key]

func _update() -> void:
	for i in range(_rows.size()):
		var row := _rows[i]
		var index := _page * PAGE_SIZE + i
		var id: String = _ids[index] if index < _ids.size() else ""
		var contact: Dictionary = _predictions.get(id, {})
		row.disabled = id.is_empty()
		row.set_command_binding([] if id.is_empty() else [id, _revision])
		row.text = "--" if id.is_empty() else "%s %-9s  %s %s" % [">" if id == selected_id else " ", id, "LOS" if contact.visible else "AOS", _duration(contact.seconds_remaining if contact.visible else contact.seconds_to_start)]
		var style := _register_style("active_bg" if id == selected_id and not id.is_empty() else "background", "accent" if id == selected_id and not id.is_empty() else "background", true,true)
		if not row.has_theme_stylebox_override("normal") or row.get_theme_stylebox("normal") != style:
			row.add_theme_stylebox_override("normal", style)
	_page_label.text = "%02d/%02d  · %d KNOWN" % [_page + 1, _page_count(), _ids.size()]
	_prev.disabled = _page == 0
	_next.disabled = _page + 1 >= _page_count()
	_prev.set_command_binding([] if _prev.disabled else [_page, -1, _revision])
	_next.set_command_binding([] if _next.disabled else [_page, 1, _revision])
	var record: Dictionary = _record_provider.call(selected_id, _now) if _record_provider.is_valid() else {}
	_title.text = "// OBJECT RECORD / " + (selected_id if not selected_id.is_empty() else "--")
	_detail.text = "NO ORBITAL ELEMENT RECORD" if record.is_empty() else ("CLASS        %s\nMEAN ALT     %.0f km\nPERIOD       %.2f min\nINCLINATION  %.2f°\nECCENTRICITY %.5f\nRAAN / ARG   %.1f° / %.1f°\nKNOWN SITES  %s" % [record["class"], record.altitude_km, record.period_seconds / 60.0, record.inclination, record.eccentricity, record.raan, record.periapsis, ", ".join(PackedStringArray(record.sites))])
	if not record.get("peers", []).is_empty():
		_detail.text += "\nCROSSLINKS   " + ", ".join(PackedStringArray(record.peers))
	var prediction: Dictionary = _predictions.get(selected_id, {})
	_contact.text = "NO PREDICTION" if prediction.is_empty() else ("PRED %s IN %s" % ["LOS" if prediction.visible else "AOS", _duration(prediction.seconds_remaining if prediction.visible else prediction.seconds_to_start)])
	_forecast.now = _now
	_forecast.windows = record.get("windows", [])
	_forecast.queue_redraw()
	for terminal in _assignments:
		var button: CommandButton = _assignments[terminal]
		var unit: Dictionary = _units.get(terminal, {})
		var binding := assignment_binding(terminal)
		button.visible = not _long_range or terminal == terminal_id
		button.disabled = binding.is_empty()
		button.set_command_binding(binding)
		var session: Dictionary = _pair.get("data", {}) if _long_range else unit.get("data", {})
		var incompatible := bool(prediction.get("long_range", false)) != _long_range
		var caption := "PAIR" if _long_range else String(terminal)
		button.text = caption + (" / STANDARD TARGET" if incompatible and _long_range else (" / LONG RANGE" if incompatible else (" / DROP FIRST" if session.get("active", false) else (" / HOLD FIRST" if unit.get("track_requested", false) else (" / CURRENT" if unit.get("target", "") == selected_id else " / ASSIGN")))))

func command_slots() -> Dictionary:
	var slots := {}
	var index := _ids.find(selected_id)
	if index > 0:
		slots[0] = {"caption": "PREV", "action": "move", "value": -1, "binding": [selected_id, _revision]}
	if index >= 0 and index + 1 < _ids.size():
		slots[1] = {"caption": "NEXT", "action": "move", "value": 1, "binding": [selected_id, _revision]}
	if _page > 0:
		slots[2] = {"caption": "PREV PG", "action": "page", "value": -1, "binding": [_page, _revision]}
	if _page + 1 < _page_count():
		slots[3] = {"caption": "NEXT PG", "action": "page", "value": 1, "binding": [_page, _revision]}
	for i in range(2):
		var terminal := "SAT-0%d" % (i + 1)
		var binding := assignment_binding(terminal)
		if not binding.is_empty():
			slots[4 + i] = {"caption": "SET PAIR" if _long_range else "SET " + terminal, "action": "assign", "value": terminal, "binding": binding}
	return slots

func execute_command(command: Dictionary) -> void:
	match command.action:
		"move":
			move_selection(int(command.value))
		"page":
			change_page(int(command.value))
		"assign":
			if command.binding == assignment_binding(command.value):
				assign(command.value)
