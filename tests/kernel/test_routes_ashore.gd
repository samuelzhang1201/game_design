extends GutTest
## tools/map_import/routes_ashore.gd leads a pack's roads round the sea by land.

const RoutesAshore = preload("res://tools/map_import/routes_ashore.gd")

const STEPS := 3


## Land 60 x 60 px with the sea over `water`.
func _sea(water: Rect2i) -> Image:
	var img := Image.create(60, 60, false, Image.FORMAT_L8)
	for y in range(water.position.y, water.end.y):
		for x in range(water.position.x, water.end.x):
			var deep := mini(mini(x - water.position.x, water.end.x - 1 - x), water.end.y - 1 - y) + 1
			img.set_pixel(x, y, Color8(deep, deep, deep))
	return img


func test_a_road_across_a_bay_goes_round_it_and_still_meets_its_town_and_its_branch() -> void:
	var sea := _sea(Rect2i(20, 0, 20, 30))
	var road := PackedVector2Array([Vector2(5, 20), Vector2(17, 20), Vector2(30, 20), Vector2(43, 20), Vector2(55, 20)])
	var branch := PackedVector2Array([Vector2(30, 20), Vector2(30, 55)])
	var towns := {Vector2(17, 20): true}
	var out := RoutesAshore.mended([road, branch], sea, [], STEPS, towns)
	for i in 2:
		assert_eq(RoutesAshore.over_sea(out[i], sea, STEPS, towns), 0.0, "course %d keeps to the land" % i)
	assert_eq([out[0][0], out[0][-1]], [road[0], road[-1]], "its ends stay")
	assert_has(out[0], Vector2(17, 20), "it still passes the town")
	assert_has(out[0], out[1][0], "the branch leaves the road where the road now runs")
	assert_lt(RoutesAshore.length_of(out[0]), 90.0, "the way round is no longer than the bay asks for")


func test_a_road_over_a_strait_stays_as_it_is() -> void:
	var road := PackedVector2Array([Vector2(5, 20), Vector2(55, 20)])
	assert_eq(RoutesAshore.mended([road], _sea(Rect2i(20, 0, 20, 60)), [], STEPS, {}), [road])


func test_a_road_down_a_river_goes_along_its_bank_and_keeps_its_town_and_its_branch() -> void:
	var river := RoutesAshore.Rivers.new()
	river.add(Vector2(0, 30), Vector2(60, 30), 0.4, 0.4)
	var road := PackedVector2Array([Vector2(5, 20), Vector2(12, 30), Vector2(20, 30), Vector2(30, 30), Vector2(40, 30), Vector2(48, 20)])
	var branch := PackedVector2Array([Vector2(30, 30), Vector2(30, 50)])
	assert_gt(RoutesAshore.in_river(road, river, STEPS), 20.0)
	assert_eq(RoutesAshore.in_river(branch, river, STEPS), 0.0, "a crossing is none")
	var out := RoutesAshore.off_rivers([road, branch], _sea(Rect2i()), river, STEPS, {})
	for i in 2:
		assert_eq(RoutesAshore.in_river(out[i], river, STEPS), 0.0, "course %d" % i)
	assert_eq([out[0][0], out[0][-1], out[1][-1]], [road[0], road[-1], branch[-1]], "the ends stay")
	assert_has(out[0], out[1][0], "the branch leaves the road where the road now runs")
	assert_lt(RoutesAshore.length_of(out[0]), RoutesAshore.length_of(road) + 4.0)
	assert_eq(RoutesAshore.off_rivers(out, _sea(Rect2i()), river, STEPS, {}), out, "a second time changes nothing")


func test_no_road_or_trail_of_the_map_runs_down_a_river() -> void:
	var repo := DataRepository.load_all("res://data")
	var drawn := RoutesAshore.drawn_rivers(repo.map_id)
	assert_false(drawn.empty())
	var wet := PackedStringArray()
	for code: String in repo.routes:
		if String(repo.routes[code]["group"]) in RoutesAshore.GROUPS and \
				RoutesAshore.in_river(repo.routes[code]["polyline"], drawn, int(repo.bal("map_route_smoothing_steps"))) > 0.0:
			wet.append(code)
	assert_eq(wet, PackedStringArray(), "run tools/map_import/routes_ashore.gd, then the map's bake")


func test_no_road_or_trail_of_the_map_runs_over_the_sea() -> void:
	var repo := DataRepository.load_all("res://data")
	var sea: Image = (load("res://assets/maps/%s/world_sea_distance.png" % repo.map_id) as Texture2D).get_image()
	var towns: Dictionary = {}
	for burg: Dictionary in repo.burgs.values():
		towns[Vector2(float(burg["x"]), float(burg["y"]))] = true
	var wet := PackedStringArray()
	for code: String in repo.routes:
		if String(repo.routes[code]["group"]) in RoutesAshore.GROUPS and RoutesAshore.over_sea(repo.routes[code]["polyline"], sea,
				int(repo.bal("map_route_smoothing_steps")), towns) > 0.0:
			wet.append(code)
	assert_eq(wet, PackedStringArray(), "run tools/map_import/routes_ashore.gd, then the map's bake")
