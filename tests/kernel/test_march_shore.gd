extends GutTest
## A column's road keeps to the shore the map draws (MarchShore): a march-grid cell half of
## which is land is open, so a narrow bay lies across open cells.

const SuiteData := preload("res://tests/suite_data.gd")


## Open country, 9 x 5 cells of 1 km, 1 km to the pack px, with a bay from the south coast up
## to y = 3 between x = 4.2 and 4.7: no cell of it is closed.
func __bay() -> MarchPath:
	var r := DataRepository.new()
	r.map_info = {"distance_scale": "1"}
	r.balance = {"army_max_slope": 1000, "army_march_snap_cells": 3, "army_march_shore_step_m": 50}
	var land := PackedVector2Array([Vector2(0, 0), Vector2(9, 0), Vector2(9, 5), Vector2(4.7, 5),
		Vector2(4.7, 1.8), Vector2(4.2, 1.8), Vector2(4.2, 5), Vector2(0, 5)])
	r.coasts.append({"kind": "land", "polyline": land, "bbox": MapGeometry.bounds(land)})
	var bytes := PackedByteArray()
	bytes.resize(45)
	var grid := MarchPath.build(r, 9, 5, 1000, bytes)
	assert_eq(ArmyRoute.metres_per_pack_px(r), 1000, "premise: 1 km to the px")
	grid.shore = MarchShore.of(r, 9, 5, 1000)
	return grid


func test_a_road_goes_round_a_bay_its_cells_hide() -> void:
	var grid := __bay()
	var from := Vector2i(1500, 3500)
	var to := Vector2i(7500, 3500)
	assert_true(grid.clear(from, to), "premise: no closed cell on the way")
	assert_false(grid.walkable(from, to), "but water")
	var road := grid.road(from, to)
	assert_gt(road.size(), 1, "it bends")
	assert_eq(road[-1], to)
	var prev := from
	for p: Vector2i in road:
		assert_true(grid.shore.dry(prev, p), "%s -> %s is on land" % [prev, p])
		prev = p
	assert_eq(grid.road(from, Vector2i(3500, 1500)), [Vector2i(3500, 1500)], "no water between: straight on")


func test_water_is_crossed_where_no_land_leads_round() -> void:
	var grid := __bay()
	for x in range(0, 9):
		grid.closed[x] = 1      # the rows round the head of the bay
		grid.closed[9 + x] = 1
	var road := grid.road(Vector2i(1500, 3500), Vector2i(7500, 3500))
	assert_eq(road[-1], Vector2i(7500, 3500))
	assert_false(grid.shore.dry(Vector2i(1500, 3500), road[0]) and road.size() == 1, "over the bay")


func test_a_grid_with_no_coast_asks_no_shore() -> void:
	var r := DataRepository.new()
	assert_null(MarchShore.of(r, 9, 5, 1000))


## The 1st Heavy, sent 30 km west from Walbover: its road ran 8 km through the bay, more than
## its day's march, so it spent a night there. Played day by day by the kernel's own day.
func test_a_regiment_sent_past_a_bay_never_stands_in_it() -> void:
	var repo := SuiteData.loaded()
	var s := SuiteData.campaign(repo, 42)
	s.pending_event = {}
	var code := "kelvarn_1st_heavy_walbover_heavy"
	var from := ArmyRoute.pack_to_metres(repo, ArmyRoute.position_of(repo, s, Units.row(repo, code, s)))
	var to := from + Vector2i(-30000, 0)
	var grid := MarchPath.of_pack(repo)
	assert_false(grid.shore.dry(from, to), "premise: a bay lies on the straight line")
	var prev := from
	for p: Vector2i in ArmyRoute.route_m_of(repo, from, [], to):
		assert_true(grid.shore.dry(prev, p), "%s -> %s is on land" % [prev, p])
		prev = p
	ArmyRoute.set_march_m(repo, s, code, to)
	var engine := TickEngine.new(repo)
	var nights := 0
	while ArmyRoute.order_of(repo, s, code) == ArmySystem.ORDER_MARCH and nights < 20:
		engine.resolve_day(s)
		nights += 1
		var at := ArmyRoute.position_of(repo, s, Units.row(repo, code, s))
		assert_true(MapEconomy.is_dry(repo, at), "night %d is on land, at %s" % [nights, at])
	assert_between(nights, 2, 19, "it arrives, after more than a day")


## Walbover's camps stand by the bay: the way round them on its side lies over water, and the
## other is a day longer or more. A column goes through its friends' camps instead, so the days
## promised hold.
func test_the_camps_by_a_bay_do_not_send_a_column_the_long_way() -> void:
	var repo := SuiteData.loaded()
	var code := "kelvarn_1st_heavy_walbover_heavy"
	for way: Vector2i in [Vector2i(60000, 0), Vector2i(21213, -21213)]:
		var s := SuiteData.campaign(repo, 42)
		s.pending_event = {}
		var from := ArmyRoute.pack_to_metres(repo, ArmyRoute.position_of(repo, s, Units.row(repo, code, s)))
		ArmyRoute.set_march_m(repo, s, code, from + way)
		var promised := ArmyRoute.days_out(repo, s, code)
		var engine := TickEngine.new(repo)
		var days := 0
		while ArmyRoute.order_of(repo, s, code) == ArmySystem.ORDER_MARCH and days < 20:
			engine.resolve_day(s)
			days += 1
			var at := ArmyRoute.position_of(repo, s, Units.row(repo, code, s))
			assert_true(MapEconomy.is_dry(repo, at), "night %d of %s is on land" % [days, way])
		assert_between(days, 2, promised + 1, "%s: promised %d days" % [way, promised])


## The first point of the pack's sea that a march order takes: water, with a land cell near.
func __water_by_the_shore(repo: DataRepository, from: Vector2) -> Vector2:
	for step in range(1, 40):
		for d in 16:
			var at := from + Vector2(step, 0).rotated(TAU * d / 16.0)
			if not MapEconomy.is_dry(repo, at) and MapEconomy.cell_at(repo, at) >= 0:
				return at
	return Vector2(-1, -1)


func test_a_march_sent_to_the_water_ends_on_the_nearest_shore() -> void:
	var repo := SuiteData.loaded()
	var s := SuiteData.campaign(repo, 42)
	var code := "kelvarn_1st_heavy_walbover_heavy"
	var reg := Units.row(repo, code, s)
	var wet := __water_by_the_shore(repo, ArmyRoute.position_of(repo, s, reg))
	assert_gt(wet.x, 0.0, "premise: water near Walbover")
	var end := ArmyRoute.march_end(repo, reg, wet)
	assert_true(MapEconomy.is_dry(repo, end), "%s goes to %s, on land" % [wet, end])
	var inset := repo.bal("army_march_shore_step_m") / ArmyRoute.metres_per_pack_px(repo)
	for d in 64:
		var near := wet + Vector2(maxf(0.0, wet.distance_to(end) - 2.0 * inset), 0).rotated(TAU * d / 64.0)
		assert_false(MapEconomy.is_dry(repo, near), "no shore is nearer, %s" % near)
	assert_eq(ArmyRoute.march_end(repo, reg, end), end, "a point on land stays")
	assert_eq(ArmyRoute.march_end(repo, {"is_naval": "1"}, wet), wet, "and a fleet's")
	assert_eq(ArmyRoute.march_end(repo, reg, Vector2(1, 1)), Vector2(1, 1), "and the open sea, which the order check refuses")


func test_the_order_carries_the_shore_not_the_water() -> void:
	var repo := SuiteData.loaded()
	var s := SuiteData.campaign(repo, 42)
	s.pending_event = {}
	var code := "kelvarn_1st_heavy_walbover_heavy"
	var reg := Units.row(repo, code, s)
	var wet := __water_by_the_shore(repo, ArmyRoute.position_of(repo, s, reg))
	var out := ActionSystem.new(repo).execute(ActionRequest.make("ARMY_MARCH",
		{"regiment": code, "x": wet.x, "y": wet.y, "waypoints": [[wet.x, wet.y]]}), s)
	assert_true(bool(out.get("ok", false)), str(out.get("error", "")))
	var order := CourierSystem.march_order(CourierSystem.pending_for(s, code))
	var end := ArmyRoute.pack_to_metres(repo, ArmyRoute.march_end(repo, reg, wet))
	assert_eq(Vector2i(int(order.get("dest_x_m", 0)), int(order.get("dest_y_m", 0))), end)
	assert_eq(MarchRoute.from_pairs(order.get("waypoints_m", [])), [end], "its waypoint too")
