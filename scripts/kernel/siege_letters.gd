class_name SiegeLetters
extends RefCounted
## The commander's letters from the king's own siege (SiegeSystem's siege_ours_* events): one the day
## something happens before the town, and one every siege_report_days while nothing does. A king who
## is there reads it at once; to any other it rides, and tells what stood the day it set out. It says
## what a man sees from the camp, never what the town still has to eat or thinks of its chances.

## A letter's kind (Missive.kind); its subject is the town.
const KIND := "siege"
## The events that make a letter, in the order it tells them.
const TOLD: Array[String] = ["siege_ours_begin", "siege_ours_breached", "siege_ours_ladders", "siege_ours_repulsed",
	"siege_ours_taken", "siege_ours_lifted", "siege_ours_liberated"]


## Writes the letters of the day's siege `events`, a letter a town, towns in code order.
static func route(repo: DataRepository, state: GameState, events: Array) -> void:
	var news: Dictionary[String, Array] = {}
	for e: Dictionary in events:
		var kind := String(e.get("kind", ""))   # a host's change of mode among them has none
		if kind in TOLD or (kind == "siege_ours_day" and __due(repo, state, String(e["town"]))):
			news.get_or_add(String(e["town"]), []).append(e)
	var towns := news.keys()
	towns.sort()
	for town: String in towns:
		__send(repo, state, town, news[town])


## The orders a letter offers as the siege stands now: to storm the town, while there is a way in.
static func offers(repo: DataRepository, state: GameState, letter: Missive) -> Array[OrderOffer]:
	var out: Array[OrderOffer] = []
	var town := letter.subject.code
	var rec := SiegeOrders.of(repo, state, town)
	if rec != null and SiegeStorm.possible(repo, state, rec):
		out.append(OrderOffer.make("SIEGE_ASSAULT", {"town": town}, Msg.make("letter.order.storm_town", {"town": town})))
	return out


static func __due(repo: DataRepository, state: GameState, town: String) -> bool:
	var rec := Siege.at_town(state, town)
	return rec != null and rec.days > 1 and rec.days % int(repo.bal("siege_report_days")) == 0


static func __send(repo: DataRepository, state: GameState, town: String, events: Array) -> void:
	var at := MapManors.town_point_m(repo, town)
	var rec := Siege.at_town(state, town)
	var units: Array = rec.units if rec != null else []
	var letter := Missive.new(KIND, "credible", state.absolute_day(), MapTargets.on_map(repo, MapTarget.burg(town)),
		__title(events, town), __facts(repo, state, town, events))
	if KingSystem.attends_event(repo, state, {"att": units, "place_x_m": at.x, "place_y_m": at.y}):
		MissiveLog.add(repo, state, letter)
	else:
		CourierSystem.dispatch_letter(repo, state, letter, at)


static func __title(events: Array, town: String) -> Dictionary:
	for e: Dictionary in events:
		match String(e["kind"]):
			"siege_ours_taken":
				return Msg.make("letter.title.siege_taken", {"town": town})
			"siege_ours_lifted":
				return Msg.make("letter.title.siege_lifted", {"town": town})
			"siege_ours_liberated":
				return Msg.make("letter.title.siege_lost_again", {"town": town})
	return Msg.make("letter.title.siege_camp", {"town": town})


static func __facts(repo: DataRepository, state: GameState, town: String, events: Array) -> Array[Missive.Fact]:
	var lines: Array = []
	for kind in TOLD:
		for e: Dictionary in events:
			if e["kind"] == kind:
				lines.append_array(__event_lines(e))
	var rec := SiegeOrders.of(repo, state, town)
	if rec != null:
		lines.append_array(__camp_lines(repo, state, rec))
	var out: Array[Missive.Fact] = []
	var dated := Msg.make("letter.label.on_date", {"date": Calendar.date_of_day(state.absolute_day()), "label": Msg.make("letter.label.siege")})
	for line: Dictionary in lines:
		out.append(Missive.Said.new("siege_%d" % out.size(), dated if out.is_empty() else "", line))
	return out


static func __event_lines(e: Dictionary) -> Array:
	var town := String(e["town"])
	match String(e["kind"]):
		"siege_ours_begin":
			return [Msg.make("letter.siege.begun", {"town": town})]
		"siege_ours_breached":
			return [Msg.make("letter.siege.breached", {"town": town})]
		"siege_ours_ladders":
			return [Msg.make("letter.siege.ladders", {"town": town})]
		"siege_ours_repulsed":
			return [Msg.make("letter.siege.repulsed_ladders" if e["ladders"] else "letter.siege.repulsed", {"town": town})]
		"siege_ours_taken":
			var lines: Array = [Msg.make("letter.siege.yielded" if e.has("yielded") else "letter.siege.taken", {"town": town, "days": int(e["days"])})]
			if int(e["sack"]) > 0:
				lines.append(Msg.make("letter.siege.sacked", {"town": town, "goods": int(e["sack"])}))
			return lines
		"siege_ours_lifted":
			return [Msg.make({"recalled": "letter.siege.lifted_recalled", "lost": "letter.siege.lifted_over"}.get(e["why"],
				"letter.siege.lifted_no_one"), {"town": town})]
	return [Msg.make("letter.siege.lost_again", {"town": town})]


## How it stands before the town, as the camp sees it.
static func __camp_lines(repo: DataRepository, state: GameState, rec: Siege) -> Array:
	var id := Siege.of_town(state, rec.town)
	var men := SiegeTactics.pool(repo, state, id)
	var lines: Array = [Msg.make("letter.siege.strength_engines" if rec.engines_built > 0 else "letter.siege.strength",
		{"men": men, "engines": rec.engines_built}),
		Msg.make("letter.siege.ways", {"town": rec.town, "closed": rec.closed_ways(), "ways": rec.entries.size()}),
		SiegeTactics.walls_word(repo, state, rec)]
	var days := SiegeTactics.ladders_days(repo, state, rec, SiegeTactics.men_for(repo, state, id, "ladders"))
	if not SiegeTactics.ladders_ready(repo, state, rec) and (days > 0 or rec.ladders > 0):
		lines.append(Msg.make("letter.siege.ladders_days" if days > 0 else "letter.siege.ladders_part",
			{"percent": SiegeTactics.ladders_percent(repo, state, rec), "days": days}))
	var odds := SiegeStorm.known_odds(repo, state, id)
	if odds >= 0:
		var ours := clampi(roundi(odds / 100.0), 1, 9)   # tenths: he knows it no nearer
		lines.append(Msg.make("letter.siege.odds", {"ours": ours, "theirs": 10 - ours}))
	if rec.assault_due or rec.assault:
		lines.append(Msg.make("letter.siege.storm_goes_in"))
	elif SiegeStorm.possible(repo, state, rec):
		lines.append(Msg.make("letter.siege.awaits_order"))
	return lines
