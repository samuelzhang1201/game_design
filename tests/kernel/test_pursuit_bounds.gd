extends GutTest
## Pursuit bounds on the battle unit task. Hand-computed: a pursuit
## bounded at 1 000 m credited 400 + 400 = 800 stays received; +300 = 1 100 >=
## 1 000 bounds it at route 1 100. A reissue of the same meaning keeps the 800;
## a different max_route_m restarts at 0.
const SuiteData := preload("res://tests/suite_data.gd")
const Drawn := preload("res://tests/fixtures/battle_drawn_up.gd")

func _fixture() -> Dictionary:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 9444)
	var codes := state.regiments.keys()
	codes.sort()
	var enemy := String(state.foes.keys()[0])
	var battle := Battle.from_dict({"id": 9444, "att": [codes[0], codes[1]], "def": [enemy], "rounds": 0,
		"town": "", "place_x_m": 0, "place_y_m": 0,
		"actions": {"att": {"kind": "hold"}, "def": {"kind": "retreat"}}})
	state.battles.assign([battle])
	var a := String(codes[0])
	Regiment.edit_of(state, a).x_m = 5000
	Regiment.edit_of(state, a).y_m = 7000
	return {"repo": repo, "state": state, "a": a, "enemy": enemy, "battle": battle}

func _order(f: Dictionary, id: String, extra := {}, task := "pursue") -> Dictionary:
	var o := {"id": id, "unit": f.a, "battle_id": 9444, "task": task}
	o.merge(extra)
	return o

func _receive(f: Dictionary, id: String, extra := {}) -> UnitTask:
	assert_true(BattleTaskSystem.issue_task(f.repo, f.state, _order(f, id, extra)).is_ok())
	return BattleTaskSystem.deliver_task(f.repo, f.state, id)

func test_format_refusals_and_canonical_region() -> void:
	var f := _fixture()
	assert_eq(BattleTaskSystem.refusal_of(f.repo, f.state, _order(f, "x", {"max_route_m": -1})), Msg.make("order.refused.unit_task_bad_route_bound"))
	assert_eq(BattleTaskSystem.refusal_of(f.repo, f.state, _order(f, "x", {"region": "a"}, "defend")), Msg.make("order.refused.unit_task_bounds_not_pursuit"))
	assert_eq(BattleTaskSystem.refusal_of(f.repo, f.state, _order(f, "x", {"region": "nowhere"})), Msg.make("order.refused.unit_task_unknown_region_province", {"code": "nowhere"}))
	var provs: Array = f.repo.provinces.keys()
	provs.sort()
	var a := String(provs[0])
	var b := String(provs[1])
	var r := BattleTaskSystem.issue_task(f.repo, f.state, _order(f, "ok", {"region": b + "|" + a + "|" + a})).task
	assert_eq(r.request.region, a + "|" + b)
	assert_eq(r.request.max_route_m, 0)

func test_route_bound_ends_the_task_and_halts_the_march() -> void:
	var f := _fixture()
	var rec := _receive(f, "p", {"max_route_m": 1000})
	assert_eq(rec.pursuit.to_dict(), {"start_x_m": 5000, "start_y_m": 7000, "route_m": 0})
	var e := Regiment.edit_of(f.state, f.a)
	e.order = ArmySystem.ORDER_MARCH
	e.dest_x_m = 9000
	e.dest_y_m = 7000
	assert_false(BattleTaskSystem.credit_pursuit(f.repo, f.state, f.a, 400))
	assert_false(BattleTaskSystem.credit_pursuit(f.repo, f.state, f.a, 400))
	assert_eq(BattleTaskSystem.current(f.state, f.a).status, "received")
	assert_eq(BattleTaskSystem.current(f.state, f.a).pursuit.route_m, 800)
	e = Regiment.edit_of(f.state, f.a)
	e.x_m = 5800
	assert_true(BattleTaskSystem.credit_pursuit(f.repo, f.state, f.a, 300))
	var cur := BattleTaskSystem.current(f.state, f.a)
	assert_eq(cur.status, "bounded")
	assert_eq(cur.pursuit.route_m, 1100)
	assert_string_contains(Words.text(f.repo, f.state, cur.reason), "1100 m")
	e = f.state.regiments[f.a]
	assert_eq(e.order, ArmySystem.ORDER_GARRISON)
	assert_eq(int(e.dest_x_m), 5800)
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(f.state.to_dict())))
	assert_eq(BattleTaskSystem.current(back, f.a).status, "bounded")
	assert_eq(BattleTaskSystem.current(back, f.a).pursuit.route_m, 1100)

func test_region_bound_holds_at_zero_metres() -> void:
	var f := _fixture()
	var here := ArmyTerrain.province_of(f.repo, f.state, Units.row(f.repo, f.a, f.state))
	var other := ""
	for p: String in f.repo.provinces:
		if p != here:
			other = p
			break
	_receive(f, "p", {"region": other})
	assert_true(BattleTaskSystem.credit_pursuit(f.repo, f.state, f.a, 0))
	assert_eq(BattleTaskSystem.current(f.state, f.a).status, "bounded")

func test_region_containing_the_unit_does_not_bound() -> void:
	var f := _fixture()
	var here := ArmyTerrain.province_of(f.repo, f.state, Units.row(f.repo, f.a, f.state))
	_receive(f, "p", {"region": here})
	assert_false(BattleTaskSystem.credit_pursuit(f.repo, f.state, f.a, 10))
	assert_eq(BattleTaskSystem.current(f.state, f.a).status, "received")

func test_reissue_keeps_metres_only_when_the_meaning_is_the_same() -> void:
	var f := _fixture()
	_receive(f, "p1", {"max_route_m": 1000})
	BattleTaskSystem.credit_pursuit(f.repo, f.state, f.a, 800)
	var same := _receive(f, "p2", {"max_route_m": 1000})
	assert_eq(same.pursuit.route_m, 800)
	var other := _receive(f, "p3", {"max_route_m": 2000})
	assert_eq(other.pursuit.route_m, 0)

func test_bounded_pursuit_holds_in_battle() -> void:
	var f := _fixture()
	_receive(f, "p", {"max_route_m": 100})
	f.state.battles[0].att.order.kind = "attack"
	assert_eq(BattleTaskSystem.combat_action(f.repo, f.state, f.battle, f.a).kind, "attack")
	BattleTaskSystem.credit_pursuit(f.repo, f.state, f.a, 100)
	var act := BattleTaskSystem.combat_action(f.repo, f.state, f.battle, f.a)
	assert_eq(act.kind, "hold")
	assert_string_contains(Words.text(f.repo, f.state, act.reason), "holds here. The pursuit has gone as far as it was allowed: 100 m")

## The march hook: 767 m today over ten substeps is 77 × 7 + 76 × 3, so a 300 m
## bound clips substep 4 to 69 m (3 × 77 + 69 = 300) and the walk stops at 300.
func test_march_day_saved_stops_the_walk_at_the_bound() -> void:
	var f := _fixture()
	var repo: DataRepository = f.repo
	var state: GameState = f.state
	SuiteData.flat_ground(repo)
	for arm in repo.arm_rules:
		repo.arm_rules[arm].km_per_day = 1
	repo.balance["army_clearance_on"] = 0.0
	var code: String = f.a
	var Personnel := load("res://tests/kernel/personnel_helpers.gd")
	repo.balance["army_supply_per_head_permille"] = 3000 # 1000 commoners still use 3000 a month.
	Personnel.replace(repo, state, code, 1000)
	var entry := Regiment.edit_of(state, code)
	entry.morale = 100
	entry.training = 100
	entry.carry_days = 10
	entry.supplies = 1000
	var start := Vector2i(1000000, 1000000)
	entry.x_m = start.x
	entry.y_m = start.y
	entry.dest_x_m = start.x
	entry.dest_y_m = start.y
	state.tick = 1
	state.day = 10
	ArmyRoute.set_march_m(repo, state, code, start + Vector2i(2300, 0))
	_receive(f, "p", {"max_route_m": 300})
	state.battles.clear()   # a unit in a fight does not march; the bound is credited by the walk alone
	var tx := DayResolution.begin(state.day, false, state.absolute_day(), int(repo.bal("battle_substeps")))
	tx.march_entries[code] = DayColumn.of_unit(state.regiments[code], ArmyMarch.day_walk_budget(repo, state, code))
	state.day_resolution = tx
	for i in range(10):
		ArmyMarch.march_day_saved(repo, state, 10, i, tx.march_entries)
	assert_eq(int(state.regiments[code].x_m) - start.x, 300)
	assert_eq(BattleTaskSystem.current(state, code).status, "bounded")
	assert_eq(state.regiments[code].order, ArmySystem.ORDER_GARRISON)

func test_an_old_saved_request_without_bounds_still_retries_by_id() -> void:
	var f := _fixture()
	var rec := BattleTaskSystem.issue_task(f.repo, f.state, _order(f, "old", {}, "defend"))
	assert_true(rec.is_ok())
	# an older save's request has no bound fields
	var saved := f.state.to_dict() as Dictionary
	for tasks: Dictionary in saved["unit_tasks"].values():
		var request: Dictionary = tasks["orders"]["old"]["request"]
		request.erase("max_route_m")
		request.erase("region")
	f.state = GameState.from_dict(saved)
	var again := BattleTaskSystem.issue_task(f.repo, f.state, _order(f, "old", {}, "defend"))
	assert_eq(again.task.status, UnitTask.PENDING, "the exact retry returns the saved record")

## The crown's unit `a` face to face with `enemy`, whose side leaves, under an order to pursue inside
## one province. The province's edge runs across the field `inside_m` before the unit, toward the foe;
## below 0 the unit stands beyond it.
func _region_fixture(inside_m: int) -> Dictionary:
	var f := Drawn.draw_up(Drawn.field(SuiteData.repo(), 9444, ["infantry"], ["infantry", "infantry"]))
	f["a"] = f.att[0]
	f["enemy"] = f.def[0]
	f.battle.id = 9444
	f.battle.att.order = Battle.Order.new("hold")
	f.battle.def.order = Battle.Order.new("retreat")
	var repo: DataRepository = f.repo
	var provinces := repo.provinces.keys()
	provinces.sort()
	f["inside"] = String(provinces[0])
	f["outside"] = String(provinces[1])
	var at := Units.at_m(repo, f.state, f.a)
	var edge := at.x - inside_m
	repo.vertices.clear()
	for p: Vector2i in [Vector2i(edge, at.y - 50000), Vector2i(edge + 50000, at.y - 50000), Vector2i(edge + 50000, at.y + 50000),
			Vector2i(edge, at.y + 50000), Vector2i(edge - 50000, at.y - 50000), Vector2i(edge - 50000, at.y + 50000)]:
		repo.vertices[repo.vertices.size()] = ArmyRoute.metres_to_pack(repo, p)
	repo.cells = {1: {"vertex_ids": PackedInt32Array([0, 1, 2, 3]), "height": 30.0, "biome_id": 1},
		2: {"vertex_ids": PackedInt32Array([4, 0, 3, 5]), "height": 30.0, "biome_id": 1}}
	repo.manors = {1: SuiteData.filled(ManorPlace.new(), {"province_code": f.inside}),
		2: SuiteData.filled(ManorPlace.new(), {"province_code": f.outside})}
	repo.province_borders = {f.inside: [MapEconomy.cell_polygon(repo, repo.cells[1])],
		f.outside: [MapEconomy.cell_polygon(repo, repo.cells[2])]}
	repo.derived_cache.drop(&"map_economy")
	f.state.manor_province.clear()
	assert_eq(_receive(f, "in-region", {"region": f.inside}).status, "received")
	assert_eq(ArmyTerrain.province_of(repo, f.state, Units.row(repo, f.a, f.state)), f.inside if inside_m > 0 else f.outside)
	return f

func test_a_pursuer_inside_its_region_strikes_a_foe_beyond_the_edge() -> void:
	var f := _region_fixture(10)
	assert_eq(ArmyTerrain.province_of(f.repo, f.state, Units.row(f.repo, f.enemy, f.state)), f.outside)
	assert_eq(Drawn.pair_of(f, f.enemy).att, f.a)
	assert_eq(Drawn.context(f, f.enemy).kind, "pursuit")

func test_a_unit_outside_its_region_pursues_nobody() -> void:
	var f := _region_fixture(-10)
	assert_null(Drawn.pair_of(f, f.enemy))

func test_the_live_province_of_the_ground_decides_the_region() -> void:
	var f := _region_fixture(10)
	f.state.manor_province["1"] = f.outside
	assert_eq(ArmyTerrain.province_of(f.repo, f.state, Units.row(f.repo, f.a, f.state)), f.outside)
	assert_null(Drawn.pair_of(f, f.enemy))

func test_the_region_is_read_where_the_unit_stands() -> void:
	for inside_m: int in [1000, -1000]:
		var f := _region_fixture(inside_m)
		assert_eq(BattleTaskSystem.credit_pursuit(f.repo, f.state, f.a, 10), inside_m < 0, "%d m inside its region" % inside_m)

func test_a_pursuit_in_battle_stops_at_the_edge_of_its_region() -> void:
	var f := _region_fixture(1000)
	var at := Units.at_m(f.repo, f.state, f.a)
	for code: String in f.def:
		Regiment.edit_of(f.state, code).x_m = int(f.state.foes[code].x_m) - 5000
	assert_true(BattleDeployment.pursue(f.repo, f.state, f.battle), "3500 m a day would carry it past the edge")
	var stood := Units.at_m(f.repo, f.state, f.a)
	assert_between(at.x - stood.x, 990, 1000)
	assert_eq(BattleTaskSystem.current(f.state, f.a).status, "bounded")
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, f.a).kind, "hold")
	assert_false(BattleDeployment.pursue(f.repo, f.state, f.battle))
	assert_eq(Units.at_m(f.repo, f.state, f.a), stood)

func test_region_does_not_block_self_defence_or_change_the_receipt() -> void:
	var f := _region_fixture(-10)
	f.battle.def.order.kind = "attack"
	var receipt := BattleTaskSystem.current(f.state, f.a).to_dict()
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, f.a).kind, "hold")
	var pair := Drawn.pair_of(f, f.a)
	assert_eq([pair.kind, pair.def], ["line", f.enemy])
	assert_gt(int(BattleEngagement.powers(f.repo, f.state, f.battle, pair)[f.a]), 0)
	assert_eq(BattleTaskSystem.current(f.state, f.a).to_dict(), receipt)

func test_region_contact_json_replay_preserves_positions_and_receipts() -> void:
	var f := _region_fixture(10)
	var before: String = JSON.stringify(f.state.to_dict())
	var back := GameState.from_dict(JSON.parse_string(before))
	var pairs := Drawn.pairs(f)
	assert_eq(pairs.size(), 1)
	assert_eq(StateRecord.save_list(BattleEngagement.pairs(f.repo, back, back.battles[0])), StateRecord.save_list(pairs))
	assert_eq(BattleTaskSystem.current(back, f.a).to_dict(), BattleTaskSystem.current(f.state, f.a).to_dict())
	assert_eq(Units.at_m(f.repo, back, f.a), Units.at_m(f.repo, f.state, f.a))
	assert_eq(JSON.stringify(f.state.to_dict()), before, "eligibility queries are read-only, including the RNG")

func test_a_unit_outside_its_region_defends_itself_without_pursuing() -> void:
	var f := _region_fixture(-10)
	f.battle.def.order.kind = "attack"
	Regiment.edit_of(f.state, f.def[1]).tie.battle_retreat = true
	var pair := Drawn.pair_of(f, f.a)
	assert_eq([pair.kind, pair.def], ["line", f.enemy], "it still defends against the foe who attacks it")
	assert_null(Drawn.pair_of(f, f.def[1]), "self-defence cannot authorize pursuit of the retreating enemy")

func test_pending_action_keeps_its_received_region_through_replacement_and_json() -> void:
	var f := _region_fixture(10)
	f.battle.pending_round = PendingRound.from_dict({"unit_actions": {f.a: BattleRounds.unit_action(f.repo, f.state, f.battle, f.a).to_dict()}})
	assert_eq(_receive(f, "other-region", {"region": f.outside}).status, "received")
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(f.state.to_dict())))
	var battle: Battle = back.battles[0]
	assert_eq(BattleRounds.unit_action(f.repo, back, battle, f.a).pursuit.pursuit_region, f.inside)
	assert_eq(BattleEngagement.pair_of(BattleEngagement.pairs(f.repo, back, battle), f.a).def, f.enemy)
	battle.pending_round = null
	assert_null(BattleEngagement.pair_of(BattleEngagement.pairs(f.repo, back, battle), f.a), "the new order's region lies beyond it")
