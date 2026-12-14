extends VBoxContainer
## Two views of one synthetic inventory. No session, transport, archive or save.
const P = preload("res://ui/palettes.gd")
const Cap = preload("res://ui/instrumentation/compact_instrument_button.gd")
const Recess = preload("res://ui/instrumentation/recessed_screen.gd")
const Bank = preload("res://workshops/software_bank.gd")
const SIZE := Vector2(970, 468)
const RELAY = preload("res://assets/illustrations/network_relay.svg")
const MERIDIAN = preload("res://assets/illustrations/network_meridian.svg")
const DISH = preload("res://assets/illustrations/comms_satellite.svg")
const MESSAGE = preload("res://assets/illustrations/data_message.svg")
const HF = preload("res://assets/illustrations/comms_hf.svg")
const SERVICE = preload("res://assets/illustrations/logistics_service.svg")
const RACK = preload("res://assets/illustrations/comms_processor.svg")

enum Item { CHANNEL, SERVO, RADIO, DISPATCH, DECODER, SIGNAL, WEATHER, ROUTE, LOGGER, TRACK,
	BEACON, ROSTER, LOGGER_WX, SYNC, SCHEDULE, HOUSE, RECORDS, WIND }
enum View { INSPECT, RECORD, CONFIRM, TOOL, FILES, KEYS }
enum Group { UPLOAD, STATION, TOOL }
# Stable IDs double as cassette numbers. Pages and filtered rows map back
# to them, so selection, the lift and upload memory never follow a row number.
const DATA := [
	{ "title":"Relay channel bank", "short_name":"Relay channels", "code":"RCB", "rev":"3.2", "source":"RLY-04",
	  "effect":"Enables military HF channels on R-series relays.", "note":"Station addresses must be acquired separately.", "unit":"R-SERIES RELAY" },
	{ "title":"Dish servo control", "short_name":"Dish servo", "code":"DSC", "rev":"2.1", "source":"LOG-01",
	  "effect":"Updates tracking on SAT-series drives.", "note":"The drive must be idle during service.", "unit":"DISH DRIVE" },
	{ "title":"HF transceiver control", "short_name":"HF control", "code":"HFC", "rev":"1.8", "source":"RLY-01",
	  "effect":"Restores tuning and link control for HF-01.", "note":"The antenna requires a separate power supply.", "unit":"HF-01" },
	{ "title":"Service dispatch", "short_name":"Dispatch", "code":"SVC", "rev":"4.0", "source":"LOG-01",
	  "effect":"Restores inspection and repair drone dispatch.", "note":"The service center must be powered.", "unit":"SERVICE" },
	{ "title":"Record decoder", "short_name":"Decoder", "code":"DEC", "rev":"2.7", "source":"RES-01",
	  "effect":"Decodes sealed messages using a local key.", "note":"The original stays in ARCHIVE.", "unit":"DATA" },
	{ "title":"Signal analysis", "short_name":"Signal analysis", "code":"SIG", "rev":"1.3", "source":"OBS-01",
	  "effect":"Compares recorded signals for repeated patterns.", "note":"Requires a retained signal recording.", "unit":"DATA" },
	{ "title":"Weather station telemetry", "short_name":"WX telemetry", "code":"WXT", "rev":"1.4", "source":"WX-01",
	  "effect":"Adds pressure reports to weather stations.", "note":"Requires a compatible remote sensor.", "unit":"WEATHER STATION" },
	{ "title":"Relay forwarding service", "short_name":"Forwarding", "code":"FWD", "rev":"2.3", "source":"RLY-01",
	  "effect":"Restores forwarding on compatible relays.", "note":"The remote radio must be operational.", "unit":"R-SERIES RELAY" },
	{ "title":"Observation recorder", "short_name":"Recorder", "code":"OBS", "rev":"1.5", "source":"OBS-01",
	  "effect":"Enables remote observation logging.", "note":"Requires a compatible observatory.", "unit":"OBSERVATORY" },
	{ "title":"Satellite acquisition", "short_name":"Acquisition", "code":"ACQ", "rev":"2.0", "source":"RLY-04",
	  "effect":"Restores satellite acquisition controls.", "note":"Requires a working dish drive.", "unit":"SAT-01" },
	{ "title":"Timing beacon", "short_name":"Timing beacon", "code":"TIM", "rev":"1.2", "source":"RLY-03",
	  "effect":"Provides time marks for remote instruments.", "note":"Requires a relay clock.", "unit":"RELAY" },
	{ "title":"Contact directory", "short_name":"Directory", "code":"DIR", "rev":"4.1", "source":"GTE-01",
	  "effect":"Updates the remote station directory.", "note":"Retains locally entered call signs.", "unit":"GATEWAY" },
	{ "title":"Weather recorder", "short_name":"Weather log", "code":"WXL", "rev":"2.1", "source":"WX-01",
	  "effect":"Records daily pressure and wind measurements.", "note":"Requires a remote logger.", "unit":"WEATHER STATION" },
	{ "title":"Clock synchronization", "short_name":"Clock sync", "code":"SYN", "rev":"1.7", "source":"RLY-04",
	  "effect":"Aligns remote logs to station time.", "note":"Requires a timing beacon.", "unit":"OBSERVATORY" },
	{ "title":"Observation schedule", "short_name":"Survey schedule", "code":"SCH", "rev":"1.1", "source":"OBS-01",
	  "effect":"Updates the winter observation schedule.", "note":"Existing observations are retained.", "unit":"OBSERVATORY" },
	{ "title":"Housekeeping reports", "short_name":"Status reports", "code":"HSK", "rev":"2.4", "source":"RES-01",
	  "effect":"Adds routine equipment status reports.", "note":"Requires a compatible service terminal.", "unit":"RESEARCH STATION" },
	{ "title":"Archive index", "short_name":"Archive index", "code":"IDX", "rev":"2.0", "source":"RES-01",
	  "effect":"Indexes local survey records at remote sites.", "note":"Existing records are retained.", "unit":"RESEARCH STATION" },
	{ "title":"Anemometer control", "short_name":"Wind control", "code":"WND", "rev":"1.6", "source":"WX-01",
	  "effect":"Enables remote wind instrument calibration.", "note":"Requires a compatible weather mast.", "unit":"WEATHER STATION" }
]
const SHELVES := [
	[Item.CHANNEL, Item.WEATHER, Item.ROUTE, Item.LOGGER, Item.BEACON, Item.ROSTER,
	 Item.LOGGER_WX, Item.SYNC, Item.SCHEDULE, Item.HOUSE, Item.RECORDS, Item.WIND],
	[Item.SERVO, Item.RADIO, Item.DISPATCH, Item.TRACK],
	[Item.DECODER, Item.SIGNAL]
]
const FILTERS := ["ALL", "UPLOADS", "STATION", "TOOLS"]
const FILES := ["South traverse / 12", "Weather log / 07"]
const KEYS := ["Winter rotation", "Survey section"]
const OUTPUT := ["Fifth relay still on the old channel bank.", "Clear weather expected after noon."]
const DRIVES := ["SAT-01", "SAT-02"]
const INITIAL := ["1.9", "2.1"]
const INITIAL_INSTALLS := [Item.DISPATCH, Item.DECODER, Item.TRACK]

var palette_id := "phosphor"
var mechanical := true
var staged := -1
var remembered: Array[int] = [Item.CHANNEL, Item.SERVO, Item.DECODER]
var register_page := 0
var selected: int = Item.CHANNEL
var last_click := -1
var double_open := -1
var view := View.INSPECT
var filter_index := 0
var target := 0
var revisions := INITIAL.duplicate(true)
var installed := INITIAL_INSTALLS.duplicate()
var record := 0
var key := 0
var decoded := [false, false]
var receipt := ""
var holder := Control.new()
var sample := Control.new()
var bank := Bank.new()
var variants: Array[Button] = []
var replay := Button.new()
var controls := {}

func _ready() -> void:
	var toolbar := HBoxContainer.new()
	add_child(toolbar)
	for title in ["A / REGISTER", "B / CASSETTE BANK / BASELINE"]:
		var button := Button.new()
		button.text = title
		button.toggle_mode = true
		button.pressed.connect(_compare.bind(not variants.is_empty()))
		variants.append(button)
		toolbar.add_child(button)
	var note := Label.new()
	note.text = "WORKSHOP ONLY   /   SYNTHETIC DATA"
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.add_theme_font_size_override("font_size", 11)
	note.size_flags_horizontal = SIZE_EXPAND_FILL
	toolbar.add_child(note)
	replay.text = "REPLAY DOWNLOAD"
	replay.pressed.connect(_replay)
	toolbar.add_child(replay)
	var reset := Button.new()
	reset.text = "RESET"
	reset.pressed.connect(_reset)
	toolbar.add_child(reset)
	for child in toolbar.get_children():
		if child is Button:
			child.add_theme_font_size_override("font_size", 12)
	holder.custom_minimum_size.y = SIZE.y
	holder.clip_contents = true
	add_child(holder)
	sample.size = SIZE
	sample.draw.connect(_paint)
	holder.add_child(sample)
	bank.position = Vector2(0, 44)
	bank.size = Vector2(360, 424)
	bank.mouse_filter = MOUSE_FILTER_IGNORE
	sample.add_child(bank)
	bank.staged.connect(_staged)
	bank.parked.connect(_refresh)
	holder.resized.connect(_fit)
	visibility_changed.connect(_refresh)
	_fit()
	_refresh()

func _fit() -> void:
	var factor := minf(1.0, holder.size.x / SIZE.x)
	sample.scale = Vector2.ONE * factor
	sample.position.x = floorf((holder.size.x - SIZE.x * factor) / 2.0)

func set_palette(id: String) -> void:
	palette_id = id
	_refresh()

func _compare(use_bank: bool) -> void:
	last_click = -1
	mechanical = use_bank
	_refresh()

func _replay() -> void:
	if mechanical and is_visible_in_tree() and bank.moving < 0:
		_reveal(selected)
		_refresh()
		bank.play(selected,false)
		_refresh()

func _staged(item: int) -> void:
	staged = item
	_refresh()

func _reset() -> void:
	last_click = -1
	bank.stop()
	staged = -1
	selected = Item.CHANNEL
	filter_index = 0
	register_page = 0
	for i in SHELVES.size():
		remembered[i] = SHELVES[i][0]
	target = 0
	revisions = INITIAL.duplicate()
	installed = INITIAL_INSTALLS.duplicate()
	record = 0
	key = 0
	decoded = [false, false]
	view = View.INSPECT
	receipt = ""
	_refresh()

func _group(item: int) -> int:
	for row in SHELVES.size():
		if item in SHELVES[row]:
			return row
	return -1

# Selection never lights a bay. A multi-drive package can be partially installed.
func _lamp_level(item: int) -> float:
	if item == Item.SERVO:
		return float(revisions.count(DATA[item].rev)) / DRIVES.size()
	return 1.0 if item == staged or item in installed else 0.0

func _status(item: int) -> String:
	if _group(item) == Group.UPLOAD:
		if staged == item:
			return "STAGED"
		return "READING" if bank.reading and bank.moving == item else "AVAILABLE"
	if item == Item.SERVO:
		return "%d/%d CURRENT" % [revisions.count(DATA[item].rev),DRIVES.size()]
	if item not in installed:
		return "STORED"
	if item == Item.RADIO:
		return "INSTALLED / OFF"
	return "READY" if _group(item) == Group.TOOL else "INSTALLED"

func _reveal(item: int) -> void:
	var row := _group(item)
	remembered[row] = item
	if filter_index != 0 and filter_index != row+1:
		filter_index = 0
	register_page = floori(_filtered().find(item)/6.0)

func _filtered() -> Array:
	return range(DATA.size()) if filter_index == 0 else SHELVES[filter_index-1]

func _page_items() -> Array:
	return _filtered().slice(register_page*6,register_page*6+6)

func _pick(item: int) -> void:
	selected = item
	_reveal(item)
	view = View.INSPECT

func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		if view != View.INSPECT:
			_command("back")
			get_viewport().set_input_as_handled()

# Use the same release as ordinary selection. A double-click cannot install,
# flash or stage a package, or launch a tool at a reused screen position.
func _bay_input(event: InputEvent, item: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		double_open = item if event.double_click and last_click == item else -1

func _command(action: String, index: int = -1) -> void:
	var launch := action == "select" and double_open == index and last_click == index
	double_open = -1
	last_click = index if action == "select" else -1
	receipt = ""
	match action:
		"filter":
			filter_index = index
			_pick(selected if selected in _filtered() else _filtered()[0])
		"page":
			_pick(_filtered()[(register_page+(1 if index else -1))*6])
		"category":
			_pick(remembered[index])
		"bank_page":
			var items: Array = SHELVES[_group(selected)]
			var offset := (bank.page + (1 if index else -1))*Bank.PAGE_SIZE
			if offset >= 0 and offset < items.size():
				_pick(items[offset])
		"select":
			_pick(index)
			if launch and index in installed and _group(index) == Group.TOOL:
				view = View.TOOL
		"memory", "memory_link":
			if staged >= 0:
				_pick(staged)
			elif bank.reading:
				_pick(bank.moving)
		"stage":
			if _group(selected) != Group.UPLOAD or bank.moving >= 0 or staged >= 0:
				return
			if mechanical:
				bank.play(selected,true)
			else:
				staged = selected
		"clear":
			staged = -1
		"target":
			target = index
		"archive", "record":
			view = View.RECORD
		"software":
			view = View.INSPECT
		"back":
			view = View.TOOL if view in [View.FILES, View.KEYS] else View.INSPECT
		"install":
			if selected in installed or selected == Item.SERVO or _group(selected) == Group.UPLOAD:
				return
			installed.append(selected)
			receipt = "Installed on Meridian. " + ("HF-01 still needs power." if selected == Item.RADIO else "Package retained.")
		"review":
			view = View.CONFIRM
		"commit":
			if view != View.CONFIRM:
				return
			view = View.INSPECT
			if selected == Item.SERVO:
				revisions[target] = DATA[selected].rev
				receipt = "Drive restarted. Firmware revision verified."
			else:
				installed.erase(selected)
				receipt = "Uninstalled from Meridian. Archive package retained."
		"open":
			if selected in installed and _group(selected) == Group.TOOL:
				view = View.TOOL
		"files":
			view = View.FILES
		"keys":
			view = View.KEYS
		"choose":
			if view == View.FILES:
				record = index
			else:
				key = index
			view = View.TOOL
		"decode":
			if record == key:
				decoded[record] = true
				receipt = "Decoded. Copy linked to the original message."
			else:
				receipt = "Key rejected. Original message unchanged."
		"analyse":
			receipt = "Repeating carrier detected in both recordings."
	_refresh()

# Keep the mechanical caps on the fascia. The inspector uses flat commands
# on the display, with a solid primary action and a quiet secondary strip.
func _style_command(button: Button, primary: bool) -> void:
	for mode in ["normal","hover","pressed","disabled"]:
		var hot: bool = mode == "hover" or mode == "pressed"
		var solid: bool = primary and mode != "disabled"
		var style := StyleBoxFlat.new()
		style.bg_color = _ink("panel_alt")
		var text_role := "text"
		if solid:
			style.bg_color = _ink("text_bright" if hot else "accent")
			text_role = "background"
		elif hot:
			style.bg_color = _ink("active_bg")
			text_role = "text_bright"
		elif mode == "disabled":
			style.bg_color = _ink("panel")
			text_role = "muted"
		if mode == "pressed":
			style.bg_color = _ink("border_bright")
			text_role = "background"
		button.add_theme_stylebox_override(mode,style)
		button.add_theme_color_override("font_color" if mode == "normal" else "font_"+mode+"_color",_ink(text_role))

func _button(action: String, rect: Rect2, label: String = "", index: int = -1, enabled: bool = true, lit: bool = false) -> void:
	var id := action if index < 0 else "%s_%d" % [action,index]
	var button: Button = controls.get(id)
	if button == null:
		button = Cap.new() if action in ["archive","software"] else Button.new()
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", 12)
		button.add_theme_font_override("font",P.technical_font())
		button.pressed.connect(_command.bind(action, index))
		if action == "select":
			button.gui_input.connect(_bay_input.bind(index))
		if label.is_empty():
			button.flat = true
			for mode in ["normal", "disabled", "hover", "pressed", "focus"]:
				var style := StyleBoxFlat.new()
				style.bg_color = Color.TRANSPARENT
				if mode in ["hover", "pressed"]:
					style.set_border_width_all(2 if mode == "pressed" else 1)
				button.add_theme_stylebox_override(mode, style)
		sample.add_child(button)
		controls[id] = button
	button.text = label
	button.position = rect.position
	button.size = rect.size
	button.disabled = not enabled
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND if enabled else CURSOR_ARROW
	if button is Cap:
		button.palette_id = palette_id
		button.lamp = lit
		button.indicator_on = lit and enabled
	elif not label.is_empty():
		_style_command(button,lit)
	else:
		for mode in ["hover","pressed"]:
			button.get_theme_stylebox(mode).border_color = _ink("accent")
	button.show()

func _refresh() -> void:
	if not is_node_ready():
		return
	for i in variants.size():
		variants[i].set_pressed_no_signal(i == int(mechanical))
	bank.visible = mechanical
	if not mechanical or not is_visible_in_tree():
		# Skipping the visual replay never drops an already requested copy.
		if bank.reading:
			staged = bank.moving
		bank.stop()
	if not is_visible_in_tree():
		return
	replay.disabled = not mechanical or bank.moving >= 0
	for button in controls.values():
		button.hide()
	_button("archive", Rect2(154,1,94,34), "ARCHIVE", -1, true, view == View.RECORD)
	_button("software", Rect2(254,1,94,34), "SOFTWARE", -1, true, view != View.RECORD)
	if staged >= 0 or bank.reading:
		_button("memory",Rect2(650,1,319,34))
	if mechanical:
		var states: Array[String] = []
		var levels: Array[float] = []
		var counts: Array[int] = []
		var slots: Array[int] = []
		var category := _group(selected)
		var items: Array = SHELVES[category]
		var page := floori(items.find(selected)/float(Bank.PAGE_SIZE))
		var start := page*Bank.PAGE_SIZE
		for i in DATA.size():
			states.append(_status(i))
			levels.append(_lamp_level(i))
		for i in SHELVES.size():
			counts.append(SHELVES[i].size())
			_bank_hit("category",Bank.tab(i),i)
		for index in range(start,mini(start+Bank.PAGE_SIZE,items.size())):
			slots.append(items[index])
			_bank_hit("select",Bank.slot(index-start),items[index])
		if items.size() > Bank.PAGE_SIZE:
			_bank_hit("bank_page",Bank.arrow(false),0,page > 0)
			_bank_hit("bank_page",Bank.arrow(true),1,start+Bank.PAGE_SIZE < items.size())
		bank.configure(palette_id,selected,slots,category,page,counts,DATA,states,levels)
	else:
		for i in FILTERS.size():
			_button("filter", Rect2(9+86*i,74,85,31), "", i)
		if _filtered().size() > 6:
			_button("page",Rect2(223,44,40,25),"",0,register_page > 0)
			_button("page",Rect2(311,44,40,25),"",1,(register_page+1)*6 < _filtered().size())
		for item in _page_items():
			_button("select",_row(item),"",item)
	_sync_inspector()
	sample.queue_redraw()

func _bank_hit(action: String, rect: Rect2, index: int, enabled := true) -> void:
	rect.position += bank.position
	_button(action,rect,"",index,enabled)

func _sync_inspector() -> void:
	var left := Rect2(380,420,146,36)
	var middle := Rect2(675,420,135,36)
	var right := Rect2(813,420,145,36)
	if view != View.INSPECT:
		_button("back", right if view == View.CONFIRM else left, "CANCEL" if view in [View.CONFIRM,View.FILES,View.KEYS] else "BACK")
	match view:
		View.RECORD:
			pass
		View.CONFIRM:
			_button("commit", left, "CONFIRM FLASH" if selected == Item.SERVO else "CONFIRM REMOVE", -1, true, true)
		View.FILES, View.KEYS:
			for i in FILES.size():
				_button("choose", Rect2(382,230+i*50,572,40), "", i)
		View.TOOL:
			if selected == Item.DECODER:
				_button("files", Rect2(571,222,90,36), "SELECT")
				_button("keys", Rect2(571,277,90,36), "SELECT")
				_button("decode", right, "DECRYPT", -1, not decoded[record], true)
			else:
				_button("analyse", right, "ANALYSE", -1, true, true)
		View.INSPECT:
			_button("record", left, "VIEW RECORD")
			if _group(selected) == Group.UPLOAD:
				if staged == selected:
					_button("clear",right,"CLEAR STAGE",-1,bank.moving < 0)
				elif staged >= 0 or (bank.reading and selected != bank.moving):
					_button("memory_link",right,"VIEW STAGED" if staged >= 0 else "VIEW LOADING")
				else:
					_button("stage",right,"STAGE UPLOAD",-1,bank.moving < 0,true)
			elif selected == Item.SERVO:
				for i in DRIVES.size():
					_button("target", Rect2(382,233+i*32,572,31), "", i)
				_button("review",right,"FLASH",-1,revisions[target] != DATA[selected].rev,true)
			elif selected not in installed:
				_button("install", right, "INSTALL", -1, true, true)
			else:
				_button("review", middle, "UNINSTALL")
				if _group(selected) == Group.TOOL:
					_button("open", right, "OPEN TOOL", -1, true, true)

func _row(i: int) -> Rect2:
	return Rect2(9,110+_page_items().find(i)*58,342,57)

func _ink(role: String) -> Color:
	return P.color(palette_id, role)

func _box(rect: Rect2, role: String) -> void:
	sample.draw_rect(rect, _ink(role))

func _text(x: float, y: float, label: String, role := "text", fs := 12, right := false) -> void:
	var font := P.technical_font()
	if right:
		x -= font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	sample.draw_string(font, Vector2(x,y), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, _ink(role))

func _icon(texture: Texture2D, rect: Rect2, role := "text") -> void:
	sample.draw_texture_rect(texture, rect, false, _ink(role))

func _band(title: String, value: String) -> void:
	_section(185,title,value)

# Enlarged cartridge face. The notched shell, ribbed pull and connector
# stay palette-driven, with live package identity printed inside the label.
func _cartridge(small_at := Vector2.ZERO) -> void:
	var small := small_at != Vector2.ZERO
	if small:
		sample.draw_set_transform(small_at-Vector2(398,69)*0.6,0.0,Vector2(0.6,0.6))
	var data: Dictionary = DATA[selected]
	var edge := _ink("text" if small else "accent")
	_box(Rect2(398,77,119,82),"panel_alt")
	_box(Rect2(398,77,8,8),"background")
	_box(Rect2(510,148,8,12),"background")
	sample.draw_polyline([Vector2(398,85),Vector2(406,77),Vector2(517,77),Vector2(517,150),
		Vector2(508,159),Vector2(398,159),Vector2(398,85)],edge,2)
	_box(Rect2(426,69,64,9),"border_bright")
	_box(Rect2(429,71,58,5),"background")
	for x in range(433,485,5):
		_box(Rect2(x,72,2,3),"border_bright")
	for x in [409,505]:
		_box(Rect2(x,73,3,7),"accent")
		_box(Rect2(x-2,81,7,2),"border")
	_box(Rect2(405,87,105,38),"border_bright")
	_box(Rect2(406,88,103,36),"background")
	_box(Rect2(410,92,3,28),"accent")
	if small:
		for i in 3:
			_box(Rect2(421,95+i*8,67-13*i,3),"text")
	else:
		_text(418,104,"%s-%s" % [data.code,data.rev.replace(".","")],"text_bright",13)
		_text(418,118,["UPLINK","SYSTEM","UTILITY"][_group(selected)],"text",10)
		for i in 8:
			_box(Rect2(471+i*4,94,2 if (selected+1) & (1 << i) else 1,16),"text")
		_text(482,120,"%02d" % (selected+1),"muted",9)
	for x in [408,506]:
		sample.draw_circle(Vector2(x,144),3,edge,false,1)
		_box(Rect2(x-2,144,4,1),"border_bright")
		for y in range(130,138,3):
			_box(Rect2(x-3,y,7,1),"border")
	_box(Rect2(419,131,76,21),"background")
	_box(Rect2(420,132,74,1),"border_bright")
	for i in 12:
		var x := 423+i*6
		_box(Rect2(x,136,3,12 if i % 4 else 9),"border_bright")
		_box(Rect2(x,136,3,2),"accent")
	_box(Rect2(420,154,74,2),"border")
	if small:
		sample.draw_set_transform(Vector2.ZERO,0.0,Vector2.ONE)

func _paint() -> void:
	_box(Rect2(Vector2.ZERO,SIZE),"background")
	_text(0,17,"DATA","text_bright",20)
	_text(0,32,"LOCAL ARCHIVE" if view == View.RECORD else "SOFTWARE MANAGEMENT","muted",11)
	_box(Rect2(0,37,970,1),"border")
	Recess.draw_recess(sample,Rect2(368,1,276,34),palette_id,2,true)
	var totals := [revisions.count(DATA[Item.SERVO].rev),_systems().size(),_tools().size()]
	var limits := [DRIVES.size(),SHELVES[Group.STATION].size()-1,SHELVES[Group.TOOL].size()]
	for i in 3:
		var x: int = [379,453,558][i]
		_text(x,22,["DRV","SYSTEMS","TOOLS"][i],"muted",11)
		_text([430,535,630][i],22,"%d/%d" % [totals[i],limits[i]],"text_bright",12,true)
		if i < 2:
			_box(Rect2([441,546][i],10,1,16),"border")
	Recess.draw_recess(sample,Rect2(650,1,319,34),palette_id,2,true)
	var ram := "EMPTY"
	if staged >= 0:
		ram = DATA[staged].short_name+"  [STAGED]  >"
	elif bank.reading:
		ram = DATA[bank.moving].short_name+"  [LOAD]  >"
	_text(661,22,"UPLOAD RAM","muted",11)
	_text(957,22,ram,"accent" if staged >= 0 else "text",12,true)
	if not mechanical:
		_register()
	sample.draw_rect(Rect2(368,44,602,424),Recess.fascia_ink(palette_id))
	Recess.draw_recess(sample,Rect2(373,49,592,414),palette_id,3,true)
	_box(Rect2(380,414,578,1),"border")
	_box(Rect2(380,420,578,36),"panel")
	_box(Rect2(538,63,1,111),"border")
	_cartridge()
	var kind: String = ["UPLOAD PACKAGE","STATION SOFTWARE","OPERATOR TOOL"][_group(selected)]
	_text(551,77,("DRIVE FIRMWARE" if selected == Item.SERVO else kind) + "   /   REV " + DATA[selected].rev,"accent",11)
	_text(947,77,"SOURCE  "+DATA[selected].source,"muted",11,true)
	_text(551,103,DATA[selected].title,"text_bright",18)
	_text(551,127,DATA[selected].effect)
	_text(551,146,DATA[selected].note)
	_text(551,170,"CASSETTE  %02d   /   %s" % [selected+1,DATA[selected].unit],"muted",11)
	match view:
		View.INSPECT:
			if _group(selected) == Group.UPLOAD:
				_upload()
			elif selected == Item.SERVO:
				_firmware()
			else:
				_local()
		View.CONFIRM:
			_confirmation()
		View.RECORD:
			_band("ARCHIVE   /   SOFTWARE","PACKAGE RECORD")
			_text(395,249,DATA[selected].title+"   /   "+DATA[selected].rev,"text_bright",16)
			_text(395,283,"RECEIVED FROM   "+DATA[selected].source+"   /   NETWORK")
			_text(395,311,"STORAGE         MERIDIAN   /   LOCAL CASSETTE %02d" % (selected+1))
			_text(395,339,"PACKAGE         RETAINED")
			_text(395,389,"The archive keeps this copy after installation or removal.","muted")
		View.TOOL:
			_tool()
		View.FILES, View.KEYS:
			_band("SELECT RECORD" if view == View.FILES else "SELECT KEY","LOCAL ARCHIVE")
			for i in FILES.size():
				_box(Rect2(382,230+i*50,572,40),"active_bg" if i == (record if view == View.FILES else key) else "panel_alt")
				_text(396,255+i*50,FILES[i] if view == View.FILES else KEYS[i],"text_bright",13)
				_text(943,255+i*50,"SEALED MESSAGE" if view == View.FILES else "KEY RECORD","text",11,true)

func _register() -> void:
	sample.draw_rect(Rect2(0,44,360,424),Recess.fascia_ink(palette_id))
	_text(10,63,"SOFTWARE REGISTER","text_bright",13)
	if _filtered().size() > 6:
		_text(237,62,"<   %d/%d   >" % [register_page+1,ceili(_filtered().size()/6.0)],"accent")
	else:
		_text(349,63,"%02d RECORDS" % _filtered().size(),"muted",11,true)
	Recess.draw_recess(sample,Rect2(4,70,352,393),palette_id,3,true)
	for i in FILTERS.size():
		var x := 9 + i * 86
		_box(Rect2(x,74,85,31),"active_bg" if filter_index == i else "panel_alt")
		if filter_index == i:
			_box(Rect2(x,103,85,2),"accent")
		_text(x+10,94,FILTERS[i],"text_bright" if filter_index == i else "text",12)
	for i in _page_items():
		var row := _row(i)
		var y := row.position.y
		var status := _status(i)
		if selected == i:
			_box(row,"active_bg")
			_box(Rect2(9,y,3,57),"accent")
		_box(Rect2(9,y+57,342,1),"border")
		_glyph(_group(i), Vector2(23,y+17))
		_text(61,y+22,DATA[i].title,"text_bright" if selected == i else "text",13)
		_text(340,y+22,DATA[i].rev,"text",12,true)
		_text(61,y+43,["UPLOAD PACKAGE","STATION SYSTEM","OPERATOR TOOL"][_group(i)],"muted",11)
		_text(340,y+43,"["+status+"]","muted" if status in ["STORED","AVAILABLE","CURRENT"] else "accent",11,true)

func _glyph(group: int, origin: Vector2) -> void:
	var color := _ink("accent")
	if group == 0:
		sample.draw_rect(Rect2(origin+Vector2(4,4),Vector2(16,16)),color,false,1.5)
		sample.draw_rect(Rect2(origin+Vector2(9,9),Vector2(6,6)),color)
		for n in range(6,19,4):
			for edge in [0,20]:
				sample.draw_line(origin+Vector2(edge,n),origin+Vector2(edge+4,n),color)
				sample.draw_line(origin+Vector2(n,edge),origin+Vector2(n,edge+4),color)
	elif group == 1:
		for dy in [0,6,12]:
			var v := origin+Vector2(0,dy)
			sample.draw_polyline([v+Vector2(1,6),v+Vector2(12,11),v+Vector2(23,6)],color,1.5)
		sample.draw_polyline([origin+Vector2(1,6),origin+Vector2(12,1),origin+Vector2(23,6)],color,1.5)
	else:
		sample.draw_rect(Rect2(origin+Vector2(1,3),Vector2(22,18)),color,false,1.5)
		sample.draw_polyline([origin+Vector2(5,8),origin+Vector2(10,12),origin+Vector2(5,16)],color,1.5)
		sample.draw_line(origin+Vector2(12,16),origin+Vector2(18,16),color,1.5)

func _systems() -> Array:
	return SHELVES[Group.STATION].filter(func(i: int) -> bool: return i in installed)

func _tools() -> Array:
	return SHELVES[Group.TOOL].filter(func(i: int) -> bool: return i in installed)

func _section(y: int, title: String, value: String) -> void:
	_box(Rect2(380,y,578,24),"panel_alt")
	_box(Rect2(380,y+23,578,1),"border")
	_text(390,y+16,title,"text_bright",11)
	_text(948,y+16,value,"text",11,true)

func _upload() -> void:
	_band("UPLOAD STAGING","MERIDIAN")
	var loaded := staged == selected
	var busy := bank.reading and bank.moving == selected and not loaded
	_text(399,237,"LOCAL COPY","muted",11)
	_text(617,237,"UPLOAD RAM","muted",11)
	_text(848,237,"HANDOFF","muted",11)
	_cartridge(Vector2(398,249))
	_arrow(480,"LOADED" if loaded else ("READING" if busy else "STAGE"),loaded or busy)
	_icon(RACK,Rect2(604,238,93,93),"accent" if loaded else "text")
	_arrow(712,"READY" if loaded else "PENDING",loaded)
	_icon(RELAY,Rect2(850,251,59,59),"text" if loaded else "muted")
	_text(402,339,DATA[selected].code+".PKG")
	var memory := "[OCCUPIED]" if staged >= 0 or bank.reading else "[EMPTY]"
	_text(612,339,"[STAGED]" if loaded else ("[LOADING]" if busy else memory),"accent" if loaded else "text")
	_text(860,339,"COMMS")
	var message := "Load a local copy into working memory for COMMS."
	if loaded:
		message = "Staged for COMMS. Returning cassette." if bank.reading else "Staged for COMMS. No data sent."
	elif staged >= 0:
		message = "Clear "+DATA[staged].short_name+" from upload RAM to load another package."
	elif bank.moving >= 0:
		message = "Loading into working memory." if busy else "Drive busy. You can continue browsing."
	_feedback(message)

func _firmware() -> void:
	_band("COMPATIBLE TARGETS","MERIDIAN   /   LOCAL")
	for i in 5:
		_text([393,505,618,726,838][i],226,["UNIT","DRIVE","UNIT REV","PKG REV","STATE"][i],"muted",10)
	for i in DRIVES.size():
		var y := 233 + i * 32
		if i == target:
			_box(Rect2(382,y,572,31),"active_bg")
			_box(Rect2(382,y,3,31),"accent")
		_box(Rect2(382,y+31,572,1),"border")
		_icon(DISH,Rect2(391,y+4,23,23))
		_text(420,y+20,DRIVES[i],"text_bright")
		_text(505,y+20,"IDLE")
		_text(620,y+20,revisions[i])
		_text(728,y+20,DATA[selected].rev)
		_text(838,y+20,"[UPDATE]" if revisions[i] != DATA[selected].rev else "[CURRENT]","accent")
	_text(393,362,"LOCAL SERVICE   /   "+DRIVES[target])
	_feedback("Tracking stops during restart." if revisions[target] != DATA[selected].rev else "Revision verified. No update needed.")

func _feedback(message: String) -> void:
	_box(Rect2(382,379,572,1),"border")
	_text(392,400,receipt if not receipt.is_empty() else message,"text_bright")

func _local() -> void:
	var tool := _group(selected) == Group.TOOL
	var present := selected in installed
	var powered := selected != Item.RADIO
	_band("OPERATOR TOOL" if tool else "STATION EQUIPMENT","MERIDIAN   /   LOCAL")
	_text(396,231,"PACKAGE","muted",10)
	_text(629,231,"HOST" if tool else "TARGET","muted",10)
	_text(847,231,"CAPABILITY","muted",10)
	_cartridge(Vector2(394,245))
	if selected == Item.DISPATCH:
		_icon(SERVICE,Rect2(598,248,112,58))
	elif selected == Item.TRACK:
		_icon(DISH,Rect2(610,232,86,86))
	else:
		_icon(RACK if tool else HF,Rect2(610,232,86,86))
	_text(394,332,DATA[selected].code+"-"+DATA[selected].rev.replace(".","")+".PKG")
	_text(626,332,DATA[selected].unit)
	var role := "accent" if present and powered else "border_bright"
	if tool:
		_icon(MESSAGE,Rect2(846,241,66,66),role)
	else:
		sample.draw_rect(Rect2(839,249,80,48),_ink(role),false,2)
		sample.draw_polyline([Vector2(847,273),Vector2(860,273),Vector2(866,263),Vector2(875,284),Vector2(883,268),Vector2(890,273),Vector2(911,273)],_ink(role),2)
		_box(Rect2(878,297,2,8),role)
		_box(Rect2(860,305,38,2),role)
	_text(845,332,"ARCHIVE" if tool else ("TRACKING" if selected == Item.TRACK else ("HF CONTROL" if not powered else "DISPATCH")))
	_arrow(480,"INSTALLED" if present else "STORED",present)
	_arrow(718,("READY" if present else "INACTIVE") if powered else "POWER OFF",present and powered)
	_box(Rect2(382,345,572,1),"border")
	_text(392,367,"INSTALLED REV   "+(DATA[selected].rev if present else "NONE"))
	_text(945,367,"[POWERED]" if powered else "[UNPOWERED]","text",12,true)
	var message := "Open the tool here or double-click its cassette." if tool else "Station control software installed."
	if not present:
		message = "Package stored. Install on Meridian to enable this capability."
	if not powered:
		message = "Supply power to HF-01 in ELECTRICAL." if present else "Can be installed while the antenna is off."
	_feedback(message)

func _arrow(x: int, caption: String, active: bool) -> void:
	var role := "accent" if active else "muted"
	_text(x+23,263,caption,role,11)
	sample.draw_dashed_line(Vector2(x,273),Vector2(x+108,273),_ink(role),1.5,120 if active else 5)
	sample.draw_polyline([Vector2(x+103,268),Vector2(x+108,273),Vector2(x+103,278)],_ink(role),1.5)

func _confirmation() -> void:
	if selected == Item.SERVO:
		_band("CONFIRM FIRMWARE CHANGE",DRIVES[target])
		_text(395,254,"%s    REV %s  →  %s" % [DRIVES[target],revisions[target],DATA[selected].rev],"text_bright",16)
		_text(395,293,"Tracking stops during the drive restart.")
		_text(395,319,"The drive reports its revision after restart.")
	else:
		_band("CONFIRM REMOVAL","MERIDIAN")
		_text(395,254,DATA[selected].title,"text_bright",16)
		_text(395,293,"Remove this component from Meridian?")
		_text(395,319,"The archive keeps the original package.")
	_feedback("Awaiting confirmation.")

func _tool() -> void:
	_band("OPERATOR TOOL   /   "+DATA[selected].title.to_upper(),"MERIDIAN   /   DATA")
	if selected == Item.SIGNAL:
		_text(396,256,"RECORDING A    /    Polar survey 07")
		_text(396,294,"RECORDING B    /    Polar survey 09")
		_feedback("Two local recordings selected.")
		return
	_text(392,235,"INPUT RECORD","muted",10)
	_text(392,253,FILES[record],"text_bright",13)
	_text(392,290,"KEY RECORD","muted",10)
	_text(392,308,KEYS[key],"text_bright",13)
	for y in [240,295]:
		sample.draw_polyline([Vector2(663,y),Vector2(685,y),Vector2(685,266),Vector2(704,266)],_ink("border_bright"),1.5)
	_box(Rect2(704,230,83,72),"panel_alt")
	sample.draw_arc(Vector2(745,253),10,PI,TAU,18,_ink("accent"),2)
	sample.draw_rect(Rect2(730,253,30,22),_ink("accent"),false,2)
	_box(Rect2(744,260,3,9),"accent")
	_text(723,294,"DEC-27")
	sample.draw_dashed_line(Vector2(789,266),Vector2(839,266),_ink("border_bright"),1.5,4)
	_icon(MESSAGE,Rect2(857,234,58,58),"accent" if decoded[record] else "muted")
	_text(850,306,"[READABLE]" if decoded[record] else "[SEALED]")
	_text(392,349,OUTPUT[record] if decoded[record] else "OUTPUT   /   ARCHIVE   /   MESSAGES","text")
	_feedback("Decoded copy retained." if decoded[record] else "Record and key loaded. Key match unverified.")
