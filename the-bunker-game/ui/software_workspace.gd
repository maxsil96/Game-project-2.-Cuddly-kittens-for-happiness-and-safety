extends Control
## DATA's retained software index. Package indices are local to one publication.
## The archive ID, never a bay number, survives a refresh or leaves this view.
signal changed
signal view_record(id: String)
signal flash_requested(package: String, target: String)
signal decoder_requested(action: String, input: String, key: String)
signal upload_requested(action: String, id: String)
const DECODER_PACKAGE := "sample.bank.dec.v1"
const FIRMWARE_PACKAGE := "sample.bank.dsc.v1"
const Bank = preload("res://ui/instrumentation/software_bank.gd")
const Cartridge = preload("res://ui/instrumentation/software_cartridge.gd")
const Command = preload("res://ui/command_button.gd")
const Recess = preload("res://ui/instrumentation/recessed_screen.gd")
const P = preload("res://ui/palettes.gd")
const TYPES := ["UPLOAD PACKAGE","STATION SOFTWARE","OPERATOR TOOL"]
const EMPTY := ["No upload packages stored.","No station software stored.","No operator tools stored."]
const BANK_SIZE := Vector2(360,424)

var bank := Bank.new()
var _art := Cartridge.new()
var _palette: String
var _items: Array[Dictionary] = []
var _groups := [[],[],[]]
var _counts: Array[int] = []
var _states: Array[String] = []
var _levels: Array[float] = []
var _category := 0
var _choose_initial := true
var _remembered := {}
var _selected := -1
var _page := 0
var _tabs: Array[Command] = []
var _arrows: Array[Command] = []
var _bays: Array[Command] = []
var _record := Command.new()
var _targets: Array[Command] = []
var _flash := Command.new()
var _cancel := Command.new()
var _firmware_rows: Array[Dictionary] = []
var _target := ""
var _confirmation: Array = []
var _feedback := ""
var _decoder: Dictionary = {}
var _decoder_open := false
var _input_id := ""
var _key_id := ""
var _remove := Command.new()
var _keys: Array[Command] = []
var _last_clicked_slot := -1
var _last_clicked_id := ""
var _ram: Dictionary = {}
var _ram_rate := 1
var _ram_button := Command.new()
var _receipt_queue: Array[String] = []
var _receipt_playing := ""

func _init(palette: String, previous: Dictionary) -> void:
	_palette = palette
	_choose_initial = not previous.has("category")
	_category = clampi(previous.get("category",0),0,Bank.CATEGORIES.size()-1)
	_remembered = previous.get("selections",{}).duplicate()
	_target = previous.get("firmware_target","")
	_input_id = previous.get("decoder_input","")
	_key_id = previous.get("decoder_key","")
	size_flags_vertical = SIZE_EXPAND_FILL
	mouse_filter = MOUSE_FILTER_STOP
	clip_contents = true
	bank.size = BANK_SIZE
	bank.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(bank)
	bank.parked.connect(_receipt_parked)
	for i in Bank.CATEGORIES.size():
		_tabs.append(_hit(Bank.tab(i),_choose_group.bind(i)))
	for i in Bank.PAGE_SIZE:
		var bay := _hit(Bank.slot(i),_select_bay.bind(i))
		bay.gui_input.connect(_bay_input.bind(i))
		_bays.append(bay)
	for i in 2:
		_arrows.append(_hit(Bank.arrow(i == 1),_turn.bind(-1 if i == 0 else 1)))
	_record.text = "VIEW RECORD"
	_record.focus_mode = FOCUS_NONE
	_record.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_record.add_theme_font_override("font",P.technical_font())
	_record.add_theme_font_size_override("font_size",12)
	for mode in ["normal","hover","pressed"]:
		var ink := "accent" if mode == "normal" else ("text_bright" if mode == "hover" else "border_bright")
		_record.add_theme_stylebox_override(mode,P.style(_palette,ink,ink))
		_record.add_theme_color_override("font_color" if mode == "normal" else "font_"+mode+"_color",_color("background"))
	_record.command_pressed.connect(func() -> void: view_record.emit(selection()))
	_record.hide()
	add_child(_record)
	for i in 2:
		var target := _hit(Rect2(),_choose_target.bind(i))
		target.hide()
		_targets.append(target)
	_add_flat_command(_flash, "FLASH", _flash_pressed, true)
	_add_flat_command(_cancel, "CANCEL", _cancel_or_close, false)
	_add_flat_command(_remove, "UNINSTALL", _review_remove, false)
	_add_flat_command(_ram_button, "UPLOAD RAM / EMPTY", _jump_ram, false)
	_ram_button.add_theme_font_size_override("font_size",11)
	for i in 2:
		var key_button := _hit(Rect2(),_choose_key.bind(i))
		key_button.hide()
		_keys.append(key_button)
	resized.connect(_layout)

func _add_flat_command(button: Command, caption: String, action: Callable, primary: bool) -> void:
	button.text = caption
	button.focus_mode = FOCUS_NONE
	button.add_theme_font_override("font",P.technical_font())
	button.add_theme_font_size_override("font_size",12)
	for mode in ["normal","hover","pressed","disabled","focus"]:
		var ink := "accent" if primary else "panel_alt"
		if mode == "hover":
			ink = "text_bright" if primary else "active_bg"
		elif mode == "pressed":
			ink = "border_bright"
		elif mode == "disabled":
			ink = "panel"
		button.add_theme_stylebox_override(mode,P.style(_palette,ink,"border" if mode == "disabled" else ink))
		var font_role := "muted" if mode == "disabled" else ("background" if primary else "text_bright")
		var font_key: String = "font_color" if mode == "normal" else ("font_focus_color" if mode == "focus" else "font_"+mode+"_color")
		button.add_theme_color_override(font_key,_color(font_role))
	button.command_pressed.connect(action)
	button.hide()
	add_child(button)

func _layout() -> void:
	_record.position = Vector2(380,size.y-48)
	_record.size = Vector2(146,36)
	var right := size.x-158
	var y := size.y-48
	_flash.position = Vector2(380 if confirming() or _decoder_open else right,y)
	_flash.size = Vector2(146,36)
	_cancel.position = Vector2(right,y)
	_cancel.size = Vector2(146,36)
	_remove.position = Vector2(right-150,y)
	_remove.size = Vector2(146,36)
	_ram_button.position = Vector2(size.x-263,141)
	_ram_button.size = Vector2(250,24)
	for i in _keys.size():
		var half := maxf(0,(size.x-394)/2.0)
		_keys[i].position = Vector2(382+i*half,278)
		_keys[i].size = Vector2(half,31)
	for i in _targets.size():
		_targets[i].position = Vector2(382,211+i*34)
		_targets[i].size = Vector2(maxf(0,size.x-394),33)
	queue_redraw()

func _hit(rect: Rect2, action: Callable) -> Command:
	var button := Command.new()
	button.focus_mode = FOCUS_NONE
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	button.flat = true
	for mode in ["normal","hover","pressed","disabled","focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color.TRANSPARENT
		style.border_color = _color("accent")
		if mode in ["hover","pressed"]:
			style.set_border_width_all(2 if mode == "pressed" else 1)
		button.add_theme_stylebox_override(mode,style)
	button.command_pressed.connect(action)
	add_child(button)
	button.position = rect.position
	button.size = rect.size
	return button

func selection() -> String:
	return _items[_selected].id if _selected >= 0 else ""

func snapshot() -> Dictionary:
	return {"category":_category,"selections":_remembered.duplicate(),"firmware_target":_target,"decoder_input":_input_id,"decoder_key":_key_id,"decoder_open":_decoder_open}

func publish(items: Array[Dictionary]) -> void:
	if items == _items and not _counts.is_empty():
		return
	# Only new, genuinely committed authored receipts are eligible for
	# incoming presentation. Initial/loaded inventory and debug samples
	# already exist on their shelves; do not manufacture a receipt replay.
	if not _counts.is_empty():
		var known := {}
		for item in _items:
			known[item.id] = true
		for item in items:
			if not item.sample and not known.has(item.id):
				_receipt_queue.append(item.id)
	_items = items
	_groups = [[],[],[]]
	_counts.clear()
	_states.clear()
	_levels.clear()
	for i in items.size():
		var item := items[i]
		_groups[item.group].append(i)
		_states.append("AVAILABLE" if item.group == 0 else "STORED")
		_levels.append(0.0)
	for group in _groups.size():
		var rows: Array = _groups[group]
		_counts.append(rows.size())
		var id: String = _remembered.get(group,"")
		if rows.is_empty():
			_remembered.erase(group)
		elif not rows.any(func(i: int) -> bool: return _items[i].id == id):
			_remembered[group] = _items[rows.front()].id
	if _choose_initial and not _items.is_empty() and _groups[_category].is_empty():
		for i in _groups.size():
			if not _groups[i].is_empty():
				_category = i
				break
	_select_group(_category)

# Firmware changes independently of archive possession/read state. This
# detached projection is compared before invalidating any draw or binding.
func publish_firmware(rows: Array[Dictionary]) -> void:
	if rows == _firmware_rows:
		return
	_firmware_rows = rows
	if confirming() and selection() == FIRMWARE_PACKAGE and not _target_blocker().is_empty():
		_feedback = _target_blocker()
		_confirmation.clear()
	_sync()

func publish_upload(reading: Dictionary, rate: int) -> void:
	if reading == _ram and rate == _ram_rate:
		return
	_ram = reading
	_ram_rate = rate
	_sync()

func _is_upload() -> bool:
	return _selected >= 0 and _items[_selected].group == 0

func _ram_id() -> String:
	return String(_ram.get("id",""))

func _index_of(id: String) -> int:
	for i in _items.size():
		if _items[i].id == id:
			return i
	return -1

func _jump_ram() -> void:
	var index := _index_of(_ram_id())
	if index < 0:
		return
	_reset_bay_click()
	_leave_confirmation()
	_category = 0
	_selected = index
	_sync()

func _upload_primary() -> void:
	if _ram.is_empty():
		upload_requested.emit("stage",selection())
	elif _ram_id() != selection():
		_jump_ram()
	elif not _ram.busy:
		upload_requested.emit("clear",selection())

func _receipt_parked() -> void:
	_receipt_playing = ""
	_sync()

func _sync_lift(slots: Array[int]) -> void:
	if bool(_ram.get("busy",false)):
		# A committed outgoing operation takes precedence over a cosmetic
		# arrival. Resume the actual phase, not a fresh local animation.
		if not _receipt_playing.is_empty():
			bank.stop()
			_receipt_queue.push_front(_receipt_playing)
			_receipt_playing = ""
		bank.present_upload(_index_of(_ram_id()),int(_ram.elapsed),int(_ram.copy_seconds),int(_ram.duration),_ram_rate)
		return
	if bank.externally_driven():
		bank.stop()
	if not _receipt_playing.is_empty():
		var index := _index_of(_receipt_playing)
		# Never animate an unrelated cassette when indices or pages change.
		if index == bank.moving and slots.find(index) == bank.bay_index and index >= 0:
			return
		bank.stop()
		_receipt_playing = ""
	for id in _receipt_queue.duplicate():
		var index := _index_of(id)
		if index < 0:
			_receipt_queue.erase(id)
		elif slots.has(index):
			_receipt_queue.erase(id)
			_receipt_playing = id
			bank.play(index,false)
			return

func publish_decoder(reading: Dictionary) -> void:
	if reading == _decoder:
		return
	_decoder = reading
	if not _decoder_installed():
		_decoder_open = false
		if _confirmation == ["remove",DECODER_PACKAGE]:
			_confirmation.clear()
	if _decoder_input().is_empty():
		_input_id = ""
	if not _decoder.get("keys",{}).has(_key_id):
		_key_id = ""
	_sync()

func _is_decoder() -> bool:
	return selection() == DECODER_PACKAGE and not _decoder.is_empty()

func _decoder_installed() -> bool:
	return bool(_decoder.get("installed",false))

func _decoder_input() -> Dictionary:
	for item in _decoder.get("inputs",[]):
		if item.id == _input_id:
			return item
	return {}

func _choose_input(index: int) -> void:
	var inputs: Array = _decoder.get("inputs",[])
	if _decoder_open and index < inputs.size():
		_input_id = inputs[index].id
		_feedback = ""
		_sync()

func _choose_key(index: int) -> void:
	var keys: Array = _decoder.get("keys",{}).keys()
	if _decoder_open and index < keys.size():
		_key_id = keys[index]
		_feedback = ""
		_sync()

func _decoder_can_process() -> bool:
	var item := _decoder_input()
	return _decoder_installed() and not item.is_empty() and not item.decoded and _decoder.get("keys",{}).has(_key_id)

func _review_remove() -> void:
	if _is_decoder() and _decoder_installed() and not _decoder_open:
		_confirmation = ["remove",DECODER_PACKAGE]
		_feedback = ""
		_sync()

func _decoder_primary() -> void:
	_reset_bay_click()
	if confirming():
		if _confirmation == ["remove",DECODER_PACKAGE] and _decoder_installed():
			_confirmation.clear()
			_sync()
			decoder_requested.emit("remove","","")
	elif not _decoder_installed():
		decoder_requested.emit("install","","")
	elif not _decoder_open:
		_decoder_open = true
		_feedback = ""
		_sync()
	elif _decoder_can_process():
		decoder_requested.emit("decode",_input_id,_key_id)

func close_tool() -> bool:
	if not _decoder_open:
		return false
	_decoder_open = false
	_feedback = ""
	_sync()
	return true

func confirming() -> bool:
	return not _confirmation.is_empty()

func confirmation_context() -> Array:
	return _confirmation.duplicate()

func _cancel_or_close() -> void:
	if confirming():
		cancel_confirmation()
	else:
		close_tool()

func cancel_confirmation() -> void:
	if not confirming():
		return
	_confirmation.clear()
	_feedback = ""
	_sync()

func set_firmware_feedback(message: String) -> void:
	_feedback = message
	queue_redraw()

func _is_firmware() -> bool:
	return selection() == FIRMWARE_PACKAGE and not _firmware_rows.is_empty()

func _target_row() -> Dictionary:
	for row in _firmware_rows:
		if row.target == _target:
			return row
	return {}

func _target_blocker() -> String:
	var row := _target_row()
	return "SELECT A COMPATIBLE TARGET" if row.is_empty() else String(row.blocker)

func _choose_target(index: int) -> void:
	if _is_decoder():
		_choose_input(index)
		return
	if not _is_firmware() or confirming() or index >= _firmware_rows.size():
		return
	_target = _firmware_rows[index].target
	_feedback = ""
	_sync()

func _flash_pressed() -> void:
	if _is_upload():
		_upload_primary()
		return
	if _is_decoder():
		_decoder_primary()
		return
	if not _is_firmware() or not _target_blocker().is_empty():
		return
	var exact := [selection(),_target]
	if not confirming():
		_confirmation = exact
		_feedback = ""
		_sync()
	elif _confirmation == exact:
		_confirmation.clear()
		_sync()
		flash_requested.emit(String(exact[0]),String(exact[1]))

func _leave_confirmation() -> void:
	_decoder_open = false
	_confirmation.clear()
	_feedback = ""

func _choose_group(group: int) -> void:
	_reset_bay_click()
	_leave_confirmation()
	_select_group(group)

func _select_group(group: int) -> void:
	_choose_initial = false
	_category = group
	_selected = -1
	var id: String = _remembered.get(group,"")
	for i in _groups[group]:
		if _items[i].id == id:
			_selected = i
			break
	_sync()

func _turn(direction: int) -> void:
	var start := (_page+direction)*Bank.PAGE_SIZE
	var rows: Array = _groups[_category]
	if start >= 0 and start < rows.size():
		_reset_bay_click()
		_leave_confirmation()
		_selected = rows[start]
		_sync()

func _reset_bay_click() -> void:
	_last_clicked_slot = -1
	_last_clicked_id = ""

func _bay_input(event: InputEvent, slot: int) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var id: String = _items[bank.slots[slot]].id if slot < bank.slots.size() else ""
		_bays[slot].set_meta("double_id",id if event.double_click and slot == _last_clicked_slot and id == _last_clicked_id else "")

func _select_bay(slot: int) -> void:
	if slot < bank.slots.size():
		var id: String = _items[bank.slots[slot]].id
		var double_open: bool = _bays[slot].get_meta("double_id","") == id and slot == _last_clicked_slot and id == _last_clicked_id and id == DECODER_PACKAGE and _decoder_installed()
		_bays[slot].set_meta("double_id","")
		_leave_confirmation()
		_selected = bank.slots[slot]
		_last_clicked_slot = slot
		_last_clicked_id = id
		_decoder_open = double_open
		_sync()

func _sync() -> void:
	var rows: Array = _groups[_category]
	_page = floori(rows.find(_selected)/float(Bank.PAGE_SIZE)) if _selected >= 0 else 0
	var start := _page*Bank.PAGE_SIZE
	var slots: Array[int] = []
	slots.assign(rows.slice(start,start+Bank.PAGE_SIZE))
	if _selected >= 0:
		_remembered[_category] = selection()
	# Resolve the lamp by package identity, not whichever slot is selected.
	for i in _items.size():
		if _items[i].group == 0:
			var staged: bool = _items[i].id == _ram_id() and bool(_ram.get("staged",false))
			_levels[i] = 1.0 if staged else 0.0
			_states[i] = "STAGED" if staged else ("COPYING" if _items[i].id == _ram_id() else "AVAILABLE")
		elif _items[i].id == FIRMWARE_PACKAGE:
			var installed := _firmware_rows.filter(func(row: Dictionary) -> bool: return row.installed).size()
			_levels[i] = float(installed)/_firmware_rows.size() if not _firmware_rows.is_empty() else 0.0
			_states[i] = "%d/%d INSTALLED" % [installed,_firmware_rows.size()] if installed > 0 else "STORED"
		elif _items[i].id == DECODER_PACKAGE:
			_levels[i] = 1.0 if _decoder_installed() else 0.0
			_states[i] = "READY" if _decoder_installed() else "STORED"
	# A disappearing/replaced identity cannot retain a confirmation.
	if confirming() and _confirmation != [selection(),_target] and not (_is_decoder() and _confirmation == ["remove",DECODER_PACKAGE]):
		_leave_confirmation()
	if not _is_decoder():
		_decoder_open = false
	if _last_clicked_slot >= 0 and (_last_clicked_slot >= slots.size() or _items[slots[_last_clicked_slot]].id != _last_clicked_id):
		_reset_bay_click()
	bank.configure(_palette,_selected,slots,_category,_page,_counts,_items,_states,_levels)
	_sync_lift(slots)
	for i in _tabs.size():
		_tabs[i].set_command_binding(["category",i])
	for i in _bays.size():
		var filled := i < slots.size()
		_bays[i].visible = filled
		_bays[i].set_command_binding(["inspect",_items[slots[i]].id] if filled else [])
	for i in _arrows.size():
		var next := start + (Bank.PAGE_SIZE if i else -Bank.PAGE_SIZE)
		var enabled := next >= 0 and next < rows.size()
		_arrows[i].visible = rows.size() > Bank.PAGE_SIZE
		_arrows[i].disabled = not enabled
		_arrows[i].mouse_default_cursor_shape = CURSOR_POINTING_HAND if enabled else CURSOR_ARROW
		_arrows[i].set_command_binding(["page",_category,_items[rows[next]].id] if enabled else [])
	_record.visible = _selected >= 0 and not confirming() and not _decoder_open
	_record.set_command_binding(["record",selection()] if _record.visible else [])
	var firmware := _is_firmware()
	for i in _targets.size():
		var button := _targets[i]
		button.visible = firmware and not confirming() and i < _firmware_rows.size()
		button.set_command_binding(["target",selection(),_firmware_rows[i].target] if button.visible else [])
	_flash.visible = firmware
	_flash.disabled = not firmware or not _target_blocker().is_empty()
	_flash.text = "CONFIRM FLASH" if confirming() else "FLASH"
	var primary_binding: Array = ["confirm" if confirming() else "review",selection(),_target]
	_remove.visible = _is_decoder() and _decoder_installed() and not _decoder_open and not confirming()
	_remove.set_command_binding(["remove_review",selection()] if _remove.visible else [])
	for key_button in _keys:
		key_button.hide()
		key_button.set_command_binding([])
	if _is_decoder():
		_flash.visible = true
		_flash.disabled = false
		if confirming():
			_flash.text = "CONFIRM REMOVE"
			primary_binding = _confirmation
		elif not _decoder_installed():
			_flash.text = "INSTALL"
			primary_binding = ["install",selection()]
		elif not _decoder_open:
			_flash.text = "OPEN TOOL"
			primary_binding = ["open",selection()]
		else:
			_flash.text = "DECODE"
			_flash.disabled = not _decoder_can_process()
			primary_binding = ["decode",selection(),_input_id,_key_id]
			var inputs: Array = _decoder.get("inputs",[])
			for i in _targets.size():
				_targets[i].visible = i < inputs.size()
				_targets[i].set_command_binding(["input",selection(),inputs[i].id] if _targets[i].visible else [])
			var keys: Array = _decoder.get("keys",{}).keys()
			for i in _keys.size():
				_keys[i].visible = i < keys.size()
				_keys[i].set_command_binding(["key",selection(),keys[i]] if _keys[i].visible else [])
	if _is_upload():
		_flash.visible = true
		_flash.disabled = false
		if _ram.is_empty():
			_flash.text = "STAGE UPLOAD"
			primary_binding = ["stage",selection()]
		elif _ram_id() != selection():
			_flash.text = "VIEW STAGED" if _ram.staged else "VIEW LOADING"
			primary_binding = ["ram_source",_ram_id()]
		elif _ram.busy:
			_flash.text = "RETURNING" if _ram.staged else "COPYING"
			_flash.disabled = true
		else:
			_flash.text = "CLEAR STAGE"
			primary_binding = ["clear",_ram_id()]
	_ram_button.visible = true
	_ram_button.disabled = _ram.is_empty()
	_ram_button.text = "UPLOAD RAM / EMPTY" if _ram.is_empty() else "%s / %s" % [_ram.name,"STAGED" if _ram.staged else "COPYING"]
	_ram_button.mouse_default_cursor_shape = CURSOR_ARROW if _ram_button.disabled else CURSOR_POINTING_HAND
	_ram_button.set_command_binding(["ram_source",_ram_id()] if not _ram.is_empty() else [])
	_flash.mouse_default_cursor_shape = CURSOR_ARROW if _flash.disabled else CURSOR_POINTING_HAND
	_flash.set_command_binding(primary_binding if not _flash.disabled else [])
	_cancel.visible = confirming() or _decoder_open
	_cancel.text = "CANCEL" if confirming() else "BACK"
	_cancel.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_cancel.set_command_binding(["cancel",_confirmation] if confirming() else (["close_tool",selection()] if _decoder_open else []))
	_layout()
	changed.emit()

func _color(role: String) -> Color:
	return P.color(_palette,role)

func _text(x: float, y: float, text: String, ink := "text", pixels := 12, limit := -1.0) -> void:
	draw_string(P.technical_font(),Vector2(x,y),text,HORIZONTAL_ALIGNMENT_LEFT,limit,pixels,_color(ink))

func _field(x: int, y: int, label: String, value: String, width: float) -> void:
	_text(x,y,label,"muted",11)
	_text(x,y+21,value,"text_bright",13,width)

func _draw() -> void:
	draw_rect(Rect2(368,0,size.x-368,size.y),Recess.fascia_ink(_palette))
	Recess.draw_recess(self,Rect2(373,5,size.x-378,size.y-10),_palette,3,true)
	if _selected < 0:
		_text(396,45,TYPES[_category]+"   /   LOCAL BANK","accent",11)
		_text(396,88,EMPTY[_category],"text_bright",18)
		_text(396,120,"Received packages are stored on local cassettes.")
		_text(396,141,"Select a cassette to inspect its revision and origin.","muted")
		return
	var item := _items[_selected]
	var width := size.x-392
	_art.paint(self,_palette,item,_category,_selected+1,Vector2(398,25))
	draw_rect(Rect2(538,19,1,111),_color("border"))
	_text(551,33,TYPES[_category]+"   /   REV "+item.rev,"accent",11)
	_text(551,59,item.title,"text_bright",18,size.x-570)
	_text(551,83,"Local controller firmware / existing POST verification." if _is_firmware() else item.effect,"text",12,size.x-570)
	_text(551,102,"Hold dish and end connections before service." if _is_firmware() else item.note,"text",12,size.x-570)
	_text(551,126,"CASSETTE  %02d / %s / %s" % [_selected+1,item.unit,"LOCAL SAMPLE" if item.sample else "LOCAL COPY"],"muted",11,size.x-570)
	draw_rect(Rect2(380,141,width,24),_color("panel_alt"))
	draw_rect(Rect2(380,164,width,1),_color("border"))
	var heading := "PACKAGE MANIFEST"
	if _is_firmware():
		heading = "CONFIRM FIRMWARE CHANGE" if confirming() else "COMPATIBLE TARGETS"
	elif _is_decoder():
		heading = "CONFIRM REMOVAL" if confirming() else ("OPERATOR TOOL / DECODER" if _decoder_open else "OPERATOR TOOL / LOCAL HOST")
	_text(391,157,heading,"text_bright",11)
	# The always-visible native RAM shortcut occupies the right band.
	if _is_firmware():
		_draw_firmware(item,width)
		return
	if _is_decoder():
		_draw_decoder(item,width)
		return
	_field(395,198,"SOURCE",item.source,244)
	_field(675,198,"RECEIVED",_stamp(item.received_at),size.x-698)
	draw_rect(Rect2(392,244,width-24,1),_color("border"))
	_field(395,275,"PACKAGE SIZE","%d BYTES" % item.size,244)
	_field(675,275,"ARCHIVE RECORD","READ" if item.read else "UNREAD",size.x-698)
	draw_rect(Rect2(382,size.y-89,width-4,1),_color("border"))
	var message := "Package stored on Meridian." if not item.sample else "Inspection sample. No supported local operation."
	if _is_upload():
		if _ram.is_empty():
			message = "Prepare local copy. No transmission."
		elif _ram_id() != selection():
			message = "UPLOAD RAM OCCUPIED / SELECT SOURCE TO CLEAR"
		elif _ram.busy:
			message = "RAM STAGED / RETURNING CASSETTE" if _ram.staged else "COPYING TO UPLOAD RAM"
		else:
			message = "STAGED / ORIGINAL RETAINED / NO ROUTE ASSIGNED"
		if not _feedback.is_empty():
			message = _feedback
	_text(392,size.y-68,message,"text_bright",12,size.x-405)
	draw_rect(Rect2(380,size.y-54,width,1),_color("border"))
	draw_rect(Rect2(380,size.y-48,width,36),_color("panel"))

func _draw_firmware(item: Dictionary, width: float) -> void:
	if confirming():
		_text(395,212,_target+"   /   BASELINE  >  REV "+String(item.rev),"text_bright",17,width-24)
		_text(395,248,"Commit firmware to the selected controller.")
		_text(395,270,"The controller restarts and runs its powered POST.")
		_text(395,292,"The original archive package remains unchanged.")
	else:
		var columns := [395.0,395.0+width*0.23,395.0+width*0.47,395.0+width*0.68]
		for i in columns.size():
			_text(columns[i],199,["UNIT","INSTALLED REV","PKG REV","CONTROLLER"][i],"muted",10)
		for i in _firmware_rows.size():
			var row := _firmware_rows[i]
			var y := 211+i*34
			if row.target == _target:
				draw_rect(Rect2(382,y,width-2,33),_color("active_bg"))
				draw_rect(Rect2(382,y,3,33),_color("accent"))
			draw_rect(Rect2(382,y+33,width-2,1),_color("border"))
			_text(columns[0],y+21,row.target,"text_bright",12)
			_text(columns[1],y+21,String(item.rev) if row.installed else "BASELINE","accent" if row.installed else "text",12)
			_text(columns[2],y+21,item.rev,"text",12)
			_text(columns[3],y+21,row.operation_state,"accent" if row.ready else "text",11,maxf(0,size.x-columns[3]-18))
		_text(395,302,"LOCAL SERVICE   /   "+(_target if not _target.is_empty() else "SELECT TARGET"),"muted",11,width-24)
	draw_rect(Rect2(382,size.y-89,width-4,1),_color("border"))
	var message := _feedback
	if confirming():
		message = "AWAITING CONFIRMATION"
	elif message.is_empty():
		var row := _target_row()
		if not row.is_empty() and row.installed:
			message = "REVISION INSTALLED / "+String(row.operation_state)
		else:
			message = _target_blocker() if not _target_blocker().is_empty() else "READY TO FLASH / CONTROLLER WILL RESTART"
	_text(392,size.y-68,message,"text_bright",12,width-24)
	draw_rect(Rect2(380,size.y-54,width,1),_color("border"))
	draw_rect(Rect2(380,size.y-48,width,36),_color("panel"))

func _draw_decoder(item: Dictionary, width: float) -> void:
	var message := _feedback
	if confirming():
		_text(395,213,"REMOVE RECORD DECODER?","text_bright",16,width-24)
		_text(395,246,"The archive package and decoded results are retained.")
		if message.is_empty():
			message = "AWAITING CONFIRMATION"
	elif _decoder_open:
		_text(395,199,"RETAINED INPUT   /   SEALED SAMPLE","muted",11)
		var inputs: Array = _decoder.get("inputs",[])
		for i in inputs.size():
			var entry: Dictionary = inputs[i]
			var y := 211+i*34
			draw_rect(Rect2(382,y,width-2,33),_color("active_bg" if entry.id == _input_id else "panel_alt"))
			if entry.id == _input_id:
				draw_rect(Rect2(382,y,3,33),_color("accent"))
			_text(395,y+21,entry.title,"text_bright",12,width*0.68)
			_text(395+width*0.73,y+21,"DECODED" if entry.decoded else "SEALED","accent" if entry.decoded else "muted",11,width*0.23)
		var keys: Dictionary = _decoder.get("keys",{})
		var key_ids: Array = keys.keys()
		var half := maxf(0,(size.x-394)/2.0)
		for i in key_ids.size():
			var x := 382+i*half
			draw_rect(Rect2(x,278,half-2,31),_color("active_bg" if key_ids[i] == _key_id else "panel_alt"))
			_text(x+10,298,String(keys[key_ids[i]]),"accent" if key_ids[i] == _key_id else "text",11,half-18)
		var selected := _decoder_input()
		if not selected.is_empty() and selected.decoded:
			_text(395,326,String(selected.result),"text_bright",11,width-24)
		if message.is_empty():
			message = "SELECT INPUT AND KEY" if not _decoder_can_process() else "READY TO DECODE / LOCAL SAMPLE"
	else:
		_field(395,198,"HOST","MERIDIAN / DATA",width-24)
		_field(395,252,"INSTALLED REVISION",item.rev if _decoder_installed() else "NONE",width-24)
		if message.is_empty():
			message = "DECODER READY" if _decoder_installed() else "PACKAGE STORED / INSTALL TO USE"
	draw_rect(Rect2(382,size.y-89,width-4,1),_color("border"))
	_text(392,size.y-68,message,"text_bright",11,width-24)
	draw_rect(Rect2(380,size.y-54,width,1),_color("border"))
	draw_rect(Rect2(380,size.y-48,width,36),_color("panel"))

func _stamp(seconds: int) -> String:
	return "T+%03d:%02d:%02d" % [floori(seconds/3600.0),floori(seconds/60.0)%60,seconds%60]
