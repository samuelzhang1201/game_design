class_name BattleOrders
extends RefCounted

## The warrant survives the battlefield: retries never spend or inspire twice.
static func canonical(order: Dictionary) -> Dictionary:
	return {"id": String(order.get("id", "")), "battle_id": int(order.get("battle_id", -1)),
		"side": String(order.get("side", "")), "kind": String(order.get("kind", "")),
		"issued_day": int(order.get("issued_day", 0)), "params": order.get("params", {}).duplicate(true)}

static func available_gold(state: GameState) -> int:
	var gold := int(state.metrics.get("treasury", 0))
	for record: Dictionary in state.battle_orders.values():
		gold -= int(record.get("reserved_gold", 0))
	return gold

static func kind(battle: Battle, side: String) -> String:
	return String(battle.conduct.actions.get(side, {}).get("kind", "hold"))

## How a unit is being fought this day (its combat context's kind): the words battle.phase.<kind>.
const PHASES := ["melee", "shock", "ranged", "pursuit", "withdrawal"]

## What a side or a unit does, by its label: a battle order's, a unit task's, or how it is being fought.
static func word(repo: DataRepository, action: String) -> Variant:
	if action in PHASES:
		return Msg.make("battle.phase." + action)
	return DataRepository.label_of_code(repo.battle_orders if repo.battle_orders.has(action) else repo.battle_behaviors, action)

static func refusal(repo: DataRepository, state: GameState, order: Dictionary) -> Dictionary:
	var battle := BattleSystem.battle_by_id(state, int(order.get("battle_id", -1)))
	var side := String(order.get("side", ""))
	var action := String(order.get("kind", ""))
	if String(order.get("id", "")) == "":
		return Msg.make("order.refused.warrant_no_request_id")
	if battle == null or not side in BattleSystem.SIDES:
		return Msg.make("order.refused.warrant_no_battle")
	if not repo.battle_orders.has(action):
		return Msg.make("order.refused.warrant_unknown_kind", {"kind": word(repo, action)})
	var code := String(order.get("params", {}).get("regiment", ""))
	if code == "" or not code in battle.units(side) or Units.record_or_start(repo, state, code) == null:
		return Msg.make("order.refused.warrant_army_left")
	for member: String in battle.units(side):
		var entry := Units.record_or_start(repo, state, member)
		if entry == null or entry.tie.captured or (MilitaryRoster.fit(state, member) <= 0 and (action != "surrender" or MilitaryRoster.living(state, member) <= 0)):
			return Msg.make("order.refused.warrant_army_unable")
	if not action in BattleRules.legal_actions(repo, state, int(battle.id), side):
		return Msg.make("order.refused.warrant_forbidden", {"kind": word(repo, action)})
	if battle.conduct.tactics != null and action in ["hold", "attack"] and kind(battle, side) != "retreat":   # either still turns back a retreat
		return Msg.make("order.refused.warrant_tactics_set")
	if String(battle.flight.routed_side) == side and action in ["hold", "attack"]:
		return Msg.make("order.refused.warrant_side_broken")
	if action == "inspire" and int(battle.conduct.inspire_cooldown.get(side, 0)) > state.absolute_day():
		return Msg.make("order.refused.warrant_inspire_cooldown")
	return Msg.ok()

static func reward_gold(repo: DataRepository, heads: int) -> int:
	var rate := int(repo.battle_orders["inspire"]["reserve_gold_per_1000"])
	@warning_ignore("integer_division")
	return (heads * rate + 999) / 1000

static func preview(repo: DataRepository, state: GameState, order: Dictionary) -> Dictionary:
	var why := refusal(repo, state, order)
	var reserve := 0
	if String(order.get("kind", "")) == "inspire" and Msg.is_ok(why):
		var battle := BattleSystem.battle_by_id(state, int(order["battle_id"]))
		var heads := 0
		for code: String in battle[String(order["side"])]:
			heads += MilitaryRoster.living(state, code)
		reserve = reward_gold(repo, heads)
	if Msg.is_ok(why) and reserve > 0 and available_gold(state) < reserve:
		why = Msg.make("order.refused.warrant_cannot_reserve")
	return {"reason": why, "reserved_gold": reserve, "available_gold": available_gold(state)}

static func issue(repo: DataRepository, state: GameState, raw: Dictionary) -> Dictionary:
	var order := canonical(raw)
	var id := String(order["id"])
	if state.battle_orders.has(id):
		var old: Dictionary = state.battle_orders[id]
		var was: Dictionary = old["request"].duplicate()
		if old.has("merge_remap"):   # a merge moved the side; the courier's retry still names the original
			was["side"] = String(old["merge_remap"]["from_side"])
		return old.duplicate(true) if was == order else {"status": "invalid", "reason": Msg.make("order.refused.request_id_reused_warrant")}
	var quote := preview(repo, state, order)
	if not Msg.is_ok(quote["reason"]):
		return {"status": "invalid", "reason": quote["reason"]}
	var record := {"request": order, "status": "pending", "reserved_gold": int(quote["reserved_gold"]),
		"reason": Msg.make("army.warrant.reward_reserved"), "result": {}, "targets": BattleSystem.battle_by_id(state, int(order["battle_id"])).units(String(order["side"])).duplicate()}
	record["target_counts"] = {}
	for code: String in record["targets"]:
		record["target_counts"][code] = MilitaryRoster.living(state, code)
	state.battle_orders[id] = record
	return record.duplicate(true)

## `reason`: a message (Msg); an older save's record may hold a sentence.
## Readers use Words.text.
static func invalidate(_repo: DataRepository, state: GameState, id: String, reason: Variant) -> Dictionary:
	if not state.battle_orders.has(id):
		return {"status": "invalid", "reason": Msg.make("order.refused.warrant_unknown")}
	var record: Dictionary = state.battle_orders[id]
	if record["status"] == "pending":
		record["status"] = "invalid"
		record["reserved_gold"] = 0
		record["reason"] = reason
		record["result"] = {"reason": reason, "day": state.absolute_day()}
	return record.duplicate(true)

static func end_battle(repo: DataRepository, state: GameState, battle_id: int, reason: Variant) -> void:
	for id: String in state.battle_orders:
		if BattleSystem.canonical(state, int(state.battle_orders[id]["request"]["battle_id"])) == BattleSystem.canonical(state, battle_id):
			invalidate(repo, state, id, reason)

static func deliver(repo: DataRepository, state: GameState, id: String) -> Dictionary:
	if not state.battle_orders.has(id):
		return {"status": "invalid", "reason": Msg.make("order.refused.warrant_unknown")}
	var record: Dictionary = state.battle_orders[id]
	if record["status"] != "pending":
		return record.duplicate(true)
	var order: Dictionary = record["request"]
	var why := refusal(repo, state, order)
	var live := BattleSystem.battle_by_id(state, int(order["battle_id"]))
	for code: String in record.get("targets", []):
		if live == null or not code in live.units(String(order["side"])):
			why = Msg.make("order.refused.warrant_named_army_left")
	if not Msg.is_ok(why):
		return invalidate(repo, state, id, why)
	var battle := BattleSystem.edit_by_id(state, int(order["battle_id"]))
	var side := String(order["side"])
	var action := String(order["kind"])
	var row: Dictionary = repo.battle_orders[action]
	var result := {"day": state.absolute_day(), "effects": []}
	if action == "surrender":
		var capture := surrender(repo, state, battle, side, id)
		if capture.has("error"):
			return invalidate(repo, state, id, capture["error"])
		result["capture_handoff"] = capture
		if bool(capture.get("accepted", false)):
			result["effects"].append({"kind": "personnel", "metric": "army", "reason": capture["reason"],
				"units": capture["units"].duplicate(true), "personnel": capture["personnel"].duplicate(true)})
		if not bool(capture["accepted"]):
			record["status"] = "refused"
			record["reserved_gold"] = 0
			record["reason"] = Msg.make("army.warrant.surrender_refused")
			record["result"] = result
			return record.duplicate(true)
	if action == "inspire":
		var heads := 0
		for code: String in record["targets"]:
			heads += mini(MilitaryRoster.living(state, code), int(record["target_counts"][code]))
		var price := mini(reward_gold(repo, heads), int(record["reserved_gold"]))
		if int(state.metrics["treasury"]) < price:
			return invalidate(repo, state, id, Msg.make("army.warrant.reward_gone"))
		Purses.move(state, "treasury", -price, Msg.make("army.warrant.reward_paid"), true)
		result["effects"].append({"metric": "treasury", "delta": -price, "reason": Msg.make("army.warrant.reward_paid")})
		var bonus := int(row["morale_gain"])
		if KingSystem.present(repo, state, int(battle.id)):
			bonus += int(row["king_morale_bonus"])
		for code: String in record["targets"]:
			var entry := Regiment.edit_of(state, code)
			if entry == null:
				entry = Units.record_or_start(repo, state, code)   # not stored: nothing to keep
			var before := entry.morale
			entry.morale = clampi(before + bonus, 0, 100)
			result["effects"].append({"metric": "morale", "regiment": code, "delta": entry.morale - before,
				"reason": Msg.make("army.warrant.reward_received")})
		if battle.conduct.inspire_cooldown.is_empty():
			battle.conduct.inspire_cooldown = {}
		battle.conduct.inspire_cooldown[side] = state.absolute_day() + int(row["cooldown_days"])
		if battle.conduct.inspire_until.is_empty():
			battle.conduct.inspire_until = {}
		battle.conduct.inspire_until[side] = state.absolute_day() + int(row["inspire_duration_days"])
	else:
		if battle.conduct.actions.is_empty():
			battle.conduct.actions = {}
		if action in ["hold", "attack"]:
			for code: String in battle.units(side):
				if not battle.flight.broken.has(code):   # no order turns back a unit that broke
					BattleRetreat.stop_withdrawal(state, code)
		if action == "attack":
			for code: String in battle.units(side):
				battle.ground.reserves.erase(code)
		battle.conduct.actions[side] = {"kind": action, "order_id": id, "day": state.absolute_day(),
			"reason": Msg.make("army.warrant.orders", {"action": word(repo, action)})}
	record["reserved_gold"] = 0
	record["status"] = "delivered"
	record["reason"] = Msg.make("army.warrant.executed", {"action": word(repo, action)})
	record["result"] = result
	return record.duplicate(true)

static func _equipment(repo: DataRepository, reg: Dictionary) -> Dictionary:
	var equipment := {}
	for arm: String in repo.world_table("military", "unit_types"):
		equipment[arm] = int(reg.get(arm, 0))
	return equipment

static func surrender(repo: DataRepository, state: GameState, battle: Battle, side: String, id: String) -> Dictionary:
	var enemy := "def" if side == "att" else "att"
	for receiver: String in battle.units(enemy):
		if LawSystem.received(repo, state, "quarter", receiver)["value"] == "give":
			continue
		for unit: String in battle.units(side):
			if not BattleRules.binds(battle, "surrender", "accept", state.absolute_day(), [receiver], unit):
				return {"accepted": false}
	var moves: Array[MenMove.OfCohort] = []
	var evidence: Array = []
	var captors: Array = battle.units(enemy).filter(func(code: String) -> bool:
		return MilitaryRoster.fit(state, code) > 0 and not Units.record_or_start(repo, state, code).tie.captured)
	captors.sort_custom(func(a: String, b: String) -> bool:
		var origin := Units.at_m(repo, state, String(battle.units(side)[0]))
		var da := origin.distance_squared_to(Units.at_m(repo, state, a))
		var db := origin.distance_squared_to(Units.at_m(repo, state, b))
		return a < b if da == db else da < db)
	if captors.is_empty():
		return {"error": Msg.make("army.warrant.surrender_no_captor")}
	var captor := String(captors[0])
	var commander := UnitRoster.commander_of(state, captor)
	var codes: Array = battle.units(side).duplicate()
	for code: String in codes:
		var fielded: Array = UnitRoster.cohort_ids_of(state, code).filter(func(id: String) -> bool:
			return (state.military_cohorts[id] as MilitaryCohort).stage == "active")   # recruits still muster in their town
		for cohort_id: String in fielded:
			var cohort: MilitaryCohort = state.military_cohorts[cohort_id]
			var person := cohort.person_id
			var character: Character = state.characters.get(person) as Character
			if person == "you" or (character != null and character.category == "player"):
				return {"error": Msg.make("army.warrant.surrender_king")}
			for from: String in ["fit", "wounded"]:
				var count := cohort.count_of(from)
				if count > 0:
					moves.append(MenMove.OfCohort.new(cohort_id, from, "captured_current", count))
		var reg := Units.row(repo, code, state)
		evidence.append({"unit_code": code, "equipment": _equipment(repo, reg),
			"cohort_ids": fielded,
			"commander_id": UnitRoster.commander_of(state, code),
			"equipment_sources": reg.get("source_parts", []).duplicate(true)})
	if moves.is_empty():
		return {"error": Msg.make("army.warrant.surrender_nobody")}
	var reason := Msg.make("army.personnel.surrender_captured")
	# Surrender and custody of previously held people commit together.
	var tx := StateTx.begin(state)
	var candidate := tx.work
	var candidate_battle := BattleSystem.edit_by_id(candidate, int(battle.id))
	for entry_side: String in BattleSystem.SIDES:
		for member: String in battle.units(entry_side):
			BattleReport.enroll(candidate, candidate_battle, member, entry_side)
	var moved := PrisonerSystem.capture(repo, candidate, {"capture_id": "battle_surrender:" + id,
		"battle_id": int(battle.id), "round": int(battle.rounds),
		"participants": {captor: 1}, "changes": moves, "reason": reason})
	if moved.has("error"):
		return moved
	var controllers: Array[String] = [captor]
	for code: String in codes:
		var custody := PrisonerSystem.holder_defeated(repo, candidate, code, controllers, "surrender_custody:" + id + ":" + code)
		if custody.has("error"):
			return custody
	var king_departure := {}
	if KingSystem.present(repo, candidate, int(battle.id)) and side == BattleRules.side_of(battle, String(codes[0])) \
			and ArmySystem.realm_of(repo, String(codes[0]), state) == repo.resolve_realm("player_realm"):
		var left := KingSystem.safe_departure(repo, candidate, int(battle.id))
		# saved with the surrender
		king_departure = {"status": "ok"} if left.is_ok() else {"status": "error", "error": left.error}
	tx.commit(["military_cohorts", "military_rosters", "military_events", "prisoner_batches",
		"prisoner_events", "king_state"])
	battle = BattleSystem.edit_by_id(state, int(battle.id))   # the commit may have moved the record
	var taken := moves.filter(func(move: MenMove.OfCohort) -> bool: return not StoryPeople.moves_needed(repo, state, move))
	battle.book.personnel_entries = candidate_battle.book.personnel_entries.duplicate(true)
	for code: String in codes:
		var kept := __kept_row(repo, state, code)
		if kept != null:
			kept.tie.captured = true
		BattleReport.leave(state, battle, code)
		battle.units(side).erase(code)
	return {"accepted": true, "battle_id": int(battle.id), "captor_side": enemy,
		"captor_unit": captor, "captor_commander": commander, "units": evidence,
		"personnel": StateRecord.save_list(taken),
		"batch_ids": moved["batch_ids"], "king_departure": king_departure, "reason": reason}


## The stored row of `code`, put in its table first when a crown unit has none yet, so that what is
## written into it is kept; null for a unit that is neither the crown's nor a foe's.
static func __kept_row(repo: DataRepository, state: GameState, code: String) -> Regiment:
	if Units.record(state, code) == null:
		var start := Units.record_or_start(repo, state, code)
		if start == null:
			return null
		state.regiments[code] = start
	return Regiment.edit_of(state, code)
