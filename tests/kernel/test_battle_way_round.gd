extends GutTest
## The road of a unit that leaves a battle: never through the cell of a foe who holds his line while
## a way round is open. It falls back behind its own line first, then goes past the end of the lines.
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
const Drawn := preload("res://tests/fixtures/battle_drawn_up.gd")

const COLS := 60
const CELL_M := 4000

var f: Dictionary
var at: Vector2i  ## where the leaving unit stands
var out: Vector2  ## the way back from the foe


func before_each() -> void:
	_draw_up(["infantry", "infantry"], ["infantry", "infantry"])


## Two sides in their cells, the foe across the road home, on a grid of open ground but for `walls`.
func _draw_up(att: Array, def: Array, walls := {}) -> void:
	var repo := SuiteData.no_clearance(SuiteData.repo())
	f = Drawn.draw_up(Drawn.field(repo, 9445, att, def, 600))
	at = Units.at_m(repo, f.state, f.att[0])
	out = BattleDeployment.axis_of(f.battle)
	var cells := PackedByteArray()
	cells.resize(COLS * COLS)
	for wall: Vector2i in walls:
		cells[wall.y * COLS + wall.x] = MarchPath.WATER - 1
	repo.balance["army_march_grid_px"] = 4
	MarchPath.use(repo, MarchPath.build(repo, COLS, COLS, CELL_M, cells))


## The road `f.att[0]` takes to a place `ahead_m` beyond the foe's side of the field, all of it.
func _road(ahead_m: float) -> Array:
	var to := at - Vector2i((out * ahead_m).round())
	var round_it := BattleWayRound.waypoints(f.repo, f.state, f.battle, f.att[0], to)
	return ArmyRoute.route_m_of(f.repo, at, round_it, to)


## How near the road from `at` comes to `foe`, whole metres.
func _nearest(road: Array, foe: String) -> float:
	var best := INF
	var from := Vector2(at)
	for point: Vector2i in road:
		best = minf(best, Vector2(Units.at_m(f.repo, f.state, foe)).distance_to(
			Geometry2D.get_closest_point_to_segment(Vector2(Units.at_m(f.repo, f.state, foe)), from, Vector2(point))))
		from = Vector2(point)
	return best


func test_a_road_home_through_the_foe_goes_round_him() -> void:
	for ahead: float in [12000.0, 40000.0, 80000.0]:
		var road := _road(ahead)
		for foe: String in f.def:
			assert_gt(_nearest(road, foe), float(BattleCells.cell_m(f.repo) - 100), "%d m ahead: off the cell of %s" % [ahead, foe])
		var back := road.map(func(point: Vector2i) -> float: return Vector2(point - at).dot(out))
		assert_gte(back.max(), 2.0 * BattleCells.pitch_m(f.repo) - 1.0, "two cells back first")


func test_a_road_away_from_the_foe_is_left_alone() -> void:
	var to := at + Vector2i((out * 40000.0).round())
	assert_eq(BattleWayRound.waypoints(f.repo, f.state, f.battle, f.att[0], to), [])


func test_a_foe_who_leaves_bars_no_road() -> void:
	for foe: String in f.def:
		Regiment.edit_of(f.state, foe).tie_part().battle_retreat = true
	assert_eq(BattleWayRound.waypoints(f.repo, f.state, f.battle, f.att[0], at - Vector2i((out * 40000.0).round())), [])


## `at` of the fixture with nine foes, each set down at one of `places`, off it.
func _beset(places: Array) -> void:
	_draw_up(["infantry"], range(places.size()).map(func(_i: int) -> String: return "infantry"))
	for i: int in places.size():
		var place := at + Vector2i((places[i] as Vector2).round())
		Regiment.edit_of(f.state, f.def[i]).x_m = place.x
		Regiment.edit_of(f.state, f.def[i]).y_m = place.y


func test_with_foes_on_every_side_it_breaks_through_on_the_road() -> void:
	_beset(range(6).map(func(i: int) -> Vector2: return out.rotated(TAU * i / 6) * 4000.0))
	assert_eq(BattleWayRound.waypoints(f.repo, f.state, f.battle, f.att[0], at - Vector2i((out * 40000.0).round())), [])


func test_with_foes_before_and_behind_it_goes_out_by_the_side() -> void:
	_beset([out * -3100.0, out * 3500.0])
	var road := _road(40000.0)
	for foe: String in f.def:
		assert_gt(_nearest(road, foe), float(BattleCells.cell_m(f.repo) - 100))


func test_a_foe_of_the_battle_beside_it_bars_the_road_too() -> void:
	_beset([out * -3100.0, out * -9000.0])
	var beside: String = f.def[1]
	f.battle.def.erase(beside)
	var clearance := ArmyGround.unit_radius(f.repo, Units.row(f.repo, f.att[0], f.state)) \
		+ ArmyGround.unit_radius(f.repo, Units.row(f.repo, beside, f.state))
	assert_gt(_nearest(_road(40000.0), beside), float(maxi(clearance, BattleCells.cell_m(f.repo) - 100)))


func test_fall_back_lays_the_road_round_and_keeps_it_through_a_save() -> void:
	assert_true(BattleRetreat.fall_back(f.repo, f.state, f.att[0], f.battle))
	var entry: Regiment = f.state.regiments[f.att[0]]
	var to := Vector2i(int(entry.dest_x_m), int(entry.dest_y_m))
	var planned := BattleWayRound.waypoints(f.repo, f.state, f.battle, f.att[0], to)
	entry = f.state.regiments[f.att[0]]
	assert_eq(MarchRoute.from_pairs(entry.march_read().waypoints_m), planned)
	assert_eq(MarchRoute.from_pairs(entry.march_read().route_m), ArmyRoute.route_m_of(f.repo, at, planned, to) if not planned.is_empty() else [])
	var again := GameState.from_dict(JSON.parse_string(JSON.stringify(f.state.to_dict())))
	assert_eq(JSON.stringify(again.to_dict()), JSON.stringify(f.state.to_dict()))


func test_a_unit_that_packs_its_camp_first_keeps_the_way_round() -> void:
	var entry: Regiment = f.state.regiments[f.att[0]]
	var to := at - Vector2i((out * 40000.0).round())
	var round_it := BattleWayRound.waypoints(f.repo, f.state, f.battle, f.att[0], to)
	assert_false(round_it.is_empty())
	entry = Regiment.edit_of(f.state, f.att[0])
	entry.march_part().departure = {"dest_x_m": 0, "dest_y_m": 0, "waypoints_m": [], "received_day": f.state.absolute_day()}
	entry = Regiment.edit_of(f.state, f.att[0])
	ArmyRoute.aim_entry(f.repo, entry, to, false, round_it)
	assert_eq(MarchRoute.from_pairs(entry.march_read().departure["waypoints_m"]), round_it)
	entry = Regiment.edit_of(f.state, f.att[0])
	ArmyMarch.resume_departure(f.repo, f.state, f.att[0], entry)
	assert_eq(MarchRoute.from_pairs(entry.march_read().waypoints_m), round_it, "and marches it once packed")
	assert_eq(MarchRoute.from_pairs(entry.march_read().route_m), ArmyRoute.route_m_of(f.repo, at, round_it, to))


func test_a_foe_who_comes_to_stand_across_the_road_is_gone_round_the_next_day() -> void:
	_beset([out * -30000.0])
	var entry: Regiment = f.state.regiments[f.att[0]]
	var to := at + Vector2i((out * 40000.0).round())
	entry = Regiment.edit_of(f.state, f.att[0])
	entry.tie_part().disengaging = 1
	ArmyRoute.aim_entry(f.repo, entry, to)
	BattleWayRound.look_ahead(f.repo, f.state, f.att[0])
	entry = f.state.regiments[f.att[0]]
	assert_false((entry.march != null and entry.march.holds("waypoints_m")), "nobody in the way yet")
	var across := at + Vector2i((out * 9000.0).round())
	Regiment.edit_of(f.state, f.def[0]).x_m = across.x
	Regiment.edit_of(f.state, f.def[0]).y_m = across.y
	BattleWayRound.look_ahead(f.repo, f.state, f.att[0])
	entry = f.state.regiments[f.att[0]]
	assert_gt(_nearest(MarchRoute.from_pairs(entry.march_read().route_m), f.def[0]), float(BattleCells.cell_m(f.repo) - 100))
	assert_eq(Vector2i(entry.dest_x_m, entry.dest_y_m), to, "bound for the same place")


func test_the_waypoints_of_a_march_order_are_kept() -> void:
	_beset([out * -9000.0])
	var entry: Regiment = f.state.regiments[f.att[0]]
	var through := [at - Vector2i((out * 9000.0).round())]
	entry = Regiment.edit_of(f.state, f.att[0])
	entry.tie_part().disengaging = 1
	ArmyRoute.aim_entry(f.repo, entry, at - Vector2i((out * 40000.0).round()), false, through)
	BattleWayRound.look_ahead(f.repo, f.state, f.att[0])
	entry = f.state.regiments[f.att[0]]
	assert_eq(MarchRoute.from_pairs(entry.march_read().waypoints_m), through)


func test_the_ground_shut_for_one_road_is_open_again_for_the_next() -> void:
	var grid := MarchPath.of_pack(f.repo)
	var before := grid.closed.duplicate()
	var from := grid.centre_m(Vector2i(10, 20))
	var to := grid.centre_m(Vector2i(30, 20))
	var shut := {grid.centre_m(Vector2i(20, 20)): 9000}
	var road := grid.road_round(from, to, shut)
	assert_gt(road.size(), 1, "round the shut ground")
	assert_eq(grid.closed, before)
	assert_eq(grid.road(from, to), [to])
	assert_eq(grid.road_round(from, to, shut), road)
	assert_eq(grid.road_round(from, to, {to: 48000}), [], "nothing open near the end")


func test_a_mountain_pass_the_foe_stands_in_is_gone_round_by_another() -> void:
	var walls := {}
	for y: int in COLS:
		if y not in [25, 33]:
			walls[Vector2i(18, y)] = true
	_draw_up(["infantry"], ["infantry"], walls)
	var grid := MarchPath.of_pack(f.repo)
	at = grid.centre_m(Vector2i(20, 25))
	var mine := Regiment.edit_of(f.state, f.att[0])
	mine.x_m = at.x
	mine.y_m = at.y
	var pass_m := grid.centre_m(Vector2i(18, 25))
	var theirs := Regiment.edit_of(f.state, f.def[0])
	theirs.x_m = pass_m.x
	theirs.y_m = pass_m.y
	var to := grid.centre_m(Vector2i(10, 25))
	var road := ArmyRoute.route_m_of(f.repo, at, BattleWayRound.waypoints(f.repo, f.state, f.battle, f.att[0], to), to)
	assert_gt(_nearest(road, f.def[0]), float(BattleCells.cell_m(f.repo) - 100))
	assert_gt(road.map(func(p: Vector2i) -> int: return p.y).max(), 32 * CELL_M, "by the other pass")
