extends SessionTest
## Map3DWideGround, read from the built pack's own heights, and the camera over it.

const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0], "pack_px": [2560, 929], "sea_y": 5.0}

var _ctx: Map3DContext
var _bake: Image  ## the bake's own heights, a vertex each 20 m; null where the map is not built


func before_all() -> void:
	session.run(&"start_campaign", [42])
	var path := session.kernel.data.map3d_dir() + "/bake/height_war.r16"
	if FileAccess.file_exists(path):
		_bake = Image.create_from_data(6400, 2322, false, Image.FORMAT_RH, FileAccess.get_file_as_bytes(path))


func before_each() -> void:
	_ctx = Map3DContext.new(session.kernel.data, WORLD)
	_ctx.terrain = autofree(Node.new())  # a world with a terrain, so the bake is read
	_ctx.height_fn = _height


func _height(xz: Vector2) -> float:
	var at := (xz - Vector2(-64000, -23220)) / 20.0
	var i := Vector2i(at.floor()).clamp(Vector2i.ZERO, _bake.get_size() - Vector2i(2, 2))
	var f := at - Vector2(i)
	return maxf(lerpf(lerpf(_bake.get_pixelv(i).r, _bake.get_pixel(i.x + 1, i.y).r, f.x),
		lerpf(_bake.get_pixel(i.x, i.y + 1).r, _bake.get_pixel(i.x + 1, i.y + 1).r, f.x), f.y), 5.0)


## The most `height` bends from one step of 20 m to the next on the way from `from`.
func _bend(height: Callable, from: Vector2, steps: int) -> float:
	var worst := 0.0
	for i in steps:
		var a := from + Vector2(20.0 * i, 0)
		worst = maxf(worst, absf(float(height.call(a)) - 2.0 * float(height.call(a + Vector2(20, 0))) + float(height.call(a + Vector2(40, 0)))))
	return worst


func test_the_wide_ground_has_the_land_without_its_hills() -> void:
	if _bake == null:
		pending("the 3D map is not built")
		return
	var wide := Map3DWideGround.new(_ctx)
	var home := _ctx.home()
	var bare := _bend(_height, home, 300)
	assert_lt(_bend(func(xz: Vector2) -> float: return wide.mean(xz, 1000.0), home, 300), bare * 0.1)
	var sum := 0.0
	for i in 400:
		sum += _height(home + Vector2(i % 20 - 9.5, i / 20 - 9.5) * 100.0)
	assert_almost_eq(wide.mean(home, 2000.0), sum / 400.0, 40.0, "the mean height round a place")


func test_the_top_is_over_the_ground_everywhere() -> void:
	if _bake == null:
		pending("the 3D map is not built")
		return
	var wide := Map3DWideGround.new(_ctx)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var under := 0
	for i in 2000:
		var xz := Vector2(rng.randf_range(-60000, 60000), rng.randf_range(-20000, 20000))
		if wide.top(xz) + session.kernel.data.bal("map3d_camera_clear_m") < _height(xz):
			under += 1
	assert_lt(under, 10, "15 m over it the camera stands clear but for a rare cliff, where the bare ground lifts it")


func test_a_world_without_terrain_has_its_bare_ground() -> void:
	_ctx.terrain = null
	_ctx.height_fn = func(xz: Vector2) -> float: return xz.x
	var wide := Map3DWideGround.new(_ctx)
	assert_eq(wide.mean(Vector2(120, 0), 5000.0), 120.0)
	assert_eq(wide.top(Vector2(120, 0)), 120.0)


func test_a_pan_keeps_the_tilt_and_never_enters_the_ground() -> void:
	if _bake == null:
		pending("the 3D map is not built")
		return
	var rig: Map3DCameraRig = add_child_autofree(Map3DCameraRig.new())
	_ctx.cam.view_size = Vector2(800, 450)
	rig.bind(_ctx, _ctx.cam)
	for distance: float in [100.0, 300.0, 1000.0, 4500.0]:
		rig.place(_ctx.home(), distance, 30.0)
		var tilt := rig.camera().rotation.x
		var bends := 0.0
		var heights := PackedFloat64Array()
		for i in 400:
			rig.pan_by(Vector2(-6, 2))
			var at := rig.camera().position
			assert_true(at.y > _height(Vector2(at.x, at.z)), "over the ground at %d m" % int(distance))
			assert_almost_eq(rig.camera().rotation.x, tilt, 0.0001)
			heights.append(at.y)
		for i in range(1, heights.size() - 1):
			bends = maxf(bends, absf(heights[i - 1] - 2.0 * heights[i] + heights[i + 1]))
		assert_lt(bends, distance * 0.01, "no jolt from one frame to the next at %d m" % int(distance))
