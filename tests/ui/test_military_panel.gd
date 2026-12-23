extends SessionTest
## The host: by arm with icons and
## bars, every regiment, and the neighbours' reported strength — in the LEFT
## column. There is no MILITARY tab: the regiments are
## always on the map and the host opens from a regiment's card.

func _root() -> GameRoot:
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	return r

func _court() -> GameRoot:
	session.run(&"start_campaign", [42])
	session.run(&"next_tick")
	var r := _root()
	await wait_process_frames(2)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(2)
	return r

func test_the_host_opens_from_a_regiments_card_and_closes_back() -> void:
	var r: GameRoot = await _court()
	var screen: CourtScreen = r.current_screen
	assert_false(screen.military_panel().visible, "nothing chosen: the column is hidden")
	assert_false(screen.dashboard().visible)
	var mine := session.kernel.data.resolve_realm("player_realm")
	var first: Dictionary = MapRegiments.regiments_of(session.kernel.data, mine, session.kernel.state)[0]
	var detail: MapDetailPanel = screen.find_child("DetailPanel", true, false)
	detail.show_entry({"title": "x", "obj": {"kind": "army", "code": String(first["regiment_code"])}})
	await wait_process_frames(1)
	var host: Button = detail.find_child("TheHost", true, false)
	assert_not_null(host, "a regiment's card offers the whole host")
	host.pressed.emit()
	await wait_process_frames(2)
	var panel := screen.military_panel()
	assert_true(panel.visible, "the host takes the left column")
	assert_false(detail.visible, "in place of the card")
	assert_false(screen.dashboard().visible, "and of the dashboard")
	assert_lt(panel.get_global_rect().end.x,
		(screen.find_child("MapPanel", true, false) as Control).get_global_rect().get_center().x,
		"the left column (lying over the map), not the right slot")
	var units: Array = session.kernel.data.world_table("military", "unit_types").keys()
	assert_eq(panel.arms_chart().rows.size(), units.size(), "one bar per arm")
	for row in panel.arms_chart().rows:
		assert_ne(String(row.get("dimension", "")), "", "each arm carries its dimension (its art)")
	var regiments := MapRegiments.regiments_of(session.kernel.data, mine, session.kernel.state).size()
	assert_eq(panel.regiments_chart().rows.size(), regiments, "every regiment of the realm")
	var neighbours := String(session.kernel.data.kingdoms[mine]["neighbor_codes"]).split("|", false).size()
	# Neighbours' strength is fogged (Intel): a text row each, not
	# a bar, so the seam is a box of rows rather than a chart's data.
	assert_eq(panel.neighbours_chart().get_child_count(), neighbours + 1, "each neighbour and the realm itself")
	(panel.find_child("Close", true, false) as Button).pressed.emit()
	var column := screen.get_node("%LogPanel") as Control
	await wait_until(func() -> bool: return not column.visible, 2.0)   # it slides back off the map
	await wait_process_frames(2)
	assert_false(panel.visible)
	assert_false(screen.dashboard().visible, "nothing chosen: the column is hidden again")
	assert_false(column.visible)
	assert_true(screen.map3d_view()._mode.military, "and the regiments stay on the map")

## The regiments are on every screen's map, with no tab to light.
func test_the_regiments_are_on_every_screens_map() -> void:
	var r: GameRoot = await _court()
	assert_true(r.current_screen.map3d_view()._mode.military)
	r._switch_to(GameShell.State.CONVERSATION)
	await wait_process_frames(2)
	assert_true(r.current_screen.map3d_view()._mode.military,
		"the council stage's map draws the regiments too")

## The bars read the ledger when the host opens, and the column follows the
## state while it is up.
func test_the_column_follows_the_state_while_it_is_up() -> void:
	var r: GameRoot = await _court()
	var code := ""
	for row: Dictionary in MapRegiments.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state):
		if MapRegiments.regiment_arm(session.kernel.data, row) == "infantry":
			code = String(row["regiment_code"])
			break
	var cohort_id := ""
	for id: String in session.kernel.state.military_rosters[code]["cohort_ids"]:
		if int(session.kernel.state.military_cohorts[id]["fit"]) >= 8:
			cohort_id = id
			break
	assert_ne(cohort_id, "")
	assert_false(session.fixture(func(st: GameState) -> Variant: return MilitaryRoster.transition(session.kernel.data, st, "host:wounds", [
		{"cohort_id": cohort_id, "from": "fit", "to": "wounded", "count": 3}], "a bad winter")).has("error"))
	r.set_army_view(true)
	await wait_process_frames(2)
	var panel: MilitaryPanel = r.current_screen.military_panel()
	var infantry := 0
	for row: Dictionary in MapRegiments.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state):
		if MapRegiments.regiment_arm(session.kernel.data, row) == "infantry":
			infantry += ArmySystem.living_count(session.kernel.data, session.kernel.state, String(row["regiment_code"]))
	var before := -1.0
	for row in panel.arms_chart().rows:
		if String(row.get("dimension", "")) == "infantry":
			before = float(row["value"])
	assert_eq(int(before), infantry, "the host includes its wounded people")
	assert_false(session.fixture(func(st: GameState) -> Variant: return MilitaryRoster.transition(session.kernel.data, st, "host:dead", [
		{"cohort_id": cohort_id, "from": "fit", "to": "dead", "count": 5}], "a hard march")).has("error"))
	session.fixture()
	await wait_process_frames(2)
	for row in panel.arms_chart().rows:
		if String(row.get("dimension", "")) == "infantry":
			assert_eq(int(row["value"]), int(before) - 5, "the bar follows personnel losses with no click")


## The whole host fits the column: nothing pushes it wider than its paper, and what is longer than
## the window is scrolled to, down to the officers.
func test_the_host_is_no_wider_than_the_column_and_scrolls_to_its_end() -> void:
	var r: GameRoot = await _court()
	r.set_army_view(true)
	await wait_process_frames(3)
	var panel: MilitaryPanel = r.current_screen.military_panel()
	var column := panel.get_parent() as Control
	assert_lte(panel.get_combined_minimum_size().x, ScreenLayout.LEFT_WIDTH - 40.0, "the column's paper is not widened")
	var scroll := panel.get_node("Scroll") as ScrollContainer
	assert_lte(scroll.get_global_rect().end.y, get_viewport().get_visible_rect().end.y, "the list ends on the screen")
	var officers := panel.find_child("Officers", true, false) as Control
	assert_gt(officers.get_global_rect().end.y, scroll.get_global_rect().end.y, "the host is longer than the column")
	scroll.scroll_vertical = 100000
	await wait_process_frames(2)
	assert_lte(officers.get_global_rect().end.y, scroll.get_global_rect().end.y + 1.0, "and its last line can be reached")
	assert_true(column.is_visible_in_tree())
	var chart := panel.regiments_chart()
	var font := chart.get_theme_default_font()
	for row: Dictionary in chart.rows:
		assert_lte(font.get_string_size(String(row["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, BarChart.LABEL_PX).x,
			chart.size.x - BarChart.GLYPH_W, "%s: its figures fit the row" % row["label"])

