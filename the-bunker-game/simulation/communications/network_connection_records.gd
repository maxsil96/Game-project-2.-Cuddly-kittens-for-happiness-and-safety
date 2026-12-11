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
		observed: String = "UNKNOWN", observed_at: int = -1, observed_sequence: int = -1) -> Dictionary:
	if edge_kind(directory, edge_id).is_empty() or desired not in DESIRED_STATES or observed not in OBSERVED_STATES:
		return {}
	if (observed == "UNKNOWN" and (observed_at != -1 or observed_sequence != -1)) or (observed != "UNKNOWN" and (observed_at < 0 or observed_sequence < 1)):
		return {}
	return {"edge": edge_id, "desired": desired, "observed": observed, "observed_at": observed_at, "observed_sequence": observed_sequence}

# Stable physical configuration, NOT a readiness or observation snapshot.
# Native equipment owners will validate current racks/targets/roles and supply
# this descriptor; comparison alone is insufficient to re-enable a dormant bridge.
# For HF channel is explicit; for SAT-LR transmitter identifies the paired roles.
static func terrestrial_uplink(uplink: String) -> bool:
	return uplink in ["HF-01", "VHF-01"]

static func binding(directory: Dictionary, uplink: String, target: String, rack: String,
		channel: String = "", transmitter: String = "") -> Dictionary:
	var nodes: Dictionary = directory.get("nodes", {})
	if rack not in ["NET-01", "NET-02"] or not nodes.has(target):
		return {}
	var orbital: bool = nodes[target].kind == "ORBITAL"
	match uplink:
		"HF-01", "VHF-01":
			if orbital or not transmitter.is_empty():
				return {}
			var definition: Dictionary = nodes[target]
			if definition.has("ground_anchor"):
				var band := "HF" if uplink == "HF-01" else "VHF"
				if channel != target or band not in definition.get("local_bands", []):
					return {}
			elif uplink != "HF-01" or target != "RLY-01" or channel != "A":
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
	if terrestrial_uplink(local_binding.uplink) and orbital_hops.is_empty():
		return {}
	# Explicit ordered array makes the key independent of dictionary insertion
	# order and avoids delimiter ambiguity. Store structured fields alongside it.
	var key := bridge_key(local_binding, orbital_hops)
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

static func bridge_key(local_binding: Dictionary, orbital_hops: Array) -> String:
	return JSON.stringify([local_binding.uplink, local_binding.target, local_binding.rack,
		local_binding.channel, local_binding.transmitter, orbital_hops])

# Ground paths are intentionally not stored in bridge identity. Validate the
# ordered orbital segments and the intervening compatible ground connectivity
# without consulting actual availability, local configuration or predictions.
static func _ground_reachable(directory: Dictionary, start: String, finish: String) -> bool:
	if start == finish:
		return true
	if directory.nodes[start].kind == "ORBITAL" or directory.nodes[finish].kind == "ORBITAL":
		return false
	var seen := {}
	seen[start] = true
	var queue: Array[String] = [start]
	while not queue.is_empty():
		var node: String = queue.pop_front()
		if not directory.nodes[node].forward:
			continue
		for edge_id in directory.edges:
			if edge_kind(directory, edge_id) != "GROUND":
				continue
			var edge: Dictionary = directory.edges[edge_id]
			var other: String = edge.b if edge.a == node else (edge.a if edge.b == node else "")
			if other.is_empty() or seen.has(other):
				continue
			if other == finish:
				return true
			seen[other] = true
			queue.append(other)
	return false

static func valid_bridge_record(directory: Dictionary, key: String, value: Variant) -> bool:
	if not value is Dictionary or value.size() != 4 or value.get("key") != key or not value.get("binding") is Dictionary or not value.get("orbital_hops") is Array or value.get("activation") not in ACTIVATION_STATES:
		return false
	if not valid_binding(directory, value.binding) or value.orbital_hops.size() >= directory.nodes.size():
		return false
	if terrestrial_uplink(value.binding.uplink) and value.orbital_hops.is_empty():
		return false
	var tail: String = value.binding.target
	var seen_edges := {}
	var departed := {}
	for hop in value.orbital_hops:
		if not hop is Array or hop.size() != 3:
			return false
		for part in hop:
			if not part is String:
				return false
		if seen_edges.has(hop[0]) or edge_kind(directory, hop[0]) != "ORBITAL":
			return false
		var edge: Dictionary = directory.edges[hop[0]]
		if not ((edge.a == hop[1] and edge.b == hop[2]) or (edge.b == hop[1] and edge.a == hop[2])):
			return false
		if not _ground_reachable(directory, tail, hop[1]) or not directory.nodes[hop[1]].forward or (tail != hop[1] and not directory.nodes[tail].forward) or departed.has(hop[1]) or departed.has(hop[2]):
			return false
		seen_edges[hop[0]] = true
		departed[hop[1]] = true
		tail = hop[2]
	return key == bridge_key(value.binding, value.orbital_hops)
