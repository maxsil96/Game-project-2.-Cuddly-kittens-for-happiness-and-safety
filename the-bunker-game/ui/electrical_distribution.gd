extends Control
## Live distribution register and selected feeder instrument. All equipment
## values are reported by the model; selection and assignment mode are UI state.
signal navigation_requested(target: String)
signal slots_changed
const Palettes = preload("res://ui/palettes.gd")
const CANVAS := Vector2(960, 450)
const ROWS := 6
const EPS := 0.000001
var palette_id: String
var feeder_id: String
var selected_id := ""
var assigning := false
var _snapshot: Dictionary = {}
var _feeders: Array[Dictionary] = []
var _members: Array[Dictionary] = []
var _result := "COMMAND CHANNEL READY"
var _accepted := true
var _pressed := ""
var _hover := ""
var _phase := 0.0
var _redraw_elapsed := 0.0
var _font: Font
var _ink: Color
var _accent: Color
var _muted: Color
var _border: Color
var _warn: Color
var _active: Color
var _panel: Color

func _init(palette: String, target: String = "") -> void:
	palette_id = palette
	feeder_id = target
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true

func _ready() -> void:
	resized.connect(queue_redraw)
	mouse_exited.connect(_clear_pointer)
	visibility_changed.connect(_update_activity)
	set_process(false)

func _clear_pointer() -> void:
	_pressed = ""
	_hover = ""
	queue_redraw()

# Only animate actual live contacts or delivered power. Throttle the small
# register redraw and stop entirely when hidden or electrically inactive.
func _update_activity() -> void:
	var active := false
	if is_visible_in_tree():
		for f in _feeders:
			if not feeder_id.is_empty() and not assigning and f.id != feeder_id:
				continue
			if _state(f) == "LIVE" or f.served_kw > EPS:
				active = true
				break
	set_process(active)

func _process(delta: float) -> void:
	_phase = fmod(_phase + delta, 120.0)
	_redraw_elapsed += delta
	if _redraw_elapsed >= 1.0 / 20.0:
		_redraw_elapsed = 0.0
		queue_redraw()

func _live_color(base: Color) -> Color:
	# Never blink the text off: preserve contrast in all four palettes.
	var pulse := 0.5 + 0.5 * sin(_phase * TAU / 2.4)
	return base.lerp(_muted, 0.30 * (1.0 - pulse))

func _flow_segment(x: float, top: float, bottom: float, color: Color) -> void:
	# Short downward traces, clipped to the actual closed supply path.
	var phase := fmod(_phase * 26.0, 24.0)
	for i in range(-1, ceili((bottom - top) / 24.0) + 1):
		var y := top + phase + i * 24.0
		var a := maxf(top, y)
		var b := minf(bottom, y + 7.0)
		if b > a:
			_line(Vector2(x, a), Vector2(x, b), color, 2.2)

func _less(a: Dictionary, b: Dictionary) -> bool:
	return String(a.id) < String(b.id) if a.priority == b.priority else a.priority < b.priority

func refresh(snapshot: Dictionary) -> void:
	if snapshot == _snapshot:
		return
	_snapshot = snapshot
	_feeders.clear()
	_members.clear()
	for feeder in snapshot.feeders:
		_feeders.append(feeder)
		if feeder.id == feeder_id:
			for consumer in snapshot.consumers:
				if consumer.feeder_id == feeder_id:
					_members.append(consumer)
	_feeders.sort_custom(_less)
	_members.sort_custom(_less)
	if _index(_members, selected_id) < 0:
		selected_id = _members[0].id if not _members.is_empty() else ""
		assigning = false
	_update_activity()
	queue_redraw()
	slots_changed.emit()

func _index(items: Array[Dictionary], id: String) -> int:
	for i in range(items.size()):
		if items[i].id == id:
			return i
	return -1

func _feeder() -> Dictionary:
	var i := _index(_feeders, feeder_id)
	return {} if i < 0 else _feeders[i]

func _selected() -> Dictionary:
	var i := _index(_members, selected_id)
	return {} if i < 0 else _members[i]

func _fixed_feeders() -> Array[Dictionary]:
	var result := _feeders.duplicate()
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a.id) < String(b.id))
	return result

func _cmd(caption: String, action: String, target: String = "", value: Variant = null) -> Dictionary:
	return {"caption": caption, "action": action, "target": target, "value": value}

func command_slots() -> Dictionary:
	var slots := {}
	if feeder_id.is_empty() or assigning:
		var fixed := _fixed_feeders()
		for i in range(fixed.size()):
			var id: String = fixed[i].id
			if not assigning or id != feeder_id:
				slots[i] = _cmd(id, "destination" if assigning else "inspect", id)
		slots[7] = _cmd("CANCEL" if assigning else "BACK", "back")
		return slots
	var f := _feeder()
	if f.is_empty():
		slots[7] = _cmd("BACK", "back")
		return slots
	var i := _index(_members, selected_id)
	var fi := _index(_feeders, feeder_id)
	if i > 0:
		slots[0] = _cmd("PREV", "select", _members[i - 1].id)
		slots[2] = _cmd("PRI UP", "move_consumer", selected_id, -1)
	if i >= 0 and i < _members.size() - 1:
		slots[1] = _cmd("NEXT", "select", _members[i + 1].id)
		slots[3] = _cmd("PRI DOWN", "move_consumer", selected_id, 1)
	if i >= 0:
		slots[4] = _cmd("ASSIGN", "assign")
	slots[5] = _cmd("OPEN" if f.connected else "CLOSE", "open" if f.connected else "close", feeder_id)
	if not f.connected:
		slots[6] = _cmd("TO BUS B" if f.bus == "A" else "TO BUS A", "bus_b" if f.bus == "A" else "bus_a", feeder_id)
	slots[7] = _cmd("BACK", "back")
	if fi > 0:
		slots[8] = _cmd("FDR UP", "move_feeder", feeder_id, -1)
	if fi >= 0 and fi < _feeders.size() - 1:
		slots[9] = _cmd("FDR DOWN", "move_feeder", feeder_id, 1)
	return slots

func select_consumer(id: String) -> void:
	if _index(_members, id) < 0:
		return
	selected_id = id
	queue_redraw()
	slots_changed.emit()

func set_assigning(value: bool) -> void:
	assigning = value and not _selected().is_empty()
	_clear_pointer()
	_update_activity()
	queue_redraw()
	slots_changed.emit()

func show_result(result: Dictionary) -> void:
	_result = result.message
	_accepted = result.accepted
	queue_redraw()

func _text(x: float, y: float, value: String, size_px: int, color: Color) -> void:
	draw_string(_font, Vector2(x, y), value, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, color)

func _right(x: float, y: float, value: String, size_px: int, color: Color) -> void:
	_text(x - _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x, y, value, size_px, color)

func _line(a: Vector2, b: Vector2, color: Color, width: float = 1.0) -> void:
	draw_line(a, b, color, width, true)

func _bar(rect: Rect2, delivered: float, requested: float, rating: float) -> void:
	var segments := 20
	var step := rect.size.x / segments
	var req := clampf(requested / maxf(rating, EPS), 0.0, 1.0)
	var got := clampf(delivered / maxf(rating, EPS), 0.0, 1.0)
	for i in range(segments):
		var r := Rect2(rect.position + Vector2(i * step, 0), Vector2(step - 2, rect.size.y))
		draw_rect(r, _border, false)
		var needed := clampf(req * segments - i, 0.0, 1.0)
		var supplied := clampf(got * segments - i, 0.0, 1.0)
		if needed > 0.0:
			draw_rect(Rect2(r.position, Vector2(r.size.x * needed, r.size.y)), _warn if delivered + EPS < requested else _muted)
		if supplied > 0.0:
			draw_rect(Rect2(r.position, Vector2(r.size.x * supplied, r.size.y)), _accent)

func _state(f: Dictionary) -> String:
	if not f.connected:
		return "OPEN"
	if not _snapshot.buses[f.bus].energized:
		return "DEAD"
	if f.unserved_kw > EPS:
		return "DEFICIT"
	return "LIVE"

func _draw() -> void:
	var factor := minf(size.x / CANVAS.x, size.y / CANVAS.y)
	if factor <= 0.0 or _snapshot.is_empty():
		return
	draw_set_transform((size - CANVAS * factor) * 0.5, 0.0, Vector2.ONE * factor)
	_font = get_theme_default_font()
	_ink = Palettes.color(palette_id, "text_bright")
	_accent = Palettes.color(palette_id, "accent")
	_muted = Palettes.color(palette_id, "muted")
	_border = Palettes.color(palette_id, "border")
	_warn = Palettes.color(palette_id, "warning")
	_active = Palettes.color(palette_id, "active_bg")
	_panel = Palettes.color(palette_id, "panel")
	_text(12, 26, "POWER DISTRIBUTION" if feeder_id.is_empty() else feeder_id + " / FEEDER CONTROL", 24, _ink)
	_text(12, 46, "SELECT DESTINATION / " + selected_id if assigning else "CONSUMER ALLOCATION / OPPORTUNISTIC", 12, _accent)
	if not feeder_id.is_empty() and not assigning:
		_draw_feeder_tabs()
	_right(948, 27, "%.1f / %.1f kW  SERVED / REQUESTED" % [_snapshot.served_kw, _snapshot.demand_kw], 13, _ink)
	_line(Vector2(12, 56), Vector2(948, 56), _border)
	if feeder_id.is_empty() or assigning:
		_draw_selector()
	else:
		_draw_detail()
	_line(Vector2(12, 419), Vector2(948, 419), _border)
	_text(12, 439, _result, 13, _accent if _accepted else _warn)
	draw_set_transform(Vector2.ZERO)

func _tab_rect(i: int) -> Rect2:
	return Rect2(510 + i * 110, 32, 106, 21)

func _draw_button(rect: Rect2, caption: String, key: String, selected: bool = false, enabled: bool = true) -> void:
	var hot := enabled and _hover == key
	draw_rect(rect, _active if selected or hot else _panel)
	draw_rect(rect, _accent if selected or hot else _border, false)
	var color := _ink if enabled or selected else _muted
	var width := _font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	_text(rect.get_center().x - width * 0.5, rect.get_center().y + 4, caption, 12, color)

func _draw_feeder_tabs() -> void:
	var fixed := _fixed_feeders()
	for i in range(fixed.size()):
		var id: String = fixed[i].id
		_draw_button(_tab_rect(i), id, "feeder:" + id, id == feeder_id, id != feeder_id)

func _page_rect(direction: int) -> Rect2:
	return Rect2(732 if direction < 0 else 842, 375, 106, 27)

func _can_page(direction: int) -> bool:
	var next := _first_row() + direction * ROWS
	return not assigning and not feeder_id.is_empty() and next >= 0 and next < _members.size()

func _page(direction: int) -> void:
	if _can_page(direction):
		# Select the first consumer on the new page. Existing MFD selection
		# follows that same stable ID; browsing never changes priorities.
		select_consumer(_members[_first_row() + direction * ROWS].id)

func _selector_rect(i: int) -> Rect2:
	return Rect2(12, 104 + i * 72, 936, 66)

func _draw_selector() -> void:
	_text(22, 85, "FEEDER / ORDER", 13, _muted)
	_text(218, 85, "SOURCE / CONTACT", 13, _muted)
	_text(450, 85, "DELIVERY / RATING", 13, _muted)
	_right(935, 85, "SUPPLIED / DEMAND [kW]", 13, _muted)
	var fixed := _fixed_feeders()
	for i in range(fixed.size()):
		var f: Dictionary = fixed[i]
		var r := _selector_rect(i)
		var y := r.position.y
		var state := _state(f)
		var c := _warn if f.unserved_kw > EPS else (_accent if state == "LIVE" else _muted)
		draw_rect(r, _active if assigning and f.id == feeder_id else _panel)
		draw_rect(r, _accent if _hover == "feeder:" + f.id else _border, false)
		_text(24, y + 25, f.id, 20, _ink)
		_text(24, y + 48, "ORDER %02d" % (_index(_feeders, f.id) + 1), 12, _muted)
		_line(Vector2(218, y + 15), Vector2(364, y + 15), _accent if _snapshot.buses[f.bus].energized else _muted, 2)
		_line(Vector2(291, y + 15), Vector2(291, y + 25), c)
		_line(Vector2(291, y + 25), Vector2(291 if f.connected else 301, y + 38), c)
		_line(Vector2(291, y + 38), Vector2(291, y + 45), c)
		_text(218, y + 60, "BUS " + f.bus, 12, _ink)
		_right(364, y + 60, state, 12, _live_color(c) if state == "LIVE" else c)
		if f.connected and f.served_kw > EPS:
			_flow_segment(291, y + 16, y + 45, _ink)
		_bar(Rect2(450, y + 16, 252, 15), f.served_kw, f.demand_kw, f.capacity_kw)
		_text(450, y + 48, "LIMIT %.0f kW" % f.capacity_kw, 12, _muted)
		_right(935, y + 28, "%.1f / %.1f" % [f.served_kw, f.demand_kw], 18, c)
		var count := 0
		for consumer in _snapshot.consumers:
			if consumer.feeder_id == f.id:
				count += 1
		_right(935, y + 50, "%d CONSUMERS" % count, 12, _muted)
		if assigning and f.id == feeder_id:
			_text(115, y + 48, "CURRENT", 11, _ink)

func _first_row() -> int:
	return maxi(0, floori(float(_index(_members, selected_id)) / ROWS) * ROWS)

func _consumer_rect(i: int) -> Rect2:
	return Rect2(320, 108 + i * 43, 628, 40)

func _draw_detail() -> void:
	var f := _feeder()
	if f.is_empty():
		return
	var c := _warn if f.unserved_kw > EPS else (_accent if _state(f) == "LIVE" else _muted)
	draw_rect(Rect2(12, 67, 292, 338), _border, false)
	_text(24, 89, "// FEEDER / SUPPLY PATH", 13, _accent)
	_text(24, 116, "BUS " + f.bus, 16, _ink)
	_line(Vector2(24, 129), Vector2(290, 129), _accent if _snapshot.buses[f.bus].energized else _muted, 3)
	_line(Vector2(158, 129), Vector2(158, 146), c)
	draw_circle(Vector2(158, 146), 2.5, c)
	draw_circle(Vector2(158, 167), 2.5, c)
	_line(Vector2(158, 146), Vector2(158 if f.connected else 172, 167), c, 2)
	_line(Vector2(158, 167), Vector2(158, 180), c)
	draw_rect(Rect2(96, 180, 124, 38), c, false)
	_text(107, 204, f.id, 19, _ink)
	_text(24, 240, "CONTACT", 13, _muted)
	var state := _state(f)
	_right(290, 240, ("CL / " if f.connected else "OP / ") + state, 14, _live_color(c) if state == "LIVE" else c)
	if f.connected and f.served_kw > EPS:
		_flow_segment(158, 129, 180, _ink)
	_text(24, 263, "FEEDER ORDER", 13, _muted)
	_right(290, 263, "%02d / %02d" % [_index(_feeders, f.id) + 1, _feeders.size()], 14, _ink)
	_text(24, 286, "RATED", 13, _muted)
	_right(290, 286, "%.1f kW" % f.capacity_kw, 14, _ink)
	_text(24, 309, "REQUESTED", 13, _muted)
	_right(290, 309, "%.1f kW" % f.demand_kw, 14, _ink)
	_text(24, 332, "DELIVERED", 13, _muted)
	_right(290, 332, "%.1f kW" % f.served_kw, 14, c)
	_text(24, 355, "UNSERVED", 13, _muted)
	_right(290, 355, "%.1f kW" % f.unserved_kw, 14, c)
	_bar(Rect2(24, 372, 266, 15), f.served_kw, f.demand_kw, f.capacity_kw)
	_text(320, 86, "// CONSUMER REGISTER / PRIORITY ORDER", 13, _accent)
	_right(948, 86, "REQ / MIN / DEL [kW]", 12, _muted)
	var start := _first_row()
	for i in range(mini(ROWS, _members.size() - start)):
		var item := _members[start + i]
		var r := _consumer_rect(i)
		var y := r.position.y
		var selected: bool = item.id == selected_id
		var color := _warn if item.unserved_kw > EPS else _ink
		draw_rect(r, _active if selected else _panel)
		draw_rect(r, _accent if selected or _hover == "consumer:" + item.id else _border, false)
		_text(329, y + 16, "%02d %s" % [start + i + 1, String(item.id).left(30)], 14, _ink)
		_text(329, y + 33, ("RESIDUAL / " if item.residual else "") + item.supply_status, 11, color)
		_right(940, y + 16, "%.1f / %.1f / %.1f" % [item.requested_kw, item.minimum_kw, item.delivered_kw], 14, color)
		_bar(Rect2(720, y + 24, 220, 8), item.delivered_kw, item.requested_kw, item.requested_kw)
		if item.delivered_kw > EPS:
			# Activity marker indicates delivered power, not merely a request.
			draw_circle(Vector2(704, y + 28), 3.0, _live_color(_accent))
	if _members.is_empty():
		_text(331, 137, "NO REGISTERED CONSUMERS", 15, _muted)
		_text(331, 160, "Assign a consumer from another feeder.", 13, _muted)
	var page_count := maxi(1, ceili(float(_members.size()) / ROWS))
	var page_number := floori(float(start) / ROWS) + 1
	_text(320, 386, "PAGE %02d / %02d   |   %d CONSUMERS" % [page_number, page_count, _members.size()], 12, _muted)
	_text(320, 402, "WHEEL: PAGE   /   RIGHT RAIL: FEEDER ORDER", 11, _muted)
	_draw_button(_page_rect(-1), "< PREV", "page:prev", false, _can_page(-1))
	_draw_button(_page_rect(1), "NEXT >", "page:next", false, _can_page(1))

func _canvas_point(pos: Vector2) -> Vector2:
	var factor := minf(size.x / CANVAS.x, size.y / CANVAS.y)
	if factor <= 0.0:
		return Vector2(-1, -1)
	return (pos - (size - CANVAS * factor) * 0.5) / factor

func _pointer_target(pos: Vector2) -> String:
	var v := _canvas_point(pos)
	if feeder_id.is_empty() or assigning:
		var fixed := _fixed_feeders()
		for i in range(fixed.size()):
			if _selector_rect(i).has_point(v) and (not assigning or fixed[i].id != feeder_id):
				return "feeder:" + fixed[i].id
	else:
		var fixed := _fixed_feeders()
		for i in range(fixed.size()):
			if _tab_rect(i).has_point(v) and fixed[i].id != feeder_id:
				return "feeder:" + fixed[i].id
		if _page_rect(-1).has_point(v) and _can_page(-1):
			return "page:prev"
		if _page_rect(1).has_point(v) and _can_page(1):
			return "page:next"
		var start := _first_row()
		for i in range(mini(ROWS, _members.size() - start)):
			if _consumer_rect(i).has_point(v):
				return "consumer:" + _members[start + i].id
	return ""

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var target := _pointer_target(event.position)
		if _hover != target:
			_hover = target
			queue_redraw()
		return
	if event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			if event.pressed and not feeder_id.is_empty() and not assigning and Rect2(320, 94, 628, 311).has_point(_canvas_point(event.position)):
				_pressed = ""
				_page(-1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
				_hover = _pointer_target(event.position)
				queue_redraw()
				accept_event()
			return
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
		var target := _pointer_target(event.position)
		if event.pressed:
			_pressed = target
			return
		var execute := not target.is_empty() and target == _pressed
		_pressed = ""
		if not execute:
			return
		accept_event()
		if target.begins_with("feeder:"):
			navigation_requested.emit(target.trim_prefix("feeder:"))
		elif target == "page:prev":
			_page(-1)
		elif target == "page:next":
			_page(1)
		elif target.begins_with("consumer:"):
			select_consumer(target.trim_prefix("consumer:"))
		_hover = _pointer_target(event.position)
		queue_redraw()
