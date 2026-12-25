extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## The weather's look on the ground:
## Map3DLayerWeather hands the field to the terrain material and turns it to
## the next spell's as the spell ends. The material is a stand-in: headless
## has no Terrain3D.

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

var repo: DataRepository
var state: GameState
var ctx: Map3DContext
var mat: FakeMaterial
var share := 0.0


func before_each() -> void:
	repo = SuiteData.repo()
	state = SuiteData.campaign(repo, 7)
	ctx = Map3DContext.new(repo, {"pack_origin": [0.0, 0.0], "m_per_px": 50.0})
	ctx.game.state_fn = func() -> GameState: return state
	ctx.game.day_fn = func() -> float: return share
	mat = FakeMaterial.new()
	share = 0.0


func _layer() -> Map3DLayerWeather:
	var w := Map3DLayerWeather.new()
	w.bind(ctx, ctx.cam, ctx.game, mat)
	return w


func test_a_step_puts_the_field_on_the_ground() -> void:
	_layer().step()
	assert_eq(mat.params.get("weather_on"), 1.0)
	assert_true(mat.params.get("weather_now") is ImageTexture, "this spell's field")
	assert_true(mat.params.get("weather_next") is ImageTexture, "and the next's")
	var look := Map3DWeatherLook.shared()
	assert_eq(mat.params.get("weather_step_px"), float(look.field_step_px))
	assert_eq(mat.params.get("weather_snow_detail"), look.snow_detail,
		"every look value comes from weather_look.tres")
	assert_eq(mat.params.get("weather_haze_color"), look.haze_color)
	assert_eq(mat.params.get("weather_blend"), 0.0, "the first day of a spell is wholly its own")


func test_the_ground_turns_to_the_next_spell_as_the_spell_ends() -> void:
	var w := _layer()
	state.day = int(repo.bal("weather_spell_days"))  # the spell's last day
	share = 1.0
	w.step()
	assert_almost_eq(float(mat.params["weather_blend"]), 1.0, 0.001)


func test_a_lost_uniform_is_put_back() -> void:
	var w := _layer()
	w.step()
	mat.params.clear()  # Terrain3D rebuilt its material
	w.step()
	assert_eq(mat.params.get("weather_on"), 1.0)
	assert_not_null(mat.params.get("weather_now"))
	assert_eq(mat.reads, 0, "uniform checks do not synchronize with the render server")
	var replacement := FakeMaterial.new()
	w.bind(ctx, ctx.cam, ctx.game, replacement)
	w.step()
	assert_eq(replacement.params.get("weather_on"), 1.0, "a replacement material is initialized")
	assert_not_null(replacement.params.get("weather_now"))
	assert_eq(replacement.reads, 0)


func test_a_forced_sky_covers_every_province() -> void:
	var w := _layer()
	w.set_override("snow")
	w.step()
	var p: Dictionary = repo.provinces[repo.provinces.keys()[0]]
	var xz := ctx.to_world(Vector2(float(p["center_x"]), float(p["center_y"])))
	assert_gt(w.look_at(xz).b, 0.5, "snow under a forced snowfall")
	w.set_override("snow,rain")
	w.step()
	var kinds := {}
	for code: String in repo.provinces:
		kinds[w.kind_of(code)] = true
	assert_eq(kinds.keys().size(), 2, "a list is shared out among the provinces")


func test_neither_a_blend_nor_a_turned_spell_makes_other_maps_to_be_bound() -> void:
	var w := _layer()
	var days := int(repo.bal("weather_spell_days"))
	state.day = days  # the spell's last day: its blend under way
	share = 0.2
	w.step()
	w.finish_next()
	var maps := w.maps()
	var turns := w.turns()
	for s: float in [0.4, 0.6, 0.8]:
		share = s
		w.step()
	assert_gt(w.turns(), turns, "the ground follows the blend")
	assert_eq(w.maps(), maps, "the woods' maps were set again on every frame of a blend (~30 ms each)")
	var worn := w.texture("ground_now")
	state.day = days + 1  # the next spell
	share = 0.0
	w.step()
	assert_eq(w.maps(), maps, "a turned spell fills the maps there are")
	assert_same(w.texture("ground_now"), worn)


## A map set on a material makes the renderer take up again every house that wears it: with it in
## every frame the main thread had three times its work on a spell's whole last day.
func test_the_houses_follow_a_blend_without_being_handed_the_maps_again() -> void:
	var houses: Map3DLayerHouses = autofree(Map3DLayerHouses.new())
	var roof := ShaderMaterial.new()
	roof.shader = preload("res://scripts/map3d/house_surface.gdshader")
	houses.surface_mats.append(roof)
	var w := Map3DLayerWeather.new()
	w.bind(ctx, ctx.cam, ctx.game, mat, null, houses)
	var days := int(repo.bal("weather_spell_days"))
	state.day = days
	share = 0.4
	w.step()
	w.finish_next()
	w.step()
	assert_true(roof.get_shader_parameter("weather_now") is ImageTexture, "the roofs wear the weather")
	var mark := PlaceholderTexture2D.new()  # stands until somebody hands the map over again
	roof.set_shader_parameter("weather_now", mark)
	share = 0.8
	w.step()
	assert_almost_eq(float(roof.get_shader_parameter("weather_blend")), w.blend(), 0.0001, "the blend is followed")
	assert_eq(roof.get_shader_parameter("weather_now"), mark, "a moving blend set the houses' maps again")
	state.day = days + 1
	share = 0.0
	w.step()
	assert_eq(roof.get_shader_parameter("weather_now"), mark, "nor does a turned spell: it fills the maps they wear")
	w.set_override("snow")
	w.step()
	assert_ne(roof.get_shader_parameter("weather_now"), mark, "another sky altogether hands them over")


## Frames with something to share out: one step in each.
func _shared() -> FrameShare:
	repo.balance["frame_share_ms"] = 6.0
	var out: FrameShare = add_child_autofree(FrameShare.new(repo))
	out.set_process(false)
	out.steps_a_frame = 1
	ctx.share = out
	return out


## A turned spell's maps go to the graphics card one a frame, and nobody sees them go: until both of
## this spell's are there the ground wears the slot that has them, the next one's.
func test_a_turned_spells_maps_come_one_a_frame_and_the_sky_does_not_flicker() -> void:
	var frames := _shared()
	var w := _layer()
	var days := int(repo.bal("weather_spell_days"))
	state.day = days
	share = 1.0
	w.step()
	assert_almost_eq(w.blend(), 1.0, 0.001)
	var at := ctx.to_world(Vector2(300.0, 300.0))
	var before := w.look_at(at)
	state.day = days + 1
	share = 0.0
	var blends: Array[float] = []
	for i in 3:
		w.step()
		blends.append(w.blend())
		assert_eq(w.look_at(at), before, "the sky is the one the last spell turned to")
		frames.share_out()
	assert_eq(blends, [1.0, 1.0, 0.0] as Array[float])


## When a spell turns, the field after it is built OFF the main thread (it
## costs ~13 ms); once it lands it is exactly the field a
## synchronous build gives.
func test_the_spell_after_next_is_built_off_the_main_thread_and_lands_whole() -> void:
	_shared()
	var w := _layer()
	w.step()
	var days := int(repo.bal("weather_spell_days"))
	state.day = 1 + days  # the next spell's first day
	w.step()
	assert_true(w.building_next(), "the next spell's field is a worker's job")
	w.finish_next()
	assert_false(w.building_next())
	var want := Map3DWeatherField.new(repo).build(repo, state, w.spell() + 1)
	assert_true(w.next_ground().get_data() == want.ground.get_data(),
		"the worker's field is the synchronous one")


func test_a_blend_never_turns_toward_a_field_still_being_built() -> void:
	_shared()
	var w := _layer()
	w.step()
	var days := int(repo.bal("weather_spell_days"))
	state.day = 1 + days
	w.step()
	state.day = 2 * days  # the spell's last day, its blend under way
	share = 0.9
	w.step()
	assert_false(w.building_next(), "the blend waited for its field")
	var want := Map3DWeatherField.new(repo).build(repo, state, w.spell() + 1)
	assert_true(w.next_ground().get_data() == want.ground.get_data())


func test_off_leaves_the_ground_alone() -> void:
	repo.balance["map3d_weather_look"] = 0.0
	_layer().step()
	assert_false(mat.params.has("weather_on"))
