extends RefCounted
## Local decoder demonstration, not an actual cryptographic service or narrative.
## Exact authored fixture identities; no generated keys, results or background work.
const PACKAGE := "sample.bank.dec.v1"
const SOURCE := "DECODER SAMPLE"
const INPUTS := {
	"sample.decoder.traverse.v1": {"title": "South traverse / 12", "cipher": "0a02150e030e060967130214137d67012e21332f6735222b263e6734332e2b2b67282967332f2267282b2367242f262929222b672526292c69"},
	"sample.decoder.weather.v1": {"title": "Weather log / 07", "cipher": "373f28333e333b345a2e3f292e405a39161f1b085a0d1f1b0e121f085a1f020a1f190e1f1e5a1b1c0e1f085a1415151454"}
}
const KEYS := {"winter": 71, "survey": 122}
const LABELS := {"winter": "Winter rotation", "survey": "Survey section"}
var _installed := false
# A bounded association of the exact source with its successfully applied key.
# Plaintext is derived on demand, not stored as a second archive record.
var _decoded: Dictionary = {}

static func definition(id: String) -> Dictionary:
	if not INPUTS.has(id):
		return {}
	var input: Dictionary = INPUTS[id]
	return {"category": "DOCUMENTS", "title": input.title, "size": int(String(input.cipher).length()/2.0),
		"body": "SEALED DECODER SAMPLE / NONCANONICAL\n\n"+String(input.cipher)}

static func _decode(id: String, key: String) -> String:
	if not INPUTS.has(id) or not KEYS.has(key):
		return ""
	var data: PackedByteArray = String(INPUTS[id].cipher).hex_decode()
	for i in data.size():
		data[i] = data[i] ^ int(KEYS[key])
	var result := data.get_string_from_ascii()
	# Fixture format marker, not security authentication.
	return result if result.begins_with("MERIDIAN TEST: ") else ""

func command(action: String, id: String, key: String, archive) -> Dictionary:
	if archive.software_manifest(PACKAGE).is_empty():
		return {"accepted": false, "message": "DECODER PACKAGE NOT RETAINED"}
	match action:
		"install":
			if not _installed and id.is_empty() and key.is_empty():
				_installed = true
				return {"accepted": true, "message": "DECODER INSTALLED"}
		"remove":
			if _installed and id.is_empty() and key.is_empty():
				_installed = false
				return {"accepted": true, "message": "DECODER REMOVED / RESULTS RETAINED"}
		"decode":
			if not _installed:
				return {"accepted": false, "message": "INSTALL DECODER FIRST"}
			if not archive.contains(id) or not INPUTS.has(id) or not KEYS.has(key):
				return {"accepted": false, "message": "SELECT RETAINED INPUT AND KEY"}
			if _decoded.has(id):
				return {"accepted": false, "message": "RECORD ALREADY DECODED"}
			var result := _decode(id,key)
			if result.is_empty():
				return {"accepted": false, "message": "KEY REJECTED / FORMAT MISMATCH"}
			_decoded[id] = key
			return {"accepted": true, "message": "DECODE COMPLETE / ORIGINAL RETAINED"}
	return {"accepted": false, "message": "INVALID DECODER COMMAND"}

func readings(archive) -> Dictionary:
	if archive.software_manifest(PACKAGE).is_empty():
		return {}
	var inputs: Array[Dictionary] = []
	for id in INPUTS:
		if archive.contains(id):
			inputs.append({"id": id, "title": INPUTS[id].title, "decoded": _decoded.has(id),
				"result": _decode(id,String(_decoded[id])) if _decoded.has(id) else ""})
	return {"installed": _installed, "inputs": inputs, "keys": LABELS.duplicate()}

func export_state() -> Dictionary:
	return {"installed": _installed, "decoded": _decoded.duplicate()}

func restore_state(snapshot: Dictionary, archive) -> bool:
	if snapshot.size() != 2 or not snapshot.get("installed") is bool or not snapshot.get("decoded") is Dictionary:
		return false
	if (snapshot.installed or not snapshot.decoded.is_empty()) and archive.software_manifest(PACKAGE).is_empty():
		return false
	for id in snapshot.decoded:
		var key: Variant = snapshot.decoded[id]
		if not id is String or not key is String or not archive.contains(id) or _decode(id,key).is_empty():
			return false
	_installed = snapshot.installed
	_decoded = snapshot.decoded.duplicate()
	return true
