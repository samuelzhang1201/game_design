extends GutTest
## The towns' fires: where they burn, and the layer that shows them by night.

const SuiteData := preload("res://tests/suite_data.gd")
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}


func __ground(_p: Vector2) -> float: return 40.0


func __free(_square: PackedVector2Array) -> bool: return true


## A church among cottages.
func __village() -> Array:
	var rows := [Map3DHouse.new("church")]
	for k in 9:
		rows.append(Map3DHouse.new("cottage_a", Vector2.from_angle(TAU * k / 9.0) * 75.0))
	return rows


func test_an_open_fire_keeps_clear_of_every_house_and_a_bigger_place_has_more() -> void:
	var repo := SuiteData.repo()
	var types: Dictionary = repo.map3d_houses
	var village := Map3DTownFires.in_the_open(__village(), "village", repo, __ground, __free)
	assert_eq(village.size(), 1)
	for h: Map3DHouse in __village():
		var room := Vector2(village[0].at.x, village[0].at.z).distance_to(h.at) - float(types[h.type]["footprint_m"]) * 0.5
		assert_gte(room, float(repo.map3d_fire_room[Map3DTownFires.EVERY]["clear_m"]))
	assert_gt(Map3DTownFires.in_the_open(__village(), "city", repo, __ground, __free).size(), 1)
	assert_eq(Map3DTownFires.in_the_open([], "village", repo, __ground, __free).size(), 0)


## A great fire burns only where it has the room; without it a small one takes its place.
func test_a_walled_place_has_one_great_fire_with_room_round_it() -> void:
	var repo := SuiteData.repo()
	var types: Dictionary = repo.map3d_houses
	var city := Map3DTownFires.in_the_open(__village(), "city", repo, __ground, __free)
	assert_eq(city.filter(func(f: Map3DTownFires.Fire) -> bool: return f.great).size(), 1)
	assert_true(city[0].great, "the first of them")
	for h: Map3DHouse in __village():
		var room := Vector2(city[0].at.x, city[0].at.z).distance_to(h.at) - float(types[h.type]["footprint_m"]) * 0.5
		assert_gte(room, float(repo.map3d_fire_room[Map3DTownFires.EVERY]["great_clear_m"]))
	assert_false(Map3DTownFires.in_the_open(__village(), "village", repo, __ground, __free)[0].great)
	var narrow := func(square: PackedVector2Array) -> bool: return square[0].distance_to(square[1]) < 8.0
	var squeezed := Map3DTownFires.in_the_open(__village(), "city", repo, __ground, narrow)
	assert_gt(squeezed.size(), 0)
	assert_false(squeezed[0].great)


## A wall that stands round a castle alone, at the place's edge, keeps no fire from the church.
func test_a_castles_own_wall_is_not_the_places() -> void:
	var rows := __village()
	for k in 6:
		rows.append(Map3DHouse.new(Map3DTownWall.CURTAIN, Vector2(260, 0) + Vector2.from_angle(TAU * k / 6.0) * 45.0))
	var fires := Map3DTownFires.in_the_open(rows, "village", SuiteData.repo(), __ground, __free)
	assert_eq(fires.size(), 1)
	assert_lt(Vector2(fires[0].at.x, fires[0].at.z).length(), 110.0, "by the church, not in the castle")


## A church with a market before it, and one thing of `kind` in the market's middle, so large that
## no place on the market is farther than 8 m from its edge.
func __market_with(kind: String, repo: DataRepository) -> Array[Map3DTownFires.Fire]:
	var market := PackedVector2Array([Vector2(60, -25), Vector2(110, -25), Vector2(110, 25), Vector2(60, 25)])
	var reach := 10.0
	var rows := [Map3DHouse.new("church"),
		Map3DHouse.new(kind, Vector2(85, 0), reach * 2.0 / float(repo.map3d_houses[kind]["footprint_m"]))]
	var none_clear := func(_square: PackedVector2Array) -> bool: return false
	return Map3DTownFires.in_the_open(rows, "city", repo, __ground, none_clear, market)


func test_the_great_fire_stands_nearer_to_stone_and_to_a_stall_than_to_a_house() -> void:
	var repo := SuiteData.repo()
	for kind: String in ["market_cross", "well", "stall_red", "crates"]:
		var fires := __market_with(kind, repo)
		assert_eq(fires.size(), 1, kind)
		if fires.size() == 1:
			var room := Vector2(fires[0].at.x, fires[0].at.z).distance_to(Vector2(85, 0)) - 10.0
			assert_true(fires[0].great, kind)
			assert_gte(room, float(repo.map3d_fire_room[kind]["great_clear_m"]), kind)
			assert_lt(room, float(repo.map3d_fire_room[Map3DTownFires.EVERY]["great_clear_m"]), "%s: nearer than to a house" % kind)
	assert_eq(__market_with("cottage_a", repo).size(), 0, "a house there leaves the fire no room on the market")


## map3d_fire_room.csv: a row for every building, and rows only of things a fire may stand nearer to.
func test_the_fires_room_names_real_types_and_never_asks_more_than_a_house_does() -> void:
	var repo := SuiteData.repo()
	var room: Dictionary = repo.map3d_fire_room
	assert_true(room.has(Map3DTownFires.EVERY), "the row of every other building")
	var house: Dictionary = room.get(Map3DTownFires.EVERY, {"clear_m": 0, "great_clear_m": 0})
	for kind: String in room:
		var row: Dictionary = room[kind]
		assert_true(kind == Map3DTownFires.EVERY or repo.map3d_houses.has(kind), "%s is a type of map3d_houses.csv" % kind)
		assert_gt(float(row["clear_m"]), 0.0, kind)
		assert_lte(float(row["clear_m"]), float(row["great_clear_m"]), "%s: the great fire keeps farther off" % kind)
		assert_lte(float(row["clear_m"]), float(house["clear_m"]), kind)
		assert_lte(float(row["great_clear_m"]), float(house["great_clear_m"]), kind)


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
	var said: Array[int] = []
	layer.opened.connect(func(fires: Array[Map3DTownFires.Fire]) -> void: said.append(fires.size()))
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
	assert_eq(said, [30] as Array[int], "said once: the grass lays its tiles again for it")


## The view goes on to settlements whose fires are known before all of the last ones' are found: those found are said.
func test_the_fires_found_are_said_when_the_view_goes_on() -> void:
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
	var said: Array[int] = []
	layer.opened.connect(func(fires: Array[Map3DTownFires.Fire]) -> void: said.append(fires.size()))
	layer.show_burgs(houses.keys(), houses)
	layer._process(0.0)
	ctx.clear_ground.finish()
	layer._process(0.0)
	var known := layer.__open.keys()
	assert_between(known.size(), 1, 29)
	assert_eq(said.size(), 0, "not all are found")
	layer.show_burgs(known, houses)
	layer._process(0.0)
	assert_eq(said, [known.size()] as Array[int])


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
