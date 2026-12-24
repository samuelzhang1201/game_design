@tool
extends EditorPlugin
## Gives every export of the project the files Godot leaves out (export_files.gd).


class RawFiles:
	extends EditorExportPlugin

	const ExportFiles := preload("res://addons/bkw_export/export_files.gd")

	func _get_name() -> String:
		return "BkwRawFiles"

	func _export_begin(_features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
		for path in ExportFiles.all():
			add_file(path, FileAccess.get_file_as_bytes(path), false)


var __raw_files := RawFiles.new()


func _enter_tree() -> void:
	add_export_plugin(__raw_files)


func _exit_tree() -> void:
	remove_export_plugin(__raw_files)
