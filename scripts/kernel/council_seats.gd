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
static func open_rows(repo: DataRepository, state: GameState, seat: String) -> Array[SeatCandidate]:
	if state.council.has(seat):
		return []
	return repo.candidates.filter(func(row: SeatCandidate) -> bool:
		return row.seat == seat and __is_open(repo, state, row))


## Why RECRUIT_COURTIER is refused, Msg.ok() when it may be given. The gold is the caller's to check.
static func refusal(repo: DataRepository, state: GameState, params: Dictionary) -> Dictionary:
	var seat := str(params.get("seat", ""))
	var who := str(params.get("candidate", ""))
	if not repo.seats.has(seat):
		return Msg.make("order.refused.no_such_seat")
	if state.council.has(seat):
		return Msg.make("order.refused.seat_held", {"seat": seat, "character": String(state.council[seat])})
	if not open_rows(repo, state, seat).any(func(row: SeatCandidate) -> bool: return row.candidate == who):
		return Msg.make("order.refused.no_candidate", {"seat": seat})
	if (state.characters[who] as Character).opinion < int(repo.bal("recruit_min_opinion")):
		return Msg.make("order.refused.will_not_serve", {"character": who})
	return Msg.ok()


## What the candidate asks for their service, beside the order's own cost.
static func price_of(repo: DataRepository, params: Dictionary) -> int:
	for row in repo.candidates:
		if row.candidate == params["candidate"] and row.seat == params["seat"]:
			return row.gold
	return 0


## The orders that would fill the empty `seat`, one for each who can be asked to it, each with all
## the gold it takes. Whether one is refused now is asked with ActionSystem.check_offers.
static func offers(repo: DataRepository, state: GameState, seat: String) -> Array[OrderOffer]:
	var out: Array[OrderOffer] = []
	for row in open_rows(repo, state, seat):
		out.append(OrderOffer.make(RECRUIT, {"seat": seat, "candidate": row.candidate},
			Msg.make("card.order.seat", {"character": row.candidate, "gold": row.gold + int(OrderCost.gold_of(repo, RECRUIT))})))
	return out


## Seats the candidate of a valid order: they think the better of the king, those who could
## have had the chair the worse. The treasury is charged by the caller. The ledger lines.
static func fill(repo: DataRepository, state: GameState, params: Dictionary) -> Array[Effect]:
	var seat := String(params["seat"])
	var who := String(params["candidate"])
	var passed_over := open_rows(repo, state, seat).filter(func(row: SeatCandidate) -> bool: return row.candidate != who)
	MilitaryCommanders.relieve(state, who, Msg.make("army.personnel.called_to_council"))
	state.council[seat] = who
	(state.characters[who] as Character).seat = seat
	var out: Array[Effect] = [Effect.Deed.new("seated", seat, who,
			Msg.make("outcome.council.seated", {"character": who, "seat": seat})),
		OpinionDrift.move(state, who, int(repo.bal("recruit_opinion")), Msg.make("opinion.reason.seated", {"seat": seat}))]
	for row in passed_over:
		out.append(OpinionDrift.move(state, row.candidate, int(repo.bal("recruit_passed_over_opinion")),
			Msg.make("opinion.reason.seat_went_to", {"seat": seat, "character": who})))
	return out


## Takes `who` off the court (Character.LEFT_COURT) and out of the council; the
## seat that falls vacant, "" for none.
static func vacate(state: GameState, who: String) -> String:
	var c: Character = state.characters[who]
	var left := c.seat
	if not Character.LEFT_COURT in c.flags:
		c.flags.append(Character.LEFT_COURT)
	if String(state.council.get(left, "")) == who:
		state.council.erase(left)
	c.seat = ""
	return left


## `who` leaves the court to stand with a faction (Character.WENT_OVER).
static func go_over(state: GameState, who: String) -> void:
	@warning_ignore("return_value_discarded")  # the seat is a matter of its own
	vacate(state, who)
	var flags: Array = (state.characters[who] as Character).flags
	if not Character.WENT_OVER in flags:
		flags.append(Character.WENT_OVER)


## The way back from `vacate` and `go_over`: the court finds the person again. The seat they held
## stays as it is.
static func come_back(state: GameState, who: String) -> void:
	var flags: Array = (state.characters[who] as Character).flags
	flags.erase(Character.LEFT_COURT)
	flags.erase(Character.WENT_OVER)


## At court, free, without a seat, and the row's month and condition have come.
static func __is_open(repo: DataRepository, state: GameState, row: SeatCandidate) -> bool:
	var who := row.candidate
	return FactionSystem.at_court(state, who) and (state.characters[who] as Character).seat == "" \
		and not MilitaryIndex.is_captive(state, who) \
		and state.tick >= row.from_tick and TriggerDsl.evaluate(row.requires, state, repo)
