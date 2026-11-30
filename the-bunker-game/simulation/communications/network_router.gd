extends RefCounted
## Authorized known topology and path-specific evidence. Hidden conditions are
## consulted only by exchanges, never by candidate ranking or presentation.
const VERIFY_PERIOD := 15
const EVIDENCE_TTL := 45
const REPLY_TIMEOUT := 12
# Provisional validity for on-demand equipment status, not a forecast TTL.
const STATUS_REPORT_TTL := 300
const Infrastructure = preload("res://simulation/communications/external_infrastructure.gd")
var _world: Infrastructure
const Catalogue = preload("res://simulation/communications/orbital_catalogue.gd")
var _known_catalogue: Catalogue
var _directory: Dictionary
var _authorized: Dictionary = {}
var _uplinks: Array[Dictionary] = []
var _records: Dictionary = {}
# One transaction per uplink; alternative paths to a destination may be
# verified concurrently. Only one status query per destination is accepted.
var _pending: Dictionary = {}
var _sequence := 0
var _now := 0
var _preferred: Dictionary = {}
var _manual: Array[String] = []
var _queries: Array[String] = []
var _query_notices: Dictionary = {}
var _rotation := 0
var _last_edge_bytes: Dictionary = {}
var _interval_uplink_bytes: Dictionary = {}

func _init(world: Infrastructure, known_catalogue: Catalogue = null, scenario_fixture: RefCounted = null) -> void:
	_world = world
	_known_catalogue = known_catalogue if known_catalogue != null or scenario_fixture != null else Catalogue.new()
	_directory = Infrastructure.directory_for(_known_catalogue, scenario_fixture)
	for id in _directory.nodes:
		_records[id] = {"evidence": {}, "report": {}}

func _predicted_remaining(id: String, now: int) -> int:
	return Infrastructure.remaining_for(_directory.edges.get(id, {}), _known_catalogue, now)

func _predicted_edge(id: String, now: int) -> bool:
	return _predicted_remaining(id, now) != 0

func _path_survives_membership(path: Dictionary, directory: Dictionary) -> bool:
	for id in path.nodes:
		if not directory.nodes.has(id):
			return false
	for id in path.edges:
		if not directory.edges.has(id):
			return false
	return true

# Fixed-baseline membership revision, not arbitrary geometry/identity edits.
# Called by the station before it publishes the coherent replacement.
func replace_known_catalogue(candidate: Catalogue, now: int) -> void:
	var replacement := Infrastructure.directory_for(candidate)
	_now = now
	for uplink in _pending.keys():
		if not _path_survives_membership(_pending[uplink].path, replacement):
			_finish(uplink, "INTERRUPTED")
	# Preserve received reports, retire path evidence referring to withdrawn
	# identities. Reintroduction must not revive evidence or authorization.
	for id in _directory.nodes:
		var evidence: Dictionary = _records[id].evidence
		for key in evidence.keys():
			if not _path_survives_membership(evidence[key].path, replacement):
				evidence.erase(key)
	for id in _authorized.keys():
		if not replacement.edges.has(id):
			_authorized.erase(id)
	for id in _preferred.keys():
		if not replacement.nodes.has(id):
			_preferred.erase(id)
	for id in _manual.duplicate():
		if not replacement.nodes.has(id):
			_manual.erase(id)
	for id in _queries.duplicate():
		if not replacement.nodes.has(id):
			_queries.erase(id)
	for id in _query_notices.keys():
		if not replacement.nodes.has(id):
			_query_notices.erase(id)
	for id in replacement.nodes:
		if not _records.has(id):
			_records[id] = {"evidence": {}, "report": {}}
	_known_catalogue = candidate
	_directory = replacement
	# No new transaction, service request, or byte accounting here.
	_invalidate_local()

# Evaluate queued intent only after the station has refreshed local reservations
# and links. Cancel invalid requests without starting exchanges or spending time.
func reconcile_queued_after_revision() -> void:
	for id in _queries.duplicate():
		if _best(id, "STATUS", true, false, true).is_empty():
			_queries.erase(id)
			_query_notices[id] = "%s / QUERY INTERRUPTED: DIRECTORY REVISION" % id
	for id in _manual.duplicate():
		if _best(id, "VERIFY", false, false, true, true).is_empty():
			_manual.erase(id)
			_query_notices[id] = "%s / VERIFY INTERRUPTED: DIRECTORY REVISION" % id

func authorize(id: String, enabled: bool) -> bool:
	if not _directory.edges.has(id) or _authorized.get(id, false) == enabled:
		return false
	_authorized[id] = enabled
	_invalidate_local()
	return true

func prefer(id: String, uplink: String) -> bool:
	if not _directory.nodes.has(id) or not uplink in ["", "HF-01", "SAT-01", "SAT-02", "SAT-LR"] or _preferred.get(id, "") == uplink:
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
	for id in path.nodes:
		if not _directory.nodes.has(id):
			return false
	for edge in path.edges:
		if not _authorized.get(edge, false) or not _predicted_edge(edge, _now):
			return false
	return true

func _invalidate_local() -> void:
	for id in _directory.nodes:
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
				"rate": int(link.rate), "latency": int(link.get("latency", 1))})
	while not queue.is_empty():
		var path: Dictionary = queue.pop_front()
		var tail: String = path.nodes[-1]
		if tail == target:
			found.append(path)
			continue
		if not _directory.nodes[tail].forward:
			continue
		for id in _directory.edges:
			if not _authorized.get(id, false) or not _predicted_edge(id, _now):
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

func _best(target: String, kind: String = "VERIFY", verified_only: bool = false, free_only: bool = false, require_fit: bool = false, exclude_inflight: bool = false) -> Dictionary:
	var best: Dictionary = {}
	for path in _paths(target):
		if verified_only and not _verified(target, path):
			continue
		if exclude_inflight and _path_in_flight(path):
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

func _path_in_flight(path: Dictionary) -> bool:
	return _pending.has(path.uplink) and _key(_pending[path.uplink].path) == _key(path)

func _can_verify(id: String) -> bool:
	return not id in _manual and not _best(id, "VERIFY", false, false, true, true).is_empty()

func _can_query(id: String) -> bool:
	if id in _queries:
		return false
	for transaction in _pending.values():
		if transaction.target == id and transaction.kind == "STATUS":
			return false
	return not _best(id, "STATUS", true, false, true).is_empty()

func request_verify(id: String) -> bool:
	if not _directory.nodes.has(id) or not _can_verify(id):
		return false
	_manual.append(id)
	return true

func request_status(id: String) -> bool:
	if not _directory.nodes.has(id) or not _can_query(id):
		return false
	_query_notices.erase(id)
	_manual.erase(id)
	var path := _best(id, "STATUS", true, true, true)
	if not path.is_empty():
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
		"started_at": _now, "transit_seconds": 0, "reply_wait_seconds": 0,
		"request_lost": false, "reply_lost": false, "report": {}}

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
			record.report["valid_until"] = int(record.report.issued_at) + STATUS_REPORT_TTL
	elif outcome == "NO REPLY":
		# Only the attempted path failed. Never diagnose its intermediate hop.
		evidence.retry_at = _now + VERIFY_PERIOD
	_pending.erase(uplink)

# All routed directions share the same byte budget on each remote edge.
# Only TX/RX spend capacity; abstract round-trip transit itself is latency.
func _byte_opportunity(path: Dictionary, local: Dictionary, budgets: Dictionary) -> int:
	var count: int = local.rate
	for edge in path.edges:
		count = mini(count, int(budgets[edge]))
	return count

func _spend(path: Dictionary, budgets: Dictionary, count: int) -> void:
	for edge in path.edges:
		budgets[edge] -= count

func _advance_pending(uplink: String, budgets: Dictionary) -> void:
	var transaction: Dictionary = _pending[uplink]
	var path: Dictionary = transaction.path
	var local := _local_link(uplink, path.nodes[0])
	var actual := _actual(path)
	if transaction.phase == "TRANSIT":
		if transaction.transit_seconds < int(path.latency):
			transaction.request_lost = transaction.request_lost or not actual
		else:
			transaction.reply_lost = transaction.reply_lost or not actual
		# Propagation continues while the local processor is busy.
		transaction.transit_seconds += 1
		if transaction.transit_seconds == int(path.latency) and not transaction.request_lost:
			transaction.report = _world.status_payload(transaction.target, transaction.sequence, _now)
			transaction.reply_lost = transaction.report.is_empty()
		if transaction.transit_seconds >= int(path.latency) * 2:
			transaction.phase = "WAIT REPLY"
		return
	# An arriving reply can be lost even during local contention. The
	# observation deadline, however, only counts eligible receive intervals.
	if transaction.phase in ["WAIT REPLY", "RX"]:
		transaction.reply_lost = transaction.reply_lost or not actual
	if local.get("busy", true) or int(local.get("rate", 0)) <= 0:
		return
	var opportunity := _byte_opportunity(path, local, budgets)
	if opportunity <= 0:
		return
	match transaction.phase:
		"TX":
			# Local transmission remains observable if a remote hop drops it.
			var count := mini(opportunity, int(transaction.total) - int(transaction.bytes))
			_spend(path, budgets, count)
			transaction.bytes += count
			_record_interval_bytes(uplink, "tx", count)
			transaction.request_lost = transaction.request_lost or not actual
			if transaction.bytes == transaction.total:
				transaction.phase = "TRANSIT"
		"WAIT REPLY", "RX":
			if transaction.request_lost or transaction.reply_lost or transaction.report.is_empty():
				transaction.reply_wait_seconds += 1
				if transaction.reply_wait_seconds >= REPLY_TIMEOUT:
					_finish(uplink, "NO REPLY")
				return
			if transaction.phase == "WAIT REPLY":
				transaction.phase = "RX"
				transaction.total = int(transaction.report.text.to_utf8_buffer().size()) if transaction.kind == "STATUS" else ("ACK %06d" % transaction.sequence).to_utf8_buffer().size()
				transaction.bytes = 0
			var count := mini(opportunity, int(transaction.total) - int(transaction.bytes))
			_spend(path, budgets, count)
			transaction.bytes += count
			_record_interval_bytes(uplink, "rx", count)
			transaction.reply_wait_seconds = 0
			if transaction.bytes == transaction.total:
				_finish(uplink, "REACHABLE")

func _schedule_manual() -> void:
	# Requests stay queued while the path is busy, but cancel when no suitable
	# path remains. Other destinations are not blocked by the queue head.
	for id in _queries.duplicate():
		if _best(id, "STATUS", true, false, true).is_empty():
			_queries.erase(id)
			var expired := not _best(id, "STATUS", true).is_empty()
			_query_notices[id] = "%s / QUERY %s" % [id, "EXPIRED: INSUFFICIENT WINDOW" if expired else "INTERRUPTED: NO VERIFIED ROUTE"]
			continue
		var path := _best(id, "STATUS", true, true, true)
		if not path.is_empty():
			_queries.erase(id)
			_begin(id, path, "STATUS")
	for id in _manual.duplicate():
		if _best(id, "VERIFY", false, false, true, true).is_empty():
			_manual.erase(id)
			var expired := not _best(id, "VERIFY").is_empty()
			_query_notices[id] = "%s / VERIFY %s" % [id, "EXPIRED OR DEFERRED" if expired else "INTERRUPTED: NO PATH"]
			continue
		var path := _best(id, "VERIFY", false, true, true, true)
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
		for id in _directory.nodes:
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

func _record_interval_bytes(uplink: String, direction: String, count: int) -> void:
	if count <= 0:
		return
	if not _interval_uplink_bytes.has(uplink):
		_interval_uplink_bytes[uplink] = {"tx": 0, "rx": 0}
	_interval_uplink_bytes[uplink][direction] += count

func interval_bytes() -> Dictionary:
	return _interval_uplink_bytes.duplicate(true)

func advance_interval(now: int, links: Array[Dictionary]) -> void:
	_interval_uplink_bytes.clear()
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
		var time_left := _predicted_remaining(edge, _now)
		if time_left >= 0:
			remaining = time_left if remaining < 0 else mini(remaining, time_left)
	return remaining

func _route_observations(id: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for evidence in _records[id].evidence.values():
		var observed: Dictionary = evidence.duplicate(true)
		if observed.outcome == "REACHABLE" and _now - int(observed.verified_at) > EVIDENCE_TTL:
			observed.outcome = "STALE"
		observed["locally_valid"] = _known_path_valid(observed.path)
		if observed.locally_valid:
			observed.path.rate = _capacity(observed.path)
		result.append(observed)
	return result

func _status_observation(record: Dictionary) -> Dictionary:
	if record.report.is_empty():
		return {"quality": "UNKNOWN", "report": {}}
	var report: Dictionary = record.report.duplicate(true)
	return {"quality": "CURRENT" if _now < int(report.valid_until) else "STALE",
		"report": report}

func readings() -> Dictionary:
	var nodes := {}
	for id in _directory.nodes:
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
		var observation := _status_observation(record)
		nodes[id] = {"definition": _directory.nodes[id].duplicate(true), "status": status,
			"verified_at": latest, "path": verified_path, "candidate": candidate,
			"report": record.report.duplicate(true), "preferred": _preferred.get(id, ""),
			"route_observations": _route_observations(id), "equipment_observation": observation,
			"services": {"STATUS": {"configuration": "ON DEMAND", "data_quality": observation.quality}},
			"can_verify": _can_verify(id), "can_query": _can_query(id),
			"remaining": _remaining(verified_path if status == "REACHABLE" else candidate)}
	var edges := {}
	for id in _directory.edges:
		var edge: Dictionary = _directory.edges[id].duplicate(true)
		edge["authorized"] = _authorized.get(id, false)
		edge["predicted"] = _predicted_edge(id, _now)
		edge["remaining"] = _predicted_remaining(id, _now)
		edges[id] = edge
	var progress: Array[Dictionary] = []
	for uplink in _pending:
		var transaction: Dictionary = _pending[uplink]
		var row := {"uplink": uplink}
		for key in ["target", "kind", "sequence", "phase", "bytes", "total", "reply_wait_seconds"]:
			row[key] = transaction[key]
		row["elapsed_seconds"] = _now - int(transaction.started_at)
		row["transit_seconds"] = mini(int(transaction.transit_seconds), int(transaction.path.latency) * 2)
		progress.append(row)
	# No pending remote payload or latent fault flag reaches presentation.
	return {"nodes": nodes, "edges": edges, "uplinks": _uplinks.duplicate(true),
		"pending": progress, "now": _now, "queued_queries": _queries.duplicate(),
		"query_notices": _query_notices.duplicate(true),
		"edge_bytes_last_interval": _last_edge_bytes.duplicate()}
