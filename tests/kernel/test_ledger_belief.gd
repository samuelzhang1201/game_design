# tests/kernel/test_ledger_belief.gd
extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## The picture the LEDGER draws: belief, not truth.

var data: DataRepository
var s: GameState

func before_each() -> void:
	data = SuiteData.repo()
	assert_not_null(data, DataRepository.last_error)
	s = SuiteData.campaign(data, 42)

func after_each() -> void:
	Intel.dev_all = false

## The picture's first link of `type` (that touches `id`, when one is given), or null.
func _link(g: Dictionary, type: String, id: String = "") -> LedgerLink:
	for l: LedgerLink in g["links"]:
		if l.type == type and (id == "" or l.touches(id)):
			return l
	return null

func test_nobody_tells_of_what_is_not_built() -> void:
	var planned := (Ledger.galaxy(data, s, {})["links"] as Array).filter(func(l: LedgerLink) -> bool: return l.planned)
	assert_gt(planned.size(), 0)
	for l: LedgerLink in planned:
		assert_true(l.accounts.is_empty(), l.id)
		assert_ne(l.planned_note, "", l.id)

func test_the_court_is_the_web_of_every_relation() -> void:
	var by_id := {}
	for l: LedgerLink in Ledger.galaxy(data, s, {})["links"]:
		by_id[l.id] = l
	assert_gt(s.relationships.size(), 0)
	for e: Dictionary in s.relationships:
		var id := "%s|character:%s|character:%s" % [e["type"], e["from"], e["to"]]
		assert_true(by_id.has(id), id)
		assert_eq((by_id[id] as LedgerLink).sentiment, int(e["sentiment"]), id)
		assert_eq((by_id[id] as LedgerLink).flow(), absi(int(e["sentiment"])), id)

func test_a_fresh_reign_with_no_letters_still_draws() -> void:
	s.missives.clear()
	s.couriers.clear()
	var g := Ledger.galaxy(data, s, {})
	assert_gt((g["nodes"] as Array).size(), 0)
	assert_null(_link(g, "describes_province"))
	assert_null(_link(g, "carries"))

func test_the_intel_gate_blurs_what_the_crown_does_not_control() -> void:
	var realm := data.resolve_realm("player_realm")
	var mine := MapManors.controlled_provinces(data, s)
	var other := ""
	for code: String in MapOwnership.provinces_of(data, s, realm):
		if not code in mine:
			other = code
			break
	assert_ne(other, "", "the realm has a province the crown does not control")
	var cell := int(MapManors.manors_of_province(data, other, s)[0])
	var id := "manor:%d" % cell
	var acc: LedgerLink.Account = _link(Ledger.galaxy(data, s, {other: true}), "yields_civil", id).accounts[0]
	assert_eq(acc.level, "general")
	assert_eq(acc.value, LedgerLink.Account.IN_WORDS, "words, not a figure")
	Intel.dev_all = true
	acc = _link(Ledger.galaxy(data, s, {other: true}), "yields_civil", id).accounts[0]
	assert_eq(acc.level, "full")
	assert_eq(acc.value, int(RealmEconomy.line_of(data, s, cell)["civil"]))

func test_a_tie_is_never_a_belief_word() -> void:
	var realm := data.resolve_realm("player_realm")
	var mine := MapManors.controlled_provinces(data, s)
	var other := ""
	for code: String in MapOwnership.provinces_of(data, s, realm):
		if not code in mine:
			other = code
			break
	assert_ne(other, "", "the realm has a province the crown does not control")
	var cell := int(MapManors.manors_of_province(data, other, s)[0])
	var id := "manor:%d" % cell
	var acc: LedgerLink.Account = _link(Ledger.galaxy(data, s, {other: true}), "part_of", id).accounts[0]
	assert_eq(Words.text(data, s, acc.text), "")
	assert_eq(acc.value, LedgerLink.Account.TIE)
	assert_eq(acc.level, "general")

func test_the_home_provinces_tax_is_the_crowns_own_record() -> void:
	var home := "province:" + MapManors.home_province(data, s)
	var acc: LedgerLink.Account = _link(Ledger.galaxy(data, s, {}), "taxed", home).accounts[0]
	assert_eq(acc.level, "full")
	assert_eq(Words.text(data, s, acc.source), "own records")

func test_the_same_state_gives_the_same_picture() -> void:
	assert_eq_deep(_told(Ledger.galaxy(data, s, {})), _told(Ledger.galaxy(data, s, {})))

## `value` with every record in it written out as its fields, so two readings compare by what they say.
func _told(value: Variant) -> Variant:
	if value is Object:
		return _told(inst_to_dict(value))
	if value is Array:
		return (value as Array).map(_told)
	if value is Dictionary:
		var out := {}
		for k: Variant in value:
			out[k] = _told(value[k])
		return out
	return value

func test_a_loop_runs_by_its_condition() -> void:
	s.metrics["grain"] = 0.0
	var famine: Dictionary = Ledger.galaxy(data, s, {})["loops"][0]
	assert_eq(String(famine["id"]), "famine")
	assert_true(famine["running"])
	s.metrics["grain"] = 500.0
	assert_false(Ledger.galaxy(data, s, {})["loops"][0]["running"])

func test_a_loop_with_a_planned_link_never_runs() -> void:
	for lp: Dictionary in Ledger.galaxy(data, s, {})["loops"]:
		if String(lp["id"]) == "war_chest":
			assert_false(lp["running"])

func test_orders_follow_the_node() -> void:
	var codes := func(id: String) -> Array:
		return Ledger.actions_for(data, id).map(func(a: Dictionary) -> String: return String(a["code"]))
	assert_has(codes.call("type:civil_goods"), "GOODS_BUY", "a pool is a singleton: the type sphere")
	assert_has(codes.call("manor:12"), "MANOR_BUILD")
	assert_false("MANOR_BUILD" in codes.call("type:manor"), "a type with instances takes orders per instance")
	assert_has(codes.call("trade_gold|type:gold|type:civil_goods"), "GOODS_BUY", "a thread's own orders")
	# a march garrisons on arrival, so no Garrison order is offered
	assert_false("ARMY_GARRISON" in codes.call("regiment:r7"), "no Garrison button")
	assert_eq(Ledger.params_of({"params": "regiment=@id"}, "regiment:r7"), {"regiment": "r7"})
	var buy: Dictionary = Ledger.actions_for(data, "type:civil_goods")[0]
	assert_eq(Ledger.params_of(buy, "type:civil_goods"), {"pool": "civil", "gold": 50})
	# a numeric id is a number, as an order's params expect
	assert_eq(Ledger.params_of({"params": "cell=@id|rate=0"}, "manor:12"), {"cell": 12, "rate": 0})

## An order that spends a sum says so, and its fee apart.
func test_an_order_names_what_it_spends_and_its_fee() -> void:
	var buy: Dictionary = Ledger.actions_for(data, "type:civil_goods")[0]
	var gold := int(Ledger.params_of(buy, "type:civil_goods")["gold"])
	var fee := int(OrderCosts.gold_of(data, String(buy["code"])))
	var text := Words.text(data, s, Ledger.order_text(data, buy, "type:civil_goods"))
	assert_string_contains(text, "%d gold of civil goods" % gold)
	assert_string_contains(text, "+%d fee" % fee)
	for a: Dictionary in Ledger.actions_for(data, "regiment:r7"):
		assert_false(Words.text(data, s, Ledger.order_text(data, a, "regiment:r7")).contains("{"), "no placeholder left")

## A spy's `tax` estimate reaches the LEDGER's `taxed` thread.
## Shaped as SpySystem.report files one: a "spy" letter in the credible column about a manor subject of
## that cell, its tax as a span under the key `tax`.
func test_a_spy_report_on_a_manors_tax_reaches_its_taxed_thread() -> void:
	var realm := data.resolve_realm("player_realm")
	var mine := MapManors.controlled_provinces(data, s)
	var other := ""
	for code: String in MapOwnership.provinces_of(data, s, realm):
		if not code in mine:
			other = code
			break
	assert_ne(other, "", "the realm has a province the crown does not control")
	var cell := int(MapManors.manors_of_province(data, other, s)[0])
	var at := MapTerrain.cell_center(data, data.cells[cell])
	MissiveLog.add(data, s, MissiveLog.make("spy", "credible", s.absolute_day(),
		MapTarget.manor(cell, MapManors.code_of(data, cell)).placed(at), "A spy report",
		[MissiveLog.span("tax", "Tax", 40, 60)]))
	var acc: LedgerLink.Account = _link(Ledger.galaxy(data, s, {other: true}), "taxed",
		"manor:%d" % cell).accounts[0]
	assert_eq(Words.text(data, s, acc.source), "spy", "the report's own kind")
	assert_string_contains(Words.text(data, s, acc.text), "40")


func test_no_spy_row_for_a_controlled_node() -> void:
	var held := String(MapManors.controlled_provinces(data, s)[0])
	var foreign := ""
	for code: String in data.provinces:
		if not SpySystem.province_controlled(data, s, code):
			foreign = code
			break
	var codes := func(id: String) -> Array:
		return Ledger.actions_for(data, id, s).map(func(a: Dictionary) -> String: return String(a["code"]))
	assert_false("SPY_SEND" in codes.call("province:" + held), "the crown's own province needs no spy")
	assert_has(codes.call("province:" + foreign), "SPY_SEND")
	var capital := String(data.kingdoms[data.resolve_realm("player_realm")]["capital_burg"])
	assert_false("SPY_SEND" in codes.call("town:" + capital), "nor its towns")
