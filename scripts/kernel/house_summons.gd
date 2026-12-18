class_name HouseSummons
extends RefCounted
## The king's summons to a house and its answer (docs/design/ECONOMY_SYSTEM.md
## §5.3). The summons rides by an ordinary courier whose first order is
## {action_code: ACTION, house, regiments}; the house answers the day he
## arrives (arrive) and files its letter that day. The record is
## GameState.houses[family]["summons"]: {sent_day, regiments (the ones the king
## named, [] for the default), answer ("" while the courier rides),
## answered_day, countered}.

const ACTION := "HOUSE_SUMMON"

## The house's score for a summons now: {total, parts: [{key, value}]}, the
## parts in order regard, enemy_realm (an enemy on the realm's land), enemy_house
## (on the house's own provinces) and owed (the crown owes its men pay).
static func score(repo: DataRepository, state: GameState, family: String) -> Dictionary:
	var foes := HouseContract.foe_provinces(repo, state)
	var held := HouseContract.provinces_of(repo, state, family)
	var owed := false
	for code: String in state.regiments:
		if int((state.regiments[code] as Dictionary).get("owed", 0)) > 0:
			owed = true
			break
	var parts: Array = [
		{"key": "regard", "value": HouseContract.regard(repo, state, family)},
		{"key": "enemy_realm", "value": int(repo.bal("summons_enemy_realm")) if not foes.is_empty() else 0},
		{"key": "enemy_house", "value": int(repo.bal("summons_enemy_house"))
			if foes.any(func(p: String) -> bool: return p in held) else 0},
		{"key": "owed", "value": int(repo.bal("summons_owed")) if owed else 0}]
	var total := 0
	for p: Dictionary in parts:
		total += int(p["value"])
	return {"total": total, "parts": parts}

## What the house answers a summons for `wanted` ([] for the default: all of
## its regiments but those on a town's seat), without writing anything:
## {answer, delay_days, sent, shield_gold, score, next_gap}. The answer is the
## first row of repo.summons_answers whose min_score the score reaches; a house
## that controls no province refuses. A men answer sends its row's men_permille
## of the wanted regiments, whole and rounded up, in ArmySystem.ordered order,
## then drops the last while its purse cannot pay those sent their free days in
## the field, keeping at least one. On an answer short of all (half, money) the
## house pays shield money for each regiment not sent: summons_shield_permille
## of the field pay of its free days, floored once, at most what its purse holds
## beyond the pay of those it sends. next_gap is the points the score lacks for
## the next better row, 0 at the best.
@warning_ignore("integer_division")  # whole regiments and whole gold, floored once
static func answer(repo: DataRepository, state: GameState, family: String, wanted: Array) -> Dictionary:
	var sc := score(repo, state, family)
	var total := int(sc["total"])
	var rows := repo.summons_answers
	var at := rows.size() - 1
	for i: int in rows.size():
		if total >= int(rows[i]["min_score"]):
			at = i
			break
	var gap := int(rows[at - 1]["min_score"]) - total if at > 0 else 0
	if HouseContract.provinces_of(repo, state, family).is_empty():
		at = rows.size() - 1
		gap = 0
	var row: Dictionary = rows[at]
	var asked := __asked(repo, state, family, wanted)
	var purse := HouseContract.purse_of(state, family)
	var permille := int(row["men_permille"])
	var count := (asked.size() * permille + 999) / 1000
	while count > 1 and __keep_exact(repo, state, asked.slice(0, count)) / ArmyPay.DIVISOR > purse:
		count -= 1
	var sent: Array = asked.slice(0, count)
	var shield := 0
	if permille < 1000 and String(row["answer"]) != "refuse":
		var rest := __keep_exact(repo, state, asked.slice(count))
		var room := maxi(purse - __keep_exact(repo, state, sent) / ArmyPay.DIVISOR, 0)
		shield = mini(rest * int(repo.bal("summons_shield_permille")) / (1000 * ArmyPay.DIVISOR), room)
	return {"answer": String(row["answer"]), "delay_days": int(row["delay_days"]), "sent": sent,
		"shield_gold": shield, "score": sc, "next_gap": gap}

## Sends the summons: the house's record and an ordinary courier to the town
## of its first province (MissiveWriter.house_province), the province's centre
## when it has no town. Returns the courier. The fee is the order's.
static func send(repo: DataRepository, state: GameState, family: String, wanted: Array) -> Dictionary:
	HouseContract.ensure(repo, state)
	state.houses[family]["summons"] = {"sent_day": state.absolute_day(), "regiments": wanted.duplicate(),
		"answer": "", "answered_day": -1, "countered": false}
	var prov: Dictionary = repo.provinces.get(MissiveWriter.house_province(repo, state, family), {})
	var town := String(prov.get("capital_burg", ""))
	var to := Vector2(float(repo.burgs[town]["x"]), float(repo.burgs[town]["y"])) if repo.burgs.has(town) \
		else Vector2(float(prov.get("center_x", 0)), float(prov.get("center_y", 0)))
	return CourierSystem.dispatch_to(repo, state, CourierSystem.ORDINARY, "",
		{"action_code": ACTION, "house": family, "regiments": wanted.duplicate()}, to)

## The summons reaches the house: it answers (answer), the regiments it sends
## start serving from today plus the answer's delay, its shield money moves from
## its purse to the treasury, and its letter is filed.
static func arrive(repo: DataRepository, state: GameState, family: String) -> void:
	var rec: Dictionary = (state.houses.get(family, {}) as Dictionary).get("summons", {})
	if rec.is_empty():
		return
	var result := answer(repo, state, family, rec["regiments"])
	var from_day := state.absolute_day() + int(result["delay_days"])
	for code: String in result["sent"]:
		var entry: Dictionary = state.regiments[code]
		entry["service"] = {"from_day": from_day}
		entry.erase("going_home")
		if not entry.has("free_days"):
			entry["free_days"] = int(repo.bal("house_free_days"))
	var gold := HouseContract.pay_out(repo, state, family, int(result["shield_gold"]))
	result["shield_gold"] = gold
	if gold > 0:
		WorldLedger.apply(repo, state, "metrics.treasury", float(gold),
			Msg.make("world.reason.shield_money", {"house": family}), "summons:%s:%d" % [family, state.absolute_day()])
	rec["answer"] = String(result["answer"])
	rec["answered_day"] = state.absolute_day()
	MissiveLog.add(repo, state, MissiveWriter.summons_answer(repo, state, family, result))

## Why the king may not summon `family` now, Msg.ok() for nothing: the last
## summons is still riding (no answer, sent within courier_max_days), or was
## answered fewer than summons_cooldown_days ago while no enemy is on the
## realm's land. The refusal names the first day he may summon again.
static func refusal(repo: DataRepository, state: GameState, family: String) -> Dictionary:
	var rec: Dictionary = (state.houses.get(family, {}) as Dictionary).get("summons", {})
	if rec.is_empty():
		return Msg.ok()
	var today := state.absolute_day()
	var answered := String(rec["answer"]) != ""
	var riding := not answered and today - int(rec["sent_day"]) <= int(repo.bal("courier_max_days"))
	var again := int(rec["answered_day"] if answered else rec["sent_day"]) + int(repo.bal("summons_cooldown_days"))
	if riding or (answered and today < again and HouseContract.foe_provinces(repo, state).is_empty()):
		return Msg.make("order.refused.summons_too_soon", {"house": family, "day": Calendar.date_of_day(again)})
	return Msg.ok()

## The regiments asked for, in ArmySystem.ordered order, of the house's that
## have no service (serving or summoned and not yet come are left as they
## are): those of `wanted`, or with none named, every one but those on a
## town's seat.
static func __asked(repo: DataRepository, state: GameState, family: String, wanted: Array) -> Array:
	var own := HouseLevies.regiments_of(repo, state, family).filter(
		func(c: String) -> bool: return not (state.regiments[c] as Dictionary).has("service"))
	if wanted.is_empty():
		return own.filter(func(c: String) -> bool: return ArmyGround.seated_in(repo, state, c) == "")
	return own.filter(func(c: String) -> bool: return c in wanted)

## The field pay of `codes` for their free days left, in ArmyPay.DIVISORths of a gold.
static func __keep_exact(repo: DataRepository, state: GameState, codes: Array) -> int:
	var sum := 0
	for code: String in codes:
		var days := int((state.regiments[code] as Dictionary).get("free_days", int(repo.bal("house_free_days"))))
		sum += ArmyPay.exact(repo, int(MilitaryQuality.profile(repo, state, code)["wage_milli"]), 0, days)
	return sum
