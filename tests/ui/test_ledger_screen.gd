extends SessionTest
## The LEDGER screen: lenses, the left column's card
## and list, drilling into an instance, and an order run for real.

## The court on a fresh reign; no test here needs the opening narration.
func _court() -> GameRoot:
	session.run(&"start_campaign", [44])   # the seed Start Game begins
	session.run(&"next_tick")
	# the opening event waits on the table and holds the clock:
	# answer it, so these tests measure the LEDGER's own hold
	if session.kernel.state.pending_event != null:
		session.run(&"apply_event_choice", [session.kernel.state.pending_event.choices[0].choice_id])
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	await wait_process_frames(2)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(2)
	return r

func _open(r: GameRoot) -> LedgerScreen:
	r.bottom_bar().button("LEDGER").pressed.emit()
	await wait_process_frames(2)
	return r.ledger_screen()


func test_the_ledger_opens_on_the_whole_galaxy() -> void:
	var r: GameRoot = await _court()
	var screen := await _open(r)
	assert_eq(screen.lens(), "all")
	assert_eq(screen.view().cluster(), "all")
	assert_eq(screen.picture().stars.size(),
		Ledger.galaxy(session.kernel.data, session.kernel.state, {}).stars.size())


func test_a_tab_chooses_its_cluster_without_redrawing() -> void:
	var r: GameRoot = await _court()
	var screen := await _open(r)
	var before := screen._rebuilds
	screen.set_lens("court")
	assert_eq(screen.view().cluster(), "court")
	assert_eq(screen._rebuilds, before, "a tab flies the camera; it does not read the realm again")
	screen.set_lens("all")
	assert_eq(screen.view().cluster(), "all")


## A double-clicked province opens: its manors stand, its card fills the
## column, and the camera frames it and every star it unfolded; a second double
## click closes it and frames nothing new,
## and Back closes it too.
func test_a_double_clicked_province_opens_frames_and_closes() -> void:
	var r: GameRoot = await _court()
	var screen := await _open(r)
	var home := MapManors.home_province(session.kernel.data, session.kernel.state)
	screen.view().drill_requested.emit("province:" + home)
	await wait_process_frames(1)
	var manors := screen.picture().stars.filter(func(n: LedgerPicture.Star) -> bool:
		return n.type == "manor")
	assert_eq(manors.size(), MapManors.manors_of_province(session.kernel.data, home, session.kernel.state).size(), "its manors stand")
	assert_true(screen.opened().has(home))
	var detail := screen.card()
	assert_true(detail.has_content(), "the province's card")
	var framed: Array = screen.view()._frame_ids
	assert_true(framed.has("province:" + home), "the province itself is framed")
	assert_eq(framed.size(), 1 + screen.picture().stars.filter(func(n: LedgerPicture.Star) -> bool:
		return n.home_id == "province:" + home).size(), "and every star whose home it is")
	assert_gt(framed.size(), manors.size(), "its manors among them")
	screen.view().drill_requested.emit("province:" + home)
	await wait_process_frames(1)
	assert_false(screen.opened().has(home), "a second double click closes it")
	assert_eq(screen.view()._frame_ids, framed, "closing frames nothing new")
	screen.drill("province:" + home)
	assert_true(screen.opened().has(home))
	screen.back()
	assert_false(screen.opened().has(home), "back closes it")
	assert_true(screen.picture().stars.all(func(n: LedgerPicture.Star) -> bool:
		return n.type != "manor"))


func test_a_double_clicked_person_opens_their_card_and_is_selected() -> void:
	var r: GameRoot = await _court()
	var screen := await _open(r)
	screen.view().drill_requested.emit("character:you")
	await wait_process_frames(1)
	var detail := screen.card()
	assert_eq(detail.title_label().text, Words.text(session.kernel.data, session.kernel.state, LedgerResolvers.label_of(session.kernel.data, session.kernel.state, "character:you")))
	assert_eq(screen.view().selected(), "character:you")


## The LEDGER is the galaxy alone: no flat 2D view.
func test_there_is_no_2d_mode() -> void:
	var r: GameRoot = await _court()
	var screen := await _open(r)
	assert_null(screen.find_child("Mode", true, false), "no Mode button")
	assert_false(screen.has_method("toggle_flat"))
	assert_false(screen.view().has_method("set_flat"))
	assert_false(screen.view().has_method("is_flat"))


func test_an_order_on_a_pool_runs_through_the_engine() -> void:
	var r: GameRoot = await _court()
	var screen := await _open(r)
	var before := float(session.kernel.state.metrics["treasury"])
	var menu: LedgerOrderMenu = screen.find_child("Orders", true, false)
	screen.view().orders_requested.emit("type:civil_goods", Vector2(100, 100))
	await wait_process_frames(1)
	menu.hide()                      # PopupMenu hides BEFORE id_pressed, as for real
	menu.id_pressed.emit(0)          # the first row: Buy civil goods
	await wait_process_frames(1)
	assert_lt(float(session.kernel.state.metrics["treasury"]), before, "the purchase was paid")


## Refreshes, an order's state change among them, are drained once in
## _process: nothing is drawn inside the calls, and the chart shows the state
## as it is now on the next frame, drawn once.
func test_refreshes_and_an_order_are_drawn_once_on_the_next_frame() -> void:
	var r: GameRoot = await _court()
	var screen := await _open(r)
	await wait_process_frames(2)
	var before := screen._rebuilds
	screen.refresh()
	screen.refresh()
	session.fixture()
	assert_eq(screen._rebuilds, before, "nothing is drawn inside the calls")
	# drained in _process: wait for a process frame, not a count of physics
	# frames (several can run inside one slow process frame)
	await wait_until(func() -> bool: return screen._rebuilds > before, 1.0)
	await wait_process_frames(2)
	assert_eq(screen._rebuilds, before + 1, "drawn once")


func test_a_vanished_selection_takes_its_card() -> void:
	var r: GameRoot = await _court()
	session.fixture(func(st: GameState) -> void: MissiveLog.add(session.kernel.data, st, MonthLetters.steward(session.kernel.data, st, st.tick)))
	var rid := session.kernel.state.missives[-1].id
	var screen := await _open(r)
	screen.drill("report:%d" % rid)
	var detail := screen.card()
	assert_true(detail.has_content(), "the report's card")
	session.fixture(func(s: GameState) -> void: s.missives = session.kernel.state.missives.filter(func(m: Missive) -> bool: return m.id != rid))
	var before := screen._rebuilds
	screen.refresh()
	# drained in _process: wait for a process frame, not a count of physics
	# frames (several can run inside one slow process frame)
	await wait_until(func() -> bool: return screen._rebuilds > before, 1.0)
	await wait_process_frames(2)
	assert_eq(screen.view().selected(), "")
	assert_false(detail.has_content(), "the vanished star's card went with it")


## A star's card stands where the player can read and press it: its × answers a click at the
## place it is drawn, with nothing of the LEDGER or the screen lying over it. (The card closing
## would not tell: a click on the chart's empty sky closes it too.)
func test_a_stars_card_can_be_pressed() -> void:
	var r: GameRoot = await _court()
	var screen := await _open(r)
	screen.drill("character:you")
	var card := screen.card()
	await wait_until(func() -> bool: return card.is_visible_in_tree() \
		and card.global_position.x >= screen.global_position.x, 2.0)   # its column slides in
	var close := card.find_child("DetailClose", true, false) as Button
	watch_signals(close)
	for pressed: bool in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		click.position = close.get_global_rect().get_center()
		click.global_position = click.position
		get_viewport().push_input(click, true)
	await wait_process_frames(1)
	assert_signal_emitted(close, "pressed", "the click reached the card's ×")


func test_the_ledger_leaves_the_screens_own_card_alone() -> void:
	var r: GameRoot = await _court()
	var own: MapDetailPanel = r.current_screen.detail_panel()
	own.show_target(MapTarget.province(MapManors.home_province(session.kernel.data, session.kernel.state)))
	var screen := await _open(r)
	screen.drill("character:you")
	assert_true(screen.card().has_content())
	screen.set_lens("economy")
	assert_false(screen.card().has_content(), "a new tab takes the old star's card away")
	screen.drill("character:you")
	screen.close()
	assert_false(screen.card().has_content(), "closing takes the star's card")
	assert_true(own.has_content(), "the player's own card stays")


## ASK on a star's card opens the council beside the LEDGER with the question in its box.
func test_a_stars_card_asks_the_council() -> void:
	var r: GameRoot = await _court()
	var screen := await _open(r)
	screen.card().ask_requested.emit("What of the granary?")
	var court := r.current_screen as CourtScreen
	assert_true(court.council_open())
	assert_eq(court.free_text.text, "What of the granary?")
	assert_true(screen.visible)


## In an audience the box is on the sheet the LEDGER covers: the LEDGER closes on the question.
func test_a_stars_card_asked_in_an_audience_shows_the_question() -> void:
	var r: GameRoot = await _court()
	r.audience_with(String(session.kernel.state.council["marshal"]))
	await wait_process_frames(2)
	var screen := await _open(r)
	assert_true(screen.visible)
	screen.card().ask_requested.emit("What of the granary?")
	await wait_process_frames(1)
	assert_false(screen.visible)
	assert_eq((r.current_screen as ConversationScene)._free_text.text, "What of the granary?")


## The host's list stands in the screen's own column, which the LEDGER covers: asking for it
## from a regiment's card closes the LEDGER.
func test_a_regiments_card_opens_the_host_behind_the_ledger() -> void:
	var r: GameRoot = await _court()
	var screen := await _open(r)
	screen.card().host_requested.emit()
	await wait_process_frames(1)
	assert_false(screen.visible)
	assert_true(r.reign_screen().military_panel().visible)


func test_a_strand_opens_its_links_card() -> void:
	var r: GameRoot = await _court()
	var m: Character = session.kernel.state.characters[String(session.kernel.state.council["marshal"])]
	session.fixture(func(_st: GameState) -> void:
		m.traits = ["venal"]
		m.skills["sk_admin"] = 16
		m.opinion = 50)
	session.fixture(func(s: GameState) -> void: s.metrics["strategic"] = 1000000.0)
	for c in session.kernel.state.regiments.keys():
		session.fixture(func(s: GameState) -> void: Regiment.edit_of(s, c).supplies = 0)
	# the supply lines are the regiments' own now: the first land regiment
	# runs one
	var codes: Array = session.kernel.state.regiments.keys()
	codes.sort()
	for c in codes:
		if not Units.is_naval(session.kernel.data, String(c)):
			session.fixture(func(st: GameState) -> void: st.supply_lines[c] = SupplyLines.new_record(
				TownStores.realm_towns(session.kernel.data, session.kernel.state)[0], 1000, 1))
			session.fixture(func(s: GameState) -> void: SupplyLine.edit_of(s, c).state = SupplyLines.FLOWING)
			break
	var screen := await _open(r)
	var link: LedgerLink = screen.picture().links.filter(func(l: LedgerLink) -> bool:
		return l.type == "supplies_out" and l.accounts.size() == 2)[0]
	screen.view().thread_selected.emit(link.id + "#1")
	await wait_process_frames(1)
	var detail := screen.card()
	assert_eq(detail.title_label().text, Words.text(session.kernel.data, session.kernel.state,
		LedgerCards.thread_entry(session.kernel.data, session.kernel.state, link).title))


## Entering the LEDGER stops
## the clock, even a running one; nothing starts it while the LEDGER is open
## — not Space, not the top bar's play buttons; closing leaves it paused, and
## the player starts it again.
func _space() -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.physical_keycode = KEY_SPACE
	key.pressed = true
	get_viewport().push_input(key)
	var up := key.duplicate() as InputEventKey
	up.pressed = false
	get_viewport().push_input(up)


func test_opening_the_ledger_stops_the_clock_until_the_player_starts_it() -> void:
	var r: GameRoot = await _court()
	var fast := int(session.kernel.data.bal("time_speed_fast"))
	session.clock.set_speed(fast)
	assert_eq(session.clock.speed, fast)
	var screen := await _open(r)
	assert_eq(session.clock.speed, 0, "the LEDGER stops the clock")
	_space()
	await wait_process_frames(1)
	assert_eq(session.clock.speed, 0, "Space does not start it while the LEDGER is open")
	var bar: TopBar = r.current_screen.top_bar()
	for speed: int in [1, fast, int(session.kernel.data.bal("time_speed_faster"))]:
		var b := bar.clock_button(speed)
		assert_true(b.disabled, "the %d button is greyed" % speed)
		b.pressed.emit()
		assert_eq(session.clock.speed, 0, "the %d button does not start it" % speed)
	session.clock.set_speed(1)
	assert_eq(session.clock.speed, 0, "nor does anyone else")
	screen.close()
	assert_eq(session.clock.speed, 0, "closing leaves it paused")
	assert_false(session.clock.held)
	assert_false(bar.clock_button(1).disabled, "the play buttons are back")
	_space()  # Space pauses and resumes play
	await wait_process_frames(1)
	assert_gt(session.clock.speed, 0, "after closing, Space starts it again")
	session.clock.set_speed(0)
	bar.clock_button(1).pressed.emit()
	assert_eq(session.clock.speed, 1, "and so does the play button")
	session.clock.set_speed(0)


## The crumb names the realm, the chosen cluster and
## each opened province in order, and Back shows only while one is open;
## closing the LEDGER forgets what this viewing opened.
func test_the_crumb_and_back_follow_the_opened_provinces() -> void:
	var r: GameRoot = await _court()
	var screen := await _open(r)
	var crumb := screen.find_child("Crumb", true, false) as Label
	var back := screen.find_child("Back", true, false) as Button
	assert_eq(crumb.text, "Realm")
	assert_false(back.visible, "nothing opened: no Back")
	screen.set_lens("economy")
	var cluster_label := ""
	for c in session.kernel.data.ledger_clusters:
		if c.lens == "economy":
			cluster_label = c.label
	assert_eq(crumb.text, "Realm › " + cluster_label)
	var home := MapManors.home_province(session.kernel.data, session.kernel.state)
	screen.drill("province:" + home)
	assert_eq(crumb.text, "Realm › %s › %s" % [cluster_label,
		LedgerResolvers.label_of(session.kernel.data, session.kernel.state, "province:" + home)])
	assert_true(back.visible, "a province open: Back")
	back.pressed.emit()
	assert_eq(crumb.text, "Realm › " + cluster_label)
	assert_false(back.visible)
	screen.drill("province:" + home)
	screen.close()
	assert_true(screen.opened().is_empty(), "closing forgets this viewing's opened provinces")
	screen = await _open(r)
	assert_false((screen.find_child("Back", true, false) as Button).visible)


## A thing not yet built (a type or link its row marks planned) is on no page, in no page's
## count and not in the search, in either language.
func test_a_thing_not_yet_built_is_nowhere() -> void:
	var data := session.kernel.data
	var r: GameRoot = await _court()
	var screen := await _open(r)
	var planned := data.ledger_types.filter(func(t: LedgerType) -> bool: return t.planned())
	assert_gt(planned.size(), 0, "the table plans some")
	var before := TranslationServer.get_locale()
	for locale: String in ["en", "zh"]:
		TranslationServer.set_locale(locale)
		await wait_process_frames(3)
		var names := planned.map(func(t: LedgerType) -> String: return Words.text(data, null, t.named()))
		var stood: Array = screen.picture().stars.filter(func(n: LedgerPicture.Star) -> bool:
			return Ledger.type_row(data, n.type).planned())
		assert_eq(stood, [], "no star (%s)" % locale)
		assert_true(screen.picture().links.all(func(l: LedgerLink) -> bool:
			return Ledger.link_row(data, l.type).live()), "no thread (%s)" % locale)
		for lens in data.ledger_lenses:
			screen.set_lens(lens.lens)
			screen.view().names.update_hud()
			for e: Dictionary in screen.view()._hud._entries:
				assert_false(String(e["text"]) in names, "%s, %s: %s" % [locale, lens.lens, e["text"]])
				if not bool(e.get("title", false)):
					continue
				# a cluster's title counts its stars in view: never more than those built
				var built := {}
				for id: String in screen.view().stars():
					built[screen.view().cluster_of(id)] = int(built.get(screen.view().cluster_of(id), 0)) + 1
				assert_lte(int(String(e["text"]).get_slice("·", 1)), int(built.values().max()), "%s: %s" % [locale, e["text"]])
		for name: String in names:
			assert_true(screen.search(name).all(func(e: Dictionary) -> bool:
				return not Ledger.type_row(data, Ledger.type_of(String(e["id"]))).planned()), "the search for %s" % name)
	TranslationServer.set_locale(before)


## The selected star's card follows a redraw (its
## figures are the day's it was redrawn on).
func test_the_selected_stars_card_follows_a_redraw() -> void:
	var r: GameRoot = await _court()
	var screen := await _open(r)
	screen.drill("character:you")
	var detail := screen.card()
	var title := detail.title_label().text
	detail.title_label().text = "stale"
	var before := screen._rebuilds
	screen.refresh()
	# drained in _process: wait for a process frame, not a count of physics
	# frames (several can run inside one slow process frame)
	await wait_until(func() -> bool: return screen._rebuilds > before, 1.0)
	await wait_process_frames(2)
	assert_eq(detail.title_label().text, title, "the card was drawn again with the chart")
	assert_eq(screen.view().selected(), "character:you")
