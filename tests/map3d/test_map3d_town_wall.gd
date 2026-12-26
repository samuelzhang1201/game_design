extends GutTest
## A settlement's walls: the line planned from the bake's rows (Map3DTownWall), the masonry built
## on it (Map3DWallMasonry) and the layer that shows it (Map3DLayerWalls).

const SuiteData := preload("res://tests/suite_data.gd")
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}
const MODULE_M := 24.0
const SIDES := 24


## A round town of SIDES steps with gates at `gates`, each step's front to the field.
func __ring(gates: Array) -> Array:
	var rows := []
	var r := MODULE_M * 0.5 / tan(PI / SIDES)
	for i in SIDES:
		var a := TAU * i / SIDES
		rows.append(Map3DHouse.new("wall_gate" if gates.has(i) else "wall", Vector2(cos(a), sin(a)) * r, 1.0, rad_to_deg(PI / 2.0 - a)))
	return rows


func __hill(p: Vector2) -> float: return 100.0 + p.x * 0.1


func test_the_wall_runs_from_gate_to_gate() -> void:
	assert_eq(Map3DTownWall.runs_of(__ring([0]), MODULE_M, __hill).size(), 1)
	var two := Map3DTownWall.runs_of(__ring([0, 12]), MODULE_M, __hill)
	assert_eq(two.size(), 2)
	for run in two:
		assert_false(run.closed)
		assert_almost_eq(run.length(), 11.0 * MODULE_M + 2.0 * Map3DTownWall.INTO_GATE_M, 4.0)
	assert_eq(Map3DTownWall.runs_of(__ring([4, 5]), MODULE_M, __hill).size(), 1, "nothing between two gates side by side")
	assert_eq(Map3DTownWall.runs_of([], MODULE_M, __hill).size(), 0, "an open village has no wall")


func test_the_wall_stops_at_the_water() -> void:
	var ring := __ring([0])
	ring.remove_at(12)
	ring.remove_at(12)
	var runs := Map3DTownWall.runs_of(ring, MODULE_M, __hill)
	assert_eq(runs.size(), 2, "no wall across the gap the bake left")
	var bank: Vector3 = runs[0].at[runs[0].at.size() - 1]
	assert_almost_eq(Vector2(bank.x, bank.z).distance_to(ring[11].at), MODULE_M * 0.5, 0.1, "it ends with its last step")


## A square town, two steps a side.
func test_a_corner_is_sharp_and_its_faces_meet() -> void:
	var square := []
	for side in 4:
		var out := Vector2.RIGHT.rotated(side * PI / 2.0)
		for along: float in [-12.0, 12.0]:
			square.append(Map3DHouse.new("wall", out * 24.0 + out.orthogonal() * -along, 1.0, rad_to_deg(atan2(out.x, out.y))))
	var run := Map3DTownWall.runs_of(square, MODULE_M, func(_p: Vector2) -> float: return 0.0)[0]
	assert_eq(run.corners.size(), 5, "four sides")
	var far := 0.0
	for i in run.at.size():
		var p := Vector2(run.at[i].x, run.at[i].z)
		assert_true(is_equal_approx(maxf(absf(p.x), absf(p.y)), 24.0), "the line keeps to the square")
		var face := p + run.lean[i] * Map3DWallMasonry.HALF_M
		assert_almost_eq(maxf(absf(face.x), absf(face.y)), 24.0 + Map3DWallMasonry.HALF_M, 0.01, "as thick at the corner as along the side")
		far = maxf(far, face.length())
	assert_almost_eq(far, (24.0 + Map3DWallMasonry.HALF_M) * sqrt(2.0), 0.01, "its outer corner is whole")


func test_a_ring_without_a_gate_closes() -> void:
	var runs := Map3DTownWall.runs_of(__ring([]), MODULE_M, __hill)
	assert_eq(runs.size(), 1)
	assert_true(runs[0].closed)
	assert_almost_eq(runs[0].at[0], runs[0].at[runs[0].at.size() - 1], Vector3.ONE * 0.01)


func test_it_follows_the_ground_and_faces_the_field() -> void:
	for run in Map3DTownWall.runs_of(__ring([0, 9]), MODULE_M, __hill):
		for i in run.at.size():
			var p := run.at[i]
			assert_almost_eq(p.y, __hill(Vector2(p.x, p.z)), 0.3)
			assert_gt(run.out[i].dot(Vector2(p.x, p.z).normalized()), 0.9)


## The ring with a tower on the field side of its step `tower`, built.
func __built(hill: Callable) -> Map3DWallMasonry.Built:
	var rows := __ring([0])
	rows.append(Map3DHouse.new("wall_tower", rows[7].at, 1.0, rows[7].yaw_deg))
	return Map3DWallMasonry.build(Map3DTownWall.works(rows, MODULE_M, hill), true)


func test_every_triangle_is_drawn_from_the_side_its_normal_faces() -> void:
	var triangles := 0
	var wrong := 0
	for arrays: Array in __built(__hill).surfaces:
		var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var ids: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		triangles += ids.size() / 3
		for i in range(0, ids.size(), 3):
			if (v[ids[i + 2]] - v[ids[i]]).cross(v[ids[i + 1]] - v[ids[i]]).dot(n[ids[i]]) <= 0.0:
				wrong += 1
	assert_eq(wrong, 0)
	assert_lt(triangles, 40000, "a whole ring stays light")


## On a slope the walk and the battlements step; only the foot leans with the hill.
func test_the_walk_is_level_on_a_slope() -> void:
	var arrays: Array = __built(__hill).surfaces[Map3DWallMasonry.STONE]
	var n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var ids: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var heights := {}
	var tilted := 0
	for i in range(0, ids.size(), 3):
		if n[ids[i]].y < 0.999:
			continue
		heights[snappedf(v[ids[i]].y, 0.01)] = true
		if absf(v[ids[i]].y - v[ids[i + 1]].y) > 0.06 or absf(v[ids[i]].y - v[ids[i + 2]].y) > 0.06:
			tilted += 1
	assert_eq(tilted, 0)
	assert_gt(heights.size(), 8, "the hill is climbed in steps")


func test_the_layer_shows_a_settlements_wall_with_its_houses() -> void:
	var repo := SuiteData.repo()
	var ctx := Map3DContext.new(repo, WORLD)
	ctx.height_fn = __hill
	var layer := Map3DLayerWalls.new()
	layer.stone = load("res://scenes/map3d/materials/town_wall.tres")
	layer.slate = load("res://scenes/map3d/materials/town_wall_slate.tres")
	layer.ashlar = load("res://scenes/map3d/materials/town_wall_ashlar.tres")
	add_child_autofree(layer)
	layer.bind(ctx, null, null)
	var houses := {"A": __ring([0]), "B": []}
	layer.show_burgs(["A", "B"], ["A"], houses, Vector2.ZERO)
	layer.finish()
	var wall := layer.node_of("A")
	assert_not_null(wall)
	assert_null(layer.node_of("B"), "no rows, no wall")
	assert_true(wall.visible)
	assert_eq(wall.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	layer.set_lod_shown(false)
	assert_false(wall.visible, "gone with the houses' zoom")
	layer.set_lod_shown(true)
	layer.show_burgs(["B"], [], houses, Vector2.ZERO)
	assert_false(layer.node_of("A").visible, "gone with its settlement")
	var far := Vector2(9000, 0)
	layer.show_burgs(["A"], [], houses, far)
	assert_true(layer.node_of("A") != wall, "its carving is dropped far off")
	wall = layer.node_of("A")
	assert_true(wall.visible)
	assert_eq(wall.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)


func test_a_wall_lands_a_surface_a_frame_and_then_nothing_is_sought() -> void:
	var ctx := Map3DContext.new(SuiteData.repo(), WORLD)
	ctx.height_fn = __hill
	var layer := Map3DLayerWalls.new()
	layer.stone = load("res://scenes/map3d/materials/town_wall.tres")
	layer.slate = load("res://scenes/map3d/materials/town_wall_slate.tres")
	layer.ashlar = load("res://scenes/map3d/materials/town_wall_ashlar.tres")
	add_child_autofree(layer)
	layer.set_process(false)
	layer.bind(ctx, null, null)
	ctx.repo.balance["frame_share_ms"] = 6.0
	ctx.share = add_child_autofree(FrameShare.new(ctx.repo))
	ctx.share.set_process(false)
	ctx.share.steps_a_frame = 5
	layer.show_burgs(["A"], ["A"], {"A": __ring([0])}, Vector2.ZERO)
	var waited := Time.get_ticks_msec()
	var laid := 0
	while not layer.__settled or not layer.__landings.is_empty() or not layer.__jobs.is_empty():
		var landing := layer.__landings[0] if not layer.__landings.is_empty() else null
		var was := landing.laid if landing != null else 0
		layer._process(0.0)
		ctx.share.share_out()
		if landing != null:
			laid = maxi(laid, landing.laid)
			assert_lte(landing.laid - was, 2, "a surface a frame (an empty one is passed over)")
		if Time.get_ticks_msec() - waited > 20000:
			fail_test("the wall never settles")
			return
	ctx.repo.balance["frame_share_ms"] = 0.0
	assert_gt(laid, 0)
	assert_not_null(layer.__walls["A"].plain)
	assert_not_null(layer.__walls["A"].carved)


## No more than WORKERS walls are built at once, and a layer that goes calls its threads back.
func test_only_so_many_walls_are_built_at_once() -> void:
	var ctx := Map3DContext.new(SuiteData.repo(), WORLD)
	ctx.height_fn = __hill
	ctx.repo.balance["frame_share_ms"] = 6.0
	ctx.share = add_child_autofree(FrameShare.new(ctx.repo))
	ctx.share.set_process(false)
	ctx.share.steps_a_frame = Map3DLayerWalls.WORKERS
	var uploads := ctx.repo.bal("frame_uploads")
	var layer := Map3DLayerWalls.new()
	add_child(layer)
	layer.set_process(false)
	layer.bind(ctx, null, null)
	var houses := {}
	for code: String in ["A", "B", "C", "D", "E"]:
		houses[code] = __ring([0])
	layer.show_burgs(houses.keys(), [], houses, Vector2.ZERO)
	layer._process(0.0)
	assert_eq(layer.__jobs.size(), 0, "nothing is read off the ground before the share's turn")
	# the threads may be done at any time: what they made is not taken here
	ctx.repo.balance["frame_uploads"] = 0.0
	for i in Map3DLayerWalls.WORKERS + 1:
		layer._process(0.0)
		ctx.share.share_out()
		assert_eq(layer.__jobs.size() + layer.__landings.size(), i, "one a frame, from the one after they were asked for")
	if layer.__jobs.size() == Map3DLayerWalls.WORKERS:
		layer._process(0.0)
		assert_false(layer.__starting.pending, "no more at once")
	var held := layer.__jobs.duplicate()
	layer.free()
	for job: Map3DLayerWalls.Job in held:
		assert_null(job.building)
	ctx.repo.balance["frame_uploads"] = uploads
	ctx.repo.balance["frame_share_ms"] = 0.0


func test_a_layer_not_yet_bound_does_nothing() -> void:
	var layer := Map3DLayerWalls.new()
	add_child_autofree(layer)
	layer._process(0.0)
	assert_false(layer.__starting.pending)


## A wall in building stands from its first gate on; the gates and towers come with the last of it.
func test_a_wall_goes_up_in_stages() -> void:
	assert_eq([0, 22, 23, 45, 68, 89, 90].map(func(done: int) -> int: return Map3DTownWall.stage_of(done, 90)), [0, 0, 1, 2, 3, 3, 4])
	var rows := __ring([0, 12])
	rows.append(Map3DHouse.new("wall_tower", (rows[5] as Map3DHouse).at, 1.0, 0.0))
	var whole := Map3DTownWall.works(rows, MODULE_M, __hill)
	assert_eq(Map3DTownWall.in_building(whole, 0).runs.size(), 0)
	for stage: int in [1, 2, 3]:
		var part := Map3DTownWall.in_building(whole, stage)
		assert_almost_eq(part.length(), whole.length() * stage / 3.0, 0.5)
		assert_eq(part.posts.size(), 0)
		for run in part.runs:
			assert_almost_eq(run.corners[run.corners.size() - 1], run.length(), 0.01, "its last side ends where it does")
	assert_same(Map3DTownWall.in_building(whole, Map3DTownWall.STAGES), whole)


func test_the_layer_follows_the_crowns_masons() -> void:
	var repo := SuiteData.repo()
	var ctx := Map3DContext.new(repo, WORLD)
	ctx.height_fn = func(_p: Vector2) -> float: return 20.0
	var town := "redckingin"
	assert_false(ctx.wall_line(town).is_empty(), "the bake planned its line")
	var state := GameState.new()
	var game := Map3DGameView.new(repo)
	game.state_fn = func() -> GameState: return state
	var layer := Map3DLayerWalls.new()
	layer.stone = load("res://scenes/map3d/materials/town_wall.tres")
	layer.slate = load("res://scenes/map3d/materials/town_wall_slate.tres")
	layer.ashlar = load("res://scenes/map3d/materials/town_wall_ashlar.tres")
	add_child_autofree(layer)
	layer.set_process(false)
	layer.bind(ctx, game, null)
	var house := Map3DHouse.new("house", (ctx.wall_line(town)[0] as Map3DHouse).at, 1.0, 0.0)
	layer.show_burgs([town], [town], {town: [house]}, house.at)
	layer.finish()
	assert_null(layer.node_of(town), "an open town")
	var size := 0.0
	for done: int in [0, 25, 50, 75, 90]:
		var wall := TownWall.new(1, 90)
		wall.done = done
		state.town_walls[town] = wall
		layer.finish()
		var node := layer.node_of(town)
		if done == 0:
			assert_null(node)
			continue
		var faces := (node.mesh as ArrayMesh).surface_get_array_len(0)
		assert_gt(faces, size, "more of it after %d days" % done)
		size = faces
	assert_false(layer.fires_of(town).is_empty(), "its torches burn")
	state.town_walls.clear()
	layer.finish()
	assert_null(layer.node_of(town), "another campaign's town is open")
