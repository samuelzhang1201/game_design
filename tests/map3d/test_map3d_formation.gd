extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## A unit's piece as a loose crowd, as many as its block in a battle
## (Map3DFormation.crowd), and the WAR ROOM's tin pieces in their tiers'
## slots (data/army/army_formations.csv).

const ROOM := Vector2(2.0, 3.0)

var repo: DataRepository


func before_all() -> void:
	repo = SuiteData.repo()


## A unit has as many figures outside a battle as when it enters one, whatever its headcount.
func test_a_unit_has_its_block_s_figures_outside_a_battle() -> void:
	assert_eq(Map3DBlock.full(repo), 12)
	assert_eq(Map3DFormation.figures_of(repo, 0), 0, "nobody fit, nobody drawn")
	for men: int in [1, 100, 450, 1000]:
		assert_eq(Map3DFormation.figures_of(repo, men), 12, "%d men" % men)
		assert_eq(Map3DFormation.figures_of(repo, men), Map3DBlock.figures(repo, men, men), "as its battle begins")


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


func test_a_crowds_own_spacing_leaves_the_battles_ranks_alone() -> void:
	var repo := SuiteData.repo()
	var art: FigureArt = repo.army_art["archers"]
	var scene: PackedScene = load(GameArt.path(GameArt.ARMY_MODELS, "archers"))
	var was := art.crowd_spacing
	var close := Map3DFormation.piece(repo, scene, art, "x", 12, 1.6)
	art.crowd_spacing = art.spacing
	var wide := Map3DFormation.piece(repo, scene, art, "x", 12, 1.6)
	art.crowd_spacing = was
	assert_lt(close.build.half_w_m, wide.build.half_w_m, "closer together outside a battle")
	assert_eq(close.build.pitch, wide.build.pitch, "and the ranks of a battle's block as they were")
	(close.build.node as Node).free()
	(wide.build.node as Node).free()


func test_rank_depth_spreads_the_ranks_only() -> void:
	assert_eq(Map3DFormation.offsets([Vector2(-1, -1)], Vector2(0.5, 1.5), 1.0, 1.6), PackedVector2Array([Vector2(-1, -4.8)]))
	# a man-at-arms' room is deeper than it is wide (seen from the front a man
	# hides the one behind him), a horse's no shorter than its own length
	assert_gt(repo.army_art["infantry"].rank_depth, 1.0)
	assert_gte(repo.army_art["cavalry"].rank_depth, 1.0)


func test_the_tin_tiers_have_a_slot_a_figure() -> void:
	assert_eq(repo.army_formations.map(func(row: PieceFormation) -> int: return row.figures), [3, 6, 9])
	for row: PieceFormation in repo.army_formations:
		assert_eq(row.slots.size(), row.figures)


func test_strength_is_fit_men_per_mille_of_the_headcount() -> void:
	var state := SuiteData.campaign(repo, 7)
	var code := ""
	for reg: Unit in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"), state):
		if ArmySystem.headcount(repo, reg) > 0:
			code = reg.regiment_code
			break
	assert_ne(code, "", "the player's realm has a regiment")
	var heads := ArmySystem.headcount(repo, Units.row(repo, code))
	assert_eq(ArmySystem.fit_permille(repo, null, code), 1000, "editor preview uses equipment capacity")
	assert_eq(ArmySystem.fit_permille(repo, GameState.new(), code), 0, "missing personnel cannot refill a real unit")
	assert_eq(ArmySystem.fit_permille(repo, state, code), 1000, "campaign personnel start fit")
	@warning_ignore("integer_division")
	var wounded := heads / 2
	var result := MilitaryRoster.transfer_units(repo, state, "formation-half", [
		MenMove.OfUnit.new(code, "fit", "wounded", wounded)], "formation test injury")
	assert_true(result.is_ok(), str(result.error))
	@warning_ignore("integer_division")
	assert_eq(ArmySystem.fit_permille(repo, state, code), (heads - heads / 2) * 1000 / heads)
	result = MilitaryRoster.transfer_units(repo, state, "formation-all", [
		MenMove.OfUnit.new(code, "fit", "wounded", heads - wounded)], "formation test injury")
	assert_true(result.is_ok(), str(result.error))
	assert_eq(ArmySystem.fit_permille(repo, state, code), 0, "no fit personnel remain")
