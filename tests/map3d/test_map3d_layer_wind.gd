extends SessionTest
## Map3DLayerWind: the wind's one clock runs whenever the map is shown, the game
## paused or not, at real time at every game speed.


func _layer(speed: Array) -> Map3DLayerWind:
	var ctx := Map3DContext.new(session.kernel.data, {})
	ctx.game.clock_fn = func() -> int: return speed[0]
	var wind := Map3DLayerWind.new()
	add_child_autofree(wind)
	wind.bind(ctx, ctx.cam)
	return wind


func test_a_paused_clock_does_not_hold_the_wind() -> void:
	var wind := _layer([0])
	wind._process(0.5)
	assert_almost_eq(wind.live_time(), 0.5, 0.0001, "the land moves while the player stops time to look")


func test_a_running_clock_blows_at_real_time_whatever_its_speed() -> void:
	var speed := [1]
	var wind := _layer(speed)
	wind._process(0.5)
	speed[0] = 4
	wind._process(0.5)
	assert_almost_eq(wind.live_time(), 1.0, 0.0001, "a 4x clock is not a gale")


func test_tilt_reaches_the_ground_shader() -> void:
	assert_true(Map3DLayerWind.GROUND.has("tilt"), "handed to the ground material")
	assert_true(Map3DGroundWind.UNIFORMS.contains("uniform float wind_tilt"))
	assert_true(Map3DGroundWind.STAGE.contains("wind_tilt"), "the stage reads it")
	assert_true(Map3DGroundWind.STAGE.contains("mat.normal_rough.xyz = normalize("), "bends the shading normal, kept unit")
	assert_false(Map3DGroundWind.UNIFORMS.contains("wind_crop_gain"), "the first pass's gain is gone")
	var wind := Map3DLayerWind.new()
	autofree(wind)
	assert_true(wind.tilt > 0.0, "on by default")
	assert_true(Map3DGroundWind.STAGE.contains("max(wd_val, 0.0) * wind_tilt, 0.0, 0.6)"),
		"the stalks lean as far as the crest lays them (the wave itself, so it travels and keeps its AA), clamped")
	assert_false(Map3DGroundWind.STAGE.contains("wd_slope"), "not the slope: a thin line at each front, never seen")


## The waves' noise is the same picture in every game, and as random as the hashes it stands for.
func test_the_winds_noise_is_the_same_every_time() -> void:
	var points := Map3DGroundWind.noise().get_image()
	assert_eq(points.get_size(), Vector2i.ONE * Map3DGroundWind.NOISE_CELLS)
	assert_eq(points.get_data(), Map3DGroundWind.noise().get_image().get_data())
	var sum := 0
	for b in points.get_data():
		sum += b
	assert_almost_eq(sum / float(points.get_data().size()), 127.5, 2.0, "as light as dark")


## Records set_shader_param like Terrain3DMaterial.
class FakeMaterial:
	extends Resource
	var params: Dictionary = {}
	var _shader_parameters: Dictionary:
		get: return params
	var reads := 0
	func set_shader_param(key: String, value: Variant) -> void: params[key] = value
	func get_shader_param(key: String) -> Variant:
		reads += 1
		return params.get(key)


## A stand-in Terrain3D: headless has none.
class FakeTerrain:
	extends Node
	var material: Resource


func test_a_changed_export_reaches_the_ground_after_the_first_push() -> void:
	var wind := _layer([0])
	var terrain := FakeTerrain.new()
	add_child_autofree(terrain)
	var mat := FakeMaterial.new()
	terrain.material = mat
	wind.ctx.terrain = terrain
	wind._process(0.1)
	assert_almost_eq(float(mat.params.get("wind_time")), wind.live_time(), 0.0001, "the waves run on the live clock")
	assert_almost_eq(float(mat.params.get("wind_tilt")), wind.tilt, 0.0001, "the first push")
	wind.tilt = 0.3 if wind.tilt != 0.3 else 0.2
	wind.deg = 90.0
	wind._process(0.1)
	assert_almost_eq(float(mat.params.get("wind_tilt")), wind.tilt, 0.0001,
		"a later value (the inspector, a shot's --set) is handed on, not only on a reset")
	assert_almost_eq((mat.params.get("wind_dir") as Vector2).y, 1.0, 0.0001, "and the direction")
	mat.params.clear()
	wind._process(0.1)
	assert_eq(mat.params.get("wind_on"), 1.0, "a native material reset restores the wind")
	assert_eq(mat.reads, 0, "uniform checks do not synchronize with the render server")
	var replacement := FakeMaterial.new()
	terrain.material = replacement
	wind._process(0.1)
	assert_eq(replacement.params.get("wind_on"), 1.0, "a replacement material is initialized")
	assert_almost_eq(float(replacement.params.get("wind_tilt")), wind.tilt, 0.0001)
	assert_eq(replacement.reads, 0)
