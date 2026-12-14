extends Control
## DATA's retained software index. Package indices are local to one publication.
## The archive ID, never a bay number, survives a refresh or leaves this view.
signal changed
signal view_record(id: String)
signal flash_requested(package: String, target: String)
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

func _init(palette: String, previous: Dictionary) -> void:
	_palette = palette
	_choose_initial = not previous.has("category")
	_category = clampi(previous.get("category",0),0,Bank.CATEGORIES.size()-1)
	_remembered = previous.get("selections",{}).duplicate()
	_target = previous.get("firmware_target","")
	size_flags_vertical = SIZE_EXPAND_FILL
	mouse_filter = MOUSE_FILTER_STOP
	clip_contents = true
	bank.size = BANK_SIZE
	bank.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(bank)
	for i in Bank.CATEGORIES.size():
		_tabs.append(_hit(Bank.tab(i),_choose_group.bind(i)))
	for i in Bank.PAGE_SIZE:
		_bays.append(_hit(Bank.slot(i),_select_bay.bind(i)))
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
	_add_flat_command(_cancel, "CANCEL", cancel_confirmation, false)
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
	_flash.position = Vector2(380 if confirming() else right,y)
	_flash.size = Vector2(146,36)
	_cancel.position = Vector2(right,y)
	_cancel.size = Vector2(146,36)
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
	return {"category":_category,"selections":_remembered.duplicate(),"firmware_target":_target}

func publish(items: Array[Dictionary]) -> void:
	if items == _items and not _counts.is_empty():
		return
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
	if not _confirmation.is_empty() and not _target_blocker().is_empty():
		_feedback = _target_blocker()
		_confirmation.clear()
	_sync()

func confirming() -> bool:
	return not _confirmation.is_empty()

func confirmation_context() -> Array:
	return _confirmation.duplicate()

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
	if not _is_firmware() or confirming() or index >= _firmware_rows.size():
		return
	_target = _firmware_rows[index].target
	_feedback = ""
	_sync()

func _flash_pressed() -> void:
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
	_confirmation.clear()
	_feedback = ""

func _choose_group(group: int) -> void:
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
		_leave_confirmation()
		_selected = rows[start]
		_sync()

func _select_bay(slot: int) -> void:
	if slot < bank.slots.size():
		_leave_confirmation()
		_selected = bank.slots[slot]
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
		if _items[i].id == FIRMWARE_PACKAGE:
			var installed := _firmware_rows.filter(func(row: Dictionary) -> bool: return row.installed).size()
			_levels[i] = float(installed)/_firmware_rows.size() if not _firmware_rows.is_empty() else 0.0
			_states[i] = "%d/%d INSTALLED" % [installed,_firmware_rows.size()] if installed > 0 else "STORED"
	# A disappearing/replaced identity cannot retain a confirmation.
	if confirming() and _confirmation != [selection(),_target]:
		_leave_confirmation()
	bank.configure(_palette,_selected,slots,_category,_page,_counts,_items,_states,_levels)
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
	_record.visible = _selected >= 0 and not confirming()
	_record.set_command_binding(["record",selection()] if _record.visible else [])
	var firmware := _is_firmware()
	for i in _targets.size():
		var button := _targets[i]
		button.visible = firmware and not confirming() and i < _firmware_rows.size()
		button.set_command_binding(["target",selection(),_firmware_rows[i].target] if button.visible else [])
	_flash.visible = firmware
	_flash.disabled = not firmware or not _target_blocker().is_empty()
	_flash.text = "CONFIRM FLASH" if confirming() else "FLASH"
	_flash.mouse_default_cursor_shape = CURSOR_ARROW if _flash.disabled else CURSOR_POINTING_HAND
	_flash.set_command_binding(["confirm" if confirming() else "review",selection(),_target] if not _flash.disabled else [])
	_cancel.visible = confirming()
	_cancel.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_cancel.set_command_binding(["cancel",_confirmation] if confirming() else [])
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
	_text(551,126,"CASSETTE  %02d   /   %s" % [_selected+1,item.unit],"muted",11,size.x-570)
	draw_rect(Rect2(380,141,width,24),_color("panel_alt"))
	draw_rect(Rect2(380,164,width,1),_color("border"))
	_text(391,157,"CONFIRM FIRMWARE CHANGE" if confirming() else ("COMPATIBLE TARGETS" if _is_firmware() else "PACKAGE MANIFEST"),"text_bright",11)
	_text(size.x-124,157,"LOCAL SAMPLE" if item.sample else "LOCAL COPY","accent",11)
	if _is_firmware():
		_draw_firmware(item,width)
		return
	_field(395,198,"SOURCE",item.source,244)
	_field(675,198,"RECEIVED",_stamp(item.received_at),size.x-698)
	draw_rect(Rect2(392,244,width-24,1),_color("border"))
	_field(395,275,"PACKAGE SIZE","%d BYTES" % item.size,244)
	_field(675,275,"ARCHIVE RECORD","READ" if item.read else "UNREAD",size.x-698)
	draw_rect(Rect2(382,size.y-89,width-4,1),_color("border"))
	var message := "Package stored on Meridian." if not item.sample else "Inspection sample. No supported local operation."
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

func _stamp(seconds: int) -> String:
	return "T+%03d:%02d:%02d" % [floori(seconds/3600.0),floori(seconds/60.0)%60,seconds%60]
