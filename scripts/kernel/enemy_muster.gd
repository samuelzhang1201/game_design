class_name EnemyMuster
extends RefCounted
## A host that gathers at its camp and comes again after it went home: the rebels', and the invasion's main
## one. Its doctrine's `muster_days` (data/battle/ai_doctrines.csv) is how long it gathers there, the rebels
## from the day they rose, a host of the pack each time it has come home: the first time that one sets out by
## its row. With 0, a foray's, home is the end of it.
##
## How often it comes again is the doctrine's `comes_again`. The rebels do so always, whatever sent them
## home; the main host so many times (HostMind.returns), and only when it was beaten or ran short of food or
## heart (RETREAT): one that found nothing worth taking stays at home. Beaten in its camp, it gathers there
## anew. A reserve does not set out while its main host gathers.
##
## It sets out with full stores, and the rebels eat what the land gives wherever their own realm holds it.
## At the camp its columns regain heart, `muster_morale_day` a day, and it does not set out under its
## doctrine's `muster_morale`: so a beaten one stays longer, and then its defeat is behind it. A garrison that
## comes home is the host's own columns again. Read from the state alone, no random number.


static func musters(repo: DataRepository, state: GameState, host: String) -> bool:
	return HostMind.doctrine_of(repo, state, host).muster_days > 0


## Whether `host`, at its camp, is still gathering there.
static func gathers(repo: DataRepository, state: GameState, host: String) -> bool:
	var doctrine := HostMind.doctrine_of(repo, state, host)
	var since := HostMind.of(state, host).think_day   # 0: it stands there as its row raised it, and has not been out
	return doctrine.muster_days > 0 and since > 0 and (state.absolute_day() < since + doctrine.muster_days \
		or ArmyStores.mean_morale(repo, state, host) < doctrine.muster_morale)


## Whether `host` is a reserve whose main host gathers at its camp, so that it stays at its own.
static func waits_for_the_main(repo: DataRepository, state: GameState, host: String) -> bool:
	return HostMind.role_of(repo, state, host) == RaidHost.ROLE_RESERVE \
		and HostMind.hosts_in(repo, state, RaidHost.ROLE_MAIN).any(func(lead: String) -> bool:
			return state.ai_hosts[lead].mode == HostMind.MODE_ASSEMBLE and gathers(repo, state, lead))


## Whether `host` was beaten in its camp and begins its muster anew, which costs a host of the invasion the
## time and not the war. The rebels are at home there: they only need heart (gathers).
static func beaten_in_camp(repo: DataRepository, state: GameState, host: String) -> bool:
	var mind := HostMind.of(state, host)
	if not musters(repo, state, host) or HostMind.is_rebels(state, host) or mind.field_lost_day <= mind.think_day:
		return false
	HostMind.edit_of(state, host).muster_again(state.absolute_day(), false)
	return true


## A day of `host` at its camp, home from the war or beaten there: those of its columns that are there take
## heart.
static func rest_day(repo: DataRepository, state: GameState, host: String) -> void:
	if not musters(repo, state, host) or HostMind.of(state, host).think_day == 0:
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
## False while it is still on its way, and for a host that does not come again.
static func come_home(repo: DataRepository, state: GameState, host: String, events: Array) -> bool:
	if not __may_come_again(repo, state, host) or not __all_home(repo, state, host):
		return false
	EnemyHostMarch.fill_stores(repo, state, host)
	if EnemyGarrison.is_garrison(state, host):
		EnemyGarrison.rejoin(state, host)
		return true
	HostMind.set_mode(state, host, HostMind.MODE_ASSEMBLE, "home again", events)
	HostMind.edit_of(state, host).muster_again(state.absolute_day(), HostMind.doctrine_of(repo, state, host).comes_again > 0)
	return true


## Whether a homeward `host` is to set out again. A garrison of the invasion's goes back to its host only
## while that gathers at the camp: until then it stays at home.
static func __may_come_again(repo: DataRepository, state: GameState, host: String) -> bool:
	if not musters(repo, state, host):
		return false
	var most := HostMind.doctrine_of(repo, state, host).comes_again
	if most < 0:
		return true
	if EnemyGarrison.is_garrison(state, host):
		var parent := HostMind.of(state, HostMind.parent_of(state, host))
		return parent != null and parent.mode == HostMind.MODE_ASSEMBLE
	var mind := HostMind.of(state, host)
	return mind.mode == HostMind.MODE_RETREAT and mind.returns < most


## Whether the column `code` of `host` stands where its own people feed it: the rebels' alone. An army of the
## invasion eats what it carries from its camp on.
static func fed_by_the_land(repo: DataRepository, state: GameState, host: String, code: String) -> bool:
	if not HostMind.is_rebels(state, host):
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
