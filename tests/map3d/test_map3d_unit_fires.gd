extends SessionTest
## The armies' torches and campfires by night (Map3DUnitFires).

const RunDir := preload("res://tests/run_dir.gd")
const SuiteData := preload("res://tests/suite_data.gd")
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0], "pack_px": [2560, 929], "sea_y": 5.0}

var __fixture := RunDir.dir("map3d_unit_fires").path_join("test_map3d_unit_fires_world.tscn")
var __hour := 0.0  ## the hour before a test
var __marched: Array[String] = []  ## the units other tests have sent off


func before_all() -> void:
	session.run(&"start_campaign", [42])
	var world := Node3D.new()
	world.name = "Fixture"
	world.set_meta("map3d_world", WORLD)
	var units := Map3DLayerUnits.new()
	units.name = "Units"
	world.add_child(units)
	units.owner = world
	var packed := PackedScene.new()
	packed.pack(world)
	ResourceSaver.save(packed, __fixture)
	world.free()


func before_each() -> void:
	__hour = Map3DDaylight.hour()
	__stand_at(0.0)


func after_each() -> void:
	__stand_at(__hour)


## The map's hour is `h`, and the world lit by it.
func __stand_at(h: float) -> void:
	var sun: Map3DSun = autofree(Map3DSun.new())
	var sky: Map3DSky = autofree(Map3DSky.new())
	sky.environment = Environment.new()
	var daylight := Map3DDaylight.new(session.kernel.data)
	Map3DDaylight.set_hour(h)
	daylight.show(sun, sky)


func __ground(_p: Vector2) -> float: return 40.0


func __layer() -> Map3DLayerUnits:
	var ctx := Map3DContext.new(session.kernel.data, WORLD)
	ctx.height_fn = __ground
	ctx.game.state_fn = func() -> GameState: return session.kernel.state
	ctx.game.clock_fn = func() -> int: return 1
	ctx.cam.view_size = Vector2(1280, 720)
	ctx.cam.camera = Camera3D.new()
	add_child_autofree(ctx.cam.camera)
	ctx.clear_ground.__ground = Map3DCampGround.new()
	var layer := Map3DLayerUnits.new()
	add_child_autofree(layer)
	layer.bind(ctx, ctx.cam, ctx.game)
	layer.fires.wear(load("res://scenes/map3d/materials/fire_flame.tres"), load("res://scenes/map3d/materials/town_wall.tres"))
	layer.shown = true
	layer.refresh()
	return layer


func __one(layer: Map3DLayerUnits) -> String:
	for reg: Unit in MapRegiments.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state):
		var piece := layer.built_piece(reg.regiment_code)
		if piece != null and Map3DCommanderRider.of_piece(piece) != null \
				and reg.regiment_code not in __marched:
			return reg.regiment_code
	return ""


func __march(code: String) -> void:
	__marched.append(code)
	session.fixture(func(st: GameState) -> void:
		var here := ArmyRoute.position_of(session.kernel.data, st, Units.row(session.kernel.data, code, st))
		ArmyRoute.set_march(session.kernel.data, st, code, here + Vector2(60.0, 0.0))
		var stored := Regiment.edit_of(st, code)
		stored.march.departure = null
		stored.camp_state = Regiment.Camp.new()
		stored.camp_state.phase = CampSystem.NONE)


func __torches(layer: Map3DLayerUnits, code: String) -> Array:
	return layer.built_piece(code).build.node.find_children("Torch*", "BoneAttachment3D", true, false).filter(
		func(n: Node) -> bool: return not n.is_queued_for_deletion())


func test_every_arms_torch_hand_is_a_bone_of_its_figure() -> void:
	var repo := session.kernel.data
	var checked := 0
	for arm: String in repo.army_art:
		var hand := repo.army_art[arm].torch.get_slice(" ", 0)
		var path := GameArt.path(GameArt.ARMY_MODELS, arm)
		if path == "" or hand == "":
			continue
		var figure: Node = autofree((load(path) as PackedScene).instantiate())
		var skeleton: Skeleton3D = figure.find_children("*", "Skeleton3D", true, false)[0]
		assert_gte(skeleton.find_bone(hand), 0, "%s has %s" % [arm, hand])
		checked += 1
	assert_gt(checked, 5)


func test_a_unit_on_the_march_carries_torches_by_night_only() -> void:
	var layer := __layer()
	var code := __one(layer)
	assert_eq(__torches(layer, code).size(), 0, "none while it stands")
	__march(code)
	layer.step(0.3)
	layer.step(0.3)
	var piece := layer.built_piece(code)
	assert_eq(__torches(layer, code).size(), ceili(piece.build.figures / float(Map3DUnitFires.BEARERS)) + 1, "some men and the commander")
	__stand_at(12.0)
	layer.step(0.3)
	assert_eq(__torches(layer, code).size(), 0, "put out at dawn")
	assert_eq(layer.fires.lights().size(), 0)


func test_a_torch_stands_upright_in_the_hand() -> void:
	var layer := __layer()
	var code := __one(layer)
	__march(code)
	layer.step(0.3)
	layer.step(0.3)
	var piece := layer.built_piece(code)
	var fig: Node3D = piece.build.figs[0]
	var skeleton: Skeleton3D = fig.find_children("*", "Skeleton3D", true, false)[0]
	var hand := session.kernel.data.army_art[piece.build.model].torch
	var pose := Map3DUnitFires.march_pose(skeleton, hand, Map3DUnits.find_anim(fig))
	var up := Map3DUnitRig.local_to(fig, skeleton).basis.orthonormalized() * pose.orthonormalized() * layer.fires.__grips[piece.build.model].orthonormalized() * Vector3.UP
	assert_almost_eq(up.y, 1.0, 0.001)


func test_a_standing_unit_has_one_campfire_clear_of_the_town_and_goes_on_resting() -> void:
	var layer := __layer()
	for i in 3:
		layer.step(0.3)
	var code := __one(layer)
	var fire := layer.fires.__units[code].nodes
	assert_eq(fire.size(), 1)
	assert_gt(Vector2(fire[0].global_position.x, fire[0].global_position.z).distance_to(layer.shown_positions()[code]),
		layer.built_piece(code).build.half_w_m * layer.built_piece(code).seat.camp_scale, "outside its men")
	assert_true(layer.rests(code), "a flame wakes no unit")
	var had := fire[0]
	layer.step(0.3)
	assert_same(layer.fires.__units[code].nodes[0], had, "it is laid once")
	var at: Vector2 = layer.shown_positions()[code]
	layer.ctx.clear_ground.__ground.keep_off(PackedVector2Array([at + Vector2(-900, -900), at + Vector2(900, -900), at + Vector2(900, 900), at + Vector2(-900, 900)]))
	layer.fires.clear()
	layer.step(0.3)
	assert_eq(layer.fires.__units[code].nodes.size(), 0, "none among the houses")


func test_the_armies_lights_come_out_of_the_tiers_number() -> void:
	var units := __layer()
	units.step(0.3)
	assert_gt(units.fires.lights().size(), 4)
	var towns := Map3DLayerFires.new()
	add_child_autofree(towns)
	towns.set_process(false)
	units.ctx.cam.target = units.shown_positions()[__one(units)]
	towns.bind(units.ctx, units.ctx.cam, Map3DQualityView.new(session.kernel.data,
		SuiteData.filled(GraphicsTier.new(), {"tier": "low", "fire_lights": 4}) as GraphicsTier), null, null)
	towns.share_with(units.fires)
	towns.light_view_m = 1000000.0
	towns.__seat_lights(1.0)
	assert_eq(towns.__lit.size(), 4)


func test_a_ghost_has_no_fire() -> void:
	var layer := __layer()
	var foe := String(session.kernel.state.foes.keys()[0]) if not session.kernel.state.foes.is_empty() else ""
	if foe == "":
		pass_test("no foe in this reign")
		return
	session.fixture(func(st: GameState) -> void: Sighting.record(st, "unit:" + foe, Sighting.unit_entry(st, foe, "spy", 100)))
	layer.refresh()
	layer.step(0.3)
	for code in layer.fires.__units:
		assert_false(code.begins_with(Sighting.GHOST_CODE))
