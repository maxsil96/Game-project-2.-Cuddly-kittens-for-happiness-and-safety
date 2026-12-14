extends RefCounted
## Immutable authored content shared by remote descriptors and the local
## archive resolver. The body is never sent as a simulated byte buffer.
const WX_ID := "wx01.technical.v1"
const WX_DESCRIPTOR := {"id": WX_ID, "title": "WX-01 — Technical Description",
	"category": "DOCUMENTS", "size": 8192, "issued_at": 0}
# Scoped transport/receipt test content, deliberately absent from every
# commissioned repository. It does not introduce a normal-world unlock.
const SOFTWARE_TEST_ID := "fixture.software.receipt.v1"
const SOFTWARE_TEST_DESCRIPTOR := {"id": SOFTWARE_TEST_ID, "title": "Cassette transfer test / noncanonical",
	"category": "SOFTWARE", "size": 32000, "issued_at": 0}
const DEFINITIONS := {
	SOFTWARE_TEST_ID: {"source": "WX-01", "scope": "software-receipt-test", "descriptor": SOFTWARE_TEST_DESCRIPTOR,
		"software": {"group": 0, "code": "TST", "rev": "1", "short_name": "Transfer test", "unit": "TEST",
			"effect": "Noncanonical transfer presentation fixture.", "note": "No remote operation or unlock."},
		"body": "SOFTWARE RECEIPT TEST ONLY / NOT SCENARIO CANON."},
	WX_ID: {"source": "WX-01", "scope": "legacy", "descriptor": WX_DESCRIPTOR,
		"body": "WX-01 is a remote meteorological observation installation within Meridian's regional communications network. Its communications equipment provides access to local records through a supported data service.\n\nThis document identifies the installation and provides an initial technical reference for visiting operators. Detailed equipment specifications and reporting arrangements are to be supplied in a subsequent revision."}
}

static func definition(id: String) -> Dictionary:
	return DEFINITIONS.get(id, {})

# Static content is bound to a commissioned scenario scope and stable source
# identity, never to a coincident designation in another topology.
static func repository_entries(source: String, scope: String = "legacy") -> Array:
	var entries := []
	for id in DEFINITIONS:
		var record: Dictionary = DEFINITIONS[id]
		if record.source == source and record.scope == scope:
			entries.append(record.descriptor.duplicate(true))
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a.id) < String(b.id))
	return entries

static func descriptor_for(source: String, id: String, scope: String = "legacy") -> Dictionary:
	var record: Dictionary = DEFINITIONS.get(id, {})
	if record.get("source", "") != source or record.get("scope", "") != scope:
		return {}
	return record.descriptor.duplicate(true)
