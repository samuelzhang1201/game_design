extends SessionTest
## A marching piece on the real map, fed by the real play clock: a pause, the
## resume and a change of speed leave it where it is drawn (#668).

const FixtureWorld := preload("res://tests/map3d/fixture_world.gd")


func before_all() -> void:
	FixtureWorld.open_in_views("map3d_march_pause")


func after_all() -> void:
	FixtureWorld.close_in_views()


func _run(days: float) -> void:
	session.clock.step(session.kernel.data.bal("time_day_seconds") * days / float(session.clock.speed),
		func() -> bool: return true, func(_out: Dictionary) -> void: pass)


func test_a_marching_piece_holds_still_on_a_pause_and_goes_on_from_there() -> void:
	session.run(&"start_campaign", [42])
	var v := map_view()
	v.size = Vector2(800, 450)
	add_child_autofree(v)
	v.activate()
	v.set_military(true)
	v.set_process(false)
	var repo := session.kernel.data
	var units := v._units as Map3DLayerUnits
	var code := ""
	for r: Dictionary in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"), session.kernel.state):
		if String(r.get("is_naval", "0")) != "1" and ArmySystem.headcount(repo, r) > 0:
			code = String(r["regiment_code"])
			break
	var row := Units.row(repo, code, session.kernel.state)
	var px := Vector2(float(row["x"]), float(row["y"]))
	v.look_at_pack(px, Map3DGeometry.distance_for_bar(repo, v._ctx.meta, repo.bal("map3d_unit_symbol_leave_scale") * 0.5, v._ctx.cam.view_size.y))
	session.fixture(func(st: GameState) -> void:
		ArmyRoute.set_march_m(repo, st, code, ArmyRoute.pack_to_metres(repo, px) + Vector2i(40000, 0)))
	units.step(0.0)
	var start: Vector2 = units._walk.position_of(code)
	session.clock.set_speed(1)
	_run(0.6)
	units.step(0.1)
	var there: Vector2 = units._walk.position_of(code)
	assert_gt(there.distance_to(start), 1.0, "it has walked")
	session.clock.set_speed(0)
	units.step(0.1)
	assert_eq(units._walk.position_of(code), there, "paused where it was")
	session.clock.set_speed(4)
	_run(0.0)
	units.step(0.1)
	assert_eq(units._walk.position_of(code), there, "resumed from there, at another speed")
	_run(0.2)
	units.step(0.1)
	assert_gt((units._walk.position_of(code) as Vector2).distance_to(start), there.distance_to(start), "and walks on")
