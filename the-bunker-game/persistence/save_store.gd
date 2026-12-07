extends RefCounted
## Versioned save-file transport. Owner schemas and live-state replacement are
## separate responsibilities. StationSession owns the paused save/load boundary.
const FORMAT_VERSION := 31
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

# Register checks the envelope, not complete station consistency.
func slot_register(scenario_id: String) -> Array[Dictionary]:
	var slots: Array[Dictionary] = []
	for slot in range(1, SLOT_COUNT + 1):
		var inspected := _inspect_slot(slot_path(slot))
		var result: Dictionary = inspected.selected
		var info := {"slot": slot, "status": "EMPTY", "identity": inspected.identity}
		if inspected.occupied:
			if not result.ok:
				info["status"] = "INVALID"
				info["error"] = result.error
			elif result.data.scenario_id != scenario_id:
				info["status"] = "INVALID"
				info["error"] = "INCOMPATIBLE SCENARIO"
			else:
				info["status"] = "AVAILABLE"
				info["saved_at"] = result.data.saved_at
				info["playable_seconds"] = result.data.playable_seconds
				info["recovered"] = inspected.recovered
		slots.append(info)
	return slots

# Both file identities participate in confirmation, including damaged files.
func _inspect_slot(path: String) -> Dictionary:
	var primary := _inspect_file(path)
	var backup := _inspect_file(path + ".bak")
	var recovered: bool = not primary.ok and backup.ok
	var selected: Dictionary = backup if recovered or not primary.identity.exists else primary
	return {"primary": primary, "backup": backup, "selected": selected,
		"recovered": recovered, "occupied": primary.identity.exists or backup.identity.exists,
		"identity": {"primary": primary.identity, "backup": backup.identity}}

func _inspect_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(path)):
			return _with_identity(_failure("SAVE PATH IS A DIRECTORY"), true, "")
		return _with_identity(_failure("EMPTY SLOT"), false, "")
	return _read_path(path)

static func _with_identity(result: Dictionary, exists: bool, fingerprint: String) -> Dictionary:
	result["identity"] = {"exists": exists, "sha256": fingerprint}
	return result

static func _identity_readable(identity: Dictionary) -> bool:
	for item in identity.values():
		if item.exists and item.sha256.is_empty():
			return false
	return true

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

# Godot's Windows rename removes an existing destination first. Move only
# to absent paths; retain the old file as .bak until verification succeeds.
# Concurrent external writers are unsupported; content checks detect changes
# up to the final operation boundary, not a filesystem-wide lock.
func write_slot(slot: int, data: Dictionary, overwrite: bool = false, expected_identity: Variant = null) -> Dictionary:
	var path := slot_path(slot)
	if path.is_empty():
		return _failure("INVALID SLOT")
	var problem := _validate(data)
	if not problem.is_empty():
		return _failure(problem)
	var initial := _inspect_slot(path)
	if expected_identity != null and initial.identity != expected_identity:
		return _failure("SLOT CHANGED — REVIEW BEFORE CONFIRMING AGAIN")
	if not _identity_readable(initial.identity):
		return _failure("CANNOT IDENTIFY EXISTING SAVE")
	if initial.occupied and not overwrite:
		return _failure("OVERWRITE CONFIRMATION REQUIRED")
	# Retain only the identity, not decoded previous state during encoding.
	var previous_identity: Dictionary = initial.identity
	initial.clear()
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
	var current := _inspect_slot(path)
	if current.identity != previous_identity:
		_remove(temporary)
		return _failure("SLOT CHANGED — REVIEW BEFORE CONFIRMING AGAIN")
	var new_identity: Dictionary = verified.identity
	verified.clear()
	var result := _install_verified(path, temporary, current, new_identity)
	_remove(temporary)
	return result

# Narrow filesystem boundary for failed-move regression tests.
func _move_to_empty(source: String, destination: String) -> Error:
	if FileAccess.file_exists(destination) or DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(destination)):
		return ERR_ALREADY_EXISTS
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(source), ProjectSettings.globalize_path(destination))

func _remove(path: String) -> Error:
	if not FileAccess.file_exists(path):
		return OK
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _install_verified(path: String, temporary: String, current: Dictionary, new_identity: Dictionary) -> Dictionary:
	var backup_path := path + ".bak"
	var error: Error
	if current.primary.identity.exists:
		if current.recovered:
			# The backup is the only readable save. Keep it through replacement.
			error = _remove(path)
		else:
			# The primary takes precedence over a leftover backup.
			error = _remove(backup_path)
			if error == OK:
				error = _move_to_empty(path, backup_path)
		if error != OK:
			return _failure("PRESERVE PREVIOUS SAVE: " + error_string(error))
		var preserved := _inspect_file(backup_path)
		var expected: Dictionary = current.backup.identity if current.recovered else current.primary.identity
		if preserved.identity != expected:
			return _failure("PREVIOUS SAVE CHANGED — CHECK SAVE FOLDER")
	error = _move_to_empty(temporary, path)
	if error != OK:
		# Never delete the backup or attempt another destructive rename.
		return _failure("INSTALL SAVE: " + error_string(error) + " / PREVIOUS FILE RETAINED IF PRESENT")
	var installed := _read_path(path)
	if not installed.ok or installed.identity != new_identity:
		return _failure("INSTALLED SAVE FAILED VERIFICATION / CHECK SAVE FOLDER")
	# A cleanup error does not invalidate the verified new primary.
	var cleanup := _remove(backup_path)
	return {"ok": true, "backup_retained": cleanup != OK}

func read_slot(slot: int, expected_identity: Variant = null) -> Dictionary:
	var path := slot_path(slot)
	if path.is_empty():
		return _failure("INVALID SLOT")
	var inspected := _inspect_slot(path)
	if expected_identity != null and inspected.identity != expected_identity:
		return _failure("SLOT CHANGED — REVIEW BEFORE CONFIRMING AGAIN")
	var result: Dictionary = inspected.selected
	result["recovered"] = inspected.recovered
	return result

func _read_path(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _with_identity(_failure("OPEN SAVE: " + error_string(FileAccess.get_open_error())), true, "")
	var length := file.get_length()
	if length > HEADER_BYTES + MAX_PAYLOAD_BYTES:
		file.close()
		# Streaming file hash for an oversized invalid slot.
		return _with_identity(_failure("INVALID SAVE LENGTH"), true, FileAccess.get_sha256(path))
	var raw := file.get_buffer(length) if length > 0 else PackedByteArray()
	file.close()
	if raw.size() != length:
		return _with_identity(_failure("INCOMPLETE SAVE READ"), true, "")
	var fingerprint := _digest(raw).hex_encode() if length > 0 else "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
	return _with_identity(_decode(raw), true, fingerprint)

func _decode(raw: PackedByteArray) -> Dictionary:
	var length := raw.size()
	if length <= HEADER_BYTES:
		return _failure("INVALID SAVE LENGTH")
	if raw.decode_u32(0) != MAGIC:
		return _failure("INVALID SAVE HEADER")
	var size := raw.decode_u32(4)
	if size <= 0 or size > MAX_PAYLOAD_BYTES or length != HEADER_BYTES + size:
		return _failure("INVALID SAVE PAYLOAD LENGTH")
	var digest := raw.slice(8, HEADER_BYTES)
	var payload := raw.slice(HEADER_BYTES)
	if digest != _digest(payload):
		return _failure("SAVE CHECKSUM MISMATCH")
	# The object-enabled decoder must never be used for external save files.
	var data: Variant = bytes_to_var(payload)
	var problem := _validate(data)
	if not problem.is_empty():
		return _failure(problem)
	return {"ok": true, "data": data, "fingerprint": digest.hex_encode()}
