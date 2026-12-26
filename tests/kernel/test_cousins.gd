extends GutTest
## C0-33: Aymer brings the princess his father's offer; whom it finds, what the king's answer
## does, and what it is to go over to a faction (COUNCIL_SYSTEM.md, "Factions").

const SuiteData := preload("res://tests/suite_data.gd")

const DUKE := "char_duke_tomas"
const NORA := "char_princess"
const AYMER := "char_aymer"
const CORINA := "char_lady_corina"
const EDGAR := "char_lord_edgar"
const PARTY := "half_brother"

var data: DataRepository
var s: GameState


func before_all() -> void:
	data = SuiteData.repo()


## Tomas's faction in the month before the offer may come, its petition and obstruction behind it.
func before_each() -> void:
	s = SuiteData.campaign(data, 7)
	EventState.edit_of(s).scheduled.clear()
	FactionSystem.found(data, s, PARTY, "petition", 60, [CORINA])
	s.factions[PARTY].heard.merge({"petition": 16, "obstruction": 18})
	s.characters[DUKE].opinion = -40
	s.tick = 26


func __settled(flags: Array, month := 27, from: GameState = s) -> Array:
	var one := from.copy()
	EventState.edit_of(one).flags.append_array(flags)
	one.tick = month
	FactionCourse.settle_month(data, one)
	return one.event_state.scheduled.map(func(beat: EventState.Beat) -> String: return beat.event_id)


func __answer(one: GameState, event_id: String, choice: String) -> void:
	one.metrics["treasury"] = 5000.0
	EventState.edit_of(one).scheduled = [EventState.Beat.new(event_id, one.tick)]
	var events := EventSystem.new(data)
	events.roll(one)
	events.apply_choice(choice, one)


## The princess's opinion at which she brings the offer to her father.
func __line() -> int:
	for rule: BranchRule in data.chapter_branches["c0_br_cousins"]:
		if rule.event_id == "c0_33d":
			return int(rule.requires.get_slice(NORA + ":", 1).get_slice("&", 0))
	return 0


func test_the_text_is_the_one_of_how_she_learned_it() -> void:
	for case: Array in [["nora_told", 0, "c0_33"], ["malvern_shamed", 0, "c0_33s"],
			["malvern_secret_buried", 0, "c0_33d"], ["malvern_secret_buried", -1, "c0_33n"]]:
		s.characters[NORA].opinion = __line() + int(case[1])
		assert_eq(__settled([case[0], "aymer_resentful"]), [case[2]], str(case))
		assert_eq(__settled([case[0], "aymer_resentful"], 26), [], "not before month 27")
		assert_eq(__settled([case[0], "aymer_resentful"], 36), [], "nor after month 35")
		assert_eq(__settled([case[0]]), [], "his son has nothing against the king and nobody conspires")


## The duke sends his son out of a conspiracy the king has not found, for no ending is meant.
func test_it_comes_out_of_a_secret_conspiracy_too() -> void:
	s.factions.clear()
	FactionSystem.found(data, s, PARTY, "conspiracy", 75, [CORINA, EDGAR])
	s.factions[PARTY].heard.merge({"petition": 16, "obstruction": 18})
	EventState.edit_of(s).last_action_tick.erase("SPY_MISSION")
	assert_eq(__settled(["nora_told"]), ["c0_33"])


func test_every_answer_leaves_aymer_somewhere_and_the_offer_known() -> void:
	for event_id: String in ["c0_33", "c0_33s", "c0_33d", "c0_33n"]:
		for case: Array in [["home", "aymer_home", []], ["hold", "held", []], ["ask", "aymer_kings", []],
				["ask_chair", "aymer_kings", ["aymer_resentful"]]]:
			var one := s.copy()
			one.tick = 27
			EventState.edit_of(one).flags.append_array(case[2])
			__answer(one, event_id, case[0])
			var flags := one.event_state.flags
			var held := (one.characters["char_aymer"] as Character).is_held()
			assert_eq([held, FactionSystem.at_court(one, "char_aymer")], [case[1] == "held", true], "%s %s" % [event_id, case[0]])
			for fate: String in ["aymer_home", "aymer_kings"]:
				assert_eq(fate in flags, fate == case[1], "%s %s: %s" % [event_id, case[0], fate])
			assert_eq("offer_exposed" in flags, event_id != "c0_33n", event_id)
			assert_eq("nora_defected" in flags, event_id == "c0_33n", event_id)


func test_the_offer_once_known_costs_the_faction() -> void:
	var before := FactionCourse.power_of(data, s, PARTY)
	EventState.edit_of(s).flags.append("offer_exposed")
	assert_lt(FactionCourse.power_of(data, s, PARTY), before)


## She is gone from the court and its seats, and the faction counts her still, month after month
## and through a save; the endings that need a lonely or a quiet duke do not come.
func test_the_princess_who_goes_over_stands_in_the_faction() -> void:
	s.tick = 27
	__answer(s, "c0_33n", "home")
	assert_has(s.characters[NORA].flags, Character.LEFT_COURT)
	assert_eq(s.characters[NORA].seat, "")
	assert_false(NORA in s.council.values())
	assert_eq(s.factions[PARTY].members[NORA].commitment, 70)
	s = GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	EventState.edit_of(s).scheduled.clear()
	s.tick = 28
	FactionCourse.settle_month(data, s)
	assert_true(s.factions[PARTY].members.has(NORA), "a month does not take her from it")
	s.characters[DUKE].opinion = 100
	assert_eq(__settled(["petition_refused"], 29), [], "no candle, and no empty table")


## One who has merely left the court stands with nobody, and one who went over comes back whole.
func test_leaving_and_going_over_are_two_things() -> void:
	EventEffects.apply("leave_court:char_princess:sent away", s, data)
	EventEffects.apply("go_over:char_princess:half_brother:70:too late", s, data)
	assert_false(s.factions[PARTY].members.has(NORA))
	EventEffects.apply("return_court:char_princess:called back", s, data)
	assert_eq(EventEffects.apply("go_over:char_princess:half_brother:70:she rode to him", s, data).size(), 1)
	assert_true(s.factions[PARTY].members.has(NORA))
	EventEffects.apply("return_court:char_princess:called back", s, data)
	assert_does_not_have(s.characters[NORA].flags, Character.LEFT_COURT)
	assert_does_not_have(s.characters[NORA].flags, Character.WENT_OVER)


func test_nobody_goes_over_to_a_faction_that_does_not_stand() -> void:
	FactionSystem.end(data, s, PARTY, "it is over")
	assert_eq(EventEffects.apply("go_over:char_princess:half_brother:70:nowhere to go", s, data).size(), 0)
	assert_does_not_have(s.characters[NORA].flags, Character.LEFT_COURT)
