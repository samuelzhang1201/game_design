extends GutTest
## Who shoots in a battle and what it costs (BattleRanged): the second line over its own front, a
## shooter outside a line at 400 m beyond its block, and a shooter attacked hand to hand.
const SuiteData := preload("res://tests/suite_data.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")
const Drawn := preload("res://tests/fixtures/battle_drawn_up.gd")
const BattleField := preload("res://tests/battle_field.gd")

const SEED := 9463


func _field(att: Array, def: Array, people := 50) -> Dictionary:
	return Drawn.draw_up(Drawn.field(SuiteData.repo(), SEED, att, def, people))


func _dead(f: Dictionary, code: String) -> int:
	return Personnel.count(f.state, code, "dead")


func _action(f: Dictionary, code: String) -> Dictionary:
	return BattleRounds.unit_action(f.repo, f.state, f.battle, code)


func _fires(f: Dictionary, code: String) -> bool:
	return BattleRanged.fires(f.repo, f.state, f.battle, code)


func test_second_line_archers_shoot_the_front_opposite() -> void:
	var f := _field(["infantry", "archers"], ["infantry"])
	var front: String = f.att[0]
	var bows: String = f.att[1]
	assert_eq(BattleLines.cell_of(f.battle, bows), {"line": BattleCells.SECOND, "file": 0}, "over the heads of their own front")
	var pair := Drawn.pair_of(f, bows)
	assert_eq([pair.att, pair.def, pair.att_shots], [front, f.def[0], [bows]])
	assert_true(_fires(f, bows))
	var powers := BattleEngagement.powers(f.repo, f.state, f.battle, pair)
	assert_gt(int(powers[bows]), 0)
	Drawn.fixed_losses(f.repo, 100)
	var round := Drawn.fight(f)
	@warning_ignore("integer_division")
	assert_eq(int(round.att_power), int(powers[front]) + int(powers[bows]) * 500 / 1000, "shots count half")
	# 100 per mille of 50 = 5 on each block; nobody reaches the archers.
	assert_eq([_dead(f, f.def[0]), _dead(f, front), _dead(f, bows)], [5, 5, 0])


func test_no_shot_before_the_lines_close() -> void:
	var f := Drawn.field(SuiteData.with_standoff(SuiteData.repo()), SEED, ["infantry", "archers"], ["infantry"])
	Drawn.fixed_losses(f.repo, 100)
	var quiet := 0
	for i: int in 6:
		if f.battle.ground.joined_day >= 0:
			break
		assert_false(_fires(f, f.att[1]), "day %d: the lines stand 3000 m apart" % i)
		assert_eq(Drawn.pairs(f), [] as Array[Dictionary])
		assert_eq(Drawn.fight(f), {})
		quiet += 1
		Drawn.next_day(f)
	assert_gt(quiet, 1, "the day of contact and the stand-off")
	assert_eq(_dead(f, f.def[0]), 0)
	assert_eq(int(f.battle.ground.joined_day), f.state.absolute_day())
	assert_true(_fires(f, f.att[1]))
	assert_eq(Drawn.fight(f).pairs[0].att_shots, [f.att[1]])


func test_the_day_of_contact_draws_archers_up_behind_their_front() -> void:
	var f := Drawn.field(SuiteData.repo(), SEED, ["infantry", "archers"], ["infantry"])
	BattleContacts.prepare_day(f.repo, f.state)
	assert_true(_fires(f, f.att[1]), "with no stand-off they form and shoot the same day")
	assert_eq(_action(f, f.att[1]).kind, "attack", "deployment never forces them hand to hand")


func test_a_gun_fires_through_the_lane() -> void:
	var f := _field(["infantry", "artillery"], ["infantry"])
	assert_true(BattleRanged.flat(f.repo, f.state, f.att[1]))
	assert_eq(BattleLines.cell_of(f.battle, f.att[1]), {"line": BattleCells.SECOND, "file": 0})
	assert_eq(Drawn.pair_of(f, f.att[1]).get("att_shots", []), [f.att[1]], "past the block that stands before it")
	assert_true(_fires(f, f.att[1]))


func test_a_friend_walking_through_the_lane_blocks_the_gun() -> void:
	for arm: String in ["artillery", "archers"]:
		var f := _field(["infantry", arm], ["infantry"])
		var shooter: String = f.att[1]
		var comer := _comes_up(f, 8000)
		assert_eq(int(BattleLines.cell_of(f.battle, comer).file), -1, "the file beside the shooter's")
		assert_false(BattleDeployment.formed(f.battle, comer))
		assert_eq(_fires(f, shooter), arm == "archers", "arrows arc over a walking friend, a cannon ball does not: " + arm)
		if arm == "archers":
			continue
		var pair := Drawn.pair_of(f, f.def[0])
		assert_eq(pair.att_shots, [])
		var front := int(BattleEngagement.powers(f.repo, f.state, f.battle, pair)[f.att[0]])
		assert_eq(int(Drawn.fight(f).att_power), front, "a blocked gun adds nothing")
		for i: int in 4:
			if BattleDeployment.formed(f.battle, comer):
				break
			Drawn.next_day(f)
		assert_true(BattleDeployment.formed(f.battle, comer))
		assert_true(_fires(f, shooter), "the lane is open again once he stands in his cell")


func test_a_friend_walking_two_files_away_leaves_the_lane_open() -> void:
	var f := _field(["infantry", "infantry", "infantry", "archers", "archers", "artillery"], ["infantry"])
	var gun: String = f.att[5]
	assert_eq(BattleLines.cell_of(f.battle, gun), {"line": BattleCells.SECOND, "file": 1})
	f.battle.ground.formed_day.erase(f.att[1])
	assert_eq(BattleLines.cell_of(f.battle, f.att[1]), {"line": BattleCells.FRONT, "file": -1})
	assert_true(_fires(f, gun))
	f.battle.ground.formed_day.erase(f.att[0])
	assert_false(_fires(f, gun), "the middle file is beside it")


## A foot unit of the crown's joins the attackers from `off_m` behind them: its code.
func _comes_up(f: Dictionary, off_m: int) -> String:
	var others: Array = f.state.regiments.keys().filter(func(code: String) -> bool:
		return not code in f.att and not ArmyRoute.is_naval(f.repo, f.state, code))
	others.sort()
	var code := String(others[0])
	Drawn.set_arm(f.repo, f.state, code, "infantry", 50)
	Drawn.stand(f.state, code, Drawn.PLACE + Vector2i(off_m, 0))
	var drawn := Regiment.edit_of(f.state, code)
	drawn.supplies = 100000
	drawn.morale = 100
	drawn.stance = "hold"
	assert_true(BattleContacts.join(f.repo, f.state, Drawn.ID, code, "att"))
	return code


func test_archers_against_archers_end() -> void:
	var repo := SuiteData.repo()
	SuiteData.with_standoff(repo)
	var scene := BattleField.meet(repo, 7, 1, 1)
	var state: GameState = scene.state
	for code: String in scene.ours + scene.theirs:
		Drawn.set_arm(repo, state, code, "archers", 800)
	var out := BattleField.play(repo, scene)
	assert_gte(int(out.contact), 0, "they meet")
	assert_gte(int(out.joined), int(out.contact))
	assert_gte(int(out.end), 0, "and the battle ends")
	assert_lte(int(out.end) - int(out.contact), 8)
	assert_gt(int(out.ours_lost), 0)
	assert_gt(int(out.theirs_lost), 0)


func test_archers_attacked_hand_to_hand_defend() -> void:
	var f := _field(["archers"], ["infantry"])
	f.battle.conduct.actions.def.kind = "attack"
	Drawn.fixed_losses(f.repo, 100)
	var action := _action(f, f.att[0])
	assert_eq([action.kind, action.get("close_defence", false)], ["hold", true], "whatever their side's order")
	assert_false(_fires(f, f.att[0]))
	var strength := BattleRounds.unit_strength(f.repo, f.state, f.att[0], Callable(), true, [f.def[0]])
	assert_true(strength.factors.any(func(row: Dictionary) -> bool: return row.source == "stance:defence"))
	assert_gt(int(strength.power), 0, "they still fight for their lives")
	assert_eq(Drawn.context(f, f.att[0]).kind, "melee")
	Drawn.fight(f)
	assert_eq(_dead(f, f.att[0]), 5, "50 fit * 100 / 1000, at the full rate of hand to hand")


func test_an_order_against_another_foe_does_not_forbid_self_defence() -> void:
	var f := _field(["archers"], ["infantry", "infantry"])
	Drawn.order(f, "far-target", f.att[0], "advance", f.def[1])
	assert_eq(_action(f, f.att[0]).kind, "attack")
	f.battle.conduct.actions.def.kind = "attack"
	assert_eq(_action(f, f.att[0]).kind, "hold")
	assert_false(_fires(f, f.att[0]))


func test_a_withdrawing_shooter_never_fires() -> void:
	var f := _field(["infantry", "archers"], ["infantry"])
	assert_true(_fires(f, f.att[1]))
	Regiment.edit_of(f.state, f.att[1]).tie.battle_retreat = true
	assert_false(_fires(f, f.att[1]))
	assert_false(f.att[1] in Drawn.pair_of(f, f.att[0]).att_shots)


func test_terms_forbid_fire() -> void:
	var f := _field(["infantry", "archers"], ["infantry"])
	f.battle.talk.parley = {"agreed": {"ceasefire": {"policy": "protect"}}}
	assert_eq(Drawn.pairs(f), [] as Array[Dictionary])
	assert_false(_fires(f, f.att[1]))
	f = _field(["archers"], ["infantry"])
	f.battle.conduct.actions.def.kind = "retreat"
	assert_eq(Drawn.pair_of(f, f.att[0]).kind, "pursuit", "archers shoot at the foe who leaves")
	f.battle.talk.parley = {"agreed": {"safe_withdrawal": {"policy": "protect"}}}
	assert_eq(Drawn.pairs(f), [] as Array[Dictionary])


func test_a_captured_foe_is_shot_by_nobody() -> void:
	var f := _field(["archers"], ["infantry"])
	assert_true(_fires(f, f.att[0]))
	Regiment.edit_of(f.state, f.def[0]).tie.captured = true
	assert_false(_fires(f, f.att[0]))


func test_an_uncommitted_reserve_cannot_fire() -> void:
	var f := _field(["infantry", "archers"], ["infantry"])
	f.battle.ground.reserves = {f.att[1]: {"reason": "Held until ordered forward"}}
	assert_false(_fires(f, f.att[1]))
	assert_eq(Drawn.pair_of(f, f.att[0]).att_shots, [])


func test_a_second_line_of_foot_neither_strikes_nor_is_struck() -> void:
	var f := _field(["infantry", "infantry", "infantry", "infantry"], ["infantry"])
	Drawn.fixed_losses(f.repo, 100)
	var waiting: String = f.att[3]
	assert_eq(int(BattleLines.cell_of(f.battle, waiting).line), BattleCells.SECOND)
	assert_eq(Drawn.pair_of(f, waiting), {})
	var round := Drawn.fight(f)
	assert_false(waiting in round.att)
	assert_eq(_dead(f, waiting), 0)
	assert_eq(f.state.regiments[waiting].morale, 100)
	assert_eq(_dead(f, f.att[0]), 5)


## Two fronts of archers: the attackers shoot, the holders shoot back.
func test_holding_archers_return_fire_on_an_attacking_foe() -> void:
	var f := _field(["archers"], ["archers"])
	Drawn.fixed_losses(f.repo, 100)
	assert_eq(_action(f, f.def[0]).kind, "hold")
	assert_true(_fires(f, f.def[0]))
	assert_eq(Drawn.context(f, f.att[0]).kind, "ranged")
	assert_eq(int(Drawn.context(f, f.att[0]).loss_permille), 800)
	f.battle.conduct.actions.att.kind = "hold"
	assert_false(_fires(f, f.def[0]), "two holders never shoot each other")
	f.battle.conduct.actions.att.kind = "attack"
	Drawn.fight(f)
	# 100 * 800 / 1000 = 80 per mille of 50 = 4 on either side.
	assert_eq([_dead(f, f.att[0]), _dead(f, f.def[0])], [4, 4])


func test_a_unit_shoots_when_half_of_its_people_do() -> void:
	var f := _field(["infantry", "archers"], ["infantry"])
	var row: Dictionary = f.state.army_roster[f.att[1]]
	row["archers"] = "25"
	row["infantry"] = "25"
	assert_eq(BattleRanged.share(f.repo, f.state, f.att[1]), 500)
	assert_true(BattleLines.is_shooter(f.repo, f.state, f.att[1]))
	assert_true(_fires(f, f.att[1]))
	row["archers"] = "24"
	row["infantry"] = "26"
	assert_eq(BattleRanged.share(f.repo, f.state, f.att[1]), 480)
	assert_false(BattleLines.is_shooter(f.repo, f.state, f.att[1]))
	assert_false(_fires(f, f.att[1]))


## From centre to centre: a cell of 3000 m and 400 m of bowshot, or 100 m of contact.
func test_outside_a_line_a_shooter_reaches_400_m_past_its_block() -> void:
	for row: Array in [["archers", 3400], ["infantry", 3100]]:
		var f := _field([row[0]], ["infantry"])
		assert_eq(BattleEngagement.reach_m(f.repo, f.state, f.att[0]), row[1])
		f.battle.conduct.actions.def.kind = "retreat"
		var foe := Units.at_m(f.repo, f.state, f.def[0])
		Drawn.stand(f.state, f.att[0], foe + Vector2i(row[1], 0))
		assert_eq(Drawn.pair_of(f, f.def[0]).get("att", ""), f.att[0], "%s at %d m" % row)
		Drawn.stand(f.state, f.att[0], foe + Vector2i(int(row[1]) + 1, 0))
		assert_eq(Drawn.pairs(f), [] as Array[Dictionary], "%s a metre farther" % row[0])


func test_a_failed_round_keeps_its_shots_and_casualties_through_json() -> void:
	var f := _field(["infantry", "archers"], ["infantry"])
	Drawn.fixed_losses(f.repo, 80)
	var spoilt := Drawn.spoil(f.state, f.def[0])
	assert_eq(BattleSystem.step_battle(f.repo, f.state, Drawn.ID).status, "error")
	assert_eq(int(f.battle.pending_round.tier.unit_loss_permille[f.def[0]]), 80)
	assert_eq(int(f.battle.pending_round.tier.unit_loss_permille[f.att[1]]), 0)
	assert_eq(f.battle.pending_round.pairs[0].att_shots, [f.att[1]])
	var frozen := SaveLoad.state_hash(f.state)
	BattleContacts.prepare_day(f.repo, f.state)
	assert_eq(SaveLoad.state_hash(f.state), frozen, "the day waits for the round")
	assert_eq(BattleSystem.step_battle(f.repo, f.state, Drawn.ID).status, "error")
	assert_eq(SaveLoad.state_hash(f.state), frozen)
	var restored := Drawn.roundtrip(f.state)
	for state: GameState in [f.state, restored]:
		Drawn.mend(state, spoilt)
		assert_eq(BattleSystem.step_battle(f.repo, state, Drawn.ID).status, "complete")
		assert_eq(Personnel.count(state, f.def[0], "dead"), 4, "50 * 80 / 1000")
		var settled := SaveLoad.state_hash(state)
		assert_eq(BattleSystem.step_battle(f.repo, state, Drawn.ID).status, "complete")
		assert_eq(SaveLoad.state_hash(state), settled, "the same day costs nothing twice")
	assert_eq(SaveLoad.state_hash(f.state), SaveLoad.state_hash(restored))


## A save made in the middle of a round, from before the cells: the round is written as it was
## planned, and only then is the battle laid out anew.
func test_an_old_saves_pending_round_finishes_before_the_battle_is_laid_out() -> void:
	var f := _field(["archers"], ["infantry"])
	Drawn.fixed_losses(f.repo, 100)
	var spoilt := Drawn.spoil(f.state, f.def[0])
	assert_eq(BattleSystem.step_battle(f.repo, f.state, Drawn.ID).status, "error")
	f.battle.ground.cells = {}
	f.battle.ground.cells_version = 0
	f.battle.ground.joined_day = -1
	f.battle.flight.brought = {}
	f.battle.pending_round.erase("pairs")
	var frozen := SaveLoad.state_hash(f.state)
	assert_eq(MilitaryReorganization.reconcile(f.repo, f.state).status, Progress.RUNNING)
	assert_eq(SaveLoad.state_hash(f.state), frozen)
	var restored := Drawn.roundtrip(f.state)
	for state: GameState in [f.state, restored]:
		Drawn.mend(state, spoilt)
		assert_eq(BattleSystem.step_battle(f.repo, state, Drawn.ID).status, "complete")
		assert_eq(Personnel.count(state, f.def[0], "dead"), 4, "100 * 800 / 1000 = 80 per mille of 50, as it was planned")
		assert_eq(MilitaryReorganization.reconcile(f.repo, state).status, Progress.COMPLETE)
		assert_eq(int(state.battles[0].ground.cells_version), 1)
		assert_eq((state.battles[0].ground.cells as Dictionary).size(), 2)
		var settled := SaveLoad.state_hash(state)
		assert_eq(BattleSystem.step_battle(f.repo, state, Drawn.ID).status, "complete")
		assert_eq(SaveLoad.state_hash(state), settled)
	assert_eq(SaveLoad.state_hash(f.state), SaveLoad.state_hash(restored))


## One unit's order to advance sets only its own fight going: two holders face to face keep the peace.
func test_an_advance_elsewhere_does_not_set_two_holders_on_each_other() -> void:
	var f := _field(["infantry", "infantry"], ["infantry", "infantry"], 100)
	f.battle.conduct.actions.att.kind = "hold"
	assert_eq(Drawn.pairs(f), [] as Array[Dictionary])
	Drawn.order(f, "advance", f.att[1], "advance", f.def[1])
	Drawn.fixed_losses(f.repo, 100)
	var pairs := Drawn.pairs(f)
	assert_eq(pairs.map(func(p: Dictionary) -> Array: return [p.att, p.def]), [[f.att[1], f.def[1]]])
	Drawn.fight(f)
	for code: String in [f.att[0], f.def[0]]:
		assert_eq(ArmySystem.fit_count(f.repo, f.state, code), 100)
		assert_eq(Units.record(f.state, code).morale, 100)
	for code: String in [f.att[1], f.def[1]]:
		assert_eq(_dead(f, code), 10)
	var twin := Drawn.roundtrip(f.state)
	var held := SaveLoad.state_hash(twin)
	assert_eq(BattleSystem.step_battle(f.repo, twin, Drawn.ID).status, "complete")
	assert_eq(SaveLoad.state_hash(twin), held, "a retry of the same day is inert")
