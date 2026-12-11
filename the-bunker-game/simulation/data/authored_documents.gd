extends RefCounted
## Immutable authored content shared by remote descriptors and the local
## archive resolver. The body is never sent as a simulated byte buffer.
const WX_ID := "wx01.technical.v1"
const WX_DESCRIPTOR := {"id": WX_ID, "title": "WX-01 — Technical Description",
	"category": "DOCUMENTS", "size": 8192, "issued_at": 0}
const DEFINITIONS := {
	WX_ID: {"source": "WX-01", "descriptor": WX_DESCRIPTOR,
		"body": "WX-01 is a remote meteorological observation installation within Meridian's regional communications network. Its communications equipment provides access to local records through a supported data service.\n\nThis document identifies the installation and provides an initial technical reference for visiting operators. Detailed equipment specifications and reporting arrangements are to be supplied in a subsequent revision."}
}

static func definition(id: String) -> Dictionary:
	return DEFINITIONS.get(id, {})

# Static authored content is indexed by stable source identity, not category
# or map position. Existing WX constants remain for regression compatibility.
static func repository_entries(source: String) -> Array:
	var entries := []
	for id in DEFINITIONS:
		var record: Dictionary = DEFINITIONS[id]
		if record.source == source:
			entries.append(record.descriptor.duplicate(true))
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a.id) < String(b.id))
	return entries

static func descriptor_for(source: String, id: String) -> Dictionary:
	var record: Dictionary = DEFINITIONS.get(id, {})
	if record.get("source", "") != source:
		return {}
	return record.descriptor.duplicate(true)
