extends SessionTest
## A house's page in the LEFT column (ECONOMY_SYSTEM.md §9): reached from the
## house's name on a manor's, a province's or a town's card, it says how the
## house stands with the crown, what it owes, and takes the two orders on it.

const HOUSE := "Harrow"

func _panel() -> MapDetailPanel:
	session.run(&"start_campaign", [44])
	DevMode.on = false
	var p := MapDetailPanel.create()
	add_child_autofree(p)
	p.ask_enabled = true
	await wait_process_frames(1)
	return p

func _state() -> GameState:
	return session.kernel.state

func _realm() -> String:
	return session.kernel.data.resolve_realm("player_realm")

func _harrow_manor() -> int:
	return int(MapManors.manors_of_house(session.kernel.data, _state(), HOUSE, _realm())[0])

## Everything the card says, its tooltips too.
func _all_words(p: MapDetailPanel) -> String:
	var out := PackedStringArray()
	for c: Control in p.find_children("*", "Control", true, false):
		if c is Label or c is Button:
			out.append(String(c.get("text")))
		out.append(c.tooltip_text)
	return "\n".join(out)

## A row's value as it reads; "" when the page has no such row.
func _value(p: MapDetailPanel, code: String) -> String:
	var row := p.fields().get_node_or_null("Field_" + code)
	return String(row.get_child(1).get("text")) if row != null else ""

## The log under the orders, top first: [reason, what it moved and when].
func _log(p: MapDetailPanel) -> Array:
	var out: Array = []
	for row in p.rows().get_children():
		if row.name.begins_with("Told_"):
			out.append([(row.get_child(0) as Label).text, (row.get_child(1) as Label).text])
	return out

func _order(p: MapDetailPanel, code: String) -> Button:
	for b in p.actions_box().get_children():
		if b.name.begins_with(code):
			return b as Button
	return null

func _owe(gold: int) -> void:
	session.fixture(func(s: GameState) -> void: HouseBook.edit_of(s, HOUSE).unpaid = gold)

func _report(facts: Array[Missive.Fact], column := "truth") -> void:
	session.fixture(func(s: GameState) -> void:
		MissiveLog.add(session.kernel.data, s, Missive.new("dues", column, 5,
			MapTarget.province("maldock").placed(Vector2.ZERO), Msg.make("letter.title.dues"), facts)))


func test_a_manors_house_is_a_way_to_its_page() -> void:
	var p := await _panel()
	p.show_manor(_harrow_manor())
	await wait_process_frames(1)
	var link := p.find_child("HouseLink_manor_owner", true, false) as Button
	assert_not_null(link, "the holder is a button")
	assert_string_contains(link.tooltip_text, "House " + HOUSE)
	assert_string_contains(link.tooltip_text, "open the house's page")
	assert_eq(link.mouse_default_cursor_shape, Control.CURSOR_POINTING_HAND)
	assert_eq(link.focus_mode, Control.FOCUS_NONE, "the cards' convention")
	assert_eq(link.text, HOUSE)
	assert_eq(link.text_overrun_behavior, TextServer.OVERRUN_TRIM_ELLIPSIS)
	assert_eq(p.card_stats.text_of("manor_owner"), HOUSE, "still one of the card's facts")
	link.pressed.emit()
	await wait_process_frames(1)
	assert_true(p.has_content(), "the same panel")
	assert_eq(p.title_label().text, "House " + HOUSE)
	assert_eq(p.shown_house(), HOUSE)
	assert_same(p.shield().texture, HouseArms.texture_of_house(session.kernel.data, _state(), HOUSE))
	assert_false(p.preview().visible, "a house is not a place")


## The icon grid (ui_manor_card_rows 0) leads there too.
func test_the_icon_grids_house_is_a_way_too() -> void:
	var p := await _panel()
	var was: float = session.kernel.data.balance["ui_manor_card_rows"]
	session.kernel.data.balance["ui_manor_card_rows"] = 0.0
	p.show_manor(_harrow_manor())
	session.kernel.data.balance["ui_manor_card_rows"] = was
	await wait_process_frames(1)
	var link := p.card_stats.grid_node.get_node_or_null("HouseLink_manor_owner") as Button
	assert_not_null(link, "in the value's cell")
	assert_eq(p.card_stats.grid_node.get_child(link.get_index() - 1).name, &"StatIcon_manor_owner", "beside its icon")
	link.pressed.emit()
	assert_eq(p.shown_house(), HOUSE)


func test_a_province_and_a_town_lead_to_their_house() -> void:
	var p := await _panel()
	var province := String(HouseContract.provinces_of(session.kernel.data, _state(), HOUSE)[0])
	var town := session.kernel.data.provinces[province].capital_burg
	for place: MapTarget in [MapTarget.province(province), MapTarget.burg(town)]:
		p.show_target(place)
		await wait_process_frames(1)
		var link := p.fields().find_child("HouseLink_held_by", true, false) as Button
		assert_not_null(link, "%s names its house" % place)
		assert_eq(link.text, "House " + HOUSE)
		link.pressed.emit()
		await wait_process_frames(1)
		assert_eq(p.shown_house(), HOUSE)


func test_the_page_says_how_the_house_stands() -> void:
	var p := await _panel()
	session.fixture(func(s: GameState) -> void: HouseBook.edit_of(s, HOUSE).memory = -15)
	p.show_target(MapTarget.house(HOUSE))
	await wait_process_frames(1)
	var data := session.kernel.data
	var rows: Array = p.fields().get_children().filter(func(c: Node) -> bool: return c.name.begins_with("Field_")).map(
		func(c: Node) -> String: return String(c.name).trim_prefix("Field_"))
	assert_eq(rows, ["voice", "regard", "opinion", "memory", "purse", "dues_month", "owes_you", "you_owe", "men", "serving", "free_days"])
	assert_not_null(p.fields().get_node_or_null("Section_contract"))
	assert_null(p.rows().get_node_or_null("Section_of_late"), "nothing of late, so no heading")
	assert_eq(_value(p, "voice"), _state().characters[MapManors.house_voice(data, _state(), HOUSE)].display_name)
	assert_eq(_value(p, "memory"), "−15")
	assert_eq(_value(p, "opinion"), Words.say(data, null, "card.signed", {"figure_signed": MapManors.house_opinion(data, _state(), HOUSE)}))
	assert_eq(_value(p, "regard"), Words.say(data, null, "card.signed", {"figure_signed": HouseContract.regard(data, _state(), HOUSE)}))
	var month := RealmEconomy.purses(data, _state()).houses[HOUSE]
	assert_eq(_value(p, "dues_month"), "%d gold" % month.dues)
	assert_eq(_value(p, "owes_you"), "0 gold")
	assert_eq(_value(p, "you_owe"), "0 gold", "and no term with no loan")


## Its men, exact (ECONOMY_SYSTEM.md §9): how many in how many regiments, how
## many of those serve the king, and the fewest free days any of them has left.
func test_the_page_counts_the_houses_men() -> void:
	var p := await _panel()
	var data := session.kernel.data
	var own := HouseMen.regiments_of(data, _state(), HOUSE)
	var men := 0
	for code: String in own:
		men += ArmySystem.living_count(data, _state(), code)
	session.fixture(func(s: GameState) -> void:
		Regiment.edit_of(s, own[0]).house_service.service = Regiment.Service.new(s.absolute_day())
		Regiment.edit_of(s, own[1]).house_service.free_days = 12)
	p.show_house(HOUSE)
	await wait_process_frames(1)
	assert_not_null(p.fields().get_node_or_null("Section_men"))
	assert_eq(_value(p, "men"), "%s in %d regiments" % [UiPalette.format_int(men), own.size()])
	assert_eq(_value(p, "serving"), "1 serving")
	assert_eq(_value(p, "free_days"), "12 this year")


## SUMMON goes through the session to the kernel; a summons riding greys it,
## with the refusal as its tooltip. SEND HOME is grey while none serve.
func test_the_summons_from_the_page() -> void:
	var p := await _panel()
	var data := session.kernel.data
	p.show_house(HOUSE)
	await wait_process_frames(1)
	var home := _order(p, "HOUSE_SEND_HOME")
	assert_not_null(home)
	assert_true(home.disabled)
	assert_eq(home.tooltip_text, Words.say(data, null, "order.refused.none_serving", {"house": HOUSE}))
	var summon := _order(p, "HOUSE_SUMMON")
	assert_not_null(summon)
	assert_false(summon.disabled)
	summon.pressed.emit()
	await wait_process_frames(2)
	assert_eq(_state().houses[HOUSE].summons.answer, "", "its courier rides")
	assert_eq(p.shown_house(), HOUSE, "the page drawn again")
	summon = _order(p, "HOUSE_SUMMON")
	assert_true(summon.disabled, "one summons at a time")
	assert_eq(summon.tooltip_text, Words.text(data, _state(), HouseSummons.refusal(data, _state(), HOUSE)))


## With every regiment serving or on its way there is no one to summon: the
## button is grey with that reason.
func test_a_house_with_no_one_to_summon_greys_the_summons() -> void:
	var p := await _panel()
	var data := session.kernel.data
	session.fixture(func(s: GameState) -> void:
		for code: String in HouseMen.regiments_of(data, s, HOUSE):
			Regiment.edit_of(s, code).house_service.service = Regiment.Service.new(s.absolute_day() + 5))
	p.show_house(HOUSE)
	await wait_process_frames(1)
	var summon := _order(p, "HOUSE_SUMMON")
	assert_true(summon.disabled)
	assert_eq(summon.tooltip_text, Words.say(data, null, "order.refused.none_to_summon", {"house": HOUSE}))


func test_send_home_from_the_page() -> void:
	var p := await _panel()
	var code := String(HouseMen.regiments_of(session.kernel.data, _state(), HOUSE)[0])
	session.fixture(func(s: GameState) -> void: Regiment.edit_of(s, code).house_service.service = Regiment.Service.new(s.absolute_day() + 5))
	p.show_house(HOUSE)
	await wait_process_frames(1)
	var home := _order(p, "HOUSE_SEND_HOME")
	assert_false(home.disabled)
	home.pressed.emit()
	await wait_process_frames(2)
	assert_false(_state().regiments[code].house_service.service != null, "not yet come: it stays home")
	assert_eq(_value(p, "serving"), "0 serving")


## What the house paid its men is a line of its log, so the page explains its purse.
func test_the_pay_of_its_men_stands_in_the_log() -> void:
	var p := await _panel()
	session.fixture(func(s: GameState) -> void:
		s.tick = 2
		HouseContract.log_line(session.kernel.data, s, HOUSE, "pay", -25, Msg.make("house.reason.paid_men", {"gold": 25})))
	p.show_house(HOUSE)
	await wait_process_frames(1)
	assert_eq(_log(p)[0], ["paid its men 25 gold", "purse −25 · Spring II, Year 1"])


## A regiment's card says whose it is; a house's leads to its page and offers
## the summons of that regiment from its house.
func test_a_house_regiments_card_names_its_house_and_offers_its_summons() -> void:
	var p := await _panel()
	var data := session.kernel.data
	var code := String(HouseMen.regiments_of(data, _state(), HOUSE)[0])
	p.show_target(MapTarget.regiment(code))
	await wait_process_frames(1)
	var link := p.find_child("HouseLink_army_house", true, false) as Button
	assert_not_null(link, "its house is a way to its page")
	assert_eq(link.text, "House " + HOUSE)
	var summon := _order(p, "HOUSE_SUMMON")
	assert_not_null(summon)
	assert_false(summon.disabled)
	summon.pressed.emit()
	await wait_process_frames(2)
	assert_eq(_state().houses[HOUSE].summons.regiments, [code], "that regiment only")
	link.pressed.emit()
	await wait_process_frames(1)
	assert_eq(p.shown_house(), HOUSE)


func test_the_crowns_regiment_is_the_crowns_and_offers_no_summons() -> void:
	var p := await _panel()
	var data := session.kernel.data
	var code := String(HouseMen.regiments_of(data, _state(), MapManors.crown(_state()))[0])
	p.show_target(MapTarget.regiment(code))
	await wait_process_frames(1)
	assert_null(p.find_child("HouseLink_army_house", true, false))
	assert_null(_order(p, "HOUSE_SUMMON"))
	assert_eq(_value(p, "army_house"), "the crown")


func test_a_house_without_a_member_has_no_voice() -> void:
	var p := await _panel()
	var silent := ""
	for family: String in HouseContract.houses(session.kernel.data, _state()):
		if MapManors.house_voice(session.kernel.data, _state(), family) == "":
			silent = family
			break
	assert_ne(silent, "", "a house with nobody at court")
	p.show_house(silent)
	await wait_process_frames(1)
	assert_eq(_value(p, "voice"), "no voice at court")


func test_the_page_hides_the_purse_until_reported() -> void:
	var p := await _panel()
	assert_eq(HouseContract.purse_of(_state(), HOUSE), 1507)
	_owe(90)
	p.show_house(HOUSE)
	await wait_process_frames(1)
	assert_eq(_value(p, "purse"), "poor")
	var said := _all_words(p)
	var change := RealmEconomy.purses(session.kernel.data, _state()).houses[HOUSE].change
	for figure: String in ["1,507", "1507", "%d" % change, UiPalette.format_int(change)]:
		assert_false(figure in said, "%s is not for the king to know" % figure)


func test_a_reported_purse_shows_its_day_and_its_month() -> void:
	var p := await _panel()
	var change := RealmEconomy.purses(session.kernel.data, _state()).houses[HOUSE].change
	var month := Words.say(session.kernel.data, null, "card.signed", {"figure_signed": change}) + " gold a month"
	for case: Array in [[Missive.Exact.new("purse@" + HOUSE, "x", 2140), "2,140"],
			[Missive.Span.new("purse@" + HOUSE, "x", 1200, 1800), "≈ 1,200–1,800"]]:
		_report([case[0]])
		p.show_house(HOUSE)
		await wait_process_frames(1)
		var purse := _value(p, "purse")
		assert_string_starts_with(purse, String(case[1]))
		assert_string_contains(purse, month)
		assert_string_contains(purse, "Spring 5, Year 1")
		assert_false("1,507" in _all_words(p), "the report's figure, not the live one")


## A newer rumour replaces the Steward's figure, and the page says it is one.
func test_a_reported_purse_says_how_far_it_is_to_be_believed() -> void:
	var p := await _panel()
	for column: String in ["truth", "rumour", "credible"]:
		_report([Missive.Span.new("purse@" + HOUSE, "x", 1200, 1800)], column)
		p.show_house(HOUSE)
		await wait_process_frames(1)
		assert_string_ends_with(_value(p, "purse"), "as of Spring 5, Year 1 · " + Words.word("ui.missive.column", column))
	assert_eq(Words.word("ui.missive.column", "rumour"), "Rumour")


func test_press_from_the_page_redraws_it() -> void:
	var p := await _panel()
	p.show_manor(_harrow_manor())
	await wait_process_frames(1)
	(p.find_child("HouseLink_manor_owner", true, false) as Button).pressed.emit()
	_owe(90)
	p.show_house(HOUSE)
	await wait_process_frames(1)
	assert_eq(_value(p, "owes_you"), "90 gold")
	assert_eq(_log(p), [])
	var press := _order(p, "DUES_PRESS")
	assert_false(press.disabled)
	press.pressed.emit()
	await wait_process_frames(2)
	assert_eq(p.title_label().text, "House " + HOUSE, "the house, not the manor it was opened from")
	assert_eq(_value(p, "owes_you"), "0 gold")
	assert_eq(_value(p, "memory"), "−10")
	assert_eq(_log(p)[0], ["pressed for 90 gold of unpaid dues", "regard −10 · Spring I, Year 1"])
	assert_true(_order(p, "DUES_PRESS").disabled)


func test_the_newest_six_entries_stand_newest_first() -> void:
	var p := await _panel()
	session.fixture(func(s: GameState) -> void:
		for i in 7:
			s.tick = i + 1
			HouseContract.remember(session.kernel.data, s, HOUSE, -i, Msg.make("house.reason.undefended"))
		HouseBook.edit_of(s, HOUSE).log.append(Change.Entry.of(8, "", HouseBook.DUES,
			Msg.make("house.reason.withheld", {"gold": 30, "regard_signed": -12})).by(30, true)))
	p.show_house(HOUSE)
	await wait_process_frames(1)
	var told := _log(p)
	assert_eq(told.size(), 6)
	assert_eq(told[0], ["withheld dues of 30 gold (regard −12)", "owes +30 · Autumn II, Year 1"])
	assert_eq(told[1][1], "regard −6 · Autumn I, Year 1")
	assert_eq(told[5][1], "regard −2 · Spring III, Year 1")


## Pay and withheld dues come every month: each takes one row, its newest, so
## the page still tells what the king did (ECONOMY_SYSTEM.md §9).
func test_monthly_pay_and_dues_take_one_row_each() -> void:
	var p := await _panel()
	session.fixture(func(s: GameState) -> void:
		var data := session.kernel.data
		s.tick = 1
		HouseContract.remember(data, s, HOUSE, -10, Msg.make("house.reason.pressed", {"gold": 90}))
		for i in 8:
			s.tick = i + 2
			HouseContract.log_line(data, s, HOUSE, "dues", 3, Msg.make("house.reason.withheld", {"gold": 3, "regard_signed": -5}))
			HouseContract.log_line(data, s, HOUSE, "pay", -20 - i, Msg.make("house.reason.paid_men", {"gold": 20 + i})))
	p.show_house(HOUSE)
	await wait_process_frames(1)
	var told := _log(p)
	assert_eq(told.map(func(row: Array) -> String: return row[0]), ["paid its men 27 gold",
		"withheld dues of 3 gold (regard −5)", "pressed for 90 gold of unpaid dues"])


func test_nothing_owed_greys_both_orders() -> void:
	var p := await _panel()
	p.show_house(HOUSE)
	await wait_process_frames(1)
	for code: String in ["DUES_PRESS", "DUES_FORGIVE"]:
		var b := _order(p, code)
		assert_not_null(b, code)
		assert_true(b.disabled, code)
		assert_ne(b.tooltip_text, "", code + " says why")


func test_a_refused_order_says_why_on_the_page() -> void:
	var p := await _panel()
	_owe(90)
	p.show_house(HOUSE)
	await wait_process_frames(1)
	_owe(0)
	_order(p, "DUES_FORGIVE").pressed.emit()
	await wait_process_frames(2)
	assert_true(p.hint_label().visible)
	assert_eq(p.hint_label().text, "House Harrow owes no dues")
	assert_eq(p.shown_house(), HOUSE)


## What a press would find is known: an empty coffer refuses it in words, with
## no figure (ECONOMY_SYSTEM.md §9).
func test_an_empty_coffer_refuses_a_press_without_a_figure() -> void:
	var p := await _panel()
	_owe(90)
	session.fixture(func(s: GameState) -> void: HouseBook.edit_of(s, HOUSE).purse = 0)
	p.show_house(HOUSE)
	await wait_process_frames(1)
	assert_eq(_value(p, "purse"), "poor")
	var press := _order(p, "DUES_PRESS")
	assert_true(press.disabled)
	assert_eq(press.tooltip_text, Words.say(session.kernel.data, null, "order.refused.house_purse_empty", {"house": HOUSE}))
	assert_null(RegEx.create_from_string("[0-9]").search(press.tooltip_text), "no figure")
	assert_false(_order(p, "DUES_FORGIVE").disabled, "what is owed can still be forgiven")
	var change := RealmEconomy.purses(session.kernel.data, _state()).houses[HOUSE].change
	assert_false(UiPalette.format_int(change) in _all_words(p))


## A refusal redraws the page from the live state, and its reason is in sight
## below a log longer than the column.
func test_a_refusal_is_read_under_a_long_log() -> void:
	var p := await _panel()
	p.set_anchors_preset(Control.PRESET_TOP_LEFT)
	p.size = Vector2(ScreenLayout.LEFT_WIDTH, 400)
	_owe(90)
	session.fixture(func(s: GameState) -> void:
		for i in 6:
			HouseContract.remember(session.kernel.data, s, HOUSE, -1, Msg.make("house.reason.undefended")))
	p.show_house(HOUSE)
	await wait_process_frames(2)
	_owe(0)
	_order(p, "DUES_PRESS").pressed.emit()
	await wait_process_frames(4)
	assert_eq(_value(p, "owes_you"), "0 gold", "drawn again")
	assert_true(_order(p, "DUES_PRESS").disabled)
	assert_eq(p.hint_label().text, "House Harrow owes no dues")
	var scroll := p.find_child("CardScroll", true, false) as Control
	assert_true(scroll.get_global_rect().grow(1.0).encloses(p.hint_label().get_global_rect()), "the reason is in sight")


func test_an_order_to_a_house_that_is_gone_closes_the_page() -> void:
	var p := await _panel()
	_owe(90)
	p.show_house(HOUSE)
	await wait_process_frames(1)
	session.fixture(func(s: GameState) -> void: s.houses.erase(HOUSE))
	_order(p, "DUES_PRESS").pressed.emit()
	await wait_process_frames(2)
	assert_false(p.has_content(), "no page for a house without a record")
	assert_eq(p.shown_house(), "")


## A link is told from a plain value by a line under it, not by colour alone,
## in the leather's theme and in the paper's.
func test_a_link_is_underlined_in_both_inks() -> void:
	var p := await _panel()
	for paper: bool in [false, true]:
		p.theme = load("res://assets/2D/ui/theme/paper_theme.tres") if paper else null
		p.show_manor(_harrow_manor())
		await wait_process_frames(1)
		var link := p.find_child("HouseLink_manor_owner", true, false) as Button
		assert_false(link.flat, "a flat button draws no normal style")
		var normal := link.get_theme_stylebox("normal") as StyleBoxFlat
		var hover := link.get_theme_stylebox("hover") as StyleBoxFlat
		assert_not_null(normal)
		assert_not_null(hover)
		if normal == null or hover == null:
			continue
		assert_gt(normal.border_width_bottom, 0)
		assert_gt(hover.border_width_bottom, normal.border_width_bottom, "stronger under the pointer")
		assert_eq(normal.get_minimum_size(), hover.get_minimum_size(), "and nothing shifts")


func test_a_foreign_house_is_no_link() -> void:
	var p := await _panel()
	var raiders := session.kernel.data.resolve_realm("raider_realm")
	p.show_province(String(MapOwnership.provinces_of(session.kernel.data, _state(), raiders)[0]))
	await wait_process_frames(1)
	assert_true(p.has_content())
	assert_eq(p.fields().find_children("HouseLink_*", "Button", true, false), [], "a foreign house has no page")
	assert_eq(p.fields().find_children("*", "Button", true, false).map(func(b: Node) -> String: return String(b.name)),
		["RealmLink_stance"], "only its realm's stance leads anywhere")


func test_the_crowns_house_is_no_link_and_has_no_page() -> void:
	var p := await _panel()
	var home := MapManors.home_province(session.kernel.data, _state())
	p.show_province(home)
	await wait_process_frames(1)
	assert_eq(p.fields().find_children("HouseLink_*", "Button", true, false), [])
	p.show_manor(int(MapManors.manors_of_house(session.kernel.data, _state(), MapManors.crown(_state()), _realm())[0]))
	await wait_process_frames(1)
	assert_null(p.find_child("HouseLink_manor_owner", true, false))
	for family: String in [MapManors.crown(_state()), "Nobody", ""]:
		assert_null(MapCards.house_card(session.kernel.data, _state(), family), family)
		p.show_house(family)
		assert_false(p.has_content(), "no page for '%s'" % family)
		assert_eq(p.shown_house(), "")


## Whatever else the column shows, an order given from it never brings the house back.
func test_any_other_card_forgets_the_house() -> void:
	var p := await _panel()
	var data := session.kernel.data
	var spy := MapObjects.spy_send_action(data, _state(), MapTerrain.cell_center(data, data.cells[_harrow_manor()]))
	var sent: OrderOutcome = session.run(&"try_execute", [spy.request])
	assert_true(sent.ok, "a courier rides")
	var regiment := String(Units.regiments_of(data, _realm(), _state())[0]["regiment_code"])
	var home := MapManors.home_province(data, _state())
	var others := {
		"army": func() -> void: p.show_target(MapTarget.regiment(regiment)),
		"courier": func() -> void: p.show_target(MapTarget.courier(_state().couriers[0].id)),
		"town": func() -> void: p.show_target(MapTarget.burg(data.provinces[home].capital_burg)),
		"province": func() -> void: p.show_province(home),
		"manor": func() -> void: p.show_manor(_harrow_manor()),
		"lines": func() -> void: p.show_lines(LineCard.new("x", ["y"])),
		"list": func() -> void: p.show_list("x", []),
	}
	for what: String in others:
		p.show_house(HOUSE)
		assert_eq(p.shown_house(), HOUSE)
		assert_eq([p.shown_manor(), p.shown_province()], [-1, ""], "and the house forgets them")
		(others[what] as Callable).call()
		assert_true(p.has_content(), what)
		assert_eq(p.shown_house(), "", what)
	p.show_house(HOUSE)
	p.close_button().pressed.emit()
	assert_eq(p.shown_house(), "", "closed")


func test_the_page_fits_the_left_column() -> void:
	var p := await _panel()
	_owe(12345)
	_report([Missive.Span.new("purse@" + HOUSE, "x", 112000, 118000)])
	session.fixture(func(s: GameState) -> void:
		HouseContract.remember(session.kernel.data, s, HOUSE, -5, Msg.make("house.reason.undefended")))
	p.show_house(HOUSE)
	await wait_process_frames(1)
	assert_lte(p.get_combined_minimum_size().x, ScreenLayout.LEFT_WIDTH)


## What the crown owes the house, its term, and the two orders on it
## (ECONOMY_SYSTEM.md §9): [Borrow] against the crown's least valuable manor
## worth the sum, [Repay] once a loan stands.
func test_the_page_shows_what_the_crown_owes_and_offers_borrow_and_repay() -> void:
	var p := await _panel()
	session.fixture(func(s: GameState) -> void: HouseBook.edit_of(s, HOUSE).purse = 100000)
	p.show_house(HOUSE)
	await wait_process_frames(1)
	assert_null(_order(p, "LOAN_REPAY"), "nothing to repay")
	var borrow := _order(p, "LOAN_BORROW")
	assert_not_null(borrow)
	assert_false(borrow.disabled, borrow.tooltip_text)
	borrow.pressed.emit()
	await wait_process_frames(2)
	assert_eq(_state().loans.size(), 1)
	var loan := _state().loans[0]
	assert_eq(loan.to, HOUSE)
	assert_eq(loan.security.kind, "manor", "a house takes a manor")
	assert_eq(p.shown_house(), HOUSE, "the page is drawn again")
	assert_eq(_value(p, "you_owe"), "%s gold" % Msg.grouped(loan.repay))
	assert_eq(_value(p, "due"), Words.say(session.kernel.data, _state(), "card.loan_due",
		{"date": Calendar.date(loan.due_tick)}))
	var repay := _order(p, "LOAN_REPAY")
	assert_not_null(repay)
	session.fixture(func(s: GameState) -> void: s.metrics["treasury"] = 1000000.0)
	repay.pressed.emit()
	await wait_process_frames(2)
	assert_eq(_state().loans, [])
	assert_eq(_value(p, "you_owe"), "0 gold")
	assert_eq(_value(p, "due"), "")


## A house that has nothing to lend greys the order with its refusal.
func test_a_house_with_nothing_to_lend_greys_borrow() -> void:
	var p := await _panel()
	session.fixture(func(s: GameState) -> void: HouseBook.edit_of(s, HOUSE).purse = 0)
	p.show_house(HOUSE)
	await wait_process_frames(1)
	var borrow := _order(p, "LOAN_BORROW")
	assert_true(borrow.disabled)
	assert_ne(borrow.tooltip_text, "")


## One of the house's people in a faction the king can deal with: the page says so and offers
## to buy him away; bought, both are gone.
func test_a_house_in_a_faction_says_so_and_can_be_bought_away() -> void:
	var p := await _panel()
	var data := session.kernel.data
	session.fixture(func(s: GameState) -> void:
		s.metrics["treasury"] = 20000.0
		FactionSystem.found(data, s, "half_brother", "petition", 75, ["char_lord_edgar"])
		s.factions["half_brother"].members["char_lord_edgar"].commitment = 40)
	p.show_house(HOUSE)
	await wait_process_frames(1)
	assert_null(_order(p, "FACTION_SPLIT"), "nothing to deal about before the petition is heard")
	assert_false(_all_words(p).to_lower().contains("the duke's party"))
	session.fixture(func(s: GameState) -> void:
		s.factions["half_brother"].told = "petition"
		s.factions["half_brother"].heard["petition"] = s.tick)
	p.show_house(HOUSE)
	await wait_process_frames(1)
	assert_eq(_value(p, "party"), "The Duke's party: Lord Edgar Harrow")
	var buy := _order(p, "FACTION_SPLIT")
	assert_not_null(buy)
	assert_false(buy.disabled, buy.tooltip_text)
	assert_string_contains(buy.text.to_lower(), "lord edgar")
	buy.pressed.emit()
	await wait_process_frames(2)
	assert_false(_state().factions["half_brother"].members.has("char_lord_edgar"))
	assert_null(_order(p, "FACTION_SPLIT"), "the page drawn again")


## The names of the house's people at court lead to their own pages, and the page itself has no
## order about any one of them; one who has left the court is not among them.
func test_its_people_at_court_lead_to_their_own_pages() -> void:
	var p := await _panel()
	watch_signals(p)
	p.show_house(HOUSE)
	await wait_process_frames(1)
	assert_null(_order(p, "CHARACTER_INVESTIGATE"))
	var links := p.rows().find_children("PersonLink_*", "Button", true, false)
	var kin := _state().characters.keys().filter(func(who: String) -> bool:
		return _state().characters[who].family_name == HOUSE)
	kin.sort()
	assert_eq(links.map(func(b: Node) -> String: return String(b.name).trim_prefix("PersonLink_")), kin,
		"all of them are at court, below the orders")
	var edgar := p.find_child("PersonLink_char_lord_edgar", true, false) as Button
	assert_eq(edgar.text, "Lord Edgar Harrow")
	edgar.pressed.emit()
	assert_signal_emitted_with_parameters(p, "person_requested", ["char_lord_edgar"])
	assert_eq(p.shown_house(), HOUSE, "the house's page stays")
	session.fixture(func(s: GameState) -> void: EventEffects.apply("leave_court:char_lord_edgar:gone", s, session.kernel.data))
	p.show_house(HOUSE)
	await wait_process_frames(1)
	assert_null(p.find_child("PersonLink_char_lord_edgar", true, false))
	session.fixture(func(s: GameState) -> void: s.characters["char_lord_edgar"].hold(true))
	p.show_house(HOUSE)
	await wait_process_frames(1)
	assert_not_null(p.find_child("PersonLink_char_lord_edgar", true, false), "one in the king's cells is, under a heading of its own")
