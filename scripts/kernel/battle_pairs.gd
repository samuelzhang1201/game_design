class_name BattlePairs
extends RefCounted
## Block against block: who fights whom in a day, and what each fight costs. Every front unit fights
## the one opposite; one with nobody opposite strikes the nearest fight on the flank; the second
## line's shooters support the fight before them. Each fight has a draw of its own, so one part of
## the line never thins another's losses. Arithmetic only: BattleSystem draws, applies and reports.


## The day's fights in file order: `{kind, file, att, def, att_flank, def_flank, att_shots,
## def_shots}`, the last four Array[String] (`att_flank`: attackers striking the defender's flank).
## `ready`: the units standing in their cells and free to fight. `attacking`: those of them on the
## attack; a fight none of whose units attacks is not fought. `shooting`: those that can shoot from
## the second line. `flanking`: code -> the foe it is ordered to strike on the flank, which waits
## while a foe stands opposite it or the target's sides are covered. `held`: those kept in reserve,
## who fight only a foe opposite, or one who finds nobody else before him.
static func plan(battle: Dictionary, ready: Array[String], attacking: Array[String],
		shooting: Array[String], flanking := {}, held: Array[String] = []) -> Array[Dictionary]:
	var att := __front(battle, "att", ready)
	var def := __front(battle, "def", ready)
	var pairs: Array[Dictionary] = []
	for file: int in __files():
		if att.has(file) and def.has(file):
			pairs.append(__pair(file, att[file], def[file]))
	if pairs.is_empty():
		var met := __nearest_two(__but(att, held), __but(def, held))
		if met.is_empty():
			return pairs
		pairs.append(met)
	var used := {}
	for pair: Dictionary in pairs:
		used[pair["att"]] = true
		used[pair["def"]] = true
	for side: String in BattleSystem.SIDES:
		for code: String in __in_cell_order(battle, side, ready):
			if used.has(code) or code in held:
				continue
			var cell := BattleLines.cell_of(battle, code)
			var file := int(cell["file"])
			var joined := {}
			var part := "_flank"
			if flanking.has(code) and BattleLines.opposite(battle, code) == "":
				joined = __pair_of(pairs, side, String(flanking[code]))
				if not joined.is_empty() and not BattleLines.open_side(battle, String(flanking[code])):
					joined = {}
			elif int(cell["line"]) == BattleCells.FRONT:
				joined = __nearest(pairs, file)
			elif code in shooting:
				joined = __nearest(pairs, file)
				part = "_shots"
			if not joined.is_empty():
				(joined[side + part] as Array[String]).append(code)
				used[code] = true
	return pairs.filter(func(pair: Dictionary) -> bool:
		return members(pair).any(func(code: String) -> bool: return code in attacking))


## The fights outside a line: each unit of `target_side` that is struck, by code, against all who
## strike it. `kind`: "storm" or "pursuit". `strikes`: `{by, on}`, nearest first; the first who is no
## shooter is the main foe, the others stand beside him, the shooters behind. `file` only numbers them.
static func struck(kind: String, target_side: String, strikes: Array[Dictionary], shooters: Array[String]) -> Array[Dictionary]:
	var side := "def" if target_side == "att" else "att"
	var by := {}
	for strike: Dictionary in strikes:
		(by.get_or_add(strike["on"], []) as Array).append(strike["by"])
	var targets: Array = by.keys()
	targets.sort()
	var out: Array[Dictionary] = []
	for target: String in targets:
		var foes: Array = by[target]
		var hand: Array = foes.filter(func(code: String) -> bool: return not code in shooters)
		var main: String = foes[0] if hand.is_empty() else hand[0]
		var pair := __pair(out.size(), main, target) if side == "att" else __pair(out.size(), target, main)
		pair["kind"] = kind
		for code: String in foes:
			if code != main:
				(pair[side + ("_shots" if code in shooters else "_flank")] as Array[String]).append(code)
		out.append(pair)
	return out


## Every unit in a fight: both blocks, those on the flanks, and the shooters.
static func members(pair: Dictionary) -> Array[String]:
	var out := fighters(pair, "att")
	out.append_array(fighters(pair, "def"))
	out.append_array(pair["att_shots"])
	out.append_array(pair["def_shots"])
	return out


## `side`'s units hand to hand in a fight, who bear its losses.
static func fighters(pair: Dictionary, side: String) -> Array[String]:
	var out: Array[String] = [String(pair[side])]
	out.append_array(pair[side + "_flank"])
	return out


## A fight with its `roll` (0..999) and each member's strength (`powers`): the pair and
## `{att_power, def_power, odds, roll, eff, tier, loss_permille, morale, wounded_share_permille}`.
## A unit of a line struck on the flank fights at its share in `flanked` (code -> per mille), or at
## `battle_flanked_permille` with none there; a shooter counts at
## `battle_reserve_permille`; everyone but the shooters loses at his side's rate of the tier.
static func resolve(repo: DataRepository, pair: Dictionary, powers: Dictionary, roll: int, flanked := {}) -> Dictionary:
	var out := pair.duplicate(true)
	var att_power := __power(repo, pair, "att", powers, flanked)
	var def_power := __power(repo, pair, "def", powers, flanked)
	var odds := BattleRounds.odds_permille(att_power, def_power)
	var eff := BattleRounds.eff_permille(odds, roll, int(repo.bal("battle_variance_permille")))
	var row := BattleRounds.tier_of(repo, eff)
	var loss := {}
	var morale := {}
	for side: String in BattleSystem.SIDES:
		var word := "attacker" if side == "att" else "defender"
		for code: String in fighters(pair, side):
			loss[code] = int(row.get(word + "_loss_permille", 0))
			morale[code] = int(row.get(word + "_morale", 0))
	out.merge({"att_power": att_power, "def_power": def_power, "odds": odds, "roll": roll, "eff": eff,
		"tier": String(row.get("tier", "")), "loss_permille": loss, "morale": morale,
		"wounded_share_permille": int(row.get("wounded_share_permille", 0))}, true)
	return out


static func __power(repo: DataRepository, pair: Dictionary, side: String, powers: Dictionary, flanked: Dictionary) -> int:
	var other := "def" if side == "att" else "att"
	var total := int(powers.get(pair[side], 0))
	if pair["kind"] == "line" and not (pair[other + "_flank"] as Array).is_empty():
		@warning_ignore("integer_division")
		total = total * int(flanked.get(pair[side], int(repo.bal("battle_flanked_permille")))) / 1000
	for code: String in pair[side + "_flank"]:
		total += int(powers.get(code, 0))
	for code: String in pair[side + "_shots"]:
		@warning_ignore("integer_division")
		total += int(powers.get(code, 0)) * int(repo.bal("battle_reserve_permille")) / 1000
	return total


## The day's one outcome for the reports and the siege: the fights' `eff` and `odds`, each weighed
## by the fit men hand to hand in it (`fit`: code -> men), and the tier of that `eff`. {} with none.
static func verdict(repo: DataRepository, resolved: Array[Dictionary], fit: Dictionary) -> Dictionary:
	if resolved.is_empty():
		return {}
	var eff := 0
	var odds := 0
	var men := 0
	for pair: Dictionary in resolved:
		var here := 0
		for side: String in BattleSystem.SIDES:
			for code: String in fighters(pair, side):
				here += int(fit.get(code, 0))
		eff += int(pair["eff"]) * here
		odds += int(pair["odds"]) * here
		men += here
	if men == 0:
		return {}
	@warning_ignore("integer_division")
	eff /= men
	@warning_ignore("integer_division")
	odds /= men
	return {"eff": eff, "odds": odds, "tier": String(BattleRounds.tier_of(repo, eff).get("tier", ""))}


## The files from one end of the line to the other: the order fights are drawn in.
static func __files() -> Array[int]:
	var out := BattleCells.FILES.duplicate()
	out.sort()
	return out


## `side`'s ready front, file -> code.
static func __front(battle: Dictionary, side: String, ready: Array[String]) -> Dictionary:
	var out := {}
	for file: int in __files():
		var code := BattleLines.holder(battle, side, BattleCells.FRONT, file)
		if code in ready:
			out[file] = code
	return out


## `side`'s ready holders of a cell, front line first, each line by file.
static func __in_cell_order(battle: Dictionary, side: String, ready: Array[String]) -> Array[String]:
	var out: Array[String] = []
	for line: int in [BattleCells.FRONT, BattleCells.SECOND]:
		for file: int in __files():
			var code := BattleLines.holder(battle, side, line, file)
			if code in ready:
				out.append(code)
	return out


static func __pair(file: int, att: String, def: String) -> Dictionary:
	var none: Array[String] = []
	return {"kind": "line", "file": file, "att": att, "def": def, "att_flank": none.duplicate(), "def_flank": none.duplicate(),
		"att_shots": none.duplicate(), "def_shots": none.duplicate()}


## The fight of two fronts no file of which is held by both: the two units nearest by file, so
## what is left of two lines never stands past one another. {} when a front is empty.
static func __nearest_two(att: Dictionary, def: Dictionary) -> Dictionary:
	var best := {}
	var least := 0
	for a: int in att:
		for d: int in def:
			if best.is_empty() or absi(a - d) < least:
				least = absi(a - d)
				best = __pair(a, att[a], def[d])
	return best


## `front` without the units of `held`, or the whole of it when it has no others.
static func __but(front: Dictionary, held: Array[String]) -> Dictionary:
	var rest := {}
	for file: int in front:
		if not front[file] in held:
			rest[file] = front[file]
	return front if rest.is_empty() else rest


## The fight nearest to `file`, of two as near the lower.
static func __nearest(pairs: Array[Dictionary], file: int) -> Dictionary:
	var best: Dictionary = pairs[0]
	for pair: Dictionary in pairs:
		if absi(int(pair["file"]) - file) < absi(int(best["file"]) - file):
			best = pair
	return best


## The fight whose block opposite `side` is `target`, {} when it stands in none.
static func __pair_of(pairs: Array[Dictionary], side: String, target: String) -> Dictionary:
	var other := "def" if side == "att" else "att"
	for pair: Dictionary in pairs:
		if pair[other] == target:
			return pair
	return {}
