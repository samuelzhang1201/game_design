extends GutTest
## The data folders: data/tables.csv
## and the disk agree, a balance key lives in one file, and the kernel reads no
## screen's key. The paths that code, comments and documents name are checked by
## tools/check_doc_links.py.

const SourceCode := preload("res://tests/source_code.gd")

const DATA := "res://data"
## Keys under screens/ that the kernel's own look helpers (map and manor
## palettes, the economy view's relief and light, the province card) read.
const ENGINE_LOOK_KEYS := [
	"map_altitude_gain", "map_light_x", "map_light_y", "map_lod_town_pop",
	"map_lod_town_scale", "map_lod_village_scale", "map_manor_alpha",
	"map_manor_crown_deep", "map_manor_foreign_pale", "map_manor_house_sat",
	"map_manor_house_val", "map_manor_saturation", "map_manor_shade_levels",
	"map_manor_shade_step", "map_manor_value", "map_relief_max", "map_relief_min",
	"map_relief_strength", "map_terrain_blend", "province_card_max_towns",
	"ui_war_table",
]

func _index() -> Dictionary:
	var out := {}
	for r in DataCsv.parse_csv(DATA + "/tables.csv", ["folder", "table"]):
		out[String(r["table"])] = String(r["folder"])
	return out

## Every file under `dir` (relative to it) whose extension is in `exts`.
func _walk(dir: String, exts: Array, rel := "") -> Array[String]:
	var out: Array[String] = []
	var here := dir if rel == "" else dir + "/" + rel
	for sub in DirAccess.get_directories_at(here):
		if sub.begins_with("."):
			continue
		out.append_array(_walk(dir, exts, sub if rel == "" else rel + "/" + sub))
	for f in DirAccess.get_files_at(here):
		if exts.has(f.get_extension()):
			out.append(f if rel == "" else rel + "/" + f)
	return out

func _data_csvs() -> Array[String]:
	return _walk(DATA, ["csv"]).filter(func(p: String) -> bool: return not p.begins_with("maps/"))

func test_every_csv_on_disk_is_indexed() -> void:
	var index := _index()
	assert_gt(index.size(), 0, "data/tables.csv has rows")
	var problems: Array[String] = []
	for p in _data_csvs():
		if p == "tables.csv" or p.get_file() == "balance.csv":
			continue
		var table := p.get_file().get_basename()
		if not index.has(table):
			problems.append("%s is on disk but not in tables.csv" % p)
		elif index[table] + "/" + table + ".csv" != p:
			problems.append("%s sits outside its indexed folder %s" % [p, index[table]])
	for table: String in index:
		if not FileAccess.file_exists(DataCsv.table_path(DATA, table)):
			problems.append("tables.csv lists %s but %s is missing" % [table, DataCsv.table_path(DATA, table)])
	var rows := DataCsv.parse_csv(DATA + "/tables.csv", ["folder", "table"])
	assert_eq(rows.size(), index.size(), "no table is listed twice in tables.csv")
	assert_true(problems.is_empty(), "\n".join(problems))

func test_balance_files_sit_in_indexed_folders() -> void:
	var folders := DataCsv.table_folders(DATA)
	var stray: Array[String] = []
	for p in _data_csvs():
		if p.get_file() == "balance.csv" and not folders.has(p.get_base_dir()):
			stray.append(p)
	assert_true(stray.is_empty(), "balance.csv outside an indexed folder: %s" % [stray])

func test_no_balance_key_repeats() -> void:
	var merged := DataCsv.load_balance(DATA)
	assert_eq(DataRepository.last_error, "")
	assert_gt(merged.size(), 0)

func _engine_source() -> String:
	var parts: PackedStringArray = []
	for p in _walk("res://scripts/kernel", ["gd"]):
		parts.append(SourceCode.of("res://scripts/kernel/" + p))
	return "\n".join(parts)

func test_engine_reads_no_screen_key() -> void:
	var src := _engine_source()
	var leaks: Array[String] = []
	for folder in DataCsv.table_folders(DATA):
		if not folder.begins_with("screens/"):
			continue
		var path := "%s/%s/balance.csv" % [DATA, folder]
		if not FileAccess.file_exists(path):
			continue
		for r in DataCsv.parse_csv(path, ["key", "value"]):
			var key := String(r["key"])
			if ENGINE_LOOK_KEYS.has(key):
				continue
			var read := src.contains("\"%s\"" % key)
			if key.ends_with("_table"):  # MapPalette.table_key swaps it in for its base key
				read = read or src.contains("\"%s\"" % key.trim_suffix("_table"))
			if read:
				leaks.append("%s (%s/balance.csv)" % [key, folder])
	assert_true(leaks.is_empty(),
		"the engine reads screen keys; move each to its gameplay folder or list it in ENGINE_LOOK_KEYS:\n" + "\n".join(leaks))
