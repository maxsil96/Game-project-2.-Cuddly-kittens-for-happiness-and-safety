extends RefCounted
## Authorized known topology and path-specific evidence. Hidden conditions are
## consulted only by exchanges, never by candidate ranking or presentation.
const VERIFY_PERIOD := 15
const EVIDENCE_TTL := 45
const REPLY_TIMEOUT := 12
const Infrastructure = preload("res://simulation/communications/external_infrastructure.gd")
var _world: Infrastructure
var _directory: Dictionary
var _authorized: Dictionary = {}
var _uplinks: Array[Dictionary] = []
var _records: Dictionary = {}
# One transaction per uplink, at most one in flight per destination.
var _pending: Dictionary = {}
var _sequence := 0
var _now := 0
var _preferred: Dictionary = {}
var _manual: Array[String] = []
var _queries: Array[String] = []
var _query_notices: Dictionary = {}
var _rotation := 0
var _last_edge_bytes: Dictionary = {}

func _init(world: Infrastructure) -> void:
	_world = world
	_directory = world.directory()
	for id in _directory.nodes:
		_records[id] = {"evidence": {}, "report": {}}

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
		for evidence in _records[id].evidence.values():
			if evidence.outcome == "REACHABLE" and not _known_path_valid(evidence.path):
				# Reauthorization or a later pass cannot resurrect old evidence.
				evidence.outcome = "INTERRUPTED"
				evidence.outcome_at = _now
	for uplink in _pending.keys():
		if not _known_path_valid(_pending[uplink].path):
			_finish(uplink, "INTERRUPTED")

func _key(path: Dictionary) -> String:
	return path.uplink + "/" + "/".join(PackedStringArray(path.nodes)) + "/" + "/".join(PackedStringArray(path.edges))

func _evidence(target: String, path: Dictionary) -> Dictionary:
	return _records[target].evidence.get(_key(path), {})

func _verified(target: String, path: Dictionary) -> bool:
	var evidence := _evidence(target, path)
	return not evidence.is_empty() and evidence.outcome == "REACHABLE" and _now - int(evidence.verified_at) <= EVIDENCE_TTL and _known_path_valid(path)

# Simple path enumeration is deliberate for the current small graph.
func _paths(target: String) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var queue: Array[Dictionary] = []
	for link in _uplinks:
		if link.linked and int(link.rate) > 0 and _directory.nodes.has(link.target):
			queue.append({"uplink": link.id, "nodes": [link.target], "edges": [],
				"rate": int(link.rate), "latency": 1})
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

func _duration(path: Dictionary, kind: String) -> int:
	# Directory-only estimates; STATUS uses a conservative nominal reply size,
	# never the hidden remote payload. Actual transfers use actual byte lengths.
	var rate := maxi(1, int(path.rate))
	var reply := 256 if kind == "STATUS" else 16
	var request := ("%s %06d" % [kind, _sequence + 1]).to_utf8_buffer().size()
	return ceili(float(request) / rate) + int(path.latency) * 2 + ceili(float(reply) / rate)

func _fits(path: Dictionary, kind: String) -> bool:
	var remaining := _remaining(path)
	# A new exchange first progresses next second. No delivery at LOS.
	return remaining < 0 or remaining > _duration(path, kind)

func _available(path: Dictionary) -> bool:
	var local := _local_link(path.uplink, path.nodes[0])
	return not local.is_empty() and not local.get("busy", true) and not _pending.has(path.uplink)

func _cooldown(target: String, path: Dictionary) -> bool:
	var evidence := _evidence(target, path)
	return int(evidence.get("retry_at", -1)) > _now

func _better(target: String, a: Dictionary, b: Dictionary, kind: String) -> bool:
	if b.is_empty():
		return true
	var preferred: String = _preferred.get(target, "")
	var ap: bool = a.uplink == preferred
	var bp: bool = b.uplink == preferred
	if ap != bp:
		return ap
	var av := _verified(target, a)
	var bv := _verified(target, b)
	if av != bv:
		return av
	var at := _duration(a, kind)
	var bt := _duration(b, kind)
	if at != bt:
		return at < bt
	var ar := _remaining(a)
	var br := _remaining(b)
	if ar != br:
		return ar < 0 or (br >= 0 and ar > br)
	if a.rate != b.rate:
		return int(a.rate) > int(b.rate)
	return _key(a) < _key(b)

func _best(target: String, kind: String = "VERIFY", verified_only: bool = false, free_only: bool = false, require_fit: bool = false) -> Dictionary:
	var best: Dictionary = {}
	for path in _paths(target):
		if verified_only and not _verified(target, path):
			continue
		if (require_fit and not _fits(path, kind)) or (free_only and not _available(path)):
			continue
		if require_fit and _cooldown(target, path):
			continue
		if _better(target, path, best, kind):
			best = path
	return best

func _actual(path: Dictionary) -> bool:
	for id in path.edges:
		if not _world.edge_available(id, _now):
			return false
	for i in range(path.nodes.size() - 1):
		if not _world.can_forward(path.nodes[i]):
			return false
	return _world.receiver_available(path.nodes[-1])

func _target_busy(id: String) -> bool:
	for transaction in _pending.values():
		if transaction.target == id:
			return true
	return false

func _can_verify(id: String) -> bool:
	return not id in _manual and not id in _queries and not _target_busy(id) and not _best(id, "VERIFY", false, false, true).is_empty()

func _can_query(id: String) -> bool:
	if id in _queries:
		return false
	for transaction in _pending.values():
		if transaction.target == id and transaction.kind == "STATUS":
			return false
	return not _best(id, "STATUS", true, false, true).is_empty()

func request_verify(id: String) -> bool:
	if not _records.has(id) or not _can_verify(id):
		return false
	_manual.append(id)
	return true

func request_status(id: String) -> bool:
	if not _records.has(id) or not _can_query(id):
		return false
	_query_notices.erase(id)
	_manual.erase(id)
	var path := _best(id, "STATUS", true, true, true)
	if not _target_busy(id) and not path.is_empty():
		_begin(id, path, "STATUS")
	else:
		_queries.append(id)
	return true

func _begin(id: String, path: Dictionary, kind: String) -> void:
	_sequence += 1
	var key := _key(path)
	var evidence: Dictionary = _records[id].evidence
	if not evidence.has(key):
		evidence[key] = {"path": path.duplicate(true), "verified_at": -1,
			"attempt_at": -1, "outcome_at": -1, "outcome": "KNOWN", "retry_at": -1}
	evidence[key].attempt_at = _now
	_pending[path.uplink] = {"target": id, "kind": kind, "path": path.duplicate(true),
		"sequence": _sequence, "phase": "TX", "bytes": 0,
		"total": ("%s %06d" % [kind, _sequence]).to_utf8_buffer().size(),
		"wait": 0, "failed": false, "report": {}}

func _finish(uplink: String, outcome: String) -> void:
	var transaction: Dictionary = _pending[uplink]
	var record: Dictionary = _records[transaction.target]
	var evidence: Dictionary = record.evidence[_key(transaction.path)]
	evidence.outcome = outcome
	evidence.outcome_at = _now
	if transaction.kind == "STATUS":
		_query_notices[transaction.target] = "%s / QUERY %s" % [transaction.target, "ACKNOWLEDGED" if outcome == "REACHABLE" else outcome]
	if outcome == "REACHABLE":
		evidence.verified_at = _now
		evidence.retry_at = -1
		evidence.path = transaction.path.duplicate(true)
		if transaction.kind == "STATUS":
			record.report = transaction.report.duplicate(true)
			record.report["received_at"] = _now
	elif outcome == "NO REPLY":
		# Only the attempted path failed. Never diagnose its intermediate hop.
		evidence.retry_at = _now + VERIFY_PERIOD
	_pending.erase(uplink)

# All routed directions share the same byte budget on each remote edge.
# Only TX/RX spend capacity; abstract round-trip transit itself is latency.
func _advance_pending(uplink: String, budgets: Dictionary) -> void:
	var transaction: Dictionary = _pending[uplink]
	var path: Dictionary = transaction.path
	var local := _local_link(uplink, path.nodes[0])
	if local.get("busy", true) or int(local.get("rate", 0)) <= 0:
		return
	if not _actual(path):
		transaction.failed = true
	if transaction.failed:
		# Retain the existing timeout semantics pending the separate timing review.
		transaction.wait += 1
		if transaction.wait >= REPLY_TIMEOUT:
			_finish(uplink, "NO REPLY")
		return
	if transaction.phase == "TRANSIT":
		transaction.wait += 1
		if transaction.wait >= int(path.latency) * 2:
			var report := _world.status_payload(transaction.target, transaction.sequence, _now)
			transaction.report = report
			transaction.total = int(report.text.to_utf8_buffer().size()) if transaction.kind == "STATUS" else ("ACK %06d" % transaction.sequence).to_utf8_buffer().size()
			transaction.bytes = 0
			transaction.phase = "RX"
		return
	var count := mini(int(local.rate), int(transaction.total) - int(transaction.bytes))
	for edge in path.edges:
		count = mini(count, int(budgets[edge]))
	if count <= 0:
		return
	for edge in path.edges:
		budgets[edge] -= count
	transaction.bytes += count
	if transaction.bytes == transaction.total:
		if transaction.phase == "TX":
			transaction.phase = "TRANSIT"
			transaction.wait = 0
		elif transaction.phase == "RX":
			_finish(uplink, "REACHABLE")

func _schedule_manual() -> void:
	# Requests stay queued while the path is busy, but cancel when no suitable
	# path remains. Other destinations are not blocked by the queue head.
	for id in _queries.duplicate():
		if _best(id, "STATUS", true, false, true).is_empty():
			_queries.erase(id)
			_query_notices[id] = "%s / QUEUED QUERY CANCELLED: NO VERIFIED ROUTE OR WINDOW" % id
			continue
		if _target_busy(id):
			continue
		var path := _best(id, "STATUS", true, true, true)
		if not path.is_empty():
			_queries.erase(id)
			_begin(id, path, "STATUS")
	for id in _manual.duplicate():
		if _best(id, "VERIFY", false, false, true).is_empty():
			_manual.erase(id)
			_query_notices[id] = "%s / VERIFY CANCELLED: NO PATH OR WINDOW" % id
			continue
		if _target_busy(id):
			continue
		var path := _best(id, "VERIFY", false, true, true)
		if not path.is_empty():
			_manual.erase(id)
			_begin(id, path, "VERIFY")

func _schedule_auto() -> void:
	# Earliest expiry first for due, still-verified routes. Otherwise favor
	# older attempts, exploring untested alternatives without displacing evidence.
	# Bounded by the number of free physical uplinks.
	while true:
		var free_link := false
		for link in _uplinks:
			if link.linked and int(link.rate) > 0 and not link.busy and not _pending.has(link.id):
				free_link = true
				break
		if not free_link:
			return
		var selected := ""
		var best: Dictionary = {}
		var best_urgent := false
		var best_order := 0
		for id in _records:
			if _target_busy(id) or id in _queries or id in _manual:
				continue
			for path in _paths(id):
				if not _available(path) or not _fits(path, "VERIFY") or _cooldown(id, path):
					continue
				var evidence := _evidence(id, path)
				var attempted: int = evidence.get("attempt_at", -1)
				if attempted >= 0 and _now - attempted < VERIFY_PERIOD:
					continue
				var verified_at: int = evidence.get("verified_at", -1)
				var urgent := _verified(id, path) and verified_at + EVIDENCE_TTL - _now <= VERIFY_PERIOD
				var order := verified_at + EVIDENCE_TTL if urgent else attempted
				if best.is_empty() or (urgent and not best_urgent) or (urgent == best_urgent and (order < best_order or (order == best_order and id == selected and _better(id, path, best, "VERIFY")))):
					selected = id
					best = path
					best_urgent = urgent
					best_order = order
		if best.is_empty():
			return
		_begin(selected, best, "VERIFY")

func advance_interval(now: int, links: Array[Dictionary]) -> void:
	refresh_local(now, links)
	var budgets := {}
	for edge in _directory.edges:
		budgets[edge] = int(_directory.edges[edge].rate)
	var active := _pending.keys()
	active.sort()
	# Stable rotating service order avoids a permanently favored uplink.
	for i in range(active.size()):
		var uplink: String = active[posmod(i + _rotation, active.size())]
		_advance_pending(uplink, budgets)
	_rotation = posmod(_rotation + 1, maxi(1, active.size()))
	_last_edge_bytes.clear()
	for edge in budgets:
		_last_edge_bytes[edge] = int(_directory.edges[edge].rate) - int(budgets[edge])
	_schedule_manual()
	_schedule_auto()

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
		var candidate := _best(id)
		var verified_path := _best(id, "VERIFY", true)
		var latest := -1
		var last_outcome := "KNOWN"
		var outcome_at := -1
		var stale := false
		for evidence in record.evidence.values():
			latest = maxi(latest, int(evidence.verified_at))
			if evidence.outcome == "REACHABLE" and _known_path_valid(evidence.path) and _now - int(evidence.verified_at) > EVIDENCE_TTL:
				stale = true
			if int(evidence.outcome_at) > outcome_at:
				outcome_at = evidence.outcome_at
				last_outcome = evidence.outcome
		var status := "KNOWN"
		if not verified_path.is_empty():
			status = "REACHABLE"
			latest = int(_evidence(id, verified_path).verified_at)
		elif stale:
			status = "STALE"
		elif candidate.is_empty() and not record.evidence.is_empty():
			status = "NO ROUTE"
		elif last_outcome == "NO REPLY":
			status = "NO REPLY"
		elif not record.evidence.is_empty() and latest >= 0:
			status = "NO ROUTE"
		nodes[id] = {"definition": _directory.nodes[id].duplicate(true), "status": status,
			"verified_at": latest, "path": verified_path, "candidate": candidate,
			"report": record.report.duplicate(true), "preferred": _preferred.get(id, ""),
			"can_verify": _can_verify(id), "can_query": _can_query(id),
			"remaining": _remaining(verified_path if status == "REACHABLE" else candidate)}
	var edges := {}
	for id in _directory.edges:
		var edge: Dictionary = _directory.edges[id].duplicate(true)
		edge["authorized"] = _authorized.get(id, false)
		edge["predicted"] = _world.predicted_edge(id, _now)
		edge["remaining"] = _world.predicted_remaining(id, _now)
		edges[id] = edge
	var progress: Array[Dictionary] = []
	for uplink in _pending:
		var transaction: Dictionary = _pending[uplink]
		var row := {"uplink": uplink}
		for key in ["target", "kind", "sequence", "phase", "bytes", "total"]:
			row[key] = transaction[key]
		progress.append(row)
	# No pending remote payload or latent fault flag reaches presentation.
	return {"nodes": nodes, "edges": edges, "uplinks": _uplinks.duplicate(true),
		"pending": progress, "now": _now, "queued_queries": _queries.duplicate(),
		"query_notices": _query_notices.duplicate(true),
		"edge_bytes_last_interval": _last_edge_bytes.duplicate()}
