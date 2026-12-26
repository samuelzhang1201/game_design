extends SessionTest
## The orders on a person's page: to set the Spymaster on them (COUNCIL_SYSTEM.md, "The
## Spymaster's inquiry"), to lock them up, send them away or let them go ("Arrest and exile"): the window over the map (CharacterDossier) and the talk's card in the
## LEFT column (ConversationScene), both filled by
## SpeakerDossier and PersonOrders.

const QUEEN := "char_queen"
const EDGAR := "char_lord_edgar"
const QUILL := "char_spymaster"
const ANSEL := "char_player_ansel_harrow"


func before_each() -> void:
	super()
	session.run(&"start_campaign", [44])
	session.fixture(func(s: GameState) -> void: s.metrics["treasury"] = 20000.0)


func after_each() -> void:
	TranslationServer.set_locale("en")
	super()


func __page_of(who: String) -> CharacterDossier:
	var page: CharacterDossier = load("res://scenes/panels/character_dossier.tscn").instantiate()
	add_child_autofree(page)
	page.show_character(who)
	return page


func __button(page: Control) -> Button:
	return page.get_node("%InquiryButton")


func __note(page: Control) -> String:
	return (page.get_node("%InquiryNote") as Label).text


func test_the_spymaster_is_set_on_a_person_from_their_page() -> void:
	var page := __page_of(QUEEN)
	assert_true(__button(page).is_visible_in_tree())
	assert_string_contains(__button(page).text.to_upper(), "SET THE SPYMASTER ON QUEEN VICTORIA")
	assert_false(__button(page).disabled)
	assert_eq(__note(page), "It costs 15 gold, and the Spymaster writes in 20 days.")
	__button(page).pressed.emit()
	await wait_process_frames(2)
	assert_eq(session.kernel.state.inquiry.who, QUEEN)
	assert_true(__button(page).disabled, "one person at a time")
	assert_string_contains(__note(page), "the Spymaster looks into Queen Victoria, and will write by")
	page.show_character(EDGAR)
	assert_true(__button(page).disabled)
	assert_false(__note(page).contains("Edgar"), "nothing is under way on him")


func test_a_refusal_is_read_under_the_button() -> void:
	session.fixture(func(s: GameState) -> void: s.council.erase("spymaster"))
	var page := __page_of(QUEEN)
	assert_true(__button(page).disabled)
	assert_eq(__note(page), "There is no Spymaster to send. Fill the seat first")
	TranslationServer.set_locale("zh")
	page.reword()
	assert_eq(__note(page), "没有密探总管可派，请先任命一位")
	assert_string_contains(__button(page).text, "命密探总管调查")


func test_the_spymasters_own_page_says_that_nobody_can_look_into_him() -> void:
	var page := __page_of(QUILL)
	assert_true(__button(page).disabled)
	assert_string_contains(__note(page), "is the Spymaster")


## Only whom the Spymaster's people can get near: not the king, a foreigner, or one who has left.
func test_there_is_no_order_about_one_out_of_reach() -> void:
	session.fixture(func(s: GameState) -> void: EventEffects.apply("leave_court:char_chancellor:gone", s, session.kernel.data))
	var page := __page_of(EDGAR)
	for who: String in ["you", "char_king_osric", "char_chancellor"]:
		page.show_character(who)
		assert_false(__button(page).is_visible_in_tree(), who)


## The open page follows the state: the seat falls empty, and the order is refused.
func test_the_open_page_follows_the_state() -> void:
	var page := __page_of(QUEEN)
	assert_false(__button(page).disabled)
	session.fixture(func(s: GameState) -> void: s.council.erase("spymaster"))
	await wait_process_frames(2)
	assert_true(__button(page).disabled)


func test_the_talks_card_holds_the_order_too() -> void:
	var c: ConversationScene = load("res://scenes/screens/conversation.tscn").instantiate()
	add_child_autofree(c)
	c.start([ConversationBeats.OfSummary.new()], TickReport.new())
	await wait_process_frames(2)
	c.dossier.show_speaker(QUEEN, "x")
	c.show_person_card(true)
	await wait_process_frames(2)
	assert_true(__button(c).is_visible_in_tree())
	__button(c).pressed.emit()
	await wait_process_frames(2)
	assert_eq(session.kernel.state.inquiry.who, QUEEN)
	assert_string_contains(__note(c), "will write by")


## The column keeps its width whatever the card says: the talk box beside it is placed by it.
func test_the_orders_fit_the_talks_column() -> void:
	var c: ConversationScene = load("res://scenes/screens/conversation.tscn").instantiate()
	add_child_autofree(c)
	c.start([ConversationBeats.OfSummary.new()], TickReport.new())
	var column := c.get_node("%MinisterPanel") as Control
	for language: String in ["en", "zh"]:
		TranslationServer.set_locale(language)
		for who: String in [ANSEL, QUEEN]:
			c.dossier.show_speaker(who, "x")
			c.show_person_card(true)
			__order_button(c, Punishments.IMPRISON).pressed.emit()
			await wait_process_frames(2)
			assert_true(__order_button(c, Punishments.EXILE).is_visible_in_tree())
			assert_lte(column.get_combined_minimum_size().x, column.offset_right - column.offset_left, "%s, %s" % [who, language])


## The whole way in the game: a name on a house's page opens the person's own.
func test_a_name_on_the_houses_page_opens_the_persons() -> void:
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	await wait_process_frames(2)
	for screen: GameShell.State in [GameShell.State.COURT, GameShell.State.CONVERSATION]:
		r._switch_to(screen)
		if screen == GameShell.State.COURT:
			r.current_screen.enter_court(null)
		await wait_process_frames(2)
		var card := r.reign_screen().detail_panel()
		card.show_house(session.kernel.state.characters[EDGAR].family_name)
		await wait_process_frames(1)
		(card.find_child("PersonLink_" + EDGAR, true, false) as Button).pressed.emit()
		assert_eq(r.battles.dossier.inspected_id, EDGAR)
		assert_true(r.battles.dossier.visible)
		r.battles.dossier.hide()


func __order_button(page: Control, what: String) -> Button:
	return page.get_node(PersonOrders.BUTTONS[what])


func __price(page: Control) -> String:
	return (page.get_node("%RemovalNote") as Label).text


## The price stands under the two orders, and neither is given by one press. In the cell he has the
## way out on his page and nothing else.
func test_a_person_goes_to_a_cell_and_out_of_it_from_their_page() -> void:
	var page := __page_of(ANSEL)
	var kin := Punishments.kin_of(session.kernel.data, session.kernel.state, ANSEL).size()
	assert_eq(__price(page), "A cell costs the crown 3 legitimacy, and exile 4.\n%d of their kin at court will never forgive you." % kin)
	__order_button(page, Punishments.IMPRISON).pressed.emit()
	await wait_process_frames(2)
	assert_false(session.kernel.state.characters[ANSEL].is_held(), "one press asks")
	assert_eq(__order_button(page, Punishments.IMPRISON).text.to_upper(), "PRESS AGAIN: PUT IN A CELL")
	__order_button(page, Punishments.EXILE).pressed.emit()
	assert_eq(__order_button(page, Punishments.IMPRISON).text.to_upper(), "PUT IN A CELL", "the other is asked about now")
	__order_button(page, Punishments.IMPRISON).pressed.emit()
	__order_button(page, Punishments.IMPRISON).pressed.emit()
	await wait_process_frames(2)
	assert_true(Punishments.in_a_cell(session.kernel.state, ANSEL))
	assert_false(__order_button(page, Punishments.IMPRISON).is_visible_in_tree())
	assert_false(__order_button(page, Punishments.EXILE).is_visible_in_tree())
	assert_false(__button(page).is_visible_in_tree(), "the Spymaster need not look for him")
	assert_eq((page.get_node("%OpinionValue") as Label).text, "%+d" % session.kernel.state.characters[ANSEL].opinion)
	assert_eq(__price(page), "You are holding Ser Ansel Harrow. To let them go costs the crown 1 legitimacy.")
	__order_button(page, Punishments.FREE).pressed.emit()
	await wait_process_frames(2)
	assert_true(FactionSystem.at_court(session.kernel.state, ANSEL))
	assert_false(__order_button(page, Punishments.FREE).is_visible_in_tree())


func test_exile_leaves_no_order_on_the_page() -> void:
	var page := __page_of(ANSEL)
	for press in 2:
		__order_button(page, Punishments.EXILE).pressed.emit()
	await wait_process_frames(2)
	assert_false(FactionSystem.at_court(session.kernel.state, ANSEL))
	assert_false((page.get_node("%PersonOrders") as Control).visible)


## A first press is forgotten on somebody else's page.
func test_a_first_press_is_about_one_person() -> void:
	var page := __page_of(ANSEL)
	__order_button(page, Punishments.EXILE).pressed.emit()
	page.show_character(QUILL)
	page.show_character(ANSEL)
	__order_button(page, Punishments.EXILE).pressed.emit()
	await wait_process_frames(2)
	assert_true(FactionSystem.at_court(session.kernel.state, ANSEL))


func test_why_somebody_cannot_be_taken_stands_under_both() -> void:
	var page := __page_of(QUEEN)
	for what: String in Punishments.MODES.slice(1):
		assert_true(__order_button(page, what).disabled, what)
	assert_string_contains(__price(page), "There is unfinished business between you and Queen Victoria")
	page.show_character("you")
	assert_false((page.get_node("%PersonOrders") as Control).visible)


func test_the_price_is_read_in_chinese() -> void:
	var page := __page_of(ANSEL)
	TranslationServer.set_locale("zh")
	page.reword()
	assert_string_contains(__price(page), "正统性减少 3")
	assert_eq(__order_button(page, Punishments.EXILE).text, "流放")
