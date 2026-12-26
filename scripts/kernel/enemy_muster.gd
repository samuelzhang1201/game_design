class_name EnemyMuster
extends RefCounted
## A host that fights from its own camp in the land and does not go away: the rebels'. Its doctrine's
## `muster_days` (data/battle/ai_doctrines.csv) is how long it gathers at the camp, when it is raised and
## each time it has come home; with 0, a raider's, it sets out by its row alone and home is the end of it.
##
## Its columns eat what the land gives wherever their own realm holds it, and set out with full stores.
## At the camp they regain heart, `muster_morale_day` a day, and a host does not set out under its doctrine's
## `muster_morale`: so a beaten one stays longer, and then its defeat is behind it. A garrison that comes
## home is the host's own columns again. Read from the state alone, no random number.


static func musters(repo: DataRepository, state: GameState, host: String) -> bool:
	return HostMind.doctrine_of(repo, state, host).muster_days > 0


## Whether `host`, at its camp, is still gathering there.
static func gathers(repo: DataRepository, state: GameState, host: String) -> bool:
	var doctrine := HostMind.doctrine_of(repo, state, host)
	return doctrine.muster_days > 0 and (state.absolute_day() < HostMind.of(state, host).think_day + doctrine.muster_days \
		or ArmyStores.mean_morale(repo, state, host) < doctrine.muster_morale)


## A day of `host` at its camp: those of its columns that are there take heart.
static func rest_day(repo: DataRepository, state: GameState, host: String) -> void:
	if not musters(repo, state, host):
		return
	var fed := int(repo.bal("army_morale_fed"))
	for code: String in ArmySystem.live_regiments(repo, state, host):
		var column: Regiment = state.foes[code]
		if column.morale < fed and __is_home(repo, state, host, code):
			Regiment.edit_of(state, code).morale = mini(fed, column.morale + int(repo.bal("muster_morale_day")))


## `host` sets out from its camp.
static func set_out(repo: DataRepository, state: GameState, host: String) -> void:
	if musters(repo, state, host):
		EnemyHostMarch.fill_stores(repo, state, host)
		HostMind.edit_of(state, host).lost_field(-1)


## A homeward `host` whose columns have all come home gathers there again, or is part of its host again.
## False while it is still on its way, and for a host that does not come back.
static func come_home(repo: DataRepository, state: GameState, host: String, events: Array) -> bool:
	if not musters(repo, state, host) or not __all_home(repo, state, host):
		return false
	EnemyHostMarch.fill_stores(repo, state, host)
	if EnemyGarrison.is_garrison(state, host):
		EnemyGarrison.rejoin(state, host)
		return true
	HostMind.set_mode(state, host, HostMind.MODE_ASSEMBLE, "home again", events)
	var mind := HostMind.edit_of(state, host)
	mind.aim("", "")
	mind.think_on(state.absolute_day())
	return true


## Whether the column `code` of `host` stands where its own people feed it.
static func fed_by_the_land(repo: DataRepository, state: GameState, host: String, code: String) -> bool:
	if not musters(repo, state, host):
		return false
	var column := Units.row(repo, code, state)
	return MapOwnership.owner_of(repo, state, ArmyTerrain.province_of(repo, state, column)) == column.kingdom_code


static func __all_home(repo: DataRepository, state: GameState, host: String) -> bool:
	var live := ArmySystem.live_regiments(repo, state, host)
	return not live.is_empty() and live.all(func(code: String) -> bool: return __is_home(repo, state, host, code))


static func __is_home(repo: DataRepository, state: GameState, host: String, code: String) -> bool:
	var column: Regiment = state.foes[code]
	return column.order != ArmySystem.ORDER_MARCH and Battle.of(state, code) == null \
		and MapCoords.within_m(column.at(), HostMind.home_m(repo, state, host), int(repo.bal("army_spread_reach_m")))
