class_name ArmyLetters
extends RefCounted
## How the Marshal's news reaches the king: what his regiments have to eat, who deserts and who
## plunders. What is urgent (`AT_ONCE`) writes a letter of its own on its day. Everything else is
## gathered, one letter for each title: it stays open for `army_letter_days` and grows a line for each
## piece of news. A title names whom the letter is about, and stands once in those days: urgent news
## that would repeat one grows that letter. A letter about supplies offers the supply order that would
## help (`offers`).

const SUPPLIES := "letter.title.supply"  ## the title of the supply events that have none of their own
## The events that have a title of their own, in the order in which a day's letters are written.
const TITLES: Dictionary[String, String] = {
	"empty": "letter.title.supply_empty", "cut": "letter.title.supply_cut",
	"deserting_big": "letter.title.deserting_big", "forage_havoc": "letter.title.forage_havoc",
	"deserting": "letter.title.deserting",
	"forage_unlawful": "letter.title.plunder", "forage_incident": "letter.title.plunder",
	"stripped_bare": "letter.title.plunder"}
## The events that wait for no gathered letter.
const AT_ONCE: Array[String] = ["empty", "cut", "deserting_big", "forage_havoc"]
## The events about a place, whichever regiment met them, and the event's field that names it.
const OF_PLACES: Dictionary[String, String] = {"town_dry": "town", "town_low": "town",
	"forage_havoc": "province", "stripped_bare": "province"}
## The message that names a town, a province or a regiment in a title.
const NAMES: Dictionary[String, String] = {"town": "words.town", "province": "words.province",
	"regiment": "words.regiment"}
## The events after which a new supply order can help the regiment.
const HELPED: Array[String] = ["low", "empty", "cut", "front", "cancelled", "order_lost"]
const MOST_NAMES := 3  ## named in a title; of more, the first two and how many follow
const MOST_ORDERS := 3  ## offered under one letter


## Writes a day's supply events (SupplyLines) and conduct events (ArmyConduct) to the king.
static func file(repo: DataRepository, state: GameState, events: Array) -> void:
	var by_title: Dictionary[String, Array] = {}
	for title_key: String in TITLES.values() + [SUPPLIES]:
		by_title[title_key] = []
	for e: Dictionary in events:
		if not __told(repo, state, e):
			by_title[__title_key(e["type"])].append(e)
	for title_key: String in by_title:
		var news: Array = by_title[title_key]
		if news.is_empty():
			continue
		var letter := MissiveWriter.conduct_dispatch(repo, state, news) if MissiveWriter.CONDUCT_KEYS.has(news[0]["type"]) \
			else MissiveWriter.supply_dispatch(repo, state, news)
		var open := __open_letter(repo, state, letter, news[0]["type"] in AT_ONCE)
		if open == null:
			MissiveLog.add(repo, state, letter)
		else:
			__grow(state, open, letter)


## What the events are about, each once: "<type>@<town, province or regiment>". The letter keeps it as `about`.
static func about(events: Array) -> Array[String]:
	var out: Array[String] = []
	for e: Dictionary in events:
		var of := "%s@%s" % [e["type"], e[OF_PLACES.get(e["type"], "regiment")]]
		if not of in out:
			out.append(of)
	return out


## The title of a letter about `of`: whose trouble it is.
static func title(of: Array) -> Dictionary:
	var names: Array = []
	for one: String in of:
		var kind := __named(one)
		var name := Msg.make(NAMES[kind], {kind: one.get_slice("@", 1)})
		if not name in names:
			names.append(name)
	var who: Variant = names[0]
	if names.size() > MOST_NAMES:
		who = Msg.make("letter.supply.and_more", {"items": names.slice(0, 2), "count": names.size() - 2})
	elif names.size() > 1:
		who = Msg.make("words.and", {"items": names.slice(0, -1), "last": names.back()})
	return Msg.make(__title_key(String(of[0]).get_slice("@", 0)), {"who": who})


## Where the letter leads on the map: the first place it is about, else its first regiment.
static func subject(repo: DataRepository, state: GameState, of: Array) -> MapTarget:
	for one: String in of:
		var code := one.get_slice("@", 1)
		match __named(one):
			"town":
				return MapTarget.burg(code)
			"province":
				return MapTargets.on_map(repo, MapTarget.province(code))
	return MapTargets.on_map(repo, MapTarget.regiment(String(of[0]).get_slice("@", 1)), state)


## The supply orders that would help the regiments of a letter of `news` as they stand now, unchecked
## (MissiveBoard.orders_of checks them). None for one that a town feeds, whose order is on its way, or that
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
## behind it whose road is open and whose stores feed it for supply_warn_town_days. null when there is none, or none is wanted.
static func __order_for(repo: DataRepository, state: GameState, code: String) -> OrderOffer:
	if SupplyLines.home_town(repo, state, code) != "" or not HouseMen.is_kings(repo, state, code):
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
	var use := ArmyStores.supply_use(repo, Units.row(repo, code, state), state)
	for town: String in SupplyLines.rear_order(repo, state, code, towns):
		if not Msg.is_ok(towns[town]):
			return null
		if TownStores.days_of_stock(state, town, use) < int(repo.bal("supply_warn_town_days")):
			continue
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


## The letter that `news` goes into, null for none: one of the last days with the same title, whole for a
## letter that is `urgent`, by its key alone for one that gathers.
static func __open_letter(repo: DataRepository, state: GameState, news: Missive, urgent: bool) -> Missive:
	var since := state.absolute_day() - int(repo.bal("army_letter_days"))
	for m in state.missives:
		if m.day > since and m.supply != null \
				and (m.title == news.title if urgent else m.title["key"] == news.title["key"]):
			return m
	return null


## Adds a later day's news to the open letter, each line with its date, and marks it unread.
static func __grow(state: GameState, open: Missive, news: Missive) -> void:
	var letter := Missive.edit_of(state, open.id)
	for fact in news.facts:
		var line := fact.clone() as Missive.Fact
		line.key = "%s_%d" % [fact.key.get_slice("_", 0), letter.facts.size()]
		line.label = Msg.make("letter.label.on_date", {"date": Calendar.date_of_day(news.day), "label": fact.label})
		letter.facts.append(line)
	for one in news.supply.about:
		if not one in letter.supply.about:
			letter.supply.about.append(one)
	letter.title = title(letter.supply.about)
	letter.opened = false


static func __title_key(type: String) -> String:
	return TITLES.get(type, SUPPLIES)


## What `one` of a letter's `about` names: "town", "province" or "regiment".
static func __named(one: String) -> String:
	return OF_PLACES.get(one.get_slice("@", 0), "regiment")
