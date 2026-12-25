extends SessionTest
## CourtScreen is the trimmed order screen - numbers + orders only, no event
## panel/portraits (that is the conversation stage's job).

func _report_after_resolving_pending_event() -> TickReport:
	var report: TickReport = session.run(&"next_tick")
	# Seed 42's first tick can itself roll a pending event (ev_08). Resolved
	# directly on state (the court has no event panel) so each test
	# below starts from a clean, deterministic no-event-waits baseline,
	# same convention test_conversation_scene.gd already uses.
	if session.kernel.state.pending_event != null:
		session.run(&"apply_event_choice", [session.kernel.state.pending_event.choices[0].choice_id])
	return report

func _screen() -> CourtScreen:
	var screen: CourtScreen = load("res://scenes/screens/court.tscn").instantiate()
	add_child_autofree(screen)
	return screen

## The suggestions build, carry natural-language labels rather than bare
## action codes, and execute on a click. There is no court event panel: the
## pending event is resolved directly on state.
func test_screen_builds_suggestion_executes_and_labels_are_natural_language() -> void:
	session.run(&"start_campaign", [42])
	var report := _report_after_resolving_pending_event()
	var screen := _screen()
	screen.enter_court(report)
	await wait_process_frames(2)
	var buttons: Array = screen.suggestion_buttons()
	assert_between(buttons.size(), 2, 3)
	for b in buttons:
		assert_false("LEVY_RAISE" in b.text, "label must not be a bare action code")
		assert_false("_" in b.text, "label must be natural-language prose, not a code (COUNCIL_SYSTEM.md)")
	buttons[0].pressed.emit()
	await wait_process_frames(2)
	assert_ne(session.kernel.state.recent_outcomes, [], "the click must actually execute an order")
	# There is no End Turn: an order never moves the month.
	assert_null(screen.find_child("EndTurn", true, false))
	assert_eq(session.kernel.state.tick, 1)

## Metrics live in the TopBar strip along the top edge; the lettered
## suggestion buttons live in the right advice panel.
func test_top_bar_up_top_and_lettered_suggestions_in_side_panel() -> void:
	session.run(&"start_campaign", [42])
	var report := _report_after_resolving_pending_event()
	var screen := _screen()
	screen.enter_court(report)
	await wait_process_frames(2)
	assert_not_null(screen.top_bar())
	assert_lt(screen.top_bar().global_position.y, 5.0, "TopBar hugs the top edge")
	assert_gt(screen.suggestion_buttons().size(), 0)
	assert_true(String(screen.suggestion_buttons()[0].text).begins_with("A."),
		"suggestions are lettered like the mock's responses")
	var side: Control = screen.find_child("SidePanel", true, false)
	assert_true(side.is_ancestor_of(screen.suggestion_buttons()[0]),
		"the suggestions live in the right advice panel")

## The TopBar must reflect
## state immediately after an executed order, not just at enter_court time.
func test_top_bar_refreshes_after_suggestion_executes() -> void:
	session.run(&"start_campaign", [42])
	var report := _report_after_resolving_pending_event()
	var screen := _screen()
	screen.enter_court(report)
	await wait_process_frames(2)
	var idx := -1
	for i in report.suggestions.size():
		if "buy_grain" in String(report.suggestions[i]["pitch_key"]):
			idx = i
			break
	assert_ne(idx, -1, "in the lean first month the Chancellor would buy grain")
	var gold_before := screen.top_bar().metric_text("treasury")
	var had: float = session.kernel.state.metrics["treasury"]
	var told: String = (screen.suggestion_buttons()[idx] as OfferButton).get_tooltip()
	screen.suggestion_buttons()[idx].pressed.emit()
	await wait_process_frames(2)
	assert_ne(screen.top_bar().metric_text("treasury"), gold_before,
		"the TopBar's Gold value must refresh after the order executes")
	var whole := roundi(had - session.kernel.state.metrics["treasury"])
	assert_string_contains(told, "Costs %d gold" % whole, "the whole price, told before the click")

## Hovering a country swaps the left column to its card and restores the
## council log on the way out.
func test_hovering_a_country_swaps_the_left_column() -> void:
	session.run(&"start_campaign", [42])
	var screen := _screen()
	await wait_process_frames(1)
	var panel := screen.country_panel()
	assert_not_null(panel, "court owns a country panel")
	assert_false(panel.visible, "nothing hovered: the log has the column")
	screen.toggle_realm_card()  # a hover alone does not open the column
	var log_visible: bool = screen.log_box.get_parent().visible
	var mine := session.kernel.data.resolve_realm("player_realm")
	panel.show_country(mine)
	assert_true(panel.visible, "hovering a country shows its card")
	assert_eq(panel.title_label().text, session.kernel.data.kingdoms[mine].label)
	assert_gt(panel.rows().get_child_count(), 0, "with its facts")
	panel.show_country("")
	assert_false(panel.visible, "leaving the country puts the log back")
	assert_eq(screen.log_box.get_parent().visible, log_visible,
		"and the log is exactly as it was")

## The card reports who holds the land now, not the pack's starting map.
func test_the_country_card_follows_conquest() -> void:
	session.run(&"start_campaign", [42])
	var screen := _screen()
	await wait_process_frames(1)
	var panel := screen.country_panel()
	screen.toggle_realm_card()
	var mine := session.kernel.data.resolve_realm("player_realm")
	panel.show_country(mine)
	var before: Array[String] = []
	for child in panel.rows().get_children():
		before.append(child.text)
	var held := MapOwnership.provinces_of(session.kernel.data, session.kernel.state, mine)
	session.fixture(func(st: GameState) -> void: MapOwnership.set_owner(session.kernel.data, st, held[0],
		session.kernel.data.resolve_realm("raider_realm"), "test"))
	# No leave/re-enter: the card must notice the conquest on its own.
	panel.show_country(mine)
	var after: Array[String] = []
	for child in panel.rows().get_children():
		after.append(child.text)
	assert_ne(after, before, "losing a province changed the card")

## The detail column's Ask drops the question into the order box; nothing sends.
func test_map_ask_fills_the_order_box_without_sending() -> void:
	session.run(&"start_campaign", [42])
	var screen := _screen()
	await wait_process_frames(1)
	var map := screen.map3d_view()
	# The pack is generated: ask about the bound realm's own capital. What the
	# map sends for a click on it (a headless run does not load the 3D world).
	var capital := session.kernel.data.capital_of(session.kernel.data.resolve_realm("player_realm"))
	map.object_selected.emit(MapTarget.burg(capital.code))
	await wait_process_frames(1)
	assert_true(screen.detail_panel().visible, "the click opens the detail column")
	assert_true(screen.detail_panel().ask_button().visible, "court owns an order box, so Ask shows")
	screen.detail_panel().ask_button().pressed.emit()
	assert_eq(screen.free_text.text, "What do we know of %s?" % capital.label)
	assert_eq(screen.log_box.get_child_count(), 0, "nothing was sent")
## Province view: selecting one of the player's own
## provinces shows its CARD in the right detail column (a field grid after
## Azgaar's burg editor); a foreign one shows only what is commonly known;
## water clears the column.
func test_selecting_a_province_shows_its_card_in_the_detail_column() -> void:
	session.run(&"start_campaign", [42])
	var screen := _screen()
	await wait_process_frames(2)
	# What the map sends for a click on a province (see above).
	var map := screen.map3d_view()
	var mine := MapOwnership.provinces_of(session.kernel.data, session.kernel.state, session.kernel.data.resolve_realm("player_realm"))[0]
	map.object_selected.emit(MapTarget.province(mine))
	await wait_process_frames(1)
	var panel := screen.detail_panel()
	assert_true(panel.visible, "the detail column opens")
	assert_eq(panel.shown_province(), mine)
	var texts: Array[String] = []
	for l in panel.fields().find_children("*", "Label", true, false):
		texts.append((l as Label).text)
	assert_has(texts, "Population")
	assert_has(texts, "Held by")
	assert_true(panel.preview().visible, "a window onto the province")
	var foreign := ""
	for code: String in session.kernel.data.provinces:
		if session.kernel.data.provinces[code].kingdom_code != session.kernel.data.resolve_realm("player_realm"):
			foreign = code
			break
	map.object_selected.emit(MapTarget.province(foreign))
	await wait_process_frames(1)
	texts.clear()
	for l in panel.fields().find_children("*", "Label", true, false):
		texts.append((l as Label).text)
	assert_false(texts.has("Population"), "no details abroad")
	assert_has(texts, "Held by")
	assert_string_contains(panel.hint_label().text, "Little more is known")
	map.object_selected.emit(null)
	var log_panel := screen.get_node("%LogPanel") as Control
	await wait_until(func() -> bool: return not log_panel.visible, 2.0)   # it slides back off the map
	assert_false(panel.visible, "clearing the selection closes the column")

## A card's text is thousands of px high for the frames before it has its width. A column sliding
## just then goes back to the height the scene gives it, so its Close stays on the screen.
func test_a_card_tall_for_a_moment_mid_slide_leaves_the_column_its_height() -> void:
	session.run(&"start_campaign", [42])
	var screen := _screen()
	await wait_process_frames(2)
	var column := screen.get_node("%LogPanel") as Control
	var high := column.size.y
	screen.detail_panel().show_province(String(session.kernel.data.provinces.keys()[0]))
	column.custom_minimum_size.y = high + 3000.0
	await wait_process_frames(3)
	column.custom_minimum_size.y = 0.0
	await wait_seconds(0.5)
	assert_almost_eq(column.size.y, high, 1.0)


## The court's council column (record, order box, suggestions) is
## hidden until the player enters it.
func test_council_column_opens_from_the_handle_and_leaves() -> void:
	session.run(&"start_campaign", [42])
	var report := _report_after_resolving_pending_event()
	var screen := _screen()
	screen.enter_court(report)
	await wait_process_frames(2)
	var side: Control = screen.find_child("SidePanel", true, false)
	assert_false(side.visible, "hidden by default")
	assert_true(screen.council_handle().visible)
	var wide: float = screen.find_child("MapPanel", true, false).get_global_rect().end.x
	screen.council_handle().pressed.emit()
	await wait_process_frames(2)
	assert_true(side.visible, "the handle opens it")
	assert_true(side.is_ancestor_of(screen.free_text), "the order box lives in it")
	assert_lt(screen.find_child("MapPanel", true, false).get_global_rect().end.x, wide)
	screen.find_child("LeaveButton", true, false).pressed.emit()
	await wait_process_frames(2)
	assert_false(side.visible, "LEAVE hides it")
	assert_almost_eq(screen.find_child("MapPanel", true, false).get_global_rect().end.x, wide, 1.0)

## The map shows whole until something is chosen: the facts
## column is hidden, the map runs to the screen's margin under it, and the
## top bar's Crown opens and closes the realm's card.
func test_the_column_is_hidden_until_something_is_chosen() -> void:
	session.run(&"start_campaign", [42])
	var screen := _screen()
	await wait_process_frames(1)
	var column := screen.get_node("%LogPanel") as Control
	assert_false(column.visible, "nothing chosen: the column is hidden")
	assert_lt(screen.map_panel().get_global_rect().position.x, column.get_global_rect().end.x,
		"the map runs under where the column lies")
	var crown := screen.top_bar().find_child("CrownNameBox", true, false) as Control
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	var rest := column.position.x
	crown.gui_input.emit(click)
	assert_true(column.visible, "the Crown opens the column")
	assert_true(screen.dashboard().visible, "on the realm's card")
	# laid down on the map: it slides in from the left edge
	assert_lt(column.position.x, rest, "it starts off to the left, not cut in")
	await wait_until(func() -> bool: return is_equal_approx(column.position.x, rest), 2.0)
	assert_almost_eq(column.position.x, rest, 0.01, "and comes to rest where the scene puts it")
	crown.gui_input.emit(click)
	assert_true(column.visible, "it slides out, its card on it, rather than vanishing")
	await wait_until(func() -> bool: return not column.visible, 2.0)
	assert_false(column.visible, "and closes it again")
	screen.detail_panel().show_province(String(session.kernel.data.provinces.keys()[0]))
	assert_true(column.visible, "a clicked place opens it with its card")
	assert_false(screen.dashboard().visible)
