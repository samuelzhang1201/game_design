class_name BattleLetters
extends RefCounted
## When a battle writes to the king, and what each letter covers. It writes on the day it begins, a
## day one of its units breaks and the day it ends. What happens between is held in
## `king_state.battle_untold` (battle id -> the events of those days) and told in the next letter, so
## nothing is lost and nothing is told twice.
## The report of each day is filed all the same for a king who is there
## (`king_state.battle_reports`, what he knows of his units): only the letter waits. The events of a
## day he was away are marked `unseen`, and the first report he has when he is back tells them too.

## The events that do not make a letter by themselves. Any other kind does: a battle's start and
## end, a unit that breaks, a raid's spoils.
const QUIET: Array[String] = ["join", "merge", "duel", BattleEnvoys.STEP, "battle_event", "round", "withdrawal"]


## Files the letters of the day's battles, `fights` (the events of battles, sieges and raids), or
## sends them off by courier. Each battle has its own. News of no battle goes in one letter of its own,
## but a militia that goes home as the battle at its town ends is told of in that battle's.
static func route(repo: DataRepository, state: GameState, fights: Array) -> void:
	var grouped: Dictionary = {}
	var other: Array = []
	for fight: Dictionary in fights:
		var of := __ended_at(fights, String(fight["town"])) if fight["kind"] == MissiveWriter.MILITIA_HOME \
			else int(fight.get("battle_id", -1))
		if of < 0:
			other.append(fight)
			continue
		# a battle merged into another during the day is told with it
		var id := BattleSystem.canonical(state, of)
		grouped.get_or_add(id, []).append(fight)
	var ids := grouped.keys()
	ids.sort()
	for id: int in ids:
		__route_battle(repo, state, id, grouped[id])
	__forget_ended(state)
	if not other.is_empty():
		MissiveLog.add(repo, state, MissiveWriter.battle_report(repo, state, other))


## The battle at `town` that ended today, -1 for none.
static func __ended_at(fights: Array, town: String) -> int:
	for fight: Dictionary in fights:
		if fight["kind"] == "end" and String(fight.get("town", "")) == town:
			return int(fight["battle_id"])
	return -1


static func __route_battle(repo: DataRepository, state: GameState, id: int, today: Array) -> void:
	var held := __take_held(state, id)
	var place := BattleSystem.place_of(state, id)
	for event: Dictionary in today:
		if event.has("place_x_m"):
			place = event.duplicate(true)
			break
	var writes := today.any(tells)
	var there := __king_there(repo, state, id, today, place)
	var unseen := held.filter(func(event: Dictionary) -> bool: return event.has("unseen"))
	var told := fold(held + today)
	if not writes:
		__hold(state, id, held, today, there)
	if there:
		var report := __report(repo, state, id, today if unseen.is_empty() else fold(unseen + today))
		if writes:
			report["event_tokens"] = __tokens(told)
			MissiveLog.add(repo, state, MissiveLog.battle_payload(MissiveWriter.battle_report(repo, state, told), report))
		BattleEvents.receive_report(state, report)
	elif writes:
		place["report"] = __report(repo, state, id, told)
		var courier := CourierSystem.dispatch_king_report(repo, state, id, place)
		if not courier.is_empty():
			state.king_state["last_report_dispatched"] = {"courier_id": int(courier.id), "battle_id": id,
				"day": state.absolute_day(), "fee_gold": 0}


## Keeps `today` for battle `id`'s next letter, after what was `held` already.
static func __hold(state: GameState, id: int, held: Array, today: Array, seen: bool) -> void:
	var rows := fold(today)
	if seen:
		for event: Dictionary in held:
			event.erase("unseen")
	else:
		for event: Dictionary in rows:
			event["unseen"] = true
	(state.king_state.get_or_add("battle_untold", {}) as Dictionary)[str(id)] = held + rows


static func __king_there(repo: DataRepository, state: GameState, id: int, today: Array, place: Dictionary) -> bool:
	var placed: Array = today.filter(func(event: Dictionary) -> bool: return event.has("place_x_m"))
	if placed.is_empty():   # a day of joins alone: the battle itself says where
		return KingSystem.present(repo, state, id) or (not place.is_empty() and KingSystem.attends_event(repo, state, place))
	return placed.any(func(event: Dictionary) -> bool: return KingSystem.attends_event(repo, state, event))


static func __report(repo: DataRepository, state: GameState, id: int, events: Array) -> Dictionary:
	var report := MissiveWriter.king_report_payload(repo, state, events)
	report["battle_id"] = id
	report["day"] = state.absolute_day()
	report["event_tokens"] = __tokens(events)
	return report


static func __tokens(events: Array) -> Array:
	return events.filter(func(event: Dictionary) -> bool: return event["kind"] == "battle_event").map(
		func(event: Dictionary) -> String: return String(event["token"]))


## Whether event `e` makes a letter the day it happens. A unit with no fit man left leaves without
## breaking, and is told as one that broke.
static func tells(e: Dictionary) -> bool:
	return not String(e["kind"]) in QUIET \
		or (e.get("left", []) as Array).any(func(l: Dictionary) -> bool: return l["why"] == "broken")


## What was held for battle `id` and for the battles merged into it, oldest battle first; it is no
## longer held.
static func __take_held(state: GameState, id: int) -> Array:
	var held: Dictionary = state.king_state.get("battle_untold", {})
	var keys: Array = held.keys().filter(func(key: String) -> bool: return BattleSystem.canonical(state, int(key)) == id)
	keys.sort_custom(func(a: String, b: String) -> bool: return int(a) < int(b))
	var out: Array = []
	for key: String in keys:
		out.append_array(held[key])
		held.erase(key)
	return out


## A battle that is gone writes no more.
static func __forget_ended(state: GameState) -> void:
	var held: Dictionary = state.king_state.get("battle_untold", {})
	for key: String in held.keys():
		if BattleSystem.battle_by_id(state, BattleSystem.canonical(state, int(key))).is_empty():
			held.erase(key)


## `events` with their rounds made one: the days from `from_round` to `round`, each unit's dead,
## wounded and morale summed, who fought in any of them, and how the last one went. It stands where
## the last round stood. The other events stay as they are, in order.
static func fold(events: Array) -> Array:
	var out: Array = []
	var rounds: Dictionary = {}
	var at := -1
	for event: Dictionary in events:
		if event["kind"] != "round":
			out.append(event.duplicate(true))
			continue
		if at >= 0:
			out.remove_at(at)
		at = out.size()
		rounds = __add_round(rounds, event)
		out.append(rounds)
	return out


static func __add_round(sum: Dictionary, e: Dictionary) -> Dictionary:
	var out := {"kind": "round", "battle_id": int(e["battle_id"]), "from_round": int(sum.get("from_round", e.get("from_round", e["round"]))),
		"round": int(e["round"]), "tier": String(e["tier"]), "town": String(e.get("town", "")),
		"place_x_m": int(e["place_x_m"]), "place_y_m": int(e["place_y_m"]),
		"results": (sum.get("results", {}) as Dictionary).duplicate(true),
		"left": (sum.get("left", []) + e["left"]).duplicate(true)}
	for side: String in BattleSystem.SIDES:
		out[side] = (sum.get(side, []) as Array).duplicate()
		for code: String in e[side]:
			if not code in out[side]:
				(out[side] as Array).append(code)
	for code: String in e["results"]:
		var day: Dictionary = e["results"][code]
		var was: Dictionary = out["results"].get(code, {})
		out["results"][code] = {}
		for figure: String in ["dead", "wounded", "morale"]:
			out["results"][code][figure] = int(was.get(figure, 0)) + int(day[figure])
	return out
