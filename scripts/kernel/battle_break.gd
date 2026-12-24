class_name BattleBreak
extends RefCounted
## How a battle is decided: a unit breaks by itself, a side is beaten by what it has lost of the
## units it brought, and a field battle nobody wins ends in a draw.


## `code` came to the battle on `side`. It counts there for good, whatever becomes of it.
static func bring(battle: Dictionary, side: String, code: String) -> void:
	var brought: Dictionary = battle.get_or_add("brought", {"att": [], "def": []})
	if not code in brought[side]:
		(brought[side] as Array).append(code)


## Whether `code`'s morale is too low to stand in a battle: it breaks on the day it is in one.
static func worn(repo: DataRepository, state: GameState, code: String) -> bool:
	var r := Units.record(state, code)
	return (r.morale if r != null else 0) <= int(repo.bal("battle_break_morale"))


## Breaks every unit still standing whose morale has fallen to `battle_break_morale`, or which has
## no fit man left, or which a fight of the day routed (`routed`): it leaves its cell and takes to
## the road. Returns them, sorted. One that already withdraws on an order does not break.
static func settle(repo: DataRepository, state: GameState, battle: Dictionary, routed: Array[String] = []) -> Array[String]:
	var out: Array[String] = []
	for code: String in battle["att"] + battle["def"]:
		if BattleEngagement.leaving(state, battle, code):
			continue
		if ArmySystem.fit_count(repo, state, code) <= 0 or code in routed or worn(repo, state, code):
			out.append(code)
	out.sort()
	for code: String in out:
		battle.get_or_add("broken", {})[code] = state.absolute_day()
		BattleLines.release(battle, code)
		var r := Regiment.edit_of(state, code)
		if r != null:
			r.tie_part().withdrawal_cause = "rout"
		if ArmySystem.fit_count(repo, state, code) > 0:
			BattleRetreat.start_retreat(repo, state, code, battle)
	return out


## A side is beaten when half the units it brought have broken, or one of its units has and none is
## left standing. One that met the foe already worn is not among those it brought
## (BattleContacts.start_battle).
static func beaten(repo: DataRepository, state: GameState, battle: Dictionary, side: String) -> bool:
	var brought: Array = battle.get("brought", {}).get(side, battle[side])
	var gone := func(code: String) -> bool: return battle.get("broken", {}).has(code)
	var broken := brought.filter(gone).size()
	if broken > 0 and broken * 2 >= brought.size():
		return true
	return (broken > 0 or (battle[side] as Array).any(gone)) and not (battle[side] as Array).any(
		func(code: String) -> bool: return BattleEngagement.stands(repo, state, battle, code))


## The side that leaves the field beaten today, "" for none. Of two beaten on one day the one with
## more fit men still standing holds the field; of two equal ones the defender does.
static func loser(repo: DataRepository, state: GameState, battle: Dictionary) -> String:
	var att := beaten(repo, state, battle, "att")
	var def := beaten(repo, state, battle, "def")
	if att and def:
		return "def" if __standing(repo, state, battle, "att") > __standing(repo, state, battle, "def") else "att"
	return "att" if att else ("def" if def else "")


static func __standing(repo: DataRepository, state: GameState, battle: Dictionary, side: String) -> int:
	var total := 0
	for code: String in battle[side]:
		if BattleEngagement.stands(repo, state, battle, code):
			total += ArmySystem.fit_count(repo, state, code)
	return total


## Whether a field battle has fought its `battle_max_rounds` with both sides still on the field.
## A storm of a town and a pursuit under way are not capped.
static func draw_due(repo: DataRepository, state: GameState, battle: Dictionary) -> bool:
	return int(battle["rounds"]) >= int(repo.bal("battle_max_rounds")) and String(battle.get("town", "")) == "" \
		and not battle.has("routed_side") and not BattleSystem.SIDES.any(func(side: String) -> bool:
			return (battle[side] as Array).is_empty() or BattleEngagement.side_leaves(state, battle, side))


## A draw: the attackers march off, let go by the defenders for `battle_disengage_days`; the
## defenders hold the field. The caller closes the battle.
static func draw(repo: DataRepository, state: GameState, battle: Dictionary) -> void:
	for code: String in battle["att"]:
		var entry := Units.record(state, code)
		if entry == null or entry.order != ArmySystem.ORDER_MARCH:
			BattleRetreat.fall_back(repo, state, code, battle)
		let_go(repo, state, code, battle["def"])


## A battle that ends lets go of everybody still on his way out of it: nobody carries a withdrawal
## out of the battle he withdrew from.
static func let_leavers_go(repo: DataRepository, state: GameState, battle: Dictionary) -> void:
	for side: String in BattleSystem.SIDES:
		for code: String in battle[side]:
			var entry := Units.record(state, code)
			var tie := entry.tie_read() if entry != null else Regiment.BattleTie.new()
			var fleeing: bool = tie.battle_retreat or battle.get("broken", {}).has(code)
			if tie.holds("battle_retreat") or tie.holds("withdrawal_cause"):
				var held := Regiment.edit_of(state, code)
				held.tie_part().clear("battle_retreat")
				held.tie_part().clear("withdrawal_cause")
			if fleeing and ArmySystem.fit_count(repo, state, code) > 0:
				let_go(repo, state, code, battle["def" if side == "att" else "att"])


## `code` got away from `foes`: it enters no battle for `days`, `battle_disengage_days` unless given.
static func let_go(repo: DataRepository, state: GameState, code: String, foes: Array, days := -1) -> void:
	var entry := Regiment.edit_of(state, code)
	if entry == null:
		return
	var tie := entry.tie_part()
	tie.let_go = foes.duplicate()   # HOLD? let_go (empty when no foe is left)
	tie.let_go_until = state.absolute_day() + (days if days >= 0 else int(repo.bal("battle_disengage_days")))
