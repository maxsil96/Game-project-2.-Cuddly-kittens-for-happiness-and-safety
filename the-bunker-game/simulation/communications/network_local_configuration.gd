extends RefCounted
## Router configuration sub-owner. Stores local intent, received observations,
## unresolved operations and bridge activation, never actual remote state.
## The later transport owns path/geometry/readiness checks and byte timing.
const Records = preload("res://simulation/communications/network_connection_records.gd")
var _directory: Dictionary
var _compatible_edges: Dictionary = {}
# Identities previously known locally; only immutable directory definitions
# enter this register, never hidden conditions or the actual world directory.
var _historical: Dictionary
var _records: Dictionary = {}
var _pending: Dictionary = {}
var _bridges: Dictionary = {}
var _sequence := 0

func _init(known_directory: Dictionary) -> void:
	_directory = known_directory.duplicate(true)
	_historical = known_directory.duplicate(true)
	_index_compatibility()

# Directory definitions are detached and immutable until explicit replacement.
func _index_compatibility() -> void:
	_compatible_edges.clear()
	for edge in _directory.edges:
		if not Records.edge_kind(_directory, edge).is_empty():
			_compatible_edges[edge] = true

func _known(edge: String) -> bool:
	return _compatible_edges.has(edge)

# An operation per edge is serialized until an exact acknowledgment arrives.
# Reject conflicting requests instead of implicitly superseding uncertain work.
# A local disable/remove takes effect before any remote request is delivered.
func request_change(edge: String, desired: String) -> Dictionary:
	if not _known(edge) or desired not in Records.DESIRED_STATES or _pending.has(edge):
		return {}
	var previous: Dictionary = _records.get(edge, {})
	if not previous.is_empty() and previous.desired == desired and previous.observed == desired:
		return {}
	if previous.is_empty() and desired != "ENABLED":
		return {}
	var record := Records.local_record(_directory, edge, desired,
		previous.get("observed", "UNKNOWN"), previous.get("observed_at", -1), previous.get("observed_sequence", -1))
	if record.is_empty():
		return {}
	_sequence += 1
	var request := {"edge": edge, "sequence": _sequence, "desired": desired}
	_records[edge] = record
	_pending[edge] = {"request": request, "phase": "QUEUED", "first_sent_at": -1, "last_sent_at": -1, "attempt": 0}
	if desired != "ENABLED":
		_disable_affected_bridges(edge)
	return request.duplicate(true)

# Called only by validated transport when dispatching the same queued or
# uncertain operation. The request identity survives retries and lost ACKs.
func dispatch(edge: String, now: int) -> Dictionary:
	var operation: Dictionary = _pending.get(edge, {})
	if not _known(edge) or operation.is_empty() or operation.phase not in ["QUEUED", "UNCERTAIN"] or now < 0 or now < int(operation.last_sent_at) or now < int(_records[edge].observed_at):
		return {}
	if int(operation.first_sent_at) < 0:
		operation.first_sent_at = now
	operation.last_sent_at = now
	operation.attempt += 1
	operation.phase = "IN_FLIGHT"
	return operation.request.duplicate(true)

func interrupt(edge: String, sequence: int, attempt: int) -> bool:
	var operation: Dictionary = _pending.get(edge, {})
	if operation.is_empty() or operation.phase != "IN_FLIGHT" or int(operation.request.sequence) != sequence or int(operation.attempt) != attempt:
		return false
	operation.phase = "UNCERTAIN"
	return true

# Only a fully received transport payload is accepted here. Match identity,
# action, result and timestamps; do not infer remote state from a timeout.
func receive_ack(ack: Dictionary, now: int) -> bool:
	if ack.size() != 5 or not ack.get("edge") is String or not ack.get("sequence") is int or not ack.get("desired") is String or not ack.get("state") is String or not ack.get("committed_at") is int:
		return false
	var edge: String = ack.edge
	var operation: Dictionary = _pending.get(edge, {})
	if not _known(edge) or operation.is_empty() or operation.phase not in ["IN_FLIGHT", "UNCERTAIN"]:
		return false
	var request: Dictionary = operation.request
	var expected: String = "ABSENT" if request.desired == "REMOVE" else request.desired
	if ack.sequence != request.sequence or ack.desired != request.desired or ack.state != expected:
		return false
	if int(ack.committed_at) < int(operation.first_sent_at) or int(ack.committed_at) > now or now < int(operation.last_sent_at):
		return false
	if expected == "ABSENT":
		_records.erase(edge)
	else:
		_records[edge] = Records.local_record(_directory, edge, request.desired, expected, now, request.sequence)
	_pending.erase(edge)
	return true

# This is only configuration eligibility, never observed reachability.
func configured_for_use(edge: String) -> bool:
	var record: Dictionary = _records.get(edge, {})
	return not record.is_empty() and not _pending.has(edge) and record.desired == "ENABLED" and record.observed == "ENABLED" and _known(edge)

# Candidate membership only. The router preserves adjacency ordering.
func confirmed_edges() -> Dictionary:
	var result := {}
	for edge in _records:
		if configured_for_use(edge):
			result[edge] = true
	return result

func edge_reading(edge: String) -> Dictionary:
	if not _known(edge):
		return {}
	var record: Dictionary = _records.get(edge, {})
	var operation: Dictionary = _pending.get(edge, {})
	return {"configuration": record.duplicate(true), "operation": operation.duplicate(true)}

func _bridge_known(bridge: Dictionary) -> bool:
	if not Records.valid_binding(_directory, bridge.binding):
		return false
	for hop in bridge.orbital_hops:
		if not _known(hop[0]):
			return false
		var edge: Dictionary = _directory.edges[hop[0]]
		if not ((edge.a == hop[1] and edge.b == hop[2]) or (edge.a == hop[2] and edge.b == hop[1])):
			return false
	return true

func _disable_affected_bridges(edge: String) -> void:
	for bridge in _bridges.values():
		for hop in bridge.orbital_hops:
			if hop[0] == edge:
				bridge.activation = "DISABLED"
				break

# Internal boundary: caller supplies current owner-derived bindings.
# All selected edges, including the ground prefix, must be confirmed.
# Physical readiness, geometry and fresh evidence remain transport concerns.
func activate_bridge(binding: Dictionary, nodes: Array, edges: Array, current_bindings: Dictionary) -> String:
	var bridge := Records.bridge_record(_directory, binding, nodes, edges, "ACTIVE_INTENT")
	if bridge.is_empty() or current_bindings.get(binding.get("uplink", ""), {}) != binding:
		return ""
	for edge in edges:
		if not configured_for_use(edge):
			return ""
	# Different bindings on the same physical uplink cannot both be active.
	# Multiple selected paths using the same binding may share configured edges.
	for previous in _bridges.values():
		if previous.binding.uplink == binding.uplink and previous.binding != binding and previous.activation == "ACTIVE_INTENT":
			previous.activation = "DORMANT"
	_bridges[bridge.key] = bridge
	return bridge.key

# Local bridge disable is NOT a global remote edge mutation. Shared edges
# remain configured for other explicitly selected bridges.
func disable_bridge(key: String) -> bool:
	var bridge: Dictionary = _bridges.get(key, {})
	if bridge.is_empty() or not _bridge_known(bridge) or bridge.activation == "DISABLED":
		return false
	bridge.activation = "DISABLED"
	return true

# Remove a local retained identity only; never erase shared configuration or
# unresolved remote operations. Unknown identities are not selectable.
func remove_bridge(key: String) -> bool:
	var bridge: Dictionary = _bridges.get(key, {})
	if bridge.is_empty() or not _bridge_known(bridge):
		return false
	_bridges.erase(key)
	return true

# Detached selection for the planner, scoped to an exact current binding.
# No dormant/disabled or quarantined identity is a forwarding permission.
func active_bridges(binding: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not Records.valid_binding(_directory, binding):
		return result
	for bridge in _bridges.values():
		if bridge.activation == "ACTIVE_INTENT" and bridge.binding == binding and _bridge_known(bridge):
			result.append(bridge.duplicate(true))
	return result

# Eligibility-only query: never copy bridge records or create prefix slices.
# Preserve active_bridges()'s known-directory and exact-binding gates.
func has_active_bridge_prefix(binding: Dictionary, hops: Array) -> bool:
	if not Records.valid_binding(_directory, binding):
		return false
	for bridge in _bridges.values():
		if bridge.activation != "ACTIVE_INTENT" or bridge.binding != binding or not _bridge_known(bridge):
			continue
		var selected: Array = bridge.orbital_hops
		if hops.size() > selected.size():
			continue
		var matches := true
		for index in range(hops.size()):
			if hops[index] != selected[index]:
				matches = false
				break
		if matches:
			return true
	return false

func has_active_intent(uplink: String) -> bool:
	for bridge in _bridges.values():
		if bridge.binding.uplink == uplink and bridge.activation == "ACTIVE_INTENT":
			return true
	return false

# Called by equipment-owner transitions (target/mode/rack/role change or
# deliberate local disconnect), not by transient LOS/readiness loss.
# Returning to the original binding cannot reverse this transition.
func invalidate_uplink(uplink: String) -> void:
	for bridge in _bridges.values():
		if bridge.binding.uplink == uplink and bridge.activation == "ACTIVE_INTENT":
			bridge.activation = "DORMANT"

func bridge_reading(key: String) -> Dictionary:
	var bridge: Dictionary = _bridges.get(key, {})
	return bridge.duplicate(true) if not bridge.is_empty() and _bridge_known(bridge) else {}

# Withdrawal changes knowledge, not the actual world. Preserve unresolved
# requests internally, quarantine them from dispatch/ACK and display until
# rediscovered, and require explicit activation of affected bridges.
func replace_known_directory(directory: Dictionary) -> void:
	_directory = directory.duplicate(true)
	_index_compatibility()
	_historical.nodes.merge(_directory.nodes, true)
	_historical.edges.merge(_directory.edges, true)
	for edge in _pending:
		if not _known(edge) and _pending[edge].phase == "IN_FLIGHT":
			_pending[edge].phase = "UNCERTAIN"
	for bridge in _bridges.values():
		if not _bridge_known(bridge) and bridge.activation == "ACTIVE_INTENT":
			bridge.activation = "DORMANT"

# Detached owner data for validated restoration, not UI readings.
func export_records() -> Dictionary:
	return {"sequence": _sequence, "records": _records.duplicate(true),
		"pending": _pending.duplicate(true), "bridges": _bridges.duplicate(true),
		"known_history": {"nodes": _historical.nodes.keys(), "edges": _historical.edges.keys()}}

# Restore the local historical identity register from fixed scenario
# definitions, not remote equipment state. It is not a displayed directory.
func restore_records(snapshot: Dictionary, now: int, definitions: Dictionary) -> bool:
	if now < 0 or snapshot.size() != 5 or not snapshot.get("sequence") is int or snapshot.sequence < 0:
		return false
	for field in ["records", "pending", "bridges", "known_history"]:
		if not snapshot.get(field) is Dictionary:
			return false
	var history: Dictionary = snapshot.known_history
	if history.size() != 2 or not history.get("nodes") is Array or not history.get("edges") is Array:
		return false
	var historical := {"nodes": {}, "edges": {}}
	for field in ["nodes", "edges"]:
		for id in history[field]:
			if not id is String or not definitions[field].has(id) or historical[field].has(id):
				return false
			historical[field][id] = definitions[field][id]
		for id in _directory[field]:
			if not historical[field].has(id):
				return false
	for edge in historical.edges:
		if Records.edge_kind(historical, edge).is_empty():
			return false
	var records: Dictionary = snapshot.records
	var pending: Dictionary = snapshot.pending
	var bridges: Dictionary = snapshot.bridges
	var sequences := {}
	for edge in records:
		if not edge is String:
			return false
		var record: Variant = records[edge]
		if not record is Dictionary or record.size() != 5 or record.get("edge") != edge or not record.get("desired") is String or not record.get("observed") is String or not record.get("observed_at") is int or record.observed_at > now or not record.get("observed_sequence") is int or record.observed_sequence > snapshot.sequence:
			return false
		if Records.local_record(historical, edge, record.desired, record.observed, record.observed_at, record.observed_sequence) != record or record.observed == "ABSENT":
			return false
		if record.observed_sequence > 0:
			if sequences.has(record.observed_sequence):
				return false
			sequences[record.observed_sequence] = true
		if record.observed == "UNKNOWN" and record.desired != "ENABLED":
			return false
		if pending.has(edge) and record.desired == record.observed:
			return false
		# A settled record must reflect an acknowledged enabled/disabled
		# configuration. Confirmed removal has no retained local record.
		if not pending.has(edge) and (record.desired == "REMOVE" or record.desired != record.observed):
			return false
	for edge in pending:
		if not records.has(edge):
			return false
		var operation: Variant = pending[edge]
		if not operation is Dictionary or operation.size() != 5 or not operation.get("request") is Dictionary or operation.get("phase") not in ["QUEUED", "IN_FLIGHT", "UNCERTAIN"]:
			return false
		var request: Dictionary = operation.request
		if request.size() != 3 or request.get("edge") != edge or request.get("desired") != records[edge].desired or not request.get("sequence") is int or request.sequence < 1 or request.sequence <= records[edge].observed_sequence or request.sequence > snapshot.sequence or sequences.has(request.sequence):
			return false
		sequences[request.sequence] = true
		if not operation.get("first_sent_at") is int or not operation.get("last_sent_at") is int or not operation.get("attempt") is int or operation.attempt < 0:
			return false
		if operation.phase == "QUEUED":
			if operation.first_sent_at != -1 or operation.last_sent_at != -1 or operation.attempt != 0:
				return false
		elif operation.attempt < 1 or operation.first_sent_at < 0 or operation.first_sent_at < int(records[edge].observed_at) or operation.last_sent_at < operation.first_sent_at or operation.last_sent_at > now:
			return false
		if operation.phase == "IN_FLIGHT" and not _known(edge):
			return false
	var active_bindings := {}
	for key in bridges:
		if not key is String or not Records.valid_bridge_record(historical, key, bridges[key]):
			return false
		var bridge: Dictionary = bridges[key]
		if bridge.activation != "ACTIVE_INTENT":
			continue
		if not _bridge_known(bridge):
			return false
		var uplink: String = bridge.binding.uplink
		if active_bindings.has(uplink) and active_bindings[uplink] != bridge.binding:
			return false
		active_bindings[uplink] = bridge.binding
		for hop in bridge.orbital_hops:
			var record: Dictionary = records.get(hop[0], {})
			if record.get("desired") != "ENABLED" or record.get("observed") != "ENABLED" or pending.has(hop[0]):
				return false
	_sequence = snapshot.sequence
	_records = records.duplicate(true)
	_pending = pending.duplicate(true)
	_bridges = bridges.duplicate(true)
	_historical = historical.duplicate(true)
	return true

# Save validation only: compare both owners on the detached station. Never
# expose the remote ledger or use it to update the operator's observations.
func consistent_remote(remote: Dictionary) -> bool:
	var seen_sequences := {}
	for edge in remote:
		var result: Dictionary = remote[edge]
		if result.sequence > _sequence or not _historical.edges.has(edge):
			return false
		seen_sequences[result.sequence] = edge
	for edge in _records:
		var observed: int = _records[edge].observed_sequence
		if observed > 0 and seen_sequences.has(observed) and seen_sequences[observed] != edge:
			return false
	for edge in _pending:
		var operation: Dictionary = _pending[edge]
		var request: Dictionary = operation.request
		if seen_sequences.has(request.sequence) and seen_sequences[request.sequence] != edge:
			return false
		var result: Dictionary = remote.get(edge, {})
		if result.is_empty():
			if _records[edge].observed != "UNKNOWN":
				return false
			continue
		if result.sequence > request.sequence:
			return false
		if result.sequence == request.sequence:
			if operation.phase == "QUEUED" or result.desired != request.desired or result.committed_at < operation.first_sent_at:
				return false
		else:
			var observation: Dictionary = _records[edge]
			if observation.observed == "UNKNOWN":
				if result.state != "ABSENT":
					return false
			elif result.sequence != observation.observed_sequence or result.state != observation.observed or result.committed_at > observation.observed_at:
				return false
	for edge in _records:
		if _pending.has(edge):
			continue
		var result: Dictionary = remote.get(edge, {})
		if result.is_empty() or result.sequence != _records[edge].observed_sequence or result.state != _records[edge].observed or result.committed_at > _records[edge].observed_at:
			return false
	for edge in remote:
		if not _records.has(edge) and remote[edge].state != "ABSENT":
			return false
	return true

# Active intent must still have the exact physical binding at a save boundary.
# Suspended sessions (LOS, power, rack contention) may retain that binding.
func consistent_bindings(bindings: Dictionary) -> bool:
	for bridge in _bridges.values():
		if bridge.activation == "ACTIVE_INTENT" and bindings.get(bridge.binding.uplink, {}) != bridge.binding:
			return false
	return true

func reconcile_bindings(bindings: Dictionary) -> void:
	for bridge in _bridges.values():
		if bridge.activation == "ACTIVE_INTENT" and bindings.get(bridge.binding.uplink, {}) != bridge.binding:
			bridge.activation = "DORMANT"
