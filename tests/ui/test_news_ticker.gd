extends SessionTest
## The persistent bottom news strip: transparent,
## pinned above the bottom tab bar on every gameplay screen, fed by the
## Royal Chronicle via Session.news_published, crawling at the balance-driven
## speed.

func _root() -> GameRoot:
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	return r

func test_ticker_hidden_on_menu_pinned_bottom_and_transparent_in_game() -> void:
	session.run(&"start_campaign", [42])
	session.run(&"next_tick")
	var r := _root()
	await wait_process_frames(2)
	assert_false(r.news_ticker().visible, "no ticker on the title screen")
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(2)
	var ticker := r.news_ticker()
	assert_true(ticker.visible, "the strip shows on every gameplay screen")
	var rect := ticker.get_global_rect()
	var bg: Panel = ticker.find_child("TickerBg", true, false)
	if UiPalette.war_table():
		# THE WAR TABLE: a paper slip lying in the bookmarks' band, between the groups
		assert_gt(rect.position.y, r.size.y - BottomBar.BAR_HEIGHT - 1.0, "the slip lies in the bookmarks' band")
		assert_lt(rect.end.y, r.size.y + 1.0, "and on the screen")
		# between the lenses and the screens, clear of every bookmark
		assert_eq(r.size.x, 1280.0, "measured at the design width (the gap is a width; an earlier test may leave the window taller)")
		assert_gt(rect.position.x, r.bottom_bar().button("MANORS").get_global_rect().end.x - 0.5,
			"right of MANORS")
		assert_lt(rect.end.x, r.bottom_bar().button("FAMILIES").get_global_rect().position.x + 0.5, "left of FAMILIES")
		assert_gt(rect.size.x, 300.0, "long (2026-10-02: 拉长log tab)")
		assert_true(ticker.find_child("LogButton", true, false).is_visible_in_tree(), "its LOG kept")
		for tab: String in BottomBar.TABS:
			var b := r.bottom_bar().button(tab)
			if b != null and b.visible:
				assert_false(rect.intersects(b.get_global_rect()), "clear of the " + tab + " bookmark")
		assert_true(bg.get_theme_stylebox("panel") is PaperStyle, "the slip is paper")
	else:
		assert_almost_eq(rect.position.y + rect.size.y,
			r.size.y - BottomBar.BAR_HEIGHT, 1.0,
			"the strip rests directly above the bottom tab bar")
		assert_lt((bg.get_theme_stylebox("panel") as StyleBoxFlat).bg_color.a, 0.7, "the bar is translucent glass")
	assert_almost_eq(ticker.speed(), session.kernel.data.bal("news_ticker_speed"), 0.001,
		"crawl speed is balance data, not a hardcoded constant")

func test_published_news_joins_the_crawl_and_moves_leftward() -> void:
	session.run(&"start_campaign", [42])
	session.run(&"next_tick")
	# an unheard event holds the clock and speaks on the news
	if not session.kernel.state.pending_event.is_empty():
		session.run(&"apply_event_choice", [String(session.kernel.state.pending_event["choices"][0]["choice_id"])])
	var r := _root()
	await wait_process_frames(2)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(1)
	session.publish_news(Msg.model("Wolves were heard close to the north villages."))
	await wait_process_frames(1)
	var ticker := r.news_ticker()
	assert_has(ticker.items(), "Wolves were heard close to the north villages.")
	assert_string_contains(ticker.crawl_label().text, "Wolves")
	# It crawls only while time runs.
	session.clock.set_speed(0)
	var x0: float = ticker.crawl_label().position.x
	await wait_process_frames(10)
	assert_eq(ticker.crawl_label().position.x, x0, "paused: the line holds still")
	session.clock.set_speed(1)
	await wait_process_frames(10)
	session.clock.set_speed(0)
	assert_lt(ticker.crawl_label().position.x, x0, "time runs: the line crawls leftward")
	# Every headline is kept, dated, and the LOG opens the history.
	assert_eq(String(ticker.history()[0]["text"]), "Wolves were heard close to the north villages.")
	assert_eq(String(ticker.history()[0]["date"]), Words.text(null, null, Calendar.date(session.kernel.state.tick, session.kernel.state.day)))
	# What a day's END brings is dated the day that ended, not the day begun;
	# GameRoot dates it so as it tells it.
	session.news_day = session.kernel.state.absolute_day() + 2   # any day other than today's
	session.publish_news(Msg.model("The column reached the ford."))
	session.news_day = -1
	assert_eq(String(ticker.history()[0]["date"]), Words.text(null, null, Calendar.date_of_day(session.kernel.state.absolute_day() + 2)))
	session.publish_news(Msg.model("A rider was seen on the road."))
	assert_eq(String(ticker.history()[0]["date"]), Words.text(null, null, Calendar.date(session.kernel.state.tick, session.kernel.state.day)),
		"anything else is dated the day now running")
	ticker.show_history(true)
	await wait_process_frames(2)
	assert_true(ticker.history_panel().visible)
	var entries := ticker.history_panel().find_child("Entries", true, false)
	assert_gt(entries.get_child_count(), 0, "the history lists what was heard")
	ticker.show_history(false)

## The news bar carries a work's progress: 30%, 70% and
## complete, as the clock runs.
func test_works_are_announced_at_their_milestones() -> void:
	var r := _root()
	await wait_process_frames(2)
	r.current_screen.start_requested.emit()
	await wait_process_frames(2)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(1)
	session.fixture(func(s: GameState) -> void: s.pending_event = {})
	var cell := -1
	for c: int in MapManors.manors_of_house(session.kernel.data, session.kernel.state, MapManors.crown(session.kernel.state),
			session.kernel.data.resolve_realm("player_realm")):
		cell = c
		break
	assert_true(session.fixture(func(st: GameState) -> Variant: return ManorBuildings.start_work(session.kernel.data, st, cell, "chapel", "test")))
	session.fixture(func(st: GameState) -> void: (st.manor_works[str(cell)] as Array)[0]["days"] = 10)
	var got: Array = []
	var handler := func(m: Dictionary) -> void: got.append(Words.text(session.kernel.data, session.kernel.state, m))
	session.news_published.connect(handler)
	session.kernel.data.balance["time_day_seconds"] = 0.001
	session.clock.set_speed(1)
	for i in 30:
		await wait_process_frames(1)
		session.fixture(func(s: GameState) -> void: s.pending_event = {})
		if not ManorBuildings.is_building(session.kernel.state, cell, "chapel"):
			break
	session.clock.set_speed(0)
	session.kernel.data.balance["time_day_seconds"] = 1.0
	session.news_published.disconnect(handler)
	var joined := "\n".join(got)
	assert_string_contains(joined, "is 30% done")
	assert_string_contains(joined, "is 70% done")
	assert_string_contains(joined, "is complete")

## A building that first stands idle for want of inputs is news,
## once, at the month's close.
func test_a_newly_idle_building_is_announced() -> void:
	var r := _root()
	await wait_process_frames(2)
	r.current_screen.start_requested.emit()
	await wait_process_frames(2)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(1)
	session.fixture(func(s: GameState) -> void: s.pending_event = {})
	var cell := -1
	for c: int in MapManors.manors_of_house(session.kernel.data, session.kernel.state, MapManors.crown(session.kernel.state),
			session.kernel.data.resolve_realm("player_realm")):
		if not (ManorEconomy.line_of(session.kernel.data, session.kernel.state, c, session.kernel.state.tick)["units"] as Dictionary).has("iron"):
			cell = c
			break
	assert_true(session.fixture(func(st: GameState) -> Variant: return ManorBuildings.build(session.kernel.data, st, cell, "smithy", "test: a forge")))
	# its iron needed past any purse, so it idles whatever the lord's pools
	# hold (a negative pool does not last the month: the day's supply step
	# settles the pools into the towns every day)
	var need: Array = []
	for inp: Dictionary in session.kernel.data.building_inputs["smithy"]:
		need.append(int(inp["units"]))
		inp["units"] = 1000000000
	session.kernel.state.cache.drop(&"realm_economy")   # the data changed under the cached lines
	session.fixture(func(s: GameState) -> void: s.day = Calendar.DAYS_PER_TICK)
	var tick := session.kernel.state.tick
	var got: Array = []
	var handler := func(m: Dictionary) -> void: got.append(Words.text(session.kernel.data, session.kernel.state, m))
	session.news_published.connect(handler)
	session.kernel.data.balance["time_day_seconds"] = 0.001
	session.clock.set_speed(1)
	for i in 30:
		await wait_process_frames(1)
		session.fixture(func(s: GameState) -> void: s.pending_event = {})
		if session.kernel.state.tick > tick:
			break
	session.clock.set_speed(0)
	session.kernel.data.balance["time_day_seconds"] = 1.0
	session.news_published.disconnect(handler)
	for i in need.size():
		(session.kernel.data.building_inputs["smithy"][i] as Dictionary)["units"] = int(need[i])
	session.kernel.state.cache.drop(&"realm_economy")
	var joined := "\n".join(got)
	assert_string_contains(joined, "The smithy at %s stands idle: no iron." % MapManors.label_of(session.kernel.data, cell))


## The bar keeps a headline's message: the crawl, where it is, and the open log follow a
## change of language, each headline's date with it.
func test_headlines_follow_a_change_of_language() -> void:
	session.run(&"start_campaign", [42])
	var r := _root()
	await wait_process_frames(2)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(1)
	TranslationServer.set_locale("en")
	var ticker := r.news_ticker()
	session.publish_news(Msg.make("ui.shell.drafts_kept"))
	session.publish_news(Msg.model("As the model wrote it."))
	ticker.show_history(true)
	ticker.crawl_label().position.x = 40.0
	TranslationServer.set_locale("zh")
	await wait_process_frames(2)
	var chinese := Words.say(session.kernel.data, session.kernel.state, "ui.shell.drafts_kept")
	var today := Words.text(session.kernel.data, session.kernel.state, Calendar.date(session.kernel.state.tick, session.kernel.state.day))
	var log_lines: Array = ticker.history_panel().find_child("Entries", true, false).get_children().map(func(l: Label) -> String: return l.text)
	var crawl := ticker.crawl_label().text
	var at := ticker.crawl_label().position.x
	TranslationServer.set_locale("en")
	assert_ne(chinese, Words.say(session.kernel.data, session.kernel.state, "ui.shell.drafts_kept"))
	assert_string_contains(crawl, chinese)
	assert_string_contains(crawl, "As the model wrote it.")
	assert_eq(at, 40.0, "the line does not jump")
	assert_has(log_lines, "%s — %s" % [today, chinese])


## A town's militia goes off the roster when its siege ends: a headline about it still
## says its name after a change of language, not its code.
func test_a_headline_keeps_the_name_of_a_regiment_since_disbanded() -> void:
	session.run(&"start_campaign", [42])
	var r := _root()
	await wait_process_frames(2)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(1)
	TranslationServer.set_locale("en")
	session.fixture(func(s: GameState) -> void:
		var row: Dictionary = (s.army_roster.values()[0] as Dictionary).duplicate(true)
		row.merge({"regiment_code": "militia_test", "label": "Castleton militia"}, true)
		s.army_roster["militia_test"] = row)
	var waits := Msg.make("ui.map.army.awaits_orders", {"regiment": "militia_test"})
	session.publish_news(Msg.make("ui.map.army.refused_one", {"regiment": "militia_test", "why": waits}))
	session.fixture(func(s: GameState) -> void: s.army_roster.erase("militia_test"))
	TranslationServer.set_locale("zh")
	await wait_process_frames(2)
	var crawl := r.news_ticker().crawl_label().text
	TranslationServer.set_locale("en")
	assert_eq(crawl.count("Castleton militia"), 2, "in the line and in the reason inside it: " + crawl)
	assert_false(crawl.contains("militia_test"), crawl)
