extends SessionTest
## What the council says is worked out when it is said: the month's matters follow the realm
## as it moves after the month's close. The tenth month of the bond, with the purse and the
## stores both short of it and Harvest Day before the crown.

const GOLD := 10800.0
const GRAIN := 24000.0


## The tenth month opens, whatever its road brings aside; the purse and the stores as given.
func _tenth_month(gold: float, grain: float) -> void:
	session.run(&"start_campaign", [42])
	session.run(&"next_tick")
	session.fixture(func(s: GameState) -> void:
		s.tick = 9
		s.advice.clear()
		s.debate = null
		s.pending_event = null
		s.event_state = EventState.new()
		s.metrics["treasury"] = gold
		s.metrics["grain"] = grain
		s.metrics["unrest"] = 5.0
		s.metrics["peasant_contentment"] = 70.0)
	session.run(&"next_tick")
	assert_eq(session.kernel.state.tick, 10)
	session.fixture(func(s: GameState) -> void:
		s.debate = null
		s.pending_event = null)


func _harvest(event: String) -> void:
	session.fixture(func(s: GameState) -> void: session.kernel.engine.events._fire(event, s))
	session.run(&"apply_event_choice", ["read"])
	session.fixture(func(s: GameState) -> void: s.debate = null)


func _beat_of(seat: String) -> ConversationBeats.OfMinister:
	for beat in ConversationBeats.build(session.kernel.current_report, session.kernel.state, session.kernel.data):
		if beat is ConversationBeats.OfMinister and beat.portrait_id == String(session.kernel.state.council[seat]):
			return beat
	return null


## The line of templates.csv `told` as `seat` says it now, null while they do not.
func _said(seat: String, told: String) -> Variant:
	var beat := _beat_of(seat)
	if beat != null and beat.text is Array:
		for line: Dictionary in beat.text:
			if String(line["key"]).begins_with("council.template.%s." % told):
				return line
	return null


func _codes(seat: String) -> Array:
	var beat := _beat_of(seat)
	return [] if beat == null else beat.suggestions.map(func(s: Dictionary) -> String:
		return SuggestionGenerator.order_key(s["request"]))


func _figure(line: Variant, param: String) -> int:
	return int(String(line["params"][param]).replace(",", ""))


func test_a_harvest_that_fills_the_stores_quiets_the_council() -> void:
	_tenth_month(GOLD, 26000.0)
	assert_not_null(_said("steward", "concern_grain_bond"), "the stores are short as the month opens")
	assert_true("LAW_SET:grain_ration:ration" in _codes("steward"))
	assert_true("GOODS_BUY:civil" in _codes("chancellor"))
	_harvest("c0_11h")
	assert_gt(session.kernel.state.metrics["grain"], 38000.0, "the harvest is in the stores")
	assert_null(_said("steward", "concern_grain_bond"), "the month's end carries them past the bond's line")
	assert_false("LAW_SET:grain_ration:ration" in _codes("steward"), "nobody asks to ration them")
	assert_false("GOODS_BUY:civil" in _codes("chancellor"), "nor to buy more")
	assert_not_null(_said("steward", "concern_treasury_bond"), "the purse is still short, and spoken of")


func test_a_thin_harvest_is_counted_in_what_the_steward_says() -> void:
	_tenth_month(GOLD, GRAIN)
	var before := _figure(_said("steward", "concern_grain_bond"), "value")
	var grain: float = session.kernel.state.metrics["grain"]
	_harvest("c0_11t")
	assert_null(_said("steward", "concern_grain_bond"), "the harvest is no longer to come")
	var said: Variant = _said("steward", "concern_grain_bond_counted")
	assert_not_null(said, "still short, with the harvest in")
	if said != null:
		assert_almost_eq(_figure(said, "value"), before + int(session.kernel.state.metrics["grain"] - grain), 1)


## The purchase is offered with what it leaves of the bond's gold: the Steward's own figure less
## the whole price; and once it is made, that is the Steward's figure.
func test_grain_is_not_offered_without_what_it_does_to_the_bonds_gold() -> void:
	_tenth_month(GOLD, GRAIN)
	var steward := _figure(_said("steward", "concern_treasury_bond"), "value")
	var offers: Array = _beat_of("chancellor").suggestions.filter(func(s: Dictionary) -> bool:
		return (s["request"] as ActionRequest).action_code == "GOODS_BUY")
	assert_eq(offers.size(), 1)
	var price := int((session.kernel.query(&"order_cost", [offers[0]["request"]]) as EventSystem.Cost).paid["treasury"])
	assert_gt(price, 0)
	var said: Dictionary = offers[0]["tradeoff"]["params"]
	assert_true(said.has("purse"), "it says what the purse is left with")
	if not said.has("purse"):
		return
	assert_eq(_figure(offers[0]["tradeoff"], "purse"), steward - price)
	assert_eq(_figure(offers[0]["tradeoff"], "line"), 13500)
	assert_true((session.run(&"try_execute", [offers[0]["request"]]) as OrderOutcome).ok)
	assert_eq(_figure(_said("steward", "concern_treasury_bond"), "value"), steward - price, "and it was so")


## Gold enough for the bond, but not for the bond and the grain.
func test_a_purchase_that_would_break_the_bond_says_so() -> void:
	_tenth_month(13800.0, GRAIN)
	assert_null(_said("steward", "concern_treasury_bond"), "the purse is enough as it stands")
	var line: Variant = _said("chancellor", "pitch_buy_grain_bond")
	assert_not_null(line)
	if line != null:
		assert_lt(_figure(line["params"]["tradeoff"], "purse"), 13500)


func test_a_full_purse_buys_grain_as_before() -> void:
	_tenth_month(40000.0, GRAIN)
	assert_not_null(_said("chancellor", "pitch_buy_grain"))


## Once the reckoning's figures are noted, no purchase counts for the bond, and what is said
## of it are the figures it is read by.
func test_a_bond_already_read_sells_no_grain() -> void:
	_tenth_month(GOLD, GRAIN)
	session.run(&"next_tick")
	session.fixture(func(s: GameState) -> void:
		s.debate = null
		s.pending_event = null)
	var said := _figure(_said("steward", "concern_treasury_bond"), "value")
	assert_eq(said, int(session.kernel.state.event_state.reckoning.figures["treasury"]))
	assert_false("GOODS_BUY:civil" in _codes("chancellor"))
	session.fixture(func(s: GameState) -> void: s.metrics["treasury"] += 5000.0)
	assert_eq(_figure(_said("steward", "concern_treasury_bond"), "value"), said, "gold that came later is not in them")


func test_a_loaded_reign_is_told_the_same() -> void:
	_tenth_month(GOLD, GRAIN)
	_harvest("c0_11t")
	var said: Variant = _beat_of("steward").text
	var state := GameState.from_dict(JSON.parse_string(JSON.stringify(session.kernel.state.to_dict())))
	for beat in ConversationBeats.build(state.month_report, state, session.kernel.data):
		if beat is ConversationBeats.OfMinister and beat.portrait_id == String(state.council["steward"]):
			assert_eq(beat.text, said)
			return
	fail_test("the Steward still speaks")
