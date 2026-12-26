extends "res://tests/war_room/war_room_view_test.gd"
## The relief worked out in the background (WarRelief) is the one the table's
## maths gives, and a roll asks for it before its midpoint lays it.


func _sheet(index: int) -> Dictionary:
	return WarSheets.union(repo, [index])


## The relief asked for on the main thread, step by step.
func _assert_is_the_relief_of(draft: WarRelief.Draft, sheet: Dictionary) -> void:
	var rect: Rect2 = sheet["rect"]
	var bake := WarBake.of(repo)
	var raw := bake.heights(rect, draft.nx, draft.nz) if bake != null else WarRoomTable.flat(draft.nx, draft.nz)
	assert_eq(draft.key, String(sheet["key"]))
	assert_eq(draft.nz, WarRoomTable.rows_for(rect, draft.nx))
	# compared whole: a failure must not print a hundred thousand vertices
	assert_true(draft.heights == WarRoomTable.clamp_sea(WarRoomTable.taper_collar(raw, draft.nx, draft.nz, rect, sheet.get("cell", rect))), "the heights")
	var w := WarRoomTable.width_for(repo, sheet)
	var depth := WarRoomTable.depth_m(rect, w)
	var want := WarRoomTable.build_mesh(WarRoomTable.clamp_sea(raw), draft.nx, draft.nz, w, depth, draft.y_scale, raw,
		WarRoomTable.shore_share(repo, raw, draft.nx, draft.nz, w, depth), draft.heights)
	assert_true(_same(draft.mesh(), want), "the mesh")


func _same(a: Mesh, b: Mesh) -> bool:
	return var_to_bytes(a.surface_get_arrays(0)) == var_to_bytes(b.surface_get_arrays(0))


func test_the_relief_is_the_tables() -> void:
	var work := WarRelief.new()
	work.begin(repo, _sheet(0), null)
	_assert_is_the_relief_of(work.take(), _sheet(0))
	assert_null(work.take(), "taken once")


func test_the_sheet_asked_for_last_is_the_one_taken() -> void:
	var work := WarRelief.new()
	work.begin(repo, _sheet(0), null)
	work.begin(repo, _sheet(1), null)
	_assert_is_the_relief_of(work.take(), _sheet(1))


func test_relief_let_go_unread_calls_its_thread_back() -> void:
	repo.balance["frame_share_ms"] = 6.0
	var work := WarRelief.new(add_child_autofree(FrameShare.new(repo)))
	work.begin(repo, _sheet(0), null)
	work = null
	assert_null(work, "freed with its thread running: it waits for it, and nothing errors")
	repo.balance["frame_share_ms"] = 0.0


## A roll lays at its midpoint the sheet it was asked for, whatever was begun.
func test_a_roll_lays_the_sheet_it_rolled_for() -> void:
	view.lay_sheet(0)
	view.set_active(true)
	view.swap_to(1)
	assert_true(view.rolling())
	assert_eq(view.sheet_index(), 0, "the old sheet still lies there")
	await wait_until(func() -> bool: return not view.rolling(), 5.0)
	assert_eq(view.sheet_index(), 1)
	var want := WarRelief.new()
	want.begin(repo, view.laid_sheet(), view._relief)
	assert_true(_same((view.get_node("%Table") as MeshInstance3D).mesh, want.take().mesh()), "the table wears sheet 1's relief")
