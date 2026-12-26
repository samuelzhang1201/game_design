extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## Filling an empty seat at the council (CouncilSeats): who can be asked, the order and its
## refusals, what the council says of the empty chair, and who speaks from it afterwards.

const SEAT := "chancellor"
const QUEEN := "char_queen"
const CORINA := "char_lady_corina"
const TESSA := "char_guildmaster_tessa"

var data: DataRepository
var state: GameState


func before_each() -> void:
	data = SuiteData.repo()
	state = SuiteData.campaign(data, 42)
	state.tick = 14
	state.council_phase_kept = CouncilPhase.GUIDED   # the council proposes orders for ever
	state.metrics["treasury"] = 60000.0
	state.metrics["grain"] = 60000.0
	EventEffects.apply("leave_court:%s:gone" % state.council[SEAT], state, data)


func __ask(who: String, seat := SEAT) -> ActionRequest:
	return ActionRequest.make(CouncilSeats.RECRUIT, {"seat": seat, "candidate": who})


func __why(who: String, seat := SEAT) -> String:
	return Msg.key_of(ActionSystem.new(data).validate(__ask(who, seat), state))


func __fill(who: String) -> OrderOutcome:
	assert_eq(__why(who), "")
	return ActionSystem.new(data).execute(__ask(who), state)


func __opinion(who: String) -> int:
	return (state.characters[who] as Character).opinion


func __asked() -> Array:
	return CouncilSeats.open_rows(data, state, SEAT).map(func(row: SeatCandidate) -> String: return row.candidate)


func __advice() -> Array:
	return SuggestionGenerator.new(data, ActionSystem.new(data)).generate(state, ConcernScanner.scan(state, data)).filter(
		func(sug: Dictionary) -> bool: return (sug["request"] as ActionRequest).action_code == CouncilSeats.RECRUIT)


func test_every_row_names_a_person_a_seat_and_who_speaks_for_them() -> void:
	assert_gt(data.candidates.size(), 1)
	for row in data.candidates:
		assert_true(state.characters.has(row.candidate), row.candidate)
		assert_true(data.seats.has(row.seat) and data.seats.has(row.put_forward_by), row.candidate)
		assert_gt(row.from_tick, 12, "nobody is asked in the first year")


func test_the_chair_is_filled_and_paid_for() -> void:
	var purse: float = state.metrics["treasury"]
	var before := {QUEEN: __opinion(QUEEN), CORINA: __opinion(CORINA), TESSA: __opinion(TESSA)}
	var out := __fill(QUEEN)
	assert_eq(String(state.council[SEAT]), QUEEN)
	assert_eq((state.characters[QUEEN] as Character).seat, SEAT)
	assert_eq(purse - float(state.metrics["treasury"]),
		OrderCost.gold_of(data, CouncilSeats.RECRUIT) + CouncilSeats.price_of(data, __ask(QUEEN).params))
	assert_eq(__opinion(QUEEN) - int(before[QUEEN]), int(data.bal("recruit_opinion")))
	for who: String in [CORINA, TESSA]:
		assert_eq(__opinion(who) - int(before[who]), int(data.bal("recruit_passed_over_opinion")), who + " was passed over")
	assert_has(out.effects.map(func(e: Effect) -> String: return Msg.key_of(e.line(data)) if e.line(data) is Dictionary else ""),
		"outcome.council.seated")
	assert_eq(__asked(), [], "nobody else can be asked to it")
	assert_eq(__why(CORINA), "order.refused.seat_held")


func test_a_better_candidate_costs_more() -> void:
	var rows := CouncilSeats.open_rows(data, state, SEAT)
	var skill := data.seats[SEAT].primary_skill
	rows.sort_custom(func(a: SeatCandidate, b: SeatCandidate) -> bool: return a.gold < b.gold)
	for i in range(1, rows.size()):
		assert_true((state.characters[rows[i].candidate] as Character).skills[skill]
			>= (state.characters[rows[i - 1].candidate] as Character).skills[skill], rows[i].candidate)


func test_who_cannot_be_asked() -> void:
	assert_eq(__why("char_marshal"), "order.refused.no_candidate", "one who has a seat")
	assert_eq(__why("nobody"), "order.refused.no_candidate")
	assert_eq(__why(QUEEN, "jester"), "order.refused.no_such_seat")
	assert_eq(__why("char_lord_malvern"), "order.refused.no_candidate", "one no row names")
	EventEffects.apply("flag:struck_first", state, data)
	assert_eq(__asked(), [QUEEN, TESSA], "not Corina once the crown's men sat in her hall")
	EventEffects.apply("leave_court:%s:gone" % TESSA, state, data)
	assert_eq(__asked(), [QUEEN], "nor one who left the court")
	state.tick = 13
	assert_eq(__asked(), [], "nor anybody in the first year")


func test_one_who_thinks_ill_of_the_king_will_not_serve() -> void:
	(state.characters[QUEEN] as Character).opinion = int(data.bal("recruit_min_opinion")) - 1
	assert_eq(__why(QUEEN), "order.refused.will_not_serve")
	assert_false(__advice().any(func(s: Dictionary) -> bool: return s["request"].params["candidate"] == QUEEN))


func test_the_price_must_be_in_the_purse() -> void:
	state.metrics["treasury"] = OrderCost.gold_of(data, CouncilSeats.RECRUIT) + 1.0
	assert_eq(__why(QUEEN), "order.refused.no_gold")


## The council speaks of the empty chair, and two ministers name two people for it; it says
## no more of it when the chair is taken.
func test_the_council_raises_the_empty_chair() -> void:
	TownWalls.begin(data, state, TownWalls.most_exposed(data, state))   # or the Marshal speaks of the open towns too
	var concerns := ConcernScanner.scan(state, data)
	assert_eq(concerns.map(func(c: Dictionary) -> String: return c["metric"]), [ConcernScanner.EMPTY_SEATS])
	var advice := __advice()
	assert_eq(advice.map(func(s: Dictionary) -> String: return s["request"].params["candidate"]), [QUEEN, CORINA])
	assert_ne(advice[0]["seat"], advice[1]["seat"])
	for sug: Dictionary in advice:
		var cost := Words.text(data, state, sug["tradeoff"])
		var paid := roundi(OrderCost.gold_of(data, CouncilSeats.RECRUIT)) + CouncilSeats.price_of(data, sug["request"].params)
		assert_string_contains(cost, str(paid), "the whole price, the order's own gold in it")
		assert_string_contains(cost, (state.characters[sug["request"].params["candidate"]] as Character).display_name)
	__fill(QUEEN)
	assert_eq(ConcernScanner.scan(state, data), [])


## The council speaks of the chair at each month's end until it is taken, and what its emptiness
## cost the crown ends with it.
func test_a_month_with_the_chair_empty_and_one_with_it_taken() -> void:
	var kept := state.copy()
	var spoken := func(report: TickReport) -> bool: return report.concerns.any(
		func(c: Dictionary) -> bool: return c["metric"] == ConcernScanner.EMPTY_SEATS)
	assert_true(spoken.call(TickEngine.new(data).advance(state)), "empty")
	assert_eq(ActionSystem.new(data).execute(__ask(QUEEN), kept).ok, true)
	assert_false(spoken.call(TickEngine.new(data).advance(kept)), "taken")
	var skill := float((kept.characters[QUEEN] as Character).skills["sk_admin"]) * data.seats[SEAT].capacity_per_skill
	assert_almost_eq(float(kept.metrics["admin_capacity"]) - float(state.metrics["admin_capacity"]),
		data.bal("chancellor_vacancy_penalty") + skill, 0.001)


## Who sits in the chair speaks for it and is found at the table.
func test_the_new_one_speaks_from_the_chair() -> void:
	assert_ne(ConcernScanner.speaker(state, data, SEAT), SEAT)
	__fill(TESSA)
	state.metrics["unrest"] = 90.0
	var concerns := ConcernScanner.scan(state, data)
	assert_eq(String(concerns[0]["seat"]), SEAT)
	assert_true(SuggestionGenerator.new(data, ActionSystem.new(data)).generate(state, concerns).any(
		func(sug: Dictionary) -> bool: return sug["seat"] == SEAT), "and suggests")
	var report := TickReport.new()
	report.tick = state.tick
	report.concerns = concerns
	assert_true(ConversationBeats.build(report, state, data).any(
		func(beat: ConversationBeats.Beat) -> bool:
			return beat is ConversationBeats.OfMinister and beat.portrait_id == TESSA), "and is seen speaking")
	assert_has(LocationSystem.occupants(data, state, Location.DEFAULT), TESSA)
	var back := GameState.from_dict(state.to_dict())
	assert_eq(back.council, state.council, "a save keeps who sits there")


func test_the_typed_order_knows_who_can_be_asked() -> void:
	assert_string_contains(PromptBuilder.action_catalog(state, data), "seat chancellor: %s, %s, %s" % [QUEEN, CORINA, TESSA])
	__fill(QUEEN)
	assert_false("Candidates for" in PromptBuilder.action_catalog(state, data))


## A scene that means Aldwin Reeve does not play for whoever has his chair.
func test_the_first_chancellors_scene_is_not_the_next_ones() -> void:
	__fill(QUEEN)
	assert_true(TriggerDsl.evaluate("seat_filled=chancellor", state, data))
	assert_false(TriggerDsl.evaluate("holds=chancellor:char_chancellor", state, data))
	EventEffects.apply("flag:c0_knife_hunt;branch:c0_br_knife", state, data)
	assert_has(state.event_state.scheduled.map(func(beat: EventState.Beat) -> String: return beat.event_id), "c0_20kc")
