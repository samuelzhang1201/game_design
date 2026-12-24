extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## The staff's tools: the stick in hand, a drag drawn and smoothed, a ring by
## compass, a short drag nothing, picking a stroke or its handle, undo.

var repo: DataRepository
var tool: WarPlanTool


func before_each() -> void:
	repo = SuiteData.repo()
	tool = WarPlanTool.new(repo)


func _drag(points: Array, shift := false) -> WarPlanTool.Drawn:
	# 1 pack px = 2 screen px
	tool.press(points[0], points[0] * 2.0)
	for p: Vector2 in points.slice(1):
		tool.move(p, p * 2.0)
	return tool.release(points[points.size() - 1], points[points.size() - 1] * 2.0, shift, 2.0)


func test_clicking_the_lit_crayon_again_drops_to_the_hand() -> void:
	tool.pick_stick("blue", false)
	assert_eq(tool.side, "blue")
	tool.pick_stick("blue", true)
	assert_eq([tool.side, tool.kind], ["", ""], "the lit crayon, clicked again, drops to the hand")
	tool.pick_stick("red", true)
	assert_eq(tool.side, "red", "an unlit crayon lights its side")
	tool.pick_stick("blue", true)
	assert_eq(tool.side, "blue", "the other side's crayon is not a drop")


func test_the_hand_holds_nothing() -> void:
	assert_false(tool.in_hand())
	tool.press(Vector2.ZERO, Vector2.ZERO)
	assert_false(tool.drawing)
	assert_null(tool.release(Vector2(50, 0), Vector2(100, 0), false, 2.0))


## a side first, then a kind.
func test_no_side_no_kind_and_each_side_keeps_its_last() -> void:
	assert_false(tool.pick_kind("front"), "no side chosen yet: nothing is taken")
	assert_false(tool.in_hand())
	assert_true(tool.pick("red", "front"))
	assert_eq([tool.side, tool.kind, tool.stick], ["red", "front", "red"])
	assert_true(tool.pick_kind("phase"))
	assert_eq(tool.stick, "red", "the pen is retired: a phase line is the side's colour")
	tool.switch_side()
	assert_eq([tool.side, tool.kind], ["blue", "phase"], "Tab: the other side, the same kind")
	tool.put_down()
	assert_false(tool.in_hand())
	assert_eq(tool.side, "blue", "the hand keeps the side lit")
	tool.pick_stick("red")
	assert_eq([tool.side, tool.kind], ["red", ""], "a row's crayon lights its side with nothing in hand (2026-10-11)")
	tool.pick_stick(WarPlanTool.HAND)
	assert_eq([tool.side, tool.kind], ["", ""], "the hand lights no row")
	tool.pick("red", "phase")
	assert_false(tool.pick("ink", "front"), "no ink stick any more")
	tool.put_down()
	tool.switch_side()
	assert_eq([tool.side, tool.kind], ["blue", "phase"], "Tab with nothing in hand takes the other side's last kind")


func test_a_drag_is_smoothed_to_a_few_points() -> void:
	tool.pick("blue", "arrow")
	var pts: Array = []
	for i in 60:
		pts.append(Vector2(i * 2.0, sin(i * 0.1) * 10.0))
	var d := _drag(pts)
	assert_eq(d.kind, "arrow")
	assert_eq(d.colour, "blue")
	var ctrl := d.shape.pts
	assert_lte(ctrl.size(), int(repo.bal("war_plan_points_max")))
	assert_gte(ctrl.size(), 3, "a wave keeps its bends")
	assert_eq(ctrl[0], pts[0])
	assert_eq(ctrl[ctrl.size() - 1], pts[pts.size() - 1])
	assert_gte(d.samples.size(), pts.size(), "the raw samples too (an order's fit)")
	assert_true(tool.in_hand(), "the stick stays in hand")


func test_shift_draws_it_straight() -> void:
	tool.pick("red", "front")
	var d := _drag([Vector2(0, 0), Vector2(10, 8), Vector2(30, 0)], true)
	assert_eq(d.shape.pts, PackedVector2Array([Vector2(0, 0), Vector2(30, 0)]))


func test_a_short_drag_draws_nothing() -> void:
	tool.pick("blue", "arrow")
	var px := repo.bal("war_plan_min_len_px")
	assert_null(_drag([Vector2(0, 0), Vector2(px * 0.25, 0)]), "shorter than war_plan_min_len_px on the screen")


func test_a_ring_is_a_compass() -> void:
	tool.pick("blue", "objective")
	var d := _drag([Vector2(10, 10), Vector2(20, 10), Vector2(40, 10)])
	assert_eq(d.shape.pts, PackedVector2Array([Vector2(10, 10)]))
	assert_almost_eq(d.shape.r, 30.0, 0.0001)
	assert_eq(d.colour, "blue")


func test_the_live_preview_follows_the_drag() -> void:
	tool.pick("red", "front")
	tool.press(Vector2.ZERO, Vector2.ZERO)
	tool.move(Vector2(20, 0), Vector2(40, 0))
	assert_eq(tool.preview().size(), 2)


func _laid(id: String, kind: String, ctrl: PackedVector2Array, r: float) -> WarPlanTool.Laid:
	var s := WarPlans.Stroke.new()
	s.kind = kind
	return WarPlanTool.Laid.new(id, s, ctrl, r)


func _picks(hit: WarPlanTool.Hit, id: String, handle: int, why := "") -> void:
	assert_not_null(hit, why)
	if hit != null:
		assert_eq([hit.id, hit.handle], [id, handle], why)


func test_picking_a_handle_before_the_line() -> void:
	var strokes: Array[WarPlanTool.Laid] = [
		_laid("s1", "arrow", PackedVector2Array([Vector2(0, 0), Vector2(100, 0)]), 0.0),
		_laid("s2", "objective", PackedVector2Array([Vector2(300, 300)]), 40.0)]
	_picks(WarPlanTool.hit(repo, strokes, Vector2(50, 4), "", 8.0), "s1", -1)
	assert_null(WarPlanTool.hit(repo, strokes, Vector2(50, 30), "", 8.0))
	_picks(WarPlanTool.hit(repo, strokes, Vector2(340, 302), "", 8.0), "s2", -1, "a ring by its rim")
	_picks(WarPlanTool.hit(repo, strokes, Vector2(98, 1), "s1", 8.0), "s1", 1,
		"the chosen stroke's handle first")
	_picks(WarPlanTool.hit(repo, strokes, Vector2(341, 300), "s2", 8.0), "s2", 1,
		"a ring's rim handle is its radius")


func _same(e: WarPlanTool.Step) -> WarPlanTool.Step:
	return e


## The plans as they stood at `rev`.
func _plans(rev: int) -> WarPlans:
	var p := WarPlans.new()
	p.rev = rev
	return p


## The `rev` of the plans a step of undo or redo gives back; -1 when it gives none.
func _rev(step: WarPlanTool.Step) -> int:
	return step.plans.rev if step != null and step.plans != null else -1


func test_undo_and_redo() -> void:
	var a := _plans(1)
	var b := _plans(2)
	var now := func(e: WarPlanTool.Step) -> WarPlanTool.Step: return WarPlanTool.Step.of_plans(_plans(_rev(e) + 1))
	tool.remember(a)
	tool.remember(b)
	assert_eq(_rev(tool.undo(now)), 2)
	assert_eq(_rev(tool.undo(now)), 1)
	assert_null(tool.undo(now), "nothing further back")
	assert_eq(_rev(tool.redo(now)), 2)
	tool.remember(b)
	assert_null(tool.redo(now), "a new edit forgets the redo")


func test_undo_is_capped() -> void:
	repo.balance["war_plan_undo_max"] = 2
	tool = WarPlanTool.new(repo)
	for i in 5:
		tool.remember(_plans(i))
	assert_eq(_rev(tool.undo(_same)), 4)
	assert_eq(_rev(tool.undo(_same)), 3)
	assert_null(tool.undo(_same))


func test_undo_holds_plans_and_drafts_in_one_stack() -> void:
	tool.remember(_plans(1))
	var halt := WarDraft.halt()
	tool.remember_drafts({"u1": null}, {"u1": halt})
	var now := func(e: WarPlanTool.Step) -> WarPlanTool.Step:
		return WarPlanTool.Step.of_plans(_plans(2)) if e.plans != null else WarPlanTool.Step.of_drafts({"u1": halt}, e.drafts)
	var back := tool.undo(now)
	assert_null(back.plans)
	assert_true(back.drafts.has("u1"))
	assert_null(back.drafts["u1"], "no draft before")
	assert_eq(back.expect["u1"], halt)
	assert_eq(_rev(tool.undo(now)), 1)
	assert_eq(_rev(tool.redo(now)), 2)


func test_a_new_state_empties_the_stacks() -> void:
	tool.own(1)
	tool.remember(_plans(1))
	tool.own(2)
	assert_null(tool.undo(_same))


func test_a_step_that_no_longer_holds_is_dropped() -> void:
	tool.remember(_plans(1))
	tool.remember_drafts({"u1": null}, {"u1": WarDraft.halt()})
	var never := func(_e: WarPlanTool.Step) -> bool: return false
	assert_true(tool.undo(_same, never).stale, "the step is dropped, said stale")
	assert_null(tool.redo(_same), "a dropped step leaves no redo")
	assert_eq(_rev(tool.undo(_same)), 1, "the next step is the one before")
	var holds := func(_e: WarPlanTool.Step) -> bool: return true
	assert_true(tool.redo(_same, never).stale, "a redo that no longer holds is dropped too")
	assert_null(tool.undo(_same, holds), "and leaves no undo")
