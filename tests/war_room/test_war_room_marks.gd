extends "res://tests/war_room/war_room_view_test.gd"
## What the view draws over the sheet: drafts, the near look's reading, supply lines and march arrows.

func test_a_draft_plants_a_pale_pennant_with_a_draft_slip() -> void:
	var p: Dictionary = {}
	for q: Dictionary in WarRoom.pieces(repo, state):
		if not bool(q["naval"]):
			p = q
			break
	var code := String(p["code"])
	view.lay_sheet(int(p["sheet"]))
	await wait_process_frames(2)
	var rect: Rect2 = WarSheets.series(repo)[int(p["sheet"])]["rect"]
	var to: Vector2 = (p["at"] as Vector2).move_toward(rect.get_center(), 10.0)
	WarDrafts.plant(repo, state, code, "march", to)
	view.refresh()
	await wait_process_frames(1)
	var pen := (view.get_node("%Pennants") as WarPennants).pennant(code + "_draft")
	assert_not_null(pen)
	assert_eq(String(pen.get_meta("code")), code)
	assert_eq((pen.get_node("Slip") as Label3D).text, "draft")
	for m: MeshInstance3D in Map3DUnits.meshes(pen):
		assert_almost_eq(m.transparency, 1.0 - repo.bal("war_draft_alpha"), 0.001)
	WarDrafts.strike(state, code)
	view.refresh()
	await wait_process_frames(1)
	assert_null((view.get_node("%Pennants") as WarPennants).pennant(code + "_draft"))


func test_a_draft_stays_a_blue_crayon_arrow_from_its_piece() -> void:
	var p: Dictionary = {}
	for q: Dictionary in WarRoom.pieces(repo, state):
		if not bool(q["naval"]):
			p = q
			break
	view.lay_sheet(int(p["sheet"]))
	await wait_process_frames(2)
	var rect: Rect2 = WarSheets.series(repo)[int(p["sheet"])]["rect"]
	WarDrafts.plant(repo, state, String(p["code"]), "march", (p["at"] as Vector2).move_toward(rect.get_center(), 10.0))
	view.refresh()
	await wait_process_frames(2)
	var hud := view.get_node("%PlanHud") as WarPlanHud   # under the pending crayon
	var arrows: Array = view._pointer.orders()
	assert_eq(arrows.size(), 1, "one arrow")
	assert_eq(String(arrows[0]["kind"]), WarOrderArrows.DRAFT, "pencilled: the paler draft arrow")
	assert_eq(arrows[0]["members"], [String(p["code"])])
	var crayon: Array = hud.orders_ink()["crayon"]
	assert_false(crayon.is_empty(), "the arrow's crayon")
	for c: Dictionary in crayon:
		assert_eq(String(c["colour"]), "blue_draft")
	assert_true(hud.drawing())


func test_a_resized_view_redraws_its_lines_where_the_pennants_now_stand() -> void:
	var p: Dictionary = {}
	for q: Dictionary in WarRoom.pieces(repo, state):
		if not bool(q["naval"]):
			p = q
			break
	view.lay_sheet(int(p["sheet"]))
	await wait_process_frames(2)
	var rect: Rect2 = WarSheets.series(repo)[int(p["sheet"])]["rect"]
	var to: Vector2 = (p["at"] as Vector2).move_toward(rect.get_center(), 10.0)
	WarDrafts.plant(repo, state, String(p["code"]), "march", to)
	view.refresh()
	await wait_process_frames(2)
	view.size = Vector2(1300, 600)   # the room widens over the column
	await wait_process_frames(2)
	var line: PackedVector2Array = view._pointer.orders()[0]["lines"][0]
	var end: Vector2 = line[line.size() - 1]
	assert_almost_eq(end.distance_to(view.screen_pos_of_px(to)), 0.0, 1.0, "the line follows the view's new projection")


func test_a_refused_draft_says_why_on_its_slip() -> void:
	var p: Dictionary = {}
	for q: Dictionary in WarRoom.pieces(repo, state):
		if not bool(q["naval"]):
			p = q
			break
	var code := String(p["code"])
	view.lay_sheet(int(p["sheet"]))
	await wait_process_frames(2)
	var rect: Rect2 = WarSheets.series(repo)[int(p["sheet"])]["rect"]
	WarDrafts.plant(repo, state, code, "march", (p["at"] as Vector2).move_toward(rect.get_center(), 10.0))
	state.war_drafts[code]["refused"] = "The chancery cannot pay"
	view.refresh()
	await wait_process_frames(1)
	var slip := (view.get_node("%Pennants") as WarPennants).pennant(code + "_draft").get_node("Slip") as Label3D
	assert_string_contains(slip.text, "The chancery cannot pay")


func test_leaning_in_writes_the_near_look_into_the_table() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	var mat := (view.get_node("%Table") as MeshInstance3D).get_active_material(0) as ShaderMaterial
	view.lean_to(repo.bal("war_cam_max_m"))
	assert_eq(float(mat.get_shader_parameter("fine_alpha")), 0.0)
	assert_eq(float(mat.get_shader_parameter("contour_m")), repo.bal("war_contour_m"))
	view.lean_to(repo.bal("war_cam_min_m"))
	assert_eq(float(mat.get_shader_parameter("fine_alpha")), 1.0)
	assert_eq(float(mat.get_shader_parameter("contour_m")), WarNear.contour_m(repo, repo.bal("war_cam_min_m")))


func test_resting_on_open_table_reads_the_ground_once() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	watch_signals(view)
	var r: Rect2 = WarSheets.series(repo)[0]["cell"]
	var at: Vector2 = view.screen_pos_of_px(r.get_center())
	if view.piece_under(at) != "":
		at += Vector2(40, 40)
	_hover(at)
	view._process(repo.bal("war_hover_delay_s") + 0.01)
	assert_signal_emit_count(view, "ground_hovered", 1)
	view._process(1.0)
	assert_signal_emit_count(view, "ground_hovered", 1, "once per rest")
	_hover(at + Vector2(repo.bal("war_hover_still_px") * 4.0, 0))
	assert_signal_emitted(view, "hover_cleared")


func test_no_reading_off_the_table() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	watch_signals(view)
	_hover(Vector2(2, 2))   # the room's corner, past the table at the opening view
	view._process(repo.bal("war_hover_delay_s") + 0.01)
	if view.pack_at(Vector2(2, 2)).x < 0.0:
		assert_signal_not_emitted(view, "ground_hovered")


func test_the_fine_prints_legibility_limit_is_bound_from_data() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	var mat := (view.get_node("%Table") as MeshInstance3D).get_active_material(0) as ShaderMaterial
	assert_eq(float(mat.get_shader_parameter("fine_texels_per_px")), repo.bal("war_fine_texels_per_px"))


func test_the_near_zoom_patch_comes_on_close_and_goes_far() -> void:
	view._inks.frame_done = get_tree().process_frame   # headless never posts a draw
	view.lay_sheet(0)
	await wait_process_frames(2)
	var mat := (view.get_node("%Table") as MeshInstance3D).get_active_material(0) as ShaderMaterial
	view.lean_to(repo.bal("war_cam_min_m"))
	assert_eq(float(mat.get_shader_parameter("detail_on")), 1.0)
	var uv: Vector4 = mat.get_shader_parameter("detail_uv")
	assert_true(uv.x >= -0.001 and uv.y >= -0.001 and uv.z <= 1.001 and uv.w <= 1.001, "the patch lies on the sheet: %s" % uv)
	assert_lt(uv.z - uv.x, 0.5, "and is a small part of it")
	assert_gt((view.get_node("%DetailViewport") as SubViewport).size.x, 2)
	view.lean_to(repo.bal("war_cam_max_m"))
	assert_eq(float(mat.get_shader_parameter("detail_on")), 0.0)
	assert_eq((view.get_node("%DetailViewport") as SubViewport).size, Vector2i(2, 2), "leaning out gives the patch's target back")
	assert_null(mat.get_shader_parameter("detail_tex"), "and unbinds it")
	view.lean_to(repo.bal("war_cam_min_m"))
	await wait_process_frames(3)
	assert_eq((view.get_node("%DetailViewport") as SubViewport).render_target_update_mode, SubViewport.UPDATE_DISABLED,
		"drawn once, then left alone")
	view.set_active(false)
	assert_eq((view.get_node("%DetailViewport") as SubViewport).size, Vector2i(2, 2), "given back when the room shuts")


func test_a_pointer_that_leaves_the_view_reads_nothing() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	watch_signals(view)
	_hover(_open_ground())
	view.notification(Control.NOTIFICATION_MOUSE_EXIT)   # onto the folio, the margin, the bars
	view._process(repo.bal("war_hover_delay_s") + 0.01)
	assert_signal_not_emitted(view, "ground_hovered")


func test_a_camera_move_clears_the_slip_and_restarts_the_rest() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	watch_signals(view)
	_hover(_open_ground())
	view._process(repo.bal("war_hover_delay_s") + 0.01)
	assert_signal_emit_count(view, "ground_hovered", 1)
	view.lean_to(view.camera_rig().distance * 0.9)   # the wheel, a key pan, the north turn
	assert_signal_emitted(view, "hover_cleared")
	view._process(repo.bal("war_hover_delay_s") + 0.01)
	assert_signal_emit_count(view, "ground_hovered", 1, "no stale reading after the move")


func test_no_reading_while_an_order_is_being_aimed() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	watch_signals(view)
	view.aim.aiming = true   # the confirm menu is up beside the tip
	_hover(_open_ground())
	view._process(repo.bal("war_hover_delay_s") + 0.01)
	assert_signal_not_emitted(view, "ground_hovered")
	view.aim.aiming = false


func test_closing_at_a_near_lean_unbinds_the_patch_and_reopening_redraws_it() -> void:
	view._inks.frame_done = get_tree().process_frame
	view.lay_sheet(0)
	await wait_process_frames(2)
	var mat := (view.get_node("%Table") as MeshInstance3D).get_active_material(0) as ShaderMaterial
	view.lean_to(repo.bal("war_cam_min_m"))
	assert_eq(float(mat.get_shader_parameter("detail_on")), 1.0)
	view.set_active(false)
	assert_eq(float(mat.get_shader_parameter("detail_on")), 0.0, "no patch sampled from a given-back target")
	assert_null(mat.get_shader_parameter("detail_tex"))
	view.set_active(true)
	assert_eq(float(mat.get_shader_parameter("detail_on")), 1.0, "drawn again on reopening at the same lean")
	assert_gt((view.get_node("%DetailViewport") as SubViewport).size.x, 2)


## a pointer resting on a piece names the piece (its combat
## figures), never the ground under it.
func test_resting_on_a_piece_reads_the_piece_not_the_ground() -> void:
	view.lay_sheet(int(WarRoom.pieces(repo, state)[0]["sheet"]))
	await wait_process_frames(2)
	var p := _first_land_piece()
	var at: Vector2 = view.screen_pos_of_px(p["at"])
	watch_signals(view)
	_hover(at)
	view._process(repo.bal("war_hover_delay_s") + 0.01)
	assert_signal_emitted_with_parameters(view, "piece_hovered", [view.piece_under(at), at])
	assert_signal_not_emitted(view, "ground_hovered")
	view._process(1.0)
	assert_signal_emit_count(view, "piece_hovered", 1, "once per rest")


## the supply lines are gold ribbons on the table that end
## where the piece stands NOW, following it as it is pushed.
func test_a_flowing_supply_line_is_laid_and_follows_its_piece() -> void:
	var p := _first_land_piece_anywhere()
	var code := String(p["code"])
	state.supply_lines[code] = SupplyLines.new_record(TownStores.realm_towns(repo, state)[0], 1000, 1)
	state.supply_lines[code]["state"] = SupplyLines.FLOWING
	view.lay_sheet(int(p["sheet"]))
	await wait_process_frames(2)
	if WarSupplyFlow.routes(repo, state, view.sheet_rect()).is_empty():
		pass_test("this fixture's line does not reach the sheet")
		return
	var before := view.supply_marks.flow_mesh()
	assert_not_null(before, "the line is laid")
	var piece := (view.get_node("%Pieces") as WarPieces).piece(code)
	if piece == null:
		return
	piece.position += Vector3(0.05, 0, 0)
	view.redraw_marks()   # as WarPieces asks every frame a piece is pushed
	assert_ne(view.supply_marks.flow_mesh(), before, "laid again to the piece's new place")


## a FRONT line is drawn on its own dark dashed mesh, never
## the gold ribbon; flowing again, the dashes go.
func test_a_broken_supply_line_is_laid_dark_dashed() -> void:
	var p := _first_land_piece_anywhere()
	var code := String(p["code"])
	state.supply_lines[code] = SupplyLines.new_record(TownStores.realm_towns(repo, state)[0], 1000, 1)
	state.supply_lines[code]["state"] = SupplyLines.FRONT
	view.lay_sheet(int(p["sheet"]))
	await wait_process_frames(2)
	if WarSupplyFlow.routes(repo, state, view.sheet_rect(), SupplyLines.FRONT).is_empty():
		pass_test("this fixture's line does not reach the sheet")
		return
	assert_null(view.supply_marks.flow_mesh(), "no gold ribbon for a broken line")
	assert_not_null(view.supply_marks.broken_mesh(), "its dark dashes")
	assert_not_null(view.supply_marks.broken_look(), "worn from war_supply_broken.tres")
	state.supply_lines[code]["state"] = SupplyLines.FLOWING
	view.lay_sheet(int(p["sheet"]))
	await wait_process_frames(2)
	assert_null(view.supply_marks.broken_mesh(), "flowing again: no dashes")


## (spec 2026-10-08-war-room-draw-orders rulings 10, 19):
## drafts on one drawn path are ONE arrow; the arrow a march being edited
## draws is the pending one alone; sealed and marching, it stays an arrow
## whose tail leaves the piece where it is drawn.
func test_drafts_on_one_path_are_one_arrow_and_an_edited_one_is_the_pending_arrow() -> void:
	view.lay_sheet(int(_first_land_piece_anywhere()["sheet"]))
	await wait_process_frames(2)
	var two := _land_pieces().slice(0, 2)
	if two.size() < 2:
		pending("two land pieces on a sheet")
		return
	var rect := view.sheet_rect()
	var a := String(two[0]["code"])
	var b := String(two[1]["code"])
	var bend := ((two[0]["at"] as Vector2) + rect.get_center()) * 0.5
	var to := rect.get_center()
	WarDrafts.plant(repo, state, a, "march", to, [bend])
	WarDrafts.plant(repo, state, b, "march", to, [])
	view.refresh()
	await wait_process_frames(1)
	var arrows: Array = view._pointer.orders()
	assert_eq(arrows.size(), 1, "one arrow for the order's group")
	assert_eq(arrows[0]["members"], [a, b], "the lead (the bend) with its head, the other its feeder")
	view.aim.code = a
	view.aim.dest = to
	view.aim.aiming = true   # Edit route…: a's march is the pending blue arrow
	view.redraw_marks()
	var left: Array = view._pointer.orders()
	assert_eq(left.size(), 1)
	assert_eq(left[0]["members"], [b], "a's draft is drawn by the pending arrow alone")
	view.aim.aiming = false
	view.aim.code = ""


func test_a_marching_column_keeps_its_arrow_from_where_its_piece_is_drawn() -> void:
	var p := _first_land_piece_anywhere()
	view.lay_sheet(int(p["sheet"]))
	await wait_process_frames(2)
	var code := String(p["code"])
	var to: Vector2 = (p["at"] as Vector2).move_toward(view.sheet_rect().get_center(), 10.0)
	ArmyRoute.set_march(repo, state, code, to)
	view.refresh()
	await wait_process_frames(1)
	var arrows: Array = view._pointer.orders()
	assert_eq(arrows.size(), 1)
	assert_eq(String(arrows[0]["kind"]), WarOrderArrows.SEALED, "order received: full strength")
	var line: PackedVector2Array = arrows[0]["lines"][0]
	var node := (view.get_node("%Pieces") as WarPieces).piece(code)
	var at := view.camera().unproject_position(node.global_position) / view.window_scale()
	assert_almost_eq(line[0].distance_to(at), 0.0, 0.5, "the tail leaves the piece where it is drawn")
	assert_almost_eq(line[line.size() - 1].distance_to(view.screen_pos_of_px(to)), 0.0, 1.0, "the head at the end")
	for c: Dictionary in (view.get_node("%PlanHud") as WarPlanHud).orders_ink()["crayon"]:
		assert_eq(String(c["colour"]), "blue")
