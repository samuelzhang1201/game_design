class_name HouseContract
extends RefCounted
## The houses of the player's realm and what each owes the crown
## (docs/design/ECONOMY_SYSTEM.md §4): GameState.houses, family ->
## {purse, unpaid, memory, enemy_days, log}. The crown's own house keeps no
## record. A log entry is {tick, kind: "memory"|"dues", delta, reason: Msg}.

## The families of the provinces the player's realm holds now, sorted, without
## the crown's house.
static func houses(repo: DataRepository, state: GameState) -> Array:
	var out: Array = []
	for province: String in __provinces(repo, state):
		var family := MapManors.province_house(repo, state, province)
		if family != "" and family != MapManors.crown(state) and not family in out:
			out.append(family)
	out.sort()
	return out

## Seeds each house that has no record with the gold its towns hold; leaves
## the others alone.
static func ensure(repo: DataRepository, state: GameState) -> void:
	var scale := repo.bal("pack_treasury_scale") * repo.bal("start_lord_gold_scale")
	for family: String in houses(repo, state):
		if state.houses.has(family):
			continue
		var held: Array = []
		for province: String in __provinces(repo, state):
			if MapManors.province_house(repo, state, province) == family:
				held.append(province)
		state.houses[family] = {"purse": int(roundf(WorldLedger.town_treasury(repo, state, held) * scale)),
			"unpaid": 0, "memory": 0, "enemy_days": 0, "log": []}

## How the house feels about the crown, -100..100: its voice's opinion plus
## what it remembers.
static func regard(repo: DataRepository, state: GameState, family: String) -> int:
	var memory := int((state.houses.get(family, {}) as Dictionary).get("memory", 0))
	return clampi(MapManors.house_opinion(repo, state, family) + memory, -100, 100)

## Moves a house's memory by delta, within ±100, and logs it with its reason.
static func remember(repo: DataRepository, state: GameState, family: String, delta: int,
		reason: Dictionary) -> void:
	var h: Dictionary = state.houses[family]
	h["memory"] = clampi(int(h["memory"]) + delta, -100, 100)
	var log: Array = h["log"]
	log.append({"tick": state.tick, "kind": "memory", "delta": delta, "reason": reason})
	var keep := maxi(int(repo.bal("house_log_keep")), 1)
	if log.size() > keep:
		h["log"] = log.slice(log.size() - keep)

## One house's month from its tax, its purse and its regard of the crown:
## {tax, dues, withheld, paid, household, change}, whole gold, each figure
## floored once; the remainder stays with the house. The house owes
## crown_share_permille of its tax, withholds dues_withhold_permille_per_point
## of that for each point of regard below zero (at most dues_withhold_max_permille),
## and its household spends house_household_permille of the rest plus
## house_hoard_permille of the purse above house_hoard_months months of tax.
@warning_ignore("integer_division")  # whole gold, floored once
static func month(repo: DataRepository, tax: int, purse: int, regard: int) -> Dictionary:
	var dues := tax * int(repo.bal("crown_share_permille")) / 1000
	var permille := mini(maxi(-regard, 0) * int(repo.bal("dues_withhold_permille_per_point")),
		int(repo.bal("dues_withhold_max_permille")))
	var withheld := dues * permille / 1000
	var paid := dues - withheld
	var rest := tax - paid
	var hoard := maxi(purse - int(repo.bal("house_hoard_months")) * tax, 0)
	var household := (rest * int(repo.bal("house_household_permille"))
		+ hoard * int(repo.bal("house_hoard_permille"))) / 1000
	return {"tax": tax, "dues": dues, "withheld": withheld, "paid": paid,
		"household": household, "change": rest - household}

## Applies a month of RealmEconomy.purses()["houses"]: each purse moves by its
## change, the withheld gold is added to what is owed, a withholding is logged
## as "dues", and each house's memory fades toward 0 by house_memory_fade.
## Returns the families that began to withhold (they owed nothing before).
static func settle_month(repo: DataRepository, state: GameState, months: Dictionary) -> Array:
	var began: Array = []
	var fade := int(repo.bal("house_memory_fade"))
	for family: String in months:
		var h: Dictionary = state.houses[family]
		var m: Dictionary = months[family]
		var withheld := int(m["withheld"])
		if withheld > 0:
			if int(h["unpaid"]) == 0:
				began.append(family)
			h["unpaid"] = int(h["unpaid"]) + withheld
			(h["log"] as Array).append({"tick": state.tick, "kind": "dues", "delta": withheld,
				"reason": Msg.make("house.reason.withheld",
					{"gold": withheld, "regard": regard(repo, state, family)})})
			var keep := maxi(int(repo.bal("house_log_keep")), 1)
			if (h["log"] as Array).size() > keep:
				h["log"] = (h["log"] as Array).slice((h["log"] as Array).size() - keep)
		h["purse"] = int(h["purse"]) + int(m["change"])
		h["memory"] = int(h["memory"]) - clampi(int(h["memory"]), -fade, fade)
	return began

## Pays `gold` whole gold to a family: the crown's house into lord_gold, a house
## of the realm into its purse (seeded first), any other nothing.
static func pay_in(repo: DataRepository, state: GameState, family: String, gold: int) -> void:
	if gold <= 0:
		return
	if family == MapManors.crown(state):
		state.metrics["lord_gold"] = float(state.metrics.get("lord_gold", 0.0)) + float(gold)
	elif family in houses(repo, state):
		ensure(repo, state)
		state.houses[family]["purse"] = int(state.houses[family]["purse"]) + gold

## Takes up to `gold` from a house of the realm's purse, never below 0; returns
## what it took. Any other family has no purse and gives 0.
static func pay_out(repo: DataRepository, state: GameState, family: String, gold: int) -> int:
	if gold <= 0 or not family in houses(repo, state):
		return 0
	ensure(repo, state)
	var took := mini(gold, int(state.houses[family]["purse"]))
	state.houses[family]["purse"] = int(state.houses[family]["purse"]) - took
	return took

## The house of the realm that `text` names, ignoring case, spaces and a
## leading "House "; "" when none (the crown's own house is none).
static func find(repo: DataRepository, state: GameState, text: String) -> String:
	var want := text.strip_edges().to_lower().trim_prefix("house ").strip_edges()
	for family: String in houses(repo, state):
		if family.to_lower() == want:
			return family
	return ""

## The king presses a house: it hands over what its purse holds of its unpaid
## dues; the rest stays owed. Its memory falls by house_memory_press. Returns
## the gold taken.
static func press(repo: DataRepository, state: GameState, family: String) -> int:
	ensure(repo, state)
	var h: Dictionary = state.houses[family]
	var gold := mini(int(h["unpaid"]), int(h["purse"]))
	h["purse"] = int(h["purse"]) - gold
	h["unpaid"] = int(h["unpaid"]) - gold
	remember(repo, state, family, int(repo.bal("house_memory_press")),
		Msg.make("house.reason.pressed", {"gold": gold}))
	return gold

## The king forgives a house its unpaid dues. Its memory rises by
## house_memory_forgive. Returns the gold struck out.
static func forgive(repo: DataRepository, state: GameState, family: String) -> int:
	ensure(repo, state)
	var h: Dictionary = state.houses[family]
	var gold := int(h["unpaid"])
	h["unpaid"] = 0
	remember(repo, state, family, int(repo.bal("house_memory_forgive")),
		Msg.make("house.reason.forgiven", {"gold": gold}))
	return gold

## What a house of the realm holds; 0 for a family without a record.
static func purse_of(state: GameState, family: String) -> int:
	return int((state.houses.get(family, {}) as Dictionary).get("purse", 0))

static func __provinces(repo: DataRepository, state: GameState) -> Array:
	var out: Array = []
	for code: String in repo.provinces:
		if MapObjects.province_is_players(repo, state, code):
			out.append(code)
	return out
