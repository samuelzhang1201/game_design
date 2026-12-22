extends GutTest
## A round is fought only when somebody is in contact or in range, and a pursuit closes on
## the unit that withdraws or the battle ends (BattleSystem.fight, BattleDeployment.pursue).
const SuiteData := preload("res://tests/suite_data.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")


## One unit of foot a side, 100 fit men each, in the open: the crown's `a` attacks from
## `apart_m` east of the foe, which holds at the origin. No stand-off unless asked for.
func _fixture(apart_m := 4000, standoff := false) -> Dictionary:
	var repo := SuiteData.open_country(SuiteData.repo())
	if standoff:
		SuiteData.with_standoff(repo)
	for row: Dictionary in repo.unit_footprints.values():
		row.radius_m = 20
		row.pitch_m = 80
	var state := SuiteData.campaign(repo, 896)
	state.town_seat.clear()
	var codes := state.regiments.keys()
	codes.sort()
	var a := String(codes[0])
	var enemy := String(state.foes.keys()[0])
	var battle := {"id": 896, "att": [a], "def": [enemy], "rounds": 0, "start_day": state.absolute_day(),
		"town": "", "place_x_m": 0, "place_y_m": 0,
		"actions": {"att": {"kind": "attack"}, "def": {"kind": "hold"}}}
	for code: String in [a, enemy]:
		for arm: String in repo.world_table("military", "unit_types"):
			state.army_roster[code][arm] = "0"
		state.army_roster[code].infantry = "500"
		assert_false(Personnel.replace(repo, state, code, 100).has("error"))
		var entry := Units.record(state, code)
		entry["supplies"] = 100000
		entry["morale"] = 100
		entry["order"] = ArmySystem.ORDER_GARRISON
		entry["x_m"] = apart_m if code == a else 0
		entry["y_m"] = 0
	state.battles = [battle]
	BattleFormation.ensure(battle)
	assert_true(BattleGroups.refresh(repo, state, battle))
	return {"repo": repo, "state": state, "a": a, "enemy": enemy, "battle": battle, "events": []}


## The foe withdraws but its march is held: it stands where it is, as a unit does that is
## halted before its own side's camps.
func _held_withdrawal(f: Dictionary) -> void:
	var entry := Units.record(f.state, f.enemy)
	entry["battle_retreat"] = true
	entry["withdrawal_cause"] = "retreat"
	entry["order"] = ArmySystem.ORDER_MARCH
	entry["dest_x_m"] = -60000
	entry["dest_y_m"] = 0


## One battle day without the marches: the deployment step, then the fight.
func _day(f: Dictionary) -> bool:
	f.state.day += 1
	BattleDeployment.deploy_day(f.repo, f.state, f.battle)
	assert_true(BattleGroups.refresh(f.repo, f.state, f.battle))
	return bool(BattleSystem.fight(f.repo, f.state, f.battle, f.events).get("ended", false))


func _rounds(f: Dictionary) -> Array:
	return (f.events as Array).filter(func(e: Dictionary) -> bool: return e.kind == "round")


func _lost(round: Dictionary) -> int:
	var lost := 0
	for result: Dictionary in round.results.values():
		lost += int(result.dead) + int(result.wounded)
	return lost


func test_a_field_battle_fights_no_round_out_of_reach() -> void:
	var f := _fixture()
	var rng: Dictionary = f.state.rng.to_dict()
	var supplies := int(Units.record(f.state, f.a).supplies)
	BattleSystem.fight(f.repo, f.state, f.battle, f.events)
	assert_eq(int(f.battle.rounds), 0, "4 km apart: no round")
	assert_eq(f.state.rng.to_dict(), rng, "no draw")
	assert_eq(int(Units.record(f.state, f.enemy).morale), 100, "no verdict on anyone's morale")
	assert_eq(int(Units.record(f.state, f.a).supplies), supplies, "and no attack to feed")
	for i in 4:
		_day(f)
	assert_gt(_rounds(f).size(), 0, "the attack closes and is fought")
	assert_gt(_lost(_rounds(f)[0]), 0, "its first round costs men")


func test_a_pursuit_closes_on_a_withdrawal_that_is_held() -> void:
	for standoff: bool in [false, true]:
		var f := _fixture(4000, standoff)
		_held_withdrawal(f)
		var ended := false
		for i in 6:
			ended = _day(f) or ended
		assert_false(ended, "the battle stands while the pursuit closes and fights")
		assert_gt(BattleGroups.engaged_counts(f.repo, f.state, f.battle, f.a).x, 0, "the pursuer reaches it")
		assert_gt(_rounds(f).size(), 0, "and fights it")
		for round: Dictionary in _rounds(f):
			assert_gt(_lost(round), 0, "round %d costs men" % int(round.round))


func test_a_pursuer_steps_no_farther_than_a_days_deployment() -> void:
	var f := _fixture(4000)
	_held_withdrawal(f)
	f.state.day += 1
	BattleDeployment.deploy_day(f.repo, f.state, f.battle)
	assert_eq(Units.at_m(f.repo, f.state, f.a), Vector2i(4000 - int(f.repo.bal("battle_deploy_step_m")), 0))
	assert_eq(Units.at_m(f.repo, f.state, f.enemy), Vector2i.ZERO, "the withdrawing unit moves by its march alone")


func test_a_pursuit_that_cannot_close_ends_the_battle() -> void:
	var f := _fixture()
	_held_withdrawal(f)
	f.repo.balance["army_march_grid_px"] = 1.0
	MarchPath.use(f.repo, MarchPath.build(f.repo, 5, 1, 1000, PackedByteArray([0, 0, 255, 0, 0])))
	var ended := false
	var days := 0
	while not ended and days < 10:
		ended = _day(f)
		days += 1
	MarchPath.forget()
	assert_eq(Units.at_m(f.repo, f.state, f.a), Vector2i(4000, 0), "water between them")
	assert_true(ended, "a battle nobody can fight is not kept")
	assert_eq(days, int(f.repo.bal("battle_quiet_end_days")) + 1, "ended once it stood quiet")
	assert_eq(_rounds(f).size(), 0)
	assert_false(Units.record(f.state, f.enemy).has("battle_retreat"), "the withdrawal is over")
	assert_eq(Units.record(f.state, f.enemy).get("let_go"), [f.a], "let go on its march")


func test_a_holding_side_does_not_pursue() -> void:
	var f := _fixture()
	_held_withdrawal(f)
	f.battle.actions.att = {"kind": "hold"}
	f.state.day += 1
	BattleDeployment.deploy_day(f.repo, f.state, f.battle)
	assert_eq(Units.at_m(f.repo, f.state, f.a), Vector2i(4000, 0))


func test_a_bounded_pursuit_stops_at_its_farthest() -> void:
	var f := _fixture()
	_held_withdrawal(f)
	f.battle.actions.att = {"kind": "hold"}
	var order := {"id": "p", "unit": f.a, "battle_id": 896, "task": "pursue", "max_route_m": 1000}
	assert_eq(BattleTaskSystem.issue_task(f.repo, f.state, order).get("status"), "pending")
	BattleTaskSystem.deliver_task(f.repo, f.state, "p")
	var ended := false
	while not ended and int(f.state.day) < 20:
		ended = _day(f)
		assert_eq(Units.at_m(f.repo, f.state, f.a), Vector2i(3000, 0), "1 000 m and no farther")
	assert_true(ended, "nobody pursues any more: the battle ends")


func test_pursuing_archers_stop_within_their_reach() -> void:
	var f := _fixture()
	f.state.army_roster[f.a].infantry = "0"
	f.state.army_roster[f.a].archers = "500"
	assert_eq(BattleRanged.share(f.repo, f.state, f.a), 1000)
	_held_withdrawal(f)
	for i in 4:
		_day(f)
	assert_eq(BattleGroups.engaged_counts(f.repo, f.state, f.battle, f.a).x, 0, "never into contact")
	assert_gt(int(BattleRanged.counts(f.repo, f.state, f.battle, f.a).firing), 0, "in range and shooting")
	assert_gt(_rounds(f).size(), 0)
	for round: Dictionary in _rounds(f):
		assert_gt(_lost(round), 0, "round %d costs men" % int(round.round))


## Only a field battle has pursuers: at a town the defenders keep their posts and SiegeStorm
## brings the stormers up.
func test_nobody_pursues_in_a_battle_at_a_town() -> void:
	var f := _fixture()
	_held_withdrawal(f)
	f.battle["town"] = String(f.repo.burgs.keys()[0])
	f.state.day += 1
	BattleDeployment.deploy_day(f.repo, f.state, f.battle)
	assert_eq(Units.at_m(f.repo, f.state, f.a), Vector2i(4000, 0))
	assert_ne(int(f.battle.get("deployed_day", -1)), f.state.absolute_day(), "nobody closes: the day is quiet")
