extends RefCounted
## Router configuration sub-owner. Stores local intent, received observations,
## unresolved operations and bridge activation, never actual remote state.
## The later transport owns path/geometry/readiness checks and byte timing.
const Records = preload("res://simulation/communications/network_connection_records.gd")
var _directory: Dictionary
var _records: Dictionary = {}
var _pending: Dictionary = {}
var _bridges: Dictionary = {}
var _sequence := 0

func _init(known_directory: Dictionary) -> void:
	_directory = known_directory.duplicate(true)

func _known(edge: String) -> bool:
	return not Records.edge_kind(_directory, edge).is_empty()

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
		previous.get("observed", "UNKNOWN"), previous.get("observed_at", -1))
	if record.is_empty():
		return {}
	_sequence += 1
	var request := {"edge": edge, "sequence": _sequence, "desired": desired}
	_records[edge] = record
	_pending[edge] = {"request": request, "phase": "QUEUED", "first_sent_at": -1, "last_sent_at": -1}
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
	operation.phase = "IN_FLIGHT"
	return operation.request.duplicate(true)

func interrupt(edge: String, sequence: int) -> bool:
	var operation: Dictionary = _pending.get(edge, {})
	if operation.is_empty() or operation.phase != "IN_FLIGHT" or int(operation.request.sequence) != sequence:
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
		_records[edge] = Records.local_record(_directory, edge, request.desired, expected, now)
	_pending.erase(edge)
	return true

# This is only configuration eligibility, never observed reachability.
func configured_for_use(edge: String) -> bool:
	var record: Dictionary = _records.get(edge, {})
	return _known(edge) and not record.is_empty() and not _pending.has(edge) and record.desired == "ENABLED" and record.observed == "ENABLED"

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

# Select/reselect a bridge explicitly. All orbital hops must be locally
# confirmed enabled before its activation intent can be set. Ground
# segments are validated by the future forwarding/command owner.
func activate_bridge(binding: Dictionary, nodes: Array, edges: Array) -> String:
	var bridge := Records.bridge_record(_directory, binding, nodes, edges, "ACTIVE_INTENT")
	if bridge.is_empty():
		return ""
	for hop in bridge.orbital_hops:
		if not configured_for_use(hop[0]):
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
	for edge in _pending:
		if not _known(edge) and _pending[edge].phase == "IN_FLIGHT":
			_pending[edge].phase = "UNCERTAIN"
	for bridge in _bridges.values():
		if not _bridge_known(bridge) and bridge.activation == "ACTIVE_INTENT":
			bridge.activation = "DORMANT"

# Detached owner data for future validated restoration, not UI readings.
func export_records() -> Dictionary:
	return {"sequence": _sequence, "records": _records.duplicate(true),
		"pending": _pending.duplicate(true), "bridges": _bridges.duplicate(true)}
