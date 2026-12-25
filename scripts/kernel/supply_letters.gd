class_name SupplyLetters
extends RefCounted
## How supply news reaches the king. A regiment that has nothing left to eat and a line that is cut
## write a letter of their own, one a day for each. Everything else is gathered: one letter stays open
## for `supply_letter_days` and grows a line for each piece of news. A letter's title names whom it is
## about, and it offers the supply order that would help (`offers`).

## The events that write a letter of their own, with its title.
const OWN: Dictionary[String, String] = {"empty": "letter.title.supply_empty", "cut": "letter.title.supply_cut"}
## The events about a town, whichever regiment met them.
const OF_TOWNS: Array[String] = ["town_dry", "town_low"]
## The events after which a new supply order can help the regiment.
const HELPED: Array[String] = ["low", "empty", "cut", "front", "cancelled", "order_lost"]
const MOST_NAMES := 3  ## named in a title; of more, the first two and how many follow
const MOST_ORDERS := 3  ## offered under one letter


## Writes a day's supply events (SupplyLines) to the king.
static func file(repo: DataRepository, state: GameState, events: Array) -> void:
	for type: String in OWN:
		var own: Array = events.filter(func(e: Dictionary) -> bool: return e["type"] == type)
		if not own.is_empty():
			MissiveLog.add(repo, state, MissiveWriter.supply_dispatch(repo, state, own))
	var rest: Array = events.filter(func(e: Dictionary) -> bool: return not OWN.has(e["type"]) and not __told(repo, state, e))
	if rest.is_empty():
		return
	var news := MissiveWriter.supply_dispatch(repo, state, rest)
	var open := __open_letter(repo, state)
	if open == null:
		news.supply.gathers = true
		MissiveLog.add(repo, state, news)
	else:
		__grow(repo, state, open, news)


## What the events are about, each once: "<type>@<town or regiment>". The letter keeps it as `about`.
static func about(events: Array) -> Array[String]:
	var out: Array[String] = []
	for e: Dictionary in events:
		var of := "%s@%s" % [e["type"], e["town"] if e["type"] in OF_TOWNS else e["regiment"]]
		if not of in out:
			out.append(of)
	return out


## The title of a letter about `of`: whose trouble it is.
static func title(repo: DataRepository, state: GameState, of: Array) -> Dictionary:
	var names: Array = []
	for one: String in of:
		var code := one.get_slice("@", 1)
		var name := String((repo.burgs.get(code, {}) as Dictionary).get("label", code)) if __is_of_town(one) \
			else String(Units.row(repo, code, state).get("label", code))
		if not name in names:
			names.append(name)
	var who: Variant = names[0]
	if names.size() > MOST_NAMES:
		who = Msg.make("letter.supply.and_more", {"items": names.slice(0, 2), "count": names.size() - 2})
	elif names.size() > 1:
		who = Msg.make("words.and", {"items": names.slice(0, -1), "last": names.back()})
	var types: Array = of.map(func(one: String) -> String: return one.get_slice("@", 0))
	return Msg.make(OWN[types[0]] if OWN.has(types[0]) else "letter.title.supply", {"who": who})


## Where the letter leads on the map: the first town it is about, else its first regiment.
static func subject(repo: DataRepository, state: GameState, of: Array) -> MapTarget:
	for one: String in of:
		if __is_of_town(one):
			return MapTarget.burg(one.get_slice("@", 1))
	return MapTarget.regiment(String(of[0]).get_slice("@", 1)).on_map(repo, state)


## The supply orders that would help the regiments of a letter of `news` as they stand now, unchecked
## (MissiveLog.orders_of checks them). None for one that a town feeds, whose order is on its way, or that
## is not the king's to command.
static func offers(repo: DataRepository, state: GameState, news: Missive.SupplyNews) -> Array[OrderOffer]:
	var out: Array[OrderOffer] = []
	var codes: Array = []
	for one in news.about:
		var code := one.get_slice("@", 1)
		if one.get_slice("@", 0) in HELPED and not code in codes and state.regiments.has(code):
			codes.append(code)
	for code: String in codes:
		if out.size() == MOST_ORDERS:
			break
		var order := __order_for(repo, state, code)
		if order != null:
			out.append(order)
	return out


## The order that feeds `code`: more from its own town while that line flows, else the nearest town
## behind it whose road is open. null when there is none, or none is wanted.
static func __order_for(repo: DataRepository, state: GameState, code: String) -> OrderOffer:
	if SupplyLines.home_town(repo, state, code) != "" or not HouseLevies.is_kings(repo, state, code):
		return null
	var line := SupplyLines.line(state, code)
	var how := SupplyLines.state_of(state, code)
	if how in [SupplyLines.ORDERED, SupplyLines.RIDING] or (line != null and line.pending != null):
		return null
	if how == SupplyLines.FLOWING:
		var most := int(SupplyLines.RATES.max())
		if line.rate >= most:
			return null
		return __order(code, line.town, most, "letter.order.supply_more")
	var towns := SupplyLines.mark_ahead(repo, state, code, SupplyLines.eligibility(repo, state, code))
	for town: String in SupplyLines.rear_order(repo, state, code, towns):
		if not Msg.is_ok(towns[town]):
			return null
		var road := SupplyLines.road_px(repo, state, code, town)
		if SupplyLines.siege_cut(repo, state, code, road).is_empty() and SupplyLines.cut_point(repo, state, road).is_empty():
			return __order(code, town, 1000, "letter.order.supply_regiment")
	return null


static func __order(code: String, town: String, rate: int, label: String) -> OrderOffer:
	return OrderOffer.make("SUPPLY_POINT_SET", {"regiment": code, "town": town, "rate": rate},
		Msg.make(label, {"regiment": code, "town": town}))


## Whether the king was told lately that this town's stores are empty. They fill at the month's end and
## are empty again days later, while the realm feeds its regiments all the time.
static func __told(repo: DataRepository, state: GameState, e: Dictionary) -> bool:
	var since := state.absolute_day() - int(repo.bal("supply_told_days"))
	return e["type"] == "town_dry" and state.missives.any(func(m: Missive) -> bool:
		return m.supply != null and m.day > since and "town_dry@%s" % e["town"] in m.supply.about)


static func __open_letter(repo: DataRepository, state: GameState) -> Missive:
	var since := state.absolute_day() - int(repo.bal("supply_letter_days"))
	for m in state.missives:
		if m.supply != null and m.supply.gathers and m.day > since:
			return m
	return null


## Adds a later day's news to the open letter, each line with its date, and marks it unread.
static func __grow(repo: DataRepository, state: GameState, open: Missive, news: Missive) -> void:
	var letter := Missive.edit_of(state, open.id)
	for fact in news.facts:
		var line := fact.clone() as Missive.Fact
		line.key = "supply_%d" % letter.facts.size()
		line.label = Msg.make("letter.label.on_date", {"date": Calendar.date_of_day(news.day), "label": fact.label})
		letter.facts.append(line)
	for one in news.supply.about:
		if not one in letter.supply.about:
			letter.supply.about.append(one)
	letter.title = title(repo, state, letter.supply.about)
	letter.opened = false


static func __is_of_town(one: String) -> bool:
	return one.get_slice("@", 0) in OF_TOWNS
