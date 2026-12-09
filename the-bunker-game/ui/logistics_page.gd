extends Control
## Observed service traffic schematic and shared logistics presentation helpers.
## ServiceCenterPage implements the separate live service instrument.
signal facility_requested(destination: String)
const Palettes = preload("res://ui/palettes.gd")
const TrafficModel = preload("res://simulation/logistics/logistics_system.gd")
const CommandButton = preload("res://ui/command_button.gd")
const Profiler = preload("res://simulation/debug/simulation_profiler.gd")
const LogisticsResources = preload("res://ui/presentation_resources.gd")
var logistics_resources: LogisticsResources
# Resolve at draw time; do not retain a stopped capture.
var draw_profiler_source: Callable
const FACILITIES := {
	"logistics_reclamation": "RECLAMATION CENTER",
	"logistics_warehouse": "WAREHOUSE",
	"logistics_service": "SERVICE CENTER"
}
const ORDER := ["logistics_reclamation", "logistics_warehouse", "logistics_service"]
const DESCRIPTIONS := {
	"logistics_reclamation": ["Receives returned material and strategic reserve feed.", "Processes usable stock for the warehouse."],
	"logistics_warehouse": ["Stores operational supplies and replacement assemblies.", "Dispatches supplies through the service center."],
	"logistics_service": ["Coordinates shared inspection and physical maintenance.", "Houses, maintains and dispatches service units."]
}
const CANVAS := Vector2(960, 440)
# Keep the overview header independent of the height-fitted schematic.
const OVERVIEW_HEADER_HEIGHT := 38.0
# Station-facing guideways and registers share a single authored boundary.
const STATION_BOUNDARY_Y := 356.0
const FACILITY_RECTS := [Rect2(12, 112, 280, 178), Rect2(340, 112, 280, 178), Rect2(668, 112, 280, 178)]
const FACILITY_HEADER_HEIGHT := 24.0
const ART_SIZE := Vector2(156, 80)
# White/alpha SVG textures, palette tinted and aspect fitted. Fixed filenames
# are the drop-in asset contract; no runtime SVG parsing or file discovery.
const ART := [
	preload("res://assets/illustrations/logistics_reclamation.svg"),
	preload("res://assets/illustrations/logistics_warehouse.svg"),
	preload("res://assets/illustrations/logistics_service.svg")
]
# Directed centerlines are shared by retained tracks and moving glyphs.
# 0 = cargo carrier, 1 = legacy floor cart, 2 = drone, 3 = abstract material.
# Keep the six original index identities; add reverse paths without drawing
# a second track over a shared bidirectional emergency guideway.
const ROUTE_POINTS := [
	[Vector2(385, 56), Vector2(122, 56), Vector2(110, 68), Vector2(110, 112)],
	[Vector2(292, 211), Vector2(340, 211)],
	[Vector2(620, 211), Vector2(668, 211)],
	[Vector2(158, STATION_BOUNDARY_Y), Vector2(158, 290)],
	[Vector2(746, 290), Vector2(746, STATION_BOUNDARY_Y)],
	[Vector2(854, STATION_BOUNDARY_Y), Vector2(854, 290)],
	[Vector2(668, 252), Vector2(620, 252)],
	[Vector2(668, 164), Vector2(620, 164)],
	[Vector2(620, 164), Vector2(668, 164)],
	[Vector2(820, 112), Vector2(820, 68), Vector2(808, 56), Vector2(575, 56)],
	[Vector2(575, 56), Vector2(808, 56), Vector2(820, 68), Vector2(820, 112)],
	[Vector2(740, 112), Vector2(740, 87), Vector2(728, 75), Vector2(575, 75)],
	[Vector2(220, 112), Vector2(220, 87), Vector2(232, 75), Vector2(385, 75)]
]
const ROUTE_KINDS := [3, 0, 0, 2, 2, 2, 0, 2, 2, 2, 2, 3, 3]
const STRATEGIC_FEED_ROUTE := 0
const STOCK_ROUTE := 1
const MAT_SUPPLY_ROUTE := 2
const SCRAP_ROUTE := 3
const SERVICE_OUT_ROUTE := 4
const SERVICE_RETURN_ROUTE := 5
const MAT_RETURN_ROUTE := 6
const RACK_OUT_ROUTE := 7
const RACK_RETURN_ROUTE := 8
const DEPOT_OUT_ROUTE := 9
const DEPOT_RETURN_ROUTE := 10
const USABLE_DIVERSION_ROUTE := 11
const SCRAP_DIVERSION_ROUTE := 12
const SHARED_REVERSE_ROUTES := [RACK_RETURN_ROUTE, DEPOT_RETURN_ROUTE]
const LIVE_DRONE_ROUTES := [SERVICE_OUT_ROUTE, SERVICE_RETURN_ROUTE, SCRAP_ROUTE, RACK_OUT_ROUTE, RACK_RETURN_ROUTE, DEPOT_OUT_ROUTE, DEPOT_RETURN_ROUTE]
const LIVE_ROUTE_KEYS := ["OUT", "RETURN", "SCRAP", "RACK_OUT", "RACK_RETURN", "DEPOT_OUT", "DEPOT_RETURN"]
# Visual timing only: longer routes travel faster, but take longer overall.
const PREVIEW_BASE_TRAVEL := 0.65
const PREVIEW_LONG_ROUTE_SPEED := 75.0
const PREVIEW_DISPATCH_SECONDS := 0.32
const PREVIEW_ACCEPT_SECONDS := 0.48
const PREVIEW_IDLE_SECONDS := 1.2
const PREVIEW_IDLE_VARIATION := 0.25
const PREVIEW_STAGGER_SECONDS := 0.37
const GLYPH_MARGIN := 7.0
const RAIL_HALF_WIDTH := 5.0
const GUIDEWAY_HALF_WIDTH := 4.0
const HIGHLIGHT_OFFSET := 1.0
const HIGHLIGHT_OPACITY := 0.85
const DEPOT_RECT := Rect2(385, 48, 190, 32)
const SUMMARY_RECTS := [Rect2(522, 1, 156, 34), Rect2(684, 1, 157, 34), Rect2(847, 1, 103, 34)]
const ACTIVITY_RECT := Rect2(12, STATION_BOUNDARY_Y, 936, 78)
const ACTIVITY_COLUMNS := [Rect2(12, STATION_BOUNDARY_Y, 312, 78), Rect2(324, STATION_BOUNDARY_Y, 312, 78), Rect2(636, STATION_BOUNDARY_Y, 312, 78)]
const REGISTER_FIRST_ROW := 34.0
const REGISTER_ROW_STEP := 12.0
const UNKNOWN := "—"
var palette_id: String
var instrument: String
var facility_buttons: Dictionary = {}
var _font: Font
var _scale := 1.0
var _offset := Vector2.ZERO
var preview_activity := false
var _activity_layer: Node2D
var _paths: Array[TransportPath] = []
var _tracks: Array = []
var _art_rects: Array = []
var _header_layer: Node2D
var _body_layer: Node2D
var _header_key: Array = []
var _glyphs: Array[TransportGlyph] = []
var _endpoint_glows: Array[EndpointGlow] = []
var _route_highlights: Array[RouteHighlight] = []
var _preview_seconds := 0.0
var _traffic: Dictionary = {}
var _live_layer: Node2D
var _live_glyphs: Array[TransportGlyph] = []
var _live_highlights: Array[RouteHighlight] = []
var _live_register: ServiceRegister
var _overview_stock_layer: Node2D
var _overview_stock_glyph: TransportGlyph
var _overview_stock_highlight: RouteHighlight
var _overview_stock_glow: EndpointGlow
var _extra_effect_layer: Node2D
var _extra_effects: Dictionary = {}

func _init(palette: String = "amber", destination: String = "logistics", preview: bool = false) -> void:
	palette_id = palette
	instrument = destination
	preview_activity = preview and destination == "logistics"
	_font = Palettes.technical_font()
	custom_minimum_size = Vector2(0, 0)
	mouse_filter = Control.MOUSE_FILTER_PASS
	clip_contents = true

func _ready() -> void:
	set_process(false)
	if instrument == "logistics":
		if logistics_resources == null:
			logistics_resources = LogisticsResources.new()
		_prepare_infrastructure()
		# Preserve header -> body -> controls -> live overlay order.
		_header_layer = _new_overview_layer("Header", "header")
		_body_layer = _new_overview_layer("Infrastructure", "body")
		for index in range(ORDER.size()):
			var destination: String = ORDER[index]
			var button := CommandButton.new()
			button.name = destination
			button.focus_mode = Control.FOCUS_NONE
			button.set_command_binding([instrument, destination])
			button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			for style in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
				button.add_theme_stylebox_override(style, _facility_style(style == "normal"))
			button.command_pressed.connect(func() -> void: facility_requested.emit(destination))
			add_child(button)
			facility_buttons[destination] = button
		_live_register = ServiceRegister.new()
		_live_register.font = _font
		_live_register.ink = _color("text_bright")
		_live_register.muted = _color("muted")
		add_child(_live_register)
		visibility_changed.connect(_sync_preview)
	resized.connect(_layout)
	_layout()
	_sync_preview()

func _new_overview_layer(layer_name: String, region: String) -> Node2D:
	var layer := Node2D.new()
	layer.name = layer_name
	add_child(layer)
	layer.draw.connect(_draw_overview_region.bind(region, layer))
	return layer

# Fixed authored geometry is palette/layout independent, with a bounded
# lifetime owned by the controller. Paths are read-only after construction;
# per-page arrays, controls and animated nodes never share mutable state.
func _prepare_infrastructure() -> void:
	if logistics_resources.logistics_geometry.is_empty():
		var paths: Array[TransportPath] = []
		var tracks: Array = []
		var art_rects: Array = []
		for index in range(ROUTE_POINTS.size()):
			var path := TransportPath.new(PackedVector2Array(ROUTE_POINTS[index]))
			paths.append(path)
			var guideway: bool = ROUTE_KINDS[index] != 0
			var half_width := GUIDEWAY_HALF_WIDTH if guideway else RAIL_HALF_WIDTH
			var edge := half_width + HIGHLIGHT_OFFSET
			var track := {
				"left": offset_rail(path.points, -half_width),
				"right": offset_rail(path.points, half_width),
				"marks": route_marks(path.points, half_width - 0.5 if guideway else half_width, 11.0 if guideway else 13.0, 3.0 if guideway else 0.0),
				"highlight_left": offset_rail(path.points, -edge),
				"highlight_right": offset_rail(path.points, edge),
				"dashes": route_dashes(path.points, 6.0, 4.0),
				"ports": route_ports(path.points, half_width + 2.0)
			}
			track.make_read_only()
			tracks.append(track)
		for index in range(ART.size()):
			art_rects.append(facility_art_rect(FACILITY_RECTS[index], ART[index].get_size()))
		paths.make_read_only()
		tracks.make_read_only()
		art_rects.make_read_only()
		var geometry := {"paths": paths, "tracks": tracks, "art_rects": art_rects}
		geometry.make_read_only()
		logistics_resources.logistics_geometry = geometry
	_paths.assign(logistics_resources.logistics_geometry.paths)
	_tracks = logistics_resources.logistics_geometry.tracks
	_art_rects = logistics_resources.logistics_geometry.art_rects

func _facility_style(normal: bool) -> StyleBoxFlat:
	var key := [palette_id, normal]
	if not logistics_resources.logistics_hit_styles.has(key):
		var box := StyleBoxFlat.new()
		box.draw_center = false
		box.border_color = _color("accent")
		box.set_border_width_all(0 if normal else 2)
		logistics_resources.logistics_hit_styles[key] = box
	return logistics_resources.logistics_hit_styles[key]

static func overview_chrome_scale(width: float) -> float:
	return minf(1.0, width / CANVAS.x)

static func overview_right_shift(width: float) -> float:
	return maxf(0.0, width - CANVAS.x)

static func overview_summary_rect(index: int, width: float) -> Rect2:
	var rect: Rect2 = SUMMARY_RECTS[index]
	rect.position.x += overview_right_shift(width)
	return rect

func _layout() -> void:
	if instrument == "logistics":
		var chrome := overview_chrome_scale(size.x)
		var header_pixels := OVERVIEW_HEADER_HEIGHT * chrome
		var body_height := CANVAS.y - OVERVIEW_HEADER_HEIGHT
		var available := maxf(0.0, size.y - header_pixels)
		_scale = maxf(0.001, minf(size.x / CANVAS.x, available / body_height))
		_offset = Vector2((size.x - CANVAS.x * _scale) * 0.5,
			header_pixels + (available - body_height * _scale) * 0.5 - OVERVIEW_HEADER_HEIGHT * _scale)
	else:
		_scale = maxf(0.001, minf(size.x / CANVAS.x, size.y / CANVAS.y))
		_offset = (size - CANVAS * _scale) * 0.5
	for layer in [_body_layer, _activity_layer, _live_layer, _overview_stock_layer, _extra_effect_layer, _live_register]:
		if is_instance_valid(layer):
			_set_layer_transform(layer, _offset, _scale)
	for index in range(ORDER.size()):
		if facility_buttons.has(ORDER[index]):
			var button: Button = facility_buttons[ORDER[index]]
			var rect: Rect2 = FACILITY_RECTS[index]
			var next_position := _offset + rect.position * _scale
			var next_size := rect.size * _scale
			if button.position != next_position:
				button.position = next_position
			if button.size != next_size:
				button.size = next_size
	if instrument == "logistics":
		_sync_chrome()
	else:
		queue_redraw()

func _set_layer_transform(layer: Node2D, at: Vector2, factor: float) -> void:
	if layer.position != at:
		layer.position = at
	if layer.scale != Vector2.ONE * factor:
		layer.scale = Vector2.ONE * factor

# Width determines the logical right edge; height only fits the body.
# Retain logical draw commands for equivalent layout and transform changes.
func _sync_chrome() -> void:
	if not is_instance_valid(_header_layer):
		return
	var factor := overview_chrome_scale(size.x)
	var visible_now := factor > 0.0
	_header_layer.visible = visible_now
	if not visible_now:
		return
	_set_layer_transform(_header_layer, Vector2.ZERO, factor)
	var right_shift := overview_right_shift(size.x)
	var next_header: Array = [right_shift, preview_activity, _header_readings()]
	if next_header != _header_key:
		_header_key = next_header
		_header_layer.queue_redraw()

func _color(role: String) -> Color:
	return Palettes.color(palette_id, role)

# Retain the inherited virtual helpers for ServiceCenterPage. Its ordered
# command collector overrides _caption and _frame; _center and _right must
# still dispatch through that override, not the overview-only paint path.
func _caption(at: Vector2, value: String, pixels: int = 14, role: String = "text") -> void:
	draw_string(_font, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, _color(role))

func _center(at: Vector2, value: String, pixels: int = 14, role: String = "text") -> void:
	var width := _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	_caption(at - Vector2(width * 0.5, 0), value, pixels, role)

func _right(at: Vector2, value: String, pixels: int = 14, role: String = "text") -> void:
	var width := _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	_caption(at - Vector2(width, 0), value, pixels, role)

func _frame(rect: Rect2, role: String = "border") -> void:
	draw_rect(rect, _color("panel"))
	draw_rect(rect, _color(role), false, 1.0)

func _paint_caption(target: CanvasItem, at: Vector2, value: String, pixels: int = 14, role: String = "text") -> void:
	target.draw_string(_font, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, _color(role))

func _paint_center(target: CanvasItem, at: Vector2, value: String, pixels: int = 14, role: String = "text") -> void:
	var width := _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	_paint_caption(target, at - Vector2(width * 0.5, 0), value, pixels, role)

func _paint_right(target: CanvasItem, at: Vector2, value: String, pixels: int = 14, role: String = "text") -> void:
	var width := _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	_paint_caption(target, at - Vector2(width, 0), value, pixels, role)

func _paint_frame(target: CanvasItem, rect: Rect2, role: String = "border") -> void:
	target.draw_rect(rect, _color("panel"))
	target.draw_rect(rect, _color(role), false, 1.0)

# Offset a continuous centerline equally to either side. Use a miter at bends
# so the rails meet instead of drawing disconnected, one-sided segments.
static func offset_rail(points: PackedVector2Array, distance: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	for i in range(points.size()):
		var before := (points[i] - points[i - 1]).normalized().orthogonal() if i > 0 else (points[1] - points[0]).normalized().orthogonal()
		var after := (points[i + 1] - points[i]).normalized().orthogonal() if i < points.size() - 1 else before
		var miter := (before + after).normalized()
		var projection := miter.dot(after)
		result.append(points[i] + (miter * (distance / projection) if absf(projection) > 0.001 else after * distance))
	return result

# Generate pairs of endpoints for a single multiline draw. Leave the bends
# and endpoints clear; use perpendicular cross-ties or diagonal lane hatching.
static func route_marks(points: PackedVector2Array, half_width: float, pitch: float, slant: float) -> PackedVector2Array:
	var marks := PackedVector2Array()
	for i in range(points.size() - 1):
		var start := points[i]
		var segment := points[i + 1] - start
		var length := segment.length()
		var tangent := segment.normalized()
		var normal := tangent.orthogonal()
		var margin := 5.0 + absf(slant)
		var distance := margin
		while distance <= length - margin:
			var center := start + tangent * distance
			marks.append(center - normal * half_width - tangent * slant)
			marks.append(center + normal * half_width + tangent * slant)
			distance += pitch
	return marks

# Paired segments, prepared once with the other immutable geometry.
static func route_dashes(points: PackedVector2Array, dash: float, gap: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	for i in range(points.size() - 1):
		var length := points[i].distance_to(points[i + 1])
		var direction := (points[i + 1] - points[i]).normalized()
		var at := 0.0
		while at < length:
			result.append(points[i] + direction * at)
			result.append(points[i] + direction * minf(length, at + dash))
			at += dash + gap
	return result

static func route_ports(points: PackedVector2Array, half_width: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	for i in [0, points.size() - 1]:
		var neighbor: int = 1 if i == 0 else i - 1
		var normal := (points[neighbor] - points[i]).normalized().orthogonal()
		result.append(points[i] - normal * half_width)
		result.append(points[i] + normal * half_width)
	return result

func _draw_route(target: CanvasItem, index: int) -> void:
	if index in SHARED_REVERSE_ROUTES:
		return
	var kind: int = ROUTE_KINDS[index]
	var track: Dictionary = _tracks[index]
	var points := _paths[index].points
	var muted := _color("muted")
	var border := _color("border_bright")
	if kind == 3:
		# Abstract flow is a single broken trace, not a physical vehicle rail.
		target.draw_multiline(track.dashes, muted, 1.0, true)
	elif kind == 2:
		# A recessed narrow guideway with a broken center reference and
		# continuous fine edges, rather than dense diagonal hatching.
		target.draw_polyline(points, _color("panel_alt"), 8.0, true)
		target.draw_polyline(track.left, muted, 1.0, true)
		target.draw_polyline(track.right, muted, 1.0, true)
		target.draw_multiline(track.dashes, muted, 1.0, true)
	else:
		# Paired overhead rails with recessed web and restrained sleepers.
		target.draw_polyline(points, muted, 13.0, true)
		target.draw_polyline(points, _color("background"), 11.0, true)
		target.draw_multiline(track.marks, border, 2.0, true)
		target.draw_polyline(track.left, border, 1.5, true)
		target.draw_polyline(track.right, border, 1.5, true)
		target.draw_multiline(track.ports, border, 3.0, true)
	target.draw_multiline(track.ports, muted if kind == 3 or kind == 2 else border, 1.0, true)

static func fitted_art(available: Rect2, source_size: Vector2) -> Rect2:
	var factor := minf(available.size.x / source_size.x, available.size.y / source_size.y)
	var extent := source_size * factor
	return Rect2(available.get_center() - extent * 0.5, extent)

static func facility_art_rect(rect: Rect2, source_size: Vector2 = ART_SIZE) -> Rect2:
	return fitted_art(Rect2(rect.position + Vector2(10, FACILITY_HEADER_HEIGHT + 5), rect.size - Vector2(20, FACILITY_HEADER_HEIGHT + 33)), source_size)

func _draw_facility_art(target: CanvasItem, index: int) -> void:
	target.draw_texture_rect(ART[index], _art_rects[index], false, _color("text_bright"))

func _build_activity_layer() -> void:
	_activity_layer = Node2D.new()
	_activity_layer.name = "TransportEffects"
	add_child(_activity_layer)
	_activity_layer.position = _offset
	_activity_layer.scale = Vector2.ONE * _scale
	for index in range(_paths.size()):
		var highlight := RouteHighlight.new()
		highlight.left = _tracks[index].highlight_left
		highlight.right = _tracks[index].highlight_right
		highlight.abstract_dashes = _tracks[index].dashes if ROUTE_KINDS[index] == 3 else PackedVector2Array()
		highlight.ink = _color("accent")
		highlight.hide()
		_activity_layer.add_child(highlight)
		# Keep every route highlight behind every moving carrier and halo.
		_activity_layer.move_child(highlight, index)
		_route_highlights.append(highlight)
		var glow := EndpointGlow.new()
		glow.ink = _color("accent")
		glow.hide()
		_activity_layer.add_child(glow)
		_endpoint_glows.append(glow)
		var glyph := TransportGlyph.new()
		glyph.kind = ROUTE_KINDS[index]
		glyph.ink = _color("accent") if glyph.kind == 2 else _color("text_bright")
		glyph.background = _color("background")
		_activity_layer.add_child(glyph)
		_glyphs.append(glyph)

func set_preview_activity(enabled: bool) -> void:
	var next := enabled and instrument == "logistics"
	if preview_activity == next:
		return
	preview_activity = next
	_preview_seconds = 0.0
	_sync_preview()
	_sync_chrome()

func _sync_preview() -> void:
	var visible_now := is_visible_in_tree()
	if not visible_now:
		for button in facility_buttons.values():
			button.cancel_command_press()
	var active := preview_activity and visible_now and not _paths.is_empty()
	# Normal gameplay never allocates demo-only CanvasItems. On explicit
	# activation create the bounded pool once, then retain it for this page.
	if active and not is_instance_valid(_activity_layer):
		_build_activity_layer()
	set_process(active)
	if is_instance_valid(_activity_layer):
		_activity_layer.visible = active
	if active:
		_place_preview_glyphs()
	_sync_live_traffic()

func _process(delta: float) -> void:
	if not preview_activity or not is_visible_in_tree():
		_sync_preview()
		return
	_preview_seconds += delta
	_place_preview_glyphs()

func _place_preview_glyphs() -> void:
	# One retained carrier, endpoint glow and edge highlight per route. No
	# per-transfer allocation or redraw; only transforms, opacity and visibility.
	for index in range(_paths.size()):
		var path := _paths[index]
		var glyph := _glyphs[index]
		var glow := _endpoint_glows[index]
		var highlight := _route_highlights[index]
		var elapsed := _preview_seconds - float(index) * PREVIEW_STAGGER_SECONDS
		if elapsed < 0.0:
			glyph.hide()
			glow.hide()
			highlight.set_strength(0.0)
			continue
		var cycle := PREVIEW_DISPATCH_SECONDS + path.preview_travel_seconds + PREVIEW_ACCEPT_SECONDS + preview_idle_seconds(index)
		var phase := fposmod(elapsed, cycle)
		if phase < PREVIEW_DISPATCH_SECONDS:
			var progress := phase / PREVIEW_DISPATCH_SECONDS
			path.place(glyph, GLYPH_MARGIN)
			glyph.modulate.a = progress
			glyph.show()
			glow.present(path.points[0], sin(progress * PI), 0.8 + progress * 0.3)
			highlight.set_strength(progress * HIGHLIGHT_OPACITY)
		elif phase < PREVIEW_DISPATCH_SECONDS + path.preview_travel_seconds:
			var progress := (phase - PREVIEW_DISPATCH_SECONDS) / path.preview_travel_seconds
			path.place(glyph, lerpf(GLYPH_MARGIN, path.length - GLYPH_MARGIN, progress))
			glyph.modulate.a = 1.0
			glyph.show()
			glow.hide()
			highlight.set_strength(HIGHLIGHT_OPACITY)
		elif phase < PREVIEW_DISPATCH_SECONDS + path.preview_travel_seconds + PREVIEW_ACCEPT_SECONDS:
			var progress := (phase - PREVIEW_DISPATCH_SECONDS - path.preview_travel_seconds) / PREVIEW_ACCEPT_SECONDS
			path.place(glyph, path.length - GLYPH_MARGIN)
			glyph.modulate.a = maxf(0.0, 1.0 - progress * 2.0)
			glyph.visible = progress < 0.5
			glow.present(path.points[path.points.size() - 1], 1.0 - progress, 0.85 + progress * 0.35)
			highlight.set_strength((1.0 - progress) * HIGHLIGHT_OPACITY)
		else:
			glyph.hide()
			glow.hide()
			highlight.set_strength(0.0)

# Live traffic is updated only at coherent station publications. No
# wall-clock extrapolation, per-frame polling, or repeating demo movement.
func refresh_traffic(reading: Dictionary) -> void:
	if instrument != "logistics" or reading == _traffic:
		return
	_traffic = reading.duplicate(true)
	_sync_live_traffic()
	_sync_chrome()

func _build_live_layer() -> void:
	_live_layer = Node2D.new()
	_live_layer.name = "ObservedServiceTraffic"
	add_child(_live_layer)
	_live_layer.position = _offset
	_live_layer.scale = Vector2.ONE * _scale
	for route in LIVE_DRONE_ROUTES:
		var highlight := RouteHighlight.new()
		highlight.left = _tracks[route].highlight_left
		highlight.right = _tracks[route].highlight_right
		highlight.ink = _color("accent")
		highlight.hide()
		_live_layer.add_child(highlight)
		_live_highlights.append(highlight)
	# At most one explicit travel assignment per repair slot. Preserve
	# identity across outbound/return, and reuse the pool after arrival.
	for slot in range(TrafficModel.SLOT_COUNT):
		var glyph := TransportGlyph.new()
		glyph.kind = 2
		glyph.ink = _color("accent")
		glyph.recovery_ink = _color("muted")
		glyph.background = _color("background")
		glyph.hide()
		_live_layer.add_child(glyph)
		_live_glyphs.append(glyph)

func _traffic_count(bay_id: String, field: String) -> String:
	var bays: Dictionary = _traffic.get("bays", {})
	var bay: Dictionary = bays.get(bay_id, {})
	return "%02d" % int(bay[field]) if bay.get("available", false) and bay.has(field) else UNKNOWN

static func _capacity_caption(reading: Dictionary, field: String, capacity: String) -> String:
	return "%d / %d U" % [reading[field], reading[capacity]] if reading.has(field) and reading.has(capacity) else UNKNOWN

static func _facility_caption(reading: Dictionary) -> String:
	if int(reading.get("reported", 0)) == 0:
		return "NO TELEMETRY"
	return "%02d / %02d (%d)" % [reading.active, reading.reported, reading.total]

static func _carrier_caption(reading: Dictionary) -> String:
	if not reading.get("reporting", false):
		return UNKNOWN
	var phase: String = reading.get("phase", "IDLE")
	var caption: String = {"IN TRANSIT": "TRANSIT", "WAIT RECEIPT": "WAIT", "RECEIVING": "RECEIVING", "RECEIPT PAUSED": "PAUSED"}.get(phase, phase)
	return "%s / %d U" % [caption, int(reading.units)] if reading.has("units") else caption

func _sync_live_traffic() -> void:
	if instrument != "logistics" or not is_instance_valid(_live_register):
		return
	var observed := is_visible_in_tree() and not preview_activity
	_sync_overview_stock_transfer(observed)
	_sync_extra_effects(observed)
	var unknown_pair := UNKNOWN + " / " + UNKNOWN
	var values: Array[String] = [unknown_pair, unknown_pair, UNKNOWN, unknown_pair]
	var recovery: Array[String] = [UNKNOWN, UNKNOWN, UNKNOWN, UNKNOWN]
	var distribution: Array[String] = [UNKNOWN, UNKNOWN, UNKNOWN, UNKNOWN]
	var facilities: Array[String] = ["NO TELEMETRY", "NO TELEMETRY", "NO TELEMETRY"]
	if observed:
		values[0] = _traffic_count(TrafficModel.INSPECTION_BAY, "away") + " / " + _traffic_count(TrafficModel.REPAIR_BAY, "away")
		values[1] = _traffic_count(TrafficModel.INSPECTION_BAY, "due_back") + " / " + _traffic_count(TrafficModel.REPAIR_BAY, "due_back")
		var eta := int(_traffic.get("next_return", -1))
		if eta >= 0:
			values[2] = "%02d:%02d" % [floori(float(eta) / 60.0), eta % 60]
		values[3] = _traffic_count(TrafficModel.INSPECTION_BAY, "docked") + " / " + _traffic_count(TrafficModel.REPAIR_BAY, "docked")
		var plant: Dictionary = _traffic.get("recovery", {})
		var warehouse: Dictionary = _traffic.get("distribution", {})
		var scrap: Dictionary = _traffic.get("scrap_returns", {})
		recovery[0] = _capacity_caption(plant, "raw", "raw_capacity")
		recovery[1] = _capacity_caption(plant, "finished", "finished_capacity")
		if int(plant.get("process_reported", 0)) > 0:
			recovery[2] = "%02d / %02d" % [plant.processing, plant.process_reported]
		if scrap.get("reporting", false):
			var carried := 0
			for row in scrap.get("rows", []):
				carried += int(row.carried)
			recovery[3] = "%02d U" % carried
		distribution[0] = _carrier_caption(_traffic.get("stock_transfer", {}))
		distribution[1] = _carrier_caption(_traffic.get("supply_transfer", {}))
		distribution[2] = _carrier_caption(_traffic.get("return_transfer", {}))
		if warehouse.has("demand"):
			distribution[3] = "%02d U" % int(warehouse.demand)
		facilities[0] = _facility_caption(plant)
		facilities[1] = _facility_caption(warehouse)
		var bays: Dictionary = _traffic.get("bays", {})
		var reporting_bays := int(bays.get(TrafficModel.INSPECTION_BAY, {}).get("available", false)) + int(bays.get(TrafficModel.REPAIR_BAY, {}).get("available", false))
		var mat_reporting: bool = _traffic.get("mat_reporting", false)
		if reporting_bays > 0 or mat_reporting:
			facilities[2] = "%d/2 BAYS / %s" % [reporting_bays, "MAT" if mat_reporting else "MAT —"]
	_live_register.set_values(values, recovery, distribution, facilities)
	var travel: Array = _traffic.get("travel", [])
	var active := observed and not travel.is_empty()
	if active and not is_instance_valid(_live_layer):
		_build_live_layer()
	if not is_instance_valid(_live_layer):
		return
	_live_layer.visible = active
	if not active:
		return
	# Track the desired visible slots and lanes without hiding and showing
	# unchanged carriers on each publication.
	var active_slots := 0
	var active_routes := 0
	for record in travel:
		var lane := LIVE_ROUTE_KEYS.find(record.route)
		if lane < 0:
			continue
		var slot := int(record.slot)
		var path := _paths[LIVE_DRONE_ROUTES[lane]]
		var glyph := _live_glyphs[slot]
		glyph.set_cargo(bool(record.get("cargo", false)))
		glyph.set_recovery(bool(record.recovery))
		var margin := 12.0 if glyph.recovery else GLYPH_MARGIN
		path.place(glyph, lerpf(margin, path.length - margin, float(record.progress)))
		active_slots |= 1 << slot
		active_routes |= 1 << lane
	for slot in range(_live_glyphs.size()):
		var visible_now := (active_slots & (1 << slot)) != 0
		if _live_glyphs[slot].visible != visible_now:
			_live_glyphs[slot].visible = visible_now
	for lane in range(_live_highlights.size()):
		_live_highlights[lane].set_strength(HIGHLIGHT_OPACITY if (active_routes & (1 << lane)) != 0 else 0.0)

# One retained carrier and route highlight, independent of the service pool.
# Only reported consignment progress places the glyph. No wall-clock motion.
func _build_overview_stock_layer() -> void:
	_overview_stock_layer = Node2D.new()
	_overview_stock_layer.name = "ObservedStockTransfer"
	add_child(_overview_stock_layer)
	_set_layer_transform(_overview_stock_layer, _offset, _scale)
	_overview_stock_highlight = RouteHighlight.new()
	_overview_stock_highlight.left = _tracks[STOCK_ROUTE].highlight_left
	_overview_stock_highlight.right = _tracks[STOCK_ROUTE].highlight_right
	_overview_stock_highlight.ink = _color("accent")
	_overview_stock_layer.add_child(_overview_stock_highlight)
	_overview_stock_glow = EndpointGlow.new()
	_overview_stock_glow.ink = _color("accent")
	_overview_stock_layer.add_child(_overview_stock_glow)
	_overview_stock_glyph = TransportGlyph.new()
	_overview_stock_glyph.kind = 0
	_overview_stock_glyph.ink = _color("text_bright")
	_overview_stock_glyph.background = _color("background")
	_overview_stock_layer.add_child(_overview_stock_glyph)

func _sync_overview_stock_transfer(observed: bool) -> void:
	var reading: Dictionary = _traffic.get("stock_transfer", {})
	var phase: String = reading.get("phase", "")
	var active: bool = observed and reading.get("reporting", false) and phase in ["IN TRANSIT", "WAIT RECEIPT", "RECEIVING", "RECEIPT PAUSED"]
	if active and not is_instance_valid(_overview_stock_layer):
		_build_overview_stock_layer()
	if not is_instance_valid(_overview_stock_layer):
		return
	_overview_stock_layer.visible = active
	if not active:
		return
	var path := _paths[STOCK_ROUTE]
	var progress := clampf(float(reading.get("progress", 0.0)), 0.0, 1.0)
	path.place(_overview_stock_glyph, lerpf(GLYPH_MARGIN, path.length - GLYPH_MARGIN, progress))
	# Highlight actual transport or receiving work, not rail health.
	_overview_stock_highlight.set_strength(HIGHLIGHT_OPACITY if phase in ["IN TRANSIT", "RECEIVING"] else 0.0)
	_overview_stock_glyph.modulate.a = 0.65 if phase in ["WAIT RECEIPT", "RECEIPT PAUSED"] else 1.0
	if phase == "RECEIVING":
		_overview_stock_glow.present(path.points[-1], 0.7, 0.8)
	elif phase == "IN TRANSIT" and progress == 0.0:
		_overview_stock_glow.present(path.points[0], 0.7, 0.8)
	else:
		_overview_stock_glow.hide()

# Bounded independent effect nodes, allocated only when a reported transfer
# first needs them. Same retained glyph/edge/endpoint primitives as stock.
func _extra_effect(route: int) -> Dictionary:
	if _extra_effects.has(route):
		return _extra_effects[route]
	if not is_instance_valid(_extra_effect_layer):
		_extra_effect_layer = Node2D.new()
		_extra_effect_layer.name = "ObservedMaterialTraffic"
		add_child(_extra_effect_layer)
		_set_layer_transform(_extra_effect_layer, _offset, _scale)
	var root := Node2D.new()
	_extra_effect_layer.add_child(root)
	var highlight := RouteHighlight.new()
	highlight.left = _tracks[route].highlight_left
	highlight.right = _tracks[route].highlight_right
	highlight.abstract_dashes = _tracks[route].dashes if ROUTE_KINDS[route] == 3 else PackedVector2Array()
	highlight.ink = _color("accent")
	root.add_child(highlight)
	var glow := EndpointGlow.new()
	glow.ink = _color("accent")
	root.add_child(glow)
	var glyph := TransportGlyph.new()
	glyph.kind = ROUTE_KINDS[route]
	glyph.background = _color("background")
	glyph.ink = _color("text_bright")
	root.add_child(glyph)
	var entry := {"root": root, "glyph": glyph, "highlight": highlight, "glow": glow}
	_extra_effects[route] = entry
	return entry

func _sync_extra_effects(observed: bool) -> void:
	if not observed:
		if is_instance_valid(_extra_effect_layer):
			_extra_effect_layer.hide()
		return
	var routes := {MAT_SUPPLY_ROUTE: _traffic.get("supply_transfer", {}), MAT_RETURN_ROUTE: _traffic.get("return_transfer", {})}
	for route in routes:
		var reading: Dictionary = routes[route]
		var phase: String = reading.get("phase", "")
		var active: bool = reading.get("reporting", false) and phase in ["IN TRANSIT", "RECEIVING", "WAIT RECEIPT", "RECEIPT PAUSED"]
		if not active:
			if _extra_effects.has(route):
				_extra_effects[route].root.hide()
			continue
		var entry := _extra_effect(route)
		entry.root.show()
		var path := _paths[route]
		var progress := clampf(float(reading.get("progress", 0.0)), 0.0, 1.0)
		path.place(entry.glyph, lerpf(GLYPH_MARGIN, path.length - GLYPH_MARGIN, progress))
		entry.glyph.modulate.a = 1.0 if phase in ["IN TRANSIT", "RECEIVING"] else 0.65
		entry.highlight.set_strength(HIGHLIGHT_OPACITY if phase in ["IN TRANSIT", "RECEIVING"] else 0.0)
		if phase == "RECEIVING" or (phase == "IN TRANSIT" and progress == 0.0):
			entry.glow.present(path.points[-1] if phase == "RECEIVING" else path.points[0], 0.7, 0.8)
		else:
			entry.glow.hide()
	var abstract_routes := {STRATEGIC_FEED_ROUTE: "FEED", SCRAP_DIVERSION_ROUTE: "SCRAP_DIVERSION", USABLE_DIVERSION_ROUTE: "USABLE_DIVERSION"}
	for route in abstract_routes:
		var active: bool = _traffic.get("flows", {}).get(abstract_routes[route], false)
		if not active:
			if _extra_effects.has(route):
				_extra_effects[route].root.hide()
			continue
		var entry := _extra_effect(route)
		entry.root.show()
		entry.highlight.set_strength(HIGHLIGHT_OPACITY)
		entry.glow.hide()
		var path := _paths[route]
		path.place(entry.glyph, lerpf(GLYPH_MARGIN, path.length - GLYPH_MARGIN, float(posmod(int(_traffic.get("flow_stamp", 0)), 6)) / 5.0))
	if is_instance_valid(_extra_effect_layer):
		_extra_effect_layer.show()

static func preview_idle_seconds(index: int) -> float:
	return PREVIEW_IDLE_SECONDS + float(index % 3) * PREVIEW_IDLE_VARIATION

func _draw() -> void:
	# Direct detail placeholders retain their original simple path.
	if instrument == "logistics":
		return
	draw_set_transform(_offset, 0.0, Vector2.ONE * _scale)
	_caption(Vector2(12, 27), str(FACILITIES.get(instrument, "")), 24, "text_bright")
	draw_line(Vector2(8, 41), Vector2(952, 41), _color("border"))
	_draw_detail()
	draw_set_transform(Vector2.ZERO)

func _draw_overview_region(region: String, target: Node2D) -> void:
	var capture: Profiler = draw_profiler_source.call() if draw_profiler_source.is_valid() else null
	if capture != null:
		capture.begin_scope("ui.logistics_draw")
		capture.begin_scope("ui.logistics_draw_" + region)
	match region:
		"header": _draw_overview_header(target)
		"body": _draw_overview_body(target)
	if capture != null:
		capture.end_scope()
		capture.end_scope()

func _draw_overview_body(target: CanvasItem) -> void:
	# Body uses one shared transform for schematic, native hit targets and
	# both transport overlays. The header remains independently anchored.
	_paint_frame(target, DEPOT_RECT)
	_paint_center(target, DEPOT_RECT.get_center() + Vector2(0, 4), "STRATEGIC DEPOT", 14, "muted")
	# Same cached centerlines drive both infrastructure and effects.
	for index in range(_paths.size()):
		_draw_route(target, index)
	for i in range(ORDER.size()):
		var rect: Rect2 = FACILITY_RECTS[i]
		# Local framed instruments, matching the service-center bay windows.
		target.draw_rect(rect, _color("border"), false, 1.0)
		_paint_caption(target, rect.position + Vector2(10, 17), FACILITIES[ORDER[i]], 14, "text_bright")
		target.draw_line(rect.position + Vector2(8, FACILITY_HEADER_HEIGHT), Vector2(rect.end.x - 8, rect.position.y + FACILITY_HEADER_HEIGHT), _color("border"))
		_draw_facility_art(target, i)
		target.draw_line(Vector2(rect.position.x + 8, rect.end.y - 24), Vector2(rect.end.x - 8, rect.end.y - 24), _color("border"))
		_paint_caption(target, Vector2(rect.position.x + 10, rect.end.y - 8), "ACTIVE / DATA" if i < 2 else "REPORTING", 12, "muted")
	_paint_center(target, Vector2(248, 51), "STRATEGIC FEED", 10, "muted")
	_paint_center(target, Vector2(300, 91), "SCRAP OVERFLOW", 10, "muted")
	_paint_center(target, Vector2(692, 51), "EMERGENCY DEPOT", 10, "muted")
	_paint_center(target, Vector2(650, 91), "SURPLUS RETURN", 10, "muted")
	_paint_center(target, Vector2(316, 199), "STOCK", 10, "muted")
	_paint_center(target, Vector2(644, 152), "RACK", 10, "muted")
	_paint_center(target, Vector2(644, 199), "SUPPLY", 10, "muted")
	_paint_center(target, Vector2(644, 240), "RETURN", 10, "muted")
	# The lower boundary represents the station, not the Service Center.
	_paint_caption(target, Vector2(170, 327), "SCRAP RETURNS", 12, "muted")
	_paint_right(target, Vector2(735, 327), "OUT", 12, "muted")
	_paint_caption(target, Vector2(866, 327), "RETURN", 12, "muted")
	_draw_station_activity(target)

# Physical observed travel and active receiving, not queued work, waiting
# carriers or abstract feed/diversion pulses. Missing lanes are partial data.
static func active_transfer_caption(reading: Dictionary) -> String:
	var count: int = reading.get("travel", []).size()
	var reported := 0
	for key in ["stock_transfer", "supply_transfer", "return_transfer"]:
		var carrier: Dictionary = reading.get(key, {})
		if not carrier.get("reporting", false):
			continue
		reported += 1
		if carrier.get("phase") in ["IN TRANSIT", "RECEIVING"]:
			count += 1
	var bays: Dictionary = reading.get("bays", {})
	if bays.get(TrafficModel.REPAIR_BAY, {}).get("available", false):
		reported += 1
	if reported == 0:
		return UNKNOWN
	return "%02d" % count if reported == 4 else "%02d / PARTIAL" % count

func _header_readings() -> Array:
	if preview_activity:
		return [UNKNOWN, UNKNOWN, UNKNOWN, false]
	var power: Dictionary = _traffic.get("power", {})
	var known := power.has("delivered_kw") and power.has("requested_kw") and power.has("unserved_kw")
	var limited := known and float(power.get("unserved_kw", 0.0)) > TrafficModel.SUPPLY_EPS
	var delivered := ("%.1f / %.1f kW" % [power.delivered_kw, power.requested_kw]) if known else UNKNOWN
	var unserved := ("%.1f kW" % float(power.unserved_kw)) if known else UNKNOWN
	return [active_transfer_caption(_traffic), delivered, unserved, limited]

func _draw_overview_header(target: CanvasItem) -> void:
	_paint_caption(target, Vector2(0, 17), "LOGISTICS", 20, "text_bright")
	_paint_caption(target, Vector2(0, 32), "FACILITY SUPERVISION", 11, "muted")
	if preview_activity:
		_paint_caption(target, Vector2(244, 27), "DEBUG / DEMO ACTIVITY", 12, "warning")
	# Same right-aligned power columns and warning language as the other
	# logistics instruments. Key only the displayed values and warning state.
	var captions := ["ACTIVE TRANSFERS", "DEL / DEMAND", "UNSERVED"]
	var reading := _header_readings()
	var roles := ["text_bright", "warning" if reading[3] else "accent", "warning" if reading[3] else "muted"]
	for index in range(SUMMARY_RECTS.size()):
		var rect := overview_summary_rect(index, size.x)
		target.draw_line(Vector2(rect.position.x, 3), Vector2(rect.position.x, 34), _color("border"))
		_paint_right(target, Vector2(rect.end.x, 12), captions[index], 10, "muted")
		var value: String = reading[index]
		_paint_right(target, Vector2(rect.end.x, 30), value, 12 if index == 0 else 15, "muted" if value == UNKNOWN else roles[index])
	target.draw_line(Vector2(0, OVERVIEW_HEADER_HEIGHT - 1), Vector2(CANVAS.x + overview_right_shift(size.x), OVERVIEW_HEADER_HEIGHT - 1), _color("border"))

func _activity_column(target: CanvasItem, index: int, heading: String, labels: Array) -> void:
	var rect: Rect2 = ACTIVITY_COLUMNS[index]
	_paint_caption(target, rect.position + Vector2(10, 15), heading, 14, "text_bright")
	for row in range(labels.size()):
		var baseline := rect.position.y + REGISTER_FIRST_ROW + row * REGISTER_ROW_STEP
		_paint_caption(target, Vector2(rect.position.x + 10, baseline), labels[row], 12, "text")

func _draw_station_activity(target: CanvasItem) -> void:
	# A station-boundary register, not a fourth selectable facility.
	_paint_frame(target, ACTIVITY_RECT)
	target.draw_line(Vector2(ACTIVITY_RECT.position.x, ACTIVITY_RECT.position.y + 20), Vector2(ACTIVITY_RECT.end.x, ACTIVITY_RECT.position.y + 20), _color("border"))
	for index in range(1, ACTIVITY_COLUMNS.size()):
		var column: Rect2 = ACTIVITY_COLUMNS[index]
		target.draw_line(column.position, Vector2(column.position.x, column.end.y), _color("border"))
	_activity_column(target, 0, "MATERIAL RECOVERY", ["RAW HOPPER", "FINISHED STOCK", "PROCESS / DATA", "SCRAP CARRIED"])
	_activity_column(target, 1, "DISTRIBUTION", ["RCL → WAREHOUSE", "WAREHOUSE → MAT", "MAT → WAREHOUSE", "ORDINARY DEMAND"])
	# Values are a separate retained overlay; changing a countdown must not
	# redraw the facility illustrations and patterned tracks.
	_activity_column(target, 2, "FLEET OPERATIONS", ["AWAY (INSP / REP)", "DUE BACK (INSP / REP)", "KNOWN RETURN ETA", "DOCKED (INSP / REP)"])

func _draw_detail() -> void:
	var index := ORDER.find(instrument)
	if index < 0:
		return
	_frame(Rect2(22, 75, 270, 212), "border_bright")
	_center(Vector2(157, 101), FACILITIES[instrument], 17, "text_bright")
	var texture: Texture2D = ART[index]
	draw_texture_rect(texture, fitted_art(Rect2(36, 118, 242, 145), texture.get_size()), false, _color("text_bright"))
	_frame(Rect2(310, 75, 628, 212))
	_caption(Vector2(328, 102), "// FACILITY ROLE", 15, "accent")
	var lines: Array = DESCRIPTIONS[instrument]
	for i in range(lines.size()):
		_caption(Vector2(328, 135 + i * 24), lines[i], 15, "text")
	_caption(Vector2(328, 220), "STATUS: NO TELEMETRY", 17, "muted")
	_caption(Vector2(328, 250), "OPERATIONAL CONTROLS NOT IMPLEMENTED", 14, "muted")
	_frame(Rect2(22, 308, 916, 93))
	_caption(Vector2(39, 338), "LIVE OPERATIONS", 15, "accent")
	_caption(Vector2(39, 370), "Readings and controls will be provided by the simulation owner.", 15, "muted")
	_caption(Vector2(22, 425), "BACK / LOGISTICS TO RETURN TO OVERVIEW", 13, "accent")

# A small independently invalidated text register for the live overview.
class ServiceRegister:
	extends Node2D
	var font: Font
	var ink := Color.WHITE
	var muted := Color.GRAY
	var values: Array[String] = ["— / —", "— / —", "—", "— / —"]
	var recovery: Array[String] = ["—", "—", "—", "—"]
	var distribution: Array[String] = ["—", "—", "—", "—"]
	var facilities: Array[String] = ["NO TELEMETRY", "NO TELEMETRY", "NO TELEMETRY"]

	func set_values(next: Array[String], next_recovery: Array[String], next_distribution: Array[String], next_facilities: Array[String]) -> void:
		if values != next or recovery != next_recovery or distribution != next_distribution or facilities != next_facilities:
			values = next.duplicate()
			recovery = next_recovery.duplicate()
			distribution = next_distribution.duplicate()
			facilities = next_facilities.duplicate()
			queue_redraw()

	func _right_value(at: Vector2, value: String) -> void:
		var width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		draw_string(font, at - Vector2(width, 0), value, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, muted if "—" in value or value == "NO TELEMETRY" else ink)

	func _draw() -> void:
		var columns := [recovery, distribution, values]
		for index in range(columns.size()):
			var rect: Rect2 = ACTIVITY_COLUMNS[index]
			for row in range(columns[index].size()):
				_right_value(Vector2(rect.end.x - 10, rect.position.y + REGISTER_FIRST_ROW + row * REGISTER_ROW_STEP), columns[index][row])
			var facility: Rect2 = FACILITY_RECTS[index]
			_right_value(facility.end - Vector2(10, 8), facilities[index])

# Arc-length parameterization is prepared once. Corners are traversed at
# constant speed without per-frame path allocation, geometry or redraws.
class TransportPath:
	extends RefCounted
	var points: PackedVector2Array
	var spans := PackedFloat32Array()
	var length := 0.0
	var preview_travel_seconds := 0.0

	func _init(centerline: PackedVector2Array) -> void:
		points = centerline
		for i in range(points.size() - 1):
			var span := points[i].distance_to(points[i + 1])
			spans.append(span)
			length += span
		preview_travel_seconds = PREVIEW_BASE_TRAVEL + maxf(0.0, length - 2.0 * GLYPH_MARGIN) / PREVIEW_LONG_ROUTE_SPEED

	func place(glyph: Node2D, distance: float) -> void:
		var remaining := clampf(distance, 0.0, length)
		for i in range(spans.size()):
			var span: float = spans[i]
			if remaining <= span or i == spans.size() - 1:
				var direction := points[i + 1] - points[i]
				glyph.position = points[i].lerp(points[i + 1], clampf(remaining / span, 0.0, 1.0))
				glyph.rotation = direction.angle()
				return
			remaining -= span

# Small retained glyphs travel along the route centerlines. Overhead cargo
# is a suspended pod, floor cargo a loaded cart, and service a mobile unit.
class TransportGlyph:
	extends Node2D
	var kind := 0
	var ink := Color.WHITE
	var background := Color.BLACK
	var recovery := false
	var cargo := false
	var recovery_ink := Color.GRAY

	func set_cargo(next: bool) -> void:
		if cargo != next:
			cargo = next
			queue_redraw()

	func set_recovery(next: bool) -> void:
		if recovery != next:
			recovery = next
			queue_redraw()

	func _draw() -> void:
		if kind == 0:
			draw_rect(Rect2(-6, -4, 12, 8), background)
			draw_rect(Rect2(-6, -4, 12, 8), ink, false, 1.3)
			draw_line(Vector2(-2, -3), Vector2(-2, 3), ink)
			draw_line(Vector2(2, -3), Vector2(2, 3), ink)
		elif kind == 3:
			for x in [-5.0, 0.0, 5.0]:
				draw_rect(Rect2(x - 1.5, -1.5, 3, 3), ink)
		elif kind == 1:
			draw_rect(Rect2(-6, -3.5, 12, 7), background)
			draw_rect(Rect2(-6, -3.5, 12, 7), ink, false, 1.2)
			draw_rect(Rect2(-4, -5, 3, 2), ink)
			draw_rect(Rect2(2, -5, 3, 2), ink)
			draw_rect(Rect2(-4, 3, 3, 2), ink)
			draw_rect(Rect2(2, 3, 3, 2), ink)
		else:
			if recovery:
				draw_line(Vector2(-6, 0), Vector2(6, 0), ink, 1.2)
				_draw_service_unit(Vector2(-6, 0), recovery_ink)
				_draw_service_unit(Vector2(6, 0), ink)
			else:
				_draw_service_unit(Vector2.ZERO, ink)
				if cargo:
					draw_rect(Rect2(-4, -2, 4, 4), ink)

	func _draw_service_unit(at: Vector2, tint: Color) -> void:
		draw_rect(Rect2(at + Vector2(-5, -4), Vector2(10, 8)), background)
		draw_rect(Rect2(at + Vector2(-5, -4), Vector2(10, 8)), tint, false, 1.2)
		draw_line(at + Vector2(-3, -5), at + Vector2(3, -5), tint, 2.0)
		draw_line(at + Vector2(-3, 5), at + Vector2(3, 5), tint, 2.0)
		draw_circle(at + Vector2(2, 0), 1.5, tint)

# Small palette-aware halo: retained concentric geometry instead of a shader,
# particles or an expensive fullscreen glow pass. One node serves both ends.
class EndpointGlow:
	extends Node2D
	var ink := Color.WHITE

	func present(at: Vector2, strength: float, extent: float) -> void:
		position = at
		scale = Vector2.ONE * extent
		modulate.a = clampf(strength, 0.0, 1.0)
		show()

	func _draw() -> void:
		draw_circle(Vector2.ZERO, 10.0, Color(ink, 0.12), true, -1.0, true)
		draw_circle(Vector2.ZERO, 7.0, Color(ink, 0.20), true, -1.0, true)
		draw_circle(Vector2.ZERO, 4.0, Color(ink, 0.48), true, -1.0, true)
		draw_circle(Vector2.ZERO, 2.5, ink, true, -1.0, true)

# Retained accent strokes follow the outer track edges, including bends.
# The static patterned infrastructure stays visible during idle intervals.
class RouteHighlight:
	extends Node2D
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	var abstract_dashes := PackedVector2Array()
	var ink := Color.WHITE

	func set_strength(strength: float) -> void:
		var alpha := clampf(strength, 0.0, 1.0)
		if not is_equal_approx(modulate.a, alpha):
			modulate.a = alpha
		if visible != (alpha > 0.0):
			visible = alpha > 0.0

	func _draw() -> void:
		if not abstract_dashes.is_empty():
			draw_multiline(abstract_dashes, ink, 1.3, true)
			return
		for edge in [left, right]:
			draw_polyline(edge, Color(ink, 0.18), 3.0, true)
			draw_polyline(edge, ink, 1.3, true)
