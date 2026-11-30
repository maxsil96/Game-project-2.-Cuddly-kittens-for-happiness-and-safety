extends RefCounted
## Versioned save-file transport. Owner schemas and live-state replacement are
## separate responsibilities. StationSession owns the paused save/load boundary.
const FORMAT_VERSION := 1
const MAGIC := 0x4D535631
const HEADER_BYTES := 40 # magic, payload size, SHA-256 digest
const MAX_PAYLOAD_BYTES := 64 * 1024 * 1024
const SLOT_COUNT := 5
const DEFAULT_DIRECTORY := "user://saves"

var _directory: String

func _init(directory: String = DEFAULT_DIRECTORY) -> void:
	_directory = directory

func absolute_directory() -> String:
	return ProjectSettings.globalize_path(_directory)

func ensure_directory() -> Error:
	return DirAccess.make_dir_recursive_absolute(absolute_directory())

# Register metadata only. AVAILABLE means a valid compatible envelope;
# complete owner consistency is checked at the actual load boundary.
func slot_register(scenario_id: String) -> Array[Dictionary]:
	var slots: Array[Dictionary] = []
	for slot in range(1, SLOT_COUNT + 1):
		var path := slot_path(slot)
		var info := {"slot": slot, "status": "EMPTY"}
		if FileAccess.file_exists(path):
			var result := read_slot(slot)
			info["modified_at"] = FileAccess.get_modified_time(path)
			if not result.ok:
				info["status"] = "INVALID"
				info["error"] = result.error
			elif result.data.scenario_id != scenario_id:
				info["status"] = "INVALID"
				info["error"] = "INCOMPATIBLE SCENARIO"
				info["fingerprint"] = result.fingerprint
			else:
				info["status"] = "AVAILABLE"
				info["saved_at"] = result.data.saved_at
				info["playable_seconds"] = result.data.playable_seconds
				info["fingerprint"] = result.fingerprint
		slots.append(info)
	return slots

func slot_path(slot: int) -> String:
	if slot < 1 or slot > SLOT_COUNT:
		return ""
	return _directory.path_join("slot_%02d.sav" % slot)

# Permit only explicit detached data. Do not silently serialize Objects as
# null, Callable, RID or NodePath. Owners may extend this vocabulary as needed.
static func valid_data(value: Variant, depth: int = 0) -> bool:
	if depth > 64:
		return false
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_STRING, TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_STRING_ARRAY:
			return true
		TYPE_FLOAT:
			return is_finite(value)
		TYPE_ARRAY:
			for item in value:
				if not valid_data(item, depth + 1):
					return false
			return true
		TYPE_DICTIONARY:
			for key in value:
				if not (key is String or key is int) or not valid_data(value[key], depth + 1):
					return false
			return true
	return false

static func envelope(scenario_id: String, playable_seconds: int, state: Dictionary) -> Dictionary:
	return {"format_version": FORMAT_VERSION, "scenario_id": scenario_id,
		"saved_at": int(Time.get_unix_time_from_system()), "playable_seconds": playable_seconds,
		"state": state.duplicate(true)}

static func _validate(data: Variant) -> String:
	if not data is Dictionary or data.size() != 5:
		return "INVALID SAVE ENVELOPE"
	if not data.get("format_version") is int or data.format_version != FORMAT_VERSION:
		return "UNSUPPORTED SAVE VERSION"
	if not data.get("scenario_id") is String or data.scenario_id.is_empty():
		return "INVALID SCENARIO"
	if not data.get("saved_at") is int or data.saved_at < 0:
		return "INVALID SAVE TIMESTAMP"
	if not data.get("playable_seconds") is int or data.playable_seconds < 0:
		return "INVALID PLAYABLE TIME"
	if not data.get("state") is Dictionary or data.state.is_empty() or not valid_data(data):
		return "INVALID SAVE DATA"
	return ""

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

static func _digest(payload: PackedByteArray) -> PackedByteArray:
	var hashing := HashingContext.new()
	if hashing.start(HashingContext.HASH_SHA256) != OK or hashing.update(payload) != OK:
		return PackedByteArray()
	return hashing.finish()

# Writes only a complete validated file, then replaces the destination from
# the same directory. Never delete the previous slot to make replacement work.
# A checksum detects accidental damage; it is not authentication.
func write_slot(slot: int, data: Dictionary, overwrite: bool = false) -> Dictionary:
	var path := slot_path(slot)
	if path.is_empty():
		return _failure("INVALID SLOT")
	var problem := _validate(data)
	if not problem.is_empty():
		return _failure(problem)
	if FileAccess.file_exists(path) and not overwrite:
		return _failure("OVERWRITE CONFIRMATION REQUIRED")
	var payload := var_to_bytes(data)
	if payload.is_empty() or payload.size() > MAX_PAYLOAD_BYTES:
		return _failure("SAVE DATA TOO LARGE OR EMPTY")
	var digest := _digest(payload)
	if digest.size() != 32:
		return _failure("CHECKSUM FAILED")
	var error := ensure_directory()
	if error != OK:
		return _failure("SAVE DIRECTORY: " + error_string(error))
	var temporary := path + ".tmp_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return _failure("OPEN SAVE: " + error_string(FileAccess.get_open_error()))
	file.store_32(MAGIC)
	file.store_32(payload.size())
	file.store_buffer(digest)
	file.store_buffer(payload)
	file.flush()
	error = file.get_error()
	file.close()
	if error != OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
		return _failure("WRITE SAVE: " + error_string(error))
	var verified := _read_path(temporary)
	if not verified.ok:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
		return verified
	if verified.data != data:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
		return _failure("SAVE ROUND TRIP CHANGED DATA")
	if FileAccess.file_exists(path) and not overwrite:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
		return _failure("OVERWRITE CONFIRMATION REQUIRED")
	error = DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary), ProjectSettings.globalize_path(path))
	if error != OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
		return _failure("REPLACE SAVE: " + error_string(error))
	return {"ok": true}

func read_slot(slot: int) -> Dictionary:
	var path := slot_path(slot)
	if path.is_empty():
		return _failure("INVALID SLOT")
	return _read_path(path)

func _read_path(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _failure("OPEN SAVE: " + error_string(FileAccess.get_open_error()))
	var length := file.get_length()
	if length <= HEADER_BYTES or length > HEADER_BYTES + MAX_PAYLOAD_BYTES:
		return _failure("INVALID SAVE LENGTH")
	if file.get_32() != MAGIC:
		return _failure("INVALID SAVE HEADER")
	var size := file.get_32()
	if size <= 0 or size > MAX_PAYLOAD_BYTES or length != HEADER_BYTES + size:
		return _failure("INVALID SAVE PAYLOAD LENGTH")
	var digest := file.get_buffer(32)
	var payload := file.get_buffer(size)
	if digest.size() != 32 or payload.size() != size or digest != _digest(payload):
		return _failure("SAVE CHECKSUM MISMATCH")
	# The object-enabled decoder must never be used for external save files.
	var data: Variant = bytes_to_var(payload)
	var problem := _validate(data)
	if not problem.is_empty():
		return _failure(problem)
	return {"ok": true, "data": data, "fingerprint": digest.hex_encode()}
