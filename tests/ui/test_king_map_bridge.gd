extends SessionTest

const SuiteData := preload("res://tests/suite_data.gd")
const Bridge := preload("res://scripts/ui/king_map_bridge.gd")

var _previous_data: DataRepository

func before_each() -> void:
	_previous_data = session.kernel.data

func after_each() -> void:
	session.run(&"restart")
	session.use_data(_previous_data)

func test_royal_popup_starts_closed_until_requested() -> void:
	var menu := load("res://scenes/panels/king_order_menu.tscn").instantiate() as KingOrderMenu
	add_child_autofree(menu)
	assert_false(menu.visible, "the exclusive royal popup must not intercept startup keyboard input")

func test_projection_keeps_route_corners_and_never_advances_live_king() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 993)
	state.king_state = King.from_dict({"x_m": 1000, "y_m": 2000, "route": [[2000, 2000], [2000, 42000]],
		"follow_code": "", "travel_state": "travelling", "last_advanced_day": 0})
	var before := state.king_state.to_dict()
	var bridge := Bridge.new()
	var snapshot := bridge.make(repo, state)
	assert_eq(snapshot.king.to_dict(), before)
	assert_eq(state.king_state.to_dict(), before)
	assert_eq(snapshot.king_path[0], Vector2i(2000, 2000), "walk the corner, not its chord")
	assert_gt(snapshot.king_path.size(), 1)
	snapshot.king.route.clear()
	assert_eq(state.king_state.to_dict(), before, "the renderer owns only copied state")

## The king's day is played ahead on a copy of the regiment he rides with; every live record stays as it was.
func test_a_king_with_a_marching_regiment_is_foreseen_on_a_copy_of_it() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 996)
	var code := ""
	var path: Array = []
	for unit: Unit in Units.regiments_of(repo, repo.resolve_realm("player_realm"), state):
		if unit.is_naval:
			continue
		code = unit.regiment_code
		ArmyRoute.set_march(repo, state, code, Units.position_of(repo, state, unit) + Vector2(60.0, 0.0))
		var entry := Regiment.edit_of(state, code)   # struck camp already
		entry.march.unset("departure")
		entry.camp_state = null
		path = ArmyMarch.day_path_of(repo, state, code, MarchGround.of(repo, state))
		if path.back() != entry.at():
			break   # nobody stands in its way
	var king := King.edit_of(state)
	king.stand(Regiment.of(state, code).at())
	king.follow_code = code
	king.travel_state = King.FOLLOWING
	var regiments := StateRecord.save_table(state.regiments)
	var foes := StateRecord.save_table(state.foes)
	var snapshot := Bridge.new().make(repo, state)
	assert_ne(path.back(), state.king_state.at(), "it marches")
	assert_eq(snapshot.king_path, path, "he goes the regiment's way")
	assert_eq(StateRecord.save_table(state.regiments), regiments)
	assert_eq(StateRecord.save_table(state.foes), foes)

func test_camps_hide_unseen_enemies_and_keep_attacked_packing_progress() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 994)
	var code := String(state.regiments.keys()[0])
	var camp := Regiment.Camp.new()
	Regiment.edit_of(state, code).camp_state = camp
	camp.phase = "packing"
	camp.build_progress = 1
	camp.pack_start_day = 3
	state.battles.assign([Battle.from_dict({"id": 33, "att": [code], "def": [], "status": "active"})])
	var bridge := Bridge.new()
	var snapshot := bridge.make(repo, state)
	assert_true(snapshot.camps.has(code))
	assert_eq(snapshot.camps[code].stands.phase, "packing")
	assert_true(snapshot.camps[code].under_attack)
	var visible: Array = Map3DSight.new().regiments(repo, state, false).map(func(r: Unit) -> String: return r.regiment_code)
	for shown: String in snapshot.camps:
		assert_true(shown in visible)

func test_snapshot_rebuilds_when_a_paused_king_order_changes() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 995)
	var bridge := Bridge.new()
	bridge.make(repo, state)
	King.edit_of(state).x_m += 17
	var snapshot := bridge.make(repo, state)
	assert_eq(snapshot.king.x_m, state.king_state.x_m)

func test_with_the_kernel_revision_the_snapshot_is_checked_only_when_it_moves() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 995)
	var bridge := Bridge.new()
	bridge.make(repo, state, false, 7)
	var built := bridge.revision
	King.edit_of(state).x_m += 17  # what a command would do, moving the revision with it
	bridge.make(repo, state, false, 7)
	assert_eq(bridge.revision, built, "the same kernel revision: the state is not hashed again")
	assert_eq(bridge.make(repo, state, false, 8).king.x_m, state.king_state.x_m, "a new one rebuilds")


class QuietMenu extends KingOrderMenu:
	func _pop(_where: Vector2) -> void:
		pass

func test_cancel_and_unpausing_discard_a_destination_confirmation() -> void:
	var repo := SuiteData.repo()
	session.use_data(repo)
	session.run(&"adopt_state", [SuiteData.campaign(repo, 997)])
	session.clock.set_speed(0)
	var before := session.kernel.state.king_state.to_dict()
	var view := Map3DView.new()
	autofree(view)
	var menu := QuietMenu.new()
	autofree(menu)
	# neither enters the tree: the view finds no provider above it, and the
	# menu never runs _enter_tree, so it is handed its session
	Session.provide(view, session)
	menu.session = session
	menu._map = view
	var here := KingSystem.position(session.kernel.state)
	var order := {"action": "KING_MOVE", "params": {"x_m": here.x, "y_m": here.y, "route_m": [here]}}
	menu._confirm(order, Vector2.ZERO)
	menu._chosen(1)
	assert_eq(menu._mode, "")
	assert_false(view.aim.aiming)
	assert_true(menu._pending.is_empty())
	menu._confirm(order, Vector2.ZERO)
	session.clock.set_speed(1)
	menu._chosen(0)
	assert_true(menu._pending.is_empty())
	assert_eq(session.kernel.state.king_state.to_dict(), before, "an expired plan cannot spend or move the king")
	session.clock.set_speed(0)

class SnapshotView extends Map3DView:
	var received: Map3DSnapshot
	var forwards := 0
	func apply_snapshot(snapshot: Map3DSnapshot) -> void:
		received = snapshot
		forwards += 1

class SnapshotScreen extends ReignScreen:
	var view: Map3DView:
		set(v):
			view = v
			_map3d = v
	func _refresh_left() -> void: pass
	func map_panel() -> PanelContainer: return null
	func left_column() -> PanelContainer: return null
	func top_bar() -> TopBar: return null
	func detail_panel() -> MapDetailPanel: return null
	func ask_about(_text: String) -> void: pass
	func text_box() -> LineEdit: return null
	func council_handle() -> Button: return null

func test_paused_root_binds_once_and_forwards_only_changed_snapshots() -> void:
	session.use_data(SuiteData.repo())
	session.run(&"adopt_state", [SuiteData.campaign(session.kernel.data, 998)])
	session.clock.set_speed(0)
	var root := GameRoot.new()
	autofree(root)
	# the root never enters the tree: it is handed the session it would provide
	root.session = session
	Session.provide(root, session)
	var screen := SnapshotScreen.new()
	root.add_child(screen)
	var view := SnapshotView.new()
	screen.add_child(view)
	screen.view = view
	root.current_screen = screen
	root.state = GameShell.State.COURT
	root._process(0.0)
	assert_eq(view.received.king.to_dict(), session.kernel.state.king_state.to_dict())
	assert_eq(view.forwards, 1)
	root._process(0.0)
	assert_eq(view.forwards, 1, "unchanged paused frames reuse the projection")
	assert_eq(view.get_signal_connection_list("king_menu_requested").size(), 1)
	session.fixture(func(s: GameState) -> void: King.edit_of(s).x_m += 4)
	root._process(0.0)
	assert_eq(view.forwards, 2)
	assert_eq(view.received.king.x_m, session.kernel.state.king_state.x_m)

func test_blocked_encounter_keeps_the_committed_king_and_camp_stationary() -> void:
	var repo := SuiteData.open_country(SuiteData.repo()) # Royal pause projection needs an admitted open field.
	var state := SuiteData.campaign(repo, 994)
	state.day = 16
	state.king_state = King.from_dict({"x_m": 1000, "y_m": 2000, "route": [[1000, 202000]],
		"follow_code": "", "travel_state": "travelling", "last_advanced_day": 0})
	var mine := String(state.regiments.keys()[0])
	var camp := Regiment.Camp.new()
	camp.phase = "packing"
	camp.build_progress = 1
	camp.pack_start_day = state.absolute_day()
	camp.move_not_before_day = state.absolute_day() + 1
	Regiment.edit_of(state, mine).camp_state = camp
	var here := MapCoords.pack_to_metres(repo, Units.position_of(repo, state,
		Units.row(repo, mine, state)))
	var home_px := MapCoords.metres_to_pack(repo, here)
	var foe_px := home_px + Vector2(0.2, 0.0)
	var foe_m := MapCoords.pack_to_metres(repo, foe_px)
	var host := repo.raid_hosts[0]
	host.appear_day = state.absolute_day() - 10
	host.start_px = foe_px.round()
	EnemyAi.spawn(repo, state, host)
	for code: String in state.foes:
		Regiment.edit_of(state, code).x_m = foe_m.x
		Regiment.edit_of(state, code).y_m = foe_m.y
		Regiment.edit_of(state, code).dest_x_m = foe_m.x
		Regiment.edit_of(state, code).dest_y_m = foe_m.y
		Regiment.edit_of(state, code).camp_town = ""
	var engine := TickEngine.new(repo)
	var blocked := engine.resolve_day(state)
	assert_eq(blocked.status, "blocked")
	assert_gte(state.day_resolution.king_substep_index, 0)
	assert_false(state.king_state.route.is_empty(), "a further journey remains")
	var king_before := state.king_state.to_dict()
	var camp_before: Dictionary = state.regiments[mine].camp_state.to_dict()
	var snapshot := Bridge.new().make(repo, state)
	assert_eq(snapshot.king_path, [KingSystem.position(state)], "the blocked slice already moved the king")
	assert_eq(snapshot.camps[mine].stands.phase, camp_before["phase"])
	assert_eq(state.king_state.to_dict(), king_before)
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	assert_eq(Bridge.new().make(repo, restored).king_path, [KingSystem.position(restored)])
	assert_eq(state.regiments[mine].camp_state.to_dict(), camp_before)

func test_day_journal_change_invalidates_the_cached_royal_forecast() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 993)
	state.king_state = King.from_dict({"x_m": 1000, "y_m": 2000, "route": [[1000, 202000]],
		"follow_code": "", "travel_state": "travelling", "last_advanced_day": 0})
	var bridge := Bridge.new()
	var ahead := bridge.make(repo, state)
	assert_ne(ahead.king_path, [KingSystem.position(state)])
	state.day_resolution = DayResolution.of_saved({"phase": "prepare", "journal": {"king_advanced": true}})
	var committed := bridge.make(repo, state)
	assert_eq(committed.king_path, [KingSystem.position(state)])

func test_legacy_transaction_phase_stops_projection_without_a_king_journal() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 993)
	state.king_state = King.from_dict({"x_m": 1000, "y_m": 2000, "route": [[1000, 202000]],
		"follow_code": "", "travel_state": "travelling", "last_advanced_day": 0})
	state.day_resolution = DayResolution.of_saved({"phase": "prepare", "journal": {}})
	var bridge := Bridge.new()
	var ahead := bridge.make(repo, state)
	assert_false(ahead.day_committed)
	assert_ne(ahead.king_path, [KingSystem.position(state)])
	state.day_resolution.phase = "encounters"
	var committed := bridge.make(repo, state)
	assert_true(committed.day_committed)
	assert_eq(committed.king_path, [KingSystem.position(state)])

func test_saved_advance_stamp_stays_stationary_until_the_next_day() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 993)
	state.king_state = King.from_dict({"x_m": 1000, "y_m": 2000, "route": [[1000, 202000]],
		"follow_code": "", "travel_state": "travelling", "last_advanced_day": state.absolute_day()})
	var bridge := Bridge.new()
	assert_eq(bridge.make(repo, state).king_path, [KingSystem.position(state)])
	state.day += 1
	assert_ne(bridge.make(repo, state).king_path, [KingSystem.position(state)])

func test_mounted_king_follow_menu_lists_field_armies_not_fleets() -> void:
	session.use_data(SuiteData.repo())
	session.run(&"adopt_state", [SuiteData.campaign(session.kernel.data, 999)])
	session.clock.set_speed(0)
	var view := Map3DView.new()
	autofree(view)
	var menu := QuietMenu.new()
	autofree(menu)
	# neither enters the tree: the view finds no provider above it, and the
	# menu never runs _enter_tree, so it is handed its session
	Session.provide(view, session)
	menu.session = session
	menu._map = view
	session.fixture(func(st: GameState) -> void:
		for code: String in st.regiments:
			Regiment.edit_of(st, code).camp_town = "")
	menu._open(Vector2.ZERO)
	var follows := 0
	for row: Dictionary in menu._rows:
		if String(row.get("action", "")) == "KING_FOLLOW":
			follows += 1
			var reg := Units.row(session.kernel.data, row["params"]["regiment"], session.kernel.state)
			assert_false(reg.is_naval, "mounted travel offers land rendezvous")
	assert_gt(follows, 0)


## An order chosen from the king's menu opens its Confirm in the same popup. The menu has just
## closed, so the window takes the focus back a frame later: the Confirm must outlast that.
func test_the_confirm_of_a_chosen_order_stays_open() -> void:
	session.use_data(SuiteData.repo())
	session.run(&"adopt_state", [SuiteData.campaign(session.kernel.data, 996)])
	session.clock.set_speed(0)
	var view := Map3DView.new()
	autofree(view)
	var menu := load("res://scenes/panels/king_order_menu.tscn").instantiate() as KingOrderMenu
	menu._map = view
	add_child_autofree(menu)
	await wait_process_frames(5)   # the first popup of a new window is shut as the window gets its focus
	menu._open(Vector2(20, 20))
	var here := KingSystem.position(session.kernel.state)
	menu._row("Leave", {"action": "KING_MOVE", "params": {"x_m": here.x, "y_m": here.y, "route_m": [here]}})
	await wait_process_frames(2)
	menu.set_focused_item(menu.item_count - 1)
	for down: bool in [true, false]:   # a real key: a signal sent by hand leaves the focus alone
		var key := InputEventKey.new()
		key.keycode = KEY_ENTER
		key.physical_keycode = KEY_ENTER
		key.pressed = down
		get_tree().root.push_input(key)
	await wait_process_frames(8)
	assert_eq(menu.item_count, 2, "Confirm and Cancel")
	assert_true(menu.visible, "and they stay up to be answered")
	menu.hide()
