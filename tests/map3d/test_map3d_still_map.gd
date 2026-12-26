extends SessionTest
## With every man at rest and the camera still, what follows them on the map works nothing out: the
## woods' clearing, the scouting fans, the duels, the king. Whatever may change what it shows wakes it,
## and then it is what it would be worked out from nothing.

const FixtureWorld := preload("res://tests/map3d/fixture_world.gd")
const Play := preload("res://tests/invasion_play.gd")
const NEAR_M := 1500.0
const REST_FRAMES := 40  ## until every piece, commander and hall of the fresh view has come to rest

var _world := FixtureWorld.save("map3d_still_map")


func before_each() -> void:
	session.run(&"start_campaign", [42])


func after_all() -> void:
	Map3DWorldCache.clear()


## The map over the crown's first land regiment, its woods an empty field of cards (the fixture has no
## bake), everybody come to rest.
func _view() -> Map3DView:
	var v := map_view(_world)
	v.size = Vector2(800, 450)
	add_child_autofree(v)
	v.activate()
	var trees := v._trees
	trees.material = Map3DLayerTrees.CARD_MAT.duplicate() as ShaderMaterial
	trees._far_m = 20000.0
	v.look_at_pack(_at(_mine()), NEAR_M)
	# the open ground is found in the background, at any frame; then one piece a frame goes to its stand
	v._ctx.clear_ground.find(v._ctx, v._qual.road_step())
	v._ctx.clear_ground.finish()
	await wait_process_frames(v._units._build.pieces.size() + REST_FRAMES)
	return v


func _mine() -> String:
	var data := session.kernel.data
	return MapRegiments.regiments_of(data, data.resolve_realm("player_realm"), session.kernel.state).filter(
		func(r: Unit) -> bool: return not r.is_naval)[0].regiment_code


func _at(code: String) -> Vector2:
	var data := session.kernel.data
	return ArmyRoute.position_of(data, session.kernel.state, Units.row(data, code, session.kernel.state))


## The clearing the woods wear, and what it would be worked out from nothing now.
func _worn(v: Map3DView) -> PackedVector4Array:
	return v._trees.material.get_shader_parameter("clear_box")


func _anew(v: Map3DView) -> PackedVector4Array:
	var camera := v._ctx.cam.camera
	var out := PackedVector4Array()
	for b in Map3DUnitGround.new().boxes(v._units, v._ctx.repo, Vector2(camera.global_position.x, camera.global_position.z),
			v._trees._far_m, 0.0, camera.get_frustum()):
		out.append(Vector4(b.at.x, b.at.y, b.half.x, b.half.y))
	return out


func test_nothing_is_worked_out_while_nobody_moves() -> void:
	var v := await _view()
	assert_true(v._units.shown, "the regiments are figures here")
	assert_gt(_worn(v).size(), 0, "they clear the woods")
	assert_eq(v._units._resting.size(), v._units._build.pieces.size(), "everybody is at rest")
	var cuts := v._trees._ground.cuts
	var stands := v._units.stands()
	await wait_process_frames(10)
	assert_eq(v._units.stands(), stands, "nobody stands elsewhere")
	assert_eq(v._trees._ground.cuts, cuts, "the clearing is not worked out again")
	assert_true(v._units._duels.idle(), "nor is a fight looked for")


func test_whatever_changes_the_clearing_wakes_it() -> void:
	var v := await _view()
	var code := _mine()
	var data := session.kernel.data
	var here := _at(code)
	var changes: Dictionary[String, Callable] = {
		"the camera moves": func() -> void: v.look_at_pack(here + Vector2(3, 1), NEAR_M),
		"it turns away from them all": func() -> void: v.look_at_pack(here + Vector2(400, 0), NEAR_M),
		"and comes back": func() -> void: v.look_at_pack(here, NEAR_M),
		"a unit stands elsewhere": func() -> void:
			var to := Vector2i(ArmyRoute.pack_to_metres(data, here)) + Vector2i(3000, 0)
			session.fixture(func(st: GameState) -> void: Play.place(data, st, code, to, ArmySystem.ORDER_STANDBY))
			session.run(&"advance_day"),  # the map walks him there over the day
		"the view is another size": func() -> void: v.size = Vector2(1000, 450),
		"the regiments are put away": func() -> void: v._units.set_shown(false),
		"and shown again": func() -> void: v._units.set_shown(true),
	}
	for what: String in changes:
		var was := _worn(v)
		var cuts := v._trees._ground.cuts
		changes[what].call()
		await wait_process_frames(REST_FRAMES)
		assert_eq(_worn(v), _anew(v), "%s: the clearing is where they stand" % what)
		assert_gt(v._trees._ground.cuts, cuts, "%s: it was worked out again" % what)
		if what == "a unit stands elsewhere":
			assert_ne(_worn(v), was, "and it went along")


func test_a_commander_on_his_way_takes_his_clearing_along() -> void:
	var v := await _view()
	var rider := Map3DCommanderRider.of_piece(v._units.built_piece(_mine()))
	assert_not_null(rider)
	var stands := v._units.stands()
	rider._stood = []
	rider._rest = []
	rider.stand(0.016)
	assert_gt(v._units.stands(), stands, "he says so, though his unit is at rest")


## The fans are cut from what the kernel says and where the men are: a march ordered while everybody
## stands still puts one up, and a halt takes it down.
func test_a_march_puts_up_the_fan_and_a_halt_takes_it_down() -> void:
	var v := await _view()
	var scouts := func() -> bool:
		return v._units._build.pieces.keys().any(func(code: String) -> bool:
			return not Sighting.scout_shape(session.kernel.data, session.kernel.state, code).is_empty())
	assert_eq(v._units.scout_codes().is_empty(), not scouts.call())
	var data := session.kernel.data
	var code: String = v._units._build.pieces.keys().filter(func(c: String) -> bool:
		var rule: ArmRule = data.arm_rules.get(MapRegiments.regiment_arm(data, Units.row(data, c, session.kernel.state)))
		return c in session.kernel.state.regiments and rule != null and rule.scout_km > 0)[0]
	v.look_at_pack(_at(code), NEAR_M)
	await wait_process_frames(REST_FRAMES)
	for order: String in [ArmySystem.ORDER_MARCH, ArmySystem.ORDER_STANDBY]:
		session.fixture(func(st: GameState) -> void: Regiment.edit_of(st, code).order = order)
		await wait_process_frames(3)
		assert_eq(code in v._units.scout_codes(), order == ArmySystem.ORDER_MARCH, order)


func test_the_king_at_rest_is_worked_out_when_something_changes() -> void:
	var v := await _view()
	var king := v._king
	king.apply_snapshot(Map3DSnapshot.new(King.from_dict({"x_m": 1000, "y_m": 2000}), []))
	king.step(0.1)
	king.step(0.1)
	var stood := king.position
	king.position = Vector3.ZERO  # what a step that works nothing out leaves alone
	king.step(0.1)
	assert_eq(king.position, Vector3.ZERO, "at rest nothing is worked out")
	var box := king.screen_rect()
	v.look_at_pack(_at(_mine()) + Vector2(5, 5), NEAR_M)
	king.step(0.1)
	assert_ne(king.screen_rect(), box, "the camera moved: his box on the screen follows")
	king.apply_snapshot(Map3DSnapshot.new(King.from_dict({"x_m": 9000, "y_m": 2000}), []))
	king.step(0.1)
	assert_ne(king.position, stood, "another place: he stands there")
