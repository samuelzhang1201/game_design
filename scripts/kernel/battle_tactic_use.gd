class_name BattleTacticUse
extends RefCounted
## A unit's tactic while its battle is fought: whether it attacks or holds, whether it acts on it
## today, whom its horse ride at, and what its strength is worth against the foe it meets. The
## tactics stand in `battle.tactics` (code -> tactic) from the stand-off on (BattleTacticChoice); a
## unit with no entry fights as its side is ordered. The arithmetic is BattleTactics.

const TASKS_LEFT: Array[String] = ["retreat", "pursue"]  ## the unit tasks a tactic does not take the place of


static func of(battle: Dictionary, code: String) -> String:
	return String(battle.get("tactics", {}).get(code, ""))


## The arm a unit's tactics are listed under: horse and archers by the share of its people, else
## foot; "" for a unit of guns, which has none.
static func arm_of(repo: DataRepository, state: GameState, code: String) -> String:
	if BattleLines.is_shooter(repo, state, code):
		return "" if BattleRanged.flat(repo, state, code) else BattleTactics.ARCHERS
	var mounted := BattleCharge.mounted_share(repo, state, code) >= int(repo.bal("battle_context_arm_threshold_permille"))
	return BattleTactics.HORSE if mounted else BattleTactics.FOOT


## What `code`, a unit with a tactic, does today: `{kind, task_id, reason}`. Its tactic says whether it
## attacks or holds. When none of either side's units that can strike attacks, the side that came to
## attack goes forward in the tactics it has, or the lines would stand for ever.
static func action(repo: DataRepository, state: GameState, battle: Dictionary, code: String) -> Dictionary:
	var tactic := of(battle, code)
	var kind := String(repo.battle_tactics[tactic]["stance"])
	var reason := Msg.make("battle.reason.tactic", {"tactic": tactic})
	if kind == "hold" and code in battle["att"] and __nobody_attacks(repo, state, battle):
		kind = "attack"
		reason = Msg.make("battle.reason.must_attack")
	if kind == "attack" and not "attack" in BattleRules.legal_actions(repo, state, int(battle["id"]), BattleRules.side_of(battle, code), code):
		kind = "hold"
		reason = Msg.make("battle.reason.attack_barred")
	return {"kind": kind, "task_id": "", "reason": reason}


static func __nobody_attacks(repo: DataRepository, state: GameState, battle: Dictionary) -> bool:
	for code: String in battle["att"] + battle["def"]:
		var tactic := of(battle, code)
		var stance := BattleOrders.kind(battle, BattleRules.side_of(battle, code)) if tactic == "" \
			else String(repo.battle_tactics[tactic]["stance"])
		if stance == "attack" and __can_strike(repo, state, battle, code):
			return false
	return true


static func __can_strike(repo: DataRepository, state: GameState, battle: Dictionary, code: String) -> bool:
	var cell := BattleLines.cell_of(battle, code)
	return not cell.is_empty() and not battle.get("reserves", {}).has(code) and BattleEngagement.stands(repo, state, battle, code) \
		and (int(cell["line"]) == BattleCells.FRONT or BattleLines.is_shooter(repo, state, code))


## Whether `code` acts on its tactic today against `foe`, the block it fights.
static func acts(repo: DataRepository, state: GameState, battle: Dictionary, code: String, foe: String) -> bool:
	var tactic := of(battle, code)
	if tactic == "charge":
		return BattleCharge.charging(repo, state, battle, code, foe)
	return BattleTactics.acts(repo, tactic, BattleLines.open_side(battle, foe),
		BattleCharge.ready_day(state, battle, code) if battle.has("joined_day") else 0, state.absolute_day())


## The strength factor of `code`'s tactic against `foe`, for BattleStrength. A foe who leaves is
## chased out of any order: no tactic counts there.
static func factor(repo: DataRepository, state: GameState, battle: Dictionary, code: String, foe: String) -> Dictionary:
	var own := of(battle, code)
	var chase := BattleEngagement.leaving(state, battle, foe)
	return {"source": "tactic:" + own, "category": "action",
		"permille": 1000 if chase else BattleTactics.strength_permille(repo, own, of(battle, foe), acts(repo, state, battle, code, foe)),
		"reason": Msg.make("battle.reason.tactic", {"tactic": own})}


## The horse of the second line who ride out today at the flank or the rear, code -> the foe they
## strike: the nearest by file of the foe's front that is in a fight and has a side open.
static func rides(repo: DataRepository, state: GameState, battle: Dictionary) -> Dictionary:
	var out := {}
	for code: String in battle.get("tactics", {}):
		var cell := BattleLines.cell_of(battle, code)
		if not code in battle["att"] + battle["def"] or cell.is_empty() or int(cell["line"]) != BattleCells.SECOND \
				or not repo.battle_tactics[of(battle, code)]["needs_open_side"]:
			continue
		var target := __open_foe(repo, state, battle, code, int(cell["file"]))
		if target != "" and acts(repo, state, battle, code, target):
			out[code] = target
	return out


## The horse that ride out in the round this day ends with, code -> the foe they ride at: by their tactic,
## or on a charge where they have none. Read while the day runs, the morning of the day the lines close
## included; nothing is written. A chase or a storm has no such ride. `fights`: the day's
## (BattleEngagement.pairs) where the caller has them; before the lines close they are not yet his to have.
static func riding_out(repo: DataRepository, state: GameState, battle: Dictionary, fights: Array[Dictionary] = []) -> Dictionary:
	var out := {}
	if String(battle.get("town", "")) != "":
		return out
	var met := battle
	if not battle.has("joined_day"):
		if not BattleDeployment.closes_today(repo, state, battle):
			return out
		met = battle.duplicate()
		met["joined_day"] = state.absolute_day()
	for pair: Dictionary in fights if battle.has("joined_day") and not fights.is_empty() else BattleEngagement.pairs(repo, state, met):
		if pair["kind"] != "line":
			continue
		for side: String in BattleSystem.SIDES:
			var foe := BattleEngagement.faced(pair, side)
			for code: String in BattlePairs.fighters(pair, side):
				var tactic := of(met, code)
				var rides_at := BattleCharge.charging(repo, state, met, code, foe) if tactic in ["", "charge"] \
					else bool(repo.battle_tactics[tactic]["needs_open_side"]) and acts(repo, state, met, code, foe)
				if rides_at:
					out[code] = foe
	return out


static func __open_foe(repo: DataRepository, state: GameState, battle: Dictionary, code: String, file: int) -> String:
	var best := ""
	var best_key: Array = []
	for foe: String in battle["def" if code in battle["att"] else "att"]:
		if not BattleLines.open_side(battle, foe) or BattleLines.opposite(battle, foe) == "" \
				or not BattleEngagement.stands(repo, state, battle, foe):
			continue
		var at := int(BattleLines.cell_of(battle, foe)["file"])
		var key := [absi(at - file), at]
		if best == "" or key < best_key:
			best = foe
			best_key = key
	return best


## Per mille of its strength each unit of `battle` keeps while a foe strikes its flank, by its tactic.
static func flanked(repo: DataRepository, battle: Dictionary) -> Dictionary:
	var out := {}
	for code: String in battle.get("tactics", {}):
		out[code] = BattleTactics.flanked_permille(repo, of(battle, code))
	return out
