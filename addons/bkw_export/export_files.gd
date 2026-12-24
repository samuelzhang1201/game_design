@tool
extends RefCounted
## The files the game reads by their path and not as a resource. They lie in folders with a
## .gdignore (Godot must not import them), and such a folder stays out of an export whole,
## whatever a preset's filter says. Folders and kinds, not single files: a new table or a new
## map needs no line here; a new kind of file does.

## Folder -> the kinds of file the game reads in its folders with a .gdignore.
const FOLDERS := {
	"res://data": ["csv", "png"],
	"res://game_story": ["md"],
	"res://assets/3D/terrain": ["csv", "json", "bin", "r16", "png"],
}


## Every such file, sorted.
static func all() -> PackedStringArray:
	var out := PackedStringArray()
	for folder: String in FOLDERS:
		__walk(folder, FOLDERS[folder], false, out)
	out.sort()
	return out


static func __walk(folder: String, kinds: Array, ignored: bool, out: PackedStringArray) -> void:
	ignored = ignored or FileAccess.file_exists(folder.path_join(".gdignore"))
	for file: String in DirAccess.get_files_at(folder):
		if ignored and file.get_extension().to_lower() in kinds:
			out.append(folder.path_join(file))
	for sub: String in DirAccess.get_directories_at(folder):
		__walk(folder.path_join(sub), kinds, ignored, out)
