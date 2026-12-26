extends GutTest
## A faction's page (COUNCIL_SYSTEM.md, "Factions"): what the king knows of it, why it grew and
## what he can do, and nothing he does not know.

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
	s.tick = 17
	s.council_phase_kept = CouncilPhase.GUIDED   # the council proposes orders for ever
	s.metrics["treasury"] = 20000.0
	LawDecrees.impose(data, s, "tax_rate", "5")
	FactionSystem.found(data, s, PARTY, "petition", 75, [CORINA, EDGAR, "?" + QUEEN])
	__party().told = "petition"
	__party().heard["petition"] = 16
	__party().members[EDGAR].commitment = 45


func __party() -> Faction:
	return s.factions[PARTY]


## The page's rows of one code, in words.
func __rows(code: String) -> Array:
	var out: Array = []
	for f in FactionCards.card(data, s, PARTY).facts:
		if f.code == code:
			out.append(Words.text(data, s, f.text))
	return out


## Its log, newest first, in words.
func __log() -> Array:
	return FactionCards.card(data, s, PARTY).facts.filter(func(f: FactCard.Fact) -> bool: return f.code == "").map(
		func(f: FactCard.Fact) -> String: return Words.text(data, s, f.label))


func __all_words() -> String:
	var card := FactionCards.card(data, s, PARTY)
	var said: Array = __log()
	for f in card.facts:
		said.append(Words.text(data, s, f.text))
	for offer in card.actions:
		said.append(Words.text(data, s, offer.label))
	return "\n".join(said)


func test_a_faction_the_king_was_not_told_of_has_no_page() -> void:
	__party().told = ""
	assert_null(FactionCards.card(data, s, PARTY))
	assert_null(FactionCards.card(data, s, "nobody"))


func test_it_says_where_it_stands_and_what_it_asks() -> void:
	assert_eq(__rows("faction_stage"), ["Formal Petition"])
	assert_string_contains(__rows("faction_next")[0], "Open Obstruction")
	assert_string_contains(__rows("faction_asks")[0], "3")
	LawDecrees.impose(data, s, "tax_rate", "3")
	LawDecrees.impose(data, s, "church_policy", "endow")
	assert_eq(__rows("faction_asks"), ["Nothing you have not given"])


func test_what_it_asks_is_not_said_before_it_is_heard() -> void:
	__party().heard.clear()
	assert_eq(__rows("faction_asks"), ["You have yet to hear it"])
	assert_eq(FactionCards.card(data, s, PARTY).actions.size(), 0)


## The leader first, then who brings most; how far each goes, where he is heading and why.
func test_each_member_the_king_sees_with_what_moves_him() -> void:
	var rows := __rows("faction_member")
	assert_eq(rows.size(), 3)
	assert_string_contains(rows[0], "Duke Tomas")
	assert_string_contains(rows[1], "Lady Corina")
	assert_string_contains(rows[2], "Lord Edgar")
	assert_string_contains(rows[1], "determined")
	assert_string_contains(rows[2], "could be won back")
	assert_string_contains(rows[2], Words.say(data, s, "card.signed", {"figure_signed": int(s.characters[EDGAR].opinion)}))
	s.characters[EDGAR].opinion = -60
	assert_string_contains(__rows("faction_member")[2], "going further each month")
	s.characters[EDGAR].opinion = 60
	assert_string_contains(__rows("faction_member")[2], "cooling")


func test_a_hidden_member_leaves_no_trace_on_the_page() -> void:
	assert_false(__all_words().contains("Victoria"))
	var strength := __rows("faction_strength")
	__party().members[QUEEN].commitment = 100
	s.characters[QUEEN].skills["sk_intrigue"] = 60
	assert_eq(__rows("faction_strength"), strength, "her weight does not show either")
	FactionSystem.commit(s, PARTY, QUEEN, -90, "she thought better of it")
	FactionCourse.settle_month(data, s)
	s = GameState.from_dict(s.to_dict())
	assert_false(__party().members.has(QUEEN), "she has left")
	assert_false(__all_words().contains("Victoria"), "nor does her leaving, in a loaded game too")


func test_who_is_found_out_is_on_the_page_with_what_she_did() -> void:
	FactionSystem.commit(s, PARTY, QUEEN, -5, "a quarrel")
	FactionSystem.join(s, PARTY, QUEEN, 0, "found out")
	assert_eq(__rows("faction_member").size(), 4)
	assert_true("\n".join(__log()).contains("a quarrel"))


## A stage nobody has found out: the page stands where the king was last told.
func test_a_secret_stage_leaves_no_trace_on_the_page() -> void:
	__party().stage = "obstruction"
	__party().told = "obstruction"
	__party().heard["obstruction"] = 17
	__party().stage_tick = 1
	var before := __all_words()
	__party().stage = "conspiracy"
	__party().stage_tick = s.tick
	__party().history.append({"tick": s.tick, "kind": "stage", "who": "", "delta": 1, "reason": Msg.make("faction.reason.stronger")})
	assert_eq(__all_words(), before)
	__party().heard["conspiracy"] = 17
	__party().told = "conspiracy"
	assert_eq(__rows("faction_stage"), ["Conspiracy"])
	assert_string_contains(__log()[0], "went further")


func test_its_strength_is_said_by_what_it_is_enough_for() -> void:
	assert_eq(__rows("faction_strength"), ["Enough to go further"])
	FactionSystem.leave(data, s, PARTY, CORINA, "gone")
	__party().members[EDGAR].commitment = 10
	assert_eq(__rows("faction_strength"), ["Enough to stand where it is"])
	FactionSystem.leave(data, s, PARTY, EDGAR, "gone")
	__party().members[DUKE].commitment = 20
	assert_eq(__rows("faction_strength"), ["Too little to stand where it is for long"])


func test_what_the_king_did_for_or_against_it_is_named() -> void:
	EventState.edit_of(s).flags = ["c0_warden_tomas", "petition_granted"]
	assert_eq(__rows("faction_helped").size(), 1)
	assert_string_contains(__rows("faction_helped")[0], "keys")
	assert_string_contains(__rows("faction_hurt")[0], "asked for")


func test_its_log_is_the_newest_lines_with_their_reasons() -> void:
	for i in 12:
		FactionSystem.commit(s, PARTY, EDGAR, 1, "reason %d" % i)
	assert_eq(__log().size(), int(data.bal("faction_card_max_log")))
	assert_string_contains(__log()[0], "reason 11")
	assert_string_contains(__log()[0], "Lord Edgar")


func test_its_orders_are_the_kings_two_each_validated() -> void:
	var actions := FactionCards.card(data, s, PARTY).actions
	assert_eq(actions.map(func(offer: OrderOffer) -> String: return offer.request.action_code),
		["FACTION_NEGOTIATE", "FACTION_NEGOTIATE", "FACTION_SPLIT", "FACTION_SPLIT"])
	assert_eq(actions.map(func(offer: OrderOffer) -> bool: return offer.allowed()), [true, true, false, true])


func test_a_faction_that_is_over_keeps_its_log_and_nothing_else() -> void:
	FactionSystem.end(data, s, PARTY, "it came to nothing")
	assert_eq(__rows("faction_stage"), ["An end"])
	assert_eq(__rows("faction_member"), [])
	assert_eq(FactionCards.card(data, s, PARTY).actions.size(), 0)
	assert_string_contains(__log()[0], "it came to nothing")


func test_nothing_comes_next_for_a_king_who_was_told_nothing() -> void:
	__party().told = ""
	assert_eq(FactionSystem.next_known(data, s, PARTY), {})


func test_the_letter_is_about_the_faction() -> void:
	var letter := RealmLetters.faction_stage(data, s, PARTY)
	var kept := Missive.from_dict(JSON.parse_string(JSON.stringify(letter.to_dict()))).subject
	assert_eq([kept.kind, kept.code, kept.at], [MapTarget.Kind.FACTION, PARTY, MapTarget.NOWHERE])


## The minister who raises it, and the order he proposes.
func test_the_chancellor_raises_it_and_proposes_the_cheapest_order() -> void:
	var concern: Dictionary = __concern()
	assert_eq([concern["seat"], concern["faction"]], ["chancellor", PARTY])
	assert_eq(__proposed(), {"faction": PARTY, "character": EDGAR})
	s.metrics["treasury"] = 700.0
	assert_eq(__proposed(), {"faction": PARTY, "terms": "part"}, "what the crown can pay")
	LawDecrees.impose(data, s, "tax_rate", "4")
	assert_eq(__proposed(), {"faction": PARTY, "terms": "all"})


func test_the_spymaster_raises_it_where_the_chancellor_stands_in_it_or_there_is_none() -> void:
	FactionSystem.join(s, PARTY, s.council["chancellor"], 50, "he signed")
	assert_eq(__concern()["seat"], "spymaster")
	FactionSystem.leave(data, s, PARTY, s.council["chancellor"], "he thought better of it")
	assert_eq(__concern()["seat"], "chancellor")
	s.council.erase("chancellor")
	assert_eq(__concern()["seat"], "spymaster")
	s.council.erase("spymaster")
	assert_eq(__concern(), {})


func test_nobody_raises_what_the_king_was_not_told_of() -> void:
	__party().told = "grumbling"
	assert_eq(__concern(), {}, "a grumble is no matter for the council")
	__party().told = ""
	assert_eq(__concern(), {})
	__party().told = "petition"
	FactionSystem.end(data, s, PARTY, "over")
	assert_eq(__concern(), {})


func test_what_the_minister_says_names_the_faction_and_the_price() -> void:
	var report := TickReport.new()
	report.concerns = ConcernScanner.scan(s, data)
	report.suggestions = SuggestionGenerator.new(data, ActionSystem.new(data)).generate(s, report.concerns)
	var said := ""
	for beat in ConversationBeats.build(report, s, data):
		if beat.portrait_id == s.council["chancellor"]:
			said = " ".join(Words.each(data, s, (beat as ConversationBeats.OfMinister).text))
	assert_string_contains(said, "the Duke's party")
	assert_string_contains(said, "Lord Edgar")
	var whole := FactionOrders.price_of(data, s, PARTY, EDGAR) + int(OrderCost.gold_of(data, FactionOrders.SPLIT))
	assert_string_contains(said, Msg.grouped(whole), "his price and the go-between's")
	assert_false(said.contains("{") or said.contains("missing template"), said)


func __concern() -> Dictionary:
	for c: Dictionary in ConcernScanner.scan(s, data):
		if c["metric"] == "faction":
			return c
	return {}


func __proposed() -> Dictionary:
	for sug: Dictionary in SuggestionGenerator.new(data, ActionSystem.new(data)).generate(s, [__concern()]):
		if sug["source"] == "concern":
			return sug["request"].params
	return {}
