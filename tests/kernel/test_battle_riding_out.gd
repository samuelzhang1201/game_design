extends GutTest
## Who rides out today, asked while the day runs (BattleTacticUse.riding_out): the map draws the ride
## from it before the kernel fights the round, so it must name every ride the round then has, no other.
const SuiteData := preload("res://tests/suite_data.gd")
const Drawn := preload("res://tests/fixtures/battle_drawn_up.gd")

const SEED := 9471


func _battle(tactic: String, att := ["infantry", "cavalry"], def := ["infantry", "infantry"]) -> Dictionary:
	var f := Drawn.field(SuiteData.with_standoff(SuiteData.repo()), SEED, att, def, 400)
	f.battle.conduct.tactics = {f.att[1]: tactic}
	return f


## Runs the day as the game does: the lines close and the round is fought in one step.
func _day(f: Dictionary) -> void:
	BattleSystem.settle_day(f.repo, f.state)
	f.state.day += 1


func test_every_charge_is_foreseen_on_its_morning_the_closing_day_included() -> void:
	var f := _battle("charge")
	var horse: String = f.att.units[1]
	var foreseen: Array[int] = []
	var ridden: Array[int] = []
	for i: int in 8:
		if f.state.battles.is_empty():
			break
		var today: int = f.state.absolute_day()
		var frozen := SaveLoad.state_hash(f.state)
		if BattleTacticUse.riding_out(f.repo, f.state, f.battle).has(horse):
			foreseen.append(today)
		assert_eq(SaveLoad.state_hash(f.state), frozen, "asking changes nothing")
		_day(f)
		if (Units.record(f.state, horse).tie.charge.ready_day if Units.record(f.state, horse).tie.charge != null else 0) == today + 2:
			ridden.append(today)
	assert_eq(foreseen, ridden)
	assert_gt(ridden.size(), 1, "it charged, regrouped a day and charged again")
	assert_eq(ridden[0], int(f.battle.ground.joined_day), "the first over the open ground, as the lines close")


func test_the_raid_names_the_foe_it_rides_at_and_waits_for_an_open_side() -> void:
	var f := _battle("raid_rear")
	while not BattleDeployment.closes_today(f.repo, f.state, f.battle):
		assert_eq(BattleTacticUse.riding_out(f.repo, f.state, f.battle), {}, "nobody rides out of the stand-off")
		_day(f)
	var foe := BattleLines.opposite(f.battle, f.att.units[1])
	assert_eq(BattleTacticUse.riding_out(f.repo, f.state, f.battle), {f.att.units[1]: foe})


func test_a_foe_with_friends_on_both_hands_is_not_ridden_at() -> void:
	var f := Drawn.field(SuiteData.with_standoff(SuiteData.repo()), SEED, ["cavalry"], ["infantry", "infantry", "infantry"], 400)
	f.battle.conduct.tactics = {f.att[0]: "raid_rear"}
	while not BattleDeployment.closes_today(f.repo, f.state, f.battle):
		_day(f)
	var foe := BattleLines.opposite(f.battle, f.att[0])
	assert_ne(foe, "", "it will fight the one before it")
	assert_false(BattleLines.open_side(f.battle, foe))
	assert_eq(BattleTacticUse.riding_out(f.repo, f.state, f.battle), {})
