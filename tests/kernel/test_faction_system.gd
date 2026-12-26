extends GutTest
## FactionSystem: a faction founded, moved, drawn to and told of, and the demand it
## brings before the council (COUNCIL_SYSTEM.md, "Factions"; C0-20, C0-23, C0-24, C0-27, C0-32), and the ways
## its story ends without a war (C0-36, C0-37).

const SuiteData := preload("res://tests/suite_data.gd")

const DUKE := "char_duke_tomas"
const CORINA := "char_lady_corina"
const EDGAR := "char_lord_edgar"
const QUEEN := "char_queen"
const PARTY := "half_brother"

var data: DataRepository
var s: GameState


func before_all() -> void:
	data = SuiteData.repo()


func before_each() -> void:
	s = SuiteData.campaign(data, 7)
	s.tick = 13
	EventState.edit_of(s).scheduled.clear()


func __party() -> Faction:
	return s.factions[PARTY]


## The next month, its settlement alone.
func __month() -> void:
	s.tick += 1
	FactionCourse.settle_month(data, s)


func __letters() -> Array:
	return s.missives.filter(func(m: Missive) -> bool: return m.kind == "faction")


func test_each_ending_founds_the_faction_it_earned() -> void:
	for ending: Array in [["c0_20j", "grumbling", 1], ["c0_20cn", "grumbling", 1], ["c0_20i", "grumbling", 1], ["c0_20w", "petition", 4]]:
		for c: EventChoice in data.chapter_event_choices.filter(func(r: EventChoice) -> bool: return r.event_id == ending[0]):
			var one := s.copy()
			EventEffects.apply(c.effects, one, data)
			var f := one.factions[PARTY]
			assert_eq(f.stage, ending[1], ending[0])
			assert_eq(f.members.size(), ending[2], ending[0])
			assert_true(f.members.has(DUKE))
			if ending[0] == "c0_20w":
				assert_true(f.members[QUEEN].hidden, "the king does not see the Queen in it")


func test_a_faction_is_founded_once() -> void:
	assert_true(FactionSystem.found(data, s, PARTY, "grumbling", 60, []))
	assert_false(FactionSystem.found(data, s, PARTY, "petition", 90, [CORINA]))
	assert_eq(__party().stage, "grumbling")


func test_commitment_follows_what_a_member_thinks_of_the_king() -> void:
	FactionSystem.found(data, s, PARTY, "petition", 50, [CORINA])
	s.characters[CORINA].opinion = -60
	__month()
	assert_eq(__party().members[CORINA].commitment, 52)
	s.characters[CORINA].opinion = 100
	__month()
	assert_eq(__party().members[CORINA].commitment, 50)
	for i in 20:
		__month()
	assert_false(__party().members.has(CORINA), "a friend of the king's leaves in the end")
	assert_true(__party().members.has(DUKE), "the leader stays")


## The log says what a member really gained, and says nothing where nothing moved.
func test_an_answer_moves_commitment_within_its_bounds() -> void:
	FactionSystem.found(data, s, PARTY, "petition", 95, [CORINA])
	assert_eq(FactionSystem.commit(s, PARTY, CORINA, 20, "refused"), {CORINA: 5} as Dictionary[String, int])
	assert_eq(__party().members[CORINA].commitment, 100)
	assert_eq(__party().history.back()["delta"], 5)
	var lines := __party().history.size()
	assert_eq(FactionSystem.commit(s, PARTY, CORINA, 20, "refused again"), {} as Dictionary[String, int])
	assert_eq(__party().history.size(), lines)


## A copy of the state is its own, and the write seal sees a faction written past it.
func test_a_faction_is_copied_and_sealed() -> void:
	FactionSystem.found(data, s, PARTY, "petition", 75, [CORINA])
	var one := s.copy()
	assert_eq(one.fingerprints()["factions"], s.fingerprints()["factions"])
	FactionSystem.commit(one, PARTY, CORINA, -10, "elsewhere")
	assert_eq(__party().members[CORINA].commitment, 75)
	assert_ne(one.fingerprints()["factions"], s.fingerprints()["factions"])


func test_it_draws_in_who_has_a_grievance_and_no_loyalty() -> void:
	FactionSystem.found(data, s, PARTY, "grumbling", 60, [])
	__month()
	assert_eq(__party().member_ids(), [DUKE, CORINA] as Array[String])
	s.characters[EDGAR].opinion = -60
	s.characters[EDGAR].attributes.merge({"loyalty": 45, "ambition": 45}, true)
	__month()
	assert_does_not_have(__party().member_ids(), EDGAR, "nobody has spoken to him")
	RelationshipGraph.adjust(s, EDGAR, DUKE, 5.0, "a dinner", s.tick)
	__month()
	assert_has(__party().member_ids(), EDGAR)
	s.characters["char_princess"].opinion = -100
	__month()
	assert_does_not_have(__party().member_ids(), "char_princess", "Nora is loyal enough")


func test_a_house_brings_its_men_once() -> void:
	FactionSystem.found(data, s, PARTY, "grumbling", 60, [CORINA])
	var kin := s.copy()
	FactionSystem.join(kin, PARTY, "char_adela_ashvale", 60, "with her cousin")
	var her := (FactionCourse.weight_of(data, kin, "char_adela_ashvale") + FactionCourse.weight_of(data, kin, CORINA) + FactionCourse.weight_of(data, kin, DUKE)
		+ FactionCourse.men_of(data, kin, "Ashvale")) * 60
	@warning_ignore("integer_division")
	assert_eq(FactionCourse.power_of(data, kin, PARTY), her * FactionCourse.cohesion_of(data, kin, kin.factions[PARTY]) / 1000)
	assert_eq(FactionCourse.men_of(data, s, "Valorin"), 0, "the crown's own men are the king's")


func test_rivals_hold_together_badly() -> void:
	FactionSystem.found(data, s, PARTY, "petition", 60, [CORINA, EDGAR])
	var feud := FactionCourse.cohesion_of(data, s, __party())
	RelationshipGraph.adjust(s, CORINA, EDGAR, 20.0 - Tie.feeling(s, CORINA, EDGAR), "a border settled", s.tick)
	__month()
	assert_gt(FactionCourse.cohesion_of(data, s, __party()), feud)


func test_the_keys_of_the_louthton_are_leverage() -> void:
	FactionSystem.found(data, s, PARTY, "grumbling", 60, [])
	var bare := FactionCourse.power_of(data, s, PARTY)
	s.factions.clear()
	EventState.edit_of(s).flags.append("c0_warden_tomas")
	FactionSystem.found(data, s, PARTY, "grumbling", 60, [])
	assert_eq(FactionCourse.power_of(data, s, PARTY), bare + 500)


func test_a_stage_is_stood_out_before_the_next() -> void:
	FactionSystem.found(data, s, PARTY, "grumbling", 90, [CORINA])
	__month()
	assert_eq(__party().stage, "grumbling", "month 14")
	__month()
	assert_eq(__party().stage, "petition", "month 15")
	for i in 12:
		__month()
	assert_eq(__party().stage, "obstruction", "its cap")


func test_a_faction_waits_until_the_king_has_heard_it() -> void:
	FactionSystem.found(data, s, PARTY, "petition", 90, [CORINA, EDGAR])
	s.tick = 30
	__party().heard.clear()
	FactionCourse.settle_month(data, s)
	assert_eq(__party().stage, "petition", "the demand is only now put to him")
	EventState.edit_of(s).scheduled.clear()   # and answered
	__month()
	assert_eq(__party().stage, "obstruction")
	assert_eq(__party().heard, {"petition": 30, "obstruction": 31} as Dictionary[String, int])


func test_a_faction_without_the_power_goes_back() -> void:
	FactionSystem.found(data, s, PARTY, "petition", 90, [CORINA])
	FactionSystem.commit(s, PARTY, FactionSystem.ALL, -80, Msg.make("faction.reason.cooled"))
	__month()
	assert_eq(__party().stage, "grumbling")


func test_a_faction_without_its_leader_is_over() -> void:
	FactionSystem.found(data, s, PARTY, "petition", 90, [CORINA])
	EventEffects.apply("leave_court:%s:gone" % DUKE, s, data)
	__month()
	assert_false(FactionSystem.stands(s, PARTY))
	assert_eq(FactionSystem.admin_capacity(data, s), 0.0)
	assert_eq(FactionSystem.commit(s, PARTY, FactionSystem.ALL, 5, "late"), {} as Dictionary[String, int])


func test_the_king_is_told_of_what_can_be_seen() -> void:
	s.council.erase("spymaster")
	FactionSystem.found(data, s, PARTY, "grumbling", 90, ["?" + QUEEN])
	__month()
	assert_eq(__letters().size(), 0, "nobody hears grumbling without a Spymaster")
	__month()
	assert_eq(__letters().size(), 1, "a petition is seen by everybody")
	var letter := Words.text(data, s, __letters()[0].facts[1].told())
	assert_string_contains(letter, "Tomas")
	assert_false(letter.contains("Victoria"), "the hidden member is not named")
	__month()
	assert_eq(__letters().size(), 1, "and told once")
	assert_eq(FactionSystem.admin_capacity(data, s), -0.5)


func test_the_demand_is_the_law_that_can_still_be_asked_for() -> void:
	for case: Array in [["5", "none", "c0_23"], ["3", "none", "c0_23c"], ["2", "endow", "c0_23p"]]:
		var one := s.copy()
		LawDecrees.impose(data, one, "tax_rate", case[0])
		LawDecrees.impose(data, one, "church_policy", case[1])
		FactionSystem.found(data, one, PARTY, "petition", 75, [CORINA, EDGAR])
		for tick in [14, 15]:
			one.tick = tick
			FactionCourse.settle_month(data, one)
			assert_eq(one.event_state.scheduled, [], "not before month 16")
		one.tick = 16
		FactionCourse.settle_month(data, one)
		assert_eq(StateRecord.save_list(one.event_state.scheduled), [{"event_id": case[2], "due_tick": 16}])
		EventState.edit_of(one).scheduled.clear()
		one.tick = 17
		FactionCourse.settle_month(data, one)
		assert_eq(one.event_state.scheduled, [], "once")


func test_the_demand_waits_behind_the_story() -> void:
	EventState.edit_of(s).scheduled = [EventState.Beat.new("c0_23", 13), EventState.Beat.new("c0_22", 13)]
	var events := EventSystem.new(data)
	assert_eq(events.roll(s).event_id, "c0_22")
	events.apply_choice("ranks" if __offers("ranks") else s.pending_event.choices[0].choice_id, s)
	assert_eq(PendingEvent.id_of(s.pending_event), "c0_23", "and opens in the same council")


func __offers(choice: String) -> bool:
	return s.pending_event.offers(choice)


func test_what_each_answer_to_the_petition_does() -> void:
	var power := {}
	for choice: String in ["grant", "meadow", "refuse"]:
		var one := s.copy()
		one.tick = 16
		FactionSystem.found(data, one, PARTY, "petition", 60, [])
		EventState.edit_of(one).scheduled = [EventState.Beat.new("c0_23", 16)]
		var events := EventSystem.new(data)
		events.roll(one)
		events.apply_choice(choice, one)
		assert_eq(one.factions[PARTY].member_ids(), [DUKE, CORINA, EDGAR] as Array[String], "they signed it")
		assert_eq(LawSystem.decreed(data, one, "tax_rate"), "3" if choice == "grant" else "5", choice)
		one.tick = 17
		FactionCourse.settle_month(data, one)
		power[choice] = FactionCourse.power_of(data, one, PARTY)
		if choice == "meadow":
			assert_does_not_have(one.factions[PARTY].member_ids(), EDGAR, "he has his meadow")
	assert_lt(int(power["grant"]), int(power["meadow"]))
	assert_lt(int(power["meadow"]), int(power["refuse"]))


func test_a_faction_is_saved_as_it_stands() -> void:
	FactionSystem.found(data, s, PARTY, "petition", 75, [CORINA, "?" + QUEEN])
	__month()
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	var kept := back.factions[PARTY]
	assert_eq(kept.to_dict(), __party().to_dict())
	assert_eq(kept.members[QUEEN].hidden, true)
	assert_eq(kept.history, __party().history)
	assert_eq(SaveLoad.state_hash(back), SaveLoad.state_hash(s))
	var old := s.to_dict()
	old.erase("factions")
	assert_eq(GameState.from_dict(old).factions.size(), 0, "a save from before factions has none")


## The faction at obstruction, with Corina in it openly and the Queen not.
func __obstruct() -> void:
	FactionSystem.found(data, s, PARTY, "obstruction", 75, [CORINA, "?" + QUEEN])


func test_the_houses_of_open_members_obstruct() -> void:
	FactionSystem.found(data, s, PARTY, "petition", 75, [CORINA])
	assert_true(FactionSystem.obstructing(data, s).is_empty(), "a petition keeps nothing back")
	s.factions.clear()
	__obstruct()
	assert_eq(FactionSystem.obstructing(data, s).keys(), ["Ashvale"] as Array[String], "neither the crown's own house nor a hidden member's")


func test_a_house_that_obstructs_holds_back_half_its_dues() -> void:
	s.characters[CORINA].opinion = 50
	var before := RealmEconomy.purses(data, s).houses
	assert_eq(before["Ashvale"].withheld, 0)
	__obstruct()
	var after := RealmEconomy.purses(data, s).houses
	@warning_ignore("integer_division")
	assert_eq(after["Ashvale"].withheld, before["Ashvale"].dues / 2)
	assert_true(after["Ashvale"].for_party)
	assert_eq([after["Harrow"].withheld, after["Harrow"].paid, after["Harrow"].change],
		[before["Harrow"].withheld, before["Harrow"].paid, before["Harrow"].change], "a house outside it pays as before")
	HouseContract.ensure(data, s)
	HouseContract.settle_month(data, s, after)
	assert_eq(s.houses["Ashvale"].log[-1].reason["key"], "house.reason.withheld_for_party")


func test_a_house_that_obstructs_answers_a_summons_worse() -> void:
	var before := HouseSummons.total_of(HouseSummons.score(data, s, "Ashvale"))
	__obstruct()
	assert_eq(HouseSummons.total_of(HouseSummons.score(data, s, "Ashvale")), before - 40)
	EventState.edit_of(s).flags.append("crown_officers")
	assert_eq(HouseSummons.total_of(HouseSummons.score(data, s, "Ashvale")), before - 40, "an officer raises no levy")


func test_a_house_that_obstructs_lays_a_decree_aside() -> void:
	__obstruct()
	s.metrics["treasury"] = 50000.0
	var hers: Array = HouseContract.provinces_of(data, s, "Ashvale")
	assert_gt(hers.size(), 0)
	LawDecrees.decree(data, s, "tax_rate", "3")
	var events := __ride_all()
	for province: String in hers:
		assert_eq(LawSystem.value(data, s, "tax_rate", province), "5", "the old tax stands in " + province)
	assert_eq(LawSystem.value(data, s, "tax_rate", MapManors.home_province(data, s)), "3")
	var aside := events.filter(func(e: Dictionary) -> bool: return e["type"] == "laid_aside")
	assert_eq(aside.size(), hers.size())
	assert_string_contains(Words.text(data, s, CourierNews.news(data, [aside[0]])[0]), "laid it aside")
	var untold := LawDecrees.untold(data, s, "tax_rate").filter(func(place: LawDecrees.Untold) -> bool: return place.laid_aside)
	assert_eq(untold.size(), hers.size())
	var told := LawDecrees.delivery(data, s, "tax_rate")
	assert_eq([told.laid_aside, told.lost], [hers.size(), 0], "counted as laid aside, not as lost")
	EventState.edit_of(s).flags.append("crown_officers")
	LawDecrees.decree(data, s, "tax_rate", "3")
	__ride_all()
	for province: String in hers:
		assert_eq(LawSystem.value(data, s, "tax_rate", province), "3", "read out by the crown's officers")


func __ride_all() -> Array:
	var events: Array = []
	for i in int(data.bal("courier_max_days")) + 2:
		if s.couriers.is_empty():
			break
		events.append_array(CourierArrivals.ride_day(data, s))
	return events


func test_obstruction_is_told_in_the_text_the_war_has_earned() -> void:
	EventEffects.apply("branch:c0_br_obstruction", s, data)
	assert_eq(s.event_state.scheduled.back().event_id, "c0_24")


func test_what_each_answer_to_the_obstruction_does() -> void:
	var power := {}
	for choice: String in ["honours", "officers", "name_it"]:
		var one := s.copy()
		one.tick = 20
		one.metrics["treasury"] = 5000.0
		FactionSystem.found(data, one, PARTY, "obstruction", 60, [CORINA, EDGAR])
		EventState.edit_of(one).scheduled = [EventState.Beat.new("c0_24", 20)]
		var events := EventSystem.new(data)
		events.roll(one)
		events.apply_choice(choice, one)
		assert_eq(FactionSystem.obstruction_of(data, one, "Ashvale").lays_decrees_aside, choice != "officers", choice)
		one.tick = 21
		FactionCourse.settle_month(data, one)
		power[choice] = FactionCourse.power_of(data, one, PARTY)
	assert_lt(int(power["honours"]), int(power["name_it"]))
	assert_lt(int(power["name_it"]), int(power["officers"]))


## C0-27W: the Queen leaves the faction, or stands with it openly.
func test_the_queen_chooses() -> void:
	for case: Array in [["husband", false], ["secret", false], ["house", true]]:
		var one := s.copy()
		one.tick = 20
		FactionSystem.found(data, one, PARTY, "petition", 75, [CORINA, EDGAR, "?" + QUEEN])
		EventState.edit_of(one).scheduled = [EventState.Beat.new("c0_27w", 20)]
		var events := EventSystem.new(data)
		events.roll(one)
		events.apply_choice(case[0], one)
		var members := one.factions[PARTY].members
		assert_eq(members.has(QUEEN), case[1], case[0])
		one.characters[QUEEN].opinion = -100
		one.characters[QUEEN].attributes.merge({"loyalty": 0, "ambition": 100}, true)
		one.tick = 21
		FactionCourse.settle_month(data, one)
		assert_eq(members.has(QUEEN), case[1], "and is not drawn in again: " + String(case[0]))
		if case[1]:
			assert_false(members[QUEEN].hidden, "the king knows")
	FactionSystem.found(data, s, PARTY, "petition", 75, [CORINA])
	assert_false(FactionSystem.leave(data, s, PARTY, DUKE, "x"), "the leader never leaves")
	assert_false(FactionSystem.leave(data, s, PARTY, QUEEN, "x"), "nor one who is no member")
	FactionSystem.join(s, PARTY, QUEEN, 40, "x")
	assert_true(FactionSystem.leave(data, s, PARTY, QUEEN, "x"))
	assert_eq(GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict()))).factions[PARTY].left, [QUEEN] as Array[String])
	EventEffects.apply("faction_join:%s:%s:40:asked back" % [PARTY, QUEEN], s, data)
	assert_true(__party().members.has(QUEEN))
	assert_eq(__party().left.size(), 0, "one asked back is off the list")


## What the king has learned of the Queen since the scene was scheduled decides how it opens:
## a variant where he has seen her in the faction, though she has cooled and left it since;
## once she has been bought away, only her family's offer to a crown that is short, or nothing,
## and the month is free for whatever else is due.
func test_the_queens_scene_knows_what_the_king_knows() -> void:
	var opens := func(one: GameState) -> String:
		one.tick = 20
		EventState.edit_of(one).scheduled = [EventState.Beat.new("c0_27w", 20)]
		return PendingEvent.id_of(EventSystem.new(data).roll(one))
	FactionSystem.found(data, s, PARTY, "petition", 75, [CORINA, EDGAR, "?" + QUEEN])
	assert_eq(opens.call(s.copy()), "c0_27w")
	var unseen := s.copy()
	unseen.factions[PARTY].members[QUEEN].commitment = 0
	unseen.characters[QUEEN].opinion = 100
	FactionCourse.settle_month(data, unseen)
	assert_false(unseen.factions[PARTY].members.has(QUEEN))
	assert_eq(opens.call(unseen), "c0_27w", "she left it, and he never knew that she had stood in it")
	FactionCourse.find_out(data, s, PARTY, QUEEN, "x")
	assert_eq(opens.call(s.copy()), "c0_27k")
	var cooled := s.copy()
	cooled.factions[PARTY].members[QUEEN].commitment = 0
	cooled.characters[QUEEN].opinion = 100
	FactionCourse.settle_month(data, cooled)
	assert_eq(opens.call(cooled), "c0_27k")
	FactionSystem.leave(data, s, PARTY, QUEEN, "bought")
	s.metrics["treasury"] = 3999.0
	assert_eq(opens.call(s.copy()), "c0_27")
	s.metrics["treasury"] = 4000.0
	s.tick = 20
	EventState.edit_of(s).scheduled = [EventState.Beat.new("c0_27w", 20), EventState.Beat.new("c0_30", 20)]
	assert_eq(EventSystem.new(data).roll(s).event_id, "c0_30")
	assert_eq(s.event_state.scheduled.size(), 0, "the settled matter does not wait for another month")


## Her answers do the same in the variant.
func test_the_queen_chooses_the_same_where_the_king_knew() -> void:
	for choice in data.event_choices_all().filter(func(c: EventChoice) -> bool: return c.event_id == "c0_27k"):
		var same := data.event_choices_all().filter(func(c: EventChoice) -> bool:
			return c.event_id == "c0_27w" and c.choice_id == choice.choice_id)
		assert_eq(same.size(), 1)
		assert_eq([choice.effects, choice.leaning], [same[0].effects, same[0].leaning], choice.choice_id)


## C0-27 opens two months after the second gap, by the money or the third rider.
func test_the_counting_house_opens_where_it_should() -> void:
	for case: Array in [[["coup_pending"], 9000.0, "c0_27w"], [[], 3999.0, "c0_27"], [[], 4000.0, ""]]:
		var one := s.copy()
		one.tick = 18
		EventState.edit_of(one).flags.append_array(case[0])
		one.metrics["treasury"] = case[1]
		EventEffects.apply("branch:c0_br_counting", one, data)
		var due := StateRecord.save_list(one.event_state.scheduled)
		assert_eq(due, [] if case[2] == "" else [{"event_id": case[2], "due_tick": 20}])


## The faction at conspiracy, in month 25, with both lords in it.
func __conspire() -> void:
	FactionSystem.found(data, s, PARTY, "conspiracy", 75, [CORINA, EDGAR])
	__party().heard.merge({"petition": 16, "obstruction": 18})
	s.tick = 24
	s.council["spymaster"] = "char_spymaster"
	EventState.edit_of(s).last_action_tick.erase("SPY_MISSION")


## C0-32: each finder has a text of his own, and nobody hears of it where nobody looks.
func test_a_conspiracy_is_heard_of_only_when_somebody_finds_it_out() -> void:
	__conspire()
	for case: Array in [[["war_chest_kept", "queen_secret"], true, -1, "c0_32c"], [["war_chest_kept"], false, -1, ""],
			[["queen_secret"], false, -1, "c0_32q"], [[], true, 20, "c0_32"], [[], true, 18, ""], [[], false, 24, ""]]:
		var one := s.copy()
		EventState.edit_of(one).flags.append_array(case[0])
		if not case[1]:
			one.council.erase("spymaster")
		if int(case[2]) >= 0:
			EventState.edit_of(one).last_action_tick["SPY_MISSION"] = case[2]
		one.tick = 25
		FactionCourse.settle_month(data, one)
		var due: Array = one.event_state.scheduled.map(func(e: EventState.Beat) -> String: return e.event_id)
		assert_eq(due, [] if case[3] == "" else [case[3]], str(case))
		assert_eq(one.factions[PARTY].heard.has("conspiracy"), case[3] != "", str(case))
		assert_ne(one.factions[PARTY].told, "conspiracy", "the scene comes before the letter")
		one.tick = 26
		FactionCourse.settle_month(data, one)
		assert_eq(one.factions[PARTY].told == "conspiracy", case[3] in ["c0_32", "c0_32c"], "a letter the month after, where a Spymaster writes it: " + str(case))


## Nobody looks in one month, and Quill's people do in a later one: it is asked again.
func test_a_secret_is_looked_for_every_month() -> void:
	__conspire()
	__month()
	assert_eq(s.event_state.scheduled, [])
	assert_eq(__letters().size(), 0, "the king is told of nothing")
	EventState.edit_of(s).last_action_tick["SPY_MISSION"] = s.tick
	__month()
	assert_eq(StateRecord.save_list(s.event_state.scheduled), [{"event_id": "c0_32", "due_tick": 26}])
	__month()
	assert_eq(s.event_state.scheduled.size(), 1, "and it comes once")


func test_what_each_answer_to_the_conspiracy_does() -> void:
	__conspire()
	for choice: String in ["arrest", "confront", "strike", "concede"]:
		var one := s.copy()
		one.metrics["treasury"] = 5000.0
		__answer(one, "c0_32", choice)
		var f := one.factions[PARTY]
		assert_eq(f.stands(), choice in ["confront", "strike"], choice)
		assert_eq(Character.LEFT_COURT in one.characters[DUKE].flags, choice == "arrest", choice)
		assert_eq((one.characters[DUKE] as Character).is_held(), choice == "arrest", choice)
		assert_eq("arc1_crushed" in one.event_state.flags, choice == "arrest", choice)
		if choice == "strike":
			assert_eq(f.member_ids(), [DUKE] as Array[String])
			assert_eq(f.left, [CORINA, EDGAR] as Array[String])
		one.tick += 1
		FactionCourse.settle_month(data, one)
		assert_eq(FactionSystem.admin_capacity(data, one) < 0.0, choice in ["confront", "strike"], "what is over costs nothing: " + choice)
		assert_eq(GameState.from_dict(JSON.parse_string(JSON.stringify(one.to_dict()))).factions[PARTY].over_tick, f.over_tick)


## The book in Quill's strongbox is dear to a king he does not like, and the knife is
## asked about where it was seen: one form of each answer is on offer.
func test_the_strongbox_and_the_knife_are_settled() -> void:
	__conspire()
	for case: Array in [[[], 0, "arrest", "confront"], [["c0_ledger_quill"], 20, "arrest_book", "confront"],
			[["c0_ledger_quill", "c0_attempt"], 19, "arrest_book_dear", "confront_knife"]]:
		var one := s.copy()
		one.metrics["treasury"] = 5000.0
		EventState.edit_of(one).flags.append_array(case[0])
		one.characters["char_spymaster"].opinion = case[1]
		var offered: Array = data.chapter_event_choices.filter(func(c: EventChoice) -> bool:
			return c.event_id == "c0_32" and (c.requires == "" or TriggerDsl.evaluate(c.requires, one, data))) \
			.map(func(c: EventChoice) -> String: return c.choice_id)
		assert_eq(offered, [case[2], case[3], "strike", "concede"], str(case))


## A duke taken in the night leads no regiment, and is given none.
func test_who_leaves_the_court_leaves_his_command() -> void:
	var code := ""
	for unit: String in s.military_rosters:
		if s.military_rosters[unit].commander_id == DUKE:
			code = unit
	if code == "":
		code = MilitaryCommanders.serving(s).values()[0]
		UnitRoster.edit_of(s, code).appoint(s.absolute_day(), DUKE, s.military_rosters[code].commander_cohort_id, "test")
	EventEffects.apply("leave_court:%s:taken" % DUKE, s, data)
	assert_eq(s.military_rosters[code].commander_id, "")
	assert_false(Msg.is_ok(MilitaryCommanders.candidate_error(data, s, DUKE)))


func __answer(one: GameState, event_id: String, choice: String) -> void:
	EventState.edit_of(one).scheduled = [EventState.Beat.new(event_id, one.tick)]
	var events := EventSystem.new(data)
	events.roll(one)
	events.apply_choice(choice, one)


func test_the_crown_never_has_less_than_no_capacity() -> void:
	__conspire()
	s.council.erase("chancellor")
	TickEngine.new(data).advance(s)
	assert_eq(__party().stage, "conspiracy")
	assert_eq(s.metrics["admin_capacity"], 0.0)


## Tomas's party after its petition and its obstruction, in the month before its story may end.
func __late(members: Array) -> void:
	FactionSystem.found(data, s, PARTY, "petition", 60, members)
	__party().heard.merge({"petition": 16, "obstruction": 18})
	EventState.edit_of(s).flags.append("petition_refused")
	s.characters[DUKE].opinion = -40
	s.tick = 26


func __due(one: GameState) -> Array:
	return one.event_state.scheduled.map(func(e: EventState.Beat) -> String: return e.event_id)


## The opinion the first rule of C0-36's branch asks of him.
func __line() -> int:
	return int((data.chapter_branches["c0_br_brothers"][0] as BranchRule).requires.get_slice(DUKE + ":", 1).get_slice("&", 0))


## C0-36: he comes to a king he thinks well of and who broke no promise to him, and
## speaks of the knife where it was seen and he has not answered for it.
func test_a_brother_who_was_kept_comes_with_a_candle() -> void:
	__late([CORINA, EDGAR])
	for case: Array in [[0, "", [], "c0_36"], [-1, "", [], ""], [0, "open", [], "c0_36"], [0, "broken", [], ""],
			[0, "kept", ["c0_attempt"], "c0_36k"], [0, "", ["c0_attempt", "knife_answered"], "c0_36"]]:
		var one := s.copy()
		one.characters[DUKE].opinion = __line() + int(case[0])
		if case[1] != "":
			one.promises.append(RoyalPromise.new(DUKE, "CHARACTER_REWARD", 20, 40))
			one.promises[-1].status = case[1]
		EventState.edit_of(one).flags.append_array(case[2])
		FactionCourse.settle_month(data, one)
		assert_eq(__due(one), [], "not before month 27: " + str(case))
		one.tick = 27
		FactionCourse.settle_month(data, one)
		assert_eq(__due(one), [] if case[3] == "" else [case[3]], str(case))


## C0-37: it comes once nobody stands with him, or his party has no weight left, in the
## text of how his friends went.
func test_a_duke_nobody_stands_with_asks_what_becomes_of_him() -> void:
	__late([])
	for case: Array in [[["petition_refused"], [], "c0_37"], [["petition_granted"], [], "c0_37"], [["petition_split"], [], "c0_37"],
			[["petition_refused", "struck_first"], [], "c0_37s"], [["petition_refused"], [CORINA, EDGAR], ""], [[], [], ""]]:
		var one := s.copy()
		EventState.edit_of(one).flags.assign(case[0])
		one.characters[CORINA].opinion = 60   # nobody is drawn in
		for who: String in case[1]:
			FactionSystem.join(one, PARTY, who, 60, "a friend still")
		one.tick = 27
		FactionCourse.settle_month(data, one)
		assert_eq(__due(one), [] if case[2] == "" else [case[2]], str(case))


## Whoever the king has put away, or who died, is in no scene of the party after it but to say that
## they are not there, in no choice it offers and in no reply.
func test_no_scene_of_his_party_speaks_of_somebody_who_is_gone() -> void:
	var called := {CORINA: "Corina", EDGAR: "Edgar"}
	for case: Array in [
			[[CORINA], "conspiracy", ["war_chest_kept"], "c0_32cg"], [[EDGAR], "conspiracy", ["war_chest_kept"], "c0_32c"],
			[[CORINA], "conspiracy", [], "c0_32g"], [[EDGAR], "conspiracy", [], "c0_32"], [[CORINA, EDGAR], "conspiracy", [], "c0_32g"],
			[[CORINA], "conspiracy", ["queen_secret"], "c0_32q"], [[EDGAR], "conspiracy", ["queen_secret"], "c0_32q"],
			[[CORINA, EDGAR], "conspiracy", ["queen_secret"], "c0_32q"],
			[[CORINA], "petition", ["petition_refused"], "c0_37g"], [[EDGAR], "petition", ["petition_granted"], "c0_37g"],
			[[CORINA, EDGAR], "petition", ["petition_split"], "c0_37g"],
			[[CORINA], "petition", ["petition_split", "struck_first"], "c0_37se"], [[EDGAR], "petition", ["petition_split", "struck_first"], "c0_37sc"],
			[[CORINA, EDGAR], "petition", ["petition_split", "struck_first"], "c0_37g"],
			[[CORINA], "petition", ["petition_split", "struck_first", "struck_harrow_only"], "c0_37se"],
			[[EDGAR], "petition", ["petition_split", "struck_first", "struck_ashvale_only"], "c0_37sc"],
			[[CORINA], "petition", ["petition_split", "struck_first", "struck_ashvale_only"], "c0_37g"],
			[[], "petition", ["petition_split", "struck_first", "struck_harrow_only"], "c0_37"],
			[[CORINA], "brothers", [], "c0_36"], [[EDGAR], "brothers", ["c0_attempt"], "c0_36k"], [[CORINA, EDGAR], "brothers", [], "c0_36"]]:
		var one := s.copy()
		one.tick = 27
		one.council["spymaster"] = "char_spymaster"
		EventState.edit_of(one).flags.assign(case[2])
		EventState.edit_of(one).last_action_tick["SPY_MISSION"] = 27
		FactionSystem.found(data, one, PARTY, "conspiracy" if case[1] == "conspiracy" else "petition", 75, [])
		one.factions[PARTY].heard.merge({"petition": 16, "obstruction": 18})
		one.characters[DUKE].opinion = 60 if case[1] == "brothers" else -40
		for who: String in case[0]:
			EventEffects.apply("leave_court:%s:gone" % who, one, data)
		var due := EventEffects.apply("branch:c0_br_%s" % {"conspiracy": "conspiracy", "petition": "alone", "brothers": "brothers"}[case[1]], one, data)
		assert_false(due.is_empty(), str(case))
		assert_eq(__due(one), [case[3]], str(case))
		var offered := data.chapter_event_choices.filter(func(c: EventChoice) -> bool:
			return c.event_id == case[3] and (c.requires == "" or TriggerDsl.evaluate(c.requires, one, data)))
		for who: String in case[0]:
			var scene := String(data.event_scenes_authored[case[3]]).replace("Lady Corina is not there", "")
			assert_false(scene.contains(called[who]), "%s: the scene" % [case])
			for choice: EventChoice in offered:
				assert_false(choice.effects.contains("faction_leave:%s:%s" % [PARTY, who]), "%s: %s" % [case, choice.choice_id])
				for line: TemplateLine in data.templates:
					if line.key == "event_%s_%s" % [case[3], choice.choice_id]:
						assert_false(line.text.contains(called[who]), "%s: the reply to %s" % [case, choice.choice_id])
		var ids := offered.map(func(c: EventChoice) -> String: return c.choice_id)
		if case[1] == "conspiracy":
			assert_eq(ids.filter(func(id: String) -> bool: return id.begins_with("strike")),
				{1: ["strike_harrow"] if CORINA in case[0] else ["strike_ashvale"], 2: []}[case[0].size()], str(case))
			assert_eq(ids.filter(func(id: String) -> bool: return id.begins_with("confront")).size(), 1, str(case))
		elif case[1] == "brothers":
			assert_eq(ids.filter(func(id: String) -> bool: return id.begins_with("council")).size(), 1, str(case))


## One house costs half of two, and its lord leaves the faction for good.
func test_one_house_is_taken_where_the_other_has_nobody() -> void:
	__conspire()
	EventEffects.apply("leave_court:%s:gone" % CORINA, s, data)
	FactionSystem.leave(data, s, PARTY, CORINA, "gone")
	s.metrics["treasury"] = 5000.0
	__answer(s, "c0_32g", "strike_harrow")
	assert_eq(s.metrics["treasury"], 4250.0)
	assert_eq(__party().member_ids(), [DUKE] as Array[String])
	assert_has(s.event_state.flags, "struck_first")
	assert_has(s.event_state.flags, "struck_harrow_only")


func test_a_party_that_was_bought_off_is_spent() -> void:
	__late([CORINA, EDGAR])
	assert_false(FactionSystem.spent(data, s, PARTY))
	EventState.edit_of(s).flags.append_array(["petition_granted", "obstruction_bought"])
	FactionSystem.commit(s, PARTY, FactionSystem.ALL, -30, "bought")
	__month()
	assert_eq(__party().stage, "grumbling")
	assert_gt(__party().members.size(), 1, "his friends are still in it, by name")
	assert_true(FactionSystem.spent(data, s, PARTY))
	assert_eq(__due(s), ["c0_37"])


## The last month in which it may come is the one before the chapter's stories end, so that
## the king's answer still counts. While it lies before the council nobody it speaks of can fall or be
## taken (StoryPeople).
func test_an_ending_comes_before_the_chapter_is_over() -> void:
	__late([])
	s.characters[CORINA].opinion = 60   # nobody is drawn in
	for month: int in [35, 36]:
		var one := s.copy()
		one.tick = month
		FactionCourse.settle_month(data, one)
		assert_eq(__due(one), ["c0_37"] if month == 35 else [], "month %d" % month)
		EventState.edit_of(one).flags.append("spears_turned")
		for lord: String in [CORINA, EDGAR]:
			assert_eq(StoryPeople.needed(data, one, lord), month == 35, "%s in month %d" % [lord, month])


## A faction that keeps a secret has no ending before it is found out, and brings nothing
## while the council has yet to answer what it brought before.
func test_an_ending_waits_for_a_secret_and_for_the_council() -> void:
	__conspire()
	s.characters[DUKE].opinion = 100
	s.tick = 27
	FactionCourse.settle_month(data, s)
	assert_eq(__due(s), [], "the king has not heard of the conspiracy")
	EventState.edit_of(s).last_action_tick["SPY_MISSION"] = 27
	__month()
	assert_eq(__due(s), ["c0_32"])
	__month()
	assert_eq(__due(s), ["c0_32"], "it still lies before the council")
	__answer(s, "c0_32", "confront")
	__month()
	assert_eq(__due(s), ["c0_36"])


func test_how_the_story_of_the_duke_ends() -> void:
	__late([CORINA])
	for case: Array in [["c0_36", "finish", "arc1_reconciled", false], ["c0_36", "council", "arc1_reconciled", false],
			["c0_36k", "finish", "arc1_reconciled", false], ["c0_36k", "council", "arc1_reconciled", false],
			["c0_36", "refuse", "", false], ["c0_36k", "refuse", "", false],
			["c0_37", "home", "arc1_marginalized", true], ["c0_37", "stay", "arc1_marginalized", false],
			["c0_37", "work", "arc1_marginalized", false], ["c0_37s", "home", "arc1_marginalized", true],
			["c0_37s", "stay", "arc1_marginalized", false], ["c0_37s", "work", "arc1_marginalized", false]]:
		var one := s.copy()
		one.tick = 27
		one.metrics["treasury"] = 5000.0
		__answer(one, case[0], case[1])
		var flags: Array = one.event_state.flags
		for outcome: String in ["arc1_reconciled", "arc1_marginalized", "arc1_crushed"]:
			assert_eq(outcome in flags, outcome == case[2], "%s: %s" % [case, outcome])
		assert_eq(one.factions[PARTY].stands(), case[2] == "", str(case))
		assert_eq("knife_answered" in flags, case[0] == "c0_36k", str(case))
		assert_eq(Character.LEFT_COURT in one.characters[DUKE].flags, case[3], str(case))


## Each answer closes the Duke's story as the scene told it, in the last month a beat may
## come too: the arcs are settled the month after (ChapterArcs), and the deadline of that
## month does not speak over the king. A brother sent away leaves the story open.
func test_the_story_ends_as_the_king_answered() -> void:
	__late([CORINA])
	for beat in data.faction_beats:
		if beat.to_tick == 0:
			continue
		for case: Array in [["c0_36", "finish", "reconciled"], ["c0_36k", "council", "reconciled"],
				["c0_36", "refuse", "unsettled"], ["c0_37", "home", "marginalized"],
				["c0_37s", "stay", "marginalized"], ["c0_37", "work", "marginalized"]]:
			var one := s.copy()
			one.tick = beat.to_tick
			one.metrics["treasury"] = 5000.0
			ChapterArcs.settle_month(data, one)
			assert_eq(ChapterArcs.outcome_of(one, PARTY), "", "open before the answer")
			__answer(one, case[0], case[1])
			one.tick += 1
			FactionCourse.settle_month(data, one)
			ChapterArcs.settle_month(data, one)
			assert_eq(ChapterArcs.outcome_of(one, PARTY), case[2], "%s after %s" % [case, beat["branch"]])


## A king who sends him back down the stairs has a brother who does not come again, and the
## save remembers it.
func test_a_brother_sent_away_does_not_come_again() -> void:
	__late([CORINA])
	s.characters[DUKE].opinion = 100
	__month()
	assert_eq(__due(s), ["c0_36"])
	__answer(s, "c0_36", "refuse")
	assert_eq(__party().members[DUKE].commitment, 73, "what he had left, and 15")
	s.characters[DUKE].opinion = 100
	s = GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	__month()
	assert_eq(__due(s), [])
