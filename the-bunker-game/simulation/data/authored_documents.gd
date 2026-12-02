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
