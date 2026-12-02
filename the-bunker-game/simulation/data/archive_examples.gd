extends RefCounted
## Illustrative local developer records, not scenario canon or acquired data.
## Stable versioned identities are serialized, authored bodies are not.
const AUTHORED := {
	"sample.environment.v1": {"title": "Weather observation summary", "category": "ENVIRONMENTAL", "size": 2400,
		"body": "EXAMPLE DOCUMENT — NOT LIVE WEATHER\n\nObservation summary from an illustrative monitoring station. Wind conditions and visibility would be reported with their observation time. No current forecast or operational warning is implied."},
	"sample.infrastructure.v1": {"title": "Regional infrastructure register", "category": "INFRASTRUCTURE", "size": 18000,
		"body": "EXAMPLE DIRECTORY — NOT IMPORTABLE\n\nA future directory record may contain installation identifiers, supported services and compatible links. This example does not identify or discover any additional station or orbit."},
	"sample.software.v1": {"title": "Network control software / example package", "category": "SOFTWARE", "size": 2400000,
		"body": "EXAMPLE SOFTWARE PACKAGE\n\nManifest: network control demonstration, revision 1.\nInstallation support is not implemented. No capability or equipment state is changed by viewing this record."},
	"sample.correspondence.v1": {"title": "RE: Commissioning documentation", "category": "CORRESPONDENCE", "size": 3200,
		"body": "EXAMPLE CORRESPONDENCE — NOT SCENARIO CANON\n\nFROM: Engineering office\nTO: Station operations\n\nPlease retain the commissioning documentation locally for reference. Further revisions will be circulated once the review is complete.\n\nEND OF MESSAGE"},
	"sample.document.v1": {"title": "Equipment inspection / example report", "category": "DOCUMENTS", "size": 42000,
		"body": "EXAMPLE REPORT — NOT EQUIPMENT TELEMETRY\n\nInspection records should distinguish the observed condition from the suspected cause. Document unavailable readings and record the time of inspection. An unverified finding is not confirmation of a fault."}
}
const ROUTINE := {"title": "Routine weather sample", "category": "ENVIRONMENTAL", "size": 1800,
	"fields": {"Temperature (C)": -18.4, "Wind (km/h)": 32, "Visibility": "Illustrative only", "Source": "DEVELOPER SAMPLE"}}
