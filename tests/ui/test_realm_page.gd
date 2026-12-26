extends SessionTest
## A realm's page in the LEFT column (ECONOMY_SYSTEM.md §7, §9): reached from
## the stance on a province's card, it says how a foreign realm stands with the
## crown and takes the gift, the tribute and a loan from it; the player's own
## realm's page is the crown's credit: its loans, the guilds and the aids.

const SuiteData := preload("res://tests/suite_data.gd")

func _panel() -> MapDetailPanel:
	session.run(&"start_campaign", [44])
	DevMode.on = false
	var p := MapDetailPanel.create()
	add_child_autofree(p)
	p.ask_enabled = true
	await wait_process_frames(1)
	return p

func _data() -> DataRepository:
	return session.kernel.data

func _state() -> GameState:
	return session.kernel.state

func _foreign() -> String:
	return _data().resolve_realm("neighbor_realm")

func _own() -> String:
	return _data().resolve_realm("player_realm")

func _province_of(kingdom: String) -> String:
	return String(MapOwnership.provinces_of(_data(), _state(), kingdom)[0])

func _title_of(kingdom: String) -> String:
	var k := _data().kingdoms[kingdom]
	return k.full_name

func _value(p: MapDetailPanel, code: String) -> String:
	var row := p.fields().get_node_or_null("Field_" + code)
	return String((row.get_child(1) as Control).get("text")) if row != null else ""

func _rows(p: MapDetailPanel) -> Array:
	return p.fields().get_children().filter(func(c: Node) -> bool: return c.name.begins_with("Field_")).map(
		func(c: Node) -> String: return String(c.name).trim_prefix("Field_"))

func _order(p: MapDetailPanel, name: String) -> Button:
	for b in p.actions_box().get_children():
		if b.name.begins_with(name):
			return b as Button
	return null

func _rich() -> void:
	session.fixture(func(s: GameState) -> void: s.metrics["treasury"] = 1000000.0)

## Opens the realm's page the way the player does: its stance on the card of
## one of its provinces.
func _open(p: MapDetailPanel, kingdom: String) -> void:
	p.show_province(_province_of(kingdom))
	await wait_process_frames(1)
	(p.find_child("RealmLink_stance", true, false) as Button).pressed.emit()
	await wait_process_frames(1)


func test_the_stance_of_a_foreign_province_opens_its_realm_page() -> void:
	var p := await _panel()
	var strays := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	p.show_province(_province_of(_foreign()))
	await wait_process_frames(1)
	var link := p.find_child("RealmLink_stance", true, false) as Button
	assert_not_null(link, "the stance is a button")
	assert_eq(link.text, Words.text(_data(), _state(), Intel.stance_word(ForeignCourts.stance_of(_data(), _state(), _foreign()))))
	assert_eq(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)), strays, "and no label is left behind for it")
	assert_eq(link.mouse_default_cursor_shape, Control.CURSOR_POINTING_HAND)
	assert_eq(link.focus_mode, Control.FOCUS_NONE, "the cards' convention")
	link.pressed.emit()
	await wait_process_frames(1)
	assert_true(p.has_content(), "the same panel, in the LEFT column")
	assert_eq(p.title_label().text, _title_of(_foreign()))
	assert_eq(p.shown_realm(), _foreign())
	assert_eq(p.shown_house(), "")
	assert_false(p.preview().visible, "a realm's page is not a place")


func test_the_realm_page_offers_gift_tribute_and_borrow() -> void:
	var p := await _panel()
	await _open(p, _foreign())
	var k := _foreign()
	assert_eq(_rows(p), ["standing", "band", "toll", "treasury", "you_owe", "tribute"])
	assert_eq(_value(p, "standing"), Words.say(_data(), null, "card.signed",
		{"figure_signed": ForeignCourts.standing(_state(), k)}) if ForeignCourts.standing(_state(), k) != 0 else "0")
	assert_eq(_value(p, "band"), Words.text(_data(), _state(), Intel.stance_word(ForeignCourts.stance_of(_data(), _state(), k))))
	assert_eq(_value(p, "treasury"), Words.text(_data(), _state(),
		Intel.wealth_word(_data(), Intel.kingdom_wealth_tier(_data(), _state(), k))), "a word: the treasury is the engine's")
	assert_eq(_value(p, "you_owe"), "0 gold")
	var income := ForeignCourts.month_income(_data(), _state(), k)
	var gift := _order(p, "REALM_GIFT")
	assert_not_null(gift)
	assert_string_contains(gift.text, Msg.grouped(income))
	var tribute := _order(p, "TRIBUTE_SET")
	assert_not_null(tribute)
	@warning_ignore("integer_division")
	var each := income * int(_data().bal("tribute_default_permille")) / 1000
	assert_string_contains(tribute.text, Msg.grouped(each))
	assert_not_null(_order(p, "LOAN_BORROW"))
	_rich()
	tribute.pressed.emit()
	await wait_process_frames(2)
	assert_eq(_state().realms[k].tribute.to_dict(), {"gold": each, "months_left": int(_data().bal("tribute_default_months"))})
	assert_eq(p.shown_realm(), k, "the page is drawn again")
	assert_string_contains(_value(p, "tribute"), Msg.grouped(each))
	var end := _order(p, "TRIBUTE_SET")
	assert_not_null(end, "a tribute set can be ended")
	end.pressed.emit()
	await wait_process_frames(2)
	assert_null(_state().realms[k].tribute)


func test_a_gift_from_the_page_moves_standing() -> void:
	var p := await _panel()
	_rich()
	await _open(p, _foreign())
	var k := _foreign()
	var was := ForeignCourts.standing(_state(), k)
	var gift := _order(p, "REALM_GIFT")
	assert_false(gift.disabled, gift.tooltip_text)
	gift.pressed.emit()
	await wait_process_frames(2)
	assert_eq(ForeignCourts.standing(_state(), k), was + int(_data().bal("gift_points_per_month")))
	assert_eq(_value(p, "standing"), Words.say(_data(), null, "card.signed",
		{"figure_signed": ForeignCourts.standing(_state(), k)}))


func test_the_own_realm_page_lists_the_loans_and_offers_the_guilds() -> void:
	var p := await _panel()
	_rich()
	await _open(p, _own())
	assert_eq(p.shown_realm(), _own())
	assert_eq(p.title_label().text, _title_of(_own()))
	assert_eq(_rows(p), ["owed", "guild_stock"], "no loans yet")
	assert_eq(_value(p, "guild_stock"), "%s gold" % Msg.grouped(int(_data().bal("guild_loan_stock"))))
	assert_true(_order(p, "AID_ASK_knight").disabled, "the knighting waits for Act II")
	assert_false(_order(p, "AID_ASK_other").disabled, _order(p, "AID_ASK_other").tooltip_text)
	assert_null(_order(p, "LOAN_REPAY"), "nothing to repay")
	var borrow := _order(p, "LOAN_BORROW")
	assert_false(borrow.disabled, borrow.tooltip_text)
	borrow.pressed.emit()
	await wait_process_frames(2)
	assert_eq(_state().loans.size(), 1)
	var loan := _state().loans[0]
	assert_eq(loan.to, CrownLoans.GUILDS)
	assert_eq(loan.security.kind, "tariff", "the guilds take a tariff only")
	assert_eq(_rows(p), ["owed", "loan", "guild_stock"])
	assert_string_contains(_value(p, "loan"), "the guilds")
	assert_string_contains(_value(p, "loan"), Msg.grouped(loan.repay))
	assert_eq(_value(p, "owed"), "%s gold" % Msg.grouped(loan.repay))
	var repay := _order(p, "LOAN_REPAY_%d" % loan.id)
	assert_not_null(repay, "each loan its own repay")
	repay.pressed.emit()
	await wait_process_frames(2)
	assert_eq(_state().loans, [])


## Everybody in the king's cells is named on his own realm's page, those without a house too, and each
## name leads to the page where he can let them go. A foreign realm's page names nobody.
func test_the_kings_page_names_whom_he_holds() -> void:
	const CORVIN := "char_bard_corvin"
	const EDGAR := "char_lord_edgar"
	var p := await _panel()
	watch_signals(p)
	await _open(p, _own())
	assert_null(p.find_child("Section_all_in_cells", true, false), "his cells are empty")
	assert_eq(_state().characters[CORVIN].family_name, "")
	session.fixture(func(s: GameState) -> void:
		for who: String in [CORVIN, EDGAR]:
			EventEffects.apply("hold:%s:taken; leave_court:%s:taken" % [who, who], s, session.kernel.data)
		EventEffects.apply("hold:char_aymer:his father's sake", s, session.kernel.data))
	await _open(p, _own())
	assert_not_null(p.find_child("Section_all_in_cells", true, false))
	var links := p.fields().find_children("PersonLink_*", "Button", true, false)
	assert_eq(links.map(func(b: Node) -> String: return String(b.name).trim_prefix("PersonLink_")), [CORVIN, EDGAR],
		"a hostage at court is in no cell")
	(links[0] as Button).pressed.emit()
	assert_signal_emitted_with_parameters(p, "person_requested", [CORVIN])
	session.fixture(func(s: GameState) -> void: Punishments.set_free(session.kernel.data, s, CORVIN))
	await wait_process_frames(1)
	assert_eq(p.fields().find_children("PersonLink_*", "Button", true, false).map(func(b: Node) -> String: return String(b.name)),
		["PersonLink_" + EDGAR], "let go from their own page, the name is gone from the open page")
	await _open(p, _foreign())
	assert_null(p.find_child("Section_all_in_cells", true, false))
