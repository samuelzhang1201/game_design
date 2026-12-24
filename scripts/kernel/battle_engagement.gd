class_name BattleEngagement
extends RefCounted
## Who of a battle fights whom today, read from its state: the fronts that stand face to face in a
## field, the stormers beside the defenders of a town, the pursuers on the heels of a foe who
## leaves. The arithmetic of a fight is BattlePairs; BattleSystem draws and applies it.


## Whether `code` is on its way out of the battle: withdrawing, broken, or its side ordered off.
static func leaving(state: GameState, battle: Dictionary, code: String) -> bool:
	var entry := Units.record(state, code)
	var tie := entry.tie_read() if entry != null else Regiment.BattleTie.new()
	return tie.battle_retreat or tie.holds("disengaging") or battle.get("broken", {}).has(code) \
		or BattleOrders.kind(battle, BattleRules.side_of(battle, code)) == "retreat"


static func side_leaves(state: GameState, battle: Dictionary, side: String) -> bool:
	return not (battle[side] as Array).is_empty() \
		and (battle[side] as Array).all(func(code: String) -> bool: return leaving(state, battle, code))


## Whether `code` holds its ground: able to fight, free, and not leaving.
static func stands(repo: DataRepository, state: GameState, battle: Dictionary, code: String) -> bool:
	return Units.can_fight(repo, state, code) and not Units.record(state, code).tie_read().captured \
		and not leaving(state, battle, code)


## Whether `code` is in chase: it attacks in the field, on a pursuit's order while it stands in the
## provinces the order names, or because the whole other side leaves.
static func chases(repo: DataRepository, state: GameState, battle: Dictionary, code: String) -> bool:
	if String(battle.get("town", "")) != "" or battle.get("reserves", {}).has(code) \
			or not stands(repo, state, battle, code) or ArmyGround.seated_in(repo, state, code) != "" \
			or not Msg.is_blank(BattleDeployment.standing_off(repo, state, battle, code)):
		return false
	var action := BattleRounds.unit_action(repo, state, battle, code)
	if action["kind"] != "attack":
		return false
	return BattleTaskSystem.in_region(repo, state, code, String(action["pursuit_region"])) if action.has("pursuit_target") \
		else side_leaves(state, battle, __other(battle, code))


## The foe `code` runs after: the nearest leaving one it may lawfully follow (ties: the code), its
## task's own when that names one; "" when there is none.
static func quarry(repo: DataRepository, state: GameState, battle: Dictionary, code: String) -> String:
	var named := String(BattleRounds.unit_action(repo, state, battle, code).get("pursuit_target", ""))
	return __nearest(repo, state, code, (battle[__other(battle, code)] as Array).filter(func(foe: String) -> bool:
		return named in ["", foe] and leaving(state, battle, foe) and Units.can_fight(repo, state, foe) \
			and not Units.record(state, foe).tie_read().captured \
			and lawful(repo, state, battle, code, foe)))


## From centre to centre, how near `code` must come to strike a foe outside a line: contact, or its
## bows' range.
static func reach_m(repo: DataRepository, state: GameState, code: String) -> int:
	return BattleCells.cell_m(repo) + int(repo.bal(
		"battle_ranged_reach_m" if BattleLines.is_shooter(repo, state, code) else "battle_group_contact_m"))


static func reaches(repo: DataRepository, state: GameState, code: String, foe: String) -> bool:
	return Units.within(Units.at_m(repo, state, code), Units.at_m(repo, state, foe), reach_m(repo, state, code))


## The day's fights, in the order they are drawn: the lines' by file, then each foe who leaves with
## those who caught him; at a town each defender with the stormers beside him.
static func pairs(repo: DataRepository, state: GameState, battle: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if String(battle.get("town", "")) != "":
		out = __struck(repo, state, battle, "storm", "def", battle["def"])
	else:
		if battle.has("joined_day"):
			out = __lines(repo, state, battle)
		for side: String in BattleSystem.SIDES:
			out.append_array(__struck(repo, state, battle, "pursuit", side, (battle[side] as Array).filter(
				func(code: String) -> bool: return leaving(state, battle, code))))
	return out


static func __lines(repo: DataRepository, state: GameState, battle: Dictionary) -> Array[Dictionary]:
	var ready: Array[String] = []
	var attacking: Array[String] = []
	var held: Array[String] = []
	for side: String in BattleSystem.SIDES:
		for code: String in battle[side]:
			if BattleLines.cell_of(battle, code).is_empty() or not BattleDeployment.formed(battle, code) \
					or not stands(repo, state, battle, code) or chases(repo, state, battle, code):
				continue
			ready.append(code)
			var action := BattleRounds.unit_action(repo, state, battle, code)
			if action["kind"] == "attack" and not action.has("pursuit_target"):   # a pursuer kept from its chase defends itself
				attacking.append(code)
			if battle.get("reserves", {}).has(code) and action["task_id"] == "":
				held.append(code)
	var out: Array[Dictionary] = []
	for pair: Dictionary in BattlePairs.plan(battle, ready, attacking, BattleRanged.shooting(repo, state, battle, ready),
			BattleTaskSystem.flanking(repo, state, battle).merged(BattleTacticUse.rides(repo, state, battle)), held):
		if __keep_lawful(repo, state, battle, pair, attacking):
			out.append(pair)
	return out


## The fights of those of `targets`, units of `side`, whom a foe has reached.
static func __struck(repo: DataRepository, state: GameState, battle: Dictionary, kind: String, side: String,
		targets: Array) -> Array[Dictionary]:
	var strikes: Array[Dictionary] = []
	var shooters: Array[String] = []
	var attacking: Array[String] = []
	var there := targets.filter(func(code: String) -> bool:
		return Units.can_fight(repo, state, code) and not Units.record(state, code).tie_read().captured)
	var ranked: Array = []
	for code: String in battle["def" if side == "att" else "att"]:
		if not stands(repo, state, battle, code) or (kind == "pursuit" and not chases(repo, state, battle, code)) \
				or (kind == "storm" and battle.get("reserves", {}).has(code)):
			continue
		var foe := quarry(repo, state, battle, code) if kind == "pursuit" else __nearest(repo, state, code, there)
		if foe != "" and reaches(repo, state, code, foe):
			ranked.append([Units.at_m(repo, state, code).distance_squared_to(Units.at_m(repo, state, foe)), code, foe])
	ranked.sort()
	for row: Array in ranked:
		strikes.append({"by": row[1], "on": row[2]})
		if BattleLines.is_shooter(repo, state, row[1]):
			shooters.append(row[1])
	for code: String in battle["att"] + battle["def"]:
		if BattleRounds.unit_action(repo, state, battle, code)["kind"] == "attack":
			attacking.append(code)
	var out: Array[Dictionary] = []
	for pair: Dictionary in BattlePairs.struck(kind, side, strikes, shooters):
		if __keep_lawful(repo, state, battle, pair, attacking):
			out.append(pair)
	return out


## Takes out of `pair` those the terms or the laws bar from its main foe. Whether it is fought:
## somebody left in it attacks, and lawfully.
static func __keep_lawful(repo: DataRepository, state: GameState, battle: Dictionary, pair: Dictionary,
		attacking: Array[String]) -> bool:
	var fought := false
	for side: String in BattleSystem.SIDES:
		var foe := faced(pair, side)
		for part: String in ["_flank", "_shots"]:
			var kept: Array[String] = []
			kept.assign((pair[side + part] as Array).filter(func(code: String) -> bool:
				return lawful(repo, state, battle, code, foe)))
			pair[side + part] = kept
			fought = fought or kept.any(func(code: String) -> bool: return code in attacking)
		var main := String(pair[side])
		fought = fought or (main in attacking and lawful(repo, state, battle, main, foe))
	return fought


## Whether the terms and the laws let `code` of `battle` strike `foe`, of the same battle or another:
## to attack him, or to pursue one who leaves.
static func lawful(repo: DataRepository, state: GameState, battle: Dictionary, code: String, foe: String) -> bool:
	var action := "pursue" if leaving(state, BattleSystem.battle_of(state, foe), foe) else "attack"
	return action in BattleRules.legal_actions(repo, state, int(battle["id"]), BattleRules.side_of(battle, code), code, foe)


## The fight of `pairs` that `code` is in, {} when it is in none.
static func pair_of(pairs_: Array[Dictionary], code: String) -> Dictionary:
	for pair: Dictionary in pairs_:
		if code in BattlePairs.members(pair):
			return pair
	return {}


## The block that `side` strikes in a fight.
static func faced(pair: Dictionary, side: String) -> String:
	return String(pair["def" if side == "att" else "att"])


## Whether a foe strikes one of `codes` on the flank today.
static func flanked(repo: DataRepository, state: GameState, battle: Dictionary, codes: Array) -> bool:
	for pair: Dictionary in pairs(repo, state, battle):
		if pair["kind"] == "line" and ((pair["att"] in codes and not (pair["def_flank"] as Array).is_empty())
				or (pair["def"] in codes and not (pair["att_flank"] as Array).is_empty())):
			return true
	return false


## The strength of every member of a fight against those it faces there.
static func powers(repo: DataRepository, state: GameState, battle: Dictionary, pair: Dictionary) -> Dictionary:
	var out := {}
	var stance := func(code: String) -> String: return BattleSystem.stance_of(state, code)
	for side: String in BattleSystem.SIDES:
		var foes := BattlePairs.fighters(pair, "def" if side == "att" else "att")
		for code: String in BattlePairs.fighters(pair, side) + (pair[side + "_shots"] as Array):
			out[code] = int(BattleRounds.unit_strength(repo, state, code, stance,
				BattleRounds.unit_action(repo, state, battle, code)["kind"] == "attack", foes).get("power", 0))
	return out


## What scales `code`'s losses in its fight: `{kind, loss_permille, reason}`. A foe who leaves is cut
## down (`pursuit`); a block that horse charges takes the `shock`; one that only shooters face is
## `ranged`; the rest is `melee`. The battle's events may expose or cover a unit besides.
static func context(repo: DataRepository, state: GameState, battle: Dictionary, pair: Dictionary, code: String) -> Dictionary:
	var side := BattleRules.side_of(battle, code)
	var foes := BattlePairs.fighters(pair, "def" if side == "att" else "att")
	var kind := "melee"
	if leaving(state, battle, code):
		kind = "pursuit"
	elif code == pair[side] and foes.any(func(foe: String) -> bool: return BattleCharge.charging(repo, state, battle, foe, code)):
		kind = "shock"
	elif foes.all(func(foe: String) -> bool: return BattleLines.is_shooter(repo, state, foe)):
		kind = "ranged"
	var scale := 1000 if kind == "melee" else int(repo.bal("battle_context_" + kind + "_permille"))
	for modifier: Dictionary in battle.get("event_modifiers", []):
		if modifier.unit == code and int(modifier.until_day) >= state.absolute_day():
			@warning_ignore("integer_division")
			scale = scale * int(modifier.exposure_permille) / 1000
	return {"kind": kind, "loss_permille": scale, "reason": Msg.make("battle.reason.casualties", {"phase": kind})}


static func __other(battle: Dictionary, code: String) -> String:
	return "def" if BattleRules.side_of(battle, code) == "att" else "att"


static func __nearest(repo: DataRepository, state: GameState, code: String, foes: Array) -> String:
	var best: Array = []
	for foe: String in foes:
		var key := [Units.at_m(repo, state, code).distance_squared_to(Units.at_m(repo, state, foe)), foe]
		if best.is_empty() or key < best:
			best = key
	return "" if best.is_empty() else String(best[1])
