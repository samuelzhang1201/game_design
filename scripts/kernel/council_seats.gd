class_name CouncilSeats
extends RefCounted
## Filling an empty chair at the council: RECRUIT_COURTIER (COUNCIL_SYSTEM.md, "Filling a
## seat"). Who can be asked to which seat, from which month, when and for how much are the rows
## of data/council/candidates.csv: people the court already has. A seat without a row cannot be
## filled. Validated and executed through ActionSystem; no random number.

const RECRUIT := "RECRUIT_COURTIER"


## The empty seats that somebody can be asked to now, in council_seats.csv's order.
static func to_fill(repo: DataRepository, state: GameState) -> Array[String]:
	var out: Array[String] = []
	for seat: String in repo.seats:
		if not open_rows(repo, state, seat).is_empty():
			out.append(seat)
	return out


## The rows of those who can be asked to the empty `seat` now, one who would refuse the king
## among them; [] for a seat that is held.
static func open_rows(repo: DataRepository, state: GameState, seat: String) -> Array[Dictionary]:
	if state.council.has(seat):
		return []
	return repo.candidates.filter(func(row: Dictionary) -> bool:
		return row["seat"] == seat and __is_open(repo, state, row))


## Why RECRUIT_COURTIER is refused, Msg.ok() when it may be given. The gold is the caller's to check.
static func refusal(repo: DataRepository, state: GameState, params: Dictionary) -> Dictionary:
	var seat := str(params.get("seat", ""))
	var who := str(params.get("candidate", ""))
	if not repo.seats.has(seat):
		return Msg.make("order.refused.no_such_seat")
	if state.council.has(seat):
		return Msg.make("order.refused.seat_held", {"seat": seat, "character": String(state.council[seat])})
	if not open_rows(repo, state, seat).any(func(row: Dictionary) -> bool: return row["candidate"] == who):
		return Msg.make("order.refused.no_candidate", {"seat": seat})
	if (state.characters[who] as Character).opinion < int(repo.bal("recruit_min_opinion")):
		return Msg.make("order.refused.will_not_serve", {"character": who})
	return Msg.ok()


## What the candidate asks for their service, beside the order's own cost.
static func price_of(repo: DataRepository, params: Dictionary) -> int:
	for row: Dictionary in repo.candidates:
		if row["candidate"] == params["candidate"] and row["seat"] == params["seat"]:
			return int(row["gold"])
	return 0


## Seats the candidate of a valid order: they think the better of the king, those who could
## have had the chair the worse. The treasury is charged by the caller. The ledger lines.
static func fill(repo: DataRepository, state: GameState, params: Dictionary) -> Array[Effect]:
	var seat := String(params["seat"])
	var who := String(params["candidate"])
	var passed_over := open_rows(repo, state, seat).filter(func(row: Dictionary) -> bool: return row["candidate"] != who)
	MilitaryCommanders.relieve(state, who, Msg.make("army.personnel.called_to_council"))
	state.council[seat] = who
	(state.characters[who] as Character).seat = seat
	var out: Array[Effect] = [EventEffects.Deed.new("seated", seat, who,
			Msg.make("outcome.council.seated", {"character": who, "seat": seat})),
		OpinionDrift.move(state, who, int(repo.bal("recruit_opinion")), Msg.make("opinion.reason.seated", {"seat": seat}))]
	for row: Dictionary in passed_over:
		out.append(OpinionDrift.move(state, String(row["candidate"]), int(repo.bal("recruit_passed_over_opinion")),
			Msg.make("opinion.reason.seat_went_to", {"seat": seat, "character": who})))
	return out


## At court, free, without a seat, and the row's month and condition have come.
static func __is_open(repo: DataRepository, state: GameState, row: Dictionary) -> bool:
	var who := String(row["candidate"])
	return FactionSystem.at_court(state, who) and (state.characters[who] as Character).seat == "" \
		and not MilitaryIndex.cohorts_of(state, who).any(func(id: String) -> bool:
			return state.military_cohorts[id].captured_current > 0) \
		and state.tick >= int(row["from_tick"]) and TriggerDsl.evaluate(String(row["requires"]), state, repo)
