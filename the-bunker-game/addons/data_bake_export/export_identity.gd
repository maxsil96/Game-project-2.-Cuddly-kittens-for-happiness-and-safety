@tool
extends EditorExportPlugin
## Export-time only: do not copy source code or trust descriptor hashes.
const Identity = preload("res://ui/instrumentation/data_bake_identity.gd")
const Cartridge = preload("res://ui/instrumentation/data_baked_profile.gd")
const Compact = preload("res://ui/instrumentation/data_compact_profile.gd")
const SatCompact = preload("res://ui/instrumentation/sat_compact_profile.gd")
const SatStatic = preload("res://ui/instrumentation/sat_static_profile.gd")
const SatDetail = preload("res://ui/instrumentation/sat_detail_profile.gd")
const CommsStatic = preload("res://ui/instrumentation/comms_static_profile.gd")
const CommsMatrix = preload("res://ui/instrumentation/comms_annunciator_profile.gd")

func _get_name() -> String:
	return "MeridianDataBakeIdentity"

func _export_begin(_features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	var cartridges := Identity.disk_hashes(Cartridge.SOURCES)
	var compact := Identity.disk_hashes(Compact.SOURCES)
	if cartridges.is_empty() or compact.is_empty():
		push_warning("DATA export source identity incomplete; affected profiles will fall back to procedural.")
	var manifest := {"schema":Identity.SCHEMA, "cartridges":cartridges, "compact":compact,
		"sat_compact":Identity.disk_hashes(SatCompact.source_paths()),
		"sat_static":Identity.disk_hashes(SatStatic.source_paths()),
		"sat_detail":Identity.disk_hashes(SatDetail.source_paths()),
		"comms_static":Identity.disk_hashes(CommsStatic.SOURCES),
		"comms_annunciator":Identity.disk_hashes(CommsMatrix.source_paths())}
	for bank in ["sat_compact","sat_static","sat_detail","comms_static","comms_annunciator"]:
		if manifest[bank].is_empty():
			push_warning("Instrument export source identity incomplete: "+bank)
	add_file(Identity.PACKED_PATH, JSON.stringify(manifest).to_utf8_buffer(), false)
