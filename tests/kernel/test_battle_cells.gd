extends GutTest
## The ground of a battle in equal cells (BattleCells): 3000 m cells, 100 m lanes.
const SuiteData := preload("res://tests/suite_data.gd")

const GAP := 3000
const JOINED := 100
const LAND := 0
const WATER := 255   # MarchPath.WATER, the bake's byte

var _repo: DataRepository


func before_each() -> void:
	_repo = SuiteData.open_country(SuiteData.repo())


func after_each() -> void:
	MarchPath.forget()


func _at(side: String, line: int, file: int, gap := GAP) -> Vector2i:
	return BattleCells.centre(_repo, Vector2i.ZERO, Vector2.RIGHT, side, line, file, gap)


## A grid of 1000 m cells, all land but `wet`.
func _water(cols: int, rows: int, wet: Array[Vector2i]) -> void:
	var bytes := PackedByteArray()
	bytes.resize(cols * rows)
	bytes.fill(LAND)
	for cell: Vector2i in wet:
		bytes[cell.y * cols + cell.x] = WATER
	_repo.balance["army_march_grid_px"] = 1.0
	MarchPath.use(_repo, MarchPath.build(_repo, cols, rows, 1000, bytes))


func test_opposite_cells_stand_a_gap_apart() -> void:
	assert_eq(_at("att", BattleCells.FRONT, 0), Vector2i(3000, 0))
	assert_eq(_at("def", BattleCells.FRONT, 0), Vector2i(-3000, 0))
	assert_eq(_at("att", BattleCells.FRONT, 0, JOINED), Vector2i(1550, 0))
	assert_eq(_at("def", BattleCells.FRONT, 0, JOINED), Vector2i(-1550, 0))


func test_neighbours_and_second_line_are_a_pitch_away() -> void:
	assert_eq(BattleCells.pitch_m(_repo), 3100)
	assert_eq(_at("att", BattleCells.FRONT, 1) - _at("att", BattleCells.FRONT, 0), Vector2i(0, 3100))
	for file: int in BattleCells.FILES:
		assert_eq(_at("att", BattleCells.FRONT, file).y, _at("def", BattleCells.FRONT, file).y, "face to face")
	assert_eq(_at("att", BattleCells.SECOND, 0), Vector2i(6100, 0))
	assert_eq(_at("def", BattleCells.SECOND, 0), Vector2i(-6100, 0))


func test_every_file_is_open_in_open_country() -> void:
	assert_eq(BattleCells.open_files(_repo, Vector2i.ZERO, Vector2.RIGHT, GAP), [0, -1, 1] as Array[int])


func test_blocked_ground_narrows_the_front() -> void:
	# place (10500, 10500): file 1 runs along y = 13600, row 13
	_water(21, 21, [Vector2i(10, 13)])
	var place := Vector2i(10500, 10500)
	assert_eq(BattleCells.open_files(_repo, place, Vector2.RIGHT, GAP), [0, -1] as Array[int])
	_water(21, 21, [Vector2i(10, 7), Vector2i(10, 10), Vector2i(10, 13)])
	assert_eq(BattleCells.open_files(_repo, place, Vector2.RIGHT, GAP), [0] as Array[int], "never empty")


func test_ground_is_the_middle_between_them_in_the_open() -> void:
	var found := BattleCells.ground(_repo, Vector2i(5000, 0), Vector2i.ZERO, GAP)
	assert_eq(found, {"place": Vector2i(2500, 0), "axis_deg": 0, "files": [0, -1, 1] as Array[int]})
	assert_eq(BattleCells.ground(_repo, Vector2i.ZERO, Vector2i.ZERO, GAP)["place"], Vector2i.ZERO)


func test_ground_turns_the_line_beside_water() -> void:
	# a river along y = 13000..14000, south of two units that meet east to west
	var river: Array[Vector2i] = []
	for x: int in 30:
		river.append(Vector2i(x, 13))
	_water(30, 30, river)
	var att := Vector2i(17000, 10500)
	var def := Vector2i(12000, 10500)
	var straight := BattleCells.open_files(_repo, Vector2i(14500, 10500), Vector2.RIGHT, GAP)
	assert_eq(straight, [0, -1] as Array[int], "the river closes the southern file")
	var found := BattleCells.ground(_repo, att, def, GAP)
	assert_gte((found["files"] as Array).size(), straight.size())
	assert_eq(found["files"], BattleCells.open_files(_repo, found["place"],
		WarFront.facing_vector(int(found["axis_deg"])), GAP), "the files are those of the ground it names")
	assert_eq(BattleCells.ground(_repo, att, def, GAP), found, "the same answer twice")


func test_ground_with_no_open_file_still_gives_the_middle_one() -> void:
	var sea: Array[Vector2i] = []
	for i: int in 900:
		@warning_ignore("integer_division")
		sea.append(Vector2i(i % 30, i / 30))
	_water(30, 30, sea)
	var found := BattleCells.ground(_repo, Vector2i(17000, 10500), Vector2i(12000, 10500), GAP)
	assert_eq(found["files"], [0] as Array[int])
	assert_eq(found["place"], Vector2i(14500, 10500))


func test_touch() -> void:
	assert_true(BattleCells.touch(_repo, Vector2i.ZERO, Vector2i(3100, 0)))
	assert_false(BattleCells.touch(_repo, Vector2i.ZERO, Vector2i(3101, 0)))


func test_step_goes_as_far_as_its_budget() -> void:
	var free: Array[Vector2i] = []
	assert_eq(BattleCells.step(_repo, Vector2i.ZERO, Vector2i(700, -900), 3500, free), Vector2i(700, -900), "arrives exactly")
	assert_eq(BattleCells.step(_repo, Vector2i.ZERO, Vector2i(9000, 0), 3500, free), Vector2i(3500, 0))
	assert_eq(BattleCells.step(_repo, Vector2i.ZERO, Vector2i.ZERO, 3500, free), Vector2i.ZERO)
	var slant := BattleCells.step(_repo, Vector2i.ZERO, Vector2i(9000, 7000), 3500, free)
	assert_lte(Vector2(slant).length(), 3500.0, "whole metres never exceed the budget")


func test_step_is_stopped_by_a_foes_block() -> void:
	var foes: Array[Vector2i] = [Vector2i(5000, 0)]
	assert_eq(BattleCells.step(_repo, Vector2i.ZERO, Vector2i(6000, 0), 3500, foes), Vector2i(2000, 0))
	var slant := BattleCells.step(_repo, Vector2i.ZERO, Vector2i(6000, 900), 3500, foes)
	assert_gte((foes[0] - slant).length_squared(), 3000 * 3000, "one whole cell from its centre")
	assert_ne(slant, Vector2i.ZERO)
	var beside: Array[Vector2i] = [Vector2i(3000, 3000)]
	assert_eq(BattleCells.step(_repo, Vector2i.ZERO, Vector2i(3400, 0), 3500, beside), Vector2i(3400, 0), "a foe a cell aside does not stop it")


func test_a_block_pressed_by_a_foe_may_draw_off() -> void:
	var foes: Array[Vector2i] = [Vector2i(1000, 0)]
	assert_eq(BattleCells.step(_repo, Vector2i.ZERO, Vector2i(-2000, 0), 3500, foes), Vector2i(-2000, 0))
	assert_eq(BattleCells.step(_repo, Vector2i.ZERO, Vector2i(2000, 0), 3500, foes), Vector2i.ZERO)


func test_step_does_not_cross_water() -> void:
	_water(5, 1, [Vector2i(2, 0)])
	var free: Array[Vector2i] = []
	assert_eq(BattleCells.step(_repo, Vector2i(500, 500), Vector2i(4500, 500), 3500, free), Vector2i(500, 500))
	assert_eq(BattleCells.step(_repo, Vector2i(500, 500), Vector2i(1500, 500), 3500, free), Vector2i(1500, 500))
