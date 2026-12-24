extends GutTest
## When horse charge (BattleCharge): on the day the lines close, again two days after each impact, in
## the front of a field battle only, and always from the cell they hold.
const SuiteData := preload("res://tests/suite_data.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")
const Drawn := preload("res://tests/fixtures/battle_drawn_up.gd")

const SEED := 9461


func _field(att: Array, def: Array, people := 50) -> Dictionary:
	return Drawn.draw_up(Drawn.field(SuiteData.repo(), SEED, att, def, people))


func _charging(f: Dictionary, code: String, foe := "") -> bool:
	return BattleCharge.charging(f.repo, f.state, f.battle, code, f.def[0] if foe == "" else foe)


func test_horse_charges_on_the_day_the_lines_close() -> void:
	var f := Drawn.field(SuiteData.with_standoff(SuiteData.repo()), SEED, ["cavalry"], ["infantry"])
	Drawn.fixed_losses(f.repo, 100)
	var waited := 0
	for i: int in 6:
		if f.battle.has("joined_day"):
			break
		assert_false(_charging(f, f.att[0]), "day %d: the lines stand apart" % i)
		waited += 1
		Drawn.next_day(f)
	assert_gt(waited, 1)
	assert_eq(int(f.battle.joined_day), f.state.absolute_day())
	assert_true(_charging(f, f.att[0]))
	var context := Drawn.context(f, f.def[0])
	assert_eq([context.kind, context.loss_permille], ["shock", 1250])
	assert_eq(Drawn.context(f, f.att[0]).kind, "melee", "the horse themselves take the common losses")
	assert_eq(Drawn.fight(f).contexts.def.kind, "shock")
	# 100 per mille x 1250 / 1000 = 125; 50 x 125 / 1000 = 6. The horse lose 50 x 100 / 1000 = 5.
	assert_eq(Personnel.count(f.state, f.def[0], "dead"), 6)
	assert_eq(Personnel.count(f.state, f.att[0], "dead"), 5)


func test_a_charge_needs_a_day_to_regroup() -> void:
	var f := _field(["cavalry"], ["infantry"])
	Drawn.fixed_losses(f.repo, 0)
	var first: int = f.state.absolute_day()
	assert_eq(int(f.battle.joined_day), first)
	var impacts: Array[int] = []
	for i: int in 6:
		var round := Drawn.fight(f)
		assert_false(round.is_empty(), "they fight every day")
		if round.contexts.def.kind == "shock":
			impacts.append(f.state.absolute_day() - first)
		assert_false(_charging(f, f.att[0]), "a round's impact is spent with it")
		Drawn.next_day(f)
	assert_eq(impacts, [0, 2, 4] as Array[int])


func test_a_day_of_holding_does_not_shorten_the_regrouping() -> void:
	var f := _field(["cavalry"], ["infantry"])
	Drawn.fixed_losses(f.repo, 0)
	assert_eq(Drawn.fight(f).contexts.def.kind, "shock")
	f.battle.actions.att.kind = "hold"
	assert_eq(Drawn.fight(f), {})
	f.battle.actions.att.kind = "attack"
	Drawn.next_day(f)
	assert_false(_charging(f, f.att[0]), "attacking again the next day is no charge")
	Drawn.next_day(f)
	assert_true(_charging(f, f.att[0]))


func test_horse_that_relieves_has_no_first_charge() -> void:
	var f := _field(["infantry", "infantry", "infantry", "cavalry"], ["infantry"])
	Drawn.fixed_losses(f.repo, 0)
	var horse: String = f.att[3]
	assert_eq(int(BattleLines.cell_of(f.battle, horse).line), BattleCells.SECOND)
	assert_false(_charging(f, horse), "the second line charges nobody")
	Drawn.fight(f)
	Regiment.edit_of(f.state, f.att[0]).morale = 0
	f.state.day += 1
	assert_eq(BattleBreak.settle(f.repo, f.state, f.battle), [f.att[0]] as Array[String])
	BattleDeployment.deploy_day(f.repo, f.state, f.battle)
	assert_eq(BattleLines.cell_of(f.battle, horse), {"line": BattleCells.FRONT, "file": 0}, "it takes the broken unit's cell")
	assert_true(BattleDeployment.formed(f.battle, horse), "one pitch is a day's step")
	assert_eq(Drawn.pair_of(f, horse).def, f.def[0])
	assert_false(_charging(f, horse), "it comes into the front with no ground to charge over")
	assert_eq(Drawn.context(f, f.def[0]).kind, "melee")
	Drawn.next_day(f)
	assert_true(_charging(f, horse))


func test_no_charge_in_a_storm() -> void:
	var f := _field(["cavalry"], ["infantry"])
	assert_true(_charging(f, f.att[0]))
	f.battle.town = String(f.repo.burgs.keys()[0])
	Drawn.stand(f.state, f.att[0], Units.at_m(f.repo, f.state, f.def[0]) + Vector2i(3050, 0))
	assert_eq(Drawn.pair_of(f, f.att[0]).kind, "storm", "they fight on foot at the walls")
	assert_false(_charging(f, f.att[0]))
	assert_eq(Drawn.context(f, f.def[0]).kind, "melee")


func test_a_unit_keeps_its_cell_through_a_charge() -> void:
	var f := _field(["cavalry"], ["infantry"])
	Drawn.fixed_losses(f.repo, 0)
	var cell := BattleLines.cell_of(f.battle, f.att[0]).duplicate()
	var at := Units.at_m(f.repo, f.state, f.att[0])
	assert_eq(at, BattleDeployment.cell_place(f.repo, f.state, f.battle, f.att[0]))
	var impacts := 0
	for i: int in 4:
		if Drawn.fight(f).contexts.def.kind == "shock":
			impacts += 1
		assert_eq(Units.at_m(f.repo, f.state, f.att[0]), at)
		Drawn.next_day(f)
		assert_eq(Units.at_m(f.repo, f.state, f.att[0]), at)
		assert_eq(BattleLines.cell_of(f.battle, f.att[0]), cell)
	assert_eq(impacts, 2)


func test_law_bars_the_charge_but_keeps_the_ordinary_attack() -> void:
	var f := _field(["cavalry"], ["infantry"])
	f.battle["parley"] = {"agreed": {"tactics": {"policy": "restrained"}}}
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, f.att[0]).kind, "attack")
	assert_false(_charging(f, f.att[0]))
	assert_eq(Drawn.context(f, f.def[0]).kind, "melee")


func test_horse_that_holds_or_is_captured_charges_nobody() -> void:
	var f := _field(["cavalry"], ["infantry"])
	f.battle.actions.def.kind = "attack"
	f.battle.actions.att.kind = "hold"
	assert_false(_charging(f, f.att[0]))
	assert_eq(Drawn.context(f, f.def[0]).kind, "melee")
	f.battle.actions.att.kind = "attack"
	assert_eq(Drawn.context(f, f.def[0]).kind, "shock")
	Regiment.edit_of(f.state, f.att[0]).tie_part().captured = true
	assert_eq(Drawn.context(f, f.def[0]), {}, "a captured unit is in no fight")


func test_a_unit_charges_when_half_of_its_people_ride() -> void:
	var f := _field(["cavalry"], ["infantry"])
	var row: Dictionary = f.state.army_roster[f.att[0]]
	row["cavalry"] = "25"
	row["infantry"] = "25"
	assert_eq(BattleCharge.mounted_share(f.repo, f.state, f.att[0]), 500)
	assert_true(_charging(f, f.att[0]))
	row["cavalry"] = "24"
	row["infantry"] = "26"
	assert_false(_charging(f, f.att[0]))


func test_a_charge_costs_only_the_block_it_strikes() -> void:
	var f := _field(["cavalry", "infantry"], ["infantry", "infantry"])
	Drawn.fixed_losses(f.repo, 100)
	assert_eq(Drawn.context(f, f.def[0]).kind, "shock")
	assert_eq(Drawn.context(f, f.def[1]).kind, "melee")
	Drawn.fight(f)
	assert_eq(Personnel.count(f.state, f.def[0], "dead"), 6)
	assert_eq(Personnel.count(f.state, f.def[1], "dead"), 5)


func test_no_food_for_the_attack_is_no_charge() -> void:
	var f := _field(["cavalry"], ["infantry"])
	f.state.day = 30   # whole monthly food has a positive bite on its final day
	assert_gt(BattleRounds.bite_of(f.repo, f.state, f.att[0]), 0)
	assert_true(_charging(f, f.att[0]))
	Regiment.edit_of(f.state, f.att[0]).supplies = 0
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, f.att[0]).reason, Msg.make("battle.reason.task_holds"))
	assert_false(_charging(f, f.att[0]))
	assert_eq(Drawn.fight(f), {})
	assert_false((f.state.regiments[f.att[0]].tie != null and f.state.regiments[f.att[0]].tie.holds("charge")), "nothing was spent")


func test_a_new_foe_or_a_new_battle_does_not_skip_the_regrouping() -> void:
	var f := _field(["cavalry"], ["infantry", "infantry"])
	Drawn.fixed_losses(f.repo, 0)
	assert_eq(Drawn.pairs(f)[0].def, f.def[0])
	Drawn.fight(f)
	var ready := int(f.state.regiments[f.att[0]].tie_read().charge.ready_day)
	assert_eq(ready, f.state.absolute_day() + 2)
	f.state.day += 1
	assert_false(_charging(f, f.att[0], f.def[1]), "changing the foe is no regrouping")
	f.battle.id = 9462
	f.battle.joined_day = f.state.absolute_day()
	f.battle.formed_day[f.att[0]] = f.state.absolute_day()
	assert_false(_charging(f, f.att[0]), "nor is another battle whose lines close the next day")
	f.state.day += 1
	assert_true(_charging(f, f.att[0]))


func test_a_flank_order_does_not_forget_the_regrouping() -> void:
	var f := _field(["cavalry"], ["infantry"])
	Drawn.fixed_losses(f.repo, 0)
	Drawn.fight(f)
	Drawn.order(f, "flank", f.att[0], "flank", f.def[0])
	Drawn.next_day(f)
	assert_false(_charging(f, f.att[0]))
	Drawn.next_day(f)
	assert_true(_charging(f, f.att[0]))


func test_the_regrouping_survives_the_save() -> void:
	var f := _field(["cavalry"], ["infantry"], 51)
	Drawn.fixed_losses(f.repo, 0)
	Drawn.fight(f)
	var saved: Dictionary = f.state.regiments[f.att[0]].tie_read().charge.duplicate()
	Personnel.move(f.repo, f.state, f.att[0], "fit", "dead", 1)
	assert_eq(f.state.regiments[f.att[0]].tie_read().charge, saved, "losses are no fresh charge")
	var twin := f.duplicate()
	twin.state = Drawn.roundtrip(f.state)
	twin.battle = twin.state.battles[0]
	for i: int in 2:
		for branch: Dictionary in [f, twin]:
			Drawn.next_day(branch)
			assert_eq(_charging(branch, f.att[0]), i == 1)
			Drawn.fight(branch)
	assert_eq(SaveLoad.state_hash(f.state), SaveLoad.state_hash(twin.state))


func test_a_failed_round_keeps_its_impact_through_json() -> void:
	var f := _field(["cavalry"], ["infantry"])
	Drawn.fixed_losses(f.repo, 100)
	var spoilt := Drawn.spoil(f.state, f.def[0])
	assert_eq(BattleSystem.step_battle(f.repo, f.state, Drawn.ID).status, "error")
	assert_eq(f.battle.pending_round.contexts.def.kind, "shock")
	assert_eq(f.battle.pending_round.charged, [f.att[0]])
	assert_eq(int(f.battle.pending_round.tier.unit_loss_permille[f.def[0]]), 125)
	assert_false((f.state.regiments[f.att[0]].tie != null and f.state.regiments[f.att[0]].tie.holds("charge")), "an impact nobody wrote down is not spent")
	var frozen := SaveLoad.state_hash(f.state)
	BattleContacts.prepare_day(f.repo, f.state)
	assert_eq(SaveLoad.state_hash(f.state), frozen)
	assert_eq(BattleSystem.step_battle(f.repo, f.state, Drawn.ID).status, "error")
	assert_eq(SaveLoad.state_hash(f.state), frozen)
	var restored := Drawn.roundtrip(f.state)
	for state: GameState in [f.state, restored]:
		Drawn.mend(state, spoilt)
		assert_eq(BattleSystem.step_battle(f.repo, state, Drawn.ID).status, "complete")
	assert_eq(SaveLoad.state_hash(f.state), SaveLoad.state_hash(restored))
	assert_eq(Personnel.count(f.state, f.def[0], "dead"), 6)
	assert_eq(int(f.state.regiments[f.att[0]].tie_read().charge.ready_day), f.state.absolute_day() + 2)
