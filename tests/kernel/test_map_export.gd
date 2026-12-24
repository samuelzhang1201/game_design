extends GutTest
## The default pack's generated files are what tools/map_import/import_azgaar.gd and tools/bake_manors.gd
## make of its export: a table changed by hand, and not in the export, fails here instead of
## being lost at the next import.

const OUT := "user://test_map_export"


func after_each() -> void:
	_delete(OUT)


func test_the_export_makes_the_committed_pack() -> void:
	var map := DataRepository.default_pack_id()
	_delete(OUT)
	_run_tool("res://tools/map_import/import_azgaar.gd", ["--map-id", map, "--json", _export_of(map)])
	_run_tool("res://tools/bake_manors.gd", ["--map", map])
	var made := _files(OUT + "/data")
	assert_has(made, "military/regiments.csv", "the import ran")
	assert_has(made, "political/manors.csv", "the manor bake ran")
	for file in made:
		if file.ends_with(".csv"):
			_same_lines(OUT + "/data/" + file, "res://data/maps/%s/%s" % [map, file])
	var art := _files(OUT + "/art")
	assert_has(art, "world_province_index.png")
	assert_has(art, "world_cell_index.png")
	for file in art:
		var committed := "res://assets/maps/%s/%s" % [map, file]
		assert_true(_pixels(OUT + "/art/" + file) == _pixels(committed), "%s is not what the export makes" % committed)


func _run_tool(script: String, args: Array) -> void:
	var line := ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", script, "--"]
	line.append_array(args + ["--out", ProjectSettings.globalize_path(OUT)])
	var said: Array = []
	var code := OS.execute(OS.get_executable_path(), line, said, true)
	assert_eq(code, 0, "%s failed:\n%s" % [script, "\n".join(said)])


## Names the first line that differs, not the two whole tables.
func _same_lines(made: String, committed: String) -> void:
	var a := FileAccess.get_file_as_string(made).split("\n")
	var b := FileAccess.get_file_as_string(committed).split("\n")
	for i in mini(a.size(), b.size()):
		if a[i] != b[i]:
			fail_test("%s line %d: the export makes\n%s\nthe pack has\n%s\nChange the export and import it (tools/map_import/NEW_MAP.md)."
				% [committed, i + 1, a[i], b[i]])
			return
	assert_eq(b.size(), a.size(), "%s: number of lines" % committed)


func _export_of(map: String) -> String:
	var dir := "res://assets/maps/model_wip/" + map
	for file in DirAccess.get_files_at(dir):
		if file.contains("Full") and file.ends_with(".json"):
			return dir + "/" + file
	return ""


func _pixels(path: String) -> PackedByteArray:
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	return img.get_data() if img != null else PackedByteArray()


## Every file under `dir`, as paths from it.
func _files(dir: String, under := "") -> Array[String]:
	var out: Array[String] = []
	for file in DirAccess.get_files_at(dir.path_join(under)):
		out.append(under.path_join(file))
	for sub in DirAccess.get_directories_at(dir.path_join(under)):
		out.append_array(_files(dir, under.path_join(sub)))
	return out


func _delete(dir: String) -> void:
	for file in _files(dir):
		DirAccess.remove_absolute(dir.path_join(file))
	for sub in DirAccess.get_directories_at(dir):
		_delete(dir.path_join(sub))
	DirAccess.remove_absolute(dir)
