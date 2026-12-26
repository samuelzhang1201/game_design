class_name MonthLetters
extends RefCounted
## The letters of the month's close: the houses that began to withhold their dues, the
## Steward's report and the Marshal's. Each opens with sentences that say what happened, whether
## anything needs the king, and what; the figures follow. What needs him is decided by the
## kernel's own lines in data/: the council's concerns (ConcernScanner) for the Steward, the
## days in hand and the state of the lines for the Marshal.
## A sentence is a fact with no label: the screens print it alone. MissiveLog files the letters.

## The concerns the Steward writes of, by what each is told as (data/council/concerns.csv).
const STEWARD_MATTERS := {
	"treasury_months": "letter.steward.treasury_months",
	"treasury": "letter.steward.treasury",
	"treasury_bond": "letter.steward.treasury_bond",
	"grain": "letter.steward.grain",
	"grain_bond": "letter.steward.grain_bond",
	"grain_bond_counted": "letter.steward.grain_bond_counted",
}
## Whose house it is, of the king's own family (the roles of KINSFOLK).
const KIN := {"char_princess": "letter.kin.char_princess", "char_queen": "letter.kin.char_queen"}
const KINSFOLK := "family"

## What the Marshal's report says of a regiment in trouble, the gravest first.
const EMPTY := "empty"
const HUNGRY := "hungry"
const CUT := "cut"
const FRONT := "front"
const UNFED := "unfed"
const MARSHAL_MATTERS := {
	EMPTY: "letter.marshal.empty",
	HUNGRY: "letter.marshal.hungry",
	CUT: "letter.marshal.cut",
	FRONT: "letter.marshal.front",
	UNFED: "letter.marshal.unfed",
}


static func __sentence(key: String, said: Dictionary) -> Missive.Fact:
	return Missive.Said.new(key, "", said)


## The report's opening: a sentence for each of `matters` (messages), or `well` when there is none.
static func __opening(matters: Array[Dictionary], well: Dictionary) -> Array[Missive.Fact]:
	var out: Array[Missive.Fact] = []
	for i in matters.size():
		out.append(__sentence("needs_%d" % i,
			Msg.make("letter.report.needs" if i == 0 else "letter.report.needs_too", {"matter": matters[i]})))
	if out.is_empty():
		out.append(__sentence("well", well))
	return out


static func __title(key: String, tick: int) -> Dictionary:
	return Msg.make(key, {"season": Calendar.season_name(tick),
		"month": Calendar.MONTH_ORDINALS[Calendar.month_ordinal_in_season(tick) - 1], "year": Calendar.year_of(tick)})


static func __home(repo: DataRepository, state: GameState) -> MapTarget:
	return MapTargets.on_map(repo, MapTarget.province(MapManors.home_province(repo, state)))


## The houses that began to withhold their dues this month, one letter: for each, what it kept
## back and why, whose house it is when it is the king's family's, what the king can do, and its
## purse, exact (HouseContract.purse_known reads it). The orders are the king's two answers.
static func dues_withheld(repo: DataRepository, state: GameState, families: Array) -> Missive:
	var facts: Array[Missive.Fact] = []
	var orders: Array[OrderOffer] = []
	var province := ""
	for family: String in families:
		var kept := __withheld_said(repo, state, family)
		var kin := __kin_of(state, family)
		if kin != "":
			kept = Msg.make("letter.dues.of_kin", {"kept": kept, "kin": Msg.make(String(KIN[kin]), {"character": kin})})
		facts.append(__sentence("withheld@" + family, kept))
		facts.append(__sentence("choice@" + family, __choice_said(repo, state, family)))
		var voice := MapManors.house_voice(repo, state, family)
		if voice in state.council.values():
			facts.append(__sentence("talk@" + family, Msg.make("letter.dues.talk", {"character": voice})))
		facts.append(Missive.Exact.new("purse@" + family, Msg.make("letter.label.house_purse", {"house": family}),
			HouseContract.purse_of(state, family)))
		orders.append(OrderOffer.make("DUES_PRESS", {"house": family}, Msg.make("letter.order.dues_press", {"house": family})))
		orders.append(OrderOffer.make("DUES_FORGIVE", {"house": family}, Msg.make("letter.order.dues_forgive", {"house": family})))
		if province == "":
			province = MissiveWriter.house_province(repo, state, family)
	return Missive.new("dues", "truth", state.absolute_day(),
		MapTargets.on_map(repo, MapTarget.province(province)),
		Msg.make("letter.title.dues"), facts, orders)


## What the house kept back of its month's dues, and why: its regard, or its faction.
static func __withheld_said(repo: DataRepository, state: GameState, family: String) -> Dictionary:
	var gold := 0
	var for_party := false
	for entry in HouseBook.of(state, family).log:
		if entry.kind == HouseBook.DUES:
			gold = int(entry.delta)
			for_party = Msg.key_of(entry.reason) == "house.reason.withheld_for_party"
	var month: HouseContract.Month = RealmEconomy.purses(repo, state).houses.get(family)
	var said := {"house": family, "gold": Msg.num(gold),
		"dues": Msg.num(maxi(month.dues if month != null else 0, gold))}
	if for_party:
		return Msg.make("letter.dues.party", said)
	said["regard_signed"] = HouseContract.regard(repo, state, family)
	return Msg.make("letter.dues.regard", said)


## The king's two answers and what each brings, as the kernel would settle them today.
static func __choice_said(repo: DataRepository, state: GameState, family: String) -> Dictionary:
	var book := HouseBook.of(state, family)
	var press := Msg.make("letter.dues.press_empty")
	if book.purse > 0:
		press = Msg.make("letter.dues.press", {"gold": Msg.num(mini(book.unpaid, book.purse)),
			"lost": absi(int(repo.bal("house_memory_press")))})
	var worth := HouseContract.forgive_worth(repo, state, family)
	return Msg.make("letter.dues.choice", {"press": press,
		"forgive": Msg.make("letter.dues.forgive", {"worth": worth}) if worth > 0 else Msg.make("letter.dues.forgive_small")})


## The living member of the king's own family born to the house, "" for none.
static func __kin_of(state: GameState, family: String) -> String:
	for who: String in KIN:
		var one: Character = state.characters.get(who)
		if one != null and one.category == KINSFOLK and one.family_name == family and not MilitaryRoster.is_dead(state, who):
			return who
	return ""


## The Steward's figures of the settled month: the tax of the provinces the crown controls and
## the change against the last report, the dues the houses still owe, and a line a province.
## What he says of them comes with the council's concerns (steward_judges).
static func steward(repo: DataRepository, state: GameState, tick: int) -> Missive:
	var facts: Array[Missive.Fact] = []
	var total := 0
	for code: String in MapManors.controlled_provinces(repo, state):
		var p := RealmEconomy.province(repo, state, code)
		var people := RealmEconomy.figure(repo, state, "economy.provinces.%s.rural_population" % code) \
			+ RealmEconomy.figure(repo, state, "economy.provinces.%s.urban_population" % code)
		total += p.tax
		facts.append(Missive.Said.new("province@" + code, Msg.make("letter.label.province", {"province": code}),
			Msg.make("letter.steward.province", {"tax": Msg.num(p.tax), "strategic": Msg.num(p.strategic),
				"civil": Msg.num(p.civil), "people": Msg.num(people)})))
	var owed := 0
	for family: String in state.houses:
		owed += HouseBook.of(state, family).unpaid
	if owed > 0:
		facts.push_front(Missive.Exact.new("dues_owed", Msg.make("letter.label.dues_owed"), owed))
	var last := MissiveLog.newest_with(state, "tax_total")
	if last != null:
		facts.push_front(Missive.Said.new("tax_change", Msg.make("letter.label.tax_change"),
			Msg.make("letter.gold_change", {"gold_signed": total - (last.fact as Missive.Exact).exact})))
	facts.push_front(Missive.Exact.new("tax_total", Msg.make("letter.label.tax_total"), total))
	return Missive.new("monthly", "truth", state.absolute_day(), __home(repo, state),
		# Titled by the MONTH, not just the season —
		# three months a season would share "Steward's report — Spring, Year 1".
		__title("letter.title.monthly", tick), facts)


## Opens the Steward's report, not yet filed, with what he says: the matters of his among the
## month's `concerns` (ConcernScanner.scan, the gravest first), or that nothing needs the king.
static func steward_judges(state: GameState, letter: Missive, concerns: Array) -> void:
	var matters: Array[Dictionary] = []
	for concern: Dictionary in concerns:
		if STEWARD_MATTERS.has(concern["told"]):
			matters.append(Msg.make(String(STEWARD_MATTERS[concern["told"]]), {"day": concern["day"]} if concern.has("day") \
				else {"value": Msg.num(int(concern["value"])), "line": Msg.num(int(concern["line"]))}))
	var facts := __opening(matters, Msg.make("letter.steward.well",
		{"gold": Msg.num(int(state.metrics["treasury"])), "grain": Msg.num(int(state.metrics["grain"]))}))
	facts.append_array(letter.facts)
	letter.facts = facts


## The Marshal's month, of SupplyLines.settle_month's `rows`: what he says of the regiments'
## food, what the lines cost, and a line for each land regiment in trouble, in the field or on a
## supply line — his CLAIM of what arrived, beside days in hand, load, point, rate, road and
## cartage. The regiments their own town feeds well are one line a town.
static func marshal(repo: DataRepository, state: GameState, tick: int, rows: Array) -> Missive:
	var in_trouble := {}
	for matter: String in MARSHAL_MATTERS:
		in_trouble[matter] = []
	var others: Array = []
	for row: Dictionary in rows:
		(in_trouble.get(__trouble_of(repo, state, row), others) as Array).append(row)
	var matters: Array[Dictionary] = []
	var sorted: Array = []
	for matter: String in MARSHAL_MATTERS:
		var of_it: Array = in_trouble[matter]
		if of_it.is_empty():
			continue
		sorted.append_array(of_it)
		matters.append(Msg.make(String(MARSHAL_MATTERS[matter]), {
			"regiments": MissiveWriter.names_of(of_it.map(func(row: Dictionary) -> String: return row["code"])),
			"days": int(repo.bal("army_supply_low_days")) if matter == HUNGRY else __fewest_days(of_it)}))
	sorted.append_array(others.filter(func(row: Dictionary) -> bool: return __fed_well_at(repo, state, row) == ""))
	var fewest := __fewest_days(rows)
	var facts := __opening(matters, Msg.make("letter.marshal.no_mouths") if fewest == ArmyStores.NO_ONE_EATS \
		else Msg.make("letter.marshal.well", {"days": fewest}))
	facts.append_array(__supply_costs(rows))
	for row: Dictionary in sorted:
		facts.append(Missive.Said.new("days@" + String(row["code"]), Msg.make("letter.label.regiment", {"regiment": String(row["code"])}),
			__regiment_said(repo, state, row)))
	facts.append_array(__towns_that_feed(repo, state, others))
	return Missive.new("supply_month", "truth", state.absolute_day(), __home(repo, state),
		__title("letter.title.supply_month", tick), facts)


## The town of ours that feeds a regiment in quarters, no wagon sent to it this month; "" for one
## on a line, in the field or with nobody left.
static func __fed_well_at(repo: DataRepository, state: GameState, row: Dictionary) -> String:
	if row["town"] != "" or int(row["claimed"]) > 0 or int(row["fee"]) > 0 or int(row["days"]) == ArmyStores.NO_ONE_EATS:
		return ""
	return SupplyLines.home_town(repo, state, String(row["code"]))


## A line a town that feeds the regiments of `rows` in quarters: how many, and the fewest days one has.
static func __towns_that_feed(repo: DataRepository, state: GameState, rows: Array) -> Array[Missive.Fact]:
	var quartered := {}
	for row: Dictionary in rows:
		var town := __fed_well_at(repo, state, row)
		if town != "":
			(quartered.get_or_add(town, []) as Array).append(row)
	var facts: Array[Missive.Fact] = []
	for town: String in quartered:
		facts.append(Missive.Said.new("fed@" + town, Msg.make("letter.label.fed_town", {"town": town}),
			Msg.make("letter.marshal.town_feeds", {"count": Msg.make("words.regiments", {"n": quartered[town].size()}),
				"days": __fewest_days(quartered[town])})))
	return facts


static func __fewest_days(rows: Array) -> int:
	return rows.reduce(func(least: int, row: Dictionary) -> int: return mini(least, int(row["days"])), ArmyStores.NO_ONE_EATS)


## What is wrong with a regiment's food, one of MARSHAL_MATTERS, or "": nothing left, or under
## army_supply_low_days in hand (ArmyStores.hunger_day takes morale for both); its line stopped; or it stands where no town feeds it, on no line, with less than
## lasts to the next report.
static func __trouble_of(repo: DataRepository, state: GameState, row: Dictionary) -> String:
	var code := String(row["code"])
	var days := int(row["days"])
	if days == ArmyStores.NO_ONE_EATS:
		return ""
	var entry := Regiment.of(state, code)
	if entry.supplies <= 0:
		return EMPTY
	if days < int(repo.bal("army_supply_low_days")):
		return HUNGRY
	match SupplyLines.state_of(state, code):
		SupplyLines.CUT:
			return CUT
		SupplyLines.FRONT:
			return FRONT
	if row["town"] == "" and days < Calendar.DAYS_PER_TICK and SupplyLines.home_town(repo, state, code) == "" \
			and entry.order != ArmySystem.ORDER_MARCH and not entry.tie.captured:
		return UNFED
	return ""


## The month's cartage and purchases, each only when gold was spent or goods bought: the sums, then
## what each house's stock gave.
static func __supply_costs(rows: Array) -> Array[Missive.Fact]:
	var fee := 0
	var buy := 0
	var houses: Dictionary = {}
	for row: Dictionary in rows:
		fee += int(row["fee"])
		buy += int(row["buy"])
		SupplyLines.add_houses(houses, row["bought"])
	var facts: Array[Missive.Fact] = []
	if fee > 0:
		facts.append(Missive.Exact.new("supply_fee", Msg.make("letter.label.supply_fee"), fee))
	if buy > 0:
		facts.append(Missive.Exact.new("supply_buy", Msg.make("letter.label.supply_buy"), buy))
	var names: Array = houses.keys()
	names.sort()
	for house: String in names:
		facts.append(Missive.Exact.new("bought@" + house, Msg.make("letter.label.bought_unheld") if house == "" \
			else Msg.make("letter.label.bought_from_house", {"house": house}), int(houses[house])))
	return facts


## A regiment's line: its days in hand and where its food comes from; with a supply point, or when
## wagons came or were paid this month, also the road's loss, what arrived and the cartage.
static func __regiment_said(repo: DataRepository, state: GameState, row: Dictionary) -> Dictionary:
	var town := String(row["town"]) if repo.burgs.has(String(row["town"])) else ""
	var home := SupplyLines.home_town(repo, state, String(row["code"]))
	var unmanned := int(row["days"]) == ArmyStores.NO_ONE_EATS
	var said := {"days": int(row["days"]), "carry": int(row["carry"]), "where": Msg.make("letter.supply.no_point")}
	if town != "":
		said["where"] = Msg.make("letter.marshal.where", {"town": town, "times": "%.1f" % (float(int(row["rate"])) / 1000.0), "km": int(row["km"])})
	elif home != "":
		said["where"] = Msg.make("letter.marshal.fed_in", {"town": home})
	if town == "" and int(row["claimed"]) == 0 and int(row["fee"]) == 0:
		return Msg.make("letter.marshal.row_none") if unmanned else Msg.make("letter.marshal.row_kept", said)
	@warning_ignore("integer_division")  # whole per cent of the permille
	var lost := int(row.get("loss_permille", RoadLoss.of_length(repo, int(row["km"])))) / 10
	var robbers: Array = row.get("robbers", [])
	said["loss"] = "" if town == "" else (Msg.make("letter.marshal.loss", {"lost": lost}) if robbers.is_empty() \
		else Msg.make("letter.marshal.loss_robbed", {"lost": lost, "items": robbers}))
	said["arrived"] = int(row["claimed"])
	said["fee"] = int(row["fee"])
	return Msg.make("letter.marshal.row_unmanned" if unmanned else "letter.marshal.row", said)
