extends RefCounted
## Remote configuration sub-owner, called only after modeled delivery.
## One last operation per compatible edge, including removal tombstones.
## Does not inspect RF or expose state to the known route planner.
const Records = preload("res://simulation/communications/network_connection_records.gd")
var _directory: Dictionary
var _results: Dictionary = {}

func _init(actual_directory: Dictionary) -> void:
	_directory = actual_directory.duplicate(true)

func state(edge: String) -> String:
	if Records.edge_kind(_directory, edge).is_empty():
		return ""
	return _results.get(edge, {}).get("state", "ABSENT")

# Delivery and ACK transport are separate. A returned result is a payload
# for the transport, NOT a direct observation by the local operator.
func receive_delivered(request: Dictionary, now: int) -> Dictionary:
	if request.size() != 3 or not request.get("edge") is String or not request.get("sequence") is int or not request.get("desired") is String:
		return {}
	var edge: String = request.edge
	var sequence: int = request.sequence
	var desired: String = request.desired
	if sequence <= 0 or now < 0 or Records.edge_kind(_directory, edge).is_empty() or desired not in Records.DESIRED_STATES:
		return {}
	# The router allocates a single monotonic sequence across all edges.
	# Reject reuse while any corresponding last-result record is retained.
	for other in _results:
		if other != edge and _results[other].sequence == sequence:
			return {}
	var prior: Dictionary = _results.get(edge, {})
	if not prior.is_empty():
		if sequence < int(prior.sequence) or now < int(prior.committed_at):
			return {}
		if sequence == int(prior.sequence):
			return prior.duplicate(true) if desired == prior.desired else {}
	var result := {"edge": edge, "sequence": sequence, "desired": desired,
		"state": "ABSENT" if desired == "REMOVE" else desired, "committed_at": now}
	_results[edge] = result
	return result.duplicate(true)

# Detached owner data for persistence/inspection.
# Never pass this to a presentation or known-directory query.
func export_records() -> Dictionary:
	return _results.duplicate(true)

# Restore only validated detached data; never replay a delivered mutation.
func restore_records(snapshot: Dictionary, now: int) -> bool:
	if now < 0:
		return false
	var sequences := {}
	for edge in snapshot:
		if not edge is String or Records.edge_kind(_directory, edge).is_empty():
			return false
		var result: Variant = snapshot[edge]
		if not result is Dictionary or result.size() != 5 or result.get("edge") != edge or not result.get("sequence") is int or result.sequence <= 0 or sequences.has(result.sequence):
			return false
		if result.get("desired") not in Records.DESIRED_STATES or result.get("state") != ("ABSENT" if result.desired == "REMOVE" else result.desired):
			return false
		if not result.get("committed_at") is int or result.committed_at < 0 or result.committed_at > now:
			return false
		sequences[result.sequence] = true
	_results = snapshot.duplicate(true)
	return true
