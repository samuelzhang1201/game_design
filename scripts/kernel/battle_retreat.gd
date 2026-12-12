class_name BattleRetreat
extends RefCounted
## How battles end for a side: a rout, a withdrawal or a retreat, the exits
## and the fall-back march, a call-off, and the battle's end (spec
## 2026-10-07-enemy-ai-and-battle §4.4).

## A host's homeward intent initiates a real retreat, never contact immunity.
static func homeward(state: GameState, code: String) -> bool:
	var host := String((state.foes.get(code, {}) as Dictionary).get("host", ""))
	return host != "" and state.ai_hosts.has(host) \
		and String((state.ai_hosts[host] as Dictionary).get("mode", "")) in EnemyAi.HOMEWARD


## Turning home requests withdrawal while leaving the army exposed in contact.
static func withdraw_homeward(_repo: DataRepository, state: GameState, _events: Array) -> void:
	for battle: Dictionary in state.battles:
		for side: String in BattleSystem.SIDES:
			if (battle[side] as Array).any(func(code: String) -> bool: return homeward(state, code)):
				if not battle.has("actions"):
					battle["actions"] = {}
				battle["actions"][side] = {"kind": "retreat", "reason": Msg.make("battle.reason.host_withdraws")}


static func mark_rout(repo: DataRepository, state: GameState, battle: Dictionary, side: String) -> void:
	battle["routed_side"] = side
	for code: String in battle[side]:
		Units.record(state, code)["withdrawal_cause"] = "rout"
	if not battle.has("actions"):
		battle["actions"] = {}
	battle["actions"][side] = {"kind": "retreat", "reason": Msg.make("battle.reason.collapse")}
	for code: String in battle[side]:
		start_retreat(repo, state, code, battle)


static func stop_withdrawal(state: GameState, code: String) -> void:
	var entry := Units.record(state, code)
	if not bool(entry.get("battle_retreat", false)):
		return
	entry.erase("battle_retreat")
	entry.erase("withdrawal_cause")
	entry.erase("disengaging")
	entry.erase("departure")
	BattleContacts.halt(state, code)


static func may_withdraw(state: GameState, code: String) -> bool:
	var battle := BattleSystem.battle_of(state, code)
	return battle.is_empty() or bool(Units.record(state, code).get("battle_retreat", false))


static func separated(repo: DataRepository, state: GameState, code: String, enemies: Array) -> bool:
	var reach := int(repo.bal("battle_contact_km") * 1000)
	var battle := BattleSystem.battle_of(state, code)
	var rows: Array = battle.get("groups", {}).get(code, [])
	var own := BattleGroups.piece(repo, state, code)
	for enemy: String in enemies:
		if Units.within(Units.at_m(repo, state, code), Units.at_m(repo, state, enemy), reach):
			return false
		var others: Array = battle.get("groups", {}).get(enemy, [])
		var theirs := BattleGroups.piece(repo, state, enemy)
		if own.ok and theirs.ok and BattleGroupGeometry.apart(rows, int(own.radius_m), others, int(theirs.radius_m), reach):
			continue    # every row of the two stands beyond the reach
		for row: Dictionary in rows:
			for other: Dictionary in others:
				if BattleGroups.in_reach(repo, state, code, row, enemy, other, reach): return false
	return true


static func start_retreat(repo: DataRepository, state: GameState, code: String, battle: Dictionary) -> bool:
	var entry := Units.record(state, code)
	if TownMilitia.town_of(state, code) != "":
		# a militia never marches: beaten, it breaks up into its town (player siege spec §5)
		TownMilitia.disperse(repo, state, code)
		entry["withdrawal_reason"] = Msg.make("battle.reason.militia_breaks")
		return false
	if bool(entry.get("battle_retreat", false)):
		return true if String(entry.get("order", "")) == ArmySystem.ORDER_MARCH else fall_back(repo, state, code, battle)
	if String(entry.get("order", "")) != ArmySystem.ORDER_MARCH and not fall_back(repo, state, code, battle):
		return false
	entry["battle_retreat"] = true
	entry["disengaging"] = 1
	var loss := int(repo.bal("battle_retreat_morale_loss"))
	entry["morale"] = maxi(0, int(entry.get("morale", 0)) - loss)
	@warning_ignore("integer_division")
	var abandoned := int(entry.get("supplies", 0)) * int(repo.bal("battle_retreat_supply_loss_permille")) / 1000
	entry["supplies"] = int(entry.get("supplies", 0)) - abandoned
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


## Why a regiment leaves the battle after today's round, "" when it stays:
## "ordered" (a march order reached it), "broken" (no fit man left), "rout"
## (its side broke), "evade" (its stance leaves on contact), "retreat" (its
## side's odds below its stance's retreat_odds_permille).
static func exit_why(repo: DataRepository, state: GameState, code: String, side: String, rout: String,
		side_odds: int) -> String:
	var e := Units.record(state, code)
	if String(e.get("order", "")) == ArmySystem.ORDER_MARCH \
			and CampSystem.can_march(state, code, state.absolute_day()):
		return "ordered"
	if ArmySystem.fit_count(repo, state, code) <= 0:
		return "broken"
	if rout == ("attacker" if side == "att" else "defender"):
		return "rout"
	var row := BattleSystem.stance_row(repo, BattleSystem.stance_of(state, code))
	if bool(row.get("retreats_on_contact", false)):
		return "evade"
	if side_odds < int(row.get("retreat_odds_permille", 0)):
		return "retreat"
	return ""


## Withdrawals keep membership until actual separation; a rout ends combat.
static func exits(repo: DataRepository, state: GameState, b: Dictionary, rout: String, odds: int) -> Array:
	var left: Array = []
	for side: String in BattleSystem.SIDES:
		var keep: Array = []
		var codes: Array = b[side].duplicate()
		codes.sort()
		var other := "def" if side == "att" else "att"
		for code: String in codes:
			# A unit still standing off was not in the round: its odds and rout are not its own.
			var out_of_round := not Msg.is_blank(BattleDeployment.standing_off(repo, state, b, code))
			var why := exit_why(repo, state, code, side, "none" if out_of_round else rout,
				1000 if out_of_round else (odds if side == "att" else 1000 - odds))
			if TownMilitia.town_of(state, code) != "" \
					and (why != "" or BattleRounds.unit_action(repo, state, b, code)["kind"] == "retreat"):
				# a militia leaves no other way: it breaks up where it stands (player siege spec §5)
				TownMilitia.disperse(repo, state, code)
				why = "broken"
			elif why in ["ordered", "evade", "retreat"] or BattleRounds.unit_action(repo, state, b, code)["kind"] == "retreat":
				var entry := Units.record(state, code)
				if not entry.has("withdrawal_cause"):
					entry["withdrawal_cause"] = "withdrawn" if homeward(state, code) else (why if why in ["ordered", "evade", "retreat"] else "retreat")
				start_retreat(repo, state, code, b)
				if not separated(repo, state, code, b[other]):
					keep.append(code)
					continue
				why = String(Units.record(state, code).get("withdrawal_cause", "withdrawn"))
			elif why == "rout":
				mark_rout(repo, state, b, side)
				if not separated(repo, state, code, b[other]):
					keep.append(code)
					continue
			if why == "":
				keep.append(code)
			else:
				Units.record(state, code).erase("battle_retreat")
				Units.record(state, code).erase("withdrawal_cause")
				BattleReport.leave(state, b, code)
				left.append({"code": code, "side": side, "why": why})
		b[side] = keep
	return left


## March a regiment for the nearest town its own kingdom holds (MapOwnership)
## that lies beyond battle_contact_km of the battle's place (ties to the
## earlier town code); it halts where it is when there is none.
static func fall_back(repo: DataRepository, state: GameState, code: String, b: Dictionary) -> bool:
	var e := Units.record(state, code)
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
		e["withdrawal_reason"] = Msg.make("battle.reason.no_safe_destination")
		return false
	CampSystem.ensure_legacy(repo, state, code)
	CampSystem.request_departure(state, code, state.absolute_day(), true)
	ArmyRoute.aim_entry(repo, e, best_m, ArmyRoute.is_naval(repo, state, code))
	if not ArmySystem.is_foe(state, code) and CampSystem.can_march(state, code, state.absolute_day()):
		# a unit of the crown's leaves its camp and, holding a seat, empties it
		# (refilled from the camp; spec 2026-10-07-army-split-and-ground §4.4)
		ArmyGround.leave(repo, state, code)
	return true


## A regiment leaves a place it can no longer hold (a town that fell,
## SiegeSystem.capture): it marches for the nearest town of its own kingdom
## beyond battle_contact_km of `place_m`, as a column falling back from a
## battle does (`disengaging` until its march ends; it halts and pauses with
## nowhere to go).
static func march_out(repo: DataRepository, state: GameState, code: String, place_m: Vector2i) -> void:
	if Units.record(state, code).is_empty():
		return
	fall_back(repo, state, code, {"place_x_m": place_m.x, "place_y_m": place_m.y})
	Units.record(state, code)["disengaging"] = 1


## Takes battle `id` off the field with a terminal report (SiegeSystem.capture:
## the town it was fought for fell under it); its regiments stay where they
## stand, halted.
static func call_off(state: GameState, id: int, repo: DataRepository = null, victorious_side := "") -> Dictionary:
	var battle := BattleSystem.battle_by_id(state, id)
	if battle.is_empty(): return {}
	var events: Array = []
	BattleSystem.close(repo, state, battle, "town_fallen" if victorious_side != "" else "called_off", events, [], victorious_side)
	state.battles = state.battles.filter(func(b: Dictionary) -> bool: return int(b["id"]) != id)
	return events[0]
