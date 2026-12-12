extends SessionTest
## The session, the only writer of the WAR ROOM's plans (spec
## 2026-10-07-war-room-annotations-and-planning-pieces §1.1): each write says
## `plans_changed`, never `state_changed` — a crayon stroke refreshes nothing else.

var at := Vector2.ZERO
var side := ""


func before_each() -> void:
	session.run(&"start_campaign", [44])
	for r: Dictionary in MapRegiments.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm")):
		if String(r.get("is_naval", "0")) != "1":
			at = ArmyRoute.position_of(session.kernel.data, session.kernel.state, r)
			break
	side = String(WarPlans.sides(session.kernel.data)[0])


func test_a_piece_placed_moved_edited_and_removed_says_plans_changed_only() -> void:
	var tally := EventTally.new(session).watch(&"plans_changed", false).watch(&"revision", false)
	var id: String = session.run(&"place_plan_piece", ["infantry", 1000, side, at, 0])
	assert_ne(id, "")
	assert_true(session.run(&"move_plan_piece", [id, at + Vector2(2, 0), 90]))
	assert_true(session.run(&"edit_plan_piece", [id, "cavalry", 800, WarPlans.UNKNOWN]))
	assert_true(session.run(&"remove_plan", [id]))
	assert_eq(tally.count(&"plans_changed"), 4)
	assert_eq(tally.count(&"revision"), 0, "plans do not move the revision")


func test_a_refused_write_says_nothing() -> void:
	var tally := EventTally.new(session).watch(&"plans_changed", false)
	assert_eq(session.run(&"place_plan_piece", ["fleet", 1000, side, at, 0]), "")
	assert_false(session.run(&"remove_plan", ["p999"]))
	assert_eq(tally.count(&"plans_changed"), 0)


func test_strokes_and_undo() -> void:
	var before: Dictionary = session.kernel.state.war_plans.duplicate(true)
	var tally := EventTally.new(session).watch(&"plans_changed", false)
	var id: String = session.run(&"draw_plan", ["arrow", "blue", PackedVector2Array([at, at + Vector2(20, 0)]), 0.0, "", false])
	assert_ne(id, "")
	assert_true(session.run(&"shift_plan", [id, Vector2(1, 0)]))
	assert_true(session.run(&"reshape_plan", [id, PackedVector2Array([at, at + Vector2(10, 5), at + Vector2(20, 0)])]))
	assert_true(session.run(&"restyle_plan", [id, {"dashed": 1}]))
	session.run(&"restore_plans", [before])
	assert_eq((session.kernel.state.war_plans["strokes"] as Dictionary).size(), 0)
	assert_eq(tally.count(&"plans_changed"), 5)


func test_clear_by_rect() -> void:
	session.run(&"place_plan_piece", ["infantry", 1000, side, at, 0])
	session.run(&"draw_plan", ["front", "red", PackedVector2Array([at, at + Vector2(20, 0)]), 0.0, "", false])
	var rect := Rect2(at - Vector2(30, 30), Vector2(60, 60))
	assert_eq(session.run(&"clear_plans", [WarPlans.PIECES, rect]), 1)
	assert_eq(session.run(&"clear_plans", [WarPlans.STROKES, rect]), 1)
