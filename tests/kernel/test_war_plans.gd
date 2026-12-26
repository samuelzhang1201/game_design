extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## The WAR ROOM's plans: supposed enemy pieces and the staff's strokes — the
## player's paper, saved whole in whole metres, read by no kernel rule.

var repo: DataRepository
var state: GameState


func before_each() -> void:
	repo = SuiteData.repo()
	state = SuiteData.campaign(repo, 42)


func _land() -> Vector2:
	for r: Unit in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm")):
		if not r.is_naval:
			return ArmyRoute.position_of(repo, state, r)
	return Vector2(-1, -1)


func _sea() -> Vector2:
	for id: int in repo.cells:
		if MapTerrain.is_sea(repo.cells[id]):
			return MapTerrain.cell_center(repo, repo.cells[id])
	return Vector2(-1, -1)


func _foreign() -> String:
	var sides := WarGround.sides(repo, state)
	return String(sides[0])


# --- supposed pieces ---------------------------------------------------------

func test_the_sides_are_the_foreign_kingdoms_then_unknown() -> void:
	var sides := WarGround.sides(repo, state)
	assert_false(sides.has(repo.resolve_realm("player_realm")), "never the crown's own realm")
	assert_eq(sides.back(), WarPlans.UNKNOWN)
	for k: String in sides.slice(0, sides.size() - 1):
		assert_true(repo.kingdoms.has(k), k)


func test_a_piece_is_placed_in_whole_metres() -> void:
	var at := _land() + Vector2(3, 2)
	var id := WarPlans.edit_of(state).place(repo, "cavalry", 2000, _foreign(), at, WarGround.on_land(repo, at), 90)
	assert_eq(id, "p1")
	var p := state.war_plans.pieces[id]
	assert_eq([p.arm, p.heads, p.side, p.facing_deg], ["cavalry", 2000, _foreign(), 90])
	assert_almost_eq(p.at_px(repo).distance_to(at), 0.0, 0.01)


func test_heads_are_clamped_and_stepped() -> void:
	assert_eq(WarPlans.heads_of(repo, 37), 100)
	assert_eq(WarPlans.heads_of(repo, 25000), 20000)
	assert_eq(WarPlans.heads_of(repo, 1249), 1200)
	assert_eq(WarPlans.heads_of(repo, 1260), 1300)


func test_refusals() -> void:
	assert_eq(state.war_plans.refusal(repo, "infantry", _foreign(), WarGround.on_land(repo, _sea())), Msg.make("war.plan.refused.on_land"))
	assert_false(Msg.is_blank(state.war_plans.refusal(repo, "fleet", _foreign(), WarGround.on_land(repo, _land()))), "no supposed fleet")
	assert_false(Msg.is_blank(state.war_plans.refusal(repo, "infantry", "nowhere", WarGround.on_land(repo, _land()))), "an unknown side")
	assert_false(Msg.is_blank(state.war_plans.refusal(repo, "infantry", repo.resolve_realm("player_realm"), WarGround.on_land(repo, _land()))),
		"never the crown's own realm")
	assert_true(Msg.is_blank(state.war_plans.refusal(repo, "infantry", WarPlans.UNKNOWN, WarGround.on_land(repo, _land()))))
	assert_eq(WarPlans.edit_of(state).place(repo, "infantry", 1000, _foreign(), _sea(), WarGround.on_land(repo, _sea())), "", "a refusal places nothing")
	assert_true(state.war_plans.pieces.is_empty())


func test_the_cap_holds() -> void:
	repo.balance["war_plan_pieces_max"] = 2
	WarPlans.edit_of(state).place(repo, "infantry", 1000, _foreign(), _land(), WarGround.on_land(repo, _land()))
	WarPlans.edit_of(state).place(repo, "archers", 1000, _foreign(), _land(), WarGround.on_land(repo, _land()))
	assert_false(Msg.is_blank(state.war_plans.refusal(repo, "infantry", _foreign(), WarGround.on_land(repo, _land()))))
	assert_eq(WarPlans.edit_of(state).place(repo, "infantry", 1000, _foreign(), _land(), WarGround.on_land(repo, _land())), "")


func test_move_edit_and_remove_each_raise_the_revision() -> void:
	var id := WarPlans.edit_of(state).place(repo, "infantry", 1000, _foreign(), _land(), WarGround.on_land(repo, _land()))
	var rev := state.war_plans.rev
	assert_true(WarPlans.edit_of(state).move_piece(repo, id, _land() + Vector2(5, 0), WarGround.on_land(repo, _land() + Vector2(5, 0)), 180))
	assert_gt(state.war_plans.rev, rev)
	assert_almost_eq(state.war_plans.pieces[id].at_px(repo).distance_to(_land() + Vector2(5, 0)), 0.0, 0.01)
	assert_eq(state.war_plans.pieces[id].facing_deg, 180)
	assert_false(WarPlans.edit_of(state).move_piece(repo, id, _sea(), WarGround.on_land(repo, _sea()), 0), "never onto the sea")
	rev = state.war_plans.rev
	assert_true(WarPlans.edit_of(state).edit_piece(repo, id, "archers", 3050, WarPlans.UNKNOWN))
	assert_gt(state.war_plans.rev, rev)
	assert_eq(state.war_plans.pieces[id].arm, "archers")
	assert_eq(state.war_plans.pieces[id].heads, 3100)
	assert_true(WarPlans.edit_of(state).remove(id))
	assert_false(WarPlans.edit_of(state).remove(id))


func test_the_default_side() -> void:
	var at := _land()
	assert_eq(WarGround.side_at(repo, state, at, ""), WarPlans.UNKNOWN, "our own ground: no holder to take")
	assert_eq(WarGround.side_at(repo, state, at, _foreign()), _foreign(), "else the last side chosen")


func test_clear_takes_only_what_lies_in_the_rect() -> void:
	var a := WarPlans.edit_of(state).place(repo, "infantry", 1000, _foreign(), _land(), WarGround.on_land(repo, _land()))
	var far := Vector2(-1, -1)
	for id: int in repo.cells:
		var c: Dictionary = repo.cells[id]
		if not MapTerrain.is_water(c) and MapTerrain.cell_center(repo, c).distance_to(_land()) > 200.0:
			far = MapTerrain.cell_center(repo, c)
			break
	var b := WarPlans.edit_of(state).place(repo, "infantry", 1000, _foreign(), far, WarGround.on_land(repo, far))
	var rect := Rect2(_land() - Vector2(50, 50), Vector2(100, 100))
	assert_eq(state.war_plans.pieces_in(repo, rect).keys(), [a])
	assert_eq(WarPlans.edit_of(state).clear(repo, "pieces", rect), 1)
	assert_false(state.war_plans.pieces.has(a))
	assert_true(state.war_plans.pieces.has(b))


# --- strokes ----------------------------------------------------------------

func _path() -> PackedVector2Array:
	var o := _land()
	return PackedVector2Array([o, o + Vector2(10, 4), o + Vector2(25, 2)])


func test_a_stroke_is_drawn_in_whole_metres() -> void:
	var id := WarPlans.edit_of(state).draw(repo, "arrow", "blue", _path(), 0.0, "")
	assert_eq(id, "s1")
	var s := state.war_plans.strokes[id]
	assert_eq([s.kind, s.colour, s.pts.size()], ["arrow", "blue", 3])
	var pts := s.points_px(repo)
	for i in 3:
		assert_almost_eq(pts[i].distance_to(_path()[i]), 0.0, 0.01)


func test_stroke_refusals() -> void:
	assert_false(Msg.is_blank(state.war_plans.stroke_refusal(repo, "doodle", "blue", _path(), 0.0, "")), "an unknown kind")
	assert_false(Msg.is_blank(state.war_plans.stroke_refusal(repo, "arrow", "green", _path(), 0.0, "")), "an unknown colour")
	assert_false(Msg.is_blank(state.war_plans.stroke_refusal(repo, "arrow", "blue", PackedVector2Array([_land()]), 0.0, "")),
		"a path needs two points")
	var many := PackedVector2Array()
	for i in int(repo.bal("war_plan_points_max")) + 1:
		many.append(_land() + Vector2(i, 0))
	assert_false(Msg.is_blank(state.war_plans.stroke_refusal(repo, "arrow", "blue", many, 0.0, "")), "too many points")
	assert_false(Msg.is_blank(state.war_plans.stroke_refusal(repo, "objective", "ink", PackedVector2Array([_land()]), 0.0, "")),
		"a ring needs a radius")
	assert_true(Msg.is_blank(state.war_plans.stroke_refusal(repo, "objective", "ink", PackedVector2Array([_land()]), 4.0, "Obj. A")))
	assert_false(Msg.is_blank(state.war_plans.stroke_refusal(repo, "phase", "ink", _path(), 0.0, "x".repeat(25))), "a name too long")
	repo.balance["war_plan_strokes_max"] = 1
	WarPlans.edit_of(state).draw(repo, "arrow", "blue", _path(), 0.0, "")
	assert_false(Msg.is_blank(state.war_plans.stroke_refusal(repo, "arrow", "blue", _path(), 0.0, "")), "the cap")


func test_default_names_count_on() -> void:
	assert_eq(state.war_plans.next_name(repo, "phase"), "Line I")
	WarPlans.edit_of(state).draw(repo, "phase", "ink", _path(), 0.0, state.war_plans.next_name(repo, "phase"))
	assert_eq(state.war_plans.next_name(repo, "phase"), "Line II")
	assert_eq(state.war_plans.next_name(repo, "objective"), "Obj. A")
	WarPlans.edit_of(state).draw(repo, "objective", "ink", PackedVector2Array([_land()]), 4.0, "Obj. A")
	assert_eq(state.war_plans.next_name(repo, "objective"), "Obj. B")
	assert_eq(state.war_plans.next_name(repo, "arrow"), "", "an arrow has no default name")


func test_reshape_shift_and_restyle() -> void:
	var id := WarPlans.edit_of(state).draw(repo, "front", "red", _path(), 0.0, "")
	var moved := _path()
	moved[1] += Vector2(0, 6)
	assert_true(WarPlans.edit_of(state).reshape(repo, id, moved))
	assert_almost_eq(state.war_plans.strokes[id].points_px(repo)[1].distance_to(moved[1]), 0.0, 0.01)
	assert_true(WarPlans.edit_of(state).shift(repo, id, Vector2(10, 0)))
	assert_almost_eq(state.war_plans.strokes[id].points_px(repo)[0].distance_to(_path()[0] + Vector2(10, 0)), 0.0, 0.01)
	assert_true(WarPlans.edit_of(state).restyle(repo, id, {"colour": "blue", "dashed": 1, "flip": 1, "name": "Brackwood"}))
	var s := state.war_plans.strokes[id]
	assert_eq([s.colour, s.dashed, s.flip, s.name], ["blue", true, 1, "Brackwood"])
	assert_false(WarPlans.edit_of(state).restyle(repo, id, {"colour": "green"}), "an unknown colour")


func test_strokes_in_reads_bounds_so_a_crossing_stroke_shows_on_both_rects() -> void:
	var o := _land()
	var id := WarPlans.edit_of(state).draw(repo, "arrow", "blue", PackedVector2Array([o, o + Vector2(100, 0)]), 0.0, "")
	var left := Rect2(o - Vector2(10, 10), Vector2(50, 20))
	var right := Rect2(o + Vector2(60, -10), Vector2(50, 20))
	var away := Rect2(o + Vector2(0, 100), Vector2(50, 20))
	assert_eq(state.war_plans.strokes_in(repo, left).size(), 1)
	assert_eq(state.war_plans.strokes_in(repo, right).size(), 1)
	assert_eq(state.war_plans.strokes_in(repo, away).size(), 0)
	assert_eq(state.war_plans.strokes_in(repo, left).keys(), [id])
	var ring := WarPlans.edit_of(state).draw(repo, "objective", "ink", PackedVector2Array([o + Vector2(0, 130)]), 40.0, "Obj. A")
	assert_eq(state.war_plans.strokes_in(repo, away).keys(), [ring],
		"a ring is found by its rim")


# --- the save ---------------------------------------------------------------

func test_plans_survive_the_json_save_whole() -> void:
	WarPlans.edit_of(state).place(repo, "infantry", 1500, _foreign(), _land(), WarGround.on_land(repo, _land()), 45)
	WarPlans.edit_of(state).draw(repo, "phase", "ink", _path(), 0.0, "i5")   # a name shaped like the save's int code
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	assert_eq(var_to_str(back.war_plans.to_dict()), var_to_str(state.war_plans.to_dict()))
	assert_eq(back.war_plans.strokes["s2"].name, "i5")
	assert_eq(back.war_plans.strokes["s2"].pts, state.war_plans.strokes["s2"].pts)


func test_an_old_save_loads_with_no_plans() -> void:
	var d := state.to_dict()
	d.erase("war_plans")
	var back := GameState.from_dict(d)
	assert_eq(back.war_plans.pieces.size(), 0)
	assert_eq(back.war_plans.strokes.size(), 0)
	assert_eq(WarPlans.edit_of(back).place(repo, "infantry", 1000, _foreign(), _land(), WarGround.on_land(repo, _land())), "p1")


func test_restore_puts_a_snapshot_back() -> void:
	var before := state.war_plans.clone()
	WarPlans.edit_of(state).place(repo, "infantry", 1000, _foreign(), _land(), WarGround.on_land(repo, _land()))
	WarPlans.edit_of(state).restore(before)
	assert_eq(state.war_plans.pieces.size(), 0)
	assert_gt(state.war_plans.rev, before.rev, "a restore is a change the caches must see")


func test_no_engine_rule_reads_the_plans() -> void:
	var a := SuiteData.campaign(repo, 42)
	var b := SuiteData.campaign(repo, 42)
	WarPlans.edit_of(b).place(repo, "cavalry", 5000, _foreign(), _land(), WarGround.on_land(repo, _land()))
	WarPlans.edit_of(b).draw(repo, "arrow", "red", _path(), 0.0, "")
	var engine_a := TickEngine.new(repo)
	var engine_b := TickEngine.new(repo)
	for i in 3:
		engine_a.advance(a)
		engine_b.advance(b)
	var da := a.to_dict()
	var db := b.to_dict()
	da.erase("war_plans")
	db.erase("war_plans")
	assert_eq(JSON.stringify(da), JSON.stringify(db))


## The rake's tip reads a supposed piece within war_plan_contact_km.
func test_the_piece_nearest_a_point_within_reach() -> void:
	var at := _land()
	var id := WarPlans.edit_of(state).place(repo, "infantry", 1000, _foreign(), at, WarGround.on_land(repo, at))
	var km := repo.bal("war_plan_contact_km")
	var px := km * MapCoords.px_per_unit(repo)
	assert_same(state.war_plans.piece_near(repo, at + Vector2(px * 0.5, 0), km), state.war_plans.pieces[id])
	assert_null(state.war_plans.piece_near(repo, at + Vector2(px * 1.5, 0), km), "beyond reach")


# --- a front's facing -------

## An eastward line (y down): the drawer's right is SOUTH (+y), flip 0; the
## left is north, flip 1.
func test_a_front_faces_the_side_its_nearest_target_lies_on() -> void:
	var line := PackedVector2Array([Vector2(0, 0), Vector2(100, 0)])
	assert_eq(WarPlans.facing_flip(line, [Vector2(50, 30)]), 0, "a target south of an eastward line: the right")
	assert_eq(WarPlans.facing_flip(line, [Vector2(50, -30)]), 1, "north: the left")
	assert_eq(WarPlans.facing_flip(line, []), 1, "nothing to face: the drawer's left")
	assert_eq(WarPlans.facing_flip(line, [Vector2(50, -80), Vector2(90, 20)]), 0, "the NEAREST target decides")
	var bent := PackedVector2Array([Vector2(0, 0), Vector2(100, 0), Vector2(100, 100)])
	assert_eq(WarPlans.facing_flip(bent, [Vector2(130, 60)]), 1, "on the southward leg east is the left")


func test_the_opposing_points_are_the_other_sides() -> void:
	var o := _land()
	var blue := WarPlans.edit_of(state).draw(repo, "arrow", "blue", PackedVector2Array([o, o + Vector2(20, 0)]), 0.0, "")
	var red := WarPlans.edit_of(state).draw(repo, "front", "red", PackedVector2Array([o + Vector2(0, 40), o + Vector2(20, 40)]), 0.0, "")
	assert_ne(WarPlans.edit_of(state).place(repo, "infantry", 1000, _foreign(), o + Vector2(3, 2), WarGround.on_land(repo, o + Vector2(3, 2)), 0), "", "premise: on land")
	var ours: Array = [o + Vector2(-50, 0)]
	var for_red := state.war_plans.opposing_points(repo, "red", ours, red)
	assert_eq(for_red.size(), 3, "the blue stroke's two points and our piece")
	assert_almost_eq((for_red[0] as Vector2).distance_to(o), 0.0, 0.01)
	var for_blue := state.war_plans.opposing_points(repo, "blue", ours, blue)
	assert_eq(for_blue.size(), 3, "the red front's two points and the supposed piece; never ours")
	assert_eq(state.war_plans.opposing_points(repo, "red", ours, blue).size(), 1,
		"a stroke never faces itself: only our piece is left when the blue one is the one asking")


func test_a_front_drawn_with_a_facing_keeps_it() -> void:
	var id := WarPlans.edit_of(state).draw(repo, "front", "red", _path(), 0.0, "", false, 1)
	assert_eq(state.war_plans.strokes[id].flip, 1)
	var plain := WarPlans.edit_of(state).draw(repo, "front", "red", _path(), 0.0, "")
	assert_eq(state.war_plans.strokes[plain].flip, 0, "no facing given: the right, as before")


func test_a_red_arrow_drawn_for_a_supposed_piece_goes_with_it() -> void:
	var o := _land()
	var p := WarPlans.edit_of(state).place(repo, "cavalry", 2000, _foreign(), o, WarGround.on_land(repo, o), 0)
	var arrow := WarPlans.edit_of(state).draw(repo, "arrow", "red", _path(), 0.0, "", false, -1, p)
	var free := WarPlans.edit_of(state).draw(repo, "front", "red", _path(), 0.0, "")
	assert_eq(state.war_plans.strokes[arrow].of, p)
	assert_false(state.war_plans.strokes[free].to_dict().has("of"), "a mark drawn for nothing names nothing")
	assert_true(WarPlans.edit_of(state).remove(p))
	assert_false(state.war_plans.strokes.has(arrow), "the piece's arrow went with it")
	assert_true(state.war_plans.strokes.has(free))
