extends RefCounted
## Pure value contracts for NETWORK reconstruction. No world access, timers,
## mutation ledger or live command handling. Owners supply their own directory.
## Actual remote configuration, local intent and observed configuration are
## deliberately separate values; none establishes route verification.
const REMOTE_STATES := ["ABSENT", "ENABLED", "DISABLED"]
const DESIRED_STATES := ["ENABLED", "DISABLED", "REMOVE"]
const OBSERVED_STATES := ["UNKNOWN", "ABSENT", "ENABLED", "DISABLED"]
const ACTIVATION_STATES := ["ACTIVE_INTENT", "DORMANT", "DISABLED"]

# Both the actual and known directories use stable compatible edge IDs.
# The same edge can be referred to from either side, without importing
# actual availability into the known-directory planner.
static func edge_kind(directory: Dictionary, edge_id: String) -> String:
	var edges: Dictionary = directory.get("edges", {})
	var nodes: Dictionary = directory.get("nodes", {})
	if not edges.has(edge_id):
		return ""
	var edge: Dictionary = edges[edge_id]
	var a: String = edge.get("a", "")
	var b: String = edge.get("b", "")
	if a == b or not nodes.has(a) or not nodes.has(b):
		return ""
	return "ORBITAL" if nodes[a].kind == "ORBITAL" or nodes[b].kind == "ORBITAL" else "GROUND"

# Construct a record only for a compatible identity in the supplied directory.
# ABSENT is a real remote state (not necessarily known to the operator).
static func remote_record(directory: Dictionary, edge_id: String, state: String) -> Dictionary:
	if edge_kind(directory, edge_id).is_empty() or state not in REMOTE_STATES:
		return {}
	return {"edge": edge_id, "state": state}

# A local removal request may coexist with a previously observed enabled state.
# observed_at is the time of a received observation, NOT a reachability TTL.
static func local_record(directory: Dictionary, edge_id: String, desired: String,
		observed: String = "UNKNOWN", observed_at: int = -1) -> Dictionary:
	if edge_kind(directory, edge_id).is_empty() or desired not in DESIRED_STATES or observed not in OBSERVED_STATES:
		return {}
	if (observed == "UNKNOWN" and observed_at != -1) or (observed != "UNKNOWN" and observed_at < 0):
		return {}
	return {"edge": edge_id, "desired": desired, "observed": observed, "observed_at": observed_at}

# Stable physical configuration, NOT a readiness or observation snapshot.
# Native equipment owners will validate current racks/targets/roles and supply
# this descriptor; comparison alone is insufficient to re-enable a dormant bridge.
# For HF channel is explicit; for SAT-LR transmitter identifies the paired roles.
static func binding(directory: Dictionary, uplink: String, target: String, rack: String,
		channel: String = "", transmitter: String = "") -> Dictionary:
	var nodes: Dictionary = directory.get("nodes", {})
	if rack.is_empty() or not nodes.has(target):
		return {}
	var orbital: bool = nodes[target].kind == "ORBITAL"
	match uplink:
		"HF-01":
			if orbital or target != "RLY-01" or channel != "A" or not transmitter.is_empty():
				return {}
		"SAT-01", "SAT-02":
			if not orbital or not channel.is_empty() or not transmitter.is_empty():
				return {}
			# Test fixtures may omit orbit_class; installed HEO objects are distinct.
			if nodes[target].get("orbit_class", "LEO") != "LEO":
				return {}
		"SAT-LR":
			if not orbital or not channel.is_empty() or transmitter not in ["SAT-01", "SAT-02"]:
				return {}
			if nodes[target].get("orbit_class", "") != "HEO":
				return {}
		_:
			return {}
	return {"uplink": uplink, "target": target, "rack": rack,
		"channel": channel, "transmitter": transmitter}

static func valid_binding(directory: Dictionary, value: Dictionary) -> bool:
	if value.size() != 5:
		return false
	for field in ["uplink", "target", "rack", "channel", "transmitter"]:
		if not value.get(field) is String:
			return false
	return binding(directory, value.uplink, value.target, value.rack,
		value.channel, value.transmitter) == value

# Validate ordered, noncyclic compatible path geometry only. Actual contact,
# configured prefix, live equipment readiness and capacity are checked later
# by the command and exchange owners. No information is read from the world.
# A ground-only HF path is not a satellite bridge; a directly accessed
# satellite is a bridge even without another external orbital hop.
# Identity excludes terrestrial segments so alternate ground forwarding does
# not silently create a different orbital bridge. Direction matters per hop.
static func bridge_identity(directory: Dictionary, local_binding: Dictionary,
		path_nodes: Array, path_edges: Array) -> Dictionary:
	if not valid_binding(directory, local_binding) or path_nodes.is_empty() or path_nodes.size() != path_edges.size() + 1:
		return {}
	if path_nodes[0] != local_binding.target:
		return {}
	var nodes: Dictionary = directory.get("nodes", {})
	var edges: Dictionary = directory.get("edges", {})
	var seen := {}
	var orbital_hops: Array = []
	for index in range(path_nodes.size()):
		var node: Variant = path_nodes[index]
		if not node is String or not nodes.has(node) or seen.has(node):
			return {}
		seen[node] = true
		if index == path_edges.size():
			continue
		if not nodes[node].get("forward", false):
			return {}
		var edge_id: Variant = path_edges[index]
		if not edge_id is String:
			return {}
		var kind := edge_kind(directory, edge_id)
		if kind.is_empty():
			return {}
		var edge: Dictionary = edges[edge_id]
		var next: Variant = path_nodes[index + 1]
		if not ((edge.a == node and edge.b == next) or (edge.b == node and edge.a == next)):
			return {}
		if kind == "ORBITAL":
			orbital_hops.append([edge_id, node, next])
	if local_binding.uplink == "HF-01" and orbital_hops.is_empty():
		return {}
	# Explicit ordered array makes the key independent of dictionary insertion
	# order and avoids delimiter ambiguity. Store structured fields alongside it.
	var key := JSON.stringify([local_binding.uplink, local_binding.target, local_binding.rack,
		local_binding.channel, local_binding.transmitter, orbital_hops])
	return {"key": key, "binding": local_binding.duplicate(true), "orbital_hops": orbital_hops}

# Activation describes operator intent, never confirmed remote state or
# verified reachability. Retarget/role/rack change invalidation is an owner
# transition: re-selecting the old binding cannot by itself reactivate it.
static func bridge_record(directory: Dictionary, local_binding: Dictionary,
		path_nodes: Array, path_edges: Array, activation: String) -> Dictionary:
	if activation not in ACTIVATION_STATES:
		return {}
	var identity := bridge_identity(directory, local_binding, path_nodes, path_edges)
	if identity.is_empty():
		return {}
	identity["activation"] = activation
	return identity
