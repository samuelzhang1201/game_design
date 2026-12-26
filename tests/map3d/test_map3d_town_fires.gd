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
	var types := repo.map3d_houses
	var village := Map3DTownFires.in_the_open(__village(), "village", repo, __ground, __free)
	assert_eq(village.size(), 1)
	for h: Map3DHouse in __village():
		var room := Vector2(village[0].at.x, village[0].at.z).distance_to(h.at) - types[h.type].footprint_m * 0.5
		assert_gte(room, repo.map3d_fire_room[Map3DTownFires.EVERY].clear_m)
	assert_gt(Map3DTownFires.in_the_open(__village(), "city", repo, __ground, __free).size(), 1)
	assert_eq(Map3DTownFires.in_the_open([], "village", repo, __ground, __free).size(), 0)


## A great fire burns only where it has the room; without it a small one takes its place.
func test_a_walled_place_has_one_great_fire_with_room_round_it() -> void:
	var repo := SuiteData.repo()
	var types := repo.map3d_houses
	var city := Map3DTownFires.in_the_open(__village(), "city", repo, __ground, __free)
	assert_eq(city.filter(func(f: Map3DTownFires.Fire) -> bool: return f.great).size(), 1)
	assert_true(city[0].great, "the first of them")
	for h: Map3DHouse in __village():
		var room := Vector2(city[0].at.x, city[0].at.z).distance_to(h.at) - types[h.type].footprint_m * 0.5
		assert_gte(room, repo.map3d_fire_room[Map3DTownFires.EVERY].great_clear_m)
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
		Map3DHouse.new(kind, Vector2(85, 0), reach * 2.0 / repo.map3d_houses[kind].footprint_m)]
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
			assert_gte(room, repo.map3d_fire_room[kind].great_clear_m, kind)
			assert_lt(room, repo.map3d_fire_room[Map3DTownFires.EVERY].great_clear_m, "%s: nearer than to a house" % kind)
	assert_eq(__market_with("cottage_a", repo).size(), 0, "a house there leaves the fire no room on the market")


## map3d_fire_room.csv: a row for every building, and rows only of things a fire may stand nearer to.
func test_the_fires_room_names_real_types_and_never_asks_more_than_a_house_does() -> void:
	var repo := SuiteData.repo()
	var room := repo.map3d_fire_room
	assert_true(room.has(Map3DTownFires.EVERY), "the row of every other building")
	var house: FireRoom = room.get(Map3DTownFires.EVERY, FireRoom.new())
	for kind: String in room:
		var row := room[kind]
		assert_true(kind == Map3DTownFires.EVERY or repo.map3d_houses.has(kind), "%s is a type of map3d_houses.csv" % kind)
		assert_gt(row.clear_m, 0.0, kind)
		assert_lte(row.clear_m, row.great_clear_m, "%s: the great fire keeps farther off" % kind)
		assert_lte(row.clear_m, house.clear_m, kind)
		assert_lte(row.great_clear_m, house.great_clear_m, kind)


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


## A layer that shows the fires of `count` villages, its work shared out over frames, `steps` of it in
## each (FrameShare).
func __layer_of(ctx: Map3DContext, count: int, steps: int) -> Map3DLayerFires:
	ctx.height_fn = __ground
	ctx.repo.balance["frame_share_ms"] = 6.0
	ctx.share = add_child_autofree(FrameShare.new(ctx.repo))
	ctx.share.set_process(false)
	ctx.share.steps_a_frame = steps
	var layer := Map3DLayerFires.new()
	layer.flame = load("res://scenes/map3d/materials/fire_flame.tres")
	layer.wood = load("res://scenes/map3d/materials/town_wall.tres")
	add_child_autofree(layer)
	layer.bind(ctx, ctx.cam, ctx.qual, null, null)
	layer.set_process(false)
	var houses := {}
	for i in count:
		houses["town_%d" % i] = __village()
	layer.show_burgs(houses.keys(), houses)
	return layer


func __frame(layer: Map3DLayerFires) -> void:
	layer._process(0.0)
	layer.ctx.share.share_out()


func after_each() -> void:
	SuiteData.repo().balance["frame_share_ms"] = 0.0


## Looking for the open ground of many settlements is spread over frames, a settlement a step, and
## the fires come once all are found.
func test_the_open_fires_are_found_a_settlement_a_step() -> void:
	var ctx := Map3DContext.new(SuiteData.repo(), WORLD)
	var layer := __layer_of(ctx, 5, 1)
	var said: Array[int] = []
	layer.opened.connect(func(fires: Array[Map3DTownFires.Fire]) -> void: said.append(fires.size()))
	for i in 3:
		__frame(layer)
	assert_eq(layer.__open.size(), 0, "a worker reads the clear ground first")
	ctx.clear_ground.finish()
	__frame(layer)  # handed over in this one, begun in the next
	for i in 4:
		__frame(layer)
		assert_eq(layer.__open.size(), i + 1)
	assert_eq(layer.__fires.size(), 0, "none before the last is found")
	for i in 2:
		__frame(layer)
	assert_eq(layer.__fires.size(), 5)
	assert_eq(said, [5] as Array[int], "said once: the grass lays its tiles again for it")
	assert_false(layer.is_making(), "nothing is left to do")


## The view goes on to settlements whose fires are known before all of the last ones' are found: those found are said.
func test_the_fires_found_are_said_when_the_view_goes_on() -> void:
	var ctx := Map3DContext.new(SuiteData.repo(), WORLD)
	var layer := __layer_of(ctx, 30, 1)
	var said: Array[int] = []
	layer.opened.connect(func(fires: Array[Map3DTownFires.Fire]) -> void: said.append(fires.size()))
	for i in 2:
		__frame(layer)  # the walls' fires first, then the clear ground is asked for
	ctx.clear_ground.finish()
	__frame(layer)  # handed over in this one, begun in the next
	for i in 3:
		__frame(layer)
	var known := layer.__open.keys()
	assert_eq(known.size(), 3)
	assert_eq(said.size(), 0, "not all are found")
	layer.show_burgs(known, layer.__of)
	for i in 2:
		__frame(layer)
	assert_eq(said, [3] as Array[int])


## Walls whose masons follow a ring through the place where the village's fire burnt.
class __NewWall extends Map3DLayerWalls:
	var ring: Array = []


	func crown_line(_code: String) -> Array: return ring
	func fires_of(_code: String) -> Array[Map3DTownFires.Fire]: return []


## A town the crown walls keeps its fires off the new wall, and inside it.
func test_a_new_wall_moves_the_open_fires() -> void:
	var ctx := Map3DContext.new(SuiteData.repo(), WORLD)
	ctx.height_fn = __ground
	var layer := Map3DLayerFires.new()
	layer.flame = load("res://scenes/map3d/materials/fire_flame.tres")
	layer.wood = load("res://scenes/map3d/materials/town_wall.tres")
	add_child_autofree(layer)
	var walls: __NewWall = autofree(__NewWall.new())
	layer.bind(ctx, ctx.cam, ctx.qual, null, walls)
	layer.show_burgs(["A"], {"A": __village()})
	layer.fires()
	ctx.clear_ground.finish()
	var before := layer.fires()[0].at
	var church: Vector2 = (__village()[0] as Map3DHouse).at
	var out := church.direction_to(Vector2(before.x, before.z))
	var middle := Vector2(before.x, before.z) - out * 110.0
	for i in 32:
		var way := Vector2.from_angle(TAU * i / 32.0 + out.angle())
		walls.ring.append(Map3DHouse.new("wall", middle + way * 110.0, 1.0, rad_to_deg(PI / 2.0 - way.angle())))
	walls.wall_built.emit("A")
	assert_eq(layer.fires().size(), 1)
	for fire in layer.fires():
		for step: Map3DHouse in walls.ring:
			assert_gt(step.at.distance_to(Vector2(fire.at.x, fire.at.z)), 6.0, "clear of the wall")
		assert_lt(Vector2(fire.at.x, fire.at.z).distance_to(middle), 110.0, "inside it")


## Every fire of the nearest settlements has its light; one that would go over the tier's number
## lies in a single glow instead of being half lit.
func test_a_settlement_is_lit_whole_or_lies_in_one_glow() -> void:
	var ctx := Map3DContext.new(SuiteData.repo(), WORLD)
	ctx.height_fn = __ground
	var layer := Map3DLayerFires.new()
	add_child_autofree(layer)
	layer.bind(ctx, ctx.cam, Map3DQualityView.new(ctx.repo,
		SuiteData.filled(GraphicsTier.new(), {"tier": "low", "fire_lights": 10}) as GraphicsTier), null, null)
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


## The map's load leaves the first frames neither the wood to make nor the clear ground to send for.
func test_a_maps_load_makes_what_the_fires_need_once() -> void:
	var ctx := Map3DContext.new(SuiteData.repo(), WORLD)
	var layer := __layer_of(ctx, 3, 1)
	var houses := Map3DLayerHouses.new()
	houses.fires = layer
	houses.finish()
	assert_eq(layer.find_children("*", "MultiMeshInstance3D", true, false).size(), 3, "the flames, the small piles and the great ones")
	ctx.clear_ground.finish()
	assert_not_null(ctx.clear_ground.__ground, "it was sent for")
	houses.free()
