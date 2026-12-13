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
const PACKAGE = preload("res://assets/illustrations/data_package.svg")
const HF = preload("res://assets/illustrations/comms_hf.svg")
const SERVICE = preload("res://assets/illustrations/logistics_service.svg")
const RACK = preload("res://assets/illustrations/comms_processor.svg")

enum Item { CHANNEL, SERVO, RADIO, DISPATCH, DECODER, SIGNAL }
enum View { INSPECT, RECORD, CONFIRM, TOOL, FILES, KEYS }
const TITLES := ["Relay channel bank", "Dish servo control", "HF transceiver control", "Service dispatch", "Record decoder", "Signal analysis"]
const SHORT := ["Relay channels", "Dish servo", "HF control", "Dispatch", "Decoder", "Signal analysis"]
const CODES := ["RCB", "DSC", "HFC", "SVC", "DEC", "SIG"]
const REV := ["3.2", "2.1", "1.8", "4.0", "2.7", "1.3"]
const SOURCE := ["RLY-04", "LOG-01", "RLY-01", "LOG-01", "RES-01", "OBS-01"]
const EFFECT := [
	"Enables military HF channels on R-series relays.",
	"Updates tracking on SAT-series drives.",
	"Restores tuning and link control for HF-01.",
	"Restores inspection and repair drone dispatch.",
	"Decodes sealed messages using a local key.",
	"Compares recorded signals for repeated patterns."
]
const REQUIREMENT := [
	"Station addresses must be acquired separately.",
	"The drive must be idle during service.",
	"The antenna requires a separate power supply.",
	"The service center must be powered.",
	"The original stays in ARCHIVE.",
	"Requires a retained signal recording."
]
const FILES := ["South traverse / 12", "Weather log / 07"]
const KEYS := ["Winter rotation", "Survey section"]
const OUTPUT := ["Fifth relay still on the old channel bank.", "Clear weather expected after noon."]
const TARGETS := [["RLY-05", "RLY-04", "RLY-02"], ["SAT-01", "SAT-02"]]
const INITIAL_INSTALLS := [false, false, false, true, true, false]
const INITIAL := [["3.0", "3.2", "2.9"], ["1.9", "2.1"]]
const FILTERS := ["ALL", "FIRMWARE", "STATION", "TOOLS"]

var palette_id := "phosphor"
var mechanical := false
var selected: int = Item.CHANNEL
var view := View.INSPECT
var filter_index := 0
var targets := [0, 0]
var revisions := INITIAL.duplicate(true)
var installed := INITIAL_INSTALLS.duplicate()
var restarting := false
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
	for title in ["A / REGISTER", "B / CASSETTE BANK"]:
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
	var start := use_bank and not mechanical
	mechanical = use_bank
	_refresh()
	if start:
		_replay()

func _replay() -> void:
	if mechanical and is_visible_in_tree():
		bank.receive(selected, SOURCE[selected], CODES[selected])

func _reset() -> void:
	bank.stop()
	selected = Item.CHANNEL
	filter_index = 0
	targets = [0, 0]
	revisions = INITIAL.duplicate(true)
	installed = INITIAL_INSTALLS.duplicate()
	restarting = false
	record = 0
	key = 0
	decoded = [false, false]

	view = View.INSPECT
	receipt = ""
	_refresh()

func _offline(item: int, index: int) -> bool:
	return item == Item.CHANNEL and (index == 2 or (index == 0 and restarting))

func _can_flash(item: int, index: int) -> bool:
	return not _offline(item, index) and revisions[item][index] != REV[item]

func _status(item: int) -> String:
	if item < Item.RADIO:
		for index in TARGETS[item].size():
			if _can_flash(item, index):
				return "TX READY" if item == Item.CHANNEL else "LOCAL FLASH"
		if item == Item.CHANNEL:
			return "UNVERIFIED" if restarting else "NO LIVE UPDATE"
		return "CURRENT"
	if not installed[item]:
		return "STORED"
	return "INSTALLED" if item < Item.DECODER else "READY"

func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		if view != View.INSPECT:
			_command("back")
			get_viewport().set_input_as_handled()

func _command(action: String, index: int = -1) -> void:
	receipt = ""
	match action:
		"filter":
			filter_index = index
			if index > 0 and selected / 2 != index - 1:
				selected = (index - 1) * 2
			view = View.INSPECT
		"select":
			selected = index
			if filter_index != 0 and not _listed(selected):
				filter_index = 0
			view = View.INSPECT
		"target":
			targets[selected] = index
		"archive", "record":
			view = View.RECORD
		"software":
			view = View.INSPECT
		"back":
			view = View.TOOL if view in [View.FILES, View.KEYS] else View.INSPECT
		"install":
			installed[selected] = true
			receipt = "Installed on Meridian. " + ("HF-01 still needs power." if selected == Item.RADIO else "Package retained.")
		"review":
			view = View.CONFIRM
		"commit":
			if view != View.CONFIRM:
				return
			view = View.INSPECT
			if selected >= Item.RADIO:
				installed[selected] = false
				receipt = "Uninstalled from Meridian. Archive package retained."
			elif _can_flash(selected, targets[selected]):
				if selected == Item.CHANNEL:
					restarting = true
					receipt = "Restart interrupted the link. Revision unverified."
				else:
					revisions[selected][targets[selected]] = REV[selected]
					receipt = "Drive restarted. Firmware revision verified."
		"reconnect":
			restarting = false
			revisions[Item.CHANNEL][0] = REV[Item.CHANNEL]
			receipt = "RLY-05 reconnected. Revision 3.2 verified."
		"open":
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

# Stable native controls, including transparent row targets. Tactile caps
# use the same painter as the other workshop instruments.
func _button(action: String, rect: Rect2, label: String = "", index: int = -1, enabled: bool = true, lit: bool = false) -> void:
	var id := action if index < 0 else "%s_%d" % [action,index]
	var button: Button = controls.get(id)
	if button == null:
		button = Button.new() if label.is_empty() else Cap.new()
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", 12)
		button.pressed.connect(_command.bind(action, index))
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
	else:
		for mode in ["hover","pressed"]:
			button.get_theme_stylebox(mode).border_color = _ink("accent")
	button.show()

func _refresh() -> void:
	if not is_node_ready():
		return
	for i in variants.size():
		variants[i].set_pressed_no_signal(i == int(mechanical))
	replay.disabled = not mechanical
	bank.visible = mechanical
	if not mechanical or not is_visible_in_tree():
		bank.stop()
	if not is_visible_in_tree():
		return
	for button in controls.values():
		button.hide()
	_button("archive", Rect2(154,1,94,34), "ARCHIVE", -1, true, view == View.RECORD)
	_button("software", Rect2(254,1,94,34), "SOFTWARE", -1, true, view != View.RECORD)
	if mechanical:
		var states: Array[String] = []
		for i in TITLES.size():
			states.append(_status(i))
			var rect := Bank.slot(i)
			rect.position += bank.position
			_button("select", rect, "", i)
		bank.configure(palette_id, selected, SHORT, CODES, REV, states)
	else:
		for i in FILTERS.size():
			_button("filter", Rect2(9+86*i,74,85,31), "", i)
		for i in TITLES.size():
			if _listed(i):
				_button("select", _row(i), "", i)
	_sync_inspector()
	sample.queue_redraw()

func _sync_inspector() -> void:
	var left := Rect2(378,422,146,36)
	var middle := Rect2(670,422,135,36)
	var right := Rect2(815,422,145,36)
	if view != View.INSPECT:
		_button("back", right if view == View.CONFIRM else left, "CANCEL" if view in [View.CONFIRM,View.FILES,View.KEYS] else "BACK")
	match view:
		View.RECORD:
			pass
		View.CONFIRM:
			_button("commit", left, "CONFIRM FLASH" if selected < Item.RADIO else "CONFIRM REMOVE", -1, true, true)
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
			if selected < Item.RADIO:
				var target: int = targets[selected]
				for i in TARGETS[selected].size():
					_button("target", Rect2(382,233+i*32,572,31), "", i)
				if restarting and selected == Item.CHANNEL and target == 0:
					_button("reconnect", right, "RECONNECT", -1, true, true)
				else:
					_button("review", right, "TRANSMIT" if selected == Item.CHANNEL else "FLASH", -1, _can_flash(selected,target), true)
			elif not installed[selected]:
				_button("install", right, "INSTALL", -1, true, true)
			else:
				_button("review", middle, "UNINSTALL")
				if selected >= Item.DECODER:
					_button("open", right, "OPEN TOOL", -1, true, true)

func _listed(i: int) -> bool:
	return filter_index == 0 or i / 2 == filter_index - 1

func _row(i: int) -> Rect2:
	return Rect2(9,110+(i if filter_index == 0 else i % 2)*58,342,57)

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
	_box(Rect2(380,185,578,24),"panel_alt")
	_box(Rect2(380,208,578,1),"border")
	_text(390,201,title,"text_bright",11)
	_text(948,201,value,"text",11,true)

func _paint() -> void:
	_box(Rect2(Vector2.ZERO,SIZE),"background")
	_text(0,17,"DATA","text_bright",20)
	_text(0,32,"LOCAL ARCHIVE" if view == View.RECORD else "SOFTWARE MANAGEMENT","muted",11)
	_box(Rect2(0,37,970,1),"border")
	var count := int(installed[Item.RADIO]) + int(installed[Item.DISPATCH])
	var tools := int(installed[Item.DECODER]) + int(installed[Item.SIGNAL])
	_text(966,23,"STATION  %02d INSTALLED     TOOLS  %02d READY     FIRMWARE  02 IMAGES" % [count, tools],"text",11,true)
	if not mechanical:
		_register()
	sample.draw_rect(Rect2(368,44,602,424),Recess.fascia_ink(palette_id))
	Recess.draw_recess(sample,Rect2(373,49,592,366),palette_id,3,true)
	_box(Rect2(538,63,1,111),"border")
	_icon(PACKAGE,Rect2(391,64,133,103),"accent")
	_box(Rect2(418,92,61,26),"background")
	_text(419,104,CODES[selected]+"-"+REV[selected].replace(".",""),"text_bright",12)
	_text(419,116,["FW","SYS","TOOL"][selected/2],"accent",10)
	_text(551,77,["FIRMWARE","STATION SOFTWARE","OPERATOR TOOL"][selected / 2] + "   /   REV " + REV[selected],"accent",11)
	_text(947,77,"SOURCE  "+SOURCE[selected],"muted",11,true)
	_text(551,103,TITLES[selected],"text_bright",18)
	_text(551,127,EFFECT[selected])
	_text(551,146,REQUIREMENT[selected])
	_text(551,170,"ARCHIVE   /   "+CODES[selected]+"-"+REV[selected].replace(".","")+".PKG","muted",11)
	match view:
		View.INSPECT:
			if selected < Item.RADIO:
				_firmware()
			else:
				_local()
		View.CONFIRM:
			_confirmation()
		View.RECORD:
			_band("ARCHIVE   /   SOFTWARE","PACKAGE RECORD")
			_text(395,249,TITLES[selected]+"   /   "+REV[selected],"text_bright",16)
			_text(395,283,"RECEIVED FROM   "+SOURCE[selected]+"   /   NETWORK")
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
	_text(349,63,"06 RECORDS" if filter_index == 0 else "02 RECORDS","muted",11,true)
	Recess.draw_recess(sample,Rect2(4,70,352,393),palette_id,3,true)
	for i in FILTERS.size():
		var x := 9 + i * 86
		_box(Rect2(x,74,85,31),"active_bg" if filter_index == i else "panel_alt")
		if filter_index == i:
			_box(Rect2(x,103,85,2),"accent")
		_text(x+10,94,FILTERS[i],"text_bright" if filter_index == i else "text",12)
	for i in TITLES.size():
		if not _listed(i):
			continue
		var row := _row(i)
		var y := row.position.y
		var status := _status(i)
		if selected == i:
			_box(row,"active_bg")
			_box(Rect2(9,y,3,57),"accent")
		_box(Rect2(9,y+57,342,1),"border")
		_glyph(i / 2, Vector2(23,y+17))
		_text(61,y+22,TITLES[i],"text_bright" if selected == i else "text",13)
		_text(340,y+22,REV[i],"text",12,true)
		_text(61,y+43,["FIRMWARE","STATION SYSTEM","OPERATOR TOOL"][i / 2],"muted",11)
		_text(340,y+43,"["+status+"]","muted" if status in ["STORED","UNVERIFIED","NO LIVE UPDATE","CURRENT"] else "accent",11,true)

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

func _firmware() -> void:
	var remote := selected == Item.CHANNEL
	_band("COMPATIBLE TARGETS","COMMS   /   REMOTE" if remote else "MERIDIAN   /   LOCAL")
	for i in 5:
		_text([393,505,618,726,838][i],226,["UNIT","CONTACT","UNIT REV","PKG REV","STATE"][i],"muted",10)
	var target: int = targets[selected]
	for i in TARGETS[selected].size():
		var y: int = 233 + i * 32
		var offline := _offline(selected,i)
		if i == target:
			_box(Rect2(382,y,572,31),"active_bg")
			_box(Rect2(382,y,3,31),"accent")
		_box(Rect2(382,y+31,572,1),"border")
		_icon(RELAY if remote else DISH,Rect2(391,y+4,23,23))
		_text(420,y+20,TARGETS[selected][i],"text_bright")
		_text(505,y+20,"CACHED" if offline else ("LIVE" if remote else "IDLE"),"muted" if offline else "text")
		_text(620,y+20,revisions[selected][i])
		_text(728,y+20,REV[selected])
		_text(838,y+20,"[OFFLINE]" if offline else ("[UPDATE]" if _can_flash(selected,i) else "[CURRENT]"),"muted" if offline else "accent")
	var message := "Revision verified. No update needed."
	if _offline(selected,target):
		_text(393,362,"LAST REPORT   /   "+TARGETS[selected][target],"muted")
		message = "Reconnect to verify the installed revision."
	elif remote:
		_text(393,362,"VHF","muted",11)
		for i in (4 if target == 0 else 3):
			var x := 446+i*137
			if i > 0:
				_box(Rect2(x-42,357,35,2),"border_bright")
			_icon(MERIDIAN if i == 0 else RELAY,Rect2(x,343,29,29),"accent")
			_text(x+32,362,["MERIDIAN","RLY-01","RLY-04","RLY-05"][i],"text",11)
		if _can_flash(selected,target):
			message = "RLY-05 will restart after flashing. This interrupts the route."
	else:
		_text(393,362,"LOCAL SERVICE   /   "+TARGETS[selected][target])
		if _can_flash(selected,target):
			message = "Tracking will stop during the drive restart."
	_feedback(message)

func _feedback(message: String) -> void:
	_box(Rect2(382,379,572,1),"border")
	_text(392,400,receipt if not receipt.is_empty() else message,"text_bright")

func _local() -> void:
	var tool := selected >= Item.DECODER
	var present: bool = installed[selected]
	var powered := selected != Item.RADIO
	_band("OPERATOR TOOL" if tool else "STATION EQUIPMENT","MERIDIAN   /   LOCAL")
	_text(396,231,"PACKAGE","muted",10)
	_text(629,231,"HOST" if tool else "TARGET","muted",10)
	_text(847,231,"CAPABILITY","muted",10)
	_icon(PACKAGE,Rect2(390,241,80,62))
	if selected == Item.DISPATCH:
		_icon(SERVICE,Rect2(598,248,112,58))
	else:
		_icon(RACK if tool else HF,Rect2(610,232,86,86))
	_text(394,332,CODES[selected]+"-"+REV[selected].replace(".","")+".PKG")
	_text(626,332,"DATA" if tool else ("HF-01" if not powered else "SERVICE"))
	var role := "accent" if present and powered else "border_bright"
	if tool:
		_icon(MESSAGE,Rect2(846,241,66,66),role)
	else:
		sample.draw_rect(Rect2(839,249,80,48),_ink(role),false,2)
		sample.draw_polyline([Vector2(847,273),Vector2(860,273),Vector2(866,263),Vector2(875,284),Vector2(883,268),Vector2(890,273),Vector2(911,273)],_ink(role),2)
		_box(Rect2(878,297,2,8),role)
		_box(Rect2(860,305,38,2),role)
	_text(845,332,"ARCHIVE" if tool else ("HF CONTROL" if not powered else "DISPATCH"))
	_arrow(480,"INSTALLED" if present else "STORED",present)
	_arrow(718,("READY" if present else "INACTIVE") if powered else "POWER OFF",present and powered)
	_box(Rect2(382,345,572,1),"border")
	_text(392,367,"INSTALLED REV   "+(REV[selected] if present else "NONE"))
	_text(945,367,"[POWERED]" if powered else "[UNPOWERED]","text",12,true)
	var message := "Open the installed tool." if tool else "Station control software installed."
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
	if selected < Item.RADIO:
		var i: int = targets[selected]
		_band("CONFIRM FIRMWARE CHANGE",TARGETS[selected][i])
		_text(395,254,"%s    REV %s  →  %s" % [TARGETS[selected][i],revisions[selected][i],REV[selected]],"text_bright",16)
		_text(395,293,"The relay will restart and break this uplink." if selected == Item.CHANNEL else "Tracking stops during the drive restart.")
		_text(395,319,"Reconnect to verify the revision." if selected == Item.CHANNEL else "The drive reports its revision after restart.")
	else:
		_band("CONFIRM REMOVAL","MERIDIAN")
		_text(395,254,TITLES[selected],"text_bright",16)
		_text(395,293,"Remove this component from Meridian?")
		_text(395,319,"The archive keeps the original package.")
	_feedback("Awaiting confirmation.")

func _tool() -> void:
	_band("OPERATOR TOOL   /   "+TITLES[selected].to_upper(),"MERIDIAN   /   DATA")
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
