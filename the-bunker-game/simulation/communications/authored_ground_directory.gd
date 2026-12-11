extends RefCounted
## Pure adapter for the validated compiler manifest. Not the production
## scenario selector. Ground graph excludes Meridian native uplinks.
## Do not expose the actual manifest to NETWORK or other presentation code.

static func directory(manifest: Dictionary, known_only: bool) -> Dictionary:
	var source: Dictionary = manifest.initial_known if known_only else manifest.actual
	var nodes := {}
	var edges := {}
	for id in source.nodes:
		var record: Dictionary = source.nodes[id]
		var anchor := Vector2(float(record.anchor[0]), float(record.anchor[1]))
		nodes[id] = {"kind": record.kind, "designation": record.designation,
			"position": Vector2((anchor.x - 80.0) / 2720.0, (anchor.y - 205.0) / 190.0),
			"ground_anchor": anchor, "hf": record.hf, "vhf": record.vhf,
			"dishes": int(record.dishes), "forward": record.forward}
	for link in source.local_links.values():
		if nodes.has(link.target):
			var bands: Array = nodes[link.target].get("local_bands", [])
			if link.band not in bands:
				bands.append(link.band)
			nodes[link.target]["local_bands"] = bands
	for id in source.edges:
		var edge: Dictionary = source.edges[id]
		edges[id] = {"a": edge.a, "b": edge.b, "band": edge.band,
			"rate": int(edge.rate), "latency": int(edge.latency), "windows": []}
	return {"nodes": nodes, "edges": edges}

static func local_links(manifest: Dictionary, known_only: bool) -> Dictionary:
	var source: Dictionary = manifest.initial_known if known_only else manifest.actual
	var links := {}
	for id in source.local_links:
		var record: Dictionary = source.local_links[id]
		links[id] = {"target": record.target, "band": record.band,
			"rate": int(record.rate), "latency": int(record.latency)}
	return links

static func initial_conditions(manifest: Dictionary) -> Dictionary:
	var conditions := {}
	for id in manifest.actual.nodes:
		var record: Dictionary = manifest.actual.nodes[id]
		conditions[id] = {"online": record.online, "beacon": true,
			"receiver": true, "forward": record.forward,
			"dishes": int(record.dishes), "loss": 0.0}
	return conditions
