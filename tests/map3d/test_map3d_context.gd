extends SessionTest
const SuiteData := preload("res://tests/suite_data.gd")
## Map3DContext: what every layer of the 3D map shares —
## the pack <-> world round trip, the ground under a point, the scales and the
## camera pose, with no session and no view.

const RunDir := preload("res://tests/run_dir.gd")
var _fixture := RunDir.dir("map3d_context").path_join("test_map3d_ctx_world.tscn")
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}


func before_all() -> void:
	session.run(&"start_campaign", [42])
	var root := Node3D.new()
	root.name = "Fixture"
	root.set_meta("map3d_world", WORLD)
	var packed := PackedScene.new()
	packed.pack(root)
	ResourceSaver.save(packed, _fixture)
	root.free()


func _view() -> Map3DView:
	var v := map_view(_fixture)
	v.size = Vector2(800, 450)
	add_child_autofree(v)
	v.activate()
	return v


func test_pack_and_world_round_trip() -> void:
	var c := Map3DContext.new(session.kernel.data, WORLD)
	assert_eq(c.to_world(Vector2.ZERO), Vector2(-64000.0, -23220.0))
	var px := Vector2(1234.5, 456.25)
	var back := c.to_pack(c.to_world(px))
	assert_almost_eq(back.x, px.x, 0.001)
	assert_almost_eq(back.y, px.y, 0.001)


func test_without_terrain_the_ground_is_the_sea() -> void:
	assert_eq(Map3DContext.new(session.kernel.data, WORLD).height_at(Vector2(100, 100)), 5.0)


func test_the_height_seam_replaces_the_terrain() -> void:
	var c := Map3DContext.new(session.kernel.data, WORLD)
	c.height_fn = func(xz: Vector2) -> float: return xz.x * 0.5
	assert_eq(c.height_at(Vector2(10, 0)), 5.0)
	assert_eq(c.ground_of_pack(Vector2.ZERO), Vector3(-64000.0, -32000.0, -23220.0))


func test_the_scales_default_to_one() -> void:
	var c := Map3DContext.new(session.kernel.data, WORLD)
	assert_eq(c.cam.window_scale(), 1.0)
	assert_eq(c.qual.render_scale(), 1.0)
	assert_eq(c.cam.viewport_px_scale(), 1.0)


func test_the_steps_are_the_balance_values() -> void:
	var q := Map3DQualityView.new(session.kernel.data)
	assert_eq(q.line_step(), session.kernel.data.bal("map3d_line_step_m"))
	assert_eq(q.road_step(), session.kernel.data.bal("map3d_road_step_m"))
	assert_eq(q.river_step(), session.kernel.data.bal("map3d_river_mesh_step_m"))


func test_the_view_hands_out_its_context() -> void:
	var v := _view()
	var c := v.context()
	assert_not_null(c)
	assert_eq(c.cam.camera, v._rig.camera())
	assert_eq(c.cam.target, v.context().cam.target)
	assert_eq(c.cam.distance, v.context().cam.distance)
	assert_eq(c.cam.yaw, v.context().cam.yaw)
	assert_eq(c.game.state(), session.kernel.state)
	assert_eq(c.cam.view_size, v.size)
	assert_eq(c.cam.ground_at(v.size * 0.5), v.context().cam.ground_at(v.size * 0.5))


func test_the_view_is_fed_the_kernel_revision() -> void:
	var c := _view().context()
	var was := session.kernel.revision
	assert_eq(int(c.game.revision_fn.call()), was)
	session.run(&"fixture", [func(st: GameState) -> void: st.day_resolution = st.day_resolution.duplicate()])
	assert_eq(int(c.game.revision_fn.call()), session.kernel.revision)
	assert_gt(session.kernel.revision, was, "a write moves the revision the map is fed")


func test_an_answer_is_worked_out_once_a_kernel_revision() -> void:
	var c := Map3DContext.new(session.kernel.data, WORLD)
	var now := {"state": GameState.new(), "revision": 4, "made": 0}
	c.game.state_fn = func() -> GameState: return now["state"]
	var make := func() -> int:
		now["made"] += 1
		return now["made"]
	assert_eq(c.game.per_revision(&"key", make), 1)
	assert_eq(c.game.per_revision(&"key", make), 2, "no revision fed (a state with no kernel): every call")
	c.game.revision_fn = func() -> int: return now["revision"]
	assert_eq(c.game.per_revision(&"key", make), 3)
	assert_eq(c.game.per_revision(&"key", make), 3, "the same revision keeps the answer")
	now["revision"] = 5
	assert_eq(c.game.per_revision(&"key", make), 4, "a new revision works it out anew")
	now["state"] = GameState.new()
	assert_eq(c.game.per_revision(&"key", make), 5, "so does another state")


func test_a_camera_move_is_announced() -> void:
	var v := _view()
	var c := v.context()
	watch_signals(c.cam)
	v.look_at_home(5000.0)
	assert_signal_emitted(c.cam, "camera_moved")
	assert_eq(c.cam.distance, 5000.0)


func test_the_target_projects_to_the_middle_of_the_view() -> void:
	var v := _view()
	var c := v.context()
	var p: Variant = c.cam.project(Vector3(c.cam.target.x, c.height_at(c.cam.target), c.cam.target.y))
	assert_not_null(p)
	assert_almost_eq((p as Vector2).x, v.size.x * 0.5, 1.0)
	assert_almost_eq((p as Vector2).y, v.size.y * 0.5, 1.0)
	var hit: Variant = c.cam.ground_at(p as Vector2)
	assert_almost_eq((hit as Vector3).x, c.cam.target.x, 5.0)
	assert_almost_eq((hit as Vector3).z, c.cam.target.y, 5.0)


func test_settlement_ground_is_read_at_load_not_per_pose() -> void:
	var v := _view()
	var c := v.context()
	var calls := [0]
	c.height_fn = func(_xz: Vector2) -> float:
		calls[0] += 1
		return 5.0
	v.look_at_home(8000.0)
	calls[0] = 0
	var list := c.cam.shown_settlements()
	assert_gt(list.size(), 0)
	assert_eq(calls[0], 0, "no terrain lookup per settlement")
	assert_true(is_same(c.cam.shown_settlements(), list), "the same pose hands back the same list")
	v.look_at_home(9000.0)
	assert_false(is_same(c.cam.shown_settlements(), list), "a new pose cuts a new one")


## The settlements shown are the marked burgs before the camera and nearer than
## their ring's fade, in the burgs' order, each where the camera projects it:
## worked out here from nothing, at camera after camera, since the view keeps
## what a camera does not change.
func test_the_shown_settlements_follow_the_camera() -> void:
	var v := _view()
	var c := v.context()
	var repo := session.kernel.data
	var capital := String(repo.kingdoms[repo.resolve_realm("player_realm")]["capital_burg"])
	var home := Vector2(float(repo.burgs[capital]["x"]), float(repo.burgs[capital]["y"]))
	var counts: Array = []
	for look: Array in [[home, 300.0], [home + Vector2(200, 60), 24000.0], [home, 90000.0], [home, 5000.0]]:
		v.look_at_pack(look[0], look[1])
		var want: Array = c.marked_burgs().filter(func(code: String) -> bool:
			var w := c.burg_ground(code)
			var spec: Dictionary = repo.map3d_settlements[String(repo.burgs[code]["group"])]
			return not c.cam.camera.is_position_behind(w) and c.cam.camera.global_position.distance_to(w) \
				< float(spec["max_view_m"]) * Map3DLayerSettlements.fade_start())
		var codes: Array = []
		var astray: Array = []
		for mark: Map3DCameraView.SettlementMark in c.cam.shown_settlements():
			codes.append(mark.code)
			if not mark.screen.is_equal_approx(c.cam.project(c.burg_ground(mark.code))):
				astray.append(mark.code)
		assert_eq(codes, want, "which are shown at %d m" % look[1])
		assert_eq(astray, [], "each stands where the camera sees it at %d m" % look[1])
		assert_has(codes, capital, "the capital is shown at %d m" % look[1])
		counts.append(codes.size())
	assert_ne(counts[0], counts[2], "the cameras differ in what they show")


func test_cells_are_memoised() -> void:
	var v := _view()
	var c := v.context()
	var id: int = session.kernel.data.manors.keys()[0]
	var calls := [0]
	c.height_fn = func(_xz: Vector2) -> float:
		calls[0] += 1
		return 5.0
	c.cell_ground(id)
	assert_eq(calls[0], 1, "the first ask looks the cell up")
	c.cell_ground(id)
	assert_eq(calls[0], 1, "one lookup per cell, ever")


func _some_burg(group: String) -> String:
	for code: String in session.kernel.data.burgs:
		if String(session.kernel.data.burgs[code].get("group", "")) == group:
			return code
	return ""


## A settlement's click reach is its footprint's projected radius:
## the capital's far bigger population reaches farther on
## screen than a village's, at the same distance.
func test_a_bigger_settlement_has_a_wider_pick_reach_at_the_same_distance() -> void:
	var v := _view()
	var c := v.context()
	var capital := String(session.kernel.data.kingdoms[session.kernel.data.resolve_realm("player_realm")]["capital_burg"])
	var village := _some_burg("village")
	assert_ne(village, "", "the pack has a village")
	var cap_r := c.cam.pick_reach_px(session.kernel.data.map3d_settlements["capital"], 5000.0)
	var vil_r := c.cam.pick_reach_px(session.kernel.data.map3d_settlements["village"], 5000.0)
	assert_gt(cap_r, vil_r, "the capital's cluster reaches farther on screen")


## The reach never falls below map3d_pick_px, however small the footprint's
## screen size becomes — the floor that keeps a settlement clickable even
## where its dot is not drawn.
func test_pick_reach_never_falls_below_the_pick_floor() -> void:
	var v := _view()
	var c := v.context()
	var village := _some_burg("village")
	assert_ne(village, "", "the pack has a village")
	var r := c.cam.pick_reach_px(session.kernel.data.map3d_settlements["village"], 5000000.0)
	assert_almost_eq(r, session.kernel.data.bal("map3d_pick_px"), 0.01,
		"far enough that the footprint's screen size shrinks under the floor")


## The reach the projection gives a town is pick_reach_px at the town's own distance,
## close up (footprints) and far out (the floor).
func test_the_projection_carries_every_shown_towns_reach() -> void:
	var v := _view()
	var cam := v.context().cam
	var capital: Dictionary = session.kernel.data.burgs[String(session.kernel.data.kingdoms[
		session.kernel.data.resolve_realm("player_realm")]["capital_burg"])]
	for dist: float in [300.0, 5000.0, 30000.0]:
		v.look_at_pack(Vector2(float(capital["x"]), float(capital["y"])), dist)
		var shown := cam.shown_settlements()
		assert_gt(shown.size(), 0, "towns are shown at %d m" % dist)
		var wrong := shown.filter(func(mark: Map3DCameraView.SettlementMark) -> bool:
			var want := cam.pick_reach_px(mark.kind.spec, cam.camera.global_position.distance_to(mark.world))
			return absf(mark.reach - want) > 0.001 * want)
		assert_eq(wrong, [], "at %d m" % dist)


## settlement_rects() sizes on the DRAWN dot (Map3DLayerSettlements.drawn_px),
## pick_reach_px on the ground footprint: conflating them crowds landmark
## marks out of a huge area where nothing is even drawn.
## Below the dot's near threshold (Map3DGeometry.settlement_dot_min_view_m, a
## SHARE of the reachable range) the dot is hidden, so the
## capital contributes NO keep-clear rect there, even though pick_reach_px —
## independent of the dot — is still a real, large number at that same
## distance. Above the cutoff, once the dot is drawn again, it keeps its own
## screen space clear. Also pins that the
## capital's own ring MATERIAL carries this exact number — settlement_rects()
## and the shader now both call Map3DGeometry.settlement_dot_min_view_m
## directly rather than one depending on the other, so a rect and the dot it
## is reserving space for can never disagree about where the cutoff sits.
func test_settlement_rects_sizes_on_the_drawn_dot_not_the_footprint() -> void:
	var v := _view()
	var c := v.context()
	var capital := String(session.kernel.data.kingdoms[session.kernel.data.resolve_realm("player_realm")]["capital_burg"])
	var min_m := Map3DGeometry.settlement_dot_min_view_m(session.kernel.data, c.meta, c.cam.view_size.y)
	var mmi := v._world.get_node("Markers/Capital") as MultiMeshInstance3D
	var mat := mmi.multimesh.mesh.surface_get_material(0) as ShaderMaterial
	assert_almost_eq(float(mat.get_shader_parameter("min_view_m")), min_m, 0.001,
		"the capital's ring material must carry the same threshold settlement_rects() uses")
	var burg: Dictionary = session.kernel.data.burgs[capital]
	var pack_pos := Vector2(float(burg["x"]), float(burg["y"]))
	v.look_at_pack(pack_pos, min_m * 0.5)
	var reach := c.cam.pick_reach_px(session.kernel.data.map3d_settlements["capital"], min_m * 0.5)
	# The footprint reach is a real, large number here and not the
	# map3d_pick_px floor the far view falls back to. 1.4x the floor leaves
	# room: a capital's built ground is derived from its house COUNT
	# (house_radius_m), and this is not pinned to one count.
	assert_gt(reach, session.kernel.data.bal("map3d_pick_px") * 1.4,
		"the ground footprint reach is real and large this close, well past the floor")
	var p := v.size * 0.5  # look_at_pack centres the target on screen
	for r: Rect2 in c.cam.settlement_rects():
		assert_false(r.has_point(p),
			"the dot is hidden below its near threshold: nothing here to keep clear of")
	v.look_at_pack(pack_pos, min_m * 1.5)
	var found := false
	for r: Rect2 in c.cam.settlement_rects():
		if r.has_point(v.size * 0.5):
			found = true
	assert_true(found, "once the dot shows again, it keeps its own screen space clear")


func test_the_context_hands_out_the_live_couriers() -> void:
	var repo := SuiteData.repo()
	var s := SuiteData.campaign(repo, 7)
	s.couriers = [Courier.new(1)]
	var ctx := Map3DContext.new(repo, {}, null)
	ctx.game.state_fn = func() -> GameState: return s
	var ids := func() -> Array: return ctx.game.couriers().map(func(c: Courier) -> int: return c.id)
	assert_eq(ids.call(), [1])
	ctx.game.revision_fn = func() -> int: return 3
	assert_eq(ids.call(), [1])
	s.couriers = [Courier.new(2)]
	assert_eq(ids.call(), [1], "as they stood at the last revision: half a day's ride is not drawn")
	ctx.game.state_fn = Callable()
	assert_eq(ids.call(), [])


func test_a_day_that_settles_early_or_late_holds_the_pieces_at_its_end() -> void:
	var game := Map3DGameView.new(SuiteData.repo())
	var bank := {"days": 0.98}
	game.day_fn = func() -> float: return bank["days"]
	bank["days"] = 1.02   # the day settles late
	assert_eq(game.day_share(), 1.0, "the pieces wait at its end")
	bank["days"] = -0.01   # it settled early
	assert_eq(game.day_share(), 0.0)
	assert_almost_eq(game.march_share(), -0.01, 1e-6, "its march begins at once")


## The kept world (Map3DWorldCache) must not leak into the next file.
func after_all() -> void:
	Map3DWorldCache.clear()


func test_a_context_is_freed_with_what_it_found() -> void:
	var c := Map3DContext.new(session.kernel.data, WORLD)
	c.clear_ground.find(c, 400.0)
	c.clear_ground.finish()
	assert_not_null(c.clear_ground.find(c, 400.0))
	var held: WeakRef = weakref(c)
	c = null
	assert_null(held.get_ref())


func test_a_freed_view_leaves_no_context() -> void:
	var v := _view()
	v.context().clear_ground.find(v.context(), 400.0)
	var held: WeakRef = weakref(v.context())
	v.free()
	assert_null(held.get_ref())
