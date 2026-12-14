extends RefCounted
## Compact detached presentation of the archive-owned local working copy.
## Staged means copy complete, not route, recipient or transport readiness.
static func fields(ram: Dictionary) -> Array:
	if ram.is_empty():
		return ["EMPTY", "", "muted"]
	var identity := "%s %s" % [ram.code, ram.rev]
	return ["STAGED" if ram.staged else "COPYING", identity, "accent" if ram.staged else "text_bright"]

static func caption(status: Array) -> String:
	return str(status[0]) if status[1].is_empty() else "%s %s" % [status[0], status[1]]
