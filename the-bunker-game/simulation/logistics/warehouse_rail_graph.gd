extends RefCounted
## Coordinate-free, immutable warehouse graph. Only named connectivity and
## integer distance weights belong here; the instrument supplies geometry.
const Inventory = preload("res://simulation/logistics/warehouse_inventory.gd")
const SCALE := 10000
const UPPER := ["WEST", "RECEIVING", "SW-L", "RACK-W", "RACK-E", "SW-R", "DISPATCH", "EAST"]
const LOWER := ["WEST", "RECEIVING", "DOCK-L", "SW-L", "RACK-W", "RACK-E", "SW-R", "DOCK-R", "DISPATCH", "EAST"]
const UPPER_WEIGHTS := [19, 211, 25, 210, 25, 211, 19]
const LOWER_WEIGHTS := [19, 124, 8, 104, 210, 104, 8, 124, 19]
var _nodes: Dictionary = {}
var _edges: Dictionary = {}
var _adjacency: Dictionary = {}

func _init() -> void:
	for lane in range(2):
		var names: Array = UPPER if lane == 0 else LOWER
		var weights: Array = UPPER_WEIGHTS if lane == 0 else LOWER_WEIGHTS
		for i in range(names.size()):
			var id := rail_node(lane, names[i])
			_add_node(id)
			if i > 0:
				var previous := rail_node(lane, names[i - 1])
				_add_edge(previous + ":" + id, previous, id, weights[i - 1])
	for i in range(2):
		var side := "L" if i == 0 else "R"
		_add_node(dock_node(i))
		_add_edge("CROSS-" + side, rail_node(1, "SW-" + side), rail_node(0, "SW-" + side), 83)
		_add_edge("SPUR-" + side, dock_node(i), rail_node(1, "DOCK-" + side), 107)

static func rail_node(lane: int, name: String) -> String:
	return ("U-" if lane == 0 else "L-") + name

static func dock_node(index: int) -> String:
	return "DCK-01" if index == 0 else "DCK-02"

func _add_node(id: String) -> void:
	_nodes[id] = true
	_adjacency[id] = []

func _add_edge(id: String, start: String, finish: String, weight: int) -> void:
	_edges[id] = {"start": start, "finish": finish, "weight": weight}
	_adjacency[start].append(id)
	_adjacency[finish].append(id)

func node_ids() -> Array:
	return _nodes.keys()

func section_ids() -> Array:
	return _edges.keys()

func section(id: String) -> Dictionary:
	return _edges.get(id, {}).duplicate()

static func node_anchor(id: String) -> Dictionary:
	return {"node": id}

func section_anchor(id: String, offset: int) -> Dictionary:
	if offset <= 0:
		return node_anchor(_edges[id].start)
	if offset >= SCALE:
		return node_anchor(_edges[id].finish)
	return {"section": id, "offset": offset}

func valid_anchor(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	if value.size() == 1 and value.get("node") is String:
		return _nodes.has(value.node)
	return value.size() == 2 and value.get("section") is String and _edges.has(value.section) and value.get("offset") is int and value.offset > 0 and value.offset < SCALE

# Each piece is [section ID, canonical start offset, canonical finish
# offset]. Offsets are bounded integer progress units, not coordinates.
func _piece_weight(piece: Array) -> int:
	return int(_edges[piece[0]].weight) * absi(int(piece[2]) - int(piece[1]))

func route_weight(route: Dictionary) -> int:
	var total := 0
	for piece in route.pieces:
		total += _piece_weight(piece)
	return total

func piece_weight(piece: Array) -> int:
	return _piece_weight(piece)

func valid_route(value: Variant) -> bool:
	if not value is Dictionary or value.size() != 3 or not valid_anchor(value.get("start")) or not valid_anchor(value.get("finish")) or not value.get("pieces") is Array:
		return false
	if value.pieces.size() > _edges.size():
		return false
	var at: Dictionary = value.start
	var used: Array = []
	for piece in value.pieces:
		if not piece is Array or piece.size() != 3 or not piece[0] is String or not _edges.has(piece[0]) or piece[0] in used:
			return false
		if not piece[1] is int or not piece[2] is int or piece[1] < 0 or piece[1] > SCALE or piece[2] < 0 or piece[2] > SCALE or piece[1] == piece[2]:
			return false
		if section_anchor(piece[0], piece[1]) != at:
			return false
		at = section_anchor(piece[0], piece[2])
		used.append(piece[0])
	return at == value.finish

func _ends(anchor: Dictionary, departing: bool) -> Array:
	if anchor.has("node"):
		return [{"node": anchor.node, "pieces": []}]
	var id: String = anchor.section
	var edge: Dictionary = _edges[id]
	var offset: int = anchor.offset
	return [{"node": edge.start, "pieces": [[id, offset, 0] if departing else [id, 0, offset]]},
		{"node": edge.finish, "pieces": [[id, offset, SCALE] if departing else [id, SCALE, offset]]}]

func _collect(at: String, finish: String, excluded: Array, seen: Array, pieces: Array, result: Array) -> void:
	if at == finish:
		result.append(pieces.duplicate(true))
		return
	for id in _adjacency[at]:
		if id in excluded:
			continue
		var edge: Dictionary = _edges[id]
		var forward: bool = at == edge.start
		var next: String = edge.finish if forward else edge.start
		if next in seen:
			continue
		seen.append(next)
		pieces.append([id, 0, SCALE] if forward else [id, SCALE, 0])
		_collect(next, finish, excluded, seen, pieces, result)
		pieces.pop_back()
		seen.pop_back()

func candidates(start: Dictionary, finish: Dictionary, excluded: Array = []) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not valid_anchor(start) or not valid_anchor(finish):
		return result
	if start == finish:
		return [{"start": start.duplicate(), "finish": finish.duplicate(), "pieces": []}]
	var blocked := excluded.duplicate()
	for anchor in [start, finish]:
		if anchor.has("section") and anchor.section in excluded:
			return result
		if anchor.has("section") and anchor.section not in blocked:
			blocked.append(anchor.section)
	if start.has("section") and start.get("section") == finish.get("section"):
		result.append({"start": start.duplicate(), "finish": finish.duplicate(), "pieces": [[start.section, start.offset, finish.offset]]})
	for a in _ends(start, true):
		for b in _ends(finish, false):
			var tails: Array = []
			_collect(a.node, b.node, blocked, [a.node], [], tails)
			for tail in tails:
				var route := {"start": start.duplicate(), "finish": finish.duplicate(), "pieces": a.pieces + tail + b.pieces}
				if valid_route(route) and route not in result:
					result.append(route)
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var wa := route_weight(a)
		var wb := route_weight(b)
		return wa < wb if wa != wb else str(a.pieces) < str(b.pieces))
	return result

func shortest(start: Dictionary, finish: Dictionary, excluded: Array = []) -> Dictionary:
	var routes := candidates(start, finish, excluded)
	return routes[0] if not routes.is_empty() else {}

# Resolve only at authoritative boundaries; endpoint dwells are at a
# named node. A weighted exact internal boundary is that junction.
func anchor_at(route: Dictionary, elapsed: int, duration: int) -> Dictionary:
	if elapsed <= 0:
		return route.start.duplicate()
	if elapsed >= duration or route.pieces.is_empty():
		return route.finish.duplicate()
	var distance := route_weight(route) * elapsed
	for piece in route.pieces:
		var span := _piece_weight(piece) * duration
		if distance <= span:
			var magnitude := absi(int(piece[2]) - int(piece[1]))
			var offset := int(piece[1]) + (1 if piece[2] > piece[1] else -1) * floori(float(distance) * magnitude / span)
			return section_anchor(piece[0], offset)
		distance -= span
	return route.finish.duplicate()

func task_plan(index: int, job: Dictionary, start: Dictionary) -> Dictionary:
	var rack_index := Inventory.CATEGORIES.find(job.category)
	if rack_index < 0:
		return {}
	var rack := rail_node(index, "RACK-W" if rack_index % 2 == 0 else "RACK-E")
	var inbound: bool = job.direction == Inventory.INBOUND
	var pickup := node_anchor(rail_node(index, "RECEIVING") if inbound else rack)
	var delivery := node_anchor(rack if inbound else rail_node(index, "DISPATCH"))
	return {"empty": shortest(start, pickup), "loaded": shortest(pickup, delivery)}

func valid_task_plan(value: Variant, job: Dictionary, index: int) -> bool:
	if not value is Dictionary or value.size() != 2 or not valid_route(value.get("empty")) or not valid_route(value.get("loaded")):
		return false
	var expected := task_plan(index, job, value.empty.start)
	return not expected.is_empty() and value.empty.finish == expected.empty.finish and value.loaded.start == value.empty.finish and value.loaded.finish == expected.loaded.finish
