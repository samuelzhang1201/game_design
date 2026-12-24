extends SessionTest
## A faction's page in the LEFT column (COUNCIL_SYSTEM.md, "Factions"): reached from its
## letter, from a member's house and from their dossier, it says what the king knows and takes
## his orders against it.

const PARTY := "half_brother"
const EDGAR := "char_lord_edgar"
const QUEEN := "char_queen"


func before_each() -> void:
	super()
	session.run(&"start_campaign", [44])
	session.fixture(func(s: GameState) -> void:
		s.metrics["treasury"] = 20000.0
		FactionSystem.found(session.kernel.data, s, PARTY, "petition", 75, [EDGAR, "?" + QUEEN])
		s.factions[PARTY].told = "petition"
		s.factions[PARTY].heard["petition"] = s.tick
		s.factions[PARTY].members[EDGAR].commitment = 45)


func _panel() -> MapDetailPanel:
	var p := MapDetailPanel.create()
	add_child_autofree(p)
	p.ask_enabled = true
	await wait_process_frames(1)
	return p


func _words_of(p: MapDetailPanel) -> String:
	var out := PackedStringArray()
	for c: Control in p.find_children("*", "Control", true, false):
		if c is Label or c is Button:
			out.append(String(c.get("text")))
		out.append(c.tooltip_text)
	return "\n".join(out)


func _order(p: MapDetailPanel, named: String) -> Button:
	return p.actions_box().get_node_or_null(NodePath(named)) as Button


func test_the_page_says_what_the_king_knows() -> void:
	var p := await _panel()
	p.show_faction(PARTY)
	await wait_process_frames(1)
	assert_true(p.has_content())
	assert_eq(p.shown_faction(), PARTY)
	assert_eq(p.title_label().text, "The Duke's party")
	assert_not_null(p.shield().texture, "its leader's arms")
	var said := _words_of(p)
	for want: String in ["Formal Petition", "Duke Tomas Valorin leads it", "Lord Edgar Harrow: could be won back", "stood with it from the first"]:
		assert_string_contains(said, want)
	assert_false(said.contains("Victoria"), "the king does not see the Queen in it")
	assert_false(said.contains("{"), said)
	assert_eq(p.fields().find_children("Item_*", "Label", true, false).size(), 2, "a line for each he sees")
	assert_false(p.preview().visible, "a faction is not a place")


func test_a_faction_the_king_was_not_told_of_shows_nothing() -> void:
	session.fixture(func(s: GameState) -> void: s.factions[PARTY].told = "")
	var p := await _panel()
	p.show_faction(PARTY)
	assert_false(p.has_content())


func test_an_order_from_the_page_draws_it_again() -> void:
	var p := await _panel()
	p.show_faction(PARTY)
	await wait_process_frames(1)
	var buy := _order(p, "FACTION_SPLIT_" + EDGAR)
	assert_not_null(buy)
	assert_false(buy.disabled, buy.tooltip_text)
	buy.pressed.emit()
	await wait_process_frames(2)
	assert_eq(p.shown_faction(), PARTY)
	assert_null(_order(p, "FACTION_SPLIT_" + EDGAR))
	assert_string_contains(_words_of(p), "Lord Edgar Harrow left: bought away for")


func test_another_card_forgets_the_page() -> void:
	var p := await _panel()
	p.show_faction(PARTY)
	p.show_house("Harrow")
	assert_eq([p.shown_faction(), p.shown_house()], ["", "Harrow"])
	p.show_faction(PARTY)
	assert_eq([p.shown_faction(), p.shown_house()], [PARTY, ""])
	p.close_button().pressed.emit()
	assert_eq(p.shown_faction(), "")


func test_the_house_of_a_member_leads_to_it() -> void:
	var p := await _panel()
	p.show_house(session.kernel.state.characters[EDGAR].family_name)
	await wait_process_frames(1)
	var link := p.find_child("FactionLink_party", true, false) as Button
	assert_not_null(link)
	assert_eq(link.text, "The Duke's party: Lord Edgar Harrow", "the faction first: the column cuts the end off")
	var scroll := p.find_child("CardScroll", true, false) as ScrollContainer
	p.size = Vector2(300, 300)
	await wait_process_frames(2)
	scroll.scroll_vertical = 60
	assert_gt(scroll.scroll_vertical, 0)
	link.pressed.emit()
	await wait_process_frames(2)
	assert_eq(p.shown_faction(), PARTY)
	assert_eq(scroll.scroll_vertical, 0, "the page from its top")


func test_the_dossier_of_a_member_leads_to_it() -> void:
	var c: ConversationScene = load("res://scenes/screens/conversation.tscn").instantiate()
	add_child_autofree(c)
	c.start([{"kind": "summary", "portrait_id": "round_table", "speaker": "council"}], TickReport.new())
	await wait_process_frames(2)
	c.dossier.show_speaker({"portrait_id": QUEEN, "speaker": "x"})
	assert_eq(c.get_node("%TiesFactions").get_child_count(), 0, "not of one the king does not see in it")
	c.dossier.show_speaker({"portrait_id": EDGAR, "speaker": "x"})
	var link := c.get_node("%TiesFactions").get_child(0) as Button
	assert_string_contains(link.text, "The Duke's party")
	link.pressed.emit()
	assert_eq(c.detail_panel().shown_faction(), PARTY)


func test_the_letter_opens_it() -> void:
	var id: int = session.fixture(func(s: GameState) -> Variant:
		return MissiveLog.add(session.kernel.data, s, MissiveWriter.faction_stage(session.kernel.data, s, PARTY)))
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	await wait_process_frames(2)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(2)
	r.tools.toggle_missives()
	r.missive_screen().select(id)
	await wait_process_frames(1)
	var opens := r.missive_screen().find_child("ShowOnMap", true, false) as Button
	assert_eq(opens.text.to_lower(), "open the faction's page")
	opens.pressed.emit()
	await wait_process_frames(1)
	assert_false(r.missive_screen().visible)
	assert_eq(r.reign_screen().detail_panel().shown_faction(), PARTY)
	assert_true(r.reign_screen().detail_panel().is_visible_in_tree())
