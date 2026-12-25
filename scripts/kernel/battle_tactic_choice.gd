class_name BattleTacticChoice
extends RefCounted
## Choosing the tactics of a field battle. Once in the stand-off, after the parley and on its day, each
## commander picks for his unit (BattleTactics.choose). Where the king attends, the day stops and he
## may pick others for his own, with one hint of what the foe means to do. Then they are final: written
## to `battle.conduct.tactics` once a unit, and again only for a unit that joins later, by its own commander.

const KIND := "tactics"
## The answer that takes every unit's own commander's pick. Any other answer names the tactic of each
## unit of the crown that has a choice: "<unit>=<tactic>", joined by commas.
const AS_PICKED := "commanders"


## The choice may be made now: a field battle's lines stand, on both sides at least one unit of them,
## and have not closed.
static func due(repo: DataRepository, battle: Battle) -> bool:
	if not BattleDeployment.standoff_on(repo, battle) or battle.rounds != 0 or battle.ground.joined_day >= 0 \
			or battle.flight.routed_side != "" or (battle.talk.rites != null and battle.talk.rites.pending != null):
		return false
	return BattleSystem.SIDES.all(func(side: String) -> bool: return (battle.side(side).units as Array).any(
		func(code: String) -> bool: return BattleDeployment.formed(battle, code)))


## Today's choice for `battle_id`: BLOCKED while the king has it, else
## NONE, with a tactic written for every unit that had none.
static func offer(repo: DataRepository, state: GameState, battle_id: int) -> Progress:
	var battle := BattleSystem.edit_by_id(state, battle_id)
	if battle == null or battle.town != "" or not (battle.conduct.tactics != null or due(repo, battle)):
		return Progress.new(Progress.NONE)
	if battle.conduct.tactics == null:
		battle.conduct.tactics = {}
	var mine := crown_units(repo, state, battle)
	for code: String in battle.att.units + battle.def.units:
		if not code in mine:
			__settle(repo, state, battle, code)
	var first := not mine.is_empty() and not mine.any(func(code: String) -> bool: return battle.conduct.tactics.has(code))
	if first and not battle.ground.joined_day >= 0 and KingSystem.attends(repo, state, battle):
		if battle.conduct.hint == null:
			__draw_hint(repo, state, battle)
		return Progress.new(Progress.BLOCKED, {"token": "tactics:%d:%d" % [battle_id, state.absolute_day()],
			"kind": KIND, "battle_id": battle_id, "choices": [AS_PICKED], "selected": ""})
	for code: String in mine:
		__settle(repo, state, battle, code)
	return Progress.new(Progress.NONE)


## The king's answer to the choice that waits on `token`: `accepted`, with every tactic written, or
## `invalid` with a reason, with nothing written.
static func choose(repo: DataRepository, state: GameState, token: String, choice: String) -> DecisionReply:
	var battle := BattleSystem.edit_by_id(state, int(token.get_slice(":", 1)))
	if battle == null:
		return DecisionReply.new(DecisionReply.STALE)
	var mine := crown_units(repo, state, battle)
	var named := {}
	for code: String in mine:
		named[code] = pick(repo, state, battle, code)
	if choice != AS_PICKED:
		for part: String in choice.split(",", false):
			var code := part.get_slice("=", 0)
			var tactic := part.get_slice("=", 1)
			if not code in mine:
				return DecisionReply.new(DecisionReply.INVALID, Msg.make("battle.tactic.refused.not_yours"))
			var offered := options(repo, state, battle, code).filter(func(row: DecisionView.TacticOption) -> bool: return row.tactic == tactic)
			if offered.is_empty():
				return DecisionReply.new(DecisionReply.INVALID, Msg.make("battle.tactic.refused.other_arm"))
			if not Msg.is_ok(offered[0].reason):
				return DecisionReply.new(DecisionReply.INVALID, offered[0].reason)
			named[code] = tactic
	for code: String in mine:
		battle.conduct.tactics[code] = named[code]
	return DecisionReply.new()


## The crown's own units in `battle` that have tactics to choose from, in code order.
static func crown_units(repo: DataRepository, state: GameState, battle: Battle) -> Array[String]:
	var out: Array[String] = []
	for code: String in battle.att.units + battle.def.units:
		if state.regiments.has(code) and BattleTacticUse.arm_of(repo, state, code) != "":
			out.append(code)
	out.sort()
	return out


## The tactics of `code`'s arm, each with its code and why it cannot be taken today.
static func options(repo: DataRepository, state: GameState, battle: Battle, code: String) -> Array[DecisionView.TacticOption]:
	var out: Array[DecisionView.TacticOption] = []
	var open := __side_open(battle, code)
	var legal := BattleRules.legal_actions(repo, state, battle.id, BattleRules.side_of(battle, code), code)
	for tactic: String in BattleTactics.of_arm(repo, BattleTacticUse.arm_of(repo, state, code)):
		var reason := Msg.ok()
		if repo.battle_tactics[tactic]["needs_open_side"] and not open:
			reason = Msg.make("battle.tactic.refused.no_open_side")
		elif tactic == "charge" and not "charge" in legal:
			reason = Msg.make("battle.tactic.refused.charge_barred")
		var option := DecisionView.TacticOption.new()
		option.tactic = tactic
		option.reason = reason
		out.append(option)
	return out


## The tactic `code`'s commander picks of himself, "" for a unit with none.
static func pick(repo: DataRepository, state: GameState, battle: Battle, code: String) -> String:
	var offered: Array[String] = []
	for row in options(repo, state, battle, code):
		if Msg.is_ok(row.reason):
			offered.append(row.tactic)
	var stance := BattleOrders.kind(battle, BattleRules.side_of(battle, code))
	return BattleTactics.choose(repo, offered, __faced_arms(repo, state, battle, code),
		__stat(state, UnitRoster.commander_of(state, code), "boldness"), stance)


static func __settle(repo: DataRepository, state: GameState, battle: Battle, code: String) -> void:
	if battle.conduct.tactics.has(code):
		return
	var tactic := pick(repo, state, battle, code)
	if tactic != "":
		battle.conduct.tactics[code] = tactic


## The arms of the foe's front, or of all its units while it has none.
static func __faced_arms(repo: DataRepository, state: GameState, battle: Battle, code: String) -> Array[String]:
	var out: Array[String] = []
	for foe: String in __front(battle, "def" if code in battle.att.units else "att"):
		out.append(BattleTacticUse.arm_of(repo, state, foe))
	return out


static func __front(battle: Battle, side: String) -> Array:
	var front := (battle.side(side).units as Array).filter(func(code: String) -> bool:
		return BattleLines.cell_of(battle, code).get("line", BattleCells.SECOND) == BattleCells.FRONT)
	return battle.side(side).units if front.is_empty() else front


## Whether `code` could ride round its foe: the one opposite has a side open, or, with nobody
## opposite, any of the foe's front has.
static func __side_open(battle: Battle, code: String) -> bool:
	var opposite := BattleLines.opposite(battle, code)
	var foes: Array = [opposite] if opposite != "" else battle.side("def" if code in battle.att.units else "att").units
	return foes.any(func(foe: String) -> bool: return BattleLines.open_side(battle, foe))


## What the crown's commander says of the foe, `battle.conduct.hint` (Battle.Hint), of the largest
## unit of the foe's front that has a tactic. Two draws of the campaign's dice, both always taken.
## Nothing without a commander or such a unit.
static func __draw_hint(repo: DataRepository, state: GameState, battle: Battle) -> void:
	var crown := BattleParley.crown_side(state, battle)
	var by := battle.side(crown).commander
	var unit := ""
	for foe: String in __front(battle, "def" if crown == "att" else "att"):
		if battle.conduct.tactics.has(foe) and (unit == "" or ArmySystem.fit_count(repo, state, foe) > ArmySystem.fit_count(repo, state, unit)):
			unit = foe
	if unit == "" or not state.characters.get(by) is Character:
		return
	var martial := int((state.characters[by] as Character).skills.get("sk_martial", 50))
	var spied := SpySystem.reported_near(repo, state, battle.at())
	var right := state.rng.randi_range(0, 999) < BattleTactics.hint_permille(repo, martial, spied)
	battle.conduct.hint = Battle.Hint.from_dict({"by": by, "unit": unit, "sure": BattleTactics.hint_sureness(repo, martial),
		"tactic": BattleTactics.hinted(repo, battle.conduct.tactics[unit], __side_open(battle, unit), right, state.rng.randi_range(0, 999))})


static func __stat(state: GameState, person: String, key: String) -> int:
	var character: Character = state.characters.get(person) as Character
	return int(character.attributes.get(key, 50)) if character != null else 50
