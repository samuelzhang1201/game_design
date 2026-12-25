extends SessionTest
## Kingdom names on the 3D map: blackletter in the name's own case,
## the coast ink, faint — standing upright on the HUD over each kingdom's
## LIVE label anchor, pinned to it, sized as a map_label_scale_px-pack-px-tall
## word on the ground seen from the camera, and shown only at the far zoom: it
## fades out from map_label_fade_from_px to map_label_hide_px.
## The built scene is
## git-ignored, so the view loads a flat fixture world.

const RunDir := preload("res://tests/run_dir.gd")
var _fixture := RunDir.dir("map3d_labels").path_join("test_map3d_labels_world.tscn")
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}


func before_all() -> void:
	var root := Node3D.new()
	root.name = "Fixture"
	root.set_meta("map3d_world", WORLD)
	var packed := PackedScene.new()
	packed.pack(root)
	ResourceSaver.save(packed, _fixture)
	root.free()


func before_each() -> void:
	session.run(&"start_campaign", [42])


func _view() -> Map3DView:
	var v := map_view(_fixture)
	# The view's scene is full-rect: without this its size is the runner's window, not 800x450,
	# and its zoom ceiling and the names' size would depend on the machine and the tests before.
	v.set_anchors_preset(Control.PRESET_TOP_LEFT)
	v.size = Vector2(800, 450)
	add_child_autofree(v)
	v.activate()
	return v


func _entry(v: Map3DView, code: String) -> Map3DName:
	for e in v._hud.labels().entries():
		if e.code == code:
			return e
	return null


# --- the size rule ---------------------------------------------------------------

func test_a_label_is_its_ground_height_over_the_metres_per_pixel() -> void:
	assert_almost_eq(Map3DHudLabels.label_px(2250.0, 75.0, 16.0), 30.0, 0.001)


func test_a_near_label_grows_with_the_ground() -> void:
	assert_almost_eq(Map3DHudLabels.label_px(2250.0, 10.0, 16.0), 225.0, 0.001, "never held to one size")


func test_a_far_label_is_hidden_below_the_smallest_size() -> void:
	assert_eq(Map3DHudLabels.label_px(2250.0, 200.0, 16.0), 0.0)


## Whole to 80 px, gone at 110: at 95 px half, at 102.5 a quarter.
func test_a_name_fades_out_as_the_camera_comes_in() -> void:
	assert_eq(Map3DHudLabels.label_fade(40.0, 80.0, 110.0), 1.0)
	assert_eq(Map3DHudLabels.label_fade(80.0, 80.0, 110.0), 1.0)
	assert_almost_eq(Map3DHudLabels.label_fade(95.0, 80.0, 110.0), 0.5, 0.0001)
	assert_almost_eq(Map3DHudLabels.label_fade(102.5, 80.0, 110.0), 0.25, 0.0001)
	assert_eq(Map3DHudLabels.label_fade(110.0, 80.0, 110.0), 0.0)
	assert_eq(Map3DHudLabels.label_fade(400.0, 80.0, 110.0), 0.0)


## The engine cuts letters once a size, which takes milliseconds: over a whole zoom a name asks for
## few sizes, each a little larger than it is drawn.
func test_a_zoom_asks_for_few_sizes_of_letters() -> void:
	var cuts := MapLettering.cuts(16.0, 110.0)
	assert_lt(cuts.size(), 20)
	for px in range(16, 111):
		var cut := MapLettering.cut_px(px, 16.0)
		assert_has(cuts, cut)
		assert_gte(cut, px, "never enlarged")
		assert_lt(cut, px * MapLettering.CUT_STEP + 1.0)


# --- the view's labels ------------------------------------------------------------

## Every size a zoom can ask for is cut in the first frames of the map, also where its HUD is hidden, as
## under the title.
func test_the_names_are_cut_before_a_zoom_needs_them() -> void:
	var v := _view()
	v._hud.visible = false
	var cuts: Array[Node] = v.get_children().filter(func(n: Node) -> bool: return n is Map3DNameCuts)
	assert_eq(cuts.size(), 1)
	for i in 2000:
		if not is_instance_valid(cuts[0]):
			break
		await get_tree().process_frame
	assert_false(is_instance_valid(cuts[0]), "done, and gone")


## One name a frame, however many steps the frame has, and none where another work has had its upload.
func test_the_names_are_cut_one_a_frame() -> void:
	var data := session.kernel.data
	data.balance["frame_share_ms"] = 6.0
	var share: FrameShare = add_child_autofree(FrameShare.new(data))
	share.set_process(false)
	share.steps_a_frame = 5
	var cuts := Map3DNameCuts.new(data, share)
	add_child_autofree(cuts)
	cuts.set_process(false)
	var left := cuts.__uncut.size()
	for i in 3:
		cuts._process(0.0)
		share.share_out()
		await wait_process_frames(2)
		assert_eq(cuts.__uncut.size(), left - 1 - i)
	var uploads := data.bal("frame_uploads")
	data.balance["frame_uploads"] = 0.0
	cuts._process(0.0)
	share.share_out()
	await wait_process_frames(2)
	assert_eq(cuts.__uncut.size(), left - 3)
	data.balance["frame_uploads"] = uploads
	data.balance["frame_share_ms"] = 0.0


func test_the_players_realm_is_lettered_over_its_live_anchor() -> void:
	var v := _view()
	var mine := session.kernel.data.resolve_realm("player_realm")
	var anchor := MapOwnership.label_anchor(session.kernel.data, session.kernel.state, mine)
	v.look_at_pack(anchor, 20000.0)  # under the 450 px view's zoom ceiling, so the rig holds it
	var e := _entry(v, mine)
	assert_not_null(e, "the realm under the camera is lettered")
	assert_eq(e.text, session.kernel.data.kingdoms[mine].label)
	assert_almost_eq(e.pos.x, v.size.x * 0.5, 2.0, "over the anchor")
	assert_almost_eq(e.pos.y, v.size.y * 0.5, 2.0)
	var mpp := Map3DGeometry.metres_per_pixel(20000.0, session.kernel.data.bal("map3d_fov_deg"), v.size.y)
	assert_almost_eq(e.px, Map3DHudLabels.label_px(
		session.kernel.data.bal("map_label_scale_px") * 50.0, mpp,
		session.kernel.data.bal("map_label_min_px")), 0.5,
		"a word map_label_scale_px pack px tall, seen from the camera")
	assert_almost_eq(e.fade, Map3DHudLabels.label_fade(e.px,
		session.kernel.data.bal("map_label_fade_from_px"), session.kernel.data.bal("map_label_hide_px")), 0.0001,
		"shown far out, faded by its size")
	assert_gt(e.fade, 0.0)


func test_close_in_the_names_are_gone() -> void:
	var v := _view()
	var mine := session.kernel.data.resolve_realm("player_realm")
	for at_m: float in [session.kernel.data.bal("map3d_zoom_min_m"), 5000.0]:
		v.look_at_pack(MapOwnership.label_anchor(session.kernel.data, session.kernel.state, mine), at_m)
		assert_null(_entry(v, mine), "no name at %d m" % int(at_m))
		await wait_process_frames(2)
		assert_false(v._hud.labels().drawn().has(mine), "and none lettered at %d m" % int(at_m))


## Pinned to its ground: once the view leaves the anchor the name goes with
## it, never sliding back inside the frame.
func test_a_name_is_pinned_to_its_anchor() -> void:
	var v := _view()
	var mine := session.kernel.data.resolve_realm("player_realm")
	var anchor := MapOwnership.label_anchor(session.kernel.data, session.kernel.state, mine)
	v.look_at_pack(anchor, 30000.0)
	var at := _entry(v, mine).pos
	v.look_at_pack(anchor + Vector2(60.0, 0.0), 30000.0)
	var moved := _entry(v, mine)
	assert_not_null(moved, "premise: still on screen")
	assert_lt(moved.pos.x, at.x - 1.0, "it went with its ground")
	v.look_at_pack(anchor + Vector2(1500.0, 0.0), 30000.0)
	assert_null(_entry(v, mine), "its anchor off screen, no name")


func test_a_conquest_moves_the_label() -> void:
	var v := _view()
	var mine := session.kernel.data.resolve_realm("player_realm")
	v.look_at_pack(MapOwnership.label_anchor(session.kernel.data, session.kernel.state, mine), 60000.0)
	var before := _entry(v, mine)
	var raider := session.kernel.data.resolve_realm("raider_realm")
	for province: String in MapOwnership.provinces_of(session.kernel.data, session.kernel.state, raider):
		session.fixture(func(st: GameState) -> void: MapOwnership.set_owner(session.kernel.data, st, province, mine, "test: conquest"))
	var after := _entry(v, mine)
	assert_not_null(before)
	assert_not_null(after)
	assert_ne(after.pos, before.pos, "the anchor follows the land held")


func test_the_hud_letters_the_names() -> void:
	var v := _view()
	var mine := session.kernel.data.resolve_realm("player_realm")
	v.look_at_pack(MapOwnership.label_anchor(session.kernel.data, session.kernel.state, mine), 30000.0)
	await wait_process_frames(2)
	assert_has(v._hud.labels().drawn(), mine, "the HUD's draw letters the realm")


## The kept world (Map3DWorldCache) must not leak into the next file.
func after_all() -> void:
	Map3DWorldCache.clear()


# --- the capital's name -----------------

## The view's capital entry, from its HUD's Labels piece (the view itself is
## held to its line cap by test_map3d_shape.gd).
func _capital(v: Map3DView) -> Map3DName:
	return (v.find_child("Labels", true, false) as Map3DHudLabels).capital_entry()

## Whole from 3 m per px out, gone at 2: at 2.5 half, at 2.25 a quarter.
func test_the_capitals_name_fades_as_the_camera_comes_in() -> void:
	assert_eq(Map3DHudLabels.capital_fade(40.0, 3.0, 2.0), 1.0)
	assert_eq(Map3DHudLabels.capital_fade(3.0, 3.0, 2.0), 1.0)
	assert_almost_eq(Map3DHudLabels.capital_fade(2.5, 3.0, 2.0), 0.5, 0.0001)
	assert_almost_eq(Map3DHudLabels.capital_fade(2.25, 3.0, 2.0), 0.25, 0.0001)
	assert_eq(Map3DHudLabels.capital_fade(2.0, 3.0, 2.0), 0.0)
	assert_eq(Map3DHudLabels.capital_fade(1.0, 3.0, 2.0), 0.0)


func test_the_players_capital_is_named_far_out_at_one_size() -> void:
	var v := _view()
	var realm := session.kernel.data.kingdoms[session.kernel.data.resolve_realm("player_realm")]
	var burg := session.kernel.data.burgs[realm.capital_burg]
	v.look_at_pack(burg.at, 30000.0)
	var e := _capital(v)
	assert_not_null(e, "far out the capital is named")
	assert_eq(e.text, burg.label)
	assert_eq(e.px, session.kernel.data.bal("map_capital_label_px"), "one size, not the ground's")
	assert_almost_eq(e.pos.x, v.size.x * 0.5, 2.0, "over its mark")
	v.look_at_pack(burg.at, session.kernel.data.bal("map3d_zoom_min_m"))
	assert_null(_capital(v), "close in the town itself is the mark")


func test_a_lost_capital_is_not_named() -> void:
	var v := _view()
	var realm := session.kernel.data.kingdoms[session.kernel.data.resolve_realm("player_realm")]
	var burg := session.kernel.data.burgs[realm.capital_burg]
	var province := burg.province_code
	session.fixture(func(st: GameState) -> void: MapOwnership.set_owner(session.kernel.data, st, province, session.kernel.data.resolve_realm("raider_realm"),
		"test: the capital falls"))
	v.look_at_pack(burg.at, 30000.0)
	assert_null(_capital(v), "the realm no longer holds it")
