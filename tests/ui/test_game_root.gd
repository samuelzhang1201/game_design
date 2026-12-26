extends SessionTest

const BattleScenario := preload("res://tests/fixtures/battle_scenario.gd")
const SuiteData := preload("res://tests/suite_data.gd")
const Rows := preload("res://tests/view_rows.gd")
var _battle_original_data: DataRepository

## Controller tests replace only the view; the real-scene acceptance test stays separate.
class EncounterPanelDouble extends BattleEncounterPanel:
	var shown_decision: DecisionView = null
	var centered_rect: Rect2
	func _ready() -> void:
		hide()
	func open(_repo: DataRepository, _state: GameState, decision: DecisionView) -> void:
		shown_decision = decision
		show()
	func center_on(map_rect: Rect2) -> void:
		centered_rect = map_rect

func after_each() -> void:
	if _battle_original_data != null:
		session.run(&"restart")
		session.use_data(_battle_original_data)
		_battle_original_data = null

func _battle_root(two := false, day := 10, real_panel := false) -> GameRoot:
	_battle_original_data = session.kernel.data
	session.run(&"restart")
	session.use_data(SuiteData.open_country(SuiteData.repo())) # Encounter controls use legal open formation ground.
	session.kernel.data.balance["map3d_default"] = 0.0
	session.run(&"adopt_state", [BattleScenario.two_battles(session.kernel.data, day) if two else BattleScenario.contact(session.kernel.data, day)])
	session.run(&"adopt_state", [session.kernel.state])
	session.fixture(func(s: GameState) -> void: SuiteData.summoned(session.kernel.data, s))
	var root := _root()
	root.set_process(false)
	if not real_panel:
		root.battles.encounter = load("res://scenes/panels/battle_encounter_panel.tscn").instantiate()
		root.battles.encounter.set_script(EncounterPanelDouble)
		root.battles.make_encounter()
	root._switch_to(GameShell.State.COURT)
	return root

func _confirm_encounter() -> void:
	assert_true(session.kernel.command_kinds().has(&"resolve_battle_decision"), "the session owns encounter acknowledgements")
	if not session.kernel.command_kinds().has(&"resolve_battle_decision"):
		return
	var pending := session.kernel.state.day_resolution.pending_decision
	assert_false(pending.is_empty())
	if pending.is_empty():
		return
	var out: DecisionReply = session.run(&"resolve_battle_decision", [String(pending["token"]), "continue"])
	assert_eq(out.status, "accepted")
	assert_gt(session.clock.speed, 0, "the face-off's continue runs the clock on (2026-12-03)")

func test_encounter_stops_catchup() -> void:
	var root := _battle_root()
	session.clock.set_speed(1)
	root._process(40.0)
	assert_eq(session.clock.speed, 0, "stop at the first eight-second boundary")
	assert_eq(root.play_clock().banked(), 0.0, "discard the remaining four days")
	assert_eq(session.clock.day_progress, 0.0)
	assert_eq(session.kernel.state.day, 10)
	assert_eq(session.kernel.state.battles.size(), 1)
	assert_eq(session.kernel.state.battles[0].rounds, 0)
	for table: Dictionary in [session.kernel.state.regiments, session.kernel.state.foes]:
		for entry: Regiment in table.values():
			assert_eq(entry.dead + entry.wounded, 0)
	_confirm_encounter()
	assert_eq(root.play_clock().banked(), 0.0)
	if not session.kernel.command_kinds().has(&"resolve_battle_decision"):
		return
	root._process(0.0)
	assert_eq(session.kernel.state.day, 11, "resume the paid-for day immediately")
	assert_null(session.kernel.state.day_resolution)
	root._process(7.9)
	assert_eq(session.kernel.state.day, 11)
	root._process(0.1)
	assert_eq(session.kernel.state.day, 12)

func test_encounter_preserves_selected_speed(speed = use_parameters([1, 2, 4])) -> void:
	var root := _battle_root()
	session.clock.set_speed(speed)
	var seconds := 8.0 / float(speed)
	root._process(seconds - 0.1)
	assert_null(session.kernel.state.day_resolution)
	root._process(0.1)
	assert_eq(session.clock.speed, 0)
	_confirm_encounter()
	if not session.kernel.command_kinds().has(&"resolve_battle_decision"):
		return
	assert_eq(session.clock.speed, speed)
	root._process(0.0)
	assert_eq(session.kernel.state.day, 11)
	root._process(seconds - 0.1)
	assert_eq(session.kernel.state.day, 11)
	root._process(0.1)
	assert_eq(session.kernel.state.day, 12)

func test_decision_lock_survives_other_windows() -> void:
	var root := _battle_root()
	session.clock.set_speed(4)
	root._process(2.0)
	assert_true(session.clock.is_holding("battle_decision"))
	for holder: String in ["ledger", "war_room"]:
		session.clock.hold(holder)
		session.clock.release(holder)
		ClockControls.toggle(session.clock)
		assert_eq(session.clock.speed, 0)
	session.clock.release("", true)
	assert_true(session.clock.is_holding("battle_decision"), "view reset cannot dismiss a saved decision")
	_confirm_encounter()
	assert_false(session.clock.is_holding("battle_decision"))

func test_encounter_load_restores_pending_decision() -> void:
	var root := _battle_root()
	session.clock.set_speed(4)
	root._process(2.0)
	var pending: Dictionary = session.kernel.state.day_resolution.pending_decision.duplicate(true)
	assert_true(session.run(&"save_campaign", [session.save_path, session.clock.resume_speed]))
	session.run(&"restart")
	session.clock.set_resume_speed(1)  # a fresh process has no in-memory speed preference
	assert_eq(session.run(&"load_campaign", [session.save_path]), Kernel.Result.OK)
	assert_eq(session.kernel.state.day_resolution.pending_decision, pending)
	assert_true(session.clock.is_holding("battle_decision"))
	assert_eq(session.clock.speed, 0)
	assert_not_null(session.kernel.engine, "load can resume without an earlier campaign engine")
	_confirm_encounter()
	assert_eq(session.clock.speed, 4, "the interrupted save remembers the selected speed")

func test_multiple_first_encounters_each_require_confirmation() -> void:
	var root := _battle_root(true)
	session.clock.set_speed(1)
	root._process(40.0)
	var first: String = session.kernel.state.day_resolution.pending_decision["token"]
	_confirm_encounter()
	if not session.kernel.command_kinds().has(&"resolve_battle_decision"):
		return
	root._process(0.0)
	var second: String = session.kernel.state.day_resolution.pending_decision["token"]
	assert_ne(first, second)
	assert_eq(session.clock.speed, 0)
	assert_eq(session.kernel.state.day, 10)
	_confirm_encounter()
	root._process(0.0)
	assert_eq(session.kernel.state.day, 11)
	root._process(8.0)
	assert_eq(session.kernel.state.day, 12, "ongoing battles do not repeat first encounter pauses")

func test_encounter_month_end_only_publishes_after_completion() -> void:
	var root := _battle_root(false, 30)
	var tally := EventTally.new(session).watch(&"month_closed")
	session.clock.set_speed(1)
	root._process(40.0)
	assert_eq(session.kernel.state.tick, 1)
	assert_eq(session.kernel.state.day, 30)
	assert_eq(tally.count(&"month_closed"), 0)
	var blocked: DayReply = session.run(&"advance_day")
	assert_eq(blocked.status, "blocked")
	assert_false(bool(blocked.ticked), "no completed-day output while blocked")
	_confirm_encounter()
	root._process(0.0)
	assert_eq(session.kernel.state.tick, 2)
	assert_eq(session.kernel.state.day, 1)
	assert_eq(tally.count(&"month_closed"), 1)

func test_encounter_refuses_stale_invalid_and_repeated_choices() -> void:
	var root := _battle_root()
	session.clock.set_speed(1)
	root._process(8.0)
	var token: String = session.kernel.state.day_resolution.pending_decision["token"]
	var before := SaveLoad.state_hash(session.kernel.state)
	assert_eq(session.run(&"resolve_battle_decision", ["wrong", "continue"]).status, "stale")
	assert_eq(session.run(&"resolve_battle_decision", [token, "wrong"]).status, "invalid")
	assert_eq(SaveLoad.state_hash(session.kernel.state), before)
	assert_true(session.clock.is_holding("battle_decision"))
	_confirm_encounter()
	before = SaveLoad.state_hash(session.kernel.state)
	assert_eq(session.run(&"resolve_battle_decision", [token, "continue"]).status, "duplicate")
	assert_eq(SaveLoad.state_hash(session.kernel.state), before)
	assert_eq(session.clock.speed, 1, "a repeated choice changes nothing")

func test_ordinary_reinforcement_does_not_repeat_encounter_pause() -> void:
	var root := _battle_root()
	session.clock.set_speed(1)
	root._process(8.0)
	var battle: Battle = session.kernel.state.battles[0]
	var code := String(battle.def.units[0])
	var reinforcement := code + "_fixture_reinforcement"
	session.fixture(func(s: GameState) -> void: s.army_roster[reinforcement] = session.kernel.state.army_roster[code].clone())
	session.fixture(func(s: GameState) -> void: Unit.edit_of(s, reinforcement).regiment_code = reinforcement)
	session.fixture(func(s: GameState) -> void: s.regiments[reinforcement] = session.kernel.state.regiments[code].clone() as Regiment)
	assert_true(session.fixture(func(st: GameState) -> Variant: return BattleContacts.join(session.kernel.data, st, battle.id, reinforcement, "def")))
	_confirm_encounter()
	root._process(0.0)
	assert_eq(session.clock.speed, 1)
	assert_eq(session.kernel.state.day, 11)
	assert_true(session.kernel.query(&"pending_decision").is_empty())

func test_manual_pause_keeps_the_partial_day() -> void:
	var root := _battle_root()
	session.clock.set_speed(1)
	root._process(6.0)
	ClockControls.toggle(session.clock)
	assert_eq(session.clock.day_progress, 0.75, "the pause holds the day where it stands")
	root._process(40.0)
	assert_eq(session.clock.day_progress, 0.75, "and no time passes under it")
	ClockControls.toggle(session.clock)
	root._process(1.0)
	assert_eq(session.clock.day_progress, 0.875, "the day runs on from there")
	assert_null(session.kernel.state.day_resolution)
	assert_eq(session.clock.speed, 1)

func test_compatibility_tick_resumes_day_without_publishing_empty_month() -> void:
	var root := _battle_root()
	var previous := TickReport.new()
	previous.tick = 1
	session.kernel.current_report = previous
	session.clock.set_speed(1)
	root._process(8.0)
	_confirm_encounter()
	var tally := EventTally.new(session).watch(&"month_closed")
	session.run(&"next_tick")
	assert_eq(session.kernel.state.day, 11)
	assert_eq(session.kernel.current_report, previous)
	assert_eq(tally.count(&"month_closed"), 0)

func test_blocked_day_keeps_notifications_across_json_load() -> void:
	var root := _battle_root()
	var cells := MapManors.manors_of_house(session.kernel.data, session.kernel.state, MapManors.crown(session.kernel.state),
		session.kernel.data.resolve_realm("player_realm"))
	var cell := int(cells[0])
	assert_true(session.fixture(func(st: GameState) -> Variant: return ManorBuildings.start_work(session.kernel.data, st, cell, "chapel", "test")))
	session.fixture(func(st: GameState) -> void:
		var work := ManorWork.edit_of(st, 0)
		work.days = 10
		work.done = 2900)
	var spy: Courier = session.fixture(func(st: GameState) -> Variant: return CourierSystem.dispatch_spy(session.kernel.data, st, Vector2(500, 300)))
	session.fixture(func(st: GameState) -> void:
		var arrived := Courier.edit_of(st, spy.id)
		arrived.stand(arrived.aim())
		arrived.path = [])
	session.clock.set_speed(1)
	root._process(8.0)
	assert_false(root.report_popup().visible, "daily notices wait until completion")
	assert_gt(session.kernel.state.next_missive_id, 0, "the spy reported before encounter interruption")
	assert_gt(session.kernel.state.manor_works[0].progress(session.kernel.state.absolute_day()), 0.3)
	assert_true(session.run(&"save_campaign", [session.save_path, session.clock.resume_speed]))
	root.load_saved_reign()
	var got: Array[String] = []
	var handler := func(m: Dictionary) -> void: got.append(Words.text(session.kernel.data, session.kernel.state, m))
	session.news_published.connect(handler)
	_confirm_encounter()
	root._process(0.0)
	assert_true(root.report_popup().visible, "the saved pre-contact spy report opens once the day completes")
	assert_eq(session.clock.speed, 0)
	assert_eq(got.filter(func(line: String) -> bool: return "is 30% done" in line).size(), 1)
	root._process(40.0)
	assert_eq(got.filter(func(line: String) -> bool: return "is 30% done" in line).size(), 1)
	session.news_published.disconnect(handler)

func test_encounter_controller_routes_requests_and_restores_confirmation() -> void:
	var root := _battle_root()
	session.clock.set_speed(4)
	root._process(2.0)
	var panel := root.battles.encounter as EncounterPanelDouble
	var pending := BattlePresentation.decision(session.kernel.data, session.kernel.state, session.kernel.query(&"pending_decision"))
	assert_true(panel.visible)
	assert_eq(Rows.of(panel.shown_decision), Rows.of(pending))
	assert_eq(panel.centered_rect, (root.current_screen.map_panel() as Control).get_global_rect())
	assert_lt(panel.get_index(), root._pause_menu.get_index(), "pause menu remains reachable above the encounter")
	panel.decision_selected.emit("stale", "continue")
	assert_true(panel.visible, "an invalid request does not dismiss the encounter")
	assert_eq(Rows.of(BattlePresentation.decision(session.kernel.data, session.kernel.state, session.kernel.query(&"pending_decision"))), Rows.of(pending))
	panel.deployment_requested.emit()
	assert_true(root.war_room_screen() == null or not root.war_room_screen().visible, "the deployment is looked at on the 3D map")
	assert_false(panel.visible, "deployment is accessible while the decision remains pending")
	root.battles.refresh_encounter()
	assert_false(panel.visible, "the notice stays away while the deployment is under review")
	assert_true(session.clock.is_holding("battle_decision"))
	assert_eq(Rows.of(BattlePresentation.decision(session.kernel.data, session.kernel.state, session.kernel.query(&"pending_decision"))), Rows.of(pending))
	var back := root.battles.strip.get_node("%Back") as Button
	assert_true(back.is_visible_in_tree(), "the way back stands over the map")
	back.pressed.emit()
	assert_false(back.visible)
	assert_true(panel.visible, "closing deployment returns to the same confirmation")
	assert_eq(Rows.of(panel.shown_decision), Rows.of(pending))
	ClockControls.toggle(session.clock)
	assert_eq(session.clock.speed, 0)
	assert_true(session.run(&"save_campaign", [session.save_path, session.clock.resume_speed]))
	root.restart_reign()
	assert_false(panel.visible)
	root.load_saved_reign()
	assert_true(panel.visible, "load from the title restores the saved encounter")
	assert_eq(Rows.of(panel.shown_decision), Rows.of(pending))
	panel.decision_selected.emit(pending.token, "continue")
	assert_false(panel.visible)
	assert_false(session.clock.is_holding("battle_decision"))
	assert_gt(session.clock.speed, 0, "the click runs the clock on (2026-12-03)")
	root._process(0.0)
	assert_eq(session.kernel.state.day, 11, "the routed choice permits the already-paid day to finish")

func test_encounter_panel_is_request_only_and_restores_after_load() -> void:
	var scene_path := "res://scenes/panels/battle_encounter_panel.tscn"
	assert_true(ResourceLoader.exists(scene_path), "encounter look is an editor-authored scene")
	if not ResourceLoader.exists(scene_path):
		return
	var root := _battle_root(false, 10, true)
	session.clock.set_speed(1)
	root._process(8.0)
	var panel: Control = root.find_child("BattleEncounterPanel", true, false)
	assert_not_null(panel)
	if panel == null:
		return
	await wait_process_frames(5)
	assert_true(panel.visible)
	var map_rect: Rect2 = root.current_screen.map_panel().get_global_rect()
	var window_rect := (panel.get_node("Center/Window") as Control).get_global_rect()
	assert_true(map_rect.encloses(window_rect), "wrapped-label layout must keep the real window inside the map")
	assert_eq((panel.get_node("Center") as Control).size, map_rect.size)
	var standalone: Control = load(scene_path).instantiate()
	add_child_autofree(standalone)
	standalone.call("open", session.kernel.data, session.kernel.state, BattlePresentation.decision(session.kernel.data, session.kernel.state, session.kernel.query(&"pending_decision")))
	watch_signals(standalone)
	var before := SaveLoad.state_hash(session.kernel.state)
	(standalone.find_child("Continue", true, false) as Button).pressed.emit()
	assert_signal_emit_count(standalone, "decision_selected", 1)
	assert_eq(SaveLoad.state_hash(session.kernel.state), before, "panel only requests an acknowledgement")
	assert_true(session.run(&"save_campaign", [session.save_path, session.clock.resume_speed]))
	root.restart_reign()
	root.load_saved_reign()
	assert_true(panel.visible, "loaded pending decision reopens the same window")
	assert_true(session.clock.is_holding("battle_decision"))

func _root() -> GameRoot:
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	return r

func test_bgm_plays_from_startup_and_loops() -> void:
	var r := _root()
	await wait_process_frames(2)
	var bgm := r.bgm_player()
	assert_not_null(bgm, "BGM player exists from app start")
	assert_not_null(bgm.stream, "assets/audio/BGM.mp3 loaded")
	assert_true((bgm.stream as AudioStreamMP3).loop, "track loops")
	assert_true(bgm.playing, "music is playing on the menu")
	# Survives screen swaps: GameRoot owns it, screens come and go.
	r.current_screen.start_requested.emit()
	await wait_process_frames(2)
	assert_true(bgm.playing, "music continues into the campaign")

func test_space_starts_campaign() -> void:
	var r := _root()
	await wait_process_frames(2)
	r.current_screen.start_requested.emit()
	await wait_process_frames(2)
	assert_ne(r.state, GameShell.State.MENU)
	assert_not_null(session.kernel.state)
	# GameRoot drives the single next_tick(): a second one from a screen would
	# silently discard tick 1's report.
	assert_eq(session.kernel.state.tick, 1)

## No stall as the game opens: Start makes the reign and
## its opening month in one frame, under the title, and lays the first screen
## in the next; a second Start in between begins nothing more.
func test_the_reign_begins_over_two_frames() -> void:
	var r := _root()
	await wait_process_frames(2)
	r.current_screen.start_requested.emit()
	assert_eq(r.state, GameShell.State.MENU, "the title still stands this frame")
	assert_not_null(session.kernel.state, "but the reign is made")
	assert_eq(session.kernel.state.tick, 1, "with its opening month")
	r.current_screen.start_requested.emit()
	await wait_process_frames(2)
	assert_eq(r.state, GameShell.State.CONVERSATION, "the first screen is laid the next frame")
	assert_eq(session.kernel.state.tick, 1, "a second Start began nothing more")

## The heavy art is read on worker threads, and no screen is made beside them
## (BootLoads: the launch can hang otherwise): the title stands
## before the first load, and the overlays wait for the last.
func test_no_screen_is_made_beside_the_threaded_loads() -> void:
	GameShell.stepwise_overlays = true
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	var beside: Array = []
	r.child_entered_tree.connect(func(n: Node) -> void:
		if BootLoads.loading():
			beside.append(n.name))
	add_child_autofree(r)
	await wait_until(r.overlays_are_ready, 20.0)
	GameShell.stepwise_overlays = false
	assert_true(r.overlays_are_ready())
	assert_false(BootLoads.loading(), "every load came in")
	assert_eq(beside, [], "nothing was made meanwhile")
	assert_not_null(r.current_screen)

## Two lanes that read a file in common could wait for each other (BootLoads). A
## script is in both only when the game has it loaded already.
func test_the_boots_lanes_read_no_file_in_common() -> void:
	var repo: DataRepository = session.kernel.data
	var before: float = repo.balance["map3d_default"]
	repo.balance["map3d_default"] = 1.0
	var lanes := BootLoads.lanes_of(repo, GameShell.OVERLAY_SCENES)
	repo.balance["map3d_default"] = before
	assert_eq(lanes.size(), 2)
	var seen := {}
	for i in lanes.size():
		var files := {}
		for path: String in lanes[i]:
			_files_under(path, files)
		assert_gt(files.size(), lanes[i].size(), "the dependencies are read")
		for path: String in files:
			assert_false(seen.has(path) and not path.ends_with(".gd"), "%s is in two lanes" % path)
			seen[path] = true

func _files_under(path: String, files: Dictionary) -> void:
	if files.has(path):
		return
	files[path] = true
	for d: String in ResourceLoader.get_dependencies(path):
		_files_under(d.get_slice("::", 2) if d.contains("::") else d, files)

func test_r_restarts_to_menu() -> void:
	var r := _root()
	await wait_process_frames(2)
	r.current_screen.start_requested.emit()
	await wait_process_frames(2)
	var key := InputEventKey.new()
	key.keycode = KEY_R
	key.pressed = true
	r._unhandled_input(key)
	await wait_process_frames(2)
	assert_eq(r.state, GameShell.State.MENU)
	assert_null(session.kernel.state)

func _menu_btn(r: GameRoot, node_name: String) -> Button:
	return r.pause_menu().find_child(node_name, true, false)

func _graphics_btn(r: GameRoot, node_name: String) -> Button:
	r.open_graphics_page()
	return r.graphics_page().find_child(node_name, true, false)

## The Graphics page opens from the title and from the pause menu, whose window waits behind it.
func test_the_graphics_page_opens_from_both_menus() -> void:
	var r := _root()
	await wait_process_frames(2)
	(r.current_screen as MainMenu).row("Graphics").pressed.emit()
	assert_true(r.graphics_page().visible, "over the title")
	r.graphics_page()._input(_space())
	assert_eq(r.state, GameShell.State.MENU, "Space begins no reign under it")
	(r.graphics_page().find_child("Back", true, false) as Button).pressed.emit()
	assert_false(r.graphics_page().visible)
	r.current_screen.start_requested.emit()
	await wait_process_frames(2)
	session.menu_requested.emit()
	_menu_btn(r, "Graphics").pressed.emit()
	var window := r.pause_menu().get_node("Panel") as Control
	assert_true(r.graphics_page().visible and r.pause_menu().visible, "the pause menu stays open, and the clock stopped")
	assert_false(window.visible, "its window waits")
	assert_eq(r.graphics_page().get_index(), r.get_child_count() - 1, "the page is on top")
	var key := InputEventKey.new()
	key.keycode = KEY_ESCAPE
	key.pressed = true
	r.graphics_page()._input(key)
	assert_false(r.graphics_page().visible, "Esc goes back")
	assert_true(window.visible and r.pause_menu().visible, "to the pause menu")

## The sky's way is applied to the map at once and remembered.
func test_the_day_and_night_row_turns_the_maps_sky() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSettings.path))
	var r := _root()
	await wait_process_frames(2)
	assert_eq(Map3DDaylight.mode, "month", "a first run's sky goes by the month")
	var button := _graphics_btn(r, "Daylight")
	assert_eq(button.text, "Day and night: By the month")
	button.pressed.emit()
	button.pressed.emit()
	assert_eq(Map3DDaylight.mode, "day")
	assert_eq(button.text, "Day and night: Always day")
	var again := _root()
	await wait_process_frames(2)
	assert_eq(again.settings().daylight(), "day", "remembered by the next session")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSettings.path))
	Map3DDaylight.mode = "month"

## The fires' shadows go off at once and stay off in the next session.
func test_the_fire_shadows_row_turns_them_off() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSettings.path))
	var r := _root()
	await wait_process_frames(2)
	assert_true(Map3DFireShadows.on, "a first run has them")
	var button := _graphics_btn(r, "FireShadows")
	assert_eq(button.text, "Fire shadows: On")
	button.pressed.emit()
	assert_false(Map3DFireShadows.on)
	assert_eq(button.text, "Fire shadows: Off")
	var again := _root()
	await wait_process_frames(2)
	assert_false(again.settings().fire_shadows(), "remembered by the next session")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSettings.path))
	Map3DFireShadows.on = true

## Pause menu: the TopBar's MENU button (via
## Session.menu_requested) opens Resume / Save / Load / Restart / Quit; it
## stays hidden on the main menu, and Restart lands back there.
func test_pause_menu_opens_via_signal_and_restart_returns_to_menu() -> void:
	var r := _root()
	await wait_process_frames(2)
	session.menu_requested.emit()
	assert_false(r.pause_menu().visible, "no pause menu on the main menu screen")
	r.current_screen.start_requested.emit()
	await wait_process_frames(2)
	session.menu_requested.emit()
	assert_true(r.pause_menu().visible, "MENU button opens the pause menu in play")
	_menu_btn(r, "Resume").pressed.emit()
	assert_false(r.pause_menu().visible, "Resume closes it")
	session.menu_requested.emit()
	_menu_btn(r, "Restart").pressed.emit()
	await wait_process_frames(2)
	assert_eq(r.state, GameShell.State.MENU)
	assert_null(session.kernel.state)

## The council's help: a row of the pause menu that belongs to the reign, and not to the player's
## settings.
func test_the_pause_menu_keeps_the_council_proposing() -> void:
	var r := _root()
	await wait_process_frames(2)
	assert_null((r.current_screen as MainMenu).find_child("CouncilHelp", true, false), "there is no reign on the title")
	r.current_screen.start_requested.emit()
	await wait_process_frames(2)
	session.menu_requested.emit()
	var row := _menu_btn(r, "CouncilHelp")
	assert_eq(row.text, "Council proposes orders: first year")
	row.pressed.emit()
	await wait_process_frames(2)
	assert_eq(session.kernel.state.council_phase_kept, CouncilPhase.GUIDED)
	assert_eq(row.text, "Council proposes orders: always")
	var status := r.pause_menu().find_child("Status", true, false) as Label
	assert_eq(status.text, "", "in the first year nothing changes")
	TranslationServer.set_locale("zh")
	await wait_process_frames(2)
	assert_eq(row.text, "大臣代拟命令：一直")
	TranslationServer.set_locale("en")
	row.pressed.emit()
	await wait_process_frames(2)
	assert_eq(session.kernel.state.council_phase_kept, "")
	session.fixture(func(s: GameState) -> void: s.tick = 14)
	row.pressed.emit()
	await wait_process_frames(2)
	assert_string_contains(status.text, "From next month")
	assert_lte((r.pause_menu().get_node("Panel") as Control).get_combined_minimum_size().y,
		float(ProjectSettings.get_setting("display/window/size/viewport_height")), "the menu fits the window")

## Save from the pause menu, restart, load: the loaded campaign resumes at
## court (no pending event) with the saved tick intact.
func test_pause_menu_save_then_load_resumes_at_court() -> void:
	var r := _root()
	await wait_process_frames(2)
	r.current_screen.start_requested.emit()
	await wait_process_frames(2)
	if session.kernel.state.pending_event != null:
		session.run(&"apply_event_choice", [session.kernel.state.pending_event.choices[0].choice_id])
	var saved_tick: int = session.kernel.state.tick
	session.menu_requested.emit()
	_menu_btn(r, "SaveGame").pressed.emit()
	_menu_btn(r, "Restart").pressed.emit()
	await wait_process_frames(2)
	assert_null(session.kernel.state)
	r.current_screen.start_requested.emit()
	await wait_process_frames(2)
	session.menu_requested.emit()
	_menu_btn(r, "LoadGame").pressed.emit()
	await wait_process_frames(2)
	assert_eq(r.state, GameShell.State.COURT, "a clean save resumes at court")
	assert_eq(session.kernel.state.tick, saved_tick, "the loaded realm keeps its date")
	assert_false(r.pause_menu().visible)

## A save carrying an unresolved event resumes on the court with the event
## waiting as its presenter's matter, as in play; clicking the presenter
## brings its choices on.
func test_load_with_pending_event_waits_with_its_presenter() -> void:
	var r := _root()
	await wait_process_frames(2)
	r.current_screen.start_requested.emit()
	await wait_process_frames(2)
	if session.kernel.state.pending_event != null:
		session.run(&"apply_event_choice", [session.kernel.state.pending_event.choices[0].choice_id])
	session.fixture(func(st: GameState) -> Variant: return session.kernel.engine.events._fire("ev_01", st))
	session.menu_requested.emit()
	_menu_btn(r, "SaveGame").pressed.emit()
	_menu_btn(r, "LoadGame").pressed.emit()
	await wait_process_frames(2)
	assert_eq(r.state, GameShell.State.COURT, "the loaded reign waits on the table")
	assert_not_null(session.kernel.state.pending_event, "the event still waits")
	r.audience_with(ConversationBeats.event_presenter(session.kernel.state, session.kernel.data))
	await wait_process_frames(2)
	assert_eq(r.state, GameShell.State.CONVERSATION)
	assert_gt(r.current_screen.reply_buttons().size(), 0,
		"the loaded event's choices are live")

## The HEIGHTS tab: the relief is a theme you ask
## for, so it starts off and the tab hands it to the screen's map.
func test_heights_tab_toggles_the_maps_height_theme() -> void:
	session.run(&"start_campaign", [42])
	session.run(&"next_tick")
	var r := _root()
	await wait_process_frames(2)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(2)
	assert_false(r.height_view(), "off by default")
	assert_eq(r.current_screen.map3d_view()._mode.theme, "")
	r.bottom_bar().button("HEIGHTS").pressed.emit()
	await wait_process_frames(1)
	assert_true(r.height_view())
	assert_eq(r.current_screen.map3d_view()._mode.theme, "heights", "the map follows the tab")

## The WAR ROOM tab opens the plotting
## room over the map, not an info table.
func test_the_war_room_tab_opens_the_plotting_room() -> void:
	assert_true("WAR ROOM" in BottomBar.TABS)
	assert_false("WAR ROOM" in BottomBar.TOGGLES, "it opens a page, it is not a map toggle")
	session.run(&"start_campaign", [42])
	session.run(&"next_tick")
	var r := _root()
	await wait_process_frames(2)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(2)
	r._on_bottom_tab("WAR ROOM")
	assert_true(r.war_room_screen().visible)
	assert_false(r.info_screen().visible, "no info table opens for it")

## The clock: play is the only switch.
## The reign opens on the council, still talking, and pressing play moves
## time there too; on the court, at a speed, days pass in real time and
## works finish; paused, nothing moves. Days are waited for, not counted in
## frames: GameRoot._process banks real time.
func test_the_clock_runs_on_the_council_and_the_court_and_stops_paused() -> void:
	var r := _root()
	await wait_process_frames(2)
	r.current_screen.start_requested.emit()
	await wait_process_frames(2)
	assert_eq(r.state, GameShell.State.CONVERSATION, "the reign opens on the council")
	var day_s: float = session.kernel.data.balance["time_day_seconds"]
	session.kernel.data.balance["time_day_seconds"] = 0.001
	# Tick 1 may have rolled an event; a pending event holds the clock, so
	# clear it to watch the days.
	session.fixture(func(s: GameState) -> void: s.pending_event = null)
	var before: int = session.kernel.state.absolute_day()
	r.current_screen.top_bar().clock_button(1).pressed.emit()
	assert_eq(session.clock.speed, 1)
	await wait_until(func() -> bool: return session.kernel.state.absolute_day() > before, 2.0)
	assert_gt(session.kernel.state.absolute_day(), before, "days pass without Wave them on")
	session.clock.set_speed(0)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(1)
	session.fixture(func(s: GameState) -> void: s.pending_event = null)
	var day_before: int = session.kernel.state.absolute_day()
	await wait_process_frames(5)
	assert_eq(session.kernel.state.absolute_day(), day_before, "paused: nothing moves")
	session.clock.set_speed(4)
	await wait_until(func() -> bool: return session.kernel.state.absolute_day() > day_before, 2.0)
	assert_gt(session.kernel.state.absolute_day(), day_before, "days pass on the court")
	session.clock.set_speed(0)
	var frozen: int = session.kernel.state.absolute_day()
	await wait_process_frames(5)
	assert_eq(session.kernel.state.absolute_day(), frozen, "paused again")
	# A tick rolled by the clock stays on the court unless an event pends.
	if session.kernel.state.pending_event == null:
		assert_eq(r.state, GameShell.State.COURT)
	else:
		assert_eq(r.state, GameShell.State.CONVERSATION, "an event takes the player to the council")
	session.kernel.data.balance["time_day_seconds"] = day_s


## The bench's clock hold writes the state
## through the session, never from GameRoot.
func test_game_holds_the_day_short_of_the_month_end() -> void:
	session.run(&"start_campaign", [42])
	session.fixture(func(s: GameState) -> void: s.day = 20)
	assert_false(session.run(&"hold_day_before_month_end", [25]), "under the ceiling: untouched")
	assert_eq(session.kernel.state.day, 20)
	session.fixture(func(s: GameState) -> void: s.day = 26)
	assert_true(session.run(&"hold_day_before_month_end", [25]))
	assert_eq(session.kernel.state.day, 1, "rolled back to the month's first day")

## The menu switches the music off, and the choice is
## remembered across sessions (user settings, apart from any save). The
## suite's pre-run hook points the settings at a test file.
func test_the_menu_switches_the_music_off_and_remembers() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSettings.path))
	var r := _root()
	await wait_process_frames(2)
	assert_true(r.settings().music_on(), "music is on by default")
	var button := r.find_child("MusicToggle", true, false) as Button
	assert_not_null(button, "the pause menu carries the switch")
	button.pressed.emit()
	assert_false(r.settings().music_on())
	assert_true(r.bgm_player().stream_paused, "the track stops")
	var again := _root()
	await wait_process_frames(2)
	assert_false(again.settings().music_on(), "remembered by the next session")
	assert_true(again.bgm_player().stream_paused)
	again.settings().set_music_on(true)
	assert_false(again.bgm_player().stream_paused, "and back on")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSettings.path))

## The menus' Sound effects row steps through balance.csv's ui_effects_percent_choice_*, silence
## among them, is remembered across sessions, and the effects' audio bus follows it; the music's
## bus stays as it is.
func test_the_effects_row_steps_the_loudness_and_remembers() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSettings.path))
	var bal: Dictionary = session.kernel.data.balance
	var levels := EffectsLoudness.choices(bal)
	assert_has(levels, 0, "silence is among the levels")
	var r := _root()
	await wait_process_frames(2)
	assert_eq(r.settings().effects_percent(), int(bal["ui_effects_percent_default"]), "a first run's default")
	__assert_effects_bus(r.settings().effects_percent())
	var button := _menu_btn(r, "EffectsLoudness")
	assert_not_null(button, "the pause menu carries the row")
	assert_eq(button.get_index(), _menu_btn(r, "MusicToggle").get_index() + 1, "under the music's")
	for i in levels.size():
		var next := levels[(levels.find(r.settings().effects_percent()) + 1) % levels.size()]
		button.pressed.emit()
		assert_eq(r.settings().effects_percent(), next, "a press takes the next level")
		assert_eq(button.text, EffectsLoudness.label(next), "and the row shows it")
		__assert_effects_bus(next)
	assert_eq(r.settings().effects_percent(), int(bal["ui_effects_percent_default"]), "round to where it began")
	while r.settings().effects_percent() != 0:
		button.pressed.emit()
	EffectsLoudness.apply(100)   # as a new process starts
	var again := _root()
	await wait_process_frames(2)
	assert_eq(again.settings().effects_percent(), 0, "remembered by the next session")
	__assert_effects_bus(0)
	assert_false(AudioServer.is_bus_mute(0), "the master bus, the music's, still sounds")
	EffectsLoudness.apply(100)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSettings.path))

func __assert_effects_bus(percent: int) -> void:
	var bus := AudioServer.get_bus_index(EffectsLoudness.BUS)
	assert_gt(bus, 0, "the effects have a bus of their own")
	assert_eq(AudioServer.is_bus_mute(bus), percent == 0, "silent at 0 alone")
	if percent > 0:
		assert_almost_eq(AudioServer.get_bus_volume_db(bus), linear_to_db(percent / 100.0), 0.01)

func test_the_effects_levels_cycle_and_read() -> void:
	var bal := {"ui_effects_percent_choice_1": 100.0, "ui_effects_percent_choice_2": 40.0,
		"ui_effects_percent_choice_3": 0.0}
	assert_eq(EffectsLoudness.choices(bal), [100, 40, 0] as Array[int])
	assert_eq(EffectsLoudness.next_setting(100, bal), 40)
	assert_eq(EffectsLoudness.next_setting(0, bal), 100, "the last wraps to the first")
	assert_eq(EffectsLoudness.label(40), "Sound effects: 40%")
	assert_eq(EffectsLoudness.label(0), "Sound effects: Off")

## The menus' Language row: it offers each loaded table's
## locale, names the language in its own words, speaks the choice at once and
## is remembered; an unknown locale falls back to English.
func test_the_language_row_speaks_the_choice_and_remembers() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSettings.path))
	var r := _root()
	await wait_process_frames(2)
	assert_has(GameSettings.languages(), "en", "English is always offered")
	assert_eq(r.settings().language(), "en", "a first run speaks English")
	assert_eq(TranslationServer.get_locale(), "en")
	var button := r.find_child("Language", true, false) as Button
	assert_not_null(button, "the pause menu carries the row")
	assert_eq(button.text, "Language: English")
	button.pressed.emit()
	var next := GameSettings.languages()[(GameSettings.languages().find("en") + 1) % GameSettings.languages().size()]
	assert_eq(r.settings().language(), next, "a press takes the next language")
	assert_eq(TranslationServer.get_locale(), next)
	# what is open is re-worded at once: the bottom bar's tab reads its
	# caption in the chosen language
	var families := r.find_child("Families", true, false) as Button
	assert_not_null(families, "the bottom bar is open")
	if families != null:
		assert_eq(families.text, String(TranslationServer.translate(
			SceneWords.key_of("res://scenes/hud/bottom_bar.tscn", "Bar/Row/Families", "text"))))
	var again := _root()
	await wait_process_frames(2)
	assert_eq(again.settings().language(), next, "remembered by the next session")
	again.settings().set_language("xx")
	assert_eq(again.settings().language(), "en", "a locale with no table falls back to English")
	assert_eq(TranslationServer.get_locale(), "en")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSettings.path))

## The menus' Frame rate
## row caps Engine.max_fps at a first run's ui_frame_cap_default, cycles the
## balance.csv choices (0 = unlimited) and is remembered; the suite forces 0
## (tests/pre_run.gd) and a cap forced over the setting is the one that runs.
func test_the_frame_rate_row_caps_the_engine_and_remembers() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSettings.path))
	var bal: Dictionary = session.kernel.data.balance
	var was_forced := FrameCap.forced
	FrameCap.forced = -1
	var r := _root()
	await wait_process_frames(2)
	assert_eq(r.settings().frame_cap(), int(bal["ui_frame_cap_default"]), "a first run's default")
	assert_eq(Engine.max_fps, int(bal["ui_frame_cap_default"]), "and the engine runs at it")
	var button := _graphics_btn(r, "FrameCap")
	assert_not_null(button, "the Graphics page carries the row")
	button.pressed.emit()
	var next := FrameCap.next_setting(int(bal["ui_frame_cap_default"]), bal)
	assert_eq(r.settings().frame_cap(), next, "a press takes the next choice")
	assert_eq(Engine.max_fps, next, "and caps the engine at once")
	assert_eq(button.text, FrameCap.label(next))
	var again := _root()
	await wait_process_frames(2)
	assert_eq(again.settings().frame_cap(), next, "remembered by the next session")
	FrameCap.forced = 0
	again.settings().cycle_frame_cap()
	assert_eq(Engine.max_fps, 0, "a forced cap wins over the setting")
	FrameCap.forced = was_forced
	FrameCap.apply(0)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSettings.path))

func test_the_frame_cap_choices_cycle_and_read() -> void:
	var bal := {"ui_frame_cap_default": 60.0, "ui_frame_cap_choice_1": 30.0,
		"ui_frame_cap_choice_2": 60.0, "ui_frame_cap_choice_3": 0.0}
	assert_eq(FrameCap.choices(bal), [30, 60, 0] as Array[int])
	assert_eq(FrameCap.next_setting(30, bal), 60)
	assert_eq(FrameCap.next_setting(0, bal), 30, "the last wraps to the first")
	assert_eq(FrameCap.next_setting(45, bal), 30, "an unknown value starts the cycle")
	assert_eq(FrameCap.label(0), "Frame rate: Unlimited")
	assert_eq(FrameCap.label(60), "Frame rate: 60")

func _space() -> InputEventKey:
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	return key

## Space stops a running clock
## and runs a stopped one again at the speed it last ran.
func test_space_pauses_and_resumes_the_game() -> void:
	var r := _root()
	await wait_process_frames(2)
	r.current_screen.start_requested.emit()
	await wait_process_frames(2)
	session.clock.set_speed(int(session.kernel.data.bal("time_speed_fast")))
	r._input(_space())
	assert_eq(session.clock.speed, 0, "Space pauses")
	r._input(_space())
	assert_eq(session.clock.speed, int(session.kernel.data.bal("time_speed_fast")), "and resumes at the speed it ran")
	session.clock.set_speed(0)
	r.toggle_pause_menu()
	r._input(_space())
	assert_eq(session.clock.speed, 0, "not under the pause menu")
	r.toggle_pause_menu()
	var box := LineEdit.new()
	r.add_child(box)
	box.grab_focus()
	r._input(_space())
	assert_eq(session.clock.speed, 0, "a space typed in a text box is a space")
	box.queue_free()

## The title screen and the pause menu carry the same settings rows
## and the same Quit, and a setting turned in one is read in the other.
func test_the_title_and_pause_menus_share_their_settings() -> void:
	var r := _root()
	await wait_process_frames(2)
	var title: MainMenu = r.current_screen
	for n: String in ["MusicToggle", "EffectsLoudness", "Graphics", "DevMode", "Language", "Quit"]:
		var a := title.row(n)
		var b := _menu_btn(r, n)
		assert_not_null(a, "the title screen has " + n)
		assert_not_null(b, "the pause menu has " + n)
		if a != null and b != null:
			assert_eq(a.text, b.text, n + " reads the same in both")
	var was := r.settings().dev_mode()
	title.row("DevMode").pressed.emit()
	assert_eq(r.settings().dev_mode(), not was)
	assert_eq(_menu_btn(r, "DevMode").text, title.row("DevMode").text,
		"the pause menu's row follows")
	r.settings().set_dev_mode(was)

## The FPS row shows the frame counter whatever DEV MODE says, and the
## choice is remembered.
func test_the_fps_row_shows_the_counter_apart_from_dev_mode() -> void:
	var r := _root()
	await wait_process_frames(2)
	var was_fps := r.settings().show_fps()
	var was_dev := r.settings().dev_mode()
	r.settings().set_dev_mode(false)
	r.settings().set_show_fps(false)
	var row := _graphics_btn(r, "FpsToggle")
	assert_eq(row.text, "FPS: Off")
	row.pressed.emit()
	assert_true(r.fps_counter().visible, "the row shows the counter without dev mode")
	assert_eq(row.text, "FPS: On")
	assert_true(r.fps_counter().text().ends_with(" FPS"), "it reads frames a second")
	var cfg := ConfigFile.new()
	cfg.load(GameSettings.path)
	assert_true(bool(cfg.get_value("graphics", "show_fps", false)), "remembered in the settings")
	r.settings().set_dev_mode(true)
	r.settings().set_dev_mode(false)
	assert_true(r.fps_counter().visible, "dev mode no longer drives it")
	r.settings().set_show_fps(false)
	assert_false(r.fps_counter().visible, "off, it is gone")
	r.settings().set_dev_mode(true)
	assert_false(r.fps_counter().visible, "dev mode alone does not show it")
	r.settings().set_dev_mode(was_dev)
	r.settings().set_show_fps(was_fps)


## What a menu's status line says is worded again when the language is chosen under it.
func test_the_status_lines_follow_a_change_of_language() -> void:
	session.run(&"restart")
	TranslationServer.set_locale("en")
	var r := _root()
	await wait_process_frames(2)
	TranslationServer.set_locale("en")   # the root applies the saved language as it starts
	(r.current_screen as MainMenu).show_load_failed()
	var title := r.current_screen.find_child("Status", true, false) as Label
	var english := title.text
	TranslationServer.set_locale("zh")
	var title_said := title.text
	var no_save := Words.say(null, null, "ui.menu.no_save")
	TranslationServer.set_locale("en")
	r._on_menu_save()   # no reign to save
	var pause := r.pause_menu().find_child("Status", true, false) as Label
	TranslationServer.set_locale("zh")
	var pause_said := pause.text
	var nothing := Words.say(null, null, "ui.menu.nothing_to_save")
	TranslationServer.set_locale("en")
	assert_eq(english, "No saved realm found.")
	assert_eq(title_said, no_save)
	assert_eq(pause_said, nothing)
