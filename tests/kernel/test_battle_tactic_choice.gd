extends GutTest
## Tactics in a battle: the king chooses once, in the stand-off, and each choice counts in the fights
## that follow; nobody is told what the foe chose; nothing changes a tactic afterwards.
const SuiteData := preload("res://tests/suite_data.gd")
const Rows := preload("res://tests/view_rows.gd")
const Drawn := preload("res://tests/fixtures/battle_drawn_up.gd")

const SEED := 9471


## The first day both lines stand, before they close, with the king beside the field.
func _field(att: Array, def: Array, king_there := true) -> Dictionary:
	var f := Drawn.field(SuiteData.with_standoff(SuiteData.repo()), SEED, att, def)
	for day: int in 4:
		if BattleTacticChoice.due(f.repo, f.state, f.battle):
			break
		Drawn.next_day(f)
	var men: Array = f.state.characters.keys()
	men.sort()
	f.battle.att.commander = men[0]
	var away := Vector2i.ZERO if king_there else Vector2i(400000, 0)
	f.state.king_state.x_m = Drawn.PLACE.x + away.x
	f.state.king_state.y_m = Drawn.PLACE.y + away.y
	return f


func _offer(f: Dictionary) -> Progress:
	return BattleTacticChoice.offer(f.repo, f.state, Drawn.ID)


func _choose(f: Dictionary, choice: String) -> DecisionReply:
	return BattleTacticChoice.choose(f.repo, f.state, String(_offer(f).decision["token"]), choice)


## The lines closed, with these tactics: code -> tactic.
func _joined(att: Array, def: Array, tactics: Array) -> Dictionary:
	var f := _field(att, def, false)
	f.battle.conduct.tactics = {}
	for i: int in tactics.size():
		f.battle.conduct.tactics[(f.att + f.def)[i]] = tactics[i]
	for day: int in 3:
		if f.battle.ground.joined_day >= 0:
			return f
		Drawn.next_day(f)
	return f


func test_the_king_chooses_once_and_his_choice_stands() -> void:
	var f := _field(["infantry", "cavalry"], ["infantry"])
	var offer := _offer(f)
	assert_eq(offer.status, "blocked", "the day stops for him")
	assert_eq(_offer(f).decision, offer.decision, "asked again, the same question")
	assert_eq(_choose(f, "%s=turtle,%s=charge" % [f.att[0], f.att[1]]).status, "accepted")
	assert_eq(BattleTacticUse.of(f.battle, f.att[0]), "turtle")
	assert_eq(BattleTacticUse.of(f.battle, f.att[1]), "charge")
	assert_ne(BattleTacticUse.of(f.battle, f.def[0]), "", "the foe's commander has chosen too")
	var chosen: Dictionary = f.battle.conduct.tactics.duplicate()
	for day: int in 3:
		assert_eq(_offer(f).status, "none", "never asked again")
		Drawn.next_day(f)
	assert_eq(f.battle.conduct.tactics, chosen)


func test_a_refused_choice_says_why_and_changes_nothing() -> void:
	var f := _field(["infantry", "cavalry"], ["infantry", "infantry", "infantry"])
	for wrong: String in ["%s=charge" % f.att[0], "%s=turtle" % f.def[0]]:
		var out := _choose(f, wrong)
		assert_eq(out.status, "invalid", wrong)
		assert_false(Msg.is_blank(out.error))
	assert_false(f.battle.conduct.tactics.has(f.att[0]))
	assert_eq(_choose(f, BattleTacticChoice.AS_PICKED).status, "accepted", "and he may still choose")


func test_without_the_king_the_commanders_choose_and_no_day_stops() -> void:
	var f := _field(["infantry", "archers", "artillery"], ["cavalry"], false)
	assert_eq(_offer(f).status, "none")
	for code: String in [f.att[0], f.att[1], f.def[0]]:
		assert_eq(f.repo.battle_tactics[BattleTacticUse.of(f.battle, code)].arm, BattleTacticUse.arm_of(f.repo, f.state, code))
	assert_false(f.battle.conduct.tactics.has(f.att[2]), "guns have none")
	assert_null(f.battle.conduct.hint, "nobody is there to hear it")


func test_the_king_is_never_told_the_foes_tactic() -> void:
	var f := _field(["infantry"], ["cavalry"])
	var decision: Dictionary = _offer(f).decision
	var truth := BattleTacticUse.of(f.battle, f.def[0])
	f.battle.conduct.hint = null
	var told := JSON.stringify([decision, (BattlePresentation.decision(f.repo, f.state, decision) as DecisionView.Tactics).units.map(
		func(unit: DecisionView.TacticUnit) -> Array: return [unit.code, unit.pick])])
	assert_false(truth in told, told)
	assert_false(f.def[0] in told, told)


func test_the_choice_survives_a_save() -> void:
	var f := _field(["infantry", "cavalry"], ["cavalry"])
	_offer(f)
	assert_not_null(f.battle.conduct.hint)
	var back := Drawn.roundtrip(f.state)
	assert_eq(back.to_dict(), f.state.to_dict())
	var asked := BattleTacticChoice.offer(f.repo, back, Drawn.ID)
	assert_eq(asked.decision, _offer(f).decision, "the same question, with no new draw for the hint")
	assert_eq(Rows.of(back.battles[0].conduct.hint), Rows.of(f.battle.conduct.hint))


func test_a_battle_begun_before_tactics_is_fought_without_them() -> void:
	var f := _joined(["infantry"], ["infantry"], [])
	f.battle.conduct.tactics = null
	assert_eq(_offer(f).status, "none")
	assert_false(f.battle.conduct.tactics != null)
	assert_false(Drawn.fight(f).is_empty())


func test_a_unit_that_joins_later_fights_by_its_own_commanders_tactic() -> void:
	var f := _joined(["infantry", "cavalry"], ["infantry"], ["turtle"])
	f.battle.conduct.tactics.erase(f.att[1])
	assert_eq(_offer(f).status, "none", "the king is not asked again")
	assert_ne(BattleTacticUse.of(f.battle, f.att[1]), "")
	assert_eq(BattleTacticUse.of(f.battle, f.att[0]), "turtle", "the first keeps his")


func test_tactics_decide_a_fight_of_even_units() -> void:
	var good := Drawn.fight(_joined(["cavalry"], ["archers"], ["charge", "volley"]))
	var bad := Drawn.fight(_joined(["cavalry"], ["archers"], ["charge", "shoot_at_will"]))
	assert_gt(int(good["pairs"][0]["odds"]), int(bad["pairs"][0]["odds"]), "archers drawn up to volley are ridden down")
	var turtle := Drawn.fight(_joined(["infantry"], ["infantry"], ["advance", "turtle"]))
	var open := Drawn.fight(_joined(["infantry"], ["infantry"], ["advance", "advance"]))
	assert_lt(int(turtle["pairs"][0]["odds"]), int(open["pairs"][0]["odds"]))


func test_when_nobody_would_attack_the_side_that_came_to_does() -> void:
	var f := _joined(["infantry"], ["infantry"], ["turtle", "guard_flanks"])
	assert_true(f.battle.ground.joined_day >= 0, "the lines close")
	assert_false(Drawn.fight(f).is_empty(), "and fight")


func test_two_units_that_would_both_hold_fight_while_others_attack() -> void:
	var f := _joined(["infantry", "cavalry"], ["infantry", "infantry"], ["guard_flanks", "charge", "guard_flanks", "turtle"])
	assert_eq(BattleLines.opposite(f.battle, f.att[0]), f.def[0])
	var pair := Drawn.pair_of(f, f.att[0])
	assert_not_null(pair, "the horse attack beside them, and they fight too")
	if pair == null:
		return
	assert_eq([pair.att, pair.def], [f.att[0], f.def[0]])
	for code: String in [f.att[0], f.def[0]]:
		assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, code).kind, "hold", "each keeps to its tactic")


func test_a_unit_kept_in_reserve_brings_on_no_fight() -> void:
	var f := _joined(["infantry", "cavalry"], ["infantry", "infantry"], ["guard_flanks", "charge", "guard_flanks", "turtle"])
	f.battle.ground.reserves[f.att[0]] = {"since_day": f.state.absolute_day(), "reason": Msg.make("battle.reason.keep_distance")}
	assert_null(Drawn.pair_of(f, f.att[0]))


func test_horse_of_the_second_line_ride_at_an_open_flank() -> void:
	var foot := ["infantry", "infantry", "infantry", "cavalry"]
	var f := _joined(foot, ["infantry"], ["advance", "advance", "advance", "strike_flank", "turtle"])
	assert_eq(BattleLines.cell_of(f.battle, f.att[3])["line"], BattleCells.SECOND)
	assert_has(Drawn.pair_of(f, f.def[0])["att_flank"], f.att[3], "it leaves its cell and strikes")
	var closed := _joined(foot, ["infantry", "infantry", "infantry"], ["advance", "advance", "advance", "charge", "turtle", "turtle", "turtle"])
	assert_null(Drawn.pair_of(closed, closed.att[3]), "a charge goes at the front, from the front")


func test_no_order_changes_a_tactic_but_the_unit_may_still_leave() -> void:
	var f := _joined(["infantry"], ["infantry"], ["turtle", "advance"])
	var order := BattleOrder.Request.new("w", Drawn.ID, "att", "attack", 0, {"regiment": f.att[0]})
	assert_false(Msg.is_ok(BattleOrders.refusal(f.repo, f.state, order)))
	order.kind = "retreat"
	assert_true(Msg.is_ok(BattleOrders.refusal(f.repo, f.state, order)))
	var task := {"id": "t", "unit": f.att[0], "battle_id": Drawn.ID, "task": "charge"}
	assert_false(Msg.is_ok(BattleTaskSystem.refusal_of(f.repo, f.state, task)))
	assert_true(Msg.is_ok(BattleTaskSystem.refusal_of(f.repo, f.state, task.merged({"task": "retreat"}, true))))


func test_the_record_names_each_units_tactic_and_the_hint() -> void:
	var f := _field(["infantry"], ["cavalry"])
	_choose(f, "%s=turtle" % f.att[0])
	for side: String in Battle.SIDES:
		for code: String in f.battle.side(side).units:
			BattleReport.enroll(f.state, f.battle, code, side)
	var record := BattleReport.snapshot(f.repo, f.state, Drawn.ID)
	assert_eq(Rows.of(record.hint), Rows.of(f.battle.conduct.hint))
	for unit in record.participants:
		assert_eq(unit.tactic, f.battle.conduct.tactics[unit.code])
	var realm := String(f.repo.resolve_realm("player_realm"))
	assert_eq(BattleReport.for_realm(f.repo, record, realm).foe_tactics.size(), 0, "the lines never closed: nobody saw the foe's tactic")
	record.rounds = 3
	var told := BattleReport.for_realm(f.repo, record, realm, true)
	assert_eq(told.foe_tactics, [f.battle.conduct.tactics[f.def[0]]] as Array[String])
	assert_eq(told.hint.did, f.battle.conduct.tactics[f.battle.conduct.hint.unit], "his word stands beside what they did")


## Two foes, of whom our one unit meets the nearer: the courier's letter knows nothing of the other,
## and a word about him is neither right nor wrong. The king on the field would have seen both.
func test_a_report_from_afar_tells_only_the_tactics_our_men_met() -> void:
	var f := _joined(["infantry"], ["infantry", "cavalry"], ["advance", "turtle", "charge"])
	for side: String in Battle.SIDES:
		for code: String in f.battle.side(side).units:
			BattleReport.enroll(f.state, f.battle, code, side)
	var met: String = f.def[0]
	var unmet: String = f.def[1]
	f.battle.conduct.hint = Battle.Hint.from_dict({"by": "", "unit": unmet, "tactic": "raid_rear", "sure": 0})
	f.battle["rounds"] = 1
	var fights := BattlePairs.plan(f.battle, [f.att[0], met] as Array[String], [f.att[0]] as Array[String], [] as Array[String])
	BattleReport.note(f.battle, [{"kind": "round", "battle_id": Drawn.ID, "pairs": StateRecord.save_list(fights)}])
	var end := {"kind": "end", "battle_id": Drawn.ID, "rounds": 1, "why": "", "winner": "", "town": "",
		"place_x_m": Drawn.PLACE.x, "place_y_m": Drawn.PLACE.y}
	BattleReport.snapshot(f.repo, f.state, Drawn.ID)
	var letter := MissiveWriter.king_report_payload(f.repo, f.state, [end]).details
	assert_eq(letter.foe_tactics, ["turtle"] as Array[String])
	assert_null(letter.hint)
	f.state.king_state.x_m = Drawn.PLACE.x
	f.state.king_state.y_m = Drawn.PLACE.y
	var seen := MissiveWriter.king_report_payload(f.repo, f.state, [end]).details
	assert_eq(seen.foe_tactics, ["turtle", "charge"] as Array[String])
	assert_eq(seen.hint.did, "charge")
