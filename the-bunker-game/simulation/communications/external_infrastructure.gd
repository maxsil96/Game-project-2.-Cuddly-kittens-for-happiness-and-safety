extends RefCounted
## Actual remote conditions. The directory is an independent historical record.
const NODES := {
	"RLY-01": {"kind": "RELAY", "position": Vector2(0.20, 0.34), "dishes": 0, "forward": true},
	"RLY-02": {"kind": "RELAY", "position": Vector2(0.47, 0.27), "dishes": 0, "forward": true},
	"RLY-03": {"kind": "RELAY", "position": Vector2(0.68, 0.65), "dishes": 1, "forward": true},
	"WX-01": {"kind": "WEATHER", "position": Vector2(0.82, 0.37), "dishes": 1, "forward": false},
	"ORB-01": {"kind": "ORBITAL", "position": Vector2(0.70, 0.13), "dishes": 0, "forward": true},
	"ORB-02": {"kind": "ORBITAL", "position": Vector2(0.90, 0.13), "dishes": 0, "forward": true},
}
# Bidirectional compatible potential links. Remote contact schedules use the
# same scenario-clock cycle as the local orbital directory.
const EDGES := {
	"T01": {"a": "RLY-01", "b": "RLY-02", "rate": 80, "latency": 1, "windows": []},
	"T02": {"a": "RLY-02", "b": "RLY-03", "rate": 128, "latency": 1, "windows": []},
	"T03": {"a": "RLY-02", "b": "WX-01", "rate": 256, "latency": 1, "windows": []},
	"S01": {"a": "ORB-01", "b": "WX-01", "rate": 16384, "latency": 1, "windows": [[230, 355], [3370, 3560]]},
	"S02": {"a": "ORB-02", "b": "RLY-03", "rate": 16384, "latency": 1, "windows": [[315, 505], [4170, 4370]]},
}
const PERIOD := 7200
var _nodes: Dictionary = {}
var _edges: Dictionary = {}
var _relay_seconds := 0
var _uploads: Dictionary = {}

func _init() -> void:
	for id in NODES:
		_nodes[id] = {"online": true, "beacon": true, "receiver": true,
			"forward": NODES[id].forward, "dishes": NODES[id].dishes, "loss": 0.0}
	for id in EDGES:
		_edges[id] = id != "T01"

func directory() -> Dictionary:
	return {"nodes": NODES.duplicate(true), "edges": EDGES.duplicate(true)}

func set_node_online(id: String, online: bool) -> bool:
	if not _nodes.has(id):
		return false
	_nodes[id].online = online
	return true

func set_dishes(id: String, count: int) -> bool:
	if not _nodes.has(id) or count < 0 or count > int(NODES[id].dishes):
		return false
	_nodes[id].dishes = count
	return true

func set_edge_enabled(id: String, enabled: bool) -> bool:
	if not _edges.has(id):
		return false
	_edges[id] = enabled
	return true

func set_beacon(id: String, enabled: bool) -> bool:
	if not _nodes.has(id):
		return false
	_nodes[id].beacon = enabled
	return true

func set_receiver(id: String, enabled: bool, loss: float = 0.0) -> bool:
	if not _nodes.has(id) or not is_finite(loss) or loss < 0.0:
		return false
	_nodes[id].receiver = enabled
	_nodes[id].loss = loss
	return true

func beacon_available(id: String) -> bool:
	return _nodes.has(id) and _nodes[id].online and _nodes[id].beacon

func receiver_available(id: String) -> bool:
	return _nodes.has(id) and _nodes[id].online and _nodes[id].receiver

func uplink_loss(id: String) -> float:
	return float(_nodes.get(id, {}).get("loss", 0.0))

func set_relay_condition(beacon: bool, receiver: bool, upstream: bool) -> void:
	set_beacon("RLY-01", beacon)
	set_receiver("RLY-01", receiver)
	set_edge_enabled("T01", upstream)

func advance_interval() -> void:
	_relay_seconds = _relay_seconds + 1 if receiver_available("RLY-01") else 0

func relay_uptime() -> int:
	return _relay_seconds

func relay_upstream() -> bool:
	return _edges["T01"] and receiver_available("RLY-02")

# Public schedule information. This does not reveal remote equipment state.
func predicted_edge(id: String, now: int) -> bool:
	return predicted_remaining(id, now) != 0

# -1 means unscheduled (persistent), zero means outside a predicted window.
func predicted_remaining(id: String, now: int) -> int:
	if not EDGES.has(id):
		return 0
	var windows: Array = EDGES[id].windows
	if windows.is_empty():
		return -1
	var phase := posmod(now, PERIOD)
	for window in windows:
		if phase >= int(window[0]) and phase < int(window[1]):
			return int(window[1]) - phase
	return 0

func edge_available(id: String, now: int) -> bool:
	if not predicted_edge(id, now) or not _edges.get(id, false):
		return false
	var edge: Dictionary = EDGES[id]
	if not receiver_available(edge.a) or not receiver_available(edge.b):
		return false
	if not edge.windows.is_empty():
		return int(_nodes[edge.b].dishes) > 0 and beacon_available(edge.a)
	return true

func can_forward(id: String) -> bool:
	return receiver_available(id) and _nodes[id].forward

func status_payload(id: String, sequence: int, now: int) -> Dictionary:
	if not receiver_available(id):
		return {}
	var unit: Dictionary = _nodes[id]
	return {"source": id, "sequence": sequence, "issued_at": now,
		"equipment": {"functioning_sat_terminals": int(unit.dishes), "forwarding": bool(unit.forward)},
		"text": "%s / STATUS ACK %06d\nSERVICE: RESPONDING\nFUNCTIONING SAT TERMINALS: %d\nFORWARDING: %s" % [
			id, sequence, unit.dishes, "ENABLED" if unit.forward else "DISABLED"]}

func accept_upload(destination: String, terminal: String, sequence: int, payload: PackedByteArray, now: int) -> void:
	_uploads[destination + "/" + terminal] = {"sequence": sequence, "received_at": now, "payload": payload.duplicate()}

func uploaded_record(destination: String, terminal: String) -> Dictionary:
	return _uploads.get(destination + "/" + terminal, {}).duplicate(true)
