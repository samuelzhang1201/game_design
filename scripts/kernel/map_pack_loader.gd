class_name MapPackLoader
extends RefCounted
## A map pack's tables loaded into a DataRepository (data/maps/<id>/): its
## realms, provinces, towns, borders, roads, rivers, cells, goods, faiths, the
## bindings and the manors. `load_map` clears what the last pack left, reads the
## new one and keys its words; the repository holds the fields and the lookups.


## Swaps in a map pack: its world tables and its realm bindings. Safe to
## call again to change maps — slot resolution reads the pristine authored
## slot each time, never a code a previous map already resolved.
static func load_map(repo: DataRepository, id: String) -> bool:
	if not repo.maps.has(id):
		DataRepository.last_error = "unknown map_id: " + id
		return false
	var pack := repo.maps[id]
	var dir := pack.data_dir
	repo.kingdoms.clear()
	repo.landless.clear()
	repo.provinces.clear()
	repo.burgs.clear()
	repo.arms.clear()
	repo.borders.clear()
	repo.province_borders.clear()
	repo.provinces_by_id.clear()
	repo.forget_derived()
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
	repo.commands.clear()
	repo.arms_bindings.clear()
	repo.manors.clear()
	repo.manor_by_code.clear()
	repo.manor_by_label.clear()
	repo.landmark_name_overrides.clear()
	repo.opening_regiments.clear()
	repo.zones.clear()
	repo.cultures.clear()
	repo.religions.clear()
	repo.pack_stances.clear()
	repo.goods.clear()
	repo.market_towns.clear()
	repo.market_goods.clear()
	repo.production.clear()
	repo.deals.clear()
	repo.raid_hosts.clear()
	if not __load_places(repo, dir):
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
	if not __load_ground(repo, dir) or not __load_peoples(repo, dir) or not __load_trade(repo, dir):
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
	if not __muster(repo, dir):
		return false
	if not DataCsv.read_lines(dir + "/military/raid_hosts.csv", func(line: CsvLine) -> void:
			repo.raid_hosts.append(RaidHost.of(line))):
		return false
	if not repo.load_if_present(dir + "/realm_bindings.csv", ["slot", "kingdom_code"],
			func(r): repo.realm_bindings[r["slot"]] = r["kingdom_code"]):
		return false
	if not DataCsv.read_lines(dir + "/political/landless_realms.csv", func(line: CsvLine) -> void:
			__add_landless(repo, line)):
		return false
	if not repo.load_if_present(dir + "/house_bindings.csv", ["family_name", "province_codes"],
			func(r: Dictionary) -> void:
				for pc in String(r["province_codes"]).split("|", false):
					repo.house_bindings[pc] = String(r["family_name"])):
		return false
	if not DataCsv.read_lines(dir + "/command_bindings.csv", func(line: CsvLine) -> void:
			repo.commands[line.text("command")] = line.parts("province_codes")):
		return false
	if not repo.load_if_present(dir + "/arms_bindings.csv", ["key", "arms"],
			func(r: Dictionary) -> void:
				repo.arms_bindings[String(r["key"])] = String(r["arms"])):
		return false
	if not DataCsv.read_lines(dir + "/political/manors.csv", func(line: CsvLine) -> void:
			var manor := ManorPlace.of(line)
			repo.manors[manor.cell_id] = manor):
		return false
	for cell: int in repo.manors:
		repo.manor_by_code[repo.manors[cell].manor_code] = cell
	for names: String in ["/place_names.csv", "/place_name_overrides.csv"]:
		if not DataCsv.read_lines(dir + names, func(line: CsvLine) -> void: __rename(repo, line)):
			return false
	if not repo.load_if_present(dir + "/landmark_name_overrides.csv", ["cell_id", "name"],
			func(r): repo.landmark_name_overrides[int(r["cell_id"])] = String(r["name"])):
		return false
	for cell: int in repo.manors:
		repo.manor_by_label[repo.manors[cell].label.to_lower()] = cell
	repo.map_id = id
	repo.index_texture_path = pack.index_texture
	repo.province_texture_path = pack.province_texture
	repo.biome_texture_path = pack.biome_texture
	repo.sea_texture_path = pack.sea_texture
	repo.relief_path = pack.relief_texture  # BIOMES LAYER
	repo.cell_texture_path = pack.cell_texture
	if not repo.key_words(true):
		return false
	repo.resolve_realm_slots()
	return true


## A row of the pack's place_names.csv (tools/map_import/name_places.py) or, after it, of its
## place_name_overrides.csv, written by hand: our own name over the import's. An empty label leaves
## the one there is; `full_name` is a kingdom's alone, and only the second table has it.
static func __rename(repo: DataRepository, line: CsvLine) -> void:
	var code := line.text("code")
	var label := line.text("label")
	var kind := line.text("kind")
	if not __is_in_pack(repo, kind, code):
		line.wrong("code", "the pack has no %s \"%s\"" % [kind, code])
		return
	if kind == "kingdom" and line.has("full_name") and line.text("full_name") != "":
		repo.kingdoms[code].full_name = line.text("full_name")
	if label == "":
		return
	match kind:
		"kingdom": repo.kingdoms[code].label = label
		"province": repo.provinces[code].label = label
		"burg": repo.burgs[code].label = label
		"manor": repo.manors[int(repo.manor_by_code[code])].label = label
		"river": repo.rivers[code]["label"] = label
		"regiment": repo.opening_regiments[code].label = label
		"marker": repo.markers[code].label = label
		"zone": repo.zones[code].label = label


static func __is_in_pack(repo: DataRepository, kind: String, code: String) -> bool:
	match kind:
		"kingdom": return repo.kingdoms.has(code)
		"province": return repo.provinces.has(code)
		"burg": return repo.burgs.has(code)
		"manor": return repo.manor_by_code.has(code)
		"river": return repo.rivers.has(code)
		"regiment": return repo.opening_regiments.has(code)
		"marker": return repo.markers.has(code)
		"zone": return repo.zones.has(code)
	return false


## What the land is, and what of note stands or is amiss on it.
static func __load_ground(repo: DataRepository, dir: String) -> bool:
	return DataCsv.read_lines(dir + "/geography/biomes.csv", func(line: CsvLine) -> void:
			var biome := Biome.of(line)
			repo.biomes[biome.biome_id] = biome) \
		and DataCsv.read_lines(dir + "/geography/markers.csv", func(line: CsvLine) -> void:
			var marker := MapMarker.of(line)
			repo.markers[marker.marker_code] = marker) \
		and DataCsv.read_lines(dir + "/society/zones.csv", func(line: CsvLine) -> void:
			var zone := HazardZone.of(line)
			repo.zones[zone.zone_code] = zone)


static func __load_peoples(repo: DataRepository, dir: String) -> bool:
	return DataCsv.read_lines(dir + "/society/cultures.csv", func(line: CsvLine) -> void:
			var culture := Culture.of(line)
			repo.cultures[culture.culture_code] = culture) \
		and DataCsv.read_lines(dir + "/society/religions.csv", func(line: CsvLine) -> void:
			var religion := Religion.of(line)
			repo.religions[religion.religion_code] = religion) \
		and DataCsv.read_lines(dir + "/political/diplomacy.csv", func(line: CsvLine) -> void:
			repo.pack_stances["%s>%s" % [line.text("kingdom_code"), line.text("other_code")]] = line.text("stance"))


static func __load_trade(repo: DataRepository, dir: String) -> bool:
	return DataCsv.read_lines(dir + "/economy/goods.csv", func(line: CsvLine) -> void:
			var good := GoodKind.of(line)
			repo.goods[good.good_code] = good) \
		and DataCsv.read_lines(dir + "/economy/markets.csv", func(line: CsvLine) -> void:
			repo.market_towns[line.text("market_id")] = line.text("center_burg")) \
		and DataCsv.read_lines(dir + "/economy/market_goods.csv", func(line: CsvLine) -> void:
			repo.market_goods.append(MarketGood.of(line))) \
		and DataCsv.read_lines(dir + "/economy/production.csv", func(line: CsvLine) -> void:
			var made := TownOutput.of(line)
			repo.production[TownOutput.key_of(made.burg_code, made.good_code)] = made) \
		and DataCsv.read_lines(dir + "/economy/deals.csv", func(line: CsvLine) -> void:
			repo.deals.append(TradeDeal.of(line)))


## The kingdoms, the provinces and the towns: each an object of its political and its economy row.
static func __load_places(repo: DataRepository, dir: String) -> bool:
	if not DataCsv.read_lines(dir + "/political/kingdoms.csv", func(line: CsvLine) -> void:
			repo.kingdoms[line.text("kingdom_code")] = Kingdom.of(line)):
		return false
	# The export mixes in modern offices and titles of persons (Department, Margrave).
	var forms: Dictionary[String, String] = {}
	if not DataCsv.read_lines("res://data/world/province_forms.csv", func(line: CsvLine) -> void:
			forms[line.text("export_form")] = line.text("form")):
		return false
	if not DataCsv.read_lines(dir + "/political/provinces.csv", func(line: CsvLine) -> void:
			var province := Province.of(line)
			province.form = forms.get(province.form, province.form)
			repo.provinces[province.code] = province
			repo.provinces_by_id[province.id] = province):
		return false
	if not DataCsv.read_lines(dir + "/political/burgs.csv", func(line: CsvLine) -> void:
			repo.burgs[line.text("burg_code")] = Burg.of(line)):
		return false
	if not DataCsv.read_lines(dir + "/economy/kingdoms.csv", func(line: CsvLine) -> void:
			var kingdom: Kingdom = __named(repo.kingdoms, line, "kingdom_code")
			if kingdom != null:
				kingdom.read_economy(line)):
		return false
	if not DataCsv.read_lines(dir + "/economy/provinces.csv", func(line: CsvLine) -> void:
			var province: Province = __named(repo.provinces, line, "province_code")
			if province != null:
				province.read_economy(line)):
		return false
	return DataCsv.read_lines(dir + "/economy/burgs.csv", func(line: CsvLine) -> void:
			var burg: Burg = __named(repo.burgs, line, "burg_code")
			if burg != null:
				burg.read_economy(line))


## The pack's arms, and what each kingdom musters of them.
static func __muster(repo: DataRepository, dir: String) -> bool:
	if not DataCsv.read_lines(dir + "/military/unit_types.csv", func(line: CsvLine) -> void:
			var arm := Arm.of(line)
			repo.arms[arm.unit_code] = arm):
		return false
	var arms := repo.arms.keys()
	return DataCsv.read_lines(dir + "/military/kingdoms.csv", func(line: CsvLine) -> void:
		var kingdom: Kingdom = __named(repo.kingdoms, line, "kingdom_code")
		if kingdom != null:
			kingdom.read_military(line, arms)) \
		and DataCsv.read_lines(dir + "/military/regiments.csv", func(line: CsvLine) -> void:
			var regiment := OpeningRegiment.of(line, arms)
			repo.opening_regiments[regiment.regiment_code] = regiment)


## A realm no state of the export is, behind those that are. It stands Neutral with each of them, and
## Enemy with those bound to the slots of `enemy_of`, both ways.
static func __add_landless(repo: DataRepository, line: CsvLine) -> void:
	var last := 0
	for code in repo.kingdoms:
		last = maxi(last, repo.kingdoms[code].id)
	var realm := Kingdom.landless(line, last + 1, repo.arms.keys())
	var enemies := line.parts("enemy_of").map(repo.resolve_realm)
	for code in repo.kingdoms:
		var stance := "Enemy" if code in enemies else "Neutral"
		repo.pack_stances["%s>%s" % [realm.code, code]] = stance
		repo.pack_stances["%s>%s" % [code, realm.code]] = stance
	repo.kingdoms[realm.code] = realm
	repo.landless[realm.code] = realm


## The place a line of a second table is about; one the first table does not have ends the loading.
static func __named(places: Dictionary, line: CsvLine, column: String) -> PackPlace:
	var code := line.text(column)
	if not places.has(code):
		line.wrong(column, "the pack has no \"%s\"" % code)
	return places.get(code)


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
