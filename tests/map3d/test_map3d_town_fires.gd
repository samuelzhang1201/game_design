extends GutTest
## The towns' fires: where they burn, and the layer that shows them by night.

const SuiteData := preload("res://tests/suite_data.gd")
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}


func __ground(_p: Vector2) -> float: return 40.0


func __free(_square: PackedVector2Array) -> bool: return true


## A church among cottages.
func __village() -> Array:
	var rows := [{"type": "church", "at": Vector2.ZERO, "yaw_deg": 0.0, "scale": 1.0, "height_scale": 1.0}]
	for k in 9:
		rows.append({"type": "cottage_a", "at": Vector2.from_angle(TAU * k / 9.0) * 75.0, "yaw_deg": 0.0, "scale": 1.0, "height_scale": 1.0})
	return rows


func test_an_open_fire_keeps_clear_of_every_house_and_a_bigger_place_has_more() -> void:
	var types: Dictionary = SuiteData.repo().map3d_houses
	var village := Map3DTownFires.in_the_open(__village(), "village", types, __ground, __free)
	assert_eq(village.size(), 1)
	for h: Dictionary in __village():
		var room := Vector2(village[0].at.x, village[0].at.z).distance_to(h["at"]) - float(types[h["type"]]["footprint_m"]) * 0.5
		assert_gte(room, Map3DTownFires.CLEAR_M)
	assert_gt(Map3DTownFires.in_the_open(__village(), "city", types, __ground, __free).size(), 1)
	assert_eq(Map3DTownFires.in_the_open([], "village", types, __ground, __free).size(), 0)


## A great fire burns only where it has the room; without it a small one takes its place.
func test_a_walled_place_has_one_great_fire_with_room_round_it() -> void:
	var types: Dictionary = SuiteData.repo().map3d_houses
	var city := Map3DTownFires.in_the_open(__village(), "city", types, __ground, __free)
	assert_eq(city.filter(func(f: Map3DTownFires.Fire) -> bool: return f.great).size(), 1)
	assert_true(city[0].great, "the first of them")
	for h: Dictionary in __village():
		var room := Vector2(city[0].at.x, city[0].at.z).distance_to(h["at"]) - float(types[h["type"]]["footprint_m"]) * 0.5
		assert_gte(room, Map3DTownFires.GREAT_CLEAR_M)
	assert_false(Map3DTownFires.in_the_open(__village(), "village", types, __ground, __free)[0].great)
	var narrow := func(square: PackedVector2Array) -> bool: return square[0].distance_to(square[1]) < 8.0
	var squeezed := Map3DTownFires.in_the_open(__village(), "city", types, __ground, narrow)
	assert_gt(squeezed.size(), 0)
	assert_false(squeezed[0].great)


func test_the_layer_shows_the_fires_of_the_settlements_shown() -> void:
	var ctx := Map3DContext.new(SuiteData.repo(), WORLD)
	ctx.height_fn = __ground
	var layer := Map3DLayerFires.new()
	layer.flame = load("res://scenes/map3d/materials/fire_flame.tres")
	layer.wood = load("res://scenes/map3d/materials/town_wall.tres")
	add_child_autofree(layer)
	layer.bind(ctx, ctx.cam, ctx.qual, null, null)
	var houses := {"A": __village(), "B": __village()}
	layer.show_burgs(["A", "B"], houses)
	layer.fires()
	ctx.clear_ground.finish()
	assert_eq(layer.fires().size(), 2)
	layer.show_burgs(["B"], houses)
	assert_eq(layer.fires().size(), 1)
	layer._process(0.1)
	assert_eq(layer.find_children("*", "MultiMeshInstance3D", true, false).size(), 3, "the flames, the small piles and the great ones")


## Looking for the open ground of many settlements is spread over frames: a frame takes up no more
## of them than its time allows, and the fires come once all are found.
func test_the_open_fires_are_found_a_few_a_frame() -> void:
	var ctx := Map3DContext.new(SuiteData.repo(), WORLD)
	ctx.height_fn = func(p: Vector2) -> float:
		OS.delay_usec(20)
		return __ground(p)
	var layer := Map3DLayerFires.new()
	layer.flame = load("res://scenes/map3d/materials/fire_flame.tres")
	layer.wood = load("res://scenes/map3d/materials/town_wall.tres")
	add_child_autofree(layer)
	layer.bind(ctx, ctx.cam, ctx.qual, null, null)
	layer.set_process(false)
	var houses := {}
	for i in 30:
		houses["town_%d" % i] = __village()
	layer.show_burgs(houses.keys(), houses)
	layer._process(0.0)
	assert_eq(layer.__open.size(), 0, "a worker reads the clear ground first")
	ctx.clear_ground.finish()
	layer._process(0.0)
	assert_between(layer.__open.size(), 1, 29)
	assert_eq(layer.__fires.size(), 0, "none before the last is found")
	for i in 60:
		layer._process(0.0)
	assert_eq(layer.__fires.size(), 30)


func test_every_tier_says_how_many_fires_cast_light() -> void:
	var tiers: Dictionary = SuiteData.repo().graphics_quality
	for tier: String in tiers:
		assert_true(tiers[tier].has("fire_lights"), tier)


## Every fire of the nearest settlements has its light; one that would go over the tier's number
## lies in a single glow instead of being half lit.
func test_a_settlement_is_lit_whole_or_lies_in_one_glow() -> void:
	var ctx := Map3DContext.new(SuiteData.repo(), WORLD)
	ctx.height_fn = __ground
	var layer := Map3DLayerFires.new()
	add_child_autofree(layer)
	layer.bind(ctx, ctx.cam, Map3DQualityView.new(ctx.repo, {"fire_lights": "10"}), null, null)
	layer.set_process(false)
	var near := __town(8, ctx.cam.target)
	var far := __town(8, ctx.cam.target + Vector2(900, 0))
	layer.__towns = [far, near] as Array[Map3DLayerFires.Town]
	layer.__seat_lights(1.0)
	assert_eq(layer.__lit.size(), 9, "eight fires and one glow")
	assert_gt(layer.__lit[8].at.x, ctx.cam.target.x + 800.0, "the glow is the farther one's")
	layer.__seat_lights(0.0)
	assert_eq(layer.__lit.size(), 0, "none by day")


func __town(count: int, at: Vector2) -> Map3DLayerFires.Town:
	var town := Map3DLayerFires.Town.new()
	for k in count:
		town.fires.append(Map3DTownFires.Fire.new(Vector3(at.x, 40.0, at.y), 2.8))
	town.middle = Vector3(at.x, 40.0, at.y)
	town.size = 100.0
	return town
