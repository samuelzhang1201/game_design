extends GutTest
const SourceCode := preload("res://tests/source_code.gd")
const SuiteData := preload("res://tests/suite_data.gd")
## The blades up close (Map3DLayerSward), their levels, the ground kept bare (Map3DSwardBare).

const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}


## Wherever the eye stands on its tile, no ground within the reach is without one.
func test_the_tiles_cover_the_reach() -> void:
	var side := 56.0
	var to := 330.0
	for eye: Vector2 in [Vector2(0.1, 0.1), Vector2(55.9, 0.1), Vector2(-28.0, 55.9), Vector2(-64011.0, 23007.0)]:
		var want := Map3DLayerSward.wanted(eye, side, to)
		for i in 64:
			var p := eye + Vector2.from_angle(TAU * i / 64.0) * to
			assert_has(want, Vector2i((p / side).floor()))
		var home := Vector2i((eye / side).floor())
		assert_eq(want[0], home, "nearest first")
		var round_eye: Array = Map3DLayerSward.wanted(Vector2.ZERO, side, to).map(func(step: Vector2i) -> Vector2i: return home + step)
		assert_eq(round_eye, want as Array, "the same tiles in the same order round every eye")


## A tile's ground is read at each of the ground's own points, and at PROBES a side at most.
func test_a_tile_is_read_as_finely_as_its_ground() -> void:
	assert_eq(Map3DLayerSward.probes_for(56.0, 20.0), 4)
	assert_eq(Map3DLayerSward.probes_for(208.0, 20.0), Map3DLayerSward.PROBES)


## A zoom passes from one level to the next: the farther one stands whole before the nearer goes.
func test_the_levels_overlap() -> void:
	var rows := SuiteData.repo().map3d_sward
	assert_gt(rows.size(), 1)
	assert_eq(rows[0].from_m, 0.0)
	for i in range(1, rows.size()):
		assert_lt(rows[i].from_m, rows[i - 1].to_m)
		assert_gt(rows[i].gap_m, rows[i - 1].gap_m)
		assert_lte(rows[i].min_grain, rows[i - 1].min_grain, "a lighter tier drops the nearest first")


## A zoom in lays the levels it can see first, and a jump lays at once only what stands in sight.
func test_the_levels_are_laid_as_the_eye_comes_down_to_them() -> void:
	var levels: Array[Map3DLayerSward.Level] = []
	for to: float in [220.0, 540.0, 1150.0]:
		var level := Map3DLayerSward.Level.new()
		level.to = to
		levels.append(level)
	var order := func(height: float) -> Array:
		return Map3DLayerSward.by_need(levels, height).map(func(l: Map3DLayerSward.Level) -> float: return l.to)
	assert_eq(order.call(1100.0), [1150.0, 220.0, 540.0])
	assert_eq(order.call(300.0), [540.0, 1150.0, 220.0])
	assert_eq(order.call(50.0), [220.0, 540.0, 1150.0])
	assert_false(Map3DLayerSward.in_sight(1150.0, 1100.0), "its blades have only begun to grow")
	assert_true(Map3DLayerSward.in_sight(1150.0, 900.0))
	assert_almost_eq(float(Map3DLayerSward.MATERIAL.get_shader_parameter("to_band")), Map3DLayerSward.TO_BAND, 1e-6)


## A jump lays at once what the camera shows, and leaves the rest to the frames after it.
func test_a_jump_lays_the_tiles_in_view() -> void:
	var camera := Camera3D.new()
	(add_child_autofree(SubViewport.new()) as SubViewport).add_child(camera)
	(camera.get_parent() as SubViewport).size = Vector2i(1600, 900)
	camera.far = 5000.0
	var eye := Vector3(28.0, 60.0, 28.0)
	camera.look_at_from_position(eye, Vector3(28.0, 0.0, -120.0))
	var frame := camera.get_frustum()
	var side := 56.0
	var laid := 0
	var tiles := Map3DLayerSward.wanted(Vector2(eye.x, eye.z), side, 220.0)
	for key in tiles:
		var middle := (Vector2(key) + Vector2.ONE * 0.5) * side
		var got := Map3DLayerSward.in_view(Vector3(middle.x, 0.0, middle.y), side, 0.0, 220.0, eye, frame)
		laid += int(got)
		for a in 5:
			for b in 5:
				var p := Vector3((key.x + a / 4.0) * side, 0.0, (key.y + b / 4.0) * side)
				if camera.is_position_in_frustum(p) and eye.distance_to(p) <= 220.0:
					assert_true(got, "%s shows on the screen" % key)
	assert_between(laid, 1, tiles.size() / 2.0, "what lies behind the camera can wait")
	assert_false(Map3DLayerSward.in_view(Vector3(28.0, 0.0, -100.0), side, 400.0, 540.0, eye, frame), "nearer than its level is drawn")


func test_a_tile_is_the_triangles_its_level_says() -> void:
	for pair: Array in [[5, 2, 15], [5, 1, 5], [4, 1, 4]]:
		var arrays := Map3DLayerSward.carpet(pair[0], pair[1], 0.2).surface_get_arrays(0)
		@warning_ignore("integer_division")  # three corners a triangle
		assert_eq((arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3, int(pair[2]) * Map3DLayerSward.ROWS ** 2)
		var feet: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		assert_eq((feet[-1] * 0.5).round(), Vector2.ONE * (Map3DLayerSward.ROWS - 1), "the last tuft's cell can be told from its foot")


func test_a_road_is_bare_and_the_field_beside_it_is_not() -> void:
	var from := Map3DSwardBare.corner_for(Vector2(1000.0, -3000.0))
	var spots := {Vector2i(1, -6): PackedVector3Array([Vector3(1000.0, -3000.0, 19.0)])}
	var img := Map3DSwardBare.drawn(spots, from)
	var px := func(p: Vector2) -> float:
		var q := Vector2i(((p - from) / Map3DSwardBare.M_PER_PX).floor())
		return img.get_pixelv(q).r
	assert_eq(px.call(Vector2(1000.0, -3000.0)), 1.0)
	assert_eq(px.call(Vector2(1014.0, -2990.0)), 1.0)
	assert_eq(px.call(Vector2(1040.0, -3000.0)), 0.0)


## Turned any way, a market leaves no texel of grass inside it, and the field beside it stays.
func test_a_market_is_bare_all_over_however_it_is_turned() -> void:
	var mid := Vector2(35381.0, 11381.0)
	for turn_deg: float in [0.0, 11.0, 23.0, 30.0, 45.0, 58.0, 77.0]:
		var market := Map3DStreets.Street.new()
		market.rank = Map3DStreets.Rank.MARKET
		for corner: Vector2 in [Vector2(-37.0, -23.0), Vector2(37.0, -23.0), Vector2(37.0, 23.0), Vector2(-37.0, 23.0)]:
			market.points.append(mid + corner.rotated(deg_to_rad(turn_deg)))
		var spots: Dictionary = {}
		for s in Map3DSwardBare.market_spots(market):
			var key := Vector2i((Vector2(s.x, s.y) / Map3DSwardBare.BUCKET_M).floor())
			var got: PackedVector3Array = spots.get(key, PackedVector3Array())
			got.append(s)
			spots[key] = got
		var from := Map3DSwardBare.corner_for(mid)
		var img := Map3DSwardBare.drawn(spots, from)
		var ring := Map3DStreets.ring(market)
		var grass := 0
		var bare_outside := 0
		var lo := Vector2i(((mid - from) / Map3DSwardBare.M_PER_PX).floor()) - Vector2i.ONE * 20
		for y in range(lo.y, lo.y + 40):
			for x in range(lo.x, lo.x + 40):
				var centre := from + (Vector2(x, y) + Vector2(0.5, 0.5)) * Map3DSwardBare.M_PER_PX
				var white := img.get_pixel(x, y).r > 0.5
				# a blade is asked of the texel it stands in: every texel that touches the market
				var touches := false
				for corner: Vector2 in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5), Vector2.ZERO]:
					touches = touches or Geometry2D.is_point_in_polygon(centre + corner * Map3DSwardBare.M_PER_PX * 0.999, ring)
				if touches and not white:
					grass += 1
				if white and centre.distance_to(mid) > 44.0 + 12.0:
					bare_outside += 1
		assert_eq(grass, 0, "texels of grass on a market turned %s degrees" % turn_deg)
		assert_eq(bare_outside, 0, "the field 12 m beyond the corners of a market turned %s degrees" % turn_deg)


## A fire is found after the square was drawn: the old square stands until the new one is drawn.
func test_no_grass_stands_round_a_fire_found_after_the_square_was_drawn() -> void:
	var repo := SuiteData.repo()
	repo.balance["frame_share_ms"] = 6.0
	var ctx := Map3DContext.new(repo, WORLD)
	ctx.share = add_child_autofree(FrameShare.new(repo))
	var bare := Map3DSwardBare.new(ctx)
	var at := Vector2(-63000.0, -22000.0)  # open sea in this world: nothing is filed here
	var px := func(p: Vector2) -> float:
		# drawn from the spots filed: without a renderer a texture keeps the first image it was given
		return Map3DSwardBare.drawn(bare._spots, bare.at).get_pixelv(Vector2i(((p - bare.at) / Map3DSwardBare.M_PER_PX).floor())).r
	assert_true(bare.follow(at, 1000.0), "the first square is drawn at once")
	assert_eq(px.call(at), 0.0, "grass, before the fire is found")
	var small := Map3DTownFires.Fire.new(Vector3(at.x, 0.0, at.y), Map3DTownFires.TALL_M, true)
	var great := Map3DTownFires.Fire.new(Vector3(at.x + 200.0, 0.0, at.y), 9.0, true)
	great.great = true
	var small_m := repo.bal("map3d_sward_fire_m")
	var great_m := repo.bal("map3d_sward_great_fire_m")
	bare.add(Map3DLayerSward.trodden([small, great], small_m, great_m))
	assert_false(bare.follow(at, 1000.0), "no frame waits for the new square")
	var landed := false
	for i in 600:
		await wait_process_frames(1)
		if bare.follow(at, 1000.0):
			landed = true
			break
	assert_true(landed, "the new square lands")
	assert_eq(px.call(at), 1.0, "bare at the fire")
	assert_eq(px.call(at + Vector2(small_m - 2.0, 0.0)), 1.0, "...and as far round it as the table says")
	assert_eq(px.call(at + Vector2(small_m + 6.0, 0.0)), 0.0, "grass beyond")
	assert_eq(px.call(at + Vector2(200.0 + great_m - 2.0, 0.0)), 1.0, "a great fire has more room")
	assert_gt(small_m, Map3DSwardBare.M_PER_PX, "more than a texel of the picture, or a fire could fall between two")
	assert_false(bare.follow(at, 1000.0), "it is not drawn again while nothing new is found")
	repo.balance["frame_share_ms"] = 0.0


## The square moves by whole texels, so a road's edge never crawls under a pan.
func test_the_bare_square_keeps_its_grid() -> void:
	for eye: Vector2 in [Vector2(3.3, 7.9), Vector2(-64001.7, 22999.1)]:
		var c := Map3DSwardBare.corner_for(eye) / Map3DSwardBare.M_PER_PX
		assert_eq(c, c.round())


## A world without a Terrain3D (a map not built) grows nothing and says nothing.
func test_no_terrain_no_grass() -> void:
	var ctx := Map3DContext.new(SuiteData.repo(), WORLD)
	ctx.cam.camera = Camera3D.new()
	add_child_autofree(ctx.cam.camera)
	var themes := Map3DLayerThemes.new()
	var sward := Map3DLayerSward.new()
	add_child_autofree(sward)
	sward.build(ctx, ctx.cam, themes, null)
	sward._process(0.1)
	assert_eq(sward.tile_count(), 0)


## The grass goes on moving while the player has stopped time to look.
func test_the_wind_blows_on_a_paused_clock() -> void:
	var wind := Map3DLayerWind.new()
	add_child_autofree(wind)
	var wctx := Map3DContext.new(SuiteData.repo(), WORLD)
	wind.bind(wctx, wctx.cam)
	wind._process(0.5)
	assert_almost_eq(wind.live_time(), 0.5, 0.0001)


## The look is the material's (sward.tres): the layer hands over only the world, the level, the
## wind and the weather, never a number of the look's groups.
func test_the_look_is_the_materials() -> void:
	var code := SourceCode.of("res://scripts/map3d/sward.gdshader")
	var looks := []
	for block: String in [code.get_slice("group_uniforms look;", 1).get_slice("group_uniforms;", 0)]:
		for m: RegExMatch in RegEx.create_from_string("uniform \\w+ (\\w+)").search_all(block):
			looks.append(m.get_string(1))
	assert_gt(looks.size(), 10)
	for path: String in ["res://scripts/map3d/map3d_layer_sward.gd", "res://scripts/map3d/map3d_sward_lay.gd"]:
		var layer := SourceCode.of(path)
		for key: String in looks:
			assert_false(layer.contains('set_shader_parameter("%s"' % key), key + " is set in code")


## Without a rendering device (a headless run) a level lays nothing, and its slots still come and go.
func test_a_lay_without_a_device_lays_nothing() -> void:
	var lay := Map3DSwardLay.new(Map3DLayerSward.ROWS, 2, {}, {})
	if RenderingServer.get_rendering_device() != null:
		pass_test("a device here: the map's own run lays")
		return
	assert_false(lay.ok())
	var a := lay.take()
	var b := lay.take()
	assert_eq([a, b], [0, 1])
	assert_eq(lay.take(), -1, "two tiles at once, no more")
	lay.give_back(a)
	assert_eq(lay.take(), a)
	var tile := Map3DSwardLay.Tile.new()
	tile.slot = a
	lay.lay([tile] as Array[Map3DSwardLay.Tile])
	assert_eq(lay.textures.size(), Map3DSwardLay.FORMATS.size())


## A tuft's texels hold what the vertex shader reads, in the order it reads them.
func test_the_lay_and_the_blades_agree_on_the_texels() -> void:
	var lay_code := SourceCode.of("res://scripts/map3d/sward_lay.glsl")
	var blade_code := SourceCode.of("res://scripts/map3d/sward.gdshader")
	for i in Map3DSwardLay.FORMATS.size():
		assert_true(lay_code.contains("binding = %d" % i) and lay_code.contains("image2D d%d;" % i), "d%d written" % i)
		assert_true(blade_code.contains("uniform sampler2D d%d" % i) or blade_code.contains("uniform highp sampler2D d%d" % i), "d%d read" % i)


## Low draws today's ground; every other tier draws at least one level, the nearest reaching the eye.
func test_every_tier_draws_its_levels() -> void:
	var rows := SuiteData.repo().map3d_sward
	for tier: String in Map3DQuality.TIERS:
		var grain := Map3DQuality.row(SuiteData.repo(), tier).ground_grain
		var drawn := rows.filter(func(r: SwardLevel) -> bool: return grain > 0.0 and grain >= r.min_grain)
		assert_eq(drawn.is_empty(), tier == "low", tier)
