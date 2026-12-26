class_name CouncilLetters
extends RefCounted
## The letters of the court: the king's bond, two who became friends or rivals, a debate in the council.


## The page of the king's bond (Bond writes its lines), about the realm's home province.
static func bond(repo: DataRepository, state: GameState, facts: Array[Missive.Fact]) -> Missive:
	return Missive.new("bond", "truth", state.absolute_day(), MapManors.home_target(repo, state), Msg.make("letter.title.bond"), facts)


## Two at court have become rivals or friends (CourtTies), with what brought it about, as each
## of them sees it where they see it differently. About the LEDGER's people.
static func court_tie(state: GameState, pair: CourtTies.Pair) -> Missive:
	var who := {"character": pair.one, "character_to": pair.other}
	var facts: Array[Missive.Fact] = []
	if pair.ones_reason == pair.others_reason:
		facts.append(Missive.Said.new("why", Msg.make("letter.label.tie_why"), pair.ones_reason))
	else:
		facts.append(Missive.Said.new("one", Msg.make("letter.label.tie_side", {"character": pair.one}), pair.ones_reason))
		facts.append(Missive.Said.new("other", Msg.make("letter.label.tie_side", {"character": pair.other}), pair.others_reason))
	return Missive.new("court", "truth", state.absolute_day(), MapTarget.ledger("character"),
		Msg.make("letter.title.rivals" if pair.kind == Tie.RIVAL else "letter.title.friends", who), facts)


## Two ministers have fallen out over what the king did (CouncilDebates): who speaks for it, who
## against, and what it is about to them. Its orders are the king's three answers, while the
## debate stands (MissiveBoard.orders_of). About the LEDGER's people.
static func council_debate(debate: CouncilDebate) -> Missive:
	var facts: Array[Missive.Fact] = [
		Missive.Said.new("over", Msg.make("letter.label.debate_over"), debate.label),
		Missive.Said.new("favours", Msg.make("letter.label.debate_favours"), Msg.make("letter.text.person", {"character": debate.favours})),
		Missive.Said.new("opposes", Msg.make("letter.label.debate_opposes"), Msg.make("letter.text.person", {"character": debate.opposes})),
		Missive.Said.new("axis", Msg.make("letter.label.debate_axis"), Msg.make("letter.text.debate_axis", {"axis": debate.axis}))]
	return Missive.new("debate", "truth", debate.since_day, MapTarget.ledger("character"),
		Msg.make("letter.title.debate", {"character": debate.favours, "character_to": debate.opposes}), facts)
