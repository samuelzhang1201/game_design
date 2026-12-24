extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## CourtTies: who becomes rivals or friends, from what, one pair a month, and where the
## player reads why.

const MARSHAL := "char_marshal"
const CHANCELLOR := "char_chancellor"
const CHAPLAIN := "char_chaplain"
const STEWARD := "char_steward"
const QUILL := "char_spymaster"
const CORINA := "char_lady_corina"

var data: DataRepository
var state: GameState


func before_each() -> void:
	data = SuiteData.repo()
	state = SuiteData.campaign(data, 42)
	state.characters[CORINA].skills["sk_intrigue"] = 0   # her eye on a seat has a test of its own


## The king decides `times` times this month: a decision both `one` and `other` care about, on
## which they stand alike or opposed.
func _decide(one: String, other: String, alike: bool, times := 1, what := "the salt duty") -> void:
	for i in times:
		for who: String in [one, other]:
			var delta := 3 if who == one or alike else -3
			state.characters[who].change_opinion(delta, Msg.make(OpinionDrift.REASON, {"label": what,
				"stance": "approves" if delta > 0 else "opposes", "axis": "militarism"}), state.tick)


func _tie(one: String, other: String) -> String:
	var tie := RelationshipGraph.edge(state, one, other)
	return tie.type if tie != null else ""


func test_two_ministers_become_rivals_over_the_kings_decisions() -> void:
	state.tick = 3
	_decide(MARSHAL, CHANCELLOR, false, 3)
	assert_eq(CourtTies.settle_month(data, state).size(), 0, "three times is not yet a rivalry")
	_decide(MARSHAL, CHANCELLOR, false)
	assert_eq(CourtTies.settle_month(data, state).size(), 2, "both ways")
	assert_eq([_tie(MARSHAL, CHANCELLOR), _tie(CHANCELLOR, MARSHAL)], [Tie.RIVAL, Tie.RIVAL])
	RelationshipGraph.drift(state, data)
	assert_eq(RelationshipGraph.feeling(state, MARSHAL, CHANCELLOR), data.bal("tie_rival_sentiment"), "it does not heal away")


func test_a_rivalry_needs_both_ambitious_and_more_quarrels_than_agreements() -> void:
	state.tick = 3
	_decide(MARSHAL, CHAPLAIN, false, 9)   # the chaplain wants nothing for himself
	_decide(MARSHAL, CHANCELLOR, false, 6)
	_decide(CHANCELLOR, MARSHAL, true, 3, "the levy")
	assert_eq(CourtTies.settle_month(data, state).size(), 0)


func test_a_decision_that_hardly_touches_one_of_them_sets_nobody_apart() -> void:
	state.tick = 3
	for i in 9:
		_decide(MARSHAL, CHANCELLOR, false)
		state.characters[CHANCELLOR].opinion_log[-1]["delta"] = -1
	assert_eq(CourtTies.settle_month(data, state).size(), 0)


func test_a_minister_finds_no_second_rival() -> void:
	state.tick = 3
	_decide(MARSHAL, CHANCELLOR, false, 9)
	CourtTies.settle_month(data, state)
	_decide(MARSHAL, STEWARD, false, 9, "the levy")
	assert_eq(CourtTies.settle_month(data, state).size(), 0)


func test_what_lies_more_than_a_year_back_no_longer_sets_them_apart() -> void:
	state.tick = 3
	_decide(MARSHAL, CHANCELLOR, false, 9)
	state.tick = 15
	assert_eq(CourtTies.settle_month(data, state).size(), 0)


func test_two_ministers_of_one_mind_become_friends_after_months_together() -> void:
	state.tick = 1
	_decide(CHANCELLOR, CHAPLAIN, true, 5)
	state.tick = 5
	assert_eq(CourtTies.settle_month(data, state).size(), 0, "four months together")
	state.tick = 6
	assert_eq(CourtTies.settle_month(data, state).size(), 2)
	assert_eq([_tie(CHANCELLOR, CHAPLAIN), _tie(CHAPLAIN, CHANCELLOR)], [Tie.FRIEND, Tie.FRIEND])


func test_tempers_that_do_not_go_together_make_no_friends() -> void:
	state.characters[CHAPLAIN].attributes["temper"] = 90
	state.tick = 1
	_decide(CHANCELLOR, CHAPLAIN, true, 9)
	state.tick = 6
	assert_eq(CourtTies.settle_month(data, state).size(), 0)


func test_a_courtier_with_the_skill_for_a_seat_is_a_rival_of_the_one_who_sits() -> void:
	var skill: int = state.characters[QUILL].skills["sk_intrigue"]
	state.tick = 5
	state.characters[CORINA].skills["sk_intrigue"] = skill - 4
	assert_eq(CourtTies.settle_month(data, state).size(), 0, "too far below him")
	state.characters[CORINA].skills["sk_intrigue"] = skill - 3
	CourtTies.settle_month(data, state)
	assert_eq([_tie(CORINA, QUILL), _tie(QUILL, CORINA)], [Tie.RIVAL, Tie.RIVAL])
	assert_ne(RelationshipGraph.edge(state, CORINA, QUILL).why(), RelationshipGraph.edge(state, QUILL, CORINA).why(), "each has a reason of their own")


func test_one_pair_a_month_and_the_rivals_first() -> void:
	state.tick = 1
	_decide(CHANCELLOR, CHAPLAIN, true, 9)
	_decide(MARSHAL, CHANCELLOR, false, 9, "the levy")
	state.tick = 6
	CourtTies.settle_month(data, state)
	assert_eq([_tie(MARSHAL, CHANCELLOR), _tie(CHANCELLOR, CHAPLAIN)], [Tie.RIVAL, ""])
	state.tick = 7
	CourtTies.settle_month(data, state)
	assert_eq(_tie(CHANCELLOR, CHAPLAIN), Tie.FRIEND)
	state.tick = 8
	assert_eq(CourtTies.settle_month(data, state).size(), 0, "nor the same pair twice")


func test_an_older_tie_stands_and_an_acquaintance_becomes_more() -> void:
	state.tick = 3
	RelationshipGraph.adjust(state, MARSHAL, STEWARD, 10.0, "a debt paid", 2)
	_decide(MARSHAL, STEWARD, false, 9)
	_decide(CHANCELLOR, STEWARD, false, 9, "the levy")   # they hold a grudge against each other already
	CourtTies.settle_month(data, state)
	assert_eq(_tie(MARSHAL, STEWARD), Tie.RIVAL)
	assert_eq(RelationshipGraph.feeling(state, MARSHAL, STEWARD), 10.0 + data.bal("tie_rival_sentiment"))
	state.tick = 4
	assert_eq(CourtTies.settle_month(data, state).size(), 0)
	assert_eq(_tie(CHANCELLOR, STEWARD), "grudge")


func test_who_has_gone_from_the_court_makes_no_ties() -> void:
	state.characters[CORINA].skills["sk_intrigue"] = 20
	state.characters[CORINA].flags.append(Character.LEFT_COURT)
	state.tick = 5
	assert_eq(CourtTies.settle_month(data, state).size(), 0)


func test_the_player_reads_why_in_the_letter_the_dossier_and_the_ledger() -> void:
	state.tick = 3
	_decide(MARSHAL, CHANCELLOR, false, 5)
	CourtTies.settle_month(data, state)
	var letter: Dictionary = state.missives[-1]
	assert_string_contains(Words.text(data, state, letter["title"]), "rivals")
	assert_string_contains(Words.text(data, state, letter["facts"][0]["text"]), "the salt duty")
	assert_string_contains("\n".join(Words.each(data, state, RelationshipGraph.ties_for(state, MARSHAL))), "the salt duty")
	var links := Ledger.galaxy(data, state, {}).links.filter(func(l: LedgerLink) -> bool:
		return l.id == "rival|character:%s|character:%s" % [MARSHAL, CHANCELLOR])
	assert_eq(links.size(), 1)
	assert_string_contains("\n".join(Words.each(data, state, LedgerCards.thread_entry(data, state, links[0]).lines)), "the salt duty")


func test_a_tie_survives_the_save() -> void:
	state.tick = 3
	_decide(MARSHAL, CHANCELLOR, false, 5)
	CourtTies.settle_month(data, state)
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	assert_eq(JSON.stringify(back.to_dict()["relationships"]), JSON.stringify(state.to_dict()["relationships"]))
	assert_eq(RelationshipGraph.edge(back, MARSHAL, CHANCELLOR).baseline, data.bal("tie_rival_sentiment"))


func test_the_month_makes_the_tie_and_reports_it() -> void:
	state.tick = 3
	_decide(MARSHAL, CHANCELLOR, false, 9)
	var report := TickEngine.new(data).advance(state)
	assert_true(report.relationship_deltas.any(func(c: Change.OfRelationship) -> bool:
		return c.from == MARSHAL and c.to == CHANCELLOR and not Msg.is_blank(c.reason)))
