extends GutTest

const KING_SCRIPT := "res://scripts/map3d/map3d_king.gd"

func _script() -> GDScript:
	assert_true(ResourceLoader.exists(KING_SCRIPT), "independent king layer is installed")
	return load(KING_SCRIPT) as GDScript if ResourceLoader.exists(KING_SCRIPT) else null

func test_king_walks_route_corners_instead_of_cutting_across() -> void:
	var script := _script()
	if script == null:
		return
	var path: Array = [Vector2i(1000, 0), Vector2i(1000, 1000)]
	assert_eq(script.along(Vector2i.ZERO, path, 0.25), Vector2(500, 0))
	assert_eq(script.along(Vector2i.ZERO, path, 0.75), Vector2(1000, 500))
	assert_eq(script.along(Vector2i.ZERO, path, 1.0), Vector2(1000, 1000))

func test_snapshot_is_copied_and_never_writes_live_king() -> void:
	var script := _script()
	if script == null:
		return
	var layer: Node3D = script.new()
	add_child_autofree(layer)
	var king := King.from_dict({"x_m": 1000, "y_m": 2000})
	layer.apply_snapshot(Map3DSnapshot.new(king, [Vector2i(3000, 2000)]))
	king.x_m = 9999
	assert_eq(layer.position_m(0.5), Vector2(2000, 2000), "snapshot owns its data")
	assert_eq(king.x_m, 9999, "renderer never mutates source")

func test_stationary_king_stands_independently_of_royal_regiment() -> void:
	var script := _script()
	if script == null:
		return
	var layer: Node3D = script.new()
	add_child_autofree(layer)
	layer.apply_snapshot(Map3DSnapshot.new(King.from_dict({"x_m": 1000, "y_m": 2000}), []))
	assert_eq(layer.position_m(1.0), Vector2(1000, 2000))
	layer.ctx = Map3DContext.new(preload("res://tests/suite_data.gd").repo(), {"pack_origin": [0, 0], "m_per_px": 50.0})
	layer.cam = layer.ctx.cam
	layer.game = layer.ctx.game
	assert_eq(layer.row_for(false)["action"], "STANDBY")
	layer.observe()
	assert_eq(layer.row_for(false)["action"], "OBSERVE")
	assert_eq(layer.row_for(true)["action"], "MARCH", "moving cannot play an in-place gesture")
	assert_eq(layer.row_for(false)["action"], "STANDBY", "riding ended his looking about")

func test_selecting_king_clears_army_selection_and_leaves_armies_independent() -> void:
	var repo := preload("res://tests/suite_data.gd").repo()
	var selection := Map3DSelection.new()
	var sctx := Map3DContext.new(repo, {})
	selection.bind(sctx, sctx.cam, sctx.game, null, null, Map3DAim.new(), null, null, null)
	selection.target = MapTarget.regiment("regiment")
	selection.select(MapTarget.king())
	assert_eq(selection.target.kind, MapTarget.Kind.KING)
	assert_true(selection.armies().is_empty(), "king is never a selected regiment")
	selection.clear()
	assert_null(selection.target)

func test_runtime_king_scene_has_all_actions_without_capture_or_death() -> void:
	var path := "res://scenes/models/characters/king.tscn"
	assert_true(ResourceLoader.exists(path), "dedicated runtime king scene")
	if not ResourceLoader.exists(path): return
	var model := (load(path) as PackedScene).instantiate() as Node3D
	autofree(model)
	var anim := Map3DUnits.find_anim(model)
	assert_not_null(anim)
	if anim == null: return
	for clip: String in ["MARCH", "STANDBY", "OBSERVE", "COMMAND", "INSPIRE"]:
		assert_ne(Map3DAnimator.clip_named(anim, clip), "", clip)
	for clip: String in ["MARCH", "STANDBY", "OBSERVE"]:
		assert_eq(anim.get_animation(Map3DAnimator.clip_named(anim, clip)).loop_mode, Animation.LOOP_LINEAR, clip + " loops in Godot")
	for clip: String in anim.get_animation_list():
		assert_false("CAPTURE" in clip.to_upper() or "DEATH" in clip.to_upper(), clip)

func test_empty_click_or_box_closes_the_selected_king_card() -> void:
	var repo := preload("res://tests/suite_data.gd").repo()
	var selection := Map3DSelection.new()
	var sctx := Map3DContext.new(repo, {})
	selection.bind(sctx, sctx.cam, sctx.game, null, null, Map3DAim.new(), null, null, null)
	watch_signals(selection)
	selection.select(MapTarget.king())
	selection.select(null)
	assert_signal_emit_count(selection, "object_selected", 2)
	assert_signal_emitted_with_parameters(selection, "object_selected", [null], 1)
	selection.select(MapTarget.king())
	selection._select_armies([])
	assert_signal_emit_count(selection, "object_selected", 4)
	assert_signal_emitted_with_parameters(selection, "object_selected", [null], 3)
	assert_null(selection.target)

func test_midday_destination_change_preserves_the_drawn_position() -> void:
	var layer := Map3DKing.new()
	add_child_autofree(layer)
	var repo := preload("res://tests/suite_data.gd").repo()
	var ctx := Map3DContext.new(repo, {})
	var share := [0.0]
	ctx.game.day_fn = func() -> float: return share[0]
	layer.bind(ctx, ctx.cam, ctx.game)
	layer.apply_snapshot(Map3DSnapshot.new(King.from_dict({"x_m": 0, "y_m": 0, "route": [[1000, 0]]}), [Vector2i(1000, 0)], 1))
	share[0] = 0.5
	assert_eq(layer.position_m(share[0]), Vector2(500, 0))
	layer.apply_snapshot(Map3DSnapshot.new(King.from_dict({"x_m": 0, "y_m": 0, "route": [[0, 1000]]}), [Vector2i(0, 1000)], 1))
	assert_eq(layer.position_m(share[0]), Vector2(500, 0), "re-aim begins at the last drawn position")
	assert_eq(layer.position_m(1.0), Vector2(0, 1000))

## His snapshot of a new day comes a frame or two after the state has turned.
func test_he_walks_out_the_day_before_until_the_new_one_is_shown() -> void:
	var repo := preload("res://tests/suite_data.gd").repo()
	var state := GameState.new()
	var share := [0.98]
	var layer: Map3DKing = load(KING_SCRIPT).new()
	add_child_autofree(layer)
	layer.ctx = Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 50.0})
	layer.game = layer.ctx.game
	layer.game.state_fn = func() -> GameState: return state
	layer.game.day_fn = func() -> float: return share[0]
	var today := state.absolute_day()
	layer.apply_snapshot(Map3DSnapshot.new(King.from_dict({"x_m": 0, "y_m": 0}), [Vector2i(1000, 0)], today))
	assert_almost_eq(layer.position_m(layer.game.share_of(today)).x, 980.0, 0.1)
	state.day += 1
	share[0] = -0.01
	assert_almost_eq(layer.position_m(layer.game.share_of(today)).x, 990.0, 0.1, "the day turned early: he goes on")
	share[0] = 0.02
	assert_almost_eq(layer.position_m(layer.game.share_of(today)).x, 1000.0, 0.1, "and waits at its end")
	layer.apply_snapshot(Map3DSnapshot.new(King.from_dict({"x_m": 1000, "y_m": 0}), [Vector2i(2000, 0)], today + 1))
	assert_almost_eq(layer.position_m(layer.game.share_of(today + 1)).x, 1020.0, 0.1, "then sets out on the new one")


func test_committed_position_change_uses_the_new_physical_position() -> void:
	var layer := Map3DKing.new()
	add_child_autofree(layer)
	var repo := preload("res://tests/suite_data.gd").repo()
	var ctx := Map3DContext.new(repo, {})
	layer.bind(ctx, ctx.cam, ctx.game)
	layer.apply_snapshot(Map3DSnapshot.new(King.from_dict({"x_m": 1000, "y_m": 2000}), [], 1))
	layer.apply_snapshot(Map3DSnapshot.new(King.from_dict({"x_m": 4000, "y_m": 2000}), [], 1))
	assert_eq(layer.position_m(0.0), Vector2(4000, 2000), "committed movement or a loaded state is not a route re-aim")
