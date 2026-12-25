extends SessionTest
## The Missive board screen: four credibility columns, a reading
## desk, Show on map.

var _keep_before: Variant
## The window's size before a test: the later suites of the run get it back.
var _size_before: Vector2i


func before_each() -> void:
	_keep_before = session.kernel.data.balance.get("missive_keep_per_column")
	_size_before = get_tree().root.size


func after_each() -> void:
	get_tree().root.size = _size_before
	if _keep_before != null:
		session.kernel.data.balance["missive_keep_per_column"] = _keep_before


func _root() -> GameRoot:
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	return r


func _letter(column: String) -> int:
	return session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st, Missive.new("spy", column, 3,
		MapTarget.point(Vector2(500, 300)), "A letter",
		[Missive.Span.new("people", "People", 2800, 3200)])))


func _enter(r: GameRoot) -> void:
	await wait_process_frames(2)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(2)


func test_the_tab_opens_the_board_with_its_letters() -> void:
	session.run(&"start_campaign", [42])
	_letter("credible")
	_letter("rumour")
	var r := _root()
	await _enter(r)
	r.bottom_bar().button("MISSIVE").pressed.emit()
	await wait_process_frames(1)
	var ms := r.missive_screen()
	assert_true(ms.visible)
	assert_eq(ms.notes_in("credible"), 1)
	assert_eq(ms.notes_in("rumour"), 1)
	assert_eq(ms.notes_in("truth"), 0)


## The board's frame clears the court screen's own two-line TopBar: a fixed
## 48 px top margin is shorter and covers the lower half of the purse row.
func test_the_frame_sits_below_the_top_bar() -> void:
	session.run(&"start_campaign", [42])
	var r := _root()
	await _enter(r)
	r.tools.toggle_missives()
	await wait_process_frames(1)
	var top_bar_bottom: float = r.current_screen.top_bar().get_global_rect().end.y
	var frame_top: float = r.missive_screen().find_child("Frame", true, false).get_global_rect().position.y
	assert_gte(frame_top, top_bar_bottom,
		"the board's frame (%d) clears the top bar's bottom edge (%d)" % [frame_top, top_bar_bottom])


## At 1280x720 the desk's right edge (and CLOSE)
## must not run past the window. With all installed
## art (the frame's texture margin, the content inset, four plaques' own
## texture-margin floor, a note's unbreakable date, the letter's inset) the
## Frame's combined minimum width must still fit inside its own offsets —
## nothing may push it wider than the design viewport.
func test_the_frame_fits_inside_the_viewport_with_all_art_installed() -> void:
	session.run(&"start_campaign", [42])
	# the real steward's report (five facts, unbreakable names like "Tax,
	# all your provinces") is the widest letter.
	var id: int = session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st, MonthLetters.steward(session.kernel.data, st, 3)))
	_letter("credible")
	_letter("consult")
	_letter("rumour")
	var r := _root()
	await _enter(r)
	get_tree().root.size = Vector2i(1280, 720)
	await wait_process_frames(2)
	r.tools.toggle_missives()
	await wait_process_frames(1)
	r.missive_screen().select(id)
	await wait_process_frames(2)
	var frame := r.missive_screen().get_node("%Frame") as Control
	var viewport := r.get_viewport_rect().size
	var rect := frame.get_global_rect()
	assert_true(rect.position.x >= -0.5,
		"the frame's left edge (%.1f) is inside the viewport" % rect.position.x)
	assert_true(rect.end.x <= viewport.x + 0.5,
		"the frame's right edge (%.1f) fits inside the %d-wide viewport" % [rect.end.x, int(viewport.x)])
	assert_true(rect.end.y <= viewport.y + 0.5,
		"the frame's bottom edge (%.1f) fits inside the %d-tall viewport" % [rect.end.y, int(viewport.y)])


## The marshal's monthly report has a line a town and one a regiment in the field, more than
## the desk's height: the desk scrolls its facts, so the frame stays inside
## the window and Show on map stays in reach.
func test_a_long_marshal_report_scrolls_inside_the_desk() -> void:
	session.run(&"start_campaign", [42])
	var rows: Array = session.fixture(func(st: GameState) -> Variant: return SupplyLines.settle_month(session.kernel.data, st))
	var id: int = session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st, MonthLetters.marshal(session.kernel.data, st, 3, rows)))
	var r := _root()
	await _enter(r)
	get_tree().root.size = Vector2i(1280, 720)
	await wait_process_frames(2)
	r.tools.toggle_missives()
	await wait_process_frames(1)
	var ms := r.missive_screen()
	ms.select(id)
	await wait_process_frames(2)
	assert_gt(ms.get_node("%LetterFacts").get_child_count(), 8, "a line a town")
	var viewport := r.get_viewport_rect().size
	var frame := ms.get_node("%Frame") as Control
	assert_true(frame.get_global_rect().end.y <= viewport.y + 0.5,
		"the frame's bottom (%.1f) fits the %d-tall window" % [frame.get_global_rect().end.y, int(viewport.y)])
	var button := ms.get_node("%ShowOnMap") as Control
	assert_true(button.get_global_rect().end.y <= viewport.y + 0.5, "Show on map stays on screen")
	var scroll := ms.find_child("FactsScroll", true, false) as ScrollContainer
	assert_true(scroll.is_ancestor_of(ms.get_node("%LetterFacts")), "the facts scroll")
	assert_gt((ms.get_node("%LetterFacts") as Control).size.y, scroll.size.y, "for there are more than fit")


## Plaques on one line: a plaque that wrapped ("WORTH CONSULTING" breaking
## INSIDE a word) would spill below its own box, and the four plaques (and the
## hints under them) would sit at different heights. Every plaque must read on
## ONE line, at both the
## default design size and the smallest supported window.
func test_every_plaque_reads_on_one_line_and_all_are_the_same_height() -> void:
	session.run(&"start_campaign", [42])
	var r := _root()
	await _enter(r)
	for shape in [Vector2i(1280, 720), Vector2i(1512, 982)]:
		get_tree().root.size = shape
		await wait_process_frames(2)
		r.tools.toggle_missives()
		await wait_process_frames(1)
		var ms := r.missive_screen()
		var heights: Array[float] = []
		for col: String in MissiveScreen.HEADERS:
			var plaque := ms.get_node("%" + col.capitalize() + "Plaque") as Label
			assert_eq(plaque.get_line_count(), 1,
				"%s reads on one line at %s (%s)" % [col, shape, plaque.text])
			heights.append(plaque.size.y)
		for h in heights:
			assert_almost_eq(h, heights[0], 0.5,
				"every plaque is the same height at %s (%s)" % [shape, heights])
		var frame := ms.get_node("%Frame") as Control
		var viewport := r.get_viewport_rect().size
		var rect := frame.get_global_rect()
		assert_true(rect.end.x <= viewport.x + 0.5,
			"the frame still fits the %s viewport (right edge %.1f)" % [shape, rect.end.x])
		r.tools.toggle_missives()
		await wait_process_frames(1)


## The tab counts letters not yet SEEN — showing the board
## sees them all (each note keeps its own unread gold edge until selected),
## and a letter landing while the board is open is seen at once.
func test_showing_the_board_sees_the_letters_and_selecting_reads_one() -> void:
	session.run(&"start_campaign", [42])
	var id := _letter("credible")
	var r := _root()
	await _enter(r)
	r.tools.refresh_missive_badge()
	assert_eq(r.bottom_bar().badge("MISSIVE"), MissiveLog.unseen(session.kernel.state))
	assert_gt(r.bottom_bar().badge("MISSIVE"), 0)
	r.tools.toggle_missives()
	assert_eq(r.bottom_bar().badge("MISSIVE"), 0, "the board shown: every letter seen")
	assert_eq(r.bottom_bar().button("MISSIVE").text, "MISSIVE", "no count at none")
	assert_false(bool(MissiveLog.find(session.kernel.state, id).opened), "seen is not read")
	var more := _letter("credible")
	r.tools.refresh_missive_badge()
	assert_eq(r.bottom_bar().badge("MISSIVE"), 0, "a letter landing on the open board is seen")
	assert_false(bool(MissiveLog.find(session.kernel.state, more).opened))
	r.missive_screen().select(id)
	assert_true(bool(MissiveLog.find(session.kernel.state, id).opened))
	r.tools.toggle_missives()
	_letter("rumour")
	r.tools.refresh_missive_badge()
	assert_eq(r.bottom_bar().badge("MISSIVE"), 1, "the board shut: a new letter counts")
	assert_string_contains(r.missive_screen().desk_text(), "2,800–3,200")


func test_show_on_map_closes_the_board() -> void:
	session.run(&"start_campaign", [42])
	var id := _letter("credible")
	var r := _root()
	await _enter(r)
	r.tools.toggle_missives()
	var ms := r.missive_screen()
	ms.select(id)
	watch_signals(ms)
	ms.show_on_map_button().pressed.emit()
	assert_signal_emitted(ms, "show_requested")
	await wait_process_frames(1)
	assert_false(ms.visible)


func test_a_capped_away_letter_empties_the_desk() -> void:
	session.run(&"start_campaign", [42])
	session.kernel.data.balance["missive_keep_per_column"] = 1.0
	var id := _letter("credible")
	var r := _root()
	await _enter(r)
	r.tools.toggle_missives()
	var ms := r.missive_screen()
	ms.select(id)
	_letter("credible")
	ms.refresh()
	assert_eq(ms.selected(), -1)
	assert_string_contains(ms.desk_text(), "Choose a letter")


## The letter on the desk must not look like any other read note, nor a
## note's date break as "Spring 30, Year / 1".
func test_the_selected_note_stands_out_and_its_date_never_breaks() -> void:
	session.run(&"start_campaign", [42])
	var a := _letter("credible")
	var b := _letter("credible")
	var r := _root()
	await _enter(r)
	r.tools.toggle_missives()
	var ms := r.missive_screen()
	ms.select(a)
	session.fixture(func(st: GameState) -> void: MissiveLog.mark_read(st, b))
	ms.refresh()
	var picked := ms.find_child("Note%d" % a, true, false) as Button
	var other := ms.find_child("Note%d" % b, true, false) as Button
	var ps := picked.get_theme_stylebox("normal")
	var os := other.get_theme_stylebox("normal")
	# with note art installed every note is an aged slip:
	# the one on the desk wears the gold-ruled slip, the rest the ink-ruled one
	assert_true(ps is ScaledNineSlice and os is ScaledNineSlice, "both are slips")
	assert_ne((ps as ScaledNineSlice).texture, (os as ScaledNineSlice).texture,
		"the note on the desk is ruled in gold")
	var date := Words.text(null, null, Calendar.date_of_day(3))
	assert_string_contains(picked.text, date.replace(" ", "\u00a0"), "the date is one unbreakable unit")
	# ...and a long one still fits a column's note (at the body's 18 px the
	# date would overflow and be clipped)
	await wait_process_frames(2)
	var font := picked.get_theme_font("font")
	var px := picked.get_theme_font_size("font_size")
	var room := picked.size.x - ps.content_margin_left - ps.content_margin_right
	var widest := font.get_string_size("Autumn 90, Year 60", HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	assert_lt(widest, room, "the longest date fits a note (%d of %d px)" % [widest, room])


## An open board takes a letter in as it lands — the
## clock can run with the board up.
func test_an_open_board_takes_in_a_letter_as_it_lands() -> void:
	session.run(&"start_campaign", [42])
	var keep_fly: Variant = session.kernel.data.balance.get("missive_fly_s")
	session.kernel.data.balance["missive_fly_s"] = 0.05
	var r := _root()
	await _enter(r)
	r.tools.toggle_missives()
	await wait_process_frames(1)
	var ms := r.missive_screen()
	assert_true(ms.visible)
	var id: int = session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st, Missive.new("receipt", "credible", 3,
		MapTarget.regiment("x").placed(Vector2(500, 300)), "Receipt — X", [])))
	r.reports.on_new_missives([id])
	await wait_until(func() -> bool: return ms.find_child("Note%d" % id, true, false) != null, 2.0)
	session.kernel.data.balance["missive_fly_s"] = keep_fly
	assert_not_null(ms.find_child("Note%d" % id, true, false), "the landed letter is on the open board")


## Reading a letter is a state change, so it goes
## through the session (session.mark_missive_read), never by the screen writing
## session.kernel.state itself.
func test_reading_a_letter_goes_through_game() -> void:
	session.run(&"start_campaign", [42])
	var id := _letter("credible")
	var r := _root()
	await _enter(r)
	r.tools.toggle_missives()
	r.missive_screen().select(id)
	assert_true(bool(MissiveLog.find(session.kernel.state, id).opened), "the kernel's mark_missive_read ran")


## The board and the spy's report FLOAT, so they are windows, titled in the title face; once plaque
## art is installed it nine-slices over the plaque's rule; an empty column
## is simply empty.
func test_the_board_and_the_report_wear_mains_window_look() -> void:
	session.run(&"start_campaign", [42])
	var ms: MissiveScreen = load("res://scenes/screens/missive_screen.tscn").instantiate()
	var rp: MissiveReportPopup = load("res://scenes/panels/missive_report_popup.tscn").instantiate()
	add_child_autofree(ms)
	add_child_autofree(rp)
	await wait_process_frames(1)
	var title_font := UiPalette.role_font("title")
	assert_eq(ms.get_node("%Title").get_theme_font("font"), title_font, "the board's title is a title")
	assert_eq(rp.get_node("%ReportTitle").get_theme_font("font"), title_font, "the report's title is a title")
	assert_true((ms.get_node("%TruthPlaque") as Label).get_theme_stylebox("normal") is ScaledNineSlice,
		"the plaque is its carved art")
	ms.refresh()
	assert_eq(ms.get_node("%ConsultNotes").get_child_count(), 0, "no description under an empty column")


## The desk is cream parchment and the notes aged slips, so their words are
## the letter's dark ink (missive_ink): the theme's MissiveLetter*,
## MissiveFact and MissiveNote kinds. _fill_desk makes the fact labels every
## call, so a second fill must ink its fresh labels too.
func test_the_desk_and_the_notes_write_in_the_letters_ink() -> void:
	session.run(&"start_campaign", [42])
	var id := _letter("credible")
	var ms: MissiveScreen = load("res://scenes/screens/missive_screen.tscn").instantiate()
	add_child_autofree(ms)
	ms.select(id)
	var ink := MapPalette.named(session.kernel.data, "missive_ink")
	assert_eq(ms.get_node("%LetterTitle").get_theme_color("font_color"), ink, "the title")
	assert_eq(ms.get_node("%LetterMeta").get_theme_color("font_color"), ink,
		"the meta line in the letter's own ink (2026-09-30: the paler grey read out of place)")
	var fact := ms.get_node("%LetterFacts").get_child(0) as Label
	assert_eq(fact.get_theme_color("font_color"), ink, "a fact, freshly created by _fill_desk")
	ms.select(-1)
	ms.select(id)
	var fact2 := ms.get_node("%LetterFacts").get_child(0) as Label
	assert_ne(fact2, fact, "a fresh label from the second fill, not the first's")
	assert_eq(fact2.get_theme_color("font_color"), ink, "still inked after a second fill")
	var note := ms.find_child("Note%d" % id, true, false) as Button
	assert_eq(note.get_theme_color("font_color"), ink, "the note on the desk is a slip in the same ink")
	var lit := note.get_theme_stylebox("normal") as ScaledNineSlice
	assert_eq(lit, MissiveScreen.NOTE_LIT, "the gold-ruled slip")


func test_a_receipt_on_the_desk_wears_the_delivered_painting() -> void:
	session.run(&"start_campaign", [42])
	var subj := MapTarget.point(Vector2(500, 300))
	var receipt: int = session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st,
		Missive.new("receipt", "credible", 3, subj, "Receipt", [])))
	var monthly: int = session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st,
		Missive.new("monthly", "truth", 3, subj, "Steward's report", [])))
	var r := _root()
	await _enter(r)
	r.tools.toggle_missives()
	await wait_process_frames(1)
	var ms := r.missive_screen()
	ms.select(receipt)
	assert_true(ms.desk_painting().visible, "a receipt shows the rider at the camp")
	assert_true(ms.desk_painting().clip_contents, "a covered painting never spills out of its box")
	ms.select(monthly)
	assert_false(ms.desk_painting().visible, "other letters show none")


## The desk painting's box follows its OWN (flexible, per-screen-width) width
## at ui_missive_desk_painting_aspect: a fixed height would be far wider and
## shallower than delivered.png's 5:4, and the cover-crop would cut the mounted
## courier's head off.
func test_the_desk_paintings_height_follows_its_width_at_the_aspect_key() -> void:
	session.run(&"start_campaign", [42])
	var subj := MapTarget.point(Vector2(500, 300))
	var receipt: int = session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st,
		Missive.new("receipt", "credible", 3, subj, "Receipt", [])))
	var r := _root()
	await _enter(r)
	r.tools.toggle_missives()
	await wait_process_frames(1)
	var ms := r.missive_screen()
	ms.select(receipt)
	await wait_process_frames(3)
	var painting := ms.desk_painting()
	assert_true(painting.visible, "the receipt shows its painting")
	var aspect := session.kernel.data.bal("ui_missive_desk_painting_aspect")
	assert_almost_eq(painting.size.y, painting.size.x / aspect, 1.0,
		"the box's height (%.1f) follows its own width (%.1f) at the aspect key (%.2f)" %
			[painting.size.y, painting.size.x, aspect])


## On an ultrawide screen the desk is wide and no higher: the painting stops at its share of the
## desk, whole, and the letter's lines keep room under it.
func test_the_desk_painting_leaves_the_letter_its_room_on_an_ultrawide_screen() -> void:
	get_tree().root.size = Vector2i(3440, 1440)
	session.run(&"start_campaign", [42])
	var subj := MapTarget.point(Vector2(500, 300))
	var receipt: int = session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st,
		Missive.new("receipt", "credible", 3, subj, "Receipt", [])))
	var r := _root()
	await _enter(r)
	r.tools.toggle_missives()
	var ms := r.missive_screen()
	ms.select(receipt)
	await wait_process_frames(4)
	var painting := ms.desk_painting()
	var desk := (painting.get_parent() as Control).size.y
	assert_lte(painting.size.y, desk * session.kernel.data.bal("ui_missive_desk_painting_share") + 1.0)
	assert_eq(painting.stretch_mode, TextureRect.STRETCH_KEEP_ASPECT_CENTERED, "no rider loses his head to the crop")
	assert_gt((ms.find_child("FactsScroll", true, false) as Control).size.y, 60.0, "the letter can be read")


## An audit letter is about the LEDGER's books,
## not a place — its button opens the LEDGER on a lens that draws the flow.
func test_an_audit_letter_opens_the_ledger() -> void:
	session.run(&"start_campaign", [42])
	var id: int = session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st, Missive.new("audit", "credible", 3,
		MapTarget.ledger("supply_line"), "Audit — The supply lines",
		[Missive.Exact.new("total", "In all, this month", 5)])))
	var r := _root()
	await _enter(r)
	r.tools.toggle_missives()
	var ms := r.missive_screen()
	ms.select(id)
	assert_eq(ms.show_on_map_button().text, "Open the LEDGER")
	ms.show_on_map_button().pressed.emit()
	await wait_process_frames(1)
	assert_false(ms.visible)
	assert_true(r.ledger_screen().visible, "the LEDGER opened")
	assert_eq(r.ledger_screen().lens(), "war", "on the first lens that draws the supply lines")
	r.ledger_screen().close()
	ms.select(_letter("credible"))
	assert_eq(ms.show_on_map_button().text, "Show on map", "a letter about a place keeps its words")


## A letter's orders (MissiveLog `actions`) are buttons on the desk: each
## validated against the live state, a refused one grey with its refusal as
## its tooltip; a press goes through the session to the kernel and the desk is
## drawn again.
func test_the_bonds_page_on_the_desk_follows_the_realm() -> void:
	session.run(&"start_campaign", [42])
	session.fixture(func(st: GameState) -> void: Bond.write(session.kernel.data, st, ["c0_br_ending"]))
	var r := _root()
	await _enter(r)
	r.tools.toggle_missives()
	var ms := r.missive_screen()
	ms.select(Bond.standing(session.kernel.state).id)
	session.fixture(func(st: GameState) -> void: st.metrics["treasury"] = 9200.0)
	await wait_process_frames(1)
	assert_string_contains(ms.desk_text(), "4,300 short")
	session.fixture(func(st: GameState) -> void: st.metrics["treasury"] = 13400.0)
	await wait_process_frames(1)
	assert_string_contains(ms.desk_text(), "100 short")
	for figure: String in ["Crown gold", "Civil goods", "Unrest", "Contentment"]:
		assert_string_contains(ms.desk_text(), figure)


func test_the_page_of_a_standing_bond_hangs_first_under_newer_letters() -> void:
	session.run(&"start_campaign", [42])
	session.fixture(func(st: GameState) -> void: Bond.write(session.kernel.data, st, ["c0_br_ending"]))
	var page := Bond.standing(session.kernel.state).id
	var older := _letter("truth")
	var newer := _letter("truth")
	var r := _root()
	await _enter(r)
	r.tools.toggle_missives()
	var notes := r.missive_screen().find_child("TruthNotes", true, false).get_children()
	assert_eq(notes.map(func(n: Node) -> String: return String(n.name)).slice(0, 3),
		["Note%d" % page, "Note%d" % newer, "Note%d" % older])


func test_a_letters_orders_go_through_the_session() -> void:
	session.run(&"start_campaign", [44])
	var data := session.kernel.data
	var id: int = session.fixture(func(st: GameState) -> Variant:
		var m := Missive.new("rumour", "rumour", 3, MapTarget.point(Vector2(500, 300)),
			"Riders", [], [
				OrderOffer.make("HOUSE_SUMMON", {"house": "Harrow"}, Msg.make("letter.order.summon", {"house": "Harrow"})),
				OrderOffer.make("DUES_PRESS", {"house": "Harrow"}, Msg.make("card.order.dues_press"))])
		return MissiveLog.add(data, st, m))
	var r := _root()
	await _enter(r)
	r.tools.toggle_missives()
	var ms := r.missive_screen()
	(ms.find_child("Note%d" % id, true, false) as Button).pressed.emit()
	await wait_process_frames(1)
	var summon := ms.find_child("LetterOrder_0", true, false) as Button
	var press := ms.find_child("LetterOrder_1", true, false) as Button
	assert_not_null(summon)
	assert_not_null(press)
	assert_eq(summon.text, UiPalette.command_label(Words.say(data, null, "letter.order.summon", {"house": "Harrow"})))
	assert_false(summon.disabled)
	assert_true(press.disabled, "Harrow owes nothing")
	assert_eq(press.tooltip_text, Words.say(data, null, "order.refused.nothing_owed", {"house": "Harrow"}))
	summon.pressed.emit()
	await wait_process_frames(3)
	assert_not_null(session.kernel.state.houses["Harrow"].summons, "the kernel sent the summons")
	summon = ms.find_child("LetterOrder_0", true, false) as Button
	assert_true(summon.disabled, "drawn again: one summons at a time")
	assert_ne(summon.tooltip_text, "")
	assert_false("SUMMON" in ms.desk_text(), "an order is not one of the letter's facts")


## An order the kernel refuses when it is given, since the letter was drawn
## before what refuses it, says why under the orders, as a card does; the next
## letter starts without it.
func test_a_letters_refused_order_says_why() -> void:
	session.run(&"start_campaign", [44])
	var data := session.kernel.data
	var ids: Array = []
	for i in 2:
		ids.append(session.fixture(func(st: GameState) -> Variant:
			HouseBook.edit_of(st, "Harrow").unpaid = 90
			return MissiveLog.add(data, st, Missive.new("rumour", "rumour", 3,
				MapTarget.point(Vector2(500, 300)), "Riders", [],
				[OrderOffer.make("DUES_PRESS", {"house": "Harrow"}, Msg.make("card.order.dues_press"))]))))
	var r := _root()
	await _enter(r)
	r.tools.toggle_missives()
	var ms := r.missive_screen()
	ms.select(int(ids[0]))
	await wait_process_frames(1)
	var hint := ms.find_child("LetterHint", true, false) as Label
	assert_not_null(hint)
	assert_false(hint.visible, "nothing refused yet")
	var press := ms.find_child("LetterOrder_0", true, false) as Button
	assert_false(press.disabled)
	session.fixture(func(st: GameState) -> void: HouseBook.edit_of(st, "Harrow").unpaid = 0)
	press.pressed.emit()
	await wait_process_frames(3)
	assert_true(hint.visible)
	assert_eq(hint.text, Words.say(data, null, "order.refused.nothing_owed", {"house": "Harrow"}))
	assert_true((ms.find_child("LetterOrder_0", true, false) as Button).disabled, "and the desk is drawn again")
	ms.select(int(ids[1]))
	await wait_process_frames(1)
	assert_false(hint.visible, "the refusal was the other letter's")


## A letter about a faction offers the king's orders against it as they stand when it is read.
func test_a_factions_letter_offers_the_orders_against_it() -> void:
	session.run(&"start_campaign", [44])
	var data := session.kernel.data
	var id: int = session.fixture(func(st: GameState) -> Variant:
		st.metrics["treasury"] = 20000.0
		FactionSystem.found(data, st, "half_brother", "petition", 75, ["char_lord_edgar"])
		return MissiveLog.add(data, st, MissiveWriter.faction_stage(data, st, "half_brother")))
	var r := _root()
	await _enter(r)
	r.tools.toggle_missives()
	var ms := r.missive_screen()
	ms.select(id)
	await wait_process_frames(1)
	assert_null(ms.find_child("LetterOrder_0", true, false), "the petition is not heard")
	session.fixture(func(st: GameState) -> void: st.factions["half_brother"].heard["petition"] = st.tick)
	ms.refresh()
	await wait_process_frames(1)
	var gives := ms.find_child("LetterOrder_0", true, false) as Button
	assert_not_null(gives)
	assert_string_contains(gives.text.to_lower(), "give them all they ask")
	for i in 3:
		assert_false((ms.find_child("LetterOrder_%d" % i, true, false) as Button).text.contains("{"), "each says whom and what")
	var fact := ms.find_child("LetterFacts", true, false).get_child(0) as Label
	var sight := (ms.find_child("FactsScroll", true, false) as Control).get_global_rect()
	assert_true(sight.encloses(fact.get_global_rect()), "the orders leave the letter itself in sight: %s in %s" % [fact.get_global_rect(), sight])
	assert_false(gives.disabled, gives.tooltip_text)
	gives.pressed.emit()
	await wait_process_frames(3)
	assert_eq(LawSystem.decreed(data, session.kernel.state, "tax_rate"), "3")


## A letter that goes on below the desk's foot says so: its last line in sight fades into the
## parchment until the end is reached. A letter that fits has no fade.
func test_a_letter_that_goes_on_fades_at_the_desks_foot() -> void:
	session.run(&"start_campaign", [44])
	var facts: Array[Missive.Fact] = []
	for i in 30:
		facts.append(Missive.Exact.new("n%d" % i, "Men", i))
	var long: int = session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st,
		Missive.new("spy", "truth", 3, MapTarget.point(Vector2(500, 300)), "A long letter", facts)))
	var short := _letter("credible")
	var r := _root()
	await _enter(r)
	r.tools.toggle_missives()
	var ms := r.missive_screen()
	var scroll := ms.find_child("FactsScroll", true, false) as ScrollContainer
	var fade := ms.find_child("ScrollFade", true, false) as ScrollFade
	assert_not_null(fade)
	ms.select(short)
	await wait_process_frames(3)
	assert_false(fade.visible, "all of it is in sight")
	ms.select(long)
	await wait_process_frames(3)
	assert_true(fade.visible, "more lies below")
	assert_almost_eq(fade.get_global_rect().end.y, scroll.get_global_rect().end.y, 0.5, "at the scroll's foot")
	assert_almost_eq(fade.size.x, scroll.size.x, 0.5, "over its whole width")
	assert_ne(UiPalette.card_ground(fade), UiPalette.PANEL_BG, "into the parchment, not the leather")
	scroll.scroll_vertical = 100000
	await wait_process_frames(2)
	assert_false(fade.visible, "the end is in sight")
