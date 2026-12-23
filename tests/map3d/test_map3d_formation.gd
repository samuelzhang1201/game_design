extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## A unit's piece as a loose crowd, at most map3d_piece_figures
## (Map3DFormation.crowd), and the WAR ROOM's tin pieces in their tiers'
## slots (data/army/army_formations.csv).

const ROOM := Vector2(2.0, 3.0)

var repo: DataRepository


func before_all() -> void:
	repo = SuiteData.repo()


func test_a_unit_outside_a_battle_is_one_piece() -> void:
	for pair: Array in [[0, 0], [1, 1], [1000, 1]]:
		assert_eq(Map3DFormation.figures_of(repo, int(pair[0])), int(pair[1]))


func test_a_figure_shows_a_hundred_men_and_a_remainder_its_own() -> void:
	assert_eq(int(repo.bal("battle_group_size")), 100)
	var was: Variant = repo.balance["map3d_piece_figures"]
	repo.balance["map3d_piece_figures"] = 100.0
	for pair: Array in [[0, 0], [1, 1], [100, 1], [101, 2], [900, 9], [1000, 10]]:
		assert_eq(Map3DFormation.figures_of(repo, int(pair[0])), int(pair[1]))
	repo.balance["map3d_piece_figures"] = was


func test_no_figure_of_a_crowd_stands_in_another_s_room() -> void:
	for n in 40:
		var spots := Map3DFormation.crowd("unit_%d" % n, 12, ROOM)
		assert_eq(spots.size(), 12)
		for i in spots.size():
			for j in i:
				var d := (spots[i] - spots[j]).abs()
				if d.x < ROOM.x - 0.001 and d.y < ROOM.y - 0.001:
					fail_test("unit_%d: %d and %d stand %s apart" % [n, i, j, d])


## In ranks and files every figure is level with a neighbour, abreast of him or behind him.
func test_a_crowd_has_no_ranks_and_no_files() -> void:
	for room: Vector2 in [ROOM, Vector2(1.0, 2.5)]:  # a man's, a horse's
		for count: int in [3, 6, 10]:
			var level := 0
			for n in 40:
				var spots := Map3DFormation.crowd("unit_%d" % n, count, room)
				for i in spots.size():
					for j in spots.size():
						var d := (spots[i] - spots[j]).abs() / room
						if i != j and minf(d.x, d.y) < 0.15 and maxf(d.x, d.y) < 2.0:
							level += 1
							break
			assert_lt(float(level) / (count * 40), 0.1, "%s, %d figures: %d of %d level" % [room, count, level, count * 40])


func test_a_crowd_keeps_together() -> void:
	# twelve boxes of 2 x 3 packed solid fill a disc of radius sqrt(72 / PI) = 4.8 m
	for n in 40:
		for spot: Vector2 in Map3DFormation.crowd("unit_%d" % n, 12, ROOM):
			assert_lt(spot.length(), 2.0 * 4.8, "unit_%d" % n)


func test_a_unit_stands_alike_each_time_and_no_other_moves_for_a_figure_lost() -> void:
	var full := Map3DFormation.crowd("a", 10, ROOM)
	assert_eq(Map3DFormation.crowd("a", 10, ROOM), full)
	assert_eq(Map3DFormation.crowd("a", 7, ROOM), full.slice(0, 7))
	assert_ne(Map3DFormation.crowd("b", 10, ROOM), full, "another unit stands otherwise")
	assert_eq(full[0], Vector2.ZERO, "one figure alone stands on its unit's place")


func test_slots_are_spaced_by_the_figure() -> void:
	# a figure 0.5 m half wide, 1.5 m half long, gap 1.25: one slot is
	# 1.25 m across and 3.75 m front to back
	var offs := Map3DFormation.offsets([Vector2(0, -1), Vector2(-0.5, 0), Vector2(1, 1)], Vector2(0.5, 1.5), 1.25)
	assert_eq(offs, PackedVector2Array([Vector2(0, -3.75), Vector2(-0.625, 0), Vector2(1.25, 3.75)]))
	# the farthest slot plus one figure's own half: (1.25 + 0.5, 3.75 + 1.5)
	assert_eq(Map3DFormation.half_extent(offs, Vector2(0.5, 1.5)), Vector2(1.75, 5.25))


func test_rank_depth_spreads_the_ranks_only() -> void:
	assert_eq(Map3DFormation.offsets([Vector2(-1, -1)], Vector2(0.5, 1.5), 1.0, 1.6), PackedVector2Array([Vector2(-1, -4.8)]))
	# a man-at-arms' room is deeper than it is wide (seen from the front a man
	# hides the one behind him), a horse's no shorter than its own length
	assert_gt(Map3DFormation.rank_depth(repo.army_art["infantry"]), 1.0)
	assert_gte(Map3DFormation.rank_depth(repo.army_art["cavalry"]), 1.0)


func test_the_tin_tiers_have_a_slot_a_figure() -> void:
	assert_eq(repo.army_formations.map(func(row: Dictionary) -> int: return int(row["figures"])), [3, 6, 9])
	for row: Dictionary in repo.army_formations:
		assert_eq((row["slots"] as Array).size(), int(row["figures"]))


func test_strength_is_fit_men_per_mille_of_the_headcount() -> void:
	var state := SuiteData.campaign(repo, 7)
	var code := ""
	for reg: Dictionary in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"), state):
		if ArmySystem.headcount(repo, reg) > 0:
			code = String(reg["regiment_code"])
			break
	assert_ne(code, "", "the player's realm has a regiment")
	var heads := ArmySystem.headcount(repo, Units.row(repo, code))
	assert_eq(ArmySystem.fit_permille(repo, null, code), 1000, "editor preview uses equipment capacity")
	assert_eq(ArmySystem.fit_permille(repo, GameState.new(), code), 0, "missing personnel cannot refill a real unit")
	assert_eq(ArmySystem.fit_permille(repo, state, code), 1000, "campaign personnel start fit")
	@warning_ignore("integer_division")
	var wounded := heads / 2
	var result := MilitaryRoster.transfer_units(repo, state, "formation-half", [
		{"unit_code": code, "from": "fit", "to": "wounded", "count": wounded}], "formation test injury")
	assert_false(result.has("error"), str(result))
	@warning_ignore("integer_division")
	assert_eq(ArmySystem.fit_permille(repo, state, code), (heads - heads / 2) * 1000 / heads)
	result = MilitaryRoster.transfer_units(repo, state, "formation-all", [
		{"unit_code": code, "from": "fit", "to": "wounded", "count": heads - wounded}], "formation test injury")
	assert_false(result.has("error"), str(result))
	assert_eq(ArmySystem.fit_permille(repo, state, code), 0, "no fit personnel remain")
