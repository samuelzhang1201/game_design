class_name EnemyGarrison
extends RefCounted
## A host that goes on from the town it took. Once it has held the town for its
## doctrine's `hold_days` (data/battle/ai_doctrines.csv, 0: it holds for good) and
## something within reach is worth taking, it leaves a garrison there and sets out
## with the rest; until then it holds on and looks again every ai_think_days. It
## has lived off the town meanwhile, so it sets out with the food a host crosses
## the border with.
##
## The garrison is a host of its own in GameState.ai_hosts, its `parent` the host
## that left it, whose row and doctrine it has (EnemyAi.row_of): it HOLDs the town,
## the occupation is its own, and it ends as any holding host's does (SiegeSystem).
## It never sets out itself. Read from the state alone, no random number.


## An entry without `parent` is a host of the pack's raid_hosts.csv.
static func is_garrison(state: GameState, host: String) -> bool:
	var mind := HostMind.of(state, host)
	return mind != null and mind.parent != ""


## The host a garrison came from; any other host is its own.
static func parent_of(state: GameState, host: String) -> String:
	return HostMind.of(state, host).parent if is_garrison(state, host) else host


## The key in ai_hosts of the garrison `host` leaves in `town`: a name, which nothing reads apart.
static func key_of(host: String, town: String) -> String:
	return "%s@%s" % [host, town]


## `host`, holding a town, sets out if it is time (above); its host_mode event is
## in `events`, with `left`, the town it leaves. The reserves that hold beside it
## go with it: they are set to ADVANCE too, and follow its target (EnemyAi.think).
static func move_on(repo: DataRepository, state: GameState, host: String, events: Array) -> void:
	var mind := HostMind.of(state, host)
	var days := int(EnemyAi.doctrine_of(repo, state, host).get("hold_days", 0))
	var held := SiegeSystem.occupation_of_host(state, host)
	var today := state.absolute_day()
	if days <= 0 or held == null or is_garrison(state, host) or today - held.day < days \
			or today - mind.think_day < int(repo.bal("ai_think_days")):
		return
	mind = HostMind.edit_of(state, host)
	mind.think_on(today)
	var stay := __who_stays(repo, state, host, held.town)
	if stay.is_empty():
		return
	__fill_stores(repo, state, host)
	var pick := EnemyTargets.choose_target(repo, state, host)
	if pick.is_empty():
		return
	var town := held.town
	var garrison := key_of(host, town)
	state.ai_hosts[garrison] = HostMind.make(EnemyAi.MODE_HOLD, EnemyAi.KIND_TOWN, town, today, host)
	for code: String in stay:
		Regiment.edit_of(state, code).host = garrison
	Occupation.edit_of(state, town).hand_to(garrison)
	__set_out(state, host, town, events)
	mind.aim(String(pick["kind"]), String(pick["id"]))
	EnemyAi.march_host(repo, state, host)
	for h: String in EnemyAi.host_codes(state):
		var other := HostMind.of(state, h)
		if EnemyAi.role_of(repo, state, h) == EnemyAi.ROLE_RESERVE and other.mode == EnemyAi.MODE_HOLD and other.target_id == town:
			__set_out(state, h, town, events)


static func __set_out(state: GameState, host: String, town: String, events: Array) -> void:
	EnemyAi.set_mode(state, host, EnemyAi.MODE_ADVANCE, "leaves a garrison and goes on", events)
	(events.back() as Dictionary)["left"] = town
	HostMind.edit_of(state, host).aim("", "")


## Each of the host's columns has at least the supplies it would start a campaign with.
static func __fill_stores(repo: DataRepository, state: GameState, host: String) -> void:
	for code: String in EnemyAi.live_regiments(repo, state, host):
		var full := ArmySystem.starting_state(repo, Units.row(repo, code, state), state)
		var entry := Regiment.edit_of(state, code)
		entry.supplies = maxi(entry.supplies, full.supplies)


## The columns that stay in `town` when the host goes on (`keepers`); [] when that is every
## column, or while one of the host's is in a battle.
static func __who_stays(repo: DataRepository, state: GameState, host: String, town: String) -> Array:
	var live := EnemyAi.live_regiments(repo, state, host)
	if live.any(func(c: String) -> bool: return BattleSystem.battle_of(state, c) != null):
		return []
	var out := keepers(repo, state, host, town, live)
	return out if out.size() < live.size() else []


## Those of `columns` that keep `town` while the others are away: the nearest to it (ties in code
## order), at least one and until they are `garrison_permille` of all the host's fit men.
static func keepers(repo: DataRepository, state: GameState, host: String, town: String, columns: Array) -> Array:
	var at := EnemyTargets.target_point_m(repo, EnemyAi.KIND_TOWN, town)
	var far := {}
	for c: String in columns:
		far[c] = EnemyAi.place_m(repo, state, c).distance_squared_to(at)
	var nearest := columns.duplicate()
	nearest.sort_custom(func(a: String, b: String) -> bool: return a < b if far[a] == far[b] else far[a] < far[b])
	var men := 0
	for c: String in EnemyAi.live_regiments(repo, state, host):
		men += MilitaryRoster.fit(state, c)
	var share := int(EnemyAi.doctrine_of(repo, state, host).get("garrison_permille", 0))
	var out: Array = []
	var staying := 0
	for c: String in nearest:
		if not out.is_empty() and staying * 1000 >= men * share:
			break
		out.append(c)
		staying += MilitaryRoster.fit(state, c)
	return out
