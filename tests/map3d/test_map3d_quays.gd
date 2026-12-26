extends GutTest
## The towns' stone quays: the bake's file read, the wall built along the water, and the layer.

const SuiteData := preload("res://tests/suite_data.gd")
const RunDir := preload("res://tests/run_dir.gd")
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}
const DECK_M := 1.6


## A bank that runs east and then turns south, the water south and west of it.
func __quay() -> Map3DQuays.Quay:
	var quay := Map3DQuays.Quay.new()
	quay.top = 9.5
	quay.line = PackedVector2Array([Vector2(0, 0), Vector2(60, 0), Vector2(100, 40)])
	quay.water = PackedFloat32Array([5.0, 5.0, 6.0])
	return quay


func test_the_file_is_read_from_each_towns_own_place() -> void:
	var csv := RunDir.dir("map3d_quays").path_join("quays.csv")
	var f := FileAccess.open(csv, FileAccess.WRITE)
	f.store_line("burg_code,top_m,points,gaps")
	f.store_line("a,9.5,0 0 5|60 0 5.5,pier 20.0 14.0|steps 50.0 12.0")
	f.store_line("nowhere,9.5,0 0 5|60 0 5,")
	f.close()
	var quays := Map3DQuays.load_csv(csv, func(code: String) -> Vector2: return Vector2(100, 200) if code == "a" else Vector2.INF)
	assert_eq(quays.keys(), ["a"])
	var quay: Map3DQuays.Quay = quays["a"][0]
	assert_eq(quay.line[1], Vector2(160, 200))
	assert_almost_eq(quay.water[1], 5.5, 0.001)
	assert_true(quay.gaps[0].pier)
	assert_almost_eq(quay.gaps[0].from, 13.0, 0.001)
	assert_false(quay.gaps[1].pier)
	assert_eq(Map3DQuays.load_csv("user://no_such_quays.csv", Callable()), {} as Dictionary[String, Array])


func test_the_wall_stands_from_under_the_water_to_its_top() -> void:
	var arrays := Map3DQuays.arrays([__quay()], Vector3.ZERO, DECK_M, false)
	var box := AABB(arrays[Mesh.ARRAY_VERTEX][0], Vector3.ZERO)
	for v: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
		box = box.expand(v)
	assert_almost_eq(box.end.y, 9.5, 0.01, "level along a town, whatever the water does")
	assert_almost_eq(box.position.y, 5.0 - Map3DQuays.FOOT_M, 0.01)
	assert_gt(Map3DQuays.arrays([__quay()], Vector3.ZERO, DECK_M, true)[Mesh.ARRAY_VERTEX].size(), arrays[Mesh.ARRAY_VERTEX].size())


## The water lies on the right of the way: the foot stands out there, the walk lies on the left.
func test_the_walk_lies_on_the_land_side() -> void:
	var arrays := Map3DQuays.arrays([__quay()], Vector3.ZERO, DECK_M, false)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var foot := Array(verts).filter(func(v: Vector3) -> bool: return v.y < -4.0 and v.x < 0.01 and v.z > 0.0)
	assert_gt(foot.size(), 0, "the foot stands out over the water, south of an eastward way")
	var walk := Array(verts).filter(func(v: Vector3) -> bool: return is_equal_approx(v.y, 9.42) and v.x < 0.01)
	assert_gt(walk.size(), 0)
	for v: Vector3 in walk:
		assert_lt(v.z, 0.0)


func test_steps_go_down_to_a_piers_deck() -> void:
	var quay := __quay()
	var gap := Map3DQuays.Gap.new()
	gap.pier = true
	gap.from = 20.0
	gap.to = 34.0
	quay.gaps.append(gap)
	var verts := Array(Map3DQuays.arrays([quay], Vector3.ZERO, DECK_M, true)[Mesh.ARRAY_VERTEX])
	var edge := verts.filter(func(v: Vector3) -> bool: return v.x > 20.1 and v.x < 33.9 and v.z > -0.5)
	assert_eq(edge.size(), 0, "neither post nor fender nor coping before a pier")
	var foot := verts.filter(func(v: Vector3) -> bool: return is_equal_approx(v.x, 20.0) and is_equal_approx(v.y, 5.0 + DECK_M))
	assert_gt(foot.size(), 0, "the steps begin at the deck")


func test_a_flight_runs_along_the_wall_down_to_the_water() -> void:
	var quay := __quay()
	var gap := Map3DQuays.Gap.new()
	gap.from = 20.0
	gap.to = 32.0
	quay.gaps.append(gap)
	var treads: Dictionary[float, bool] = {}
	for v: Vector3 in Map3DQuays.arrays([quay], Vector3.ZERO, DECK_M, true)[Mesh.ARRAY_VERTEX]:
		if v.x > 19.9 and v.x < 32.1 and is_equal_approx(v.z, -Map3DQuays.RECESS_M):
			treads[snappedf(v.y, 0.01)] = true
	assert_almost_eq(float(treads.keys().min()), 5.0 + Map3DQuays.LANDING_M, 0.02, "the landing")
	assert_gt(treads.size(), 8, "steps up to the walk")
	var heights := treads.keys()
	heights.sort()
	for i in heights.size() - 1:
		assert_lt(heights[i + 1] - heights[i], 0.45)


func test_the_layer_builds_a_town_on_a_worker_and_dresses_it_near() -> void:
	var ctx := Map3DContext.new(SuiteData.repo(), WORLD)
	var code: String = ctx.repo.burgs.keys()[0]
	var layer := Map3DLayerQuays.new()
	layer.stone = load("res://scenes/map3d/materials/quay.tres")
	add_child_autofree(layer)
	layer.set_process(false)
	layer.bind(ctx)
	ctx.quays()[code] = [__quay()]
	layer.show_burgs([code], [], ctx.burg_xz(code) + Vector2(9000, 0))
	layer._process(0.1)
	layer.finish()
	var plain := layer.node_of(code)
	assert_eq(plain.mesh.get_surface_count(), 1, "one draw a town")
	layer._process(0.1)
	layer.finish()
	assert_same(layer.node_of(code), plain, "far off it stays plain")
	layer.show_burgs([code], [code], ctx.burg_xz(code))
	layer._process(0.1)
	layer.finish()
	assert_ne(layer.node_of(code), plain)
	assert_false(plain.visible)
	layer.set_lod_shown(false)
	assert_false(layer.node_of(code).visible)
	Map3DAssetCache.clear()


## A town goes up in a frame that has an upload to give; one the view has left meanwhile is kept, unseen.
func test_a_town_built_in_the_background_goes_up_as_an_upload() -> void:
	var ctx := Map3DContext.new(SuiteData.repo(), WORLD)
	var data := ctx.repo
	data.balance["frame_share_ms"] = 6.0
	ctx.share = add_child_autofree(FrameShare.new(data))
	ctx.share.set_process(false)
	ctx.share.steps_a_frame = 1
	var code: String = data.burgs.keys()[0]
	var layer := Map3DLayerQuays.new()
	layer.stone = load("res://scenes/map3d/materials/quay.tres")
	add_child_autofree(layer)
	layer.set_process(false)
	layer.bind(ctx)
	ctx.quays()[code] = [__quay()]
	layer.show_burgs([code], [], ctx.burg_xz(code) + Vector2(9000, 0))
	layer._process(0.1)
	while not layer.__job.ready():
		OS.delay_msec(1)
	var uploads := data.bal("frame_uploads")
	data.balance["frame_uploads"] = 0.0
	ctx.share.share_out()
	assert_null(layer.node_of(code), "no upload left in this frame")
	data.balance["frame_uploads"] = uploads
	layer.show_burgs([], [], Vector2.ZERO)
	ctx.share.share_out()
	assert_not_null(layer.node_of(code))
	assert_false(layer.node_of(code).visible)
	data.balance["frame_share_ms"] = 0.0
	Map3DAssetCache.clear()
