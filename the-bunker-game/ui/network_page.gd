extends Control
## A schematic, not geographic coordinates. All operational marks use model readings.
signal selection_changed
signal pan_changed(value: float)
signal command_requested(slot: int)
signal open_requested(id: String)
const CommandButton = preload("res://ui/command_button.gd")
const Palettes = preload("res://ui/palettes.gd")
const InstrumentDraw = preload("res://ui/instrumentation/instrument_draw.gd")
const Recess = preload("res://ui/instrumentation/recessed_screen.gd")
const Shell = preload("res://ui/mfd_shell.gd")

class NetworkMap extends Control:
	signal selected(kind: String, id: String)
	signal open_requested(id: String)
	signal ambiguous(candidates: Array)
	signal background_clicked
	const Colors = preload("res://ui/palettes.gd")
	const Profiler = preload("res://simulation/debug/simulation_profiler.gd")
	signal pan_changed(value: float)
	const TERRAIN = preload("res://assets/illustrations/network_terrain.svg")
	const STATION = preload("res://assets/illustrations/network_station.svg")
	# Approved monochrome source art; shared imported textures, retained draw lists.
	const MERIDIAN_ICON = preload("res://assets/illustrations/network_meridian.svg")
	const MERIDIAN_BACKING = preload("res://assets/illustrations/network_meridian_backing.svg")
	const MERIDIAN_ICON_SIZE := 44.0
	const MERIDIAN_BRACKET_RADIUS := 26.0
	const GROUND_ICON_SIZE := 32.0
	const GROUND_STATUS_RADIUS := 21.0
	const SAT_STATUS_RADIUS := 24.0
	const FACILITY_SAT_ROTATION := -6.99981130 * PI / 180.0
	const GROUND_LABEL_TOP := 31.0
	const GROUND_ICONS := {
		"RELAY": [preload("res://assets/illustrations/network_relay.svg"), preload("res://assets/illustrations/network_relay_backing.svg")],
		"REPOSITORY": [preload("res://assets/illustrations/network_repository.svg"), preload("res://assets/illustrations/network_repository_backing.svg")],
		"GATEWAY": [preload("res://assets/illustrations/network_gateway.svg"), preload("res://assets/illustrations/network_gateway_backing.svg")],
		"WEATHER": [preload("res://assets/illustrations/network_weather.svg"), preload("res://assets/illustrations/network_weather_backing.svg")],
		"OBSERVATORY": [preload("res://assets/illustrations/network_observatory.svg"), preload("res://assets/illustrations/network_observatory_backing.svg")],
		"RESEARCH": [preload("res://assets/illustrations/network_research.svg"), preload("res://assets/illustrations/network_research_backing.svg")],
		"LOGISTICS": [preload("res://assets/illustrations/network_logistics.svg"), preload("res://assets/illustrations/network_logistics_backing.svg")],
		"CONTROL": [preload("res://assets/illustrations/network_control.svg"), preload("res://assets/illustrations/network_control_backing.svg")],
		"MILITARY": [preload("res://assets/illustrations/network_military.svg"), preload("res://assets/illustrations/network_military_backing.svg")],
	}
	const SAT_ICON = preload("res://assets/illustrations/network_sat_modifier.svg")
	const SAT_BACKING = preload("res://assets/illustrations/network_sat_modifier_backing.svg")
	# Shared imported monochrome masks. The standalone sources remain the
	# asset authority and fallback; source rectangles use the same 3x pixels.
	const GROUND_MASK_ATLAS = preload("res://assets/illustrations/network_ground_masks.svg")
	const GROUND_MASK_SIZE := Vector2(792,600)
	const GROUND_MASK_ORDER := ["MERIDIAN","RELAY","GATEWAY","WEATHER","OBSERVATORY","RESEARCH","LOGISTICS","CONTROL","MILITARY","REPOSITORY","SAT"]

	const CANVAS := Vector2(960, 563)
	const PANORAMA := Vector2(3840, 563)
	const GROUND_TOP := 127.5
	const DEFAULT_PAN := 1114.0
	# Only legacy development fixtures lack canonical V09 anchors.
	# Their original illustrative geometry is translated for presentation.
	const GROUND_ANCHORS := {"MERIDIAN": Vector2(864, 318),
		"RLY-01": Vector2(720, 210), "RLY-02": Vector2(1370, 275),
		"RLY-03": Vector2(1850, 275), "RLY-04": Vector2(702.9, 296.48),
		"WX-01": Vector2(2525, 350)}
	const STATION_SIZE := Vector2(100, 75) * (2.0 / 3.0)
	const STATION_FOOT := Vector2(64, 67) / Vector2(128, 96)
	const STATION_COMMS := Vector2(86.36, 36.43) / Vector2(128, 96)
	var palette_id := "amber"
	var snapshot: Dictionary = {}
	var predictions: Dictionary = {}
	var selection_kind := "node"
	var selection_id := "MERIDIAN"
	var preview_edges: Array = []
	var preview_nodes: Array = []
	var eligible_edges: Array = []
	var eligible_nodes: Array = []
	var preview_uplink := ""
	var show_all_satellites := false
	# Narrow read-only remote workspace: retain selected/route-relevant
	# orbitals, rather than squeezing the entire constellation into a strip.
	var context_only := false
	var pan := DEFAULT_PAN
	var _initial_pan_pending := false
	var _requested_initial_pan := DEFAULT_PAN
	var _recent: Dictionary = {}
	var _shown: Dictionary = {}
	# One ordered inventory per publication, shared by signature and draw.
	var _active_edges: Dictionary = {}
	var _visible_edges: Array = []
	var _operation_marks: Dictionary = {}
	var _scale_factor := 1.0
	var _origin := Vector2.ZERO
	var _node_hit_key: Array = []
	var _hit_nodes: Dictionary = {}
	var _hit_edges: Dictionary = {}
	var _hit_uplinks: Dictionary = {}
	var _hit_glyphs: Dictionary = {}
	var _hit_labels: Dictionary = {}
	var _hover: Array = []
	var _dragging := false
	var _drag_last_x := 0.0
	var _drag_start := Vector2.ZERO
	var _drag_moved := false
	const TRAFFIC_SECONDS := 0.8
	const TRAFFIC_LIMIT := 160
	var _traffic_interval := -2
	var _traffic_age := 0.0
	var _traffic_routes: Array = []
	var _traffic_segments: Array = []
	var _traffic_geometry_key: Array = []
	var _traffic_layer: Node2D
	# Developer capture only; never used by gameplay or stored preferences.
	var diagnostic_omit_routes := false
	var diagnostic_omit_terrain := false
	var _traffic_glyphs: Array[Node2D] = []
	var _visual_key: Array = []
	var _orbital_key: Array = []
	var _ground_key: Array = []
	var _terrain_layer: Node2D
	var _terrain_key: Array = []
	# Selected LEO only. Panorama-space layer; independent of retained marks.
	var _coverage_layer: Node2D
	var _coverage_key: Array = []
	var _backdrop_layer: Node2D
	var _backdrop_key: Array = []
	var _frame_key: Array = []
	var _ground_layer: Node2D
	# Spatially bounded CanvasItems allow native canvas culling without
	# changing visibility or rebuilding geometry at viewport crossings.
	const GROUND_REGION_WIDTH := 240.0
	const GROUND_REGION_COUNT := 16
	# Ordered native stroke runs are more tightly bounded than midpoint
	# regions. Solid strokes remain whole; HF splits only between dashes.
	const GROUND_LINE_CHUNK_SPAN := 120.0
	var _line_chunk_plans: Array = []
	var _line_chunk_layers: Array = []
	var _line_chunk_palette: Array[String] = []
	var _line_regions: Array[Node2D] = []
	var _post_regions: Array[Node2D] = []
	var _mark_regions: Array[Node2D] = []
	var _line_region_keys: Array = []
	var _post_region_keys: Array = []
	var _mark_region_keys: Array = []
	# Low-contrast, noninteractive ground infrastructure is retained in
	# panorama coordinates. Only contextual routes remain viewport-drawn.
	var _ground_lines_layer: Node2D
	var _ground_lines_key: Array = []
	var _retained_ground_ids: Dictionary = {}
	var _retained_native_lines: Array = []
	var _dynamic_edge_ids: Array = []
	var _has_dynamic_uplinks := false
	var _orbital_layer: Node2D
	var _border_layer: Node2D
	var draw_profiler_source: Callable

	func refresh(value: Dictionary, contacts: Array[Dictionary], kind: String, id: String,
			earlier: Array[Dictionary] = []) -> void:
		snapshot = value
		predictions.clear()
		_recent.clear()
		for contact in contacts:
			# Known catalogue members may have no finite local prediction.
			if not contact.is_empty():
				predictions[contact.id] = contact
		for contact in earlier:
			if contact.is_empty():
				continue
			var end: Variant = contact.get("end")
			if end is int and end <= int(snapshot.now) and end > int(snapshot.now) - 60:
				_recent[contact.id] = true
		selection_kind = kind
		selection_id = id
		var capture: Profiler = draw_profiler_source.call() if draw_profiler_source.is_valid() else null
		if capture != null:
			capture.begin_scope("ui.network_map_refresh")
		_update_visibility()
		_sync_ground_lines()
		_sync_coverage()
		_sync_node_hits()
		var key := _visual_signature()
		if key != _visual_key:
			_visual_key = key
			queue_redraw()
		_sync_traffic_geometry()
		_sync_backdrop_and_frame()
		_sync_ground_layer()
		_sync_orbital_layer()
		if capture != null:
			capture.end_scope()

	func _sync_orbital_layer() -> void:
		var orbital_key := _orbital_signature()
		if orbital_key != _orbital_key:
			_orbital_key = orbital_key
			if is_instance_valid(_orbital_layer):
				_orbital_layer.queue_redraw()

	# Only fields used by orbital glyph drawing; ground/edge progress does
	# not invalidate this fixed layer. Hover and resize have explicit paths.
	func _orbital_signature() -> Array:
		var key: Array = [palette_id]
		for id in snapshot.nodes:
			var node: Dictionary = snapshot.nodes[id]
			if node.definition.kind != "ORBITAL" or not _shown.has(id):
				continue
			key.append([id, _position_definition(node.definition), node.status, _local_contact(id),
				selection_kind == "node" and selection_id == id,
				not preview_nodes.is_empty() and preview_nodes[-1] == id, id in eligible_nodes, _hovering("node", id), _construction_dim(id)])
		return key

	# Extract the exact schematic position/class inputs rather than copying the
	# complete directory definition (services, names, etc.).
	func _position_definition(definition: Dictionary) -> Array:
		return [definition.kind, definition.position, definition.get("ground_anchor", Vector2.ZERO), definition.get("orbital_id", ""), definition.get("orbit_class", "")]

	# Compare only map-visible semantics. Registers still receive the complete
	# snapshot every refresh, including all ages, byte counts and capacities.
	func _visual_signature() -> Array:
		var key: Array = [palette_id, selection_kind, selection_id, preview_edges.duplicate(),
			preview_nodes.duplicate(), eligible_edges.duplicate(), eligible_nodes.duplicate(),
			preview_uplink, _shown.duplicate(), _operation_marks, _ground_lines_key]
		for id in snapshot.nodes:
			var node: Dictionary = snapshot.nodes[id]
			if _shown.has(id):
				key.append([id, _position_definition(node.definition), node.definition.get("forward", false), node.status, _local_contact(id),
					node.path.get("edges", []).duplicate() if node.status == "REACHABLE" else [],
					node.path.get("uplink", "") if node.status == "REACHABLE" else ""])
		for id in _visible_edges:
			var edge: Dictionary = snapshot.edges[id]
			key.append([id, edge.a, edge.b, edge.configured, edge.predicted, _active_edges.has(id),
				str(edge.connection.operation.get("phase","")), edge.has("orbital_id"), edge.has("crosslink"), edge.get("band", "")])
		for link in snapshot.uplinks:
			if link.configured:
				key.append([link.id, link.target, link.linked])
		if selection_kind == "bridge":
			var bridge: Dictionary = snapshot.bridges.get(selection_id, {})
			key.append([bridge.duplicate(true), bridge_uses_current_uplink(bridge, bridge.get("binding", {}).get("uplink", ""))])
		return key

	# CANVAS is the original composition reference, not a fixed crop.
	# Scale to the available height; use the same scalar for both axes.
	# A wider-than-panorama screen simply centers the entire panorama.
	func view_scale() -> float:
		return size.y / PANORAMA.y if size.y > 0.0 else 1.0

	func visible_extent() -> Vector2:
		if size.x <= 0.0 or size.y <= 0.0:
			return CANVAS
		return Vector2(minf(size.x / view_scale(), PANORAMA.x), PANORAMA.y)

	func pan_limit() -> float:
		return maxf(0.0, PANORAMA.x - visible_extent().x)

	# A reconstructed container initially has a provisional (often zero)
	# extent. Preserve the workspace's requested pan until layout settles.
	func restore_initial_pan(value: float) -> void:
		_requested_initial_pan = clampf(value, 0.0, PANORAMA.x)
		pan = _requested_initial_pan
		_initial_pan_pending = true

	func _schedule_initial_pan() -> void:
		# Wait for the next frame boundary without suspending a method on
		# this instance. A bound signal connection is removed automatically
		# when the instrument is freed during navigation.
		if not is_inside_tree() or not _initial_pan_pending:
			return
		var frame := get_tree().process_frame
		if not frame.is_connected(_finish_initial_pan):
			frame.connect(_finish_initial_pan, Object.CONNECT_ONE_SHOT)

	func _finish_initial_pan() -> void:
		if is_inside_tree() and _initial_pan_pending:
			_initial_pan_pending = false
			_apply_pan(_requested_initial_pan)

	func _ready() -> void:
		set_process(false)
		# Preserve original painter order: backdrop, parent connection lists,
		# then ground/orbital marks, frame and traffic. The backdrop cannot
		# intercept input; the parent still owns all GUI events.
		_terrain_layer = Node2D.new()
		_terrain_layer.name = "RetainedTerrainPanorama"
		_terrain_layer.show_behind_parent = true
		add_child(_terrain_layer)
		_terrain_layer.draw.connect(_draw_terrain_panorama)
		_backdrop_layer = Node2D.new()
		_backdrop_layer.name = "TerrainBackdrop"
		_backdrop_layer.show_behind_parent = true
		add_child(_backdrop_layer)
		_backdrop_layer.draw.connect(_draw_backdrop)
		_coverage_layer = Node2D.new()
		_coverage_layer.name = "SelectedLEOCoverage"
		_coverage_layer.show_behind_parent = true
		add_child(_coverage_layer)
		_coverage_layer.draw.connect(_draw_coverage)
		_ground_lines_layer = Node2D.new()
		_ground_lines_layer.name = "RetainedGroundConnections"
		_ground_lines_layer.show_behind_parent = true
		add_child(_ground_lines_layer)
		_ground_lines_layer.draw.connect(_draw_ground_lines)
		_ground_layer = Node2D.new()
		_ground_layer.name = "GroundInstallationMarks"
		add_child(_ground_layer)
		_ground_layer.draw.connect(_draw_ground)
		_create_ground_regions()
		_orbital_layer = Node2D.new()
		_orbital_layer.name = "FixedOrbitalMarks"
		add_child(_orbital_layer)
		_orbital_layer.draw.connect(_draw_orbitals)
		_border_layer = Node2D.new()
		_border_layer.name = "MapFrame"
		add_child(_border_layer)
		_border_layer.draw.connect(_draw_frame)
		_traffic_layer = Node2D.new()
		_traffic_layer.name = "RouteTrafficEffects"
		add_child(_traffic_layer)
		visibility_changed.connect(_traffic_visibility)
		resized.connect(_viewport_resized)
		mouse_exited.connect(_clear_hover)
		_viewport_resized(true)
		_sync_ground_lines()
		_sync_coverage()
		if _initial_pan_pending:
			call_deferred("_schedule_initial_pan")

	func _viewport_resized(initial: bool = false) -> void:
		cancel_drag()
		if _initial_pan_pending:
			# Do not clamp against the fallback reference extent in _ready.
			# Real resizes may temporarily clamp, but retain the request.
			if not initial and size.x > 0.0 and size.y > 0.0:
				_apply_pan(_requested_initial_pan)
		else:
			_apply_pan(pan)
		_clear_hits()
		_sync_node_hits()
		queue_redraw()
		if is_instance_valid(_orbital_layer):
			_orbital_layer.queue_redraw()
		_sync_backdrop_and_frame()
		_sync_ground_lines_transform()
		_sync_ground_layer()
		# A layer that drew at zero size may have no retained commands yet.
		if is_instance_valid(_ground_layer):
			_ground_layer.queue_redraw()
		for layer in _post_regions + _mark_regions:
			layer.queue_redraw()
		_sync_traffic_geometry()

	func _clear_hits() -> void:
		_node_hit_key = []
		_hit_nodes.clear()
		_hit_edges.clear()
		_hit_uplinks.clear()
		_hit_glyphs.clear()
		_hit_labels.clear()
		_clear_hover()

	func _clear_hover() -> void:
		_set_hover([])

	func _set_hover(candidates: Array) -> void:
		if candidates == _hover:
			return
		var orbital_hover := _has_orbital_hover(_hover) or _has_orbital_hover(candidates)
		_hover = candidates
		# Pointer hits can only produce nodes. Connections are telemetry,
		# not hover targets, so they never need a pointer-driven redraw.
		_sync_ground_layer()
		if orbital_hover and is_instance_valid(_orbital_layer):
			_sync_orbital_layer()

	func _has_orbital_hover(items: Array) -> bool:
		for item in items:
			if snapshot.get("nodes", {}).get(item.id, {}).get("definition", {}).get("kind", "") == "ORBITAL":
				return true
		return false

	# The hit transform and geometry belong to the current publication and
	# effective viewport, not to the last deferred CanvasItem draw. The
	# ordered key holds exactly the visible glyph positions and hit classes.
	func _sync_node_hits() -> void:
		_scale_factor = view_scale()
		var extent := visible_extent()
		_origin = Vector2(maxf(0.0, size.x - extent.x * _scale_factor) * 0.5, 0.0)
		var crop := Rect2(Vector2.ZERO, extent)
		var key: Array = []
		if not snapshot.is_empty() and size.x > 0.0 and size.y > 0.0:
			if crop.has_point(ground_point("MERIDIAN")):
				key.append(["MERIDIAN", ground_point("MERIDIAN"), "station", snapshot.get("authored_layout", false)])
			for id in snapshot.nodes:
				if not _shown.has(id):
					continue
				var p := _point(id)
				if not crop.has_point(p):
					continue
				var definition: Dictionary = snapshot.nodes[id].definition
				var kind := "ground"
				if definition.kind == "ORBITAL":
					kind = "heo" if definition.get("orbit_class", "") == "HEO" else "leo"
				key.append([id, p, kind])
		if key == _node_hit_key:
			return
		_node_hit_key = key
		_hit_nodes.clear()
		_hit_glyphs.clear()
		for label_id in _hit_labels.keys():
			if label_id.begins_with("node/"):
				_hit_labels.erase(label_id)
		for entry in key:
			var id: String = entry[0]
			var p: Vector2 = entry[1]
			match entry[2]:
				"station":
					var rect := _station_rect()
					_hit_nodes[id] = rect
					_hit_glyphs[id] = rect
					if snapshot.get("authored_layout", false):
						_record_label("node", id, _backed_ground_label_rect(p, GROUND_LABEL_TOP, "MERIDIAN", 13))
					else:
						_record_label("node", id, Rect2(p + Vector2(-33, 6), Vector2(80, 18)))
				"heo", "leo":
					var heo: bool = entry[2] == "heo"
					_hit_nodes[id] = Rect2(p - Vector2(17, 14), Vector2(34, 36))
					_hit_glyphs[id] = Rect2(p - Vector2(8, 8), Vector2(16, 16))
					_record_label("node", id, Rect2(p + Vector2(-22 if heo else -15, 9), Vector2(90 if heo else 31, 15)))
				_:
					_hit_nodes[id] = Rect2(p - Vector2(40,22), Vector2(80,58))
					_hit_glyphs[id] = Rect2(p - Vector2(22,22), Vector2(44,44))
					# The authored label is centered below the largest selection bracket.
					if snapshot.get("authored_layout", false):
						_record_label("node", id, Rect2(p + Vector2(-40, GROUND_LABEL_TOP), Vector2(80, 36)))
					else:
						_record_label("node", id, Rect2(p + Vector2(-29, 22), Vector2(80, 24)))
		# A disappearing contact must not retain an invalid hover. Retain
		# order/ambiguity for remaining visible nodes.
		var retained: Array = []
		for item in _hover:
			if _hit_nodes.has(item.id):
				retained.append(item)
		_set_hover(retained)

	func _hovering(kind: String, id: String) -> bool:
		return {"kind": kind, "id": id} in _hover

	func _record_label(kind: String, id: String, rect: Rect2) -> void:
		_hit_labels[kind + "/" + id] = rect

	# Only equipment glyphs and node labels are interactive in INSPECT.
	# Connection linework is telemetry, so dragging across it pans.
	func hit_candidates(p: Vector2) -> Array:
		if not Rect2(Vector2.ZERO, visible_extent()).has_point(p):
			return []
		var exact: Array = []
		for id in _hit_glyphs:
			if _hit_glyphs[id].has_point(p):
				exact.append({"kind": "node", "id": id})
		if not exact.is_empty():
			return exact
		for key in _hit_labels:
			if key.begins_with("node/") and _hit_labels[key].has_point(p):
				exact.append({"kind": key.get_slice("/", 0), "id": key.get_slice("/", 1)})
		if not exact.is_empty():
			return exact
		var distances: Array = []
		var scale := maxf(_scale_factor, 0.001)
		for id in _hit_nodes:
			if _hit_nodes[id].has_point(p):
				var rect: Rect2 = _hit_nodes[id]
				distances.append({"kind": "node", "id": id, "distance": p.distance_to(rect.get_center()) * scale})
		return _closest_hits(distances, 2.0)

	# Only BUILD has actionable tracks. Compute from current geometry on
	# release, so a drag across the line still pans and inspection stays passive.
	func build_track_hits(p: Vector2) -> Array:
		if preview_nodes.is_empty() or not Rect2(Vector2.ZERO,visible_extent()).has_point(p):
			return []
		var distances: Array = []
		for id in eligible_edges:
			var edge: Dictionary = snapshot.edges.get(id,{})
			if edge.is_empty() or not edge.predicted:
				continue
			var points: Array = _ground_edge_points(edge,false) if edge.get("band","") in ["HF","VHF"] else [_point(edge.a),_point(edge.b)]
			var segment := _clip_segment(points[0],points[1])
			if segment.is_empty():
				continue
			var nearest := Geometry2D.get_closest_point_to_segment(p,segment[0],segment[1])
			var distance := p.distance_to(nearest)*maxf(_scale_factor,0.001)
			if distance <= 5.0:
				distances.append({"kind":"hop","id":id,"distance":distance})
		return _closest_hits(distances,0.75)

	func _closest_hits(distances: Array, tolerance: float) -> Array:
		var nearest := INF
		for item in distances:
			nearest = minf(nearest, item.distance)
		var result: Array = []
		for item in distances:
			if item.distance <= nearest + tolerance:
				result.append({"kind": item.kind, "id": item.id})
		return result

	func set_pan(value: float) -> void:
		# An explicit operator pan supersedes the deferred restoration.
		_initial_pan_pending = false
		_apply_pan(value)

	func _apply_pan(value: float) -> void:
		var next := clampf(value, 0.0, pan_limit())
		if is_equal_approx(next, pan):
			return
		var capture: Profiler = draw_profiler_source.call() if draw_profiler_source.is_valid() else null
		if capture != null:
			capture.begin_scope("ui.network_pan")
		pan = next
		# Keep hit coordinates immediately current; do not invalidate retained
		# marks/terrain merely because their panorama transform changed.
		_clear_hits()
		_sync_node_hits()
		var authored: bool = snapshot.get("authored_layout", false)
		if not authored or not _dynamic_edge_ids.is_empty() or _has_dynamic_uplinks:
			queue_redraw()
		_sync_backdrop_and_frame()
		_sync_ground_lines_transform()
		_sync_ground_layer(authored)
		pan_changed.emit(pan)
		_sync_traffic_geometry()
		if capture != null:
			capture.end_scope()

	func ground_anchor(id: String) -> Vector2:
		if id != "MERIDIAN" and snapshot.nodes.has(id):
			var authored: Variant = snapshot.nodes[id].definition.get("ground_anchor")
			if authored is Vector2:
				return authored
		# Future known ground nodes without an authored anchor use the
		# existing illustrative directory position as a fallback.
		var anchor: Vector2 = GROUND_ANCHORS.get(id, Vector2.ZERO)
		if not GROUND_ANCHORS.has(id):
			var p: Vector2 = snapshot.nodes[id].definition.position
			anchor = Vector2(80 + p.x * 2720, 205 + p.y * 190)
		return anchor + Vector2(480,0)

	static func coverage_bounds(span: Dictionary) -> Vector2:
		return Vector2(float(span.left),float(span.right))

	func ground_point(id: String) -> Vector2:
		return ground_anchor(id) - Vector2(pan, 0)

	func _station_rect() -> Rect2:
		if snapshot.get("authored_layout", false):
			return Rect2(ground_point("MERIDIAN") - Vector2.ONE * MERIDIAN_ICON_SIZE * 0.5, Vector2.ONE * MERIDIAN_ICON_SIZE)
		return Rect2(ground_point("MERIDIAN") - STATION_SIZE * STATION_FOOT, STATION_SIZE)

	func _point(id: String) -> Vector2:
		if id == "MERIDIAN":
			return ground_point("MERIDIAN") if snapshot.get("authored_layout", false) else _station_rect().position + STATION_SIZE * STATION_COMMS
		var definition: Dictionary = snapshot.nodes[id].definition
		if definition.kind == "ORBITAL":
			# Keep both orbital groups fixed to the screen, not the
			# panorama. Adapt their horizontal spacing when it resizes.
			var width_ratio := visible_extent().x / CANVAS.x
			if definition.has("orbital_id"):
				var serial := int(String(definition.orbital_id).get_slice("-", 1))
				if definition.get("orbit_class", "") == "HEO":
					return Vector2((270.0 if serial == 21 else 690.0) * width_ratio, 26.0)
				return Vector2((45.0 + float(serial - 1) * 45.7) * width_ratio, 77.0 if serial % 2 == 1 else 93.0)
			return Vector2(definition.position.x * visible_extent().x, 77.0)
		return ground_point(id)

	func focus_node(id: String) -> void:
		if id != "MERIDIAN" and (not snapshot.nodes.has(id) or snapshot.nodes[id].definition.kind == "ORBITAL"):
			return
		var p := ground_point(id)
		var width := visible_extent().x
		var margin := minf(45.0, width * 0.25)
		if p.x < margin or p.x > width - margin:
			set_pan(pan + p.x - width * 0.5)

	func _local_contact(id: String) -> String:
		var contact: Dictionary = predictions.get(id, {})
		if contact.get("visible", false):
			return "VISIBLE"
		var aos: Variant = contact.get("seconds_to_start")
		if aos is int and aos <= 120:
			return "APPROACH"
		if _recent.has(id):
			return "DEPARTED"
		return "REMOTE"

	# Inspection reveals current predicted neighbors of a forwarding node.
	# BUILD instead uses its pinned path and noncyclic next-hop choices.
	# Neither preview is evidence of physical delivery or command readiness.
	func _inspection_candidate(id: String) -> bool:
		if not preview_nodes.is_empty() or selection_kind != "node":
			return false
		var node: Dictionary = snapshot.nodes.get(selection_id, {})
		if not snapshot.get("authored_layout", false) and not node.get("definition", {}).get("forward", false):
			return false
		var edge: Dictionary = snapshot.edges[id]
		return edge.predicted and selection_id in [edge.a, edge.b]

	# Draw observed/configured infrastructure and contextual predictions.
	func _edge_relevant(id: String, active_edges: Dictionary) -> bool:
		var edge: Dictionary = snapshot.edges[id]
		if edge.configured or not edge.connection.operation.is_empty() or active_edges.has(id) or id in preview_edges:
			return true
		if selection_kind == "edge" and selection_id == id:
			return true
		for chain in snapshot.chains:
			if chain.status == "ACTIVE" and id in chain.path.edges:
				return true
		if selection_kind == "bridge":
			var bridge: Dictionary = snapshot.bridges.get(selection_id, {})
			for hop in bridge.get("orbital_hops", []):
				if hop[0] == id:
					return true
		if snapshot.get("authored_layout", false) and not edge.has("orbital_id") and not edge.has("crosslink"):
			return true # All known terrestrial infrastructure; statuses remain separate.
		return _inspection_candidate(id) or (not preview_nodes.is_empty() and id in eligible_edges and edge.predicted)

	func _edge_visible(id: String, active_edges: Dictionary) -> bool:
		var edge: Dictionary = snapshot.edges[id]
		return _shown.has(edge.a) and _shown.has(edge.b) and _edge_relevant(id, active_edges)

	func _update_visibility() -> void:
		_shown = {"MERIDIAN": true}
		_active_edges = {}
		var relevant_edges: Array = []
		for id in snapshot.nodes:
			var node: Dictionary = snapshot.nodes[id]
			var definition: Dictionary = node.definition
			if definition.kind != "ORBITAL" or definition.get("orbit_class", "") == "HEO" or show_all_satellites or _local_contact(id) != "REMOTE":
				_shown[id] = true
			if node.get("status", "") == "REACHABLE":
				for edge in node.get("path", {}).get("edges", []):
					_active_edges[edge] = true
		if selection_kind == "node" and snapshot.nodes.has(selection_id):
			_shown[selection_id] = true
		for id in preview_nodes:
			_shown[id] = true
		for id in snapshot.edges:
			if _edge_relevant(id, _active_edges):
				relevant_edges.append(id)
				var edge: Dictionary = snapshot.edges[id]
				_shown[edge.a] = true
				_shown[edge.b] = true
		for link in snapshot.uplinks:
			if link.configured:
				_shown[link.target] = true
		if selection_kind == "bridge":
			var bridge: Dictionary = snapshot.bridges.get(selection_id, {})
			if not bridge.is_empty():
				_shown[bridge.binding.target] = true
		for chain in snapshot.chains:
			if chain.status == "ACTIVE":
				for id in chain.path.nodes:
					_shown[id] = true

		if context_only:
			var relevant := {}
			relevant[selection_id] = true
			var selected: Dictionary = snapshot.nodes.get(selection_id, {})
			for id in selected.get("path", {}).get("nodes", []):
				relevant[id] = true
			for link in snapshot.uplinks:
				if link.configured:
					relevant[link.target] = true
			for id in _shown.keys():
				if snapshot.nodes.has(id) and snapshot.nodes[id].definition.kind == "ORBITAL" and not relevant.has(id):
					_shown.erase(id)
		_visible_edges = []
		for id in relevant_edges:
			var edge: Dictionary = snapshot.edges[id]
			if _shown.has(edge.a) and _shown.has(edge.b):
				_visible_edges.append(id)
		_operation_marks = chain_marks()

	# Clip mixed-layer segments to the logical map viewport before drawing
	# or recording hit regions. The ground translation is never applied to
	# orbital positions.
	func _clip_segment(a: Vector2, b: Vector2) -> Array:
		var delta := b - a
		var lo := 0.0
		var hi := 1.0
		var extent := visible_extent()
		for axis in range(2):
			if absf(delta[axis]) < 0.00001:
				if a[axis] < 0 or a[axis] > extent[axis]:
					return []
				continue
			var first: float = -a[axis] / delta[axis]
			var last: float = (extent[axis] - a[axis]) / delta[axis]
			lo = maxf(lo, minf(first, last))
			hi = minf(hi, maxf(first, last))
			if lo > hi:
				return []
		return [a + delta * lo, a + delta * hi]

	func _label(at: Vector2, value: String, ink: Color, font_size: int = 13, layer: CanvasItem = null) -> void:
		var target: CanvasItem = self if layer == null else layer
		target.draw_string(get_theme_default_font(), at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)

	func _duration(seconds: int) -> String:
		return "%02d:%02d" % [floori(float(seconds) / 60.0), seconds % 60]

	static func dash_segments(a: Vector2,b: Vector2,dash: float) -> PackedVector2Array:
		var length := a.distance_to(b)
		if length < 0.1:
			return PackedVector2Array()
		var direction := (b - a) / length
		var offset := 0.0
		var segments := PackedVector2Array()
		while offset < length:
			segments.append(a + direction * offset)
			segments.append(a + direction * minf(length, offset + dash))
			offset += dash * 2.0
		return segments

	func _dash(a: Vector2, b: Vector2, ink: Color, width: float = 1.0, dash: float = 6.0, layer: CanvasItem = null) -> void:
		var segments := dash_segments(a,b,dash)
		if not segments.is_empty():
			var target: CanvasItem = self if layer == null else layer
			target.draw_multiline(segments, ink, width, true)

	func _brackets(p: Vector2, r: float, ink: Color, layer: CanvasItem = null) -> void:
		var target: CanvasItem = self if layer == null else layer
		for x in [-1.0, 1.0]:
			for y in [-1.0, 1.0]:
				var corner := p + Vector2(x, y) * r
				target.draw_line(corner, corner - Vector2(x * 7, 0), ink, 2.0)
				target.draw_line(corner, corner - Vector2(0, y * 7), ink, 2.0)

	func _ground_shape(points: PackedVector2Array, ink: Color, fill: Color, target: CanvasItem) -> void:
		target.draw_colored_polygon(points, fill)
		points.append(points[0])
		target.draw_polyline(points, ink, 1.5, true)

	func _draw_ground_glyph(kind: String, p: Vector2, ink: Color, fill: Color, target: CanvasItem) -> void:
		match kind:
			"OBSERVATORY":
				target.draw_circle(p,15,fill)
				target.draw_arc(p,15,0,TAU,32,ink,1.5,true)
				target.draw_arc(p,7,0,TAU,20,ink,1.3,true)
				for v in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
					target.draw_line(p+v*7,p+v*15,ink,1.3)
			"RESEARCH", "LOGISTICS":
				var rect := Rect2(p-Vector2(15,13),Vector2(30,26))
				target.draw_rect(rect,fill)
				target.draw_rect(rect,ink,false,1.5)
				target.draw_line(p+Vector2(-15,-4),p+Vector2(15,-4),ink,1.2)
				if kind == "LOGISTICS":
					for x in [-5,5]:
						target.draw_line(p+Vector2(x,-13),p+Vector2(x,13),ink,1.2)
				else:
					target.draw_rect(Rect2(p-Vector2(6,4),Vector2(12,13)),ink,false,1.2)
					target.draw_line(p+Vector2(-6,3),p+Vector2(6,3),ink,1.2)
			"CONTROL":
				_ground_shape(PackedVector2Array([p+Vector2(-8,-14),p+Vector2(8,-14),p+Vector2(16,0),p+Vector2(8,14),p+Vector2(-8,14),p+Vector2(-16,0)]),ink,fill,target)
				target.draw_rect(Rect2(p-Vector2(6,6),Vector2(12,12)),ink,false,1.4)
			"MILITARY":
				_ground_shape(PackedVector2Array([p+Vector2(-14,-14),p+Vector2(14,-14),p+Vector2(14,5),p+Vector2(0,16),p+Vector2(-14,5)]),ink,fill,target)
				for y in [-5,2]:
					target.draw_line(p+Vector2(-7,y),p+Vector2(7,y),ink,1.5)
			"WEATHER":
				target.draw_circle(p, 15, fill)
				target.draw_arc(p, 15, 0, TAU, 32, ink, 1.6, true)
				target.draw_polyline(PackedVector2Array([p+Vector2(-10,3), p+Vector2(-5,-4), p, p+Vector2(5,5), p+Vector2(10,-3)]), ink, 1.5, true)
			_:
				var shape := PackedVector2Array([p+Vector2(0,-16), p+Vector2(15,12), p+Vector2(-15,12)])
				target.draw_colored_polygon(shape, fill)
				shape.append(shape[0])
				target.draw_polyline(shape, ink, 1.6, true)
				target.draw_line(p + Vector2(0,-7), p + Vector2(0,7), ink, 1.3)
				target.draw_line(p + Vector2(-6,2), p + Vector2(6,2), ink, 1.3)
				if kind == "GATEWAY":
					target.draw_arc(p+Vector2(0,-7),8,0.2,PI-0.2,16,ink,1.4,true)

	# Capability comes from the known installed equipment, never contact state.
	static func _has_sat_icon(definition: Dictionary) -> bool:
		var kind: String = definition.get("kind", "")
		return GROUND_ICONS.has(kind) and kind != "RELAY" and int(definition.get("dishes", 0)) > 0

	static func _sat_icon_rotation(kind: String) -> float:
		return FACILITY_SAT_ROTATION if kind in ["RESEARCH", "LOGISTICS"] else 0.0

	static func ground_mask_source(kind: String, backing: bool) -> Rect2:
		var pair := GROUND_MASK_ORDER.find(kind)
		if pair < 0:
			return Rect2()
		if kind == "SAT":
			return Rect2(Vector2(70 if backing else 2,134)*3.0,Vector2(192,192))
		if kind == "REPOSITORY":
			return Rect2(Vector2(182 if backing else 138,134)*3.0,Vector2(120,120))
		var tile := pair*2+int(backing)
		return Rect2(Vector2(2+(tile%6)*44,2+floori(float(tile)/6.0)*44)*3.0,Vector2(120,120))

	func _draw_ground_mask(target: CanvasItem, kind: String, backing: bool, rect: Rect2, ink: Color, fallback: Texture2D) -> void:
		var source := ground_mask_source(kind,backing)
		if GROUND_MASK_ATLAS.get_size() == GROUND_MASK_SIZE and source.has_area():
			target.draw_texture_rect_region(GROUND_MASK_ATLAS,rect,source,ink)
		else:
			target.draw_texture_rect(fallback,rect,false,ink)

	# The base canvas is 40 x 40 with anchor (20,20). The independent
	# 64 x 64 SAT canvas has anchor (32,36). Both use the same unit scale.
	# Paint BOTH masks first so the SAT clearance does not erase the frame.
	func _draw_authored_ground_icon(kind: String, p: Vector2, ink: Color, fill: Color, target: CanvasItem, sat: bool) -> void:
		var pair: Array = GROUND_ICONS.get(kind, [])
		if pair.is_empty():
			_draw_ground_glyph(kind, p, ink, fill, target)
			return
		var rect := Rect2(p - Vector2.ONE * GROUND_ICON_SIZE * 0.5, Vector2.ONE * GROUND_ICON_SIZE)
		_draw_ground_mask(target,kind,true,rect,fill,pair[1])
		var sat_rect := Rect2(Vector2(-32, -36), Vector2(64, 64))
		var sat_scale := Vector2.ONE * (GROUND_ICON_SIZE / 40.0)
		var angle := _sat_icon_rotation(kind)
		if sat:
			target.draw_set_transform(p, angle, sat_scale)
			_draw_ground_mask(target,"SAT",true,sat_rect,fill,SAT_BACKING)
			target.draw_set_transform(Vector2.ZERO)
		_draw_ground_mask(target,kind,false,rect,ink,pair[0])
		if sat:
			target.draw_set_transform(p, angle, sat_scale)
			_draw_ground_mask(target,"SAT",false,sat_rect,ink,SAT_ICON)
			target.draw_set_transform(Vector2.ZERO)

	# Labels use the same panel tint as masks, keeping links out of the text.
	# Keep the identification at a fixed top edge independent of state.
	func _backed_ground_label_rect(p: Vector2, top: float, value: String, font_size: int) -> Rect2:
		var font := get_theme_default_font()
		var width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		return Rect2(p + Vector2(-width * 0.5 - 2.0, top), Vector2(width + 4.0, font.get_height(font_size) + 2.0))

	func _backed_ground_label(p: Vector2, top: float, value: String, ink: Color, fill: Color, font_size: int, target: CanvasItem) -> float:
		var font := get_theme_default_font()
		var rect := _backed_ground_label_rect(p, top, value, font_size)
		target.draw_rect(rect, fill)
		target.draw_string(font, rect.position + Vector2(2, 1.0 + font.get_ascent(font_size)), value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)
		return rect.size.y

	# A retained bridge may belong to a previously tracked target or rack.
	func bridge_uses_current_uplink(bridge: Dictionary, uplink: String) -> bool:
		var binding: Dictionary = bridge.get("binding", {})
		return not binding.is_empty() and binding.get("uplink", "") == uplink and snapshot.get("bindings", {}).get(uplink, {}) == binding

	# Explicit operation phase marks are distinct from verified-route lines.
	func chain_marks() -> Dictionary:
		var marks := {}
		for chain in snapshot.get("chains", []):
			if chain.status != "ACTIVE":
				continue
			for i in range(chain.path.edges.size()):
				var id: String = chain.path.edges[i]
				var phase := "READY" if i < int(chain.next_index) else ("NEXT" if i > int(chain.next_index) else "WAIT")
				if i == int(chain.next_index):
					for tr in snapshot.get("control_pending", []):
						if tr.uplink == chain.binding.uplink and tr.edge == id:
							phase = tr.phase
							break
				if not marks.has(id):
					marks[id] = []
				marks[id].append("%d/%d %s" % [i + 1, chain.path.edges.size(), phase])
		return marks

	# The original cropped texture command and fixed map captions are
	# retained together. Panning changes the source rect, but route,
	# selection and observation changes alone cannot invalidate them.
	func _sync_backdrop_and_frame() -> void:
		if not is_instance_valid(_backdrop_layer) or not is_instance_valid(_border_layer):
			return
		var populated := not snapshot.is_empty()
		var authored: bool = snapshot.get("authored_layout", false)
		if is_instance_valid(_terrain_layer):
			_terrain_layer.visible = authored and populated and not diagnostic_omit_terrain
			var factor := view_scale()
			var origin := Vector2(maxf(0.0, size.x - visible_extent().x * factor) * 0.5, 0.0)
			_terrain_layer.position = origin - Vector2(pan * factor, 0)
			_terrain_layer.scale = Vector2.ONE * factor
			var terrain_key: Array = [authored, populated, palette_id]
			if terrain_key != _terrain_key:
				_terrain_key = terrain_key
				_terrain_layer.queue_redraw()
		var next_backdrop: Array = [populated, size, palette_id, authored, 0.0 if authored else pan]
		if next_backdrop != _backdrop_key:
			_backdrop_key = next_backdrop
			_backdrop_layer.queue_redraw()
		var next_frame: Array = [populated, size, palette_id]
		if next_frame != _frame_key:
			_frame_key = next_frame
			_border_layer.queue_redraw()


	# Only a directly selected, known ordinary LEO gets a footprint.
	# No selection or outside-panorama contact produces no draw commands.
	func _sync_coverage() -> void:
		if not is_instance_valid(_coverage_layer):
			return
		var key: Array = []
		if snapshot.get("authored_layout", false) and selection_kind == "node":
			var definition: Dictionary = snapshot.get("nodes",{}).get(selection_id,{}).get("definition",{})
			if definition.get("orbit_class","") == "LEO":
				var spans: Array = snapshot.get("leo_coverage",{}).get(selection_id,[])
				if not spans.is_empty():
					key = [palette_id,selection_id,spans.duplicate(true)]
		if key != _coverage_key:
			_coverage_key = key
			_coverage_layer.queue_redraw()

	func _draw_coverage() -> void:
		if _coverage_key.is_empty():
			return
		var capture: Profiler = draw_profiler_source.call() if draw_profiler_source.is_valid() else null
		if capture != null:
			capture.begin_scope("ui.network_draw_coverage")
		var ink := Colors.color(palette_id,"accent")
		var fill := Color(ink,0.10)
		var boundary := Color(ink,0.65)
		# Ground map only: retain fixed HEO/LEO rows and caption space.
		for span in _coverage_key[2]:
			var bounds := coverage_bounds(span)
			var left := maxf(0.0,bounds.x)
			var right := minf(PANORAMA.x,bounds.y)
			if right <= left:
				continue
			_coverage_layer.draw_rect(Rect2(left,GROUND_TOP,right-left,PANORAMA.y-GROUND_TOP),fill)
			for x in [bounds.x,bounds.y]:
				if x >= 0.0 and x <= PANORAMA.x:
					_dash(Vector2(x,GROUND_TOP),Vector2(x,PANORAMA.y),boundary,1.2,6.0,_coverage_layer)
			# Short top rule is not a native-session/route indicator.
			_coverage_layer.draw_line(Vector2(left,GROUND_TOP),Vector2(right,GROUND_TOP),boundary,1.0,true)
		if capture != null:
			capture.end_scope()

	func _draw_terrain_panorama() -> void:
		if not snapshot.get("authored_layout", false) or snapshot.is_empty():
			return
		_terrain_layer.draw_rect(Rect2(Vector2.ZERO, PANORAMA), Colors.color(palette_id, "panel"))
		_terrain_layer.draw_texture_rect(TERRAIN, Rect2(Vector2.ZERO, PANORAMA), false, Colors.color(palette_id, "muted"))

	func _draw_backdrop() -> void:
		if snapshot.is_empty() or size.x <= 0.0 or size.y <= 0.0:
			return
		var capture: Profiler = draw_profiler_source.call() if draw_profiler_source.is_valid() else null
		if capture != null:
			capture.begin_scope("ui.network_draw_backdrop")
		var factor := view_scale()
		var extent := visible_extent()
		var origin := Vector2(maxf(0.0, size.x - extent.x * factor) * 0.5, 0.0)
		var fill := Colors.color(palette_id, "panel")
		var muted := Colors.color(palette_id, "muted")
		var border := Colors.color(palette_id, "border")
		if snapshot.get("authored_layout", false):
			# Fixed letterbox and captions sit above the translating texture.
			if origin.x > 0.0:
				_backdrop_layer.draw_rect(Rect2(Vector2.ZERO, Vector2(origin.x,size.y)), fill)
				_backdrop_layer.draw_rect(Rect2(Vector2(origin.x+extent.x*factor,0), Vector2(origin.x,size.y)), fill)
		else:
			_backdrop_layer.draw_rect(Rect2(Vector2.ZERO, size), fill)
		_backdrop_layer.draw_set_transform(origin, 0.0, Vector2.ONE * factor)
		if not snapshot.get("authored_layout", false):
			_backdrop_layer.draw_rect(Rect2(Vector2.ZERO, extent), fill)
			_backdrop_layer.draw_texture_rect_region(TERRAIN, Rect2(Vector2.ZERO, extent), Rect2(Vector2(pan, 0), extent), muted)
		_backdrop_layer.draw_line(Vector2(8, 55), Vector2(extent.x - 8, 55), border, 0.8)
		_label(Vector2(12, 15), "HEO // LOGICAL", muted, 12, _backdrop_layer)
		_label(Vector2(12, 66), "LEO", muted, 12, _backdrop_layer)
		_label(Vector2(12, GROUND_TOP+16), "REGIONAL RELIEF / NTS", muted, 12, _backdrop_layer)
		_backdrop_layer.draw_set_transform(Vector2.ZERO)
		if capture != null:
			capture.end_scope()


	# Shared offset geometry. Canonical endpoint ordering comes from the
	# compiler, so dual-band tracks stay on the same side during panning.
	func _ground_edge_points(edge: Dictionary, panorama: bool) -> Array:
		var a := ground_anchor(edge.a) if panorama else _point(edge.a)
		var b := ground_anchor(edge.b) if panorama else _point(edge.b)
		var band: String = edge.get("band", "")
		var other := "GROUND:%s:%s:%s" % ["VHF" if band == "HF" else "HF", edge.a, edge.b]
		if snapshot.edges.has(other):
			var offset := (b-a).normalized().orthogonal() * (3.0 if band == "HF" else -3.0)
			a += offset
			b += offset
		return [a,b]


	# Each region owns its native draw list and its exact visible-content
	# dependency key. Region coordinates remain in the common panorama.
	# Long records are assigned once to their original midpoint region;
	# ordered child runs narrow the actual canvas bounds for HF dashes.
	func _ground_region(x: float) -> int:
		return clampi(floori(x / GROUND_REGION_WIDTH), 0, GROUND_REGION_COUNT-1)

	func _create_ground_regions() -> void:
		for i in range(GROUND_REGION_COUNT):
			var layer := Node2D.new()
			layer.name = "GroundLines%02d" % i
			_ground_lines_layer.add_child(layer)
			_line_regions.append(layer)
			_line_region_keys.append([])
			_line_chunk_plans.append([])
			_line_chunk_layers.append([])
			_line_chunk_palette.append("")
		# Keep every post/association below the installation glyphs.
		for i in range(GROUND_REGION_COUNT):
			var layer := Node2D.new()
			layer.name = "GroundPosts%02d" % i
			_ground_layer.add_child(layer)
			_post_regions.append(layer)
			_post_region_keys.append([])
			layer.draw.connect(_draw_mark_region.bind(i,true))
		for i in range(GROUND_REGION_COUNT):
			var layer := Node2D.new()
			layer.name = "GroundMarks%02d" % i
			_ground_layer.add_child(layer)
			_mark_regions.append(layer)
			_mark_region_keys.append([])
			layer.draw.connect(_draw_mark_region.bind(i,false))

	func _empty_region_keys() -> Array:
		var result: Array = []
		for i in range(GROUND_REGION_COUNT):
			result.append([palette_id])
		return result

	func _update_region_keys(next: Array, current: Array, layers: Array[Node2D]) -> void:
		for i in range(layers.size()):
			if current[i] != next[i]:
				current[i] = next[i]
				layers[i].queue_redraw()

	func _sync_line_regions() -> void:
		if _line_regions.is_empty():
			return
		var keys := _empty_region_keys()
		for record in _retained_ground_ids.values():
			var center: Vector2 = (record[0]+record[1])*0.5
			keys[_ground_region(center.x)].append([record,1.2])
		for record in _retained_native_lines:
			var center: Vector2 = (record[0]+record[1])*0.5
			keys[_ground_region(center.x)].append([record,1.0])
		for i in range(keys.size()):
			if keys[i] != _line_region_keys[i]:
				_line_region_keys[i] = keys[i]
				_sync_line_chunks(i)

	# Preserve the previous region/record/segment painter order exactly.
	# Every HF segment is generated from the full route's original origin
	# and dash phase, never from a crop or chunk boundary. No new AA caps.
	# Tight consecutive bounds let the canvas cull invisible stroke runs
	# without regenerating commands on pan. Oversize solid lines stay whole.
	static func line_chunk_plan(key: Array, span: float = GROUND_LINE_CHUNK_SPAN) -> Array:
		var result: Array = []
		var chunk: Dictionary = {}
		for i in range(1,key.size()):
			var record: Array = key[i][0]
			var width: float = key[i][1]
			var hf: bool = record[2] == "HF"
			var segments := dash_segments(record[0],record[1],7.0) if hf else PackedVector2Array([record[0],record[1]])
			var command: Array = []
			for at in range(0,segments.size(),2):
				var a: Vector2 = segments[at]
				var b: Vector2 = segments[at+1]
				var lo := minf(a.x,b.x)
				var hi := maxf(a.x,b.x)
				if not chunk.is_empty() and maxf(float(chunk.hi),hi)-minf(float(chunk.lo),lo)>span:
					result.append(chunk)
					chunk = {}
					command = []
				if chunk.is_empty():
					chunk = {"lo":lo,"hi":hi,"commands":[]}
				else:
					chunk.lo = minf(float(chunk.lo),lo)
					chunk.hi = maxf(float(chunk.hi),hi)
				if command.is_empty():
					command = [record[2],record[3],width,[]]
					chunk.commands.append(command)
				command[3].append(a)
				command[3].append(b)
		if not chunk.is_empty():
			result.append(chunk)
		return result

	func _sync_line_chunks(index: int) -> void:
		var next := line_chunk_plan(_line_region_keys[index])
		var previous: Array = _line_chunk_plans[index]
		var layers: Array = _line_chunk_layers[index]
		_line_chunk_plans[index] = next
		while layers.size()>next.size():
			var retired: Node2D = layers.pop_back()
			_line_regions[index].remove_child(retired)
			retired.queue_free()
		for slot in range(next.size()):
			if slot>=layers.size():
				var layer := Node2D.new()
				layer.name = "StrokeRun%03d" % slot
				_line_regions[index].add_child(layer)
				layers.append(layer)
				layer.draw.connect(_draw_line_chunk.bind(index,slot))
			elif slot>=previous.size() or previous[slot]!=next[slot] or _line_chunk_palette[index]!=palette_id:
				layers[slot].queue_redraw()
		_line_chunk_palette[index] = palette_id


	func _sync_mark_regions(key: Array) -> void:
		if _mark_regions.is_empty():
			return
		var posts := _empty_region_keys()
		var marks := _empty_region_keys()
		if snapshot.get("authored_layout", false):
			for i in range(1,key.size()):
				var record: Array = key[i]
				var id: String = record[0]
				if id == "MERIDIAN":
					marks[_ground_region(ground_anchor(id).x)].append(record)
				elif snapshot.get("monitoring_posts",{}).has(id):
					var p: Vector2 = record[1]
					posts[_ground_region(p.x)].append(record)
				else:
					var p: Vector2 = record[2]
					marks[_ground_region(p.x)].append(record)
		_update_region_keys(posts,_post_region_keys,_post_regions)
		_update_region_keys(marks,_mark_region_keys,_mark_regions)

	func _draw_line_chunk(index: int,slot: int) -> void:
		var capture: Profiler = draw_profiler_source.call() if draw_profiler_source.is_valid() else null
		if capture != null:
			capture.begin_scope("ui.network_draw_retained_ground_lines")
		var target: Node2D = _line_chunk_layers[index][slot]
		var chunk: Dictionary = _line_chunk_plans[index][slot]
		for command in chunk.commands:
			var ink := Colors.color(palette_id,command[1])
			var width: float = command[2]
			var points: Array = command[3]
			if command[0]=="HF":
				target.draw_multiline(PackedVector2Array(points),ink,width,true)
			else:
				target.draw_line(points[0],points[1],ink,width,true)
		if capture != null:
			capture.end_scope()

	func _draw_mark_region(index: int, posts: bool) -> void:
		var key: Array = _post_region_keys[index] if posts else _mark_region_keys[index]
		if key.size() <= 1 or not snapshot.get("authored_layout",false):
			return
		if not posts:
			_draw_authored_mark_region(_mark_regions[index],key)
			return
		var ids := {}
		for i in range(1,key.size()):
			ids[key[i][0]] = true
		_draw_ground_items(_post_regions[index],ids)

	# Reorder only contiguous, mutually disjoint marks inside the existing
	# ordered region. A conservative paint envelope includes modifier rotation,
	# selection/AA and every text backing/overhang. An overlap is a hard
	# barrier; later marks cannot jump across it.
	static func disjoint_mark_runs(plans: Array) -> Array:
		var runs: Array = []
		var run: Array = []
		for plan in plans:
			var bounds: Rect2 = plan.bounds
			var overlap := false
			for prior in run:
				if bounds.intersects(prior.bounds,true):
					overlap = true
					break
			if overlap:
				runs.append(run)
				run = []
			run.append(plan)
		if not run.is_empty():
			runs.append(run)
		return runs

	func _authored_mark_plan(record: Array) -> Dictionary:
		var id: String = record[0]
		var station := id == "MERIDIAN"
		var p := ground_anchor(id)
		var kind: String = "MERIDIAN" if station else record[1]
		var status: String = "" if station else record[3]
		var sat: bool = not station and kind != "RELAY" and GROUND_ICONS.has(kind) and int(record[4]) > 0
		var bright := Colors.color(palette_id,"text_bright")
		var fill := Colors.color(palette_id,"panel")
		var ink := bright if station else (Colors.color(palette_id,"accent") if status == "REACHABLE" else (Colors.color(palette_id,"warning") if status == "NO REPLY" else Colors.color(palette_id,"muted")))
		if not station and bool(record[10]):
			ink = ink.lerp(fill,0.42)
		var labels: Array = []
		var id_rect := _backed_ground_label_rect(p,GROUND_LABEL_TOP,id,13)
		labels.append([id_rect,id,13])
		if not station and (status != "KNOWN" or bool(record[9])):
			labels.append([_backed_ground_label_rect(p,GROUND_LABEL_TOP+id_rect.size.y,status,11),status,11])
		var radius := 45.0 if sat else 33.0
		var bounds := Rect2(p-Vector2.ONE*radius,Vector2.ONE*radius*2.0)
		for label in labels:
			var rect: Rect2 = label[0]
			bounds = bounds.merge(rect.grow(4.0))
		return {"id":id,"kind":kind,"station":station,"p":p,"status":status,"sat":sat,
			"ink":ink,"selected":false if station else record[5],"hovered":record[1] if station else record[6],
			"tail":false if station else record[7],"candidate":false if station else record[8],
			"labels":labels,"bounds":bounds}

	func _draw_authored_mark_region(target: CanvasItem,key: Array) -> void:
		if snapshot.is_empty() or size.x <= 0.0 or size.y <= 0.0:
			return
		# Unknown future glyph families retain the original procedural painter.
		for i in range(1,key.size()):
			if key[i][0] != "MERIDIAN" and not GROUND_ICONS.has(key[i][1]):
				var ids := {}
				for entry in key.slice(1):
					ids[entry[0]] = true
				_draw_ground_items(target,ids)
				return
		var capture: Profiler = draw_profiler_source.call() if draw_profiler_source.is_valid() else null
		if capture != null:
			capture.begin_scope("ui.network_draw_ground")
		var plans: Array = []
		for i in range(1,key.size()):
			plans.append(_authored_mark_plan(key[i]))
		var bright := Colors.color(palette_id,"text_bright")
		var fill := Colors.color(palette_id,"panel")
		var font := get_theme_default_font()
		for run in disjoint_mark_runs(plans):
			# Shared atlas masks/foreground stay consecutive, then native
			# status geometry. Preserve each mark's internal painter order.
			for plan in run:
				var p: Vector2 = plan.p
				if plan.station:
					var rect := Rect2(p-Vector2.ONE*MERIDIAN_ICON_SIZE*0.5,Vector2.ONE*MERIDIAN_ICON_SIZE)
					_draw_ground_mask(target,"MERIDIAN",true,rect,fill,MERIDIAN_BACKING)
					_draw_ground_mask(target,"MERIDIAN",false,rect,bright,MERIDIAN_ICON)
				else:
					_draw_authored_ground_icon(plan.kind,p,plan.ink,fill,target,plan.sat)
			for plan in run:
				if plan.station:
					if plan.hovered:
						_brackets(plan.p,MERIDIAN_BRACKET_RADIUS,bright,target)
				else:
					_draw_ground_status(target,plan.p,plan.status,plan.ink,bright,plan.sat,true,plan.selected,plan.hovered,plan.tail,plan.candidate)
			# ID and status are separate ordered stages even within a mark.
			# Group only the compatible label backings and native strings.
			for label_index in range(2):
				for plan in run:
					if label_index < plan.labels.size():
						target.draw_rect(plan.labels[label_index][0],fill)
				for plan in run:
					if label_index < plan.labels.size():
						var label: Array = plan.labels[label_index]
						var rect: Rect2 = label[0]
						var font_size: int = label[2]
						target.draw_string(font,rect.position+Vector2(2,1.0+font.get_ascent(font_size)),label[1],HORIZONTAL_ALIGNMENT_LEFT,-1,font_size,plan.ink)
		if capture != null:
			capture.end_scope()

	func _sync_ground_lines_transform() -> void:
		if not is_instance_valid(_ground_lines_layer):
			return
		var factor := view_scale()
		var origin := Vector2(maxf(0.0, size.x - visible_extent().x * factor) * 0.5, 0.0)
		_ground_lines_layer.position = origin - Vector2(pan * factor, 0)
		_ground_lines_layer.scale = Vector2.ONE * factor
		if is_instance_valid(_coverage_layer):
			_coverage_layer.position = _ground_lines_layer.position
			_coverage_layer.scale = _ground_lines_layer.scale

	# Publication and selection changes may alter the retained membership or
	# palette/status. Pan and resize only translate/scale this draw list.
	# Explicit previews, verified routes, operations and inspected lines
	# stay in the original dynamic pass so their emphasis stays live.
	func _sync_ground_lines() -> void:
		if not is_instance_valid(_ground_lines_layer):
			return
		_sync_ground_lines_transform()
		var key: Array = [palette_id]
		var retained := {}
		var native: Array = []
		if snapshot.get("authored_layout", false):
			var selected_path: Dictionary = {}
			if selection_kind == "node":
				var node: Dictionary = snapshot.nodes.get(selection_id, {})
				if node.get("status", "") == "REACHABLE":
					selected_path = node.path
			for id in _visible_edges:
				var edge: Dictionary = snapshot.edges[id]
				var band: String = edge.get("band", "")
				if band not in ["HF","VHF"] or _active_edges.has(id) or _operation_marks.has(id) or id in preview_edges or id in eligible_edges or id in selected_path.get("edges",[]) or (selection_kind == "edge" and selection_id == id) or not edge.connection.operation.is_empty() or _inspection_candidate(id):
					continue
				var points := _ground_edge_points(edge,true)
				var role := "muted" if edge.configured and edge.predicted else "border"
				var record := [points[0],points[1],band,role]
				retained[id] = record
				key.append([id,record])
			for candidate in snapshot.get("native_candidates", {}).values():
				var native_id: String = candidate.band + "-01"
				var bound := false
				for link in snapshot.uplinks:
					if link.id == native_id and link.target == candidate.target and link.configured:
						bound = true
						break
				if bound or not snapshot.nodes.has(candidate.target):
					continue
				var a := ground_anchor("MERIDIAN")
				var b := ground_anchor(candidate.target)
				var offset := (b-a).normalized().orthogonal() * (3.0 if candidate.band == "HF" else -3.0)
				var record := [a+offset,b+offset,candidate.band,"border"]
				native.append(record)
				key.append(["native",record])
		_dynamic_edge_ids = []
		for id in _visible_edges:
			if not retained.has(id):
				_dynamic_edge_ids.append(id)
		_has_dynamic_uplinks = false
		for link in snapshot.get("uplinks", []):
			if link.configured and snapshot.nodes.has(link.target):
				_has_dynamic_uplinks = true
				break
		if key != _ground_lines_key:
			_ground_lines_key = key
			_retained_ground_ids = retained
			_retained_native_lines = native
			_sync_line_regions()

	func _draw_ground_lines() -> void:
		# Transform container only. Regional children own the authored list.
		pass

	func _draw() -> void:
		if diagnostic_omit_routes or snapshot.is_empty() or size.x <= 0.0 or size.y <= 0.0:
			return
		var capture: Profiler = draw_profiler_source.call() if draw_profiler_source.is_valid() else null
		if capture != null:
			capture.begin_scope("ui.network_draw_map")
		draw_set_transform(_origin, 0.0, Vector2.ONE * _scale_factor)
		var border := Colors.color(palette_id, "border")
		var muted := Colors.color(palette_id, "muted")
		var bright := Colors.color(palette_id, "text_bright")
		var accent := Colors.color(palette_id, "accent")
		var warning := Colors.color(palette_id, "warning")
		# Preserve noninteractive route geometry records without touching node hits.
		_hit_edges.clear()
		_hit_uplinks.clear()
		for label_id in _hit_labels.keys():
			if not label_id.begins_with("node/"):
				_hit_labels.erase(label_id)
		var active_edges := _active_edges
		var selected_path: Dictionary = {}
		var marks := _operation_marks
		var inspected_bridge: Dictionary = snapshot.bridges.get(selection_id, {}) if selection_kind == "bridge" else {}
		var bridge_edges: Array = []
		for hop in inspected_bridge.get("orbital_hops", []):
			bridge_edges.append(hop[0])
		if selection_kind == "node":
			var node: Dictionary = snapshot.nodes.get(selection_id, {})
			if node.get("status", "") == "REACHABLE":
				selected_path = node.path
		for id in _dynamic_edge_ids:
			var edge: Dictionary = snapshot.edges[id]
			var start := _point(edge.a)
			var finish := _point(edge.b)
			var band: String = edge.get("band", "")
			if band in ["HF", "VHF"]:
				var points := _ground_edge_points(edge,false)
				start = points[0]
				finish = points[1]
			var segment := _clip_segment(start, finish)
			if segment.is_empty():
				continue
			var a: Vector2 = segment[0]
			var b: Vector2 = segment[1]
			_hit_edges[id] = segment
			var is_selected: bool = (selection_kind == "edge" and selection_id == id) or id in selected_path.get("edges", []) or id in preview_edges or id in bridge_edges
			var eligible: bool = id in eligible_edges
			var inspection_candidate: bool = _inspection_candidate(id)
			var hovered := _hovering("edge", id)
			var operating: bool = not edge.connection.operation.is_empty() or marks.has(id)
			var ink := warning if operating else (bright if is_selected else (accent if active_edges.has(id) else (muted if edge.configured and edge.predicted else border)))
			if inspection_candidate and not is_selected and not operating and not active_edges.has(id) and not edge.configured:
				ink = muted
			if eligible and not is_selected and not operating:
				ink = bright if edge.predicted else muted
			if hovered and not operating:
				ink = bright
			# HF remains dashed and VHF solid for every route state. Do not
			# add parallel dashed overlays that resemble another band.
			if band == "HF":
				_dash(a,b,ink,2.4 if active_edges.has(id) or is_selected else 1.2,7.0)
			elif band == "VHF":
				draw_line(a,b,ink,2.4 if active_edges.has(id) or is_selected else 1.2,true)
			elif active_edges.has(id):
				draw_line(a, b, ink, 3.0 if is_selected or eligible or hovered else 1.8, true)
			else:
				_dash(a, b, ink, 2.2 if is_selected or eligible or hovered else (1.8 if inspection_candidate else 1.2), 5.0 if operating else (8.0 if edge.configured else 3.0))
		for link in snapshot.uplinks:
			if not link.configured or not snapshot.nodes.has(link.target):
				continue
			var a := _point("MERIDIAN")
			var b := _point(link.target)
			var offset := Vector2(0, 0) if link.id == "HF-01" or link.id == "SAT-LR" else Vector2(0, -7 if link.id == "SAT-01" else 7)
			if snapshot.get("authored_layout",false) and link.id in ["HF-01","VHF-01"]:
				offset = (b-a).normalized().orthogonal() * (3.0 if link.id == "HF-01" else -3.0)
			a += offset
			b += offset
			var segment := _clip_segment(a, b)
			if segment.is_empty():
				continue
			a = segment[0]
			b = segment[1]
			_hit_uplinks[link.id] = segment
			var is_selected: bool = (selection_kind == "uplink" and selection_id == link.id) or selected_path.get("uplink", "") == link.id or preview_uplink == link.id or bridge_uses_current_uplink(inspected_bridge, link.id)
			var hovered := _hovering("uplink", link.id)
			var ink := bright if is_selected or hovered else (accent if link.linked else muted)
			# Terrestrial band is invariant; linked state is conveyed by ink and weight.
			var width := 3.0 if is_selected or hovered else (1.8 if link.linked else 1.4)
			if link.id == "HF-01":
				_dash(a,b,ink,width,7.0)
			elif link.id == "VHF-01" or link.linked:
				draw_line(a,b,ink,width,true)
			else:
				_dash(a,b,ink,width)
		draw_set_transform(Vector2.ZERO)
		if capture != null:
			capture.end_scope()

	# Retain geometry in panorama coordinates. The original center-in-crop
	# rule is preserved, including at the edges; only crossings or changed
	# displayed states invalidate the drawing. A pan within the same set
	# of visible installations changes just the layer transform.
	# Route-state emphasis is independent of band and does not change hit
	# geometry or hide known nodes. Keep warning observations readable.
	func _construction_dim(id: String) -> bool:
		if preview_nodes.is_empty() or id in preview_nodes or id in eligible_nodes or _hovering("node",id):
			return false
		return snapshot.nodes.get(id,{}).get("status","") not in ["NO REPLY","STALE","NO ROUTE"]

	func _ground_signature() -> Array:
		var key: Array = [palette_id]
		if snapshot.is_empty():
			return key
		var authored: bool = snapshot.get("authored_layout", false)
		var crop := Rect2(Vector2.ZERO, visible_extent())
		if authored or crop.has_point(ground_point("MERIDIAN")):
			key.append(["MERIDIAN", _hovering("node", "MERIDIAN"), snapshot.get("authored_layout", false)])
		for id in snapshot.get("monitoring_posts", {}):
			var post: Dictionary = snapshot.monitoring_posts[id]
			var anchor: Vector2 = post.anchor
			if authored or crop.has_point(anchor - Vector2(pan,0)):
				key.append([id, anchor, post.parent, ground_anchor(post.parent)])
		for id in snapshot.nodes:
			var node: Dictionary = snapshot.nodes[id]
			if node.definition.kind == "ORBITAL" or not _shown.has(id) or (not authored and not crop.has_point(ground_point(id))):
				continue
			key.append([id, node.definition.kind, ground_anchor(id), node.status, node.definition.get("dishes",0),
				selection_kind == "node" and selection_id == id, _hovering("node", id),
				not preview_nodes.is_empty() and preview_nodes[-1] == id, id in eligible_nodes, selection_id == id, _construction_dim(id)])
		return key

	func _sync_ground_layer(transform_only: bool = false) -> void:
		if not is_instance_valid(_ground_layer):
			return
		var factor := view_scale()
		var origin := Vector2(maxf(0.0, size.x - visible_extent().x * factor) * 0.5, 0.0)
		_ground_layer.position = origin - Vector2(pan * factor, 0)
		_ground_layer.scale = Vector2.ONE * factor
		if transform_only:
			return
		var key := _ground_signature()
		if key != _ground_key:
			_ground_key = key
			_sync_mark_regions(key)
			_ground_layer.queue_redraw()

	func _draw_ground() -> void:
		if not snapshot.get("authored_layout", false):
			_draw_ground_items(_ground_layer,{})

	func _draw_ground_items(target: CanvasItem, ids: Dictionary) -> void:
		if snapshot.is_empty() or size.x <= 0.0 or size.y <= 0.0:
			return
		var capture: Profiler = draw_profiler_source.call() if draw_profiler_source.is_valid() else null
		if capture != null:
			capture.begin_scope("ui.network_draw_ground")
		var authored: bool = snapshot.get("authored_layout", false)
		var crop := Rect2(Vector2.ZERO, visible_extent())
		var muted := Colors.color(palette_id, "muted")
		var bright := Colors.color(palette_id, "text_bright")
		var accent := Colors.color(palette_id, "accent")
		var warning := Colors.color(palette_id, "warning")
		var fill := Colors.color(palette_id, "panel")
		if (authored and ids.has("MERIDIAN")) or (not authored and crop.has_point(ground_point("MERIDIAN"))):
			var anchor := ground_anchor("MERIDIAN")
			var station_rect := _station_rect()
			station_rect.position += Vector2(pan,0)
			if authored:
				_draw_ground_mask(target,"MERIDIAN",true,station_rect,fill,MERIDIAN_BACKING)
				_draw_ground_mask(target,"MERIDIAN",false,station_rect,bright,MERIDIAN_ICON)
				if _hovering("node", "MERIDIAN"):
					_brackets(anchor, MERIDIAN_BRACKET_RADIUS, bright, target)
				_backed_ground_label(anchor, GROUND_LABEL_TOP, "MERIDIAN", bright, fill, 13, target)
			else:
				target.draw_texture_rect(STATION, station_rect, false, bright)
				_label(anchor + Vector2(-33, 22), "MERIDIAN", bright, 15, target)
				if _hovering("node", "MERIDIAN"):
					_brackets(station_rect.get_center(), 34, bright, target)
		# Post glyphs are purely static known geography, never hit targets or
		# actual operating-status indicators.
		for id in snapshot.get("monitoring_posts", {}):
			if authored and not ids.has(id):
				continue
			var post: Dictionary = snapshot.monitoring_posts[id]
			var p: Vector2 = post.anchor
			if not authored and not crop.has_point(p-Vector2(pan,0)):
				continue
			var parent := ground_anchor(post.parent)
			target.draw_dashed_line(p,parent,muted,1.0,3.0,true)
			_ground_shape(PackedVector2Array([p+Vector2(0,-4),p+Vector2(4,0),p+Vector2(0,4),p+Vector2(-4,0)]),muted,fill,target)
		for id in snapshot.nodes:
			if authored and not ids.has(id):
				continue
			var node: Dictionary = snapshot.nodes[id]
			if node.definition.kind == "ORBITAL" or not _shown.has(id) or (not authored and not crop.has_point(ground_point(id))):
				continue
			var p := ground_anchor(id)
			var tail: bool = not preview_nodes.is_empty() and preview_nodes[-1] == id
			var candidate: bool = id in eligible_nodes
			var hovered := _hovering("node", id)
			var ink := accent if node.status == "REACHABLE" else (warning if node.status == "NO REPLY" else muted)
			if _construction_dim(id):
				ink = ink.lerp(fill,0.42)
			var sat := authored and _has_sat_icon(node.definition)
			if authored:
				_draw_authored_ground_icon(node.definition.kind, p, ink, fill, target, sat)
			else:
				_draw_ground_glyph(node.definition.kind, p, ink, fill, target)
			_draw_ground_status(target,p,node.status,ink,bright,sat,authored,selection_kind == "node" and selection_id == id,hovered,tail,candidate)
			if authored:
				var label_height := _backed_ground_label(p, GROUND_LABEL_TOP, id, ink, fill, 13, target)
				if node.status != "KNOWN" or selection_id == id:
					_backed_ground_label(p, GROUND_LABEL_TOP + label_height, node.status, ink, fill, 11, target)
			else:
				_label(p + Vector2(-25, 28), id, ink, 13, target)
				_label(p + Vector2(-29,42),node.status,ink,11, target)
		if capture != null:
			capture.end_scope()

	func _draw_ground_status(target: CanvasItem,p: Vector2,status: String,ink: Color,bright: Color,sat: bool,authored: bool,selected: bool,hovered: bool,tail: bool,candidate: bool) -> void:
		var status_radius := SAT_STATUS_RADIUS if sat else GROUND_STATUS_RADIUS
		if status == "REACHABLE":
			target.draw_arc(p, status_radius, 0, TAU, 40, ink, 1.2, true)
		elif status == "STALE":
			target.draw_arc(p, status_radius, 0.2, PI-0.2, 16, ink, 1.3, true)
			target.draw_arc(p, status_radius, PI+0.2, TAU-0.2, 16, ink, 1.3, true)
		elif status == "NO REPLY":
			var offset := Vector2(-2, -2) if authored else Vector2.ZERO
			target.draw_line(p+Vector2(-22,-18)+offset,p+Vector2(-13,-9)+offset,ink,2)
			target.draw_line(p+Vector2(-22,-9)+offset,p+Vector2(-13,-18)+offset,ink,2)
		if selected or hovered:
			_brackets(p, 25, bright, target)
		if tail:
			target.draw_arc(p, 29.0, 0, TAU, 40, bright, 1.5, true)
		elif candidate:
			_brackets(p, 29.0, bright, target)

	# Fixed orbital drawing is independent of horizontal pan. Node hit
	# rectangles are maintained independently in original directory order.
	func _draw_orbitals() -> void:
		if snapshot.is_empty() or size.x <= 0.0 or size.y <= 0.0:
			return
		var capture: Profiler = draw_profiler_source.call() if draw_profiler_source.is_valid() else null
		if capture != null:
			capture.begin_scope("ui.network_draw_orbitals")
		var factor := view_scale()
		var extent := visible_extent()
		var origin := Vector2(maxf(0.0, size.x - extent.x * factor) * 0.5, 0.0)
		_orbital_layer.draw_set_transform(origin, 0.0, Vector2.ONE * factor)
		var muted := Colors.color(palette_id, "muted")
		var bright := Colors.color(palette_id, "text_bright")
		var accent := Colors.color(palette_id, "accent")
		var warning := Colors.color(palette_id, "warning")
		var fill := Colors.color(palette_id, "panel")
		for id in snapshot.nodes:
			var node: Dictionary = snapshot.nodes[id]
			if node.definition.kind != "ORBITAL" or not _shown.has(id):
				continue
			var p := _point(id)
			if not Rect2(Vector2.ZERO, extent).has_point(p):
				continue
			var tail: bool = not preview_nodes.is_empty() and preview_nodes[-1] == id
			var candidate: bool = id in eligible_nodes
			var hovered := _hovering("node", id)
			var ink := accent if node.status == "REACHABLE" else (warning if node.status == "NO REPLY" else muted)
			var selected_here: bool = selection_kind == "node" and selection_id == id
			var subdued := _construction_dim(id)
			if subdued:
				ink = ink.lerp(fill,0.42)
			var contact := _local_contact(id)
			var heo: bool = node.definition.get("orbit_class", "") == "HEO"
			var mark := Rect2(p - Vector2(8, 8), Vector2(16, 16))
			if heo:
				# Same contact convention as the COMMS sky view.
				# Fill represents local predicted visibility, not RF
				# reception or a verified end-to-end route.
				var diamond := PackedVector2Array([p + Vector2(0, -8), p + Vector2(8, 0), p + Vector2(0, 8), p + Vector2(-8, 0)])
				var contact_ink := bright if contact == "VISIBLE" else muted
				if subdued:
					contact_ink = contact_ink.lerp(fill,0.42)
				_orbital_layer.draw_colored_polygon(diamond, contact_ink if contact == "VISIBLE" else fill)
				diamond.append(diamond[0])
				_orbital_layer.draw_polyline(diamond, contact_ink, 1.5, true)
				if node.status == "REACHABLE":
					_orbital_layer.draw_arc(p, 12.0, 0, TAU, 24, accent.lerp(fill,0.42) if subdued else accent, 1.2, true)
			else:
				if node.status == "REACHABLE":
					_orbital_layer.draw_rect(mark.grow(3), accent.lerp(fill,0.42) if subdued else accent, false, 1.5)
				_orbital_layer.draw_rect(mark, ink if contact == "VISIBLE" else fill)
				_orbital_layer.draw_rect(mark, ink, false, 1.2)
			var state_ink := muted.lerp(fill,0.42) if heo and subdued else (muted if heo else ink)
			if contact == "APPROACH":
				_orbital_layer.draw_polyline(PackedVector2Array([p + Vector2(-5, 1), p + Vector2(0, -4), p + Vector2(5, 1)]), state_ink, 1.4)
			elif contact == "DEPARTED":
				_orbital_layer.draw_line(p + Vector2(-5, 2), p + Vector2(5, 2), state_ink, 1.4)
			elif contact == "REMOTE":
				_orbital_layer.draw_line(p + Vector2(-4, 0), p + Vector2(4, 0), state_ink, 1.3)
			if selected_here or hovered:
				_brackets(p, 14.0, bright, _orbital_layer)
			if tail:
				_orbital_layer.draw_arc(p, 18.0, 0, TAU, 28, bright, 1.5, true)
			elif candidate:
				_brackets(p, 18.0, bright, _orbital_layer)
			if heo:
				_label(p + Vector2(-22, 21), "H%s / %s" % [id.right(2), "VISIBLE" if contact == "VISIBLE" else ("AOS" if contact == "APPROACH" else "LOS" if contact == "DEPARTED" else "N/A")], (bright if contact == "VISIBLE" else muted).lerp(fill,0.42 if subdued else 0.0), 12, _orbital_layer)
			else:
				_label(p + Vector2(-15, 21), id.right(3), ink, 12, _orbital_layer)
		_orbital_layer.draw_set_transform(Vector2.ZERO)
		if capture != null:
			capture.end_scope()

	func _draw_frame() -> void:
		if not snapshot.is_empty():
			_border_layer.draw_rect(Rect2(Vector2.ZERO, size), Colors.color(palette_id, "border"), false, 1)

	func cancel_drag() -> bool:
		if not _dragging:
			return false
		_dragging = false
		mouse_default_cursor_shape = Control.CURSOR_ARROW
		return true

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			if not _dragging:
				var candidates := hit_candidates((event.position - _origin) / maxf(_scale_factor, 0.001))
				_set_hover(candidates)
				return
			if not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
				cancel_drag()
				return
			# Incremental deltas avoid a dead zone after hitting a pan limit.
			# Screen motion is converted through the uniform artwork scale.
			_drag_moved = _drag_moved or event.position.distance_to(_drag_start) > 4.0
			var dx: float = event.position.x - _drag_last_x
			_drag_last_x = event.position.x
			set_pan(pan - dx / maxf(view_scale(), 0.001))
			accept_event()
			return
		if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT:
			return
		if not event.pressed:
			var clicked: bool = _dragging and not _drag_moved and event.position.distance_to(_drag_start) <= 4.0
			if cancel_drag():
				if clicked:
					if preview_nodes.is_empty():
						background_clicked.emit()
					else:
						var at: Vector2 = (event.position - _origin) / maxf(_scale_factor,0.001)
						var tracks := build_track_hits(at)
						if tracks.size() == 1:
							selected.emit("hop",tracks[0].id)
						elif tracks.size() > 1:
							ambiguous.emit(tracks)
				accept_event()
			return
		var p: Vector2 = (event.position - _origin) / maxf(_scale_factor,0.001)
		if not Rect2(Vector2.ZERO, visible_extent()).has_point(p):
			return
		var candidates := hit_candidates(p)
		if not candidates.is_empty():
			if candidates.size() == 1:
				if event.double_click and preview_nodes.is_empty() and candidates[0].kind == "node" and candidates[0].id != "MERIDIAN":
					open_requested.emit(candidates[0].id)
				else:
					selected.emit(candidates[0].kind, candidates[0].id)
			else:
				ambiguous.emit(candidates)
			accept_event()
			return
		_clear_hover()
		# Only empty background initiates a drag. Existing hit regions
		# retain their normal selection behavior; no command is emitted.
		_dragging = true
		_drag_moved = false
		_drag_start = event.position
		_drag_last_x = event.position.x
		mouse_default_cursor_shape = Control.CURSOR_DRAG
		accept_event()

	# One fresh interval's local byte grants. Never replay a historical
	# interval on page entry, and never animate predicted/queued traffic.
	func refresh_traffic(sample: Dictionary, native: Dictionary = {}) -> void:
		var interval: int = sample.get("interval_end", -1)
		if _traffic_interval == -2:
			_traffic_interval = interval
			return
		if interval <= _traffic_interval:
			return
		_traffic_interval = interval
		if not is_visible_in_tree():
			return
		_traffic_age = 0.0
		_traffic_routes = sample.get("routes", []).duplicate(true)
		if native.get("interval_end", -1) == interval:
			for link in snapshot.get("uplinks", []):
				if not link.linked or not snapshot.nodes.has(link.target):
					continue
				var row: Dictionary = native.get("uplinks", {}).get(link.id, {})
				for direction in ["tx", "rx"]:
					if row.get("native_" + direction, 0) > 0:
						_traffic_routes.append({"uplink": link.id, "nodes": [link.target], "edges": [], "direction": direction, "bytes": row["native_" + direction]})
		_sync_traffic_geometry(true)

	func _traffic_visibility() -> void:
		if not is_visible_in_tree():
			_traffic_routes.clear()
			_traffic_segments.clear()
			_traffic_geometry_key = []
			_traffic_interval = -2
			_animate_traffic()
			set_process(false)

	# Resolve only observed hops, with the original first-occurrence
	# deduplication order. No selection, hover or preview dependency.
	func _traffic_candidates() -> Array:
		var candidates: Array = []
		if _traffic_routes.is_empty() or snapshot.is_empty():
			return candidates
		var used := {}
		var linked := {}
		for link in snapshot.get("uplinks", []):
			if link.linked:
				linked[[link.id, link.target]] = true
		for route in _traffic_routes:
			if route.bytes <= 0 or route.nodes.is_empty():
				continue
			if not linked.has([route.uplink, route.nodes[0]]):
				continue
			for i in range(route.nodes.size()):
				var a_id: String = "MERIDIAN" if i == 0 else route.nodes[i - 1]
				var b_id: String = route.nodes[i]
				if not snapshot.nodes.has(b_id) or (i > 0 and not snapshot.nodes.has(a_id)):
					continue
				if i > 0 and (i - 1 >= route.edges.size() or not snapshot.edges.has(route.edges[i - 1])):
					continue
				var key := [route.uplink if i == 0 else route.edges[i - 1], a_id, b_id, route.direction]
				if used.has(key):
					continue
				used[key] = true
				var a := _point(a_id)
				var b := _point(b_id)
				if i == 0 and route.uplink in ["SAT-01", "SAT-02"]:
					var offset := Vector2(0, -7 if route.uplink == "SAT-01" else 7)
					a += offset
					b += offset
				if route.direction == "rx":
					var swap := a
					a = b
					b = swap
				candidates.append([a, b, clampi(ceili(float(route.bytes) / 32.0), 1, 4)])
		return candidates

	func _sync_traffic_geometry(restart_phase: bool = false) -> void:
		if not is_instance_valid(_traffic_layer):
			return
		var factor := view_scale()
		var extent := visible_extent()
		var origin := Vector2(maxf(0.0, size.x - extent.x * factor) * 0.5, 0.0)
		if _traffic_layer.position != origin:
			_traffic_layer.position = origin
		if _traffic_layer.scale != Vector2.ONE * factor:
			_traffic_layer.scale = Vector2.ONE * factor
		if _traffic_routes.is_empty() and _traffic_segments.is_empty() and _traffic_geometry_key.is_empty():
			set_process(false)
			return
		var candidates := _traffic_candidates()
		var key: Array = [extent, candidates] if not candidates.is_empty() else []
		if key != _traffic_geometry_key:
			_traffic_geometry_key = key
			_rebuild_traffic_segments(candidates)
			_animate_traffic()
		elif restart_phase:
			# Equal geometry in a new completed interval still restarts
			# the pulse phase. Do not retain the old glyph positions.
			_animate_traffic()
		# Expire fresh observations even when all hops are outside the crop.
		# This bounded lifetime prevents a later pan replaying old traffic.
		set_process(is_visible_in_tree() and not _traffic_routes.is_empty() and _traffic_age < TRAFFIC_SECONDS)

	func _rebuild_traffic_segments(candidates: Array) -> void:
		var capture: Profiler = draw_profiler_source.call() if draw_profiler_source.is_valid() else null
		if capture != null:
			capture.begin_scope("ui.network_prepare_traffic")
		var segments: Array = []
		for candidate in candidates:
			var a: Vector2 = candidate[0]
			var b: Vector2 = candidate[1]
			var clipped := _clip_segment(a, b)
			if clipped.is_empty() or a.distance_to(b) < 1.0:
				continue
			# Motion always uses full endpoints, not clipped endpoints.
			segments.append({"a": a, "b": b, "angle": (b - a).angle(), "count": candidate[2]})
			if segments.size() >= TRAFFIC_LIMIT:
				break
		_traffic_segments = segments
		if capture != null:
			capture.end_scope()

	func _process(delta: float) -> void:
		_traffic_age += delta
		if _traffic_age >= TRAFFIC_SECONDS:
			_traffic_routes.clear()
			_traffic_segments.clear()
			_traffic_geometry_key = []
			set_process(false)
			_animate_traffic()
		elif not _traffic_segments.is_empty():
			_animate_traffic()

	func _animate_traffic() -> void:
		if not is_instance_valid(_traffic_layer):
			return
		var index := 0
		var extent := Rect2(Vector2.ZERO, visible_extent())
		for segment in _traffic_segments:
			for i in range(segment.count):
				if index >= TRAFFIC_LIMIT:
					break
				var progress := fposmod(_traffic_age / TRAFFIC_SECONDS + float(i) / float(segment.count), 1.0)
				var p: Vector2 = segment.a.lerp(segment.b, progress)
				if not extent.has_point(p):
					continue
				if index >= _traffic_glyphs.size():
					var glyph := RouteTrafficGlyph.new()
					glyph.ink = Colors.color(palette_id, "text_bright")
					_traffic_layer.add_child(glyph)
					_traffic_glyphs.append(glyph)
				var glyph: Node2D = _traffic_glyphs[index]
				glyph.position = p
				glyph.rotation = segment.angle
				glyph.show()
				index += 1
		for i in range(index, _traffic_glyphs.size()):
			_traffic_glyphs[i].hide()

# Retained fixed geometry, same pooled transform-only technique as COMMS.
# Never redraw the terrain or topology every animation frame.
class RouteTrafficGlyph extends Node2D:
	var ink := Color.WHITE

	func _draw() -> void:
		draw_polyline(PackedVector2Array([Vector2(-6, -3.2), Vector2.ZERO, Vector2(-6, 3.2)]), ink, 2.0, true)

# Compact overview of the complete ground panorama. Orbital markers do
# not belong here: they stay fixed in the main view as the ground pans.
class PanoramaOverview extends Control:
	const Colors = preload("res://ui/palettes.gd")
	const Profiler = preload("res://simulation/debug/simulation_profiler.gd")
	var map: NetworkMap
	var palette_id := "amber"
	var dragging := false
	var _grab_offset := 0.0
	var _view_fill: Node2D
	var _marks: Node2D
	var _view_outline: Node2D
	var _view_size := Vector2.ZERO
	var diagnostic_omit_paint := false

	func _bounds() -> Rect2:
		var usable := Vector2(maxf(size.x - 8.0, 1.0), maxf(size.y - 8.0, 1.0))
		var scale_factor := minf(usable.x / NetworkMap.PANORAMA.x, usable.y / NetworkMap.PANORAMA.y)
		var extent := NetworkMap.PANORAMA * scale_factor
		return Rect2((size - extent) * 0.5, extent)

	func viewport_box() -> Rect2:
		var bounds := _bounds()
		var scale_factor := bounds.size.x / NetworkMap.PANORAMA.x
		var left := map.pan if is_instance_valid(map) else NetworkMap.DEFAULT_PAN
		var extent := map.visible_extent() if is_instance_valid(map) else NetworkMap.CANVAS
		return Rect2(bounds.position + Vector2(left * scale_factor, 0), extent * scale_factor)

	# Preserve original compositing: relief, translucent viewport fill,
	# stationary installations/frame, then the viewport outline.
	func _ready() -> void:
		_view_fill = Node2D.new()
		_view_fill.name = "ViewportFill"
		add_child(_view_fill)
		_view_fill.draw.connect(_draw_view_fill)
		_marks = Node2D.new()
		_marks.name = "InstallationMarks"
		add_child(_marks)
		_marks.draw.connect(_draw_marks)
		_view_outline = Node2D.new()
		_view_outline.name = "ViewportOutline"
		add_child(_view_outline)
		_view_outline.draw.connect(_draw_view_outline)
		resized.connect(_resize_layers)
		_resize_layers()

	func _resize_layers() -> void:
		queue_redraw()
		invalidate_ground()
		sync_viewport()

	func invalidate_ground() -> void:
		if is_instance_valid(_marks):
			_marks.queue_redraw()

	func sync_viewport() -> void:
		if not is_instance_valid(map) or not is_instance_valid(_view_fill):
			return
		var view := viewport_box()
		_view_fill.position = view.position
		_view_outline.position = view.position
		if _view_size != view.size:
			_view_size = view.size
			_view_fill.queue_redraw()
			_view_outline.queue_redraw()

	func _draw_view_fill() -> void:
		var highlight := Colors.color(palette_id, "accent")
		highlight.a = 0.13
		_view_fill.draw_rect(Rect2(Vector2.ZERO, _view_size), highlight)

	func _draw_view_outline() -> void:
		_view_outline.draw_rect(Rect2(Vector2.ZERO, _view_size), Colors.color(palette_id, "accent"), false, 1.5)

	func _draw() -> void:
		if diagnostic_omit_paint or not is_instance_valid(map):
			return
		var capture: Profiler = map.draw_profiler_source.call() if map.draw_profiler_source.is_valid() else null
		if capture != null:
			capture.begin_scope("ui.network_draw_minimap")
		var bounds := _bounds()
		var border := Colors.color(palette_id, "border")
		var muted := Colors.color(palette_id, "muted")
		var scale_factor := bounds.size.x / NetworkMap.PANORAMA.x
		draw_rect(bounds, Colors.color(palette_id, "background"))
		var relief := muted
		relief.a = 0.45
		draw_texture_rect(NetworkMap.TERRAIN, bounds, false, relief)
		for index in [1, 2, 3]:
			var x := bounds.position.x + NetworkMap.PANORAMA.x * float(index) / 4.0 * scale_factor
			draw_line(Vector2(x, bounds.position.y), Vector2(x, bounds.end.y), border, 1)
		if capture != null:
			capture.end_scope()

	func _draw_marks() -> void:
		if not is_instance_valid(map):
			return
		var capture: Profiler = map.draw_profiler_source.call() if map.draw_profiler_source.is_valid() else null
		if capture != null:
			capture.begin_scope("ui.network_draw_minimap_marks")
		var bounds := _bounds()
		var border := Colors.color(palette_id, "border")
		var bright := Colors.color(palette_id, "text_bright")
		var muted := Colors.color(palette_id, "muted")
		var scale_factor := bounds.size.x / NetworkMap.PANORAMA.x
		var meridian := bounds.position + map.ground_anchor("MERIDIAN") * scale_factor
		_marks.draw_colored_polygon(PackedVector2Array([meridian + Vector2(0,-4), meridian + Vector2(4,0),
			meridian + Vector2(0,4), meridian + Vector2(-4,0)]), bright)
		for id in map.snapshot.get("nodes", {}):
			if map.snapshot.nodes[id].definition.kind == "ORBITAL":
				continue
			var p := bounds.position + map.ground_anchor(id) * scale_factor
			_marks.draw_rect(Rect2(p - Vector2(2,2), Vector2(4,4)), muted)
		_marks.draw_rect(bounds, border, false, 1.0)
		if capture != null:
			capture.end_scope()

	func _pan_to(pointer_x: float) -> void:
		var bounds := _bounds()
		map.set_pan((pointer_x - bounds.position.x - _grab_offset) * NetworkMap.PANORAMA.x / bounds.size.x)

	func cancel_drag() -> bool:
		var was_dragging := dragging
		dragging = false
		return was_dragging

	func _gui_input(event: InputEvent) -> void:
		if not is_instance_valid(map):
			return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				if not _bounds().has_point(event.position):
					return
				var view := viewport_box()
				_grab_offset = event.position.x - view.position.x if view.has_point(event.position) else view.size.x * 0.5
				dragging = true
				_pan_to(event.position.x)
			else:
				dragging = false
			accept_event()
		elif event is InputEventMouseMotion and dragging:
			if not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
				dragging = false
				return
			_pan_to(event.position.x)
			accept_event()


var palette_id: String
var selection_kind := "node"
var selected_id := "MERIDIAN"
var _snapshot: Dictionary = {}
var _pan_ground_key: Array = []
var _predictions: Array[Dictionary] = []
var _earlier_predictions: Array[Dictionary] = []
var _initial_pan := NetworkMap.DEFAULT_PAN
var _pan_overview: PanoramaOverview
var _control_strip: PanelContainer
var _map: NetworkMap
var _title: Label
var _detail: Label
var _record: Label
var _result: Label
var _activity_header: VBoxContainer
var _activity_summary: Label
var _exchange_register: VBoxContainer
var _exchange_empty: Label
var _exchange_rows: Dictionary = {}
var _history_navigation: VBoxContainer
var _history_records: Array = []
var _history_empty: Label
var _operation_empty: Label
var _receipt_scope: Label
# Held, unsubmitted selection is presentation state only.
var _selection: Dictionary = {}
var _preview_label: Label
# Slot aliases serve the existing dispatcher/tests. Actual pointer controls
# have permanent command identities and never migrate with the softkeys.
var _command_buttons: Dictionary = {}
const FIXED_COMMANDS := ["OPEN","QUERY","UPLOAD","UNDO","CONNECT","BUILD"]
const CONTEXT_COMMANDS := ["TEST","MANAGE","DISCON","REMOVE","CANCEL OP","CANCEL"]
const UploadConfirmation = preload("res://ui/instrumentation/upload_confirmation.gd")
var upload_provider: Callable
var _upload_preview: Dictionary = {}
var _upload_dialog: UploadConfirmation
var _fixed_buttons: Dictionary = {}
var _pointer_slots: Dictionary = {}
var _context_controls: HBoxContainer
# Fixed-size hosts do not inherit their descendants' minimum sizes.
# The shared shell owns the outer bounds; layout only subdivides that area.
const WORKSPACE_INSET := 8.0
const SIDE_KEY_CLEARANCE := 5.0
const COLUMN_GAP := 14.0
const INSPECTOR_WIDTH := 184.0
const ANNUNCIATOR_HEIGHT := 20.0
# The screen recess extends four units beyond its content. Leave a
# further four units of solid fascia before the independent lamp lenses.
const SCREEN_LAMP_GAP := 8.0
var _topology: Control
var _workspace_frame: Control
var _map_header: PanelContainer
var _right_panel: Control
var _right_top: VBoxContainer
var _right_bottom: VBoxContainer
var _face_rect := Rect2()
var _workspace_fit_pending := false
# Developer capture only. Preserve the actual layout and controls.
var diagnostic_omit_fascia := false
var _host_shell: Shell
var _inspection_screen: Control
var _identity: PanelContainer
var _identity_kind: Label
var _identity_status: Label
var _fields_heading: Label
var _field_register: GridContainer
var _field_rows: Array = []
var _contact_heading: Label
var _contact_register: HBoxContainer
var _contact_countdown: Label
var _contact_state: Label
var _route_summary: Label
var _service_heading: Label
var _service_summary: Label
var _observation_toggle: Button
var _observation_summary: Label
var _observation_expanded := false
var _observation_available := false
var _path_toggle: Button
var _path_expanded := false
var _full_path := ""
var _inspection_context: Array = []
var _record_heading: Label
var _draft_diagram: Control
var _draft_rows: Array = []
var _inspector_scroll: ScrollContainer
var _receipt_scroll: ScrollContainer
var _route_receipt: Label
const UploadStatus = preload("res://ui/instrumentation/upload_ram_status.gd")
var _mode_label: Label
var _upload_ram_label: Label
var _upload_status: Array = ["EMPTY", "", "muted"]
var _annunciators: Control
var _annunciator_key: Array = []
var _lamp_traffic_interval := -2
var _lamp_tx := false
var _lamp_rx := false
var _choice: VBoxContainer
var _access_register: VBoxContainer
var _access_rows: Dictionary = {}
var _choices: Array = []
var _choice_binding: Dictionary = {}
var _controls: HBoxContainer
var _link_register: VBoxContainer
var _link_rows: Dictionary = {}
var preview_provider: Callable
var readiness_provider: Callable
var access_provider: Callable
var _access_options: Array = []
var _connection_register: VBoxContainer
var _connection_rows: Dictionary = {}
var _connection_owner := ""
var _activity_view: VBoxContainer
var _live_view: VBoxContainer
var _history_view: VBoxContainer
var _live_button: Button
var _history_button: Button
var _history_range: Label
var _history_newer: Button
var _history_older: Button
var _history_anchor: int = 0
const HISTORY_PAGE_SIZE := 6
var _inspection_view: VBoxContainer
var _activity_toggle: Button
var _inspect_toggle: Button
var _operation_register: VBoxContainer
var _operation_rows: Dictionary = {}
var _operation_cards: Dictionary = {}
var _connection_heading: Label
var _register_heading: Label
var _active_nodes_toggle: Button
var _active_nodes_expanded := true
var _active_nodes_count := 0
var _all_links_button: Button
var _nodes_button: Button
var _show_all_links := false

func _init(palette: String, kind: String, id: String, pan: float = NetworkMap.DEFAULT_PAN) -> void:
	palette_id = palette
	selection_kind = kind
	selected_id = id
	_initial_pan = clampf(pan, 0.0, NetworkMap.PANORAMA.x)

func _label(parent: Control, value: String, font_size: int, role: String) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Palettes.color(palette_id,role))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.custom_minimum_size.x = 0
	parent.add_child(label)
	return label

# The right-hand display uses a single family of shallow register headers.
func _section_heading(parent: Control, value: String) -> Label:
	var label := _label(parent,value,11,"text_bright")
	var style := _software_style("panel_alt","border")
	style.set_border_width_all(0)
	style.border_width_bottom = 1
	style.content_margin_left = 5
	style.content_margin_right = 5
	style.content_margin_top = 2
	style.content_margin_bottom = 2
	label.add_theme_stylebox_override("normal",style)
	return label

func _scroll_content(scroll: ScrollContainer) -> VBoxContainer:
	# A stable scrollbar lane and explicit text clearance in both recesses.
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	scroll.add_theme_constant_override("scrollbar_h_separation",3)
	var bar := scroll.get_v_scroll_bar()
	bar.custom_minimum_size.x = 8
	for state in ["scroll","scroll_focus","grabber","grabber_highlight","grabber_pressed"]:
		var track: bool = state in ["scroll","scroll_focus"]
		var fill := "background" if track else ("border_bright" if state == "grabber" else "accent")
		var style := _software_style(fill,"border" if track else "border_bright")
		style.content_margin_left = 2
		style.content_margin_right = 2
		style.content_margin_top = 3
		style.content_margin_bottom = 3
		bar.add_theme_stylebox_override(state,style)
	var inset := MarginContainer.new()
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inset.add_theme_constant_override("margin_left",5)
	inset.add_theme_constant_override("margin_right",5)
	inset.add_theme_constant_override("margin_top",2)
	inset.add_theme_constant_override("margin_bottom",3)
	scroll.add_child(inset)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inset.add_child(content)
	return content

func _configure_register_tab(button: Button, primary: bool = false) -> void:
	_configure_software_button(button)
	button.custom_minimum_size.y = 24 if primary else 20
	for state in ["normal","hover","pressed","hover_pressed","disabled"]:
		var active: bool = state in ["pressed","hover_pressed"]
		var fill := "active_bg" if active else ("panel_alt" if state == "hover" else "panel")
		var style := _software_style(fill,"accent" if active else "border")
		style.border_width_bottom = 2 if active else 1
		style.content_margin_left = 4
		style.content_margin_right = 4
		button.add_theme_stylebox_override(state,style)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

func _sync_active_nodes_toggle() -> void:
	_active_nodes_toggle.text = "%s ACTIVE NODES / %d" % ["[-]" if _active_nodes_expanded else "[+]",_active_nodes_count]
	_active_nodes_toggle.set_pressed_no_signal(_active_nodes_expanded)

func _toggle_active_nodes() -> void:
	if not _active_nodes_toggle.visible:
		return
	_active_nodes_expanded = not _active_nodes_expanded
	if not _active_nodes_expanded:
		for row in _link_rows.values():
			row.cancel_command_press()
	_refresh_link_register()

func _ready() -> void:
	# The NETWORK faceplate may use the ordinary workspace's outer reserve.
	# Its descendants remain native controls; the shell itself is unchanged.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_workspace_frame = Control.new()
	_workspace_frame.name = "BoundedNetworkWorkspace"
	_workspace_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Safety containment, not a way to hide a mis-sized command bank.
	_workspace_frame.clip_contents = true
	add_child(_workspace_frame)
	_topology = Control.new()
	_topology.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_workspace_frame.add_child(_topology)
	var topology := _topology
	# All electronic controls live inside the recessed map display.
	_map_header = PanelContainer.new()
	var header := _map_header
	header.add_theme_stylebox_override("panel",_software_style("panel_alt","border"))
	topology.add_child(header)
	var navigation := HBoxContainer.new()
	navigation.add_theme_constant_override("separation",3)
	header.add_child(navigation)
	var nameplate := PanelContainer.new()
	nameplate.custom_minimum_size.x = 90
	nameplate.add_theme_stylebox_override("panel",_software_style("accent","accent"))
	navigation.add_child(nameplate)
	var name_label := _label(nameplate,"NETWORK",14,"background")
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	# Use the existing expanding subtitle lane; no new control displaces
	# the fixed map navigation or grows the header on narrow targets.
	_upload_ram_label = _label(navigation,"UPLOAD RAM / EMPTY",11,"muted")
	_upload_ram_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_upload_ram_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_upload_ram_label.clip_text = true
	_upload_ram_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mode_label = _label(navigation,"INSPECT",11,"muted")
	_mode_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_mode_label.size_flags_horizontal = Control.SIZE_SHRINK_END
	var home := Button.new()
	home.text = "MERIDIAN"
	home.custom_minimum_size.x = 82
	home.pressed.connect(func(): _map.set_pan(NetworkMap.DEFAULT_PAN))
	_configure_software_button(home)
	navigation.add_child(home)
	var filter := Button.new()
	filter.text = "ALL SAT"
	filter.custom_minimum_size.x = 76
	filter.toggle_mode = true
	filter.toggled.connect(func(enabled: bool):
		_map.show_all_satellites = enabled
		_refresh_selection()
	)
	_configure_software_button(filter)
	navigation.add_child(filter)
	_nodes_button = Button.new()
	_nodes_button.text = "NODES"
	_nodes_button.custom_minimum_size.x = 62
	_nodes_button.pressed.connect(func():
		select_item("node", "MERIDIAN", false)
		_show_activity(false)
	)
	_configure_software_button(_nodes_button)
	navigation.add_child(_nodes_button)
	_map = NetworkMap.new()
	_map.palette_id = palette_id
	_map.restore_initial_pan(_initial_pan)
	_map.clip_contents = true
	# Header and command strip are pinned first; the map takes the exact
	# remaining rectangle, independent of container minimum-size propagation.
	_map.custom_minimum_size = Vector2.ZERO
	_map.selected.connect(_select_map_item)
	_map.open_requested.connect(_double_open)
	_map.ambiguous.connect(_open_choices)
	_map.background_clicked.connect(_deselect_map)
	topology.add_child(_map)
	# The software command row closes the recessed screen. The physical
	# annunciators are a separate retained fascia-mounted instrument.
	_control_strip = PanelContainer.new()
	var strip_style := _software_style("panel_alt","border")
	strip_style.content_margin_left = 1
	strip_style.content_margin_right = 1
	_control_strip.add_theme_stylebox_override("panel",strip_style)
	topology.add_child(_control_strip)
	_controls = HBoxContainer.new()
	_controls.custom_minimum_size.y = 28
	_controls.add_theme_constant_override("separation",0)
	_control_strip.add_child(_controls)
	_annunciators = Control.new()
	_annunciators.name = "NetworkAnnunciators"
	_annunciators.custom_minimum_size = Vector2(0,ANNUNCIATOR_HEIGHT)
	_annunciators.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_annunciators.draw.connect(_draw_network_annunciators)
	_annunciators.resized.connect(_annunciators.queue_redraw)
	_workspace_frame.add_child(_annunciators)
	for caption in FIXED_COMMANDS:
		_create_pointer_button(caption,_controls)
	_right_panel = Control.new()
	_right_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_workspace_frame.add_child(_right_panel)
	_right_top = VBoxContainer.new()
	var right := _right_top
	right.add_theme_constant_override("separation", 4)
	_right_panel.add_child(right)
	_section_heading(right, "REGION / PAN")
	_pan_overview = PanoramaOverview.new()
	_pan_overview.map = _map
	_pan_overview.palette_id = palette_id
	_pan_overview.custom_minimum_size.y = 40
	_pan_overview.mouse_filter = Control.MOUSE_FILTER_STOP
	_pan_overview.mouse_default_cursor_shape = Control.CURSOR_HSIZE
	right.add_child(_pan_overview)
	_map.pan_changed.connect(func(value: float):
		# Pan is presentation context, not a selection change. Only a
		# canceled geometric ambiguity changes the available commands.
		if not _choices.is_empty() and _choices[0].kind != "access":
			_clear_choices()
			_sync_command_buttons()
			selection_changed.emit()
		_pan_overview.sync_viewport()
		pan_changed.emit(value)
	)
	_map.resized.connect(_pan_overview.sync_viewport)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation",4)
	right.add_child(tabs)
	_inspect_toggle = Button.new()
	_inspect_toggle.text = "INSPECT"
	_inspect_toggle.toggle_mode = true
	_inspect_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_configure_register_tab(_inspect_toggle,true)
	_inspect_toggle.pressed.connect(func(): _show_activity(false))
	tabs.add_child(_inspect_toggle)
	_activity_toggle = Button.new()
	_activity_toggle.text = "ACTIVITY"
	_activity_toggle.toggle_mode = true
	_activity_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_configure_register_tab(_activity_toggle,true)
	_activity_toggle.pressed.connect(func(): _show_activity(true))
	tabs.add_child(_activity_toggle)
	# One recessed software display, with a pinned identity band and a
	# separately scrolling technical register. No new physical bezels.
	_inspection_screen = Control.new()
	_inspection_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_inspection_screen.clip_contents = true
	_right_panel.add_child(_inspection_screen)
	_identity = PanelContainer.new()
	_identity.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var identity_style := _software_style("active_bg","border")
	identity_style.content_margin_left = 5
	identity_style.content_margin_right = 5
	identity_style.content_margin_top = 1
	identity_style.content_margin_bottom = 1
	_identity.add_theme_stylebox_override("panel",identity_style)
	_inspection_screen.add_child(_identity)
	var identity_stack := VBoxContainer.new()
	identity_stack.add_theme_constant_override("separation",1)
	_identity.add_child(identity_stack)
	var identity_line := HBoxContainer.new()
	identity_line.add_theme_constant_override("separation",3)
	identity_stack.add_child(identity_line)
	_title = _label(identity_line,"",13,"text_bright")
	_title.size_flags_stretch_ratio = 1.2
	_identity_kind = _label(identity_line,"",9,"muted")
	_identity_kind.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_identity_kind.autowrap_mode = TextServer.AUTOWRAP_OFF
	_identity_kind.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_identity_status = _label(identity_stack,"",10,"accent")
	_identity_status.autowrap_mode = TextServer.AUTOWRAP_OFF
	_identity_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_inspector_scroll = ScrollContainer.new()
	var scroll := _inspector_scroll
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_inspection_screen.add_child(scroll)
	var inspection := VBoxContainer.new()
	inspection.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspection.add_theme_constant_override("separation", 4)
	var content := _scroll_content(scroll)
	content.add_child(inspection)
	_inspection_view = inspection
	# Overlapping target choices precede even a long draft or report.
	_choice = VBoxContainer.new()
	_choice.hide()
	inspection.add_child(_choice)
	_contact_heading = _section_heading(inspection,"ORBITAL CONTACT")
	_contact_heading.hide()
	_contact_register = HBoxContainer.new()
	_contact_register.add_theme_constant_override("separation",4)
	inspection.add_child(_contact_register)
	_contact_countdown = _label(_contact_register,"",16,"text_bright")
	_contact_state = _label(_contact_register,"",9,"muted")
	_contact_state.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_contact_register.hide()
	_fields_heading = _section_heading(inspection,"")
	_route_summary = _label(inspection,"",10,"text_bright")
	_route_summary.hide()
	_field_register = GridContainer.new()
	_field_register.columns = 2
	_field_register.add_theme_constant_override("h_separation",6)
	_field_register.add_theme_constant_override("v_separation",4)
	inspection.add_child(_field_register)
	# Bounded reusable two-column register cells. Text and visibility only;
	# no resource creation or new simulation queries on publication.
	for i in range(12):
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_theme_constant_override("separation",0)
		_field_register.add_child(cell)
		var key := _label(cell,"",9,"muted")
		var value := _label(cell,"",13,"text_bright")
		_field_rows.append([cell,key,value])
		cell.hide()
	_detail = _label(inspection, "", 10, "text")
	_path_toggle = Button.new()
	_path_toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_configure_register_tab(_path_toggle)
	_path_toggle.pressed.connect(_toggle_path)
	inspection.add_child(_path_toggle)
	_path_toggle.hide()
	_service_heading = _section_heading(inspection,"")
	_service_summary = _label(inspection,"",10,"text")
	_service_heading.hide()
	_service_summary.hide()
	_draft_diagram = Control.new()
	_draft_diagram.name = "DraftRouteDiagram"
	_draft_diagram.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_draft_diagram.clip_contents = true
	_draft_diagram.draw.connect(_draw_draft_diagram)
	_draft_diagram.resized.connect(_draft_diagram.queue_redraw)
	inspection.add_child(_draft_diagram)
	_draft_diagram.hide()
	_preview_label = _label(inspection, "", 11, "text_bright")
	_access_register = VBoxContainer.new()
	_access_register.add_theme_constant_override("separation", 2)
	inspection.add_child(_access_register)
	_register_heading = _section_heading(inspection,"// LOCAL ACCESS / RETAINED BRIDGES")
	_active_nodes_toggle = Button.new()
	_active_nodes_toggle.toggle_mode = true
	_active_nodes_toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_configure_register_tab(_active_nodes_toggle)
	_active_nodes_toggle.pressed.connect(_toggle_active_nodes)
	inspection.add_child(_active_nodes_toggle)
	_active_nodes_toggle.hide()
	_sync_active_nodes_toggle()
	_link_register = VBoxContainer.new()
	_link_register.add_theme_constant_override("separation", 2)
	inspection.add_child(_link_register)
	_all_links_button = Button.new()
	_all_links_button.text = "ALL LINKS"
	_all_links_button.toggle_mode = true
	_all_links_button.toggled.connect(func(enabled: bool):
		_show_all_links = enabled
		_refresh_connections()
	)
	_configure_software_button(_all_links_button)
	inspection.add_child(_all_links_button)
	_connection_heading = _section_heading(inspection,"// CONNECTIONS")
	_connection_register = VBoxContainer.new()
	_connection_register.add_theme_constant_override("separation", 2)
	inspection.add_child(_connection_register)
	_record_heading = _section_heading(inspection,"// OBSERVATION")
	_record_heading.hide()
	_observation_toggle = Button.new()
	_observation_toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_configure_register_tab(_observation_toggle)
	_observation_toggle.pressed.connect(_toggle_observation)
	inspection.add_child(_observation_toggle)
	_observation_toggle.hide()
	_observation_summary = _label(inspection,"",10,"muted")
	_observation_summary.hide()
	_record = _label(inspection,"",10,"muted")
	_activity_view = VBoxContainer.new()
	_activity_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(_activity_view)
	_activity_header = VBoxContainer.new()
	_activity_header.add_theme_constant_override("separation",3)
	_inspection_screen.add_child(_activity_header)
	var activity_tabs := HBoxContainer.new()
	activity_tabs.add_theme_constant_override("separation",2)
	_activity_header.add_child(activity_tabs)
	_live_button = Button.new()
	_live_button.text = "LIVE"
	_live_button.toggle_mode = true
	_live_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_configure_register_tab(_live_button)
	_live_button.pressed.connect(func(): _show_history(false))
	activity_tabs.add_child(_live_button)
	_history_button = Button.new()
	_history_button.text = "HISTORY"
	_history_button.toggle_mode = true
	_history_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_configure_register_tab(_history_button)
	_history_button.pressed.connect(func(): _show_history(true))
	activity_tabs.add_child(_history_button)
	_activity_summary = _label(_activity_header,"NO CURRENT OPERATIONS",10,"muted")
	_activity_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_live_view = VBoxContainer.new()
	_live_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_activity_view.add_child(_live_view)
	_section_heading(_live_view,"// CONTROL CHAINS")
	_operation_register = VBoxContainer.new()
	_operation_register.add_theme_constant_override("separation", 3)
	_live_view.add_child(_operation_register)
	_operation_empty = _label(_live_view,"NO RETAINED CHAINS",10,"muted")
	_section_heading(_live_view,"// EXCHANGES / NOTICES")
	_exchange_register = VBoxContainer.new()
	_exchange_register.add_theme_constant_override("separation",3)
	_live_view.add_child(_exchange_register)
	_exchange_empty = _label(_live_view,"NO CURRENT EXCHANGES",10,"muted")
	_history_view = VBoxContainer.new()
	_history_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_activity_view.add_child(_history_view)
	_history_navigation = VBoxContainer.new()
	_history_navigation.add_theme_constant_override("separation",2)
	_activity_header.add_child(_history_navigation)
	_history_range = _label(_history_navigation, "NO RETAINED EVENTS", 10, "muted")
	var paging := HBoxContainer.new()
	paging.add_theme_constant_override("separation",2)
	_history_navigation.add_child(paging)
	_history_newer = Button.new()
	_history_newer.text = "NEWER"
	_history_newer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_configure_software_button(_history_newer)
	_history_newer.pressed.connect(func(): _page_history(-1))
	paging.add_child(_history_newer)
	_history_older = Button.new()
	_history_older.text = "OLDER"
	_history_older.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_configure_software_button(_history_older)
	_history_older.pressed.connect(func(): _page_history(1))
	paging.add_child(_history_older)
	# Journal is a bounded six-entry projection, not a second event log.
	_history_view.add_theme_constant_override("separation",3)
	for i in range(HISTORY_PAGE_SIZE):
		var card := _new_activity_card(_history_view)
		card.panel.hide()
		_history_records.append(card)
	_history_empty = _label(_history_view,"NO RETAINED EVENTS",11,"muted")
	# Management and cancel retain their exact commands without displacing
	# the six permanent software actions.
	_right_bottom = VBoxContainer.new()
	_right_bottom.add_theme_constant_override("separation",4)
	_right_panel.add_child(_right_bottom)
	_context_controls = HBoxContainer.new()
	_context_controls.add_theme_constant_override("separation",2)
	_right_bottom.add_child(_context_controls)
	for caption in CONTEXT_COMMANDS:
		_create_pointer_button(caption,_context_controls)
	_context_controls.hide()
	_section_heading(_right_bottom,"ROUTE / RECEIPT")
	_receipt_scroll = ScrollContainer.new()
	_receipt_scroll.custom_minimum_size.y = 62
	_receipt_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_right_bottom.add_child(_receipt_scroll)
	var receipt_content := _scroll_content(_receipt_scroll)
	_route_receipt = _label(receipt_content,"NO SELECTED CHAIN",11,"text")
	_receipt_scope = _label(receipt_content,"",10,"muted")
	_receipt_scope.hide()
	_result = _label(receipt_content,"",11,"muted")
	_result.hide()
	_upload_dialog = UploadConfirmation.new(palette_id)
	_workspace_frame.add_child(_upload_dialog)
	_upload_dialog.confirmed.connect(func(): command_requested.emit(11))
	_upload_dialog.canceled.connect(func(): cancel_upload_preview())
	# Static faceplate redraws on actual geometry changes, not observations,
	# pan, traffic or pointer hover. Child controls own their own draw lists.
	for surface in [_topology,_pan_overview,_inspection_screen,_receipt_scroll]:
		surface.item_rect_changed.connect(queue_redraw)
	# Text metrics, visibility of management commands, and initial
	# container settlement can change the true minimum after first entry.
	# Refit on those changes, without any per-frame layout polling.
	for section in [_map_header,_control_strip,_right_top,_right_bottom,_identity,_activity_header]:
		section.minimum_size_changed.connect(_schedule_workspace_fit)
	item_rect_changed.connect(_schedule_workspace_fit)
	var parent := get_parent()
	if parent != null and parent.get_parent() is Shell:
		var candidate: Shell = parent.get_parent()
		if candidate.content == parent:
			_host_shell = candidate
			_host_shell.resized.connect(_schedule_workspace_fit)
			_host_shell.fascia.item_rect_changed.connect(_schedule_workspace_fit)
			_host_shell.alert_strip.item_rect_changed.connect(_schedule_workspace_fit)
			_host_shell.content.item_rect_changed.connect(_schedule_workspace_fit)
			_host_shell.buttons[7].item_rect_changed.connect(_schedule_workspace_fit)
	_fit_workspace()
	_show_history(false)
	_show_activity(false)
	_title.autowrap_mode = TextServer.AUTOWRAP_OFF
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	for label in [_detail, _record, _preview_label]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.custom_minimum_size.x = 0

func _show_activity(enabled: bool) -> void:
	var changed: bool = _activity_view.visible != enabled
	if changed:
		# A held row must not survive hiding its presentation, even if its
		# binding happens to be identical when the tab is reopened.
		var registers: Array = [_link_rows,_access_rows,_connection_rows,_operation_rows]
		for register in registers:
			for row in register.values():
				row.cancel_command_press()
		for child in _choice.get_children():
			if child is CommandButton:
				child.cancel_command_press()
	if _identity.visible == enabled or _activity_header.visible != enabled:
		_identity.visible = not enabled
		_activity_header.visible = enabled
		_schedule_workspace_fit()
		_inspector_scroll.scroll_vertical = 0
	_inspection_view.visible = not enabled
	_activity_view.visible = enabled
	_inspect_toggle.set_pressed_no_signal(not enabled)
	_activity_toggle.set_pressed_no_signal(enabled)
	if not _snapshot.is_empty():
		if enabled:
			_refresh_activity()
		elif changed:
			_refresh_inspection_presentation(command_slots())

func _show_history(enabled: bool) -> void:
	_live_view.visible = not enabled
	_history_view.visible = enabled
	_history_navigation.visible = enabled
	_activity_summary.visible = not enabled
	_live_button.set_pressed_no_signal(not enabled)
	_history_button.set_pressed_no_signal(enabled)
	_inspector_scroll.scroll_vertical = 0
	_schedule_workspace_fit()
	if enabled:
		_refresh_history()
	elif not _snapshot.is_empty():
		_refresh_activity()

func _history_index(events: Array) -> int:
	if events.is_empty():
		return -1
	if _history_anchor == 0:
		return events.size() - 1
	for i in range(events.size() - 1, -1, -1):
		if int(events[i].id) <= _history_anchor:
			return maxi(i, mini(HISTORY_PAGE_SIZE - 1, events.size() - 1))
	return mini(HISTORY_PAGE_SIZE - 1, events.size() - 1)

func _page_history(direction: int) -> void:
	var events: Array = _snapshot.get("events", [])
	var current: int = _history_index(events)
	if current < 0:
		return
	var next: int = clampi(current - direction * HISTORY_PAGE_SIZE, mini(HISTORY_PAGE_SIZE - 1, events.size() - 1), events.size() - 1)
	_history_anchor = 0 if next == events.size() - 1 else int(events[next].id)
	_refresh_history()
	_inspector_scroll.scroll_vertical = 0

func _refresh_history() -> void:
	var events: Array = _snapshot.get("events", [])
	var index: int = _history_index(events)
	_history_newer.disabled = index < 0 or index == events.size() - 1
	_history_older.disabled = index < HISTORY_PAGE_SIZE
	_history_empty.visible = index < 0
	var last: int = maxi(0,index-HISTORY_PAGE_SIZE+1)
	_history_range.text = "NO RETAINED EVENTS" if index < 0 else "EVENTS %d-%d / %d" % [events.size()-index,events.size()-last,events.size()]
	for slot in range(_history_records.size()):
		var card: Dictionary = _history_records[slot]
		var at: int = index-slot
		card.panel.visible = at >= last and index >= 0
		if not card.panel.visible:
			continue
		var event: Dictionary = events[at]
		var identity: String = event.target if event.uplink.is_empty() else "%s > %s" % [event.uplink,event.target]
		if not event.edge.is_empty():
			identity += "\n" + event.edge
		var reference: String = " #%d" % event.reference if event.reference > 0 else ""
		_update_activity_card(card,"%s / %s%s" % [_stamp(event.time),event.kind,reference],identity,_action_caption(event.action)+" / "+event.outcome,_outcome_role(event.outcome))
		card["event_id"] = event.id

func cancel_drag() -> bool:
	if cancel_upload_preview():
		return true
	var main_drag := _map.cancel_drag()
	var overview_drag := _pan_overview.cancel_drag()
	return main_drag or overview_drag

func publish_upload_ram(ram: Dictionary) -> void:
	var next := UploadStatus.fields(ram)
	if _upload_status == next:
		return
	_upload_status = next
	if is_instance_valid(_upload_ram_label):
		_upload_ram_label.text = "UPLOAD RAM / " + UploadStatus.caption(next)
		_upload_ram_label.add_theme_color_override("font_color",Palettes.color(palette_id,next[2]))

func refresh(snapshot: Dictionary, predictions: Array[Dictionary], earlier: Array[Dictionary] = []) -> void:
	_snapshot = snapshot
	_predictions = predictions
	_earlier_predictions = earlier
	if not _selection.is_empty():
		var binding: Dictionary = _selection.binding
		if _snapshot.bindings.get(binding.uplink, {}) != binding or not _snapshot.nodes.has(_selection.path.nodes[-1]):
			_selection.clear()
			_clear_choices()
			show_result({"accepted": false, "message": "BUILD CANCELED / LOCAL BINDING OR TARGET CHANGED"})
		else:
			for edge in _selection.path.edges:
				if not _snapshot.edges.has(edge):
					_selection.clear()
					_clear_choices()
					show_result({"accepted": false, "message": "BUILD CANCELED / SELECTED CONNECTION NO LONGER KNOWN"})
					break
	if not _choices.is_empty():
		if _choice_binding != _selection:
			_clear_choices()
		else:
			for candidate in _choices:
				if candidate.kind == "access":
					if not _access_valid(candidate.access, candidate.get("edge", "")):
						_clear_choices()
						break
					continue
				if not _contains_id("edge" if candidate.kind == "hop" else candidate.kind,candidate.id) or (candidate.kind == "hop" and _extension_for(candidate.id).is_empty() and not _replacement_for(candidate.id)):
					_clear_choices()
					break
	if not _contains_id(selection_kind,selected_id):
		selection_kind = "node"
		selected_id = "MERIDIAN"
	_refresh_selection()

func refresh_traffic(sample: Dictionary, native: Dictionary = {}) -> void:
	_map.refresh_traffic(sample, native)
	var interval: int = sample.get("interval_end",-1)
	# Match the map's first-publication rule. No historical traffic replay.
	if _lamp_traffic_interval == -2:
		_lamp_traffic_interval = interval
	elif interval > _lamp_traffic_interval:
		_lamp_traffic_interval = interval
		_lamp_tx = false
		_lamp_rx = false
		for row in sample.get("routes",[]):
			if int(row.get("bytes",0)) > 0:
				_lamp_tx = _lamp_tx or row.direction == "tx"
				_lamp_rx = _lamp_rx or row.direction == "rx"
		_refresh_network_annunciators()

func _refresh_network_annunciators() -> void:
	var links := {}
	for link in _snapshot.get("uplinks",[]):
		links[link.id] = link.linked
	var key: Array = []
	if links.has("SAT-LR"):
		key.append(["SAT-LR",links["SAT-LR"],2,false])
	else:
		key.append(["SAT-01",links.get("SAT-01",false),1,false])
		key.append(["SAT-02",links.get("SAT-02",false),1,false])
	key.append(["HF-01",links.get("HF-01",false),1,false])
	key.append(["VHF-01",links.get("VHF-01",false),1,not links.has("VHF-01")])
	var establishing: bool = not _snapshot.get("control_pending",[]).is_empty()
	for chain in _snapshot.get("chains",[]):
		establishing = establishing or chain.status == "ACTIVE"
	var download := false
	for exchange in _snapshot.get("pending",[]):
		download = download or exchange.kind == "DOWNLOAD"
	key.append(["BUILD",establishing,1,false])
	key.append(["TX",_lamp_tx,1,false])
	key.append(["RX",_lamp_rx,1,false])
	key.append(["DL",download,1,false])
	if key != _annunciator_key:
		_annunciator_key = key
		_annunciators.queue_redraw()

func _annunciator_plans() -> Array:
	var plans: Array = []
	var pitch := _annunciators.size.x / 8.0
	var left := 0.0
	for entry in _annunciator_key:
		var width: float = pitch*int(entry[2])
		var rect := Rect2(left,0,maxf(0.0,width-2.0),_annunciators.size.y)
		var plan := InstrumentDraw.compact_annunciator_plan(rect,entry[0],palette_id,"accent" if entry[1] else "",10,false,entry[3])
		# Normal operating status, not a caution/fault: keep the lens
		# lighting, omit the condition matrix's exclamation glyph.
		plan.inks.on = false
		plans.append(plan)
		left += width
	return plans

func _draw_network_annunciators() -> void:
	if _annunciators.size.x <= 16.0 or _annunciators.size.y < 12.0:
		return
	InstrumentDraw.draw_compact_annunciator_bank(_annunciators,_annunciator_plans(),true)

func _contains_id(kind: String,id: String) -> bool:
	match kind:
		"node":
			return id == "MERIDIAN" or _snapshot.get("nodes",{}).has(id)
		"edge":
			return _snapshot.get("edges",{}).has(id)
		"bridge":
			return _snapshot.get("bridges",{}).has(id)
	for link in _snapshot.get("uplinks",[]):
		if link.configured and link.id == id:
			return true
	return false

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

func select_item(kind: String, id: String, focus: bool = true) -> void:
	if is_instance_valid(_upload_dialog) and _upload_dialog.visible:
		return
	if not _contains_id(kind,id):
		return
	# A held draft owns its inspection target. Map/row extensions update
	# the path first; unrelated navigation must not silently move the tail.
	if not _selection.is_empty():
		var expected_kind := "edge" if _selection.has("managed_edge") else "node"
		var expected_id: String = _selection.get("managed_edge",_selection.path.nodes[-1])
		if kind != expected_kind or id != expected_id:
			return
	_clear_choices()
	if kind == "node" and id != _connection_owner:
		_show_all_links = false
		_all_links_button.set_pressed_no_signal(false)
	selection_kind = kind
	selected_id = id
	if kind == "node":
		_connection_owner = id
	elif kind == "edge":
		var edge: Dictionary = _snapshot.edges[id]
		if _connection_owner not in [edge.a, edge.b]:
			_connection_owner = edge.a
	if focus and kind == "node":
		_map.focus_node(id)
	_refresh_selection()
	selection_changed.emit()

# Inspection is the default. BUILD from the selected node uses a pinned
# confirmed access prefix; clicking a destination appends one explicit hop.
func _deselect_map() -> void:
	if not _selection.is_empty():
		return
	select_item("node", "MERIDIAN", false)
	_show_activity(false)

func _select_map_item(kind: String, id: String) -> void:
	if kind == "hop":
		_activate_connection_row(id)
		return
	if kind != "node" or not _contains_id(kind,id):
		return
	if _selection.is_empty():
		select_item(kind, id, false)
		_show_activity(false)
		return
	# An ineligible map click cannot displace the actual construction tail.
	var extensions := _extensions_to(id)
	if not extensions.is_empty():
		# Prefer nominal edge capacity (VHF over HF), even if the prefix
		# already limits throughput. Stable tie-break, no automatic rerouting.
		extensions.sort_custom(func(a: String,b: String) -> bool:
			var ar: int = _snapshot.edges[a].rate
			var br: int = _snapshot.edges[b].rate
			if ar != br:
				return ar > br
			return a < b)
		_append_hop(extensions[0])
		select_item("node", _selection.path.nodes[-1], false)
		_show_activity(false)

func _double_open(id: String) -> void:
	if not _selection.is_empty() or id == "MERIDIAN" or not _snapshot.get("nodes", {}).has(id):
		return
	select_item("node", id, false)
	_show_activity(false)
	open_requested.emit(id)

func _access_to(id: String) -> Array:
	if not access_provider.is_valid() or not _snapshot.nodes.has(id) or not _snapshot.nodes[id].definition.forward:
		return []
	return access_provider.call(id)

func _access_valid(access: Dictionary, edge_id: String = "") -> bool:
	var nodes: Array = access.path.nodes
	if nodes.is_empty():
		return false
	if not access in _access_to(nodes[-1]):
		return false
	if edge_id.is_empty():
		return true
	var edge: Dictionary = _snapshot.edges.get(edge_id, {})
	if edge.is_empty() or not edge.predicted or nodes[-1] not in [edge.a, edge.b]:
		return false
	var other: String = edge.b if edge.a == nodes[-1] else edge.a
	return other not in nodes

func _start_access(access: Dictionary, edge_id: String = "") -> void:
	if not _selection.is_empty() or not _access_valid(access, edge_id):
		show_result({"accepted": false, "message": "BUILD / ACCESS PATH CHANGED"})
		return
	_selection = access.duplicate(true)
	selection_kind = "node"
	selected_id = _selection.path.nodes[-1]
	_connection_owner = selected_id
	if not edge_id.is_empty():
		_append_hop(edge_id)
		_selection["managed_edge"] = edge_id
		selection_kind = "edge"
		selected_id = edge_id
	_show_activity(false)

func _access_rate(access: Dictionary) -> int:
	var rate := 0
	for link in _snapshot.uplinks:
		if link.id == access.binding.uplink:
			rate = int(link.rate)
			break
	for id in access.path.edges:
		rate = mini(rate,int(_snapshot.edges[id].rate))
	return rate

func _rank_access(options: Array) -> Array:
	var ranked := options.duplicate()
	ranked.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:
		var ar := _access_rate(a)
		var br := _access_rate(b)
		if ar != br:
			return ar > br
		if a.prefix_count != b.prefix_count:
			return a.prefix_count < b.prefix_count
		return str([a.binding.uplink,a.path.edges]) < str([b.binding.uplink,b.path.edges]))
	return ranked

func _choose_access(options: Array, edge_id: String = "") -> void:
	if options.is_empty():
		show_result({"accepted": false, "message": "BUILD / NO CONFIRMED CONTROL ACCESS"})
	else:
		_start_access(_rank_access(options)[0],edge_id)

# Alternative confirmed prefixes remain explicit commands before any
# onward hop is appended. MANAGE keeps its exact edge and offers other access.
func _refresh_access_register() -> void:
	var entries := {}
	if not _selection.is_empty():
		var managed: bool = _selection.has("managed_edge")
		var at_prefix: bool = _selection.path.edges.size() == int(_selection.get("prefix_count",0))
		if managed or at_prefix:
			var options := _rank_access(_management_access() if managed else _access_to(_selection.path.nodes[-1]))
			if options.size() > 1:
				for access in options:
					var key := str([access.binding.uplink,access.path.edges])
					entries[key] = access
	for key in _access_rows.keys():
		if not entries.has(key):
			var old: Button = _access_rows[key]
			_access_register.remove_child(old)
			old.queue_free()
			_access_rows.erase(key)
	for key in entries:
		var access: Dictionary = entries[key]
		if not _access_rows.has(key):
			var button := CommandButton.new()
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			button.clip_text = true
			_configure_software_button(button)
			var captured: String = key
			button.command_pressed.connect(func(): _switch_access(captured))
			_access_register.add_child(button)
			_access_rows[key] = button
		var row = _access_rows[key]
		var current: bool = access.binding == _selection.binding and access.path.nodes == _selection.path.nodes.slice(0,access.path.nodes.size()) and access.path.edges == _selection.path.edges.slice(0,access.path.edges.size())
		row.text = "%s%s / %d B/s / %s" % ["ACCESS " if current else "USE ",access.binding.uplink,_access_rate(access)," > ".join(PackedStringArray(access.path.nodes))]
		row.disabled = current
		row.set_meta("access",access.duplicate(true))
		row.set_command_binding([] if current else [access,_selection])
	_access_register.visible = not entries.is_empty()

func _switch_access(key: String) -> void:
	if not _access_rows.has(key) or _selection.is_empty():
		return
	var managed: String = _selection.get("managed_edge","")
	if managed.is_empty() and _selection.path.edges.size() != int(_selection.get("prefix_count",0)):
		return
	var access: Dictionary = _access_rows[key].get_meta("access")
	if (managed.is_empty() and access.path.nodes[-1] != _selection.path.nodes[-1]) or not _access_valid(access,managed):
		return
	_selection.clear()
	_start_access(access,managed)
	_refresh_selection()
	selection_changed.emit()

func _management_access() -> Array:
	var result: Array = []
	var edge: Dictionary = _snapshot.edges.get(selected_id, {})
	if edge.is_empty() or not edge.predicted:
		return result
	for endpoint in [edge.a, edge.b]:
		for access in _access_to(endpoint):
			var other: String = edge.b if endpoint == edge.a else edge.a
			if other not in access.path.nodes:
				result.append(access)
	return result

func _extensions_to(id: String) -> Array:
	var result: Array = []
	if _selection.is_empty():
		return result
	for edge in _snapshot.edges:
		if _extension_for(edge) == id:
			result.append(edge)
	return result

func _open_choices(candidates: Array) -> void:
	_clear_choices()
	_choices = candidates.duplicate(true)
	_choice_binding = _selection.duplicate(true)
	_show_activity(false)
	_section_heading(_choice,"// SELECT TARGET")
	for i in range(_choices.size()):
		var item: Dictionary = _choices[i]
		var caption: String = "%s / %s" % [item.kind.to_upper(), item.id]
		if item.kind == "access":
			caption = "%s / %s" % [item.access.binding.uplink, " > ".join(PackedStringArray(item.access.path.nodes))]
		elif item.kind == "edge" or item.kind == "hop":
			var edge: Dictionary = _snapshot.edges.get(item.id, {})
			caption = "%s\n%s > %s" % [edge.get("band",item.id),edge.get("a","?"),edge.get("b","?")]
		var button := CommandButton.new()
		button.text = caption
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.clip_text = true
		_configure_software_button(button)
		var index := i+1
		button.command_pressed.connect(func(): _choose_target(index))
		button.set_command_binding([item,_choice_binding])
		_choice.add_child(button)
	_choice.show()
	# Explicit operator action only; do not steal scroll on publications.
	_inspector_scroll.scroll_vertical = 0
	_sync_command_buttons()
	selection_changed.emit()

func _clear_choices() -> void:
	_choices.clear()
	_choice_binding.clear()
	if is_instance_valid(_choice):
		for child in _choice.get_children():
			_choice.remove_child(child)
			child.queue_free()
		_choice.hide()

func _choose_target(index: int) -> void:
	if index <= 0 or index > _choices.size() or _choice_binding != _selection:
		return
	var candidate: Dictionary = _choices[index - 1].duplicate(true)
	_clear_choices()
	if candidate.kind == "access":
		_start_access(candidate.access, candidate.get("edge", ""))
		_refresh_selection()
		selection_changed.emit()
		return
	if not _contains_id("edge" if candidate.kind == "hop" else candidate.kind,candidate.id):
		_refresh_selection()
		selection_changed.emit()
		return
	# Even a stale or non-actionable choice must restore the ordinary
	# command bank after the chooser was dismissed.
	if candidate.kind == "hop" and (not _extension_for(candidate.id).is_empty() or _replacement_for(candidate.id)):
		_activate_connection_row(candidate.id)
	elif candidate.kind == "node" and (_selection.is_empty() or not _extensions_to(candidate.id).is_empty()):
		_select_map_item(candidate.kind, candidate.id)
	else:
		_refresh_selection()
		selection_changed.emit()

func has_preview() -> bool:
	return not _selection.is_empty() or (is_instance_valid(_upload_dialog) and _upload_dialog.visible)

func open_upload_preview(expected: Dictionary) -> void:
	if expected.is_empty() or expected != _upload_preview or has_preview() or not _choices.is_empty():
		return
	_map.cancel_drag()
	_pan_overview.cancel_drag()
	_upload_dialog.present(expected)
	_upload_dialog.fit(_workspace_frame.size)
	_sync_command_buttons()
	selection_changed.emit()

func cancel_upload_preview() -> bool:
	if not is_instance_valid(_upload_dialog) or not _upload_dialog.visible:
		return false
	_upload_dialog.close()
	_sync_command_buttons()
	selection_changed.emit()
	return true

func _refresh_upload_preview() -> void:
	var next: Dictionary = {}
	if upload_provider.is_valid() and selection_kind == "node" and selected_id != "MERIDIAN" and _selection.is_empty() and _choices.is_empty() and _upload_status[0] == "STAGED":
		var node: Dictionary = _snapshot.nodes.get(selected_id,{})
		if node.get("definition",{}).get("kind") == "WEATHER":
			next = upload_provider.call(selected_id)
	_upload_preview = next
	# Never silently switch the payload or nominal route under a held SEND.
	if _upload_dialog.visible and _upload_dialog.preview != next:
		cancel_upload_preview()
		show_result({"accepted":false,"message":"UPLOAD PREVIEW CANCELED / PACKAGE OR ROUTE CHANGED"})

func _active_chain(id: String) -> Dictionary:
	for chain in _snapshot.get("chains", []):
		if chain.status == "ACTIVE" and chain.binding.uplink == id:
			return chain
	return {}

func _can_start(id: String) -> bool:
	if not _snapshot.get("bindings", {}).has(id) or not _active_chain(id).is_empty():
		return false
	for link in _snapshot.uplinks:
		if link.id == id:
			return link.linked
	return false

# Active means locally relevant, not simply geometrically visible.
# Retained local binding/bridge controls are scoped to their associated node.
func _active_nodes() -> Dictionary:
	var active := {}
	for id in _snapshot.nodes:
		var node: Dictionary = _snapshot.nodes[id]
		if node.status == "REACHABLE" or not node.candidate.is_empty():
			active[id] = node.status if node.status != "KNOWN" else "ROUTE CANDIDATE"
	for link in _snapshot.uplinks:
		if link.linked and _snapshot.nodes.has(link.target) and not active.has(link.target):
			active[link.target] = "LINKED"
	for chain in _snapshot.chains:
		if chain.status == "ACTIVE":
			for id in chain.path.nodes:
				if _snapshot.nodes.has(id):
					active[id] = "OP ACTIVE"
	for edge in _snapshot.edges.values():
		var operation: Dictionary = edge.connection.operation
		if not operation.is_empty():
			for id in [edge.a, edge.b]:
				if _snapshot.nodes.has(id) and active.get(id, "") != "OP ACTIVE":
					# An uncertain edge mutation is not a node reachability failure.
					active[id] = "OP " + str(operation.phase)
	return active

func _inspect_register_item(kind: String, id: String) -> void:
	select_item(kind, id)
	_show_activity(false)

func _refresh_link_register() -> void:
	var entries := {}
	var overview: bool = _selection.is_empty() and selection_kind == "node" and selected_id == "MERIDIAN"
	if overview:
		var active := _active_nodes()
		var ids := active.keys()
		_active_nodes_count = ids.size()
		_register_heading.hide()
		_active_nodes_toggle.show()
		_sync_active_nodes_toggle()
		if not _active_nodes_expanded:
			_link_register.hide()
			return
		ids.sort()
		for id in ids:
			entries["N/" + id] = {"kind": "node", "id": id, "text": "%s / %s" % [id, active[id]]}
		if entries.is_empty():
			entries["EMPTY"] = {"kind": "", "id": "", "text": "NO ACTIVE NETWORK NODES"}
	elif _selection.is_empty() and selection_kind == "node":
		for link in _snapshot.uplinks:
			if link.configured and link.target == selected_id:
				entries["U/" + link.id] = {"kind": "uplink", "id": link.id, "text": "%s / %s" % [link.id, link.state]}
		for key in _snapshot.bridges:
			var bridge: Dictionary = _snapshot.bridges[key]
			var related: bool = bridge.binding.target == selected_id
			for hop in bridge.orbital_hops:
				related = related or selected_id in [hop[1], hop[2]]
			if related:
				entries["B/" + key] = {"kind": "bridge", "id": key, "text": "BR %s / %s" % [bridge.binding.uplink, "INTENT" if bridge.activation == "ACTIVE_INTENT" else bridge.activation]}
	_register_heading.visible = not overview and not entries.is_empty()
	_active_nodes_toggle.visible = overview
	if overview:
		_sync_active_nodes_toggle()
	_link_register.visible = not entries.is_empty() and (not overview or _active_nodes_expanded)

	for key in _link_rows.keys():
		if not entries.has(key):
			var old: Button = _link_rows[key]
			_link_register.remove_child(old)
			old.queue_free()
			_link_rows.erase(key)
	var index := 0
	for key in entries:
		var entry: Dictionary = entries[key]
		if not _link_rows.has(key):
			var button := CommandButton.new()
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.toggle_mode = true
			button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			button.clip_text = true
			_configure_software_button(button)
			var kind: String = entry.kind
			var id: String = entry.id
			button.command_pressed.connect(func(): _inspect_register_item(kind, id))
			_link_register.add_child(button)
			_link_rows[key] = button
		var row = _link_rows[key]
		if row.get_index() != index:
			_link_register.move_child(row, index)
		index += 1
		if row.text != entry.text:
			row.text = entry.text
		row.disabled = entry.kind.is_empty()
		row.set_pressed_no_signal(selection_kind == entry.kind and selected_id == entry.id)
		row.set_command_binding([] if row.disabled else [entry.kind, entry.id])

# Node-local register: inspection selects the precise edge record; BUILD
# exposes only latest-hop alternatives. The row target is stable across telemetry refreshes.
func _connection_status(edge: Dictionary) -> String:
	var operation: Dictionary = edge.connection.operation
	if not operation.is_empty():
		return operation.phase
	if edge.configured:
		return "CONFIRMED" if edge.predicted else "RETAINED / NO CONTACT"
	var record: Dictionary = edge.connection.configuration
	if not record.is_empty():
		return record.get("observed", "UNKNOWN")
	return "KNOWN" if edge.predicted else "NO CONTACT"

func _refresh_connections() -> void:
	var entries := {}
	var owner: String = _connection_owner if selection_kind == "edge" else selected_id
	if selection_kind == "edge":
		var inspected: Dictionary = _snapshot.edges.get(selected_id, {})
		if not inspected.is_empty() and owner not in [inspected.a, inspected.b]:
			owner = inspected.a
	if not _selection.is_empty():
		owner = _selection.path.nodes[-1]
	var inspecting_node: bool = _selection.is_empty() and selection_kind in ["node", "edge"] and _snapshot.nodes.has(owner)
	_all_links_button.visible = inspecting_node
	if _snapshot.nodes.has(owner):
		for id in _snapshot.edges:
			var edge: Dictionary = _snapshot.edges[id]
			if owner not in [edge.a, edge.b]:
				continue
			var other: String = edge.b if edge.a == owner else edge.a
			if not _selection.is_empty():
				if not _replacement_for(id):
					continue
			elif not _show_all_links and not edge.configured and edge.connection.operation.is_empty() and edge.connection.configuration.is_empty():
				continue
			var band: String = edge.get("band",id)
			var caption := "%s / %s\n%s" % [other,band,_connection_status(edge)]
			if not _selection.is_empty():
				caption = "USE %s / %d B/s" % [band,edge.rate]
			entries[id] = {"target": other, "text": caption, "build": not _selection.is_empty(), "owner": owner}
	for key in _connection_rows.keys():
		if not entries.has(key):
			var old: Button = _connection_rows[key]
			_connection_register.remove_child(old)
			old.queue_free()
			_connection_rows.erase(key)
	for id in entries:
		var entry: Dictionary = entries[id]
		if not _connection_rows.has(id):
			var button := CommandButton.new()
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			button.clip_text = true
			_configure_software_button(button)
			var key: String = id
			button.command_pressed.connect(func(): _activate_connection_row(key))
			_connection_register.add_child(button)
			_connection_rows[id] = button
		var row = _connection_rows[id]
		if row.text != entry.text:
			row.text = entry.text
		row.set_command_binding([id, entry.owner, entry.build, _selection])
	_connection_register.visible = not entries.is_empty()
	_connection_heading.visible = not entries.is_empty()
	_connection_heading.text = "// LAST HOP / OVERRIDE" if not _selection.is_empty() else "// CONNECTIONS / %s" % owner

func _activate_connection_row(id: String) -> void:
	var edge: Dictionary = _snapshot.edges.get(id, {})
	if edge.is_empty():
		return
	if not _selection.is_empty():
		var next := _extension_for(id)
		if not next.is_empty():
			_append_hop(id)
			select_item("node", next)
		elif _replacement_for(id):
			_selection.path.edges[-1] = id
			_clear_choices()
			_refresh_selection()
			selection_changed.emit()
		else:
			return
	else:
		select_item("edge", id)
	_show_activity(false)

# These are latest retained model outcomes, not an invented event history.
# Selecting a row inspects its actual source and exposes CANCEL OP if active.
# Flat software records; allocated only when a live identity enters or
# leaves the bounded projection. Journal slots are created once.
func _new_activity_card(parent: Control, clickable: bool = false) -> Dictionary:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel",_software_style("background","border"))
	parent.add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation",1)
	panel.add_child(content)
	# Clickable operation heading doubles as the existing inspect command.
	# Noninteractive exchanges/history keep native labels.
	var title: Control
	if clickable:
		var button := CommandButton.new()
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_configure_software_button(button)
		button.custom_minimum_size.y = 17
		content.add_child(button)
		title = button
	else:
		title = _label(content,"",10,"muted")
	var identity := _label(content,"",11,"text_bright")
	var status := _label(content,"",10,"text")
	var meter := ProgressBar.new()
	meter.custom_minimum_size.y = 4
	meter.show_percentage = false
	meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	meter.add_theme_stylebox_override("background",_software_style("panel_alt","border"))
	meter.add_theme_stylebox_override("fill",_software_style("accent","accent"))
	content.add_child(meter)
	meter.hide()
	var card := {"panel":panel,"title":title,"identity":identity,"status":status,"meter":meter}
	if clickable:
		card["button"] = title
	return card

func _outcome_role(outcome: String) -> String:
	if outcome in ["UNCERTAIN","INTERRUPTED","NO ACK","NO REPLY","REJECTED","FAILED"]:
		return "warning"
	if outcome in ["ACTIVE","COMPLETE","ACKNOWLEDGED","ACCEPTED","REACHABLE"]:
		return "accent"
	return "text"

func _action_caption(action: String) -> String:
	return "CONNECT" if action=="ENABLED" else ("DISCONNECT" if action=="DISABLED" else action)

func _update_activity_card(card: Dictionary, title: String, identity: String, status: String, role: String = "text", progress: float = -1.0) -> void:
	card.title.text = title
	card.identity.text = identity
	card.identity.visible = not identity.is_empty()
	card.status.text = status
	var ink := Palettes.color(palette_id,role)
	if card.status.get_theme_color("font_color") != ink:
		card.status.add_theme_color_override("font_color",ink)
	card.meter.visible = progress >= 0.0
	if progress >= 0.0:
		card.meter.value = clampf(progress,0.0,1.0)*100.0

func _remove_activity_card(register: Control, card: Dictionary) -> void:
	register.remove_child(card.panel)
	card.panel.queue_free()

func _refresh_operations() -> void:
	var entries := {}
	var order: Array = []
	for chain in _snapshot.chains:
		entries[chain.binding.uplink] = chain
		if chain.status=="ACTIVE":
			order.append(chain.binding.uplink)
	for uplink in entries:
		if uplink not in order:
			order.append(uplink)
	for key in _operation_cards.keys():
		if not entries.has(key):
			_remove_activity_card(_operation_register,_operation_cards[key])
			_operation_cards.erase(key)
			_operation_rows.erase(key)
	var index := 0
	for uplink in order:
		var chain: Dictionary = entries[uplink]
		if not _operation_cards.has(uplink):
			var card := _new_activity_card(_operation_register,true)
			var button: CommandButton = card.button
			var key: String = uplink
			button.command_pressed.connect(func(): _inspect_register_item("uplink",key))
			_operation_cards[uplink] = card
			_operation_rows[uplink] = button
		var card: Dictionary = _operation_cards[uplink]
		if card.panel.get_index()!=index:
			_operation_register.move_child(card.panel,index)
		index += 1
		var outcome: String = chain.status
		var target: String = chain.path.nodes[-1]
		var steps: int = chain.path.edges.size()
		var status := "%s / %d/%d HOPS" % [outcome,chain.next_index,steps]
		if outcome=="UNCERTAIN":
			status += "\nACK NOT CONFIRMED"
		var fraction := float(chain.next_index)/steps if outcome=="ACTIVE" and steps>0 else -1.0
		_update_activity_card(card,"%s #%d" % [_action_caption(chain.desired),chain.id],"%s > %s" % [uplink,target],status,_outcome_role(outcome),fraction)
		var row: CommandButton = card.button
		row.text = "%s #%d >" % [_action_caption(chain.desired),chain.id]
		row.disabled = not _selection.is_empty() or not _contains_id("uplink",uplink)
		row.set_command_binding([] if row.disabled else [uplink,chain.id])
	_operation_empty.visible = entries.is_empty()

# Transfer meters are the current frame's byte progress, not estimated
# completion of a route or an end-to-end remote request. Waiting/transit
# are textual states; a queued request has no fabricated byte progress.
func _exchange_entries() -> Dictionary:
	var entries := {}
	for tr in _snapshot.get("control_pending",[]):
		var key := "C/%s/%d" % [tr.uplink,tr.sequence]
		var edge: Dictionary = _snapshot.edges.get(tr.edge,{})
		var endpoints: String = "%s <> %s" % [edge.a,edge.b] if not edge.is_empty() else str(tr.edge)
		var moving: bool = tr.phase in ["TX","RX"] and tr.total>0
		var detail: String = "%s / %d/%d B" % [tr.phase,tr.bytes,tr.total] if moving else str(tr.phase)
		entries[key] = ["CONTROL #%d / TRY %d" % [tr.sequence,tr.attempt],str(tr.uplink)+"\n"+endpoints,detail,"accent",float(tr.bytes)/tr.total if moving else -1.0]
	for tr in _snapshot.get("pending",[]):
		var key := "X/%s/%d" % [tr.uplink,tr.sequence]
		var moving: bool = tr.phase in ["TX","RX"] and tr.total>0
		var detail: String = "%s / %d/%d B" % [tr.phase,tr.bytes,tr.total] if moving else str(tr.phase)
		if tr.phase=="WAIT REPLY":
			detail += " / %.1f s" % tr.reply_wait_seconds
		entries[key] = ["%s #%d" % [tr.kind,tr.sequence],"%s > %s" % [tr.uplink,tr.target],detail,"accent",float(tr.bytes)/tr.total if moving else -1.0]
	for target in _snapshot.get("weather_uploads",{}):
		var upload: Dictionary = _snapshot.weather_uploads[target]
		if upload.get("caption") == "QUEUED":
			entries["U/"+str(target)] = ["UPLOAD / WXR",str(target),"QUEUED","muted",-1.0]
	for target in _snapshot.get("queued_queries",[]):
		entries["Q/"+str(target)] = ["STATUS",str(target),"QUEUED","muted",-1.0]
	for target in _snapshot.get("queued_verifies",[]):
		entries["V/"+str(target)] = ["VERIFY",str(target),"QUEUED","muted",-1.0]
	for target in _snapshot.get("query_notices",{}):
		entries["N/"+str(target)] = ["NOTICE",str(target),str(_snapshot.query_notices[target]),"text",-1.0]
	return entries

func _refresh_exchanges() -> void:
	var entries := _exchange_entries()
	for key in _exchange_rows.keys():
		if not entries.has(key):
			_remove_activity_card(_exchange_register,_exchange_rows[key])
			_exchange_rows.erase(key)
	var index := 0
	for key in entries:
		if not _exchange_rows.has(key):
			_exchange_rows[key] = _new_activity_card(_exchange_register)
		var card: Dictionary = _exchange_rows[key]
		if card.panel.get_index()!=index:
			_exchange_register.move_child(card.panel,index)
		index += 1
		var entry: Array = entries[key]
		_update_activity_card(card,entry[0],entry[1],entry[2],entry[3],entry[4])
	_exchange_empty.visible = entries.is_empty()

func _refresh_activity() -> void:
	if _snapshot.is_empty():
		return
	var chains := {}
	for chain in _snapshot.chains:
		if chain.status=="ACTIVE":
			chains[chain.binding.uplink] = true
	var control: Array = _snapshot.control_pending
	var pending: Array = _snapshot.pending
	var queued: int = _snapshot.queued_queries.size()+_snapshot.get("queued_verifies",[]).size()
	for upload in _snapshot.get("weather_uploads",{}).values():
		if upload.get("caption") == "QUEUED":
			queued += 1
	var count: int = chains.size()+pending.size()+queued
	for tr in control:
		if not chains.has(tr.uplink):
			count += 1
	var caption := "ACTIVITY %d" % count if count>0 else ("ACTIVITY *" if not _snapshot.get("events",[]).is_empty() or not _snapshot.chains.is_empty() or not _snapshot.query_notices.is_empty() else "ACTIVITY")
	if _activity_toggle.text!=caption:
		_activity_toggle.text = caption
	if not _activity_view.visible:
		return
	if _history_view.visible:
		_refresh_history()
	else:
		_activity_summary.text = "CHAIN %d  /  EXCH %d\nQUEUED %d" % [chains.size(),control.size()+pending.size(),queued]
		_refresh_operations()
		_refresh_exchanges()

# Cheap immutable styles, constructed once per native button/page.
# No render targets or per-publication theme construction.
func _software_style(fill: String, border: String) -> StyleBoxFlat:
	var style := Palettes.style(palette_id,fill,border)
	style.content_margin_left = 3
	style.content_margin_right = 3
	style.content_margin_top = 1
	style.content_margin_bottom = 1
	return style

func _configure_software_button(button: Button, primary: bool = false) -> void:
	button.add_theme_font_size_override("font_size",14 if primary else 11)
	button.clip_text = true
	button.add_theme_stylebox_override("normal",_software_style("accent" if primary else "panel_alt","border_bright" if primary else "border"))
	button.add_theme_stylebox_override("hover",_software_style("accent" if primary else "active_bg","text_bright" if primary else "border_bright"))
	button.add_theme_stylebox_override("pressed",_software_style("active_bg","accent"))
	button.add_theme_stylebox_override("hover_pressed",_software_style("active_bg","text_bright"))
	button.add_theme_stylebox_override("disabled",_software_style("background","border"))
	button.add_theme_color_override("font_color",Palettes.color(palette_id,"background" if primary else "text_bright"))
	button.add_theme_color_override("font_hover_color",Palettes.color(palette_id,"background" if primary else "text_bright"))
	for role in ["font_pressed_color","font_hover_pressed_color","font_focus_color"]:
		button.add_theme_color_override(role,Palettes.color(palette_id,"text_bright"))
	button.add_theme_color_override("font_disabled_color",Palettes.color(palette_id,"muted"))

func _create_pointer_button(caption: String, parent: HBoxContainer) -> void:
	var button := CommandButton.new()
	button.text = caption
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if caption == "BUILD":
		button.size_flags_stretch_ratio = 1.5
		button.toggle_mode = true
	_configure_software_button(button,caption == "BUILD")
	if parent == _controls:
		# One continuous software strip; only a shared vertical separator per slot.
		for state in ["normal","hover","pressed","hover_pressed","disabled"]:
			var style: StyleBoxFlat = button.get_theme_stylebox(state).duplicate()
			style.set_border_width_all(0)
			style.border_width_left = 0 if caption == FIXED_COMMANDS[0] else 1
			style.border_color = Palettes.color(palette_id,"border")
			style.content_margin_top = 2
			style.content_margin_bottom = 2
			button.add_theme_stylebox_override(state,style)
	button.disabled = true
	button.command_pressed.connect(_emit_pointer_command.bind(caption))
	if caption == "BUILD":
		# Even a rejected held release must not leave the cap latched.
		button.pressed.connect(func(): button.set_pressed_no_signal(not _selection.is_empty() and not _selection.has("managed_edge")))
	parent.add_child(button)
	_fixed_buttons[caption] = button
	button.visible = caption in FIXED_COMMANDS

func _emit_pointer_command(caption: String) -> void:
	var slot: int = _pointer_slots.get(caption,-1)
	if slot >= 0:
		command_requested.emit(slot)

func _sync_command_buttons(commands: Dictionary = {}) -> void:
	if commands.is_empty():
		commands = command_slots()
	_command_buttons.clear()
	_pointer_slots.clear()
	for slot in commands:
		var command: Dictionary = commands[slot]
		var caption: String = command.caption
		if command.action in ["prev","next","kind","add_hop"] or not _fixed_buttons.has(caption):
			continue
		_pointer_slots[caption] = slot
		_command_buttons[slot] = _fixed_buttons[caption]
	var latched: bool = not _selection.is_empty() and not _selection.has("managed_edge")
	# Toggling BUILD off uses the same validated CANCEL command as BACK.
	if latched and commands.get(7,{}).get("action") == "clear":
		_pointer_slots["BUILD"] = 7
	var has_context := false
	for caption in _fixed_buttons:
		var button: CommandButton = _fixed_buttons[caption]
		var slot: int = _pointer_slots.get(caption,-1)
		var enabled := slot >= 0
		button.visible = caption in FIXED_COMMANDS or enabled
		button.disabled = not enabled
		button.set_command_binding([slot,commands[slot],selection_kind,selected_id] if enabled else [])
		if caption in CONTEXT_COMMANDS and enabled:
			has_context = true
	_fixed_buttons["BUILD"].set_pressed_no_signal(latched)
	if _context_controls.visible != has_context:
		_context_controls.visible = has_context
		_schedule_workspace_fit()
	_choice.visible = not _choices.is_empty()

func _refresh_route_receipt() -> void:
	var matching: Dictionary = {}
	var target := selected_id
	for chain in _snapshot.get("chains",[]):
		var same: bool = (selection_kind=="uplink" and chain.binding.uplink==target) or (selection_kind=="node" and chain.path.nodes[-1]==target) or (selection_kind=="edge" and target in chain.path.edges)
		if not same:
			continue
		# Chain IDs are monotonic even for commands admitted in the same
		# simulated second. Prefer active, then the actual latest admission.
		if matching.is_empty() or (chain.status=="ACTIVE" and matching.status!="ACTIVE") or ((chain.status=="ACTIVE")==(matching.status=="ACTIVE") and int(chain.id)>int(matching.id)):
			matching = chain
	var role := "text"
	if not _selection.is_empty():
		_route_receipt.text = "%s > %s\nDRAFT / %d NEW HOPS" % [_selection.binding.uplink,_selection.path.nodes[-1],_selection.path.edges.size()-int(_selection.get("prefix_count",0))]
		role = "accent"
	elif not matching.is_empty():
		_route_receipt.text = "%s > %s\n%s / %s %d/%d" % [matching.binding.uplink,matching.path.nodes[-1],_action_caption(matching.desired),matching.status,matching.next_index,matching.path.edges.size()]
		role = _outcome_role(matching.status)
	else:
		_route_receipt.text = "NO SELECTED CHAIN"
	var ink := Palettes.color(palette_id,role)
	if _route_receipt.get_theme_color("font_color")!=ink:
		_route_receipt.add_theme_color_override("font_color",ink)

# The B2.1 shell reserves 116 logical pixels for the ordinary workspace
# and a 108-pixel footer plate. The page plate fills the eight-unit gap,
# but live content must still end at the ordinary workspace bottom.
func _schedule_workspace_fit() -> void:
	if _workspace_fit_pending:
		return
	_workspace_fit_pending = true
	_fit_workspace.call_deferred()

func _fit_rect(control: Control, rect: Rect2) -> void:
	# Apply real extents, not a cached requested rectangle. Minimum sizes
	# may have changed since the previous container settlement.
	if control.size != rect.size:
		control.size = rect.size
	if control.position != rect.position:
		control.position = rect.position

func _fit_workspace() -> void:
	_workspace_fit_pending = false
	if not is_inside_tree() or not is_instance_valid(_workspace_frame):
		return
	var face := Rect2(Vector2.ZERO,size)
	var live := face.grow(-WORKSPACE_INSET)
	if is_instance_valid(_host_shell):
		# Use the actual host, not the physical window or guessed scaling.
		var to_page := get_global_transform().affine_inverse()
		var shell_rect: Rect2 = to_page * _host_shell.get_global_rect()
		var footer: Rect2 = to_page * _host_shell.fascia.get_global_rect()
		var alerts: Rect2 = to_page * _host_shell.alert_strip.get_global_rect()
		var workspace: Rect2 = to_page * _host_shell.content.get_global_rect()
		var rail: Rect2 = to_page * _host_shell.buttons[7].get_global_rect()
		if shell_rect.has_area() and footer.position.y > shell_rect.position.y:
			var bottom := minf(footer.position.y,alerts.position.y)
			face = Rect2(shell_rect.position,Vector2(shell_rect.size.x,bottom-shell_rect.position.y))
			var first := face.position+Vector2(WORKSPACE_INSET,WORKSPACE_INSET)
			var last := Vector2(minf(face.end.x-WORKSPACE_INSET,rail.position.x-SIDE_KEY_CLEARANCE),minf(bottom-WORKSPACE_INSET,workspace.end.y))
			live = Rect2(first,(last-first).max(Vector2.ZERO))
	if face != _face_rect:
		_face_rect = face
		queue_redraw()
	if not live.has_area():
		return
	_fit_rect(_workspace_frame,live)
	var extent := _workspace_frame.size
	var right_width := minf(INSPECTOR_WIDTH,maxf(0.0,extent.x-COLUMN_GAP))
	var map_width := maxf(0.0,extent.x-COLUMN_GAP-right_width)
	# Reserve the fascia-mounted lamp bank first, within the existing
	# MFD clearance. Only the screen ends above it; the inspector keeps
	# its full height. The recess painter follows the shorter topology.
	var screen_height := maxf(0.0,extent.y-ANNUNCIATOR_HEIGHT-SCREEN_LAMP_GAP)
	_fit_rect(_topology,Rect2(Vector2.ZERO,Vector2(map_width,screen_height)))
	_fit_rect(_annunciators,Rect2(0,extent.y-ANNUNCIATOR_HEIGHT,map_width,ANNUNCIATOR_HEIGHT))
	_fit_rect(_right_panel,Rect2(Vector2(map_width+COLUMN_GAP,0),Vector2(right_width,extent.y)))

	# Pin the two software banks independently; neither the map nor a
	# long inspector register can push CONNECT/BUILD out of the screen.
	_fit_rect(_map_header,Rect2(0,0,map_width,_map_header.get_combined_minimum_size().y))
	var strip_height := _control_strip.get_combined_minimum_size().y
	_fit_rect(_control_strip,Rect2(0,screen_height-strip_height,map_width,strip_height))
	var map_top := _map_header.size.y
	var map_bottom := _control_strip.position.y
	_fit_rect(_map,Rect2(0,map_top,map_width,maxf(0.0,map_bottom-map_top)))

	# Both right-hand fixed sections keep their natural font-derived
	# heights. The middle inspection/activity display alone scrolls.
	_fit_rect(_right_top,Rect2(0,0,right_width,_right_top.get_combined_minimum_size().y))
	var receipt_height := _right_bottom.get_combined_minimum_size().y
	_fit_rect(_right_bottom,Rect2(0,extent.y-receipt_height,right_width,receipt_height))
	var inspect_top := _right_top.size.y+4.0
	var inspect_bottom := _right_bottom.position.y-4.0
	var display_height := maxf(0.0,inspect_bottom-inspect_top)
	_fit_rect(_inspection_screen,Rect2(0,inspect_top,right_width,display_height))
	var identity_height := 0.0
	if _identity.visible:
		identity_height = _identity.get_combined_minimum_size().y
		_fit_rect(_identity,Rect2(0,0,right_width,identity_height))
		identity_height += 4.0
	elif _activity_header.visible:
		identity_height = _activity_header.get_combined_minimum_size().y
		_fit_rect(_activity_header,Rect2(0,0,right_width,identity_height))
		identity_height += 4.0
	_fit_rect(_inspector_scroll,Rect2(0,identity_height,right_width,maxf(0.0,display_height-identity_height)))
	if is_instance_valid(_upload_dialog):
		_upload_dialog.fit(_workspace_frame.size)

func _fascia_rect(control: Control) -> Rect2:
	return get_global_transform().affine_inverse() * control.get_global_rect()

func _draw() -> void:
	if diagnostic_omit_fascia or not is_instance_valid(_topology) or not _face_rect.has_area():
		return
	# Match the installed B2.1 shell plate across the shared boundary.
	var face := Palettes.color(palette_id,"panel").lerp(Palettes.color(palette_id,"panel_alt"),0.45)
	draw_rect(_face_rect,face)
	for surface in [_topology,_pan_overview,_inspection_screen,_receipt_scroll]:
		var lip := 3.0 if surface == _topology else 2.0
		Recess.draw_recess(self,_fascia_rect(surface).grow(lip+1.0),palette_id,lip,true)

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
	if _snapshot.is_empty():
		return
	var capture: NetworkMap.Profiler = _map.draw_profiler_source.call() if _map.draw_profiler_source.is_valid() else null
	if capture != null:
		capture.begin_scope("ui.network_selection_refresh")
	_access_options = _access_to(selected_id) if selection_kind == "node" and _selection.is_empty() else (_management_access() if selection_kind == "edge" and _selection.is_empty() else [])
	var building: bool = not _selection.is_empty()
	_nodes_button.disabled = building
	_mode_label.text = "BUILD" if building else "INSPECT"
	_title.visible = true
	_preview_label.visible = building
	var context: Array = [selection_kind,selected_id,building]
	if _inspection_context != context:
		_inspection_context = context
		_observation_expanded = false
		_path_expanded = false
		_inspector_scroll.scroll_vertical = 0
	_map.preview_edges = [] if _selection.is_empty() else _selection.path.edges.duplicate()
	_map.preview_nodes = [] if _selection.is_empty() else _selection.path.nodes.duplicate()
	_map.eligible_edges.clear()
	_map.eligible_nodes.clear()
	_map.preview_uplink = "" if _selection.is_empty() else _selection.binding.uplink
	if not _selection.is_empty():
		for edge_id in _snapshot.edges:
			var next := _extension_for(edge_id)
			if not next.is_empty():
				_map.eligible_edges.append(edge_id)
				if next not in _map.eligible_nodes:
					_map.eligible_nodes.append(next)
			elif _replacement_for(edge_id):
				_map.eligible_edges.append(edge_id)
	_map.refresh(_snapshot,_predictions,selection_kind,selected_id,_earlier_predictions)
	_refresh_upload_preview()
	var commands := command_slots()
	if capture != null:
		capture.begin_scope("ui.network_register_refresh")
	_sync_command_buttons(commands)
	_refresh_route_receipt()
	if _inspection_view.visible:
		_refresh_inspection_presentation(commands)
	_refresh_activity()
	_refresh_network_annunciators()
	if capture != null:
		capture.end_scope()
	# Stationary overview marks depend on directory and size, not pan.
	var ground_key: Array = []
	for id in _snapshot.nodes:
		if _snapshot.nodes[id].definition.kind != "ORBITAL":
			ground_key.append([id, _snapshot.nodes[id].definition.position])
	if ground_key != _pan_ground_key:
		_pan_ground_key = ground_key
		_pan_overview.invalidate_ground()
	if capture != null:
		capture.end_scope()

# Only materialize the currently displayed technical register. Command
# authority, selection, map, receipt and activity count stay current above.
func _refresh_inspection_presentation(commands: Dictionary) -> void:
	_refresh_link_register()
	_refresh_access_register()
	_refresh_connections()
	var now: int = _snapshot.now
	var latency_unit: float = _snapshot.get("latency_unit_seconds", 1.0)
	var draft_preview: Dictionary = {}
	var building: bool = not _selection.is_empty()
	var preview_text := ""
	if building:
		var tail: String = _selection.path.nodes[-1]
		if _selection.has("managed_edge"):
			preview_text = "MANAGE SELECTED CONNECTION"
		elif not _snapshot.nodes[tail].definition.forward:
			preview_text = "ENDPOINT REACHED / NO FORWARDING"
		elif _map.eligible_nodes.is_empty():
			preview_text = "NO AVAILABLE ONWARD CONTACTS"
		else:
			preview_text = "SELECT NEXT HOP FROM "+tail
		if preview_provider.is_valid():
			draft_preview = preview_provider.call(_selection.binding.uplink,_selection.path.nodes,_selection.path.edges)
			if not draft_preview.is_empty():
				if draft_preview.native_busy:
					preview_text += "\nNATIVE TRANSFER BUSY"
			elif not _selection.path.edges.is_empty():
				preview_text += "\nINVALID SELECTION"
	_refresh_draft_diagram(draft_preview)
	if not _selection.is_empty() and readiness_provider.is_valid():
		for slot in [4, 5, 6]:
			var command: Dictionary = commands.get(slot, {})
			if command.get("action") != "submit":
				continue
			var reason: String = readiness_provider.call(command.preview)
			preview_text += "\n%s / %s" % [command.caption, "READY TO SUBMIT" if reason.is_empty() else reason]
	if _preview_label.text != preview_text:
		_preview_label.text = preview_text
	_refresh_inspector(now,latency_unit,draft_preview)

# The identity band and compact field register share the same software
# recess. Status text identifies the observed condition, never a hidden
# remote failure; candidate and verified routes remain separate.
func _set_inspector(kind: String, title: String, status: String, role: String, heading: String, fields: Array, detail: String = "", record: String = "") -> void:
	_identity_kind.text = kind
	_title.text = title
	_identity_status.text = status
	var status_ink := Palettes.color(palette_id,role)
	if _identity_status.get_theme_color("font_color") != status_ink:
		_identity_status.add_theme_color_override("font_color",status_ink)
	_fields_heading.text = heading
	_fields_heading.visible = not heading.is_empty()
	_field_register.visible = not fields.is_empty()
	_contact_heading.hide()
	_contact_register.hide()
	_route_summary.hide()
	_service_heading.hide()
	_service_summary.hide()
	_path_toggle.hide()
	_full_path = ""
	_observation_toggle.hide()
	_observation_summary.hide()
	_observation_available = false
	for i in range(_field_rows.size()):
		var row: Array = _field_rows[i]
		var shown := i < fields.size()
		row[0].visible = shown
		if shown:
			row[1].text = fields[i][0]
			row[2].text = fields[i][1]
			row[2].add_theme_font_size_override("font_size",15 if fields[i][0] in ["CAPACITY","LATENCY","HOP LATENCY","HOP LAT."] else 11)
	_detail.text = detail
	_detail.visible = not detail.is_empty()
	_record.text = record
	_record.visible = not record.is_empty()
	_record_heading.visible = _record.visible

func _show_route_summary(caption: String) -> void:
	_route_summary.text = caption
	_route_summary.visible = not caption.is_empty()

func _show_service_summary(heading: String, caption: String) -> void:
	_service_heading.text = heading
	_service_summary.text = caption
	_service_heading.show()
	_service_summary.show()

func _toggle_observation() -> void:
	if not _observation_available:
		return
	_observation_expanded = not _observation_expanded
	_sync_observation_visibility()

func _sync_observation_visibility() -> void:
	_observation_toggle.text = ("[-]" if _observation_expanded else "[+]")+" STATUS OBSERVATION"
	_observation_toggle.visible = _observation_available
	_record.visible = _observation_available and _observation_expanded
	_record_heading.hide()

func _toggle_path() -> void:
	_path_expanded = not _path_expanded
	_sync_path_visibility()

func _sync_path_visibility() -> void:
	_path_toggle.text = ("[-]" if _path_expanded else "[+]")+" FULL ROUTE"
	_detail.text = _full_path
	_detail.visible = _path_expanded

func _show_path(path: Dictionary) -> void:
	if path.is_empty():
		return
	var nodes := PackedStringArray(["MERIDIAN"])
	nodes.append_array(PackedStringArray(path.nodes))
	_full_path = " > ".join(nodes)
	if nodes.size() > 5:
		_path_toggle.show()
		_sync_path_visibility()
	else:
		_detail.text = _full_path
		_detail.show()

func _countdown(seconds: int) -> String:
	return "%02d:%02d" % [maxi(0,seconds)/60,maxi(0,seconds)%60]

func _show_orbital_contact(id: String, node: Dictionary) -> void:
	_contact_heading.show()
	_contact_register.show()
	_contact_countdown.text = "NO PRED"
	_contact_state.text = "UNKNOWN"
	for contact in _predictions:
		if not contact.is_empty() and contact.id == id:
			_contact_countdown.text = ("LOS " if contact.visible else "AOS ")+_countdown(contact.seconds_remaining if contact.visible else contact.seconds_to_start)
			_contact_state.text = "VISIBLE" if contact.visible else "NOT VISIBLE"
			break
	if _snapshot.get("authored_layout",false) and node.definition.get("orbit_class","") == "LEO":
		_contact_state.text += "\n"+("IN REGION" if _snapshot.get("leo_coverage",{}).has(id) else "OUTSIDE REGION")

# One retained native CanvasItem for the ordered draft. A square denotes
# the pinned prefix; a hollow diamond and +N denote proposed instruction.
# Band is explicit text, not a second meaning for the map's line pattern.
func _refresh_draft_diagram(preview: Dictionary) -> void:
	var rows: Array = []
	if not _selection.is_empty():
		var nodes: Array = _selection.path.nodes
		var edges: Array = _selection.path.edges
		var prefix: int = _selection.get("prefix_count",0)
		var steps: Array = preview.get("steps",[])
		rows.append(["MERIDIAN","","LOCAL",false])
		rows.append([nodes[0],_selection.binding.uplink,"PINNED ACCESS",false])
		for i in range(edges.size()):
			var edge: Dictionary = _snapshot.edges.get(edges[i],{})
			var proposed := i >= prefix
			var state: String = "PROPOSED" if proposed else "PINNED"
			if i < steps.size():
				state = str(steps[i].state)
				if not steps[i].contact_available:
					state += " / NO CONTACT"
			var tag := "+%d" % (i+1-prefix) if proposed else "PIN"
			rows.append([nodes[i+1],str(edge.get("band","SAT")),tag+" / "+state,proposed])
	_draft_diagram.visible = not rows.is_empty()
	if rows != _draft_rows:
		_draft_rows = rows
		_draft_diagram.custom_minimum_size.y = rows.size()*24.0
		_draft_diagram.queue_redraw()

func _draw_draft_diagram() -> void:
	var font: Font = _draft_diagram.get_theme_default_font()
	var bright := Palettes.color(palette_id,"text_bright")
	var muted := Palettes.color(palette_id,"muted")
	var accent := Palettes.color(palette_id,"accent")
	var border := Palettes.color(palette_id,"border")
	for i in range(_draft_rows.size()):
		var row: Array = _draft_rows[i]
		var y := 8.0+24.0*i
		var ink := accent if row[3] else bright
		var p := Vector2(9,y)
		if i>0:
			_draft_diagram.draw_line(p-Vector2(0,20),p-Vector2(0,4),border,1.0)
		if row[3]:
			_draft_diagram.draw_polyline(PackedVector2Array([p+Vector2(0,-4),p+Vector2(4,0),p+Vector2(0,4),p+Vector2(-4,0),p+Vector2(0,-4)]),ink,1.3,true)
		else:
			_draft_diagram.draw_rect(Rect2(p-Vector2(3,3),Vector2(6,6)),ink)
		_draft_diagram.draw_string(font,Vector2(20,y+3),str(row[0]),HORIZONTAL_ALIGNMENT_LEFT,-1,11,ink)
		if not str(row[1]).is_empty():
			var band_width := font.get_string_size(str(row[1]),HORIZONTAL_ALIGNMENT_LEFT,-1,10).x
			_draft_diagram.draw_string(font,Vector2(_draft_diagram.size.x-4-band_width,y+4),str(row[1]),HORIZONTAL_ALIGNMENT_LEFT,-1,10,muted)
		_draft_diagram.draw_string(font,Vector2(20,y+14),str(row[2]),HORIZONTAL_ALIGNMENT_LEFT,-1,9,muted)

func _window_text(seconds: int) -> String:
	return "PERSISTENT" if seconds < 0 else "%d s" % seconds

func _refresh_inspector(now: int, latency_unit: float, draft_preview: Dictionary = {}) -> void:
	if not _selection.is_empty():
		var tail: String = _selection.path.nodes[-1]
		var count: int = _selection.path.edges.size()-int(_selection.get("prefix_count",0))
		var managed: bool = _selection.has("managed_edge")
		var fields: Array = []
		if not draft_preview.is_empty():
			var path: Dictionary = draft_preview.path
			fields = [["CAPACITY","%d B/s" % path.rate],["LATENCY","%.1f s" % (float(path.latency)*latency_unit)],["WINDOW",_window_text(draft_preview.remaining)]]
		_set_inspector("MANAGE" if managed else "BUILD",tail,"%d NEW HOPS / DRAFT" % count,"accent","// CONTROL PATH",fields)
		var summary := "PREVIEW / "+str(_selection.binding.uplink)
		if managed:
			var edge: Dictionary = _snapshot.edges[_selection.managed_edge]
			summary = "%s <> %s / %s" % [edge.a,edge.b,edge.get("band","SAT")]
			var configuration: Dictionary = edge.connection.configuration
			summary += "\nOBSERVED / "+str(configuration.get("observed","UNKNOWN"))
		_show_route_summary(summary)
		return
	if selection_kind == "edge":
		var edge: Dictionary = _snapshot.edges[selected_id]
		var record: Dictionary = edge.connection.configuration
		var operation: Dictionary = edge.connection.operation
		var fields: Array = [["CAPACITY","%d B/s" % edge.rate],["HOP LATENCY","%.1f s" % (float(edge.latency)*latency_unit)],["CONTACT","PREDICTED" if edge.predicted else "OUTSIDE WINDOW"],["WINDOW",_window_text(edge.remaining) if edge.predicted else "--"],["DESIRED",str(record.get("desired","--"))],["OBSERVED",str(record.get("observed","UNKNOWN"))]]
		_set_inspector(str(edge.get("band","LINK")),"CONNECTION","CONFIG. CONFIRMED" if edge.configured else "NOT CONFIRMED","accent" if edge.configured else "muted","// CONNECTION RECORD",fields)
		_show_route_summary("%s <> %s" % [edge.a,edge.b])
		if not operation.is_empty():
			_show_service_summary("// OPERATION",str(operation.phase))
	elif selection_kind == "bridge":
		var bridge: Dictionary = _snapshot.bridges[selected_id]
		var hops := PackedStringArray(["MERIDIAN",bridge.binding.target])
		for hop in bridge.orbital_hops:
			hops.append(str(hop[2]))
		_set_inspector("LOCAL BRIDGE",bridge.binding.uplink,str(bridge.activation),"accent","// RETAINED PATH",[]," > ".join(hops),"LOCAL DISCONNECT/REMOVE RETAINS SHARED REMOTE CONNECTIONS")
	elif selection_kind == "uplink":
		for link in _snapshot.uplinks:
			if link.id == selected_id:
				var fields: Array = [["CAPACITY","%d B/s" % link.rate],["TRANSFER","ACTIVE" if link.busy else "IDLE"]]
				var detail := ""
				if link.id == "SAT-LR":
					detail = "PAIRED SAT-01/02 / HOP %.1f s" % (float(link.get("latency",2))*latency_unit)
				_set_inspector("LOCAL UPLINK",str(link.id),str(link.state),"accent" if link.linked else "muted","// LOCAL SESSION",fields,detail)
				_show_route_summary("PEER / "+str(link.target))
				break
	elif selected_id == "MERIDIAN":
		var fields: Array = []
		var linked := 0
		for link in _snapshot.uplinks:
			fields.append([str(link.id),str(link.state)])
			if link.linked:
				linked += 1
		_set_inspector("LOCAL", "MERIDIAN","%d LINKED UPLINKS" % linked,"accent" if linked>0 else "muted","// LOCAL UPLINKS",fields,"" if not fields.is_empty() else "NO LOCAL UPLINK READINGS")
	else:
		var node: Dictionary = _snapshot.nodes[selected_id]
		var path: Dictionary = node.path if node.status == "REACHABLE" else node.candidate
		var kind: String = str(node.definition.get("orbit_class",node.definition.kind))
		var fields: Array = []
		var age := "--" if node.verified_at < 0 else "%d s AGO" % maxi(0,now-int(node.verified_at))
		if not path.is_empty():
			fields = [["CAPACITY","%d B/s" % path.rate],["LATENCY","%.1f s" % (float(path.latency)*latency_unit)],["WINDOW",_window_text(node.remaining)],["LAST VERIFIED",age]]
		var role := "accent" if node.status == "REACHABLE" else ("warning" if node.status in ["STALE","NO REPLY","NO ROUTE"] else "muted")
		var record := "NO STATUS REPORT RECEIVED"
		if not node.report.is_empty():
			record = "%s\nISS %s\nRX %s" % [node.report.text,_stamp(node.report.issued_at),_stamp(node.report.received_at)]
		_set_inspector(kind,selected_id,str(node.status),role,"// ROUTE / ACCESS",fields,"",record)
		if node.definition.has("orbital_id"):
			_show_orbital_contact(selected_id,node)
		_show_route_summary(("VERIFIED" if node.status=="REACHABLE" else "CANDIDATE")+" / "+str(path.uplink) if not path.is_empty() else "NO VERIFIED PATH\nNO ROUTE CANDIDATE")
		_show_path(path)
		var service_text := "FORWARDING" if node.definition.forward else "ENDPOINT"
		if kind == "WEATHER":
			var upload: Dictionary = _snapshot.get("weather_uploads",{}).get(selected_id,{})
			service_text += "\nWXR / "+str(upload.get("caption","NO ACK"))
			if upload.has("received_at"):
				service_text += "\nRX "+_stamp(upload.received_at)
		elif node.definition.forward and _access_options.is_empty():
			service_text += "\nNO CONFIRMED BUILD ACCESS"
		_show_service_summary("// NODE CAPABILITY",service_text)
		_observation_available = not node.report.is_empty()
		_observation_summary.text = "%s / RX %d s AGO" % [node.equipment_observation.quality,maxi(0,now-int(node.report.received_at))] if _observation_available else "STATUS / NOT RECEIVED"
		_observation_summary.show()
		_sync_observation_visibility()

# The provisional schematic supports an explicit ordered selection from
# a chosen local uplink. It never picks another satellite automatically.
func _extension() -> String:
	if selection_kind != "edge":
		return ""
	return _extension_for(selected_id)

func _extension_for(id: String) -> String:
	if _selection.is_empty() or _selection.has("managed_edge"):
		return ""
	var edge: Dictionary = _snapshot.edges.get(id, {})
	if edge.is_empty() or not edge.predicted:
		return ""
	var tail: String = _selection.path.nodes[-1]
	if not _snapshot.nodes[tail].definition.forward:
		return ""
	var next: String = edge.b if edge.a == tail else (edge.a if edge.b == tail else "")
	return next if not next.is_empty() and not next in _selection.path.nodes else ""

# The previous hop may be replaced by another available parallel edge,
# but never modify a confirmed prefix or pinned MANAGE instruction.
func _replacement_for(id: String) -> bool:
	if _selection.is_empty() or _selection.has("managed_edge") or _selection.path.edges.size() <= int(_selection.get("prefix_count",0)) or _selection.path.edges[-1] == id:
		return false
	var edge: Dictionary = _snapshot.edges.get(id,{})
	if edge.is_empty() or not edge.predicted:
		return false
	var nodes: Array = _selection.path.nodes
	return nodes[-1] in [edge.a,edge.b] and nodes[-2] in [edge.a,edge.b]

func _append_hop(id: String) -> void:
	var next := _extension_for(id)
	if not next.is_empty():
		_selection.path.nodes.append(next)
		_selection.path.edges.append(id)

func selection_action(action: String) -> void:
	_clear_choices()
	match action:
		"start":
			var binding: Dictionary = _snapshot.bindings.get(selected_id, {})
			if not binding.is_empty() and _can_start(selected_id) and _selection.is_empty():
				_selection = {"binding": binding.duplicate(true), "path": {"nodes": [binding.target], "edges": []}}
		"build_node":
			if _selection.is_empty() and selection_kind == "node":
				_choose_access(_access_to(selected_id))
		"manage_edge":
			if _selection.is_empty() and selection_kind == "edge":
				_choose_access(_management_access(), selected_id)
		"add_hop":
			if selection_kind == "edge":
				_append_hop(selected_id)
		"undo":
			if not _selection.is_empty() and not _selection.has("managed_edge") and _selection.path.edges.size() > int(_selection.get("prefix_count", 0)):
				_selection.path.edges.pop_back()
				_selection.path.nodes.pop_back()
				selection_kind = "node"
				selected_id = _selection.path.nodes[-1]
				_connection_owner = selected_id
		"submitted":
			if not _selection.is_empty():
				if _selection.has("managed_edge"):
					# Explicit edge management retains its existing operation view.
					_show_history(false)
					_show_activity(true)
					selection_kind = "uplink"
					selected_id = _selection.binding.uplink
				else:
					# Keep the accepted destination and pan; the real chain
					# remains visible in the lower receipt and ACTIVITY.
					selection_kind = "node"
					selected_id = _selection.path.nodes[-1]
					_connection_owner = selected_id
			_selection.clear()
		"clear":
			if not _selection.is_empty() and not _selection.has("managed_edge") and selection_kind == "node":
				selection_kind = "node"
				selected_id = _selection.path.nodes[int(_selection.get("prefix_count",0))]
				_connection_owner = selected_id
			_selection.clear()
	_refresh_selection()
	selection_changed.emit()

# Only retained configuration can be disabled or removed; an uncertain
# mutation must be retried under the same desired action. These are local
# presentation gates, not a substitute for the model's submission checks.
func _can_mutate_final(desired: String) -> bool:
	if _selection.is_empty() or _selection.path.edges.size() <= int(_selection.get("prefix_count", 0)) or not _active_chain(_selection.binding.uplink).is_empty():
		return false
	var edges: Array = _selection.path.edges
	for i in range(edges.size() - 1):
		var prefix: Dictionary = _snapshot.edges[edges[i]]
		if not prefix.configured or not prefix.predicted:
			return false
	var final_edge: Dictionary = _snapshot.edges[edges[-1]]
	if not final_edge.predicted:
		return false
	var op: Dictionary = final_edge.connection.operation
	if not op.is_empty():
		return op.phase in ["QUEUED", "UNCERTAIN"] and op.request.desired == desired
	var record: Dictionary = final_edge.connection.configuration
	return not record.is_empty() and not (record.desired == desired and record.observed == desired)

func command_slots() -> Dictionary:
	var slots := {0: {"caption":"PREV","action":"prev"},1: {"caption":"NEXT","action":"next"},2: {"caption":"SELECT","action":"kind"}}
	if _snapshot.is_empty():
		return slots
	if is_instance_valid(_upload_dialog) and _upload_dialog.visible:
		return {7:{"caption":"CANCEL","action":"cancel_upload"},11:{"caption":"SEND","action":"confirm_upload","preview":_upload_dialog.preview.duplicate(true)}}
	if not _choices.is_empty():
		return {7: {"caption": "CANCEL", "action": "clear_choice", "choices": _choices.duplicate(true)}}
	if selection_kind == "uplink":
		for link in _snapshot.uplinks:
			if link.id == selected_id and _can_start(selected_id) and _selection.is_empty():
				slots[3] = {"caption":"BUILD","action":"start","binding":_snapshot.bindings[selected_id]}
	elif not _extension().is_empty():
		slots[3] = {"caption":"ADD HOP","action":"add_hop","binding":_selection.duplicate(true),"target":selected_id}
	if selection_kind == "bridge" and _selection.is_empty():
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
	if not active.is_empty() and _selection.is_empty():
		slots[3] = {"caption":"CANCEL OP","action":"cancel_chain","target":active.binding.uplink,"id":active.id}
		return slots
	if not _selection.is_empty():
		# Construction navigates through explicit eligible map targets and
		# exact-band rows, not unrelated PREV/NEXT inspection targets.
		slots.erase(0)
		slots.erase(1)
		slots.erase(2)
		if not _selection.has("managed_edge") and _selection.path.edges.size() > int(_selection.get("prefix_count", 0)):
			slots[2] = {"caption":"UNDO","action":"undo","preview":_selection.duplicate(true)}
		slots[7] = {"caption":"CANCEL","action":"clear","preview":_selection.duplicate(true)}
		var managed_confirmed: bool = _selection.has("managed_edge") and _snapshot.edges[_selection.managed_edge].configured
		if not managed_confirmed and _active_chain(_selection.binding.uplink).is_empty() and (_selection.path.edges.size() > int(_selection.get("prefix_count", 0)) or (_selection.path.edges.is_empty() and _selection.binding.uplink != "HF-01")):
			var selected := _selection.duplicate(true)
			selected["desired"] = "ENABLED"
			slots[4] = {"caption":"CONNECT","action":"submit","preview":selected}
		for desired in ["DISABLED", "REMOVE"]:
			if _can_mutate_final(desired):
				var mutation := _selection.duplicate(true)
				mutation["desired"] = desired
				var slot := 5 if desired == "DISABLED" else 6
				slots[slot] = {"caption":"DISCON" if desired == "DISABLED" else "REMOVE","action":"submit","preview":mutation}

	elif selection_kind == "edge":
		if not _access_options.is_empty():
			slots[3] = {"caption":"MANAGE","action":"manage_edge","target":selected_id,"access":_access_options.duplicate(true)}
	elif selection_kind == "node" and selected_id != "MERIDIAN":
		var node: Dictionary = _snapshot.nodes[selected_id]
		slots[6] = {"caption":"OPEN","action":"open_node","target":selected_id}
		if not _access_options.is_empty():
			slots[3] = {"caption":"BUILD","action":"build_node","target":selected_id,"access":_access_options.duplicate(true)}
		if node.can_verify:
			slots[5 if not _access_options.is_empty() else 3] = {"caption":"TEST","action":"verify","target":selected_id}
		if node.can_query:
			slots[4] = {"caption":"QUERY","action":"query","target":selected_id}
		if not _upload_preview.is_empty():
			slots[10] = {"caption":"UPLOAD","action":"open_upload","target":selected_id,"preview":_upload_preview.duplicate(true)}
	return slots

func show_result(result: Dictionary) -> void:
	_result.text = result.message
	_result.visible = not _result.text.is_empty()
	_receipt_scope.visible = _result.visible
	# Capture the context at receipt time, not the next selected object.
	# Acceptance is only a local command response, never a remote ACK.
	var scope := selected_id
	# Managed submission may move inspection to its uplink; use the
	# actual accepted chain identity to recover the original destination.
	if result.get("chain_id",0)>0:
		for chain in _snapshot.get("chains",[]):
			if chain.id==result.chain_id:
				scope = chain.path.nodes[-1]
				break
	_receipt_scope.text = ("ACCEPTED" if result.accepted else "REJECTED")+" / "+scope if _result.visible else ""
	_result.add_theme_color_override("font_color",Palettes.color(palette_id,"accent" if result.accepted else "warning"))
	_receipt_scroll.scroll_vertical = 0
	if _result.visible:
		_reveal_command_response.call_deferred()

func _reveal_command_response() -> void:
	# Reveal the response heading after the native layout settles. This
	# is command-driven only; telemetry must never steal manual scroll.
	if is_inside_tree() and _receipt_scope.visible:
		_receipt_scroll.ensure_control_visible(_receipt_scope)
