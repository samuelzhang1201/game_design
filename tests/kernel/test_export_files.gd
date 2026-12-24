extends GutTest
## What a build carries: every file the game reads by its path (addons/bkw_export), the texts, and
## no secret. Whether a finished build runs is tools/export_check.gd's to say.

const ExportFiles := preload("res://addons/bkw_export/export_files.gd")
## Lies beside the game's files and is never read by it.
const NOT_READ := ["gdignore", "import"]


func test_the_tables_are_carried() -> void:
	var carried := ExportFiles.all()
	assert_has(carried, "res://data/tables.csv")
	for row in DataCsv.parse_csv("res://data/tables.csv", ["folder", "table"]):
		assert_has(carried, DataCsv.table_path("res://data", String(row["table"])))


func test_the_story_is_carried_in_every_language() -> void:
	var carried := ExportFiles.all()
	for doc: Dictionary in StorySource.DOCUMENTS:
		assert_has(carried, String(doc["path"]))
		for lang in DirAccess.get_directories_at("res://game_story"):
			var told := StorySource.in_root(String(doc["path"]), "res://game_story/%s/" % lang)
			if FileAccess.file_exists(told):
				assert_has(carried, told)


## A new kind of file in a folder Godot leaves out needs its ending in export_files.gd.
func test_nothing_in_an_ignored_folder_is_left_behind() -> void:
	var carried := ExportFiles.all()
	var left: Array[String] = []
	for folder: String in ExportFiles.FOLDERS:
		__left_behind(folder, false, carried, left)
	assert_eq(left, [] as Array[String])


func __left_behind(folder: String, ignored: bool, carried: PackedStringArray, left: Array[String]) -> void:
	ignored = ignored or FileAccess.file_exists(folder.path_join(".gdignore"))
	if ignored:
		for file in DirAccess.get_files_at(folder):
			if not file.get_extension() in NOT_READ and not carried.has(folder.path_join(file)):
				left.append(folder.path_join(file))
	for sub in DirAccess.get_directories_at(folder):
		__left_behind(folder.path_join(sub), ignored, carried, left)


func test_every_preset_carries_the_texts_and_no_secret() -> void:
	var presets := ConfigFile.new()
	assert_eq(presets.load("res://export_presets.cfg"), OK)
	var names: Array[String] = []
	for section in presets.get_sections():
		if section.ends_with(".options"):
			continue
		var preset := String(presets.get_value(section, "name"))
		names.append(preset)
		assert_eq(presets.get_value(section, "export_filter"), "all_resources", preset)
		assert_true(__leaves_out(presets, section, ".env"), preset + " leaves .env out")
		for file in DirAccess.get_files_at("res://locale"):
			assert_false(__leaves_out(presets, section, "locale/" + file), "%s carries locale/%s" % [preset, file])
	assert_eq(names, ["macOS", "Windows", "Linux"] as Array[String])


func __leaves_out(presets: ConfigFile, section: String, path: String) -> bool:
	for pattern in String(presets.get_value(section, "exclude_filter")).split(","):
		if path.matchn(pattern.strip_edges()):
			return true
	return false
