@tool
extends EditorPlugin

const IdentityExporter = preload("res://addons/data_bake_export/export_identity.gd")
var _exporter: EditorExportPlugin

func _enter_tree() -> void:
	_exporter = IdentityExporter.new()
	add_export_plugin(_exporter)

func _exit_tree() -> void:
	if _exporter != null:
		remove_export_plugin(_exporter)
		_exporter = null
