extends RefCounted
## Owner-supplied authored narrative, independent of acquisition placement.
## Selected entertainment records also belong to the initial local library.
## Other narrative definitions remain explicit developer previews.
## Metadata is authoring-only; do not project it into the player-facing UI.
## Links are opaque keys, not paths. Size is preview text bytes only, not a
## final simulated transfer/package/media size. Zero-byte MEDIA definitions
## have provisional simulated size independent of mapped local playback.
## Preserve versioned identities.

const PREVIEW_SOURCE := "NARRATIVE PREVIEW"
const STARTING_SOURCE := "INITIAL LIBRARY"
const STARTING_ENTERTAINMENT := [
	"narrative.entertainment.01.v1", "narrative.entertainment.media.01.v1",
	"narrative.entertainment.02.v1", "narrative.entertainment.media.02.v1",
]
# Provisional titles only; actual manual text will be authored separately.
const MANUAL_PLACEHOLDER := "CONTENTS PENDING AUTHORING."
const MANUAL_TITLES := {
	"manual.main.v1": "MAIN — Operator Manual",
	"manual.electrical.v1": "ELECTRICAL — Operator Manual",
	"manual.comms.v1": "COMMS — Operator Manual",
	"manual.logistics.v1": "LOGISTICS — Operator Manual",
	"manual.data.v1": "DATA — Operator Manual",
	"manual.config.v1": "CONFIG — Operator Manual",
}

static func is_starting_id(id: String) -> bool:
	return id in STARTING_ENTERTAINMENT or MANUAL_TITLES.has(id)

static func starting_definition(id: String) -> Dictionary:
	if MANUAL_TITLES.has(id):
		return {"title": MANUAL_TITLES[id], "category": "DOCUMENTS",
			"size": MANUAL_PLACEHOLDER.to_utf8_buffer().size(), "body": MANUAL_PLACEHOLDER}
	if id in STARTING_ENTERTAINMENT:
		return DEFINITIONS[id]
	return {}
const DEFINITIONS := {
	"narrative.entertainment.01.v1": {
		"title": "Entertainment Channels update (1)", "category": "CORRESPONDENCE", "size": 307,
		"metadata": {"tags":["mail"],"link":"entertainment1","attachment":"D7C04004808.VTR","ai":false},
		"fields": {"sender":"NET:7C04.91B2\\\\\\\\ID:Mel","attachment":"D7C04004808.VTR","attachment_id":"narrative.entertainment.media.01.v1"},
		"body": "I cant really vouch for the content but this is the forward of the latest entertainment update.\n\nIt consists of 20 payloads. So I'll let it crawl through the network. It's probably going to take some time. "
	},
	"narrative.entertainment.02.v1": {
		"title": "Entertainment Channels update (2)", "category": "CORRESPONDENCE", "size": 164,
		"metadata": {"tags":["mail"],"link":"entertainment2","attachment":"D7C04004812.VTR","ai":false},
		"fields": {"sender":"NET:7C04.91B2\\\\\\\\ID:Mel","attachment":"D7C04004812.VTR","attachment_id":"narrative.entertainment.media.02.v1"},
		"body": "I'm not even going to try to reserve satellite time for this. "
	},
	"narrative.entertainment.03.v1": {
		"title": "Entertainment Channels update (3)", "category": "CORRESPONDENCE", "size": 239,
		"metadata": {"tags":["mail"],"link":"entertainment3","attachment":"D7C04004841.VTR","ai":false},
		"fields": {"sender":"NET:7C04.91B2\\\\\\\\ID:Mel","attachment":"D7C04004841.VTR","attachment_id":"narrative.entertainment.media.03.v1"},
		"body": "Can't they make even a little room in the budget for something proper. \nEven so, this cannot be the best that Public Access has to offer. "
	},
	"narrative.entertainment.04.v1": {
		"title": "Entertainment Channels update (4)", "category": "CORRESPONDENCE", "size": 311,
		"metadata": {"tags":["mail"],"link":"entertainment4","attachment":"D7C04004852.VTR","ai":false},
		"fields": {"sender":"NET:7C04.91B2\\\\\\\\ID:Mel","attachment":"D7C04004852.VTR","attachment_id":"narrative.entertainment.media.04.v1"},
		"body": "Sorry for the delay. The payloads keep getting stuck because some priority scheduler downstream has assigned entertainment updates fairly low.\n\nI think this keeps happening at different nodes during the routing. "
	},
	"narrative.entertainment.05.v1": {
		"title": "Entertainment Channels update (5)", "category": "CORRESPONDENCE", "size": 395,
		"metadata": {"tags":["mail"],"link":"entertainment5","attachment":"D7C04004863.VTR","ai":false},
		"fields": {"sender":"NET:7C04.91B2\\\\\\\\ID:Mel","attachment":"D7C04004863.VTR","attachment_id":"narrative.entertainment.media.05.v1"},
		"body": "My colleague told me that they did try to get us some proper shows, even movies. \nTurns out transmitting them over the relay network would make them public domain. \nMakes sense when you think about it. \n\nUnless something is explicitly classified it goes to the public domain, these messages too. "
	},
	"narrative.entertainment.06.v1": {
		"title": "Entertainment Channels update (6)", "category": "CORRESPONDENCE", "size": 209,
		"metadata": {"tags":["mail"],"link":"entertainment6","attachment":"D7C04004879.VTR","ai":false},
		"fields": {"sender":"NET:7C04.91B2\\\\\\\\ID:Mel","attachment":"D7C04004879.VTR","attachment_id":"narrative.entertainment.media.06.v1"},
		"body": "So I guess they would have to either classify.. this.. or make a new law, \nspecifically exempting us somehow. "
	},
	"narrative.entertainment.07.v1": {
		"title": "Entertainment Channels update (7)", "category": "CORRESPONDENCE", "size": 259,
		"metadata": {"tags":["mail"],"link":"entertainment7","attachment":"D7C04004884.VTR","ai":false},
		"fields": {"sender":"NET:7C04.91B2\\\\\\\\ID:Mel","attachment":"D7C04004884.VTR","attachment_id":"narrative.entertainment.media.07.v1"},
		"body": "Payload seven. I forwarded the others downstream. \n\nIf they get stuck again I'll defer forwarding them to the person topologically closest to the stuck node. "
	},
	"narrative.entertainment.08.v1": {
		"title": "Entertainment Channels update (8)", "category": "CORRESPONDENCE", "size": 233,
		"metadata": {"tags":["mail"],"link":"entertainment8","attachment":"D7C04004906.VTR","ai":false},
		"fields": {"sender":"NET:7C04.91B2\\\\\\\\ID:Mel","attachment":"D7C04004906.VTR","attachment_id":"narrative.entertainment.media.08.v1"},
		"body": "I'm going to raise the issue at the next epr meeting. \nReach out to me if you're interested in putting your name down on the issue. "
	},
	"narrative.entertainment.09.v1": {
		"title": "Entertainment Channels update (9)", "category": "CORRESPONDENCE", "size": 173,
		"metadata": {"tags":["mail"],"link":"entertainment9","attachment":"D7C04004912.VTR","ai":false},
		"fields": {"sender":"NET:7C04.91B2\\\\\\\\ID:Mel","attachment":"D7C04004912.VTR","attachment_id":"narrative.entertainment.media.09.v1"},
		"body": "By \"the issue\" I meant the issue of the entertainment content being this. "
	},
	"narrative.entertainment.10.v1": {
		"title": "Entertainment Channels update (10)", "category": "CORRESPONDENCE", "size": 113,
		"metadata": {"tags":["mail"],"link":"entertainment10","attachment":"D7C04004937.VTR","ai":false},
		"fields": {"sender":"NET:7C04.91B2\\\\\\\\ID:Mel","attachment":"D7C04004937.VTR","attachment_id":"narrative.entertainment.media.10.v1"},
		"body": "Payload ten. "
	},
	"narrative.entertainment.media.01.v1": {
		"title": "D7C04004808.VTR", "category": "MEDIA", "size": 0,
		"metadata": {"tags":["media"],"link":"entertainment1","ai":false},
		"body": ""
	},
	"narrative.entertainment.media.02.v1": {
		"title": "D7C04004812.VTR", "category": "MEDIA", "size": 0,
		"metadata": {"tags":["media"],"link":"entertainment2","ai":false},
		"body": ""
	},
	"narrative.entertainment.media.03.v1": {
		"title": "D7C04004841.VTR", "category": "MEDIA", "size": 0,
		"metadata": {"tags":["media"],"link":"entertainment3","ai":false},
		"body": ""
	},
	"narrative.entertainment.media.04.v1": {
		"title": "D7C04004852.VTR", "category": "MEDIA", "size": 0,
		"metadata": {"tags":["media"],"link":"entertainment4","ai":false},
		"body": ""
	},
	"narrative.entertainment.media.05.v1": {
		"title": "D7C04004863.VTR", "category": "MEDIA", "size": 0,
		"metadata": {"tags":["media"],"link":"entertainment5","ai":false},
		"body": ""
	},
	"narrative.entertainment.media.06.v1": {
		"title": "D7C04004879.VTR", "category": "MEDIA", "size": 0,
		"metadata": {"tags":["media"],"link":"entertainment6","ai":false},
		"body": ""
	},
	"narrative.entertainment.media.07.v1": {
		"title": "D7C04004884.VTR", "category": "MEDIA", "size": 0,
		"metadata": {"tags":["media"],"link":"entertainment7","ai":false},
		"body": ""
	},
	"narrative.entertainment.media.08.v1": {
		"title": "D7C04004906.VTR", "category": "MEDIA", "size": 0,
		"metadata": {"tags":["media"],"link":"entertainment8","ai":false},
		"body": ""
	},
	"narrative.entertainment.media.09.v1": {
		"title": "D7C04004912.VTR", "category": "MEDIA", "size": 0,
		"metadata": {"tags":["media"],"link":"entertainment9","ai":false},
		"body": ""
	},
	"narrative.entertainment.media.10.v1": {
		"title": "D7C04004937.VTR", "category": "MEDIA", "size": 0,
		"metadata": {"tags":["media"],"link":"entertainment10","ai":false},
		"body": ""
	},
	"narrative.sentryguns.entry.v1": {
		"title": "TACTICAL SYSTEMS INTERFACE", "category": "DOCUMENTS", "size": 1995,
		"metadata": {"tags":["entry","ai"],"link":"sentryguns","ai":true},
		"body": "TACTICAL SYSTEMS INTERFACE\n\nFIRMWARE ISSUE NO. 04\nREVISION 2.08\nDISTRIBUTION: RESTRICTED\n\n1. PURPOSE\n\nThe Tactical Systems Interface (TSI) firmware provides facilities for the supervision and control of tactical equipment fitted at military establishments and designated civil installations.\n\n2. GENERAL PROVISIONS\n\nUnder existing total defence arrangements, special protective measures are provided for at civil installations whose continued operation or preservation is deemed essential in time of war or threat of war.\n\nSuch measures may comprise permanent fortifications, observation and surveillance apparatus, automatic defensive installations and associated technical equipment.\n\nEquipment provided under these arrangements shall be maintained in a state of readiness without prejudice to the ordinary peacetime functions of the establishment concerned.\n\nResponsibility for the provision, inspection and technical serviceability of such equipment rests with the designated defence authority.\n\n3. FUNCTION\n\nThe TSI firmware supplements the standard installation control system. The extent of the supervisory and control facilities made available is determined by the type and complement of equipment fitted at the establishment concerned.\n\nFacilities for the control of equipment reserved for defence purposes are omitted from the standard civil issue of station control firmware.\n\nInformation concerning the existence, disposition and capabilities of such equipment shall be communicated to civil operating personnel only insofar as is necessary for the discharge of their assigned duties.\n\n4. CONDITIONS OF ISSUE\n\nThe firmware is issued for the purposes of technical inspection, servicing, readiness exercises and operational use under the applicable defence provisions.\n\nInstallation of the firmware does not in itself constitute authority to place the equipment in service.\n\nReproduction and further distribution are subject to the regulations governing defence technical publications."
	},
	"narrative.sentryguns.firmware.v1": {
		"title": "TACTICAL SYSTEMS INTERFACE (TSI)", "category": "SOFTWARE", "size": 403,
		"metadata": {"tags":["firmware","ai"],"link":"sentryguns","ai":true},
		"body": "TACTICAL SYSTEMS INTERFACE (TSI)\nFIRMWARE ISSUE NO. 04\nREVISION 2.08\nDESIGNATION: TSI-FW/04\nDISTRIBUTION: RESTRICTED\n\nSupplementary control firmware for tactical equipment fitted at designated total defence installations. Provides supervisory and operational control facilities omitted from the standard civil issue of station control firmware.\n\nFor use in accordance with applicable defence provisions."
	},
}
