extends GutTest
## The walk of a battle's units to their cells (BattleDeployment.deploy_day). Hand-computed with
## battle_cell_m 3000, battle_line_gap_m 100, battle_standoff_gap_m 3000 and battle_deploy_step_m 3500
## (data/battle/balance.csv): the two fronts of a file stand 6000 m from centre to centre in the
## stand-off and 3100 m once the lines have closed.
const SuiteData := preload("res://tests/suite_data.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")
const BattleScenario := preload("res://tests/fixtures/battle_scenario.gd")

const FAR := Vector2i(900000, 900000)


## A crown unit `a` that marched on a raider's `enemy` standing at the origin, `at` from him, both of
## foot, and their battle as the contact starts it. Straight steps: no ground is closed.
func _fixture(at := Vector2i(12000, 0), standoff := false) -> Dictionary:
	var f := _hosts(standoff)
	f["a"] = f["ours"][0]
	f["enemy"] = f["theirs"][0]
	for code: String in [f.a, f.enemy]:
		_foot(f, code, 500)
	_stand(f, f.a, at)
	_stand(f, f.enemy, Vector2i.ZERO)
	Regiment.edit_of(f.state, f.a).order = ArmySystem.ORDER_MARCH
	assert_true(BattleContacts.start_battle(f.repo, f.state, f.a, f.enemy, "", []))
	f["battle"] = f.state.battles[0]
	return f


## A campaign with nobody near the origin: `ours` and `theirs`, the codes of each host's land units,
## fed, in good heart and with no orders of their own.
func _hosts(standoff: bool) -> Dictionary:
	var repo := SuiteData.open_country(SuiteData.repo())
	if standoff:
		SuiteData.with_standoff(repo)
	var state := SuiteData.campaign(repo, 9446)
	state.town_seat.clear()
	state.ai_hosts.clear()
	state.tick = 1
	state.day = 5
	var out := {"repo": repo, "state": state, "ours": [], "theirs": []}
	for host: Dictionary in repo.raid_hosts:
		for code: String in EnemyAi.host_units(repo, state, host):
			if not state.foes.has(code):
				state.foes[code] = ArmySystem.starting_state(repo, Units.row(repo, code, state), state)
	for pair: Array in [["ours", state.regiments], ["theirs", state.foes]]:
		var codes: Array = pair[1].keys()
		codes.sort()
		for code: String in codes:
			if not Units.can_fight(repo, state, code):
				continue
			out[pair[0]].append(code)
			var entry := Regiment.edit_of(state, code)
			entry.unset("host")
			entry.supplies = 400000
			entry.morale = 100
			entry.order = ArmySystem.ORDER_STANDBY
			entry.camp_town = ""
			_stand(out, code, FAR if pair[0] == "ours" else -FAR)
	return out


func _stand(f: Dictionary, code: String, at: Vector2i) -> void:
	var entry := Regiment.edit_of(f.state, code)
	entry.x_m = at.x
	entry.y_m = at.y


func _foot(f: Dictionary, code: String, men: int) -> void:
	for arm: String in f.repo.arms:
		Unit.edit_of(f.state, code).set_men(arm, 0)
	Unit.edit_of(f.state, code).is_royal = false
	Unit.edit_of(f.state, code).infantry = men
	assert_true(Personnel.replace(f.repo, f.state, code, men).is_ok())


func _at(f: Dictionary, code: String) -> Vector2i:
	return Units.at_m(f.repo, f.state, code)


func _day(f: Dictionary) -> void:
	f.state.day += 1
	BattleDeployment.deploy_day(f.repo, f.state, f.battle)


func test_two_with_no_standoff_draw_up_on_the_day_of_contact() -> void:
	var f := _fixture(Vector2i(5000, 0))
	# The middle of 5000 m is 2500; each front's centre lies 1550 m from it.
	assert_eq(_at(f, f.a), Vector2i(4050, 0))
	assert_eq(_at(f, f.enemy), Vector2i(950, 0))
	var today: int = f.state.absolute_day()
	assert_eq(f.battle.ground.formed_day, {f.a: today, f.enemy: today})
	assert_eq(int(f.battle.ground.joined_day), today, "nothing holds them: the lines are closed")


func test_targets_and_two_day_approach() -> void:
	var f := _fixture()
	assert_eq(BattleDeployment.cell_place(f.repo, f.state, f.battle, f.a), Vector2i(7550, 0))
	assert_eq(BattleDeployment.cell_place(f.repo, f.state, f.battle, f.enemy), Vector2i(4450, 0))
	assert_eq(_at(f, f.a), Vector2i(8500, 0), "a day's step on the day of contact")
	assert_eq(_at(f, f.enemy), Vector2i(3500, 0))
	assert_false(f.battle.ground.joined_day >= 0, "nobody has formed")
	_day(f)
	assert_eq(_at(f, f.a), Vector2i(7550, 0))
	assert_eq(_at(f, f.enemy), Vector2i(4450, 0))
	assert_eq(int(f.battle.ground.joined_day), f.state.absolute_day())


func test_diagonal_deployment_uses_a_positive_step_inside_the_integer_budget() -> void:
	var from := Vector2i(12000, 12000)
	var f := _fixture(from)
	var budget := int(f.repo.bal("battle_deploy_step_m"))
	for delta: Vector2i in [_at(f, f.a) - from, _at(f, f.enemy)]:
		assert_gt(delta.length_squared(), (budget - 5) * (budget - 5), "rounding a diagonal costs a few metres, never the step")
		assert_lte(delta.length_squared(), budget * budget)


func test_a_small_and_a_large_unit_close_into_contact_and_stay_there() -> void:
	var f := _fixture()
	_foot(f, f.a, 201)
	_foot(f, f.enemy, 1000)
	for i: int in 3:
		_day(f)
	var held := [_at(f, f.a), _at(f, f.enemy)]
	assert_eq((held[0] - held[1]).x, 3100, "a cell and the gap between the lines, whatever their men")
	assert_true(BattleCells.touch(f.repo, held[0], held[1]))
	_day(f)
	assert_eq([_at(f, f.a), _at(f, f.enemy)], held)


func test_a_seated_or_captured_unit_does_not_step() -> void:
	var f := _fixture()
	_stand(f, f.a, Vector2i(12000, 0))
	var kingdom: String = f.state.army_roster[f.a].kingdom_code
	for town: String in f.repo.burgs:
		if ArmyGround.holds(f.repo, f.state, kingdom, town):
			f.state.town_seat = {town: f.a}
			break
	assert_ne(ArmyGround.seated_in(f.repo, f.state, f.a), "")
	_day(f)
	assert_eq(_at(f, f.a), Vector2i(12000, 0), "it keeps the seat")
	assert_true(BattleDeployment.formed(f.battle, f.a), "and has formed there")
	assert_eq(_at(f, f.enemy), Vector2i(4450, 0), "its foe takes his cell")
	var g := _fixture()
	_stand(g, g.enemy, Vector2i.ZERO)
	Regiment.edit_of(g.state, g.enemy).tie.captured = true
	_day(g)
	assert_eq(_at(g, g.enemy), Vector2i.ZERO)
	assert_eq(BattleLines.cell_of(g.battle, g.enemy), {}, "a captured unit holds no cell")


func test_the_line_does_not_turn_with_a_unit_that_strays() -> void:
	var f := _fixture()
	_day(f)
	var axis := int(f.battle.ground.deployment_axis_deg)
	var place := Vector2i(int(f.battle.spot.place_x_m), int(f.battle.spot.place_y_m))
	_stand(f, f.a, _at(f, f.a) + Vector2i(0, 5000))
	_day(f)
	assert_eq(int(f.battle.ground.deployment_axis_deg), axis)
	assert_eq(Vector2i(int(f.battle.spot.place_x_m), int(f.battle.spot.place_y_m)), place)
	assert_eq(_at(f, f.enemy), Vector2i(4450, 0), "nobody else moves for it")
	_day(f)
	assert_eq(_at(f, f.a), Vector2i(7550, 0), "it comes back to its own cell")


func test_two_units_abreast_across_the_axis() -> void:
	var f := _fixture()
	var b := String(f.ours[1])
	_foot(f, b, 240)
	_stand(f, b, Vector2i(9000, 0))
	assert_true(BattleContacts.join(f.repo, f.state, f.battle.id, b, "att"))
	for i: int in 2:
		_day(f)
	assert_eq(_at(f, f.a), Vector2i(7550, 0))
	assert_eq(_at(f, b).x, 7550, "on the same line")
	assert_eq(absi(_at(f, b).y), 3100, "a cell and a lane aside")


func test_a_withdrawal_stops_the_whole_deployment() -> void:
	var f := _fixture()
	_stand(f, f.a, Vector2i(12000, 0))
	_stand(f, f.enemy, Vector2i.ZERO)
	Regiment.edit_of(f.state, f.a).tie.battle_retreat = true
	_day(f)
	assert_eq(_at(f, f.a), Vector2i(12000, 0))
	assert_eq(_at(f, f.enemy), Vector2i.ZERO)
	Regiment.edit_of(f.state, f.a).tie.unset("battle_retreat")
	Regiment.edit_of(f.state, f.a).tie.disengaging = 1
	_day(f)
	assert_eq(_at(f, f.a), Vector2i(12000, 0))
	assert_eq(_at(f, f.enemy), Vector2i.ZERO)


func test_retreat_order_stops_both_sides() -> void:
	var f := _fixture()
	_stand(f, f.a, Vector2i(12000, 0))
	_stand(f, f.enemy, Vector2i.ZERO)
	f.battle.att.order = Battle.Order.new("hold")
	f.battle.def.order = Battle.Order.new("retreat")
	_day(f)
	assert_eq(_at(f, f.a), Vector2i(12000, 0))
	assert_eq(_at(f, f.enemy), Vector2i.ZERO)


func test_once_per_day_and_save_roundtrip() -> void:
	var f := _fixture()
	BattleDeployment.deploy_day(f.repo, f.state, f.battle)
	assert_eq(_at(f, f.a), Vector2i(8500, 0), "the day of contact was its deployment day")
	var back := BattleScenario.roundtrip(f.state)
	assert_eq(back.battles[0].to_dict(), f.battle.to_dict(), "cells, ground and formed days survive the save")
	BattleDeployment.deploy_day(f.repo, back, back.battles[0])
	assert_eq(Units.at_m(f.repo, back, f.a), Vector2i(8500, 0), "nor does a loaded game walk twice")
	back.day += 1
	BattleDeployment.deploy_day(f.repo, back, back.battles[0])
	assert_eq(Units.at_m(f.repo, back, f.a), Vector2i(7550, 0))


func test_a_step_across_water_is_not_taken() -> void:
	var f := _fixture()
	_stand(f, f.a, Vector2i(12000, 0))
	_stand(f, f.enemy, Vector2i.ZERO)
	# Fourteen 1000 m cells along x, the one at 9000..9999 water: a step from 12000 to 8500 crosses it.
	var ground := PackedByteArray()
	ground.resize(14)
	ground[9] = 255
	f.repo.balance["army_march_grid_px"] = 1.0
	MarchPath.use(f.repo, MarchPath.build(f.repo, 14, 1, 1000, ground))
	_day(f)
	MarchPath.forget()
	assert_eq(_at(f, f.a), Vector2i(12000, 0))
	assert_eq(_at(f, f.enemy), Vector2i(3500, 0), "the defender's dry step is taken")


func test_friends_pass_through_each_other_a_foe_stops() -> void:
	for foe: bool in [false, true]:
		var f := _fixture(Vector2i(14000, 0), true)
		var b := String(f.ours[1])
		_foot(f, b, 500)
		# The middle is 7000: the front cell's centre lies at 10000.
		_stand(f, f.a, Vector2i(13000, 0))
		_stand(f, f.enemy, Vector2i(9000, 0) if foe else Vector2i(4000, 0))
		if not foe:
			_stand(f, b, Vector2i(11500, 0))
			assert_true(BattleContacts.join(f.repo, f.state, f.battle.id, b, "att"))
		_day(f)
		assert_eq(BattleLines.cell_of(f.battle, f.a), {"line": BattleCells.FRONT, "file": 0})
		assert_eq(_at(f, f.a), Vector2i(12000, 0) if foe else Vector2i(10000, 0),
			"one whole cell from a foe's centre" if foe else "straight through the friend before it")


## Two hosts of six foot units as their march leaves them: two deep, their clearance (2280 m)
## apart, their heads in contact. All twelve come in by themselves and take their cells.
func test_six_a_side_all_reach_their_cells() -> void:
	var f := _hosts(true)
	assert_gte(mini(f.ours.size(), f.theirs.size()), 6, "the pack has six land units a side")
	var twelve: Array = []
	for side: Array in [["ours", 1], ["theirs", -1]]:
		for i: int in 6:
			var code := String(f[side[0]][i])
			twelve.append(code)
			_foot(f, code, 500)
			@warning_ignore("integer_division")
			_stand(f, code, Vector2i(side[1] * (2200 + i / 3 * 2280), (i % 3 - 1) * 2280))
	var events := BattleContacts.prepare_day(f.repo, f.state)
	assert_eq(events.filter(func(e: Dictionary) -> bool: return e.kind == "start").size(), 1)
	f["battle"] = f.state.battles[0]
	for side: String in BattleSystem.SIDES:
		f.battle.side(side).order = Battle.Order.new("hold")
	for i: int in 4:
		f.state.day += 1
		BattleContacts.prepare_day(f.repo, f.state)
	assert_eq(f.state.battles.size(), 1)
	assert_eq([f.battle.att.units.size(), f.battle.def.units.size()], [6, 6])
	assert_eq(f.battle.ground.cells.size(), 12, "every one holds a cell")
	for code: String in twelve:
		assert_true(BattleDeployment.formed(f.battle, code), code + " has formed")
		assert_eq(_at(f, code), BattleDeployment.cell_place(f.repo, f.state, f.battle, code), code + " stands in its cell")


## Two hosts of three foot units abreast, their fronts 4000 m apart, 3000 m from unit to unit. The
## ground is that of all six, not of the two that the scan meets first, and nobody crosses a friend.
func test_the_ground_and_the_files_are_those_of_everybody_there() -> void:
	var f := _hosts(true)
	for side: Array in [["ours", 1], ["theirs", -1]]:
		for i: int in 3:
			_foot(f, String(f[side[0]][i]), 500)
			_stand(f, String(f[side[0]][i]), Vector2i(side[1] * 2000, i * 3000))
	var events := BattleContacts.prepare_day(f.repo, f.state)
	f["battle"] = f.state.battles[0]
	assert_eq(f.battle.at(), Vector2i(0, 3000), "the middle of the six")
	var start: Dictionary = events.filter(func(e: Dictionary) -> bool: return e.kind == "start")[0]
	assert_eq(Vector2i(start.place_x_m, start.place_y_m), f.battle.at(), "and the day tells of that place")
	assert_eq(f.battle.ground.deployment_axis_deg % 180, WarFront.facing_deg(Vector2(1, 0)) % 180, "the lines face straight across")
	f.state.day += 1
	BattleContacts.prepare_day(f.repo, f.state)
	for host: String in ["ours", "theirs"]:
		for i: int in 3:
			assert_eq(_at(f, String(f[host][i])).y, 3000 + (i - 1) * 3100, "%s %d in the file before it" % [host, i])
