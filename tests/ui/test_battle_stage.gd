extends GutTest
## tools/battle_stage.gd stages a REAL field battle for snapshot_screen and the bench: the
## unit it picks must leave room for both lines, or the engine declines the contact.

const BattleStage := preload("res://tools/battle_stage.gd")
const SuiteData := preload("res://tests/suite_data.gd")

var old_data: DataRepository

func before_each() -> void:
	old_data = Game.data
	Game.use_data(SuiteData.repo())
	Game.run(&"restart")
	assert_eq(Game.run(&"start_campaign"), Kernel.Result.OK)

func after_each() -> void:
	Game.run(&"restart")
	Game.use_data(old_data)

func test_archer_field_battle_forms() -> void:
	var own := BattleStage.stage("archers")
	assert_ne(own, "")
	var battle := BattleSystem.battle_of(Game.state, own)
	assert_false(battle.is_empty(), "the staged contact forms a battle (no spot by the shore)")
	assert_eq(battle.get("town", ""), "", "a field battle, not a town's")
