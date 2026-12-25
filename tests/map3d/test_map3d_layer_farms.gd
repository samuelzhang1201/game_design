extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## Map3DLayerFarms: the farmsteads of the manors with no settlement, drawn near the camera in the
## Houses layer's meshes, a batch a building type and square, outside its budget.

const RunDir := preload("res://tests/run_dir.gd")
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}
const HEIGHT := 777.5  ## the ground's, no default of anything
const HEAD := "burg_code,rank,x_m,z_m,yaw_deg,type,scale,height_scale"

var _repo: DataRepository
var _ctx: Map3DContext
var _houses: Map3DLayerHouses
var _farms: Map3DLayerFarms
var _all: Dictionary
var _burg := ""


func before_all() -> void:
	_repo = SuiteData.repo()
	var codes: Array = _repo.burgs.keys()
	codes.sort()
	_burg = codes[0]


## One settlement of a chapel, two farms near (0, 0), in two squares of the batches' grid, and one a
## kilometre out of their reach.
func before_each() -> void:
	var path := RunDir.dir("map3d_layer_farms").path_join("houses.csv")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_line(HEAD)
	f.store_line("%s,0,0,0,0,chapel,1,1" % _burg)
	f.store_line("manor_7,0,500,0,30,cottage_a,0.9,1")
	f.store_line("manor_7,1,530,0,300,byre,0.9,1")
	f.store_line("manor_8,0,-500,0,90,cottage_a,0.9,1")
	f.store_line("manor_8,1,-500,30,0,barn_b,0.9,1")
	f.store_line("manor_8,2,-530,0,0,cottage_a,0.8,1")
	f.store_line("manor_9,0,%f,0,0,cottage_a,0.9,1" % (_repo.bal("map3d_farm_view_m") + 1000.0))
	f.close()
	_all = Map3DHouses.load_csv(path)
	_ctx = Map3DContext.new(_repo, WORLD)
	_ctx.height_fn = func(_xz: Vector2) -> float: return HEIGHT
	_ctx.cam.distance = 1000.0
	var world := Node3D.new()
	add_child_autofree(world)
	_houses = Map3DLayerHouses.new()
	_houses.houses_override = Map3DHouses.only(_all, false)
	_farms = Map3DLayerFarms.new()
	_farms.farms_override = Map3DHouses.only(_all, true)
	_houses.farms = _farms
	world.add_child(_houses)
	world.add_child(_farms)
	_houses.bind(_ctx, _ctx.cam, _ctx.game)


func _batches() -> Dictionary:
	var out: Dictionary = {}
	for node: MultiMeshInstance3D in _farms.get_children():
		if node.multimesh.instance_count > 0:
			out[String(node.name)] = node.multimesh.instance_count
	return out


func after_each() -> void:
	_repo.balance["frame_share_ms"] = 0.0


## The farms' work shared out over frames, `steps` of it in each (FrameShare).
func _shared(steps: int) -> FrameShare:
	_repo.balance["frame_share_ms"] = 6.0
	_ctx.share = add_child_autofree(FrameShare.new(_repo))
	_ctx.share.set_process(false)
	_ctx.share.steps_a_frame = steps
	return _ctx.share


## The farms round `at`, all of them ready.
func _show(at: Vector2) -> void:
	_farms.refresh(at)
	_farms.finish()


func test_a_farm_is_no_settlement() -> void:
	assert_eq(Map3DHouses.only(_all, false).keys(), [_burg])
	assert_eq(Map3DHouses.only(_all, true).keys(), ["manor_7", "manor_8", "manor_9"])


func test_a_mill_stands_alone_like_a_farm() -> void:
	assert_true(Map3DHouses.is_lone("mill_%s_1" % _burg))
	assert_true(Map3DHouses.is_lone("mill_manor_7_1"))
	assert_false(_repo.burgs.keys().any(Map3DHouses.is_lone), "no settlement's code reads as a farm's or a mill's")


func test_the_farms_in_reach_are_a_batch_a_type_and_square() -> void:
	_show(Vector2.ZERO)
	assert_eq(_farms.shown(), ["manor_7", "manor_8"] as Array[String])
	assert_eq(_batches(), {"farm_cottage_a_0_0": 1, "farm_byre_0_0": 1, "farm_cottage_a_-1_0": 2, "farm_barn_b_-1_0": 1},
		"the two farms are off the screen each by itself")
	_show(Vector2(_repo.bal("map3d_farm_view_m") + 1000.0, 0.0))
	assert_eq(_batches().values(), [1], "the far one alone, and no batch left of the others")


func test_a_farm_stands_on_the_ground_in_the_houses_meshes() -> void:
	_show(Vector2.ZERO)
	var clear := _repo.bal("map3d_house_seat_clear_m")
	for type: String in _farms.transforms():
		for t: Transform3D in _farms.transforms()[type]:
			assert_almost_eq(t.origin.y, HEIGHT + clear, 0.001, type)
	var node := _farms.get_node("farm_cottage_a_0_0") as MultiMeshInstance3D
	assert_same(node.multimesh.mesh, _houses.mesh_of("cottage_a"), "its weather and its windows by night are the houses'")


func test_the_farms_take_nothing_of_the_houses_budget() -> void:
	_houses.refresh(_ctx.to_world(_repo.burgs[_burg].at))
	assert_eq(_houses.counts().get("chapel", 0), 1)
	assert_eq(_houses.counts().get("cottage_a", 0), 0, "no farm among the houses")


func test_a_small_move_cuts_nothing_again() -> void:
	assert_true(_farms.refresh(Vector2.ZERO))
	assert_false(_farms.refresh(Vector2(_repo.bal("map3d_house_rebuild_move_m") * 0.5, 0.0)))


func test_from_far_out_no_farm_is_drawn() -> void:
	_ctx.cam.camera_moved.emit()
	_farms.finish()
	assert_false(_farms.shown().is_empty())
	_ctx.cam.distance = _repo.bal("map3d_farm_lod_m") + 1.0
	_ctx.cam.camera_moved.emit()
	assert_true(_farms.shown().is_empty())
	for node: MultiMeshInstance3D in _farms.get_children():
		assert_false(node.visible, String(node.name))
	_ctx.cam.distance = 1000.0
	_ctx.cam.camera_moved.emit()
	for node: MultiMeshInstance3D in _farms.get_children():
		assert_true(node.visible, String(node.name))


## A zoom in finds the farms' batches filled, hidden: the frame that first shows them has only to show them.
func test_farms_are_made_ready_before_the_camera_is_near() -> void:
	_ctx.cam.target = Vector2.ZERO
	_ctx.cam.distance = _repo.bal("map3d_farm_lod_m") + 1.0
	_ctx.cam.camera_moved.emit()
	_houses.build()
	_houses.set_process(false)
	_houses.may_go_near = true
	var share := _shared(1)
	for i in 20:
		_farms._process(0.0)
		share.share_out()
	for node: MultiMeshInstance3D in _farms.get_children():
		assert_false(node.visible, "none is shown yet")
	_ctx.cam.distance = 1000.0
	_ctx.cam.camera_moved.emit()
	assert_eq(_batches().size(), 4, "all of them stand in the first frame")
	for node: MultiMeshInstance3D in _farms.get_children():
		assert_true(node.visible)
	assert_false(_farms.is_drawing(), "and nothing is left to do")


## The camera carried on: what stands of the farms still in reach is not filled again, the others
## come and go a batch at a time.
func test_only_the_batches_with_other_farms_are_filled_again() -> void:
	_show(Vector2.ZERO)
	var stays := _farms.get_node("farm_cottage_a_0_0") as MultiMeshInstance3D
	var filled := stays.multimesh.buffer
	var share := _shared(1)
	_farms.refresh(Vector2(_repo.bal("map3d_farm_view_m") - 100.0, 0.0))  # manor_8 is out of reach, manor_9 in
	assert_eq(_batches().size(), 4, "the old ones stand until the new are drawn")
	for i in 20:
		share.share_out()
	assert_eq(_farms.shown(), ["manor_7", "manor_9"] as Array[String])
	assert_same(_farms.get_node("farm_cottage_a_0_0"), stays)
	assert_eq(stays.multimesh.buffer, filled)
	assert_false(_farms.has_node("farm_barn_b_-1_0"), "no batch is left of a farm out of reach")


## A zoom out while they are being drawn, and in again: they are drawn all the same.
func test_farms_left_half_drawn_are_drawn_when_the_camera_is_back() -> void:
	var share := _shared(1)
	_ctx.cam.camera_moved.emit()
	share.share_out()
	_ctx.cam.distance = _repo.bal("map3d_farm_lod_m") + 1.0
	_ctx.cam.camera_moved.emit()
	_ctx.cam.distance = 1000.0
	_ctx.cam.camera_moved.emit()
	for i in 20:
		share.share_out()
	assert_eq(_batches().size(), 4)


func test_the_yard_is_the_villages_dirt() -> void:
	var aprons := Map3DLayerAprons.new()
	aprons.dirt_material = load("res://scenes/map3d/materials/apron_dirt.tres")
	add_child_autofree(aprons)
	aprons.bind(_ctx, _ctx.cam, _houses)
	_farms.aprons = aprons
	_show(Vector2.ZERO)
	assert_eq(_batches().get("farm_dirt", 0), 5, "one under each building")
	_show(Vector2(500000.0, 0.0))
	assert_true(_batches().is_empty(), "and none where no farm is")


func test_new_house_meshes_make_new_farms() -> void:
	_show(Vector2.ZERO)
	_houses.build()
	assert_eq(_farms.get_child_count(), 0, "the old batches wore the old meshes")
	_show(Vector2.ZERO)
	assert_same((_farms.get_node("farm_byre_0_0") as MultiMeshInstance3D).multimesh.mesh, _houses.mesh_of("byre"))


func test_the_world_scene_wires_the_farms() -> void:
	var world := (load("res://scenes/map3d/map3d_world.tscn") as PackedScene).instantiate()
	var farms := world.get_node("Farms") as Map3DLayerFarms
	assert_same((world.get_node("Houses") as Map3DLayerHouses).farms, farms)
	assert_same(farms.aprons, world.get_node("Aprons"))
	world.free()
