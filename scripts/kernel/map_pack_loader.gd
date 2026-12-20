class_name MapPackLoader
extends RefCounted
## A map pack's tables loaded into a DataRepository (data/maps/<id>/): its
## realms, provinces, towns, borders, roads, rivers, cells, the domain tables of
## WORLD_TABLE_SPECS, the bindings and the manors. `load_map` clears what the last
## pack left, reads the new one and keys its words; the repository holds the
## fields and the lookups.


## Swaps in a map pack: its world tables and its realm bindings. Safe to
## call again to change maps — slot resolution reads the pristine authored
## slot each time, never a code a previous map already resolved.
static func load_map(repo: DataRepository, id: String) -> bool:
	if not repo.maps.has(id):
		DataRepository.last_error = "unknown map_id: " + id
		return false
	var m: Dictionary = repo.maps[id]
	var dir := String(m["data_dir"])
	repo.kingdoms.clear()
	repo.provinces.clear()
	repo.burgs.clear()
	repo.borders.clear()
	repo.province_borders.clear()
	repo.provinces_by_id.clear()
	DataRepository.forget_derived()
	repo.routes.clear()
	repo.rivers.clear()
	repo.markers.clear()
	repo.biomes.clear()
	repo.map_info.clear()
	repo.vertices.clear()
	repo.cells.clear()
	repo.coasts.clear()
	repo.realm_bindings.clear()
	repo.house_bindings.clear()
	repo.arms_bindings.clear()
	repo.manors.clear()
	repo.manor_by_code.clear()
	repo.manor_by_label.clear()
	repo.landmark_name_overrides.clear()
	repo.world_tables.clear()
	repo.deals.clear()
	repo.raid_hosts.clear()
	MarketSystem.forget()
	if not repo.load_if_present(dir + "/political/kingdoms.csv",
			["kingdom_code", "state_id", "label", "capital_burg"],
			func(r): repo.kingdoms[r["kingdom_code"]] = r):
		return false
	if not repo.load_if_present(dir + "/political/provinces.csv",
			["province_code", "label", "kingdom_code"],
			func(r): __add_province(repo, r)):
		return false
	if not repo.load_if_present(dir + "/political/burgs.csv",
			["burg_code", "label", "province_code", "kingdom_code"],
			func(r): repo.burgs[r["burg_code"]] = r):
		return false
	if not repo.load_if_present(dir + "/political/borders.csv", ["kingdom_code", "loop", "points"],
			func(r): __add_border_loop(repo, r)):
		return false
	if not repo.load_if_present(dir + "/political/province_borders.csv",
			["province_code", "loop", "points"],
			func(r): __add_province_border_loop(repo, r)):
		return false
	if not repo.load_if_present(dir + "/geography/routes.csv",
			["route_code", "label", "group", "from_burg", "to_burg", "length", "points"],
			func(r): repo.routes[r["route_code"]] = __with_polyline(r)):
		return false
	if not repo.load_if_present(dir + "/geography/rivers.csv",
			["river_code", "label", "type", "length", "discharge", "kingdom_codes", "points"],
			func(r): repo.rivers[r["river_code"]] = __with_polyline(r)):
		return false
	if not repo.load_if_present(dir + "/geography/markers.csv",
			["marker_code", "label", "type", "x", "y", "legend"],
			func(r): repo.markers[r["marker_code"]] = r):
		return false
	if not repo.load_if_present(dir + "/geography/biomes.csv", ["biome_id", "label"],
			func(r): repo.biomes[int(r["biome_id"])] = r):
		return false
	if not repo.load_if_present(dir + "/geography/vertices.csv", ["vertex_id", "x", "y"],
			func(r): repo.vertices[int(r["vertex_id"])] = Vector2(float(r["x"]), float(r["y"]))):
		return false
	if not repo.load_if_present(dir + "/geography/cells.csv",
			["cell_id", "vertex_ids", "height", "biome_id", "water", "neighbor_ids"],
			func(r): repo.cells[int(r["cell_id"])] = __typed_cell(r)):
		return false
	if not repo.load_if_present(dir + "/geography/coasts.csv",
			["kind", "feature_id", "loop", "points"],
			func(r): repo.coasts.append(__with_polyline(r))):
		return false
	if not repo.load_if_present(dir + "/map_info.csv", ["key", "value"],
			func(r): repo.map_info[r["key"]] = r["value"]):
		return false
	# The named tables above and the domain store are one set of rows.
	repo.register_table("political", "kingdoms", repo.kingdoms)
	repo.register_table("political", "provinces", repo.provinces)
	repo.register_table("political", "burgs", repo.burgs)
	repo.register_table("geography", "routes", repo.routes)
	repo.register_table("geography", "rivers", repo.rivers)
	repo.register_table("geography", "markers", repo.markers)
	repo.register_table("geography", "biomes", repo.biomes)
	for spec in DataRepository.WORLD_TABLE_SPECS:
		var table: Dictionary = {}
		var key_cols: Array = spec[3]
		var sep := String(spec[4])
		if not repo.load_if_present("%s/%s/%s.csv" % [dir, spec[0], spec[1]], spec[2],
				func(r: Dictionary) -> void:
					var parts: Array[String] = []
					for k in key_cols:
						parts.append(String(r[k]))
					table[sep.join(parts)] = r):
			return false
		repo.register_table(String(spec[0]), String(spec[1]), table)
	if not repo.load_if_present(dir + "/economy/deals.csv",
			["seller_type", "seller", "buyer_type", "buyer", "good_code", "units", "price"],
			func(r: Dictionary) -> void:
				repo.deals.append({"seller_type": String(r["seller_type"]), "seller": String(r["seller"]),
					"buyer_type": String(r["buyer_type"]), "buyer": String(r["buyer"]),
					"good": String(r["good_code"]), "units": float(r["units"]), "price": float(r["price"])})):
		return false
	if not repo.load_if_present(dir + "/military/raid_hosts.csv",
			["host_code", "regiments", "appear_day", "role", "start_x", "start_y"],
			func(r: Dictionary) -> void:
				repo.raid_hosts.append({"host_code": String(r["host_code"]),
					"regiments": Array(String(r["regiments"]).split("|", false)),
					"appear_day": int(r["appear_day"]), "role": String(r["role"]),
					"start_x": int(float(r["start_x"])), "start_y": int(float(r["start_y"])),
					"stays_if_flag": String(r.get("stays_if_flag", ""))})):
		return false
	if not repo.load_if_present(dir + "/realm_bindings.csv", ["slot", "kingdom_code"],
			func(r): repo.realm_bindings[r["slot"]] = r["kingdom_code"]):
		return false
	if not repo.load_if_present(dir + "/house_bindings.csv", ["family_name", "province_codes"],
			func(r: Dictionary) -> void:
				for pc in String(r["province_codes"]).split("|", false):
					repo.house_bindings[pc] = String(r["family_name"])):
		return false
	if not repo.load_if_present(dir + "/arms_bindings.csv", ["key", "arms"],
			func(r: Dictionary) -> void:
				repo.arms_bindings[String(r["key"])] = String(r["arms"])):
		return false
	if not repo.load_if_present(dir + "/political/manors.csv",
			["cell_id", "manor_code", "label", "province_code", "burg_code", "culture_code"],
			func(r: Dictionary) -> void:
				r["cell_id"] = int(r["cell_id"])
				repo.manors[int(r["cell_id"])] = r):
		return false
	if not repo.load_if_present(dir + "/manor_name_overrides.csv", ["cell_id", "label"],
			func(r: Dictionary) -> void:
				var cell := int(r["cell_id"])
				if repo.manors.has(cell):
					repo.manors[cell]["label"] = String(r["label"])):
		return false
	if not repo.load_if_present(dir + "/landmark_name_overrides.csv", ["cell_id", "name"],
			func(r): repo.landmark_name_overrides[int(r["cell_id"])] = String(r["name"])):
		return false
	for cell: int in repo.manors:
		var row: Dictionary = repo.manors[cell]
		repo.manor_by_code[String(row["manor_code"])] = cell
		repo.manor_by_label[String(row["label"]).to_lower()] = cell
	repo.map_id = id
	repo.index_texture_path = String(m["index_texture"])
	repo.province_texture_path = String(m.get("province_texture", ""))
	repo.biome_texture_path = String(m.get("biome_texture", ""))
	repo.sea_texture_path = String(m.get("sea_texture", ""))
	repo.biome_weights_path = String(m.get("biome_weights", ""))  # BIOMES LAYER (experiment 2026-09-14)
	repo.relief_path = String(m.get("relief_texture", ""))  # BIOMES LAYER
	repo.settlement_path = String(m.get("settlement_texture", ""))  # SETTLEMENT EARTH HALO
	repo.cell_texture_path = String(m.get("cell_texture", ""))
	if not repo.key_words(true):
		return false
	repo.resolve_realm_slots()
	return true


static func __add_province(repo: DataRepository, r: Dictionary) -> void:
	repo.provinces[r["province_code"]] = r
	repo.provinces_by_id[int(r.get("province_id", -1))] = r


static func __add_province_border_loop(repo: DataRepository, r: Dictionary) -> void:
	var code := String(r["province_code"])
	if not repo.province_borders.has(code):
		repo.province_borders[code] = []
	(repo.province_borders[code] as Array).append(MapGeometry.parse_points(String(r["points"])))


static func __add_border_loop(repo: DataRepository, r: Dictionary) -> void:
	var code := String(r["kingdom_code"])
	if not repo.borders.has(code):
		repo.borders[code] = []
	(repo.borders[code] as Array).append(MapGeometry.parse_points(String(r["points"])))


static func __with_polyline(r: Dictionary) -> Dictionary:
	var pts := MapGeometry.parse_points(String(r["points"]))
	r["polyline"] = pts
	r["bbox"] = MapGeometry.bounds(pts)
	return r


## A cells.csv row with its id lists and numbers parsed once, so the mesh
## builder never re-splits text.
static func __typed_cell(r: Dictionary) -> Dictionary:
	r["vertex_ids"] = __id_list(String(r["vertex_ids"]))
	r["neighbor_ids"] = __id_list(String(r["neighbor_ids"]))
	r["height"] = float(r["height"])
	r["biome_id"] = int(r["biome_id"])
	return r


static func __id_list(text: String) -> PackedInt32Array:
	var out := PackedInt32Array()
	for part in text.split("|", false):
		out.append(int(part))
	return out
