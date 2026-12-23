extends "res://tests/war_room/war_room_view_test.gd"
## The room's view laid with a sheet: the table, the ink, the chart, a swap and a toss.

func test_laying_a_sheet_builds_the_table_at_the_sheets_ratio() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	assert_eq(view.sheet_index(), 0)
	var table: MeshInstance3D = view.get_node("%Table")
	var aabb := table.mesh.get_aabb()
	var r: Rect2 = WarSheets.series(repo)[0]["rect"]
	assert_almost_eq(aabb.size.x, repo.bal("war_table_w_m"), 0.001)
	assert_almost_eq(aabb.size.z, WarRoomTable.depth_m(r, repo.bal("war_table_w_m")), 0.001)


func test_a_point_on_the_sheet_projects_into_the_view() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	var r: Rect2 = WarSheets.series(repo)[0]["rect"]
	var at: Variant = view.screen_pos_of_px(r.get_center())
	assert_not_null(at)
	assert_true(Rect2(Vector2.ZERO, view.size).has_point(at), "the sheet's centre is in the opening view")


func test_the_tree_carries_the_nodes_later_tasks_fill() -> void:
	for n in ["Viewport", "Display", "Camera", "Table", "Pieces", "Pennants", "Room", "Hud", "InkViewport", "Ink"]:
		assert_not_null(view.get_node_or_null("%" + n), n)
	assert_true((view.get_node("%Viewport") as SubViewport).own_world_3d)
	assert_true(view.get_node("%Hud") is WarHud)
	assert_true(view.get_node("%Pennants") is WarPennants)


func test_a_second_lay_supersedes_the_first() -> void:
	view.lay_sheet(0)
	view.lay_sheet(1)  # the first is still awaiting its ink
	await wait_process_frames(3)
	assert_eq(view.sheet_index(), 1)
	var r: Rect2 = WarSheets.series(repo)[1]["rect"]
	var table: MeshInstance3D = view.get_node("%Table")
	assert_almost_eq(table.mesh.get_aabb().size.z, WarRoomTable.depth_m(r, repo.bal("war_table_w_m")), 0.001)


func test_the_ink_cache_holds_one_entry_per_sheet() -> void:
	var img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	view._inks.store(0, 111, img)
	view._inks.store(0, 222, img.duplicate())
	view._inks.store(1, 333, img.duplicate())
	assert_eq(view._inks.cache.size(), 2, "sheets 0 and 1, not three keys")
	assert_eq(view._inks.cache[0]["key"], 222, "a new key replaces the old texture")
	view._inks.store(2, 1, Image.new())
	assert_false(view._inks.cache.has(2), "an empty readback (headless) stores nothing")


func test_the_ink_cache_keeps_the_laid_sheet_and_one_other() -> void:
	var img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	for sheet in [0, 1, 2]:
		view._inks.store(sheet, 10 + sheet, img.duplicate())
	assert_lte(view._inks.cache.size(), 2, "three sheets laid, at most two kept")
	assert_true(view._inks.cache.has(2), "the laid sheet is kept")
	assert_true(view._inks.cache.has(1), "and the one before it")
	assert_false(view._inks.cache.has(0), "the oldest is let go")


## the room shut gives its render targets back and keeps only the laid
## sheet's ink; opened again it is the window's size.
func test_a_shut_room_gives_back_its_render_targets_and_all_but_the_laid_ink() -> void:
	var img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	for sheet in [0, 1]:
		view._inks.store(sheet, 10 + sheet, img.duplicate())
	view.set_active(false)
	var vp: SubViewport = view.get_node("%Viewport")
	assert_eq(vp.size, Vector2i(2, 2), "nothing rendered, nothing held")
	assert_eq(view._inks.cache.keys(), [1], "the laid sheet's ink alone")
	view.set_active(true)
	assert_gt(vp.size.x, 2, "open again, the window's size")


func test_the_ink_viewport_is_smallest_at_rest_and_after_a_paint() -> void:
	var ink: SubViewport = view.get_node("%InkViewport")
	assert_eq(ink.size, WarRoomInk.REST, "nothing is allocated before a sheet is laid")
	view._inks.frame_done = get_tree().process_frame   # headless never posts a draw
	view.lay_sheet(0)
	# frame_done is the process frame here: the paint is over a frame or two on
	await wait_process_frames(5)
	assert_eq(ink.size, WarRoomInk.REST, "the render target is given back after the paint")


## A layer with nothing on it is a small clear texture, never a sheet-sized one
## drawn and read back; a plan drawn on it takes the viewport again.
func test_an_empty_layer_is_not_drawn() -> void:
	var ink: SubViewport = view.get_node("%InkViewport")
	var painter: WarInkPainter = view.get_node("%Ink")
	view._inks.frame_done = get_tree().process_frame
	var row := WarSheets.union(repo, [_town_sheet()])
	var wanted := func() -> bool: return true
	var tex: Texture2D = await view._inks.plan_for(repo, state, row, ink, painter, view.lettering(), view.caps_font(), wanted)
	assert_not_null(tex, "no plans: a clear layer, headless too")
	assert_eq(Vector2i(tex.get_size()), WarRoomInk.REST)
	assert_true(tex.get_image().is_invisible(), "nothing on it")
	assert_eq(ink.size, WarRoomInk.REST, "the viewport was left alone")
	assert_eq(int(view._inks.plan["key"]), WarPlanInk.cache_key(state, row["key"]), "and it is kept until the plans turn")


## A dash is drawn when any of it, its width or its feather, is on the canvas.
func test_only_what_reaches_the_canvas_is_drawn() -> void:
	var canvas := Vector2(100, 80)
	assert_true(WarInkPainter.on_canvas(canvas, Vector2(10, 10), Vector2(20, 10), 2.0))
	assert_true(WarInkPainter.on_canvas(canvas, Vector2(-30, 40), Vector2(130, 40), 2.0), "across it, both ends off")
	assert_true(WarInkPainter.on_canvas(canvas, Vector2(-9, 40), Vector2(-3, 40), 2.0), "its feather comes in")
	assert_false(WarInkPainter.on_canvas(canvas, Vector2(-30, 40), Vector2(-5, 40), 2.0))
	assert_false(WarInkPainter.on_canvas(canvas, Vector2(105, 40), Vector2(130, 40), 2.0))
	assert_false(WarInkPainter.on_canvas(canvas, Vector2(50, 85), Vector2(50, 99), 2.0))


func test_the_ink_texture_is_sized_to_the_sheet_not_square() -> void:
	var r: Rect2 = WarSheets.series(repo)[0]["rect"]
	var s := WarRoomInk.tex_size(repo, r)
	assert_eq(s.x, int(repo.bal("war_sheet_texture_px")))
	assert_almost_eq(float(s.y) / float(s.x), r.size.y / r.size.x, 1.0 / float(s.x) + 0.0001)
	assert_almost_eq(WarRoomInk.used_share(repo, r), 1.0, 0.001, "the sheet fills its texture's height")


func test_a_sheet_out_of_range_is_ignored() -> void:
	view.lay_sheet(999)
	await wait_process_frames(1)
	assert_eq(view.sheet_index(), -1)


func test_pack_at_inverts_screen_pos_of_px_on_land() -> void:
	var si := _town_sheet()
	view.lay_sheet(si)
	await wait_process_frames(2)
	var r: Rect2 = WarSheets.series(repo)[si]["rect"]
	var codes: Array = repo.burgs.keys()
	codes.sort()
	var checked := 0
	for code: String in codes:
		var b: Dictionary = repo.burgs[code]
		var p := Vector2(float(b["x"]), float(b["y"]))
		if not r.grow(-r.size.x * 0.15).has_point(p):
			continue
		var at: Variant = view.screen_pos_of_px(p)
		if at == null:
			continue
		var back := view.pack_at(at)
		assert_lt(back.distance_to(p), r.size.x * 0.01, "%s comes back to itself" % code)
		checked += 1
		if checked >= 5:
			break
	assert_gt(checked, 0, "the sheet has towns to round-trip")


func test_two_views_do_not_share_a_material_or_an_environment() -> void:
	var other: WarRoomView = load("res://scenes/war_room/war_room.tscn").instantiate()
	add_child_autofree(other)
	assert_ne(other.get_node("%Table").material_override, view.get_node("%Table").material_override)
	assert_ne((other.get_node("%Env") as WorldEnvironment).environment, (view.get_node("%Env") as WorldEnvironment).environment)


func test_a_laid_sheet_stands_an_arrow_at_each_neighbouring_side() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	var near := WarSheets.neighbours(repo, 0)
	var arrows: Array = view.get_node("%EdgeArrows").get_children()
	assert_eq(arrows.size(), near.size())
	var want: Array = near.values()
	for a: Node in arrows:
		assert_true(int(a.get_meta("sheet")) in want)
		assert_true((a as Label3D).text.ends_with(String(WarSheets.series(repo)[int(a.get_meta("sheet"))]["id"])))


func test_a_click_on_an_edge_arrow_requests_its_sheet() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	watch_signals(view)
	var arrow := view.get_node("%EdgeArrows").get_child(0) as Label3D
	var at: Vector2 = (view.get_node("%Camera") as Camera3D).unproject_position(arrow.global_position) / view.window_scale()
	_click(at)
	assert_signal_emitted_with_parameters(view, "sheet_requested", [int(arrow.get_meta("sheet"))])


func test_the_chart_letters_every_nth_column_and_numbers_every_nth_row() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	var g := MapCoords.grid_size(repo, repo.bal("war_sheet_deg"))
	var every := int(repo.bal("war_chart_label_every"))
	var labels := view.get_node("%IndexChart").get_children()
	var cols := labels.filter(func(l: Node) -> bool: return String(l.get_meta("axis")) == "col")
	var rows := labels.filter(func(l: Node) -> bool: return String(l.get_meta("axis")) == "row")
	assert_eq(cols.size(), ceili(float(g.x) / every))
	assert_eq(rows.size(), ceili(float(g.y) / every))
	assert_eq((cols[0] as Label3D).text, "A")
	if cols.size() > 1:
		assert_eq((cols[1] as Label3D).text, WarSheets.column_letters(every))


func test_a_click_on_a_land_cell_of_the_chart_asks_for_its_sheet() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	var cam: Camera3D = view.get_node("%Camera")
	var chart: MeshInstance3D = view.get_node("%IndexChart")
	var tried := 0
	for s: Dictionary in WarSheets.series(repo):
		var uv := WarIndexChart.uv_of_cell(repo, s).get_center()
		var p := WarRoomWall.chart_point(chart, uv)
		var at := cam.unproject_position(p) / view.window_scale()
		if not Rect2(Vector2.ZERO, view.size).has_point(at):
			continue
		assert_eq(WarRoomWall.pick_chart(chart, cam, repo, at * view.window_scale()), int(s["index"]), String(s["id"]))
		tried += 1
	assert_gt(tried, 0, "the chart is in the opening view")


func test_every_chart_corner_stands_in_the_opening_view() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	var cam: Camera3D = view.get_node("%Camera")
	var chart: MeshInstance3D = view.get_node("%IndexChart")
	var half := (chart.mesh as QuadMesh).size * 0.5
	for c: Vector2 in [Vector2(-half.x, -half.y), Vector2(half.x, -half.y), Vector2(-half.x, half.y), Vector2(half.x, half.y)]:
		var at := cam.unproject_position(chart.global_transform * Vector3(c.x, c.y, 0.0)) / view.window_scale()
		assert_true(Rect2(Vector2.ZERO, view.size).has_point(at), "corner %s at %s" % [c, at])


func test_a_ray_that_misses_the_chart_picks_nothing() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	var cam: Camera3D = view.get_node("%Camera")
	var chart: MeshInstance3D = view.get_node("%IndexChart")
	var far_left := chart.global_transform * Vector3(-(chart.mesh as QuadMesh).size.x, 0.0, 0.0)
	assert_eq(WarRoomWall.pick_chart(chart, cam, repo, cam.unproject_position(far_left)), -1, "beside the board")
	# a ray parallel to the board's face
	var flat := Camera3D.new()
	add_child_autofree(flat)
	flat.global_transform = Transform3D(chart.global_transform.basis, chart.global_position + chart.global_transform.basis.z * 0.5)
	flat.global_transform = flat.global_transform.looking_at(flat.global_position + chart.global_transform.basis.x, chart.global_transform.basis.y)
	assert_eq(WarRoomWall.pick_chart(chart, flat, repo, Vector2(0, 0)), -1, "grazing along the face")


func test_a_swap_requested_mid_roll_is_ignored() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	view.swap_to(1)
	view._process(0.01)
	view.swap_to(2)
	view._process(repo.bal("war_sheet_swap_s"))
	assert_eq(view.sheet_index(), 1, "the roll in progress was not redirected")


func test_a_drag_is_not_a_click_on_the_chart() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	watch_signals(view)
	var arrow := view.get_node("%EdgeArrows").get_child(0) as Label3D
	var at: Vector2 = (view.get_node("%Camera") as Camera3D).unproject_position(arrow.global_position) / view.window_scale()
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = at
	view._gui_input(press)
	var release := press.duplicate() as InputEventMouseButton
	release.pressed = false
	release.position = at + Vector2(repo.bal("war_rake_min_px") + 2.0, 0.0)
	view._gui_input(release)
	assert_signal_not_emitted(view, "sheet_requested")


func test_swap_to_lays_the_new_sheet_at_the_midpoint_and_stands_the_table_up_again() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	var swap_s := repo.bal("war_sheet_swap_s")
	view.swap_to(1)
	view._process(swap_s * 0.25)
	assert_eq(view.sheet_index(), 0, "still the first sheet before the midpoint")
	assert_lt((view.get_node("%Table") as Node3D).scale.z, 0.6, "rolling up")
	view._process(swap_s * 0.3)
	assert_eq(view.sheet_index(), 1, "laid at the midpoint")
	view._process(swap_s)
	assert_eq((view.get_node("%Table") as Node3D).scale, Vector3.ONE)


func test_closing_the_room_mid_roll_lays_the_sheet_and_stands_the_table_up() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	view.swap_to(1)
	view._process(0.01)
	view.set_active(false)
	assert_eq(view.sheet_index(), 1)
	assert_eq((view.get_node("%Table") as Node3D).scale, Vector3.ONE)


func test_the_table_knows_its_neat_line() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	var mat := (view.get_node("%Table") as MeshInstance3D).get_active_material(0) as ShaderMaterial
	var s: Dictionary = WarSheets.series(repo)[0]
	var r: Rect2 = s["rect"]
	var c: Rect2 = s["cell"]
	var want := Vector4((c.position.x - r.position.x) / r.size.x, (c.position.y - r.position.y) / r.size.y,
		(c.end.x - r.position.x) / r.size.x, (c.end.y - r.position.y) / r.size.y)
	var got: Vector4 = mat.get_shader_parameter("neat_uv")
	assert_almost_eq(got.x, want.x, 0.0001)
	assert_almost_eq(got.w, want.w, 0.0001)
	assert_almost_eq(float(mat.get_shader_parameter("collar_ink")), repo.bal("war_collar_ink"), 0.0001)


func test_a_chart_pick_tosses_then_lays_and_a_second_pick_mid_toss_is_ignored() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	watch_signals(view)
	var other := 1 if WarSheets.series(repo).size() > 1 else 0
	view.toss_to(other)
	assert_true(view.tossing())
	view.toss_to(0)   # ignored while the marker flies
	assert_signal_not_emitted(view, "sheet_requested", "not laid before it lands")
	await wait_seconds(float(WarToss.plan(Vector3.ZERO, Vector3.ONE, 1, WarToss.rules(repo))["duration"]) + 0.3)
	assert_false(view.tossing())
	assert_signal_emit_count(view, "sheet_requested", 1)
	assert_signal_emitted_with_parameters(view, "sheet_requested", [other])
	var marker := view.marker_for(other)
	var chart := view.get_node("%IndexChart") as MeshInstance3D
	var local := chart.global_transform.affine_inverse() * marker.global_position
	var size := WarRoomWall.map_size(chart)
	var uv := Vector2(local.x / size.x + 0.5, 0.5 - local.y / size.y)
	assert_true(WarIndexChart.uv_of_cell(repo, WarSheets.series(repo)[other]).has_point(uv), "the marker stands on the chosen cell")


func test_a_lay_by_another_route_mid_toss_waits_for_the_toss() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	assert_gte(WarSheets.series(repo).size(), 3)
	view.sheet_requested.connect(view.swap_to)   # as the screen wires it
	var flight := float(WarToss.plan(Vector3.ZERO, Vector3.ONE, 1, WarToss.rules(repo))["duration"])
	view.toss_to(1)
	await wait_seconds(flight - 0.15)
	view.swap_to(2)   # an edge arrow or a margin row just before the marker lands
	await wait_seconds(0.3 + repo.bal("war_sheet_swap_s") * 2.0 + 0.3)
	assert_eq(view.sheet_index(), 1, "the tossed sheet is laid, not one clicked mid-flight")
	var chart := view.get_node("%IndexChart") as MeshInstance3D
	var marker := view.marker_for(1)
	var local := chart.global_transform.affine_inverse() * marker.global_position
	var size := WarRoomWall.map_size(chart)
	assert_true(WarIndexChart.uv_of_cell(repo, WarSheets.series(repo)[1]).has_point(
		Vector2(local.x / size.x + 0.5, 0.5 - local.y / size.y)), "the marker stands on the laid sheet")


func test_a_new_lay_lets_go_of_the_last_sheets_intelligence() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	var mat := (view.get_node("%Table") as MeshInstance3D).get_active_material(0) as ShaderMaterial
	mat.set_shader_parameter("intel_tex", ImageTexture.create_from_image(Image.create(2, 2, false, Image.FORMAT_RGBA8)))
	view.lay_sheet(1)
	assert_null(mat.get_shader_parameter("intel_tex"), "no sheet wears another's supply roads")
