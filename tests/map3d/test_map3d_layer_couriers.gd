extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## The drawn rider follows his ROAD (found through the real game, 2026-09-28:
## he cut straight across the fields to where the kernel had put him, and his
## dashed road began ahead of him with nothing between) — today's, as the day
## runs (CourierSystem.ride_ahead). The helpers are pure.


func test_the_points_he_passed_are_the_waypoints_dropped_then_where_he_is() -> void:
	var old_path: Array = [[10, 0, "road"], [10, 10, "road"], [20, 10, "trail"], [30, 10, "trail"]]
	var now := Vector2i(25, 10)
	var passed := CourierSystem.passed_points(old_path, 1, now)
	assert_eq(passed, [Vector2i(10, 0), Vector2i(10, 10), Vector2i(20, 10), Vector2i(25, 10)])


func test_a_day_within_one_stretch_passes_no_waypoint() -> void:
	var passed := CourierSystem.passed_points([[10, 0, "road"]], 1, Vector2i(4, 0))
	assert_eq(passed, [Vector2i(4, 0)])


func test_he_walks_along_the_corners_not_across_them() -> void:
	var queue: Array = [Vector2(10, 0), Vector2(10, 10)]
	var at := Map3DCourierRide.walk_along(Vector2.ZERO, queue, 5.0)
	assert_eq(at, Vector2(5, 0), "half the first stretch")
	assert_eq(queue.size(), 2)
	at = Map3DCourierRide.walk_along(at, queue, 8.0)
	assert_eq(at, Vector2(10, 3), "round the corner, the step carried over")
	assert_eq(queue.size(), 1, "the corner is passed")
	at = Map3DCourierRide.walk_along(at, queue, 100.0)
	assert_eq(at, Vector2(10, 10), "never past the last point")
	assert_true(queue.is_empty())


func test_the_length_of_what_is_left() -> void:
	assert_almost_eq(Map3DCourierRide.length_along(Vector2.ZERO, [Vector2(3, 4), Vector2(3, 10)]), 11.0, 0.001)
	assert_eq(Map3DCourierRide.length_along(Vector2.ZERO, []), 0.0)


func test_a_moving_rider_gallops_and_a_paused_one_idles() -> void:
	assert_eq(Map3DSituations.courier(true, true), Map3DSituations.COURIER_GALLOPING)
	assert_eq(Map3DSituations.courier(true, false), Map3DSituations.COURIER_WAITING, "a paused clock holds him still")
	assert_eq(Map3DSituations.courier(false, true), Map3DSituations.COURIER_WAITING, "not yet set out")


## (信使送到信息后要立即淡化消失): he fades the moment he
## delivers, over the Couriers node's fade_s of real time — as
## the day ends, when the kernel lets him go: a GHOST of his piece stays where
## he reached the column until it has faded; a courier whose ride did not
## deliver (lost, the fuse) or who was not drawn is simply gone.
func test_a_courier_fades_out_the_moment_he_delivers() -> void:
	var node := Node3D.new()
	add_child_autofree(node)
	var pieces := {7: {"node": node, "anim": null, "alpha": 1.0}}
	var ghosts: Dictionary = {}
	assert_false(Map3DCourierRide.ghost(ghosts, 7, {"ends": false}, pieces[7], 0.0), "lost: no ghost")
	assert_true(Map3DCourierRide.ghost(ghosts, 7, {"ends": true}, pieces[7], 0.0), "delivered: he fades there")
	Map3DCourierRide.fade_ghosts(ghosts, pieces, 0.3, 0.6)
	assert_almost_eq(float(pieces[7]["alpha"]), 0.5, 0.0001, "half way through the fade")
	Map3DCourierRide.fade_ghosts(ghosts, pieces, 0.3, 0.6)
	assert_eq(pieces, {}, "faded: his piece is let go")
	assert_eq(ghosts, {})
	assert_true(node.is_queued_for_deletion())
	var hidden := Node3D.new()
	add_child_autofree(hidden)
	hidden.visible = false
	assert_false(Map3DCourierRide.ghost({}, 8, {"ends": true}, {"node": hidden}, 0.0), "not drawn: nothing to fade")
	assert_eq(Map3DCourierRide.alpha(-1.0, 0.6), 1.0, "not delivered: whole")
	assert_almost_eq(Map3DCourierRide.alpha(0.3, 0.6), 0.5, 0.0001, "half way through the fade")
	assert_eq(Map3DCourierRide.alpha(0.6, 0.6), 0.0, "gone")
	assert_eq(Map3DCourierRide.alpha(0.0, 0.0), 0.0, "no fade time: gone at once")
