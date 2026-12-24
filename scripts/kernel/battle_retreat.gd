class_name BattleRetreat
extends RefCounted
## How battles end for a side: a rout, a withdrawal or a retreat, the exits
## and the fall-back march, a call-off, and the battle's end.

## The ways out of a battle after which a unit is let go for a while (BattleBreak.let_go), as is
## whoever leaves with a foe still in contact and whoever leaves a town, whose reach is wider than
## a unit's.
const FLED: Array[String] = ["rout", "retreat", "evade"]


## A host's homeward intent initiates a real retreat, never contact immunity.
static func homeward(state: GameState, code: String) -> bool:
	var foe: Regiment = state.foes.get(code)
	var host := foe.host if foe != null else ""
	return host != "" and state.ai_hosts.has(host) \
		and state.ai_hosts[host].mode in EnemyAi.HOMEWARD


## Turning home requests withdrawal while leaving the army exposed in contact.
static func withdraw_homeward(_repo: DataRepository, state: GameState, _events: Array) -> void:
	for battle: Dictionary in BattleSystem.edit_all(state):
		for side: String in BattleSystem.SIDES:
			if (battle[side] as Array).any(func(code: String) -> bool: return homeward(state, code)):
				if not battle.has("actions"):
					battle["actions"] = {}
				battle["actions"][side] = {"kind": "retreat", "reason": Msg.make("battle.reason.host_withdraws")}


static func mark_rout(repo: DataRepository, state: GameState, battle: Dictionary, side: String) -> void:
	battle["routed_side"] = side
	for code: String in battle[side]:
		var entry := Regiment.edit_of(state, code)
		if entry != null:
			entry.tie_part().withdrawal_cause = "rout"
	if not battle.has("actions"):
		battle["actions"] = {}
	battle["actions"][side] = {"kind": "retreat", "reason": Msg.make("battle.reason.collapse")}
	for code: String in battle[side]:
		start_retreat(repo, state, code, battle)


static func stop_withdrawal(state: GameState, code: String) -> void:
	var entry := Units.record(state, code)
	if entry == null:
		return
	if entry.tie_read().holds("withdrawal_cause"):
		entry = Regiment.edit_of(state, code)
		entry.tie_part().unset("withdrawal_cause")
	if not entry.tie_read().battle_retreat:
		return
	entry = Regiment.edit_of(state, code)
	entry.tie_part().unset("battle_retreat")
	entry.tie_part().unset("disengaging")
	if entry.march != null:
		entry.march.unset("departure")
	BattleContacts.halt(state, code)


static func may_withdraw(state: GameState, code: String) -> bool:
	var battle := BattleSystem.battle_of(state, code)
	return battle.is_empty() or Units.record(state, code).tie_read().battle_retreat


static func separated(repo: DataRepository, state: GameState, code: String, enemies: Array) -> bool:
	var reach := int(repo.bal("battle_contact_km") * 1000)
	return not enemies.any(func(enemy: String) -> bool:
		return Units.within(Units.at_m(repo, state, code), Units.at_m(repo, state, enemy), reach))


static func start_retreat(repo: DataRepository, state: GameState, code: String, battle: Dictionary) -> bool:
	var entry := Units.record(state, code)
	if TownMilitia.town_of(state, code) != "":
		# a militia never marches: beaten, it breaks up into its town
		TownMilitia.disperse(repo, state, code)
		var broken_up := Regiment.edit_of(state, code)
		if broken_up != null:
			broken_up.tie_part().withdrawal_reason = Msg.make("battle.reason.militia_breaks")
		return false
	if entry.tie_read().battle_retreat:
		return true if entry.order == ArmySystem.ORDER_MARCH else fall_back(repo, state, code, battle)
	if entry.order != ArmySystem.ORDER_MARCH and not fall_back(repo, state, code, battle):
		return false
	entry = Regiment.edit_of(state, code)
	entry.tie_part().battle_retreat = true
	entry.tie_part().disengaging = 1
	var loss := int(repo.bal("battle_retreat_morale_loss"))
	entry.morale = maxi(0, entry.morale - loss)
	@warning_ignore("integer_division")
	var abandoned := entry.supplies * int(repo.bal("battle_retreat_supply_loss_permille")) / 1000
	entry.supplies = entry.supplies - abandoned
	if abandoned > 0:
		if not battle.has("abandoned_supplies"):
			battle["abandoned_supplies"] = {}
		var at := Units.at_m(repo, state, code)
		var source := "withdrawal:%d:%s:%d" % [int(battle.id), code, state.absolute_day()]
		battle.abandoned_supplies[source] = {"unit": code, "side": BattleRules.side_of(battle, code),
			"x_m": at.x, "y_m": at.y, "amount": abandoned,
			"reason": Msg.make("battle.reason.food_abandoned")}
	if not battle.has("withdrawal_costs"):
		battle["withdrawal_costs"] = []
	battle["withdrawal_costs"].append({"code": code, "morale": -loss, "supplies": -abandoned,
		"reason": Msg.make("battle.reason.rear_guard")})
	return true


## Why a regiment leaves the battle, "" when it stays: "broken" (no fit man left), "ordered" (a
## march order reached it), "evade" (its stance leaves on contact), "retreat" (the odds of its own
## fight, `odds` per mille, below its stance's retreat_odds_permille). A unit or a side that broke
## is on its way out already (BattleBreak, mark_rout).
static func exit_why(repo: DataRepository, state: GameState, code: String, odds: int) -> String:
	var e := Units.record(state, code)
	if ArmySystem.fit_count(repo, state, code) <= 0:
		return "broken"
	if e.order == ArmySystem.ORDER_MARCH \
			and CampSystem.can_march(state, code, state.absolute_day()):
		return "ordered"
	var row := BattleSystem.stance_row(repo, BattleSystem.stance_of(state, code))
	if bool(row.get("retreats_on_contact", false)):
		return "evade"
	if odds < int(row.get("retreat_odds_permille", 0)):
		return "retreat"
	return ""


## Whether a withdrawing unit's march is over where it was bound: at its refuge, or halted before a
## unit of its own that camps there and is not itself on the road. Its own is one of its side in the
## war or of its realm: a raider's regiment in its peacetime quarters is no foe of the crown's.
static func at_refuge(repo: DataRepository, state: GameState, code: String) -> bool:
	var entry := Units.record(state, code)
	if not entry.tie_read().battle_retreat or entry.order == ArmySystem.ORDER_MARCH:
		return false
	var before := entry.march_read().halted_by
	if before != "":
		var ahead := Units.record(state, before)
		return (ArmySystem.is_foe(state, before) == ArmySystem.is_foe(state, code) \
				or ArmySystem.realm_of(repo, before, state) == ArmySystem.realm_of(repo, code, state)) \
			and (ahead == null or (ahead.order != ArmySystem.ORDER_MARCH and not ahead.tie_read().battle_retreat))
	return entry.x_m == entry.dest_x_m and entry.y_m == entry.dest_y_m


## The units that leave today. A withdrawing one keeps its membership until it is actually apart
## from the foe or has come to its refuge, where the pursuit stops and it camps. A broken one with
## nowhere to run is out of the battle where it stands. `odds`: code -> the odds it fought its
## round at; one that fought none has no odds to run from. `broke` marks one that broke here: the
## day it broke has told so (BattleSystem's `break` event).
static func exits(repo: DataRepository, state: GameState, b: Dictionary, odds := {}) -> Array:
	var left: Array = []
	for side: String in BattleSystem.SIDES:
		var keep: Array = []
		var codes: Array = b[side].duplicate()
		codes.sort()
		var other := "def" if side == "att" else "att"
		for code: String in codes:
			var why := exit_why(repo, state, code, int(odds.get(code, 1000)))
			var broken: bool = b.get("broken", {}).has(code)
			var ordered_off: bool = broken or BattleRounds.unit_action(repo, state, b, code)["kind"] == "retreat"
			if TownMilitia.town_of(state, code) != "" and (why != "" or ordered_off):
				# a militia leaves no other way: it breaks up where it stands
				TownMilitia.disperse(repo, state, code)
				why = "broken"
			elif why in ["ordered", "evade", "retreat"] or (why == "" and ordered_off):
				if not Units.record(state, code).tie_read().holds("withdrawal_cause"):
					Regiment.edit_of(state, code).tie_part().withdrawal_cause = "rout" if broken else ("withdrawn" if homeward(state, code) else (why if why != "" else "retreat"))
				if at_refuge(repo, state, code):
					ArmyGround.settle(repo, state, code, Units.at_m(repo, state, code))
				elif (start_retreat(repo, state, code, b) or not broken) and not separated(repo, state, code, b[other]):
					keep.append(code)
					continue
				var now := Units.record(state, code)
				why = now.tie_read().withdrawal_cause if now != null and now.tie_read().holds("withdrawal_cause") else "withdrawn"
			if why == "":
				keep.append(code)
			else:
				var gone := Regiment.edit_of(state, code)
				if gone != null and gone.tie != null:
					gone.tie.unset("battle_retreat")
					gone.tie.unset("withdrawal_cause")
				if ArmySystem.fit_count(repo, state, code) > 0 and (why in FLED or String(b.get("town", "")) != "" \
						or not separated(repo, state, code, b[other])):
					BattleBreak.let_go(repo, state, code, b[other])
				BattleLines.release(b, code)
				BattleReport.leave(state, b, code)
				var row := {"code": code, "side": side, "why": why}
				if broken:
					row["broke"] = true
				left.append(row)
		b[side] = keep
	return left


## March a regiment for the nearest town its own kingdom holds (MapOwnership)
## that lies beyond battle_contact_km of the battle's place (ties to the
## earlier town code), round the foes who hold their ground (BattleWayRound); it
## halts where it is when there is none.
static func fall_back(repo: DataRepository, state: GameState, code: String, b: Dictionary) -> bool:
	var kingdom := String(Units.row(repo, code, state).get("kingdom_code", ""))
	var place := Vector2i(int(b["place_x_m"]), int(b["place_y_m"]))
	var reach := int(round(repo.bal("battle_contact_km") * 1000.0))
	var here := Units.at_m(repo, state, code)
	# Towns nearest first (ties: the town code), a way to each looked for only until one is found:
	# searching a way to every town of the kingdom was most of a round with many units leaving.
	var options: Array = []   # [squared distance, town, its place in metres]
	for t: Variant in repo.burgs:
		var town := String(t)
		var bu: Dictionary = repo.burgs[town]
		if MapOwnership.owner_of(repo, state, String(bu.get("province_code", ""))) != kingdom:
			continue
		var m := ArmyRoute.pack_to_metres(repo, Vector2(float(bu["x"]), float(bu["y"])))
		if Units.within(place, m, reach):
			continue
		var side := BattleRules.side_of(b, code)
		if side != "":
			var other := "def" if side == "att" else "att"
			if (b[other] as Array).any(func(enemy: String) -> bool: return Units.within(m, Units.at_m(repo, state, enemy), reach)):
				continue
		var dx := int(m.x) - int(here.x)
		var dy := int(m.y) - int(here.y)
		options.append([dx * dx + dy * dy, town, m])
	options.sort_custom(func(p: Array, q: Array) -> bool:
		return int(p[0]) < int(q[0]) if int(p[0]) != int(q[0]) else String(p[1]) < String(q[1]))
	var best := ""
	var best_m := Vector2i.ZERO
	var grid := MarchPath.of_pack(repo)
	for option: Array in options:
		var m: Vector2i = option[2]
		if grid != null and not grid.clear(here, m, [grid.cell_of(here), grid.cell_of(m)]):
			var start := grid.nearest_open(grid.cell_of(here))
			var goal := grid.nearest_open(grid.cell_of(m))
			if start.x < 0 or goal.x < 0 or grid._cells(start, goal).is_empty():
				continue
		best = String(option[1])
		best_m = m
		break
	if best == "":
		var stuck := Regiment.edit_of(state, code)
		if stuck != null:
			stuck.tie_part().withdrawal_reason = Msg.make("battle.reason.no_safe_destination")
		return false
	CampSystem.ensure_legacy(repo, state, code)
	CampSystem.request_departure(state, code, state.absolute_day(), true)
	ArmyRoute.aim_entry(repo, Regiment.edit_of(state, code), best_m, ArmyRoute.is_naval(repo, state, code), BattleWayRound.waypoints(repo, state, b, code, best_m))
	if not ArmySystem.is_foe(state, code) and CampSystem.can_march(state, code, state.absolute_day()):
		# a unit of the crown's leaves its camp and, holding a seat, empties it
		ArmyGround.leave(repo, state, code)
	return true


## A regiment leaves a place it can no longer hold (a town that fell,
## SiegeSystem.capture): it marches for the nearest town of its own kingdom
## beyond battle_contact_km of `place_m`, as a column falling back from a
## battle does (`disengaging` until its march ends; it halts and pauses with
## nowhere to go).
static func march_out(repo: DataRepository, state: GameState, code: String, place_m: Vector2i) -> void:
	if Units.record(state, code) == null:
		return
	fall_back(repo, state, code, {"place_x_m": place_m.x, "place_y_m": place_m.y})
	Regiment.edit_of(state, code).tie_part().disengaging = 1


## Takes battle `id` off the field with a terminal report (SiegeSystem.capture:
## the town it was fought for fell under it); its regiments stay where they
## stand, halted.
static func call_off(state: GameState, id: int, repo: DataRepository = null, victorious_side := "") -> Dictionary:
	var battle := BattleSystem.edit_by_id(state, id)
	if battle.is_empty(): return {}
	var events: Array = []
	BattleSystem.close(repo, state, battle, "town_fallen" if victorious_side != "" else "called_off", events, [], victorious_side)
	state.battles = state.battles.filter(func(b: Dictionary) -> bool: return int(b["id"]) != id)
	return events[0]
