class_name BattleParley
extends RefCounted
## The parley before a field battle (docs/design/BATTLE_PARLEY.md): when it is due,
## who may ride out as champion, the odds of a duel and what each side's commander
## does. Pure reads: no random draw is made here.

const KIND := "parley"


## "att" or "def": the side holding a unit of the crown (a key of `state.regiments`).
static func crown_side(state: GameState, battle: Dictionary) -> String:
	for code: String in battle.get("att", []):
		if state.regiments.has(code):
			return "att"
	return "def"


## The people who may ride for `side`, sorted by id: each unit's commander when he is a
## character, may command that unit, is not the king and the unit is not royal.
static func champions(repo: DataRepository, state: GameState, battle: Dictionary, side: String) -> Array[String]:
	var out: Array[String] = []
	for code: String in battle.get(side, []):
		var person := UnitRoster.commander_of(state, code)
		if person == "" or person == "you" or out.has(person) or not state.characters.get(person) is Character:
			continue
		if String(Units.row(repo, code, state).get("is_royal", "0")) == "1":
			continue
		if MilitaryCommanders.eligible_for_unit(repo, state, code, person):
			out.append(person)
	out.sort()
	return out


## `a`'s chance per mille of unhorsing `b`, held between the data's floor and ceiling.
static func odds_permille(repo: DataRepository, a: Character, b: Character) -> int:
	var odds := int(repo.bal("duel_odds_base_permille")) \
		+ int(repo.bal("duel_odds_per_martial_permille")) * (__stat(a.skills, "sk_martial") - __stat(b.skills, "sk_martial")) \
		+ int(repo.bal("duel_odds_per_boldness_permille")) * (__stat(a.attributes, "boldness") - __stat(b.attributes, "boldness")) \
		+ int(repo.bal("duel_odds_per_health_permille")) * (__stat(a.attributes, "health") - __stat(b.attributes, "health"))
	return clampi(odds, int(repo.bal("duel_odds_min_permille")), int(repo.bal("duel_odds_max_permille")))


static func __stat(d: Dictionary, key: String) -> int:
	return int(d.get(key, 50))


## The champion of `side` with the best odds against `foe`, ties by id; "" for none.
static func best_against(repo: DataRepository, state: GameState, battle: Dictionary, side: String, foe: String) -> String:
	var against: Character = state.characters.get(foe) as Character
	var best := ""
	var best_odds := -1
	for id: String in champions(repo, state, battle, side):
		var odds := odds_permille(repo, state.characters[id], against)
		if odds > best_odds:
			best = id
			best_odds = odds
	return best


## The champion `side`'s commander sends out unasked, "" for none. The foe's best man is
## the one of highest martial skill (ties by id).
static func calls(repo: DataRepository, state: GameState, battle: Dictionary, side: String) -> String:
	var other := "def" if side == "att" else "att"
	if side != crown_side(state, battle) and __in_cooldown(state, battle, side):
		return ""
	var foe := __best_fighter(state, champions(repo, state, battle, other))
	if foe == "":
		return ""
	var mine := best_against(repo, state, battle, side, foe)
	if mine == "" or odds_permille(repo, state.characters[mine], state.characters[foe]) < int(repo.bal("duel_call_odds_permille")):
		return ""
	var chief: Character = state.characters.get(String(battle.get("commanders", {}).get(side, mine))) as Character
	if chief == null:
		chief = state.characters[mine]
	return mine if __stat(chief.attributes, "boldness") + __stat(chief.attributes, "temper") >= int(repo.bal("duel_call_spirit")) else ""


static func __best_fighter(state: GameState, ids: Array[String]) -> String:
	var best := ""
	for id: String in ids:
		if best == "" or __stat((state.characters[id] as Character).skills, "sk_martial") > __stat((state.characters[best] as Character).skills, "sk_martial"):
			best = id
	return best


## True while an enemy host of `side` has its parley cooldown running.
static func __in_cooldown(state: GameState, battle: Dictionary, side: String) -> bool:
	for code: String in battle.get(side, []):
		var host := String((state.foes.get(code, {}) as Dictionary).get("host", ""))
		if int((state.ai_hosts.get(host, {}) as Dictionary).get("parley_after_day", -1)) > state.absolute_day():
			return true
	return false


## Whether `person` takes up a challenge at `odds`.
static func accepts(repo: DataRepository, state: GameState, person: String, odds: int) -> bool:
	var c: Character = state.characters.get(person) as Character
	return odds >= int(repo.bal("duel_accept_odds_permille")) \
		or (c != null and __stat(c.attributes, "boldness") >= int(repo.bal("council_bold_min")))


## The king stands within the command radius of any crown unit in the battle.
static func king_present(repo: DataRepository, state: GameState, battle: Dictionary) -> bool:
	var radius := int(repo.bal("king_command_radius_m"))
	var king := Vector2(KingSystem.position(state))
	for code: String in battle.get(crown_side(state, battle), []):
		if king.distance_to(Vector2(Units.at_m(repo, state, code))) <= radius:
			return true
	return false


## The parley may be offered now: a formed, unfought field battle of two large lines
## in good order, with a champion on at least one side.
static func due(repo: DataRepository, state: GameState, battle: Dictionary) -> bool:
	if not BattleDeployment.standoff_on(repo, battle) or String(battle.get("town", "")) != "" \
			or int(battle.get("rounds", 0)) != 0 or battle.has("rites") or String(battle.get("routed_side", "")) != "":
		return false
	var formed: Dictionary = battle.get("formed_day", {})
	for side: String in BattleSystem.SIDES:
		var fit := 0
		var any_formed := false
		for code: String in battle.get(side, []):
			if bool(Units.record(state, code).get("battle_retreat", false)) or TownMilitia.town_of(state, code) != "":
				return false
			fit += ArmySystem.fit_count(repo, state, code)
			any_formed = any_formed or formed.has(code)
		if fit < int(repo.bal("parley_min_fit_men")) or not any_formed:
			return false
	return not champions(repo, state, battle, "att").is_empty() or not champions(repo, state, battle, "def").is_empty()
