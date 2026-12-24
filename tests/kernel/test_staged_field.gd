extends GutTest
## A staged field (StagedField, Kernel.staged_field): units of the player's realm and of the
## raid hosts laid down formed in two lines for a picture, on a campaign that no kernel holds,
## with no day run. The field of the opening's first shot is `two_lines` (data/screens/opening).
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


func test_the_lines_are_laid_down_with_no_day_run() -> void:
	var repo := SuiteData.loaded()
	var start := SuiteData.campaign(repo, 44).absolute_day()
	var reign := _laid()
	assert_eq(reign.absolute_day(), start, "no day is run to draw them up")
	var own := StagedField.units_of(repo, reign, FIELD, StagedField.OWN)
	var foe := StagedField.units_of(repo, reign, FIELD, StagedField.FOE)
	var apart := BattleCells.cell_m(repo) + int(repo.bal("staged_field_gap_m"))
	for i: int in own.size():
		var ours := Units.at_m(repo, reign, own[i])
		var nearest := 1 << 30
		for code: String in foe:
			nearest = mini(nearest, int(Vector2(Units.at_m(repo, reign, code) - ours).length()))
		assert_eq(nearest, apart, "each unit faces one of the foe's across the field's gap")
	var seen := Sighting.seen_foes(repo, reign)
	for code: String in foe:
		assert_true(code in seen, "the far line stands within the crown's sight: the map draws its men")


func test_the_field_lies_clear_and_level() -> void:
	var repo := SuiteData.loaded()
	var reign := _laid()
	var own := StagedField.units_of(repo, reign, FIELD, StagedField.OWN)
	var battle := BattleSystem.battle_of(reign, own[0])
	var middle := Vector2i(int(battle["place_x_m"]), int(battle["place_y_m"]))
	var reach := int(repo.bal("staged_field_burg_km") * 1000.0)
	for code: String in repo.burgs:
		var burg: Dictionary = repo.burgs[code]
		assert_false(Units.within(middle, ArmyRoute.pack_to_metres(repo, Vector2(float(burg["x"]), float(burg["y"]))), reach),
			"no town or village by the middle of the field: " + code)
	var clear := int(repo.bal("staged_field_clear_km") * 1000.0)
	for code: String in reign.regiments:
		if not code in own and not ArmyRoute.is_naval(repo, reign, code):
			assert_false(Units.within(middle, Units.at_m(repo, reign, code), clear), "no other camp by it: " + code)
	var foe := StagedField.units_of(repo, reign, FIELD, StagedField.FOE)
	assert_lte(StagedField.rise_m(repo, Units.at_m(repo, reign, own[0]), Units.at_m(repo, reign, foe[0]), 3),
		int(repo.bal("staged_field_level_m")), "level, as the kernel knows height")


func test_the_same_field_every_time() -> void:
	assert_eq(JSON.stringify(_laid().to_dict()), JSON.stringify(_laid().to_dict()),
		"the same data and seed lay the same field")


func test_a_field_no_row_names_is_not_laid() -> void:
	var repo := SuiteData.loaded()
	assert_null(StagedField.lay(repo, SuiteData.campaign(repo, 44), "no_such_field"))
	assert_null(StagedField.lay(repo, null, FIELD), "no campaign, no field")
