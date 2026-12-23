extends GutTest
## Representative 100-person groups and their saved whole-metre positions.
## Hand-computed: spacing 50 m, depth 40 m (data/battle/balance.csv).
const SuiteData := preload("res://tests/suite_data.gd")
const Geometry := preload("res://scripts/kernel/battle_group_geometry.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")

func _fixture() -> Dictionary:
	var repo := SuiteData.open_country(SuiteData.repo())
	# Synthetic historical rows below are 40 m apart; keep their physical fixture explicit.
	for row: Dictionary in repo.unit_footprints.values():
		row.radius_m = 20
		row.pitch_m = 80
	var state := SuiteData.summoned(repo, SuiteData.campaign(repo, 9445))
	var codes := state.regiments.keys()
	codes.sort()
	var a := String(codes[0])
	var enemy := String(state.foes.keys()[0])
	state.regiments[a]["x_m"] = 1000
	state.regiments[a]["y_m"] = 2000
	state.foes[enemy]["x_m"] = 1000
	state.foes[enemy]["y_m"] = 4000
	var battle := {"id": 9445, "att": [a], "def": [enemy], "rounds": 0,
		"town": "", "place_x_m": 1000, "place_y_m": 3000, "actions": {}}
	state.battles = [battle]
	BattleFormation.ensure(battle)
	return {"repo": repo, "state": state, "a": a, "enemy": enemy, "battle": battle}

func _counts(groups: Array) -> Array:
	return groups.map(func(x: Dictionary) -> int: return int(x.count))

func test_configured_hundred_fit_counts() -> void:
	var repo := SuiteData.repo()
	assert_eq(int(repo.bal("battle_group_size")), 100)
	assert_eq(BattleGroups.counts(101, int(repo.bal("battle_group_size"))), [100, 1] as Array[int])
	assert_eq(BattleGroups.counts(1000, int(repo.bal("battle_group_size"))).size(), 10)

func test_production_rows_fit_installed_piece_discs() -> void:
	var f := _fixture()
	f.repo = SuiteData.open_country(f.repo)
	f.repo.unit_footprints = SuiteData.repo().unit_footprints.duplicate(true)
	for code: String in [f.a, f.enemy]:
		Personnel.replace(f.repo, f.state, code, 1000)
	BattleGroups.refresh(f.repo, f.state, f.battle)
	var rows: Array = f.battle.groups[f.a]
	var footprint := Geometry.footprint(f.repo, Units.row(f.repo, f.a, f.state))
	assert_true(footprint.ok)
	assert_eq(rows.size(), 10, "Every hundred fit people keeps its full-scale figure")
	for i: int in rows.size():
		for j: int in range(i):
			var separation := Geometry.pair([rows[i].x_m, rows[i].y_m], footprint.radius_m,
				[rows[j].x_m, rows[j].y_m], footprint.radius_m, 0)
			assert_true(separation.ok and not separation.overlap, "Installed discs must not overlap")

func test_withdrawal_waits_for_actual_rows_when_anchors_are_far_apart() -> void:
	var f := _fixture()
	for code: String in [f.a, f.enemy]: Personnel.replace(f.repo, f.state, code, 100)
	var reach := int(f.repo.bal("battle_contact_km") * 1000)
	f.state.foes[f.enemy].y_m = 2000 + reach + 1000
	assert_true(BattleGroups.refresh(f.repo, f.state, f.battle))
	# A clear saved row can lie far from its anchor after deployment or a flank.
	f.battle.groups[f.enemy][0].x_m = 1000
	f.battle.groups[f.enemy][0].y_m = 2100
	assert_true(BattleGroups.placement(f.repo, f.state, f.battle).ok)
	f.state.regiments[f.a].battle_retreat = true
	f.battle.actions = {"att": {"kind": "retreat"}, "def": {"kind": "hold"}}
	var people: Dictionary = GameState.cohorts_to_dict(f.state.military_cohorts)
	var rng: Dictionary = f.state.rng.to_dict()
	var out := BattleSystem.step_battle(f.repo, f.state, int(f.battle.id))
	assert_eq(out.status, "complete")
	assert_true(f.a in f.battle.att, "An anchor outside encounter range cannot leave its actual contacting rows behind")
	assert_eq(f.state.battles.size(), 1)
	assert_eq(GameState.cohorts_to_dict(f.state.military_cohorts), people)
	assert_eq(f.state.rng.to_dict(), rng, "A quiet withdrawal creates no combat roll")


## A battle where nobody attacks, one side withdrawing and the other holding,
## ends once it has stood a full day so: the withdrawing column is let go,
## leaves the battle and keeps its march order home.
func test_a_battle_nobody_attacks_for_a_full_day_lets_the_withdrawal_go() -> void:
	var f := _fixture()
	for code: String in [f.a, f.enemy]: Personnel.replace(f.repo, f.state, code, 100)
	var reach := int(f.repo.bal("battle_contact_km") * 1000)
	f.state.foes[f.enemy].y_m = 2000 + reach + 1000
	assert_true(BattleGroups.refresh(f.repo, f.state, f.battle))
	f.battle.groups[f.enemy][0].x_m = 1000
	f.battle.groups[f.enemy][0].y_m = 2100
	assert_true(BattleGroups.placement(f.repo, f.state, f.battle).ok)
	var entry: Dictionary = f.state.regiments[f.a]
	entry.battle_retreat = true
	entry.order = ArmySystem.ORDER_MARCH
	entry.dest_x_m = 1000
	entry.dest_y_m = -20000
	f.battle.actions = {"att": {"kind": "retreat"}, "def": {"kind": "hold"}}
	var rng: Dictionary = f.state.rng.to_dict()
	var foes_of: Array = (f.battle.def as Array).duplicate()
	assert_eq(BattleSystem.step_battle(f.repo, f.state, int(f.battle.id)).status, "complete")
	assert_eq(f.state.battles.size(), 1, "a first quiet day keeps the battle: the rows are still in contact")
	f.state.day += 1
	var warrant := {"id": "wq", "battle_id": int(f.battle.id), "side": "def", "kind": "hold",
		"issued_day": f.state.absolute_day(), "params": {"regiment": f.enemy}}
	assert_eq(BattleOrders.issue(f.repo, f.state, warrant).status, "pending")
	var out := BattleSystem.step_battle(f.repo, f.state, int(f.battle.id))
	assert_eq(out.status, "complete")
	assert_eq(f.state.battles, [], "a full day with nobody attacking ends it")
	assert_eq(f.state.battle_orders["wq"].reason, Msg.make("army.warrant.battle_ended",
		{"end": Msg.make("army.warrant.end.withdrawn")}), "a warrant still pending says how it ended")
	assert_true(BattleSystem.battle_of(f.state, f.a).is_empty())
	assert_eq(String(entry.order), ArmySystem.ORDER_MARCH, "the column keeps its march home")
	assert_eq([entry.dest_x_m, entry.dest_y_m], [1000, -20000])
	assert_false(bool(entry.get("battle_retreat", false)), "it has left the battle")
	assert_eq(entry.get("let_go", []), foes_of, "kept out of contact with those it left")
	assert_eq(f.state.rng.to_dict(), rng, "no round was fought")
	var ends: Array = (out.events as Array).filter(func(e: Dictionary) -> bool: return e.kind == "end")
	assert_eq(ends.size(), 1)
	assert_eq(String(ends[0].why), "withdrawn")


func test_bent_march_synchronizes_rows_along_its_admitted_legs() -> void:
	for saved: bool in [false, true]:
		var f := _fixture()
		f.repo = SuiteData.no_clearance(f.repo)
		for code: String in [f.a, f.enemy]: Personnel.replace(f.repo, f.state, code, 100)
		f.state.foes[f.enemy].x_m = 1050
		f.state.foes[f.enemy].y_m = 2050
		assert_true(BattleGroups.refresh(f.repo, f.state, f.battle))
		var entry: Dictionary = f.state.regiments[f.a]
		entry.order = ArmySystem.ORDER_MARCH
		entry.battle_retreat = true
		entry.camp_state = {"phase": CampSystem.NONE}
		entry.erase("departure")
		entry.dest_x_m = 1100
		entry.dest_y_m = 2100
		entry.route_m = [[1100, 2000], [1100, 2100]]
		# The two 100 m legs pass 50 m from the enemy; their diagonal chord hits it.
		f.battle.groups[f.a][0].path_m = [[1000, 2000]]
		var before := SaveLoad.state_hash(f.state)
		ArmyMarch.march_ahead(f.repo, f.state, f.a, entry.duplicate(true),
			MarchClearance.clearance_blockers(f.repo, f.state))
		assert_eq(SaveLoad.state_hash(f.state), before, "Forecast must not publish row motion")
		if saved:
			ArmyMarch.march_day_saved(f.repo, f.state, 1, 0, {f.a: entry.duplicate(true)}, {f.a: 200})
		else:
			ArmyMarch.march_day(f.repo, f.state, 1, 0, true, [f.a], {f.a: 200})
		assert_eq(Units.at_m(f.repo, f.state, f.a), Vector2i(1100, 2100))
		assert_eq(f.battle.group_anchor_m[f.a], [1100, 2100])
		assert_eq(f.battle.groups[f.a][0].x_m, 1100)
		assert_eq(f.battle.groups[f.a][0].y_m, 2100)
		assert_eq(f.battle.groups[f.a][0].path_m, [[1100, 2100]])
		assert_true(BattleGroups.placement(f.repo, f.state, f.battle).ok)
		var settled := SaveLoad.state_hash(f.state)
		BattleGroups.follow_anchor(f.repo, f.state, f.battle, f.a)
		assert_eq(SaveLoad.state_hash(f.state), settled, "Repeated synchronization is inert")


func test_rejected_rigid_step_preserves_anchor_rows_paths_and_slots() -> void:
	var f := _fixture()
	f.repo = SuiteData.open_country(f.repo)
	BattleGroups.refresh(f.repo, f.state, f.battle)
	var before := SaveLoad.state_hash(f.state)
	var own: Dictionary = f.battle.groups[f.a][0]
	var enemy: Dictionary = f.battle.groups[f.enemy][0]
	BattleGroups.translate(f.repo, f.state, f.battle, f.a,
		Vector2i(int(enemy.x_m) - int(own.x_m), int(enemy.y_m) - int(own.y_m)))
	assert_eq(SaveLoad.state_hash(f.state), before, "A step through occupied enemy discs is wholly rejected")

func test_march_validates_the_complete_path_before_publishing_its_entry() -> void:
	var f := _fixture()
	BattleGroups.refresh(f.repo, f.state, f.battle)
	var entry: Dictionary = f.state.regiments[f.a]
	entry.order = ArmySystem.ORDER_MARCH
	entry.battle_retreat = true
	entry.camp_state = {"phase": CampSystem.NONE}
	entry.erase("departure")
	var own: Dictionary = f.battle.groups[f.a][0]
	var enemy: Dictionary = f.battle.groups[f.enemy][0]
	entry.dest_x_m = int(entry.x_m) + int(enemy.x_m) - int(own.x_m)
	entry.dest_y_m = int(entry.y_m) + int(enemy.y_m) - int(own.y_m)
	var origin := Vector2i(int(entry.x_m), int(entry.y_m))
	var travelled: Array = []
	assert_false(ArmyMarch.march_one(f.repo, f.state, f.a, entry, f.state.absolute_day(),
		{}, [], 1, 0, 10000, 10000, travelled))
	var at := Units.at_m(f.repo, f.state, f.a)
	var walked := at - origin
	assert_gt(Vector2(walked).length(), 0.0, "it creeps on toward the enemy's row")
	assert_true(BattleGroups.placement(f.repo, f.state, f.battle).ok, "what is published is a placement the rows allow")
	assert_lt(Vector2(walked).length(), Vector2(Vector2i(int(enemy.x_m) - int(own.x_m), int(enemy.y_m) - int(own.y_m))).length(),
		"it stops short of the enemy's row")
	assert_eq(int(travelled[0]), ceili(Vector2(walked).length()), "pursuit metres count only the step it took")
	entry = f.state.regiments[f.a]
	origin = at
	entry.dest_x_m = origin.x - 100
	entry.dest_y_m = origin.y
	assert_true(ArmyMarch.march_one(f.repo, f.state, f.a, entry, f.state.absolute_day(), {}, [], 1, 0, 100, 100))
	assert_eq(Units.at_m(f.repo, f.state, f.a), origin - Vector2i(100, 0))
	assert_true(BattleGroups.follow_anchor(f.repo, f.state, f.battle, f.a))
	assert_eq(f.battle.group_anchor_m[f.a], [entry.x_m, entry.y_m])

func test_installed_partial_rows_and_adjacent_friendly_unit_remain_disjoint() -> void:
	var f := _fixture()
	f.repo.unit_footprints = SuiteData.repo().unit_footprints.duplicate(true)
	var codes: Array = f.state.regiments.keys()
	codes.sort()
	var friend := String(codes[1])
	f.state.regiments[friend].x_m = 21000
	f.state.regiments[friend].y_m = 2000
	f.battle.att.append(friend)
	for people: int in [901, 1, 0]:
		for code: String in [f.a, f.enemy, friend]: Personnel.replace(f.repo, f.state, code, people)
		assert_true(BattleGroups.refresh(f.repo, f.state, f.battle))
		assert_true(BattleGroups.placement(f.repo, f.state, f.battle).ok)
		for code: String in [f.a, f.enemy, friend]:
			var rows: Array = f.battle.groups[code]
			assert_eq(rows.size(), BattleGroups.counts(people, 100).size())
			var total := 0
			for row: Dictionary in rows: total += int(row.count)
			assert_eq(total, people)
			if people == 0:
				assert_eq(BattleDeployment.deployment(f.repo, f.state, f.battle)[code], Units.at_m(f.repo, f.state, code))

func test_blocked_recovery_preserves_people_receipt_and_slots_until_admission() -> void:
	var f := _fixture()
	Personnel.replace(f.repo, f.state, f.a, 200)
	Personnel.move(f.repo, f.state, f.a, "fit", "wounded", 100)
	Personnel.replace(f.repo, f.state, f.enemy, 100)
	f.state.regiments[f.a].facing_deg = 90
	f.state.foes[f.enemy].y_m = 1920  # Occupies the next80m rear slot, without overlapping the existing front.
	assert_true(BattleGroups.refresh(f.repo, f.state, f.battle))
	for code: String in f.state.military_rosters: f.state.conduct_marks["recovery:" + code] = f.state.tick
	f.state.conduct_marks.erase("recovery:" + f.a)
	var frozen := SaveLoad.state_hash(f.state)
	ArmySystem.recover_month(f.repo, f.state)
	assert_eq(SaveLoad.state_hash(f.state), frozen, "A failed physical admission cannot publish recovery people or a consumed receipt")
	assert_true(BattleGroups.translate(f.repo, f.state, f.battle, f.enemy, Vector2i(-1000, 0)))
	ArmySystem.recover_month(f.repo, f.state)
	assert_gt(ArmySystem.fit_count(f.repo, f.state, f.a), 100)
	assert_eq(f.battle.groups[f.a].size(), 2)
	var recovered := SaveLoad.state_hash(f.state)
	ArmySystem.recover_month(f.repo, f.state)
	assert_eq(SaveLoad.state_hash(f.state), recovered, "A successful physical recovery is paid and consumed once")

func test_counts_table() -> void:
	assert_eq(BattleGroups.counts(0, 100), [] as Array[int])
	assert_eq(BattleGroups.counts(1, 100), [1] as Array[int])
	assert_eq(BattleGroups.counts(49, 100), [49] as Array[int])
	assert_eq(BattleGroups.counts(50, 100), [50] as Array[int])
	assert_eq(BattleGroups.counts(51, 100), [51] as Array[int])
	assert_eq(BattleGroups.counts(800, 100).size(), 8)
	assert_eq(BattleGroups.counts(1000, 100).size(), 10)
	assert_eq(BattleGroups.counts(10000, 100).size(), 100)

func test_layout_is_the_fixed_block_rotated() -> void:
	var repo := SuiteData.repo()
	# One fixed block for every unit: facing 90 (+y): across = -x
	# at 50 m, back = -y at 40 m; slots (-0.5,0), (-0.5,1), (0.5,0).
	assert_eq(BattleGroups.layout(repo, 3, Vector2i(0, 0), 90),
		[Vector2i(25, 0), Vector2i(25, -40), Vector2i(-25, 0)] as Array[Vector2i])
	assert_eq(BattleGroups.layout(repo, 1, Vector2i(10, 20), 0), [Vector2i(10, 20)] as Array[Vector2i])
	# Facing 0: across = +y at 50 m, back = -x at 40 m: (0,-25), (-40,-25), (0,25).
	assert_eq(BattleGroups.layout(repo, 3, Vector2i(0, 0), 0),
		[Vector2i(0, -25), Vector2i(-40, -25), Vector2i(0, 25)] as Array[Vector2i])

func test_full_infantry_unit_is_a_tight_five_by_two_block() -> void:
	var repo := SuiteData.repo()
	var row: Dictionary = repo.unit_footprints["infantry"]
	# pitch = 2 x 927 + unit_body_gap_m 90 = 1944; facing 0: across = +y, back = -x.
	assert_eq(int(row.pitch_m), 1944)
	var at := BattleGroups.layout(repo, 10, Vector2i.ZERO, 0, int(row.pitch_m))
	assert_eq(at, [Vector2i(0, -3888), Vector2i(-1944, -3888), Vector2i(0, -1944), Vector2i(-1944, -1944),
		Vector2i(0, 0), Vector2i(-1944, 0), Vector2i(0, 1944), Vector2i(-1944, 1944),
		Vector2i(0, 3888), Vector2i(-1944, 3888)] as Array[Vector2i])
	var rows: Array = at.map(func(p: Vector2i) -> Dictionary: return {"x_m": p.x, "y_m": p.y})
	var bounds := BattleGroupGeometry.envelope(rows, 927)
	# 4 x 1944 + 2 x 927 = 9630 across; 1944 + 1854 = 3798 deep; neighbours 90 m apart.
	assert_eq([bounds.depth_m, bounds.width_m], [9630, 3798])
	# Edge to edge is exactly the 90 m gap: out of reach at 89, in reach at 90.
	assert_false(BattleGroupGeometry.pair([0, 0], 927, [0, 1944], 927, 0).overlap)
	assert_false(BattleGroupGeometry.pair([0, 0], 927, [0, 1944], 927, 89).in_reach)
	assert_true(BattleGroupGeometry.pair([0, 0], 927, [0, 1944], 927, 90).in_reach)

func test_every_footprint_pitch_is_its_diameter_plus_the_gap() -> void:
	var repo := SuiteData.repo()
	var gap := int(repo.bal("unit_body_gap_m"))
	assert_eq(gap, 90)
	for arm: String in repo.unit_footprints:
		var row: Dictionary = repo.unit_footprints[arm]
		assert_eq(int(row.pitch_m), 2 * int(row.radius_m) + gap, arm)

func test_refresh_groups_follow_fit_count() -> void:
	var f := _fixture()
	Personnel.replace(f.repo, f.state, f.a, 240)
	BattleGroups.refresh(f.repo, f.state, f.battle)
	var g: Array = f.battle.groups[f.a]
	assert_eq(_counts(g), [100, 100, 40])
	assert_eq(g.map(func(x: Dictionary) -> String: return String(x.role)), ["front", "reserve", "front"])
	assert_eq(int(f.battle.group_facing[f.a]), 90)
	assert_eq(int(f.battle.group_facing[f.enemy]), 270)
	Personnel.move(f.repo, f.state, f.a, "fit", "dead", 60)
	BattleGroups.refresh(f.repo, f.state, f.battle)
	assert_eq(_counts(f.battle.groups[f.a]), [100, 80])

func test_save_roundtrip_and_old_battle_migrates() -> void:
	var f := _fixture()
	BattleGroups.refresh(f.repo, f.state, f.battle)
	var back: Dictionary = JSON.parse_string(JSON.stringify(f.battle))
	assert_eq(int(back.group_facing[f.a]), 90)
	assert_eq(back.groups[f.a].size(), f.battle.groups[f.a].size())
	assert_eq(int(back.groups[f.a][0].x_m), int(f.battle.groups[f.a][0].x_m))
	f.battle.erase("groups")
	f.battle.erase("group_facing")
	BattleGroups.refresh(f.repo, f.state, f.battle)
	assert_true(f.battle.groups.has(f.a))

func test_departed_unit_loses_its_entry() -> void:
	var f := _fixture()
	BattleGroups.refresh(f.repo, f.state, f.battle)
	f.battle.def.clear()
	BattleGroups.refresh(f.repo, f.state, f.battle)
	assert_false(f.battle.groups.has(f.enemy))

func _points(rows: Array) -> Array:
	return rows.map(func(row: Dictionary) -> Vector2i: return Vector2i(int(row.x_m), int(row.y_m)))

func test_refresh_keeps_physical_rows() -> void:
	var f := _fixture()
	Personnel.replace(f.repo, f.state, f.a, 100)
	f.battle["groups"] = {f.a: [
		{"count": 50, "role": "front", "x_m": 200, "y_m": 200, "path_m": [[210, 200]]},
		{"count": 50, "role": "reserve", "x_m": 160, "y_m": 200}]}
	BattleGroups.refresh(f.repo, f.state, f.battle)
	assert_eq(_points(f.battle.groups[f.a]), [Vector2i(200, 200), Vector2i(160, 200)])
	assert_eq(f.battle.groups[f.a][0].get("path_m", []), [[210, 200]])
	assert_eq(f.battle.groups[f.a].map(func(row: Dictionary) -> int: return int(row.get("slot", -1))), [0, 1])
	var frozen := JSON.stringify(f.state.to_dict())
	BattleGroups.refresh(f.repo, f.state, f.battle)
	assert_eq(JSON.stringify(f.state.to_dict()), frozen)
	f.state.regiments[f.a]["facing_deg"] = 180
	f.battle.formations.att.current = "line"
	BattleGroups.refresh(f.repo, f.state, f.battle)
	assert_eq(_points(f.battle.groups[f.a]), [Vector2i(200, 200), Vector2i(160, 200)])

func test_count_boundary_keeps_surviving_positions() -> void:
	var f := _fixture()
	Personnel.replace(f.repo, f.state, f.a, 240)
	BattleGroups.refresh(f.repo, f.state, f.battle)
	var before := _points(f.battle.groups[f.a])
	Personnel.move(f.repo, f.state, f.a, "fit", "dead", 39)
	BattleGroups.refresh(f.repo, f.state, f.battle)
	assert_eq(_counts(f.battle.groups[f.a]), [100, 100, 1])
	assert_eq(_points(f.battle.groups[f.a]), before)
	Personnel.move(f.repo, f.state, f.a, "fit", "dead", 1)
	BattleGroups.refresh(f.repo, f.state, f.battle)
	assert_eq(_counts(f.battle.groups[f.a]), [100, 100])
	assert_eq(_points(f.battle.groups[f.a]), before.slice(0, 2))
	Personnel.replace(f.repo, f.state, f.a, 301)
	BattleGroups.refresh(f.repo, f.state, f.battle)
	assert_eq(_points(f.battle.groups[f.a]).slice(0, 2), before.slice(0, 2))
	assert_eq(f.battle.groups[f.a].map(func(row: Dictionary) -> int: return int(row.get("slot", -1))), [0, 1, 3, 4])

func test_pending_round_freezes_reconciliation() -> void:
	var f := _fixture()
	BattleGroups.refresh(f.repo, f.state, f.battle)
	var before: Dictionary = f.battle.duplicate(true)
	f.battle["pending_round"] = {"roll": 17}
	Personnel.move(f.repo, f.state, f.a, "fit", "dead", 1)
	BattleGroups.refresh(f.repo, f.state, f.battle)
	assert_eq(f.battle.groups, before.groups)

func test_translate_and_follow_anchor_apply_exactly_once() -> void:
	var f := _fixture()
	Personnel.replace(f.repo, f.state, f.a, 100)
	f.state.regiments[f.a].x_m = 200
	f.state.regiments[f.a].y_m = 200
	f.battle["groups"] = {f.a: [
		{"count": 50, "role": "front", "x_m": 200, "y_m": 200, "path_m": [[210, 200]]},
		{"count": 50, "role": "reserve", "x_m": 160, "y_m": 200}]}
	BattleGroups.refresh(f.repo, f.state, f.battle)
	BattleGroups.translate(f.repo, f.state, f.battle, f.a, Vector2i(30, 40))
	assert_eq(Units.at_m(f.repo, f.state, f.a), Vector2i(230, 240))
	assert_eq(_points(f.battle.groups[f.a]), [Vector2i(230, 240), Vector2i(190, 240)])
	assert_eq(f.battle.groups[f.a][0].path_m, [[240, 240]])
	var before := JSON.stringify(f.state.to_dict())
	BattleGroups.follow_anchor(f.repo, f.state, f.battle, f.a)
	BattleGroups.refresh(f.repo, f.state, f.battle)
	assert_eq(JSON.stringify(f.state.to_dict()), before)
	f.state.regiments[f.a].x_m = 260
	f.state.regiments[f.a].y_m = 280
	BattleGroups.follow_anchor(f.repo, f.state, f.battle, f.a)
	assert_eq(_points(f.battle.groups[f.a]), [Vector2i(260, 280), Vector2i(220, 280)])
	assert_eq(f.battle.group_anchor_m[f.a], [260, 280])

func test_retired_slots_stay_retired_across_json_and_battles() -> void:
	var f := _fixture()
	Personnel.replace(f.repo, f.state, f.a, 240)
	BattleGroups.refresh(f.repo, f.state, f.battle)
	Personnel.move(f.repo, f.state, f.a, "fit", "dead", 40)
	BattleGroups.refresh(f.repo, f.state, f.battle)
	var loaded := GameState.from_dict(JSON.parse_string(JSON.stringify(f.state.to_dict())))
	var battle: Dictionary = loaded.battles[0]
	battle.att.clear()
	BattleGroups.refresh(f.repo, loaded, battle)
	battle.att.append(f.a)
	BattleGroups.refresh(f.repo, loaded, battle)
	assert_eq(battle.groups[f.a].map(func(row: Dictionary) -> int: return int(row.slot)), [3, 4])
	var next_battle := {"id": 9446, "att": [f.a], "def": [f.enemy], "actions": {}}
	loaded.battles = [next_battle]
	BattleGroups.refresh(f.repo, loaded, next_battle)
	assert_eq(next_battle.groups[f.a].map(func(row: Dictionary) -> int: return int(row.slot)), [5, 6])
	var twin := GameState.from_dict(JSON.parse_string(JSON.stringify(loaded.to_dict())))
	BattleGroups.refresh(f.repo, twin, twin.battles[0])
	assert_eq(SaveLoad.state_hash(twin), SaveLoad.state_hash(loaded))

func test_new_member_seeds_at_arrival_and_exact_people_are_conserved() -> void:
	var f := _fixture()
	BattleGroups.refresh(f.repo, f.state, f.battle)
	var codes: Array = f.state.regiments.keys()
	codes.sort()
	var ally := String(codes[1])
	f.state.regiments[ally].x_m = 9000
	f.state.regiments[ally].y_m = 8000
	Personnel.replace(f.repo, f.state, ally, 1)
	f.battle.att.append(ally)
	BattleGroups.refresh(f.repo, f.state, f.battle)
	assert_eq(_points(f.battle.groups[ally]), [Vector2i(9000, 8000)])
	for people: int in [0, 1, 49, 50, 51, 800, 1000]:
		Personnel.replace(f.repo, f.state, ally, people)
		BattleGroups.refresh(f.repo, f.state, f.battle)
		assert_eq(_counts(f.battle.groups[ally]), BattleGroups.counts(people, 100))
	assert_eq(BattleGroups.counts(10000, 100).size(), 100, "pure count stress does not enlist an oversized unit")

func test_legacy_rows_cannot_gain_contact_through_closed_ground() -> void:
	var f := _fixture()
	f.repo.balance["army_march_grid_px"] = 1.0
	f.repo.balance["battle_group_contact_m"] = 30
	Personnel.replace(f.repo, f.state, f.a, 50)
	Personnel.replace(f.repo, f.state, f.enemy, 50)
	f.battle["groups"] = {
		f.a: [{"count": 50, "role": "front", "x_m": 5, "y_m": 5}],
		f.enemy: [{"count": 50, "role": "front", "x_m": 25, "y_m": 5}]}
	MarchPath.use(f.repo, MarchPath.build(f.repo, 3, 1, 10, PackedByteArray([0, 255, 0])))
	BattleGroups.refresh(f.repo, f.state, f.battle)
	var before: Array = f.battle.groups[f.a].duplicate(true)
	assert_eq(BattleGroups.engaged_counts(f.repo, f.state, f.battle, f.a), Vector2i(0, 50))
	assert_eq(f.battle.groups[f.a], before, "invalid legacy positions remain saved facts")
	MarchPath.use(f.repo, MarchPath.build(f.repo, 3, 1, 10, PackedByteArray([0, 0, 0])))
	assert_eq(BattleGroups.engaged_counts(f.repo, f.state, f.battle, f.a), Vector2i(50, 50))
	MarchPath.forget()


func test_physical_metrics_use_heterogeneous_radii_and_exact_boundaries() -> void:
	# Radii 3 + 7, reach 5: occupied tangent at 10, reach inclusive at 15.
	for distance: int in [9, 10, 11, 14, 15, 16]:
		var result: Dictionary = Geometry.pair([0, 0], 3, [distance, 0], 7, 5)
		assert_true(result.ok)
		assert_eq(result.overlap, distance < 10)
		assert_eq(result.in_reach, distance <= 15)
	assert_true(Geometry.pair([0, 0], 3, [9, 12], 7, 5).in_reach, "9²+12²=15²")
	assert_false(Geometry.pair([0, 0], 3, [10, 12], 7, 5).in_reach)


func test_physical_blockers_include_tangency_and_endpoint_overlap() -> void:
	assert_true(Geometry.segment_disc([0, 0], [10, 0], [5, 3], 3).blocked)
	assert_false(Geometry.segment_disc([0, 0], [10, 0], [5, 4], 3).blocked)
	assert_true(Geometry.segment_disc([0, 0], [10, 0], [-2, 0], 3).blocked)
	assert_false(Geometry.segment_disc([0, 0], [10, 0], [-3, 0], 3).blocked,
		"endpoint-only tangency leaves the open shot clear")
	assert_true(Geometry.segment_disc([0, 0], [10, 0], [12, 0], 3).blocked)
	assert_false(Geometry.segment_disc([0, 0], [10, 0], [13, 0], 3).blocked)
	assert_true(Geometry.segment_disc([0, 0], [0, 0], [0, 0], 1).blocked)
	assert_false(Geometry.segment_disc([0, 0], [0, 0], [1, 0], 1).blocked)
	# Diagonal: cross²=100, radius²*length²=200, so the radius-one disc blocks.
	assert_true(Geometry.segment_disc([0, 0], [10, 10], [4, 5], 1).blocked)


func test_physical_envelope_and_rigid_step_are_pure_and_bounded() -> void:
	var rows: Array = [{"x_m": -4, "y_m": 2, "count": 100, "path_m": [[-4, 2]]},
		{"x_m": 6, "y_m": 12, "count": 1}]
	var blockers: Array = [{"x_m": 0, "y_m": 5, "radius_m": 1}]
	var before := JSON.stringify([rows, blockers])
	assert_eq(Geometry.envelope(rows, 3), {"ok": true, "min_x_m": -7,
		"min_y_m": -1, "max_x_m": 9, "max_y_m": 15, "width_m": 16, "depth_m": 16})
	var moved: Dictionary = Geometry.rigid_step(rows, 3, [3, 4], 5, [])
	assert_true(moved.ok)
	assert_true(moved.allowed, "3²+4²=5², inclusive step bound")
	assert_eq(moved.envelope.min_x_m, -4)
	assert_eq(moved.envelope.max_y_m, 19)
	assert_false(Geometry.rigid_step(rows, 3, [3, 5], 5, []).allowed)
	assert_false(Geometry.rigid_step(rows, 3, [8, 0], 8, blockers).allowed,
		"swept radius 3+1 blocks even when endpoints are clear")
	assert_true(Geometry.rigid_step(rows, 3, [3, 4], 5, []).allowed)
	assert_eq(JSON.stringify([rows, blockers]), before)
	var repo := SuiteData.repo()
	var fixture := _fixture()
	var regiment: Dictionary = fixture.state.regiments[fixture.a]
	regiment.is_royal = "1"
	assert_eq(Geometry.footprint(repo, regiment).radius_m, 749)
	var footprint: Dictionary = Geometry.footprint(repo, {"is_naval": "1"})
	assert_false(footprint.ok, "missing footprint never silently shrinks a piece")


func test_physical_metrics_reject_invalid_and_overflowing_inputs() -> void:
	var maximum: int = 9223372036854775807
	assert_false(Geometry.pair([maximum, 0], 1, [-1, 0], 1, 0).ok)
	assert_false(Geometry.pair([0, 0], maximum, [0, 0], 1, 0).ok)
	assert_false(Geometry.pair([0, 0], 1, [3037000500, 0], 1, 0).ok)
	assert_false(Geometry.pair([0, 0], -1, [0, 0], 1, 0).ok)
	assert_false(Geometry.pair([0.5, 0], 1, [0, 0], 1, 0).ok)
	assert_false(Geometry.pair([0, 0], 1, [0, 0], 1, -1).ok)
	assert_false(Geometry.segment_disc([0, 0], [100000, 100000], [0, 100000], 1).ok,
		"cross-product square overflow is rejected before multiplication")
	assert_false(Geometry.envelope([{"x_m": maximum, "y_m": 0}], 1).ok)
	assert_false(Geometry.envelope([], 1).ok)
	assert_false(Geometry.rigid_step([{"x_m": maximum, "y_m": 0}], 0, [1, 0], 1, []).ok)


func test_physical_installed_footprints_and_large_world_coordinates() -> void:
	var repo := SuiteData.repo()
	var infantry: Dictionary = repo.unit_footprints.infantry
	var archers: Dictionary = repo.unit_footprints.archers
	# 927 + 932 + 30 = 1889. World coordinates exceed Vector2i's int32 range.
	for distance: int in [1888, 1889, 1890]:
		var result := Geometry.pair([5000000000, -5000000000], infantry.radius_m,
			[5000000000 + distance, -5000000000], archers.radius_m, 30)
		assert_true(result.ok)
		assert_eq(result.in_reach, distance <= 1889)
	assert_true(Geometry.pair([0, 0], 0, [3037000499, 0], 0, 0).ok)
	assert_false(Geometry.pair([0, 0], 0, [2147483648, 2147483648], 0, 0).ok,
		"both squares fit individually, their sum does not")
	assert_true(Geometry.pair([1.0, 2.0], 3, [11.0, 2.0], 7, 0).in_reach,
		"whole JSON numbers are accepted without truncating fractions")


func test_physical_rounded_formation_envelope_uses_actual_rows() -> void:
	var repo := SuiteData.repo()
	var pitch: int = repo.unit_footprints.infantry.pitch_m
	var radius: int = repo.unit_footprints.infantry.radius_m
	# A three-slot line at 45 degrees: +/-1944/sqrt(2) = +/-1374.6 rounds to +/-1375.
	var rows: Array = []
	for x: int in [-1, 0, 1]:
		var offset := (Vector2(-1, 1).normalized() * x * pitch).round()
		rows.append({"x_m": int(offset.x), "y_m": int(offset.y)})
	assert_eq(rows, [{"x_m": 1375, "y_m": -1375}, {"x_m": 0, "y_m": 0},
		{"x_m": -1375, "y_m": 1375}])
	var bounds := Geometry.envelope(rows, radius)
	assert_eq(bounds.width_m, 4604, "2750 centre extent + 1854 diameter")
	assert_eq(bounds.depth_m, 4604)
	assert_true(Geometry.rigid_step(rows, radius, [0, 0], 0, []).allowed)
	var packed: Array = [{"x_m": 0, "y_m": 0}, {"x_m": 1853, "y_m": 0}]
	assert_false(Geometry.rigid_step(packed, radius, [0, 0], 0, []).allowed)
	packed[1].x_m = 1854
	assert_true(Geometry.rigid_step(packed, radius, [0, 0], 0, []).allowed,
		"occupied tangency is legal")
	assert_true(Geometry.rigid_step([{ "x_m": 0, "y_m": 0}], 3, [10, 0], 10,
		[{"x_m": 5, "y_m": 4, "radius_m": 1}]).allowed,
		"swept occupied tangency is legal, unlike shot tangency")


func test_physical_queries_reject_malformed_rows_and_preserve_repository() -> void:
	var repo := SuiteData.repo()
	var before := JSON.stringify(repo.unit_footprints)
	var regiment := {"is_royal": "1"}
	var footprint := Geometry.footprint(repo, regiment)
	footprint.radius_m = 1
	assert_eq(JSON.stringify(repo.unit_footprints), before, "returned footprint is detached")
	assert_eq(regiment, {"is_royal": "1"})
	repo.unit_footprints.royal.pitch_m = 1
	assert_false(Geometry.footprint(repo, regiment).ok)
	assert_false(Geometry.envelope([{"x_m": 1}], 3).ok)
	assert_false(Geometry.envelope([{"x_m": 1.5, "y_m": 0}], 3).ok)
	assert_false(Geometry.rigid_step([{ "x_m": 0, "y_m": 0}], 3, [0, 0], 0,
		[{"x_m": 5, "y_m": 4, "radius_m": -1}]).ok)
	assert_false(Geometry.segment_disc([0, 0], [10, 0], [5, 0], -1).ok)

func _row_ground(f: Dictionary, blocked: Vector2i) -> MarchPath:
	var cells := PackedByteArray()
	cells.resize(100 * 100)
	cells.fill(0)
	if blocked != Vector2i(-1, -1): cells[blocked.y * 100 + blocked.x] = 255
	f.repo.balance.army_march_grid_px = 1
	var grid := MarchPath.build(f.repo, 100, 100, 100, cells)
	MarchPath.use(f.repo, grid)
	return grid

# FIX-BLOCKED-START. Fixture: 100 m cells, pitch 80, radius 20; unit a faces 90 (+y), so
# across = (-80, 0) and back = (0, -80). Its rear (1000,1920) is in blocked cell (10,19).
# Lattice offsets by distance: (i,j) = (-1,0) -> (1080,1920) blocked; (1,0) -> (920,1920) clear.
func test_seed_moves_a_closed_row_to_the_nearest_open_lattice_point() -> void:
	var f := _fixture()
	f.state.town_seat.clear()
	for code: String in [f.a, f.enemy]: Personnel.replace(f.repo, f.state, code, 200)
	f.state.regiments[f.a].facing_deg = 90
	var grid := _row_ground(f, Vector2i(10, 19))
	var why := {}
	assert_true(BattleGroups.refresh(f.repo, f.state, f.battle, why), Words.text(f.repo, f.state, why.get("reason", "")))
	var rows: Array = f.battle.groups[f.a]
	assert_eq(rows.map(func(r: Dictionary) -> Vector2i: return Vector2i(int(r.x_m), int(r.y_m))),
		[Vector2i(1000, 2000), Vector2i(920, 1920)], "the front stays; the rear steps one pitch across")
	assert_true(grid.clear(Vector2i(920, 1920), Vector2i(920, 1920)))
	assert_true(BattleGroups.placement(f.repo, f.state, f.battle).ok)
	MarchPath.forget()

# Another field's row holds (920,1920), so the rear takes the next candidate: same distance,
# |j| = 1, rear first -> (i,j) = (0,1) -> (1000,1840), cell (10,18), the line through (10,19) its own start.
func test_seed_shift_avoids_another_fields_rows() -> void:
	var f := _fixture()
	f.state.town_seat.clear()
	for code: String in [f.a, f.enemy]: Personnel.replace(f.repo, f.state, code, 200)
	f.state.regiments[f.a].facing_deg = 90
	var codes: Array = f.state.regiments.keys()
	codes.sort()
	f.state.battles.append({"id": 1, "att": [codes[1]], "def": [], "groups": {codes[1]: [
		{"slot": 0, "count": 100, "role": "front", "x_m": 920, "y_m": 1920}]}})
	_row_ground(f, Vector2i(10, 19))
	assert_true(BattleGroups.refresh(f.repo, f.state, f.battle))
	var rear: Dictionary = f.battle.groups[f.a][1]
	assert_eq(Vector2i(int(rear.x_m), int(rear.y_m)), Vector2i(1000, 1840))
	MarchPath.forget()

func test_an_admitted_row_on_closed_ground_is_never_moved() -> void:
	var f := _fixture()
	f.state.town_seat.clear()
	for code: String in [f.a, f.enemy]: Personnel.replace(f.repo, f.state, code, 200)
	f.state.regiments[f.a].facing_deg = 90
	assert_true(BattleGroups.refresh(f.repo, f.state, f.battle))
	_row_ground(f, Vector2i(10, 19)) # the admitted rear at (1000,1920) now stands on closed ground
	var before := SaveLoad.state_hash(f.state)
	assert_false(BattleGroups.refresh(f.repo, f.state, f.battle), "a saved row is not relocated by the shift")
	assert_eq(SaveLoad.state_hash(f.state), before)
	MarchPath.forget()

func test_new_contact_on_a_closed_reserve_row_starts_the_battle() -> void:
	var f := _fixture()
	f.state.town_seat.clear()
	for code: String in [f.a, f.enemy]: Personnel.replace(f.repo, f.state, code, 200)
	f.state.regiments[f.a].facing_deg = 90
	f.state.battles.clear()
	_row_ground(f, Vector2i(10, 19)) # Default second rank at(1000,1920), behind a dry anchor.
	var id := int(f.state.foe_next_id) + 1
	var events: Array = []
	BattleContacts.start_battle(f.repo, f.state, f.a, f.enemy, "", events)
	assert_eq(f.state.battles.size(), 1, "the contact on blocked deployment ground is fought")
	assert_eq(events.map(func(e: Dictionary) -> String: return String(e.kind)), ["start"])
	assert_eq(int(events[0].battle_id), id)
	var rear: Dictionary = f.state.battles[0].groups[f.a][1]
	assert_eq(Vector2i(int(rear.x_m), int(rear.y_m)), Vector2i(920, 1920))
	assert_true(BattleGroups.placement(f.repo, f.state, f.state.battles[0]).ok)
	MarchPath.forget()

# The real pack: a contact beside blocked ground, where the march grid's 4000 m cell is
# wider than 2 pitches of 1954 m, so a shift no longer than that finds the foe's rear rows no
# open point. The contact is not declined: it is fought, every row on open ground its unit can
# walk to.
func test_a_contact_beside_blocked_ground_on_the_real_pack_is_fought() -> void:
	var repo := SuiteData.repo()
	var grid := MarchPath.of_pack(repo)
	var state := SuiteData.summoned(repo, SuiteData.campaign(repo, 9445))
	state.town_seat.clear()
	state.battles.clear()
	var codes := state.regiments.keys()
	codes.sort()
	var a := String(codes[0])
	var enemy := String(state.foes.keys()[0])
	state.regiments[a].x_m = 382000
	state.regiments[a].y_m = 382000
	state.foes[enemy].x_m = 385000
	state.foes[enemy].y_m = 382000
	var events: Array = []
	BattleContacts.start_battle(repo, state, a, enemy, "", events)
	assert_eq(events.map(func(e: Dictionary) -> String: return String(e.kind)), ["start"])
	assert_eq(state.battles.size(), 1)
	for code: String in [a, enemy]:
		var home := Units.at_m(repo, state, code)
		for row: Dictionary in state.battles[0].groups[code]:
			var at := Vector2i(int(row.x_m), int(row.y_m))
			assert_false(grid.is_closed(grid.cell_of(at)), "%s row at %s on open ground" % [code, str(at)])
			assert_true(grid.joins(home, at), "%s row at %s on its unit's ground" % [code, str(at)])
	MarchPath.forget()

# 10 m cells, only the anchors' own cells open: a's rear (1000,1920) has no clear lattice
# point on its anchor's ground within the search (2 cells = 20 m, at least 1 pitch) but
# (1000,2000), which its front holds.
func test_contact_with_no_lawful_deployment_is_declined_once_per_standoff() -> void:
	var f := _fixture()
	f.state.town_seat.clear()
	for code: String in [f.a, f.enemy]: Personnel.replace(f.repo, f.state, code, 200)
	f.state.regiments[f.a].facing_deg = 90
	f.state.foes[f.enemy].facing_deg = 270
	f.state.battles.clear()
	var cells := PackedByteArray()
	cells.resize(500 * 500)
	cells.fill(255)
	for cell: Vector2i in [Vector2i(100, 200), Vector2i(100, 400), Vector2i(100, 408)]:
		cells[cell.y * 500 + cell.x] = 0
	f.repo.balance.army_march_grid_px = 1
	MarchPath.use(f.repo, MarchPath.build(f.repo, 500, 500, 10, cells))
	var order := String(f.state.regiments[f.a].get("order", ""))
	var next_id := int(f.state.foe_next_id)
	var events: Array = []
	BattleContacts.start_battle(f.repo, f.state, f.a, f.enemy, "", events)
	assert_eq(f.state.battles, [])
	assert_eq(int(f.state.foe_next_id), next_id, "a declined contact consumes no battle id")
	assert_eq(String(f.state.regiments[f.a].get("order", "")), order, "and halts no one")
	assert_eq(events.size(), 1)
	assert_eq(events[0].kind, "declined")
	assert_eq(int(events[0].battle_id), -1)
	assert_eq(events[0].reason, Msg.diag("battle_groups.no_open_ground", {"pitches": 1, "regiment_code": f.a, "at": "(1000, 1920)"}))
	var letter := MissiveWriter.battle_report(f.repo, f.state, events)
	assert_string_contains(Words.text(f.repo, f.state, letter.facts[0].text), "could not draw up their lines")
	var again: Array = []
	BattleContacts.start_battle(f.repo, f.state, f.a, f.enemy, "", again)
	f.state.day += 1
	BattleContacts.start_battle(f.repo, f.state, f.a, f.enemy, "", again)
	assert_eq(again, [], "the same standoff, later today or the next day, is not told again")
	f.state.day += 2
	BattleContacts.start_battle(f.repo, f.state, f.a, f.enemy, "", again)
	assert_eq(again.size(), 1, "after a day without contact it is a new standoff")
	MarchPath.forget()

func test_recovery_moves_a_new_closed_rear_row_onto_open_ground() -> void:
	var f := _fixture()
	f.state.town_seat.clear()
	Personnel.replace(f.repo, f.state, f.a, 200)
	Personnel.move(f.repo, f.state, f.a, "fit", "wounded", 100)
	Personnel.replace(f.repo, f.state, f.enemy, 100)
	f.state.regiments[f.a].facing_deg = 90
	assert_true(BattleGroups.refresh(f.repo, f.state, f.battle))
	for code: String in f.state.military_rosters: f.state.conduct_marks["recovery:" + code] = f.state.tick
	f.state.conduct_marks.erase("recovery:" + f.a)
	_row_ground(f, Vector2i(10, 19)) # Growth appends the first new reserve 80 m behind, at (1000,1920).
	ArmySystem.recover_month(f.repo, f.state)
	assert_gt(ArmySystem.fit_count(f.repo, f.state, f.a), 100)
	assert_eq(f.battle.groups[f.a].size(), 2)
	var rear: Dictionary = f.battle.groups[f.a][1]
	assert_eq(Vector2i(int(rear.x_m), int(rear.y_m)), Vector2i(920, 1920), "one pitch across, as at a seed")
	var recovered := SaveLoad.state_hash(f.state)
	ArmySystem.recover_month(f.repo, f.state)
	assert_eq(SaveLoad.state_hash(f.state), recovered)
	MarchPath.forget()

func test_garrison_delivery_retains_admitted_battle_haltpoint_and_frozen_rows() -> void:
	for blocked: bool in [false, true]:
		for frozen: bool in [false, true]:
			var f := _fixture()
			f.state.town_seat.clear()
			for code: String in [f.a, f.enemy]: Personnel.replace(f.repo, f.state, code, 100)
			var town := ""
			for candidate: String in f.repo.burgs:
				if ArmyGround.holds(f.repo, f.state, String(f.state.army_roster[f.a].kingdom_code), candidate):
					town = candidate
					break
			assert_ne(town, "")
			var centre := ArmyGround.town_point_m(f.repo, town)
			var entry: Dictionary = f.state.regiments[f.a]
			entry.merge({"x_m": centre.x + 100, "y_m": centre.y, "order": ArmySystem.ORDER_MARCH,
				"camp_town": "", "dest_x_m": centre.x + 1000, "dest_y_m": centre.y,
				"route_m": [[centre.x + 1000, centre.y]]}, true)
			f.state.foes[f.enemy].x_m = centre.x if blocked else centre.x + 4000
			f.state.foes[f.enemy].y_m = centre.y
			assert_true(BattleGroups.refresh(f.repo, f.state, f.battle))
			if frozen: f.battle.pending_round = {"roll": 17, "unit_actions": {}}
			var before: Dictionary = f.battle.duplicate(true)
			var at := Units.at_m(f.repo, f.state, f.a)
			# The normal action creates its courier; ordinary delivery must keep the admitted point.
			f.state.metrics.treasury = 10000
			assert_true(ActionSystem.new(f.repo).execute(ActionRequest.make("ARMY_GARRISON", {"regiment": f.a}), f.state).ok)
			assert_eq(f.state.couriers.size(), 1)
			assert_eq(CourierSystem.deliver(f.repo, f.state, f.state.couriers[0]).type, "delivered")
			assert_eq(Units.at_m(f.repo, f.state, f.a), at)
			assert_eq(f.battle, before, "Rows, paths, anchor snapshots and a pending plan remain unchanged")
			assert_eq(entry.order, ArmySystem.ORDER_GARRISON)
			assert_eq(Vector2i(int(entry.dest_x_m), int(entry.dest_y_m)), at)
			assert_false(entry.has("route_m"))
			assert_true(BattleGroups.placement(f.repo, f.state, f.battle).ok)
			if not frozen: assert_true(BattleGroups.follow_anchor(f.repo, f.state, f.battle, f.a))

# friend faces 90 at (2000,2000): rear (2000,1920) in blocked cell (20,19); (2080,1920) is
# blocked too, so it takes (1920,1920).
func test_join_moves_a_closed_new_rank_onto_open_ground() -> void:
	var f := _fixture()
	f.state.town_seat.clear()
	for code: String in [f.a, f.enemy]: Personnel.replace(f.repo, f.state, code, 100)
	assert_true(BattleGroups.refresh(f.repo, f.state, f.battle))
	var codes: Array = f.state.regiments.keys()
	codes.sort()
	var friend := String(codes[1])
	Personnel.replace(f.repo, f.state, friend, 200)
	f.state.regiments[friend].merge({"x_m": 2000, "y_m": 2000, "facing_deg": 90,
		"order": ArmySystem.ORDER_MARCH}, true)
	_row_ground(f, Vector2i(20, 19))
	assert_true(BattleContacts.join(f.repo, f.state, int(f.battle.id), friend, "att"))
	var rows: Array = f.battle.groups[friend]
	assert_eq(rows.map(func(r: Dictionary) -> Vector2i: return Vector2i(int(r.x_m), int(r.y_m))),
		[Vector2i(2000, 2000), Vector2i(1920, 1920)])
	MarchPath.forget()

func _overlap_and_late_ground(blocked: bool) -> Dictionary:
	var f := _fixture()
	f.state.town_seat.clear()
	for code: String in [f.a, f.enemy]: Personnel.replace(f.repo, f.state, code, 200)
	f.state.regiments[f.a].facing_deg = 90
	f.state.foes[f.enemy].facing_deg = 270
	f.state.foes[f.enemy].y_m = 2020
	f.battle.place_y_m = 2010
	var cells := PackedByteArray()
	cells.resize(500 * 500)
	cells.fill(0)
	if blocked: cells[192 * 500 + 100] = 255
	f.repo.balance.army_march_grid_px = 1
	var grid := MarchPath.build(f.repo, 500, 500, 10, cells)
	MarchPath.use(f.repo, grid)
	assert_true(grid.clear(Vector2i(1000, 2000), Vector2i(1000, 2000)))
	assert_true(grid.clear(Vector2i(1000, 2020), Vector2i(1000, 2020)))
	return f

func test_overlap_and_a_later_closed_rank_still_start_on_lawful_ground() -> void:
	for blocked: bool in [true, false]:
		var f := _overlap_and_late_ground(blocked)
		f.state.battles.clear()
		var events: Array = []
		BattleContacts.start_battle(f.repo, f.state, f.a, f.enemy, "", events)
		assert_eq(f.state.battles.size(), 1, "overlap repair then the ground shift admit a complete deployment")
		assert_true(BattleGroups.placement(f.repo, f.state, f.state.battles[0]).ok, "no row on blocked ground or overlapping")
		MarchPath.forget()


func test_overlap_cannot_hide_a_later_closed_rank_during_geometry_migration() -> void:
	for blocked: bool in [true, false]:
		var f := _overlap_and_late_ground(blocked)
		f.battle.groups = {}
		f.battle.group_facing = {f.a: 90, f.enemy: 270}
		f.battle.group_size_version = 2
		f.battle.group_size_men = 100
		for code: String in [f.a, f.enemy]:
			var rows: Array = []
			var at := Units.at_m(f.repo, f.state, code)
			for point: Vector2i in BattleGroups.layout(f.repo, 2, at, int(f.battle.group_facing[code]), 80):
				rows.append({"slot": rows.size(), "count": 100,
					"role": "front" if rows.is_empty() else "reserve", "x_m": point.x, "y_m": point.y})
			f.battle.groups[code] = rows
		var before := SaveLoad.state_hash(f.state)
		var result := BattleGroupMigration.migrate_geometry(f.repo, f.state, f.battle)
		if blocked:
			assert_eq(result.status, "error")
			assert_eq(Msg.key_of(result.get("error", "")), "diag.battle_groups.occupied_battle_row_blocked_ground")
			assert_string_contains(Words.text(f.repo, f.state, result.get("error", "")), "(1000, 1920)")
			assert_eq(SaveLoad.state_hash(f.state), before, "Mixed failure must preserve the complete saved candidate")
		else:
			assert_eq(result.status, "complete", "Pure saved overlap still repairs at the safe boundary")
			assert_true(BattleGroups.placement(f.repo, f.state, f.battle).ok)
		MarchPath.forget()

## A battle-bound column whose step the battle refuses stays refused every day of
## a forecast (nothing in a forecast ends the battle): march_days_between gives
## the cap at once instead of walking every day to it (5 loads x 3650 days of
## rigid steps would freeze the march confirm for minutes).
func test_forecast_of_a_refused_battle_step_stops_at_once() -> void:
	var f := _fixture()
	BattleGroups.refresh(f.repo, f.state, f.battle)
	var reg: Dictionary = f.state.regiments[f.a]
	reg.battle_retreat = true
	reg.camp_state = {"phase": CampSystem.NONE}
	reg.erase("departure")
	f.repo.balance["army_march_days_cap"] = 20000
	var from := ArmyRoute.metres_to_pack(f.repo, Vector2i(1000, 2000))
	# 20 m off the line: rows 80 m apart would pass the enemy's exactly tangent
	var through := ArmyRoute.metres_to_pack(f.repo, Vector2i(1020, 6000))
	assert_eq(ArmyRoute.pack_to_metres(f.repo, through), Vector2i(1020, 6000), "whole-metre round trip")
	var before := SaveLoad.state_hash(f.state)
	var started := Time.get_ticks_msec()
	assert_eq(ArmyRoute.march_days_between(f.repo, f.state, f.a, from, through), 20000,
		"a pinned column never arrives")
	assert_lt(Time.get_ticks_msec() - started, 1000, "the forecast stops at the first refused step")
	assert_eq(SaveLoad.state_hash(f.state), before, "a forecast moves nothing")
	var away := ArmyRoute.metres_to_pack(f.repo, Vector2i(1000, 1000))
	assert_lt(ArmyRoute.march_days_between(f.repo, f.state, f.a, from, away), 20000,
		"a step the battle admits still arrives")


## A column its battle has not let go stands still however long the forecast: the
## cap at once, whichever way it would march.
func test_forecast_of_a_column_that_may_not_withdraw_stops_at_once() -> void:
	var f := _fixture()
	BattleGroups.refresh(f.repo, f.state, f.battle)
	f.repo.balance["army_march_days_cap"] = 20000
	assert_false(BattleRetreat.may_withdraw(f.state, f.a), "the battle keeps it")
	var from := ArmyRoute.metres_to_pack(f.repo, Vector2i(1000, 2000))
	var away := ArmyRoute.metres_to_pack(f.repo, Vector2i(1000, 1000))
	var started := Time.get_ticks_msec()
	assert_eq(ArmyRoute.march_days_between(f.repo, f.state, f.a, from, away), 20000, "no day moves it")
	assert_eq(ArmyRoute.march_days_between(f.repo, f.state, f.a, from, away, -1, [], -1, 6), 6, "or the fewer days asked")
	assert_lt(Time.get_ticks_msec() - started, 1000, "no day is walked")
	assert_eq(ArmyRoute.march_days_between(f.repo, f.state, f.a, from, from), 0, "it stands where it is")


## One large field battle (`wide` units a side, 600 people = six rows each, 2 km abreast)
## and `far` one-against-one battles 100 km apart beyond it.
func _many_rows(wide: int, far: int) -> Dictionary:
	var repo := SuiteData.open_country(SuiteData.repo())
	for row: Dictionary in repo.unit_footprints.values():
		row.radius_m = 20
		row.pitch_m = 80
	var state := SuiteData.summoned(repo, SuiteData.campaign(repo, 9445))
	state.town_seat.clear()
	var land := func(code: String) -> bool: return not ArmyRoute.is_naval(repo, state, code)
	var mine := state.regiments.keys().filter(land)
	mine.sort()
	var foes := state.foes.keys().filter(land)
	foes.sort()
	assert_gte(mini(mine.size(), foes.size()), wide + far, "fixture needs %d land units a side" % (wide + far))
	state.battles = []
	var stand := func(code: String, table: Dictionary, at: Vector2i) -> void:
		table[code]["x_m"] = at.x
		table[code]["y_m"] = at.y
		Personnel.replace(repo, state, code, 600)
	var big := {"id": 1, "att": [], "def": [], "rounds": 1, "town": "", "place_x_m": 0, "place_y_m": 0, "actions": {}}
	for i: int in wide:
		stand.call(String(mine[i]), state.regiments, Vector2i(i * 2000, 0))
		stand.call(String(foes[i]), state.foes, Vector2i(i * 2000, 3000))
		big.def.append(String(mine[i]))
		big.att.append(String(foes[i]))
	state.battles.append(big)
	for j: int in far:
		var p := String(mine[wide + j])
		var f := String(foes[wide + j])
		stand.call(p, state.regiments, Vector2i((j + 1) * 100000, 500000))
		stand.call(f, state.foes, Vector2i((j + 1) * 100000, 503000))
		state.battles.append({"id": j + 2, "att": [f], "def": [p], "rounds": 1, "town": "",
			"place_x_m": (j + 1) * 100000, "place_y_m": 500000, "actions": {}})
	for b: Dictionary in state.battles:
		BattleFormation.ensure(b)
		assert_true(BattleGroups.refresh(repo, state, b), "battle %d draws up" % int(b.id))
	return {"repo": repo, "state": state, "big": big}


## BattleGroups.placement in its plain form: every row against every prior row through
## BattleGroupGeometry.pair. The reference its faster form must answer like, word for word.
func _placement_reference(repo: DataRepository, state: GameState, battle: Dictionary, include_other_fields := true) -> Dictionary:
	var occupied: Array = []
	var overlap_error := {}
	var fields: Array = [battle]
	if include_other_fields:
		for other: Dictionary in state.battles:
			if int(other.get("id", -1)) != int(battle.get("id", -1)):
				fields.append(other)
	for field: Dictionary in fields:
		var codes: Array = field.get("groups", {}).keys()
		codes.sort()
		for code: String in codes:
			var footprint := BattleGroups.piece(repo, state, code)
			if not footprint.ok: return footprint
			for row: Dictionary in field.groups[code]:
				var bounds := Geometry.envelope([row], int(footprint.radius_m))
				if not bounds.ok: return {"ok": false, "error": bounds.reason}
				if not BattleGroups.whole(row.get("count")) or int(row.count) <= 0:
					return {"ok": false, "error": Msg.diag("battle_groups.invalid_occupied_row_count", {"detail": code})}
				var point := [row.get("x_m"), row.get("y_m")]
				for prior: Dictionary in occupied:
					if field != battle and not prior.proposed: continue
					var pair := Geometry.pair(point, int(footprint.radius_m), prior.point, int(prior.radius), 0)
					if not pair.ok: return {"ok": false, "error": pair.reason}
					if pair.overlap and overlap_error.is_empty():
						overlap_error = {"ok": false, "overlap": true, "error": Msg.diag("battle_groups.occupied_battle_discs_overlap", {"detail": code + " / " + String(prior.code)})}
				occupied.append({"point": point, "radius": footprint.radius_m, "code": code, "proposed": field == battle})
	return {"ok": true} if overlap_error.is_empty() else overlap_error


func test_placement_answers_as_the_checked_pair_test_does() -> void:
	var f := _many_rows(3, 2)
	var repo: DataRepository = f.repo
	var state: GameState = f.state
	var big: Dictionary = f.big
	var a := String(big.def[0])
	var b := String(big.def[1])
	var other: Dictionary = state.battles[1]
	var theirs := String(other.def[0])
	# each case: a change to the drawn rows, undone after the two answers are compared
	var cases := {
		"drawn up": func() -> void: pass,
		"whole floats": func() -> void: big.groups[a][0].x_m = float(int(big.groups[a][0].x_m)),
		"two own rows on one spot": func() -> void:
			big.groups[b][2].x_m = big.groups[a][1].x_m
			big.groups[b][2].y_m = big.groups[a][1].y_m,
		"discs touching exactly (40 m apart, radius 20 each)": func() -> void:
			big.groups[b][2].x_m = int(big.groups[a][1].x_m) + 40
			big.groups[b][2].y_m = big.groups[a][1].y_m,
		"one metre inside touching": func() -> void:
			big.groups[b][2].x_m = int(big.groups[a][1].x_m) + 39
			big.groups[b][2].y_m = big.groups[a][1].y_m,
		"another field's row on an own row": func() -> void:
			other.groups[theirs][0].x_m = big.groups[a][3].x_m
			other.groups[theirs][0].y_m = big.groups[a][3].y_m,
		"another field's row just inside the bounds, touching none": func() -> void:
			other.groups[theirs][0].x_m = int(big.groups[a][0].x_m) + 30
			other.groups[theirs][0].y_m = int(big.groups[a][0].y_m) + 30,
		"a row past the plain range": func() -> void: big.groups[a][0].x_m = (1 << 30) + 5,
		"another field's row past the plain range": func() -> void: other.groups[theirs][0].y_m = -(1 << 40),
		"a row at the edge of 64 bits": func() -> void: big.groups[a][0].x_m = Geometry.INT_MAX - 3,
		"a fractional row": func() -> void: big.groups[a][4].y_m = 12.5,
		"an empty row": func() -> void: big.groups[b][0].count = 0,
	}
	for label: String in cases:
		var kept := [big.groups.duplicate(true), other.groups.duplicate(true)]
		(cases[label] as Callable).call()
		for whole: bool in [true, false]:
			assert_eq(BattleGroups.placement(repo, state, big, whole), _placement_reference(repo, state, big, whole),
				"%s (other fields %s)" % [label, whole])
		assert_eq(BattleGroups.placement(repo, state, other), _placement_reference(repo, state, other), label + ", asked of the other field")
		big.groups = kept[0]
		other.groups = kept[1]


## Every refresh, march leg, deploy step and merge pass validates a battle's rows against the
## whole field: with a large battle and others far off it must cost a fraction of pairing
## every row with every prior row through the checked arithmetic.
func test_placement_of_a_large_battle_costs_a_fraction_of_every_pair_checked() -> void:
	var f := _many_rows(6, 6)
	var repo: DataRepository = f.repo
	var state: GameState = f.state
	assert_true(BattleGroups.placement(repo, state, f.big).ok)
	var t0 := Time.get_ticks_usec()
	for i: int in 5:
		_placement_reference(repo, state, f.big)
	var checked := Time.get_ticks_usec() - t0
	t0 = Time.get_ticks_usec()
	for i: int in 5:
		BattleGroups.placement(repo, state, f.big)
	var now := Time.get_ticks_usec() - t0
	assert_lt(now * 3, checked, "5 placements %d us, every pair checked %d us" % [now, checked])


## BattleGroups.motion in its plain form: every other row on every field handed to
## BattleGroupGeometry.rigid_step as a blocker. The reference its faster form must answer like.
func _motion_reference(repo: DataRepository, state: GameState, battle: Dictionary, code: String,
		from: Vector2i, movement: Vector2i, budget: int) -> bool:
	if not (battle.get("pending_round", {}) as Dictionary).is_empty(): return false
	var footprint := BattleGroups.piece(repo, state, code)
	if not footprint.ok: return false
	var rows: Array = battle.get("groups", {}).get(code, []).duplicate(true)
	if rows.is_empty(): return true
	var snapshot: Array = battle.get("group_anchor_m", {}).get(code, [from.x, from.y])
	var shift := from - Vector2i(int(snapshot[0]), int(snapshot[1]))
	for row: Dictionary in rows:
		row.x_m = int(row.x_m) + shift.x
		row.y_m = int(row.y_m) + shift.y
	var blockers: Array = []
	var fields: Array = [battle]
	for other: Dictionary in state.battles:
		if int(other.get("id", -1)) != int(battle.get("id", -1)): fields.append(other)
	for field: Dictionary in fields:
		for other_code: String in field.get("groups", {}):
			if other_code == code: continue
			var other_piece := BattleGroups.piece(repo, state, other_code)
			if not other_piece.ok: return false
			for row: Dictionary in field.groups[other_code]:
				blockers.append({"x_m": row.x_m, "y_m": row.y_m, "radius_m": other_piece.radius_m})
	var check := Geometry.rigid_step(rows, int(footprint.radius_m), [movement.x, movement.y], budget, blockers)
	return check.ok and check.allowed


func test_motion_answers_as_every_row_blocking_does() -> void:
	var f := _many_rows(3, 2)
	var repo: DataRepository = f.repo
	var state: GameState = f.state
	var big: Dictionary = f.big
	var a := String(big.def[0])
	var b := String(big.def[1])
	var other: Dictionary = state.battles[1]
	var theirs := String(other.def[0])
	var from := Units.at_m(repo, state, a)
	var first: Dictionary = big.groups[a][0]
	var at := Vector2i(int(first.x_m), int(first.y_m))
	# a row of `who` put at `spot` (the moving unit's first row is at `at`), then the moves asked
	var put := func(battle: Dictionary, who: String, spot: Vector2i) -> void:
		battle.groups[who][0].x_m = spot.x
		battle.groups[who][0].y_m = spot.y
	var cases := {
		"drawn up": func() -> void: pass,
		"a comrade's row 100 m west on the path": func() -> void: put.call(big, b, at + Vector2i(-100, 0)),
		"another field's row 100 m west on the path": func() -> void: put.call(other, theirs, at + Vector2i(-100, 0)),
		"another field's row tangent to the path (40 m north of it)": func() -> void: put.call(other, theirs, at + Vector2i(-100, -40)),
		"one metre inside the tangent": func() -> void: put.call(other, theirs, at + Vector2i(-100, -39)),
		"touching the far end of the path": func() -> void: put.call(other, theirs, at + Vector2i(-240, 0)),
		"one metre inside the far end": func() -> void: put.call(other, theirs, at + Vector2i(-239, 0)),
		"a blocker past the plain range": func() -> void: put.call(other, theirs, Vector2i(1 << 30, 0) + Vector2i(7, 0)),
		"a fractional blocker": func() -> void: other.groups[theirs][0].x_m = 0.5,
	}
	var asked := 0
	for label: String in cases:
		var kept := [big.groups.duplicate(true), other.groups.duplicate(true)]
		(cases[label] as Callable).call()
		for movement: Vector2i in [Vector2i(-200, 0), Vector2i(0, -200), Vector2i(200, 200), Vector2i.ZERO, Vector2i(-5000, 0)]:
			for budget: int in [100, 8000]:
				assert_eq(BattleGroups.motion(repo, state, big, a, from, movement, budget),
					_motion_reference(repo, state, big, a, from, movement, budget), "%s, move %s, budget %d" % [label, movement, budget])
				asked += 1
		big.groups = kept[0]
		other.groups = kept[1]
	assert_eq(asked, 90)
	assert_true(BattleGroups.motion(repo, state, big, a, from, Vector2i(-200, 0), 8000), "an open step west is allowed")
	put.call(other, theirs, at + Vector2i(-100, 0))
	assert_false(BattleGroups.motion(repo, state, big, a, from, Vector2i(-200, 0), 8000), "and refused with a row in its way")


## Every march leg of a unit in a battle is checked against the field: with a large battle
## and others far off it must cost a fraction of sweeping past every row on every field.
func test_motion_in_a_large_field_costs_a_fraction_of_every_row_blocking() -> void:
	var f := _many_rows(6, 6)
	var repo: DataRepository = f.repo
	var state: GameState = f.state
	var code := String(f.big.def[0])
	var from := Units.at_m(repo, state, code)
	assert_true(BattleGroups.motion(repo, state, f.big, code, from, Vector2i(-200, 0), 8000))
	var t0 := Time.get_ticks_usec()
	for i: int in 10:
		_motion_reference(repo, state, f.big, code, from, Vector2i(-200, 0), 8000)
	var every := Time.get_ticks_usec() - t0
	t0 = Time.get_ticks_usec()
	for i: int in 10:
		BattleGroups.motion(repo, state, f.big, code, from, Vector2i(-200, 0), 8000)
	var now := Time.get_ticks_usec() - t0
	assert_lt(now * 3, every, "10 legs %d us, every row blocking %d us" % [now, every])


## A withdrawing column whose whole step would carry its rows into an enemy
## row is not held where it stands: it takes the longest shorter step the rows
## allow, along its own road, and creeps on.
func test_a_held_withdrawal_takes_the_longest_step_its_rows_allow() -> void:
	var f := _fixture()
	f.repo = SuiteData.no_clearance(f.repo)
	for code: String in [f.a, f.enemy]: Personnel.replace(f.repo, f.state, code, 100)
	f.state.foes[f.enemy].x_m = 1300
	f.state.foes[f.enemy].y_m = 2000
	assert_true(BattleGroups.refresh(f.repo, f.state, f.battle))
	assert_eq([f.battle.groups[f.enemy][0].x_m, f.battle.groups[f.enemy][0].y_m], [1300, 2000])
	var entry: Dictionary = f.state.regiments[f.a]
	entry.order = ArmySystem.ORDER_MARCH
	entry.battle_retreat = true
	entry.camp_state = {"phase": CampSystem.NONE}
	entry.erase("departure")
	entry.dest_x_m = 1400
	entry.dest_y_m = 2000
	entry.erase("route_m")
	var whole: Vector2i = Vector2i(400, 0)
	assert_false(BattleGroups.motion(f.repo, f.state, f.battle, f.a, Vector2i(1000, 2000), whole, 400),
		"the whole step runs into the enemy's row")
	var held: Array = []
	ArmyMarch.march_one(f.repo, f.state, f.a, entry, f.state.absolute_day(), {}, [], 1, 0, 400, 400, [], held)
	var at := Units.at_m(f.repo, f.state, f.a)
	assert_gt(at.x, 1000, "it moves on along its road")
	assert_true(BattleGroups.motion(f.repo, f.state, f.battle, f.a, Vector2i(1000, 2000), at - Vector2i(1000, 2000),
		at.x - 1000), "by a step the rows allow")
	assert_eq(held, [], "a column that moves is not held")


## Discs by square of ground answer as BattleGroupGeometry.pair does over every one of them,
## touching discs and moved ones included.
func test_discs_by_square_crowd_a_point_as_every_pair_does() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 935
	var discs := BattleGroupMigration.Discs.new()
	var rows: Array = []   # [row, radius]
	for i in 120:
		var row := {"x_m": rng.randi_range(-20000, 20000), "y_m": rng.randi_range(-20000, 20000)}
		rows.append([row, rng.randi_range(700, 950)])
		discs.add(row, rows[i][1])
	var wrong: Array = []
	var crowded := 0
	for i in 600:
		var own: Dictionary = rows[i % rows.size()][0]
		var radius: int = rows[i % rows.size()][1]
		var other: Array = rows[rng.randi() % rows.size()]
		var point := Vector2i(rng.randi_range(-22000, 22000), rng.randi_range(-22000, 22000))
		if i % 3 == 0:   # touching another, or a metre into it
			point = Vector2i(int(other[0].x_m) + radius + int(other[1]) - i % 2, int(other[0].y_m))
		var want := rows.any(func(disc: Array) -> bool:
			return not is_same(disc[0], own) and BattleGroupGeometry.pair([point.x, point.y], radius,
				[disc[0].x_m, disc[0].y_m], disc[1], 0).overlap)
		crowded += int(want)
		if discs.crowded(own, point, radius) != want:
			wrong.append(point)
		if i % 4 == 0:
			discs.move(own, point)
			assert_eq(BattleGroupMigration.Discs.at(own), point)
	assert_eq(wrong, [])
	assert_between(crowded, 100, 500, "both answers are asked for")
