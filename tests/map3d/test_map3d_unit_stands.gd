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


## Fourteen large units quartered in a town 600 m square: one ring round it does not hold them.
func test_a_crowded_town_s_units_all_stand_before_it() -> void:
	__stands.__ground.keep_off(PackedVector2Array([Vector2(-300, -300), Vector2(300, -300), Vector2(300, 300), Vector2(-300, 300)]))
	for i in 14:
		var at := __stands.of(__ctx, "u%d" % i, Vector2(i, 0), 115.0)
		assert_gte(maxf(absf(at.x), absf(at.y)), 414.99, "unit %d is clear of every house" % i)


func test_a_commander_stands_clear_of_the_town_too() -> void:
	__town()
	var inward := func(at: Vector2) -> Vector2: return -at.normalized()
	__stands.of(__ctx, "a", Vector2(10, 0), 30.0, 80.0, 12.0, inward)
	var spots := __stands.__stands["a"].spots
	assert_eq(spots.size(), 2)
	assert_gte(maxf(absf(spots[0].x), absf(spots[0].y)), 130.0, "his men by their own room")
	assert_gte(maxf(absf(spots[1].x), absf(spots[1].y)), 112.0, "he by his")


func test_nobody_stands_in_the_shallows() -> void:
	__ctx.height_fn = func(xz: Vector2) -> float: return 40.0 if xz.x > 60.0 else 5.0
	assert_gt(__stands.of(__ctx, "a", Vector2.ZERO, 30.0).x, 90.0)


func test_with_no_open_ground_near_it_keeps_its_place() -> void:
	__stands.__ground.at_sea = func(_p: Vector2) -> bool: return true
	assert_eq(__stands.of(__ctx, "a", Vector2(5, 7), 30.0), Vector2(5, 7))


func test_before_the_ground_is_known_it_keeps_its_place() -> void:
	assert_eq(Map3DUnitStands.new().of(__ctx, "a", Vector2(5, 7), 30.0), Vector2(5, 7))


func test_a_piece_the_camera_stands_in_is_not_drawn() -> void:
	var layer := Map3DLayerUnits.new()
	add_child_autofree(layer)
	__ctx.cam.camera = Camera3D.new()
	add_child_autofree(__ctx.cam.camera)
	layer.bind(__ctx, __ctx.cam, __ctx.game)
	var b := Map3DPieceBuild.new()
	b.node = autofree(Node3D.new())
	b.height_m = 2.0
	var piece := Map3DPiece.new(b)
	Map3DUnitWalk.size_seat(piece, 40.0)
	__ctx.cam.camera.position = Vector3(0, 40, 30)
	__ctx.cam.target = Vector2(0, -200)
	assert_true(layer._inside(piece))
	__ctx.cam.target = Vector2(0, -10)
	assert_false(layer._inside(piece), "the one it looks at is")
	__ctx.cam.target = Vector2(0, -200)
	__ctx.cam.camera.position = Vector3(0, 60, 90)
	assert_false(layer._inside(piece), "close by it is drawn")


func test_a_piece_put_on_its_stand_faces_out_at_once() -> void:
	__town()
	var walk := Map3DUnitWalk.new()
	walk._stands = __stands
	var state := SuiteData.campaign(__ctx.repo, 7)
	__ctx.game.state_fn = func() -> GameState: return state
	var code := String(state.regiments.keys()[0])
	var here := Map3DUnitWalk.target_xz(__ctx, __ctx.game, Units.row(__ctx.repo, code, state))
	__stands.__ground.keep_off(PackedVector2Array([here + Vector2(-90, -90), here + Vector2(90, -90), here + Vector2(90, 90), here + Vector2(-90, 90)]))
	var b := Map3DPieceBuild.new()
	b.node = autofree(Node3D.new())
	b.height_m = 2.0
	b.half_w_m = 0.5
	walk._yaw[code] = 1.0
	walk.settle(__ctx, __ctx.cam, __ctx.game, code, Map3DPiece.new(b))
	assert_gt(walk.position_of(code).distance_to(here), 90.0)
	assert_false(walk._yaw.has(code), "seated facing its way, with no turn to make")
