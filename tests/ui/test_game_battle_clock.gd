extends GutTest

const SuiteData := preload("res://tests/suite_data.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")

var old_data: DataRepository

func before_each() -> void:
	old_data = Game.data
	Game.use_data(SuiteData.open_country(SuiteData.repo())) # Clock/decision fixtures need legal open ranks.
	Game.run(&"restart")
	Game.run(&"adopt_state", [Scenario.contact(Game.data, 10)])
	Game.run(&"adopt_state", [Game.state])
func after_each() -> void:
	Game.run(&"restart")
	Game.use_data(old_data)

func test_decision_holds_clock_without_finishing_day() -> void:
	Game.clock.set_speed(4)
	var out: Dictionary = Game.run(&"advance_day")
	assert_eq(out.get("status", ""), "blocked")
	assert_eq(Game.state.day, 10)
	assert_eq(Game.clock.speed, 0)
	assert_true(Game.clock.is_holding("battle_decision"))
	Game.clock.hold("war_room")
	Game.clock.release("war_room")
	Game.clock.set_speed(1)
	assert_eq(Game.clock.speed, 0, "another window cannot unlock a battle decision")

## Owner 2026-12-03 (对峙界面照常弹出，点击后不要暂停游戏).
func test_encounter_acknowledgement_runs_the_clock_on_at_its_speed() -> void:
	Game.clock.set_speed(4)
	var out: Dictionary = Game.run(&"advance_day")
	assert_eq(Game.clock.speed, 0, "the notice stops the clock while it is up")
	Game.run(&"resolve_battle_decision", [out["decision"]["token"], "continue"])
	assert_eq(Game.clock.speed, 4, "continue runs it on at the speed it had")
	assert_false(Game.clock.is_holding("battle_decision"))
	assert_eq(Game.state.day, 10, "selection itself consumes no day")
	assert_eq(Game.run(&"advance_day")["status"], "complete")
	assert_eq(Game.state.day, 11)

func test_encounter_stops_catchup_and_resumes_without_a_second_day_fee() -> void:
	var root: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(root)
	await wait_process_frames(2)
	root.set_process(false)
	root.state = GameRoot.State.COURT
	Game.data.balance["time_day_seconds"] = 8.0
	Game.clock.set_speed(1)
	root._process(40.0)
	assert_eq(Game.state.day, 10)
	assert_eq(Game.clock.speed, 0)
	assert_eq(int(Game.state.battles[0]["rounds"]), 0)
	var panel := root.get_node_or_null("BattleEncounterPanel")
	assert_not_null(panel, "encounter has an authored, actionable panel")
	if panel == null:
		return
	assert_true(panel.visible)
	var button: Button = panel.find_child("Continue", true, false)
	button.pressed.emit()
	assert_eq(Game.clock.speed, 1, "the click runs the clock on (owner 2026-12-03)")
	assert_false(panel.visible)
	root._process(0.0)
	assert_eq(Game.state.day, 11, "resume completes the already-paid day boundary")
	root._process(7.9)
	assert_eq(Game.state.day, 11)
	root._process(0.11)
	assert_eq(Game.state.day, 12)

func test_world_day_uses_the_selected_speed() -> void:
	var root: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(root)
	await wait_process_frames(2)
	root.set_process(false)
	root.state = GameRoot.State.COURT
	Game.fixture(func(s: GameState) -> void: s.foes.clear())
	Game.data.balance["time_day_seconds"] = 8.0
	for speed: int in [1, 2, 4]:
		root.play_clock().set_banked(0.0)
		Game.clock.set_speed(speed)
		var day := Game.state.day
		var duration := 8.0 / speed
		root._process(duration - 0.1)
		assert_eq(Game.state.day, day, "day remains open at speed %d" % speed)
		root._process(0.11)
		assert_eq(Game.state.day, day + 1, "world advances at speed %d" % speed)

func test_loaded_encounter_restores_named_hold_and_notice() -> void:
	var root: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(root)
	await wait_process_frames(2)
	root.set_process(false)
	root.state = GameRoot.State.COURT
	var out: Dictionary = Game.run(&"advance_day")
	var saved_decision: Dictionary = Game.state.day_resolution["pending_decision"].duplicate(true)
	var path := "user://test_battle_clock_save.json"
	assert_true(Game.run(&"save_campaign", [path, Game.clock.resume_speed]))
	Game.run(&"restart")
	Game.run(&"adopt_state", [Game.state])
	Game.clock.set_speed(4)
	assert_eq(Game.run(&"load_campaign", [path]), Kernel.Result.OK)
	assert_true(Game.clock.is_holding("battle_decision"))
	assert_eq(Game.clock.speed, 0)
	assert_eq(Game.state.day_resolution["pending_decision"], saved_decision)
	assert_eq(Game.kernel.query(&"pending_decision"), out["decision"])
	assert_true(root.get_node("BattleEncounterPanel").visible)
	Game.run(&"resolve_battle_decision", [out["decision"]["token"], "continue"])
	assert_gt(Game.clock.speed, 0, "a loaded face-off runs on at the saved speed")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_duplicate_old_confirmation_does_not_hide_the_next_encounter() -> void:
	Game.run(&"adopt_state", [Scenario.two_battles(Game.data, 10)])
	var root: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(root)
	await wait_process_frames(2)
	root.set_process(false)
	root.state = GameRoot.State.COURT
	var first: Dictionary = Game.run(&"advance_day")
	var panel: BattleEncounterPanel = root.get_node("BattleEncounterPanel")
	panel.decision_selected.emit(first["decision"]["token"], "continue")
	var second: Dictionary = Game.run(&"advance_day")
	assert_ne(second["decision"]["token"], first["decision"]["token"])
	panel.decision_selected.emit(first["decision"]["token"], "continue")
	assert_true(panel.visible, "a duplicate old response must leave the current decision usable")
	assert_true(Game.clock.is_holding("battle_decision"))
	assert_eq(Game.state.day_resolution["pending_decision"]["selected"], "")

func test_local_battle_order_can_be_reissued_after_a_different_order() -> void:
	Game.fixture(func(st: GameState) -> void: BattleSystem.detect_contacts(Game.data, st))
	var battle: Dictionary = Game.state.battles[0]
	var code := String(battle["def"][0])
	Game.fixture(func(s: GameState) -> void: s.king_state["x_m"] = Game.state.regiments[code]["x_m"])
	Game.fixture(func(s: GameState) -> void: s.king_state["y_m"] = Game.state.regiments[code]["y_m"])
	var root: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(root)
	await wait_process_frames(2)
	root.set_process(false)
	for kind: String in ["attack", "hold", "attack"]:
		root._on_battle_order(code, int(battle["id"]), kind)
		assert_eq(BattleOrders.kind(battle, "def"), kind)
	assert_eq(Game.state.battle_orders.size(), 3, "Three player commands need three durable warrant IDs")
