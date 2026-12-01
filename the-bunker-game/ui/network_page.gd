extends VBoxContainer
## A schematic, not geographic coordinates. All operational marks use model readings.
signal selection_changed
const Palettes = preload("res://ui/palettes.gd")

class NetworkMap extends Control:
	signal selected(kind: String, id: String)
	const Colors = preload("res://ui/palettes.gd")
	const StationDiagram = preload("res://ui/station_link_diagram.gd")
	const CANVAS := Vector2(960, 330)
	const STATION_RECT := Rect2(38, 185, 112, 112)
	const GROUND := [Vector2(10, 137), Vector2(690, 101), Vector2(950, 270), Vector2(202, 321)]
	var palette_id := "amber"
	var snapshot: Dictionary = {}
	var predictions: Dictionary = {}
	var selection_kind := "node"
	var selection_id := "MERIDIAN"
	var preview_edges: Array = []
	var _scale_factor := 1.0
	var _origin := Vector2.ZERO
	var _hit_nodes: Dictionary = {}
	var _hit_edges: Dictionary = {}
	var _hit_uplinks: Dictionary = {}

	func refresh(value: Dictionary, contacts: Array[Dictionary], kind: String, id: String) -> void:
		snapshot = value
		predictions.clear()
		for contact in contacts:
			predictions[contact.id] = contact
		selection_kind = kind
		selection_id = id
		queue_redraw()

	func _point(id: String) -> Vector2:
		if id == "MERIDIAN":
			return STATION_RECT.position + STATION_RECT.size * (StationDiagram.ART_COMMS_ANCHOR / StationDiagram.ART_SIZE)
		var definition: Dictionary = snapshot.nodes[id].definition
		var p: Vector2 = definition.position
		if definition.kind == "ORBITAL":
			if definition.has("orbital_id"):
				var serial := int(String(definition.orbital_id).get_slice("-", 1)) - 1
				return Vector2(30.0 + float(serial) * 42.8, 43.0)
			return Vector2(p.x * 960.0, 43.0)
		return Vector2(65.0 + p.x * 880.0, 95.0 + p.y * 260.0)

	func _label(at: Vector2, value: String, ink: Color, font_size: int = 13) -> void:
		draw_string(get_theme_default_font(), at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)

	func _duration(seconds: int) -> String:
		return "%02d:%02d" % [floori(float(seconds) / 60.0), seconds % 60]

	func _dash(a: Vector2, b: Vector2, ink: Color, width: float = 1.0, dash: float = 6.0) -> void:
		var length := a.distance_to(b)
		if length < 0.1:
			return
		var direction := (b - a) / length
		var offset := 0.0
		while offset < length:
			draw_line(a + direction * offset, a + direction * minf(length, offset + dash), ink, width, true)
			offset += dash * 2.0

	func _brackets(p: Vector2, r: float, ink: Color) -> void:
		for x in [-1.0, 1.0]:
			for y in [-1.0, 1.0]:
				var corner := p + Vector2(x, y) * r
				draw_line(corner, corner - Vector2(x * 7, 0), ink, 2.0)
				draw_line(corner, corner - Vector2(0, y * 7), ink, 2.0)

	func _glyph(kind: String, p: Vector2, ink: Color, fill: Color) -> void:
		match kind:
			"ORBITAL":
				draw_rect(Rect2(p - Vector2(9, 12), Vector2(18, 24)), fill)
				draw_rect(Rect2(p - Vector2(9, 12), Vector2(18, 24)), ink, false, 1.6)
				for x in [-31.0, 14.0]:
					draw_rect(Rect2(p + Vector2(x, -7), Vector2(17, 14)), fill)
					draw_rect(Rect2(p + Vector2(x, -7), Vector2(17, 14)), ink, false, 1.3)
					draw_line(p + Vector2(x + 8.5, -7), p + Vector2(x + 8.5, 7), ink)
				draw_line(p + Vector2(-14, 0), p + Vector2(-9, 0), ink)
				draw_line(p + Vector2(9, 0), p + Vector2(14, 0), ink)
			"WEATHER":
				draw_circle(p, 15, fill)
				draw_arc(p, 15, 0, TAU, 32, ink, 1.6, true)
				draw_polyline(PackedVector2Array([p+Vector2(-10,3), p+Vector2(-5,-4), p, p+Vector2(5,5), p+Vector2(10,-3)]), ink, 1.5, true)
			_:
				var shape := PackedVector2Array([p+Vector2(0,-16), p+Vector2(15,12), p+Vector2(-15,12)])
				draw_colored_polygon(shape, fill)
				shape.append(shape[0])
				draw_polyline(shape, ink, 1.6, true)
				draw_line(p + Vector2(0,-7), p + Vector2(0,7), ink, 1.3)
				draw_line(p + Vector2(-6,2), p + Vector2(6,2), ink, 1.3)

	func _draw() -> void:
		if snapshot.is_empty() or size.x <= 0.0 or size.y <= 0.0:
			return
		_scale_factor = minf(size.x / CANVAS.x, size.y / CANVAS.y)
		_origin = (size - CANVAS * _scale_factor) * 0.5
		draw_set_transform(_origin, 0.0, Vector2.ONE * _scale_factor)
		var border := Colors.color(palette_id, "border")
		var muted := Colors.color(palette_id, "muted")
		var bright := Colors.color(palette_id, "text_bright")
		var accent := Colors.color(palette_id, "accent")
		var warning := Colors.color(palette_id, "warning")
		var fill := Colors.color(palette_id, "panel")
		_hit_nodes.clear()
		_hit_edges.clear()
		_hit_uplinks.clear()
		draw_colored_polygon(PackedVector2Array(GROUND), fill)
		var outline := PackedVector2Array(GROUND)
		outline.append(outline[0])
		draw_polyline(outline, border, 1.0, true)
		for i in range(1, 10):
			var t := float(i) / 10.0
			draw_line(GROUND[0].lerp(GROUND[3], t), GROUND[1].lerp(GROUND[2], t), border, 0.6, true)
			draw_line(GROUND[0].lerp(GROUND[1], t), GROUND[3].lerp(GROUND[2], t), border, 0.6, true)
		if predictions.size() > 2:
			draw_rect(Rect2(7, 5, 946, 79), border, false, 1.0)
			_label(Vector2(14, 19), "// ORBITAL DIRECTORY / GEOMETRIC CONTACTS", muted, 11)
		else:
			draw_polyline(PackedVector2Array([Vector2(580, 6),Vector2(950,6),Vector2(950,96),Vector2(580,96)]), border, 1)
			_label(Vector2(586, 19), "// ORBITAL CONTACTS / PREDICTED", muted, 11)
			_label(Vector2(12, 20), "GROUND NETWORK / NTS", muted, 13)
		var active_edges := {}
		var active_uplinks := {}
		var selected_path: Dictionary = {}
		for id in snapshot.nodes:
			var node: Dictionary = snapshot.nodes[id]
			if node.status != "REACHABLE":
				continue
			for edge in node.path.get("edges", []):
				active_edges[edge] = true
			active_uplinks[node.path.get("uplink", "")] = true
			if selection_kind == "node" and selection_id == id:
				selected_path = node.path
		for id in snapshot.edges:
			var edge: Dictionary = snapshot.edges[id]
			var a := _point(edge.a)
			var b := _point(edge.b)
			_hit_edges[id] = [a,b]
			var is_selected: bool = (selection_kind == "edge" and selection_id == id) or id in selected_path.get("edges", []) or id in preview_edges
			var ink := bright if is_selected else (accent if active_edges.has(id) else (muted if edge.configured and edge.predicted else border))
			if active_edges.has(id):
				draw_line(a, b, ink, 3.0 if is_selected else 1.8, true)
			else:
				_dash(a, b, ink, 2.2 if is_selected else 1.2, 8.0 if edge.configured else 3.0)
			var mid := (a + b) * 0.5
			if (not edge.has("orbital_id") and not edge.has("crosslink")) or is_selected or active_edges.has(id):
				draw_rect(Rect2(mid - Vector2(17, 9), Vector2(34,18)), fill)
				_label(mid + Vector2(-13,4), id, ink, 11)
		for link in snapshot.uplinks:
			if not link.configured or not snapshot.nodes.has(link.target):
				continue
			var a := _point("MERIDIAN")
			var b := _point(link.target)
			var offset := Vector2(0, 0) if link.id == "HF-01" or link.id == "SAT-LR" else Vector2(0, -7 if link.id == "SAT-01" else 7)
			a += offset
			b += offset
			_hit_uplinks[link.id] = [a,b]
			var is_selected: bool = (selection_kind == "uplink" and selection_id == link.id) or selected_path.get("uplink", "") == link.id
			var ink := bright if is_selected else (accent if link.linked else muted)
			if link.linked:
				draw_line(a,b,ink,3.0 if is_selected else 1.8,true)
			else:
				_dash(a,b,ink,1.4)
			var mid := a.lerp(b, 0.30)
			draw_rect(Rect2(mid - Vector2(24,9),Vector2(48,18)),fill)
			_label(mid + Vector2(-21,4),link.id,ink,11)
		draw_texture_rect(StationDiagram.EXTERIOR, STATION_RECT, false, bright)
		_hit_nodes["MERIDIAN"] = STATION_RECT
		_label(Vector2(25, 309), "MERIDIAN", bright, 14)
		if selection_kind == "node" and selection_id == "MERIDIAN":
			_brackets(STATION_RECT.get_center(), 57, bright)
		for id in snapshot.nodes:
			var node: Dictionary = snapshot.nodes[id]
			var p := _point(id)
			var orbital: bool = node.definition.kind == "ORBITAL"
			var ink := accent if node.status == "REACHABLE" else (warning if node.status == "NO REPLY" else muted)
			if orbital and node.definition.has("orbital_id"):
				var prediction: Dictionary = predictions.get(id, {})
				var selected_here: bool = selection_kind == "node" and selection_id == id
				var lit: bool = prediction.get("visible", false) or node.status == "REACHABLE"
				draw_rect(Rect2(p - Vector2(8, 8), Vector2(16, 16)), ink if lit else fill)
				draw_rect(Rect2(p - Vector2(8, 8), Vector2(16, 16)), ink, false, 1.2)
				if selected_here:
					_brackets(p, 14.0, bright)
				_hit_nodes[id] = Rect2(p - Vector2(20, 14), Vector2(40, 43))
				_label(p + Vector2(-15, 21), ("H" + id.right(2)) if node.definition.get("orbit_class", "") == "HEO" else id.right(3), ink, 11)
				continue
			_glyph(node.definition.kind, p, ink, fill)
			if node.status == "REACHABLE":
				draw_arc(p, 21 if not orbital else 35, 0, TAU, 40, ink, 1.2, true)
			elif node.status == "STALE":
				draw_arc(p, 21, 0.2, PI-0.2, 16, ink, 1.3, true)
				draw_arc(p, 21, PI+0.2, TAU-0.2, 16, ink, 1.3, true)
			elif node.status == "NO REPLY":
				draw_line(p+Vector2(-22,-18),p+Vector2(-13,-9),ink,2)
				draw_line(p+Vector2(-22,-9),p+Vector2(-13,-18),ink,2)
			if selection_kind == "node" and selection_id == id:
				_brackets(p, 36 if orbital else 25, bright)
			_hit_nodes[id] = Rect2(p - Vector2(40,22), Vector2(80,58))
			_label(p + Vector2(-25, 28), id, ink, 13)
			if orbital:
				var prediction: Dictionary = predictions.get(id,{})
				var timing := "--"
				if not prediction.is_empty():
					timing = ("LOS " if prediction.visible else "AOS ") + _duration(prediction.seconds_remaining if prediction.visible else prediction.seconds_to_start)
				var local_status := ""
				for link in snapshot.uplinks:
					if link.target == id and link.linked:
						local_status = " LINK"
				_label(p + Vector2(-42,43),timing + local_status,ink,11)
			else:
				_label(p + Vector2(-29,42),node.status,ink,11)
		draw_set_transform(Vector2.ZERO)

	func _gui_input(event: InputEvent) -> void:
		if not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT:
			return
		var p: Vector2 = (event.position - _origin) / maxf(_scale_factor,0.001)
		for id in _hit_nodes:
			if _hit_nodes[id].has_point(p):
				selected.emit("node",id)
				accept_event()
				return
		var best := 11.0
		var best_id := ""
		var best_kind := ""
		for kind in ["edge","uplink"]:
			var hits: Dictionary = _hit_edges if kind == "edge" else _hit_uplinks
			for id in hits:
				var segment: Array = hits[id]
				var distance := p.distance_to(Geometry2D.get_closest_point_to_segment(p,segment[0],segment[1]))
				if distance < best:
					best = distance
					best_id = id
					best_kind = kind
		if not best_id.is_empty():
			selected.emit(best_kind,best_id)
			accept_event()

var palette_id: String
var selection_kind := "node"
var selected_id := "MERIDIAN"
var _snapshot: Dictionary = {}
var _predictions: Array[Dictionary] = []
var _map: NetworkMap
var _title: Label
var _detail: Label
var _record: Label
var _result: Label
var _activity: Label
# Held, unsubmitted selection is presentation state only.
var _selection: Dictionary = {}
var _preview_label: Label

func _init(palette: String, kind: String, id: String) -> void:
	palette_id = palette
	selection_kind = kind
	selected_id = id

func _label(parent: Control, value: String, font_size: int, role: String) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Palettes.color(palette_id,role))
	parent.add_child(label)
	return label

func _ready() -> void:
	add_theme_constant_override("separation", 4)
	_map = NetworkMap.new()
	_map.palette_id = palette_id
	_map.custom_minimum_size = Vector2(300,250)
	_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map.selected.connect(select_item)
	add_child(_map)
	_label(self,"SOLID VERIFIED   LONG DASH CONFIGURED   SHORT DASH KNOWN   BRACKETS SELECTED",11,"muted")
	add_child(HSeparator.new())
	_title = _label(self,"",15,"text_bright")
	var detail := HBoxContainer.new()
	detail.add_theme_constant_override("separation",16)
	add_child(detail)
	_detail = _label(detail,"",12,"text")
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail.size_flags_stretch_ratio = 1.15
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_record = _label(detail,"",12,"muted")
	_record.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_record.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_preview_label = _label(self,"",12,"text_bright")
	_preview_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_activity = _label(self,"",12,"accent")
	_result = _label(self,"COMMAND CHANNEL READY",12,"muted")
	_result.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

func refresh(snapshot: Dictionary, predictions: Array[Dictionary]) -> void:
	_snapshot = snapshot
	_predictions = predictions
	if not _selection.is_empty():
		var binding: Dictionary = _selection.binding
		if _snapshot.bindings.get(binding.uplink, {}) != binding or not _snapshot.nodes.has(_selection.path.nodes[-1]):
			_selection.clear()
		else:
			for edge in _selection.path.edges:
				if not _snapshot.edges.has(edge):
					_selection.clear()
					break
	if selected_id not in _ids(selection_kind):
		selection_kind = "node"
		selected_id = "MERIDIAN"
	_refresh_selection()

func _ids(kind: String) -> Array[String]:
	var ids: Array[String] = []
	if kind == "node":
		ids.append("MERIDIAN")
		for id in _snapshot.get("nodes",{}):
			ids.append(id)
	elif kind == "edge":
		for id in _snapshot.get("edges",{}):
			ids.append(id)
	elif kind == "bridge":
		for key in _snapshot.get("bridges", {}):
			ids.append(key)
	else:
		for link in _snapshot.get("uplinks",[]):
			if link.configured:
				ids.append(link.id)
	return ids

func select_item(kind: String, id: String) -> void:
	if id not in _ids(kind):
		return
	selection_kind = kind
	selected_id = id
	_refresh_selection()
	selection_changed.emit()

func cycle_selection(direction: int) -> void:
	var ids := _ids(selection_kind)
	if not ids.is_empty():
		select_item(selection_kind, ids[posmod(ids.find(selected_id)+direction,ids.size())])

func cycle_kind() -> void:
	var kinds := ["node","edge","uplink","bridge"]
	for offset in range(1,kinds.size() + 1):
		var kind: String = kinds[posmod(kinds.find(selection_kind)+offset,kinds.size())]
		var ids := _ids(kind)
		if not ids.is_empty():
			select_item(kind,ids[0])
			return

func _stamp(seconds: int) -> String:
	return "T+%03d:%02d:%02d" % [floori(float(seconds) / 3600.0), floori(float(seconds % 3600) / 60.0), seconds % 60]

func _refresh_selection() -> void:
	_map.preview_edges = [] if _selection.is_empty() else _selection.path.edges.duplicate()
	_map.refresh(_snapshot,_predictions,selection_kind,selected_id)
	var now: int = _snapshot.now
	var pending: Array = _snapshot.pending
	var activity := PackedStringArray()
	for chain in _snapshot.chains:
		if chain.status == "ACTIVE" or chain.binding.uplink == selected_id:
			activity.append("%s / CHAIN %d/%d / %s" % [chain.binding.uplink, chain.next_index, chain.path.edges.size(), chain.status])
	for tr in _snapshot.control_pending:
		activity.append("%s %s / %s %d/%d B" % [tr.uplink,tr.edge,tr.phase,tr.bytes,tr.total])
	_preview_label.text = "SELECT LINK > START > SELECT EDGE > ADD HOP" if _selection.is_empty() else "SELECTION: %s > %s" % [_selection.binding.uplink, " > ".join(PackedStringArray(_selection.path.nodes))]
	for transaction in pending:
		if transaction.target == selected_id or transaction.uplink == selected_id:
			var progress := "%d/%d B" % [transaction.bytes,transaction.total]
			if transaction.phase == "WAIT REPLY":
				progress = "%d s" % transaction.reply_wait_seconds
			activity.append("%s %s / %s %s" % [transaction.uplink,transaction.kind,transaction.phase,progress])
	if activity.is_empty() and not pending.is_empty():
		activity.append("NETWORK / %d ACTIVE EXCHANGES" % pending.size())
	if not _snapshot.queued_queries.is_empty():
		activity.append("QUEUED %d" % _snapshot.queued_queries.size())
	if _snapshot.query_notices.has(selected_id):
		activity.append(_snapshot.query_notices[selected_id])
	_activity.text = "AUTO VERIFICATION / IDLE" if activity.is_empty() else " / ".join(activity)
	_activity.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if selection_kind == "edge":
		var edge: Dictionary = _snapshot.edges[selected_id]
		_title.text = "%s / %s <-> %s" % [selected_id,edge.a,edge.b]
		_detail.text = "%s / %s\nNOMINAL CAPACITY %d B/s / HOP %d s" % ["CONFIRMED" if edge.configured else "NOT CONFIRMED","PREDICTED AVAILABLE" if edge.predicted else "OUTSIDE WINDOW",edge.rate,edge.latency]
		if edge.remaining > 0:
			_detail.text += " / LOS %d s" % edge.remaining
		var record: Dictionary = edge.connection.configuration
		var operation: Dictionary = edge.connection.operation
		_record.text = "OBSERVED %s / INTENT %s" % [record.get("observed", "UNKNOWN"),record.get("desired", "--")]
		if not operation.is_empty():
			_record.text += " / " + operation.phase
	elif selection_kind == "bridge":
		var bridge: Dictionary = _snapshot.bridges[selected_id]
		_title.text = "%s / LOCAL BRIDGE / %s" % [bridge.binding.uplink,bridge.activation]
		var hops := PackedStringArray([bridge.binding.target])
		for hop in bridge.orbital_hops:
			hops.append("%s > %s" % [hop[1],hop[2]])
		_detail.text = " / ".join(hops)
		_record.text = "LOCAL DISCONNECT/REMOVE RETAINS SHARED REMOTE CONNECTIONS"
	elif selection_kind == "uplink":
		for link in _snapshot.uplinks:
			if link.id == selected_id:
				_title.text = "%s / %s" % [link.id,link.target]
				_detail.text = "%s / CAPACITY %d B/s" % [link.state,link.rate]
				if link.id == "SAT-LR":
					_detail.text += "\nPAIRED SAT-01/02 / HOP %d s" % int(link.get("latency", 2))
				_record.text = "APPLICATION TRANSFER ACTIVE" if link.busy else "NO ACTIVE APPLICATION TRANSFER"
	elif selected_id == "MERIDIAN":
		_title.text = "MERIDIAN / LOCAL UPLINK REGISTER"
		var lines := PackedStringArray()
		for link in _snapshot.uplinks:
			lines.append("%s  %s  %s" % [link.id,link.target if link.configured else "--",link.state])
		_detail.text = "\n".join(lines)
		_record.text = "Normal external service is separate.\nSelect a known node or connection."
	else:
		var node: Dictionary = _snapshot.nodes[selected_id]
		_title.text = "%s / %s / %s" % [selected_id,node.definition.get("orbit_class", node.definition.kind),node.status]
		var path: Dictionary = node.path if node.status == "REACHABLE" else node.candidate
		var route := "NO CONFIGURED ROUTE"
		if not path.is_empty():
			route = "%s > %s\n%s %d B/s / %d s" % [path.uplink," > ".join(PackedStringArray(path.nodes)),"VERIFIED" if node.status == "REACHABLE" else "CANDIDATE",path.rate,path.latency]
		var window := "PERSISTENT" if node.remaining < 0 else "%d s" % node.remaining
		_detail.text = route + "\nWINDOW %s" % [window if not path.is_empty() else "--"]
		if node.definition.has("orbital_id"):
			for contact in _predictions:
				if contact.id == selected_id:
					_detail.text += "\nPRED %s %d s" % ["LOS" if contact.visible else "AOS", contact.seconds_remaining if contact.visible else contact.seconds_to_start]
					break
		var age := "--" if node.verified_at < 0 else "%d s ago" % maxi(0,now-int(node.verified_at))
		_record.text = "LAST VERIFIED %s" % age
		if not node.report.is_empty():
			_record.text += " / REPORT %s %d s AGO\n%s\nISS %s / RX %s" % [node.equipment_observation.quality,maxi(0,now-int(node.report.received_at)),node.report.text.replace("\n"," / "),_stamp(node.report.issued_at),_stamp(node.report.received_at)]
		else:
			_record.text += "\nNO STATUS REPORT RECEIVED"

# The provisional schematic supports an explicit ordered selection from
# a chosen local uplink. It never picks another satellite automatically.
func _extension() -> String:
	if _selection.is_empty() or selection_kind != "edge":
		return ""
	var edge: Dictionary = _snapshot.edges.get(selected_id, {})
	if edge.is_empty():
		return ""
	var tail: String = _selection.path.nodes[-1]
	if not _snapshot.nodes[tail].definition.forward:
		return ""
	var next: String = edge.b if edge.a == tail else (edge.a if edge.b == tail else "")
	return next if not next.is_empty() and not next in _selection.path.nodes else ""

func selection_action(action: String) -> void:
	match action:
		"start":
			var binding: Dictionary = _snapshot.bindings.get(selected_id, {})
			if not binding.is_empty():
				_selection = {"binding": binding.duplicate(true), "path": {"nodes": [binding.target], "edges": []}}
		"add_hop":
			var next := _extension()
			if not next.is_empty():
				_selection.path.nodes.append(next)
				_selection.path.edges.append(selected_id)
		"clear":
			_selection.clear()
	_refresh_selection()
	selection_changed.emit()

func command_slots() -> Dictionary:
	var slots := {0: {"caption":"PREV","action":"prev"},1: {"caption":"NEXT","action":"next"},2: {"caption":"SELECT","action":"kind"}}
	if _snapshot.is_empty():
		return slots
	if selection_kind == "uplink":
		for link in _snapshot.uplinks:
			if link.id == selected_id and link.linked and _snapshot.bindings.has(selected_id):
				slots[3] = {"caption":"START","action":"start","binding":_snapshot.bindings[selected_id]}
	elif not _extension().is_empty():
		slots[3] = {"caption":"ADD HOP","action":"add_hop","binding":_selection.duplicate(true),"target":selected_id}
	if selection_kind == "bridge":
		var bridge: Dictionary = _snapshot.bridges[selected_id]
		if bridge.activation != "DISABLED":
			slots[3] = {"caption":"DISCON","action":"bridge_disable","target":selected_id}
		slots[4] = {"caption":"REMOVE","action":"bridge_remove","target":selected_id}
		return slots
	var active: Dictionary = {}
	for chain in _snapshot.chains:
		if chain.status == "ACTIVE" and (chain.binding.uplink == selected_id or (not _selection.is_empty() and chain.binding.uplink == _selection.binding.uplink)):
			active = chain
			break
	if not active.is_empty():
		slots[3] = {"caption":"CANCEL","action":"cancel_chain","target":active.binding.uplink,"id":active.id}
		return slots
	if not _selection.is_empty():
		slots[2] = {"caption":"CLEAR","action":"clear"}
		if not _selection.path.edges.is_empty() or _selection.binding.uplink != "HF-01":
			var selected := _selection.duplicate(true)
			selected["desired"] = "ENABLED"
			slots[4] = {"caption":"CONNECT","action":"submit","preview":selected}
		if not _selection.path.edges.is_empty():
			var disabling := _selection.duplicate(true)
			disabling["desired"] = "DISABLED"
			slots[5] = {"caption":"DISCON","action":"submit","preview":disabling}
			var removal := _selection.duplicate(true)
			removal["desired"] = "REMOVE"
			slots[6] = {"caption":"REMOVE","action":"submit","preview":removal}
		else:
			slots[6] = {"caption":"CLEAR","action":"clear"}
	elif selection_kind == "node" and selected_id != "MERIDIAN":
		var node: Dictionary = _snapshot.nodes[selected_id]
		if node.can_verify:
			slots[3] = {"caption":"TEST","action":"verify","target":selected_id}
		if node.can_query:
			slots[4] = {"caption":"QUERY","action":"query","target":selected_id}
	return slots

func show_result(result: Dictionary) -> void:
	_result.text = result.message
	_result.add_theme_color_override("font_color",Palettes.color(palette_id,"accent" if result.accepted else "warning"))
