extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Rows := preload("res://tests/view_rows.gd")
## Formations are retired in ordinary play — no order is
## accepted, no saved deployment adds a combat factor, old records still load.

func test_foes_far_off_on_either_side_do_not_flank() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.summoned(repo, SuiteData.campaign(repo, 97))
	var ours := state.regiments.keys()
	ours.sort()
	var foes := state.foes.keys()
	foes.sort()
	var code := String(ours[0])
	Regiment.edit_of(state, code).x_m = 1000
	Regiment.edit_of(state, code).y_m = 0
	Regiment.edit_of(state, foes[0]).x_m = 0
	Regiment.edit_of(state, foes[0]).y_m = 0
	Regiment.edit_of(state, foes[1]).x_m = 2000
	Regiment.edit_of(state, foes[1]).y_m = 0
	var battle := Battle.from_dict({"att": [code], "def": [foes[0], foes[1]], "place_x_m": 0, "place_y_m": 0, "town": "", "actions": {}})
	BattleDeployment.lay_out(repo, state, battle)
	assert_false(BattleFormation.context(repo, state, battle, "att")["flanked"], "nobody has closed yet")

func _unit_fixture() -> Dictionary:
	var repo := SuiteData.repo()
	var state := SuiteData.summoned(repo, SuiteData.campaign(repo, 981))
	var codes := state.regiments.keys()
	codes.sort()
	var battle := Battle.from_dict({"id": 981, "att": [codes[0], codes[1]], "def": [state.foes.keys()[0]],
		"place_x_m": 0, "place_y_m": 0, "town": ""})
	state.battles.assign([battle])
	BattleFormation.ensure(battle)
	return {"repo": repo, "state": state, "battle": battle, "a": String(codes[0]), "b": String(codes[1])}

func test_every_formation_order_is_refused_without_mutation() -> void:
	var f := _unit_fixture()
	var at := MapCoords.pack_to_metres(f.repo, ArmyRoute.position_of(f.repo, f.state, Units.row(f.repo, f.a, f.state)))
	f.state.king_state.x_m = at.x
	f.state.king_state.y_m = at.y
	f.state.metrics["treasury"] = 10000.0
	var before := SaveLoad.state_hash(f.state)
	var actions := ActionSystem.new(f.repo)
	for formation: String in f.repo.battle_formations:
		var req := ActionRequest.make("BATTLE_FORMATION", {"regiment": f.a, "battle_id": 981, "formation": formation})
		assert_eq(actions.validate(req, f.state), Msg.make(BattleFormation.RETIRED), formation)
		assert_eq(BattleFormation.refusal(f.repo, f.state, 981, "att", formation, f.a), Msg.make(BattleFormation.RETIRED))
	assert_eq(SaveLoad.state_hash(f.state), before)
	assert_eq(BattleFormation.refusal(f.repo, f.state, 12345, "att", "line"), Msg.make("order.refused.formation_army_left"),
		"a missing battlefield keeps its own reason")


func test_an_old_formation_courier_lapses_on_arrival() -> void:
	var f := _unit_fixture()
	var before := [f.battle.att.formation.to_dict(), f.battle.def.formation.to_dict()]
	var courier := Courier.new(7, "", f.a)
	var order := CourierOrder.of_row({"action_code": "BATTLE_FORMATION", "battle_id": 981, "formation": "line"})
	var result := CourierSystem.deliver_one(f.repo, f.state, courier, order)
	assert_eq(result.type, "lapsed")
	assert_eq(result.said, Msg.make(BattleFormation.RETIRED))
	assert_eq([f.battle.att.formation.to_dict(), f.battle.def.formation.to_dict()], before)


func test_saved_deployments_add_no_combat_factor_and_round_trip() -> void:
	var f := _unit_fixture()
	f.battle.att.formation = null
	f.battle.def.formation = null
	var plain := BattleRounds.unit_strength(f.repo, f.state, f.a, Callable(), false)
	BattleFormation.ensure(f.battle)
	f.battle.att.formation.current = "wedge"
	f.battle.att.formation.target = "line"
	f.battle.att.formation.disorder_until = f.state.absolute_day() + 10
	f.battle.conduct.unit_formations[f.a] = f.battle.att.formation.clone() as Battle.Formation
	f.battle.conduct.unit_formations[f.a].current = "line"
	for attacking: bool in [false, true]:
		var strength := BattleRounds.unit_strength(f.repo, f.state, f.a, Callable(), attacking)
		assert_false(strength.factors.any(func(factor: Dictionary) -> bool:
			return String(factor.source).begins_with("formation:")), "no formation factor")
	assert_eq(BattleRounds.unit_strength(f.repo, f.state, f.a, Callable(), false), plain,
		"an old saved line and its disorder change nothing")
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(f.state.to_dict())))
	assert_eq(Rows.of(restored.battles[0].conduct.unit_formations), Rows.of(f.battle.conduct.unit_formations), "old records load unchanged")
	BattleSystem.finish_day(f.repo, f.state)
	assert_eq(f.battle.att.formation.current, "wedge", "nothing advances a retired deployment")
