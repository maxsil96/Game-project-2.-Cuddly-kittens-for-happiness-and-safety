extends RefCounted
## Known topology and authorized routing. Only completed exchanges reveal remote state.
const VERIFY_PERIOD := 15
const REPLY_TIMEOUT := 12
const Infrastructure = preload("res://simulation/communications/external_infrastructure.gd")
var _world: Infrastructure
var _directory: Dictionary
var _authorized: Dictionary = {}
var _uplinks: Array[Dictionary] = []
var _records: Dictionary = {}
var _pending: Dictionary = {}
var _sequence := 0
var _now := 0
var _preferred: Dictionary = {}
var _manual: Array[String] = []
var _queued_query := ""
var _query_notice := ""

func _init(world: Infrastructure) -> void:
	_world = world
	_directory = world.directory()
	for id in _directory.nodes:
		_records[id] = {"verified_at": -1, "attempt_at": -1, "outcome": "KNOWN",
			"path": {}, "report": {}, "failed_paths": {}}

func authorize(id: String, enabled: bool) -> bool:
	if not _directory.edges.has(id) or _authorized.get(id, false) == enabled:
		return false
	_authorized[id] = enabled
	_invalidate_local()
	return true

func prefer(id: String, uplink: String) -> bool:
	if not _records.has(id) or not uplink in ["", "HF-01", "SAT-01", "SAT-02"] or _preferred.get(id, "") == uplink:
		return false
	_preferred[id] = uplink
	return true

# Only locally verified sessions enter the routing table. Busy application
# transfers take precedence; routing pauses rather than double-spending capacity.
func refresh_local(now: int, links: Array[Dictionary]) -> void:
	_now = now
	_uplinks = links.duplicate(true)
	_invalidate_local()

func _local_link(id: String, target: String) -> Dictionary:
	for link in _uplinks:
		if link.id == id and link.target == target and link.linked:
			return link
	return {}

func _known_path_valid(path: Dictionary) -> bool:
	if path.is_empty() or _local_link(path.uplink, path.nodes[0]).is_empty():
		return false
	for edge in path.edges:
		if not _authorized.get(edge, false) or not _world.predicted_edge(edge, _now):
			return false
	return true

func _invalidate_local() -> void:
	for id in _records:
		var record: Dictionary = _records[id]
		if record.outcome == "REACHABLE" and not record.path.is_empty() and not _known_path_valid(record.path):
			record.outcome = "NO ROUTE"
	if not _pending.is_empty() and not _known_path_valid(_pending.path):
		_finish("INTERRUPTED")

func _key(path: Dictionary) -> String:
	return path.uplink + "/" + "/".join(PackedStringArray(path.edges))

# Enumerate simple paths through the small authorized known graph, then rank
# by preference, latency and capacity. Never use hidden availability to select.
func _paths(target: String) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var queue: Array[Dictionary] = []
	for link in _uplinks:
		if link.linked and _directory.nodes.has(link.target):
			queue.append({"uplink": link.id, "nodes": [link.target], "edges": [],
				"rate": maxi(1, int(link.rate)), "latency": 1})
	while not queue.is_empty():
		var path: Dictionary = queue.pop_front()
		var tail: String = path.nodes[-1]
		if tail == target:
			found.append(path)
			continue
		if not _directory.nodes[tail].forward:
			continue
		for id in _directory.edges:
			if not _authorized.get(id, false) or not _world.predicted_edge(id, _now):
				continue
			var edge: Dictionary = _directory.edges[id]
			var next: String = edge.b if edge.a == tail else (edge.a if edge.b == tail else "")
			if next.is_empty() or next in path.nodes:
				continue
			var child: Dictionary = path.duplicate(true)
			child.nodes.append(next)
			child.edges.append(id)
			child.rate = mini(int(child.rate), int(edge.rate))
			child.latency += int(edge.latency)
			queue.append(child)
	return found

func _best(target: String) -> Dictionary:
	var best: Dictionary = {}
	var score := -INF
	var failed: Dictionary = _records[target].failed_paths
	for path in _paths(target):
		if int(failed.get(_key(path), -1)) > _now:
			continue
		var rank: float = (1000000.0 if _preferred.get(target, "") == path.uplink else 0.0) - float(path.latency) * 1000.0 + minf(float(path.rate), 999.0)
		if rank > score:
			best = path
			score = rank
	return best

func _actual(path: Dictionary) -> bool:
	for id in path.edges:
		if not _world.edge_available(id, _now):
			return false
	for i in range(path.nodes.size() - 1):
		if not _world.can_forward(path.nodes[i]):
			return false
	return _world.receiver_available(path.nodes[-1])

func request_verify(id: String) -> bool:
	if not _records.has(id) or _best(id).is_empty() or id in _manual or (not _pending.is_empty() and _pending.target == id):
		return false
	_manual.append(id)
	return true

func request_status(id: String) -> bool:
	if not _records.has(id) or not _queued_query.is_empty() or (not _pending.is_empty() and _pending.kind == "STATUS"):
		return false
	var record: Dictionary = _records[id]
	if record.outcome != "REACHABLE" or _now - int(record.verified_at) > VERIFY_PERIOD * 3 or not _known_path_valid(record.path):
		return false
	_query_notice = ""
	if _pending.is_empty():
		_begin(id, record.path, "STATUS")
	else:
		_queued_query = id
	return true

func _begin(id: String, path: Dictionary, kind: String) -> void:
	_sequence += 1
	_records[id].attempt_at = _now
	_pending = {"target": id, "kind": kind, "path": path.duplicate(true),
		"sequence": _sequence, "phase": "TX", "bytes": 0,
		"total": ("%s %06d" % [kind, _sequence]).to_utf8_buffer().size(),
		"wait": 0, "failed": false, "report": {}}

func _finish(outcome: String) -> void:
	var record: Dictionary = _records[_pending.target]
	record.outcome = outcome
	if _pending.kind == "STATUS":
		_query_notice = "%s / QUERY %s" % [_pending.target, "ACKNOWLEDGED" if outcome == "REACHABLE" else outcome]
	if outcome == "REACHABLE":
		record.verified_at = _now
		record.path = _pending.path.duplicate(true)
		if _pending.kind == "STATUS":
			record.report = _pending.report.duplicate(true)
			record.report["received_at"] = _now
	else:
		# Failed end-to-end probes do not identify the failed intermediate hop.
		if outcome == "NO REPLY":
			record.failed_paths[_key(_pending.path)] = _now + VERIFY_PERIOD
	_pending = {}

func _advance_pending() -> void:
	var path: Dictionary = _pending.path
	var local := _local_link(path.uplink, path.nodes[0])
	if local.get("busy", true) or int(local.get("rate", 0)) <= 0:
		return
	if not _actual(path):
		_pending.failed = true
	if _pending.failed:
		_pending.wait += 1
		if _pending.wait >= REPLY_TIMEOUT:
			_finish("NO REPLY")
		return
	var rate := _capacity(path)
	match _pending.phase:
		"TX":
			_pending.bytes = mini(int(_pending.total), int(_pending.bytes) + rate)
			if _pending.bytes == _pending.total:
				_pending.phase = "TRANSIT"
				_pending.wait = 0
		"TRANSIT":
			_pending.wait += 1
			if _pending.wait >= int(path.latency) * 2:
				var report := _world.status_payload(_pending.target, _pending.sequence, _now)
				_pending.report = report
				_pending.total = int(report.text.to_utf8_buffer().size()) if _pending.kind == "STATUS" else ("ACK %06d" % _pending.sequence).to_utf8_buffer().size()
				_pending.bytes = 0
				_pending.phase = "RX"
		"RX":
			_pending.bytes = mini(int(_pending.total), int(_pending.bytes) + rate)
			if _pending.bytes == _pending.total:
				_finish("REACHABLE")

func advance_interval(now: int, links: Array[Dictionary]) -> void:
	refresh_local(now, links)
	if not _pending.is_empty():
		_advance_pending()
		return
	if not _queued_query.is_empty():
		var id := _queued_query
		_queued_query = ""
		var record: Dictionary = _records[id]
		if record.outcome == "REACHABLE" and _now - int(record.verified_at) <= VERIFY_PERIOD * 3 and _known_path_valid(record.path):
			_begin(id, record.path, "STATUS")
			return
		_query_notice = "%s / QUEUED QUERY CANCELLED: NO VERIFIED ROUTE" % id
	while not _manual.is_empty():
		var id: String = _manual.pop_front()
		var path := _best(id)
		if not path.is_empty():
			_begin(id, path, "VERIFY")
			return
	var has_link := false
	for link in _uplinks:
		if link.linked:
			has_link = true
			break
	if not has_link:
		return
	var selected := ""
	var oldest := now + 1
	for id in _records:
		var record: Dictionary = _records[id]
		if not _best(id).is_empty() and (record.attempt_at < 0 or now - int(record.attempt_at) >= VERIFY_PERIOD):
			if int(record.attempt_at) < oldest:
				oldest = record.attempt_at
				selected = id
	if not selected.is_empty():
		_begin(selected, _best(selected), "VERIFY")

func _capacity(path: Dictionary) -> int:
	var link := _local_link(path.uplink, path.nodes[0])
	var rate: int = link.get("rate", 0)
	for edge in path.edges:
		rate = mini(rate, int(_directory.edges[edge].rate))
	return rate

func _remaining(path: Dictionary) -> int:
	if path.is_empty() or not _known_path_valid(path):
		return 0
	var link := _local_link(path.uplink, path.nodes[0])
	var remaining: int = link.get("remaining", -1)
	for edge in path.edges:
		var time_left := _world.predicted_remaining(edge, _now)
		if time_left >= 0:
			remaining = time_left if remaining < 0 else mini(remaining, time_left)
	return remaining

func readings() -> Dictionary:
	var nodes := {}
	for id in _records:
		var record: Dictionary = _records[id]
		var path := _best(id)
		var status: String = record.outcome
		if status == "REACHABLE" and _now - int(record.verified_at) > VERIFY_PERIOD * 3:
			status = "STALE"
		elif path.is_empty() and status in ["KNOWN", "NO ROUTE"] and record.attempt_at >= 0:
			status = "NO ROUTE"
		var verified_path: Dictionary = record.path.duplicate(true)
		if status == "REACHABLE":
			verified_path.rate = _capacity(verified_path)
		nodes[id] = {"definition": _directory.nodes[id].duplicate(true), "status": status,
			"verified_at": record.verified_at, "path": verified_path,
			"candidate": path, "report": record.report.duplicate(true),
			"preferred": _preferred.get(id, ""), "can_verify": not path.is_empty() and id not in _manual and (_pending.is_empty() or _pending.target != id),
			"remaining": _remaining(record.path if status == "REACHABLE" else path),
			"can_query": status == "REACHABLE" and _known_path_valid(record.path) and _queued_query.is_empty() and (_pending.is_empty() or _pending.kind != "STATUS")}
	var edges := {}
	for id in _directory.edges:
		var edge: Dictionary = _directory.edges[id].duplicate(true)
		edge["authorized"] = _authorized.get(id, false)
		edge["predicted"] = _world.predicted_edge(id, _now)
		edge["remaining"] = _world.predicted_remaining(id, _now)
		edges[id] = edge
	# No in-flight remote report or latent failure flag may reach presentation.
	var progress := {}
	if not _pending.is_empty():
		for key in ["target", "kind", "sequence", "phase", "bytes", "total"]:
			progress[key] = _pending[key]
	return {"nodes": nodes, "edges": edges, "uplinks": _uplinks.duplicate(true),
		"pending": progress, "now": _now, "queued_query": _queued_query, "query_notice": _query_notice}
