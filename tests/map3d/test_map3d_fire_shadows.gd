extends GutTest
## Which fires throw shadows by night (Map3DFireShadows), and that they cost nothing when off.

const SuiteData := preload("res://tests/suite_data.gd")
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}


func after_each() -> void:
	Map3DFireShadows.on = true


func __row(count: int) -> Dictionary[String, Vector3]:
	var out: Dictionary[String, Vector3] = {}
	for k in count:
		out[str(k)] = Vector3(100.0 * k, 0.0, 0.0)
	return out


func test_the_nearest_throw_shadows_and_the_far_ones_none() -> void:
	var shadows := Map3DFireShadows.new()
	shadows.choose(__row(6), Vector2.ZERO, 100.0, 2, 900.0)
	shadows.step(10.0)
	assert_eq(shadows.of("0"), 1.0)
	assert_eq(shadows.of("1"), 1.0)
	assert_eq(shadows.of("2"), 0.0, "no more than the tier allows")
	shadows.choose(__row(6), Vector2.ZERO, 1000.0, 2, 900.0)
	shadows.step(10.0)
	assert_false(shadows.any(), "the camera is too far")


func test_a_shadow_comes_and_goes_slowly_and_thins_with_distance() -> void:
	var shadows := Map3DFireShadows.new()
	shadows.choose(__row(1), Vector2.ZERO, 100.0, 1, 900.0)
	shadows.step(Map3DFireShadows.FADE_S * 0.5)
	assert_almost_eq(shadows.of("0"), 0.5, 0.01)
	shadows.choose(__row(1), Vector2.ZERO, 800.0, 1, 900.0)
	shadows.step(10.0)
	assert_between(shadows.of("0"), 0.01, 0.99)
	shadows.choose({}, Vector2.ZERO, 800.0, 1, 900.0)
	shadows.step(0.01)
	assert_true(shadows.any(), "it does not vanish at once")


func test_a_fire_keeps_its_shadow_until_another_is_clearly_nearer() -> void:
	var shadows := Map3DFireShadows.new()
	var two: Dictionary[String, Vector3] = {"a": Vector3.ZERO, "b": Vector3(200, 0, 0)}
	shadows.choose(two, Vector2(95, 0), 50.0, 1, 900.0)
	shadows.choose(two, Vector2(105, 0), 50.0, 1, 900.0)
	shadows.step(10.0)
	assert_eq(shadows.of("a"), 1.0)
	shadows.choose(two, Vector2(180, 0), 50.0, 1, 900.0)
	shadows.step(10.0)
	assert_eq(shadows.of("b"), 1.0)
	assert_eq(shadows.of("a"), 0.0)


## By night the open fires of a town light with shadows, the torches of its wall without; with the
## switch off no light has one and the shadow maps take no memory.
func test_the_layer_gives_shadows_to_open_fires_alone_and_none_when_off() -> void:
	var ctx := Map3DContext.new(SuiteData.repo(), WORLD)
	ctx.height_fn = func(_p: Vector2) -> float: return 40.0
	ctx.cam.distance = 100.0
	var layer := Map3DLayerFires.new()
	add_child_autofree(layer)
	layer.bind(ctx, ctx.cam, Map3DQualityView.new(ctx.repo,
		SuiteData.filled(GraphicsTier.new(), {"tier": "low", "fire_lights": 10, "fire_shadows": 4}) as GraphicsTier), null, null)
	layer.set_process(false)
	var town := Map3DLayerFires.Town.new()
	for k in 3:
		town.fires.append(Map3DTownFires.Fire.new(Vector3(ctx.cam.target.x + 20.0 * k, 40.0, ctx.cam.target.y), 2.0, k == 1))
	town.middle = town.fires[0].at
	layer.__towns = [town] as Array[Map3DLayerFires.Town]
	layer.__seat_lights(1.0)
	layer.__wait = 100.0
	layer._process(10.0)
	assert_eq(layer.__lights.map(func(l: OmniLight3D) -> bool: return l.shadow_enabled), [false, true, false])
	assert_eq(get_viewport().positional_shadow_atlas_size, Map3DLayerFires.SHADOWS_PX)
	Map3DFireShadows.on = false
	layer.__seat_lights(1.0)
	layer.__wait = 100.0
	layer._process(10.0)
	assert_false(layer.__lights.any(func(l: OmniLight3D) -> bool: return l.shadow_enabled))
	assert_eq(get_viewport().positional_shadow_atlas_size, 0)
