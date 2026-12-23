class_name BattleSystem
extends RefCounted
## One saved RNG draw per round fought, whole-number losses through the atomic
## personnel writer, and actual route separation for a withdrawing unit. The
## arithmetic is BattleRounds, how battles begin BattleContacts, how a side
## leaves BattleRetreat.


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
## whole number from data; the die is one saved GameState.rng draw a round.

const SIDES := ["att", "def"]


## The stance a regiment fights in today (ArmySystem.STANCE_DEFAULT when its
## state names none — an old save's, or a foe's the AI never set).
static func stance_of(state: GameState, code: String) -> String:
	return String(Units.record(state, code).get("stance", ArmySystem.STANCE_DEFAULT))


## The battle stance of one of the CROWN's regiments in words, for its card
## and the folio: the battle_stances.csv label of today's stance, and a
## stance a courier has landed for tomorrow (`stance_next`) beside it
## ("Hold, Evade from tomorrow"); "" for a foe or a regiment with no state —
## a foe's stance is not the crown's to read.
static func stance_words(repo: DataRepository, state: GameState, code: String) -> Variant:
	if state == null or not state.regiments.has(code):
		return ""
	var now: Variant = DataRepository.authored(stance_row(repo, stance_of(state, code)), "label")
	var e: Dictionary = state.regiments[code]
	if not e.has("stance_next") or String(e["stance_next"]) == stance_of(state, code):
		return now
	var next := String(e["stance_next"])
	return Msg.make("battle.stance_next", {"stance_now": now, "stance_next": DataRepository.authored(stance_row(repo, next), "label")})


## A stance's name as its mirrored cell (a message); the code of one the table lacks.
static func stance_label(repo: DataRepository, stance: String) -> Variant:
	var row: Dictionary = repo.battle_stances.get(stance, {})
	return DataRepository.authored(row, "label") if not row.is_empty() else stance


## A stance's row of data/battle/battle_stances.csv; the default stance's for an
## unknown name.
static func stance_row(repo: DataRepository, stance: String) -> Dictionary:
	return repo.battle_stances.get(stance, repo.battle_stances.get(ArmySystem.STANCE_DEFAULT, {}))


## The battle `code` fights in, {} when none.
static func battle_of(state: GameState, code: String) -> Dictionary:
	for b: Dictionary in state.battles:
		if code in (b["att"] as Array) or code in (b["def"] as Array):
			return b
	return {}


## The id a (possibly merged-away) battle id stands for (BattleMerge aliases, chains too).
static func canonical(state: GameState, id: int) -> int:
	var hops := 0
	while state.battle_aliases.has(str(id)) and hops < 64:
		id = int(state.battle_aliases[str(id)])
		hops += 1
	return id


## The battle with this id (an alias resolves to its survivor), {} when none.
static func battle_by_id(state: GameState, id: int) -> Dictionary:
	id = canonical(state, id)
	for b: Dictionary in state.battles:
		if int(b["id"]) == id:
			return b
	return {}


## {town, place_x_m, place_y_m} of a battle, or of its record once it is over; {}
## when neither is left. For a day whose events carry no place (a join, a duel).
static func place_of(state: GameState, id: int) -> Dictionary:
	var battle := battle_by_id(state, id)
	if battle.is_empty():
		battle = state.battle_records.get(str(canonical(state, id)), {})
	if not battle.has("place_x_m"):
		return {}
	return {"town": String(battle.get("town", "")), "place_x_m": int(battle.place_x_m), "place_y_m": int(battle.place_y_m)}


static func step_battle(repo: DataRepository, state: GameState, battle_id: int) -> Dictionary:
	var events: Array = []
	var battle := battle_by_id(state, battle_id)
	if not battle.is_empty():
		if not battle.has("pending_round") and int(battle.get("geometry_version", 0)) != 1:
			if not state.day_resolution.is_empty():
				battle.geometry_deferred_reason = Msg.diag("battle_system.historical_day_before_round")
				return {"status": "complete", "events": []}
			var admission := MilitaryReorganization.reconcile(repo, state)
			if admission.status == "error": return {"status": "error", "error": admission.error, "events": []}
			if admission.status == "deferred": return {"status": "complete", "events": []}
			battle = battle_by_id(state, battle_id)
		if not battle.has("pending_round") and not BattleGroups.refresh(repo, state, battle):
			return {"status": "error", "error": Msg.diag("battle_system.battle_rows_cannot_admit_current"), "events": []}
		var had_commanders := battle.has("commanders")
		var previous: Dictionary = battle.get("commanders", {}).duplicate(true)
		var leadership := BattleCommand.update_battle(repo, state, battle)
		if leadership.has("error"):
			return {"status": "error", "error": leadership["error"], "events": []}
		var result := fight(repo, state, battle, events)
		if result.has("error"):
			if had_commanders:
				battle["commanders"] = previous
			else:
				battle.erase("commanders")
			return {"status": "error", "error": result["error"], "events": []}
		if not bool(result["ended"]):
			BattleReport.note(battle, events)
			BattleGroups.refresh(repo, state, battle)   # the round's losses and exits, so a same-day retry is inert
		if bool(result["ended"]):
			state.battles = state.battles.filter(func(b: Dictionary) -> bool: return int(b["id"]) != int(battle["id"]))
	return {"status": "complete", "events": events}


static func finish_day(_repo: DataRepository, state: GameState) -> void:
	settle_stances(state)


## Non-interactive battle arithmetic helper. The game uses TickEngine's
## transaction and confirms all contacts before invoking step_battle.
static func settle_day(repo: DataRepository, state: GameState) -> Array:
	if not state.day_resolution.is_empty():
		return []  # an active daily transaction exclusively owns battle stepping
	var events := BattleContacts.prepare_day(repo, state)
	var order: Array = state.battles.map(func(b: Dictionary) -> int: return int(b["id"]))
	order.sort()
	for id: int in order:
		var result := step_battle(repo, state, id)
		if result["status"] != "complete":
			events.append({"kind": "error", "battle_id": id, "reason": result.get("error", Msg.diag("battle_system.battle_incomplete", {"battle_id": id}))})
			return events
		events.append_array(result["events"])
	finish_day(repo, state)
	return events


## A stance a courier delivered (`stance_next`) becomes the regiment's stance
## — at the end of the day's battles, so it fights from the next day.
static func settle_stances(state: GameState) -> void:
	for table: Dictionary in [state.regiments, state.foes]:
		for code: Variant in table:
			var e: Dictionary = table[code]
			if e.has("stance_next"):
				e["stance"] = String(e["stance_next"])
				e.erase("stance_next")


## The battle's place in words, for the reasons and the report: `b` is a
## battle or any event carrying town, place_x_m and place_y_m.
static func place_label(repo: DataRepository, state: GameState, b: Dictionary) -> Variant:
	if String(b["town"]) != "":
		return String((repo.burgs.get(String(b["town"]), {}) as Dictionary).get("label", b["town"]))
	return Intel.place_label(repo, state, ArmyRoute.metres_to_pack(repo,
		Vector2i(int(b["place_x_m"]), int(b["place_y_m"]))))


## One battle's day; errors preserve the round and the daily cursor.
static func fight(repo: DataRepository, state: GameState, b: Dictionary, events: Array) -> Dictionary:
	for side: String in SIDES:
		for code: String in b[side]:
			BattleReport.enroll(state, b, code, side)
	var today := state.absolute_day()
	if int(b.get("last_resolved_day", -1)) == today:
		return {"ended": false}
	if not b.has("pending_round"):
		for side: String in SIDES:
			for code: String in b[side]:
				BattleTaskSystem.note_interception(repo, state, b, code)
	for side: String in SIDES:
		b[side] = (b[side] as Array).filter(func(c: String) -> bool: return not Units.record(state, c).is_empty())
	var custody := settle_defeated_holders(repo, state, b)
	if custody.has("error"):
		return custody
	var left := BattleRetreat.exits(repo, state, b, "none", 500)
	if (b["att"] as Array).is_empty() or (b["def"] as Array).is_empty():
		close(repo, state, b, "rout_" + ("attacker" if b["routed_side"] == "att" else "defender") if b.has("routed_side") else "emptied", events, left)
		return {"ended": true}
	if not b.has("routed_side"):
		for side: String in SIDES:
			if _broken(repo, state, b[side]):
				BattleRetreat.mark_rout(repo, state, b, side)
				break
	var members := {"att": BattleRounds.participants(repo, state, b, "att"), "def": BattleRounds.participants(repo, state, b, "def")}
	var costs: Array = []
	for side: String in SIDES:
		var kind := BattleOrders.kind(b, side)
		if kind == "attack" and not "attack" in BattleRules.legal_actions(repo, state, int(b["id"]), side):
			b["actions"][side] = {"kind": "hold", "reason": Msg.make("battle.reason.attack_barred")}
			kind = "hold"
		if kind == "retreat":
			for code: String in b[side]:
				BattleRetreat.start_retreat(repo, state, code, b)
		if kind != "attack":
			continue
		var planned: Array = []
		var sufficient := true
		for code: String in members[side]:
			var action := BattleTaskSystem.combat_action(repo, state, b, code)
			if action["task_id"] != "" or action["kind"] != "attack":
				continue
			var entry := Units.record(state, code)
			var reg := Units.row(repo, code, state)
			var bite := ArmyStores.day_bite(ArmyStores.supply_use(repo, reg, state), state.day)
			var extra := BattleRounds.attack_supply(repo, bite)
			if ArmySystem.fit_count(repo, state, code) <= 0 or int(entry.get("supplies", 0)) < bite + extra:
				sufficient = false
			planned.append({"code": code, "supplies": extra, "reason": Msg.make("battle.reason.attack_supplies")})
		if sufficient:
			costs.append_array(planned)
		else:
			b["actions"][side] = {"kind": "hold", "reason": Msg.make("battle.reason.attack_falls_back")}
	var engaging := false
	var unit_actions := {}
	for side: String in SIDES:
		for code: String in b[side]:
			var action := BattleRounds.unit_action(repo, state, b, code)
			unit_actions[code] = action
			if not code in members[side]: continue
			engaging = engaging or action["kind"] == "attack"
			if action["kind"] == "attack" and action["task_id"] != "":
				var reg := Units.row(repo, code, state)
				var bite := ArmyStores.day_bite(ArmyStores.supply_use(repo, reg, state), state.day)
				costs.append({"code": code, "supplies": BattleRounds.attack_supply(repo, bite), "reason": action["reason"]})
	if (members.att as Array).is_empty() or (members.def as Array).is_empty():
		engaging = false   # a side with no unit clear of its stand-off: no round, no draw
	var closing := false
	if engaging and not __in_reach(repo, state, b):
		engaging = false   # nobody can be hurt: the attack steps up, no draw
		closing = int(b.get("deployed_day", -1)) == today
	if not engaging and not b.has("pending_round"):
		if __quiet_day_ends(repo, state, b, members, closing, left, events):
			return {"ended": true}
		if not left.is_empty():
			events.append({"kind": "withdrawal", "battle_id": int(b["id"]), "day": today,
				"att": (b["att"] as Array).duplicate(), "def": (b["def"] as Array).duplicate(),
				"town": String(b["town"]), "place_x_m": int(b["place_x_m"]),
				"place_y_m": int(b["place_y_m"]), "left": left.duplicate(true)})
		b["last_resolved_day"] = today
		return {"ended": false}
	var att: Array = members.att
	var def: Array = members.def
	var n := int(b["rounds"]) + 1
	var stance := func(c: String) -> String: return stance_of(state, c)
	var pending: Dictionary = b.get("pending_round", {})
	if pending.is_empty():
		var a_pow := BattleRounds.side_power(repo, state, att, stance, BattleOrders.kind(b, "att") == "attack", def)
		var d_pow := BattleRounds.side_power(repo, state, def, stance, BattleOrders.kind(b, "def") == "attack", att)
		var odds := BattleRounds.odds_permille(a_pow, d_pow)
		var draw := state.rng.randi_range(0, 999)
		var eff := BattleRounds.eff_permille(odds, draw, int(repo.bal("battle_variance_permille")))
		var tier := BattleRounds.tier_of(repo, eff).duplicate(true)
		var contexts := {}
		for side: String in SIDES:
			var context := combat_context(repo, state, b, side, "", true)
			contexts[side] = context
			var key := "attacker_loss_permille" if side == "att" else "defender_loss_permille"
			var base_loss := int(tier.get(key, 0))
			var withdrawing := 0
			for code: String in members[side]:
				if bool(Units.record(state, code).get("battle_retreat", false)):
					withdrawing += 1
			if b.has("groups") or withdrawing > 0 or BattleOrders.kind(b, side) == "retreat" \
					or (members["def" if side == "att" else "att"] as Array).any(func(code: String) -> bool:
					return BattleCharge.impacting(repo, state, b, code) > 0 or BattleRanged.share(repo, state, code) > 0):
				if not tier.has("unit_loss_permille"):
					tier["unit_loss_permille"] = {}
				for code: String in members[side]:
					var unit_context := combat_context(repo, state, b, side, code, true)
					@warning_ignore("integer_division")
					tier["unit_loss_permille"][code] = base_loss * int(unit_context["loss_permille"]) / 1000
					if not tier.has("unit_morale_permille"):
						tier["unit_morale_permille"] = {}
					tier["unit_morale_permille"][code] = BattleRanged.incoming_permille(repo, state, b, side, code)
			@warning_ignore("integer_division")
			tier[key] = base_loss * int(context["loss_permille"]) / 1000
		var reason := Msg.make("army.personnel.battle_round", {"outcome": outcome_word(repo, String(tier.get("tier", ""))),
			"place": place_label(repo, state, b), "day": n, "attacker_lower": __order_word(repo, String(contexts["att"]["kind"])),
			"defender_lower": __order_word(repo, String(contexts["def"]["kind"]))})
		pending = {"day": today, "round": n, "att": att.duplicate(), "def": def.duplicate(), "tier": tier,
			"att_power": a_pow, "def_power": d_pow, "odds": odds, "roll": draw, "eff": eff,
			"contexts": contexts, "reason": reason, "costs": costs, "unit_actions": unit_actions}
		b["pending_round"] = pending
	var results := BattleRounds.apply_round(repo, state, pending["att"], pending["def"], pending["tier"], pending["reason"], stance,
		"battle:%d:round:%d" % [int(b["id"]), n])
	if results.has("error"):
		return results
	settle_family_losses(repo, state, b, pending, n)
	custody = settle_defeated_holders(repo, state, b)
	if custody.has("error"):
		return custody
	for cost: Dictionary in pending["costs"]:
		var entry := Units.record(state, String(cost["code"]))
		entry["supplies"] = maxi(0, int(entry["supplies"]) - int(cost["supplies"]))
	for code: String in pending.get("unit_actions", {}):
		var action: Dictionary = pending["unit_actions"][code]
		if action["kind"] == "attack" and action["task_id"] != "":
			b.get("reserves", {}).erase(code)
	BattleCharge.consume(state, pending["att"] + pending["def"], int(pending["day"]))
	b["rounds"] = n
	b["last_resolved_day"] = today
	b.erase("pending_round")
	b.erase("quiet_since")
	var rout := String(pending["tier"].get("rout", "none"))
	if rout == "none":
		for side: String in SIDES:
			if _broken(repo, state, b[side]):
				rout = "attacker" if side == "att" else "defender"
				break
	left.append_array(BattleRetreat.exits(repo, state, b, rout, int(pending["odds"])))
	events.append({"kind": "round", "battle_id": int(b["id"]), "round": n, "att_power": pending["att_power"],
		"def_power": pending["def_power"], "odds": pending["odds"], "roll": pending["roll"], "eff": pending["eff"],
		"tier": pending["tier"].get("tier", ""), "contexts": pending["contexts"], "costs": pending["costs"],
		"unit_actions": pending.get("unit_actions", {}),
		"results": results, "att": pending["att"], "def": pending["def"],
		"town": String(b["town"]), "place_x_m": int(b["place_x_m"]), "place_y_m": int(b["place_y_m"]), "left": left.duplicate(true)})
	if (b["att"] as Array).is_empty() or (b["def"] as Array).is_empty():
		close(repo, state, b, "rout_" + ("attacker" if b["routed_side"] == "att" else "defender") if b.has("routed_side") else "emptied", events, left)
		return {"ended": true}
	return {"ended": false}


## What each unit's noble dead and captured cost their families: one consume per unit in code
## order. Replay-safe: consume returns the saved rows for a known id, and `family_loss_ids`
## keeps those rows from being appended to the battle twice. The first refused id is returned
## (the round ignores it).
static func settle_family_losses(repo: DataRepository, state: GameState, b: Dictionary, pending: Dictionary, n: int) -> Dictionary:
	var refused := {}
	var receipt: Dictionary = state.military_events.get("battle:%d:round:%d:personnel" % [int(b["id"]), n], {})
	var by_unit: Dictionary = {}
	for change: Dictionary in receipt.get("result", {}).get("changes", []):
		var cohort: MilitaryCohort = state.military_cohorts.get(String(change["cohort_id"]))
		var code := cohort.unit_code if cohort != null else ""
		if not by_unit.has(code):
			by_unit[code] = []
		by_unit[code].append(change)
	var codes: Array = by_unit.keys()
	codes.sort()
	var place: Variant = place_label(repo, state, b)
	for code: String in codes:
		var side := "att" if code in pending["att"] else "def"
		var order := String(pending.get("unit_actions", {}).get(code, {}).get("kind", pending["contexts"][side]["kind"]))
		var loss_id := "battle:%d:round:%d:%s" % [int(b["id"]), n, code]
		var rows: Variant = FamilyLosses.consume(repo, state, loss_id, by_unit[code], {"place": place, "order": order})
		# The id is fixed per round and unit, so an {error} cannot arise; if it did, nothing is appended.
		if not rows is Array:
			if refused.is_empty(): refused = rows
			continue
		if (b.get("family_loss_ids", []) as Array).has(loss_id):
			continue
		b["family_loss_ids"] = b.get("family_loss_ids", []) + [loss_id]
		b["family_changes"] = b.get("family_changes", []) + rows
	return refused if not refused.is_empty() else {"status": "applied"}


## Resolve custody while the defeated unit still has its battlefield context.
static func settle_defeated_holders(repo: DataRepository, state: GameState, battle: Dictionary) -> Dictionary:
	for side: String in SIDES:
		var codes: Array = battle[side].duplicate()
		codes.sort()
		for code: String in codes:
			if MilitaryRoster.fit(state, code) > 0 or int(PrisonerSystem.held_counts(state, code)["total"]) == 0:
				continue
			var other := "def" if side == "att" else "att"
			var receivers: Array = battle[other].filter(func(member: String) -> bool: return MilitaryRoster.fit(state, member) > 0)
			if receivers.is_empty():
				receivers = battle[side].filter(func(member: String) -> bool: return member != code and MilitaryRoster.fit(state, member) > 0)
			receivers.sort_custom(func(a: String, b: String) -> bool:
				var origin := Units.at_m(repo, state, code)
				var da := origin.distance_squared_to(Units.at_m(repo, state, a))
				var db := origin.distance_squared_to(Units.at_m(repo, state, b))
				return a < b if da == db else da < db)
			var controllers: Array[String] = []
			if not receivers.is_empty():
				controllers.append(String(receivers[0]))
			var result := PrisonerSystem.holder_defeated(repo, state, code, controllers,
				"battle_holder:%d:%d:%s" % [int(battle["id"]), int(battle.get("rounds", 0)), code])
			if result.has("error"):
				return result
	return {"status": "applied"}


static func _broken(repo: DataRepository, state: GameState, codes: Array) -> bool:
	var fit := 0
	var morale := 0
	for code: String in codes:
		var count := ArmySystem.fit_count(repo, state, code)
		fit += count
		morale += count * int(Units.record(state, code).get("morale", 0))
	return fit == 0 or morale <= fit * int(repo.bal("battle_break_morale"))


## Potential exposure follows equipment and terms; a live round requires an active pair.
static func combat_context(repo: DataRepository, state: GameState, battle: Dictionary, side: String, unit := "", active_round := false) -> Dictionary:
	var other := "def" if side == "att" else "att"
	var kind := "melee"
	var scale := 1000
	var members: Array = battle[side] if unit == "" else [unit]
	var foes := BattleRounds.participants(repo, state, battle, other)   # a unit standing off is out of the round
	if BattleOrders.kind(battle, side) == "retreat" or members.any(func(code: String) -> bool:
		return bool(Units.record(state, code).get("battle_retreat", false))):
		var pursued := false
		for code: String in foes:
			var action := BattleRounds.unit_action(repo, state, battle, code)
			if action["kind"] != "attack" or not Units.can_fight(repo, state, code) \
					or bool(Units.record(state, code).get("captured", false)):
				continue
			for member: String in members:
				if not "pursue" in BattleRules.legal_actions(repo, state, int(battle["id"]), other, code, member):
					continue
				if String(action.get("pursuit_region", "")) != "":
					var contact := BattleGroups.engaged_counts(repo, state, battle, code, member)
					if contact.y > 0 and contact.x == 0:
						continue
				if action.has("pursuit_target"):
					pursued = pursued or action["pursuit_target"] == "" or action["pursuit_target"] == member
				elif action["task_id"] == "" and BattleOrders.kind(battle, other) == "attack":
					pursued = true
		kind = "pursuit" if pursued else "withdrawal"
		scale = int(repo.bal("battle_context_" + kind + "_permille"))
		var total_power := 0
		var exposed_power := 0
		var all_bound := true
		for code: String in foes:
			var bound := members.all(func(member: String) -> bool:
				return BattleRules.binds(battle, "safe_withdrawal", "protect", state.absolute_day(), [member], code))
			all_bound = all_bound and bound
			var power := BattleRounds.side_power(repo, state, [code], Callable(), BattleOrders.kind(battle, other) == "attack", BattleRounds.participants(repo, state, battle, side))
			total_power += power
			if not bound:
				exposed_power += power
		# Only a bound opponent's share is suppressed; a new opponent keeps its threat.
		if all_bound:
			scale = 0
		elif total_power > 0:
			@warning_ignore("integer_division")
			scale = scale * exposed_power / total_power
	else:
		var ranged := 0
		var mounted := 0
		var heads := 0
		for code: String in foes:
			var row := Units.row(repo, code, state)
			for arm: String in repo.world_table("military", "unit_types"):
				var arm_row: Dictionary = repo.world_table("military", "unit_types")[arm]
				var people := int(row.get(arm, 0)) * int(arm_row["crew"])
				heads += people
				if String(arm_row["type"]) in ["ranged", "machinery"]:
					var shots := BattleRanged.counts(repo, state, battle, code, unit)
					@warning_ignore("integer_division")
					ranged += people * int(shots["firing"]) / maxi(1, int(shots["fit"]))
		var ranged_context := heads > 0 and ranged * 1000 >= heads * int(repo.bal("battle_context_arm_threshold_permille"))
		# Use fit, impacting front personnel rather than nominal mounted equipment.
		heads = 0
		for code: String in foes:
			heads += ArmySystem.fit_count(repo, state, code)
			mounted += BattleCharge.impacting(repo, state, battle, code, unit)
		var threshold := int(repo.bal("battle_context_arm_threshold_permille"))
		if ranged_context:
			kind = "ranged"
		elif heads > 0 and mounted * 1000 >= heads * threshold:
			kind = "shock"
		if kind != "melee":
			scale = int(repo.bal("battle_context_" + kind + "_permille"))
	@warning_ignore("integer_division")
	scale = scale * __hitting_permille(repo, battle, BattleRanged.incoming_permille(repo, state, battle, side, unit, active_round)) / 1000
	for code: String in members:
		for modifier: Dictionary in battle.get("event_modifiers", []):
			if modifier.unit == code and int(modifier.until_day) >= state.absolute_day():
				@warning_ignore("integer_division")
				scale = scale * int(modifier.exposure_permille) / 1000
	return {"kind": kind, "loss_permille": scale, "reason": Msg.make("battle.reason.casualties", {"phase": kind})}


## The share of a side's foes that costs it men in a round, of `reaching`, the share that
## reaches it. In a storm the men at the front are relieved all day by those behind them:
## they do the work of battle_storm_press_permille times their number, never of more than
## the whole force.
static func __hitting_permille(repo: DataRepository, battle: Dictionary, reaching: int) -> int:
	if String(battle.get("town", "")) == "":
		return reaching
	@warning_ignore("integer_division")
	return maxi(reaching, mini(1000, reaching * int(repo.bal("battle_storm_press_permille")) / 1000))


## A battle's end, by its code: the key of its words.
const ENDS := {"town_fallen": "army.warrant.end.town_fallen", "called_off": "army.warrant.end.called_off",
	"rout_attacker": "army.warrant.end.rout_attacker", "rout_defender": "army.warrant.end.rout_defender",
	"emptied": "army.warrant.end.emptied", "withdrawn": "army.warrant.end.withdrawn"}


## Whether a unit of either side is in contact with or in range of a foe it fights: a round needs
## one, since losses count only the people who can be reached (BattleRanged.incoming_permille). One
## drawn across open ground would give a verdict with no one hurt.
static func __in_reach(repo: DataRepository, state: GameState, b: Dictionary) -> bool:
	return SIDES.any(func(side: String) -> bool: return BattleRanged.incoming_permille(repo, state, b, side) > 0)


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
static func __quiet_day_ends(repo: DataRepository, state: GameState, b: Dictionary, members: Dictionary,
		closing: bool, left: Array, events: Array) -> bool:
	var today := state.absolute_day()
	var withdrawing := false
	for side: String in SIDES:
		for code: String in b[side]:
			withdrawing = withdrawing or bool(Units.record(state, code).get("battle_retreat", false))
	if (members.att as Array).is_empty() or (members.def as Array).is_empty() or not withdrawing or closing:
		b.erase("quiet_since")
		return false
	if not b.has("quiet_since"):
		b["quiet_since"] = today
	if today - int(b["quiet_since"]) < int(repo.bal("battle_quiet_end_days")):
		return false
	for side: String in SIDES:
		for code: String in b[side]:
			var entry := Units.record(state, code)
			if not bool(entry.get("battle_retreat", false)):
				continue
			entry.erase("battle_retreat")
			entry.erase("withdrawal_cause")
			entry["let_go"] = (b["def" if side == "att" else "att"] as Array).duplicate()
			BattleReport.leave(state, b, code)
			left.append({"code": code, "side": side, "why": "withdrawn"})
	close(repo, state, b, "withdrawn", events, left)
	return true


## Ends battle `b`: preserves terminal warrant receipts while releasing every
## unspent reservation. `members` names the sides when `b`'s own are already emptied.
static func close(repo: DataRepository, state: GameState, b: Dictionary, why: String, events: Array, left: Array = [], victorious_side := "", members := {}) -> void:
	BattleOrders.end_battle(repo, state, int(b["id"]), Msg.make("army.warrant.battle_ended", {"end": Msg.make(String(ENDS.get(why, "army.warrant.end.emptied")))}))
	var att: Array = members.get("att", b["att"])
	var def: Array = members.get("def", b["def"])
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
	events.append({"kind": "end", "battle_id": int(b["id"]), "why": why, "winner": winner,
		"att": att.duplicate(), "def": def.duplicate(), "rounds": int(b["rounds"]), "town": String(b["town"]),
		"place_x_m": int(b["place_x_m"]), "place_y_m": int(b["place_y_m"]), "left": left.duplicate(true)})
	b["report_outcome"] = {"why": why, "winner": winner, "town": String(b["town"])}
	BattleReport.note(b, events)
	BattleReport.snapshot(repo, state, int(b["id"]))


## A round's outcome in words (battle_outcomes.csv's tier), the code for one the table does not hold.
static func outcome_word(repo: DataRepository, tier: String) -> Variant:
	return Msg.make("battle.outcome." + tier) if repo.battle_outcomes.any(
		func(r: Dictionary) -> bool: return r["tier"] == tier) else tier


## What a side was in this round (its combat context's kind) in words.
static func __order_word(repo: DataRepository, kind: String) -> Variant:
	return BattleOrders.word(repo, kind)
