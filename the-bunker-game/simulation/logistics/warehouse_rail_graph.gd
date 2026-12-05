extends RefCounted
## Coordinate-free, immutable warehouse graph. Only named connectivity and
## integer distance weights belong here; the instrument supplies geometry.
const Inventory = preload("res://simulation/logistics/warehouse_inventory.gd")
const SCALE := 10000
# Conservative combined carriage clearance in authored distance units.
# A stopped carriage can foul a nearby switch even on another section.
const JUNCTION_CLEARANCE := 42
var _clearance_cache: Dictionary = {}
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

# Fault exclusion is separate from ordinary route planning. The primary
# section is always blocked. A short approach can also foul a junction:
# use weighted graph distance rather than UI coordinates. Only junctions
# with branching connections receive this extra conservative protection.
func fouled_nodes(obstruction: Dictionary) -> Array:
	if obstruction.is_empty():
		return []
	if obstruction == _clearance_cache.get("anchor", {}):
		return _clearance_cache.nodes.duplicate()
	var limit := JUNCTION_CLEARANCE * SCALE
	var distances := {}
	var frontier: Array = []
	if obstruction.has("node"):
		distances[obstruction.node] = 0
		frontier.append(obstruction.node)
	else:
		var edge: Dictionary = _edges[obstruction.section]
		distances[edge.start] = int(edge.weight) * int(obstruction.offset)
		distances[edge.finish] = int(edge.weight) * (SCALE - int(obstruction.offset))
		frontier.append_array([edge.start, edge.finish])
	# Bounded relaxation over the 20-node graph, only within the envelope.
	while not frontier.is_empty():
		var at: String = frontier.pop_front()
		if int(distances[at]) > limit:
			continue
		for id in _adjacency[at]:
			var edge: Dictionary = _edges[id]
			var next: String = edge.finish if at == edge.start else edge.start
			var distance := int(distances[at]) + int(edge.weight) * SCALE
			if distance <= limit and distance < int(distances.get(next, limit + 1)):
				distances[next] = distance
				if next not in frontier:
					frontier.append(next)
	var result: Array = []
	for node in _nodes:
		if int(distances.get(node, limit + 1)) <= limit and (_adjacency[node].size() > 2 or obstruction.get("node", "") == node):
			result.append(node)
	_clearance_cache = {"anchor": obstruction.duplicate(), "nodes": result.duplicate()}
	return result

func blocked_sections(obstruction: Dictionary) -> Array:
	var result: Array = []
	if obstruction.has("section"):
		result.append(obstruction.section)
	for node in fouled_nodes(obstruction):
		for id in _adjacency[node]:
			if id not in result:
				result.append(id)
	return result

func tail(route: Dictionary, at: Dictionary) -> Dictionary:
	if at == route.finish:
		return {"start": at, "finish": at, "pieces": []}
	for i in range(route.pieces.size()):
		var piece: Array = route.pieces[i]
		var offset: int = -1
		if section_anchor(piece[0], piece[1]) == at:
			offset = piece[1]
		elif at.get("section", "") == piece[0] and int(at.offset) >= mini(piece[1], piece[2]) and int(at.offset) <= maxi(piece[1], piece[2]):
			offset = at.offset
		if offset >= 0 and offset != piece[2]:
			return {"start": at, "finish": route.finish, "pieces": [[piece[0], offset, piece[2]]] + route.pieces.slice(i + 1)}
	return {}

# A carriage caught inside an exclusion may only leave it, not enter it
# from elsewhere. On the failed section it cannot cross the fault.
# On a fouled approach it must move away from the fouled junction.
func _escape_piece(piece: Array, start: Dictionary, obstruction: Dictionary, fouled: Array) -> bool:
	if obstruction.has("section") and piece[0] == obstruction.section:
		if start.get("section", "") != obstruction.section:
			return false
		var offset: int = obstruction.offset
		return (piece[1] < offset and piece[2] < offset) or (piece[1] > offset and piece[2] > offset)
	var edge: Dictionary = _edges[piece[0]]
	if piece[2] > piece[1]:
		return edge.start in fouled and edge.finish not in fouled
	return edge.finish in fouled and edge.start not in fouled

func route_clear(route: Dictionary, obstruction: Dictionary) -> bool:
	if route.is_empty():
		return false
	if obstruction.is_empty():
		return true
	var fouled := fouled_nodes(obstruction)
	var excluded := blocked_sections(obstruction)
	if route.finish == obstruction or route.finish.get("node", "") in fouled or route.finish.get("section", "") in excluded:
		return false
	var escaping := true
	var at: Dictionary = route.start
	for piece in route.pieces:
		if piece[0] in excluded:
			if not escaping or not _escape_piece(piece, at, obstruction, fouled):
				return false
		else:
			escaping = false
		at = section_anchor(piece[0], piece[2])
	return true

func shortest_avoiding(start: Dictionary, finish: Dictionary, obstruction: Dictionary) -> Dictionary:
	if obstruction.is_empty():
		return shortest(start, finish)
	# The installed graph has one loop. Enumerate its bounded simple paths
	# then reject every unsafe entry/exit prefix. No route may tunnel through
	# an occupied switch, including one adjacent to the failed section.
	for route in candidates(start, finish):
		if route_clear(route, obstruction):
			return route
	return {}

# Conservative discrete swept claims for the next recovery interval only.
# Claim each traversed section and its endpoint junctions (even for a
# partial piece); this deliberately favors waiting over ambiguous clearance.
# No claims exist for healthy traffic, and none are persisted.
func recovery_sweep(route: Dictionary, start: Dictionary, finish: Dictionary) -> Dictionary:
	var result := {"sections": [], "nodes": []}
	if start.has("node"):
		result.nodes.append(start.node)
	if finish.has("node") and finish.node not in result.nodes:
		result.nodes.append(finish.node)
	if start == finish:
		if start.has("section"):
			result.sections.append(start.section)
		return result
	var remaining := tail(route, start)
	for piece in remaining.get("pieces", []):
		var id: String = piece[0]
		var edge: Dictionary = _edges[id]
		result.sections.append(id)
		for node in [edge.start, edge.finish]:
			if node not in result.nodes:
				result.nodes.append(node)
		if section_anchor(id, piece[2]) == finish or finish.get("section", "") == id:
			break
	return result

func recovery_conflict(a: Dictionary, a_start: Dictionary, a_finish: Dictionary,
		b: Dictionary, b_start: Dictionary, b_finish: Dictionary) -> bool:
	var first := recovery_sweep(a, a_start, a_finish)
	var second := recovery_sweep(b, b_start, b_finish)
	for id in first.sections:
		if id in second.sections:
			return true
	for node in first.nodes:
		if node in second.nodes:
			return true
	# A move into another recovery's new junction-clearance envelope is
	# also conflicting even if their exact section IDs differ.
	for id in blocked_sections(a_finish):
		if id in second.sections:
			return true
	for id in blocked_sections(b_finish):
		if id in first.sections:
			return true
	return false

func access_nodes(index: int, job: Dictionary, picked: bool) -> Array:
	var rack_index := Inventory.CATEGORIES.find(job.category)
	if rack_index < 0:
		return []
	var inbound: bool = job.direction == Inventory.INBOUND
	var rack_name := "RACK-W" if rack_index % 2 == 0 else "RACK-E"
	var name := (rack_name if inbound else "DISPATCH") if picked else ("RECEIVING" if inbound else rack_name)
	return [node_anchor(rail_node(index, name)), node_anchor(rail_node(1 - index, name))]

func task_plan(index: int, job: Dictionary, start: Dictionary, obstruction: Dictionary = {}) -> Dictionary:
	var result := {}
	var best := -1
	var pickups := access_nodes(index, job, false)
	var deliveries := access_nodes(index, job, true)
	for i in range(pickups.size()):
		var empty := shortest_avoiding(start, pickups[i], obstruction)
		if empty.is_empty():
			continue
		for j in range(deliveries.size()):
			var loaded := shortest_avoiding(pickups[i], deliveries[j], obstruction)
			if loaded.is_empty():
				continue
			if obstruction.is_empty():
				return {"empty": empty, "loaded": loaded}
			var weight := route_weight(empty) + route_weight(loaded)
			if best < 0 or weight < best:
				best = weight
				result = {"empty": empty, "loaded": loaded}
	return result

func best_delivery(index: int, job: Dictionary, start: Dictionary, obstruction: Dictionary) -> Dictionary:
	var result := {}
	var best := -1
	for finish in access_nodes(index, job, true):
		var route := shortest_avoiding(start, finish, obstruction)
		if route.is_empty():
			continue
		var weight := route_weight(route)
		if best < 0 or weight < best:
			best = weight
			result = route
	return result

func valid_task_plan(value: Variant, job: Dictionary, index: int) -> bool:
	if not value is Dictionary or value.size() != 2 or not valid_route(value.get("empty")) or not valid_route(value.get("loaded")):
		return false
	return value.empty.finish in access_nodes(index, job, false) and value.loaded.finish in access_nodes(index, job, true) and (job.get("picked", false) or value.loaded.start == value.empty.finish)
