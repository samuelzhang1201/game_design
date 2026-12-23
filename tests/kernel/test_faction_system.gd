extends GutTest
## FactionSystem: a faction founded, moved, drawn to and told of, and the demand it
## brings before the council (COUNCIL_SYSTEM.md, "Factions"; C0-20, C0-23).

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
	s.event_state["scheduled"] = []


func __party() -> Dictionary:
	return s.factions[PARTY]


## The next month, its settlement alone.
func __month() -> void:
	s.tick += 1
	FactionSystem.settle_month(data, s)


func __letters() -> Array:
	return s.missives.filter(func(m: Dictionary) -> bool: return m["kind"] == "faction")


func test_each_ending_founds_the_faction_it_earned() -> void:
	for ending: Array in [["c0_20j", "grumbling", 1], ["c0_20cn", "grumbling", 1], ["c0_20i", "grumbling", 1], ["c0_20w", "petition", 4]]:
		for c: Dictionary in data.chapter_event_choices.filter(func(r: Dictionary) -> bool: return r["event_id"] == ending[0]):
			var one := s.copy()
			EventEffects.apply(String(c["effects"]), one, data)
			var f: Dictionary = one.factions[PARTY]
			assert_eq(f["stage"], ending[1], ending[0])
			assert_eq((f["members"] as Dictionary).size(), ending[2], ending[0])
			assert_true((f["members"] as Dictionary).has(DUKE))
			if ending[0] == "c0_20w":
				assert_true(f["members"][QUEEN]["hidden"], "the king does not see the Queen in it")


func test_a_faction_is_founded_once() -> void:
	assert_true(FactionSystem.found(data, s, PARTY, "grumbling", 60, []))
	assert_false(FactionSystem.found(data, s, PARTY, "petition", 90, [CORINA]))
	assert_eq(__party()["stage"], "grumbling")


func test_commitment_follows_what_a_member_thinks_of_the_king() -> void:
	FactionSystem.found(data, s, PARTY, "petition", 50, [CORINA])
	s.characters[CORINA].opinion = -60
	__month()
	assert_eq(__party()["members"][CORINA]["commitment"], 52)
	s.characters[CORINA].opinion = 100
	__month()
	assert_eq(__party()["members"][CORINA]["commitment"], 50)
	for i in 20:
		__month()
	assert_false((__party()["members"] as Dictionary).has(CORINA), "a friend of the king's leaves in the end")
	assert_true((__party()["members"] as Dictionary).has(DUKE), "the leader stays")


func test_it_draws_in_who_has_a_grievance_and_no_loyalty() -> void:
	FactionSystem.found(data, s, PARTY, "grumbling", 60, [])
	__month()
	assert_eq(FactionSystem.members_of(__party()), [DUKE, CORINA])
	s.characters[EDGAR].opinion = -60
	s.characters[EDGAR].attributes.merge({"loyalty": 45, "ambition": 45}, true)
	__month()
	assert_does_not_have(FactionSystem.members_of(__party()), EDGAR, "nobody has spoken to him")
	RelationshipGraph.adjust(s, EDGAR, DUKE, 5.0, "a dinner", s.tick)
	__month()
	assert_has(FactionSystem.members_of(__party()), EDGAR)
	s.characters["char_princess"].opinion = -100
	__month()
	assert_does_not_have(FactionSystem.members_of(__party()), "char_princess", "Nora is loyal enough")


func test_a_house_brings_its_men_once() -> void:
	FactionSystem.found(data, s, PARTY, "grumbling", 60, [CORINA])
	var kin := s.copy()
	FactionSystem.join(data, kin, PARTY, "char_adela_ashvale", 60, "with her cousin")
	var her := (FactionSystem.weight_of(data, kin, "char_adela_ashvale") + FactionSystem.weight_of(data, kin, CORINA) + FactionSystem.weight_of(data, kin, DUKE)
		+ FactionSystem.men_of(data, kin, "Ashvale")) * 60
	@warning_ignore("integer_division")
	assert_eq(int(kin.factions[PARTY]["power"]), her * int(kin.factions[PARTY]["cohesion"]) / 1000)
	assert_eq(FactionSystem.men_of(data, s, "Valorin"), 0, "the crown's own men are the king's")


func test_rivals_hold_together_badly() -> void:
	FactionSystem.found(data, s, PARTY, "petition", 60, [CORINA, EDGAR])
	var feud := int(__party()["cohesion"])
	RelationshipGraph.edge(s, CORINA, EDGAR)["sentiment"] = 20.0
	__month()
	assert_gt(int(__party()["cohesion"]), feud)


func test_the_keys_of_the_louthton_are_leverage() -> void:
	FactionSystem.found(data, s, PARTY, "grumbling", 60, [])
	var bare := int(__party()["power"])
	s.factions.clear()
	s.event_state["flags"].append("c0_warden_tomas")
	FactionSystem.found(data, s, PARTY, "grumbling", 60, [])
	assert_eq(int(__party()["power"]), bare + 500)


func test_a_stage_is_stood_out_before_the_next() -> void:
	FactionSystem.found(data, s, PARTY, "grumbling", 90, [CORINA])
	__month()
	assert_eq(__party()["stage"], "grumbling", "month 14")
	__month()
	assert_eq(__party()["stage"], "petition", "month 15")
	for i in 12:
		__month()
	assert_eq(__party()["stage"], "petition", "its cap")


func test_a_faction_without_the_power_goes_back() -> void:
	FactionSystem.found(data, s, PARTY, "petition", 90, [CORINA])
	FactionSystem.commit(s, PARTY, FactionSystem.ALL, -80, Msg.make("faction.reason.cooled"))
	__month()
	assert_eq(__party()["stage"], "grumbling")


func test_a_faction_without_its_leader_is_over() -> void:
	FactionSystem.found(data, s, PARTY, "petition", 90, [CORINA])
	EventEffects.apply("leave_court:%s:gone" % DUKE, s, data)
	__month()
	assert_false(FactionSystem.stands(s, PARTY))
	assert_eq(FactionSystem.admin_capacity(data, s), 0.0)
	assert_eq(FactionSystem.commit(s, PARTY, FactionSystem.ALL, 5, "late"), [] as Array[String])


func test_the_king_is_told_of_what_can_be_seen() -> void:
	s.council.erase("spymaster")
	FactionSystem.found(data, s, PARTY, "grumbling", 90, ["?" + QUEEN])
	__month()
	assert_eq(__letters().size(), 0, "nobody hears grumbling without a Spymaster")
	__month()
	assert_eq(__letters().size(), 1, "a petition is seen by everybody")
	var letter := Words.text(data, s, (__letters()[0]["facts"] as Array)[1]["text"])
	assert_string_contains(letter, "Tomas")
	assert_false(letter.contains("Victoria"), "the hidden member is not named")
	__month()
	assert_eq(__letters().size(), 1, "and told once")
	assert_eq(FactionSystem.admin_capacity(data, s), -0.5)


func test_the_demand_is_the_law_that_can_still_be_asked_for() -> void:
	for case: Array in [["5", "none", "c0_23"], ["3", "none", "c0_23c"], ["2", "endow", "c0_23p"]]:
		var one := s.copy()
		LawSystem.impose(data, one, "tax_rate", case[0])
		LawSystem.impose(data, one, "church_policy", case[1])
		FactionSystem.found(data, one, PARTY, "petition", 75, [CORINA, EDGAR])
		for tick in [14, 15]:
			one.tick = tick
			FactionSystem.settle_month(data, one)
			assert_eq(one.event_state["scheduled"], [], "not before month 16")
		one.tick = 16
		FactionSystem.settle_month(data, one)
		assert_eq(one.event_state["scheduled"], [{"event_id": case[2], "due_tick": 16}])
		one.event_state["scheduled"] = []
		one.tick = 17
		FactionSystem.settle_month(data, one)
		assert_eq(one.event_state["scheduled"], [], "once")


func test_the_demand_waits_behind_the_story() -> void:
	s.event_state["scheduled"] = [{"event_id": "c0_23", "due_tick": 13}, {"event_id": "c0_22", "due_tick": 13}]
	var events := EventSystem.new(data)
	assert_eq(events.roll(s)["event_id"], "c0_22")
	events.apply_choice("ranks" if __offers("ranks") else String(s.pending_event["choices"][0]["choice_id"]), s)
	assert_eq(s.pending_event.get("event_id", ""), "c0_23", "and opens in the same council")


func __offers(choice: String) -> bool:
	return s.pending_event["choices"].any(func(c: Dictionary) -> bool: return c["choice_id"] == choice)


func test_what_each_answer_to_the_petition_does() -> void:
	var power := {}
	for choice: String in ["grant", "meadow", "refuse"]:
		var one := s.copy()
		one.tick = 16
		FactionSystem.found(data, one, PARTY, "petition", 60, [])
		one.event_state["scheduled"] = [{"event_id": "c0_23", "due_tick": 16}]
		var events := EventSystem.new(data)
		events.roll(one)
		events.apply_choice(choice, one)
		assert_eq(FactionSystem.members_of(one.factions[PARTY]), [DUKE, CORINA, EDGAR], "they signed it")
		assert_eq(LawSystem.decreed(data, one, "tax_rate"), "3" if choice == "grant" else "5", choice)
		one.tick = 17
		FactionSystem.settle_month(data, one)
		power[choice] = int(one.factions[PARTY]["power"])
		if choice == "meadow":
			assert_does_not_have(FactionSystem.members_of(one.factions[PARTY]), EDGAR, "he has his meadow")
	assert_lt(int(power["grant"]), int(power["meadow"]))
	assert_lt(int(power["meadow"]), int(power["refuse"]))


func test_a_faction_is_saved_as_it_stands() -> void:
	FactionSystem.found(data, s, PARTY, "petition", 75, [CORINA, "?" + QUEEN])
	__month()
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq(back.factions, s.factions)
	assert_eq(SaveLoad.state_hash(back), SaveLoad.state_hash(s))
	var old := s.to_dict()
	old.erase("factions")
	assert_eq(GameState.from_dict(old).factions, {}, "a save from before factions has none")
