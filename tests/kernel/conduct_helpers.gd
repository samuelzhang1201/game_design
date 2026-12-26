extends RefCounted
## Shared fixtures for the foraging and desertion tests. Nothing here names a
## pack, a kingdom or a province: all of it is read off the repository.


## A good tagged `food`, the first by code.
static func food_good(repo: DataRepository) -> String:
	var codes: Array = repo.goods.keys()
	codes.sort()
	for c: String in codes:
		if repo.goods[c].is_food():
			return c
	return ""


## A good that is NOT food.
static func other_good(repo: DataRepository) -> String:
	var codes: Array = repo.goods.keys()
	codes.sort()
	for c: String in codes:
		if not repo.goods[c].is_food():
			return c
	return ""


## The province's first burg (by code); "" for none.
static func burg_of(repo: DataRepository, province: String) -> String:
	var codes: Array = repo.burgs.keys()
	codes.sort()
	for b: String in codes:
		if repo.burgs[b].province_code == province:
			return b
	return ""


## What `burg` makes of `good`, in place of what it made.
static func put_output(repo: DataRepository, burg: String, good: String, units: float) -> void:
	var made := TownOutput.new()
	made.burg_code = burg
	made.good_code = good
	made.units = units
	repo.production[TownOutput.key_of(burg, good)] = made


## Add a production row of `units` of `good` at the province's first burg.
static func add_row(repo: DataRepository, province: String, good: String, units: int) -> void:
	var burg := burg_of(repo, province)
	put_output(repo, burg, good, units)
	repo.derived_cache.drop(&"forage")


## The province's food rows removed, one row of `units` of a food good put in.
static func set_food(repo: DataRepository, province: String, units: int) -> void:
	var food := food_good(repo)
	for k: String in repo.production.keys():
		var made := repo.production[k]
		if repo.goods[made.good_code].is_food() and repo.province_of_burg(made.burg_code) == province:
			repo.production.erase(k)
	add_row(repo, province, food, units)


## Every non-naval regiment code of the state, sorted.
static func land_units(_repo: DataRepository, state: GameState) -> Array:
	var out: Array = []
	for c: String in state.regiments.keys():
		if not Units.is_naval(_repo, c, state):
			out.append(c)
	out.sort()
	return out


## The first non-naval regiment code ("" for none).
static func land_unit(repo: DataRepository, state: GameState) -> String:
	var all := land_units(repo, state)
	return String(all[0]) if not all.is_empty() else ""


## The first province (by code) held by a kingdom other than the crown's.
static func foreign_province(repo: DataRepository, state: GameState) -> String:
	var codes: Array = repo.provinces.keys()
	codes.sort()
	for p: String in codes:
		var holder := MapOwnership.owner_of(repo, state, p)
		if holder != "" and holder != repo.resolve_realm("player_realm"):
			return p
	return ""


## Write the crown's stance toward `kingdom`: the pack's diplomacy row and,
## on a plain campaign state, the band its record shows (ForeignCourts.stance_of).
static func set_stance(repo: DataRepository, state: GameState, kingdom: String, stance: String) -> void:
	var key := "%s>%s" % [repo.resolve_realm("player_realm"), kingdom]
	repo.pack_stances[key] = stance
	if state.realms.has(kingdom):
		ForeignRealm.edit_of(state, kingdom).band = stance


## A province the crown holds that has a burg.
static func home_province(repo: DataRepository, state: GameState) -> String:
	var provs: Array = MapOwnership.provinces_of(repo, state, repo.resolve_realm("player_realm"))
	provs.sort()
	for p: String in provs:
		if burg_of(repo, p) != "":
			return p
	return ""
