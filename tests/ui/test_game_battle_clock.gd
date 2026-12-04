extends GutTest

const SuiteData := preload("res://tests/suite_data.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")

var old_data: DataRepository

func before_each() -> void:
	old_data = Game.data
	Game.data = SuiteData.open_country(SuiteData.repo()) # Clock/decision fixtures need legal open ranks.
	Game.data.balance["battle_encounter_pauses"] = 1  # the saved-pause machinery battle events still use
	Game.restart()
	Game.state = Scenario.contact(Game.data, 10)
	Game.engine = TickEngine.new(Game.data)

func after_each() -> void:
	Game.restart()
	Game.data = old_data

func test_face_off_runs_on_without_pausing() -> void:
	Game.data.balance["battle_encounter_pauses"] = 0  # owner 2026-12-01: 取消敌我双方对峙后的自动暂停
	Game.set_clock_speed(4)
	var out := Game.advance_day()
	assert_eq(out.get("status", ""), "complete", "the face-off's lone 'continue' is given at once")
	assert_eq(Game.state.day, 11)
	assert_eq(Game.clock_speed, 4, "the clock keeps its speed")
	assert_false(Game.is_holding_clock("battle_decision"))
	assert_true(Game.pending_decision().is_empty())
	assert_eq(Game.state.battles.size(), 1, "the battle itself still begins")
	assert_gt(int(Game.state.battles[0]["rounds"]), 0, "and is fought the same day")

func test_face_off_runs_on_through_game_root() -> void:
	Game.data.balance["battle_encounter_pauses"] = 0
	var root: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(root)
	await wait_process_frames(2)
	root.set_process(false)
	root.state = GameRoot.State.COURT
	Game.data.balance["time_day_seconds"] = 8.0
	Game.set_clock_speed(1)
	root._process(16.0)
	assert_eq(Game.state.day, 12, "no pause at the face-off")
	assert_eq(Game.clock_speed, 1)
	assert_false(root.get_node("BattleEncounterPanel").visible)

func test_saved_face_off_continues_on_load() -> void:
	Game.advance_day()  # blocked under the old pause
	assert_true(Game.is_holding_clock("battle_decision"))
	var path := "user://test_battle_clock_face_off.json"
	assert_true(Game.save_campaign(path))
	Game.restart()
	Game.data.balance["battle_encounter_pauses"] = 0
	Game.engine = TickEngine.new(Game.data)
	assert_eq(Game.load_campaign(path), Game.Result.OK)
	assert_false(Game.is_holding_clock("battle_decision"))
	assert_true(Game.pending_decision().is_empty())
	assert_eq(Game.advance_day()["status"], "complete", "the interrupted day finishes once")
	assert_eq(Game.state.day, 11)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_decision_holds_clock_without_finishing_day() -> void:
	Game.set_clock_speed(4)
	var out := Game.advance_day()
	assert_eq(out.get("status", ""), "blocked")
	assert_eq(Game.state.day, 10)
	assert_eq(Game.clock_speed, 0)
	assert_true(Game.is_holding_clock("battle_decision"))
	Game.hold_clock("war_room")
	Game.release_clock_holds("war_room")
	Game.set_clock_speed(1)
	assert_eq(Game.clock_speed, 0, "another window cannot unlock a battle decision")

func test_acknowledgement_leaves_manual_pause_and_original_speed() -> void:
	assert_true(Game.has_method("resolve_battle_decision"))
	if not Game.has_method("resolve_battle_decision"):
		return
	Game.set_clock_speed(4)
	var out := Game.advance_day()
	Game.call("resolve_battle_decision", out["decision"]["token"], "continue")
	assert_eq(Game.clock_speed, 0)
	assert_false(Game.is_holding_clock("battle_decision"))
	assert_eq(Game.state.day, 10, "selection itself consumes no day")
	ClockControls.toggle()
	assert_eq(Game.clock_speed, 4)
	assert_eq(Game.advance_day()["status"], "complete")
	assert_eq(Game.state.day, 11)

func test_encounter_stops_catchup_and_resumes_without_a_second_day_fee() -> void:
	var root: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(root)
	await wait_process_frames(2)
	root.set_process(false)
	root.state = GameRoot.State.COURT
	Game.data.balance["time_day_seconds"] = 8.0
	Game.set_clock_speed(1)
	root._process(40.0)
	assert_eq(Game.state.day, 10)
	assert_eq(Game.clock_speed, 0)
	assert_eq(int(Game.state.battles[0]["rounds"]), 0)
	var panel := root.get_node_or_null("BattleEncounterPanel")
	assert_not_null(panel, "encounter has an authored, actionable panel")
	if panel == null:
		return
	assert_true(panel.visible)
	var button: Button = panel.find_child("Continue", true, false)
	button.pressed.emit()
	assert_eq(Game.clock_speed, 0)
	ClockControls.toggle()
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
	Game.state.foes.clear()
	Game.data.balance["time_day_seconds"] = 8.0
	for speed: int in [1, 2, 4]:
		root.play_clock().set_banked(0.0)
		Game.set_clock_speed(speed)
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
	var out := Game.advance_day()
	var saved_decision: Dictionary = Game.state.day_resolution["pending_decision"].duplicate(true)
	var path := "user://test_battle_clock_save.json"
	assert_true(Game.save_campaign(path))
	Game.restart()
	Game.engine = TickEngine.new(Game.data)
	Game.set_clock_speed(4)
	assert_eq(Game.load_campaign(path), Game.Result.OK)
	assert_true(Game.is_holding_clock("battle_decision"))
	assert_eq(Game.clock_speed, 0)
	assert_eq(Game.state.day_resolution["pending_decision"], saved_decision)
	assert_eq(Game.pending_decision(), out["decision"])
	assert_true(root.get_node("BattleEncounterPanel").visible)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_duplicate_old_confirmation_does_not_hide_the_next_encounter() -> void:
	Game.state = Scenario.two_battles(Game.data, 10)
	var root: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(root)
	await wait_process_frames(2)
	root.set_process(false)
	root.state = GameRoot.State.COURT
	var first := Game.advance_day()
	var panel: BattleEncounterPanel = root.get_node("BattleEncounterPanel")
	panel.decision_selected.emit(first["decision"]["token"], "continue")
	var second := Game.advance_day()
	assert_ne(second["decision"]["token"], first["decision"]["token"])
	panel.decision_selected.emit(first["decision"]["token"], "continue")
	assert_true(panel.visible, "a duplicate old response must leave the current decision usable")
	assert_true(Game.is_holding_clock("battle_decision"))
	assert_eq(Game.state.day_resolution["pending_decision"]["selected"], "")

func test_local_battle_order_can_be_reissued_after_a_different_order() -> void:
	BattleSystem.detect_contacts(Game.data, Game.state)
	var battle: Dictionary = Game.state.battles[0]
	var code := String(battle["def"][0])
	Game.state.king_state["x_m"] = Game.state.regiments[code]["x_m"]
	Game.state.king_state["y_m"] = Game.state.regiments[code]["y_m"]
	var root: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(root)
	await wait_process_frames(2)
	root.set_process(false)
	for kind: String in ["attack", "hold", "attack"]:
		root._on_battle_order(code, int(battle["id"]), kind)
		assert_eq(BattleOrders.kind(battle, "def"), kind)
	assert_eq(Game.state.battle_orders.size(), 3, "Three player commands need three durable warrant IDs")
