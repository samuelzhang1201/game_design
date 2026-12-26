extends GutTest
## Whole field battles, from the march to the last man off the field (tests/battle_field.gd): how
## long one lasts and what it costs. tools/balance/battle_sweep.gd plays many more of them.
const SuiteData := preload("res://tests/suite_data.gd")
const Field := preload("res://tests/battle_field.gd")

const SEEDS := [1, 2, 3]

var repo: DataRepository


func before_all() -> void:
	repo = SuiteData.with_standoff(SuiteData.repo())


func test_six_a_side_is_fought_and_over_within_a_fortnight() -> void:
	for seed_value: int in SEEDS:
		var out: Dictionary = Field.play(repo, Field.meet(repo, seed_value, 6, 6))
		var said := "seed %d: %s" % [seed_value, out]
		assert_gt(out["contact"], -1, said)
		assert_between(out["joined"] - out["contact"], 1, 4, said)
		assert_gt(out["end"], out["joined"], said)
		assert_between(out["longest"], 1, 15, said)
		assert_gt(out["ours_lost"], 0, said)
		assert_gt(out["theirs_lost"], 0, said)


func test_one_against_one_is_over_within_eight_days() -> void:
	for seed_value: int in SEEDS:
		var out: Dictionary = Field.play(repo, Field.meet(repo, seed_value, 1, 1))
		var said := "seed %d: %s" % [seed_value, out]
		assert_gt(out["joined"], -1, said)
		assert_between(out["longest"], 1, 8, said)


## A unit that kept the seat of its home town would fight on open ground as if behind the walls there.
## On the game's own data, whose raiders hold such seats; the suites' own have none.
func test_nobody_brings_the_walls_of_his_town_into_the_field() -> void:
	var data := DataRepository.load_all("res://data")
	var scene: Dictionary = Field.meet(data, 1, 6, 6)
	for code: String in scene["ours"] + scene["theirs"]:
		assert_eq(ArmyTerrain.works_of(data, Units.row(data, code, scene["state"]), scene["state"]), "", code)


func test_the_same_save_fights_the_same_battle() -> void:
	var scene: Dictionary = Field.meet(repo, 1, 3, 3)
	var twin := {"state": GameState.from_dict(JSON.parse_string(JSON.stringify(scene["state"].to_dict()))),
		"ours": scene["ours"], "theirs": scene["theirs"]}
	assert_eq(Field.play(repo, twin), Field.play(repo, scene))
	assert_eq(SaveLoad.state_hash(twin["state"]), SaveLoad.state_hash(scene["state"]))
