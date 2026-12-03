extends Control
## Experimental RES surface. Own only the last submitted mesh generation.
## CanvasItem clears dirty draw commands before its draw signal. Hold old
## resources until the replacement callback finishes; never drop them on
## a preparation invalidation (CommandMesh stores a RID, not a Ref).
var _displayed: Array = []
var _next: Array = []
var _work: Dictionary = {}
var _live := 0

static func _byte_color(color: Color) -> bool:
	if not is_finite(color.r) or not is_finite(color.g) or not is_finite(color.b) or not is_finite(color.a) or color.r < 0.0 or color.r > 1.0 or color.g < 0.0 or color.g > 1.0 or color.b < 0.0 or color.b > 1.0 or color.a < 0.0 or color.a > 1.0:
		return false
	# Match the pinned engine's float channel * 255 (double), then truncation.
	# Require an exact normalized-byte value rather than silently quantizing.
	var bytes := Color8(int(color.r * 255.0), int(color.g * 255.0), int(color.b * 255.0), int(color.a * 255.0))
	return bytes == color

static func _eligibility(command: Array) -> String:
	if command.size() != 4 or command[0] != "triangles" or not command[1] is PackedInt32Array or not command[2] is PackedVector2Array or not command[3] is PackedColorArray:
		return "format"
	var indices: PackedInt32Array = command[1]
	var points: PackedVector2Array = command[2]
	var colors: PackedColorArray = command[3]
	if points.is_empty() or indices.is_empty() or indices.size() % 3 != 0 or colors.size() != points.size():
		return "format"
	for point in points:
		if not point.is_finite():
			return "format"
	for index in indices:
		if index < 0 or index >= points.size():
			return "format"
	var checked: Dictionary = {}
	for color in colors:
		if not checked.has(color):
			if not _byte_color(color):
				return "color"
			checked[color] = true
	return ""

static func build_mesh(command: Array) -> ArrayMesh:
	# Caller validated the immutable prepared command.
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = command[2]
	arrays[Mesh.ARRAY_COLOR] = command[3]
	arrays[Mesh.ARRAY_INDEX] = command[1]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh if mesh.get_surface_count() == 1 else null

func begin_replay() -> void:
	_next = []
	_work = {"created_groups": 0, "reused_groups": 0, "created_vertices": 0, "reused_vertices": 0,
		"created_indices": 0, "reused_indices": 0, "mesh_draws": 0, "array_fallbacks": 0,
		"fallback_reasons": {}, "live_resources": 0, "peak_resources": _live}

# Resolve only at actual replay, not on speculative CPU preparation.
# Equal ordinal alone is never sufficient. Fallback decisions can be retained
# for unchanged commands as well, but are not counted as resource hits.
func resolve_triangle(command: Array, capture = null, scope_prefix: String = "ui.electrical.resources") -> ArrayMesh:
	var ordinal := _next.size()
	var entry: Dictionary = _displayed[ordinal] if ordinal < _displayed.size() else {}
	var hit: bool = not entry.is_empty() and entry.command == command
	if not hit:
		if capture != null:
			capture.begin_scope(scope_prefix + ".resolve_miss")
		var reason := "backend" if RenderingServer.get_current_rendering_method() != "gl_compatibility" and DisplayServer.get_name() != "headless" else _eligibility(command)
		var mesh: ArrayMesh = null
		if reason.is_empty():
			if capture != null:
				capture.begin_scope(scope_prefix + ".create")
			mesh = build_mesh(command)
			if capture != null:
				capture.end_scope()
			if mesh == null:
				reason = "creation"
		entry = {"command": command.duplicate(true), "mesh": mesh, "reason": reason}
		if capture != null:
			capture.end_scope()
	_next.append(entry)
	var resource: ArrayMesh = entry.mesh
	if resource != null:
		var prefix := "reused_" if hit else "created_"
		_work[prefix + "groups"] += 1
		_work[prefix + "vertices"] += command[2].size()
		_work[prefix + "indices"] += command[1].size()
		_work.mesh_draws += 1
		_work.live_resources += 1
		_work.peak_resources = _live + _work.created_groups
	else:
		_work.array_fallbacks += 1
		var reason: String = entry.reason
		_work.fallback_reasons[reason] = int(_work.fallback_reasons.get(reason, 0)) + 1
	return resource

func submit_triangle(command: Array, capture = null, scope_prefix: String = "ui.electrical.resources") -> void:
	var mesh := resolve_triangle(command, capture, scope_prefix)
	if mesh != null:
		draw_mesh(mesh, null, Transform2D.IDENTITY, Color.WHITE)
	else:
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), command[1], command[2], command[3])

func end_replay() -> Dictionary:
	_displayed = _next
	_next = []
	_live = int(_work.live_resources)
	return _work

func _exit_tree() -> void:
	# Detached CanvasItems can retain draw commands. Clear the RID's
	# commands before releasing their mesh refs, including on destruction.
	# CanvasItem queues fresh drawing on re-entry.
	RenderingServer.canvas_item_clear(get_canvas_item())
	_displayed.clear()
	_next.clear()
	_work.clear()
	_live = 0
