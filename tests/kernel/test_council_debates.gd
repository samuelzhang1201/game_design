extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## CouncilDebates: which decisions set two ministers against each other, what the king's ruling
## leaves on both, and how a debate nobody rules on ends.

const MARSHAL := "char_marshal"
const STEWARD := "char_steward"
const CHAPLAIN := "char_chaplain"
const QUILL := "char_spymaster"

var data: DataRepository
var state: GameState
var actions: ActionSystem


func before_each() -> void:
	data = SuiteData.repo()
	state = SuiteData.campaign(data, 42)
	state.metrics["treasury"] = 10000.0
	state.metrics["strategic"] = 10000.0
	actions = ActionSystem.new(data)


## An order whose own cooldown stands in nobody's way here.
func _order(code: String, params := {}) -> OrderOutcome:
	if code != CouncilDebates.RULE:
		state.cooldowns.erase(code)
	return actions.execute(ActionRequest.make(code, params), state)


func _why_not(side: Variant) -> String:
	return Msg.key_of(actions.validate(ActionRequest.make(CouncilDebates.RULE, {"side": side}), state))


func _opinion(who: String) -> int:
	return state.characters[who].opinion


func _said(who: String) -> String:
	return Msg.key_of(state.characters[who].opinion_log[-1].reason)


## A month's turn, as the debate sees it.
func _month_passes() -> Array[Change.OfRelationship]:
	state.tick += 1
	return CouncilDebates.settle_month(data, state)


func test_a_levy_sets_the_marshal_against_the_steward() -> void:
	_order("LEVY_RAISE")
	var debate := CouncilDebates.standing(state)
	assert_not_null(debate)
	assert_eq([debate.favours, debate.opposes, debate.axis, debate.order], [MARSHAL, STEWARD, "militarism", "LEVY_RAISE"])
	assert_eq(debate.since_day, state.absolute_day())


func test_one_debate_stands_at_a_time() -> void:
	_order("LEVY_RAISE")
	_order("LAW_SET", {"law": "church_policy", "value": "tithe"})
	assert_eq(state.debate.order, "LEVY_RAISE")


func test_a_law_is_argued_over_by_its_own_name() -> void:
	_order("LAW_SET", {"law": "church_policy", "value": "tithe"})
	assert_eq([state.debate.favours, state.debate.opposes, state.debate.axis], [QUILL, CHAPLAIN, "orthodoxy"])
	assert_eq(state.debate.label, LawEffects.phrase("church_policy", "tithe"))


func test_an_answer_in_council_is_argued_over_too() -> void:
	for row: Dictionary in data.event_choices_all():
		if float(row["militarism"]) >= data.bal("debate_weight") and absf(float(row["centralism"])) + absf(float(row["orthodoxy"])) \
				+ absf(float(row["tax_incidence"])) == 0.0 and String(row["requires"]) == "":
			state.pending_event = PendingEvent.of(row["event_id"])
			state.pending_event.offer(row["choice_id"])
			EventSystem.new(data).apply_choice(row["choice_id"], state)
			assert_eq([state.debate.favours, state.debate.opposes, state.debate.order], [MARSHAL, STEWARD, "EVENT_CHOICE"])
			return
	fail_test("no choice of the chapter speaks for the army alone")


func test_a_trifle_or_a_calm_council_brings_no_debate() -> void:
	var drift: Array[Change.OfOpinion] = [Change.OfOpinion.new(MARSHAL, 6, "x"), Change.OfOpinion.new(STEWARD, -2, "x")]
	assert_not_null(CouncilDebates.clash(data, state, {"militarism": data.bal("debate_weight")}, drift))
	assert_null(CouncilDebates.clash(data, state, {"militarism": data.bal("debate_weight") - 1.0}, drift))
	state.characters[STEWARD].attributes["temper"] = int(data.bal("debate_temper")) - 1
	assert_null(CouncilDebates.clash(data, state, {"militarism": data.bal("debate_weight")}, drift))


func test_a_ruling_leaves_its_reason_on_both_and_between_them() -> void:
	_order("LEVY_RAISE")
	var before := [_opinion(MARSHAL), _opinion(STEWARD)]
	var outcome := _order(CouncilDebates.RULE, {"side": STEWARD})
	assert_eq(_opinion(STEWARD) - before[1], int(data.bal("debate_side_opinion")))
	assert_eq(_opinion(MARSHAL) - before[0], int(data.bal("debate_against_opinion")))
	assert_eq([_said(STEWARD), _said(MARSHAL)], ["opinion.reason.debate_upheld", "opinion.reason.debate_overruled"])
	assert_lt(RelationshipGraph.feeling(state, MARSHAL, STEWARD), RelationshipGraph.feeling(state, STEWARD, MARSHAL),
		"the one ruled against takes it harder")
	assert_eq(Msg.key_of(RelationshipGraph.edge(state, MARSHAL, STEWARD).why()), "opinion.reason.debate_beaten_by")
	assert_eq(outcome.effects.size(), 4, "the ledger prints both opinions and both ties")
	assert_eq(OrderOutcome.of_row(outcome.to_dict()).to_dict(), outcome.to_dict())
	assert_null(state.debate)


func test_after_a_ruling_the_council_rests() -> void:
	_order("LEVY_RAISE")
	_order(CouncilDebates.RULE, {"side": CouncilDebates.NEITHER})
	_order("LEVY_RAISE")
	assert_null(state.debate)
	state.tick = int(state.cooldowns[CouncilDebates.RULE])
	_order("LEVY_RAISE")
	assert_not_null(state.debate)


func test_neither_costs_a_little_with_both() -> void:
	_order("LEVY_RAISE")
	var before := [_opinion(MARSHAL), _opinion(STEWARD)]
	_order(CouncilDebates.RULE, {"side": CouncilDebates.NEITHER})
	var lost := int(data.bal("debate_neither_opinion"))
	assert_eq([_opinion(MARSHAL) - before[0], _opinion(STEWARD) - before[1]], [lost, lost])


func test_a_debate_left_alone_for_a_month_settles_itself() -> void:
	state.tick = 1
	state.day = 20
	_order("LEVY_RAISE")
	var before := [_opinion(MARSHAL), _opinion(STEWARD)]
	state.day = 1
	assert_eq(_month_passes(), [], "ten days are not a month")
	assert_not_null(state.debate)
	assert_eq(_month_passes().size(), 2, "the two ties, for the month's report")
	assert_null(state.debate)
	var lost := int(data.bal("debate_neither_opinion"))
	assert_eq([_opinion(MARSHAL) - before[0], _opinion(STEWARD) - before[1]], [lost, lost])
	assert_eq([_said(MARSHAL), _said(STEWARD)], ["opinion.reason.debate_unheard", "opinion.reason.debate_unheard"])
	_order("LEVY_RAISE")
	assert_null(state.debate, "it rests after this too")


func test_a_ruling_is_refused_without_a_debate_or_for_a_third() -> void:
	assert_eq(_why_not(MARSHAL), "order.refused.no_debate")
	_order("LEVY_RAISE")
	assert_eq(_why_not(CHAPLAIN), "order.refused.debate_bad_side")
	assert_eq(_why_not(null), "order.refused.debate_bad_side")
	for side: String in [MARSHAL, STEWARD, CouncilDebates.NEITHER]:
		assert_eq(_why_not(side), "", side)


func test_the_letter_offers_the_three_answers_while_the_debate_stands() -> void:
	_order("LEVY_RAISE")
	var letter := state.missives[-1]
	assert_eq(letter.kind, "debate")
	var offers := MissiveLog.orders_of(data, state, letter)
	assert_eq(offers.map(func(o: OrderOffer) -> String: return o.request.params["side"]), [MARSHAL, STEWARD, CouncilDebates.NEITHER])
	assert_true(offers.all(func(o: OrderOffer) -> bool: return o.allowed()))
	actions.execute(offers[0].request, state)
	assert_eq(MissiveLog.orders_of(data, state, letter), [])


func test_a_minister_who_leaves_takes_the_debate_with_him() -> void:
	_order("LEVY_RAISE")
	EventEffects.apply("leave_court:%s:he rode home" % STEWARD, state, data, "x")
	assert_null(CouncilDebates.standing(state))
	assert_eq(_why_not(MARSHAL), "order.refused.no_debate")
	var before := _opinion(MARSHAL)
	_month_passes()
	assert_null(state.debate)
	assert_eq(_opinion(MARSHAL), before, "nobody is left to argue with")


func test_the_same_save_with_the_same_orders_has_the_same_debate() -> void:
	var twin := GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	_order("LEVY_RAISE")
	actions.execute(ActionRequest.make("LEVY_RAISE", {}), twin)
	assert_eq(twin.debate.to_dict(), state.debate.to_dict())
	var loaded := GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	assert_eq(loaded.debate.to_dict(), state.debate.to_dict(), "it is in the save")
	assert_eq(SaveLoad.state_hash(loaded), SaveLoad.state_hash(state))
