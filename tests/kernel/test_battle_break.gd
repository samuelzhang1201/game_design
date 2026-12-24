extends GutTest
## How a battle is decided (BattleBreak) and what a day of it costs each fight (BattleSystem.fight).
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")

const AT := Vector2i(1000000, 1000000)

var repo: DataRepository


func before_each() -> void:
	repo = SuiteData.no_clearance(SuiteData.open_country(SuiteData.repo()))
	for stance: Dictionary in repo.battle_stances.values():
		stance["retreat_odds_permille"] = 0
	repo.balance["battle_variance_permille"] = 0
	Weather.forget()


## A field battle of `ours` of the crown's (they hold) against `theirs` (they attack), each a body of
## 1000 fit foot of the same heart, drawn up in their cells: `{state, battle, ours, theirs}`.
func _field(ours: int, theirs: int, town := "") -> Dictionary:
	var s := SuiteData.campaign(repo, 42)
	s.tick = 1
	s.day = 10
	s.town_seat.clear()
	s.ai_hosts.clear()
	s.foes.clear()
	var mine: Array = Play.land_regiments(repo, 100).slice(0, ours)
	var foes: Array = []
	for host: Dictionary in repo.raid_hosts:
		for code: String in EnemyAi.host_units(repo, s, host):
			if String(Units.row(repo, code, s).get("is_naval", "0")) != "1" and not code in foes and foes.size() < theirs:
				foes.append(code)
	assert_eq([mine.size(), foes.size()], [ours, theirs], "enough units for the field")
	Play.park_army(repo, s, AT)
	for i: int in ours:
		_foot(s, mine[i], AT + Vector2i(-1500, i * 100))
	for i: int in theirs:
		s.foes[foes[i]] = ArmySystem.starting_state(repo, Units.row(repo, foes[i], s))
		_foot(s, foes[i], AT + Vector2i(1500, i * 100))
	var battle := {"id": 1, "att": foes, "def": mine, "rounds": 0, "start_day": s.absolute_day(), "town": town,
		"place_x_m": AT.x, "place_y_m": AT.y, "actions": {"att": {"kind": "attack"}, "def": {"kind": "hold"}}}
	for side: String in BattleSystem.SIDES:
		for code: String in battle[side]:
			BattleBreak.bring(battle, side, code)
	s.battles = [battle]
	BattleRules.freeze(repo, s, battle)
	BattleFormation.ensure(battle)
	BattleDeployment.choose_ground(repo, s, battle)
	BattleDeployment.deploy_day(repo, s, battle)
	return {"state": s, "battle": battle, "ours": mine, "theirs": foes}


func _foot(s: GameState, code: String, at: Vector2i, men := 1000) -> void:
	for arm: String in repo.world_table("military", "unit_types"):
		s.army_roster[code][arm] = "0"
	s.army_roster[code]["infantry"] = str(men)
	s.army_roster[code]["organization_arm"] = "infantry"
	Personnel.replace(repo, s, code, men)
	Play.place(repo, s, code, at, ArmySystem.ORDER_STANDBY)
	var entry := Regiment.edit_of(s, code)
	entry.morale = 80
	entry.training = 60
	entry.supplies = 100000


func _one_tier(att_loss: int, def_loss: int, att_morale := 0, def_morale := 0) -> void:
	repo.battle_outcomes = [{"tier": "hand_made", "eff_min": 0, "eff_max": 1000, "attacker_loss_permille": att_loss,
		"defender_loss_permille": def_loss, "wounded_share_permille": 500, "attacker_morale": att_morale,
		"defender_morale": def_morale, "rout": "none"}]


func _day(f: Dictionary) -> Array:
	var events := BattleSystem.settle_day(repo, f["state"])
	f["state"].day += 1
	return events


func _rounds(events: Array) -> Array:
	return events.filter(func(event: Dictionary) -> bool: return event["kind"] == "round")


func test_one_draw_a_pair() -> void:
	_one_tier(10, 10)
	var f := _field(3, 3)
	var expected := Rng.from_dict(f["state"].rng.to_dict())
	var pairs: Array = _rounds(_day(f))[0]["pairs"]
	assert_eq(pairs.size(), 3)
	for pair: Dictionary in pairs:
		assert_eq(pair["roll"], expected.randi_range(0, 999))
	assert_eq(f["state"].rng.to_dict(), expected.to_dict())


func test_an_even_pair_settles_in_about_four_rounds() -> void:
	var f := _field(1, 1)
	var rounds := 0
	while not f["battle"].has("routed_side") and rounds < 12:
		rounds += _rounds(_day(f)).size()
	assert_between(rounds, 3, 6)


func test_other_pairs_do_not_dilute_a_pair() -> void:
	_one_tier(100, 50)
	var alone := _field(1, 1)
	var crowd := _field(3, 3)
	var one: Dictionary = _rounds(_day(alone))[0]
	var three: Dictionary = _rounds(_day(crowd))[0]
	assert_eq(three["pairs"].size(), 3)
	for side: String in ["ours", "theirs"]:
		var lost: Dictionary = one["results"][alone[side][0]]
		for code: String in crowd[side]:
			assert_eq(int(three["results"][code]["dead"]) + int(three["results"][code]["wounded"]),
				int(lost["dead"]) + int(lost["wounded"]), code)


func test_a_unit_breaks_alone_at_20() -> void:
	assert_eq(int(repo.bal("battle_break_morale")), 20)
	_one_tier(0, 0)
	var f := _field(3, 3)
	var weak := String(f["ours"][0])
	Regiment.edit_of(f["state"], f["ours"][1]).morale = 21
	Regiment.edit_of(f["state"], weak).morale = 20
	_day(f)
	assert_eq(f["battle"]["broken"].keys(), [weak], "21 stands")
	assert_true(BattleLines.cell_of(f["battle"], weak).is_empty())
	assert_eq(Units.record(f["state"], weak).tie_read().withdrawal_cause, "rout")
	assert_false(f["battle"].has("routed_side"), "one of three is not half")


func test_a_reserve_stands_in_its_cell_the_next_day() -> void:
	_one_tier(0, 0)
	var f := _field(4, 3)
	var battle: Dictionary = f["battle"]
	var second: Array = f["ours"].filter(func(code: String) -> bool: return int(BattleLines.cell_of(battle, code)["line"]) == BattleCells.SECOND)
	assert_eq(second.size(), 1)
	var file := int(BattleLines.cell_of(battle, second[0])["file"])
	var before := BattleLines.holder(battle, "def", BattleCells.FRONT, file)
	Regiment.edit_of(f["state"], before).morale = 0
	_day(f)
	assert_eq(battle["broken"].keys(), [before])
	_day(f)
	assert_eq(BattleLines.cell_of(battle, second[0]), {"line": BattleCells.FRONT, "file": file})
	assert_eq(int(battle["formed_day"][second[0]]), f["state"].absolute_day() - 1, "it crosses one pitch in a day")


func test_beaten_at_half() -> void:
	for row: Array in [[1, 1, true], [2, 1, true], [3, 1, false], [3, 2, true], [6, 2, false], [6, 3, true]]:
		var f := _field(row[0], 1)
		f["battle"]["broken"] = {}
		for i: int in int(row[1]):
			f["battle"]["broken"][f["ours"][i]] = 1
		assert_eq(BattleBreak.beaten(repo, f["state"], f["battle"], "def"), row[2], "%d of %d broken" % [row[1], row[0]])


func test_those_who_left_on_an_order_are_not_broken() -> void:
	var f := _field(3, 1)
	f["battle"]["def"] = [f["ours"][0]]
	assert_eq(f["battle"]["brought"]["def"].size(), 3)
	assert_false(BattleBreak.beaten(repo, f["state"], f["battle"], "def"))


func test_beaten_when_the_front_is_empty_and_no_reserve() -> void:
	var f := _field(3, 1)
	f["battle"]["broken"] = {f["ours"][0]: 1}
	for code: String in f["ours"]:
		Regiment.edit_of(f["state"], code).tie_part().battle_retreat = true
	assert_true(BattleBreak.beaten(repo, f["state"], f["battle"], "def"), "one of three broke, the others leave")


func test_both_beaten_routs_the_weaker_side_once() -> void:
	_one_tier(0, 0)
	for row: Array in [[1000, 600, "att"], [600, 1000, "def"], [800, 800, "att"]]:
		var f := _field(2, 2)
		for side: String in ["ours", "theirs"]:
			Regiment.edit_of(f["state"], f[side][0]).morale = 0
			Personnel.replace(repo, f["state"], f[side][1], row[0] if side == "ours" else row[1])
		_day(f)
		assert_eq(f["battle"]["broken"].size(), 2)
		assert_eq(String(f["battle"]["routed_side"]), row[2], "ours %d, theirs %d still stand" % [row[0], row[1]])


func test_a_hungry_unit_holds_the_rest_attack() -> void:
	_one_tier(0, 0)
	var f := _field(2, 2)
	Regiment.edit_of(f["state"], f["theirs"][0]).supplies = 0
	var row: Dictionary = _rounds(_day(f))[0]
	assert_eq(row["unit_actions"][f["theirs"][0]]["reason"], Msg.make("battle.reason.task_holds"))
	assert_eq(row["unit_actions"][f["theirs"][1]]["kind"], "attack")
	assert_eq(row["costs"].map(func(cost: Dictionary) -> String: return cost["code"]), [f["theirs"][1]])


func test_ten_rounds_is_a_draw() -> void:
	assert_eq(int(repo.bal("battle_max_rounds")), 10)
	_one_tier(1, 1)
	var f := _field(1, 1)
	var end := {}
	var rounds := 0
	for day: int in 15:
		var events := _day(f)
		rounds += _rounds(events).size()
		for event: Dictionary in events:
			if event["kind"] == "end":
				end = event
		if not end.is_empty():
			break
	assert_eq(rounds, 10)
	assert_eq([end.get("why"), end.get("winner")], ["rounds", ""])
	assert_eq(f["state"].battles, [])
	var marcher: Regiment = Units.record(f["state"], f["theirs"][0])
	assert_eq(marcher.order, ArmySystem.ORDER_MARCH, "the attackers go")
	assert_eq(marcher.tie_read().let_go, f["ours"])
	assert_ne(Units.record(f["state"], f["ours"][0]).order, ArmySystem.ORDER_MARCH, "the defenders hold the field")


func test_a_storm_and_a_pursuit_are_not_capped() -> void:
	var f := _field(2, 2)
	f["battle"]["rounds"] = 10
	assert_true(BattleBreak.draw_due(repo, f["state"], f["battle"]))
	f["battle"]["town"] = "burg_1"
	assert_false(BattleBreak.draw_due(repo, f["state"], f["battle"]))
	f["battle"]["town"] = ""
	f["battle"]["routed_side"] = "def"
	assert_false(BattleBreak.draw_due(repo, f["state"], f["battle"]))


func test_the_last_fit_man_frees_the_cell() -> void:
	_one_tier(0, 1000)
	var f := _field(1, 1)
	var events := _day(f)
	assert_eq(ArmySystem.fit_count(repo, f["state"], f["ours"][0]), 0)
	assert_eq(_rounds(events)[0]["left"].map(func(row: Dictionary) -> Array: return [row["code"], row["why"]]), [[f["ours"][0], "broken"]])
	var ends := events.filter(func(event: Dictionary) -> bool: return event["kind"] == "end")
	assert_eq(ends.map(func(event: Dictionary) -> String: return event["why"]), ["rout_defender"])
	assert_eq(f["state"].battles, [])


func test_the_same_save_gives_the_same_round() -> void:
	var f := _field(3, 3)
	var twin := GameState.from_dict(JSON.parse_string(JSON.stringify(f["state"].to_dict())))
	assert_eq(BattleSystem.settle_day(repo, twin), BattleSystem.settle_day(repo, f["state"]))
	assert_eq(SaveLoad.state_hash(twin), SaveLoad.state_hash(f["state"]))


## The way to the next town of its own ends before a comrade who camps there: the pursuit stops.
func test_a_beaten_unit_leaves_the_battle_at_its_refuge() -> void:
	_one_tier(0, 0)
	var f := _field(1, 1)
	var s: GameState = f["state"]
	var code := String(f["theirs"][0])
	Regiment.edit_of(s, code).morale = 0
	_day(f)
	assert_eq(String(f["battle"]["routed_side"]), "att")
	var entry := Regiment.edit_of(s, code)
	var foe := Units.at_m(repo, s, f["ours"][0])
	entry.order = ArmySystem.ORDER_GARRISON
	entry.x_m = foe.x + 2500
	entry.y_m = foe.y
	entry.dest_x_m = foe.x + 2500
	entry.dest_y_m = foe.y
	assert_false(BattleRetreat.separated(repo, s, code, f["ours"]))
	var ends := _day(f).filter(func(event: Dictionary) -> bool: return event["kind"] == "end")
	assert_eq(ends.map(func(event: Dictionary) -> String: return event["why"]), ["rout_attacker"])
	assert_eq(ends[0]["left"].map(func(row: Dictionary) -> String: return row["why"]), ["rout"])
	assert_gt(entry.tie_read().let_go_until, s.absolute_day() - 1)


func test_a_unit_halted_before_a_foe_has_no_refuge() -> void:
	var f := _field(1, 1)
	var entry := Regiment.edit_of(f["state"], f["theirs"][0])
	entry.tie_part().battle_retreat = true
	entry.order = ArmySystem.ORDER_GARRISON
	entry.march_part().halted_by = f["ours"][0]
	assert_false(BattleRetreat.at_refuge(repo, f["state"], f["theirs"][0]))


## A regiment of the raider's realm that has not joined the war is no foe of the crown's, but the
## beaten riders who reach its quarters are home: the battle does not follow them for months.
func test_a_unit_halted_before_a_peacetime_camp_of_its_realm_is_home() -> void:
	var f := _field(1, 2)
	var s: GameState = f["state"]
	var rider := String(f["theirs"][0])
	var camped := String(f["theirs"][1])
	s.foes.erase(camped)
	var drawn := Regiment.edit_of(s, rider)
	drawn.tie_part().battle_retreat = true
	drawn.order = ArmySystem.ORDER_GARRISON
	drawn.march_part().halted_by = camped
	assert_true(BattleRetreat.at_refuge(repo, s, rider))


## A field of three a side whose first defender breaks on the first day.
func _one_broken() -> Dictionary:
	_one_tier(0, 0)
	var f := _field(3, 3)
	Regiment.edit_of(f["state"], f["ours"][0]).morale = 0
	_day(f)
	return f


func test_no_order_turns_back_a_unit_that_broke() -> void:
	var f := _one_broken()
	var s: GameState = f["state"]
	var entry: Regiment = Units.record(s, f["ours"][0])
	var before := entry.clone()
	s.battle_orders["w"] = {"id": "w", "status": "pending", "targets": [], "reserved_gold": 0,
		"request": {"id": "w", "battle_id": 1, "side": "def", "kind": "hold", "params": {"regiment": f["ours"][1]}}}
	assert_eq(BattleOrders.deliver(repo, s, "w")["status"], "delivered")
	assert_eq(Units.record(s, f["ours"][0]).to_dict(), before.to_dict(), "it runs on")
	assert_true(entry.tie_read().battle_retreat)


func test_a_battle_that_ends_lets_go_of_those_still_fleeing() -> void:
	var f := _one_broken()
	var s: GameState = f["state"]
	f["battle"]["rounds"] = 9
	var ends := _day(f).filter(func(event: Dictionary) -> bool: return event["kind"] == "end")
	assert_eq(ends.map(func(event: Dictionary) -> String: return event["why"]), ["rounds"])
	for code: String in f["ours"] + f["theirs"]:
		var entry: Regiment = Units.record(s, code)
		assert_false((entry.tie != null and entry.tie.holds("battle_retreat")) or (entry.tie != null and entry.tie.holds("withdrawal_cause")), code)
	assert_true((Units.record(s, f["ours"][0]).tie != null and Units.record(s, f["ours"][0]).tie.holds("let_go_until")), "no foe draws it in while it runs")


func test_a_broken_unit_with_nowhere_to_run_is_out_where_it_stands() -> void:
	_one_tier(0, 0)
	var f := _field(1, 1)
	var s: GameState = f["state"]
	var code := String(f["theirs"][0])
	repo.burgs = {}
	Regiment.edit_of(s, code).morale = 0
	var at := Units.at_m(repo, s, code)
	var events: Array = []
	for day: int in 2:
		events.append_array(_day(f))
	var ends := events.filter(func(event: Dictionary) -> bool: return event["kind"] == "end")
	assert_eq(ends.map(func(event: Dictionary) -> String: return event["why"]), ["rout_attacker"])
	assert_eq(Units.at_m(repo, s, code), at)
	assert_true((Units.record(s, code).tie != null and Units.record(s, code).tie.holds("let_go_until")))


func test_a_unit_that_broke_does_not_come_back_to_the_battle() -> void:
	var f := _one_broken()
	var code := String(f["ours"][0])
	(f["battle"]["def"] as Array).erase(code)
	Regiment.edit_of(f["state"], code).morale = 80
	assert_false(BattleContacts.join(repo, f["state"], 1, code, "def"))


func test_worn_friends_nearby_do_not_lose_the_battle_for_fresh_units() -> void:
	_one_tier(0, 0)
	var f := _field(2, 2)
	var worn: Array = Play.land_regiments(repo, 100).filter(func(c: String) -> bool: return not c in f["ours"]).slice(0, 2)
	for i: int in 2:
		_foot(f["state"], worn[i], AT + Vector2i(-5500, i * 100))
		Regiment.edit_of(f["state"], worn[i]).morale = 20
	_day(f)
	assert_false(f["battle"].has("routed_side"), "nobody has lost a man")
