extends GutTest
## Who comes into a field battle and where: a contact starts one unless no way lies between the two,
## a free unit within battle_contact_km of a unit in it joins its side and takes an empty cell, and
## a side holds battle_max_units still fighting. After a draw the two let go of each other.
const SuiteData := preload("res://tests/suite_data.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")
const BattleScenario := preload("res://tests/fixtures/battle_scenario.gd")

const FAR := Vector2i(900000, 900000)


## Foot of the crown's (`mine`) and the raiders' (`foes`), all standing far off but the crown's `a`,
## who marched on `enemy` at the origin and stands `apart_m` east of him. No battle yet.
func _meeting(apart_m := 4000) -> Dictionary:
	var repo := SuiteData.with_standoff(SuiteData.open_country(SuiteData.repo()))
	var state := SuiteData.campaign(repo, 9447)
	state.town_seat.clear()
	state.tick = 1
	state.day = 5
	var f := {"repo": repo, "state": state, "mine": [], "foes": []}
	for pair: Array in [["mine", state.regiments], ["foes", state.foes]]:
		var codes: Array = pair[1].keys()
		codes.sort()
		for code: String in codes:
			var entry := Regiment.edit_of(state, code)
			entry.order = ArmySystem.ORDER_STANDBY
			entry.camp_town = ""
			entry.supplies = 400000
			entry.morale = 100
			var i: int = f[pair[0]].size() + 1
			_stand(f, code, FAR + Vector2i(i * 30000, 0 if pair[0] == "mine" else 300000))
			if Units.can_fight(repo, state, code):
				f[pair[0]].append(code)
	f.merge({"a": f.mine[0], "b": f.mine[1], "enemy": f.foes[0]})
	for code: String in f.mine.slice(0, 8) + [f.enemy]:
		_foot(f, code)
	_stand(f, f.a, Vector2i(apart_m, 0))
	_stand(f, f.enemy, Vector2i.ZERO)
	Regiment.edit_of(state, f.a).order = ArmySystem.ORDER_MARCH
	return f


## Their battle, with both sides holding in their cells: `a` at (9000, 0), `enemy` at (3000, 0).
func _fixture() -> Dictionary:
	var f := _meeting(12000)
	assert_true(BattleContacts.start_battle(f.repo, f.state, f.a, f.enemy, "", []))
	f["battle"] = f.state.battles[0]
	f.battle.att.order = Battle.Order.new("hold")
	f.battle.def.order = Battle.Order.new("hold")
	for i: int in 3:
		_day(f)
	assert_eq(_at(f, f.a), Vector2i(9000, 0), "the founders stand in their cells")
	assert_eq(_at(f, f.enemy), Vector2i(3000, 0))
	return f


func _foot(f: Dictionary, code: String) -> void:
	for arm: String in f.repo.world_table("military", "unit_types"):
		Unit.edit_of(f.state, code).set_men(arm, 0)
	Unit.edit_of(f.state, code).is_royal = false
	Unit.edit_of(f.state, code).infantry = 500
	assert_true(Personnel.replace(f.repo, f.state, code, 500).is_ok())


func _stand(f: Dictionary, code: String, at: Vector2i) -> void:
	var entry := Regiment.edit_of(f.state, code)
	entry.x_m = at.x
	entry.y_m = at.y


func _day(f: Dictionary) -> void:
	f.state.day += 1
	BattleDeployment.deploy_day(f.repo, f.state, f.battle)


func _at(f: Dictionary, code: String) -> Vector2i:
	return Units.at_m(f.repo, f.state, code)


func _formed(f: Dictionary, code: String) -> int:
	return int(f.battle.ground.formed_day.get(code, -1))


func _reach(f: Dictionary) -> int:
	return int(round(f.repo.bal("battle_contact_km") * 1000.0))


## `b` stands `beyond` metres past the battle's nearest unit along +y.
func _past_line(f: Dictionary, beyond: int) -> void:
	_stand(f, f.b, _at(f, f.a) + Vector2i(0, beyond))


## Ground of 1000 m cells, twenty by three, water where `wet` says so (column, row).
func _ground(f: Dictionary, wet: Callable) -> void:
	var bytes := PackedByteArray()
	for row: int in 3:
		for column: int in 20:
			bytes.append(255 if wet.call(column, row) else 0)
	f.repo.balance["army_march_grid_px"] = 1.0
	MarchPath.use(f.repo, MarchPath.build(f.repo, 20, 3, 1000, bytes))


func _of_kind(events: Array, kind: String) -> Array:
	return events.filter(func(e: Dictionary) -> bool: return e["kind"] == kind)


# --- a contact ---

func test_a_crowded_or_narrow_place_still_starts_a_battle() -> void:
	var crowded := _meeting()
	for code: String in crowded.mine.slice(1, 8):
		_stand(crowded, code, Vector2i(2000, 0))
	assert_eq(_of_kind(BattleContacts.prepare_day(crowded.repo, crowded.state), "start").size(), 1)
	assert_eq(crowded.state.battles.size(), 1)
	assert_false(BattleSystem.battle_of(crowded.state, crowded.enemy) == null)
	# A dyke one cell wide through water: only the middle file is open.
	var narrow := _meeting()
	_stand(narrow, narrow.a, Vector2i(11500, 1500))
	_stand(narrow, narrow.enemy, Vector2i(7500, 1500))
	_ground(narrow, func(_column: int, row: int) -> bool: return row != 1)
	assert_eq(_of_kind(BattleContacts.prepare_day(narrow.repo, narrow.state), "start").size(), 1)
	narrow["battle"] = BattleSystem.battle_of(narrow.state, narrow.a)
	assert_eq(narrow.battle.ground.cells, {narrow.a: {"line": 0, "file": 0}, narrow.enemy: {"line": 0, "file": 0}})
	narrow.battle.att.order = Battle.Order.new("attack")
	narrow.battle.def.order = Battle.Order.new("hold")
	for i: int in 2:
		_day(narrow)
	assert_eq(BattleEngagement.pairs(narrow.repo, narrow.state, narrow.battle).size(), 1, "and it is fought there")
	MarchPath.forget()


func test_no_way_between_them_starts_none() -> void:
	var f := _meeting()
	_stand(f, f.a, Vector2i(11500, 1500))
	_stand(f, f.enemy, Vector2i(7500, 1500))
	_ground(f, func(column: int, _row: int) -> bool: return column == 9)
	var told := _of_kind(BattleContacts.prepare_day(f.repo, f.state), "declined")
	assert_eq(told.size(), 1)
	assert_eq(told[0].reason, Msg.diag("battle_contacts.no_way_between"))
	assert_eq(told[0].att + told[0].def, [f.a, f.enemy])
	assert_eq(f.state.battles, [])
	assert_eq(Units.record(f.state, f.a).order, ArmySystem.ORDER_MARCH, "nobody is halted")
	assert_eq(BattleContacts.prepare_day(f.repo, f.state), [], "told once a day")
	f.state.day += 1
	assert_eq(BattleContacts.prepare_day(f.repo, f.state), [], "and once for as long as they stand there")
	f.state.day += 2
	assert_eq(_of_kind(BattleContacts.prepare_day(f.repo, f.state), "declined").size(), 1, "a day's gap makes it another meeting")
	assert_eq(f.state.battles, [])
	MarchPath.forget()


# --- a reinforcement ---

func test_a_joiner_takes_an_empty_cell() -> void:
	var f := _fixture()
	_past_line(f, _reach(f) - 200)
	var cells: Dictionary = f.battle.ground.cells.duplicate(true)
	BattleContacts.detect_contacts(f.repo, f.state)
	assert_eq(f.state.battles.size(), 1, "no second battle")
	assert_true(f.b in f.battle.att.units, "the same-side unit joined the running battle")
	assert_eq(BattleLines.cell_of(f.battle, f.b), {"line": BattleCells.FRONT, "file": -1}, "the next file of the front")
	f.battle.ground.cells.erase(f.b)
	assert_eq(f.battle.ground.cells, cells, "a formed unit keeps its cell")
	BattleDeployment.lay_out(f.repo, f.state, f.battle)
	for i: int in 3:
		_day(f)
	assert_eq(_at(f, f.a), Vector2i(9000, 0), "nor does it shift for the newcomer")
	assert_eq(_at(f, f.b), Vector2i(9000, -3100), "dressed on its side's line, a cell and a lane aside")


func test_a_joiner_before_the_lines_close_stands_off_its_own_day() -> void:
	var f := _fixture()
	_stand(f, f.b, Vector2i(9000, -4000))
	BattleContacts.detect_contacts(f.repo, f.state)
	assert_true(f.b in f.battle.att.units)
	_day(f)
	assert_eq(_formed(f, f.b), f.state.absolute_day(), "formed the day it stands in its cell")
	assert_false(Msg.is_blank(BattleDeployment.standing_off(f.repo, f.state, f.battle, f.b)), "standing off before it fights")
	assert_eq(BattleTaskSystem.combat_action(f.repo, f.state, f.battle, f.b).kind, "hold")
	f.state.day += int(f.repo.bal("battle_standoff_days"))
	assert_true(Msg.is_blank(BattleDeployment.standing_off(f.repo, f.state, f.battle, f.b)), "clear once its own stand-off ends")


func test_reinforcement_at_contact_reach_of_a_unit_joins() -> void:
	var f := _fixture()
	_past_line(f, _reach(f))
	BattleContacts.detect_contacts(f.repo, f.state)
	assert_true(f.b in f.battle.att.units, "inclusive reach to the battle's nearest unit: it joins")


func test_reinforcement_beyond_contact_reach_does_not_join() -> void:
	var f := _fixture()
	_past_line(f, _reach(f) + 1)
	BattleContacts.detect_contacts(f.repo, f.state)
	assert_false(f.b in f.battle.att.units, "a metre too far: it does not join")
	assert_eq(f.state.battles.size(), 1)


func test_joined_state_survives_json() -> void:
	var f := _fixture()
	_past_line(f, _reach(f) - 200)
	BattleContacts.detect_contacts(f.repo, f.state)
	for i: int in 3:
		_day(f)
	assert_gt(_formed(f, f.b), 0)
	var back := BattleScenario.roundtrip(f.state)
	assert_eq(back.battles[0].to_dict(), f.battle.to_dict())
	assert_eq(Units.at_m(f.repo, back, f.b), _at(f, f.b))
	assert_eq(BattleDeployment.standing_off(f.repo, back, back.battles[0], f.b),
		BattleDeployment.standing_off(f.repo, f.state, f.battle, f.b))


func test_marching_reinforcement_reaches_and_joins() -> void:
	# The column marches at the battle from behind its own line; march clearance halts
	# it before the blocks there, and from there it must still be admitted.
	var f := _fixture()
	_stand(f, f.b, _at(f, f.a) + Vector2i(30000, 6000))
	ArmyRoute.set_march_m(f.repo, f.state, f.b, Vector2i(int(f.battle.spot.place_x_m), int(f.battle.spot.place_y_m)), [], true)
	for i: int in 20:
		if f.b in f.battle.att.units:
			break
		ArmyMarch.march_day(f.repo, f.state)
		BattleContacts.detect_contacts(f.repo, f.state)
	assert_eq(f.state.battles.size(), 1, "no second battle")
	assert_true(f.b in f.battle.att.units, "the column that marched in joined")


func test_the_cap_counts_units_still_fighting() -> void:
	var f := _fixture()
	for code: String in f.mine.slice(1, 6):
		_stand(f, code, Vector2i(11000, 0))
		assert_true(BattleContacts.join(f.repo, f.state, f.battle.id, code, "att"))
	var seventh := String(f.mine[6])
	_stand(f, seventh, Vector2i(11000, 0))
	assert_false(BattleContacts.join(f.repo, f.state, f.battle.id, seventh, "att"), "six fight: the side is full")
	Regiment.edit_of(f.state, f.b).morale = 0
	assert_eq(BattleBreak.settle(f.repo, f.state, f.battle), [f.b] as Array[String])
	assert_true(f.b in f.battle.att.units, "the broken unit is still on the field")
	assert_true(BattleContacts.join(f.repo, f.state, f.battle.id, seventh, "att"))
	assert_eq(f.battle.att.brought, f.mine.slice(0, 7), "the side has brought seven")
	assert_eq(BattleLines.cell_of(f.battle, seventh).is_empty(), false, "and the seventh holds a cell")


func test_a_beaten_side_takes_no_joiner() -> void:
	var f := _fixture()
	_past_line(f, 3000)
	BattleRetreat.mark_rout(f.repo, f.state, f.battle, "att")
	assert_false(BattleContacts.join(f.repo, f.state, f.battle.id, f.b, "att"))
	BattleContacts.detect_contacts(f.repo, f.state)
	assert_null(BattleSystem.battle_of(f.state, f.b))
	var friend := String(f.foes[1])
	assert_true(BattleContacts.join(f.repo, f.state, f.battle.id, friend, "def"), "the winners may be joined")


# --- the end ---

## A battle about to fight its last round, every one of them costing nobody anything.
func _last_round(f: Dictionary) -> void:
	f.repo.battle_outcomes.assign([{"tier": "stalemate", "eff_min": 0, "eff_max": 1000, "attacker_loss_permille": 0,
		"defender_loss_permille": 0, "wounded_share_permille": 0, "attacker_morale": 0, "defender_morale": 0, "rout": "none"}])
	for stance: Dictionary in f.repo.battle_stances.values():
		stance["retreat_odds_permille"] = 0
	f.battle.att.order = Battle.Order.new("attack")
	_day(f)
	f.battle.rounds = int(f.repo.bal("battle_max_rounds")) - 1


func test_a_draw_makes_no_contact_for_its_days() -> void:
	var f := _fixture()
	_last_round(f)
	var ends := _of_kind(BattleSystem.step_battle(f.repo, f.state, f.battle.id).events, "end")
	assert_eq(ends.map(func(e: Dictionary) -> Array: return [e.why, e.winner]), [["rounds", ""]])
	assert_eq(f.state.battles, [])
	# The attacker halts within contact of the defender instead of marching home.
	_stand(f, f.a, _at(f, f.enemy) + Vector2i(4000, 0))
	Regiment.edit_of(f.state, f.a).order = ArmySystem.ORDER_STANDBY
	var days := int(f.repo.bal("battle_disengage_days"))
	assert_eq(days, 2)
	BattleContacts.detect_contacts(f.repo, f.state)
	assert_eq(f.state.battles, [], "none on the day itself")
	for i: int in days:
		f.state.day += 1
		BattleContacts.detect_contacts(f.repo, f.state)
		assert_eq(f.state.battles, [], "none on day %d after it" % (i + 1))
	f.state.day += 1
	BattleContacts.detect_contacts(f.repo, f.state)
	assert_eq(f.state.battles.size(), 1, "still near on the third day: they fight again")


## A place of the pack with dry land for 15 km round it.
func _dry_place(f: Dictionary) -> Vector2i:
	for town: String in f.repo.burgs:
		var at := ArmyGround.town_point_m(f.repo, town)
		if [5000, 10000, 15000].all(func(radius: int) -> bool: return ArmyGround.is_dry_disc(f.repo, at, radius)):
			return at
	fail_test("the pack has such a place")
	return Vector2i.ZERO


func test_units_a_battle_left_on_one_another_open_out() -> void:
	var f := _fixture()
	var friend := String(f.foes[1])
	_foot(f, friend)
	assert_true(BattleContacts.join(f.repo, f.state, f.battle.id, f.b, "att"))
	assert_true(BattleContacts.join(f.repo, f.state, f.battle.id, friend, "def"))
	_last_round(f)
	var place := _dry_place(f)
	f.battle.spot.place_x_m = place.x
	f.battle.spot.place_y_m = place.y
	for code: String in [f.a, f.b]:
		_stand(f, code, place + Vector2i(1550, 0))
	for code: String in [f.enemy, friend]:
		_stand(f, code, place - Vector2i(1550, 0))
	BattleSystem.step_battle(f.repo, f.state, f.battle.id)
	assert_eq(f.state.battles, [], "a draw")
	var apart := 2 * ArmyGround.arm_radius(f.repo, "infantry")
	for pair: Array in [[f.a, f.b], [f.enemy, friend]]:
		assert_false(Units.within(_at(f, pair[0]), _at(f, pair[1]), apart - 1), "each stands clear of the other")
	for code: String in [f.a, f.b]:
		var entry: Regiment = Units.record(f.state, code)
		assert_eq(entry.order, ArmySystem.ORDER_MARCH, "a unit on the march sets out again")
		assert_ne(Vector2i(entry.dest_x_m, entry.dest_y_m), _at(f, code), "for where it was bound")


# --- a siege holds its units at their posts ---

## A town of the crown's (`ours`) or the raiders', moved to stand at `at`.
func _town_at(f: Dictionary, ours: bool, at: Vector2i) -> String:
	var crown: String = f.repo.resolve_realm("player_realm")
	var raiders: String = f.repo.resolve_realm("raider_realm")
	var towns: Array = f.repo.burgs.keys()
	towns.sort()
	for town: String in towns:
		if SiegeSystem.holder_of(f.repo, f.state, town) != (crown if ours else raiders): continue
		var px := ArmyRoute.metres_to_pack(f.repo, at)
		f.repo.burgs[town]["x"] = px.x
		f.repo.burgs[town]["y"] = px.y
		ArmyTerrain.forget_grids()
		return town
	fail_test("the pack has such a town")
	return ""


## A raised host's column besieging `town`, stationed at `at`; the host's others are far away.
func _besieger(f: Dictionary, town: String, at: Vector2i) -> String:
	for host: String in EnemyAi.host_codes(f.state):
		for code: String in EnemyAi.live_regiments(f.repo, f.state, host):
			if code == f.enemy: continue
			var e := Regiment.edit_of(f.state, code)
			e.x_m = at.x
			e.y_m = at.y
			e.order = ArmySystem.ORDER_GARRISON
			var mind: HostMind = f.state.ai_hosts[host]
			mind.mode = "SIEGE"
			mind.aim("town", town)
			mind.start_deployment(f.state.absolute_day())
			mind.deployment.complete = true
			Siege.ensure_for(f.repo, f.state, host, false)
			assert_true(SiegeSystem.besieged(f.repo, f.state, town), "the town is besieged")
			return code
	fail_test("the pack has a host with a second column")
	return ""


func test_a_besieging_host_column_is_not_drawn_off_its_siege() -> void:
	var f := _fixture()
	var post := _at(f, f.enemy) + Vector2i(0, _reach(f))   # beside its friend, out of the crown's contact
	var besieger := _besieger(f, _town_at(f, true, post), post)
	BattleContacts.detect_contacts(f.repo, f.state)
	assert_true(BattleSystem.battle_of(f.state, besieger) == null, "it keeps the siege")
	for host: String in f.state.ai_hosts: f.state.ai_hosts[host].mode = "ADVANCE"
	BattleContacts.detect_contacts(f.repo, f.state)
	assert_true(besieger in f.battle.def.units, "with no siege to keep, the same column joins")


func test_a_crown_besieger_is_not_drawn_off_its_siege() -> void:
	var f := _fixture()
	_past_line(f, _reach(f))
	Regiment.edit_of(f.state, f.b).order = ArmySystem.ORDER_GARRISON
	var id := Siege.open(f.repo, f.state, _town_at(f, false, _at(f, f.b)),
		f.repo.resolve_realm("player_realm"), false)
	Siege.edit_of(f.state, id).add_units([f.b])
	BattleContacts.detect_contacts(f.repo, f.state)
	assert_false(f.b in f.battle.att.units, "it keeps the siege")
	f.state.sieges.clear()
	BattleContacts.detect_contacts(f.repo, f.state)
	assert_true(f.b in f.battle.att.units, "with no siege to keep, the same unit joins")


func test_a_besieged_garrison_leaves_only_by_order() -> void:
	var f := _fixture()
	_past_line(f, _reach(f))
	var camp := _at(f, f.b)
	var town := _town_at(f, true, camp)
	f.state.town_seat.clear()
	Regiment.edit_of(f.state, f.b).camp_town = town
	var besieger := _besieger(f, town, camp + Vector2i(0, 4500))
	assert_eq(ArmyGround.garrison_town(f.repo, f.state, f.b), town, "camped by the town, not on its seat")
	BattleContacts.detect_contacts(f.repo, f.state)
	assert_true(BattleSystem.battle_of(f.state, f.b) == null, "the camp stays with its town")
	# the king's order to march out is a sortie: it meets the besiegers on the field
	Regiment.edit_of(f.state, f.b).order = ArmySystem.ORDER_MARCH
	BattleContacts.detect_contacts(f.repo, f.state)
	var fight := BattleSystem.battle_of(f.state, f.b)
	assert_false(fight == null, "marching out, it fights")
	assert_true(besieger in (fight.att.units as Array) + (fight.def.units as Array), "against the besieger")


func test_two_pairs_that_meet_at_once_fight_one_battle() -> void:
	var f := _meeting()
	_stand(f, f.b, Vector2i(4000, 3000))
	_stand(f, f.foes[1], Vector2i(0, 3000))
	BattleContacts.detect(f.repo, f.state, [])
	assert_eq(f.state.battles.size(), 1)
	var sides: Array = [f.state.battles[0].att.units.duplicate(), f.state.battles[0].def.units.duplicate()]
	for side: Array in sides:
		side.sort()
	assert_true([f.a, f.b] in sides and [f.enemy, f.foes[1]] in sides, str(sides))


func test_a_unit_kept_in_reserve_does_not_strike() -> void:
	var f := _fixture()
	_last_round(f)
	f.battle.rounds = 0
	assert_true(BattleContacts.join(f.repo, f.state, f.battle.id, f.b, "att"))
	f.battle.ground.reserves = {f.b: {"since_day": f.state.absolute_day(), "reason": "held"}}   # as the choice ev_33 "reserve" writes it
	_stand(f, f.b, BattleDeployment.cell_place(f.repo, f.state, f.battle, f.b))
	_day(f)
	var rounds: Array = BattleSystem.step_battle(f.repo, f.state, f.battle.id).events.filter(func(e: Dictionary) -> bool: return e.kind == "round")
	assert_eq(rounds.size(), 1)
	assert_false(f.b in rounds[0].att, "it waits until it is committed")


func test_a_march_out_of_a_battle_keeps_its_road() -> void:
	var f := _fixture()
	assert_true(BattleContacts.join(f.repo, f.state, f.battle.id, f.b, "att"))
	_last_round(f)
	var roster := ArmySystem.roster(f.repo, f.state)
	var place := ArmyGround.NONE   # dry ground with nobody on it
	for town: String in f.repo.burgs:
		var at := ArmyGround.town_point_m(f.repo, town) + Vector2i(0, 25000)
		if [5000, 10000, 15000].all(func(r: int) -> bool: return ArmyGround.is_dry_disc(f.repo, at, r)) \
				and not roster.keys().any(func(c: String) -> bool: return Units.within(at, Units.at_m(f.repo, f.state, c), 20000)):
			place = at
			break
	assert_ne(place, ArmyGround.NONE)
	f.battle.spot.place_x_m = place.x
	f.battle.spot.place_y_m = place.y
	_stand(f, f.enemy, place + Vector2i(2000, 0))
	for code: String in [f.a, f.b]:   # one on the other, as a battle leaves them
		_stand(f, code, place + Vector2i(9000, 0))
	var here := _at(f, f.a)
	ArmyRoute.set_march_m(f.repo, f.state, f.a, here + Vector2i(80000, 0), [here + Vector2i(30000, 40000)], true)
	var entry := Regiment.edit_of(f.state, f.a)
	entry.hold_after = Regiment.HoldAfter.new("hold", 90, 1)
	BattleSystem.step_battle(f.repo, f.state, f.battle.id)
	assert_true(BattleSystem.battle_of(f.state, f.a) == null, "it left on its order")
	assert_true(entry.march.holds("waypoints_m"), "by the way it was ordered")
	assert_true(entry.hold_after != null, "to the front it was ordered to")


func test_a_worn_unit_touching_the_foe_stays_out_of_a_battle_under_way() -> void:
	var f := _fixture()
	_stand(f, f.b, _at(f, f.enemy) + Vector2i(0, 1000))
	Regiment.edit_of(f.state, f.b).morale = int(f.repo.bal("battle_break_morale"))
	BattleContacts.detect(f.repo, f.state, [])
	assert_true(BattleSystem.battle_of(f.state, f.b) == null)
	Regiment.edit_of(f.state, f.b).morale = int(f.repo.bal("battle_break_morale")) + 1
	BattleContacts.detect(f.repo, f.state, [])
	assert_eq(BattleSystem.battle_of(f.state, f.b).id, f.battle.id)


func test_a_worn_unit_that_meets_the_foe_does_not_lose_it_for_the_friend_beside_it() -> void:
	for friend: bool in [true, false]:
		var f := _meeting()
		Regiment.edit_of(f.state, f.a).morale = int(f.repo.bal("battle_break_morale"))
		if friend:
			_stand(f, f.b, Vector2i(4000, 3000))
		BattleContacts.detect(f.repo, f.state, [])
		var battle: Battle = f.state.battles[0]
		var side := BattleRules.side_of(battle, f.a)
		assert_eq(f.b in battle.side(side).units, friend)
		assert_eq(BattleBreak.settle(f.repo, f.state, battle), [f.a] as Array[String])
		assert_eq(BattleBreak.beaten(f.repo, f.state, battle, side), not friend, "alone it is beaten")


func test_a_reserve_with_a_foe_opposite_defends_itself() -> void:
	var f := _fixture()
	f.battle.att.order = Battle.Order.new("attack")
	f.battle.def.order = Battle.Order.new("attack")
	f.battle.ground.reserves = {f.a: {"since_day": f.state.absolute_day(), "reason": "held"}}
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, f.a).kind, "hold")
	_day(f)
	var fights := BattleEngagement.pairs(f.repo, f.state, f.battle)
	assert_eq([fights.size(), fights[0].att, fights[0].def], [1, f.a, f.enemy])
	f.battle.def.order.kind = "hold"
	assert_eq(BattleEngagement.pairs(f.repo, f.state, f.battle), [] as Array[Dictionary], "it strikes nobody by itself")
