extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## A march through waypoints: the column
## walks the sampled curve (MarchRoute) leg by leg, its days measured along it;
## a march without waypoints walks the straight line.

var repo: DataRepository


func before_all() -> void:
	repo = SuiteData.flat_ground(SuiteData.repo())
	# the march's own arithmetic, from a camp slot with neighbours round it: no
	# clearance, whose halts and detours have test_army_clearance.gd
	SuiteData.no_clearance(repo)
	for key in repo.weather_odds:
		repo.weather_odds[key] = {"clear": 1, "rain": 0, "mud": 0, "snow": 0, "blizzard": 0}
	Weather.forget()


func _marcher() -> Dictionary:
	for r: Dictionary in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm")):
		if ArmyRoute.base_pace_km(repo, r) > 0 and String(r.get("is_naval", "0")) != "1" and _dry_east(r):
			return r
	return {}


## The marches here walk east from where it stands: that road must be dry
## land (a land column never stands on the sea, MapEconomy.is_dry).
func _dry_east(r: Dictionary) -> bool:
	var at := ArmyRoute.position_of(repo, SuiteData.campaign(repo, 7), r)
	var per_km := 1000.0 / float(ArmyRoute.metres_per_pack_px(repo))
	for km in range(0, 101):
		if not MapEconomy.is_dry(repo, at + Vector2(km * per_km, 0.0)):
			return false
	# and the hand-laid route's south leg from its corner, 1.5 days east
	for km in range(0, 41):
		if not MapEconomy.is_dry(repo, at + Vector2(25.0 * per_km, km * per_km)):
			return false
	return true


func _px(m: Vector2i) -> Vector2:
	return ArmyRoute.metres_to_pack(repo, m)


func _here_m(s: GameState, code: String) -> Vector2i:
	return Vector2i(s.regiments[code].x_m, s.regiments[code].y_m)


func test_a_march_without_waypoints_keeps_no_route() -> void:
	var s := SuiteData.campaign(repo, 7)
	var code := String(_marcher()["regiment_code"])
	ArmyRoute.set_march(repo, s, code, _px(_here_m(s, code) + Vector2i(50_000, 0)))
	assert_false((s.regiments[code].march != null and s.regiments[code].march.holds("route_m")), "a straight march is the old march")
	assert_false((s.regiments[code].march != null and s.regiments[code].march.holds("waypoints_m")))
	assert_eq(ArmyRoute.route_px(repo, s, code), PackedVector2Array([_px(_here_m(s, code) + Vector2i(50_000, 0))]))


func test_a_march_through_waypoints_keeps_the_sampled_curve_ahead() -> void:
	var s := SuiteData.campaign(repo, 7)
	var code := String(_marcher()["regiment_code"])
	var h := _here_m(s, code)
	var wp := h + Vector2i(30_000, 30_000)
	var dest := h + Vector2i(60_000, 0)
	ArmyRoute.set_march(repo, s, code, _px(dest), [_px(wp)])
	var curve := MarchRoute.curve([h, wp, dest], int(repo.bal("army_route_sample_m")))
	assert_eq(MarchRoute.from_pairs(s.regiments[code].march_read().route_m), curve.slice(1),
		"the curve from where it stands, the start left off")
	assert_eq(s.regiments[code].march_read().waypoints_m, [[wp.x, wp.y]])
	assert_eq(Vector2i(s.regiments[code].dest_x_m, s.regiments[code].dest_y_m), dest)
	assert_eq(ArmyRoute.waypoints_of(repo, s, code), PackedVector2Array([_px(wp)]))
	assert_eq(ArmyRoute.curve_px(repo, _px(h), [_px(wp)], _px(dest)).size(), curve.size(),
		"the maps draw the very points it walks")


## A hand-laid route: S a day east to... a corner a = 1.5 S east, then a south.
## Day 1: S east. Day 2: (a - S) to the corner, the rest S - (a - S) south;
## the corner (a waypoint) is dropped. Day 3: the rest, and it garrisons.
func test_the_column_walks_its_route_leg_by_leg() -> void:
	var s := SuiteData.campaign(repo, 7)
	var r := _marcher()
	var code := String(r["regiment_code"])
	var h := _here_m(s, code)
	var big := ArmyRoute.day_march_m(repo, s, code)
	@warning_ignore("integer_division")
	var a := big + big / 2
	var corner := h + Vector2i(a, 0)
	var dest := corner + Vector2i(0, a)
	var entry := Regiment.edit_of(s, code)
	entry.order = ArmySystem.ORDER_MARCH
	entry.dest_x_m = dest.x
	entry.dest_y_m = dest.y
	entry.march_part().route_m = [[corner.x, corner.y], [dest.x, dest.y]]
	entry.march_part().waypoints_m = [[corner.x, corner.y]]
	assert_eq(ArmyRoute.days_out(repo, s, code), 3, "2a = about 3 S: three days")
	assert_eq(ArmyRoute.heading_of(repo, s, code), Vector2.RIGHT, "it faces its first leg")
	assert_eq(ArmyMarch.march_day(repo, s), [])
	assert_eq(_here_m(s, code), h + Vector2i(big, 0), "day 1: S along the first leg")
	assert_eq(ArmyMarch.march_day(repo, s), [])
	assert_eq(_here_m(s, code), corner + Vector2i(0, big - (a - big)), "day 2: round the corner")
	assert_eq(MarchRoute.from_pairs(entry.march_read().route_m), [dest], "the corner is behind it")
	assert_eq(entry.march_read().waypoints_m, [], "and so is the waypoint")
	assert_eq(ArmyRoute.heading_of(repo, s, code), Vector2.DOWN, "it faces the second leg")
	assert_eq(ArmyMarch.march_day(repo, s), [code], "day 3: it arrives")
	assert_eq(_here_m(s, code), dest)
	assert_eq(ArmyRoute.order_of(repo, s, code), ArmySystem.ORDER_GARRISON)
	assert_false((entry.march != null and entry.march.holds("route_m")), "an arrival keeps no route")
	assert_false((entry.march != null and entry.march.holds("waypoints_m")))


func test_march_days_along_a_route_are_the_days_it_walks() -> void:
	var s := SuiteData.campaign(repo, 7)
	var r := _marcher()
	var code := String(r["regiment_code"])
	var h := _here_m(s, code)
	var wp := h + Vector2i(40_000, 60_000)
	var dest := h + Vector2i(90_000, 0)
	var promised := ArmyRoute.march_days_between(repo, s, code, _px(h), _px(dest), -1, [_px(wp)])
	var straight := ArmyRoute.march_days_between(repo, s, code, _px(h), _px(dest))
	assert_gt(promised, straight, "the bent road is the longer")
	ArmyRoute.set_march(repo, s, code, _px(dest), [_px(wp)])
	assert_eq(ArmyRoute.days_out(repo, s, code), promised, "days out reads the stored route")
	var walked := 0
	while ArmyRoute.order_of(repo, s, code) == ArmySystem.ORDER_MARCH and walked < 400:
		walked += 1
		ArmyMarch.march_day(repo, s)
	assert_eq(walked, promised, "it takes exactly the days it was promised")


func test_the_day_ahead_preview_never_touches_the_live_route() -> void:
	var s := SuiteData.campaign(repo, 7)
	var code := String(_marcher()["regiment_code"])
	var h := _here_m(s, code)
	ArmyRoute.set_march(repo, s, code, _px(h + Vector2i(60_000, 0)), [_px(h + Vector2i(5_000, 20_000))])
	var before: Array = (s.regiments[code].march_read().route_m as Array).duplicate(true)
	var entry: Regiment = s.regiments[code].clone()
	entry.march_part().route_m = s.regiments[code].march_read().route_m   # a SHALLOW copy of the route
	ArmyMarch.march_ahead(repo, s, code, entry, MarchGround.of(repo, s))
	assert_eq(s.regiments[code].march_read().route_m, before, "the live route is never walked by a preview")


func test_a_load_marches_at_its_own_pace() -> void:
	var s := SuiteData.campaign(repo, 7)
	var r := _marcher()
	var code := String(r["regiment_code"])
	var st: Regiment = s.regiments[code]
	var bare := ArmyRoute.pace_tenths(repo, ArmyRoute.base_pace_km(repo, r),
		ArmyStores.supply_score(repo, st.supplies, ArmyStores.supply_use(repo, r)),
		st.morale, st.training) * 100
	@warning_ignore("integer_division")
	var heavy := bare * ArmyStores.load_permille(repo, 30) / 1000
	assert_eq(ArmyRoute.day_step_m(repo, s, code, 30), heavy, "a thirty-day train at its own pace")
	assert_eq(ArmyRoute.day_step_m(repo, s, code), ArmyRoute.day_step_m(repo, s, code, ArmyStores.carry_of(repo, st)),
		"no load given is the standing order's")
	var h := _here_m(s, code)
	var far := _px(h + Vector2i(200_000, 0))
	assert_gt(ArmyRoute.march_days_between(repo, s, code, _px(h), far, -1, [], 30),
		ArmyRoute.march_days_between(repo, s, code, _px(h), far, -1, [], 10), "the heavy train is the slower")


func test_a_halt_drops_the_route() -> void:
	var s := SuiteData.campaign(repo, 7)
	var code := String(_marcher()["regiment_code"])
	var h := _here_m(s, code)
	ArmyRoute.set_march(repo, s, code, _px(h + Vector2i(60_000, 0)), [_px(h + Vector2i(5_000, 20_000))])
	ArmyRoute.set_garrison(repo, s, code)
	assert_false((s.regiments[code].march != null and s.regiments[code].march.holds("route_m")))
	assert_false((s.regiments[code].march != null and s.regiments[code].march.holds("waypoints_m")))
	ArmyRoute.set_march(repo, s, code, _px(h + Vector2i(60_000, 0)), [_px(h + Vector2i(5_000, 20_000))])
	ArmyRoute.set_march(repo, s, code, _px(h + Vector2i(60_000, 0)))
	assert_false((s.regiments[code].march != null and s.regiments[code].march.holds("route_m")), "a straight march replaces a bent one whole")


func test_a_route_survives_a_save_and_walks_on_the_same() -> void:
	var s := SuiteData.campaign(repo, 7)
	var code := String(_marcher()["regiment_code"])
	var h := _here_m(s, code)
	ArmyRoute.set_march(repo, s, code, _px(h + Vector2i(70_000, 10_000)), [_px(h + Vector2i(20_000, 30_000))])
	ArmyMarch.march_day(repo, s)
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq(back.regiments[code].march_read().route_m, s.regiments[code].march_read().route_m)
	assert_true(back.regiments[code].march_read().route_m[0][0] is int, "whole metres, no floats")
	assert_eq(back.regiments[code].march_read().waypoints_m, s.regiments[code].march_read().waypoints_m)
	ArmyMarch.march_day(repo, s)
	ArmyMarch.march_day(repo, back)
	assert_eq(_here_m(back, code), _here_m(s, code), "the loaded march walks on exactly as the live one")
