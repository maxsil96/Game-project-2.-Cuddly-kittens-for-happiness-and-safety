extends RefCounted
## Geometry adapter for the shared coordinate-free warehouse graph.
## No equipment authority, elapsed work or serialized state belongs here.
const Graph = preload("res://simulation/logistics/warehouse_rail_graph.gd")
var _graph := Graph.new()
const RAIL_Y := [173.0, 194.0]
const HALL_WIDTH := 960.0
const UPPER_ANCHORS := [["WEST", 120.0], ["RECEIVING", 139.0], ["SW-L", 350.0],
	["RACK-W", 375.0], ["RACK-E", 585.0], ["SW-R", 610.0], ["DISPATCH", 821.0], ["EAST", 840.0]]
const LOWER_ANCHORS := [["WEST", 120.0], ["RECEIVING", 139.0], ["DOCK-L", 263.0],
	["SW-L", 271.0], ["RACK-W", 375.0], ["RACK-E", 585.0], ["SW-R", 689.0],
	["DOCK-R", 697.0], ["DISPATCH", 821.0], ["EAST", 840.0]]
var _nodes: Dictionary = {}
var _sections: Dictionary = {}
var _draw_paths: Array[PackedVector2Array] = []

func _init() -> void:
	for lane in range(2):
		var anchors: Array = UPPER_ANCHORS if lane == 0 else LOWER_ANCHORS
		var previous := ""
		for anchor in anchors:
			var id := rail_node(lane, str(anchor[0]))
			var at := Vector2(float(anchor[1]), RAIL_Y[lane])
			_add_node(id, at)
			if not previous.is_empty():
				_add_section(previous + ":" + id, previous, id, PackedVector2Array([_nodes[previous], at]))
			previous = id
		# Retain the continuous straight draw path and its original tie
		# spacing; the named graph sections partition this same line.
		_draw_paths.append(PackedVector2Array([_nodes[rail_node(lane, "WEST")], _nodes[rail_node(lane, "EAST")]]))
	for i in range(2):
		var side := "L" if i == 0 else "R"
		var cross := crossover(i)
		var spur := dock_spur(i)
		_add_node(dock_node(i), spur[0])
		_add_section("CROSS-" + side, rail_node(1, "SW-" + side), rail_node(0, "SW-" + side), cross)
		_add_section("SPUR-" + side, dock_node(i), rail_node(1, "DOCK-" + side), spur)
		_draw_paths.append(cross)
		_draw_paths.append(spur)
	assert(_nodes.size() == _graph.node_ids().size() and _sections.size() == _graph.section_ids().size())
	for id in _graph.section_ids():
		var edge := _graph.section(id)
		assert(_sections.has(id) and _sections[id].start == edge.start and _sections[id].finish == edge.finish)

static func rail_node(lane: int, anchor: String) -> String:
	return Graph.rail_node(lane, anchor)

static func dock_node(index: int) -> String:
	return Graph.dock_node(index)

static func _mirror(index: int, at: Vector2) -> Vector2:
	return at if index == 0 else Vector2(HALL_WIDTH - at.x, at.y)

static func dock_spur(index: int) -> PackedVector2Array:
	var entrance := Vector2(203, 242)
	var points := PackedVector2Array([_mirror(index, Vector2(203, 268)), _mirror(index, entrance)])
	for step in range(1, 13):
		var t := float(step) / 12.0
		var point := entrance.bezier_interpolate(Vector2(203, 220), Vector2(230, RAIL_Y[1]), Vector2(263, RAIL_Y[1]), t)
		points.append(_mirror(index, point))
	return points

static func crossover(index: int) -> PackedVector2Array:
	var points := PackedVector2Array()
	for step in range(13):
		var t := float(step) / 12.0
		var point := Vector2(271, RAIL_Y[1]).bezier_interpolate(Vector2(302, RAIL_Y[1]), Vector2(319, RAIL_Y[0]), Vector2(350, RAIL_Y[0]), t)
		points.append(_mirror(index, point))
	return points

func _add_node(id: String, at: Vector2) -> void:
	assert(not _nodes.has(id))
	_nodes[id] = at

func _add_section(id: String, start: String, finish: String, points: PackedVector2Array) -> void:
	assert(not _sections.has(id) and _nodes.has(start) and _nodes.has(finish))
	assert(points.size() >= 2 and points[0].is_equal_approx(_nodes[start]) and points[-1].is_equal_approx(_nodes[finish]))
	var length := path_length(points)
	assert(length > 0.0)
	_sections[id] = {"start": start, "finish": finish, "points": points, "length": length}

func node_ids() -> Array:
	return _nodes.keys()

func section_ids() -> Array:
	return _sections.keys()

func node_position(id: String) -> Vector2:
	return _nodes[id]

func obstruction_path(anchor: Dictionary) -> PackedVector2Array:
	if anchor.has("node") and _nodes.has(anchor.node):
		return PackedVector2Array([_nodes[anchor.node]])
	if anchor.has("section") and _sections.has(anchor.section):
		return _sections[anchor.section].points.duplicate()
	return PackedVector2Array()

func drawing_paths() -> Array[PackedVector2Array]:
	# Packed arrays use value semantics; duplicate the outer collection.
	return _draw_paths.duplicate()

func section_points(id: String, from_node: String) -> PackedVector2Array:
	if not _sections.has(id):
		return PackedVector2Array()
	var edge: Dictionary = _sections[id]
	if from_node != edge.start and from_node != edge.finish:
		return PackedVector2Array()
	var points: PackedVector2Array = edge.points.duplicate()
	if from_node == edge.finish:
		points.reverse()
	return points

# Reconstruct the exact authorized section sequence, including partial
# start/end pieces. Weighted spans map owner progress to geometry only.
func anchor_position(anchor: Dictionary) -> Vector2:
	if anchor.has("node"):
		return _nodes[anchor.node]
	var edge: Dictionary = _sections[anchor.section]
	return point_along(edge.points, float(edge.length) * float(anchor.offset) / Graph.SCALE)

func route_from_record(record: Dictionary) -> Dictionary:
	if not _graph.valid_route(record):
		return {}
	var points := PackedVector2Array([anchor_position(record.start)])
	var spans: Array = []
	var sections: Array = []
	var weight := 0
	var distance := 0.0
	for piece in record.pieces:
		var id: String = piece[0]
		var edge: Dictionary = _sections[id]
		var start := float(edge.length) * float(piece[1]) / Graph.SCALE
		var finish := float(edge.length) * float(piece[2]) / Graph.SCALE
		var segment: PackedVector2Array = edge.points
		var partial := PackedVector2Array([point_along(segment, minf(start, finish))])
		var walked := 0.0
		for i in range(1, segment.size()):
			walked += segment[i - 1].distance_to(segment[i])
			if walked > minf(start, finish) + 0.00001 and walked < maxf(start, finish) - 0.00001:
				partial.append(segment[i])
		partial.append(point_along(segment, maxf(start, finish)))
		if finish < start:
			partial.reverse()
		for i in range(1, partial.size()):
			points.append(partial[i])
		weight += _graph.piece_weight(piece)
		distance += path_length(partial)
		spans.append({"weight_end": weight, "distance_end": distance})
		sections.append(id)
	var angle := PI * 0.5 if record.start.get("node", "") in ["DCK-01", "DCK-02"] else 0.0
	return {"points": points, "length": path_length(points), "sections": sections,
		"key": "|".join(sections), "weight": weight, "spans": spans, "angle": angle}

# Owner routes use integer section weights. Convert to actual drawing
# distance only at the geometry boundary; both pose and swept tests agree.
static func geometric_fraction(route: Dictionary, fraction: float) -> float:
	var p := clampf(fraction, 0.0, 1.0)
	if not route.has("spans") or route.weight <= 0 or route.length <= 0.001:
		return p
	var wanted := p * float(route.weight)
	var w0 := 0.0
	var d0 := 0.0
	for span in route.spans:
		var w1 := float(span.weight_end)
		var d1 := float(span.distance_end)
		if wanted <= w1:
			return clampf(lerpf(d0, d1, (wanted - w0) / (w1 - w0)) / float(route.length), 0.0, 1.0)
		w0 = w1
		d0 = d1
	return 1.0

static func path_length(points: PackedVector2Array) -> float:
	var length := 0.0
	for i in range(1, points.size()):
		length += points[i - 1].distance_to(points[i])
	return length

static func point_along(points: PackedVector2Array, distance: float) -> Vector2:
	if points.is_empty():
		return Vector2.ZERO
	var left := maxf(0.0, distance)
	for i in range(1, points.size()):
		var span := points[i - 1].distance_to(points[i])
		if left <= span and span > 0.001:
			return points[i - 1].lerp(points[i], left / span)
		left -= span
	return points[-1]

static func pose_at(route: Dictionary, fraction: float) -> Dictionary:
	if route.is_empty():
		return {}
	var points: PackedVector2Array = route.points
	var length: float = route.length
	if length <= 0.001:
		return {"position": points[0], "angle": float(route.get("angle", 0.0))}
	var distance := length * geometric_fraction(route, fraction)
	var at := point_along(points, distance)
	var tangent := point_along(points, minf(length, distance + 1.0)) - point_along(points, maxf(0.0, distance - 1.0))
	# A bidirectional vehicle aligns its axis without flipping on reversal.
	var angle := fposmod(tangent.angle() + PI * 0.5, PI) - PI * 0.5
	return {"position": at, "angle": angle}
