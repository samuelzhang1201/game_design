extends SceneTree
## Bake a pack's manor table and cell index, after tools/map_import/import_azgaar.gd has
## written the pack's other tables from the same export:
##   data/maps/<id>/political/manors.csv   one named manor per land cell
##   assets/maps/<id>/world_cell_index.png  R | G<<8 = cell id, white = water
## Needs the export JSON in assets/maps/<id>/ for the name banks and the
## cell cultures; everything else comes from the pack.
##   /Applications/Godot.app/Contents/MacOS/Godot --headless --path . \
##     -s tools/bake_manors.gd -- [--map ID] [--out DIR]
## ID defaults to data/world/maps.csv's is_default; --out writes to DIR/data and
## DIR/art instead of the pack.
## A tool, not simulation: it reads the clock to report its run time.

func _init() -> void:
	var map := DataRepository.default_pack_id()
	var out_dir := ""
	var args := OS.get_cmdline_user_args()
	for i in range(args.size() - 1):
		if args[i] == "--map":
			map = args[i + 1]
		elif args[i] == "--out":
			out_dir = args[i + 1]
	var t0 := Time.get_ticks_msec()
	var repo := DataRepository.load_all("res://data")
	if repo == null or repo.map_id != map:
		if repo == null or not MapPackLoader.load_map(repo, map):
			push_error("bake_manors: cannot load pack %s: %s" % [map, DataRepository.last_error])
			quit(1)
			return
	var art_dir := "res://assets/maps/%s" % map
	# The Azgaar export is a source: it sits in the maps work folder, assets/maps/model_wip/<id>/.
	var json_path := _export_json("res://assets/maps/model_wip/%s" % map)
	if json_path == "":
		json_path = _export_json(art_dir)
	if json_path == "":
		push_error("bake_manors: no *Full*.json in assets/maps/model_wip/%s or %s" % [map, art_dir])
		quit(1)
		return
	var world := AzgaarJson.load_export(json_path)
	if world.is_empty():
		quit(1)
		return
	var pack: Dictionary = world["pack"]
	var info: Dictionary = world.get("info", {})
	var map_seed := int(String(info.get("seed", "0")))
	# Name banks and each culture's bank, from the export.
	var banks: Dictionary = {}
	for nb in (world.get("nameBases", []) as Array):
		if nb is Dictionary:
			banks[int((nb as Dictionary).get("i", 0))] = {
				"names": String((nb as Dictionary).get("b", "")).split(",", false),
				"min": int((nb as Dictionary).get("min", 5)), "max": int((nb as Dictionary).get("max", 12))}
	var culture_bank: Dictionary = {}
	for cu in (pack.get("cultures", []) as Array):
		if cu is Dictionary:
			culture_bank[int((cu as Dictionary).get("i", 0))] = int((cu as Dictionary).get("base", 0))
	var culture_code: Dictionary = {}
	for code: String in repo.world_table("society", "cultures"):
		var row: Dictionary = repo.world_table("society", "cultures")[code]
		culture_code[int(row.get("culture_id", -1))] = code
	var json_cells: Array = pack["cells"]
	# Burg in each cell, and the province under each cell's centre.
	var burg_in: Dictionary = {}
	for burg_code: String in MapEconomy.burg_cells(repo):
		burg_in[int(MapEconomy.burg_cells(repo)[burg_code])] = burg_code
	# The file itself, not its imported copy: the import has just rewritten it.
	var province_img := Image.load_from_file(ProjectSettings.globalize_path(repo.province_texture_path))
	if province_img == null or province_img.is_empty():
		push_error("bake_manors: cannot read " + repo.province_texture_path)
		quit(1)
		return
	var specs: Array = []
	var polys: Array = []
	var ids := PackedInt32Array()
	for id: int in repo.cells:
		var cell: Dictionary = repo.cells[id]
		if MapTerrain.is_water(cell):
			continue
		var jc: Dictionary = json_cells[id] if id < json_cells.size() and json_cells[id] is Dictionary else {}
		var culture := int(jc.get("culture", 0))
		var centre := MapTerrain.cell_center(repo, cell)
		var prov := repo.province_by_id(MapIndex.id_at(province_img, Vector2i(centre.floor())))
		var burg := String(burg_in.get(id, ""))
		specs.append({"cell_id": id, "bank": int(culture_bank.get(culture, 0)),
			"burg_label": String(repo.burgs.get(burg, {}).get("label", "")) if burg != "" else "",
			"province_code": String(prov.get("province_code", "")), "burg_code": burg,
			"culture_code": String(culture_code.get(culture, ""))})
		polys.append(MapEconomy.cell_polygon(repo, cell))
		ids.append(id)
	var rows := ManorNames.forge_table(map_seed, specs, banks)
	var out := "cell_id,manor_code,label,province_code,burg_code,culture_code\n"
	for row: Dictionary in rows:
		out += "%d,%s,%s,%s,%s,%s\n" % [int(row["cell_id"]), row["manor_code"], _csv(String(row["label"])),
			row["province_code"], row["burg_code"], row["culture_code"]]
	var csv_path := ProjectSettings.globalize_path(
		("res://data/maps/%s" % map if out_dir == "" else out_dir + "/data") + "/political/manors.csv")
	var png := ProjectSettings.globalize_path(
		(art_dir if out_dir == "" else out_dir + "/art") + "/world_cell_index.png")
	DirAccess.make_dir_recursive_absolute(csv_path.get_base_dir())
	DirAccess.make_dir_recursive_absolute(png.get_base_dir())
	var f := FileAccess.open(csv_path, FileAccess.WRITE)
	if f == null:
		push_error("bake_manors: cannot write " + csv_path)
		quit(1)
		return
	f.store_string(out)
	f.close()
	var w := int(repo.map_info.get("width", "0"))
	var h := int(repo.map_info.get("height", "0"))
	var img := MapIndex.rasterize(polys, ids, w, h)
	var err := img.save_png(png)
	print("bake_manors: %s — %d manors named (%d after burgs), cell index %dx%d in %d ms (%s)" % [
		map, rows.size(), burg_in.size(), w, h, Time.get_ticks_msec() - t0,
		"ok" if err == OK else "png FAILED %d" % err])
	quit(0 if err == OK else 1)

static func _csv(s: String) -> String:
	if s.contains(",") or s.contains("\""):
		return "\"%s\"" % s.replace("\"", "\"\"")
	return s

static func _export_json(dir: String) -> String:
	var d := DirAccess.open(dir)
	if d == null:
		return ""
	for name in d.get_files():
		if name.ends_with(".json") and name.contains("Full"):
			return dir + "/" + name
	return ""
