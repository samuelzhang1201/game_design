extends SessionTest
## The woods in the wind: one gust for the grass and the trees, stones that
## stand still, the weather that strengthens it handed over without stalling a frame, and
## the cards' edge chosen by the tier and the distance.

const SourceCode := preload("res://tests/source_code.gd")
const SuiteData := preload("res://tests/suite_data.gd")
const GUST := "res://scripts/map3d/wind_gust.gdshaderinc"
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0], "pack_px": [2560, 929], "sea_y": 5.0}

var __restore := Callable()


func after_each() -> void:
	if __restore.is_valid():
		__restore.call()
	__restore = Callable()
	super()


func test_the_gust_has_one_definition_worn_by_the_grass_and_the_trees() -> void:
	var gust := SourceCode.of(GUST)
	assert_eq(gust.count("float gust(vec2 p)"), 1)
	for path: String in ["res://scripts/map3d/sward.gdshader", "res://scripts/map3d/tree_card.gdshaderinc"]:
		var code := SourceCode.of(path)
		assert_string_contains(code, '#include "%s"' % GUST, path)
		assert_false(code.contains("float gust("), path + " keeps no gust of its own")
		assert_false(code.contains("float wx_noise("), path + " keeps no noise of its own")
	for size: String in ["vec2(52.0, 90.0)", "vec2(19.0, 27.0)", "GUST_SWELL_MPS = 11.0", "GUST_RIPPLE_MPS = 8.0"]:
		assert_string_contains(gust, size, "the grass's own sizes and speeds")
	for card: String in ["res://scripts/map3d/tree_card.gdshader", "res://scripts/map3d/tree_card_smooth.gdshader"]:
		assert_string_contains(SourceCode.of(card),
			'#include "res://scripts/map3d/tree_card.gdshaderinc"', card)


func test_the_weather_sizes_the_motion_and_never_its_rate() -> void:
	var code := SourceCode.of("res://scripts/map3d/tree_card.gdshaderinc")
	assert_string_contains(code, "mix(lean_m, storm_lean_m, storm)")
	assert_string_contains(code, "mix(branch_m, storm_branch_m, storm)")
	var beat := code.substr(code.find("float tt ="), 120).get_slice(";", 0)
	assert_false(beat.contains("storm"), "the beat is the clock's alone: " + beat)


func test_every_species_has_a_sway_and_stones_stand_still() -> void:
	var by_name := {}
	for r: Dictionary in SuiteData.repo().map3d_tree_species:
		var sway := float(r["sway"])
		assert_between(sway, 0.0, 1.0, String(r["name"]))
		by_name[String(r["name"])] = sway
	assert_eq(by_name["boulders"], 0.0, "stones do not sway")
	assert_lt(by_name["heather"], 0.5, "heather low")
	assert_lt(by_name["scrub"], 0.5, "scrub low")
	assert_eq(by_name["oak"], 1.0, "a tree whole")


## A repository whose near effects reach `m`, for this test alone.
func __repo_with_close(m: float) -> DataRepository:
	var repo: DataRepository = SuiteData.repo()
	var was: float = repo.bal("map3d_close_effects_m")
	repo.balance["map3d_close_effects_m"] = m
	__restore = func() -> void: repo.balance["map3d_close_effects_m"] = was
	return repo


func test_the_tier_and_the_distance_decide_the_edge() -> void:
	var repo := __repo_with_close(1000.0)
	var close: float = repo.bal("map3d_close_effects_m")
	for tier: String in ["high", "ultra"]:
		var row := Map3DQuality.row(repo, tier)
		assert_true(Map3DLayerTrees.smooth_edge(repo, row, 200.0), tier + " near: smoothed through MSAA")
		assert_false(Map3DLayerTrees.smooth_edge(repo, row, close + 1.0), tier + " far: no MSAA, the hard cut")
	for tier: String in ["low", "medium"]:
		assert_false(Map3DLayerTrees.smooth_edge(repo, Map3DQuality.row(repo, tier), 200.0), tier + ": the hard cut")


func test_the_cards_wear_the_shader_their_edge_wants() -> void:
	var repo := __repo_with_close(1000.0)
	var trees := Map3DLayerTrees.new()
	add_child_autofree(trees)
	trees.ctx = Map3DContext.new(repo, WORLD)
	trees.cam = trees.ctx.cam
	trees.qual = Map3DQualityView.new(repo, Map3DQuality.row(repo, "high"))
	trees._card_material()
	trees.ctx.cam.distance = 300.0
	trees._process(0.0)
	assert_eq(trees.material.shader, Map3DLayerTrees.SMOOTH_SHADER)
	trees.ctx.cam.distance = repo.bal("map3d_close_effects_m") + 100.0
	trees._process(0.0)
	assert_eq(trees.material.shader, Map3DLayerTrees.CARD_SHADER)
	assert_eq(trees.material.get_shader_parameter("alpha_cut"), Map3DLayerTrees.CARD_MAT.get_shader_parameter("alpha_cut"),
		"the look survives the swap")


## Hands the woods a falling weather, a new texture object on every call.
class FakeWeather:
	extends Map3DLayerWeather
	var turned := 0
	func fall_uniforms() -> Dictionary:
		return {"fall_on": 1.0, "fall_now": ImageTexture.create_from_image(Image.create(2, 2, false, Image.FORMAT_RGB8)),
			"fall_blend": 0.25 * turned}
	func maps() -> int:
		return turned


func test_the_weather_reaches_the_woods_and_its_maps_only_when_it_turns() -> void:
	var parent := Node3D.new()
	add_child_autofree(parent)
	var trees := Map3DLayerTrees.new()
	trees.name = "Trees"
	parent.add_child(trees)
	trees._card_material()
	var wind := Map3DLayerWind.new()
	parent.add_child(wind)
	var weather := FakeWeather.new()
	var wctx := Map3DContext.new(SuiteData.repo(), WORLD)
	wind.bind(wctx, wctx.cam, weather)
	wind._process(0.1)
	var m := trees.material
	assert_almost_eq(float(m.get_shader_parameter("lean_m")), wind.tree_lean_m, 0.0001, "the look is the Wind node's")
	assert_eq(m.get_shader_parameter("fall_on"), 1.0)
	var first: Texture2D = m.get_shader_parameter("fall_now")
	wind._process(0.1)
	assert_eq(m.get_shader_parameter("fall_now"), first,
		"a map set every frame rebuilt the material and held the frame for the GPU")
	weather.turned = 1
	wind._process(0.1)
	assert_ne(m.get_shader_parameter("fall_now"), first, "a turned weather is handed over")
	assert_almost_eq(float(m.get_shader_parameter("wind_time")), wind.live_time(), 0.0001)
