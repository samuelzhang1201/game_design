extends GutTest
## A flank order: on the march the unit goes round to the foe's side as its own sight knows him; in a
## battle it strikes him from its cell once nobody stands opposite it and one of his sides is open.
const SuiteData := preload("res://tests/suite_data.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")
const Play := preload("res://tests/invasion_play.gd")
const Drawn := preload("res://tests/fixtures/battle_drawn_up.gd")
const BASE := Vector2i(100000, 100000)
const AHEAD_M := 6000  ## from the unit to the foe it is to flank
const SIDE_M := 3100  ## from the foe's centre to his side: two half blocks of 1500 m and 100 m of contact


## A foot unit with a flank order on a foe 6 km east of it who faces it.
func _fixture() -> Dictionary:
	var repo := SuiteData.flat_ground(SuiteData.repo())
	var state := SuiteData.campaign(repo, 9477)
	state.day = 10
	state.ai_hosts.clear()
	var codes := state.regiments.keys()
	codes.sort()
	var a := ""
	for code: String in codes:
		if MapRegiments.regiment_arm(repo, Units.row(repo, code, state)) == "infantry":
			a = code
			break
	assert_ne(a, "")
	var enemy := String(state.foes.keys()[0])
	Play.place(repo, state, a, BASE, ArmySystem.ORDER_STANDBY)
	Play.place(repo, state, enemy, BASE + Vector2i(AHEAD_M, 0), ArmySystem.ORDER_STANDBY)
	for code: String in [a, enemy]:
		assert_false(Personnel.replace(repo, state, code, 50).has("error"))
		Regiment.edit_of(state, code).supplies = 100000
		Regiment.edit_of(state, code).morale = 100
		Regiment.edit_of(state, code).stance = "hold"
	Regiment.edit_of(state, enemy).facing_deg = 180
	var battle := Battle.from_dict({"id": 9477, "att": [a], "def": [enemy], "rounds": 0, "town": "",
		"place_x_m": BASE.x + 3000, "place_y_m": BASE.y,
		"actions": {"att": {"kind": "hold"}, "def": {"kind": "hold"}}})
	state.battles.assign([battle])
	BattleFormation.ensure(battle)
	var raw := {"id": "flank", "unit": a, "battle_id": 9477, "task": "flank", "target_unit": enemy}
	assert_eq(BattleTaskSystem.issue_task(repo, state, raw).get("status"), "pending")
	return {"repo": repo, "state": state, "a": a, "enemy": enemy, "battle": battle}


## Two foot units of the crown's against `foes`, every cell taken. The second has no foe opposite
## when there is one foe alone.
func _line(foes: int) -> Dictionary:
	var def: Array = []
	for i: int in foes:
		def.append("infantry")
	return Drawn.draw_up(Drawn.field(SuiteData.repo(), 9478, ["infantry", "infantry"], def))


func _flanked(f: Dictionary, code: String) -> bool:
	return BattleFormation.context(f.repo, f.state, f.battle, "def", code).flanked


func test_flank_task_strikes_an_open_end() -> void:
	var f := _line(1)
	var flanker: String = f.att[1]
	f.battle.conduct.actions.att.kind = "hold"
	assert_eq(Drawn.pairs(f), [] as Array[Dictionary], "the side holds")
	Drawn.order(f, "flank", flanker, "flank", f.def[0])
	assert_eq(BattleTaskSystem.flanking(f.repo, f.state, f.battle), {flanker: f.def[0]})
	assert_eq(BattleLines.opposite(f.battle, flanker), "")
	assert_true(BattleLines.open_side(f.battle, f.def[0]))
	var pair := Drawn.pair_of(f, flanker)
	assert_eq([pair.att, pair.def, pair.att_flank], [f.att[0], f.def[0], [flanker]])
	assert_true(_flanked(f, f.def[0]))
	var at := Units.at_m(f.repo, f.state, flanker)
	var powers := BattleEngagement.powers(f.repo, f.state, f.battle, pair)
	@warning_ignore("integer_division")
	assert_eq(int(Drawn.fight(f).def_power), int(powers[f.def[0]]) * 800 / 1000, "he fights two ways at once")
	assert_eq(BattleTaskSystem.current(f.state, flanker).flank.phase, "contact")
	Drawn.next_day(f)
	assert_eq(Units.at_m(f.repo, f.state, flanker), at, "it strikes from its cell and walks round nobody")


func test_flank_task_waits_while_a_foe_stands_opposite() -> void:
	var f := _line(2)
	var flanker: String = f.att[1]
	Drawn.order(f, "flank", flanker, "flank", f.def[0])
	assert_eq(BattleLines.opposite(f.battle, flanker), f.def[1])
	var action := BattleRounds.unit_action(f.repo, f.state, f.battle, flanker)
	assert_eq([action.kind, action.reason], ["hold", Msg.make("battle.reason.flank_holds")])
	assert_false(_flanked(f, f.def[0]))
	Drawn.fight(f)
	assert_ne(BattleTaskSystem.current(f.state, flanker).get("flank", {}).get("phase", ""), "contact")
	Regiment.edit_of(f.state, f.def[1]).morale = 0
	f.state.day += 1
	assert_eq(BattleBreak.settle(f.repo, f.state, f.battle), [f.def[1]] as Array[String])
	BattleDeployment.deploy_day(f.repo, f.state, f.battle)
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, flanker).kind, "attack")
	assert_true(_flanked(f, f.def[0]), "nobody stands opposite any more")


func test_flank_task_waits_while_the_targets_sides_are_covered() -> void:
	var f := Drawn.draw_up(Drawn.field(SuiteData.repo(), 9478, ["infantry", "infantry"], ["infantry", "infantry", "infantry"]))
	Drawn.order(f, "flank", f.att[1], "flank", f.def[0])
	f.battle.ground.cells[f.att[1]] = {"line": BattleCells.SECOND, "file": 0}
	assert_eq(BattleTaskSystem.flanking(f.repo, f.state, f.battle), {f.att[1]: f.def[0]})
	assert_false(BattleLines.open_side(f.battle, f.def[0]), "the middle of three")
	assert_false(_flanked(f, f.def[0]))
	BattleLines.release(f.battle, f.def[2])
	assert_true(_flanked(f, f.def[0]))


func test_an_order_not_yet_received_strikes_no_flank() -> void:
	var f := _line(1)
	f.battle.conduct.actions.att.kind = "hold"
	assert_eq(BattleTaskSystem.issue_task(f.repo, f.state, {"id": "sent", "unit": f.att[1], "battle_id": Drawn.ID,
		"task": "flank", "target_unit": f.def[0]}).status, "pending")
	assert_eq(BattleTaskSystem.flanking(f.repo, f.state, f.battle), {})
	assert_false(_flanked(f, f.def[0]))
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "sent").status, "received")
	assert_true(_flanked(f, f.def[0]))


func test_the_flank_of_foes_out_of_the_line_is_nobodys() -> void:
	var f := Drawn.field(SuiteData.with_standoff(SuiteData.repo()), 9478, ["infantry", "infantry"], ["infantry"])
	Regiment.edit_of(f.state, f.def[0]).facing_deg = 0
	BattleDeployment.deploy_day(f.repo, f.state, f.battle)
	assert_false(_flanked(f, f.def[0]), "lines that stand apart, whichever way he faces")
	for i: int in 5:
		if f.battle.ground.joined_day >= 0:
			break
		Drawn.next_day(f)
	assert_true(_flanked(f, f.def[0]), "one with nobody opposite strikes the nearest foe's flank")


## A flank struck once is struck: the unit never circles for it again, not on a second order for the
## same foe and not once the battle is over.
func test_contact_made_is_kept_by_a_second_order_and_after_the_battle() -> void:
	var f := _line(1)
	var flanker: String = f.att[1]
	Drawn.fixed_losses(f.repo, 0)
	Drawn.order(f, "flank", flanker, "flank", f.def[0])
	Drawn.fight(f)
	assert_eq(BattleTaskSystem.current(f.state, flanker).flank.phase, "contact")
	Drawn.order(f, "again", flanker, "flank", f.def[0])
	assert_eq(BattleTaskSystem.current(f.state, flanker).flank.phase, "contact")
	f.state.battles.clear()
	Regiment.edit_of(f.state, f.def[0]).y_m += 1000
	f.state.day += 1
	BattleTaskSystem.track_day(f.repo, f.state)
	assert_ne(f.state.regiments[flanker].order, ArmySystem.ORDER_MARCH)


func test_hand_derived_route_chooses_reachable_side_and_rejects_severed_ground() -> void:
	var repo := SuiteData.repo()
	repo.balance["army_march_grid_px"] = 1
	var slopes := PackedByteArray()
	slopes.resize(20 * 20)
	slopes.fill(0)
	# Target (1000,1000), facing west: first side is north (1000,900).
	# Block that endpoint. South is reachable by two 100+500 metre legs.
	slopes[9 * 20 + 10] = MarchPath.WATER
	MarchPath.use(repo, MarchPath.build(repo, 20, 20, 100, slopes))
	var known := {"x_m": 1000, "y_m": 1000, "radius_m": 0, "facing_deg": 180}
	var path := BattleTaskSystem.flank_route(repo, Vector2i(500, 1000), known)
	assert_false(path.is_empty())
	if not path.is_empty():
		assert_eq(path.back(), Vector2i(1000, 1100))
		assert_eq(int(MarchRoute.length_from(Vector2i(500, 1000), path)), 600)
	# Neither side is on the recipient's connected land component.
	for y: int in 20:
		slopes[y * 20 + 7] = MarchPath.WATER
	MarchPath.use(repo, MarchPath.build(repo, 20, 20, 100, slopes))
	assert_eq(BattleTaskSystem.flank_route(repo, Vector2i(500, 1000), known), [])
	MarchPath.forget()


func test_unseen_position_and_facing_cannot_change_known_route_or_search() -> void:
	var f := _fixture()
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "flank").status, "received")
	f.state.battles.clear()
	BattleTaskSystem.track_day(f.repo, f.state)
	var first := BattleTaskSystem.current(f.state, f.a)
	assert_eq(int(first.flank.known.facing_deg), 180)
	assert_eq(int(first.flank.known.radius_m), 1500, "half a block")
	assert_eq(int(f.state.regiments[f.a].dest_x_m), BASE.x)
	assert_eq(int(f.state.regiments[f.a].dest_y_m), BASE.y - SIDE_M)
	assert_eq(first.flank.path_m.back(), [BASE.x + AHEAD_M, BASE.y - SIDE_M])
	Regiment.edit_of(f.state, f.enemy).x_m = BASE.x + 50000
	Regiment.edit_of(f.state, f.enemy).facing_deg = 0
	f.state.day += 1
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(f.state.to_dict())))
	Regiment.edit_of(restored, f.enemy).x_m = BASE.x + 90000
	Regiment.edit_of(restored, f.enemy).facing_deg = 90
	BattleTaskSystem.track_day(f.repo, f.state)
	BattleTaskSystem.track_day(f.repo, restored)
	assert_eq(BattleTaskSystem.current(f.state, f.a), BattleTaskSystem.current(restored, f.a))
	assert_eq(f.state.regiments[f.a].to_dict(), restored.regiments[f.a].to_dict())
	assert_eq(BattleTaskSystem.current(f.state, f.a).flank.known, first.flank.known)
	var task := BattleTaskSystem.current(f.state, f.a)
	var last: Array = task.flank.path_m.back()
	Play.place(f.repo, f.state, f.a, Vector2i(int(last[0]), int(last[1])), ArmySystem.ORDER_GARRISON)
	# Simulate having walked every saved corner; search starts at the side point.
	f.state.unit_tasks[f.a].orders.flank.flank.path_m = []
	f.state.day += 1
	BattleTaskSystem.track_day(f.repo, f.state)
	assert_eq(BattleTaskSystem.current(f.state, f.a).track.phase, "search")
	f.state.day += int(f.repo.bal("battle_search_days")) + 1
	BattleTaskSystem.track_day(f.repo, f.state)
	assert_eq(BattleTaskSystem.current(f.state, f.a).status, "search_failed")


## Whole days of the game with the order delivered by its courier, one branch through a save.
func test_actual_day_delivery_json_and_retry_strike_the_same_flank() -> void:
	var f := _line(1)
	var flanker: String = f.att[1]
	Drawn.fixed_losses(f.repo, 0)
	f.battle.conduct.actions.att.kind = "hold"
	assert_eq(BattleTaskSystem.issue_task(f.repo, f.state, {"id": "flank", "unit": flanker, "battle_id": Drawn.ID,
		"task": "flank", "target_unit": f.def[0]}).status, "pending")
	var courier := {"target": flanker}
	var order := {"action_code": "BATTLE_TASK", "unit_task_id": "flank"}
	assert_eq(CourierSystem.deliver_one(f.repo, f.state, courier, order).type, "delivered")
	var received: Dictionary = f.state.unit_tasks.duplicate(true)
	CourierSystem.deliver_one(f.repo, f.state, courier, order)
	assert_eq(f.state.unit_tasks, received)
	f.state.day += 1
	var restored := Drawn.roundtrip(f.state)
	for state: GameState in [f.state, restored]:
		assert_eq(Play.day(TickEngine.new(f.repo), state, true).status, "complete")
		assert_eq(BattleSystem.battle_by_id(state, Drawn.ID).rounds, 1)
		assert_eq(BattleTaskSystem.current(state, flanker).flank.phase, "contact")
	assert_eq(SaveLoad.state_hash(f.state), SaveLoad.state_hash(restored))
	var battle := BattleSystem.battle_by_id(f.state, Drawn.ID)
	BattleDeployment.deploy_day(f.repo, f.state, battle)
	# DayResolution publishes a candidate; always use its current battle object.
	var after: Dictionary = f.state.to_dict()
	BattleDeployment.deploy_day(f.repo, f.state, battle)
	assert_eq(f.state.to_dict(), after)


func test_failed_round_keeps_its_flank_through_a_change_of_line_and_json_retry() -> void:
	var f := _line(1)
	var flanker: String = f.att[1]
	Drawn.fixed_losses(f.repo, 100)
	Drawn.order(f, "flank", flanker, "flank", f.def[0])
	var spoilt := Drawn.spoil(f.state, f.def[0])
	assert_true(BattleSystem.fight(f.repo, f.state, f.battle, []).has("error"))
	var pending: Dictionary = f.battle.pending_round.duplicate(true)
	assert_eq(pending.pairs[0].att_flank, [flanker])
	var draw: Dictionary = f.state.rng.to_dict()
	var cell: Dictionary = f.battle.ground.cells[flanker].duplicate()
	BattleLines.release(f.battle, flanker)
	assert_true(BattleSystem.fight(f.repo, f.state, f.battle, []).has("error"))
	assert_eq(f.battle.pending_round, pending, "a change of the line cannot rewrite an uncommitted round")
	assert_eq(f.state.rng.to_dict(), draw)
	f.battle.ground.cells[flanker] = cell
	var restored := Drawn.roundtrip(f.state)
	for state: GameState in [f.state, restored]:
		Drawn.mend(state, spoilt)
		assert_false(BattleSystem.fight(f.repo, state, BattleSystem.battle_by_id(state, Drawn.ID), []).has("error"))
		assert_eq(BattleTaskSystem.current(state, flanker).flank.phase, "contact")
	assert_eq(SaveLoad.state_hash(f.state), SaveLoad.state_hash(restored))
	assert_eq(f.state.rng.to_dict(), draw)


func test_a_target_with_only_wounded_ends_the_flank() -> void:
	var f := _fixture()
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "flank").status, "received")
	f.state.battles.clear()
	assert_false(Personnel.move(f.repo, f.state, f.enemy, "fit", "wounded", 50).has("error"))
	BattleTaskSystem.track_day(f.repo, f.state)
	assert_eq(BattleTaskSystem.current(f.state, f.a).status, "completed")
	assert_eq(Units.at_m(f.repo, f.state, f.a), BASE)
	assert_ne(f.state.regiments[f.a].order, ArmySystem.ORDER_MARCH)


func test_visible_moving_column_facing_comes_from_observed_displacement() -> void:
	var f := _fixture()
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "flank").status, "received")
	f.state.battles.clear()
	Regiment.edit_of(f.state, f.enemy).unset("facing_deg")
	BattleTaskSystem.track_day(f.repo, f.state)
	Regiment.edit_of(f.state, f.enemy).y_m += 500
	f.state.day += 1
	BattleTaskSystem.track_day(f.repo, f.state)
	assert_eq(int(BattleTaskSystem.current(f.state, f.a).flank.known.facing_deg), 90)


func test_contact_in_an_old_battle_does_not_pass_to_a_new_one() -> void:
	var f := _line(1)
	var flanker: String = f.att[1]
	Drawn.fixed_losses(f.repo, 0)
	Drawn.order(f, "flank", flanker, "flank", f.def[0])
	Drawn.fight(f)
	assert_eq(BattleTaskSystem.current(f.state, flanker).flank.phase, "contact")
	f.battle.id = 9479
	assert_eq(BattleTaskSystem.flanking(f.repo, f.state, f.battle), {}, "the old order names another battle")
	Drawn.order(f, "new-battle", flanker, "flank", f.def[0])
	assert_ne(BattleTaskSystem.current(f.state, flanker).get("flank", {}).get("phase", ""), "contact")
	assert_eq(BattleTaskSystem.flanking(f.repo, f.state, f.battle), {flanker: f.def[0]})


func test_field_side_route_uses_saved_substep_budget_and_json_continuity() -> void:
	var f := _fixture()
	Regiment.edit_of(f.state, f.enemy).x_m = BASE.x + 8000
	assert_eq(CourierSystem.deliver_one(f.repo, f.state, {"target": f.a},
		{"action_code": "BATTLE_TASK", "unit_task_id": "flank"}).type, "delivered")
	f.state.battles.clear()
	Regiment.edit_of(f.state, f.a).unset("camp_state")
	Regiment.edit_of(f.state, f.a).march.unset("departure")
	BattleTaskSystem.track_day(f.repo, f.state)
	assert_eq(int(f.state.regiments[f.a].dest_x_m), BASE.x)
	assert_eq(int(f.state.regiments[f.a].dest_y_m), BASE.y - SIDE_M)
	f.state.day_resolution = DayResolution.begin(f.state.day, false, f.state.absolute_day(), 4)
	f.state.day_resolution["march_entries"] = {f.a: f.state.regiments[f.a].to_dict()}
	f.state.day_resolution["march_budgets"] = {f.a: 80}
	ArmyMarch.march_day_saved(f.repo, f.state, 4, 0, f.state.day_resolution.march_entries, f.state.day_resolution.march_budgets)
	assert_eq(Units.at_m(f.repo, f.state, f.a), BASE + Vector2i(0, -20), "80 / 4 = 20 m, across the front first")
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(f.state.to_dict())))
	for state: GameState in [f.state, restored]:
		ArmyMarch.march_day_saved(f.repo, state, 4, 1, state.day_resolution.march_entries, state.day_resolution.march_budgets)
		assert_eq(Units.at_m(f.repo, state, f.a), BASE + Vector2i(0, -40))
	assert_eq(SaveLoad.state_hash(f.state), SaveLoad.state_hash(restored))
	var floats: Array = []
	Play.floats_in(BattleTaskSystem.current(restored, f.a).flank, "flank", floats)
	assert_eq(floats, [], "saved approach contains whole geometry and path coordinates")
