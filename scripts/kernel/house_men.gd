class_name HouseMen
extends RefCounted
## The men of the houses: whose a regiment is and whether it takes the king's orders, and the days on which
## an enemy stands in a house's land and no man of the king's does (docs/design/ECONOMY_SYSTEM.md §5).



## The house a regiment belongs to: the one stored on its record, else the one
## it would be given (house_by_land).
static func house_of(repo: DataRepository, state: GameState, code: String) -> String:
	var entry: Regiment = state.regiments.get(code)
	if entry != null and entry.house_service.house != "":
		return entry.house_service.house
	return house_by_land(repo, state, code)


## Whether the regiment takes the king's orders: the crown's own, or serving
## from its service's first day and not marching home.
static func is_kings(repo: DataRepository, state: GameState, code: String) -> bool:
	if house_of(repo, state, code) == MapManors.crown(state):
		return true
	var entry: Regiment = state.regiments.get(code)
	if entry == null or entry.house_service.service == null or entry.house_service.going_home:
		return false
	return state.absolute_day() >= int(entry.house_service.service.from_day)


## The living, uncaptured land regiments of `family`, in ArmySystem.ordered order.
static func regiments_of(repo: DataRepository, state: GameState, family: String) -> Array:
	var out: Array = []
	for code: String in state.regiments:
		var entry: Regiment = state.regiments[code]
		if house_of(repo, state, code) == family and not entry.tie.captured \
				and not Units.is_naval(repo, code, state) \
				and ArmySystem.living_count(repo, state, code) > 0:
			out.append(code)
	return ArmySystem.ordered(repo, state, out)


## The house a regiment is given (ECONOMY_SYSTEM.md §5.1): the crown's for a
## militia, a fleet, the royal household, the royal train and a regiment the
## crown recruited; else the controller of the province it was raised from,
## and when that is no house of the realm, the province's own house.
static func house_by_land(repo: DataRepository, state: GameState, code: String) -> String:
	var crown := MapManors.crown(state)
	if is_pinned(repo, state, code):
		return crown
	var province := Units.province_of(repo, code, state)
	var holder := MapManors.controller_of(repo, state, province)
	if holder == crown or holder in HouseContract.houses(repo, state):
		return holder
	return MapManors.province_house(repo, state, province)


## Whether the regiment is the crown's for good: a militia, the royal
## household, the royal train (no parent, not a fleet), a fleet, or one the
## crown recruited.
static func is_pinned(repo: DataRepository, state: GameState, code: String) -> bool:
	var r := Units.row(repo, code, state)
	return Regiment.militia_town_of(state, code) != "" \
		or (state.regiments.has(code) and (state.regiments[code] as Regiment).house_service.crown_raised) \
		or r == null or r.is_royal or r.is_naval or r.parent_code == ""


## The day's count of enemy days, once per house: a day counts when a province
## of the house's (__house_left) holds a foe and no regiment of the king's
## (__guarded_provinces). Any other day sets the count back to 0. After
## house_undefended_days counted days the house's memory falls by
## house_memory_undefended and the count starts again.
static func step_day(repo: DataRepository, state: GameState) -> void:
	var foes := foe_provinces(repo, state)
	var stood: Dictionary = {}
	if not foes.is_empty():
		var held := __guarded_provinces(repo, state)
		for province: String in foes:
			if not held.has(province):
				stood[__house_left(repo, state, province)] = true
	for family: String in state.houses:
		if not stood.has(family):
			if HouseBook.of(state, family).enemy_days != 0:
				HouseBook.edit_of(state, family).enemy_days = 0
			continue
		var book := HouseBook.edit_of(state, family)
		book.enemy_days += 1
		if book.enemy_days >= int(repo.bal("house_undefended_days")):
			book.enemy_days = 0
			HouseContract.remember(repo, state, family, int(repo.bal("house_memory_undefended")),
				Msg.make("house.reason.undefended"))


## The provinces of the player's realm that hold a foe column with men under
## arms; an enemy garrison holding a town of the realm counts.
static func foe_provinces(repo: DataRepository, state: GameState) -> Array:
	var out: Array = []
	for code: String in state.foes:
		if ArmySystem.living_count(repo, state, code) <= 0:
			continue
		var province := Units.province_of_code(repo, state, code)
		if province != "" and not province in out and MapOwnership.province_is_players(repo, state, province):
			out.append(province)
	return out


## The provinces where a regiment of the king's stands, as keys: one with living
## men and not captured. A town's own militia is not the king's.
static func __guarded_provinces(repo: DataRepository, state: GameState) -> Dictionary:
	var out: Dictionary = {}
	var at := Units.provinces_now(repo, state)
	for code: String in at:
		if ArmySystem.living_count(repo, state, code) > 0 and Regiment.militia_town_of(state, code) == "" \
				and not (state.regiments.has(code) and (state.regiments[code] as Regiment).tie.captured):
			out[at[code]] = true
	return out


## The house an undefended province of the realm is charged to: the one that
## controls it, and when an enemy does, the one it belongs to by name
## (MapManors.province_house), which keeps its record though it may hold no
## manor any more. The crown's own house has no record, so a province of its
## own, held or taken, is charged to nobody.
static func __house_left(repo: DataRepository, state: GameState, province: String) -> String:
	var holder := MapManors.controller_of(repo, state, province)
	if holder == MapManors.crown(state) or holder in HouseContract.houses(repo, state):
		return holder
	return MapManors.province_house(repo, state, province)
