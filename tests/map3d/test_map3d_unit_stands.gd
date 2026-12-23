extends GutTest
## A unit that marches nowhere is drawn on the open ground by its place (Map3DUnitStands).

const SuiteData := preload("res://tests/suite_data.gd")
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0], "pack_px": [2560, 929], "sea_y": 5.0}

var __ctx: Map3DContext
var __stands: Map3DUnitStands


func before_each() -> void:
	__ctx = Map3DContext.new(SuiteData.repo(), WORLD)
	__ctx.height_fn = func(_xz: Vector2) -> float: return 40.0
	__stands = Map3DUnitStands.new()
	__stands.__ground = Map3DCampGround.new()


## A town 200 m square about the middle.
func __town() -> void:
	__stands.__ground.keep_off(PackedVector2Array([Vector2(-100, -100), Vector2(100, -100), Vector2(100, 100), Vector2(-100, 100)]))


func test_on_open_ground_a_unit_stands_on_its_place() -> void:
	assert_eq(__stands.of(__ctx, "a", Vector2(5, 7), 30.0), Vector2(5, 7))


func test_a_unit_in_a_town_stands_before_it() -> void:
	__town()
	var at := __stands.of(__ctx, "a", Vector2(10, 0), 30.0)
	assert_gte(maxf(absf(at.x), absf(at.y)), 130.0, "clear of every house")
	assert_lt(at.length(), 230.0, "and close by")
	assert_eq(__stands.of(__ctx, "a", Vector2(10, 0), 30.0), at, "it keeps its stand")


func test_no_two_units_stand_in_each_other() -> void:
	__town()
	var stood: Array[Vector2] = []
	for i in 6:
		var at := __stands.of(__ctx, "u%d" % i, Vector2(i, 0), 30.0)
		for other in stood:
			assert_gte(at.distance_to(other), 59.99)
		stood.append(at)


func test_a_commander_stands_clear_of_the_town_too() -> void:
	__town()
	var inward := func(at: Vector2) -> Vector2: return -at.normalized()
	__stands.of(__ctx, "a", Vector2(10, 0), 30.0, 80.0, inward)
	var spots := __stands.__stands["a"].spots
	assert_eq(spots.size(), 2)
	for at in spots:
		assert_gte(maxf(absf(at.x), absf(at.y)), 130.0)


func test_nobody_stands_in_the_shallows() -> void:
	__ctx.height_fn = func(xz: Vector2) -> float: return 40.0 if xz.x > 60.0 else 5.0
	assert_gt(__stands.of(__ctx, "a", Vector2.ZERO, 30.0).x, 90.0)


func test_with_no_open_ground_near_it_keeps_its_place() -> void:
	__stands.__ground.at_sea = func(_p: Vector2) -> bool: return true
	assert_eq(__stands.of(__ctx, "a", Vector2(5, 7), 30.0), Vector2(5, 7))


func test_before_the_ground_is_known_it_keeps_its_place() -> void:
	assert_eq(Map3DUnitStands.new().of(__ctx, "a", Vector2(5, 7), 30.0), Vector2(5, 7))
