extends Control
## Live distribution register and selected feeder instrument. All equipment
## values are reported by the model; selection and assignment mode are UI state.
signal navigation_requested(target: String)
signal slots_changed
signal pointer_command(action: String, target: String, value: Variant)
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
var _drag_id := ""
var _drag_kind := ""
var _drop := ""
var _drag_origin := Vector2.ZERO
var _drag_active := false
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
	cancel_drag()
	_pressed = ""
	_hover = ""
	queue_redraw()

# Only animate actual live contacts or delivered power. Throttle the small
# register redraw and stop entirely when hidden or electrically inactive.
func cancel_drag() -> bool:
	var had_drag := not _drag_id.is_empty()
	if had_drag:
		_pressed = ""
	_drag_id = ""
	_drag_kind = ""
	_drop = ""
	_drag_active = false
	if had_drag:
		queue_redraw()
	return had_drag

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
	draw_set_transform(canvas_origin(factor), 0.0, Vector2.ONE * factor)
	_font = get_theme_default_font()
	_ink = Palettes.color(palette_id, "text_bright")
	_accent = Palettes.color(palette_id, "accent")
	_muted = Palettes.color(palette_id, "muted")
	_border = Palettes.color(palette_id, "border")
	_warn = Palettes.color(palette_id, "warning")
	_active = Palettes.color(palette_id, "active_bg")
	_panel = Palettes.color(palette_id, "panel")
	_text(12, 26, "POWER DISTRIBUTION" if feeder_id.is_empty() else feeder_id + " / FEEDER CONTROL", 24, _ink)
	_text(12, 46, "ASSIGN " + selected_id + " / FROM " + feeder_id if assigning else "CONSUMER ALLOCATION / OPPORTUNISTIC", 12, _accent)
	if assigning:
		_draw_button(Rect2(800, 18, 148, 30), "CANCEL", "cancel_assignment")
		_right(782, 38, "CLICK DESTINATION TO APPLY", 12, _muted)
	if not feeder_id.is_empty() and not assigning:
		_draw_feeder_tabs()
	_line(Vector2(12, 56), Vector2(948, 56), _border)
	if feeder_id.is_empty() or assigning:
		_draw_selector()
	else:
		_draw_detail()
	if _drag_active:
		_draw_drop_preview()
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
		if _drag_active and _drag_kind == "consumer" and id != feeder_id:
			var rect := _tab_rect(i)
			_line(rect.position + Vector2(3, 2), rect.position + Vector2(rect.size.x - 3, 2), _accent, 2.0)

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

func _selector_rows() -> Array[Dictionary]:
	return _fixed_feeders() if assigning else _feeders

func _grip(rect: Rect2) -> void:
	for row in range(3):
		for column in range(2):
			draw_circle(rect.position + Vector2(7 + column * 5, rect.size.y * 0.5 - 5 + row * 5), 1.5, _muted)

func _draw_drop_preview() -> void:
	var rect := Rect2()
	if _drop.begins_with("feeder:"):
		var id := _drop.trim_prefix("feeder:")
		if feeder_id.is_empty():
			var i := _index(_selector_rows(), id)
			if i >= 0:
				rect = _selector_rect(i)
		else:
			var i := _index(_fixed_feeders(), id)
			if i >= 0:
				rect = _tab_rect(i)
	elif _drop.begins_with("consumer:"):
		var i := _index(_members, _drop.trim_prefix("consumer:")) - _first_row()
		if i >= 0 and i < ROWS:
			rect = _consumer_rect(i)
	if rect.has_area():
		draw_rect(rect, _accent, false, 2.0)
		# The rank drop moves to the anchor's former position: show the
		# insertion edge after it when moving down, before it when moving up.
		var items := _feeders if _drag_kind == "feeder" else _members
		var assignment := _drag_kind == "consumer" and _drop.begins_with("feeder:")
		if not assignment:
			var downward := _index(items, _drag_id) < _index(items, _drop.get_slice(":", 1))
			var edge := rect.position + Vector2(0, rect.size.y if downward else 0.0)
			_line(edge, edge + Vector2(rect.size.x, 0), _ink, 3.0)
	var caption := "DRAG " + _drag_id + " / NO VALID DESTINATION"
	if not _drop.is_empty():
		caption = ("ASSIGN " if _drag_kind == "consumer" and _drop.begins_with("feeder:") else "REORDER ") + _drag_id + " > " + _drop.get_slice(":", 1) + " / RELEASE TO APPLY"
	_text(12, 414, caption, 11, _accent)

func _draw_selector() -> void:
	_text(22, 85, "DESTINATION / PRIORITY" if assigning else "PRIORITY / HIGHEST FIRST", 12, _muted)
	_text(218, 85, "SOURCE / CONTACT", 13, _muted)
	_text(450, 85, "DELIVERY / RATING", 13, _muted)
	_right(935, 85, "SUPPLIED / DEMAND [kW]", 13, _muted)
	var fixed := _selector_rows()
	for i in range(fixed.size()):
		var f: Dictionary = fixed[i]
		var r := _selector_rect(i)
		var y := r.position.y
		var state := _state(f)
		var c := _warn if f.unserved_kw > EPS else (_accent if state == "LIVE" else _muted)
		var current: bool = assigning and f.id == feeder_id
		var hot: bool = _hover == "feeder:" + f.id
		draw_rect(r, _active if hot else _panel)
		draw_rect(r, _accent if hot else _border, false, 2.0 if hot else 1.0)
		if not assigning and _drag_active and _drag_id == f.id:
			draw_rect(r, _muted, false, 2.0)
		if not assigning:
			_grip(Rect2(16, y, 22, r.size.y))
		_text(43 if not assigning else 24, y + 25, "%02d / %s" % [_index(_feeders, f.id) + 1, f.id], 18, _muted if current else _ink)
		_text(43 if not assigning else 24, y + 48, ("CURRENT / LOCKED" if current else "ASSIGN HERE >") if assigning else "PRIORITY", 11, _muted if current or not hot else _accent)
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

func _first_row() -> int:
	return maxi(0, floori(float(_index(_members, selected_id)) / ROWS) * ROWS)

func _consumer_rect(i: int) -> Rect2:
	return Rect2(320, 108 + i * 43, 628, 40)

static func consumer_power(value: float) -> String:
	# Keep individual nonzero readings meaningful, including very small loads.
	if absf(value) < 1.0:
		return "%.0f W" % (value * 1000.0) if is_equal_approx(value * 1000.0, roundf(value * 1000.0)) else "%.1f W" % (value * 1000.0)
	return "%.2f kW" % value

func _bus_selector_rect(bus: String) -> Rect2:
	return Rect2(24 if bus == "A" else 168, 104, 122, 28)

func _feeder_contact_rect() -> Rect2:
	return Rect2(133, 147, 50, 30)

func _draw_detail() -> void:
	var f := _feeder()
	if f.is_empty():
		return
	var c := _warn if f.unserved_kw > EPS else (_accent if _state(f) == "LIVE" else _muted)
	draw_rect(Rect2(12, 67, 292, 338), _border, false)
	_text(24, 89, "// FEEDER / SUPPLY PATH", 13, _accent)
	for bus in ["A", "B"]:
		var rect := _bus_selector_rect(bus)
		var selected: bool = f.bus == bus
		var live: bool = _snapshot.buses[bus].energized
		_draw_button(rect, "BUS " + bus + (" / LIVE" if live else " / DEAD"), "bus:" + bus, selected, selected or not f.connected)
		var x := rect.get_center().x
		var color := _accent if live else _muted
		_line(Vector2(rect.position.x, 136), Vector2(rect.end.x, 136), color, 2)
		_line(Vector2(x, 136), Vector2(x, 142), color)
		if selected:
			_line(Vector2(x, 142), Vector2(158, 142), color, 2)
	_line(Vector2(158, 142), Vector2(158, 151), c)
	draw_circle(Vector2(158, 151), 2.5, c)
	draw_circle(Vector2(158, 168), 2.5, c)
	_line(Vector2(158, 151), Vector2(158 if f.connected else 172, 168), c, 2)
	_line(Vector2(158, 168), Vector2(158, 180), c)
	if _hover.begins_with("contact:"):
		draw_rect(_feeder_contact_rect(), _ink, false)
	draw_rect(Rect2(96, 180, 124, 38), c, false)
	_text(107, 204, f.id, 19, _ink)
	_text(24, 240, "CONTACT", 13, _muted)
	var state := _state(f)
	_right(290, 240, ("CL / " if f.connected else "OP / ") + state, 14, _live_color(c) if state == "LIVE" else c)
	if f.connected and f.served_kw > EPS:
		_flow_segment(158, 142, 180, _ink)
	_text(24, 255, "OPEN TO TRANSFER" if f.connected else "SELECT BUS TO TRANSFER", 10, _muted)
	_text(24, 274, "FEEDER ORDER", 13, _muted)
	_right(290, 274, "%02d / %02d" % [_index(_feeders, f.id) + 1, _feeders.size()], 14, _ink)
	_text(24, 286, "RATED", 13, _muted)
	_right(290, 286, "%.1f kW" % f.capacity_kw, 14, _ink)
	_text(24, 309, "REQUESTED", 13, _muted)
	_right(290, 309, "%.1f kW" % f.demand_kw, 14, _ink)
	_text(24, 332, "DELIVERED", 13, _muted)
	_right(290, 332, "%.1f kW" % f.served_kw, 14, c)
	_text(24, 355, "UNSERVED", 13, _muted)
	_right(290, 355, "%.1f kW" % f.unserved_kw, 14, c)
	_bar(Rect2(24, 372, 266, 15), f.served_kw, f.demand_kw, f.capacity_kw)
	_text(320, 86, "// PRIORITY / TOP FIRST", 13, _accent)
	_draw_button(Rect2(570, 70, 142, 26), "REASSIGN >", "assign:" + selected_id, false, not _selected().is_empty())
	_right(948, 86, "REQUEST / MIN / DELIVERED", 12, _muted)
	var start := _first_row()
	for i in range(mini(ROWS, _members.size() - start)):
		var item := _members[start + i]
		var r := _consumer_rect(i)
		var y := r.position.y
		var selected: bool = item.id == selected_id
		var color := _warn if item.unserved_kw > EPS else _ink
		draw_rect(r, _active if selected else _panel)
		draw_rect(r, _accent if selected or _hover == "consumer:" + item.id else _border, false, 2.0 if selected else 1.0)
		if _drag_active and _drag_id == item.id:
			draw_rect(r, _muted, false, 2.0)
		_grip(Rect2(324, y, 20, r.size.y))
		_text(350, y + 16, "%02d" % (start + i + 1), 14, _accent)
		_text(380, y + 16, String(item.id).left(27), 14, _ink)
		var description: String = item.get("description", item.id)
		_text(350, y + 33, (description + " / " + item.supply_status).left(47), 11, color)
		_right(940, y + 16, "%s / %s / %s" % [consumer_power(item.requested_kw), consumer_power(item.minimum_kw), consumer_power(item.delivered_kw)], 13, color)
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
	_text(320, 402, "DRAG GRIP: REORDER / DROP ON FEEDER TAB TO ASSIGN", 11, _muted)
	_draw_button(_page_rect(-1), "< PREV", "page:prev", false, _can_page(-1))
	_draw_button(_page_rect(1), "NEXT >", "page:next", false, _can_page(1))

func canvas_origin(factor: float) -> Vector2:
	# Preserve the left edge of the register when height limits its scale.
	# Drawing and input share this origin.
	return Vector2(0.0, (size.y - CANVAS.y * factor) * 0.5)

func _canvas_point(pos: Vector2) -> Vector2:
	var factor := minf(size.x / CANVAS.x, size.y / CANVAS.y)
	if factor <= 0.0:
		return Vector2(-1, -1)
	return (pos - canvas_origin(factor)) / factor

func _pointer_target(pos: Vector2) -> String:
	var v := _canvas_point(pos)
	if feeder_id.is_empty() or assigning:
		if assigning and Rect2(800, 18, 148, 30).has_point(v):
			return "cancel_assignment"
		var fixed := _selector_rows()
		for i in range(fixed.size()):
			if _selector_rect(i).has_point(v) and (not assigning or fixed[i].id != feeder_id):
				return "feeder:" + fixed[i].id
	else:
		var f := _feeder()
		if not f.is_empty():
			if _feeder_contact_rect().has_point(v):
				return "contact:" + ("open" if f.connected else "close")
			for bus in ["A", "B"]:
				if not f.connected and f.bus != bus and _bus_selector_rect(bus).has_point(v):
					return "bus:" + bus
		var fixed := _fixed_feeders()
		for i in range(fixed.size()):
			if _tab_rect(i).has_point(v) and fixed[i].id != feeder_id:
				return "feeder:" + fixed[i].id
		if Rect2(570, 70, 142, 26).has_point(v) and not _selected().is_empty():
			return "assign:" + selected_id
		if _page_rect(-1).has_point(v) and _can_page(-1):
			return "page:prev"
		if _page_rect(1).has_point(v) and _can_page(1):
			return "page:next"
		var start := _first_row()
		for i in range(mini(ROWS, _members.size() - start)):
			if _consumer_rect(i).has_point(v):
				return "consumer:" + _members[start + i].id
	return ""

func _start_drag(target: String, point: Vector2) -> void:
	if assigning:
		return
	if feeder_id.is_empty() and target.begins_with("feeder:") and point.x < 40:
		_drag_kind = "feeder"
		_drag_id = target.trim_prefix("feeder:")
	elif not feeder_id.is_empty() and target.begins_with("consumer:") and point.x < 348:
		_drag_kind = "consumer"
		_drag_id = target.trim_prefix("consumer:")
	if not _drag_id.is_empty():
		_drag_origin = point

func _valid_drop(target: String) -> String:
	if _drag_kind == "feeder" and target.begins_with("feeder:") and target != "feeder:" + _drag_id:
		return target
	if _drag_kind == "consumer":
		if target.begins_with("consumer:") and target != "consumer:" + _drag_id:
			return target
		if target.begins_with("feeder:") and target != "feeder:" + feeder_id:
			return target
	return ""

func _finish_drag(target: String) -> void:
	var destination := _valid_drop(target)
	var id := _drag_id
	var kind := _drag_kind
	cancel_drag()
	_pressed = ""
	if destination.is_empty():
		return
	var anchor := destination.get_slice(":", 1)
	if kind == "consumer" and destination.begins_with("feeder:"):
		pointer_command.emit("assign_consumer", id, anchor)
	else:
		pointer_command.emit("reorder_feeder" if kind == "feeder" else "reorder_consumer", id, anchor)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var target := _pointer_target(event.position)
		if not _drag_id.is_empty():
			if _canvas_point(event.position).distance_to(_drag_origin) > 6.0:
				_drag_active = true
			if _drag_active:
				_drop = _valid_drop(target)
				queue_redraw()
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
				if _drag_active:
					_drop = _valid_drop(_hover)
				queue_redraw()
				accept_event()
			return
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
		var target := _pointer_target(event.position)
		if event.pressed:
			cancel_drag()
			_pressed = target
			_start_drag(target, _canvas_point(event.position))
			if not target.is_empty():
				accept_event()
			return
		if _drag_active:
			accept_event()
			_finish_drag(target)
			return
		cancel_drag()
		var execute := not target.is_empty() and target == _pressed
		_pressed = ""
		if not execute:
			return
		accept_event()
		if target.begins_with("feeder:"):
			navigation_requested.emit(target.trim_prefix("feeder:"))
		elif target.begins_with("assign:"):
			set_assigning(true)
		elif target == "cancel_assignment":
			set_assigning(false)
		elif target == "page:prev":
			_page(-1)
		elif target == "page:next":
			_page(1)
		elif target.begins_with("consumer:"):
			select_consumer(target.trim_prefix("consumer:"))
		elif target.begins_with("contact:"):
			pointer_command.emit(target.trim_prefix("contact:"), feeder_id, null)
		elif target.begins_with("bus:"):
			pointer_command.emit("bus_a" if target == "bus:A" else "bus_b", feeder_id, null)
		_hover = _pointer_target(event.position)
		queue_redraw()
