extends SessionTest

func _panel() -> Control:
	session.run(&"start_campaign", [44])
	session.fixture(func(s: GameState) -> void: s.day_resolution = null)
	session.fixture(func(s: GameState) -> void: s.metrics["treasury"] = 10000000)
	var panel: Control = load("res://scenes/panels/army_recruitment_panel.tscn").instantiate()
	add_child_autofree(panel)
	panel.open()
	return panel

## A levy two days on.
func _levy(status: String, why: Variant = "") -> RecruitmentProject:
	var levy := RecruitmentProject.new()
	levy.quote.unit_code = "test"
	levy.quote.build_days = 10
	levy.worked_days = 2
	levy.status = status
	levy.pause_reason = why
	return levy

func test_preview_is_read_only_and_commander_is_included() -> void:
	var panel := _panel()
	var before := session.kernel.state.to_dict()
	panel.refresh_quote()
	assert_eq(session.kernel.state.to_dict(), before)
	var quote: RecruitmentProject.Quote = panel.offer()
	assert_eq(quote.error, Msg.ok())
	if not Msg.is_ok(quote.error):
		return
	assert_eq(quote.composition.total(), panel.request().total)
	assert_eq(quote.composition.commander, 1)
	assert_string_contains((panel.get_node("%Share") as Label).text, "actual final share: 0.17%")
	assert_false(panel.quote_text().contains("Final unit:"), "new-unit composition is already the final composition")
	assert_eq(int(panel.get_node("%Nobles").max_value), 100)

func test_insufficient_funds_disable_confirm() -> void:
	var panel := _panel()
	session.fixture(func(s: GameState) -> void: s.metrics["treasury"] = 0)
	panel.refresh_quote()
	assert_true((panel.get_node("%Confirm") as Button).disabled)
	assert_string_contains(panel.quote_text(), "treasury")
	assert_string_contains(panel.quote_text(), "paid once, in full")
	assert_true(panel.offer().is_priced(), "a funding refusal retains its reviewable quote")

func test_confirmation_pays_once_and_reserves_assembling_people() -> void:
	var panel := _panel()
	var quote: RecruitmentProject.Quote = panel.offer()
	assert_eq(quote.error, Msg.ok())
	if not Msg.is_ok(quote.error):
		return
	var before := int(session.kernel.state.metrics["treasury"])
	panel.confirm()
	assert_eq(int(session.kernel.state.metrics["treasury"]), before - quote.gold)
	assert_false(panel.visible)
	panel.confirm()
	assert_eq(int(session.kernel.state.metrics["treasury"]), before - quote.gold)
	assert_gt(session.kernel.state.recruitment_projects.size(), 0)
	var project: RecruitmentProject = session.kernel.state.recruitment_projects.values().back()
	assert_eq(project.status, "assembling")

func test_close_releases_only_its_own_hold() -> void:
	var panel := _panel()
	session.clock.hold("other_test")
	assert_true(session.clock.is_holding("recruitment"))
	panel.close()
	assert_false(session.clock.is_holding("recruitment"))
	assert_true(session.clock.is_holding("other_test"))
	session.clock.release("other_test")

func test_project_pause_reason_is_visible() -> void:
	var panel := _panel()
	session.fixture(func(s: GameState) -> void: s.recruitment_projects["test"] = _levy("paused", "The town is lost."))
	panel.refresh_quote()
	assert_string_contains((panel.get_node("%Projects") as Label).text, "The town is lost.")

func test_a_projects_status_is_said_in_the_players_words() -> void:
	var panel := _panel()
	session.fixture(func(s: GameState) -> void: s.recruitment_projects["test"] = _levy("ended", Msg.make("order.refused.regiment_surrendered")))
	TranslationServer.set_locale("zh")
	panel.refresh_quote()
	var said := (panel.get_node("%Projects") as Label).text
	TranslationServer.set_locale("en")
	assert_string_contains(said, "已终止")
	assert_string_contains(said, "该军团已投降")

func test_static_form_is_authored_in_scene() -> void:
	var panel := _panel()
	assert_not_null(panel.get_node("%Town"))
	assert_not_null(panel.get_node("%Commander"))
	assert_eq((panel.get_node("%Title") as Label).theme_type_variation, &"CardTitle")
	assert_eq((panel.get_node("%Confirm") as Button).theme_type_variation, &"CardCommand")

func test_host_counts_living_people_including_wounded_and_paid_units() -> void:
	var panel := _panel()
	var repo := session.kernel.data
	var request: RecruitmentProject.Request = panel.request()
	var quote: RecruitmentProject.Quote = panel.offer()
	assert_eq(quote.error, Msg.ok())
	if not Msg.is_ok(quote.error):
		return
	panel.confirm()
	for i: int in quote.build_days:
		session.fixture(func(st: GameState) -> void: RecruitmentSystem.step_day(repo, st))
		session.fixture(func(s: GameState) -> void: s.day += 1)
	var code := quote.unit_code
	assert_true(session.kernel.state.regiments.has(code), "paid assembly completed into a real unit")
	var roster: UnitRoster = session.kernel.state.military_rosters[code]
	var cohort_id := String(roster["cohort_ids"][0])
	assert_true(session.fixture(func(st: GameState) -> Variant: return MilitaryRoster.transition(repo, st, "ui-host:wound", [
		MenMove.OfCohort.new(cohort_id, "fit", "wounded", 1)], "a recruitment test injury")).is_ok())
	var host := MilitaryPanel.create()
	add_child_autofree(host)
	host.refresh()
	var found := false
	for row in host.regiments_chart().rows:
		if row.label == MilitaryPanel.short(session.kernel.state.army_roster[code].label):
			found = true
			assert_eq(int(row.value), request.total, "paid personnel include their wounded member")
	assert_true(found)

func test_host_names_ships_separately_from_real_living_crews() -> void:
	var panel := _panel()
	var host := MilitaryPanel.create()
	add_child_autofree(host)
	host.refresh()
	var found := false
	for unit: Unit in Units.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state):
		if Units.arm_of(session.kernel.data, unit) != "fleet":
			continue
		for row in host.regiments_chart().rows:
			if row.label == MilitaryPanel.short(unit.label):
				found = true
				var people := ArmySystem.living_count(session.kernel.data, session.kernel.state, unit.regiment_code)
				assert_eq(int(row.value), people)
				assert_gt(people, int(unit.fleet), "ships are equipment with living crews")
				assert_string_contains(row.text, "%s ships" % UiPalette.format_int(int(unit.fleet)))
	assert_true(found, "the starting realm has a real fleet")
	panel.close()

func test_root_connects_both_hosts_and_keeps_the_modal_lazy() -> void:
	session.run(&"start_campaign", [44])
	var root: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(root)
	await wait_process_frames(2)
	assert_null(root.recruitment_panel())
	for screen: GameShell.State in [GameShell.State.COURT, GameShell.State.CONVERSATION]:
		root._switch_to(screen)
		root.current_screen.military_panel().recruitment_requested.emit()
		assert_true(root.recruitment_panel().visible)
		assert_true(session.clock.is_holding("recruitment"))
		root.recruitment_panel().close()
		assert_false(session.clock.is_holding("recruitment"))

func test_escape_closes_recruitment_before_pause_menu_and_scene_keeps_look() -> void:
	session.run(&"start_campaign", [44])
	var root: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(root)
	await wait_process_frames(2)
	root._switch_to(GameShell.State.COURT)
	root.open_recruitment()
	var panel := root.recruitment_panel()
	var frame := panel.get_node("Frame") as PanelContainer
	var bounds := [frame.anchor_left, frame.anchor_right, frame.anchor_top, frame.anchor_bottom]
	var key := InputEventKey.new()
	key.keycode = KEY_ESCAPE
	key.pressed = true
	root.get_viewport().push_input(key)
	await wait_process_frames(1)
	assert_false(panel.visible)
	assert_false(root.pause_menu().visible)
	panel.open()
	assert_eq([frame.anchor_left, frame.anchor_right, frame.anchor_top, frame.anchor_bottom], bounds)
	assert_eq((panel.get_node("%Confirm") as Button).theme_type_variation, &"CardCommand")

func test_refusal_has_warning_theme_and_only_shows_when_refused() -> void:
	var panel := _panel()
	var warning := panel.get_node_or_null("%Refusal") as Label
	assert_not_null(warning, "refusal has its own editor-authored label")
	if warning == null:
		return
	assert_eq(warning.theme_type_variation, &"CardWarn")
	assert_eq(warning.get_theme_font_size("font_size"), (panel.get_node("%Quote") as Label).get_theme_font_size("font_size"))
	assert_false(warning.visible)
	session.fixture(func(s: GameState) -> void: s.metrics["treasury"] = 0)
	panel.refresh_quote()
	assert_true(warning.visible)
	assert_string_contains(warning.text, "treasury")
	assert_string_contains(panel.quote_text(), warning.text)
	session.fixture(func(s: GameState) -> void: s.metrics["treasury"] = 10000000)
	panel.refresh_quote()
	assert_false(warning.visible)
	assert_string_contains(panel.quote_text(), "2 / day")
	assert_false(panel.quote_text().contains("2–2 / day"))

func test_quote_shows_engine_monthly_wages_in_affordable_and_refused_states() -> void:
	var panel := _panel()
	for gold: int in [10000000, 0]:
		session.fixture(func(s: GameState) -> void: s.metrics["treasury"] = gold)
		panel.refresh_quote()
		var quote: RecruitmentProject.Quote = panel.offer()
		var monthly := int(quote.quality["monthly_wages"])
		assert_string_contains(panel.quote_text(), "Military wages: %s gold / month" % UiPalette.format_int(monthly))

func test_completed_assembly_displays_actual_survivors_instead_of_quoted_share() -> void:
	var panel := _panel()
	var levy := _levy("complete")
	levy.completion_composition["test"] = RecruitmentProject.People.of(270, 59, 1)
	session.fixture(func(st: GameState) -> void: st.recruitment_projects["after-losses"] = levy)
	panel.refresh_quote()
	var text := (panel.get_node("%Projects") as Label).text
	assert_string_contains(text, "Actual survivors: 330 people")
	assert_string_contains(text, "60 nobles (18.18%, commander included)")


func test_the_companies_for_hire_say_both_costs_and_one_is_hired() -> void:
	var panel := _panel()
	var offers := panel.get_node("%Companies").get_children()
	assert_eq(offers.size(), session.kernel.data.companies.size())
	var foot := session.kernel.data.companies["ravens"]
	var words: String = (offers[0].get_node("%Terms") as Label).text
	assert_string_contains(words, "The Raven Company")
	assert_string_contains(words, UiPalette.format_int(foot.gold))
	assert_string_contains(words, "%d gold a month" % Companies.month_gold(session.kernel.data, foot))
	var button := offers[0].get_node("%Hire") as Button
	assert_false(button.disabled)
	watch_signals(panel)
	button.pressed.emit()
	await wait_process_frames(2)
	assert_signal_emitted(panel, "recruited")
	assert_eq(Companies.serving(session.kernel.state), "ravens")
	panel.open()
	assert_true((offers[1].get_node("%Hire") as Button).disabled, "one at a time")
	assert_string_contains((offers[1].get_node("%Refusal") as Label).text, "Only one company")
