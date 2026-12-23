extends SessionTest
## A marching piece on the real map, fed by the real play clock: a pause, the
## resume and a change of speed leave it where it is drawn.

const FixtureWorld := preload("res://tests/map3d/fixture_world.gd")

var _code := ""


func before_all() -> void:
	FixtureWorld.open_in_views("map3d_march_pause")


func after_all() -> void:
	FixtureWorld.close_in_views()


func _run(days: float) -> void:
	session.clock.step(session.kernel.data.bal("time_day_seconds") * days / float(session.clock.speed),
		func() -> bool: return true, func(_out: Dictionary) -> void: pass)


## A new reign's map with the camera near the crown's first land regiment, `_code`.
func _near_a_regiment() -> Map3DView:
	session.run(&"start_campaign", [42])
	var v := map_view()
	v.size = Vector2(800, 450)
	add_child_autofree(v)
	v.activate()
	v.set_military(true)
	v.set_process(false)
	var repo := session.kernel.data
	for r: Dictionary in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"), session.kernel.state):
		if String(r.get("is_naval", "0")) != "1" and ArmySystem.headcount(repo, r) > 0:
			_code = String(r["regiment_code"])
			break
	v.look_at_pack(_stands_at(), Map3DGeometry.distance_for_bar(repo, v._ctx.meta, repo.bal("map3d_unit_symbol_leave_scale") * 0.5, v._ctx.cam.view_size.y))
	return v


func _stands_at() -> Vector2:
	var row := Units.row(session.kernel.data, _code, session.kernel.state)
	return Vector2(float(row["x"]), float(row["y"]))


func _order_march() -> void:
	var repo := session.kernel.data
	var to := ArmyRoute.pack_to_metres(repo, _stands_at()) + Vector2i(40000, 0)
	session.fixture(func(st: GameState) -> void: ArmyRoute.set_march_m(repo, st, _code, to))


func test_a_marching_piece_holds_still_on_a_pause_and_goes_on_from_there() -> void:
	var units := _near_a_regiment()._units as Map3DLayerUnits
	_order_march()
	units.step(0.0)
	var start: Vector2 = units._walk.position_of(_code)
	session.clock.set_speed(1)
	_run(0.6)
	units.step(0.1)
	var there: Vector2 = units._walk.position_of(_code)
	assert_gt(there.distance_to(start), 1.0, "it has walked")
	session.clock.set_speed(0)
	units.step(0.1)
	assert_eq(units._walk.position_of(_code), there, "paused where it was")
	session.clock.set_speed(4)
	_run(0.0)
	units.step(0.1)
	assert_eq(units._walk.position_of(_code), there, "resumed from there, at another speed")
	_run(0.2)
	units.step(0.1)
	assert_gt((units._walk.position_of(_code) as Vector2).distance_to(start), there.distance_to(start), "and walks on")


## Units that stand cost a frame next to nothing, and one ordered to march is not left standing.
func test_standing_pieces_rest_until_the_state_moves() -> void:
	var v := _near_a_regiment()
	var units := v._units as Map3DLayerUnits
	for i in 100:   # every piece in view has turned its way
		units.step(0.1)
	var game := v._ctx.game
	var reads := [0]
	var state_fn := game.state_fn
	game.state_fn = func() -> GameState:
		reads[0] += 1
		return state_fn.call()
	assert_gt(units._build.pieces.size(), 20)
	units.step(0.1)
	assert_gt(reads[0], 0, "the step ran")
	assert_lt(reads[0], units._build.pieces.size(), "less than one look at the state for each piece")
	_order_march()
	units.step(0.0)
	var start: Vector2 = units._walk.position_of(_code)
	session.clock.set_speed(1)
	_run(0.5)
	units.step(0.1)
	assert_gt(units._walk.position_of(_code).distance_to(start), 1.0, "it marches")
