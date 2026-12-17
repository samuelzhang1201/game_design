class_name ArmyTerrain
extends RefCounted
## Where a unit stands, read off the map pack: its terrain, the town whose
## reach holds it and that town's works, its province, its height and the
## roads' pace there (spec 2026-10-06-army-location-and-town-defence). The
## grids of towns and roads are per pack, the same for every campaign.

## --- Terrain (spec §4) ---------------------------------------------------

## The ground a regiment stands on: sea for a fleet; mountains and hills by
## the cell's height (the supply tiers' lines, Elevation.tier_of); else its
## biome's terrain.
static func terrain_of(repo: DataRepository, reg: Dictionary, state: GameState = null) -> String:
	if String(reg.get("is_naval", "0")) == "1":
		return "sea"
	return terrain_at(repo, ArmyRoute.position_of(repo, state, reg))

## The land's terrain at a pack point, as terrain_of reads it for a regiment
## standing there: plains off every land cell.
static func terrain_at(repo: DataRepository, at: Vector2) -> String:
	var id := MapEconomy.cell_at(repo, at)
	if id < 0:
		return "plains"
	var cell: Dictionary = repo.cells[id]
	# The supply tiers' lines (Elevation.tier_of): a peak fights as a mountain.
	match String(Elevation.tier_of(repo, float(cell["height"]))["tier"]):
		"peak", "mountains":
			return "mountains"
		"hills":
			return "hills"
	return String(repo.army_terrain_biomes.get(int(cell["biome_id"]), "plains"))

## --- Towns (spec 2026-10-06-army-location-and-town-defence §2-3) -------

static var _town_grid_cache: Dictionary = {}
static var _road_grid_cache: Dictionary = {}

## Forget the per-pack grids (DataRepository.load_map, like MapEconomy's).
static func forget_grids() -> void:
	_town_grid_cache.clear()
	_road_grid_cache.clear()

## A burg's reach in pack px: its group's km (data/army/army_town_reach.csv) on
## the pack's own measure; 0 for a group with no row.
static func town_reach_px(repo: DataRepository, burg: Dictionary) -> float:
	var km := float(repo.army_town_reach.get(String(burg.get("group", "")), 0.0))
	return km * 1000.0 / float(ArmyRoute.metres_per_pack_px(repo))

## The burgs bucketed by a grid as wide as the widest reach, so a point's
## towns are in its own bucket and the eight around it.
static func _town_grid(repo: DataRepository) -> Dictionary:
	var key := repo.get_instance_id()
	if _town_grid_cache.has(key):
		return _town_grid_cache[key]
	var size := 1.0
	for g: String in repo.army_town_reach:
		size = maxf(size, float(repo.army_town_reach[g]) * 1000.0 / float(ArmyRoute.metres_per_pack_px(repo)))
	var grid: Dictionary = {}
	var codes := repo.burgs.keys()
	codes.sort()
	for code: String in codes:
		var b: Dictionary = repo.burgs[code]
		var cell := Vector2i((Vector2(float(b["x"]), float(b["y"])) / size).floor())
		if not grid.has(cell):
			grid[cell] = []
		(grid[cell] as Array).append(code)
	var out := {"size": size, "grid": grid}
	_town_grid_cache[key] = out
	return out

## The town whose reach holds a pack point: the nearest (ties to the earlier
## code); "" in the open.
static func town_at(repo: DataRepository, at: Vector2) -> String:
	var tg := _town_grid(repo)
	var size: float = tg["size"]
	var grid: Dictionary = tg["grid"]
	var home := Vector2i((at / size).floor())
	var best := ""
	var best_d := INF
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			for code: String in grid.get(home + Vector2i(dx, dy), []):
				var b: Dictionary = repo.burgs[code]
				var d := at.distance_to(Vector2(float(b["x"]), float(b["y"])))
				if d > town_reach_px(repo, b):
					continue
				if d < best_d or (d == best_d and code < best):
					best_d = d
					best = code
	return best

## The town a land regiment stands IN now (its live position inside the
## town's reach, data/army/army_town_reach.csv); "" in the field and for a fleet.
static func town_of(repo: DataRepository, reg: Dictionary, state: GameState = null) -> String:
	if String(reg.get("is_naval", "0")) == "1":
		return ""
	return town_at(repo, ArmyRoute.position_of(repo, state, reg))

## town_of, but only a town the regiment's own kingdom holds (its province's
## owner, MapOwnership.owner_of): a column in a foreign town is in the field.
static func held_town_of(repo: DataRepository, reg: Dictionary, state: GameState = null) -> String:
	var town := town_of(repo, reg, state)
	if town == "":
		return ""
	var b: Dictionary = repo.burgs[town]
	if MapOwnership.owner_of(repo, state, String(b.get("province_code", ""))) != String(reg.get("kingdom_code", "")):
		return ""
	return town

## The works a unit fights from: "citadel", "walls" or "town" for the best
## the town whose SEAT it holds has (ArmyGround.seated_in; political/burgs.csv
## features), "" in the field and in a camp round a town (spec
## 2026-10-07-army-split-and-ground §4.1).
static func works_of(repo: DataRepository, reg: Dictionary, state: GameState = null) -> String:
	var town := ArmyGround.seated_in(repo, state, String(reg.get("regiment_code", "")))
	if town == "":
		return ""
	var feats := String((repo.burgs[town] as Dictionary).get("features", "")).split("|")
	if "citadel" in feats:
		return "citadel"
	if "walls" in feats:
		return "walls"
	return "town"

## An arm's modifier on a terrain, per mille (1000 when the table has no
## row); the town's works (data/army/army_town_defence.csv) multiply onto it for
## the defender only.
static func terrain_factor(repo: DataRepository, terrain: String, arm: String, stance: String, works: String) -> int:
	var f := int((repo.army_terrain.get("%s|%s" % [terrain, arm], {}) as Dictionary).get(stance, 1000))
	if works != "" and stance == "defend":
		@warning_ignore("integer_division")  # whole per-mille factor
		f = f * int((repo.army_town_defence.get("%s|%s" % [works, arm], {}) as Dictionary).get("defend", 1000)) / 1000
	return f

## A terrain's or a height tier's name (army_terrain_biomes.csv, army_height_supply.csv).
static func word(terrain: String) -> Dictionary:
	return Msg.make("army.terrain." + terrain)


## "Hills", "Plains — in Garestedmin", "Hills — behind the walls of Walbover",
## "Plains — in the citadel of Axbrigh".
## A regiment's ground: its terrain's name, or a message naming also the
## town's works it holds.
static func terrain_label(repo: DataRepository, reg: Dictionary, state: GameState = null) -> Variant:
	var text := word(terrain_of(repo, reg, state))
	var works := works_of(repo, reg, state)
	if works == "":
		return text
	var seat := ArmyGround.seated_in(repo, state, String(reg.get("regiment_code", "")))
	match works:
		"citadel":
			return Msg.make("army.ground.citadel", {"terrain": text, "town": seat})
		"walls":
			return Msg.make("army.ground.walls", {"terrain": text, "town": seat})
	return Msg.make("army.ground.town", {"terrain": text, "town": seat})

## The province a regiment is in NOW: the one holding the cell it stands on
## (MapManors.province_of, so a manor that changed province carries it), the
## pack's own row for a fleet at sea or a column off every land cell.
static func province_of(repo: DataRepository, state: GameState, reg: Dictionary) -> String:
	var id := _cell_of(repo, reg, state)
	var here := MapManors.province_of(repo, id, state) if id >= 0 else ""
	return here if here != "" else String(reg.get("province_code", ""))

## --- Height (spec 2026-09-19-map3d-heights §2) ---------------------------

## The cell under a regiment, -1 for a fleet or off the land.
static func _cell_of(repo: DataRepository, reg: Dictionary, state: GameState = null) -> int:
	if String(reg.get("is_naval", "0")) == "1":
		return -1
	return MapEconomy.cell_at(repo, ArmyRoute.position_of(repo, state, reg))

## Whole metres the regiment stands at; 0 for a fleet or off the land.
static func elevation_of(repo: DataRepository, reg: Dictionary, state: GameState = null) -> int:
	return Elevation.metres_of_cell(repo, _cell_of(repo, reg, state))

## {tier, supply_permille} of the cell the regiment stands on now (the
## pack's quarters when `state` is null); plains / 1000 for a fleet.
static func height_tier(repo: DataRepository, reg: Dictionary, state: GameState = null) -> Dictionary:
	var id := _cell_of(repo, reg, state)
	if id < 0:
		return {"tier": "plains", "supply_permille": 1000}
	return Elevation.tier_of(repo, float(repo.cells[id]["height"]))

## Per mille on a side's power for standing delta_m above (or, negative,
## below) the other: army_height_bonus_permille_per_100m, capped either way.
static func height_factor(repo: DataRepository, delta_m: int) -> int:
	var cap := int(repo.bal("army_height_bonus_cap_permille"))
	@warning_ignore("integer_division")  # whole per-mille per 100 m
	return 1000 + clampi(delta_m * int(repo.bal("army_height_bonus_permille_per_100m")) / 100, -cap, cap)


## --- The ground's pace (spec 2026-10-06-army-location-and-town-defence §6)

## The roads' and trails' segments bucketed by a grid of the road reach, each
## segment in every bucket its box (grown by the reach) touches.
static func _road_grid(repo: DataRepository) -> Dictionary:
	var key := repo.get_instance_id()
	if _road_grid_cache.has(key):
		return _road_grid_cache[key]
	var reach := repo.bal("army_road_reach_m") / float(ArmyRoute.metres_per_pack_px(repo))
	var size := maxf(reach * 4.0, 1.0)
	var grid: Dictionary = {}
	var codes := repo.routes.keys()
	codes.sort()
	for code in codes:
		var r: Dictionary = repo.routes[code]
		var group := String(r.get("group", ""))
		if not RoadGraph.GROUPS.has(group):
			continue
		var kind := String(RoadGraph.GROUPS[group])
		var pts: Array = r["polyline"]
		for i in range(1, pts.size()):
			var a: Vector2 = pts[i - 1]
			var b: Vector2 = pts[i]
			var lo := Vector2i(((Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(reach, reach)) / size).floor())
			var hi := Vector2i(((Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(reach, reach)) / size).floor())
			for gy in range(lo.y, hi.y + 1):
				for gx in range(lo.x, hi.x + 1):
					var cell := Vector2i(gx, gy)
					if not grid.has(cell):
						grid[cell] = []
					(grid[cell] as Array).append([a, b, kind])
	var out := {"size": size, "reach": reach, "grid": grid}
	_road_grid_cache[key] = out
	return out

## "road" or "trail" when a pack point is within army_road_reach_m of one (a
## road over a trail), "" off the network.
static func road_at(repo: DataRepository, at: Vector2) -> String:
	var rg := _road_grid(repo)
	var reach: float = rg["reach"]
	var found := ""
	for seg: Array in (rg["grid"] as Dictionary).get(Vector2i((at / float(rg["size"])).floor()), []):
		var a: Vector2 = seg[0]
		var b: Vector2 = seg[1]
		var near := Geometry2D.get_closest_point_to_segment(at, a, b)
		if at.distance_to(near) > reach:
			continue
		if String(seg[2]) == "road":
			return "road"
		found = String(seg[2])
	return found

## A march's pace on the ground at a pack point, per mille of its base
## (data/army/army_ground_speed.csv): on a road or trail, the road's row times its
## height tier's; off it, the terrain's (terrain_at). 1000 for a fleet.
static func ground_permille(repo: DataRepository, reg: Dictionary, at: Vector2, state: GameState = null) -> int:
	if String(reg.get("is_naval", "0")) == "1":
		return 1000
	var base := 1000
	var road := road_at(repo, at)
	if road != "":
		var id := MapEconomy.cell_at(repo, at)
		var tier := "plains"
		if id >= 0:
			tier = String(Elevation.tier_of(repo, float(repo.cells[id]["height"]))["tier"])
		@warning_ignore("integer_division")  # whole per-mille
		base = maxi(1, int(repo.army_ground_speed.get(road, 1000))
			* int(repo.army_ground_speed.get("tier_" + tier, 1000)) / 1000)
	else:
		base = maxi(1, int(repo.army_ground_speed.get(terrain_at(repo, at), 1000)))
	if state == null:
		return base
	@warning_ignore("integer_division")  # whole per-mille: a flood, an avalanche (spec 2026-10-07-war-room-p2 §2.3)
	return maxi(1, base * Hazards.pace_permille(repo, state, at) / 1000)

## The ground a regiment's pace reads now, in words: "road ×1.25",
## "forest ×0.75" (the card and the folio).
static func ground_word(repo: DataRepository, state: GameState, reg: Dictionary) -> String:
	var at := ArmyRoute.position_of(repo, state, reg)
	var road := road_at(repo, at)
	var what := road if road != "" else terrain_at(repo, at)
	return "%s ×%.2f" % [what, float(ground_permille(repo, reg, at, state)) / 1000.0]
