@tool
extends EditorExportPlugin
## Export-time only: do not copy source code or trust descriptor hashes.
const Identity = preload("res://ui/instrumentation/data_bake_identity.gd")
const Cartridge = preload("res://ui/instrumentation/data_baked_profile.gd")
const Compact = preload("res://ui/instrumentation/data_compact_profile.gd")

func _get_name() -> String:
	return "MeridianDataBakeIdentity"

func _export_begin(_features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	var cartridges := Identity.disk_hashes(Cartridge.SOURCES)
	var compact := Identity.disk_hashes(Compact.SOURCES)
	if cartridges.is_empty() or compact.is_empty():
		push_warning("DATA export source identity incomplete; affected profiles will fall back to procedural.")
	var manifest := {"schema":Identity.SCHEMA, "cartridges":cartridges, "compact":compact}
	add_file(Identity.PACKED_PATH, JSON.stringify(manifest).to_utf8_buffer(), false)
