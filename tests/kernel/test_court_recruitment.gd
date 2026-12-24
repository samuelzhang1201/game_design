extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## Filling an empty council seat (CourtRecruitment): the candidates of
## data/council/candidates.csv, the order and its refusals, what the council
## says about an empty chair, and the scene that means the man.

const RECRUIT := CourtRecruitment.ACTION

var data: DataRepository

func before_all() -> void:
	data = SuiteData.repo()

## A campaign past its first year whose `seat` has fallen vacant.
func _vacated(seat: String = "chancellor") -> GameState:
	var state := SuiteData.campaign(data, 42)
	state.tick = 14
	state.metrics["treasury"] = 5000.0
	EventEffects.apply("leave_court:%s:gone" % state.council[seat], state, data)
	return state

func _order(person: String, seat: String = "chancellor") -> ActionRequest:
	return ActionRequest.make(RECRUIT, {"seat": seat}, person)

func _recruit(state: GameState, person: String, seat: String = "chancellor") -> Dictionary:
	return OrderPipeline.apply_order(data, state, TickEngine.new(data), [_order(person, seat)], [], {}, "order")

func _refusal(state: GameState, person: String, seat: String = "chancellor") -> String:
	return Msg.key_of(ActionSystem.new(data).validate(_order(person, seat), state))

func test_every_row_names_a_person_and_a_seat() -> void:
	var people := {}
	for row: Dictionary in data.roles:
		people[String(row["id"])] = true
	assert_gt(data.candidates.size(), 0)
	for row: Dictionary in data.candidates:
		var id := String(row["character_id"])
		assert_true(people.has(id), "%s is a person of the roles table" % id)
		assert_true(data.seats.has(String(row["seat_code"])), "%s: %s" % [id, row["seat_code"]])
		assert_true(int(row["gold"]) >= 0 and int(row["from_month"]) > 12, "%s: not before the second year" % id)

func test_every_founding_seat_has_someone_to_ask() -> void:
	for seat: String in ["chancellor", "marshal", "steward", "spymaster", "chaplain"]:
		assert_gt(CourtRecruitment.open_candidates(data, _vacated(seat), seat).size(), 0, seat)

func test_an_order_seats_the_candidate_and_is_paid_for() -> void:
	var state := _vacated()
	var queen: Character = state.characters["char_queen"]
	var other: Character = state.characters["char_lord_malvern"]
	var opinions := [queen.opinion, other.opinion]
	var out := _recruit(state, "char_queen")
	assert_eq(out["rejected"], [])
	assert_eq(state.council.get("chancellor"), "char_queen")
	assert_eq(queen.seat, "chancellor")
	assert_eq(state.metrics["treasury"], 5000.0 - 40.0 - CourtRecruitment.price(data, "chancellor", "char_queen"))
	assert_eq(queen.opinion, opinions[0] + int(data.bal("recruit_appointed_opinion")), "the one seated")
	assert_eq(other.opinion, opinions[1] + int(data.bal("recruit_passed_over_opinion")), "one passed over")
	var said: Array = out["executed"][0]["effects"].map(
		func(e: Dictionary) -> String: return Words.text(data, state, e["reason"]))
	assert_has(said, "%s takes the chancellor's chair" % queen.display_name)
	assert_has(LocationSystem.occupants(data, state, "council_chamber"), "char_queen", "they sit at the table")

func test_the_better_candidate_costs_more() -> void:
	assert_gt(CourtRecruitment.price(data, "chancellor", "char_lady_corina"),
		CourtRecruitment.price(data, "chancellor", "char_lord_malvern"))

func test_the_refusals() -> void:
	var state := SuiteData.campaign(data, 42)
	state.tick = 14
	assert_eq(_refusal(state, "char_queen"), "order.refused.seat_taken", "the chair is held")
	state = _vacated()
	assert_eq(_refusal(state, "char_marshal"), "order.refused.not_a_candidate", "another chair's holder")
	assert_eq(_refusal(state, "char_chancellor"), "order.refused.not_a_candidate", "one gone from court")
	assert_eq(_refusal(state, "char_queen", "admiral"), "order.refused.not_a_candidate", "no row for it")
	state.tick = 12
	assert_eq(_refusal(state, "char_queen"), "order.refused.not_a_candidate", "not in the first year")
	state.tick = 14
	(state.characters["char_queen"] as Character).opinion = int(data.bal("recruit_min_opinion")) - 1
	assert_eq(_refusal(state, "char_queen"), "order.refused.will_not_serve")

func test_a_refused_order_charges_nothing() -> void:
	var state := _vacated()
	(state.characters["char_queen"] as Character).opinion = -50
	var before := SaveLoad.state_hash(state)
	assert_eq(_recruit(state, "char_queen")["executed"], [])
	assert_eq(SaveLoad.state_hash(state), before)

func test_the_candidates_price_is_counted_before_the_order() -> void:
	var state := _vacated()
	state.metrics["treasury"] = 50.0   # the retainer of 40, not the Queen's 120 on top
	assert_eq(_refusal(state, "char_queen"), "order.refused.treasury_short")

func test_a_commander_lays_down_the_command() -> void:
	var state := _vacated("marshal")
	var reason := Msg.make("outcome.king.journey")
	var code := ""
	for regiment: String in state.military_rosters:
		if MilitaryCommanders.eligible_for_unit(data, state, regiment, "char_captain_hale"):
			code = regiment
			break
	assert_ne(code, "", "Hale can command a regiment")
	MilitaryCommanders.assign(data, state, code, "char_captain_hale", reason)
	assert_eq(_recruit(state, "char_captain_hale", "marshal")["rejected"], [])
	assert_eq((state.military_rosters[code] as UnitRoster).commander_id, "")

## The report a month's end would make of this state.
func _report(state: GameState) -> TickReport:
	var report := TickReport.new()
	report.tick = state.tick
	report.concerns = ConcernScanner.scan(state, data)
	report.suggestions = SuggestionGenerator.new(data, ActionSystem.new(data)).generate(state, report.concerns)
	return report

func _minister_lines(state: GameState, id: String) -> Array:
	for beat: Dictionary in ConversationBeats.build(_report(state), state, data):
		if beat["kind"] == "minister" and beat["portrait_id"] == id:
			return (beat["text"] as Array).map(
				func(line: Variant) -> String: return Words.text(data, state, line))
	return []

func test_the_council_raises_the_empty_chair_and_suggests_who() -> void:
	var state := _vacated("steward")
	var report := _report(state)
	var recruits: Array = report.suggestions.filter(
		func(s: Dictionary) -> bool: return s["request"].action_code == RECRUIT)
	assert_gt(recruits.size(), 0, "the candidates are suggested")
	for sug: Dictionary in recruits:
		assert_eq(sug["request"].params, {"seat": "steward"})
	var spoken := " ".join(_minister_lines(state, "char_chancellor"))
	assert_string_contains(spoken, "Steward's chair stands empty")
	assert_string_contains(spoken, (state.characters[recruits[0]["request"].target] as Character).display_name)
	assert_false(spoken.contains("{") or spoken.contains("[missing"), spoken)

func test_with_the_chancellor_gone_another_seat_raises_it() -> void:
	var raised: Array = ConcernScanner.seat_vacancies(_vacated(), data)
	assert_eq(raised.size(), 1)
	assert_eq(raised[0]["seat"], "marshal")
	assert_eq(raised[0]["vacant"], "chancellor")

func test_no_chair_is_raised_while_every_seat_is_held() -> void:
	var state := SuiteData.campaign(data, 42)
	state.tick = 14
	assert_eq(ConcernScanner.seat_vacancies(state, data), [])

func test_the_one_seated_speaks_for_the_seat() -> void:
	var state := _vacated("steward")
	_recruit(state, "char_guildmaster_tessa", "steward")
	state.metrics["grain"] = 0.0
	assert_gt(_minister_lines(state, "char_guildmaster_tessa").size(), 0)

func test_the_model_is_told_who_can_be_asked() -> void:
	var catalog := PromptBuilder.action_catalog(_vacated(), data)
	assert_string_contains(catalog, "char_queen: params {\"seat\": \"chancellor\"}")
	assert_false(PromptBuilder.action_catalog(SuiteData.campaign(data, 42), data).contains("Candidates for"))

func test_a_scene_that_means_the_man_asks_for_the_man() -> void:
	var state := SuiteData.campaign(data, 42)
	assert_true(TriggerDsl.evaluate("holds=chancellor:char_chancellor", state, data))
	state = _vacated()
	_recruit(state, "char_queen")
	assert_true(TriggerDsl.evaluate("seat_filled=chancellor", state, data), "the chair is filled")
	assert_false(TriggerDsl.evaluate("holds=chancellor:char_chancellor", state, data), "not by him")
