extends "res://tests/war_room/war_room_view_test.gd"
## The wall map and the index chart painted in the background (WarPictures): the
## pictures WarIndexChart gives, hung before the room's first frame and painted
## once for a repository.


func _hung(node_name: NodePath) -> Texture2D:
	return ((view.get_node(node_name) as MeshInstance3D).material_override as StandardMaterial3D).albedo_texture


func _wall_image() -> Image:
	var quad := (view.get_node("%WallMap") as MeshInstance3D).mesh as QuadMesh
	return WarIndexChart.wall_image(repo, WarRoomTable.relief_of(repo), int(repo.bal("war_wall_map_px")), quad.size.x / quad.size.y)


func _chart_image() -> Image:
	var px := int(repo.bal("war_chart_px"))
	return WarIndexChart.image_with_margin(repo, WarRoomTable.relief_of(repo), WarIndexChart.ruling_of(repo), px,
		roundi(repo.bal("war_chart_margin_m") / repo.bal("war_chart_w_m") * px))


## No frame passes between the lay and the look: a room is never shown bare.
func test_a_laid_room_has_both_pictures_at_once() -> void:
	view.lay_sheet(0)
	var wall := _hung("%WallMap") as ImageTexture
	var chart := _hung("%IndexChart") as ImageTexture
	assert_not_null(wall)
	assert_not_null(chart)
	# compared whole: a failure must not print a picture's bytes
	assert_true(wall.get_image().get_data() == _wall_image().get_data(), "the wall map, mipmaps and all")
	assert_true(chart.get_image().get_data() == _chart_image().get_data(), "the chart, mipmaps and all")


func test_a_picture_is_painted_once_for_a_repository() -> void:
	var painted := [0]
	var paint := func() -> Image:
		painted[0] += 1
		return Image.create(4, 4, false, Image.FORMAT_RGBA8)
	var first := StandardMaterial3D.new()
	var second := StandardMaterial3D.new()
	var pictures := WarPictures.new()
	pictures.paint(first, repo, [&"test", 1], paint)
	pictures.hang()
	pictures.paint(second, repo, [&"test", 1], paint)
	pictures.hang()
	assert_not_null(first.albedo_texture)
	assert_same(second.albedo_texture, first.albedo_texture, "shared")
	assert_eq(painted[0], 1)
	DataRepository.forget_derived()
	pictures.paint(second, repo, [&"test", 1], paint)
	pictures.hang()
	assert_eq(painted[0], 2, "painted again once what is derived was forgotten")


func test_pictures_let_go_unhung_call_their_threads_back() -> void:
	repo.balance["frame_share_ms"] = 6.0
	var pictures := WarPictures.new(add_child_autofree(FrameShare.new(repo)))
	pictures.paint(StandardMaterial3D.new(), repo, [&"test", 2], func() -> Image: return _slow())
	pictures = null
	assert_null(pictures, "freed with its thread running: it waits for it, and nothing errors")
	repo.balance["frame_share_ms"] = 0.0


## A picture whose thread is done is hung in a frame that has an upload to give, before anybody waits for it.
func test_a_picture_is_hung_by_the_frames_share() -> void:
	repo.balance["frame_share_ms"] = 6.0
	var share: FrameShare = add_child_autofree(FrameShare.new(repo))
	share.set_process(false)
	share.steps_a_frame = 1
	var pictures := WarPictures.new(share)
	var mats: Array[StandardMaterial3D] = [StandardMaterial3D.new(), StandardMaterial3D.new()]
	for i in 2:
		pictures.paint(mats[i], repo, [&"test", 3 + i], func() -> Image: return _slow())
	while not pictures.__jobs.all(func(job: FrameJob) -> bool: return job.ready()):
		OS.delay_msec(1)
	assert_null(mats[0].albedo_texture)
	share.share_out()
	assert_not_null(mats[0].albedo_texture)
	assert_null(mats[1].albedo_texture, "one a frame")
	pictures.hang()
	assert_not_null(mats[1].albedo_texture)
	repo.balance["frame_share_ms"] = 0.0


static func _slow() -> Image:
	OS.delay_msec(20)
	return Image.create(4, 4, false, Image.FORMAT_RGBA8)
