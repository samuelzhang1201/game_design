extends GutTest
## Battle stand-off: battle_standoff_days 1, battle_standoff_gap_m 3000
## (SuiteData.with_standoff).
const SuiteData := preload("res://tests/suite_data.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")

func _fixture(apart_m := 4000) -> Dictionary:
	var repo := SuiteData.with_standoff(SuiteData.open_country(SuiteData.repo()))
	for row: Dictionary in repo.unit_footprints.values():
		row.radius_m = 20
		row.pitch_m = 80
	var state := SuiteData.campaign(repo, 9446)
	state.town_seat.clear()
	var codes := state.regiments.keys()
	codes.sort()
	# melee units: a ranged one keeps its own stand-off distance when it attacks
	codes = codes.filter(func(c: String) -> bool: return BattleRanged.share(repo, state, c) == 0 and ArmySystem.fit_count(repo, state, c) > 0)
	var a := String(codes[0])
	var enemy := String(state.foes.keys()[0])
	state.regiments[a]["x_m"] = apart_m
	state.regiments[a]["y_m"] = 0
	state.foes[enemy]["x_m"] = 0
	state.foes[enemy]["y_m"] = 0
	var battle := {"id": 9446, "att": [a], "def": [enemy], "rounds": 0,
		"town": "", "place_x_m": 0, "place_y_m": 0, "actions": {}}
	state.battles = [battle]
	BattleFormation.ensure(battle)
	return {"repo": repo, "state": state, "a": a, "enemy": enemy, "battle": battle, "codes": codes}

func _at(f: Dictionary, code: String) -> Vector2i:
	return Units.at_m(f.repo, f.state, code)

func _day(f: Dictionary) -> void:
	f.state.day += 1
	BattleDeployment.deploy_day(f.repo, f.state, f.battle)

func _formed(f: Dictionary, code: String) -> int:
	return int(f.battle.get("formed_day", {}).get(code, -1))


func test_unit_is_formed_the_day_it_stops() -> void:
	var f := _fixture()
	var seen := -1
	for i in 6:
		var before := _at(f, f.a)
		_day(f)
		if _at(f, f.a) != before:
			assert_eq(_formed(f, f.a), -1, "a unit still walking to its line is not formed")
		elif seen < 0:
			seen = f.state.absolute_day()
			assert_eq(_formed(f, f.a), seen, "formed the first day its anchor does not move")
	assert_gt(seen, 0)
	assert_eq(_formed(f, f.a), seen, "never rewritten")
	assert_true(f.battle.get("standoff", false))


func test_blocked_unit_is_formed_where_it_stops() -> void:
	var f := _fixture()
	f.repo.balance["army_march_grid_px"] = 1.0
	MarchPath.use(f.repo, MarchPath.build(f.repo, 5, 1, 1000, PackedByteArray([0, 0, 255, 0, 0])))
	_day(f)
	MarchPath.forget()
	assert_eq(_at(f, f.a), Vector2i(4000, 0), "the step across water waits")
	assert_eq(_formed(f, f.a), f.state.absolute_day(), "blocked a whole day: formed where it stopped")


func test_standing_off_reasons() -> void:
	var f := _fixture()
	assert_eq(BattleDeployment.standing_off(f.repo, f.state, f.battle, f.a), Msg.make("battle.reason.forming"))
	var d: int = f.state.absolute_day()
	f.battle["standoff"] = true
	f.battle["formed_day"] = {f.a: d}
	var why := Msg.make("battle.reason.standing_off", {"formed": d, "from": d + 1})
	assert_eq(BattleDeployment.standing_off(f.repo, f.state, f.battle, f.a), why)
	f.state.day += 1
	assert_true(Msg.is_blank(BattleDeployment.standing_off(f.repo, f.state, f.battle, f.a)))


func test_legacy_battle_is_never_standing_off() -> void:
	var f := _fixture()
	f.battle.rounds = 3
	assert_true(Msg.is_blank(BattleDeployment.standing_off(f.repo, f.state, f.battle, f.a)))
	assert_true(Msg.is_blank(BattleDeployment.standing_off(f.repo, f.state, f.battle, f.enemy)))
	_day(f)
	assert_false(f.battle.has("standoff"))
	assert_false(f.battle.has("formed_day"))


func test_town_battle_is_never_standing_off() -> void:
	var f := _fixture()
	f.battle.town = "any_town"
	assert_true(Msg.is_blank(BattleDeployment.standing_off(f.repo, f.state, f.battle, f.a)))


## A storm has no stand-off, so it closes on the defenders before its first round.
func test_a_storm_draws_no_round_until_it_reaches_the_defenders() -> void:
	var f := _fixture()
	f.battle.town = String(f.repo.burgs.keys()[0])
	f.battle.actions = {"att": {"kind": "attack"}, "def": {"kind": "hold"}}
	for code: String in [f.a, f.enemy]:
		Units.record(f.state, code)["supplies"] = 100000
		Units.record(f.state, code)["morale"] = 100
	assert_true(BattleGroups.refresh(f.repo, f.state, f.battle))
	var rng: Dictionary = f.state.rng.to_dict()
	var events: Array = []
	BattleSystem.fight(f.repo, f.state, f.battle, events)
	assert_eq(int(f.battle.rounds), 0, "4 km off: no round")
	assert_eq(f.state.rng.to_dict(), rng, "and no draw")
	assert_true(_round_of(events).is_empty())
	for i in 4:
		_day(f)
		BattleGroups.refresh(f.repo, f.state, f.battle)
		BattleSystem.fight(f.repo, f.state, f.battle, events)
		if int(f.battle.rounds) > 0: break
	assert_eq(int(f.battle.rounds), 1, "the storm reaches them and fights")
	var lost := 0
	for result: Dictionary in _round_of(events).results.values():
		lost += int(result.dead) + int(result.wounded)
	assert_gt(lost, 0, "a round fought in contact costs men")


func test_off_when_days_is_zero() -> void:
	var f := _fixture()
	f.repo.balance["battle_standoff_days"] = 0
	assert_true(Msg.is_blank(BattleDeployment.standing_off(f.repo, f.state, f.battle, f.a)))


func test_formed_day_survives_json() -> void:
	var f := _fixture()
	for i in 4:
		_day(f)
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(f.state.to_dict())))
	var battle: Dictionary = back.battles[0]
	assert_true(battle.get("standoff", false))
	assert_eq(int(battle.formed_day[f.a]), _formed(f, f.a))
	assert_eq(BattleDeployment.standing_off(f.repo, back, battle, f.a), BattleDeployment.standing_off(f.repo, f.state, f.battle, f.a))


# --- the gate and the round's membership (no geometry: BattleSystem.fight on a bare battle) ---

func _round_fixture() -> Dictionary:
	var repo := SuiteData.with_standoff(SuiteData.repo())
	var state := SuiteData.campaign(repo, 9443)
	state.day = 10
	var codes := state.regiments.keys()
	codes.sort()
	var enemy := String(state.foes.keys()[0])
	var battle := {"id": 9443, "att": [codes[0]], "def": [enemy], "rounds": 0,
		"town": "", "place_x_m": 0, "place_y_m": 0,
		"actions": {"att": {"kind": "attack"}, "def": {"kind": "attack"}}}
	state.battles = [battle]
	for code: String in [codes[0], codes[1], enemy]:
		Units.record(state, code)["supplies"] = 100000
		Units.record(state, code)["morale"] = 100
	return {"repo": repo, "state": state, "a": String(codes[0]), "b": String(codes[1]),
		"enemy": enemy, "battle": battle}

func _fight(f: Dictionary) -> Array:
	var events: Array = []
	BattleSystem.fight(f.repo, f.state, f.battle, events)
	return events

func _round_of(events: Array) -> Dictionary:
	for e: Dictionary in events:
		if e.get("kind", "") == "round": return e
	return {}

func test_new_battle_does_not_fight_on_contact_day() -> void:
	var f := _round_fixture()
	var rng: Dictionary = f.state.rng.to_dict()
	var people: Dictionary = GameState.cohorts_to_dict(f.state.military_cohorts)
	_fight(f)
	assert_eq(int(f.battle.rounds), 0, "no unit is formed on the day of contact")
	assert_eq(f.state.rng.to_dict(), rng, "no combat roll")
	assert_eq(GameState.cohorts_to_dict(f.state.military_cohorts), people, "no casualty")

func test_first_round_comes_on_formed_day_plus_one() -> void:
	var f := _round_fixture()
	var d: int = f.state.absolute_day()
	f.battle["standoff"] = true
	f.battle["formed_day"] = {f.a: d, f.enemy: d}
	_fight(f)
	assert_eq(int(f.battle.rounds), 0, "day D: standing off")
	f.state.day += 1
	_fight(f)
	assert_eq(int(f.battle.rounds), 1, "day D+1: the first round")

func test_joining_unit_stands_off_while_others_fight() -> void:
	var f := _round_fixture()
	var d: int = f.state.absolute_day()
	f.battle.att = [f.a, f.b]
	f.battle["standoff"] = true
	f.battle["formed_day"] = {f.a: d - 5, f.enemy: d - 5, f.b: d}
	var fit_b := ArmySystem.fit_count(f.repo, f.state, f.b)
	var morale_b := int(Units.record(f.state, f.b).morale)
	var round := _round_of(_fight(f))
	assert_eq(int(f.battle.rounds), 1, "the formed units fight")
	assert_eq(round.get("att", []), [f.a], "the newcomer is not in the round")
	assert_eq(ArmySystem.fit_count(f.repo, f.state, f.b), fit_b, "it takes no loss")
	assert_eq(int(Units.record(f.state, f.b).morale), morale_b, "nor any morale")

func test_no_round_when_one_side_has_no_participant() -> void:
	var f := _round_fixture()
	var d: int = f.state.absolute_day()
	f.battle["standoff"] = true
	f.battle["formed_day"] = {f.a: d - 5, f.enemy: d}
	var rng: Dictionary = f.state.rng.to_dict()
	_fight(f)
	assert_eq(int(f.battle.rounds), 0)
	assert_eq(f.state.rng.to_dict(), rng, "no combat roll")

func test_retreat_wins_over_standoff() -> void:
	var f := _round_fixture()
	f.battle.actions.att = {"kind": "retreat"}
	assert_eq(BattleTaskSystem.combat_action(f.repo, f.state, f.battle, f.a).kind, "retreat")

func test_standoff_hold_carries_reason() -> void:
	var f := _round_fixture()
	var action := BattleTaskSystem.combat_action(f.repo, f.state, f.battle, f.a)
	assert_eq(action.kind, "hold")
	assert_true(action.get("standoff", false))
	assert_eq(action.reason, BattleDeployment.standing_off(f.repo, f.state, f.battle, f.a))


# --- stand-off lines, closing, newcomers (the deployment fixture: radius 20, pitch 80) ---

func test_standoff_lines_are_gap_apart() -> void:
	var f := _fixture()
	var t: Dictionary = BattleDeployment.deployment(f.repo, f.state, f.battle)
	# With no stand-off the lines (gap 100) stand at ±70 (test_battle_deployment_lines): each anchor is
	# its front surface - 20 - 30... behind; the gap grows by 2900, half each side, so ±1520.
	assert_eq(t[f.enemy], Vector2i(-1520, 0))
	assert_eq(t[f.a], Vector2i(1520, 0))

func test_legacy_battle_keeps_line_gap() -> void:
	var f := _fixture()
	f.battle.rounds = 1
	var t: Dictionary = BattleDeployment.deployment(f.repo, f.state, f.battle)
	assert_eq(t[f.enemy], Vector2i(-70, 0))
	assert_eq(t[f.a], Vector2i(70, 0))

## Day 1 both step onto their lines (4000 -> 1520 is 2480, inside battle_deploy_step_m 2500);
## day 2 neither moves, so both are formed and stand off that one day.
func _formed_on_lines(f: Dictionary) -> int:
	for i in 2: _day(f)
	assert_eq(_at(f, f.a), Vector2i(1520, 0))
	assert_eq(_at(f, f.enemy), Vector2i(-1520, 0))
	assert_eq(_formed(f, f.a), f.state.absolute_day())
	return _formed(f, f.a)

## Both units 100 fit men; the foe (the campaign's first is an archer unit) made foot when `melee`.
func _hundreds(f: Dictionary, melee: bool) -> void:
	if melee:
		for arm: String in f.repo.world_table("military", "unit_types"):
			f.state.army_roster[f.enemy][arm] = "0"
		f.state.army_roster[f.enemy].infantry = "500"
	for code: String in [f.a, f.enemy]: Personnel.replace(f.repo, f.state, code, 100)

func test_both_sides_step_to_the_middle_once_the_fight_is_joined() -> void:
	# once the battle starts both sides charge into the ground between their lines
	var f := _fixture()
	_hundreds(f, true)
	assert_eq(BattleRanged.share(f.repo, f.state, f.enemy), 0, "foot against foot")
	f.battle.actions = {"att": {"kind": "attack"}, "def": {"kind": "hold"}}
	var d := _formed_on_lines(f)   # day D, attacking all along: on its line, no closing
	assert_false(Msg.is_blank(BattleDeployment.standing_off(f.repo, f.state, f.battle, f.a)))
	assert_eq(BattleDeployment.line_offset_m(f.repo, f.state, f.battle, f.a), Vector2i.ZERO, "on its saved place")
	_day(f)
	assert_eq(f.state.absolute_day(), d + 1)
	# clear and attacking: BOTH step (3000 - 100) / 2 = 1450 forward of their lines, 1520 -> 70,
	# where a battle with no stand-off deploys (test_legacy_battle_keeps_line_gap): fronts in contact
	assert_eq(_at(f, f.a), Vector2i(70, 0))
	assert_eq(_at(f, f.enemy), Vector2i(-70, 0), "the holder steps up to meet it in the middle")
	assert_gt(BattleGroups.engaged_counts(f.repo, f.state, f.battle, f.a).x, 0, "in contact the same day")
	# the battlefield stays where the lines stood: each saved place lies 1450 behind its unit
	assert_eq(BattleDeployment.line_offset_m(f.repo, f.state, f.battle, f.a), Vector2i(1450, 0))
	assert_eq(BattleDeployment.line_offset_m(f.repo, f.state, f.battle, f.enemy), Vector2i(-1450, 0))
	_day(f)
	assert_eq(_at(f, f.a), Vector2i(70, 0), "engaged: it holds the middle")
	assert_eq(_at(f, f.enemy), Vector2i(-70, 0))
	# a lull after a round was fought: nobody attacks, nobody falls back to its line
	f.battle.rounds = 1
	f.battle.actions = {"att": {"kind": "hold"}, "def": {"kind": "hold"}}
	assert_true(BattleGroups.translate(f.repo, f.state, f.battle, f.a, Vector2i(330, 0)))   # out of contact, as after a broken-off exchange
	assert_eq(BattleGroups.engaged_counts(f.repo, f.state, f.battle, f.a).x, 0)
	_day(f)
	assert_eq(_at(f, f.a), Vector2i(70, 0), "back to the middle, not to its line at 1520")

func test_a_ranged_holder_keeps_its_line_and_is_closed_on() -> void:
	var f := _fixture()
	_hundreds(f, false)
	assert_eq(BattleRanged.share(f.repo, f.state, f.enemy), 1000, "foot against archers")
	f.battle.actions = {"att": {"kind": "attack"}, "def": {"kind": "hold"}}
	_formed_on_lines(f)
	_day(f)
	# the attacker steps 1450 to the middle (70), then closes on the archers' line with what is
	# left of battle_deploy_step_m 2500: 1050 more, 70 - 1050
	assert_eq(_at(f, f.a), Vector2i(-980, 0))
	assert_eq(_at(f, f.enemy), Vector2i(-1520, 0), "archers never step up to a melee")

func test_holding_side_does_not_close() -> void:
	var f := _fixture()
	for code: String in [f.a, f.enemy]: Personnel.replace(f.repo, f.state, code, 100)
	f.battle.actions = {"att": {"kind": "hold"}, "def": {"kind": "hold"}}
	_formed_on_lines(f)
	for i in 4: _day(f)
	assert_eq(_at(f, f.a), Vector2i(1520, 0))
	assert_eq(_at(f, f.enemy), Vector2i(-1520, 0))

func test_newcomer_takes_the_line_end() -> void:
	var f := _fixture()
	var b := String(f.codes[1])
	f.battle.att = [f.a, b]
	f.battle["standoff"] = true
	f.battle["deployment_axis_deg"] = 0   # as deploy_day froze it when the lines met
	f.battle["formed_day"] = {f.a: 1, f.enemy: 1}
	f.state.regiments[f.a]["x_m"] = 1520
	f.state.regiments[f.a]["y_m"] = 0
	f.state.regiments[b]["x_m"] = 3000
	f.state.regiments[b]["y_m"] = 3000   # comes in from +y
	var solo: Dictionary = f.battle.duplicate(true)
	solo.att = [f.a]
	var before: Dictionary = BattleDeployment.deployment(f.repo, f.state, solo)
	var t: Dictionary = BattleDeployment.deployment(f.repo, f.state, f.battle)
	assert_eq(t[f.a], before[f.a], "a formed unit keeps its place")
	assert_eq(t[f.enemy], before[f.enemy])
	assert_eq(t[b].x, t[f.a].x, "on its side's line")
	assert_gt(t[b].y, t[f.a].y, "at the end nearer the way it came")

func test_formed_units_keep_places_once_the_newcomer_forms() -> void:
	var f := _fixture()
	var b := String(f.codes[1])
	f.battle.actions = {"att": {"kind": "hold"}, "def": {"kind": "hold"}}
	_formed_on_lines(f)
	var held := _at(f, f.a)
	f.battle.att.append(b)
	f.state.regiments[b]["x_m"] = 3000
	f.state.regiments[b]["y_m"] = 3000
	for i in 6: _day(f)
	assert_gt(_formed(f, b), 0, "the newcomer formed")
	assert_eq(_at(f, f.a), held, "a formed unit never shifts, before or after the newcomer forms")
	assert_eq(BattleDeployment.deployment(f.repo, f.state, f.battle)[f.a], held)
	assert_gt(_at(f, b).y, held.y, "the newcomer keeps its line end")


func test_withdrawing_battle_still_forms() -> void:
	var f := _fixture(300)
	f.state.foes[f.enemy]["disengaging"] = {"day": 1}
	_day(f)
	assert_true(BattleGroups.withdrawing(f.state, f.battle))
	assert_eq(_formed(f, f.a), f.state.absolute_day(), "held in place by the withdrawal: formed where it stands")
	assert_eq(_formed(f, f.enemy), f.state.absolute_day())


func test_clear_attacker_does_not_close_on_a_foe_standing_off() -> void:
	var f := _fixture()
	for code: String in [f.a, f.enemy]: Personnel.replace(f.repo, f.state, code, 100)
	f.battle.actions = {"att": {"kind": "attack"}, "def": {"kind": "hold"}}
	_formed_on_lines(f)
	f.battle.formed_day[f.a] = 0   # the attacker is clear
	f.battle.formed_day[f.enemy] = f.state.absolute_day() + 1   # its only foe still stands off
	_day(f)
	assert_eq(_at(f, f.a), Vector2i(1520, 0), "no closing on a unit out of the round")


func _archer(f: Dictionary) -> String:
	var all: Array = f.state.regiments.keys()
	all.sort()
	for code: String in all:
		if BattleRanged.share(f.repo, f.state, code) >= int(f.repo.bal("battle_context_arm_threshold_permille")) \
				and ArmySystem.fit_count(f.repo, f.state, code) > 0:
			return code
	return ""

func test_ranged_fire_skips_units_standing_off() -> void:
	var f := _fixture()
	f.repo.balance["battle_standoff_gap_m"] = 250   # fronts in reach, out of contact
	var archer := _archer(f)
	if archer == "":
		pending("no ranged regiment in the campaign")
		return
	f.state.regiments[archer]["x_m"] = 4000
	f.state.regiments[archer]["y_m"] = 0
	f.battle.att = [archer]
	f.battle.actions = {"att": {"kind": "hold"}, "def": {"kind": "hold"}}
	for i in 4: _day(f)
	var today: int = f.state.absolute_day()
	# the archer stands off; its foe is clear and attacks: no return fire
	f.battle.actions = {"att": {"kind": "hold"}, "def": {"kind": "attack"}}
	f.battle.formed_day = {archer: today, f.enemy: 0}
	assert_eq(int(BattleRanged.counts(f.repo, f.state, f.battle, archer).firing), 0, "a unit standing off does not shoot")
	# the archer is clear and attacks; its only foe stands off: no target
	f.battle.actions = {"att": {"kind": "attack"}, "def": {"kind": "hold"}}
	f.battle.formed_day = {archer: 0, f.enemy: today}
	assert_eq(int(BattleRanged.counts(f.repo, f.state, f.battle, archer).firing), 0, "a unit standing off is not shot at")
	f.battle.formed_day = {archer: 0, f.enemy: 0}
	assert_gt(int(BattleRanged.counts(f.repo, f.state, f.battle, archer).firing), 0, "control: both clear, it fires")


# --- merge ---

func test_merge_unions_formed_day() -> void:
	var survivor := {"att": ["a"], "def": ["e"], "rounds": 0, "standoff": true, "formed_day": {"a": 5}}
	var gone := {"att": ["b"], "def": ["f"], "rounds": 0, "standoff": true, "formed_day": {"f": 7}}
	BattleMerge.fold_standoff(survivor, gone, {})
	assert_eq(survivor.formed_day, {"a": 5, "f": 7})
	assert_true(survivor.standoff)

func test_merge_into_a_fought_battle_keeps_it_fighting() -> void:
	var survivor := {"att": ["a", "x"], "def": ["e"], "rounds": 2}
	var gone := {"att": ["x"], "def": ["f"], "rounds": 0, "standoff": true, "formed_day": {"x": 9}}
	BattleMerge.fold_standoff(survivor, gone, {"x": "att"})
	assert_eq(survivor.formed_day, {"x": 9, "a": 0, "e": 0}, "the fought battle's units count as formed; the newcomer keeps its day")
	assert_true(survivor.standoff)

func test_merge_of_two_legacy_battles_adds_nothing() -> void:
	var survivor := {"att": ["a"], "def": ["e"], "rounds": 2}
	BattleMerge.fold_standoff(survivor, {"att": ["b"], "def": ["f"], "rounds": 1}, {})
	assert_false(survivor.has("standoff"))
	assert_false(survivor.has("formed_day"))


# --- a field battle day by day through BattleSystem.settle_day (groups, deployment, rounds) ---

const Scenario := preload("res://tests/fixtures/battle_scenario.gd")
const Play := preload("res://tests/invasion_play.gd")

func test_field_battle_forms_stands_off_closes_then_fights() -> void:
	var repo := SuiteData.with_standoff(SuiteData.no_clearance(SuiteData.open_country(SuiteData.repo())))
	repo.balance["battle_group_size"] = 10000
	for row: Dictionary in repo.unit_footprints.values():
		row.radius_m = 1
		row.pitch_m = 4
	var state := Scenario.contact(repo, 10)
	state.town_seat.clear()
	var player := String(Play.land_regiments(repo, 400)[0])
	var at := Units.at_m(repo, state, player)
	for code: String in state.foes:
		Play.place(repo, state, code, at + Vector2i(102, 0), ArmySystem.ORDER_STANDBY)
	BattleContacts.detect_contacts(repo, state)
	var battle: Dictionary = state.battles[0]
	battle["actions"] = {"att": {"kind": "attack"}, "def": {"kind": "attack"}}
	for entry: Dictionary in state.regiments.values() + state.foes.values():
		entry["morale"] = 80
		entry["supplies"] = 10000
	var widest := 0
	var first_round := -1
	for i in 10:
		var rng := state.rng.to_dict()
		BattleSystem.settle_day(repo, state)
		if state.battles.is_empty(): break
		battle = state.battles[0]
		if int(battle.rounds) > 0:
			first_round = state.absolute_day()
			break
		assert_eq(state.rng.to_dict(), rng, "no round, no draw (day %d)" % state.absolute_day())
		widest = maxi(widest, absi(Units.at_m(repo, state, String(battle.att[0])).x
			- Units.at_m(repo, state, String(battle.def[0])).x))
		ArmyStores.eat_day(repo, state)
		state.day += 1
	assert_true(battle.get("standoff", false))
	assert_gt(widest, 3000, "the lines stood the stand-off gap apart")
	var formed := 0
	for code: String in battle.formed_day: formed = maxi(formed, int(battle.formed_day[code]))
	assert_gt(formed, 0)
	assert_eq(first_round, formed + 1, "the first round comes on the day the stand-off ends")


func test_attacking_archers_step_into_bow_range_and_never_close() -> void:
	# archers against archers fight at a distance — real bodies, so the stand-off lines' rows stagger and
	# the nearest pair stands beyond the 400 m reach.
	var f := _fixture(6000)
	f.repo.unit_footprints = SuiteData.repo().unit_footprints.duplicate(true)
	var archer := _archer(f)
	if archer == "":
		pending("no ranged regiment in the campaign")
		return
	f.state.regiments[archer]["x_m"] = 6000
	f.state.regiments[archer]["y_m"] = 0
	f.battle.att = [archer]
	for arm: String in f.repo.world_table("military", "unit_types"):
		f.state.army_roster[f.enemy][arm] = "0"
	f.state.army_roster[f.enemy].archers = "500"   # archers against archers
	Personnel.replace(f.repo, f.state, archer, 300)
	Personnel.replace(f.repo, f.state, f.enemy, 500)
	f.battle.actions = {"att": {"kind": "attack"}, "def": {"kind": "hold"}}
	f.state.regiments[archer]["supplies"] = 100000
	for i in 8: _day(f)
	assert_true(Msg.is_blank(BattleDeployment.standing_off(f.repo, f.state, f.battle, archer)), "clear of the stand-off")
	assert_gt(int(BattleRanged.counts(f.repo, f.state, f.battle, archer).firing), 0, "in bow range: it shoots")
	assert_gt(int(BattleRanged.counts(f.repo, f.state, f.battle, f.enemy).firing), 0, "the holder shoots back")
	assert_false(BattleRanged.touching(f.repo, f.battle, archer, f.state), "never closes to contact")
	var held := _at(f, archer)
	for i in 3: _day(f)
	assert_eq(_at(f, archer), held, "in range it holds its place")
