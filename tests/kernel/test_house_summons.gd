extends GutTest
## HouseSummons (ECONOMY_SYSTEM.md §5.3): the summons, the house's score and
## its answer, and the HOUSE_SUMMON order riding to the house.

const SuiteData := preload("res://tests/suite_data.gd")

var data: DataRepository
var s: GameState

func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 44)
	HouseLevies.ensure(data, s)
	s.houses["Harrow"]["purse"] = 100000

func _regard(r: int) -> void:
	s.houses["Harrow"]["memory"] = r - MapManors.house_opinion(data, s, "Harrow")
	assert_eq(HouseContract.regard(data, s, "Harrow"), r)

func _four() -> Array:
	var own := HouseLevies.regiments_of(data, s, "Harrow")
	assert_gte(own.size(), 4)
	return own.slice(0, 4)

## The field pay of `codes` for 40 days, in ArmyPay.DIVISORths of a gold.
func _keep(codes: Array) -> int:
	var sum := 0
	for code: String in codes:
		sum += ArmyPay.exact(data, int(MilitaryQuality.profile(data, s, code)["wage_milli"]), 0, 40)
	return sum

## Puts one foe column in the middle of `province`.
func _foe_in(province: String) -> void:
	var prov: Dictionary = data.provinces[province]
	var m := ArmyRoute.pack_to_metres(data, Vector2(float(prov["center_x"]), float(prov["center_y"])))
	var host: Dictionary = data.raid_hosts[0]
	host["appear_day"] = s.absolute_day() - 10
	EnemyAi.spawn(data, s, host)
	for c: String in s.foes:
		Regiment.edit_of(s, c).x_m = m.x
		Regiment.edit_of(s, c).y_m = m.y

func _part(result: Dictionary, key: String) -> int:
	for p: Dictionary in result["score"]["parts"]:
		if String(p["key"]) == key:
			return int(p["value"])
	return -999

func test_regard_25_sends_all_now() -> void:
	_regard(25)
	var r := HouseSummons.answer(data, s, "Harrow", _four())
	assert_eq([r["answer"], r["delay_days"], r["sent"], r["shield_gold"]], ["all", 0, _four(), 0])
	assert_eq(int(r["score"]["total"]), 25)

func test_regard_5_sends_all_fifteen_days_late() -> void:
	_regard(5)
	var r := HouseSummons.answer(data, s, "Harrow", _four())
	assert_eq([r["answer"], r["delay_days"], r["sent"], r["next_gap"]], ["all_late", 15, _four(), 15])

func test_an_enemy_in_the_realm_adds_twenty() -> void:
	_regard(5)
	_foe_in(String(MapManors.controlled_provinces(data, s)[0]))
	var r := HouseSummons.answer(data, s, "Harrow", _four())
	assert_eq([_part(r, "enemy_realm"), _part(r, "enemy_house"), int(r["score"]["total"])], [20, 0, 25])
	assert_eq([r["answer"], r["delay_days"]], ["all", 0])

func test_an_enemy_on_the_houses_land_adds_twenty_more() -> void:
	_regard(5)
	_foe_in(String(HouseContract.provinces_of(data, s, "Harrow")[0]))
	var r := HouseSummons.answer(data, s, "Harrow", _four())
	assert_eq([_part(r, "enemy_realm"), _part(r, "enemy_house"), int(r["score"]["total"])], [20, 20, 45])

func test_pay_the_crown_owes_takes_twenty() -> void:
	_regard(25)
	Regiment.edit_of(s, String(s.regiments.keys()[0])).service_part().owed = 5
	var r := HouseSummons.answer(data, s, "Harrow", _four())
	assert_eq([_part(r, "owed"), int(r["score"]["total"]), r["answer"]], [-20, 5, "all_late"])

@warning_ignore("integer_division")
func test_regard_minus_10_sends_half_and_shield_money_for_the_rest() -> void:
	_regard(-10)
	var four := _four()
	var r := HouseSummons.answer(data, s, "Harrow", four)
	assert_eq([r["answer"], r["sent"]], ["half", four.slice(0, 2)])
	var shield := _keep(four.slice(2)) * 1500 / 1000 / ArmyPay.DIVISOR
	assert_gt(shield, 0)
	assert_eq(int(r["shield_gold"]), shield)
	s.houses["Harrow"]["purse"] = _keep(four.slice(0, 2)) / ArmyPay.DIVISOR + 3
	assert_eq(int(HouseSummons.answer(data, s, "Harrow", four)["shield_gold"]), 3, "capped by the purse")

@warning_ignore("integer_division")
func test_regard_minus_40_sends_money_for_all() -> void:
	_regard(-40)
	var four := _four()
	var r := HouseSummons.answer(data, s, "Harrow", four)
	assert_eq([r["answer"], r["sent"], int(r["shield_gold"])], ["money", [], _keep(four) * 1500 / 1000 / ArmyPay.DIVISOR])

func test_regard_minus_70_refuses_and_pays_nothing() -> void:
	_regard(-70)
	var r := HouseSummons.answer(data, s, "Harrow", _four())
	assert_eq([r["answer"], r["sent"], r["shield_gold"]], ["refuse", [], 0])

@warning_ignore("integer_division")
func test_a_purse_that_keeps_one_regiment_sends_one() -> void:
	_regard(25)
	var four := _four()
	s.houses["Harrow"]["purse"] = _keep(four.slice(0, 1)) / ArmyPay.DIVISOR
	assert_eq(HouseSummons.answer(data, s, "Harrow", four)["sent"], four.slice(0, 1))

func test_an_empty_purse_still_sends_one() -> void:
	_regard(25)
	s.houses["Harrow"]["purse"] = 0
	assert_eq(HouseSummons.answer(data, s, "Harrow", _four())["sent"], _four().slice(0, 1))

func test_by_default_a_regiment_on_a_towns_seat_stays() -> void:
	_regard(25)
	var code := String(_four()[0])
	var town := String(data.provinces[String(HouseContract.provinces_of(data, s, "Harrow")[0])]["capital_burg"])
	s.town_seat[town] = code
	assert_eq(ArmyGround.seated_in(data, s, code), town)
	var sent: Array = HouseSummons.answer(data, s, "Harrow", [])["sent"]
	assert_false(code in sent)
	assert_eq(sent.size(), HouseLevies.regiments_of(data, s, "Harrow").filter(
		func(c: String) -> bool: return ArmyGround.seated_in(data, s, c) == "").size())

## --- the order ---

func _ride() -> void:
	for i in 200:
		if s.couriers.is_empty():
			return
		CourierSystem.ride_day(data, s)

func test_the_summons_rides_and_is_answered_on_arrival() -> void:
	_regard(25)
	var sys := ActionSystem.new(data)
	var req := ActionRequest.make("HOUSE_SUMMON", {"house": "Harrow"})
	assert_eq(sys.validate(req, s), Msg.ok())
	var gold: float = s.metrics["treasury"]
	sys.execute(req, s)
	assert_eq(s.metrics["treasury"], gold - float(CourierSystem.fee_gold(data, CourierSystem.ORDINARY)))
	assert_eq(s.couriers.size(), 1)
	assert_eq(String(s.couriers[0]["target"]), "")
	assert_eq(String(s.houses["Harrow"]["summons"]["answer"]), "")
	_ride()
	assert_true(s.couriers.is_empty(), "delivered")
	var rec: Dictionary = s.houses["Harrow"]["summons"]
	assert_eq(String(rec["answer"]), "all")
	assert_eq(int(rec["answered_day"]), s.absolute_day())
	for code: String in HouseLevies.regiments_of(data, s, "Harrow"):
		if ArmyGround.seated_in(data, s, code) == "":
			assert_true(HouseLevies.is_kings(data, s, code), code)
	var letters := s.missives.filter(func(m: Dictionary) -> bool: return String(m["kind"]) == "summons")
	assert_eq(letters.size(), 1)
	var keys: Array = (letters[0]["facts"] as Array).map(func(f: Dictionary) -> String: return String(f["key"]))
	for k: String in ["summons_regard@Harrow", "summons_enemy_realm@Harrow", "summons_enemy_house@Harrow",
			"summons_owed@Harrow", "answer@Harrow", "gap@Harrow"]:
		assert_true(k in keys, k)

func test_a_late_answer_starts_service_on_its_day() -> void:
	_regard(5)
	ActionSystem.new(data).execute(ActionRequest.make("HOUSE_SUMMON", {"house": "Harrow", "regiments": _four()}), s)
	_ride()
	assert_eq(s.regiments[String(_four()[0])].service_read().service, {"from_day": s.absolute_day() + 15})

func test_shield_money_moves_from_the_purse_to_the_treasury() -> void:
	_regard(-40)
	ActionSystem.new(data).execute(ActionRequest.make("HOUSE_SUMMON", {"house": "Harrow", "regiments": _four()}), s)
	var gold: float = s.metrics["treasury"]
	var shield := int(HouseSummons.answer(data, s, "Harrow", _four())["shield_gold"])
	_ride()
	assert_eq(int(s.houses["Harrow"]["purse"]), 100000 - shield)
	assert_eq(s.metrics["treasury"], gold + float(shield))

func test_a_second_summons_within_ninety_days_is_refused_unless_an_enemy_is_in() -> void:
	var sys := ActionSystem.new(data)
	var req := ActionRequest.make("HOUSE_SUMMON", {"house": "Harrow"})
	sys.execute(req, s)
	assert_eq(Msg.key_of(sys.validate(req, s)), "order.refused.summons_too_soon", "one still riding")
	_ride()
	assert_eq(Msg.key_of(sys.validate(req, s)), "order.refused.summons_too_soon")
	_foe_in(String(MapManors.controlled_provinces(data, s)[0]))
	assert_eq(Msg.key_of(sys.validate(req, s)), "order.refused.none_to_summon", "all of them serve")
	Regiment.edit_of(s, _unseated()).service_part().unset("service")
	assert_eq(sys.validate(req, s), Msg.ok())

func test_a_summons_to_an_unknown_house_is_refused() -> void:
	var req := ActionRequest.make("HOUSE_SUMMON", {"house": "Nobody"})
	assert_eq(Msg.key_of(ActionSystem.new(data).validate(req, s)), "order.refused.no_such_house")

func test_a_regiment_not_the_houses_is_refused() -> void:
	var req := ActionRequest.make("HOUSE_SUMMON", {"house": "Harrow", "regiments": ["nobody"]})
	assert_eq(Msg.key_of(ActionSystem.new(data).validate(req, s)), "order.refused.not_house_regiment")

func test_a_house_that_lost_its_land_refuses_with_its_score() -> void:
	_regard(25)
	ActionSystem.new(data).execute(ActionRequest.make("HOUSE_SUMMON", {"house": "Harrow"}), s)
	for province: String in HouseContract.provinces_of(data, s, "Harrow"):
		for cell: int in MapManors.manors_of_province(data, province, s):
			MapManors.set_owner(data, s, cell, MapManors.crown(s), "a test conquest")
	_ride()
	assert_eq(String(s.houses["Harrow"]["summons"]["answer"]), "refuse")
	var letter: Dictionary = s.missives.filter(func(m: Dictionary) -> bool: return String(m["kind"]) == "summons")[0]
	for f: Dictionary in letter["facts"]:
		if String(f["key"]) == "summons_regard@Harrow":
			assert_eq(int(f["exact"]), HouseContract.regard(data, s, "Harrow"), "the score at its arrival")
		if String(f["key"]) == "answer@Harrow":
			assert_eq(Msg.key_of(f["text"]), "letter.summons.refuse")

func test_a_summons_again_leaves_a_serving_regiment_as_it_is() -> void:
	_regard(5)
	var code := String(HouseLevies.regiments_of(data, s, "Harrow").filter(
		func(c: String) -> bool: return ArmyGround.seated_in(data, s, c) == "")[0])
	var since := s.absolute_day() - 3
	Regiment.edit_of(s, code).service_part().service = {"from_day": since}
	_foe_in(String(MapManors.controlled_provinces(data, s)[0]))
	s.houses["Harrow"]["memory"] = int(s.houses["Harrow"]["memory"]) - 20  # the enemy adds 20: all_late again
	var r := HouseSummons.answer(data, s, "Harrow", [])
	assert_eq(r["answer"], "all_late")
	assert_false(code in r["sent"])
	ActionSystem.new(data).execute(ActionRequest.make("HOUSE_SUMMON", {"house": "Harrow"}), s)
	_ride()
	assert_eq(s.regiments[code].service_read().service, {"from_day": since})

## --- the counter-offer ---

## Harrow answers a summons for four regiments at regard `r`.
func _answered(r: int) -> Array:
	_regard(r)
	var four := _four()
	HouseSummons.send(data, s, "Harrow", four)
	s.couriers.clear()
	HouseSummons.arrive(data, s, "Harrow")
	return four

func _year_tax() -> int:
	return int(RealmEconomy.purses(data, s)["houses"]["Harrow"]["tax"]) * Calendar.TICKS_PER_YEAR

func _counter(params: Dictionary) -> ActionRequest:
	var p := params.duplicate()
	p["house"] = "Harrow"
	return ActionRequest.make("HOUSE_COUNTER", p)

@warning_ignore("integer_division")
func test_gold_worth_a_tenth_of_the_yearly_tax_adds_ten_and_shows_the_answer_first() -> void:
	var four := _answered(-15)
	assert_eq(String(s.houses["Harrow"]["summons"]["answer"]), "half")
	var gold := (_year_tax() + 9) / 10
	var offer := {"offer": "gold", "gold": gold}
	var shown := HouseSummons.counter_preview(data, s, "Harrow", offer)
	assert_eq(int(shown["memory"]), 10)
	assert_eq(int(shown["score"]["total"]), -5)
	assert_eq(shown["answer"], "half", "still short of 0")
	assert_eq(shown["sent"], four.slice(2, 3), "half of the two not sent")
	var memory := int(s.houses["Harrow"]["memory"])
	var treasury: float = s.metrics["treasury"]
	var sys := ActionSystem.new(data)
	assert_eq(sys.validate(_counter(offer), s), Msg.ok())
	sys.execute(_counter(offer), s)
	assert_eq(int(s.houses["Harrow"]["memory"]), memory + 10)
	assert_true(HouseLevies.is_kings(data, s, String(four[2])), "sent on the new answer")
	assert_false(HouseLevies.is_kings(data, s, String(four[3])))
	assert_lt(float(s.metrics["treasury"]), treasury - float(gold) + 1.0 + float(s.houses["Harrow"]["summons"]["shield_gold"]))

func test_a_counter_that_lifts_the_answer_to_all_late_sends_the_rest_and_returns_the_shield() -> void:
	var four := _answered(-10)
	var paid := int(s.houses["Harrow"]["summons"]["shield_gold"])
	assert_gt(paid, 0)
	var treasury: float = s.metrics["treasury"]
	var purse := int(s.houses["Harrow"]["purse"])
	s.houses["Harrow"]["unpaid"] = 100000
	ActionSystem.new(data).execute(_counter({"offer": "forgive"}), s)
	assert_eq(String(s.houses["Harrow"]["summons"]["answer"]), "all_late", "-10 and the most forgiving gives")
	for code: String in four.slice(0, 2):
		assert_true(HouseLevies.is_kings(data, s, code), code)
	for code: String in four.slice(2):
		assert_eq(s.regiments[code].service_read().service, {"from_day": s.absolute_day() + 15}, code)
	assert_eq(int(s.houses["Harrow"]["summons"]["shield_gold"]), 0)
	assert_eq(s.metrics["treasury"], treasury - float(paid))
	assert_eq(int(s.houses["Harrow"]["purse"]), purse + paid)

func test_gold_counts_twenty_at_most_and_a_manor_thirty() -> void:
	_answered(-10)
	assert_eq(HouseSummons.counter_worth(data, s, "Harrow", {"offer": "gold", "gold": _year_tax() * 5}), 20)
	var crown := MapManors.crown(s)
	var best := -1
	var value := 0.0
	for cell: int in MapManors.manors_of_house(data, s, crown):
		if MapManors.base_value_of(data, s, cell) > value:
			best = cell
			value = MapManors.base_value_of(data, s, cell)
	assert_ne(best, -1)
	var worth := HouseSummons.counter_worth(data, s, "Harrow", {"offer": "manor", "manor": best})
	assert_eq(worth, mini(int(value) * 100 / _year_tax(), 30))
	assert_lte(worth, 30)

func test_forgiving_adds_what_forgiving_the_dues_gives() -> void:
	_answered(-10)
	s.houses["Harrow"]["unpaid"] = 50
	var worth := HouseContract.forgive_worth(data, s, "Harrow")
	assert_eq(HouseSummons.counter_worth(data, s, "Harrow", {"offer": "forgive"}), worth)
	var memory := int(s.houses["Harrow"]["memory"])
	ActionSystem.new(data).execute(_counter({"offer": "forgive"}), s)
	assert_eq(int(s.houses["Harrow"]["memory"]), memory + worth)
	assert_eq(int(s.houses["Harrow"]["unpaid"]), 0)

func test_a_counter_is_open_once_only_to_a_short_answer_within_thirty_days() -> void:
	var sys := ActionSystem.new(data)
	var offer := _counter({"offer": "gold", "gold": 1})
	assert_eq(Msg.key_of(sys.validate(offer, s)), "order.refused.counter_not_open", "no summons")
	_answered(-10)
	assert_eq(sys.validate(offer, s), Msg.ok())
	sys.execute(offer, s)
	assert_eq(Msg.key_of(sys.validate(offer, s)), "order.refused.counter_not_open", "a second counter")
	s.houses["Harrow"]["summons"]["countered"] = false
	s.houses["Harrow"]["summons"]["answered_day"] = s.absolute_day() - 31
	assert_eq(Msg.key_of(sys.validate(offer, s)), "order.refused.counter_not_open", "past thirty days")
	s.houses["Harrow"]["summons"]["answered_day"] = s.absolute_day() - 30
	assert_eq(sys.validate(offer, s), Msg.ok(), "the thirtieth day")
	s.houses["Harrow"]["summons"]["answer"] = "all"
	assert_eq(Msg.key_of(sys.validate(offer, s)), "order.refused.counter_not_open", "an all answer")

func test_a_manor_pledged_to_a_loan_is_never_offered_nor_sold() -> void:
	_answered(-10)
	var offers := HouseSummons.counter_offers(data, s, "Harrow", 10)
	var cell := int(offers[1].request.params["manor"])
	CrownLoans.borrow(data, s, "Harrow", 1, {"manor": cell})
	offers = HouseSummons.counter_offers(data, s, "Harrow", 10)
	assert_ne(int(offers[1].request.params.get("manor", -1)), cell, "the counter offers another manor")
	var sys := ActionSystem.new(data)
	assert_eq(Msg.key_of(sys.validate(_counter({"offer": "manor", "manor": cell}), s)), "order.refused.security_pledged")
	assert_eq(Msg.key_of(sys.validate(ActionRequest.make("MANOR_SELL", {"manor": cell}), s)),
		"order.refused.security_pledged")

func test_a_bad_offer_is_refused() -> void:
	_answered(-10)
	var sys := ActionSystem.new(data)
	for p: Dictionary in [{"offer": "gold", "gold": 0}, {"offer": "land"}, {"offer": "manor", "manor": -5}]:
		assert_eq(Msg.key_of(sys.validate(_counter(p), s)), "order.refused.counter_bad_offer", str(p))

## --- the letters' orders ---

func _summons_letters() -> Array:
	return s.missives.filter(func(m: Dictionary) -> bool: return String(m["kind"]) == "summons")

## A short answer's letter carries the counter-offer, one order an offer, each
## worth the points to the next better answer as far as it goes, and the screen
## reads each one's refusal from the live state.
@warning_ignore("integer_division")
func test_a_short_answers_letter_offers_one_counter_an_offer() -> void:
	_answered(-10)
	var letter: Dictionary = _summons_letters().back()
	var actions: Array = letter["actions"]
	assert_eq(actions.map(func(a: Dictionary) -> String: return String(a["action_code"])),
		["HOUSE_COUNTER", "HOUSE_COUNTER", "HOUSE_COUNTER"])
	assert_eq(actions.map(func(a: Dictionary) -> String: return String(a["params"]["offer"])), ["gold", "manor", "forgive"])
	for a: Dictionary in actions:
		assert_eq(String(a["params"]["house"]), "Harrow")
		assert_true(Msg.is_message(a["label"]), "a message the screen words")
	var gap := 10   # half at -10: 10 points short of all_late
	assert_eq(int(actions[0]["params"]["gold"]), (gap * _year_tax() + 99) / 100)
	assert_eq(HouseSummons.counter_worth(data, s, "Harrow", actions[0]["params"]), gap)
	var cell := int(actions[1]["params"]["manor"])
	assert_true(MapManors.is_crowns(data, s, cell), "a manor of the crown's")
	assert_eq(MapManors.burg_of(data, cell), "", "never a town's")
	assert_gte(HouseSummons.counter_worth(data, s, "Harrow", actions[1]["params"]), gap)
	var shown := MissiveLog.actions_of(data, s, letter)
	assert_eq(shown.map(func(offer: OrderOffer) -> String: return Msg.key_of(offer.error)),
		["", "", "order.refused.nothing_owed"], "nothing owed, nothing to forgive")
	ActionSystem.new(data).execute(_counter(actions[0]["params"]), s)
	for offer in MissiveLog.actions_of(data, s, letter):
		assert_eq(Msg.key_of(offer.error), "order.refused.counter_not_open", "the answer stands")
	assert_false(_summons_letters().back().has("actions"), "the counter's own letter offers nothing")

## Every answer reads as a sentence, whatever it sends and pays: the count of
## regiments goes only with an answer that sends some.
func test_every_answer_reads_as_a_sentence() -> void:
	var said := func(answer: String, asked: int, sent: int, gold: int) -> String:
		var codes: Array = []
		codes.resize(sent)
		return Words.text(data, s, MissiveWriter.summons_said(s, "Harrow",
			{"answer": answer, "delay_days": 0, "asked": asked, "sent": codes, "shield_gold": gold}))
	assert_eq(said.call("all", 1, 1, 0), "It sends its 1 regiment now")
	assert_eq(said.call("half", 4, 2, 30), "It sends 2 regiments and 30 gold for the rest")
	assert_eq(said.call("half", 1, 1, 0), "It sends 1 regiment and no gold")
	assert_eq(said.call("money", 4, 0, 30), "It sends no men, and 30 gold in their place")
	assert_eq(said.call("money", 4, 0, 0), "It sends no men and no gold")
	assert_eq(said.call("refuse", 4, 0, 0), "It refuses the summons")
	assert_eq(said.call("half", 0, 0, 0), "It has no men left to send")

## A counter after which the house has no one left to send says so.
func test_a_counter_with_no_one_left_to_send_says_so() -> void:
	_regard(-10)
	HouseSummons.send(data, s, "Harrow", _four().slice(0, 1))
	s.couriers.clear()
	HouseSummons.arrive(data, s, "Harrow")
	var offers: Array = _summons_letters().back()["actions"]
	assert_eq(Msg.key_of(offers[0]["label"]["params"]["answer"]), "letter.summons.none_left")
	var done := ActionSystem.new(data).execute(_counter({"offer": "gold", "gold": 1}), s)
	assert_true(done.effects.any(func(e: Effect) -> bool:
		return Msg.key_of(e.reason) == "outcome.counter.answered_none"))

func test_an_answer_of_all_offers_no_counter() -> void:
	_answered(25)
	assert_false(_summons_letters().back().has("actions"))

## The border rumour offers the summons of the house that holds the march the
## host gathers before: the realm's town nearest the rumour's point.
func test_the_raid_rumour_offers_the_summons_of_the_threatened_march() -> void:
	var host := ""
	for row: Dictionary in data.raid_hosts:
		if String(row["role"]) == EnemyAi.ROLE_RAIDER:
			host = String(row["host_code"])
	var letter := MissiveWriter.raid_rumour(data, s, EnemyAi.home_m(data, s, host))
	var actions: Array = letter["actions"]
	assert_eq(actions.size(), 1)
	assert_eq(String(actions[0]["action_code"]), "HOUSE_SUMMON")
	assert_eq(actions[0]["params"], {"house": "Harrow"})
	assert_eq(actions[0]["label"], Msg.make("letter.order.summon", {"house": "Harrow"}))
	assert_eq(Msg.key_of(MissiveLog.actions_of(data, s, letter)[0].error), "")

func test_a_number_among_the_regiments_is_refused_not_a_crash() -> void:
	var sys := ActionSystem.new(data)
	for bad: Variant in [3, 2.5]:
		var req := ActionRequest.make("HOUSE_SUMMON", {"house": "Harrow", "regiments": [bad]})
		assert_eq(Msg.key_of(sys.validate(req, s)), "order.refused.not_house_regiment", str(bad))

func test_a_summons_with_no_one_to_ask_is_refused() -> void:
	var today := s.absolute_day()
	for code: String in HouseLevies.regiments_of(data, s, "Harrow"):
		Regiment.edit_of(s, code).service_part().service = {"from_day": today + 15}
	var sys := ActionSystem.new(data)
	var want := Msg.make("order.refused.none_to_summon", {"house": "Harrow"})
	assert_eq(sys.validate(ActionRequest.make("HOUSE_SUMMON", {"house": "Harrow"}), s), want)
	var code := _unseated()
	Regiment.edit_of(s, code).service_part().unset("service")
	assert_eq(sys.validate(ActionRequest.make("HOUSE_SUMMON", {"house": "Harrow"}), s), Msg.ok(), "one to ask")

## Harrow's first regiment on no town's seat.
func _unseated() -> String:
	return String(HouseLevies.regiments_of(data, s, "Harrow").filter(
		func(c: String) -> bool: return ArmyGround.seated_in(data, s, c) == "")[0])

func test_while_the_summons_rides_the_refusal_names_the_day_it_reopens() -> void:
	var sys := ActionSystem.new(data)
	var req := ActionRequest.make("HOUSE_SUMMON", {"house": "Harrow"})
	sys.execute(req, s)
	var said: Dictionary = sys.validate(req, s)
	assert_eq(Msg.key_of(said), "order.refused.summons_too_soon")
	for i in 200:
		said = sys.validate(req, s)  # weather on the way moves the day; the last ride's is certain
		CourierSystem.ride_day(data, s)
		if String(s.houses["Harrow"]["summons"]["answer"]) != "":
			break
		s.day += 1
		if s.day > Calendar.DAYS_PER_TICK:
			s.day = 1
			s.tick += 1
	var answered := int(s.houses["Harrow"]["summons"]["answered_day"])
	assert_gt(answered, int(s.houses["Harrow"]["summons"]["sent_day"]), "the courier rode some days")
	assert_eq(said["params"]["day"], Calendar.date_of_day(answered + int(data.bal("summons_cooldown_days"))))
