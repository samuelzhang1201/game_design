class_name HouseContract
extends RefCounted
## The houses of the player's realm and what each owes the crown
## (docs/design/ECONOMY_SYSTEM.md §4): GameState.houses, family ->
## {purse, unpaid, memory, enemy_days, log}. The crown's own house keeps no
## record. A log entry is {tick, kind: "memory"|"dues"|"pay"|"loan"|"aid"|"plot",
## delta, reason: Msg, found?: bool} (log_line; `found` only on a "plot").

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

## The provinces of the player's realm whose manors `family` holds the most
## of (MapManors.controller_of), sorted.
static func provinces_of(repo: DataRepository, state: GameState, family: String) -> Array:
	var out: Array = __provinces(repo, state).filter(
		func(code: String) -> bool: return MapManors.controller_of(repo, state, code) == family)
	out.sort()
	return out

## provinces_of for every holder at once: holder -> its provinces, sorted.
static func provinces_by_holder(repo: DataRepository, state: GameState) -> Dictionary:
	var out := {}
	for code: String in __provinces(repo, state):
		(out.get_or_add(MapManors.controller_of(repo, state, code), []) as Array).append(code)
	for holder: String in out:
		(out[holder] as Array).sort()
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
## what it remembers, with its memory moved by `memory_delta` (within ±100)
## for a regard it would have.
static func regard(repo: DataRepository, state: GameState, family: String, memory_delta := 0) -> int:
	return regards(repo, state, [family], memory_delta)[family]

## The regard of each of `families`, in their order, from one reading of who
## speaks for them, each memory moved by `memory_delta` within ±100: family -> -100..100.
static func regards(repo: DataRepository, state: GameState, families: Array, memory_delta := 0) -> Dictionary:
	var voices := MapManors.house_voices(repo, state, families)
	var out := {}
	for family: String in families:
		var opinion: int = state.characters[voices[family]].opinion if voices.has(family) else 0
		var memory := clampi(int((state.houses.get(family, {}) as Dictionary).get("memory", 0)) + memory_delta,
			-100, 100)
		out[family] = clampi(opinion + memory, -100, 100)
	return out

## A hostile realm's plot reaches the house (ForeignCourts, ECONOMY_SYSTEM.md
## §7): `gold` enters its purse, its memory moves by memory_delta within ±100,
## and its log keeps one "plot" line with the true reason and `found`.
static func paid_by_plot(repo: DataRepository, state: GameState, family: String, gold: int,
		memory_delta: int, reason: Dictionary, found: bool) -> void:
	pay_in(repo, state, family, gold)
	var h: Dictionary = state.houses[family]
	h["memory"] = clampi(int(h["memory"]) + memory_delta, -100, 100)
	log_line(repo, state, family, "plot", gold, reason, {"found": found})

## Moves a house's memory by delta, within ±100, and logs it with its reason.
static func remember(repo: DataRepository, state: GameState, family: String, delta: int,
		reason: Dictionary) -> void:
	var h: Dictionary = state.houses[family]
	h["memory"] = clampi(int(h["memory"]) + delta, -100, 100)
	log_line(repo, state, family, "memory", delta, reason)

## Adds an entry to a house's log, {tick, kind, delta, reason}, keeping the
## newest house_log_keep. Kinds: "memory" (delta in points), "dues" (gold
## withheld), "pay" (gold it paid its men, negative), "loan" (gold it lent
## the crown, negative, or was paid back), "aid" (gold it gave the crown, negative)
## and "plot" (gold a hostile realm paid it, positive, with `found`: whether the
## spymaster learned who paid, paid_by_plot). `extra` adds its fields to the entry.
static func log_line(repo: DataRepository, state: GameState, family: String, kind: String, delta: int,
		reason: Dictionary, extra := {}) -> void:
	var h: Dictionary = state.houses[family]
	var log: Array = h["log"]
	var entry := {"tick": state.tick, "kind": kind, "delta": delta, "reason": reason}
	entry.merge(extra)
	log.append(entry)
	var keep := maxi(int(repo.bal("house_log_keep")), 1)
	if log.size() > keep:
		h["log"] = log.slice(log.size() - keep)

## One house's month from its tax, its purse and its regard of the crown:
## {tax, dues, withheld, for_party, paid, household, change}, whole gold, each figure
## floored once; the remainder stays with the house. The house owes
## crown_share_permille of its tax, withholds dues_withhold_permille_per_point
## of that for each point of regard below zero (at most dues_withhold_max_permille),
## or the `held_permille` its faction asks of it where that is more (`for_party`),
## and its household spends house_household_permille of the rest plus
## house_hoard_permille of the purse above house_hoard_months months of tax.
@warning_ignore("integer_division")  # whole gold, floored once
static func month(repo: DataRepository, tax: int, purse: int, regard: int, held_permille := 0) -> Dictionary:
	var dues := tax * int(repo.bal("crown_share_permille")) / 1000
	var permille := mini(maxi(-regard, 0) * int(repo.bal("dues_withhold_permille_per_point")),
		int(repo.bal("dues_withhold_max_permille")))
	var for_party := held_permille > permille
	var withheld := dues * maxi(permille, held_permille) / 1000
	var paid := dues - withheld
	var rest := tax - paid
	var hoard := maxi(purse - int(repo.bal("house_hoard_months")) * tax, 0)
	var household := (rest * int(repo.bal("house_household_permille"))
		+ hoard * int(repo.bal("house_hoard_permille"))) / 1000
	return {"tax": tax, "dues": dues, "withheld": withheld, "for_party": for_party, "paid": paid,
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
			log_line(repo, state, family, "dues", withheld, Msg.make("house.reason.withheld_for_party", {"gold": withheld}) \
				if bool(m["for_party"]) else Msg.make("house.reason.withheld",
				{"gold": withheld, "regard_signed": regard(repo, state, family)}))
		h["purse"] = int(h["purse"]) + int(m["change"])
		h["memory"] = int(h["memory"]) - clampi(int(h["memory"]), -fade, fade)
	return began

## Whether the family has a purse: a house of the realm, or one with a record
## that held land and lost it. Its purse is its own still: it is paid into and
## paid out of (ECONOMY_SYSTEM.md §4.1), though no tax fills it.
static func has_purse(repo: DataRepository, state: GameState, family: String) -> bool:
	return state.houses.has(family) or family in houses(repo, state)

## Pays `gold` whole gold to a family: the crown's house into lord_gold, a house
## with a purse (has_purse) into it, seeded first; any other nothing.
static func pay_in(repo: DataRepository, state: GameState, family: String, gold: int) -> void:
	if gold <= 0:
		return
	if family == MapManors.crown(state):
		Purses.move(state, "lord_gold", float(gold), Msg.make("world.month.paid_to_house"))
	elif has_purse(repo, state, family):
		if not state.houses.has(family):
			ensure(repo, state)
		state.houses[family]["purse"] = int(state.houses[family]["purse"]) + gold

## Takes up to `gold` from a house's purse (has_purse), never below 0; returns
## what it took. Any other family gives 0.
static func pay_out(repo: DataRepository, state: GameState, family: String, gold: int) -> int:
	if gold <= 0 or not has_purse(repo, state, family):
		return 0
	if not state.houses.has(family):
		ensure(repo, state)
	var took := mini(gold, int(state.houses[family]["purse"]))
	state.houses[family]["purse"] = int(state.houses[family]["purse"]) - took
	return took

## The occasions the king may ask the houses for an aid on (ECONOMY_SYSTEM.md
## §6.2): the three of custom and "other", outside it.
const AID_OCCASIONS := ["knight", "ransom", "marriage", "other"]

## The occasion as the screens name it, a message.
static func aid_occasion_word(occasion: String) -> Dictionary:
	return Msg.make("aid.occasion." + occasion)

## Why the crown may not ask an aid for `occasion` now, or Msg.ok(): not an
## occasion; a custom one asked already this reign; the knighting before
## aid_knight_from_tick; ransom and marriage, which the game has no event for yet.
static func aid_refusal(repo: DataRepository, state: GameState, occasion: String) -> Dictionary:
	if not occasion in AID_OCCASIONS:
		return Msg.make("order.refused.bad_occasion", {"occasion": occasion})
	if occasion in state.aids_asked:
		return Msg.make("order.refused.aid_asked", {"occasion": aid_occasion_word(occasion)})
	if occasion == "ransom" or occasion == "marriage" \
			or (occasion == "knight" and state.tick < int(repo.bal("aid_knight_from_tick"))):
		return Msg.make("order.refused.aid_not_yet", {"occasion": aid_occasion_word(occasion)})
	return Msg.ok()

## Each house pays aid_permille of its year's tax (Calendar.TICKS_PER_YEAR
## months of the tax CrownLoans reads), floored, as far as its purse goes, into
## the treasury: one ledger line and one "aid" log line per house. A house gives
## what the ledger's line put into the treasury, so what the chest cannot take
## stays in its purse. A custom occasion is recorded in aids_asked; "other"
## costs every house aid_memory_outside. Returns the gold.
@warning_ignore("integer_division")  # whole gold, floored once
static func ask_aid(repo: DataRepository, state: GameState, occasion: String) -> int:
	ensure(repo, state)
	var by_house: Dictionary = RealmEconomy.realm(repo, state)["by_house"]
	var total := 0
	for family: String in houses(repo, state):
		var why := Msg.make("world.reason.aid", {"house": family, "occasion": aid_occasion_word(occasion)})
		var year := int(by_house.get(family, 0)) * Calendar.TICKS_PER_YEAR
		var due := mini(year * int(repo.bal("aid_permille")) / 1000, purse_of(state, family))
		if due > 0:
			var line := WorldLedger.apply(repo, state, "metrics.treasury", float(due), why, "aid:" + family, true)
			var gold := pay_out(repo, state, family, int(line.delta))
			if gold > 0:
				log_line(repo, state, family, "aid", -gold, why)
			total += gold
		if occasion == "other":
			remember(repo, state, family, int(repo.bal("aid_memory_outside")),
				Msg.make("house.reason.aid_outside", {"occasion": aid_occasion_word(occasion)}))
	if occasion != "other":
		state.aids_asked.append(occasion)
	return total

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

## The king forgives a house its unpaid dues: they are struck out and its
## memory rises by forgive_worth. Returns the gold struck out.
static func forgive(repo: DataRepository, state: GameState, family: String) -> int:
	ensure(repo, state)
	var worth := forgive_worth(repo, state, family)
	var h: Dictionary = state.houses[family]
	var gold := int(h["unpaid"])
	h["unpaid"] = 0
	remember(repo, state, family, worth, Msg.make("house.reason.forgiven", {"gold": gold}))
	return gold

## What forgiving the house's unpaid dues now adds to its memory:
## house_memory_forgive for each month of its dues struck out, in proportion
## and floored, at most house_memory_forgive_max: a small debt buys little.
## A house with no dues this month (it holds no land) is owed the most.
@warning_ignore("integer_division")  # whole points, floored once
static func forgive_worth(repo: DataRepository, state: GameState, family: String) -> int:
	var gold := int((state.houses.get(family, {}) as Dictionary).get("unpaid", 0))
	var month_dues := int((RealmEconomy.purses(repo, state)["houses"] as Dictionary)
		.get(family, {}).get("dues", 0))
	var most := int(repo.bal("house_memory_forgive_max"))
	return most if month_dues <= 0 \
		else mini(int(repo.bal("house_memory_forgive")) * gold / month_dues, most)

## The day's count of enemy days, once per house: a day counts when a province
## of the house's (__house_left) holds a foe and no regiment of the king's
## (__guarded_provinces). Any other day sets the count back to 0. After
## house_undefended_days counted days the house's memory falls by
## house_memory_undefended and the count starts again.
static func step_day(repo: DataRepository, state: GameState) -> void:
	var foes := foe_provinces(repo, state)
	var stood: Dictionary = {}
	if not foes.is_empty():
		var held := __guarded_provinces(repo, state)
		for province: String in foes:
			if not held.has(province):
				stood[__house_left(repo, state, province)] = true
	for family: String in state.houses:
		var h: Dictionary = state.houses[family]
		if not stood.has(family):
			h["enemy_days"] = 0
			continue
		h["enemy_days"] = int(h["enemy_days"]) + 1
		if int(h["enemy_days"]) >= int(repo.bal("house_undefended_days")):
			h["enemy_days"] = 0
			remember(repo, state, family, int(repo.bal("house_memory_undefended")),
				Msg.make("house.reason.undefended"))

## What the player knows of a house's purse: the newest Steward's letter
## (highest id) that states it, {fact, day, column}; with none, a word by the
## purse against the month's tax, {band: "poor"|"sound"|"rich"}.
static func purse_known(repo: DataRepository, state: GameState, family: String) -> Dictionary:
	var best: Dictionary = {}
	for m: Dictionary in state.missives:
		if best.is_empty() or int(m["id"]) > int(best["id"]):
			for f: Dictionary in m["facts"]:
				if String(f["key"]) == "purse@" + family:
					best = {"id": int(m["id"]), "fact": f, "day": int(m["day"]), "column": String(m["column"])}
	if not best.is_empty():
		best.erase("id")
		return best
	var purse := purse_of(state, family)
	var tax := int((RealmEconomy.realm(repo, state)["by_house"] as Dictionary).get(family, 0))
	var band := "sound"
	if purse < int(repo.bal("house_purse_poor_months")) * tax or (tax == 0 and purse == 0):
		band = "poor"
	elif purse > int(repo.bal("house_purse_rich_months")) * tax and tax > 0:
		band = "rich"
	return {"band": band}

## What a house of the realm holds; 0 for a family without a record.
static func purse_of(state: GameState, family: String) -> int:
	return int((state.houses.get(family, {}) as Dictionary).get("purse", 0))

static func __provinces(repo: DataRepository, state: GameState) -> Array:
	var out: Array = []
	for code: String in repo.provinces:
		if MapObjects.province_is_players(repo, state, code):
			out.append(code)
	return out

## The provinces where a regiment of the king's stands, as keys: one with living
## men and not captured. A town's own militia is not the king's.
static func __guarded_provinces(repo: DataRepository, state: GameState) -> Dictionary:
	var out: Dictionary = {}
	var at := LedgerLinks.regiment_provinces(repo, state)
	for code: String in at:
		if ArmySystem.living_count(repo, state, code) > 0 and TownMilitia.town_of(state, code) == "" \
				and not (state.regiments.has(code) and (state.regiments[code] as Regiment).tie_read().captured):
			out[String(at[code]["province"])] = true
	return out

## The house an undefended province of the realm is charged to: the one that
## controls it, and when an enemy does, the one it belongs to by name
## (MapManors.province_house), which keeps its record though it may hold no
## manor any more. The crown's own house has no record, so a province of its
## own, held or taken, is charged to nobody.
static func __house_left(repo: DataRepository, state: GameState, province: String) -> String:
	var holder := MapManors.controller_of(repo, state, province)
	if holder == MapManors.crown(state) or holder in houses(repo, state):
		return holder
	return MapManors.province_house(repo, state, province)

## The provinces of the player's realm that hold a foe column with men under
## arms; an enemy garrison holding a town of the realm counts.
static func foe_provinces(repo: DataRepository, state: GameState) -> Array:
	var out: Array = []
	for code: String in state.foes:
		if ArmySystem.living_count(repo, state, code) <= 0:
			continue
		var province := LedgerLinks.province_now(repo, state, {"regiment_code": code})
		if province != "" and not province in out and MapObjects.province_is_players(repo, state, province):
			out.append(province)
	return out
