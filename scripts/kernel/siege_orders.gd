class_name SiegeOrders
extends RefCounted
## What the king tells the commander of his own siege: how to divide the men (SIEGE_PLAN) and to storm
## the town (SIEGE_ASSAULT). Each has a refusal that says why, and is asked again on the day it reaches
## the camp, since the siege goes on while the courier rides.


## The crown's siege of `town` with a unit of its own at the town, null for none.
static func of(repo: DataRepository, state: GameState, town: String) -> Siege:
	var id := Siege.of_town(state, town)
	if id == "" or state.sieges[id].attacker != repo.resolve_realm("player_realm") or not SiegeSystem.record_active(repo, state, id):
		return null
	return state.sieges[id]


## The unit whose commander leads the siege, whom its orders reach: of those stationed at the town the
## one with the most fit men, ties in code order. "" for no siege.
static func commander(repo: DataRepository, state: GameState, town: String) -> String:
	var lead := ""
	var most := 0
	for code: String in SiegeGround.stationed(repo, state, Siege.of_town(state, town)):
		var men := ArmySystem.fit_count(repo, state, code)
		if men > most:
			lead = code
			most = men
	return lead


## Why `alloc` (tactic -> men) cannot be the men's division before `town` now; Msg.ok() when it can.
static func plan_refusal(repo: DataRepository, state: GameState, town: String, alloc: Dictionary) -> Dictionary:
	if of(repo, state, town) == null:
		return Msg.make("order.refused.siege_none", {"town": town})
	if alloc.has(SiegeTactics.MINE):
		return Msg.make("order.refused.not_built", {"action": SiegeTactics.word(SiegeTactics.MINE)})
	var why: Variant = SiegeTactics.refusal(alloc, SiegeTactics.pool(repo, state, Siege.of_town(state, town)))
	return Msg.ok() if Msg.is_blank(why) else why as Dictionary


## Why the town cannot be ordered stormed now; Msg.ok() when it can.
static func assault_refusal(repo: DataRepository, state: GameState, town: String) -> Dictionary:
	var rec := of(repo, state, town)
	if rec == null:
		return Msg.make("order.refused.siege_none", {"town": town})
	if rec.assault_due or rec.assault:
		return Msg.make("order.refused.siege_storm_ordered", {"town": town})
	if not SiegeStorm.possible(repo, state, rec):
		return Msg.make("order.refused.siege_no_way_in", {"town": town})
	return Msg.ok()


## The division reaches `code` before `town` by courier `courier`: it stands from today, cut to the men
## there are now. Msg.ok(), or why it does not.
static func take_plan(repo: DataRepository, state: GameState, town: String, code: String, alloc: Dictionary, courier: int) -> Dictionary:
	var rec := of(repo, state, town)
	if rec == null or not code in rec.units:
		return Msg.make("order.refused.siege_none", {"town": town})
	var id := Siege.of_town(state, town)
	var plan := SiegeTactics.whole(alloc)
	SiegeTactics.cut(plan, SiegeTactics.pool(repo, state, id))
	rec = Siege.edit_of(state, id)
	rec.set_plan(plan)
	rec.set_plan_order(courier)
	return Msg.ok()


## The order to storm reaches `code` before `town`: the storm is owed, and goes in with tomorrow's
## battles. Msg.ok(), or why it does not.
static func take_assault(repo: DataRepository, state: GameState, town: String, code: String) -> Dictionary:
	var why := assault_refusal(repo, state, town)
	if not Msg.is_ok(why):
		return why
	if not code in Siege.at_town(state, town).units:
		return Msg.make("order.refused.siege_none", {"town": town})
	Siege.edit_of(state, Siege.of_town(state, town)).owe_assault(true)
	return Msg.ok()
