extends SessionTest
## THE WAR TABLE: the main screens laid out as objects
## on an oak table. These hold the pieces that carry meaning — the switch, the
## paper ink, the bookmark colours as data, the report that ends above
## the bottom bar, the seal as the one primary action — not the look,
## which the snapshots judge.

func _root() -> GameRoot:
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	return r

func _court(r: GameRoot) -> CourtScreen:
	session.run(&"start_campaign", [42])
	session.run(&"next_tick")
	if not session.kernel.state.pending_event.is_empty():
		session.run(&"apply_event_choice", [String(session.kernel.state.pending_event["choices"][0]["choice_id"])])
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	return r.current_screen as CourtScreen

func test_the_tables_palette_loads() -> void:
	for key in ["ink", "ink_muted", "rubric", "paper", "brass_mid", "wax_mid", "board"]:
		assert_true(session.kernel.data.ui_table_palette.has(key), "ui_table_palette.csv has " + key)

func test_paper_takes_dark_ink_that_reads_on_it() -> void:
	var ink := UiPalette.ink("soft")
	assert_eq(ink, UiPalette.table_color("ink"))
	var paper := UiPalette.table_color("paper")
	assert_gt(paper.get_luminance() - ink.get_luminance(), 0.45, "dark ink on pale paper")
	assert_eq(UiPalette.ink("rubric"), UiPalette.table_color("rubric"))

func test_every_tab_hangs_a_bookmark_in_its_groups_colour() -> void:
	var bar: BottomBar = load("res://scenes/hud/bottom_bar.tscn").instantiate()
	add_child_autofree(bar)
	var colour := func(tab: String) -> Color:
		var style := bar.button(tab).get_theme_stylebox("normal")
		assert_true(style is RibbonStyle, tab + " wears a ribbon")
		return (style as RibbonStyle).color
	for tab: String in BottomBar.TABS:
		colour.call(tab)
	# the lenses share one colour, and it is not a screen's
	var lens: Color = colour.call("HEIGHTS")
	for tab: String in BottomBar.MAP_TABS:
		assert_eq(colour.call(tab), lens)
	assert_ne(colour.call("WAR ROOM"), lens)
	# WAR ROOM and LEDGER red at the right end, MISSIVE and
	# RELIGION purple
	assert_eq(colour.call("WAR ROOM"), colour.call("LEDGER"))
	assert_eq(colour.call("MISSIVE"), colour.call("RELIGION"))
	assert_ne(colour.call("WAR ROOM"), colour.call("MISSIVE"))
	var red: Color = colour.call("LEDGER")
	assert_gt(red.r, red.b, "the war tabs are red")
	var purple: Color = colour.call("MISSIVE")
	assert_gt(purple.b, purple.g, "the letters' tabs are purple")
	assert_eq(BottomBar.TABS.slice(-2), ["WAR ROOM", "LEDGER"], "WAR ROOM and LEDGER close the row")

func test_the_report_ends_above_the_bookmarks_and_scrolls() -> void:
	var r := _root()
	var court := _court(r)
	await wait_process_frames(3)
	var column: Control = court.get_node("%LogPanel")
	# the bookmarks hang from under the map sheet, right of the column: the
	# column runs down past their tops but never over one
	for tab: String in BottomBar.TABS:
		var b := r.bottom_bar().button(tab)
		if b != null and b.visible:
			assert_false(column.get_global_rect().intersects(b.get_global_rect()),
				"the left column never runs over the %s bookmark (it did, 2026-10-01)" % tab)
	var scroll: ScrollContainer = court.dashboard().find_child("Scroll", true, false)
	assert_not_null(scroll, "the realm's card scrolls inside the column")

func test_the_map_is_a_sheet_and_the_column_a_report() -> void:
	var r := _root()
	var court := _court(r)
	await wait_process_frames(2)
	assert_true(court.map_panel().get_theme_stylebox("panel") is PaperStyle, "the map lies on a vellum sheet")
	var report := court.get_node("%LogPanel").get_theme_stylebox("panel") as PaperStyle
	assert_not_null(report, "the left column is paper")
	assert_true(report.pin, "pinned at its head")
	assert_true(court.get_node_or_null("%Table") is WarTableBackdrop, "the oak table lies under the panels (scenes/screens/court.tscn)")

func test_the_council_is_a_wax_seal_and_still_the_order() -> void:
	var r := _root()
	var court := _court(r)
	await wait_process_frames(2)
	var seal := court.council_handle()
	assert_true(seal is WaxSeal, "ENTER THE COUNCIL is the council's seal")
	assert_ne(seal.text, "", "its text stays the order")

func test_tally_marks_count_whole_tens() -> void:
	var chart := BarChart.new()
	add_child_autofree(chart)
	chart.named = true
	chart.tally = true
	chart.size = Vector2(220, 60)
	chart.set_rows([{"label": "Legitimacy", "value": 49.0, "text": "49"},
		{"label": "Church", "value": 50.0, "text": "50"}], 100.0)
	assert_eq(BarChart.tally_marks(49.0, 10.0), 4, "49 is four strokes")
	assert_eq(BarChart.tally_marks(50.0, 10.0), 5, "50 is a gate")
	assert_eq(BarChart.tally_marks(0.0, 10.0), 0)

func test_the_seal_shows_who_waits_until_the_council_is_entered() -> void:
	var r := _root()
	var court := _court(r)
	await wait_process_frames(2)
	var seal := court.council_handle() as WaxSeal
	session.heard_tick = -1
	session.heard_all = false
	session.heard_ids = []
	# the opening months are calm: give two ministers a matter — the church
	# and the army below their concern marks — and turn the month
	session.fixture(func(s: GameState) -> void: s.metrics["church_opinion"] = session.kernel.data.bal("concern_church_low") - 5.0)
	session.fixture(func(s: GameState) -> void: s.metrics["army_quality"] = session.kernel.data.bal("concern_army_low") - 5.0)
	session.run(&"next_tick")
	if not session.kernel.state.pending_event.is_empty():
		session.run(&"apply_event_choice", [String(session.kernel.state.pending_event["choices"][0]["choice_id"])])
	var waiting := ConversationBeats.waiting(session.kernel.current_report, session.kernel.state, session.kernel.data)
	gut.p("waiting at tick %d: %s" % [session.kernel.state.tick, waiting])
	assert_false(waiting.is_empty(), "some month brings a minister with a matter")
	seal.refresh()
	assert_eq(seal.waiting_ids(), waiting, "the seal's miniatures are this month's speakers")
	for id in waiting:
		assert_true(session.kernel.state.characters.has(id), "each a living minister")
	seal.pressed.emit()
	seal.refresh()
	assert_eq(seal.waiting_ids().size(), 0, "entering the council hears them")

## The whole council stands in a row by the
## seal in seat order, each miniature naming its councillor; the order is the
## seal's tooltip, not words under it.
func test_the_council_stands_in_a_row_by_the_seal() -> void:
	var r := _root()
	var court := _court(r)
	await wait_process_frames(2)
	var seal := court.council_handle() as WaxSeal
	seal.refresh()
	var seated: Array[String] = []
	for seat: String in session.kernel.state.council:
		var id := String(session.kernel.state.council[seat])
		if id != "" and not id in seated:
			seated.append(id)
	assert_eq(seal.council_ids(), seated, "every sitting councillor, in seat order")
	assert_null(seal.get_node_or_null("Tag"), "no words under the seal")
	assert_string_contains(seal.tooltip_text, "Enter the Council")
	var cs := seal.mini_centres()
	assert_eq(cs.size(), seated.size())
	for i in range(1, cs.size()):
		assert_almost_eq(cs[i].y, cs[0].y, 0.01, "one row")
		assert_lt(cs[i].x, cs[i - 1].x, "running leftward from the seal")
	assert_eq(seal.councillor_at(cs[0]), seated[0])
	var tip := seal._get_tooltip(cs[0])
	assert_string_contains(tip, session.kernel.state.characters[seated[0]].display_name)
	assert_eq(seal.councillor_at(Vector2(seal.size.x - seal.seal_px * 0.5, seal.seal_px * 0.5)), "",
		"the seal itself is no councillor")

## A click on a councillor's miniature opens an audience
## with them alone; waving them on returns to the court.
func test_a_councillor_miniature_opens_an_audience() -> void:
	var r := _root()
	var court := _court(r)
	await wait_process_frames(2)
	var seal := court.council_handle() as WaxSeal
	seal.refresh()
	var id: String = seal.council_ids()[1]
	seal.councillor_chosen.emit(id)
	await wait_process_frames(2)
	var stage := r.current_screen as ConversationScene
	assert_not_null(stage, "the conversation stage opens")
	assert_eq(String(stage.current_beat().get("portrait_id", "")), id, "they speak")
	assert_has(LocationSystem.occupants(session.kernel.data, session.kernel.state, session.kernel.state.current_location), id,
		"the player stands where they are")
	assert_false(Words.text(session.kernel.data, session.kernel.state, stage.current_beat().get("text", "")).begins_with("[missing"), "a greeting")
	stage.continue_button().pressed.emit()
	await wait_process_frames(2)
	assert_true(r.current_screen is CourtScreen, "waving them on returns to the court")

## After the opening narration the reign does not run into
## its first event; the event waits on the table with its presenter marked,
## and clicking the presenter brings it before the crown.
func test_the_first_event_waits_with_its_presenter() -> void:
	var r := _root()
	await wait_process_frames(2)
	r.begin_new_reign()
	await wait_process_frames(2)
	assert_false(session.kernel.state.pending_event.is_empty(), "the chapter's first event is pending")
	var stage := r.current_screen as ConversationScene
	assert_not_null(stage, "the narration plays first")
	assert_eq(String(stage.current_beat().get("kind", "")), "narration")
	# The narration is paged: press its lone option (Continue, Ready on the
	# last page) as it shows, until the table is laid.
	for _i in 40:
		var st := r.current_screen as ConversationScene
		if st == null or String(st.current_beat().get("kind", "")) != "narration":
			break
		assert_false(st.continue_button().visible, "a page turns by its option, not the talk's Continue")
		var options := st.reply_buttons()
		assert_eq(options.size(), 1, "a narration page has one option")
		var option: Button = options[0]
		await wait_until(func() -> bool: return option.visible, 5.0)
		assert_true(option.visible, "the page's option shows")
		option.pressed.emit()
		await wait_process_frames(2)
	var court := r.current_screen as CourtScreen
	assert_not_null(court, "after the narration, the table — not the event")
	var presenter := ConversationBeats.event_presenter(session.kernel.state, session.kernel.data)
	assert_eq(presenter, String(session.kernel.state.council["chancellor"]), "the Chancellor presents events")
	var seal := court.council_handle() as WaxSeal
	seal.refresh()
	assert_has(seal.waiting_ids(), presenter, "marked as having a matter")
	assert_eq(seal.bubble_for(), presenter, "the cream bubble rises under the presenter")
	assert_true(seal.get_node("Bubble").visible)
	seal.councillor_chosen.emit(presenter)
	await wait_process_frames(2)
	stage = r.current_screen as ConversationScene
	assert_eq(String(stage.current_beat().get("kind", "")), "event", "the event stands in the window")

## A matter with nobody to bring it could never be opened: with the Chancellor
## gone from the court, the Steward brings what was the Chancellor's.
func test_the_steward_brings_matters_when_the_chancellor_is_gone() -> void:
	var repo: DataRepository = session.kernel.data
	var s := CampaignFactory.new_campaign(repo, 5)
	EventEffects.apply("leave_court:chancellor:gone", s, repo)
	for id: String in ["c0_12p", "c0_13", "c0_13k", "c0_14p", "c0_14l", "c0_15", "c0_15p", "c0_16", "c0_16p", "ev_01"]:
		s.pending_event = {"event_id": id, "choices": []}
		assert_eq(ConversationBeats.event_presenter(s, repo), "char_steward", id)

## The man the ledger convicts does not bring the ledger, nor the private talk
## about it.
func test_the_chancellor_does_not_bring_the_book_that_convicts_him() -> void:
	var repo: DataRepository = session.kernel.data
	var s := CampaignFactory.new_campaign(repo, 5)
	for want: Array in [["c0_01", "char_chancellor"], ["c0_03l", "char_spymaster"], ["c0_05", "char_steward"],
			["c0_06p", "char_steward"], ["c0_06m", "char_steward"], ["c0_12", "char_spymaster"], ["c0_12p", "char_steward"]]:
		s.pending_event = {"event_id": want[0], "choices": []}
		assert_eq(ConversationBeats.event_presenter(s, repo), want[1], want[0])

## "Show me the land": the talk closes on the MANORS layer with the card of one
## of the king's manors open, and the matter is answered.
func test_the_stewards_accounts_lead_to_a_manors_card() -> void:
	var r := _root()
	_court(r)
	await wait_process_frames(2)
	session.fixture(func(st: GameState) -> void:
		st.event_state["scheduled"] = []
		session.kernel.engine.events._fire("c0_06m", st))
	r.audience_with("char_steward")
	var stage := r.current_screen as ConversationScene
	await wait_process_frames(2)
	assert_eq(String(stage.current_beat().get("kind", "")), "event")
	stage.reply_buttons()[0].pressed.emit()
	await wait_process_frames(2)
	assert_true(session.kernel.state.pending_event.is_empty(), "answered")
	assert_eq(r.current_screen, stage, "her line is read before the talk closes")
	stage.continue_button().pressed.emit()
	await wait_process_frames(2)
	assert_true(r.current_screen is CourtScreen, "the talk is closed")
	assert_true(r.manor_view(), "the MANORS layer is lit")
	var court := r.current_screen as CourtScreen
	assert_true(court.manor_view())
	assert_true(court.detail_panel().visible)
	var site := ManorBuildings.first_site(session.kernel.data, session.kernel.state, "mill")
	assert_eq(court.detail_panel().shown_manor(), site, "on the manor where the mill can stand")


## An event does not take the
## screen — the table stays and the event's presenter (event_presenters.csv by
## id, then category) is marked; and an unheard matter never stops time — days pass and the matter still waits.
func test_a_months_event_waits_on_the_table_while_time_runs() -> void:
	var r := _root()
	var court := _court(r)
	await wait_process_frames(2)
	session.fixture(func(st: GameState) -> void: session.kernel.engine.events._fire("ev_10", st))   # church: the Chaplain's to bring
	assert_false(session.kernel.state.pending_event.is_empty())
	assert_eq(ConversationBeats.event_presenter(session.kernel.state, session.kernel.data),
		String(session.kernel.state.council["chaplain"]), "a church event is the Chaplain's")
	var day := session.kernel.state.absolute_day()
	session.clock.set_speed(1)
	r._process(session.kernel.data.bal("time_day_seconds") * 1.01)
	assert_eq(session.clock.speed, 1, "the clock runs on")
	assert_gt(session.kernel.state.absolute_day(), day, "a day passed with the matter unheard")
	assert_false(session.kernel.state.pending_event.is_empty(), "the matter still waits")
	session.clock.set_speed(0)
	assert_true(r.current_screen is CourtScreen, "the table stays")
	var seal := court.council_handle() as WaxSeal
	seal.refresh()
	assert_eq(seal.bubble_for(), String(session.kernel.state.council["chaplain"]))

## No compass lies on the table
## (the map draws its own at its top-left), so the report's column runs
## on down to the screen's foot margin, clear of every bookmark.
func test_the_report_runs_down_where_the_compass_lay() -> void:
	var was := get_tree().root.size
	for shape: Vector2i in [Vector2i(1280, 720), Vector2i(2560, 1600)]:
		get_tree().root.size = shape
		var r := _root()
		var court := _court(r)
		await wait_process_frames(4)
		var tag := " at %s (design %s)" % [shape, r.size]
		assert_null(court.find_child("TableCompass", true, false), "no compass on the table" + tag)
		var column := court.get_node("%LogPanel") as Control
		column.visible = true   # hidden until something is chosen
		var col := column.get_global_rect()
		assert_lt(col.end.y, court.map_panel().get_global_rect().end.y,
			"the column ends on the map sheet, above the bookmarks" + tag)
		for tab: String in BottomBar.TABS:
			var b := r.bottom_bar().button(tab)
			if b != null and b.visible:
				assert_false(col.intersects(b.get_global_rect()), "clear of the " + tab + " bookmark" + tag)
		assert_false(col.intersects(r.news_ticker().get_global_rect()), "clear of the news slip" + tag)
		r.free()
	get_tree().root.size = was


func test_a_tooltip_over_the_paper_keeps_the_chip_light_ink() -> void:
	# Godot resolves a tooltip's label through the HOVERED control's theme,
	# and TooltipLabel falls back to Label — the paper's dark ink would draw
	# the town card's icon tooltips dark on their dark chip.
	var holder := Control.new()
	holder.theme = WarTable.paper_theme()
	var tip := Label.new()
	tip.theme_type_variation = &"TooltipLabel"
	var on_paper := Label.new()
	holder.add_child(tip)
	holder.add_child(on_paper)
	add_child_autofree(holder)
	assert_eq(tip.get_theme_color("font_color", "TooltipLabel"), UiPalette.TEXT_SOFT,
		"a tooltip over the paper reads light on its dark chip")
	assert_ne(on_paper.get_theme_color("font_color"), UiPalette.TEXT_SOFT,
		"the paper's own labels keep their dark ink")
