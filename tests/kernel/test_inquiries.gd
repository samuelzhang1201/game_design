extends GutTest
## The Spymaster set on one person (COUNCIL_SYSTEM.md, "The Spymaster's inquiry"): when the order
## is refused and what a refusal does not say, what the letter tells and how sure it is, and that
## a member the king did not see is seen from then on.

const SuiteData := preload("res://tests/suite_data.gd")

const QUILL := "char_spymaster"
const QUEEN := "char_queen"
const EDGAR := "char_lord_edgar"
const DUKE := "char_duke_tomas"
const PARTY := "half_brother"

var data: DataRepository
var s: GameState
var sys: ActionSystem


func before_all() -> void:
	data = SuiteData.repo()
	sys = ActionSystem.new(data)


## Month 17: the petition has been heard, and the Queen stands with the Duke unseen.
func before_each() -> void:
	s = SuiteData.campaign(data, 7)
	s.tick = 17
	s.metrics["treasury"] = 20000.0
	FactionSystem.found(data, s, PARTY, "petition", 45, [EDGAR, "?" + QUEEN])
	s.factions[PARTY].heard["petition"] = 16
	s.factions[PARTY].told = "petition"


func after_each() -> void:
	TranslationServer.set_locale("en")


func __ask(who: String) -> ActionRequest:
	return ActionRequest.make(Inquiries.ORDER, {}, who)


func __why(who: String) -> String:
	return Msg.key_of(sys.validate(__ask(who), s))


## The Spymaster at 60 of skill is sure whatever he rolls, and at -60 never.
func __quill(skill: int, loyalty := 50) -> void:
	s.characters[QUILL].skills["sk_intrigue"] = skill
	s.characters[QUILL].attributes["loyalty"] = loyalty


## The letter that answers an order to look into `who`, given today; null when none came.
func __letter_on(who: String) -> Missive:
	sys.execute(__ask(who), s)
	return __letter_due()


func __letter_due() -> Missive:
	var before := s.next_missive_id
	s.day = 1
	s.tick += 1   # longer than an inquiry takes
	Inquiries.step_day(data, s)
	var mine := s.missives.filter(func(m: Missive) -> bool: return m.id > before and m.kind == MissiveLog.INQUIRY)
	return mine[0] if not mine.is_empty() else null


func __says(letter: Missive) -> Array:
	return letter.facts.map(func(f: Missive.Fact) -> String: return Msg.key_of(f.told()))


func __text(letter: Missive) -> String:
	return "\n".join(PackedStringArray(letter.facts.map(func(f: Missive.Fact) -> String: return Words.text(data, s, f.told()))))


func test_it_needs_a_spymaster_and_takes_one_person_at_a_time() -> void:
	assert_eq(__why(QUEEN), "")
	assert_eq(__why("you"), "order.refused.inquiry_king")
	assert_eq(__why(QUILL), "order.refused.inquiry_himself")
	assert_eq(__why("char_king_osric"), "order.refused.inquiry_out_of_reach")
	assert_eq(__why("nobody"), "order.refused.no_target_character")
	EventEffects.apply("leave_court:char_chancellor:gone", s, data)
	assert_eq(__why("char_chancellor"), "order.refused.inquiry_out_of_reach")
	sys.execute(__ask(QUEEN), s)
	s.cooldowns.clear()
	assert_eq(__why(EDGAR), "order.refused.inquiry_under_way")
	s.inquiry = null
	s.council.erase("spymaster")
	assert_eq(__why(QUEEN), "order.refused.inquiry_no_spymaster")


## Whatever the state, the answer for one who hides in a faction is the answer for one who is in none.
func test_a_refusal_does_not_give_a_hidden_member_away() -> void:
	var other := "char_princess"
	for change: Callable in [func() -> void: pass, func() -> void: s.metrics["treasury"] = 0.0,
			func() -> void: s.metrics["treasury"] = 20000.0; s.council.erase("spymaster")]:
		change.call()
		assert_eq(sys.validate(__ask(QUEEN), s), sys.validate(__ask(other), s))
	assert_eq(__why(QUEEN), "order.refused.inquiry_no_spymaster")


func test_the_order_is_paid_and_saves_who_and_when_and_no_more() -> void:
	var gold := float(s.metrics["treasury"])
	var out := sys.execute(__ask(QUEEN), s)
	assert_true(out.ok)
	assert_eq(gold - float(s.metrics["treasury"]), 15.0)
	assert_eq(s.to_dict()["inquiry"], GameState.encode_values({"who": QUEEN,
		"due_day": s.absolute_day() + int(data.bal("inquiry_days"))}))
	assert_true(s.factions[PARTY].members[QUEEN].hidden, "nothing is known before the letter")


func test_the_letter_comes_on_its_day() -> void:
	sys.execute(__ask(QUEEN), s)
	var rolled := s.rng.to_dict()
	s.day += int(data.bal("inquiry_days")) - 1
	Inquiries.step_day(data, s)
	assert_not_null(s.inquiry)
	assert_eq(s.rng.to_dict(), rolled, "no die is thrown before it")
	s.day += 1
	Inquiries.step_day(data, s)
	assert_null(s.inquiry)
	assert_eq(s.missives[-1].kind, MissiveLog.INQUIRY)


func test_a_hidden_member_is_found_and_seen_from_then_on() -> void:
	__quill(60)
	assert_eq(__split_why(QUEEN), "order.refused.faction_not_member")
	var letter := __letter_on(QUEEN)
	assert_eq(letter.column, "credible")
	assert_has(__says(letter), "letter.inquiry.stands")
	assert_has(__says(letter), "letter.inquiry.for_sale")
	assert_false(s.factions[PARTY].members[QUEEN].hidden)
	assert_eq(__split_why(QUEEN), "")
	var line: Dictionary = FactionSystem.known_log(data, s, PARTY).back()
	assert_eq([line["kind"], line["who"], line["reason"]["params"]["character"]], ["found", QUEEN, QUILL], "the log says who found her")
	var offers := MissiveBoard.orders_of(data, s, letter)
	assert_eq(offers.map(func(o: OrderOffer) -> String: return o.request.action_code), ["FACTION_SPLIT"])
	assert_true(offers[0].allowed())
	assert_true(sys.execute(offers[0].request, s).ok)
	assert_eq(MissiveBoard.orders_of(data, s, letter), [], "she stands in it no longer")


func __split_why(who: String) -> String:
	return Msg.key_of(sys.validate(ActionRequest.make("FACTION_SPLIT", {"faction": PARTY, "character": who}), s))


func test_one_the_king_knew_of_is_told_as_known() -> void:
	__quill(60)
	assert_has(__says(__letter_on(EDGAR)), "letter.inquiry.stands_known")
	assert_eq(s.factions[PARTY].history.filter(func(line: Dictionary) -> bool: return line["kind"] == "found"), [])


## A loyal member is no contradiction: the letter tells the faction first, then says "even so".
func test_a_loyal_member_reads_as_a_surprise() -> void:
	__quill(60)
	s.characters[QUEEN].attributes["loyalty"] = 90
	var said := __says(__letter_on(QUEEN))
	assert_does_not_have(said, "letter.inquiry.loyal")
	assert_eq(said.find("letter.inquiry.loyal_even_so"), said.find("letter.inquiry.stands") + 1)
	s.cooldowns.clear()
	s.characters["char_princess"].attributes["loyalty"] = 90
	assert_has(__says(__letter_on("char_princess")), "letter.inquiry.loyal")


func test_the_leader_is_told_of_and_not_for_sale() -> void:
	__quill(60)
	var letter := __letter_on(DUKE)
	assert_has(__says(letter), "letter.inquiry.stands_known")
	assert_eq(letter.orders, [] as Array[OrderOffer])


## A faction the king was never told of is told of with its member.
func test_a_member_of_an_unknown_faction_brings_word_of_it() -> void:
	__quill(60)
	s.factions[PARTY].told = ""
	s.factions[PARTY].heard.clear()
	assert_has(__says(__letter_on(EDGAR)), "letter.inquiry.stands")
	assert_eq(s.factions[PARTY].told, "petition")
	assert_eq(FactionSystem.known_of(data, s, EDGAR), [PARTY])


## What he cannot find out reads the same whether or not there was something to find.
func test_a_poor_spymaster_cannot_say() -> void:
	__quill(-60)
	var told := []
	for who: String in [QUEEN, "char_princess"]:
		s.cooldowns.clear()
		var letter := __letter_on(who)
		assert_eq(letter.column, "rumour")
		told.append(__says(letter).filter(func(key: String) -> bool: return key != "letter.inquiry.heard"))
	assert_eq(told[0], ["letter.inquiry.unclear"])
	assert_eq(told[0], told[1])
	assert_true(s.factions[PARTY].members[QUEEN].hidden)


## One who stands in the faction himself writes what an honest man writes of one who is in none.
func test_a_spymaster_of_the_same_faction_finds_nothing() -> void:
	__quill(60)
	FactionSystem.join(s, PARTY, QUILL, 45, "x")
	s.factions[PARTY].members[QUILL].hidden = true
	var letter := __letter_on(QUEEN)
	assert_has(__says(letter), "letter.inquiry.nothing")
	assert_eq(letter.column, "credible")
	assert_eq(letter.orders, [] as Array[OrderOffer])
	assert_true(s.factions[PARTY].members[QUEEN].hidden)


## Skill and loyalty both make him surer: over the same rolls, more of the letters are.
func test_skill_and_loyalty_make_him_surer() -> void:
	var sure := func(skill: int, loyalty: int) -> int:
		var n := 0
		var kept := s
		for i in 60:
			s = kept.copy()
			s.rng = Rng.new(1000 + i)
			__quill(skill, loyalty)
			if __letter_on("char_princess").column == "credible":
				n += 1
		s = kept
		return n
	var middling: int = sure.call(10, 50)
	assert_gt(int(sure.call(16, 50)), middling)
	assert_gt(int(sure.call(10, 90)), middling)
	assert_lt(int(sure.call(4, 20)), middling)


## One who hears of it takes it ill, and the letter owns up to it.
func test_the_person_may_hear_of_it() -> void:
	var opinion := int(s.characters[QUEEN].opinion)
	__quill(-60)   # as sure to be caught as he is to learn nothing
	var letter := __letter_on(QUEEN)
	assert_eq(int(s.characters[QUEEN].opinion), opinion + int(data.bal("inquiry_heard_opinion")))
	assert_eq(Msg.key_of(s.characters[QUEEN].opinion_log[-1].reason), "opinion.reason.inquired")
	assert_has(__says(letter), "letter.inquiry.heard")


func test_an_inquiry_that_cannot_be_finished_says_so() -> void:
	for case: Array in [["letter.inquiry.no_spymaster", func(one: GameState) -> void: one.council.erase("spymaster")],
			["letter.inquiry.himself", func(one: GameState) -> void: one.council["spymaster"] = QUEEN],
			["letter.inquiry.gone", func(one: GameState) -> void: one.characters[QUEEN].flags.append(Character.LEFT_COURT)]]:
		var kept := s
		s = s.copy()
		sys.execute(__ask(QUEEN), s)
		(case[1] as Callable).call(s)
		assert_eq(__says(__letter_due()), [case[0]])
		assert_null(s.inquiry)
		s = kept


func test_the_letter_reads_in_both_languages() -> void:
	__quill(60)
	var letter := __letter_on(QUEEN)
	assert_string_contains(__text(letter), "Queen Victoria stands with the Duke's party, and has kept it from you.")
	TranslationServer.set_locale("zh")
	var chinese := __text(letter)
	assert_string_contains(chinese, "这件事一直瞒着您")
	assert_false(chinese.contains("{"), chinese)
	assert_false(chinese.contains("stands with"), chinese)


## Days run from a save made in the middle of an inquiry end as the days run without it.
func test_a_save_in_the_middle_changes_nothing() -> void:
	__quill(60)
	sys.execute(__ask(QUEEN), s)
	var engine := TickEngine.new(data)
	for i in 3:
		engine.resolve_day(s)
	var loaded := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq([loaded.inquiry.who, loaded.inquiry.due_day], [s.inquiry.who, s.inquiry.due_day])
	assert_eq(SaveLoad.state_hash(loaded), SaveLoad.state_hash(s))
	var again := TickEngine.new(data)
	for i in int(data.bal("inquiry_days")):
		engine.resolve_day(s)
		again.resolve_day(loaded)
	assert_null(s.inquiry)
	assert_false(s.factions[PARTY].members[QUEEN].hidden, "found as the days ran")
	assert_eq(SaveLoad.state_hash(loaded), SaveLoad.state_hash(s))
	var older := s.to_dict()
	older.erase("inquiry")
	assert_null(GameState.from_dict(older).inquiry, "a save from before it")
