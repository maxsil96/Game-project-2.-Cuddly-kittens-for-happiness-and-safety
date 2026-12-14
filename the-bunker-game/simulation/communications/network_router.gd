extends RefCounted
## Reconstructed known topology and path-specific evidence. Hidden conditions are
## consulted only by exchanges, never by candidate ranking or presentation.
const VERIFY_PERIOD := 15
const EVIDENCE_TTL := 45
const REPLY_TIMEOUT := 12
const AUTHORED_TRANSPORT_STEPS := 5
# The legacy timing fixtures retain their whole-second unit. In authored
# play the unchanged directory latency weights are units of 200 ms.
var _transport_steps := 1
var _transport_slice := 0
# Ephemeral delivery checks for this interval only. No known/actual data
# crosses into planning or saved state. Control mutations clear the cache.
var _transport_delivery_cache: Dictionary = {}
var force_uncached_transport_delivery_for_test := false
# Provisional validity for on-demand equipment status, not a forecast TTL.
const STATUS_REPORT_TTL := 300
const Infrastructure = preload("res://simulation/communications/external_infrastructure.gd")
var _world: Infrastructure
const Catalogue = preload("res://simulation/communications/orbital_catalogue.gd")
const Sweep = preload("res://simulation/communications/leo_strip_projection.gd")
const LocalConfiguration = preload("res://simulation/communications/network_local_configuration.gd")
const ConnectionRecords = preload("res://simulation/communications/network_connection_records.gd")
const RemoteServices = preload("res://simulation/communications/remote_service_records.gd")
const WeatherPackage = preload("res://simulation/data/weather_reporting_package.gd")
const WeatherReport = preload("res://simulation/data/weather_routine_report.gd")
const WEATHER_DISPATCH_PERIOD := 5
const Profiler = preload("res://simulation/debug/simulation_profiler.gd")
var profiler: Profiler
var remote_services: RemoteServices
# Owned here; only model/transport callers use this internal boundary.
var configuration: LocalConfiguration
var _known_catalogue: Catalogue
var _scenario_fixture: RefCounted
var _directory: Dictionary
var _bindings: Dictionary = {} # derived from station equipment, not saved
var _uplinks: Array[Dictionary] = []
var _records: Dictionary = {}
# One transaction per uplink; alternative paths to a destination may be
# verified concurrently. Only one status query per destination is accepted.
var _pending: Dictionary = {}
# Explicit single-hop configuration exchanges share the ordinary router
# scheduler and edge budgets. Their mutation identities belong to configuration.
var _control: Dictionary = {}
# One active or latest completed chain per physical uplink. The chain
# owns ordered selection/progress; the control transaction owns bytes.
var _chains: Dictionary = {}
var _chain_sequence := 0
var _sequence := 0
var _now := 0
var _manual: Array[String] = []
var _queries: Array[String] = []
var _query_notices: Dictionary = {}
var _rotation := 0
var _last_edge_bytes: Dictionary = {}
var _zero_edge_bytes: Dictionary = {}
var _interval_uplink_bytes: Dictionary = {}
# Presentation-only projection of actual local byte grants, never saved.
var _route_traffic: Array[Dictionary] = []
var _route_traffic_interval := -1
# Bounded local operator journal; only actual local command/receive outcomes.
const EVENT_LIMIT := 128
var _events: Array = []
var _event_sequence := 0

# Derived data only, never persisted. Preserve directory insertion order in
# adjacency lists so the scheduler's tie behavior remains unchanged.
var _adjacency: Dictionary = {}
var _prediction_time := -1
var _prediction_cache: Dictionary = {}
# Derived immutable reading templates and exact half-open forecast intervals.
# Neither is authoritative, persisted, nor returned by reference.
var _edge_reading_definitions: Dictionary = {}
var _projected_prediction_intervals: Dictionary = {}
# Presentation only: one compact known-geometry projection per timestamp.
var _coverage_time := -1
var _coverage_cache: Dictionary = {}
# Bounded candidate policy, not a hop or network-size limit. Each search
# expands at most its label quota per node per physical uplink. Distinct
# metrics retain fast small/large exchanges and long-window alternatives.
const VERIFY_LABELS := 3
const STATUS_LABELS := 2
const WINDOW_LABELS := 1
var _path_cache: Dictionary = {}
var _path_cache_ready := false
# A bounded cache of time-independent ground-only candidate scopes. Never
# retains verification, actual conditions, busy state or orbital windows.
var _permanent_ground_edges: Dictionary = {}
var _ground_scope_cache: Dictionary = {}
var force_uncached_ground_scopes_for_test := false
# Successful structural proofs only. Exact detached value equality protects
# against hash collisions; dynamic eligibility is never cached. The immutable
# known directory is the only external dependency of these proofs.
const PATH_STRUCTURE_LIMIT := 256
var _path_structure_cache: Dictionary = {}
var force_full_path_validation_for_test := false
# Successful proofs for evidence-owned, immutable permanent ground paths.
# Scope equality is exact; only local configuration membership and eligible
# native bindings enter it. No actual delivery, age or orbital prediction.
const GROUND_EVIDENCE_PROOF_LIMIT := 1024
var _ground_evidence_dependencies: Dictionary = {}
var _ground_evidence_proofs: Dictionary = {}
var force_uncached_ground_evidence_for_test := false

func _init(world: Infrastructure, known_catalogue: Catalogue = null, scenario_fixture: RefCounted = null) -> void:
	_world = world
	_transport_steps = AUTHORED_TRANSPORT_STEPS if world.has_authored_manifest() else 1
	remote_services = RemoteServices.new(_world.repository_scope())
	_scenario_fixture = scenario_fixture
	_known_catalogue = known_catalogue if known_catalogue != null or scenario_fixture != null else Catalogue.new()
	_directory = _world.known_directory(_known_catalogue, scenario_fixture)
	configuration = LocalConfiguration.new(_directory)
	_rebuild_route_index()
	for id in _directory.nodes:
		_records[id] = {"evidence": {}, "report": {}}

func _event(kind: String, action: String, outcome: String, uplink: String, target: String, edge: String = "", reference: int = 0) -> void:
	_event_sequence += 1
	_events.append({"id": _event_sequence, "time": _now, "kind": kind, "action": action,
		"outcome": outcome, "uplink": uplink, "target": target, "edge": edge, "reference": reference})
	if _events.size() > EVENT_LIMIT:
		_events.pop_front()

func _clear_path_cache() -> void:
	_path_cache.clear()
	_path_cache_ready = false

func _rebuild_route_index() -> void:
	_coverage_time = -1
	_coverage_cache.clear()
	_path_structure_cache.clear()
	_ground_evidence_dependencies.clear()
	_ground_evidence_proofs.clear()
	_adjacency.clear()
	_zero_edge_bytes.clear()
	_permanent_ground_edges.clear()
	_edge_reading_definitions.clear()
	_projected_prediction_intervals.clear()
	_ground_scope_cache.clear()
	for node in _directory.nodes:
		_adjacency[node] = []
	for id in _directory.edges:
		var edge: Dictionary = _directory.edges[id]
		_zero_edge_bytes[id] = 0
		var reading_definition := {}
		for field in edge:
			if field != "projected_windows":
				reading_definition[field] = edge[field]
		_edge_reading_definitions[id] = reading_definition.duplicate(true)
		if ConnectionRecords.edge_kind(_directory, id) == "GROUND" and edge.windows.is_empty() and not edge.has("orbital_id") and not edge.has("crosslink"):
			_permanent_ground_edges[id] = true
		_adjacency[edge.a].append(id)
		if edge.b != edge.a:
			_adjacency[edge.b].append(id)
	_prediction_time = -1
	_prediction_cache.clear()
	_clear_path_cache()

# The authored projected schedule is immutable until directory replacement.
# Retain a forward interval only while its exact contact state is unchanged.
# A backwards query, end/AOS boundary or replaced catalogue recomputes.
# Continuous/no-contact schedules have no future transition.
func _projected_remaining(id: String, definition: Dictionary, now: int) -> int:
	var retained: Array = _projected_prediction_intervals.get(id, [])
	if not retained.is_empty() and now >= int(retained[0]) and (int(retained[2]) == -1 or now < int(retained[1])):
		return int(retained[1])-now if int(retained[2]) == 1 else int(retained[3])
	var contact := Catalogue.contact_at(definition.projected_windows,now,Catalogue.Baseline.SCENARIO_PHASE_OFFSET)
	if not contact.has_contact or contact.continuous:
		var remaining := -1 if contact.continuous else 0
		_projected_prediction_intervals[id] = [now,0,-1,remaining]
		return remaining
	if contact.visible:
		_projected_prediction_intervals[id] = [now,int(contact.end),1,0]
		return int(contact.seconds_remaining)
	_projected_prediction_intervals[id] = [now,int(contact.start),0,0]
	return 0

func _predicted_remaining(id: String, now: int) -> int:
	if _permanent_ground_edges.has(id):
		return -1
	if _prediction_time != now:
		_prediction_time = now
		_prediction_cache.clear()
	if not _prediction_cache.has(id):
		var definition: Dictionary = _directory.edges.get(id, {})
		if definition.has("projected_windows") and definition.has("orbital_id") and not definition.has("crosslink") and _known_catalogue != null and not _known_catalogue.protocol_id(definition.orbital_id).is_empty():
			_prediction_cache[id] = _projected_remaining(id,definition,now)
		else:
			_prediction_cache[id] = Infrastructure.remaining_for(definition, _known_catalogue, now)
	return int(_prediction_cache[id])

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
	var replacement := _world.known_directory(candidate, _scenario_fixture)
	_now = now
	for uplink in _pending.keys():
		if not _path_survives_membership(_pending[uplink].path, replacement):
			_finish(uplink, "INTERRUPTED")
	for uplink in _control.keys():
		if not _path_survives_membership(_control[uplink].path, replacement):
			_interrupt_control(uplink)
	# Retire affected displayed selections, not acknowledged configuration
	# or unresolved mutation identities in the configuration owner.
	for uplink in _chains.keys():
		if not _path_survives_membership(_chains[uplink].path, replacement):
			if _chain_active(uplink):
				_stop_chain(uplink, "INTERRUPTED")
			_chains.erase(uplink)
	# Preserve received reports, retire path evidence referring to withdrawn
	# identities. Reintroduction must not revive evidence or activation.
	for id in _directory.nodes:
		var evidence: Dictionary = _records[id].evidence
		for key in evidence.keys():
			if not _path_survives_membership(evidence[key].path, replacement):
				evidence.erase(key)
	for id in _manual.duplicate():
		if not replacement.nodes.has(id):
			_manual.erase(id)
			_event("VERIFY", "VERIFY", "DIRECTORY WITHDRAWN", "", id)
	for id in _queries.duplicate():
		if not replacement.nodes.has(id):
			_queries.erase(id)
			_event("STATUS", "STATUS", "DIRECTORY WITHDRAWN", "", id)
	for id in _query_notices.keys():
		if not replacement.nodes.has(id):
			_query_notices.erase(id)
	for job_id in remote_services.queued_ids():
		if not replacement.nodes.has(remote_services.jobs[job_id].request.target):
			_finish_remote_queued(job_id, "DIRECTORY WITHDRAWN")
	for id in replacement.nodes:
		if not _records.has(id):
			_records[id] = {"evidence": {}, "report": {}}
	_known_catalogue = candidate
	_directory = replacement
	_rebuild_route_index()
	configuration.replace_known_directory(replacement)
	# No new transaction, service request, or byte accounting here.
	_invalidate_local()

# Evaluate queued intent only after the station has refreshed local reservations
# and links. Cancel invalid requests without starting exchanges or spending time.
func reconcile_queued_after_revision() -> void:
	for id in _queries.duplicate():
		if _best(id, "STATUS", true, false, true).is_empty():
			_queries.erase(id)
			_query_notices[id] = "%s / QUERY INTERRUPTED: DIRECTORY REVISION" % id
			_event("STATUS", "STATUS", "DIRECTORY REVISION", "", id)
	for id in _manual.duplicate():
		if _best(id, "VERIFY", false, false, true, true).is_empty():
			_manual.erase(id)
			_query_notices[id] = "%s / VERIFY INTERRUPTED: DIRECTORY REVISION" % id
			_event("VERIFY", "VERIFY", "DIRECTORY REVISION", "", id)
	# Like manual requests, remote intent must be reconciled at this
	# zero-time transaction boundary, not silently start a new exchange.
	# Keep jobs whose verified routes still fit, even if presently busy.
	for id in remote_services.queued_ids():
		var request: Dictionary = remote_services.jobs[id].request
		if not _directory.nodes.has(request.target) or _remote_best(request, false).is_empty():
			_finish_remote_queued(id, "NO VERIFIED ROUTE")

# Convert descriptors from local equipment owners using only the known directory.
# Configuration identity deliberately excludes transient readiness/LOS.
func connection_bindings(descriptors: Array[Dictionary]) -> Dictionary:
	var result := {}
	for descriptor in descriptors:
		var binding := ConnectionRecords.binding(_directory, descriptor.uplink,
			descriptor.target, descriptor.rack, descriptor.get("channel", ""), descriptor.get("transmitter", ""))
		if not binding.is_empty():
			result[binding.uplink] = binding
	return result

# Called with fresh station-owned descriptors, never UI-supplied equipment.
func activate_connection_bridge(uplink: String, nodes: Array, edges: Array, bindings: Dictionary) -> String:
	var binding: Dictionary = bindings.get(uplink, {})
	if binding.is_empty():
		return ""
	var key := configuration.activate_bridge(binding, nodes, edges, bindings)
	if not key.is_empty():
		_clear_path_cache()
	return key

# A local bridge operation never mutates its shared remote connections.
func change_local_bridge(key: String, remove: bool) -> bool:
	var bridge := configuration.bridge_reading(key)
	if bridge.is_empty():
		return false
	var accepted := configuration.remove_bridge(key) if remove else configuration.disable_bridge(key)
	if accepted:
		var uplink: String = bridge.binding.uplink
		var target: String = bridge.binding.target if bridge.orbital_hops.is_empty() else bridge.orbital_hops[-1][2]
		_event("BRIDGE", "REMOVE" if remove else "DISABLED", "LOCAL APPLIED", uplink, target)
		_invalidate_service_uplink(uplink)
		if _chain_active(uplink):
			var chain: Dictionary = _chains[uplink]
			var identity := ConnectionRecords.bridge_identity(_directory, chain.binding, chain.path.nodes, chain.path.edges)
			if identity.get("key", "") == key:
				_stop_chain(uplink, "INTERRUPTED")
		_invalidate_local()
	return accepted

func bridge_readings() -> Dictionary:
	var result := {}
	for key in configuration.export_records().bridges:
		var bridge := configuration.bridge_reading(key)
		if not bridge.is_empty():
			result[key] = bridge
	return result

func has_connection_intent(uplink: String) -> bool:
	return configuration.has_active_intent(uplink)

# Invalidate evidence on deliberate binding change even if the same
# path could later become eligible again.
func _invalidate_service_uplink(uplink: String) -> void:
	for id in _directory.nodes:
		for evidence in _records[id].evidence.values():
			if evidence.path.uplink == uplink and evidence.outcome == "REACHABLE":
				evidence.outcome = "INTERRUPTED"
				evidence.outcome_at = _now
	if _pending.has(uplink):
		_finish(uplink, "INTERRUPTED")

func reconcile_connection_bindings(bindings: Dictionary) -> void:
	for uplink in _bindings:
		if bindings.get(uplink, {}) != _bindings[uplink]:
			_invalidate_service_uplink(uplink)
	_bindings = bindings.duplicate(true)
	configuration.reconcile_bindings(bindings)
	_clear_path_cache()
	for uplink in _control.keys():
		if bindings.get(uplink, {}) != _control[uplink].binding:
			_interrupt_control(uplink)
	for uplink in _chains.keys():
		if _chain_active(uplink) and bindings.get(uplink, {}) != _chains[uplink].binding:
			_stop_chain(uplink, "INTERRUPTED")
	_invalidate_local()

func invalidate_connection_uplink(uplink: String) -> void:
	configuration.invalidate_uplink(uplink)
	_invalidate_service_uplink(uplink)
	_clear_path_cache()
	if _control.has(uplink):
		_interrupt_control(uplink)
	if _chain_active(uplink):
		_stop_chain(uplink, "INTERRUPTED")

func refresh_local(now: int, links: Array[Dictionary]) -> void:
	if now != _now or links != _uplinks:
		_clear_path_cache()
	_now = now
	_uplinks = links.duplicate(true)
	_invalidate_local()

func _local_link(id: String, target: String) -> Dictionary:
	for link in _uplinks:
		if link.id == id and link.target == target and link.linked:
			return link
	return {}

func _known_path_valid(path: Dictionary) -> bool:
	if force_full_path_validation_for_test:
		return reconstructed_path_valid(path, _bindings)
	# Internal paths are generated by the planner/transport or validated on
	# restore. Public explicit-path validation retains the original strict
	# shape checks even for untrusted caller-supplied values.
	var structure := _known_path_structure(path)
	if structure.is_empty():
		return false
	var link := _local_link(path.uplink, path.nodes[0])
	if link.is_empty() or int(link.rate) <= 0 or int(link.get("remaining", -1)) == 0:
		return false
	var binding: Dictionary = _bindings.get(path.uplink, {})
	if not ConnectionRecords.valid_binding(_directory, binding) or binding.uplink != path.uplink or binding.target != path.nodes[0]:
		return false
	for edge in path.edges:
		if not configuration.configured_for_use(edge) or not _predicted_edge(edge, _now):
			return false
	var hops: Array = structure.hops
	return (ConnectionRecords.terrestrial_uplink(path.uplink) and hops.is_empty()) or configuration.has_active_bridge_prefix(binding, hops)

func _known_path_structure(path: Dictionary) -> Dictionary:
	if not path.get("nodes") is Array or path.nodes.is_empty() or not path.nodes[-1] is String:
		return {}
	var key := path.hash()
	var cached: Dictionary = _path_structure_cache.get(key, {})
	if not cached.is_empty() and cached.path == path:
		return cached
	if not _valid_saved_path(path, path.nodes[-1]):
		return {}
	var hops: Array = []
	for index in range(path.edges.size()):
		var edge: String = path.edges[index]
		if ConnectionRecords.edge_kind(_directory, edge) == "ORBITAL":
			hops.append([edge, path.nodes[index], path.nodes[index + 1]])
	if _path_structure_cache.size() >= PATH_STRUCTURE_LIMIT:
		_path_structure_cache.clear()
	var structure := {"path": path.duplicate(true), "hops": hops}
	_path_structure_cache[key] = structure
	return structure

# Capture the precise dependencies of a successful ground-only proof
# at every existing invalidation boundary, not just once per timestamp.
# Pending disable/remove immediately changes confirmed membership; native
# busy/rate changes do not matter unless local link eligibility changes.
func _refresh_ground_evidence_dependencies() -> void:
	var eligible := {}
	for link in _uplinks:
		if not ConnectionRecords.terrestrial_uplink(link.id) or not link.linked or int(link.rate) <= 0 or int(link.get("remaining", -1)) >= 0:
			continue
		var binding: Dictionary = _bindings.get(link.id, {})
		if ConnectionRecords.valid_binding(_directory, binding) and binding.uplink == link.id and binding.target == link.target:
			eligible[link.id] = binding
	var dependencies := {"links": eligible, "confirmed": configuration.confirmed_edges() if not eligible.is_empty() else {}}
	if dependencies != _ground_evidence_dependencies:
		_ground_evidence_proofs.clear()
		_ground_evidence_dependencies = dependencies.duplicate(true)

func _ground_evidence_valid(key: String, path: Dictionary) -> bool:
	if force_uncached_ground_evidence_for_test or force_full_path_validation_for_test:
		return _known_path_valid(path)
	# Evidence paths are replaced with detached values on observation and
	# never edited in place. Identity is deliberately stricter than a hash
	# or path-key match: a replacement path must receive a fresh proof.
	if _ground_evidence_proofs.has(key) and is_same(_ground_evidence_proofs[key], path):
		return true
	if not _known_path_valid(path):
		return false
	if not _ground_evidence_dependencies.get("links", {}).has(path.uplink):
		return true
	for edge in path.edges:
		if not _permanent_ground_edges.has(edge):
			return true
	if _ground_evidence_proofs.size() >= GROUND_EVIDENCE_PROOF_LIMIT:
		_ground_evidence_proofs.clear()
	_ground_evidence_proofs[key] = path
	return true

func _invalidate_local() -> void:
	if profiler != null:
		profiler.begin_scope("network.invalidate_local")
	_clear_path_cache()
	if not force_uncached_ground_evidence_for_test and not force_full_path_validation_for_test:
		_refresh_ground_evidence_dependencies()
	for id in _directory.nodes:
		var records: Dictionary = _records[id].evidence
		for key in records:
			var evidence: Dictionary = records[key]
			if evidence.outcome == "REACHABLE" and not _ground_evidence_valid(key, evidence.path):
				# Reconnection or a later pass cannot resurrect old evidence.
				evidence.outcome = "INTERRUPTED"
				evidence.outcome_at = _now
	for uplink in _pending.keys():
		if not _known_path_valid(_pending[uplink].path):
			_finish(uplink, "INTERRUPTED")
	for uplink in _control.keys():
		if not _control_current(_control[uplink]):
			_interrupt_control(uplink)
	for uplink in _chains.keys():
		if _chain_active(uplink) and not _chain_current(_chains[uplink]):
			_stop_chain(uplink, "INTERRUPTED")
	if profiler != null:
		profiler.end_scope()

func _key(path: Dictionary) -> String:
	return path.uplink + "/" + "/".join(PackedStringArray(path.nodes)) + "/" + "/".join(PackedStringArray(path.edges))

func _evidence(target: String, path: Dictionary) -> Dictionary:
	return _records[target].evidence.get(_key(path), {})

func _verified(target: String, path: Dictionary) -> bool:
	var evidence := _evidence(target, path)
	return not evidence.is_empty() and evidence.outcome == "REACHABLE" and _now - int(evidence.verified_at) <= EVIDENCE_TTL and _known_path_valid(path)

# A min-heap of partial paths. Duration is nondecreasing on extension,
# window and bottleneck rate are nonincreasing. Tie-break by complete
# path identity, independent of dictionary insertion or hidden conditions.
func _label_before(a: Dictionary, b: Dictionary, window_first: bool) -> bool:
	if window_first and a.window != b.window:
		return a.window > b.window
	if a.duration != b.duration:
		return a.duration < b.duration
	if a.window != b.window:
		return a.window > b.window
	if a.path.rate != b.path.rate:
		return a.path.rate > b.path.rate
	return a.key < b.key

func _heap_push(heap: Array[Dictionary], label: Dictionary, window_first: bool) -> void:
	var index := heap.size()
	heap.append(label)
	while index > 0:
		var parent := (index - 1) >> 1
		if not _label_before(label, heap[parent], window_first):
			break
		heap[index] = heap[parent]
		index = parent
	heap[index] = label

func _heap_pop(heap: Array[Dictionary], window_first: bool) -> Dictionary:
	var first: Dictionary = heap[0]
	var last: Dictionary = heap.pop_back()
	if heap.is_empty():
		return first
	var index := 0
	while index * 2 + 1 < heap.size():
		var child := index * 2 + 1
		if child + 1 < heap.size() and _label_before(heap[child + 1], heap[child], window_first):
			child += 1
		if not _label_before(heap[child], last, window_first):
			break
		heap[index] = heap[child]
		index = child
	heap[index] = last
	return first

func _make_label(path: Dictionary, remaining: int, kind: String, stage: int = 0) -> Dictionary:
	# Continuous windows sort above every finite window; retain -1 separately
	# for exact minimum-window propagation.
	return {"path": path, "remaining": remaining,
		"window": 9223372036854775807 if remaining < 0 else remaining,
		"duration": _duration(path, kind), "key": _key(path), "stage": stage}

# Shared extension boundary for bounded, feasible and selected-prefix
# searches. All use only known topology, confirmed intent and predictions.
func _extensions(label: Dictionary, kind: String, allowed: Dictionary, scope: Dictionary,
		fit_only: bool) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var path: Dictionary = label.path
	var tail: String = path.nodes[-1]
	if not _directory.nodes[tail].forward:
		return result
	var hops: Array = scope.get("orbital_hops", [])
	for id in _adjacency[tail]:
		if not allowed.get(id, false):
			continue
		var edge: Dictionary = _directory.edges[id]
		var next: String = edge.b if edge.a == tail else edge.a
		if next in path.nodes:
			continue
		var stage: int = label.stage
		if ConnectionRecords.edge_kind(_directory, id) == "ORBITAL":
			if stage >= hops.size() or hops[stage] != [id, tail, next]:
				continue
			stage += 1
		var contact := _predicted_remaining(id, _now)
		if contact == 0:
			continue
		var remaining: int = label.remaining
		if contact >= 0:
			remaining = contact if remaining < 0 else mini(remaining, contact)
		var child: Dictionary = path.duplicate(true)
		child.nodes.append(next)
		child.edges.append(id)
		child.rate = mini(int(child.rate), int(edge.rate))
		child.latency += int(edge.latency)
		var extended := _make_label(child, remaining, kind, stage)
		# A partial path that cannot fit cannot become feasible by extension.
		if not fit_only or _duration_fits(extended.remaining, extended.duration):
			result.append(extended)
	return result

func _source_label(link: Dictionary, kind: String) -> Dictionary:
	return _make_label({"uplink": link.id, "nodes": [link.target], "edges": [],
		"rate": int(link.rate), "latency": int(link.get("latency", 1))},
		int(link.get("remaining", -1)), kind)

func _retain_label(result: Dictionary, label: Dictionary) -> void:
	var tail: String = label.path.nodes[-1]
	if not result.has(tail):
		result[tail] = {}
	result[tail][label.key] = label.path

# Each scope contains confirmed edges and one explicit orbital sequence.
func _collect_candidates(link: Dictionary, kind: String, quota: int, window_first: bool,
		result: Dictionary, scope: Dictionary, fit_only: bool = false,
		seed: Dictionary = {}) -> void:
	var source := _source_label(link, kind) if seed.is_empty() else _make_label(seed.path, seed.remaining, kind, seed.stage)
	if fit_only and not _duration_fits(source.remaining, source.duration):
		return
	var heap: Array[Dictionary] = []
	_heap_push(heap, source, window_first)
	var accepted := {}
	var allowed: Dictionary = scope.confirmed
	while not heap.is_empty():
		var label := _heap_pop(heap, window_first)
		var tail: String = label.path.nodes[-1]
		var stage: int = label.stage
		var state_key := "%s/%d" % [tail, stage]
		var count: int = accepted.get(state_key, 0)
		if count >= quota:
			continue
		accepted[state_key] = count + 1
		_retain_label(result, label)
		for child in _extensions(label, kind, allowed, scope, fit_only):
			var next: String = child.path.nodes[-1]
			var next_key := "%s/%d" % [next, int(child.stage)]
			if int(accepted.get(next_key, 0)) < quota:
				_heap_push(heap, child, window_first)

# Current known contact minimum, independent of actual configuration.
func _candidate_window(path: Dictionary, link: Dictionary) -> int:
	var remaining: int = link.get("remaining", -1)
	for edge in path.edges:
		var contact := _predicted_remaining(edge, _now)
		if contact >= 0:
			remaining = contact if remaining < 0 else mini(remaining, contact)
	return remaining

func _candidate_fits(path: Dictionary, link: Dictionary, kind: String) -> bool:
	var remaining := _candidate_window(path, link)
	return _duration_fits(remaining, _duration(path, kind))

# For unordered graphs, metric dominance is sufficient for feasibility:
# a dominating prefix has no greater latency, no lower bottleneck rate,
# and no shorter contact. If its continuation revisits a node, removing
# that cycle cannot worsen these metrics. Never use this dominance across
# ordered orbital stages, where removing a cycle could omit required hops.
func _dominates(a: Dictionary, b: Dictionary) -> bool:
	return a.path.latency <= b.path.latency and a.path.rate >= b.path.rate and a.window >= b.window

func _collect_feasible(link: Dictionary, kind: String, missing: Dictionary,
		result: Dictionary, scope: Dictionary) -> void:
	var source := _source_label(link, kind)
	if not _duration_fits(source.remaining, source.duration):
		return
	var heap: Array[Dictionary] = []
	_heap_push(heap, source, false)
	var fronts := {}
	var allowed: Dictionary = scope.confirmed
	while not heap.is_empty() and not missing.is_empty():
		var label := _heap_pop(heap, false)
		var tail: String = label.path.nodes[-1]
		var front: Array = fronts.get(tail, [])
		var dominated := false
		for previous in front:
			if _dominates(previous, label):
				dominated = true
				break
		if dominated:
			continue
		for index in range(front.size() - 1, -1, -1):
			if _dominates(label, front[index]):
				front.remove_at(index)
		front.append(label)
		fronts[tail] = front
		if missing.has(tail):
			_retain_label(result, label)
			missing.erase(tail)
		for child in _extensions(label, kind, allowed, scope, true):
			_heap_push(heap, child, false)

# Reverse reachability on the relaxed (node, ordered-hop stage) graph.
# This deliberately ignores prior visits and is only a necessary condition
# for a simple path. It rules out disconnected prefixes before backtracking.
func _selected_predecessors(scope: Dictionary, target: String, required_stage: int) -> Dictionary:
	var reachable := {}
	var queue: Array[Dictionary] = [{"node": target, "stage": required_stage}]
	var head := 0
	var hops: Array = scope.orbital_hops
	reachable["%s/%d" % [target, required_stage]] = true
	while head < queue.size():
		var current: Dictionary = queue[head]
		head += 1
		var node: String = current.node
		var stage: int = current.stage
		for id in _adjacency[node]:
			if not scope.confirmed.has(id) or not _predicted_edge(id, _now):
				continue
			var edge: Dictionary = _directory.edges[id]
			var previous: String = edge.b if edge.a == node else edge.a
			if not _directory.nodes[previous].forward:
				continue
			var previous_stage := stage
			if ConnectionRecords.edge_kind(_directory, id) == "ORBITAL":
				if stage <= 0 or hops[stage - 1] != [id, previous, node]:
					continue
				previous_stage -= 1
			var key := "%s/%d" % [previous, previous_stage]
			if not reachable.has(key):
				reachable[key] = true
				queue.append({"node": previous, "stage": previous_stage})
	return reachable

# A selected bridge may need a different simple-path history to complete
# its ordered sequence. Search only for a missing selected prefix (or a
# missing feasible continuation), never enumerate all global routes.
# Depth-first work is limited to the explicit scope; fail quickly if a
# required orbital edge is unconfirmed or outside its contact window.
func _find_selected_path(link: Dictionary, scope: Dictionary, target: String,
		required_stage: int, kind: String, fit_only: bool) -> Dictionary:
	var hops: Array = scope.orbital_hops
	for index in range(required_stage):
		var id: String = hops[index][0]
		if not scope.confirmed.has(id) or not _predicted_edge(id, _now):
			return {}
	var source := _source_label(link, kind)
	if fit_only and not _duration_fits(source.remaining, source.duration):
		return {}
	var reachable := _selected_predecessors(scope, target, required_stage)
	if not reachable.has("%s/0" % link.target):
		return {}
	var stack: Array[Dictionary] = [source]
	while not stack.is_empty():
		var label: Dictionary = stack.pop_back()
		var tail: String = label.path.nodes[-1]
		var stage: int = label.stage
		if tail == target:
			if stage == required_stage:
				return label
			# A simple path cannot return to its destination.
			continue
		var children := _extensions(label, kind, scope.confirmed, scope, fit_only)
		# Prefer shorter extensions, with stable identity tie-break. Reject
		# early visits to mandatory future nodes: they cannot be revisited.
		children.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _label_before(a, b, false))
		for index in range(children.size() - 1, -1, -1):
			var child: Dictionary = children[index]
			var progress: int = child.stage
			if progress > required_stage or not reachable.has("%s/%d" % [child.path.nodes[-1], progress]):
				continue
			var possible := true
			for future in range(progress, required_stage):
				var hop: Array = hops[future]
				if hop[2] in child.path.nodes or (hop[1] in child.path.nodes and (future != progress or hop[1] != child.path.nodes[-1])):
					possible = false
					break
			if possible:
				stack.append(child)
	return {}

# Keep every valid prefix of a recovered witness, not just its final
# destination. Reconstruct the rate/latency from current known inputs.
func _retain_witness(result: Dictionary, witness: Dictionary, link: Dictionary, kind: String) -> void:
	var prefix: Dictionary = _source_label(link, kind).path
	_retain_label(result, _make_label(prefix, _candidate_window(prefix, link), kind))
	for index in range(witness.path.edges.size()):
		var id: String = witness.path.edges[index]
		var edge: Dictionary = _directory.edges[id]
		var child: Dictionary = prefix.duplicate(true)
		child.nodes.append(witness.path.nodes[index + 1])
		child.edges.append(id)
		child.rate = mini(int(child.rate), int(edge.rate))
		child.latency += int(edge.latency)
		_retain_label(result, _make_label(child, _candidate_window(child, link), kind))
		prefix = child

func _has_prefix(paths: Dictionary, edge: String, link: Dictionary, kind: String) -> bool:
	for path in paths.values():
		if edge in path.edges and (kind.is_empty() or _candidate_fits(path, link, kind)):
			return true
	return false

# Merge one selected scope at a time: an alternative from a different
# bridge cannot suppress recovery of an explicitly selected prefix.
func _search_scope(link: Dictionary, result: Dictionary, scope: Dictionary) -> void:
	var selected := {}
	_collect_candidates(link, "VERIFY", VERIFY_LABELS, false, selected, scope)
	_collect_candidates(link, "STATUS", STATUS_LABELS, false, selected, scope)
	_collect_candidates(link, "VERIFY", WINDOW_LABELS, true, selected, scope)
	var hops: Array = scope.get("orbital_hops", [])
	for index in range(hops.size()):
		var hop: Array = hops[index]
		var target: String = hop[2]
		if _has_prefix(selected.get(target, {}), hop[0], link, ""):
			continue
		var witness := _find_selected_path(link, scope, target, index + 1, "VERIFY", false)
		if not witness.is_empty():
			# Preserve the recovered path and its onward forwarding options.
			_retain_witness(selected, witness, link, "VERIFY")
			_collect_candidates(link, "VERIFY", VERIFY_LABELS, false, selected, scope, false, witness)
			_collect_candidates(link, "STATUS", STATUS_LABELS, false, selected, scope, false, witness)
			_collect_candidates(link, "VERIFY", WINDOW_LABELS, true, selected, scope, false, witness)
	for kind in ["VERIFY", "STATUS"]:
		var missing := {}
		for target in selected:
			var fits := false
			for path in selected[target].values():
				if _candidate_fits(path, link, kind):
					fits = true
					break
			if not fits:
				missing[target] = true
		if hops.is_empty():
			if not missing.is_empty():
				_collect_feasible(link, kind, missing, selected, scope)
		else:
			if not missing.is_empty():
				_collect_candidates(link, kind, 1, false, selected, scope, true)
			for index in range(hops.size()):
				var hop: Array = hops[index]
				var target: String = hop[2]
				if _has_prefix(selected.get(target, {}), hop[0], link, kind):
					continue
				var witness := _find_selected_path(link, scope, target, index + 1, kind, true)
				if not witness.is_empty():
					_retain_witness(selected, witness, link, kind)
					_collect_candidates(link, kind, 1, false, selected, scope, true, witness)
			# A feasible bridge prefix alone does not guarantee feasible
			# onward forwarding. Recover missing fit at previewed targets
			# in the same scope, only if the ordinary fit pass failed.
			for target in missing:
				var found := false
				for path in selected.get(target, {}).values():
					if _candidate_fits(path, link, kind):
						found = true
						break
				if found:
					continue
				for stage in range(hops.size() + 1):
					var continuation := _find_selected_path(link, scope, target, stage, kind, true)
					if not continuation.is_empty():
						_retain_witness(selected, continuation, link, kind)
						_collect_candidates(link, kind, 1, false, selected, scope, true, continuation)
						break
	for target in selected:
		if not result.has(target):
			result[target] = {}
		result[target].merge(selected[target], true)

# Share a single derived candidate index across destinations. The ordinary
# passes remain bounded; feasibility recovery adds at most one candidate
# per missing target and kind in an unordered scope.
func _build_path_cache() -> void:
	_path_cache.clear()
	var candidates := _reconstruct_candidates(_bindings)
	for target in candidates:
		var indexed := {}
		for path in candidates[target]:
			indexed[_key(path)] = path
		_path_cache[target] = indexed
	_path_cache_ready = true

# Pure batch planning from confirmed configuration and explicit bridges.
func reconstructed_candidates(bindings: Dictionary) -> Dictionary:
	# The public planner remains detached even when a scope is reused.
	return _reconstruct_candidates(bindings).duplicate(true)

func _merge_scope(result: Dictionary, selected: Dictionary) -> void:
	for target in selected:
		if not result.has(target):
			result[target] = {}
		result[target].merge(selected[target], true)

# The permanent configured ground component often has only one path
# from this uplink to each reachable node. Build those paths once, without
# repeating VERIFY/STATUS/window searches. Parallel edges and reconvergent
# paths are alternatives, so discard this local result and use the general
# planner. Non-forwarding destinations terminate traversal as usual.
# Only derived paths are returned; this never establishes a connection.
func _collect_permanent_ground_tree(link: Dictionary, ground: Dictionary) -> Dictionary:
	var source := _source_label(link, "VERIFY")
	var labels: Array[Dictionary] = [source]
	var seen := {link.target: true}
	var head := 0
	while head < labels.size():
		var label: Dictionary = labels[head]
		head += 1
		var path: Dictionary = label.path
		var tail: String = path.nodes[-1]
		if not _directory.nodes[tail].forward:
			continue
		var parent_edge: String = "" if path.edges.is_empty() else path.edges[-1]
		for id in _adjacency[tail]:
			if not ground.has(id) or id == parent_edge:
				continue
			var edge: Dictionary = _directory.edges[id]
			var next: String = edge.b if edge.a == tail else edge.a
			if seen.has(next):
				return {}
			seen[next] = true
			var child: Dictionary = path.duplicate(true)
			child.nodes.append(next)
			child.edges.append(id)
			child.rate = mini(int(child.rate), int(edge.rate))
			child.latency += int(edge.latency)
			labels.append(_make_label(child, -1, "VERIFY"))
	# Match the initial general VERIFY heap pass's stable insertion order.
	# Each extension has strictly greater latency and cannot increase rate.
	labels.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _label_before(a, b, false))
	var selected := {}
	for label in labels:
		_retain_label(selected, label)
	return selected

func _ground_candidates(link: Dictionary, binding: Dictionary, confirmed: Dictionary, result: Dictionary) -> void:
	# Empty-hop terrestrial scope cannot traverse an orbital edge. Timed
	# ground fixtures or finite native contact keep the original search.
	var ground := {}
	var permanent := int(link.get("remaining", -1)) < 0
	for edge in confirmed:
		if _permanent_ground_edges.has(edge):
			ground[edge] = true
		elif ConnectionRecords.edge_kind(_directory, edge) == "GROUND":
			permanent = false
	if not permanent or force_uncached_ground_scopes_for_test:
		_search_scope(link, result, {"confirmed": confirmed, "orbital_hops": []})
		return
	# Exact structural inputs, not hash equality. Duration ranking depends
	# on the formatted sequence width even for a permanent route.
	var key := {"binding": binding.duplicate(true), "rate": link.rate,
		"latency": link.get("latency", 1), "width": maxi(6, str(_sequence + 1).length()),
		"confirmed": ground}
	var cached: Dictionary = _ground_scope_cache.get(link.id, {})
	if cached.is_empty() or cached.key != key:
		var selected := _collect_permanent_ground_tree(link, ground)
		if selected.is_empty():
			_search_scope(link, selected, {"confirmed": ground, "orbital_hops": []})
		cached = {"key": key, "selected": selected}
		_ground_scope_cache[link.id] = cached
	_merge_scope(result, cached.selected)

func _reconstruct_candidates(bindings: Dictionary) -> Dictionary:
	if profiler != null:
		profiler.begin_scope("network.path_reconstruct")
	var confirmed := configuration.confirmed_edges()
	var result := {}
	for link in _uplinks:
		if not link.linked or int(link.rate) <= 0 or int(link.get("remaining", -1)) == 0:
			continue
		var binding: Dictionary = bindings.get(link.id, {})
		if not ConnectionRecords.valid_binding(_directory, binding) or binding.uplink != link.id or binding.target != link.target:
			continue
		if ConnectionRecords.terrestrial_uplink(link.id):
			_ground_candidates(link, binding, confirmed, result)
		for bridge in configuration.active_bridges(binding):
			var scope := {"confirmed": confirmed, "orbital_hops": bridge.orbital_hops}
			_search_scope(link, result, scope)
	for target in result.keys():
		result[target] = result[target].values()
	# Internal paths are read-only derived values. Transport, observations and
	# public candidate projections detach before retaining/exposing paths.
	if profiler != null:
		profiler.end_scope()
	return result

# Revalidate any retained or selected path at the next transport boundary.
# This is eligibility, NOT proof of reception. An existing verified path
# need not appear in the bounded candidate set to remain eligible. The
# transport must pin its equipment/activation identity separately; this
# check alone does not establish continuity across a deliberate rebind.
func reconstructed_path_valid(path: Dictionary, bindings: Dictionary) -> bool:
	if not path.get("nodes") is Array or path.nodes.is_empty() or not path.nodes[-1] is String:
		return false
	if not _valid_saved_path(path, path.nodes[-1]):
		return false
	var link := _local_link(path.uplink, path.nodes[0])
	if link.is_empty() or int(link.rate) <= 0 or int(link.get("remaining", -1)) == 0:
		return false
	var binding: Dictionary = bindings.get(path.uplink, {})
	if not ConnectionRecords.valid_binding(_directory, binding) or binding.uplink != path.uplink or binding.target != path.nodes[0]:
		return false
	var hops: Array = []
	for index in range(path.edges.size()):
		var edge: String = path.edges[index]
		if not configuration.configured_for_use(edge) or not _predicted_edge(edge, _now):
			return false
		if ConnectionRecords.edge_kind(_directory, edge) == "ORBITAL":
			hops.append([edge, path.nodes[index], path.nodes[index + 1]])
	if ConnectionRecords.terrestrial_uplink(path.uplink) and hops.is_empty():
		return true
	for bridge in configuration.active_bridges(binding):
		if hops.size() <= bridge.orbital_hops.size() and hops == bridge.orbital_hops.slice(0, hops.size()):
			return true
	return false

# Internal delivery check for the subsequent timed exchange engine only.
# Do not call from candidate ranking, preview, or presentation. Actual
# configuration is independent of observed configuration and physical RF.
func reconstructed_path_deliverable(path: Dictionary, bindings: Dictionary) -> bool:
	if not reconstructed_path_valid(path, bindings):
		return false
	for edge in path.edges:
		if _world.configured_edge_state(edge) != "ENABLED":
			return false
	return _actual(path)

# Construct an exact explicitly selected path from current local equipment
# and known definitions. Caller never supplies rate, latency or remote truth.
# A preview may contain unconfirmed or out-of-contact hops; the transport
# eligibility boundary below rejects them as appropriate.
func _selected_connection_path(binding: Dictionary, nodes: Array, edges: Array, bindings: Dictionary) -> Dictionary:
	if not ConnectionRecords.valid_binding(_directory, binding) or bindings.get(binding.uplink, {}) != binding:
		return {}
	if nodes.is_empty() or nodes.size() != edges.size() + 1 or nodes[0] != binding.target or not nodes[-1] is String:
		return {}
	var link := _local_link(binding.uplink, binding.target)
	if link.is_empty() or int(link.rate) <= 0 or int(link.get("remaining", -1)) == 0:
		return {}
	var rate: int = link.rate
	var latency: int = link.get("latency", 1)
	for id in edges:
		if not id is String or not _directory.edges.has(id):
			return {}
		var edge: Dictionary = _directory.edges[id]
		rate = mini(rate, int(edge.rate))
		latency += int(edge.latency)
	var path := {"uplink": binding.uplink, "nodes": nodes.duplicate(true),
		"edges": edges.duplicate(true), "rate": rate, "latency": latency}
	return path if _valid_saved_path(path, nodes[-1]) else {}

# Nonmutating chain preview. ENABLED may establish several successive hops;
# DISABLED/REMOVE concern only the final selected edge, reached via the prefix.
# A zero-edge satellite selection is an activation-only preview, not a mutation.
# Neither preview nor its returned binding constitutes an accepted command.
func connection_chain_preview(uplink: String, nodes: Array, edges: Array, desired: String,
		bindings: Dictionary) -> Dictionary:
	if desired not in ConnectionRecords.DESIRED_STATES:
		return {}
	if edges.is_empty() and (desired != "ENABLED" or ConnectionRecords.terrestrial_uplink(uplink)):
		return {}
	var binding: Dictionary = bindings.get(uplink, {})
	var path := _selected_connection_path(binding, nodes, edges, bindings)
	if path.is_empty():
		return {}
	var steps: Array[Dictionary] = []
	var prefix_confirmed := true
	var prefix_contact := true
	var link := _local_link(uplink, binding.target)
	for index in range(edges.size()):
		var id: String = edges[index]
		var observation := configuration.edge_reading(id)
		var operation: Dictionary = observation.operation
		var record: Dictionary = observation.configuration
		var confirmed := configuration.configured_for_use(id)
		var selected_action: String = desired if index == edges.size() - 1 else "ENABLED"
		var action_required: bool = not confirmed if selected_action == "ENABLED" else record.get("observed", "") != selected_action or selected_action == "REMOVE"
		# Nonfinal steps in a disable/remove path are prerequisites only.
		var prerequisite := desired != "ENABLED" and index < edges.size() - 1
		var state := "CONFIRMED" if confirmed else "REQUIRED"
		if prerequisite and not confirmed:
			state = "PREFIX REQUIRED"
		elif not operation.is_empty():
			state = "RETRY" if operation.request.desired == selected_action and operation.phase in ["QUEUED", "UNCERTAIN"] else "PENDING"
		elif selected_action != "ENABLED":
			state = "ABSENT" if record.is_empty() else ("REQUIRED" if action_required else "CONFIRMED")
		var contact := _predicted_remaining(id, _now)
		prefix_contact = prefix_contact and contact != 0
		steps.append({"edge": id, "from": nodes[index], "to": nodes[index + 1],
			"state": state, "desired": selected_action, "prerequisite": prerequisite,
			"prefix_confirmed": prefix_confirmed, "contact_available": prefix_contact,
			"observed": record.get("observed", "UNKNOWN"), "remaining": contact})
		prefix_confirmed = prefix_confirmed and confirmed
	return {"binding": binding.duplicate(true), "path": path, "desired": desired,
		"steps": steps, "remaining": _candidate_window(path, link),
		"native_busy": bool(link.get("busy", true))}

# Internal control-plane eligibility, deliberately separate from ordinary
# forwarding. Every hop before the final candidate must be confirmed.
# The explicit selection can traverse its own confirmed orbital prefix
# before the completed bridge is activated; no implicit bridge discovery.
# Caller supplies the pinned selection binding and fresh owner bindings.
# Busy/rack arbitration and actual attempt identity are transport duties.
func connection_control_path(binding: Dictionary, nodes: Array, edges: Array,
		bindings: Dictionary) -> Dictionary:
	if edges.is_empty():
		return {}
	var path := _selected_connection_path(binding, nodes, edges, bindings)
	if path.is_empty():
		return {}
	for index in range(edges.size()):
		var id: String = edges[index]
		if not _predicted_edge(id, _now):
			return {}
		if index < edges.size() - 1 and not configuration.configured_for_use(id):
			return {}
	return path

# Delivery-only check: the final candidate is exempt from logical ENABLED
# on both request and ACK, including after a remote disable/remove commits.
# All earlier edges must still be actually enabled and physically usable.
# No result of this method is exposed as preflight or a received ACK.
func connection_control_deliverable(binding: Dictionary, nodes: Array, edges: Array,
		bindings: Dictionary) -> bool:
	var path := connection_control_path(binding, nodes, edges, bindings)
	if path.is_empty():
		return false
	for index in range(edges.size() - 1):
		if _world.configured_edge_state(edges[index]) != "ENABLED":
			return false
	return _actual(path)

# Fictional protocol frames: deterministic UTF-8 arrays with explicit type,
# edge, operation identity and action; ACK also carries result and commit time.
# Byte offsets refer to these exact frames, not a nominal packet size.
static func _control_request_size(request: Dictionary) -> int:
	return JSON.stringify(["CONFIG", request.edge, request.sequence, request.desired]).to_utf8_buffer().size()

static func _control_ack_size(ack: Dictionary) -> int:
	return JSON.stringify(["CONFIG ACK", ack.edge, ack.sequence, ack.desired, ack.state, ack.committed_at]).to_utf8_buffer().size()

# Submit exactly one selected candidate hop (the last edge). Busy uplinks
# reject without creating intent. Explicit retries use the same unresolved
# operation identity; this does not implement automatic retry policy.
func begin_connection_exchange(uplink: String, nodes: Array, edges: Array, desired: String,
		bindings: Dictionary) -> bool:
	if _chain_active(uplink):
		return false
	return _begin_control(uplink, nodes, edges, desired, bindings)

func _begin_control(uplink: String, nodes: Array, edges: Array, desired: String,
		bindings: Dictionary, chain_id: int = 0) -> bool:
	if desired not in ConnectionRecords.DESIRED_STATES or _control.has(uplink) or (_pending.has(uplink) and _pending[uplink].kind != "VERIFY"):
		return false
	var binding: Dictionary = bindings.get(uplink, {})
	var path := connection_control_path(binding, nodes, edges, bindings)
	if path.is_empty():
		return false
	var link := _local_link(uplink, binding.target)
	if link.get("busy", true):
		return false
	var edge: String = edges[-1]
	var operation: Dictionary = configuration.edge_reading(edge).operation
	if not operation.is_empty():
		if operation.phase not in ["QUEUED", "UNCERTAIN"] or operation.request.desired != desired:
			return false
	else:
		if configuration.request_change(edge, desired).is_empty():
			return false
	var request := configuration.dispatch(edge, _now)
	if request.is_empty():
		return false
	operation = configuration.edge_reading(edge).operation
	if _pending.has(uplink):
		_finish(uplink, "INTERRUPTED")
	_control[uplink] = {"binding": binding.duplicate(true), "path": path,
		"request": request, "attempt": int(operation.attempt), "started_at": _now,
		"chain_id": chain_id, "phase": "TX", "bytes": 0, "transit_ticks": 0, "reply_wait_ticks": 0, "turn_tick": -1, "last_rx_tick": -1,
		"request_lost": false, "reply_lost": false, "ack": {}}
	# A newly pending disable/remove immediately invalidates other control
	# prefixes. No time, bytes, or actual mutation are advanced by submit.
	_invalidate_local()
	return true

func _control_current(transaction: Dictionary) -> bool:
	var binding: Dictionary = transaction.binding
	var path: Dictionary = transaction.path
	# Current binding continuity is reconciled separately at equipment
	# transitions. This check is for local link, prefix and attempt identity.
	if connection_control_path(binding, path.nodes, path.edges, {binding.uplink: binding}).is_empty():
		return false
	var operation: Dictionary = configuration.edge_reading(transaction.request.edge).get("operation", {})
	return not operation.is_empty() and operation.phase == "IN_FLIGHT" and operation.request == transaction.request and operation.attempt == transaction.attempt

func _interrupt_control(uplink: String, outcome: String = "INTERRUPTED", finish_chain: bool = true) -> void:
	var transaction: Dictionary = _control[uplink]
	var request: Dictionary = transaction.request
	configuration.interrupt(request.edge, request.sequence, transaction.attempt)
	_transport_delivery_cache.clear()
	_event("CONTROL", request.desired, outcome, uplink, transaction.path.nodes[-1], request.edge, request.sequence)
	_control.erase(uplink)
	if finish_chain and _chain_active(uplink):
		_end_chain(uplink, "UNCERTAIN")

# No hidden payload or drop flags in presentation. A missing transaction
# is not proof of success; consult the local operation and observation.
func connection_exchange_readings() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for uplink in _control:
		var tr: Dictionary = _control[uplink]
		var total := _control_ack_size(tr.ack) if tr.phase == "RX" else _control_request_size(tr.request)
		result.append({"uplink": uplink, "edge": tr.request.edge, "sequence": tr.request.sequence,
			"attempt": tr.attempt, "phase": tr.phase, "bytes": tr.bytes, "total": total,
			"elapsed_seconds": _now - int(tr.started_at)})
	return result

func _chain_active(uplink: String) -> bool:
	return _chains.has(uplink) and _chains[uplink].status == "ACTIVE"

func _chain_action(chain: Dictionary) -> String:
	return chain.desired if int(chain.next_index) == chain.path.edges.size() - 1 else "ENABLED"

# Completed prefix is checked at each command and elapsed boundary. Future
# contacts are not required until their selected step is reached.
func _chain_current(chain: Dictionary) -> bool:
	var binding: Dictionary = chain.binding
	var path: Dictionary = chain.path
	var current := _selected_connection_path(binding, path.nodes, path.edges, {binding.uplink: binding})
	if current.is_empty():
		return false
	for index in range(int(chain.next_index)):
		var edge: String = path.edges[index]
		if not configuration.configured_for_use(edge) or not _predicted_edge(edge, _now):
			return false
	if int(chain.next_index) < path.edges.size():
		return _predicted_edge(path.edges[chain.next_index], _now)
	return true

func _end_chain(uplink: String, status: String) -> void:
	var chain: Dictionary = _chains[uplink]
	chain.status = status
	chain.ended_at = _now
	_event("CHAIN", chain.desired, status, uplink, chain.path.nodes[-1], "", chain.id)

func _stop_chain(uplink: String, status: String) -> void:
	if not _chain_active(uplink):
		return
	if _control.has(uplink):
		_interrupt_control(uplink, "CANCELED" if status == "CANCELED" else "INTERRUPTED", false)
		# Interruption after dispatch leaves unresolved local intent. Log
		# one terminal chain outcome, never imply rollback on cancellation.
		_end_chain(uplink, "CANCELED" if status == "CANCELED" else "UNCERTAIN")
		return
	_end_chain(uplink, status)

# Skip only already-confirmed prerequisites. New mutations start strictly
# in order, and a pending mutation never counts as completed.
func _skip_confirmed(chain: Dictionary) -> void:
	while int(chain.next_index) < chain.path.edges.size():
		var edge: String = chain.path.edges[chain.next_index]
		if _chain_action(chain) != "ENABLED" or not configuration.configured_for_use(edge) or not _predicted_edge(edge, _now):
			break
		chain.next_index += 1

func _finish_chain(uplink: String) -> void:
	var chain: Dictionary = _chains[uplink]
	if chain.desired == "ENABLED":
		if not _chain_current(chain):
			_end_chain(uplink, "INTERRUPTED")
			return
		var identity := ConnectionRecords.bridge_identity(_directory, chain.binding, chain.path.nodes, chain.path.edges)
		if not identity.is_empty():
			if configuration.activate_bridge(chain.binding, chain.path.nodes, chain.path.edges, {uplink: chain.binding}).is_empty():
				_end_chain(uplink, "INTERRUPTED")
				return
	_clear_path_cache()
	_end_chain(uplink, "COMPLETE")

# Pure admission check shared by the preview and submission. Only current
# local binding, configuration, predicted geometry and occupancy are used.
# Future unestablished hops are not required to remain in contact yet.
func _prepare_chain(uplink: String, nodes: Array, edges: Array, desired: String,
		bindings: Dictionary) -> Dictionary:
	if desired not in ConnectionRecords.DESIRED_STATES:
		return {"reason": "UNKNOWN COMMAND"}
	if _chain_active(uplink) or _control.has(uplink):
		return {"reason": "CONTROL OPERATION ACTIVE"}
	if _pending.has(uplink) and _pending[uplink].kind != "VERIFY":
		return {"reason": "STATUS EXCHANGE ACTIVE" if _pending[uplink].kind == "STATUS" else "REMOTE EXCHANGE ACTIVE"}
	var binding: Dictionary = bindings.get(uplink, {})
	if not ConnectionRecords.valid_binding(_directory, binding):
		return {"reason": "NO VALID EQUIPMENT BINDING"}
	var link := _local_link(uplink, binding.target)
	if link.is_empty() or int(link.get("rate", 0)) <= 0 or int(link.get("remaining", -1)) == 0:
		return {"reason": "LOCAL UPLINK UNAVAILABLE"}
	if edges.is_empty() and (desired != "ENABLED" or ConnectionRecords.terrestrial_uplink(uplink)):
		return {"reason": "SELECT A DESTINATION"}
	var preview := connection_chain_preview(uplink, nodes, edges, desired, bindings)
	if preview.is_empty():
		return {"reason": "INVALID OR WITHDRAWN PATH"}
	if preview.native_busy:
		return {"reason": "NATIVE TRANSFER BUSY"}
	var path: Dictionary = preview.path
	var chain := {"id": _chain_sequence + 1, "binding": preview.binding, "path": path,
		"desired": desired, "next_index": 0, "status": "ACTIVE",
		"started_at": _now, "ended_at": -1}
	_skip_confirmed(chain)
	if not _chain_current(chain):
		for step in range(mini(int(chain.next_index) + 1, edges.size())):
			if not _predicted_edge(edges[step], _now):
				return {"reason": "%s / NO PREDICTED CONTACT" % edges[step]}
		return {"reason": "CONTROL PREFIX UNAVAILABLE"}
	var index: int = chain.next_index
	if index == edges.size():
		if desired != "ENABLED" or ConnectionRecords.bridge_identity(_directory, binding, nodes, edges).is_empty():
			return {"reason": "NO CONFIGURATION CHANGE REQUIRED"}
	else:
		if desired != "ENABLED" and index != edges.size() - 1:
			return {"reason": "%s / PREFIX NOT CONFIRMED" % edges[index]}
		var edge: String = edges[index]
		var action := _chain_action(chain)
		var reading := configuration.edge_reading(edge)
		var operation: Dictionary = reading.operation
		var record: Dictionary = reading.configuration
		if not operation.is_empty():
			if operation.phase not in ["QUEUED", "UNCERTAIN"]:
				return {"reason": "%s / MUTATION IN PROGRESS" % edge}
			if operation.request.desired != action:
				return {"reason": "%s / RESOLVE PREVIOUS MUTATION" % edge}
		elif record.is_empty() and action != "ENABLED":
			return {"reason": "%s / NO RETAINED CONFIGURATION" % edge}
		elif not record.is_empty() and record.desired == action and record.observed == action:
			return {"reason": "%s / ALREADY %s" % [edge, action]}
	return {"reason": "", "chain": chain}

func connection_chain_rejection(uplink: String, nodes: Array, edges: Array, desired: String,
		bindings: Dictionary) -> String:
	return _prepare_chain(uplink, nodes, edges, desired, bindings).reason

# Returns the monotonic selection identity, or zero on rejection.
# Transport still validates the exact mutation before committing intent.
func begin_connection_chain(uplink: String, nodes: Array, edges: Array, desired: String,
		bindings: Dictionary) -> int:
	var prepared := _prepare_chain(uplink, nodes, edges, desired, bindings)
	if not prepared.reason.is_empty():
		return 0
	var chain: Dictionary = prepared.chain
	var path: Dictionary = chain.path
	var index: int = chain.next_index
	if index < edges.size():
		if not _begin_control(uplink, nodes.slice(0, index + 2), edges.slice(0, index + 1), _chain_action(chain), bindings, chain.id):
			return 0
	_chain_sequence += 1
	_chains[uplink] = chain
	_event("CHAIN", desired, "ACCEPTED", uplink, path.nodes[-1], "", chain.id)
	if index == edges.size():
		if _pending.has(uplink):
			_finish(uplink, "INTERRUPTED")
		_finish_chain(uplink)
	return _chain_sequence

func cancel_connection_chain(uplink: String, id: int) -> bool:
	if not _chain_active(uplink) or _chains[uplink].id != id:
		return false
	_stop_chain(uplink, "CANCELED")
	return true

# Advance only after a fully received ACK accepted by the local owner.
# Subsequent hops are started at the end of the current simulation second
# and cannot spend bytes until the next interval.
func _chain_acknowledged(uplink: String) -> void:
	if not _chain_active(uplink):
		return
	var chain: Dictionary = _chains[uplink]
	chain.next_index += 1
	if chain.next_index == chain.path.edges.size():
		_finish_chain(uplink)

func _schedule_chains() -> void:
	var uplinks := _chains.keys()
	uplinks.sort()
	for uplink in uplinks:
		if not _chain_active(uplink) or _control.has(uplink):
			continue
		var chain: Dictionary = _chains[uplink]
		if not _chain_current(chain):
			_stop_chain(uplink, "INTERRUPTED")
			continue
		_skip_confirmed(chain)
		if not _chain_current(chain):
			_stop_chain(uplink, "INTERRUPTED")
			continue
		if chain.next_index == chain.path.edges.size():
			_finish_chain(uplink)
			continue
		var binding: Dictionary = chain.binding
		var link := _local_link(uplink, binding.target)
		# An ACK is consumed only on a free interval, and chains reserve
		# their uplink. Do not retain an ambiguous undispatched active step.
		if link.get("busy", true) or _pending.has(uplink):
			_stop_chain(uplink, "INTERRUPTED")
			continue
		var index: int = chain.next_index
		if not _begin_control(uplink, chain.path.nodes.slice(0, index + 2),
				chain.path.edges.slice(0, index + 1), _chain_action(chain), {uplink: binding}, chain.id):
			_stop_chain(uplink, "INTERRUPTED")

func connection_chain_readings() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var uplinks := _chains.keys()
	uplinks.sort()
	for uplink in uplinks:
		var row: Dictionary = _chains[uplink].duplicate(true)
		# Only the selected known path and progress, not transport drop
		# flags or the unreceived remote result, reach the instrument.
		result.append(row)
	return result

func _paths(target: String) -> Array[Dictionary]:
	if not _path_cache_ready:
		_build_path_cache()
	var found: Array[Dictionary] = []
	var candidates: Dictionary = _path_cache.get(target, {})
	found.assign(candidates.values())
	# A previously proven route may fall outside the bounded search's
	# selected alternatives. Preserve currently valid evidence and capacity,
	# without promoting any unobserved remote condition or rewriting history.
	if not _records.has(target):
		return found
	for key in _records[target].evidence:
		if candidates.has(key):
			continue
		var evidence: Dictionary = _records[target].evidence[key]
		if not _verified(target, evidence.path):
			continue
		var retained: Dictionary = evidence.path.duplicate(true)
		retained.rate = _capacity(retained)
		if retained.rate > 0:
			found.append(retained)
	return found

# Operator control access to a selected node. Use only currently linked
# equipment, confirmed reconstructed prefixes and exact bindings. Direct
# satellite sessions can originate explicit bridge construction before
# activation. No hidden-world checks or automatic route mutation.
func construction_access(target: String, bindings: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not _directory.nodes.has(target):
		return result
	var seen := {}
	var candidates := _paths(target)
	for link in _uplinks:
		if link.target != target:
			continue
		var binding: Dictionary = bindings.get(link.id, {})
		var direct := _selected_connection_path(binding, [target], [], bindings)
		if not direct.is_empty():
			candidates.append(direct)
	for path in candidates:
		var uplink: String = path.uplink
		var binding: Dictionary = bindings.get(uplink, {})
		if _chain_active(uplink) or _control.has(uplink):
			continue
		if not path.edges.is_empty() and not reconstructed_path_valid(path, bindings):
			continue
		var current := _selected_connection_path(binding, path.nodes, path.edges, bindings)
		if current.is_empty():
			continue
		var key := _key(current)
		if seen.has(key):
			continue
		seen[key] = true
		result.append({"binding": binding.duplicate(true), "path": {"nodes": current.nodes, "edges": current.edges}, "prefix_count": current.edges.size()})
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.prefix_count != b.prefix_count:
			return a.prefix_count < b.prefix_count
		return _key({"uplink": a.binding.uplink, "nodes": a.path.nodes, "edges": a.path.edges}) < _key({"uplink": b.binding.uplink, "nodes": b.path.nodes, "edges": b.path.edges}))
	return result

# Estimates in transport ticks. Contact windows remain whole-second
# observations: a completion in the interval ending at LOS is not eligible.
func _duration_fits(remaining: int, ticks: int) -> bool:
	return remaining < 0 or (remaining - 1) * _transport_steps >= ticks

func _byte_ticks(count: int, rate: int) -> int:
	return ceili(float(count * _transport_steps) / maxi(1, rate))

func _duration(path: Dictionary, kind: String) -> int:
	# Directory-only estimates; STATUS uses a conservative nominal reply size,
	# never the hidden remote payload. Actual transfers use actual byte lengths.
	var rate := maxi(1, int(path.rate))
	var reply := 256 if kind == "STATUS" else 16
	var request := ("%s %06d" % [kind, _sequence + 1]).to_utf8_buffer().size()
	return _byte_ticks(request, rate) + int(path.latency) * 2 + _byte_ticks(reply, rate)

func _fits(path: Dictionary, kind: String) -> bool:
	var remaining := _remaining(path)
	# A new exchange first progresses in the next station interval. No delivery at LOS.
	return _duration_fits(remaining, _duration(path, kind))

func _available(path: Dictionary) -> bool:
	var local := _local_link(path.uplink, path.nodes[0])
	return not local.is_empty() and not local.get("busy", true) and not _pending.has(path.uplink) and not _control.has(path.uplink) and not _chain_active(path.uplink)

func _cooldown(target: String, path: Dictionary) -> bool:
	var evidence := _evidence(target, path)
	return int(evidence.get("retry_at", -1)) > _now

func _better(target: String, a: Dictionary, b: Dictionary, kind: String) -> bool:
	if b.is_empty():
		return true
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
	return _best_from_paths(target, _paths(target), kind, verified_only, free_only, require_fit, exclude_inflight)

# The complete planner ordering remains the command authority. Observation
# callers can reuse the same local candidate list and short-circuit a pure
# existence check without ranking routes that cannot change the boolean.
func _best_from_paths(target: String, paths: Array[Dictionary], kind: String = "VERIFY", verified_only: bool = false, free_only: bool = false, require_fit: bool = false, exclude_inflight: bool = false, first_eligible: bool = false) -> Dictionary:
	var best: Dictionary = {}
	for path in paths:
		if verified_only and not _verified(target, path):
			continue
		if exclude_inflight and _path_in_flight(path):
			continue
		if (require_fit and not _fits(path, kind)) or (free_only and not _available(path)):
			continue
		if require_fit and _cooldown(target, path):
			continue
		if first_eligible:
			return path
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

func _query_waiting(id: String) -> bool:
	if id in _queries:
		return true
	for transaction in _pending.values():
		if transaction.target == id and transaction.kind == "STATUS":
			return true
	return false

func _can_query(id: String) -> bool:
	return not _query_waiting(id) and not _best(id, "STATUS", true, false, true).is_empty()

func service_rejection(action: String, id: String) -> String:
	if not _directory.nodes.has(id):
		return "UNKNOWN NODE"
	if action == "verify":
		if id in _manual:
			return "VERIFY ALREADY QUEUED"
		if _best(id, "VERIFY").is_empty():
			return "NO CONFIGURED ROUTE"
		if _best(id, "VERIFY", false, false, false, true).is_empty():
			return "PATH EXCHANGE ACTIVE"
		if not _can_verify(id):
			return "CONTACT WINDOW OR RETRY COOLDOWN"
	elif action == "query":
		if id in _queries:
			return "STATUS ALREADY QUEUED"
		for transaction in _pending.values():
			if transaction.target == id and transaction.kind == "STATUS":
				return "STATUS EXCHANGE ACTIVE"
		if _best(id, "STATUS", true).is_empty():
			return "NO VERIFIED ROUTE"
		if not _can_query(id):
			return "CONTACT WINDOW OR RETRY COOLDOWN"
	else:
		return "UNKNOWN COMMAND"
	return ""

func request_verify(id: String) -> bool:
	if not _directory.nodes.has(id) or not _can_verify(id):
		return false
	_manual.append(id)
	_event("VERIFY", "VERIFY", "QUEUED", "", id)
	return true

func request_status(id: String) -> bool:
	if not _directory.nodes.has(id) or not _can_query(id):
		return false
	_query_notices.erase(id)
	if id in _manual:
		_manual.erase(id)
		_event("VERIFY", "VERIFY", "SUPERSEDED", "", id)
	var path := _best(id, "STATUS", true, true, true)
	if not path.is_empty():
		_begin(id, path, "STATUS")
	else:
		_queries.append(id)
		_event("STATUS", "STATUS", "QUEUED", "", id)
	return true

# Remote jobs reuse the ordinary pending slot, rotating scheduler, byte
# opportunities and path invalidation. Ranking uses only received metadata.
func _remote_duration(path: Dictionary, request: Dictionary, partial: bool = false) -> int:
	var rate := maxi(1, _capacity(path))
	return _byte_ticks(RemoteServices.request_bytes(request), rate) + int(path.latency) * 2 + _byte_ticks(RemoteServices.estimated_response_bytes(request, partial), rate)

func _remote_best(request: Dictionary, free_only: bool) -> Dictionary:
	var best: Dictionary = {}
	var best_full := false
	var best_duration := 0
	var best_remaining := 0
	var best_rate := 0
	for path in _paths(request.target):
		if not _verified(request.target, path) or _cooldown(request.target, path) or (free_only and not _available(path)):
			continue
		var remaining := _remaining(path)
		var duration := _remote_duration(path, request)
		var full := _duration_fits(remaining, duration)
		if not full and (request.kind != "DOWNLOAD" or not _duration_fits(remaining, _remote_duration(path, request, true))):
			continue
		var window := 2147483647 if remaining < 0 else remaining
		var rate := _capacity(path)
		var better := best.is_empty() or (full and not best_full)
		if not better and full == best_full:
			if duration != best_duration:
				better = duration < best_duration
			elif window != best_remaining:
				better = window > best_remaining
			elif rate != best_rate:
				better = rate > best_rate
			else:
				better = _key(path) < _key(best)
		if better:
			best = path
			best_full = full
			best_duration = duration
			best_remaining = window
			best_rate = rate
	return best

# Detached preview of the same known-route admission/ranking used by
# UPLOAD. This is a nominal preference, not a reservation or delivery.
func weather_upload_preview(target: String) -> Dictionary:
	if not _remote_request_rejection("UPLOAD",target,WeatherPackage.ID).is_empty():
		return {}
	var request := remote_services.prepare("UPLOAD",target,WeatherPackage.ID)
	if request.is_empty():
		return {}
	var path := _remote_best(request,false)
	if path.is_empty():
		return {}
	return {"target":target,"package":WeatherPackage.ID,"code":WeatherPackage.MANIFEST.code,
		"rev":WeatherPackage.MANIFEST.rev,"name":WeatherPackage.definition().title,"size":WeatherPackage.BYTES,
		"path":_terminal_path_reading(path),"seconds":float(_remote_duration(path,request))/_transport_steps}

# Shared local preflight; never read actual remote installation state.
func _remote_request_rejection(kind: String, target: String, content: String) -> String:
	if not _directory.nodes.has(target):
		return "UNKNOWN NODE"
	if kind == "UPLOAD" and _directory.nodes[target].kind != WeatherPackage.TARGET_KIND:
		return "INCOMPATIBLE NODE CLASS"
	return remote_services.request_rejection(kind,target,content)

# No command knows remote capabilities beyond received observations.
func request_remote(kind: String, target: String, content: String = "") -> Dictionary:
	var reason := _remote_request_rejection(kind,target,content)
	if not reason.is_empty():
		return {"id": 0, "reason": reason}
	var request := remote_services.prepare(kind, target, content)
	if request.is_empty():
		return {"id": 0, "reason": "INVALID REQUEST"}
	if _remote_best(request, false).is_empty():
		return {"id": 0, "reason": "NO VERIFIED ROUTE OR INSUFFICIENT WINDOW"}
	var id := remote_services.enqueue(request, _now)
	if id > 0:
		_event("REMOTE", kind, "QUEUED", "", target, "", id)
		_schedule_remote()
	return {"id": id, "reason": "" if id > 0 else "REQUEST REJECTED"}

func resume_remote(id: int) -> bool:
	var request := remote_services.resume_request(id)
	if request.is_empty() or not _directory.nodes.has(request.target) or _remote_best(request, false).is_empty():
		return false
	if not remote_services.resume(id, _now):
		return false
	_event("REMOTE", request.kind, "QUEUED", "", request.target, "", id)
	_schedule_remote()
	return true

func cancel_remote(id: int) -> bool:
	var job: Dictionary = remote_services.jobs.get(id, {})
	if job.is_empty() or job.state == "RECEIVED" or not _directory.nodes.has(job.request.target):
		return false
	for uplink in _pending.keys():
		if _pending[uplink].get("job_id", 0) == id:
			_finish(uplink, "CANCELED")
			return true
	_finish_remote_queued(id, "CANCELED")
	return true

func _finish_remote_queued(id: int, outcome: String) -> void:
	var request: Dictionary = remote_services.jobs[id].request
	remote_services.finish(id, outcome, {}, _now)
	_event("REMOTE", request.kind, outcome, "", request.target, "", id)

func _schedule_remote() -> void:
	if remote_services.jobs.is_empty():
		return
	for id in remote_services.queued_ids():
		var request: Dictionary = remote_services.jobs[id].request
		if not _directory.nodes.has(request.target) or _remote_best(request, false).is_empty():
			_finish_remote_queued(id, "NO VERIFIED ROUTE")
			continue
		var path := _remote_best(request, true)
		if path.is_empty():
			continue
		remote_services.start(id)
		_begin(request.target, path, request.kind, true, id)

# Background work shares the exact application transport and free-path
# ranking. A cheap gate limits offline attempts to every five seconds;
# there is no scan of unrelated nodes or new route probing.
func _schedule_weather() -> void:
	if not _world.has_weather_delivery() or _world.weather_attempt_active() or _now % WEATHER_DISPATCH_PERIOD != 0 or remote_services.jobs.size() >= RemoteServices.JOB_LIMIT - 1:
		return
	var free := false
	for link in _uplinks:
		if link.linked and int(link.rate) > 0 and not link.busy and not _pending.has(link.id) and not _control.has(link.id) and not _chain_active(link.id):
			free = true
			break
	if not free:
		return
	var outbox := _world.weather_delivery_candidates()
	var sources := outbox.keys()
	sources.sort_custom(func(a: String,b: String) -> bool:
		return outbox[a].issued_at < outbox[b].issued_at if outbox[a].issued_at != outbox[b].issued_at else a < b)
	for source in sources:
		if not _directory.nodes.has(source) or _directory.nodes[source].kind != WeatherPackage.TARGET_KIND:
			continue
		var report: Dictionary = outbox[source]
		var request := {"kind":"WEATHER","target":source,"content":report.id,"size":report.size,"offset":0}
		var path := _remote_best(request,true)
		if path.is_empty():
			continue
		if not _world.pin_weather_attempt(source,report):
			return
		var id := remote_services.enqueue_weather(report,_now)
		if id <= 0:
			_world.finish_weather_attempt(source,report.id,false)
			return
		_begin(source,path,"WEATHER",false,id)
		return

# Add live transport fields to a detached job row, never to the retained
# service ledger. Both the aggregate and selected-node projections agree.
func _add_job_transport_reading(job: Dictionary, transaction: Dictionary) -> void:
	job["path"] = _terminal_path_reading(transaction.path)
	job["phase"] = transaction.phase
	job["bytes"] = transaction.bytes
	job["total"] = transaction.total

func remote_readings() -> Dictionary:
	var result := remote_services.readings(_directory.nodes)
	for uplink in _pending:
		var tr: Dictionary = _pending[uplink]
		if tr.has("job_id"):
			_add_job_transport_reading(result.jobs[tr.job_id], tr)
	return result

func _begin(id: String, path: Dictionary, kind: String, manual: bool = false, job_id: int = 0) -> void:
	# Search estimates use the nominal formatted next request size. A change
	# in its digit width changes ranking even at the same simulation time.
	var previous_width := maxi(6, str(_sequence + 1).length())
	_sequence += 1
	if maxi(6, str(_sequence + 1).length()) != previous_width:
		_clear_path_cache()
	var key := _key(path)
	var evidence: Dictionary = _records[id].evidence
	if not evidence.has(key):
		evidence[key] = {"path": path.duplicate(true), "verified_at": -1,
			"attempt_at": -1, "outcome_at": -1, "outcome": "KNOWN", "retry_at": -1}
	evidence[key].attempt_at = _now
	_pending[path.uplink] = {"target": id, "kind": kind, "path": path.duplicate(true),
		"sequence": _sequence, "phase": "TX", "bytes": 0,
		"total": ("%s %06d" % [kind, _sequence]).to_utf8_buffer().size(),
		"started_at": _now, "transit_ticks": 0, "reply_wait_ticks": 0, "turn_tick": -1, "last_rx_tick": -1,
		"request_lost": false, "reply_lost": false, "report": {}, "operator": manual or kind == "STATUS"}
	if job_id > 0:
		_pending[path.uplink]["job_id"] = job_id
		_pending[path.uplink].total = RemoteServices.request_bytes(remote_services.jobs[job_id].request)
		_event("REMOTE", kind, "STARTED", path.uplink, id, "", job_id)
	elif manual or kind == "STATUS":
		_event(kind, kind, "STARTED", path.uplink, id, "", _sequence)

func _finish(uplink: String, outcome: String) -> void:
	var transaction: Dictionary = _pending[uplink]
	var record: Dictionary = _records[transaction.target]
	var evidence: Dictionary = record.evidence[_key(transaction.path)]
	# An accepted document proves the request/response round trip at its
	# complete response header, not anew at the end of a long inbound stream.
	var header_verified: bool = outcome == "REACHABLE" and transaction.kind == "DOWNLOAD" and transaction.report.accepted
	# A deliberate cancellation is not a new negative path observation.
	if outcome != "CANCELED" and not header_verified:
		evidence.outcome = outcome
		evidence.outcome_at = _now
	if transaction.kind == "STATUS":
		_query_notices[transaction.target] = "%s / QUERY %s" % [transaction.target, "ACKNOWLEDGED" if outcome == "REACHABLE" else outcome]
	if outcome == "REACHABLE":
		if not header_verified:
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
	if transaction.has("job_id"):
		var request: Dictionary = remote_services.jobs[transaction.job_id].request
		var result := remote_services.finish(transaction.job_id, outcome, transaction.report, _now)
		if transaction.kind == "WEATHER" and result != "RECEIVED":
			if not _world.finish_weather_attempt(transaction.target,request.content,false):
				push_error("Missing pinned weather attempt")
		_event("REMOTE", transaction.kind, result, uplink, transaction.target, "", transaction.job_id)
	elif transaction.operator:
		_event(transaction.kind, transaction.kind, "ACKNOWLEDGED" if outcome == "REACHABLE" else outcome, uplink, transaction.target, "", transaction.sequence)
	_pending.erase(uplink)

# All routed directions share the same byte budget on each remote edge.
# Only TX/RX spend capacity; abstract round-trip transit itself is latency.
# Apportion an integer B/s grant across slices without losing the remainder
# or accumulating unused capacity. Shared edges spend the same bidirectional
# grant; a full five-slice second offers exactly the original integer rate.
func _slice_bytes(rate: int) -> int:
	if _transport_steps == 1:
		return rate
	return floori(float(rate * (_transport_slice + 1)) / _transport_steps) - floori(float(rate * _transport_slice) / _transport_steps)

func _transport_tick() -> int:
	return (_now - 1) * _transport_steps + _transport_slice + 1

func _tick_second(tick: int) -> int:
	return ceili(float(tick) / _transport_steps)

func _byte_opportunity(path: Dictionary, local: Dictionary, budgets: Dictionary) -> int:
	var count := _slice_bytes(int(local.rate))
	for edge in path.edges:
		count = mini(count, int(budgets.get(edge, _slice_bytes(int(_directory.edges[edge].rate)))))
	return count

func _spend(path: Dictionary, budgets: Dictionary, count: int) -> void:
	for edge in path.edges:
		budgets[edge] = int(budgets.get(edge, _slice_bytes(int(_directory.edges[edge].rate)))) - count

func _advance_pending(uplink: String, budgets: Dictionary) -> void:
	var transaction: Dictionary = _pending[uplink]
	var path: Dictionary = transaction.path
	var local := _local_link(uplink, path.nodes[0])
	var actual: bool
	if _transport_delivery_cache.has(uplink) and not force_uncached_transport_delivery_for_test:
		actual = _transport_delivery_cache[uplink]
	else:
		actual = reconstructed_path_deliverable(path, _bindings)
		if not force_uncached_transport_delivery_for_test:
			_transport_delivery_cache[uplink] = actual
	if transaction.phase == "TRANSIT":
		if transaction.transit_ticks < int(path.latency):
			transaction.request_lost = transaction.request_lost or not actual
		else:
			transaction.reply_lost = transaction.reply_lost or not actual
		# Propagation continues while the local processor is busy.
		transaction.transit_ticks += 1
		if transaction.transit_ticks == int(path.latency):
			transaction.turn_tick = _transport_tick()
		if transaction.transit_ticks == int(path.latency) and not transaction.request_lost:
			if transaction.has("job_id"):
				transaction.report = _world.remote_service_reply(remote_services.jobs[transaction.job_id].request, _now)
			else:
				transaction.report = _world.status_payload(transaction.target, transaction.sequence, _now)
			transaction.reply_lost = transaction.report.is_empty()
		if transaction.transit_ticks >= int(path.latency) * 2:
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
			_record_interval_bytes(uplink, "tx", count, path)
			transaction.request_lost = transaction.request_lost or not actual
			if transaction.bytes == transaction.total:
				transaction.phase = "TRANSIT"
		"WAIT REPLY", "RX":
			if transaction.request_lost or transaction.reply_lost or transaction.report.is_empty():
				transaction.reply_wait_ticks += 1
				if transaction.reply_wait_ticks >= REPLY_TIMEOUT * _transport_steps:
					_finish(uplink, "NO REPLY")
				return
			if transaction.phase == "WAIT REPLY":
				transaction.phase = "RX"
				if transaction.has("job_id"):
					transaction.total = RemoteServices.response_bytes(remote_services.jobs[transaction.job_id].request, transaction.report)
				else:
					transaction.total = int(transaction.report.text.to_utf8_buffer().size()) if transaction.kind == "STATUS" else ("ACK %06d" % transaction.sequence).to_utf8_buffer().size()
				transaction.bytes = 0
			var count := mini(opportunity, int(transaction.total) - int(transaction.bytes))
			_spend(path, budgets, count)
			transaction.bytes += count
			_record_interval_bytes(uplink, "rx", count, path)
			transaction.reply_wait_ticks = 0
			transaction.last_rx_tick = _transport_tick()
			if transaction.has("job_id"):
				remote_services.receive_progress(transaction.job_id, transaction.report, transaction.bytes, _now)
				if transaction.kind == "DOWNLOAD" and transaction.report.accepted and transaction.bytes - count < RemoteServices.FRAME_BYTES and transaction.bytes >= RemoteServices.FRAME_BYTES:
					var evidence := _evidence(transaction.target, path)
					evidence.outcome = "REACHABLE"
					evidence.outcome_at = _now
					evidence.verified_at = _now
					evidence.retry_at = -1
					evidence.path = path.duplicate(true)
			if transaction.bytes == transaction.total:
				_finish(uplink, "REACHABLE")

# Same interval/latency convention as native routed VERIFY/STATUS. Local
# bytes are observable even when a hidden fault drops the request. Actual
# state is consulted only here, never by command acceptance or previews.
func _advance_control(uplink: String, budgets: Dictionary) -> void:
	var tr: Dictionary = _control[uplink]
	var path: Dictionary = tr.path
	var binding: Dictionary = tr.binding
	var local := _local_link(uplink, path.nodes[0])
	var actual: bool
	if _transport_delivery_cache.has(uplink) and not force_uncached_transport_delivery_for_test:
		actual = _transport_delivery_cache[uplink]
	else:
		if not _control_current(tr):
			_interrupt_control(uplink)
			return
		actual = connection_control_deliverable(binding, path.nodes, path.edges, {uplink: binding})
		if not force_uncached_transport_delivery_for_test:
			_transport_delivery_cache[uplink] = actual
	if tr.phase == "TRANSIT":
		if int(tr.transit_ticks) < int(path.latency):
			tr.request_lost = tr.request_lost or not actual
		else:
			tr.reply_lost = tr.reply_lost or not actual
		tr.transit_ticks += 1
		if tr.transit_ticks == path.latency:
			tr.turn_tick = _transport_tick()
		if tr.transit_ticks == path.latency and not tr.request_lost:
			tr.ack = _world.receive_connection_request(tr.request, _now)
			_transport_delivery_cache.clear()
			tr.reply_lost = tr.ack.is_empty()
		if tr.transit_ticks == int(path.latency) * 2:
			tr.phase = "WAIT REPLY"
		return
	if tr.phase in ["WAIT REPLY", "RX"]:
		tr.reply_lost = tr.reply_lost or not actual
	if local.get("busy", true):
		return
	var opportunity := _byte_opportunity(path, local, budgets)
	if opportunity <= 0:
		return
	if tr.phase == "TX":
		var total := _control_request_size(tr.request)
		var count := mini(opportunity, total - int(tr.bytes))
		_spend(path, budgets, count)
		_record_interval_bytes(uplink, "tx", count, path)
		tr.bytes += count
		tr.request_lost = tr.request_lost or not actual
		if tr.bytes == total:
			tr.phase = "TRANSIT"
		return
	if tr.request_lost or tr.reply_lost or tr.ack.is_empty():
		tr.reply_wait_ticks += 1
		if tr.reply_wait_ticks >= REPLY_TIMEOUT * _transport_steps:
			_interrupt_control(uplink, "NO ACK")
		return
	if tr.phase == "WAIT REPLY":
		tr.phase = "RX"
		tr.bytes = 0
	var total := _control_ack_size(tr.ack)
	var count := mini(opportunity, total - int(tr.bytes))
	_spend(path, budgets, count)
	_record_interval_bytes(uplink, "rx", count, path)
	tr.bytes += count
	tr.reply_wait_ticks = 0
	tr.last_rx_tick = _transport_tick()
	if tr.bytes == total:
		if configuration.receive_ack(tr.ack, _now):
			_transport_delivery_cache.clear()
			_event("CONTROL", tr.request.desired, "ACKNOWLEDGED", uplink, path.nodes[-1], tr.request.edge, tr.request.sequence)
			_control.erase(uplink)
			_clear_path_cache()
			_chain_acknowledged(uplink)
		else:
			_interrupt_control(uplink)

func _schedule_manual() -> void:
	# Requests stay queued while the path is busy, but cancel when no suitable
	# path remains. Other destinations are not blocked by the queue head.
	for id in _queries.duplicate():
		if _best(id, "STATUS", true, false, true).is_empty():
			_queries.erase(id)
			var expired := not _best(id, "STATUS", true).is_empty()
			_query_notices[id] = "%s / QUERY %s" % [id, "EXPIRED: INSUFFICIENT WINDOW" if expired else "INTERRUPTED: NO VERIFIED ROUTE"]
			_event("STATUS", "STATUS", "INSUFFICIENT WINDOW" if expired else "NO VERIFIED ROUTE", "", id)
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
			_event("VERIFY", "VERIFY", "EXPIRED OR DEFERRED" if expired else "NO PATH", "", id)
			continue
		var path := _best(id, "VERIFY", false, true, true, true)
		if not path.is_empty():
			_manual.erase(id)
			_begin(id, path, "VERIFY", true)

func _schedule_auto() -> void:
	# Selection order: urgency, attempt age,
	# then the existing VERIFY tie-break only within the same destination.
	# Neither evidence age nor the ranking gates inspect actual conditions.
	while true:
		var free := {}
		for link in _uplinks:
			if link.linked and int(link.rate) > 0 and not link.busy and not _pending.has(link.id) and not _control.has(link.id) and not _chain_active(link.id):
				free[link.id] = true
		if free.is_empty():
			return
		if not _path_cache_ready:
			_build_path_cache()
		var selected := ""
		var best: Dictionary = {}
		var best_key := ""
		var best_urgent := false
		var best_order := 0
		var best_verified := false
		var best_duration := 0
		var best_remaining := 0
		for id in _directory.nodes:
			var candidates: Dictionary = _path_cache.get(id, {})
			var records: Dictionary = _records[id].evidence
			# Preserve _paths(): candidates first in their existing insertion
			# order, then still-verified retained alternatives in evidence order.
			var keys := candidates.keys()
			for key in records:
				if not candidates.has(key):
					keys.append(key)
			for key in keys:
				var evidence: Dictionary = records.get(key, {})
				var attempted: int = evidence.get("attempt_at", -1)
				if (attempted >= 0 and _now - attempted < VERIFY_PERIOD) or int(evidence.get("retry_at", -1)) > _now:
					continue
				var verified_at: int = evidence.get("verified_at", -1)
				# This is only a potential verification until current path
				# validity has been established by _remaining below.
				var verified: bool = evidence.get("outcome", "") == "REACHABLE" and _now - verified_at <= EVIDENCE_TTL
				var retained: bool = not candidates.has(key)
				if retained and not verified:
					continue
				var path: Dictionary = evidence.path if retained else candidates[key]
				if not free.has(path.uplink) or not _available(path):
					continue
				var urgent := verified and verified_at + EVIDENCE_TTL - _now <= VERIFY_PERIOD
				var order := verified_at + EVIDENCE_TTL if urgent else attempted
				# A strictly worse primary rank cannot replace a valid winner.
				# Equal rank at another destination keeps the earlier node.
				if not best.is_empty():
					if best_urgent and not urgent:
						continue
					if urgent == best_urgent and (order > best_order or (order == best_order and id != selected)):
						continue
				var remaining := _remaining(path)
				if remaining == 0:
					continue
				if retained:
					# _paths() derives the live capacity for retained paths.
					# Do not alter the evidence-owned path.
					var rate := _capacity(path)
					if rate <= 0:
						continue
					path = path.duplicate(true)
					path.rate = rate
				var duration := _duration(path, "VERIFY")
				if not _duration_fits(remaining, duration):
					continue
				var better := best.is_empty() or (urgent and not best_urgent) or (urgent == best_urgent and order < best_order)
				if not better and urgent == best_urgent and order == best_order and id == selected:
					# Both paths passed the same current validity and fit
					# boundary, so repeating _verified/_remaining is redundant.
					if verified != best_verified:
						better = verified
					elif duration != best_duration:
						better = duration < best_duration
					elif remaining != best_remaining:
						better = remaining < 0 or (best_remaining >= 0 and remaining > best_remaining)
					elif path.rate != best.rate:
						better = int(path.rate) > int(best.rate)
					else:
						better = key < best_key
				if better:
					selected = id
					best = path
					best_key = key
					best_urgent = urgent
					best_order = order
					best_verified = verified
					best_duration = duration
					best_remaining = remaining
		if best.is_empty():
			return
		_begin(selected, best, "VERIFY")

func _record_interval_bytes(uplink: String, direction: String, count: int, path: Dictionary) -> void:
	if count <= 0:
		return
	if not _interval_uplink_bytes.has(uplink):
		_interval_uplink_bytes[uplink] = {"tx": 0, "rx": 0}
	_interval_uplink_bytes[uplink][direction] += count
	# The selected path is an intended route for TX, not proof of remote
	# delivery. No hidden actual-world outcome enters this projection.
	# Aggregate slices into the existing whole-second observation contract.
	for sample in _route_traffic:
		if sample.uplink == uplink and sample.direction == direction and sample.nodes == path.nodes and sample.edges == path.edges:
			sample.bytes += count
			return
	_route_traffic.append({"uplink": uplink, "nodes": path.nodes.duplicate(), "edges": path.edges.duplicate(), "direction": direction, "bytes": count})

func route_traffic() -> Dictionary:
	return {"interval_end": _route_traffic_interval, "routes": _route_traffic.duplicate(true)}

func interval_bytes() -> Dictionary:
	return _interval_uplink_bytes.duplicate(true)

func advance_interval(now: int, links: Array[Dictionary]) -> void:
	_interval_uplink_bytes.clear()
	_route_traffic.clear()
	_route_traffic_interval = now
	refresh_local(now, links)
	_transport_delivery_cache.clear()
	_last_edge_bytes = _zero_edge_bytes.duplicate()
	# Only active transport is substepped. Native occupancy, RF/geometry and
	# dependency observations are those of this authorized station interval.
	# No new route search, station update or automatic dispatch per slice.
	var active := _pending.keys()
	active.append_array(_control.keys())
	active.sort()
	if not active.is_empty():
		if profiler != null:
			profiler.begin_scope("network.exchange_advance")
		for slice in range(_transport_steps):
			if _pending.is_empty() and _control.is_empty():
				break
			_transport_slice = slice
			var budgets := {}
			for i in range(active.size()):
				var uplink: String = active[posmod(i + _rotation, active.size())]
				if _control.has(uplink):
					_advance_control(uplink, budgets)
				elif _pending.has(uplink):
					_advance_pending(uplink, budgets)
			_rotation = posmod(_rotation + 1, active.size())
			for edge in budgets:
				_last_edge_bytes[edge] += _slice_bytes(int(_directory.edges[edge].rate)) - int(budgets[edge])
		if profiler != null:
			profiler.end_scope()
	else:
		_rotation = 0
	_transport_slice = 0
	_transport_delivery_cache.clear()
	_schedule_chains()
	_schedule_manual()
	if profiler != null:
		profiler.begin_scope("network.schedule_remote")
	_schedule_remote()
	_schedule_weather()
	if profiler != null:
		profiler.end_scope()
		profiler.begin_scope("network.schedule_auto")
	_schedule_auto()
	if profiler != null:
		profiler.end_scope()

func _capacity(path: Dictionary) -> int:
	var link := _local_link(path.uplink, path.nodes[0])
	var rate: int = link.get("rate", 0)
	for edge in path.edges:
		rate = mini(rate, int(_directory.edges[edge].rate))
	return rate

# Detached transport/terminal projection. The local rate is the currently
# linked/negotiated capacity, and remote rates come from the known directory.
# Neither shared byte budgets nor hidden delivery/health enter this diagnosis.
func _terminal_path_reading(path: Dictionary) -> Dictionary:
	if path.is_empty():
		return {}
	var result := path.duplicate(true)
	result["latency_seconds"] = float(path.latency) / _transport_steps
	var link := _local_link(path.uplink,path.nodes[0])
	var local_rate: int = link.get("rate",0)
	if local_rate <= 0:
		result["rate"] = 0
		result["capacity_detail"] = {}
		return result
	var segments: Array[Dictionary] = [{"kind":"NATIVE","id":path.uplink,"from":"MERIDIAN","to":path.nodes[0],"rate":local_rate}]
	var rate := local_rate
	for i in range(path.edges.size()):
		var id: String = path.edges[i]
		var edge: Dictionary = _directory.edges.get(id,{})
		if edge.is_empty() or int(edge.get("rate",0)) <= 0:
			result["capacity_detail"] = {}
			return result
		var edge_rate: int = edge.rate
		var band: String = edge.get("band","X-LINK" if edge.has("crosslink") else ("SAT" if edge.has("orbital_id") else "LINK"))
		segments.append({"kind":band,"id":id,"from":path.nodes[i],"to":path.nodes[i+1],"rate":edge_rate})
		rate = mini(rate,edge_rate)
	var limiting: Array[Dictionary] = []
	for segment in segments:
		if segment.rate == rate:
			limiting.append(segment)
	result["rate"] = rate
	result["capacity_detail"] = {"uplink_rate":local_rate,"rate":rate,"segments":segments,"limiting":limiting}
	return result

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

# COMMS needs only the latest successful operator exchange per column.
# Ignore automatic probes, canceled jobs and partial transfers. The bounded
# event log survives navigation and restore without another history store.
func comms_exchange_readings() -> Dictionary:
	var result := {"pending": pending_exchange_readings()}
	for i in range(_events.size() - 1, -1, -1):
		var event: Dictionary = _events[i]
		var received: bool = event.kind == "REMOTE" and event.outcome == "RECEIVED"
		var acknowledged: bool = event.kind in ["STATUS", "VERIFY"] and event.outcome == "ACKNOWLEDGED"
		if not received and not acknowledged:
			continue
		var key := "last_download" if event.action == "DOWNLOAD" else "last_exchange"
		if not result.has(key):
			result[key] = event.duplicate()
			if result.has("last_exchange") and result.has("last_download"):
				break
	return result

## Detached progress only; COMMS does not need route searches or topology.
func pending_exchange_readings() -> Array[Dictionary]:
	var progress: Array[Dictionary] = []
	for uplink in _pending:
		var transaction: Dictionary = _pending[uplink]
		var row := {"uplink": uplink}
		for key in ["target", "kind", "sequence", "phase", "bytes", "total", "operator"]:
			row[key] = transaction[key]
		row["elapsed_seconds"] = _now - int(transaction.started_at)
		row["transit_seconds"] = float(mini(int(transaction.transit_ticks), int(transaction.path.latency) * 2)) / _transport_steps
		row["reply_wait_seconds"] = float(transaction.reply_wait_ticks) / _transport_steps
		progress.append(row)
	return progress

# One-node projection for the local remote instrument; do not rebuild
# the whole NETWORK map or expose any actual remote conditions.
func known_remote_node(id: String) -> bool:
	return _directory.nodes.has(id)

# One status classifier for full registers, terminal and map. The map can
# omit candidate ranking when no evidence exists or a verified route wins.
func _node_route_summary(id: String, paths: Array[Dictionary], full: bool = true) -> Dictionary:
	var record: Dictionary = _records[id]
	if not full and record.evidence.is_empty():
		return {"status": "KNOWN", "verified_at": -1, "path": {}, "candidate": {}}
	# _better ranks verified paths ahead of every unverified path for
	# VERIFY. The overall winner is therefore also the verified-only
	# winner when verified; there is no need to rank the same list twice.
	var candidate := _best_from_paths(id, paths)
	var verified_path: Dictionary = candidate if not candidate.is_empty() and _verified(id, candidate) else {}
	if not full and not verified_path.is_empty():
		candidate = {}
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
	return {"status": status, "verified_at": latest, "path": verified_path, "candidate": candidate}

func _node_reading(id: String, full: bool = true) -> Dictionary:
	var record: Dictionary = _records[id]
	# One ephemeral list for this coherent reading, never cached across
	# commands/publications or handed out in the detached result.
	var query_waiting := _query_waiting(id)
	var paths: Array[Dictionary] = []
	if full or not record.evidence.is_empty() or not query_waiting:
		paths = _paths(id)
	var route := _node_route_summary(id, paths, full)
	var can_query := not query_waiting and not _best_from_paths(id, paths, "STATUS", true, false, true, false, true).is_empty()
	var status: String = route.status
	var latest: int = route.verified_at
	var candidate: Dictionary = route.candidate
	var verified_path: Dictionary = route.path
	var observation := _status_observation(record)
	if not full:
		return {"definition": _directory.nodes[id].duplicate(true), "status": status,
			"path": verified_path.duplicate(true), "report": record.report.duplicate(true),
			"equipment_observation": observation, "can_query": can_query}
	return {"definition": _directory.nodes[id].duplicate(true), "status": status,
		"verified_at": latest, "path": verified_path.duplicate(true), "candidate": candidate.duplicate(true),
		"report": record.report.duplicate(true),
		"route_observations": _route_observations(id), "equipment_observation": observation,
		"services": {"STATUS": {"configuration": "ON DEMAND", "data_quality": observation.quality}},
		"can_verify": not id in _manual and not _best_from_paths(id, paths, "VERIFY", false, false, true, true, true).is_empty(), "can_query": can_query,
		"remaining": _remaining(verified_path if status == "REACHABLE" else candidate)}

# Detached drawing-only projection. Retain all known node identities and
# exact displayed status/path, not command eligibility, candidate lists,
# service reports or event history. The docked map uses the same drawing
# contract as NETWORK, including other destinations and in-progress chains.

# Derive only current footprints from the immutable known pass metadata.
# No mutable world state, route evidence or equipment readings participate.
# Do not publish schedules or cache across known-catalogue replacement.
func _coverage_readings() -> Dictionary:
	if _coverage_time != _now:
		_coverage_time = _now
		_coverage_cache.clear()
		var coverage: Dictionary = _directory.get("coverage", {})
		if not coverage.is_empty():
			for id in coverage.passes:
				var passes: Array[Dictionary] = coverage.passes[id]
				# V09 terrain adds 480 display units on either side of the
				# unchanged commissioned datum. This is footprint projection only.
				var spans := Sweep.active_spans(passes,_now,float(coverage.width),-480.0,Sweep.MAP_WIDTH+480.0)
				if not spans.is_empty():
					_coverage_cache[id] = spans
	return _coverage_cache.duplicate(true)

func map_readings() -> Dictionary:
	if profiler != null:
		profiler.begin_scope("network.map_readings")
	var nodes := {}
	for id in _directory.nodes:
		var paths: Array[Dictionary] = []
		if not _records[id].evidence.is_empty():
			paths = _paths(id)
		var route := _node_route_summary(id, paths, false)
		nodes[id] = {"definition": _directory.nodes[id].duplicate(true),
			"status": route.status, "path": route.path.duplicate(true)}
	var edges := {}
	for id in _directory.edges:
		var definition: Dictionary = _directory.edges[id]
		var edge := {"a": definition.a, "b": definition.b,
			"configured": configuration.configured_for_use(id),
			"connection": configuration.edge_reading(id),
			"predicted": _predicted_edge(id, _now)}
		for field in ["orbital_id", "crosslink", "band"]:
			if definition.has(field):
				edge[field] = definition[field]
		edges[id] = edge
	var result := {"nodes": nodes, "edges": edges, "uplinks": _uplinks.duplicate(true),
		"control_pending": connection_exchange_readings(), "chains": connection_chain_readings(),
		"bindings": _bindings.duplicate(true), "bridges": bridge_readings(), "now": _now}
	if _world.has_authored_manifest():
		result["authored_layout"] = true
		result["monitoring_posts"] = _world.known_monitoring_posts()
		result["native_candidates"] = _world.known_local_links()
		result["leo_coverage"] = _coverage_readings()
	if profiler != null:
		profiler.end_scope()
	return result

func _weather_upload_readings(only_target: String = "") -> Dictionary:
	# Bounded journal and local receipts only; never inspect actual installation.
	# A focused terminal projects only its target, not every retained ACK.
	var result := {}
	for event in _events:
		if (only_target.is_empty() or event.target==only_target) and event.kind == "REMOTE" and event.action == "UPLOAD" and _directory.nodes.has(event.target):
			result[event.target] = {"caption":"UNCONFIRMED / "+str(event.outcome)}
	for job in remote_services.jobs.values():
		if (only_target.is_empty() or job.request.target==only_target) and job.request.kind == "UPLOAD" and _directory.nodes.has(job.request.target):
			result[job.request.target] = {"caption":str(job.state)}
	var targets: Array = remote_services.observations.keys() if only_target.is_empty() else [only_target]
	for target in targets:
		if not _directory.nodes.has(target):
			continue
		var ack: Dictionary = remote_services.observations.get(target,{}).get("UPLOAD",{})
		if not ack.is_empty():
			result[target] = {"caption":"ACK CONFIRMED","received_at":ack.received_at}
	return result

func remote_node_reading(id: String, expanded_log: bool = false) -> Dictionary:
	if not known_remote_node(id):
		return {}
	if profiler != null:
		profiler.begin_scope("network.remote_readings")
	var node := _node_reading(id, false)
	node.path = _terminal_path_reading(node.path)
	var jobs := {}
	for job_id in remote_services.jobs:
		var job: Dictionary = remote_services.jobs[job_id]
		if job.request.target == id:
			jobs[job_id] = RemoteServices.public_job(job)
	for uplink in _pending:
		var tr: Dictionary = _pending[uplink]
		if tr.target != id or not tr.has("job_id"):
			continue
		_add_job_transport_reading(jobs[tr.job_id], tr)
	var events: Array = []
	for index in range(_events.size() - 1, -1, -1):
		var event: Dictionary = _events[index]
		if event.target == id and event.kind in ["REMOTE", "STATUS", "VERIFY"]:
			events.push_front(event.duplicate(true))
			if events.size() == (24 if expanded_log else 5):
				break
	var status_progress: Dictionary = {}
	for tr in _pending.values():
		if tr.target == id and tr.kind == "STATUS":
			var path := _terminal_path_reading(tr.path)
			status_progress = {"phase": tr.phase, "bytes": tr.bytes, "total": tr.total, "path": path}
	if status_progress.is_empty() and id in _queries:
		status_progress = {"phase": "QUEUED"}
	# Actual local byte grants for exchanges addressed to this node only.
	var traffic := {"tx": 0, "rx": 0}
	for sample in _route_traffic:
		if not sample.nodes.is_empty() and sample.nodes[-1] == id:
			traffic[sample.direction] += sample.bytes
	var result := {"node": node, "observations": remote_services.observations.get(id, {}).duplicate(true),
		"jobs": jobs, "events": events, "status_progress": status_progress, "traffic": traffic,
		"weather_upload": _weather_upload_readings(id).get(id,{}),
		"weather_upload_rejection": _remote_request_rejection("UPLOAD",id,WeatherPackage.ID)}
	if profiler != null:
		profiler.end_scope()
	return result

func readings() -> Dictionary:
	if profiler != null:
		profiler.begin_scope("network.full_readings")
		profiler.begin_scope("network.readings_nodes")
	var nodes := {}
	for id in _directory.nodes:
		nodes[id] = _node_reading(id)
	if profiler != null:
		profiler.end_scope()
		profiler.begin_scope("network.readings_edges")
	# One native deep copy preserves the full existing detached row contract
	# (including nested explicit fixture windows) without per-field rebuilding.
	var edges := _edge_reading_definitions.duplicate(true)
	for id in edges:
		var edge: Dictionary = edges[id]
		var remaining := _predicted_remaining(id,_now)
		edge["configured"] = configuration.configured_for_use(id)
		edge["connection"] = configuration.edge_reading(id)
		edge["predicted"] = remaining != 0
		edge["remaining"] = remaining
	if profiler != null:
		profiler.end_scope()
		profiler.begin_scope("network.readings_registers")
	# No pending remote payload or latent fault flag reaches presentation.
	var result := {"nodes": nodes, "edges": edges, "uplinks": _uplinks.duplicate(true),
		"pending": pending_exchange_readings(), "control_pending": connection_exchange_readings(), "chains": connection_chain_readings(), "bindings": _bindings.duplicate(true), "bridges": bridge_readings(), "now": _now, "queued_queries": _queries.duplicate(),
		"query_notices": _query_notices.duplicate(true), "queued_verifies": _manual.duplicate(),
		"events": _events.duplicate(true),
		"edge_bytes_last_interval": _last_edge_bytes.duplicate(), "latency_unit_seconds": 1.0 / _transport_steps,
		"weather_uploads": _weather_upload_readings()}
	if _world.has_authored_manifest():
		result["authored_layout"] = true
		result["monitoring_posts"] = _world.known_monitoring_posts()
		result["native_candidates"] = _world.known_local_links()
		result["leo_coverage"] = _coverage_readings()
	if profiler != null:
		profiler.end_scope()
		profiler.end_scope()
	return result

# Directory geometry is reconstructed from the station-owned catalogue.
# The router owns the ordered queues, observation records and exchange state.
const SAVE_FIELDS := ["_uplinks", "_records", "_pending", "_sequence",
	"_now", "_manual", "_queries", "_query_notices", "_rotation",
	"_last_edge_bytes", "_interval_uplink_bytes", "_control", "_chains", "_chain_sequence", "_events", "_event_sequence"]
const SAVE_UPLINKS := ["HF-01", "SAT-01", "SAT-02", "SAT-LR", "VHF-01"]

func export_state() -> Dictionary:
	var snapshot := {}
	for field in SAVE_FIELDS:
		snapshot[field] = get(field)
	snapshot["connection_configuration"] = configuration.export_records()
	snapshot["remote_services"] = remote_services.export_state()
	return snapshot.duplicate(true)

# The caller supplies links derived from already restored local owners.
# Validate without running refresh_local(), scheduling or actual exchanges.
func restore_state(snapshot: Dictionary, now: int, links: Array[Dictionary], bindings: Dictionary = {}) -> bool:
	if now < 0 or snapshot.size() != SAVE_FIELDS.size() + 2 or not snapshot.get("connection_configuration") is Dictionary or snapshot.get("_now") != now or snapshot.get("_uplinks") != links:
		return false
	var candidate = get_script().new(_world, _known_catalogue, _scenario_fixture)
	for field in SAVE_FIELDS:
		if not snapshot.has(field) or typeof(snapshot[field]) != typeof(candidate.get(field)):
			return false
	if not candidate._valid_saved_links(links):
		return false
	# Object-free Variant decoding may return ordinary Arrays. Check element
	# types before assigning to the typed arrays owned by the router.
	for queue_name in ["_manual", "_queries"]:
		for item in snapshot[queue_name]:
			if not item is String:
				return false
	var detached := snapshot.duplicate(true)
	candidate._uplinks.assign(links.duplicate(true))
	candidate._manual.assign(detached["_manual"])
	candidate._queries.assign(detached["_queries"])
	for field in SAVE_FIELDS:
		if field not in ["_uplinks", "_manual", "_queries"]:
			candidate.set(field, detached[field])
	var historical := _directory if _scenario_fixture != null else _world.known_directory(Catalogue.new())
	if not candidate.configuration.restore_records(snapshot.connection_configuration, now, historical):
		return false
	if not candidate.configuration.consistent_remote(_world.export_connection_configuration()) or not candidate.configuration.consistent_bindings(bindings):
		return false
	candidate._bindings = bindings.duplicate(true)
	if not candidate.remote_services.restore_state(snapshot.get("remote_services"), now, historical.nodes, candidate._directory.nodes):
		return false
	# Received installation ACKs must correspond to the actual committed
	# remote owner, but an unacknowledged installation is also legitimate.
	for target in candidate.remote_services.observations:
		var ack: Dictionary = candidate.remote_services.observations[target].get("UPLOAD", {})
		if not ack.is_empty():
			var installed := _world.weather_installation(target)
			if installed.is_empty() or installed.installed_at > ack.issued_at:
				return false
	if not candidate._valid_saved_state() or not candidate._valid_saved_control(bindings) or not candidate._valid_saved_chains(bindings):
		return false
	configuration = candidate.configuration
	remote_services = candidate.remote_services
	_bindings = candidate._bindings
	_uplinks = candidate._uplinks
	_manual = candidate._manual
	_queries = candidate._queries
	for field in SAVE_FIELDS:
		if field not in ["_uplinks", "_manual", "_queries"]:
			set(field, candidate.get(field))
	_route_traffic.clear()
	_route_traffic_interval = -1
	# Restore may replace configuration, links and time on an existing owner.
	# Derived route data is not part of the save schema.
	_coverage_time = -1
	_coverage_cache.clear()
	_prediction_time = -1
	_prediction_cache.clear()
	_projected_prediction_intervals.clear()
	_path_structure_cache.clear()
	_ground_evidence_dependencies.clear()
	_ground_evidence_proofs.clear()
	_ground_scope_cache.clear()
	_clear_path_cache()
	return true

func _saved_rate_limit(uplink: String) -> int:
	match uplink:
		"HF-01": return 128 if _world.has_authored_manifest() else 96
		"VHF-01": return 2048 if _world.has_authored_manifest() else 0
		"SAT-LR": return 1024
		"SAT-01", "SAT-02": return 32768
	return 0

func _valid_saved_links(links: Array[Dictionary]) -> bool:
	var seen := {}
	for link in links:
		if link.get("id") not in SAVE_UPLINKS or seen.has(link.id) or not link.get("target") is String or not link.get("state") is String:
			return false
		for field in ["linked", "busy", "configured"]:
			if not link.get(field) is bool:
				return false
		if not link.get("rate") is int or link.rate < 0 or link.rate > _saved_rate_limit(link.id):
			return false
		if link.has("remaining") and (not link.remaining is int or link.remaining < -1):
			return false
		if link.get("latency", 1) != (2 if link.id == "SAT-LR" else 1):
			return false
		if link.linked and (link.state != "LINKED" or not link.configured or not _directory.nodes.has(link.target) or link.rate <= 0):
			return false
		seen[link.id] = true
	return true

func _valid_saved_path(path: Variant, target: String) -> bool:
	if not path is Dictionary or path.size() != 5 or path.get("uplink") not in SAVE_UPLINKS or not path.get("nodes") is Array or not path.get("edges") is Array or not path.get("rate") is int or not path.get("latency") is int:
		return false
	if path.nodes.is_empty() or path.nodes.size() != path.edges.size() + 1 or path.nodes[-1] != target:
		return false
	var seen := {}
	var latency := 2 if path.uplink == "SAT-LR" else 1
	var rate := _saved_rate_limit(path.uplink)
	for i in range(path.nodes.size()):
		var node: Variant = path.nodes[i]
		if not node is String or not _directory.nodes.has(node) or seen.has(node):
			return false
		seen[node] = true
		if i >= path.edges.size():
			continue
		var edge_id: Variant = path.edges[i]
		if not edge_id is String or not _directory.edges.has(edge_id) or not _directory.nodes[node].forward:
			return false
		var edge: Dictionary = _directory.edges[edge_id]
		var next: Variant = path.nodes[i + 1]
		if not ((edge.a == node and edge.b == next) or (edge.b == node and edge.a == next)):
			return false
		latency += int(edge.latency)
		rate = mini(rate, int(edge.rate))
	return path.latency == latency and path.rate > 0 and path.rate <= rate

func _valid_saved_report(report: Variant, target: String, received: bool, definitions: Dictionary) -> bool:
	if not report is Dictionary:
		return false
	if report.is_empty():
		return true
	if report.size() != (7 if received else 5) or report.get("source") != target or not report.get("sequence") is int or report.sequence < 1 or report.sequence > _sequence:
		return false
	if not report.get("issued_at") is int or report.issued_at < 0 or report.issued_at > _now or not report.get("text") is String or not report.get("equipment") is Dictionary:
		return false
	var equipment: Dictionary = report.equipment
	if equipment.size() != 2 or not equipment.get("functioning_sat_terminals") is int or equipment.functioning_sat_terminals < 0 or equipment.functioning_sat_terminals > definitions[target].dishes or not equipment.get("forwarding") is bool or equipment.forwarding != definitions[target].forward:
		return false
	# Validate against retained reported values, never today's remote truth.
	var text := "%s / STATUS ACK %06d\nSERVICE: RESPONDING\nFUNCTIONING SAT TERMINALS: %d\nFORWARDING: %s" % [target, report.sequence, equipment.functioning_sat_terminals, "ENABLED" if equipment.forwarding else "DISABLED"]
	if report.text != text:
		return false
	return not received or (report.get("received_at") is int and report.received_at >= report.issued_at and report.received_at <= _now and report.get("valid_until") is int and report.valid_until == report.issued_at + STATUS_REPORT_TTL)

func _valid_saved_evidence(evidence: Variant, key: Variant, target: String) -> bool:
	if not key is String or not evidence is Dictionary or evidence.size() != 6 or not _valid_saved_path(evidence.get("path"), target) or _key(evidence.path) != key:
		return false
	for field in ["verified_at", "attempt_at", "outcome_at", "retry_at"]:
		if not evidence.get(field) is int or evidence[field] < -1:
			return false
	if evidence.attempt_at < 0 or evidence.attempt_at > _now or evidence.verified_at > evidence.outcome_at or evidence.outcome_at > _now or evidence.retry_at > _now + VERIFY_PERIOD:
		return false
	if evidence.get("outcome") not in ["KNOWN", "REACHABLE", "NO REPLY", "INTERRUPTED"]:
		return false
	match evidence.outcome:
		"KNOWN":
			return evidence.verified_at == -1 and evidence.outcome_at == -1 and evidence.retry_at == -1
		"REACHABLE":
			return evidence.verified_at >= 0 and evidence.verified_at == evidence.outcome_at and evidence.retry_at == -1 and _known_path_valid(evidence.path)
		"NO REPLY":
			return evidence.outcome_at >= 0 and evidence.retry_at == evidence.outcome_at + VERIFY_PERIOD
		"INTERRUPTED":
			return evidence.outcome_at >= 0
	return false

# Strict elapsed bounds in integer transport ticks. The shared owner stamps
# record the interval end, while turn/last RX retain actual transport order.
# Save validation uses a lower bound across possible slot alignments, not
# the conservative completion estimate: one slice can grant ceil(rate/5).
func _minimum_byte_ticks(count: int, rate: int) -> int:
	if count <= 0:
		return 0
	return floori(float((count - 1) * _transport_steps) / maxi(1, rate)) + 1

func _valid_transport_clock(tr: Dictionary, request_size: int, max_rate: int) -> bool:
	for field in ["turn_tick", "last_rx_tick"]:
		if not tr.get(field) is int or tr[field] < -1:
			return false
	var now_tick := _now * _transport_steps
	var start_tick := int(tr.started_at) * _transport_steps
	var elapsed := now_tick - start_tick
	var latency: int = tr.path.latency
	var transit: int = tr.transit_ticks
	var turn: int = tr.turn_tick
	var last_rx: int = tr.last_rx_tick
	if transit > latency * 2 or transit > elapsed:
		return false
	if tr.phase == "TX":
		return turn == -1 and last_rx == -1 and _minimum_byte_ticks(int(tr.bytes), max_rate) <= elapsed
	if _minimum_byte_ticks(request_size, max_rate) + transit > elapsed:
		return false
	if transit < latency:
		return turn == -1 and last_rx == -1
	if turn < start_tick + _minimum_byte_ticks(request_size, max_rate) + latency or turn + transit - latency > now_tick:
		return false
	if tr.phase == "RX":
		var first_receive := turn + latency
		return last_rx >= first_receive + _minimum_byte_ticks(int(tr.bytes), max_rate) and last_rx <= now_tick and int(tr.reply_wait_ticks) <= now_tick - last_rx
	if last_rx != -1:
		return false
	if tr.phase == "WAIT REPLY":
		return int(tr.reply_wait_ticks) <= now_tick - turn - latency
	return true

func _transport_max_rate(path: Dictionary) -> int:
	var rate := _saved_rate_limit(path.uplink)
	for edge in path.edges:
		rate = mini(rate, int(_directory.edges[edge].rate))
	return maxi(1, rate)

func _valid_saved_pending(uplink: Variant, transaction: Variant) -> bool:
	if not transaction is Dictionary:
		return false
	var is_remote: bool = transaction.get("kind") in RemoteServices.KINDS
	if uplink not in SAVE_UPLINKS or transaction.size() != (17 if is_remote else 16) or not transaction.get("operator") is bool:
		return false
	if not transaction.get("target") is String or not _directory.nodes.has(transaction.target) or not _valid_saved_path(transaction.get("path"), transaction.target) or transaction.path.uplink != uplink or not _known_path_valid(transaction.path):
		return false
	if transaction.get("kind") not in (["VERIFY", "STATUS"] + RemoteServices.KINDS) or transaction.get("phase") not in ["TX", "TRANSIT", "WAIT REPLY", "RX"]:
		return false
	if (transaction.kind == "STATUS" or (is_remote and transaction.kind != "WEATHER")) and not transaction.operator:
		return false
	if transaction.kind == "WEATHER" and transaction.operator:
		return false
	for field in ["sequence", "bytes", "total", "started_at", "transit_ticks", "reply_wait_ticks"]:
		if not transaction.get(field) is int or transaction[field] < 0:
			return false
	if transaction.sequence < 1 or transaction.sequence > _sequence or transaction.started_at > _now or transaction.total <= 0 or transaction.bytes > transaction.total or transaction.reply_wait_ticks >= REPLY_TIMEOUT * _transport_steps:
		return false
	if not transaction.get("request_lost") is bool or not transaction.get("reply_lost") is bool:
		return false
	var request: Dictionary = {}
	var job: Dictionary = {}
	if is_remote:
		if not transaction.get("job_id") is int or not remote_services.jobs.has(transaction.job_id):
			return false
		job = remote_services.jobs[transaction.job_id]
		request = job.request
		if job.state != "ACTIVE" or request.kind != transaction.kind or request.target != transaction.target or job.queued_at > transaction.started_at or not RemoteServices.valid_reply(request, transaction.get("report"), _now, _world.repository_scope(), _world.weather_attempt_payload() if request.kind == "WEATHER" else {}):
			return false
		if request.kind == "WEATHER":
			var pin := _world.weather_attempt_payload()
			if not _world.weather_attempt_matches(request.target,request.content) or pin.get("size")!=request.size or int(pin.get("issued_at",_now+1))>int(job.queued_at):
				return false
		if request.kind == "UPLOAD" and not transaction.report.is_empty():
			var installed := _world.weather_installation(request.target)
			if installed.is_empty() or installed.installed_at > transaction.report.issued_at:
				return false
	elif not _valid_saved_report(transaction.get("report"), transaction.target, false, _directory.nodes):
		return false
	var evidence := _evidence(transaction.target, transaction.path)
	if evidence.is_empty() or evidence.attempt_at != transaction.started_at:
		return false
	var latency: int = transaction.path.latency
	var transit: int = transaction.transit_ticks
	var request_size := ("%s %06d" % [transaction.kind, transaction.sequence]).to_utf8_buffer().size()
	if is_remote:
		request_size = RemoteServices.request_bytes(request)
	var report: Dictionary = transaction.report
	if not _valid_transport_clock(transaction, request_size, _transport_max_rate(transaction.path)) or (transaction.request_lost and not report.is_empty()):
		return false
	if not report.is_empty() and ((not is_remote and report.sequence != transaction.sequence) or transit < latency or report.issued_at != _tick_second(int(transaction.turn_tick))):
		return false
	if transit >= latency and not transaction.request_lost and not transaction.reply_lost and report.is_empty():
		return false
	if is_remote:
		var received: int = request.offset
		if transaction.phase == "RX":
			# The report is issued on outbound delivery; the remaining
			# return transit completes before the first eligible RX interval.
			if report.is_empty() or transaction.bytes <= 0 or job.last_rx_at != _tick_second(int(transaction.last_rx_tick)):
				return false
			if request.kind in ["DOWNLOAD","WEATHER"] and report.accepted:
				received += maxi(0, int(transaction.bytes) - RemoteServices.FRAME_BYTES)
				if request.kind == "DOWNLOAD" and transaction.bytes >= RemoteServices.FRAME_BYTES and (evidence.outcome != "REACHABLE" or evidence.verified_at < _tick_second(int(transaction.turn_tick) + latency + 1) or evidence.verified_at > job.last_rx_at):
					return false
		elif job.last_rx_at != -1:
			return false
		if job.received != received:
			return false
	match transaction.phase:
		"TX":
			return transaction.total == request_size and transaction.bytes < transaction.total and transit == 0 and transaction.reply_wait_ticks == 0 and report.is_empty() and not transaction.reply_lost and (transaction.bytes > 0 or not transaction.request_lost)
		"TRANSIT":
			return transaction.total == request_size and transaction.bytes == transaction.total and transit < latency * 2 and transaction.reply_wait_ticks == 0 and (transit >= latency or not transaction.reply_lost)
		"WAIT REPLY":
			return transaction.total == request_size and transaction.bytes == transaction.total and transit == latency * 2 and (transaction.reply_wait_ticks == 0 or transaction.request_lost or transaction.reply_lost or report.is_empty())
		"RX":
			if report.is_empty() or transaction.request_lost or transit != latency * 2 or transaction.bytes <= 0 or transaction.bytes >= transaction.total or (transaction.reply_wait_ticks > 0 and not transaction.reply_lost):
				return false
			if is_remote:
				return transaction.total == RemoteServices.response_bytes(request, report)
			var reply_size: int = report.text.to_utf8_buffer().size() if transaction.kind == "STATUS" else ("ACK %06d" % transaction.sequence).to_utf8_buffer().size()
			return transaction.total == reply_size
	return false

# Called only on detached restore after both configuration owners have
# been validated. An in-transit ACK must match the actual remote ledger;
# this cross-check never turns it into a local observation.
func _valid_saved_control(bindings: Dictionary) -> bool:
	var remote := _world.export_connection_configuration()
	var edges_seen := {}
	for uplink in _control:
		var tr: Variant = _control[uplink]
		if uplink not in SAVE_UPLINKS or _pending.has(uplink) or not tr is Dictionary or tr.size() != 15:
			return false
		if not tr.get("binding") is Dictionary or not ConnectionRecords.valid_binding(_directory, tr.binding) or tr.binding.uplink != uplink or bindings.get(uplink, {}) != tr.binding:
			return false
		if not tr.get("path") is Dictionary or not tr.path.get("nodes") is Array or tr.path.nodes.is_empty() or not tr.path.nodes[-1] is String or not _valid_saved_path(tr.path, tr.path.nodes[-1]) or tr.path.uplink != uplink or tr.path.edges.is_empty():
			return false
		if not tr.get("request") is Dictionary or tr.request.size() != 3 or tr.request.get("edge") != tr.path.edges[-1] or not tr.request.get("sequence") is int or tr.request.sequence <= 0 or tr.request.get("desired") not in ConnectionRecords.DESIRED_STATES or edges_seen.has(tr.request.edge):
			return false
		edges_seen[tr.request.edge] = true
		for field in ["attempt", "started_at", "bytes", "transit_ticks", "reply_wait_ticks", "chain_id"]:
			if not tr.get(field) is int or tr[field] < 0:
				return false
		if tr.attempt < 1 or tr.started_at > _now or tr.reply_wait_ticks >= REPLY_TIMEOUT * _transport_steps or tr.get("phase") not in ["TX", "TRANSIT", "WAIT REPLY", "RX"] or not tr.get("request_lost") is bool or not tr.get("reply_lost") is bool or not tr.get("ack") is Dictionary:
			return false
		if not _control_current(tr):
			return false
		var operation: Dictionary = configuration.edge_reading(tr.request.edge).operation
		if operation.last_sent_at != tr.started_at:
			return false
		var latency: int = tr.path.latency
		var transit: int = tr.transit_ticks
		var request_size := _control_request_size(tr.request)
		if not _valid_transport_clock(tr, request_size, _transport_max_rate(tr.path)):
			return false
		var ledger: Dictionary = remote.get(tr.request.edge, {})
		if ledger.get("sequence", -1) == tr.request.sequence and tr.attempt == 1 and (transit < latency or tr.request_lost or tr.ack.is_empty()):
			return false
		if not tr.ack.is_empty():
			if tr.request_lost or transit < latency or tr.ack != remote.get(tr.request.edge, {}) or tr.ack.get("sequence") != tr.request.sequence or tr.ack.get("desired") != tr.request.desired:
				return false
			if tr.ack.committed_at < operation.first_sent_at or tr.ack.committed_at > _now:
				return false
			# A retry may return a commit from an earlier attempt,
			# even one interrupted at this same timestamp.
			if tr.ack.committed_at > _tick_second(int(tr.turn_tick)) or (tr.attempt == 1 and tr.ack.committed_at != _tick_second(int(tr.turn_tick))):
				return false
		elif transit >= latency and not tr.request_lost and not tr.reply_lost:
			return false
		match tr.phase:
			"TX":
				if tr.bytes >= request_size or transit != 0 or tr.reply_wait_ticks != 0 or tr.reply_lost or not tr.ack.is_empty() or (tr.bytes == 0 and tr.request_lost):
					return false
			"TRANSIT":
				if tr.bytes != request_size or transit >= latency * 2 or tr.reply_wait_ticks != 0 or (transit < latency and tr.reply_lost):
					return false
			"WAIT REPLY":
				if tr.bytes != request_size or transit != latency * 2 or (tr.reply_wait_ticks > 0 and not tr.request_lost and not tr.reply_lost and not tr.ack.is_empty()):
					return false
			"RX":
				if (tr.reply_wait_ticks > 0 and not tr.reply_lost) or tr.ack.is_empty() or transit != latency * 2 or tr.bytes <= 0 or tr.bytes >= _control_ack_size(tr.ack):
					return false
			_:
				return false
	# The reverse relationship is mandatory too: a dispatched operation
	# without a transport cannot complete or be explicitly retried.
	var operations: Dictionary = configuration.export_records().pending
	for edge in operations:
		if operations[edge].phase == "IN_FLIGHT" and not edges_seen.has(edge):
			return false
	return true

# Chain records are bounded to one selection per uplink. Terminal records
# describe historical outcomes; subsequent mutations may change live edges.
func _valid_saved_chains(bindings: Dictionary) -> bool:
	if _chain_sequence < 0:
		return false
	var seen := {}
	for uplink in _chains:
		var chain: Variant = _chains[uplink]
		if uplink not in SAVE_UPLINKS or not chain is Dictionary or chain.size() != 8:
			return false
		if not chain.get("id") is int or chain.id <= 0 or chain.id > _chain_sequence or seen.has(chain.id):
			return false
		seen[chain.id] = true
		if not chain.get("binding") is Dictionary or not ConnectionRecords.valid_binding(_directory, chain.binding) or chain.binding.uplink != uplink:
			return false
		if not chain.get("path") is Dictionary or not chain.path.get("nodes") is Array or chain.path.nodes.is_empty() or not chain.path.nodes[-1] is String or not _valid_saved_path(chain.path, chain.path.nodes[-1]) or chain.path.uplink != uplink or chain.path.nodes[0] != chain.binding.target:
			return false
		if chain.get("desired") not in ConnectionRecords.DESIRED_STATES or chain.get("status") not in ["ACTIVE", "COMPLETE", "INTERRUPTED", "UNCERTAIN", "CANCELED"]:
			return false
		var length: int = chain.path.edges.size()
		for field in ["next_index", "started_at", "ended_at"]:
			if not chain.get(field) is int:
				return false
		if chain.next_index < 0 or chain.next_index > length or chain.started_at < 0 or chain.started_at > _now:
			return false
		if length == 0 and (chain.desired != "ENABLED" or ConnectionRecords.terrestrial_uplink(uplink)):
			return false
		if chain.desired != "ENABLED" and chain.next_index < length - 1:
			return false
		if chain.status == "ACTIVE":
			if chain.ended_at != -1 or chain.next_index >= length or bindings.get(uplink, {}) != chain.binding or _pending.has(uplink) or not _chain_current(chain):
				return false
			# ACK completion schedules the next step before publishing the
			# interval. Every saved active chain must own a live transport.
			if not _control.has(uplink):
				return false
			var tr: Dictionary = _control[uplink]
			if tr.chain_id != chain.id or tr.binding != chain.binding or tr.path.nodes != chain.path.nodes.slice(0, chain.next_index + 2) or tr.path.edges != chain.path.edges.slice(0, chain.next_index + 1) or tr.request.desired != _chain_action(chain) or tr.started_at < chain.started_at:
				return false
		elif chain.ended_at < chain.started_at or chain.ended_at > _now or (chain.status == "COMPLETE" and chain.next_index != length):
			return false
		elif chain.status in ["UNCERTAIN", "CANCELED"] and chain.next_index >= length:
			return false
	for uplink in _control:
		var chain_id: int = _control[uplink].chain_id
		if chain_id != 0 and (not _chain_active(uplink) or _chains[uplink].id != chain_id):
			return false
	return true

func _valid_saved_events(historical: Dictionary) -> bool:
	if _event_sequence < 0 or _events.size() != mini(_event_sequence, EVENT_LIMIT):
		return false
	var local_records := configuration.export_records()
	var known: Dictionary = local_records.known_history
	var previous_id: int = _event_sequence - _events.size()
	var previous_time: int = -1
	for event in _events:
		if not event is Dictionary or event.size() != 9:
			return false
		for field in ["id", "time", "reference"]:
			if not event.get(field) is int or event[field] < 0:
				return false
		for field in ["kind", "action", "outcome", "uplink", "target", "edge"]:
			if not event.get(field) is String:
				return false
		if event.id != previous_id + 1 or event.time < previous_time or event.time > _now or not historical.nodes.has(event.target) or event.target not in known.nodes:
			return false
		if not event.uplink.is_empty() and event.uplink not in SAVE_UPLINKS:
			return false
		match event.kind:
			"CHAIN":
				if event.action not in ConnectionRecords.DESIRED_STATES or event.outcome not in ["ACCEPTED", "COMPLETE", "UNCERTAIN", "INTERRUPTED", "CANCELED"] or event.reference <= 0 or event.reference > _chain_sequence or event.uplink.is_empty() or not event.edge.is_empty():
					return false
			"CONTROL":
				if event.action not in ConnectionRecords.DESIRED_STATES or event.outcome not in ["ACKNOWLEDGED", "NO ACK", "INTERRUPTED", "CANCELED"] or event.reference <= 0 or event.reference > local_records.sequence or event.uplink.is_empty() or not historical.edges.has(event.edge) or event.edge not in known.edges:
					return false
				var edge: Dictionary = historical.edges[event.edge]
				if event.target not in [edge.a, edge.b]:
					return false
			"BRIDGE":
				if event.action not in ["REMOVE", "DISABLED"] or event.outcome != "LOCAL APPLIED" or event.reference != 0 or event.uplink.is_empty() or not event.edge.is_empty():
					return false
			"REMOTE":
				if event.action not in RemoteServices.KINDS or not event.edge.is_empty() or event.reference <= 0 or event.reference > remote_services.sequence or event.outcome not in ["QUEUED", "STARTED", "RECEIVED", "DENIED", "NO REPLY", "INTERRUPTED", "CANCELED", "NO VERIFIED ROUTE", "DIRECTORY WITHDRAWN"]:
					return false
				if event.outcome in ["STARTED", "RECEIVED", "DENIED", "NO REPLY", "INTERRUPTED"] and event.uplink.is_empty():
					return false
				if event.outcome in ["QUEUED", "NO VERIFIED ROUTE", "DIRECTORY WITHDRAWN"] and not event.uplink.is_empty():
					return false
			"VERIFY", "STATUS":
				if event.action != event.kind or not event.edge.is_empty() or event.outcome not in ["QUEUED", "STARTED", "ACKNOWLEDGED", "NO REPLY", "INTERRUPTED", "DIRECTORY WITHDRAWN", "DIRECTORY REVISION", "SUPERSEDED", "INSUFFICIENT WINDOW", "NO VERIFIED ROUTE", "EXPIRED OR DEFERRED", "NO PATH"]:
					return false
				if event.outcome in ["STARTED", "ACKNOWLEDGED", "NO REPLY", "INTERRUPTED"]:
					if event.reference <= 0 or event.reference > _sequence or event.uplink.is_empty():
						return false
				elif event.reference != 0 or not event.uplink.is_empty():
					return false
			_:
				return false
		previous_id = event.id
		previous_time = event.time
	return true

func _valid_saved_state() -> bool:
	if _now < 0 or _sequence < 0 or _rotation < 0 or _rotation >= (SAVE_UPLINKS.size() if _world.has_authored_manifest() else SAVE_UPLINKS.size() - 1):
		return false
	# Historic records for withdrawn known nodes survive, but the live graph
	# must never gain an undisclosed actual node through save restoration.
	var historical: Dictionary = _directory if _scenario_fixture != null else _world.known_directory(Catalogue.new())
	if not _valid_saved_events(historical):
		return false
	for id in _directory.nodes:
		if not _records.has(id):
			return false
	for id in _records:
		if not historical.nodes.has(id):
			return false
		var record: Variant = _records[id]
		if not record is Dictionary or record.size() != 2 or not record.get("evidence") is Dictionary or not _valid_saved_report(record.get("report"), id, true, historical.nodes):
			return false
		if not _directory.nodes.has(id) and not record.evidence.is_empty():
			return false
		for key in record.evidence:
			if not _valid_saved_evidence(record.evidence[key], key, id):
				return false
	for queue in [_manual, _queries]:
		var seen := {}
		for id in queue:
			if not _directory.nodes.has(id) or seen.has(id):
				return false
			seen[id] = true
	for id in _query_notices:
		if not _directory.nodes.has(id) or not _query_notices[id] is String or not _query_notices[id].begins_with(id + " / "):
			return false
	var sequences := {}
	var status_targets := {}
	var active_jobs := {}
	for uplink in _pending:
		var transaction: Variant = _pending[uplink]
		if not _valid_saved_pending(uplink, transaction) or sequences.has(transaction.sequence):
			return false
		sequences[transaction.sequence] = true
		if transaction.has("job_id"):
			if active_jobs.has(transaction.job_id):
				return false
			active_jobs[transaction.job_id] = true
		if transaction.kind == "STATUS":
			if status_targets.has(transaction.target) or transaction.target in _queries:
				return false
			status_targets[transaction.target] = true
	var weather_active := false
	for id in remote_services.jobs:
		if (remote_services.jobs[id].state == "ACTIVE") != active_jobs.has(id):
			return false
		if remote_services.jobs[id].request.kind == "WEATHER":
			weather_active = true
	if weather_active != _world.weather_attempt_active():
		return false
	# Last-interval counts may predate a zero-time catalogue or mode change.
	for edge in _last_edge_bytes:
		if not historical.edges.has(edge) or not _last_edge_bytes[edge] is int or _last_edge_bytes[edge] < 0 or _last_edge_bytes[edge] > historical.edges[edge].rate:
			return false
	for uplink in _interval_uplink_bytes:
		if uplink not in SAVE_UPLINKS:
			return false
		var count: Variant = _interval_uplink_bytes[uplink]
		if not count is Dictionary or count.size() != 2 or not count.get("tx") is int or not count.get("rx") is int or count.tx < 0 or count.rx < 0 or count.tx + count.rx > _saved_rate_limit(uplink):
			return false
	return true
