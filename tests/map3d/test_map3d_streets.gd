extends GutTest
## The settlements' own streets: the bake's file read, their mesh, and the layer that shows them
## only near the camera.

const SuiteData := preload("res://tests/suite_data.gd")
const RunDir := preload("res://tests/run_dir.gd")
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}

var __csv := RunDir.dir("map3d_streets").path_join("streets.csv")


func __loaded(place: Callable) -> Dictionary[String, Array]:
	var f := FileAccess.open(__csv, FileAccess.WRITE)
	f.store_line("burg_code,rank,half_m,points")
	f.store_line("a,3,0,-20 -20|20 20|20 -20|-20 20")
	f.store_line("a,0,7,0 0|30 0|30 40")
	f.store_line("a,2,3,0 0")
	f.store_line("nowhere,0,7,0 0|30 0")
	f.close()
	return Map3DStreets.load_csv(__csv, place)


func __at_hundred(code: String) -> Vector2:
	return Vector2(100, 200) if code == "a" else Vector2.INF


func test_the_file_is_read_from_each_settlements_own_place() -> void:
	assert_eq(Map3DStreets.load_csv("user://no_such_streets.csv", __at_hundred), {} as Dictionary[String, Array])
	var streets := __loaded(__at_hundred)
	assert_eq(streets.keys(), ["a"], "a settlement not on the map has none")
	assert_eq(streets["a"].size(), 2, "one point is no street")
	var street: Map3DStreets.Street = streets["a"][1]
	assert_eq(street.points[2], Vector2(130, 240))
	assert_eq(street.half, 7.0)


func test_a_markets_corners_make_a_ring_in_any_order() -> void:
	var ring := Map3DStreets.ring(__loaded(__at_hundred)["a"][0])
	for k in 4:
		assert_almost_eq(ring[k].distance_to(ring[(k + 1) % 4]), 40.0, 0.01, "side %d" % k)


func test_the_mesh_covers_the_streets_and_lays_the_market_last() -> void:
	var arrays := Map3DStreets.arrays(__loaded(__at_hundred)["a"], true)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var looks: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	assert_almost_eq(looks[-1].r, 1.0, 0.01, "the market's cobbles")
	assert_almost_eq(looks[0].r, 0.0, 0.01, "a street has none")
	var box := AABB(verts[0], Vector3.ZERO)
	for v in verts:
		box = box.expand(v)
	assert_between(box.end.x, 136.0, 138.0, "half a street's width past its line")
	assert_eq(Map3DStreets.arrays([], true), [])
	var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var up := 0
	for i in range(0, order.size(), 3):
		if Plane(verts[order[i]], verts[order[i + 1]], verts[order[i + 2]]).normal.y > 0.9:
			up += 1
	assert_gt(up, order.size() / 3 * 0.9, "the faces look up to the sun, but for a few folded in a bend")


func test_a_market_on_a_terrain_is_cut_along_the_terrains_triangles() -> void:
	var market := Map3DStreets.Street.new()
	market.rank = Map3DStreets.Rank.MARKET
	var along := Vector2.from_angle(deg_to_rad(28.0))
	var across := along.orthogonal()
	for corner: Vector2 in [Vector2(-22, -31), Vector2(22, -31), Vector2(22, 31), Vector2(-22, 31)]:
		market.points.append(Vector2(113, 207) + along * corner.x + across * corner.y)
	var arrays := Map3DStreets.arrays([market], true, 20.0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var places: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var area := 0.0
	var astride := 0
	var down := 0
	for i in range(0, order.size(), 3):
		var face: Array[Vector3] = [verts[order[i]], verts[order[i + 1]], verts[order[i + 2]]]
		var middle := (face[0] + face[1] + face[2]) / 3.0
		var homes := {}
		for v in face:
			var p := Vector2(v.x, v.z).lerp(Vector2(middle.x, middle.z), 0.05) / 20.0
			var f := p - p.floor()
			homes[[p.floor(), f.x >= f.y, f.x + f.y <= 1.0]] = true
		astride += 1 if homes.size() > 1 else 0
		area += 0.5 * (face[1] - face[0]).cross(face[2] - face[0]).length()
		down += 1 if Plane(face[0], face[1], face[2]).normal.y < 0.9 else 0
	assert_eq(astride, 0, "every face lies within one quarter of a cell of the terrain, cut along both its diagonals")
	assert_almost_eq(area, 44.0 * 62.0, 0.5, "the whole market is covered, once")
	assert_eq(down, 0, "the faces look up to the sun")
	var box := Rect2(places[0], Vector2.ZERO)
	for at in places:
		box = box.expand(at)
	assert_almost_eq(box.position, Vector2.ZERO, Vector2(0.01, 0.01), "a place on the market is counted from its first corner")
	assert_almost_eq(box.end, Vector2(44, 62), Vector2(0.01, 0.01), "...in metres, along and across")
	assert_gt(Map3DStreets.arrays([market], true)[Mesh.ARRAY_VERTEX].size(), 0, "with no terrain it is a grid of its own cells")


func test_the_layer_makes_a_mesh_only_near_the_camera_and_one_a_frame() -> void:
	var ctx := Map3DContext.new(SuiteData.repo(), WORLD)
	var codes: Array = ctx.repo.burgs.keys().slice(0, 2)
	var layer := Map3DLayerStreets.new()
	layer.earth = load("res://scenes/map3d/materials/town_street.tres")
	add_child_autofree(layer)
	layer.set_process(false)
	layer.bind(ctx, ctx.cam)
	var street := Map3DStreets.Street.new()
	street.points = PackedVector2Array([Vector2.ZERO, Vector2(50, 0)])
	var read := ctx.streets()
	for code: String in codes:
		read[code] = [street]
	ctx.cam.target = ctx.burg_xz(codes[0])
	ctx.cam.distance = ctx.repo.bal("map3d_street_view_m") * 2.0
	layer.show_burgs(codes)
	layer._process(0.1)
	assert_null(layer.node_of(codes[0]), "too far to see: nothing is made")
	ctx.cam.distance = 300.0
	layer._process(0.1)
	assert_true(layer.node_of(codes[0]).visible)
	ctx.cam.distance = ctx.repo.bal("map3d_street_view_m") * 2.0
	ctx.cam.camera_moved.emit()
	assert_false(layer.node_of(codes[0]).visible)
	Map3DAssetCache.clear()


func test_the_great_fire_burns_on_the_market_where_there_is_one() -> void:
	var rows := [{"type": "church", "at": Vector2.ZERO, "yaw_deg": 0.0, "scale": 1.0, "height_scale": 1.0}]
	var market := PackedVector2Array([Vector2(60, -25), Vector2(110, -25), Vector2(110, 25), Vector2(60, 25)])
	var level := func(_p: Vector2) -> float: return 40.0
	var none_clear := func(_square: PackedVector2Array) -> bool: return false
	var fires := Map3DTownFires.in_the_open(rows, "city", SuiteData.repo().map3d_houses, level, none_clear, market)
	assert_eq(fires.size(), 1)
	assert_true(fires[0].great and Geometry2D.is_point_in_polygon(Vector2(fires[0].at.x, fires[0].at.z), market))


func test_nothing_grows_and_nobody_camps_on_a_street() -> void:
	var ground := Map3DCampGround.of(SuiteData.repo(), WORLD, {}, func(_p: Vector2) -> bool: return false, 200.0, __loaded(__at_hundred))
	var square := func(p: Vector2) -> PackedVector2Array: return PackedVector2Array([p, p + Vector2(2, 0), p + Vector2(2, 2), p + Vector2(0, 2)])
	assert_false(ground.clear(square.call(Vector2(115, 200))), "a street")
	assert_false(ground.clear(square.call(Vector2(85, 185))), "the market")
