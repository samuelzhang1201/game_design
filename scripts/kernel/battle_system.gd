class_name BattleSystem
extends RefCounted
## One saved RNG draw per fight of a round, whole-number losses through the atomic
## personnel writer, and actual route separation for a withdrawing unit. The
## arithmetic is BattleRounds and BattlePairs, who fights whom BattleEngagement, what
## decides a battle BattleBreak, how battles begin BattleContacts, how a side leaves
## BattleRetreat.


## --- A battle's life --------------------------------------
##
## A battle is a Dictionary in GameState.battles: {id (from foe_next_id), att,
## def (regiment codes, in the order they came), start_day (absolute),
## rounds (fought so far), place_x_m, place_y_m (whole metres), town ("" in
## the open)}. Hostility is the player's regiments against GameState.foes.
## A day (TickEngine; settle_day for a test) goes: contacts as the columns
## walk, then a round for every battle in id order, then who leaves
## and which battles are over; last, the stances couriers delivered today take
## hold, so a stance landing on day N fights from day N+1. Every number is a
## whole number from data; the die is one saved GameState.rng draw a fight.

const SIDES := ["att", "def"]


## The stance a regiment fights in today (ArmySystem.STANCE_DEFAULT when its
## state names none — an old save's, or a foe's the AI never set).
static func stance_of(state: GameState, code: String) -> String:
	var r := Units.record(state, code)
	return r.stance if r != null and r.stance != "" else ArmySystem.STANCE_DEFAULT


## The battle stance of one of the CROWN's regiments in words, for its card
## and the folio: the battle_stances.csv label of today's stance, and a
## stance a courier has landed for tomorrow (`stance_next`) beside it
## ("Hold, Evade from tomorrow"); "" for a foe or a regiment with no state —
## a foe's stance is not the crown's to read.
static func stance_words(repo: DataRepository, state: GameState, code: String) -> Variant:
	if state == null or not state.regiments.has(code):
		return ""
	var now: Variant = DataRepository.authored(stance_row(repo, stance_of(state, code)), "label")
	var e: Regiment = state.regiments[code]
	if e.stance_next == "" or e.stance_next == stance_of(state, code):
		return now
	var next := e.stance_next
	return Msg.make("battle.stance_next", {"stance_now": now, "stance_next": DataRepository.authored(stance_row(repo, next), "label")})


## A stance's name as its mirrored cell (a message); the code of one the table lacks.
static func stance_label(repo: DataRepository, stance: String) -> Variant:
	var row: Dictionary = repo.battle_stances.get(stance, {})
	return DataRepository.authored(row, "label") if not row.is_empty() else stance


## A stance's row of data/battle/battle_stances.csv; the default stance's for an
## unknown name.
static func stance_row(repo: DataRepository, stance: String) -> Dictionary:
	return repo.battle_stances.get(stance, repo.battle_stances.get(ArmySystem.STANCE_DEFAULT, {}))


## The battle `code` fights in, null when none.
static func battle_of(state: GameState, code: String) -> Battle:
	for b: Battle in state.battles:
		if code in b.att or code in b.def:
			return b
	return null


## The id a (possibly merged-away) battle id stands for (BattleMerge aliases, chains too).
static func canonical(state: GameState, id: int) -> int:
	var hops := 0
	while state.battle_aliases.has(str(id)) and hops < 64:
		id = int(state.battle_aliases[str(id)])
		hops += 1
	return id


## The battle with this id (an alias resolves to its survivor), null when none.
static func battle_by_id(state: GameState, id: int) -> Battle:
	var i := __index_of(state, id)
	return state.battles[i] if i >= 0 else null


## The battle a caller is about to write, null when none. A writer takes it here or from edit_all;
## a reader takes battle_of or battle_by_id. Its change key has moved already.
static func edit_by_id(state: GameState, id: int) -> Battle:
	var i := __index_of(state, id)
	return __edit_at(state, i) if i >= 0 else null


## Every battle, in their order, for a caller that writes them.
static func edit_all(state: GameState) -> Array[Battle]:
	for i: int in state.battles.size():
		__edit_at(state, i)
	return state.battles


static func __index_of(state: GameState, id: int) -> int:
	id = canonical(state, id)
	for i: int in state.battles.size():
		if state.battles[i].id == id:
			return i
	return -1


static func __edit_at(state: GameState, i: int) -> Battle:
	var battle := StateRecord.edit_at(state.battles, i) as Battle
	battle.touch()
	return battle


## {town, place_x_m, place_y_m} of a battle, or of its record once it is over; {}
## when neither is left. For a day whose events carry no place (a join, a duel).
static func place_of(state: GameState, id: int) -> Dictionary:
	var battle := battle_by_id(state, id)
	if battle != null:
		return {} if battle.spot == null else {"town": battle.town,
			"place_x_m": battle.spot.place_x_m, "place_y_m": battle.spot.place_y_m}
	var record: Dictionary = state.battle_records.get(str(canonical(state, id)), {})
	if not record.has("place_x_m"):
		return {}
	return {"town": String(record.get("town", "")), "place_x_m": int(record["place_x_m"]), "place_y_m": int(record["place_y_m"])}


## One step of a battle, with what happened in it.
class Step:
	extends Progress

	var events: Array = []


	static func stopped(why: Variant) -> Step:
		var step := Step.new(Progress.FAILED)
		step.error = why
		return step


static func step_battle(repo: DataRepository, state: GameState, battle_id: int) -> Step:
	var events: Array = []
	var battle := edit_by_id(state, battle_id)
	if battle != null:
		if battle.pending_round.is_empty() and not battle.ground.cells_version > 0:
			var admission := MilitaryReorganization.reconcile(repo, state)
			if admission.status == "error":
				return Step.stopped(admission.error)
			if admission.status == "deferred":
				return Step.new()
			battle = edit_by_id(state, battle_id)
		var had_commanders := not battle.conduct.commanders.is_empty()
		var previous: Dictionary = battle.conduct.commanders.duplicate(true)
		var leadership := BattleCommand.update_battle(repo, state, battle)
		if leadership.has("error"):
			return Step.stopped(leadership["error"])
		var result := fight(repo, state, battle, events)
		if result.has("error"):
			if had_commanders:
				battle.conduct.commanders = previous
			else:
				battle.conduct.commanders = {}
			return Step.stopped(result["error"])
		if not bool(result["ended"]):
			BattleReport.note(battle, events)
		var out_of_it: Array = events.reduce(func(codes: Array, event: Dictionary) -> Array:
			return codes + event.get("left", []).map(func(row: Dictionary) -> String: return row["code"]), [])
		if bool(result["ended"]):
			state.battles = state.battles.filter(func(b: Battle) -> bool: return b.id != int(battle.id))
			out_of_it.append_array(battle.att + battle.def)
		ArmyGround.open_out(repo, state, out_of_it)
	var step := Step.new()
	step.events = events
	return step


static func finish_day(_repo: DataRepository, state: GameState) -> void:
	settle_stances(state)


## Non-interactive battle arithmetic helper. The game uses TickEngine's
## transaction and confirms all contacts before invoking step_battle.
static func settle_day(repo: DataRepository, state: GameState) -> Array:
	if not state.day_resolution.is_empty():
		return []  # an active daily transaction exclusively owns battle stepping
	var events := BattleContacts.prepare_day(repo, state)
	var order: Array = state.battles.map(func(b: Battle) -> int: return b.id)
	order.sort()
	for id: int in order:
		var result := step_battle(repo, state, id)
		if not result.is_ok():
			events.append({"kind": "error", "battle_id": id, "reason": result.error})
			return events
		events.append_array(result.events)
	finish_day(repo, state)
	return events


## A stance a courier delivered (`stance_next`) becomes the regiment's stance
## — at the end of the day's battles, so it fights from the next day.
static func settle_stances(state: GameState) -> void:
	for table: Dictionary in [state.regiments, state.foes]:
		for code: String in table:
			if (table[code] as Regiment).stance_next != "":
				var e := Regiment.edit_of(state, code)
				e.stance = e.stance_next
				e.unset("stance_next")


## A field's place in words, for the reasons and the report: the town's label, or what lies
## near the point.
static func place_label(repo: DataRepository, state: GameState, town: String, at: Vector2i) -> Variant:
	if town != "":
		return String((repo.burgs.get(town, {}) as Dictionary).get("label", town))
	return Intel.place_label(repo, state, ArmyRoute.metres_to_pack(repo, at))


## The place of an event of a battle, in words: it carries town, place_x_m and place_y_m.
static func event_place_label(repo: DataRepository, state: GameState, event: Dictionary) -> Variant:
	return place_label(repo, state, String(event.get("town", "")),
		Vector2i(int(event.get("place_x_m", 0)), int(event.get("place_y_m", 0))))


## One battle's day: who leaves, who breaks, then a round of every fight in it
## (BattleEngagement.pairs), each on a draw of its own, and what the round decides.
## Errors preserve the round and the daily cursor.
static func fight(repo: DataRepository, state: GameState, b: Battle, events: Array) -> Dictionary:
	for side: String in SIDES:
		for code: String in b.units(side):
			BattleReport.enroll(state, b, code, side)
	var today := state.absolute_day()
	if int(b.last_resolved_day) == today:
		return {"ended": false}
	if b.pending_round.is_empty():
		for side: String in SIDES:
			for code: String in b.units(side):
				BattleTaskSystem.note_interception(repo, state, b, code)
	for side: String in SIDES:
		b.units(side).assign((b.units(side) as Array).filter(func(c: String) -> bool: return Units.record(state, c) != null))
	var custody := settle_defeated_holders(repo, state, b)
	if custody.has("error"):
		return custody
	var left := BattleRetreat.exits(repo, state, b)
	if __emptied(repo, state, b, events, left):
		return {"ended": true}
	if b.pending_round.is_empty():
		__settle_breaks(repo, state, b, events)
		__settle_orders(repo, state, b)
		var pairs := BattleEngagement.pairs(repo, state, b)
		if pairs.is_empty():
			return {"ended": __day_without_a_fight(repo, state, b, left, events)}
		b.pending_round = __plan_round(repo, state, b, pairs)
	return __finish_round(repo, state, b, left, events)


## Closes a battle one of whose sides has nobody left in it. Whether it was closed.
static func __emptied(repo: DataRepository, state: GameState, b: Battle, events: Array, left: Array) -> bool:
	if not (b.att as Array).is_empty() and not (b.def as Array).is_empty():
		return false
	var why := "emptied"
	if b.flight.routed_side != "":
		why = "rout_attacker" if b.flight.routed_side == "att" else "rout_defender"
	close(repo, state, b, why, events, left)
	return true


## The units that break now (`routed`: by a fight of the day), and the side they lose the battle for.
## Those with men left to flee are the day's `break` event.
static func __settle_breaks(repo: DataRepository, state: GameState, b: Battle, events: Array, routed: Array[String] = []) -> void:
	var fled := BattleBreak.settle(repo, state, b, routed).filter(func(code: String) -> bool:
		return ArmySystem.fit_count(repo, state, code) > 0)
	if not fled.is_empty():
		events.append({"kind": "break", "battle_id": int(b.id), "codes": fled, "att": (b.att as Array).duplicate(),
			"def": (b.def as Array).duplicate(), "town": String(b.town), "place_x_m": int(b.spot.place_x_m), "place_y_m": int(b.spot.place_y_m)})
	if b.flight.routed_side != "":
		return
	var side := BattleBreak.loser(repo, state, b)
	if side != "":
		BattleRetreat.mark_rout(repo, state, b, side)


## The sides' orders as the day finds them: an attack the terms bar is a hold, and every unit of a
## side ordered off starts to leave.
static func __settle_orders(repo: DataRepository, state: GameState, b: Battle) -> void:
	for side: String in SIDES:
		var kind := BattleOrders.kind(b, side)
		if kind == "attack" and not "attack" in BattleRules.legal_actions(repo, state, int(b.id), side):
			b.conduct.actions[side] = {"kind": "hold", "reason": Msg.make("battle.reason.attack_barred")}
		elif kind == "retreat":
			for code: String in b.units(side):
				BattleRetreat.start_retreat(repo, state, code, b)


## A day in which nobody fights anybody. Whether the battle ended on it (__quiet_day_ends).
static func __day_without_a_fight(repo: DataRepository, state: GameState, b: Battle, left: Array, events: Array) -> bool:
	var today := state.absolute_day()
	var attacks := SIDES.any(func(side: String) -> bool: return (b.units(side) as Array).any(func(code: String) -> bool:
		return BattleRounds.unit_action(repo, state, b, code)["kind"] == "attack"))
	if __quiet_day_ends(repo, state, b, attacks and int(b.ground.deployed_day) == today, left, events):
		return true
	if not left.is_empty():
		events.append({"kind": "withdrawal", "battle_id": int(b.id), "day": today,
			"att": (b.att as Array).duplicate(), "def": (b.def as Array).duplicate(),
			"town": String(b.town), "place_x_m": int(b.spot.place_x_m),
			"place_y_m": int(b.spot.place_y_m), "left": left.duplicate(true)})
	b.last_resolved_day = today
	return false


## The round of `pairs`, drawn and priced before anybody loses a man: kept on the battle
## (`pending_round`) until its losses are written, so that a retry applies the same round.
static func __plan_round(repo: DataRepository, state: GameState, b: Battle, pairs: Array[Dictionary]) -> Dictionary:
	var n := int(b.rounds) + 1
	var resolved: Array[Dictionary] = []
	var tier := {"wounded_share_permille": 0, "unit_loss_permille": {}, "unit_morale": {}}
	var fighting := {"att": [], "def": []}
	var contexts := {}
	var actions := {}
	var costs: Array = []
	var charged: Array = []
	var fit := {}
	var flanked := BattleTacticUse.flanked(repo, b)
	for side: String in SIDES:
		for code: String in b.units(side):
			actions[code] = BattleRounds.unit_action(repo, state, b, code)
			fit[code] = ArmySystem.fit_count(repo, state, code)
	for pair: Dictionary in pairs:
		var row := BattlePairs.resolve(repo, pair, BattleEngagement.powers(repo, state, b, pair), state.rng.randi_range(0, 999), flanked)
		resolved.append(row)
		tier["wounded_share_permille"] = int(row["wounded_share_permille"])
		for code: String in BattlePairs.members(pair):
			var side := BattleRules.side_of(b, code)
			(fighting[side] as Array).append(code)
			if actions[code]["kind"] == "attack":
				costs.append({"code": code, "supplies": BattleRounds.attack_supply(repo, BattleRounds.bite_of(repo, state, code)),
					"reason": Msg.make("battle.reason.attack_supplies") if actions[code]["task_id"] == "" else actions[code]["reason"]})
			if not (row["loss_permille"] as Dictionary).has(code):
				tier["unit_loss_permille"][code] = 0
				tier["unit_morale"][code] = 0
				continue
			var context := BattleEngagement.context(repo, state, b, pair, code)
			if not contexts.has(side):
				contexts[side] = context
			@warning_ignore("integer_division")
			tier["unit_loss_permille"][code] = int(row["loss_permille"][code]) * int(context["loss_permille"]) / 1000
			tier["unit_morale"][code] = int(row["morale"][code])
			if BattleCharge.charging(repo, state, b, code, BattleEngagement.faced(pair, side)):
				charged.append(code)
	var verdict := BattlePairs.verdict(repo, resolved, fit)
	tier["tier"] = verdict["tier"]
	return {"day": state.absolute_day(), "round": n, "att": fighting["att"], "def": fighting["def"], "tier": tier,
		"att_power": __sum(resolved, "att_power"), "def_power": __sum(resolved, "def_power"),
		"odds": verdict["odds"], "roll": resolved[0]["roll"], "eff": verdict["eff"], "pairs": resolved,
		"contexts": contexts, "costs": costs, "charged": charged, "unit_actions": actions,
		"reason": Msg.make("army.personnel.battle_round", {"outcome": outcome_word(repo, String(tier["tier"])),
			"place": place_label(repo, state, b.town, b.at()), "day": n, "attacker_lower": __order_word(repo, String(contexts["att"]["kind"])),
			"defender_lower": __order_word(repo, String(contexts["def"]["kind"]))})}


static func __sum(rows: Array[Dictionary], key: String) -> int:
	return rows.reduce(func(total: int, row: Dictionary) -> int: return total + int(row[key]), 0)


## Writes the pending round's losses and what follows from them: who breaks, which side is beaten,
## who leaves, and the end of a battle that has had its `battle_max_rounds`.
static func __finish_round(repo: DataRepository, state: GameState, b: Battle, left: Array, events: Array) -> Dictionary:
	var pending: Dictionary = b.pending_round
	var n := int(b.rounds) + 1
	var stance := func(c: String) -> String: return stance_of(state, c)
	var results := BattleRounds.apply_round(repo, state, pending["att"], pending["def"], pending["tier"], pending["reason"], stance,
		"battle:%d:round:%d" % [int(b.id), n])
	if results.has("error"):
		return results
	settle_family_losses(repo, state, b, pending, n)
	var custody := settle_defeated_holders(repo, state, b)
	if custody.has("error"):
		return custody
	for cost: Dictionary in pending["costs"]:
		var entry := Regiment.edit_of(state, String(cost["code"]))
		entry.supplies = maxi(0, entry.supplies - int(cost["supplies"]))
	for code: String in pending.get("unit_actions", {}):
		var action: Dictionary = pending["unit_actions"][code]
		if action["kind"] == "attack" and action["task_id"] != "":
			b.ground.reserves.erase(code)
	for code: String in pending.get("charged", []):
		BattleCharge.spent(repo, state, code, int(pending["day"]))
	for pair: Dictionary in pending.get("pairs", []):
		BattleTaskSystem.note_flank(state, pair)
	b.rounds = n
	b.last_resolved_day = state.absolute_day()
	b.pending_round = {}
	b.quiet_since = -1
	var broke: Array = []
	__settle_breaks(repo, state, b, broke, __routed(repo, pending))
	left.append_array(BattleRetreat.exits(repo, state, b, __own_odds(pending)))
	events.append({"kind": "round", "battle_id": int(b.id), "round": n, "att_power": pending["att_power"],
		"def_power": pending["def_power"], "odds": pending["odds"], "roll": pending["roll"], "eff": pending["eff"],
		"tier": pending["tier"].get("tier", ""), "contexts": pending["contexts"], "costs": pending["costs"],
		"unit_actions": pending.get("unit_actions", {}), "pairs": pending.get("pairs", []),
		"results": results, "att": pending["att"], "def": pending["def"],
		"town": String(b.town), "place_x_m": int(b.spot.place_x_m), "place_y_m": int(b.spot.place_y_m), "left": left.duplicate(true)})
	events.append_array(broke)
	if __emptied(repo, state, b, events, left):
		return {"ended": true}
	if BattleBreak.draw_due(repo, state, b):
		BattleBreak.draw(repo, state, b)
		close(repo, state, b, "rounds", events, left)
		return {"ended": true}
	return {"ended": false}


## The units a fight of the round routed: the blocks of the side its tier routs, hand to hand there.
static func __routed(repo: DataRepository, pending: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for pair: Dictionary in pending.get("pairs", []):
		var rout := String(BattleRounds.tier_of(repo, int(pair["eff"])).get("rout", "none"))
		if rout != "none":
			out.append_array(BattlePairs.fighters(pair, "att" if rout == "attacker" else "def"))
	return out


## The odds each unit fought its round at, code -> per mille for its own side.
static func __own_odds(pending: Dictionary) -> Dictionary:
	var out := {}
	for pair: Dictionary in pending.get("pairs", []):
		for code: String in BattlePairs.members(pair):
			out[code] = int(pair["odds"]) if code in pending["att"] else 1000 - int(pair["odds"])
	return out


## What each unit's noble dead and captured cost their families: one consume per unit in code
## order. Replay-safe: consume returns the saved rows for a known id, and `family_loss_ids`
## keeps those rows from being appended to the battle twice. The first refused id is returned
## (the round ignores it).
static func settle_family_losses(repo: DataRepository, state: GameState, b: Battle, pending: Dictionary, n: int) -> Dictionary:
	var refused := {}
	var receipt: Dictionary = state.military_events.get("battle:%d:round:%d:personnel" % [int(b.id), n], {})
	var by_unit: Dictionary = {}   # code -> Array[MenMove.OfCohort]
	for move in MenMove.OfCohort.of_rows(receipt.get("result", {}).get("changes", [])):
		var cohort: MilitaryCohort = state.military_cohorts.get(move.cohort_id)
		var code := cohort.unit_code if cohort != null else ""
		if not by_unit.has(code):
			var its: Array[MenMove.OfCohort] = []
			by_unit[code] = its
		by_unit[code].append(move)
	var codes: Array = by_unit.keys()
	codes.sort()
	var place: Variant = place_label(repo, state, b.town, b.at())
	for code: String in codes:
		var side := "att" if code in pending["att"] else "def"
		var order := String(pending.get("unit_actions", {}).get(code, {}).get("kind", pending["contexts"][side]["kind"]))
		var loss_id := "battle:%d:round:%d:%s" % [int(b.id), n, code]
		var rows: Variant = FamilyLosses.consume(repo, state, loss_id, by_unit[code], {"place": place, "order": order})
		# The id is fixed per round and unit, so an {error} cannot arise; if it did, nothing is appended.
		if not rows is Array:
			if refused.is_empty(): refused = rows
			continue
		if (b.book.family_loss_ids as Array).has(loss_id):
			continue
		b.book.family_loss_ids = b.book.family_loss_ids + [loss_id]
		b.book.family_changes = b.book.family_changes + rows
	return refused if not refused.is_empty() else {"status": "applied"}


## Resolve custody while the defeated unit still has its battlefield context.
static func settle_defeated_holders(repo: DataRepository, state: GameState, battle: Battle) -> Dictionary:
	for side: String in SIDES:
		var codes: Array = battle.units(side).duplicate()
		codes.sort()
		for code: String in codes:
			if MilitaryRoster.fit(state, code) > 0 or int(PrisonerSystem.held_counts(state, code)["total"]) == 0:
				continue
			var other := "def" if side == "att" else "att"
			var receivers: Array = battle.units(other).filter(func(member: String) -> bool: return MilitaryRoster.fit(state, member) > 0)
			if receivers.is_empty():
				receivers = battle.units(side).filter(func(member: String) -> bool: return member != code and MilitaryRoster.fit(state, member) > 0)
			var result := PrisonerSystem.holder_defeated(repo, state, code, PrisonerSystem.nearest(repo, state, code, receivers),
				"battle_holder:%d:%d:%s" % [int(battle.id), int(battle.rounds), code])
			if result.has("error"):
				return result
	return {"status": "applied"}


## A battle's end, by its code: the key of its words.
const ENDS := {"town_fallen": "army.warrant.end.town_fallen", "called_off": "army.warrant.end.called_off",
	"rout_attacker": "army.warrant.end.rout_attacker", "rout_defender": "army.warrant.end.rout_defender",
	"emptied": "army.warrant.end.emptied", "withdrawn": "army.warrant.end.withdrawn",
	"rounds": "army.warrant.end.draw", "truce": "army.warrant.end.truce",
	"terms_foe": "army.warrant.end.terms_foe", "terms_crown": "army.warrant.end.terms_crown"}


## A day with no round and no attack that is `closing` (out of reach, but somebody stepped
## up today: BattleDeployment.deploy_day), both sides clear of the
## stand-off and a unit withdrawing: the first such day is kept on the battle
## (`quiet_since`); once battle_quiet_end_days have passed so, the battle ends
## ("withdrawn") and every withdrawing unit is let go, keeping its march order
## and `disengaging`, marked `let_go` (the other side's units): BattleContacts.detect
## draws it into no new battle until it is apart from them
## (BattleRetreat.separated) or its march ends. Any other day forgets it. The exception to "withdrawing
## units stay contactable until actually apart" (GAME_RULES.md): two sides
## that will not or cannot fight cannot hold a withdrawal for ever.
static func __quiet_day_ends(repo: DataRepository, state: GameState, b: Battle, closing: bool,
		left: Array, events: Array) -> bool:
	var today := state.absolute_day()
	var withdrawing := false
	for side: String in SIDES:
		for code: String in b.units(side):
			withdrawing = withdrawing or BattleEngagement.leaving(state, b, code)
	var met := SIDES.all(func(side: String) -> bool: return not BattleRounds.participants(repo, state, b, side).is_empty())
	if not met or not withdrawing or closing:
		b.quiet_since = -1
		return false
	if not b.quiet_since >= 0:
		b.quiet_since = today
	if today - int(b.quiet_since) < int(repo.bal("battle_quiet_end_days")):
		return false
	for side: String in SIDES:
		for code: String in b.units(side):
			if not BattleEngagement.leaving(state, b, code):
				continue
			var entry := Regiment.edit_of(state, code)
			if entry != null:
				entry.tie.unset("battle_retreat")
				entry.tie.unset("withdrawal_cause")
				entry.tie.let_go = (b["def" if side == "att" else "att"] as Array).duplicate()
			BattleReport.leave(state, b, code)
			left.append({"code": code, "side": side, "why": "withdrawn"})
	close(repo, state, b, "withdrawn", events, left)
	return true


## Ends battle `b`: preserves terminal warrant receipts while releasing every
## unspent reservation. `members` names the sides when `b`'s own are already emptied.
static func close(repo: DataRepository, state: GameState, b: Battle, why: String, events: Array, left: Array = [], victorious_side := "", members := {}) -> void:
	BattleOrders.end_battle(repo, state, int(b.id), Msg.make("army.warrant.battle_ended", {"end": Msg.make(String(ENDS.get(why, "army.warrant.end.emptied")))}))
	var att: Array = members.get("att", b.att)
	var def: Array = members.get("def", b.def)
	var winner := victorious_side
	match why:
		"rout_attacker":
			winner = "def"
		"rout_defender":
			winner = "att"
		"emptied", "withdrawn":
			if att.is_empty() and not def.is_empty():
				winner = "def"
			elif def.is_empty() and not att.is_empty():
				winner = "att"
	events.append({"kind": "end", "battle_id": int(b.id), "why": why, "winner": winner,
		"att": att.duplicate(), "def": def.duplicate(), "rounds": int(b.rounds), "town": String(b.town),
		"place_x_m": int(b.spot.place_x_m), "place_y_m": int(b.spot.place_y_m), "left": left.duplicate(true)})
	BattleBreak.let_leavers_go(repo, state, b)
	b.book.report_outcome = {"why": why, "winner": winner, "town": String(b.town)}
	BattleReport.note(b, events)
	BattleReport.snapshot(repo, state, int(b.id))


## A round's outcome in words (battle_outcomes.csv's tier), the code for one the table does not hold.
static func outcome_word(repo: DataRepository, tier: String) -> Variant:
	return Msg.make("battle.outcome." + tier) if repo.battle_outcomes.any(
		func(r: Dictionary) -> bool: return r["tier"] == tier) else tier


## What a side was in this round (its combat context's kind) in words.
static func __order_word(repo: DataRepository, kind: String) -> Variant:
	return BattleOrders.word(repo, kind)
