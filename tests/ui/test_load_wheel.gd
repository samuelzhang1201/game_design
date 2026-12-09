extends SessionTest
## The loading wheel (owner 2026-10-12): the map compass's ship's wheel turns in
## the launch black's bottom-right corner, and the black shows (with the wheel
## turning) before GameRoot has made its overlays, which it makes one per frame
## (R3, owner-approved).

const SuiteData := preload("res://tests/suite_data.gd")
const WHEEL_SCENE := "res://scenes/hud/load_wheel.tscn"

func after_each() -> void:
	GameShell.stepwise_overlays = false

func test_wheel_turns_over_frames() -> void:
	var w := LoadWheel.new()
	w.custom_minimum_size = Vector2(96, 96)
	add_child_autofree(w)
	await wait_process_frames(1)
	var before := w.rotation
	await wait_process_frames(5)
	assert_gt(w.rotation, before, "the wheel turns clockwise while it is on screen")
	assert_eq(w.pivot_offset, w.size * 0.5, "about its own centre")

func test_the_turn_rate_is_the_compass_key() -> void:
	var w := LoadWheel.new()
	add_child_autofree(w)
	await wait_process_frames(1)
	var r0 := w.rotation
	w._process(1.0)
	assert_almost_eq(w.rotation - r0, deg_to_rad(session.kernel.data.bal("map_compass_turn_deg_per_s")), 0.0001)

func test_overlays_exist_after_the_menu_shows() -> void:
	GameShell.stepwise_overlays = true
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	assert_null(r.current_screen, "the first frame is the black alone")
	await wait_process_frames(1)
	assert_true(r.current_screen is MainMenu, "the title is up the frame after")
	assert_false(r.overlays_are_ready(), "and the overlays are not yet made")
	assert_null(r.ledger_screen(), "the first of them waits a frame")
	await wait_process_frames(3)
	assert_false(r.overlays_are_ready(), "they come one per frame")
	await wait_until(func() -> bool: return r.overlays_are_ready(), 5.0)
	for o in [r.ledger_screen(), r.war_room_screen(), r.missive_screen(), r.laws_screen(),
			r.report_popup(), r.info_screen(), r.bottom_bar(), r.news_ticker(), r.pause_menu(), r.fps_counter()]:
		assert_not_null(o, "every overlay is made")
	assert_false(r.bottom_bar().visible, "the bar stays off the title")
	assert_eq(r.get_child(r.get_child_count() - 1), r.pause_menu(), "the pause menu is topmost")

func test_a_start_in_the_first_frames_waits_for_the_overlays() -> void:
	GameShell.stepwise_overlays = true
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	await wait_process_frames(1)
	r.current_screen.start_requested.emit()
	assert_ne(r.state, GameShell.State.CONVERSATION)
	await wait_until(func() -> bool: return r.state != GameShell.State.MENU, 10.0)
	assert_true(r.overlays_are_ready(), "the reign began only once the overlays were in")

func test_title_curtain_holds_the_wheel_bottom_right() -> void:
	if not ResourceLoader.exists(WHEEL_SCENE):
		pending("scenes/hud/load_wheel.tscn is Phase E3")
		return
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	await wait_process_frames(2)
	var wheel := r.current_screen.find_child("LoadWheel", true, false) as Control
	assert_not_null(wheel, "the curtain holds the wheel")
	if wheel != null:
		assert_eq(wheel.anchor_left, 1.0)
		assert_eq(wheel.anchor_top, 1.0)

func test_wheel_hides_with_the_curtain() -> void:
	if not ResourceLoader.exists(WHEEL_SCENE):
		pending("scenes/hud/load_wheel.tscn is Phase E3")
		return
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	await wait_process_frames(2)
	var wheel := r.current_screen.find_child("LoadWheel", true, false) as Control
	var curtain := r.current_screen.get_node("Curtain") as Control
	curtain.visible = false
	if wheel != null:
		assert_false(wheel.is_visible_in_tree(), "no wheel without the black")

func test_premenu_black_holds_the_wheel() -> void:
	if not ResourceLoader.exists(WHEEL_SCENE):
		pending("scenes/hud/load_wheel.tscn is Phase E3")
		return
	GameShell.stepwise_overlays = true
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	assert_null(r.current_screen, "the first frame is GameRoot's own black")
	var wheel := r.find_child("LoadWheel", true, false) as Control
	assert_not_null(wheel, "GameRoot's pre-menu black holds the wheel")
	if wheel != null:
		assert_true(wheel.is_visible_in_tree(), "turning before the title is up")

## The launch black's start/load guard, counted on the real work: a start is a
## call of session.kernel.campaign_maker, a load is a new GameState instance carrying the
## saved reign's marker tick (seen through SignalHub.state_changed).
const SAVED_TICK := 7
var _starts := 0
var _loads := 0
var _seen_loads: Array[int] = []
var _maker_before: Callable

func _launch_with_a_save() -> GameRoot:
	GameShell.stepwise_overlays = true
	session.run(&"start_campaign", [44])
	session.fixture(func(s: GameState) -> void: s.tick = SAVED_TICK)
	assert_true(session.run(&"save_campaign", [session.save_path, session.clock.resume_speed]), "a save for Continue to read")
	session.run(&"restart")
	_starts = 0
	_loads = 0
	_seen_loads.clear()
	_maker_before = session.kernel.campaign_maker
	var inner := _maker_before
	session.kernel.campaign_maker = func(d: DataRepository, seed_value: int) -> GameState:
		_starts += 1
		return inner.call(d, seed_value)
	session.on(&"revision", _on_state_changed)
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	return r

func _on_state_changed() -> void:
	var s := session.kernel.state
	if s != null and s.tick == SAVED_TICK and not _seen_loads.has(s.get_instance_id()):
		_seen_loads.append(s.get_instance_id())
		_loads += 1

func _settle(r: GameRoot) -> void:
	await wait_until(func() -> bool: return r.overlays_are_ready() and not r.is_entering_reign(), 15.0)
	await wait_process_frames(6)

func _restore_launch() -> void:
	session.off(&"revision", _on_state_changed)
	if _maker_before.is_valid():
		session.kernel.campaign_maker = _maker_before

func test_continue_twice_loads_once() -> void:
	var r := _launch_with_a_save()
	await wait_process_frames(1)
	assert_false(r.overlays_are_ready(), "the overlays are not made yet")
	r.current_screen.load_requested.emit()
	r.current_screen.load_requested.emit()
	assert_true(r.is_entering_reign(), "the first Continue holds the launch guard")
	await _settle(r)
	_restore_launch()
	assert_eq(_loads, 1, "one campaign load")
	assert_eq(_starts, 0, "no start")

func test_start_then_continue_starts_once() -> void:
	var r := _launch_with_a_save()
	await wait_process_frames(1)
	assert_false(r.overlays_are_ready(), "the overlays are not made yet")
	r.current_screen.start_requested.emit()
	r.current_screen.load_requested.emit()
	assert_true(r.is_entering_reign(), "Start holds the guard; the Continue was dropped")
	await _settle(r)
	_restore_launch()
	assert_eq(_starts, 1, "one start")
	assert_eq(_loads, 0, "no load")

func test_continue_then_start_loads_once() -> void:
	var r := _launch_with_a_save()
	await wait_process_frames(1)
	assert_false(r.overlays_are_ready(), "the overlays are not made yet")
	r.current_screen.load_requested.emit()
	r.current_screen.start_requested.emit()
	assert_true(r.is_entering_reign(), "Continue holds the guard; the Start was dropped")
	await _settle(r)
	_restore_launch()
	assert_eq(_loads, 1, "one campaign load")
	assert_eq(_starts, 0, "no start")
