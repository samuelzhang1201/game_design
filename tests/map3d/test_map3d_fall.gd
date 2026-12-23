extends GutTest
## Which man falls for a lost figure (Map3DFall.step_up): the front man of its file, the men
## behind him stepping up a rank.

const Fixture := preload("res://tests/map3d/piece_fixture.gd")
const FILES: PackedInt32Array = [0, 1, 2, 3, 0, 1, 2, 3, 0, 1, 2, 3]  ## of each slot


## A block of `n` bare figures, slot -> figure.
static func _block(n: int) -> Dictionary:
	var out := {}
	for slot in n:
		out[slot] = Fixture.figure(null)
	return out


func test_one_man_lost_falls_at_the_front_of_his_file_and_the_men_behind_step_up() -> void:
	var men := _block(12)
	var was := men.duplicate()
	var bodies := Map3DFall.step_up(men, 11, FILES)
	assert_eq(bodies, [was[3]], "slot 11 stood in file 3: its front man falls")
	assert_eq(men.keys().size(), 11)
	assert_same(men[3], was[7], "the second man of the file takes the front")
	assert_same(men[7], was[11], "the third the second place")
	assert_true(was[3].figure.fell_ahead, "clear of the man who takes his place")
	assert_eq(was[3].figure.walkers, [was[7], was[11]], "both wait for the body")
	for slot: int in men:
		assert_eq(men[slot].figure.step_up, slot in [3, 7], "slot %d: only that file moves" % slot)
		if not slot in [3, 7]:
			assert_same(men[slot], was[slot], "slot %d stands where it stood" % slot)


func test_as_many_fall_as_the_block_loses() -> void:
	for n in range(1, 13):
		for left in range(0, n + 1):
			var men := _block(n)
			var bodies := Map3DFall.step_up(men, left, FILES)
			assert_eq(bodies.size(), n - left, "%d to %d" % [n, left])
			var slots: Array = men.keys()
			slots.sort()
			assert_eq(slots, range(left), "%d to %d: the block closes up from the front" % [n, left])
			for body in bodies:
				assert_false(body in men.values())


func test_the_fallen_of_one_place_turn_apart() -> void:
	assert_eq(range(5).map(func(n: int) -> float: return Map3DFall.turn_of(n, 1.0)), [0.0, 1.0, -1.0, 2.0, -2.0])


func test_alpha_holds_then_fades() -> void:
	assert_eq(Map3DFall.alpha(0.0, 2.0, 1.5), 1.0)
	assert_eq(Map3DFall.alpha(2.0, 2.0, 1.5), 1.0)
	assert_almost_eq(Map3DFall.alpha(2.75, 2.0, 1.5), 0.5, 0.0001)
	assert_eq(Map3DFall.alpha(3.5, 2.0, 1.5), 0.0)
	assert_eq(Map3DFall.alpha(9.0, 2.0, 0.0), 0.0, "no fade time: gone after the hold")
