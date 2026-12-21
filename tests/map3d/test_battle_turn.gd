extends GutTest
const Fixture := preload("res://tests/map3d/piece_fixture.gd")
## A battle figure's turn in place is STEPPED: Map3DBattleWalk.eased names its turns,
## Map3DUnitTurn.step_figure poses the figure by its arm's pivot provider from the shared cache,
## a bounded number of solves a frame.

const SuiteData := preload("res://tests/suite_data.gd")

var _repo: DataRepository


func before_all() -> void:
	_repo = SuiteData.repo()


func before_each() -> void:
	Map3DUnitTurn.solved.clear()
	Map3DUnitTurn.spent = [-1, 0]


## One battle figure of `arm` standing its guard: [piece, child, anim].
func _figure(arm: String) -> Array:
	var model := (load("res://scenes/models/units/%s.tscn" % arm) as PackedScene).instantiate() as Node3D
	add_child_autofree(model)
	var anim := Map3DUnits.find_anim(model)
	anim.play(Map3DAnimator.clip_named(anim, "GARRISON"))
	anim.seek(0.2, true)
	var child := Fixture.figure(model, [anim])
	child.figure.walking = true
	var piece := Fixture.battle(null)
	piece.build.model = arm
	piece.build.anims = [anim]
	piece.clip.action = "MARCH"
	return [piece, child, anim]


func _locals(anim: AnimationPlayer) -> Array:
	var skeleton := Map3DLocomotionPolicy.skeleton(anim)
	return range(skeleton.get_bone_count()).map(func(b: int) -> Transform3D: return skeleton.get_bone_pose(b))


## The most any bone differs between two poses: metres moved plus radians turned.
func _apart(a: Array, b: Array) -> float:
	var worst := 0.0
	for i in a.size():
		worst = maxf(worst, (a[i] as Transform3D).origin.distance_to((b[i] as Transform3D).origin)
			+ (a[i] as Transform3D).basis.get_rotation_quaternion().angle_to((b[i] as Transform3D).basis.get_rotation_quaternion()))
	return worst


## A walk east with a quarter turn at each end: the about-turn share 0.2, so each turn 0.1.
func test_eased_names_its_turns_in_place() -> void:
	var from := Vector2.ZERO
	var to := Vector2(100, 0)
	var way := Map3DUnits.facing_yaw(to - from)
	var before: Dictionary = Map3DBattleWalk.eased(from, way - PI / 2, to, way + PI / 2, 0.05)
	assert_almost_eq(float(before["turn"][0]), way - PI / 2, 1e-5, "it turns from where it faced")
	assert_almost_eq(float(before["turn"][1]), way, 1e-5, "into its way")
	assert_almost_eq(float(before["turn"][2]), 0.5, 1e-5, "half of that turn done")
	assert_false(Map3DBattleWalk.eased(from, way - PI / 2, to, way + PI / 2, 0.5).has("turn"), "walking, it turns nothing")
	var after: Dictionary = Map3DBattleWalk.eased(from, way - PI / 2, to, way + PI / 2, 0.975)
	assert_almost_eq(float(after["turn"][0]), way, 1e-5)
	assert_almost_eq(float(after["turn"][1]), way + PI / 2, 1e-5, "onto its saved facing")
	assert_almost_eq(float(after["turn"][2]), 0.75, 1e-5)
	var spot: Dictionary = Map3DBattleWalk.eased(to, 1.0, to, 2.0, 0.25)
	assert_eq(spot["turn"], [1.0, 2.0, 0.25], "on its point it only turns")
	assert_false(Map3DBattleWalk.eased(from, 1.0, to, 1.2, 0.5, 0.0, true).has("turn"), "a duel's step keeps its facing: no stepped turn")
	assert_false(Map3DBattleWalk.eased(from, 0.0, to, 1.0, 1.0).has("turn"), "arrived")


func test_a_quarter_turn_is_posed_by_the_provider_and_ends_on_its_saved_facing() -> void:
	for arm: String in ["infantry", "cavalry", "artillery"]:
		await wait_process_frames(1)  # a new frame's budget
		var f := _figure(arm)
		var child: Map3DPiece = f[1]
		var anim: AnimationPlayer = f[2]
		var standing := _locals(anim)
		child.figure.at = Map3DBattleWalk.eased(Vector2.ZERO, 0.0, Vector2.ZERO, PI / 2, 0.5)
		assert_almost_eq(float(child.figure.at["yaw"]), PI / 4, 1e-5, "%s: the yaw runs as before" % arm)
		Map3DUnitTurn.step_figure(_repo, f[0], child)
		assert_true(Map3DUnitTurn.solved.has([arm, "PIVOT_LEFT", -90000000, 0.5]), "%s: solved on the grid" % arm)
		assert_ne(_locals(anim), standing, "%s is posed by its provider, not just turned" % arm)
		assert_eq(anim.current_animation, "", "%s: its player stands while it is posed" % arm)
		child.figure.at = Map3DBattleWalk.eased(Vector2.ZERO, 0.0, Vector2.ZERO, PI / 2, 1.0)
		child.figure.walking = false
		Map3DUnitTurn.step_figure(_repo, f[0], child)
		assert_almost_eq(float(child.figure.at["yaw"]), PI / 2, 1e-5, "%s ends on its saved facing" % arm)
		assert_eq(anim.current_animation, Map3DAnimator.clip_named(anim, "GARRISON"), "%s stands its guard again" % arm)
		assert_true(child.figure.pivot.is_empty())


## The turn over, a standing figure eases back into its guard and IS in it once the blend is done
## (it hung in the pivot's last pose).
func test_a_standing_figure_is_back_in_its_guard_after_the_blend() -> void:
	var f := _figure("infantry")
	var anim: AnimationPlayer = f[2]
	f[1].figure.at = Map3DBattleWalk.eased(Vector2.ZERO, 0.0, Vector2.ZERO, PI / 2, 0.5)
	Map3DUnitTurn.step_figure(_repo, f[0], f[1])
	f[1].figure.at = Map3DBattleWalk.eased(Vector2.ZERO, 0.0, Vector2.ZERO, PI / 2, 1.0)
	f[1].figure.walking = false
	Map3DUnitTurn.step_figure(_repo, f[0], f[1])
	for frame in 15:
		anim.advance(1.0 / 30.0)
	var guard := _figure("infantry")
	(guard[2] as AnimationPlayer).play(Map3DAnimator.clip_named(anim, "GARRISON"))
	(guard[2] as AnimationPlayer).seek(0.5, true)
	assert_lt(_apart(_locals(anim), _locals(guard[2])), 0.01, "every bone is its guard's")


## A turn's angle is posed on the `map3d_battle_pivot_step_deg` grid (15): 52 deg right -> 45.
func test_a_turn_is_posed_on_the_coarse_grid() -> void:
	var f := _figure("infantry")
	f[1].figure.at = Map3DBattleWalk.eased(Vector2.ZERO, 0.0, Vector2.ZERO, -deg_to_rad(52.0), 0.5)
	Map3DUnitTurn.step_figure(_repo, f[0], f[1])
	assert_eq(Map3DUnitTurn.solved.keys(), [["infantry", "PIVOT_RIGHT", 45000000, 0.5]])
	# eased in, the same phase step a frame later costs nothing: the figure is not posed again
	f[0].battle.clock = 1.0
	Map3DUnitTurn.step_figure(_repo, f[0], f[1])
	assert_true(f[1].figure.ease.is_empty(), "the ease into the turn is over")
	var skeleton := Map3DLocomotionPolicy.skeleton(f[2])
	var marked := Transform3D(Basis.IDENTITY, Vector3(9, 9, 9))
	skeleton.set_bone_pose(0, marked)
	f[1].figure.at = Map3DBattleWalk.eased(Vector2.ZERO, 0.0, Vector2.ZERO, -deg_to_rad(52.0), 0.51)
	Map3DUnitTurn.step_figure(_repo, f[0], f[1])
	assert_eq(skeleton.get_bone_pose(0), marked, "posed once a phase step")
	f[1].figure.at = Map3DBattleWalk.eased(Vector2.ZERO, 0.0, Vector2.ZERO, -deg_to_rad(52.0), 0.6)
	await wait_process_frames(1)
	Map3DUnitTurn.step_figure(_repo, f[0], f[1])
	assert_ne(skeleton.get_bone_pose(0), marked, "the next step poses it")
	assert_eq(Map3DUnitTurn.grid_udeg(-180, 15), 180000000, "an about-turn right is the provider's 180")
	assert_eq(Map3DUnitTurn.grid_udeg(180, 15), -179000000, "left it is posed as 179 (providers take (-180, 180])")
	assert_eq(Map3DUnitTurn.grid_udeg(22, 15), -15000000)
	assert_eq(Map3DUnitTurn.grid_udeg(23, 15), -30000000)


func test_a_small_turn_and_an_arm_with_no_provider_turn_plainly() -> void:
	var f := _figure("infantry")
	var anim: AnimationPlayer = f[2]
	var still := Fixture.figure(null, [anim])
	still.figure.at = {"xz": Vector2.ZERO, "yaw": 0.0}
	Map3DUnitTurn.step_figure(_repo, null, still)  # no turn: its piece is never read
	f[1].figure.at = Map3DBattleWalk.eased(Vector2.ZERO, 0.0, Vector2.ZERO, deg_to_rad(_repo.bal("map3d_unit_pivot_min_deg") - 5.0), 0.5)
	Map3DUnitTurn.step_figure(_repo, f[0], f[1])
	assert_true(Map3DUnitTurn.solved.is_empty(), "a small turn solves nothing")
	assert_eq(anim.current_animation, Map3DAnimator.clip_named(anim, "GARRISON"), "and keeps its clip")
	var fleet := _figure("infantry")
	fleet[0].build.model = "fleet"  # no locomotion policy
	fleet[1].figure.at = Map3DBattleWalk.eased(Vector2.ZERO, 0.0, Vector2.ZERO, PI / 2, 0.5)
	Map3DUnitTurn.step_figure(_repo, fleet[0], fleet[1])
	assert_true(Map3DUnitTurn.solved.is_empty(), "an arm with no provider turns plainly")
	assert_ne((fleet[2] as AnimationPlayer).current_animation, "", "and keeps its clip")


func test_a_figure_off_screen_or_in_a_duel_is_left_alone() -> void:
	var f := _figure("infantry")
	var anim: AnimationPlayer = f[2]
	f[1].figure.at = Map3DBattleWalk.eased(Vector2.ZERO, 0.0, Vector2.ZERO, PI / 2, 0.5)
	f[0].lag.running = false
	Map3DUnitTurn.step_figure(_repo, f[0], f[1])
	assert_true(Map3DUnitTurn.solved.is_empty(), "off screen nothing is solved")
	f[0].lag.running = true
	anim.set_meta("duel", true)
	Map3DUnitTurn.step_figure(_repo, f[0], f[1])
	assert_true(Map3DUnitTurn.solved.is_empty(), "a duellist is its driver's")
	assert_ne(anim.current_animation, "", "its clip plays on")
	# claimed while it was stepping: the step lets go without touching its clip
	anim.remove_meta("duel")
	Map3DUnitTurn.step_figure(_repo, f[0], f[1])
	assert_false(f[1].figure.pivot.is_empty())
	anim.set_meta("duel", true)
	anim.play(Map3DAnimator.clip_named(anim, "ATTACK"))
	Map3DUnitTurn.step_figure(_repo, f[0], f[1])
	assert_true(f[1].figure.pivot.is_empty())
	assert_eq(anim.current_animation, Map3DAnimator.clip_named(anim, "ATTACK"), "the driver's clip is not replaced")


## Six figures on six different turns in ONE frame: at most `map3d_battle_pivot_solves` are
## solved; one whose solve is owed keeps its clip (and the plain yaw) and is posed a frame later.
func test_the_solves_a_frame_are_bounded() -> void:
	var budget := int(_repo.bal("map3d_battle_pivot_solves"))
	var figures: Array = []
	for i in 6:
		var f := _figure("infantry")
		f[1].figure.at = Map3DBattleWalk.eased(Vector2.ZERO, 0.0, Vector2.ZERO, deg_to_rad(30.0 + 15.0 * i), 0.5)
		figures.append(f)
	for f: Array in figures:
		Map3DUnitTurn.step_figure(_repo, f[0], f[1])
	assert_eq(Map3DUnitTurn.solved.size(), budget, "one frame, the budget's solves")
	var last: AnimationPlayer = figures[5][2]
	assert_ne(last.current_animation, "", "the one left owing keeps its clip")
	for frame in 6:
		await wait_process_frames(1)
		var before := Map3DUnitTurn.solved.size()
		for f: Array in figures:
			Map3DUnitTurn.step_figure(_repo, f[0], f[1])
		assert_lte(Map3DUnitTurn.solved.size() - before, budget, "frame %d stays inside the budget" % frame)
	assert_eq(Map3DUnitTurn.solved.size(), 6, "every turn is solved in the end")
	assert_eq(last.current_animation, "", "and the last figure is posed")
	# the price of a new phase step once the cache is warm: no solve, a seek and a pose set
	var t0 := Time.get_ticks_usec()
	for round in 20:
		for f: Array in figures:
			f[1].figure.posed = []
			Map3DUnitTurn.step_figure(_repo, f[0], f[1])
	gut.p("warm stepped turn: %.3f ms a figure a phase step" % ((Time.get_ticks_usec() - t0) / 1000.0 / 120.0))
	assert_eq(Map3DUnitTurn.solved.size(), 6, "a warm cache solves nothing")


## Through the layer: a unit walking into its battle steps its figures' turns in place.
func test_a_battle_walk_in_steps_its_turns() -> void:
	var repo := SuiteData.open_country(SuiteData.repo())
	var state := preload("res://tests/fixtures/battle_scenario.gd").contact(repo, 10)
	var foe := String(state.foes.keys()[0])
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 50.0})
	ctx.game.state_fn = func() -> GameState: return state
	ctx.cam.view_size = Vector2(2560, 1600)
	ctx.cam.camera = Camera3D.new()
	add_child_autofree(ctx.cam.camera)
	var here := ctx.to_world(ArmyRoute.position_of(repo, state, Units.row(repo, foe, state)))
	ctx.cam.camera.position = Vector3(here.x, 500, here.y + 500)
	ctx.cam.camera.look_at(Vector3(here.x, 0, here.y))
	var layer := Map3DLayerUnits.new()
	add_child_autofree(layer)
	layer.bind(ctx, ctx.cam, ctx.game)
	layer.shown = true
	layer.refresh()
	assert_false(BattleContacts.discover_contacts(repo, state).is_empty())
	layer.refresh()
	var piece: Map3DPiece = layer.built_piece(foe)
	assert_eq(piece.build.layout, "physical_groups")
	assert_false(Map3DLocomotionPolicy.policy(repo, String(piece.build.model)).has("error"), "%s has a pivot provider" % piece.build.model)
	var child: Map3DPiece = piece.battle.groups[0].figure
	var to: Vector2 = child.figure.walk["to"]["xz"]
	assert_gt(to.distance_to(child.figure.at["xz"]), 1.0, "it has a walk to make")
	# it stood a quarter turn off its way
	child.figure.at = {"xz": child.figure.at["xz"], "yaw": Map3DUnits.facing_yaw(to - (child.figure.at["xz"] as Vector2), child.build.stand_deg) + PI / 2}
	child.figure.walk = {}
	var yaw0 := float(child.figure.at["yaw"])
	for frame in 200:  # every figure of both units owes a solve, one made a frame: it gets its own in time
		await wait_process_frames(1)
		layer.step(0.0005)
		if not child.figure.pivot.is_empty():
			break
	assert_false(child.figure.pivot.is_empty(), "its turn into its way is stepped")
	assert_eq((child.build.anims[0] as AnimationPlayer).current_animation, "", "posed, not playing")
	assert_ne(child.build.node.global_rotation.y, yaw0, "while its yaw runs")
	for frame in 3:
		await wait_process_frames(1)
		layer.step(float(child.figure.walk["s"]))
	assert_true(child.figure.pivot.is_empty(), "arrived, the step is over")
	assert_ne((child.build.anims[0] as AnimationPlayer).current_animation, "", "and its clip plays again")


## The pivot starts from MARCH's hold, not the guard: the figure eases out of the pose it stood in
## over `map3d_battle_pivot_blend_s` (0.3), so its first posed frame is still that pose.
func test_a_figure_eases_out_of_its_guard_into_the_turn() -> void:
	var f := _figure("infantry")
	var anim: AnimationPlayer = f[2]
	var standing := _locals(anim)
	f[0].battle.clock = 2.0
	f[1].figure.at = Map3DBattleWalk.eased(Vector2.ZERO, 0.0, Vector2.ZERO, PI / 2, 0.0)
	Map3DUnitTurn.step_figure(_repo, f[0], f[1])
	assert_eq(anim.current_animation, "", "posed")
	assert_lt(_apart(_locals(anim), standing), 0.001, "the first frame of the turn is the pose it stood in")
	f[0].battle.clock = 2.15
	Map3DUnitTurn.step_figure(_repo, f[0], f[1])
	var half := _locals(anim)
	assert_gt(_apart(half, standing), 0.05, "half way through the blend it has left it")
	f[0].battle.clock = 2.31
	Map3DUnitTurn.step_figure(_repo, f[0], f[1])
	assert_gt(_apart(_locals(anim), half), 0.05, "and past its end it is the pivot's own pose")
	assert_true(f[1].figure.ease.is_empty())
