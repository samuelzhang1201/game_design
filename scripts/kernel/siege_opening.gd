class_name SiegeOpening
extends RefCounted
## How a town's record (Siege) comes to be: opened for the host or the units that sit down before it,
## with the militia and the garrison it wakes, or made of what an older save kept on the hosts' minds.

## The record of the town a host in DEPLOYING or SIEGE besieges, opened if the town has none,
## to be written; the host joins its `hosts` and its mind names it. Null for any other host.
## `levy` false opens it with no militia (an old save's siege, already running: migrate).
static func ensure_for(repo: DataRepository, state: GameState, host: String, levy := true) -> Siege:
	var mind := HostMind.of(state, host)
	if mind == null or mind.mode not in [HostMind.MODE_DEPLOYING, HostMind.MODE_SIEGE] \
			or mind.target_kind != HostMind.KIND_TOWN:
		return null
	var target := mind.target_id
	var old := Siege.of_host(state, host)
	if old != null and old.town != target:
		Siege.leave(state, host)
		Siege.drop(state, host)
	var id := Siege.of_town(state, target)
	if id == "":
		id = open(repo, state, target, SiegeSystem.kingdom_of(repo, state, host), levy)
	var rec := Siege.edit_of(state, id)
	rec.add_host(host)
	HostMind.edit_of(state, host).join_siege(id)
	return rec


## A besieger with no host (the crown's): the record of `town_code` with `codes` (sorted)
## besieging for `side` and task `task`, opened if the town has none, joined (its units
## added) when its attacker is the same. Returns the id; "" when the town's record is another
## attacker's.
static func open_units(repo: DataRepository, state: GameState, town_code: String, side: String, codes: Array,
		task: String) -> String:
	var id := Siege.of_town(state, town_code)
	if id == "":
		id = open(repo, state, town_code, side)
		Siege.edit_of(state, id).set_task(task)
	if state.sieges[id].attacker != side:
		return ""
	Siege.edit_of(state, id).add_units(codes)
	return id


## An old save's minds, converted once: a mind in DEPLOYING or SIEGE before a town joins its
## record, which takes the larger of its own and the mind's days, assault_due and
## starved (an armed `assault` is owed: assault_due 1, assault 0; a walled town's integrity
## is 1000 less the mind's siege_progress); a mind in any other mode with a `siege_town` names a record of that
## town with no host, so its lift is still told once. Every mind loses the six old keys. A
## mind's occupation (`occupied`: cell string -> house before, and `occupied_house`) becomes
## GameState.occupations[its target town], `host` that host, `day` the day it converts (the
## capture's day was not saved), and the two keys go. Logged in
## GameState.military_migration (`siege_record`, `occupation`); a second run changes nothing.
static func migrate(repo: DataRepository, state: GameState) -> void:
	var minds := 0
	var occupied := 0
	for h: String in HostMind.host_codes(state):
		var mind := HostMind.of(state, h)
		if mind.extra.has("occupied") or mind.extra.has("occupied_house"):
			var old := HostMind.edit_of(state, h).take_old(["occupied", "occupied_house"])
			var cells: Dictionary = old.get("occupied", {})
			var target_town := HostMind.of(state, h).target_id
			if not cells.is_empty() and target_town != "" and not state.occupations.has(target_town):
				var by: Variant = SiegeSystem.host_label(repo, state, h)
				state.occupations[target_town] = Occupation.make(target_town, SiegeSystem.kingdom_of(repo, state, h),
					repo.resolve_realm("player_realm"), String(old.get("occupied_house", "")), h, by, state.absolute_day(), cells)
				occupied += 1
		var kept: Dictionary = HostMind.of(state, h).extra
		if not Siege.LEGACY.any(func(k: String) -> bool: return kept.has(k)):
			continue
		var rec := ensure_for(repo, state, h, false)
		var figures := HostMind.edit_of(state, h).take_old(Siege.LEGACY)
		var old_town := String(figures.get("siege_town", ""))
		if rec != null:
			rec.take_old_figures(repo, int(figures.get("siege_progress", 0)), int(figures.get("siege_days", 0)),
				int(figures.get("assault_due", 0)) == 1 or int(figures.get("assault", 0)) == 1, int(figures.get("starved", 0)) == 1)
			minds += 1
		elif old_town != "":
			var id := Siege.of_town(state, old_town)
			if id == "":
				id = open(repo, state, old_town, SiegeSystem.kingdom_of(repo, state, h), false)
			HostMind.edit_of(state, h).join_siege(id)
			minds += 1
	if occupied > 0:
		var moved := MilitaryMigration.Moved.new(state.absolute_day(), Msg.diag("siege_record.occupations_moved"))
		moved.towns = occupied
		MilitaryMigration.edit_of(state).occupation = moved
	if minds > 0:
		var moved := MilitaryMigration.Moved.new(state.absolute_day(), Msg.diag("siege_record.siege_figures_moved"))
		moved.minds = minds
		MilitaryMigration.edit_of(state).siege_record = moved


## Opens `town_code`'s record for `side`; with `levy`, a foreign town's standing garrison
## wakes (TownMilitia.wake, the record's `woken`), then a town with no defenders raises its
## militia (TownMilitia.raise, the record's `militia`). Returns its id.
static func open(repo: DataRepository, state: GameState, town_code: String, side: String, levy := true) -> String:
	state.siege_next_id += 1
	var id := "s%d" % state.siege_next_id
	state.sieges[id] = Siege.opened(town_code, side, MapOwnership.town_holder(repo, state, town_code), state.absolute_day(),
		TownWalls.is_fortified(repo, state, town_code))
	if levy:
		TownMilitia.wake(repo, state, id)
		TownMilitia.raise(repo, state, id)
	# its entries and its food, once its defenders stand (SiegeBlockade)
	SiegeBlockade.ensure(repo, state, id)
	return id
