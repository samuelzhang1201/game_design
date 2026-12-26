extends RefCounted
## What must hold in every GameState, whatever was played: people are neither made nor lost, a thing is
## in one place, a reference names something there is, and no stock is below nothing. Each rule is one
## that the writer of its table states. tools/random_reign.gd asks after every order and every day.
##
## The crown's treasury may be below 0 (a debt), so it has no rule here.


## Everything wrong in `state`, a line each; [] when nothing is.
## `settled`: a day has just ended, which closes what an order left open.
static func broken(repo: DataRepository, state: GameState, settled := true) -> Array[String]:
	var out: Array[String] = []
	for rules: Callable in [__cohorts, __rosters, __prisoners, __population, __units, __battles, __orders,
			__seats, __groups, __supplies, __sieges, __riders, __houses, __loans, __manors, __court, __factions, __revolt, __numbers]:
		rules.call(repo, state, out)
	if settled:
		__filled(repo, state, out)
		__points(repo, state, out)
	return out


## The people of each cohort, to compare a later state with (`moved`).
static func people(state: GameState) -> Dictionary:
	var out := {}
	for id: String in state.military_cohorts:
		var c := state.military_cohorts[id]
		out[id] = [c.initial, c.dead, c.released, c.person_id, c.held(), c.unit_code]
	return out


## What no order and no day may do to the cohorts of `before` (`people`): change who they were, raise the
## dead or call back the released, or drop one that still holds people. A militia that stands down
## releases its men and takes its cohorts with it (TownMilitia.stand_down).
static func moved(before: Dictionary, state: GameState) -> Array[String]:
	var out: Array[String] = []
	for id: String in before:
		var was: Array = before[id]
		var c: MilitaryCohort = state.military_cohorts.get(id)
		if c == null:
			__want(out, int(was[4]) == 0 or (__is_militia(was[5]) and not state.army_roster.has(was[5])), "cohort %s of %s went with %d people in it" % [id, was[5], was[4]])
			continue
		__want(out, c.initial == int(was[0]) and c.person_id == String(was[3]), "cohort %s was %s, is now %d of %s" % [id, was, c.initial, c.person_id])
		__want(out, c.dead >= int(was[1]) and c.released >= int(was[2]), "cohort %s has fewer dead or released than before" % id)
	return out


static func __is_militia(code: String) -> bool:
	return code.begins_with("militia:")


static func __want(out: Array[String], holds: bool, what: String) -> void:
	if not holds:
		out.append(what)


static func __cohorts(repo: DataRepository, state: GameState, out: Array[String]) -> void:
	var rostered := {}
	for code: String in state.military_rosters:
		for id: String in state.military_rosters[code].cohort_ids:
			__want(out, not rostered.has(id), "cohort %s is in the rosters of %s and %s" % [id, rostered.get(id), code])
			__want(out, state.military_cohorts.has(id), "the roster of %s names no cohort %s" % [code, id])
			rostered[id] = code
	var serves := {}
	for id: String in state.military_cohorts:
		var c := state.military_cohorts[id]
		var why: Variant = MilitaryRoster.cohort_error(repo, c)
		__want(out, c.id == id and Msg.is_blank(why), "cohort %s: %s %s" % [id, why, c.to_dict()])
		__want(out, rostered.get(id, "") == c.unit_code, "cohort %s says it is of %s, the rosters say %s" % [id, c.unit_code, rostered.get(id, "nobody")])
		if c.has_person() and c.held() > 0:
			__want(out, not serves.has(c.person_id), "%s serves in two cohorts, %s and %s" % [c.person_id, serves.get(c.person_id), id])
			__want(out, state.characters.has(c.person_id), "cohort %s is of nobody known, %s" % [id, c.person_id])
			serves[c.person_id] = id


static func __rosters(repo: DataRepository, state: GameState, out: Array[String]) -> void:
	var assembling := {}
	for project: RecruitmentProject in state.recruitment_projects.values():
		if project.is_open():
			for code in project.units():
				assembling[code] = true
	var commands := {}
	for code: String in state.military_rosters:
		var roster := state.military_rosters[code]
		__want(out, state.army_roster.has(code) or assembling.has(code), "%s has people and is no unit" % code)
		var who := roster.commander_id
		if who == "":
			continue
		__want(out, not commands.has(who), "%s commands %s and %s" % [who, commands.get(who), code])
		commands[who] = code
		var place: MilitaryCohort = state.military_cohorts.get(roster.commander_cohort_id)
		__want(out, place != null and place.person_id == who and roster.commander_cohort_id in roster.cohort_ids,
			"%s commands %s from no place in it (%s)" % [who, code, roster.commander_cohort_id])
		__want(out, place == null or place.fit + place.wounded == 1, "%s commands %s dead, captive or released" % [who, code])
	for code: String in state.army_roster:
		var row: Unit = state.army_roster[code]
		__want(out, row.is_naval or state.military_rosters.has(code), "unit %s has no people's roster" % code)
		for arm: String in repo.arms:
			__want(out, row.men(arm) >= 0, "%s has %s %s" % [code, row.get(arm), arm])


static func __prisoners(repo: DataRepository, state: GameState, out: Array[String]) -> void:
	var held := {}
	var named := {}
	for id: String in state.prisoner_batches:
		var batch := state.prisoner_batches[id]
		var count := batch.commoners + batch.nobles
		__want(out, (count > 0 or not batch.is_held()) and batch.is_held() == (batch.holder_code != ""), "batch %s is %s, with %d people, at '%s'" % [id, batch.disposition, count, batch.holder_code])
		__want(out, batch.wounded_subset >= 0 and batch.wounded_subset <= count, "batch %s has %d wounded of %d" % [id, batch.wounded_subset, count])
		if not batch.is_held():
			continue
		held[batch.source_cohort] = int(held.get(batch.source_cohort, 0)) + count
		var keeper := Units.row(repo, batch.holder_code, state)
		__want(out, keeper != null and keeper.kingdom_code != batch.origin_realm, "batch %s of %s is kept by %s" % [id, batch.origin_realm, batch.holder_code])
		for person in batch.named_ids:
			__want(out, not named.has(person), "%s is a prisoner twice" % person)
			named[person] = id
	for id: String in state.military_cohorts:
		var taken := state.military_cohorts[id].captured_current
		__want(out, taken == int(held.get(id, 0)), "%d of cohort %s are captive, %d are kept" % [taken, id, held.get(id, 0)])
		held.erase(id)
	__want(out, held.is_empty(), "prisoners of no cohort: %s" % held)


static func __population(repo: DataRepository, state: GameState, out: Array[String]) -> void:
	var serving := {}
	for c: MilitaryCohort in state.military_cohorts.values():
		var path := WorldField.people_path(c.source_province, c.source_population_field)
		serving[path] = int(serving.get(path, 0)) + c.held()
	for path: String in serving:
		var people_there: Variant = WorldFigures.value_of(repo, state, path)
		__want(out, people_there != null and int(people_there) >= int(serving[path]), "%s is %s, and %d serve" % [path, people_there, serving[path]])
	var told := {}
	for line in state.world_log:
		told[line.about] = float(told.get(line.about, 0.0)) + line.delta
	var none := GameState.new()
	for path: String in state.world:
		var row := WorldField.schema_for(repo, path)
		if not state.world[path] is String:
			var base := float(WorldFigures.value_of(repo, none, path))
			__want(out, absf(base + float(told.get(path, 0.0)) - float(state.world[path])) < 0.01,
				"%s began at %s, was moved by %s and is %s" % [path, base, told.get(path, 0.0), state.world[path]])
		__want(out, row != null, "%s is in no schema" % path)


static func __units(repo: DataRepository, state: GameState, out: Array[String]) -> void:
	for table: Dictionary in [state.regiments, state.foes]:
		var ours := is_same(table, state.regiments)
		for code: String in table:
			var entry: Regiment = table[code]
			var row: Unit = state.army_roster.get(code)
			__want(out, row != null, "%s has a record and is no unit" % code)
			var realm := row.kingdom_code if row != null else ""
			__want(out, (realm == repo.resolve_realm("player_realm")) == ours, "%s of %s is among the %s" % [code, realm, "crown's" if ours else "foes"])
			var shares := {"morale": entry.morale, "training": entry.training}
			for key: String in shares:
				var share: int = shares[key]
				__want(out, share >= 0 and share <= 100, "%s has %s %d" % [code, key, share])
			var service := entry.house_service
			var counts := {"supplies": entry.supplies, "owed": service.owed, "owed_months": service.owed_months,
				"free_days": service.free_days if service.free_days >= 0 else 0}   # -1: none given yet
			for key: String in counts:
				var count: int = counts[key]
				__want(out, count >= 0, "%s has %s %d" % [code, key, count])
			__want(out, repo.battle_stances.has(entry.stance), "%s has the stance %s" % [code, entry.stance])
	for code: String in state.regiments:
		__want(out, not state.foes.has(code), "%s is the crown's and a foe" % code)


static func __battles(repo: DataRepository, state: GameState, out: Array[String]) -> void:
	var fights := {}
	var ids := {}
	for battle: Battle in state.battles:
		var id := battle.id
		__want(out, not ids.has(id) and id <= state.foe_next_id, "battle %d is there twice or was never numbered" % id)
		ids[id] = true
		__want(out, battle.town == "" or repo.burgs.has(battle.town), "battle %d is at %s" % [id, battle.town])
		for side: String in Battle.SIDES:
			for code: String in battle.side(side).units:
				__want(out, not fights.has(code), "%s fights in battles %s and %d" % [code, fights.get(code), id])
				fights[code] = id
				__want(out, Units.record(state, code) != null, "%s fights in battle %d and has no record" % [code, id])
				__want(out, Units.is_foe(state, code) == Units.is_foe(state, battle.side(side).units[0]), "battle %d has friend and foe on the side %s" % [id, side])
		if not (battle.att.units as Array).is_empty() and not (battle.def.units as Array).is_empty():
			__want(out, Units.is_foe(state, battle.att.units[0]) != Units.is_foe(state, battle.def.units[0]), "battle %d is between friends" % id)
	for old: String in state.battle_aliases:
		__want(out, not ids.has(int(old)), "battle %s was merged away and is there" % old)


static func __orders(_repo: DataRepository, state: GameState, out: Array[String]) -> void:
	for id: String in state.battle_orders:
		var order: BattleOrder = state.battle_orders[id]
		__want(out, order.reserved_gold >= 0 and (order.status == BattleOrder.PENDING or order.reserved_gold == 0),
			"warrant %s is %s and keeps %d gold" % [id, order.status, order.reserved_gold])
		if order.status == BattleOrder.PENDING:
			__want(out, Battle.by_id(state, order.request.battle_id) != null, "warrant %s waits for a battle that is over" % id)
	for unit: String in state.unit_tasks:
		var tasks: UnitTasks = state.unit_tasks[unit]
		__want(out, tasks.current_id == "" or tasks.current() != null, "%s has the unknown task %s" % [unit, tasks.current_id])
		__want(out, state.army_roster.has(unit) or __is_militia(unit), "a task of %s, which is no unit" % unit)   # the receipts outlive a militia
	for id: String in state.army_tasks:
		for unit: String in (state.army_tasks[id] as ArmyTask).units:
			__want(out, state.army_roster.has(unit), "task %s is of %s, which is no unit" % [id, unit])


## A unit may keep the seat of a town that fell this day: the next march clears it (ArmyGround.reconcile).
static func __seats(repo: DataRepository, state: GameState, out: Array[String]) -> void:
	var sits := {}
	for town: String in state.town_seat:
		var code: String = state.town_seat[town]
		var row := Units.row(repo, code, state)
		__want(out, repo.burgs.has(town) and row != null, "%s has the seat of %s" % [code, town])
		__want(out, not sits.has(code), "%s has the seats of %s and %s" % [code, sits.get(code), town])
		sits[code] = town
		if state.regiments.has(code) and Regiment.militia_town_of(state, code) == "":   # a militia stands beside a point that is taken
			__want(out, MapCoords.within_m(Units.at_m(repo, state, code), MapManors.town_point_m(repo, town), int(CampSlots.town_reach_m(repo, town))),
				"%s has the seat of %s and stands %d m off it" % [code, town, Vector2(Units.at_m(repo, state, code) - MapManors.town_point_m(repo, town)).length()])


## A faction stands at a stage there is, no higher than its cap unless it is in arms, and its members are people of the realm.
static func __factions(repo: DataRepository, state: GameState, out: Array[String]) -> void:
	for id: String in state.factions:
		var f := state.factions[id]
		var stage: FactionStage = repo.faction_stages.get(f.stage)
		__want(out, repo.factions.has(id) and stage != null, "faction %s stands at %s" % [id, f.stage])
		if stage != null and repo.factions.has(id):
			__want(out, stage.rank <= repo.factions[id].stage_cap or (state.revolt != null and state.revolt.faction == id), "faction %s stands at %s, past its cap" % [id, f.stage])
		for who: String in f.members:
			var goes := f.members[who].commitment
			__want(out, state.characters.has(who) and goes >= 0 and goes <= 100, "%s stands in faction %s with commitment %d" % [who, id, goes])


## The rebel realm holds land and regiments only by a revolt that is not won. Its land is that of the houses
## in arms, its regiments are foes of its host or a militia of its towns, and the rebels are not at court.
static func __revolt(repo: DataRepository, state: GameState, out: Array[String]) -> void:
	var realm := repo.resolve_realm("rebel_realm")
	var land := repo.provinces.keys().filter(func(p: String) -> bool: return MapOwnership.owner_of(repo, state, p) == realm)
	var units := state.army_roster.keys().filter(func(c: String) -> bool: return (state.army_roster[c] as Unit).kingdom_code == realm)
	var revolt := state.revolt
	if revolt == null:
		__want(out, land.is_empty() and units.is_empty(), "there is no revolt, and the rebels hold %s and %s" % [land, units])
		return
	__want(out, revolt.realm == realm and state.factions.has(revolt.faction), "the revolt of %s is under %s" % [revolt.faction, revolt.realm])
	__want(out, revolt.is_open() == (revolt.ended_day == 0), "the revolt ended on day %d as '%s'" % [revolt.ended_day, revolt.verdict])
	__want(out, revolt.is_open() or revolt.verdict == Revolt.LOST or land.is_empty(), "the revolt is over (%s), and the rebels hold %s" % [revolt.verdict, land])
	for code: String in units:
		__want(out, state.foes.has(code) and (HostMind.parent_of(state, state.foes[code].host) == revolt.host or __is_militia(code)), "%s is the rebels' and of no host of theirs" % code)
	if not revolt.is_open():
		return
	__want(out, state.ai_hosts.has(revolt.host), "the rebels are in arms without a host")
	__want(out, not revolt.houses.is_empty() and repo.burgs.has(revolt.seat), "a revolt of the houses %s, seated at '%s'" % [revolt.houses, revolt.seat])
	for who: String in state.factions[revolt.faction].members:
		__want(out, state.factions[revolt.faction].members[who].hidden or not FactionSystem.at_court(state, who), "%s is in arms, and at court" % who)


static func __groups(repo: DataRepository, state: GameState, out: Array[String]) -> void:
	var member_of := {}
	for id: String in state.army_groups:
		var members := state.army_groups[id].members
		__want(out, members.size() >= int(repo.bal("army_group_min_members")), "army %s has %d members" % [id, members.size()])
		for code in members:
			__want(out, state.regiments.has(code) and not member_of.has(code), "%s is in the armies %s and %s" % [code, member_of.get(code, "(none)"), id])
			member_of[code] = id


static func __supplies(repo: DataRepository, state: GameState, out: Array[String]) -> void:
	for town: String in state.town_stock:
		for pool: String in TownStock.POOLS:
			var units := state.town_stock[town].held(pool)
			__want(out, units >= 0, "%s has %d units of the %s's" % [town, units, pool])
	for code: String in state.supply_lines:
		var line: SupplyLine = state.supply_lines[code]
		__want(out, state.regiments.has(code), "a supply line to %s, no regiment of the crown's" % code)
		__want(out, repo.burgs.has(line.town), "a supply line from %s" % line.town)


## A battle that a day left has somebody on both sides.
static func __filled(_repo: DataRepository, state: GameState, out: Array[String]) -> void:
	for battle: Battle in state.battles:
		for side: String in Battle.SIDES:
			__want(out, not (battle.side(side).units as Array).is_empty(), "battle %s has nobody on the side %s" % [battle.id, side])


static func __sieges(repo: DataRepository, state: GameState, out: Array[String]) -> void:
	var besieged := {}
	for id: String in state.sieges:
		var siege: Siege = state.sieges[id]
		__want(out, repo.burgs.has(siege.town) and not besieged.has(siege.town), "sieges %s and %s are of %s" % [besieged.get(siege.town, "(none)"), id, siege.town])
		besieged[siege.town] = id
		for host: String in siege.hosts:
			var mind := HostMind.of(state, host)
			var in_siege := mind.siege_id if mind != null else ""
			__want(out, in_siege == id, "siege %s has the host %s, which is in '%s'" % [id, host, in_siege])
		for code: String in siege.units:
			__want(out, state.regiments.has(code), "siege %s has %s, no regiment of the crown's" % [id, code])
		__want(out, siege.integrity >= 0 and siege.integrity <= 1000, "siege %s has integrity %d" % [id, siege.integrity])


static func __riders(repo: DataRepository, state: GameState, out: Array[String]) -> void:
	var before := 0
	for courier in state.couriers:
		__want(out, courier.id > before and courier.id <= state.next_courier_id, "courier %s rides after %d" % [courier.id, before])
		before = courier.id
		__want(out, __is_place(repo, state, courier.target),
			"courier %s (%s) rides to %s" % [courier.id, courier.kind, courier.target])


## Whether a courier can be bound for `target`: a unit, the king, or a law's or a proposal's scope.
static func __is_place(repo: DataRepository, state: GameState, target: String) -> bool:
	if state.army_roster.has(target) or __is_militia(target):   # which may have stood down while the courier rode
		return true
	var name := target.get_slice(":", 1)
	match target.get_slice(":", 0) if ":" in target else "":
		"realm": return repo.kingdoms.has(name)
		"province": return repo.provinces.has(name)
		"town": return repo.burgs.has(name)
		"unit": return __is_place(repo, state, target.trim_prefix("unit:"))
	return target in ["", "king"]


static func __houses(_repo: DataRepository, state: GameState, out: Array[String]) -> void:
	for family: String in state.houses:
		var book := state.houses[family]
		__want(out, book.purse >= 0 and book.unpaid >= 0, "house %s has %d gold and %d unpaid" % [family, book.purse, book.unpaid])
	for code: String in state.unit_prize_gold:
		__want(out, int(state.unit_prize_gold[code]) >= 0, "%s has %s prize gold" % [code, state.unit_prize_gold[code]])


static func __loans(repo: DataRepository, state: GameState, out: Array[String]) -> void:
	var ids := {}
	var pledged := {}
	for loan in state.loans:
		var id := loan.id
		__want(out, not ids.has(id) and id < state.loan_next_id + 1, "loan %d is there twice or was never numbered" % id)
		ids[id] = true
		__want(out, loan.left >= 0 and CrownLoans.lender_kind(repo, state, loan.to) != "", "loan %d of %s has %d left" % [id, loan.to, loan.left])
		var security := str(loan.security.words())
		__want(out, not pledged.has(security), "loans %s and %d are on %s" % [pledged.get(security), id, security])
		pledged[security] = id


static func __manors(repo: DataRepository, state: GameState, out: Array[String]) -> void:
	for table: Dictionary in [state.manor_owner, state.manor_buildings, state.manor_focus, state.workshop_rate, state.idle_buildings, state.manor_province]:
		for cell: String in table:
			__want(out, MapManors.is_manor(repo, int(cell)), "%s is no manor" % cell)
	for work in state.manor_works:
		__want(out, MapManors.is_manor(repo, work.cell), "%d is no manor" % work.cell)
	for cell: String in state.manor_buildings:
		var seen := {}
		for building: String in state.manor_buildings[cell]:
			__want(out, repo.manor_buildings.has(building) and not seen.has(building), "manor %s has %s" % [cell, state.manor_buildings[cell]])
			seen[building] = true
	for province: String in state.province_road:
		__want(out, repo.provinces.has(province) and state.province_road[province] <= state.tick, "a road in %s since %d" % [province, state.province_road[province]])
	for cell: String in state.workshop_rate:
		__want(out, ManorBuildings.WORKSHOP in state.manor_buildings.get(cell, []), "manor %s has a workshop's rate and no workshop" % cell)
	var last := {}
	for line in state.manor_log:
		if line.kind == ChangeLog.OWNER:
			var cell := int(line.about)
			__want(out, line.from != line.to and last.get(cell, line.from) == line.from, "manor %d went from %s to %s, and was %s's" % [cell, line.from, line.to, last.get(cell)])
			last[cell] = line.to
	for cell: int in last:
		__want(out, MapManors.owner_of(repo, state, cell) == last[cell], "manor %d is %s's, and last went to %s" % [cell, MapManors.owner_of(repo, state, cell), last[cell]])


static func __court(repo: DataRepository, state: GameState, out: Array[String]) -> void:
	for seat: String in state.council:
		var who := String(state.council[seat])
		__want(out, who == "" or state.characters.has(who), "%s is %s, nobody known" % [seat, who])
	for flow: String in state.governors:
		__want(out, state.characters.has(state.governors[flow]) and repo.ledger_governance.has(flow), "%s is governed by %s" % [flow, state.governors[flow]])
	var tied := {}
	for tie in state.relationships:
		var two := "%s and %s" % [tie.from, tie.to]
		__want(out, state.characters.has(tie.from) and state.characters.has(tie.to), "a tie between %s" % two)
		__want(out, not tied.has(two), "two ties from one to the other: %s" % two)
		__want(out, not Msg.is_blank(tie.why()), "a tie without a reason: %s" % two)
		tied[two] = true
	if state.debate != null:
		var debate := state.debate
		__want(out, state.characters.has(debate.favours) and state.characters.has(debate.opposes) and debate.favours != debate.opposes,
			"a debate between %s and %s" % [debate.favours, debate.opposes])
		__want(out, debate.axis in AuthoredPerson.AXES and debate.since_day <= state.absolute_day(), "a debate over %s since day %d" % [debate.axis, debate.since_day])
	if state.inquiry != null:
		__want(out, state.characters.has(state.inquiry.who), "an inquiry into %s, nobody known" % state.inquiry.who)
		__want(out, state.inquiry.due_day >= state.absolute_day(), "a letter on %s that was due on day %d" % [state.inquiry.who, state.inquiry.due_day])


## Every figure is a number, and a pool is not below nothing.
static func __numbers(repo: DataRepository, state: GameState, out: Array[String]) -> void:
	for metric: String in state.metrics:
		var value := float(state.metrics[metric])
		__want(out, is_finite(value), "%s is %s" % [metric, value])
		if not metric in ["treasury", "lord_gold"] and not WorldLedger.in_points(repo, metric):
			__in_bounds(repo, metric, value, out)


## What is counted in points is within 0 and 100 as a month begins: TickEngine cuts it at the month's end,
## not at each change, so an order or an answer of the new month's first day may carry it past them.
static func __points(repo: DataRepository, state: GameState, out: Array[String]) -> void:
	for metric: String in state.metrics:
		if state.day == 1 and WorldLedger.in_points(repo, metric):
			__in_bounds(repo, metric, float(state.metrics[metric]), out)


static func __in_bounds(repo: DataRepository, metric: String, value: float, out: Array[String]) -> void:
	var row := WorldField.schema_for(repo, "metrics." + metric)
	__want(out, row == null or (value >= row.lowest and value <= row.highest),
		"%s is %s, outside %s to %s" % [metric, value, row.lowest if row != null else 0.0, row.highest if row != null else 0.0])
