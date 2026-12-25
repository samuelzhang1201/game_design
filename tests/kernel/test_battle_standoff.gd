extends GutTest
## Battle stand-off: battle_standoff_days 1, battle_standoff_gap_m 3000 (SuiteData.with_standoff).
## With cells of 3000 m the two fronts stand 6000 m from centre to centre until the lines close,
## and 3100 m (battle_line_gap_m 100) after.
const SuiteData := preload("res://tests/suite_data.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")
const Play := preload("res://tests/invasion_play.gd")

## The crown's `a` attacks from `apart_m` east of a raider's `enemy`, who holds at the origin: one unit
## of 500 foot a side, `codes` the crown's others that can fight, for a test to bring in.
func _fixture(apart_m := 4000) -> Dictionary:
	var repo := SuiteData.with_standoff(SuiteData.open_country(SuiteData.repo()))
	var state := SuiteData.campaign(repo, 9446)
	state.town_seat.clear()
	var codes := state.regiments.keys()
	codes.sort()
	codes = codes.filter(func(c: String) -> bool: return Units.can_fight(repo, state, c))
	var f := {"repo": repo, "state": state, "a": String(codes[0]), "enemy": String(state.foes.keys()[0]), "codes": codes}
	for code: String in [f.a, f.enemy]:
		_arm(f, code, "infantry")
	_stand(f, f.a, Vector2i(apart_m, 0))
	_stand(f, f.enemy, Vector2i.ZERO)
	f["battle"] = Battle.from_dict({"id": 9446, "att": [f.a], "def": [f.enemy], "rounds": 0,
		"town": "", "place_x_m": 0, "place_y_m": 0, "actions": {"att": {"kind": "attack"}, "def": {"kind": "hold"}}})
	state.battles.assign([f.battle])
	BattleFormation.ensure(f.battle)
	BattleDeployment.choose_ground(repo, state, f.battle)
	return f


## `code` made 500 people of one arm, fed and in good heart.
func _arm(f: Dictionary, code: String, arm: String) -> void:
	for other: String in f.repo.arms:
		Unit.edit_of(f.state, code).set_men(other, 0)
	Unit.edit_of(f.state, code).is_royal = false
	Unit.edit_of(f.state, code).set_men(arm, 500)
	assert_true(Personnel.replace(f.repo, f.state, code, 500).is_ok())
	var unit := Regiment.edit_of(f.state, code)
	unit.supplies = 100000
	unit.morale = 100
	unit.order = ArmySystem.ORDER_GARRISON


func _stand(f: Dictionary, code: String, at: Vector2i) -> void:
	var entry := Regiment.edit_of(f.state, code)
	entry.x_m = at.x
	entry.y_m = at.y


func _at(f: Dictionary, code: String) -> Vector2i:
	return Units.at_m(f.repo, f.state, code)


func _day(f: Dictionary) -> void:
	f.state.day += 1
	BattleDeployment.deploy_day(f.repo, f.state, f.battle)


func _formed(f: Dictionary, code: String) -> int:
	return int(f.battle.ground.formed_day.get(code, -1))


func _fight(f: Dictionary) -> Array:
	var events: Array = []
	BattleSystem.fight(f.repo, f.state, f.battle, events)
	return events


func _round_of(events: Array) -> Dictionary:
	for e: Dictionary in events:
		if e.get("kind", "") == "round":
			return e
	return {}


## The day both stand in their cells, 6000 m apart about the middle of 4000 m.
func _formed_on_lines(f: Dictionary) -> int:
	_day(f)
	assert_eq(_at(f, f.a), Vector2i(5000, 0))
	assert_eq(_at(f, f.enemy), Vector2i(-1000, 0))
	assert_eq(_formed(f, f.a), f.state.absolute_day())
	assert_eq(_formed(f, f.enemy), f.state.absolute_day())
	return f.state.absolute_day()


# --- forming, and the stand-off after it ---

func test_formed_the_day_it_arrives() -> void:
	var f := _fixture(14000)   # the cells lie 4000 m away, a day's step is 3500
	_day(f)
	assert_eq(_at(f, f.a), Vector2i(10500, 0))
	assert_eq(_formed(f, f.a), -1, "a unit still walking to its cell is not formed")
	_day(f)
	var arrived: int = f.state.absolute_day()
	assert_eq(_at(f, f.a), Vector2i(10000, 0))
	assert_eq(_formed(f, f.a), arrived)
	_day(f)
	assert_eq(_formed(f, f.a), arrived, "never rewritten")
	assert_true(f.battle.ground.standoff)


func test_blocked_a_whole_day_counts_as_formed() -> void:
	var f := _fixture(14000)
	# Fifteen 1000 m cells along x, the one at 12000..12999 water.
	var ground := PackedByteArray()
	ground.resize(15)
	ground[12] = 255
	f.repo.balance["army_march_grid_px"] = 1.0
	MarchPath.use(f.repo, MarchPath.build(f.repo, 15, 1, 1000, ground))
	_day(f)
	MarchPath.forget()
	assert_eq(_at(f, f.a), Vector2i(14000, 0), "the step across water waits")
	assert_eq(_formed(f, f.a), f.state.absolute_day(), "blocked a whole day: formed where it stopped")
	assert_eq(_formed(f, f.enemy), -1, "its foe is still on its way")


func test_standing_off_reasons() -> void:
	var f := _fixture()
	assert_eq(BattleDeployment.standing_off(f.repo, f.state, f.battle, f.a), Msg.make("battle.reason.forming"))
	var d: int = f.state.absolute_day()
	f.battle.ground.standoff = true
	f.battle.ground.formed_day = {f.a: d}
	var why := Msg.make("battle.reason.standing_off", {"formed": d, "from": d + 1})
	assert_eq(BattleDeployment.standing_off(f.repo, f.state, f.battle, f.a), why)
	f.state.day += 1
	assert_true(Msg.is_blank(BattleDeployment.standing_off(f.repo, f.state, f.battle, f.a)))


func test_a_battle_fought_without_the_flag_is_never_standing_off() -> void:
	var f := _fixture()
	f.battle.rounds = 3
	assert_true(Msg.is_blank(BattleDeployment.standing_off(f.repo, f.state, f.battle, f.a)))
	assert_true(Msg.is_blank(BattleDeployment.standing_off(f.repo, f.state, f.battle, f.enemy)))
	_day(f)
	assert_false(f.battle.ground.standoff)
	assert_eq(_at(f, f.a) - _at(f, f.enemy), Vector2i(3100, 0), "it stands at the lines' gap, not the stand-off's")


func test_town_battle_is_never_standing_off() -> void:
	var f := _fixture()
	f.battle.town = "any_town"
	assert_true(Msg.is_blank(BattleDeployment.standing_off(f.repo, f.state, f.battle, f.a)))


## A storm has no stand-off, so it closes on the defenders before its first round.
func test_a_storm_draws_no_round_until_it_reaches_the_defenders() -> void:
	var f := _fixture(6000)
	f.battle.town = String(f.repo.burgs.keys()[0])
	var rng: Dictionary = f.state.rng.to_dict()
	assert_true(_round_of(_fight(f)).is_empty())
	assert_eq(f.battle.rounds, 0, "6 km off: no round")
	assert_eq(f.state.rng.to_dict(), rng, "and no draw")
	f.state.day += 1
	SiegeStorm.close_in(f.repo, f.state, f.battle)
	var round := _round_of(_fight(f))
	assert_eq(f.battle.rounds, 1, "the storm reaches them and fights")
	assert_eq(round.pairs.map(func(pair: Dictionary) -> String: return pair.kind), ["storm"])
	var lost := 0
	for result: Dictionary in round.results.values():
		lost += int(result.dead) + int(result.wounded)
	assert_gt(lost, 0, "a round fought in contact costs men")


func test_off_when_days_is_zero() -> void:
	var f := _fixture()
	f.repo.balance["battle_standoff_days"] = 0
	assert_true(Msg.is_blank(BattleDeployment.standing_off(f.repo, f.state, f.battle, f.a)))


func test_formed_day_survives_json() -> void:
	var f := _fixture()
	_formed_on_lines(f)
	var back := Scenario.roundtrip(f.state)
	var battle: Battle = back.battles[0]
	assert_true(battle.ground.standoff)
	assert_eq(int(battle.ground.formed_day[f.a]), _formed(f, f.a))
	assert_eq(BattleDeployment.standing_off(f.repo, back, battle, f.a), BattleDeployment.standing_off(f.repo, f.state, f.battle, f.a))


# --- the round's gate and its membership ---

func test_new_battle_does_not_fight_on_contact_day() -> void:
	var f := _fixture()
	var rng: Dictionary = f.state.rng.to_dict()
	var people: Dictionary = StateRecord.save_table(f.state.military_cohorts)
	_fight(f)
	assert_eq(f.battle.rounds, 0, "no unit is formed on the day of contact")
	assert_eq(f.state.rng.to_dict(), rng, "no combat roll")
	assert_eq(StateRecord.save_table(f.state.military_cohorts), people, "no casualty")


func test_first_round_comes_on_formed_day_plus_one() -> void:
	var f := _fixture()
	_formed_on_lines(f)
	_fight(f)
	assert_eq(f.battle.rounds, 0, "day D: standing off")
	_day(f)
	_fight(f)
	assert_eq(f.battle.rounds, 1, "day D+1: the first round")


func test_a_unit_walking_to_its_cell_takes_no_part_in_the_round() -> void:
	var f := _fixture()
	_formed_on_lines(f)
	_day(f)
	var b := String(f.codes[1])
	_arm(f, b, "infantry")
	_stand(f, b, Vector2i(9000, 9000))
	assert_true(BattleContacts.join(f.repo, f.state, 9446, b, "att"))
	_day(f)
	assert_eq(BattleDeployment.standing_off(f.repo, f.state, f.battle, b), Msg.make("battle.reason.forming"))
	var round := _round_of(_fight(f))
	assert_eq(f.battle.rounds, 1, "the formed units fight")
	assert_eq(round.get("att", []), [f.a], "the newcomer is not in the round")
	assert_eq(ArmySystem.fit_count(f.repo, f.state, b), 500, "it takes no loss")
	assert_eq(int(Units.record(f.state, b).morale), 100, "nor any morale")


func test_a_joiner_after_the_lines_closed_needs_no_standoff() -> void:
	var f := _fixture()
	_formed_on_lines(f)
	_day(f)
	assert_true(f.battle.ground.joined_day >= 0)
	var b := String(f.codes[1])
	_arm(f, b, "infantry")
	_stand(f, b, Vector2i(6000, -3100))
	assert_true(BattleContacts.join(f.repo, f.state, 9446, b, "att"))
	_day(f)
	assert_eq(_formed(f, b), f.state.absolute_day(), "it reaches its cell in one step")
	assert_true(Msg.is_blank(BattleDeployment.standing_off(f.repo, f.state, f.battle, b)))
	assert_has(_round_of(_fight(f)).get("att", []), b, "and fights the same day")


func test_no_round_when_one_side_has_no_participant() -> void:
	var f := _fixture()
	_formed_on_lines(f)
	f.battle.ground.formed_day[f.a] -= 5
	f.battle.ground.formed_day[f.enemy] += 1
	var rng: Dictionary = f.state.rng.to_dict()
	_day(f)
	_fight(f)
	assert_eq(f.battle.rounds, 0)
	assert_eq(f.state.rng.to_dict(), rng, "no combat roll")
	assert_eq(_at(f, f.a), Vector2i(5000, 0), "nor does the attacker close on a foe who still stands off")


func test_retreat_wins_over_standoff() -> void:
	var f := _fixture()
	f.battle.att.order = Battle.Order.new("retreat")
	assert_eq(BattleTaskSystem.combat_action(f.repo, f.state, f.battle, f.a).kind, "retreat")


func test_standoff_hold_carries_reason() -> void:
	var f := _fixture()
	var action := BattleTaskSystem.combat_action(f.repo, f.state, f.battle, f.a)
	assert_eq(action.kind, "hold")
	assert_true(action.standoff)
	assert_eq(action.reason, BattleDeployment.standing_off(f.repo, f.state, f.battle, f.a))


# --- the stand-off's lines, and the day they close ---

func test_lines_close_the_day_somebody_may_attack() -> void:
	var f := _fixture()
	var d := _formed_on_lines(f)   # attacking all along: in its cell, no closing
	assert_false(Msg.is_blank(BattleDeployment.standing_off(f.repo, f.state, f.battle, f.a)))
	assert_false(f.battle.ground.joined_day >= 0)
	assert_eq(BattleDeployment.line_offset_m(f.repo, f.state, f.battle, f.a), Vector2i.ZERO, "on its saved place")
	_day(f)
	assert_eq(int(f.battle.ground.joined_day), d + 1)
	assert_eq(_at(f, f.a), Vector2i(3550, 0))
	assert_eq(_at(f, f.enemy), Vector2i(450, 0), "the holder steps up too: a cell and the lines' gap between their centres")
	assert_eq(BattleEngagement.pairs(f.repo, f.state, f.battle).size(), 1, "they fight the same day")
	# The battlefield stays where the lines stood: each saved place lies 1450 behind its unit.
	assert_eq(BattleDeployment.line_offset_m(f.repo, f.state, f.battle, f.a), Vector2i(1450, 0))
	assert_eq(BattleDeployment.line_offset_m(f.repo, f.state, f.battle, f.enemy), Vector2i(-1450, 0))
	f.battle.rounds = 1
	f.battle.att.order = Battle.Order.new("hold")
	f.battle.def.order = Battle.Order.new("hold")
	_day(f)
	assert_eq(_at(f, f.a), Vector2i(3550, 0), "in a lull nobody falls back to the stand-off's line")
	assert_eq(_at(f, f.enemy), Vector2i(450, 0))
	assert_eq(int(f.battle.ground.joined_day), d + 1)


func test_holding_side_does_not_close() -> void:
	var f := _fixture()
	f.battle.att.order = Battle.Order.new("hold")
	f.battle.def.order = Battle.Order.new("hold")
	_formed_on_lines(f)
	for i: int in 4:
		_day(f)
	assert_false(f.battle.ground.joined_day >= 0)
	assert_eq(_at(f, f.a), Vector2i(5000, 0))
	assert_eq(_at(f, f.enemy), Vector2i(-1000, 0))


func test_formed_units_keep_places_once_the_newcomer_forms() -> void:
	var f := _fixture()
	var b := String(f.codes[1])
	f.battle.att.order = Battle.Order.new("hold")
	f.battle.def.order = Battle.Order.new("hold")
	var formed := _formed_on_lines(f)
	_stand(f, b, Vector2i(3000, 3000))
	assert_true(BattleContacts.join(f.repo, f.state, 9446, b, "att"))
	for i: int in 3:
		_day(f)
	assert_gt(_formed(f, b), formed, "the newcomer formed")
	assert_eq(_at(f, f.a), Vector2i(5000, 0), "a formed unit never shifts, before or after the newcomer forms")
	assert_eq(_formed(f, f.a), formed)
	assert_eq(_at(f, b), BattleDeployment.cell_place(f.repo, f.state, f.battle, b))


func test_withdrawing_battle_still_forms() -> void:
	var f := _fixture(300)
	Regiment.edit_of(f.state, f.enemy).tie.disengaging = 1
	_day(f)
	assert_true(BattleEngagement.side_leaves(f.state, f.battle, "def"))
	assert_eq(_formed(f, f.a), f.state.absolute_day(), "no line to walk to: formed where it stands")
	assert_eq(_formed(f, f.enemy), f.state.absolute_day())


# --- shooters ---

func test_ranged_fire_waits_until_a_unit_has_formed() -> void:
	var f := _fixture()
	var bow := String(f.codes[1])
	_arm(f, bow, "archers")
	_stand(f, bow, Vector2i(8000, 0))
	assert_true(BattleContacts.join(f.repo, f.state, 9446, bow, "att"))
	assert_eq(BattleLines.cell_of(f.battle, bow).get("line"), BattleCells.SECOND)
	for i: int in 3:
		_day(f)
	assert_eq(BattleEngagement.pairs(f.repo, f.state, f.battle)[0].att_shots, [bow] as Array[String], "formed: it shoots over its front")
	assert_true(BattleRanged.fires(f.repo, f.state, f.battle, bow))
	f.battle.ground.formed_day.erase(bow)
	assert_eq(BattleEngagement.pairs(f.repo, f.state, f.battle)[0].att_shots, [] as Array[String], "still walking to its cell: no shot")
	assert_false(BattleRanged.fires(f.repo, f.state, f.battle, bow))
	f.battle.ground.formed_day[bow] = f.state.absolute_day()
	f.battle.ground.formed_day.erase(f.enemy)
	assert_false(BattleRanged.fires(f.repo, f.state, f.battle, bow), "nor is a foe still walking shot at")


func test_archers_against_archers_shoot_from_their_cells() -> void:
	var f := _fixture()
	for code: String in [f.a, f.enemy]:
		_arm(f, code, "archers")
	_formed_on_lines(f)
	_day(f)
	assert_eq(BattleEngagement.pairs(f.repo, f.state, f.battle).size(), 1)
	for code: String in [f.a, f.enemy]:
		assert_true(BattleRanged.fires(f.repo, f.state, f.battle, code), "nobody comes to close quarters")
		assert_eq(BattleEngagement.context(f.repo, f.state, f.battle,
			BattleEngagement.pairs(f.repo, f.state, f.battle)[0], code).kind, "ranged")
	var held := _at(f, f.a)
	for i: int in 3:
		_day(f)
	assert_eq(_at(f, f.a), held, "it holds its place")


# --- merge ---

func test_merge_unions_formed_day() -> void:
	var survivor := Battle.from_dict({"att": ["a"], "def": ["e"], "rounds": 0, "standoff": true, "formed_day": {"a": 5}})
	var gone := Battle.from_dict({"att": ["b"], "def": ["f"], "rounds": 0, "standoff": true, "formed_day": {"f": 7}})
	BattleMerge.fold_standoff(survivor, gone, {})
	assert_eq(survivor.ground.formed_day, {"a": 5, "f": 7})
	assert_true(survivor.ground.standoff)


func test_merge_into_a_fought_battle_keeps_it_fighting() -> void:
	var survivor := Battle.from_dict({"att": ["a", "x"], "def": ["e"], "rounds": 2})
	var gone := Battle.from_dict({"att": ["x"], "def": ["f"], "rounds": 0, "standoff": true, "formed_day": {"x": 9}})
	BattleMerge.fold_standoff(survivor, gone, {"x": "att"})
	assert_eq(survivor.ground.formed_day, {"x": 9, "a": 0, "e": 0}, "the fought battle's units count as formed; the newcomer keeps its day")
	assert_true(survivor.ground.standoff)


func test_merge_of_two_battles_without_the_flag_adds_nothing() -> void:
	var survivor := Battle.from_dict({"att": ["a"], "def": ["e"], "rounds": 2})
	BattleMerge.fold_standoff(survivor, Battle.from_dict({"att": ["b"], "def": ["f"], "rounds": 1}), {})
	assert_false(survivor.ground.standoff)
	assert_false(not survivor.ground.formed_day.is_empty())


# --- a field battle day by day through BattleSystem.settle_day (cells, deployment, rounds) ---

func test_field_battle_forms_stands_off_closes_then_fights() -> void:
	var repo := SuiteData.with_standoff(SuiteData.no_clearance(SuiteData.open_country(SuiteData.repo())))
	var state := Scenario.contact(repo, 10)
	state.town_seat.clear()
	BattleContacts.detect_contacts(repo, state)
	var battle: Battle = state.battles[0]
	battle.att.order = Battle.Order.new("attack")
	battle.def.order = Battle.Order.new("attack")
	for entry: Regiment in state.regiments.values() + state.foes.values():
		entry.morale = 80
		entry.supplies = 10000
	var widest := 0
	var first_round := -1
	for i: int in 10:
		var rng := state.rng.to_dict()
		BattleSystem.settle_day(repo, state)
		battle = state.battles[0]
		if battle.rounds > 0:
			first_round = state.absolute_day()
			break
		assert_eq(state.rng.to_dict(), rng, "no round, no draw (day %d)" % state.absolute_day())
		widest = maxi(widest, absi(Units.at_m(repo, state, String(battle.att.units[0])).x
			- Units.at_m(repo, state, String(battle.def.units[0])).x))
		ArmyStores.eat_day(repo, state)
		state.day += 1
	assert_true(battle.ground.standoff)
	assert_almost_eq(widest, 6000, 1, "the lines stood the stand-off gap apart")
	var formed: int = battle.ground.formed_day.values().max()
	assert_eq(first_round, formed + 1, "the first round comes on the day the stand-off ends")
	assert_eq(int(battle.ground.joined_day), first_round)


# --- the lines drawn up ---

## Another of the crown's foot in the battle, `at` a place of its own.
func _beside(f: Dictionary, index: int, at: Vector2i) -> String:
	var code := String(f.codes[index])
	_arm(f, code, "infantry")
	_stand(f, code, at)
	assert_true(BattleContacts.join(f.repo, f.state, 9446, code, "att"))
	return code


func test_the_lines_wait_for_a_front_unit_on_its_way() -> void:
	var f := _fixture()
	var late := _beside(f, 1, Vector2i(5000, -9000))   # its cell lies 5900 m away, at (5000, -3100)
	var first := _formed_on_lines(f)
	assert_false(BattleDeployment.drawn_up(f.repo, f.state, f.battle), "one is still on its way")
	_day(f)
	assert_eq(_at(f, late), Vector2i(5000, -3100))
	assert_true(BattleDeployment.drawn_up(f.repo, f.state, f.battle))
	assert_false(f.battle.ground.joined_day >= 0, "it stands off its day too")
	_day(f)
	assert_eq(int(f.battle.ground.joined_day), first + 2)


func test_the_lines_wait_only_so_long() -> void:
	var f := _fixture()
	f.repo.balance["battle_form_wait_days"] = 2
	var late := _beside(f, 1, Vector2i(5000, -60000))
	var first := _formed_on_lines(f)
	_day(f)
	assert_false(BattleDeployment.drawn_up(f.repo, f.state, f.battle))
	_day(f)
	assert_true(BattleDeployment.drawn_up(f.repo, f.state, f.battle), "two days are out")
	assert_false(f.battle.ground.joined_day >= 0)
	_day(f)
	assert_eq(int(f.battle.ground.joined_day), first + 3)
	assert_eq(_formed(f, late), -1, "they close without it")


func test_the_second_line_holds_nobody_up() -> void:
	var f := _fixture()
	var bows := String(f.codes[1])
	_arm(f, bows, "archers")
	_stand(f, bows, Vector2i(5000, -60000))
	assert_true(BattleContacts.join(f.repo, f.state, 9446, bows, "att"))
	var first := _formed_on_lines(f)
	assert_true(BattleDeployment.drawn_up(f.repo, f.state, f.battle))
	_day(f)
	assert_eq(int(f.battle.ground.joined_day), first + 1)
