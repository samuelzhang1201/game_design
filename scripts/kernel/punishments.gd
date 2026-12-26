class_name Punishments
extends RefCounted
## CHARACTER_PUNISH (COUNCIL_SYSTEM.md, "Arrest and exile"): a reprimand, a cell, or exile for
## good, and what that costs; and CHARACTER_FREE, which opens the cell. The person's kin at court
## never forgive a cell or exile: their tie to the king becomes a feud, which no month heals
## (Tie.FEUD). The crown's legitimacy pays, less where the king can prove what he punishes. No
## random number. Figures: the `imprison_*`, `exile_*`, `free_*` and `feud_*` rows of
## data/council/balance.csv.

const ORDER := "CHARACTER_PUNISH"
const FREE := "CHARACTER_FREE"
const REPRIMAND := "reprimand"   ## what an order that names no mode means
const IMPRISON := "imprison"
const EXILE := "exile"
const MODES: Array[String] = [REPRIMAND, IMPRISON, EXILE]
const __KING := "you"
const __BY_BLOOD: Array[String] = ["kin", "marriage"]
const __PLOT := "conspiracy"     # from this stage on, to stand in a faction is a crime


## Why the order is refused, Msg.ok() when it may be given. A refusal says nothing of what the
## king does not know.
static func refusal(repo: DataRepository, state: GameState, who: String, params: Dictionary) -> Dictionary:
	var mode := mode_of(params)
	if not mode in MODES:
		return Msg.make("order.refused.punish_bad_mode")
	return Msg.ok() if mode == REPRIMAND else __removal_refusal(repo, state, who)


static func mode_of(params: Dictionary) -> String:
	return str(params.get("mode", REPRIMAND))


## Carries out a valid order; the ledger lines.
static func carry_out(repo: DataRepository, state: GameState, who: String, params: Dictionary) -> Array[Effect]:
	if mode_of(params) != REPRIMAND:
		return __take_away(repo, state, who, mode_of(params))
	(state.characters[who] as Character).change_opinion(int(repo.bal("punish_opinion")), Msg.make("opinion.reason.reprimanded"), state.tick)
	return []


## Why the king cannot let `who` go, Msg.ok() when he can. Whom a scene of the chapter still
## counts on finding in a cell stays there until it has played.
static func free_refusal(repo: DataRepository, state: GameState, who: String) -> Dictionary:
	if not (state.characters[who] as Character).is_held():
		return Msg.make("order.refused.free_not_held", {"character": who})
	if in_a_cell(state, who) and StoryPeople.needed(repo, state, who):
		return Msg.make("order.refused.punish_unsettled", {"character": who})
	return Msg.ok()


## The king lets `who` go: they are at court again, with nothing of what they had. Their kin's feud
## stands. The ledger lines.
static func set_free(repo: DataRepository, state: GameState, who: String) -> Array[Effect]:
	(state.characters[who] as Character).hold(false)
	CouncilSeats.come_back(state, who)
	(state.characters[who] as Character).change_opinion(int(repo.bal("free_opinion")), Msg.make("opinion.reason.freed"), state.tick)
	return [Effect.Deed.new("freed", "", who, Msg.make("outcome.council.freed", {"character": who})),
		__pay(state, int(repo.bal("free_legitimacy")), Msg.make("outcome.council.let_go", {"character": who}))]


## What taking `who` away by `mode` (IMPRISON, EXILE) costs the crown's legitimacy (0 or less).
static func legitimacy_of(repo: DataRepository, state: GameState, who: String, mode: String) -> int:
	return int(repo.bal(mode + ("_legitimacy_proven" if is_proven(repo, state, who) else "_legitimacy")))


## Whether the king can show what he punishes `who` for: an audit caught them, he knows them to
## stand in a faction whose conspiracy has been told him, or the story gave him the proof
## (data/council/crown_proofs.csv).
static func is_proven(repo: DataRepository, state: GameState, who: String) -> bool:
	return state.caught.any(func(once: CaughtSkim) -> bool: return once.who == who) \
		or state.factions.keys().any(func(faction: String) -> bool: return __known_plotter(repo, state, faction, who)) \
		or repo.crown_proofs.any(func(proof: CrownProof) -> bool:
			return proof.person == who and TriggerDsl.evaluate(proof.requires, state, repo))


## Those at court who would hold it against the king, sorted: tied to `who` by blood or marriage,
## or of their house with a seat at the council or a part in the story (StoryPeople); not one who
## has no love for them. The rest of a house answers through its regard for the crown.
static func kin_of(repo: DataRepository, state: GameState, who: String) -> Array[String]:
	var family := (state.characters[who] as Character).family_name
	var out: Array[String] = []
	for id: String in state.characters:
		if id == who or not FactionSystem.at_kings_court(repo, state, id) or Tie.feeling(state, id, who) < 0.0:
			continue
		var tie := Tie.edge(state, id, who)
		var one := state.characters[id] as Character
		if (tie != null and tie.type in __BY_BLOOD) \
				or (family != "" and one.family_name == family and (one.seat != "" or repo.story_needs.has(id))):
			out.append(id)
	out.sort()
	return out


## The orders on `who` for their page: the cell and exile, or for one the king holds the way out.
static func offers(who: String, held: bool) -> Array[OrderOffer]:
	if held:
		return [OrderOffer.new(ActionRequest.make(FREE, {}, who), Msg.make("card.order.free"))]
	return [OrderOffer.new(ActionRequest.make(ORDER, {"mode": IMPRISON}, who), Msg.make("card.order.imprison")),
		OrderOffer.new(ActionRequest.make(ORDER, {"mode": EXILE}, who), Msg.make("card.order.exile"))]


## Whether `who` sits in the crown's cells: held, and gone from the court.
static func in_a_cell(state: GameState, who: String) -> bool:
	return (state.characters[who] as Character).is_held() and not FactionSystem.at_court(state, who)


## Everybody in the crown's cells, by id.
static func in_cells(state: GameState) -> Array[String]:
	var held: Array[String] = []
	for who: String in state.characters:
		if in_a_cell(state, who):
			held.append(who)
	held.sort()
	return held


static func __removal_refusal(repo: DataRepository, state: GameState, who: String) -> Dictionary:
	if who == __KING:
		return Msg.make("order.refused.punish_king")
	if in_a_cell(state, who):
		return Msg.make("order.refused.punish_in_a_cell", {"character": who})
	if not FactionSystem.at_kings_court(repo, state, who):
		return Msg.make("order.refused.punish_out_of_reach", {"character": who})
	if MilitaryIndex.is_captive(state, who):
		return Msg.make("order.refused.punish_captive", {"character": who})
	var seat := (state.characters[who] as Character).seat
	if seat != "" and not repo.candidates.any(func(row: SeatCandidate) -> bool: return row.seat == seat):
		return Msg.make("order.refused.punish_no_successor", {"character": who, "seat": seat})
	if StoryPeople.needed(repo, state, who):
		return Msg.make("order.refused.punish_unsettled", {"character": who})
	for id: String in MilitaryIndex.cohorts_of(state, who):
		var place := state.military_cohorts[id]
		if place.fit + place.wounded > 0 and HouseLevies.engaged(repo, state, place.unit_code):
			return Msg.make("order.refused.punish_engaged", {"character": who, "regiment": place.unit_code})
	return Msg.ok()


static func __take_away(repo: DataRepository, state: GameState, who: String, mode: String) -> Array[Effect]:
	var legitimacy := legitimacy_of(repo, state, who, mode)   # before he is out of his faction
	var why := Msg.make("outcome.council.shown_why" if is_proven(repo, state, who) else "outcome.council.gave_no_reason", {"character": who})
	var jailed := mode == IMPRISON
	__remove(repo, state, who, Msg.make("army.personnel.imprisoned" if jailed else "army.personnel.exiled"))
	var person: Character = state.characters[who]
	person.hold(jailed)
	person.change_opinion(int(repo.bal(mode + "_opinion")), Msg.make("opinion.reason.imprisoned" if jailed else "opinion.reason.exiled"), state.tick)
	var out: Array[Effect] = []
	if jailed:
		out.append(Effect.Deed.new("imprisoned", "", who, Msg.make("outcome.council.imprisoned", {"character": who})))
		out.append_array(leave_feud(repo, state, who, Msg.make("opinion.reason.kin_imprisoned", {"character": who})))
	else:
		out.append(Effect.Deed.new("exiled", "", who, Msg.make("outcome.council.exiled", {"character": who})))
		out.append_array(leave_feud(repo, state, who, Msg.make("opinion.reason.kin_exiled", {"character": who})))
	out.append(__pay(state, legitimacy, why))
	return out


static func __pay(state: GameState, legitimacy: int, why: Dictionary) -> Effect:
	Purses.move(state, "legitimacy", legitimacy, why, true)
	return Change.OfMetric.new("legitimacy", legitimacy, why)


## `who` is out of the court, the council, their regiment and every faction.
static func __remove(repo: DataRepository, state: GameState, who: String, why: Dictionary) -> void:
	MilitaryCommanders.relieve(state, who, why)
	var home := MilitaryRoster.person_goes_home(repo, state, "punished:%d" % state.absolute_day(), who, why)
	if not home.is_ok():
		push_error("Punishments: %s" % [home.error])
	for faction in FactionSystem.all_of(state, who):
		if FactionSystem.leader_of(repo, state, faction) == who:
			FactionSystem.end(repo, state, faction, Msg.make("faction.reason.leaderless"))
		else:
			FactionSystem.leave(repo, state, faction, who, Msg.make("faction.reason.gone"))
	@warning_ignore("return_value_discarded")  # the empty seat is a concern of the council's
	CouncilSeats.vacate(state, who)


## The kin of `who` at court hold it against the king for good; the ledger lines, one for them all
## and one for each who sits at the council.
static func leave_feud(repo: DataRepository, state: GameState, who: String, reason: Dictionary) -> Array[Effect]:
	var out: Array[Effect] = []
	var kin := kin_of(repo, state, who)
	if kin.is_empty():
		return out
	out.append(Effect.Note.new("council", Msg.make("outcome.council.feud", {"character": who})))
	for id in kin:
		var tie := Tie.edit_of(state, id, __KING)
		tie.move(minf(0.0, repo.bal("feud_tie") - tie.sentiment), reason, state.tick)
		tie.become(Tie.FEUD, tie.sentiment)
		var line := OpinionDrift.move(state, id, int(repo.bal("feud_opinion")), reason)
		if id in state.council.values():
			out.append(line)
	return out


static func __known_plotter(repo: DataRepository, state: GameState, faction: String, who: String) -> bool:
	var f := state.factions[faction]
	return f.told != "" and repo.faction_stages[f.told].rank >= repo.faction_stages[__PLOT].rank \
		and f.members.has(who) and not f.members[who].hidden
