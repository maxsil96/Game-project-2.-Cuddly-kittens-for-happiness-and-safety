@tool
extends RefCounted
## Editor exports embed the current normalized source identity in the PCK.
## Source checkouts always hash the actual files; templates fail closed if
## the export plugin was absent or the identity is incomplete/stale.
const PACKED_PATH := "res://generated/data_bake_export_identity.json"
const SCHEMA := 1

static func disk_hashes(paths: Array) -> Dictionary:
	var hashes := {}
	for path in paths:
		if not FileAccess.file_exists(path):
			return {}
		hashes[path] = FileAccess.get_file_as_string(path).replace("\r\n", "\n").sha256_text()
	return hashes

static func valid_hashes(paths: Array, hashes: Dictionary) -> bool:
	if hashes.size() != paths.size():
		return false
	for path in paths:
		var digest = hashes.get(path, "")
		if not digest is String or digest.length() != 64 or not digest.is_valid_hex_number():
			return false
	return true

static func unpack(paths: Array, bank: String, manifest: Variant) -> Dictionary:
	if not manifest is Dictionary or manifest.get("schema", 0) != SCHEMA:
		return {}
	var hashes = manifest.get(bank, {})
	if not hashes is Dictionary or not valid_hashes(paths, hashes):
		return {}
	return hashes

static func current(paths: Array, bank: String) -> Dictionary:
	if not OS.has_feature("template"):
		return disk_hashes(paths)
	if not FileAccess.file_exists(PACKED_PATH):
		return {}
	return unpack(paths, bank, JSON.parse_string(FileAccess.get_file_as_string(PACKED_PATH)))
