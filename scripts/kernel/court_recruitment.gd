class_name CourtRecruitment
extends RefCounted
## Filling an empty council seat (RECRUIT_COURTIER, COUNCIL_SYSTEM.md
## "Filling a seat"): who may be asked to which seat, from when and for how
## much is data/council/candidates.csv, courtiers the game already has.
## Static, for ActionSystem, ConcernScanner and SuggestionGenerator.

const ACTION := "RECRUIT_COURTIER"

## The candidate's row for `seat`; {} for one who is not in its pool.
static func row_of(data: DataRepository, seat: String, person: String) -> Dictionary:
	for row: Dictionary in data.candidates:
		if row["character_id"] == person and row["seat_code"] == seat:
			return row
	return {}

## What a suggestion's lines name, {character} and {seat}; {} for any other order.
static func line_vars(request: ActionRequest) -> Dictionary:
	if request.action_code != ACTION:
		return {}
	return {"character": request.target, "seat": str(request.params.get("seat", ""))}

## The candidate's own price, on top of the order's cost row.
static func price(data: DataRepository, seat: String, person: String) -> int:
	return int(row_of(data, seat, person).get("gold", 0))

## Those who can be asked to the empty `seat` today, in the table's order; some
## may still refuse (`refusal`). [] for a filled seat.
static func open_candidates(data: DataRepository, state: GameState, seat: String) -> Array[String]:
	var out: Array[String] = []
	if state.council.has(seat):
		return out
	for row: Dictionary in data.candidates:
		if row["seat_code"] == seat and __open(data, state, row):
			out.append(String(row["character_id"]))
	return out

## Msg.ok(), or why `person` does not take `seat` today.
static func refusal(data: DataRepository, state: GameState, seat: String, person: String) -> Dictionary:
	if not data.seats.has(seat):
		return Msg.make("order.refused.no_seat", {"code": seat})
	if state.council.has(seat):
		return Msg.make("order.refused.seat_taken", {"seat": seat, "character": String(state.council[seat])})
	var row := row_of(data, seat, person)
	if row.is_empty() or not __open(data, state, row):
		return Msg.make("order.refused.not_a_candidate", {"character": person, "seat": seat})
	if (state.characters[person] as Character).opinion < int(data.bal("recruit_min_opinion")):
		return Msg.make("order.refused.will_not_serve", {"character": person})
	return Msg.ok()

## Seats `person`, whom `refusal` lets through: a command they held falls
## vacant, the new holder thinks better of the king and the others who could
## have had the chair worse. Returns the record's lines; the gold is the
## order's (ActionSystem).
static func appoint(data: DataRepository, state: GameState, seat: String, person: String) -> Array:
	var effects: Array = []
	var passed_over := open_candidates(data, state, seat)
	passed_over.erase(person)
	var taken := Msg.make("outcome.council.takes_seat", {"character": person, "seat": seat})
	if state.military_rosters.values().any(func(r: UnitRoster) -> bool: return r.commander_id == person):
		MilitaryCommanders.relieve(state, person, taken)
		effects.append({"metric": "army", "delta": 0.0,
			"reason": Msg.make("outcome.council.lays_down_command", {"character": person})})
	state.council[seat] = person
	var c: Character = state.characters[person]
	c.seat = seat
	c.change_opinion(int(data.bal("recruit_appointed_opinion")),
		Msg.make("opinion.reason.appointed", {"seat": seat}), state.tick)
	for other: String in passed_over:
		(state.characters[other] as Character).change_opinion(int(data.bal("recruit_passed_over_opinion")),
			Msg.make("opinion.reason.passed_over_seat", {"seat": seat}), state.tick)
	effects.append({"metric": "council", "delta": 0.0, "reason": taken})
	return effects

## At court, without a seat, alive and free, from the row's month and under its
## condition.
static func __open(data: DataRepository, state: GameState, row: Dictionary) -> bool:
	var person := String(row["character_id"])
	var c: Character = state.characters.get(person)
	if c == null or c.seat != "" or Character.LEFT_COURT in c.flags or MilitaryRoster.is_dead(state, person):
		return false
	if MilitaryIndex.cohorts_of(state, person).any(
			func(id: String) -> bool: return state.military_cohorts[id].captured_current > 0):
		return false
	return state.tick >= int(row["from_month"]) and TriggerDsl.evaluate(String(row["condition"]), state, data)
