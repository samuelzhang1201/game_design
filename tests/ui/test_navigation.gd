extends SessionTest
## Navigation: the bottom bar is grouped — the map's lenses left, the screens
## right, a rule between.


func test_the_bottom_bar_groups_lenses_left_and_screens_right() -> void:
	var bar: BottomBar = load("res://scenes/hud/bottom_bar.tscn").instantiate()
	bar.theme = UiPalette.build_theme()
	add_child_autofree(bar)
	await wait_process_frames(1)
	var row := bar.get_node("Bar/Row")
	var names: Array = []
	for c in row.get_children():
		names.append(String(c.name))
	var rule := names.find("Rule")
	assert_gt(rule, -1, "a rule divides the groups")
	for tab: String in BottomBar.MAP_TABS:
		assert_lt(names.find(String(tab.capitalize())), rule, "%s is a lens, left of the rule" % tab)
	for tab: String in ["FAMILIES", "MISSIVE", "WAR ROOM", "LEDGER"]:
		assert_gt(names.find(String(tab.capitalize())), rule, "%s is a screen, right of it" % tab)
	assert_not_null(bar.button("WAR ROOM"), "the WAR ROOM tab is on the bar")
	# BAR_HEIGHT is a constant NewsTicker and ScreenLayout place themselves
	# off: it must cover the buttons, or the tabs fall off the bottom of the
	# screen.
	assert_gt(bar.content_height(), 0.0, "the strip measured itself")
	assert_gte(BottomBar.BAR_HEIGHT, bar.content_height(), "the grouped strip still fits its height")

## MISSIVE is a SCREEN: it stands
## right of the rule, and its unread count still reads on the tab and
## keeps the row inside the design viewport.
func test_the_missive_tab_is_a_screen_and_its_badge_fits() -> void:
	var bar: BottomBar = load("res://scenes/hud/bottom_bar.tscn").instantiate()
	bar.theme = UiPalette.build_theme()
	add_child_autofree(bar)
	await wait_process_frames(1)
	var row: Control = bar.get_node("Bar/Row")
	var names: Array = []
	for c in row.get_children():
		names.append(String(c.name))
	assert_gt(names.find("Missive"), names.find("Rule"), "MISSIVE is a screen, right of the rule")
	bar.set_badge("MISSIVE", 99)
	await wait_process_frames(1)
	assert_eq(bar.button("MISSIVE").text, "MISSIVE (99)")
	assert_lte(row.get_combined_minimum_size().x, 1280.0, "the strip with a two-figure badge fits 1280 px")
	bar.set_badge("MISSIVE", 0)
	assert_eq(bar.button("MISSIVE").text, "MISSIVE", "a read board drops the count")
