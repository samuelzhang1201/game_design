extends GutTest
## A staged field (StagedField, Kernel.staged_field): units of the player's realm and of the
## raid hosts drawn up against each other for a picture, on a campaign that no kernel holds.
## The field of the opening's first shot is `two_lines` (data/screens/opening).
const SuiteData := preload("res://tests/suite_data.gd")

const FIELD := "two_lines"


func _laid(seed_value := 44) -> GameState:
	var repo := SuiteData.loaded()
	return StagedField.lay(repo, SuiteData.campaign(repo, seed_value), FIELD)


func test_the_two_lines_stand_formed_and_apart() -> void:
	var repo := SuiteData.loaded()
	var reign := _laid()
	assert_not_null(reign, "the pack has the units and the ground")
	var own := StagedField.units_of(repo, reign, FIELD, StagedField.OWN)
	var foe := StagedField.units_of(repo, reign, FIELD, StagedField.FOE)
	assert_eq(own.size(), 3, "three of the player's foot, as the field's rows ask")
	assert_eq(foe.size(), 3, "three of the raiders' foot")
	assert_eq(reign.battles.size(), 1, "one battle, and no other came of the days run")
	var battle := BattleSystem.battle_of(reign, own[0])
	var fighting: Array = (battle["att"] as Array) + (battle["def"] as Array)
	fighting.sort()
	var staged: Array = own + foe
	staged.sort()
	assert_eq(fighting, staged, "the staged units and nobody else")
	assert_true(StagedField.formed(reign, own + foe), "every one stands in its cell")
	assert_true(BattleDeployment.standoff_on(repo, battle), "the lines stand off")
	assert_false(battle.has("joined_day"), "they have not closed")
	assert_eq(int(battle.get("rounds", 0)), 0, "nobody has struck")
	for side: Array in [own, foe]:
		for code: String in side:
			assert_eq(BattleRules.side_of(battle, code), BattleRules.side_of(battle, side[0]), "a side stands together")
	assert_ne(BattleRules.side_of(battle, own[0]), BattleRules.side_of(battle, foe[0]))


func test_the_same_field_every_time() -> void:
	assert_eq(JSON.stringify(_laid().to_dict()), JSON.stringify(_laid().to_dict()),
		"the same data and seed lay the same field")


func test_a_field_no_row_names_is_not_laid() -> void:
	var repo := SuiteData.loaded()
	assert_null(StagedField.lay(repo, SuiteData.campaign(repo, 44), "no_such_field"))
	assert_null(StagedField.lay(repo, null, FIELD), "no campaign, no field")
