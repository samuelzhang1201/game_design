extends GutTest
## A royal relief (ROYAL_RELIEF, GAME_RULES.md "Economy", #1636): gold for contentment, once a year.

const SuiteData := preload("res://tests/suite_data.gd")

var data: DataRepository
var s: GameState
var sys: ActionSystem
var gold: int
var points: float


func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 12345)
	sys = ActionSystem.new(data)
	gold = int(data.bal("relief_gold"))
	points = data.bal("relief_contentment")
	s.metrics["treasury"] = gold * 10.0
	s.metrics["peasant_contentment"] = 20.0


func __refusal() -> String:
	return Msg.key_of(sys.validate(ActionRequest.make("ROYAL_RELIEF"), s))


func test_it_costs_gold_and_brings_contentment() -> void:
	assert_true(sys.execute(ActionRequest.make("ROYAL_RELIEF"), s).ok)
	assert_eq(int(s.metrics["treasury"]), gold * 9, "its price and no fee")
	assert_almost_eq(float(s.metrics["peasant_contentment"]), 20.0 + points, 0.001)


func test_it_comes_once_a_year() -> void:
	sys.execute(ActionRequest.make("ROYAL_RELIEF"), s)
	s.tick += 11
	assert_eq(__refusal(), "order.refused.cooldown")
	s.tick += 1
	assert_eq(__refusal(), Msg.key_of(Msg.ok()))


func test_a_treasury_that_does_not_hold_it_refuses() -> void:
	s.metrics["treasury"] = gold - 1.0
	assert_eq(__refusal(), "order.refused.no_gold")


## The realm's page says the price, the effect and how often, and when it can be granted again.
func test_the_realms_page_says_its_terms() -> void:
	var offer := func() -> OrderOffer:
		return RealmCards.card(data, s, data.resolve_realm("player_realm")).actions.filter(
			func(o: OrderOffer) -> bool: return o.request.action_code == "ROYAL_RELIEF")[0]
	var first: OrderOffer = offer.call()
	assert_true(first.allowed())
	var text := Words.text(data, s, first.label)
	for part: String in [Msg.grouped(gold), "+%d" % int(points), "12 months"]:
		assert_string_contains(text, part)
	sys.execute(first.request, s)
	var again: OrderOffer = offer.call()
	assert_string_contains(Words.text(data, s, again.error), Words.text(data, s, Calendar.month(s.tick + 12)))


## The Chaplain proposes it while the treasury stays over the Steward's line, and not beyond.
func test_the_chaplain_proposes_it_when_the_treasury_bears_it() -> void:
	var proposed := func() -> bool:
		return SuggestionGenerator.new(data, sys)._candidates_for({"metric": "peasant_contentment", "value": 0.0, "line": 1.0}, s).any(
			func(sug: Dictionary) -> bool: return (sug["request"] as ActionRequest).action_code == "ROYAL_RELIEF")
	assert_true(proposed.call())
	s.metrics["treasury"] = ConcernScanner.line_of(s, data, "treasury") + gold - 1.0
	assert_false(proposed.call())
