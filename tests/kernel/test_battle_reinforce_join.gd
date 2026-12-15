extends GutTest
## A reinforcement joins a live field battle (spec 2026-12-03-battle-standoff-and-lanes-design.md
## rule 2): within battle_contact_km of a foe it is admitted at its side's line end
## with real unit footprints (rows ~9.6 km wide), forms there and stands off first.
const SuiteData := preload("res://tests/suite_data.gd")

func _fixture() -> Dictionary:
	var repo := SuiteData.with_standoff(SuiteData.open_country(SuiteData.repo()))
	var state := SuiteData.campaign(repo, 9447)
	state.town_seat.clear()
	var codes := state.regiments.keys()
	codes.sort()
	codes = codes.filter(func(c: String) -> bool:
		return BattleRanged.share(repo, state, c) == 0 and ArmySystem.fit_count(repo, state, c) > 0 \
			and Units.can_fight(repo, state, c))
	var a := String(codes[0])
	var b := String(codes[1])
	var enemy := String(state.foes.keys()[0])
	# everyone else far away, so only these three can meet
	for table: Dictionary in [state.regiments, state.foes]:
		var i := 0
		var row_y := 500000 if table == state.regiments else -500000
		for code: String in table:
			if code in [a, b, enemy]: continue
			i += 1
			table[code]["x_m"] = 500000 + i * 30000
			table[code]["y_m"] = row_y
			table[code]["order"] = ArmySystem.ORDER_STANDBY
	for code: String in [a, b, enemy]:
		var e := Units.record(state, code)
		e["order"] = ArmySystem.ORDER_STANDBY
		e.erase("dest_x_m")
		e.erase("dest_y_m")
	state.regiments[a]["x_m"] = 12000
	state.regiments[a]["y_m"] = 0
	state.regiments[b]["x_m"] = 300000
	state.regiments[b]["y_m"] = 0
	state.foes[enemy]["x_m"] = 0
	state.foes[enemy]["y_m"] = 0
	var battle := {"id": 9447, "att": [a], "def": [enemy], "rounds": 0,
		"town": "", "place_x_m": 6000, "place_y_m": 0,
		"actions": {"att": {"kind": "hold"}, "def": {"kind": "hold"}}}
	state.battles = [battle]
	BattleFormation.ensure(battle)
	assert_true(BattleGroups.refresh(repo, state, battle), "the founders admitted")
	var f := {"repo": repo, "state": state, "a": a, "b": b, "enemy": enemy, "battle": battle}
	for i in 8:
		_day(f)
	assert_gt(_formed(f, a), 0, "the founders formed on their lines")
	assert_gt(_formed(f, enemy), 0)
	return f

func _day(f: Dictionary) -> void:
	f.state.day += 1
	BattleDeployment.deploy_day(f.repo, f.state, f.battle)

func _at(f: Dictionary, code: String) -> Vector2i:
	return Units.at_m(f.repo, f.state, code)

func _formed(f: Dictionary, code: String) -> int:
	return int(f.battle.get("formed_day", {}).get(code, -1))

## The attackers face -x: a unit's front surface is its lowest row x less its piece radius.
func _front(f: Dictionary, code: String) -> int:
	var radius := int(BattleGroups.piece(f.repo, f.state, code).radius_m)
	var low := 1 << 40
	for row: Dictionary in f.battle.groups[code]: low = mini(low, int(row.x_m) - radius)
	return low

## Stand `b` `metres` from the enemy's anchor, behind its own side's line and off to +y.
func _arrive(f: Dictionary, metres: int) -> void:
	var foe := _at(f, f.enemy)
	var dir := Vector2(1, 1).normalized()
	var at := foe + Vector2i((dir * metres).round())
	f.state.regiments[f.b]["x_m"] = at.x
	f.state.regiments[f.b]["y_m"] = at.y


func test_reinforcement_within_contact_reach_joins_at_the_line_end() -> void:
	var f := _fixture()
	var reach := int(round(f.repo.bal("battle_contact_km") * 1000.0))
	_arrive(f, reach - 200)
	var held_a := _at(f, f.a)
	var rows_a: Array = f.battle.groups[f.a].duplicate(true)
	BattleContacts.detect_contacts(f.repo, f.state)
	assert_eq(f.state.battles.size(), 1, "no second battle")
	assert_true(f.b in f.battle.att, "the same-side unit joined the running battle")
	assert_eq(_at(f, f.a), held_a, "a formed unit never shifts for the newcomer")
	assert_eq(f.battle.groups[f.a], rows_a, "nor do its rows")
	var t: Dictionary = BattleDeployment.deployment(f.repo, f.state, f.battle)
	assert_eq(_at(f, f.b), t[f.b], "admitted on its own line-end target")
	assert_almost_eq(_front(f, f.b), _front(f, f.a), 1, "dressed on its side's line (front surfaces level)")
	assert_gt(t[f.b].y, held_a.y, "at the end nearer the way it came (+y)")
	assert_true(BattleGroups.placement(f.repo, f.state, f.battle).ok, "no row overlaps")
	# it forms there on the next deployment day, then stands off its own days
	_day(f)
	var formed := _formed(f, f.b)
	assert_eq(formed, f.state.absolute_day(), "formed the first day it stands on its place")
	assert_true(f.battle.line_slot_m.has(f.b), "its place is saved")
	assert_false(Msg.is_blank(BattleDeployment.standing_off(f.repo, f.state, f.battle, f.b)), "standing off before it fights")
	var task := BattleTaskSystem.combat_action(f.repo, f.state, f.battle, f.b)
	assert_eq(task.kind, "hold")
	f.state.day += int(f.repo.bal("battle_standoff_days"))
	assert_true(Msg.is_blank(BattleDeployment.standing_off(f.repo, f.state, f.battle, f.b)), "clear once its own stand-off ends")


## Stand `b` `beyond` metres past the battle's outermost row along +y (nothing nearer).
func _past_rows(f: Dictionary, beyond: int) -> void:
	var edge := {"x_m": 0, "y_m": -(1 << 40)}
	for unit: String in f.battle.groups:
		for row: Dictionary in f.battle.groups[unit]:
			if int(row.y_m) > int(edge.y_m): edge = row
	f.state.regiments[f.b]["x_m"] = int(edge.x_m)
	f.state.regiments[f.b]["y_m"] = int(edge.y_m) + beyond

func test_reinforcement_at_contact_reach_of_a_row_joins() -> void:
	var f := _fixture()
	_past_rows(f, int(round(f.repo.bal("battle_contact_km") * 1000.0)))
	BattleContacts.detect_contacts(f.repo, f.state)
	assert_true(f.b in f.battle.att, "inclusive reach to the battle's nearest row: it joins")

func test_reinforcement_beyond_contact_reach_does_not_join() -> void:
	var f := _fixture()
	_past_rows(f, int(round(f.repo.bal("battle_contact_km") * 1000.0)) + 1)
	BattleContacts.detect_contacts(f.repo, f.state)
	assert_false(f.b in f.battle.att, "a metre too far: it does not join")
	assert_eq(f.state.battles.size(), 1)


func test_joined_state_survives_json() -> void:
	var f := _fixture()
	_arrive(f, int(round(f.repo.bal("battle_contact_km") * 1000.0)) - 200)
	BattleContacts.detect_contacts(f.repo, f.state)
	_day(f)
	assert_true(f.b in f.battle.att)
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(f.state.to_dict())))
	var battle: Dictionary = back.battles[0]
	assert_true(f.b in battle.att)
	assert_eq(int(battle.formed_day[f.b]), _formed(f, f.b))
	assert_eq(Units.at_m(f.repo, back, f.b), _at(f, f.b))
	assert_eq(BattleDeployment.standing_off(f.repo, back, battle, f.b), BattleDeployment.standing_off(f.repo, f.state, f.battle, f.b))
	assert_eq(battle.groups[f.b].size(), f.battle.groups[f.b].size())


func test_marching_reinforcement_reaches_and_joins() -> void:
	# The column marches at the battle from behind its own line; march clearance halts
	# it before the deployed rows, and from there it must still be admitted.
	var f := _fixture()
	var behind := _at(f, f.a) + Vector2i(30000, 6000)
	f.state.regiments[f.b]["x_m"] = behind.x
	f.state.regiments[f.b]["y_m"] = behind.y
	ArmyRoute.set_march_m(f.repo, f.state, f.b, Vector2i(int(f.battle.place_x_m), int(f.battle.place_y_m)), [], true)
	for i in 20:
		if f.b in f.battle.att: break
		ArmyMarch.march_day(f.repo, f.state)
		BattleContacts.detect_contacts(f.repo, f.state)
	assert_eq(f.state.battles.size(), 1, "no second battle")
	assert_true(f.b in f.battle.att, "the column that marched in joined")


## --- a siege holds its units at their posts --------------------------------------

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
			var e: Dictionary = f.state.foes[code]
			e["x_m"] = at.x
			e["y_m"] = at.y
			e["order"] = ArmySystem.ORDER_GARRISON
			f.state.ai_hosts[host].merge({"mode": "SIEGE", "target_kind": "town", "target_id": town,
				"deployment": {"complete": true}}, true)
			SiegeRecord.ensure_for(f.repo, f.state, host, false)
			assert_true(SiegeSystem.besieged(f.repo, f.state, town), "the town is besieged")
			return code
	fail_test("the pack has a host with a second column")
	return ""

func test_a_besieging_host_column_is_not_drawn_off_its_siege() -> void:
	var f := _fixture()
	_past_rows(f, int(round(f.repo.bal("battle_contact_km") * 1000.0)))
	var post := _at(f, f.b)
	f.state.regiments[f.b]["x_m"] = 300000
	var besieger := _besieger(f, _town_at(f, true, post), post)
	BattleContacts.detect_contacts(f.repo, f.state)
	assert_true(BattleSystem.battle_of(f.state, besieger).is_empty(), "it keeps the siege")
	for host: String in f.state.ai_hosts: f.state.ai_hosts[host]["mode"] = "ADVANCE"
	BattleContacts.detect_contacts(f.repo, f.state)
	assert_true(besieger in f.battle.def, "with no siege to keep, the same column joins")

func test_a_crown_besieger_is_not_drawn_off_its_siege() -> void:
	var f := _fixture()
	_past_rows(f, int(round(f.repo.bal("battle_contact_km") * 1000.0)))
	f.state.regiments[f.b]["order"] = ArmySystem.ORDER_GARRISON
	var id := SiegeRecord.open_siege(f.repo, f.state, _town_at(f, false, _at(f, f.b)),
		f.repo.resolve_realm("player_realm"), false)
	f.state.sieges[id]["units"] = [f.b]
	BattleContacts.detect_contacts(f.repo, f.state)
	assert_false(f.b in f.battle.att, "it keeps the siege")
	f.state.sieges.clear()
	BattleContacts.detect_contacts(f.repo, f.state)
	assert_true(f.b in f.battle.att, "with no siege to keep, the same unit joins")

func test_a_besieged_garrison_leaves_only_by_order() -> void:
	var f := _fixture()
	_past_rows(f, int(round(f.repo.bal("battle_contact_km") * 1000.0)))
	var camp := _at(f, f.b)
	var town := _town_at(f, true, camp)
	f.state.town_seat.clear()
	f.state.regiments[f.b]["camp_town"] = town
	var besieger := _besieger(f, town, camp + Vector2i(0, 4500))
	assert_eq(ArmyGround.garrison_town(f.repo, f.state, f.b), town, "camped by the town, not on its seat")
	BattleContacts.detect_contacts(f.repo, f.state)
	assert_true(BattleSystem.battle_of(f.state, f.b).is_empty(), "the camp stays with its town")
	# the king's order to march out is a sortie: it meets the besiegers on the field
	f.state.regiments[f.b]["order"] = ArmySystem.ORDER_MARCH
	BattleContacts.detect_contacts(f.repo, f.state)
	var fight := BattleSystem.battle_of(f.state, f.b)
	assert_false(fight.is_empty(), "marching out, it fights")
	assert_true(besieger in (fight.get("att", []) as Array) + (fight.get("def", []) as Array), "against the besieger")
