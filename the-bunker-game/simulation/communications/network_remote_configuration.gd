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

# Detached owner data for inspection/tests and later persistence integration.
# Never pass this to a presentation or known-directory query.
func export_records() -> Dictionary:
	return _results.duplicate(true)
